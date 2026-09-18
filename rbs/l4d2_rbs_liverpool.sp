/**
 * l4d2_rbs_liverpool_1.12.1.sp
 *
 * Every 30 seconds Liverpool scans for stranded common infected: living commons
 * that do not have another living common almost touching them. Only
 * those stranded commons are considered. Liverpool averages their positions,
 * chooses the stranded common closest to that center, snapshots that zombie's
 * position, and briefly commands the stranded set to collide at that fixed point
 * so z_brawl_chance can turn the collision into zombie-on-zombie fighting.
 *
 * A common killed by a non-Survivor, non-fire cause starts/resets a 5-second
 * debounce. The old 30-second timer is paused during that debounce. When it
 * fires, Liverpool runs the same stranded-only repair and starts a fresh
 * 30-second timer. The 5-second repair never uses the global fallback.
 *
 * Only the regular 30-second timer has a fallback: if its stranded scan cannot
 * create a fresh brawl point, every living common is briefly ordered to the last
 * successful brawl point. The last point persists until round/map end and is
 * replaced only after Liverpool successfully creates a newer brawl point.
 *
 * Newly spawned living commons are separate from those stranded-only scans:
 * whenever a saved brawl point exists, each new common gets a short catch-up
 * move to that point so new spawns continue feeding the existing brawl.
 *
 * Server-console diagnostics are intentionally quiet: only successful 5-second
 * death repairs and successful 30-second passes print one compact line.
 *
 * Build rules:
 * - Author is always "ribs" and description stays empty.
 * - Bump PLUGIN_VERSION for every fix/feature and keep it in the filename.
 * - Do not compile source updates.
 * - Do not add plugin ConVars, including a version ConVar.
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>

#define PLUGIN_VERSION              "1.12.1"

#define MAXENTITIES                 2048
#define TEAM_SURVIVOR               2

#define COMMON_CLASSNAME            "infected"

// Liverpool only pulses commons that are comfortably away from survivors.
#define SURVIVOR_PROTECTION_RADIUS  750.0

// A common is stranded only when no other living common is this close.
#define COMMON_COMPANY_RADIUS       50.0

// Wake once every 30 seconds, issue one short movement pulse, then sleep.
#define PULSE_INTERVAL              30.0
#define DEATH_BRAWL_DEBOUNCE        5.0
#define PULSE_DURATION              4.0
#define MAX_MOVE_COMMANDS_PER_PULSE 32

Handle g_hPulseTimer = null;
Handle g_hReleaseTimer = null;
Handle g_hDeathBrawlTimer = null;

float g_fDeathBrawlTarget[3];
bool g_bDeathBrawlTargetValid = false;

ArrayList g_hEligibleCommons = null;
ArrayList g_hPulseCommandRefs = null;
ArrayList g_hLastBrawlCenters = null;

bool g_bDamageHooked[MAXENTITIES + 1];
bool g_bDeathHandled[MAXENTITIES + 1];
int g_iCatchUpCommandToken[MAXENTITIES + 1];

ConVar g_hBrawlChance = null;
char g_sOldBrawlChance[32];
bool g_bSavedBrawlChance = false;

// Compact diagnostics for one Liverpool pass. These are reset before every pass
// so the server gets one summary line instead of several related lines.
float g_fDiagFreshTarget[3];
float g_fDiagFallbackTarget[3];
bool g_bDiagFreshTarget = false;
bool g_bDiagFallbackTarget = false;
int g_iDiagFreshAttempted = 0;
int g_iDiagFreshSucceeded = 0;
int g_iDiagFreshFailed = 0;
int g_iDiagFreshInvalidated = 0;
int g_iDiagFallbackAttempted = 0;
int g_iDiagFallbackSucceeded = 0;
int g_iDiagFallbackFailed = 0;

public Plugin myinfo =
{
    name = "l4d2_rbs_liverpool",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, err_max, "This plugin only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    if (GetFeatureStatus(FeatureType_Native, "L4D2_CommandABot") != FeatureStatus_Available)
    {
        SetFailState("Left 4 DHooks with L4D2_CommandABot is required.");
        return;
    }

    g_hEligibleCommons = new ArrayList();
    g_hPulseCommandRefs = new ArrayList();
    g_hLastBrawlCenters = new ArrayList(3);

    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);

    ApplyBrawlChance();
    HookExistingCommonsForDeathTracking();
    RestartGlobalPulseTimer();

    // Late reloads immediately repair stranded commons, then wait 30 seconds.
    RunLiverpoolPulse(false, "plugin_start");
}

public void OnPluginEnd()
{
    StopGlobalPulseTimer();
    CancelDeathBrawlTimer();
    ClearDeathBrawlTarget();
    EndCurrentPulse();
    RestoreBrawlChance();

    delete g_hEligibleCommons;
    g_hEligibleCommons = null;

    delete g_hPulseCommandRefs;
    g_hPulseCommandRefs = null;

    delete g_hLastBrawlCenters;
    g_hLastBrawlCenters = null;
}

public void OnMapStart()
{
    ApplyBrawlChance();
    EnsureGlobalPulseTimer();
}

public void OnMapEnd()
{
    CancelDeathBrawlTimer();
    ClearDeathBrawlTarget();
    EndCurrentPulse();
    ClearLastBrawlCenters();
    ResetScratchState();
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ApplyBrawlChance();
    RestartGlobalPulseTimer();

    // New rounds immediately repair stranded commons, then wait 30 seconds.
    RunLiverpoolPulse(false, "round_start");
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    CancelDeathBrawlTimer();
    ClearDeathBrawlTarget();
    EndCurrentPulse();
    ClearLastBrawlCenters();
    ResetScratchState();
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (!StrEqual(classname, COMMON_CLASSNAME, false))
        return;

    if (!IsTrackableEntityIndex(entity))
        return;

    g_bDamageHooked[entity] = false;
    g_bDeathHandled[entity] = false;

    // Entity creation is slightly earlier than the point where an infected is
    // ready for navigation commands. SpawnPost + one frame gives the Director
    // time to finish initializing the new common before Liverpool evaluates it.
    SDKHook(entity, SDKHook_SpawnPost, OnCommonSpawnPost);
}

public void OnEntityDestroyed(int entity)
{
    if (!IsTrackableEntityIndex(entity))
        return;

    g_bDamageHooked[entity] = false;
    g_bDeathHandled[entity] = false;
    g_iCatchUpCommandToken[entity]++;
}

public void OnCommonSpawnPost(int entity)
{
    if (!IsTrackableEntityIndex(entity))
        return;

    SDKUnhook(entity, SDKHook_SpawnPost, OnCommonSpawnPost);
    HookCommonForDeathTracking(entity);
    RequestFrame(Frame_CatchUpSpawnedCommon, EntIndexToEntRef(entity));
}

void HookExistingCommonsForDeathTracking()
{
    int entity = -1;

    while ((entity = FindEntityByClassname(entity, COMMON_CLASSNAME)) != -1)
    {
        HookCommonForDeathTracking(entity);
    }
}

void HookCommonForDeathTracking(int entity)
{
    if (!IsValidCommon(entity) || g_bDamageHooked[entity])
        return;

    SDKHook(entity, SDKHook_OnTakeDamagePost, OnCommonTakeDamagePost);
    g_bDamageHooked[entity] = true;
}

public void OnCommonTakeDamagePost(int victim, int attacker, int inflictor, float damage, int damagetype)
{
    if (!IsValidCommon(victim) || g_bDeathHandled[victim])
        return;

    if (!HasEntProp(victim, Prop_Data, "m_iHealth")
        || GetEntProp(victim, Prop_Data, "m_iHealth") > 0)
    {
        return;
    }

    // This damage event is the death event for Liverpool purposes. Never let
    // later post-death damage on the same entity keep extending the debounce.
    g_bDeathHandled[victim] = true;

    if ((damagetype & (DMG_BURN | DMG_SLOWBURN)) != 0)
        return;

    if (IsSurvivorAttacker(attacker))
        return;

    float deathPos[3];
    GetEntPropVector(victim, Prop_Send, "m_vecOrigin", deathPos);
    ScheduleDeathBrawlRefresh(deathPos);
}

bool IsSurvivorAttacker(int attacker)
{
    return attacker >= 1
        && attacker <= MaxClients
        && IsClientInGame(attacker)
        && GetClientTeam(attacker) == TEAM_SURVIVOR;
}

void ScheduleDeathBrawlRefresh(const float deathPos[3])
{
    // True debounce: every qualifying death pushes the repair back to five
    // seconds after the most recent qualifying death, and that newest death
    // position becomes the repair target.
    g_fDeathBrawlTarget[0] = deathPos[0];
    g_fDeathBrawlTarget[1] = deathPos[1];
    g_fDeathBrawlTarget[2] = deathPos[2];
    g_bDeathBrawlTargetValid = true;

    CancelDeathBrawlTimer();
    StopGlobalPulseTimer();

    g_hDeathBrawlTimer = CreateTimer(
        DEATH_BRAWL_DEBOUNCE,
        Timer_DeathBrawlRefresh,
        _,
        TIMER_FLAG_NO_MAPCHANGE
    );
}

public Action Timer_DeathBrawlRefresh(Handle timer)
{
    if (timer != g_hDeathBrawlTimer)
        return Plugin_Stop;

    g_hDeathBrawlTimer = null;

    // The 5-second repair becomes the new timing origin for the normal cycle.
    RestartGlobalPulseTimer();

    if (!g_bDeathBrawlTargetValid)
        return Plugin_Stop;

    float targetPos[3];
    targetPos[0] = g_fDeathBrawlTarget[0];
    targetPos[1] = g_fDeathBrawlTarget[1];
    targetPos[2] = g_fDeathBrawlTarget[2];
    ClearDeathBrawlTarget();

    RunDeathLocationRepair(targetPos);
    return Plugin_Stop;
}

void ClearDeathBrawlTarget()
{
    g_bDeathBrawlTargetValid = false;
    g_fDeathBrawlTarget[0] = 0.0;
    g_fDeathBrawlTarget[1] = 0.0;
    g_fDeathBrawlTarget[2] = 0.0;
}

void CancelDeathBrawlTimer()
{
    if (g_hDeathBrawlTimer == null)
        return;

    delete g_hDeathBrawlTimer;
    g_hDeathBrawlTimer = null;
}

public void Frame_CatchUpSpawnedCommon(any entRef)
{
    int entity = EntRefToEntIndex(entRef);

    // Spawn catch-up is intentionally independent from the 5s/30s stranded
    // filters. Once Liverpool has a saved brawl point, every newly spawned
    // living common should briefly head there and join the existing brawl.
    if (!IsLivingCommon(entity))
        return;

    float commonPos[3];
    GetEntPropVector(entity, Prop_Send, "m_vecOrigin", commonPos);

    float targetPos[3];
    if (!FindNearestLastBrawlCenter(commonPos, targetPos))
        return;

    if (GetFeatureStatus(FeatureType_Native, "L4D2_CommandABot") != FeatureStatus_Available)
        return;

    // A freshly spawned common gets only a short catch-up order. A later normal
    // Liverpool pulse increments this token before re-commanding the same entity,
    // preventing an older catch-up timer from resetting the newer pulse command.
    int token = ++g_iCatchUpCommandToken[entity];

    if (!L4D2_CommandABot(entity, 0, BOT_CMD_MOVE, targetPos))
        return;

    DataPack pack;
    CreateDataTimer(
        PULSE_DURATION,
        Timer_ReleaseCatchUpCommon,
        pack,
        TIMER_FLAG_NO_MAPCHANGE
    );
    pack.WriteCell(entRef);
    pack.WriteCell(token);
}

public Action Timer_ReleaseCatchUpCommon(Handle timer, DataPack pack)
{
    pack.Reset();

    int entity = EntRefToEntIndex(pack.ReadCell());
    int token = pack.ReadCell();

    if (!IsValidCommon(entity))
        return Plugin_Stop;

    if (g_iCatchUpCommandToken[entity] != token)
        return Plugin_Stop;

    if (GetFeatureStatus(FeatureType_Native, "L4D2_CommandABot") == FeatureStatus_Available)
    {
        L4D2_CommandABot(entity, 0, BOT_CMD_RESET);
    }

    g_iCatchUpCommandToken[entity]++;
    return Plugin_Stop;
}

void ApplyBrawlChance()
{
    if (g_hBrawlChance == null)
    {
        g_hBrawlChance = FindConVar("z_brawl_chance");
    }

    if (g_hBrawlChance == null)
    {
        SetFailState("Required game ConVar z_brawl_chance was not found.");
        return;
    }

    if (!g_bSavedBrawlChance)
    {
        g_hBrawlChance.GetString(g_sOldBrawlChance, sizeof(g_sOldBrawlChance));
        g_bSavedBrawlChance = true;
    }

    g_hBrawlChance.SetString("100", true, false);

}

void RestoreBrawlChance()
{
    if (g_hBrawlChance == null || !g_bSavedBrawlChance)
        return;

    g_hBrawlChance.SetString(g_sOldBrawlChance, true, false);
    g_bSavedBrawlChance = false;
}

void EnsureGlobalPulseTimer()
{
    if (g_hPulseTimer != null)
        return;

    // Deliberately survives map changes. OnMapStart/round_start call this too,
    // so plugin reloads and unusual round/map flows self-heal the timer state.
    g_hPulseTimer = CreateTimer(
        PULSE_INTERVAL,
        Timer_GlobalLiverpoolPulse,
        _,
        TIMER_REPEAT
    );
}

void RestartGlobalPulseTimer()
{
    StopGlobalPulseTimer();
    EnsureGlobalPulseTimer();
}

void StopGlobalPulseTimer()
{
    if (g_hPulseTimer == null)
        return;

    delete g_hPulseTimer;
    g_hPulseTimer = null;
}

public Action Timer_GlobalLiverpoolPulse(Handle timer)
{
    if (timer != g_hPulseTimer)
        return Plugin_Stop;

    RunLiverpoolPulse(true, "timer_30s");
    return Plugin_Continue;
}

void ResetPassDiagnostics()
{
    g_bDiagFreshTarget = false;
    g_bDiagFallbackTarget = false;

    g_fDiagFreshTarget[0] = 0.0;
    g_fDiagFreshTarget[1] = 0.0;
    g_fDiagFreshTarget[2] = 0.0;

    g_fDiagFallbackTarget[0] = 0.0;
    g_fDiagFallbackTarget[1] = 0.0;
    g_fDiagFallbackTarget[2] = 0.0;

    g_iDiagFreshAttempted = 0;
    g_iDiagFreshSucceeded = 0;
    g_iDiagFreshFailed = 0;
    g_iDiagFreshInvalidated = 0;

    g_iDiagFallbackAttempted = 0;
    g_iDiagFallbackSucceeded = 0;
    g_iDiagFallbackFailed = 0;
}

void RunDeathLocationRepair(float targetPos[3])
{
    if (g_hEligibleCommons == null || g_hPulseCommandRefs == null)
        return;

    if (GetFeatureStatus(FeatureType_Native, "L4D2_CommandABot") != FeatureStatus_Available)
    {
        EndCurrentPulse();
        return;
    }

    EndCurrentPulse();

    int livingCount = 0;
    int nearSurvivorCount = 0;
    int hasCompanyCount = 0;
    BuildEligibleCommonList(livingCount, nearSurvivorCount, hasCompanyCount);

    int strandedCount = g_hEligibleCommons.Length;
    if (strandedCount <= 0)
        return;

    int attempted = 0;
    int moved = 0;

    for (int i = 0; i < strandedCount; i++)
    {
        int common = EntRefToEntIndex(g_hEligibleCommons.Get(i));

        if (!IsValidCommon(common))
            continue;

        if (attempted >= MAX_MOVE_COMMANDS_PER_PULSE)
            break;

        attempted++;
        g_iCatchUpCommandToken[common]++;

        if (L4D2_CommandABot(common, 0, BOT_CMD_MOVE, targetPos))
        {
            g_hPulseCommandRefs.Push(EntIndexToEntRef(common));
            moved++;
        }
    }

    if (moved <= 0)
        return;

    // A successful death-location repair is now the active brawl point, so
    // newly spawned commons catch up here and the later 30-second fallback
    // can reuse it if no fresh point can be calculated.
    SetLastBrawlCenter(targetPos);

    g_hReleaseTimer = CreateTimer(
        PULSE_DURATION,
        Timer_EndLiverpoolPulse,
        _,
        TIMER_FLAG_NO_MAPCHANGE
    );

    PrintToServer(
        "[RBS LIVERPOOL] timer=5s success mode=death_location living=%d stranded=%d target=%.0f,%.0f,%.0f moved=%d",
        livingCount,
        strandedCount,
        targetPos[0],
        targetPos[1],
        targetPos[2],
        moved
    );
}

void RunLiverpoolPulse(bool allowLastBrawlFallback, const char[] trigger)
{
    ResetPassDiagnostics();

    if (g_hEligibleCommons == null || g_hPulseCommandRefs == null)
        return;

    if (GetFeatureStatus(FeatureType_Native, "L4D2_CommandABot") != FeatureStatus_Available)
    {
        EndCurrentPulse();
        return;
    }

    EndCurrentPulse();

    int livingCount = 0;
    int nearSurvivorCount = 0;
    int hasCompanyCount = 0;
    BuildEligibleCommonList(livingCount, nearSurvivorCount, hasCompanyCount);

    int strandedCount = g_hEligibleCommons.Length;

    int moveCommands = GatherEligibleCommons();
    bool usedFallback = false;

    if (moveCommands == 0 && allowLastBrawlFallback)
    {
        moveCommands = GatherAllCommonsAtLastBrawlPoint();
        usedFallback = moveCommands > 0;
    }

    if (moveCommands <= 0)
        return;

    g_hReleaseTimer = CreateTimer(
        PULSE_DURATION,
        Timer_EndLiverpoolPulse,
        _,
        TIMER_FLAG_NO_MAPCHANGE
    );

    // Only the regular 30-second timer logs here. Plugin-start/round-start
    // repairs stay silent; the 5-second death repair has its own target path.
    bool isThirtySecondPass = StrEqual(trigger, "timer_30s");

    if (!isThirtySecondPass)
        return;

    float target[3];
    bool hasTarget = false;

    if (usedFallback && g_bDiagFallbackTarget)
    {
        target[0] = g_fDiagFallbackTarget[0];
        target[1] = g_fDiagFallbackTarget[1];
        target[2] = g_fDiagFallbackTarget[2];
        hasTarget = true;
    }
    else if (g_bDiagFreshTarget)
    {
        target[0] = g_fDiagFreshTarget[0];
        target[1] = g_fDiagFreshTarget[1];
        target[2] = g_fDiagFreshTarget[2];
        hasTarget = true;
    }

    if (!hasTarget)
        return;

    PrintToServer(
        "[RBS LIVERPOOL] timer=%s success mode=%s living=%d stranded=%d target=%.0f,%.0f,%.0f moved=%d",
        "30s",
        usedFallback ? "fallback" : "fresh",
        livingCount,
        strandedCount,
        target[0],
        target[1],
        target[2],
        moveCommands
    );
}

public Action Timer_EndLiverpoolPulse(Handle timer)
{
    if (timer == g_hReleaseTimer)
    {
        g_hReleaseTimer = null;
    }

    ReleasePulseCommands();
    return Plugin_Stop;
}

void EndCurrentPulse()
{
    if (g_hReleaseTimer != null)
    {
        delete g_hReleaseTimer;
        g_hReleaseTimer = null;
    }

    ReleasePulseCommands();
}

void ReleasePulseCommands()
{
    if (g_hPulseCommandRefs == null)
        return;

    bool nativeAvailable =
        GetFeatureStatus(FeatureType_Native, "L4D2_CommandABot") == FeatureStatus_Available;

    for (int i = 0; i < g_hPulseCommandRefs.Length; i++)
    {
        int entity = EntRefToEntIndex(g_hPulseCommandRefs.Get(i));

        if (!nativeAvailable || !IsValidCommon(entity))
            continue;

        L4D2_CommandABot(entity, 0, BOT_CMD_RESET);
    }

    g_hPulseCommandRefs.Clear();
}

void BuildEligibleCommonList(int &livingCount, int &nearSurvivorCount, int &hasCompanyCount)
{
    g_hEligibleCommons.Clear();
    ResetScratchState();

    livingCount = 0;
    nearSurvivorCount = 0;
    hasCompanyCount = 0;

    int entity = -1;

    while ((entity = FindEntityByClassname(entity, COMMON_CLASSNAME)) != -1)
    {
        if (!IsLivingCommon(entity))
            continue;

        livingCount++;

        float pos[3];
        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", pos);

        if (IsNearLivingSurvivor(pos))
        {
            nearSurvivorCount++;
            continue;
        }

        if (HasNearbyLivingCommon(entity, pos))
        {
            hasCompanyCount++;
            continue;
        }

        g_hEligibleCommons.Push(EntIndexToEntRef(entity));
    }
}

int GatherEligibleCommons()
{
    int count = g_hEligibleCommons.Length;

    if (count < 2)
        return 0;

    float center[3];
    if (!CalculateStrandedCenter(center))
        return 0;

    int centerCommon = FindStrandedCommonClosestToPoint(center);
    if (centerCommon == -1)
        return 0;

    float targetPos[3];
    GetEntPropVector(centerCommon, Prop_Send, "m_vecOrigin", targetPos);

    g_bDiagFreshTarget = true;
    g_fDiagFreshTarget[0] = targetPos[0];
    g_fDiagFreshTarget[1] = targetPos[1];
    g_fDiagFreshTarget[2] = targetPos[2];

    int moveCommands = 0;

    for (int i = 0; i < count; i++)
    {
        int common = EntRefToEntIndex(g_hEligibleCommons.Get(i));

        if (!IsValidCommon(common))
        {
            g_iDiagFreshInvalidated++;
            continue;
        }

        if (g_iDiagFreshAttempted >= MAX_MOVE_COMMANDS_PER_PULSE)
            continue;

        g_iDiagFreshAttempted++;
        g_iCatchUpCommandToken[common]++;

        if (L4D2_CommandABot(common, 0, BOT_CMD_MOVE, targetPos))
        {
            g_hPulseCommandRefs.Push(EntIndexToEntRef(common));
            moveCommands++;
            g_iDiagFreshSucceeded++;
        }
        else
        {
            g_iDiagFreshFailed++;
        }
    }

    if (moveCommands >= 2)
    {
        SetLastBrawlCenter(targetPos);
    }

    return moveCommands;
}

bool CalculateStrandedCenter(float center[3])
{
    center[0] = 0.0;
    center[1] = 0.0;
    center[2] = 0.0;

    int members = 0;
    int count = g_hEligibleCommons.Length;

    for (int i = 0; i < count; i++)
    {
        int common = EntRefToEntIndex(g_hEligibleCommons.Get(i));

        if (!IsValidCommon(common))
            continue;

        float commonPos[3];
        GetEntPropVector(common, Prop_Send, "m_vecOrigin", commonPos);

        center[0] += commonPos[0];
        center[1] += commonPos[1];
        center[2] += commonPos[2];
        members++;
    }

    if (members < 2)
        return false;

    center[0] /= float(members);
    center[1] /= float(members);
    center[2] /= float(members);
    return true;
}

int FindStrandedCommonClosestToPoint(const float point[3])
{
    int closest = -1;
    float closestDistance = 0.0;
    int count = g_hEligibleCommons.Length;

    for (int i = 0; i < count; i++)
    {
        int common = EntRefToEntIndex(g_hEligibleCommons.Get(i));

        if (!IsValidCommon(common))
            continue;

        float commonPos[3];
        GetEntPropVector(common, Prop_Send, "m_vecOrigin", commonPos);

        float distance = GetVectorDistance(commonPos, point);

        if (closest == -1 || distance < closestDistance)
        {
            closest = common;
            closestDistance = distance;
        }
    }

    return closest;
}

int GatherAllCommonsAtLastBrawlPoint()
{
    float targetPos[3];

    if (!GetLastBrawlCenter(targetPos))
        return 0;

    g_bDiagFallbackTarget = true;
    g_fDiagFallbackTarget[0] = targetPos[0];
    g_fDiagFallbackTarget[1] = targetPos[1];
    g_fDiagFallbackTarget[2] = targetPos[2];

    int moveCommands = 0;
    int entity = -1;

    while ((entity = FindEntityByClassname(entity, COMMON_CLASSNAME)) != -1)
    {
        if (!IsLivingCommon(entity))
            continue;

        if (g_iDiagFallbackAttempted >= MAX_MOVE_COMMANDS_PER_PULSE)
            continue;

        g_iDiagFallbackAttempted++;
        g_iCatchUpCommandToken[entity]++;

        if (L4D2_CommandABot(entity, 0, BOT_CMD_MOVE, targetPos))
        {
            g_hPulseCommandRefs.Push(EntIndexToEntRef(entity));
            moveCommands++;
            g_iDiagFallbackSucceeded++;
        }
        else
        {
            g_iDiagFallbackFailed++;
        }
    }

    return moveCommands;
}

void SetLastBrawlCenter(const float center[3])
{
    if (g_hLastBrawlCenters == null)
        return;

    g_hLastBrawlCenters.Clear();
    g_hLastBrawlCenters.PushArray(center, 3);
}

bool GetLastBrawlCenter(float target[3])
{
    if (g_hLastBrawlCenters == null || g_hLastBrawlCenters.Length == 0)
        return false;

    g_hLastBrawlCenters.GetArray(g_hLastBrawlCenters.Length - 1, target, 3);
    return true;
}

void ClearLastBrawlCenters()
{
    if (g_hLastBrawlCenters != null)
    {
        g_hLastBrawlCenters.Clear();
    }
}

bool FindNearestLastBrawlCenter(const float origin[3], float target[3])
{
    if (g_hLastBrawlCenters == null || g_hLastBrawlCenters.Length == 0)
        return false;

    bool found = false;
    float bestDistance = 0.0;
    float center[3];

    for (int i = 0; i < g_hLastBrawlCenters.Length; i++)
    {
        g_hLastBrawlCenters.GetArray(i, center, 3);
        float distance = GetVectorDistance(origin, center);

        if (!found || distance < bestDistance)
        {
            target[0] = center[0];
            target[1] = center[1];
            target[2] = center[2];
            bestDistance = distance;
            found = true;
        }
    }

    return found;
}

bool HasNearbyLivingCommon(int entity, const float pos[3])
{
    int other = -1;

    while ((other = FindEntityByClassname(other, COMMON_CLASSNAME)) != -1)
    {
        if (other == entity || !IsLivingCommon(other))
            continue;

        float otherPos[3];
        GetEntPropVector(other, Prop_Send, "m_vecOrigin", otherPos);

        if (GetVectorDistance(pos, otherPos) <= COMMON_COMPANY_RADIUS)
            return true;
    }

    return false;
}

bool IsLivingCommon(int entity)
{
    if (!IsValidCommon(entity))
        return false;

    if (HasEntProp(entity, Prop_Data, "m_iHealth")
        && GetEntProp(entity, Prop_Data, "m_iHealth") <= 0)
    {
        return false;
    }

    return true;
}

bool IsNearLivingSurvivor(const float pos[3])
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client))
            continue;

        if (GetClientTeam(client) != TEAM_SURVIVOR)
            continue;

        if (!IsPlayerAlive(client))
            continue;

        float survivorPos[3];
        GetClientAbsOrigin(client, survivorPos);

        if (GetVectorDistance(pos, survivorPos) <= SURVIVOR_PROTECTION_RADIUS)
            return true;
    }

    return false;
}

bool IsValidCommon(int entity)
{
    if (!IsTrackableEntityIndex(entity))
        return false;

    if (!IsValidEntity(entity))
        return false;

    char classname[32];
    GetEntityClassname(entity, classname, sizeof(classname));

    return StrEqual(classname, COMMON_CLASSNAME, false);
}

bool IsTrackableEntityIndex(int entity)
{
    return entity > MaxClients && entity <= MAXENTITIES;
}

void ResetScratchState()
{
    if (g_hEligibleCommons != null)
    {
        g_hEligibleCommons.Clear();
    }
}

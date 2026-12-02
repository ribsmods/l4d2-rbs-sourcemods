/**
 * l4d2_rbs_liverpool_1.12.10.sp
 *
 * Liverpool runs one local-grouping pulse every 30 seconds. A pulse is allowed
 * only while the global activity flag is true. Any qualifying activity event
 * turns the flag false and immediately cancels active movement. At the next
 * scheduled 30-second check, a false flag is changed back to true and that
 * check is skipped. The following scheduled check may run if no new activity
 * has cancelled it.
 *
 * Living common infected are divided into local groups. Every member of a
 * group must be within LOCAL_GROUP_MAX_DISTANCE in 3D and within
 * LOCAL_GROUP_MAX_VERTICAL_DISTANCE vertically of every other member, so a
 * group cannot grow into a long chain across the map or connect nearby floors.
 * Each common is ordered toward its nearest other member in its own group.
 * There is no global brawl center, saved center, fallback destination, spawn
 * catch-up, or death repair.
 *
 * The movement command is released after four seconds. A cancellation releases
 * all active movement commands immediately.
 *
 * Activity protection includes human Survivor weapon fire, Survivor damage,
 * Special Infected deaths, Tank spawn/presence, horde activity, a startled
 * Witch, and finale combat stages. Survivor bots and idle human players do not
 * count as human shooting activity.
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
#include <left4dhooks>

#define PLUGIN_VERSION              "1.12.10"

#define MAXENTITIES                 2048
#define TEAM_SURVIVOR               2
#define TEAM_INFECTED               3

#define COMMON_CLASSNAME            "infected"

// Approximate one parked-car length in Source units. This is the maximum
// pairwise 3D distance allowed between any two commons in the same local group.
#define LOCAL_GROUP_MAX_DISTANCE    445.0

// Also enforce a strict vertical separation limit. The 3D distance check alone
// could still pair commons on nearby floors if their horizontal positions match.
#define LOCAL_GROUP_MAX_VERTICAL_DISTANCE 64.0

#define PULSE_INTERVAL              30.0
#define PULSE_DURATION              4.0
#define HORDE_DISTRESS_GRACE        45.0

Handle g_hPulseTimer = null;
Handle g_hReleaseTimer = null;

ArrayList g_hPulseCommandRefs = null;

int g_iCommonEntities[MAXENTITIES + 1];
int g_iCommonGroup[MAXENTITIES + 1];
int g_iCommonCount = 0;
bool g_bCommonGrouped[MAXENTITIES + 1];
float g_fCommonPositions[MAXENTITIES + 1][3];

// Single global activity latch. true = the next scheduled pulse may run;
// false = the next scheduled check only resets the flag and is skipped.
bool g_bAllowLiverpoolPulse = true;
float g_fHordeProtectionUntil = 0.0;

ConVar g_hBrawlChance = null;
char g_sOldBrawlChance[32];
bool g_bSavedBrawlChance = false;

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

    g_hPulseCommandRefs = new ArrayList();

    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);
    HookEvent("weapon_fire", Event_WeaponFire, EventHookMode_Post);
    HookEvent("player_hurt", Event_PlayerHurt, EventHookMode_Post);
    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("tank_spawn", Event_TankSpawn, EventHookMode_PostNoCopy);

    ResetActivityProtection();
    ApplyBrawlChance();
    RestartGlobalPulseTimer();
}

public void OnPluginEnd()
{
    StopGlobalPulseTimer();
    EndCurrentPulse();
    RestoreBrawlChance();

    delete g_hPulseCommandRefs;
    g_hPulseCommandRefs = null;
}

public void OnMapStart()
{
    ResetActivityProtection();
    ApplyBrawlChance();
    RestartGlobalPulseTimer();
}

public void OnMapEnd()
{
    BlockNextLiverpoolPulse();
    EndCurrentPulse();
    g_fHordeProtectionUntil = 0.0;
    g_iCommonCount = 0;
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ResetActivityProtection();
    ApplyBrawlChance();
    RestartGlobalPulseTimer();
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    BlockNextLiverpoolPulse();
    EndCurrentPulse();
    g_fHordeProtectionUntil = 0.0;
    g_iCommonCount = 0;
}

public void Event_WeaponFire(Event event, const char[] name, bool dontBroadcast)
{
    if (!g_bAllowLiverpoolPulse)
        return;

    int client = GetClientOfUserId(event.GetInt("userid"));

    // Only an active human Survivor counts as player shooting activity. Ignore
    // Survivor bots, idle human players, and every other non-player client.
    if (client < 1
        || !IsClientInGame(client)
        || IsFakeClient(client)
        || GetClientTeam(client) != TEAM_SURVIVOR
        || !IsPlayerAlive(client)
        || L4D_IsPlayerIdle(client))
    {
        return;
    }

    BlockNextLiverpoolPulse();
}

public void Event_PlayerHurt(Event event, const char[] name, bool dontBroadcast)
{
    if (!g_bAllowLiverpoolPulse)
        return;

    int client = GetClientOfUserId(event.GetInt("userid"));

    // Damage to any Survivor is distress evidence, including damage to bots.
    if (client < 1 || !IsClientInGame(client) || GetClientTeam(client) != TEAM_SURVIVOR)
        return;

    BlockNextLiverpoolPulse();
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    if (!g_bAllowLiverpoolPulse)
        return;

    int victim = GetClientOfUserId(event.GetInt("userid"));

    // Player-controlled Special Infected are clients on the Infected team.
    if (victim < 1 || !IsClientInGame(victim) || GetClientTeam(victim) != TEAM_INFECTED)
        return;

    BlockNextLiverpoolPulse();
}

public void Event_TankSpawn(Event event, const char[] name, bool dontBroadcast)
{
    if (!g_bAllowLiverpoolPulse)
        return;

    BlockNextLiverpoolPulse();
}

public void L4D_OnMobRushStart_Post()
{
    if (!g_bAllowLiverpoolPulse)
        return;

    MarkHordeActivity();
}

public void L4D_OnSpawnMob_Post(int amount)
{
    if (!g_bAllowLiverpoolPulse || amount <= 0)
        return;

    MarkHordeActivity();
}

public void L4D_OnSpawnITMob_Post(int amount)
{
    if (!g_bAllowLiverpoolPulse || amount <= 0)
        return;

    MarkHordeActivity();
}

public void L4D_OnWitchSetHarasser(int witch, int victim)
{
    if (!g_bAllowLiverpoolPulse)
        return;

    // Witch initialization can report victim=0. Only a real harasser counts.
    if (victim > 0 && victim <= MaxClients && IsClientInGame(victim))
        BlockNextLiverpoolPulse();
}

public void L4D2_OnChangeFinaleStage_Post(int finaleType, const char[] arg)
{
    if (!g_bAllowLiverpoolPulse)
        return;

    if (IsFinaleCombatStage(finaleType))
        BlockNextLiverpoolPulse();
}

void MarkHordeActivity()
{
    if (!g_bAllowLiverpoolPulse)
        return;

    float protectionUntil = GetGameTime() + HORDE_DISTRESS_GRACE;
    if (protectionUntil > g_fHordeProtectionUntil)
        g_fHordeProtectionUntil = protectionUntil;

    BlockNextLiverpoolPulse();
}

void BlockNextLiverpoolPulse()
{
    if (!g_bAllowLiverpoolPulse)
        return;

    g_bAllowLiverpoolPulse = false;
    EndCurrentPulse();
}

void ResetActivityProtection()
{
    g_bAllowLiverpoolPulse = true;
    g_fHordeProtectionUntil = 0.0;
}

bool IsFinaleCombatStage(int finaleType)
{
    // Explicit comparisons remain compatible with the server's SourcePawn
    // compiler and the Left4DHooks finale-stage constants.
    return finaleType == FINALE_GAUNTLET_1
        || finaleType == FINALE_HORDE_ATTACK_1
        || finaleType == FINALE_HALFTIME_BOSS
        || finaleType == FINALE_GAUNTLET_2
        || finaleType == FINALE_HORDE_ATTACK_2
        || finaleType == FINALE_FINAL_BOSS
        || finaleType == FINALE_HORDE_ESCAPE
        || finaleType == FINALE_CUSTOM_PANIC
        || finaleType == FINALE_CUSTOM_TANK
        || finaleType == FINALE_GAUNTLET_START
        || finaleType == FINALE_GAUNTLET_HORDE
        || finaleType == FINALE_GAUNTLET_HORDE_BONUSTIME
        || finaleType == FINALE_GAUNTLET_BOSS_INCOMING
        || finaleType == FINALE_GAUNTLET_BOSS
        || finaleType == FINALE_GAUNTLET_ESCAPE;
}

bool IsTankCurrentlyInPlay()
{
    if (GetFeatureStatus(FeatureType_Native, "L4D2Direct_GetTankCount") == FeatureStatus_Available)
        return L4D2Direct_GetTankCount() > 0;

    if (GetFeatureStatus(FeatureType_Native, "L4D2_IsTankInPlay") == FeatureStatus_Available)
        return L4D2_IsTankInPlay();

    // Fallback for servers where neither optional Tank-count native exists.
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client)
            || GetClientTeam(client) != TEAM_INFECTED
            || !IsPlayerAlive(client)
            || !HasEntProp(client, Prop_Send, "m_zombieClass"))
        {
            continue;
        }

        if (GetEntProp(client, Prop_Send, "m_zombieClass") == 8)
            return true;
    }

    return false;
}

bool IsLiveDistressActive()
{
    if (GetFeatureStatus(FeatureType_Native, "L4D_HasMapStarted") == FeatureStatus_Available
        && !L4D_HasMapStarted())
    {
        return false;
    }

    if (GetGameTime() < g_fHordeProtectionUntil)
        return true;

    if (IsTankCurrentlyInPlay())
        return true;

    if (GetFeatureStatus(FeatureType_Native, "L4D2Direct_GetPendingMobCount") == FeatureStatus_Available
        && L4D2Direct_GetPendingMobCount() > 0)
    {
        return true;
    }

    if (GetFeatureStatus(FeatureType_Native, "L4D2_GetCurrentFinaleStage") == FeatureStatus_Available
        && IsFinaleCombatStage(L4D2_GetCurrentFinaleStage()))
    {
        return true;
    }

    return false;
}

void ApplyBrawlChance()
{
    if (g_hBrawlChance == null)
        g_hBrawlChance = FindConVar("z_brawl_chance");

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

    // A cancellation consumes one complete interval: restore the flag and do
    // not run grouping until the following 30-second check.
    if (!g_bAllowLiverpoolPulse)
    {
        g_bAllowLiverpoolPulse = true;
        return Plugin_Continue;
    }

    // Sample persistent distress states as well as the event callbacks. A live
    // distress state cancels this interval and uses the same latch behavior.
    if (IsLiveDistressActive())
    {
        BlockNextLiverpoolPulse();
        return Plugin_Continue;
    }

    RunLocalGroupPulse();
    return Plugin_Continue;
}

void RunLocalGroupPulse()
{
    if (!g_bAllowLiverpoolPulse)
        return;

    if (GetFeatureStatus(FeatureType_Native, "L4D2_CommandABot") != FeatureStatus_Available)
        return;

    EndCurrentPulse();

    int groupCount = BuildLocalGroups();
    if (g_iCommonCount < 2)
        return;

    int clusteredCommons = 0;
    int moveCommands = 0;

    for (int i = 0; i < g_iCommonCount; i++)
    {
        int common = g_iCommonEntities[i];

        if (!IsLivingCommon(common))
            continue;

        int groupId = g_iCommonGroup[common];
        int partner = FindNearestLocalPartner(common, groupId);

        if (partner == -1 || !IsLivingCommon(partner))
            continue;

        clusteredCommons++;

        // Each common moves toward its nearest local group member. No shared
        // center or cross-map destination is calculated or stored.
        float targetPos[3];
        GetEntPropVector(partner, Prop_Send, "m_vecOrigin", targetPos);

        if (L4D2_CommandABot(common, 0, BOT_CMD_MOVE, targetPos))
        {
            g_hPulseCommandRefs.Push(EntIndexToEntRef(common));
            moveCommands++;
        }
    }

    if (moveCommands <= 0)
        return;

    g_hReleaseTimer = CreateTimer(
        PULSE_DURATION,
        Timer_EndLiverpoolPulse,
        _,
        TIMER_FLAG_NO_MAPCHANGE
    );

    PrintToServer(
        "[RBS LIVERPOOL] timer=30s groups=%d commons=%d moved=%d max_3d=%.0f max_z=%.0f",
        groupCount,
        clusteredCommons,
        moveCommands,
        LOCAL_GROUP_MAX_DISTANCE,
        LOCAL_GROUP_MAX_VERTICAL_DISTANCE
    );
}

int BuildLocalGroups()
{
    GatherLivingCommons();

    int groupCount = 0;

    // Greedy bounded-diameter clustering. A candidate joins only when it is
    // within the maximum distance of every existing member of that group.
    for (int i = 0; i < g_iCommonCount; i++)
    {
        int seed = g_iCommonEntities[i];

        if (g_bCommonGrouped[seed])
            continue;

        int groupId = groupCount++;
        g_bCommonGrouped[seed] = true;
        g_iCommonGroup[seed] = groupId;

        for (int j = i + 1; j < g_iCommonCount; j++)
        {
            int candidate = g_iCommonEntities[j];

            if (g_bCommonGrouped[candidate])
                continue;

            if (!CanJoinLocalGroup(candidate, groupId))
                continue;

            g_bCommonGrouped[candidate] = true;
            g_iCommonGroup[candidate] = groupId;
        }
    }

    return groupCount;
}

void GatherLivingCommons()
{
    g_iCommonCount = 0;

    int entity = -1;
    while ((entity = FindEntityByClassname(entity, COMMON_CLASSNAME)) != -1)
    {
        if (!IsLivingCommon(entity))
            continue;

        if (g_iCommonCount >= MAXENTITIES + 1)
            break;

        g_iCommonEntities[g_iCommonCount++] = entity;
        g_iCommonGroup[entity] = -1;
        g_bCommonGrouped[entity] = false;
        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", g_fCommonPositions[entity]);
    }
}

bool CanJoinLocalGroup(int candidate, int groupId)
{
    bool foundMember = false;

    for (int i = 0; i < g_iCommonCount; i++)
    {
        int member = g_iCommonEntities[i];
        if (g_iCommonGroup[member] != groupId)
            continue;

        foundMember = true;

        if (!IsWithinLocalGroupRange(candidate, member))
            return false;
    }

    return foundMember;
}

bool IsWithinLocalGroupRange(int first, int second)
{
    float verticalDistance = g_fCommonPositions[first][2] - g_fCommonPositions[second][2];
    if (verticalDistance < 0.0)
        verticalDistance = -verticalDistance;

    if (verticalDistance > LOCAL_GROUP_MAX_VERTICAL_DISTANCE)
        return false;

    // GetVectorDistance uses all three vector components, including Z.
    return GetVectorDistance(
        g_fCommonPositions[first],
        g_fCommonPositions[second]
    ) <= LOCAL_GROUP_MAX_DISTANCE;
}

int FindNearestLocalPartner(int entity, int groupId)
{
    int nearest = -1;
    float nearestDistance = LOCAL_GROUP_MAX_DISTANCE + 1.0;

    for (int i = 0; i < g_iCommonCount; i++)
    {
        int candidate = g_iCommonEntities[i];

        if (candidate == entity || g_iCommonGroup[candidate] != groupId)
            continue;

        if (!IsWithinLocalGroupRange(entity, candidate))
            continue;

        float distance = GetVectorDistance(
            g_fCommonPositions[entity],
            g_fCommonPositions[candidate]
        );

        if (distance < nearestDistance)
        {
            nearest = candidate;
            nearestDistance = distance;
        }
    }

    return nearest;
}

bool IsLivingCommon(int entity)
{
    if (entity <= MaxClients || entity > MAXENTITIES || !IsValidEntity(entity))
        return false;

    char classname[32];
    GetEntityClassname(entity, classname, sizeof(classname));

    if (!StrEqual(classname, COMMON_CLASSNAME, false))
        return false;

    if (HasEntProp(entity, Prop_Data, "m_iHealth")
        && GetEntProp(entity, Prop_Data, "m_iHealth") <= 0)
    {
        return false;
    }

    return true;
}

public Action Timer_EndLiverpoolPulse(Handle timer)
{
    if (timer != g_hReleaseTimer)
        return Plugin_Stop;

    g_hReleaseTimer = null;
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
        int entRef = g_hPulseCommandRefs.Get(i);
        int entity = EntRefToEntIndex(entRef);

        if (nativeAvailable && IsLivingCommon(entity))
            L4D2_CommandABot(entity, 0, BOT_CMD_RESET);
    }

    g_hPulseCommandRefs.Clear();
}

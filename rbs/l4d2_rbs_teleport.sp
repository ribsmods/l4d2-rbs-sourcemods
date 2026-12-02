#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <left4dhooks>

#define PLUGIN_NAME                 "l4d2_rbs_teleport"
#define PLUGIN_AUTHOR               "ribs"
#define PLUGIN_VERSION              "1.0.14"

#define GAMEDATA                    "l4d2_rbs_teleport"
#define SOUND_COUNTDOWN             "buttons/blip1.wav"

#define COUNTDOWN_SINGLE_REAL       5.0
#define COUNTDOWN_BASE              60.0
#define RETRY_INTERVAL              5.0
#define MAX_RETRY_TRIES             3
#define TARGET_CAPTURE_DELAY        1.0
#define ELEVATOR_TOUCH_RADIUS       225.0
#define MAX_ESCAPE_DATA             16

static const char g_sOfficialStatsMaps[][] =
{
    "c1m1_hotel",
    "c1m2_streets",
    "c1m3_mall",
    "c1m4_atrium",
    "c2m1_highway",
    "c2m2_fairgrounds",
    "c2m3_coaster",
    "c2m4_barns",
    "c2m5_concert",
    "c3m1_plankcountry",
    "c3m2_swamp",
    "c3m3_shantytown",
    "c3m4_plantation",
    "c4m1_milltown_a",
    "c4m2_sugarmill_a",
    "c4m3_sugarmill_b",
    "c4m4_milltown_b",
    "c4m5_milltown_escape",
    "c5m1_waterfront_sndscape",
    "c5m1_waterfront",
    "c5m2_park",
    "c5m3_cemetery",
    "c5m4_quarter",
    "c5m5_bridge",
    "c6m1_riverbank",
    "c6m2_bedlam",
    "c6m3_port",
    "c7m1_docks",
    "c7m2_barge",
    "c7m3_port",
    "c8m1_apartment",
    "c8m2_subway",
    "c8m3_sewers",
    "c8m4_interior",
    "c8m5_rooftop",
    "c9m1_alleys",
    "c9m2_lots",
    "c10m1_caves",
    "c10m2_drainage",
    "c10m3_ranchhouse",
    "c10m4_mainstreet",
    "c10m5_houseboat",
    "c11m1_greenhouse",
    "c11m2_offices",
    "c11m3_garage",
    "c11m4_terminal",
    "c11m5_runway",
    "c12m1_hilltop",
    "c12m2_traintunnel",
    "c12m3_bridge",
    "c12m4_barn",
    "c12m5_cornfield",
    "c13m1_alpinecreek",
    "c13m2_southpinestream",
    "c13m3_memorialbridge",
    "c13m4_cutthroatcreek",
    "c14m1_junkyard",
    "c14m2_lighthouse"
};

enum CountdownMode
{
    Countdown_None = 0,
    Countdown_SafeArea,
    Countdown_Elevator,
    Countdown_Escape
}

enum ElevatorMapType
{
    Elevator_None = 0,
    Elevator_C1M1,
    Elevator_C1M4,
    Elevator_C3M1,
    Elevator_C4M2,
    Elevator_C4M3,
    Elevator_C5M2,
    Elevator_C6M3,
    Elevator_C7M3,
    Elevator_C8M4
}

Handle
    g_hTimer,
    g_hRetryTimer,
    g_hTargetCaptureTimer,
    g_hSDK_CTerrorPlayer_CleanupPlayerState,
    g_hSDK_TerrorNavMesh_GetLastCheckpoint,
    g_hSDK_Checkpoint_ContainsArea,
    g_hSDK_CDirectorChallengeMode_FindRescueAreaTrigger,
    g_hSDK_CBaseTrigger_IsTouching;

Address
    g_pTheCount;

ArrayList
    g_aEndNavArea,
    g_aRescueVehicle,
    g_aElevatorControl,
    g_aElevatorArea,
    g_aEscapeTrigger,
    g_aEscapeTriggerHammerId;

StringMap
    g_smButtonTriggerHammerId;

int
    g_iTheCount,
    g_iCountdown,
    g_iRetryTries,
    g_iChangelevel,
    g_iRescueVehicle,
    g_iTriggerFinale,
    g_iOff_m_flow,
    g_iCountdownStartSurvivors,
    g_iElevatorEntRef,
    g_iElevatorAreaEntRef,
    g_iEscapeEntRef,
    g_iTargetCaptureActivatorUserId;

CountdownMode
    g_iCountdownMode,
    g_iRetryMode,
    g_iTargetCaptureMode;

ElevatorMapType
    g_iElevatorMapType;

float
    g_fCountdownRemaining,
    g_fCountdownReduction,
    g_vMins[3],
    g_vMaxs[3],
    g_vOrigin[3],
    g_vSavedTeleportPos[3],
    g_vSavedTeleportAng[3],
    g_fSavedTeleportScore;

int
    g_iCountdownRosterUserId[MAXPLAYERS + 1];

bool
    // True once this starting-roster survivor has either entered the target
    // area or become unavailable. A consumed share is never restored.
    g_bCountdownEntered[MAXPLAYERS + 1],
    g_bMapStarted,
    g_bIsFinalMap,
    g_bSafeAreaTriggered,
    g_bIsSacrificeFinale,
    g_bFinaleVehicleReady,
    g_bElevatorTriggered,
    g_bElevatorUnlocked,
    g_bEscapeCompleted,
    g_bSavedTeleportTarget,
    g_bTargetCapturePending,
    g_bLateLoad;

enum struct Door
{
    int entRef;
    float m_flSpeed;
}

Door
    g_LastDoor;

methodmap TerrorNavArea
{
    public bool IsNull()
    {
        return view_as<Address>(this) == Address_Null;
    }

    public void Mins(float result[3])
    {
        result[0] = view_as<float>(LoadFromAddress(view_as<Address>(this) + view_as<Address>(4), NumberType_Int32));
        result[1] = view_as<float>(LoadFromAddress(view_as<Address>(this) + view_as<Address>(8), NumberType_Int32));
        result[2] = view_as<float>(LoadFromAddress(view_as<Address>(this) + view_as<Address>(12), NumberType_Int32));
    }

    public void Maxs(float result[3])
    {
        result[0] = view_as<float>(LoadFromAddress(view_as<Address>(this) + view_as<Address>(16), NumberType_Int32));
        result[1] = view_as<float>(LoadFromAddress(view_as<Address>(this) + view_as<Address>(20), NumberType_Int32));
        result[2] = view_as<float>(LoadFromAddress(view_as<Address>(this) + view_as<Address>(24), NumberType_Int32));
    }

    public void Center(float result[3])
    {
        float vMins[3];
        float vMaxs[3];
        this.Mins(vMins);
        this.Maxs(vMaxs);

        AddVectors(vMins, vMaxs, result);
        ScaleVector(result, 0.5);
    }

    public void FindRandomSpot(float result[3])
    {
        L4D_FindRandomSpot(view_as<int>(this), result);
    }

    property float m_flow
    {
        public get()
        {
            return view_as<float>(LoadFromAddress(view_as<Address>(this) + view_as<Address>(g_iOff_m_flow), NumberType_Int32));
        }
    }

    property int m_attributeFlags
    {
        public get()
        {
            return L4D_GetNavArea_AttributeFlags(view_as<Address>(this));
        }
    }

    property int m_spawnAttributes
    {
        public get()
        {
            return L4D_GetNavArea_SpawnAttributes(view_as<Address>(this));
        }
    }
};

public Plugin myinfo =
{
    name = PLUGIN_NAME,
    author = PLUGIN_AUTHOR,
    version = PLUGIN_VERSION
}

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, err_max, "Plugin only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    g_bLateLoad = late;
    return APLRes_Success;
}

public void OnPluginStart()
{
    InitData();

    g_aEndNavArea = new ArrayList();
    g_aRescueVehicle = new ArrayList();
    g_aElevatorControl = new ArrayList();
    g_aElevatorArea = new ArrayList();
    g_aEscapeTrigger = new ArrayList();
    g_aEscapeTriggerHammerId = new ArrayList();
    g_smButtonTriggerHammerId = new StringMap();

    HookEvent("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);
    HookEvent("map_transition", Event_RoundEnd, EventHookMode_PostNoCopy);
    HookEvent("finale_vehicle_leaving", Event_RoundEnd, EventHookMode_PostNoCopy);
    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("round_start_post_nav", Event_RoundStartPostNav, EventHookMode_PostNoCopy);
    HookEvent("finale_vehicle_ready", Event_FinaleVehicleReady, EventHookMode_PostNoCopy);

    // One-way countdown roster updates. These events may only shorten the
    // active countdown; returning from AFK, revives, and rescues never add time.
    HookEvent("player_bot_replace", Event_CountdownPlayerBotReplace, EventHookMode_Post);
    HookEvent("player_team", Event_CountdownPlayerTeam, EventHookMode_Post);
    HookEvent("player_disconnect", Event_CountdownPlayerDisconnect, EventHookMode_Pre);
    HookEvent("player_incapacitated", Event_CountdownPlayerUnavailable, EventHookMode_Post);
    HookEvent("player_death", Event_CountdownPlayerUnavailable, EventHookMode_Post);

    HookEntityOutput("trigger_finale", "FinaleStart", OnFinaleStart);

    if (g_bLateLoad)
    {
        g_bMapStarted = true;
        g_bIsFinalMap = L4D_IsMissionFinalMap();

        PrecacheSound(SOUND_COUNTDOWN, true);

        ResetPlugin();
        InitElevatorHooks();

        CreateTimer(6.5, tmrInitPlugin, _, TIMER_FLAG_NO_MAPCHANGE);
    }
}

public void OnMapStart()
{
    g_bMapStarted = true;
    PrecacheSound(SOUND_COUNTDOWN, true);
    g_bIsFinalMap = L4D_IsMissionFinalMap();

    ResetPlugin();
    InitElevatorHooks();
}

public void OnMapEnd()
{
    ResetPlugin();
    StopCountdownTimer();
    delete g_hRetryTimer;
    delete g_hTargetCaptureTimer;

    UnhookEndAreaEntity();
    UnhookElevatorEntity();

    g_iTheCount = 0;
    g_iChangelevel = 0;
    g_iRescueVehicle = 0;
    g_iTriggerFinale = 0;
    g_iElevatorEntRef = 0;
    g_iElevatorAreaEntRef = 0;
    g_iEscapeEntRef = 0;

    if (g_aEndNavArea != null)
        g_aEndNavArea.Clear();

    if (g_aRescueVehicle != null)
        g_aRescueVehicle.Clear();

    if (g_aElevatorControl != null)
        g_aElevatorControl.Clear();

    if (g_aElevatorArea != null)
        g_aElevatorArea.Clear();

    if (g_aEscapeTrigger != null)
        g_aEscapeTrigger.Clear();

    if (g_aEscapeTriggerHammerId != null)
        g_aEscapeTriggerHammerId.Clear();

    if (g_smButtonTriggerHammerId != null)
        g_smButtonTriggerHammerId.Clear();

    g_bMapStarted = false;
}

void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ResetPlugin();
    InitElevatorHooks();
}

void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    ResetPlugin();
    StopCountdownTimer();
    delete g_hRetryTimer;
    delete g_hTargetCaptureTimer;
}

void Event_RoundStartPostNav(Event event, const char[] name, bool dontBroadcast)
{
    CreateTimer(6.5, tmrInitPlugin, _, TIMER_FLAG_NO_MAPCHANGE);
}

void Event_FinaleVehicleReady(Event event, const char[] name, bool dontBroadcast)
{
    g_bFinaleVehicleReady = true;
}

void Event_CountdownPlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
    ReduceCountdownForUnavailableUserId(event.GetInt("player"));
}

void Event_CountdownPlayerTeam(Event event, const char[] name, bool dontBroadcast)
{
    if (event.GetInt("oldteam") == 2 && event.GetInt("team") != 2)
        ReduceCountdownForUnavailableUserId(event.GetInt("userid"));
}

Action Event_CountdownPlayerDisconnect(Event event, const char[] name, bool dontBroadcast)
{
    ReduceCountdownForUnavailableUserId(event.GetInt("userid"));
    return Plugin_Continue;
}

void Event_CountdownPlayerUnavailable(Event event, const char[] name, bool dontBroadcast)
{
    ReduceCountdownForUnavailableUserId(event.GetInt("userid"));
}

Action tmrInitPlugin(Handle timer)
{
    InitPlugin();
    return Plugin_Stop;
}

void InitPlugin()
{
    if (!g_bMapStarted)
        return;

    if (!g_bIsFinalMap)
        g_bFinaleVehicleReady = true;

    if (GetNavAreaCount() && FindEndNavAreas())
    {
        UnhookEndAreaEntity();
        HookEndAreaEntity();
        FindSafeRoomDoors();
    }
}

void ResetPlugin()
{
    g_bSafeAreaTriggered = false;
    g_bIsSacrificeFinale = false;
    g_bFinaleVehicleReady = false;
    g_bElevatorTriggered = false;
    g_bElevatorUnlocked = false;
    g_bEscapeCompleted = false;
    StopRetryTimer();
    g_iElevatorEntRef = 0;
    g_iElevatorAreaEntRef = 0;
    g_iEscapeEntRef = 0;
    ResetCountdownState();
}

void ResetCountdownState()
{
    CancelTeleportTargetCapture();

    g_iCountdownMode = Countdown_None;
    g_iCountdownStartSurvivors = 0;
    g_iCountdown = 0;
    g_fCountdownRemaining = 0.0;
    g_fCountdownReduction = 0.0;
    ClearCountdownEntrants();
}

void ResetRetryState()
{
    g_iRetryMode = Countdown_None;
    g_iRetryTries = 0;
    g_bSavedTeleportTarget = false;
    g_vSavedTeleportPos = NULL_VECTOR;
    g_vSavedTeleportAng = NULL_VECTOR;
    g_fSavedTeleportScore = -1.0;
}

void StopRetryTimer()
{
    delete g_hRetryTimer;
    g_hRetryTimer = null;
    CancelTeleportTargetCapture();
    ResetRetryState();
}

void ClearCountdownEntrants()
{
    for (int i = 1; i <= MaxClients; i++)
    {
        g_iCountdownRosterUserId[i] = 0;
        g_bCountdownEntered[i] = false;
    }
}

void StopCountdownTimer()
{
    if (g_hTimer != null)
    {
        delete g_hTimer;
        g_hTimer = null;
    }
}

void OnFinaleStart(const char[] output, int caller, int activator, float delay)
{
    if (!g_bIsFinalMap || IsValidEntRef(g_iTriggerFinale))
        return;

    g_iTriggerFinale = EntIndexToEntRef(caller);
    g_bIsSacrificeFinale = !!GetEntProp(caller, Prop_Data, "m_bIsSacrificeFinale");

    if (g_bIsSacrificeFinale)
        UnhookRescueVehicleTriggers();
}

bool FindEndNavAreas()
{
    if (g_aEndNavArea.Length)
        return true;

    int spawnAttributes;
    TerrorNavArea area;

    Address pLastCheckpoint = Address_Null;
    if (!g_bIsFinalMap)
    {
        Address pNavMesh = L4D_GetPointer(POINTER_NAVMESH);
        if (pNavMesh != Address_Null)
            pLastCheckpoint = SDKCall(g_hSDK_TerrorNavMesh_GetLastCheckpoint, pNavMesh);
    }

    Address pTheNavAreas = view_as<Address>(LoadFromAddress(g_pTheCount + view_as<Address>(4), NumberType_Int32));
    if (pTheNavAreas == Address_Null)
        SetFailState("Failed to find address: TheNavAreas");

    for (int i; i < g_iTheCount; i++)
    {
        if ((area = view_as<TerrorNavArea>(LoadFromAddress(pTheNavAreas + view_as<Address>(i * 4), NumberType_Int32))).IsNull())
            continue;

        if (area.m_flow == -9999.0)
            continue;

        if (area.m_attributeFlags & NAV_BASE_OUTSIDE_WORLD)
            continue;

        spawnAttributes = area.m_spawnAttributes;
        if (g_bIsFinalMap)
        {
            if (spawnAttributes & NAV_SPAWN_RESCUE_VEHICLE)
                g_aEndNavArea.Push(area);
        }
        else
        {
            if ((spawnAttributes & NAV_SPAWN_CHECKPOINT) == 0 || (spawnAttributes & NAV_SPAWN_DESTROYED_DOOR))
                continue;

            if (pLastCheckpoint == Address_Null
            ||  SDKCall(g_hSDK_Checkpoint_ContainsArea, pLastCheckpoint, area))
            {
                g_aEndNavArea.Push(area);
            }
        }
    }

    return g_aEndNavArea.Length > 0;
}

void HookEndAreaEntity()
{
    g_iChangelevel = 0;
    g_iTriggerFinale = 0;
    g_iRescueVehicle = 0;

    g_aRescueVehicle.Clear();

    g_vMins = NULL_VECTOR;
    g_vMaxs = NULL_VECTOR;
    g_vOrigin = NULL_VECTOR;

    int entity = INVALID_ENT_REFERENCE;
    if ((entity = FindEntityByClassname(MaxClients + 1, "info_changelevel")) == INVALID_ENT_REFERENCE)
        entity = FindEntityByClassname(MaxClients + 1, "trigger_changelevel");

    if (entity != INVALID_ENT_REFERENCE)
    {
        g_iChangelevel = EntIndexToEntRef(entity);
        GetBrushEntityVector(entity);
        HookSingleEntityOutput(entity, "OnStartTouch", OnStartTouch);
        HookSingleEntityOutput(entity, "OnEndTouch", OnEndTouch);
        return;
    }

    if (!g_bIsFinalMap)
        return;

    entity = FindEntityByClassname(MaxClients + 1, "trigger_finale");
    if (entity != INVALID_ENT_REFERENCE)
    {
        g_iTriggerFinale = EntIndexToEntRef(entity);
        g_bIsSacrificeFinale = !!GetEntProp(entity, Prop_Data, "m_bIsSacrificeFinale");
    }

    if (g_bIsSacrificeFinale)
        return;

    entity = MaxClients + 1;
    while ((entity = FindEntityByClassname(entity, "trigger_multiple")) != INVALID_ENT_REFERENCE)
    {
        if (GetEntProp(entity, Prop_Data, "m_iEntireTeam") != 2)
            continue;

        g_aRescueVehicle.Push(EntIndexToEntRef(entity));
        HookSingleEntityOutput(entity, "OnStartTouch", OnStartTouch);
        HookSingleEntityOutput(entity, "OnEndTouch", OnEndTouch);
    }

    if (g_aRescueVehicle.Length == 1)
    {
        g_iRescueVehicle = g_aRescueVehicle.Get(0);
        int rescueVehicle = EntRefToEntIndex(g_iRescueVehicle);
        if (rescueVehicle != INVALID_ENT_REFERENCE)
            GetBrushEntityVector(rescueVehicle);
    }
}

void UnhookEndAreaEntity()
{
    if (IsValidEntRef(g_iChangelevel))
    {
        int entity = EntRefToEntIndex(g_iChangelevel);
        UnhookSingleEntityOutput(entity, "OnStartTouch", OnStartTouch);
        UnhookSingleEntityOutput(entity, "OnEndTouch", OnEndTouch);
    }

    UnhookRescueVehicleTriggers();
}

void UnhookRescueVehicleTriggers()
{
    if (g_aRescueVehicle == null)
        return;

    int entRef;
    int count = g_aRescueVehicle.Length;
    for (int i; i < count; i++)
    {
        entRef = g_aRescueVehicle.Get(i);
        if (EntRefToEntIndex(entRef) != INVALID_ENT_REFERENCE)
        {
            int entity = EntRefToEntIndex(entRef);
            UnhookSingleEntityOutput(entity, "OnStartTouch", OnStartTouch);
            UnhookSingleEntityOutput(entity, "OnEndTouch", OnEndTouch);
        }
    }
}

void GetBrushEntityVector(int entity)
{
    GetEntPropVector(entity, Prop_Send, "m_vecMins", g_vMins);
    GetEntPropVector(entity, Prop_Send, "m_vecMaxs", g_vMaxs);
    GetEntPropVector(entity, Prop_Send, "m_vecOrigin", g_vOrigin);
}

void CalculateBoundingBoxSize(float vMins[3], float vMaxs[3], const float vOrigin[3])
{
    AddVectors(vOrigin, vMins, vMins);
    AddVectors(vOrigin, vMaxs, vMaxs);
}

void FindSafeRoomDoors()
{
    g_LastDoor.entRef = 0;
    g_LastDoor.m_flSpeed = 0.0;

    if (g_bIsFinalMap)
        return;

    if (!IsValidEntRef(g_iChangelevel))
        return;

    int ent = L4D_GetCheckpointLast();
    if (ent != -1)
    {
        g_LastDoor.entRef = EntIndexToEntRef(ent);
        g_LastDoor.m_flSpeed = GetEntPropFloat(ent, Prop_Data, "m_flSpeed");
    }
}

void OnStartTouch(const char[] output, int caller, int activator, float delay)
{
    if (g_bIsSacrificeFinale || !g_bFinaleVehicleReady || !IsEligibleRealSurvivor(activator))
        return;

    if (!PrepareEndAreaForTrigger(caller))
        return;

    if (!g_aEndNavArea.Length)
    {
        g_bSafeAreaTriggered = true;
        return;
    }

    if (!IsPlayerInEndArea(activator, false))
        return;

    if (!g_bSafeAreaTriggered)
    {
        g_bSafeAreaTriggered = true;
        StartNextAreaCountdown(Countdown_SafeArea, activator);
        return;
    }

    TryReduceCountdown(activator);
}

void OnEndTouch(const char[] output, int caller, int activator, float delay)
{
}

bool PrepareEndAreaForTrigger(int caller)
{
    static int value;
    if (!g_iChangelevel && !g_iRescueVehicle)
    {
        if (caller != SDKCall(g_hSDK_CDirectorChallengeMode_FindRescueAreaTrigger))
            return false;

        g_iRescueVehicle = EntIndexToEntRef(caller);
        GetBrushEntityVector(caller);

        value = 0;
        int entRef;
        int count = g_aRescueVehicle.Length;
        for (; value < count; value++)
        {
            if ((entRef = g_aRescueVehicle.Get(value)) != g_iRescueVehicle && EntRefToEntIndex(entRef) != INVALID_ENT_REFERENCE)
            {
                int entity = EntRefToEntIndex(entRef);
                UnhookSingleEntityOutput(entity, "OnStartTouch", OnStartTouch);
                UnhookSingleEntityOutput(entity, "OnEndTouch", OnEndTouch);
            }
        }

        float vMins[3];
        float vMaxs[3];
        float vOrigin[3];
        vMins = g_vMins;
        vMaxs = g_vMaxs;
        vOrigin = g_vOrigin;

        vMins[0] -= 33.0;
        vMins[1] -= 33.0;
        vMins[2] -= 33.0;
        vMaxs[0] += 33.0;
        vMaxs[1] += 33.0;
        vMaxs[2] += 33.0;
        CalculateBoundingBoxSize(vMins, vMaxs, vOrigin);

        value = 0;
        count = g_aEndNavArea.Length;
        while (value < count)
        {
            view_as<TerrorNavArea>(g_aEndNavArea.Get(value)).Center(vOrigin);
            if (!IsPosInArea(vOrigin, vMins, vMaxs))
            {
                g_aEndNavArea.Erase(value);
                count--;
            }
            else
                value++;
        }
    }

    return true;
}

bool IsOfficialStatsMap()
{
    char currentMap[64];
    GetCurrentMap(currentMap, sizeof currentMap);

    for (int i; i < sizeof g_sOfficialStatsMaps; i++)
    {
        if (strcmp(currentMap, g_sOfficialStatsMaps[i], false) == 0)
            return true;
    }

    return false;
}

void InitElevatorHooks()
{
    UnhookElevatorEntity();

    g_iElevatorEntRef = 0;
    g_iElevatorAreaEntRef = 0;
    g_iEscapeEntRef = 0;
    g_iElevatorMapType = Elevator_None;
    g_bElevatorTriggered = false;
    g_bElevatorUnlocked = false;

    if (g_aElevatorControl != null)
        g_aElevatorControl.Clear();

    if (g_aElevatorArea != null)
        g_aElevatorArea.Clear();

    if (g_aEscapeTrigger != null)
        g_aEscapeTrigger.Clear();

    DiscoverNextAreaTriggersFromLump();

    // Custom campaigns keep saferoom and finale escape teleports only.
    // Button/elevator teleport hooks are enabled exclusively on the same
    // official-map list used by l4d_stats.sp.
    if (IsOfficialStatsMap())
    {
        HookDiscoveredElevators();
        HookKnownElevatorFallbacks();
    }

    HookDiscoveredEscapeTriggers();
}

void UnhookElevatorEntity()
{
    if (g_aElevatorControl != null && g_aElevatorArea != null)
    {
        int count = g_aElevatorControl.Length;
        for (int i; i < count; i++)
        {
            int control = EntRefToEntIndex(g_aElevatorControl.Get(i));
            int area = EntRefToEntIndex(g_aElevatorArea.Get(i));

            if (control != INVALID_ENT_REFERENCE)
            {
                UnhookSingleEntityOutput(control, "OnUseLocked", OnElevatorLocked);
                UnhookSingleEntityOutput(control, "OnPressed", OnElevatorUnlocked);
                UnhookSingleEntityOutput(control, "OnStartTouch", OnElevatorAreaStartTouch);
                UnhookSingleEntityOutput(control, "OnTrigger", OnElevatorAreaStartTouch);
                UnhookSingleEntityOutput(control, "OnEntireTeamStartTouch", OnElevatorUnlocked);
            }

            if (area != INVALID_ENT_REFERENCE && area != control)
            {
                UnhookSingleEntityOutput(area, "OnStartTouch", OnElevatorAreaStartTouch);
                UnhookSingleEntityOutput(area, "OnTrigger", OnElevatorAreaStartTouch);
                UnhookSingleEntityOutput(area, "OnEntireTeamStartTouch", OnElevatorUnlocked);
            }
        }

        g_aElevatorControl.Clear();
        g_aElevatorArea.Clear();
    }

    if (g_aEscapeTrigger != null)
    {
        int count = g_aEscapeTrigger.Length;
        for (int i; i < count; i++)
        {
            int trigger = EntRefToEntIndex(g_aEscapeTrigger.Get(i));
            if (trigger == INVALID_ENT_REFERENCE)
                continue;

            UnhookSingleEntityOutput(trigger, "OnStartTouch", OnEscapeStartTouch);
            UnhookSingleEntityOutput(trigger, "OnTrigger", OnEscapeStartTouch);
            UnhookSingleEntityOutput(trigger, "OnEntireTeamStartTouch", OnEscapeEntireTeamStartTouch);
        }

        g_aEscapeTrigger.Clear();
    }
}

void DiscoverNextAreaTriggersFromLump()
{
    if (g_smButtonTriggerHammerId != null)
        g_smButtonTriggerHammerId.Clear();

    if (g_aEscapeTriggerHammerId != null)
        g_aEscapeTriggerHammerId.Clear();

    char classname[PLATFORM_MAX_PATH];
    char key[PLATFORM_MAX_PATH];
    char keyvalue[PLATFORM_MAX_PATH];
    char targetname[PLATFORM_MAX_PATH];
    char buttonTarget[PLATFORM_MAX_PATH];

    int hammerid;
    int startDisabled;
    bool hasEntireTeam;
    bool unlocksButton;

    EntityLumpEntry entry;
    for (int i, n = EntityLump.Length(); i < n; i++)
    {
        entry = EntityLump.Get(i);

        if (entry.GetNextKey("classname", classname, sizeof classname) == -1 || strcmp(classname, "trigger_multiple") != 0)
        {
            delete entry;
            continue;
        }

        targetname[0] = '\0';
        entry.GetNextKey("targetname", targetname, sizeof targetname);

        hammerid = 0;
        if (entry.GetNextKey("hammerid", keyvalue, sizeof keyvalue) != -1)
            hammerid = StringToInt(keyvalue);

        if (!hammerid)
        {
            delete entry;
            continue;
        }

        startDisabled = 0;
        hasEntireTeam = false;
        unlocksButton = false;
        buttonTarget[0] = '\0';

        for (int j = 0; j < entry.Length; j++)
        {
            entry.Get(j, key, sizeof key, keyvalue, sizeof keyvalue);

            if (strcmp(key, "StartDisabled") == 0)
            {
                startDisabled = StringToInt(keyvalue);
            }
            else if (strcmp(key, "OnEntireTeamStartTouch") == 0)
            {
                hasEntireTeam = true;

                if (StrContains(keyvalue, "unlock", false) != -1)
                {
                    CopyOutputTarget(keyvalue, buttonTarget, sizeof buttonTarget);
                    if (buttonTarget[0])
                        unlocksButton = true;
                }
            }
        }

        if (hasEntireTeam && unlocksButton)
        {
            SetButtonTriggerHammerId(buttonTarget, hammerid);
        }
        else if (hasEntireTeam && IsEscapeTriggerName(targetname, startDisabled))
        {
            SetEscapeTriggerHammerId(hammerid);
        }

        delete entry;
    }
}

bool IsEscapeTriggerName(const char[] targetname, int startDisabled)
{
    if (!targetname[0])
        return false;

    return startDisabled == 1
        || StrContains(targetname, "escape", false) != -1
        || strcmp(targetname, "trigger_heli", false) == 0
        || strcmp(targetname, "trigger_escape", false) == 0;
}

void CopyOutputTarget(const char[] output, char[] target, int maxlen)
{
    int len = strlen(output);
    int i;

    for (; i < len && i < maxlen - 1; i++)
    {
        if (output[i] == ',' || output[i] == 27)
            break;

        target[i] = output[i];
    }

    target[i] = '\0';
}

void SetButtonTriggerHammerId(const char[] buttonTarget, int hammerid)
{
    if (!buttonTarget[0] || !hammerid || g_smButtonTriggerHammerId == null)
        return;

    g_smButtonTriggerHammerId.SetValue(buttonTarget, hammerid, true);
}

void SetEscapeTriggerHammerId(int hammerid)
{
    if (!hammerid || g_aEscapeTriggerHammerId == null)
        return;

    if (g_aEscapeTriggerHammerId.FindValue(hammerid) == -1 && g_aEscapeTriggerHammerId.Length < MAX_ESCAPE_DATA)
        g_aEscapeTriggerHammerId.Push(hammerid);
}

void HookDiscoveredElevators()
{
    if (g_smButtonTriggerHammerId == null)
        return;

    char targetname[64];
    int triggerHammerId;
    int trigger;

    int entity = -1;
    while ((entity = FindEntityByClassname(entity, "func_button")) != INVALID_ENT_REFERENCE)
    {
        GetEntPropString(entity, Prop_Data, "m_iName", targetname, sizeof targetname);
        if (!targetname[0])
            continue;

        if (!g_smButtonTriggerHammerId.GetValue(targetname, triggerHammerId))
            continue;

        trigger = FindEntityByHammerid(triggerHammerId);
        if (trigger == -1)
            continue;

        AddElevatorHook(entity, trigger, false);
    }
}

void HookDiscoveredEscapeTriggers()
{
    if (g_aEscapeTriggerHammerId == null)
        return;

    int trigger;
    int count = g_aEscapeTriggerHammerId.Length;
    for (int i; i < count; i++)
    {
        trigger = FindEntityByHammerid(g_aEscapeTriggerHammerId.Get(i));
        if (trigger == -1)
            continue;

        AddEscapeHook(trigger);
    }
}

void HookKnownElevatorFallbacks()
{
    char currentMap[64];
    GetCurrentMap(currentMap, sizeof currentMap);

    int entity = -1;
    if (strcmp(currentMap, "c1m1_hotel") == 0)
    {
        entity = FindByClassTargetName("func_button", "elevator_button");
        g_iElevatorMapType = Elevator_C1M1;
    }
    else if (strcmp(currentMap, "c1m4_atrium") == 0)
    {
        entity = FindByClassTargetName("func_button", "button_elev_3rdfloor");
        g_iElevatorMapType = Elevator_C1M4;
    }
    else if (strcmp(currentMap, "c3m1_plankcountry") == 0)
    {
        entity = FindByClassTargetName("func_button", "ferry_tram_button");
        g_iElevatorMapType = Elevator_C3M1;
    }
    else if (strcmp(currentMap, "c4m2_sugarmill_a") == 0)
    {
        entity = FindByClassTargetName("func_button", "button_inelevator");
        g_iElevatorMapType = Elevator_C4M2;
    }
    else if (strcmp(currentMap, "c4m3_sugarmill_b") == 0)
    {
        entity = FindByClassTargetName("func_button", "button_inelevator");
        g_iElevatorMapType = Elevator_C4M3;
    }
    else if (strcmp(currentMap, "c5m2_park") == 0)
    {
        entity = FindByClassTargetName("trigger_multiple", "finale_decon_trigger");
        g_iElevatorMapType = Elevator_C5M2;

        if (entity != -1)
            AddElevatorHook(entity, entity, true);

        return;
    }
    else if (strcmp(currentMap, "c6m3_port") == 0)
    {
        entity = FindByClassTargetName("func_button", "generator_elevator_button");
        g_iElevatorMapType = Elevator_C6M3;
    }
    else if (strcmp(currentMap, "c7m3_port") == 0)
    {
        entity = FindByClassTargetName("func_button", "bridge_start_button");
        g_iElevatorMapType = Elevator_C7M3;
    }
    else if (strcmp(currentMap, "c8m4_interior") == 0)
    {
        entity = FindByClassTargetName("func_button", "elevator_button");
        g_iElevatorMapType = Elevator_C8M4;
    }

    if (entity != -1)
        AddElevatorHook(entity, entity, false);
}

void AddElevatorHook(int control, int area, bool areaIsControl)
{
    if (control == -1 || g_aElevatorControl == null || g_aElevatorArea == null)
        return;

    int controlRef = EntIndexToEntRef(control);
    if (g_aElevatorControl.FindValue(controlRef) != -1)
        return;

    if (area == -1)
        area = control;

    int areaRef = EntIndexToEntRef(area);

    g_aElevatorControl.Push(controlRef);
    g_aElevatorArea.Push(areaRef);

    if (area != control)
    {
        HookSingleEntityOutput(area, "OnStartTouch", OnElevatorAreaStartTouch);
        HookSingleEntityOutput(area, "OnTrigger", OnElevatorAreaStartTouch);
        HookSingleEntityOutput(area, "OnEntireTeamStartTouch", OnElevatorUnlocked);
    }

    if (areaIsControl)
    {
        HookSingleEntityOutput(control, "OnStartTouch", OnElevatorAreaStartTouch);
        HookSingleEntityOutput(control, "OnTrigger", OnElevatorAreaStartTouch);
        HookSingleEntityOutput(control, "OnEntireTeamStartTouch", OnElevatorUnlocked);
    }
    else
    {
        HookSingleEntityOutput(control, "OnUseLocked", OnElevatorLocked);
        HookSingleEntityOutput(control, "OnPressed", OnElevatorUnlocked);
    }
}

void AddEscapeHook(int trigger)
{
    if (trigger == -1 || g_aEscapeTrigger == null)
        return;

    int triggerRef = EntIndexToEntRef(trigger);
    if (g_aEscapeTrigger.FindValue(triggerRef) != -1)
        return;

    g_aEscapeTrigger.Push(triggerRef);

    HookSingleEntityOutput(trigger, "OnStartTouch", OnEscapeStartTouch);
    HookSingleEntityOutput(trigger, "OnTrigger", OnEscapeStartTouch);
    HookSingleEntityOutput(trigger, "OnEntireTeamStartTouch", OnEscapeEntireTeamStartTouch);
}

int FindEntityByHammerid(int hammerid)
{
    int maxEnts = GetMaxEntities();
    for (int i = MaxClients + 1; i <= maxEnts; i++)
    {
        if (IsValidEntity(i) && GetEntProp(i, Prop_Data, "m_iHammerID") == hammerid)
            return i;
    }

    return -1;
}

int FindElevatorAreaForControl(int control)
{
    if (g_aElevatorControl == null || g_aElevatorArea == null)
        return control;

    int controlRef = EntIndexToEntRef(control);
    int index = g_aElevatorControl.FindValue(controlRef);
    if (index == -1)
        return control;

    int area = EntRefToEntIndex(g_aElevatorArea.Get(index));
    return area != INVALID_ENT_REFERENCE ? area : control;
}

int FindElevatorControlForArea(int area)
{
    if (g_aElevatorControl == null || g_aElevatorArea == null)
        return area;

    int areaRef = EntIndexToEntRef(area);
    int count = g_aElevatorArea.Length;
    for (int i; i < count; i++)
    {
        if (g_aElevatorArea.Get(i) != areaRef)
            continue;

        int control = EntRefToEntIndex(g_aElevatorControl.Get(i));
        return control != INVALID_ENT_REFERENCE ? control : area;
    }

    return area;
}

void OnElevatorAreaStartTouch(const char[] output, int caller, int activator, float delay)
{
    if (g_bElevatorUnlocked || g_bElevatorTriggered || !IsEligibleRealSurvivor(activator))
        return;

    int control = FindElevatorControlForArea(caller);
    g_iElevatorEntRef = EntIndexToEntRef(control);
    g_iElevatorAreaEntRef = EntIndexToEntRef(caller);

    g_bElevatorTriggered = true;
    StartNextAreaCountdown(Countdown_Elevator, activator);
}

void OnElevatorLocked(const char[] output, int caller, int activator, float delay)
{
    if (g_bElevatorUnlocked || g_bElevatorTriggered || !IsEligibleRealSurvivor(activator))
        return;

    int area = FindElevatorAreaForControl(caller);
    g_iElevatorEntRef = EntIndexToEntRef(caller);
    g_iElevatorAreaEntRef = EntIndexToEntRef(area);

    g_bElevatorTriggered = true;
    StartNextAreaCountdown(Countdown_Elevator, activator);
}

void OnElevatorUnlocked(const char[] output, int caller, int activator, float delay)
{
    g_bElevatorUnlocked = true;

    if (g_iCountdownMode == Countdown_Elevator)
    {
        StopCountdownTimer();
        ResetCountdownState();
    }

    if (g_iRetryMode == Countdown_Elevator)
        StopRetryTimer();
}

void OnEscapeStartTouch(const char[] output, int caller, int activator, float delay)
{
    if (g_bIsSacrificeFinale || !g_bFinaleVehicleReady || !IsEligibleRealSurvivor(activator))
        return;

    if (!IsClientInNextAreaEntity(activator, EntIndexToEntRef(caller)))
        return;

    g_iEscapeEntRef = EntIndexToEntRef(caller);
    StartNextAreaCountdown(Countdown_Escape, activator);
}

void OnEscapeEntireTeamStartTouch(const char[] output, int caller, int activator, float delay)
{
    if (g_iEscapeEntRef != EntIndexToEntRef(caller))
        return;

    g_bEscapeCompleted = true;

    if (g_iCountdownMode == Countdown_Escape)
    {
        StopCountdownTimer();
        ResetCountdownState();
    }

    if (g_iRetryMode == Countdown_Escape)
        StopRetryTimer();
}

void StartNextAreaCountdown(CountdownMode mode, int activator)
{
    if (g_iRetryMode != Countdown_None)
    {
        if (g_iRetryMode == mode && !IsRetryCompleted(mode))
            ScheduleTeleportTargetCapture(mode, activator);

        return;
    }

    if (g_iCountdownMode != Countdown_None)
    {
        TryReduceCountdown(activator);
        return;
    }

    g_iCountdownMode = mode;
    g_iCountdownStartSurvivors = BuildCountdownRoster();

    if (g_iCountdownStartSurvivors <= 1)
    {
        g_fCountdownRemaining = COUNTDOWN_SINGLE_REAL;
        g_fCountdownReduction = 0.0;
    }
    else
    {
        g_fCountdownRemaining = COUNTDOWN_BASE;
        g_fCountdownReduction = COUNTDOWN_BASE / float(g_iCountdownStartSurvivors - 1);
    }

    int entered = MarkCurrentCountdownEntrants(mode, activator);
    ScheduleTeleportTargetCapture(mode, activator);

    if (g_iCountdownStartSurvivors > 1 && g_fCountdownReduction > 0.0 && entered > 1)
    {
        g_fCountdownRemaining -= g_fCountdownReduction * float(entered - 1);
        if (g_fCountdownRemaining < 0.0)
            g_fCountdownRemaining = 0.0;
    }

    StopCountdownTimer();

    if (g_fCountdownRemaining <= 0.0)
    {
        if (!g_bTargetCapturePending)
        {
            FinishCountdown();
            return;
        }

        g_fCountdownRemaining = 0.0;
    }

    ShowCountdown();
    g_hTimer = CreateTimer(1.0, tmrCountdown, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
}

int BuildCountdownRoster()
{
    ClearCountdownEntrants();

    int count;
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsEligibleRealSurvivor(client))
            continue;

        int userId = GetClientUserId(client);
        if (userId <= 0)
            continue;

        // Store the immutable userid rather than relying on the client slot,
        // which can later be reused after a disconnect.
        g_iCountdownRosterUserId[client] = userId;
        count++;
    }

    return count;
}

int FindCountdownRosterSlot(int userId)
{
    if (userId <= 0)
        return 0;

    for (int slot = 1; slot <= MaxClients; slot++)
    {
        if (g_iCountdownRosterUserId[slot] == userId)
            return slot;
    }

    return 0;
}

int MarkCurrentCountdownEntrants(CountdownMode mode, int activator)
{
    int count;

    for (int slot = 1; slot <= MaxClients; slot++)
    {
        int userId = g_iCountdownRosterUserId[slot];
        if (userId <= 0 || g_bCountdownEntered[slot])
            continue;

        int client = GetClientOfUserId(userId);
        if (!IsEligibleRealSurvivor(client) || !IsClientInCountdownArea(client, mode))
            continue;

        g_bCountdownEntered[slot] = true;
        count++;
    }

    // Keep the original activator fallback for unusual trigger timing where
    // the output fires before the area test reports that the player is inside.
    if (IsEligibleRealSurvivor(activator))
    {
        int slot = FindCountdownRosterSlot(GetClientUserId(activator));
        if (slot && !g_bCountdownEntered[slot])
        {
            g_bCountdownEntered[slot] = true;
            count++;
        }
    }

    return count;
}

void TryReduceCountdown(int client)
{
    if (g_iCountdownMode == Countdown_None || !IsEligibleRealSurvivor(client))
        return;

    if (!IsClientInCountdownArea(client, g_iCountdownMode))
        return;

    int slot = FindCountdownRosterSlot(GetClientUserId(client));
    if (!slot || g_bCountdownEntered[slot])
        return;

    g_bCountdownEntered[slot] = true;
    ApplyCountdownReduction();
}

void ReduceCountdownForUnavailableUserId(int userId)
{
    if (g_iCountdownMode == Countdown_None)
        return;

    int slot = FindCountdownRosterSlot(userId);
    if (!slot || g_bCountdownEntered[slot])
        return;

    // Consume this starting-roster survivor's share once. A later AFK return,
    // revive, rescue, reconnect, or team return deliberately does not undo it.
    g_bCountdownEntered[slot] = true;
    ApplyCountdownReduction();
}

void ApplyCountdownReduction()
{
    if (g_iCountdownStartSurvivors <= 1 || g_fCountdownReduction <= 0.0)
        return;

    g_fCountdownRemaining -= g_fCountdownReduction;
    if (g_fCountdownRemaining < 0.0)
        g_fCountdownRemaining = 0.0;

    if (g_fCountdownRemaining <= 0.0)
    {
        if (g_bTargetCapturePending)
        {
            g_fCountdownRemaining = 0.0;
            ShowCountdown();
        }
        else
        {
            FinishCountdown();
        }

        return;
    }

    ShowCountdown();
}

Action tmrCountdown(Handle timer)
{
    if (timer != g_hTimer)
        return Plugin_Stop;

    if (g_iCountdownMode == Countdown_None)
    {
        g_hTimer = null;
        return Plugin_Stop;
    }

    if (g_iCountdownMode == Countdown_Elevator && g_bElevatorUnlocked)
    {
        g_hTimer = null;
        ResetCountdownState();
        return Plugin_Stop;
    }

    // Reuse the existing countdown timer: no additional repeating timer is needed.
    // For saferoom teleports, retain the real survivor position closest to the
    // center of the ending changelevel trigger.
    if (g_iCountdownMode == Countdown_SafeArea)
        UpdateSafeAreaTeleportTarget();

    g_fCountdownRemaining -= 1.0;
    if (g_fCountdownRemaining <= 0.0)
    {
        if (g_bTargetCapturePending)
        {
            g_fCountdownRemaining = 0.0;
            return Plugin_Continue;
        }

        FinishCountdown(true);
        return Plugin_Stop;
    }

    ShowCountdown();
    return Plugin_Continue;
}

void ShowCountdown()
{
    g_iCountdown = RoundToCeil(g_fCountdownRemaining);
    PrintHintToSurvivor("Teleport in %d seconds", g_iCountdown);
    EmitSoundToSurvivor(SOUND_COUNTDOWN, SOUND_FROM_PLAYER, SNDCHAN_STATIC, SNDLEVEL_NORMAL, SND_NOFLAGS, SNDVOL_NORMAL, SNDPITCH_NORMAL, -1, NULL_VECTOR, NULL_VECTOR, true, 0.0);
}

void FinishCountdown(bool fromCountdownTimer = false)
{
    CountdownMode mode = g_iCountdownMode;

    if (fromCountdownTimer)
    {
        g_hTimer = null;
    }
    else
    {
        StopCountdownTimer();
    }

    ResetCountdownState();

    PerformNextAreaAction(mode);
    StartRetryTimer(mode);
}

void PerformNextAreaAction(CountdownMode mode)
{
    if (mode == Countdown_SafeArea)
        PerformSafeAreaTeleport();
    else if (mode == Countdown_Elevator)
        PerformElevatorTeleport();
    else if (mode == Countdown_Escape)
        PerformEscapeTeleport();
}

void StartRetryTimer(CountdownMode mode)
{
    if (mode == Countdown_None || IsRetryCompleted(mode) || g_iRetryTries >= MAX_RETRY_TRIES)
        return;

    g_iRetryMode = mode;

    if (g_hRetryTimer == null)
        g_hRetryTimer = CreateTimer(RETRY_INTERVAL, tmrRetryNextAreaAction, _, TIMER_FLAG_NO_MAPCHANGE);
}

Action tmrRetryNextAreaAction(Handle timer)
{
    CountdownMode mode = g_iRetryMode;
    g_hRetryTimer = null;

    if (!g_bMapStarted || mode == Countdown_None || IsRetryCompleted(mode) || g_iRetryTries >= MAX_RETRY_TRIES)
    {
        ResetRetryState();
        return Plugin_Stop;
    }

    g_iRetryTries++;

    RefreshTeleportTarget(mode);
    PerformNextAreaAction(mode);

    if (g_iRetryMode == mode && !IsRetryCompleted(mode) && g_iRetryTries < MAX_RETRY_TRIES)
        StartRetryTimer(mode);
    else if (IsRetryCompleted(mode) || g_iRetryTries >= MAX_RETRY_TRIES)
        ResetRetryState();

    return Plugin_Stop;
}

bool IsRetryCompleted(CountdownMode mode)
{
    if (mode == Countdown_Elevator)
        return g_bElevatorUnlocked;

    if (mode == Countdown_Escape)
        return g_bEscapeCompleted;

    return false;
}

void PerformSafeAreaTeleport()
{
    if (!g_bSavedTeleportTarget)
    {
        int anchor = FindSafeAreaAnchor();
        if (!anchor)
            return;

        SaveTeleportTargetFromClient(anchor);
    }

    if (!g_bSavedTeleportTarget)
        return;

    if (!g_bIsFinalMap)
        CloseLastSafeDoor();

    CreateTimer(0.5, tmrTeleportToSafeArea, _, TIMER_FLAG_NO_MAPCHANGE);
}

Action tmrTeleportToSafeArea(Handle timer)
{
    TeleportToSafeArea();
    return Plugin_Stop;
}

void TeleportToSafeArea()
{
    if (!g_aEndNavArea.Length)
        return;

    int anchor;
    if (!g_bSavedTeleportTarget)
    {
        anchor = FindSafeAreaAnchor();
        if (!anchor)
            return;

        SaveTeleportTargetFromClient(anchor);
    }

    RemoveInfecteds();
    ReleaseHeldSurvivors();
    RemoveSpecialInfected();

    TeleportSurvivorsToSavedTarget(true);
}

void PerformElevatorTeleport()
{
    int anchor;
    if (!g_bSavedTeleportTarget)
    {
        anchor = FindElevatorAnchor();
        if (!anchor)
            return;

        SaveTeleportTargetFromClient(anchor);
    }

    ReleaseHeldSurvivors();
    RemoveSpecialInfected();
    ActivateElevator();
    TeleportSurvivorsToSavedTarget(false);
}

void PerformEscapeTeleport()
{
    int anchor;
    if (!g_bSavedTeleportTarget)
    {
        anchor = FindEscapeAnchor();
        if (!anchor)
            return;

        SaveTeleportTargetFromClient(anchor);
    }

    ReleaseHeldSurvivors();
    RemoveSpecialInfected();
    TeleportSurvivorsToSavedTarget(false);
}

void ScheduleTeleportTargetCapture(CountdownMode mode, int activator)
{
    CancelTeleportTargetCapture();

    g_iTargetCaptureMode = mode;
    g_iTargetCaptureActivatorUserId = IsClientInGameSafe(activator) ? GetClientUserId(activator) : 0;
    g_bTargetCapturePending = true;
    g_bSavedTeleportTarget = false;
    g_fSavedTeleportScore = -1.0;

    g_hTargetCaptureTimer = CreateTimer(TARGET_CAPTURE_DELAY, tmrCaptureTeleportTarget, _, TIMER_FLAG_NO_MAPCHANGE);
}

void CancelTeleportTargetCapture()
{
    delete g_hTargetCaptureTimer;
    g_hTargetCaptureTimer = null;
    g_bTargetCapturePending = false;
    g_iTargetCaptureMode = Countdown_None;
    g_iTargetCaptureActivatorUserId = 0;
}

Action tmrCaptureTeleportTarget(Handle timer)
{
    g_hTargetCaptureTimer = null;

    CountdownMode mode = g_iTargetCaptureMode;
    int activator = GetClientOfUserId(g_iTargetCaptureActivatorUserId);

    g_bTargetCapturePending = false;
    g_iTargetCaptureMode = Countdown_None;
    g_iTargetCaptureActivatorUserId = 0;

    if (mode == Countdown_None || IsRetryCompleted(mode))
        return Plugin_Stop;

    if (g_iCountdownMode == mode || g_iRetryMode == mode)
        SaveTeleportTarget(mode, activator);

    if (g_iCountdownMode == mode && g_fCountdownRemaining <= 0.0)
        FinishCountdown();

    return Plugin_Stop;
}

void SaveTeleportTarget(CountdownMode mode, int activator)
{
    if (mode == Countdown_SafeArea)
    {
        if (!UpdateSafeAreaTeleportTarget()
        &&  IsEligibleRealSurvivor(activator)
        &&  IsPlayerInEndArea(activator, false))
        {
            SaveTeleportTargetFromClient(activator);
        }

        return;
    }

    int anchor = FindAnchorForMode(mode);

    if (!anchor && IsAliveSurvivor(activator) && IsClientInCountdownArea(activator, mode))
        anchor = activator;

    if (anchor)
        SaveTeleportTargetFromClient(anchor);
}

void RefreshTeleportTarget(CountdownMode mode)
{
    if (mode == Countdown_SafeArea)
    {
        UpdateSafeAreaTeleportTarget();
        return;
    }

    int anchor = FindAnchorForMode(mode);
    if (anchor)
        SaveTeleportTargetFromClient(anchor);
}

int FindAnchorForMode(CountdownMode mode)
{
    if (mode == Countdown_SafeArea)
        return FindSafeAreaAnchor();

    if (mode == Countdown_Elevator)
        return FindElevatorAnchor();

    if (mode == Countdown_Escape)
        return FindEscapeAnchor();

    return 0;
}

bool UpdateSafeAreaTeleportTarget()
{
    int triggerRef = IsValidEntRef(g_iChangelevel) ? g_iChangelevel : g_iRescueVehicle;

    float center[3];
    if (!GetEntityCenter(triggerRef, center))
        return false;

    int best;
    float bestDist = -1.0;
    float pos[3];
    float dist;

    // Prefer a real, standing survivor. The countdown itself is started by a
    // real survivor, so this normally avoids selecting a bot lingering in the
    // doorway as the teleport anchor.
    for (int i = 1; i <= MaxClients; i++)
    {
        if (!IsEligibleRealSurvivor(i) || !IsPlayerInEndArea(i, false))
            continue;

        GetClientAbsOrigin(i, pos);
        dist = GetVectorDistance(center, pos, true);

        if (!best || dist < bestDist)
        {
            best = i;
            bestDist = dist;
        }
    }

    // Fallback for edge cases where only bots or an incapacitated survivor
    // remain inside the ending area.
    if (!best)
    {
        for (int i = 1; i <= MaxClients; i++)
        {
            if (!IsAliveSurvivor(i) || !IsPlayerInEndArea(i, false))
                continue;

            GetClientAbsOrigin(i, pos);
            dist = GetVectorDistance(center, pos, true);

            if (!best || dist < bestDist)
            {
                best = i;
                bestDist = dist;
            }
        }
    }

    if (!best)
        return false;

    // Keep the best position seen during the whole countdown. Because the
    // reference is the trigger center, a player walking farther into the
    // saferoom replaces an earlier doorway-adjacent sample.
    if (g_bSavedTeleportTarget
    &&  g_fSavedTeleportScore >= 0.0
    &&  bestDist >= g_fSavedTeleportScore)
    {
        return true;
    }

    GetClientAbsOrigin(best, g_vSavedTeleportPos);
    GetClientAbsAngles(best, g_vSavedTeleportAng);
    g_fSavedTeleportScore = bestDist;
    g_bSavedTeleportTarget = true;
    return true;
}

void SaveTeleportTargetFromClient(int client)
{
    if (!IsAliveSurvivor(client))
        return;

    GetClientAbsOrigin(client, g_vSavedTeleportPos);
    GetClientAbsAngles(client, g_vSavedTeleportAng);
    g_bSavedTeleportTarget = true;
}

int FindSafeAreaAnchor()
{
    int triggerRef = IsValidEntRef(g_iChangelevel) ? g_iChangelevel : g_iRescueVehicle;
    return FindClosestSurvivorToEntity(triggerRef, true);
}

int FindElevatorAnchor()
{
    int areaRef = IsValidEntRef(g_iElevatorAreaEntRef) ? g_iElevatorAreaEntRef : g_iElevatorEntRef;
    return FindClosestSurvivorToAreaEntity(areaRef);
}

int FindEscapeAnchor()
{
    return FindClosestSurvivorToAreaEntity(g_iEscapeEntRef);
}

int FindClosestSurvivorToAreaEntity(int entRef)
{
    float center[3];
    if (!GetEntityCenter(entRef, center))
        return 0;

    int best = FindClosestSurvivorToAreaPosition(center, entRef, true, true);
    if (best)
        return best;

    best = FindClosestSurvivorToAreaPosition(center, entRef, false, true);
    if (best)
        return best;

    return FindClosestSurvivorToAreaPosition(center, entRef, false, false);
}

int FindClosestSurvivorToAreaPosition(const float center[3], int entRef, bool requireInside, bool requireNotIncap)
{
    int best;
    float bestDist = -1.0;
    float pos[3];
    float dist;

    for (int i = 1; i <= MaxClients; i++)
    {
        if (!IsAliveSurvivor(i))
            continue;

        if (requireNotIncap && IsSurvivorIncapacitated(i))
            continue;

        if (requireInside && !IsClientInNextAreaEntity(i, entRef))
            continue;

        GetClientAbsOrigin(i, pos);
        dist = GetVectorDistance(center, pos, true);

        if (!best || dist < bestDist)
        {
            best = i;
            bestDist = dist;
        }
    }

    return best;
}

int FindClosestSurvivorToEntity(int entRef, bool requireEndArea)
{
    float center[3];
    if (!GetEntityCenter(entRef, center))
        return 0;

    int best = FindClosestSurvivorToPosition(center, requireEndArea, true);
    if (best)
        return best;

    return FindClosestSurvivorToPosition(center, requireEndArea, false);
}

int FindClosestSurvivorToPosition(const float center[3], bool requireEndArea, bool requireNotIncap)
{
    int best;
    float bestDist = -1.0;
    float pos[3];
    float dist;

    for (int i = 1; i <= MaxClients; i++)
    {
        if (!IsAliveSurvivor(i))
            continue;

        if (requireNotIncap && IsSurvivorIncapacitated(i))
            continue;

        if (requireEndArea && !IsPlayerInEndArea(i, false))
            continue;

        GetClientAbsOrigin(i, pos);
        dist = GetVectorDistance(center, pos, true);

        if (!best || dist < bestDist)
        {
            best = i;
            bestDist = dist;
        }
    }

    return best;
}

bool GetEntityCenter(int entRef, float center[3])
{
    int entity = EntRefToEntIndex(entRef);
    if (entity == INVALID_ENT_REFERENCE)
        return false;

    float mins[3];
    float maxs[3];
    float origin[3];

    GetEntPropVector(entity, Prop_Send, "m_vecOrigin", origin);
    GetEntPropVector(entity, Prop_Send, "m_vecMins", mins);
    GetEntPropVector(entity, Prop_Send, "m_vecMaxs", maxs);

    center[0] = origin[0] + ((mins[0] + maxs[0]) * 0.5);
    center[1] = origin[1] + ((mins[1] + maxs[1]) * 0.5);
    center[2] = origin[2] + ((mins[2] + maxs[2]) * 0.5);

    return true;
}

void TeleportSurvivorsToSavedTarget(bool skipEndArea)
{
    if (!g_bSavedTeleportTarget)
        return;

    for (int i = 1; i <= MaxClients; i++)
    {
        if (!IsAliveSurvivor(i))
            continue;

        if (skipEndArea && IsPlayerInEndArea(i, false))
            continue;

        TeleportFix(i);
        TeleportEntity(i, g_vSavedTeleportPos, g_vSavedTeleportAng, NULL_VECTOR);
    }
}

void CloseLastSafeDoor()
{
    int entity = EntRefToEntIndex(g_LastDoor.entRef);
    if (entity == INVALID_ENT_REFERENCE)
        return;

    // Close normally and keep player use available. Re-arm the one-shot
    // output on retries without accumulating duplicate hooks.
    UnhookSingleEntityOutput(entity, "OnFullyClosed", OnLastSafeDoorFullyClosed);
    HookSingleEntityOutput(entity, "OnFullyClosed", OnLastSafeDoorFullyClosed, true);

    AcceptEntityInput(entity, "Unlock");
    AcceptEntityInput(entity, "Close");
    AcceptEntityInput(entity, "Unlock");
}

void OnLastSafeDoorFullyClosed(const char[] output, int caller, int activator, float delay)
{
    if (!g_bMapStarted || !g_bSafeAreaTriggered || g_bIsFinalMap)
        return;

    if (caller != EntRefToEntIndex(g_LastDoor.entRef))
        return;

    // Run after the close output has been processed. Do not interfere
    // with the game's normal round-end or map-transition handling.
    RequestFrame(Frame_UnlockLastSafeDoor, EntIndexToEntRef(caller));
}

void Frame_UnlockLastSafeDoor(any entRef)
{
    if (!g_bMapStarted || !g_bSafeAreaTriggered || g_bIsFinalMap || entRef != g_LastDoor.entRef)
        return;

    int entity = EntRefToEntIndex(entRef);
    if (entity != INVALID_ENT_REFERENCE)
        AcceptEntityInput(entity, "Unlock");
}

void ActivateElevator()
{
    int entity = EntRefToEntIndex(g_iElevatorEntRef);
    if (entity == INVALID_ENT_REFERENCE)
        return;

    if (g_iElevatorMapType == Elevator_C5M2)
    {
        int door = FindByClassTargetName("prop_door_rotating", "finale_cleanse_entrance_door");
        if (door != -1)
            AcceptEntityInput(door, "Close");

        door = FindByClassTargetName("prop_door_rotating", "finale_cleanse_exit_door");
        if (door != -1)
        {
            AcceptEntityInput(door, "Unlock");
            AcceptEntityInput(door, "Use");
        }

        return;
    }

    char classname[64];
    GetEntityClassname(entity, classname, sizeof classname);

    if (strcmp(classname, "func_button") == 0)
    {
        if (g_iElevatorMapType == Elevator_C7M3)
        {
            AcceptEntityInput(entity, "Use");
            return;
        }

        AcceptEntityInput(entity, "Unlock");
        AcceptEntityInput(entity, "Press");
        return;
    }

    if (g_iElevatorMapType != Elevator_C7M3)
        AcceptEntityInput(entity, "Unlock");

    AcceptEntityInput(entity, "Use");
}

void TeleportFix(int client)
{
    if (GetEntProp(client, Prop_Send, "m_isHangingFromLedge"))
        L4D_ReviveSurvivor(client);

    SetEntityMoveType(client, MOVETYPE_WALK);
    SetEntProp(client, Prop_Send, "m_fFlags", GetEntProp(client, Prop_Send, "m_fFlags") & ~FL_FROZEN);

    SetEntProp(client, Prop_Send, "m_bDucked", 1);
    SetEntProp(client, Prop_Send, "m_fFlags", GetEntProp(client, Prop_Send, "m_fFlags") | FL_DUCKING);
}

void ReleaseHeldSurvivors()
{
    for (int i = 1; i <= MaxClients; i++)
    {
        if (!IsClientInGame(i) || GetClientTeam(i) != 3 || !IsPlayerAlive(i))
            continue;

        if (GetEntPropEnt(i, Prop_Send, "m_carryVictim") > 0
        ||  GetEntPropEnt(i, Prop_Send, "m_pummelVictim") > 0
        ||  GetEntPropEnt(i, Prop_Send, "m_jockeyVictim") > 0
        ||  GetEntPropEnt(i, Prop_Send, "m_pounceVictim") > 0
        ||  GetEntPropEnt(i, Prop_Send, "m_tongueVictim") > 0)
        {
            ForcePlayerSuicide(i);
        }
    }
}

void RemoveSpecialInfected()
{
    for (int i = 1; i <= MaxClients; i++)
    {
        if (IsClientInGame(i) && GetClientTeam(i) == 3 && IsPlayerAlive(i))
        {
            SDKCall(g_hSDK_CTerrorPlayer_CleanupPlayerState, i);
            ForcePlayerSuicide(i);
        }
    }
}

void RemoveInfecteds()
{
    float vMins[3];
    float vMaxs[3];
    float vOrigin[3];
    vMins = g_vMins;
    vMaxs = g_vMaxs;
    vOrigin = g_vOrigin;

    vMins[0] -= 33.0;
    vMins[1] -= 33.0;
    vMins[2] -= 33.0;
    vMaxs[0] += 33.0;
    vMaxs[1] += 33.0;
    vMaxs[2] += 33.0;
    CalculateBoundingBoxSize(vMins, vMaxs, vOrigin);

    char classname[9];
    int maxEnts = GetMaxEntities();
    for (int i = MaxClients + 1; i <= maxEnts; i++)
    {
        if (!IsValidEntity(i))
            continue;

        GetEntityClassname(i, classname, sizeof classname);
        if (strcmp(classname, "infected") != 0 && strcmp(classname, "witch") != 0)
            continue;

        GetEntPropVector(i, Prop_Send, "m_vecOrigin", vOrigin);
        if (!IsPosInArea(vOrigin, vMins, vMaxs))
            continue;

        RemoveEntity(i);
    }
}

bool IsClientInCountdownArea(int client, CountdownMode mode)
{
    if (mode == Countdown_SafeArea)
        return IsPlayerInEndArea(client, false);

    if (mode == Countdown_Elevator)
        return IsPlayerNearElevator(client);

    if (mode == Countdown_Escape)
        return IsClientInNextAreaEntity(client, g_iEscapeEntRef);

    return false;
}

bool IsPlayerNearElevator(int client)
{
    int areaRef = IsValidEntRef(g_iElevatorAreaEntRef) ? g_iElevatorAreaEntRef : g_iElevatorEntRef;
    return IsClientInNextAreaEntity(client, areaRef);
}

bool IsClientInNextAreaEntity(int client, int entRef)
{
    int entity = EntRefToEntIndex(entRef);
    if (entity == INVALID_ENT_REFERENCE)
        return false;

    char classname[64];
    GetEntityClassname(entity, classname, sizeof classname);
    if (StrContains(classname, "trigger_", false) == 0)
    {
        if (SDKCall(g_hSDK_CBaseTrigger_IsTouching, entity, client))
            return true;

        return IsClientInsideEntityBounds(client, entity, 1.20);
    }

    float center[3];
    if (!GetEntityCenter(entRef, center))
        return false;

    float pos[3];
    GetClientAbsOrigin(client, pos);
    return GetVectorDistance(center, pos) <= ELEVATOR_TOUCH_RADIUS;
}

bool IsClientInsideEntityBounds(int client, int entity, float scale)
{
    if (!IsAliveSurvivor(client) || !IsValidEntity(entity))
        return false;

    float mins[3];
    float maxs[3];
    float origin[3];
    float pos[3];

    int parent = GetEntPropEnt(entity, Prop_Data, "m_pParent");
    if (parent > MaxClients && IsValidEntity(parent))
        GetEntPropVector(parent, Prop_Data, "m_vecOrigin", origin);
    else
        GetEntPropVector(entity, Prop_Data, "m_vecOrigin", origin);

    GetEntPropVector(entity, Prop_Send, "m_vecMins", mins);
    GetEntPropVector(entity, Prop_Send, "m_vecMaxs", maxs);

    for (int i; i < 3; i++)
    {
        mins[i] = origin[i] + mins[i] * scale;
        maxs[i] = origin[i] + maxs[i] * scale;
    }

    GetClientAbsOrigin(client, pos);
    if (IsPosInArea(pos, mins, maxs))
        return true;

    GetClientEyePosition(client, pos);
    return IsPosInArea(pos, mins, maxs);
}

bool IsClientInGameSafe(int client)
{
    return client >= 1 && client <= MaxClients && IsClientInGame(client);
}

bool IsEligibleRealSurvivor(int client)
{
    return IsRealSurvivor(client) && IsPlayerAlive(client) && !IsSurvivorIncapacitated(client);
}

bool IsRealSurvivor(int client)
{
    return client >= 1 && client <= MaxClients && IsClientInGame(client) && !IsFakeClient(client) && GetClientTeam(client) == 2;
}

bool IsAliveSurvivor(int client)
{
    return client >= 1 && client <= MaxClients && IsClientInGame(client) && GetClientTeam(client) == 2 && IsPlayerAlive(client);
}

bool IsSurvivorIncapacitated(int client)
{
    return GetEntProp(client, Prop_Send, "m_isIncapacitated") || GetEntProp(client, Prop_Send, "m_isHangingFromLedge");
}

void PrintHintToSurvivor(const char[] format, any ...)
{
    static char buffer[254];
    for (int i = 1; i <= MaxClients; i++)
    {
        if (IsRealSurvivor(i))
        {
            SetGlobalTransTarget(i);
            VFormat(buffer, sizeof buffer, format, 2);
            PrintHintText(i, "%s", buffer);
        }
    }
}

void EmitSoundToSurvivor(const char[] sample,
                 int entity = SOUND_FROM_PLAYER,
                 int channel = SNDCHAN_AUTO,
                 int level = SNDLEVEL_NORMAL,
                 int flags = SND_NOFLAGS,
                 float volume = SNDVOL_NORMAL,
                 int pitch = SNDPITCH_NORMAL,
                 int speakerentity = -1,
                 const float origin[3] = NULL_VECTOR,
                 const float dir[3] = NULL_VECTOR,
                 bool updatePos = true,
                 float soundtime = 0.0)
{
    int[] clients = new int[MaxClients];
    int total;
    for (int i = 1; i <= MaxClients; i++)
    {
        if (IsRealSurvivor(i))
            clients[total++] = i;
    }

    if (total)
    {
        EmitSound(clients, total, sample, entity, channel,
            level, flags, volume, pitch, speakerentity,
            origin, dir, updatePos, soundtime);
    }
}

bool GetNavAreaCount()
{
    if (g_iTheCount)
        return true;

    g_iTheCount = LoadFromAddress(g_pTheCount, NumberType_Int32);
    if (!g_iTheCount)
        return false;

    return true;
}

bool IsPlayerInEndArea(int client, bool checkArea = true)
{
    int area = L4D_GetLastKnownArea(client);
    if (!area)
        return false;

    if (checkArea && g_aEndNavArea.FindValue(area) == -1)
        return false;

    if (g_bIsFinalMap)
    {
        int rescueVehicle = EntRefToEntIndex(g_iRescueVehicle);
        return rescueVehicle != INVALID_ENT_REFERENCE && SDKCall(g_hSDK_CBaseTrigger_IsTouching, rescueVehicle, client);
    }

    int changelevel = EntRefToEntIndex(g_iChangelevel);
    return changelevel != INVALID_ENT_REFERENCE && SDKCall(g_hSDK_CBaseTrigger_IsTouching, changelevel, client);
}

bool IsPosInArea(const float vPos[3], const float vMins[3], const float vMaxs[3])
{
    return vMins[0] <= vPos[0] && vPos[0] <= vMaxs[0]
        && vMins[1] <= vPos[1] && vPos[1] <= vMaxs[1]
        && vMins[2] <= vPos[2] && vPos[2] <= vMaxs[2];
}

bool IsValidEntRef(int entity)
{
    return entity && EntRefToEntIndex(entity) != INVALID_ENT_REFERENCE;
}

int FindByClassTargetName(const char[] sClass, const char[] sTarget)
{
    char sName[64];
    int entity = -1;
    while ((entity = FindEntityByClassname(entity, sClass)) != INVALID_ENT_REFERENCE)
    {
        GetEntPropString(entity, Prop_Data, "m_iName", sName, sizeof sName);
        if (strcmp(sTarget, sName) == 0)
            return entity;
    }

    return -1;
}

void InitData()
{
    char buffer[PLATFORM_MAX_PATH];
    BuildPath(Path_SM, buffer, sizeof buffer, "gamedata/%s.txt", GAMEDATA);
    if (!FileExists(buffer))
        SetFailState("\n==========\nMissing required file: \"%s\".\n==========", buffer);

    GameData hGameData = new GameData(GAMEDATA);
    if (!hGameData)
        SetFailState("Failed to load \"%s.txt\" gamedata.", GAMEDATA);

    g_pTheCount = hGameData.GetAddress("TheCount");
    if (!g_pTheCount)
        SetFailState("Failed to find address: TheCount");

    g_iOff_m_flow = hGameData.GetOffset("m_flow");
    if (g_iOff_m_flow == -1)
        SetFailState("Failed to find offset: m_flow");

    StartPrepSDKCall(SDKCall_Player);
    if (!PrepSDKCall_SetFromConf(hGameData, SDKConf_Signature, "CTerrorPlayer::CleanupPlayerState"))
        SetFailState("Failed to find signature: CTerrorPlayer::CleanupPlayerState");
    if (!(g_hSDK_CTerrorPlayer_CleanupPlayerState = EndPrepSDKCall()))
        SetFailState("Failed to create SDKCall: CTerrorPlayer::CleanupPlayerState");

    StartPrepSDKCall(SDKCall_Raw);
    if (!PrepSDKCall_SetFromConf(hGameData, SDKConf_Signature, "TerrorNavMesh::GetLastCheckpoint"))
        SetFailState("Failed to find signature: TerrorNavMesh::GetLastCheckpoint");
    PrepSDKCall_SetReturnInfo(SDKType_PlainOldData, SDKPass_Plain);
    if (!(g_hSDK_TerrorNavMesh_GetLastCheckpoint = EndPrepSDKCall()))
        SetFailState("Failed to create SDKCall: TerrorNavMesh::GetLastCheckpoint");

    StartPrepSDKCall(SDKCall_Raw);
    if (!PrepSDKCall_SetFromConf(hGameData, SDKConf_Signature, "Checkpoint::ContainsArea"))
        SetFailState("Failed to find signature: Checkpoint::ContainsArea");
    PrepSDKCall_AddParameter(SDKType_PlainOldData, SDKPass_Plain);
    PrepSDKCall_SetReturnInfo(SDKType_Bool, SDKPass_Plain);
    if (!(g_hSDK_Checkpoint_ContainsArea = EndPrepSDKCall()))
        SetFailState("Failed to create SDKCall: Checkpoint::ContainsArea");

    StartPrepSDKCall(SDKCall_GameRules);
    if (!PrepSDKCall_SetFromConf(hGameData, SDKConf_Signature, "CDirectorChallengeMode::FindRescueAreaTrigger"))
        SetFailState("Failed to find signature: CDirectorChallengeMode::FindRescueAreaTrigger");
    PrepSDKCall_SetReturnInfo(SDKType_CBaseEntity, SDKPass_Pointer);
    if (!(g_hSDK_CDirectorChallengeMode_FindRescueAreaTrigger = EndPrepSDKCall()))
        SetFailState("Failed to create SDKCall: CDirectorChallengeMode::FindRescueAreaTrigger");

    StartPrepSDKCall(SDKCall_Entity);
    if (!PrepSDKCall_SetFromConf(hGameData, SDKConf_Signature, "CBaseTrigger::IsTouching"))
        SetFailState("Failed to find signature: CBaseTrigger::IsTouching");
    PrepSDKCall_AddParameter(SDKType_CBaseEntity, SDKPass_Pointer);
    PrepSDKCall_SetReturnInfo(SDKType_Bool, SDKPass_Plain);
    if (!(g_hSDK_CBaseTrigger_IsTouching = EndPrepSDKCall()))
        SetFailState("Failed to create SDKCall: CBaseTrigger::IsTouching");

    delete hGameData;
}
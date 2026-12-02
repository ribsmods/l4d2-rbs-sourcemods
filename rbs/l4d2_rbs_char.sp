#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS CHAR - BUILD RULES
 *
 * 1. Author is "ribs" and description stays empty.
 * 2. Bump PLUGIN_VERSION and use the same version in the source filename.
 * 3. Deliver complete source-only updates. Do not compile this plugin.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. Force engine survivor set 2 from the first GetSurvivorSet call, while
 *    capturing the original campaign set once for roster allocation.
 * 6. Identify each survivor from the actual model index, with m_Gender as a
 *    secondary identity source for custom models. Never infer identity from
 *    m_survivorCharacter before the model has been identified.
 * 7. Synchronize voice identity through CTerrorPlayer::SetCharacter; preserve
 *    unique custom model paths after the engine applies the character identity.
 * 8. Duplicate replacement remains dormant until more than four survivors
 *    (humans and bots combined) are present.
 * 9. Once active, the first four stable roster positions use the campaign's
 *    native group; later positions use the opposite group.
 * 10. Preserve unique custom models and human names. Keep roster positions
 *     stable across late joins and human/bot replacements.
 * 11. Use the supplied gamedata, SourceMod SDKHooks/DHooks/SDKTools, and
 *     Scene Processor for automatic lost-call filtering. No Character Manager
 *     or Left4DHooks dependency.
 *
 * CHANGELOG:
 * 1.16 - Move automatic Survivor lost-call scene suppression and its diagnostics
 *        from COOP into CHAR. Preserve real-player-initiated manual vocalizations.
 *        Use one runtime g_Debug switch (default false) for CHAR diagnostics.
 * 1.15 - Disable compile-time debug logging for normal operation. Keep the
 *        DebugLog format parameter referenced when disabled to avoid
 *        compiler warning 203. No gameplay logic changed.
 * 1.14 - Re-enable compile-time debug logging. This keeps DebugLog format
 *        arguments used by VFormat and removes warning 203 when compiling.
 * 1.13 - Keep engine survivor set 2 on every campaign, but always normalize
 *        the first four roster positions to the original campaign's character
 *        group, including parties of four or fewer. Only additional survivors
 *        use the opposite group, and the >4 duplicate-manager activation gate
 *        remains separate from base-campaign correction.
 * 1.12 - Fix campaign detection during map transitions. GetSurvivorSet can be
 *        called for the incoming map before OnMapStart; capture its original
 *        return even while the outgoing map is marked as ending, then override
 *        the return in the post-detour. This prevents L4D1 maps inheriting the
 *        L4D2 campaign allocation after a cross-campaign changelevel.
 * 1.11 - Force survivor set 2 from map initialization, use the engine
 *        SetCharacter method to synchronize voice identity with the detected
 *        model, observe ChooseSurvivorCharacter/SetCharacter calls, and keep
 *        stable roster positions across late joins and bot/player replacements.
 *        Duplicate replacement still starts only above four survivors.
 * 1.10 - Enforce a strict five-survivor activation threshold. Below five,
 *        return the original survivor set and do not alter model or character
 *        identity. Activate the L4D2 set and campaign allocation only at 5+.
 * 1.09 - Capture the original campaign set, force engine set 2 after
 *        activation, assign the native campaign's four characters first, and
 *        use the opposite campaign's four characters for additional survivors.
 * 1.08 - Remove periodic scans. Scans are event-driven only.
 *        Make debug output action-only: log identity/model corrections,
 *        duplicate replacement attempts, survivor-set overrides and errors.
 * 1.07 - Fix DEBUG_MODE compile-time guard to avoid warning 205.
 * 1.06 - Add compile-time DEBUG_MODE logging for plugin actions and errors.
 * 1.05 - Use the exact GetSurvivorSet pre-detour and gamedata signature
 *        supplied from Character Manager as reference. CHAR owns the detour;
 *        no Character Manager plugin is required.
 * 1.04 - Add plugin-owned survivor-set detour and synchronize every stock
 *        model's m_survivorCharacter identity before duplicate scanning.
 * 1.03 - Flat duplicate resolution by actual network model index (including
 *        custom model paths), unrestricted eight-model pool and event-driven
 *        scans after survivor roster/spawn changes.
 * 1.02 - Resolve duplicate models among humans as well as bots.
 * 1.01 - Use the total survivor count (humans and bots) as the threshold.
 * 1.00 - Initial duplicate-only survivor bot model correction.
 */

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <dhooks>
#include <sceneprocessor>

#define PLUGIN_VERSION "1.16"
#define RBS_LOSTCALL_CANCEL_PREDELAY 0.5
#define GAMEDATA "l4d2_rbs_char"
#define TEAM_SURVIVOR 2
#define BASE_SURVIVOR_COUNT 4
#define SURVIVOR_CHARACTER_COUNT 8
#define SURVIVOR_SET_L4D1 1
#define SURVIVOR_SET_L4D2 2
#define SCAN_DELAY 0.20
#define ROUND_START_SCAN_DELAY 0.75

static const char g_sSurvivorNames[SURVIVOR_CHARACTER_COUNT][] =
{
    "Nick", "Rochelle", "Coach", "Ellis",
    "Bill", "Zoey", "Francis", "Louis"
};

static const char g_sSurvivorModels[SURVIVOR_CHARACTER_COUNT][] =
{
    "models/survivors/survivor_gambler.mdl",
    "models/survivors/survivor_producer.mdl",
    "models/survivors/survivor_coach.mdl",
    "models/survivors/survivor_mechanic.mdl",
    "models/survivors/survivor_namvet.mdl",
    "models/survivors/survivor_teenangst.mdl",
    "models/survivors/survivor_biker.mdl",
    "models/survivors/survivor_manager.mdl"
};

int g_iStockModelIds[SURVIVOR_CHARACTER_COUNT];

bool g_Debug = false;

Handle g_hGetSurvivorSetDetour = null;
Handle g_hChooseSurvivorCharacterDetour = null;
Handle g_hSetCharacterDetour = null;
Handle g_hSDKSetCharacter = null;

bool g_bGetSurvivorSetDetourEnabled;
bool g_bChooseSurvivorCharacterDetourEnabled;
bool g_bSetCharacterDetourEnabled;
bool g_bApplyingCharacter[MAXPLAYERS + 1];

Handle g_hScanTimer = null;
bool g_bLateLoad;
bool g_bMapActive;
bool g_bRoundEnding;
bool g_bPoolExhausted;
bool g_bActivatedForMap;
bool g_bApplyFailed[MAXPLAYERS + 1];
char g_sQueuedScanReason[64];
int g_iCampaignSurvivorSet;
int g_iRosterPosition[MAXPLAYERS + 1];

void DebugLog(const char[] format, any ...)
{
    if (!g_Debug)
    {
        return;
    }

    char message[512];
    VFormat(message, sizeof(message), format, 2);
    LogMessage("[RBS CHAR DEBUG] %s", message);
}

public Plugin myinfo =
{
    name = "l4d2_rbs_char",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, err_max, "This plugin only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    g_bLateLoad = late;
    return APLRes_Success;
}

// Diagnostic label for Scene Processor actor/initiator values.
void GetSceneDebugLabel(int client, char[] label, int maxlen)
{
    if (client == SCENE_INITIATOR_WORLD)
    {
        strcopy(label, maxlen, "WORLD");
        return;
    }

    if (client == SCENE_INITIATOR_PLUGIN)
    {
        strcopy(label, maxlen, "PLUGIN");
        return;
    }

    if (client > 0 && client <= MaxClients && IsClientInGame(client))
    {
        char name[MAX_NAME_LENGTH];
        GetClientName(client, name, sizeof(name));
        Format(label, maxlen, "%s [%s]", name, IsFakeClient(client) ? "BOT" : "HUMAN");
        return;
    }

    Format(label, maxlen, "entity:%d", client);
}

void GetSceneStageName(SceneStages stage, char[] name, int maxlen)
{
    switch (stage)
    {
        case SceneStage_Created: strcopy(name, maxlen, "CREATED");
        case SceneStage_Spawned: strcopy(name, maxlen, "SPAWNED");
        case SceneStage_SpawnedPost: strcopy(name, maxlen, "SPAWNED_POST");
        case SceneStage_Started: strcopy(name, maxlen, "STARTED");
        case SceneStage_Cancelled: strcopy(name, maxlen, "CANCELLED");
        case SceneStage_Completion: strcopy(name, maxlen, "COMPLETION");
        case SceneStage_Killed: strcopy(name, maxlen, "KILLED");
        default: strcopy(name, maxlen, "UNKNOWN");
    }
}

bool IsRealSceneInitiator(int client)
{
    if (client <= 0 || client > MaxClients
        || !IsClientConnected(client)
        || !IsClientInGame(client)
        || IsFakeClient(client))
    {
        return false;
    }

    char authId[32];
    if (GetClientAuthId(client, AuthId_Engine, authId, sizeof(authId))
        && StrEqual(authId, "BOT", false))
    {
        return false;
    }

    return true;
}

// CHAR owns survivor identity and voice behavior. Suppress automatic lost-call
// VCDs for every Survivor actor, while preserving scenes explicitly initiated
// by a real human player. COOP remains unaware of Scene Processor.
public int OnSceneStageChanged(int scene, SceneStages stage)
{
    int actor = GetActorFromScene(scene);
    if (!IsSurvivor(actor))
    {
        return 0;
    }

    char sceneFile[MAX_SCENEFILE_LENGTH];
    char vocalize[MAX_VOCALIZE_LENGTH];
    char actorLabel[MAX_NAME_LENGTH + 16];
    char initiatorLabel[MAX_NAME_LENGTH + 16];
    char stageLabel[24];

    GetSceneFile(scene, sceneFile, sizeof(sceneFile));
    GetSceneVocalize(scene, vocalize, sizeof(vocalize));

    int initiator = GetSceneInitiator(scene);
    GetSceneDebugLabel(actor, actorLabel, sizeof(actorLabel));
    GetSceneDebugLabel(initiator, initiatorLabel, sizeof(initiatorLabel));
    GetSceneStageName(stage, stageLabel, sizeof(stageLabel));

    bool isLostCall = StrContains(sceneFile, "/lostcall", false) != -1;

    // Log all Survivor scenes when debugging, and every lifecycle stage for
    // lost-call scenes so cancellation can be verified against KILLED/STARTED.
    if (g_Debug && (stage == SceneStage_Spawned || isLostCall))
    {
        LogMessage(
            "[RBS CHAR][SCENE] stage=%s scene=%d actor=%s(%d) initiator=%s(%d) vocalize=\"%s\" file=\"%s\"",
            stageLabel,
            scene,
            actorLabel,
            actor,
            initiatorLabel,
            initiator,
            vocalize,
            sceneFile
        );
    }

    if (stage != SceneStage_Spawned || !isLostCall)
    {
        return 0;
    }

    // Preserve manual vocalizations initiated by a real human player. Plugin-
    // initiated and world/AI-initiated lost-call scenes retain the existing
    // suppression behavior; CHAR does not need to know about parrot internals.
    if (IsRealSceneInitiator(initiator))
    {
        if (g_Debug)
        {
            LogMessage(
                "[RBS CHAR][SCENE] PRESERVED manual lost-call scene=%d actor=%s(%d) initiator=%s(%d) file=\"%s\"",
                scene,
                actorLabel,
                actor,
                initiatorLabel,
                initiator,
                sceneFile
            );
        }
        return 0;
    }

    SetScenePreDelay(scene, RBS_LOSTCALL_CANCEL_PREDELAY);

    if (g_Debug)
    {
        LogMessage(
            "[RBS CHAR][SCENE] CANCEL_REQUESTED scene=%d actor=%s(%d) initiator=%s(%d) predelay=%.2f file=\"%s\"",
            scene,
            actorLabel,
            actor,
            initiatorLabel,
            initiator,
            RBS_LOSTCALL_CANCEL_PREDELAY,
            sceneFile
        );
    }

    CancelScene(scene);
    return 0;
}

// Diagnostic-only forward for vocalize commands, including commands that do
// not create a scene. It does not block or modify any command.
public Action OnVocalizeCommand(int client, const char[] vocalize, int initiator)
{
    if (g_Debug
        && client > 0
        && client <= MaxClients
        && IsClientInGame(client))
    {
        char clientLabel[MAX_NAME_LENGTH + 16];
        char initiatorLabel[MAX_NAME_LENGTH + 16];

        GetSceneDebugLabel(client, clientLabel, sizeof(clientLabel));
        GetSceneDebugLabel(initiator, initiatorLabel, sizeof(initiatorLabel));

        LogMessage(
            "[RBS CHAR][VOCALIZE CMD] client=%s(%d) team=%d initiator=%s(%d) command=\"%s\"",
            clientLabel,
            client,
            GetClientTeam(client),
            initiatorLabel,
            initiator,
            vocalize
        );
    }

    return Plugin_Continue;
}

public void OnPluginStart()
{
    ResetRosterPositions();
    InstallSurvivorSetDetours();

    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("round_end", Event_RoundEnding, EventHookMode_PostNoCopy);
    HookEvent("map_transition", Event_RoundEnding, EventHookMode_PostNoCopy);
    HookEvent("finale_vehicle_leaving", Event_RoundEnding, EventHookMode_PostNoCopy);
    HookEvent("player_spawn", Event_PlayerSpawn, EventHookMode_Post);
    HookEvent("player_team", Event_PlayerTeam, EventHookMode_Post);
    HookEvent("bot_player_replace", Event_RosterChanged, EventHookMode_PostNoCopy);
    HookEvent("player_bot_replace", Event_RosterChanged, EventHookMode_PostNoCopy);

    if (g_bLateLoad)
    {
        StartMapMonitoring();
    }
}

public void OnMapStart()
{
    StartMapMonitoring();
}

void StartMapMonitoring()
{
    StopTimers();
    g_bMapActive = true;
    g_bRoundEnding = false;
    g_bActivatedForMap = false;
    // Do not clear g_iCampaignSurvivorSet here: GetSurvivorSet can run before
    // OnMapStart during a changelevel, and its incoming-map value is captured
    // by the post-detour before this function is called.
    ResetRosterPositions();
    ResetScanWarnings();

    // Precache both generations on every map, including late plugin loads.
    for (int i = 0; i < SURVIVOR_CHARACTER_COUNT; i++)
    {
        g_iStockModelIds[i] = PrecacheModel(g_sSurvivorModels[i], true);
        if (g_iStockModelIds[i] <= 0)
        {
            LogError("[RBS CHAR] Could not precache %s.", g_sSurvivorModels[i]);
            DebugLog("PRECACHE FAILED: model[%d] '%s' returned index %d.", i, g_sSurvivorModels[i], g_iStockModelIds[i]);
        }
    }

    QueueSurvivorScan(ROUND_START_SCAN_DELAY, "map_start");
}

public void OnMapEnd()
{
    g_bMapActive = false;
    g_bRoundEnding = true;
    g_bActivatedForMap = false;
    g_iCampaignSurvivorSet = 0;
    ResetRosterPositions();
    StopTimers();
}

public void OnPluginEnd()
{
    StopTimers();
    RemoveSurvivorSetDetours();
}

void InstallSurvivorSetDetours()
{
    Handle gameData = LoadGameConfigFile(GAMEDATA);
    if (gameData == null)
    {
        SetFailState("Failed to load \"%s.txt\" gamedata.", GAMEDATA);
        return;
    }

    g_hGetSurvivorSetDetour = DHookCreateFromConf(gameData, "CTerrorGameRules::GetSurvivorSet");
    g_hChooseSurvivorCharacterDetour = DHookCreateFromConf(gameData, "CTerrorPlayer::ChooseSurvivorCharacter");
    g_hSetCharacterDetour = DHookCreateFromConf(gameData, "CTerrorPlayer::SetCharacter");

    // Call the game's own setter so character identity/voice is initialized
    // through the engine, rather than only writing m_survivorCharacter.
    StartPrepSDKCall(SDKCall_Player);
    if (!PrepSDKCall_SetFromConf(gameData, SDKConf_Signature, "CTerrorPlayer::SetCharacter"))
    {
        delete gameData;
        SetFailState("Failed to prepare SDKCall for CTerrorPlayer::SetCharacter.");
        return;
    }
    PrepSDKCall_SetReturnInfo(SDKType_CBaseEntity, SDKPass_Pointer);
    PrepSDKCall_AddParameter(SDKType_PlainOldData, SDKPass_Plain);
    g_hSDKSetCharacter = EndPrepSDKCall();

    delete gameData;

    if (g_hGetSurvivorSetDetour == null)
    {
        SetFailState("Failed to setup detour for CTerrorGameRules::GetSurvivorSet.");
        return;
    }
    if (g_hChooseSurvivorCharacterDetour == null)
    {
        SetFailState("Failed to setup detour for CTerrorPlayer::ChooseSurvivorCharacter.");
        return;
    }
    if (g_hSetCharacterDetour == null)
    {
        SetFailState("Failed to setup detour for CTerrorPlayer::SetCharacter.");
        return;
    }
    if (g_hSDKSetCharacter == null)
    {
        SetFailState("Failed to prepare SDKCall for CTerrorPlayer::SetCharacter.");
        return;
    }

    if (!DHookEnableDetour(g_hGetSurvivorSetDetour, true, Detour_ForceL4D2SurvivorSet))
    {
        SetFailState("Failed to enable GetSurvivorSet detour.");
        return;
    }
    g_bGetSurvivorSetDetourEnabled = true;

    if (!DHookEnableDetour(g_hChooseSurvivorCharacterDetour, true, Detour_ChooseSurvivorCharacterPost))
    {
        SetFailState("Failed to enable ChooseSurvivorCharacter post-detour.");
        return;
    }
    g_bChooseSurvivorCharacterDetourEnabled = true;

    if (!DHookEnableDetour(g_hSetCharacterDetour, true, Detour_SetCharacterPost))
    {
        SetFailState("Failed to enable SetCharacter post-detour.");
        return;
    }
    g_bSetCharacterDetourEnabled = true;
}

public MRESReturn Detour_ForceL4D2SurvivorSet(Handle hReturn)
{
    int originalSet = DHookGetReturn(hReturn);

    // Capture the campaign's real survivor set exactly once. The engine
    // survivor set is forced to 2 from the beginning of the map so both
    // voice/character groups are initialized before the first survivor spawns.
    // GetSurvivorSet may be called for the incoming map after OnMapEnd but
    // before OnMapStart. At that point g_bRoundEnding is still true. Do not
    // reject this call: OnMapEnd has already cleared the previous map's set,
    // and this original return is the incoming campaign's actual survivor set.
    if (g_iCampaignSurvivorSet == 0
        && (originalSet == SURVIVOR_SET_L4D1 || originalSet == SURVIVOR_SET_L4D2))
    {
        g_iCampaignSurvivorSet = originalSet;

        DebugLog("CAMPAIGN DETECTED: original survivor set=%d (round_ending=%d, map_active=%d). Forcing engine survivor set=%d.",
            g_iCampaignSurvivorSet, g_bRoundEnding, g_bMapActive, SURVIVOR_SET_L4D2);

        // If this happened before OnMapStart, its map-start scan will use the
        // captured value. If the map is already active, queue a fresh scan.
        if (g_bMapActive && !g_bRoundEnding)
        {
            QueueSurvivorScan(SCAN_DELAY, "campaign_set_detected");
        }
    }

    DHookSetReturn(hReturn, SURVIVOR_SET_L4D2);
    // This is a post-detour (post=true), so the original function has already
    // executed. Override its result rather than using the pre-hook supercede.
    return MRES_Override;
}

public MRESReturn Detour_ChooseSurvivorCharacterPost(int pThis, Handle hReturn, Handle hParams)
{
    if (pThis < 1 || pThis > MaxClients || !IsClientInGame(pThis) || g_bApplyingCharacter[pThis])
    {
        return MRES_Ignored;
    }

    int requested = DHookGetParam(hParams, 1);
    int chosen = DHookGetReturn(hReturn);

    // Keep this diagnostic quiet unless the engine returns an invalid index.
    if (chosen < 0 || chosen >= SURVIVOR_CHARACTER_COUNT)
    {
        DebugLog("ChooseSurvivorCharacter returned invalid identity: client=%d userid=%d requested=%d returned=%d.",
            pThis, GetClientUserId(pThis), requested, chosen);
    }

    return MRES_Ignored;
}

public MRESReturn Detour_SetCharacterPost(int pThis, Handle hReturn, Handle hParams)
{
    if (!IsSurvivor(pThis) || g_bApplyingCharacter[pThis])
    {
        return MRES_Ignored;
    }

    int requested = DHookGetParam(hParams, 1);
    int actualCharacter = GetEntProp(pThis, Prop_Send, "m_survivorCharacter", 2);
    int modelCharacter = GetModelCharacterIndex(pThis);

    if (actualCharacter != requested
        || (modelCharacter != -1 && actualCharacter != modelCharacter))
    {
        DebugLog("ENGINE SetCharacter mismatch: client=%d userid=%d requested=%d actual_voice=%d model_identity=%d model_index=%d.",
            pThis, GetClientUserId(pThis), requested, actualCharacter,
            modelCharacter, GetActualModelId(pThis));
    }

    QueueSurvivorScan(SCAN_DELAY, "engine_setcharacter");
    return MRES_Ignored;
}

void RemoveSurvivorSetDetours()
{
    if (g_hGetSurvivorSetDetour != null)
    {
        if (g_bGetSurvivorSetDetourEnabled)
        {
            DHookDisableDetour(g_hGetSurvivorSetDetour, true, Detour_ForceL4D2SurvivorSet);
            g_bGetSurvivorSetDetourEnabled = false;
        }
        delete g_hGetSurvivorSetDetour;
        g_hGetSurvivorSetDetour = null;
    }

    if (g_hChooseSurvivorCharacterDetour != null)
    {
        if (g_bChooseSurvivorCharacterDetourEnabled)
        {
            DHookDisableDetour(g_hChooseSurvivorCharacterDetour, true, Detour_ChooseSurvivorCharacterPost);
            g_bChooseSurvivorCharacterDetourEnabled = false;
        }
        delete g_hChooseSurvivorCharacterDetour;
        g_hChooseSurvivorCharacterDetour = null;
    }

    if (g_hSetCharacterDetour != null)
    {
        if (g_bSetCharacterDetourEnabled)
        {
            DHookDisableDetour(g_hSetCharacterDetour, true, Detour_SetCharacterPost);
            g_bSetCharacterDetourEnabled = false;
        }
        delete g_hSetCharacterDetour;
        g_hSetCharacterDetour = null;
    }

    delete g_hSDKSetCharacter;
    g_hSDKSetCharacter = null;
}

void StopTimers()
{
    delete g_hScanTimer;
    g_hScanTimer = null;
}

void ResetScanWarnings()
{
    g_bPoolExhausted = false;
    for (int client = 1; client <= MaxClients; client++)
    {
        g_bApplyFailed[client] = false;
    }
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    g_bRoundEnding = false;
    ResetScanWarnings();
    QueueSurvivorScan(ROUND_START_SCAN_DELAY, "round_start");
}

public void Event_RoundEnding(Event event, const char[] name, bool dontBroadcast)
{
    g_bRoundEnding = true;
    delete g_hScanTimer;
    g_hScanTimer = null;
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (IsSurvivor(client))
    {
        QueueSurvivorScan(SCAN_DELAY, "player_spawn");
    }
}

public void Event_PlayerTeam(Event event, const char[] name, bool dontBroadcast)
{
    if (event.GetInt("team") == TEAM_SURVIVOR || event.GetInt("oldteam") == TEAM_SURVIVOR)
    {
        QueueSurvivorScan(SCAN_DELAY, "player_team");
    }
}

public void Event_RosterChanged(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));

    int oldClient = 0;
    int newClient = 0;

    // player_bot_replace: the bot replaces the human.
    // bot_player_replace: the human takes over the bot.
    if (StrEqual(name, "player_bot_replace", false))
    {
        oldClient = player;
        newClient = bot;
    }
    else if (StrEqual(name, "bot_player_replace", false))
    {
        oldClient = bot;
        newClient = player;
    }

    if (oldClient >= 1 && oldClient <= MaxClients
        && newClient >= 1 && newClient <= MaxClients
        && g_iRosterPosition[oldClient] >= 0
        && g_iRosterPosition[oldClient] < SURVIVOR_CHARACTER_COUNT)
    {
        int position = g_iRosterPosition[oldClient];
        g_iRosterPosition[newClient] = position;
        g_iRosterPosition[oldClient] = -1;

        DebugLog("ROSTER TRANSFER (%s): client=%d userid=%d -> client=%d userid=%d; preserved position=%d.",
            name, oldClient, GetClientUserId(oldClient), newClient,
            GetClientUserId(newClient), position);
    }
    else
    {
        DebugLog("ROSTER TRANSFER (%s): no existing position to transfer (player=%d, bot=%d).",
            name, player, bot);
    }

    QueueSurvivorScan(SCAN_DELAY, name);
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (StrEqual(classname, "survivor_bot", false))
    {
        SDKHook(entity, SDKHook_SpawnPost, OnSurvivorBotSpawnPost);
    }
}

public void OnSurvivorBotSpawnPost(int entity)
{
    if (entity < 1 || entity > MaxClients || !IsClientInGame(entity) || !IsFakeClient(entity))
    {
        return;
    }

    if (GetClientTeam(entity) == TEAM_SURVIVOR)
    {
        QueueSurvivorScan(SCAN_DELAY, "survivor_bot_spawnpost");
    }
}

public void OnClientPutInServer(int client)
{
    g_bApplyFailed[client] = false;
    g_bApplyingCharacter[client] = false;
    g_iRosterPosition[client] = -1;
    if (IsSurvivor(client))
    {
        QueueSurvivorScan(SCAN_DELAY, "client_put_in_server");
    }
}

public void OnClientDisconnect(int client)
{
    g_bApplyFailed[client] = false;
    g_bApplyingCharacter[client] = false;
    g_iRosterPosition[client] = -1;

    if (g_bMapActive && !g_bRoundEnding)
    {
        QueueSurvivorScan(SCAN_DELAY, "client_disconnect");
    }
}

void ResetRosterPositions()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        g_iRosterPosition[client] = -1;
        g_bApplyingCharacter[client] = false;
    }
}

bool IsSurvivor(int client)
{
    return client >= 1 && client <= MaxClients && IsClientInGame(client)
        && GetClientTeam(client) == TEAM_SURVIVOR;
}

int GetModelCharacterIndex(int client)
{
    if (client < 1 || client > MaxClients || !IsClientInGame(client))
    {
        return -1;
    }

    // The actual networked model is authoritative when it is one of the
    // eight stock survivors.
    int modelIndex = GetStockCharacterIndex(GetActualModelId(client));
    if (modelIndex != -1)
    {
        return modelIndex;
    }

    // For custom model paths, m_Gender can still identify the underlying
    // survivor personality without treating m_survivorCharacter as truth.
    int gender = GetEntProp(client, Prop_Send, "m_Gender");
    switch (gender)
    {
        case 3: return 4; // Bill
        case 4: return 5; // Zoey
        case 5: return 6; // Francis
        case 6: return 7; // Louis
        case 7: return 0; // Nick
        case 8: return 1; // Rochelle
        case 9: return 2; // Coach
        case 10: return 3; // Ellis
    }

    return -1;
}

void AssignRosterPositions(const int[] clients, int count)
{
    bool usedPositions[SURVIVOR_CHARACTER_COUNT];

    for (int i = 0; i < SURVIVOR_CHARACTER_COUNT; i++)
    {
        usedPositions[i] = false;
    }

    // Keep positions already assigned to active survivors.
    for (int i = 0; i < count; i++)
    {
        int client = clients[i];
        int position = g_iRosterPosition[client];

        if (position < 0 || position >= SURVIVOR_CHARACTER_COUNT)
        {
            continue;
        }

        if (usedPositions[position])
        {
            DebugLog("ROSTER POSITION CONFLICT: client=%d userid=%d shares position=%d; assigning a free position.",
                client, GetClientUserId(client), position);
            g_iRosterPosition[client] = -1;
        }
        else
        {
            usedPositions[position] = true;
        }
    }

    // Reserve a connected player's position while temporarily off survivor team.
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client) || IsSurvivor(client))
        {
            continue;
        }

        int position = g_iRosterPosition[client];
        if (position >= 0 && position < SURVIVOR_CHARACTER_COUNT)
        {
            usedPositions[position] = true;
        }
    }

    // New survivors receive the lowest free position. Existing survivors never
    // move because another client connected with a lower client index.
    for (int i = 0; i < count; i++)
    {
        int client = clients[i];
        if (g_iRosterPosition[client] >= 0
            && g_iRosterPosition[client] < SURVIVOR_CHARACTER_COUNT)
        {
            continue;
        }

        int position = -1;
        for (int candidate = 0; candidate < SURVIVOR_CHARACTER_COUNT; candidate++)
        {
            if (!usedPositions[candidate])
            {
                position = candidate;
                break;
            }
        }

        if (position == -1)
        {
            DebugLog("ROSTER POSITION FAILED: no free character position for client=%d userid=%d.",
                client, GetClientUserId(client));
            continue;
        }

        g_iRosterPosition[client] = position;
        usedPositions[position] = true;

        DebugLog("ROSTER POSITION assigned: client=%d userid=%d position=%d role=%s.",
            client, GetClientUserId(client), position,
            (position < BASE_SURVIVOR_COUNT) ? "base" : "additional");
    }
}

void QueueSurvivorScan(float delay, const char[] reason)
{
    // Scans are event-driven. Voice/model identity is synchronized at any
    // survivor count; duplicate replacement itself is gated inside the scan.
    if (!g_bMapActive || g_bRoundEnding || g_hScanTimer != null)
    {
        return;
    }

    strcopy(g_sQueuedScanReason, sizeof(g_sQueuedScanReason), reason);
    g_hScanTimer = CreateTimer(delay, Timer_ScanSurvivors, _, TIMER_FLAG_NO_MAPCHANGE);
}

public Action Timer_ScanSurvivors(Handle timer)
{
    g_hScanTimer = null;
    if (g_bMapActive && !g_bRoundEnding)
    {
        ScanSurvivors(g_sQueuedScanReason);
    }
    return Plugin_Stop;
}

int GetActualModelId(int client)
{
    // Compare the model actually networked to players, not the bot's name,
    // m_survivorCharacter, or a hard-coded list of recognized model paths.
    return GetEntProp(client, Prop_Send, "m_nModelIndex");
}

int GetStockCharacterIndex(int modelId)
{
    for (int i = 0; i < SURVIVOR_CHARACTER_COUNT; i++)
    {
        if (g_iStockModelIds[i] == modelId)
        {
            return i;
        }
    }
    return -1;
}

void ScanSurvivors(const char[] reason)
{
    int clients[MAXPLAYERS + 1];
    int modelIds[MAXPLAYERS + 1];
    int stockIndexes[MAXPLAYERS + 1];
    int targetModels[MAXPLAYERS + 1];
    bool usedStock[SURVIVOR_CHARACTER_COUNT];
    bool preserveCustom[MAXPLAYERS + 1];
    int totalSurvivors = 0;
    int count = 0;

    for (int i = 0; i < SURVIVOR_CHARACTER_COUNT; i++)
    {
        usedStock[i] = false;
    }

    // Snapshot the actual models first. Do not use m_survivorCharacter to
    // decide who the player is; that is the voice identity being verified.
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsSurvivor(client))
        {
            continue;
        }

        totalSurvivors++;
        clients[count] = client;
        modelIds[count] = GetActualModelId(client);
        stockIndexes[count] = (modelIds[count] > 0)
            ? GetStockCharacterIndex(modelIds[count]) : -1;
        targetModels[count] = -1;
        preserveCustom[count] = false;
        count++;
    }

    if (count == 0)
    {
        g_bPoolExhausted = false;
        return;
    }

    if (g_iCampaignSurvivorSet != SURVIVOR_SET_L4D1
        && g_iCampaignSurvivorSet != SURVIVOR_SET_L4D2)
    {
        DebugLog("Skipping survivor identity scan (trigger='%s'): original campaign set not detected; survivors=%d.",
            reason, totalSurvivors);
        return;
    }

    AssignRosterPositions(clients, count);

    int nativePoolStart = (g_iCampaignSurvivorSet == SURVIVOR_SET_L4D1) ? 4 : 0;
    int additionalPoolStart = (nativePoolStart == 0) ? 4 : 0;

    // PHASE 1: synchronize voice identity for survivors whose current model
    // is already in the correct campaign pool, plus unique custom models.
    // Do not synchronize a stock model from the wrong pool: its voice and
    // model will both be changed together to the campaign-correct character
    // in PHASE 4.
    for (int i = 0; i < count; i++)
    {
        int modelCharacter = GetModelCharacterIndex(clients[i]);
        if (modelCharacter == -1)
        {
            continue;
        }

        int position = g_iRosterPosition[clients[i]];
        if (position < 0 || position >= SURVIVOR_CHARACTER_COUNT)
        {
            continue;
        }

        int desiredPoolStart = (position < BASE_SURVIVOR_COUNT)
            ? nativePoolStart : additionalPoolStart;
        int currentStockIndex = stockIndexes[i];
        bool stockModelInDesiredPool = currentStockIndex >= desiredPoolStart
            && currentStockIndex < desiredPoolStart + 4;

        if (currentStockIndex != -1 && !stockModelInDesiredPool)
        {
            continue;
        }

        int currentCharacter = GetEntProp(clients[i], Prop_Send, "m_survivorCharacter", 2);
        if (currentCharacter != modelCharacter)
        {
            char survivorName[MAX_NAME_LENGTH];
            GetClientName(clients[i], survivorName, sizeof(survivorName));

            DebugLog("VOICE IDENTITY SYNC (trigger='%s'): client=%d userid=%d '%s' model_identity=%d current_voice=%d model_index=%d.",
                reason, clients[i], GetClientUserId(clients[i]), survivorName,
                modelCharacter, currentCharacter, modelIds[i]);

            // Preserve a unique custom model path while the engine initializes
            // the matching voice identity.
            ApplySurvivorIdentity(clients[i], modelCharacter, currentStockIndex == -1);
        }
    }

    // Re-read model state after any custom-model voice synchronization.
    for (int i = 0; i < count; i++)
    {
        modelIds[i] = GetActualModelId(clients[i]);
        stockIndexes[i] = (modelIds[i] > 0)
            ? GetStockCharacterIndex(modelIds[i]) : -1;
    }

    // Additional-survivor activation is deliberately separate from the
    // campaign-base correction below. Four or fewer survivors still need the
    // original campaign's four character identities under engine set 2.
    if (totalSurvivors > BASE_SURVIVOR_COUNT && !g_bActivatedForMap)
    {
        g_bActivatedForMap = true;
        DebugLog("ADDITIONAL SURVIVOR MANAGER ACTIVATED: %d survivors detected (threshold is > %d). Campaign set=%d.",
            totalSurvivors, BASE_SURVIVOR_COUNT, g_iCampaignSurvivorSet);
    }
    else if (totalSurvivors <= BASE_SURVIVOR_COUNT)
    {
        DebugLog("CAMPAIGN BASE ROSTER CHECK: %d survivors; correcting to the original L4D%d character group. Additional-survivor manager remains inactive.",
            totalSurvivors, g_iCampaignSurvivorSet);
    }

    // PHASE 2: preserve unique custom models and stock models that already
    // belong to their stable roster position's campaign group.
    for (int i = 0; i < count; i++)
    {
        if (modelIds[i] <= 0)
        {
            continue;
        }

        int position = g_iRosterPosition[clients[i]];
        if (position < 0 || position >= SURVIVOR_CHARACTER_COUNT)
        {
            continue;
        }

        int desiredPoolStart = (position < BASE_SURVIVOR_COUNT)
            ? nativePoolStart : additionalPoolStart;
        int currentIndex = stockIndexes[i];
        bool currentInDesiredPool = currentIndex >= desiredPoolStart
            && currentIndex < desiredPoolStart + 4;

        // Prefer the duplicate copy that already belongs to its own pool.
        // If equally valid, the lower stable roster position keeps the model.
        bool duplicate = false;
        for (int j = 0; j < count; j++)
        {
            if (j == i || modelIds[j] != modelIds[i])
            {
                continue;
            }

            int otherPosition = g_iRosterPosition[clients[j]];
            if (otherPosition < 0 || otherPosition >= SURVIVOR_CHARACTER_COUNT)
            {
                continue;
            }

            int otherPoolStart = (otherPosition < BASE_SURVIVOR_COUNT)
                ? nativePoolStart : additionalPoolStart;
            int otherIndex = stockIndexes[j];
            bool otherInDesiredPool = otherIndex >= otherPoolStart
                && otherIndex < otherPoolStart + 4;

            if ((otherInDesiredPool && !currentInDesiredPool)
                || (otherInDesiredPool == currentInDesiredPool
                    && (otherPosition < position
                        || (otherPosition == position && j < i))))
            {
                duplicate = true;
                break;
            }
        }

        if (currentIndex == -1 && !duplicate)
        {
            preserveCustom[i] = true;
            continue;
        }

        if (!duplicate
            && currentInDesiredPool
            && !usedStock[currentIndex])
        {
            targetModels[i] = currentIndex;
            usedStock[currentIndex] = true;
        }
    }

    // PHASE 3: allocate replacements by stable roster position, never by
    // current client-slot order. Late joiners cannot reshuffle existing players.
    bool exhausted = false;
    for (int position = 0; position < SURVIVOR_CHARACTER_COUNT; position++)
    {
        for (int i = 0; i < count; i++)
        {
            if (g_iRosterPosition[clients[i]] != position
                || targetModels[i] != -1
                || preserveCustom[i]
                || modelIds[i] <= 0)
            {
                continue;
            }

            int desiredPoolStart = (position < BASE_SURVIVOR_COUNT)
                ? nativePoolStart : additionalPoolStart;

            int replacement = FindUnusedModelInPool(usedStock, desiredPoolStart);
            if (replacement == -1)
            {
                exhausted = true;
                continue;
            }

            targetModels[i] = replacement;
            usedStock[replacement] = true;
        }
    }

    // PHASE 4: apply only the required model/voice changes.
    for (int i = 0; i < count; i++)
    {
        int targetModel = targetModels[i];
        if (targetModel == -1)
        {
            continue;
        }

        if (stockIndexes[i] == targetModel
            && modelIds[i] == g_iStockModelIds[targetModel]
            && GetEntProp(clients[i], Prop_Send, "m_survivorCharacter", 2) == targetModel)
        {
            g_bApplyFailed[clients[i]] = false;
            continue;
        }

        int position = g_iRosterPosition[clients[i]];
        char role[16];
        if (position < BASE_SURVIVOR_COUNT)
        {
            strcopy(role, sizeof(role), "base");
        }
        else
        {
            strcopy(role, sizeof(role), "additional");
        }

        char currentModel[PLATFORM_MAX_PATH];
        GetClientModel(clients[i], currentModel, sizeof(currentModel));
        DebugLog("CAMPAIGN ALLOCATION (trigger='%s'): client=%d userid=%d roster_position=%d role=%s campaign=L4D%d model='%s' -> '%s'.",
            reason, clients[i], GetClientUserId(clients[i]), position, role,
            g_iCampaignSurvivorSet, currentModel, g_sSurvivorModels[targetModel]);

        ApplySurvivorModel(clients[i], targetModel);
    }

    if (exhausted && !g_bPoolExhausted)
    {
        LogMessage("[RBS CHAR] %d survivors: no unused model remains in the required campaign group (campaign set=%d).",
            totalSurvivors, g_iCampaignSurvivorSet);
        DebugLog("Campaign allocation could not finish: the required four-model group is exhausted or a model failed to precache.");
    }
    g_bPoolExhausted = exhausted;
}

int FindUnusedModelInPool(const bool usedStock[SURVIVOR_CHARACTER_COUNT], int poolStart)
{
    for (int i = poolStart; i < poolStart + 4; i++)
    {
        if (!usedStock[i] && g_iStockModelIds[i] > 0)
        {
            return i;
        }
    }

    return -1;
}

bool ApplySurvivorModel(int client, int model)
{
    return ApplySurvivorIdentity(client, model, false);
}

bool ApplySurvivorIdentity(int client, int character, bool preserveModel)
{
    if (!IsSurvivor(client) || character < 0 || character >= SURVIVOR_CHARACTER_COUNT
        || g_hSDKSetCharacter == null)
    {
        return false;
    }

    char oldModel[PLATFORM_MAX_PATH];
    GetClientModel(client, oldModel, sizeof(oldModel));

    char oldName[MAX_NAME_LENGTH];
    GetClientName(client, oldName, sizeof(oldName));

    int oldCharacter = GetEntProp(client, Prop_Send, "m_survivorCharacter", 2);
    int expectedModelId = g_iStockModelIds[character];

    if (!preserveModel && expectedModelId <= 0)
    {
        DebugLog("CHARACTER APPLY ABORTED: client=%d userid=%d target identity=%d has no valid precached model.",
            client, GetClientUserId(client), character);
        return false;
    }

    // Use the engine's setter first so its internal character/voice state is
    // initialized. The post-detour ignores this call via g_bApplyingCharacter.
    g_bApplyingCharacter[client] = true;
    SDKCall(g_hSDKSetCharacter, client, character);
    g_bApplyingCharacter[client] = false;

    // SetCharacter may select the stock model itself. Reapply a unique custom
    // path when requested, or enforce the canonical stock path otherwise.
    if (preserveModel)
    {
        if (oldModel[0] != '\0')
        {
            SetEntityModel(client, oldModel);
        }
    }
    else if (GetActualModelId(client) != expectedModelId)
    {
        SetEntityModel(client, g_sSurvivorModels[character]);
    }

    int actualCharacter = GetEntProp(client, Prop_Send, "m_survivorCharacter", 2);

    int actualModelId = GetActualModelId(client);
    bool modelValid;
    if (preserveModel)
    {
        char currentModel[PLATFORM_MAX_PATH];
        GetClientModel(client, currentModel, sizeof(currentModel));
        modelValid = StrEqual(oldModel, currentModel, false);
    }
    else
    {
        modelValid = (actualModelId == expectedModelId);
    }

    if (actualCharacter != character || !modelValid)
    {
        char actualModel[PLATFORM_MAX_PATH];
        GetClientModel(client, actualModel, sizeof(actualModel));

        DebugLog("ENGINE SetCharacter FAILED: client=%d userid=%d old_identity=%d expected_identity=%d actual_identity=%d expected_model='%s' actual_model='%s' model_index=%d.",
            client, GetClientUserId(client), oldCharacter, character, actualCharacter,
            preserveModel ? oldModel : g_sSurvivorModels[character],
            actualModel, actualModelId);

        if (!g_bApplyFailed[client])
        {
            LogError("[RBS CHAR] Character/model assignment failed for userid %d (%s).",
                GetClientUserId(client), oldName);
            g_bApplyFailed[client] = true;
        }
        return false;
    }

    g_bApplyFailed[client] = false;

    if (IsFakeClient(client))
    {
        DebugLog("Updating bot name for client=%d userid=%d: '%s' -> '%s'.",
            client, GetClientUserId(client), oldName, g_sSurvivorNames[character]);
        SetClientInfo(client, "name", g_sSurvivorNames[character]);
    }

    DebugLog("CHARACTER APPLY SUCCESS for client=%d userid=%d: model_identity=%d voice_identity=%d model='%s'.",
        client, GetClientUserId(client), character, actualCharacter,
        preserveModel ? oldModel : g_sSurvivorModels[character]);

    LogMessage("[RBS CHAR] Survivor identity synchronized: userid %d (%s), character=%s.",
        GetClientUserId(client), oldName, g_sSurvivorNames[character]);

    return true;
}


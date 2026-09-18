#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS INCAP - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. Support Left 4 Dead 2 only and require Left4DHooks.
 * 6. Do not write plugin activity to server log files.
 * 7. Keep player-facing text localized in English, Spanish and Brazilian Portuguese.
 * 8. Read each client's current SourceMod language whenever a message is sent.
 * 9. Use the L4D chat color formatting established by l4d2_rbs_block.
 */

// Version 1.15.7 - Stack incap watchdog teleport cooldowns per bot/target rescue (5, 10, 15... seconds) until that rescue ends.

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>
#include <multicolors>
#include <sourcescramble>

#define PLUGIN_VERSION "1.15.7"

#define TEAM_SURVIVOR 2
#define SECONDARY_WEAPON_SLOT 1
#define MAGNUM_CLIP_SIZE 8

#define CRAWL_SPEED 43
#define NORMAL_USE_RANGE 128.0
#define BOT_REVIVE_USE_RANGE 70.0
#define BOT_MOVE_REFRESH_DISTANCE 24.0
#define LEDGE_APPROACH_STANDOFF 32.0
#define LEDGE_APPROACH_REACHED_DISTANCE 12.0
#define BOT_THINK_INTERVAL 1.0
#define BOT_TELEPORT_INTERVAL 1.0
#define BOT_TELEPORT_CLOSE_DISTANCE 128.0
#define BOT_TELEPORT_RECENT_SECONDS 2.0
#define BOT_INCAP_TELEPORT_COOLDOWN_STEP_SECONDS 5.0
#define REVIVE_BEGIN_GRACE 0.50

#define CHAT_PREFIX "\x05[RBS INCAP]\x01"
#define MAX_LANGUAGE_CODE_LENGTH 16

#define GAMEDATA_FILE "l4d2_rbs_incap"
#define PATCH_NO_INCAP_ROUND_END "CheckForDeadPlayers_LiveSurvivorCounterCheckFlag"


enum RbsIncapLanguage
{
    RbsIncapLanguage_English = 0,
    RbsIncapLanguage_Spanish,
    RbsIncapLanguage_Portuguese,
    RbsIncapLanguage_Count
};

enum BotTaskType
{
    BotTask_None = 0,
    BotTask_ReviveIncapacitated,
    BotTask_FindStandingRescuer,
    BotTask_RescueDominated
};

enum SavedSecondaryType
{
    SavedSecondary_None = 0,
    SavedSecondary_Pistol,
    SavedSecondary_DualPistols,
    SavedSecondary_Magnum,
    SavedSecondary_Melee,
    SavedSecondary_Chainsaw
};


char g_sIncapHelpMessage[RbsIncapLanguage_Count][192] =
{
    "Hold \x03W\x01 to crawl and hold \x05E\x01 to help other incapacitated survivors.",
    "Mantén pulsada \x03W\x01 para arrastrarte y mantén pulsada \x05E\x01 para ayudar a otros supervivientes incapacitados.",
    "Segure \x03W\x01 para rastejar e segure \x05E\x01 para ajudar outros sobreviventes incapacitados."
};

ConVar g_hAllowCrawling;
ConVar g_hCrawlSpeed;

MemoryPatch g_mpNoIncapRoundEnd = null;

bool g_bIncapUseMaskActive[MAXPLAYERS + 1];
bool g_bBotMoveCommandActive[MAXPLAYERS + 1];
float g_fBotMoveDestination[MAXPLAYERS + 1][3];
float g_fNextBotThink[MAXPLAYERS + 1];
int g_iBotTarget[MAXPLAYERS + 1];
Handle g_hBotTeleportTimer = null;
BotTaskType g_eBotTask[MAXPLAYERS + 1];

bool g_bHasLastSafePosition[MAXPLAYERS + 1];
float g_fLastSafePosition[MAXPLAYERS + 1][3];
int g_iLedgeRescueTarget[MAXPLAYERS + 1];
float g_fLastWatchdogTeleportAt[MAXPLAYERS + 1];
float g_fIncapWatchdogTeleportBlockedUntil[MAXPLAYERS + 1][MAXPLAYERS + 1];
int g_iIncapWatchdogTeleportAttempts[MAXPLAYERS + 1][MAXPLAYERS + 1];

int g_iRevivePartner[MAXPLAYERS + 1];
float g_fReviveBeginGraceUntil[MAXPLAYERS + 1];

SavedSecondaryType g_eSavedSecondary[MAXPLAYERS + 1];
char g_sSavedMeleeScript[MAXPLAYERS + 1][64];
bool g_bMagnumEquipQueued[MAXPLAYERS + 1];
int g_iIncapMagnumRef[MAXPLAYERS + 1];


public Plugin myinfo =
{
    name = "l4d2_rbs_incap",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errMax, "This plugin only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    MarkNativeAsOptional("L4D2_CommandABot");
    MarkNativeAsOptional("L4D_FindUseEntity");
    MarkNativeAsOptional("L4D2_GetSpecialInfectedDominatingMe");

    return APLRes_Success;
}

public void OnPluginStart()
{
    GameData gameData = new GameData(GAMEDATA_FILE);
    if (gameData == null)
    {
        SetFailState("Missing gamedata file: %s.txt", GAMEDATA_FILE);
        return;
    }

    SetupNoIncapRoundEndPatch(gameData);
    delete gameData;

    g_hAllowCrawling = FindConVar("survivor_allow_crawling");
    g_hCrawlSpeed = FindConVar("survivor_crawl_speed");

    HookEvent("round_start", Event_ResetRound, EventHookMode_PostNoCopy);
    HookEvent("round_end", Event_ResetRound, EventHookMode_PostNoCopy);
    HookEvent("player_death", Event_PlayerReset, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerReset, EventHookMode_Post);
    HookEvent("player_team", Event_PlayerReset, EventHookMode_Post);

    HookEvent("player_incapacitated_start", Event_PlayerIncapacitatedStart, EventHookMode_Post);
    HookEvent("player_incapacitated", Event_PlayerIncapacitated, EventHookMode_Post);

    HookEvent("revive_begin", Event_ReviveBegin, EventHookMode_Post);
    HookEvent("revive_end", Event_ReviveEnd, EventHookMode_Post);
    HookEvent("revive_success", Event_ReviveSuccess, EventHookMode_Post);

    HookEvent("weapon_fire", Event_WeaponFire, EventHookMode_Post);
    HookEvent("player_bot_replace", Event_PlayerBotReplace, EventHookMode_Post);
    HookEvent("bot_player_replace", Event_BotPlayerReplace, EventHookMode_Post);

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientState(client, false);

        if (IsClientInGame(client))
        {
            SDKHook(client, SDKHook_OnTakeDamage, OnSurvivorTakeDamage);
        }
    }

    EnableCrawling();
    StartBotTeleportTimer();
}

public void OnAllPluginsLoaded()
{
    if (GetFeatureStatus(FeatureType_Native, "L4D2_CommandABot") != FeatureStatus_Available
        || GetFeatureStatus(FeatureType_Native, "L4D_FindUseEntity") != FeatureStatus_Available)
    {
        SetFailState("This plugin requires Left4DHooks with L4D2_CommandABot and L4D_FindUseEntity.");
    }
}

public void OnMapStart()
{
    EnableCrawling();
    StartBotTeleportTimer();
}

public void OnMapEnd()
{
    StopBotTeleportTimer();
}

public void OnConfigsExecuted()
{
    EnableCrawling();
}

public void OnClientPutInServer(int client)
{
    ResetClientState(client, false);
    SDKHook(client, SDKHook_OnTakeDamage, OnSurvivorTakeDamage);
}

public void OnClientDisconnect(int client)
{
    ResetClientState(client, false);
}

public void OnPluginEnd()
{
    StopBotTeleportTimer();

    if (g_mpNoIncapRoundEnd != null)
    {
        g_mpNoIncapRoundEnd.Disable();
        delete g_mpNoIncapRoundEnd;
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetBotMoveCommand(client);
        EndIncapUseMask(client, true);

        if (IsClientInGame(client))
        {
            RestoreSavedSecondary(client, true);
        }
    }
}

void SetupNoIncapRoundEndPatch(GameData gameData)
{
    g_mpNoIncapRoundEnd = MemoryPatch.CreateFromConf(gameData, PATCH_NO_INCAP_ROUND_END);
    if (g_mpNoIncapRoundEnd == null)
    {
        SetFailState("Failed to create memory patch: %s", PATCH_NO_INCAP_ROUND_END);
        return;
    }

    if (!g_mpNoIncapRoundEnd.Validate())
    {
        delete g_mpNoIncapRoundEnd;
        SetFailState("Memory patch validation failed: %s", PATCH_NO_INCAP_ROUND_END);
        return;
    }

    if (!g_mpNoIncapRoundEnd.Enable())
    {
        delete g_mpNoIncapRoundEnd;
        SetFailState("Failed to enable memory patch: %s", PATCH_NO_INCAP_ROUND_END);
        return;
    }
}

void Event_ResetRound(Event event, const char[] name, bool dontBroadcast)
{
    EnableCrawling();

    if (StrEqual(name, "round_start", false))
    {
        StartBotTeleportTimer();
    }
    else
    {
        StopBotTeleportTimer();
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientState(client, false);
    }
}

void Event_PlayerReset(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client <= 0)
    {
        return;
    }

    ResetClientState(client, false);
    ClearBotTasksTargetingClient(client);
}

void Event_PlayerIncapacitatedStart(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    SaveCurrentSecondary(client);
}

void Event_PlayerIncapacitated(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    ResetBotTask(client);
    g_fNextBotThink[client] = 0.0;
    ClearIncapWatchdogRescueStateForTarget(client);

    QueueIncapMagnum(client);

    if (!IsFakeClient(client))
    {
        PrintIncapHelp(client);
    }
}

void Event_ReviveBegin(Event event, const char[] name, bool dontBroadcast)
{
    int reviver = GetClientOfUserId(event.GetInt("userid"));
    int subject = GetClientOfUserId(event.GetInt("subject"));

    SetRevivePair(reviver, subject);

    // Do not clear the watchdog retry state here. Starting a revive does not
    // mean the rescue is finished; if it is interrupted, the next teleport for
    // this same bot/target pair must use the next stacked cooldown.

    ResetBotMoveCommand(reviver);
    ResetBotMoveCommand(subject);
}

void Event_ReviveEnd(Event event, const char[] name, bool dontBroadcast)
{
    int reviver = GetClientOfUserId(event.GetInt("userid"));
    int subject = GetClientOfUserId(event.GetInt("subject"));

    ClearRevivePair(reviver, subject);

    if (IsIncapacitatedSurvivor(reviver) && IsFakeClient(reviver))
    {
        RestartBotTaskTiming(reviver);
    }

    if (IsIncapacitatedSurvivor(subject) && IsFakeClient(subject))
    {
        RestartBotTaskTiming(subject);
    }
}

void Event_ReviveSuccess(Event event, const char[] name, bool dontBroadcast)
{
    int reviver = GetClientOfUserId(event.GetInt("userid"));
    int subject = GetClientOfUserId(event.GetInt("subject"));

    ClearRevivePair(reviver, subject);
    ClearIncapWatchdogRescueStateForTarget(subject);

    if (subject > 0)
    {
        EndIncapUseMask(subject, false);
        ResetBotTask(subject);
        RequestFrame(Frame_RestoreSavedSecondary, GetClientUserId(subject));
    }
}

public void L4D2_OnRevived(int client)
{
    ClearRevivePairForClient(client);
    ClearIncapWatchdogRescueStateForTarget(client);
    EndIncapUseMask(client, false);
    ResetBotTask(client);
    RequestFrame(Frame_RestoreSavedSecondary, GetClientUserId(client));
}

void Event_WeaponFire(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsTreatingAsIncapacitated(client))
    {
        return;
    }

    int weapon = GetPlayerWeaponSlot(client, SECONDARY_WEAPON_SLOT);
    if (!IsMagnumWeapon(weapon)
        || !HasEntProp(client, Prop_Send, "m_hActiveWeapon")
        || GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon") != weapon)
    {
        return;
    }

    RequestFrame(Frame_RefillIncapMagnum, GetClientUserId(client));
}

void Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));

    TransferIncapWeaponState(player, bot);
    TransferSafePositionState(player, bot);
    ResetBotTask(player);
    ResetBotTask(bot);

    if (IsIncapacitatedSurvivor(bot))
    {
        QueueIncapMagnum(bot);
        RestartBotTaskTiming(bot);
    }
}

void Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));

    TransferIncapWeaponState(bot, player);
    TransferSafePositionState(bot, player);
    ResetBotTask(bot);
    ResetBotTask(player);

    if (IsIncapacitatedSurvivor(player))
    {
        QueueIncapMagnum(player);
    }
}

void EnableCrawling()
{
    if (g_hAllowCrawling != null)
    {
        g_hAllowCrawling.BoolValue = true;
    }

    if (g_hCrawlSpeed != null)
    {
        g_hCrawlSpeed.IntValue = CRAWL_SPEED;
    }
}

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon)
{
    if (!IsAliveSurvivor(client))
    {
        EndIncapUseMask(client, false);
        ResetBotTask(client);
        return Plugin_Continue;
    }

    bool treatingAsIncap = IsTreatingAsIncapacitated(client);
    if (treatingAsIncap)
    {
        MaintainIncapMagnum(client);
    }

    if (IsFakeClient(client))
    {
        if (treatingAsIncap)
        {
            return RunIncapacitatedBot(client, buttons, vel, angles)
                ? Plugin_Changed
                : Plugin_Continue;
        }

        EndIncapUseMask(client, false);
        return RunStandingBot(client, buttons, vel, angles)
            ? Plugin_Changed
            : Plugin_Continue;
    }

    ResetBotTask(client);

    if (!treatingAsIncap)
    {
        EndIncapUseMask(client, false);
        return Plugin_Continue;
    }

    if (IsLedgeHanging(client) || IsControlledByInfected(client) || IsBeingRevived(client))
    {
        EndIncapUseMask(client, true);
        return Plugin_Continue;
    }

    if ((buttons & IN_USE) != 0 && ShouldAllowNormalUse(client))
    {
        BeginIncapUseMask(client);
    }
    else
    {
        EndIncapUseMask(client, true);
    }

    return Plugin_Continue;
}

bool RunIncapacitatedBot(int client, int &buttons, float vel[3], float angles[3])
{
    if (MaintainDominatedRescueAssignment(client))
    {
        EndIncapUseMask(client, true);
        return false;
    }

    if (IsBotReservedForLedgeRescue(client))
    {
        g_iBotTarget[client] = 0;
        g_eBotTask[client] = BotTask_None;
        return RunReservedLedgeRescue(client, buttons, vel, angles);
    }

    if (IsBeingRevived(client))
    {
        ResetBotTask(client);
        EndIncapUseMask(client, true);
        return false;
    }

    if (IsLedgeHanging(client) || IsControlledByInfected(client))
    {
        ResetBotTask(client);
        EndIncapUseMask(client, true);
        return false;
    }

    int reviveTarget = GetClientReviveTarget(client);
    if (reviveTarget > 0)
    {
        // Ledge pull-ups use a different interaction point and positioning than
        // normal revives. Leave the bot's controls untouched so the native AI
        // can hold the rescue without this plugin repeatedly interrupting it.
        if (IsLedgeHanging(reviveTarget))
        {
            ResetBotTask(client);
            EndIncapUseMask(client, true);
            return false;
        }

        ResetBotMoveCommand(client);
        AimAtClient(client, reviveTarget, angles);
        StopBotMovement(buttons, vel);
        buttons |= IN_USE;
        BeginIncapUseMask(client);
        return true;
    }

    UpdateBotTask(client, true);

    int target = g_iBotTarget[client];
    if (target <= 0)
    {
        ResetBotMoveCommand(client);
        EndIncapUseMask(client, true);
        return false;
    }

    target = g_iBotTarget[client];
    if (target <= 0 || !IsClientInGame(target))
    {
        EndIncapUseMask(client, true);
        return false;
    }

    if (g_eBotTask[client] == BotTask_ReviveIncapacitated)
    {
        ResetBotMoveCommand(client);
        AimAtClient(client, target, angles);

        if (IsCloseEnough(client, target, BOT_REVIVE_USE_RANGE))
        {
            StopBotMovement(buttons, vel);
            buttons |= IN_USE;
            BeginIncapUseMask(client);
            return true;
        }

        EndIncapUseMask(client, true);
        buttons |= IN_FORWARD;
        buttons &= ~IN_BACK;
        vel[0] = float(CRAWL_SPEED);
        vel[1] = 0.0;
        return true;
    }

    if (g_eBotTask[client] == BotTask_FindStandingRescuer)
    {
        EndIncapUseMask(client, true);

        if (IsCloseEnough(client, target, NORMAL_USE_RANGE))
        {
            ResetBotMoveCommand(client);
            StopBotMovement(buttons, vel);
            return true;
        }

        if (!g_bBotMoveCommandActive[client])
        {
            CommandBotToTarget(client, target);
        }

        return false;
    }

    return false;
}

bool RunStandingBot(int client, int &buttons, float vel[3], float angles[3])
{
    if (MaintainDominatedRescueAssignment(client))
    {
        return false;
    }

    // A bot moved to a ledge Survivor's last safe position receives an explicit
    // rescue order. Before the pull-up starts, line it up and hold USE. Once the
    // game reports the correct revive target, stop forcing aim/movement so the
    // native ledge animation is not repeatedly interrupted.
    if (IsBotReservedForLedgeRescue(client))
    {
        // The teleport path already cleared any previous task. Keep the ledge
        // movement command alive between command frames until use range is met.
        g_iBotTarget[client] = 0;
        g_eBotTask[client] = BotTask_None;
        return RunReservedLedgeRescue(client, buttons, vel, angles);
    }

    if (IsLedgeHanging(client) || IsControlledByInfected(client) || IsBeingRevived(client))
    {
        ResetBotTask(client);
        return false;
    }

    int reviveTarget = GetClientReviveTarget(client);
    if (reviveTarget > 0)
    {
        // Do not override a native bot while it is pulling a Survivor up from
        // a ledge. Forced eye-position aiming and IN_USE handling can make the
        // bot repeatedly start and release the ledge rescue.
        if (IsLedgeHanging(reviveTarget))
        {
            ResetBotTask(client);
            return false;
        }

        ResetBotMoveCommand(client);
        AimAtClient(client, reviveTarget, angles);
        StopBotMovement(buttons, vel);
        buttons |= IN_USE;
        return true;
    }

    UpdateBotTask(client, false);

    int target = g_iBotTarget[client];
    if (target <= 0)
    {
        ResetBotMoveCommand(client);
        return false;
    }

    target = g_iBotTarget[client];
    if (target <= 0 || !IsClientInGame(target))
    {
        return false;
    }

    AimAtClient(client, target, angles);

    if (IsCloseEnough(client, target, BOT_REVIVE_USE_RANGE))
    {
        ResetBotMoveCommand(client);
        StopBotMovement(buttons, vel);
        buttons |= IN_USE;
        return true;
    }

    // Keep refreshing the destination while the incapacitated Survivor crawls.
    // CommandBotToTarget only replaces the active command after the target
    // has moved far enough to require a new path.
    CommandBotToTarget(client, target);

    return false;
}

bool RunReservedLedgeRescue(
    int client,
    int &buttons,
    float vel[3],
    float angles[3]
)
{
    bool helperIncapacitated = IsTreatingAsIncapacitated(client);
    int target = g_iLedgeRescueTarget[client];
    if (!IsAliveSurvivor(target)
        || !IsLedgeHanging(target)
        || IsControlledByInfected(target))
    {
        g_iLedgeRescueTarget[client] = 0;
        EndIncapUseMask(client, true);
        return false;
    }

    int reviveOwner = GetReviveOwner(target);
    if (reviveOwner > 0 && reviveOwner != client)
    {
        g_iLedgeRescueTarget[client] = 0;
        EndIncapUseMask(client, true);
        return false;
    }

    int reviveTarget = GetClientReviveTarget(client);
    if (reviveTarget == target)
    {
        // Keep the interaction held, but let native AI maintain the exact ledge
        // aim and animation after the rescue has successfully begun.
        ResetBotMoveCommand(client);
        if (helperIncapacitated)
        {
            BeginIncapUseMask(client);
        }
        buttons |= IN_USE;
        return true;
    }

    if (reviveTarget > 0)
    {
        g_iLedgeRescueTarget[client] = 0;
        EndIncapUseMask(client, true);
        return false;
    }

    // Aim and hold USE throughout the approach. Never command the bot to the
    // hanging Survivor's exact origin because that point can be past the ledge.
    // Instead, approach from the cached safe side and stop one hull-width back.
    AimAtClient(client, target, angles);
    if (helperIncapacitated)
    {
        BeginIncapUseMask(client);
    }
    buttons |= IN_USE;

    float approachPosition[3];
    if (!GetLedgeApproachPosition(target, approachPosition))
    {
        g_iLedgeRescueTarget[client] = 0;
        ResetBotMoveCommand(client);
        EndIncapUseMask(client, true);
        return false;
    }

    if (!IsCloseEnoughToPosition(
            client,
            approachPosition,
            LEDGE_APPROACH_REACHED_DISTANCE
        ))
    {
        CommandBotToPosition(client, approachPosition);
        return true;
    }

    ResetBotMoveCommand(client);
    StopBotMovement(buttons, vel);
    return true;
}

void UpdateBotTask(int client, bool botIsIncapacitated)
{
    float now = GetGameTime();
    if (now < g_fNextBotThink[client])
    {
        return;
    }

    g_fNextBotThink[client] = now + BOT_THINK_INTERVAL;

    if (g_eBotTask[client] == BotTask_ReviveIncapacitated
        && WasWatchdogBotRecentlyTeleported(client)
        && IsValidWatchdogIncapacitatedTarget(g_iBotTarget[client]))
    {
        return;
    }

    int target = 0;
    BotTaskType task = BotTask_None;

    if (botIsIncapacitated)
    {
        // Incapacitated bots first crawl to help other incapacitated bots.
        target = FindNearestIncapacitatedTarget(client, true);

        // Then they help incapacitated human Survivors.
        if (target <= 0)
        {
            target = FindNearestIncapacitatedTarget(client, false);
        }

        if (target > 0)
        {
            task = BotTask_ReviveIncapacitated;
        }
        else
        {
            // If nobody else is incapacitated, seek a standing bot rescuer.
            target = FindNearestStandingTarget(client, true);

            // Finally seek a standing human Survivor.
            if (target <= 0)
            {
                target = FindNearestStandingTarget(client, false);
            }

            if (target > 0)
            {
                task = BotTask_FindStandingRescuer;
            }
        }
    }
    else
    {
        // Standing Survivor bots rescue incapacitated bots first,
        // then incapacitated human Survivors.
        target = FindNearestIncapacitatedTarget(client, true);
        if (target <= 0)
        {
            target = FindNearestIncapacitatedTarget(client, false);
        }

        if (target > 0)
        {
            task = BotTask_ReviveIncapacitated;
        }
    }

    bool taskChanged = g_iBotTarget[client] != target || g_eBotTask[client] != task;
    AssignBotTask(client, target, task);

    // Refresh a moving target's destination once per think without issuing
    // a navigation command every user-command tick.
    if (!taskChanged
        && target > 0
        && g_bBotMoveCommandActive[client]
        && (task == BotTask_ReviveIncapacitated
            || task == BotTask_FindStandingRescuer))
    {
        CommandBotToTarget(client, target);
    }
}

void AssignBotTask(int client, int target, BotTaskType task)
{
    if (g_iBotTarget[client] == target && g_eBotTask[client] == task)
    {
        return;
    }

    ResetBotMoveCommand(client);

    g_iBotTarget[client] = target;
    g_eBotTask[client] = task;
}

void StartBotTeleportTimer()
{
    StopBotTeleportTimer();

    g_hBotTeleportTimer = CreateTimer(
        BOT_TELEPORT_INTERVAL,
        Timer_GlobalBotTeleport,
        _,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );
}

void StopBotTeleportTimer()
{
    if (g_hBotTeleportTimer != null)
    {
        delete g_hBotTeleportTimer;
        g_hBotTeleportTimer = null;
    }
}

public Action Timer_GlobalBotTeleport(Handle timer)
{
    UpdateLastSafePositions();
    RefreshReservedLedgeRescueOrders();

    bool usedBots[MAXPLAYERS + 1];

    // Rescue need priority: dominated -> ledge -> incapacitated.
    // Within each need: bot victims -> human victims.
    // Within each victim class: standing helpers -> incapacitated helpers.

    // 1. Standing bot -> dominated bot.
    TeleportBotsToDominatedTargets(true, false, usedBots);

    // 2. Standing bot -> dominated human Survivor.
    TeleportBotsToDominatedTargets(false, false, usedBots);

    // 3. Incapacitated bot -> dominated bot.
    TeleportBotsToDominatedTargets(true, true, usedBots);

    // 4. Incapacitated bot -> dominated human Survivor.
    TeleportBotsToDominatedTargets(false, true, usedBots);

    // 5. Standing bot -> ledge-hanging bot.
    TeleportBotsToLedgeTargets(true, false, usedBots);

    // 6. Standing bot -> ledge-hanging human Survivor.
    TeleportBotsToLedgeTargets(false, false, usedBots);

    // 7. Incapacitated bot -> ledge-hanging bot.
    TeleportBotsToLedgeTargets(true, true, usedBots);

    // 8. Incapacitated bot -> ledge-hanging human Survivor.
    TeleportBotsToLedgeTargets(false, true, usedBots);

    // 9. Standing bot -> incapacitated bot.
    TeleportBotsToIncapacitatedTargets(true, false, usedBots);

    // 10. Standing bot -> incapacitated human Survivor.
    TeleportBotsToIncapacitatedTargets(false, false, usedBots);

    // 11. Incapacitated bot -> incapacitated bot.
    TeleportBotsToIncapacitatedTargets(true, true, usedBots);

    // 12. Incapacitated bot -> incapacitated human Survivor.
    TeleportBotsToIncapacitatedTargets(false, true, usedBots);

    return Plugin_Continue;
}

bool MaintainDominatedRescueAssignment(int bot)
{
    if (bot <= 0
        || bot > MaxClients
        || g_eBotTask[bot] != BotTask_RescueDominated)
    {
        return false;
    }

    int target = g_iBotTarget[bot];
    if (!IsValidWatchdogDominatedTarget(target))
    {
        ResetBotTask(bot);
        return false;
    }

    // The watchdog only positions the helper. Once there, leave combat entirely
    // to native bot AI until the Special Infected releases or dies.
    ResetBotMoveCommand(bot);
    return true;
}

void RefreshReservedLedgeRescueOrders()
{
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsBotReservedForLedgeRescue(bot))
        {
            continue;
        }

        int target = g_iLedgeRescueTarget[bot];

        if (GetClientReviveTarget(bot) == target)
        {
            ResetBotMoveCommand(bot);
            continue;
        }

        float approachPosition[3];
        if (!GetLedgeApproachPosition(target, approachPosition))
        {
            g_iLedgeRescueTarget[bot] = 0;
            ResetBotMoveCommand(bot);
            EndIncapUseMask(bot, true);
            continue;
        }

        if (IsCloseEnoughToPosition(
                bot,
                approachPosition,
                LEDGE_APPROACH_REACHED_DISTANCE
            ))
        {
            ResetBotMoveCommand(bot);
            continue;
        }

        ResetBotMoveCommand(bot);
        CommandBotToPosition(bot, approachPosition);
    }
}

void UpdateLastSafePositions()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsAliveSurvivor(client)
            || IsTreatingAsIncapacitated(client)
            || IsLedgeHanging(client)
            || IsControlledByInfected(client)
            || (GetEntityFlags(client) & FL_ONGROUND) == 0)
        {
            continue;
        }

        GetClientAbsOrigin(client, g_fLastSafePosition[client]);
        g_bHasLastSafePosition[client] = true;
    }
}

void TeleportBotsToDominatedTargets(
    bool targetBots,
    bool botIncapacitated,
    bool usedBots[MAXPLAYERS + 1]
)
{
    for (int target = 1; target <= MaxClients; target++)
    {
        if (!IsValidWatchdogDominatedTarget(target)
            || IsFakeClient(target) != targetBots)
        {
            continue;
        }

        int bot = FindNearestWatchdogBot(
            target,
            botIncapacitated,
            true,
            usedBots
        );
        if (bot <= 0)
        {
            continue;
        }

        if (TeleportWatchdogBotToSafePosition(
                bot,
                target,
                botIncapacitated,
                true,
                BotTask_RescueDominated
            ))
        {
            ReserveWatchdogPair(bot, target, usedBots);
        }
    }
}

void TeleportBotsToLedgeTargets(
    bool targetBots,
    bool botIncapacitated,
    bool usedBots[MAXPLAYERS + 1]
)
{
    for (int target = 1; target <= MaxClients; target++)
    {
        if (!IsValidWatchdogLedgeTarget(target)
            || IsFakeClient(target) != targetBots
            || HasBotReservedForLedgeTarget(target))
        {
            continue;
        }

        int bot = FindNearestWatchdogBot(
            target,
            botIncapacitated,
            false,
            usedBots
        );
        if (bot <= 0)
        {
            continue;
        }

        if (TeleportWatchdogBotToLedge(bot, target, botIncapacitated))
        {
            ReserveWatchdogPair(bot, target, usedBots);
        }
    }
}

void TeleportBotsToIncapacitatedTargets(
    bool targetBots,
    bool botIncapacitated,
    bool usedBots[MAXPLAYERS + 1]
)
{
    for (int target = 1; target <= MaxClients; target++)
    {
        if (!IsValidWatchdogIncapacitatedTarget(target)
            || IsFakeClient(target) != targetBots)
        {
            continue;
        }

        int bot = FindNearestWatchdogBot(
            target,
            botIncapacitated,
            false,
            usedBots
        );
        if (bot <= 0)
        {
            continue;
        }

        if (TeleportWatchdogBotToSafePosition(
                bot,
                target,
                botIncapacitated,
                false,
                BotTask_ReviveIncapacitated
            ))
        {
            ReserveWatchdogPair(bot, target, usedBots);
        }
    }
}

int FindNearestWatchdogBot(
    int target,
    bool incapacitated,
    bool dominationPriority,
    const bool usedBots[MAXPLAYERS + 1]
)
{
    int bestBot = 0;
    float bestDistance = 99999999.0;

    float targetOrigin[3];
    GetClientAbsOrigin(target, targetOrigin);

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (bot == target
            || usedBots[bot]
            || !IsAvailableWatchdogBot(
                bot,
                incapacitated,
                target,
                dominationPriority
            ))
        {
            continue;
        }

        float botOrigin[3];
        GetClientAbsOrigin(bot, botOrigin);
        float distance = GetVectorDistance(botOrigin, targetOrigin);

        if (distance < bestDistance)
        {
            bestDistance = distance;
            bestBot = bot;
        }
    }

    return bestBot;
}

bool IsAvailableWatchdogBot(
    int bot,
    bool incapacitated,
    int target,
    bool dominationPriority
)
{
    if (!IsAliveSurvivorBot(bot)
        || IsTreatingAsIncapacitated(bot) != incapacitated
        || IsLedgeHanging(bot)
        || IsControlledByInfected(bot))
    {
        return false;
    }

    // A helper already near the victim has been given enough positioning help.
    // Let native AI work instead of repeatedly snapping it around the target.
    if (IsCloseEnough(bot, target, BOT_TELEPORT_CLOSE_DISTANCE))
    {
        return false;
    }

    if (dominationPriority)
    {
        // Dominated Survivors override every revive commitment. A standing or
        // incapacitated bot may be pulled out of an active revive immediately.
        // Once a bot has been sent to a still-dominated victim, leave that bot
        // there and recruit a different available bot on later watchdog passes.
        if (g_eBotTask[bot] == BotTask_RescueDominated
            && IsValidWatchdogDominatedTarget(g_iBotTarget[bot]))
        {
            return false;
        }

        return true;
    }

    if (IsBotReservedForLedgeRescue(bot)
        || WasWatchdogBotRecentlyTeleported(bot)
        || IsIncapWatchdogTeleportBlocked(bot, target)
        || g_bIncapUseMaskActive[bot]
        || IsReviveProtected(bot))
    {
        return false;
    }

    return true;
}

bool IsIncapWatchdogTeleportBlocked(int bot, int target)
{
    if (bot <= 0 || bot > MaxClients
        || target <= 0 || target > MaxClients)
    {
        return false;
    }

    return GetGameTime()
        < g_fIncapWatchdogTeleportBlockedUntil[bot][target];
}

void ClearIncapWatchdogRescueStateForTarget(int target)
{
    if (target <= 0 || target > MaxClients)
    {
        return;
    }

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        g_fIncapWatchdogTeleportBlockedUntil[bot][target] = 0.0;
        g_iIncapWatchdogTeleportAttempts[bot][target] = 0;
    }
}

void ClearIncapWatchdogRescueStateForClient(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    for (int other = 1; other <= MaxClients; other++)
    {
        g_fIncapWatchdogTeleportBlockedUntil[client][other] = 0.0;
        g_iIncapWatchdogTeleportAttempts[client][other] = 0;

        g_fIncapWatchdogTeleportBlockedUntil[other][client] = 0.0;
        g_iIncapWatchdogTeleportAttempts[other][client] = 0;
    }
}

bool WasWatchdogBotRecentlyTeleported(int bot)
{
    if (bot <= 0 || bot > MaxClients || g_fLastWatchdogTeleportAt[bot] <= 0.0)
    {
        return false;
    }

    return GetGameTime() - g_fLastWatchdogTeleportAt[bot]
        < BOT_TELEPORT_RECENT_SECONDS;
}

bool TeleportWatchdogBotToLedge(
    int bot,
    int target,
    bool botIncapacitated
)
{
    if (!IsValidWatchdogLedgeTarget(target)
        || !IsAvailableWatchdogBot(
            bot,
            botIncapacitated,
            target,
            false
        ))
    {
        return false;
    }

    ResetBotTask(bot);
    EndIncapUseMask(bot, true);

    float destination[3];
    if (!GetWatchdogSafeDestination(target, destination))
    {
        return false;
    }

    if (!IsValidWatchdogLedgeTarget(target)
        || !IsAvailableWatchdogBot(
            bot,
            botIncapacitated,
            target,
            false
        ))
    {
        return false;
    }

    TeleportEntity(bot, destination, NULL_VECTOR, NULL_VECTOR);
    g_fLastWatchdogTeleportAt[bot] = GetGameTime();
    g_iLedgeRescueTarget[bot] = target;
    g_fNextBotThink[bot] = 0.0;
    return true;
}

bool TeleportWatchdogBotToSafePosition(
    int bot,
    int target,
    bool botIncapacitated,
    bool dominationPriority,
    BotTaskType task
)
{
    bool targetValid = dominationPriority
        ? IsValidWatchdogDominatedTarget(target)
        : IsValidWatchdogIncapacitatedTarget(target);

    if (!targetValid
        || !IsAvailableWatchdogBot(
            bot,
            botIncapacitated,
            target,
            dominationPriority
        ))
    {
        return false;
    }

    float destination[3];
    if (!GetWatchdogSafeDestination(target, destination))
    {
        return false;
    }

    // A dominated rescue may preempt a ledge/revive assignment. Normal incap
    // rescues still respect those commitments in IsAvailableWatchdogBot().
    g_iLedgeRescueTarget[bot] = 0;
    ResetBotTask(bot);
    EndIncapUseMask(bot, true);

    targetValid = dominationPriority
        ? IsValidWatchdogDominatedTarget(target)
        : IsValidWatchdogIncapacitatedTarget(target);

    if (!targetValid
        || !IsAvailableWatchdogBot(
            bot,
            botIncapacitated,
            target,
            dominationPriority
        ))
    {
        return false;
    }

    TeleportEntity(bot, destination, NULL_VECTOR, NULL_VECTOR);

    float now = GetGameTime();
    g_fLastWatchdogTeleportAt[bot] = now;

    if (!dominationPriority && task == BotTask_ReviveIncapacitated)
    {
        // Escalate retries for this exact bot/target rescue: 5 seconds after
        // the first teleport, 10 after the second, 15 after the third, etc.
        // The pair is reset only when this incapacitation/rescue is resolved.
        g_iIncapWatchdogTeleportAttempts[bot][target]++;

        float cooldown = BOT_INCAP_TELEPORT_COOLDOWN_STEP_SECONDS
            * float(g_iIncapWatchdogTeleportAttempts[bot][target]);

        g_fIncapWatchdogTeleportBlockedUntil[bot][target] = now + cooldown;
    }

    AssignBotTask(bot, target, task);
    g_fNextBotThink[bot] = 0.0;
    return true;
}

bool GetWatchdogSafeDestination(int target, float destination[3])
{
    if (!IsAliveSurvivor(target) || !g_bHasLastSafePosition[target])
    {
        return false;
    }

    destination[0] = g_fLastSafePosition[target][0];
    destination[1] = g_fLastSafePosition[target][1];
    destination[2] = g_fLastSafePosition[target][2] + 5.0;
    return true;
}

bool GetLedgeApproachPosition(int target, float destination[3])
{
    if (!IsAliveSurvivor(target) || !g_bHasLastSafePosition[target])
    {
        return false;
    }

    float targetOrigin[3];
    GetClientAbsOrigin(target, targetOrigin);

    float deltaX = g_fLastSafePosition[target][0] - targetOrigin[0];
    float deltaY = g_fLastSafePosition[target][1] - targetOrigin[1];
    float horizontalDistance = SquareRoot(
        (deltaX * deltaX) + (deltaY * deltaY)
    );

    if (horizontalDistance > LEDGE_APPROACH_STANDOFF)
    {
        float scale = LEDGE_APPROACH_STANDOFF / horizontalDistance;
        destination[0] = targetOrigin[0] + (deltaX * scale);
        destination[1] = targetOrigin[1] + (deltaY * scale);
    }
    else
    {
        destination[0] = g_fLastSafePosition[target][0];
        destination[1] = g_fLastSafePosition[target][1];
    }

    destination[2] = g_fLastSafePosition[target][2] + 5.0;
    return true;
}

bool IsValidWatchdogDominatedTarget(int target)
{
    return IsAliveSurvivor(target)
        && g_bHasLastSafePosition[target]
        && IsControlledByInfected(target);
}

bool IsValidWatchdogLedgeTarget(int target)
{
    return IsLedgeHanging(target)
        && g_bHasLastSafePosition[target]
        && !IsControlledByInfected(target)
        && !IsReviveProtected(target);
}

bool IsValidWatchdogIncapacitatedTarget(int target)
{
    return IsTreatingAsIncapacitated(target)
        && !IsLedgeHanging(target)
        && !IsControlledByInfected(target)
        && g_bHasLastSafePosition[target]
        && !IsReviveProtected(target);
}

bool HasBotReservedForLedgeTarget(int target)
{
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (g_iLedgeRescueTarget[bot] == target
            && IsBotReservedForLedgeRescue(bot))
        {
            return true;
        }
    }

    return false;
}

bool IsBotReservedForLedgeRescue(int bot)
{
    if (bot <= 0 || bot > MaxClients)
    {
        return false;
    }

    int target = g_iLedgeRescueTarget[bot];
    if (target <= 0)
    {
        return false;
    }

    if (!IsAliveSurvivorBot(bot)
        || IsLedgeHanging(bot)
        || IsControlledByInfected(bot)
        || IsBeingRevived(bot)
        || !IsAliveSurvivor(target)
        || !IsLedgeHanging(target)
        || IsControlledByInfected(target))
    {
        g_iLedgeRescueTarget[bot] = 0;
        EndIncapUseMask(bot, true);
        return false;
    }

    int reviveOwner = GetReviveOwner(target);
    if (reviveOwner > 0 && reviveOwner != bot)
    {
        g_iLedgeRescueTarget[bot] = 0;
        EndIncapUseMask(bot, true);
        return false;
    }

    int reviveTarget = GetClientReviveTarget(bot);
    if (reviveTarget > 0 && reviveTarget != target)
    {
        g_iLedgeRescueTarget[bot] = 0;
        EndIncapUseMask(bot, true);
        return false;
    }

    int revivePartner = g_iRevivePartner[bot];
    if (revivePartner > 0
        && revivePartner != target
        && GetGameTime() <= g_fReviveBeginGraceUntil[bot])
    {
        g_iLedgeRescueTarget[bot] = 0;
        EndIncapUseMask(bot, true);
        return false;
    }

    return true;
}

void ReserveWatchdogPair(
    int bot,
    int target,
    bool usedBots[MAXPLAYERS + 1]
)
{
    usedBots[bot] = true;

    if (IsFakeClient(target))
    {
        usedBots[target] = true;
    }
}

int FindNearestIncapacitatedTarget(int client, bool botsOnly)
{
    int bestTarget = 0;
    float bestDistance = 99999999.0;

    float clientOrigin[3];
    GetClientAbsOrigin(client, clientOrigin);

    for (int target = 1; target <= MaxClients; target++)
    {
        if (!IsValidIncapacitatedTarget(client, target)
            || IsFakeClient(target) != botsOnly)
        {
            continue;
        }

        float targetOrigin[3];
        GetClientAbsOrigin(target, targetOrigin);
        float distance = GetVectorDistance(clientOrigin, targetOrigin);

        if (distance < bestDistance)
        {
            bestDistance = distance;
            bestTarget = target;
        }
    }

    return bestTarget;
}

int FindNearestStandingTarget(int client, bool botsOnly)
{
    int bestTarget = 0;
    float bestDistance = 99999999.0;

    float clientOrigin[3];
    GetClientAbsOrigin(client, clientOrigin);

    for (int target = 1; target <= MaxClients; target++)
    {
        if (!IsValidStandingTarget(client, target)
            || IsFakeClient(target) != botsOnly)
        {
            continue;
        }

        float targetOrigin[3];
        GetClientAbsOrigin(target, targetOrigin);
        float distance = GetVectorDistance(clientOrigin, targetOrigin);

        if (distance < bestDistance)
        {
            bestDistance = distance;
            bestTarget = target;
        }
    }

    return bestTarget;
}

bool IsValidIncapacitatedTarget(int client, int target)
{
    if (target <= 0 || target > MaxClients || target == client)
    {
        return false;
    }

    return IsIncapacitatedSurvivor(target)
        && !IsLedgeHanging(target)
        && !IsControlledByInfected(target)
        && !IsBeingRevived(target);
}

bool IsValidStandingTarget(int client, int target)
{
    if (target <= 0 || target > MaxClients || target == client)
    {
        return false;
    }

    return IsAliveSurvivor(target)
        && !IsIncapacitatedSurvivor(target)
        && !g_bIncapUseMaskActive[target]
        && !IsLedgeHanging(target)
        && !IsControlledByInfected(target)
        && GetClientReviveTarget(target) <= 0;
}

bool CommandBotToTarget(int client, int target)
{
    if (target <= 0
        || target > MaxClients
        || !IsClientInGame(target))
    {
        return false;
    }

    float targetOrigin[3];
    GetClientAbsOrigin(target, targetOrigin);
    return CommandBotToPosition(client, targetOrigin);
}

bool CommandBotToPosition(int client, float destination[3])
{
    if (!IsAliveSurvivorBot(client))
    {
        return false;
    }

    if (g_bBotMoveCommandActive[client])
    {
        // CommandABot keeps the original fixed destination. Replace the command
        // when the desired position moved far enough that the old path is stale.
        if (GetVectorDistance(
                g_fBotMoveDestination[client],
                destination
            ) < BOT_MOVE_REFRESH_DISTANCE)
        {
            return true;
        }

        L4D2_CommandABot(client, 0, BOT_CMD_RESET);
        g_bBotMoveCommandActive[client] = false;
    }

    // Left4DHooks executes BOT_CMD_MOVE through VScript, but the native
    // returns false even after issuing the command. Track it locally so the
    // command is not restarted every user-command frame.
    L4D2_CommandABot(
        client,
        0,
        BOT_CMD_MOVE,
        destination
    );

    g_bBotMoveCommandActive[client] = true;
    g_fBotMoveDestination[client][0] = destination[0];
    g_fBotMoveDestination[client][1] = destination[1];
    g_fBotMoveDestination[client][2] = destination[2];

    return true;
}

void ResetBotMoveCommand(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    bool wasActive = g_bBotMoveCommandActive[client];
    g_bBotMoveCommandActive[client] = false;

    g_fBotMoveDestination[client][0] = 0.0;
    g_fBotMoveDestination[client][1] = 0.0;
    g_fBotMoveDestination[client][2] = 0.0;

    if (!wasActive)
    {
        return;
    }

    if (IsClientInGame(client)
        && IsFakeClient(client)
        && GetClientTeam(client) == TEAM_SURVIVOR
        && GetFeatureStatus(FeatureType_Native, "L4D2_CommandABot") == FeatureStatus_Available)
    {
        L4D2_CommandABot(client, 0, BOT_CMD_RESET);
    }
}

void ResetBotTask(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    ResetBotMoveCommand(client);
    g_fNextBotThink[client] = 0.0;
    g_iBotTarget[client] = 0;
    g_eBotTask[client] = BotTask_None;
}

void RestartBotTaskTiming(int client)
{
    if (!IsAliveSurvivorBot(client))
    {
        return;
    }

    ResetBotTask(client);
    g_fNextBotThink[client] = 0.0;
}

void ClearBotTasksTargetingClient(int target)
{
    if (target <= 0 || target > MaxClients)
    {
        return;
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        if (g_iBotTarget[client] == target)
        {
            AssignBotTask(client, 0, BotTask_None);
        }
    }
}

bool ShouldAllowNormalUse(int client)
{
    if (IsBeingRevived(client))
    {
        return false;
    }

    if (GetClientReviveTarget(client) > 0
        || view_as<int>(L4D2_GetPlayerUseAction(client)) != 0)
    {
        return true;
    }

    bool wasMasked = g_bIncapUseMaskActive[client];
    if (!wasMasked)
    {
        SetIncapProp(client, false);
    }

    int entity = L4D_FindUseEntity(client, false, NORMAL_USE_RANGE);
    int player = L4D_FindUseEntity(client, true, NORMAL_USE_RANGE);

    if (!wasMasked)
    {
        SetIncapProp(client, true);
    }

    return IsValidUseTarget(client, entity)
        || IsValidUseTarget(client, player);
}

bool IsValidUseTarget(int client, int entity)
{
    if (entity <= 0 || entity == client)
    {
        return false;
    }

    if (entity <= MaxClients)
    {
        return IsClientInGame(entity);
    }

    return IsValidEntity(entity);
}

void BeginIncapUseMask(int client)
{
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    g_bIncapUseMaskActive[client] = true;
    SetIncapProp(client, false);
}

void EndIncapUseMask(int client, bool restore)
{
    if (client <= 0 || client > MaxClients || !g_bIncapUseMaskActive[client])
    {
        return;
    }

    g_bIncapUseMaskActive[client] = false;

    if (restore && IsAliveSurvivor(client))
    {
        SetIncapProp(client, true);
    }
}

void SetIncapProp(int client, bool incapacitated)
{
    if (client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && HasEntProp(client, Prop_Send, "m_isIncapacitated"))
    {
        SetEntProp(client, Prop_Send, "m_isIncapacitated", incapacitated ? 1 : 0, 1);
    }
}

public Action OnSurvivorTakeDamage(
    int victim,
    int &attacker,
    int &inflictor,
    float &damage,
    int &damagetype,
    int &weapon,
    float damageForce[3],
    float damagePosition[3],
    int damagecustom
)
{
    if (damage <= 0.0
        || !IsAliveSurvivor(victim)
        || !IsReviveProtected(victim))
    {
        return Plugin_Continue;
    }

    damage = 0.0;
    return Plugin_Handled;
}

bool IsReviveProtected(int client)
{
    int target = GetClientReviveTarget(client);
    if (IsAliveSurvivor(target))
    {
        return true;
    }

    int owner = GetReviveOwner(client);
    if (IsAliveSurvivor(owner))
    {
        return true;
    }

    int partner = g_iRevivePartner[client];
    return IsAliveSurvivor(partner)
        && GetGameTime() <= g_fReviveBeginGraceUntil[client];
}

void SetRevivePair(int reviver, int subject)
{
    if (!IsAliveSurvivor(reviver) || !IsAliveSurvivor(subject))
    {
        return;
    }

    float graceUntil = GetGameTime() + REVIVE_BEGIN_GRACE;

    g_iRevivePartner[reviver] = subject;
    g_iRevivePartner[subject] = reviver;
    g_fReviveBeginGraceUntil[reviver] = graceUntil;
    g_fReviveBeginGraceUntil[subject] = graceUntil;
}

void ClearRevivePair(int reviver, int subject)
{
    if (reviver > 0 && reviver <= MaxClients)
    {
        g_iRevivePartner[reviver] = 0;
        g_fReviveBeginGraceUntil[reviver] = 0.0;
    }

    if (subject > 0 && subject <= MaxClients)
    {
        g_iRevivePartner[subject] = 0;
        g_fReviveBeginGraceUntil[subject] = 0.0;
    }
}

void ClearRevivePairForClient(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    int partner = g_iRevivePartner[client];

    g_iRevivePartner[client] = 0;
    g_fReviveBeginGraceUntil[client] = 0.0;

    if (partner > 0
        && partner <= MaxClients
        && g_iRevivePartner[partner] == client)
    {
        g_iRevivePartner[partner] = 0;
        g_fReviveBeginGraceUntil[partner] = 0.0;
    }
}

void QueueIncapMagnum(int client)
{
    if (!IsAliveSurvivor(client) || g_bMagnumEquipQueued[client])
    {
        return;
    }

    g_bMagnumEquipQueued[client] = true;
    RequestFrame(Frame_EquipIncapMagnum, GetClientUserId(client));
}

public void Frame_EquipIncapMagnum(any userId)
{
    int client = GetClientOfUserId(userId);
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_bMagnumEquipQueued[client] = false;

    if (!IsTreatingAsIncapacitated(client))
    {
        return;
    }

    SaveCurrentSecondary(client);

    int current = GetPlayerWeaponSlot(client, SECONDARY_WEAPON_SLOT);
    if (!IsMagnumWeapon(current))
    {
        RemoveWeaponEntity(client, current);

        int magnum = GivePlayerItem(client, "weapon_pistol_magnum");
        if (magnum > MaxClients && IsValidEntity(magnum))
        {
            EquipPlayerWeapon(client, magnum);
            g_iIncapMagnumRef[client] = EntIndexToEntRef(magnum);
            SetWeaponClip(magnum, MAGNUM_CLIP_SIZE);
        }
    }
    else
    {
        g_iIncapMagnumRef[client] = EntIndexToEntRef(current);
        SetWeaponClip(current, MAGNUM_CLIP_SIZE);
    }
}

public void Frame_RefillIncapMagnum(any userId)
{
    int client = GetClientOfUserId(userId);
    if (!IsTreatingAsIncapacitated(client))
    {
        return;
    }

    MaintainIncapMagnum(client);
}

void MaintainIncapMagnum(int client)
{
    int magnum = GetPlayerWeaponSlot(client, SECONDARY_WEAPON_SLOT);
    if (!IsMagnumWeapon(magnum))
    {
        QueueIncapMagnum(client);
        return;
    }

    g_iIncapMagnumRef[client] = EntIndexToEntRef(magnum);
    SetWeaponClip(magnum, MAGNUM_CLIP_SIZE);
}

void SaveCurrentSecondary(int client)
{
    if (!IsAliveSurvivor(client)
        || g_eSavedSecondary[client] != SavedSecondary_None)
    {
        return;
    }

    int weapon = GetPlayerWeaponSlot(client, SECONDARY_WEAPON_SLOT);
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return;
    }

    char classname[64];
    GetEntityClassname(weapon, classname, sizeof(classname));

    if (StrEqual(classname, "weapon_pistol_magnum", false))
    {
        g_eSavedSecondary[client] = SavedSecondary_Magnum;
    }
    else if (StrEqual(classname, "weapon_pistol", false))
    {
        g_eSavedSecondary[client] = IsDualPistol(weapon, client)
            ? SavedSecondary_DualPistols
            : SavedSecondary_Pistol;
    }
    else if (StrEqual(classname, "weapon_melee", false))
    {
        g_eSavedSecondary[client] = SavedSecondary_Melee;
        GetMeleeScriptName(weapon, g_sSavedMeleeScript[client], sizeof(g_sSavedMeleeScript[]));
    }
    else if (StrEqual(classname, "weapon_chainsaw", false))
    {
        g_eSavedSecondary[client] = SavedSecondary_Chainsaw;
    }
}

public void Frame_RestoreSavedSecondary(any userId)
{
    int client = GetClientOfUserId(userId);
    if (!IsAliveSurvivor(client) || IsTreatingAsIncapacitated(client))
    {
        return;
    }

    RestoreSavedSecondary(client, false);
}

void RestoreSavedSecondary(int client, bool force)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || g_eSavedSecondary[client] == SavedSecondary_None)
    {
        return;
    }

    if (!force && IsTreatingAsIncapacitated(client))
    {
        return;
    }

    SavedSecondaryType saved = g_eSavedSecondary[client];
    char meleeScript[64];
    strcopy(meleeScript, sizeof(meleeScript), g_sSavedMeleeScript[client]);

    int current = GetPlayerWeaponSlot(client, SECONDARY_WEAPON_SLOT);

    // The game can restore the original secondary before this frame executes.
    // If it already matches the saved weapon, keep it instead of giving a duplicate.
    if (DoesSecondaryMatchSaved(client, current, saved, meleeScript))
    {
        ClearSavedSecondary(client);
        return;
    }

    if (saved == SavedSecondary_Magnum)
    {
        ClearSavedSecondary(client);
        return;
    }

    // Remove whatever currently occupies the secondary slot before recreating
    // the saved weapon. This also removes the temporary incapacitated Magnum.
    RemoveWeaponEntity(client, current);

    switch (saved)
    {
        case SavedSecondary_Pistol:
        {
            GiveAndEquipWeapon(client, "weapon_pistol");
        }

        case SavedSecondary_DualPistols:
        {
            GiveAndEquipWeapon(client, "weapon_pistol");
            GiveAndEquipWeapon(client, "weapon_pistol");
        }

        case SavedSecondary_Melee:
        {
            if (meleeScript[0] != '\0')
            {
                GiveItemByCommand(client, meleeScript);
            }
        }

        case SavedSecondary_Chainsaw:
        {
            GiveAndEquipWeapon(client, "weapon_chainsaw");
        }
    }

    if (GetPlayerWeaponSlot(client, SECONDARY_WEAPON_SLOT) <= MaxClients)
    {
        GiveAndEquipWeapon(client, "weapon_pistol");
    }

    ClearSavedSecondary(client);
}

bool DoesSecondaryMatchSaved(
    int client,
    int weapon,
    SavedSecondaryType saved,
    const char[] meleeScript
)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return false;
    }

    char classname[64];
    GetEntityClassname(weapon, classname, sizeof(classname));

    switch (saved)
    {
        case SavedSecondary_Pistol:
        {
            return StrEqual(classname, "weapon_pistol", false)
                && !IsDualPistol(weapon, client);
        }

        case SavedSecondary_DualPistols:
        {
            return StrEqual(classname, "weapon_pistol", false)
                && IsDualPistol(weapon, client);
        }

        case SavedSecondary_Magnum:
        {
            return StrEqual(classname, "weapon_pistol_magnum", false);
        }

        case SavedSecondary_Melee:
        {
            if (!StrEqual(classname, "weapon_melee", false))
            {
                return false;
            }

            char currentScript[64];
            GetMeleeScriptName(weapon, currentScript, sizeof(currentScript));
            return meleeScript[0] != '\0'
                && StrEqual(currentScript, meleeScript, false);
        }

        case SavedSecondary_Chainsaw:
        {
            return StrEqual(classname, "weapon_chainsaw", false);
        }
    }

    return false;
}

void TransferSafePositionState(int source, int destination)
{
    if (source <= 0
        || source > MaxClients
        || destination <= 0
        || destination > MaxClients)
    {
        return;
    }

    g_bHasLastSafePosition[destination] = g_bHasLastSafePosition[source];
    g_fLastSafePosition[destination][0] = g_fLastSafePosition[source][0];
    g_fLastSafePosition[destination][1] = g_fLastSafePosition[source][1];
    g_fLastSafePosition[destination][2] = g_fLastSafePosition[source][2];

    ClearSafePositionState(source);
}

void ClearSafePositionState(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_bHasLastSafePosition[client] = false;
    g_fLastSafePosition[client][0] = 0.0;
    g_fLastSafePosition[client][1] = 0.0;
    g_fLastSafePosition[client][2] = 0.0;
    g_iLedgeRescueTarget[client] = 0;

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (g_iLedgeRescueTarget[bot] == client)
        {
            g_iLedgeRescueTarget[bot] = 0;
        }
    }
}

void TransferIncapWeaponState(int source, int destination)
{
    if (source <= 0
        || source > MaxClients
        || destination <= 0
        || destination > MaxClients)
    {
        return;
    }

    g_eSavedSecondary[destination] = g_eSavedSecondary[source];
    strcopy(
        g_sSavedMeleeScript[destination],
        sizeof(g_sSavedMeleeScript[]),
        g_sSavedMeleeScript[source]
    );
    g_iIncapMagnumRef[destination] = g_iIncapMagnumRef[source];

    ClearSavedSecondary(source);
}

void ClearSavedSecondary(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_eSavedSecondary[client] = SavedSecondary_None;
    g_sSavedMeleeScript[client][0] = '\0';
    g_bMagnumEquipQueued[client] = false;
    g_iIncapMagnumRef[client] = INVALID_ENT_REFERENCE;
}

bool IsDualPistol(int weapon, int client)
{
    if (weapon > MaxClients && IsValidEntity(weapon))
    {
        if (HasEntProp(weapon, Prop_Send, "m_isDualWielding"))
        {
            return GetEntProp(weapon, Prop_Send, "m_isDualWielding", 1) != 0;
        }

        if (HasEntProp(weapon, Prop_Data, "m_isDualWielding"))
        {
            return GetEntProp(weapon, Prop_Data, "m_isDualWielding", 1) != 0;
        }
    }

    if (IsClientInGame(client) && HasEntProp(client, Prop_Send, "m_hasDualWeapons"))
    {
        return GetEntProp(client, Prop_Send, "m_hasDualWeapons", 1) != 0;
    }

    return false;
}

void GetMeleeScriptName(int weapon, char[] scriptName, int maxLength)
{
    scriptName[0] = '\0';

    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return;
    }

    if (HasEntProp(weapon, Prop_Data, "m_strMapSetScriptName"))
    {
        GetEntPropString(weapon, Prop_Data, "m_strMapSetScriptName", scriptName, maxLength);
    }
    else if (HasEntProp(weapon, Prop_Send, "m_strMapSetScriptName"))
    {
        GetEntPropString(weapon, Prop_Send, "m_strMapSetScriptName", scriptName, maxLength);
    }
}

void GiveAndEquipWeapon(int client, const char[] classname)
{
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    int weapon = GivePlayerItem(client, classname);
    if (weapon > MaxClients && IsValidEntity(weapon))
    {
        EquipPlayerWeapon(client, weapon);
    }
}

void GiveItemByCommand(int client, const char[] itemName)
{
    if (!IsAliveSurvivor(client) || itemName[0] == '\0')
    {
        return;
    }

    int flags = GetCommandFlags("give");
    if (flags == -1)
    {
        return;
    }

    SetCommandFlags("give", flags & ~FCVAR_CHEAT);
    FakeClientCommand(client, "give %s", itemName);
    SetCommandFlags("give", flags);
}

void RemoveWeaponEntity(int client, int weapon)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return;
    }

    RemovePlayerItem(client, weapon);

    if (IsValidEntity(weapon))
    {
        RemoveEntity(weapon);
    }
}

bool IsMagnumWeapon(int weapon)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return false;
    }

    char classname[64];
    GetEntityClassname(weapon, classname, sizeof(classname));
    return StrEqual(classname, "weapon_pistol_magnum", false);
}

void SetWeaponClip(int weapon, int clip)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return;
    }

    if (HasEntProp(weapon, Prop_Data, "m_iClip1"))
    {
        SetEntProp(weapon, Prop_Data, "m_iClip1", clip);
    }
    else if (HasEntProp(weapon, Prop_Send, "m_iClip1"))
    {
        SetEntProp(weapon, Prop_Send, "m_iClip1", clip);
    }
}

void AimAtClient(int client, int target, float angles[3])
{
    float from[3];
    float to[3];
    float direction[3];

    GetClientEyePosition(client, from);
    GetClientEyePosition(target, to);
    MakeVectorFromPoints(from, to, direction);
    GetVectorAngles(direction, angles);
}

void StopBotMovement(int &buttons, float vel[3])
{
    buttons &= ~IN_FORWARD;
    buttons &= ~IN_BACK;
    buttons &= ~IN_MOVELEFT;
    buttons &= ~IN_MOVERIGHT;
    vel[0] = 0.0;
    vel[1] = 0.0;
}

bool IsCloseEnoughToPosition(
    int client,
    const float position[3],
    float distance
)
{
    if (!IsAliveSurvivor(client))
    {
        return false;
    }

    float clientOrigin[3];
    GetClientAbsOrigin(client, clientOrigin);
    return GetVectorDistance(clientOrigin, position) <= distance;
}

bool IsCloseEnough(int client, int target, float distance)
{
    if (!IsAliveSurvivor(client) || !IsAliveSurvivor(target))
    {
        return false;
    }

    float clientOrigin[3];
    float targetOrigin[3];

    GetClientAbsOrigin(client, clientOrigin);
    GetClientAbsOrigin(target, targetOrigin);

    return GetVectorDistance(clientOrigin, targetOrigin) <= distance;
}


int GetClientReviveTarget(int client)
{
    if (!IsAliveSurvivor(client)
        || !HasEntProp(client, Prop_Send, "m_reviveTarget"))
    {
        return 0;
    }

    int target = GetEntPropEnt(client, Prop_Send, "m_reviveTarget");
    return IsAliveSurvivor(target) ? target : 0;
}

int GetReviveOwner(int client)
{
    if (!IsAliveSurvivor(client)
        || !HasEntProp(client, Prop_Send, "m_reviveOwner"))
    {
        return 0;
    }

    int owner = GetEntPropEnt(client, Prop_Send, "m_reviveOwner");
    return IsAliveSurvivor(owner) ? owner : 0;
}

bool IsBeingRevived(int client)
{
    return GetReviveOwner(client) > 0;
}

bool IsTreatingAsIncapacitated(int client)
{
    return g_bIncapUseMaskActive[client]
        || IsIncapacitatedSurvivor(client);
}

bool IsIncapacitatedSurvivor(int client)
{
    return IsAliveSurvivor(client)
        && HasEntProp(client, Prop_Send, "m_isIncapacitated")
        && GetEntProp(client, Prop_Send, "m_isIncapacitated", 1) != 0;
}

bool IsAliveSurvivorBot(int client)
{
    return IsAliveSurvivor(client) && IsFakeClient(client);
}

bool IsAliveSurvivor(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && IsPlayerAlive(client)
        && GetClientTeam(client) == TEAM_SURVIVOR;
}

bool IsLedgeHanging(int client)
{
    return IsAliveSurvivor(client)
        && HasEntProp(client, Prop_Send, "m_isHangingFromLedge")
        && GetEntProp(client, Prop_Send, "m_isHangingFromLedge", 1) != 0;
}

bool IsControlledByInfected(int client)
{
    if (!IsAliveSurvivor(client))
    {
        return false;
    }

    if (GetFeatureStatus(
            FeatureType_Native,
            "L4D2_GetSpecialInfectedDominatingMe"
        ) == FeatureStatus_Available)
    {
        if (L4D2_GetSpecialInfectedDominatingMe(client) > 0)
        {
            return true;
        }
    }

    return GetDominatingInfectedFromSendProps(client) > 0;
}

int GetDominatingInfectedFromSendProps(int client)
{
    int attacker = GetSendPropEntityOrDefault(client, "m_pummelAttacker", -1);
    if (attacker > 0)
    {
        return attacker;
    }

    attacker = GetSendPropEntityOrDefault(client, "m_carryAttacker", -1);
    if (attacker > 0)
    {
        return attacker;
    }

    attacker = GetSendPropEntityOrDefault(client, "m_pounceAttacker", -1);
    if (attacker > 0)
    {
        return attacker;
    }

    attacker = GetSendPropEntityOrDefault(client, "m_tongueOwner", -1);
    if (attacker > 0)
    {
        return attacker;
    }

    return GetSendPropEntityOrDefault(client, "m_jockeyAttacker", -1);
}

int GetSendPropEntityOrDefault(int client, const char[] prop, int defaultValue)
{
    if (IsAliveSurvivor(client) && HasEntProp(client, Prop_Send, prop))
    {
        return GetEntPropEnt(client, Prop_Send, prop);
    }

    return defaultValue;
}

void PrintIncapHelp(int client)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || IsFakeClient(client))
    {
        return;
    }

    RbsIncapLanguage language = GetRbsIncapLanguage(client);
    CPrintToChat(client, "%s %s", CHAT_PREFIX, g_sIncapHelpMessage[language]);
}

RbsIncapLanguage GetRbsIncapLanguage(int client)
{
    if (client <= 0 || client > MaxClients || !IsClientInGame(client) || IsFakeClient(client))
    {
        return RbsIncapLanguage_English;
    }

    int languageId = GetClientLanguage(client);
    if (languageId < 0 || languageId >= GetLanguageCount())
    {
        return RbsIncapLanguage_English;
    }

    char languageCode[MAX_LANGUAGE_CODE_LENGTH];
    GetLanguageInfo(languageId, languageCode, sizeof(languageCode));

    if (StrEqual(languageCode, "bp", false)
        || StrContains(languageCode, "pt", false) == 0)
    {
        return RbsIncapLanguage_Portuguese;
    }

    if (StrEqual(languageCode, "las", false)
        || StrContains(languageCode, "es", false) == 0)
    {
        return RbsIncapLanguage_Spanish;
    }

    return RbsIncapLanguage_English;
}

void ResetClientState(int client, bool restoreWeapon)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    ClearRevivePairForClient(client);
    ResetBotTask(client);
    EndIncapUseMask(client, false);
    ClearSafePositionState(client);
    g_fLastWatchdogTeleportAt[client] = 0.0;
    ClearIncapWatchdogRescueStateForClient(client);

    if (restoreWeapon && IsClientInGame(client))
    {
        RestoreSavedSecondary(client, true);
    }
    else
    {
        ClearSavedSecondary(client);
    }
}

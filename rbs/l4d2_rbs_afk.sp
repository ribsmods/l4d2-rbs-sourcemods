#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS AFK - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. This plugin supports Left 4 Dead 2 only.
 * 6. !afk, !a, !idle and !away move an active Survivor directly to Spectator using the proven manual-AFK path, mark the human AFK, unlink any temporary idle-bot association, and clear any pending native takeover request. Initialize the spectator camera once after unlinking on manual AFK or an actual lone-native-idle conversion: use chase mode and watch the released living available Survivor bot, otherwise another living available bot (standing before incapacitated), otherwise a living human Survivor. Do not reserve the bot or continuously force the observer target; do not reinitialize an already-unlinked manual AFK camera in the lone-idle timer. The engine's real go_away_from_keyboard/automatic idle path remains native when multiple humans are present; if the idling human is the only real human in-game, convert that human to a real Spectator after player_bot_replace so its Survivor bot becomes available to other players.
 * 7. Print a localized death-specific reminder telling a dead human Survivor to use !join directly only when at least one living, unreserved Survivor bot is available to that client, and print a separate localized Spectator-entry reminder telling Spectators to use !join. A dead human Survivor may use !join without !afk and may take over only an available, unreserved, living Survivor bot; if a preferred bot is dead/unavailable or takeover fails, continue trying other available living bots. An alive active Survivor may use !join Character directly to switch to that exact available, unreserved Survivor bot without !afk; this path must not fall back to a different character. The active player's current Survivor is released to bot control as part of the switch. A plain !join without a character still requires the active living Survivor to use !afk first. Moving a dead or active Survivor to Spectator is permitted only as part of its direct takeover attempt. A death reminder suppresses the Spectator-entry reminder for 30 seconds. Never repeat either reminder on a timer. !join and !j (including !jn, !jr, !jc, !je, !jb, !jz, !jf and !jl) may only take over an existing Survivor bot and must never create one.
 * 8. Localize all fixed player-facing text using native SourceMod phrase files in the 12 RBS languages. Use %T with the actual recipient; preserve command names, character identifiers and English server logs.
 * 9. sb_all_bot_game is controlled exclusively by real-human connection presence, never AFK state, team, life state or loading state: set it to 1 as soon as any non-fake human connects, and keep it at 1 while any real human remains connected (including loading, unassigned, Spectator, dead, native-idle or manually AFK players). AFK transitions, deaths, team changes, round starts and map changes must never turn it off. When the last real human disconnects, set it to 1 and reset the empty-room recovery counter. Maintain at most one global repeating 60-second empty-room heartbeat; it performs recovery work only when no real humans are connected and sb_all_bot_game is already 1. Stage 1: while empty away from the default map, leave sb_all_bot_game unchanged for three consecutive one-minute checks, then change to the default map and reset the strike count. Stage 2: once the default map loads, start a fresh three-check empty streak while leaving sb_all_bot_game unchanged; only after the third default-map empty heartbeat may hibernation begin: first set sv_allow_lobby_connect_only to 1, then set sb_all_bot_game to 0. This final hibernation step is the only plugin path allowed to set sb_all_bot_game to 0. Any real human presence immediately restores sb_all_bot_game to 1, clears the empty recovery count and requires a fresh empty period. Map transitions recreate the heartbeat cleanly. !unreserve always clears the lobby reservation manually. One global repeating 60-second reservation timer checks sv_hosting_lobby, and only clears the reservation with sv_cookie 0 when exactly four real in-game humans are present and the configured human-player limit is greater than four; a full four-slot server therefore does nothing. Do not automatically re-reserve, and do not manage sv_lobby_cookie or sv_hibernate_when_empty. sv_allow_lobby_connect_only is 1 on map start; once per map, the first real human connection arms a 30-second fallback that sets it to 0, while humans carried across a map transition arm that fallback on their first spawn in the new map; player_left_start_area or the starting checkpoint door opening sets it to 0 immediately; map_transition or finale_vehicle_leaving sets it back to 1; existing empty-room heartbeat handling remains unchanged.
 * 10. For Spectators/native-idle humans, unnamed !join tries the available Survivor bot currently being spectated, then the previous AFK bot if it is still alive, then every available Survivor bot ordered standing -> incapacitated -> dead. For a dead human Survivor, !join uses the observed available bot if alive, then the previous AFK bot if alive, then every available living Survivor bot ordered standing -> incapacitated/ledge-hanging; dead bots are never selected by this dead-player path. For an alive active Survivor using !join Character, only that exact available character bot is attempted; do not take over a different character if the requested bot is unavailable or the takeover fails.
 * 11. !join Character and !j<character initial> (for example, !jz for Zoey) try that exact available Survivor model first for Spectators/native-idle humans, with the normal fallback order if unavailable or takeover fails. For a dead human Survivor, the requested character is eligible only if that bot is alive and available; otherwise continue to another available living bot. For an alive active Survivor, the requested character must be exact and available; switch directly without !afk, and never fall back to another character.
 * 12. Valid !join/!j (including compact !j<character initial> aliases) and Survivor jointeam requests execute immediately, without a countdown, hint or sound. Native bot takeover requests use the same selection path on the next game frame to avoid re-entering the native takeover hook; capture the available observed bot (or absence of one) in the native hook and never substitute a later observer target. Entering AFK/idle, completing a takeover or changing maps clears pending native requests. Native automatic idle itself is left untouched.
 * 13. Never teleport Survivor bots or track Survivor positions for teleportation.
 * 14. Send localized AFK chat through MultiColors C_SayText2 (USERMSG_BLOCKHOOKS). Do not send fixed plugin text to runtime LibreTranslate. Preserve chat/console reply routing.
 * 15. Require confirmed PData group membership only for direct client-console executions of the registered sm_afk/sm_join aliases. SourceMod chat triggers (! and /) remain available to non-members; deny console execution with localized chat and hint feedback directing the player to !groupcheck.
 * 16. Keep verbose [RBS AFK TRACE] diagnostics behind the source-level g_bDebug flag, disabled by default; normal operational logs remain unchanged.
 */

// Version 2.24 - Restore the AFK-state setter required by manual/native AFK and join behavior; keep it independent from sb_all_bot_game.
// Version 2.23 - Keep sb_all_bot_game=1 whenever any real human is connected, regardless of AFK/team/alive/loading state; allow 0 only after the two-stage empty-server hibernation checks.
// Version 2.20 - Initialize AFK camera in chase mode with living bot then human fallback; avoid resetting an already initialized manual AFK camera in the lone-idle conversion.
// Version 2.19 - Initialize the manual-AFK observer to the released living Survivor once; preserve subsequent free spectator selection and native observer capture.
// Version 2.18 - Trace incoming AFK/join commands and sampled player input to diagnose rapid AFK/return cycles; no gameplay changes.
// Version 2.17 - Gate all verbose AFK traces behind g_bDebug (default false); preserve takeover behavior and normal logs.
// Version 2.16 - Capture native takeover observer before deferral; never replace it with a next-frame observer. Keep diagnostic traces.
// Version 2.15 - Diagnostic build: trace AFK replacement, observer/linked bot, candidate order and SDK takeover result; no selection changes.
// Version 2.14 - Use literal !afk/!join membership phrases; remove command-name substitution and keep hints within 70 characters.
// Version 2.12 - Shorten membership hints to 70 characters; guard REQUIRE_PLUGIN against redefinition.
// Version 2.11 - Gate direct console use of AFK/join aliases with RBSPData_IsMember; keep SourceMod chat triggers unrestricted.
// Version 2.08 - Add compact !j<character initial> aliases for all eight Survivor characters.
// Version 2.07 - Send the death !join reminder only when a living, unreserved Survivor bot is available.
// Version 2.06 - Allow alive active Survivors to use !join Character to switch directly to that exact available, unreserved Survivor bot without !afk; plain !join still requires !afk.
// Version 2.05 - Allow dead human Survivors to use !join directly and take over an available living, unreserved Survivor bot without !afk first.
// Version 2.04 - Remove the three-second takeover countdown, hint and sound; join immediately, with native takeover deferred only to the next game frame.
// Version 2.03 - Native 12-language phrase file and hook-bypassing AFK chat; preserve countdown and idle suppression.
// Version 2.02 - Restore localized hints and sound at every second of the three-second takeover countdown.
// Version 2.01 - Increase the takeover delay to three seconds; keep teleportation removed.
// Version 2.00 - Remove all AFK bot teleport and position tracking code; use a single one-second takeover timer with no extra join delay.
// Version 1.99 - Start the full 5-second takeover countdown only when a valid leave-AFK/takeover action is attempted; time spent idle no longer consumes the countdown.
// Version 1.98 - Simplify the takeover countdown hints to "Joining in 5..." through "Joining in 1..." and execute the stored takeover immediately when the countdown expires; remove the obsolete "You can join now" hint.
// Version 1.97 - Remove unused HasAvailableAliveBotForClient helper left behind by earlier join-flow changes; no behavior change.
// Version 1.96 - Split death and Spectator-entry reminders; death tells the player to !afk then !join to switch Survivor and suppresses the Spectator-entry reminder for 30 seconds.
// Version 1.95 - Restore a one-shot localized !join reminder when a human Survivor dies or actually enters Spectator; no repeating reminder timer.
// Version 1.94 - Remove spectator/join reminder chat entirely. Valid takeover actions use only the hint/sound countdown and execute automatically at ready; chat remains only for invalid/non-takeover results or actual takeover failures.
// Version 1.93 - Every valid takeover request now owns the AFK return-lock hint countdown and executes automatically at ready; expired locks are re-armed so valid takeovers never skip the hint, while invalid/non-takeover !join cases still report immediately in chat.
// Version 1.92 - Remove the periodic stranded/rusher Survivor-bot teleport watchdog; keep only the delayed AFK replacement-bot teleport.
// Version 1.91 - Remove obsolete default-empty hibernation flag; heartbeat no longer needs it.
// Version 1.90 - Fix SourcePawn compile errors caused by adjacent string literals in LogMessage calls.
// Version 1.89 - Restore the old reliable heartbeat watchdog pattern: lifecycle hooks freely call EnsureEmptyServerRestoreTimer(), while the timer callback still does nothing whenever humans are present.
// Version 1.88 - Keep the 60-second empty-server heartbeat running for the whole map. With humans present it does nothing; last-human disconnect arms recovery via sb_all_bot_game=1.
// Version 1.87 - Heartbeat is empty-server only; last human disconnect forces sb_all_bot_game=1 and starts staged default-map/hibernation recovery. Remove native-idle heartbeat repair. Increase AFK return lock to 5s and show an on-demand hint/sound countdown only after a blocked rejoin attempt.
// Version 1.86 - Strengthen native/automatic idle protection: player_bot_replace immediately marks the human AFK; when that player is the only real human in-game, convert them to a real Spectator and unlink their Survivor bot so the bot is available to others. Native/automatic idle is handled directly by player_bot_replace.
// Version 1.85 - sb_all_bot_game may become 1 only while at least one real human is in-game;
// empty-room heartbeat never enables it, but still performs staged map recovery and final 0.
// Version 1.65 - simplify !join selection into one ordered path: preferred character,
// spectated bot, previous alive AFK bot, then one shuffled Survivor-bot list sorted
// standing -> incapacitated/ledge-hanging -> dead and exhausted on takeover failures.

#include <sourcemod>
#if !defined REQUIRE_PLUGIN
    #define REQUIRE_PLUGIN
    #define RBS_AFK_DEFINED_REQUIRE_PLUGIN
#endif
#include <l4d2_rbs_pdata>
#if defined RBS_AFK_DEFINED_REQUIRE_PLUGIN
    #undef REQUIRE_PLUGIN
    #undef RBS_AFK_DEFINED_REQUIRE_PLUGIN
#endif
#include <sdktools>
#include <left4dhooks>
#include <multicolors>

#define PLUGIN_VERSION "2.24"
#define AFK_CHAT_PREFIX "\x05[RBS AFK] \x01"

#define TEAM_SPECTATOR 1
#define TEAM_SURVIVOR 2
#define AFK_OBSERVER_MODE_CHASE 5

#define IDLE_CHAT_TOKEN "#L4D_idle_spectator"

#define DEATH_SPECTATOR_REMINDER_COOLDOWN 30.0
#define MANUAL_AFK_UNLINK_INTERVAL 0.10
#define MANUAL_AFK_UNLINK_WINDOW 2.0
#define CHARACTER_NAME_LENGTH 16
#define JOIN_TARGET_LENGTH 32
#define MELEE_SCRIPT_LENGTH 64
#define AFK_MELEE_RESTORE_DELAY 0.3
#define EMPTY_SERVER_HEARTBEAT_INTERVAL 60.0
#define EMPTY_SERVER_REQUIRED_CHECKS 3
#define DEFAULT_EMPTY_MAP "c2m1_highway"
#define LOBBY_UNRESERVE_CHECK_INTERVAL 60.0
#define FIRST_HUMAN_LOBBY_UNLOCK_DELAY 30.0

enum JoinBotState
{
    JoinBotState_Standing = 0,
    JoinBotState_Incapacitated,
    JoinBotState_Dead
};

public Plugin myinfo =
{
    name = "l4d2_rbs_afk",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

// Source-level diagnostic switch; no plugin ConVar.
bool g_bDebug = false;

// Diagnostic-only input samples, captured before engine command processing.
#define AFK_TRACE_INPUT_MASK (IN_ATTACK | IN_ATTACK2 | IN_USE | IN_JUMP)
int g_iTraceButtons[MAXPLAYERS + 1];
int g_iTraceCmdNum[MAXPLAYERS + 1];
float g_fTraceInputTime[MAXPLAYERS + 1];
bool g_bTraceInputSeen[MAXPLAYERS + 1];

ConVar g_hAllBotGame = null;
ConVar g_hMpGamemode = null;
ConVar g_hHostingLobby = null;
ConVar g_hLobbyConnectOnly = null;
UserMsg g_umTextMsg = INVALID_MESSAGE_ID;
Handle g_hSetHumanSpec = null;
Handle g_hTakeOverBot = null;
Handle g_hEmptyServerRestoreTimer = null;
int g_iEmptyServerChecks = 0;
Handle g_hFirstHumanLobbyUnlockTimer = null;
bool g_bFirstHumanLobbyUnlockStarted = false;

bool g_bHadAllBotGame = false;
bool g_bHumanConnected[MAXPLAYERS + 1];
bool g_bHumanAfk[MAXPLAYERS + 1];
bool g_bManualAfkUnlinkTimerActive[MAXPLAYERS + 1];
float g_fManualAfkUnlinkUntil[MAXPLAYERS + 1];
char g_sAfkMelee[MAXPLAYERS + 1][MELEE_SCRIPT_LENGTH];
int g_iAfkMeleeRef[MAXPLAYERS + 1];
int g_iLastAfkBotUserId[MAXPLAYERS + 1];
bool g_bExecutingTakeover[MAXPLAYERS + 1];
bool g_bNativeJoinPending[MAXPLAYERS + 1];
int g_iNativeJoinSpectatedBotUserId[MAXPLAYERS + 1];
float g_fKeepDeadUntil[MAXPLAYERS + 1];
float g_fSuppressSpectatorReminderUntil[MAXPLAYERS + 1];

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    char game[64];
    GetGameFolderName(game, sizeof(game));

    if (!StrEqual(game, "left4dead2", false))
    {
        strcopy(error, errMax, "l4d2_rbs_afk only supports Left 4 Dead 2.");
        return APLRes_Failure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    LoadTranslations("l4d2_rbs_afk.phrases");

    PrepareTakeoverSDKCalls();

    g_hAllBotGame = FindConVar("sb_all_bot_game");
    g_hMpGamemode = FindConVar("mp_gamemode");
    g_hHostingLobby = FindConVar("sv_hosting_lobby");
    g_hLobbyConnectOnly = FindConVar("sv_allow_lobby_connect_only");

    if (g_hAllBotGame != null)
    {
        g_bHadAllBotGame = true;
        g_hAllBotGame.AddChangeHook(ConVar_AllBotGameChanged);
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        g_bHumanConnected[client] = IsConnectedHuman(client);

        // On a live plugin reload, recover native idle state from the engine's
        // bot link when possible. Manual !afk intentionally clears that link,
        // so normal live operation relies on the explicit transition hooks below.
        g_bHumanAfk[client] = IsHumanInGame(client) && L4D_IsPlayerIdle(client);
    }

    RegConsoleCmd("sm_afk", Command_ManualAfk);
    RegConsoleCmd("sm_a", Command_ManualAfk);
    RegConsoleCmd("sm_idle", Command_ManualAfk);
    RegConsoleCmd("sm_away", Command_ManualAfk);
    RegConsoleCmd("sm_join", Command_Join);
    RegConsoleCmd("sm_j", Command_Join);
    RegConsoleCmd("sm_jn", Command_Join);
    RegConsoleCmd("sm_jr", Command_Join);
    RegConsoleCmd("sm_jc", Command_Join);
    RegConsoleCmd("sm_je", Command_Join);
    RegConsoleCmd("sm_jb", Command_Join);
    RegConsoleCmd("sm_jz", Command_Join);
    RegConsoleCmd("sm_jf", Command_Join);
    RegConsoleCmd("sm_jl", Command_Join);
    RegConsoleCmd("sm_unreserve", Command_UnreserveLobby, "sm_unreserve - manually remove the lobby reservation");
    AddCommandListener(Command_GoAwayFromKeyboard, "go_away_from_keyboard");
    AddCommandListener(Command_JoinTeam, "jointeam");

    g_umTextMsg = GetUserMessageId("TextMsg");
    if (g_umTextMsg == INVALID_MESSAGE_ID)
    {
        SetFailState("Failed to find TextMsg user message.");
    }

    HookUserMessage(g_umTextMsg, UserMessage_TextMsg, true);


    HookEvent("player_bot_replace", Event_PlayerBotReplace);
    HookEvent("bot_player_replace", Event_BotPlayerReplace);
    HookEvent("player_death", Event_PlayerDeathPre, EventHookMode_Pre);
    HookEvent("player_team", Event_PlayerTeam, EventHookMode_Post);
    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("player_spawn", Event_PlayerSpawn, EventHookMode_Post);
    HookEvent("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);
    HookEvent("player_left_start_area", Event_PlayerLeftStartArea, EventHookMode_PostNoCopy);
    HookEvent("door_open", Event_DoorOpen, EventHookMode_Post);
    HookEvent("map_transition", Event_MapTransition, EventHookMode_PostNoCopy);
    HookEvent("finale_vehicle_leaving", Event_FinaleVehicleLeaving, EventHookMode_PostNoCopy);

    for (int client = 1; client <= MaxClients; client++)
    {
        g_fSuppressSpectatorReminderUntil[client] = 0.0;
    }
    CreateTimer(LOBBY_UNRESERVE_CHECK_INTERVAL, Timer_UnreserveLobby, _, TIMER_REPEAT);

    // Any connected real human requires all-bot play to remain enabled,
    // regardless of AFK, team, life or loading state.
    UpdateAllBotGameForHumanPresence();
    EnsureEmptyServerRestoreTimer();
}

public void OnMapStart()
{
    StopFirstHumanLobbyUnlockTimer();
    g_bFirstHumanLobbyUnlockStarted = false;

    // Every new map/session restores lobby connection mode.
    SetLobbyConnectOnly(true, "map start");

    // Do not arm the 30-second fallback merely because a human client object
    // survived the previous map. That can spend part of the delay while the
    // player is still loading. A fresh connection arms it from OnClientConnected
    // / OnClientPutInServer; carried players arm it on their first spawn here.

    // A map transition starts a fresh empty-room count. Connected humans
    // continue to hold sb_all_bot_game at 1 throughout map loading.
    g_iEmptyServerChecks = 0;
    UpdateAllBotGameForHumanPresence();
    EnsureEmptyServerRestoreTimer();
}

public void OnMapEnd()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ClearPendingNativeJoin(client);
        ResetTraceInput(client);
    }

    // TIMER_FLAG_NO_MAPCHANGE also prevents carrying these timers across maps,
    // but explicitly clearing our handles avoids stale non-null references.
    StopFirstHumanLobbyUnlockTimer();
    StopEmptyServerRestoreTimer();
}

public void OnPluginEnd()
{
    StopFirstHumanLobbyUnlockTimer();
    StopEmptyServerRestoreTimer();

    if (g_umTextMsg != INVALID_MESSAGE_ID)
    {
        UnhookUserMessage(g_umTextMsg, UserMessage_TextMsg, true);
    }

    RemoveCommandListener(Command_GoAwayFromKeyboard, "go_away_from_keyboard");
    RemoveCommandListener(Command_JoinTeam, "jointeam");
}

public void OnClientConnected(int client)
{
    g_bHumanConnected[client] = IsConnectedHuman(client);
    g_bHumanAfk[client] = false;

    if (!g_bHumanConnected[client])
    {
        return;
    }

    // Connection presence alone enables all-bot play, even before the human
    // finishes loading or chooses a team.
    g_iEmptyServerChecks = 0;
    SetAllBotGame(true);
    TryStartFirstHumanLobbyUnlockTimer();
    EnsureEmptyServerRestoreTimer();
}

public void OnClientPutInServer(int client)
{
    ResetClientAfkState(client);

    if (IsHumanInGame(client))
    {
        g_bHumanConnected[client] = true;
        g_iEmptyServerChecks = 0;
        SetAllBotGame(true);
        TryStartFirstHumanLobbyUnlockTimer();
        EnsureEmptyServerRestoreTimer();
    }
}

public void OnClientDisconnect(int client)
{
    bool wasHuman = g_bHumanConnected[client];

    g_bHumanConnected[client] = false;
    g_bHumanAfk[client] = false;
    ResetClientAfkState(client);

    if (wasHuman)
    {
        // A disconnect never disables all-bot play. If another human remains,
        // they still require sb_all_bot_game=1; if this was the last human,
        // keep it enabled while the staged empty-room recovery runs.
        g_iEmptyServerChecks = 0;
        SetAllBotGame(true);
        EnsureEmptyServerRestoreTimer();

        if (!HasTrackedRealHuman())
        {
            LogMessage(
                "[RBS AFK] Last real human disconnected; sb_all_bot_game set to 1 and empty-room recovery armed."
            );
        }
    }
}

public Action UserMessage_TextMsg(
    UserMsg msgId,
    BfRead messageBuffer,
    const int[] players,
    int playersNum,
    bool reliable,
    bool init
)
{
    messageBuffer.ReadByte();

    char message[64];
    messageBuffer.ReadString(message, sizeof(message));

    if (StrEqual(message, IDLE_CHAT_TOKEN, false))
    {
        return Plugin_Handled;
    }

    return Plugin_Continue;
}

public Action Timer_UnreserveLobby(Handle timer)
{
    if (g_hHostingLobby == null || g_hHostingLobby.IntValue <= 0)
    {
        return Plugin_Continue;
    }

    int humanCount = CountRealHumansInGame();
    int maxHumanPlayers = GetMaxHumanPlayers();

    // Only remove the lobby reservation at the normal four-human boundary,
    // and only when this server actually accepts more than four humans.
    // GetMaxHumanPlayers() is intentionally used instead of MaxClients because
    // the configured human limit may be lower than the raw client-slot count.
    if (humanCount == 4 && maxHumanPlayers > 4)
    {
        ServerCommand("sv_cookie 0");
    }

    return Plugin_Continue;
}

public Action Command_UnreserveLobby(int client, int args)
{
    // Manual unreserve remains available regardless of the automatic
    // one-minute reservation check. Do not change the other lobby or
    // hibernation ConVars here.
    ServerCommand("sv_cookie 0");

    if (client == 0 || ShouldPrintAfkChat())
    {
        if (client == 0)
        {
            // Keep server-console output in English.
            ReplyToCommand(client, "[RBS AFK] Lobby reservation has been removed.");
        }
        else if (GetCmdReplySource() == SM_REPLY_TO_CONSOLE)
        {
            ReplyToCommand(client, "[RBS AFK] %T", "AFK_LobbyUnreserved", client);
        }
        else
        {
            SendAfkChat(client, "[RBS AFK] ", "%T", "AFK_LobbyUnreserved", client);
        }
    }

    return Plugin_Handled;
}

public Action Command_GoAwayFromKeyboard(int client, const char[] command, int argc)
{
    /*
     * Never block the player's real Take a Break / go_away_from_keyboard
     * command. We only observe it to preserve melee state. Entering idle does
     * not start a return timer; a later valid return attempt starts the three-second delay.
     */
    if (IsHumanInGame(client) && GetClientTeam(client) == TEAM_SURVIVOR)
    {
        TraceAfkCommand(client, "native idle command", argc);
        TraceAfkState(client, "native idle command");
        SaveAfkMelee(client);
    }

    return Plugin_Continue;
}

public Action Command_JoinTeam(int client, const char[] command, int argc)
{
    if (!IsHumanInGame(client))
    {
        return Plugin_Continue;
    }

    char teamArg[16];
    if (argc > 0)
    {
        GetCmdArg(1, teamArg, sizeof(teamArg));
    }

    int requestedTeam = argc > 0 ? StringToInt(teamArg) : TEAM_SURVIVOR;

    // Spectator requests are harmless and remain native. Only intercept a
    // Survivor join while the caller is actually Spectator/native-idle.
    if (requestedTeam == TEAM_SPECTATOR)
    {
        return Plugin_Continue;
    }

    if (requestedTeam != TEAM_SURVIVOR
        || (GetClientTeam(client) != TEAM_SPECTATOR && !L4D_IsPlayerIdle(client)))
    {
        return Plugin_Continue;
    }

    TraceAfkCommand(client, "jointeam request", argc);
    TraceAfkState(client, "jointeam request");
    ClearPendingNativeJoin(client);
    AttemptJoin(client, "");

    return Plugin_Handled;
}

public Action L4D_OnTakeOverBot(int client)
{
    if (!IsHumanInGame(client))
    {
        return Plugin_Continue;
    }

    // Allow the plugin's own SDK takeover through the native hook.
    if (g_bExecutingTakeover[client])
    {
        return Plugin_Continue;
    }

    if (GetClientTeam(client) != TEAM_SPECTATOR && !L4D_IsPlayerIdle(client))
    {
        return Plugin_Continue;
    }

    TraceAfkInput(client, "native takeover request");

    if (!HasAvailableBotForClient(client))
    {
        if (ShouldPrintAfkChat())
        {
            SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_NoBot", client);
        }
        return Plugin_Handled;
    }

    // Do not call TakeOverBot recursively from its own native pre-hook.
    // The next frame is only a safe execution boundary, not a join delay.
    if (!g_bNativeJoinPending[client])
    {
        TraceAfkState(client, "native takeover hook");

        // The engine may change m_hObserverTarget while finishing the current
        // input command, even though its TakeOverBot call has been blocked.
        // Preserve the exact available bot (or absence of one) at this request.
        int spectated = FindSpectatedAvailableBot(client);
        g_iNativeJoinSpectatedBotUserId[client] =
            spectated != 0 ? GetClientUserId(spectated) : 0;
        TraceAfkCandidate(client, spectated, "native captured observer");
        g_bNativeJoinPending[client] = true;
        RequestFrame(Frame_NativeJoin, GetClientUserId(client));
    }

    return Plugin_Handled;
}

public void Frame_NativeJoin(any userId)
{
    int client = GetClientOfUserId(userId);
    if (!IsHumanInGame(client) || !g_bNativeJoinPending[client])
    {
        return;
    }

    TraceAfkState(client, "native takeover next frame");
    int spectatedBotUserId = g_iNativeJoinSpectatedBotUserId[client];
    ClearPendingNativeJoin(client);
    if (GetClientTeam(client) == TEAM_SPECTATOR || L4D_IsPlayerIdle(client))
    {
        TraceAfkCandidate(client, GetClientOfUserId(spectatedBotUserId), "native deferred captured observer");
        AttemptJoin(client, "", spectatedBotUserId);
    }
}

void ClearPendingNativeJoin(int client)
{
    g_bNativeJoinPending[client] = false;
    g_iNativeJoinSpectatedBotUserId[client] = 0;
}


public Action Command_ManualAfk(int client, int args)
{
    if (!IsHumanInGame(client))
    {
        return Plugin_Handled;
    }

    TraceAfkCommand(client, "manual AFK command", args);

    // Direct console use requires confirmed group membership. SourceMod's
    // chat triggers use SM_REPLY_TO_CHAT and remain available to everyone.
    if (GetCmdReplySource() == SM_REPLY_TO_CONSOLE && !RBSPData_IsMember(client))
    {
        SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_MembershipRequired", client);
        PrintHintText(client, "%T", "AFK_MembershipRequiredHint", client);
        return Plugin_Handled;
    }

    if (GetClientTeam(client) != TEAM_SURVIVOR || L4D_IsPlayerIdle(client))
    {
        return Plugin_Handled;
    }

    /*
     * Restore the old proven manual-AFK behavior:
     * active Survivor -> real Spectator.
     *
     * This applies only to the chat AFK aliases. Native/automatic idle is
     * deliberately left on the engine's normal player_bot_replace path.
     */
    TraceAfkState(client, "manual AFK before team change");
    SaveAfkMelee(client);

    int userId = GetClientUserId(client);

    ChangeClientTeam(client, TEAM_SPECTATOR);
    TraceAfkState(client, "manual AFK after team change");
    SetHumanAfkState(client, true);
    ClearPendingNativeJoin(client);

    int linkedBot = FindBotLinkedToHuman(client);
    if (linkedBot != 0)
    {
        RememberAfkBot(client, linkedBot);
    }

    ClearBotLinksForHuman(userId, client);
    InitializeAfkObserver(client);
    StartManualAfkUnlinkTimer(client);
    TraceAfkState(client, "manual AFK after unlink");

    EnsureEmptyServerRestoreTimer();

    return Plugin_Handled;
}



// The observer target alone does not take a client out of free roam.
// Seed the camera once, without linking/reserving a bot or forcing later views.
void InitializeAfkObserver(int client)
{
    if (!IsHumanInGame(client)
        || GetClientTeam(client) != TEAM_SPECTATOR
        || !HasEntProp(client, Prop_Send, "m_hObserverTarget")
        || !HasEntProp(client, Prop_Send, "m_iObserverMode"))
    {
        return;
    }

    int target = FindInitialAfkObserverTarget(client);
    if (target == 0)
    {
        // No living eligible Survivor: let the engine manage its camera.
        if (g_bDebug)
        {
            LogMessage("[RBS AFK TRACE] AFK observer initialization skipped: human_uid=%d no living target", GetClientUserId(client));
        }
        return;
    }

    if (g_bDebug)
    {
        LogMessage("[RBS AFK TRACE] AFK observer before initialization human_uid=%d mode=%d target_index=%d",
            GetClientUserId(client), GetEntProp(client, Prop_Send, "m_iObserverMode"),
            GetEntPropEnt(client, Prop_Send, "m_hObserverTarget"));
    }

    // Camera only. SetHumanSpec would reserve the watched bot.
    SetEntPropEnt(client, Prop_Send, "m_hObserverTarget", target);
    SetEntProp(client, Prop_Send, "m_iObserverMode", AFK_OBSERVER_MODE_CHASE);

    if (g_bDebug)
    {
        LogMessage("[RBS AFK TRACE] AFK observer initialized human_uid=%d mode=%d target_index=%d target_uid=%d target=%N bot=%d",
            GetClientUserId(client), GetEntProp(client, Prop_Send, "m_iObserverMode"),
            GetEntPropEnt(client, Prop_Send, "m_hObserverTarget"), GetClientUserId(target), target, IsFakeClient(target));
    }
}

int FindInitialAfkObserverTarget(int client)
{
    // Prefer the Survivor released by this AFK transition, even if incapped.
    int bot = GetClientOfUserId(g_iLastAfkBotUserId[client]);
    if (IsAvailableSurvivorBotForClient(bot, client) && IsPlayerAlive(bot))
    {
        return bot;
    }

    // Prefer a standing available bot, then an incapacitated living bot.
    // This is a camera-only fallback; it does not alter join ordering.
    int incapacitatedBot = 0;
    for (bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsAvailableSurvivorBotForClient(bot, client) || !IsPlayerAlive(bot))
        {
            continue;
        }
        if (GetJoinBotState(bot) == JoinBotState_Standing)
        {
            return bot;
        }
        if (incapacitatedBot == 0)
        {
            incapacitatedBot = bot;
        }
    }
    if (incapacitatedBot != 0)
    {
        return incapacitatedBot;
    }

    // Watching a human is allowed, but never grants a takeover of that human.
    for (int player = 1; player <= MaxClients; player++)
    {
        if (player != client && IsHumanInGame(player)
            && GetClientTeam(player) == TEAM_SURVIVOR && IsPlayerAlive(player))
        {
            return player;
        }
    }
    return 0;
}

public Action Timer_ClearManualAfkLink(Handle timer, any serial)
{
    int client = GetClientFromSerial(serial);
    if (client == 0)
    {
        return Plugin_Stop;
    }

    if (!IsHumanInGame(client)
        || GetClientTeam(client) != TEAM_SPECTATOR
        || GetGameTime() >= g_fManualAfkUnlinkUntil[client])
    {
        g_bManualAfkUnlinkTimerActive[client] = false;
        return Plugin_Stop;
    }

    ClearBotLinksForHuman(GetClientUserId(client), client);
    return Plugin_Continue;
}

void StartManualAfkUnlinkTimer(int client)
{
    if (!IsHumanInGame(client))
    {
        return;
    }

    g_fManualAfkUnlinkUntil[client] = GetGameTime() + MANUAL_AFK_UNLINK_WINDOW;

    if (g_bManualAfkUnlinkTimerActive[client])
    {
        return;
    }

    g_bManualAfkUnlinkTimerActive[client] = true;

    CreateTimer(
        MANUAL_AFK_UNLINK_INTERVAL,
        Timer_ClearManualAfkLink,
        GetClientSerial(client),
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );
}

void ClearBotLinksForHuman(int userId, int client)
{
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsSurvivorBot(bot))
        {
            continue;
        }

        bool linked = false;

        if (userId > 0
            && HasEntProp(bot, Prop_Send, "m_humanSpectatorUserID")
            && GetEntProp(bot, Prop_Send, "m_humanSpectatorUserID") == userId)
        {
            linked = true;
        }

        if (HasEntProp(bot, Prop_Send, "m_humanSpectatorEntIndex")
            && GetEntProp(bot, Prop_Send, "m_humanSpectatorEntIndex") == client)
        {
            linked = true;
        }

        if (!linked)
        {
            continue;
        }

        if (HasEntProp(bot, Prop_Send, "m_humanSpectatorUserID"))
        {
            SetEntProp(bot, Prop_Send, "m_humanSpectatorUserID", 0);
        }

        if (HasEntProp(bot, Prop_Send, "m_humanSpectatorEntIndex"))
        {
            SetEntProp(bot, Prop_Send, "m_humanSpectatorEntIndex", 0);
        }
    }
}

bool ShouldPrintAfkChat()
{
    if (g_hMpGamemode == null)
    {
        return true;
    }

    char gameMode[32];
    g_hMpGamemode.GetString(gameMode, sizeof(gameMode));
    TrimString(gameMode);

    return !StrEqual(gameMode, "versus", false);
}

void PrintDeathJoinReminder(int client)
{
    if (!IsHumanInGame(client)
        || !ShouldPrintAfkChat()
        || !HasAvailableAliveBotForClient(client))
    {
        return;
    }

    SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_DeathJoinReminder", client);

    // The direct dead-player !join path may move the client to Spectator
    // immediately before takeover; suppress a duplicate Spectator reminder.
    g_fSuppressSpectatorReminderUntil[client] =
        GetGameTime() + DEATH_SPECTATOR_REMINDER_COOLDOWN;
}

void PrintSpectatorJoinReminder(int client)
{
    if (!IsHumanInGame(client) || !ShouldPrintAfkChat())
    {
        return;
    }

    if (GetGameTime() < g_fSuppressSpectatorReminderUntil[client])
    {
        return;
    }

    SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_SpectatorJoinReminder", client);
}

void GetSurvivorCharacterName(int client, char[] characterName, int maxLength)
{
    CharacterIndexToName(GetSurvivorCharacterIndex(client), characterName, maxLength);
}

void PrepareTakeoverSDKCalls()
{
    GameData gameData = new GameData("l4d2_rbs_afk");
    if (gameData == null)
    {
        SetFailState("Missing gamedata file: l4d2_rbs_afk.txt");
    }

    StartPrepSDKCall(SDKCall_Player);
    if (!PrepSDKCall_SetFromConf(gameData, SDKConf_Signature, "SetHumanSpec"))
    {
        SetFailState("Failed to find signature: SetHumanSpec");
    }
    PrepSDKCall_AddParameter(SDKType_CBasePlayer, SDKPass_Pointer);
    PrepSDKCall_SetReturnInfo(SDKType_Bool, SDKPass_Plain);
    g_hSetHumanSpec = EndPrepSDKCall();

    if (g_hSetHumanSpec == null)
    {
        SetFailState("Failed to prepare SDKCall: SetHumanSpec");
    }

    StartPrepSDKCall(SDKCall_Player);
    if (!PrepSDKCall_SetFromConf(gameData, SDKConf_Signature, "TakeOverBot"))
    {
        SetFailState("Failed to find signature: TakeOverBot");
    }
    PrepSDKCall_AddParameter(SDKType_Bool, SDKPass_Plain);
    PrepSDKCall_SetReturnInfo(SDKType_Bool, SDKPass_Plain);
    g_hTakeOverBot = EndPrepSDKCall();

    if (g_hTakeOverBot == null)
    {
        SetFailState("Failed to prepare SDKCall: TakeOverBot");
    }

    delete gameData;
}

public Action Command_Join(int client, int args)
{
    if (!IsHumanInGame(client))
    {
        return Plugin_Handled;
    }

    TraceAfkCommand(client, "join command", args);

    // Direct console use requires confirmed group membership. SourceMod's
    // chat triggers use SM_REPLY_TO_CHAT and remain available to everyone.
    if (GetCmdReplySource() == SM_REPLY_TO_CONSOLE && !RBSPData_IsMember(client))
    {
        SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_JoinMembershipRequired", client);
        PrintHintText(client, "%T", "AFK_JoinMembershipRequiredHint", client);
        return Plugin_Handled;
    }

    bool deadSurvivor = GetClientTeam(client) == TEAM_SURVIVOR && !IsPlayerAlive(client);
    bool activeSurvivor = GetClientTeam(client) == TEAM_SURVIVOR
        && IsPlayerAlive(client)
        && !L4D_IsPlayerIdle(client);

    char requestedTarget[JOIN_TARGET_LENGTH];
    requestedTarget[0] = '\0';

    if (args > 0)
    {
        GetCmdArgString(requestedTarget, sizeof(requestedTarget));
        StripQuotes(requestedTarget);
        TrimString(requestedTarget);
    }
    else
    {
        // Compact aliases such as !jz and !je are registered as sm_jz/sm_je.
        // Treat the final character as the same target initial accepted by !j z.
        char invokedCommand[16];
        GetCmdArg(0, invokedCommand, sizeof(invokedCommand));

        if (strlen(invokedCommand) == 5
            && StrContains(invokedCommand, "sm_j", false) == 0)
        {
            requestedTarget[0] = invokedCommand[4];
            requestedTarget[1] = '\0';
        }
    }

    // Active living Survivors may switch directly only when they name the
    // exact target character. Plain !join keeps the established !afk-first rule.
    if (activeSurvivor && requestedTarget[0] == '\0')
    {
        if (ShouldPrintAfkChat())
        {
            SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_GoAfkFirst", client);
        }

        return Plugin_Handled;
    }

    // Other active/non-spectator states cannot use !join unless they are a
    // dead Survivor, a valid direct-switch Survivor, a Spectator or native-idle.
    if (!deadSurvivor
        && !activeSurvivor
        && GetClientTeam(client) != TEAM_SPECTATOR
        && !L4D_IsPlayerIdle(client))
    {
        if (ShouldPrintAfkChat())
        {
            SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_GoAfkFirst", client);
        }

        return Plugin_Handled;
    }

    // Invalid character text is not a takeover request; report it immediately.
    if (requestedTarget[0] != '\0'
        && SurvivorNameToCharacter(requestedTarget) == -1)
    {
        if (ShouldPrintAfkChat())
        {
            SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_InvalidCharacter", client, requestedTarget);
        }

        return Plugin_Handled;
    }

    bool hasJoinBot = false;

    if (activeSurvivor)
    {
        // Direct active-player switching is exact-target only. Never silently
        // move the player to another character if their requested bot is busy.
        int character = SurvivorNameToCharacter(requestedTarget);
        int requestedBot = FindAvailableBotByCharacter(client, character);
        hasJoinBot = requestedBot > 0;
    }
    else if (deadSurvivor)
    {
        hasJoinBot = HasAvailableAliveBotForClient(client);
    }
    else
    {
        hasJoinBot = HasAvailableBotForClient(client);
    }

    if (!hasJoinBot)
    {
        if (ShouldPrintAfkChat())
        {
            SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_NoBot", client);
        }

        return Plugin_Handled;
    }

    ClearPendingNativeJoin(client);
    AttemptJoin(client, requestedTarget);
    return Plugin_Handled;
}

// -1 means a normal command should read the live observer target.
// 0 means a native request captured no available observer; do not read it again.
void AttemptJoin(int client, const char[] requestedTarget, int capturedSpectatedBotUserId = -1)
{
    // An active living Survivor may switch directly to the exact named bot.
    // This branch intentionally has no fallback to another character.
    if (GetClientTeam(client) == TEAM_SURVIVOR
        && IsPlayerAlive(client)
        && !L4D_IsPlayerIdle(client))
    {
        AttemptActiveSurvivorJoin(client, requestedTarget);
        return;
    }

    // A dead Survivor can use !join directly. This path only considers living,
    // unreserved Survivor bots and moves the dead client to Spectator as part
    // of the takeover operation; no separate !afk command is required.
    if (GetClientTeam(client) == TEAM_SURVIVOR && !IsPlayerAlive(client))
    {
        AttemptDeadSurvivorJoin(client, requestedTarget);
        return;
    }

    // Never convert an active living player to AFK/Spectator as part of !join.
    if (GetClientTeam(client) != TEAM_SPECTATOR && !L4D_IsPlayerIdle(client))
    {
        if (ShouldPrintAfkChat())
        {
            SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_GoAfkFirst", client);
        }
        return;
    }

    TraceAfkState(client, "AttemptJoin selection");
    bool useCapturedObserver = capturedSpectatedBotUserId >= 0;
    int spectatedBotUserId = capturedSpectatedBotUserId;
    if (!useCapturedObserver)
    {
        int spectated = FindSpectatedAvailableBot(client);
        spectatedBotUserId = spectated != 0 ? GetClientUserId(spectated) : 0;
    }
    bool attemptedAny = false;
    bool invalidTarget = false;

    if (TryJoinSurvivorInOrder(
        client,
        requestedTarget,
        spectatedBotUserId,
        useCapturedObserver,
        attemptedAny,
        invalidTarget
    ))
    {
        return;
    }

    if (invalidTarget)
    {
        if (ShouldPrintAfkChat())
        {
            SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_InvalidCharacter", client, requestedTarget);
        }
        return;
    }

    if (attemptedAny)
    {
        PrintTakeoverFailedInstructions(client);
    }
    else if (ShouldPrintAfkChat())
    {
        SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_NoBot", client);
    }
}

void AttemptActiveSurvivorJoin(int client, const char[] requestedTarget)
{
    if (requestedTarget[0] == '\0')
    {
        if (ShouldPrintAfkChat())
        {
            SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_GoAfkFirst", client);
        }
        return;
    }

    int character = SurvivorNameToCharacter(requestedTarget);
    if (character == -1)
    {
        if (ShouldPrintAfkChat())
        {
            SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_InvalidCharacter", client, requestedTarget);
        }
        return;
    }

    int preferredBot = FindAvailableBotByCharacter(client, character);
    if (preferredBot == 0)
    {
        if (ShouldPrintAfkChat())
        {
            SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_NoBot", client);
        }
        return;
    }

    bool attemptedAny = false;
    if (!TryJoinCandidate(client, preferredBot, attemptedAny, true))
    {
        if (attemptedAny)
        {
            PrintTakeoverFailedInstructions(client);
        }
        else if (ShouldPrintAfkChat())
        {
            SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_NoBot", client);
        }
    }
}

void AttemptDeadSurvivorJoin(int client, const char[] requestedTarget)
{
    bool attemptedAny = false;
    bool tried[MAXPLAYERS + 1];

    for (int index = 0; index <= MaxClients; index++)
    {
        tried[index] = false;
    }

    // A requested character remains the strongest preference, but only if its
    // bot is alive and not controlled/reserved by another human.
    if (requestedTarget[0] != '\0')
    {
        int character = SurvivorNameToCharacter(requestedTarget);
        if (character != -1)
        {
            int preferred = FindAvailableBotByCharacter(client, character);
            if (TryJoinAliveCandidate(client, preferred, attemptedAny, tried))
            {
                return;
            }
        }
    }

    // Dead Survivors can still be observing a bot while their team remains
    // Survivor, so inspect m_hObserverTarget without requiring Spectator team.
    int observed = FindObservedAvailableBot(client);
    if (TryJoinAliveCandidate(client, observed, attemptedAny, tried))
    {
        return;
    }

    // Prefer the bot this player previously left, but only while it is alive.
    int previous = FindPreviousAfkBot(client);
    if (TryJoinAliveCandidate(client, previous, attemptedAny, tried))
    {
        return;
    }

    // Final fallback: standing bots first, then incapacitated/ledge-hanging.
    // BuildJoinCandidateList already orders by those states; skip dead bots.
    int candidates[MAXPLAYERS + 1];
    int candidateCount = BuildJoinCandidateList(client, candidates);

    for (int index = 0; index < candidateCount; index++)
    {
        if (TryJoinAliveCandidate(client, candidates[index], attemptedAny, tried))
        {
            return;
        }
    }

    if (attemptedAny)
    {
        PrintTakeoverFailedInstructions(client);
    }
    else if (ShouldPrintAfkChat())
    {
        SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_NoBot", client);
    }
}

int FindObservedAvailableBot(int client)
{
    if (!IsHumanInGame(client)
        || !HasEntProp(client, Prop_Send, "m_hObserverTarget"))
    {
        return 0;
    }

    int bot = GetEntPropEnt(client, Prop_Send, "m_hObserverTarget");
    return IsAvailableSurvivorBotForClient(bot, client) ? bot : 0;
}

bool TryJoinAliveCandidate(
    int client,
    int bot,
    bool &attemptedAny,
    bool tried[MAXPLAYERS + 1]
)
{
    if (bot < 1 || bot > MaxClients || tried[bot])
    {
        return false;
    }

    tried[bot] = true;

    if (!IsAvailableSurvivorBotForClient(bot, client) || !IsPlayerAlive(bot))
    {
        return false;
    }

    return TryJoinCandidate(client, bot, attemptedAny);
}

bool TryJoinSurvivorInOrder(
    int client,
    const char[] preferredSurvivor,
    int spectatedBotUserId,
    bool useCapturedObserver,
    bool &attemptedAny,
    bool &invalidTarget
)
{
    invalidTarget = false;

    // In SourcePawn an empty string has '\0' in its first cell.
    if (preferredSurvivor[0] != '\0')
    {
        int character = SurvivorNameToCharacter(preferredSurvivor);
        if (character == -1)
        {
            invalidTarget = true;
            return false;
        }

        // A requested character is the strongest preference. Alive, incapacitated,
        // ledge-hanging or dead does not matter here; only availability does.
        int preferredBot = FindAvailableBotByCharacter(client, character);
        if (TryJoinCandidate(client, preferredBot, attemptedAny))
        {
            return true;
        }
    }

    // Next try the Survivor bot the player was spectating when the request
    // was issued. For native requests, never substitute a next-frame target.
    // If the captured bot is absent or no longer available, fall through to
    // the previous AFK bot and the normal ordered candidates.
    int spectated = GetClientOfUserId(spectatedBotUserId);
    if (!useCapturedObserver && !IsAvailableSurvivorBotForClient(spectated, client))
    {
        spectated = FindSpectatedAvailableBot(client);
    }

    TraceAfkCandidate(client, spectated, "spectated priority");
    if (TryJoinCandidate(client, spectated, attemptedAny))
    {
        return true;
    }

    // Then try the player's previous AFK bot, but only while that bot is alive.
    int previous = FindPreviousAfkBot(client);
    TraceAfkCandidate(client, previous, "previous AFK priority");
    if (IsAvailableSurvivorBotForClient(previous, client)
        && IsPlayerAlive(previous)
        && TryJoinCandidate(client, previous, attemptedAny))
    {
        return true;
    }

    // Final fallback: collect every available Survivor bot once, randomize peers,
    // sort by state priority, then walk the list until a takeover succeeds.
    int candidates[MAXPLAYERS + 1];
    int candidateCount = BuildJoinCandidateList(client, candidates);

    for (int index = 0; index < candidateCount; index++)
    {
        TraceAfkCandidate(client, candidates[index], "fallback priority");
        if (TryJoinCandidate(client, candidates[index], attemptedAny))
        {
            return true;
        }
    }

    return false;
}

bool TryJoinCandidate(int client, int bot, bool &attemptedAny, bool allowActiveSurvivorSwitch = false)
{
    if (!IsAvailableSurvivorBotForClient(bot, client))
    {
        return false;
    }

    attemptedAny = true;

    if (TryTakeOverJoinBot(client, bot, allowActiveSurvivorSwitch))
    {
        return true;
    }

    // SetHumanSpec can leave a temporary link when TakeOverBot fails. Clear it
    // before trying the next candidate. The bot is intentionally not blacklisted;
    // if it appears again later in the ordered fallback, another attempt is fine.
    ClearBotLinksForHuman(GetClientUserId(client), client);
    return false;
}

bool TryTakeOverJoinBot(int client, int bot, bool allowActiveSurvivorSwitch = false)
{
    char botCharacter[CHARACTER_NAME_LENGTH];
    GetSurvivorCharacterName(bot, botCharacter, sizeof(botCharacter));
    bool botWasAlive = IsPlayerAlive(bot);

    if (!TakeOverExistingBot(client, bot, botWasAlive, allowActiveSurvivorSwitch))
    {
        return false;
    }

    SetHumanAfkState(client, false);

    g_iLastAfkBotUserId[client] = 0;
    ClearPendingNativeJoin(client);

    if (allowActiveSurvivorSwitch)
    {
        // The player is switching characters, not returning to their own AFK
        // replacement bot. Do not transfer the old character's saved melee.
        ClearSavedAfkMelee(client);
    }
    else
    {
        CreateTimer(AFK_MELEE_RESTORE_DELAY, Timer_RestoreAfkMelee, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
    }

    if (!botWasAlive && ShouldPrintAfkChat())
    {
        SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_JoinedDead", client, botCharacter);
    }

    return true;
}

void PrintTakeoverFailedInstructions(int client)
{
    if (!ShouldPrintAfkChat())
    {
        return;
    }

    SendAfkChat(client, AFK_CHAT_PREFIX, "%T", "AFK_TakeoverFailed", client);
}

public void Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));

    if (!IsHumanInGame(player) || !IsSurvivorBot(bot))
    {
        return;
    }

    TraceAfkCandidate(player, bot, "player_bot_replace event");
    RememberAfkBot(player, bot);
    TraceAfkState(player, "player_bot_replace remembered");

    /*
     * This event is the authoritative confirmation that L4D2 actually moved
     * the human into its native idle state and linked the Survivor bot.
     * Mark AFK immediately for the plugin's AFK/!join behavior. The
     * sb_all_bot_game ConVar is independent of AFK state and remains 1
     * whenever this real human is connected. With multiple humans we preserve
     * the native idle association; a lone idle human is converted to a real
     * Spectator just after this event.
     */
    SaveAfkMeleeFromSurvivor(player, bot);
    SetHumanAfkState(player, true);
    ClearPendingNativeJoin(player);

    EnsureEmptyServerRestoreTimer();

    /*
     * If this is the only real human in-game, turn native idle into a real
     * Spectator state after the engine has finished player_bot_replace.
     *
     * All-bot play remains enabled because this real human is still
     * connected. The delayed Spectator conversion releases the Survivor bot
     * from the engine's private idle-player link so a future player can use it.
     */
    if (CountRealHumansInGame() == 1)
    {
        CreateTimer(
            0.1,
            Timer_ConvertLoneNativeIdleToSpectator,
            GetClientUserId(player),
            TIMER_FLAG_NO_MAPCHANGE
        );
    }
}

public Action Timer_ConvertLoneNativeIdleToSpectator(Handle timer, any playerUserId)
{
    int client = GetClientOfUserId(playerUserId);

    if (!IsHumanInGame(client)
        || !g_bHumanAfk[client]
        || CountRealHumansInGame() != 1)
    {
        return Plugin_Stop;
    }

    /*
     * Capture the engine-linked idle bot before breaking the link. This keeps
     * !join's previous-AFK-bot preference working when the player comes back.
     */
    TraceAfkState(client, "lone idle before conversion");
    int linkedBot = FindBotLinkedToHuman(client);
    if (linkedBot != 0)
    {
        RememberAfkBot(client, linkedBot);
    }

    int userId = GetClientUserId(client);
    // The replacement event also schedules this timer during manual AFK.
    // Do not reset a camera that manual AFK already initialized.
    bool initializeObserver = GetClientTeam(client) != TEAM_SPECTATOR
        || linkedBot != 0 || L4D_IsPlayerIdle(client);

    if (GetClientTeam(client) != TEAM_SPECTATOR)
    {
        ChangeClientTeam(client, TEAM_SPECTATOR);
    }

    /*
     * A real Spectator must not retain the native idle-player association,
     * otherwise the bot can remain reserved for that one human. Reuse the same
     * proven unlink behavior used by manual !afk.
     */
    ClearBotLinksForHuman(userId, client);
    if (initializeObserver)
    {
        InitializeAfkObserver(client);
    }
    StartManualAfkUnlinkTimer(client);

    TraceAfkState(client, "lone idle after unlink");

    // Keep explicit AFK state latched after the native idle link is removed.
    SetHumanAfkState(client, true);
    SetAllBotGame(true);

    LogMessage(
        "[RBS AFK] Lone native-idle human converted to Spectator; sb_all_bot_game=1 and Survivor bot released: client=%N.",
        client
    );

    return Plugin_Stop;
}

public void Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    if (!IsHumanInGame(player))
    {
        return;
    }

    /*
     * Reaching bot_player_replace means the return completed, so cancel
     * any pending native takeover request immediately.
     */
    if (g_bDebug)
    {
        LogMessage("[RBS AFK TRACE] bot_player_replace raw human_uid=%d bot_uid=%d", event.GetInt("player"), event.GetInt("bot"));
    }
    TraceAfkCandidate(player, GetClientOfUserId(event.GetInt("bot")), "bot_player_replace event");
    TraceAfkState(player, "bot_player_replace before reset");
    ClearPendingNativeJoin(player);
    g_iLastAfkBotUserId[player] = 0;

    SetHumanAfkState(player, false);
    EnsureEmptyServerRestoreTimer();

    CreateTimer(
        AFK_MELEE_RESTORE_DELAY,
        Timer_RestoreAfkMelee,
        GetClientUserId(player),
        TIMER_FLAG_NO_MAPCHANGE
    );
}

public void Event_PlayerTeam(Event event, const char[] name, bool dontBroadcast)
{
    if (event.GetBool("disconnect"))
    {
        return;
    }

    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsHumanInGame(client))
    {
        return;
    }

    int newTeam = event.GetInt("team");
    int oldTeam = event.GetInt("oldteam");

    // One reminder for an actual transition into Spectator. A recent death
    // reminder owns a 30-second de-duplication window, so !afk immediately
    // after death does not print a second instruction.
    if (newTeam == TEAM_SPECTATOR && oldTeam != TEAM_SPECTATOR)
    {
        PrintSpectatorJoinReminder(client);
    }
}

public void Event_PlayerDeathPre(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsHumanInGame(client)
        || GetClientTeam(client) != TEAM_SURVIVOR)
    {
        return;
    }

    // One death-specific reminder. Death does not change sb_all_bot_game:
    // the human remains connected, so the ConVar must remain 1.
    PrintDeathJoinReminder(client);
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    // Round state never changes the connection-based all-bot policy.
    UpdateAllBotGameForHumanPresence();
    EnsureEmptyServerRestoreTimer();
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    // Major L4D2 lifecycle boundary: recover the heartbeat if anything removed
    // it, but never restart/postpone an already healthy timer.
    EnsureEmptyServerRestoreTimer();
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));

    if (!IsHumanInGame(client))
    {
        return;
    }

    // Players carried across a map transition do not necessarily generate a
    // fresh connection callback. Their first spawn in the new map is the
    // map-local point that arms the 30-second fallback.
    TryStartFirstHumanLobbyUnlockTimer();
}

public void Event_PlayerLeftStartArea(Event event, const char[] name, bool dontBroadcast)
{
    // The event itself is authoritative. It does not matter whether the first
    // Survivor leaving the starting area is human or a bot. Once play begins,
    // allow direct connections to the running round.
    StopFirstHumanLobbyUnlockTimer();
    SetLobbyConnectOnly(false, "player_left_start_area");
}

public void Event_DoorOpen(Event event, const char[] name, bool dontBroadcast)
{
    // Some maps do not fire player_left_start_area reliably. The same starting
    // checkpoint door signal used by the MOTD plugin is a second authoritative
    // start-of-play trigger. This intentionally does not care who opened it.
    if (!event.GetBool("checkpoint") || !event.GetBool("closed"))
    {
        return;
    }

    StopFirstHumanLobbyUnlockTimer();
    SetLobbyConnectOnly(false, "starting checkpoint door opened");
}

public void Event_MapTransition(Event event, const char[] name, bool dontBroadcast)
{
    // A normal chapter has been completed. Restore lobby-only connection mode
    // for the transition/lobby-return window before the next map starts.
    StopFirstHumanLobbyUnlockTimer();
    SetLobbyConnectOnly(true, "map_transition");
}

public void Event_FinaleVehicleLeaving(Event event, const char[] name, bool dontBroadcast)
{
    // The finale escape has succeeded. Restore lobby-only connection mode so
    // players can use the normal return-to-lobby flow after campaign completion.
    StopFirstHumanLobbyUnlockTimer();
    SetLobbyConnectOnly(true, "finale_vehicle_leaving");
}

void RememberAfkBot(int client, int bot)
{
    if (!IsHumanInGame(client) || !IsSurvivorBot(bot))
    {
        return;
    }

    g_iLastAfkBotUserId[client] = GetClientUserId(bot);
}

int FindSpectatedAvailableBot(int client)
{
    if (!IsHumanInGame(client)
        || GetClientTeam(client) != TEAM_SPECTATOR
        || !HasEntProp(client, Prop_Send, "m_hObserverTarget"))
    {
        return 0;
    }

    int bot = GetEntPropEnt(client, Prop_Send, "m_hObserverTarget");
    if (!IsSurvivorBot(bot) || IsBotReservedForOtherHuman(bot, client))
    {
        return 0;
    }

    return bot;
}

int FindPreviousAfkBot(int client)
{
    int bot = FindBotLinkedToHuman(client);
    if (bot != 0)
    {
        return bot;
    }

    if (g_iLastAfkBotUserId[client] > 0)
    {
        bot = GetClientOfUserId(g_iLastAfkBotUserId[client]);
        if (IsSurvivorBot(bot))
        {
            return bot;
        }
    }

    return 0;
}

int FindBotLinkedToHuman(int client)
{
    if (!IsHumanInGame(client))
    {
        return 0;
    }

    int userId = GetClientUserId(client);
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsSurvivorBot(bot))
        {
            continue;
        }

        if (HasEntProp(bot, Prop_Send, "m_humanSpectatorUserID")
            && GetEntProp(bot, Prop_Send, "m_humanSpectatorUserID") == userId)
        {
            return bot;
        }

        if (HasEntProp(bot, Prop_Send, "m_humanSpectatorEntIndex")
            && GetEntProp(bot, Prop_Send, "m_humanSpectatorEntIndex") == client)
        {
            return bot;
        }
    }

    return 0;
}

int FindAvailableBotByCharacter(int client, int character)
{
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (IsAvailableSurvivorBotForClient(bot, client)
            && GetSurvivorCharacterIndex(bot) == character)
        {
            return bot;
        }
    }

    return 0;
}

int BuildJoinCandidateList(int client, int candidates[MAXPLAYERS + 1])
{
    int count = 0;

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (IsAvailableSurvivorBotForClient(bot, client))
        {
            candidates[count++] = bot;
        }
    }

    // Shuffle first so bots within the same state are tried in random order.
    for (int index = count - 1; index > 0; index--)
    {
        int other = GetRandomInt(0, index);
        int temp = candidates[index];
        candidates[index] = candidates[other];
        candidates[other] = temp;
    }

    // Stable insertion sort by state keeps that random order within each group:
    // standing first, then incapacitated/ledge-hanging, then dead.
    for (int index = 1; index < count; index++)
    {
        int bot = candidates[index];
        int state = view_as<int>(GetJoinBotState(bot));
        int position = index - 1;

        while (position >= 0
            && view_as<int>(GetJoinBotState(candidates[position])) > state)
        {
            candidates[position + 1] = candidates[position];
            position--;
        }

        candidates[position + 1] = bot;
    }

    return count;
}

JoinBotState GetJoinBotState(int bot)
{
    if (!IsPlayerAlive(bot))
    {
        return JoinBotState_Dead;
    }

    if ((HasEntProp(bot, Prop_Send, "m_isIncapacitated")
            && GetEntProp(bot, Prop_Send, "m_isIncapacitated") != 0)
        || (HasEntProp(bot, Prop_Send, "m_isHangingFromLedge")
            && GetEntProp(bot, Prop_Send, "m_isHangingFromLedge") != 0))
    {
        return JoinBotState_Incapacitated;
    }

    return JoinBotState_Standing;
}

bool IsAvailableSurvivorBotForClient(int bot, int client)
{
    return IsSurvivorBot(bot) && !IsBotReservedForOtherHuman(bot, client);
}

bool HasAvailableBotForClient(int client)
{
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (IsSurvivorBot(bot) && !IsBotReservedForOtherHuman(bot, client))
        {
            return true;
        }
    }

    return false;
}

bool HasAvailableAliveBotForClient(int client)
{
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (IsAvailableSurvivorBotForClient(bot, client) && IsPlayerAlive(bot))
        {
            return true;
        }
    }

    return false;
}

bool IsBotReservedForOtherHuman(int bot, int requestingClient)
{
    if (!IsSurvivorBot(bot))
    {
        return true;
    }

    if (HasEntProp(bot, Prop_Send, "m_humanSpectatorUserID"))
    {
        int userId = GetEntProp(bot, Prop_Send, "m_humanSpectatorUserID");
        int owner = GetClientOfUserId(userId);
        if (owner != 0 && IsHumanInGame(owner) && owner != requestingClient)
        {
            return true;
        }
    }

    if (HasEntProp(bot, Prop_Send, "m_humanSpectatorEntIndex"))
    {
        int owner = GetEntProp(bot, Prop_Send, "m_humanSpectatorEntIndex");
        if (owner > 0
            && owner <= MaxClients
            && IsHumanInGame(owner)
            && owner != requestingClient)
        {
            return true;
        }
    }

    return false;
}

bool TakeOverExistingBot(int client, int bot, bool botWasAlive, bool allowActiveSurvivorSwitch = false)
{
    bool deadSurvivor = IsHumanInGame(client)
        && GetClientTeam(client) == TEAM_SURVIVOR
        && !IsPlayerAlive(client);
    bool activeSurvivorSwitch = allowActiveSurvivorSwitch
        && IsHumanInGame(client)
        && GetClientTeam(client) == TEAM_SURVIVOR
        && IsPlayerAlive(client)
        && !L4D_IsPlayerIdle(client);

    if (!IsHumanInGame(client)
        || (!deadSurvivor
            && !activeSurvivorSwitch
            && GetClientTeam(client) != TEAM_SPECTATOR
            && !L4D_IsPlayerIdle(client))
        || (deadSurvivor && !botWasAlive)
        || !IsSurvivorBot(bot)
        || IsBotReservedForOtherHuman(bot, client))
    {
        return false;
    }

    if (deadSurvivor || activeSurvivorSwitch)
    {
        // Suppress the normal Spectator-entry reminder caused by this internal
        // transition. The active player's old character is released to bot AI.
        g_fSuppressSpectatorReminderUntil[client] =
            GetGameTime() + DEATH_SPECTATOR_REMINDER_COOLDOWN;
        ClearPendingNativeJoin(client);
        ChangeClientTeam(client, TEAM_SPECTATOR);

        if (GetClientTeam(client) != TEAM_SPECTATOR)
        {
            return false;
        }

        if (activeSurvivorSwitch)
        {
            SetHumanAfkState(client, true);
            ClearBotLinksForHuman(GetClientUserId(client), client);
            StartManualAfkUnlinkTimer(client);
            EnsureEmptyServerRestoreTimer();
        }
    }

    TraceAfkCandidate(client, bot, "SDK requested bot");
    bool specResult = SDKCall(g_hSetHumanSpec, bot, client);
    if (g_bDebug)
    {
        LogMessage("[RBS AFK TRACE] SetHumanSpec result=%d human_uid=%d", specResult, GetClientUserId(client));
    }
    TraceAfkState(client, "after SetHumanSpec");
    g_bExecutingTakeover[client] = true;
    bool taken = SDKCall(g_hTakeOverBot, client, true);
    g_bExecutingTakeover[client] = false;
    if (g_bDebug)
    {
        LogMessage("[RBS AFK TRACE] TakeOverBot result=%d", taken);
    }
    TraceAfkState(client, "after TakeOverBot");
    if (!taken)
    {
        return false;
    }

    if (!botWasAlive)
    {
        g_fKeepDeadUntil[client] = GetGameTime() + 2.0;
        CreateTimer(0.1,
            Timer_KeepDeadAfterTakeover,
            GetClientUserId(client),
            TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
    }

    return true;
}

public Action Timer_KeepDeadAfterTakeover(Handle timer, any userId)
{
    int client = GetClientOfUserId(userId);
    if (client == 0 || !IsHumanInGame(client))
    {
        return Plugin_Stop;
    }

    if (GetGameTime() >= g_fKeepDeadUntil[client])
    {
        g_fKeepDeadUntil[client] = 0.0;
        return Plugin_Stop;
    }

    if (GetClientTeam(client) != TEAM_SURVIVOR)
    {
        return Plugin_Continue;
    }

    if (IsPlayerAlive(client))
    {
        ForcePlayerSuicide(client);
    }

    return Plugin_Continue;
}

int GetSurvivorCharacterIndex(int client)
{
    if (client < 1 || client > MaxClients || !IsClientInGame(client))
    {
        return -1;
    }

    char model[PLATFORM_MAX_PATH];
    GetClientModel(client, model, sizeof(model));

    if (StrContains(model, "survivor_gambler.mdl", false) != -1) return 0;
    if (StrContains(model, "survivor_producer.mdl", false) != -1) return 1;
    if (StrContains(model, "survivor_coach.mdl", false) != -1) return 2;
    if (StrContains(model, "survivor_mechanic.mdl", false) != -1) return 3;
    if (StrContains(model, "survivor_namvet.mdl", false) != -1) return 4;
    if (StrContains(model, "survivor_teenangst.mdl", false) != -1) return 5;
    if (StrContains(model, "survivor_biker.mdl", false) != -1) return 6;
    if (StrContains(model, "survivor_manager.mdl", false) != -1) return 7;

    return -1;
}

int SurvivorNameToCharacter(const char[] name)
{
    if (StrEqual(name, "Nick", false) || StrEqual(name, "n", false)) return 0;
    if (StrEqual(name, "Rochelle", false) || StrEqual(name, "r", false)) return 1;
    if (StrEqual(name, "Coach", false) || StrEqual(name, "c", false)) return 2;
    if (StrEqual(name, "Ellis", false) || StrEqual(name, "e", false)) return 3;
    if (StrEqual(name, "Bill", false) || StrEqual(name, "b", false)) return 4;
    if (StrEqual(name, "Zoey", false) || StrEqual(name, "z", false)) return 5;
    if (StrEqual(name, "Francis", false) || StrEqual(name, "f", false)) return 6;
    if (StrEqual(name, "Louis", false) || StrEqual(name, "l", false)) return 7;
    return -1;
}

void CharacterIndexToName(int character, char[] name, int maxLength)
{
    switch (character)
    {
        case 0: strcopy(name, maxLength, "Nick");
        case 1: strcopy(name, maxLength, "Rochelle");
        case 2: strcopy(name, maxLength, "Coach");
        case 3: strcopy(name, maxLength, "Ellis");
        case 4: strcopy(name, maxLength, "Bill");
        case 5: strcopy(name, maxLength, "Zoey");
        case 6: strcopy(name, maxLength, "Francis");
        case 7: strcopy(name, maxLength, "Louis");
        default: strcopy(name, maxLength, "Survivor");
    }
}

// Format in the recipient's language, then send directly through MultiColors.
// C_SayText2 always sets USERMSG_BLOCKHOOKS in the supplied include.
void SendAfkChat(int client, const char[] prefix, const char[] format, any ...)
{
    if (!IsHumanInGame(client))
    {
        return;
    }

    char message[1024];
    VFormat(message, sizeof(message), format, 4);
    ReplaceString(message, sizeof(message), "{teamcolor}", "\x03");
    ReplaceString(message, sizeof(message), "{yellow}", "\x04");
    ReplaceString(message, sizeof(message), "{default}", "\x01");

    // The MultiColors packet buffer is 250 bytes. Keep long localized
    // messages intact by splitting at UTF-8 boundaries, preferably spaces.
    int length = strlen(message);
    int offset = 0;
    char color = '\x01';
    while (offset < length)
    {
        char packet[MAX_MESSAGE_LENGTH];
        int header = FormatEx(packet, sizeof(packet), "\x01%s", prefix);
        packet[header++] = color;
        int available = sizeof(packet) - header - 1;
        int end = offset + available;
        if (end > length) end = length;
        if (end < length)
        {
            while (end > offset && (message[end] & 0xC0) == 0x80) end--;
            int space = end;
            while (space > offset && message[space] != ' ') space--;
            if (space > offset + available / 2) end = space;
        }
        if (end <= offset) break;
        for (int i = offset; i < end; i++)
        {
            char c = message[i];
            packet[header++] = c;
            if (c == '\x01' || c == '\x03' || c == '\x04' || c == '\x05') color = c;
        }
        packet[header] = '\0';
        C_SayText2(client, 0, packet);
        offset = end;
        while (offset < length && message[offset] == ' ') offset++;
    }
}

int CountRealHumansInGame()
{
    int count = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsHumanInGame(client))
        {
            count++;
        }
    }

    return count;
}

bool HasTrackedRealHuman()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (g_bHumanConnected[client])
        {
            return true;
        }
    }

    return false;
}

bool HasAnyRealClientNow()
{
    bool hasHuman = false;

    for (int client = 1; client <= MaxClients; client++)
    {
        bool isHuman = IsConnectedHuman(client);
        g_bHumanConnected[client] = isHuman;

        if (isHuman)
        {
            hasHuman = true;
        }
    }

    return hasHuman;
}

// Keep the AFK state used by the plugin's spectator, idle and !join logic.
// This setter intentionally does not touch sb_all_bot_game: that ConVar is
// controlled exclusively by real-human connection presence and empty-room recovery.
void SetHumanAfkState(int client, bool afk)
{
    if (client < 1 || client > MaxClients || !IsConnectedHuman(client))
    {
        return;
    }

    g_bHumanAfk[client] = afk;
}

void UpdateAllBotGameForHumanPresence()
{
    // AFK, team, alive/dead and loading states are irrelevant. Any connected
    // real human keeps sb_all_bot_game enabled and cancels empty-room progress.
    if (!HasAnyRealClientNow())
    {
        return;
    }

    g_iEmptyServerChecks = 0;
    SetAllBotGame(true);
}

void TryStartFirstHumanLobbyUnlockTimer()
{
    if (g_bFirstHumanLobbyUnlockStarted || g_hFirstHumanLobbyUnlockTimer != null)
    {
        return;
    }

    bool hasRealHuman = false;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsConnectedHuman(client))
        {
            hasRealHuman = true;
            break;
        }
    }

    if (!hasRealHuman)
    {
        return;
    }

    g_bFirstHumanLobbyUnlockStarted = true;
    g_hFirstHumanLobbyUnlockTimer = CreateTimer(
        FIRST_HUMAN_LOBBY_UNLOCK_DELAY,
        Timer_FirstHumanLobbyUnlock,
        _,
        TIMER_FLAG_NO_MAPCHANGE
    );

    LogMessage(
        "[RBS AFK] First real human detected; sv_allow_lobby_connect_only will be set to 0 in %.0f seconds if the map is still active.",
        FIRST_HUMAN_LOBBY_UNLOCK_DELAY
    );
}

void StopFirstHumanLobbyUnlockTimer()
{
    if (g_hFirstHumanLobbyUnlockTimer == null)
    {
        return;
    }

    KillTimer(g_hFirstHumanLobbyUnlockTimer);
    g_hFirstHumanLobbyUnlockTimer = null;
}

public Action Timer_FirstHumanLobbyUnlock(Handle timer, any data)
{
    if (timer != g_hFirstHumanLobbyUnlockTimer)
    {
        return Plugin_Stop;
    }

    g_hFirstHumanLobbyUnlockTimer = null;
    SetLobbyConnectOnly(false, "30-second first-human fallback");
    return Plugin_Stop;
}

void EnsureEmptyServerRestoreTimer()
{
    // One repeating heartbeat exists for the entire current map. It is not
    // started/stopped based on player count; recovery work is performed only
    // while no real human is connected and sb_all_bot_game is already 1.
    if (g_hEmptyServerRestoreTimer != null)
    {
        return;
    }

    g_hEmptyServerRestoreTimer = CreateTimer(
        EMPTY_SERVER_HEARTBEAT_INTERVAL,
        Timer_RestoreEmptyServerState,
        _,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );

    LogMessage("[RBS AFK] Empty-server heartbeat started for this map.");
}

void StopEmptyServerRestoreTimer()
{
    if (g_hEmptyServerRestoreTimer != null)
    {
        KillTimer(g_hEmptyServerRestoreTimer);
        g_hEmptyServerRestoreTimer = null;
    }

    g_iEmptyServerChecks = 0;
}

public Action Timer_RestoreEmptyServerState(Handle timer, any data)
{
    if (timer != g_hEmptyServerRestoreTimer)
    {
        return Plugin_Stop;
    }

    // Any connected real human cancels empty-room progress and immediately
    // restores all-bot play, including while that human is still loading.
    if (HasAnyRealClientNow())
    {
        g_iEmptyServerChecks = 0;
        SetAllBotGame(true);
        return Plugin_Continue;
    }

    // Empty-server recovery is armed only by sb_all_bot_game=1. The last
    // human disconnect explicitly sets it to 1. After the final hibernation
    // step sets it back to 0, this timer remains alive but does no recovery work.
    if (!g_bHadAllBotGame
        || g_hAllBotGame == null
        || !g_hAllBotGame.BoolValue)
    {
        return Plugin_Continue;
    }

    char currentMap[PLATFORM_MAX_PATH];
    GetCurrentMap(currentMap, sizeof(currentMap));

    if (StrEqual(currentMap, DEFAULT_EMPTY_MAP, false))
    {
        // Stage 2: after arriving on c2m1_highway, count a fresh three empty
        // heartbeats before allowing hibernation.
        SetLobbyConnectOnly(
            false,
            "default-map empty heartbeat awaiting hibernation confirmation"
        );

        g_iEmptyServerChecks++;

        LogMessage(
            "[RBS AFK] Default-map empty heartbeat %d/%d; sb_all_bot_game remains 1.",
            g_iEmptyServerChecks,
            EMPTY_SERVER_REQUIRED_CHECKS
        );

        if (g_iEmptyServerChecks < EMPTY_SERVER_REQUIRED_CHECKS)
        {
            return Plugin_Continue;
        }

        g_iEmptyServerChecks = 0;

        // Restore lobby-only mode first, then disable all-bot play so the empty
        // server may hibernate. The heartbeat itself stays alive.
        SetLobbyConnectOnly(
            true,
            "default-map empty heartbeat 3/3 hibernation"
        );
        SetAllBotGame(false);

        LogMessage(
            "[RBS AFK] Default map remained empty for %d consecutive one-minute checks; sv_allow_lobby_connect_only set to 1, then sb_all_bot_game set to 0. Heartbeat remains running but idle.",
            EMPTY_SERVER_REQUIRED_CHECKS
        );

        return Plugin_Continue;
    }

    // Stage 1: while empty on any non-default map, count three heartbeats.
    g_iEmptyServerChecks++;

    LogMessage(
        "[RBS AFK] Stage-1 empty heartbeat %d/%d; sb_all_bot_game remains 1.",
        g_iEmptyServerChecks,
        EMPTY_SERVER_REQUIRED_CHECKS
    );

    if (g_iEmptyServerChecks < EMPTY_SERVER_REQUIRED_CHECKS)
    {
        return Plugin_Continue;
    }

    g_iEmptyServerChecks = 0;

    if (!IsMapValid(DEFAULT_EMPTY_MAP))
    {
        LogError(
            "[RBS AFK] Default empty-server map is invalid: %s",
            DEFAULT_EMPTY_MAP
        );
        return Plugin_Continue;
    }

    LogMessage(
        "[RBS AFK] Room empty for %d consecutive one-minute checks on \"%s\"; changing to default map \"%s\".",
        EMPTY_SERVER_REQUIRED_CHECKS,
        currentMap,
        DEFAULT_EMPTY_MAP
    );

    ForceChangeLevel(
        DEFAULT_EMPTY_MAP,
        "RBS AFK empty-server default map recovery."
    );

    return Plugin_Continue;
}

void SetLobbyConnectOnly(bool enabled, const char[] reason)
{
    if (g_hLobbyConnectOnly == null)
    {
        return;
    }

    int value = enabled ? 1 : 0;

    if (g_hLobbyConnectOnly.IntValue != value)
    {
        g_hLobbyConnectOnly.SetInt(value, true, false);
        LogMessage(
            "[RBS AFK] sv_allow_lobby_connect_only set to %d (%s).",
            value,
            reason
        );
    }
}

public void ConVar_AllBotGameChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
    // If another plugin or the game turns this off while a real human is
    // connected, immediately restore the required value.
    if (StringToInt(newValue) == 0 && HasAnyRealClientNow())
    {
        g_iEmptyServerChecks = 0;
        SetAllBotGame(true);
    }

    if (g_bDebug)
    {
        LogMessage("[RBS AFK TRACE] sb_all_bot_game changed %s -> %s; tracked_human=%d in_game_humans=%d",
            oldValue, newValue, HasTrackedRealHuman(), CountRealHumansInGame());
    }
}

void SetAllBotGame(bool enabled)
{
    if (!g_bHadAllBotGame || g_hAllBotGame == null)
    {
        return;
    }

    // A connected real human always wins over a request to disable all-bot
    // play. The only normal false request is the final empty-map heartbeat.
    if (!enabled && HasAnyRealClientNow())
    {
        g_iEmptyServerChecks = 0;
        enabled = true;
    }

    if (g_hAllBotGame.BoolValue != enabled)
    {
        g_hAllBotGame.SetBool(enabled, true, false);
    }
}

void ResetClientAfkState(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    ClearPendingNativeJoin(client);
    ResetTraceInput(client);
    g_bManualAfkUnlinkTimerActive[client] = false;
    g_fManualAfkUnlinkUntil[client] = 0.0;
    ClearSavedAfkMelee(client);
    g_iLastAfkBotUserId[client] = 0;
    g_bExecutingTakeover[client] = false;
    g_fKeepDeadUntil[client] = 0.0;
    g_fSuppressSpectatorReminderUntil[client] = 0.0;
}


void SaveAfkMelee(int client)
{
    ClearSavedAfkMelee(client);
    SaveAfkMeleeFromSurvivor(client, client);
}

void SaveAfkMeleeFromSurvivor(int owner, int survivor)
{
    if (owner < 1 || owner > MaxClients
        || survivor < 1 || survivor > MaxClients
        || !IsClientInGame(survivor))
    {
        return;
    }

    int weapon = GetPlayerWeaponSlot(survivor, 1);
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return;
    }

    char classname[64];
    GetEntityClassname(weapon, classname, sizeof(classname));

    if (!StrEqual(classname, "weapon_melee", false))
    {
        return;
    }

    char meleeScript[MELEE_SCRIPT_LENGTH];
    GetMeleeScriptName(weapon, meleeScript, sizeof(meleeScript));
    if (meleeScript[0] == '\0')
    {
        return;
    }

    strcopy(g_sAfkMelee[owner], MELEE_SCRIPT_LENGTH, meleeScript);
    g_iAfkMeleeRef[owner] = EntIndexToEntRef(weapon);
}

public Action Timer_RestoreAfkMelee(Handle timer, any userId)
{
    int client = GetClientOfUserId(userId);
    if (client == 0 || !IsHumanInGame(client) || GetClientTeam(client) != TEAM_SURVIVOR)
    {
        return Plugin_Stop;
    }

    if (g_sAfkMelee[client][0] == '\0')
    {
        return Plugin_Stop;
    }

    int secondary = GetPlayerWeaponSlot(client, 1);
    if (IsMatchingMelee(secondary, g_sAfkMelee[client]))
    {
        ClearSavedAfkMelee(client);
        return Plugin_Stop;
    }

    int melee = FindSavedDroppedMelee(client);
    if (melee == -1)
    {
        return Plugin_Stop;
    }

    // A bot may replace the saved melee with a pistol while the player is AFK.
    // Only remove that replacement after the original dropped melee is found.
    if (secondary > MaxClients && IsValidEntity(secondary))
    {
        RemovePlayerItem(client, secondary);
        AcceptEntityInput(secondary, "Kill");
    }

    EquipPlayerWeapon(client, melee);
    if (HasEntProp(client, Prop_Send, "m_hActiveWeapon"))
    {
        SetEntPropEnt(client, Prop_Send, "m_hActiveWeapon", melee);
    }

    ClearSavedAfkMelee(client);
    return Plugin_Stop;
}

int FindSavedDroppedMelee(int client)
{
    int melee = EntRefToEntIndex(g_iAfkMeleeRef[client]);
    if (IsAvailableMatchingMelee(melee, g_sAfkMelee[client]))
    {
        return melee;
    }

    melee = -1;
    while ((melee = FindEntityByClassname(melee, "weapon_melee")) != -1)
    {
        if (IsAvailableMatchingMelee(melee, g_sAfkMelee[client]))
        {
            return melee;
        }
    }

    return -1;
}

bool IsAvailableMatchingMelee(int weapon, const char[] meleeScript)
{
    if (!IsMatchingMelee(weapon, meleeScript))
    {
        return false;
    }

    if (HasEntProp(weapon, Prop_Send, "m_hOwnerEntity")
        && GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity") > 0)
    {
        return false;
    }

    return true;
}

bool IsMatchingMelee(int weapon, const char[] meleeScript)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return false;
    }

    char classname[64];
    GetEntityClassname(weapon, classname, sizeof(classname));
    if (!StrEqual(classname, "weapon_melee", false))
    {
        return false;
    }

    char weaponScript[MELEE_SCRIPT_LENGTH];
    GetMeleeScriptName(weapon, weaponScript, sizeof(weaponScript));
    return weaponScript[0] != '\0' && StrEqual(weaponScript, meleeScript, false);
}

void GetMeleeScriptName(int weapon, char[] buffer, int maxLength)
{
    buffer[0] = '\0';

    if (HasEntProp(weapon, Prop_Data, "m_strMapSetScriptName"))
    {
        GetEntPropString(
            weapon,
            Prop_Data,
            "m_strMapSetScriptName",
            buffer,
            maxLength
        );
    }

    if (buffer[0] == '\0'
        && HasEntProp(weapon, Prop_Send, "m_strMapSetScriptName"))
    {
        GetEntPropString(
            weapon,
            Prop_Send,
            "m_strMapSetScriptName",
            buffer,
            maxLength
        );
    }
}

void ClearSavedAfkMelee(int client)
{
    g_sAfkMelee[client][0] = '\0';
    g_iAfkMeleeRef[client] = INVALID_ENT_REFERENCE;
}

bool IsConnectedHuman(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientConnected(client)
        && !IsFakeClient(client);
}

bool IsHumanInGame(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

bool IsSurvivorBot(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && IsFakeClient(client)
        && !IsClientInKickQueue(client)
        && GetClientTeam(client) == TEAM_SURVIVOR;
}

// Diagnostic helpers: server log only; no bot-selection or gameplay state changes.
void ResetTraceInput(int client)
{
    g_iTraceButtons[client] = 0;
    g_iTraceCmdNum[client] = 0;
    g_fTraceInputTime[client] = 0.0;
    g_bTraceInputSeen[client] = false;
}

public void OnPlayerRunCmdPre(int client, int buttons, int impulse, const float vel[3], const float angles[3], int weapon, int subtype, int cmdnum, int tickcount, int seed, const int mouse[2])
{
    if (!g_bDebug || !IsHumanInGame(client))
    {
        return;
    }

    bool changed = ((g_iTraceButtons[client] ^ buttons) & AFK_TRACE_INPUT_MASK) != 0;
    g_iTraceButtons[client] = buttons;
    g_iTraceCmdNum[client] = cmdnum;
    g_fTraceInputTime[client] = GetGameTime();
    g_bTraceInputSeen[client] = true;

    // Only log relevant button edges in AFK/Spectator, not every user command.
    if (changed && (g_bHumanAfk[client] || GetClientTeam(client) == TEAM_SPECTATOR))
    {
        TraceAfkInput(client, "AFK input changed");
    }
}

void TraceAfkInput(int client, const char[] stage)
{
    if (!g_bDebug || !IsHumanInGame(client))
    {
        return;
    }

    int buttons = g_iTraceButtons[client];
    float age = g_bTraceInputSeen[client] ? GetGameTime() - g_fTraceInputTime[client] : -1.0;
    LogMessage("[RBS AFK TRACE] t=%.3f INPUT %s human_uid=%d team=%d afk=%d sampled=%d cmdnum=%d sample_age=%.3f buttons=%d attack=%d attack2=%d use=%d jump=%d",
        GetGameTime(), stage, GetClientUserId(client), GetClientTeam(client), g_bHumanAfk[client],
        g_bTraceInputSeen[client], g_iTraceCmdNum[client], age, buttons,
        (buttons & IN_ATTACK) != 0, (buttons & IN_ATTACK2) != 0,
        (buttons & IN_USE) != 0, (buttons & IN_JUMP) != 0);
}

void TraceAfkCommand(int client, const char[] stage, int args)
{
    if (!g_bDebug || !IsHumanInGame(client))
    {
        return;
    }

    char invokedCommand[32];
    GetCmdArg(0, invokedCommand, sizeof(invokedCommand));
    LogMessage("[RBS AFK TRACE] t=%.3f COMMAND %s human_uid=%d command=%s argc=%d reply_to_chat=%d team=%d afk=%d",
        GetGameTime(), stage, GetClientUserId(client), invokedCommand, args,
        GetCmdReplySource() == SM_REPLY_TO_CHAT, GetClientTeam(client), g_bHumanAfk[client]);
    TraceAfkInput(client, stage);
}

void TraceAfkState(int client, const char[] stage)
{
    if (!g_bDebug || !IsHumanInGame(client))
    {
        return;
    }

    int observer = -1;
    if (HasEntProp(client, Prop_Send, "m_hObserverTarget"))
    {
        observer = GetEntPropEnt(client, Prop_Send, "m_hObserverTarget");
    }

    int observerMode = -1;
    if (HasEntProp(client, Prop_Send, "m_iObserverMode"))
    {
        observerMode = GetEntProp(client, Prop_Send, "m_iObserverMode");
    }

    int linked = FindBotLinkedToHuman(client);
    int remembered = GetClientOfUserId(g_iLastAfkBotUserId[client]);
    char humanCharacter[CHARACTER_NAME_LENGTH];
    GetSurvivorCharacterName(client, humanCharacter, sizeof(humanCharacter));
    LogMessage("[RBS AFK TRACE] t=%.3f %s human_uid=%d team=%d character=%s alive=%d idle=%d afk=%d remembered_uid=%d observer_mode=%d",
        GetGameTime(), stage, GetClientUserId(client), GetClientTeam(client), humanCharacter, IsPlayerAlive(client),
        L4D_IsPlayerIdle(client), g_bHumanAfk[client], g_iLastAfkBotUserId[client], observerMode);
    TraceAfkCandidate(client, observer, "observer");
    TraceAfkCandidate(client, linked, "linked");
    TraceAfkCandidate(client, remembered, "remembered");
}

void TraceAfkCandidate(int client, int bot, const char[] stage)
{
    if (!g_bDebug || !IsHumanInGame(client))
    {
        return;
    }

    if (!IsSurvivorBot(bot))
    {
        LogMessage("[RBS AFK TRACE] %s human_uid=%d candidate=%d (not a valid Survivor bot)",
            stage, GetClientUserId(client), bot);
        return;
    }

    char character[CHARACTER_NAME_LENGTH];
    GetSurvivorCharacterName(bot, character, sizeof(character));
    int ownerUserId = -1;
    int ownerIndex = -1;
    if (HasEntProp(bot, Prop_Send, "m_humanSpectatorUserID"))
    {
        ownerUserId = GetEntProp(bot, Prop_Send, "m_humanSpectatorUserID");
    }
    if (HasEntProp(bot, Prop_Send, "m_humanSpectatorEntIndex"))
    {
        ownerIndex = GetEntProp(bot, Prop_Send, "m_humanSpectatorEntIndex");
    }
    LogMessage("[RBS AFK TRACE] %s human_uid=%d bot_uid=%d bot_index=%d character=%s alive=%d available=%d owner_uid=%d owner_index=%d",
        stage, GetClientUserId(client), GetClientUserId(bot), bot, character, IsPlayerAlive(bot),
        IsAvailableSurvivorBotForClient(bot, client), ownerUserId, ownerIndex);
}

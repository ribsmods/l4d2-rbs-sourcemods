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
 * 6. !afk, !a, !idle and !away move an active Survivor directly to Spectator using the proven manual-AFK path, mark the human AFK, unlink any temporary idle-bot association, and clear any old takeover countdown state. The engine's real go_away_from_keyboard/automatic idle path remains native when multiple humans are present; if the idling human is the only real human in-game, convert that human to a real Spectator after player_bot_replace so its Survivor bot becomes available to other players.
 * 7. Print a localized death-specific reminder telling a dead human Survivor to use !afk then !join to switch Survivor, and a separate localized Spectator-entry reminder telling Spectators to use !join. A death reminder suppresses the Spectator-entry reminder for 30 seconds so going AFK immediately after death does not duplicate instructions. Never repeat either reminder on a timer. !join and !j may only take over an existing Survivor bot and must never create one. !join never changes the caller to Spectator/AFK first; it may run only from an actual spectator or a human already in native idle state. Active players are told to go AFK first.
 * 8. Localize player-facing AFK and join instructions in English, Spanish and Brazilian Portuguese.
 * 9. sb_all_bot_game follows explicit human AFK state, not team membership: set it to 0 when at least one real human in-game is active, and set it to 1 when real humans are present but all are AFK. !afk/!idle/!away mark that human AFK directly; native go_away_from_keyboard and automatic inactivity are confirmed by player_bot_replace; bot_player_replace and a successful !join mark that human active again. Re-evaluate immediately on those transitions and on connection/map/round state changes so the live value cannot become stale. When the last real human disconnects, explicitly set sb_all_bot_game to 1 and reset the already-running empty-room heartbeat recovery counter; disconnects while other humans remain only refresh normal AFK state. If player_death leaves no alive non-AFK human Survivor, latch sb_all_bot_game to 1 for the rest of that round so surviving bots can keep the game alive; round_start clears only that death latch and then applies the normal AFK state without an artificial off/on toggle. Maintain at most one global repeating 60-second empty-room heartbeat. It runs only when there are no real humans and sb_all_bot_game is already 1; any human presence stops it immediately. Away from the default map it counts the empty heartbeat; after three consecutive empty checks, change to the default map. Empty recovery is a two-stage three-strike sequence. Stage 1: while empty away from the default map, leave sb_all_bot_game unchanged for three consecutive one-minute checks, then change to the default map and reset the strike count. Stage 2: once the default map loads, start a fresh three-check empty streak while leaving sb_all_bot_game unchanged; only after the third default-map empty heartbeat may hibernation begin: first set sv_allow_lobby_connect_only to 1, then set sb_all_bot_game to 0. After that confirmation, stop the heartbeat and allow normal server hibernation. Any real human presence clears the hibernation confirmation, so the next empty period must earn a fresh default-map three-check confirmation. Map transitions recreate the heartbeat cleanly. !unreserve always clears the lobby reservation manually. One global repeating 60-second reservation timer checks sv_hosting_lobby, and only clears the reservation with sv_cookie 0 when exactly four real in-game humans are present and the configured human-player limit is greater than four; a full four-slot server therefore does nothing. Do not automatically re-reserve, and do not manage sv_lobby_cookie or sv_hibernate_when_empty. sv_allow_lobby_connect_only is 1 on map start; once per map, the first real human connection arms a 30-second fallback that sets it to 0, while humans carried across a map transition arm that fallback on their first spawn in the new map; player_left_start_area or the starting checkpoint door opening sets it to 0 immediately; map_transition or finale_vehicle_leaving sets it back to 1; existing empty-room heartbeat handling remains unchanged.
 * 10. Unnamed !join tries the available Survivor bot currently being spectated, then the previous AFK bot if it is still alive, then every available Survivor bot ordered standing -> incapacitated/ledge-hanging -> dead. Keep trying after takeover failures until the list is exhausted.
 * 11. !join Character tries that exact available Survivor model first regardless of alive/dead state. If it is unavailable or takeover fails, use the same unnamed !join order. Earlier failed bots may be retried naturally when they appear again later in that order.
 * 12. Entering manual or native AFK/idle never starts or pre-consumes a return countdown. It only clears stale takeover countdown/request state. The full 3-second countdown begins at the first valid attempt to leave AFK or take over a Survivor: !join/!j, Survivor jointeam, or a native bot takeover request. Show a localized hint and sound at each second (Joining in 3..., Joining in 2..., Joining in 1...), store the takeover request, and execute it automatically when that fresh countdown expires without a final ready hint. Additional takeover attempts while the countdown is already active do not restart it. Invalid/non-takeover !join cases report immediately in chat and do not start the countdown. Native automatic idle itself is left untouched.
 * 13. Never teleport Survivor bots or track Survivor positions for teleportation.
 */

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
#include <sdktools>
#include <left4dhooks>

#define PLUGIN_VERSION "2.02"

#define TEAM_SPECTATOR 1
#define TEAM_SURVIVOR 2

#define IDLE_CHAT_TOKEN "#L4D_idle_spectator"
#define AFK_RETURN_LOCK_SOUND "buttons/blip1.wav"

#define AFK_RETURN_LOCK_SECONDS 3.0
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

enum RbsLanguage
{
    RbsLanguage_English = 0,
    RbsLanguage_Spanish,
    RbsLanguage_Portuguese,
    RbsLanguage_Count
};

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
bool g_bLastActiveSurvivorDeathOverride = false;
bool g_bHumanConnected[MAXPLAYERS + 1];
bool g_bHumanAfk[MAXPLAYERS + 1];
Handle g_hAfkReturnTimer[MAXPLAYERS + 1];
int g_iAfkReturnSeconds[MAXPLAYERS + 1];
bool g_bManualAfkUnlinkTimerActive[MAXPLAYERS + 1];
float g_fManualAfkUnlinkUntil[MAXPLAYERS + 1];
char g_sAfkMelee[MAXPLAYERS + 1][MELEE_SCRIPT_LENGTH];
int g_iAfkMeleeRef[MAXPLAYERS + 1];
int g_iLastAfkBotUserId[MAXPLAYERS + 1];
int g_iPendingJoinBotUserId[MAXPLAYERS + 1];
bool g_bPendingJoinAfterLock[MAXPLAYERS + 1];
bool g_bExecutingQueuedTakeover[MAXPLAYERS + 1];
char g_sPendingJoinTarget[MAXPLAYERS + 1][JOIN_TARGET_LENGTH];
float g_fKeepDeadUntil[MAXPLAYERS + 1];
float g_fSuppressSpectatorReminderUntil[MAXPLAYERS + 1];

char g_sNoBotMessage[RbsLanguage_Count][192] =
{
    "\x05[RBS AFK] \x01No Survivor bot is available. Wait until a Survivor becomes available.",
    "\x05[RBS AFK] \x01No hay ningún bot superviviente disponible. Espera hasta que haya un superviviente disponible.",
    "\x05[RBS AFK] \x01Nenhum bot sobrevivente está disponível. Espere até que um sobrevivente fique disponível."
};

char g_sInvalidCharacterMessage[RbsLanguage_Count][224] =
{
    "\x05[RBS AFK] \x01Unknown Survivor \x03%s\x01. Use Nick, Rochelle, Coach, Ellis, Bill, Zoey, Francis or Louis.",
    "\x05[RBS AFK] \x01Superviviente desconocido: \x03%s\x01. Usa Nick, Rochelle, Coach, Ellis, Bill, Zoey, Francis o Louis.",
    "\x05[RBS AFK] \x01Sobrevivente desconhecido: \x03%s\x01. Use Nick, Rochelle, Coach, Ellis, Bill, Zoey, Francis ou Louis."
};

char g_sJoinedDeadMessage[RbsLanguage_Count][192] =
{
    "\x05[RBS AFK] \x01You took over dead \x03%s\x01. Wait to be rescued.",
    "\x05[RBS AFK] \x01Tomaste el control de \x03%s\x01 muerto. Espera a que te rescaten.",
    "\x05[RBS AFK] \x01Você assumiu o controle de \x03%s\x01 morto. Espere ser resgatado."
};

char g_sTakeoverFailedMessage[RbsLanguage_Count][128] =
{
    "\x05[RBS AFK] \x01The bot takeover failed.",
    "\x05[RBS AFK] \x01No se pudo controlar el bot.",
    "\x05[RBS AFK] \x01Não foi possível assumir o bot."
};


char g_sReturnLockedHint[RbsLanguage_Count][128] =
{
    "Joining in %d...",
    "Entrando en %d...",
    "Entrando em %d..."
};

char g_sDeathJoinReminderMessage[RbsLanguage_Count][192] =
{
    "\x05[RBS AFK] \x01You died. Type \x04!afk\x01, then \x04!join\x01 to switch Survivor.",
    "\x05[RBS AFK] \x01Moriste. Escribe \x04!afk\x01 y luego \x04!join\x01 para cambiar de superviviente.",
    "\x05[RBS AFK] \x01Você morreu. Digite \x04!afk\x01 e depois \x04!join\x01 para trocar de Sobrevivente."
};

char g_sSpectatorJoinReminderMessage[RbsLanguage_Count][160] =
{
    "\x05[RBS AFK] \x01You are a spectator. Type \x04!join\x01 to enter the game.",
    "\x05[RBS AFK] \x01Estás como espectador. Escribe \x04!join\x01 para entrar en la partida.",
    "\x05[RBS AFK] \x01Você está como espectador. Digite \x04!join\x01 para entrar no jogo."
};


char g_sGoAfkFirstMessage[RbsLanguage_Count][160] =
{
    "\x05[RBS AFK] \x01You must go AFK first before using \x04!join\x01.",
    "\x05[RBS AFK] \x01Debes ir AFK primero antes de usar \x04!join\x01.",
    "\x05[RBS AFK] \x01Você precisa ficar AFK primeiro antes de usar \x04!join\x01."
};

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
    PrepareTakeoverSDKCalls();

    g_hAllBotGame = FindConVar("sb_all_bot_game");
    g_hMpGamemode = FindConVar("mp_gamemode");
    g_hHostingLobby = FindConVar("sv_hosting_lobby");
    g_hLobbyConnectOnly = FindConVar("sv_allow_lobby_connect_only");

    if (g_hAllBotGame != null)
    {
        g_bHadAllBotGame = true;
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
    RegConsoleCmd("sm_unreserve", Command_UnreserveLobby, "sm_unreserve - manually remove the lobby reservation");
    AddCommandListener(Command_GoAwayFromKeyboard, "go_away_from_keyboard");
    AddCommandListener(Command_JoinTeam, "jointeam");

    g_umTextMsg = GetUserMessageId("TextMsg");
    if (g_umTextMsg == INVALID_MESSAGE_ID)
    {
        SetFailState("Failed to find TextMsg user message.");
    }

    HookUserMessage(g_umTextMsg, UserMessage_TextMsg, true);

    PrecacheSound(AFK_RETURN_LOCK_SOUND, true);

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

    // AFK state controls all-bot play while humans are present.
    // The empty-server heartbeat itself always runs; with humans present its
    // callback immediately does nothing.
    UpdateAllBotGameForAfkState();
    EnsureEmptyServerRestoreTimer();
}

public void OnMapStart()
{
    PrecacheSound(AFK_RETURN_LOCK_SOUND, true);
    StopFirstHumanLobbyUnlockTimer();
    g_bFirstHumanLobbyUnlockStarted = false;

    // Every new map/session restores lobby connection mode.
    SetLobbyConnectOnly(true, "map start");

    // Do not arm the 30-second fallback merely because a human client object
    // survived the previous map. That can spend part of the delay while the
    // player is still loading. A fresh connection arms it from OnClientConnected
    // / OnClientPutInServer; carried players arm it on their first spawn here.

    // A map change cannot inherit the previous round's last-survivor-death
    // protection. The upcoming round_start will perform the same reset again.
    g_bLastActiveSurvivorDeathOverride = false;

    // A map transition starts a fresh empty-room count. The heartbeat is
    // recreated for every map and remains present whether humans are here or not.
    g_iEmptyServerChecks = 0;
    UpdateAllBotGameForAfkState();
    EnsureEmptyServerRestoreTimer();
}

public void OnMapEnd()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetAfkReturnCountdownState(client);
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

    // A real human connection cancels empty-server recovery progress, but the
    // heartbeat timer itself remains alive and simply does nothing while humans
    // are present.
    g_iEmptyServerChecks = 0;
    TryStartFirstHumanLobbyUnlockTimer();

    // Old reliable pattern: lifecycle hooks may ensure the heartbeat freely.
    // If it already exists, EnsureEmptyServerRestoreTimer() is a no-op.
    EnsureEmptyServerRestoreTimer();
}

public void OnClientPutInServer(int client)
{
    ResetClientAfkState(client);

    if (IsHumanInGame(client))
    {
        g_iEmptyServerChecks = 0;
        TryStartFirstHumanLobbyUnlockTimer();
        UpdateAllBotGameForAfkState();

        // Same redundant watchdog call used by the older reliable version.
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
        if (!HasTrackedRealHuman())
        {
            // The last real human left. Keep the bot-only game alive while the
            // empty-room heartbeat performs default-map recovery and eventually
            // disables all-bot play again for hibernation.
            SetAllBotGameForEmptyRecovery();
            g_iEmptyServerChecks = 0;
            EnsureEmptyServerRestoreTimer();

            LogMessage(
                "[RBS AFK] Last real human disconnected; sb_all_bot_game set to 1 and empty-room recovery armed."
            );
        }
        else
        {
            // Other humans remain; the heartbeat stays alive but its callback
            // does nothing while any real human is connected.
            QueueAllBotGameRefresh();
        }

        // Restore the old watchdog behavior: every real-human disconnect makes
        // sure the repeating heartbeat handle exists.
        EnsureEmptyServerRestoreTimer();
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
        ReplyToCommand(client, "[RBS AFK] Lobby reservation has been removed.");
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

    if (PrepareDefaultPendingJoin(client))
    {
        StartAfkReturnLockCountdown(client);
    }
    else if (ShouldPrintAfkChat())
    {
        PrintToChat(client, g_sNoBotMessage[GetRbsLanguage(client)]);
    }

    return Plugin_Handled;
}

public Action L4D_OnTakeOverBot(int client)
{
    if (!IsHumanInGame(client))
    {
        return Plugin_Continue;
    }

    // The countdown has already completed for the plugin's own queued SDK
    // takeover, so do not feed it back into another countdown.
    if (g_bExecutingQueuedTakeover[client])
    {
        return Plugin_Continue;
    }

    if (GetClientTeam(client) != TEAM_SPECTATOR && !L4D_IsPlayerIdle(client))
    {
        return Plugin_Continue;
    }

    if (PrepareDefaultPendingJoin(client))
    {
        StartAfkReturnLockCountdown(client);
    }
    else if (ShouldPrintAfkChat())
    {
        PrintToChat(client, g_sNoBotMessage[GetRbsLanguage(client)]);
    }

    return Plugin_Handled;
}


void CancelAfkReturnTimer(int client)
{
    if (g_hAfkReturnTimer[client] != null)
    {
        delete g_hAfkReturnTimer[client];
    }

    g_iAfkReturnSeconds[client] = 0;
}

void ResetAfkReturnCountdownState(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    // Entering AFK/idle never starts or consumes the return delay.
    CancelAfkReturnTimer(client);
    ClearPendingJoinRequest(client);
}

void StartAfkReturnLockCountdown(int client)
{
    if (!IsHumanInGame(client) || g_hAfkReturnTimer[client] != null)
    {
        return;
    }

    // One repeating timer owns the full countdown. Show 3 immediately,
    // then 2 and 1 on successive ticks; further requests do not restart it.
    g_iAfkReturnSeconds[client] = RoundToCeil(AFK_RETURN_LOCK_SECONDS);
    g_hAfkReturnTimer[client] = CreateTimer(
        1.0,
        Timer_AfkReturnLockCountdown,
        GetClientUserId(client),
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );
    ShowAfkReturnLockHint(client, g_iAfkReturnSeconds[client]);
}

public Action Timer_AfkReturnLockCountdown(Handle timer, any userId)
{
    int client = GetClientOfUserId(userId);
    if (client == 0 || g_hAfkReturnTimer[client] != timer)
    {
        return Plugin_Stop;
    }

    if (!IsHumanInGame(client) || !g_bPendingJoinAfterLock[client])
    {
        g_hAfkReturnTimer[client] = null;
        g_iAfkReturnSeconds[client] = 0;
        ClearPendingJoinRequest(client);
        return Plugin_Stop;
    }

    g_iAfkReturnSeconds[client]--;
    if (g_iAfkReturnSeconds[client] > 0)
    {
        ShowAfkReturnLockHint(client, g_iAfkReturnSeconds[client]);
        return Plugin_Continue;
    }

    // Clear the handle before takeover: bot_player_replace can reset state
    // synchronously during the SDK call. Do not delete the executing timer.
    // At zero, take over immediately without another hint or sound.
    g_hAfkReturnTimer[client] = null;
    g_iAfkReturnSeconds[client] = 0;
    AttemptJoin(client);
    return Plugin_Stop;
}

void ShowAfkReturnLockHint(int client, int seconds)
{
    if (!IsHumanInGame(client))
    {
        return;
    }

    PrintHintText(
        client,
        g_sReturnLockedHint[GetRbsLanguage(client)],
        seconds
    );

    EmitSoundToClient(
        client,
        AFK_RETURN_LOCK_SOUND,
        SOUND_FROM_PLAYER,
        SNDCHAN_STATIC,
        SNDLEVEL_NORMAL,
        SND_NOFLAGS,
        SNDVOL_NORMAL,
        SNDPITCH_NORMAL,
        -1,
        NULL_VECTOR,
        NULL_VECTOR,
        true,
        0.0
    );
}


public Action Command_ManualAfk(int client, int args)
{
    if (!IsHumanInGame(client))
    {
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
    SaveAfkMelee(client);

    int userId = GetClientUserId(client);

    ChangeClientTeam(client, TEAM_SPECTATOR);
    SetHumanAfkState(client, true);
    ResetAfkReturnCountdownState(client);

    int linkedBot = FindBotLinkedToHuman(client);
    if (linkedBot != 0)
    {
        RememberAfkBot(client, linkedBot);
    }

    ClearBotLinksForHuman(userId, client);
    StartManualAfkUnlinkTimer(client);

    EnsureEmptyServerRestoreTimer();

    return Plugin_Handled;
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
    if (!IsHumanInGame(client) || !ShouldPrintAfkChat())
    {
        return;
    }

    PrintToChat(client, g_sDeathJoinReminderMessage[GetRbsLanguage(client)]);

    // If the dead player immediately uses !afk, that team change must not
    // produce a second join reminder right after the death instructions.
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

    PrintToChat(client, g_sSpectatorJoinReminderMessage[GetRbsLanguage(client)]);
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

    if (GetClientTeam(client) != TEAM_SPECTATOR && !L4D_IsPlayerIdle(client))
    {
        if (ShouldPrintAfkChat())
        {
            PrintToChat(client, g_sGoAfkFirstMessage[GetRbsLanguage(client)]);
        }

        return Plugin_Handled;
    }

    char requestedTarget[JOIN_TARGET_LENGTH];
    requestedTarget[0] = '\0';

    if (args > 0)
    {
        GetCmdArgString(requestedTarget, sizeof(requestedTarget));
        StripQuotes(requestedTarget);
        TrimString(requestedTarget);
    }

    // Invalid character text is not a takeover request, so report it
    // immediately without creating or affecting a takeover countdown.
    if (requestedTarget[0] != '\0'
        && SurvivorNameToCharacter(requestedTarget) == -1)
    {
        if (ShouldPrintAfkChat())
        {
            PrintToChat(
                client,
                g_sInvalidCharacterMessage[GetRbsLanguage(client)],
                requestedTarget
            );
        }

        return Plugin_Handled;
    }

    // No existing Survivor bot means there is no takeover to queue. Keep this
    // as an immediate chat result and do not start a misleading countdown.
    if (!HasAvailableBotForClient(client))
    {
        if (ShouldPrintAfkChat())
        {
            PrintToChat(client, g_sNoBotMessage[GetRbsLanguage(client)]);
        }

        return Plugin_Handled;
    }

    StorePendingJoinRequest(client, requestedTarget);
    g_bPendingJoinAfterLock[client] = true;
    StartAfkReturnLockCountdown(client);
    return Plugin_Handled;
}

void ClearPendingJoinRequest(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_bPendingJoinAfterLock[client] = false;
    g_iPendingJoinBotUserId[client] = 0;
    g_sPendingJoinTarget[client][0] = '\0';
}

void StorePendingJoinRequest(int client, const char[] requestedTarget)
{
    g_iPendingJoinBotUserId[client] = 0;
    strcopy(
        g_sPendingJoinTarget[client],
        JOIN_TARGET_LENGTH,
        requestedTarget
    );

    int spectated = FindSpectatedAvailableBot(client);
    if (spectated != 0)
    {
        g_iPendingJoinBotUserId[client] = GetClientUserId(spectated);
    }
}

bool PrepareDefaultPendingJoin(int client)
{
    if (!IsHumanInGame(client) || !HasAvailableBotForClient(client))
    {
        return false;
    }

    StorePendingJoinRequest(client, "");
    g_bPendingJoinAfterLock[client] = true;
    return true;
}

void AttemptJoin(int client)
{
    g_bPendingJoinAfterLock[client] = false;

    // Re-check after the three-second join delay. Never convert an active player
    // to AFK/Spectator as part of !join.
    if (GetClientTeam(client) != TEAM_SPECTATOR && !L4D_IsPlayerIdle(client))
    {
        if (ShouldPrintAfkChat())
        {
            PrintToChat(client, g_sGoAfkFirstMessage[GetRbsLanguage(client)]);
        }

        ClearPendingJoinRequest(client);
        return;
    }

    int spectatedBotUserId = g_iPendingJoinBotUserId[client];
    g_iPendingJoinBotUserId[client] = 0;

    bool attemptedAny = false;
    bool invalidTarget = false;

    if (TryJoinSurvivorInOrder(
        client,
        g_sPendingJoinTarget[client],
        spectatedBotUserId,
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
            PrintToChat(
                client,
                g_sInvalidCharacterMessage[GetRbsLanguage(client)],
                g_sPendingJoinTarget[client]
            );
        }

        ClearPendingJoinRequest(client);
        return;
    }

    if (attemptedAny)
    {
        PrintTakeoverFailedInstructions(client);
    }
    else if (ShouldPrintAfkChat())
    {
        PrintToChat(client, g_sNoBotMessage[GetRbsLanguage(client)]);
    }

    ClearPendingJoinRequest(client);
}

bool TryJoinSurvivorInOrder(
    int client,
    const char[] preferredSurvivor,
    int spectatedBotUserId,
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

    // Next try the Survivor bot the player was spectating when !join was issued.
    int spectated = GetClientOfUserId(spectatedBotUserId);
    if (!IsAvailableSurvivorBotForClient(spectated, client))
    {
        spectated = FindSpectatedAvailableBot(client);
    }

    if (TryJoinCandidate(client, spectated, attemptedAny))
    {
        return true;
    }

    // Then try the player's previous AFK bot, but only while that bot is alive.
    int previous = FindPreviousAfkBot(client);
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
        if (TryJoinCandidate(client, candidates[index], attemptedAny))
        {
            return true;
        }
    }

    return false;
}

bool TryJoinCandidate(int client, int bot, bool &attemptedAny)
{
    if (!IsAvailableSurvivorBotForClient(bot, client))
    {
        return false;
    }

    attemptedAny = true;

    if (TryTakeOverJoinBot(client, bot))
    {
        return true;
    }

    // SetHumanSpec can leave a temporary link when TakeOverBot fails. Clear it
    // before trying the next candidate. The bot is intentionally not blacklisted;
    // if it appears again later in the ordered fallback, another attempt is fine.
    ClearBotLinksForHuman(GetClientUserId(client), client);
    return false;
}

bool TryTakeOverJoinBot(int client, int bot)
{
    char botCharacter[CHARACTER_NAME_LENGTH];
    GetSurvivorCharacterName(bot, botCharacter, sizeof(botCharacter));
    bool botWasAlive = IsPlayerAlive(bot);

    if (!TakeOverExistingBot(client, bot, botWasAlive))
    {
        return false;
    }

    SetHumanAfkState(client, false);

    g_iLastAfkBotUserId[client] = 0;
    ClearPendingJoinRequest(client);

    CreateTimer(AFK_MELEE_RESTORE_DELAY, Timer_RestoreAfkMelee, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);

    if (!botWasAlive && ShouldPrintAfkChat())
    {
        PrintToChat(
            client,
            g_sJoinedDeadMessage[GetRbsLanguage(client)],
            botCharacter
        );
    }

    return true;
}

void PrintTakeoverFailedInstructions(int client)
{
    if (!ShouldPrintAfkChat())
    {
        return;
    }

    PrintToChat(client, g_sTakeoverFailedMessage[GetRbsLanguage(client)]);
}

public void Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));

    if (!IsHumanInGame(player) || !IsSurvivorBot(bot))
    {
        return;
    }

    RememberAfkBot(player, bot);

    /*
     * This event is the authoritative confirmation that L4D2 actually moved
     * the human into its native idle state and linked the Survivor bot.
     * Mark AFK immediately so sb_all_bot_game can protect a lone/fully-idle
     * server. With multiple humans we preserve the native idle association;
     * a lone idle human is converted to a real Spectator just after this event.
     */
    SaveAfkMeleeFromSurvivor(player, bot);
    SetHumanAfkState(player, true);
    ResetAfkReturnCountdownState(player);

    EnsureEmptyServerRestoreTimer();

    /*
     * If this is the only real human in-game, turn native idle into a real
     * Spectator state after the engine has finished player_bot_replace.
     *
     * sb_all_bot_game is already evaluated above through SetHumanAfkState().
     * The delayed spectator conversion releases the Survivor bot from the
     * engine's private idle-player link so a future player can use that bot.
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
    int linkedBot = FindBotLinkedToHuman(client);
    if (linkedBot != 0)
    {
        RememberAfkBot(client, linkedBot);
    }

    int userId = GetClientUserId(client);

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
    StartManualAfkUnlinkTimer(client);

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
     * User/native takeover requests are routed through the on-demand countdown.
     * Reaching bot_player_replace means the queued/native return completed, so
     * cancel any stale countdown/request state immediately.
     */
    ResetAfkReturnCountdownState(player);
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

    // One death-specific reminder. It also suppresses the Spectator-entry
    // reminder for 30 seconds in case the player immediately uses !afk.
    PrintDeathJoinReminder(client);

    if (g_bHumanAfk[client] || g_bLastActiveSurvivorDeathOverride)
    {
        return;
    }

    // This pre hook runs in the dying player's death frame. If there is no
    // other alive, non-AFK human Survivor, enable all-bot play immediately so
    // the game cannot end the bot-supported round just because the last active
    // human died.
    if (!HasOtherAliveActiveHumanSurvivor(client))
    {
        g_bLastActiveSurvivorDeathOverride = true;
        SetAllBotGame(true);
    }
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    // The last-survivor-death protection is round-scoped. Clear only that
    // latch, then immediately apply the real current AFK state. Do not force an
    // artificial sb_all_bot_game 0 -> 1 transition on an empty/AFK room.
    g_bLastActiveSurvivorDeathOverride = false;
    UpdateAllBotGameForAfkState();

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

bool TakeOverExistingBot(int client, int bot, bool botWasAlive)
{
    if (!IsHumanInGame(client)
        || (GetClientTeam(client) != TEAM_SPECTATOR && !L4D_IsPlayerIdle(client))
        || !IsSurvivorBot(bot)
        || IsBotReservedForOtherHuman(bot, client))
    {
        return false;
    }

    SDKCall(g_hSetHumanSpec, bot, client);
    g_bExecutingQueuedTakeover[client] = true;
    bool taken = SDKCall(g_hTakeOverBot, client, true);
    g_bExecutingQueuedTakeover[client] = false;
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

int GetRbsLanguage(int client)
{
    int language = GetClientLanguage(client);

    char code[16];
    char languageName[64];
    GetLanguageInfo(language, code, sizeof(code), languageName, sizeof(languageName));

    if (StrEqual(code, "es", false)
        || StrEqual(code, "las", false)
        || StrContains(code, "es", false) == 0)
    {
        return RbsLanguage_Spanish;
    }

    if (StrEqual(code, "bp", false)
        || StrEqual(code, "pt", false)
        || StrContains(code, "pt", false) == 0)
    {
        return RbsLanguage_Portuguese;
    }

    return RbsLanguage_English;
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

bool HasActiveHumanPlayer()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsHumanInGame(client) && !g_bHumanAfk[client])
        {
            return true;
        }
    }

    return false;
}

bool HasOtherAliveActiveHumanSurvivor(int excludedClient)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (client == excludedClient
            || !IsHumanInGame(client)
            || g_bHumanAfk[client]
            || GetClientTeam(client) != TEAM_SURVIVOR
            || !IsPlayerAlive(client))
        {
            continue;
        }

        return true;
    }

    return false;
}

void SetHumanAfkState(int client, bool afk)
{
    if (client < 1 || client > MaxClients || !IsConnectedHuman(client))
    {
        return;
    }

    g_bHumanAfk[client] = afk;
    UpdateAllBotGameForAfkState();
}

void UpdateAllBotGameForAfkState()
{
    // Empty-room state is owned only by the repeating heartbeat. Never turn
    // sb_all_bot_game on or off from an AFK/round refresh when there is no
    // real human actually in-game.
    if (CountRealHumansInGame() <= 0)
    {
        return;
    }

    // Once the last alive active human Survivor dies, keep all-bot play on for
    // the rest of that round. The real-human requirement above still applies.
    if (g_bLastActiveSurvivorDeathOverride)
    {
        SetAllBotGame(true);
        return;
    }

    // Manual AFK aliases and native/automatic idle ultimately update
    // g_bHumanAfk. If at least one real human is still active, disable
    // all-bot play; if every real human in-game is AFK/idle, enable it.
    SetAllBotGame(!HasActiveHumanPlayer());
}

void QueueAllBotGameRefresh()
{
    CreateTimer(
        0.1,
        Timer_UpdateAllBotGameForAfkState,
        _,
        TIMER_FLAG_NO_MAPCHANGE
    );
}

public Action Timer_UpdateAllBotGameForAfkState(Handle timer, any data)
{
    UpdateAllBotGameForAfkState();
    return Plugin_Stop;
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
    // started/stopped based on player count. The callback decides whether there
    // is any empty-server recovery work to do.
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

    // The heartbeat always exists. While any real human is connected it does
    // absolutely nothing.
    if (HasAnyRealClientNow())
    {
        return Plugin_Continue;
    }

    // Empty-server recovery is armed only by sb_all_bot_game=1. For example,
    // the last-human disconnect explicitly sets it to 1. After final
    // hibernation recovery sets it back to 0, this timer simply keeps running
    // quietly and does nothing.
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

void SetAllBotGameForEmptyRecovery()
{
    if (!g_bHadAllBotGame || g_hAllBotGame == null)
    {
        return;
    }

    if (!g_hAllBotGame.BoolValue)
    {
        g_hAllBotGame.SetBool(true, true, false);
    }
}

void SetAllBotGame(bool enabled)
{
    if (!g_bHadAllBotGame || g_hAllBotGame == null)
    {
        return;
    }

    // Global safety rule: sb_all_bot_game may become 1 only while at least one
    // real human is actually in-game. Empty-room heartbeat is still allowed to
    // turn it off after its staged recovery sequence.
    if (enabled && CountRealHumansInGame() <= 0)
    {
        return;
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

    ResetAfkReturnCountdownState(client);
    g_bManualAfkUnlinkTimerActive[client] = false;
    g_fManualAfkUnlinkUntil[client] = 0.0;
    ClearSavedAfkMelee(client);
    g_iLastAfkBotUserId[client] = 0;
    g_iPendingJoinBotUserId[client] = 0;
    g_bPendingJoinAfterLock[client] = false;
    g_bExecutingQueuedTakeover[client] = false;
    g_sPendingJoinTarget[client][0] = '\0';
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

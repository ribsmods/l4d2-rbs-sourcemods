#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS VOTE - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. Write plugin activity to logs/l4d2_rbs_vote.log.
 * 6. Keep player-facing text localized in English, Spanish and Portuguese.
 * 7. Read each client's current SourceMod language whenever a localized message is sent.
 * 8. Use the established RBS chat colors: {teamcolor} for connected player names, \x05 for green, \x04 for yellow and \x01 for default.
 * 9. Use l4d2_rbs_pdata as the source for membership, rank and points.
 * 10. Remove the native vote creation cooldown while the plugin is loaded and restore its original value when unloaded.
 * 11. Inactive/AFK players may never call native or RBS SourceMod votes, regardless of membership.
 * 12. When no confirmed group member is connected, any active player may call native or RBS SourceMod votes.
 * 13. When at least one group member is connected, active non-members may not call native or RBS SourceMod votes.
 * 14. While any group member is connected, only the highest-ranked active member may call native or RBS SourceMod votes.
 * 15. Resolve equal ranks by higher points, then lower client index.
 * 16. Treat an unavailable rank as ineligible to control votes.
 * 17. Never interfere with yes/no vote casting; restrict only the callvote command.
 * 18. Log every blocked vote with caller, target and present-member context.
 */

// Version 1.04 - Integrate RBS-controlled SourceMod votes for tickrate, lobby return and direct map changes.
// Version 1.03 - Keep vote control active while any member is present and require the highest-ranked active member.
// Version 1.02 - Add separate no-member, inactive-member-only and active-member vote-calling rules.
// Version 1.01 - Activate vote control only while at least one confirmed group member is active.
// Version 1.00 - Convert l4d2_rank_vote to l4d2_rbs_vote and use l4d2_rbs_pdata.

#include <sourcemod>
#include <sdktools>
#include <l4d2_rbs_pdata>
#include <multicolors>

#define PLUGIN_VERSION "1.05"
#define BUZZER_SOUND "buttons/button10.wav"
#define RBS_VOTE_LOG_FILE "logs/l4d2_rbs_vote.log"
#define RBS_CUSTOM_VOTE_DURATION 20
#define RBS_VOTE_ACTION_DELAY 1.0
#define RBS_TICKRATE_RELOAD_DELAY 2.0
#define RBS_TICKRATE_MIN 30
#define RBS_TICKRATE_MAX 100

#define RBS_VOTE_LANG_EN 0
#define RBS_VOTE_LANG_ES 1
#define RBS_VOTE_LANG_PTBR 2

#define CHAT_PREFIX "\x05[RBS VOTE]\x01"

public Plugin myinfo =
{
    name = "l4d2_rbs_vote",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

ConVar g_hVoteCreationTimer = null;
int g_iOriginalVoteCreationTimer;
char g_sRbsVoteLogPath[PLATFORM_MAX_PATH];

enum RbsCustomVoteType
{
    RbsCustomVote_None = 0,
    RbsCustomVote_Tickrate,
    RbsCustomVote_Lobby,
    RbsCustomVote_Map
};

RbsCustomVoteType g_eCustomVoteType = RbsCustomVote_None;
int g_iPendingTickrate;
char g_sPendingMap[PLATFORM_MAX_PATH];


public void OnPluginStart()
{
    EngineVersion game = GetEngineVersion();

    if (game != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    g_hVoteCreationTimer = FindConVar("sv_vote_creation_timer");

    if (g_hVoteCreationTimer == null)
    {
        SetFailState("Could not find sv_vote_creation_timer.");
    }

    g_iOriginalVoteCreationTimer = g_hVoteCreationTimer.IntValue;
    g_hVoteCreationTimer.AddChangeHook(ConVarChanged_VoteCreationTimer);
    RemoveNativeVoteCooldown();

    BuildPath(Path_SM, g_sRbsVoteLogPath, sizeof(g_sRbsVoteLogPath), RBS_VOTE_LOG_FILE);
    RbsVoteLog("Plugin loaded: version=\"%s\" dedicated_vote_log=\"%s\".", PLUGIN_VERSION, RBS_VOTE_LOG_FILE);

    AddCommandListener(Command_CallVote, "callvote");
    RegisterRbsVoteCommands();
}

public void OnPluginEnd()
{
    ResetCustomVoteState();

    if (g_hVoteCreationTimer != null)
    {
        g_hVoteCreationTimer.RemoveChangeHook(ConVarChanged_VoteCreationTimer);
        g_hVoteCreationTimer.IntValue = g_iOriginalVoteCreationTimer;
    }
}

public void OnConfigsExecuted()
{
    RemoveNativeVoteCooldown();
}

public void OnMapStart()
{
    ResetCustomVoteState();
    RemoveNativeVoteCooldown();
    PrecacheSound(BUZZER_SOUND, true);
}

public void ConVarChanged_VoteCreationTimer(ConVar convar, const char[] oldValue, const char[] newValue)
{
    RemoveNativeVoteCooldown();
}

void RemoveNativeVoteCooldown()
{
    if (g_hVoteCreationTimer != null && g_hVoteCreationTimer.IntValue != 0)
    {
        g_hVoteCreationTimer.IntValue = 0;
    }
}

public Action Command_CallVote(int client, const char[] command, int argc)
{
    if (!IsValidHumanClient(client))
    {
        return Plugin_Handled;
    }

    if (argc < 1)
    {
        return Plugin_Continue;
    }

    char issue[64];
    char voteArgument[128];

    GetCmdArg(1, issue, sizeof(issue));
    voteArgument[0] = '\0';

    if (argc >= 2)
    {
        GetCmdArg(2, voteArgument, sizeof(voteArgument));
        StripQuotes(voteArgument);
        TrimString(voteArgument);
    }

    if (!CanClientStartRbsVote(client, issue, voteArgument, true))
    {
        return Plugin_Handled;
    }

    return Plugin_Continue;
}

void RegisterRbsVoteCommands()
{
    /*
     * Hook an existing command when another plugin already owns the name;
     * otherwise create it. This lets l4d2_rbs_vote replace the standalone
     * tickrate/lobby command behavior without requiring load-order tricks.
     */
    if (CommandExists("sm_tickrate"))
    {
        AddCommandListener(Command_TickrateVoteListener, "sm_tickrate");
    }
    else
    {
        RegConsoleCmd("sm_tickrate", Command_TickrateVote, "Start an RBS vote to change server tickrate.");
    RegConsoleCmd("sm_tick", Command_TickrateVote);
    }

    if (CommandExists("sm_lobby"))
    {
        AddCommandListener(Command_LobbyVoteListener, "sm_lobby");
    }
    else
    {
        RegConsoleCmd("sm_lobby", Command_LobbyVote, "Start an RBS vote to return players to the lobby.");
    }

    /*
     * sm_map normally belongs to SourceMod's basecommands plugin. If it already
     * exists, intercept it before the normal admin map command executes. If it
     * does not exist, create it ourselves.
     */
    if (CommandExists("sm_map"))
    {
        AddCommandListener(Command_MapVoteListener, "sm_map");
    }
    else
    {
        RegConsoleCmd("sm_map", Command_MapVote, "Start an RBS vote to change directly to a map.");
    }
}

public Action Command_TickrateVoteListener(int client, const char[] command, int argc)
{
    if (!StrEqual(command, "sm_tickrate", false))
    {
        return Plugin_Continue;
    }

    if (client == 0)
    {
        return Plugin_Continue;
    }

    return Command_TickrateVote(client, argc);
}

public Action Command_LobbyVoteListener(int client, const char[] command, int argc)
{
    if (!StrEqual(command, "sm_lobby", false))
    {
        return Plugin_Continue;
    }

    if (client == 0)
    {
        return Plugin_Continue;
    }

    return Command_LobbyVote(client, argc);
}

public Action Command_MapVoteListener(int client, const char[] command, int argc)
{
    if (!StrEqual(command, "sm_map", false))
    {
        return Plugin_Continue;
    }

    if (client == 0)
    {
        // Keep server-console sm_map behavior available to basecommands.
        return Plugin_Continue;
    }

    return HandleMapVoteCommand(client, argc);
}

public Action Command_MapVote(int client, int argc)
{
    if (client == 0)
    {
        return Plugin_Continue;
    }

    return HandleMapVoteCommand(client, argc);
}

public Action Command_LobbyVote(int client, int argc)
{
    if (!IsValidHumanClient(client))
    {
        return Plugin_Handled;
    }

    if (argc != 0)
    {
        PrintLocalizedCommandUsage(client, RbsCustomVote_Lobby);
        return Plugin_Handled;
    }

    if (!CanBeginCustomVote(client, "ReturnToLobby", ""))
    {
        return Plugin_Handled;
    }

    StartCustomVote(client, RbsCustomVote_Lobby);
    return Plugin_Handled;
}

public Action Command_TickrateVote(int client, int argc)
{
    if (!IsValidHumanClient(client))
    {
        return Plugin_Handled;
    }

    if (argc != 1)
    {
        PrintLocalizedCommandUsage(client, RbsCustomVote_Tickrate);
        return Plugin_Handled;
    }

    if (GetCommandFlags("sv_tickrate") == INVALID_FCVAR_FLAGS)
    {
        PrintLocalizedTickrateUnavailable(client);
        return Plugin_Handled;
    }

    char argument[16];
    GetCmdArg(1, argument, sizeof(argument));
    TrimString(argument);

    int requestedTickrate;
    int consumed = StringToIntEx(argument, requestedTickrate);

    if (consumed == 0
        || consumed != strlen(argument)
        || requestedTickrate < RBS_TICKRATE_MIN
        || requestedTickrate > RBS_TICKRATE_MAX)
    {
        PrintLocalizedTickrateRange(client);
        return Plugin_Handled;
    }

    char voteArgument[16];
    IntToString(requestedTickrate, voteArgument, sizeof(voteArgument));

    if (!CanBeginCustomVote(client, "Tickrate", voteArgument))
    {
        return Plugin_Handled;
    }

    g_iPendingTickrate = requestedTickrate;
    StartCustomVote(client, RbsCustomVote_Tickrate);
    return Plugin_Handled;
}

Action HandleMapVoteCommand(int client, int argc)
{
    if (!IsValidHumanClient(client))
    {
        return Plugin_Handled;
    }

    if (argc != 1)
    {
        PrintLocalizedCommandUsage(client, RbsCustomVote_Map);
        return Plugin_Handled;
    }

    char mapName[PLATFORM_MAX_PATH];
    GetCmdArg(1, mapName, sizeof(mapName));
    StripQuotes(mapName);
    TrimString(mapName);

    if (mapName[0] == '\0')
    {
        PrintLocalizedCommandUsage(client, RbsCustomVote_Map);
        return Plugin_Handled;
    }

    /*
     * Intentionally do not call IsMapValid()/FindMap(). The requested map name
     * is passed directly to ForceChangeLevel() if the vote succeeds.
     */
    if (!CanBeginCustomVote(client, "ChangeMap", mapName))
    {
        return Plugin_Handled;
    }

    strcopy(g_sPendingMap, sizeof(g_sPendingMap), mapName);
    StartCustomVote(client, RbsCustomVote_Map);
    return Plugin_Handled;
}

bool CanBeginCustomVote(int client, const char[] issue, const char[] voteArgument)
{
    if (IsAnyRbsOrNativeVoteInProgress())
    {
        PrintLocalizedVoteInProgress(client);
        return false;
    }

    return CanClientStartRbsVote(client, issue, voteArgument, true);
}

bool CanClientStartRbsVote(int client, const char[] issue, const char[] voteArgument, bool announceAllowed)
{
    if (!IsValidHumanClient(client))
    {
        return false;
    }

    // AFK/inactive players may never call votes, even when no member is connected.
    if (!IsActivePlayer(client))
    {
        AnnounceBlockedIdleCaller(client, issue, voteArgument);
        PlayBuzzer();
        LogBlockedVoteDetails(client, 0, issue, voteArgument, VoteBlock_IdleCaller);
        return false;
    }

    // With no connected member, any active player may call votes normally.
    if (!IsAnyGroupMemberPresent())
    {
        return true;
    }

    // Once any member is present, active non-members cannot call votes.
    if (!RBSPData_IsMember(client))
    {
        AnnounceBlockedNonMember(client, issue, voteArgument);
        PlayBuzzer();
        LogBlockedVoteDetails(client, 0, issue, voteArgument, VoteBlock_NonMember);
        return false;
    }

    int callerRank = RBSPData_GetRank(client);

    if (callerRank == RBS_PDATA_RANK_UNAVAILABLE)
    {
        AnnounceRankUnavailable(client, issue, voteArgument);
        PlayBuzzer();
        LogBlockedVoteDetails(client, 0, issue, voteArgument, VoteBlock_RankUnavailable);
        return false;
    }

    // AFK members remain present for control purposes, but only active members
    // compete for leadership. If every member is AFK, nobody can call a vote.
    int leader = GetHighestActiveRankedGroupMember();

    if (leader == 0)
    {
        AnnounceNoRankedLeader(client, issue, voteArgument);
        PlayBuzzer();
        LogBlockedVoteDetails(client, 0, issue, voteArgument, VoteBlock_NoRankedLeader);
        return false;
    }

    if (leader != client)
    {
        AnnounceBlockedByHigherRank(client, leader, issue, voteArgument);
        PlayBuzzer();
        LogBlockedVoteDetails(client, leader, issue, voteArgument, VoteBlock_HigherRank);
        return false;
    }

    if (announceAllowed)
    {
        AnnounceAllowedVote(client, issue);
    }

    return true;
}

bool IsAnyRbsOrNativeVoteInProgress()
{
    if (g_eCustomVoteType != RbsCustomVote_None || IsVoteInProgress())
    {
        return true;
    }

    int voteController = FindEntityByClassname(-1, "vote_controller");

    if (voteController > MaxClients
        && IsValidEntity(voteController)
        && HasEntProp(voteController, Prop_Send, "m_activeIssueIndex"))
    {
        return GetEntProp(voteController, Prop_Send, "m_activeIssueIndex") != -1;
    }

    return false;
}

void StartCustomVote(int client, RbsCustomVoteType type)
{
    int voters[MAXPLAYERS + 1];
    int voterCount;

    for (int i = 1; i <= MaxClients; i++)
    {
        if (!IsValidHumanClient(i))
        {
            continue;
        }

        voters[voterCount++] = i;
    }

    if (voterCount == 0)
    {
        PrintLocalizedNoVoters(client);
        ResetCustomVoteState();
        return;
    }

    Menu vote = new Menu(CustomVoteMenuHandler, MENU_ACTIONS_ALL);
    vote.VoteResultCallback = CustomVoteResultHandler;

    switch (type)
    {
        case RbsCustomVote_Tickrate:
        {
            vote.SetTitle(
                "Tickrate: %d? / ¿Tickrate %d? / Tickrate %d?",
                g_iPendingTickrate,
                g_iPendingTickrate,
                g_iPendingTickrate
            );
        }
        case RbsCustomVote_Lobby:
        {
            vote.SetTitle("Return to lobby? / ¿Volver al lobby? / Voltar ao lobby?");
        }
        case RbsCustomVote_Map:
        {
            vote.SetTitle("Map / Mapa: %s?", g_sPendingMap);
        }
        default:
        {
            delete vote;
            ResetCustomVoteState();
            return;
        }
    }

    vote.AddItem("yes", "Yes / Sí / Sim");
    vote.AddItem("no", "No / No / Não");
    vote.ExitButton = false;

    g_eCustomVoteType = type;

    if (!vote.DisplayVote(voters, voterCount, RBS_CUSTOM_VOTE_DURATION, VOTEFLAG_NO_REVOTES))
    {
        delete vote;
        ResetCustomVoteState();
        PrintLocalizedVoteStartFailed(client);
        return;
    }

    AnnounceCustomVoteStarted(client, type);
    LogCustomVoteStarted(client, type);
}

public int CustomVoteMenuHandler(Menu menu, MenuAction action, int param1, int param2)
{
    if (action == MenuAction_VoteCancel)
    {
        RbsCustomVoteType type = g_eCustomVoteType;
        ResetCustomVoteState();

        AnnounceCustomVoteCancelled(type);
        char typeName[16];
        GetCustomVoteTypeLogName(type, typeName, sizeof(typeName));

        RbsVoteLog("RBS SourceMod vote cancelled: type=\"%s\" reason=%d.",
                   typeName, param1);
    }
    else if (action == MenuAction_End)
    {
        delete menu;
    }

    return 0;
}

public void CustomVoteResultHandler(
    Menu menu,
    int numVotes,
    int numClients,
    const int[][] clientInfo,
    int numItems,
    const int[][] itemInfo)
{
    int yesVotes;
    int noVotes;

    for (int i = 0; i < numItems; i++)
    {
        char item[16];
        menu.GetItem(itemInfo[i][VOTEINFO_ITEM_INDEX], item, sizeof(item));

        if (StrEqual(item, "yes", false))
        {
            yesVotes = itemInfo[i][VOTEINFO_ITEM_VOTES];
        }
        else if (StrEqual(item, "no", false))
        {
            noVotes = itemInfo[i][VOTEINFO_ITEM_VOTES];
        }
    }

    RbsCustomVoteType type = g_eCustomVoteType;
    int tickrate = g_iPendingTickrate;
    char mapName[PLATFORM_MAX_PATH];
    strcopy(mapName, sizeof(mapName), g_sPendingMap);

    int eligibleClients;
    for (int i = 0; i < numClients; i++)
    {
        if (clientInfo[i][VOTEINFO_CLIENT_INDEX] > 0)
        {
            eligibleClients++;
        }
    }

    char typeName[16];
    GetCustomVoteTypeLogName(type, typeName, sizeof(typeName));

    bool passed = yesVotes > noVotes;
    ResetCustomVoteState();

    if (!passed)
    {
        AnnounceCustomVoteResult(type, false, yesVotes, noVotes, tickrate, mapName);
        RbsVoteLog(
            "RBS SourceMod vote failed: type=\"%s\" yes=%d no=%d votes=%d eligible=%d.",
            typeName,
            yesVotes,
            noVotes,
            numVotes,
            eligibleClients
        );
        return;
    }

    AnnounceCustomVoteResult(type, true, yesVotes, noVotes, tickrate, mapName);
    RbsVoteLog(
        "RBS SourceMod vote passed: type=\"%s\" yes=%d no=%d votes=%d eligible=%d tickrate=%d map=\"%s\".",
        typeName,
        yesVotes,
        noVotes,
        numVotes,
        eligibleClients,
        tickrate,
        mapName
    );

    switch (type)
    {
        case RbsCustomVote_Tickrate:
        {
            ExecuteTickrateVoteResult(tickrate);
        }
        case RbsCustomVote_Lobby:
        {
            CreateTimer(RBS_VOTE_ACTION_DELAY, Timer_ReturnToLobby, _, TIMER_FLAG_NO_MAPCHANGE);
        }
        case RbsCustomVote_Map:
        {
            DataPack pack = new DataPack();
            pack.WriteString(mapName);

            CreateTimer(
                RBS_VOTE_ACTION_DELAY,
                Timer_ChangeMap,
                pack,
                TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE
            );
        }
    }
}

void ExecuteTickrateVoteResult(int tickrate)
{
    char currentMap[PLATFORM_MAX_PATH];

    if (GetCurrentMap(currentMap, sizeof(currentMap)) <= 0)
    {
        RbsVoteLog("Tickrate vote passed but current map could not be identified; tickrate=%d.", tickrate);
        PrintLocalizedActionFailureAll(RbsCustomVote_Tickrate);
        return;
    }

    ServerCommand("sv_tickrate %d", tickrate);
    ServerExecute();

    DataPack pack = new DataPack();
    pack.WriteString(currentMap);

    CreateTimer(
        RBS_TICKRATE_RELOAD_DELAY,
        Timer_ReloadMapAfterTickrate,
        pack,
        TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE
    );
}

public Action Timer_ReloadMapAfterTickrate(Handle timer, DataPack pack)
{
    pack.Reset();

    char mapName[PLATFORM_MAX_PATH];
    pack.ReadString(mapName, sizeof(mapName));

    ForceChangeLevel(mapName, "RBS tickrate vote passed");
    return Plugin_Stop;
}

public Action Timer_ChangeMap(Handle timer, DataPack pack)
{
    pack.Reset();

    char mapName[PLATFORM_MAX_PATH];
    pack.ReadString(mapName, sizeof(mapName));

    // Deliberately no map validation: let the engine attempt the requested map.
    ForceChangeLevel(mapName, "RBS map vote passed");
    return Plugin_Stop;
}

public Action Timer_ReturnToLobby(Handle timer)
{
    UserMsg messageId = GetUserMessageId("DisconnectToLobby");

    if (messageId == INVALID_MESSAGE_ID)
    {
        RbsVoteLog("Return-to-lobby vote passed but DisconnectToLobby usermessage was unavailable.");
        PrintLocalizedActionFailureAll(RbsCustomVote_Lobby);
        return Plugin_Stop;
    }

    Handle message = StartMessageAll("DisconnectToLobby", USERMSG_RELIABLE);

    if (message == null)
    {
        RbsVoteLog("Return-to-lobby vote passed but DisconnectToLobby usermessage could not be started.");
        PrintLocalizedActionFailureAll(RbsCustomVote_Lobby);
        return Plugin_Stop;
    }

    EndMessage();
    RbsVoteLog("Return-to-lobby action dispatched with DisconnectToLobby usermessage.");
    return Plugin_Stop;
}

void ResetCustomVoteState()
{
    g_eCustomVoteType = RbsCustomVote_None;
    g_iPendingTickrate = 0;
    g_sPendingMap[0] = '\0';
}


bool IsAnyGroupMemberPresent()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsValidHumanClient(client) && RBSPData_IsMember(client))
        {
            return true;
        }
    }

    return false;
}

int GetHighestActiveRankedGroupMember()
{
    int leader = 0;
    int leaderRank = RBS_PDATA_RANK_UNAVAILABLE;
    int leaderPoints = RBS_PDATA_POINTS_UNAVAILABLE;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsValidHumanClient(client))
        {
            continue;
        }

        if (!RBSPData_IsMember(client) || !IsActivePlayer(client))
        {
            continue;
        }

        int rank = RBSPData_GetRank(client);

        if (rank == RBS_PDATA_RANK_UNAVAILABLE)
        {
            continue;
        }

        int points = RBSPData_GetPoints(client);

        if (leader == 0
            || rank < leaderRank
            || (rank == leaderRank && points > leaderPoints)
            || (rank == leaderRank && points == leaderPoints && client < leader))
        {
            leader = client;
            leaderRank = rank;
            leaderPoints = points;
        }
    }

    return leader;
}

bool IsActivePlayer(int client)
{
    if (!IsValidHumanClient(client)) return false;

    int team = GetClientTeam(client);

    // L4D2 idle players are usually moved to spectators while their survivor bot stays in play.
    // Only Survivor/Infected players count as active vote leaders.
    return team == 2 || team == 3;
}

enum VoteBlockReason
{
    VoteBlock_NonMember = 0,
    VoteBlock_IdleCaller,
    VoteBlock_RankUnavailable,
    VoteBlock_NoRankedLeader,
    VoteBlock_HigherRank
};

void LogBlockedVoteDetails(int caller, int leader, const char[] issue, const char[] voteArgument, VoteBlockReason reason)
{
    char callerSteamId[64];
    char callerIp[64];
    char callerLanguage[8];
    char callerRank[64];
    char callerMember[4];
    char callerActive[4];
    char reasonName[64];
    char argument[128];

    GetClientSteamIdForLog(caller, callerSteamId, sizeof(callerSteamId));
    GetClientIpForLog(caller, callerIp, sizeof(callerIp));
    GetClientLanguageForLog(caller, callerLanguage, sizeof(callerLanguage));
    GetClientRankForLog(caller, callerRank, sizeof(callerRank));
    GetBoolForLog(RBSPData_IsMember(caller), callerMember, sizeof(callerMember));
    GetBoolForLog(IsActivePlayer(caller), callerActive, sizeof(callerActive));
    GetVoteBlockReasonForLog(reason, reasonName, sizeof(reasonName));

    if (voteArgument[0] == '\0')
    {
        strcopy(argument, sizeof(argument), "<none>");
    }
    else
    {
        strcopy(argument, sizeof(argument), voteArgument);
    }

    int target = 0;

    if (StrEqual(issue, "Kick", false))
    {
        target = ResolveKickVoteTarget(voteArgument);
    }

    RbsVoteLog(
        "Blocked vote: caller=\"%L\" steamid=\"%s\" ip=\"%s\" language=\"%s\" group_member=%s active=%s rank=%s issue=\"%s\" argument=\"%s\" reason=\"%s\".",
        caller,
        callerSteamId,
        callerIp,
        callerLanguage,
        callerMember,
        callerActive,
        callerRank,
        issue,
        argument,
        reasonName
    );

    if (StrEqual(issue, "Kick", false))
    {
        if (target > 0)
        {
            LogVoteKickTargetDetails(target, issue);
        }
        else
        {
            RbsVoteLog(
                "Blocked kick target could not be resolved: caller=\"%L\" raw_argument=\"%s\".",
                caller,
                argument
            );
        }
    }

    LogPresentGroupMembers(leader, issue);
}

void LogVoteKickTargetDetails(int target, const char[] issue)
{
    char steamId[64];
    char ip[64];
    char language[8];
    char rank[64];
    char member[4];
    char active[4];

    GetClientSteamIdForLog(target, steamId, sizeof(steamId));
    GetClientIpForLog(target, ip, sizeof(ip));
    GetClientLanguageForLog(target, language, sizeof(language));
    GetClientRankForLog(target, rank, sizeof(rank));
    GetBoolForLog(RBSPData_IsMember(target), member, sizeof(member));
    GetBoolForLog(IsActivePlayer(target), active, sizeof(active));

    RbsVoteLog(
        "Blocked vote target: issue=\"%s\" target=\"%L\" steamid=\"%s\" ip=\"%s\" language=\"%s\" group_member=%s active=%s rank=%s.",
        issue,
        target,
        steamId,
        ip,
        language,
        member,
        active,
        rank
    );
}

void LogPresentGroupMembers(int leader, const char[] issue)
{
    int topActiveMember = leader;

    if (topActiveMember == 0)
    {
        topActiveMember = GetHighestActiveRankedGroupMember();
    }

    for (int member = 1; member <= MaxClients; member++)
    {
        if (!IsValidHumanClient(member)) continue;
        if (!RBSPData_IsMember(member)) continue;

        char steamId[64];
        char ip[64];
        char language[8];
        char rank[64];
        char active[4];
        char topLeader[4];

        GetClientSteamIdForLog(member, steamId, sizeof(steamId));
        GetClientIpForLog(member, ip, sizeof(ip));
        GetClientLanguageForLog(member, language, sizeof(language));
        GetClientRankForLog(member, rank, sizeof(rank));
        GetBoolForLog(IsActivePlayer(member), active, sizeof(active));
        GetBoolForLog(member == topActiveMember, topLeader, sizeof(topLeader));

        RbsVoteLog(
            "Group member present during blocked vote: issue=\"%s\" member=\"%L\" steamid=\"%s\" ip=\"%s\" language=\"%s\" active=%s top_active_ranked_member=%s rank=%s.",
            issue,
            member,
            steamId,
            ip,
            language,
            active,
            topLeader,
            rank
        );
    }
}

void GetClientSteamIdForLog(int client, char[] buffer, int maxlen)
{
    if (!IsValidHumanClient(client)
        || !GetClientAuthId(client, AuthId_Steam2, buffer, maxlen, true))
    {
        strcopy(buffer, maxlen, "UNKNOWN");
    }
}

void GetClientIpForLog(int client, char[] buffer, int maxlen)
{
    if (!IsValidHumanClient(client)
        || !GetClientIP(client, buffer, maxlen, true))
    {
        strcopy(buffer, maxlen, "UNKNOWN");
    }
}

void GetClientLanguageForLog(int client, char[] buffer, int maxlen)
{
    if (!IsValidHumanClient(client))
    {
        strcopy(buffer, maxlen, "UNKNOWN");
        return;
    }

    int language = GetClientLanguage(client);
    char code[8];
    char languageName[64];
    GetLanguageInfo(language, code, sizeof(code), languageName, sizeof(languageName));

    if (StrEqual(code, "pt", false)
        || StrEqual(code, "bp", false)
        || StrEqual(code, "pt-BR", false))
    {
        strcopy(buffer, maxlen, "ptbr");
        return;
    }

    if (code[0] == '\0')
    {
        strcopy(buffer, maxlen, "UNKNOWN");
        return;
    }

    strcopy(buffer, maxlen, code);
}

void GetClientRankForLog(int client, char[] buffer, int maxlen)
{
    if (!IsValidHumanClient(client))
    {
        strcopy(buffer, maxlen, "unavailable");
        return;
    }

    int rank = RBSPData_GetRank(client);

    if (rank == RBS_PDATA_RANK_UNAVAILABLE)
    {
        strcopy(buffer, maxlen, "unavailable");
        return;
    }

    int points = RBSPData_GetPoints(client);

    if (points == RBS_PDATA_POINTS_UNAVAILABLE)
    {
        Format(buffer, maxlen, "#%d (points unavailable)", rank);
        return;
    }

    Format(buffer, maxlen, "#%d (%d points)", rank, points);
}

void GetBoolForLog(bool value, char[] buffer, int maxlen)
{
    if (value)
    {
        strcopy(buffer, maxlen, "yes");
    }
    else
    {
        strcopy(buffer, maxlen, "no");
    }
}

void GetVoteBlockReasonForLog(VoteBlockReason reason, char[] buffer, int maxlen)
{
    switch (reason)
    {
        case VoteBlock_NonMember: strcopy(buffer, maxlen, "non_member_while_any_group_member_present");
        case VoteBlock_IdleCaller: strcopy(buffer, maxlen, "caller_inactive");
        case VoteBlock_RankUnavailable: strcopy(buffer, maxlen, "caller_rank_unavailable");
        case VoteBlock_NoRankedLeader: strcopy(buffer, maxlen, "no_active_ranked_group_member_available");
        case VoteBlock_HigherRank: strcopy(buffer, maxlen, "higher_ranked_active_group_member_controls_votes");
        default: strcopy(buffer, maxlen, "unknown");
    }
}

void RbsVoteLog(const char[] message, any ...)
{
    char formatted[2048];
    VFormat(formatted, sizeof(formatted), message, 2);

    if (g_sRbsVoteLogPath[0] == '\0')
    {
        BuildPath(Path_SM, g_sRbsVoteLogPath, sizeof(g_sRbsVoteLogPath), RBS_VOTE_LOG_FILE);
    }

    LogToFileEx(g_sRbsVoteLogPath, "%s", formatted);
}

void AnnounceBlockedNonMember(int caller, const char[] issue, const char[] voteArgument)
{
    BroadcastBlockedVote(caller, 0, issue, voteArgument, VoteBlock_NonMember);
    PrintLocalizedBlockHint(caller, 0, VoteBlock_NonMember);
}

void AnnounceBlockedIdleCaller(int caller, const char[] issue, const char[] voteArgument)
{
    BroadcastBlockedVote(caller, 0, issue, voteArgument, VoteBlock_IdleCaller);
    PrintLocalizedBlockHint(caller, 0, VoteBlock_IdleCaller);
}

void AnnounceRankUnavailable(int caller, const char[] issue, const char[] voteArgument)
{
    BroadcastBlockedVote(caller, 0, issue, voteArgument, VoteBlock_RankUnavailable);
    PrintLocalizedBlockHint(caller, 0, VoteBlock_RankUnavailable);
}

void AnnounceNoRankedLeader(int caller, const char[] issue, const char[] voteArgument)
{
    BroadcastBlockedVote(caller, 0, issue, voteArgument, VoteBlock_NoRankedLeader);
    PrintLocalizedBlockHint(caller, 0, VoteBlock_NoRankedLeader);
}

void AnnounceBlockedByHigherRank(int caller, int leader, const char[] issue, const char[] voteArgument)
{
    BroadcastBlockedVote(caller, leader, issue, voteArgument, VoteBlock_HigherRank);
    PrintLocalizedBlockHint(caller, leader, VoteBlock_HigherRank);
}

void BroadcastBlockedVote(int caller, int leader, const char[] issue, const char[] voteArgument, VoteBlockReason reason)
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient))
        {
            continue;
        }

        int language = GetRbsVoteLanguageIndex(recipient);
        char voteAction[192];
        GetLocalizedVoteAction(caller, issue, voteArgument, language, voteAction, sizeof(voteAction));

        switch (language)
        {
            case RBS_VOTE_LANG_ES:
            {
                CPrintToChatEx(recipient, caller, "%s VOTACIÓN BLOQUEADA: %s", CHAT_PREFIX, voteAction);
                PrintLocalizedKickTarget(recipient, issue, voteArgument, language);

                switch (reason)
                {
                    case VoteBlock_NonMember:
                    {
                        CPrintToChatEx(
                            recipient,
                            caller,
                            "%s MOTIVO: Hay al menos un miembro del grupo presente. Solo el miembro activo con el rango más alto puede iniciar votaciones. {teamcolor}%N \x01no pertenece al grupo.",
                            CHAT_PREFIX,
                            caller
                        );
                    }
                    case VoteBlock_IdleCaller:
                    {
                        CPrintToChatEx(
                            recipient,
                            caller,
                            "%s MOTIVO: {teamcolor}%N \x01debe estar jugando activamente para iniciar una votación.",
                            CHAT_PREFIX,
                            caller
                        );
                    }
                    case VoteBlock_RankUnavailable:
                    {
                        CPrintToChatEx(
                            recipient,
                            caller,
                            "%s MOTIVO: No se pudo resolver el rango de {teamcolor}%N\x01, por lo que no se puede verificar si tiene el rango activo más alto.",
                            CHAT_PREFIX,
                            caller
                        );
                    }
                    case VoteBlock_NoRankedLeader:
                    {
                        CPrintToChat(
                            recipient,
                            "%s MOTIVO: No se pudo resolver el rango de ningún miembro activo del grupo, por lo que todavía no se puede asignar el control de votaciones.",
                            CHAT_PREFIX
                        );
                    }
                    case VoteBlock_HigherRank:
                    {
                        int leaderRank = RBSPData_GetRank(leader);
                        int leaderPoints = RBSPData_GetPoints(leader);

                        CPrintToChat(
                            recipient,
                            "%s MOTIVO: Solo el miembro activo del grupo con el rango más alto puede iniciar votaciones.",
                            CHAT_PREFIX
                        );
                        CPrintToChatEx(
                            recipient,
                            leader,
                            "%s Miembro activo con mayor rango: {teamcolor}%N \x01(\x04#%d\x01, \x05%d puntos\x01).",
                            CHAT_PREFIX,
                            leader,
                            leaderRank,
                            leaderPoints
                        );
                    }
                }
            }
            case RBS_VOTE_LANG_PTBR:
            {
                CPrintToChatEx(recipient, caller, "%s VOTAÇÃO BLOQUEADA: %s", CHAT_PREFIX, voteAction);
                PrintLocalizedKickTarget(recipient, issue, voteArgument, language);

                switch (reason)
                {
                    case VoteBlock_NonMember:
                    {
                        CPrintToChatEx(
                            recipient,
                            caller,
                            "%s MOTIVO: Há pelo menos um membro do grupo presente. Somente o membro ativo com o rank mais alto pode iniciar votações. {teamcolor}%N \x01não pertence ao grupo.",
                            CHAT_PREFIX,
                            caller
                        );
                    }
                    case VoteBlock_IdleCaller:
                    {
                        CPrintToChatEx(
                            recipient,
                            caller,
                            "%s MOTIVO: {teamcolor}%N \x01precisa estar jogando ativamente para iniciar uma votação.",
                            CHAT_PREFIX,
                            caller
                        );
                    }
                    case VoteBlock_RankUnavailable:
                    {
                        CPrintToChatEx(
                            recipient,
                            caller,
                            "%s MOTIVO: Não foi possível resolver o rank de {teamcolor}%N\x01, então não é possível verificar se ele possui o maior rank ativo.",
                            CHAT_PREFIX,
                            caller
                        );
                    }
                    case VoteBlock_NoRankedLeader:
                    {
                        CPrintToChat(
                            recipient,
                            "%s MOTIVO: Não foi possível resolver o rank de nenhum membro ativo do grupo, então o controle de votações ainda não pode ser atribuído.",
                            CHAT_PREFIX
                        );
                    }
                    case VoteBlock_HigherRank:
                    {
                        int leaderRank = RBSPData_GetRank(leader);
                        int leaderPoints = RBSPData_GetPoints(leader);

                        CPrintToChat(
                            recipient,
                            "%s MOTIVO: Somente o membro ativo do grupo com o rank mais alto pode iniciar votações.",
                            CHAT_PREFIX
                        );
                        CPrintToChatEx(
                            recipient,
                            leader,
                            "%s Membro ativo com maior rank: {teamcolor}%N \x01(\x04#%d\x01, \x05%d pontos\x01).",
                            CHAT_PREFIX,
                            leader,
                            leaderRank,
                            leaderPoints
                        );
                    }
                }
            }
            default:
            {
                CPrintToChatEx(recipient, caller, "%s BLOCKED VOTE: %s", CHAT_PREFIX, voteAction);
                PrintLocalizedKickTarget(recipient, issue, voteArgument, language);

                switch (reason)
                {
                    case VoteBlock_NonMember:
                    {
                        CPrintToChatEx(
                            recipient,
                            caller,
                            "%s REASON: At least one group member is present. Only the highest-ranked active member can call votes. {teamcolor}%N \x01is not a group member.",
                            CHAT_PREFIX,
                            caller
                        );
                    }
                    case VoteBlock_IdleCaller:
                    {
                        CPrintToChatEx(
                            recipient,
                            caller,
                            "%s REASON: {teamcolor}%N \x01must be actively playing to call a vote.",
                            CHAT_PREFIX,
                            caller
                        );
                    }
                    case VoteBlock_RankUnavailable:
                    {
                        CPrintToChatEx(
                            recipient,
                            caller,
                            "%s REASON: {teamcolor}%N\x01's rank could not be resolved, so the active highest-ranked member cannot be verified.",
                            CHAT_PREFIX,
                            caller
                        );
                    }
                    case VoteBlock_NoRankedLeader:
                    {
                        CPrintToChat(
                            recipient,
                            "%s REASON: No active group member has an available rank, so vote control cannot be assigned.",
                            CHAT_PREFIX
                        );
                    }
                    case VoteBlock_HigherRank:
                    {
                        int leaderRank = RBSPData_GetRank(leader);
                        int leaderPoints = RBSPData_GetPoints(leader);

                        CPrintToChat(
                            recipient,
                            "%s REASON: Only the active highest-ranked group member can call votes.",
                            CHAT_PREFIX
                        );
                        CPrintToChatEx(
                            recipient,
                            leader,
                            "%s Top active member: {teamcolor}%N \x01(\x04#%d\x01, \x05%d points\x01).",
                            CHAT_PREFIX,
                            leader,
                            leaderRank,
                            leaderPoints
                        );
                    }
                }
            }
        }
    }
}

void AnnounceAllowedVote(int caller, const char[] issue)
{
    int rank = RBSPData_GetRank(caller);
    int points = RBSPData_GetPoints(caller);

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient))
        {
            continue;
        }

        int language = GetRbsVoteLanguageIndex(recipient);
        char voteName[96];
        GetLocalizedVoteIssue(issue, language, voteName, sizeof(voteName));

        switch (language)
        {
            case RBS_VOTE_LANG_ES:
            {
                CPrintToChatEx(
                    recipient,
                    caller,
                    "%s VOTACIÓN PERMITIDA: {teamcolor}%N \x01inició una votación de \x05%s\x01 como líder activo de rango \x04#%d\x01 (\x05%d puntos\x01).",
                    CHAT_PREFIX,
                    caller,
                    voteName,
                    rank,
                    points
                );
            }
            case RBS_VOTE_LANG_PTBR:
            {
                CPrintToChatEx(
                    recipient,
                    caller,
                    "%s VOTAÇÃO PERMITIDA: {teamcolor}%N \x01iniciou uma votação de \x05%s\x01 como líder ativo de rank \x04#%d\x01 (\x05%d pontos\x01).",
                    CHAT_PREFIX,
                    caller,
                    voteName,
                    rank,
                    points
                );
            }
            default:
            {
                CPrintToChatEx(
                    recipient,
                    caller,
                    "%s VOTE ALLOWED: {teamcolor}%N \x01started a \x05%s\x01 vote as the active rank leader (\x04#%d\x01, \x05%d points\x01).",
                    CHAT_PREFIX,
                    caller,
                    voteName,
                    rank,
                    points
                );
            }
        }
    }
}

void PrintLocalizedBlockHint(int caller, int leader, VoteBlockReason reason)
{
    if (!IsValidHumanClient(caller))
    {
        return;
    }

    int language = GetRbsVoteLanguageIndex(caller);

    switch (language)
    {
        case RBS_VOTE_LANG_ES:
        {
            switch (reason)
            {
                case VoteBlock_NonMember: PrintHintText(caller, "Votación bloqueada: hay un miembro presente y no perteneces al grupo.");
                case VoteBlock_IdleCaller: PrintHintText(caller, "Votación bloqueada: debes estar activo para iniciar votaciones.");
                case VoteBlock_RankUnavailable: PrintHintText(caller, "Votación bloqueada: no se pudo resolver tu rango.");
                case VoteBlock_NoRankedLeader: PrintHintText(caller, "Votación bloqueada: no hay un líder activo con rango disponible.");
                case VoteBlock_HigherRank: PrintHintText(caller, "Votación bloqueada: %N tiene el control de votaciones.", leader);
            }
        }
        case RBS_VOTE_LANG_PTBR:
        {
            switch (reason)
            {
                case VoteBlock_NonMember: PrintHintText(caller, "Votação bloqueada: há um membro presente e você não pertence ao grupo.");
                case VoteBlock_IdleCaller: PrintHintText(caller, "Votação bloqueada: você precisa estar ativo para iniciar votações.");
                case VoteBlock_RankUnavailable: PrintHintText(caller, "Votação bloqueada: não foi possível resolver seu rank.");
                case VoteBlock_NoRankedLeader: PrintHintText(caller, "Votação bloqueada: não há um líder ativo com rank disponível.");
                case VoteBlock_HigherRank: PrintHintText(caller, "Votação bloqueada: %N controla as votações.", leader);
            }
        }
        default:
        {
            switch (reason)
            {
                case VoteBlock_NonMember: PrintHintText(caller, "Vote blocked: a group member is present and you are not a member.");
                case VoteBlock_IdleCaller: PrintHintText(caller, "Vote blocked: you must be active to call votes.");
                case VoteBlock_RankUnavailable: PrintHintText(caller, "Vote blocked: your rank could not be resolved.");
                case VoteBlock_NoRankedLeader: PrintHintText(caller, "Vote blocked: no active ranked leader is available.");
                case VoteBlock_HigherRank: PrintHintText(caller, "Vote blocked: %N has vote control.", leader);
            }
        }
    }
}

int GetRbsVoteLanguageIndex(int client)
{
    int language = GetClientLanguage(client);

    char code[8];
    char languageName[64];
    GetLanguageInfo(language, code, sizeof(code), languageName, sizeof(languageName));

    if (StrEqual(code, "es", false))
    {
        return RBS_VOTE_LANG_ES;
    }

    if (StrEqual(code, "pt", false)
        || StrEqual(code, "bp", false)
        || StrEqual(code, "pt-BR", false))
    {
        return RBS_VOTE_LANG_PTBR;
    }

    return RBS_VOTE_LANG_EN;
}

void PrintLocalizedKickTarget(int recipient, const char[] issue, const char[] voteArgument, int language)
{
    if (!StrEqual(issue, "Kick", false) || voteArgument[0] == '\0')
    {
        return;
    }

    int target = ResolveKickVoteTarget(voteArgument);

    if (target > 0)
    {
        switch (language)
        {
            case RBS_VOTE_LANG_ES:
            {
                CPrintToChatEx(recipient, target, "%s OBJETIVO: {teamcolor}%N\x01.", CHAT_PREFIX, target);
            }
            case RBS_VOTE_LANG_PTBR:
            {
                CPrintToChatEx(recipient, target, "%s ALVO: {teamcolor}%N\x01.", CHAT_PREFIX, target);
            }
            default:
            {
                CPrintToChatEx(recipient, target, "%s TARGET: {teamcolor}%N\x01.", CHAT_PREFIX, target);
            }
        }

        return;
    }

    switch (language)
    {
        case RBS_VOTE_LANG_ES:
        {
            CPrintToChat(recipient, "%s OBJETIVO: \x04%s\x01.", CHAT_PREFIX, voteArgument);
        }
        case RBS_VOTE_LANG_PTBR:
        {
            CPrintToChat(recipient, "%s ALVO: \x04%s\x01.", CHAT_PREFIX, voteArgument);
        }
        default:
        {
            CPrintToChat(recipient, "%s TARGET: \x04%s\x01.", CHAT_PREFIX, voteArgument);
        }
    }
}

void GetLocalizedVoteAction(int caller, const char[] issue, const char[] voteArgument, int language, char[] buffer, int maxlen)
{
    if (StrEqual(issue, "Kick", false))
    {
        switch (language)
        {
            case RBS_VOTE_LANG_ES: Format(buffer, maxlen, "{teamcolor}%N \x01intentó iniciar una votación para expulsar a un jugador.", caller);
            case RBS_VOTE_LANG_PTBR: Format(buffer, maxlen, "{teamcolor}%N \x01tentou iniciar uma votação para expulsar um jogador.", caller);
            default: Format(buffer, maxlen, "{teamcolor}%N \x01tried to start a vote to kick a player.", caller);
        }

        return;
    }

    if (StrEqual(issue, "RestartGame", false))
    {
        switch (language)
        {
            case RBS_VOTE_LANG_ES: Format(buffer, maxlen, "{teamcolor}%N \x01intentó reiniciar el capítulo.", caller);
            case RBS_VOTE_LANG_PTBR: Format(buffer, maxlen, "{teamcolor}%N \x01tentou reiniciar o capítulo.", caller);
            default: Format(buffer, maxlen, "{teamcolor}%N \x01tried to restart the chapter.", caller);
        }
        return;
    }

    if (StrEqual(issue, "ChangeDifficulty", false))
    {
        char value[64];
        GetLocalizedVoteValue(issue, voteArgument, language, value, sizeof(value));

        if (value[0] != '\0')
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: Format(buffer, maxlen, "{teamcolor}%N \x01intentó cambiar la dificultad a %s.", caller, value);
                case RBS_VOTE_LANG_PTBR: Format(buffer, maxlen, "{teamcolor}%N \x01tentou alterar a dificuldade para %s.", caller, value);
                default: Format(buffer, maxlen, "{teamcolor}%N \x01tried to change the difficulty to %s.", caller, value);
            }
        }
        else
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: Format(buffer, maxlen, "{teamcolor}%N \x01intentó cambiar la dificultad.", caller);
                case RBS_VOTE_LANG_PTBR: Format(buffer, maxlen, "{teamcolor}%N \x01tentou alterar a dificuldade.", caller);
                default: Format(buffer, maxlen, "{teamcolor}%N \x01tried to change the difficulty.", caller);
            }
        }
        return;
    }

    if (StrEqual(issue, "ChangeMission", false))
    {
        if (voteArgument[0] != '\0')
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: Format(buffer, maxlen, "{teamcolor}%N \x01intentó cambiar la campaña a %s.", caller, voteArgument);
                case RBS_VOTE_LANG_PTBR: Format(buffer, maxlen, "{teamcolor}%N \x01tentou mudar a campanha para %s.", caller, voteArgument);
                default: Format(buffer, maxlen, "{teamcolor}%N \x01tried to change the campaign to %s.", caller, voteArgument);
            }
        }
        else
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: Format(buffer, maxlen, "{teamcolor}%N \x01intentó cambiar la campaña.", caller);
                case RBS_VOTE_LANG_PTBR: Format(buffer, maxlen, "{teamcolor}%N \x01tentou mudar a campanha.", caller);
                default: Format(buffer, maxlen, "{teamcolor}%N \x01tried to change the campaign.", caller);
            }
        }
        return;
    }

    if (StrEqual(issue, "ChangeChapter", false))
    {
        if (voteArgument[0] != '\0')
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: Format(buffer, maxlen, "{teamcolor}%N \x01intentó cambiar el capítulo a %s.", caller, voteArgument);
                case RBS_VOTE_LANG_PTBR: Format(buffer, maxlen, "{teamcolor}%N \x01tentou mudar o capítulo para %s.", caller, voteArgument);
                default: Format(buffer, maxlen, "{teamcolor}%N \x01tried to change the chapter to %s.", caller, voteArgument);
            }
        }
        else
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: Format(buffer, maxlen, "{teamcolor}%N \x01intentó cambiar el capítulo.", caller);
                case RBS_VOTE_LANG_PTBR: Format(buffer, maxlen, "{teamcolor}%N \x01tentou mudar o capítulo.", caller);
                default: Format(buffer, maxlen, "{teamcolor}%N \x01tried to change the chapter.", caller);
            }
        }
        return;
    }

    if (StrEqual(issue, "ReturnToLobby", false))
    {
        switch (language)
        {
            case RBS_VOTE_LANG_ES: Format(buffer, maxlen, "{teamcolor}%N \x01intentó volver al lobby.", caller);
            case RBS_VOTE_LANG_PTBR: Format(buffer, maxlen, "{teamcolor}%N \x01tentou voltar ao lobby.", caller);
            default: Format(buffer, maxlen, "{teamcolor}%N \x01tried to return to the lobby.", caller);
        }
        return;
    }

    if (StrEqual(issue, "ChangeAllTalk", false))
    {
        char value[64];
        GetLocalizedVoteValue(issue, voteArgument, language, value, sizeof(value));

        if (value[0] != '\0')
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: Format(buffer, maxlen, "{teamcolor}%N \x01intentó cambiar el chat de voz global a %s.", caller, value);
                case RBS_VOTE_LANG_PTBR: Format(buffer, maxlen, "{teamcolor}%N \x01tentou alterar a comunicação por voz global para %s.", caller, value);
                default: Format(buffer, maxlen, "{teamcolor}%N \x01tried to set all-talk voice chat to %s.", caller, value);
            }
        }
        else
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: Format(buffer, maxlen, "{teamcolor}%N \x01intentó cambiar el chat de voz global.", caller);
                case RBS_VOTE_LANG_PTBR: Format(buffer, maxlen, "{teamcolor}%N \x01tentou alterar a comunicação por voz global.", caller);
                default: Format(buffer, maxlen, "{teamcolor}%N \x01tried to change all-talk voice chat.", caller);
            }
        }
        return;
    }

    char voteName[96];
    GetLocalizedVoteIssue(issue, language, voteName, sizeof(voteName));

    if (voteArgument[0] != '\0')
    {
        switch (language)
        {
            case RBS_VOTE_LANG_ES: Format(buffer, maxlen, "{teamcolor}%N \x01intentó iniciar '%s' con el valor '%s'.", caller, voteName, voteArgument);
            case RBS_VOTE_LANG_PTBR: Format(buffer, maxlen, "{teamcolor}%N \x01tentou iniciar '%s' com o valor '%s'.", caller, voteName, voteArgument);
            default: Format(buffer, maxlen, "{teamcolor}%N \x01tried to call '%s' with value '%s'.", caller, voteName, voteArgument);
        }
    }
    else
    {
        switch (language)
        {
            case RBS_VOTE_LANG_ES: Format(buffer, maxlen, "{teamcolor}%N \x01intentó iniciar la votación '%s'.", caller, voteName);
            case RBS_VOTE_LANG_PTBR: Format(buffer, maxlen, "{teamcolor}%N \x01tentou iniciar a votação '%s'.", caller, voteName);
            default: Format(buffer, maxlen, "{teamcolor}%N \x01tried to call the '%s' vote.", caller, voteName);
        }
    }
}

int ResolveKickVoteTarget(const char[] voteArgument)
{
    if (voteArgument[0] == '\0')
    {
        return 0;
    }

    int targetIdentifier = StringToInt(voteArgument);
    int target = GetClientOfUserId(targetIdentifier);

    if (IsValidHumanClient(target))
    {
        return target;
    }

    // Some vote callers/plugins may pass a client index instead of a user ID.
    if (IsValidHumanClient(targetIdentifier))
    {
        return targetIdentifier;
    }

    return 0;
}

void GetLocalizedVoteValue(const char[] issue, const char[] voteArgument, int language, char[] buffer, int maxlen)
{
    buffer[0] = '\0';

    if (voteArgument[0] == '\0')
    {
        return;
    }

    if (StrEqual(issue, "ChangeDifficulty", false))
    {
        if (StrEqual(voteArgument, "Easy", false))
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: strcopy(buffer, maxlen, "fácil");
                case RBS_VOTE_LANG_PTBR: strcopy(buffer, maxlen, "fácil");
                default: strcopy(buffer, maxlen, "Easy");
            }
            return;
        }

        if (StrEqual(voteArgument, "Normal", false))
        {
            strcopy(buffer, maxlen, "Normal");
            return;
        }

        if (StrEqual(voteArgument, "Hard", false))
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: strcopy(buffer, maxlen, "avanzada");
                case RBS_VOTE_LANG_PTBR: strcopy(buffer, maxlen, "avançada");
                default: strcopy(buffer, maxlen, "Advanced");
            }
            return;
        }

        if (StrEqual(voteArgument, "Impossible", false))
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: strcopy(buffer, maxlen, "experto");
                case RBS_VOTE_LANG_PTBR: strcopy(buffer, maxlen, "especialista");
                default: strcopy(buffer, maxlen, "Expert");
            }
            return;
        }
    }

    if (StrEqual(issue, "ChangeAllTalk", false))
    {
        bool enabled = StrEqual(voteArgument, "1", false)
            || StrEqual(voteArgument, "On", false)
            || StrEqual(voteArgument, "Enable", false)
            || StrEqual(voteArgument, "Enabled", false);

        bool disabled = StrEqual(voteArgument, "0", false)
            || StrEqual(voteArgument, "Off", false)
            || StrEqual(voteArgument, "Disable", false)
            || StrEqual(voteArgument, "Disabled", false);

        if (enabled)
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: strcopy(buffer, maxlen, "activado");
                case RBS_VOTE_LANG_PTBR: strcopy(buffer, maxlen, "ativado");
                default: strcopy(buffer, maxlen, "enabled");
            }
            return;
        }

        if (disabled)
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: strcopy(buffer, maxlen, "desactivado");
                case RBS_VOTE_LANG_PTBR: strcopy(buffer, maxlen, "desativado");
                default: strcopy(buffer, maxlen, "disabled");
            }
            return;
        }
    }

    strcopy(buffer, maxlen, voteArgument);
}

void GetLocalizedVoteIssue(const char[] issue, int language, char[] buffer, int maxlen)
{
    if (StrEqual(issue, "Kick", false))
    {
        switch (language)
        {
            case RBS_VOTE_LANG_ES: strcopy(buffer, maxlen, "expulsar a un jugador");
            case RBS_VOTE_LANG_PTBR: strcopy(buffer, maxlen, "expulsar um jogador");
            default: strcopy(buffer, maxlen, "kick a player");
        }
        return;
    }

    if (StrEqual(issue, "RestartGame", false))
    {
        switch (language)
        {
            case RBS_VOTE_LANG_ES: strcopy(buffer, maxlen, "reiniciar el capítulo");
            case RBS_VOTE_LANG_PTBR: strcopy(buffer, maxlen, "reiniciar o capítulo");
            default: strcopy(buffer, maxlen, "restart the chapter");
        }
        return;
    }

    if (StrEqual(issue, "ChangeDifficulty", false))
    {
        switch (language)
        {
            case RBS_VOTE_LANG_ES: strcopy(buffer, maxlen, "cambiar la dificultad");
            case RBS_VOTE_LANG_PTBR: strcopy(buffer, maxlen, "alterar a dificuldade");
            default: strcopy(buffer, maxlen, "change the difficulty");
        }
        return;
    }

    if (StrEqual(issue, "ChangeMission", false))
    {
        switch (language)
        {
            case RBS_VOTE_LANG_ES: strcopy(buffer, maxlen, "cambiar la campaña");
            case RBS_VOTE_LANG_PTBR: strcopy(buffer, maxlen, "mudar a campanha");
            default: strcopy(buffer, maxlen, "change the campaign");
        }
        return;
    }

    if (StrEqual(issue, "ChangeChapter", false))
    {
        switch (language)
        {
            case RBS_VOTE_LANG_ES: strcopy(buffer, maxlen, "cambiar el capítulo");
            case RBS_VOTE_LANG_PTBR: strcopy(buffer, maxlen, "mudar o capítulo");
            default: strcopy(buffer, maxlen, "change the chapter");
        }
        return;
    }

    if (StrEqual(issue, "ReturnToLobby", false))
    {
        switch (language)
        {
            case RBS_VOTE_LANG_ES: strcopy(buffer, maxlen, "volver al lobby");
            case RBS_VOTE_LANG_PTBR: strcopy(buffer, maxlen, "voltar ao lobby");
            default: strcopy(buffer, maxlen, "return to the lobby");
        }
        return;
    }

    if (StrEqual(issue, "ChangeAllTalk", false))
    {
        switch (language)
        {
            case RBS_VOTE_LANG_ES: strcopy(buffer, maxlen, "cambiar el chat de voz global");
            case RBS_VOTE_LANG_PTBR: strcopy(buffer, maxlen, "alterar a comunicação por voz global");
            default: strcopy(buffer, maxlen, "change all-talk voice chat");
        }
        return;
    }

    if (StrEqual(issue, "Tickrate", false))
    {
        switch (language)
        {
            case RBS_VOTE_LANG_ES: strcopy(buffer, maxlen, "cambiar el tickrate");
            case RBS_VOTE_LANG_PTBR: strcopy(buffer, maxlen, "alterar o tickrate");
            default: strcopy(buffer, maxlen, "change the tickrate");
        }
        return;
    }

    if (StrEqual(issue, "ChangeMap", false))
    {
        switch (language)
        {
            case RBS_VOTE_LANG_ES: strcopy(buffer, maxlen, "cambiar el mapa");
            case RBS_VOTE_LANG_PTBR: strcopy(buffer, maxlen, "mudar o mapa");
            default: strcopy(buffer, maxlen, "change the map");
        }
        return;
    }

    strcopy(buffer, maxlen, issue);
}


void PrintLocalizedCommandUsage(int client, RbsCustomVoteType type)
{
    int language = GetRbsVoteLanguageIndex(client);

    switch (type)
    {
        case RbsCustomVote_Tickrate:
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: PrintToChat(client, "%s Uso: \x04!tickrate/!tick <30-100>\x01.", CHAT_PREFIX);
                case RBS_VOTE_LANG_PTBR: PrintToChat(client, "%s Uso: \x04!tickrate/!tick <30-100>\x01.", CHAT_PREFIX);
                default: PrintToChat(client, "%s Usage: \x04!tickrate/!tick <30-100>\x01.", CHAT_PREFIX);
            }
        }
        case RbsCustomVote_Lobby:
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: PrintToChat(client, "%s Uso: \x04!lobby\x01.", CHAT_PREFIX);
                case RBS_VOTE_LANG_PTBR: PrintToChat(client, "%s Uso: \x04!lobby\x01.", CHAT_PREFIX);
                default: PrintToChat(client, "%s Usage: \x04!lobby\x01.", CHAT_PREFIX);
            }
        }
        case RbsCustomVote_Map:
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: PrintToChat(client, "%s Uso: \x04!map <nombre_del_mapa>\x01.", CHAT_PREFIX);
                case RBS_VOTE_LANG_PTBR: PrintToChat(client, "%s Uso: \x04!map <nome_do_mapa>\x01.", CHAT_PREFIX);
                default: PrintToChat(client, "%s Usage: \x04!map <map_name>\x01.", CHAT_PREFIX);
            }
        }
    }
}

void PrintLocalizedTickrateUnavailable(int client)
{
    switch (GetRbsVoteLanguageIndex(client))
    {
        case RBS_VOTE_LANG_ES: PrintToChat(client, "%s El servidor no expone el comando \x04sv_tickrate\x01.", CHAT_PREFIX);
        case RBS_VOTE_LANG_PTBR: PrintToChat(client, "%s O servidor não expõe o comando \x04sv_tickrate\x01.", CHAT_PREFIX);
        default: PrintToChat(client, "%s The server does not expose the \x04sv_tickrate\x01 command.", CHAT_PREFIX);
    }
}

void PrintLocalizedTickrateRange(int client)
{
    switch (GetRbsVoteLanguageIndex(client))
    {
        case RBS_VOTE_LANG_ES: PrintToChat(client, "%s El tickrate debe ser un número entero entre \x04%d\x01 y \x04%d\x01.", CHAT_PREFIX, RBS_TICKRATE_MIN, RBS_TICKRATE_MAX);
        case RBS_VOTE_LANG_PTBR: PrintToChat(client, "%s O tickrate deve ser um número inteiro entre \x04%d\x01 e \x04%d\x01.", CHAT_PREFIX, RBS_TICKRATE_MIN, RBS_TICKRATE_MAX);
        default: PrintToChat(client, "%s Tickrate must be a whole number from \x04%d\x01 to \x04%d\x01.", CHAT_PREFIX, RBS_TICKRATE_MIN, RBS_TICKRATE_MAX);
    }
}

void PrintLocalizedVoteInProgress(int client)
{
    switch (GetRbsVoteLanguageIndex(client))
    {
        case RBS_VOTE_LANG_ES: PrintToChat(client, "%s Ya hay otra votación en curso.", CHAT_PREFIX);
        case RBS_VOTE_LANG_PTBR: PrintToChat(client, "%s Outra votação já está em andamento.", CHAT_PREFIX);
        default: PrintToChat(client, "%s Another vote is already in progress.", CHAT_PREFIX);
    }
}

void PrintLocalizedNoVoters(int client)
{
    switch (GetRbsVoteLanguageIndex(client))
    {
        case RBS_VOTE_LANG_ES: PrintToChat(client, "%s No hay jugadores elegibles para votar.", CHAT_PREFIX);
        case RBS_VOTE_LANG_PTBR: PrintToChat(client, "%s Não há jogadores elegíveis para votar.", CHAT_PREFIX);
        default: PrintToChat(client, "%s No eligible players are available to vote.", CHAT_PREFIX);
    }
}

void PrintLocalizedVoteStartFailed(int client)
{
    switch (GetRbsVoteLanguageIndex(client))
    {
        case RBS_VOTE_LANG_ES: PrintToChat(client, "%s No se pudo iniciar la votación.", CHAT_PREFIX);
        case RBS_VOTE_LANG_PTBR: PrintToChat(client, "%s Não foi possível iniciar a votação.", CHAT_PREFIX);
        default: PrintToChat(client, "%s The vote could not be started.", CHAT_PREFIX);
    }
}

void AnnounceCustomVoteStarted(int caller, RbsCustomVoteType type)
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient))
        {
            continue;
        }

        int language = GetRbsVoteLanguageIndex(recipient);

        switch (type)
        {
            case RbsCustomVote_Tickrate:
            {
                switch (language)
                {
                    case RBS_VOTE_LANG_ES: CPrintToChatEx(recipient, caller, "%s {teamcolor}%N \x01inició una votación para cambiar el tickrate a \x05%d\x01.", CHAT_PREFIX, caller, g_iPendingTickrate);
                    case RBS_VOTE_LANG_PTBR: CPrintToChatEx(recipient, caller, "%s {teamcolor}%N \x01iniciou uma votação para alterar o tickrate para \x05%d\x01.", CHAT_PREFIX, caller, g_iPendingTickrate);
                    default: CPrintToChatEx(recipient, caller, "%s {teamcolor}%N \x01started a vote to change the tickrate to \x05%d\x01.", CHAT_PREFIX, caller, g_iPendingTickrate);
                }
            }
            case RbsCustomVote_Lobby:
            {
                switch (language)
                {
                    case RBS_VOTE_LANG_ES: CPrintToChatEx(recipient, caller, "%s {teamcolor}%N \x01inició una votación para volver al lobby.", CHAT_PREFIX, caller);
                    case RBS_VOTE_LANG_PTBR: CPrintToChatEx(recipient, caller, "%s {teamcolor}%N \x01iniciou uma votação para voltar ao lobby.", CHAT_PREFIX, caller);
                    default: CPrintToChatEx(recipient, caller, "%s {teamcolor}%N \x01started a vote to return to the lobby.", CHAT_PREFIX, caller);
                }
            }
            case RbsCustomVote_Map:
            {
                switch (language)
                {
                    case RBS_VOTE_LANG_ES: CPrintToChatEx(recipient, caller, "%s {teamcolor}%N \x01inició una votación para cambiar al mapa \x05%s\x01.", CHAT_PREFIX, caller, g_sPendingMap);
                    case RBS_VOTE_LANG_PTBR: CPrintToChatEx(recipient, caller, "%s {teamcolor}%N \x01iniciou uma votação para mudar para o mapa \x05%s\x01.", CHAT_PREFIX, caller, g_sPendingMap);
                    default: CPrintToChatEx(recipient, caller, "%s {teamcolor}%N \x01started a vote to change to map \x05%s\x01.", CHAT_PREFIX, caller, g_sPendingMap);
                }
            }
        }
    }
}

void AnnounceCustomVoteCancelled(RbsCustomVoteType type)
{
    if (type == RbsCustomVote_None)
    {
        return;
    }

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient))
        {
            continue;
        }

        switch (GetRbsVoteLanguageIndex(recipient))
        {
            case RBS_VOTE_LANG_ES: PrintToChat(recipient, "%s La votación fue cancelada.", CHAT_PREFIX);
            case RBS_VOTE_LANG_PTBR: PrintToChat(recipient, "%s A votação foi cancelada.", CHAT_PREFIX);
            default: PrintToChat(recipient, "%s The vote was cancelled.", CHAT_PREFIX);
        }
    }
}

void AnnounceCustomVoteResult(
    RbsCustomVoteType type,
    bool passed,
    int yesVotes,
    int noVotes,
    int tickrate,
    const char[] mapName)
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient))
        {
            continue;
        }

        int language = GetRbsVoteLanguageIndex(recipient);

        if (!passed)
        {
            switch (language)
            {
                case RBS_VOTE_LANG_ES: PrintToChat(recipient, "%s Votación rechazada (\x04Sí %d\x01 / \x04No %d\x01).", CHAT_PREFIX, yesVotes, noVotes);
                case RBS_VOTE_LANG_PTBR: PrintToChat(recipient, "%s Votação rejeitada (\x04Sim %d\x01 / \x04Não %d\x01).", CHAT_PREFIX, yesVotes, noVotes);
                default: PrintToChat(recipient, "%s Vote failed (\x04Yes %d\x01 / \x04No %d\x01).", CHAT_PREFIX, yesVotes, noVotes);
            }
            continue;
        }

        switch (type)
        {
            case RbsCustomVote_Tickrate:
            {
                switch (language)
                {
                    case RBS_VOTE_LANG_ES: PrintToChat(recipient, "%s Votación aprobada (\x04Sí %d\x01 / \x04No %d\x01). Cambiando a \x05%d tick\x01.", CHAT_PREFIX, yesVotes, noVotes, tickrate);
                    case RBS_VOTE_LANG_PTBR: PrintToChat(recipient, "%s Votação aprovada (\x04Sim %d\x01 / \x04Não %d\x01). Alterando para \x05%d tick\x01.", CHAT_PREFIX, yesVotes, noVotes, tickrate);
                    default: PrintToChat(recipient, "%s Vote passed (\x04Yes %d\x01 / \x04No %d\x01). Changing to \x05%d tick\x01.", CHAT_PREFIX, yesVotes, noVotes, tickrate);
                }
            }
            case RbsCustomVote_Lobby:
            {
                switch (language)
                {
                    case RBS_VOTE_LANG_ES: PrintToChat(recipient, "%s Votación aprobada (\x04Sí %d\x01 / \x04No %d\x01). Volviendo al lobby.", CHAT_PREFIX, yesVotes, noVotes);
                    case RBS_VOTE_LANG_PTBR: PrintToChat(recipient, "%s Votação aprovada (\x04Sim %d\x01 / \x04Não %d\x01). Voltando ao lobby.", CHAT_PREFIX, yesVotes, noVotes);
                    default: PrintToChat(recipient, "%s Vote passed (\x04Yes %d\x01 / \x04No %d\x01). Returning to the lobby.", CHAT_PREFIX, yesVotes, noVotes);
                }
            }
            case RbsCustomVote_Map:
            {
                switch (language)
                {
                    case RBS_VOTE_LANG_ES: PrintToChat(recipient, "%s Votación aprobada (\x04Sí %d\x01 / \x04No %d\x01). Cambiando al mapa \x05%s\x01.", CHAT_PREFIX, yesVotes, noVotes, mapName);
                    case RBS_VOTE_LANG_PTBR: PrintToChat(recipient, "%s Votação aprovada (\x04Sim %d\x01 / \x04Não %d\x01). Mudando para o mapa \x05%s\x01.", CHAT_PREFIX, yesVotes, noVotes, mapName);
                    default: PrintToChat(recipient, "%s Vote passed (\x04Yes %d\x01 / \x04No %d\x01). Changing to map \x05%s\x01.", CHAT_PREFIX, yesVotes, noVotes, mapName);
                }
            }
        }
    }
}

void PrintLocalizedActionFailureAll(RbsCustomVoteType type)
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient))
        {
            continue;
        }

        int language = GetRbsVoteLanguageIndex(recipient);

        switch (type)
        {
            case RbsCustomVote_Tickrate:
            {
                switch (language)
                {
                    case RBS_VOTE_LANG_ES: PrintToChat(recipient, "%s La votación pasó, pero no se pudo recargar el mapa actual.", CHAT_PREFIX);
                    case RBS_VOTE_LANG_PTBR: PrintToChat(recipient, "%s A votação passou, mas não foi possível recarregar o mapa atual.", CHAT_PREFIX);
                    default: PrintToChat(recipient, "%s The vote passed, but the current map could not be reloaded.", CHAT_PREFIX);
                }
            }
            case RbsCustomVote_Lobby:
            {
                switch (language)
                {
                    case RBS_VOTE_LANG_ES: PrintToChat(recipient, "%s La votación pasó, pero no se pudo enviar el regreso al lobby.", CHAT_PREFIX);
                    case RBS_VOTE_LANG_PTBR: PrintToChat(recipient, "%s A votação passou, mas não foi possível enviar o retorno ao lobby.", CHAT_PREFIX);
                    default: PrintToChat(recipient, "%s The vote passed, but the return-to-lobby action could not be sent.", CHAT_PREFIX);
                }
            }
        }
    }
}

void LogCustomVoteStarted(int caller, RbsCustomVoteType type)
{
    char value[PLATFORM_MAX_PATH];
    value[0] = '\0';

    switch (type)
    {
        case RbsCustomVote_Tickrate: IntToString(g_iPendingTickrate, value, sizeof(value));
        case RbsCustomVote_Map: strcopy(value, sizeof(value), g_sPendingMap);
    }

    char typeName[16];
    GetCustomVoteTypeLogName(type, typeName, sizeof(typeName));

    RbsVoteLog(
        "RBS SourceMod vote started: caller=\"%L\" type=\"%s\" value=\"%s\".",
        caller,
        typeName,
        value
    );
}

void GetCustomVoteTypeLogName(RbsCustomVoteType type, char[] buffer, int maxlen)
{
    switch (type)
    {
        case RbsCustomVote_Tickrate: strcopy(buffer, maxlen, "tickrate");
        case RbsCustomVote_Lobby: strcopy(buffer, maxlen, "lobby");
        case RbsCustomVote_Map: strcopy(buffer, maxlen, "map");
        default: strcopy(buffer, maxlen, "none");
    }
}

void PlayBuzzer()
{
    EmitSoundToAll(BUZZER_SOUND);
}

bool IsValidHumanClient(int client)
{
    return client >= 1 && client <= MaxClients && IsClientInGame(client) && !IsFakeClient(client);
}

#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS TICKRATE - BUILD RULES (from l4d2_rbs_vote)
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. Write plugin activity to logs/l4d2_rbs_vote.log (shared RBS vote log).
 * 6. Keep player-facing text localized in English, Spanish and Portuguese.
 * 7. Read each client's current SourceMod language whenever a localized message is sent.
 * 8. Use the established RBS chat colors: {teamcolor} for connected player names, \x05 for green, \x04 for yellow and \x01 for default.
 * 9. Use l4d2_rbs_pdata as the source for membership, rank and points.
 * 10. Native vote creation cooldown and native callvote control remain in l4d2_rbs_vote; do not duplicate them here.
 * 11. Inactive/AFK players may never call tickrate votes, regardless of membership.
 * 12. When no confirmed group member is connected, any active player may call tickrate votes.
 * 13. When at least one group member is connected, active non-members may not call tickrate votes.
 * 14. While any group member is connected, only the highest-ranked active member may call tickrate votes.
 * 15. Resolve equal ranks by higher points, then lower client index.
 * 16. Treat an unavailable rank as ineligible to control votes.
 * 17. Never interfere with yes/no vote casting; restrict only vote initiation.
 * 18. Log every blocked tickrate vote with caller, requested tickrate and present-member context.
 */

// Version 1.06 - Extract tickrate voting from l4d2_rbs_vote 1.05.

#include <sourcemod>
#include <sdktools>
#include <l4d2_rbs_pdata>
#include <multicolors>

#define PLUGIN_VERSION "1.06"
#define BUZZER_SOUND "buttons/button10.wav"
#define RBS_VOTE_LOG_FILE "logs/l4d2_rbs_vote.log"
#define RBS_CUSTOM_VOTE_DURATION 20
#define RBS_TICKRATE_RELOAD_DELAY 2.0
#define RBS_TICKRATE_MIN 30
#define RBS_TICKRATE_MAX 100

#define RBS_VOTE_LANG_EN 0
#define RBS_VOTE_LANG_ES 1
#define RBS_VOTE_LANG_PTBR 2

#define CHAT_PREFIX "\x05[RBS VOTE]\x01"
#define RBS_TICKRATE_ISSUE "Tickrate"

public Plugin myinfo =
{
    name = "l4d2_rbs_tickrate",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

char g_sRbsVoteLogPath[PLATFORM_MAX_PATH];
bool g_bTickrateVoteInProgress;
int g_iPendingTickrate;

public void OnPluginStart()
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    BuildPath(Path_SM, g_sRbsVoteLogPath, sizeof(g_sRbsVoteLogPath), RBS_VOTE_LOG_FILE);
    RbsVoteLog("Tickrate plugin loaded: version=\"%s\" dedicated_vote_log=\"%s\".", PLUGIN_VERSION, RBS_VOTE_LOG_FILE);

    RegisterTickrateCommand("sm_tickrate");
    RegisterTickrateCommand("sm_tick");
}

public void OnMapStart()
{
    ResetCustomVoteState();
    PrecacheSound(BUZZER_SOUND, true);
}

void RegisterTickrateCommand(const char[] command)
{
    if (CommandExists(command))
    {
        AddCommandListener(Command_TickrateVoteListener, command);
    }
    else
    {
        RegConsoleCmd(command, Command_TickrateVote, "Start an RBS vote to change server tickrate.");
    }
}

public Action Command_TickrateVoteListener(int client, const char[] command, int argc)
{
    // Preserve an existing command's server-console behavior.
    if (client == 0)
    {
        return Plugin_Continue;
    }

    return Command_TickrateVote(client, argc);
}

public Action Command_TickrateVote(int client, int argc)
{
    if (!IsValidHumanClient(client))
    {
        return Plugin_Handled;
    }

    char rawArgument[128];
    GetCmdArgString(rawArgument, sizeof(rawArgument));

    if (argc != 1)
    {
        PrintLocalizedCommandUsage(client);
        LogBlockedVoteDetails(client, 0, RBS_TICKRATE_ISSUE, rawArgument, VoteBlock_InvalidArgument);
        return Plugin_Handled;
    }

    if (GetCommandFlags("sv_tickrate") == INVALID_FCVAR_FLAGS)
    {
        PrintLocalizedTickrateUnavailable(client);
        LogBlockedVoteDetails(client, 0, RBS_TICKRATE_ISSUE, rawArgument, VoteBlock_TickrateUnavailable);
        return Plugin_Handled;
    }

    char argument[128];
    int argumentLength = GetCmdArg(1, argument, sizeof(argument));
    TrimString(argument);

    int requestedTickrate;
    int consumed = StringToIntEx(argument, requestedTickrate);

    if (argumentLength >= sizeof(argument) - 1
        || consumed == 0
        || consumed != strlen(argument)
        || requestedTickrate < RBS_TICKRATE_MIN
        || requestedTickrate > RBS_TICKRATE_MAX)
    {
        PrintLocalizedTickrateRange(client);
        LogBlockedVoteDetails(client, 0, RBS_TICKRATE_ISSUE, rawArgument, VoteBlock_InvalidArgument);
        return Plugin_Handled;
    }

    char voteArgument[16];
    IntToString(requestedTickrate, voteArgument, sizeof(voteArgument));

    if (!CanBeginCustomVote(client, RBS_TICKRATE_ISSUE, voteArgument))
    {
        return Plugin_Handled;
    }

    g_iPendingTickrate = requestedTickrate;
    StartCustomVote(client);
    return Plugin_Handled;
}

bool CanBeginCustomVote(int client, const char[] issue, const char[] voteArgument)
{
    if (IsAnyRbsOrNativeVoteInProgress())
    {
        PrintLocalizedVoteInProgress(client);
        LogBlockedVoteDetails(client, 0, issue, voteArgument, VoteBlock_VoteInProgress);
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
    if (g_bTickrateVoteInProgress || IsVoteInProgress())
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

void StartCustomVote(int client)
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

    char voteArgument[16];
    IntToString(g_iPendingTickrate, voteArgument, sizeof(voteArgument));

    if (voterCount == 0)
    {
        PrintLocalizedNoVoters(client);
        LogBlockedVoteDetails(client, 0, RBS_TICKRATE_ISSUE, voteArgument, VoteBlock_NoVoters);
        ResetCustomVoteState();
        return;
    }

    Menu vote = new Menu(CustomVoteMenuHandler, MENU_ACTIONS_ALL);
    vote.VoteResultCallback = CustomVoteResultHandler;
    vote.SetTitle("Tickrate: %d? / ¿Tickrate %d? / Tickrate %d?", g_iPendingTickrate, g_iPendingTickrate, g_iPendingTickrate);
    vote.AddItem("yes", "Yes / Sí / Sim");
    vote.AddItem("no", "No / No / Não");
    vote.ExitButton = false;

    g_bTickrateVoteInProgress = true;

    if (!vote.DisplayVote(voters, voterCount, RBS_CUSTOM_VOTE_DURATION, VOTEFLAG_NO_REVOTES))
    {
        delete vote;
        ResetCustomVoteState();
        PrintLocalizedVoteStartFailed(client);
        LogBlockedVoteDetails(client, 0, RBS_TICKRATE_ISSUE, voteArgument, VoteBlock_StartFailed);
        return;
    }

    AnnounceCustomVoteStarted(client);
    RbsVoteLog("RBS SourceMod vote started: caller=\"%L\" type=\"tickrate\" value=\"%d\".", client, g_iPendingTickrate);
}

public int CustomVoteMenuHandler(Menu menu, MenuAction action, int param1, int param2)
{
    if (action == MenuAction_Display)
    {
        Panel panel = view_as<Panel>(param2);
        char title[96];

        switch (GetRbsVoteLanguageIndex(param1))
        {
            case RBS_VOTE_LANG_ES: Format(title, sizeof(title), "¿Tickrate %d?", g_iPendingTickrate);
            case RBS_VOTE_LANG_PTBR: Format(title, sizeof(title), "Tickrate %d?", g_iPendingTickrate);
            default: Format(title, sizeof(title), "Tickrate: %d?", g_iPendingTickrate);
        }

        panel.SetTitle(title);
    }
    else if (action == MenuAction_DisplayItem)
    {
        char item[16];
        menu.GetItem(param2, item, sizeof(item));
        bool yes = StrEqual(item, "yes", false);
        char label[16];

        switch (GetRbsVoteLanguageIndex(param1))
        {
            case RBS_VOTE_LANG_ES: strcopy(label, sizeof(label), yes ? "Sí" : "No");
            case RBS_VOTE_LANG_PTBR: strcopy(label, sizeof(label), yes ? "Sim" : "Não");
            default: strcopy(label, sizeof(label), yes ? "Yes" : "No");
        }

        return RedrawMenuItem(label);
    }
    else if (action == MenuAction_VoteCancel)
    {
        if (!g_bTickrateVoteInProgress)
        {
            return 0;
        }

        ResetCustomVoteState();
        AnnounceCustomVoteCancelled();
        RbsVoteLog("RBS SourceMod vote cancelled: type=\"tickrate\" reason=%d.", param1);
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
    if (!g_bTickrateVoteInProgress)
    {
        return;
    }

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

    int tickrate = g_iPendingTickrate;
    int eligibleClients;
    for (int i = 0; i < numClients; i++)
    {
        if (clientInfo[i][VOTEINFO_CLIENT_INDEX] > 0)
        {
            eligibleClients++;
        }
    }

    bool passed = yesVotes > noVotes;
    ResetCustomVoteState();

    AnnounceCustomVoteResult(passed, yesVotes, noVotes, tickrate);
    RbsVoteLog(
        "RBS SourceMod vote %s: type=\"tickrate\" yes=%d no=%d votes=%d eligible=%d tickrate=%d.",
        passed ? "passed" : "failed", yesVotes, noVotes, numVotes, eligibleClients, tickrate
    );

    if (passed)
    {
        ExecuteTickrateVoteResult(tickrate);
    }
}

void ExecuteTickrateVoteResult(int tickrate)
{
    char currentMap[PLATFORM_MAX_PATH];

    if (GetCurrentMap(currentMap, sizeof(currentMap)) <= 0)
    {
        RbsVoteLog("Tickrate vote passed but current map could not be identified; tickrate=%d.", tickrate);
        PrintLocalizedActionFailureAll();
        return;
    }

    if (GetCommandFlags("sv_tickrate") == INVALID_FCVAR_FLAGS)
    {
        RbsVoteLog("Tickrate vote passed but sv_tickrate is no longer available; tickrate=%d.", tickrate);
        PrintLocalizedTickrateUnavailableAll();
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

    RbsVoteLog("Reloading current map after tickrate vote: map=\"%s\".", mapName);
    ForceChangeLevel(mapName, "RBS tickrate vote passed");
    return Plugin_Stop;
}

void ResetCustomVoteState()
{
    g_bTickrateVoteInProgress = false;
    g_iPendingTickrate = 0;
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
    VoteBlock_HigherRank,
    VoteBlock_InvalidArgument,
    VoteBlock_TickrateUnavailable,
    VoteBlock_VoteInProgress,
    VoteBlock_NoVoters,
    VoteBlock_StartFailed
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

    LogPresentGroupMembers(leader, issue);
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
        case VoteBlock_InvalidArgument: strcopy(buffer, maxlen, "invalid_tickrate_argument");
        case VoteBlock_TickrateUnavailable: strcopy(buffer, maxlen, "sv_tickrate_unavailable");
        case VoteBlock_VoteInProgress: strcopy(buffer, maxlen, "vote_in_progress");
        case VoteBlock_NoVoters: strcopy(buffer, maxlen, "no_eligible_voters");
        case VoteBlock_StartFailed: strcopy(buffer, maxlen, "vote_start_failed");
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

void GetLocalizedVoteAction(int caller, const char[] issue, const char[] voteArgument, int language, char[] buffer, int maxlen)
{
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

void GetLocalizedVoteIssue(const char[] issue, int language, char[] buffer, int maxlen)
{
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

    strcopy(buffer, maxlen, issue);
}

void PrintLocalizedCommandUsage(int client)
{
    switch (GetRbsVoteLanguageIndex(client))
    {
        case RBS_VOTE_LANG_ES: PrintToChat(client, "%s Uso: \x04!tickrate/!tick <30-100>\x01.", CHAT_PREFIX);
        case RBS_VOTE_LANG_PTBR: PrintToChat(client, "%s Uso: \x04!tickrate/!tick <30-100>\x01.", CHAT_PREFIX);
        default: PrintToChat(client, "%s Usage: \x04!tickrate/!tick <30-100>\x01.", CHAT_PREFIX);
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

void PrintLocalizedTickrateUnavailableAll()
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (IsValidHumanClient(recipient))
        {
            PrintLocalizedTickrateUnavailable(recipient);
        }
    }
}

void AnnounceCustomVoteStarted(int caller)
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient))
        {
            continue;
        }

        int language = GetRbsVoteLanguageIndex(recipient);

        switch (language)
        {
            case RBS_VOTE_LANG_ES: CPrintToChatEx(recipient, caller, "%s {teamcolor}%N \x01inició una votación para cambiar el tickrate a \x05%d\x01.", CHAT_PREFIX, caller, g_iPendingTickrate);
            case RBS_VOTE_LANG_PTBR: CPrintToChatEx(recipient, caller, "%s {teamcolor}%N \x01iniciou uma votação para alterar o tickrate para \x05%d\x01.", CHAT_PREFIX, caller, g_iPendingTickrate);
            default: CPrintToChatEx(recipient, caller, "%s {teamcolor}%N \x01started a vote to change the tickrate to \x05%d\x01.", CHAT_PREFIX, caller, g_iPendingTickrate);
        }
    }
}

void AnnounceCustomVoteCancelled()
{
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
    bool passed,
    int yesVotes,
    int noVotes,
    int tickrate)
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

        switch (language)
        {
            case RBS_VOTE_LANG_ES: PrintToChat(recipient, "%s Votación aprobada (\x04Sí %d\x01 / \x04No %d\x01). Cambiando a \x05%d tick\x01.", CHAT_PREFIX, yesVotes, noVotes, tickrate);
            case RBS_VOTE_LANG_PTBR: PrintToChat(recipient, "%s Votação aprovada (\x04Sim %d\x01 / \x04Não %d\x01). Alterando para \x05%d tick\x01.", CHAT_PREFIX, yesVotes, noVotes, tickrate);
            default: PrintToChat(recipient, "%s Vote passed (\x04Yes %d\x01 / \x04No %d\x01). Changing to \x05%d tick\x01.", CHAT_PREFIX, yesVotes, noVotes, tickrate);
        }
    }
}

void PrintLocalizedActionFailureAll()
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient))
        {
            continue;
        }

        int language = GetRbsVoteLanguageIndex(recipient);

        switch (language)
        {
            case RBS_VOTE_LANG_ES: PrintToChat(recipient, "%s La votación pasó, pero no se pudo recargar el mapa actual.", CHAT_PREFIX);
            case RBS_VOTE_LANG_PTBR: PrintToChat(recipient, "%s A votação passou, mas não foi possível recarregar o mapa atual.", CHAT_PREFIX);
            default: PrintToChat(recipient, "%s The vote passed, but the current map could not be reloaded.", CHAT_PREFIX);
        }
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

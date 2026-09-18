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
 * 11. Inactive/AFK players may never call native votes, regardless of membership.
 * 12. When no confirmed group member is connected, any active player may call native votes.
 * 13. When at least one group member is connected, active non-members may not call native votes.
 * 14. While any group member is connected, only the highest-ranked active member may call a native vote.
 * 15. Resolve equal ranks by higher points, then lower client index.
 * 16. Treat an unavailable rank as ineligible to control votes.
 * 17. Never interfere with yes/no vote casting; restrict only the callvote command.
 * 18. Log every blocked vote with caller, target and present-member context.
 * 19. Trusted RBS plugins may request native votes only through the exported RBSVote_CallVote/RBSVote_CallKickVote natives.
 * 20. Authorize an internal vote only for the exact generated callvote dispatch, revalidate it at execution time and log the request source.
 */

// Version 1.04 - Add trusted native vote requests with exact one-shot callvote authorization and a kick-vote helper.
// Version 1.03 - Keep vote control active while any member is present and require the highest-ranked active member.
// Version 1.02 - Add separate no-member, inactive-member-only and active-member vote-calling rules.
// Version 1.01 - Activate vote control only while at least one confirmed group member is active.
// Version 1.00 - Convert l4d2_rank_vote to l4d2_rbs_vote and use l4d2_rbs_pdata.

#include <sourcemod>
#include <sdktools>
#include <l4d2_rbs_pdata>
#include <multicolors>

#define PLUGIN_VERSION "1.04"
#define BUZZER_SOUND "buttons/button10.wav"
#define RBS_VOTE_LOG_FILE "logs/l4d2_rbs_vote.log"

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

bool g_bInternalVoteDispatch[MAXPLAYERS + 1];
char g_sInternalVoteIssue[MAXPLAYERS + 1][64];
char g_sInternalVoteArgument[MAXPLAYERS + 1][128];

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    RegPluginLibrary("l4d2_rbs_vote");
    CreateNative("RBSVote_CallVote", Native_RBSVote_CallVote);
    CreateNative("RBSVote_CallKickVote", Native_RBSVote_CallKickVote);
    return APLRes_Success;
}

public any Native_RBSVote_CallVote(Handle plugin, int numParams)
{
    int initiator = GetNativeCell(1);

    char issue[64];
    char voteArgument[128];
    char requester[PLATFORM_MAX_PATH];

    GetNativeString(2, issue, sizeof(issue));
    GetNativeString(3, voteArgument, sizeof(voteArgument));
    GetPluginFilename(plugin, requester, sizeof(requester));

    TrimString(issue);
    TrimString(voteArgument);

    return QueueInternalVoteRequest(initiator, issue, voteArgument, requester);
}

public any Native_RBSVote_CallKickVote(Handle plugin, int numParams)
{
    int initiator = GetNativeCell(1);
    int target = GetNativeCell(2);

    char requester[PLATFORM_MAX_PATH];
    GetPluginFilename(plugin, requester, sizeof(requester));

    if (!IsValidHumanClient(target) || target == initiator)
    {
        RbsVoteLog(
            "Rejected internal kick vote request: requester_plugin=\"%s\" initiator_client=%d target_client=%d reason=\"invalid_target\".",
            requester,
            initiator,
            target
        );
        return false;
    }

    char voteArgument[16];
    IntToString(GetClientUserId(target), voteArgument, sizeof(voteArgument));

    return QueueInternalVoteRequest(initiator, "Kick", voteArgument, requester);
}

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
}

public void OnPluginEnd()
{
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

    // Trusted RBS natives authorize only the exact callvote generated by this plugin.
    // The engine still decides whether the vote itself can actually start.
    if (IsMatchingInternalVoteDispatch(client, issue, voteArgument))
    {
        RbsVoteLog(
            "Allowed internal vote dispatch: caller=\"%L\" issue=\"%s\" argument=\"%s\".",
            client,
            issue,
            voteArgument
        );
        return Plugin_Continue;
    }

    // AFK/inactive players may never call votes, even when no member is connected.
    if (!IsActivePlayer(client))
    {
        AnnounceBlockedIdleCaller(client, issue, voteArgument);
        PlayBuzzer();
        LogBlockedVoteDetails(client, 0, issue, voteArgument, VoteBlock_IdleCaller);
        return Plugin_Handled;
    }

    // With no connected member, any active player may call votes normally.
    if (!IsAnyGroupMemberPresent())
    {
        return Plugin_Continue;
    }

    // Once any member is present, active non-members cannot call votes.
    if (!RBSPData_IsMember(client))
    {
        AnnounceBlockedNonMember(client, issue, voteArgument);
        PlayBuzzer();
        LogBlockedVoteDetails(client, 0, issue, voteArgument, VoteBlock_NonMember);
        return Plugin_Handled;
    }

    int callerRank = RBSPData_GetRank(client);

    if (callerRank == RBS_PDATA_RANK_UNAVAILABLE)
    {
        AnnounceRankUnavailable(client, issue, voteArgument);
        PlayBuzzer();
        LogBlockedVoteDetails(client, 0, issue, voteArgument, VoteBlock_RankUnavailable);
        return Plugin_Handled;
    }

    // AFK members remain present for control purposes, but only active members
    // compete for leadership. If every member is AFK, nobody can call a vote.
    int leader = GetHighestActiveRankedGroupMember();

    if (leader == 0)
    {
        AnnounceNoRankedLeader(client, issue, voteArgument);
        PlayBuzzer();
        LogBlockedVoteDetails(client, 0, issue, voteArgument, VoteBlock_NoRankedLeader);
        return Plugin_Handled;
    }

    if (leader != client)
    {
        AnnounceBlockedByHigherRank(client, leader, issue, voteArgument);
        PlayBuzzer();
        LogBlockedVoteDetails(client, leader, issue, voteArgument, VoteBlock_HigherRank);
        return Plugin_Handled;
    }

    AnnounceAllowedVote(client, issue);
    return Plugin_Continue;
}

bool QueueInternalVoteRequest(int initiator, const char[] issue, const char[] voteArgument, const char[] requester)
{
    if (!IsValidHumanClient(initiator))
    {
        RbsVoteLog(
            "Rejected internal vote request: requester_plugin=\"%s\" initiator_client=%d issue=\"%s\" argument=\"%s\" reason=\"invalid_initiator\".",
            requester,
            initiator,
            issue,
            voteArgument
        );
        return false;
    }

    if (!IsSafeInternalVoteIssue(issue) || !IsSafeInternalVoteArgument(voteArgument))
    {
        RbsVoteLog(
            "Rejected internal vote request: requester_plugin=\"%s\" initiator=\"%L\" issue=\"%s\" argument=\"%s\" reason=\"unsafe_vote_text\".",
            requester,
            initiator,
            issue,
            voteArgument
        );
        return false;
    }

    char normalizedArgument[128];
    strcopy(normalizedArgument, sizeof(normalizedArgument), voteArgument);

    if (StrEqual(issue, "Kick", false))
    {
        int target = ResolveKickVoteTarget(voteArgument);

        if (!IsValidHumanClient(target) || target == initiator)
        {
            RbsVoteLog(
                "Rejected internal kick vote request: requester_plugin=\"%s\" initiator=\"%L\" issue=\"%s\" argument=\"%s\" reason=\"invalid_or_self_target\".",
                requester,
                initiator,
                issue,
                voteArgument
            );
            return false;
        }

        // Native L4D2 kick votes expect a user ID. Normalize callers that passed
        // a client index so the engine always receives the correct identifier.
        IntToString(GetClientUserId(target), normalizedArgument, sizeof(normalizedArgument));
    }

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(initiator));
    pack.WriteString(issue);
    pack.WriteString(normalizedArgument);
    pack.WriteString(requester);

    RequestFrame(Frame_ExecuteInternalVote, pack);

    RbsVoteLog(
        "Queued internal vote request: requester_plugin=\"%s\" initiator=\"%L\" issue=\"%s\" argument=\"%s\".",
        requester,
        initiator,
        issue,
        normalizedArgument
    );

    return true;
}

public void Frame_ExecuteInternalVote(any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();

    int initiatorUserId = pack.ReadCell();

    char issue[64];
    char voteArgument[128];
    char requester[PLATFORM_MAX_PATH];

    pack.ReadString(issue, sizeof(issue));
    pack.ReadString(voteArgument, sizeof(voteArgument));
    pack.ReadString(requester, sizeof(requester));
    delete pack;

    int initiator = GetClientOfUserId(initiatorUserId);

    if (!IsValidHumanClient(initiator))
    {
        RbsVoteLog(
            "Cancelled internal vote request at dispatch: requester_plugin=\"%s\" initiator_userid=%d issue=\"%s\" argument=\"%s\" reason=\"initiator_unavailable\".",
            requester,
            initiatorUserId,
            issue,
            voteArgument
        );
        return;
    }

    if (!IsSafeInternalVoteIssue(issue) || !IsSafeInternalVoteArgument(voteArgument))
    {
        RbsVoteLog(
            "Cancelled internal vote request at dispatch: requester_plugin=\"%s\" initiator=\"%L\" issue=\"%s\" argument=\"%s\" reason=\"unsafe_vote_text\".",
            requester,
            initiator,
            issue,
            voteArgument
        );
        return;
    }

    if (StrEqual(issue, "Kick", false))
    {
        int target = ResolveKickVoteTarget(voteArgument);

        if (!IsValidHumanClient(target) || target == initiator)
        {
            RbsVoteLog(
                "Cancelled internal kick vote request at dispatch: requester_plugin=\"%s\" initiator=\"%L\" argument=\"%s\" reason=\"target_unavailable_or_self\".",
                requester,
                initiator,
                voteArgument
            );
            return;
        }
    }

    SetInternalVoteDispatch(initiator, issue, voteArgument);

    if (voteArgument[0] == '\0')
    {
        FakeClientCommand(initiator, "callvote %s", issue);
    }
    else
    {
        FakeClientCommand(initiator, "callvote %s \"%s\"", issue, voteArgument);
    }

    ClearInternalVoteDispatch(initiator);

    RbsVoteLog(
        "Dispatched internal vote request: requester_plugin=\"%s\" initiator=\"%L\" issue=\"%s\" argument=\"%s\".",
        requester,
        initiator,
        issue,
        voteArgument
    );
}

void SetInternalVoteDispatch(int client, const char[] issue, const char[] voteArgument)
{
    g_bInternalVoteDispatch[client] = true;
    strcopy(g_sInternalVoteIssue[client], sizeof(g_sInternalVoteIssue[]), issue);
    strcopy(g_sInternalVoteArgument[client], sizeof(g_sInternalVoteArgument[]), voteArgument);
}

void ClearInternalVoteDispatch(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_bInternalVoteDispatch[client] = false;
    g_sInternalVoteIssue[client][0] = '\0';
    g_sInternalVoteArgument[client][0] = '\0';
}

bool IsMatchingInternalVoteDispatch(int client, const char[] issue, const char[] voteArgument)
{
    if (client < 1 || client > MaxClients || !g_bInternalVoteDispatch[client])
    {
        return false;
    }

    return StrEqual(issue, g_sInternalVoteIssue[client], false)
        && StrEqual(voteArgument, g_sInternalVoteArgument[client], false);
}

bool IsSafeInternalVoteIssue(const char[] issue)
{
    if (issue[0] == '\0')
    {
        return false;
    }

    for (int i = 0; issue[i] != '\0'; i++)
    {
        bool alphaNumeric = (issue[i] >= 'A' && issue[i] <= 'Z')
            || (issue[i] >= 'a' && issue[i] <= 'z')
            || (issue[i] >= '0' && issue[i] <= '9')
            || issue[i] == '_';

        if (!alphaNumeric)
        {
            return false;
        }
    }

    return true;
}

bool IsSafeInternalVoteArgument(const char[] voteArgument)
{
    for (int i = 0; voteArgument[i] != '\0'; i++)
    {
        if (voteArgument[i] == '"'
            || voteArgument[i] == ';'
            || voteArgument[i] == '\n'
            || voteArgument[i] == '\r')
        {
            return false;
        }
    }

    return true;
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

    strcopy(buffer, maxlen, issue);
}

void PlayBuzzer()
{
    EmitSoundToAll(BUZZER_SOUND);
}

bool IsValidHumanClient(int client)
{
    return client >= 1 && client <= MaxClients && IsClientInGame(client) && !IsFakeClient(client);
}

#pragma semicolon 1
#pragma newdecls required
#pragma dynamic 131072

/*
 * L4D2 RBS PDATA - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. Register the shared library as "l4d2_rbs_pdata".
 * 6. Every public player-data native receives a SourceMod client index.
 * 7. Use Steam2 IDs internally for database-backed player identification.
 * 8. gamesdb.steam_users is the first authority for runtime membership. Trust only is_member=1 records whose group_updated_at is within g_iMembershipCheckDays.
 * 9. If the database row is missing, is_member=0, or stale, compare the player's SteamID64 against the shared XML cache and use that result only to insert/update gamesdb.
 * 10. After an XML-cache membership upsert, read the stored database row back; only database results update g_bRuntimeMember.
 * 11. RBSPData_IsMember returns the per-client runtime boolean. It never queries SQL or the XML cache synchronously.
 * 12. A runtime membership result expires when its database timestamp is older than g_iMembershipCheckDays; clear it and start the normal asynchronous database resolution.
 * 13. !groupcheck unconditionally writes is_member=1 with group_updated_at set to g_iMembershipCheckDays minus one day ago, then adopts the database readback. It never refreshes or modifies the XML cache.
 * 14. !pdatatest unconditionally writes is_member=0 and immediately sets the caller's runtime membership to false. It is a real database/runtime non-member test, not a separate override.
 * 15. XML synchronization is independent of membership resolution. Refresh the shared file on plugin start and round start, using its one-hour TTL.
 * 16. Fetch Steam Community XML pages sequentially through SteamWorks HTTP; validate group ID, counts, pagination and unique IDs; publish only a complete roster.
 * 17. One shared native filesystem lock per group prevents concurrent writers; never steal an orphan lock automatically.
 * 18. Use the cache's cached_at timestamp for XML-derived database writes. Older observations cannot overwrite newer database rows.
 * 19. Preserve existing officer status for members because the XML roster cannot verify officers; clear officer status on confirmed non-members.
 * 20. Enforce steam_users.banned_until independently during connect/reload/minute-recovery database reads.
 * 21. On plugin load/reload, prepare the four owned gamesdb tables with a short-lived connection, then bootstrap already-connected human players.
 * 22. gamesdb is never held open while idle. Connect/reload reads, membership writes and minute transactions use short-lived connection handles.
 * 23. IP/ping/chat writes never run during connect/reload processing. The six-sample minute checkpoint is the only IP/ping/chat write path.
 * 24. The minute write batch is one transaction over one short-lived gamesdb connection.
 * 25. Keep one row per player/IP pair in rbs_pdata_ips, refreshing the cached name/GeoIP values and last-seen time on reuse.
 * 26. Use one global repeating 10-second timer to collect every connected human player's corrected m_iPing scoreboard value.
 * 27. A persistence cycle is eligible only after six consecutive 10-second samples are all valid and greater than zero.
 * 28. Keep only the latest 300 stored one-minute ping averages per player; average ping reads the latest 30 stored samples regardless of age.
 * 29. Steam authentication status is never an identity gate. Use the engine-exposed Steam2/SteamID64 identifiers with validation disabled.
 * 30. Points and rank read the l4dstats players table using the existing l4d_stats_dbprefix and are resolved on demand.
 * 31. Announce owns chat capture; PData buffers original and English text without doing SQL, and persists it in the minute transaction.
 * 32. Remove obsolete membership gateways, roster-driven runtime overrides, verbose groupcheck feedback, and membership retry timers.
 * 33. Database failures are written to the server error log. Keep SQL, ban and group-cache diagnostics clearly separated.
 * 34. After successful !gb database readback, send both localized chat lines and the same two-line PrintHintText hint; max 70 Unicode characters per hint line.
 */

// Version 1.57 - Accept an exact plain-chat "gb" in public/team chat without matching longer messages.
// Version 1.56 - End every localized !gb perks instruction with the exact !menu command.
// Version 1.55 - Show both localized !gb approval chat lines and the matching two-line PrintHintText hint.
// Version 1.54 - Show the localized two-line !gb approval hint with PrintHintText; validate exactly two lines of max 70 Unicode characters.
// Version 1.53 - Prepare localized !gb approval guidance directing players to !menu for perks.
// Version 1.52 - Restore gamesdb as the first membership authority; XML cache only updates DB rows, simplify !groupcheck and make !pdatatest persist a real non-member result.
// Version 1.50 - Grant round-scoped temporary membership to failed manual groupcheck callers; reset the caller cooldown each round.
// Version 1.49 - Move chat capture to announce via begin/complete natives; preserve original identity and timestamp, buffer original ~ English, and expire unfinished requests safely.
// Version 1.48 - Resolve membership on PutInServer/PostAdminCheck and on every unresolved RBSPData_IsMember call; retry unresolved clients until a current-roster result is obtained, then stop.
// Version 1.47 - Ignore Steam authentication status for identity lookup; resolve membership and PData records from exposed Steam identifiers with validation disabled.
// Version 1.46 - Remove the unused group-download state flag reported by the SourceMod compiler; no runtime behavior change.
// Version 1.45 - Replace per-player groupcheck narration with two progress messages and consolidated localized party result lists; split long lists safely.
// Version 1.44 - Public results for every connected human; one last-caller cooldown per instance and party feedback independent of caller disconnect.
// Version 1.43 - Correct SourceMod ReplySource enum constant to SM_REPLY_TO_CHAT.
// Version 1.42 - Restrict groupcheck triggers, localize public progress and named results, and enforce a 15-minute per-account manual cooldown.
// Version 1.41 - Increase HTTP inactivity and routine timeouts, leave certificate handling to SteamWorks defaults and log precise HTTP submission failure stages.
// Version 1.40 - Separate active in-memory membership roster from shared-file refresh: background plugin/round refreshes retain the old snapshot; only first bootstrap and manual groupcheck adopt a new snapshot.
// Version 1.38 - Simplify QueryPlayerMembership to return NotMember only for a confirmed negative roster lookup; every other condition returns Member.
// Version 1.37 - Make RBSPData_IsMember fail-open: only a confirmed non-member returns 0; unknown or unavailable membership returns 1.
// Version 1.36 - Immediately persist every successful roster comparison, including joins and all-player passes, using the roster timestamp and existing guarded upsert.
// Version 1.35 - Separate group roster, ban and SQL diagnostics; clarify that manual officer values are insert defaults, not verified officer status.
// Version 1.34 - Preserve group SteamID64 as prefixed KeyValues text; diagnose cache publication stages and validate exact readback roster.
// Version 1.33 - Fix first-start cache directory and lock permissions; recover legacy directory mode and report filesystem failures.
// Version 1.32 - Shared one-hour Steam Community XML roster cache, round-scoped membership, coordinated full refresh and localized progress.
// Version 1.31 - Trace manual and automatic group checks, SteamWorks callbacks, cache decisions and persistence outcomes in server logs.
// Version 1.30 - Direct manual SteamWorks group checks with a ten-second cooldown, request timeout and immediate write-only membership cache update.
// Version 1.29 - Trigger groupcheck from any human chat message containing "groupcheck" while avoiding duplicate handling of native !groupcheck and /groupcheck chat commands.
// Version 1.28 - Remove OnMapStart bootstrap dependency and make the natural minute checkpoint self-heal missing/stale runtime player state before persistence eligibility.
// Version 1.27 - Buffer say/say_team in memory and flush chat after ping persistence in the existing minute transaction; retain buffered rows on failure.
// Version 1.26 - Add rbs_pdata_chat and persist every human say/say_team message with Steam2 ID, name, hostname room and timestamp.
// Version 1.25 - Remove the obsolete QueryPlayerMembership logError parameter so the source compiles without warning 203.
// Version 1.24 - Rename the map-transition runtime-reset event handler to match its actual purpose.
// Version 1.23 - Move map-change runtime clearing to map_transition; OnMapStart only re-bootstraps already-connected humans.
// Version 1.22 - Make gamesdb pdata deterministic: runtime-only connect bootstrap, six-valid-sample transactional minute writes, and no idle gamesdb connection.
// Version 1.21 - Lock mixed synchronous/threaded DBI access so SourceMod cannot corrupt the MySQL driver connection.
// Version 1.20 - Replace reconnect/per-client retry storms with one serialized gamesdb recovery path and ignore stale DB callbacks.
// Version 1.19 - Decouple IP/ping tracking from validated Steam authorization and run SteamWorks membership refresh only after pdata tracking.
// Version 1.18 - Guard synchronous SELECT result sets and reconnect gamesdb one second after a lost/failed connection.
// Version 1.17 - Retry connect/reload membership SQL failures every second instead of treating a database error as a non-member result.
// Version 1.16 - Keep the latest 300 minute-ping samples per player and average the latest 30 samples regardless of age; return 0 when no history exists.
// Version 1.15 - Mirror SourceMod GeoIP names/codes in dedicated IP-history columns/natives and store the player's name.
// Version 1.14 - Store and return GeoIP subdivision/state codes and two-letter country codes instead of full names.
// Version 1.13 - Move steam_users banned_until enforcement from MOTD into pdata.
// Version 1.12 - Keep pdata limited to Steam group checking/refreshing and result reporting.
// Version 1.11 - Remove manual group-check state; every SteamWorks group result may show player feedback.
// Version 1.10 - Move sm_groupcheck into pdata using the direct pdata-member -> SteamWorks fallback flow.
// Version 1.09 - Store one six-sample minute ping average, retain five hours on connect/reload, and average the last 30 minutes in SQL.
// Version 1.08 - Remove per-client connection/group state flags; always rerun IP/ping cleanup and use direct pdata-member -> SteamWorks fallback.
// Version 1.07 - Remove ping-cleanup gating and use one plugin-lifetime global 10-second ping sampler for all connected human players.
// Version 1.06 - Check fresh pdata membership first and only fall back to SteamWorks for non-members or stale/unconfirmed records.
// Version 1.05 - Refresh Steam group membership through SteamWorks on player connect and plugin load/reload.
// Version 1.04 - Check already-connected players on plugin load/reload and log their IP/GeoIP result.
// Version 1.03 - Add IP/GeoIP history, 10-second ping history and SQL average-ping lookup.
// Version 1.02 - Own steam_users creation and ignore membership results older than one week.
// Version 1.01 - Resolve membership directly from gamesdb.steam_users.
// Version 1.00 - Initial shared player-data provider.

#include <sourcemod>
#include <sdktools>
#include <geoip>
#include <SteamWorks>
#include <multicolors>

#define PLUGIN_VERSION "1.57"
#define DEBUG_PDATA 1
#define MEMBERSHIP_DATABASE_CONFIG "gamesdb"
#define MEMBERSHIP_DATABASE_TABLE "steam_users"
#define PLAYER_IP_DATABASE_TABLE "rbs_pdata_ips"
#define PLAYER_PING_DATABASE_TABLE "rbs_pdata_pings"
#define PLAYER_CHAT_DATABASE_TABLE "rbs_pdata_chat"
#define STATS_DATABASE_CONFIG "l4dstats"
#define STEAM_GROUP_ID "103582791475632494"
#define GROUP_CACHE_DIR "data/l4d2_rbs_pdata"
#define GROUP_CACHE_ROOT "SteamGroupMembers"
#define GROUP_CACHE_SCHEMA 2
#define GROUP_CACHE_TTL 3600
#define GROUP_DIR_MODE 0x1FD // 509 decimal = POSIX 0775; SourcePawn 0775 is decimal.
#define GROUP_MAX_PAGES 100
#define GROUP_MAX_XML_BYTES 262144
#define GROUP_HTTP_ACTIVITY_TIMEOUT 60
#define GROUP_ROUTINE_TIMEOUT 300.0
#define PING_SAMPLE_INTERVAL 10.0
#define PING_SAMPLES_PER_AVERAGE 6
#define MAX_IP_LENGTH 46
#define MAX_GEO_NAME_LENGTH 96
#define MAX_GEO_REGION_CODE_LENGTH 12
#define MAX_GEO_COUNTRY_CODE_LENGTH 3
#define MAX_GEO_ESCAPED_LENGTH ((MAX_GEO_NAME_LENGTH * 2) + 1)
#define MAX_GEO_REGION_CODE_ESCAPED_LENGTH ((MAX_GEO_REGION_CODE_LENGTH * 2) + 1)
#define MAX_GEO_COUNTRY_CODE_ESCAPED_LENGTH ((MAX_GEO_COUNTRY_CODE_LENGTH * 2) + 1)
#define MAX_PLAYER_NAME_ESCAPED_LENGTH ((MAX_NAME_LENGTH * 2) + 1)
#define MAX_CHAT_ORIGINAL_LENGTH 256
#define MAX_CHAT_TRANSLATION_LENGTH 1024
#define MAX_CHAT_MESSAGE_LENGTH (MAX_CHAT_ORIGINAL_LENGTH + MAX_CHAT_TRANSLATION_LENGTH + 2)
#define CHAT_PENDING_EXPIRY 35 // seconds; longer than announce's 30-second deadline
#define MAX_CHAT_MESSAGE_ESCAPED_LENGTH ((MAX_CHAT_MESSAGE_LENGTH * 2) + 1)
#define MAX_CHAT_ROOM_NAME_LENGTH 256
#define MAX_CHAT_ROOM_NAME_ESCAPED_LENGTH ((MAX_CHAT_ROOM_NAME_LENGTH * 2) + 1)
#define DB_DATETIME_LEN 32

#define RBS_PDATA_POINTS_UNAVAILABLE -1
#define RBS_PDATA_RANK_UNAVAILABLE 2147483647
#define RBS_PDATA_PING_UNAVAILABLE 2147483647

enum PDataForcedMembershipMode
{
    PDataForcedMembership_GroupCheck = 1,
    PDataForcedMembership_Test = 2
};

public Plugin myinfo =
{
    name = "l4d2_rbs_pdata",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

Database g_hStatsDatabase = null;
Handle g_hPingSampleTimer = null;
bool g_bPDataSchemaReady = false;
bool g_bPDataSchemaConnectPending = false;
bool g_bMinutePersistenceConnectPending = false;
bool g_bMinutePersistenceTransactionPending = false;
Database g_hMinutePersistenceDatabase = null;
ArrayList g_hChatBuffer = null;
ArrayList g_hPendingChats = null; // pdata-owned submission snapshots; never part of an in-flight SQL batch
int g_iMinuteWriteChatCount = 0;
int g_iPingSampleTick = 0;
int g_iPlayerPingSampleSum[MAXPLAYERS + 1];
int g_iPlayerPingSampleCount[MAXPLAYERS + 1];
int g_iMinuteWritePing[MAXPLAYERS + 1];
int g_iMinuteWriteUserId[MAXPLAYERS + 1];
int g_iRuntimeUserId[MAXPLAYERS + 1];
int g_iRuntimeGeneration[MAXPLAYERS + 1];
bool g_bBootstrapDatabasePending[MAXPLAYERS + 1];
bool g_bBootstrapDatabaseReadComplete[MAXPLAYERS + 1];
bool g_bRuntimeConnectionKnown[MAXPLAYERS + 1];
char g_sRuntimeSteamId[MAXPLAYERS + 1][32];
char g_sRuntimeName[MAXPLAYERS + 1][MAX_NAME_LENGTH];
char g_sRuntimeIp[MAXPLAYERS + 1][MAX_IP_LENGTH];
char g_sRuntimeCity[MAXPLAYERS + 1][MAX_GEO_NAME_LENGTH];
char g_sRuntimeRegionCode[MAXPLAYERS + 1][MAX_GEO_REGION_CODE_LENGTH];
char g_sRuntimeCode2[MAXPLAYERS + 1][MAX_GEO_COUNTRY_CODE_LENGTH];
char g_sRuntimeRegion[MAXPLAYERS + 1][MAX_GEO_NAME_LENGTH];
char g_sRuntimeCountry[MAXPLAYERS + 1][MAX_GEO_NAME_LENGTH];
bool g_bRuntimeMembershipKnown[MAXPLAYERS + 1];
bool g_bRuntimeMember[MAXPLAYERS + 1];
int g_iRuntimeGroupUpdatedAt[MAXPLAYERS + 1];
StringMap g_hPendingRoster = null;
Handle g_hGroupHTTP = null;
Handle g_hGroupTimer = null;
char g_sGroupDirectory[PLATFORM_MAX_PATH];
char g_sGroupCachePath[PLATFORM_MAX_PATH];
char g_sGroupLockPath[PLATFORM_MAX_PATH];
char g_sGroupTempPath[PLATFORM_MAX_PATH];
bool g_bGroupRoutineActive;
bool g_bGroupOwnsLock;
int g_iGroupSerial;
int g_iGroupPage;
int g_iGroupPages;
int g_iGroupExpectedCount;
float g_fGroupStarted;
int g_iMembershipCheckDays = 7;
char g_sStatsDatabasePrefix[64];

char g_sStatsTotalPoints[1024] = "points + points_survivors + points_infected + points_realism + points_survival + points_scavenge_survivors + points_scavenge_infected + points_realism_survivors + points_realism_infected + points_mutations";

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errorMax)
{
    CreateNative("RBSPData_IsMember", Native_IsMember);
    CreateNative("RBSPData_GetPoints", Native_GetPoints);
    CreateNative("RBSPData_GetRank", Native_GetRank);
    CreateNative("RBSPData_GetPing", Native_GetPing);
    CreateNative("RBSPData_GetAveragePing", Native_GetAveragePing);
    CreateNative("RBSPData_GetIP", Native_GetIP);
    CreateNative("RBSPData_GetCity", Native_GetCity);
    CreateNative("RBSPData_GetRegionCode", Native_GetRegionCode);
    CreateNative("RBSPData_GetCode2", Native_GetCode2);
    CreateNative("RBSPData_GetRegion", Native_GetRegion);
    CreateNative("RBSPData_GetCountry", Native_GetCountry);

    CreateNative("RBSPData_BeginChat", Native_BeginChat);
    CreateNative("RBSPData_CompleteChat", Native_CompleteChat);

    RegPluginLibrary("l4d2_rbs_pdata");
    return APLRes_Success;
}

public void OnPluginStart()
{
    EngineVersion game = GetEngineVersion();
    if (game != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    RegConsoleCmd(
        "sm_groupcheck",
        Command_GroupCheck,
        "Grant one-day temporary membership status."
    );
    RegConsoleCmd(
        "sm_gb",
        Command_GroupCheck,
        "Grant one-day temporary membership status."
    );
    RegConsoleCmd(
        "sm_pdatatest",
        Command_PDataTest,
        "Force a real non-member database/runtime state for testing."
    );

    AddCommandListener(Command_Say, "say");
    AddCommandListener(Command_Say, "say_team");

    LoadTranslations("l4d2_rbs_pdata.phrases");
    HookEventEx("map_transition", Event_MapTransition);
    HookEventEx("round_start", Event_GroupRoundStart);

    ReadStatsDatabasePrefix();

    if (g_hChatBuffer == null)
    {
        g_hChatBuffer = new ArrayList();
    }

    ResetAllClientRuntimeData();
    InitGroupCache();
    RefreshGroupCache("plugin_start");
    StartPingSampling();
    PreparePDataSchema();
    ConnectStatsDatabase();
}

public void OnPluginEnd()
{
    StopPingSampling();
    delete g_hGroupTimer;
    delete g_hGroupHTTP;
    delete g_hPendingRoster;
    ReleaseGroupLock();

    if (g_hMinutePersistenceDatabase != null)
    {
        delete g_hMinutePersistenceDatabase;
        g_hMinutePersistenceDatabase = null;
    }

    if (g_hStatsDatabase != null)
    {
        delete g_hStatsDatabase;
        g_hStatsDatabase = null;
    }

    ClearPendingChats();
    ClearChatBuffer();
}

public void Event_MapTransition(Event event, const char[] name, bool dontBroadcast)
{
    ResetAllClientRuntimeData();
    g_iPingSampleTick = 0;
    BootstrapConnectedClients("map_transition");

    LogMessage(
        "[RBS PDATA] Runtime player-data state erased for map transition; connected players are resolving membership from gamesdb."
    );
}

public void OnClientPutInServer(int client)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    ResetClientRuntimeData(client);
    TrackClientConnection(client, "put_in_server");
}

public void OnClientPostAdminCheck(int client)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    // OnClientPutInServer may already have resolved this connection. Do not
    // erase a successful result merely because the later admin callback fired.
    if (g_iRuntimeUserId[client] != GetClientUserId(client))
    {
        ResetClientRuntimeData(client);
    }

    TrackClientConnection(client, "post_admin_check");
}

public void OnClientDisconnect(int client)
{
    ResetClientRuntimeData(client);
}

// Capture identity before the asynchronous translation; no client slot or
// database connection is needed when the result eventually arrives.
public int Native_BeginChat(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    if (!IsHumanClient(client)) return 0;

    char original[MAX_CHAT_ORIGINAL_LENGTH];
    GetNativeString(2, original, sizeof(original));
    TrimString(original);
    if (original[0] == '\0') return 0;

    char steamId[32];
    if (!GetClientTrackingSteam2Id(client, steamId, sizeof(steamId)))
    {
        LogError("[RBS PDATA] Chat row skipped because Steam2 ID is unavailable: client=%d.", client);
        return 0;
    }

    char playerName[MAX_NAME_LENGTH], roomName[MAX_CHAT_ROOM_NAME_LENGTH];
    GetClientName(client, playerName, sizeof(playerName));
    GetCurrentChatRoomName(roomName, sizeof(roomName));
    if (g_hPendingChats == null) g_hPendingChats = new ArrayList();

    // Nonzero random ticket avoids reusing small sequential IDs after reload.
    int ticket = GetURandomInt();
    while (ticket <= 0 || FindPendingChat(ticket) != -1)
    {
        ticket = GetURandomInt();
    }

    DataPack pending = new DataPack();
    pending.WriteCell(ticket);
    pending.WriteCell(GetTime());
    pending.WriteString(steamId);
    pending.WriteString(playerName);
    pending.WriteString(roomName);
    pending.WriteString(original);
    g_hPendingChats.Push(pending);
    return ticket;
}

int FindPendingChat(int ticket)
{
    if (ticket <= 0 || g_hPendingChats == null) return -1;
    for (int i = 0; i < g_hPendingChats.Length; i++)
    {
        DataPack pending = view_as<DataPack>(g_hPendingChats.Get(i));
        pending.Reset();
        if (pending.ReadCell() == ticket) return i;
    }
    return -1;
}

public int Native_CompleteChat(Handle plugin, int numParams)
{
    int index = FindPendingChat(GetNativeCell(1));
    if (index == -1) return false; // expired, completed or unavailable; never duplicate

    char english[MAX_CHAT_TRANSLATION_LENGTH];
    GetNativeString(2, english, sizeof(english));
    TrimString(english);
    FinalizePendingChat(index, english);
    return true;
}

void FinalizePendingChat(int index, const char[] english)
{
    DataPack pending = view_as<DataPack>(g_hPendingChats.Get(index));
    g_hPendingChats.Erase(index); // claim exactly once before buffering
    pending.Reset();
    pending.ReadCell(); // ticket
    int timestamp = pending.ReadCell();
    char steamId[32], playerName[MAX_NAME_LENGTH], roomName[MAX_CHAT_ROOM_NAME_LENGTH];
    char original[MAX_CHAT_ORIGINAL_LENGTH], message[MAX_CHAT_MESSAGE_LENGTH];
    pending.ReadString(steamId, sizeof(steamId));
    pending.ReadString(playerName, sizeof(playerName));
    pending.ReadString(roomName, sizeof(roomName));
    pending.ReadString(original, sizeof(original));
    delete pending;

    if (english[0] == '\0') strcopy(message, sizeof(message), original);
    else FormatEx(message, sizeof(message), "%s ~ %s", original, english);

    if (g_hChatBuffer == null) g_hChatBuffer = new ArrayList();
    DataPack chat = new DataPack();
    chat.WriteString(steamId);
    chat.WriteString(playerName);
    chat.WriteString(roomName);
    chat.WriteCell(timestamp);
    chat.WriteString(message);
    g_hChatBuffer.Push(chat);
}

// If announce disappears or never completes a request, retain its original.
// Sweep on the existing sampler, including when no humans remain connected.
void ExpirePendingChats()
{
    if (g_hPendingChats == null) return;
    int now = GetTime();
    for (int i = g_hPendingChats.Length - 1; i >= 0; i--)
    {
        DataPack pending = view_as<DataPack>(g_hPendingChats.Get(i));
        pending.Reset();
        pending.ReadCell();
        int timestamp = pending.ReadCell();
        if (now - timestamp >= CHAT_PENDING_EXPIRY) FinalizePendingChat(i, "");
    }
}

void ClearPendingChats()
{
    if (g_hPendingChats == null) return;
    for (int i = 0; i < g_hPendingChats.Length; i++)
    {
        DataPack pending = view_as<DataPack>(g_hPendingChats.Get(i));
        delete pending;
    }
    delete g_hPendingChats;
}

void GetCurrentChatRoomName(char[] roomName, int maxlen)
{
    roomName[0] = '\0';

    ConVar hostname = FindConVar("hostname");
    if (hostname == null)
    {
        return;
    }

    hostname.GetString(roomName, maxlen);
    TrimString(roomName);
}

void AddBufferedChatQueries(Database db, Transaction txn, int chatCount)
{
    if (g_hChatBuffer == null || chatCount <= 0)
    {
        return;
    }

    int available = g_hChatBuffer.Length;
    if (chatCount > available)
    {
        chatCount = available;
    }

    for (int i = 0; i < chatCount; i++)
    {
        DataPack chat = view_as<DataPack>(g_hChatBuffer.Get(i));
        if (chat == null)
        {
            continue;
        }

        chat.Reset();

        char steamId[32];
        char playerName[MAX_NAME_LENGTH];
        char roomName[MAX_CHAT_ROOM_NAME_LENGTH];
        char message[MAX_CHAT_MESSAGE_LENGTH];

        chat.ReadString(steamId, sizeof(steamId));
        chat.ReadString(playerName, sizeof(playerName));
        chat.ReadString(roomName, sizeof(roomName));
        int chatTimestamp = chat.ReadCell();
        chat.ReadString(message, sizeof(message));

        char escapedSteamId[65];
        char escapedPlayerName[MAX_PLAYER_NAME_ESCAPED_LENGTH];
        char escapedRoomName[MAX_CHAT_ROOM_NAME_ESCAPED_LENGTH];
        char escapedMessage[MAX_CHAT_MESSAGE_ESCAPED_LENGTH];

        db.Escape(steamId, escapedSteamId, sizeof(escapedSteamId));
        db.Escape(playerName, escapedPlayerName, sizeof(escapedPlayerName));
        db.Escape(roomName, escapedRoomName, sizeof(escapedRoomName));
        db.Escape(message, escapedMessage, sizeof(escapedMessage));

        char query[MAX_CHAT_MESSAGE_ESCAPED_LENGTH + MAX_CHAT_ROOM_NAME_ESCAPED_LENGTH + MAX_PLAYER_NAME_ESCAPED_LENGTH + 512];
        FormatEx(
            query,
            sizeof(query),
            "INSERT INTO `%s` (`steamid`, `player_name`, `room_name`, `timestamp`, `message`) "
            ... "VALUES ('%s', '%s', '%s', FROM_UNIXTIME(%d), '%s');",
            PLAYER_CHAT_DATABASE_TABLE,
            escapedSteamId,
            escapedPlayerName,
            escapedRoomName,
            chatTimestamp,
            escapedMessage
        );
        txn.AddQuery(query);
    }
}

void DiscardBufferedChats(int chatCount)
{
    if (g_hChatBuffer == null || chatCount <= 0)
    {
        return;
    }

    while (chatCount > 0 && g_hChatBuffer.Length > 0)
    {
        DataPack chat = view_as<DataPack>(g_hChatBuffer.Get(0));
        if (chat != null)
        {
            delete chat;
        }

        g_hChatBuffer.Erase(0);
        chatCount--;
    }
}

void ClearChatBuffer()
{
    if (g_hChatBuffer == null)
    {
        return;
    }

    while (g_hChatBuffer.Length > 0)
    {
        DataPack chat = view_as<DataPack>(g_hChatBuffer.Get(0));
        if (chat != null)
        {
            delete chat;
        }

        g_hChatBuffer.Erase(0);
    }

    delete g_hChatBuffer;
    g_hChatBuffer = null;
    g_iMinuteWriteChatCount = 0;
}

void ReadStatsDatabasePrefix()
{
    g_sStatsDatabasePrefix[0] = '\0';

    ConVar statsPrefix = FindConVar("l4d_stats_dbprefix");
    if (statsPrefix == null)
    {
        return;
    }

    statsPrefix.GetString(g_sStatsDatabasePrefix, sizeof(g_sStatsDatabasePrefix));
    TrimString(g_sStatsDatabasePrefix);
}


void PreparePDataSchema()
{
    if (g_bPDataSchemaConnectPending)
    {
        return;
    }

    g_bPDataSchemaConnectPending = true;
    SQL_TConnect(SQL_OnPDataSchemaConnect, MEMBERSHIP_DATABASE_CONFIG);
}

public void SQL_OnPDataSchemaConnect(Handle owner, Handle hndl, const char[] error, any data)
{
    g_bPDataSchemaConnectPending = false;

    if (hndl == null)
    {
        g_bPDataSchemaReady = false;
        LogError(
            "[RBS PDATA] [SQL] Schema database connection failed for configuration=\"%s\": %s",
            MEMBERSHIP_DATABASE_CONFIG,
            error
        );
        BootstrapConnectedClients("plugin_load_reload");
        return;
    }

    Database db = view_as<Database>(hndl);
    g_bPDataSchemaReady = EnsurePDataTables(db);
    delete db;

    BootstrapConnectedClients("plugin_load_reload");
}

bool EnsurePDataTables(Database db)
{
    if (db == null)
    {
        return false;
    }

    char query[3072];

    FormatEx(
        query,
        sizeof(query),
        "CREATE TABLE IF NOT EXISTS `%s` ("
        ... "`steamid` VARCHAR(32) NOT NULL,"
        ... "`name` VARCHAR(64) NOT NULL DEFAULT '',"
        ... "`account_id` INT UNSIGNED NULL,"
        ... "`is_member` TINYINT(1) NULL,"
        ... "`is_officer` TINYINT(1) NULL,"
        ... "`group_updated_at` DATETIME NULL,"
        ... "`banned_until` DATETIME NULL,"
        ... "PRIMARY KEY (`steamid`)"
        ... ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;",
        MEMBERSHIP_DATABASE_TABLE
    );

    if (!SQL_FastQuery(db, query))
    {
        LogDatabaseFastQueryError(db, "ensure membership table", MEMBERSHIP_DATABASE_TABLE);
        return false;
    }

    FormatEx(
        query,
        sizeof(query),
        "CREATE TABLE IF NOT EXISTS `%s` ("
        ... "`steamid` VARCHAR(32) NOT NULL,"
        ... "`name` VARCHAR(128) NOT NULL DEFAULT '',"
        ... "`ip` VARCHAR(45) NOT NULL,"
        ... "`city` VARCHAR(96) NOT NULL DEFAULT '',"
        ... "`regioncode` VARCHAR(12) NOT NULL DEFAULT '',"
        ... "`code2` VARCHAR(3) NOT NULL DEFAULT '',"
        ... "`region` VARCHAR(96) NOT NULL DEFAULT '',"
        ... "`country` VARCHAR(96) NOT NULL DEFAULT '',"
        ... "`first_seen_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,"
        ... "`last_seen_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,"
        ... "PRIMARY KEY (`steamid`, `ip`),"
        ... "KEY `idx_steamid_last_seen` (`steamid`, `last_seen_at`),"
        ... "KEY `idx_name_last_seen` (`name`, `last_seen_at`)"
        ... ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;",
        PLAYER_IP_DATABASE_TABLE
    );

    if (!SQL_FastQuery(db, query))
    {
        LogDatabaseFastQueryError(db, "ensure player IP table", PLAYER_IP_DATABASE_TABLE);
        return false;
    }

    FormatEx(
        query,
        sizeof(query),
        "CREATE TABLE IF NOT EXISTS `%s` ("
        ... "`id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,"
        ... "`steamid` VARCHAR(32) NOT NULL,"
        ... "`ip` VARCHAR(45) NOT NULL,"
        ... "`ping` SMALLINT UNSIGNED NOT NULL,"
        ... "`sampled_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,"
        ... "PRIMARY KEY (`id`),"
        ... "KEY `idx_steamid_sampled` (`steamid`, `sampled_at`, `id`)"
        ... ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;",
        PLAYER_PING_DATABASE_TABLE
    );

    if (!SQL_FastQuery(db, query))
    {
        LogDatabaseFastQueryError(db, "ensure player ping table", PLAYER_PING_DATABASE_TABLE);
        return false;
    }

    FormatEx(
        query,
        sizeof(query),
        "CREATE TABLE IF NOT EXISTS `%s` ("
        ... "`id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,"
        ... "`steamid` VARCHAR(32) NOT NULL,"
        ... "`player_name` VARCHAR(128) NOT NULL DEFAULT '',"
        ... "`room_name` VARCHAR(255) NOT NULL DEFAULT '',"
        ... "`timestamp` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,"
        ... "`message` TEXT NOT NULL,"
        ... "PRIMARY KEY (`id`),"
        ... "KEY `idx_timestamp` (`timestamp`, `id`),"
        ... "KEY `idx_room_timestamp` (`room_name`(128), `timestamp`, `id`),"
        ... "KEY `idx_steamid_timestamp` (`steamid`, `timestamp`, `id`)"
        ... ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;",
        PLAYER_CHAT_DATABASE_TABLE
    );

    if (!SQL_FastQuery(db, query))
    {
        LogDatabaseFastQueryError(db, "ensure player chat table", PLAYER_CHAT_DATABASE_TABLE);
        return false;
    }

    return true;
}

void LogDatabaseFastQueryError(Database db, const char[] operation, const char[] table)
{
    char error[256];
    error[0] = '\0';
    SQL_GetError(db, error, sizeof(error));

    if (error[0] == '\0')
    {
        strcopy(error, sizeof(error), "unknown database error");
    }

    LogError(
        "[RBS PDATA] [SQL] Failed to %s table=\"%s\": %s",
        operation,
        table,
        error
    );
}

void ConnectStatsDatabase()
{
    SQL_TConnect(SQL_OnStatsConnect, STATS_DATABASE_CONFIG);
}

public void SQL_OnStatsConnect(Handle owner, Handle hndl, const char[] error, any data)
{
    if (hndl == null)
    {
        LogError(
            "[RBS PDATA] [SQL] Database connection failed for configuration=\"%s\": %s",
            STATS_DATABASE_CONFIG,
            error
        );
        return;
    }

    if (g_hStatsDatabase != null)
    {
        delete g_hStatsDatabase;
    }

    g_hStatsDatabase = view_as<Database>(hndl);
}

public int Native_IsMember(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    return IsPlayerMember(client);
}

public int Native_GetPoints(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    return GetPlayerPoints(client);
}

public int Native_GetRank(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    return GetPlayerRank(client);
}

public int Native_GetPing(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    return GetPlayerPing(client);
}

public int Native_GetAveragePing(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    return GetPlayerAveragePing(client);
}

public int Native_GetIP(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    int maxlen = GetNativeCell(3);

    char ip[MAX_IP_LENGTH];
    if (!GetPlayerIP(client, ip, sizeof(ip)))
    {
        SetNativeString(2, "", maxlen, true);
        return false;
    }

    SetNativeString(2, ip, maxlen, true);
    return true;
}

public int Native_GetCity(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    int maxlen = GetNativeCell(3);

    char city[MAX_GEO_NAME_LENGTH];
    if (!GetPlayerCity(client, city, sizeof(city)))
    {
        SetNativeString(2, "", maxlen, true);
        return false;
    }

    SetNativeString(2, city, maxlen, true);
    return true;
}

public int Native_GetRegionCode(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    int maxlen = GetNativeCell(3);

    char regionCode[MAX_GEO_REGION_CODE_LENGTH];
    if (!GetPlayerRegionCode(client, regionCode, sizeof(regionCode)))
    {
        SetNativeString(2, "", maxlen, true);
        return false;
    }

    SetNativeString(2, regionCode, maxlen, true);
    return true;
}

public int Native_GetCode2(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    int maxlen = GetNativeCell(3);

    char code2[MAX_GEO_COUNTRY_CODE_LENGTH];
    if (!GetPlayerCode2(client, code2, sizeof(code2)))
    {
        SetNativeString(2, "", maxlen, true);
        return false;
    }

    SetNativeString(2, code2, maxlen, true);
    return true;
}

public int Native_GetRegion(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    int maxlen = GetNativeCell(3);

    char region[MAX_GEO_NAME_LENGTH];
    if (!GetPlayerRegion(client, region, sizeof(region)))
    {
        SetNativeString(2, "", maxlen, true);
        return false;
    }

    SetNativeString(2, region, maxlen, true);
    return true;
}

public int Native_GetCountry(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    int maxlen = GetNativeCell(3);

    char country[MAX_GEO_NAME_LENGTH];
    if (!GetPlayerCountry(client, country, sizeof(country)))
    {
        SetNativeString(2, "", maxlen, true);
        return false;
    }

    SetNativeString(2, country, maxlen, true);
    return true;
}

bool IsMembershipTimestampFresh(int updatedAt)
{
    if (updatedAt <= 0 || g_iMembershipCheckDays <= 0)
    {
        return false;
    }

    int age = GetTime() - updatedAt;
    return age >= 0 && age <= (g_iMembershipCheckDays * 86400);
}

void ApplyDatabaseMembership(int client, bool isMember, int updatedAt, const char[] source)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    bool fresh = IsMembershipTimestampFresh(updatedAt);
    g_iRuntimeGroupUpdatedAt[client] = updatedAt;
    g_bRuntimeMembershipKnown[client] = fresh;
    g_bRuntimeMember[client] = fresh && isMember;

    SQLDebug("Runtime membership updated from database: client=%d userid=%d member=%d stored_at=%d fresh=%d source=%s.",
        client, GetClientUserId(client), g_bRuntimeMember[client], updatedAt, fresh, source);

    if (!fresh)
    {
        GroupDebug("Database membership result remains unresolved because group_updated_at is outside the %d-day validity window: client=%d userid=%d stored_at=%d source=%s.",
            g_iMembershipCheckDays, client, GetClientUserId(client), updatedAt, source);
    }
}

bool IsPlayerMember(int client)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    // The runtime result is valid only for the configured database freshness
    // window. Expiration clears it and starts the ordinary asynchronous DB path.
    if (g_bRuntimeMembershipKnown[client]
        && !IsMembershipTimestampFresh(g_iRuntimeGroupUpdatedAt[client]))
    {
        GroupDebug("Runtime membership expired: client=%d userid=%d stored_at=%d; starting database-first resolution.",
            client, GetClientUserId(client), g_iRuntimeGroupUpdatedAt[client]);

        g_bRuntimeMembershipKnown[client] = false;
        g_bRuntimeMember[client] = false;
        TrackClientConnection(client, "runtime_membership_expired");
    }

    return g_bRuntimeMember[client];
}

int GetPlayerPoints(int client)
{
    char steamId[32];
    if (!GetClientSteam2Id(client, steamId, sizeof(steamId)) || g_hStatsDatabase == null)
    {
        return RBS_PDATA_POINTS_UNAVAILABLE;
    }

    Database db = g_hStatsDatabase;
    SQL_LockDatabase(db);

    char escapedSteamId[65];
    db.Escape(steamId, escapedSteamId, sizeof(escapedSteamId));

    char query[1536];
    FormatEx(
        query,
        sizeof(query),
        "SELECT (%s) AS totalpoints FROM `%splayers` "
        ... "WHERE `steamid` = '%s' LIMIT 1;",
        g_sStatsTotalPoints,
        g_sStatsDatabasePrefix,
        escapedSteamId
    );

    DBResultSet results = SQL_Query(db, query);
    if (results == null || !results.HasResults)
    {
        char error[256];
        error[0] = '\0';

        SQL_GetError(db, error, sizeof(error));

        if (results != null)
        {
            delete results;
        }

        SQL_UnlockDatabase(db);

        if (error[0] == '\0')
        {
            strcopy(error, sizeof(error), "query returned no result set");
        }

        LogError(
            "[RBS PDATA] [SQL] GetPoints failed for steamid=\"%s\": %s",
            steamId,
            error
        );
        return RBS_PDATA_POINTS_UNAVAILABLE;
    }

    if (!results.FetchRow())
    {
        delete results;
        SQL_UnlockDatabase(db);
        return RBS_PDATA_POINTS_UNAVAILABLE;
    }

    int points = results.FetchInt(0);
    delete results;
    SQL_UnlockDatabase(db);
    return points;
}

int GetPlayerRank(int client)
{
    char steamId[32];
    if (!GetClientSteam2Id(client, steamId, sizeof(steamId)) || g_hStatsDatabase == null)
    {
        return RBS_PDATA_RANK_UNAVAILABLE;
    }

    Database db = g_hStatsDatabase;
    SQL_LockDatabase(db);

    char escapedSteamId[65];
    db.Escape(steamId, escapedSteamId, sizeof(escapedSteamId));

    char query[4096];
    FormatEx(
        query,
        sizeof(query),
        "SELECT (SELECT COUNT(*) + 1 FROM `%splayers` "
        ... "WHERE (%s) > (SELECT (%s) FROM `%splayers` WHERE `steamid` = '%s' LIMIT 1)) AS rankpos "
        ... "FROM `%splayers` WHERE `steamid` = '%s' LIMIT 1;",
        g_sStatsDatabasePrefix,
        g_sStatsTotalPoints,
        g_sStatsTotalPoints,
        g_sStatsDatabasePrefix,
        escapedSteamId,
        g_sStatsDatabasePrefix,
        escapedSteamId
    );

    DBResultSet results = SQL_Query(db, query);
    if (results == null || !results.HasResults)
    {
        char error[256];
        error[0] = '\0';

        SQL_GetError(db, error, sizeof(error));

        if (results != null)
        {
            delete results;
        }

        SQL_UnlockDatabase(db);

        if (error[0] == '\0')
        {
            strcopy(error, sizeof(error), "query returned no result set");
        }

        LogError(
            "[RBS PDATA] [SQL] GetRank failed for steamid=\"%s\": %s",
            steamId,
            error
        );
        return RBS_PDATA_RANK_UNAVAILABLE;
    }

    if (!results.FetchRow())
    {
        delete results;
        SQL_UnlockDatabase(db);
        return RBS_PDATA_RANK_UNAVAILABLE;
    }

    int rank = results.FetchInt(0);
    delete results;
    SQL_UnlockDatabase(db);

    return rank > 0 ? rank : RBS_PDATA_RANK_UNAVAILABLE;
}

int GetPlayerPing(int client)
{
    if (!IsHumanClient(client))
    {
        return RBS_PDATA_PING_UNAVAILABLE;
    }

    int playerResource = GetPlayerResourceEntity();
    if (playerResource == -1
        || !IsValidEntity(playerResource)
        || !HasEntProp(playerResource, Prop_Send, "m_iPing"))
    {
        return RBS_PDATA_PING_UNAVAILABLE;
    }

    int ping = GetEntProp(playerResource, Prop_Send, "m_iPing", 4, client);
    return ping > 0 ? ping : RBS_PDATA_PING_UNAVAILABLE;
}

int GetPlayerAveragePing(int client)
{
    char steamId[32];
    if (!GetClientTrackingSteam2Id(client, steamId, sizeof(steamId)))
    {
        return RBS_PDATA_PING_UNAVAILABLE;
    }

    char connectError[256];
    Database db = SQL_Connect(
        MEMBERSHIP_DATABASE_CONFIG,
        false,
        connectError,
        sizeof(connectError)
    );

    if (db == null)
    {
        LogError(
            "[RBS PDATA] [SQL] GetAveragePing could not open configuration=\"%s\" for steamid=\"%s\": %s",
            MEMBERSHIP_DATABASE_CONFIG,
            steamId,
            connectError
        );
        return RBS_PDATA_PING_UNAVAILABLE;
    }

    char escapedSteamId[65];
    db.Escape(steamId, escapedSteamId, sizeof(escapedSteamId));

    char query[768];
    FormatEx(
        query,
        sizeof(query),
        "SELECT COALESCE(ROUND(AVG(`ping`)), 0) AS average_ping FROM ("
        ... "SELECT `ping` FROM `%s` WHERE `steamid` = '%s' "
        ... "ORDER BY `id` DESC LIMIT 30"
        ... ") AS `recent_pings`;",
        PLAYER_PING_DATABASE_TABLE,
        escapedSteamId
    );

    DBResultSet results = SQL_Query(db, query);
    if (results == null || !results.HasResults)
    {
        char error[256];
        error[0] = '\0';
        SQL_GetError(db, error, sizeof(error));

        if (results != null)
        {
            delete results;
        }

        if (error[0] == '\0')
        {
            strcopy(error, sizeof(error), "query returned no result set");
        }

        LogError(
            "[RBS PDATA] [SQL] GetAveragePing failed for steamid=\"%s\": %s",
            steamId,
            error
        );
        delete db;
        return RBS_PDATA_PING_UNAVAILABLE;
    }

    int averagePing = 0;
    if (results.FetchRow())
    {
        averagePing = results.FetchInt(0);
    }

    delete results;
    delete db;
    return averagePing > 0 ? averagePing : 0;
}

bool GetPlayerIP(int client, char[] ip, int maxlen)
{
    ip[0] = '\0';

    if (!IsHumanClient(client))
    {
        return false;
    }

    return GetClientIP(client, ip, maxlen, true) && ip[0] != '\0';
}

bool GetGeoIpCity(const char[] ip, char[] city, int maxlen)
{
    if (maxlen <= 0)
    {
        return false;
    }

    city[0] = '\0';
    return GeoipCity(ip, city, maxlen, -1) && city[0] != '\0';
}

bool GetGeoIpRegionCode(const char[] ip, char[] regionCode, int maxlen)
{
    if (maxlen <= 0)
    {
        return false;
    }

    regionCode[0] = '\0';

    char value[MAX_GEO_REGION_CODE_LENGTH];
    value[0] = '\0';

    if (!GeoipRegionCode(ip, value) || value[0] == '\0')
    {
        return false;
    }

    strcopy(regionCode, maxlen, value);
    return regionCode[0] != '\0';
}

bool GetGeoIpCode2(const char[] ip, char[] code2, int maxlen)
{
    if (maxlen <= 0)
    {
        return false;
    }

    code2[0] = '\0';

    char value[MAX_GEO_COUNTRY_CODE_LENGTH];
    value[0] = '\0';

    if (!GeoipCode2(ip, value) || value[0] == '\0')
    {
        return false;
    }

    strcopy(code2, maxlen, value);
    return code2[0] != '\0';
}

bool GetGeoIpRegion(const char[] ip, char[] region, int maxlen)
{
    if (maxlen <= 0)
    {
        return false;
    }

    region[0] = '\0';
    return GeoipRegion(ip, region, maxlen, -1) && region[0] != '\0';
}

bool GetGeoIpCountry(const char[] ip, char[] country, int maxlen)
{
    if (maxlen <= 0)
    {
        return false;
    }

    country[0] = '\0';
    return GeoipCountry(ip, country, maxlen) && country[0] != '\0';
}

bool GetPlayerCity(int client, char[] city, int maxlen)
{
    if (maxlen <= 0)
    {
        return false;
    }

    city[0] = '\0';

    char ip[MAX_IP_LENGTH];
    if (!GetPlayerIP(client, ip, sizeof(ip)))
    {
        return false;
    }

    return GetGeoIpCity(ip, city, maxlen);
}

bool GetPlayerRegionCode(int client, char[] regionCode, int maxlen)
{
    if (maxlen <= 0)
    {
        return false;
    }

    regionCode[0] = '\0';

    char ip[MAX_IP_LENGTH];
    if (!GetPlayerIP(client, ip, sizeof(ip)))
    {
        return false;
    }

    return GetGeoIpRegionCode(ip, regionCode, maxlen);
}

bool GetPlayerCode2(int client, char[] code2, int maxlen)
{
    if (maxlen <= 0)
    {
        return false;
    }

    code2[0] = '\0';

    char ip[MAX_IP_LENGTH];
    if (!GetPlayerIP(client, ip, sizeof(ip)))
    {
        return false;
    }

    return GetGeoIpCode2(ip, code2, maxlen);
}

bool GetPlayerRegion(int client, char[] region, int maxlen)
{
    if (maxlen <= 0)
    {
        return false;
    }

    region[0] = '\0';

    char ip[MAX_IP_LENGTH];
    if (!GetPlayerIP(client, ip, sizeof(ip)))
    {
        return false;
    }

    return GetGeoIpRegion(ip, region, maxlen);
}

bool GetPlayerCountry(int client, char[] country, int maxlen)
{
    if (maxlen <= 0)
    {
        return false;
    }

    country[0] = '\0';

    char ip[MAX_IP_LENGTH];
    if (!GetPlayerIP(client, ip, sizeof(ip)))
    {
        return false;
    }

    return GetGeoIpCountry(ip, country, maxlen);
}

void StartPingSampling()
{
    StopPingSampling();

    g_iPingSampleTick = 0;
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientPingAccumulator(client);
    }

    g_hPingSampleTimer = CreateTimer(
        PING_SAMPLE_INTERVAL,
        Timer_CollectPlayerPingSamples,
        _,
        TIMER_REPEAT
    );
}

void StopPingSampling()
{
    if (g_hPingSampleTimer != null)
    {
        delete g_hPingSampleTimer;
        g_hPingSampleTimer = null;
    }
}

public Action Timer_CollectPlayerPingSamples(Handle timer)
{
    if (timer != g_hPingSampleTimer)
    {
        return Plugin_Stop;
    }

    CollectPlayerPingSamples();
    return Plugin_Continue;
}

void CollectPlayerPingSamples()
{
    ExpirePendingChats();
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsHumanClient(client))
        {
            continue;
        }

        int ping = GetPlayerPing(client);
        if (ping == RBS_PDATA_PING_UNAVAILABLE || ping <= 0)
        {
            continue;
        }

        g_iPlayerPingSampleSum[client] += ping;
        g_iPlayerPingSampleCount[client]++;
    }

    g_iPingSampleTick++;
    if (g_iPingSampleTick < PING_SAMPLES_PER_AVERAGE)
    {
        return;
    }

    g_iPingSampleTick = 0;

    bool hasEligiblePlayer = false;
    bool hasBufferedChat = g_hChatBuffer != null && g_hChatBuffer.Length > 0;
    bool persistenceBusy = g_bMinutePersistenceConnectPending
        || g_bMinutePersistenceTransactionPending
        || g_hMinutePersistenceDatabase != null;

    for (int client = 1; client <= MaxClients; client++)
    {
        g_iMinuteWritePing[client] = 0;
        g_iMinuteWriteUserId[client] = 0;

        if (!persistenceBusy && IsHumanClient(client))
        {
            SelfHealMinuteRuntimeState(client);

            if (g_bRuntimeConnectionKnown[client]
                && g_iRuntimeUserId[client] == GetClientUserId(client)
                && g_iPlayerPingSampleCount[client] == PING_SAMPLES_PER_AVERAGE)
            {
                int averagePing = RoundToNearest(
                    float(g_iPlayerPingSampleSum[client]) / float(PING_SAMPLES_PER_AVERAGE)
                );

                if (averagePing > 0)
                {
                    g_iMinuteWritePing[client] = averagePing;
                    g_iMinuteWriteUserId[client] = GetClientUserId(client);
                    hasEligiblePlayer = true;
                }
            }
        }

        ResetClientPingAccumulator(client);
    }

    if (persistenceBusy)
    {
        LogError("[RBS PDATA] [SQL] Minute persistence skipped because the previous gamesdb write is still active.");
        return;
    }

    if (!hasEligiblePlayer && !hasBufferedChat)
    {
        return;
    }

    g_bMinutePersistenceConnectPending = true;
    SQL_TConnect(SQL_OnMinutePersistenceConnect, MEMBERSHIP_DATABASE_CONFIG);
}

void SelfHealMinuteRuntimeState(int client)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    int userid = GetClientUserId(client);
    bool staleRuntimeUser = g_iRuntimeUserId[client] != 0
        && g_iRuntimeUserId[client] != userid;

    if (staleRuntimeUser)
    {
        int sampleSum = g_iPlayerPingSampleSum[client];
        int sampleCount = g_iPlayerPingSampleCount[client];

        ResetClientRuntimeData(client);

        g_iPlayerPingSampleSum[client] = sampleSum;
        g_iPlayerPingSampleCount[client] = sampleCount;
    }

    bool needsConnectionRecovery = !g_bRuntimeConnectionKnown[client]
        || g_iRuntimeUserId[client] != userid;
    bool needsMembershipRecovery = !g_bRuntimeMembershipKnown[client]
        || !IsMembershipTimestampFresh(g_iRuntimeGroupUpdatedAt[client]);

    // Membership state never replaces the independent automatic ban read.
    bool needsBootstrapRead = !g_bBootstrapDatabaseReadComplete[client]
        && !g_bBootstrapDatabasePending[client];

    if (!needsConnectionRecovery && !needsMembershipRecovery && !needsBootstrapRead)
    {
        return;
    }

    if (needsMembershipRecovery && g_bRuntimeMembershipKnown[client])
    {
        g_bRuntimeMembershipKnown[client] = false;
        g_bRuntimeMember[client] = false;
    }

    TrackClientConnection(client, "minute_self_heal");

    if (needsConnectionRecovery && g_bRuntimeConnectionKnown[client])
    {
        LogMessage(
            "[RBS PDATA] Minute self-heal rebuilt runtime connection snapshot: client=%d userid=%d steamid=\"%s\" ip=\"%s\".",
            client,
            userid,
            g_sRuntimeSteamId[client],
            g_sRuntimeIp[client]
        );
    }
}

void ResetClientPingAccumulator(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_iPlayerPingSampleSum[client] = 0;
    g_iPlayerPingSampleCount[client] = 0;
}

public void SQL_OnMinutePersistenceConnect(Handle owner, Handle hndl, const char[] error, any data)
{
    g_bMinutePersistenceConnectPending = false;

    if (hndl == null)
    {
        LogError(
            "[RBS PDATA] [SQL] Minute persistence could not open configuration=\"%s\": %s",
            MEMBERSHIP_DATABASE_CONFIG,
            error
        );
        ClearMinuteWriteSnapshot();
        return;
    }

    Database db = view_as<Database>(hndl);

    if (!g_bPDataSchemaReady)
    {
        g_bPDataSchemaReady = EnsurePDataTables(db);
        if (!g_bPDataSchemaReady)
        {
            delete db;
            ClearMinuteWriteSnapshot();
            return;
        }
    }

    Transaction txn = new Transaction();
    int eligibleCount = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (g_iMinuteWritePing[client] <= 0
            || g_iMinuteWriteUserId[client] <= 0
            || !g_bRuntimeConnectionKnown[client]
            || g_iRuntimeUserId[client] != g_iMinuteWriteUserId[client])
        {
            continue;
        }

        AddClientMinutePersistenceQueries(db, txn, client, g_iMinuteWritePing[client]);
        eligibleCount++;
    }

    g_iMinuteWriteChatCount = g_hChatBuffer != null ? g_hChatBuffer.Length : 0;
    AddBufferedChatQueries(db, txn, g_iMinuteWriteChatCount);

    if (eligibleCount == 0 && g_iMinuteWriteChatCount == 0)
    {
        delete txn;
        delete db;
        ClearMinuteWriteSnapshot();
        return;
    }

    g_hMinutePersistenceDatabase = db;
    g_bMinutePersistenceTransactionPending = true;
    db.Execute(
        txn,
        SQL_OnMinutePersistenceSucceeded,
        SQL_OnMinutePersistenceFailed,
        eligibleCount
    );
}

void AddClientMinutePersistenceQueries(Database db, Transaction txn, int client, int averagePing)
{
    char escapedSteamId[65];
    char escapedName[MAX_PLAYER_NAME_ESCAPED_LENGTH];
    char escapedIp[91];
    char escapedCity[MAX_GEO_ESCAPED_LENGTH];
    char escapedRegionCode[MAX_GEO_REGION_CODE_ESCAPED_LENGTH];
    char escapedCode2[MAX_GEO_COUNTRY_CODE_ESCAPED_LENGTH];
    char escapedRegion[MAX_GEO_ESCAPED_LENGTH];
    char escapedCountry[MAX_GEO_ESCAPED_LENGTH];

    db.Escape(g_sRuntimeSteamId[client], escapedSteamId, sizeof(escapedSteamId));
    db.Escape(g_sRuntimeName[client], escapedName, sizeof(escapedName));
    db.Escape(g_sRuntimeIp[client], escapedIp, sizeof(escapedIp));
    db.Escape(g_sRuntimeCity[client], escapedCity, sizeof(escapedCity));
    db.Escape(g_sRuntimeRegionCode[client], escapedRegionCode, sizeof(escapedRegionCode));
    db.Escape(g_sRuntimeCode2[client], escapedCode2, sizeof(escapedCode2));
    db.Escape(g_sRuntimeRegion[client], escapedRegion, sizeof(escapedRegion));
    db.Escape(g_sRuntimeCountry[client], escapedCountry, sizeof(escapedCountry));

    char query[4096];
    FormatEx(
        query,
        sizeof(query),
        "INSERT INTO `%s` (`steamid`, `name`, `ip`, `city`, `regioncode`, `code2`, `region`, `country`, `first_seen_at`, `last_seen_at`) "
        ... "VALUES ('%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', NOW(), NOW()) "
        ... "ON DUPLICATE KEY UPDATE "
        ... "`name` = VALUES(`name`), `city` = VALUES(`city`), `regioncode` = VALUES(`regioncode`), "
        ... "`code2` = VALUES(`code2`), `region` = VALUES(`region`), `country` = VALUES(`country`), `last_seen_at` = NOW();",
        PLAYER_IP_DATABASE_TABLE,
        escapedSteamId,
        escapedName,
        escapedIp,
        escapedCity,
        escapedRegionCode,
        escapedCode2,
        escapedRegion,
        escapedCountry
    );
    txn.AddQuery(query);

    FormatEx(
        query,
        sizeof(query),
        "INSERT INTO `%s` (`steamid`, `ip`, `ping`, `sampled_at`) "
        ... "VALUES ('%s', '%s', %d, NOW());",
        PLAYER_PING_DATABASE_TABLE,
        escapedSteamId,
        escapedIp,
        averagePing
    );
    txn.AddQuery(query);
}

void FormatMembershipUpsert(char[] query, int maxlen, const char[] escapedSteamId,
    const char[] escapedName, int accountId, bool isMember, bool isOfficer, int updatedAt)
{
    FormatEx(query, maxlen,
        "INSERT INTO `%s` (`steamid`, `name`, `account_id`, `is_member`, `is_officer`, `group_updated_at`) "
        ... "VALUES ('%s', '%s', %u, %d, %d, FROM_UNIXTIME(%d)) "
        ... "ON DUPLICATE KEY UPDATE "
        ... "`name` = VALUES(`name`), "
        ... "`account_id` = IF(`group_updated_at` IS NULL OR VALUES(`group_updated_at`) >= `group_updated_at`, VALUES(`account_id`), `account_id`), "
        ... "`is_member` = IF(`group_updated_at` IS NULL OR VALUES(`group_updated_at`) >= `group_updated_at`, VALUES(`is_member`), `is_member`), "
        ... "`is_officer` = IF((`group_updated_at` IS NULL OR VALUES(`group_updated_at`) >= `group_updated_at`) AND VALUES(`is_member`) = 0, 0, `is_officer`), "
        ... "`group_updated_at` = IF(`group_updated_at` IS NULL OR VALUES(`group_updated_at`) >= `group_updated_at`, VALUES(`group_updated_at`), `group_updated_at`);",
        MEMBERSHIP_DATABASE_TABLE, escapedSteamId, escapedName, accountId,
        isMember ? 1 : 0, isOfficer ? 1 : 0, updatedAt);
}

void ResolveMembershipFromSharedCache(Database db, int client, const char[] steamId, const char[] reason)
{
    if (db == null || !IsHumanClient(client))
    {
        return;
    }

    char steamId64[32];
    if (!GetClientAuthId(client, AuthId_SteamID64, steamId64, sizeof(steamId64), false)
        || !IsRosterSteamID(steamId64))
    {
        GroupDebug("Shared-cache membership lookup skipped: client=%d userid=%d has no usable SteamID64.",
            client, GetClientUserId(client));
        return;
    }

    StringMap roster;
    int cacheStamp;
    int pages;
    if (!ReadGroupCache(g_sGroupCachePath, roster, cacheStamp, pages))
    {
        GroupDebug("Shared-cache membership lookup unavailable: client=%d userid=%d cache=%s.",
            client, GetClientUserId(client), FileExists(g_sGroupCachePath) ? "invalid" : "missing");
        return;
    }

    int marker;
    bool cacheMember = roster.GetValue(steamId64, marker) && marker == 1;
    delete roster;

    int accountId = GetAccountIdFromSteam2(steamId);
    if (accountId == 0 || cacheStamp <= 0)
    {
        LogError("[RBS PDATA] [SQL] XML-cache membership write skipped: userid=%d steamid=\"%s\" account=%u cached_at=%d.",
            GetClientUserId(client), steamId, accountId, cacheStamp);
        return;
    }

    char playerName[MAX_NAME_LENGTH];
    GetClientName(client, playerName, sizeof(playerName));

    char escapedSteamId[65];
    char escapedName[MAX_PLAYER_NAME_ESCAPED_LENGTH];
    if (!db.Escape(steamId, escapedSteamId, sizeof(escapedSteamId))
        || !db.Escape(playerName, escapedName, sizeof(escapedName)))
    {
        LogError("[RBS PDATA] [SQL] XML-cache membership escaping failed: userid=%d steamid=\"%s\".",
            GetClientUserId(client), steamId);
        return;
    }

    char query[4096];
    FormatMembershipUpsert(query, sizeof(query), escapedSteamId, escapedName,
        accountId, cacheMember, false, cacheStamp);

    SQLDebug("XML-cache comparison: userid=%d steamid2=%s steamid64=%s member=%d cached_at=%d pages=%d reason=%s; writing gamesdb.",
        GetClientUserId(client), steamId, steamId64, cacheMember, cacheStamp, pages, reason);

    if (!SQL_FastQuery(db, query))
    {
        LogDatabaseFastQueryError(db, "upsert XML-cache membership into", MEMBERSHIP_DATABASE_TABLE);
        LogError("[RBS PDATA] [SQL] XML-cache membership upsert failed: userid=%d steamid=\"%s\".",
            GetClientUserId(client), steamId);
        g_bPDataSchemaReady = false;
        return;
    }

    FormatEx(query, sizeof(query),
        "SELECT `is_member`, UNIX_TIMESTAMP(`group_updated_at`) "
        ... "FROM `%s` WHERE `steamid` = '%s' LIMIT 1;",
        MEMBERSHIP_DATABASE_TABLE, escapedSteamId);

    DBResultSet results = SQL_Query(db, query);
    if (results == null || !results.HasResults)
    {
        char queryError[256];
        queryError[0] = '\0';
        SQL_GetError(db, queryError, sizeof(queryError));
        if (results != null)
        {
            delete results;
        }
        if (queryError[0] == '\0')
        {
            strcopy(queryError, sizeof(queryError), "membership readback returned no result set");
        }

        LogError("[RBS PDATA] [SQL] XML-cache membership readback failed: userid=%d steamid=\"%s\": %s.",
            GetClientUserId(client), steamId, queryError);
        g_bPDataSchemaReady = false;
        return;
    }

    if (!results.FetchRow())
    {
        delete results;
        LogError("[RBS PDATA] [SQL] XML-cache membership readback returned no player row: userid=%d steamid=\"%s\".",
            GetClientUserId(client), steamId);
        return;
    }

    bool storedMember = !results.IsFieldNull(0) && results.FetchInt(0) != 0;
    int storedAt = results.IsFieldNull(1) ? 0 : results.FetchInt(1);
    delete results;

    ApplyDatabaseMembership(client, storedMember, storedAt, "xml_cache_readback");
}

void FormatForcedMembershipUpsert(char[] query, int maxlen, const char[] escapedSteamId,
    const char[] escapedName, int accountId, bool isMember, int updatedAt)
{
    FormatEx(query, maxlen,
        "INSERT INTO `%s` (`steamid`, `name`, `account_id`, `is_member`, `is_officer`, `group_updated_at`) "
        ... "VALUES ('%s', '%s', %u, %d, 0, FROM_UNIXTIME(%d)) "
        ... "ON DUPLICATE KEY UPDATE "
        ... "`name` = VALUES(`name`), "
        ... "`account_id` = VALUES(`account_id`), "
        ... "`is_member` = VALUES(`is_member`), "
        ... "`group_updated_at` = VALUES(`group_updated_at`);",
        MEMBERSHIP_DATABASE_TABLE, escapedSteamId, escapedName, accountId,
        isMember ? 1 : 0, updatedAt);
}

void QueueForcedMembershipWrite(int client, bool isMember, int updatedAt, PDataForcedMembershipMode mode)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    char steamId[32];
    if (!GetClientSteam2Id(client, steamId, sizeof(steamId)))
    {
        CPrintToChat(client, "\x05[RBS PDATA]\x01 Unable to update membership: Steam2 ID unavailable.");
        LogError("[RBS PDATA] [SQL] Forced membership write skipped: client=%d Steam2 ID unavailable.", client);
        return;
    }

    int accountId = GetAccountIdFromSteam2(steamId);
    if (accountId == 0)
    {
        CPrintToChat(client, "\x05[RBS PDATA]\x01 Unable to update membership: Steam account ID unavailable.");
        LogError("[RBS PDATA] [SQL] Forced membership write skipped: client=%d steamid=\"%s\" account ID unavailable.",
            client, steamId);
        return;
    }

    char playerName[MAX_NAME_LENGTH];
    GetClientName(client, playerName, sizeof(playerName));

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteCell(g_iRuntimeGeneration[client]);
    pack.WriteString(steamId);
    pack.WriteString(playerName);
    pack.WriteCell(accountId);
    pack.WriteCell(isMember);
    pack.WriteCell(updatedAt);
    pack.WriteCell(view_as<int>(mode));

    g_bBootstrapDatabasePending[client] = true;
    SQLDebug("Opening forced membership write: userid=%d steamid=%s member=%d updated_at=%d mode=%d.",
        GetClientUserId(client), steamId, isMember, updatedAt, mode);
    SQL_TConnect(SQL_OnForcedMembershipConnect, MEMBERSHIP_DATABASE_CONFIG, pack);
}

public void SQL_OnForcedMembershipConnect(Handle owner, Handle hndl, const char[] error, any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();

    int userid = pack.ReadCell();
    int generation = pack.ReadCell();
    char steamId[32];
    char playerName[MAX_NAME_LENGTH];
    pack.ReadString(steamId, sizeof(steamId));
    pack.ReadString(playerName, sizeof(playerName));
    int accountId = pack.ReadCell();
    bool isMember = pack.ReadCell() != 0;
    int updatedAt = pack.ReadCell();
    PDataForcedMembershipMode mode = view_as<PDataForcedMembershipMode>(pack.ReadCell());
    delete pack;

    int client = GetClientOfUserId(userid);
    bool sameClient = IsHumanClient(client)
        && g_iRuntimeUserId[client] == userid
        && g_iRuntimeGeneration[client] == generation;

    if (sameClient)
    {
        g_bBootstrapDatabasePending[client] = false;
    }

    if (hndl == null)
    {
        LogError("[RBS PDATA] [SQL] Forced membership connection failed: userid=%d steamid=\"%s\" member=%d mode=%d error=%s.",
            userid, steamId, isMember, mode, error);

        if (sameClient && mode == PDataForcedMembership_GroupCheck)
        {
            CPrintToChat(client, "\x05[RBS PDATA]\x01 %T", "PDATA_Error", client, playerName);
        }
        else if (sameClient && mode == PDataForcedMembership_Test)
        {
            CPrintToChat(client, "\x05[RBS PDATA]\x01 Non-member test: runtime is 0, but the database write failed.");
        }
        return;
    }

    Database db = view_as<Database>(hndl);
    if (!g_bPDataSchemaReady)
    {
        g_bPDataSchemaReady = EnsurePDataTables(db);
        if (!g_bPDataSchemaReady)
        {
            LogError("[RBS PDATA] [SQL] Forced membership schema preparation failed: userid=%d steamid=\"%s\".",
                userid, steamId);
            delete db;
            return;
        }
    }

    char escapedSteamId[65];
    char escapedName[MAX_PLAYER_NAME_ESCAPED_LENGTH];
    if (!db.Escape(steamId, escapedSteamId, sizeof(escapedSteamId))
        || !db.Escape(playerName, escapedName, sizeof(escapedName)))
    {
        LogError("[RBS PDATA] [SQL] Forced membership escaping failed: userid=%d steamid=\"%s\".",
            userid, steamId);
        delete db;
        return;
    }

    char query[4096];
    FormatForcedMembershipUpsert(query, sizeof(query), escapedSteamId, escapedName,
        accountId, isMember, updatedAt);

    if (!SQL_FastQuery(db, query))
    {
        LogDatabaseFastQueryError(db, "force membership state in", MEMBERSHIP_DATABASE_TABLE);
        LogError("[RBS PDATA] [SQL] Forced membership upsert failed: userid=%d steamid=\"%s\" member=%d mode=%d.",
            userid, steamId, isMember, mode);
        g_bPDataSchemaReady = false;
        delete db;

        if (sameClient && mode == PDataForcedMembership_GroupCheck)
        {
            CPrintToChat(client, "\x05[RBS PDATA]\x01 %T", "PDATA_Error", client, playerName);
        }
        else if (sameClient && mode == PDataForcedMembership_Test)
        {
            CPrintToChat(client, "\x05[RBS PDATA]\x01 Non-member test: runtime is 0, but the database write failed.");
        }
        return;
    }

    FormatEx(query, sizeof(query),
        "SELECT `is_member`, UNIX_TIMESTAMP(`group_updated_at`), UNIX_TIMESTAMP(`banned_until`) "
        ... "FROM `%s` WHERE `steamid` = '%s' LIMIT 1;",
        MEMBERSHIP_DATABASE_TABLE, escapedSteamId);

    DBResultSet results = SQL_Query(db, query);
    if (results == null || !results.HasResults || !results.FetchRow())
    {
        char queryError[256];
        queryError[0] = '\0';
        SQL_GetError(db, queryError, sizeof(queryError));
        if (results != null)
        {
            delete results;
        }
        if (queryError[0] == '\0')
        {
            strcopy(queryError, sizeof(queryError), "forced membership readback returned no player row");
        }

        LogError("[RBS PDATA] [SQL] Forced membership readback failed: userid=%d steamid=\"%s\": %s.",
            userid, steamId, queryError);
        g_bPDataSchemaReady = false;
        delete db;
        return;
    }

    bool storedMember = !results.IsFieldNull(0) && results.FetchInt(0) != 0;
    int storedAt = results.IsFieldNull(1) ? 0 : results.FetchInt(1);
    int bannedUntil = results.IsFieldNull(2) ? 0 : results.FetchInt(2);
    delete results;
    delete db;

    SQLDebug("Forced membership write committed: userid=%d steamid=%s member=%d stored_at=%d banned_until=%d mode=%d.",
        userid, steamId, storedMember, storedAt, bannedUntil, mode);

    if (!sameClient)
    {
        return;
    }

    // The forced command's readback also completes the independent ban check;
    // it must not mark the normal bootstrap complete without checking bans.
    g_bBootstrapDatabaseReadComplete[client] = true;
    if (bannedUntil > GetTime())
    {
        KickRuntimeBannedClient(client, steamId, bannedUntil);
        return;
    }

    ApplyDatabaseMembership(client, storedMember, storedAt,
        mode == PDataForcedMembership_GroupCheck ? "groupcheck_database_readback" : "pdatatest_database_readback");

    if (mode == PDataForcedMembership_GroupCheck)
    {
        if (g_bRuntimeMembershipKnown[client] && g_bRuntimeMember[client])
        {
            PrintLocalizedHintAndChat(client, "PDATA_TemporaryMember");
        }
        else
        {
            CPrintToChat(client, "\x05[RBS PDATA]\x01 %T", "PDATA_Error", client, playerName);
        }
    }
    else if (mode == PDataForcedMembership_Test)
    {
        CPrintToChat(client, "\x05[RBS PDATA]\x01 Non-member test: database and runtime membership are now 0.");
    }
}

public void SQL_OnMinutePersistenceSucceeded(
    Database db,
    any data,
    int numQueries,
    DBResultSet[] results,
    any[] queryData
)
{
    int eligibleCount = data;
    int chatCount = g_iMinuteWriteChatCount;

    DiscardBufferedChats(chatCount);

    SQLDebug("Minute persistence committed for %d eligible player(s), %d chat row(s), across %d query(s).",
        eligibleCount,
        chatCount,
        numQueries
    );

    FinishMinutePersistence();
}

public void SQL_OnMinutePersistenceFailed(
    Database db,
    any data,
    int numQueries,
    const char[] error,
    int failIndex,
    any[] queryData
)
{
    g_bPDataSchemaReady = false;

    LogError(
        "[RBS PDATA] [SQL] Minute persistence transaction failed: players=%d chats_retained=%d queries=%d fail_index=%d error=%s",
        data,
        g_iMinuteWriteChatCount,
        numQueries,
        failIndex,
        error
    );

    FinishMinutePersistence();
}

void FinishMinutePersistence()
{
    g_bMinutePersistenceTransactionPending = false;

    if (g_hMinutePersistenceDatabase != null)
    {
        delete g_hMinutePersistenceDatabase;
        g_hMinutePersistenceDatabase = null;
    }

    ClearMinuteWriteSnapshot();
}

void ClearMinuteWriteSnapshot()
{
    g_iMinuteWriteChatCount = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        g_iMinuteWritePing[client] = 0;
        g_iMinuteWriteUserId[client] = 0;
    }
}

void BootstrapConnectedClients(const char[] reason)
{
    int checkedClients = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsHumanClient(client))
        {
            continue;
        }

        if (g_iRuntimeUserId[client] != GetClientUserId(client))
        {
            ResetClientRuntimeData(client);
        }
        TrackClientConnection(client, reason);
        LogClientGeoIpCheck(client);
        checkedClients++;
    }

    if (checkedClients > 0)
    {
        LogMessage(
            "[RBS PDATA] Runtime player-data bootstrap started for %d connected human player(s), reason=\"%s\".",
            checkedClients,
            reason
        );
    }
}

void LogClientGeoIpCheck(int client)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    LogMessage(
        "[RBS PDATA] Runtime GeoIP snapshot: client=%d name=\"%s\" steamid=\"%s\" ip=\"%s\" city=\"%s\" regioncode=\"%s\" code2=\"%s\" region=\"%s\" country=\"%s\".",
        client,
        g_sRuntimeName[client],
        g_sRuntimeSteamId[client],
        g_sRuntimeIp[client],
        g_sRuntimeCity[client],
        g_sRuntimeRegionCode[client],
        g_sRuntimeCode2[client],
        g_sRuntimeRegion[client],
        g_sRuntimeCountry[client]
    );
}

// A single shared cache on the native filesystem. Only the lock owner writes it.
void GroupDebug(const char[] format, any ...)
{
#if DEBUG_PDATA
    char buffer[1024];
    VFormat(buffer, sizeof(buffer), format, 2);
    LogMessage("[RBS PDATA] [GROUPCACHE] %s", buffer);
#else
    if (format[0] == '\0') return;
#endif
}

void BanDebug(const char[] format, any ...)
{
#if DEBUG_PDATA
    char buffer[1024];
    VFormat(buffer, sizeof(buffer), format, 2);
    LogMessage("[RBS PDATA] [BAN] %s", buffer);
#else
    if (format[0] == '\0') return;
#endif
}

void SQLDebug(const char[] format, any ...)
{
#if DEBUG_PDATA
    char buffer[1024];
    VFormat(buffer, sizeof(buffer), format, 2);
    LogMessage("[RBS PDATA] [SQL] %s", buffer);
#else
    if (format[0] == '\0') return;
#endif
}

void InitGroupCache()
{
    BuildPath(Path_SM, g_sGroupDirectory, sizeof(g_sGroupDirectory), "%s", GROUP_CACHE_DIR);
    BuildPath(Path_SM, g_sGroupCachePath, sizeof(g_sGroupCachePath), "%s/%s.txt", GROUP_CACHE_DIR, STEAM_GROUP_ID);
    BuildPath(Path_SM, g_sGroupLockPath, sizeof(g_sGroupLockPath), "%s/%s.lock", GROUP_CACHE_DIR, STEAM_GROUP_ID);
    BuildPath(Path_SM, g_sGroupTempPath, sizeof(g_sGroupTempPath), "%s/%s.lock/roster.tmp", GROUP_CACHE_DIR, STEAM_GROUP_ID);
}

bool EnsureGroupCacheDirectory()
{
    // Create the standard data parent if a fresh installation lacks it.
    char parent[PLATFORM_MAX_PATH];
    BuildPath(Path_SM, parent, sizeof(parent), "data");
    if (!DirExists(parent) && !CreateDirectory(parent, GROUP_DIR_MODE) && !DirExists(parent))
    {
        LogError("[RBS PDATA] [GROUPCACHE] Cannot create SourceMod data directory: %s", parent);
        return false;
    }

    if (!DirExists(g_sGroupDirectory))
    {
        if (CreateDirectory(g_sGroupDirectory, GROUP_DIR_MODE))
            GroupDebug("Created cache directory: %s mode=0x%X.", g_sGroupDirectory, GROUP_DIR_MODE);
        else if (!DirExists(g_sGroupDirectory))
        {
            LogError("[RBS PDATA] [GROUPCACHE] Cannot create cache directory: %s; check mount and ownership.", g_sGroupDirectory);
            return false;
        }
    }

    int mode;
    if (GetFilePermissions(g_sGroupDirectory, mode))
    {
        int permissions = mode & 0x1FF;
        // v1.32 passed decimal 775 (0x307), not octal 0775. Its
        // permission bits are 0x107, possibly reduced by the umask.
        // Repair only that signature on the dedicated cache directory;
        // never chmod an existing lock or the shared data parent.
        if ((permissions & 0x100) != 0 && (permissions & ~0x107) == 0)
        {
            if (!SetFilePermissions(g_sGroupDirectory, GROUP_DIR_MODE))
            {
                LogError("[RBS PDATA] [GROUPCACHE] Cannot repair v1.32 cache directory permissions: %s mode=0x%X; fix ownership/permissions on the shared volume.", g_sGroupDirectory, permissions);
                return false;
            }
            GroupDebug("Repaired v1.32 cache directory permissions: %s old=0x%X new=0x%X.", g_sGroupDirectory, permissions, GROUP_DIR_MODE);
        }
        else
            GroupDebug("Cache directory ready: %s mode=0x%X.", g_sGroupDirectory, permissions);
    }
    else
        GroupDebug("Cache directory exists; permission metadata unavailable: %s.", g_sGroupDirectory);
    return true;
}

bool IsRosterSteamID(const char[] id)
{
    if (strlen(id) != 17 || strcmp(id, "76561197960265728") <= 0 || strcmp(id, "76561202255233023") > 0) return false;
    for (int i = 0; i < 17; i++)
        if (id[i] < '0' || id[i] > '9') return false;
    return true;
}

bool ReadGroupCache(const char[] path, StringMap &roster, int &stamp, int &pages)
{
    roster = null;
    stamp = 0;
    pages = 0;
    if (!FileExists(path)) return false;
    KeyValues kv = new KeyValues(GROUP_CACHE_ROOT);
    if (!kv.ImportFromFile(path))
    {
        GroupDebug("Cache import failed: path=%s.", path);
        delete kv;
        return false;
    }
    char group[32], expectedGroup[32], root[64];
    kv.GetSectionName(root, sizeof(root));
    kv.GetString("groupid", group, sizeof(group));
    // The engine's KeyValues parser coerces even quoted decimal values to
    // integers. A nonnumeric prefix keeps the full 64-bit ID intact.
    FormatEx(expectedGroup, sizeof(expectedGroup), "gid:%s", STEAM_GROUP_ID);
    int schema = kv.GetNum("schema", -1);
    int count = kv.GetNum("member_count", -1);
    stamp = kv.GetNum("cached_at", 0);
    pages = kv.GetNum("total_pages", 0);
    if (!StrEqual(root, GROUP_CACHE_ROOT) || schema != GROUP_CACHE_SCHEMA
        || !StrEqual(group, expectedGroup) || stamp <= 0 || stamp > GetTime()
        || count <= 0 || count > GROUP_MAX_PAGES * 1000 || pages != (count + 999) / 1000)
    {
        GroupDebug("Cache header rejected: path=%s root=%s schema=%d expected_schema=%d group=%s expected_group=%s cached_at=%d now=%d count=%d pages=%d.",
            path, root, schema, GROUP_CACHE_SCHEMA, group, expectedGroup, stamp, GetTime(), count, pages);
        delete kv;
        return false;
    }
    if (!kv.JumpToKey("members") || !kv.GotoFirstSubKey(false))
    {
        GroupDebug("Cache members section missing or empty: path=%s.", path);
        delete kv;
        return false;
    }
    roster = new StringMap();
    char id[32];
    bool valid = true;
    do
    {
        kv.GetSectionName(id, sizeof(id));
        // Member IDs are key names, not numeric values; the marker is an int.
        int marker = kv.GetNum(NULL_STRING, -1);
        if (!IsRosterSteamID(id) || marker != 1 || !roster.SetValue(id, 1, false))
        {
            GroupDebug("Cache member rejected: path=%s id=%s marker=%d parsed=%d.", path, id, marker, roster.Size);
            valid = false;
            break;
        }
    } while (kv.GotoNextKey(false));
    delete kv;
    if (!valid || roster.Size != count)
    {
        GroupDebug("Cache roster rejected: path=%s valid=%d parsed=%d expected=%d.", path, valid, roster.Size, count);
        delete roster;
        roster = null;
        return false;
    }
    return true;
}

bool LoadSuitableGroupCache()
{
    StringMap roster;
    int stamp;
    int pages;
    if (!ReadGroupCache(g_sGroupCachePath, roster, stamp, pages))
    {
        GroupDebug("Shared XML cache is %s: %s.",
            FileExists(g_sGroupCachePath) ? "invalid" : "missing", g_sGroupCachePath);
        return false;
    }

    int age = GetTime() - stamp;
    bool fresh = age >= 0 && age < GROUP_CACHE_TTL;
    GroupDebug("Shared XML cache inspected: cached_at=%d age=%d ttl=%d pages=%d members=%d fresh=%d.",
        stamp, age, GROUP_CACHE_TTL, pages, roster.Size, fresh);
    delete roster;
    return fresh;
}

bool SaveGroupRoster(int stamp)
{
    KeyValues kv = new KeyValues(GROUP_CACHE_ROOT);
    kv.SetNum("schema", GROUP_CACHE_SCHEMA);
    char group[32];
    FormatEx(group, sizeof(group), "gid:%s", STEAM_GROUP_ID);
    kv.SetString("groupid", group);
    kv.SetNum("cached_at", stamp);
    kv.SetNum("member_count", g_hPendingRoster.Size);
    kv.SetNum("total_pages", g_iGroupPages);
    if (!kv.JumpToKey("members", true))
    {
        delete kv;
        LogError("[RBS PDATA] [GROUPCACHE] Cannot create KeyValues members section.");
        return false;
    }
    StringMapSnapshot snapshot = g_hPendingRoster.Snapshot();
    char id[32];
    for (int i = 0; i < snapshot.Length; i++)
    {
        snapshot.GetKey(i, id, sizeof(id));
        kv.SetNum(id, 1);
    }
    kv.Rewind();
    GroupDebug("Cache export starting: path=%s members=%d group=%s.", g_sGroupTempPath, snapshot.Length, group);
    bool saved = kv.ExportToFile(g_sGroupTempPath);
    delete kv;
    if (!saved || !FileExists(g_sGroupTempPath))
    {
        delete snapshot;
        LogError("[RBS PDATA] [GROUPCACHE] Cache export failed: path=%s result=%d exists=%d.", g_sGroupTempPath, saved, FileExists(g_sGroupTempPath));
        return false;
    }
    GroupDebug("Cache export complete: path=%s bytes=%d; validating readback.", g_sGroupTempPath, FileSize(g_sGroupTempPath));

    // Read back before publishing. The previous file remains intact on failure.
    StringMap check;
    int checkStamp, checkPages;
    if (!ReadGroupCache(g_sGroupTempPath, check, checkStamp, checkPages))
    {
        delete snapshot;
        LogError("[RBS PDATA] [GROUPCACHE] Temporary cache readback failed: path=%s.", g_sGroupTempPath);
        return false;
    }
    bool valid = checkStamp == stamp && checkPages == g_iGroupPages && check.Size == snapshot.Length;
    if (!valid)
        GroupDebug("Readback metadata mismatch: stamp=%d/%d pages=%d/%d count=%d/%d.", checkStamp, stamp, checkPages, g_iGroupPages, check.Size, snapshot.Length);
    int marker;
    for (int i = 0; valid && i < snapshot.Length; i++)
    {
        snapshot.GetKey(i, id, sizeof(id));
        if (!check.GetValue(id, marker) || marker != 1)
        {
            GroupDebug("Readback member missing or invalid: id=%s.", id);
            valid = false;
        }
    }
    delete snapshot;
    delete check;
    if (!valid)
    {
        LogError("[RBS PDATA] [GROUPCACHE] Temporary cache readback mismatch: path=%s.", g_sGroupTempPath);
        return false;
    }
    GroupDebug("Cache readback validated: members=%d; publishing to %s.", g_hPendingRoster.Size, g_sGroupCachePath);
    if (!RenameFile(g_sGroupCachePath, g_sGroupTempPath))
    {
        LogError("[RBS PDATA] [GROUPCACHE] Cache atomic rename failed: source=%s destination=%s; inspect shared mount and permissions.", g_sGroupTempPath, g_sGroupCachePath);
        return false;
    }
    GroupDebug("Cache atomic rename successful: path=%s.", g_sGroupCachePath);
    return true;
}

void ReleaseGroupLock()
{
    if (!g_bGroupOwnsLock) return;
    if (FileExists(g_sGroupTempPath)) DeleteFile(g_sGroupTempPath);
    if (!RemoveDir(g_sGroupLockPath))
        LogError("[RBS PDATA] [GROUPCACHE] Cannot release lock: %s", g_sGroupLockPath);
    else
        GroupDebug("Shared refresh lock released.");
    g_bGroupOwnsLock = false;
}

void CompleteGroupRoutine(bool success)
{
    delete g_hGroupHTTP;
    g_hGroupHTTP = null;
    delete g_hPendingRoster;
    g_hPendingRoster = null;
    delete g_hGroupTimer;
    g_hGroupTimer = null;
    ReleaseGroupLock();
    g_bGroupRoutineActive = false;

    if (success)
    {
        GroupDebug("Shared XML cache synchronization completed: serial=%d cache=%s.",
            g_iGroupSerial, g_sGroupCachePath);
    }
    else
    {
        GroupDebug("Shared XML cache synchronization ended unsuccessfully: serial=%d.",
            g_iGroupSerial);
    }
}

void FailGroupRoutine(const char[] reason)
{
    LogError("[RBS PDATA] [GROUPCACHE] XML cache refresh failed: serial=%d page=%d reason=%s; previous cache retained.", g_iGroupSerial, g_iGroupPage, reason);
    CompleteGroupRoutine(false);
}

// Extract a bounded, exact scalar element (not arbitrary XML or HTML).
bool GroupXMLValue(const char[] xml, int start, int end, const char[] open, const char[] close, char[] value, int maxlen, int &after)
{
    int pos = StrContains(xml[start], open);
    if (pos < 0) return false;
    pos += start + strlen(open);
    int length = StrContains(xml[pos], close);
    if (length < 0 || length >= maxlen || pos + length + strlen(close) > end) return false;
    for (int i = 0; i < length; i++) value[i] = xml[pos + i];
    value[length] = '\0';
    after = pos + length + strlen(close);
    return true;
}

bool GroupXMLNumber(const char[] xml, int start, int end, const char[] open, const char[] close, int &value)
{
    char number[16];
    int after;
    if (!GroupXMLValue(xml, start, end, open, close, number, sizeof(number), after)) return false;
    int length = strlen(number);
    if (length < 1 || length > 8) return false;
    for (int i = 0; i < length; i++) if (number[i] < '0' || number[i] > '9') return false;
    value = StringToInt(number);
    return true;
}

bool GroupXMLWhitespace(const char[] xml, int first, int last)
{
    for (int i = first; i < last; i++)
        if (xml[i] != ' ' && xml[i] != '\r' && xml[i] != '\n' && xml[i] != '\t') return false;
    return true;
}

bool ParseGroupPage(const char[] xml, char[] next, int maxlen)
{
    next[0] = '\0';
    int root = StrContains(xml, "<memberList>");
    int end = StrContains(xml, "</memberList>");
    int detailsEnd = StrContains(xml, "</groupDetails>");
    int list = StrContains(xml, "<members>");
    int listEnd = StrContains(xml, "</members>");
    if (root < 0 || detailsEnd <= root || list <= detailsEnd || listEnd <= list || end <= listEnd
        || !GroupXMLWhitespace(xml, listEnd + 10, end) || !GroupXMLWhitespace(xml, end + 13, strlen(xml))) return false;
    char group[32];
    int after;
    if (!GroupXMLValue(xml, root, detailsEnd, "<groupID64>", "</groupID64>", group, sizeof(group), after)
        || !StrEqual(group, STEAM_GROUP_ID)) return false;
    int count, pages, page, starting;
    // The outer count is the roster count; groupDetails/memberCount may differ.
    if (!GroupXMLNumber(xml, detailsEnd, list, "<memberCount>", "</memberCount>", count)
        || !GroupXMLNumber(xml, detailsEnd, list, "<totalPages>", "</totalPages>", pages)
        || !GroupXMLNumber(xml, detailsEnd, list, "<currentPage>", "</currentPage>", page)
        || !GroupXMLNumber(xml, detailsEnd, list, "<startingMember>", "</startingMember>", starting)
        || count <= 0 || count > GROUP_MAX_PAGES * 1000 || pages != (count + 999) / 1000
        || page != g_iGroupPage || page > pages || starting != (page - 1) * 1000) return false;
    if (page == 1) { g_iGroupExpectedCount = count; g_iGroupPages = pages; }
    else if (count != g_iGroupExpectedCount || pages != g_iGroupPages) return false;

    int cursor = list + 9;
    int parsed = 0;
    char id[32];
    while (cursor < listEnd)
    {
        int relative = StrContains(xml[cursor], "<steamID64>");
        if (relative < 0 || cursor + relative >= listEnd)
        {
            if (!GroupXMLWhitespace(xml, cursor, listEnd)) return false;
            break;
        }
        if (!GroupXMLWhitespace(xml, cursor, cursor + relative)
            || !GroupXMLValue(xml, cursor, listEnd, "<steamID64>", "</steamID64>", id, sizeof(id), after)
            || !IsRosterSteamID(id) || !g_hPendingRoster.SetValue(id, 1, false)) return false;
        parsed++;
        cursor = after;
    }
    int expected = count - starting;
    if (expected > 1000) expected = 1000;
    if (parsed != expected) return false;
    GroupDebug("Page %d/%d parsed: members=%d unique_total=%d expected=%d.", page, pages, parsed, g_hPendingRoster.Size, count);

    // Follow the same nextPageLink chain as node-steamcommunity; only allow
    // the exact next page for the configured group on Steam Community.
    int link = StrContains(xml[detailsEnd], "<nextPageLink>");
    bool hasLink = link >= 0 && detailsEnd + link < list;
    if (page == pages) return !hasLink && g_hPendingRoster.Size == count;
    if (!hasLink || !GroupXMLValue(xml, detailsEnd, list, "<nextPageLink><![CDATA[", "]]></nextPageLink>", next, maxlen, after)) return false;
    char expectedLink[256];
    FormatEx(expectedLink, sizeof(expectedLink), "https://steamcommunity.com/gid/%s/memberslistxml/?xml=1&p=%d", STEAM_GROUP_ID, page + 1);
    return StrEqual(next, expectedLink);
}

void RequestGroupPage(const char[] url)
{
    GroupDebug("Requesting page=%d serial=%d url=%s.", g_iGroupPage, g_iGroupSerial, url);
    g_hGroupHTTP = SteamWorks_CreateHTTPRequest(k_EHTTPMethodGET, url);
    if (g_hGroupHTTP == null)
    {
        FailGroupRoutine("SteamWorks_CreateHTTPRequest failed");
        return;
    }
    if (!SteamWorks_SetHTTPRequestNetworkActivityTimeout(g_hGroupHTTP, GROUP_HTTP_ACTIVITY_TIMEOUT))
    {
        FailGroupRoutine("SteamWorks_SetHTTPRequestNetworkActivityTimeout failed");
        return;
    }
    // Leave HTTPS certificate handling to the SteamWorks HTTP implementation.
    // Do not require the optional platform-specific machine trust-store check.
    if (!SteamWorks_SetHTTPCallbacks(g_hGroupHTTP, OnGroupPageHTTP))
    {
        FailGroupRoutine("SteamWorks_SetHTTPCallbacks failed");
        return;
    }
    if (!SteamWorks_SendHTTPRequest(g_hGroupHTTP))
    {
        FailGroupRoutine("SteamWorks_SendHTTPRequest failed");
        return;
    }
    GroupDebug("HTTP page=%d submitted: activity_timeout=%d routine_timeout=%.0f elapsed=%.2f; default certificate policy.",
        g_iGroupPage, GROUP_HTTP_ACTIVITY_TIMEOUT, GROUP_ROUTINE_TIMEOUT, GetEngineTime() - g_fGroupStarted);
}

public void OnGroupPageHTTP(Handle request, bool failure, bool successful, EHTTPStatusCode status)
{
    if (!g_bGroupRoutineActive || request != g_hGroupHTTP) return;
    int size;
    if (failure || !successful || view_as<int>(status) != 200
        || !SteamWorks_GetHTTPResponseBodySize(request, size) || size <= 0 || size > GROUP_MAX_XML_BYTES)
    {
        GroupDebug("HTTP failure: page=%d status=%d failure=%d successful=%d bytes=%d elapsed=%.2f.",
            g_iGroupPage, status, failure, successful, size, GetEngineTime() - g_fGroupStarted);
        FailGroupRoutine("HTTP response unsuccessful or invalid size");
        return;
    }
    char[] xml = new char[size + 1];
    if (!SteamWorks_GetHTTPResponseBodyData(request, xml, size))
    {
        FailGroupRoutine("HTTP body unavailable");
        return;
    }
    xml[size] = '\0';
    // Embedded NULs indicate an invalid text response.
    if (strlen(xml) != size)
    {
        FailGroupRoutine("HTTP body contains embedded NUL or is truncated");
        return;
    }
    delete g_hGroupHTTP;
    g_hGroupHTTP = null;
    GroupDebug("HTTP page=%d status=%d bytes=%d elapsed=%.2f.", g_iGroupPage, status, size, GetEngineTime() - g_fGroupStarted);
    char next[256];
    if (!ParseGroupPage(xml, next, sizeof(next)))
    {
        FailGroupRoutine("XML or roster pagination validation failed");
        return;
    }
    if (next[0] != '\0')
    {
        g_iGroupPage++;
        RequestGroupPage(next);
        return;
    }
    int stamp = GetTime();
    if (!SaveGroupRoster(stamp))
    {
        FailGroupRoutine("cache write/readback/atomic rename failed");
        return;
    }
    GroupDebug("Shared XML cache published: members=%d pages=%d cached_at=%d.",
        g_hPendingRoster.Size, g_iGroupPages, stamp);
    CompleteGroupRoutine(true);
}

public Action Timer_GroupRoutine(Handle timer)
{
    if (timer != g_hGroupTimer)
    {
        return Plugin_Stop;
    }

    if (GetEngineTime() - g_fGroupStarted >= GROUP_ROUTINE_TIMEOUT)
    {
        g_hGroupTimer = null;
        FailGroupRoutine("XML cache refresh deadline exceeded; inspect lock if orphaned");
        return Plugin_Stop;
    }

    return Plugin_Continue;
}

void RefreshGroupCache(const char[] reason)
{
    GroupDebug("XML cache synchronization requested: reason=%s active=%d.", reason, g_bGroupRoutineActive);

    if (g_bGroupRoutineActive)
    {
        GroupDebug("XML cache synchronization already active; request coalesced.");
        return;
    }

    g_bGroupRoutineActive = true;
    g_iGroupSerial++;
    g_iGroupPage = 0;
    g_iGroupPages = 0;
    g_iGroupExpectedCount = 0;
    g_fGroupStarted = GetEngineTime();

    if (!EnsureGroupCacheDirectory())
    {
        FailGroupRoutine("cache directory unavailable");
        return;
    }

    if (LoadSuitableGroupCache())
    {
        CompleteGroupRoutine(true);
        return;
    }

    // Another server may already be refreshing the shared file. Membership
    // resolution can continue using the last valid file; do not wait or gate it.
    if (!CreateDirectory(g_sGroupLockPath, GROUP_DIR_MODE))
    {
        if (!DirExists(g_sGroupLockPath))
        {
            if (LoadSuitableGroupCache())
            {
                CompleteGroupRoutine(true);
            }
            else
            {
                int mode;
                if (GetFilePermissions(g_sGroupDirectory, mode))
                {
                    LogError("[RBS PDATA] [GROUPCACHE] Cannot create refresh lock: %s parent_mode=0x%X; check shared directory ownership, permissions and mount.",
                        g_sGroupLockPath, mode & 0x1FF);
                }
                else
                {
                    LogError("[RBS PDATA] [GROUPCACHE] Cannot create refresh lock: %s; parent permissions unavailable.",
                        g_sGroupLockPath);
                }
                FailGroupRoutine("shared lock could not be acquired");
            }
        }
        else
        {
            GroupDebug("Another instance owns the XML refresh lock; this instance will keep using the existing shared file.");
            CompleteGroupRoutine(true);
        }
        return;
    }

    g_bGroupOwnsLock = true;
    GroupDebug("Shared XML refresh lock acquired.");

    // Re-read after acquiring the lock; another server may have published
    // a fresh cache between the initial check and lock acquisition.
    if (LoadSuitableGroupCache())
    {
        CompleteGroupRoutine(true);
        return;
    }

    g_hPendingRoster = new StringMap();
    g_iGroupPage = 1;
    g_hGroupTimer = CreateTimer(2.0, Timer_GroupRoutine, _, TIMER_REPEAT);

    char url[256];
    FormatEx(url, sizeof(url),
        "https://steamcommunity.com/gid/%s/memberslistxml/?xml=1", STEAM_GROUP_ID);
    RequestGroupPage(url);
}

void InvalidatePendingClientDatabaseCallbacks(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_iRuntimeGeneration[client]++;
    if (g_iRuntimeGeneration[client] <= 0)
    {
        g_iRuntimeGeneration[client] = 1;
    }

    g_bBootstrapDatabasePending[client] = false;
}

public void Event_GroupRoundStart(Event event, const char[] name, bool dontBroadcast)
{
    // XML cache synchronization is independent of current player membership.
    RefreshGroupCache("round_start");
}

public Action Command_Say(int client, const char[] command, int argc)
{
    if (!IsHumanClient(client) || argc < 1)
    {
        return Plugin_Continue;
    }

    char text[MAX_CHAT_ORIGINAL_LENGTH];
    GetCmdArgString(text, sizeof(text));
    StripQuotes(text);
    TrimString(text);

    // Leave SourceMod's native !command and /command handling untouched.
    if (text[0] == '!' || text[0] == '/')
    {
        return Plugin_Continue;
    }

    // Match the entire message only. For example, "Type gb to check" must not trigger.
    if (StrEqual(text, "gb", false))
    {
        Command_GroupCheck(client, 0);
        return Plugin_Handled;
    }

    return Plugin_Continue;
}

public Action Command_PDataTest(int client, int args)
{
    if (!IsHumanClient(client))
    {
        return Plugin_Handled;
    }

    if (args != 0)
    {
        CPrintToChat(client, "\x05[RBS PDATA]\x01 Usage: !pdatatest");
        return Plugin_Handled;
    }

    InvalidatePendingClientDatabaseCallbacks(client);

    int now = GetTime();
    g_bRuntimeMembershipKnown[client] = true;
    g_bRuntimeMember[client] = false;
    g_iRuntimeGroupUpdatedAt[client] = now;
    g_bBootstrapDatabaseReadComplete[client] = false;

    QueueForcedMembershipWrite(client, false, now, PDataForcedMembership_Test);
    CPrintToChat(client, "\x05[RBS PDATA]\x01 Non-member test: runtime membership forced to 0.");

    return Plugin_Handled;
}

public Action Command_GroupCheck(int client, int args)
{
    if (!IsHumanClient(client))
    {
        return Plugin_Handled;
    }

    if (args != 0)
    {
        return Plugin_Handled;
    }

    // Set the record to exactly one day inside the configured validity window.
    // This command does not download, refresh or adopt the Steam XML roster.
    InvalidatePendingClientDatabaseCallbacks(client);
    g_bRuntimeMembershipKnown[client] = false;
    g_bRuntimeMember[client] = false;
    g_bBootstrapDatabaseReadComplete[client] = false;

    int updatedAt = GetTime() - ((g_iMembershipCheckDays - 1) * 86400);
    QueueForcedMembershipWrite(client, true, updatedAt, PDataForcedMembership_GroupCheck);

    SQLDebug("!groupcheck requested one-day membership grant: userid=%d validity_days=%d stored_at=%d.",
        GetClientUserId(client), g_iMembershipCheckDays, updatedAt);

    return Plugin_Handled;
}

void TrackClientConnection(int client, const char[] reason)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    CacheClientConnectionData(client);

    if (g_bRuntimeMembershipKnown[client]
        && !IsMembershipTimestampFresh(g_iRuntimeGroupUpdatedAt[client]))
    {
        g_bRuntimeMembershipKnown[client] = false;
        g_bRuntimeMember[client] = false;
    }

    if (!g_bRuntimeConnectionKnown[client])
    {
        LogMessage(
            "[RBS PDATA] Runtime connection snapshot incomplete because Steam2/IP is unavailable: client=%d reason=\"%s\".",
            client,
            reason
        );
    }

    // Membership and ban lookups are keyed by the exposed Steam2 identifier,
    // not by Steam ticket validation state.
    char steamId[32];
    if (!GetClientSteam2Id(client, steamId, sizeof(steamId)))
    {
        LogError("[RBS PDATA] [BAN] Automatic bootstrap skipped: client=%d reason=%s Steam2 ID unavailable.", client, reason);
        return;
    }

    if (g_bBootstrapDatabasePending[client]
        || (g_bBootstrapDatabaseReadComplete[client]
            && g_bRuntimeMembershipKnown[client]
            && IsMembershipTimestampFresh(g_iRuntimeGroupUpdatedAt[client])))
    {
        SQLDebug("Database-first membership bootstrap already pending or resolved: client=%d userid=%d reason=%s.",
            client, GetClientUserId(client), reason);
        return;
    }

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteCell(g_iRuntimeGeneration[client]);
    pack.WriteString(reason);

    g_bBootstrapDatabasePending[client] = true;
    SQLDebug("Database-first membership bootstrap opening %s: client=%d userid=%d steamid=\"%s\" generation=%d reason=%s.",
        MEMBERSHIP_DATABASE_CONFIG, client, GetClientUserId(client), steamId, g_iRuntimeGeneration[client], reason);
    SQL_TConnect(
        SQL_OnClientBootstrapDatabaseConnect,
        MEMBERSHIP_DATABASE_CONFIG,
        pack
    );
}

void CacheClientConnectionData(int client)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    g_iRuntimeUserId[client] = GetClientUserId(client);
    GetClientName(client, g_sRuntimeName[client], MAX_NAME_LENGTH);

    bool hasSteamId = GetClientTrackingSteam2Id(
        client,
        g_sRuntimeSteamId[client],
        32
    );
    bool hasIp = GetPlayerIP(client, g_sRuntimeIp[client], MAX_IP_LENGTH);

    if (hasIp)
    {
        GetGeoIpCity(g_sRuntimeIp[client], g_sRuntimeCity[client], MAX_GEO_NAME_LENGTH);
        GetGeoIpRegionCode(g_sRuntimeIp[client], g_sRuntimeRegionCode[client], MAX_GEO_REGION_CODE_LENGTH);
        GetGeoIpCode2(g_sRuntimeIp[client], g_sRuntimeCode2[client], MAX_GEO_COUNTRY_CODE_LENGTH);
        GetGeoIpRegion(g_sRuntimeIp[client], g_sRuntimeRegion[client], MAX_GEO_NAME_LENGTH);
        GetGeoIpCountry(g_sRuntimeIp[client], g_sRuntimeCountry[client], MAX_GEO_NAME_LENGTH);
    }

    g_bRuntimeConnectionKnown[client] = hasSteamId && hasIp;
}

public void SQL_OnClientBootstrapDatabaseConnect(Handle owner, Handle hndl, const char[] error, any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();
    int userid = pack.ReadCell();
    int generation = pack.ReadCell();
    char reason[32];
    pack.ReadString(reason, sizeof(reason));
    delete pack;

    int client = GetClientOfUserId(userid);
    if (client > 0
        && client <= MaxClients
        && g_iRuntimeGeneration[client] == generation)
    {
        g_bBootstrapDatabasePending[client] = false;
    }

    if (hndl == null)
    {
        LogError("[RBS PDATA] [SQL] Database-first membership connection failed: config=\"%s\" userid=%d generation=%d reason=\"%s\": %s.",
            MEMBERSHIP_DATABASE_CONFIG, userid, generation, reason, error);
        return;
    }

    Database db = view_as<Database>(hndl);
    if (!IsHumanClient(client)
        || g_iRuntimeUserId[client] != userid
        || g_iRuntimeGeneration[client] != generation)
    {
        SQLDebug("Database-first membership callback discarded because client state changed: userid=%d generation=%d reason=%s.",
            userid, generation, reason);
        delete db;
        return;
    }

    if (!g_bPDataSchemaReady)
    {
        g_bPDataSchemaReady = EnsurePDataTables(db);
        if (!g_bPDataSchemaReady)
        {
            LogError("[RBS PDATA] [SQL] Database-first membership schema preparation failed: userid=%d; closing connection.",
                userid);
            delete db;
            return;
        }
    }

    char steamId[32];
    if (!GetClientSteam2Id(client, steamId, sizeof(steamId)))
    {
        LogError("[RBS PDATA] [SQL] Database-first membership read skipped: userid=%d Steam2 ID unavailable.",
            userid);
        delete db;
        return;
    }

    char escapedSteamId[65];
    if (!db.Escape(steamId, escapedSteamId, sizeof(escapedSteamId)))
    {
        LogError("[RBS PDATA] [SQL] Database-first membership escaping failed: userid=%d steamid=\"%s\".",
            userid, steamId);
        delete db;
        return;
    }

    char query[768];
    FormatEx(query, sizeof(query),
        "SELECT `is_member`, UNIX_TIMESTAMP(`group_updated_at`), UNIX_TIMESTAMP(`banned_until`) "
        ... "FROM `%s` WHERE `steamid` = '%s' LIMIT 1;",
        MEMBERSHIP_DATABASE_TABLE, escapedSteamId);

    SQLDebug("Reading database-first membership and independent ban state: userid=%d steamid=\"%s\" reason=%s.",
        userid, steamId, reason);

    DBResultSet results = SQL_Query(db, query);
    if (results == null || !results.HasResults)
    {
        char queryError[256];
        queryError[0] = '\0';
        SQL_GetError(db, queryError, sizeof(queryError));

        if (results != null)
        {
            delete results;
        }

        if (queryError[0] == '\0')
        {
            strcopy(queryError, sizeof(queryError), "query returned no result set");
        }

        g_bPDataSchemaReady = false;
        LogError("[RBS PDATA] [SQL] Database-first membership read failed: userid=%d steamid=\"%s\": %s.",
            userid, steamId, queryError);
        delete db;
        return;
    }

    bool hasDatabaseRow = results.FetchRow();
    int storedMember = 0;
    int storedAt = 0;
    int bannedUntil = 0;

    if (hasDatabaseRow)
    {
        if (!results.IsFieldNull(0))
        {
            storedMember = results.FetchInt(0);
        }
        if (!results.IsFieldNull(1))
        {
            storedAt = results.FetchInt(1);
        }
        if (!results.IsFieldNull(2))
        {
            bannedUntil = results.FetchInt(2);
        }
    }

    delete results;
    g_bBootstrapDatabaseReadComplete[client] = true;

    BanDebug("Independent ban read complete: userid=%d steamid=%s banned_until=%d row_exists=%d.",
        userid, steamId, bannedUntil, hasDatabaseRow);

    if (bannedUntil > GetTime())
    {
        delete db;
        KickRuntimeBannedClient(client, steamId, bannedUntil);
        return;
    }

    if (hasDatabaseRow && storedMember == 1 && IsMembershipTimestampFresh(storedAt))
    {
        ApplyDatabaseMembership(client, true, storedAt, "gamesdb_first_authority");
        SQLDebug("Membership accepted directly from gamesdb: userid=%d steamid=%s updated_at=%d.",
            userid, steamId, storedAt);
        delete db;
        return;
    }

    SQLDebug("gamesdb membership requires shared XML-cache fallback: userid=%d steamid=%s row_exists=%d is_member=%d updated_at=%d validity_days=%d.",
        userid, steamId, hasDatabaseRow, storedMember, storedAt, g_iMembershipCheckDays);

    ResolveMembershipFromSharedCache(db, client, steamId, reason);
    delete db;
}

void KickRuntimeBannedClient(int client, const char[] steamId, int bannedUntil)
{
    if (!IsHumanClient(client) || bannedUntil <= GetTime())
    {
        return;
    }

    char untilText[DB_DATETIME_LEN];
    FormatTime(untilText, sizeof(untilText), "%Y-%m-%d %H:%M:%S", bannedUntil);

    LogMessage(
        "[RBS PDATA] [BAN] Kicking banned player: client=%d steamid=\"%s\" banned_until=\"%s\".",
        client,
        steamId,
        untilText
    );

    KickClient(client, "%T", "PDATA_Banned", client);
}

int GetAccountIdFromSteam2(const char[] steamId)
{
    char parts[3][16];
    if (ExplodeString(steamId, ":", parts, sizeof(parts), sizeof(parts[])) != 3)
    {
        return 0;
    }

    int authServer = StringToInt(parts[1]);
    int accountHalf = StringToInt(parts[2]);
    if (accountHalf <= 0 && authServer == 0)
    {
        return 0;
    }

    return accountHalf * 2 + authServer;
}

void ResetAllClientRuntimeData()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientRuntimeData(client);
    }

    ClearMinuteWriteSnapshot();
}

void ResetClientRuntimeData(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    ResetClientPingAccumulator(client);

    g_iMinuteWritePing[client] = 0;
    g_iMinuteWriteUserId[client] = 0;
    g_iRuntimeGeneration[client]++;
    if (g_iRuntimeGeneration[client] <= 0)
    {
        g_iRuntimeGeneration[client] = 1;
    }
    g_bBootstrapDatabasePending[client] = false;
    g_bBootstrapDatabaseReadComplete[client] = false;
    g_iRuntimeUserId[client] = 0;
    g_bRuntimeConnectionKnown[client] = false;
    g_sRuntimeSteamId[client][0] = '\0';
    g_sRuntimeName[client][0] = '\0';
    g_sRuntimeIp[client][0] = '\0';
    g_sRuntimeCity[client][0] = '\0';
    g_sRuntimeRegionCode[client][0] = '\0';
    g_sRuntimeCode2[client][0] = '\0';
    g_sRuntimeRegion[client][0] = '\0';
    g_sRuntimeCountry[client][0] = '\0';
    g_bRuntimeMembershipKnown[client] = false;
    g_bRuntimeMember[client] = false;
    g_iRuntimeGroupUpdatedAt[client] = 0;
}


// Match the RBS MOTD hint behavior: normalize translated \n escapes, then
// validate exactly two lines with a maximum of 70 Unicode code points each.
bool IsHintWithinLimits(const char[] hint, int &lineCount, int &longestLine)
{
    lineCount = 1;
    longestLine = 0;
    int currentLineLength = 0;

    for (int index = 0; hint[index] != '\0'; index++)
    {
        if (hint[index] == '\n')
        {
            if (currentLineLength > longestLine)
            {
                longestLine = currentLineLength;
            }

            currentLineLength = 0;
            lineCount++;
            continue;
        }

        // Count UTF-8 code points rather than bytes.
        if ((hint[index] & 0xC0) != 0x80)
        {
            currentLineLength++;
        }
    }

    if (currentLineLength > longestLine)
    {
        longestLine = currentLineLength;
    }

    return lineCount == 2 && longestLine <= 70;
}

void PrintLocalizedHintAndChat(int client, const char[] phrase)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    char hint[512];
    Format(hint, sizeof(hint), "%T", phrase, client);
    ReplaceString(hint, sizeof(hint), "\\n", "\n");

    int lineCount;
    int longestLine;
    if (!IsHintWithinLimits(hint, lineCount, longestLine))
    {
        LogError(
            "[RBS PDATA] Skipped invalid phrase \"%s\": expected exactly 2 lines, max 70 Unicode characters per line; found %d lines and max %d characters.",
            phrase,
            lineCount,
            longestLine
        );
        return;
    }

    // Send the same localized two-line approval text to chat as two lines,
    // then display it in the MOTD-style hint area as one two-line hint.
    char chatLines[2][256];
    int chatLineCount = ExplodeString(
        hint,
        "\n",
        chatLines,
        sizeof(chatLines),
        sizeof(chatLines[])
    );

    if (chatLineCount != 2)
    {
        LogError(
            "[RBS PDATA] Could not split approval phrase \"%s\" into exactly two chat lines.",
            phrase
        );
        return;
    }

    CPrintToChat(client, "\x05[RBS PDATA]\x01 %s", chatLines[0]);
    CPrintToChat(client, "\x05[RBS PDATA]\x01 %s", chatLines[1]);
    PrintHintText(client, "%s", hint);
}

bool IsHumanClient(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

bool IsUsableTrackingSteam2Id(const char[] steamId)
{
    // Reject engine placeholders such as STEAM_ID_PENDING / STEAM_ID_LAN.
    // A normal Steam2 ID has the form STEAM_X:Y:Z and therefore contains ':'.
    return StrContains(steamId, "STEAM_", false) == 0
        && StrContains(steamId, ":", false) != -1;
}

bool GetClientTrackingSteam2Id(int client, char[] steamId, int maxlen)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    // PData uses the Steam identifier exposed by the engine. Authentication
    // validation is deliberately disabled; an auth-ticket error must not
    // change identity lookup when a usable Steam2 ID is still available.
    if (!GetClientAuthId(client, AuthId_Steam2, steamId, maxlen, false))
    {
        return false;
    }

    return IsUsableTrackingSteam2Id(steamId);
}

bool GetClientSteam2Id(int client, char[] steamId, int maxlen)
{
    // Keep one identity policy across stats, membership and ban lookups.
    return GetClientTrackingSteam2Id(client, steamId, maxlen);
}

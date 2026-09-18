#pragma semicolon 1
#pragma newdecls required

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
 * 8. Membership is resolved into per-client runtime memory on fresh connect/reload and may be recovered by the natural minute self-heal after a runtime reset; only a confirmed member updated within one week returns true.
 * 9. Points and rank read the l4dstats players table using the existing l4d_stats_dbprefix.
 * 10. Resolve points and rank when requested; cache only the connection GeoIP snapshot and membership state needed by the deterministic minute persistence loop.
 * 11. Unavailable points return RBS_PDATA_POINTS_UNAVAILABLE.
 * 12. Unavailable rank returns RBS_PDATA_RANK_UNAVAILABLE.
 * 13. Ping uses the corrected and smoothed m_iPing scoreboard value.
 * 14. Unavailable live ping or an average-ping resolution failure returns RBS_PDATA_PING_UNAVAILABLE; a valid average query with no stored samples returns 0.
 * 15. Database failures are written to the server error log.
 * 16. This plugin owns creation of the shared gamesdb.steam_users table.
 * 17. This plugin owns gamesdb.rbs_pdata_ips, gamesdb.rbs_pdata_pings and gamesdb.rbs_pdata_chat.
 * 18. Record each human player's current name, IP and the direct GeoIP values returned by GeoipCity, GeoipRegionCode, GeoipCode2, GeoipRegion and GeoipCountry without requiring a validated Steam auth ticket.
 * 19. Keep one row per player/IP pair in rbs_pdata_ips, refresh the stored name/GeoIP values and last-seen time on reuse.
 * 20. Use one global repeating 10-second timer to collect every connected human player's corrected m_iPing scoreboard value.
 * 21. A persistence cycle is eligible only after six consecutive 10-second samples are all valid and greater than zero; any missing/zero sample cancels that player's entire cycle.
 * 22. Player-data writes never run during connect/reload/minute-recovery processing; those paths only rebuild Steam2/IP/GeoIP runtime state and resolve membership/ban state.
 * 23. The six-sample minute checkpoint is the only IP/membership/ping/chat write path: GeoIP first, membership second when runtime membership is available, ping third, retention cleanup fourth, then buffered chat rows.
 * 24. gamesdb is never held open while idle. Connect/reload/minute-recovery reads and minute writes use short-lived connection handles which are closed as soon as their work completes; chat capture itself never opens gamesdb.
 * 25. Keep one row per player/IP pair in rbs_pdata_ips, refreshing the cached connection name/GeoIP values and last-seen time on each successful minute write.
 * 26. Keep only the latest 300 stored one-minute ping averages per player; average ping reads the latest 30 stored samples regardless of age.
 * 27. A bad/unavailable Steam auth ticket must never prevent IP/GeoIP caching or six-sample ping history from continuing when the engine exposes a usable Steam2 ID.
 * 28. Membership bootstrap is DB-first on fresh connect/reload and natural minute recovery: use a fresh steam_users row when it confirms membership within one week; otherwise request SteamWorks once for that runtime lifecycle.
 * 29. SteamWorks group callbacks never write SQL. They only update per-client runtime membership memory; the next eligible minute persistence cycle writes that state.
 * 30. Ignore SteamWorks group callbacks unless this plugin has a matching connect/reload/minute-recovery refresh pending for that client/account.
 * 31. This plugin owns sm_groupcheck and reports the runtime membership state; sm_groupcheck must not start a new SteamWorks request.
 * 32. Keep sm_groupcheck and SteamWorks group-result feedback localized in English, Portuguese and Spanish.
 * 33. This plugin owns steam_users.banned_until enforcement during connect/reload/minute-recovery DB reads.
 * 34. On disconnect erase that client runtime state; on map_transition erase all pdata runtime state and ping samples. Do not bootstrap players from OnMapStart; the natural minute checkpoint self-heals humans that are actually in-game.
 * 35. On plugin load/reload, prepare the four owned gamesdb tables with a short-lived connection, then opportunistically bootstrap already-connected human players; the minute self-heal remains the correctness fallback if that immediate pass misses anyone.
 * 36. The minute write batch is one transaction over one short-lived gamesdb connection, so GeoIP/membership/ping and the chat snapshot either commit together or fail together for that batch.
 * 37. Database failures are written to the server error log; there are no persistent gamesdb reconnect timers or per-client SQL retry chains. A failed minute recovery may only be attempted again at a later natural minute checkpoint.
 * 38. Never FetchRow from a synchronous SELECT unless DBResultSet.HasResults is true; read synchronous-query failures from the database handle.
 * 39. The l4dstats connection remains independent; this short-lived-connection policy applies to gamesdb pdata membership/IP/ping/chat work.
 * 40. Capture every non-empty human say and say_team command through command listeners, including SourceMod chat triggers, and append it to the in-memory chat buffer without doing SQL.
 * 41. rbs_pdata_chat stores an auto-increment stable row key, Steam2 ID, player name, hostname room_name, the original chat timestamp and the chat message.
 * 42. At each minute checkpoint, queue the buffered chat snapshot only after all eligible player IP/membership/ping/retention queries have been queued on the same transaction and connection.
 * 43. Remove only the chat rows included in a successful minute transaction; on connection/transaction failure keep them buffered for the next natural minute checkpoint.
 * 44. Before minute eligibility is evaluated, any in-game human with missing/stale runtime identity or unresolved membership gets a self-heal attempt; persistence must not depend on OnMapStart or a connect callback having populated runtime state.
 * 45. Any non-empty human say or say_team message containing "groupcheck" anywhere, case-insensitively, triggers the runtime membership report; native !groupcheck and /groupcheck chat commands must not be invoked twice.
 */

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

#define PLUGIN_VERSION "1.29"
#define MEMBERSHIP_DATABASE_CONFIG "gamesdb"
#define MEMBERSHIP_DATABASE_TABLE "steam_users"
#define PLAYER_IP_DATABASE_TABLE "rbs_pdata_ips"
#define PLAYER_PING_DATABASE_TABLE "rbs_pdata_pings"
#define PLAYER_CHAT_DATABASE_TABLE "rbs_pdata_chat"
#define STATS_DATABASE_CONFIG "l4dstats"
#define STEAM_GROUP_ID 46111086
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
#define MAX_CHAT_MESSAGE_LENGTH 256
#define MAX_CHAT_MESSAGE_ESCAPED_LENGTH ((MAX_CHAT_MESSAGE_LENGTH * 2) + 1)
#define MAX_CHAT_ROOM_NAME_LENGTH 256
#define MAX_CHAT_ROOM_NAME_ESCAPED_LENGTH ((MAX_CHAT_ROOM_NAME_LENGTH * 2) + 1)
#define DB_DATETIME_LEN 32

#define RBS_PDATA_POINTS_UNAVAILABLE -1
#define RBS_PDATA_RANK_UNAVAILABLE 2147483647
#define RBS_PDATA_PING_UNAVAILABLE 2147483647

enum PDataLanguage
{
    PDataLanguage_English = 0,
    PDataLanguage_Portuguese,
    PDataLanguage_Spanish,
    PDataLanguage_Count
};

enum PDataMembershipQueryResult
{
    PDataMembership_QueryFailed = -1,
    PDataMembership_NotMember = 0,
    PDataMembership_Member = 1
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
int g_iMinuteWriteChatCount = 0;
int g_iPingSampleTick = 0;
int g_iPlayerPingSampleSum[MAXPLAYERS + 1];
int g_iPlayerPingSampleCount[MAXPLAYERS + 1];
int g_iMinuteWritePing[MAXPLAYERS + 1];
int g_iMinuteWriteUserId[MAXPLAYERS + 1];
int g_iRuntimeUserId[MAXPLAYERS + 1];
int g_iRuntimeGeneration[MAXPLAYERS + 1];
bool g_bBootstrapDatabasePending[MAXPLAYERS + 1];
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
bool g_bRuntimeMembershipFresh[MAXPLAYERS + 1];
bool g_bRuntimeMember[MAXPLAYERS + 1];
bool g_bRuntimeOfficer[MAXPLAYERS + 1];
int g_iRuntimeAccountId[MAXPLAYERS + 1];
int g_iRuntimeGroupUpdatedAt[MAXPLAYERS + 1];
bool g_bSteamGroupRefreshPending[MAXPLAYERS + 1];
int g_iSteamGroupRefreshAccountId[MAXPLAYERS + 1];
char g_sStatsDatabasePrefix[64];

char g_sGroupCheckChecking[PDataLanguage_Count][160] =
{
    "\x05[RBS PDATA]\x01 Checking your Steam group status now...",
    "\x05[RBS PDATA]\x01 Verificando agora seu status no grupo Steam...",
    "\x05[RBS PDATA]\x01 Comprobando ahora tu estado en el grupo de Steam..."
};

char g_sGroupCheckMember[PDataLanguage_Count][160] =
{
    "\x05[RBS PDATA]\x01 \x03Thank you for being a member!\x01",
    "\x05[RBS PDATA]\x01 \x03Obrigado por ser membro!\x01",
    "\x05[RBS PDATA]\x01 \x03¡Gracias por ser miembro!\x01"
};

char g_sGroupCheckNonMember[PDataLanguage_Count][192] =
{
    "\x05[RBS PDATA]\x01 Steam does not report you as a group member yet.",
    "\x05[RBS PDATA]\x01 A Steam ainda não informa que você é membro do grupo.",
    "\x05[RBS PDATA]\x01 Steam todavía no indica que seas miembro del grupo."
};

char g_sGroupCheckFailed[PDataLanguage_Count][160] =
{
    "\x05[RBS PDATA]\x01 The Steam group check could not be completed. Try again shortly.",
    "\x05[RBS PDATA]\x01 Não foi possível concluir a verificação do grupo Steam. Tente novamente em breve.",
    "\x05[RBS PDATA]\x01 No se pudo completar la comprobación del grupo de Steam. Inténtalo de nuevo pronto."
};

char g_sBanMessage[PDataLanguage_Count][128] =
{
    "You are banned from this server.",
    "Você está banido deste servidor.",
    "Estás baneado de este servidor."
};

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

    AddCommandListener(Command_LogChatToDatabase, "say");
    AddCommandListener(Command_LogChatToDatabase, "say_team");

    RegConsoleCmd(
        "sm_groupcheck",
        Command_GroupCheck,
        "Show your current Steam group membership status."
    );

    HookEventEx("map_transition", Event_MapTransition);

    ReadStatsDatabasePrefix();

    if (g_hChatBuffer == null)
    {
        g_hChatBuffer = new ArrayList();
    }

    ResetAllClientRuntimeData();
    StartPingSampling();
    PreparePDataSchema();
    ConnectStatsDatabase();
}

public void OnPluginEnd()
{
    StopPingSampling();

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

    ClearChatBuffer();
}

public void Event_MapTransition(Event event, const char[] name, bool dontBroadcast)
{
    ResetAllClientRuntimeData();
    g_iPingSampleTick = 0;

    LogMessage(
        "[RBS PDATA] Runtime player-data state erased for map transition."
    );
}

public void OnClientPostAdminCheck(int client)
{
    ResetClientRuntimeData(client);
    TrackClientConnection(client, "connect");
}

public void OnClientDisconnect(int client)
{
    ResetClientRuntimeData(client);
}

public Action Command_LogChatToDatabase(int client, const char[] command, int argc)
{
    if (!IsHumanClient(client) || argc < 1)
    {
        return Plugin_Continue;
    }

    char message[MAX_CHAT_MESSAGE_LENGTH];
    GetCmdArgString(message, sizeof(message));
    StripQuotes(message);
    TrimString(message);

    if (message[0] == '\0')
    {
        return Plugin_Continue;
    }

    if (StrContains(message, "groupcheck", false) != -1
        && !IsNativeGroupCheckChatTrigger(message))
    {
        Command_GroupCheck(client, 0);
    }

    char steamId[32];
    if (!GetClientTrackingSteam2Id(client, steamId, sizeof(steamId)))
    {
        LogError(
            "[RBS PDATA] Chat row skipped because Steam2 ID is unavailable: client=%d command=\"%s\".",
            client,
            command
        );
        return Plugin_Continue;
    }

    char playerName[MAX_NAME_LENGTH];
    GetClientName(client, playerName, sizeof(playerName));

    char roomName[MAX_CHAT_ROOM_NAME_LENGTH];
    GetCurrentChatRoomName(roomName, sizeof(roomName));

    if (g_hChatBuffer == null)
    {
        g_hChatBuffer = new ArrayList();
    }

    DataPack chat = new DataPack();
    chat.WriteString(steamId);
    chat.WriteString(playerName);
    chat.WriteString(roomName);
    chat.WriteCell(GetTime());
    chat.WriteString(message);
    g_hChatBuffer.Push(chat);

    return Plugin_Continue;
}

bool IsNativeGroupCheckChatTrigger(const char[] message)
{
    int prefixLength = 0;

    if (message[0] == '!' || message[0] == '/')
    {
        prefixLength = 1;
    }
    else
    {
        return false;
    }

    if (StrContains(message[prefixLength], "groupcheck", false) != 0)
    {
        return false;
    }

    int commandEnd = prefixLength + 10;
    return message[commandEnd] == '\0'
        || message[commandEnd] == ' '
        || message[commandEnd] == '\t';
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

        char query[1536];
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
            "[RBS PDATA] Schema database connection failed for configuration=\"%s\": %s",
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
        "[RBS PDATA] Failed to %s table=\"%s\": %s",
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
            "[RBS PDATA] Database connection failed for configuration=\"%s\": %s",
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

PDataMembershipQueryResult QueryPlayerMembership(int client)
{
    if (!IsHumanClient(client)
        || g_iRuntimeUserId[client] != GetClientUserId(client)
        || !g_bRuntimeMembershipKnown[client]
        || !g_bRuntimeMembershipFresh[client])
    {
        return PDataMembership_QueryFailed;
    }

    return g_bRuntimeMember[client]
        ? PDataMembership_Member
        : PDataMembership_NotMember;
}

bool IsPlayerMember(int client)
{
    return QueryPlayerMembership(client) == PDataMembership_Member;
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
            "[RBS PDATA] GetPoints failed for steamid=\"%s\": %s",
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
            "[RBS PDATA] GetRank failed for steamid=\"%s\": %s",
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
            "[RBS PDATA] GetAveragePing could not open configuration=\"%s\" for steamid=\"%s\": %s",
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
            "[RBS PDATA] GetAveragePing failed for steamid=\"%s\": %s",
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
        LogError("[RBS PDATA] Minute persistence skipped because the previous gamesdb write is still active.");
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
        && !g_bBootstrapDatabasePending[client]
        && !g_bSteamGroupRefreshPending[client];

    if (!needsConnectionRecovery && !needsMembershipRecovery)
    {
        return;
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
            "[RBS PDATA] Minute persistence could not open configuration=\"%s\": %s",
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

    if (g_bRuntimeMembershipKnown[client]
        && g_iRuntimeGroupUpdatedAt[client] > 0
        && g_iRuntimeAccountId[client] > 0)
    {
        FormatEx(
            query,
            sizeof(query),
            "INSERT INTO `%s` (`steamid`, `name`, `account_id`, `is_member`, `is_officer`, `group_updated_at`) "
            ... "VALUES ('%s', '%s', %d, %d, %d, FROM_UNIXTIME(%d)) "
            ... "ON DUPLICATE KEY UPDATE "
            ... "`name` = VALUES(`name`), `account_id` = VALUES(`account_id`), "
            ... "`is_member` = VALUES(`is_member`), `is_officer` = VALUES(`is_officer`), "
            ... "`group_updated_at` = VALUES(`group_updated_at`);",
            MEMBERSHIP_DATABASE_TABLE,
            escapedSteamId,
            escapedName,
            g_iRuntimeAccountId[client],
            g_bRuntimeMember[client] ? 1 : 0,
            g_bRuntimeOfficer[client] ? 1 : 0,
            g_iRuntimeGroupUpdatedAt[client]
        );
        txn.AddQuery(query);
    }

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

    LogMessage(
        "[RBS PDATA] Minute persistence committed for %d eligible player(s), %d chat row(s), across %d query(s).",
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
        "[RBS PDATA] Minute persistence transaction failed: players=%d chats_retained=%d queries=%d fail_index=%d error=%s",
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

        ResetClientRuntimeData(client);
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

public Action Command_GroupCheck(int client, int args)
{
    if (!IsHumanClient(client))
    {
        return Plugin_Handled;
    }

    PDataLanguage language = GetPDataLanguage(client);

    if (g_bSteamGroupRefreshPending[client])
    {
        CPrintToChat(client, "%s", g_sGroupCheckChecking[language]);
        return Plugin_Handled;
    }

    if (!g_bRuntimeMembershipKnown[client] || !g_bRuntimeMembershipFresh[client])
    {
        CPrintToChat(client, "%s", g_sGroupCheckFailed[language]);
        return Plugin_Handled;
    }

    if (g_bRuntimeMember[client])
    {
        CPrintToChat(client, "%s", g_sGroupCheckMember[language]);
    }
    else
    {
        CPrintToChat(client, "%s", g_sGroupCheckNonMember[language]);
    }

    return Plugin_Handled;
}

PDataLanguage GetPDataLanguage(int client)
{
    int language = GetClientLanguage(client);

    char code[16];
    char languageName[64];
    GetLanguageInfo(language, code, sizeof(code), languageName, sizeof(languageName));

    if (StrEqual(code, "bp", false)
        || StrContains(code, "pt", false) == 0)
    {
        return PDataLanguage_Portuguese;
    }

    if (StrContains(code, "es", false) == 0)
    {
        return PDataLanguage_Spanish;
    }

    return PDataLanguage_English;
}

void StartClientSteamGroupRefresh(int client, const char[] steamId, const char[] reason)
{
    if (!IsHumanClient(client) || !IsClientAuthorized(client))
    {
        return;
    }

    int accountId = GetAccountIdFromSteam2(steamId);
    if (accountId <= 0)
    {
        return;
    }

    g_bSteamGroupRefreshPending[client] = true;
    g_iSteamGroupRefreshAccountId[client] = accountId;

    if (!SteamWorks_GetUserGroupStatus(client, STEAM_GROUP_ID))
    {
        g_bSteamGroupRefreshPending[client] = false;
        g_iSteamGroupRefreshAccountId[client] = 0;

        LogError(
            "[RBS PDATA] Steam group refresh failed to start for client=%d steamid=\"%s\" reason=\"%s\".",
            client,
            steamId,
            reason
        );
        return;
    }

    LogMessage(
        "[RBS PDATA] Steam group refresh started: client=%d steamid=\"%s\" reason=\"%s\".",
        client,
        steamId,
        reason
    );
}

void TrackClientConnection(int client, const char[] reason)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    CacheClientConnectionData(client);

    if (!g_bRuntimeConnectionKnown[client])
    {
        LogMessage(
            "[RBS PDATA] Runtime connection snapshot incomplete because Steam2/IP is unavailable: client=%d reason=\"%s\".",
            client,
            reason
        );
    }

    if (!IsClientAuthorized(client))
    {
        LogMessage(
            "[RBS PDATA] Membership bootstrap skipped because Steam authorization is unavailable: client=%d steamid=\"%s\" reason=\"%s\".",
            client,
            g_sRuntimeSteamId[client],
            reason
        );
        return;
    }

    char steamId[32];
    if (!GetClientSteam2Id(client, steamId, sizeof(steamId)))
    {
        return;
    }

    if (g_bBootstrapDatabasePending[client])
    {
        return;
    }

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteCell(g_iRuntimeGeneration[client]);
    pack.WriteString(reason);

    g_bBootstrapDatabasePending[client] = true;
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
        LogError(
            "[RBS PDATA] Membership bootstrap could not open configuration=\"%s\" for userid=%d generation=%d reason=\"%s\": %s",
            MEMBERSHIP_DATABASE_CONFIG,
            userid,
            generation,
            reason,
            error
        );
        return;
    }

    Database db = view_as<Database>(hndl);

    if (!IsHumanClient(client)
        || !IsClientAuthorized(client)
        || g_iRuntimeUserId[client] != userid
        || g_iRuntimeGeneration[client] != generation)
    {
        delete db;
        return;
    }

    if (!g_bPDataSchemaReady)
    {
        g_bPDataSchemaReady = EnsurePDataTables(db);
        if (!g_bPDataSchemaReady)
        {
            delete db;
            return;
        }
    }

    char steamId[32];
    if (!GetClientSteam2Id(client, steamId, sizeof(steamId)))
    {
        delete db;
        return;
    }

    char escapedSteamId[65];
    db.Escape(steamId, escapedSteamId, sizeof(escapedSteamId));

    char query[512];
    FormatEx(
        query,
        sizeof(query),
        "SELECT `account_id`, `is_member`, `is_officer`, "
        ... "UNIX_TIMESTAMP(`group_updated_at`), UNIX_TIMESTAMP(`banned_until`) "
        ... "FROM `%s` WHERE `steamid` = '%s' LIMIT 1;",
        MEMBERSHIP_DATABASE_TABLE,
        escapedSteamId
    );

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

        LogError(
            "[RBS PDATA] Membership bootstrap read failed for client=%d steamid=\"%s\": %s",
            client,
            steamId,
            queryError
        );
        delete db;
        return;
    }

    bool needsSteamWorks = true;

    if (results.FetchRow())
    {
        int accountId = results.IsFieldNull(0) ? GetAccountIdFromSteam2(steamId) : results.FetchInt(0);
        bool isMember = !results.IsFieldNull(1) && results.FetchInt(1) == 1;
        bool isOfficer = !results.IsFieldNull(2) && results.FetchInt(2) == 1;
        int groupUpdatedAt = results.IsFieldNull(3) ? 0 : results.FetchInt(3);
        int bannedUntil = results.IsFieldNull(4) ? 0 : results.FetchInt(4);

        g_bRuntimeMembershipKnown[client] = groupUpdatedAt > 0;
        g_bRuntimeMember[client] = isMember;
        g_bRuntimeOfficer[client] = isOfficer;
        g_iRuntimeAccountId[client] = accountId > 0 ? accountId : GetAccountIdFromSteam2(steamId);
        g_iRuntimeGroupUpdatedAt[client] = groupUpdatedAt;
        g_bRuntimeMembershipFresh[client] = groupUpdatedAt > 0
            && groupUpdatedAt >= GetTime() - (7 * 24 * 60 * 60);

        if (bannedUntil > GetTime())
        {
            delete results;
            delete db;
            KickRuntimeBannedClient(client, steamId, bannedUntil);
            return;
        }

        needsSteamWorks = !isMember || !g_bRuntimeMembershipFresh[client];
    }

    delete results;
    delete db;

    if (needsSteamWorks
        && IsHumanClient(client)
        && IsClientAuthorized(client)
        && g_iRuntimeUserId[client] == userid
        && g_iRuntimeGeneration[client] == generation)
    {
        StartClientSteamGroupRefresh(client, steamId, reason);
    }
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
        "[RBS PDATA] Kicking banned player: client=%d steamid=\"%s\" banned_until=\"%s\".",
        client,
        steamId,
        untilText
    );

    KickClient(client, "%s", g_sBanMessage[GetPDataLanguage(client)]);
}

public int SteamWorks_OnClientGroupStatus(int authid, int groupid, bool isMember, bool isOfficer)
{
    if (groupid != STEAM_GROUP_ID)
    {
        return 0;
    }

    int client = GetClientFromSteamWorksAuthId(authid);
    if (client <= 0
        || client > MaxClients
        || !g_bSteamGroupRefreshPending[client]
        || g_iSteamGroupRefreshAccountId[client] != authid)
    {
        return 0;
    }

    g_bSteamGroupRefreshPending[client] = false;
    g_iSteamGroupRefreshAccountId[client] = 0;
    g_bRuntimeMembershipKnown[client] = true;
    g_bRuntimeMembershipFresh[client] = true;
    g_bRuntimeMember[client] = isMember;
    g_bRuntimeOfficer[client] = isOfficer;
    g_iRuntimeAccountId[client] = authid;
    g_iRuntimeGroupUpdatedAt[client] = GetTime();

    char steamId[32];
    if (!GetClientSteam2Id(client, steamId, sizeof(steamId)))
    {
        strcopy(steamId, sizeof(steamId), "<unavailable>");
    }

    LogMessage(
        "[RBS PDATA] Steam group refresh result cached in runtime memory: client=%d steamid=\"%s\" account_id=%d member=%d officer=%d.",
        client,
        steamId,
        authid,
        isMember,
        isOfficer
    );

    if (IsHumanClient(client))
    {
        PDataLanguage language = GetPDataLanguage(client);

        if (isMember)
        {
            CPrintToChat(client, "%s", g_sGroupCheckMember[language]);
        }
        else
        {
            CPrintToChat(client, "%s", g_sGroupCheckNonMember[language]);
        }
    }

    return 0;
}

int GetClientFromSteamWorksAuthId(int authid)
{
    char expectedSteam3[32];
    FormatEx(expectedSteam3, sizeof(expectedSteam3), "[U:1:%d]", authid);

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsHumanClient(client) || !IsClientAuthorized(client))
        {
            continue;
        }

        char steam3[32];
        if (GetClientAuthId(client, AuthId_Steam3, steam3, sizeof(steam3), true)
            && StrEqual(steam3, expectedSteam3))
        {
            return client;
        }
    }

    return 0;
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
    g_bRuntimeMembershipFresh[client] = false;
    g_bRuntimeMember[client] = false;
    g_bRuntimeOfficer[client] = false;
    g_iRuntimeAccountId[client] = 0;
    g_iRuntimeGroupUpdatedAt[client] = 0;
    g_bSteamGroupRefreshPending[client] = false;
    g_iSteamGroupRefreshAccountId[client] = 0;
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

    // Prefer a normally validated identity whenever Steam auth is healthy.
    if (IsClientAuthorized(client)
        && GetClientAuthId(client, AuthId_Steam2, steamId, maxlen, true)
        && IsUsableTrackingSteam2Id(steamId))
    {
        return true;
    }

    // Tracking data is not a permission/security decision. If Steam ticket
    // validation failed but the engine still exposes the player's Steam2 ID,
    // use that identity so IP/GeoIP and ping history continue to work.
    if (!GetClientAuthId(client, AuthId_Steam2, steamId, maxlen, false))
    {
        return false;
    }

    return IsUsableTrackingSteam2Id(steamId);
}

bool GetClientSteam2Id(int client, char[] steamId, int maxlen)
{
    if (!IsHumanClient(client) || !IsClientAuthorized(client))
    {
        return false;
    }

    return GetClientAuthId(client, AuthId_Steam2, steamId, maxlen, true);
}

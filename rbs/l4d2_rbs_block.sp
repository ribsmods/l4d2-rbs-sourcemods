#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS BLOCK - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. Use the "gamesdb" database and create required tables when absent.
 * 6. Write plugin activity to logs/l4d2_rbs_block.log.
 * 7. Keep player-facing text localized in English, Spanish and Portuguese.
 * 8. Read each client's current SourceMod language whenever a message or lang rule check needs it.
 * 9. Use the L4D chat color formatting established by l4d2_moreannounce.
 * 10. Register exactly sm_block and sm_unblock; use !block list for rule listing.
 * 11. Perform the group-member and database guards once at the start of each registered command.
 * 12. Invalid command syntax or values print only the localized "Invalid rule." message.
 * 13. Use STEAM_1:1:1234567890 as the generic Steam2 ID example.
 * 14. Steam2 rule values only need to start with the exact STEAM_ prefix.
 * 15. The value all is deletion-only for steamid, exception and lang; it is never a creatable rule.
 * 16. Rank, points, ping and nonmember are singleton rules: creating one replaces the previous value, and deleting one requires no value.
 * 17. Exception rules are immediate SteamID allowlist overrides.
 * 18. After a successful create or unblock, recheck the creator's current rules against connected players.
 * 19. A matching in-game rule starts a 30-second kick countdown and shows the exact !unblock command.
 * 20. On connection, check the joining player's rules against current players first, then current players' rules against the joiner.
 * 21. Use clear domain verbs: CreateRule*, DeleteRule*, List* and RuleCheck*.
 * 22. Prefer direct, readable rule-specific methods; avoid unnecessary generalization and one-line wrappers.
 * 23. Helpers receive only the inputs they need and own their temporary buffers.
 * 24. SteamID and exception rules cannot target the rule creator's own SteamID.
 * 25. Log every invalid rule attempt while keeping the player-facing response as only the localized invalid-rule message.
 * 26. Read SteamID rule values from GetCmdArgString because L4D2 tokenizes colons as separate command arguments.
 * 27. Rule listings use one global rule-list header, fixed 78-dash separators and one owner/type/value line per rule.
 * 28. Points and rank checks use l4d2_rbs_pdata for the defendant.
 * 29. Membership checks use l4d2_rbs_pdata.
 * 30. Sample every real player's l4d2_rbs_pdata scoreboard ping into a shared six-slot ring every 10 seconds.
 * 31. Ping rules are enforced periodically after a full sample window.
 * 32. A ruler-side ping check uses only that ruler's ping rule and never matches the ruler against themself.
 * 33. RuleCheck* methods return a populated RbsRule on match or a zero-initialized RbsRule with an empty blockType when nothing matches.
 * 34. The command !unblock all deletes every rule owned by the caller.
 * 35. Preserve rule owners across map_transition as five-minute ghost owners so their rules protect the loading gap; remove an owner ghost before that owner is checked on reconnect and on explicit disconnect.
 */

// Version 1.65 - Preserve transitioning players' rules for five minutes with ghost rule owners so early joiners cannot displace them during map loading.
// Version 1.64 - Use l4d2_rbs_pdata for membership, points, rank and ping.
// Version 1.63 - Add !unblock all to remove every rule owned by the caller.
// Version 1.62 - Escape quotes in singleton rule database log messages.
// Version 1.60 - Keep rank, points, ping and nonmember as one rule per player.

#include <sourcemod>
#include <l4d2_rbs_pdata>
#include <multicolors>

#define PLUGIN_VERSION "1.65"
#define DATABASE_CONFIG "gamesdb"
#define DATABASE_TABLE "rbsblock"
#define RBS_BLOCK_LOG_FILE "logs/l4d2_rbs_block.log"

#define MAX_BLOCK_TYPE_LENGTH 16
#define MAX_BLOCK_VALUE_LENGTH 64
#define MAX_LOG_MESSAGE 1024
#define MAX_LANGUAGE_CODE_LENGTH 16
#define RULE_COUNTDOWN_SECONDS 30
#define PING_SAMPLE_COUNT 6
#define PING_SAMPLE_INTERVAL 10.0
#define PING_KICK_INTERVAL (PING_SAMPLE_COUNT * PING_SAMPLE_INTERVAL)
#define GHOST_RULE_LIFETIME 300.0

#define CHAT_PREFIX "\x05[RBS BLOCK]\x01"
#define RULE_LIST_HEADER "\x05[RBS BLOCK]\x01 Rule list"
#define RULE_LIST_SEPARATOR "\x05------------------------------------------------------------------------------\x01"

enum RbsLanguage
{
    RbsLanguage_English = 0,
    RbsLanguage_Spanish,
    RbsLanguage_Portuguese,
    RbsLanguage_Count
};

enum struct RbsRule
{
    int matchedPlayer;
    char ownerSteamId[32];
    char blockType[MAX_BLOCK_TYPE_LENGTH];
    char blockValue[MAX_BLOCK_VALUE_LENGTH];
}

public Plugin myinfo =
{
    name = "l4d2_rbs_block",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

Database g_hDatabase = null;
bool g_bDatabaseReady = false;
bool g_bTableReady = false;
char g_sRbsBlockLogPath[PLATFORM_MAX_PATH];
Handle g_hRuleCountdownTimer[MAXPLAYERS + 1];
int g_iRuleCountdownSeconds[MAXPLAYERS + 1];
bool g_bConnectionRuleCheckStarted[MAXPLAYERS + 1];
Handle g_hPingSampleTimer = null;
Handle g_hPingKickTimer = null;
int g_iPingSamplePosition = 0;
int g_iPlayerPingSamples[MAXPLAYERS + 1][PING_SAMPLE_COUNT];
bool g_bPlayerPingSampleValid[MAXPLAYERS + 1][PING_SAMPLE_COUNT];
ArrayList g_aGhostRuleOwnerSteamIds = null;
ArrayList g_aGhostRuleOwnerNames = null;
Handle g_hGhostRuleExpiryTimer = null;

char g_sRuleCreated[RbsLanguage_Count][192] =
{
    "Rule %s %s created!",
    "¡Regla %s %s creada!",
    "Regra %s %s criada!"
};

char g_sRuleExists[RbsLanguage_Count][192] =
{
    "Rule %s %s already exists.",
    "La regla %s %s ya existe.",
    "A regra %s %s já existe."
};

char g_sRuleRemoved[RbsLanguage_Count][192] =
{
    "Rule %s %s removed!",
    "¡Regla %s %s eliminada!",
    "Regra %s %s removida!"
};

char g_sRuleNotFound[RbsLanguage_Count][192] =
{
    "Rule %s %s was not found.",
    "No se encontró la regla %s %s.",
    "A regra %s %s não foi encontrada."
};

char g_sAllRulesRemoved[RbsLanguage_Count][192] =
{
    "All rules of type %s were removed!",
    "¡Todas las reglas del tipo %s fueron eliminadas!",
    "Todas as regras do tipo %s foram removidas!"
};

char g_sEveryRuleRemoved[RbsLanguage_Count][192] =
{
    "All your rules were removed!",
    "¡Todas tus reglas fueron eliminadas!",
    "Todas as suas regras foram removidas!"
};

char g_sNoRulesToRemove[RbsLanguage_Count][192] =
{
    "You have no rules to remove.",
    "No tienes reglas para eliminar.",
    "Você não tem regras para remover."
};

char g_sSingletonRuleRemoved[RbsLanguage_Count][192] =
{
    "%s rule removed!",
    "¡Regla de %s eliminada!",
    "Regra de %s removida!"
};

char g_sSingletonRuleNotFound[RbsLanguage_Count][192] =
{
    "%s rule was not found.",
    "No se encontró la regla de %s.",
    "A regra de %s não foi encontrada."
};

char g_sNoRulesOfType[RbsLanguage_Count][192] =
{
    "No rules of type %s were found.",
    "No se encontraron reglas del tipo %s.",
    "Nenhuma regra do tipo %s foi encontrada."
};

char g_sNoCurrentRules[RbsLanguage_Count][192] =
{
    "No rules were found for players in the current game.",
    "No se encontraron reglas para los jugadores de la partida actual.",
    "Nenhuma regra foi encontrada para jogadores na partida atual."
};

char g_sDatabaseNotReady[RbsLanguage_Count][192] =
{
    "The block database is not ready yet.",
    "La base de datos de bloqueos todavía no está lista.",
    "O banco de dados de bloqueios ainda não está pronto."
};

char g_sDatabaseError[RbsLanguage_Count][192] =
{
    "The database operation failed. Check the server logs.",
    "La operación de la base de datos falló. Revisa los registros del servidor.",
    "A operação do banco de dados falhou. Verifique os logs do servidor."
};

char g_sAuthUnavailable[RbsLanguage_Count][192] =
{
    "Your SteamID is not available yet.",
    "Tu SteamID todavía no está disponible.",
    "Sua SteamID ainda não está disponível."
};

char g_sInvalidRule[RbsLanguage_Count][192] =
{
    "Invalid rule.",
    "Regla inválida.",
    "Regra inválida."
};

char g_sMembersOnly[RbsLanguage_Count][192] =
{
    "Only group members can use rule commands.",
    "Solo los miembros del grupo pueden usar los comandos de reglas.",
    "Somente membros do grupo podem usar os comandos de regras."
};

char g_sKickRuleMatch[RbsLanguage_Count][192] =
{
    "Rule %s %s matches player ingame",
    "La regla %s %s coincide con un jugador en la partida",
    "A regra %s %s corresponde a um jogador na partida"
};

char g_sKickPingMatch[RbsLanguage_Count][192] =
{
    "Rule ping %d matches player ingame",
    "La regla ping %d coincide con un jugador en la partida",
    "A regra ping %d corresponde a um jogador na partida"
};

char g_sKickConnectionBlock[RbsLanguage_Count][192] =
{
    "%s rule %s %s",
    "Regla de %s: %s %s",
    "Regra de %s: %s %s"
};


public void OnPluginStart()
{
    EngineVersion game = GetEngineVersion();
    if (game != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    BuildPath(Path_SM, g_sRbsBlockLogPath, sizeof(g_sRbsBlockLogPath), RBS_BLOCK_LOG_FILE);
    g_aGhostRuleOwnerSteamIds = new ArrayList(ByteCountToCells(32));
    g_aGhostRuleOwnerNames = new ArrayList(ByteCountToCells(MAX_NAME_LENGTH));
    RbsBlockLog("SYSTEM", "Plugin loaded: version=\"%s\" database=\"%s\" table=\"%s\".", PLUGIN_VERSION, DATABASE_CONFIG, DATABASE_TABLE);

    RegConsoleCmd("sm_block", Command_Block);
    HookEventEx("map_transition", Event_MapTransition, EventHookMode_PostNoCopy);
    RegConsoleCmd("sm_unblock", Command_Unblock);

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientRuntimeState(client);
    }

    StartPingSampling();
    ConnectDatabase();
}

public void OnPluginEnd()
{
    RbsBlockLog("SYSTEM", "Plugin unloaded: version=\"%s\".", PLUGIN_VERSION);

    StopPingSampling();
    ClearGhostRuleOwners("plugin unload");

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientRuntimeState(client);
    }

    if (g_hDatabase != null)
    {
        delete g_hDatabase;
        g_hDatabase = null;
    }

    delete g_aGhostRuleOwnerSteamIds;
    g_aGhostRuleOwnerSteamIds = null;
    delete g_aGhostRuleOwnerNames;
    g_aGhostRuleOwnerNames = null;
}

public void OnMapStart()
{
    StartPingSampling();
}

public void OnMapEnd()
{
    StopPingSampling();

    // TIMER_FLAG_NO_MAPCHANGE closes timers automatically. Clear the
    // handles so no stale countdown state survives the map change.
    for (int client = 1; client <= MaxClients; client++)
    {
        StopRuleCountdown(client);
    }
}

public void OnClientPutInServer(int client)
{
    ResetClientRuntimeState(client);
}

public void OnClientPostAdminCheck(int client)
{
    StartConnectionRuleCheck(client);
}

public void OnClientDisconnect(int client)
{
    char steamId[32];
    if (client > 0
        && client <= MaxClients
        && GetClientAuthId(client, AuthId_Steam2, steamId, sizeof(steamId), false))
    {
        DeleteGhostRuleOwner(steamId, "explicit disconnect");
    }

    ResetClientRuntimeState(client);
}

public void Event_MapTransition(Event event, const char[] name, bool dontBroadcast)
{
    CaptureGhostRuleOwners();
}

void CaptureGhostRuleOwners()
{
    ClearGhostRuleOwners("new map transition");

    if (!IsDatabaseUsableSilently())
    {
        RbsBlockLog("GHOST_RULE", "Skipped map-transition ghost capture because the database is not ready.");
        return;
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        char steamId[32];
        if (!GetClientSteam2Id(client, steamId, sizeof(steamId)))
        {
            continue;
        }

        ArrayList rules = ListPlayerRules(steamId);
        if (rules == null)
        {
            continue;
        }

        bool hasRules = rules.Length > 0;
        delete rules;

        if (!hasRules)
        {
            continue;
        }

        char playerName[MAX_NAME_LENGTH];
        GetClientName(client, playerName, sizeof(playerName));
        g_aGhostRuleOwnerSteamIds.PushString(steamId);
        g_aGhostRuleOwnerNames.PushString(playerName);

        RbsBlockLogClient(
            client,
            "GHOST_RULE",
            "Preserved rule owner across map transition for %.0f seconds.",
            GHOST_RULE_LIFETIME
        );
    }

    int ghostCount = g_aGhostRuleOwnerSteamIds.Length;
    if (ghostCount == 0)
    {
        RbsBlockLog("GHOST_RULE", "Map transition captured no players with rules.");
        return;
    }

    g_hGhostRuleExpiryTimer = CreateTimer(
        GHOST_RULE_LIFETIME,
        Timer_ExpireGhostRuleOwners
    );

    RbsBlockLog(
        "GHOST_RULE",
        "Map transition preserved %d rule owner(s) with a %.0f-second expiry.",
        ghostCount,
        GHOST_RULE_LIFETIME
    );
}

public Action Timer_ExpireGhostRuleOwners(Handle timer)
{
    if (timer != g_hGhostRuleExpiryTimer)
    {
        return Plugin_Stop;
    }

    g_hGhostRuleExpiryTimer = null;
    ClearGhostRuleOwners("five-minute expiry");
    return Plugin_Stop;
}

void ClearGhostRuleOwners(const char[] reason)
{
    if (g_hGhostRuleExpiryTimer != null)
    {
        delete g_hGhostRuleExpiryTimer;
        g_hGhostRuleExpiryTimer = null;
    }

    int ghostCount = 0;
    if (g_aGhostRuleOwnerSteamIds != null)
    {
        ghostCount = g_aGhostRuleOwnerSteamIds.Length;
        g_aGhostRuleOwnerSteamIds.Clear();
    }

    if (g_aGhostRuleOwnerNames != null)
    {
        g_aGhostRuleOwnerNames.Clear();
    }

    if (ghostCount > 0)
    {
        RbsBlockLog(
            "GHOST_RULE",
            "Cleared %d ghost rule owner(s): reason=\"%s\".",
            ghostCount,
            reason
        );
    }
}

int FindGhostRuleOwner(const char[] steamId)
{
    if (g_aGhostRuleOwnerSteamIds == null)
    {
        return -1;
    }

    for (int index = 0; index < g_aGhostRuleOwnerSteamIds.Length; index++)
    {
        char ghostSteamId[32];
        g_aGhostRuleOwnerSteamIds.GetString(index, ghostSteamId, sizeof(ghostSteamId));
        if (StrEqual(ghostSteamId, steamId, false))
        {
            return index;
        }
    }

    return -1;
}

void DeleteGhostRuleOwner(const char[] steamId, const char[] reason)
{
    int index = FindGhostRuleOwner(steamId);
    if (index == -1)
    {
        return;
    }

    char playerName[MAX_NAME_LENGTH];
    g_aGhostRuleOwnerNames.GetString(index, playerName, sizeof(playerName));
    g_aGhostRuleOwnerSteamIds.Erase(index);
    g_aGhostRuleOwnerNames.Erase(index);

    RbsBlockLog(
        "GHOST_RULE",
        "Removed ghost rule owner name=\"%s\" steamid=\"%s\": reason=\"%s\".",
        playerName,
        steamId,
        reason
    );

    if (g_aGhostRuleOwnerSteamIds.Length == 0 && g_hGhostRuleExpiryTimer != null)
    {
        delete g_hGhostRuleExpiryTimer;
        g_hGhostRuleExpiryTimer = null;
    }
}

void ConnectDatabase()
{
    g_bDatabaseReady = false;
    g_bTableReady = false;
    RbsBlockLog("DATABASE", "Connecting with configuration=\"%s\".", DATABASE_CONFIG);
    SQL_TConnect(SQL_OnConnect, DATABASE_CONFIG);
}

public void SQL_OnConnect(Handle owner, Handle hndl, const char[] error, any data)
{
    if (hndl == null)
    {
        LogError("[RBS BLOCK] Database connection failed: %s", error);
        RbsBlockLog("DATABASE_ERROR", "Connection failed: %s", error);
        g_bDatabaseReady = false;
        g_bTableReady = false;
        return;
    }

    if (g_hDatabase != null)
    {
        delete g_hDatabase;
    }

    g_hDatabase = view_as<Database>(hndl);
    g_bDatabaseReady = true;
    RbsBlockLog("DATABASE", "Connected successfully with configuration=\"%s\".", DATABASE_CONFIG);
    EnsureDatabaseTable();
}

void EnsureDatabaseTable()
{
    if (!g_bDatabaseReady || g_hDatabase == null)
    {
        return;
    }

    char query[1024];
    FormatEx(
        query,
        sizeof(query),
        "CREATE TABLE IF NOT EXISTS `%s` ("
        ... "`steamid` VARCHAR(32) NOT NULL,"
        ... "`blocktype` VARCHAR(16) NOT NULL,"
        ... "`blockvalue` VARCHAR(64) NOT NULL,"
        ... "PRIMARY KEY (`steamid`, `blocktype`, `blockvalue`)"
        ... ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;",
        DATABASE_TABLE
    );

    g_hDatabase.Query(SQL_OnTableEnsured, query);
}

public void SQL_OnTableEnsured(Database db, DBResultSet results, const char[] error, any data)
{
    if (results == null || error[0] != '\0')
    {
        LogError("[RBS BLOCK] Failed to ensure the %s table: %s", DATABASE_TABLE, error);
        RbsBlockLog("DATABASE_ERROR", "Failed to ensure table=\"%s\": %s", DATABASE_TABLE, error);
        g_bTableReady = false;
        return;
    }

    g_bTableReady = true;
    RbsBlockLog("DATABASE", "Table ready: %s.", DATABASE_TABLE);

    for (int client = 1; client <= MaxClients; client++)
    {
        StartConnectionRuleCheck(client);
    }
}

public Action Command_Block(int client, int args)
{
    if (!CanUsePlayerCommand(client))
    {
        return Plugin_Handled;
    }

    if (!IsDatabaseUsable(client))
    {
        return Plugin_Handled;
    }

    if (args < 1)
    {
        InvalidRule(client);
        return Plugin_Handled;
    }

    char blockType[MAX_BLOCK_TYPE_LENGTH];
    GetCmdArg(1, blockType, sizeof(blockType));
    NormalizeLowercase(blockType);

    if (StrEqual(blockType, "list"))
    {
        ListRules(client);
        return Plugin_Handled;
    }

    if (StrEqual(blockType, "nonmember"))
    {
        CreateRuleNonMember(client, args);
        return Plugin_Handled;
    }

    if (StrEqual(blockType, "steamid"))
    {
        CreateRuleSteamId(client);
        return Plugin_Handled;
    }

    if (StrEqual(blockType, "exception"))
    {
        CreateRuleException(client);
        return Plugin_Handled;
    }

    if (StrEqual(blockType, "lang"))
    {
        CreateRuleLang(client, args);
        return Plugin_Handled;
    }

    if (StrEqual(blockType, "rank"))
    {
        CreateRuleRank(client, args);
        return Plugin_Handled;
    }

    if (StrEqual(blockType, "points"))
    {
        CreateRulePoints(client, args);
        return Plugin_Handled;
    }

    if (StrEqual(blockType, "ping"))
    {
        CreateRulePing(client, args);
        return Plugin_Handled;
    }

    InvalidRule(client);
    return Plugin_Handled;
}

void ListRules(int client)
{
    char target[MAX_BLOCK_VALUE_LENGTH];
    if (!GetRuleValue(target, sizeof(target)))
    {
        ListOwnRules(client);
        return;
    }

    if (StrEqual(target, "all", false))
    {
        ListCurrentPlayersRules(client);
        return;
    }

    if (!IsSteamId(target))
    {
        InvalidRule(client);
        return;
    }

    ListSteamIdRules(client, target);
}

void CreateRuleNonMember(int client, int args)
{
    if (args != 1)
    {
        InvalidRule(client);
        return;
    }

    InsertOrUpdateRuleDatabase(client, "nonmember", "true");
}

void CreateRuleSteamId(int client)
{
    char value[MAX_BLOCK_VALUE_LENGTH];
    if (!GetRuleValue(value, sizeof(value)) || !IsSteamId(value) || IsOwnSteamId(client, value))
    {
        InvalidRule(client);
        return;
    }

    InsertRuleDatabase(client, "steamid", value);
}

void CreateRuleException(int client)
{
    char value[MAX_BLOCK_VALUE_LENGTH];
    if (!GetRuleValue(value, sizeof(value)) || !IsSteamId(value) || IsOwnSteamId(client, value))
    {
        InvalidRule(client);
        return;
    }

    InsertRuleDatabase(client, "exception", value);
}

void CreateRuleLang(int client, int args)
{
    if (args != 2)
    {
        InvalidRule(client);
        return;
    }

    char languageCode[MAX_LANGUAGE_CODE_LENGTH];
    GetCmdArg(2, languageCode, sizeof(languageCode));
    TrimString(languageCode);
    NormalizeLowercase(languageCode);

    int languageId = GetLanguageByCode(languageCode);
    if (languageId == -1)
    {
        InvalidRule(client);
        return;
    }

    GetLanguageInfo(languageId, languageCode, sizeof(languageCode));

    InsertRuleDatabase(client, "lang", languageCode);
}

void CreateRuleRank(int client, int args)
{
    CreateNumberRule(client, args, "rank");
}

void CreateRulePoints(int client, int args)
{
    CreateNumberRule(client, args, "points");
}

void CreateRulePing(int client, int args)
{
    CreateNumberRule(client, args, "ping");
}

void CreateNumberRule(int client, int args, const char[] blockType)
{
    if (args != 2)
    {
        InvalidRule(client);
        return;
    }

    char value[MAX_BLOCK_VALUE_LENGTH];
    GetCmdArg(2, value, sizeof(value));
    TrimString(value);

    if (!IsNumber(value))
    {
        InvalidRule(client);
        return;
    }

    InsertOrUpdateRuleDatabase(client, blockType, value);
}

public Action Command_Unblock(int client, int args)
{
    if (!CanUsePlayerCommand(client))
    {
        return Plugin_Handled;
    }

    if (!IsDatabaseUsable(client))
    {
        return Plugin_Handled;
    }

    if (args < 1)
    {
        InvalidRule(client);
        return Plugin_Handled;
    }

    char blockType[MAX_BLOCK_TYPE_LENGTH];
    GetCmdArg(1, blockType, sizeof(blockType));
    NormalizeLowercase(blockType);

    if (StrEqual(blockType, "all"))
    {
        DeleteAllRules(client, args);
        return Plugin_Handled;
    }

    if (StrEqual(blockType, "nonmember"))
    {
        DeleteRuleNonMember(client, args);
        return Plugin_Handled;
    }

    if (StrEqual(blockType, "steamid"))
    {
        DeleteRuleSteamId(client);
        return Plugin_Handled;
    }

    if (StrEqual(blockType, "exception"))
    {
        DeleteRuleException(client);
        return Plugin_Handled;
    }

    if (StrEqual(blockType, "lang"))
    {
        DeleteRuleLang(client, args);
        return Plugin_Handled;
    }

    if (StrEqual(blockType, "rank"))
    {
        DeleteRuleRank(client, args);
        return Plugin_Handled;
    }

    if (StrEqual(blockType, "points"))
    {
        DeleteRulePoints(client, args);
        return Plugin_Handled;
    }

    if (StrEqual(blockType, "ping"))
    {
        DeleteRulePing(client, args);
        return Plugin_Handled;
    }

    InvalidRule(client);
    return Plugin_Handled;
}

void DeleteAllRules(int client, int args)
{
    if (args != 1)
    {
        InvalidRule(client);
        return;
    }

    char ownerSteamId[32];
    if (!GetClientSteam2Id(client, ownerSteamId, sizeof(ownerSteamId)))
    {
        RbsPrint(client, g_sAuthUnavailable[GetRbsLanguage(client)]);
        return;
    }

    char escapedOwner[65];
    g_hDatabase.Escape(ownerSteamId, escapedOwner, sizeof(escapedOwner));

    char query[256];
    FormatEx(
        query,
        sizeof(query),
        "DELETE FROM `%s` WHERE `steamid` = '%s';",
        DATABASE_TABLE,
        escapedOwner
    );

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    g_hDatabase.Query(SQL_OnAllRulesDeleted, query, pack);
}

public void SQL_OnAllRulesDeleted(Database db, DBResultSet results, const char[] error, any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();

    int userid = pack.ReadCell();
    delete pack;

    int client = GetClientOfUserId(userid);
    if (!IsValidReplyClient(client))
    {
        return;
    }

    if (results == null || error[0] != '\0')
    {
        LogError("[RBS BLOCK] Failed to delete all rules owned by the caller: %s", error);
        RbsBlockLogClient(client, "DATABASE_ERROR", "Failed to delete all rules owned by the caller: %s", error);
        RbsPrint(client, g_sDatabaseError[GetRbsLanguage(client)]);
        return;
    }

    if (results.AffectedRows > 0)
    {
        RbsBlockLogClient(client, "RULE_DELETE", "Removed all caller rules affected_rows=%d.", results.AffectedRows);
        RbsPrint(client, g_sEveryRuleRemoved[GetRbsLanguage(client)]);
    }
    else
    {
        RbsBlockLogClient(client, "RULE_DELETE", "No caller rules found while removing all rules.");
        RbsPrint(client, g_sNoRulesToRemove[GetRbsLanguage(client)]);
    }

    RefreshCreatorCountdown(client, false);
}

void DeleteRuleNonMember(int client, int args)
{
    if (args != 1)
    {
        InvalidRule(client);
        return;
    }

    DeleteSingletonRule(client, "nonmember");
}

void DeleteRuleSteamId(int client)
{
    char value[MAX_BLOCK_VALUE_LENGTH];
    if (!GetRuleValue(value, sizeof(value)))
    {
        InvalidRule(client);
        return;
    }

    if (StrEqual(value, "all", false))
    {
        DeleteAllRulesOfType(client, "steamid");
        return;
    }

    if (!IsSteamId(value))
    {
        InvalidRule(client);
        return;
    }

    DeleteExactRule(client, "steamid", value);
}

void DeleteRuleException(int client)
{
    char value[MAX_BLOCK_VALUE_LENGTH];
    if (!GetRuleValue(value, sizeof(value)))
    {
        InvalidRule(client);
        return;
    }

    if (StrEqual(value, "all", false))
    {
        DeleteAllRulesOfType(client, "exception");
        return;
    }

    if (!IsSteamId(value))
    {
        InvalidRule(client);
        return;
    }

    DeleteExactRule(client, "exception", value);
}

void DeleteRuleLang(int client, int args)
{
    if (args != 2)
    {
        InvalidRule(client);
        return;
    }

    char languageCode[MAX_LANGUAGE_CODE_LENGTH];
    GetCmdArg(2, languageCode, sizeof(languageCode));
    TrimString(languageCode);

    if (StrEqual(languageCode, "all", false))
    {
        DeleteAllRulesOfType(client, "lang");
        return;
    }

    NormalizeLowercase(languageCode);

    int languageId = GetLanguageByCode(languageCode);
    if (languageId == -1)
    {
        InvalidRule(client);
        return;
    }

    GetLanguageInfo(languageId, languageCode, sizeof(languageCode));
    DeleteExactRule(client, "lang", languageCode);
}

void DeleteRuleRank(int client, int args)
{
    if (args != 1)
    {
        InvalidRule(client);
        return;
    }

    DeleteSingletonRule(client, "rank");
}

void DeleteRulePoints(int client, int args)
{
    if (args != 1)
    {
        InvalidRule(client);
        return;
    }

    DeleteSingletonRule(client, "points");
}

void DeleteRulePing(int client, int args)
{
    if (args != 1)
    {
        InvalidRule(client);
        return;
    }

    DeleteSingletonRule(client, "ping");
}

bool CanUsePlayerCommand(int client)
{
    if (client <= 0)
    {
        ReplyToCommand(client, "[RBS BLOCK] This command can only be used in-game.");
        return false;
    }

    if (!IsClientInGame(client) || IsFakeClient(client))
    {
        return false;
    }

    if (!RBSPData_IsMember(client))
    {
        char command[32];
        GetCmdArg(0, command, sizeof(command));

        RbsPrint(client, g_sMembersOnly[GetRbsLanguage(client)]);
        RbsBlockLogClient(client, "ACCESS", "Denied command=\"%s\" because the player is not a group member.", command);
        return false;
    }

    return true;
}

bool IsDatabaseUsable(int client)
{
    if (!g_bDatabaseReady || !g_bTableReady || g_hDatabase == null)
    {
        RbsPrint(client, g_sDatabaseNotReady[GetRbsLanguage(client)]);
        RbsBlockLogClient(client, "DATABASE", "Denied command because the database or table is not ready.");
        return false;
    }

    return true;
}

bool GetClientSteam2Id(int client, char[] steamId, int maxlen)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || IsFakeClient(client)
        || !IsClientAuthorized(client))
    {
        return false;
    }

    return GetClientAuthId(client, AuthId_Steam2, steamId, maxlen, true);
}

void InsertOrUpdateRuleDatabase(int client, const char[] blockType, const char[] blockValue)
{
    char ownerSteamId[32];
    if (!GetClientSteam2Id(client, ownerSteamId, sizeof(ownerSteamId)))
    {
        RbsPrint(client, g_sAuthUnavailable[GetRbsLanguage(client)]);
        return;
    }

    char escapedOwner[65];
    char escapedValue[(MAX_BLOCK_VALUE_LENGTH * 2) + 1];
    g_hDatabase.Escape(ownerSteamId, escapedOwner, sizeof(escapedOwner));
    g_hDatabase.Escape(blockValue, escapedValue, sizeof(escapedValue));

    char deleteQuery[384];
    FormatEx(
        deleteQuery,
        sizeof(deleteQuery),
        "DELETE FROM `%s` WHERE `steamid` = '%s' AND `blocktype` = '%s';",
        DATABASE_TABLE,
        escapedOwner,
        blockType
    );

    char insertQuery[512];
    FormatEx(
        insertQuery,
        sizeof(insertQuery),
        "INSERT INTO `%s` (`steamid`, `blocktype`, `blockvalue`) VALUES ('%s', '%s', '%s');",
        DATABASE_TABLE,
        escapedOwner,
        blockType,
        escapedValue
    );

    Transaction transaction = new Transaction();
    transaction.AddQuery(deleteQuery);
    transaction.AddQuery(insertQuery);

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteString(blockType);
    pack.WriteString(blockValue);

    g_hDatabase.Execute(transaction, SQL_OnSingletonRuleInserted, SQL_OnSingletonRuleInsertFailed, pack);
}

public void SQL_OnSingletonRuleInserted(Database db, any data, int numQueries, DBResultSet[] results, any[] queryData)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();

    int userid = pack.ReadCell();
    char blockType[MAX_BLOCK_TYPE_LENGTH];
    char blockValue[MAX_BLOCK_VALUE_LENGTH];
    pack.ReadString(blockType, sizeof(blockType));
    pack.ReadString(blockValue, sizeof(blockValue));
    delete pack;

    int client = GetClientOfUserId(userid);
    if (!IsValidReplyClient(client))
    {
        return;
    }

    RbsBlockLogClient(client, "RULE_CREATE", "Created or updated singleton rule type=\"%s\" value=\"%s\".", blockType, blockValue);
    PrintRuleCreated(client, blockType, blockValue);
    RefreshCreatorCountdown(client, true);
}

public void SQL_OnSingletonRuleInsertFailed(Database db, any data, int numQueries, const char[] error, int failIndex, any[] queryData)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();

    int userid = pack.ReadCell();
    char blockType[MAX_BLOCK_TYPE_LENGTH];
    char blockValue[MAX_BLOCK_VALUE_LENGTH];
    pack.ReadString(blockType, sizeof(blockType));
    pack.ReadString(blockValue, sizeof(blockValue));
    delete pack;

    int client = GetClientOfUserId(userid);
    if (!IsValidReplyClient(client))
    {
        return;
    }

    LogError("[RBS BLOCK] Failed to create or update singleton rule: %s", error);
    RbsBlockLogClient(client, "DATABASE_ERROR", "Failed to create or update singleton rule type=\"%s\" value=\"%s\" query_index=%d: %s", blockType, blockValue, failIndex, error);
    RbsPrint(client, g_sDatabaseError[GetRbsLanguage(client)]);
}

void InsertRuleDatabase(int client, const char[] blockType, const char[] blockValue)
{
    char ownerSteamId[32];
    if (!GetClientSteam2Id(client, ownerSteamId, sizeof(ownerSteamId)))
    {
        RbsPrint(client, g_sAuthUnavailable[GetRbsLanguage(client)]);
        return;
    }

    char escapedOwner[65];
    char escapedValue[(MAX_BLOCK_VALUE_LENGTH * 2) + 1];
    g_hDatabase.Escape(ownerSteamId, escapedOwner, sizeof(escapedOwner));
    g_hDatabase.Escape(blockValue, escapedValue, sizeof(escapedValue));

    char query[512];
    FormatEx(
        query,
        sizeof(query),
        "INSERT IGNORE INTO `%s` (`steamid`, `blocktype`, `blockvalue`) "
        ... "VALUES ('%s', '%s', '%s');",
        DATABASE_TABLE,
        escapedOwner,
        blockType,
        escapedValue
    );

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteString(blockType);
    pack.WriteString(blockValue);
    g_hDatabase.Query(SQL_OnRuleInserted, query, pack);
}

public void SQL_OnRuleInserted(Database db, DBResultSet results, const char[] error, any data)
{

    DataPack pack = view_as<DataPack>(data);
    pack.Reset();

    int userid = pack.ReadCell();
    char blockType[MAX_BLOCK_TYPE_LENGTH];
    char blockValue[MAX_BLOCK_VALUE_LENGTH];
    pack.ReadString(blockType, sizeof(blockType));
    pack.ReadString(blockValue, sizeof(blockValue));
    delete pack;

    int client = GetClientOfUserId(userid);
    if (!IsValidReplyClient(client))
    {
        return;
    }

    if (results == null || error[0] != '\0')
    {
        LogError("[RBS BLOCK] Failed to insert rule: %s", error);
        RbsBlockLogClient(client, "DATABASE_ERROR", "Failed to insert rule type=\"%s\" value=\"%s\": %s", blockType, blockValue, error);
        RbsPrint(client, g_sDatabaseError[GetRbsLanguage(client)]);
        return;
    }

    if (results.AffectedRows > 0)
    {
        RbsBlockLogClient(client, "RULE_CREATE", "Created rule type=\"%s\" value=\"%s\".", blockType, blockValue);
        PrintRuleCreated(client, blockType, blockValue);
        RefreshCreatorCountdown(client, true);
        return;
    }

    RbsBlockLogClient(client, "RULE_CREATE", "Rule already existed type=\"%s\" value=\"%s\".", blockType, blockValue);
    RbsPrint(client, g_sRuleExists[GetRbsLanguage(client)], blockType, blockValue);
}

void DeleteExactRule(int client, const char[] blockType, const char[] blockValue)
{
    char ownerSteamId[32];
    if (!GetClientSteam2Id(client, ownerSteamId, sizeof(ownerSteamId)))
    {
        RbsPrint(client, g_sAuthUnavailable[GetRbsLanguage(client)]);
        return;
    }

    char escapedOwner[65];
    char escapedValue[(MAX_BLOCK_VALUE_LENGTH * 2) + 1];
    g_hDatabase.Escape(ownerSteamId, escapedOwner, sizeof(escapedOwner));
    g_hDatabase.Escape(blockValue, escapedValue, sizeof(escapedValue));

    char query[512];
    FormatEx(
        query,
        sizeof(query),
        "DELETE FROM `%s` WHERE `steamid` = '%s' "
        ... "AND `blocktype` = '%s' AND `blockvalue` = '%s';",
        DATABASE_TABLE,
        escapedOwner,
        blockType,
        escapedValue
    );

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteString(blockType);
    pack.WriteString(blockValue);
    g_hDatabase.Query(SQL_OnExactRuleDeleted, query, pack);
}

public void SQL_OnExactRuleDeleted(Database db, DBResultSet results, const char[] error, any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();

    int userid = pack.ReadCell();
    char blockType[MAX_BLOCK_TYPE_LENGTH];
    char blockValue[MAX_BLOCK_VALUE_LENGTH];
    pack.ReadString(blockType, sizeof(blockType));
    pack.ReadString(blockValue, sizeof(blockValue));
    delete pack;

    int client = GetClientOfUserId(userid);
    if (!IsValidReplyClient(client))
    {
        return;
    }

    if (results == null || error[0] != '\0')
    {
        LogError("[RBS BLOCK] Failed to delete exact rule: %s", error);
        RbsBlockLogClient(client, "DATABASE_ERROR", "Failed to delete rule type=\"%s\" value=\"%s\": %s", blockType, blockValue, error);
        RbsPrint(client, g_sDatabaseError[GetRbsLanguage(client)]);
        return;
    }

    if (results != null && results.AffectedRows > 0)
    {
        RbsBlockLogClient(client, "RULE_DELETE", "Removed rule type=\"%s\" value=\"%s\".", blockType, blockValue);
        RbsPrint(client, g_sRuleRemoved[GetRbsLanguage(client)], blockType, blockValue);
    }
    else
    {
        RbsBlockLogClient(client, "RULE_DELETE", "Rule not found type=\"%s\" value=\"%s\".", blockType, blockValue);
        RbsPrint(client, g_sRuleNotFound[GetRbsLanguage(client)], blockType, blockValue);
    }

    RefreshCreatorCountdown(client, false);
}

void DeleteSingletonRule(int client, const char[] blockType)
{
    char ownerSteamId[32];
    if (!GetClientSteam2Id(client, ownerSteamId, sizeof(ownerSteamId)))
    {
        RbsPrint(client, g_sAuthUnavailable[GetRbsLanguage(client)]);
        return;
    }

    char escapedOwner[65];
    g_hDatabase.Escape(ownerSteamId, escapedOwner, sizeof(escapedOwner));

    char query[384];
    FormatEx(
        query,
        sizeof(query),
        "DELETE FROM `%s` WHERE `steamid` = '%s' AND `blocktype` = '%s';",
        DATABASE_TABLE,
        escapedOwner,
        blockType
    );

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteString(blockType);
    g_hDatabase.Query(SQL_OnSingletonRuleDeleted, query, pack);
}

public void SQL_OnSingletonRuleDeleted(Database db, DBResultSet results, const char[] error, any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();

    int userid = pack.ReadCell();
    char blockType[MAX_BLOCK_TYPE_LENGTH];
    pack.ReadString(blockType, sizeof(blockType));
    delete pack;

    int client = GetClientOfUserId(userid);
    if (!IsValidReplyClient(client))
    {
        return;
    }

    if (results == null || error[0] != '\0')
    {
        LogError("[RBS BLOCK] Failed to delete singleton rule %s: %s", blockType, error);
        RbsBlockLogClient(client, "DATABASE_ERROR", "Failed to delete singleton rule type=\"%s\": %s", blockType, error);
        RbsPrint(client, g_sDatabaseError[GetRbsLanguage(client)]);
        return;
    }

    char displayType[MAX_BLOCK_TYPE_LENGTH];
    strcopy(displayType, sizeof(displayType), blockType);
    displayType[0] = CharToUpper(displayType[0]);

    if (results.AffectedRows > 0)
    {
        RbsBlockLogClient(client, "RULE_DELETE", "Removed singleton rule type=\"%s\" affected_rows=%d.", blockType, results.AffectedRows);
        RbsPrint(client, g_sSingletonRuleRemoved[GetRbsLanguage(client)], displayType);
    }
    else
    {
        RbsBlockLogClient(client, "RULE_DELETE", "Singleton rule not found type=\"%s\".", blockType);
        RbsPrint(client, g_sSingletonRuleNotFound[GetRbsLanguage(client)], displayType);
    }

    RefreshCreatorCountdown(client, false);
}

void DeleteAllRulesOfType(int client, const char[] blockType)
{
    char ownerSteamId[32];
    if (!GetClientSteam2Id(client, ownerSteamId, sizeof(ownerSteamId)))
    {
        RbsPrint(client, g_sAuthUnavailable[GetRbsLanguage(client)]);
        return;
    }

    char escapedOwner[65];
    g_hDatabase.Escape(ownerSteamId, escapedOwner, sizeof(escapedOwner));

    char query[384];
    FormatEx(
        query,
        sizeof(query),
        "DELETE FROM `%s` WHERE `steamid` = '%s' AND `blocktype` = '%s';",
        DATABASE_TABLE,
        escapedOwner,
        blockType
    );

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteString(blockType);
    g_hDatabase.Query(SQL_OnAllRulesOfTypeDeleted, query, pack);
}

public void SQL_OnAllRulesOfTypeDeleted(Database db, DBResultSet results, const char[] error, any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();

    int userid = pack.ReadCell();
    char blockType[MAX_BLOCK_TYPE_LENGTH];
    pack.ReadString(blockType, sizeof(blockType));
    delete pack;

    int client = GetClientOfUserId(userid);
    if (!IsValidReplyClient(client))
    {
        return;
    }

    if (results == null || error[0] != '\0')
    {
        LogError("[RBS BLOCK] Failed to delete all rules of type %s: %s", blockType, error);
        RbsBlockLogClient(client, "DATABASE_ERROR", "Failed to delete all rules of type=\"%s\": %s", blockType, error);
        RbsPrint(client, g_sDatabaseError[GetRbsLanguage(client)]);
        return;
    }

    if (results != null && results.AffectedRows > 0)
    {
        RbsBlockLogClient(client, "RULE_DELETE", "Removed all rules of type=\"%s\" affected_rows=%d.", blockType, results.AffectedRows);
        RbsPrint(client, g_sAllRulesRemoved[GetRbsLanguage(client)], blockType);
    }
    else
    {
        RbsBlockLogClient(client, "RULE_DELETE", "No rules found while removing all rules of type=\"%s\".", blockType);
        RbsPrint(client, g_sNoRulesOfType[GetRbsLanguage(client)], blockType);
    }

    RefreshCreatorCountdown(client, false);
}


void StartPingSampling()
{
    StopPingSampling();
    g_iPingSamplePosition = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        for (int position = 0; position < PING_SAMPLE_COUNT; position++)
        {
            g_iPlayerPingSamples[client][position] = 0;
            g_bPlayerPingSampleValid[client][position] = false;
        }
    }

    CollectPlayerPings();

    g_hPingSampleTimer = CreateTimer(
        PING_SAMPLE_INTERVAL,
        Timer_CollectPlayerPings,
        _,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);

    g_hPingKickTimer = CreateTimer(
        PING_KICK_INTERVAL,
        Timer_KickHighPingPlayers,
        _,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);

    RbsBlockLog(
        "PING",
        "Started ping sampling interval=%.0f seconds samples=%d kick_interval=%.0f seconds.",
        PING_SAMPLE_INTERVAL,
        PING_SAMPLE_COUNT,
        PING_KICK_INTERVAL);
}

void StopPingSampling()
{
    if (g_hPingSampleTimer != null)
    {
        delete g_hPingSampleTimer;
        g_hPingSampleTimer = null;
    }

    if (g_hPingKickTimer != null)
    {
        delete g_hPingKickTimer;
        g_hPingKickTimer = null;
    }
}

public Action Timer_CollectPlayerPings(Handle timer)
{
    if (timer != g_hPingSampleTimer)
    {
        return Plugin_Stop;
    }

    CollectPlayerPings();
    return Plugin_Continue;
}

public Action Timer_KickHighPingPlayers(Handle timer)
{
    if (timer != g_hPingKickTimer)
    {
        return Plugin_Stop;
    }

    RbsRule lowestPingRule;
    lowestPingRule = GetLowestPlayersPingRule();
    if (lowestPingRule.blockType[0] == '\0')
    {
        return Plugin_Continue;
    }

    int pingRuleValue = StringToInt(lowestPingRule.blockValue);
    ArrayList highPingPlayers = GetPlayersHighPing(pingRuleValue);
    int ruleOwnerClient = FindHumanClientBySteamId(lowestPingRule.ownerSteamId);

    for (int index = 0; index < highPingPlayers.Length; index++)
    {
        int client = highPingPlayers.Get(index);
        if (!IsValidReplyClient(client))
        {
            continue;
        }

        RbsBlockLogClient(
            client,
            "PING_BLOCK",
            "All %d ping samples exceeded owner_name=\"%N\" owner_steamid=\"%s\" ping_rule=%d; announcing and kicking player.",
            PING_SAMPLE_COUNT,
            ruleOwnerClient,
            lowestPingRule.ownerSteamId,
            pingRuleValue
        );

        AnnouncePingBlock(client, ruleOwnerClient, lowestPingRule.blockValue);
        KickClient(client, g_sKickPingMatch[GetRbsLanguage(client)], pingRuleValue);
    }

    delete highPingPlayers;
    return Plugin_Continue;
}

RbsRule GetLowestPlayersPingRule()
{
    RbsRule rule;

    if (!IsDatabaseUsableSilently())
    {
        return rule;
    }

    char steamIds[4096];
    steamIds[0] = '\0';
    int steamIdCount = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        char steamId[32];
        if (!GetClientSteam2Id(client, steamId, sizeof(steamId)))
        {
            continue;
        }

        char escapedSteamId[65];
        g_hDatabase.Escape(steamId, escapedSteamId, sizeof(escapedSteamId));

        char steamIdValue[80];
        FormatEx(
            steamIdValue,
            sizeof(steamIdValue),
            "%s'%s'",
            steamIdCount > 0 ? "," : "",
            escapedSteamId
        );

        StrCat(steamIds, sizeof(steamIds), steamIdValue);
        steamIdCount++;
    }

    if (steamIdCount == 0)
    {
        return rule;
    }

    char query[4608];
    FormatEx(
        query,
        sizeof(query),
        "SELECT `steamid`, `blocktype`, `blockvalue` FROM `%s` "
        ... "WHERE `blocktype` = 'ping' AND `steamid` IN (%s) "
        ... "ORDER BY CAST(`blockvalue` AS UNSIGNED) ASC LIMIT 1;",
        DATABASE_TABLE,
        steamIds
    );

    SQL_LockDatabase(g_hDatabase);
    DBResultSet results = SQL_Query(g_hDatabase, query);
    if (results == null)
    {
        char error[256];
        SQL_GetError(g_hDatabase, error, sizeof(error));
        SQL_UnlockDatabase(g_hDatabase);
        LogError("[RBS BLOCK] GetLowestPlayersPingRule failed: %s", error);
        RbsBlockLog("DATABASE_ERROR", "GetLowestPlayersPingRule failed: %s", error);
        return rule;
    }

    if (results.FetchRow())
    {
        results.FetchString(0, rule.ownerSteamId, sizeof(rule.ownerSteamId));
        results.FetchString(1, rule.blockType, sizeof(rule.blockType));
        results.FetchString(2, rule.blockValue, sizeof(rule.blockValue));
    }

    delete results;
    SQL_UnlockDatabase(g_hDatabase);
    return rule;
}

ArrayList GetPlayersHighPing(int pingRule)
{
    ArrayList highPingPlayers = new ArrayList();

    if (pingRule <= 0)
    {
        return highPingPlayers;
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsValidReplyClient(client) || !IsClientAuthorized(client))
        {
            continue;
        }

        bool allSamplesHigh = true;
        for (int position = 0; position < PING_SAMPLE_COUNT; position++)
        {
            if (!g_bPlayerPingSampleValid[client][position]
                || g_iPlayerPingSamples[client][position] <= pingRule)
            {
                allSamplesHigh = false;
                break;
            }
        }

        if (allSamplesHigh)
        {
            highPingPlayers.Push(client);
        }
    }

    return highPingPlayers;
}

void CollectPlayerPings()
{
    bool foundPlayer = false;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientConnected(client) || IsFakeClient(client))
        {
            continue;
        }

        foundPlayer = true;

        int ping = RBSPData_GetPing(client);
        g_iPlayerPingSamples[client][g_iPingSamplePosition] = ping;
        g_bPlayerPingSampleValid[client][g_iPingSamplePosition] = ping != RBS_PDATA_PING_UNAVAILABLE;
    }

    if (foundPlayer)
    {
        g_iPingSamplePosition++;
        if (g_iPingSamplePosition == PING_SAMPLE_COUNT)
        {
            g_iPingSamplePosition = 0;
        }
    }
}

void ResetClientRuntimeState(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    StopRuleCountdown(client);
    g_iRuleCountdownSeconds[client] = 0;
    g_bConnectionRuleCheckStarted[client] = false;
    for (int position = 0; position < PING_SAMPLE_COUNT; position++)
    {
        g_iPlayerPingSamples[client][position] = 0;
        g_bPlayerPingSampleValid[client][position] = false;
    }
}

RbsLanguage GetRbsLanguage(int client)
{
    if (client <= 0 || client > MaxClients || !IsClientInGame(client) || IsFakeClient(client))
    {
        return RbsLanguage_English;
    }

    int languageId = GetClientLanguage(client);
    if (languageId < 0 || languageId >= GetLanguageCount())
    {
        return RbsLanguage_English;
    }

    char languageCode[MAX_LANGUAGE_CODE_LENGTH];
    GetLanguageInfo(languageId, languageCode, sizeof(languageCode));

    if (StrEqual(languageCode, "bp", false)
        || StrContains(languageCode, "pt", false) == 0)
    {
        return RbsLanguage_Portuguese;
    }

    if (StrEqual(languageCode, "las", false)
        || StrContains(languageCode, "es", false) == 0)
    {
        return RbsLanguage_Spanish;
    }

    return RbsLanguage_English;
}

RbsRule RuleCheck(const char[] rulerSteamId, int defendantClient)
{
    RbsRule noRule;

    if (!IsDatabaseUsableSilently())
    {
        return noRule;
    }

    char defendantSteamId[32];
    if (!GetClientSteam2Id(defendantClient, defendantSteamId, sizeof(defendantSteamId)))
    {
        return noRule;
    }

    RbsRule exceptionRule;
    exceptionRule = RuleCheckException(rulerSteamId, defendantSteamId);
    if (exceptionRule.blockType[0] != '\0')
    {
        RbsBlockLog(
            "RULE_ALLOWLIST",
            "RuleCheck bypassed ruler=\"%s\" defendant=\"%s\" with exception value=\"%s\".",
            rulerSteamId,
            defendantSteamId,
            exceptionRule.blockValue
        );
        return noRule;
    }

    RbsRule steamIdRule;
    steamIdRule = RuleCheckSteamId(rulerSteamId, defendantSteamId);
    if (steamIdRule.blockType[0] != '\0')
    {
        return steamIdRule;
    }

    RbsRule langRule;
    langRule = RuleCheckLang(rulerSteamId, defendantSteamId, defendantClient);
    if (langRule.blockType[0] != '\0')
    {
        return langRule;
    }

    RbsRule pointsRule;
    pointsRule = RuleCheckPoints(rulerSteamId, defendantSteamId, defendantClient);
    if (pointsRule.blockType[0] != '\0')
    {
        return pointsRule;
    }

    RbsRule rankRule;
    rankRule = RuleCheckRank(rulerSteamId, defendantSteamId, defendantClient);
    if (rankRule.blockType[0] != '\0')
    {
        return rankRule;
    }

    RbsRule nonmemberRule;
    nonmemberRule = RuleCheckNonmember(rulerSteamId, defendantSteamId, defendantClient);
    return nonmemberRule;
}

RbsRule RuleCheckException(
    const char[] rulerSteamId,
    const char[] defendantSteamId)
{
    RbsRule rule;

    char escapedRuler[65];
    char escapedDefendant[65];
    g_hDatabase.Escape(rulerSteamId, escapedRuler, sizeof(escapedRuler));
    g_hDatabase.Escape(defendantSteamId, escapedDefendant, sizeof(escapedDefendant));

    char query[512];
    FormatEx(
        query,
        sizeof(query),
        "SELECT `steamid`, `blocktype`, `blockvalue` FROM `%s` "
        ... "WHERE `steamid` = '%s' AND `blocktype` = 'exception' "
        ... "AND `blockvalue` = '%s' LIMIT 1;",
        DATABASE_TABLE,
        escapedRuler,
        escapedDefendant
    );

    SQL_LockDatabase(g_hDatabase);
    DBResultSet results = SQL_Query(g_hDatabase, query);
    if (results == null)
    {
        char error[256];
        SQL_GetError(g_hDatabase, error, sizeof(error));
        SQL_UnlockDatabase(g_hDatabase);
        LogError("[RBS BLOCK] RuleCheckException failed: %s", error);
        RbsBlockLog(
            "DATABASE_ERROR",
            "RuleCheckException failed ruler=\"%s\" defendant=\"%s\": %s",
            rulerSteamId,
            defendantSteamId,
            error
        );
        return rule;
    }

    if (results.FetchRow())
    {
        results.FetchString(0, rule.ownerSteamId, sizeof(rule.ownerSteamId));
        results.FetchString(1, rule.blockType, sizeof(rule.blockType));
        results.FetchString(2, rule.blockValue, sizeof(rule.blockValue));
    }

    delete results;
    SQL_UnlockDatabase(g_hDatabase);
    return rule;
}

RbsRule RuleCheckSteamId(
    const char[] rulerSteamId,
    const char[] defendantSteamId)
{
    RbsRule rule;

    char escapedRuler[65];
    char escapedDefendant[65];
    g_hDatabase.Escape(rulerSteamId, escapedRuler, sizeof(escapedRuler));
    g_hDatabase.Escape(defendantSteamId, escapedDefendant, sizeof(escapedDefendant));

    char query[768];
    FormatEx(
        query,
        sizeof(query),
        "SELECT `steamid`, `blocktype`, `blockvalue` FROM `%s` "
        ... "WHERE `steamid` = '%s' AND `blocktype` = 'steamid' "
        ... "AND `blockvalue` = '%s' LIMIT 1;",
        DATABASE_TABLE,
        escapedRuler,
        escapedDefendant
    );

    SQL_LockDatabase(g_hDatabase);
    DBResultSet results = SQL_Query(g_hDatabase, query);
    if (results == null)
    {
        char error[256];
        SQL_GetError(g_hDatabase, error, sizeof(error));
        SQL_UnlockDatabase(g_hDatabase);
        LogError("[RBS BLOCK] RuleCheckSteamId failed: %s", error);
        RbsBlockLog(
            "DATABASE_ERROR",
            "RuleCheckSteamId failed ruler=\"%s\" defendant=\"%s\": %s",
            rulerSteamId,
            defendantSteamId,
            error
        );
        return rule;
    }

    if (results.FetchRow())
    {
        results.FetchString(0, rule.ownerSteamId, sizeof(rule.ownerSteamId));
        results.FetchString(1, rule.blockType, sizeof(rule.blockType));
        results.FetchString(2, rule.blockValue, sizeof(rule.blockValue));
    }

    delete results;
    SQL_UnlockDatabase(g_hDatabase);
    return rule;
}

RbsRule RuleCheckLang(
    const char[] rulerSteamId,
    const char[] defendantSteamId,
    int defendantClient)
{
    RbsRule rule;

    int languageId = GetClientLanguage(defendantClient);
    if (languageId < 0 || languageId >= GetLanguageCount())
    {
        return rule;
    }

    char languageCode[MAX_LANGUAGE_CODE_LENGTH];
    GetLanguageInfo(languageId, languageCode, sizeof(languageCode));
    if (languageCode[0] == '\0')
    {
        return rule;
    }

    char escapedRuler[65];
    char escapedLanguage[33];
    g_hDatabase.Escape(rulerSteamId, escapedRuler, sizeof(escapedRuler));
    g_hDatabase.Escape(languageCode, escapedLanguage, sizeof(escapedLanguage));

    char query[512];
    FormatEx(
        query,
        sizeof(query),
        "SELECT `steamid`, `blocktype`, `blockvalue` FROM `%s` "
        ... "WHERE `steamid` = '%s' AND `blocktype` = 'lang' "
        ... "AND `blockvalue` = '%s' LIMIT 1;",
        DATABASE_TABLE,
        escapedRuler,
        escapedLanguage
    );

    SQL_LockDatabase(g_hDatabase);
    DBResultSet results = SQL_Query(g_hDatabase, query);
    if (results == null)
    {
        char error[256];
        SQL_GetError(g_hDatabase, error, sizeof(error));
        SQL_UnlockDatabase(g_hDatabase);
        LogError("[RBS BLOCK] RuleCheckLang failed: %s", error);
        RbsBlockLog(
            "DATABASE_ERROR",
            "RuleCheckLang failed ruler=\"%s\" defendant=\"%s\" lang=\"%s\": %s",
            rulerSteamId,
            defendantSteamId,
            languageCode,
            error
        );
        return rule;
    }

    if (results.FetchRow())
    {
        results.FetchString(0, rule.ownerSteamId, sizeof(rule.ownerSteamId));
        results.FetchString(1, rule.blockType, sizeof(rule.blockType));
        results.FetchString(2, rule.blockValue, sizeof(rule.blockValue));
    }

    delete results;
    SQL_UnlockDatabase(g_hDatabase);
    return rule;
}

RbsRule RuleCheckPoints(
    const char[] rulerSteamId,
    const char[] defendantSteamId,
    int defendantClient)
{
    RbsRule rule;

    char escapedRuler[65];
    g_hDatabase.Escape(rulerSteamId, escapedRuler, sizeof(escapedRuler));

    char query[512];
    FormatEx(
        query,
        sizeof(query),
        "SELECT `blockvalue` FROM `%s` "
        ... "WHERE `steamid` = '%s' AND `blocktype` = 'points' LIMIT 1;",
        DATABASE_TABLE,
        escapedRuler
    );

    SQL_LockDatabase(g_hDatabase);
    DBResultSet results = SQL_Query(g_hDatabase, query);
    if (results == null)
    {
        char error[256];
        SQL_GetError(g_hDatabase, error, sizeof(error));
        SQL_UnlockDatabase(g_hDatabase);
        LogError("[RBS BLOCK] RuleCheckPoints failed to read the rule: %s", error);
        RbsBlockLog(
            "DATABASE_ERROR",
            "RuleCheckPoints failed to read rule ruler=\"%s\" defendant=\"%s\": %s",
            rulerSteamId,
            defendantSteamId,
            error
        );
        return rule;
    }

    if (!results.FetchRow())
    {
        delete results;
        SQL_UnlockDatabase(g_hDatabase);
        return rule;
    }

    char blockValue[MAX_BLOCK_VALUE_LENGTH];
    results.FetchString(0, blockValue, sizeof(blockValue));
    delete results;
    SQL_UnlockDatabase(g_hDatabase);

    int defendantPoints = RBSPData_GetPoints(defendantClient);

    if (defendantPoints < StringToInt(blockValue))
    {
        strcopy(rule.ownerSteamId, sizeof(rule.ownerSteamId), rulerSteamId);
        strcopy(rule.blockType, sizeof(rule.blockType), "points");
        strcopy(rule.blockValue, sizeof(rule.blockValue), blockValue);
    }

    return rule;
}

RbsRule RuleCheckRank(
    const char[] rulerSteamId,
    const char[] defendantSteamId,
    int defendantClient)
{
    RbsRule rule;

    char escapedRuler[65];
    g_hDatabase.Escape(rulerSteamId, escapedRuler, sizeof(escapedRuler));

    char query[512];
    FormatEx(
        query,
        sizeof(query),
        "SELECT `blockvalue` FROM `%s` "
        ... "WHERE `steamid` = '%s' AND `blocktype` = 'rank' LIMIT 1;",
        DATABASE_TABLE,
        escapedRuler
    );

    SQL_LockDatabase(g_hDatabase);
    DBResultSet results = SQL_Query(g_hDatabase, query);
    if (results == null)
    {
        char error[256];
        SQL_GetError(g_hDatabase, error, sizeof(error));
        SQL_UnlockDatabase(g_hDatabase);
        LogError("[RBS BLOCK] RuleCheckRank failed to read the rule: %s", error);
        RbsBlockLog(
            "DATABASE_ERROR",
            "RuleCheckRank failed to read rule ruler=\"%s\" defendant=\"%s\": %s",
            rulerSteamId,
            defendantSteamId,
            error
        );
        return rule;
    }

    if (!results.FetchRow())
    {
        delete results;
        SQL_UnlockDatabase(g_hDatabase);
        return rule;
    }

    char blockValue[MAX_BLOCK_VALUE_LENGTH];
    results.FetchString(0, blockValue, sizeof(blockValue));
    delete results;
    SQL_UnlockDatabase(g_hDatabase);

    int defendantRank = RBSPData_GetRank(defendantClient);

    if (defendantRank > StringToInt(blockValue))
    {
        strcopy(rule.ownerSteamId, sizeof(rule.ownerSteamId), rulerSteamId);
        strcopy(rule.blockType, sizeof(rule.blockType), "rank");
        strcopy(rule.blockValue, sizeof(rule.blockValue), blockValue);
    }

    return rule;
}

RbsRule RuleCheckNonmember(
    const char[] rulerSteamId,
    const char[] defendantSteamId,
    int defendantClient)
{
    RbsRule rule;

    char escapedRuler[65];
    g_hDatabase.Escape(rulerSteamId, escapedRuler, sizeof(escapedRuler));

    char query[512];
    FormatEx(
        query,
        sizeof(query),
        "SELECT 1 FROM `%s` "
        ... "WHERE `steamid` = '%s' AND `blocktype` = 'nonmember' "
        ... "AND `blockvalue` = 'true' LIMIT 1;",
        DATABASE_TABLE,
        escapedRuler
    );

    SQL_LockDatabase(g_hDatabase);
    DBResultSet results = SQL_Query(g_hDatabase, query);
    if (results == null)
    {
        char error[256];
        SQL_GetError(g_hDatabase, error, sizeof(error));
        SQL_UnlockDatabase(g_hDatabase);
        LogError("[RBS BLOCK] RuleCheckNonmember failed: %s", error);
        RbsBlockLog(
            "DATABASE_ERROR",
            "RuleCheckNonmember failed ruler=\"%s\" defendant=\"%s\": %s",
            rulerSteamId,
            defendantSteamId,
            error
        );
        return rule;
    }

    bool hasRule = results.FetchRow();
    delete results;
    SQL_UnlockDatabase(g_hDatabase);

    if (!hasRule)
    {
        return rule;
    }

    if (!RBSPData_IsMember(defendantClient))
    {
        strcopy(rule.ownerSteamId, sizeof(rule.ownerSteamId), rulerSteamId);
        strcopy(rule.blockType, sizeof(rule.blockType), "nonmember");
        strcopy(rule.blockValue, sizeof(rule.blockValue), "true");
    }

    return rule;
}

RbsRule RulerPingCheck(int client)
{
    RbsRule rule;

    if (!IsValidReplyClient(client) || !IsDatabaseUsableSilently())
    {
        return rule;
    }

    char rulerSteamId[32];
    if (!GetClientSteam2Id(client, rulerSteamId, sizeof(rulerSteamId)))
    {
        return rule;
    }

    char escapedRuler[65];
    g_hDatabase.Escape(rulerSteamId, escapedRuler, sizeof(escapedRuler));

    char query[512];
    FormatEx(
        query,
        sizeof(query),
        "SELECT `blockvalue` FROM `%s` "
        ... "WHERE `steamid` = '%s' AND `blocktype` = 'ping' LIMIT 1;",
        DATABASE_TABLE,
        escapedRuler
    );

    SQL_LockDatabase(g_hDatabase);
    DBResultSet results = SQL_Query(g_hDatabase, query);
    if (results == null)
    {
        char error[256];
        SQL_GetError(g_hDatabase, error, sizeof(error));
        SQL_UnlockDatabase(g_hDatabase);
        LogError("[RBS BLOCK] RulerPingCheck failed: %s", error);
        RbsBlockLogClient(client, "DATABASE_ERROR", "RulerPingCheck failed: %s", error);
        return rule;
    }

    if (!results.FetchRow())
    {
        delete results;
        SQL_UnlockDatabase(g_hDatabase);
        return rule;
    }

    char blockValue[MAX_BLOCK_VALUE_LENGTH];
    results.FetchString(0, blockValue, sizeof(blockValue));
    delete results;
    SQL_UnlockDatabase(g_hDatabase);

    ArrayList highPingPlayers = GetPlayersHighPing(StringToInt(blockValue));

    for (int index = 0; index < highPingPlayers.Length; index++)
    {
        int player = highPingPlayers.Get(index);
        if (player == client || !IsValidReplyClient(player))
        {
            continue;
        }

        char defendantSteamId[32];
        if (!GetClientSteam2Id(player, defendantSteamId, sizeof(defendantSteamId)))
        {
            continue;
        }

        RbsRule exceptionRule;
        exceptionRule = RuleCheckException(rulerSteamId, defendantSteamId);
        if (exceptionRule.blockType[0] != '\0')
        {
            continue;
        }

        strcopy(rule.ownerSteamId, sizeof(rule.ownerSteamId), rulerSteamId);
        strcopy(rule.blockType, sizeof(rule.blockType), "ping");
        strcopy(rule.blockValue, sizeof(rule.blockValue), blockValue);
        rule.matchedPlayer = player;

        delete highPingPlayers;
        return rule;
    }

    delete highPingPlayers;
    return rule;
}

RbsRule FindCurrentPlayerRuleMatch(int client)
{
    RbsRule noRule;

    if (!IsValidReplyClient(client) || !IsDatabaseUsableSilently())
    {
        return noRule;
    }

    char rulerSteamId[32];
    if (!GetClientSteam2Id(client, rulerSteamId, sizeof(rulerSteamId)))
    {
        return noRule;
    }

    for (int player = 1; player <= MaxClients; player++)
    {
        if (player == client)
        {
            continue;
        }

        char defendantSteamId[32];
        if (!GetClientSteam2Id(player, defendantSteamId, sizeof(defendantSteamId)))
        {
            continue;
        }

        RbsRule matchedRule;
        matchedRule = RuleCheck(rulerSteamId, player);
        if (matchedRule.blockType[0] != '\0')
        {
            matchedRule.matchedPlayer = player;
            return matchedRule;
        }
    }

    RbsRule pingRule;
    pingRule = RulerPingCheck(client);
    return pingRule;
}

void RefreshCreatorCountdown(int client, bool restartOnMatch)
{
    if (!IsValidReplyClient(client))
    {
        return;
    }

    RbsRule matchedRule;
    matchedRule = FindCurrentPlayerRuleMatch(client);

    if (matchedRule.blockType[0] == '\0')
    {
        bool hadCountdown = g_hRuleCountdownTimer[client] != null;
        StopRuleCountdown(client);

        if (hadCountdown)
        {
            PrintRuleCountdownCanceled(client);
            RbsBlockLogClient(client, "RULE_COUNTDOWN", "Countdown canceled because no current player matches the creator's current rules.");
        }

        return;
    }

    if (restartOnMatch || g_hRuleCountdownTimer[client] == null)
    {
        StartRuleCountdown(client);
    }

    int seconds = g_iRuleCountdownSeconds[client];
    if (seconds <= 0)
    {
        seconds = RULE_COUNTDOWN_SECONDS;
    }

    PrintRuleMatchCountdownWarning(
        client,
        matchedRule.blockType,
        matchedRule.blockValue,
        matchedRule.matchedPlayer,
        seconds
    );

    char matchedPlayerSteamId[32];
    GetClientSteam2Id(matchedRule.matchedPlayer, matchedPlayerSteamId, sizeof(matchedPlayerSteamId));

    RbsBlockLogClient(
        client,
        "RULE_COUNTDOWN",
        "Current rule matched player_name=\"%N\" player_steamid=\"%s\" owner_steamid=\"%s\" type=\"%s\" value=\"%s\" restart=%d remaining=%d.",
        matchedRule.matchedPlayer,
        matchedPlayerSteamId,
        matchedRule.ownerSteamId,
        matchedRule.blockType,
        matchedRule.blockValue,
        restartOnMatch,
        seconds
    );
}

void StartRuleCountdown(int client)
{
    if (!IsValidReplyClient(client))
    {
        return;
    }

    StopRuleCountdown(client);

    g_iRuleCountdownSeconds[client] = RULE_COUNTDOWN_SECONDS;
    PrintRuleCountdownHint(client, g_iRuleCountdownSeconds[client]);
    g_hRuleCountdownTimer[client] = CreateTimer(
        1.0,
        Timer_RuleCountdown,
        GetClientUserId(client),
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );

    RbsBlockLogClient(client, "RULE_COUNTDOWN", "Started/restarted %d-second rule countdown.", RULE_COUNTDOWN_SECONDS);
}

public Action Timer_RuleCountdown(Handle timer, any data)
{
    int client = GetClientOfUserId(data);
    if (!IsValidReplyClient(client)
        || client <= 0
        || client > MaxClients
        || g_hRuleCountdownTimer[client] != timer)
    {
        return Plugin_Stop;
    }

    g_iRuleCountdownSeconds[client]--;
    if (g_iRuleCountdownSeconds[client] > 0)
    {
        PrintRuleCountdownHint(client, g_iRuleCountdownSeconds[client]);
        return Plugin_Continue;
    }

    g_hRuleCountdownTimer[client] = null;
    g_iRuleCountdownSeconds[client] = 0;
    RbsBlockLogClient(client, "RULE_COUNTDOWN", "Countdown expired; applying the creator's current rules against connected players.");
    ApplyCreatorRulesAgainstCurrentPlayers(client);
    return Plugin_Stop;
}

void StopRuleCountdown(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    if (g_hRuleCountdownTimer[client] != null)
    {
        delete g_hRuleCountdownTimer[client];
        g_hRuleCountdownTimer[client] = null;
    }

    g_iRuleCountdownSeconds[client] = 0;
}

void ApplyCreatorRulesAgainstCurrentPlayers(int client)
{
    if (!IsValidReplyClient(client) || !IsDatabaseUsableSilently())
    {
        return;
    }

    RbsRule matchedRule;
    matchedRule = FindCurrentPlayerRuleMatch(client);
    if (matchedRule.blockType[0] == '\0')
    {
        RbsBlockLogClient(client, "RULE_APPLY", "No current player matched when the countdown expired.");
        return;
    }

    char defendantSteamId[32];
    GetClientSteam2Id(matchedRule.matchedPlayer, defendantSteamId, sizeof(defendantSteamId));

    RbsBlockLogClient(
        client,
        "RULE_APPLY",
        "Rule matched player_name=\"%N\" player_steamid=\"%s\" owner_steamid=\"%s\" type=\"%s\" value=\"%s\"; kicking rule creator.",
        matchedRule.matchedPlayer,
        defendantSteamId,
        matchedRule.ownerSteamId,
        matchedRule.blockType,
        matchedRule.blockValue
    );

    KickClient(
        client,
        g_sKickRuleMatch[GetRbsLanguage(client)],
        matchedRule.blockType,
        matchedRule.blockValue
    );
}


void StartConnectionRuleCheck(int client)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || IsFakeClient(client)
        || !IsClientAuthorized(client)
        || g_bConnectionRuleCheckStarted[client]
        || !IsDatabaseUsableSilently())
    {
        return;
    }

    char connectingSteamId[32];
    if (!GetClientSteam2Id(client, connectingSteamId, sizeof(connectingSteamId)))
    {
        return;
    }

    DeleteGhostRuleOwner(connectingSteamId, "owner reconnected");
    g_bConnectionRuleCheckStarted[client] = true;

    RbsRule ownMatchedRule;
    ownMatchedRule = FindCurrentPlayerRuleMatch(client);
    if (ownMatchedRule.blockType[0] != '\0')
    {
        char matchedPlayerSteamId[32];
        GetClientSteam2Id(ownMatchedRule.matchedPlayer, matchedPlayerSteamId, sizeof(matchedPlayerSteamId));

        RbsBlockLogClient(
            client,
            "CONNECT_BLOCK",
            "Connecting player's own rule matched current player_name=\"%N\" player_steamid=\"%s\" type=\"%s\" value=\"%s\"; announcing and kicking connecting player.",
            ownMatchedRule.matchedPlayer,
            matchedPlayerSteamId,
            ownMatchedRule.blockType,
            ownMatchedRule.blockValue
        );

        AnnounceOwnRuleConnectionBlock(
            client,
            connectingSteamId,
            ownMatchedRule.blockType,
            ownMatchedRule.blockValue
        );

        KickClient(
            client,
            g_sKickRuleMatch[GetRbsLanguage(client)],
            ownMatchedRule.blockType,
            ownMatchedRule.blockValue
        );
        return;
    }

    int rulerCount = 0;
    for (int player = 1; player <= MaxClients; player++)
    {
        if (player == client)
        {
            continue;
        }

        char rulerSteamId[32];
        if (!GetClientSteam2Id(player, rulerSteamId, sizeof(rulerSteamId)))
        {
            continue;
        }

        rulerCount++;

        RbsRule matchedRule;
        matchedRule = RuleCheck(rulerSteamId, client);
        if (matchedRule.blockType[0] == '\0')
        {
            continue;
        }

        RbsBlockLogClient(
            client,
            "CONNECT_BLOCK",
            "Connecting player matched owner_name=\"%N\" owner_steamid=\"%s\" type=\"%s\" value=\"%s\"; announcing and kicking connecting player.",
            player,
            matchedRule.ownerSteamId,
            matchedRule.blockType,
            matchedRule.blockValue
        );

        AnnounceConnectionBlock(
            client,
            player,
            matchedRule.ownerSteamId,
            matchedRule.blockType,
            matchedRule.blockValue
        );

        KickClient(
            client,
            g_sKickConnectionBlock[GetRbsLanguage(client)],
            matchedRule.ownerSteamId,
            matchedRule.blockType,
            matchedRule.blockValue
        );
        return;
    }

    int ghostRulerCount = 0;
    if (g_aGhostRuleOwnerSteamIds != null)
    {
        for (int index = 0; index < g_aGhostRuleOwnerSteamIds.Length; index++)
        {
            char ghostSteamId[32];
            char ghostName[MAX_NAME_LENGTH];
            g_aGhostRuleOwnerSteamIds.GetString(index, ghostSteamId, sizeof(ghostSteamId));
            g_aGhostRuleOwnerNames.GetString(index, ghostName, sizeof(ghostName));
            ghostRulerCount++;

            RbsRule matchedRule;
            matchedRule = RuleCheck(ghostSteamId, client);
            if (matchedRule.blockType[0] == '\0')
            {
                continue;
            }

            RbsBlockLogClient(
                client,
                "CONNECT_BLOCK",
                "Connecting player matched ghost owner_name=\"%s\" owner_steamid=\"%s\" type=\"%s\" value=\"%s\"; announcing and kicking connecting player.",
                ghostName,
                matchedRule.ownerSteamId,
                matchedRule.blockType,
                matchedRule.blockValue
            );

            AnnounceGhostConnectionBlock(
                client,
                ghostName,
                matchedRule.ownerSteamId,
                matchedRule.blockType,
                matchedRule.blockValue
            );

            KickClient(
                client,
                g_sKickConnectionBlock[GetRbsLanguage(client)],
                matchedRule.ownerSteamId,
                matchedRule.blockType,
                matchedRule.blockValue
            );
            return;
        }
    }

    RbsBlockLogClient(
        client,
        "CONNECT_CHECK",
        "No rule matched connecting steamid=\"%s\": own rules matched no current player, %d current rule owner(s) and %d ghost rule owner(s) did not match the joiner.",
        connectingSteamId,
        rulerCount,
        ghostRulerCount
    );
}

void AnnouncePingBlock(int blockedClient, int ruleOwnerClient, const char[] blockValue)
{
    int recipients = 0;

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (recipient == blockedClient || !IsValidReplyClient(recipient))
        {
            continue;
        }

        switch (GetRbsLanguage(recipient))
        {
            case RbsLanguage_Spanish:
            {
                CPrintToChatEx(
                    recipient,
                    blockedClient,
                    "%s Se bloqueó a {teamcolor}%N{default} de la partida.",
                    CHAT_PREFIX,
                    blockedClient
                );
                CPrintToChatEx(
                    recipient,
                    ruleOwnerClient,
                    "%s Regla: {teamcolor}%N{default} \x01ping \x05%s\x01",
                    CHAT_PREFIX,
                    ruleOwnerClient,
                    blockValue
                );
            }
            case RbsLanguage_Portuguese:
            {
                CPrintToChatEx(
                    recipient,
                    blockedClient,
                    "%s Bloqueou {teamcolor}%N{default} da partida.",
                    CHAT_PREFIX,
                    blockedClient
                );
                CPrintToChatEx(
                    recipient,
                    ruleOwnerClient,
                    "%s Regra: {teamcolor}%N{default} \x01ping \x05%s\x01",
                    CHAT_PREFIX,
                    ruleOwnerClient,
                    blockValue
                );
            }
            default:
            {
                CPrintToChatEx(
                    recipient,
                    blockedClient,
                    "%s Blocked {teamcolor}%N{default} from the game.",
                    CHAT_PREFIX,
                    blockedClient
                );
                CPrintToChatEx(
                    recipient,
                    ruleOwnerClient,
                    "%s Rule: {teamcolor}%N{default} \x01ping \x05%s\x01",
                    CHAT_PREFIX,
                    ruleOwnerClient,
                    blockValue
                );
            }
        }

        recipients++;
    }

    RbsBlockLogClient(
        blockedClient,
        "PING_BLOCK",
        "Announced ping block to %d current human player(s): owner_name=\"%N\" value=\"%s\".",
        recipients,
        ruleOwnerClient,
        blockValue
    );
}

void AnnounceOwnRuleConnectionBlock(
    int blockedClient,
    const char[] ruleOwnerSteamId,
    const char[] blockType,
    const char[] blockValue)
{
    int recipients = 0;

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (recipient == blockedClient || !IsValidReplyClient(recipient))
        {
            continue;
        }

        switch (GetRbsLanguage(recipient))
        {
            case RbsLanguage_Spanish:
            {
                CPrintToChatEx(
                    recipient,
                    blockedClient,
                    "%s Se impidió que {teamcolor}%N{default} entrara en la partida.",
                    CHAT_PREFIX,
                    blockedClient
                );
                CPrintToChatEx(
                    recipient,
                    blockedClient,
                    "%s Regla: {teamcolor}%N{default} \x01%s \x05%s\x01 coincide con un jugador en la partida",
                    CHAT_PREFIX,
                    blockedClient,
                    blockType,
                    blockValue
                );
            }
            case RbsLanguage_Portuguese:
            {
                CPrintToChatEx(
                    recipient,
                    blockedClient,
                    "%s Impediu que {teamcolor}%N{default} entrasse no jogo.",
                    CHAT_PREFIX,
                    blockedClient
                );
                CPrintToChatEx(
                    recipient,
                    blockedClient,
                    "%s Regra: {teamcolor}%N{default} \x01%s \x05%s\x01 corresponde a um jogador na partida",
                    CHAT_PREFIX,
                    blockedClient,
                    blockType,
                    blockValue
                );
            }
            default:
            {
                CPrintToChatEx(
                    recipient,
                    blockedClient,
                    "%s Blocked {teamcolor}%N{default} from joining the game.",
                    CHAT_PREFIX,
                    blockedClient
                );
                CPrintToChatEx(
                    recipient,
                    blockedClient,
                    "%s Rule: {teamcolor}%N{default} \x01%s \x05%s\x01 matches player ingame",
                    CHAT_PREFIX,
                    blockedClient,
                    blockType,
                    blockValue
                );
            }
        }

        recipients++;
    }

    RbsBlockLogClient(
        blockedClient,
        "CONNECT_BLOCK",
        "Announced own-rule connection block to %d current human player(s): owner_steamid=\"%s\" type=\"%s\" value=\"%s\".",
        recipients,
        ruleOwnerSteamId,
        blockType,
        blockValue
    );
}

void AnnounceGhostConnectionBlock(
    int blockedClient,
    const char[] ruleOwnerName,
    const char[] ruleOwnerSteamId,
    const char[] blockType,
    const char[] blockValue)
{
    int recipients = 0;

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (recipient == blockedClient || !IsValidReplyClient(recipient))
        {
            continue;
        }

        switch (GetRbsLanguage(recipient))
        {
            case RbsLanguage_Spanish:
            {
                CPrintToChatEx(
                    recipient,
                    blockedClient,
                    "%s Se impidió que {teamcolor}%N{default} entrara en la partida.",
                    CHAT_PREFIX,
                    blockedClient
                );
                CPrintToChat(
                    recipient,
                    "%s Regla: \x05%s\x01 \x01%s \x05%s\x01",
                    CHAT_PREFIX,
                    ruleOwnerName,
                    blockType,
                    blockValue
                );
            }
            case RbsLanguage_Portuguese:
            {
                CPrintToChatEx(
                    recipient,
                    blockedClient,
                    "%s Impediu que {teamcolor}%N{default} entrasse no jogo.",
                    CHAT_PREFIX,
                    blockedClient
                );
                CPrintToChat(
                    recipient,
                    "%s Regra: \x05%s\x01 \x01%s \x05%s\x01",
                    CHAT_PREFIX,
                    ruleOwnerName,
                    blockType,
                    blockValue
                );
            }
            default:
            {
                CPrintToChatEx(
                    recipient,
                    blockedClient,
                    "%s Blocked {teamcolor}%N{default} from joining the game.",
                    CHAT_PREFIX,
                    blockedClient
                );
                CPrintToChat(
                    recipient,
                    "%s Rule: \x05%s\x01 \x01%s \x05%s\x01",
                    CHAT_PREFIX,
                    ruleOwnerName,
                    blockType,
                    blockValue
                );
            }
        }

        recipients++;
    }

    RbsBlockLogClient(
        blockedClient,
        "CONNECT_BLOCK",
        "Announced ghost-owner connection block to %d current human player(s): owner_name=\"%s\" owner_steamid=\"%s\" type=\"%s\" value=\"%s\".",
        recipients,
        ruleOwnerName,
        ruleOwnerSteamId,
        blockType,
        blockValue
    );
}

void AnnounceConnectionBlock(
    int blockedClient,
    int ruleOwnerClient,
    const char[] ruleOwnerSteamId,
    const char[] blockType,
    const char[] blockValue)
{
    int recipients = 0;

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (recipient == blockedClient || !IsValidReplyClient(recipient))
        {
            continue;
        }

        switch (GetRbsLanguage(recipient))
        {
            case RbsLanguage_Spanish:
            {
                CPrintToChatEx(
                    recipient,
                    blockedClient,
                    "%s Se impidió que {teamcolor}%N{default} entrara en la partida.",
                    CHAT_PREFIX,
                    blockedClient
                );
                CPrintToChatEx(
                    recipient,
                    ruleOwnerClient,
                    "%s Regla: {teamcolor}%N{default} \x05%s %s\x01",
                    CHAT_PREFIX,
                    ruleOwnerClient,
                    blockType,
                    blockValue
                );
            }
            case RbsLanguage_Portuguese:
            {
                CPrintToChatEx(
                    recipient,
                    blockedClient,
                    "%s Impediu que {teamcolor}%N{default} entrasse no jogo.",
                    CHAT_PREFIX,
                    blockedClient
                );
                CPrintToChatEx(
                    recipient,
                    ruleOwnerClient,
                    "%s Regra: {teamcolor}%N{default} \x05%s %s\x01",
                    CHAT_PREFIX,
                    ruleOwnerClient,
                    blockType,
                    blockValue
                );
            }
            default:
            {
                CPrintToChatEx(
                    recipient,
                    blockedClient,
                    "%s Blocked {teamcolor}%N{default} from joining the game.",
                    CHAT_PREFIX,
                    blockedClient
                );
                CPrintToChatEx(
                    recipient,
                    ruleOwnerClient,
                    "%s Rule: {teamcolor}%N{default} \x05%s %s\x01",
                    CHAT_PREFIX,
                    ruleOwnerClient,
                    blockType,
                    blockValue
                );
            }
        }

        recipients++;
    }

    RbsBlockLogClient(
        blockedClient,
        "CONNECT_BLOCK",
        "Announced connection block to %d current human player(s): owner_name=\"%N\" owner_steamid=\"%s\" type=\"%s\" value=\"%s\".",
        recipients,
        ruleOwnerClient,
        ruleOwnerSteamId,
        blockType,
        blockValue
    );
}

bool IsDatabaseUsableSilently()
{
    return g_bDatabaseReady && g_bTableReady && g_hDatabase != null;
}

void PrintRuleMatchCountdownWarning(
    int client,
    const char[] blockType,
    const char[] blockValue,
    int matchedPlayer,
    int seconds)
{
    bool noValueCommand = StrEqual(blockType, "nonmember")
        || StrEqual(blockType, "rank")
        || StrEqual(blockType, "points")
        || StrEqual(blockType, "ping");

    switch (GetRbsLanguage(client))
    {
        case RbsLanguage_Spanish:
        {
            CPrintToChatEx(
                client,
                matchedPlayer,
                "%s La regla \x05%s %s\x01 coincide con el jugador actual {teamcolor}%N{default}.",
                CHAT_PREFIX,
                blockType,
                blockValue,
                matchedPlayer
            );
            CPrintToChat(client, "%s Serás expulsado de esta partida en \x05%d segundos\x01.", CHAT_PREFIX, seconds);
            if (noValueCommand)
            {
                CPrintToChat(client, "%s Para detener la cuenta regresiva, escribe \x05!unblock %s\x01.", CHAT_PREFIX, blockType);
            }
            else
            {
                CPrintToChat(client, "%s Para detener la cuenta regresiva, escribe \x05!unblock %s %s\x01.", CHAT_PREFIX, blockType, blockValue);
            }
        }
        case RbsLanguage_Portuguese:
        {
            CPrintToChatEx(
                client,
                matchedPlayer,
                "%s A regra \x05%s %s\x01 corresponde ao jogador atual {teamcolor}%N{default}.",
                CHAT_PREFIX,
                blockType,
                blockValue,
                matchedPlayer
            );
            CPrintToChat(client, "%s Você será expulso desta partida em \x05%d segundos\x01.", CHAT_PREFIX, seconds);
            if (noValueCommand)
            {
                CPrintToChat(client, "%s Para interromper a contagem, digite \x05!unblock %s\x01.", CHAT_PREFIX, blockType);
            }
            else
            {
                CPrintToChat(client, "%s Para interromper a contagem, digite \x05!unblock %s %s\x01.", CHAT_PREFIX, blockType, blockValue);
            }
        }
        default:
        {
            CPrintToChatEx(
                client,
                matchedPlayer,
                "%s Rule \x05%s %s\x01 matches current player {teamcolor}%N{default}.",
                CHAT_PREFIX,
                blockType,
                blockValue,
                matchedPlayer
            );
            CPrintToChat(client, "%s You will be kicked from this game in \x05%d seconds\x01.", CHAT_PREFIX, seconds);
            if (noValueCommand)
            {
                CPrintToChat(client, "%s To stop the countdown, type \x05!unblock %s\x01.", CHAT_PREFIX, blockType);
            }
            else
            {
                CPrintToChat(client, "%s To stop the countdown, type \x05!unblock %s %s\x01.", CHAT_PREFIX, blockType, blockValue);
            }
        }
    }
}

void PrintRuleCountdownCanceled(int client)
{
    switch (GetRbsLanguage(client))
    {
        case RbsLanguage_Spanish:
        {
            CPrintToChat(client, "%s Ningún jugador actual coincide con tus reglas. \x05Cuenta regresiva cancelada\x01.", CHAT_PREFIX);
        }
        case RbsLanguage_Portuguese:
        {
            CPrintToChat(client, "%s Nenhum jogador atual corresponde às suas regras. \x05Contagem cancelada\x01.", CHAT_PREFIX);
        }
        default:
        {
            CPrintToChat(client, "%s No current player matches your rules. \x05Countdown canceled\x01.", CHAT_PREFIX);
        }
    }
}

void PrintRuleCountdownHint(int client, int seconds)
{
    switch (GetRbsLanguage(client))
    {
        case RbsLanguage_Spanish:
        {
            PrintHintText(client, "Aplicando bloqueo %d...", seconds);
        }
        case RbsLanguage_Portuguese:
        {
            PrintHintText(client, "Aplicando bloqueio %d...", seconds);
        }
        default:
        {
            PrintHintText(client, "Applying Block %d...", seconds);
        }
    }
}

void ListOwnRules(int client)
{
    RbsBlockLogClient(client, "LIST", "Requested own block rules.");

    char ownerSteamId[32];
    if (!GetClientSteam2Id(client, ownerSteamId, sizeof(ownerSteamId)))
    {
        RbsPrint(client, g_sAuthUnavailable[GetRbsLanguage(client)]);
        return;
    }

    ArrayList steamIds = new ArrayList(ByteCountToCells(32));
    steamIds.PushString(ownerSteamId);

    ListGroupRules(client, steamIds);
    delete steamIds;
}

void ListSteamIdRules(int client, const char[] targetSteamId)
{
    RbsBlockLogClient(client, "LIST", "Requested block rules for steamid=\"%s\".", targetSteamId);

    ArrayList steamIds = new ArrayList(ByteCountToCells(32));
    steamIds.PushString(targetSteamId);

    ListGroupRules(client, steamIds);
    delete steamIds;
}

void ListCurrentPlayersRules(int client)
{
    RbsBlockLogClient(client, "LIST", "Requested block rules for all current players.");

    ArrayList steamIds = new ArrayList(ByteCountToCells(32));

    for (int player = 1; player <= MaxClients; player++)
    {
        char steamId[32];
        if (GetClientSteam2Id(player, steamId, sizeof(steamId)))
        {
            steamIds.PushString(steamId);
        }
    }

    if (steamIds.Length == 0)
    {
        RbsPrint(client, g_sNoCurrentRules[GetRbsLanguage(client)]);
        delete steamIds;
        return;
    }

    ListGroupRules(client, steamIds);
    delete steamIds;
}

ArrayList ListPlayerRules(const char[] steamId)
{
    if (!IsDatabaseUsableSilently())
    {
        return null;
    }

    ArrayList rules = new ArrayList(ByteCountToCells(MAX_BLOCK_VALUE_LENGTH));

    SQL_LockDatabase(g_hDatabase);

    char escapedSteamId[65];
    g_hDatabase.Escape(steamId, escapedSteamId, sizeof(escapedSteamId));

    char query[1024];
    FormatEx(
        query,
        sizeof(query),
        "SELECT `blocktype`, `blockvalue` FROM `%s` "
        ... "WHERE `steamid` = '%s' "
        ... "ORDER BY CASE `blocktype` "
        ... "WHEN 'ping' THEN 1 "
        ... "WHEN 'lang' THEN 2 "
        ... "WHEN 'nonmember' THEN 3 "
        ... "WHEN 'rank' THEN 4 "
        ... "WHEN 'points' THEN 5 "
        ... "WHEN 'exception' THEN 6 "
        ... "WHEN 'steamid' THEN 7 "
        ... "ELSE 8 END, `blockvalue` ASC;",
        DATABASE_TABLE,
        escapedSteamId
    );

    DBResultSet results = SQL_Query(g_hDatabase, query);
    if (results == null)
    {
        char error[256];
        SQL_GetError(g_hDatabase, error, sizeof(error));
        SQL_UnlockDatabase(g_hDatabase);

        LogError("[RBS BLOCK] ListPlayerRules failed for SteamID %s: %s", steamId, error);
        RbsBlockLog(
            "DATABASE_ERROR",
            "ListPlayerRules failed steamid=\"%s\": %s",
            steamId,
            error
        );

        delete rules;
        return null;
    }

    while (results.FetchRow())
    {
        char blockType[MAX_BLOCK_TYPE_LENGTH];
        char blockValue[MAX_BLOCK_VALUE_LENGTH];
        results.FetchString(0, blockType, sizeof(blockType));
        results.FetchString(1, blockValue, sizeof(blockValue));

        rules.PushString(blockType);
        rules.PushString(blockValue);
    }

    delete results;
    SQL_UnlockDatabase(g_hDatabase);

    return rules;
}

void ListGroupRules(int client, ArrayList steamIds)
{
    CPrintToChat(client, "%s", RULE_LIST_HEADER);
    CPrintToChat(client, "%s", RULE_LIST_SEPARATOR);

    int printedLines = 2;

    for (int index = 0; index < steamIds.Length; index++)
    {
        char steamId[32];
        steamIds.GetString(index, steamId, sizeof(steamId));

        ArrayList playerLines = ListPlayerRules(steamId);
        if (playerLines == null)
        {
            RbsPrint(client, g_sDatabaseError[GetRbsLanguage(client)]);
            return;
        }

        int ownerClient = FindHumanClientBySteamId(steamId);

        if (playerLines.Length == 0)
        {
            if (ownerClient > 0)
            {
                CPrintToChatEx(
                    client,
                    ownerClient,
                    "{teamcolor}%N {default}No rules found.",
                    ownerClient
                );
            }
            else
            {
                CPrintToChat(client, "%s No rules found.", steamId);
            }

            printedLines++;
        }

        for (int ruleIndex = 0; ruleIndex < playerLines.Length; ruleIndex += 2)
        {
            char blockType[MAX_BLOCK_TYPE_LENGTH];
            char blockValue[MAX_BLOCK_VALUE_LENGTH];
            playerLines.GetString(ruleIndex, blockType, sizeof(blockType));
            playerLines.GetString(ruleIndex + 1, blockValue, sizeof(blockValue));

            if (ownerClient > 0)
            {
                CPrintToChatEx(
                    client,
                    ownerClient,
                    "{teamcolor}%N {default}%s \x05%s\x01",
                    ownerClient,
                    blockType,
                    blockValue
                );
            }
            else
            {
                CPrintToChat(
                    client,
                    "%s %s \x05%s\x01",
                    steamId,
                    blockType,
                    blockValue
                );
            }

            printedLines++;
        }

        delete playerLines;
    }

    CPrintToChat(client, "%s", RULE_LIST_SEPARATOR);
    printedLines++;

    RbsBlockLogClient(
        client,
        "LIST",
        "Printed grouped rules owners=%d lines=%d.",
        steamIds.Length,
        printedLines
    );
}

void PrintRuleCreated(int client, const char[] blockType, const char[] blockValue)
{
    RbsPrint(client, g_sRuleCreated[GetRbsLanguage(client)], blockType, blockValue);
}

void SanitizeLogText(char[] text, int maxlen)
{
    ReplaceString(text, maxlen, "\r", " ");
    ReplaceString(text, maxlen, "\n", " ");
}

void RbsBlockLog(const char[] category, const char[] format, any ...)
{
    if (g_sRbsBlockLogPath[0] == '\0')
    {
        BuildPath(Path_SM, g_sRbsBlockLogPath, sizeof(g_sRbsBlockLogPath), RBS_BLOCK_LOG_FILE);
    }

    char message[MAX_LOG_MESSAGE];
    VFormat(message, sizeof(message), format, 3);
    SanitizeLogText(message, sizeof(message));
    LogToFileEx(g_sRbsBlockLogPath, "[%s] %s", category, message);
}

void RbsBlockLogClient(int client, const char[] category, const char[] format, any ...)
{
    char action[MAX_LOG_MESSAGE];
    VFormat(action, sizeof(action), format, 4);
    SanitizeLogText(action, sizeof(action));

    char playerName[MAX_NAME_LENGTH];
    char steamId[32];
    playerName[0] = '\0';
    steamId[0] = '\0';

    if (client > 0 && client <= MaxClients && IsClientConnected(client))
    {
        GetClientName(client, playerName, sizeof(playerName));
        GetClientAuthId(client, AuthId_Steam2, steamId, sizeof(steamId), false);
    }

    if (playerName[0] == '\0')
    {
        strcopy(playerName, sizeof(playerName), "unknown");
    }

    if (steamId[0] == '\0')
    {
        strcopy(steamId, sizeof(steamId), "unavailable");
    }

    SanitizeLogText(playerName, sizeof(playerName));
    RbsBlockLog(
        category,
        "client=\"%s\" userid=%d steamid=\"%s\" %s",
        playerName,
        client > 0 && client <= MaxClients ? GetClientUserId(client) : 0,
        steamId,
        action
    );
}

void RbsPrint(int client, const char[] format, any ...)
{
    char message[256];
    VFormat(message, sizeof(message), format, 3);
    CPrintToChat(client, "%s %s", CHAT_PREFIX, message);
}

void InvalidRule(int client)
{
    char command[64];
    char arguments[512];
    GetCmdArg(0, command, sizeof(command));
    GetCmdArgString(arguments, sizeof(arguments));
    TrimString(arguments);

    RbsBlockLogClient(
        client,
        "INVALID_RULE",
        "command=\"%s\" arguments=\"%s\".",
        command,
        arguments
    );

    RbsPrint(client, g_sInvalidRule[GetRbsLanguage(client)]);
}

bool IsValidReplyClient(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

bool GetRuleValue(char[] value, int maxlen)
{
    char arguments[256];
    GetCmdArgString(arguments, sizeof(arguments));
    TrimString(arguments);

    int valueStart = FindCharInString(arguments, ' ');
    if (valueStart == -1)
    {
        return false;
    }

    strcopy(value, maxlen, arguments[valueStart + 1]);
    TrimString(value);
    return value[0] != '\0';
}

bool IsSteamId(const char[] steamId)
{
    return steamId[0] == 'S'
        && steamId[1] == 'T'
        && steamId[2] == 'E'
        && steamId[3] == 'A'
        && steamId[4] == 'M'
        && steamId[5] == '_';
}

bool IsOwnSteamId(int client, const char[] steamId)
{
    char clientSteamId[32];
    return GetClientSteam2Id(client, clientSteamId, sizeof(clientSteamId))
        && StrEqual(clientSteamId, steamId);
}

void NormalizeLowercase(char[] value)
{
    int length = strlen(value);
    for (int index = 0; index < length; index++)
    {
        if (value[index] >= 'A' && value[index] <= 'Z')
        {
            value[index] += 'a' - 'A';
        }
    }
}

bool IsNumber(const char[] value)
{
    if (value[0] == '\0')
    {
        return false;
    }

    for (int index = 0; value[index] != '\0'; index++)
    {
        if (value[index] < '0' || value[index] > '9')
        {
            return false;
        }
    }

    return true;
}

int FindHumanClientBySteamId(const char[] steamId)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        char currentSteamId[32];
        if (!GetClientSteam2Id(client, currentSteamId, sizeof(currentSteamId)))
        {
            continue;
        }

        if (StrEqual(currentSteamId, steamId, false))
        {
            return client;
        }
    }

    return 0;
}

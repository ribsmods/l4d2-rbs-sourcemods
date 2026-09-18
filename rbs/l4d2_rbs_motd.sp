#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS MOTD - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. Use l4d2_rbs_pdata as the authoritative source for player membership.
 * 6. Write plugin activity to logs/l4d2_rbs_motd.log.
 * 7. Keep player-facing text localized in English, Spanish and Portuguese.
 * 8. Read each client's current SourceMod language whenever a message needs it.
 * 9. Keep the L4D chat color formatting established by l4d2_rbs_announce.
 * 10. This plugin only owns MOTD display, join-group warnings and the situations that trigger them.
 * 11. Do not build or broadcast player rosters here; l4d2_rbs_announce owns roster announcements.
 * 12. Do not register sm_groupcheck here; l4d2_rbs_pdata owns manual group validation.
 * 13. MOTD situations only call RBSPData_IsMember.
 * 14. Do not connect to databases or SteamWorks; all shared player data belongs to l4d2_rbs_pdata.
 * 15. Do not expose natives or register a shared library.
 */

// Version 1.19 - Deduplicate repeated direct-Boomer vomit callbacks so one spray opens the MOTD and plays the cat laugh only once.
// Version 1.18 - Make every automatic MOTD trigger play the cat laugh, keep only Charger carry, and ignore Boomer explosion bile.
// Version 1.17 - Trigger the MOTD and cat laugh when a Survivor is covered in Boomer bile via Left 4 DHooks.
// Version 1.16 - Keep the cat laugh FastDL-only, force it into the downloadables table, and play it client-side.
// Version 1.15 - Download the cat laugh from FastDL only and play the downloaded MP3 client-side.
// Version 1.14 - Move the custom cat laugh into the dedicated sound/rbs/ namespace.
// Version 1.13 - Add localized in-chat sound debug messages to !motdtest.
// Version 1.12 - Configure the shared RBS FastDL URL and allow client downloads from the plugin.
// Version 1.11 - Add client-side cat-laugh download/playback for Special Infected victims and !motdtest.
// Version 1.10 - Move the saferoom membership roster to l4d2_rbs_announce and keep MOTD display-only.
// Version 1.09 - Remove all shared player-data ownership and depend exclusively on l4d2_rbs_pdata.
// Version 1.08 - Move sm_groupcheck ownership and manual group validation to l4d2_rbs_pdata.
// Version 1.07 - Restored per-round saferoom exit detection using movement outside the checkpoint.
// Version 1.06 - Replaced the member status label with pdata points in saferoom roster rows.
// Version 1.05 - Fixed new-declaration syntax for the roster sorting array parameter.
// Version 1.04 - Put non-members on one roster line and corrected conditional phrase order.
// Version 1.03 - Reworked the saferoom output into an announce-style membership roster.
// Version 1.02 - Moved shared membership-table ownership to l4d2_rbs_pdata.
// Version 1.01 - Added the localized saferoom group roster, group validation and MOTD opening.
// Version 1.00 - Split MOTD behavior from the old group-check provider.

#include <sourcemod>
#include <sdktools>
#include <left4dhooks>
#include <multicolors>
#include <l4d2_rbs_pdata>

#define PLUGIN_VERSION "1.19"

#define GROUP_HINT_INTERVAL 180.0
#define AFK_MOTD_RETRY_INTERVAL 0.10
#define AFK_MOTD_RETRY_WINDOW 5.0
#define BOOMER_MOTD_DEDUPE_WINDOW 2.0

#define MAX_LOG_MESSAGE 1024

#define RBS_MOTD_LOG_FILE "logs/l4d2_rbs_motd.log"
#define GROUP_URL "https://steamcommunity.com/groups/ribserver"
#define FASTDL_URL "http://rbs.dpdns.org/l4d2"
#define CAT_SOUND_DOWNLOAD "sound/rbs/rbs-cat-laugh.mp3"
#define CAT_SOUND_PLAY "rbs/rbs-cat-laugh.mp3"


enum MotdLanguage
{
    Language_English = 0,
    Language_Portuguese,
    Language_Spanish,
    Language_Count
};

public Plugin myinfo =
{
    name = "l4d2_rbs_motd",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

char g_sRbsMotdLogPath[PLATFORM_MAX_PATH];

Handle g_hGroupHintTimer[MAXPLAYERS + 1];
float g_fNextBoomerMotdAllowed[MAXPLAYERS + 1];

bool g_bSaferoomExitSignaled = false;
bool g_bLeftSafeAreaOccurred = false;

char g_sJoinChatLine1[Language_Count][192] =
{
    "\x05[RBS MOTD]\x01 Join the Steam group for \x03rank, voting and friendly-fire protection\x01!",
    "\x05[RBS MOTD]\x01 Entre no grupo Steam para ter \x03rank, votação e proteção contra fogo amigo\x01!",
    "\x05[RBS MOTD]\x01 Entra al grupo de Steam para obtener \x03rango, votación y protección contra fuego amigo\x01!"
};

char g_sJoinChatLine2[Language_Count][160] =
{
    "\x05[RBS MOTD]\x01 Join here: \x04%s\x01",
    "\x05[RBS MOTD]\x01 Entre aqui: \x04%s\x01",
    "\x05[RBS MOTD]\x01 Entra aquí: \x04%s\x01"
};

char g_sJoinChatLine3[Language_Count][192] =
{
    "\x05[RBS MOTD]\x01 After joining, use \x04!groupcheck\x01 to validate your status.",
    "\x05[RBS MOTD]\x01 Depois de entrar, use \x04!groupcheck\x01 para validar seu status.",
    "\x05[RBS MOTD]\x01 Después de entrar, usa \x04!groupcheck\x01 para validar tu estado."
};

char g_sJoinHint[Language_Count][192] =
{
    "Press H to reopen the group page.\nJoin for rank, voting and friendly-fire protection.",
    "Pressione H para reabrir a página do grupo.\nEntre para ter rank, votação e proteção contra fogo amigo.",
    "Pulsa H para reabrir la página del grupo.\nEntra para obtener rango, votación y protección contra fuego amigo."
};

char g_sMotdTestSoundSending[Language_Count][192] =
{
    "\x05[RBS MOTD]\x01 TEST: Sending cat laugh: \x04%s\x01",
    "\x05[RBS MOTD]\x01 TESTE: Enviando risada do gato: \x04%s\x01",
    "\x05[RBS MOTD]\x01 PRUEBA: Enviando risa del gato: \x04%s\x01"
};

char g_sMotdTestSoundSent[Language_Count][160] =
{
    "\x05[RBS MOTD]\x01 TEST: Client \x04play\x01 command sent.",
    "\x05[RBS MOTD]\x01 TESTE: Comando \x04play\x01 enviado ao cliente.",
    "\x05[RBS MOTD]\x01 PRUEBA: Comando \x04play\x01 enviado al cliente."
};



public void OnPluginStart()
{
    EngineVersion game = GetEngineVersion();
    if (game != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    BuildPath(Path_SM, g_sRbsMotdLogPath, sizeof(g_sRbsMotdLogPath), RBS_MOTD_LOG_FILE);

    ConfigureFastDl();

    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("player_left_start_area", Event_PlayerLeftStartArea, EventHookMode_PostNoCopy);
    HookEvent("door_open", Event_DoorOpen, EventHookMode_Post);

    HookEvent("player_bot_replace", Event_PlayerBotReplace, EventHookMode_Post);
    HookEvent("lunge_pounce", Event_SpecialVictim, EventHookMode_Post);
    HookEvent("tongue_grab", Event_SpecialVictim, EventHookMode_Post);
    HookEvent("jockey_ride", Event_SpecialVictim, EventHookMode_Post);
    HookEvent("charger_carry_start", Event_SpecialVictim, EventHookMode_Post);

    RegConsoleCmd("sm_motdtest", Command_MotdTest, "Test the RBS MOTD and cat laugh for yourself.");

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientState(client);
    }

    ResetSaferoomRoundState();
    RbsMotdLog("PLUGIN", "l4d2_rbs_motd version %s loaded.", PLUGIN_VERSION);
}

public void OnConfigsExecuted()
{
    // Re-apply after server.cfg and other configuration files have run.
    ConfigureFastDl();
}

public void OnPluginEnd()
{
    RbsMotdLog("PLUGIN", "l4d2_rbs_motd version %s unloaded.", PLUGIN_VERSION);

    for (int client = 1; client <= MaxClients; client++)
    {
        StopGroupHintTimer(client);
    }

}

void ConfigureFastDl()
{
    ConVar downloadUrl = FindConVar("sv_downloadurl");
    if (downloadUrl == null)
    {
        RbsMotdLog("SOUND", "Could not find sv_downloadurl; FastDL was not configured.");
    }
    else
    {
        downloadUrl.SetString(FASTDL_URL);
    }

    ConVar allowDownload = FindConVar("sv_allowdownload");
    if (allowDownload == null)
    {
        RbsMotdLog("SOUND", "Could not find sv_allowdownload; client downloads were not enabled.");
    }
    else
    {
        allowDownload.SetBool(true);
    }

    RbsMotdLog("SOUND", "FastDL configured: sv_downloadurl=\"%s\" sv_allowdownload=1.", FASTDL_URL);
}

public void OnMapStart()
{
    ResetSaferoomRoundState();

    for (int client = 1; client <= MaxClients; client++)
    {
        g_fNextBoomerMotdAllowed[client] = 0.0;
    }

    // FastDL-only file: intentionally do NOT check FileExists() and do NOT precache it.
    // AddFileToDownloadsTable() places the relative path in the Source downloadables
    // string table. The client then fetches it from sv_downloadurl. Playback is done
    // client-side with the "play" command, so the game server does not need the MP3.
    AddFileToDownloadsTable(CAT_SOUND_DOWNLOAD);
    RbsMotdLog(
        "SOUND",
        "Registered FastDL-only client download path \"%s\" (base=\"%s\").",
        CAT_SOUND_DOWNLOAD,
        FASTDL_URL
    );
}

public void OnMapEnd()
{
    ResetSaferoomRoundState();

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientState(client);
    }
}

public Action Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ResetSaferoomRoundState();
    RbsMotdLog("SAFEROOM", "MOTD saferoom trigger state reset.");
    return Plugin_Continue;
}

public Action Event_PlayerLeftStartArea(Event event, const char[] name, bool dontBroadcast)
{
    g_bSaferoomExitSignaled = true;
    RbsMotdLog(
        "SAFEROOM",
        "player_left_start_area fired; waiting for active survivor movement outside the checkpoint."
    );
    return Plugin_Continue;
}

public Action Event_DoorOpen(Event event, const char[] name, bool dontBroadcast)
{
    if (!event.GetBool("checkpoint") || !event.GetBool("closed"))
    {
        return Plugin_Continue;
    }

    g_bSaferoomExitSignaled = true;
    RbsMotdLog(
        "SAFEROOM",
        "Starting checkpoint door opened; waiting for active survivor movement outside the checkpoint."
    );
    return Plugin_Continue;
}

public Action OnPlayerRunCmd(
    int client,
    int &buttons,
    int &impulse,
    float vel[3],
    float angles[3],
    int &weapon
)
{
    if (g_bLeftSafeAreaOccurred || !g_bSaferoomExitSignaled)
    {
        return Plugin_Continue;
    }

    if (!IsClientActiveSurvivor(client) || !DidClientStartMoving(buttons, vel))
    {
        return Plugin_Continue;
    }

    if (IsClientInsideSafeArea(client))
    {
        return Plugin_Continue;
    }

    g_bLeftSafeAreaOccurred = true;
    RbsMotdLogClient(
        client,
        "SAFEROOM",
        "First active survivor movement outside the checkpoint detected; showing MOTD to pdata non-members."
    );
    ShowSaferoomExitMotd();
    return Plugin_Continue;
}

public void OnClientPutInServer(int client)
{
    ResetClientState(client);
}


public void OnClientDisconnect(int client)
{
    ResetClientState(client);
}


void ResetClientState(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    StopGroupHintTimer(client);
    g_fNextBoomerMotdAllowed[client] = 0.0;
}


void ResetSaferoomRoundState()
{
    g_bSaferoomExitSignaled = false;
    g_bLeftSafeAreaOccurred = false;
}

void ShowSaferoomExitMotd()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientReadyForMotd(client))
        {
            HandleMotdSituation(client, "left_safe_area");
        }
    }
}


public Action Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("player"));
    if (!IsClientReadyForMotd(client))
    {
        return Plugin_Continue;
    }

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteFloat(GetGameTime() + AFK_MOTD_RETRY_WINDOW);

    CreateTimer(
        AFK_MOTD_RETRY_INTERVAL,
        Timer_OpenMotdAfterAfk,
        pack,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE
    );

    RbsMotdLogClient(client, "MOTD_TRIGGER", "Verifying AFK transition after player_bot_replace.");
    return Plugin_Continue;
}

public Action Timer_OpenMotdAfterAfk(Handle timer, any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();

    int userid = pack.ReadCell();
    float checkUntil = pack.ReadFloat();
    int client = GetClientOfUserId(userid);

    if (!IsClientReadyForMotd(client))
    {
        return Plugin_Stop;
    }

    if (IsClientIdle(client))
    {
        HandleMotdSituation(client, "player_afk");
        return Plugin_Stop;
    }

    if (GetGameTime() >= checkUntil)
    {
        return Plugin_Stop;
    }

    return Plugin_Continue;
}

public Action Event_SpecialVictim(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("victim"));
    HandleMotdSituation(victim, name);
    return Plugin_Continue;
}

public void L4D_OnVomitedUpon_Post(int victim, int attacker, bool boomerExplosion)
{
    // Only direct Boomer vomit should trigger the MOTD. Ignore bile applied
    // by a nearby Boomer explosion.
    if (boomerExplosion)
    {
        return;
    }

    if (!IsClientReadyForMotd(victim) || GetClientTeam(victim) != 2)
    {
        return;
    }

    // Left4DHooks can report the same direct spray repeatedly while bile is
    // being applied. Treat those callbacks as one MOTD situation instead of
    // reopening the panel and replaying the sound for every callback.
    float now = GetGameTime();
    if (now < g_fNextBoomerMotdAllowed[victim])
    {
        return;
    }

    g_fNextBoomerMotdAllowed[victim] = now + BOOMER_MOTD_DEDUPE_WINDOW;
    HandleMotdSituation(victim, "boomer_vomit");
}

public Action Command_MotdTest(int client, int args)
{
    if (!IsClientReadyForMotd(client))
    {
        return Plugin_Handled;
    }

    MotdLanguage language = GetMotdLanguage(client);

    RbsMotdLogClient(client, "MOTD_TEST", "Manual !motdtest requested.");
    CPrintToChat(client, g_sMotdTestSoundSending[language], CAT_SOUND_PLAY);
    PlayCatLaugh(client);
    CPrintToChat(client, "%s", g_sMotdTestSoundSent[language]);
    SendJoinGroupWarning(client);
    FakeClientCommandEx(client, "motd");
    return Plugin_Handled;
}

void HandleMotdSituation(int client, const char[] reason)
{
    if (!IsClientReadyForMotd(client))
    {
        return;
    }

    bool isMember = RBSPData_IsMember(client);
    RbsMotdLogClient(
        client,
        "MOTD_TRIGGER",
        "Reason=\"%s\" pdata_member=%d left_safe_area=%d.",
        reason,
        isMember,
        g_bLeftSafeAreaOccurred
    );

    if (isMember)
    {
        StopGroupHintTimer(client);
        return;
    }

    ShowMotdForConfirmedNonMember(client, reason);
}


void ShowMotdForConfirmedNonMember(int client, const char[] reason)
{
    if (!IsClientReadyForMotd(client))
    {
        return;
    }

    // MOTD + cat laugh are one behavior: every automatic situation that
    // opens the MOTD also plays the sound first.
    RbsMotdLogClient(client, "MOTD", "Opening MOTD reason=\"%s\".", reason);
    PlayCatLaugh(client);
    SendJoinGroupWarning(client);
    FakeClientCommandEx(client, "motd");
    StartGroupHintTimer(client);
}

void PlayCatLaugh(int client)
{
    if (!IsClientReadyForMotd(client))
    {
        return;
    }

    ClientCommand(client, "play \"%s\"", CAT_SOUND_PLAY);
    RbsMotdLogClient(client, "SOUND", "Requested client playback of \"%s\".", CAT_SOUND_PLAY);
}

void StartGroupHintTimer(int client)
{
    if (client <= 0 || client > MaxClients || g_hGroupHintTimer[client] != null)
    {
        return;
    }

    g_hGroupHintTimer[client] = CreateTimer(
        GROUP_HINT_INTERVAL,
        Timer_GroupHint,
        GetClientUserId(client),
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );
}

void StopGroupHintTimer(int client)
{
    if (client <= 0 || client > MaxClients || g_hGroupHintTimer[client] == null)
    {
        return;
    }

    delete g_hGroupHintTimer[client];
    g_hGroupHintTimer[client] = null;
}

public Action Timer_GroupHint(Handle timer, any userid)
{
    int client = GetClientOfUserId(userid);
    if (!IsClientReadyForMotd(client))
    {
        ClearGroupHintTimerReference(timer);
        return Plugin_Stop;
    }

    if (RBSPData_IsMember(client))
    {
        ClearGroupHintTimerReference(timer);
        return Plugin_Stop;
    }

    SendJoinGroupWarning(client);
    return Plugin_Continue;
}

void ClearGroupHintTimerReference(Handle timer)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (g_hGroupHintTimer[client] == timer)
        {
            g_hGroupHintTimer[client] = null;
            return;
        }
    }
}

void SendJoinGroupWarning(int client)
{
    MotdLanguage language = GetMotdLanguage(client);

    char joinLine[256];
    FormatEx(joinLine, sizeof(joinLine), g_sJoinChatLine2[language], GROUP_URL);

    CPrintToChat(client, "%s", g_sJoinChatLine1[language]);
    CPrintToChat(client, "%s", joinLine);
    CPrintToChat(client, "%s", g_sJoinChatLine3[language]);
    PrintHintText(client, "%s", g_sJoinHint[language]);
}

MotdLanguage GetMotdLanguage(int client)
{
    int language = GetClientLanguage(client);

    char code[16];
    char languageName[64];
    GetLanguageInfo(language, code, sizeof(code), languageName, sizeof(languageName));

    if (StrEqual(code, "bp", false)
        || StrContains(code, "pt", false) == 0)
    {
        return Language_Portuguese;
    }

    if (StrContains(code, "es", false) == 0)
    {
        return Language_Spanish;
    }

    return Language_English;
}

bool IsClientReadyForMotd(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client)
        && IsClientAuthorized(client);
}

bool IsClientActiveSurvivor(int client)
{
    return IsClientReadyForMotd(client)
        && GetClientTeam(client) == 2
        && IsPlayerAlive(client)
        && !IsClientIdle(client);
}

bool IsClientInsideSafeArea(int client)
{
    if (!HasEntProp(client, Prop_Send, "m_isInCheckpoint"))
    {
        return false;
    }

    return GetEntProp(client, Prop_Send, "m_isInCheckpoint") != 0;
}

bool DidClientStartMoving(int buttons, float vel[3])
{
    if ((buttons & (
        IN_FORWARD
        | IN_BACK
        | IN_MOVELEFT
        | IN_MOVERIGHT
        | IN_JUMP
        | IN_DUCK
        | IN_ATTACK
        | IN_ATTACK2
    )) != 0)
    {
        return true;
    }

    return vel[0] != 0.0 || vel[1] != 0.0;
}

bool IsClientIdle(int client)
{
    int userid = GetClientUserId(client);
    if (userid <= 0)
    {
        return false;
    }

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsClientInGame(bot) || !IsFakeClient(bot) || GetClientTeam(bot) != 2)
        {
            continue;
        }

        if (HasEntProp(bot, Prop_Send, "m_humanSpectatorUserID")
            && GetEntProp(bot, Prop_Send, "m_humanSpectatorUserID") == userid)
        {
            return true;
        }

        if (HasEntProp(bot, Prop_Send, "m_humanSpectatorEntIndex")
            && GetEntProp(bot, Prop_Send, "m_humanSpectatorEntIndex") == client)
        {
            return true;
        }
    }

    return false;
}

bool GetClientSteam2Id(int client, char[] steamId, int maxlen)
{
    return IsClientReadyForMotd(client)
        && GetClientAuthId(client, AuthId_Steam2, steamId, maxlen, true);
}


void SanitizeLogText(char[] text, int maxlen)
{
    ReplaceString(text, maxlen, "\r", " ");
    ReplaceString(text, maxlen, "\n", " ");
}

void RbsMotdLog(const char[] category, const char[] format, any ...)
{
    if (g_sRbsMotdLogPath[0] == '\0')
    {
        BuildPath(Path_SM, g_sRbsMotdLogPath, sizeof(g_sRbsMotdLogPath), RBS_MOTD_LOG_FILE);
    }

    char message[MAX_LOG_MESSAGE];
    VFormat(message, sizeof(message), format, 3);
    SanitizeLogText(message, sizeof(message));
    LogToFileEx(g_sRbsMotdLogPath, "[%s] %s", category, message);
}

void RbsMotdLogClient(int client, const char[] category, const char[] format, any ...)
{
    char action[MAX_LOG_MESSAGE];
    VFormat(action, sizeof(action), format, 4);
    SanitizeLogText(action, sizeof(action));

    char playerName[MAX_NAME_LENGTH];
    char steamId[32];

    if (client > 0 && client <= MaxClients && IsClientConnected(client))
    {
        GetClientName(client, playerName, sizeof(playerName));
    }
    else
    {
        strcopy(playerName, sizeof(playerName), "unknown");
    }

    if (!GetClientSteam2Id(client, steamId, sizeof(steamId)))
    {
        strcopy(steamId, sizeof(steamId), "unknown");
    }

    RbsMotdLog(
        category,
        "client=%d userid=%d name=\"%s\" steamid=\"%s\" %s",
        client,
        client > 0 && client <= MaxClients && IsClientConnected(client) ? GetClientUserId(client) : 0,
        playerName,
        steamId,
        action
    );
}

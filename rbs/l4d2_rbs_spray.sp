#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdktools_tempents>
#include <sdktools_tempents_stocks>
#include <multicolors>
#include <l4d2_rbs_tab>

#define PL_VERSION                  "1.2.30"
#define debug                       0

#define SAVE_FOLDER                 "data/spraysaver"
#define MAX_SAVED_FILES_PER_STEAMID 99
#define SAVE_COOLDOWN_SECONDS       2.0

#define SCANNER_INTERVAL            10.0

#define MIN_SPRAY_SAVE_BYTES        30720
#define ENHANCED_SPRAYS             1
#define ENHANCED_SPRAY_SOUND        1
#define SOUND_SPRAY                 "player/sprayer.wav"

#define BLOCK_ORIGINAL_SPRAY        0

#define AUTO_FORCE_SPRAY            1
#define AUTO_SPRAY_RETRY_SECONDS    10.0
#define AUTO_SPRAY_ACTIVE_WINDOW    3.0
#define BLOCK_AUTO_SPRAY_DECAL      1

#define SPRAY_ENABLED_PREFERENCE    "spray_enabled"
#define SPRAY_SPAM_PREFERENCE       "spray_spam"
#define SPRAY_KEEP_PREFERENCE       "spray_keep"
#define SPRAY_MARK_PREFERENCE       "spray_mark"

#define MAX_DECAL_RECORDS           512
#define MAX_DECAL_PATH              128
#define MAX_WORLD_DECAL_COOLDOWN_SECONDS 60
#define BLOCKED_SPRAY_CHAT_COOLDOWN  10.0
#define BLOCKED_SPRAY_DENIED_SOUND    "ambient/alarms/klaxon1.wav"

// 1.2.30: Play the same private nonmember-denial klaxon used by RBS TAB when
//         a nonmember attempts to spray; precache on plugin/map start.
// 1.2.29: Add localized, member-aware notices when player sprays are blocked.
//         Match Vocalize: show a hint on every attempt and throttle chat to 10 seconds.
// 1.2.28: Integrate spray_enabled, spray_spam, spray_keep and spray_mark from RBS TAB.
//         Remove compile-time spray spam/keep switches; preserve automatic cache retrieval.

public Plugin myinfo =
{
    name        = "l4d2_rbs_spray",
    author      = "ribs",
    description = "",
    version     = PL_VERSION,
    url     = ""
};

enum SpraySaveResult
{
    SpraySave_NoSpray = 0,
    SpraySave_Saved,
    SpraySave_Duplicate,
    SpraySave_NotFound,
    SpraySave_TooSmall,
    SpraySave_Error
};

char g_sSaveDir[PLATFORM_MAX_PATH];

bool g_bRecentSave[MAXPLAYERS + 1];
bool g_bAutoSprayActive[MAXPLAYERS + 1];
float g_fNextAutoSprayAllowed[MAXPLAYERS + 1];
float g_fNextBlockedSprayChatAt[MAXPLAYERS + 1];

float g_fNextWorldDecalAllowed[MAXPLAYERS + 1];
int g_iWorldDecalCount[MAXPLAYERS + 1];
int g_iWorldDecalFibPrevious[MAXPLAYERS + 1];
int g_iWorldDecalFibCurrent[MAXPLAYERS + 1];

float g_Origin[MAX_DECAL_RECORDS][3];
int g_DecalIndex[MAX_DECAL_RECORDS];
int g_Serial[MAX_DECAL_RECORDS];

int g_Count = 0;
int g_NextSlot = 0;
int g_NextSerial = 1;
int g_PlayerLogoIndex[MAXPLAYERS + 1];

int g_iScannerGeneration = 0;
int g_iNextDecalTimeOffset = -1;

GlobalForward g_hPlayerSprayForward = null;

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
    EngineVersion engine = GetEngineVersion();

    if (engine != Engine_Left4Dead2)
    {
        strcopy(error, err_max, "l4d2_spraysaver only runs in Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    // TAB controls all player-facing spray permissions and options.
    // Keep this native optional so the plugin can load before TAB; without
    // TAB, preference reads fail closed and player sprays remain disabled.
    MarkNativeAsOptional("RBS_TAB_GetPreference");

    return APLRes_Success;
}

public void OnPluginStart()
{
    LoadTranslations("l4d2_rbs_spray.phrases");
    PrecacheSound(BLOCKED_SPRAY_DENIED_SOUND, true);

    BuildPath(Path_SM, g_sSaveDir, sizeof(g_sSaveDir), SAVE_FOLDER);

    DebugPrint("OnPluginStart version=%s debug=%d", PL_VERSION, debug);

    EnsureSaveFolder();
    ClearRecords();
    ResetPlayerState();

    // Cooperating plugins receive this forward only for real player sprays
    // when spray_mark is enabled; automatic cache scans never dispatch it.
    g_hPlayerSprayForward = new GlobalForward(
        "L4D2_OnPlayerSpray",
        ET_Ignore,
        Param_Cell
    );

    AddTempEntHook("Player Decal", OnPlayerDecal);
    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("player_spawn", Event_PlayerSpawn, EventHookMode_Post);

    SetupSpraySpamSupport();

#if ENHANCED_SPRAYS
    DebugPrint("enhanced sprays enabled. dead/spectator spray impulse handled by plugin.");
#endif

    DebugPrint("loaded version %s debug=%d save folder='%s'", PL_VERSION, debug, g_sSaveDir);
}

public void OnPluginEnd()
{
    delete g_hPlayerSprayForward;
    g_hPlayerSprayForward = null;
}

public void OnMapStart()
{
    PrecacheSound(BLOCKED_SPRAY_DENIED_SOUND, true);
    DebugPrint("OnMapStart fired.");

#if ENHANCED_SPRAYS && ENHANCED_SPRAY_SOUND
    PrecacheSound(SOUND_SPRAY, true);
#endif

    EnsureSaveFolder();
    ClearRecords();
    ResetPlayerState();

}

public void OnMapEnd()
{
    g_iScannerGeneration++;
    DebugPrint("OnMapEnd fired. scanner generation bumped to %d.", g_iScannerGeneration);
}

public void OnClientDisconnect(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_bRecentSave[client] = false;
    g_bAutoSprayActive[client] = false;
    g_fNextAutoSprayAllowed[client] = 0.0;
    g_fNextBlockedSprayChatAt[client] = 0.0;
    ResetWorldDecalCooldown(client);
    g_PlayerLogoIndex[client] = -1;

    DebugPrint("OnClientDisconnect cleanup client=%d", client);
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    DebugPrint("round_start fired.");

    EnsureSaveFolder();
    ClearRecords();
    ResetPlayerState();

    ResetAllSprayCooldowns("round_start");
    StartScannerTimer("round_start");
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));

    if (IsRealClient(client))
    {
        ResetClientSprayCooldown(client, "player_spawn");
    }
}

void StartScannerTimer(const char[] reason)
{
    g_iScannerGeneration++;

    int generation = g_iScannerGeneration;

    DebugPrint(
        "scanner scheduled reason='%s' generation=%d interval=%.1f",
        reason,
        generation,
        SCANNER_INTERVAL
    );

    CreateTimer(
        SCANNER_INTERVAL,
        Timer_PlayerSprayScanner,
        generation,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );
}

public Action Timer_PlayerSprayScanner(Handle timer, any generation)
{
    if (generation != g_iScannerGeneration)
    {
        DebugPrint(
            "old scanner stopped. timerGeneration=%d currentGeneration=%d",
            generation,
            g_iScannerGeneration
        );

        return Plugin_Stop;
    }

    int inGame = 0;
    int bots = 0;
    int realPlayers = 0;
    int eligiblePlayers = 0;
    int checkedPlayers = 0;

    DebugPrint("scanner tick start generation=%d MaxClients=%d", generation, MaxClients);

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client))
        {
            DebugPrint("scanner slot=%d not in game", client);
            continue;
        }

        inGame++;

        if (IsFakeClient(client))
        {
            bots++;
            DebugPrint("scanner slot=%d bot/fake", client);
            continue;
        }

        realPlayers++;

        int team = GetClientTeam(client);
        bool alive = IsPlayerAlive(client);

        DebugPrint(
            "scanner slot=%d player=%N team=%d alive=%d autoActive=%d nextAuto=%.2f",
            client,
            client,
            team,
            alive,
            g_bAutoSprayActive[client],
            g_fNextAutoSprayAllowed[client]
        );

        if (!IsPlayerNotIdle(client))
        {
            DebugPrint("scanner skip %N active check failed team=%d alive=%d", client, team, alive);
            continue;
        }

        eligiblePlayers++;
        checkedPlayers++;

        ResetClientSprayCooldown(client, "scanner_tick");

        SpraySaveResult result = ScanClientSpray(client);

        DebugPrint("scanner result for %N = %d", client, result);

#if AUTO_FORCE_SPRAY
        if (result == SpraySave_NotFound)
        {
            DebugPrint("scanner source missing for %N. trying fake spray.", client);
            TryAutoSprayClient(client);
        }
#endif
    }

    DebugPrint(
        "scanner tick end generation=%d inGame=%d bots=%d real=%d eligible=%d checked=%d",
        generation,
        inGame,
        bots,
        realPlayers,
        eligiblePlayers,
        checkedPlayers
    );

    return Plugin_Continue;
}

SpraySaveResult ScanClientSpray(int client)
{
    char spray[96];

    bool gotSpray = GetPlayerDecalFile(client, spray, sizeof(spray));

    DebugPrint("GetPlayerDecalFile scanner %N returned=%d spray='%s'", client, gotSpray, spray);

    if (!gotSpray || spray[0] == '\0')
    {
        DebugPrint("scanner no spray filename for %N.", client);
        return SpraySave_NoSpray;
    }

    DebugPrint("scanner found spray filename for %N: '%s'", client, spray);

    return SaveClientSpray(client, spray);
}

bool GetSprayPreferenceValue(int client, const char[] preference, char[] value, int maxlen)
{
    value[0] = '\0';

    if (!IsRealClient(client)
        || GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference") != FeatureStatus_Available)
    {
        return false;
    }

    return RBS_TAB_GetPreference(client, preference, value, maxlen);
}

bool GetSprayPreference(int client, const char[] preference)
{
    char value[16];

    if (!GetSprayPreferenceValue(client, preference, value, sizeof(value)))
    {
        return false;
    }

    return StrEqual(value, "1", false)
        || StrEqual(value, "true", false)
        || StrEqual(value, "on", false);
}

// A present TAB preference confirms member access even when its value is OFF.
// Missing preferences, nonmembers and an unavailable TAB native fail closed.
bool HasSprayMemberPreferences(int client)
{
    if (!IsRealClient(client))
    {
        return false;
    }

    char value[16];
    return GetSprayPreferenceValue(client, SPRAY_ENABLED_PREFERENCE, value, sizeof(value))
        || GetSprayPreferenceValue(client, SPRAY_SPAM_PREFERENCE, value, sizeof(value))
        || GetSprayPreferenceValue(client, SPRAY_KEEP_PREFERENCE, value, sizeof(value))
        || GetSprayPreferenceValue(client, SPRAY_MARK_PREFERENCE, value, sizeof(value));
}

void PlayBlockedSprayDeniedSound(int client, bool isMember)
{
    if (!IsRealClient(client) || isMember)
    {
        return;
    }

    // Match RBS TAB: a private klaxon for each denied nonmember action.
    EmitSoundToClient(
        client,
        BLOCKED_SPRAY_DENIED_SOUND,
        SOUND_FROM_PLAYER,
        SNDCHAN_ITEM,
        SNDLEVEL_NORMAL
    );
}

void NotifyBlockedSpray(int client)
{
    if (!IsRealClient(client))
    {
        return;
    }

    bool isMember = HasSprayMemberPreferences(client);
    PlayBlockedSprayDeniedSound(client, isMember);

    char hint[192];
    if (isMember)
    {
        FormatEx(hint, sizeof(hint), "%T", "Spray_Disabled_Hint", client);
    }
    else
    {
        FormatEx(hint, sizeof(hint), "%T", "Spray_MemberRequired", client);
    }
    PrintHintText(client, "%s", hint);

    // Only chat messages are throttled; the private hint appears on every
    // blocked attempt, matching the RBS Vocalize notification behavior.
    float now = GetGameTime();
    if (g_fNextBlockedSprayChatAt[client] > now)
    {
        return;
    }

    g_fNextBlockedSprayChatAt[client] = now + BLOCKED_SPRAY_CHAT_COOLDOWN;

    char message[192];
    if (isMember)
    {
        FormatEx(message, sizeof(message), "%T", "Spray_Disabled", client);
        CPrintToChatEx(
            client,
            client,
            "{olive}[RBS SPRAY]{default} %s",
            message
        );

        FormatEx(message, sizeof(message), "%T", "Spray_Disabled_ChatHelp", client);
        CPrintToChatEx(
            client,
            client,
            "{olive}[RBS SPRAY]{default} %s",
            message
        );
        return;
    }

    FormatEx(message, sizeof(message), "%T", "Spray_MemberRequiredChat", client);
    CPrintToChatEx(
        client,
        client,
        "{olive}[RBS SPRAY]{default} %s",
        message
    );

    FormatEx(message, sizeof(message), "%T", "Spray_JoinGroupInstructions", client);
    CPrintToChatEx(
        client,
        client,
        "{olive}[RBS SPRAY]{default} %s",
        message
    );

    FormatEx(message, sizeof(message), "%T", "Spray_GroupCheckInstructions", client);
    CPrintToChatEx(
        client,
        client,
        "{olive}[RBS SPRAY]{default} %s",
        message
    );
}

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float velocity[3], float angles[3], int &weapon)
{
#if !ENHANCED_SPRAYS
    return Plugin_Continue;
#else
    if (impulse != 201)
    {
        return Plugin_Continue;
    }

    if (!IsRealClient(client))
    {
        return Plugin_Continue;
    }

    // The scanner's fake impulse is internal cache retrieval, not a player spray.
    bool autoSpray = g_bAutoSprayActive[client];

    if (!autoSpray && !GetSprayPreference(client, SPRAY_ENABLED_PREFERENCE))
    {
        DebugPrint("player spray blocked for %N: spray_enabled is OFF or unavailable.", client);
        NotifyBlockedSpray(client);
        impulse = 0;
        return Plugin_Changed;
    }

    // With spam disabled, let the game handle the impulse and its normal cooldown.
    // The Player Decal hook below still applies keep/mark preferences to that spray.
    if (!autoSpray && !GetSprayPreference(client, SPRAY_SPAM_PREFERENCE))
    {
        DebugPrint("normal engine spray path for %N: spray_spam is OFF.", client);
        return Plugin_Continue;
    }

    float hitPosition[3];

    if (!GetPlayerEyeViewPoint(client, hitPosition))
    {
        DebugPrint("enhanced spray blocked for %N. trace did not hit.", client);
        impulse = 0;
        return Plugin_Handled;
    }

    if (autoSpray)
    {
        ForceResetClientSprayCooldown(client, "auto_enhanced_spray");
    }
    else
    {
        ResetClientSprayCooldown(client, "enhanced_spray");
    }

    TE_Start("Player Decal");
    TE_WriteVector("m_vecOrigin", hitPosition);
    TE_WriteNum("m_nPlayer", client);
    TE_SendToAll();

#if ENHANCED_SPRAY_SOUND
    if (IsPlayerAlive(client))
    {
        EmitSoundToAll(SOUND_SPRAY, client, SNDCHAN_AUTO, SNDLEVEL_NORMAL, SND_NOFLAGS, 0.6);
    }
#endif

    DebugPrint(
        "enhanced spray fired for %N alive=%d auto=%d origin=(%.1f %.1f %.1f)",
        client,
        IsPlayerAlive(client),
        autoSpray,
        hitPosition[0],
        hitPosition[1],
        hitPosition[2]
    );

    impulse = 0;
    return Plugin_Handled;
#endif
}

bool GetPlayerEyeViewPoint(int client, float position[3])
{
    float eyeAngles[3];
    float eyePosition[3];

    GetClientEyeAngles(client, eyeAngles);
    GetClientEyePosition(client, eyePosition);

    Handle trace = TR_TraceRayFilterEx(eyePosition, eyeAngles, MASK_SHOT, RayType_Infinite, TraceEntityFilterPlayer);

    if (TR_DidHit(trace))
    {
        TR_GetEndPosition(position, trace);
        delete trace;
        return true;
    }

    delete trace;
    return false;
}

public bool TraceEntityFilterPlayer(int entity, int contentsMask)
{
    return entity > MaxClients;
}

public Action OnPlayerDecal(const char[] teName, const int[] clients, int clientCount, float delay)
{
    DebugPrint("OnPlayerDecal fired teName='%s' clientCount=%d delay=%.2f", teName, clientCount, delay);

    int client = TE_ReadNum("m_nPlayer");

    DebugPrint("OnPlayerDecal m_nPlayer=%d", client);

    if (!IsRealClient(client))
    {
        DebugPrint("OnPlayerDecal ignored invalid client=%d", client);
        return Plugin_Continue;
    }

    // Preserve the automatic spray scanner: its temporary decal is used only
    // to retrieve/save the player's cached logo and must never be broadcast.
    if (g_bAutoSprayActive[client])
    {
        g_bAutoSprayActive[client] = false;

        DebugPrint("auto spray decal caught for %N", client);

        char spray[96];

        bool gotSpray = GetPlayerDecalFile(client, spray, sizeof(spray));

        DebugPrint("auto GetPlayerDecalFile %N returned=%d spray='%s'", client, gotSpray, spray);

        if (gotSpray && spray[0] != '\0')
        {
            SpraySaveResult result = SaveClientSpray(client, spray);

            DebugPrint("auto SaveClientSpray result for %N = %d", client, result);

            if (result == SpraySave_Saved || result == SpraySave_Duplicate)
            {
                PrecacheClientLogo(client, "auto");
            }
        }

#if BLOCK_AUTO_SPRAY_DECAL
        DebugPrint("blocking auto spray decal for %N", client);
        return Plugin_Handled;
#else
        return Plugin_Continue;
#endif
    }

    // Defense in depth: block the Player Decal temp entity itself, matching
    // the interception mechanism used by Spray Exploit Fixer.
    if (!GetSprayPreference(client, SPRAY_ENABLED_PREFERENCE))
    {
        DebugPrint("Player Decal blocked for %N: spray_enabled is OFF or unavailable.", client);
        NotifyBlockedSpray(client);
        return Plugin_Handled;
    }

    ResetClientSprayCooldown(client, "player_decal");

    if (GetSprayPreference(client, SPRAY_MARK_PREFERENCE))
    {
        NotifyPlayerSpray(client);
    }

    SaveClientSprayIfNeeded(client);

    if (GetSprayPreference(client, SPRAY_KEEP_PREFERENCE))
    {
        float origin[3];
        TE_ReadVector("m_vecOrigin", origin);

        char path[MAX_DECAL_PATH];
        BuildPlayerLogoPath(client, path, sizeof(path));

        int decalIndex = g_PlayerLogoIndex[client];

        if (decalIndex < 0)
        {
            decalIndex = PrecacheDecal(path, true);
            g_PlayerLogoIndex[client] = decalIndex;

            DebugPrint("spray precache player=%N path='%s' index=%d", client, path, decalIndex);
        }

        if (decalIndex >= 0)
        {
            if (CanPaintWorldDecal(client))
            {
                SaveDecalRecord(origin, decalIndex);
                PaintWorldDecal(origin, decalIndex);
                RegisterWorldDecal(client);

                DebugPrint(
                    "kept spray player=%N origin=(%.1f %.1f %.1f) index=%d",
                    client,
                    origin[0],
                    origin[1],
                    origin[2],
                    decalIndex
                );
            }
            else
            {
                DebugPrint(
                    "persistent world decal blocked by Fibonacci cooldown for %N",
                    client
                );
            }
        }
    }

#if BLOCK_ORIGINAL_SPRAY
    return Plugin_Handled;
#else
    return Plugin_Continue;
#endif
}

void NotifyPlayerSpray(int client)
{
    if (g_hPlayerSprayForward == null)
    {
        return;
    }

    Call_StartForward(g_hPlayerSprayForward);
    Call_PushCell(client);
    Call_Finish();
}

void SaveClientSprayIfNeeded(int client)
{
    if (g_bRecentSave[client])
    {
        DebugPrint("SaveClientSprayIfNeeded skipped for %N cooldown.", client);
        return;
    }

    char spray[96];

    bool gotSpray = GetPlayerDecalFile(client, spray, sizeof(spray));

    DebugPrint("GetPlayerDecalFile on real spray %N returned=%d spray='%s'", client, gotSpray, spray);

    if (!gotSpray || spray[0] == '\0')
    {
        DebugPrint("real spray had empty spray filename for %N", client);
        return;
    }

    SpraySaveResult result = SaveClientSpray(client, spray);

    DebugPrint("SaveClientSprayIfNeeded result for %N = %d", client, result);

    g_bRecentSave[client] = true;

    CreateTimer(
        SAVE_COOLDOWN_SECONDS,
        Timer_ClearRecentSave,
        GetClientUserId(client),
        TIMER_FLAG_NO_MAPCHANGE
    );
}

public Action Timer_ClearRecentSave(Handle timer, any userid)
{
    int client = GetClientOfUserId(userid);

    if (client > 0 && client <= MaxClients)
    {
        g_bRecentSave[client] = false;
        DebugPrint("save cooldown cleared client=%d", client);
    }

    return Plugin_Stop;
}

bool TryAutoSprayClient(int client)
{
#if !AUTO_FORCE_SPRAY
    return false;
#else
    if (!IsRealClient(client))
    {
        DebugPrint("auto spray failed invalid client=%d", client);
        return false;
    }

    if (!IsPlayerAlive(client))
    {
        DebugPrint("auto spray skipped for %N not alive.", client);
        return false;
    }

    if (g_bAutoSprayActive[client])
    {
        DebugPrint("auto spray skipped for %N already active.", client);
        return true;
    }

    float now = GetGameTime();

    if (now < g_fNextAutoSprayAllowed[client])
    {
        DebugPrint("auto spray skipped for %N wait %.1f", client, g_fNextAutoSprayAllowed[client] - now);
        return false;
    }

    g_bAutoSprayActive[client] = true;
    g_fNextAutoSprayAllowed[client] = now + AUTO_SPRAY_RETRY_SECONDS;

    ForceResetClientSprayCooldown(client, "auto_before_impulse");

    DebugPrint("auto spray command sent to %N", client);

    FakeClientCommandEx(client, "impulse 201");

    CreateTimer(
        AUTO_SPRAY_ACTIVE_WINDOW,
        Timer_ClearAutoSprayActive,
        GetClientUserId(client),
        TIMER_FLAG_NO_MAPCHANGE
    );

    return true;
#endif
}

public Action Timer_ClearAutoSprayActive(Handle timer, any userid)
{
    int client = GetClientOfUserId(userid);

    if (client > 0 && client <= MaxClients)
    {
        g_bAutoSprayActive[client] = false;
        DebugPrint("auto spray active window cleared client=%d", client);
    }

    return Plugin_Stop;
}

SpraySaveResult SaveClientSpray(int client, const char[] spray)
{
    DebugPrint("SaveClientSpray client=%d spray='%s'", client, spray);

    EnsureSaveFolder();

    char sourcePath[PLATFORM_MAX_PATH];

    if (!FindSpraySourceFile(spray, sourcePath, sizeof(sourcePath)))
    {
        DebugPrint("spray cache file not found for %N spray='%s'", client, spray);
        return SpraySave_NotFound;
    }

    DebugPrint("source file for %N = '%s'", client, sourcePath);

    int sourceSize = FileSize(sourcePath);

    DebugPrint("source size for %N = %d", client, sourceSize);

    if (sourceSize <= 0)
    {
        DebugPrint("bad spray file size for %N size=%d source='%s'", client, sourceSize, sourcePath);
        return SpraySave_Error;
    }

    if (sourceSize <= MIN_SPRAY_SAVE_BYTES)
    {
        DebugPrint("small/default spray ignored for %N size=%d", client, sourceSize);
        return SpraySave_TooSmall;
    }

    char steamid64[32];

    if (!GetSteamId64(client, steamid64, sizeof(steamid64)))
    {
        DebugPrint("could not get SteamID64 for %N", client);
        return SpraySave_Error;
    }

    char destPath[PLATFORM_MAX_PATH];
    int firstFree = 0;

    for (int i = 1; i <= MAX_SAVED_FILES_PER_STEAMID; i++)
    {
        Format(destPath, sizeof(destPath), "%s/%s-%02d.vtf", g_sSaveDir, steamid64, i);

        if (!FileExists(destPath))
        {
            if (firstFree == 0)
            {
                firstFree = i;
            }

            continue;
        }

        int existingSize = FileSize(destPath);

        DebugPrint("slot %02d exists for %N existing=%d source=%d", i, client, existingSize, sourceSize);

        if (existingSize == sourceSize)
        {
            DebugPrint("duplicate spray ignored for %N file='%s'", client, destPath);
            return SpraySave_Duplicate;
        }
    }

    if (firstFree == 0)
    {
        DebugPrint("max spray copies reached for %N steamid64=%s max=%d", client, steamid64, MAX_SAVED_FILES_PER_STEAMID);
        return SpraySave_Error;
    }

    Format(destPath, sizeof(destPath), "%s/%s-%02d.vtf", g_sSaveDir, steamid64, firstFree);

    DebugPrint("copying spray for %N from '%s' to '%s'", client, sourcePath, destPath);

    if (!CopyBinaryFile(sourcePath, destPath))
    {
        DebugPrint("failed to copy spray for %N from '%s' to '%s'", client, sourcePath, destPath);
        return SpraySave_Error;
    }

    DebugPrint("saved spray player=%N steamid64=%s slot=%02d size=%d file='%s'", client, steamid64, firstFree, sourceSize, destPath);

    return SpraySave_Saved;
}

bool GetSteamId64(int client, char[] buffer, int maxlen)
{
    bool gotAuth = GetClientAuthId(client, AuthId_SteamID64, buffer, maxlen, true);

    DebugPrint("GetClientAuthId SteamID64 %N returned=%d auth='%s'", client, gotAuth, buffer);

    return gotAuth && buffer[0] != '\0';
}

bool FindSpraySourceFile(const char[] spray, char[] buffer, int maxlen)
{
    DebugPrint("FindSpraySourceFile spray='%s'", spray);

    if (TrySpraySourcePath(buffer, maxlen, "downloads/%s.dat", spray))
    {
        return true;
    }

    if (TrySpraySourcePath(buffer, maxlen, "materials/temp/%s.vtf", spray))
    {
        return true;
    }

    if (TrySpraySourcePath(buffer, maxlen, "materials/vgui/logos/%s.vtf", spray))
    {
        return true;
    }

    if (TrySpraySourcePath(buffer, maxlen, "materials/vgui/logos/custom/%s.vtf", spray))
    {
        return true;
    }

    DebugPrint("FindSpraySourceFile found nothing for spray='%s'", spray);

    return false;
}

bool TrySpraySourcePath(char[] buffer, int maxlen, const char[] format, any ...)
{
    char relative[PLATFORM_MAX_PATH];
    VFormat(relative, sizeof(relative), format, 4);

    strcopy(buffer, maxlen, relative);

    DebugPrint("checking direct source path '%s'", buffer);

    if (FileExists(buffer))
    {
        DebugPrint("source exists direct '%s'", buffer);
        return true;
    }

    BuildPath(Path_SM, buffer, maxlen, "../../%s", relative);

    DebugPrint("checking SM parent source path '%s'", buffer);

    if (FileExists(buffer))
    {
        DebugPrint("source exists SM parent '%s'", buffer);
        return true;
    }

    return false;
}

bool CopyBinaryFile(const char[] source, const char[] destination)
{
    File input = OpenFile(source, "rb");

    if (input == null)
    {
        DebugPrint("copy open input failed '%s'", source);
        return false;
    }

    File output = OpenFile(destination, "wb");

    if (output == null)
    {
        DebugPrint("copy open output failed '%s'", destination);
        delete input;
        return false;
    }

    int data[1024];
    int count;
    int total = 0;

    while ((count = input.Read(data, sizeof(data), 1)) > 0)
    {
        output.Write(data, count, 1);
        total += count;
    }

    delete output;
    delete input;

    DebugPrint("copy complete total=%d", total);

    return true;
}

void EnsureSaveFolder()
{
    if (DirExists(g_sSaveDir))
    {
        DebugPrint("save folder exists '%s'", g_sSaveDir);
        return;
    }

    if (!CreateDirectory(g_sSaveDir, 511))
    {
        DebugPrint("could not create folder '%s'", g_sSaveDir);
        return;
    }

    DebugPrint("save folder created '%s'", g_sSaveDir);
}

void ResetPlayerState()
{
    for (int i = 0; i <= MaxClients; i++)
    {
        g_bRecentSave[i] = false;
        g_bAutoSprayActive[i] = false;
        g_fNextAutoSprayAllowed[i] = 0.0;
        g_fNextBlockedSprayChatAt[i] = 0.0;
        ResetWorldDecalCooldown(i);
        g_PlayerLogoIndex[i] = -1;
    }

    DebugPrint("player state reset.");
}

void SetupSpraySpamSupport()
{
    g_iNextDecalTimeOffset = FindSendPropInfo("CBasePlayer", "m_flNextDecalTime");

    if (g_iNextDecalTimeOffset < 0)
    {
        g_iNextDecalTimeOffset = FindSendPropInfo("CTerrorPlayer", "m_flNextDecalTime");
    }

    if (g_iNextDecalTimeOffset >= 0)
    {
        DebugPrint("spray spam support ready. m_flNextDecalTime offset=%d", g_iNextDecalTimeOffset);
    }
    else
    {
        DebugPrint("spray spam requested, but m_flNextDecalTime offset was not found.");
    }
}

void ResetAllSprayCooldowns(const char[] reason)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsRealClient(client))
        {
            ResetClientSprayCooldown(client, reason);
        }
    }
}

bool ResetClientSprayCooldown(int client, const char[] reason)
{
    if (!GetSprayPreference(client, SPRAY_SPAM_PREFERENCE))
    {
        return false;
    }

    return ForceResetClientSprayCooldown(client, reason);
}

bool ForceResetClientSprayCooldown(int client, const char[] reason)
{
    if (!IsRealClient(client))
    {
        return false;
    }

    int offset = g_iNextDecalTimeOffset;

    if (offset < 0)
    {
        offset = FindDataMapInfo(client, "m_flNextDecalTime");

        if (offset >= 0)
        {
            g_iNextDecalTimeOffset = offset;
            DebugPrint("spray spam fallback found datamap offset=%d", offset);
        }
    }

    if (offset < 0)
    {
        DebugPrint("spray cooldown reset skipped for %N reason=%s offset not found", client, reason);
        return false;
    }

    SetEntDataFloat(client, offset, 0.0, true);
    DebugPrint("spray cooldown reset for %N reason=%s offset=%d", client, reason, offset);

    return true;
}

void BuildPlayerLogoPath(int client, char[] buffer, int maxlen)
{
    Format(buffer, maxlen, "decals/playerlogo%02d", client);
}

void PrecacheClientLogo(int client, const char[] reason)
{
    char path[MAX_DECAL_PATH];

    BuildPlayerLogoPath(client, path, sizeof(path));

    int index = PrecacheDecal(path, true);
    g_PlayerLogoIndex[client] = index;

    DebugPrint("precache reason=%s player=%N path='%s' index=%d", reason, client, path, index);
}

void ResetWorldDecalCooldown(int client)
{
    if (client < 0 || client > MaxClients)
    {
        return;
    }

    g_fNextWorldDecalAllowed[client] = 0.0;
    g_iWorldDecalCount[client] = 0;
    g_iWorldDecalFibPrevious[client] = 0;
    g_iWorldDecalFibCurrent[client] = 1;
}

bool CanPaintWorldDecal(int client)
{
    float now = GetGameTime();
    float nextAllowed = g_fNextWorldDecalAllowed[client];

    if (now < nextAllowed)
    {
        DebugPrint(
            "world decal blocked for %N remaining=%.2f seconds count=%d",
            client,
            nextAllowed - now,
            g_iWorldDecalCount[client]
        );

        return false;
    }

    return true;
}

void RegisterWorldDecal(int client)
{
    // This is called only after PaintWorldDecal() has been sent.
    // Ordinary spray attempts during cooldown never advance this state.
    int cooldownSeconds = g_iWorldDecalFibCurrent[client];

    if (cooldownSeconds < 1)
    {
        cooldownSeconds = 1;
    }

    g_iWorldDecalCount[client]++;
    g_fNextWorldDecalAllowed[client] = GetGameTime() + float(cooldownSeconds);

    // Advance the Fibonacci interval only for a successfully painted World Decal:
    // 1, 1, 2, 3, 5, 8, 13...
    int nextFib = g_iWorldDecalFibPrevious[client] + g_iWorldDecalFibCurrent[client];

    if (nextFib > MAX_WORLD_DECAL_COOLDOWN_SECONDS)
    {
        nextFib = MAX_WORLD_DECAL_COOLDOWN_SECONDS;
    }

    g_iWorldDecalFibPrevious[client] = g_iWorldDecalFibCurrent[client];
    g_iWorldDecalFibCurrent[client] = nextFib;

    DebugPrint(
        "world decal registered player=%N count=%d cooldown=%.0f nextCooldown=%d",
        client,
        g_iWorldDecalCount[client],
        float(cooldownSeconds),
        nextFib
    );
}

void SaveDecalRecord(const float origin[3], int decalIndex)
{
    int slot = g_NextSlot;
    int serial = g_NextSerial;

    g_Origin[slot][0] = origin[0];
    g_Origin[slot][1] = origin[1];
    g_Origin[slot][2] = origin[2];

    g_DecalIndex[slot] = decalIndex;
    g_Serial[slot] = serial;

    g_NextSlot++;
    g_NextSerial++;

    if (g_NextSlot >= MAX_DECAL_RECORDS)
    {
        g_NextSlot = 0;
    }

    if (g_Count < MAX_DECAL_RECORDS)
    {
        g_Count++;
    }

    DebugPrint("recorded decal serial=%d slot=%d index=%d total=%d", serial, slot, decalIndex, g_Count);
}

void PaintWorldDecal(const float origin[3], int decalIndex)
{
    TE_Start("World Decal");
    TE_WriteVector("m_vecOrigin", origin);
    TE_WriteNum("m_nIndex", decalIndex);
    TE_SendToAll();

    DebugPrint("world decal repainted index=%d origin=(%.1f %.1f %.1f)", decalIndex, origin[0], origin[1], origin[2]);
}

void ClearRecords()
{
    g_Count = 0;
    g_NextSlot = 0;
    g_NextSerial = 1;

    for (int i = 0; i < MAX_DECAL_RECORDS; i++)
    {
        g_DecalIndex[i] = -1;
        g_Serial[i] = 0;

        g_Origin[i][0] = 0.0;
        g_Origin[i][1] = 0.0;
        g_Origin[i][2] = 0.0;
    }

    DebugPrint("decal records cleared.");
}

bool IsPlayerNotIdle(int client)
{
    if (!IsRealClient(client))
    {
        return false;
    }

    int team = GetClientTeam(client);

    if (team <= 1)
    {
        return false;
    }

    if (!IsPlayerAlive(client))
    {
        return false;
    }

    return true;
}

bool IsRealClient(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

#if debug
void DebugPrint(const char[] format, any ...)
{
    char buffer[512];
    VFormat(buffer, sizeof(buffer), format, 2);

    PrintToServer("[SpraySaver DEBUG] %s", buffer);
}
#else
void DebugPrint(const char[] format, any ...)
{
    #pragma unused format
}
#endif

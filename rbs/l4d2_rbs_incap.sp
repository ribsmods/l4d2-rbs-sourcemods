#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS INCAP - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. Support Left 4 Dead 2 only and require Left4DHooks.
 * 6. Do not write plugin activity to server log files.
 * 7. Keep player-facing text localized in English, Spanish and Brazilian Portuguese.
 * 8. Read each client's current SourceMod language whenever a message is sent.
 * 9. Human-only INCAP options read member preferences through RBS_TAB_GetPreference.
 *    Bot Rescue and Incap Bot check the downed human player's preferences;
 *    never read TAB preferences for survivor bots.
 * 10. Bot self-revive is always enabled. Its 30-second countdown starts only
 *     when every living Survivor is incapacitated or hanging; reset it if not.
 * 11. Use the L4D chat color formatting established by l4d2_rbs_block.
 */
// Version 1.17.48 - Initialize human ground-incap self-revive after SI release;
//                   defer the initial prompts until the survivor is free.
// Version 1.17.47 - Gate Bot Rescue and incapacitated-bot rescue by the
//                   downed human player's TAB preferences.
// Version 1.17.46 - Add human TAB preferences; start bot self-revive countdown
//                   only when every living Survivor is down.
// Version 1.17.45 - Clarify incap help messages and share one self-revive progress hint.
// Version 1.17.43 - Allow bot self-revive only when every living Survivor is down.
// Version 1.17.42 - Remove the optional cross-plugin compatibility native; keep INCAP standalone.
// Version 1.17.41 - Remove rescue AI/watchdogs; add A/B safe-position history and event teleport.
// Version 1.17.40 - Existing baseline.

#include <sourcemod>
#include <sdktools>
#include <left4dhooks>
#include <multicolors>
#include <sourcescramble>
#include <l4d2_rbs_tab>

#define PLUGIN_VERSION "1.17.48"

#define TEAM_SURVIVOR 2

#define CRAWL_SPEED 43
#define NORMAL_USE_RANGE 128.0
#define BOT_REVIVE_USE_RANGE 70.0
#define BOT_REVIVE_CANCEL_COOLDOWN_SECONDS 10.0
#define SAFE_POSITION_HISTORY_INTERVAL 2.0
// Full 3D Source-unit distance; 256 units is the approximate one-car-length threshold.
#define SAFE_POSITION_MIN_DISTANCE 256.0
#define BOT_TELEPORT_CLOSE_DISTANCE 128.0
#define INCAP_USE_COOLDOWN_SECONDS 2.0
#define INCAP_USE_START_GRACE_SECONDS 0.25
#define LEDGE_BOT_SELF_REVIVE_SECONDS 15.0
#define INCAP_BOT_SELF_REVIVE_SECONDS 15.0
#define LEDGE_HUMAN_JUMP_PRESSES 10
#define LEDGE_HUMAN_DECAY_INTERVAL 0.30
#define LEDGE_SELF_REVIVE_MASH_DELAY 1.0
#define INCAP_SELF_REVIVE_MASH_DELAY 1.0
#define INCAP_PROMPT_DELAY 0.10
#define INCAP_HUMAN_JUMP_PRESSES 10
#define INCAP_HUMAN_DECAY_INTERVAL 0.30

#define INCAP_AUTO_REVIVE_PREFERENCE_KEY "incap_auto_revive"
#define INCAP_CRAWL_PREFERENCE_KEY "incap_crawl"
#define INCAP_ACTION_PREFERENCE_KEY "incap_action"
#define INCAP_BOT_RESCUE_PREFERENCE_KEY "bot_rescue"
#define INCAP_BOT_PREFERENCE_KEY "incap_bot"

#define CHAT_PREFIX "\x05[RBS INCAP]\x01"

#define GAMEDATA_FILE "l4d2_rbs_incap"
#define PATCH_NO_INCAP_ROUND_END "CheckForDeadPlayers_LiveSurvivorCounterCheckFlag"

ConVar g_hAllowCrawling;
ConVar g_hCrawlSpeed;

MemoryPatch g_mpNoIncapRoundEnd = null;

bool g_bIncapUseMaskActive[MAXPLAYERS + 1];
int g_iRevivePartner[MAXPLAYERS + 1];
bool g_bBotReviveActive[MAXPLAYERS + 1];
bool g_bBotReviveEndPending[MAXPLAYERS + 1];
int g_iBotReviveTarget[MAXPLAYERS + 1];
float g_fBotReviveCooldownUntil[MAXPLAYERS + 1];
bool g_bIncapUseRequiresRelease[MAXPLAYERS + 1];
float g_fIncapUseMaskStartedAt[MAXPLAYERS + 1];
float g_fIncapUseCooldownUntil[MAXPLAYERS + 1];

Handle g_hSafePositionHistoryTimer = null;

bool g_bHasSafePositionA[MAXPLAYERS + 1];
bool g_bHasSafePositionB[MAXPLAYERS + 1];
float g_fSafePositionA[MAXPLAYERS + 1][3];
float g_fSafePositionB[MAXPLAYERS + 1][3];
// True means the next accepted sample is written to B and compared with A.
// False means the next accepted sample is written to A and compared with B.
bool g_bNextSafePositionIsB[MAXPLAYERS + 1];

float g_fLedgeGrabStartedAt[MAXPLAYERS + 1];
int g_iLedgeJumpPresses[MAXPLAYERS + 1];
bool g_bLedgeJumpHeld[MAXPLAYERS + 1];
bool g_bLedgeSelfReviveTriggered[MAXPLAYERS + 1];
bool g_bLedgeSelfReviveMashEnabled[MAXPLAYERS + 1];
float g_fNextLedgeDecayAt[MAXPLAYERS + 1];

int g_iIncapJumpPresses[MAXPLAYERS + 1];
bool g_bIncapJumpHeld[MAXPLAYERS + 1];
bool g_bIncapSelfReviveTriggered[MAXPLAYERS + 1];
bool g_bIncapSelfReviveMashEnabled[MAXPLAYERS + 1];
bool g_bIncapPromptsShown[MAXPLAYERS + 1];
float g_fIncapStartedAt[MAXPLAYERS + 1];
float g_fNextIncapDecayAt[MAXPLAYERS + 1];

// Shared bot fallback timer: starts only when all living Survivors are down.
float g_fAllLivingSurvivorsDownStartedAt;

public Plugin myinfo =
{
    name = "l4d2_rbs_incap",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errMax, "This plugin only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    MarkNativeAsOptional("L4D_FindUseEntity");
    MarkNativeAsOptional("L4D2_GetSpecialInfectedDominatingMe");
    MarkNativeAsOptional("RBS_TAB_GetPreference");

    return APLRes_Success;
}

public void OnPluginStart()
{
    LoadTranslations("l4d2_rbs_incap.phrases");

    GameData gameData = new GameData(GAMEDATA_FILE);
    if (gameData == null)
    {
        SetFailState("Missing gamedata file: %s.txt", GAMEDATA_FILE);
        return;
    }

    SetupNoIncapRoundEndPatch(gameData);
    delete gameData;

    g_hAllowCrawling = FindConVar("survivor_allow_crawling");
    g_hCrawlSpeed = FindConVar("survivor_crawl_speed");

    HookEvent("round_start", Event_ResetRound, EventHookMode_PostNoCopy);
    HookEvent("round_end", Event_ResetRound, EventHookMode_PostNoCopy);
    HookEvent("player_death", Event_PlayerReset, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerReset, EventHookMode_Post);
    HookEvent("player_team", Event_PlayerReset, EventHookMode_Post);

    HookEvent("player_incapacitated", Event_PlayerIncapacitated, EventHookMode_Post);
    HookEvent("player_ledge_grab", Event_PlayerLedgeGrab, EventHookMode_Post);

    HookEvent("revive_begin", Event_ReviveBegin, EventHookMode_Post);
    HookEvent("revive_end", Event_ReviveEnd, EventHookMode_Post);
    HookEvent("revive_success", Event_ReviveSuccess, EventHookMode_Post);

    HookEvent("player_bot_replace", Event_PlayerBotReplace, EventHookMode_Post);
    HookEvent("bot_player_replace", Event_BotPlayerReplace, EventHookMode_Post);

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientState(client);
    }

    EnableCrawling();
    StartSafePositionHistoryTimer();
}

public void OnAllPluginsLoaded()
{
    if (GetFeatureStatus(FeatureType_Capability, FEATURECAP_PLAYERRUNCMD_11PARAMS)
            != FeatureStatus_Available)
    {
        SetFailState("This plugin requires the 11-parameter OnPlayerRunCmd capability for mouse input detection.");
        return;
    }

    if (GetFeatureStatus(FeatureType_Native, "L4D_FindUseEntity") != FeatureStatus_Available
        || GetFeatureStatus(FeatureType_Native, "L4D_ReviveSurvivor") != FeatureStatus_Available
        || GetFeatureStatus(FeatureType_Native, "L4D_StopBeingRevived") != FeatureStatus_Available)
    {
        SetFailState(
            "This plugin requires Left4DHooks with L4D_FindUseEntity, L4D_ReviveSurvivor and L4D_StopBeingRevived."
        );
    }
}

public void OnMapStart()
{
    EnableCrawling();
    StartSafePositionHistoryTimer();
}

public void OnMapEnd()
{
    StopSafePositionHistoryTimer();
}

public void OnConfigsExecuted()
{
    EnableCrawling();
}

public void OnClientPutInServer(int client)
{
    ResetClientState(client);
    UpdateAllLivingSurvivorsDownTimer();
}

public void OnClientDisconnect(int client)
{
    ResetClientState(client);
    UpdateAllLivingSurvivorsDownTimer();
}

public void OnPluginEnd()
{
    StopSafePositionHistoryTimer();

    if (g_mpNoIncapRoundEnd != null)
    {
        g_mpNoIncapRoundEnd.Disable();
        delete g_mpNoIncapRoundEnd;
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        EndIncapUseMask(client, true, false);
    }
}

void SetupNoIncapRoundEndPatch(GameData gameData)
{
    g_mpNoIncapRoundEnd = MemoryPatch.CreateFromConf(gameData, PATCH_NO_INCAP_ROUND_END);
    if (g_mpNoIncapRoundEnd == null)
    {
        SetFailState("Failed to create memory patch: %s", PATCH_NO_INCAP_ROUND_END);
        return;
    }

    if (!g_mpNoIncapRoundEnd.Validate())
    {
        delete g_mpNoIncapRoundEnd;
        SetFailState("Memory patch validation failed: %s", PATCH_NO_INCAP_ROUND_END);
        return;
    }

    if (!g_mpNoIncapRoundEnd.Enable())
    {
        delete g_mpNoIncapRoundEnd;
        SetFailState("Failed to enable memory patch: %s", PATCH_NO_INCAP_ROUND_END);
        return;
    }
}

void Event_ResetRound(Event event, const char[] name, bool dontBroadcast)
{
    EnableCrawling();

    if (StrEqual(name, "round_start", false))
    {
        StartSafePositionHistoryTimer();
    }
    else
    {
        StopSafePositionHistoryTimer();
    }

    g_fAllLivingSurvivorsDownStartedAt = 0.0;

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientState(client);
    }
}

void Event_PlayerReset(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client <= 0)
    {
        return;
    }

    ResetClientState(client);
    UpdateAllLivingSurvivorsDownTimer();
}

void Event_PlayerIncapacitated(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    BeginIncapSelfReviveState(client);
    UpdateAllLivingSurvivorsDownTimer();

    if (IsBlackWhiteSurvivor(client))
    {
        return;
    }

    // Emergency teleport is triggered only by this real human ground-incap event.
    // Dominated-only states and ledge hangs never trigger a teleport.
    if (!IsFakeClient(client)
        && IsIncapacitatedSurvivor(client)
        && !IsLedgeHanging(client))
    {
        TeleportEligibleBotToIncapacitatedHuman(client);
    }
}

void Event_PlayerLedgeGrab(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    BeginLedgeSelfReviveState(client);
    UpdateAllLivingSurvivorsDownTimer();

    if (IsBlackWhiteSurvivor(client))
    {
        return;
    }

    if (!IsFakeClient(client))
    {
        PrintLedgeSelfReviveProgress(client);
    }
}

void Event_ReviveBegin(Event event, const char[] name, bool dontBroadcast)
{
    int reviver = GetClientOfUserId(event.GetInt("userid"));
    int subject = GetClientOfUserId(event.GetInt("subject"));

    SetRevivePair(reviver, subject);

    // Track only the special case where an incapacitated bot temporarily
    // removes its incap flag to perform this plugin's stationary human rescue.
    if (IsAliveSurvivorBot(reviver)
        && g_bIncapUseMaskActive[reviver]
        && IsValidNearbyIncapacitatedHuman(reviver, subject))
    {
        g_bBotReviveActive[reviver] = true;
        g_bBotReviveEndPending[reviver] = false;
        g_iBotReviveTarget[reviver] = subject;
    }
}

void Event_ReviveEnd(Event event, const char[] name, bool dontBroadcast)
{
    int reviver = GetClientOfUserId(event.GetInt("userid"));
    int subject = GetClientOfUserId(event.GetInt("subject"));

    ClearRevivePair(reviver, subject);

    if (IsAliveSurvivorBot(reviver))
    {
        if (g_bBotReviveActive[reviver]
            && g_iBotReviveTarget[reviver] == subject)
        {
            // Restore the bot's incap state immediately when the vanilla
            // revive action ends. A short deferred check distinguishes a
            // cancelled attempt from a successful revive.
            EndIncapUseMask(reviver, true, false);
            SetIncapProp(reviver, true);

            g_bBotReviveActive[reviver] = false;
            g_bBotReviveEndPending[reviver] = true;
            // Start the cancellation window at the actual end of the attempt.
            // A success event (or a revived subject detected below) clears it.
            g_fBotReviveCooldownUntil[reviver] =
                GetGameTime() + BOT_REVIVE_CANCEL_COOLDOWN_SECONDS;

            DataPack pack;
            CreateDataTimer(
                0.10,
                Timer_ResolveBotReviveEnd,
                pack,
                TIMER_FLAG_NO_MAPCHANGE
            );
            pack.WriteCell(GetClientUserId(reviver));
        }
        else
        {
            // Never apply the human E-interaction cooldown to bots.
            EndIncapUseMask(reviver, true, false);
        }
    }
    else
    {
        // Human incapacitated revivers retain their existing two-second E
        // cooldown after the vanilla interaction ends.
        EndIncapUseMask(reviver, true, true);
    }

    // If an interaction was interrupted, its incapacitated subject must remain
    // incapacitated as well.
    if (IsAliveSurvivor(subject) && IsIncapacitatedSurvivor(subject))
    {
        EndIncapUseMask(subject, true, false);
    }
}

public Action Timer_ResolveBotReviveEnd(Handle timer, DataPack pack)
{
    pack.Reset();

    int bot = GetClientOfUserId(pack.ReadCell());

    if (!IsAliveSurvivorBot(bot) || !g_bBotReviveEndPending[bot])
    {
        return Plugin_Stop;
    }

    // A matching revive_success event clears the pending state before this
    // timer runs. If the state is still pending, the bot's revive was cancelled
    // and the ten-second deadline started by Event_ReviveEnd remains active.
    g_bBotReviveEndPending[bot] = false;
    g_iBotReviveTarget[bot] = 0;

    return Plugin_Stop;
}

void Event_ReviveSuccess(Event event, const char[] name, bool dontBroadcast)
{
    int reviver = GetClientOfUserId(event.GetInt("userid"));
    int subject = GetClientOfUserId(event.GetInt("subject"));

    ClearRevivePair(reviver, subject);

    if (IsAliveSurvivorBot(reviver)
        && (g_bBotReviveActive[reviver] || g_bBotReviveEndPending[reviver])
        && g_iBotReviveTarget[reviver] == subject)
    {
        // A successful rescue also returns the bot to incap immediately, but
        // unlike a cancellation it never starts the ten-second cooldown.
        EndIncapUseMask(reviver, true, false);
        SetIncapProp(reviver, true);

        g_bBotReviveActive[reviver] = false;
        g_bBotReviveEndPending[reviver] = false;
        g_iBotReviveTarget[reviver] = 0;
        g_fBotReviveCooldownUntil[reviver] = 0.0;
    }
    else if (!IsFakeClient(reviver))
    {
        EndIncapUseMask(reviver, true, true);
    }

    if (subject > 0)
    {
        ResetLedgeSelfReviveState(subject);
        ResetIncapSelfReviveState(subject);
        EndIncapUseMask(subject, false, false);
    }

    UpdateAllLivingSurvivorsDownTimer();
}

public void L4D2_OnRevived(int client)
{
    ClearRevivePairForClient(client);
    ResetLedgeSelfReviveState(client);
    ResetIncapSelfReviveState(client);
    EndIncapUseMask(client, false, false);
    g_fIncapUseCooldownUntil[client] = 0.0;
    g_bIncapUseRequiresRelease[client] = false;
    UpdateAllLivingSurvivorsDownTimer();
}

void Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));

    TransferSafePositionState(player, bot);
    TransferLedgeSelfReviveState(player, bot);

    EndIncapUseMask(player, false, false);
    EndIncapUseMask(bot, false, false);
    UpdateAllLivingSurvivorsDownTimer();
}

void Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));

    TransferSafePositionState(bot, player);
    TransferLedgeSelfReviveState(bot, player);

    EndIncapUseMask(bot, false, false);
    EndIncapUseMask(player, false, false);
    UpdateAllLivingSurvivorsDownTimer();
}

void EnableCrawling()
{
    if (g_hAllowCrawling != null)
    {
        g_hAllowCrawling.BoolValue = true;
    }

    if (g_hCrawlSpeed != null)
    {
        g_hCrawlSpeed.IntValue = CRAWL_SPEED;
    }
}


bool IsHumanPreferenceClient(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

bool GetClientBooleanPreference(int client, const char[] preference)
{
    if (!IsHumanPreferenceClient(client)
        || GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference")
            != FeatureStatus_Available)
    {
        return false;
    }

    char value[24];
    if (!RBS_TAB_GetPreference(client, preference, value, sizeof(value)))
    {
        return false;
    }

    return StrEqual(value, "1", false)
        || StrEqual(value, "true", false)
        || StrEqual(value, "on", false);
}

public Action OnPlayerRunCmd(
    int client,
    int &buttons,
    int &impulse,
    float vel[3],
    float angles[3],
    int &weapon,
    int &subtype,
    int &cmdnum,
    int &tickcount,
    int &seed,
    int mouse[2]
)
{
    UpdateAllLivingSurvivorsDownTimer();

    if (!IsAliveSurvivor(client))
    {
        ResetLedgeSelfReviveState(client);
        ResetIncapSelfReviveState(client);
        EndIncapUseMask(client, false, false);
        return Plugin_Continue;
    }

    if (IsLedgeHanging(client))
    {
        ProcessLedgeSelfRevive(client, buttons);
    }
    else
    {
        ResetLedgeSelfReviveState(client);
    }

    bool treatingAsIncap = IsTreatingAsIncapacitated(client);
    if (treatingAsIncap && !IsLedgeHanging(client))
    {
        if (!IsControlledByInfected(client))
        {
            ProcessIncapSelfRevive(client, buttons);
        }
        else if (!IsFakeClient(client) && g_fIncapStartedAt[client] > 0.0)
        {
            // A pin can begin after player_incapacitated. Restart the human
            // mash window only after the infected releases the survivor.
            ResetIncapSelfReviveState(client);
        }
    }

    // Self-revive may have completed during this command.
    treatingAsIncap = IsTreatingAsIncapacitated(client);

    if (IsFakeClient(client))
    {
        if (treatingAsIncap)
        {
            return RunIncapacitatedBot(client, buttons, vel, angles)
                ? Plugin_Changed
                : Plugin_Continue;
        }

        EndIncapUseMask(client, false, false);
        // INCAP does not manage standing-bot AI or movement.
        return Plugin_Continue;
    }

    if (!treatingAsIncap)
    {
        EndIncapUseMask(client, false, false);
        return Plugin_Continue;
    }

    if (IsLedgeHanging(client)
        || IsControlledByInfected(client)
        || IsBeingRevived(client))
    {
        EndIncapUseMask(client, true, true);
        return Plugin_Continue;
    }

    bool usePressed = (buttons & IN_USE) != 0;
    if (!usePressed)
    {
        g_bIncapUseRequiresRelease[client] = false;
    }

    // Validate E against the original input before applying the crawl lock.
    bool validUseInput = IsStationaryIncapUseInput(buttons, vel, mouse);
    bool crawlInputChanged = false;

    if (IsIncapacitatedSurvivor(client)
        && !GetClientBooleanPreference(client, INCAP_CRAWL_PREFERENCE_KEY))
    {
        int originalButtons = buttons;
        float originalForward = vel[0];
        float originalSide = vel[1];

        buttons &= ~(IN_FORWARD | IN_BACK | IN_MOVELEFT | IN_MOVERIGHT);
        vel[0] = 0.0;
        vel[1] = 0.0;

        crawlInputChanged = buttons != originalButtons
            || originalForward != vel[0]
            || originalSide != vel[1];
    }

    // Incap Action controls only human E-use. Bot rescue AI is handled above.
    if (!GetClientBooleanPreference(client, INCAP_ACTION_PREFERENCE_KEY))
    {
        if (g_bIncapUseMaskActive[client])
        {
            EndIncapUseMask(client, true, false);
        }

        return crawlInputChanged ? Plugin_Changed : Plugin_Continue;
    }

    if (g_bIncapUseMaskActive[client])
    {
        if (!validUseInput)
        {
            EndIncapUseMask(client, true, true);
            buttons &= ~IN_USE;
            return Plugin_Changed;
        }

        // Give the engine a brief window to register the vanilla action after
        // the incap flag is cleared. Once registered, keep the mask only while
        // the revive/use action remains active.
        if (IsIncapUseActionActive(client)
            || GetGameTime() - g_fIncapUseMaskStartedAt[client]
                <= INCAP_USE_START_GRACE_SECONDS)
        {
            return Plugin_Continue;
        }

        EndIncapUseMask(client, true, true);
        buttons &= ~IN_USE;
        return Plugin_Changed;
    }

    if (g_bIncapUseRequiresRelease[client])
    {
        if (usePressed)
        {
            buttons &= ~IN_USE;
            return Plugin_Changed;
        }

        return crawlInputChanged ? Plugin_Changed : Plugin_Continue;
    }

    if (!validUseInput)
    {
        return crawlInputChanged ? Plugin_Changed : Plugin_Continue;
    }

    if (GetGameTime() < g_fIncapUseCooldownUntil[client])
    {
        // Require a fresh E press after the cooldown, not merely continued hold.
        g_bIncapUseRequiresRelease[client] = true;
        buttons &= ~IN_USE;
        return Plugin_Changed;
    }

    if (ShouldAllowNormalUse(client))
    {
        BeginIncapUseMask(client);
    }

    return crawlInputChanged ? Plugin_Changed : Plugin_Continue;
}

bool IsStationaryIncapUseInput(
    int buttons,
    const float vel[3],
    const int mouse[2]
)
{
    // E must be the only held action button during the temporary flag window.
    if ((buttons & IN_USE) == 0 || (buttons & ~IN_USE) != 0)
    {
        return false;
    }

    if (mouse[0] != 0 || mouse[1] != 0)
    {
        return false;
    }

    if (vel[0] > 1.0 || vel[0] < -1.0
        || vel[1] > 1.0 || vel[1] < -1.0)
    {
        return false;
    }

    return true;
}

bool RunIncapacitatedBot(int client, int &buttons, float vel[3], float angles[3])
{
    if (!IsTreatingAsIncapacitated(client))
    {
        return false;
    }

    if (IsBlackWhiteSurvivor(client))
    {
        EndIncapUseMask(client, true, false);
        return false;
    }

    if (IsControlledByInfected(client))
    {
        EndIncapUseMask(client, true, false);
        return false;
    }

    int originalButtons = buttons;
    float originalForward = vel[0];
    float originalSide = vel[1];

    // Incapacitated bots never crawl or navigate, including while another
    // Survivor is reviving them. They remain stationary.
    StopBotMovement(buttons, vel);

    bool changed = buttons != originalButtons
        || originalForward != vel[0]
        || originalSide != vel[1];

    if (IsBeingRevived(client))
    {
        EndIncapUseMask(client, true, false);
        return changed;
    }

    // After a cancelled rescue, keep the bot incapacitated and stationary
    // until the ten-second retry cooldown has expired.
    if (g_bBotReviveEndPending[client]
        || GetGameTime() < g_fBotReviveCooldownUntil[client])
    {
        EndIncapUseMask(client, true, false);
        int beforeUseButtons = buttons;
        buttons &= ~IN_USE;
        return changed || buttons != beforeUseButtons;
    }

    int target = GetClientReviveTarget(client);
    if (target <= 0)
    {
        target = FindNearbyIncapacitatedHuman(client, BOT_REVIVE_USE_RANGE);
    }

    if (target <= 0 || !IsValidNearbyIncapacitatedHuman(client, target))
    {
        EndIncapUseMask(client, true, false);
        int beforeUseButtons = buttons;
        buttons &= ~IN_USE;
        return changed || buttons != beforeUseButtons;
    }

    // The bot only attempts a vanilla revive when a downed human is already
    // within range. It never moves towards the target.
    AimAtClient(client, target, angles);
    buttons |= IN_USE;
    BeginIncapUseMask(client);

    return true;
}

void StartSafePositionHistoryTimer()
{
    StopSafePositionHistoryTimer();

    g_hSafePositionHistoryTimer = CreateTimer(
        SAFE_POSITION_HISTORY_INTERVAL,
        Timer_RecordSafePositions,
        _,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );
}

void StopSafePositionHistoryTimer()
{
    if (g_hSafePositionHistoryTimer != null)
    {
        delete g_hSafePositionHistoryTimer;
        g_hSafePositionHistoryTimer = null;
    }
}

public Action Timer_RecordSafePositions(Handle timer)
{
    UpdateSafePositionHistory();
    return Plugin_Continue;
}

void UpdateSafePositionHistory()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsAliveSurvivor(client)
            || IsTreatingAsIncapacitated(client)
            || IsLedgeHanging(client)
            || IsControlledByInfected(client)
            || (GetEntityFlags(client) & FL_ONGROUND) == 0)
        {
            continue;
        }

        float currentPosition[3];
        GetClientAbsOrigin(client, currentPosition);

        RecordSafePosition(client, currentPosition);
    }
}

void RecordSafePosition(int client, const float currentPosition[3])
{
    if (!g_bHasSafePositionA[client])
    {
        CopyVector(currentPosition, g_fSafePositionA[client]);
        g_bHasSafePositionA[client] = true;
        g_bNextSafePositionIsB[client] = true;
        return;
    }

    float referencePosition[3];

    if (g_bNextSafePositionIsB[client])
    {
        // A is the comparison point; only write B after enough movement.
        referencePosition[0] = g_fSafePositionA[client][0];
        referencePosition[1] = g_fSafePositionA[client][1];
        referencePosition[2] = g_fSafePositionA[client][2];

        if (GetVectorDistance(currentPosition, referencePosition)
            < SAFE_POSITION_MIN_DISTANCE)
        {
            return;
        }

        CopyVector(currentPosition, g_fSafePositionB[client]);
        g_bHasSafePositionB[client] = true;
        g_bNextSafePositionIsB[client] = false;
        return;
    }

    // B is the comparison point; only write A after enough movement.
    if (!g_bHasSafePositionB[client])
    {
        g_bNextSafePositionIsB[client] = true;
        return;
    }

    referencePosition[0] = g_fSafePositionB[client][0];
    referencePosition[1] = g_fSafePositionB[client][1];
    referencePosition[2] = g_fSafePositionB[client][2];

    if (GetVectorDistance(currentPosition, referencePosition)
        < SAFE_POSITION_MIN_DISTANCE)
    {
        return;
    }

    CopyVector(currentPosition, g_fSafePositionA[client]);
    g_bHasSafePositionA[client] = true;
    g_bNextSafePositionIsB[client] = true;
}

void CopyVector(const float source[3], float destination[3])
{
    destination[0] = source[0];
    destination[1] = source[1];
    destination[2] = source[2];
}

void TeleportEligibleBotToIncapacitatedHuman(int target)
{
    if (!IsValidHumanIncapacitatedTarget(target))
    {
        return;
    }

    float destination[3];
    if (!GetBestHistoricalTeleportPosition(target, destination))
    {
        return;
    }

    int bot = FindNearestEligibleTeleportBot(target);
    if (bot <= 0)
    {
        return;
    }

    // Revalidate both ends immediately before the single teleport action.
    if (!IsValidHumanIncapacitatedTarget(target)
        || !IsAvailableTeleportBot(bot, target))
    {
        return;
    }

    TeleportEntity(bot, destination, NULL_VECTOR, NULL_VECTOR);
}

bool IsValidHumanIncapacitatedTarget(int target)
{
    return IsAliveSurvivor(target)
        && !IsFakeClient(target)
        && GetClientBooleanPreference(target, INCAP_BOT_RESCUE_PREFERENCE_KEY)
        && IsIncapacitatedSurvivor(target)
        && !IsLedgeHanging(target)
        && !IsBlackWhiteSurvivor(target);
}

int FindNearestEligibleTeleportBot(int target)
{
    int bestBot = 0;
    float bestDistance = 99999999.0;

    float targetOrigin[3];
    GetClientAbsOrigin(target, targetOrigin);

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsAvailableTeleportBot(bot, target))
        {
            continue;
        }

        float botOrigin[3];
        GetClientAbsOrigin(bot, botOrigin);

        float distance = GetVectorDistance(botOrigin, targetOrigin);
        if (distance < bestDistance)
        {
            bestDistance = distance;
            bestBot = bot;
        }
    }

    return bestBot;
}

bool IsAvailableTeleportBot(int bot, int target)
{
    if (!IsAliveSurvivorBot(bot)
        || bot == target
        || IsLedgeHanging(bot)
        || IsControlledByInfected(bot)
        || IsBeingRevived(bot)
        || GetClientReviveTarget(bot) > 0
        || g_iRevivePartner[bot] > 0
        || g_bIncapUseMaskActive[bot]
        || g_bIncapSelfReviveTriggered[bot]
        || g_bLedgeSelfReviveTriggered[bot]
        || (IsIncapacitatedSurvivor(bot) && IsBlackWhiteSurvivor(bot)))
    {
        return false;
    }

    // Do not teleport a bot that is already close enough to the victim.
    if (IsCloseEnough(bot, target, BOT_TELEPORT_CLOSE_DISTANCE))
    {
        return false;
    }

    return true;
}

bool GetBestHistoricalTeleportPosition(int target, float destination[3])
{
    if (!IsValidHumanIncapacitatedTarget(target))
    {
        return false;
    }

    float currentOrigin[3];
    GetClientAbsOrigin(target, currentOrigin);

    float bestDistance = -1.0;
    bool found = false;

    // Choose the historical position with the greatest full 3D separation
    // from the victim, provided it clears the minimum-distance threshold.
    if (g_bHasSafePositionA[target])
    {
        float distanceA = GetVectorDistance(
            currentOrigin,
            g_fSafePositionA[target]
        );

        if (distanceA >= SAFE_POSITION_MIN_DISTANCE
            && distanceA > bestDistance)
        {
            bestDistance = distanceA;
            CopyVector(g_fSafePositionA[target], destination);
            found = true;
        }
    }

    if (g_bHasSafePositionB[target])
    {
        float distanceB = GetVectorDistance(
            currentOrigin,
            g_fSafePositionB[target]
        );

        if (distanceB >= SAFE_POSITION_MIN_DISTANCE
            && distanceB > bestDistance)
        {
            bestDistance = distanceB;
            CopyVector(g_fSafePositionB[target], destination);
            found = true;
        }
    }

    if (!found)
    {
        return false;
    }

    // Lift the saved origin slightly to avoid spawning the bot inside the floor.
    destination[2] += 5.0;
    return true;
}

int FindNearbyIncapacitatedHuman(int bot, float maxDistance)
{
    int bestTarget = 0;
    float bestDistance = maxDistance;

    float botOrigin[3];
    GetClientAbsOrigin(bot, botOrigin);

    for (int target = 1; target <= MaxClients; target++)
    {
        if (!IsValidNearbyIncapacitatedHuman(bot, target))
        {
            continue;
        }

        float targetOrigin[3];
        GetClientAbsOrigin(target, targetOrigin);

        float distance = GetVectorDistance(botOrigin, targetOrigin);
        if (distance <= bestDistance)
        {
            bestDistance = distance;
            bestTarget = target;
        }
    }

    return bestTarget;
}

bool IsValidNearbyIncapacitatedHuman(int bot, int target)
{
    if (!IsAliveSurvivorBot(bot)
        || !IsAliveSurvivor(target)
        || IsFakeClient(target)
        || !IsIncapacitatedSurvivor(target)
        || !GetClientBooleanPreference(target, INCAP_BOT_PREFERENCE_KEY)
        || IsBlackWhiteSurvivor(target)
        || IsLedgeHanging(target)
        || IsControlledByInfected(target))
    {
        return false;
    }

    int reviveOwner = GetReviveOwner(target);
    if (reviveOwner > 0 && reviveOwner != bot)
    {
        return false;
    }

    return IsCloseEnough(bot, target, BOT_REVIVE_USE_RANGE);
}

bool IsIncapUseActionActive(int client)
{
    return GetClientReviveTarget(client) > 0
        || view_as<int>(L4D2_GetPlayerUseAction(client)) != 0;
}

bool ShouldAllowNormalUse(int client)
{
    if (!IsAliveSurvivor(client) || IsBeingRevived(client))
    {
        return false;
    }

    if (GetClientReviveTarget(client) > 0
        || view_as<int>(L4D2_GetPlayerUseAction(client)) != 0)
    {
        return true;
    }

    bool wasMasked = g_bIncapUseMaskActive[client];
    if (!wasMasked)
    {
        SetIncapProp(client, false);
    }

    int entity = L4D_FindUseEntity(client, false, NORMAL_USE_RANGE);
    int player = L4D_FindUseEntity(client, true, NORMAL_USE_RANGE);

    if (!wasMasked)
    {
        SetIncapProp(client, true);
    }

    return IsValidUseTarget(client, entity)
        || IsValidUseTarget(client, player);
}

bool IsValidUseTarget(int client, int entity)
{
    if (entity <= 0 || entity == client)
    {
        return false;
    }

    if (entity <= MaxClients)
    {
        return IsAliveSurvivor(entity)
            && !IsBlackWhiteSurvivor(entity)
            && (IsIncapacitatedSurvivor(entity) || IsLedgeHanging(entity));
    }

    return IsValidEntity(entity);
}

void BeginIncapUseMask(int client)
{
    if (!IsAliveSurvivor(client) || g_bIncapUseMaskActive[client])
    {
        return;
    }

    g_bIncapUseMaskActive[client] = true;
    g_fIncapUseMaskStartedAt[client] = GetGameTime();
    SetIncapProp(client, false);
}

void EndIncapUseMask(int client, bool restore, bool applyCooldown)
{
    if (client <= 0 || client > MaxClients || !g_bIncapUseMaskActive[client])
    {
        return;
    }

    g_bIncapUseMaskActive[client] = false;
    g_fIncapUseMaskStartedAt[client] = 0.0;

    if (restore && IsAliveSurvivor(client))
    {
        SetIncapProp(client, true);

        if (applyCooldown && !IsFakeClient(client))
        {
            g_fIncapUseCooldownUntil[client] =
                GetGameTime() + INCAP_USE_COOLDOWN_SECONDS;
            g_bIncapUseRequiresRelease[client] = true;
        }
    }
}

void SetIncapProp(int client, bool incapacitated)
{
    if (client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && HasEntProp(client, Prop_Send, "m_isIncapacitated"))
    {
        SetEntProp(client, Prop_Send, "m_isIncapacitated", incapacitated ? 1 : 0, 1);
    }
}

void SetRevivePair(int reviver, int subject)
{
    if (!IsAliveSurvivor(reviver) || !IsAliveSurvivor(subject))
    {
        return;
    }

    ClearRevivePairForClient(reviver);
    ClearRevivePairForClient(subject);

    g_iRevivePartner[reviver] = subject;
    g_iRevivePartner[subject] = reviver;
}

void ClearRevivePair(int reviver, int subject)
{
    if (reviver > 0 && reviver <= MaxClients
        && g_iRevivePartner[reviver] == subject)
    {
        g_iRevivePartner[reviver] = 0;
    }

    if (subject > 0 && subject <= MaxClients
        && g_iRevivePartner[subject] == reviver)
    {
        g_iRevivePartner[subject] = 0;
    }
}

void ClearRevivePairForClient(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    int partner = g_iRevivePartner[client];
    g_iRevivePartner[client] = 0;

    if (partner > 0
        && partner <= MaxClients
        && g_iRevivePartner[partner] == client)
    {
        g_iRevivePartner[partner] = 0;
    }
}

void TransferSafePositionState(int source, int destination)
{
    if (source <= 0
        || source > MaxClients
        || destination <= 0
        || destination > MaxClients)
    {
        return;
    }

    g_bHasSafePositionA[destination] = g_bHasSafePositionA[source];
    g_bHasSafePositionB[destination] = g_bHasSafePositionB[source];
    g_bNextSafePositionIsB[destination] = g_bNextSafePositionIsB[source];

    CopyVector(g_fSafePositionA[source], g_fSafePositionA[destination]);
    CopyVector(g_fSafePositionB[source], g_fSafePositionB[destination]);

    ClearSafePositionState(source);
}

void ClearSafePositionState(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_bHasSafePositionA[client] = false;
    g_bHasSafePositionB[client] = false;
    g_bNextSafePositionIsB[client] = false;

    g_fSafePositionA[client][0] = 0.0;
    g_fSafePositionA[client][1] = 0.0;
    g_fSafePositionA[client][2] = 0.0;

    g_fSafePositionB[client][0] = 0.0;
    g_fSafePositionB[client][1] = 0.0;
    g_fSafePositionB[client][2] = 0.0;
}

void AimAtClient(int client, int target, float angles[3])
{
    float from[3];
    float to[3];
    float direction[3];

    GetClientEyePosition(client, from);
    GetClientEyePosition(target, to);
    MakeVectorFromPoints(from, to, direction);
    GetVectorAngles(direction, angles);
}

void StopBotMovement(int &buttons, float vel[3])
{
    buttons &= ~IN_FORWARD;
    buttons &= ~IN_BACK;
    buttons &= ~IN_MOVELEFT;
    buttons &= ~IN_MOVERIGHT;
    buttons &= ~IN_JUMP;

    vel[0] = 0.0;
    vel[1] = 0.0;
}

bool IsCloseEnough(int client, int target, float distance)
{
    if (!IsAliveSurvivor(client) || !IsAliveSurvivor(target))
    {
        return false;
    }

    float clientOrigin[3];
    float targetOrigin[3];

    GetClientAbsOrigin(client, clientOrigin);
    GetClientAbsOrigin(target, targetOrigin);

    return GetVectorDistance(clientOrigin, targetOrigin) <= distance;
}

int GetClientReviveTarget(int client)
{
    if (!IsAliveSurvivor(client)
        || !HasEntProp(client, Prop_Send, "m_reviveTarget"))
    {
        return 0;
    }

    int target = GetEntPropEnt(client, Prop_Send, "m_reviveTarget");
    return IsAliveSurvivor(target) ? target : 0;
}

int GetReviveOwner(int client)
{
    if (!IsAliveSurvivor(client)
        || !HasEntProp(client, Prop_Send, "m_reviveOwner"))
    {
        return 0;
    }

    int owner = GetEntPropEnt(client, Prop_Send, "m_reviveOwner");
    return IsAliveSurvivor(owner) ? owner : 0;
}

bool IsBeingRevived(int client)
{
    return GetReviveOwner(client) > 0;
}

bool IsTreatingAsIncapacitated(int client)
{
    return g_bIncapUseMaskActive[client]
        || IsIncapacitatedSurvivor(client);
}

bool IsIncapacitatedSurvivor(int client)
{
    return IsAliveSurvivor(client)
        && HasEntProp(client, Prop_Send, "m_isIncapacitated")
        && GetEntProp(client, Prop_Send, "m_isIncapacitated", 1) != 0;
}

bool AreAllLivingSurvivorsDown()
{
    bool foundLivingSurvivor = false;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsAliveSurvivor(client))
        {
            continue;
        }

        foundLivingSurvivor = true;

        // Ground-incapacitated, masked-use and ledge-hanging Survivors count as down.
        // A standing, pinned, or otherwise mobile Survivor prevents bot
        // self-revive.
        if (!IsTreatingAsIncapacitated(client) && !IsLedgeHanging(client))
        {
            return false;
        }
    }

    return foundLivingSurvivor;
}


void UpdateAllLivingSurvivorsDownTimer()
{
    if (!AreAllLivingSurvivorsDown())
    {
        g_fAllLivingSurvivorsDownStartedAt = 0.0;
        return;
    }

    if (g_fAllLivingSurvivorsDownStartedAt <= 0.0)
    {
        g_fAllLivingSurvivorsDownStartedAt = GetGameTime();
    }
}

bool IsAliveSurvivorBot(int client)
{
    return IsAliveSurvivor(client) && IsFakeClient(client);
}

bool IsAliveSurvivor(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && IsPlayerAlive(client)
        && GetClientTeam(client) == TEAM_SURVIVOR;
}

bool IsLedgeHanging(int client)
{
    return IsAliveSurvivor(client)
        && HasEntProp(client, Prop_Send, "m_isHangingFromLedge")
        && GetEntProp(client, Prop_Send, "m_isHangingFromLedge", 1) != 0;
}

bool IsControlledByInfected(int client)
{
    if (!IsAliveSurvivor(client))
    {
        return false;
    }

    if (GetFeatureStatus(
            FeatureType_Native,
            "L4D2_GetSpecialInfectedDominatingMe"
        ) == FeatureStatus_Available)
    {
        if (L4D2_GetSpecialInfectedDominatingMe(client) > 0)
        {
            return true;
        }
    }

    return GetDominatingInfectedFromSendProps(client) > 0;
}

int GetDominatingInfectedFromSendProps(int client)
{
    int attacker = GetSendPropEntityOrDefault(client, "m_pummelAttacker", -1);
    if (attacker > 0)
    {
        return attacker;
    }

    attacker = GetSendPropEntityOrDefault(client, "m_carryAttacker", -1);
    if (attacker > 0)
    {
        return attacker;
    }

    attacker = GetSendPropEntityOrDefault(client, "m_pounceAttacker", -1);
    if (attacker > 0)
    {
        return attacker;
    }

    attacker = GetSendPropEntityOrDefault(client, "m_tongueOwner", -1);
    if (attacker > 0)
    {
        return attacker;
    }

    return GetSendPropEntityOrDefault(client, "m_jockeyAttacker", -1);
}

int GetSendPropEntityOrDefault(int client, const char[] prop, int defaultValue)
{
    if (IsAliveSurvivor(client) && HasEntProp(client, Prop_Send, prop))
    {
        return GetEntPropEnt(client, Prop_Send, prop);
    }

    return defaultValue;
}

void BeginLedgeSelfReviveState(int client)
{
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    // Black and white survivors cannot enter the ledge self-revive system.
    // Do this before the hint/counter state is created.
    if (IsBlackWhiteSurvivor(client))
    {
        ResetLedgeSelfReviveState(client);
        return;
    }

    float now = GetGameTime();

    g_fLedgeGrabStartedAt[client] = now;
    g_iLedgeJumpPresses[client] = 0;
    g_bLedgeJumpHeld[client] = false;
    g_bLedgeSelfReviveTriggered[client] = false;
    g_bLedgeSelfReviveMashEnabled[client] = false;
    g_fNextLedgeDecayAt[client] = now + LEDGE_HUMAN_DECAY_INTERVAL;
}

void ResetLedgeSelfReviveState(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_fLedgeGrabStartedAt[client] = 0.0;
    g_iLedgeJumpPresses[client] = 0;
    g_bLedgeJumpHeld[client] = false;
    g_bLedgeSelfReviveTriggered[client] = false;
    g_bLedgeSelfReviveMashEnabled[client] = false;
    g_fNextLedgeDecayAt[client] = 0.0;
}

void TransferLedgeSelfReviveState(int fromClient, int toClient)
{
    if (fromClient <= 0
        || fromClient > MaxClients
        || toClient <= 0
        || toClient > MaxClients)
    {
        return;
    }

    g_fLedgeGrabStartedAt[toClient] = g_fLedgeGrabStartedAt[fromClient];
    g_iLedgeJumpPresses[toClient] = g_iLedgeJumpPresses[fromClient];
    g_bLedgeJumpHeld[toClient] = false;
    g_bLedgeSelfReviveTriggered[toClient] =
        g_bLedgeSelfReviveTriggered[fromClient];
    g_bLedgeSelfReviveMashEnabled[toClient] =
        g_bLedgeSelfReviveMashEnabled[fromClient];
    g_fNextLedgeDecayAt[toClient] = g_fNextLedgeDecayAt[fromClient];

    ResetLedgeSelfReviveState(fromClient);
}

void ProcessLedgeSelfRevive(int client, int buttons)
{
    if (!IsLedgeHanging(client)
        || g_bLedgeSelfReviveTriggered[client])
    {
        return;
    }

    // Black and white survivors cannot use ledge mash/self revive again.
    if (IsBlackWhiteSurvivor(client))
    {
        return;
    }

    if (g_fLedgeGrabStartedAt[client] <= 0.0)
    {
        BeginLedgeSelfReviveState(client);

        if (!IsFakeClient(client))
        {
            PrintLedgeSelfReviveProgress(client);
        }
    }

    // Give the default hint text one second to appear before accepting mash input.
    // This prevents the first SPACE presses from fighting the hint display.
    if (!g_bLedgeSelfReviveMashEnabled[client]
        && (GetGameTime() - g_fLedgeGrabStartedAt[client]) >= LEDGE_SELF_REVIVE_MASH_DELAY)
    {
        g_bLedgeSelfReviveMashEnabled[client] = true;
    }

    if (IsFakeClient(client))
    {
        if (IsBlackWhiteSurvivor(client)
            || !AreAllLivingSurvivorsDown()
            || g_fAllLivingSurvivorsDownStartedAt <= 0.0)
        {
            return;
        }

        if ((GetGameTime() - g_fAllLivingSurvivorsDownStartedAt)
            >= LEDGE_BOT_SELF_REVIVE_SECONDS)
        {
            PerformLedgeSelfRevive(client);
        }

        return;
    }

    if (!GetClientBooleanPreference(client, INCAP_AUTO_REVIVE_PREFERENCE_KEY))
    {
        return;
    }

    ApplyLedgeJumpDecay(client);

    bool jumpDown = (buttons & IN_JUMP) != 0;

    if (jumpDown && !g_bLedgeJumpHeld[client] && g_bLedgeSelfReviveMashEnabled[client])
    {
        g_iLedgeJumpPresses[client]++;
        if (g_iLedgeJumpPresses[client] >= LEDGE_HUMAN_JUMP_PRESSES)
        {
            PerformLedgeSelfRevive(client);
            return;
        }

        PrintLedgeSelfReviveProgress(client);
    }

    g_bLedgeJumpHeld[client] = jumpDown;
}

void ApplyLedgeJumpDecay(int client)
{
    if (client <= 0
        || client > MaxClients
        || IsFakeClient(client)
        || !IsLedgeHanging(client)
        || g_fNextLedgeDecayAt[client] <= 0.0)
    {
        return;
    }

    float now = GetGameTime();
    bool changed = false;

    /*
     * Drain one stored jump every 0.30 seconds. Use a loop so server hitching
     * cannot let a player preserve progress that should already have decayed.
     */
    while (now >= g_fNextLedgeDecayAt[client])
    {
        if (g_iLedgeJumpPresses[client] > 0)
        {
            g_iLedgeJumpPresses[client]--;
            changed = true;
        }

        g_fNextLedgeDecayAt[client] += LEDGE_HUMAN_DECAY_INTERVAL;
    }

    if (changed)
    {
        PrintLedgeSelfReviveProgress(client);
    }
}

void PerformLedgeSelfRevive(int client)
{
    if (!IsLedgeHanging(client)
        || g_bLedgeSelfReviveTriggered[client])
    {
        return;
    }

    g_bLedgeSelfReviveTriggered[client] = true;

    if (IsBeingRevived(client))
    {
        L4D_StopBeingRevived(client, false);
    }

    ApplySelfReviveBlackWhite(client);
    L4D_ReviveSurvivor(client);
}

void PrintLedgeSelfReviveProgress(int client)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || IsFakeClient(client)
        || !GetClientBooleanPreference(client, INCAP_AUTO_REVIVE_PREFERENCE_KEY))
    {
        return;
    }

    PrintHintText(
        client,
        "%T",
        "Incap_SelfReviveProgress",
        client,
        g_iLedgeJumpPresses[client],
        LEDGE_HUMAN_JUMP_PRESSES
    );
}

bool IsSurvivorDominated(int client)
{
    if (client <= 0 || client > MaxClients || !IsClientInGame(client))
    {
        return false;
    }

    if (GetFeatureStatus(FeatureType_Native, "L4D2_GetSpecialInfectedDominatingMe") == FeatureStatus_Available)
    {
        if (L4D2_GetSpecialInfectedDominatingMe(client) > 0)
        {
            return true;
        }
    }

    return GetDominatingInfectedFromSendProps(client) > 0;
}

void BeginIncapSelfReviveState(int client)
{
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    // Dominated survivors cannot enter the self-revive mash system.
    if (IsSurvivorDominated(client) || IsBlackWhiteSurvivor(client))
    {
        ResetIncapSelfReviveState(client);
        return;
    }

    g_fIncapStartedAt[client] = GetGameTime();
    g_iIncapJumpPresses[client] = 0;
    g_bIncapJumpHeld[client] = false;
    g_bIncapSelfReviveTriggered[client] = false;
    g_bIncapSelfReviveMashEnabled[client] = false;
    g_bIncapPromptsShown[client] = false;
    g_fNextIncapDecayAt[client] = GetGameTime() + INCAP_HUMAN_DECAY_INTERVAL;
}

void ResetIncapSelfReviveState(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_fIncapStartedAt[client] = 0.0;
    g_iIncapJumpPresses[client] = 0;
    g_bIncapJumpHeld[client] = false;
    g_bIncapSelfReviveTriggered[client] = false;
    g_bIncapSelfReviveMashEnabled[client] = false;
    g_bIncapPromptsShown[client] = false;
    g_fNextIncapDecayAt[client] = 0.0;
}

void ApplySelfReviveBlackWhite(int client)
{
    if (client <= 0
        || !IsClientInGame(client)
        || !HasEntProp(client, Prop_Send, "m_currentReviveCount"))
    {
        return;
    }

    ConVar maxIncaps = FindConVar("survivor_max_incapacitated_count");
    int maxCount = 2;

    if (maxIncaps != null)
    {
        maxCount = maxIncaps.IntValue;
    }

    SetEntProp(client, Prop_Send, "m_currentReviveCount", maxCount);

    if (HasEntProp(client, Prop_Send, "m_bIsOnThirdStrike"))
    {
        SetEntProp(client, Prop_Send, "m_bIsOnThirdStrike", 1);
    }
}

bool IsBlackWhiteSurvivor(int client)
{
    if (client <= 0
        || !IsClientInGame(client)
        || !HasEntProp(client, Prop_Send, "m_currentReviveCount"))
    {
        return false;
    }

    ConVar maxIncaps = FindConVar("survivor_max_incapacitated_count");
    int maxCount = 2;

    if (maxIncaps != null)
    {
        maxCount = maxIncaps.IntValue;
    }

    return GetEntProp(client, Prop_Send, "m_currentReviveCount") >= maxCount;
}

void ProcessIncapSelfRevive(int client, int buttons)
{
    if (!IsTreatingAsIncapacitated(client)
        || g_bIncapSelfReviveTriggered[client])
    {
        return;
    }

    // A Survivor already on black-and-white cannot survive another incap.
    if (IsBlackWhiteSurvivor(client))
    {
        return;
    }

    // Dominated survivors cannot use incap mash while controlled by SI.
    if (IsSurvivorDominated(client))
    {
        ResetIncapSelfReviveState(client);
        return;
    }

    float now = GetGameTime();

    if (IsFakeClient(client))
    {
        // Do not interrupt a bot's active vanilla revive interaction.
        if (GetClientReviveTarget(client) > 0
            || IsBeingRevived(client)
            || view_as<int>(L4D2_GetPlayerUseAction(client)) != 0)
        {
            return;
        }

        // Bot self-revive is always enabled, but its shared countdown begins
        // only when every living Survivor is incapacitated or hanging.
        if (!AreAllLivingSurvivorsDown()
            || g_fAllLivingSurvivorsDownStartedAt <= 0.0)
        {
            return;
        }

        if (now - g_fAllLivingSurvivorsDownStartedAt >= INCAP_BOT_SELF_REVIVE_SECONDS)
        {
            g_bIncapSelfReviveTriggered[client] = true;
            EndIncapUseMask(client, true, false);
            ApplySelfReviveBlackWhite(client);
            L4D_ReviveSurvivor(client);
        }

        return;
    }

    // Human self-revive is controlled by the player's TAB preference.
    if (!GetClientBooleanPreference(client, INCAP_AUTO_REVIVE_PREFERENCE_KEY))
    {
        return;
    }

    // Human mash progress is only processed while the real incap flag is set.
    // A temporary E-use mask must not count as another self-revive window.
    if (!IsIncapacitatedSurvivor(client))
    {
        return;
    }

    // A Hunter/Charger/etc. can cause the incap event while still pinning
    // the survivor. That event may have left all self-revive timers at zero.
    // Initialize here on the first eligible command after release.
    if (g_fIncapStartedAt[client] <= 0.0 || g_fNextIncapDecayAt[client] <= 0.0)
    {
        BeginIncapSelfReviveState(client);
        if (g_fIncapStartedAt[client] <= 0.0 || g_fNextIncapDecayAt[client] <= 0.0)
        {
            return;
        }
        now = GetGameTime();
    }

    // Keep the short grace period for domination sendprops to settle.
    // Deliver the prompts once per initialized window, not every command.
    if (!g_bIncapPromptsShown[client]
        && now - g_fIncapStartedAt[client] >= INCAP_PROMPT_DELAY)
    {
        g_bIncapPromptsShown[client] = true;
        PrintIncapHelp(client);
        PrintIncapSelfReviveProgress(client);
    }

    if (!g_bIncapSelfReviveMashEnabled[client]
        && now - g_fIncapStartedAt[client] >= INCAP_SELF_REVIVE_MASH_DELAY)
    {
        g_bIncapSelfReviveMashEnabled[client] = true;
    }

    if (!g_bIncapSelfReviveMashEnabled[client])
    {
        g_bIncapJumpHeld[client] = (buttons & IN_JUMP) != 0;
        return;
    }

    ApplyIncapJumpDecay(client);

    bool jumpDown = (buttons & IN_JUMP) != 0;

    if (jumpDown && !g_bIncapJumpHeld[client])
    {
        g_iIncapJumpPresses[client]++;

        if (g_iIncapJumpPresses[client] >= INCAP_HUMAN_JUMP_PRESSES)
        {
            g_bIncapSelfReviveTriggered[client] = true;
            ApplySelfReviveBlackWhite(client);
            L4D_ReviveSurvivor(client);
            return;
        }

        PrintIncapSelfReviveProgress(client);
    }

    g_bIncapJumpHeld[client] = jumpDown;
}

void ApplyIncapJumpDecay(int client)
{
    float now = GetGameTime();

    while (now >= g_fNextIncapDecayAt[client])
    {
        if (g_iIncapJumpPresses[client] > 0)
        {
            g_iIncapJumpPresses[client]--;
            PrintIncapSelfReviveProgress(client);
        }

        g_fNextIncapDecayAt[client] += INCAP_HUMAN_DECAY_INTERVAL;
    }
}

void PrintIncapSelfReviveProgress(int client)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || IsFakeClient(client)
        || !IsIncapacitatedSurvivor(client)
        || IsLedgeHanging(client)
        || IsSurvivorDominated(client)
        || g_fIncapStartedAt[client] <= 0.0
        || !GetClientBooleanPreference(client, INCAP_AUTO_REVIVE_PREFERENCE_KEY))
    {
        return;
    }

    PrintHintText(
        client,
        "%T",
        "Incap_SelfReviveProgress",
        client,
        g_iIncapJumpPresses[client],
        INCAP_HUMAN_JUMP_PRESSES
    );
}

void PrintIncapHelp(int client)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || IsFakeClient(client)
        || !IsIncapacitatedSurvivor(client)
        || IsLedgeHanging(client)
        || IsSurvivorDominated(client)
        || g_fIncapStartedAt[client] <= 0.0
        || !GetClientBooleanPreference(client, INCAP_AUTO_REVIVE_PREFERENCE_KEY))
    {
        return;
    }

    CPrintToChatEx(client, client, "%s %T", CHAT_PREFIX, "Incap_Help", client);
}

void ResetClientState(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    ClearRevivePairForClient(client);
    EndIncapUseMask(client, false, false);
    g_bBotReviveActive[client] = false;
    g_bBotReviveEndPending[client] = false;
    g_iBotReviveTarget[client] = 0;
    g_fBotReviveCooldownUntil[client] = 0.0;
    g_fIncapUseCooldownUntil[client] = 0.0;
    g_bIncapUseRequiresRelease[client] = false;
    g_fIncapUseMaskStartedAt[client] = 0.0;

    ResetLedgeSelfReviveState(client);
    ResetIncapSelfReviveState(client);
    ClearSafePositionState(client);
}

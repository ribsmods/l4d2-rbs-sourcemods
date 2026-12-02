#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS RANK - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. Use l4d2_rbs_pdata as the source for connected-player membership, rank and total points.
 * 6. Write plugin activity to logs/l4d2_rbs_rank.log.
 * 7. Use native SourceMod phrase files for all player-facing text in the 12 standard RBS languages.
 * 8. Use %T with the actual recipient; keep logs in English and never use runtime LibreTranslate for fixed messages.
 * 9. Keep the L4D chat colors and send localized chat through MultiColors C_SayText2 (USERMSG_BLOCKHOOKS).
 * 10. Do not duplicate l4d2_rbs_announce's saferoom membership roster. This plugin owns only rank, bounty and payout displays.
 */

// Version 1.14 - Weight final payout health by each human player's earned participation.
//                Resolve AFK players to their idle bot so their body health contributes
//                proportionally; keep Bounty-generation health active-human-only.
//                Update payout expressions, roster wording and payout logs.
// Version 1.13 - Expand !rank into the main ranking panel: show connected-player ranks first,
//                then selectable Rank refresh, Bounty, Other Players' Rank and Top 10 options.
//                Keep the standalone !rankmenu command and remove the automatic Bounty chat dump
//                when opening !rank; Bounty details are shown only when selected.
// Version 1.12 - Apply alive/Survivor/not-AFK eligibility only when participation events
//                are earned. Preserve each player's accumulated participation if they later
//                die, go AFK or switch teams, and pay connected humans who earned participation
//                even when inactive at round end. Keep the server-rate modifier removed.
// Version 1.11 - Count participation only while a human Survivor is alive and not AFK;
//                initially require the same eligibility for final payouts. Remove the server-rate
//                payout modifier and all related calculations, messages and log fields.
//                Preserve the existing Bounty, health, time, SQL and localization behavior.
// Version 1.10 - Native SourceMod localization for chat, rank panels and menus in 12 languages.
//                Preserve scoring, numeric precision and SQL; bypass chat hooks.
// Version 1.08 - Remove all internal Survivor friendly-fire detection and punishment hooks.
//                Expose RBSRank_AddPayoutReduction(client, amount, immediatePunishment) so
//                other plugins decide responsibility and Rank only applies the requested
//                payout reduction plus the existing optional immediate point punishment.
//                Rename payout displays/log fields to generic reduction wording.
// Version 1.06 - Fix SQL point-update log formatting: the signed integer format previously
//                corrupted later log arguments, producing bad reason/affected_rows output.
//                Use standard %d formatting so committed/no-row SQL logs are accurate.
// Version 1.05 - Make permanent point writes update-only: never create a player row from a
//                payout/punishment path and do not re-check pdata membership at payout time.
//                A missing stats row simply affects 0 rows and receives no points.
//                Stop the scoring window after a successful round payout.
// Version 1.04 - Treat each valid Special/Tank/Witch kill as one squad Point Event whose
//                bounty value is calculated by the existing Point rules, rather than forcing
//                an unconditional base point outside those rules. Clarify this in POINT logs.
//                Keep automatic bounty chat on rank only; rankmenu now opens the menu directly.
// Version 1.03 - Guarantee a base +1 bounty point for every valid Special/Tank/Witch kill,
//                while keeping the existing eligible weapon/health bonus additive and logging
//                base, bonus and total point values for each immediate kill.
//                Show bounty chat with rank/rankmenu and add a localized old-style rank menu
//                for Rank, Bounty, Other Players' Rank and Top 10.
// Version 1.02 - Remove duplicate Left4DHooks weapon-upgrade flag definitions and the unused
//                FormatRankSummaryLine client parameter to produce a warning-free source build.
// Version 1.01 - Create missing eligible player rows using the proven legacy stats flow before DB updates.
//                Refresh player name/IP metadata and make point writes safe when the row did not exist yet.
// Version 1.00 - Initial shared Bounty/Bonus/Participation/Payout rank system.

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <multicolors>
#include <left4dhooks>
#include <l4d2_rbs_pdata>

#define PLUGIN_VERSION "1.14"
#define STATS_DATABASE_CONFIG "l4dstats"
#define STATS_POINTS_COLUMN "points_realism"
#define STATS_GAMEMODE_REALISM 2
#define PLAYER_DB_INIT_DELAY 1.0
#define PLAYER_DB_RETRY_DELAY 3.0
#define PLAYER_DB_MAX_RETRIES 10

#define TEAM_SURVIVOR  2
#define TEAM_INFECTED  3

#define ZCLASS_TANK 8

#define EVENT_BUDGET_SPECIAL_INFECTED 20
#define EVENT_BUDGET_TANK 2
#define EVENT_BUDGET_WITCH 2

#define COMMON_WINDOW_SECONDS 30.0
#define CLOCK_INTERVAL 0.25
#define BONUS_THRESHOLD 5.0
#define WEAPON_WEIGHT_T1 5
#define WEAPON_WEIGHT_T2 2
#define WEAPON_WEIGHT_T3 1
#define TIME_REDUCTION_PER_MINUTE 0.04
#define IMMEDIATE_PUNISH_WEIGHT 2.0
#define MAX_LOG_MESSAGE 768
#define CHAT_SEPARATOR_LENGTH 64

#define L4D2_WEAPON_ID_MOLOTOV 13
#define L4D2_WEAPON_ID_INCENDIARY_AMMO 30
#define L4D2_WEAPON_ID_EXPLOSIVE_AMMO 31

enum PrimaryTier
{
    PrimaryTier_None = 0,
    PrimaryTier_T1,
    PrimaryTier_T2,
    PrimaryTier_T3,
    PrimaryTier_Other
};

public Plugin myinfo =
{
    name = "l4d2_rbs_rank",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

Database g_hStatsDatabase = null;
bool g_bStatsConnectPending = false;
char g_sStatsDatabasePrefix[64];
char g_sLogPath[PLATFORM_MAX_PATH];

char g_sTotalPointsExpression[1024] = "points + points_survivors + points_infected + points_realism + points_survival + points_scavenge_survivors + points_scavenge_infected + points_realism_survivors + points_realism_infected + points_mutations";

Handle g_hClockTimer = null;
float g_fLastClockAt = 0.0;
float g_fActiveMapSeconds = 0.0;
float g_fCommonWindowElapsed = 0.0;
float g_fBounty = 0.0;
bool g_bScoringWindowOpen = false;
bool g_bRoundPayoutDone = false;
int g_iTotalParticipationCount = 0;
int g_iSpecialInfectedEvents = 0;
int g_iTankEvents = 0;
int g_iWitchEvents = 0;

bool g_bAfk[MAXPLAYERS + 1];
int g_iAfkBotUserId[MAXPLAYERS + 1];
bool g_bEverActiveThisRound[MAXPLAYERS + 1];
int g_iParticipationCount[MAXPLAYERS + 1];
float g_fPlayerPayoutReduction[MAXPLAYERS + 1];
bool g_bCommonQualified[MAXPLAYERS + 1];
bool g_bOtherPlayersReturnToMainPanel[MAXPLAYERS + 1];
float g_fCommonPointValue[MAXPLAYERS + 1];
float g_fRecentSpecialAmmoShotAt[MAXPLAYERS + 1];

bool g_bPlayerDbInitialized[MAXPLAYERS + 1];
bool g_bPlayerDbInitPending[MAXPLAYERS + 1];
int g_iPlayerDbInitRetries[MAXPLAYERS + 1];

// External API:
// native bool RBSRank_AddPayoutReduction(int client, float amount, bool immediatePunishment);
// amount is a 0.0-1.0 payout reduction increment. Rank does not classify the reason.
public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    RegPluginLibrary("l4d2_rbs_rank");
    CreateNative("RBSRank_AddPayoutReduction", Native_AddPayoutReduction);
    return APLRes_Success;
}

public void OnPluginStart()
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    LoadTranslations("l4d2_rbs_rank.phrases");

    BuildPath(Path_SM, g_sLogPath, sizeof(g_sLogPath), "logs/l4d2_rbs_rank.log");

    RegConsoleCmd("sm_rank", Command_Rank);
    RegConsoleCmd("sm_rankmenu", Command_RankMenu);
    RegConsoleCmd("sm_top10", Command_Top10);
    RegConsoleCmd("sm_bounty", Command_Bounty);
    AddCommandListener(Command_Say, "say");
    AddCommandListener(Command_Say, "say_team");

    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("map_transition", Event_SuccessfulRoundEnd, EventHookMode_PostNoCopy);
    HookEventEx("finale_vehicle_leaving", Event_SuccessfulRoundEnd, EventHookMode_PostNoCopy);
    HookEventEx("finale_win", Event_SuccessfulRoundEnd, EventHookMode_PostNoCopy);

    HookEvent("infected_death", Event_InfectedDeath, EventHookMode_Post);
    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("witch_killed", Event_WitchKilled, EventHookMode_Post);

    HookEvent("player_bot_replace", Event_PlayerBotReplace, EventHookMode_Post);
    HookEvent("bot_player_replace", Event_BotPlayerReplace, EventHookMode_Post);

    ReadStatsDatabasePrefix();
    ConnectStatsDatabase();
    ResetRoundState();

    g_hClockTimer = CreateTimer(CLOCK_INTERVAL, Timer_Clock, _, TIMER_REPEAT);
    RequestFrame(Frame_RebuildAfkState);

    WriteRankLog("PLUGIN", "Loaded l4d2_rbs_rank version %s.", PLUGIN_VERSION);
}

public void OnPluginEnd()
{
    if (g_hClockTimer != null)
    {
        delete g_hClockTimer;
        g_hClockTimer = null;
    }

    if (g_hStatsDatabase != null)
    {
        delete g_hStatsDatabase;
        g_hStatsDatabase = null;
    }
}

public void OnConfigsExecuted()
{
    ReadStatsDatabasePrefix();
    ConnectStatsDatabase();
}

public void OnMapStart()
{
    ResetRoundState();
    ReadStatsDatabasePrefix();
    ConnectStatsDatabase();
    RequestFrame(Frame_RebuildAfkState);
}

public void OnClientPutInServer(int client)
{
    ResetClientRoundState(client);
    ResetClientDatabaseState(client);
    g_bOtherPlayersReturnToMainPanel[client] = false;
    RequestFrame(Frame_RebuildAfkState);
}

public void OnClientPostAdminCheck(int client)
{
    if (client < 1 || client > MaxClients || IsFakeClient(client))
    {
        return;
    }

    CreateTimer(
        PLAYER_DB_INIT_DELAY,
        Timer_InitializeStatsPlayer,
        GetClientUserId(client),
        TIMER_FLAG_NO_MAPCHANGE);
}

public void OnClientDisconnect(int client)
{
    ResetClientRoundState(client);
    ResetClientDatabaseState(client);
    g_bAfk[client] = false;
    g_iAfkBotUserId[client] = 0;
    g_bOtherPlayersReturnToMainPanel[client] = false;
}

void ResetClientDatabaseState(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_bPlayerDbInitialized[client] = false;
    g_bPlayerDbInitPending[client] = false;
    g_iPlayerDbInitRetries[client] = 0;
}

void ResetEventBudgets()
{
    g_iSpecialInfectedEvents = 0;
    g_iTankEvents = 0;
    g_iWitchEvents = 0;
}

void ResetRoundState()
{
    g_fBounty = 0.0;
    g_fActiveMapSeconds = 0.0;
    g_fCommonWindowElapsed = 0.0;
    g_fLastClockAt = GetGameTime();
    g_bScoringWindowOpen = false;
    g_bRoundPayoutDone = false;
    g_iTotalParticipationCount = 0;
    ResetEventBudgets();

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientRoundState(client);
    }
}

void ResetClientRoundState(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_bEverActiveThisRound[client] = false;
    g_iParticipationCount[client] = 0;
    g_fPlayerPayoutReduction[client] = 0.0;
    g_bCommonQualified[client] = false;
    g_fCommonPointValue[client] = 0.0;
    g_fRecentSpecialAmmoShotAt[client] = 0.0;
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ResetRoundState();
    RequestFrame(Frame_RebuildAfkState);
    WriteRankLog("ROUND", "Round state reset.");
}

public void Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));

    if (!IsHumanClient(player))
    {
        return;
    }

    g_bAfk[player] = true;
    g_iAfkBotUserId[player] = bot > 0 ? GetClientUserId(bot) : 0;
}

public void Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    if (!IsHumanClient(player))
    {
        return;
    }

    g_bAfk[player] = false;
    g_iAfkBotUserId[player] = 0;
}

public void Frame_RebuildAfkState(any data)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsHumanClient(client))
        {
            continue;
        }

        int bot = FindIdleBotForHuman(client);
        if (bot > 0)
        {
            g_bAfk[client] = true;
            g_iAfkBotUserId[client] = GetClientUserId(bot);
        }
        else if (GetClientTeam(client) == TEAM_SURVIVOR)
        {
            g_bAfk[client] = false;
            g_iAfkBotUserId[client] = 0;
        }
    }
}

int FindIdleBotForHuman(int client)
{
    if (!IsHumanClient(client))
    {
        return 0;
    }

    int playerUserId = GetClientUserId(client);
    if (playerUserId <= 0)
    {
        return 0;
    }

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsClientInGame(bot)
            || !IsFakeClient(bot)
            || GetClientTeam(bot) != TEAM_SURVIVOR
            || !HasEntProp(bot, Prop_Send, "m_humanSpectatorUserID"))
        {
            continue;
        }

        if (GetEntProp(bot, Prop_Send, "m_humanSpectatorUserID") == playerUserId)
        {
            return bot;
        }
    }

    return 0;
}

bool IsHumanClient(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

bool IsSurvivorClient(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == TEAM_SURVIVOR;
}

bool IsActiveHumanSurvivor(int client)
{
    return IsHumanClient(client)
        && GetClientTeam(client) == TEAM_SURVIVOR
        && IsPlayerAlive(client)
        && !g_bAfk[client];
}

public Action Timer_Clock(Handle timer)
{
    UpdateClockState();
    return Plugin_Continue;
}

void UpdateClockState()
{
    float now = GetGameTime();
    float delta = now - g_fLastClockAt;

    if (delta < 0.0 || delta > 2.0)
    {
        delta = 0.0;
    }

    if (g_bRoundPayoutDone)
    {
        g_bScoringWindowOpen = false;
        g_fLastClockAt = now;
        return;
    }

    bool shouldOpen = ShouldScoringWindowBeOpen();

    if (g_bScoringWindowOpen && shouldOpen && delta > 0.0)
    {
        g_fActiveMapSeconds += delta;
        g_fCommonWindowElapsed += delta;

        while (g_fCommonWindowElapsed >= COMMON_WINDOW_SECONDS)
        {
            g_fCommonWindowElapsed -= COMMON_WINDOW_SECONDS;
            FinalizeCommonWindow();
        }
    }

    g_bScoringWindowOpen = shouldOpen;
    g_fLastClockAt = now;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsActiveHumanSurvivor(client))
        {
            g_bEverActiveThisRound[client] = true;
        }
    }
}

bool ShouldScoringWindowBeOpen()
{
    int humanBodies = 0;

    for (int human = 1; human <= MaxClients; human++)
    {
        if (!IsHumanClient(human))
        {
            continue;
        }

        int body = 0;

        if (g_bAfk[human])
        {
            body = FindIdleBotForHuman(human);
        }
        else if (GetClientTeam(human) == TEAM_SURVIVOR)
        {
            body = human;
        }

        if (body <= 0 || !IsSurvivorClient(body) || !IsPlayerAlive(body))
        {
            continue;
        }

        humanBodies++;

        if (IsClientInFirstCheckpoint(body))
        {
            return false;
        }
    }

    return humanBodies > 0;
}

bool IsClientInFirstCheckpoint(int client)
{
    if (!IsSurvivorClient(client) || !IsPlayerAlive(client))
    {
        return false;
    }

    if (GetFeatureStatus(FeatureType_Native, "L4D_IsPositionInFirstCheckpoint") == FeatureStatus_Available)
    {
        float position[3];
        GetClientAbsOrigin(client, position);
        return L4D_IsPositionInFirstCheckpoint(position);
    }

    if (HasEntProp(client, Prop_Send, "m_isInCheckpoint"))
    {
        return GetEntProp(client, Prop_Send, "m_isInCheckpoint") != 0;
    }

    return false;
}

float GetPermanentHealthFactor(int client)
{
    if (!IsSurvivorClient(client) || !IsPlayerAlive(client))
    {
        return 0.0;
    }

    if (HasEntProp(client, Prop_Send, "m_isIncapacitated")
        && GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0)
    {
        return 0.0;
    }

    int health = GetClientHealth(client);
    if (health < 0)
    {
        health = 0;
    }
    else if (health > 100)
    {
        health = 100;
    }

    return float(health) / 100.0;
}

float GetCombinedActiveHealth()
{
    float total = 0.0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsActiveHumanSurvivor(client))
        {
            continue;
        }

        total += GetPermanentHealthFactor(client);
    }

    return total;
}

bool HasMagnumSecondary(int client)
{
    if (!IsSurvivorClient(client))
    {
        return false;
    }

    int secondary = GetPlayerWeaponSlot(client, 1);
    if (secondary <= MaxClients || !IsValidEntity(secondary))
    {
        return false;
    }

    char classname[64];
    GetEntityClassname(secondary, classname, sizeof(classname));
    return StrEqual(classname, "weapon_pistol_magnum", false);
}

int GetPrimaryWeaponEntity(int client)
{
    if (!IsSurvivorClient(client))
    {
        return -1;
    }

    int primary = GetPlayerWeaponSlot(client, 0);
    if (primary <= MaxClients || !IsValidEntity(primary))
    {
        return -1;
    }

    return primary;
}

bool HasSpecialAmmoLoaded(int client)
{
    int primary = GetPrimaryWeaponEntity(client);
    if (primary <= MaxClients || !IsValidEntity(primary))
    {
        return false;
    }

    if (!HasEntProp(primary, Prop_Send, "m_nUpgradedPrimaryAmmoLoaded"))
    {
        return false;
    }

    int loaded = GetEntProp(primary, Prop_Send, "m_nUpgradedPrimaryAmmoLoaded");
    if (loaded <= 0)
    {
        return false;
    }

    if (!HasEntProp(primary, Prop_Send, "m_upgradeBitVec"))
    {
        return true;
    }

    int upgrades = GetEntProp(primary, Prop_Send, "m_upgradeBitVec");
    return (upgrades & (L4D2_WEPUPGFLAG_INCENDIARY | L4D2_WEPUPGFLAG_EXPLOSIVE)) != 0;
}

PrimaryTier GetPrimaryTier(int client)
{
    int primary = GetPrimaryWeaponEntity(client);
    if (primary <= MaxClients || !IsValidEntity(primary))
    {
        return PrimaryTier_None;
    }

    char classname[64];
    GetEntityClassname(primary, classname, sizeof(classname));

    if (StrEqual(classname, "weapon_smg", false)
        || StrEqual(classname, "weapon_smg_silenced", false)
        || StrEqual(classname, "weapon_pumpshotgun", false)
        || StrEqual(classname, "weapon_shotgun_chrome", false))
    {
        return PrimaryTier_T1;
    }

    if (StrEqual(classname, "weapon_autoshotgun", false)
        || StrEqual(classname, "weapon_shotgun_spas", false)
        || StrEqual(classname, "weapon_rifle", false)
        || StrEqual(classname, "weapon_rifle_ak47", false)
        || StrEqual(classname, "weapon_rifle_desert", false)
        || StrEqual(classname, "weapon_hunting_rifle", false)
        || StrEqual(classname, "weapon_sniper_military", false))
    {
        return PrimaryTier_T2;
    }

    if (StrEqual(classname, "weapon_grenade_launcher", false)
        || StrEqual(classname, "weapon_rifle_m60", false))
    {
        return PrimaryTier_T3;
    }

    return PrimaryTier_Other;
}

int GetWeaponWeight(int client)
{
    if (HasMagnumSecondary(client))
    {
        return 1;
    }

    PrimaryTier tier = GetPrimaryTier(client);

    if (tier == PrimaryTier_None)
    {
        return 1;
    }

    if (tier == PrimaryTier_T1)
    {
        return WEAPON_WEIGHT_T1;
    }

    if (tier == PrimaryTier_T2)
    {
        return WEAPON_WEIGHT_T2;
    }

    return WEAPON_WEIGHT_T3;
}

float CalculateBonusPointForKiller(int killer)
{
    float rawBonus = GetCombinedActiveHealth() * float(GetWeaponWeight(killer));
    return rawBonus > BONUS_THRESHOLD ? rawBonus : 0.0;
}

float CalculatePointValue(int killer)
{
    return 1.0 + CalculateBonusPointForKiller(killer);
}

bool IsForbiddenWeaponId(int weaponId)
{
    return weaponId == L4D2_WEAPON_ID_MOLOTOV
        || weaponId == L4D2_WEAPON_ID_INCENDIARY_AMMO
        || weaponId == L4D2_WEAPON_ID_EXPLOSIVE_AMMO;
}

bool IsForbiddenWeaponName(const char[] weapon)
{
    if (weapon[0] == '\0')
    {
        return false;
    }

    return StrEqual(weapon, "molotov", false)
        || StrEqual(weapon, "weapon_molotov", false)
        || StrEqual(weapon, "inferno", false)
        || StrEqual(weapon, "entityflame", false)
        || StrEqual(weapon, "incendiary_ammo", false)
        || StrEqual(weapon, "weapon_incendiary_ammo", false)
        || StrEqual(weapon, "explosive_ammo", false)
        || StrEqual(weapon, "frag_ammo", false)
        || StrEqual(weapon, "weapon_frag_ammo", false);
}

bool CanKillGeneratePoint(int killer, int weaponId, const char[] weaponName)
{
    if (!g_bScoringWindowOpen || !IsActiveHumanSurvivor(killer))
    {
        return false;
    }

    if (HasSpecialAmmoLoaded(killer)
        || (g_fRecentSpecialAmmoShotAt[killer] > 0.0
            && GetGameTime() - g_fRecentSpecialAmmoShotAt[killer] <= 0.35))
    {
        return false;
    }

    if (IsForbiddenWeaponId(weaponId) || IsForbiddenWeaponName(weaponName))
    {
        return false;
    }

    return true;
}

public Action OnPlayerRunCmd(
    int client,
    int &buttons,
    int &impulse,
    float vel[3],
    float angles[3],
    int &weapon)
{
    if (IsActiveHumanSurvivor(client)
        && (buttons & IN_ATTACK) != 0
        && HasSpecialAmmoLoaded(client))
    {
        // Remember the shot briefly so the final upgraded round is still
        // discarded even if the loaded-ammo netprop reaches zero before
        // the death event is delivered.
        g_fRecentSpecialAmmoShotAt[client] = GetGameTime();
    }

    return Plugin_Continue;
}

public void Event_InfectedDeath(Event event, const char[] name, bool dontBroadcast)
{
    UpdateClockState();

    int killer = GetClientOfUserId(event.GetInt("attacker"));
    int weaponId = event.GetInt("weapon_id", 0);

    if (!CanKillGeneratePoint(killer, weaponId, ""))
    {
        return;
    }

    if (g_bCommonQualified[killer])
    {
        return;
    }

    g_bCommonQualified[killer] = true;
    g_fCommonPointValue[killer] = CalculatePointValue(killer);
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int attacker = GetClientOfUserId(event.GetInt("attacker"));
    int victim = GetClientOfUserId(event.GetInt("userid"));

    UpdateClockState();

    if (!IsActiveHumanSurvivor(attacker)
        || victim <= 0
        || !IsClientInGame(victim)
        || GetClientTeam(victim) != TEAM_INFECTED)
    {
        return;
    }

    int zombieClass = 0;
    if (HasEntProp(victim, Prop_Send, "m_zombieClass"))
    {
        zombieClass = GetEntProp(victim, Prop_Send, "m_zombieClass");
    }

    char weaponName[64];
    event.GetString("weapon", weaponName, sizeof(weaponName), "");
    int weaponId = event.GetInt("weapon_id", 0);

    if (!CanKillGeneratePoint(attacker, weaponId, weaponName))
    {
        return;
    }

    AddImmediatePoint(
        attacker,
        zombieClass == ZCLASS_TANK ? "tank" : "special infected");
}

public void Event_WitchKilled(Event event, const char[] name, bool dontBroadcast)
{
    UpdateClockState();

    int killer = GetClientOfUserId(event.GetInt("userid"));
    int weaponId = event.GetInt("weapon_id", 0);
    char weaponName[64];
    event.GetString("weapon", weaponName, sizeof(weaponName), "");

    if (!CanKillGeneratePoint(killer, weaponId, weaponName))
    {
        return;
    }

    AddImmediatePoint(killer, "witch");
}

bool CanUseEventBudget(const char[] reason)
{
    if (StrEqual(reason, "tank"))
    {
        if (g_iTankEvents >= EVENT_BUDGET_TANK)
        {
            return false;
        }

        g_iTankEvents++;
        return true;
    }

    if (StrEqual(reason, "witch"))
    {
        if (g_iWitchEvents >= EVENT_BUDGET_WITCH)
        {
            return false;
        }

        g_iWitchEvents++;
        return true;
    }

    if (StrEqual(reason, "special infected"))
    {
        if (g_iSpecialInfectedEvents >= EVENT_BUDGET_SPECIAL_INFECTED)
        {
            return false;
        }

        g_iSpecialInfectedEvents++;
        return true;
    }

    return false;
}

void AddImmediatePoint(int killer, const char[] reason)
{
    if (!CanUseEventBudget(reason))
    {
        WriteRankLog(
            "POINT",
            "%N event ignored: %s budget exhausted.",
            killer,
            reason);
        return;
    }

    float pointValue = CalculatePointValue(killer);

    RegisterParticipationEvent();
    g_fBounty += pointValue;

    WriteRankLog(
        "POINT",
        "%N generated 1 squad Point Event from %s worth %.2f bounty; bounty=%.2f health=%.2f weapon_weight=%d.",
        killer,
        reason,
        pointValue,
        g_fBounty,
        GetCombinedActiveHealth(),
        GetWeaponWeight(killer));
}

void FinalizeCommonWindow()
{
    float added = 0.0;
    int generated = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!g_bCommonQualified[client])
        {
            continue;
        }

        // The kill was validated while the human was alive and active. Keep its
        // squad Bounty even if that player dies, goes AFK, or changes teams
        // before this 30-second window is finalized. Participation is recorded
        // separately for players who are active at finalization time.
        if (IsHumanClient(client))
        {
            added += g_fCommonPointValue[client];
            generated++;
        }

        g_bCommonQualified[client] = false;
        g_fCommonPointValue[client] = 0.0;
    }

    if (generated <= 0)
    {
        return;
    }

    RegisterParticipationEvent();
    g_fBounty += added;

    WriteRankLog(
        "COMMON",
        "Common window generated %d points worth %.2f; bounty=%.2f.",
        generated,
        added,
        g_fBounty);
}

void RegisterParticipationEvent()
{
    int activeParticipants = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsActiveHumanSurvivor(client))
        {
            continue;
        }

        g_bEverActiveThisRound[client] = true;
        g_iParticipationCount[client]++;
        activeParticipants++;
    }

    // Do not add an empty event to the participation denominator. This can
    // happen when a qualified common-infected kill is finalized after every
    // human Survivor has died, gone AFK, or left the Survivor team.
    if (activeParticipants > 0)
    {
        g_iTotalParticipationCount++;
    }
}

float GetParticipationFactor(int client)
{
    // Participation is historical credit earned at event time. Do not re-check
    // the player's current team, life state or AFK state here: those conditions
    // determine whether future events count, not whether earned credit survives.
    if (client < 1
        || client > MaxClients
        || g_iParticipationCount[client] <= 0
        || g_iTotalParticipationCount <= 0)
    {
        return 0.0;
    }

    float factor = float(g_iParticipationCount[client]) / float(g_iTotalParticipationCount);
    if (factor < 0.0)
    {
        return 0.0;
    }

    if (factor > 1.0)
    {
        return 1.0;
    }

    return factor;
}

float GetTimeReduction()
{
    float reduction = (g_fActiveMapSeconds / 60.0) * TIME_REDUCTION_PER_MINUTE;

    if (reduction < 0.0)
    {
        return 0.0;
    }

    if (reduction > 1.0)
    {
        return 1.0;
    }

    return reduction;
}

float GetPayoutHealthFactor(int human)
{
    if (!IsHumanClient(human))
    {
        return 0.0;
    }

    // An AFK human's survivor body is their associated idle bot.
    // ResolveDisplayBody keeps the health attributed to the correct human.
    int body = ResolveDisplayBody(human);
    if (body <= 0)
    {
        return 0.0;
    }

    return GetPermanentHealthFactor(body);
}

float GetParticipationWeightedHealth(int human)
{
    return GetPayoutHealthFactor(human) * GetParticipationFactor(human);
}

float GetFinalHealthMultiplier()
{
    float combinedHealth = 0.0;

    // Iterate humans rather than Survivor bodies so an AFK replacement bot is
    // counted once and weighted by its owning human's historical participation.
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsHumanClient(client)
            || !g_bEverActiveThisRound[client]
            || g_iParticipationCount[client] <= 0)
        {
            continue;
        }

        combinedHealth += GetParticipationWeightedHealth(client);
    }

    return combinedHealth > 1.0 ? combinedHealth : 1.0;
}

public void Event_SuccessfulRoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    HandleSuccessfulRoundEnd(name);
}

void HandleSuccessfulRoundEnd(const char[] eventName)
{
    if (g_bRoundPayoutDone)
    {
        return;
    }

    UpdateClockState();
    g_bRoundPayoutDone = true;

    float finalHealthMultiplier = GetFinalHealthMultiplier();
    float timeReduction = GetTimeReduction();

    float squadPayout =
        g_fBounty
        * finalHealthMultiplier
        * (1.0 - timeReduction);

    if (squadPayout < 0.0)
    {
        squadPayout = 0.0;
    }

    BroadcastPayoutRoster(
        squadPayout,
        finalHealthMultiplier,
        timeReduction);

    for (int client = 1; client <= MaxClients; client++)
    {
        // Payout eligibility is based on having earned participation earlier in
        // this round, not on the player's state at the moment the round ends.
        // A connected player keeps their earned share after death, AFK or a team change.
        if (!IsHumanClient(client)
            || !g_bEverActiveThisRound[client]
            || g_iParticipationCount[client] <= 0)
        {
            continue;
        }

        float participation = GetParticipationFactor(client);
        float bodyHealth = GetPayoutHealthFactor(client);
        float weightedHealth = bodyHealth * participation;
        float personalReduction = g_fPlayerPayoutReduction[client];
        if (personalReduction > 1.0)
        {
            personalReduction = 1.0;
        }

        float playerPayout = squadPayout * participation * (1.0 - personalReduction);
        if (playerPayout < 0.0)
        {
            playerPayout = 0.0;
        }

        int databasePoints = RoundToNearest(playerPayout);
        if (databasePoints > 0)
        {
            AddRealismPoints(client, databasePoints, "round payout");
        }

        WriteRankLog(
            "PAYOUT",
            "%N payout %.2f -> db=%d participation=%.3f body_health=%.3f weighted_health=%.3f payout_reduction=%.3f squad=%.2f.",
            client,
            playerPayout,
            databasePoints,
            participation,
            bodyHealth,
            weightedHealth,
            personalReduction,
            squadPayout);
    }

    WriteRankLog(
        "ROUND",
        "Successful end event=%s bounty=%.2f weighted_health_multiplier=%.2f active_seconds=%.2f time_reduction=%.3f squad_payout=%.2f participation_events=%d.",
        eventName,
        g_fBounty,
        finalHealthMultiplier,
        g_fActiveMapSeconds,
        timeReduction,
        squadPayout,
        g_iTotalParticipationCount);
}

public any Native_AddPayoutReduction(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    float amount = view_as<float>(GetNativeCell(2));
    bool immediatePunishment = GetNativeCell(3) != 0;

    if (!IsHumanClient(client)
        || amount < 0.0
        || (amount <= 0.0 && !immediatePunishment))
    {
        return false;
    }

    char sourcePlugin[PLATFORM_MAX_PATH];
    GetPluginFilename(plugin, sourcePlugin, sizeof(sourcePlugin));

    if (amount > 0.0)
    {
        AddPlayerPayoutReduction(client, amount, sourcePlugin);
    }

    int immediatePoints = 0;
    if (immediatePunishment)
    {
        immediatePoints = ApplyImmediatePunishment(client);
    }

    WriteRankLog(
        "EXTERNAL_REDUCTION",
        "%N source=%s requested_reduction=%.3f total_reduction=%.3f immediate=%d immediate_db=%d.",
        client,
        sourcePlugin,
        amount,
        g_fPlayerPayoutReduction[client],
        immediatePunishment ? 1 : 0,
        immediatePoints);

    return true;
}

void AddPlayerPayoutReduction(int client, float amount, const char[] sourcePlugin)
{
    if (client < 1 || client > MaxClients || amount <= 0.0)
    {
        return;
    }

    g_fPlayerPayoutReduction[client] += amount;
    if (g_fPlayerPayoutReduction[client] > 1.0)
    {
        g_fPlayerPayoutReduction[client] = 1.0;
    }

    WriteRankLog(
        "PAYOUT_REDUCTION",
        "%N +%.3f source=%s; total=%.3f.",
        client,
        amount,
        sourcePlugin,
        g_fPlayerPayoutReduction[client]);
}

int ApplyImmediatePunishment(int client)
{
    float punishFactor = GetImmediatePunishFactor();
    float punishment = -(punishFactor * punishFactor);
    int databasePoints = RoundToNearest(punishment);

    if (databasePoints != 0)
    {
        AddRealismPoints(client, databasePoints, "external immediate punishment");
    }

    return databasePoints;
}

float GetImmediatePunishFactor()
{
    float total = 0.0;

    // Count every current Survivor body. This includes active humans,
    // normal bots, AFK replacement bots and dead Survivor bodies.
    // The AFK spectator client is not double-counted separately from the
    // replacement bot controlling that Survivor slot.
    for (int body = 1; body <= MaxClients; body++)
    {
        if (!IsSurvivorClient(body))
        {
            continue;
        }

        float health = GetPermanentHealthFactor(body);
        float inverseHealth = 2.0 - health;
        total += IMMEDIATE_PUNISH_WEIGHT * inverseHealth;
    }

    return total;
}

public Action Command_Say(int client, const char[] command, int argc)
{
    if (!IsHumanClient(client) || argc < 1)
    {
        return Plugin_Continue;
    }

    char text[64];
    GetCmdArgString(text, sizeof(text));
    StripQuotes(text);
    TrimString(text);

    if (text[0] == '!' || text[0] == '/')
    {
        return Plugin_Continue;
    }

    if (StrEqual(text, "rank", false))
    {
        Command_Rank(client, 0);
        return Plugin_Handled;
    }

    if (StrEqual(text, "rankmenu", false))
    {
        Command_RankMenu(client, 0);
        return Plugin_Handled;
    }

    if (StrEqual(text, "top10", false))
    {
        Command_Top10(client, 0);
        return Plugin_Handled;
    }

    if (StrEqual(text, "bounty", false))
    {
        Command_Bounty(client, 0);
        return Plugin_Handled;
    }

    return Plugin_Continue;
}

public Action Command_Bounty(int client, int args)
{
    if (!IsHumanClient(client))
    {
        return Plugin_Handled;
    }

    UpdateClockState();
    ShowBountyInfo(client);
    return Plugin_Handled;
}

void ShowBountyInfo(int client)
{

    float combinedHealth = GetCombinedActiveHealth();
    float timeReduction = GetTimeReduction();

    char healthExpression[256];
    BuildActiveHealthExpression(healthExpression, sizeof(healthExpression));

    char bountyText[32];
    FormatEx(bountyText, sizeof(bountyText), "%.1f", g_fBounty);
    char healthText[32];
    FormatEx(healthText, sizeof(healthText), "%.2f", combinedHealth);
    char timeText[32];
    FormatEx(timeText, sizeof(timeText), "%.1f", g_fActiveMapSeconds);
    char reductionText[32];
    FormatEx(reductionText, sizeof(reductionText), "%.1f%%", timeReduction * 100.0);
    RankChat(client, 0, "\x05[RBS RANK]\x01 %T", "Rank_BountyTotal", client, bountyText);
    RankChat(client, 0, "\x05[RBS RANK]\x01 %T", "Rank_BonusFormula", client, healthExpression);
    RankChat(client, 0, "\x05[RBS RANK]\x01 %T", "Rank_BountyStatus", client, healthText, timeText, reductionText);

    char separator[CHAT_SEPARATOR_LENGTH + 1];
    BuildSeparator(separator, sizeof(separator));
    RankChat(client, 0, "\x05%s\x01", separator);

    for (int player = 1; player <= MaxClients; player++)
    {
        if (!IsHumanClient(player))
        {
            continue;
        }

        PrintBountyPlayerLine(client, player, combinedHealth);
    }

    RankChat(client, 0, "\x05%s\x01", separator);
}

void PrintBountyPlayerLine(int recipient, int player, float combinedHealth)
{
    float health = IsActiveHumanSurvivor(player) ? GetPermanentHealthFactor(player) : 0.0;
    float participation = GetParticipationFactor(player);

    char weaponLabel[96];
    int weaponWeight = 1;
    bool blocked = false;
    GetWeaponInfoLabel(player, recipient, weaponLabel, sizeof(weaponLabel), weaponWeight, blocked);

    float rawBonus = combinedHealth * float(weaponWeight);
    float bonus = rawBonus > BONUS_THRESHOLD ? rawBonus : 0.0;
    float nextPoint = blocked || !IsActiveHumanSurvivor(player) ? 0.0 : 1.0 + bonus;

    char healthText[32];
    FormatEx(healthText, sizeof(healthText), "%.2f", health);
    char participationText[32];
    FormatEx(participationText, sizeof(participationText), "%.0f%%", participation * 100.0);

    if (blocked)
    {
        RankChat(recipient, player, "\x03%N\x01 %T", player, "Rank_BountyBlocked", recipient, RoundToNearest(health * 100.0), healthText, weaponLabel, participationText);
        return;
    }

    char pointText[32];
    FormatEx(pointText, sizeof(pointText), "%.2f", nextPoint);
    RankChat(recipient, player, "\x03%N\x01 %T", player, "Rank_BountyPlayer", recipient, RoundToNearest(health * 100.0), healthText, weaponLabel, weaponWeight, pointText, participationText);
}

public Action Command_Rank(int client, int args)
{
    if (!IsHumanClient(client))
    {
        return Plugin_Handled;
    }

    UpdateClockState();
    ShowRankPanel(client);
    return Plugin_Handled;
}

public Action Command_RankMenu(int client, int args)
{
    if (!IsHumanClient(client))
    {
        return Plugin_Handled;
    }

    UpdateClockState();
    ShowRankMenu(client);
    return Plugin_Handled;
}

void ShowRankPanel(int client)
{

    Panel panel = new Panel();

    char title[192];
    FormatEx(title, sizeof(title), "%T", "Rank_CurrentPlayers", client);
    panel.SetTitle(title);

    int myRank = RBSPData_GetRank(client);
    int myPoints = RBSPData_GetPoints(client);

    char line[384];
    FormatRankSummaryLine(myRank, myPoints, client, line, sizeof(line), true);
    panel.DrawText(line);
    panel.DrawText(" ");

    float combinedHealth = GetCombinedActiveHealth();

    for (int player = 1; player <= MaxClients; player++)
    {
        if (!IsHumanClient(player))
        {
            continue;
        }

        int rank = RBSPData_GetRank(player);
        int points = RBSPData_GetPoints(player);
        int weight = GetWeaponWeightForDisplay(player);
        float rawBonus = combinedHealth * float(weight);
        float bonus = rawBonus > BONUS_THRESHOLD ? rawBonus : 0.0;

        if (!IsActiveHumanSurvivor(player) || HasSpecialAmmoLoadedForDisplay(player))
        {
            bonus = 0.0;
        }

        char safeName[MAX_NAME_LENGTH];
        GetClientName(player, safeName, sizeof(safeName));
        SanitizePanelText(safeName, sizeof(safeName));

        char bonusText[32];
        FormatEx(bonusText, sizeof(bonusText), "%.2f", bonus);

        if (rank == RBS_PDATA_RANK_UNAVAILABLE)
        {
            if (points == RBS_PDATA_POINTS_UNAVAILABLE)
            {
                FormatEx(line, sizeof(line), "%T", "Rank_RosterNoRankNoPoints", client, safeName, bonusText);
            }
            else
            {
                FormatEx(line, sizeof(line), "%T", "Rank_RosterNoRank", client, safeName, points, bonusText);
            }
        }
        else if (points == RBS_PDATA_POINTS_UNAVAILABLE)
        {
            FormatEx(line, sizeof(line), "%T", "Rank_RosterNoPoints", client, rank, safeName, bonusText);
        }
        else
        {
            FormatEx(line, sizeof(line), "%T", "Rank_RosterFull", client, rank, safeName, points, bonusText);
        }

        panel.DrawText(line);
    }

    // Keep the current-player roster at the top, then expose every action from
    // the legacy rank menu directly below it. Panel selectable keys are assigned
    // in DrawItem order: Rank=1, Bounty=2, Other Players=3, Top 10=4, Close=5.
    panel.DrawText(" ");
    FormatEx(line, sizeof(line), "%T", "Rank_AvailableOptions", client);
    panel.DrawText(line);

    FormatEx(line, sizeof(line), "%T", "Rank_MenuRank", client);
    panel.DrawItem(line);
    FormatEx(line, sizeof(line), "%T", "Rank_MenuBounty", client);
    panel.DrawItem(line);
    FormatEx(line, sizeof(line), "%T", "Rank_OtherPlayers", client);
    panel.DrawItem(line);
    FormatEx(line, sizeof(line), "%T", "Rank_MenuTop10", client);
    panel.DrawItem(line);
    FormatEx(line, sizeof(line), "%T", "Rank_Close", client);
    panel.DrawItem(line);

    panel.Send(client, RankPanelHandler, 30);
    delete panel;
}

public int RankPanelHandler(Menu menu, MenuAction action, int client, int item)
{
    if (action != MenuAction_Select || !IsHumanClient(client))
    {
        return 0;
    }

    switch (item)
    {
        case 1:
        {
            UpdateClockState();
            ShowRankPanel(client);
        }
        case 2:
        {
            UpdateClockState();
            ShowBountyInfo(client);
        }
        case 3:
        {
            g_bOtherPlayersReturnToMainPanel[client] = true;
            ShowOtherPlayersRankMenu(client);
        }
        case 4:
        {
            Command_Top10(client, 0);
        }
    }

    return 0;
}


void ShowRankMenu(int client)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    Menu menu = new Menu(RankMenuHandler);

    menu.SetTitle("RBS Rank");
    char label[192];
    FormatEx(label, sizeof(label), "%T", "Rank_MenuRank", client);
    menu.AddItem("rank", label);
    FormatEx(label, sizeof(label), "%T", "Rank_MenuBounty", client);
    menu.AddItem("bounty", label);
    FormatEx(label, sizeof(label), "%T", "Rank_OtherPlayers", client);
    menu.AddItem("players", label);
    FormatEx(label, sizeof(label), "%T", "Rank_MenuTop10", client);
    menu.AddItem("top10", label);

    menu.ExitButton = true;
    menu.Display(client, 30);
}

public int RankMenuHandler(Menu menu, MenuAction action, int client, int item)
{
    if (action == MenuAction_End)
    {
        delete menu;
        return 0;
    }

    if (action != MenuAction_Select || !IsHumanClient(client))
    {
        return 0;
    }

    char info[32];
    menu.GetItem(item, info, sizeof(info));

    if (StrEqual(info, "rank", false))
    {
        ShowRankPanel(client);
    }
    else if (StrEqual(info, "bounty", false))
    {
        UpdateClockState();
        ShowBountyInfo(client);
    }
    else if (StrEqual(info, "players", false))
    {
        g_bOtherPlayersReturnToMainPanel[client] = false;
        ShowOtherPlayersRankMenu(client);
    }
    else if (StrEqual(info, "top10", false))
    {
        Command_Top10(client, 0);
    }

    return 0;
}

void ShowOtherPlayersRankMenu(int client)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    Menu menu = new Menu(OtherPlayersRankMenuHandler);

    menu.SetTitle("%T", "Rank_OtherPlayers", client);

    int count = 0;

    for (int player = 1; player <= MaxClients; player++)
    {
        if (!IsHumanClient(player) || player == client)
        {
            continue;
        }

        char info[16];
        IntToString(GetClientUserId(player), info, sizeof(info));

        char playerName[MAX_NAME_LENGTH];
        GetClientName(player, playerName, sizeof(playerName));
        SanitizePanelText(playerName, sizeof(playerName));

        char display[256];
        int rank = RBSPData_GetRank(player);
        int points = RBSPData_GetPoints(player);

        if (rank == RBS_PDATA_RANK_UNAVAILABLE && points == RBS_PDATA_POINTS_UNAVAILABLE)
        {
            FormatEx(display, sizeof(display), "%s", playerName);
        }
        else if (rank == RBS_PDATA_RANK_UNAVAILABLE)
        {
            FormatEx(display, sizeof(display), "%T", "Rank_OtherNoRank", client, playerName, points);
        }
        else if (points == RBS_PDATA_POINTS_UNAVAILABLE)
        {
            FormatEx(display, sizeof(display), "#%d %s", rank, playerName);
        }
        else
        {
            FormatEx(display, sizeof(display), "%T", "Rank_OtherFull", client, rank, playerName, points);
        }

        menu.AddItem(info, display);
        count++;
    }

    if (count <= 0)
    {
        delete menu;

        RankChat(client, 0, "\x05[RBS RANK]\x01 %T", "Rank_NoOtherPlayers", client);

        if (g_bOtherPlayersReturnToMainPanel[client])
        {
            ShowRankPanel(client);
        }
        else
        {
            ShowRankMenu(client);
        }
        return;
    }

    menu.ExitBackButton = true;
    menu.ExitButton = true;
    menu.Display(client, 30);
}

public int OtherPlayersRankMenuHandler(Menu menu, MenuAction action, int client, int item)
{
    if (action == MenuAction_End)
    {
        delete menu;
        return 0;
    }

    if (!IsHumanClient(client))
    {
        return 0;
    }

    if (action == MenuAction_Cancel && item == MenuCancel_ExitBack)
    {
        if (g_bOtherPlayersReturnToMainPanel[client])
        {
            UpdateClockState();
            ShowRankPanel(client);
        }
        else
        {
            ShowRankMenu(client);
        }
        return 0;
    }

    if (action != MenuAction_Select)
    {
        return 0;
    }

    char info[16];
    menu.GetItem(item, info, sizeof(info));

    int target = GetClientOfUserId(StringToInt(info));
    if (!IsHumanClient(target))
    {


        RankChat(client, 0, "\x05[RBS RANK]\x01 %T", "Rank_PlayerDisconnected", client);

        ShowOtherPlayersRankMenu(client);
        return 0;
    }

    ShowSelectedPlayerRankPanel(client, target);
    return 0;
}

void ShowSelectedPlayerRankPanel(int client, int target)
{
    if (!IsHumanClient(client) || !IsHumanClient(target))
    {
        return;
    }

    Panel panel = new Panel();

    char targetName[MAX_NAME_LENGTH];
    GetClientName(target, targetName, sizeof(targetName));
    SanitizePanelText(targetName, sizeof(targetName));

    char title[256];
    FormatEx(title, sizeof(title), "%T", "Rank_PlayerTitle", client, targetName);
    panel.SetTitle(title);

    int rank = RBSPData_GetRank(target);
    int points = RBSPData_GetPoints(target);

    char line[256];
    FormatRankSummaryLine(rank, points, client, line, sizeof(line), false);
    panel.DrawText(line);

    float participation = GetParticipationFactor(target);
    float reduction = g_fPlayerPayoutReduction[target];

    if (reduction > 1.0)
    {
        reduction = 1.0;
    }

    char participationText[32];
    FormatEx(participationText, sizeof(participationText), "%.0f%%", participation * 100.0);
    char reductionText[32];
    FormatEx(reductionText, sizeof(reductionText), "%.0f%%", reduction * 100.0);
    FormatEx(line, sizeof(line), "%T", "Rank_Participation", client, participationText);
    panel.DrawText(line);
    FormatEx(line, sizeof(line), "%T", "Rank_PayoutReduction", client, reductionText);
    panel.DrawText(line);
    FormatEx(line, sizeof(line), "%T", "Rank_Close", client);
    panel.DrawItem(line);

    panel.Send(client, PanelHandler_CloseOnly, 30);
    delete panel;
}

void FormatRankSummaryLine(int rank, int points, int recipient, char[] buffer, int maxlen, bool self)
{
    if (rank == RBS_PDATA_RANK_UNAVAILABLE || points == RBS_PDATA_POINTS_UNAVAILABLE)
    {
        FormatEx(buffer, maxlen, "%T", self ? "Rank_SelfUnavailable" : "Rank_Unavailable", recipient);
        return;
    }

    FormatEx(buffer, maxlen, "%T", self ? "Rank_SelfSummary" : "Rank_PlayerSummary", recipient, rank, points);
}

public int PanelHandler_CloseOnly(Menu menu, MenuAction action, int param1, int param2)
{
    return 0;
}

public Action Command_Top10(int client, int args)
{
    if (!IsHumanClient(client))
    {
        return Plugin_Handled;
    }

    if (g_hStatsDatabase == null)
    {
        PrintDatabaseUnavailable(client);
        ConnectStatsDatabase();
        return Plugin_Handled;
    }

    ReadStatsDatabasePrefix();

    char query[2048];
    FormatEx(
        query,
        sizeof(query),
        "SELECT name, (%s) AS totalpoints FROM `%splayers` ORDER BY totalpoints DESC LIMIT 10;",
        g_sTotalPointsExpression,
        g_sStatsDatabasePrefix);

    g_hStatsDatabase.Query(Query_Top10, query, GetClientUserId(client));
    return Plugin_Handled;
}

public void Query_Top10(Database db, DBResultSet results, const char[] error, any userId)
{
    int client = GetClientOfUserId(userId);
    if (!IsHumanClient(client))
    {
        return;
    }

    if (results == null)
    {
        WriteRankLog("SQL_ERROR", "Top10 query failed: %s", error);
        PrintDatabaseUnavailable(client);
        return;
    }

    Panel panel = new Panel();

    char title[192];
    FormatEx(title, sizeof(title), "%T", "Rank_Top10Title", client);
    panel.SetTitle(title);

    int position = 0;
    char name[MAX_NAME_LENGTH];
    char line[256];

    while (results.FetchRow())
    {
        position++;
        results.FetchString(0, name, sizeof(name));
        DecodeStoredName(name, sizeof(name));
        SanitizePanelText(name, sizeof(name));
        int points = results.FetchInt(1);

        FormatEx(line, sizeof(line), "%T", "Rank_Top10Row", client, position, name, points);
        panel.DrawItem(line);
    }

    FormatEx(line, sizeof(line), "%T", "Rank_Close", client);
    panel.DrawItem(line);

    panel.Send(client, PanelHandler_CloseOnly, 30);
    delete panel;
}

void BroadcastPayoutRoster(
    float squadPayout,
    float healthMultiplier,
    float timeReduction)
{
    char separator[CHAT_SEPARATOR_LENGTH + 1];
    BuildSeparator(separator, sizeof(separator));

    char healthExpression[256];
    BuildFinalHealthExpression(healthExpression, sizeof(healthExpression));

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsHumanClient(recipient))
        {
            continue;
        }


        char bountyText[32];
        FormatEx(bountyText, sizeof(bountyText), "%.1f", g_fBounty);
        char healthText[32];
        FormatEx(healthText, sizeof(healthText), "%.2f", healthMultiplier);
        char timeText[32];
        FormatEx(timeText, sizeof(timeText), "%.1f%%", timeReduction * 100.0);
        char payoutText[32];
        FormatEx(payoutText, sizeof(payoutText), "%.1f", squadPayout);
        RankChat(recipient, 0, "\x05[RBS RANK]\x01 %T", "Rank_PayoutFormula", recipient, bountyText, healthExpression, healthText, timeText);
        RankChat(recipient, 0, "\x05[RBS RANK]\x01 %T", "Rank_SquadPayout", recipient, payoutText);

        RankChat(recipient, 0, "\x05%s\x01", separator);

        for (int player = 1; player <= MaxClients; player++)
        {
            // Include connected players with earned participation even if they
            // are now dead, AFK, or spectating; the roster reflects the payout.
            if (!IsHumanClient(player)
                || !g_bEverActiveThisRound[player]
                || g_iParticipationCount[player] <= 0)
            {
                continue;
            }

            PrintPayoutPlayerLine(recipient, player, squadPayout);
        }

        RankChat(recipient, 0, "\x05%s\x01", separator);
    }
}

void PrintPayoutPlayerLine(int recipient, int player, float squadPayout)
{
    float participation = GetParticipationFactor(player);
    float reduction = g_fPlayerPayoutReduction[player];
    if (reduction > 1.0)
    {
        reduction = 1.0;
    }

    float payout = squadPayout * participation * (1.0 - reduction);
    if (payout < 0.0)
    {
        payout = 0.0;
    }

    float health = GetParticipationWeightedHealth(player);

    char weaponLabel[96];
    int weaponWeight = 1;
    bool blocked = false;
    GetWeaponInfoLabel(player, recipient, weaponLabel, sizeof(weaponLabel), weaponWeight, blocked);

    char weaponPart[192];
    if (blocked)
    {
        FormatEx(weaponPart, sizeof(weaponPart), "%T", "Rank_WeaponBlocked", recipient, weaponLabel);
    }
    else
    {
        FormatEx(weaponPart, sizeof(weaponPart), "%s x%d", weaponLabel, weaponWeight);
    }

    char participationText[32];
    FormatEx(participationText, sizeof(participationText), "%.0f%%", participation * 100.0);
    char healthText[32];
    FormatEx(healthText, sizeof(healthText), "%.2f", health);
    char reductionText[32];
    FormatEx(reductionText, sizeof(reductionText), "%.0f%%", reduction * 100.0);
    char payoutText[32];
    FormatEx(payoutText, sizeof(payoutText), "%.1f", payout);
    RankChat(recipient, player, "\x03%N\x01 %T", player, "Rank_PayoutPlayer", recipient, participationText, healthText, weaponPart, reductionText, payoutText);
}

void BuildActiveHealthExpression(char[] buffer, int maxlen)
{
    buffer[0] = '\0';
    int count = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsActiveHumanSurvivor(client))
        {
            continue;
        }

        char part[32];
        FormatEx(part, sizeof(part), "%s%.2f", count > 0 ? " + " : "", GetPermanentHealthFactor(client));
        StrCat(buffer, maxlen, part);
        count++;
    }

    if (count == 0)
    {
        strcopy(buffer, maxlen, "0.00");
    }
}

void BuildFinalHealthExpression(char[] buffer, int maxlen)
{
    buffer[0] = '\0';
    int count = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsHumanClient(client)
            || !g_bEverActiveThisRound[client]
            || g_iParticipationCount[client] <= 0)
        {
            continue;
        }

        float health = GetPayoutHealthFactor(client);
        float participation = GetParticipationFactor(client);
        if (health <= 0.0 || participation <= 0.0)
        {
            continue;
        }

        char part[48];
        FormatEx(
            part,
            sizeof(part),
            "%s%.2f × %.0f%%",
            count > 0 ? " + " : "",
            health,
            participation * 100.0);
        StrCat(buffer, maxlen, part);
        count++;
    }

    if (count == 0)
    {
        strcopy(buffer, maxlen, "0.00");
    }
}

void GetWeaponInfoLabel(int client, int recipient, char[] buffer, int maxlen, int &weight, bool &blocked)
{
    blocked = HasSpecialAmmoLoadedForDisplay(client);

    if (blocked)
    {
        weight = 1;
        FormatEx(buffer, maxlen, "%T", "Rank_SpecialAmmo", recipient);
        return;
    }

    if (HasMagnumSecondaryForDisplay(client))
    {
        weight = 1;
        strcopy(buffer, maxlen, "Magnum");
        return;
    }

    PrimaryTier tier = GetPrimaryTierForDisplay(client);

    switch (tier)
    {
        case PrimaryTier_T1:
        {
            weight = WEAPON_WEIGHT_T1;
            strcopy(buffer, maxlen, "T1");
        }
        case PrimaryTier_T2:
        {
            weight = WEAPON_WEIGHT_T2;
            strcopy(buffer, maxlen, "T2");
        }
        case PrimaryTier_T3:
        {
            weight = WEAPON_WEIGHT_T3;
            strcopy(buffer, maxlen, "T3");
        }
        case PrimaryTier_None:
        {
            weight = 1;
            FormatEx(buffer, maxlen, "%T", "Rank_NoPrimary", recipient);
        }
        default:
        {
            weight = 1;
            FormatEx(buffer, maxlen, "%T", "Rank_OtherWeapon", recipient);
        }
    }
}

int ResolveDisplayBody(int human)
{
    if (!IsHumanClient(human))
    {
        return 0;
    }

    if (g_bAfk[human])
    {
        int bot = FindIdleBotForHuman(human);
        if (bot > 0)
        {
            return bot;
        }
    }

    return GetClientTeam(human) == TEAM_SURVIVOR ? human : 0;
}

bool HasSpecialAmmoLoadedForDisplay(int human)
{
    int body = ResolveDisplayBody(human);
    return body > 0 && HasSpecialAmmoLoaded(body);
}

bool HasMagnumSecondaryForDisplay(int human)
{
    int body = ResolveDisplayBody(human);
    return body > 0 && HasMagnumSecondary(body);
}

PrimaryTier GetPrimaryTierForDisplay(int human)
{
    int body = ResolveDisplayBody(human);
    return body > 0 ? GetPrimaryTier(body) : PrimaryTier_None;
}

int GetWeaponWeightForDisplay(int human)
{
    int body = ResolveDisplayBody(human);
    return body > 0 ? GetWeaponWeight(body) : 1;
}

void BuildSeparator(char[] buffer, int maxlen)
{
    int length = CHAT_SEPARATOR_LENGTH;
    if (length >= maxlen)
    {
        length = maxlen - 1;
    }

    for (int i = 0; i < length; i++)
    {
        buffer[i] = '-';
    }

    buffer[length] = '\0';
}



void PrintDatabaseUnavailable(int client)
{


    RankChat(client, 0, "\x05[RBS RANK]\x01 %T", "Rank_DatabaseUnavailable", client);
}


// All Rank chat is already localized. Send directly through the installed
// MultiColors hook-bypassing path, including system lines and separators.
void RankChat(int recipient, int author, const char[] format, any ...)
{
    if (!IsHumanClient(recipient)) return;

    char message[1024];
    VFormat(message, sizeof(message), format, 4);
    ReplaceString(message, sizeof(message), "{green}", "\x04");
    ReplaceString(message, sizeof(message), "{default}", "\x01");

    // Keep the original color state when a long localized message needs
    // more than one packet. Never split a UTF-8 code point.
    int length = strlen(message);
    int offset = 0;
    char color = '\x01';
    while (offset < length)
    {
        char packet[MAX_MESSAGE_LENGTH];
        int written = 0;
        packet[written++] = '\x01';
        if (color != '\x01') packet[written++] = color;
        int available = sizeof(packet) - written - 1;
        int end = offset + available;
        if (end > length) end = length;
        if (end < length)
        {
            while (end > offset && (message[end] & 0xC0) == 0x80) end--;
            int space = end;
            while (space > offset && message[space] != ' ') space--;
            if (space > offset + available / 2) end = space;
        }
        if (end <= offset) break;

        for (int i = offset; i < end; i++)
        {
            char c = message[i];
            packet[written++] = c;
            if (c == '\x01' || c == '\x03' || c == '\x04' || c == '\x05') color = c;
        }
        packet[written] = '\0';
        C_SayText2(recipient, author, packet);
        offset = end;
        while (offset < length && message[offset] == ' ') offset++;
    }
}

void SanitizePanelText(char[] text, int maxlen)
{
    ReplaceString(text, maxlen, "\n", " ");
    ReplaceString(text, maxlen, "\r", " ");
}

void DecodeStoredName(char[] name, int maxlen)
{
    ReplaceString(name, maxlen, "&lt;", "<");
    ReplaceString(name, maxlen, "&gt;", ">");
    ReplaceString(name, maxlen, "&#37;", "%");
    ReplaceString(name, maxlen, "&#61;", "=");
    ReplaceString(name, maxlen, "&#42;", "*");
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

void ConnectStatsDatabase()
{
    if (g_hStatsDatabase != null || g_bStatsConnectPending)
    {
        return;
    }

    g_bStatsConnectPending = true;
    Database.Connect(Database_OnConnected, STATS_DATABASE_CONFIG);
}

public void Database_OnConnected(Database db, const char[] error, any data)
{
    g_bStatsConnectPending = false;

    if (db == null)
    {
        WriteRankLog("SQL_ERROR", "Could not connect to %s: %s", STATS_DATABASE_CONFIG, error);
        CreateTimer(5.0, Timer_RetryDatabase, _, TIMER_FLAG_NO_MAPCHANGE);
        return;
    }

    if (g_hStatsDatabase != null)
    {
        delete g_hStatsDatabase;
    }

    g_hStatsDatabase = db;
    ReadStatsDatabasePrefix();

    g_hStatsDatabase.Query(Database_OnIdentity, "SELECT DATABASE();");

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsHumanClient(client))
        {
            continue;
        }

        CreateTimer(
            PLAYER_DB_INIT_DELAY,
            Timer_InitializeStatsPlayer,
            GetClientUserId(client),
            TIMER_FLAG_NO_MAPCHANGE);
    }
}

public void Database_OnIdentity(Database db, DBResultSet results, const char[] error, any data)
{
    if (results == null)
    {
        WriteRankLog("SQL_ERROR", "Could not read selected database for %s: %s", STATS_DATABASE_CONFIG, error);
        return;
    }

    char databaseName[128] = "<none>";

    if (results.FetchRow())
    {
        results.FetchString(0, databaseName, sizeof(databaseName));
    }

    WriteRankLog(
        "SQL",
        "Connected using config \"%s\" to database \"%s\" with prefix \"%s\".",
        STATS_DATABASE_CONFIG,
        databaseName,
        g_sStatsDatabasePrefix);
}

public Action Timer_RetryDatabase(Handle timer)
{
    ConnectStatsDatabase();
    return Plugin_Stop;
}

public Action Timer_InitializeStatsPlayer(Handle timer, any userId)
{
    int client = GetClientOfUserId(userId);
    if (!IsHumanClient(client))
    {
        return Plugin_Stop;
    }

    if (g_bPlayerDbInitialized[client] || g_bPlayerDbInitPending[client])
    {
        return Plugin_Stop;
    }

    if (!RBSPData_IsMember(client))
    {
        return Plugin_Stop;
    }

    if (g_hStatsDatabase == null)
    {
        ConnectStatsDatabase();

        if (g_iPlayerDbInitRetries[client] < PLAYER_DB_MAX_RETRIES)
        {
            g_iPlayerDbInitRetries[client]++;
            CreateTimer(
                PLAYER_DB_RETRY_DELAY,
                Timer_InitializeStatsPlayer,
                userId,
                TIMER_FLAG_NO_MAPCHANGE);
        }
        else
        {
            WriteRankLog(
                "SQL_ERROR",
                "Could not initialize stats row for %N after %d retries: database unavailable.",
                client,
                PLAYER_DB_MAX_RETRIES);
        }

        return Plugin_Stop;
    }

    EnsureStatsPlayerRow(client);
    return Plugin_Stop;
}

void EnsureStatsPlayerRow(int client)
{
    if (!IsHumanClient(client)
        || !RBSPData_IsMember(client)
        || g_hStatsDatabase == null
        || g_bPlayerDbInitialized[client]
        || g_bPlayerDbInitPending[client])
    {
        return;
    }

    char steamId[32];
    if (!GetClientAuthId(client, AuthId_Steam2, steamId, sizeof(steamId), true))
    {
        WriteRankLog("SQL_ERROR", "Could not resolve Steam2 ID while initializing %N.", client);
        return;
    }

    ReadStatsDatabasePrefix();

    char escapedSteamId[65];
    g_hStatsDatabase.Escape(steamId, escapedSteamId, sizeof(escapedSteamId));

    char query[512];
    FormatEx(
        query,
        sizeof(query),
        "INSERT IGNORE INTO `%splayers` SET `steamid` = '%s';",
        g_sStatsDatabasePrefix,
        escapedSteamId);

    g_bPlayerDbInitPending[client] = true;
    g_hStatsDatabase.Query(Database_OnPlayerRowEnsured, query, GetClientUserId(client));
}

public void Database_OnPlayerRowEnsured(Database db, DBResultSet results, const char[] error, any userId)
{
    int client = GetClientOfUserId(userId);

    if (results == null)
    {
        if (IsHumanClient(client))
        {
            g_bPlayerDbInitPending[client] = false;
            WriteRankLog("SQL_ERROR", "Could not ensure stats row for %N: %s", client, error);
        }
        else
        {
            WriteRankLog("SQL_ERROR", "Could not ensure stats row for userid=%d: %s", userId, error);
        }

        return;
    }

    if (!IsHumanClient(client) || !RBSPData_IsMember(client))
    {
        return;
    }

    UpdateStatsPlayerMetadata(client);
}

void UpdateStatsPlayerMetadata(int client)
{
    if (!IsHumanClient(client) || !RBSPData_IsMember(client) || g_hStatsDatabase == null)
    {
        return;
    }

    char steamId[32];
    if (!GetClientAuthId(client, AuthId_Steam2, steamId, sizeof(steamId), true))
    {
        g_bPlayerDbInitPending[client] = false;
        WriteRankLog("SQL_ERROR", "Could not resolve Steam2 ID while updating metadata for %N.", client);
        return;
    }

    char playerName[MAX_NAME_LENGTH];
    GetClientName(client, playerName, sizeof(playerName));

    char ip[64];
    GetClientIP(client, ip, sizeof(ip), true);

    char escapedSteamId[65];
    char escapedPlayerName[(MAX_NAME_LENGTH * 2) + 1];
    char escapedIp[129];

    g_hStatsDatabase.Escape(steamId, escapedSteamId, sizeof(escapedSteamId));
    g_hStatsDatabase.Escape(playerName, escapedPlayerName, sizeof(escapedPlayerName));
    g_hStatsDatabase.Escape(ip, escapedIp, sizeof(escapedIp));

    char query[1024];
    FormatEx(
        query,
        sizeof(query),
        "UPDATE `%splayers` SET "
        ... "`lastontime` = UNIX_TIMESTAMP(), "
        ... "`playtime_realism` = `playtime_realism` + 1, "
        ... "`lastgamemode` = %d, "
        ... "`name` = '%s', "
        ... "`ip` = '%s' "
        ... "WHERE `steamid` = '%s';",
        g_sStatsDatabasePrefix,
        STATS_GAMEMODE_REALISM,
        escapedPlayerName,
        escapedIp,
        escapedSteamId);

    g_hStatsDatabase.Query(Database_OnPlayerMetadataUpdated, query, GetClientUserId(client));
}

public void Database_OnPlayerMetadataUpdated(Database db, DBResultSet results, const char[] error, any userId)
{
    int client = GetClientOfUserId(userId);

    if (results == null)
    {
        if (IsHumanClient(client))
        {
            g_bPlayerDbInitPending[client] = false;
            WriteRankLog("SQL_ERROR", "Could not update stats metadata for %N: %s", client, error);
        }
        else
        {
            WriteRankLog("SQL_ERROR", "Could not update stats metadata for userid=%d: %s", userId, error);
        }

        return;
    }

    if (!IsHumanClient(client))
    {
        return;
    }

    g_bPlayerDbInitPending[client] = false;
    g_bPlayerDbInitialized[client] = true;
    g_iPlayerDbInitRetries[client] = 0;

    WriteRankLog("SQL", "Stats player row ready for %N.", client);
}

void AddRealismPoints(int client, int points, const char[] reason)
{
    if (points == 0 || !IsHumanClient(client))
    {
        return;
    }

    if (g_hStatsDatabase == null)
    {
        WriteRankLog(
            "SQL_ERROR",
            "Dropped %d point update for %N (%s): database unavailable.",
            points,
            client,
            reason);

        ConnectStatsDatabase();
        return;
    }

    ReadStatsDatabasePrefix();

    char steamId[32];
    if (!GetClientAuthId(client, AuthId_Steam2, steamId, sizeof(steamId), true))
    {
        WriteRankLog(
            "SQL_ERROR",
            "Could not resolve Steam2 ID for %N while applying %d points (%s).",
            client,
            points,
            reason);
        return;
    }

    char playerName[MAX_NAME_LENGTH];
    GetClientName(client, playerName, sizeof(playerName));

    char escapedSteamId[65];
    g_hStatsDatabase.Escape(steamId, escapedSteamId, sizeof(escapedSteamId));

    DataPack pack = new DataPack();
    pack.WriteString(steamId);
    pack.WriteString(playerName);
    pack.WriteCell(points);
    pack.WriteString(reason);

    char query[512];
    FormatEx(
        query,
        sizeof(query),
        "UPDATE `%splayers` SET `%s` = `%s` + %d WHERE `steamid` = '%s';",
        g_sStatsDatabasePrefix,
        STATS_POINTS_COLUMN,
        STATS_POINTS_COLUMN,
        points,
        escapedSteamId);

    g_hStatsDatabase.Query(Database_OnPointUpdate, query, pack);
}

public void Database_OnPointUpdate(Database db, DBResultSet results, const char[] error, any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();

    char steamId[32];
    char playerName[MAX_NAME_LENGTH];
    int points;
    char reason[64];

    pack.ReadString(steamId, sizeof(steamId));
    pack.ReadString(playerName, sizeof(playerName));
    points = pack.ReadCell();
    pack.ReadString(reason, sizeof(reason));
    delete pack;

    if (results == null)
    {
        WriteRankLog(
            "SQL_ERROR",
            "Point update failed for %s <%s>: points=%d reason=%s error=%s",
            playerName,
            steamId,
            points,
            reason,
            error);
        return;
    }

    int affectedRows = results.AffectedRows;

    if (affectedRows <= 0)
    {
        WriteRankLog(
            "SQL",
            "Point update matched no stats row for %s <%s>: points=%d reason=%s; no points awarded.",
            playerName,
            steamId,
            points,
            reason);
        return;
    }

    WriteRankLog(
        "SQL",
        "Point update committed for %s <%s>: points=%d reason=%s affected_rows=%d.",
        playerName,
        steamId,
        points,
        reason,
        affectedRows);
}

void WriteRankLog(const char[] category, const char[] format, any ...)
{
    char message[MAX_LOG_MESSAGE];
    VFormat(message, sizeof(message), format, 3);
    LogToFileEx(g_sLogPath, "[%s] %s", category, message);
}

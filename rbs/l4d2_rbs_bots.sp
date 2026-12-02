#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS BOTS - BUILD RULES
 * 1. Author is always "ribs"; description remains empty.
 * 2. Bump PLUGIN_VERSION for every revision; match the source filename.
 * 3. Deliver complete source only; do not compile when preparing an update.
 * 4. No plugin ConVars, including a version ConVar; no engine CVar changes.
 * 5. L4D2 only; Left4DHooks required. Scene Processor is not a dependency.
 * 6. No server activity logging, player-facing text or translations.
 * 7. Keep survivor-bot rescue orders, domination hit-kills, SI shove-stagger state and AI regular-SI protections here.
 * 8. Revalidate deferred work; preserve vanilla AI wherever possible and keep existing rescue/acid priorities.
 * 9. Prefer hooks and events; no periodic weapon enforcement.
 * 10. Keep modules small; avoid conflicts with other RBS plugins.
 */

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>
#include <l4d2_rbs_tab>

#define PLUGIN_VERSION          "1.0.34"
#define TEAM_SURVIVOR           2
#define TEAM_INFECTED           3
#define CLASS_SPITTER           4
#define CLASS_TANK              8
#define FIREARM_MIN_CLIP        2
#define SLOT_HEALTH_ITEM        3
#define REVIVE_TANK_RANGE       400.0
#define REVIVE_TANK_RELEASE     500.0
#define RESCUE_RETREAT_RANGE    350.0
#define RESCUE_HOLD_RANGE       425.0
#define RESCUE_RETRY_INTERVAL   0.20
#define REVIVE_USE_RANGE        128.0
#define REVIVE_CHECK_INTERVAL   0.1
#define REACTIVE_SHOVE_RANGE    100.0
#define REACTIVE_SHOVE_WINDOW   0.25
#define PENDING_STAGGER_CHECK_INTERVAL 0.1
#define BOT_ATTACK_LOS_CHECK_INTERVAL 1.0
#define DISCONNECT_RECOVERY_DELAY 0.10
#define DISCONNECT_REPLACEMENT_WINDOW 1.0
#define DISCONNECT_DEAD_SETTLE 0.30
#define COMMON_STUMBLE_DAMAGE   0.1
#define COMMON_STUMBLE_TYPE     (1 << 25) // L4D2 DMG_STUMBLE (RBS Gnome).

#define ACID_CHECK_INTERVAL     0.1
#define ACID_FALLBACK_RADIUS    165.0
#define ACID_PATCH_RADIUS       72.0
#define ACID_HEIGHT             110.0
#define ACID_SAFE_MARGIN        20.0
#define ACID_DEATH_DURATION     4.0
#define ACID_LOOKAHEAD          0.30
#define ACID_ESCAPE_SPEED       450.0
#define ACID_SEARCH_STEP        64.0
#define ACID_SEARCH_RINGS       6
#define ACID_SEARCH_DIRECTIONS  12
#define ACID_RETRY_INTERVAL     0.20
#define ACID_MAX_ZONES          512
#define ACID_MAX_DEATH_POOLS    32
#define ACID_PROJECTILE_STEP    0.08
#define ACID_PROJECTILE_STEPS   40

public Plugin myinfo =
{
    name = "l4d2_rbs_bots",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

ConVar g_hGravity; // Read only: projectile simulation uses server gravity.
bool g_bMapActive;
bool g_bRoundEnded;
bool g_bDisconnectRecoveryQueued;
int g_iDisconnectRecoveryEpoch;
// Pending: departed userid, pre-disconnect down/dead flag, departure time (cell).
ArrayList g_hDisconnectPending;
// Replacement: bot userid, down/dead flag, event time (cell), bot state epoch.
StringMap g_hDisconnectReplacements;
int g_iReactivePulseTick[MAXPLAYERS + 1];
float g_fNextAcidCheck;
float g_fNextReviveCheck;
bool g_bTankDanger[MAXPLAYERS + 1];
int g_iRescueThreatUserId[MAXPLAYERS + 1];
bool g_bRescueGoal[MAXPLAYERS + 1];
bool g_bRescueRetreating[MAXPLAYERS + 1];
float g_fRescueGoal[MAXPLAYERS + 1][3];
float g_fNextRescueSearch[MAXPLAYERS + 1];
int g_iZoneCount;
float g_fZoneOrigin[ACID_MAX_ZONES][3];
float g_fZoneRadius[ACID_MAX_ZONES];
float g_fDeathOrigin[ACID_MAX_DEATH_POOLS][3];
float g_fDeathExpiry[ACID_MAX_DEATH_POOLS];
float g_fEscapeGoal[MAXPLAYERS + 1][3];
bool g_bEscapeGoal[MAXPLAYERS + 1];
float g_fNextEscapeSearch[MAXPLAYERS + 1];
int g_iStateEpoch[MAXPLAYERS + 1];
bool g_bCorrectionQueued[MAXPLAYERS + 1];
bool g_bCorrectingWeapon[MAXPLAYERS + 1];
int g_iShoveTargetRef[MAXPLAYERS + 1];
bool g_bCrowdShove[MAXPLAYERS + 1];
float g_fShoveUntil[MAXPLAYERS + 1];

// Migrated Realism bot rescue and domination state.
int g_iDominationDominatorUserId[MAXPLAYERS + 1];
Handle g_hDominationLOSTimer[MAXPLAYERS + 1];
Handle g_hChargerChargeLOSTimer[MAXPLAYERS + 1];
bool g_bChargerChargeLOSTracking[MAXPLAYERS + 1];
bool g_bCommandABotAvailable;

// SI shove-stagger state. One pending repeat is queued per infected player.
int g_iPlayerStaggerLatchUntilTick[MAXPLAYERS + 1];
Handle g_hPendingStaggerTimer[MAXPLAYERS + 1];
bool g_bPendingStagger[MAXPLAYERS + 1];
int g_iPendingStaggerAttackerUserId[MAXPLAYERS + 1];
bool g_bPendingStaggerHumanShove[MAXPLAYERS + 1];
float g_fPendingStaggerOrigin[MAXPLAYERS + 1][3];
int g_iBotPendingShoveDamageAttacker[MAXPLAYERS + 1];
int g_iBotPendingShoveDamageUntilTick[MAXPLAYERS + 1];

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, err_max, "Left 4 Dead 2 only.");
        return APLRes_SilentFailure;
    }
    MarkNativeAsOptional("L4D2_CommandABot");
    MarkNativeAsOptional("RBS_TAB_GetPreference");
    return APLRes_Success;
}


public void OnPluginStart()
{
    g_bCommandABotAvailable = GetFeatureStatus(FeatureType_Native, "L4D2_CommandABot") == FeatureStatus_Available;

    if (GetFeatureStatus(FeatureType_Native, "L4D_GetReserveAmmo") != FeatureStatus_Available
        || GetFeatureStatus(FeatureType_Native, "L4D_FindUseEntity") != FeatureStatus_Available
        || GetFeatureStatus(FeatureType_Native, "L4D_StopBeingRevived") != FeatureStatus_Available
        || GetFeatureStatus(FeatureType_Native, "L4D_ReviveSurvivor") != FeatureStatus_Available
        || GetFeatureStatus(FeatureType_Native, "L4D_GetNearestNavArea") != FeatureStatus_Available
        || GetFeatureStatus(FeatureType_Native, "L4D_StaggerPlayer") != FeatureStatus_Available
        || GetFeatureStatus(FeatureType_Native, "L4D_CancelStagger") != FeatureStatus_Available
        || GetFeatureStatus(FeatureType_Native, "L4D2Direct_GetNextShoveTime") != FeatureStatus_Available
        || GetFeatureStatus(FeatureType_Native, "L4D2Direct_SetNextShoveTime") != FeatureStatus_Available)
    {
        SetFailState("Required Left4DHooks natives unavailable.");
        return;
    }
    g_hDisconnectPending = new ArrayList(3);
    g_hDisconnectReplacements = new StringMap();
    g_hGravity = FindConVar("sv_gravity");
    HookEvent("weapon_fire", Event_WeaponFire, EventHookMode_Post);
    HookEventEx("ammo_pickup", Event_InventoryChanged, EventHookMode_Post);
    HookEventEx("item_pickup", Event_InventoryChanged, EventHookMode_Post);
    HookEvent("player_bot_replace", Event_Replacement, EventHookMode_Post);
    HookEvent("bot_player_replace", Event_Replacement, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerSpawn, EventHookMode_Post);
    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Pre);
    HookEvent("revive_success", Event_ReviveChanged, EventHookMode_Post);
    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);

    HookEvent("tongue_grab", Event_SmokerTongueGrab, EventHookMode_Post);
    HookEvent("ability_use", Event_DominationAbilityUse, EventHookMode_Post);
    HookEvent("choke_start", Event_DominationStarted, EventHookMode_Post);
    HookEvent("lunge_pounce", Event_DominationStarted, EventHookMode_Post);
    HookEvent("jockey_ride", Event_DominationStarted, EventHookMode_Post);
    HookEvent("charger_carry_start", Event_DominationStarted, EventHookMode_Post);
    HookEvent("charger_pummel_start", Event_DominationStarted, EventHookMode_Post);
    HookEvent("tongue_release", Event_DominationEnded, EventHookMode_Post);
    HookEvent("choke_end", Event_DominationEnded, EventHookMode_Post);
    HookEvent("tongue_broke_bent", Event_DominationEnded, EventHookMode_Post);
    HookEvent("pounce_end", Event_DominationEnded, EventHookMode_Post);
    HookEvent("jockey_ride_end", Event_DominationEnded, EventHookMode_Post);
    HookEvent("charger_carry_end", Event_DominationEnded, EventHookMode_Post);
    HookEvent("charger_pummel_end", Event_DominationEnded, EventHookMode_Post);
    HookEvent("player_team", Event_DominationPlayerTeam, EventHookMode_Post);

    g_bMapActive = true;
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client))
        {
            OnClientPutInServer(client);
        }
    }
    HookExistingCommonInfected();
    DiscoverExistingDominationsAndStartLOSTracking();
}

public void OnMapStart()
{
    g_bRoundEnded = false;
    ResetRoundState();
    g_bMapActive = true;
    HookExistingCommonInfected();
    DiscoverExistingDominationsAndStartLOSTracking();
}

public void OnMapEnd()
{
    g_bMapActive = false;
    g_bRoundEnded = true;
    ResetRoundState();
}

public void OnPluginEnd()
{
    ResetDominationState();
    ResetStaggerDenialStates();
}

public void OnClientPutInServer(int client)
{
    ClearDominationForClient(client);
    ClearPendingStagger(client);
    ClearBotPendingShoveDamage(client);
    g_iPlayerStaggerLatchUntilTick[client] = 0;
    ResetClientState(client);
    SDKHook(client, SDKHook_WeaponSwitch, OnWeaponSwitch);
    SDKHook(client, SDKHook_WeaponSwitchPost, OnWeaponSwitchPost);
    SDKHook(client, SDKHook_WeaponEquipPost, OnWeaponEquipPost);
    SDKHook(client, SDKHook_OnTakeDamage, OnSurvivorTakeDamage);
    SDKHook(client, SDKHook_OnTakeDamagePost, OnSurvivorDamagePost);
    QueueWeaponCheck(client);
}

// Snapshot the actual replacement at the handoff event, whether it happens
// before or after OnClientDisconnect. Never guess a bot by survivor character.
void RecordDisconnectReplacement(Event event, const char[] name, int bot)
{
    int playerUserId = event.GetInt("player");
    if (playerUserId <= 0) return;
    char key[16];
    IntToString(playerUserId, key, sizeof(key));
    if (StrEqual(name, "bot_player_replace"))
    {
        g_hDisconnectReplacements.Remove(key);
        return;
    }
    if (!g_bMapActive || g_bRoundEnded || bot <= 0 || !IsClientInGame(bot)
        || !IsFakeClient(bot) || GetClientTeam(bot) != TEAM_SURVIVOR) return;
    int record[4];
    record[0] = GetClientUserId(bot);
    record[1] = (!IsPlayerAlive(bot) || IsDowned(bot)) ? 1 : 0;
    record[2] = view_as<int>(GetGameTime());
    record[3] = g_iStateEpoch[bot];
    g_hDisconnectReplacements.SetArray(key, record, sizeof(record));
}

bool ReadDisconnectReplacement(int userid, float departure, int record[4])
{
    char key[16];
    IntToString(userid, key, sizeof(key));
    return g_hDisconnectReplacements.GetArray(key, record, 4)
        && FloatAbs(view_as<float>(record[2]) - departure) <= DISCONNECT_REPLACEMENT_WINDOW;
}

void ForgetDisconnectReplacement(int userid)
{
    char key[16];
    IntToString(userid, key, sizeof(key));
    g_hDisconnectReplacements.Remove(key);
}

public void OnClientDisconnect(int client)
{
    ClearDominationForClient(client);
    ClearPendingStagger(client);
    ClearBotPendingShoveDamage(client);
    g_iPlayerStaggerLatchUntilTick[client] = 0;

    if (g_bMapActive && !g_bRoundEnded && IsClientInGame(client)
        && !IsFakeClient(client))
    {
        int userid = GetClientUserId(client);
        float now = GetGameTime();
        int replacement[4];
        bool hasReplacement = ReadDisconnectReplacement(userid, now, replacement);
        bool survivor = GetClientTeam(client) == TEAM_SURVIVOR;
        if (survivor || hasReplacement)
        {
            int pending[3];
            pending[0] = userid;
            // Handoff state is authoritative if the human's properties were reset.
            pending[1] = hasReplacement ? replacement[1]
                : ((!IsPlayerAlive(client) || IsDowned(client)) ? 1 : 0);
            pending[2] = view_as<int>(now);
            g_hDisconnectPending.PushArray(pending, sizeof(pending));
            if (!g_bDisconnectRecoveryQueued)
            {
                g_bDisconnectRecoveryQueued = true;
                CreateTimer(DISCONNECT_RECOVERY_DELAY, Timer_DisconnectRecovery,
                    g_iDisconnectRecoveryEpoch, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
            }
        }
    }
    ResetClientState(client);
}

public Action Timer_DisconnectRecovery(Handle timer, int epoch)
{
    if (epoch != g_iDisconnectRecoveryEpoch) return Plugin_Stop;
    if (!g_bMapActive || g_bRoundEnded)
    {
        g_bDisconnectRecoveryQueued = false;
        g_hDisconnectPending.Clear();
        return Plugin_Stop;
    }

    float now = GetGameTime();
    bool teamRecovery = false;
    int pending[3], replacement[4];
    ArrayList bots = new ArrayList(2); // Bot userid and handoff epoch.
    for (int i = g_hDisconnectPending.Length - 1; i >= 0; i--)
    {
        g_hDisconnectPending.GetArray(i, pending, sizeof(pending));
        float departure = view_as<float>(pending[2]);
        if (ReadDisconnectReplacement(pending[0], departure, replacement))
        {
            if (replacement[1] != 0) teamRecovery = true;
            else
            {
                int botRecord[2];
                botRecord[0] = replacement[0];
                botRecord[1] = replacement[3];
                bots.PushArray(botRecord, sizeof(botRecord));
            }
        }
        else if (pending[1] != 0 && now - departure >= DISCONNECT_DEAD_SETTLE)
        {
            // A dead character may have no replacement event at all.
            teamRecovery = true;
        }
        else if (now - departure < DISCONNECT_REPLACEMENT_WINDOW) continue;
        // Standing departure without a confirmed replacement: do not heal a
        // different survivor. Discard once the short handoff window expires.
        ForgetDisconnectReplacement(pending[0]);
        g_hDisconnectPending.Erase(i);
    }

    if (teamRecovery)
    {
        for (int client = 1; client <= MaxClients; client++)
            if (IsAliveSurvivor(client)) RestoreDisconnectSurvivorHealth(client);
        for (int client = 1; client <= MaxClients; client++)
            if (IsAliveSurvivor(client)) PulseSurvivor(client);
    }
    // Confirmed standing replacements receive supplies even when a simultaneous
    // dead/incapped departure has already restored and pulsed the entire team.
    int botRecord[2];
    for (int i = 0; i < bots.Length; i++)
    {
        bots.GetArray(i, botRecord, sizeof(botRecord));
        int bot = GetClientOfUserId(botRecord[0]);
        if (!IsSurvivorBot(bot) || g_iStateEpoch[bot] != botRecord[1]) continue;
        if (!teamRecovery)
        {
            RestoreDisconnectSurvivorHealth(bot);
            if (IsSurvivorBot(bot) && GetClientUserId(bot) == botRecord[0]) PulseSurvivor(bot);
        }
        if (epoch == g_iDisconnectRecoveryEpoch && !g_bRoundEnded
            && IsSurvivorBot(bot) && GetClientUserId(bot) == botRecord[0]
            && g_iStateEpoch[bot] == botRecord[1]
            && !IsDowned(bot) && !IsHanging(bot)
            && GetPlayerWeaponSlot(bot, SLOT_HEALTH_ITEM) == -1)
        {
            // Match RBS Survival: preserve any existing medkit, defib or upgrade pack.
            GivePlayerItem(bot, "weapon_first_aid_kit");
        }
    }
    delete bots;
    if (g_hDisconnectPending.Length > 0) return Plugin_Continue;
    g_bDisconnectRecoveryQueued = false;
    return Plugin_Stop;
}

void PulseSurvivor(int client)
{
    float unusedLook[3];
    bool hasUnusedLook = false;
    ShovePulse360(client, unusedLook, hasUnusedLook);
}

void RestoreDisconnectSurvivorHealth(int client)
{
    if (!IsAliveSurvivor(client)) return;
    int userid = GetClientUserId(client);
    if (IsDowned(client) || IsHanging(client))
    {
        if (L4D_GetPlayerReviveOwner(client) > 0)
            L4D_StopBeingRevived(client, false);
        if (!IsAliveSurvivor(client) || GetClientUserId(client) != userid) return;
        L4D_ReviveSurvivor(client);
    }
    // Never write standing HP into an incapacitated or hanging survivor if
    // the native revive was rejected by the engine or another plugin.
    if (!IsAliveSurvivor(client) || GetClientUserId(client) != userid
        || IsDowned(client) || IsHanging(client)) return;

    int maxHealth = 100;
    if (HasEntProp(client, Prop_Data, "m_iMaxHealth"))
        maxHealth = GetEntProp(client, Prop_Data, "m_iMaxHealth");
    if (maxHealth <= 0) maxHealth = 100;
    SetEntityHealth(client, maxHealth);
    if (HasEntProp(client, Prop_Send, "m_healthBuffer"))
        SetEntPropFloat(client, Prop_Send, "m_healthBuffer", 0.0);
    if (HasEntProp(client, Prop_Send, "m_healthBufferTime"))
        SetEntPropFloat(client, Prop_Send, "m_healthBufferTime", GetGameTime());
    if (HasEntProp(client, Prop_Send, "m_currentReviveCount"))
        SetEntProp(client, Prop_Send, "m_currentReviveCount", 0);
    if (HasEntProp(client, Prop_Send, "m_bIsOnThirdStrike"))
        SetEntProp(client, Prop_Send, "m_bIsOnThirdStrike", 0);
    if (HasEntProp(client, Prop_Send, "m_isGoingToDie"))
        SetEntProp(client, Prop_Send, "m_isGoingToDie", 0);
}

void ResetClientState(int client)
{
    ClearPendingStagger(client);
    ClearBotPendingShoveDamage(client);
    g_iPlayerStaggerLatchUntilTick[client] = 0;
    g_iStateEpoch[client]++;
    g_bCorrectionQueued[client] = false;
    g_bCorrectingWeapon[client] = false;
    g_bEscapeGoal[client] = false;
    g_fNextEscapeSearch[client] = 0.0;
    ClearReactiveShove(client);
    g_iReactivePulseTick[client] = -1;
    g_bTankDanger[client] = false;
    ClearRescueRetreat(client);
}

void ResetRoundState()
{
    ResetDominationState();
    ResetStaggerDenialStates();
    g_iDisconnectRecoveryEpoch++;
    g_bDisconnectRecoveryQueued = false;
    g_hDisconnectPending.Clear();
    g_hDisconnectReplacements.Clear();
    g_iZoneCount = 0;
    g_fNextAcidCheck = 0.0;
    g_fNextReviveCheck = 0.0;
    for (int i = 0; i < ACID_MAX_DEATH_POOLS; i++)
        g_fDeathExpiry[i] = 0.0;
    for (int client = 1; client <= MaxClients; client++)
        ResetClientState(client);
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    g_bRoundEnded = false;
    ResetRoundState();
    g_bMapActive = true;
    for (int client = 1; client <= MaxClients; client++)
        QueueWeaponCheck(client);
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    g_bMapActive = false;
    g_bRoundEnded = true;
    ResetRoundState();
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client > 0)
    {
        ClearDominationForClient(client);
        ResetClientState(client);
        QueueWeaponCheck(client);
    }
}

public void Event_Replacement(Event event, const char[] name, bool dontBroadcast)
{
    int bot = GetClientOfUserId(event.GetInt("bot"));
    int player = GetClientOfUserId(event.GetInt("player"));
    if (player > 0)
    {
        ClearDominationForClient(player);
        ResetClientState(player);
    }
    if (bot > 0)
    {
        ClearDominationForClient(bot);
        ResetClientState(bot);
        QueueWeaponCheck(bot);
    }
    RecordDisconnectReplacement(event, name, bot);
}

// -------------------------------------------------------------------------
// Validation
// -------------------------------------------------------------------------

bool IsAliveSurvivor(int client)
{
    return client > 0 && client <= MaxClients && IsClientInGame(client)
        && GetClientTeam(client) == TEAM_SURVIVOR && IsPlayerAlive(client);
}

bool IsSurvivorBot(int client)
{
    return g_bMapActive && IsAliveSurvivor(client) && IsFakeClient(client);
}

bool IsDowned(int client)
{
    return GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0;
}

bool IsHanging(int client)
{
    return GetEntProp(client, Prop_Send, "m_isHangingFromLedge") != 0;
}


bool IsStandingBot(int client)
{
    return IsSurvivorBot(client) && !IsDowned(client) && !IsHanging(client);
}

bool CanMoveBot(int client)
{
    return IsStandingBot(client) && L4D2_GetInfectedAttacker(client) <= 0;
}

bool HasClass(int entity, const char[] expected)
{
    if (entity <= MaxClients || !IsValidEntity(entity)) return false;
    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, expected);
}

int ActiveWeapon(int client)
{
    return GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
}

// -------------------------------------------------------------------------
// Weapons: veto standard pistol switches, correct actual equipped weapon.
// -------------------------------------------------------------------------

bool PrimaryHasAmmo(int client)
{
    int primary = GetPlayerWeaponSlot(client, 0);
    if (primary <= MaxClients || !IsValidEntity(primary)) return false;
    if (GetWeaponClip(primary) > 0) return true;
    if (!HasEntProp(primary, Prop_Data, "m_iPrimaryAmmoType")) return false;
    int ammoType = GetEntProp(primary, Prop_Data, "m_iPrimaryAmmoType");
    return ammoType >= 0 && L4D_GetReserveAmmo(client, primary) > 0;
}

public Action OnWeaponSwitch(int client, int weapon)
{
    if (IsStandingBot(client) && HasClass(weapon, "weapon_pistol")
        && PrimaryHasAmmo(client))
    {
        return Plugin_Handled;
    }
    return Plugin_Continue;
}

public void OnWeaponSwitchPost(int client, int weapon)
{
    QueueWeaponCheck(client);
}

public void OnWeaponEquipPost(int client, int weapon)
{
    QueueWeaponCheck(client);
}

public void Event_InventoryChanged(Event event, const char[] name, bool dontBroadcast)
{
    QueueWeaponCheck(GetClientOfUserId(event.GetInt("userid")));
}

void QueueWeaponCheck(int client)
{
    if (!IsSurvivorBot(client) || g_bCorrectionQueued[client] || g_bCorrectingWeapon[client]) return;
    g_bCorrectionQueued[client] = true;
    DataPack data = new DataPack();
    data.WriteCell(GetClientSerial(client));
    data.WriteCell(g_iStateEpoch[client]);
    RequestFrame(Frame_WeaponCheck, data);
}

public void Frame_WeaponCheck(any payload)
{
    DataPack data = view_as<DataPack>(payload);
    data.Reset();
    int client = GetClientFromSerial(data.ReadCell());
    int epoch = data.ReadCell();
    delete data;
    if (client <= 0 || epoch != g_iStateEpoch[client]) return;
    g_bCorrectionQueued[client] = false;
    if (!IsSurvivorBot(client)) return;

    RefillFirearm(client, GetPlayerWeaponSlot(client, 0));
    RefillFirearm(client, GetPlayerWeaponSlot(client, 1));

    int active = ActiveWeapon(client);
    if (IsStandingBot(client) && HasClass(active, "weapon_pistol")
        && PrimaryHasAmmo(client))
    {
        int primary = GetPlayerWeaponSlot(client, 0);
        char classname[64];
        GetEntityClassname(primary, classname, sizeof(classname));
        g_bCorrectingWeapon[client] = true;
        FakeClientCommand(client, "use %s", classname);
        g_bCorrectingWeapon[client] = false;
    }
}

// Shared clip helpers based on l4d2_moreupgrade. Do not modify weapon scripts,
// reserve ammunition, upgraded rounds, reload state, or attack cooldowns.
int GetWeaponClip(int weapon)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon)) return -1;
    if (HasEntProp(weapon, Prop_Data, "m_iClip1"))
        return GetEntProp(weapon, Prop_Data, "m_iClip1");
    if (HasEntProp(weapon, Prop_Send, "m_iClip1"))
        return GetEntProp(weapon, Prop_Send, "m_iClip1");
    return -1;
}

void SetWeaponClip(int weapon, int clip)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon)) return;
    if (HasEntProp(weapon, Prop_Data, "m_iClip1"))
        SetEntProp(weapon, Prop_Data, "m_iClip1", clip);
    else if (HasEntProp(weapon, Prop_Send, "m_iClip1"))
        SetEntProp(weapon, Prop_Send, "m_iClip1", clip);
}

bool IsWeaponReloading(int weapon)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon)) return false;
    return (HasEntProp(weapon, Prop_Send, "m_bInReload")
            && GetEntProp(weapon, Prop_Send, "m_bInReload") != 0)
        || (HasEntProp(weapon, Prop_Data, "m_bInReload")
            && GetEntProp(weapon, Prop_Data, "m_bInReload") != 0)
        || (HasEntProp(weapon, Prop_Send, "m_reloadState")
            && GetEntProp(weapon, Prop_Send, "m_reloadState") != 0)
        || (HasEntProp(weapon, Prop_Data, "m_reloadState")
            && GetEntProp(weapon, Prop_Data, "m_reloadState") != 0);
}

bool IsManagedFirearm(int client, int weapon)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon)) return false;
    if (GetPlayerWeaponSlot(client, 0) == weapon)
    {
        // The stock launcher only holds one shell. Keep its normal reload.
        return !HasClass(weapon, "weapon_grenade_launcher")
            && GetWeaponClip(weapon) >= 0;
    }
    return GetPlayerWeaponSlot(client, 1) == weapon
        && (HasClass(weapon, "weapon_pistol") || HasClass(weapon, "weapon_pistol_magnum"));
}

void RefillFirearm(int client, int weapon)
{
    if (!IsSurvivorBot(client) || !IsManagedFirearm(client, weapon)
        || IsWeaponReloading(weapon)) return;
    int clip = GetWeaponClip(weapon);
    if (clip >= 0 && clip < FIREARM_MIN_CLIP)
        SetWeaponClip(weapon, FIREARM_MIN_CLIP);
}

bool FireEventMatchesWeapon(Event event, int weapon)
{
    char eventName[64], entityName[64];
    event.GetString("weapon", eventName, sizeof(eventName));
    GetEntityClassname(weapon, entityName, sizeof(entityName));
    if (StrContains(eventName, "weapon_", false) == 0)
        strcopy(eventName, sizeof(eventName), eventName[7]);
    if (StrContains(entityName, "weapon_", false) == 0)
        strcopy(entityName, sizeof(entityName), entityName[7]);
    return StrEqual(eventName, entityName, false)
        || (StrEqual(entityName, "rifle_m60", false) && StrEqual(eventName, "m60", false));
}

public void Event_WeaponFire(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsSurvivorBot(client)) return;
    int weapon = ActiveWeapon(client);
    if (!IsManagedFirearm(client, weapon) || !FireEventMatchesWeapon(event, weapon)) return;

    // Defer until the engine and other shot handlers have processed the round.
    // A two-round floor leaves one round after a normal single-round shot.
    DataPack data = new DataPack();
    data.WriteCell(GetClientSerial(client));
    data.WriteCell(g_iStateEpoch[client]);
    data.WriteCell(EntIndexToEntRef(weapon));
    RequestFrame(Frame_Firearm, data);
}

public void Frame_Firearm(any payload)
{
    DataPack data = view_as<DataPack>(payload);
    data.Reset();
    int client = GetClientFromSerial(data.ReadCell());
    int epoch = data.ReadCell();
    int weapon = EntRefToEntIndex(data.ReadCell());
    delete data;
    if (client <= 0 || epoch != g_iStateEpoch[client]) return;
    RefillFirearm(client, weapon);
}

// -------------------------------------------------------------------------
// Revives: proximity veto, cancellation and common-only protection.
// -------------------------------------------------------------------------

bool IsReviveRecipient(int client)
{
    return IsAliveSurvivor(client) && IsDowned(client) && !IsHanging(client);
}

// Hysteresis prevents Tank movement around the boundary from repeatedly
// cancelling and restarting a rescue. Only live spawned Tanks count.
int FindRescueTank(int target, float range)
{
    if (!IsReviveRecipient(target)) return 0;
    float origin[3], pos[3];
    GetClientAbsOrigin(target, origin);
    int nearest = 0;
    float best = range * range;
    for (int infected = 1; infected <= MaxClients; infected++)
    {
        if (!IsClientInGame(infected) || GetClientTeam(infected) != TEAM_INFECTED
            || !IsPlayerAlive(infected) || GetEntProp(infected, Prop_Send, "m_isGhost")
            || GetEntProp(infected, Prop_Send, "m_zombieClass") != CLASS_TANK) continue;
        GetClientAbsOrigin(infected, pos);
        float distance = GetVectorDistance(origin, pos, true);
        if (distance > best) continue;
        best = distance;
        nearest = infected;
    }
    return nearest;
}

bool IsReviveUnsafe(int target)
{
    if (target <= 0 || target > MaxClients) return false;
    float range = g_bTankDanger[target] ? REVIVE_TANK_RELEASE : REVIVE_TANK_RANGE;
    g_bTankDanger[target] = FindRescueTank(target, range) > 0;
    return g_bTankDanger[target];
}

void ClearRescueRetreat(int client)
{
    g_iRescueThreatUserId[client] = 0;
    g_bRescueGoal[client] = false;
    g_bRescueRetreating[client] = false;
    g_fNextRescueSearch[client] = 0.0;
}

int ActiveReviveTarget(int bot)
{
    if (!IsStandingBot(bot)) return 0;
    int target = L4D_GetPlayerReviveTarget(bot);
    if (IsReviveRecipient(target) && L4D_GetPlayerReviveOwner(target) == bot)
        return target;
    return 0;
}

void CancelUnsafeRevives()
{
    for (int target = 1; target <= MaxClients; target++)
    {
        if (!IsReviveUnsafe(target)) continue;
        int bot = L4D_GetPlayerReviveOwner(target);
        if (IsStandingBot(bot))
            L4D_StopBeingRevived(target, false);
    }
}

public void Event_ReviveChanged(Event event, const char[] name, bool dontBroadcast)
{
    // The event is not cancellable. Check live ownership on the next frame.
    g_fNextReviveCheck = 0.0;
    int target = GetClientOfUserId(event.GetInt("subject"));
    int reviver = GetClientOfUserId(event.GetInt("userid"));

    // A successful bot revive gets a deferred 360-degree crowd pulse around
    // both survivors, after the engine has finished the revive state change.
    if (g_bMapActive && StrEqual(name, "revive_success")
        && IsSurvivorBot(reviver) && IsReviveSuccessPulseAllowed(target))
        QueueReviveSuccessPulse(reviver, target);

    QueueWeaponCheck(target);
    QueueWeaponCheck(reviver);
}

bool ApplyUnsafeReviveVeto(int client, int &buttons)
{
    if (!(buttons & IN_USE)) return false;

    int target = ActiveReviveTarget(client);
    if (target <= 0) target = L4D_FindUseEntity(client, true, REVIVE_USE_RANGE);
    if (!IsReviveRecipient(target) || !IsReviveUnsafe(target)) return false;

    buttons &= ~IN_USE;
    if (ActiveReviveTarget(client) == target)
        L4D_StopBeingRevived(target, false);
    return true;
}
bool IsReviveSuccessPulseAllowed(int target)
{
    if (IsSurvivorBot(target)) return true;
    return IsRealHumanSurvivor(target)
        && IsTabPreferenceEnabled(target, "bots_secure_revive");
}

void QueueReviveSuccessPulse(int reviver, int target)
{
    if (!IsSurvivorBot(reviver) || !IsReviveSuccessPulseAllowed(target)) return;

    DataPack data = new DataPack();
    data.WriteCell(GetClientUserId(reviver));
    data.WriteCell(GetClientUserId(target));
    RequestFrame(Frame_ReviveSuccessPulse, data);
}

// Survivor bots keep unconditional Tank protection; human survivors require
// Secure Incap. No alive check on the attacker: a Tank can die before its rock lands.
bool IsTankDamageClient(int client)
{
    return client > 0 && client <= MaxClients && IsClientInGame(client)
        && GetClientTeam(client) == TEAM_INFECTED
        && GetEntProp(client, Prop_Send, "m_zombieClass") == CLASS_TANK;
}

bool IsTankDamage(int attacker, int inflictor)
{
    return IsTankDamageClient(attacker) || IsTankDamageClient(inflictor)
        || HasClass(attacker, "tank_rock") || HasClass(inflictor, "tank_rock");
}


public Action OnSurvivorTakeDamage(int victim, int &attacker, int &inflictor,
    float &damage, int &damagetype, int &weapon, float damageForce[3],
    float damagePosition[3], int damageCustom)
{
    if (damage > 0.0 && IsAliveRegularSpecialInfected(victim)
        && IsSurvivorBot(attacker)
        && !IsBotPendingShoveDamage(victim, attacker, damagetype)
        && IsDominatingRealHumanSurvivor(victim))
    {
        int dominatorHealth = GetClientHealth(victim);
        if (dominatorHealth > 0)
        {
            damage = float(dominatorHealth + 1);
            return Plugin_Changed;
        }
    }

    // Validate attacker as a living regular SI before any client-only native.
    // This safely rejects world damage and non-client entity indexes.
    // Preserve bot protection from AI SI. Human protection depends on the
    // victim's Secure Stagger preference, regardless of the stagger source.
    if (damage > 0.0 && IsAliveSurvivor(victim)
        && IsAliveRegularSpecialInfected(attacker)
        && IsStaggeredSpecialInfected(attacker)
        && IsDirectInfectedMeleeDamage(attacker, inflictor, weapon)
        && ((IsSurvivorBot(victim) && IsFakeClient(attacker))
            || (IsRealHumanSurvivor(victim)
                && IsTabPreferenceEnabled(victim, "bots_secure_stagger"))))
    {
        damage = 0.0;
        return Plugin_Handled;
    }

    // Ground incapacitation only. The hit causing incapacitation still counts.
    // Ledge-hanging survivors and non-Tank damage remain unchanged.
    if (IsAliveSurvivor(victim) && IsDowned(victim) && !IsHanging(victim)
        && IsTankDamage(attacker, inflictor)
        && (IsSurvivorBot(victim)
            || (IsRealHumanSurvivor(victim)
                && IsTabPreferenceEnabled(victim, "bots_secure_incap"))))
    {
        damage = 0.0;
        return Plugin_Handled;
    }

    if (!IsStandingBot(victim) || !HasClass(attacker, "infected")) return Plugin_Continue;
    int target = ActiveReviveTarget(victim);
    if (target > 0 && !IsReviveUnsafe(target)
        && (IsSurvivorBot(target)
            || (IsRealHumanSurvivor(target)
                && IsTabPreferenceEnabled(target, "bots_secure_revive"))))
        return Plugin_Handled;
    return Plugin_Continue;
}

// -------------------------------------------------------------------------
// Acid: predict projectile impact, read live pool footprint and anticipate
// Spitter death pools. Fire and other infected are deliberately ignored.
// -------------------------------------------------------------------------

public void OnEntityCreated(int entity, const char[] classname)
{
    if (StrEqual(classname, "spitter_projectile") || StrEqual(classname, "insect_swarm"))
        SDKHook(entity, SDKHook_SpawnPost, OnAcidSpawned);

    if (StrEqual(classname, "infected", false))
        SDKHook(entity, SDKHook_SpawnPost, OnCommonInfectedSpawned);
}

public void OnAcidSpawned(int entity)
{
    g_fNextAcidCheck = 0.0;
}

// Hook common infected only after SpawnPost, when their datamap is ready.
// Also called for already-existing infected when the plugin loads late.
void HookCommonInfectedDamage(int entity)
{
    if (!IsUsableEntity(entity) || !HasClass(entity, "infected"))
        return;

    SDKUnhook(entity, SDKHook_OnTakeDamage, OnCommonInfectedTakeDamage);
    SDKHook(entity, SDKHook_OnTakeDamage, OnCommonInfectedTakeDamage);
}

public void OnCommonInfectedSpawned(int entity)
{
    HookCommonInfectedDamage(entity);
}

void HookExistingCommonInfected()
{
    int entity = -1;
    while ((entity = FindEntityByClassname(entity, "infected")) != -1)
        HookCommonInfectedDamage(entity);
}

// Every supported non-sniper firearm used by a survivor bot kills a common
// infected in one hit. Damage type is deliberately left unchanged: no
// headshot conversion, full-gib flag, or weapon attribute modification.
public Action OnCommonInfectedTakeDamage(int victim, int &attacker, int &inflictor,
    float &damage, int &damagetype)
{
    if (damage <= 0.0
        || !IsLivingCommonInfected(victim)
        || !IsSurvivorBot(attacker)
        || !IsPlayerAlive(attacker)
        || (damagetype & DMG_BULLET) == 0)
    {
        return Plugin_Continue;
    }

    int weapon = ActiveWeapon(attacker);
    if (!IsCommonHitkillFirearm(weapon))
        return Plugin_Continue;

    if (!HasEntProp(victim, Prop_Data, "m_iHealth"))
        return Plugin_Continue;

    int health = GetEntProp(victim, Prop_Data, "m_iHealth");
    if (health <= 0)
        return Plugin_Continue;

    float lethalDamage = float(health + 1);
    if (damage >= lethalDamage)
        return Plugin_Continue;

    damage = lethalDamage;
    return Plugin_Changed;
}

bool IsCommonHitkillFirearm(int weapon)
{
    // Explicitly exclude all vanilla sniper rifles.
    if (HasClass(weapon, "weapon_hunting_rifle")
        || HasClass(weapon, "weapon_sniper_scout")
        || HasClass(weapon, "weapon_sniper_military")
        || HasClass(weapon, "weapon_sniper_awp"))
    {
        return false;
    }

    // Supported bullet firearms. Explosives, melee and utility weapons are
    // intentionally excluded because they do not use the bullet damage path.
    return HasClass(weapon, "weapon_pistol")
        || HasClass(weapon, "weapon_pistol_magnum")
        || HasClass(weapon, "weapon_smg")
        || HasClass(weapon, "weapon_smg_silenced")
        || HasClass(weapon, "weapon_smg_mp5")
        || HasClass(weapon, "weapon_rifle")
        || HasClass(weapon, "weapon_rifle_ak47")
        || HasClass(weapon, "weapon_rifle_desert")
        || HasClass(weapon, "weapon_rifle_sg552")
        || HasClass(weapon, "weapon_rifle_m60")
        || HasClass(weapon, "weapon_pumpshotgun")
        || HasClass(weapon, "weapon_shotgun_chrome")
        || HasClass(weapon, "weapon_autoshotgun")
        || HasClass(weapon, "weapon_shotgun_spas");
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client <= 0 || !IsClientInGame(client)) return;
    ClearDominationForClient(client);
    ResetClientState(client);
    if (!g_bMapActive || GetClientTeam(client) != TEAM_INFECTED
        || GetEntProp(client, Prop_Send, "m_zombieClass") != CLASS_SPITTER
        || GetEntProp(client, Prop_Send, "m_isGhost")) return;

    float pos[3];
    GetClientAbsOrigin(client, pos);
    SnapToGround(pos, 256.0);
    int slot = 0;
    for (int i = 1; i < ACID_MAX_DEATH_POOLS; i++)
        if (g_fDeathExpiry[i] < g_fDeathExpiry[slot]) slot = i;
    for (int axis = 0; axis < 3; axis++) g_fDeathOrigin[slot][axis] = pos[axis];
    g_fDeathExpiry[slot] = GetGameTime() + ACID_DEATH_DURATION;
    g_fNextAcidCheck = 0.0;
}

public void OnGameFrame()
{
    if (!g_bMapActive) return;
    float now = GetGameTime();
    if (now >= g_fNextReviveCheck)
    {
        g_fNextReviveCheck = now + REVIVE_CHECK_INTERVAL;
        CancelUnsafeRevives();
    }
    if (now < g_fNextAcidCheck) return;
    g_fNextAcidCheck = now + ACID_CHECK_INTERVAL;
    BuildAcidZones(now);
    if (g_iZoneCount == 0)
    {
        for (int client = 1; client <= MaxClients; client++)
            g_bEscapeGoal[client] = false;
    }
}

bool EntityOrigin(int entity, float pos[3])
{
    if (!IsValidEntity(entity)) return false;
    if (HasEntProp(entity, Prop_Send, "m_vecOrigin"))
        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", pos);
    else if (HasEntProp(entity, Prop_Data, "m_vecAbsOrigin"))
        GetEntPropVector(entity, Prop_Data, "m_vecAbsOrigin", pos);
    else return false;
    return true;
}

void AddAcidZone(const float pos[3], float radius)
{
    if (g_iZoneCount >= ACID_MAX_ZONES) return;
    for (int axis = 0; axis < 3; axis++) g_fZoneOrigin[g_iZoneCount][axis] = pos[axis];
    g_fZoneRadius[g_iZoneCount++] = radius;
}

void BuildAcidZones(float now)
{
    g_iZoneCount = 0;
    int entity = -1;
    float pos[3], velocity[3], impact[3];
    while ((entity = FindEntityByClassname(entity, "spitter_projectile")) != -1)
    {
        if (!EntityOrigin(entity, pos) || !HasEntProp(entity, Prop_Data, "m_vecVelocity")) continue;
        GetEntPropVector(entity, Prop_Data, "m_vecVelocity", velocity);
        if (GetVectorLength(velocity, true) < 1.0) continue;
        float gravity = g_hGravity != null ? g_hGravity.FloatValue : 800.0;
        if (HasEntProp(entity, Prop_Data, "m_flGravity"))
        {
            float scale = GetEntPropFloat(entity, Prop_Data, "m_flGravity");
            if (scale > 0.0) gravity *= scale;
        }
        if (PredictAcidImpact(pos, velocity, gravity, impact))
            AddAcidZone(impact, ACID_FALLBACK_RADIUS);
    }
    for (int i = 0; i < ACID_MAX_DEATH_POOLS; i++)
        if (g_fDeathExpiry[i] > now) AddAcidZone(g_fDeathOrigin[i], ACID_FALLBACK_RADIUS);

    entity = -1;
    while ((entity = FindEntityByClassname(entity, "insect_swarm")) != -1)
    {
        if (!EntityOrigin(entity, pos)) continue;
        if (!ReadAcidPatches(entity, pos)) AddAcidZone(pos, ACID_FALLBACK_RADIUS);
    }
}

bool ReadAcidPatches(int entity, const float origin[3])
{
    if (!HasEntProp(entity, Prop_Send, "m_fireCount")
        || !HasEntProp(entity, Prop_Send, "m_fireXDelta")
        || !HasEntProp(entity, Prop_Send, "m_fireYDelta")
        || !HasEntProp(entity, Prop_Send, "m_fireZDelta")) return false;
    int count = GetEntProp(entity, Prop_Send, "m_fireCount");
    if (count <= 0) return false;
    int size = GetEntPropArraySize(entity, Prop_Send, "m_fireXDelta");
    if (count > size) count = size;
    size = GetEntPropArraySize(entity, Prop_Send, "m_fireYDelta");
    if (count > size) count = size;
    size = GetEntPropArraySize(entity, Prop_Send, "m_fireZDelta");
    if (count > size) count = size;
    bool hasBurning = HasEntProp(entity, Prop_Send, "m_bFireIsBurning");
    if (hasBurning)
    {
        size = GetEntPropArraySize(entity, Prop_Send, "m_bFireIsBurning");
        if (count > size) count = size;
    }
    if (count <= 0) return false;
    float patch[3];
    for (int i = 0; i < count && g_iZoneCount < ACID_MAX_ZONES; i++)
    {
        if (hasBurning && !GetEntProp(entity, Prop_Send, "m_bFireIsBurning", _, i)) continue;
        patch[0] = origin[0] + float(GetEntProp(entity, Prop_Send, "m_fireXDelta", _, i));
        patch[1] = origin[1] + float(GetEntProp(entity, Prop_Send, "m_fireYDelta", _, i));
        patch[2] = origin[2] + float(GetEntProp(entity, Prop_Send, "m_fireZDelta", _, i));
        AddAcidZone(patch, ACID_PATCH_RADIUS);
    }
    return true;
}

// Ignore moving actors; world geometry and solid props stop the prediction.
public bool TraceStatic(int entity, int contentsMask, any data)
{
    if (entity == 0) return true;
    if (entity <= MaxClients || !IsValidEntity(entity)) return false;
    if (HasClass(entity, "infected") || HasClass(entity, "witch")
        || HasClass(entity, "spitter_projectile") || HasClass(entity, "insect_swarm")) return false;
    return true;
}

bool PredictAcidImpact(const float origin[3], const float initialVelocity[3],
    float gravity, float impact[3])
{
    float pos[3], velocity[3], next[3];
    for (int axis = 0; axis < 3; axis++)
    {
        pos[axis] = origin[axis];
        velocity[axis] = initialVelocity[axis];
    }
    for (int i = 0; i < ACID_PROJECTILE_STEPS; i++)
    {
        for (int axis = 0; axis < 3; axis++)
            next[axis] = pos[axis] + velocity[axis] * ACID_PROJECTILE_STEP;
        next[2] -= 0.5 * gravity * ACID_PROJECTILE_STEP * ACID_PROJECTILE_STEP;
        Handle trace = TR_TraceRayFilterEx(pos, next, MASK_SOLID, RayType_EndPoint, TraceStatic);
        bool hit = TR_DidHit(trace) && !TR_StartSolid(trace);
        if (hit) TR_GetEndPosition(impact, trace);
        delete trace;
        if (hit)
        {
            SnapToGround(impact, 256.0);
            return true;
        }
        velocity[2] -= gravity * ACID_PROJECTILE_STEP;
        pos = next;
    }
    return false;
}

bool SnapToGround(float pos[3], float drop)
{
    float start[3], end[3], normal[3];
    start = pos;
    end = pos;
    start[2] += 36.0;
    end[2] -= drop;
    Handle trace = TR_TraceRayFilterEx(start, end, MASK_PLAYERSOLID, RayType_EndPoint, TraceStatic);
    bool ok = TR_DidHit(trace) && !TR_StartSolid(trace);
    if (ok)
    {
        TR_GetPlaneNormal(trace, normal);
        ok = normal[2] >= 0.65;
        if (ok)
        {
            TR_GetEndPosition(pos, trace);
            pos[2] += 2.0;
        }
    }
    delete trace;
    return ok;
}

bool InsideZone(int zone, const float pos[3], float margin = 0.0)
{
    if (FloatAbs(pos[2] - g_fZoneOrigin[zone][2]) > ACID_HEIGHT) return false;
    float dx = pos[0] - g_fZoneOrigin[zone][0];
    float dy = pos[1] - g_fZoneOrigin[zone][1];
    float radius = g_fZoneRadius[zone] + margin;
    return dx * dx + dy * dy <= radius * radius;
}

bool InAcid(const float pos[3], float margin = 0.0)
{
    for (int i = 0; i < g_iZoneCount; i++)
        if (InsideZone(i, pos, margin)) return true;
    return false;
}

// Segment test: permit leaving a current pool, but not entering a new one.
// The analytic closest-point check also catches thin pools between endpoints.
bool CrossesNewAcid(const float start[3], const float end[3])
{
    float dx = end[0] - start[0], dy = end[1] - start[1];
    float len = dx * dx + dy * dy;
    if (len < 1.0) return false;
    float closest[3];
    for (int i = 0; i < g_iZoneCount; i++)
    {
        if (InsideZone(i, start)) continue;
        float t = ((g_fZoneOrigin[i][0] - start[0]) * dx
            + (g_fZoneOrigin[i][1] - start[1]) * dy) / len;
        if (t < 0.0) t = 0.0;
        if (t > 1.0) t = 1.0;
        closest[0] = start[0] + dx * t;
        closest[1] = start[1] + dy * t;
        closest[2] = start[2] + (end[2] - start[2]) * t;
        if (InsideZone(i, closest)) return true;
    }
    return false;
}

// Local walking route only: check supporting floor and hull along the path.
// No teleport, no long-range navigation order, no control of view angles.
bool WalkableSegment(const float start[3], const float end[3])
{
    float distance = GetVectorDistance(start, end);
    int steps = RoundToCeil(distance / 24.0);
    if (steps < 1) steps = 1;
    float previous[3], point[3];
    float mins[3] = {-16.0, -16.0, 0.0};
    float maxs[3] = {16.0, 16.0, 70.0};
    previous = start;
    previous[2] += 2.0;
    for (int i = 1; i <= steps; i++)
    {
        float t = float(i) / float(steps);
        for (int axis = 0; axis < 3; axis++) point[axis] = start[axis] + (end[axis] - start[axis]) * t;
        point[2] = previous[2];
        if (!SnapToGround(point, 32.0) || FloatAbs(point[2] - previous[2]) > 18.0) return false;
        // Raise the feet during the sweep to allow ordinary step-ups.
        float from[3], to[3];
        from = previous;
        to = point;
        from[2] += 18.0;
        to[2] += 18.0;
        Handle trace = TR_TraceHullFilterEx(from, to, mins, maxs, MASK_PLAYERSOLID, TraceStatic);
        bool blocked = TR_DidHit(trace) || TR_StartSolid(trace);
        delete trace;
        if (blocked) return false;
        trace = TR_TraceHullFilterEx(point, point, mins, maxs, MASK_PLAYERSOLID, TraceStatic);
        blocked = TR_StartSolid(trace) || TR_AllSolid(trace);
        delete trace;
        if (blocked) return false;
        previous = point;
    }
    return FloatAbs(previous[2] - end[2]) <= 24.0;
}

// Prefer short safe routes; if all exits cross overlapping acid, use the
// shortest walkable exit rather than stand still in a damaging pool.
bool FindAcidEscape(const float origin[3], float goal[3], bool allowCrossing)
{
    float candidate[3], fallback[3];
    bool foundFallback = false;
    for (int ring = 1; ring <= ACID_SEARCH_RINGS; ring++)
    {
        float radius = float(ring) * ACID_SEARCH_STEP;
        for (int direction = 0; direction < ACID_SEARCH_DIRECTIONS; direction++)
        {
            float angle = DegToRad(float(direction) * 360.0 / float(ACID_SEARCH_DIRECTIONS));
            candidate[0] = origin[0] + Cosine(angle) * radius;
            candidate[1] = origin[1] + Sine(angle) * radius;
            candidate[2] = origin[2];
            if (!SnapToGround(candidate, 64.0) || InAcid(candidate, ACID_SAFE_MARGIN)) continue;
            if (L4D_GetNearestNavArea(candidate, 64.0, false, true, true, TEAM_SURVIVOR) == 0) continue;
            bool crossing = CrossesNewAcid(origin, candidate);
            if (crossing && (!allowCrossing || foundFallback)) continue;
            if (!WalkableSegment(origin, candidate)) continue;
            if (!crossing)
            {
                for (int axis = 0; axis < 3; axis++) goal[axis] = candidate[axis];
                return true;
            }
            fallback = candidate;
            foundFallback = true;
        }
    }
    if (foundFallback)
        for (int axis = 0; axis < 3; axis++) goal[axis] = fallback[axis];
    return foundFallback;
}

// Translate world direction to command-space movement without changing aim.
void SteerTo(const float origin[3], const float goal[3], float yaw, float vel[3])
{
    float dx = goal[0] - origin[0], dy = goal[1] - origin[1];
    float length = SquareRoot(dx * dx + dy * dy);
    if (length < 1.0) return;
    float angle = DegToRad(yaw);
    float speed = ACID_ESCAPE_SPEED / length;
    vel[0] = (Cosine(angle) * dx + Sine(angle) * dy) * speed;
    vel[1] = (Sine(angle) * dx - Cosine(angle) * dy) * speed;
}

bool AvoidAcid(int client, int &buttons, float vel[3], const float angles[3])
{
    if (g_iZoneCount == 0 || !CanMoveBot(client))
    {
        g_bEscapeGoal[client] = false;
        return false;
    }
    float origin[3], projected[3];
    GetClientAbsOrigin(client, origin);
    bool inside = InAcid(origin);
    bool escaping = inside || (g_bEscapeGoal[client] && InAcid(origin, ACID_SAFE_MARGIN));
    float yaw = DegToRad(angles[1]);
    projected[0] = origin[0] + (Cosine(yaw) * vel[0] + Sine(yaw) * vel[1]) * ACID_LOOKAHEAD;
    projected[1] = origin[1] + (Sine(yaw) * vel[0] - Cosine(yaw) * vel[1]) * ACID_LOOKAHEAD;
    projected[2] = origin[2];
    bool approaching = !inside && CrossesNewAcid(origin, projected);
    if (!escaping && !approaching)
    {
        g_bEscapeGoal[client] = false;
        g_fNextEscapeSearch[client] = 0.0;
        return false;
    }

    float now = GetGameTime();
    if (g_bEscapeGoal[client] && (InAcid(g_fEscapeGoal[client], ACID_SAFE_MARGIN)
        || GetVectorDistance(origin, g_fEscapeGoal[client], true) < 256.0
        || (!escaping && CrossesNewAcid(origin, g_fEscapeGoal[client]))))
    {
        g_bEscapeGoal[client] = false;
        g_fNextEscapeSearch[client] = 0.0;
    }
    if (now >= g_fNextEscapeSearch[client])
    {
        g_fNextEscapeSearch[client] = now + ACID_RETRY_INTERVAL;
        g_bEscapeGoal[client] = FindAcidEscape(origin, g_fEscapeGoal[client], escaping);
    }
    if (!g_bEscapeGoal[client])
    {
        // If trapped, preserve vanilla escape attempts; otherwise refuse to
        // walk into a pool until a local route is available.
        if (escaping)
        {
            int reviveTarget = ActiveReviveTarget(client);
            if (reviveTarget > 0) L4D_StopBeingRevived(reviveTarget, false);
            if (buttons & IN_USE)
            {
                buttons &= ~IN_USE;
                return true;
            }
            return false;
        }
        vel[0] = 0.0;
        vel[1] = 0.0;
        buttons &= ~(IN_FORWARD | IN_BACK | IN_MOVELEFT | IN_MOVERIGHT);
        return true;
    }
    int target = ActiveReviveTarget(client);
    if (target > 0) L4D_StopBeingRevived(target, false);
    buttons &= ~(IN_USE | IN_DUCK | IN_WALK | IN_FORWARD | IN_BACK | IN_MOVELEFT | IN_MOVERIGHT);
    SteerTo(origin, g_fEscapeGoal[client], angles[1], vel);
    if (vel[0] > 1.0) buttons |= IN_FORWARD;
    else if (vel[0] < -1.0) buttons |= IN_BACK;
    if (vel[1] > 1.0) buttons |= IN_MOVERIGHT;
    else if (vel[1] < -1.0) buttons |= IN_MOVELEFT;
    return true;
}

// -------------------------------------------------------------------------
// Tank-only rescue retreat. Use the existing local ground/hull/acid checks.
// No general Tank retreat: applies only around a threatened downed survivor.
// -------------------------------------------------------------------------

int FindUnsafeRescueNear(const float origin[3])
{
    int nearest = 0;
    float best = RESCUE_HOLD_RANGE * RESCUE_HOLD_RANGE;
    float pos[3];
    for (int target = 1; target <= MaxClients; target++)
    {
        if (!g_bTankDanger[target] || !IsReviveRecipient(target)) continue;
        GetClientAbsOrigin(target, pos);
        float distance = GetVectorDistance(origin, pos, true);
        if (distance > best) continue;
        best = distance;
        nearest = target;
    }
    return nearest;
}

// Reject destinations that move closer to the threatened casualty or the
// nearby Tank when a safer route is available. Search short walkable steps.
bool FindRescueEscape(const float origin[3], const float casualty[3],
    const float tank[3], float goal[3])
{
    float candidate[3];
    float oldCasualty = GetVectorDistance(origin, casualty);
    float oldTank = GetVectorDistance(origin, tank);
    float best = -999999.0;
    bool found = false;
    for (int ring = 1; ring <= 3; ring++)
    {
        float radius = float(ring) * 64.0;
        for (int direction = 0; direction < 12; direction++)
        {
            float angle = DegToRad(float(direction) * 30.0);
            candidate[0] = origin[0] + Cosine(angle) * radius;
            candidate[1] = origin[1] + Sine(angle) * radius;
            candidate[2] = origin[2];
            if (!SnapToGround(candidate, 64.0) || InAcid(candidate, ACID_SAFE_MARGIN)
                || CrossesNewAcid(origin, candidate)) continue;
            float casualtyGain = GetVectorDistance(candidate, casualty) - oldCasualty;
            float tankGain = GetVectorDistance(candidate, tank) - oldTank;
            if (casualtyGain < 16.0 || tankGain < -16.0) continue;
            float score = casualtyGain + tankGain * 0.75;
            if (score <= best || !WalkableSegment(origin, candidate)) continue;
            if (L4D_GetNearestNavArea(candidate, 64.0, false, true, true, TEAM_SURVIVOR) == 0) continue;
            for (int axis = 0; axis < 3; axis++) goal[axis] = candidate[axis];
            best = score;
            found = true;
        }
    }
    return found;
}

bool AvoidUnsafeRescue(int client, int &buttons, float vel[3], const float angles[3])
{
    int activeRevive = ActiveReviveTarget(client);
    if (activeRevive > 0 && !IsReviveUnsafe(activeRevive))
    {
        ClearRescueRetreat(client);
        return false;
    }
    float origin[3], casualty[3], tankPos[3];
    GetClientAbsOrigin(client, origin);
    int target = FindUnsafeRescueNear(origin);
    if (target <= 0)
    {
        ClearRescueRetreat(client);
        return false;
    }
    int tank = FindRescueTank(target, REVIVE_TANK_RELEASE);
    if (tank <= 0)
    {
        ClearRescueRetreat(client);
        return false;
    }
    int userid = GetClientUserId(target);
    if (g_iRescueThreatUserId[client] != userid)
    {
        ClearRescueRetreat(client);
        g_iRescueThreatUserId[client] = userid;
    }
    GetClientAbsOrigin(target, casualty);
    GetClientAbsOrigin(tank, tankPos);
    float distance = GetVectorDistance(origin, casualty);
    float now = GetGameTime();
    // Continue a retreat until the hold boundary; do not repeatedly approach
    // the casualty after reaching it. Shooting and aim remain available.
    bool retreat = distance < RESCUE_RETREAT_RANGE
        || (g_bRescueRetreating[client] && distance < RESCUE_HOLD_RANGE);
    g_bRescueRetreating[client] = retreat;
    if (retreat)
    {
        if (g_bRescueGoal[client] && (GetVectorDistance(origin, g_fRescueGoal[client], true) < 576.0
            || InAcid(g_fRescueGoal[client], ACID_SAFE_MARGIN)
            || CrossesNewAcid(origin, g_fRescueGoal[client])
            || GetVectorDistance(g_fRescueGoal[client], tankPos) + 16.0 < GetVectorDistance(origin, tankPos)))
        {
            g_bRescueGoal[client] = false;
            g_fNextRescueSearch[client] = 0.0;
        }
        if (!g_bRescueGoal[client] && now >= g_fNextRescueSearch[client])
        {
            g_fNextRescueSearch[client] = now + RESCUE_RETRY_INTERVAL;
            g_bRescueGoal[client] = FindRescueEscape(origin, casualty, tankPos, g_fRescueGoal[client]);
        }
        if (g_bRescueGoal[client])
        {
            int active = ActiveReviveTarget(client);
            if (active == target) L4D_StopBeingRevived(target, false);
            buttons &= ~(IN_USE | IN_DUCK | IN_WALK | IN_FORWARD | IN_BACK | IN_MOVELEFT | IN_MOVERIGHT);
            SteerTo(origin, g_fRescueGoal[client], angles[1], vel);
            if (vel[0] > 1.0) buttons |= IN_FORWARD;
            else if (vel[0] < -1.0) buttons |= IN_BACK;
            if (vel[1] > 1.0) buttons |= IN_MOVERIGHT;
            else if (vel[1] < -1.0) buttons |= IN_MOVELEFT;
            return true;
        }
    }
    else g_bRescueGoal[client] = false;

    // No safe local escape, or already at the hold boundary: remove only
    // movement toward the casualty. Permit lateral/away movement and combat.
    float yaw = DegToRad(angles[1]);
    float dx = casualty[0] - origin[0], dy = casualty[1] - origin[1];
    float len = SquareRoot(dx * dx + dy * dy);
    if (len < 1.0) return false;
    dx /= len;
    dy /= len;
    float wx = Cosine(yaw) * vel[0] + Sine(yaw) * vel[1];
    float wy = Sine(yaw) * vel[0] - Cosine(yaw) * vel[1];
    float inward = wx * dx + wy * dy;
    if (inward <= 1.0) return false;
    wx -= inward * dx;
    wy -= inward * dy;
    vel[0] = Cosine(yaw) * wx + Sine(yaw) * wy;
    vel[1] = Sine(yaw) * wx - Cosine(yaw) * wy;
    buttons &= ~(IN_FORWARD | IN_BACK | IN_MOVELEFT | IN_MOVERIGHT);
    if (vel[0] > 1.0) buttons |= IN_FORWARD;
    else if (vel[0] < -1.0) buttons |= IN_BACK;
    if (vel[1] > 1.0) buttons |= IN_MOVERIGHT;
    else if (vel[1] < -1.0) buttons |= IN_MOVELEFT;
    return true;
}

// -------------------------------------------------------------------------
// Reactive shove: one short-lived request per bot, no timer or teleport.
// Common hits trigger a radial stumble response; SI retain directional shoves.
// Eye-to-target angles follow RBS Vocalize; stumble type follows RBS Gnome.
// -------------------------------------------------------------------------

void ClearReactiveShove(int client)
{
    g_iShoveTargetRef[client] = INVALID_ENT_REFERENCE;
    g_bCrowdShove[client] = false;
    g_fShoveUntil[client] = 0.0;
}

bool IsReactiveShoveTarget(int entity)
{
    if (entity > 0 && entity <= MaxClients)
    {
        if (!IsClientInGame(entity) || !IsPlayerAlive(entity)
            || GetClientTeam(entity) != TEAM_INFECTED
            || GetEntProp(entity, Prop_Send, "m_isGhost")) return false;
        int zclass = GetEntProp(entity, Prop_Send, "m_zombieClass");
        // Leave the Charger to vanilla AI: its shove rules are exceptional.
        return zclass >= 1 && zclass <= 5;
    }
    return HasClass(entity, "infected")
        && HasEntProp(entity, Prop_Data, "m_iHealth")
        && GetEntProp(entity, Prop_Data, "m_iHealth") > 0
        && (!HasEntProp(entity, Prop_Data, "m_lifeState")
            || GetEntProp(entity, Prop_Data, "m_lifeState") == 0);
}

bool IsShoveTargetNear(int client, int target)
{
    float origin[3], pos[3];
    GetClientAbsOrigin(client, origin);
    if (target <= MaxClients) GetClientAbsOrigin(target, pos);
    else if (!EntityOrigin(target, pos)) return false;
    return GetVectorDistance(origin, pos, true) <= REACTIVE_SHOVE_RANGE * REACTIVE_SHOVE_RANGE;
}

public void OnSurvivorDamagePost(int victim, int attacker, int inflictor,
    float damage, int damagetype)
{
    if (damage <= 0.0 || !CanMoveBot(victim) || ActiveReviveTarget(victim) > 0
        || attacker != inflictor || !IsReactiveShoveTarget(attacker)) return;
    if (attacker <= MaxClients && !IsShoveTargetNear(victim, attacker)) return;

    // Special infected must actually be clawing/punching, not dealing acid,
    // explosions or other indirect damage. Commons use direct contact damage.
    if (attacker <= MaxClients && !(damagetype & (DMG_SLASH | DMG_CLUB))) return;
    float now = GetGameTime();
    if (g_fShoveUntil[victim] <= now) ClearReactiveShove(victim);
    // A common hit takes priority over a later SI hit in the same command.
    if (attacker > MaxClients) g_bCrowdShove[victim] = true;
    if (!g_bCrowdShove[victim] || attacker > MaxClients)
        g_iShoveTargetRef[victim] = EntIndexToEntRef(attacker);
    g_fShoveUntil[victim] = now + REACTIVE_SHOVE_WINDOW;
}

public bool TraceShoveTarget(int entity, int contentsMask, any viewer)
{
    return entity != viewer;
}

bool GetReactiveShoveAngles(int client, int target, float angles[3])
{
    float eye[3], pos[3], direction[3];
    GetClientEyePosition(client, eye);
    if (target <= MaxClients) GetClientAbsOrigin(target, pos);
    else if (!EntityOrigin(target, pos)) return false;
    if (HasEntProp(target, Prop_Send, "m_vecMins")
        && HasEntProp(target, Prop_Send, "m_vecMaxs"))
    {
        float mins[3], maxs[3];
        GetEntPropVector(target, Prop_Send, "m_vecMins", mins);
        GetEntPropVector(target, Prop_Send, "m_vecMaxs", maxs);
        for (int axis = 0; axis < 3; axis++)
            pos[axis] += (mins[axis] + maxs[axis]) * 0.5;
    }
    else pos[2] += 40.0;

    Handle trace = TR_TraceRayFilterEx(eye, pos, MASK_SHOT,
        RayType_EndPoint, TraceShoveTarget, client);
    bool clear = !TR_DidHit(trace) || TR_GetEntityIndex(trace) == target;
    delete trace;
    if (!clear) return false;

    MakeVectorFromPoints(eye, pos, direction);
    if (GetVectorLength(direction, true) < 1.0) return false;
    GetVectorAngles(direction, angles);
    if (angles[0] > 180.0) angles[0] -= 360.0;
    if (angles[0] > 89.0) angles[0] = 89.0;
    if (angles[0] < -89.0) angles[0] = -89.0;
    angles[2] = 0.0;
    return true;
}

// Living common and special infected can be staggered. Never target Witches,
// ghosts or dying Tanks in a radial pulse.
bool IsPulseInfected(int entity)
{
    if (entity > 0 && entity <= MaxClients)
    {
        return IsClientInGame(entity) && IsPlayerAlive(entity)
            && GetClientTeam(entity) == TEAM_INFECTED
            && !GetEntProp(entity, Prop_Send, "m_isGhost") && !IsDyingTank(entity);
    }
    return HasClass(entity, "infected")
        && HasEntProp(entity, Prop_Data, "m_iHealth")
        && GetEntProp(entity, Prop_Data, "m_iHealth") > 0
        && (!HasEntProp(entity, Prop_Data, "m_lifeState")
            || GetEntProp(entity, Prop_Data, "m_lifeState") == 0);
}

// Bodies do not shield one another from a radial stagger; solid geometry does.
public bool TraceCrowdShove(int entity, int contentsMask, any viewer)
{
    return entity != viewer && !(entity > 0 && entity <= MaxClients)
        && !HasClass(entity, "infected") && !HasClass(entity, "witch")
        && !HasClass(entity, "witch_bride");
}

void CollectPulseTarget(int client, int entity, const float origin[3],
    const float eye[3], ArrayList targets, float &bestDistance,
    float fallbackLook[3], bool &hasFallbackLook)
{
    if (!IsPulseInfected(entity)) return;
    float pos[3], direction[3];
    if (entity <= MaxClients) GetClientAbsOrigin(entity, pos);
    else if (!EntityOrigin(entity, pos)) return;
    float distance = GetVectorDistance(origin, pos, true);
    if (distance > REACTIVE_SHOVE_RANGE * REACTIVE_SHOVE_RANGE) return;
    pos[2] += 40.0;
    Handle trace = TR_TraceRayFilterEx(eye, pos, MASK_SOLID,
        RayType_EndPoint, TraceCrowdShove, client);
    bool clear = !TR_DidHit(trace);
    delete trace;
    if (!clear) return;

    // Retain the old reactive bot fallback aim for commons only. The pulse
    // itself never turns the attacker or modifies any movement/buttons.
    if (entity > MaxClients && HasClass(entity, "infected") && distance < bestDistance)
    {
        MakeVectorFromPoints(eye, pos, direction);
        if (GetVectorLength(direction, true) >= 1.0)
        {
            GetVectorAngles(direction, fallbackLook);
            if (fallbackLook[0] > 180.0) fallbackLook[0] -= 360.0;
            if (fallbackLook[0] > 89.0) fallbackLook[0] = 89.0;
            if (fallbackLook[0] < -89.0) fallbackLook[0] = -89.0;
            fallbackLook[2] = 0.0;
            bestDistance = distance;
            hasFallbackLook = true;
        }
    }
    targets.Push(EntIndexToEntRef(entity));
}

// Reusable 360-degree stagger pulse. RBS Bhop's native cancel/stagger pair
// handles SI including Chargers and Tanks; common NPCs use stumble damage.
// No input injection, view changes or teleport. No additional shove cooldown.
int ShovePulse360(int client, float fallbackLook[3], bool &hasFallbackLook,
    bool requireMovableBot = false)
{
    hasFallbackLook = false;
    if (!g_bMapActive || g_bRoundEnded || !IsAliveSurvivor(client)
        || (requireMovableBot && !CanMoveBot(client))) return 0;
    int userid = GetClientUserId(client);
    float origin[3], eye[3];
    GetClientAbsOrigin(client, origin);
    GetClientEyePosition(client, eye);
    ArrayList targets = new ArrayList();
    float bestDistance = REACTIVE_SHOVE_RANGE * REACTIVE_SHOVE_RANGE + 1.0;
    int entity;
    for (entity = 1; entity <= MaxClients; entity++)
        CollectPulseTarget(client, entity, origin, eye, targets, bestDistance, fallbackLook, hasFallbackLook);
    entity = -1;
    while ((entity = FindEntityByClassname(entity, "infected")) != -1)
        CollectPulseTarget(client, entity, origin, eye, targets, bestDistance, fallbackLook, hasFallbackLook);

    int count = 0;
    for (int i = 0; i < targets.Length; i++)
    {
        if (!g_bMapActive || g_bRoundEnded || !IsAliveSurvivor(client)
            || GetClientUserId(client) != userid
            || (requireMovableBot && !CanMoveBot(client))) break;
        entity = EntRefToEntIndex(targets.Get(i));
        if (!IsPulseInfected(entity) || !IsShoveTargetNear(client, entity)) continue;
        if (entity <= MaxClients)
        {
            L4D_CancelStagger(entity);
            if (!IsPulseInfected(entity)) continue;
            L4D_StaggerPlayer(entity, client, origin);
        }
        else
        {
            SDKHooks_TakeDamage(entity, client, client, COMMON_STUMBLE_DAMAGE,
                COMMON_STUMBLE_TYPE, -1, NULL_VECTOR, origin, false);
        }
        count++;
    }
    delete targets;
    return count;
}

// Collect the visible infected around one survivor. Store the source userid
// with each entity reference so two overlapping revive pulses affect each
// infected only once.
void CollectRevivePulseTargets(int client, ArrayList targets)
{
    if (!IsAliveSurvivor(client)) return;

    float origin[3], eye[3], fallbackLook[3];
    GetClientAbsOrigin(client, origin);
    GetClientEyePosition(client, eye);
    fallbackLook[0] = 0.0;
    fallbackLook[1] = 0.0;
    fallbackLook[2] = 0.0;

    ArrayList nearby = new ArrayList();
    float bestDistance = REACTIVE_SHOVE_RANGE * REACTIVE_SHOVE_RANGE + 1.0;
    bool hasFallbackLook = false;
    int entity;

    for (entity = 1; entity <= MaxClients; entity++)
        CollectPulseTarget(client, entity, origin, eye, nearby,
            bestDistance, fallbackLook, hasFallbackLook);

    entity = -1;
    while ((entity = FindEntityByClassname(entity, "infected")) != -1)
        CollectPulseTarget(client, entity, origin, eye, nearby,
            bestDistance, fallbackLook, hasFallbackLook);

    int userid = GetClientUserId(client);
    int record[2];
    for (int i = 0; i < nearby.Length; i++)
    {
        int targetRef = nearby.Get(i);
        bool alreadyCollected = false;

        for (int j = 0; j < targets.Length; j++)
        {
            targets.GetArray(j, record, sizeof(record));
            if (record[0] == targetRef)
            {
                alreadyCollected = true;
                break;
            }
        }

        if (!alreadyCollected)
        {
            record[0] = targetRef;
            record[1] = userid;
            targets.PushArray(record, sizeof(record));
        }
    }

    delete nearby;
}

// Both survivors emit a 360-degree pulse. Infected in the overlap are
// staggered once, using the first valid survivor whose pulse reached them.
void ShovePulse360Pair(int reviver, int revived)
{
    if (!g_bMapActive || g_bRoundEnded
        || !IsSurvivorBot(reviver) || !IsAliveSurvivor(revived)) return;

    ArrayList targets = new ArrayList(2);
    CollectRevivePulseTargets(revived, targets);
    CollectRevivePulseTargets(reviver, targets);

    int record[2];
    for (int i = 0; i < targets.Length; i++)
    {
        targets.GetArray(i, record, sizeof(record));
        int source = GetClientOfUserId(record[1]);
        int entity = EntRefToEntIndex(record[0]);

        if (!IsAliveSurvivor(source) || GetClientUserId(source) != record[1]
            || !IsPulseInfected(entity) || !IsShoveTargetNear(source, entity))
            continue;

        float origin[3];
        GetClientAbsOrigin(source, origin);

        if (entity <= MaxClients)
        {
            L4D_CancelStagger(entity);
            if (!IsPulseInfected(entity)) continue;
            L4D_StaggerPlayer(entity, source, origin);
        }
        else
        {
            SDKHooks_TakeDamage(entity, source, source, COMMON_STUMBLE_DAMAGE,
                COMMON_STUMBLE_TYPE, -1, NULL_VECTOR, origin, false);
        }
    }

    delete targets;
}

public void Frame_ReviveSuccessPulse(any payload)
{
    DataPack data = view_as<DataPack>(payload);
    data.Reset();
    int reviverUserid = data.ReadCell();
    int targetUserid = data.ReadCell();
    delete data;

    if (!g_bMapActive || g_bRoundEnded) return;

    int reviver = GetClientOfUserId(reviverUserid);
    int target = GetClientOfUserId(targetUserid);
    if (!IsSurvivorBot(reviver) || !IsReviveSuccessPulseAllowed(target)
        || GetClientUserId(reviver) != reviverUserid
        || GetClientUserId(target) != targetUserid) return;

    ShovePulse360Pair(reviver, target);
}

// Left4DHooks calls this when a survivor actually starts a native shove,
// including a miss. Do not use held IN_ATTACK2 or hit-only events.
public void L4D_OnSwingStart(int client, int weapon)
{
    if (!IsSurvivorBot(client) || g_bRoundEnded) return;
    // The old immediate reactive pulse may already have fired in this exact
    // tick. It is the same bot and same radial effect, not another cooldown.
    if (g_iReactivePulseTick[client] == GetGameTickCount())
    {
        g_iReactivePulseTick[client] = -1;
        return;
    }
    PulseSurvivor(client);
}

bool ApplyReactiveShove(int client, int &buttons, float vel[3], float angles[3])
{
    if (g_fShoveUntil[client] <= 0.0) return false;
    float now = GetGameTime();
    if (now >= g_fShoveUntil[client] || ActiveReviveTarget(client) > 0
        || (buttons & IN_USE))
    {
        ClearReactiveShove(client);
        return false;
    }
    int target = EntRefToEntIndex(g_iShoveTargetRef[client]);
    bool crowd = g_bCrowdShove[client];
    ClearReactiveShove(client); // Coalesce incoming hits into one response.

    float look[3], fallbackLook[3];
    bool hasLook = IsReactiveShoveTarget(target) && IsShoveTargetNear(client, target)
        && GetReactiveShoveAngles(client, target, look);
    if (crowd)
    {
        bool hasFallbackLook = false;
        int count = ShovePulse360(client, fallbackLook, hasFallbackLook, true);
        if (count > 0) g_iReactivePulseTick[client] = GetGameTickCount();
        if (!hasLook && hasFallbackLook)
        {
            for (int axis = 0; axis < 3; axis++) look[axis] = fallbackLook[axis];
            hasLook = true;
        }
        if (count == 0 && !hasLook) return false;
    }
    else if (!hasLook) return false;

    // The engine may still impose an animation/weapon delay. Crowd stumble
    // is independent of the visual shove command actually being accepted.
    if (!hasLook)
    {
        for (int axis = 0; axis < 3; axis++) look[axis] = angles[axis];
    }

    // Preserve the original world-space movement when changing the view yaw.
    float delta = DegToRad(look[1] - angles[1]);
    float forwardMove = vel[0], side = vel[1];
    vel[0] = Cosine(delta) * forwardMove - Sine(delta) * side;
    vel[1] = Sine(delta) * forwardMove + Cosine(delta) * side;
    buttons &= ~(IN_ATTACK | IN_FORWARD | IN_BACK | IN_MOVELEFT | IN_MOVERIGHT);
    if (vel[0] > 1.0) buttons |= IN_FORWARD;
    else if (vel[0] < -1.0) buttons |= IN_BACK;
    if (vel[1] > 1.0) buttons |= IN_MOVERIGHT;
    else if (vel[1] < -1.0) buttons |= IN_MOVELEFT;
    for (int axis = 0; axis < 3; axis++) angles[axis] = look[axis];
    buttons |= IN_ATTACK2;
    return true;
}

// -------------------------------------------------------------------------
// Command-time interventions: fatigue, revive veto, acid and reactive shove.
// -------------------------------------------------------------------------

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3],
    float angles[3], int &weapon, int &subtype, int &cmdnum, int &tickcount,
    int &seed, int mouse[2])
{
    bool changed = false;

    if (!IsSurvivorBot(client)) return Plugin_Continue;
    if (HasEntProp(client, Prop_Send, "m_iShovePenalty")
        && GetEntProp(client, Prop_Send, "m_iShovePenalty") != 0)
        SetEntProp(client, Prop_Send, "m_iShovePenalty", 0);

    if (!CanMoveBot(client))
    {
        ClearReactiveShove(client);
        ClearRescueRetreat(client);
        return Plugin_Continue;
    }

    // Do not let a bot begin or continue a revive inside an unsafe Tank zone.
    if (ApplyUnsafeReviveVeto(client, buttons)) changed = true;

    bool acidMove = AvoidAcid(client, buttons, vel, angles);
    bool rescueMove = false;
    if (!acidMove && !g_bEscapeGoal[client])
        rescueMove = AvoidUnsafeRescue(client, buttons, vel, angles);
    changed = changed || acidMove || rescueMove;

    if (acidMove || g_bEscapeGoal[client]) ClearReactiveShove(client);

    // Reactive shove preserves world-space movement, including Tank rescue retreat.
    if (!acidMove && !g_bEscapeGoal[client] && g_fShoveUntil[client] > 0.0)
    {
        float origin[3];
        GetClientAbsOrigin(client, origin);
        if (InAcid(origin)) ClearReactiveShove(client);
        else if (ApplyReactiveShove(client, buttons, vel, angles)) changed = true;
    }

    // Remove the engine's survivor shove cooldown for bot shove attempts.
    // Never change global CVars, player weapon attack timers or human state.
    if ((buttons & IN_ATTACK2) && ActiveReviveTarget(client) <= 0 && !(buttons & IN_USE))
    {
        float now = GetGameTime();
        if (L4D2Direct_GetNextShoveTime(client) > now)
            L4D2Direct_SetNextShoveTime(client, now);
    }

    return changed ? Plugin_Changed : Plugin_Continue;
}
// -------------------------------------------------------------------------
// Migrated Realism bot rescue behavior: attack orders for visible dominators.
// -------------------------------------------------------------------------

public void Event_SmokerTongueGrab(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("victim"));
    int smoker = GetClientOfUserId(event.GetInt("userid"));

    if (!IsRealHumanSurvivor(victim)
        || !IsAliveRegularSpecialInfected(smoker)
        || L4D2_GetPlayerZombieClass(smoker) != L4D2ZombieClass_Smoker)
    {
        return;
    }

    SetDominationTarget(victim, smoker);
    if (g_iDominationDominatorUserId[victim] == GetClientUserId(smoker))
        StartDominationLOSTracking(victim);
}

public void Event_DominationStarted(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("victim"));
    int attacker = GetClientOfUserId(event.GetInt("userid"));

    if (!IsRealHumanSurvivor(victim))
        return;

    if (!IsAliveRegularSpecialInfected(attacker))
        attacker = GetDominatingSpecialInfected(victim);

    if (!IsAliveRegularSpecialInfected(attacker))
        return;

    SetDominationTarget(victim, attacker);
    if (g_iDominationDominatorUserId[victim] == GetClientUserId(attacker))
        StartDominationLOSTracking(victim);
}

public void Event_DominationEnded(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("victim"));
    if (victim > 0 && victim <= MaxClients)
    {
        g_iDominationDominatorUserId[victim] = 0;
        StopDominationLOSTracking(victim);
    }
}

public void Event_DominationAbilityUse(Event event, const char[] name, bool dontBroadcast)
{
    char ability[32];
    event.GetString("ability", ability, sizeof(ability));
    if (!StrEqual(ability, "ability_charge"))
        return;

    int charger = GetClientOfUserId(event.GetInt("userid"));
    if (!IsAliveRegularSpecialInfected(charger)
        || L4D2_GetPlayerZombieClass(charger) != L4D2ZombieClass_Charger)
        return;

    StartChargerChargeLOSTracking(charger);
}

public void Event_DominationPlayerTeam(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client > 0)
        ClearDominationForClient(client);
}

void ResetDominationState()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        StopDominationLOSTracking(client);
        StopChargerChargeLOSTracking(client);
        g_iDominationDominatorUserId[client] = 0;
    }
}

void ClearDominationForClient(int client)
{
    if (client <= 0 || client > MaxClients)
        return;

    int userId = GetClientUserId(client);
    StopDominationLOSTracking(client);
    g_iDominationDominatorUserId[client] = 0;
    StopChargerChargeLOSTracking(client);

    if (userId <= 0)
        return;

    for (int victim = 1; victim <= MaxClients; victim++)
    {
        if (g_iDominationDominatorUserId[victim] == userId)
        {
            g_iDominationDominatorUserId[victim] = 0;
            StopDominationLOSTracking(victim);
        }
    }
}

bool SetDominationTarget(int victim, int dominator)
{
    if (!IsRealHumanSurvivor(victim) || !IsAliveRegularSpecialInfected(dominator))
        return false;

    int dominatorUserId = GetClientUserId(dominator);
    if (dominatorUserId <= 0 || g_iDominationDominatorUserId[victim] == dominatorUserId)
        return false;

    g_iDominationDominatorUserId[victim] = dominatorUserId;
    return true;
}

void StartDominationLOSTracking(int victim)
{
    if (!IsRealHumanSurvivor(victim)
        || g_iDominationDominatorUserId[victim] <= 0
        || g_hDominationLOSTimer[victim] != null)
        return;

    int dominator = GetClientOfUserId(g_iDominationDominatorUserId[victim]);
    if (dominator > 0
        && IsAliveRegularSpecialInfected(dominator)
        && L4D2_GetPlayerZombieClass(dominator) == L4D2ZombieClass_Charger
        && g_hChargerChargeLOSTimer[dominator] != null)
        return;

    int victimUserId = GetClientUserId(victim);
    if (victimUserId <= 0)
        return;

    g_hDominationLOSTimer[victim] = CreateTimer(
        BOT_ATTACK_LOS_CHECK_INTERVAL,
        Timer_CheckDominationLOS,
        victimUserId,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );
}

void StopDominationLOSTracking(int victim)
{
    if (victim <= 0 || victim > MaxClients)
        return;

    if (g_hDominationLOSTimer[victim] != null)
    {
        delete g_hDominationLOSTimer[victim];
        g_hDominationLOSTimer[victim] = null;
    }
}

public Action Timer_CheckDominationLOS(Handle timer, any victimUserId)
{
    int victim = GetClientOfUserId(victimUserId);
    if (victim <= 0 || victim > MaxClients)
        return Plugin_Stop;

    if (g_hDominationLOSTimer[victim] != timer)
        return Plugin_Stop;

    int dominator = GetClientOfUserId(g_iDominationDominatorUserId[victim]);
    if (!IsRealHumanSurvivor(victim) || !IsAliveRegularSpecialInfected(dominator))
    {
        g_iDominationDominatorUserId[victim] = 0;
        g_hDominationLOSTimer[victim] = null;
        return Plugin_Stop;
    }

    // Keep tracking active while OFF so enabling the preference mid-domination
    // takes effect on the next LOS check.
    if (IsTabPreferenceEnabled(victim, "bots_faster_reaction"))
        IssueAttackOrderToVisibleSurvivorBots(dominator);
    return Plugin_Continue;
}

void StartChargerChargeLOSTracking(int charger)
{
    if (!IsAliveRegularSpecialInfected(charger)
        || L4D2_GetPlayerZombieClass(charger) != L4D2ZombieClass_Charger)
        return;

    if (g_hChargerChargeLOSTimer[charger] != null)
    {
        g_bChargerChargeLOSTracking[charger] = true;
        return;
    }

    int chargerUserId = GetClientUserId(charger);
    if (chargerUserId <= 0)
        return;

    g_bChargerChargeLOSTracking[charger] = true;

    for (int victim = 1; victim <= MaxClients; victim++)
    {
        if (g_iDominationDominatorUserId[victim] == chargerUserId)
            StopDominationLOSTracking(victim);
    }

    g_hChargerChargeLOSTimer[charger] = CreateTimer(
        BOT_ATTACK_LOS_CHECK_INTERVAL,
        Timer_CheckChargerChargeLOS,
        chargerUserId,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );

    if (g_hChargerChargeLOSTimer[charger] == null)
        g_bChargerChargeLOSTracking[charger] = false;
}

void StopChargerChargeLOSTracking(int charger)
{
    if (charger <= 0 || charger > MaxClients)
        return;

    g_bChargerChargeLOSTracking[charger] = false;
    if (g_hChargerChargeLOSTimer[charger] != null)
    {
        delete g_hChargerChargeLOSTimer[charger];
        g_hChargerChargeLOSTimer[charger] = null;
    }
}

public Action Timer_CheckChargerChargeLOS(Handle timer, any chargerUserId)
{
    int charger = GetClientOfUserId(chargerUserId);
    if (charger <= 0 || charger > MaxClients)
        return Plugin_Stop;

    if (g_hChargerChargeLOSTimer[charger] != timer)
        return Plugin_Stop;

    if (!g_bChargerChargeLOSTracking[charger]
        || !IsAliveRegularSpecialInfected(charger)
        || L4D2_GetPlayerZombieClass(charger) != L4D2ZombieClass_Charger)
    {
        g_bChargerChargeLOSTracking[charger] = false;
        g_hChargerChargeLOSTimer[charger] = null;
        return Plugin_Stop;
    }

    IssueAttackOrderToVisibleSurvivorBots(charger);
    return Plugin_Continue;
}

void IssueAttackOrderToVisibleSurvivorBots(int dominator)
{
    if (!g_bCommandABotAvailable || !IsAliveRegularSpecialInfected(dominator))
        return;

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsSurvivorBot(bot))
            continue;

        if (HasClearViewToEntity(bot, dominator))
            L4D2_CommandABot(bot, dominator, BOT_CMD_ATTACK);
    }
}

void DiscoverExistingDominationsAndStartLOSTracking()
{
    for (int victim = 1; victim <= MaxClients; victim++)
    {
        if (!IsRealHumanSurvivor(victim))
            continue;

        int dominator = GetDominatingSpecialInfected(victim);
        if (IsAliveRegularSpecialInfected(dominator))
        {
            SetDominationTarget(victim, dominator);
            if (g_iDominationDominatorUserId[victim] == GetClientUserId(dominator))
                StartDominationLOSTracking(victim);
        }
    }
}

int GetDominatingSpecialInfected(int victim)
{
    if (!IsRealHumanSurvivor(victim))
        return -1;

    int dominator = -1;
    if (GetFeatureStatus(FeatureType_Native, "L4D2_GetSpecialInfectedDominatingMe") == FeatureStatus_Available)
        dominator = L4D2_GetSpecialInfectedDominatingMe(victim);

    if (dominator <= 0)
        dominator = GetDominatingInfectedFromSendProps(victim);

    return dominator;
}

int GetDominatingInfectedFromSendProps(int victim)
{
    int dominator = GetSendPropEntityOrDefault(victim, "m_pummelAttacker", -1);
    if (dominator > 0) return dominator;

    dominator = GetSendPropEntityOrDefault(victim, "m_carryAttacker", -1);
    if (dominator > 0) return dominator;

    dominator = GetSendPropEntityOrDefault(victim, "m_pounceAttacker", -1);
    if (dominator > 0) return dominator;

    dominator = GetSendPropEntityOrDefault(victim, "m_tongueOwner", -1);
    if (dominator > 0) return dominator;

    return GetSendPropEntityOrDefault(victim, "m_jockeyAttacker", -1);
}

int GetSendPropEntityOrDefault(int client, const char[] prop, int defaultValue)
{
    if (IsAliveSurvivor(client) && HasEntProp(client, Prop_Send, prop))
        return GetEntPropEnt(client, Prop_Send, prop);

    return defaultValue;
}

// True only when this dominator currently pins a human with Faster Reaction ON.
bool IsDominatingRealHumanSurvivor(int dominator)
{
    if (!IsAliveRegularSpecialInfected(dominator))
        return false;

    int dominatorUserId = GetClientUserId(dominator);
    if (dominatorUserId <= 0)
        return false;

    for (int victim = 1; victim <= MaxClients; victim++)
    {
        if (g_iDominationDominatorUserId[victim] != dominatorUserId)
            continue;

        if (!IsRealHumanSurvivor(victim))
        {
            g_iDominationDominatorUserId[victim] = 0;
            continue;
        }

        if (IsTabPreferenceEnabled(victim, "bots_faster_reaction"))
            return true;
    }

    return false;
}

bool IsRealHumanSurvivor(int client)
{
    return IsAliveSurvivor(client) && !IsFakeClient(client);
}

// -------------------------------------------------------------------------
// Migrated Realism SI shove-stagger queue and stagger protections.
// -------------------------------------------------------------------------

public Action L4D2_OnEntityShoved(
    int client,
    int entity,
    int weapon,
    float vecDir[3],
    bool bIsHighPounce
)
{
    if (IsSurvivorBot(client) && IsAliveSpecialInfected(entity))
    {
        g_iBotPendingShoveDamageAttacker[entity] = client;
        g_iBotPendingShoveDamageUntilTick[entity] = GetGameTickCount() + 1;
    }

    return Plugin_Continue;
}

bool IsBotPendingShoveDamage(int victim, int attacker, int damageType)
{
    if (victim <= 0 || victim > MaxClients
        || attacker <= 0 || attacker > MaxClients
        || !IsAliveSpecialInfected(victim)
        || !IsSurvivorBot(attacker)
        || g_iBotPendingShoveDamageAttacker[victim] != attacker
        || GetGameTickCount() > g_iBotPendingShoveDamageUntilTick[victim])
    {
        return false;
    }

    return (damageType & (DMG_CLUB | DMG_SLASH)) != 0
        && (damageType & DMG_SLOWBURN) == 0;
}

void ClearBotPendingShoveDamage(int client)
{
    if (client <= 0 || client > MaxClients)
        return;

    g_iBotPendingShoveDamageAttacker[client] = 0;
    g_iBotPendingShoveDamageUntilTick[client] = 0;
}

public Action L4D_OnShovedBySurvivor(int client, int victim, const float vecDir[3])
{
    if (!IsAliveSurvivor(client) || !IsAliveSpecialInfected(victim))
        return Plugin_Continue;

    // Human shoves use the enhanced stagger path only with Secure Stagger ON.
    // Survivor bots retain the existing behavior unconditionally.
    if (!IsFakeClient(client)
        && !IsTabPreferenceEnabled(client, "bots_secure_stagger"))
        return Plugin_Continue;

    // Charger keeps native shove handling; Tank retains its one-time fallback.
    if (L4D2_GetPlayerZombieClass(victim) == L4D2ZombieClass_Charger)
        return Plugin_Continue;

    if (IsRepeatStaggerSpecialInfected(victim)
        && (IsStaggeredSpecialInfected(victim) || g_bPendingStagger[victim]))
    {
        QueuePendingStagger(client, victim);
    }

    return Plugin_Continue;
}

public void L4D_OnShovedBySurvivor_Post(int client, int victim, const float vecDir[3])
{
    ApplyShoveStaggerFallback(client, victim);
}

public void L4D_OnShovedBySurvivor_PostHandled(int client, int victim, const float vecDir[3])
{
    ApplyShoveStaggerFallback(client, victim);
}

void ApplyShoveStaggerFallback(int client, int victim)
{
    if (!IsAliveSurvivor(client) || !IsAliveSpecialInfected(victim))
        return;

    // Recheck at post time; a human who is not authorized keeps engine behavior.
    if (!IsFakeClient(client)
        && !IsTabPreferenceEnabled(client, "bots_secure_stagger"))
        return;

    bool repeatClass = IsRepeatStaggerSpecialInfected(victim);
    bool tankClass = L4D2_GetPlayerZombieClass(victim) == L4D2ZombieClass_Tank;
    if (!repeatClass && !tankClass)
        return;

    if (IsStaggeredSpecialInfected(victim) || g_bPendingStagger[victim])
        return;

    float sourceOrigin[3];
    GetClientAbsOrigin(client, sourceOrigin);
    L4D_StaggerPlayer(victim, client, sourceOrigin);
    LatchInitialPlayerStagger(victim);
}

void QueuePendingStagger(int attacker, int victim)
{
    if (!IsAliveSurvivor(attacker) || !IsAliveSpecialInfected(victim))
        return;

    g_bPendingStagger[victim] = true;
    g_iPendingStaggerAttackerUserId[victim] = GetClientUserId(attacker);
    g_bPendingStaggerHumanShove[victim] = !IsFakeClient(attacker);
    GetClientAbsOrigin(attacker, g_fPendingStaggerOrigin[victim]);

    if (g_hPendingStaggerTimer[victim] == null)
    {
        g_hPendingStaggerTimer[victim] = CreateTimer(
            PENDING_STAGGER_CHECK_INTERVAL,
            Timer_CheckPendingStagger,
            GetClientUserId(victim),
            TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
        );

        if (g_hPendingStaggerTimer[victim] == null)
        {
            g_bPendingStagger[victim] = false;
            g_iPendingStaggerAttackerUserId[victim] = 0;
            g_bPendingStaggerHumanShove[victim] = false;
        }
    }
}

public Action Timer_CheckPendingStagger(Handle timer, any userid)
{
    int victim = GetClientOfUserId(userid);
    if (victim <= 0 || victim > MaxClients)
        return Plugin_Stop;

    if (g_hPendingStaggerTimer[victim] != timer)
        return Plugin_Stop;

    if (!g_bPendingStagger[victim] || !IsRepeatStaggerSpecialInfected(victim))
    {
        g_hPendingStaggerTimer[victim] = null;
        g_bPendingStagger[victim] = false;
        g_iPendingStaggerAttackerUserId[victim] = 0;
        g_bPendingStaggerHumanShove[victim] = false;
        return Plugin_Stop;
    }

    int attackerUserid = g_iPendingStaggerAttackerUserId[victim];
    bool humanShove = g_bPendingStaggerHumanShove[victim];
    int attacker = GetClientOfUserId(attackerUserid);

    if (humanShove)
    {
        // Cancel promptly if the original human disconnects, changes team,
        // loses membership or turns Secure Stagger OFF while the repeat waits.
        if (attacker <= 0 || !IsRealInGameClient(attacker)
            || GetClientUserId(attacker) != attackerUserid
            || GetClientTeam(attacker) != TEAM_SURVIVOR
            || !IsTabPreferenceEnabled(attacker, "bots_secure_stagger"))
        {
            g_hPendingStaggerTimer[victim] = null;
            g_bPendingStagger[victim] = false;
            g_iPendingStaggerAttackerUserId[victim] = 0;
            g_bPendingStaggerHumanShove[victim] = false;
            return Plugin_Stop;
        }
    }
    else if (!IsAliveSurvivor(attacker))
    {
        // Preserve bot-initiated repeat behavior if its original source is gone.
        attacker = 0;
    }

    if (IsSpecialInfectedCurrentlyStaggering(victim))
        return Plugin_Continue;

    float sourceOrigin[3];
    for (int axis = 0; axis < 3; axis++)
        sourceOrigin[axis] = g_fPendingStaggerOrigin[victim][axis];

    g_hPendingStaggerTimer[victim] = null;
    g_bPendingStagger[victim] = false;
    g_iPendingStaggerAttackerUserId[victim] = 0;
    g_bPendingStaggerHumanShove[victim] = false;

    if (humanShove && !IsPlayerAlive(attacker))
        attacker = 0;

    L4D_StaggerPlayer(victim, attacker, sourceOrigin);
    LatchInitialPlayerStagger(victim);
    return Plugin_Stop;
}

public void L4D2_OnStagger_Post(int client, int source)
{
    LatchInitialPlayerStagger(client);
}

public void L4D_OnCancelStagger_Post(int client)
{
    if (client > 0 && client <= MaxClients)
        g_iPlayerStaggerLatchUntilTick[client] = 0;
}

bool IsRepeatStaggerSpecialInfected(int client)
{
    if (!IsAliveSpecialInfected(client))
        return false;

    switch (L4D2_GetPlayerZombieClass(client))
    {
        case L4D2ZombieClass_Smoker,
            L4D2ZombieClass_Boomer,
            L4D2ZombieClass_Hunter,
            L4D2ZombieClass_Spitter,
            L4D2ZombieClass_Jockey:
            return true;
    }

    return false;
}

bool IsStaggeredSpecialInfected(int client)
{
    if (!IsAliveSpecialInfected(client))
        return false;

    return g_bPendingStagger[client]
        || g_iPlayerStaggerLatchUntilTick[client] >= GetGameTickCount()
        || IsSpecialInfectedCurrentlyStaggering(client);
}

bool IsSpecialInfectedCurrentlyStaggering(int client)
{
    if (!IsAliveSpecialInfected(client))
        return false;

    static int queuedStaggerTypeOffset = -1;
    if (queuedStaggerTypeOffset == -1)
    {
        int staggerDistOffset = FindSendPropInfo("CTerrorPlayer", "m_staggerDist");
        if (staggerDistOffset == -1)
            return false;

        queuedStaggerTypeOffset = staggerDistOffset + 4;
    }

    if (GetEntData(client, queuedStaggerTypeOffset, 4) != -1)
        return true;

    if (GetGameTime() >= GetEntPropFloat(client, Prop_Send, "m_staggerTimer", 1))
        return false;

    float staggerStart[3], currentOrigin[3];
    GetEntPropVector(client, Prop_Send, "m_staggerStart", staggerStart);
    GetEntPropVector(client, Prop_Send, "m_vecOrigin", currentOrigin);

    float staggerDistance = GetEntPropFloat(client, Prop_Send, "m_staggerDist");
    return GetVectorDistance(staggerStart, currentOrigin) <= staggerDistance;
}

void LatchInitialPlayerStagger(int client)
{
    if (IsAliveSpecialInfected(client))
        g_iPlayerStaggerLatchUntilTick[client] = GetGameTickCount() + 1;
}

void ClearPendingStagger(int client)
{
    if (client <= 0 || client > MaxClients)
        return;

    if (g_hPendingStaggerTimer[client] != null)
    {
        KillTimer(g_hPendingStaggerTimer[client]);
        g_hPendingStaggerTimer[client] = null;
    }

    g_bPendingStagger[client] = false;
    g_iPendingStaggerAttackerUserId[client] = 0;
    g_bPendingStaggerHumanShove[client] = false;
    for (int axis = 0; axis < 3; axis++)
        g_fPendingStaggerOrigin[client][axis] = 0.0;
}

void ResetStaggerDenialStates()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        g_iPlayerStaggerLatchUntilTick[client] = 0;
        ClearPendingStagger(client);
        ClearBotPendingShoveDamage(client);
    }
}

bool IsAliveSpecialInfected(int client)
{
    if (client <= 0 || client > MaxClients || !IsClientInGame(client)
        || !IsPlayerAlive(client) || GetClientTeam(client) != TEAM_INFECTED)
        return false;

    switch (L4D2_GetPlayerZombieClass(client))
    {
        case L4D2ZombieClass_Smoker,
            L4D2ZombieClass_Boomer,
            L4D2ZombieClass_Hunter,
            L4D2ZombieClass_Spitter,
            L4D2ZombieClass_Jockey,
            L4D2ZombieClass_Charger,
            L4D2ZombieClass_Tank:
            return true;
    }

    return false;
}

bool IsAliveRegularSpecialInfected(int client)
{
    if (!IsAliveSpecialInfected(client))
        return false;

    switch (L4D2_GetPlayerZombieClass(client))
    {
        case L4D2ZombieClass_Smoker,
            L4D2ZombieClass_Boomer,
            L4D2ZombieClass_Hunter,
            L4D2ZombieClass_Spitter,
            L4D2ZombieClass_Jockey,
            L4D2ZombieClass_Charger:
            return true;
    }

    return false;
}

bool IsDirectInfectedMeleeDamage(int attacker, int inflictor, int weapon)
{
    if (inflictor == attacker || inflictor <= 0)
        return true;

    return IsClawEntity(inflictor) || IsClawEntity(weapon);
}

bool IsClawEntity(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
        return false;

    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrContains(classname, "_claw", false) != -1;
}

// Shared helpers retained by Bots-owned AI, rescue and damage modules.

bool IsRealInGameClient(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

bool IsTabPreferenceEnabled(int client, const char[] preference)
{
    if (!IsRealInGameClient(client)
        || GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference") != FeatureStatus_Available)
        return false;

    char value[8];
    value[0] = '\0';
    return RBS_TAB_GetPreference(client, preference, value, sizeof(value))
        && StrEqual(value, "1");
}

bool HasSendProp(int entity, const char[] property)
{
    return GetEntSendPropOffs(entity, property) != -1;
}

bool IsDyingTank(int client)
{
    if (client < 1
        || client > MaxClients
        || !IsClientInGame(client)
        || GetClientTeam(client) != 3)
    {
        return false;
    }

    if (!HasEntProp(client, Prop_Send, "m_zombieClass")
        || GetEntProp(client, Prop_Send, "m_zombieClass") != CLASS_TANK)
    {
        return false;
    }

    return HasEntProp(client, Prop_Send, "m_isIncapacitated")
        && GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0;
}

bool IsUsableEntity(int entity)
{
    if (entity <= 0)
    {
        return false;
    }

    if (entity <= MaxClients)
    {
        return IsClientInGame(entity);
    }

    return IsValidEntity(entity);
}

bool IsLivingCommonInfected(int entity)
{
    if (entity <= MaxClients || !IsUsableEntity(entity)) return false;
    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, "infected", false)
        && HasEntProp(entity, Prop_Data, "m_iHealth")
        && GetEntProp(entity, Prop_Data, "m_iHealth") > 0
        && (!HasEntProp(entity, Prop_Data, "m_lifeState")
            || GetEntProp(entity, Prop_Data, "m_lifeState") == 0);
}

bool GetEntityWorldOrigin(int entity, float position[3])
{
    if (!IsUsableEntity(entity))
    {
        return false;
    }

    if (entity <= MaxClients)
    {
        GetClientAbsOrigin(entity, position);
        return true;
    }

    if (HasEntProp(entity, Prop_Send, "m_vecOrigin"))
    {
        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", position);
        return true;
    }

    if (HasEntProp(entity, Prop_Data, "m_vecAbsOrigin"))
    {
        GetEntPropVector(entity, Prop_Data, "m_vecAbsOrigin", position);
        return true;
    }

    if (HasEntProp(entity, Prop_Data, "m_vecOrigin"))
    {
        GetEntPropVector(entity, Prop_Data, "m_vecOrigin", position);
        return true;
    }

    return false;
}

bool GetEntityAimPosition(int entity, float position[3])
{
    if (!GetEntityWorldOrigin(entity, position))
    {
        return false;
    }

    if (entity <= MaxClients)
    {
        position[2] += 40.0;
        return true;
    }

    if (HasSendProp(entity, "m_vecMins") && HasSendProp(entity, "m_vecMaxs"))
    {
        float mins[3];
        float maxs[3];
        GetEntPropVector(entity, Prop_Send, "m_vecMins", mins);
        GetEntPropVector(entity, Prop_Send, "m_vecMaxs", maxs);

        position[0] += (mins[0] + maxs[0]) * 0.5;
        position[1] += (mins[1] + maxs[1]) * 0.5;
        position[2] += (mins[2] + maxs[2]) * 0.5;
    }

    return true;
}

int GetObservedPlayer(int client)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || IsPlayerAlive(client)
        || !HasSendProp(client, "m_iObserverMode")
        || !HasSendProp(client, "m_hObserverTarget"))
    {
        return -1;
    }

    int observerMode = GetEntProp(client, Prop_Send, "m_iObserverMode");
    if (observerMode != 4 && observerMode != 5)
    {
        return -1;
    }

    int observerTarget = GetEntPropEnt(client, Prop_Send, "m_hObserverTarget");
    if (observerTarget <= 0
        || observerTarget > MaxClients
        || !IsClientInGame(observerTarget))
    {
        return -1;
    }

    return observerTarget;
}

bool TraceFilter_NoViewer(int entity, int contentsMask, any viewer)
{
    if (entity == viewer)
    {
        return false;
    }

    // A dead spectator's camera can originate inside the observed player's
    // collision bounds. Ignore that player so the trace follows the camera aim.
    return entity != GetObservedPlayer(viewer);
}

bool HasClearViewToEntity(int viewer, int target)
{
    float eyePosition[3];
    float targetPosition[3];

    GetClientEyePosition(viewer, eyePosition);
    if (!GetEntityAimPosition(target, targetPosition))
    {
        return false;
    }

    Handle trace = TR_TraceRayFilterEx(
        eyePosition,
        targetPosition,
        MASK_SHOT,
        RayType_EndPoint,
        TraceFilter_NoViewer,
        viewer
    );

    bool clear = true;
    if (TR_DidHit(trace))
    {
        int hitEntity = TR_GetEntityIndex(trace);
        float fraction = TR_GetFraction(trace);
        clear = hitEntity == target || fraction >= 0.98;
    }

    delete trace;
    return clear;
}

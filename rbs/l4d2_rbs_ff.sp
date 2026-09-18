#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS FF - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. Use l4d2_rbs_pdata as the source for group membership.
 * 6. Use the "gamesdb" database and the existing steam_users group-ban table.
 * 7. Write plugin activity to logs/l4d2_rbs_ff.log.
 * 8. Keep player-facing text localized in English, Spanish and Portuguese.
 * 9. Read each recipient's current SourceMod language whenever a message is sent.
 * 10. Use \x03 for player names, \x05 for green, \x04 for yellow and \x01 for default.
 * 11. Keep BAN_MINUTES as the single ban-duration value used by the database, logs and chat.
 */

// Version 1.14 - Group unintentional blocked damage by responsible attacker and log it once after a 1-second quiet-period debounce.
// Version 1.13 - Request a native RBS kick vote immediately when friendly-fire damage is reflected.
// Version 1.12 - Count Survivor friendly fire only when the responsible Survivor is directly aiming at the victim.
// Version 1.11 - Block every Survivor blast event even when explosive-ammo splash also carries a bullet damage flag.
// Version 1.10 - Preserve direct bullet friendly fire while blocking upgraded-ammo secondary fire and blast damage.
// Version 1.09 - Protect Survivors from explosions and restrict tracked fire damage to its Survivor perpetrator.
// Version 1.08 - Enforce two-way bile friendly-fire immunity and clear stale protected snapshots when bile begins.
// Version 1.07 - Track Special Infected pins from game events so rescue crossfire is blocked without reflection or punishment.
// Version 1.06 - Invalidate protected friendly-fire snapshots before legitimate infected, self, environmental or allowed damage.
// Version 1.05 - Block all outgoing friendly fire from boomed human Survivors without reflection or punishment.
// Version 1.04 - Give a rescued Survivor 3 seconds of team-wide direct/reflected friendly-fire immunity.
// Version 1.02 - Block friendly fire and reflection when the victim is pinned or covered in bile.
// Version 1.01 - Use raw \x03 for banned player names without a team-color author lookup.
// Version 1.00 - Initial RBS friendly-fire release using l4d2_rbs_pdata.

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <multicolors>
#include <left4dhooks>
#include <l4d2_rbs_pdata>
#include <l4d2_rbs_vote>

#define PLUGIN_VERSION "1.14"

#define TEAM_SURVIVOR 2
#define FULL_HEALTH 100
#define WATCH_SECONDS 60.0
#define BAN_MINUTES 60
#define MAX_SURVIVOR_CHARACTERS 8
#define RESTORE_RETRY_LIMIT 20
#define RESTORE_DELAY_SECONDS 10.0
#define FALL_DAMAGE_WATCH_THRESHOLD 50.0
#define PROTECTED_STATE_WINDOW 1.5
#define PROTECTED_VERIFY_INTERVAL 1.0
#define RESCUE_FF_GRACE_SECONDS 3.0
#define PUNISH_STATE_WINDOW 1.0
#define FRIENDLY_FIRE_KICK_VOTE_COOLDOWN 1.0
#define BOT_HEAL_BLOCK_DISTANCE 140.0
#define BOT_HEAL_BLOCK_FACING_DOT 0.60
#define MEMBER_TK_REFLECT_SECONDS 5.0
#define MEMBER_TK_GRACE_HITS 3
#define MEMBER_TK_GUARD_LIMIT 3
#define DISCONNECT_BOT_GUARD_DELAY 5.0
#define HEAL_AUDIT_COOLDOWN 2.0
#define RBS_FF_LOG_FILE "logs/l4d2_rbs_ff.log"
#define MAX_ENTITY_SLOTS 2048
#define HAZARD_OWNER_DURATION 45.0
#define INTENT_LOG_DEBOUNCE 1.0
#define FIRE_DETONATION_MEMORY 2.0
#define FIRE_DETONATION_RADIUS 320.0
#define MODEL_GASCAN       "models/props_junk/gascan001a.mdl"
#define MODEL_PROPANE_TANK "models/props_junk/propanecanister001a.mdl"
#define BOOL_TEXT(%1) ((%1) ? "yes" : "no")

#define DATABASE_CONFIG "gamesdb"
#define DATABASE_TABLE "steam_users"

enum PunishCause
{
    PunishCause_None = 0,
    PunishCause_ReflectedFriendlyFire,
    PunishCause_FallDamage
};

enum RbsFfLanguage
{
    Language_English = 0,
    Language_Portuguese,
    Language_Spanish,
    Language_Count
};

char g_sFriendlyFireBanMessage[Language_Count][128] =
{
    "\x03%s \x01was \x05banned\x01 for \x04%d minutes\x01 due to friendly fire.",
    "\x03%s \x01foi \x05banido\x01 por \x04%d minutos\x01 devido a fogo amigo.",
    "\x03%s \x01fue \x05baneado\x01 por \x04%d minutos\x01 debido al fuego amigo."
};

#if !defined IN_ATTACK
#define IN_ATTACK (1 << 0)
#endif
#if !defined IN_USE
#define IN_USE (1 << 5)
#endif
#if !defined IN_ATTACK2
#define IN_ATTACK2 (1 << 11)
#endif

public Plugin myinfo =
{
    name = "l4d2_rbs_ff",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    // Friendly-fire protection must keep working even if l4d2_rbs_vote is
    // temporarily unavailable. The kick-vote native is used when present.
    MarkNativeAsOptional("RBSVote_CallKickVote");
    return APLRes_Success;
}

bool g_bWatching[MAXPLAYERS + 1];
bool g_bRestoreCharacter[MAXPLAYERS + 1][MAX_SURVIVOR_CHARACTERS];
bool g_bRestoreOwnOnDisconnect[MAXPLAYERS + 1];
bool g_bBanOnDisconnect[MAXPLAYERS + 1];
bool g_bPunishHealingBlocked[MAXPLAYERS + 1];
bool g_bBoomed[MAXPLAYERS + 1];
bool g_bPinnedBySpecial[MAXPLAYERS + 1];
int g_iPinnedSpecialUserId[MAXPLAYERS + 1];
float g_fRescueFriendlyFireUntil[MAXPLAYERS + 1];

int g_iMemberTkGuardCount[MAXPLAYERS + 1];
int g_iMemberTkGraceHitCount[MAXPLAYERS + 1];
float g_fMemberTkReflectUntil[MAXPLAYERS + 1];

float g_fWatchExpireAt[MAXPLAYERS + 1];
float g_fPendingPunishUntil[MAXPLAYERS + 1];
PunishCause g_ePendingPunishCause[MAXPLAYERS + 1];
int g_iPendingPunishVictimUserId[MAXPLAYERS + 1];
float g_fNextHealAuditAt[MAXPLAYERS + 1];
float g_fNextFriendlyFireKickVoteAt[MAXPLAYERS + 1];

int g_iWatchUserId[MAXPLAYERS + 1];
char g_sWatchIdentity[MAXPLAYERS + 1][64];
char g_sWatchName[MAXPLAYERS + 1][MAX_NAME_LENGTH];

Handle g_hWatchTimer[MAXPLAYERS + 1];

bool g_bPendingRestoreCharacter[MAX_SURVIVOR_CHARACTERS];
int g_iPendingRestoreAttempts;
Handle g_hPendingRestoreTimer;
Handle g_hPendingRestoreStartTimer;
Handle g_hProtectedVerifyTimer;
bool g_bRoundEnded = true;

bool g_bSavedProtectedState[MAXPLAYERS + 1];
int g_iSavedProtectedAttackerUserId[MAXPLAYERS + 1];
int g_iSavedProtectedHealth[MAXPLAYERS + 1];
int g_iSavedProtectedReviveCount[MAXPLAYERS + 1];
int g_iSavedProtectedIncapped[MAXPLAYERS + 1];
int g_iSavedProtectedHanging[MAXPLAYERS + 1];
int g_iSavedProtectedGoingToDie[MAXPLAYERS + 1];
int g_iSavedProtectedThirdStrike[MAXPLAYERS + 1];
bool g_bSavedProtectedClearBlackWhite[MAXPLAYERS + 1];
bool g_bProtectedRestorePending[MAXPLAYERS + 1];
float g_fSavedProtectedBuffer[MAXPLAYERS + 1];
float g_fSavedProtectedBufferTime[MAXPLAYERS + 1];
float g_fSavedProtectedUntil[MAXPLAYERS + 1];

Database g_hDatabase;
bool g_bDatabaseReady;
char g_sRbsFfLogPath[PLATFORM_MAX_PATH];

int g_iHazardOwnerUserId[MAX_ENTITY_SLOTS];
float g_fHazardOwnerUntil[MAX_ENTITY_SLOTS];
bool g_bTrackedExplodable[MAX_ENTITY_SLOTS];
bool g_bExplodableDamageHooked[MAX_ENTITY_SLOTS];
bool g_bExplodableOutputHooked[MAX_ENTITY_SLOTS];
float g_fRecentFireDetonationAt[MAXPLAYERS + 1];
float g_vRecentFireDetonationOrigin[MAXPLAYERS + 1][3];
Handle g_hIntentLogTimer[MAXPLAYERS + 1];
float g_fIntentLogTotalDamage[MAXPLAYERS + 1];
int g_iIntentLogHitCount[MAXPLAYERS + 1];
int g_iIntentLogVictimCount[MAXPLAYERS + 1];
int g_iIntentLogDamageTypeMask[MAXPLAYERS + 1];
bool g_bIntentLogClearedProtectedSnapshot[MAXPLAYERS + 1];
char g_sIntentLogReportedAttacker[MAXPLAYERS + 1][512];
char g_sIntentLogResolvedAttacker[MAXPLAYERS + 1][512];
char g_sIntentLogVictims[MAXPLAYERS + 1][512];
char g_sIntentLogSource[MAXPLAYERS + 1][96];
char g_sIntentLogReason[MAXPLAYERS + 1][96];

public void OnPluginStart()
{
    EngineVersion game = GetEngineVersion();
    if (game != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    BuildPath(Path_SM, g_sRbsFfLogPath, sizeof(g_sRbsFfLogPath), RBS_FF_LOG_FILE);
    RbsFfLog("Plugin loaded: version=\"%s\" dedicated_tk_log=\"%s\".", PLUGIN_VERSION, RBS_FF_LOG_FILE);

    SQL_TConnect(SQL_OnConnect, DATABASE_CONFIG);

    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("player_incapacitated", Event_PlayerIncapacitated, EventHookMode_Post);
    HookEvent("player_now_it", Event_PlayerNowIt, EventHookMode_Post);
    HookEvent("player_no_longer_it", Event_PlayerNoLongerIt, EventHookMode_Post);
    HookEvent("tongue_grab", Event_DominationStarted, EventHookMode_Post);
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
    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEventEx("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);
    HookEventEx("mission_lost", Event_RoundEnd, EventHookMode_PostNoCopy);
    HookEventEx("finale_vehicle_leaving", Event_RoundEnd, EventHookMode_PostNoCopy);

    // These successful completion events lead to a real map change and engine-generated
    // client disconnect callbacks. Clear TK state before those callbacks arrive.
    HookEventEx("map_transition", Event_MapChange, EventHookMode_PostNoCopy);
    HookEventEx("finale_win", Event_MapChange, EventHookMode_PostNoCopy);

    g_hProtectedVerifyTimer = CreateTimer(PROTECTED_VERIFY_INTERVAL, Timer_VerifyProtectedVictimStates, _, TIMER_REPEAT);
    RbsFfLog("Protected friendly-fire verification loop started: interval=%.1f window=%.1f.", PROTECTED_VERIFY_INTERVAL, PROTECTED_STATE_WINDOW);

    g_bRoundEnded = false;

    int maxEntities = GetMaxEntities();
    for (int entity = MaxClients + 1; entity < maxEntities && entity < MAX_ENTITY_SLOTS; entity++)
    {
        if (IsValidEntity(entity))
        {
            InspectHazardEntity(entity);
        }
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client))
        {
            OnClientPutInServer(client);
        }
    }
}


public void OnPluginEnd()
{
    ResetHazardTracking(true);

    if (g_hProtectedVerifyTimer != null)
    {
        delete g_hProtectedVerifyTimer;
        g_hProtectedVerifyTimer = null;
    }
}

public void SQL_OnConnect(Handle owner, Handle hndl, const char[] error, any data)
{
    if (hndl == null)
    {
        LogError("[RBS FF] Database connection failed: %s", error);
        RbsFfLog("Database connection failed: error=\"%s\".", error);
        g_bDatabaseReady = false;
        return;
    }

    g_hDatabase = view_as<Database>(hndl);
    g_bDatabaseReady = true;
    RbsFfLog("Database connection established: config=\"%s\".", DATABASE_CONFIG);
}

public void SQL_OnQueryComplete(Handle owner, Handle hndl, const char[] error, any data)
{
    if (hndl == null)
    {
        LogError("[RBS FF] Database query failed: %s", error);
        RbsFfLog("Database query failed: error=\"%s\".", error);
        return;
    }

    RbsFfLog("Database group-ban query completed successfully.");
}

public void OnMapEnd()
{
    char mapName[PLATFORM_MAX_PATH];
    GetCurrentMap(mapName, sizeof(mapName));
    RbsFfLog("Map ended: map=\"%s\".", mapName);

    g_bRoundEnded = true;

    for (int client = 1; client <= MaxClients; client++)
    {
        ClearWatchState(client, true);
        ClearSavedProtectedState(client);
        ClearMemberTkGuardState(client);
        g_bBoomed[client] = false;
        ClearPinnedRescueState(client);
        g_fRescueFriendlyFireUntil[client] = 0.0;
    }

    ClearPendingRestores(true);
    ResetHazardTracking(true);
}

public void OnClientPutInServer(int client)
{
    SDKHook(client, SDKHook_OnTakeDamage, OnTakeDamage);
    SDKHook(client, SDKHook_WeaponCanUse, Hook_WeaponCanUse);
    SDKHook(client, SDKHook_WeaponCanSwitchTo, Hook_WeaponCanSwitchTo);
    SDKHook(client, SDKHook_WeaponEquip, Hook_WeaponEquip);
    ClearWatchState(client, true);
    ClearSavedProtectedState(client);
    ClearMemberTkGuardState(client);
    g_ePendingPunishCause[client] = PunishCause_None;
    g_iPendingPunishVictimUserId[client] = 0;
    g_fNextHealAuditAt[client] = 0.0;
    g_fNextFriendlyFireKickVoteAt[client] = 0.0;
    g_bBoomed[client] = false;
    ClearPinnedRescueState(client);
    g_fRescueFriendlyFireUntil[client] = 0.0;
    ClearClientHazardTracking(client);
}

public void OnClientDisconnect(int client)
{
    FlushIntentDamageLog(client);

    char clientDetails[512];
    GetClientAuditDetails(client, clientDetails, sizeof(clientDetails));
    g_fNextFriendlyFireKickVoteAt[client] = 0.0;

    QueueDisconnectedBotGuard(client);
    ClearPinnedVictimsForSpecial(client, "dominator_disconnect");

    if (g_bWatching[client] && GetGameTime() <= g_fWatchExpireAt[client])
    {
        RbsFfLog(
            "Watched player disconnected: player={%s} restore_own=%s ban_on_disconnect=%s healing_blocked=%s watch_remaining=%.1f.",
            clientDetails,
            BOOL_TEXT(g_bRestoreOwnOnDisconnect[client]),
            BOOL_TEXT(g_bBanOnDisconnect[client]),
            BOOL_TEXT(g_bPunishHealingBlocked[client]),
            g_fWatchExpireAt[client] - GetGameTime()
        );

        if (g_bRestoreOwnOnDisconnect[client] && IsSurvivor(client))
        {
            int character = GetSurvivorCharacter(client);
            if (IsValidSurvivorCharacter(character))
            {
                g_bRestoreCharacter[client][character] = true;
                RbsFfLog("Disconnected punished character marked for restore: player={%s} character=%d.", clientDetails, character);
            }
        }

        for (int character = 0; character < MAX_SURVIVOR_CHARACTERS; character++)
        {
            if (g_bRestoreCharacter[client][character])
            {
                QueueRestoreCharacter(character, "watched_player_disconnect");
            }
        }

        if (g_bBanOnDisconnect[client])
        {
            BanWatchedDisconnect(client);
        }
    }

    ClearWatchState(client, true);
    ClearSavedProtectedState(client);
    ClearMemberTkGuardState(client);
    g_ePendingPunishCause[client] = PunishCause_None;
    g_iPendingPunishVictimUserId[client] = 0;
    g_fNextHealAuditAt[client] = 0.0;
    g_bBoomed[client] = false;
    ClearPinnedRescueState(client);
    g_fRescueFriendlyFireUntil[client] = 0.0;
    ClearClientHazardTracking(client);
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (!IsHazardEntitySlot(entity))
    {
        return;
    }

    ClearHazardEntityState(entity, true);

    if (StrEqual(classname, "weapon_gascan", false))
    {
        TrackExplodableEntity(entity);
        return;
    }

    if (IsIntentHazardClass(classname))
    {
        RequestFrame(Frame_CaptureHazardOwner, EntIndexToEntRef(entity));
    }

    if (IsPotentialExplodableClass(classname))
    {
        SDKHook(entity, SDKHook_SpawnPost, OnHazardPhysicsSpawned);
    }
}

public void OnEntityDestroyed(int entity)
{
    if (entity <= MaxClients || entity >= MAX_ENTITY_SLOTS)
    {
        return;
    }

    ClearHazardEntityState(entity, true);
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    char mapName[PLATFORM_MAX_PATH];
    GetCurrentMap(mapName, sizeof(mapName));
    RbsFfLog("Round started: event=\"%s\" map=\"%s\" state_reset=yes.", name, mapName);

    g_bRoundEnded = false;

    for (int client = 1; client <= MaxClients; client++)
    {
        ClearWatchState(client, true);
        ClearSavedProtectedState(client);
        ClearMemberTkGuardState(client);
        g_bBoomed[client] = false;
        ClearPinnedRescueState(client);
        g_fRescueFriendlyFireUntil[client] = 0.0;
    }

    ClearPendingRestores(true);
    ResetHazardTracking(false);
}


public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    char mapName[PLATFORM_MAX_PATH];
    GetCurrentMap(mapName, sizeof(mapName));
    RbsFfLog("Round ended: event=\"%s\" map=\"%s\".", name, mapName);

    g_bRoundEnded = true;

    for (int client = 1; client <= MaxClients; client++)
    {
        g_bBoomed[client] = false;
        ClearPinnedRescueState(client);
        g_fRescueFriendlyFireUntil[client] = 0.0;
    }

    ClearPendingRestores(true);
    ResetHazardTracking(false);
}

public void Event_MapChange(Event event, const char[] name, bool dontBroadcast)
{
    char mapName[PLATFORM_MAX_PATH];
    GetCurrentMap(mapName, sizeof(mapName));

    g_bRoundEnded = true;

    for (int client = 1; client <= MaxClients; client++)
    {
        ClearWatchState(client, true);
        ClearSavedProtectedState(client);
        ClearMemberTkGuardState(client);
        g_ePendingPunishCause[client] = PunishCause_None;
        g_iPendingPunishVictimUserId[client] = 0;
        g_fNextHealAuditAt[client] = 0.0;
        g_bBoomed[client] = false;
        ClearPinnedRescueState(client);
        g_fRescueFriendlyFireUntil[client] = 0.0;
    }

    ClearPendingRestores(true);
    ResetHazardTracking(true);

    RbsFfLog("Map change started: event=\"%s\" map=\"%s\" tk_state_reset=yes.", name, mapName);
}

public void Event_PlayerNowIt(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("userid"));

    if (!IsSurvivor(victim))
    {
        return;
    }

    // Bile creates a temporary two-way friendly-fire safe state. Clear any
    // older reflected-hit snapshot now so an unrelated incap or death during
    // the bile period cannot be restored by the verification loop.
    bool clearedProtectedSnapshot = g_bSavedProtectedState[victim];
    ClearSavedProtectedState(victim);
    g_bBoomed[victim] = true;

    char victimDetails[512];
    GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
    RbsFfLog(
        "Boomer bile protection started: victim={%s} outgoing_friendly_fire=no incoming_friendly_fire=no reflected_damage=no punishment=no stale_ff_snapshot_cleared=%s.",
        victimDetails,
        BOOL_TEXT(clearedProtectedSnapshot)
    );
}

public void Event_PlayerNoLongerIt(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("userid"));

    if (victim <= 0 || victim > MaxClients)
    {
        return;
    }

    bool wasBoomed = g_bBoomed[victim];
    g_bBoomed[victim] = false;

    if (wasBoomed)
    {
        char victimDetails[512];
        GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
        RbsFfLog("Boomer bile protection ended: victim={%s}.", victimDetails);
    }
}

public void Event_DominationStarted(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("victim"));
    int attacker = GetClientOfUserId(event.GetInt("userid"));

    if (!IsSurvivor(victim) || !IsPlayerAlive(victim))
    {
        return;
    }

    // Event-backed state closes short gaps where the domination native/sendprops
    // can momentarily report no attacker, especially during Charger carry,
    // impact and pummel transitions. Rescue crossfire must never enter the
    // normal friendly-fire reflection or punishment path.
    bool clearedProtectedSnapshot = g_bSavedProtectedState[victim];
    ClearSavedProtectedState(victim);

    g_bPinnedBySpecial[victim] = true;
    g_iPinnedSpecialUserId[victim] = (attacker > 0) ? GetClientUserId(attacker) : event.GetInt("userid");
    g_fRescueFriendlyFireUntil[victim] = 0.0;

    char victimDetails[512];
    char attackerDetails[512];
    GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
    GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));

    RbsFfLog(
        "Special Infected domination tracked: victim={%s} dominator={%s} start_event=\"%s\" rescue_crossfire_policy=\"block_without_reflection_or_punishment\" stale_ff_snapshot_cleared=%s.",
        victimDetails,
        attackerDetails,
        name,
        BOOL_TEXT(clearedProtectedSnapshot)
    );
}

public void Event_DominationEnded(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("victim"));

    if (!IsSurvivor(victim) || !IsPlayerAlive(victim))
    {
        return;
    }

    ClearPinnedRescueState(victim);

    float now = GetGameTime();
    float graceUntil = now + RESCUE_FF_GRACE_SECONDS;

    if (graceUntil > g_fRescueFriendlyFireUntil[victim])
    {
        g_fRescueFriendlyFireUntil[victim] = graceUntil;
    }

    char victimDetails[512];
    GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
    RbsFfLog(
        "Post-rescue friendly-fire immunity started: victim={%s} release_event=\"%s\" duration=%.1f immunity_scope=\"all_human_survivor_attackers_shooting_this_victim\" direct_damage=no reflected_damage=no.",
        victimDetails,
        name,
        RESCUE_FF_GRACE_SECONDS
    );
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("userid"));
    int attacker = GetClientOfUserId(event.GetInt("attacker"));

    if (victim > 0 && victim <= MaxClients)
    {
        g_bBoomed[victim] = false;
        ClearPinnedRescueState(victim);
        g_fRescueFriendlyFireUntil[victim] = 0.0;
        ClearPinnedVictimsForSpecial(victim, "dominator_death");
    }

    LogPlayerDeathAudit(event, victim, attacker);

    if (IsProtectedVictim(victim, attacker))
    {
        char victimDetails[512];
        char attackerDetails[512];
        GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
        GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
        g_bProtectedRestorePending[victim] = true;
        RbsFfLog(
            "Protected victim death restore scheduled: victim={%s} attacker={%s} delay=%.1f.",
            victimDetails,
            attackerDetails,
            RESTORE_DELAY_SECONDS
        );
        CreateTimer(RESTORE_DELAY_SECONDS, Timer_RestoreProtectedVictimState, GetClientUserId(victim), TIMER_FLAG_NO_MAPCHANGE);
        return;
    }

    if (IsWatchedPunishedClient(victim))
    {
        MarkOwnCharacterForRestore(victim, "death_during_punish_window");
    }

    if (IsBotSurvivor(victim) && IsActiveHumanSurvivor(attacker) && g_bWatching[attacker])
    {
        MarkBotForRestore(attacker, victim, "bot_killed_by_watched_attacker");
    }
}

public void Event_PlayerIncapacitated(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("userid"));
    int attacker = GetClientOfUserId(event.GetInt("attacker"));

    LogPlayerIncapacitatedAudit(event, victim, attacker);

    // Ban either members or non-members if they incapacitate a real, living
    // survivor with survivor friendly fire and then disconnect during the watch.
    MarkAttackerForHumanIncapDisconnectBan(victim, attacker);

    if (IsProtectedVictim(victim, attacker))
    {
        char victimDetails[512];
        char attackerDetails[512];
        GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
        GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
        g_bProtectedRestorePending[victim] = true;
        g_bSavedProtectedClearBlackWhite[victim] = true;
        RbsFfLog(
            "Protected victim incapacitation restore scheduled: victim={%s} attacker={%s} delay=0.1 clear_black_and_white=yes.",
            victimDetails,
            attackerDetails
        );
        CreateTimer(0.1, Timer_RestoreProtectedVictimState, GetClientUserId(victim), TIMER_FLAG_NO_MAPCHANGE);
        return;
    }

    if (IsWatchedPunishedClient(victim))
    {
        MarkOwnCharacterForRestore(victim, "incapacitated_during_punish_window");
    }

    if (IsBotSurvivor(victim) && IsActiveHumanSurvivor(attacker) && g_bWatching[attacker])
    {
        MarkBotForRestore(attacker, victim, "bot_incapacitated_by_watched_attacker");
    }
}

public Action OnTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype, int &weapon, float damageForce[3], float damagePosition[3])
{
    TrackWatchedFallDamage(victim, damage, damagetype);

    if (damage <= 0.0)
    {
        return Plugin_Continue;
    }

    if (!IsSurvivor(victim))
    {
        return Plugin_Continue;
    }

    // Reflected punishment is deliberately applied as self-damage. It must not
    // be mistaken for unintentional splash and blocked by the aim gate below.
    if (victim == attacker
        && g_ePendingPunishCause[victim] == PunishCause_ReflectedFriendlyFire
        && GetGameTime() <= g_fPendingPunishUntil[victim])
    {
        InvalidateProtectedStateForAllowedDamage(
            victim,
            attacker,
            inflictor,
            weapon,
            damage,
            damagetype,
            "plugin_reflected_friendly_fire_damage"
        );
        return Plugin_Continue;
    }

    // Resolve the responsible Survivor before applying any friendly-fire rule.
    // Direct weapon hits already report the Survivor as attacker; Molotovs,
    // gas cans, propane tanks and projectile effects use the tracked owner.
    int reportedAttacker = attacker;
    int intentAttacker = ResolveSurvivorHazardOwner(attacker, inflictor, weapon);
    bool knownHazardSource = IsKnownHazardDamageSource(reportedAttacker, inflictor, weapon);

    // The engine may report a Survivor as their own attacker for close-range
    // splash. Treat that as unintentional too. Fall damage is the only explicit
    // self-attribution exception because it belongs to the existing fall-watch
    // system and is not Survivor friendly fire.
    bool requiresIntentCheck = intentAttacker > 0
        && (intentAttacker != victim || (damagetype & DMG_FALL) == 0);

    if (requiresIntentCheck)
    {
        // Vocal Text Glow uses GetClientAimTarget for its exact crosshair target.
        // Friendly-fire intent deliberately uses only that exact test and not the
        // forgiving hull fallback: splash, fire, spread and wall shots are ignored.
        if (!IsAttackerDirectlyLookingAtVictim(intentAttacker, victim))
        {
            return BlockUnintentionalSurvivorDamage(
                victim,
                reportedAttacker,
                inflictor,
                weapon,
                damage,
                damagetype,
                intentAttacker,
                "responsible_survivor_not_aiming_at_victim"
            );
        }

        // Route tracked indirect ownership through the existing RBS FF rules.
        // This is a local attribution change for reflection, watch and audit logic.
        attacker = intentAttacker;
    }
    else if (intentAttacker == 0 && knownHazardSource)
    {
        // A known fire/explosion/projectile source without a Survivor owner has
        // no perpetrator who can be directly aiming at the victim.
        return BlockUnintentionalSurvivorDamage(
            victim,
            reportedAttacker,
            inflictor,
            weapon,
            damage,
            damagetype,
            0,
            "hazard_without_survivor_perpetrator"
        );
    }

    // A protected snapshot is only allowed to repair side effects from a hit
    // that this plugin blocks. Real infected, self and world damage must take
    // precedence, otherwise an incap shortly after friendly fire can be
    // mistaken for reflected-damage fallout and automatically undone.
    if (!IsActiveHumanSurvivor(attacker) || victim == attacker)
    {
        InvalidateProtectedStateForAllowedDamage(
            victim,
            attacker,
            inflictor,
            weapon,
            damage,
            damagetype,
            "infected_self_or_world_damage"
        );
        return Plugin_Continue;
    }

    bool attackerBoomed = g_bBoomed[attacker];
    bool victimBoomed = g_bBoomed[victim];

    // Boomer bile is a two-way friendly-fire exemption. A blinded Survivor
    // cannot hurt teammates, and teammates can shoot through the covered
    // Survivor while rescuing them without causing direct or reflected damage.
    if (attackerBoomed || victimBoomed)
    {
        bool clearedProtectedSnapshot = g_bSavedProtectedState[victim];
        ClearSavedProtectedState(victim);

        char attackerDetails[512];
        char victimDetails[512];
        char damageSource[96];
        GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
        GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
        GetDamageSourceName(attacker, inflictor, weapon, damageSource, sizeof(damageSource));

        RbsFfLog(
            "Bile friendly fire blocked: attacker={%s} victim={%s} attacker_boomed=%s victim_boomed=%s damage=%.1f damage_type=%d source=\"%s\" original_damage_blocked=yes reflected_damage=no watch_started=no punishment=no stale_ff_snapshot_cleared=%s.",
            attackerDetails,
            victimDetails,
            BOOL_TEXT(attackerBoomed),
            BOOL_TEXT(victimBoomed),
            damage,
            damagetype,
            damageSource,
            BOOL_TEXT(clearedProtectedSnapshot)
        );

        damage = 0.0;
        return Plugin_Handled;
    }

    char rescueProtection[32];
    if (GetRescueFriendlyFireProtection(victim, rescueProtection, sizeof(rescueProtection)))
    {
        char attackerDetails[512];
        char victimDetails[512];
        char damageSource[96];
        GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
        GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
        GetDamageSourceName(attacker, inflictor, weapon, damageSource, sizeof(damageSource));

        RbsFfLog(
            "Rescue friendly fire blocked: attacker={%s} victim={%s} protection=\"%s\" damage=%.1f damage_type=%d source=\"%s\" original_damage_blocked=yes reflected_damage=no watch_started=no.",
            attackerDetails,
            victimDetails,
            rescueProtection,
            damage,
            damagetype,
            damageSource
        );

        damage = 0.0;
        return Plugin_Handled;
    }

    bool attackerIsGroupMember = RBSPData_IsMember(attacker);
    bool victimIsAfkGroupMemberBot = IsAfkGroupMemberBot(victim);
    bool victimIsProtectedGroupMember = (!IsFakeClient(victim) && RBSPData_IsMember(victim)) || victimIsAfkGroupMemberBot;
    bool bulletOrMeleeDamage = IsBulletOrMeleeDamage(attacker, inflictor, weapon, damagetype);

    char attackerDetails[512];
    char victimDetails[512];
    char damageSource[96];
    GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
    GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
    GetDamageSourceName(attacker, inflictor, weapon, damageSource, sizeof(damageSource));

    // A non-member may never damage a group member or a group member's AFK bot.
    // This protection intentionally runs before the bullet/melee filter so fire,
    // blast and any other player-attributed survivor damage are also reflected.
    if (!attackerIsGroupMember && victimIsProtectedGroupMember)
    {
        StartWatch(attacker, "non_member_attacked_group_member");

        RbsFfLog(
            "Non-member damage to group member reflected unconditionally: attacker={%s} victim={%s} damage=%.1f damage_type=%d source=\"%s\" bullet_or_melee=%s afk_member_bot=%s original_damage_blocked=yes watch_seconds=%.1f.",
            attackerDetails,
            victimDetails,
            damage,
            damagetype,
            damageSource,
            BOOL_TEXT(bulletOrMeleeDamage),
            BOOL_TEXT(victimIsAfkGroupMemberBot),
            WATCH_SECONDS
        );

        SaveProtectedVictimState(victim, attacker);
        ReverseDamageToAttacker(attacker, victim, inflictor, damage, damagetype, weapon, damageForce, damagePosition);

        damage = 0.0;
        return Plugin_Handled;
    }

    if (!bulletOrMeleeDamage)
    {
        InvalidateProtectedStateForAllowedDamage(
            victim,
            attacker,
            inflictor,
            weapon,
            damage,
            damagetype,
            "human_survivor_non_bullet_non_melee_damage_allowed"
        );
        return Plugin_Continue;
    }

    if (attackerIsGroupMember)
    {
        if (!IsBulletDamage(damagetype) || (IsFakeClient(victim) && !victimIsAfkGroupMemberBot))
        {
            InvalidateProtectedStateForAllowedDamage(
                victim,
                attacker,
                inflictor,
                weapon,
                damage,
                damagetype,
                "group_member_damage_allowed"
            );
            return Plugin_Continue;
        }

        if (!ShouldReflectMemberBulletDamage(attacker))
        {
            RbsFfLog(
                "Group-member TK grace hit: attacker={%s} victim={%s} damage=%.1f damage_type=%d source=\"%s\" outcome=\"original_damage_allowed\" grace_hits=%d/%d guard_stages=%d/%d reflection_started=%s permanent_after_hit=%s reflect_window=%.1f.",
                attackerDetails,
                victimDetails,
                damage,
                damagetype,
                damageSource,
                g_iMemberTkGraceHitCount[attacker],
                MEMBER_TK_GRACE_HITS,
                g_iMemberTkGuardCount[attacker],
                MEMBER_TK_GUARD_LIMIT,
                BOOL_TEXT(g_fMemberTkReflectUntil[attacker] > GetGameTime() || g_iMemberTkGuardCount[attacker] >= MEMBER_TK_GUARD_LIMIT),
                BOOL_TEXT(g_iMemberTkGuardCount[attacker] >= MEMBER_TK_GUARD_LIMIT),
                MEMBER_TK_REFLECT_SECONDS
            );
            InvalidateProtectedStateForAllowedDamage(
                victim,
                attacker,
                inflictor,
                weapon,
                damage,
                damagetype,
                "group_member_grace_hit_allowed"
            );
            return Plugin_Continue;
        }

        RbsFfLog(
            "Group-member TK reflected: attacker={%s} victim={%s} damage=%.1f damage_type=%d source=\"%s\" original_damage_blocked=yes grace_hits=%d/%d guard_stages=%d/%d permanent_reflection=%s reflect_remaining=%.1f.",
            attackerDetails,
            victimDetails,
            damage,
            damagetype,
            damageSource,
            g_iMemberTkGraceHitCount[attacker],
            MEMBER_TK_GRACE_HITS,
            g_iMemberTkGuardCount[attacker],
            MEMBER_TK_GUARD_LIMIT,
            BOOL_TEXT(g_iMemberTkGuardCount[attacker] >= MEMBER_TK_GUARD_LIMIT),
            GetMemberTkReflectRemaining(attacker)
        );

        SaveProtectedVictimState(victim, attacker);
        ReverseDamageToAttacker(attacker, victim, inflictor, damage, damagetype, weapon, damageForce, damagePosition);

        damage = 0.0;
        return Plugin_Handled;
    }

    StartWatch(attacker, "non_member_friendly_fire");

    if (IsFakeClient(victim) && !victimIsAfkGroupMemberBot)
    {
        RbsFfLog(
            "Non-member TK against unclaimed bot: attacker={%s} victim={%s} damage=%.1f damage_type=%d source=\"%s\" outcome=\"damage_allowed_watch_started_or_extended\".",
            attackerDetails,
            victimDetails,
            damage,
            damagetype,
            damageSource
        );
        InvalidateProtectedStateForAllowedDamage(
            victim,
            attacker,
            inflictor,
            weapon,
            damage,
            damagetype,
            "non_member_damage_to_unclaimed_bot_allowed"
        );
        return Plugin_Continue;
    }

    RbsFfLog(
        "Non-member TK reflected: attacker={%s} victim={%s} damage=%.1f damage_type=%d source=\"%s\" original_damage_blocked=yes watch_seconds=%.1f.",
        attackerDetails,
        victimDetails,
        damage,
        damagetype,
        damageSource,
        WATCH_SECONDS
    );

    SaveProtectedVictimState(victim, attacker);
    ReverseDamageToAttacker(attacker, victim, inflictor, damage, damagetype, weapon, damageForce, damagePosition);

    damage = 0.0;
    return Plugin_Handled;
}

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon)
{
    if (IsActiveHumanSurvivor(client) && IsPunishHealingBlocked(client))
    {
        return BlockPunishedPlayerHealing(client, buttons);
    }

    if (IsBotSurvivor(client))
    {
        return BlockBotHealingPunishedPlayer(client, buttons);
    }

    return Plugin_Continue;
}

public Action Hook_WeaponCanUse(int client, int weapon)
{
    return BlockPunishedHealingWeapon(client, weapon);
}

public Action Hook_WeaponCanSwitchTo(int client, int weapon)
{
    return BlockPunishedHealingWeapon(client, weapon);
}

public Action Hook_WeaponEquip(int client, int weapon)
{
    return BlockPunishedHealingWeapon(client, weapon);
}

Action BlockPunishedHealingWeapon(int client, int weapon)
{
    if (!IsActiveHumanSurvivor(client) || !IsPunishHealingBlocked(client))
    {
        return Plugin_Continue;
    }

    if (IsBlockedHealingItem(weapon))
    {
        LogHealingBlock(client, 0, weapon, "punished_player_weapon_use_switch_or_equip");
        return Plugin_Handled;
    }

    return Plugin_Continue;
}

Action BlockPunishedPlayerHealing(int client, int &buttons)
{
    int oldButtons = buttons;
    int activeWeapon = GetActiveWeapon(client);

    if (IsBlockedHealingItem(activeWeapon))
    {
        buttons &= ~IN_ATTACK;
        buttons &= ~IN_ATTACK2;
    }

    if (buttons != oldButtons)
    {
        LogHealingBlock(client, 0, activeWeapon, "punished_player_self_heal_input");
        return Plugin_Changed;
    }

    return Plugin_Continue;
}

Action BlockBotHealingPunishedPlayer(int bot, int &buttons)
{
    if ((buttons & (IN_ATTACK | IN_ATTACK2 | IN_USE)) == 0)
    {
        return Plugin_Continue;
    }

    int target = GetBotPunishedHealTarget(bot);
    if (target <= 0)
    {
        return Plugin_Continue;
    }

    int oldButtons = buttons;
    int activeWeapon = GetActiveWeapon(bot);

    if (IsBlockedHealingItem(activeWeapon))
    {
        buttons &= ~IN_ATTACK;
        buttons &= ~IN_ATTACK2;
    }

    buttons &= ~IN_USE;

    if (buttons != oldButtons)
    {
        LogHealingBlock(bot, target, activeWeapon, "bot_healing_punished_player");
        return Plugin_Changed;
    }

    return Plugin_Continue;
}

int GetBotPunishedHealTarget(int bot)
{
    int target = GetClientAimTarget(bot, true);
    if (IsPunishedActiveHumanTarget(target))
    {
        return target;
    }

    float botPos[3];
    float botAng[3];
    float vForward[3];
    GetClientEyePosition(bot, botPos);
    GetClientEyeAngles(bot, botAng);
    GetAngleVectors(botAng, vForward, NULL_VECTOR, NULL_VECTOR);

    int bestTarget = 0;
    float bestDist = BOT_HEAL_BLOCK_DISTANCE + 1.0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsPunishedActiveHumanTarget(client))
        {
            continue;
        }

        float targetPos[3];
        GetClientEyePosition(client, targetPos);

        float delta[3];
        delta[0] = targetPos[0] - botPos[0];
        delta[1] = targetPos[1] - botPos[1];
        delta[2] = targetPos[2] - botPos[2];

        float dist = SquareRoot(delta[0] * delta[0] + delta[1] * delta[1] + delta[2] * delta[2]);
        if (dist <= 0.0 || dist > BOT_HEAL_BLOCK_DISTANCE || dist >= bestDist)
        {
            continue;
        }

        delta[0] /= dist;
        delta[1] /= dist;
        delta[2] /= dist;

        float dot = vForward[0] * delta[0] + vForward[1] * delta[1] + vForward[2] * delta[2];
        if (dot < BOT_HEAL_BLOCK_FACING_DOT)
        {
            continue;
        }

        bestTarget = client;
        bestDist = dist;
    }

    return bestTarget;
}

bool IsPunishedActiveHumanTarget(int client)
{
    return (IsActiveHumanSurvivor(client) && IsPunishHealingBlocked(client) && IsPlayerAlive(client) && IsIncapacitated(client));
}

bool IsPunishHealingBlocked(int client)
{
    if (!IsActiveHumanSurvivor(client) || !g_bPunishHealingBlocked[client] || !g_bWatching[client])
    {
        return false;
    }

    if (!IsPlayerAlive(client) || !IsIncapacitated(client))
    {
        return false;
    }

    if (GetGameTime() > g_fWatchExpireAt[client])
    {
        return false;
    }

    return true;
}

void TrackWatchedFallDamage(int victim, float damage, int damagetype)
{
    if (!IsActiveHumanSurvivor(victim) || !g_bWatching[victim])
    {
        return;
    }

    if (!(damagetype & DMG_FALL) || damage < FALL_DAMAGE_WATCH_THRESHOLD)
    {
        return;
    }

    g_fPendingPunishUntil[victim] = GetGameTime() + PUNISH_STATE_WINDOW;
    g_ePendingPunishCause[victim] = PunishCause_FallDamage;
    g_iPendingPunishVictimUserId[victim] = 0;

    char victimDetails[512];
    GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
    RbsFfLog(
        "Watched fall damage detected: player={%s} damage=%.1f threshold=%.1f punish_window=%.1f.",
        victimDetails,
        damage,
        FALL_DAMAGE_WATCH_THRESHOLD,
        PUNISH_STATE_WINDOW
    );

    CreateTimer(0.1, Timer_CheckWatchedPunishedState, GetClientUserId(victim), TIMER_FLAG_NO_MAPCHANGE);
}

void StartWatch(int client, const char[] reason)
{
    if (!IsActiveHumanSurvivor(client))
    {
        return;
    }

    bool wasWatching = g_bWatching[client] && GetGameTime() <= g_fWatchExpireAt[client];

    g_bWatching[client] = true;
    g_fWatchExpireAt[client] = GetGameTime() + WATCH_SECONDS;
    g_iWatchUserId[client] = GetClientUserId(client);

    GetClientName(client, g_sWatchName[client], sizeof(g_sWatchName[]));
    StoreWatchSteamId(client);

    if (g_hWatchTimer[client] != null)
    {
        delete g_hWatchTimer[client];
        g_hWatchTimer[client] = null;
    }

    g_hWatchTimer[client] = CreateTimer(WATCH_SECONDS, Timer_WatchExpired, g_iWatchUserId[client], TIMER_FLAG_NO_MAPCHANGE);

    if (!wasWatching)
    {
        char clientDetails[512];
        GetClientAuditDetails(client, clientDetails, sizeof(clientDetails));
        RbsFfLog(
            "TK watch started: player={%s} reason=\"%s\" duration=%.1f.",
            clientDetails,
            reason,
            WATCH_SECONDS
        );
    }
}

public Action Timer_WatchExpired(Handle timer, any userid)
{
    int client = GetClientOfUserId(userid);

    if (client <= 0 || client > MaxClients)
    {
        return Plugin_Stop;
    }

    if (g_hWatchTimer[client] == timer)
    {
        g_hWatchTimer[client] = null;
    }

    if (!g_bWatching[client] || g_iWatchUserId[client] != userid)
    {
        return Plugin_Stop;
    }

    if (GetGameTime() < g_fWatchExpireAt[client])
    {
        float remaining = g_fWatchExpireAt[client] - GetGameTime();
        if (remaining < 0.1)
        {
            remaining = 0.1;
        }

        g_hWatchTimer[client] = CreateTimer(remaining, Timer_WatchExpired, userid, TIMER_FLAG_NO_MAPCHANGE);
        return Plugin_Stop;
    }

    char clientDetails[512];
    GetClientAuditDetails(client, clientDetails, sizeof(clientDetails));
    RbsFfLog("TK watch expired: player={%s}.", clientDetails);

    ClearWatchState(client, false);
    return Plugin_Stop;
}

void StoreWatchSteamId(int client)
{
    g_sWatchIdentity[client][0] = '\0';
    GetClientAuthId(client, AuthId_Steam2, g_sWatchIdentity[client], sizeof(g_sWatchIdentity[]), true);
}

void BanWatchedDisconnect(int client)
{
    if (g_sWatchIdentity[client][0] == '\0')
    {
        LogError("Could not register group TK ban for %s: Steam2 identity was not available.", g_sWatchName[client]);
        RbsFfLog("Disconnect TK ban failed: name=\"%s\" reason=\"steam2_identity_unavailable\".", g_sWatchName[client]);
        return;
    }

    char clientDetails[512];
    GetClientAuditDetails(client, clientDetails, sizeof(clientDetails));
    RbsFfLog(
        "Disconnect TK ban applied: player={%s} stored_name=\"%s\" stored_steamid=\"%s\" duration_minutes=%d.",
        clientDetails,
        g_sWatchName[client],
        g_sWatchIdentity[client],
        BAN_MINUTES
    );

    SaveGroupBanToDatabase(client);
    AnnounceFriendlyFireBan(client);
    LogMessage("%s (%s) got registered in the group TK ban database for %d minutes.", g_sWatchName[client], g_sWatchIdentity[client], BAN_MINUTES);
}


void AnnounceFriendlyFireBan(int bannedClient)
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsClientInGame(recipient) || IsFakeClient(recipient))
        {
            continue;
        }

        RbsFfLanguage language = GetRbsFfLanguage(recipient);

        CPrintToChat(
            recipient,
            g_sFriendlyFireBanMessage[language],
            g_sWatchName[bannedClient],
            BAN_MINUTES
        );
    }
}

RbsFfLanguage GetRbsFfLanguage(int client)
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

void SaveGroupBanToDatabase(int client)
{
    if (!g_bDatabaseReady || g_hDatabase == null)
    {
        LogError("[RBS FF] Could not save group ban for %s: database is not ready.", g_sWatchName[client]);
        RbsFfLog("Database group-ban save failed: name=\"%s\" steamid=\"%s\" reason=\"database_not_ready\".", g_sWatchName[client], g_sWatchIdentity[client]);
        return;
    }

    if (StrContains(g_sWatchIdentity[client], "STEAM_", false) != 0)
    {
        LogError("[RBS FF] Could not save group ban for %s: Steam2 identity was not available.", g_sWatchName[client]);
        RbsFfLog("Database group-ban save failed: name=\"%s\" steamid=\"%s\" reason=\"steam2_identity_unavailable\".", g_sWatchName[client], g_sWatchIdentity[client]);
        return;
    }

    char escapedSteamId[128];
    char escapedName[MAX_NAME_LENGTH * 2 + 1];

    SQL_EscapeString(g_hDatabase, g_sWatchIdentity[client], escapedSteamId, sizeof(escapedSteamId));
    SQL_EscapeString(g_hDatabase, g_sWatchName[client], escapedName, sizeof(escapedName));

    char query[512];
    Format(query, sizeof(query), "INSERT INTO `%s` (`steamid`, `name`, `banned_until`) VALUES ('%s', '%s', DATE_ADD(NOW(), INTERVAL %d MINUTE)) ON DUPLICATE KEY UPDATE `name` = VALUES(`name`), `banned_until` = VALUES(`banned_until`);", DATABASE_TABLE, escapedSteamId, escapedName, BAN_MINUTES);

    RbsFfLog(
        "Database group-ban query queued: name=\"%s\" steamid=\"%s\" duration_minutes=%d table=\"%s\".",
        g_sWatchName[client],
        g_sWatchIdentity[client],
        BAN_MINUTES,
        DATABASE_TABLE
    );

    SQL_TQuery(g_hDatabase, SQL_OnQueryComplete, query);
}

void ClearMemberTkGuardState(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_iMemberTkGuardCount[client] = 0;
    g_iMemberTkGraceHitCount[client] = 0;
    g_fMemberTkReflectUntil[client] = 0.0;
}

bool ShouldReflectMemberBulletDamage(int attacker)
{
    if (g_iMemberTkGuardCount[attacker] >= MEMBER_TK_GUARD_LIMIT)
    {
        return true;
    }

    float now = GetGameTime();
    if (now < g_fMemberTkReflectUntil[attacker])
    {
        return true;
    }

    // Outside a reflection window, allow three qualifying friendly-fire hits.
    // The third hit completes one grace stage and starts the five-second window.
    // After three completed stages, all further qualifying damage reflects for
    // the rest of the round.
    g_iMemberTkGraceHitCount[attacker]++;

    if (g_iMemberTkGraceHitCount[attacker] >= MEMBER_TK_GRACE_HITS)
    {
        g_iMemberTkGraceHitCount[attacker] = 0;
        g_iMemberTkGuardCount[attacker]++;
        g_fMemberTkReflectUntil[attacker] = now + MEMBER_TK_REFLECT_SECONDS;
    }

    return false;
}

float GetMemberTkReflectRemaining(int attacker)
{
    if (g_iMemberTkGuardCount[attacker] >= MEMBER_TK_GUARD_LIMIT)
    {
        return -1.0;
    }

    float remaining = g_fMemberTkReflectUntil[attacker] - GetGameTime();
    return (remaining > 0.0) ? remaining : 0.0;
}

void ClearWatchState(int client, bool stopTimer)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    if (stopTimer && g_hWatchTimer[client] != null)
    {
        delete g_hWatchTimer[client];
        g_hWatchTimer[client] = null;
    }

    g_bWatching[client] = false;
    g_bRestoreOwnOnDisconnect[client] = false;
    g_bBanOnDisconnect[client] = false;
    g_bPunishHealingBlocked[client] = false;
    g_fWatchExpireAt[client] = 0.0;
    g_fPendingPunishUntil[client] = 0.0;
    g_ePendingPunishCause[client] = PunishCause_None;
    g_iPendingPunishVictimUserId[client] = 0;
    g_iWatchUserId[client] = 0;
    g_sWatchIdentity[client][0] = '\0';
    g_sWatchName[client][0] = '\0';

    for (int character = 0; character < MAX_SURVIVOR_CHARACTERS; character++)
    {
        g_bRestoreCharacter[client][character] = false;
    }
}

void MarkBotForRestore(int attacker, int bot, const char[] reason)
{
    int character = GetSurvivorCharacter(bot);
    if (!IsValidSurvivorCharacter(character))
    {
        return;
    }

    g_bRestoreCharacter[attacker][character] = true;

    char attackerDetails[512];
    char botDetails[512];
    GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
    GetClientAuditDetails(bot, botDetails, sizeof(botDetails));
    RbsFfLog(
        "Bot character marked for restore: attacker={%s} bot={%s} character=%d reason=\"%s\".",
        attackerDetails,
        botDetails,
        character,
        reason
    );
}

void MarkAttackerForHumanIncapDisconnectBan(int victim, int attacker)
{
    // Count both an actively controlled human survivor and an idle survivor
    // bot that is still claimed by a connected human spectator.
    if (!IsHumanControlledSurvivor(victim) || !IsActiveHumanSurvivor(attacker) || victim == attacker)
    {
        return;
    }

    StartWatch(attacker, "human_friendly_fire_incapacitation");

    bool wasArmed = g_bBanOnDisconnect[attacker];
    g_bBanOnDisconnect[attacker] = true;

    if (!wasArmed)
    {
        char attackerDetails[512];
        char victimDetails[512];
        GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
        GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
        RbsFfLog(
            "Disconnect-ban condition armed: attacker={%s} victim={%s} reason=\"human_friendly_fire_incapacitation\".",
            attackerDetails,
            victimDetails
        );
    }
}

bool IsHumanControlledSurvivor(int client)
{
    if (!IsSurvivor(client))
    {
        return false;
    }

    if (!IsFakeClient(client))
    {
        return true;
    }

    return (GetAfkOwnerOfBot(client) > 0);
}

void MarkOwnCharacterForRestore(int client, const char[] reason)
{
    int character = GetSurvivorCharacter(client);
    if (!IsValidSurvivorCharacter(character))
    {
        return;
    }

    bool wasRestoreMarked = g_bRestoreOwnOnDisconnect[client];
    bool wasBanArmed = g_bBanOnDisconnect[client];
    bool wasHealingBlocked = g_bPunishHealingBlocked[client];

    g_bRestoreOwnOnDisconnect[client] = true;
    g_bBanOnDisconnect[client] = true;
    g_bPunishHealingBlocked[client] = true;
    g_bRestoreCharacter[client][character] = true;

    char clientDetails[512];
    char cause[48];
    GetClientAuditDetails(client, clientDetails, sizeof(clientDetails));
    GetPunishCauseName(g_ePendingPunishCause[client], cause, sizeof(cause));
    RbsFfLog(
        "Punished-player state armed: player={%s} character=%d reason=\"%s\" punish_cause=\"%s\" watching=%s restore_new=%s disconnect_ban_new=%s healing_block_new=%s.",
        clientDetails,
        character,
        reason,
        cause,
        BOOL_TEXT(g_bWatching[client]),
        BOOL_TEXT(!wasRestoreMarked),
        BOOL_TEXT(!wasBanArmed),
        BOOL_TEXT(!wasHealingBlocked)
    );
}

bool IsWatchedPunishedClient(int client)
{
    if (!IsActiveHumanSurvivor(client) || !g_bWatching[client])
    {
        return false;
    }

    return (GetGameTime() <= g_fPendingPunishUntil[client]);
}

public Action Timer_CheckWatchedPunishedState(Handle timer, any userid)
{
    int client = GetClientOfUserId(userid);

    if (IsWatchedPunishedClient(client) && (!IsPlayerAlive(client) || IsIncapacitated(client)))
    {
        MarkOwnCharacterForRestore(client, "timer_confirmed_death_or_incapacitation");
    }

    return Plugin_Stop;
}

void QueueRestoreCharacter(int character, const char[] reason)
{
    if (!IsValidSurvivorCharacter(character) || g_bRoundEnded)
    {
        return;
    }

    bool wasPending = g_bPendingRestoreCharacter[character];
    g_bPendingRestoreCharacter[character] = true;
    g_iPendingRestoreAttempts = 0;

    if (!wasPending)
    {
        RbsFfLog(
            "Character restore queued: character=%d reason=\"%s\" initial_delay=%.1f retry_limit=%d.",
            character,
            reason,
            RESTORE_DELAY_SECONDS,
            RESTORE_RETRY_LIMIT
        );
    }

    if (g_hPendingRestoreTimer == null && g_hPendingRestoreStartTimer == null)
    {
        g_hPendingRestoreStartTimer = CreateTimer(RESTORE_DELAY_SECONDS, Timer_StartPendingRestores, _, TIMER_FLAG_NO_MAPCHANGE);
    }
}

public Action Timer_StartPendingRestores(Handle timer)
{
    if (g_hPendingRestoreStartTimer == timer)
    {
        g_hPendingRestoreStartTimer = null;
    }

    if (g_bRoundEnded)
    {
        ClearPendingRestores(false);
        return Plugin_Stop;
    }

    if (g_hPendingRestoreTimer == null)
    {
        g_hPendingRestoreTimer = CreateTimer(0.2, Timer_ProcessPendingRestores, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
    }

    return Plugin_Stop;
}

public Action Timer_ProcessPendingRestores(Handle timer)
{
    if (g_bRoundEnded)
    {
        ClearPendingRestores(false);
        g_hPendingRestoreTimer = null;
        return Plugin_Stop;
    }

    g_iPendingRestoreAttempts++;

    bool stillPending = false;

    for (int character = 0; character < MAX_SURVIVOR_CHARACTERS; character++)
    {
        if (!g_bPendingRestoreCharacter[character])
        {
            continue;
        }

        int bot = FindSurvivorBotByCharacter(character);
        if (bot > 0 && RestoreSurvivorFullHealth(bot))
        {
            char botDetails[512];
            GetClientAuditDetails(bot, botDetails, sizeof(botDetails));
            RbsFfLog(
                "Character restore dispatched: character=%d bot={%s} attempt=%d.",
                character,
                botDetails,
                g_iPendingRestoreAttempts
            );
            g_bPendingRestoreCharacter[character] = false;
            continue;
        }

        stillPending = true;
    }

    if (!stillPending || g_iPendingRestoreAttempts >= RESTORE_RETRY_LIMIT)
    {
        if (g_iPendingRestoreAttempts >= RESTORE_RETRY_LIMIT)
        {
            RbsFfLog("Character restore retry limit reached: attempts=%d.", g_iPendingRestoreAttempts);
            ClearPendingRestores(false);
        }

        g_hPendingRestoreTimer = null;
        return Plugin_Stop;
    }

    return Plugin_Continue;
}

void ClearPendingRestores(bool stopTimer)
{
    if (stopTimer && g_hPendingRestoreStartTimer != null)
    {
        delete g_hPendingRestoreStartTimer;
        g_hPendingRestoreStartTimer = null;
    }

    if (stopTimer && g_hPendingRestoreTimer != null)
    {
        delete g_hPendingRestoreTimer;
        g_hPendingRestoreTimer = null;
    }

    g_iPendingRestoreAttempts = 0;

    for (int character = 0; character < MAX_SURVIVOR_CHARACTERS; character++)
    {
        g_bPendingRestoreCharacter[character] = false;
    }
}

bool RestoreSurvivorFullHealth(int client)
{
    if (g_bRoundEnded)
    {
        return false;
    }

    if (!IsSurvivor(client))
    {
        return false;
    }

    if (!IsPlayerAlive(client))
    {
        int rescuer = FindAliveSurvivor(client);
        if (rescuer <= 0)
        {
            return false;
        }

        if (!RespawnSurvivor(client, rescuer))
        {
            return false;
        }

        CreateTimer(0.3, Timer_ApplyFullHealth, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
        return true;
    }

    ApplyFullHealth(client);
    return true;
}

public Action Timer_ApplyFullHealth(Handle timer, any userid)
{
    int client = GetClientOfUserId(userid);
    if (IsSurvivor(client) && IsPlayerAlive(client))
    {
        ApplyFullHealth(client);
    }

    return Plugin_Stop;
}

bool RespawnSurvivor(int client, int rescuer)
{
    if (g_bRoundEnded)
    {
        return false;
    }

    int entity = CreateEntityByName("info_survivor_rescue");
    if (entity == -1)
    {
        return false;
    }

    float pos[3];
    float ang[3];

    GetClientEyeAngles(rescuer, ang);
    ang[0] = 0.0;
    ang[2] = 0.0;

    GetClientAbsOrigin(rescuer, pos);

    TeleportEntity(entity, pos, ang, NULL_VECTOR);
    DispatchSpawn(entity);

    SetEntPropEnt(entity, Prop_Send, "m_survivor", client);
    AcceptEntityInput(entity, "Rescue", rescuer);
    RemoveEntity(entity);

    return true;
}

void ApplyFullHealth(int client)
{
    if (!IsSurvivor(client) || !IsPlayerAlive(client))
    {
        return;
    }

    SetSendPropIntIfExists(client, "m_isIncapacitated", 0);
    SetSendPropIntIfExists(client, "m_isHangingFromLedge", 0);
    SetSendPropIntIfExists(client, "m_currentReviveCount", 0);
    SetSendPropIntIfExists(client, "m_isGoingToDie", 0);
    SetSendPropIntIfExists(client, "m_bIsOnThirdStrike", 0);
    SetSendPropFloatIfExists(client, "m_healthBuffer", 0.0);
    SetSendPropFloatIfExists(client, "m_healthBufferTime", GetGameTime());

    SetEntityHealth(client, FULL_HEALTH);

    char clientDetails[512];
    GetClientAuditDetails(client, clientDetails, sizeof(clientDetails));
    RbsFfLog("Full-health restore applied: player={%s} health=%d.", clientDetails, FULL_HEALTH);
}

void InvalidateProtectedStateForAllowedDamage(
    int victim,
    int attacker,
    int inflictor,
    int weapon,
    float damage,
    int damagetype,
    const char[] reason
)
{
    if (!IsSurvivor(victim) || !g_bSavedProtectedState[victim])
    {
        return;
    }

    char victimDetails[512];
    char attackerDetails[512];
    char savedAttackerDetails[512];
    char damageSource[96];

    int savedAttacker = GetClientOfUserId(g_iSavedProtectedAttackerUserId[victim]);

    GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
    GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
    GetClientAuditDetails(savedAttacker, savedAttackerDetails, sizeof(savedAttackerDetails));
    GetDamageSourceName(attacker, inflictor, weapon, damageSource, sizeof(damageSource));

    RbsFfLog(
        "Protected friendly-fire snapshot invalidated by allowed damage: victim={%s} current_attacker={%s} saved_ff_attacker={%s} damage=%.1f damage_type=%d source=\"%s\" reason=\"%s\" incap_restore_suppressed=yes.",
        victimDetails,
        attackerDetails,
        savedAttackerDetails,
        damage,
        damagetype,
        damageSource,
        reason
    );

    ClearSavedProtectedState(victim);
}

void SaveProtectedVictimState(int victim, int attacker)
{
    if (!IsSurvivor(victim))
    {
        return;
    }

    float now = GetGameTime();
    bool existingSnapshot = g_bSavedProtectedState[victim] && now <= g_fSavedProtectedUntil[victim];

    // Keep the earliest clean snapshot while multiple reflected hits arrive in
    // the same verification window. Only the latest attacker identity changes.
    if (!existingSnapshot)
    {
        g_iSavedProtectedHealth[victim] = GetClientHealth(victim);
        g_iSavedProtectedReviveCount[victim] = GetSendPropIntOrDefault(victim, "m_currentReviveCount", 0);
        g_iSavedProtectedIncapped[victim] = GetSendPropIntOrDefault(victim, "m_isIncapacitated", 0);
        g_iSavedProtectedHanging[victim] = GetSendPropIntOrDefault(victim, "m_isHangingFromLedge", 0);
        g_iSavedProtectedGoingToDie[victim] = GetSendPropIntOrDefault(victim, "m_isGoingToDie", 0);
        g_iSavedProtectedThirdStrike[victim] = GetSendPropIntOrDefault(victim, "m_bIsOnThirdStrike", 0);
        g_fSavedProtectedBuffer[victim] = GetSendPropFloatOrDefault(victim, "m_healthBuffer", 0.0);
        g_fSavedProtectedBufferTime[victim] = GetSendPropFloatOrDefault(victim, "m_healthBufferTime", now);
        g_bSavedProtectedClearBlackWhite[victim] = false;
        g_bProtectedRestorePending[victim] = false;
    }

    g_bSavedProtectedState[victim] = true;
    g_iSavedProtectedAttackerUserId[victim] = GetClientUserId(attacker);
    g_fSavedProtectedUntil[victim] = now + PROTECTED_STATE_WINDOW;
}

bool IsProtectedVictim(int victim, int attacker)
{
    if (!IsSurvivor(victim) || !g_bSavedProtectedState[victim])
    {
        return false;
    }

    if (GetGameTime() > g_fSavedProtectedUntil[victim])
    {
        return false;
    }

    if (!IsActiveHumanSurvivor(attacker))
    {
        return false;
    }

    return (GetClientUserId(attacker) == g_iSavedProtectedAttackerUserId[victim]);
}

public Action Timer_VerifyProtectedVictimStates(Handle timer, any data)
{
    if (g_hProtectedVerifyTimer != timer)
    {
        return Plugin_Stop;
    }

    if (g_bRoundEnded)
    {
        return Plugin_Continue;
    }

    float now = GetGameTime();

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!g_bSavedProtectedState[client])
        {
            continue;
        }

        if (!IsSurvivor(client))
        {
            ClearSavedProtectedState(client);
            continue;
        }

        if (IsPlayerAlive(client))
        {
            VerifyProtectedVictimState(client);
        }

        if (now > g_fSavedProtectedUntil[client] && !g_bProtectedRestorePending[client])
        {
            ClearSavedProtectedState(client);
        }
    }

    return Plugin_Continue;
}

void VerifyProtectedVictimState(int client)
{
    if (!IsSurvivor(client) || !IsPlayerAlive(client) || !g_bSavedProtectedState[client])
    {
        return;
    }

    int healthBefore = GetClientHealth(client);
    int reviveBefore = GetSendPropIntOrDefault(client, "m_currentReviveCount", 0);
    int incappedBefore = GetSendPropIntOrDefault(client, "m_isIncapacitated", 0);
    int hangingBefore = GetSendPropIntOrDefault(client, "m_isHangingFromLedge", 0);
    int goingToDieBefore = GetSendPropIntOrDefault(client, "m_isGoingToDie", 0);
    int thirdStrikeBefore = GetSendPropIntOrDefault(client, "m_bIsOnThirdStrike", 0);
    float bufferBefore = GetSendPropFloatOrDefault(client, "m_healthBuffer", 0.0);

    bool wasStandingBeforeFriendlyFire = (g_iSavedProtectedIncapped[client] == 0 && g_iSavedProtectedHanging[client] == 0);
    bool friendlyFireCausedIncap = wasStandingBeforeFriendlyFire && (incappedBefore != 0 || hangingBefore != 0);
    bool healthLost = healthBefore < g_iSavedProtectedHealth[client];
    bool bufferLost = bufferBefore + 0.01 < g_fSavedProtectedBuffer[client];
    bool reviveStateWorsened = reviveBefore > g_iSavedProtectedReviveCount[client]
        || (g_iSavedProtectedGoingToDie[client] == 0 && goingToDieBefore != 0)
        || (g_iSavedProtectedThirdStrike[client] == 0 && thirdStrikeBefore != 0);

    if (!friendlyFireCausedIncap && !healthLost && !bufferLost && !reviveStateWorsened)
    {
        return;
    }

    if (friendlyFireCausedIncap)
    {
        g_bSavedProtectedClearBlackWhite[client] = true;
        ReviveProtectedVictimFromIncap(client);
    }

    if (healthLost)
    {
        int restoreHealth = g_iSavedProtectedHealth[client];
        if (restoreHealth < 1)
        {
            restoreHealth = 1;
        }
        SetEntityHealth(client, restoreHealth);
    }

    if (bufferLost)
    {
        SetSendPropFloatIfExists(client, "m_healthBuffer", g_fSavedProtectedBuffer[client]);
        SetSendPropFloatIfExists(client, "m_healthBufferTime", g_fSavedProtectedBufferTime[client]);
    }

    if (g_bSavedProtectedClearBlackWhite[client])
    {
        SetSendPropIntIfExists(client, "m_currentReviveCount", 0);
        SetSendPropIntIfExists(client, "m_isGoingToDie", 0);
        SetSendPropIntIfExists(client, "m_bIsOnThirdStrike", 0);
    }
    else if (reviveStateWorsened)
    {
        SetSendPropIntIfExists(client, "m_currentReviveCount", g_iSavedProtectedReviveCount[client]);
        SetSendPropIntIfExists(client, "m_isGoingToDie", g_iSavedProtectedGoingToDie[client]);
        SetSendPropIntIfExists(client, "m_bIsOnThirdStrike", g_iSavedProtectedThirdStrike[client]);
    }

    char clientDetails[512];
    char attackerDetails[512];
    int attacker = GetClientOfUserId(g_iSavedProtectedAttackerUserId[client]);
    GetClientAuditDetails(client, clientDetails, sizeof(clientDetails));
    GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
    RbsFfLog(
        "One-second protected-state verification repaired friendly-fire side effects: victim={%s} attacker={%s} health_before=%d health_saved=%d buffer_before=%.1f buffer_saved=%.1f incapacitated_before=%d hanging_before=%d revive_count_before=%d going_to_die_before=%d third_strike_before=%d forced_revive=%s black_and_white_cleared=%s.",
        clientDetails,
        attackerDetails,
        healthBefore,
        g_iSavedProtectedHealth[client],
        bufferBefore,
        g_fSavedProtectedBuffer[client],
        incappedBefore,
        hangingBefore,
        reviveBefore,
        goingToDieBefore,
        thirdStrikeBefore,
        BOOL_TEXT(friendlyFireCausedIncap),
        BOOL_TEXT(g_bSavedProtectedClearBlackWhite[client])
    );
}

void ReviveProtectedVictimFromIncap(int client)
{
    if (!IsSurvivor(client) || !IsPlayerAlive(client))
    {
        return;
    }

    char code[128];
    FormatEx(code, sizeof(code), "GetPlayerFromUserID(%d).ReviveFromIncap();", GetClientUserId(client));
    SetVariantString(code);
    AcceptEntityInput(client, "RunScriptCode");

    // The VScript call performs the real revive transition. These flags are
    // also cleared immediately so the next game frame cannot retain incap/B&W.
    SetSendPropIntIfExists(client, "m_isIncapacitated", 0);
    SetSendPropIntIfExists(client, "m_isHangingFromLedge", 0);
    SetSendPropIntIfExists(client, "m_currentReviveCount", 0);
    SetSendPropIntIfExists(client, "m_isGoingToDie", 0);
    SetSendPropIntIfExists(client, "m_bIsOnThirdStrike", 0);
}

public Action Timer_RestoreProtectedVictimState(Handle timer, any userid)
{
    if (g_bRoundEnded)
    {
        return Plugin_Stop;
    }

    int client = GetClientOfUserId(userid);
    if (!IsSurvivor(client) || !g_bSavedProtectedState[client])
    {
        return Plugin_Stop;
    }

    if (!IsPlayerAlive(client))
    {
        int rescuer = FindAliveSurvivor(client);
        if (rescuer <= 0 || !RespawnSurvivor(client, rescuer))
        {
            return Plugin_Stop;
        }

        CreateTimer(0.3, Timer_ApplySavedProtectedState, userid, TIMER_FLAG_NO_MAPCHANGE);
        return Plugin_Stop;
    }

    ApplySavedProtectedState(client);
    return Plugin_Stop;
}

public Action Timer_ApplySavedProtectedState(Handle timer, any userid)
{
    int client = GetClientOfUserId(userid);
    if (IsSurvivor(client) && IsPlayerAlive(client) && g_bSavedProtectedState[client])
    {
        ApplySavedProtectedState(client);
    }

    return Plugin_Stop;
}

void ApplySavedProtectedState(int client)
{
    if (!IsSurvivor(client) || !IsPlayerAlive(client) || !g_bSavedProtectedState[client])
    {
        return;
    }

    int currentIncapped = GetSendPropIntOrDefault(client, "m_isIncapacitated", 0);
    int currentHanging = GetSendPropIntOrDefault(client, "m_isHangingFromLedge", 0);
    bool friendlyFireCausedIncap = g_bSavedProtectedClearBlackWhite[client]
        || ((g_iSavedProtectedIncapped[client] == 0 && g_iSavedProtectedHanging[client] == 0)
        && (currentIncapped != 0 || currentHanging != 0));

    if (friendlyFireCausedIncap)
    {
        ReviveProtectedVictimFromIncap(client);
    }
    else
    {
        SetSendPropIntIfExists(client, "m_isIncapacitated", g_iSavedProtectedIncapped[client]);
        SetSendPropIntIfExists(client, "m_isHangingFromLedge", g_iSavedProtectedHanging[client]);
    }

    if (friendlyFireCausedIncap)
    {
        SetSendPropIntIfExists(client, "m_currentReviveCount", 0);
        SetSendPropIntIfExists(client, "m_isGoingToDie", 0);
        SetSendPropIntIfExists(client, "m_bIsOnThirdStrike", 0);
    }
    else
    {
        SetSendPropIntIfExists(client, "m_currentReviveCount", g_iSavedProtectedReviveCount[client]);
        SetSendPropIntIfExists(client, "m_isGoingToDie", g_iSavedProtectedGoingToDie[client]);
        SetSendPropIntIfExists(client, "m_bIsOnThirdStrike", g_iSavedProtectedThirdStrike[client]);
    }

    SetSendPropFloatIfExists(client, "m_healthBuffer", g_fSavedProtectedBuffer[client]);
    SetSendPropFloatIfExists(client, "m_healthBufferTime", g_fSavedProtectedBufferTime[client]);

    if (g_iSavedProtectedHealth[client] < 1)
    {
        g_iSavedProtectedHealth[client] = 1;
    }

    SetEntityHealth(client, g_iSavedProtectedHealth[client]);

    char clientDetails[512];
    int attacker = GetClientOfUserId(g_iSavedProtectedAttackerUserId[client]);
    char attackerDetails[512];
    GetClientAuditDetails(client, clientDetails, sizeof(clientDetails));
    GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
    RbsFfLog(
        "Protected victim state restored: victim={%s} attacker={%s} health=%d revive_count=%d incapacitated=%d hanging=%d going_to_die=%d third_strike=%d buffer=%.1f black_and_white_cleared=%s.",
        clientDetails,
        attackerDetails,
        g_iSavedProtectedHealth[client],
        friendlyFireCausedIncap ? 0 : g_iSavedProtectedReviveCount[client],
        friendlyFireCausedIncap ? 0 : g_iSavedProtectedIncapped[client],
        friendlyFireCausedIncap ? 0 : g_iSavedProtectedHanging[client],
        friendlyFireCausedIncap ? 0 : g_iSavedProtectedGoingToDie[client],
        friendlyFireCausedIncap ? 0 : g_iSavedProtectedThirdStrike[client],
        g_fSavedProtectedBuffer[client],
        BOOL_TEXT(friendlyFireCausedIncap)
    );

    ClearSavedProtectedState(client);
}

void ClearSavedProtectedState(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_bSavedProtectedState[client] = false;
    g_iSavedProtectedAttackerUserId[client] = 0;
    g_iSavedProtectedHealth[client] = 0;
    g_iSavedProtectedReviveCount[client] = 0;
    g_iSavedProtectedIncapped[client] = 0;
    g_iSavedProtectedHanging[client] = 0;
    g_iSavedProtectedGoingToDie[client] = 0;
    g_iSavedProtectedThirdStrike[client] = 0;
    g_bSavedProtectedClearBlackWhite[client] = false;
    g_bProtectedRestorePending[client] = false;
    g_fSavedProtectedBuffer[client] = 0.0;
    g_fSavedProtectedBufferTime[client] = 0.0;
    g_fSavedProtectedUntil[client] = 0.0;
}

void ReverseDamageToAttacker(int attacker, int protectedVictim, int inflictor, float damage, int damagetype, int weapon, float damageForce[3], float damagePosition[3])
{
    if (damage <= 0.0 || !IsActiveHumanSurvivor(attacker))
    {
        return;
    }

    int safeInflictor = GetSafeInflictor(attacker, inflictor);
    int safeWeapon = GetSafeWeapon(weapon);

    g_fPendingPunishUntil[attacker] = GetGameTime() + PUNISH_STATE_WINDOW;
    g_ePendingPunishCause[attacker] = PunishCause_ReflectedFriendlyFire;
    g_iPendingPunishVictimUserId[attacker] = GetClientUserId(protectedVictim);

    SDKHooks_TakeDamage(attacker, safeInflictor, attacker, damage, damagetype, safeWeapon, damageForce, damagePosition);

    RequestReflectedFriendlyFireKickVote(attacker, protectedVictim);

    if (!IsPlayerAlive(attacker) || IsIncapacitated(attacker))
    {
        MarkOwnCharacterForRestore(attacker, "immediate_reflected_damage_death_or_incapacitation");
    }
    else
    {
        CreateTimer(0.1, Timer_CheckWatchedPunishedState, GetClientUserId(attacker), TIMER_FLAG_NO_MAPCHANGE);
    }
}

void RequestReflectedFriendlyFireKickVote(int attacker, int protectedVictim)
{
    if (!IsActiveHumanSurvivor(attacker))
    {
        return;
    }

    float now = GetGameTime();
    if (now < g_fNextFriendlyFireKickVoteAt[attacker])
    {
        return;
    }

    // Collapse shotgun pellets and other same-burst damage callbacks into one
    // native vote request while still allowing a later reflected hit to retry.
    g_fNextFriendlyFireKickVoteAt[attacker] = now + FRIENDLY_FIRE_KICK_VOTE_COOLDOWN;

    int initiator = protectedVictim;
    if (IsBotSurvivor(initiator))
    {
        initiator = GetAfkOwnerOfBot(initiator);
    }

    char attackerDetails[512];
    char victimDetails[512];
    GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
    GetClientAuditDetails(protectedVictim, victimDetails, sizeof(victimDetails));

    if (initiator <= 0
        || initiator > MaxClients
        || !IsClientInGame(initiator)
        || IsFakeClient(initiator)
        || initiator == attacker)
    {
        RbsFfLog(
            "Reflected friendly-fire kick vote skipped: attacker={%s} victim={%s} initiator_client=%d reason=\"no_valid_human_initiator\".",
            attackerDetails,
            victimDetails,
            initiator
        );
        return;
    }

    if (GetFeatureStatus(FeatureType_Native, "RBSVote_CallKickVote") != FeatureStatus_Available)
    {
        RbsFfLog(
            "Reflected friendly-fire kick vote skipped: attacker={%s} victim={%s} initiator=\"%L\" reason=\"rbs_vote_native_unavailable\".",
            attackerDetails,
            victimDetails,
            initiator
        );
        return;
    }

    bool queued = RBSVote_CallKickVote(initiator, attacker);

    RbsFfLog(
        "Reflected friendly-fire kick vote requested: attacker={%s} victim={%s} initiator=\"%L\" native_accepted=%s cooldown=%.1f.",
        attackerDetails,
        victimDetails,
        initiator,
        BOOL_TEXT(queued),
        FRIENDLY_FIRE_KICK_VOTE_COOLDOWN
    );
}

int GetSafeInflictor(int attacker, int inflictor)
{
    if (inflictor > 0 && IsValidEntity(inflictor))
    {
        return inflictor;
    }

    return attacker;
}

int GetSafeWeapon(int weapon)
{
    if (weapon > MaxClients && IsValidEntity(weapon))
    {
        return weapon;
    }

    return -1;
}

bool IsBulletDamage(int damagetype)
{
    return ((damagetype & DMG_BULLET) || (damagetype & DMG_BUCKSHOT));
}

bool IsBulletOrMeleeDamage(int attacker, int inflictor, int weapon, int damagetype)
{
    if (IsBulletDamage(damagetype))
    {
        return true;
    }

    if (IsMeleeWeaponEntity(inflictor) || IsMeleeWeaponEntity(weapon))
    {
        return true;
    }

    if ((damagetype & DMG_SLASH) || (damagetype & DMG_CLUB))
    {
        int activeWeapon = GetActiveWeapon(attacker);
        if (IsMeleeWeaponEntity(activeWeapon))
        {
            return true;
        }
    }

    return false;
}

bool IsMeleeWeaponEntity(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }

    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, "weapon_melee", false);
}

int GetActiveWeapon(int client)
{
    if (!IsSurvivor(client) || !HasEntProp(client, Prop_Send, "m_hActiveWeapon"))
    {
        return -1;
    }

    return GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
}

int GetAfkOwnerOfBot(int bot)
{
    if (!IsBotSurvivor(bot))
    {
        return 0;
    }

    if (!HasEntProp(bot, Prop_Send, "m_humanSpectatorUserID"))
    {
        return 0;
    }

    int userid = GetEntProp(bot, Prop_Send, "m_humanSpectatorUserID");
    if (userid <= 0)
    {
        return 0;
    }

    int owner = GetClientOfUserId(userid);
    if (owner <= 0 || owner > MaxClients || !IsClientInGame(owner) || IsFakeClient(owner))
    {
        return 0;
    }

    return owner;
}

bool IsAfkGroupMemberBot(int bot)
{
    int owner = GetAfkOwnerOfBot(bot);
    if (owner <= 0)
    {
        return false;
    }

    return RBSPData_IsMember(owner);
}


void LogPlayerDeathAudit(Event event, int victim, int attacker)
{
    if (!IsSurvivor(victim))
    {
        return;
    }

    bool friendlyFireKill = IsActiveHumanSurvivor(attacker) && attacker != victim;
    bool trackedPunishment = g_ePendingPunishCause[victim] != PunishCause_None
        && GetGameTime() <= g_fPendingPunishUntil[victim];
    PunishCause activeCause = trackedPunishment ? g_ePendingPunishCause[victim] : PunishCause_None;

    if (!friendlyFireKill && !trackedPunishment && !g_bWatching[victim] && attacker != victim)
    {
        return;
    }

    char victimDetails[512];
    char attackerDetails[512];
    char weaponName[96];
    char cause[48];
    char classification[64];

    GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
    GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
    GetEventWeaponName(event, weaponName, sizeof(weaponName));
    GetPunishCauseName(activeCause, cause, sizeof(cause));

    if (friendlyFireKill)
    {
        strcopy(classification, sizeof(classification), "friendly_fire_kill");
    }
    else if (attacker == victim)
    {
        if (activeCause == PunishCause_ReflectedFriendlyFire)
        {
            strcopy(classification, sizeof(classification), "reflected_tk_suicide");
        }
        else if (activeCause == PunishCause_FallDamage)
        {
            strcopy(classification, sizeof(classification), "watched_fall_suicide");
        }
        else
        {
            strcopy(classification, sizeof(classification), "self_kill");
        }
    }
    else if (activeCause == PunishCause_ReflectedFriendlyFire)
    {
        strcopy(classification, sizeof(classification), "reflected_tk_death");
    }
    else if (activeCause == PunishCause_FallDamage)
    {
        strcopy(classification, sizeof(classification), "watched_fall_death");
    }
    else
    {
        strcopy(classification, sizeof(classification), "watched_world_death");
    }

    int protectedVictim = 0;
    if (activeCause == PunishCause_ReflectedFriendlyFire)
    {
        protectedVictim = GetClientOfUserId(g_iPendingPunishVictimUserId[victim]);
    }
    char protectedVictimDetails[512];
    GetClientAuditDetails(protectedVictim, protectedVictimDetails, sizeof(protectedVictimDetails));

    RbsFfLog(
        "Player death: classification=\"%s\" victim={%s} attacker={%s} reflected_from_victim={%s} event_weapon=\"%s\" punish_cause=\"%s\" watching=%s restore_own=%s ban_on_disconnect=%s healing_blocked=%s.",
        classification,
        victimDetails,
        attackerDetails,
        protectedVictimDetails,
        weaponName,
        cause,
        BOOL_TEXT(g_bWatching[victim]),
        BOOL_TEXT(g_bRestoreOwnOnDisconnect[victim]),
        BOOL_TEXT(g_bBanOnDisconnect[victim]),
        BOOL_TEXT(g_bPunishHealingBlocked[victim])
    );
}

void LogPlayerIncapacitatedAudit(Event event, int victim, int attacker)
{
    if (!IsSurvivor(victim))
    {
        return;
    }

    bool friendlyFireIncap = IsActiveHumanSurvivor(attacker) && attacker != victim;
    bool trackedPunishment = g_ePendingPunishCause[victim] != PunishCause_None
        && GetGameTime() <= g_fPendingPunishUntil[victim];
    PunishCause activeCause = trackedPunishment ? g_ePendingPunishCause[victim] : PunishCause_None;

    if (!friendlyFireIncap && !trackedPunishment)
    {
        return;
    }

    char victimDetails[512];
    char attackerDetails[512];
    char weaponName[96];
    char cause[48];
    char classification[64];

    GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
    GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
    GetEventWeaponName(event, weaponName, sizeof(weaponName));
    GetPunishCauseName(activeCause, cause, sizeof(cause));

    if (friendlyFireIncap)
    {
        strcopy(classification, sizeof(classification), "friendly_fire_incapacitation");
    }
    else if (activeCause == PunishCause_ReflectedFriendlyFire)
    {
        strcopy(classification, sizeof(classification), "reflected_tk_incapacitation");
    }
    else if (activeCause == PunishCause_FallDamage)
    {
        strcopy(classification, sizeof(classification), "watched_fall_incapacitation");
    }
    else
    {
        strcopy(classification, sizeof(classification), "tracked_incapacitation");
    }

    int protectedVictim = 0;
    if (activeCause == PunishCause_ReflectedFriendlyFire)
    {
        protectedVictim = GetClientOfUserId(g_iPendingPunishVictimUserId[victim]);
    }
    char protectedVictimDetails[512];
    GetClientAuditDetails(protectedVictim, protectedVictimDetails, sizeof(protectedVictimDetails));

    RbsFfLog(
        "Player incapacitated: classification=\"%s\" victim={%s} attacker={%s} reflected_from_victim={%s} event_weapon=\"%s\" punish_cause=\"%s\" watching=%s.",
        classification,
        victimDetails,
        attackerDetails,
        protectedVictimDetails,
        weaponName,
        cause,
        BOOL_TEXT(g_bWatching[victim])
    );
}

void LogHealingBlock(int actor, int target, int weapon, const char[] reason)
{
    if (actor <= 0 || actor > MaxClients || !IsClientInGame(actor))
    {
        return;
    }

    float now = GetGameTime();
    if (now < g_fNextHealAuditAt[actor])
    {
        return;
    }

    g_fNextHealAuditAt[actor] = now + HEAL_AUDIT_COOLDOWN;

    char actorDetails[512];
    char targetDetails[512];
    char weaponName[96];
    GetClientAuditDetails(actor, actorDetails, sizeof(actorDetails));
    GetClientAuditDetails(target, targetDetails, sizeof(targetDetails));
    GetWeaponEntityName(weapon, weaponName, sizeof(weaponName));

    RbsFfLog(
        "Healing action blocked: actor={%s} target={%s} item=\"%s\" reason=\"%s\" cooldown=%.1f.",
        actorDetails,
        targetDetails,
        weaponName,
        reason,
        HEAL_AUDIT_COOLDOWN
    );
}

void GetClientAuditDetails(int client, char[] buffer, int maxlen)
{
    if (client <= 0 || client > MaxClients || !IsClientConnected(client))
    {
        Format(buffer, maxlen, "client=%d unavailable", client);
        return;
    }

    char name[MAX_NAME_LENGTH];
    char steamId[64];
    char ip[64];
    char language[8];

    GetClientName(client, name, sizeof(name));

    if (IsFakeClient(client))
    {
        strcopy(steamId, sizeof(steamId), "BOT");
        strcopy(ip, sizeof(ip), "BOT");
        strcopy(language, sizeof(language), "BOT");
    }
    else
    {
        if (!GetClientAuthId(client, AuthId_Steam2, steamId, sizeof(steamId), true))
        {
            if (g_sWatchIdentity[client][0] != '\0')
            {
                strcopy(steamId, sizeof(steamId), g_sWatchIdentity[client]);
            }
            else
            {
                strcopy(steamId, sizeof(steamId), "UNKNOWN");
            }
        }

        if (!GetClientIP(client, ip, sizeof(ip), true))
        {
            strcopy(ip, sizeof(ip), "UNKNOWN");
        }

        GetClientLanguageForAudit(client, language, sizeof(language));
    }

    int team = -1;
    bool groupMember = false;
    if (IsClientInGame(client))
    {
        team = GetClientTeam(client);
        if (!IsFakeClient(client))
        {
            groupMember = RBSPData_IsMember(client);
        }
    }

    Format(
        buffer,
        maxlen,
        "name=\"%s\" userid=%d steamid=\"%s\" ip=\"%s\" language=\"%s\" team=%d group_member=%s bot=%s",
        name,
        GetClientUserId(client),
        steamId,
        ip,
        language,
        team,
        BOOL_TEXT(groupMember),
        BOOL_TEXT(IsFakeClient(client))
    );
}

void GetClientLanguageForAudit(int client, char[] buffer, int maxlen)
{
    if (client <= 0 || client > MaxClients || !IsClientConnected(client) || IsFakeClient(client))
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

void GetEventWeaponName(Event event, char[] buffer, int maxlen)
{
    event.GetString("weapon", buffer, maxlen);
    if (buffer[0] == '\0')
    {
        strcopy(buffer, maxlen, "unknown");
    }
}

void GetDamageSourceName(int attacker, int inflictor, int weapon, char[] buffer, int maxlen)
{
    if (GetWeaponEntityName(weapon, buffer, maxlen))
    {
        return;
    }

    if (GetWeaponEntityName(inflictor, buffer, maxlen))
    {
        return;
    }

    int activeWeapon = GetActiveWeapon(attacker);
    if (GetWeaponEntityName(activeWeapon, buffer, maxlen))
    {
        return;
    }

    strcopy(buffer, maxlen, "unknown");
}

bool GetWeaponEntityName(int entity, char[] buffer, int maxlen)
{
    if (entity > MaxClients && IsValidEntity(entity))
    {
        GetEntityClassname(entity, buffer, maxlen);
        return true;
    }

    strcopy(buffer, maxlen, "unknown");
    return false;
}

void GetPunishCauseName(PunishCause cause, char[] buffer, int maxlen)
{
    switch (cause)
    {
        case PunishCause_ReflectedFriendlyFire: strcopy(buffer, maxlen, "reflected_friendly_fire");
        case PunishCause_FallDamage: strcopy(buffer, maxlen, "fall_damage");
        default: strcopy(buffer, maxlen, "none");
    }
}

void RbsFfLog(const char[] message, any ...)
{
    char formatted[2048];
    VFormat(formatted, sizeof(formatted), message, 2);

    if (g_sRbsFfLogPath[0] == '\0')
    {
        BuildPath(Path_SM, g_sRbsFfLogPath, sizeof(g_sRbsFfLogPath), RBS_FF_LOG_FILE);
    }

    LogToFileEx(g_sRbsFfLogPath, "%s", formatted);
}

bool IsBlockedHealingItem(int weapon)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return false;
    }

    char classname[64];
    GetEntityClassname(weapon, classname, sizeof(classname));

    return StrEqual(classname, "weapon_first_aid_kit", false) || StrEqual(classname, "weapon_pain_pills", false) || StrEqual(classname, "weapon_adrenaline", false);
}

int FindSurvivorBotByCharacter(int character)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsBotSurvivor(client) && GetSurvivorCharacter(client) == character)
        {
            return client;
        }
    }

    return 0;
}

void QueueDisconnectedBotGuard(int client)
{
    if (g_bRoundEnded || !IsActiveHumanSurvivor(client))
    {
        return;
    }

    char clientDetails[512];
    GetClientAuditDetails(client, clientDetails, sizeof(clientDetails));
    RbsFfLog(
        "Disconnect bot guard scheduled: disconnected_player={%s} delay=%.1f.",
        clientDetails,
        DISCONNECT_BOT_GUARD_DELAY
    );

    CreateTimer(
        DISCONNECT_BOT_GUARD_DELAY,
        Timer_TeleportAllSurvivorBots,
        0,
        TIMER_FLAG_NO_MAPCHANGE
    );
}

public Action Timer_TeleportAllSurvivorBots(Handle timer, any data)
{
    if (g_bRoundEnded)
    {
        return Plugin_Stop;
    }

    // IsPlayerAlive remains true for incapacitated and ledge-hanging survivors,
    // so every living survivor bot is included regardless of incap state.
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsBotSurvivor(bot) || !IsPlayerAlive(bot))
        {
            continue;
        }

        int target = FindDisconnectGuardTarget(bot);
        if (target <= 0)
        {
            continue;
        }

        float position[3];
        float angles[3];
        float velocity[3] = {0.0, 0.0, 0.0};

        FindDisconnectGuardSafePosition(bot, target, position);
        GetClientEyeAngles(target, angles);
        angles[0] = 0.0;
        angles[2] = 0.0;

        TeleportEntity(bot, position, angles, velocity);

        char botDetails[512];
        char targetDetails[512];
        GetClientAuditDetails(bot, botDetails, sizeof(botDetails));
        GetClientAuditDetails(target, targetDetails, sizeof(targetDetails));
        RbsFfLog(
            "Disconnect bot guard teleported survivor bot: bot={%s} target={%s} position=(%.1f, %.1f, %.1f).",
            botDetails,
            targetDetails,
            position[0],
            position[1],
            position[2]
        );
    }

    return Plugin_Stop;
}

int FindDisconnectGuardTarget(int movingBot)
{
    int standingHumans[MAXPLAYERS + 1];
    int incapacitatedHumans[MAXPLAYERS + 1];
    int standingBots[MAXPLAYERS + 1];
    int incapacitatedBots[MAXPLAYERS + 1];

    int standingHumanCount;
    int incapacitatedHumanCount;
    int standingBotCount;
    int incapacitatedBotCount;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (client == movingBot || !IsSurvivor(client) || !IsPlayerAlive(client))
        {
            continue;
        }

        bool standing = !IsIncapacitated(client);

        if (!IsFakeClient(client))
        {
            if (standing)
            {
                standingHumans[standingHumanCount++] = client;
            }
            else
            {
                incapacitatedHumans[incapacitatedHumanCount++] = client;
            }
        }
        else if (standing)
        {
            standingBots[standingBotCount++] = client;
        }
        else
        {
            incapacitatedBots[incapacitatedBotCount++] = client;
        }
    }

    if (standingHumanCount > 0)
    {
        return standingHumans[GetRandomInt(0, standingHumanCount - 1)];
    }

    if (incapacitatedHumanCount > 0)
    {
        return incapacitatedHumans[GetRandomInt(0, incapacitatedHumanCount - 1)];
    }

    if (standingBotCount > 0)
    {
        return standingBots[GetRandomInt(0, standingBotCount - 1)];
    }

    if (incapacitatedBotCount > 0)
    {
        return incapacitatedBots[GetRandomInt(0, incapacitatedBotCount - 1)];
    }

    return 0;
}

void FindDisconnectGuardSafePosition(int movingBot, int target, float result[3])
{
    float targetOrigin[3];
    float targetAngles[3];
    GetClientAbsOrigin(target, targetOrigin);
    GetClientEyeAngles(target, targetAngles);

    static const float localOffsets[8][2] =
    {
        {-55.0,   0.0},
        { 55.0,   0.0},
        {  0.0, -55.0},
        {  0.0,  55.0},
        {-45.0, -45.0},
        {-45.0,  45.0},
        { 45.0, -45.0},
        { 45.0,  45.0}
    };

    float yaw = DegToRad(targetAngles[1]);
    float cosine = Cosine(yaw);
    float sine = Sine(yaw);

    for (int i = 0; i < sizeof(localOffsets); i++)
    {
        float candidate[3];
        candidate[0] = targetOrigin[0]
            + localOffsets[i][0] * cosine
            - localOffsets[i][1] * sine;
        candidate[1] = targetOrigin[1]
            + localOffsets[i][0] * sine
            + localOffsets[i][1] * cosine;
        candidate[2] = targetOrigin[2] + 32.0;

        if (FindDisconnectGuardGround(movingBot, candidate, result))
        {
            return;
        }
    }

    result[0] = targetOrigin[0];
    result[1] = targetOrigin[1];
    result[2] = targetOrigin[2] + 10.0;
}

bool FindDisconnectGuardGround(int client, const float start[3], float result[3])
{
    float end[3];
    end[0] = start[0];
    end[1] = start[1];
    end[2] = start[2] - 128.0;

    TR_TraceRayFilter(
        start,
        end,
        MASK_PLAYERSOLID,
        RayType_EndPoint,
        TraceFilter_DisconnectGuardIgnorePlayers,
        client
    );

    if (!TR_DidHit())
    {
        return false;
    }

    TR_GetEndPosition(result);
    result[2] += 3.0;

    float mins[3] = {-16.0, -16.0, 0.0};
    float maxs[3] = { 16.0,  16.0, 72.0};

    TR_TraceHullFilter(
        result,
        result,
        mins,
        maxs,
        MASK_PLAYERSOLID,
        TraceFilter_DisconnectGuardIgnoreOnlyClient,
        client
    );

    return !TR_DidHit();
}

public bool TraceFilter_DisconnectGuardIgnorePlayers(int entity, int contentsMask, any data)
{
    return entity < 1 || entity > MaxClients;
}

public bool TraceFilter_DisconnectGuardIgnoreOnlyClient(int entity, int contentsMask, any data)
{
    return entity != data;
}

int FindAliveSurvivor(int excludeClient)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (client != excludeClient && IsSurvivor(client) && IsPlayerAlive(client))
        {
            return client;
        }
    }

    return 0;
}

int GetSurvivorCharacter(int client)
{
    if (!IsSurvivor(client) || !HasEntProp(client, Prop_Send, "m_survivorCharacter"))
    {
        return -1;
    }

    return GetEntProp(client, Prop_Send, "m_survivorCharacter");
}

bool IsValidSurvivorCharacter(int character)
{
    return (character >= 0 && character < MAX_SURVIVOR_CHARACTERS);
}

bool IsIncapacitated(int client)
{
    return (GetSendPropIntOrDefault(client, "m_isIncapacitated", 0) != 0 || GetSendPropIntOrDefault(client, "m_isHangingFromLedge", 0) != 0);
}

int GetSendPropIntOrDefault(int client, const char[] prop, int defaultValue)
{
    if (IsSurvivor(client) && HasEntProp(client, Prop_Send, prop))
    {
        return GetEntProp(client, Prop_Send, prop);
    }

    return defaultValue;
}

float GetSendPropFloatOrDefault(int client, const char[] prop, float defaultValue)
{
    if (IsSurvivor(client) && HasEntProp(client, Prop_Send, prop))
    {
        return GetEntPropFloat(client, Prop_Send, prop);
    }

    return defaultValue;
}

void SetSendPropIntIfExists(int client, const char[] prop, int value)
{
    if (IsSurvivor(client) && HasEntProp(client, Prop_Send, prop))
    {
        SetEntProp(client, Prop_Send, prop, value);
    }
}

void SetSendPropFloatIfExists(int client, const char[] prop, float value)
{
    if (IsSurvivor(client) && HasEntProp(client, Prop_Send, prop))
    {
        SetEntPropFloat(client, Prop_Send, prop, value);
    }
}

void ClearPinnedRescueState(int victim)
{
    if (victim <= 0 || victim > MaxClients)
    {
        return;
    }

    g_bPinnedBySpecial[victim] = false;
    g_iPinnedSpecialUserId[victim] = 0;
}

void ClearPinnedVictimsForSpecial(int special, const char[] reason)
{
    if (special <= 0 || special > MaxClients)
    {
        return;
    }

    int specialUserId = GetClientUserId(special);
    if (specialUserId <= 0)
    {
        return;
    }

    float graceUntil = GetGameTime() + RESCUE_FF_GRACE_SECONDS;

    for (int victim = 1; victim <= MaxClients; victim++)
    {
        if (!g_bPinnedBySpecial[victim] || g_iPinnedSpecialUserId[victim] != specialUserId)
        {
            continue;
        }

        ClearPinnedRescueState(victim);

        if (IsSurvivor(victim) && IsPlayerAlive(victim) && graceUntil > g_fRescueFriendlyFireUntil[victim])
        {
            g_fRescueFriendlyFireUntil[victim] = graceUntil;
        }

        char victimDetails[512];
        char specialDetails[512];
        GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
        GetClientAuditDetails(special, specialDetails, sizeof(specialDetails));

        RbsFfLog(
            "Event-tracked domination cleared by dominator removal: victim={%s} dominator={%s} reason=\"%s\" post_rescue_grace=%.1f.",
            victimDetails,
            specialDetails,
            reason,
            RESCUE_FF_GRACE_SECONDS
        );
    }
}

bool GetRescueFriendlyFireProtection(int victim, char[] reason, int reasonLength)
{
    if (!IsSurvivor(victim) || !IsPlayerAlive(victim))
    {
        return false;
    }

    if (g_bPinnedBySpecial[victim])
    {
        strcopy(reason, reasonLength, "event_tracked_special_infected_grab");
        return true;
    }

    if (g_fRescueFriendlyFireUntil[victim] > GetGameTime())
    {
        strcopy(reason, reasonLength, "post_rescue_grace");
        return true;
    }

    int dominator = -1;

    if (GetFeatureStatus(FeatureType_Native, "L4D2_GetSpecialInfectedDominatingMe") == FeatureStatus_Available)
    {
        dominator = L4D2_GetSpecialInfectedDominatingMe(victim);
    }
    else
    {
        dominator = GetDominatingInfectedFromSendProps(victim);
    }

    if (dominator > 0)
    {
        strcopy(reason, reasonLength, "special_infected_grab");
        return true;
    }

    return false;
}

int GetDominatingInfectedFromSendProps(int victim)
{
    int dominator = GetSendPropEntityOrDefault(victim, "m_pummelAttacker", -1);
    if (dominator > 0)
    {
        return dominator;
    }

    dominator = GetSendPropEntityOrDefault(victim, "m_carryAttacker", -1);
    if (dominator > 0)
    {
        return dominator;
    }

    dominator = GetSendPropEntityOrDefault(victim, "m_pounceAttacker", -1);
    if (dominator > 0)
    {
        return dominator;
    }

    dominator = GetSendPropEntityOrDefault(victim, "m_tongueOwner", -1);
    if (dominator > 0)
    {
        return dominator;
    }

    return GetSendPropEntityOrDefault(victim, "m_jockeyAttacker", -1);
}

int GetSendPropEntityOrDefault(int client, const char[] prop, int defaultValue)
{
    if (IsSurvivor(client) && HasEntProp(client, Prop_Send, prop))
    {
        return GetEntPropEnt(client, Prop_Send, prop);
    }

    return defaultValue;
}

int GetIntentDamageLogBucket(int victim, int reportedAttacker, int resolvedAttacker)
{
    if (resolvedAttacker > 0 && resolvedAttacker <= MaxClients)
    {
        return resolvedAttacker;
    }

    if (reportedAttacker > 0 && reportedAttacker <= MaxClients)
    {
        return reportedAttacker;
    }

    return victim;
}

void MergeIntentLogText(char[] stored, int maxlen, const char[] current)
{
    if (stored[0] == '\0')
    {
        strcopy(stored, maxlen, current);
        return;
    }

    if (!StrEqual(stored, current, false) && !StrEqual(stored, "mixed", false))
    {
        strcopy(stored, maxlen, "mixed");
    }
}

void AddIntentLogVictim(int bucket, int victim)
{
    if (bucket <= 0 || bucket > MaxClients || victim <= 0 || victim > MaxClients || !IsClientConnected(victim))
    {
        return;
    }

    char victimName[MAX_NAME_LENGTH];
    char victimToken[96];
    GetClientName(victim, victimName, sizeof(victimName));
    Format(victimToken, sizeof(victimToken), "%s#%d", victimName, GetClientUserId(victim));

    if (StrContains(g_sIntentLogVictims[bucket], victimToken, false) != -1)
    {
        return;
    }

    if (g_sIntentLogVictims[bucket][0] != '\0')
    {
        StrCat(g_sIntentLogVictims[bucket], sizeof(g_sIntentLogVictims[]), ", ");
    }

    StrCat(g_sIntentLogVictims[bucket], sizeof(g_sIntentLogVictims[]), victimToken);
    g_iIntentLogVictimCount[bucket]++;
}

void ClearIntentDamageLogBucket(int bucket)
{
    if (bucket <= 0 || bucket > MaxClients)
    {
        return;
    }

    if (g_hIntentLogTimer[bucket] != null)
    {
        delete g_hIntentLogTimer[bucket];
        g_hIntentLogTimer[bucket] = null;
    }

    g_fIntentLogTotalDamage[bucket] = 0.0;
    g_iIntentLogHitCount[bucket] = 0;
    g_iIntentLogVictimCount[bucket] = 0;
    g_iIntentLogDamageTypeMask[bucket] = 0;
    g_bIntentLogClearedProtectedSnapshot[bucket] = false;
    g_sIntentLogReportedAttacker[bucket][0] = '\0';
    g_sIntentLogResolvedAttacker[bucket][0] = '\0';
    g_sIntentLogVictims[bucket][0] = '\0';
    g_sIntentLogSource[bucket][0] = '\0';
    g_sIntentLogReason[bucket][0] = '\0';
}

void FlushIntentDamageLog(int bucket)
{
    if (bucket <= 0 || bucket > MaxClients)
    {
        return;
    }

    if (g_iIntentLogHitCount[bucket] <= 0)
    {
        ClearIntentDamageLogBucket(bucket);
        return;
    }

    RbsFfLog(
        "Unintentional Survivor damage blocked (grouped): reported_attacker={%s} resolved_attacker={%s} victims=\"%s\" victim_count=%d hits=%d total_damage=%.1f damage_type_mask=%d source=\"%s\" reason=\"%s\" exact_aim_required=yes infected_damage_unchanged=yes original_damage_blocked=yes reflected_damage=no punishment=no stale_ff_snapshot_cleared=%s debounce=%.1f.",
        g_sIntentLogReportedAttacker[bucket],
        g_sIntentLogResolvedAttacker[bucket],
        g_sIntentLogVictims[bucket],
        g_iIntentLogVictimCount[bucket],
        g_iIntentLogHitCount[bucket],
        g_fIntentLogTotalDamage[bucket],
        g_iIntentLogDamageTypeMask[bucket],
        g_sIntentLogSource[bucket],
        g_sIntentLogReason[bucket],
        BOOL_TEXT(g_bIntentLogClearedProtectedSnapshot[bucket]),
        INTENT_LOG_DEBOUNCE
    );

    ClearIntentDamageLogBucket(bucket);
}

public Action Timer_FlushIntentDamageLog(Handle timer, any data)
{
    int bucket = data;
    if (bucket <= 0 || bucket > MaxClients)
    {
        return Plugin_Stop;
    }

    if (g_hIntentLogTimer[bucket] == timer)
    {
        g_hIntentLogTimer[bucket] = null;
    }

    FlushIntentDamageLog(bucket);
    return Plugin_Stop;
}

void QueueIntentDamageLog(
    int victim,
    int reportedAttacker,
    int inflictor,
    int weapon,
    float damage,
    int damagetype,
    int resolvedAttacker,
    const char[] reason,
    bool clearedProtectedSnapshot)
{
    int bucket = GetIntentDamageLogBucket(victim, reportedAttacker, resolvedAttacker);
    if (bucket <= 0 || bucket > MaxClients)
    {
        return;
    }

    char reportedAttackerDetails[512];
    char resolvedAttackerDetails[512];
    char damageSource[96];
    GetClientAuditDetails(reportedAttacker, reportedAttackerDetails, sizeof(reportedAttackerDetails));
    GetClientAuditDetails(resolvedAttacker, resolvedAttackerDetails, sizeof(resolvedAttackerDetails));
    GetDamageSourceName(reportedAttacker, inflictor, weapon, damageSource, sizeof(damageSource));

    MergeIntentLogText(g_sIntentLogReportedAttacker[bucket], sizeof(g_sIntentLogReportedAttacker[]), reportedAttackerDetails);
    MergeIntentLogText(g_sIntentLogResolvedAttacker[bucket], sizeof(g_sIntentLogResolvedAttacker[]), resolvedAttackerDetails);
    MergeIntentLogText(g_sIntentLogSource[bucket], sizeof(g_sIntentLogSource[]), damageSource);
    MergeIntentLogText(g_sIntentLogReason[bucket], sizeof(g_sIntentLogReason[]), reason);
    AddIntentLogVictim(bucket, victim);

    g_fIntentLogTotalDamage[bucket] += damage;
    g_iIntentLogHitCount[bucket]++;
    g_iIntentLogDamageTypeMask[bucket] |= damagetype;
    g_bIntentLogClearedProtectedSnapshot[bucket] = g_bIntentLogClearedProtectedSnapshot[bucket] || clearedProtectedSnapshot;

    if (g_hIntentLogTimer[bucket] != null)
    {
        delete g_hIntentLogTimer[bucket];
        g_hIntentLogTimer[bucket] = null;
    }

    g_hIntentLogTimer[bucket] = CreateTimer(
        INTENT_LOG_DEBOUNCE,
        Timer_FlushIntentDamageLog,
        bucket,
        TIMER_FLAG_NO_MAPCHANGE
    );
}

Action BlockUnintentionalSurvivorDamage(
    int victim,
    int reportedAttacker,
    int inflictor,
    int weapon,
    float &damage,
    int damagetype,
    int resolvedAttacker,
    const char[] reason)
{
    bool clearedProtectedSnapshot = g_bSavedProtectedState[victim];
    ClearSavedProtectedState(victim);

    QueueIntentDamageLog(
        victim,
        reportedAttacker,
        inflictor,
        weapon,
        damage,
        damagetype,
        resolvedAttacker,
        reason,
        clearedProtectedSnapshot
    );

    damage = 0.0;
    return Plugin_Handled;
}

bool IsAttackerDirectlyLookingAtVictim(int attacker, int victim)
{
    if (!IsSurvivor(attacker) || !IsSurvivor(victim) || attacker == victim || !IsPlayerAlive(attacker))
    {
        return false;
    }

    return GetClientAimTarget(attacker, false) == victim;
}

bool IsKnownHazardDamageSource(int attacker, int inflictor, int weapon)
{
    int candidates[3];
    candidates[0] = inflictor;
    candidates[1] = weapon;
    candidates[2] = attacker;

    for (int i = 0; i < sizeof(candidates); i++)
    {
        int entity = candidates[i];
        if (!IsHazardEntitySlot(entity) || !IsValidEntity(entity))
        {
            continue;
        }

        if (g_bTrackedExplodable[entity] || g_iHazardOwnerUserId[entity] != 0)
        {
            return true;
        }

        char classname[64];
        GetEntityClassname(entity, classname, sizeof(classname));
        if (IsIntentHazardClass(classname))
        {
            return true;
        }
    }

    return false;
}

bool IsIntentHazardClass(const char[] classname)
{
    return StrEqual(classname, "inferno", false)
        || StrEqual(classname, "entityflame", false)
        || StrEqual(classname, "env_explosion", false)
        || StrEqual(classname, "molotov_projectile", false)
        || StrEqual(classname, "pipe_bomb_projectile", false)
        || StrEqual(classname, "fire_cracker_blast", false)
        || StrEqual(classname, "grenade_launcher_projectile", false);
}

bool IsFireDamage(int damagetype)
{
    return (damagetype & DMG_BURN) != 0;
}

public void L4D_MolotovProjectile_Post(
    int client,
    int projectile,
    const float vecPos[3],
    const float vecAng[3],
    const float vecVel[3],
    const float vecRot[3])
{
    if (IsSurvivor(client) && IsHazardEntitySlot(projectile))
    {
        SetHazardOwner(projectile, client);
    }
}

public void L4D_Molotov_Detonate_Post(int entity, int client)
{
    int owner = ResolveHazardOwnerFromEntity(entity);
    if (owner == 0 && IsSurvivor(client))
    {
        owner = client;
    }

    if (owner == 0)
    {
        return;
    }

    float origin[3];
    if (!GetHazardEntityOrigin(entity, origin))
    {
        GetClientAbsOrigin(owner, origin);
    }

    RememberFireDetonation(owner, origin);
}

public void OnHazardPhysicsSpawned(int entity)
{
    InspectExplodablePhysicsEntity(entity);
}

void InspectHazardEntity(int entity)
{
    if (!IsHazardEntitySlot(entity) || !IsValidEntity(entity))
    {
        return;
    }

    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));

    if (StrEqual(classname, "weapon_gascan", false))
    {
        TrackExplodableEntity(entity);
    }
    else if (IsPotentialExplodableClass(classname))
    {
        InspectExplodablePhysicsEntity(entity);
    }

    if (IsIntentHazardClass(classname))
    {
        RequestFrame(Frame_CaptureHazardOwner, EntIndexToEntRef(entity));
    }
}

bool IsPotentialExplodableClass(const char[] classname)
{
    return StrEqual(classname, "prop_physics", false)
        || StrEqual(classname, "prop_physics_multiplayer", false)
        || StrEqual(classname, "physics_prop", false)
        || StrEqual(classname, "prop_fuel_barrel", false);
}

void InspectExplodablePhysicsEntity(int entity)
{
    if (!IsHazardEntitySlot(entity) || !IsValidEntity(entity))
    {
        return;
    }

    char modelName[PLATFORM_MAX_PATH];
    modelName[0] = '\0';

    if (HasEntProp(entity, Prop_Data, "m_ModelName"))
    {
        GetEntPropString(entity, Prop_Data, "m_ModelName", modelName, sizeof(modelName));
    }

    if (StrEqual(modelName, MODEL_GASCAN, false)
        || StrEqual(modelName, MODEL_PROPANE_TANK, false))
    {
        TrackExplodableEntity(entity);
    }
}

void TrackExplodableEntity(int entity)
{
    if (!IsHazardEntitySlot(entity) || !IsValidEntity(entity))
    {
        return;
    }

    g_bTrackedExplodable[entity] = true;

    if (!g_bExplodableDamageHooked[entity])
    {
        SDKHook(entity, SDKHook_OnTakeDamage, OnTrackedExplodableTakeDamage);
        g_bExplodableDamageHooked[entity] = true;
    }

    if (!g_bExplodableOutputHooked[entity])
    {
        HookSingleEntityOutput(entity, "OnKilled", Output_TrackedExplodableKilled, true);
        g_bExplodableOutputHooked[entity] = true;
    }
}

public Action OnTrackedExplodableTakeDamage(
    int victim,
    int &attacker,
    int &inflictor,
    float &damage,
    int &damagetype,
    int &weapon,
    float damageForce[3],
    float damagePosition[3])
{
    if (damage <= 0.0 || !IsHazardEntitySlot(victim) || !g_bTrackedExplodable[victim])
    {
        return Plugin_Continue;
    }

    int owner = ResolveSurvivorHazardOwner(attacker, inflictor, weapon);

    if (owner == 0 && IsFireDamage(damagetype))
    {
        float origin[3];
        if (GetHazardEntityOrigin(victim, origin))
        {
            owner = FindRecentFireDetonationOwner(origin);
        }
    }

    if (owner > 0)
    {
        SetHazardOwner(victim, owner);
    }
    else
    {
        ClearHazardOwner(victim);
    }

    return Plugin_Continue;
}

public void Output_TrackedExplodableKilled(const char[] output, int caller, int activator, float delay)
{
    if (!IsHazardEntitySlot(caller) || !g_bTrackedExplodable[caller])
    {
        return;
    }

    int owner = IsSurvivor(activator) ? activator : ResolveHazardOwnerFromEntity(caller);
    if (owner == 0)
    {
        return;
    }

    float origin[3];
    if (GetHazardEntityOrigin(caller, origin))
    {
        RememberFireDetonation(owner, origin);
    }
}

public void Frame_CaptureHazardOwner(int entityRef)
{
    int entity = EntRefToEntIndex(entityRef);
    if (entity == INVALID_ENT_REFERENCE || !IsHazardEntitySlot(entity) || !IsValidEntity(entity))
    {
        return;
    }

    int ownerEntity = GetHazardOwnerCandidate(entity);
    int owner = ResolveHazardOwnerFromEntity(ownerEntity);

    if (owner == 0)
    {
        float origin[3];
        if (GetHazardEntityOrigin(entity, origin))
        {
            owner = FindRecentFireDetonationOwner(origin);
        }
    }

    if (owner > 0)
    {
        SetHazardOwner(entity, owner);
    }
    else
    {
        ClearHazardOwner(entity);
    }
}

int GetHazardOwnerCandidate(int entity)
{
    static const char ownerProps[][] =
    {
        "m_hOwnerEntity",
        "m_hThrower",
        "m_hOwner"
    };

    for (int i = 0; i < sizeof(ownerProps); i++)
    {
        if (HasEntProp(entity, Prop_Send, ownerProps[i]))
        {
            int owner = GetEntPropEnt(entity, Prop_Send, ownerProps[i]);
            if (owner > 0)
            {
                return owner;
            }
        }

        if (HasEntProp(entity, Prop_Data, ownerProps[i]))
        {
            int owner = GetEntPropEnt(entity, Prop_Data, ownerProps[i]);
            if (owner > 0)
            {
                return owner;
            }
        }
    }

    return -1;
}

int ResolveSurvivorHazardOwner(int attacker, int inflictor, int weapon)
{
    int candidates[3];
    candidates[0] = inflictor;
    candidates[1] = weapon;
    candidates[2] = attacker;

    for (int i = 0; i < sizeof(candidates); i++)
    {
        int entity = candidates[i];
        int owner = ResolveHazardOwnerFromEntity(entity);
        if (owner > 0)
        {
            return owner;
        }

        // Some projectile/effect entities expose their owner immediately even
        // before the deferred entity-created capture frame has executed.
        if (IsHazardEntitySlot(entity) && IsValidEntity(entity))
        {
            int ownerEntity = GetHazardOwnerCandidate(entity);
            if (IsSurvivor(ownerEntity))
            {
                return ownerEntity;
            }
        }
    }

    return 0;
}

int ResolveHazardOwnerFromEntity(int entity)
{
    if (IsSurvivor(entity))
    {
        return entity;
    }

    if (!IsHazardEntitySlot(entity)
        || g_iHazardOwnerUserId[entity] == 0
        || GetGameTime() > g_fHazardOwnerUntil[entity])
    {
        return 0;
    }

    int owner = GetClientOfUserId(g_iHazardOwnerUserId[entity]);
    return IsSurvivor(owner) ? owner : 0;
}

void SetHazardOwner(int entity, int owner)
{
    if (!IsHazardEntitySlot(entity) || !IsSurvivor(owner))
    {
        return;
    }

    g_iHazardOwnerUserId[entity] = GetClientUserId(owner);
    g_fHazardOwnerUntil[entity] = GetGameTime() + HAZARD_OWNER_DURATION;
}

void ClearHazardOwner(int entity)
{
    if (!IsHazardEntitySlot(entity))
    {
        return;
    }

    g_iHazardOwnerUserId[entity] = 0;
    g_fHazardOwnerUntil[entity] = 0.0;
}

void RememberFireDetonation(int owner, const float origin[3])
{
    if (!IsSurvivor(owner))
    {
        return;
    }

    g_fRecentFireDetonationAt[owner] = GetGameTime();
    g_vRecentFireDetonationOrigin[owner][0] = origin[0];
    g_vRecentFireDetonationOrigin[owner][1] = origin[1];
    g_vRecentFireDetonationOrigin[owner][2] = origin[2];
}

int FindRecentFireDetonationOwner(const float origin[3])
{
    float now = GetGameTime();
    float bestDistance = FIRE_DETONATION_RADIUS + 1.0;
    int bestOwner = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsSurvivor(client)
            || g_fRecentFireDetonationAt[client] <= 0.0
            || now - g_fRecentFireDetonationAt[client] > FIRE_DETONATION_MEMORY)
        {
            continue;
        }

        float distance = GetVectorDistance(origin, g_vRecentFireDetonationOrigin[client]);
        if (distance <= FIRE_DETONATION_RADIUS && distance < bestDistance)
        {
            bestDistance = distance;
            bestOwner = client;
        }
    }

    return bestOwner;
}

bool GetHazardEntityOrigin(int entity, float origin[3])
{
    if (!IsHazardEntitySlot(entity) || !IsValidEntity(entity))
    {
        return false;
    }

    if (HasEntProp(entity, Prop_Data, "m_vecAbsOrigin"))
    {
        GetEntPropVector(entity, Prop_Data, "m_vecAbsOrigin", origin);
        return true;
    }

    if (HasEntProp(entity, Prop_Send, "m_vecOrigin"))
    {
        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", origin);
        return true;
    }

    return false;
}

bool IsHazardEntitySlot(int entity)
{
    return entity > MaxClients && entity < MAX_ENTITY_SLOTS;
}

void ClearHazardEntityState(int entity, bool clearHookState)
{
    if (entity <= MaxClients || entity >= MAX_ENTITY_SLOTS)
    {
        return;
    }

    ClearHazardOwner(entity);

    if (clearHookState)
    {
        g_bTrackedExplodable[entity] = false;
        g_bExplodableDamageHooked[entity] = false;
        g_bExplodableOutputHooked[entity] = false;
    }
}

void ClearClientHazardTracking(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_fRecentFireDetonationAt[client] = 0.0;
    g_vRecentFireDetonationOrigin[client][0] = 0.0;
    g_vRecentFireDetonationOrigin[client][1] = 0.0;
    g_vRecentFireDetonationOrigin[client][2] = 0.0;
    ClearIntentDamageLogBucket(client);
}

void ResetHazardTracking(bool clearHookState)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ClearClientHazardTracking(client);
    }

    for (int entity = MaxClients + 1; entity < MAX_ENTITY_SLOTS; entity++)
    {
        ClearHazardEntityState(entity, clearHookState);
    }
}

bool IsActiveHumanSurvivor(int client)
{
    return (IsSurvivor(client) && !IsFakeClient(client));
}

bool IsBotSurvivor(int client)
{
    return (IsSurvivor(client) && IsFakeClient(client));
}

bool IsSurvivor(int client)
{
    return (client > 0 && client <= MaxClients && IsClientInGame(client) && GetClientTeam(client) == TEAM_SURVIVOR);
}
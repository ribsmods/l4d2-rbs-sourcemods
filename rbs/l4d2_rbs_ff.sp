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
 * 8. Localize player-facing prose in the 12 RBS languages using native SourceMod
 *    phrases in translations/l4d2_rbs_ff.phrases.txt; English is canonical.
 * 9. Use %T with the actual recipient; keep language lookup for audit metadata only.
 *    Reserve RBS Translate/LibreTranslate for real player chat; keep logs in English.
 * 10. Use \x03 for player names, \x05 for green, \x04 for yellow and \x01 for default.
 * 11. Keep BAN_MINUTES as the single ban-duration value used by the database, logs and chat.
 * 12. Read the six member FF preferences through optional RBS_TAB_GetPreference; missing values default OFF.
 *     Incap Fire OFF is vanilla; NULLIFY blocks fire FF involving a member who is incapacitated/hanging.
 * 13. Survivor bots: allow only Survivor-caused DMG_BULLET with direct attacker LOS;
 *     block other Survivor-caused damage and always block Fire/Explosive damage.
 */

// Version 2.8 - Survivor bots only receive Survivor-caused DMG_BULLET damage
//               when the attacker has direct LOS to the bot. Block other Survivor FF
//               categories against bots; always block Fire and Explosive damage to bots.
//               Preserve ordinary infected melee/other non-fire damage.
// Version 2.7 - Apply reciprocal member damage modes to self-inflicted Survivor damage.
//               Explosive: NULLIFY now blocks self-damage (e.g. Grenade Launcher).
//               Grace keeps its LOS behaviour; OFF remains vanilla.
// Version 2.6 - Change Incap Fire to OFF/NULLIFY: OFF is vanilla; NULLIFY protects the
//               selected member from causing or receiving fire FF while incapacitated/hanging.
//               Read legacy boolean ON as NULLIFY; legacy OFF remains OFF.
// Version 2.5 - Add reciprocal TAB member policies for Bullet, Melee, Explosive and Fire.
//               Add member Reflect Non Member override and reciprocal Incap Fire permission.
//               Route Grace through the existing LOS, shared per-attacker hit counters and reflection stages.
//               Resolve Survivor fire/explosive owners from engine and entity ownership data.
//               Replace universal explosive blocking with per-event policy resolution.
// Version 2.4 - Defer reflection-disconnect bans briefly; cancel and roll them back when a map vote
//               passes or map_transition/map_end fires. Clear saved griefer state and guard late SQL callbacks.
// Version 2.3 - Clear FF reflection/griefer state when a map-change vote passes or map_transition fires.
//               Suppress disconnect/kill bans during the transition and reset the guard on map start.
// Version 2.2 - Native SourceMod localization in 12 languages for kick reasons and
//               confirmed ban announcements; retain raw chat colors, audit and gameplay.
// Version 2.1 - Recovery only revives living downed Survivors and restores full health.
//               Remove forced respawns and all recovery teleportation.
// Version 2.0 - Reflected member FF requests a 25% payout reduction without immediate point punishment.
// Version 1.38 - Isolate direct bullet/melee FF, fire heat and universal Survivor explosive immunity.
//                Sample confirmed fire exposure by game time; retain heat/reaction state across gaps.
//                Add post-bile immunity and remove hazard ownership tracking.
// Version 1.37 - Refresh temporary reflection to 10 seconds on reflected FF; ban disconnects while reflecting.
//                Use pre-hit reflection for kill punishment; retain v1.36 survivor recovery.
// Version 1.36 - Keep only the last replacement association; try alternate safe recovery destinations.
//                Evaluate replacement condition at recovery time and preserve living-team healing.
// Version 1.35 - Attribute direct FF incap/death to pre-hit grace; allow the final grace hit without kill punishment.
//                Scope incident attribution to damage processing and clear it on client/round transitions.
// Version 1.34 - Restore the v1.30 Steam2 group-ban upsert; verify the active ban before announcing.
// Version 1.33 - Give Survivor bots complete fire damage immunity before ordinary FF rules.
// Version 1.32 - Human-only direct FF, shared grace, incap exhaustion, timed bans and replacement-safe recovery.
//                Replace fire escape with individual movement-based heat; block Survivor-caused explosions.
// Version 1.31 - Remove forced respawns, revives, health/state restoration and disconnect bot teleport.
//                Remove incap/kill penalties, punishment watches, healing restrictions, kick votes and bans.
//                Keep member/non-member FF, grace/reflection, ordinary reflected-hit Rank penalties,
//                damage-only FF ledger, fire escape logic and natural Special Infected rescue immunity.
//                Death event is used only to clear temporary immunity and fire tracking.
// Version 1.30 - Move ordinary member bullet/melee FF Rank penalties from grace hits to reflected hits.
//                Each reflected hit requests the existing 10% payout reduction and immediate deduction.
//                Grace-hit incap/kill penalties and existing FF protection/ledger rules are unchanged.
// Version 1.29 - Remove unused attacker parameter from friendly-fire damage type helper.
// Version 1.28 - Replace the persistent killer-cookie table with a permanent friendly-fire event ledger.
//                l4d2_friendly_fire records every pass-through FF damage event between real human Survivors
//                with database time, both names/SteamIDs, damage type and damage value. Incaps and kills are
//                stored as explicit event rows. On a real-human FF incap, the shared gamesdb ledger is checked
//                for any kill by that attacker in the previous 20 minutes; a match triggers the existing timed
//                griefer ban, public announcement and kick. The ledger is never cleared on round/map completion.
// Version 1.27 - Fix SourcePawn compilation errors from adjacent string literals in the persistent killer-cookie SQL/logging code.
//                Behavior is unchanged from 1.26.
// Version 1.26 - Replace the round-scoped griefer flag with a persistent SteamID-backed killer cookie.
//                Killing a real human Survivor arms the cookie in the shared gamesdb database.
//                The cookie survives reconnects, map changes, retries and switching RBS servers.
//                It is cleared only when that player is an active human Survivor at a successful chapter/finale
//                completion (map_transition or finale_vehicle_leaving), matching the completion events used by
//                l4d2_rbs_laugh. If a cookie holder later incapacitates a real human Survivor, immediately save
//                the existing timed group TK ban, announce it and kick the attacker. Bots do not count.
// Version 1.25 - Add a round-scoped human-griefer escalation rule.
//                Killing a real human Survivor arms a SteamID-backed flag for the rest of the round.
//                If that same player later incapacitates any real human Survivor, immediately save the
//                existing timed group TK ban, announce it, and kick the attacker. Bots do not count.
//                The flag survives AFK/team changes and reconnects within the same round, and resets next round.
// Version 1.24 - Refactor FF around member/non-member Survivor relationships and responsible human identity.
//                Universal bile/domination protection runs before membership rules for every Survivor body.
//                Non-member/bot victims are always damageable; only active members and AFK member bots are protected.
//                AFK member bots inherit the member identity for grace counters and Rank penalties.
//                Reflected and self-inflicted damage remain categorically Rank-neutral.
// Version 1.23 - Make self-damage categorically Rank-neutral at the FF attribution layer.
//                Self-damage clears stale FF attribution and can never qualify for immediate, incap or kill Rank reductions.
// Version 1.22 - Route member bullet and melee friendly fire through the same grace/reflection guard.
//                Only member grace hits that actually damage the victim can reduce Rank; reflected hits stay Rank-neutral.
//                Reject Rank payout requests for non-members at the FF Rank wrapper.
// Version 1.21 - Restrict Rank payout reductions to allowed bullet/melee friendly fire only.
//                Keep allowed non-bullet/non-melee Survivor damage Rank-neutral, including incap/kill attribution.
// Version 1.20 - Make self-caused Survivor damage bypass FF classification before fire/aim handling.
//                Fire against another Survivor remains exclusively center/escape based and never uses the direct-aim test.
// Version 1.18 - Prioritize pure-bot bypass, bile/pin rescue immunity, then fire, then direct-aim FF classification.
// Version 1.17 - Remove obsolete AFK group-member bot helper left unused after claimed/unclaimed bot handling was simplified.
// Version 1.16 - Let completely unclaimed Survivor bots receive all damage with no FF protection, watch, reflection or Rank penalty.
//                Treat a bot claimed by a connected human spectator as that player for all FF rules.
// Version 1.15 - Make Survivor-owned fire use its own reaction/escape system with no member rules and no Rank penalties.
//                Reflect fire only when the victim was already incapacitated on the first fire hit.
//                Send ordinary non-reflected FF payout reductions to RBS Rank; reflected FF is Rank-neutral.
//                Send confirmed FF incap/kill reductions without immediate point punishment.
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
#include <left4dhooks>
#include <l4d2_rbs_pdata>

// Optional TAB preference API. Missing TAB preferences resolve to OFF.
native bool RBS_TAB_GetPreference(int client, const char[] preference, char[] value, int maxlen);

enum FfDamageCategory
{
    FfDamage_None = 0,
    FfDamage_Bullet,
    FfDamage_Melee,
    FfDamage_Explosive,
    FfDamage_Fire
};

enum FfPolicyMode
{
    FfMode_Off = 0,
    FfMode_Grace,
    FfMode_Heat,
    FfMode_Nullify
};

#define PLUGIN_VERSION "2.8"

#define TEAM_SURVIVOR 2
#define RESCUE_FF_GRACE_SECONDS 3.0
#define FF_GRACE_REFLECT_SECONDS 10.0
#define FF_GRACE_HITS 3
#define FF_GRACE_STAGE_LIMIT 3
#define RBS_FF_LOG_FILE "logs/l4d2_rbs_ff.log"
#define RBS_FF_VOTE_PASSED_MISSION_CHANGE "#L4D_vote_passed_mission_change"
#define RBS_FF_VOTE_PASSED_CHAPTER_CHANGE "#L4D_vote_passed_chapter_change"
#define INTENT_LOG_DEBOUNCE 1.0
#define FIRE_HEAT_THRESHOLD         100.0
#define FIRE_HEAT_REACTION_TIME       1.0
#define FIRE_HEAT_COOL_RATE          50.0
#define FIRE_HEAT_GLOBAL_REDUCTION   0.10
#define FIRE_HEAT_JUMPING            10.0
#define FIRE_HEAT_ADRENALINE         15.0
#define FIRE_HEAT_RUNNING            22.0
#define FIRE_HEAT_LIMPING            40.0
#define FIRE_HEAT_WALKING            65.0
#define FIRE_HEAT_CROUCHING          75.0
#define FIRE_HEAT_STANDING          100.0
#define FIRE_SPEED_ADRENALINE       260.0
#define FIRE_SPEED_RUNNING          220.0
#define FIRE_SPEED_LIMPING          150.0
#define FIRE_SPEED_WALKING           85.0
#define FIRE_SPEED_CROUCHING         75.0
#define FIRE_SPEED_STANDING           0.0
// Damage callbacks are discrete. Bridge normal short fire-tick gaps without
// creating a fresh reaction window or predicting heat beyond the last hit.
#define FIRE_HEAT_EXPOSURE_GAP        0.75
#define FF_DAMAGE_PAYOUT_REDUCTION 0.25
#define MODEL_PROPANE_TANK "models/props_junk/propanecanister001a.mdl"
#define MODEL_OXYGEN_TANK  "models/props_equipment/oxygentank01.mdl"
#define BOOL_TEXT(%1) ((%1) ? "yes" : "no")

#define DATABASE_CONFIG "gamesdb"
#define DATABASE_TABLE "steam_users"
#define BAN_MINUTES 60
#define RECOVERY_DELAY 0.75
#define RECOVERY_RETRY 0.25
#define RECOVERY_MAX_ATTEMPTS 12
#define DISCONNECT_BAN_DELAY 3.0
#define DISCONNECT_BAN_TRANSITION_WINDOW 10.0
#define FRIENDLY_FIRE_TABLE "l4d2_friendly_fire"

#define FF_PREF_REFLECT_NON_MEMBER "ff_reflect_non_member"
#define FF_PREF_INCAP_FIRE "ff_incap_fire"
#define FF_PREF_BULLET_MODE "ff_bullet_mode"
#define FF_PREF_MELEE_MODE "ff_melee_mode"
#define FF_PREF_EXPLOSIVE_MODE "ff_explosive_mode"
#define FF_PREF_FIRE_MODE "ff_fire_mode"

#define FF_MODE_TEXT_OFF "off"
#define FF_MODE_TEXT_GRACE "grace"
#define FF_MODE_TEXT_HEAT "heat"
#define FF_MODE_TEXT_NULLIFY "nullify"

// Left 4 Dead 2 uses bit 21 for DMG_MELEE (also called DMG_SLOWBURN
// by other Source branches). Chainsaw is also recognized by its weapon class.
#if !defined DMG_MELEE
    #define DMG_MELEE (1 << 21)
#endif

native bool RBSRank_AddPayoutReduction(int client, float amount, bool immediatePunishment);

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
    MarkNativeAsOptional("RBSRank_AddPayoutReduction");
    MarkNativeAsOptional("RBS_TAB_GetPreference");
    MarkNativeAsOptional("L4D_ReviveSurvivor");
    MarkNativeAsOptional("L4D_StopBeingRevived");
    return APLRes_Success;
}

bool g_bApplyingReflection[MAXPLAYERS + 1];
bool g_bBoomed[MAXPLAYERS + 1];
bool g_bPinnedBySpecial[MAXPLAYERS + 1];
int g_iPinnedSpecialUserId[MAXPLAYERS + 1];
float g_fRescueFriendlyFireUntil[MAXPLAYERS + 1];

int g_iFfGraceStageCount[MAXPLAYERS + 1];
int g_iFfGraceHitCount[MAXPLAYERS + 1];
float g_fFfReflectUntil[MAXPLAYERS + 1];

// Shared friendly-fire damage ledger (damage events only).
bool g_bFriendlyFireTableReady;

Database g_hDatabase;
bool g_bDatabaseReady;
char g_sRbsFfLogPath[PLATFORM_MAX_PATH];

Handle g_hIntentLogTimer[MAXPLAYERS + 1];
float g_fIntentLogTotalDamage[MAXPLAYERS + 1];
int g_iIntentLogHitCount[MAXPLAYERS + 1];
int g_iIntentLogVictimCount[MAXPLAYERS + 1];
int g_iIntentLogDamageTypeMask[MAXPLAYERS + 1];
char g_sIntentLogReportedAttacker[MAXPLAYERS + 1][512];
char g_sIntentLogVictims[MAXPLAYERS + 1][512];
char g_sIntentLogSource[MAXPLAYERS + 1][96];
char g_sIntentLogReason[MAXPLAYERS + 1][96];

float g_fFireHeat[MAXPLAYERS + 1];
float g_fFireReactionUntil[MAXPLAYERS + 1];
float g_fFirePendingHeat[MAXPLAYERS + 1];
float g_fFireSampleRate[MAXPLAYERS + 1];
float g_fFireLastExposureAt[MAXPLAYERS + 1];
float g_fFireLastHeatUpdateAt[MAXPLAYERS + 1];
bool g_bFireExposureActive[MAXPLAYERS + 1];
// The most recent fire source owner lets Incap Fire remain reciprocal between callbacks.
int g_iFireOwnerUserId[MAXPLAYERS + 1];
float g_fFireOwnerLastSeenAt[MAXPLAYERS + 1];
// Jump event identifies real jumps, while the ground flag verifies airtime.
int g_iFireJumpTick[MAXPLAYERS + 1];

// Ownership uses connection userids, not character IDs or client slots.
StringMap g_hOwnerIdentity;
StringMap g_hFireEntityOwners;
StringMap g_hReplacementBots;
StringMap g_hPendingIndividual;
StringMap g_hRoundGrace;
int g_iBotOwnerUserId[MAXPLAYERS + 1];
int g_iHumanCondition[MAXPLAYERS + 1]; // 0 standing/unknown, 1 incapacitated, 2 dead
char g_sHumanAuth[MAXPLAYERS + 1][64];
int g_iAllowedFfAttacker[MAXPLAYERS + 1];
int g_iAllowedFfTick[MAXPLAYERS + 1];
bool g_bAllowedFfReflectionActive[MAXPLAYERS + 1];
int g_iAllowedFfGraceStagesBefore[MAXPLAYERS + 1];
bool g_bAllowedFfFinalGraceHit[MAXPLAYERS + 1];
bool g_bPunishmentKick[MAXPLAYERS + 1];
bool g_bRoundActive;
bool g_bMapTransitioning;
int g_iMapTransitionGeneration;
StringMap g_hPendingDisconnectBans;
StringMap g_hAppliedDisconnectBans;
int g_iRecoveryGeneration;
int g_iFullRecoveryEpoch;
Handle g_hFullRecoveryTimer;
int g_iFullRecoveryAttempts;

public void OnPluginStart()
{
    EngineVersion game = GetEngineVersion();
    if (game != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    LoadTranslations("l4d2_rbs_ff.phrases");

    BuildPath(Path_SM, g_sRbsFfLogPath, sizeof(g_sRbsFfLogPath), RBS_FF_LOG_FILE);
    RbsFfLog("Plugin loaded: version=\"%s\" dedicated_tk_log=\"%s\".", PLUGIN_VERSION, RBS_FF_LOG_FILE);

    g_hOwnerIdentity = new StringMap();
    g_hFireEntityOwners = new StringMap();
    g_hReplacementBots = new StringMap();
    g_hPendingIndividual = new StringMap();
    g_hRoundGrace = new StringMap();
    g_hPendingDisconnectBans = new StringMap();
    g_hAppliedDisconnectBans = new StringMap();

    SQL_TConnect(SQL_OnConnect, DATABASE_CONFIG);

    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("player_incapacitated", Event_PlayerIncapacitated, EventHookMode_Post);
    HookEvent("revive_success", Event_ReviveSuccess, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerSpawn, EventHookMode_Post);
    HookEvent("player_team", Event_PlayerTeam, EventHookMode_Post);
    HookEventEx("player_jump", Event_PlayerJump, EventHookMode_Post);
    HookEvent("player_bot_replace", Event_PlayerBotReplace, EventHookMode_Post);
    HookEvent("bot_player_replace", Event_BotPlayerReplace, EventHookMode_Post);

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

    // Start transition protection as soon as a native campaign/chapter vote passes.
    HookEvent("vote_passed", Event_VotePassed, EventHookMode_Post);

    // Reset temporary FF state on map transition; the damage ledger is retained.
    HookEventEx("map_transition", Event_MapChange, EventHookMode_PostNoCopy);
    HookEventEx("finale_win", Event_MapChange, EventHookMode_PostNoCopy);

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
    CancelRecovery("plugin_unload", false);
    ResetIntentDamageLogs();

    delete g_hPendingDisconnectBans;
    delete g_hAppliedDisconnectBans;
    delete g_hFireEntityOwners;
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
    g_bFriendlyFireTableReady = false;
    RbsFfLog("Database connection established: config=\"%s\".", DATABASE_CONFIG);

    char query[2048];
    Format(
        query,
        sizeof(query),
        "CREATE TABLE IF NOT EXISTS `%s` (`id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT, `event_time` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP, `attacker_name` VARCHAR(128) NOT NULL DEFAULT '', `attacker_steamid` VARCHAR(64) NOT NULL, `victim_name` VARCHAR(128) NOT NULL DEFAULT '', `victim_steamid` VARCHAR(64) NOT NULL, `damage_type` VARCHAR(32) NOT NULL, `damage_value` DOUBLE NOT NULL DEFAULT 0, PRIMARY KEY (`id`), INDEX `idx_ff_attacker_type_time` (`attacker_steamid`, `damage_type`, `event_time`), INDEX `idx_ff_victim_time` (`victim_steamid`, `event_time`)) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;",
        FRIENDLY_FIRE_TABLE
    );
    SQL_TQuery(g_hDatabase, SQL_OnFriendlyFireTableReady, query);
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (StrEqual(classname, "inferno", false)
        || StrEqual(classname, "env_fire", false)
        || StrEqual(classname, "fire_cracker_blast", false))
    {
        SDKHook(entity, SDKHook_SpawnPost, OnFireEntitySpawnPost);
    }
}

public void OnFireEntitySpawnPost(int entity)
{
    CaptureFireEntityOwner(entity);

    // Some hazard owners are assigned just after SpawnPost. Recheck next frame.
    RequestFrame(Frame_CaptureFireEntityOwner, EntIndexToEntRef(entity));
}

public void Frame_CaptureFireEntityOwner(any entityRef)
{
    int entity = EntRefToEntIndex(entityRef);
    if (entity != INVALID_ENT_REFERENCE && IsValidEntity(entity))
    {
        CaptureFireEntityOwner(entity);
    }
}

void CaptureFireEntityOwner(int entity)
{
    if (g_hFireEntityOwners == null || entity <= MaxClients || !IsValidEntity(entity))
    {
        return;
    }

    int owner = GetEntityOwnerSurvivor(entity, 0);
    if (owner <= 0 || !IsClientInGame(owner))
    {
        return;
    }

    char key[16];
    IntToString(entity, key, sizeof(key));
    g_hFireEntityOwners.SetValue(key, GetClientUserId(owner));
}

public void OnEntityDestroyed(int entity)
{
    if (g_hFireEntityOwners == null || entity <= MaxClients)
    {
        return;
    }

    char key[16];
    IntToString(entity, key, sizeof(key));
    g_hFireEntityOwners.Remove(key);
}

public void OnMapStart()
{
    g_bMapTransitioning = false;
    if (g_hFireEntityOwners != null)
    {
        g_hFireEntityOwners.Clear();
    }
    for (int client = 1; client <= MaxClients; client++)
    {
        ClearAllowedFfAttribution(client);
        ClearFireHeat(client);
        ClearSurvivorImmunity(client);
    }
}

public void OnMapEnd()
{
    char mapName[PLATFORM_MAX_PATH];
    GetCurrentMap(mapName, sizeof(mapName));
    BeginMapTransition("map_end", "", "");
    RbsFfLog("Map ended: map=\"%s\".", mapName);
}

public void OnClientPutInServer(int client)
{
    g_iBotOwnerUserId[client] = 0;
    g_iHumanCondition[client] = 0;
    g_sHumanAuth[client][0] = '\0';
    InvalidateClientFfAttribution(client);
    g_bPunishmentKick[client] = false;
    SDKHook(client, SDKHook_OnTakeDamage, OnTakeDamage);
    SDKHook(client, SDKHook_OnTakeDamagePost, OnTakeDamagePost);
    g_bApplyingReflection[client] = false;

    ClearFfGraceState(client);
    ClearFireHeat(client);

    g_bBoomed[client] = false;
    ClearPinnedRescueState(client);
    g_fRescueFriendlyFireUntil[client] = 0.0;
    ClearIntentDamageLogBucket(client);
    CacheHumanIdentity(client);
}

public void OnClientDisconnect(int client)
{
    InvalidateClientFfAttribution(client);
    HandleRecoveryDisconnect(client);
    g_iHumanCondition[client] = 0;
    g_sHumanAuth[client][0] = '\0';
    g_bPunishmentKick[client] = false;
    FlushIntentDamageLog(client);
    g_bApplyingReflection[client] = false;
    ClearPinnedVictimsForSpecial(client, "dominator_disconnect");
    ClearFfGraceState(client);
    ClearFireHeat(client);
    g_bBoomed[client] = false;
    ClearPinnedRescueState(client);
    g_fRescueFriendlyFireUntil[client] = 0.0;
    ClearIntentDamageLogBucket(client);
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    CancelRecovery("round_start", true);
    char mapName[PLATFORM_MAX_PATH];
    GetCurrentMap(mapName, sizeof(mapName));
    RbsFfLog("Round started: event=\"%s\" map=\"%s\" state_reset=yes.", name, mapName);

    for (int client = 1; client <= MaxClients; client++)
    {
        ClearFfGraceState(client);
        ClearFireHeat(client);

        g_bBoomed[client] = false;
        ClearPinnedRescueState(client);
        g_fRescueFriendlyFireUntil[client] = 0.0;
    }

    ResetIntentDamageLogs();
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    CancelRecovery("round_end", false);
    char mapName[PLATFORM_MAX_PATH];
    GetCurrentMap(mapName, sizeof(mapName));
    RbsFfLog("Round ended: event=\"%s\" map=\"%s\".", name, mapName);

    for (int client = 1; client <= MaxClients; client++)
    {
        ClearFfGraceState(client);
        ClearFireHeat(client);

        g_bBoomed[client] = false;
        ClearPinnedRescueState(client);
        g_fRescueFriendlyFireUntil[client] = 0.0;
    }

    ResetIntentDamageLogs();
}

public void Event_VotePassed(Event event, const char[] name, bool dontBroadcast)
{
    char details[128], target[128];
    event.GetString("details", details, sizeof(details));
    event.GetString("param1", target, sizeof(target));

    // Ignore kick, difficulty, restart and other unrelated successful votes.
    if (!StrEqual(details, RBS_FF_VOTE_PASSED_MISSION_CHANGE, false)
        && !StrEqual(details, RBS_FF_VOTE_PASSED_CHAPTER_CHANGE, false))
    {
        return;
    }

    BeginMapTransition("vote_passed", details, target);
}

void BeginMapTransition(const char[] source, const char[] voteDetails, const char[] voteTarget)
{
    if (g_bMapTransitioning)
    {
        RbsFfLog("Map transition signal received: source=\"%s\" already_guarded=yes.", source);
        return;
    }

    g_bMapTransitioning = true;
    g_iMapTransitionGeneration++;
    CancelRecovery(source, false);

    // Disconnect reflection bans requested immediately before the transition
    // are transition-sensitive. Clear only those candidates, not unrelated bans.
    ClearPendingDisconnectBans(source);

    // A disconnected player's grace state is cached by SteamID. It must not
    // be restored on the next map after the campaign/chapter has changed.
    g_hRoundGrace.Clear();

    char mapName[PLATFORM_MAX_PATH];
    GetCurrentMap(mapName, sizeof(mapName));

    for (int client = 1; client <= MaxClients; client++)
    {
        ClearFfGraceState(client);
        ClearFireHeat(client);

        g_bBoomed[client] = false;
        ClearPinnedRescueState(client);
        g_fRescueFriendlyFireUntil[client] = 0.0;
    }

    ResetIntentDamageLogs();

    if (voteDetails[0] != '\0')
    {
        RbsFfLog("Map transition protection activated: source=\"%s\" map=\"%s\" vote_details=\"%s\" target=\"%s\" ff_reflection_state_reset=yes disconnect_bans_suppressed=yes.",
            source, mapName, voteDetails, voteTarget);
    }
    else
    {
        RbsFfLog("Map transition protection activated: source=\"%s\" map=\"%s\" ff_reflection_state_reset=yes disconnect_bans_suppressed=yes.",
            source, mapName);
    }
}

public void Event_MapChange(Event event, const char[] name, bool dontBroadcast)
{
    BeginMapTransition(name, "", "");
}

public void Event_PlayerNowIt(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("userid"));

    if (!IsActiveHumanSurvivor(victim))
    {
        return;
    }

    // Bile creates a temporary two-way friendly-fire safe state.
    g_bBoomed[victim] = true;

    char victimDetails[512];
    GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
    RbsFfLog(
        "Boomer bile protection started: victim={%s} outgoing_friendly_fire=no incoming_friendly_fire=no reflected_damage=no punishment=no.",
        victimDetails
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

    if (wasBoomed && IsActiveHumanSurvivor(victim) && IsPlayerAlive(victim))
    {
        g_fRescueFriendlyFireUntil[victim] = GetGameTime() + RESCUE_FF_GRACE_SECONDS;
        char victimDetails[512];
        GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
        RbsFfLog("Boomer bile ended; post-bile friendly-fire immunity started: victim={%s} duration=%.1f.",
            victimDetails, RESCUE_FF_GRACE_SECONDS);
    }
}

public void Event_DominationStarted(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("victim"));
    int attacker = GetClientOfUserId(event.GetInt("userid"));

    if (!IsActiveHumanSurvivor(victim) || !IsPlayerAlive(victim))
    {
        return;
    }

    // Event-backed state closes short gaps where the domination native/sendprops
    // can momentarily report no attacker, especially during Charger carry,
    // impact and pummel transitions. Rescue crossfire must never enter the
    // normal friendly-fire reflection or punishment path.

    g_bPinnedBySpecial[victim] = true;
    g_iPinnedSpecialUserId[victim] = (attacker > 0) ? GetClientUserId(attacker) : event.GetInt("userid");

    char victimDetails[512];
    char attackerDetails[512];
    GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
    GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));

    RbsFfLog(
        "Special Infected domination tracked: victim={%s} dominator={%s} start_event=\"%s\" rescue_crossfire_policy=\"block_without_reflection_or_punishment\".",
        victimDetails,
        attackerDetails,
        name
    );
}

public void Event_DominationEnded(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("victim"));

    if (!IsActiveHumanSurvivor(victim) || !IsPlayerAlive(victim))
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
        "Post-rescue friendly-fire immunity started: victim={%s} release_event=\"%s\" duration=%.1f immunity_scope=\"two_way_human_survivor_ff\" direct_damage=no reflected_damage=no.",
        victimDetails,
        name,
        RESCUE_FF_GRACE_SECONDS
    );
}

// Death: record human ownership state, detect a confirmed FF kill while reflecting, and clear immunity.
public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("userid"));
    if (victim <= 0 || victim > MaxClients)
    {
        return;
    }

    if (IsActiveHumanSurvivor(victim))
    {
        g_iHumanCondition[victim] = 2;
        CacheHumanIdentity(victim);
        bool reflectionActiveBeforeDamage = false;
        int perpetrator = GetConfirmedFfAttacker(event, victim, true);
        if (perpetrator > 0)
        {
            reflectionActiveBeforeDamage = g_bAllowedFfReflectionActive[victim];
            bool punish = g_bRoundActive && reflectionActiveBeforeDamage && !g_bPunishmentKick[perpetrator];
            char attackerDetails[512], victimDetails[512];
            GetClientAuditDetails(perpetrator, attackerDetails, sizeof(attackerDetails));
            GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
            RbsFfLog("Human FF death: attacker={%s} victim={%s} reflection_active_before=%s stages_before=%d reflection_active_after=%s stages_after=%d final_grace_hit=%s punishment_requested=%s round_active=%s duplicate_punishment=%s.",
                attackerDetails, victimDetails, BOOL_TEXT(reflectionActiveBeforeDamage), g_iAllowedFfGraceStagesBefore[victim],
                BOOL_TEXT(IsReflectionActive(perpetrator)), g_iFfGraceStageCount[perpetrator],
                BOOL_TEXT(g_bAllowedFfFinalGraceHit[victim]), BOOL_TEXT(punish), BOOL_TEXT(g_bRoundActive),
                BOOL_TEXT(g_bPunishmentKick[perpetrator]));
        }
        else if (g_iAllowedFfAttacker[victim] != 0)
        {
            RbsFfLog("Human FF death attribution rejected: victim_userid=%d recorded_attacker_userid=%d event_attacker_userid=%d recorded_tick=%d current_tick=%d punishment_requested=no.",
                GetClientUserId(victim), g_iAllowedFfAttacker[victim], event.GetInt("attacker"), g_iAllowedFfTick[victim], GetGameTickCount());
        }

        // Consume the incident before any kick/recovery side effects.
        InvalidateClientFfAttribution(victim);
        if (g_bRoundActive && perpetrator > 0 && reflectionActiveBeforeDamage)
        {
            PunishHumanFfKill(perpetrator, victim, reflectionActiveBeforeDamage);
        }
    }
    else
    {
        InvalidateClientFfAttribution(victim);
    }

    g_bBoomed[victim] = false;
    ClearPinnedRescueState(victim);
    g_fRescueFriendlyFireUntil[victim] = 0.0;
    ClearPinnedVictimsForSpecial(victim, "dominator_death");
    ClearFireHeat(victim);
}

public Action OnTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype, int &weapon, float damageForce[3], float damagePosition[3])
{
    if (victim > 0 && victim <= MaxClients)
    {
        // Never carry attribution across a separate damage callback.
        ClearAllowedFfAttribution(victim);
    }
    if (damage <= 0.0 || !IsSurvivor(victim) || !IsPlayerAlive(victim)
        || g_bApplyingReflection[victim])
    {
        return Plugin_Continue;
    }

    // Spitter acid is neither fire nor friendly fire.
    if (IsAcidSource(inflictor) || IsAcidSource(attacker))
    {
        return Plugin_Continue;
    }

    FfDamageCategory category = ClassifyFriendlyFireDamage(attacker, inflictor, weapon, damagetype);

    // Survivor bots have a strict friendly-fire rule independent of member
    // preferences: only direct DMG_BULLET hits with the Survivor attacker
    // actually aiming at the bot are allowed. Melee and all other Survivor-
    // caused damage are blocked. Fire and Explosive damage are always blocked
    // against bots, even when their original owner cannot be resolved.
    if (IsBotSurvivor(victim))
    {
        if (category == FfDamage_Fire || category == FfDamage_Explosive)
        {
            char botVictimDetails[512];
            char botDamageSource[96];
            GetClientAuditDetails(victim, botVictimDetails, sizeof(botVictimDetails));
            GetDamageSourceName(attacker, inflictor, weapon, botDamageSource, sizeof(botDamageSource));

            RbsFfLog(
                "Survivor bot damage blocked: category=%d victim={%s} attacker_entity=%d inflictor=%d damage=%.1f damage_type=%d source=\"%s\" reason=\"bot_fire_or_explosive_immunity\".",
                view_as<int>(category),
                botVictimDetails,
                attacker,
                inflictor,
                damage,
                damagetype,
                botDamageSource
            );

            damage = 0.0;
            return Plugin_Handled;
        }

        int botResponsibleAttacker = ResolveSurvivorAttacker(attacker, inflictor, weapon);
        if (botResponsibleAttacker > 0 && IsSurvivor(botResponsibleAttacker))
        {
            bool directBullet = (category == FfDamage_Bullet
                && (damagetype & DMG_BULLET) != 0
                && (damagetype & DMG_BUCKSHOT) == 0);
            bool attackerHasLos = directBullet
                && IsAttackerDirectlyLookingAtVictim(botResponsibleAttacker, victim);

            char botAttackerDetails[512];
            char botVictimDetails[512];
            char botDamageSource[96];
            GetClientAuditDetails(botResponsibleAttacker, botAttackerDetails, sizeof(botAttackerDetails));
            GetClientAuditDetails(victim, botVictimDetails, sizeof(botVictimDetails));
            GetDamageSourceName(botResponsibleAttacker, inflictor, weapon, botDamageSource, sizeof(botDamageSource));

            if (attackerHasLos)
            {
                RbsFfLog(
                    "Survivor bot damage allowed: category=bullet attacker={%s} victim={%s} damage=%.1f damage_type=%d source=\"%s\" los=yes reason=\"direct_bullet_with_los\".",
                    botAttackerDetails,
                    botVictimDetails,
                    damage,
                    damagetype,
                    botDamageSource
                );
                return Plugin_Continue;
            }

            RbsFfLog(
                "Survivor bot damage blocked: category=%d attacker={%s} victim={%s} damage=%.1f damage_type=%d source=\"%s\" los=no reason=\"only_direct_bullet_with_los_allowed\".",
                view_as<int>(category),
                botAttackerDetails,
                botVictimDetails,
                damage,
                damagetype,
                botDamageSource
            );

            damage = 0.0;
            return Plugin_Handled;
        }

        // An unowned/non-Survivor event is not classified as friendly fire.
        // Preserve normal infected damage. If a Bullet event has no resolvable
        // Survivor attacker, it cannot satisfy the required attacker LOS.
        if (category == FfDamage_Bullet && IsBulletDamage(damagetype))
        {
            RbsFfLog(
                "Survivor bot damage blocked: category=bullet attacker_entity=%d victim_userid=%d damage=%.1f damage_type=%d reason=\"bullet_attacker_unresolved_no_los_proof\".",
                attacker,
                GetClientUserId(victim),
                damage,
                damagetype
            );
            damage = 0.0;
            return Plugin_Handled;
        }
    }

    if (category == FfDamage_None)
    {
        return Plugin_Continue;
    }

    // Fire is resolved separately because Heat is a victim exposure mechanic.
    // The responsible Survivor is recovered from the engine attacker or source owner.
    if (category == FfDamage_Fire)
    {
        if (IsFakeClient(victim))
        {
            damage = 0.0;
            return Plugin_Handled;
        }

        int fireAttacker = ResolveSurvivorAttacker(attacker, inflictor, weapon);
        float fireOwnerNow = GetGameTime();
        if (fireAttacker > 0 && IsClientInGame(fireAttacker))
        {
            g_iFireOwnerUserId[victim] = GetClientUserId(fireAttacker);
            g_fFireOwnerLastSeenAt[victim] = fireOwnerNow;
        }
        else if (g_iFireOwnerUserId[victim] != 0
            && fireOwnerNow - g_fFireOwnerLastSeenAt[victim] <= FIRE_HEAT_EXPOSURE_GAP)
        {
            // Some entityflame ticks no longer expose the original inferno owner.
            // Keep the most recent owner only while the same fire exposure continues.
            fireAttacker = GetClientOfUserId(g_iFireOwnerUserId[victim]);
            if (fireAttacker <= 0 || !IsSurvivor(fireAttacker))
            {
                g_iFireOwnerUserId[victim] = 0;
                g_fFireOwnerLastSeenAt[victim] = 0.0;
                fireAttacker = 0;
            }
            else
            {
                g_fFireOwnerLastSeenAt[victim] = fireOwnerNow;
            }
        }
        else
        {
            g_iFireOwnerUserId[victim] = 0;
            g_fFireOwnerLastSeenAt[victim] = 0.0;
            fireAttacker = 0;
        }

        bool allowIncapFire = IsIncapFireAllowed(fireAttacker, victim);
        if (!allowIncapFire)
        {
            damage = 0.0;
            return Plugin_Handled;
        }

        FfPolicyMode fireMode = ResolveFriendlyFireMode(fireAttacker, victim, FfDamage_Fire);
        if (fireMode == FfMode_Nullify)
        {
            damage = 0.0;
            return Plugin_Handled;
        }
        if (fireMode == FfMode_Heat)
        {
            return HandleFireHeat(victim, fireAttacker, damage, allowIncapFire);
        }

        // OFF is vanilla: do not apply the Heat system or FF reflection.
        return Plugin_Continue;
    }

    int responsibleAttacker = ResolveSurvivorAttacker(attacker, inflictor, weapon);
    if (!IsActiveHumanSurvivor(responsibleAttacker)
        || !IsActiveHumanSurvivor(victim))
    {
        return Plugin_Continue;
    }

    // Self-inflicted Survivor damage is resolved by the same member policy:
    // the player is both attacker and victim, so their selected mode applies
    // to both sides. In particular, Explosive: NULLIFY blocks self-Grenade
    // Launcher damage. Grace retains its LOS rule; OFF remains vanilla.

    // Human bile and domination/rescue immunity overrides all FF relationships.
    {
        bool attackerBoomed = g_bBoomed[responsibleAttacker];
        bool victimBoomed = g_bBoomed[victim];

        char attackerRescueProtection[32];
        char victimRescueProtection[32];
        strcopy(attackerRescueProtection, sizeof(attackerRescueProtection), "none");
        strcopy(victimRescueProtection, sizeof(victimRescueProtection), "none");

        bool attackerRescueProtected = GetRescueFriendlyFireProtection(
            responsibleAttacker,
            attackerRescueProtection,
            sizeof(attackerRescueProtection)
        );
        bool victimRescueProtected = GetRescueFriendlyFireProtection(
            victim,
            victimRescueProtection,
            sizeof(victimRescueProtection)
        );

        if (attackerBoomed || victimBoomed || attackerRescueProtected || victimRescueProtected)
        {
            char attackerDetails[512];
            char victimDetails[512];
            char damageSource[96];
            GetClientAuditDetails(responsibleAttacker, attackerDetails, sizeof(attackerDetails));
            GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
            GetDamageSourceName(responsibleAttacker, inflictor, weapon, damageSource, sizeof(damageSource));

            RbsFfLog(
                "Universal FF immunity blocked damage: category=%d attacker={%s} victim={%s} attacker_boomed=%s victim_boomed=%s attacker_rescue=%s attacker_rescue_reason=\"%s\" victim_rescue=%s victim_rescue_reason=\"%s\" damage=%.1f damage_type=%d source=\"%s\" original_damage_blocked=yes reflected_damage=no rank_reduction=no.",
                view_as<int>(category),
                attackerDetails,
                victimDetails,
                BOOL_TEXT(attackerBoomed),
                BOOL_TEXT(victimBoomed),
                BOOL_TEXT(attackerRescueProtected),
                attackerRescueProtection,
                BOOL_TEXT(victimRescueProtected),
                victimRescueProtection,
                damage,
                damagetype,
                damageSource
            );

            damage = 0.0;
            return Plugin_Handled;
        }
    }

    return HandleDirectFriendlyFire(
        victim,
        responsibleAttacker,
        inflictor,
        weapon,
        damage,
        damagetype,
        damageForce,
        damagePosition,
        category
    );
}

Action HandleDirectFriendlyFire(
    int victim,
    int attacker,
    int inflictor,
    int weapon,
    float &damage,
    int damagetype,
    float damageForce[3],
    float damagePosition[3],
    FfDamageCategory category)
{
    bool attackerIsMember = RBSPData_IsMember(attacker);
    bool victimIsMember = RBSPData_IsMember(victim);

    // This member preference is an explicit override for one relationship:
    // non-member attacker -> member victim. It excludes Explosive and Fire.
    if ((category == FfDamage_Bullet || category == FfDamage_Melee)
        && !attackerIsMember
        && victimIsMember
        && IsMemberFfPreferenceEnabled(victim, FF_PREF_REFLECT_NON_MEMBER))
    {
        ReverseDamageToAttacker(attacker, inflictor, damage, damagetype, weapon, damageForce, damagePosition);
        damage = 0.0;
        return Plugin_Handled;
    }

    FfPolicyMode mode = ResolveFriendlyFireMode(attacker, victim, category);
    if (mode == FfMode_Nullify)
    {
        damage = 0.0;
        return Plugin_Handled;
    }

    // OFF means true vanilla damage: no LOS gate, Grace counter or reflection.
    if (mode == FfMode_Off)
    {
        char damageType[32];
        GetFriendlyFireDamageType(attacker, inflictor, weapon, damagetype, damageType, sizeof(damageType));
        RecordFriendlyFireEvent(attacker, victim, damageType, damage);
        return Plugin_Continue;
    }

    // Grace is the existing LOS-based mechanism. A hit that does not qualify
    // by LOS is blocked and does not consume one of the Grace hits.
    if (!IsAttackerDirectlyLookingAtVictim(attacker, victim))
    {
        return BlockUnintentionalSurvivorDamage(
            victim,
            attacker,
            inflictor,
            weapon,
            damage,
            damagetype,
            "human_survivor_not_aiming_at_victim"
        );
    }

    // Grace counters and reflection windows remain per attacker and are shared
    // by whichever damage categories resolve to Grace.
    bool reflectionActiveBeforeDamage = !g_bMapTransitioning && IsReflectionActive(attacker);
    int graceStagesBeforeDamage = g_bMapTransitioning ? 0 : g_iFfGraceStageCount[attacker];
    bool reflect = reflectionActiveBeforeDamage;

    if (!reflect && !g_bMapTransitioning)
    {
        ConsumeGraceHit(attacker);
    }

    if (reflect)
    {
        if (reflectionActiveBeforeDamage && !IsGraceExhausted(attacker))
        {
            g_fFfReflectUntil[attacker] = GetGameTime() + FF_GRACE_REFLECT_SECONDS;
        }

        // Preserve the existing Rank rule: only member Bullet/Melee hits
        // request the ordinary reflected-hit payout reduction.
        if (attackerIsMember && (category == FfDamage_Bullet || category == FfDamage_Melee))
        {
            ApplyRankPayoutReduction(attacker, FF_DAMAGE_PAYOUT_REDUCTION, false, "member_reflected_hit");
        }

        ReverseDamageToAttacker(attacker, inflictor, damage, damagetype, weapon, damageForce, damagePosition);
        damage = 0.0;
        return Plugin_Handled;
    }

    RecordAllowedFriendlyFireDamage(
        victim,
        attacker,
        inflictor,
        weapon,
        damage,
        damagetype,
        category,
        reflectionActiveBeforeDamage,
        graceStagesBeforeDamage
    );
    return Plugin_Continue;
}

public void OnTakeDamagePost(int victim, int attacker, int inflictor, float damage, int damagetype)
{
    // Incap/death events emitted during damage processing consume the pre-hit
    // snapshot. Do not leave it available to a later, unrelated event.
    ClearAllowedFfAttribution(victim);
}

Action HandleFireHeat(int victim, int fireAttacker, float &damage, bool allowIncapFire)
{
    if (fireAttacker > 0 && IsClientInGame(fireAttacker))
    {
        g_iFireOwnerUserId[victim] = GetClientUserId(fireAttacker);
        g_fFireOwnerLastSeenAt[victim] = GetGameTime();
    }

    float now = GetGameTime();
    UpdateFireHeat(victim, now, allowIncapFire);

    if (!g_bFireExposureActive[victim])
    {
        g_bFireExposureActive[victim] = true;
        // Only a fully cooled, genuinely ended exposure may start a reaction.
        // A short exposure ending during reaction cannot immediately rearm it.
        if (g_fFireHeat[victim] <= 0.0 && g_fFireReactionUntil[victim] <= 0.0)
        {
            g_fFireReactionUntil[victim] = now + FIRE_HEAT_REACTION_TIME;
        }
    }

    // Commit only elapsed time confirmed by another fire callback. Overlapping
    // fires and multiple callbacks in one tick cannot charge the same interval.
    g_fFireHeat[victim] += g_fFirePendingHeat[victim];
    if (g_fFireHeat[victim] > FIRE_HEAT_THRESHOLD)
    {
        g_fFireHeat[victim] = FIRE_HEAT_THRESHOLD;
    }
    g_fFirePendingHeat[victim] = 0.0;
    g_fFireLastExposureAt[victim] = now;
    g_fFireLastHeatUpdateAt[victim] = now;
    g_fFireSampleRate[victim] = GetFireHeatRate(victim, allowIncapFire) * (1.0 - FIRE_HEAT_GLOBAL_REDUCTION);

    // Incap/ledge fire is blocked before this handler when an incapacitated
    // participant selected Incap Fire: NULLIFY. OFF preserves vanilla behaviour.
    // When not nullified, a downed Survivor absorbs heat at the standing rate.
    bool victimIncapacitated = GetSurvivorCondition(victim) == 1;
    if ((!victimIncapacitated || allowIncapFire) && g_fFireHeat[victim] >= FIRE_HEAT_THRESHOLD)
    {
        return Plugin_Continue;
    }

    damage = 0.0;
    return Plugin_Handled;
}

float GetFireHeatRate(int client, bool allowIncapFire)
{
    if (!allowIncapFire)
    {
        return 0.0;
    }

    if (GetSurvivorCondition(client) == 1)
    {
        return FIRE_HEAT_STANDING;
    }

    if (g_iFireJumpTick[client] > 0 && !(GetEntityFlags(client) & FL_ONGROUND)
        && GetEntityMoveType(client) == MOVETYPE_WALK)
    {
        return FIRE_HEAT_JUMPING;
    }

    float velocity[3];
    GetEntPropVector(client, Prop_Data, "m_vecVelocity", velocity);
    float speed = SquareRoot(velocity[0] * velocity[0] + velocity[1] * velocity[1]);
    static const float speeds[] = {FIRE_SPEED_STANDING, FIRE_SPEED_CROUCHING, FIRE_SPEED_WALKING,
        FIRE_SPEED_LIMPING, FIRE_SPEED_RUNNING, FIRE_SPEED_ADRENALINE};
    static const float rates[] = {FIRE_HEAT_STANDING, FIRE_HEAT_CROUCHING, FIRE_HEAT_WALKING,
        FIRE_HEAT_LIMPING, FIRE_HEAT_RUNNING, FIRE_HEAT_ADRENALINE};

    for (int i = 1; i < sizeof(speeds); i++)
    {
        if (speed <= speeds[i])
        {
            float fraction = (speed - speeds[i - 1]) / (speeds[i] - speeds[i - 1]);
            return rates[i - 1] + (rates[i] - rates[i - 1]) * fraction;
        }
    }
    return FIRE_HEAT_ADRENALINE;
}

void UpdateFireHeat(int client, float now, bool allowIncapFire)
{
    if (g_bFireExposureActive[client])
    {
        if (now - g_fFireLastExposureAt[client] <= FIRE_HEAT_EXPOSURE_GAP)
        {
            float start = g_fFireLastHeatUpdateAt[client];
            if (start < g_fFireReactionUntil[client])
            {
                start = g_fFireReactionUntil[client];
            }
            if (now > start)
            {
                g_fFirePendingHeat[client] += g_fFireSampleRate[client] * (now - start);
            }
            g_fFireLastHeatUpdateAt[client] = now;
            g_fFireSampleRate[client] = GetFireHeatRate(client, allowIncapFire) * (1.0 - FIRE_HEAT_GLOBAL_REDUCTION);
            return;
        }

        // The gap expired without confirmation. Discard speculative heat and
        // cool from the last actual callback, not the debounce boundary.
        g_bFireExposureActive[client] = false;
        g_iFireOwnerUserId[client] = 0;
        g_fFireOwnerLastSeenAt[client] = 0.0;
        g_fFirePendingHeat[client] = 0.0;
        g_fFireSampleRate[client] = 0.0;
        g_fFireLastHeatUpdateAt[client] = g_fFireLastExposureAt[client];
    }

    float elapsed = now - g_fFireLastHeatUpdateAt[client];
    if (elapsed > 0.0 && g_fFireHeat[client] > 0.0)
    {
        g_fFireHeat[client] -= FIRE_HEAT_COOL_RATE * elapsed;
        if (g_fFireHeat[client] < 0.0)
        {
            g_fFireHeat[client] = 0.0;
        }
    }
    g_fFireLastHeatUpdateAt[client] = now;

    // If exposure ended inside the free reaction period, require a quiet gap
    // beyond its original deadline before offering a new full second.
    if (g_fFireHeat[client] <= 0.0 && (g_fFireLastExposureAt[client] >= g_fFireReactionUntil[client]
        || now >= g_fFireReactionUntil[client] + FIRE_HEAT_EXPOSURE_GAP))
    {
        g_fFireReactionUntil[client] = 0.0;
    }
}

public void OnGameFrame()
{
    float now = GetGameTime();
    int tick = GetGameTickCount();
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsActiveHumanSurvivor(client) || !IsPlayerAlive(client))
        {
            continue;
        }
        if (g_iFireJumpTick[client] > 0 && tick > g_iFireJumpTick[client] + 1
            && ((GetEntityFlags(client) & FL_ONGROUND) || GetSurvivorCondition(client) != 0))
        {
            g_iFireJumpTick[client] = 0;
        }
        if (g_iFireOwnerUserId[client] != 0
            && now - g_fFireOwnerLastSeenAt[client] > FIRE_HEAT_EXPOSURE_GAP)
        {
            g_iFireOwnerUserId[client] = 0;
            g_fFireOwnerLastSeenAt[client] = 0.0;
        }
        if (g_bFireExposureActive[client] || g_fFireHeat[client] > 0.0)
        {
            UpdateFireHeat(client, now, GetActiveFireIncapPermission(client));
        }
    }
}

public void Event_PlayerJump(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (IsActiveHumanSurvivor(client) && GetSurvivorCondition(client) == 0)
    {
        g_iFireJumpTick[client] = GetGameTickCount();
    }
}

public void Event_PlayerTeam(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (event.GetInt("oldteam") != event.GetInt("team"))
    {
        InvalidateClientFfAttribution(client);
        ClearFireHeat(client);
        ClearSurvivorImmunity(client);
    }
}

void ClearFireHeat(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }
    g_fFireHeat[client] = 0.0;
    g_fFireReactionUntil[client] = 0.0;
    g_fFirePendingHeat[client] = 0.0;
    g_fFireSampleRate[client] = 0.0;
    g_fFireLastExposureAt[client] = 0.0;
    g_fFireLastHeatUpdateAt[client] = 0.0;
    g_bFireExposureActive[client] = false;
    g_iFireOwnerUserId[client] = 0;
    g_fFireOwnerLastSeenAt[client] = 0.0;
    g_iFireJumpTick[client] = 0;
}

void ApplyRankPayoutReduction(int attacker, float amount, bool immediatePunishment, const char[] reason)
{
    int rankClient = attacker;

    // Rank exists only for active human group members.
    if (!IsActiveHumanSurvivor(rankClient) || !RBSPData_IsMember(rankClient) || amount <= 0.0)
    {
        return;
    }

    if (GetFeatureStatus(FeatureType_Native, "RBSRank_AddPayoutReduction") != FeatureStatus_Available)
    {
        char attackerDetails[512];
        char rankDetails[512];
        GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
        GetClientAuditDetails(rankClient, rankDetails, sizeof(rankDetails));
        RbsFfLog(
            "Rank payout reduction skipped: attacker_body={%s} member_identity={%s} amount=%.3f immediate=%s reason=\"%s\" native_available=no.",
            attackerDetails,
            rankDetails,
            amount,
            BOOL_TEXT(immediatePunishment),
            reason
        );
        return;
    }

    bool accepted = RBSRank_AddPayoutReduction(rankClient, amount, immediatePunishment);

    char attackerDetails[512];
    char rankDetails[512];
    GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
    GetClientAuditDetails(rankClient, rankDetails, sizeof(rankDetails));
    RbsFfLog(
        "Rank payout reduction requested: attacker_body={%s} member_identity={%s} amount=%.3f immediate=%s reason=\"%s\" native_accepted=%s.",
        attackerDetails,
        rankDetails,
        amount,
        BOOL_TEXT(immediatePunishment),
        reason,
        BOOL_TEXT(accepted)
    );
}

public void SQL_OnFriendlyFireTableReady(Handle owner, Handle hndl, const char[] error, any data)
{
    if (hndl == null)
    {
        LogError("[RBS FF] Friendly-fire ledger table creation failed: %s", error);
        RbsFfLog(
            "Friendly-fire ledger table creation failed: table=\"%s\" error=\"%s\".",
            FRIENDLY_FIRE_TABLE,
            error
        );
        g_bFriendlyFireTableReady = false;
        return;
    }

    g_bFriendlyFireTableReady = true;
    RbsFfLog("Friendly-fire damage ledger ready: table=\"%s\".", FRIENDLY_FIRE_TABLE);
}

public void SQL_OnFriendlyFireWriteComplete(Handle owner, Handle hndl, const char[] error, any data)
{
    if (hndl == null)
    {
        LogError("[RBS FF] Friendly-fire ledger write failed: %s", error);
        RbsFfLog("Friendly-fire ledger write failed: error=\"%s\".", error);
    }
}

void RecordFriendlyFireEvent(int attacker, int victim, const char[] damageType, float damageValue)
{
    if (!IsActiveHumanSurvivor(attacker)
        || !IsActiveHumanSurvivor(victim)
        || attacker == victim)
    {
        return;
    }

    char attackerSteamId[64];
    char victimSteamId[64];
    if (!GetClientAuthId(attacker, AuthId_Steam2, attackerSteamId, sizeof(attackerSteamId), true)
        || !GetClientAuthId(victim, AuthId_Steam2, victimSteamId, sizeof(victimSteamId), true)
        || attackerSteamId[0] == '\0'
        || victimSteamId[0] == '\0')
    {
        return;
    }

    if (!g_bDatabaseReady || g_hDatabase == null || !g_bFriendlyFireTableReady)
    {
        RbsFfLog(
            "Friendly-fire ledger event skipped: attacker_steamid=\"%s\" victim_steamid=\"%s\" damage_type=\"%s\" damage=%.2f reason=\"database_not_ready\".",
            attackerSteamId,
            victimSteamId,
            damageType,
            damageValue
        );
        return;
    }

    char attackerName[MAX_NAME_LENGTH];
    char victimName[MAX_NAME_LENGTH];
    char escapedAttackerName[MAX_NAME_LENGTH * 2 + 1];
    char escapedVictimName[MAX_NAME_LENGTH * 2 + 1];
    char escapedAttackerSteamId[128];
    char escapedVictimSteamId[128];
    char escapedDamageType[96];
    char query[1536];

    GetClientName(attacker, attackerName, sizeof(attackerName));
    GetClientName(victim, victimName, sizeof(victimName));

    SQL_EscapeString(g_hDatabase, attackerName, escapedAttackerName, sizeof(escapedAttackerName));
    SQL_EscapeString(g_hDatabase, victimName, escapedVictimName, sizeof(escapedVictimName));
    SQL_EscapeString(g_hDatabase, attackerSteamId, escapedAttackerSteamId, sizeof(escapedAttackerSteamId));
    SQL_EscapeString(g_hDatabase, victimSteamId, escapedVictimSteamId, sizeof(escapedVictimSteamId));
    SQL_EscapeString(g_hDatabase, damageType, escapedDamageType, sizeof(escapedDamageType));

    Format(
        query,
        sizeof(query),
        "INSERT INTO `%s` (`event_time`, `attacker_name`, `attacker_steamid`, `victim_name`, `victim_steamid`, `damage_type`, `damage_value`) VALUES (CURRENT_TIMESTAMP, '%s', '%s', '%s', '%s', '%s', %.2f);",
        FRIENDLY_FIRE_TABLE,
        escapedAttackerName,
        escapedAttackerSteamId,
        escapedVictimName,
        escapedVictimSteamId,
        escapedDamageType,
        damageValue
    );
    SQL_TQuery(g_hDatabase, SQL_OnFriendlyFireWriteComplete, query);
}

void RecordAllowedFriendlyFireDamage(int victim, int attacker, int inflictor, int weapon, float damage, int damagetype,
    FfDamageCategory category, bool reflectionActiveBeforeDamage, int graceStagesBeforeDamage)
{
    if (damage <= 0.0
        || (category != FfDamage_Bullet && category != FfDamage_Melee && category != FfDamage_Explosive)
        || !IsActiveHumanSurvivor(attacker)
        || !IsActiveHumanSurvivor(victim)
        || attacker == victim)
    {
        return;
    }

    g_iAllowedFfAttacker[victim] = GetClientUserId(attacker);
    g_iAllowedFfTick[victim] = GetGameTickCount();
    g_bAllowedFfReflectionActive[victim] = reflectionActiveBeforeDamage;
    g_iAllowedFfGraceStagesBefore[victim] = graceStagesBeforeDamage;
    g_bAllowedFfFinalGraceHit[victim] = graceStagesBeforeDamage < FF_GRACE_STAGE_LIMIT && IsGraceExhausted(attacker);

    char damageType[32];
    GetFriendlyFireDamageType(attacker, inflictor, weapon, damagetype, damageType, sizeof(damageType));
    RecordFriendlyFireEvent(attacker, victim, damageType, damage);
}

void GetFriendlyFireDamageType(int attacker, int inflictor, int weapon, int damagetype, char[] buffer, int maxlen)
{
    FfDamageCategory category = ClassifyFriendlyFireDamage(attacker, inflictor, weapon, damagetype);
    switch (category)
    {
        case FfDamage_Bullet:
        {
            strcopy(buffer, maxlen, "bullet");
        }
        case FfDamage_Melee:
        {
            strcopy(buffer, maxlen, "melee");
        }
        case FfDamage_Explosive:
        {
            strcopy(buffer, maxlen, "explosive");
        }
        case FfDamage_Fire:
        {
            strcopy(buffer, maxlen, "fire");
        }
        default:
        {
            strcopy(buffer, maxlen, "other");
        }
    }
}

void ClearFfGraceState(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_iFfGraceStageCount[client] = 0;
    g_iFfGraceHitCount[client] = 0;
    g_fFfReflectUntil[client] = 0.0;
}

void ConsumeGraceHit(int attacker)
{
    // Only permitted bullet/melee hits outside a grace reflection window
    // advance grace. The final hit of a stage is still permitted.
    g_iFfGraceHitCount[attacker]++;

    if (g_iFfGraceHitCount[attacker] >= FF_GRACE_HITS)
    {
        g_iFfGraceHitCount[attacker] = 0;
        g_iFfGraceStageCount[attacker]++;
        if (IsGraceExhausted(attacker))
        {
            g_fFfReflectUntil[attacker] = 0.0;
            RbsFfLog("Human FF grace exhausted: attacker_userid=%d stages=%d permanent_reflection=yes.", GetClientUserId(attacker), FF_GRACE_STAGE_LIMIT);
        }
        else
        {
            g_fFfReflectUntil[attacker] = GetGameTime() + FF_GRACE_REFLECT_SECONDS;
        }
    }
}

void ReverseDamageToAttacker(int attacker, int inflictor, float damage, int damagetype, int weapon, float damageForce[3], float damagePosition[3])
{
    if (damage <= 0.0 || !IsSurvivor(attacker))
    {
        return;
    }

    int safeInflictor = GetSafeInflictor(attacker, inflictor);
    int safeWeapon = GetSafeWeapon(weapon);

    // SDKHooks_TakeDamage may bypass ordinary damage hooks.
    ClearAllowedFfAttribution(attacker);
    g_bApplyingReflection[attacker] = true;
    SDKHooks_TakeDamage(attacker, safeInflictor, attacker, damage, damagetype, safeWeapon, damageForce, damagePosition);
    g_bApplyingReflection[attacker] = false;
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

bool IsMeleeDamage(int attacker, int inflictor, int weapon, int damagetype)
{
    if ((damagetype & (DMG_MELEE | DMG_SLASH | DMG_CLUB)) != 0)
    {
        return true;
    }

    if (damagetype == DMG_GENERIC
        && (IsMeleeWeaponEntity(inflictor) || IsMeleeWeaponEntity(weapon)
            || IsMeleeWeaponEntity(GetActiveWeapon(attacker))))
    {
        return true;
    }

    return false;
}

FfDamageCategory ClassifyFriendlyFireDamage(int attacker, int inflictor, int weapon, int damagetype)
{
    // Blast takes precedence over Bullet so explosive ammunition is classified
    // as Explosive even when the engine combines bullet and blast flags.
    if (IsExplosiveDamage(attacker, inflictor, weapon, damagetype))
    {
        return FfDamage_Explosive;
    }

    // Incendiary direct hits stay Bullet/Melee; their later burn ticks are Fire.
    if (IsFireIncident(attacker, inflictor, damagetype))
    {
        return FfDamage_Fire;
    }

    if (IsBulletDamage(damagetype))
    {
        return FfDamage_Bullet;
    }

    if (IsMeleeDamage(attacker, inflictor, weapon, damagetype))
    {
        return FfDamage_Melee;
    }

    return FfDamage_None;
}

bool IsMeleeWeaponEntity(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }

    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, "weapon_melee", false)
        || StrEqual(classname, "weapon_chainsaw", false);
}

int GetActiveWeapon(int client)
{
    if (!IsSurvivor(client) || !HasEntProp(client, Prop_Send, "m_hActiveWeapon"))
    {
        return -1;
    }

    return GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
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
            strcopy(steamId, sizeof(steamId), "UNKNOWN");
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

void ClearSurvivorImmunity(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }
    g_bBoomed[client] = false;
    ClearPinnedRescueState(client);
    g_fRescueFriendlyFireUntil[client] = 0.0;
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
    if (dominator <= 0)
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
    g_sIntentLogReportedAttacker[bucket][0] = '\0';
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
        "Unintentional Survivor damage blocked (grouped): attacker={%s} victims=\"%s\" victim_count=%d hits=%d total_damage=%.1f damage_type_mask=%d source=\"%s\" reason=\"%s\" exact_aim_required=yes infected_damage_unchanged=yes original_damage_blocked=yes reflected_damage=no punishment=no debounce=%.1f.",
        g_sIntentLogReportedAttacker[bucket],
        g_sIntentLogVictims[bucket],
        g_iIntentLogVictimCount[bucket],
        g_iIntentLogHitCount[bucket],
        g_fIntentLogTotalDamage[bucket],
        g_iIntentLogDamageTypeMask[bucket],
        g_sIntentLogSource[bucket],
        g_sIntentLogReason[bucket],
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
    const char[] reason)
{
    int bucket = reportedAttacker;
    if (bucket <= 0 || bucket > MaxClients)
    {
        return;
    }

    char reportedAttackerDetails[512];
    char damageSource[96];
    GetClientAuditDetails(reportedAttacker, reportedAttackerDetails, sizeof(reportedAttackerDetails));
    GetDamageSourceName(reportedAttacker, inflictor, weapon, damageSource, sizeof(damageSource));

    MergeIntentLogText(g_sIntentLogReportedAttacker[bucket], sizeof(g_sIntentLogReportedAttacker[]), reportedAttackerDetails);
    MergeIntentLogText(g_sIntentLogSource[bucket], sizeof(g_sIntentLogSource[]), damageSource);
    MergeIntentLogText(g_sIntentLogReason[bucket], sizeof(g_sIntentLogReason[]), reason);
    AddIntentLogVictim(bucket, victim);

    g_fIntentLogTotalDamage[bucket] += damage;
    g_iIntentLogHitCount[bucket]++;
    g_iIntentLogDamageTypeMask[bucket] |= damagetype;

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
    const char[] reason)
{
    QueueIntentDamageLog(
        victim,
        reportedAttacker,
        inflictor,
        weapon,
        damage,
        damagetype,
        reason
    );

    damage = 0.0;
    return Plugin_Handled;
}

bool GetMemberFriendlyFirePreference(int client, const char[] preference, char[] value, int maxlen)
{
    value[0] = '\0';

    if (!IsActiveHumanSurvivor(client) || !RBSPData_IsMember(client)
        || GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference") != FeatureStatus_Available)
    {
        return false;
    }

    return RBS_TAB_GetPreference(client, preference, value, maxlen);
}

bool IsMemberFfPreferenceEnabled(int client, const char[] preference)
{
    char value[16];
    if (!GetMemberFriendlyFirePreference(client, preference, value, sizeof(value)))
    {
        return false;
    }

    return StrEqual(value, "1", false)
        || StrEqual(value, "true", false)
        || StrEqual(value, "on", false);
}

FfPolicyMode GetMemberFriendlyFireMode(int client, const char[] preference, bool fireMode)
{
    char value[16];
    if (!GetMemberFriendlyFirePreference(client, preference, value, sizeof(value)))
    {
        return FfMode_Off;
    }

    if (StrEqual(value, FF_MODE_TEXT_NULLIFY, false))
    {
        return FfMode_Nullify;
    }

    if (fireMode)
    {
        return StrEqual(value, FF_MODE_TEXT_HEAT, false) ? FfMode_Heat : FfMode_Off;
    }

    return StrEqual(value, FF_MODE_TEXT_GRACE, false) ? FfMode_Grace : FfMode_Off;
}

FfPolicyMode ResolveFriendlyFireMode(int attacker, int victim, FfDamageCategory category)
{
    char preference[64];
    bool fireMode = (category == FfDamage_Fire);

    switch (category)
    {
        case FfDamage_Bullet:
        {
            strcopy(preference, sizeof(preference), FF_PREF_BULLET_MODE);
        }
        case FfDamage_Melee:
        {
            strcopy(preference, sizeof(preference), FF_PREF_MELEE_MODE);
        }
        case FfDamage_Explosive:
        {
            strcopy(preference, sizeof(preference), FF_PREF_EXPLOSIVE_MODE);
        }
        case FfDamage_Fire:
        {
            strcopy(preference, sizeof(preference), FF_PREF_FIRE_MODE);
        }
        default:
        {
            return FfMode_Off;
        }
    }

    FfPolicyMode attackerMode = GetMemberFriendlyFireMode(attacker, preference, fireMode);
    FfPolicyMode victimMode = GetMemberFriendlyFireMode(victim, preference, fireMode);

    // Reciprocal priority: either participant can impose the stronger rule.
    if (attackerMode == FfMode_Nullify || victimMode == FfMode_Nullify)
    {
        return FfMode_Nullify;
    }

    if (fireMode)
    {
        return (attackerMode == FfMode_Heat || victimMode == FfMode_Heat)
            ? FfMode_Heat : FfMode_Off;
    }

    return (attackerMode == FfMode_Grace || victimMode == FfMode_Grace)
        ? FfMode_Grace : FfMode_Off;
}

FfPolicyMode GetMemberIncapFireMode(int client)
{
    char value[16];
    if (!GetMemberFriendlyFirePreference(client, FF_PREF_INCAP_FIRE, value, sizeof(value)))
    {
        return FfMode_Off;
    }

    // New TAB stores "off" or "nullify". Legacy boolean ON is migrated to
    // NULLIFY because it represented the member's intended protection option.
    if (StrEqual(value, FF_MODE_TEXT_NULLIFY, false)
        || StrEqual(value, "1", false)
        || StrEqual(value, "true", false)
        || StrEqual(value, "on", false))
    {
        return FfMode_Nullify;
    }

    return FfMode_Off;
}

bool IsIncapFireAllowed(int attacker, int victim)
{
    // Each participant controls fire damage involving them while downed/hanging:
    // attacker preference governs outgoing fire; victim preference governs incoming.
    if (IsSurvivor(attacker) && GetSurvivorCondition(attacker) == 1
        && GetMemberIncapFireMode(attacker) == FfMode_Nullify)
    {
        return false;
    }

    if (IsSurvivor(victim) && GetSurvivorCondition(victim) == 1
        && GetMemberIncapFireMode(victim) == FfMode_Nullify)
    {
        return false;
    }

    return true;
}

bool GetActiveFireIncapPermission(int victim)
{
    int owner = 0;
    if (g_iFireOwnerUserId[victim] != 0
        && GetGameTime() - g_fFireOwnerLastSeenAt[victim] <= FIRE_HEAT_EXPOSURE_GAP)
    {
        owner = GetClientOfUserId(g_iFireOwnerUserId[victim]);
    }
    return IsIncapFireAllowed(owner, victim);
}

int GetTrackedFireEntityOwner(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity) || g_hFireEntityOwners == null)
    {
        return 0;
    }

    char key[16];
    IntToString(entity, key, sizeof(key));

    int userid;
    if (!g_hFireEntityOwners.GetValue(key, userid))
    {
        return 0;
    }

    int owner = GetClientOfUserId(userid);
    return IsSurvivor(owner) ? owner : 0;
}

int ResolveSurvivorAttacker(int attacker, int inflictor, int weapon)
{
    if (IsSurvivor(attacker))
    {
        return attacker;
    }

    int owner = GetTrackedFireEntityOwner(inflictor);
    if (owner > 0)
    {
        return owner;
    }

    owner = GetEntityOwnerSurvivor(inflictor, 0);
    if (owner > 0)
    {
        return owner;
    }

    owner = GetTrackedFireEntityOwner(attacker);
    if (owner > 0)
    {
        return owner;
    }

    owner = GetEntityOwnerSurvivor(attacker, 0);
    if (owner > 0)
    {
        return owner;
    }

    return GetEntityOwnerSurvivor(weapon, 0);
}

int GetEntityOwnerSurvivor(int entity, int depth)
{
    if (entity <= MaxClients || !IsValidEntity(entity) || depth > 2)
    {
        return 0;
    }

    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));

    // entityflame is attached to the burning victim, not a reliable record
    // of the player who originally created the fire.
    if (StrEqual(classname, "entityflame", false))
    {
        return 0;
    }

    int owner = -1;
    if (HasEntProp(entity, Prop_Send, "m_hOwnerEntity"))
    {
        owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
    }
    if (IsSurvivor(owner))
    {
        return owner;
    }
    if (owner > MaxClients && IsValidEntity(owner))
    {
        int nested = GetEntityOwnerSurvivor(owner, depth + 1);
        if (nested > 0)
        {
            return nested;
        }
    }

    if (HasEntProp(entity, Prop_Data, "m_hOwnerEntity"))
    {
        owner = GetEntPropEnt(entity, Prop_Data, "m_hOwnerEntity");
        if (IsSurvivor(owner))
        {
            return owner;
        }
        if (owner > MaxClients && IsValidEntity(owner))
        {
            int nested = GetEntityOwnerSurvivor(owner, depth + 1);
            if (nested > 0)
            {
                return nested;
            }
        }
    }

    if (HasEntProp(entity, Prop_Send, "m_hThrower"))
    {
        owner = GetEntPropEnt(entity, Prop_Send, "m_hThrower");
        if (IsSurvivor(owner))
        {
            return owner;
        }
    }
    if (HasEntProp(entity, Prop_Data, "m_hThrower"))
    {
        owner = GetEntPropEnt(entity, Prop_Data, "m_hThrower");
        if (IsSurvivor(owner))
        {
            return owner;
        }
    }

    if (HasEntProp(entity, Prop_Send, "m_hLastAttacker"))
    {
        owner = GetEntPropEnt(entity, Prop_Send, "m_hLastAttacker");
        if (IsSurvivor(owner))
        {
            return owner;
        }
    }
    if (HasEntProp(entity, Prop_Data, "m_hLastAttacker"))
    {
        owner = GetEntPropEnt(entity, Prop_Data, "m_hLastAttacker");
        if (IsSurvivor(owner))
        {
            return owner;
        }
    }

    return 0;
}

bool IsAttackerDirectlyLookingAtVictim(int attacker, int victim)
{
    if (!IsSurvivor(attacker) || !IsSurvivor(victim) || attacker == victim || !IsPlayerAlive(attacker))
    {
        return false;
    }

    return GetClientAimTarget(attacker, false) == victim;
}

bool IsFireDamage(int damagetype)
{
    return (damagetype & DMG_BURN) != 0;
}

bool IsFireSource(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }
    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, "inferno", false) || StrEqual(classname, "entityflame", false)
        || StrEqual(classname, "molotov_projectile", false) || StrEqual(classname, "env_fire", false)
        || StrEqual(classname, "fire_cracker_blast", false);
}

bool IsAcidSource(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }
    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, "insect_swarm", false) || StrEqual(classname, "spitter_projectile", false);
}

bool IsFireIncident(int attacker, int inflictor, int damagetype)
{
    if (IsAcidSource(inflictor) || IsAcidSource(attacker))
    {
        return false;
    }
    if (IsFireSource(inflictor) || IsFireSource(attacker))
    {
        return true;
    }
    // A direct bullet/melee hit with an ignition modifier remains direct.
    return IsFireDamage(damagetype)
        && (damagetype & (DMG_BULLET | DMG_BUCKSHOT | DMG_MELEE | DMG_SLASH | DMG_CLUB)) == 0;
}

bool IsExplosiveSource(int entity, int damagetype)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }
    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));
    if (StrEqual(classname, "pipe_bomb_projectile", false)
        || StrEqual(classname, "grenade_launcher_projectile", false)
        || StrEqual(classname, "env_explosion", false)
        || StrEqual(classname, "prop_exploding", false))
    {
        return true;
    }
    if ((damagetype & DMG_CRUSH) == 0 && HasEntProp(entity, Prop_Data, "m_ModelName"))
    {
        char model[PLATFORM_MAX_PATH];
        GetEntPropString(entity, Prop_Data, "m_ModelName", model, sizeof(model));
        return StrEqual(model, MODEL_PROPANE_TANK, false) || StrEqual(model, MODEL_OXYGEN_TANK, false);
    }
    return false;
}

bool IsExplosiveDamage(int attacker, int inflictor, int weapon, int damagetype)
{
    if ((damagetype & (DMG_BLAST | DMG_BLAST_SURFACE)) != 0)
    {
        return true;
    }
    // AIRBOAT and PLASMA are also used as hit-location/ignition modifiers.
    // Never treat them alone as proof of an explosion on an ordinary hit.
    // A known explosive source also covers alternate engine damage flags.
    return IsExplosiveSource(inflictor, damagetype) || IsExplosiveSource(weapon, damagetype)
        || IsExplosiveSource(attacker, damagetype);
}

void ResetIntentDamageLogs()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ClearIntentDamageLogBucket(client);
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

// -----------------------------------------------------------------------------
// Human FF incidents and round-scoped grace.
// -----------------------------------------------------------------------------

bool IsGraceExhausted(int client)
{
    return client > 0 && client <= MaxClients && g_iFfGraceStageCount[client] >= FF_GRACE_STAGE_LIMIT;
}

bool IsReflectionActive(int client)
{
    return client > 0 && client <= MaxClients
        && (IsGraceExhausted(client) || g_fFfReflectUntil[client] > GetGameTime());
}

void ClearAllowedFfAttribution(int victim)
{
    if (victim <= 0 || victim > MaxClients)
    {
        return;
    }

    g_iAllowedFfAttacker[victim] = 0;
    g_iAllowedFfTick[victim] = 0;
    g_bAllowedFfReflectionActive[victim] = false;
    g_iAllowedFfGraceStagesBefore[victim] = 0;
    g_bAllowedFfFinalGraceHit[victim] = false;
}

void InvalidateClientFfAttribution(int client)
{
    ClearAllowedFfAttribution(client);
    if (client <= 0 || client > MaxClients || !IsClientConnected(client))
    {
        return;
    }

    // Also discard any outgoing incident tied to this connection userid.
    int userid = GetClientUserId(client);
    if (userid <= 0)
    {
        return;
    }
    for (int victim = 1; victim <= MaxClients; victim++)
    {
        if (g_iAllowedFfAttacker[victim] == userid)
        {
            ClearAllowedFfAttribution(victim);
        }
    }
}

int GetConfirmedFfAttacker(Event event, int victim, bool requireEventAttacker = false)
{
    if (!IsActiveHumanSurvivor(victim) || g_bApplyingReflection[victim])
    {
        return 0;
    }

    int userid = g_iAllowedFfAttacker[victim];
    if (userid == 0 || g_iAllowedFfTick[victim] != GetGameTickCount())
    {
        return 0;
    }

    // The damage hook resolves tracked indirect damage to its actual human owner.
    // A contradictory engine attacker (including self or infected) is not FF.
    // Death punishment additionally requires an explicit matching engine userid;
    // an unknown/world attacker is not sufficient evidence for a ban.
    int eventAttacker = event.GetInt("attacker");
    if (eventAttacker != userid && (requireEventAttacker || eventAttacker != 0))
    {
        return 0;
    }

    int attacker = GetClientOfUserId(userid);
    return (IsActiveHumanSurvivor(attacker) && attacker != victim) ? attacker : 0;
}

public void Event_PlayerIncapacitated(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("userid"));
    if (!IsActiveHumanSurvivor(victim))
    {
        return;
    }

    g_iHumanCondition[victim] = 1;
    g_iFireJumpTick[victim] = 0;
    if (g_bFireExposureActive[victim] || g_fFireHeat[victim] > 0.0)
    {
        UpdateFireHeat(victim, GetGameTime(), GetActiveFireIncapPermission(victim));
    }
    CacheHumanIdentity(victim);

    int attacker = GetConfirmedFfAttacker(event, victim);
    if (!g_bRoundActive || attacker <= 0)
    {
        return;
    }

    bool reflectionActiveBeforeDamage = g_bAllowedFfReflectionActive[victim];
    int graceStagesBeforeDamage = g_iAllowedFfGraceStagesBefore[victim];
    bool finalGraceHit = g_bAllowedFfFinalGraceHit[victim];

    g_iFfGraceStageCount[attacker] = FF_GRACE_STAGE_LIMIT;
    g_iFfGraceHitCount[attacker] = 0;
    g_fFfReflectUntil[attacker] = 0.0;

    char attackerDetails[512], victimDetails[512];
    GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
    GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
    RbsFfLog("Human FF incapacitation: attacker={%s} victim={%s} reflection_active_before=%s stages_before=%d reflection_active_after=%s stages_after=%d final_grace_hit=%s permanent_reflection=yes punishment_requested=no.",
        attackerDetails, victimDetails, BOOL_TEXT(reflectionActiveBeforeDamage), graceStagesBeforeDamage,
        BOOL_TEXT(IsReflectionActive(attacker)), g_iFfGraceStageCount[attacker], BOOL_TEXT(finalGraceHit));
}

public void Event_ReviveSuccess(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("subject"));
    InvalidateClientFfAttribution(client);
    if (IsActiveHumanSurvivor(client))
    {
        g_iHumanCondition[client] = 0;
        if (g_bFireExposureActive[client] || g_fFireHeat[client] > 0.0)
        {
            UpdateFireHeat(client, GetGameTime(), GetActiveFireIncapPermission(client));
        }
    }
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    ClearFireHeat(client);
    ClearSurvivorImmunity(client);
    InvalidateClientFfAttribution(client);
    if (IsActiveHumanSurvivor(client))
    {
        g_iHumanCondition[client] = 0;
        CacheHumanIdentity(client);
    }
}

// -----------------------------------------------------------------------------
// Timed database ban. Capture identity and name before the kick; no callback
// relies on the original client slot. Reuse the v1.30 Steam2 upsert without
// creating or altering steam_users, then verify the active ban before announcing.
// -----------------------------------------------------------------------------

void PunishHumanFfKill(int attacker, int victim, bool reflectionActiveBeforeDamage)
{
    // Use the confirmed incident snapshot, not the current reflection state.
    if (g_bMapTransitioning || !g_bRoundActive || !IsActiveHumanSurvivor(attacker) || !IsActiveHumanSurvivor(victim)
        || attacker == victim || !reflectionActiveBeforeDamage || g_bPunishmentKick[attacker])
    {
        return;
    }

    char attackerDetails[512], victimDetails[512];
    GetClientAuditDetails(attacker, attackerDetails, sizeof(attackerDetails));
    GetClientAuditDetails(victim, victimDetails, sizeof(victimDetails));
    RbsFfLog("Human FF killing while reflecting: attacker={%s} victim={%s} kick=yes ban_requested_minutes=%d.",
        attackerDetails, victimDetails, BAN_MINUTES);

    g_bPunishmentKick[attacker] = true;
    RequestTimedBan(attacker);
    RequestFullRecovery("human_ff_kill_while_reflecting");

    char message[256];
    Format(message, sizeof(message), "%T", "FF_KickReason", attacker, BAN_MINUTES);

    RbsFfLog("Punishment kick requested: attacker={%s}.", attackerDetails);
    KickClient(attacker, "%s", message);
}

void RequestTimedBan(int client)
{
    char steam2[64], playerName[MAX_NAME_LENGTH];
    if (!GetClientAuthId(client, AuthId_Steam2, steam2, sizeof(steam2), true)
        || StrContains(steam2, "STEAM_", false) != 0)
    {
        RbsFfLog("Database ban failed: userid=%d reason=\"authenticated_identity_unavailable\".", GetClientUserId(client));
        return;
    }

    GetClientName(client, playerName, sizeof(playerName));
    SaveGroupBanIdentityToDatabase(steam2, playerName);
}

bool IsDisconnectBanInvalidated(int transitionGeneration)
{
    return g_bMapTransitioning || transitionGeneration != g_iMapTransitionGeneration;
}

void QueueDisconnectReflectionBan(const char[] steamId, const char[] playerName, int userid)
{
    if (g_bMapTransitioning)
    {
        RbsFfLog("Disconnect reflection ban suppressed: userid=%d steamid=\"%s\" reason=\"map_transition\".",
            userid, steamId);
        return;
    }

    int generation = g_iMapTransitionGeneration;
    g_hPendingDisconnectBans.SetString(steamId, playerName);

    DataPack applyPack;
    CreateDataTimer(DISCONNECT_BAN_DELAY, Timer_ApplyDisconnectReflectionBan, applyPack, TIMER_FLAG_NO_MAPCHANGE);
    applyPack.WriteString(steamId);
    applyPack.WriteString(playerName);
    applyPack.WriteCell(generation);

    DataPack expiryPack;
    CreateDataTimer(DISCONNECT_BAN_TRANSITION_WINDOW, Timer_ExpireDisconnectBanCandidate, expiryPack, TIMER_FLAG_NO_MAPCHANGE);
    expiryPack.WriteString(steamId);
    expiryPack.WriteCell(generation);

    RbsFfLog("Disconnect reflection ban queued: userid=%d steamid=\"%s\" name=\"%s\" delay_seconds=%.1f transition_window_seconds=%.1f.",
        userid, steamId, playerName, DISCONNECT_BAN_DELAY, DISCONNECT_BAN_TRANSITION_WINDOW);
}

public Action Timer_ApplyDisconnectReflectionBan(Handle timer, DataPack pack)
{
    pack.Reset();
    char steam2[64], playerName[MAX_NAME_LENGTH];
    pack.ReadString(steam2, sizeof(steam2));
    pack.ReadString(playerName, sizeof(playerName));
    int generation = pack.ReadCell();

    if (IsDisconnectBanInvalidated(generation))
    {
        RbsFfLog("Disconnect reflection ban cancelled before database write: steamid=\"%s\" reason=\"map_transition\".",
            steam2);
        return Plugin_Stop;
    }

    char pendingName[MAX_NAME_LENGTH];
    if (!g_hPendingDisconnectBans.GetString(steam2, pendingName, sizeof(pendingName)))
    {
        return Plugin_Stop;
    }

    SaveGroupBanIdentityToDatabase(steam2, playerName, true, generation);
    return Plugin_Stop;
}

public Action Timer_ExpireDisconnectBanCandidate(Handle timer, DataPack pack)
{
    pack.Reset();
    char steam2[64];
    pack.ReadString(steam2, sizeof(steam2));
    int generation = pack.ReadCell();

    if (generation == g_iMapTransitionGeneration && !g_bMapTransitioning)
    {
        g_hPendingDisconnectBans.Remove(steam2);
        g_hAppliedDisconnectBans.Remove(steam2);
        RbsFfLog("Disconnect-ban transition window expired: steamid=\"%s\"; normal disconnect punishment retained if written.",
            steam2);
    }

    return Plugin_Stop;
}

void ClearPendingDisconnectBans(const char[] source)
{
    // Roll back only a disconnect ban after its INSERT completed. Requests
    // still waiting on a timer/precheck are simply invalidated by the generation.
    StringMapSnapshot snapshot = g_hPendingDisconnectBans.Snapshot();
    for (int i = 0; i < snapshot.Length; i++)
    {
        char steam2[64];
        snapshot.GetKey(i, steam2, sizeof(steam2));

        int appliedValue;
        bool wasApplied = g_hAppliedDisconnectBans.GetValue(steam2, appliedValue);
        if (wasApplied)
        {
            ClearDisconnectBanFromDatabase(g_hDatabase, steam2, source);
        }

        RbsFfLog("Disconnect reflection ban candidate invalidated by map transition: steamid=\"%s\" applied=%s source=\"%s\".",
            steam2, BOOL_TEXT(wasApplied), source);
    }

    delete snapshot;
    g_hAppliedDisconnectBans.Clear();
    g_hPendingDisconnectBans.Clear();
}

void ClearDisconnectBanFromDatabase(Handle database, const char[] steamId, const char[] reason)
{
    if (database == null)
    {
        RbsFfLog("Disconnect reflection ban rollback unavailable: steamid=\"%s\" reason=\"database_not_ready\" source=\"%s\".",
            steamId, reason);
        return;
    }

    char escapedSteamId[129];
    if (!SQL_EscapeString(view_as<Database>(database), steamId, escapedSteamId, sizeof(escapedSteamId)))
    {
        RbsFfLog("Disconnect reflection ban rollback failed: steamid=\"%s\" reason=\"identity_escape_failed\" source=\"%s\".",
            steamId, reason);
        return;
    }

    char query[512];
    // Only clear an expiry that looks like this plugin's fresh BAN_MINUTES
    // write. The precheck above preserves any already-active ban.
    Format(query, sizeof(query),
        "UPDATE `%s` SET `banned_until` = NOW() WHERE `steamid` = '%s' AND `banned_until` > DATE_ADD(NOW(), INTERVAL %d MINUTE) AND `banned_until` <= DATE_ADD(NOW(), INTERVAL %d MINUTE);",
        DATABASE_TABLE, escapedSteamId, BAN_MINUTES - 1, BAN_MINUTES + 1);

    DataPack pack = new DataPack();
    pack.WriteString(steamId);
    pack.WriteString(reason);
    SQL_TQuery(database, SQL_OnDisconnectBanClear, query, pack);
}

public void SQL_OnDisconnectBanClear(Handle owner, Handle hndl, const char[] error, any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();

    char steam2[64], reason[64];
    pack.ReadString(steam2, sizeof(steam2));
    pack.ReadString(reason, sizeof(reason));
    delete pack;

    if (hndl == null)
    {
        RbsFfLog("Disconnect reflection ban rollback failed: steamid=\"%s\" source=\"%s\" error=\"%s\".",
            steam2, reason, error);
        return;
    }

    RbsFfLog("Disconnect reflection ban rollback completed: steamid=\"%s\" source=\"%s\" rows_changed=%d.",
        steam2, reason, SQL_GetAffectedRows(hndl));
}

void SaveGroupBanIdentityToDatabase(
    const char[] steamId,
    const char[] playerName,
    bool disconnectPunishment = false,
    int transitionGeneration = -1
)
{
    if (disconnectPunishment && IsDisconnectBanInvalidated(transitionGeneration))
    {
        RbsFfLog("Disconnect reflection ban suppressed: steamid=\"%s\" reason=\"map_transition\".", steamId);
        return;
    }

    if (!g_bDatabaseReady || g_hDatabase == null)
    {
        RbsFfLog("Database ban failed: steamid=\"%s\" reason=\"database_not_ready\".", steamId);
        return;
    }

    if (StrContains(steamId, "STEAM_", false) != 0)
    {
        RbsFfLog("Database ban failed: steamid=\"%s\" reason=\"invalid_steam2_identity\".", steamId);
        return;
    }

    char escapedSteamId[129], escapedName[MAX_NAME_LENGTH * 2 + 1];
    if (!SQL_EscapeString(g_hDatabase, steamId, escapedSteamId, sizeof(escapedSteamId))
        || !SQL_EscapeString(g_hDatabase, playerName, escapedName, sizeof(escapedName)))
    {
        RbsFfLog("Database ban failed: steamid=\"%s\" reason=\"identity_or_name_escape_failed\".", steamId);
        return;
    }

    // Same upsert and database-time expiry as v1.30. Insert new players,
    // refresh existing names and replace the expiry with a fresh BAN_MINUTES.
    char query[1024];
    Format(query, sizeof(query),
        "INSERT INTO `%s` (`steamid`, `name`, `banned_until`) VALUES ('%s', '%s', DATE_ADD(NOW(), INTERVAL %d MINUTE)) ON DUPLICATE KEY UPDATE `name` = VALUES(`name`), `banned_until` = VALUES(`banned_until`);",
        DATABASE_TABLE, escapedSteamId, escapedName, BAN_MINUTES);

    // Keep only captured identity data, never a client index or userid.
    // The transition generation lets late asynchronous callbacks roll back
    // only disconnect-generated bans invalidated by a map change.
    DataPack pack = new DataPack();
    pack.WriteString(steamId);
    pack.WriteString(playerName);
    pack.WriteString(escapedSteamId);
    pack.WriteString(escapedName);
    pack.WriteCell(disconnectPunishment ? 1 : 0);
    pack.WriteCell(transitionGeneration);

    if (disconnectPunishment)
    {
        // Do not overwrite an unrelated ban that was already active before
        // this disconnect punishment was due to be written.
        char precheck[512];
        Format(precheck, sizeof(precheck),
            "SELECT (`banned_until` > NOW()) FROM `%s` WHERE `steamid` = '%s';",
            DATABASE_TABLE, escapedSteamId);
        SQL_TQuery(g_hDatabase, SQL_OnDisconnectBanPrecheck, precheck, pack);
    }
    else
    {
        SQL_TQuery(g_hDatabase, SQL_OnBanWrite, query, pack);
    }
}

public void SQL_OnDisconnectBanPrecheck(Handle owner, Handle hndl, const char[] error, any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();

    char steam2[64], playerName[MAX_NAME_LENGTH], escapedSteamId[129], escapedName[MAX_NAME_LENGTH * 2 + 1];
    pack.ReadString(steam2, sizeof(steam2));
    pack.ReadString(playerName, sizeof(playerName));
    pack.ReadString(escapedSteamId, sizeof(escapedSteamId));
    pack.ReadString(escapedName, sizeof(escapedName));
    pack.ReadCell(); // disconnectPunishment = true
    int transitionGeneration = pack.ReadCell();

    if (hndl == null)
    {
        RbsFfLog("Database disconnect-ban precheck failed: steamid=\"%s\" error=\"%s\".", steam2, error);
        delete pack;
        return;
    }

    if (IsDisconnectBanInvalidated(transitionGeneration))
    {
        RbsFfLog("Disconnect reflection ban cancelled before write: steamid=\"%s\" reason=\"map_transition\".", steam2);
        delete pack;
        return;
    }

    if (SQL_FetchRow(hndl) && SQL_FetchInt(hndl, 0) > 0)
    {
        RbsFfLog("Disconnect reflection ban skipped: steamid=\"%s\" reason=\"preexisting_active_ban_preserved\".", steam2);
        g_hPendingDisconnectBans.Remove(steam2);
        g_hAppliedDisconnectBans.Remove(steam2);
        delete pack;
        return;
    }

    char query[1024];
    Format(query, sizeof(query),
        "INSERT INTO `%s` (`steamid`, `name`, `banned_until`) VALUES ('%s', '%s', DATE_ADD(NOW(), INTERVAL %d MINUTE)) ON DUPLICATE KEY UPDATE `name` = VALUES(`name`), `banned_until` = VALUES(`banned_until`);",
        DATABASE_TABLE, escapedSteamId, escapedName, BAN_MINUTES);

    SQL_TQuery(owner, SQL_OnBanWrite, query, pack);
}

public void SQL_OnBanWrite(Handle owner, Handle hndl, const char[] error, any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();
    char steam2[64], playerName[MAX_NAME_LENGTH], escapedSteamId[129], escapedName[MAX_NAME_LENGTH * 2 + 1];
    pack.ReadString(steam2, sizeof(steam2));
    pack.ReadString(playerName, sizeof(playerName));
    pack.ReadString(escapedSteamId, sizeof(escapedSteamId));
    pack.ReadString(escapedName, sizeof(escapedName));
    bool disconnectPunishment = (pack.ReadCell() != 0);
    int transitionGeneration = pack.ReadCell();

    if (hndl == null)
    {
        RbsFfLog("Database ban failed: steamid=\"%s\" phase=\"write\" error=\"%s\".", steam2, error);
        delete pack;
        return;
    }

    if (disconnectPunishment && IsDisconnectBanInvalidated(transitionGeneration))
    {
        ClearDisconnectBanFromDatabase(owner, steam2, "transition_after_write");
        delete pack;
        return;
    }

    if (disconnectPunishment)
    {
        char pendingName[MAX_NAME_LENGTH];
        if (g_hPendingDisconnectBans.GetString(steam2, pendingName, sizeof(pendingName)))
        {
            g_hAppliedDisconnectBans.SetValue(steam2, 1);
        }
    }

    // A successful SQL callback alone does not prove the intended Steam2
    // identity is banned. Confirm its row has an active database-time expiry.
    // Do not compare to NOW() + BAN_MINUTES here: time passes between queries.
    char query[512];
    Format(query, sizeof(query),
        "SELECT COUNT(*) FROM `%s` WHERE `steamid` = '%s' AND `banned_until` > NOW();",
        DATABASE_TABLE, escapedSteamId);
    SQL_TQuery(owner, SQL_OnBanVerified, query, pack);
}

public void SQL_OnBanVerified(Handle owner, Handle hndl, const char[] error, any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();
    char steam2[64], playerName[MAX_NAME_LENGTH], escapedSteamId[129], escapedName[MAX_NAME_LENGTH * 2 + 1];
    pack.ReadString(steam2, sizeof(steam2));
    pack.ReadString(playerName, sizeof(playerName));
    pack.ReadString(escapedSteamId, sizeof(escapedSteamId));
    pack.ReadString(escapedName, sizeof(escapedName));
    bool disconnectPunishment = (pack.ReadCell() != 0);
    int transitionGeneration = pack.ReadCell();

    if (disconnectPunishment && IsDisconnectBanInvalidated(transitionGeneration))
    {
        ClearDisconnectBanFromDatabase(owner, steam2, "transition_before_verification");
        delete pack;
        return;
    }

    delete pack;

    if (hndl == null)
    {
        RbsFfLog("Database ban failed to verify: steamid=\"%s\" error=\"%s\".", steam2, error);
        return;
    }
    if (!SQL_FetchRow(hndl) || SQL_FetchInt(hndl, 0) <= 0)
    {
        RbsFfLog("Database ban failed to verify: steamid=\"%s\" reason=\"no_matching_banned_row\".", steam2);
        return;
    }

    RbsFfLog("Database ban success: steamid=\"%s\" name=\"%s\" ban_minutes=%d.", steam2, playerName, BAN_MINUTES);

    // Keep raw chat colors out of the phrase file. The complete translated
    // sentence receives two already-colored display strings, in any order.
    char coloredName[MAX_NAME_LENGTH + 3], coloredMinutes[16];
    Format(coloredName, sizeof(coloredName), "\x03%s\x01", playerName);
    Format(coloredMinutes, sizeof(coloredMinutes), "\x04%d\x01", BAN_MINUTES);

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client) || IsFakeClient(client))
        {
            continue;
        }
        PrintToChat(client, "\x05[RBS FF]\x01 %T", "FF_BanConfirmed", client, coloredName, coloredMinutes);
    }
}

// -----------------------------------------------------------------------------
// Survivor ownership and recovery requests.
// -----------------------------------------------------------------------------

void UserIdKey(int userid, char[] key, int maxlen)
{
    IntToString(userid, key, maxlen);
}

void CacheHumanIdentity(int client)
{
    if (client <= 0 || client > MaxClients || !IsClientConnected(client) || IsFakeClient(client))
    {
        return;
    }

    char auth[64];
    if (!GetClientAuthId(client, AuthId_Steam2, auth, sizeof(auth), true))
    {
        return;
    }

    bool newIdentity = !StrEqual(g_sHumanAuth[client], auth);
    strcopy(g_sHumanAuth[client], sizeof(g_sHumanAuth[]), auth);
    char key[16];
    UserIdKey(GetClientUserId(client), key, sizeof(key));
    g_hOwnerIdentity.SetString(key, auth);

    if (newIdentity && g_bRoundActive)
    {
        int state[3];
        if (g_hRoundGrace.GetArray(auth, state, sizeof(state)))
        {
            g_iFfGraceStageCount[client] = state[0];
            g_iFfGraceHitCount[client] = state[1];
            g_fFfReflectUntil[client] = view_as<float>(state[2]);
            g_hRoundGrace.Remove(auth);
        }
    }
}

public void OnClientPostAdminCheck(int client)
{
    CacheHumanIdentity(client);
}

int GetSurvivorCondition(int client)
{
    if (!IsSurvivor(client))
    {
        return 0;
    }
    if (!IsPlayerAlive(client))
    {
        return 2;
    }
    if ((HasEntProp(client, Prop_Send, "m_isIncapacitated") && GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0)
        || (HasEntProp(client, Prop_Send, "m_isHangingFromLedge") && GetEntProp(client, Prop_Send, "m_isHangingFromLedge") != 0))
    {
        return 1;
    }
    return 0;
}

// Unlink the recorded association even if the bot is dead, claimed, or no
// longer eligible for recovery. Eligibility must not decide ownership cleanup.
void InvalidateOwnerOwnership(int userid)
{
    if (userid <= 0)
    {
        return;
    }

    char key[16];
    UserIdKey(userid, key, sizeof(key));
    int botUserId;
    if (g_hReplacementBots.GetValue(key, botUserId))
    {
        int bot = GetClientOfUserId(botUserId);
        if (bot > 0 && g_iBotOwnerUserId[bot] == userid)
        {
            g_iBotOwnerUserId[bot] = 0;
        }
        g_hReplacementBots.Remove(key);
    }

    int human = GetClientOfUserId(userid);
    if (human > 0)
    {
        g_iHumanCondition[human] = 0;
    }
    if (g_hPendingIndividual.Remove(key))
    {
        RbsFfLog("Individual recovery cancelled: owner_userid=%d reason=\"replacement_ownership_invalidated\".", userid);
    }
}

void InvalidateBotOwnership(int bot)
{
    if (bot <= 0 || bot > MaxClients)
    {
        return;
    }

    int userid = g_iBotOwnerUserId[bot];
    g_iBotOwnerUserId[bot] = 0;
    if (userid == 0)
    {
        return;
    }

    char key[16];
    UserIdKey(userid, key, sizeof(key));
    int botUserId;
    // A stale reverse entry must never unlink a newer replacement.
    if (g_hReplacementBots.GetValue(key, botUserId) && botUserId == GetClientUserId(bot))
    {
        InvalidateOwnerOwnership(userid);
    }
}

int FindOwnedReplacementBot(int ownerUserId)
{
    char key[16];
    UserIdKey(ownerUserId, key, sizeof(key));
    int botUserId;
    if (!g_hReplacementBots.GetValue(key, botUserId))
    {
        return 0;
    }
    int bot = GetClientOfUserId(botUserId);
    if (!IsBotSurvivor(bot) || g_iBotOwnerUserId[bot] != ownerUserId)
    {
        return 0;
    }
    // The event association is authoritative. A contradictory live AFK
    // spectator claim is used only to reject recovery, never to assign FF rights.
    if (HasEntProp(bot, Prop_Send, "m_humanSpectatorUserID"))
    {
        int spectator = GetEntProp(bot, Prop_Send, "m_humanSpectatorUserID");
        int claimant = GetClientOfUserId(spectator);
        if (spectator != 0 && spectator != ownerUserId && claimant > 0
            && IsClientInGame(claimant) && !IsFakeClient(claimant))
        {
            return 0;
        }
    }
    return bot;
}

public void Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
    int ownerUserId = event.GetInt("player");
    int human = GetClientOfUserId(ownerUserId);
    int bot = GetClientOfUserId(event.GetInt("bot"));
    InvalidateClientFfAttribution(human);
    InvalidateClientFfAttribution(bot);
    ClearFireHeat(human);
    ClearFireHeat(bot);
    if (!g_bRoundActive)
    {
        return;
    }

    DelayFullRecovery();
    if (ownerUserId <= 0)
    {
        return;
    }
    if (human > 0)
    {
        if (IsFakeClient(human))
        {
            return;
        }
        CacheHumanIdentity(human);
    }

    char key[16], auth[64];
    UserIdKey(ownerUserId, key, sizeof(key));
    int oldBotUserId;
    if (g_hReplacementBots.GetValue(key, oldBotUserId) && oldBotUserId != event.GetInt("bot"))
    {
        InvalidateOwnerOwnership(ownerUserId);
    }
    if (!IsBotSurvivor(bot) || !g_hOwnerIdentity.GetString(key, auth, sizeof(auth)))
    {
        InvalidateOwnerOwnership(ownerUserId);
        return;
    }
    if (g_iBotOwnerUserId[bot] != ownerUserId)
    {
        InvalidateBotOwnership(bot);
    }
    g_iBotOwnerUserId[bot] = ownerUserId;
    g_hReplacementBots.SetValue(key, GetClientUserId(bot));

    if (human > 0)
    {
        g_iHumanCondition[human] = GetSurvivorCondition(bot);
    }
}

public void Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
    int bot = GetClientOfUserId(event.GetInt("bot"));
    int human = GetClientOfUserId(event.GetInt("player"));
    InvalidateClientFfAttribution(human);
    InvalidateClientFfAttribution(bot);
    ClearFireHeat(human);
    ClearFireHeat(bot);
    InvalidateBotOwnership(bot);
    // Taking control of any survivor ends the player's previous association.
    InvalidateOwnerOwnership(event.GetInt("player"));

    if (IsActiveHumanSurvivor(human))
    {
        CacheHumanIdentity(human);
        g_iHumanCondition[human] = GetSurvivorCondition(human);
    }
}

void HandleRecoveryDisconnect(int client)
{
    if (!IsClientConnected(client))
    {
        return;
    }
    if (IsFakeClient(client))
    {
        InvalidateBotOwnership(client);
        return;
    }
    if (g_bMapTransitioning)
    {
        char steam2[64], playerName[MAX_NAME_LENGTH];
        if (!GetClientAuthId(client, AuthId_Steam2, steam2, sizeof(steam2), true))
        {
            strcopy(steam2, sizeof(steam2), "unavailable");
        }
        GetClientName(client, playerName, sizeof(playerName));
        RbsFfLog("Human disconnect during map transition: userid=%d steamid=\"%s\" name=\"%s\" reflection_ban_suppressed=yes.",
            GetClientUserId(client), steam2, playerName);
        return;
    }
    if (!g_bRoundActive)
    {
        return;
    }

    CacheHumanIdentity(client);
    int userid = GetClientUserId(client);
    char key[16];
    UserIdKey(userid, key, sizeof(key));
    char auth[64];
    bool authenticated = g_hOwnerIdentity.GetString(key, auth, sizeof(auth));

    if (authenticated)
    {
        int state[3];
        state[0] = g_iFfGraceStageCount[client];
        state[1] = g_iFfGraceHitCount[client];
        state[2] = view_as<int>(g_fFfReflectUntil[client]);
        g_hRoundGrace.SetArray(auth, state, sizeof(state));
    }

    if (g_bPunishmentKick[client])
    {
        // Start the settling delay from actual disconnection as well as the kick.
        DelayFullRecovery();
        return;
    }
    if (IsReflectionActive(client))
    {
        bool permanent = IsGraceExhausted(client);
        float remaining = permanent ? 0.0 : g_fFfReflectUntil[client] - GetGameTime();
        char playerName[MAX_NAME_LENGTH];
        GetClientName(client, playerName, sizeof(playerName));
        if (!authenticated)
        {
            strcopy(auth, sizeof(auth), "unavailable");
        }
        RbsFfLog("Human disconnect during %s reflection: userid=%d steamid=\"%s\" name=\"%s\" remaining_seconds=%.1f until_round_reset=%s ban_queued_minutes=%d transition_delay=%.1f.",
            permanent ? "permanent" : "temporary", userid, auth, playerName,
            remaining, BOOL_TEXT(permanent), BAN_MINUTES, DISCONNECT_BAN_DELAY);

        // The identity was captured before clearing the departing client.
        // Never kick here; the connection is already being removed.
        if (authenticated)
        {
            QueueDisconnectReflectionBan(auth, playerName, userid);
        }
        else
        {
            RbsFfLog("Database ban failed: userid=%d reason=\"authenticated_identity_unavailable\".", userid);
        }
        RequestFullRecovery("disconnect_while_reflecting");
        return;
    }

    int condition = g_iHumanCondition[client];
    int botUserId;
    bool hasReplacement = g_hReplacementBots.GetValue(key, botUserId);
    int bot = FindOwnedReplacementBot(userid);
    if (hasReplacement && bot <= 0)
    {
        InvalidateOwnerOwnership(userid);
        RbsFfLog("Individual recovery cancelled: owner_userid=%d reason=\"replacement_not_identified\".", userid);
        return;
    }
    if (bot > 0)
    {
        condition = GetSurvivorCondition(bot);
    }
    else if (IsSurvivor(client))
    {
        condition = GetSurvivorCondition(client);
    }
    // Only downed disconnects request individual recovery. The timer
    // checks the actual replacement's current condition again.
    if (condition != 1)
    {
        return;
    }
    if (!authenticated)
    {
        RbsFfLog("Individual recovery cancelled: owner_userid=%d reason=\"authenticated_identity_unavailable\".", userid);
        return;
    }
    if (g_hFullRecoveryTimer != null)
    {
        RbsFfLog("Individual recovery cancelled: owner_userid=%d reason=\"full_recovery_priority\".", userid);
        return;
    }

    int pending;
    if (g_hPendingIndividual.GetValue(key, pending))
    {
        return;
    }

    g_hPendingIndividual.SetValue(key, 1);
    RbsFfLog("Individual recovery requested: owner_userid=%d steamid=\"%s\" condition=%d.", userid, auth, condition);
    QueueIndividualRecovery(userid, auth, g_iRecoveryGeneration, g_iFullRecoveryEpoch, 0, RECOVERY_DELAY);
}

void QueueIndividualRecovery(int userid, const char[] auth, int generation, int fullEpoch, int attempt, float delay)
{
    DataPack pack;
    CreateDataTimer(delay, Timer_IndividualRecovery, pack, TIMER_FLAG_NO_MAPCHANGE);
    pack.WriteCell(userid);
    pack.WriteString(auth);
    pack.WriteCell(generation);
    pack.WriteCell(fullEpoch);
    pack.WriteCell(attempt);
}

public Action Timer_IndividualRecovery(Handle timer, DataPack pack)
{
    pack.Reset();
    int userid = pack.ReadCell();
    char auth[64];
    pack.ReadString(auth, sizeof(auth));
    int generation = pack.ReadCell();
    int fullEpoch = pack.ReadCell();
    int attempt = pack.ReadCell();

    if (generation != g_iRecoveryGeneration || fullEpoch != g_iFullRecoveryEpoch)
    {
        return Plugin_Stop;
    }

    char key[16], currentAuth[64];
    UserIdKey(userid, key, sizeof(key));
    int pending;
    if (!g_hPendingIndividual.GetValue(key, pending))
    {
        return Plugin_Stop;
    }
    if (!g_bRoundActive || g_hFullRecoveryTimer != null || CountLivingSurvivors() == 0)
    {
        g_hPendingIndividual.Remove(key);
        RbsFfLog("Individual recovery cancelled: owner_userid=%d reason=\"round_inactive_no_living_survivor_or_full_priority\".", userid);
        return Plugin_Stop;
    }
    if (!g_hOwnerIdentity.GetString(key, currentAuth, sizeof(currentAuth)) || !StrEqual(auth, currentAuth))
    {
        g_hPendingIndividual.Remove(key);
        RbsFfLog("Individual recovery cancelled: owner_userid=%d reason=\"owner_identity_changed\".", userid);
        return Plugin_Stop;
    }

    int bot = FindOwnedReplacementBot(userid);
    if (bot <= 0)
    {
        int botUserId;
        // Keep the existing bounded wait for a late replacement event only.
        // An identified but invalid replacement must not be retried.
        if (!g_hReplacementBots.GetValue(key, botUserId) && attempt < RECOVERY_MAX_ATTEMPTS)
        {
            QueueIndividualRecovery(userid, auth, generation, fullEpoch, attempt + 1, RECOVERY_RETRY);
            return Plugin_Stop;
        }

        g_hPendingIndividual.Remove(key);
        RbsFfLog("Individual recovery cancelled: owner_userid=%d reason=\"replacement_not_identified\".", userid);
        return Plugin_Stop;
    }

    g_hPendingIndividual.Remove(key);
    if (!IsLivingSurvivor(bot))
    {
        RbsFfLog("Individual recovery cancelled: owner_userid=%d reason=\"replacement_dead\".", userid);
        return Plugin_Stop;
    }
    if (GetSurvivorCondition(bot) != 1)
    {
        RbsFfLog("Individual recovery cancelled: owner_userid=%d reason=\"replacement_already_standing\".", userid);
        return Plugin_Stop;
    }

    int before = CountSurvivors();
    int botUserId = GetClientUserId(bot);
    bool recovered = RecoverExistingSurvivor(bot);
    if (recovered && generation == g_iRecoveryGeneration && fullEpoch == g_iFullRecoveryEpoch && g_bRoundActive
        && GetClientOfUserId(botUserId) == bot && FindOwnedReplacementBot(userid) == bot)
    {
        bool healed = RestoreFullHealth(bot);
        RbsFfLog("Individual recovery %s: owner_userid=%d bot_userid=%d survivors_before=%d survivors_after=%d.",
            healed ? "completed" : "health_restoration_failed", userid, botUserId, before, CountSurvivors());
    }
    else
    {
        RbsFfLog("Individual recovery failed or interrupted: owner_userid=%d bot_userid=%d survivors_before=%d survivors_after=%d reason=\"native_failure_or_round_ownership_changed\".",
            userid, botUserId, before, CountSurvivors());
    }

    return Plugin_Stop;
}

void RequestFullRecovery(const char[] reason)
{
    if (!g_bRoundActive)
    {
        RbsFfLog("Full team recovery cancelled: trigger=\"%s\" reason=\"round_inactive\".", reason);
        return;
    }
    if (g_hFullRecoveryTimer != null)
    {
        RbsFfLog("Full team recovery request merged: trigger=\"%s\".", reason);
        DelayFullRecovery();
        return;
    }

    g_iFullRecoveryEpoch++;
    if (g_hPendingIndividual.Size > 0)
    {
        RbsFfLog("Individual recovery cancelled: count=%d reason=\"full_recovery_priority\".", g_hPendingIndividual.Size);
        g_hPendingIndividual.Clear();
    }
    g_iFullRecoveryAttempts = 0;
    RbsFfLog("Full team recovery requested: trigger=\"%s\".", reason);
    g_hFullRecoveryTimer = CreateTimer(RECOVERY_DELAY, Timer_FullRecovery, g_iRecoveryGeneration, TIMER_FLAG_NO_MAPCHANGE);
}

void DelayFullRecovery()
{
    if (g_hFullRecoveryTimer == null || !g_bRoundActive)
    {
        return;
    }
    delete g_hFullRecoveryTimer;
    g_hFullRecoveryTimer = CreateTimer(RECOVERY_DELAY, Timer_FullRecovery, g_iRecoveryGeneration, TIMER_FLAG_NO_MAPCHANGE);
}

public Action Timer_FullRecovery(Handle timer, any generation)
{
    if (timer != g_hFullRecoveryTimer)
    {
        return Plugin_Stop;
    }
    g_hFullRecoveryTimer = null;
    if (!g_bRoundActive || generation != g_iRecoveryGeneration || CountLivingSurvivors() == 0)
    {
        RbsFfLog("Full team recovery cancelled: reason=\"round_inactive_or_no_living_survivor\".");
        return Plugin_Stop;
    }

    // Wait until a punishment kick has actually left the server.
    for (int client = 1; client <= MaxClients; client++)
    {
        if (g_bPunishmentKick[client] && IsClientConnected(client))
        {
            if (g_iFullRecoveryAttempts++ < RECOVERY_MAX_ATTEMPTS)
            {
                g_hFullRecoveryTimer = CreateTimer(RECOVERY_RETRY, Timer_FullRecovery, generation, TIMER_FLAG_NO_MAPCHANGE);
            }
            else
            {
                RbsFfLog("Full team recovery cancelled: reason=\"punishment_disconnect_not_completed\".");
            }
            return Plugin_Stop;
        }
    }

    PerformFullTeamRecovery(generation);
    return Plugin_Stop;
}

void CancelRecovery(const char[] reason, bool nextRoundActive)
{
    if (g_hFullRecoveryTimer != null)
    {
        delete g_hFullRecoveryTimer;
        g_hFullRecoveryTimer = null;
        RbsFfLog("Full team recovery cancelled: reason=\"%s\".", reason);
    }
    if (g_hPendingIndividual != null && g_hPendingIndividual.Size > 0)
    {
        RbsFfLog("Individual recovery cancelled: count=%d reason=\"%s\".", g_hPendingIndividual.Size, reason);
    }
    g_iRecoveryGeneration++;
    g_iFullRecoveryEpoch++;
    g_bRoundActive = nextRoundActive;
    for (int client = 1; client <= MaxClients; client++)
    {
        ClearAllowedFfAttribution(client);
    }
    if (g_hPendingIndividual == null || g_hReplacementBots == null || g_hOwnerIdentity == null || g_hRoundGrace == null)
    {
        return;
    }
    g_hPendingIndividual.Clear();
    g_hReplacementBots.Clear();
    g_hOwnerIdentity.Clear();
    g_hRoundGrace.Clear();
    for (int client = 1; client <= MaxClients; client++)
    {
        g_iBotOwnerUserId[client] = 0;
        g_iHumanCondition[client] = 0;
        g_bPunishmentKick[client] = false;
        if (nextRoundActive)
        {
            CacheHumanIdentity(client);
        }
    }
}

// -----------------------------------------------------------------------------
// Recovery: only existing Survivor clients; no fake clients or rescue entities.
// -----------------------------------------------------------------------------

bool IsLivingSurvivor(int client)
{
    return IsSurvivor(client) && IsPlayerAlive(client);
}

int CountSurvivors()
{
    int count = 0;
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsSurvivor(client))
        {
            count++;
        }
    }
    return count;
}

int CountLivingSurvivors()
{
    int count = 0;
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsLivingSurvivor(client))
        {
            count++;
        }
    }
    return count;
}

bool RecoverExistingSurvivor(int client)
{
    if (!g_bRoundActive || !IsLivingSurvivor(client))
    {
        return false;
    }

    int userid = GetClientUserId(client);
    int condition = GetSurvivorCondition(client);
    if (condition == 1)
    {
        if (GetFeatureStatus(FeatureType_Native, "L4D_ReviveSurvivor") != FeatureStatus_Available)
        {
            RbsFfLog("Recovery revival failed: userid=%d reason=\"native_unavailable\".", userid);
            return false;
        }
        if (GetFeatureStatus(FeatureType_Native, "L4D_StopBeingRevived") == FeatureStatus_Available
            && HasEntProp(client, Prop_Send, "m_reviveOwner") && GetEntPropEnt(client, Prop_Send, "m_reviveOwner") > 0)
        {
            L4D_StopBeingRevived(client, false);
        }
        L4D_ReviveSurvivor(client);
        if (!IsLivingSurvivor(client) || GetClientOfUserId(userid) != client || GetSurvivorCondition(client) != 0)
        {
            RbsFfLog("Recovery revival failed: userid=%d reason=\"survivor_not_standing_after_native\".", userid);
            return false;
        }
    }
    return IsLivingSurvivor(client) && GetClientOfUserId(userid) == client && GetSurvivorCondition(client) == 0;
}

bool RestoreFullHealth(int client)
{
    if (!g_bRoundActive || !IsLivingSurvivor(client) || GetSurvivorCondition(client) != 0)
    {
        return false;
    }

    ClearFireHeat(client);
    SetEntityHealth(client, 100);
    if (HasEntProp(client, Prop_Send, "m_healthBuffer"))
    {
        SetEntPropFloat(client, Prop_Send, "m_healthBuffer", 0.0);
    }
    if (HasEntProp(client, Prop_Send, "m_healthBufferTime"))
    {
        SetEntPropFloat(client, Prop_Send, "m_healthBufferTime", GetGameTime());
    }
    if (HasEntProp(client, Prop_Send, "m_currentReviveCount"))
    {
        SetEntProp(client, Prop_Send, "m_currentReviveCount", 0);
    }
    if (HasEntProp(client, Prop_Send, "m_bIsOnThirdStrike"))
    {
        SetEntProp(client, Prop_Send, "m_bIsOnThirdStrike", 0);
    }
    if (HasEntProp(client, Prop_Send, "m_isGoingToDie"))
    {
        SetEntProp(client, Prop_Send, "m_isGoingToDie", 0);
    }
    if (!IsFakeClient(client))
    {
        g_iHumanCondition[client] = 0;
    }
    return true;
}

void PerformFullTeamRecovery(int generation)
{
    if (!g_bRoundActive || generation != g_iRecoveryGeneration || CountLivingSurvivors() == 0)
    {
        RbsFfLog("Full team recovery cancelled: reason=\"round_inactive_or_no_living_survivor\".");
        return;
    }

    int before = CountSurvivors(), aliveBefore = CountLivingSurvivors();
    int userids[MAXPLAYERS + 1];
    int restored = 0, revived = 0, failed = 0;

    // Freeze the living roster, not health. New/reused slots
    // must never be operated on as though they were the original clients.
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsLivingSurvivor(client))
        {
            userids[client] = GetClientUserId(client);
        }
    }

    // Revive living downed clients in place, then heal every standing
    // Survivor, including those who were already standing. Dead clients are ignored.
    for (int slot = 1; slot <= MaxClients && g_bRoundActive && generation == g_iRecoveryGeneration; slot++)
    {
        int client = GetClientOfUserId(userids[slot]);
        if (!IsLivingSurvivor(client))
        {
            continue;
        }
        if (GetSurvivorCondition(client) == 1)
        {
            if (!RecoverExistingSurvivor(client))
            {
                failed++;
                continue;
            }
            revived++;
        }
        if (!g_bRoundActive || generation != g_iRecoveryGeneration)
        {
            break;
        }
        if (RestoreFullHealth(client))
        {
            restored++;
        }
        else
        {
            failed++;
        }
    }

    RbsFfLog("Full team recovery %s: revived=%d healed=%d failures=%d survivors_before=%d survivors_after=%d living_before=%d living_after=%d.",
        (!g_bRoundActive || generation != g_iRecoveryGeneration) ? "interrupted" : (failed > 0 ? "completed_with_failures" : "completed"),
        revived, restored, failed, before, CountSurvivors(), aliveBefore, CountLivingSurvivors());
}

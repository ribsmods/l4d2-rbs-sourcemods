#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS REALISM - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. This plugin supports Left 4 Dead 2 only and requires Left4DHooks 1.151 or newer.
 * 6. Never modify shotgun weapon attributes; preserve native pellet count, damage and spread.
 * 7. Laser mode, Scope Penetration, AWP Hitkill, reusable ammo packs and M60/GL
 *    ammo-pile reserve refill belong to l4d2_rbs_weapons; do not duplicate them here.
 * 8. Never call Left4DHooks weapon-information natives until POINTER_WEAPONINFO is available.
 * 9. Do not register direct self-give commands; item requests are handled by l4d2_rbs_noob.
 * 10. Leave player outlines and last-life notifications entirely to native game behavior.
 * 11. Give mounted machine guns and miniguns full 360-degree yaw while preserving vertical aim limits.
 * 12. Staggered AI regular Special Infected cannot use either attack or deal direct/claw damage.
 *     Preserve existing human Special Infected, Tank and Witch stagger melee protection.
 * 13. All mounted guns (miniguns and mounted machine guns) instantly kill common and uncommon
 *     infected with native full-gib damage; preserve damage to all other targets.
 * 14. The M60 starts with three magazines of reserve ammo, is not discarded on empty and
 *     remains retrievable. M60 reload duration remains native; GL reload duration is 1.5s.
 *     Use l4d2_rbs_realism gamedata only for the M60 no-drop patch; restore the owned patch on unload.
 * 15. Survivor shoves must not damage or kill player Special Infected.
 *     Suppress only damage identified from the actual shove context; preserve bullets and
 *     all other damage. Smoker, Boomer, Hunter, Spitter and Jockey use the custom
 *     shove-stagger behavior: attempt an initial stagger when not already staggering; if
 *     shoved again while staggering or while a repeat is pending, queue one pending repeat
 *     and apply it as soon as the SI stagger-state check first returns false. Detect SI
 *     stagger state from shared network properties rather than the survivor-oriented
 *     L4D_IsPlayerStaggering stock. Treat the pending-repeat interval as stagger-protected
 *     for direct melee damage and SI attack buttons. Charger is excluded from all custom
 *     shove-stagger and repeat-stagger behavior; leave its native shove handling untouched.
 *     Tank retains its existing non-repeat fallback; leave Witch unchanged.
 * 16. For human survivors only, reset m_iShovePenalty to zero after a successful shove
 *     against any player Special Infected except Tank and Charger. This includes Smoker,
 *     Boomer, Hunter, Spitter and Jockey. Do not reset fatigue for Tank, Charger, Witch,
 *     common infected or other entities. Bot fatigue remains owned by RBS Bots.
 * 17. Bot attack nudges use one-second line-of-sight polling. While a living human Survivor is
 *     dominated by a regular Special Infected, check each living Survivor bot's LOS to that exact
 *     dominator every second and issue BOT_CMD_ATTACK only when that bot has clear LOS. Repeat
 *     the check while domination remains active; send no command on ticks where LOS is blocked.
 *     Start Smoker tracking directly from tongue_grab, without waiting for choke_start or tongue-owner
 *     sendprops. Independently, start the same LOS polling for a Charger from ability_use with
 *     ability_charge, even if it has not hit or grabbed a Survivor; keep checking until the Charger
 *     dies, disconnects or changes team. These are AI nudges only: do not force movement, lock
 *     targets, or override normal AI. Keep this attack behavior independent of the bot hitkill rule.
 * 18. A Survivor bot's damage instantly kills a regular Special Infected only while that SI is
 *     actively dominating a living human Survivor. The event-backed domination state includes
 *     the Smoker from tongue_grab immediately, so bots can hitkill that Smoker before choke_start or
 *     tongue-owner sendprops update. This condition does not depend on an attack command being issued
 *     or followed. Never apply this bot hitkill to unrelated SI, Tanks, Witches, human attackers or
 *     ordinary situations.
 */

// Version 1.51 - Move Weapons-owned features out of Realism.

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>

#define PLUGIN_VERSION "1.51"
#define REALISM_GAMEDATA "l4d2_rbs_realism"
#define PRIMARY_WEAPON_SLOT 0
#define M60_RESERVE_RELOADS 3
#define M60_DEFAULT_CLIP 150
#define GL_RELOAD_DURATION 1.5
#define CLASS_M60 "weapon_rifle_m60"
#define CLASS_GL "weapon_grenade_launcher"

#define TEAM_SURVIVOR 2
#define TEAM_INFECTED 3
#define MAX_ENTITY_SLOTS 2048

#define WEAPON_PATCH_RETRY_INTERVAL 1.0
#define WEAPON_VERIFY_INTERVAL 5.0
#define WITCH_STAGGER_BLOCK_DURATION 1.0
#define PENDING_STAGGER_CHECK_INTERVAL 0.1
#define BOT_ATTACK_LOS_CHECK_INTERVAL 1.0
#define FLOAT_EPSILON 0.001
#define RESTORE_WEAPON_VALUES_ON_PLUGIN_END 1

#define SPREAD_PER_SHOT          0.0
#define MAX_SPREAD               0.0
#define SPREAD_DECAY             9999.0
#define MIN_DUCKING_SPREAD       0.0
#define MIN_STANDING_SPREAD      0.0
#define MIN_IN_AIR_SPREAD        0.0
#define MAX_MOVEMENT_SPREAD      0.0
#define VERTICAL_PUNCH           0.0
#define HORIZONTAL_PUNCH         0.0

#define MOUNTED_GUN_MAX_YAW                         180.0
#define MOUNTED_GUN_MAX_PITCH                        89.0
#define MOUNTED_GUN_MIN_PITCH                       -89.0
#define MOUNTED_GUN_FIRST_PATCH_DELAY                 1.0
#define MOUNTED_GUN_SECOND_PATCH_DELAY                5.0

#define ENABLE_HORIZONTAL_PUNCH_CVAR 1

#define NUM_COMMON_FLOAT_ATTRIBUTES 9


public Plugin myinfo =
{
    name = "l4d2_rbs_realism",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

static const char g_sSpreadWeapons[][] =
{
    "weapon_pistol",
    "weapon_pistol_magnum",
    "weapon_smg",
    "weapon_smg_silenced",
    "weapon_smg_mp5",
    "weapon_rifle",
    "weapon_rifle_ak47",
    "weapon_rifle_desert",
    "weapon_rifle_sg552",
    "weapon_rifle_m60",
    "weapon_hunting_rifle",
    "weapon_sniper_military",
    "weapon_sniper_scout",
    "weapon_sniper_awp",
    "weapon_grenade_launcher"
};

static const char g_sMountedGunClasses[][] =
{
    "prop_mounted_machine_gun",
    "prop_minigun",
    "prop_minigun_l4d1"
};

static const L4D2FloatWeaponAttributes g_iCommonFloatAttributes[NUM_COMMON_FLOAT_ATTRIBUTES] =
{
    L4D2FWA_SpreadPerShot,
    L4D2FWA_MaxSpread,
    L4D2FWA_SpreadDecay,
    L4D2FWA_MinDuckingSpread,
    L4D2FWA_MinStandingSpread,
    L4D2FWA_MinInAirSpread,
    L4D2FWA_MaxMovementSpread,
    L4D2FWA_VerticalPunch,
    L4D2FWA_HorizontalPunch
};

static const float g_fCommonFloatTargets[NUM_COMMON_FLOAT_ATTRIBUTES] =
{
    SPREAD_PER_SHOT,
    MAX_SPREAD,
    SPREAD_DECAY,
    MIN_DUCKING_SPREAD,
    MIN_STANDING_SPREAD,
    MIN_IN_AIR_SPREAD,
    MAX_MOVEMENT_SPREAD,
    VERTICAL_PUNCH,
    HORIZONTAL_PUNCH
};

float g_fOriginalCommonFloat[sizeof(g_sSpreadWeapons)][NUM_COMMON_FLOAT_ATTRIBUTES];
bool g_bOriginalSpreadValuesSaved[sizeof(g_sSpreadWeapons)];

Handle g_hWeaponPatchRetryTimer = null;
Handle g_hWeaponVerifyTimer = null;
bool g_bLoggedWeaponDatabaseWait = false;

Handle g_hMountedGunPatchTimer = null;

int g_iPlayerStaggerLatchUntilTick[MAXPLAYERS + 1];
Handle g_hPendingStaggerTimer[MAXPLAYERS + 1];
bool g_bPendingStagger[MAXPLAYERS + 1];
int g_iPendingStaggerAttacker[MAXPLAYERS + 1];
float g_fPendingStaggerOrigin[MAXPLAYERS + 1][3];
int g_iPendingShoveDamageAttacker[MAXPLAYERS + 1];
int g_iPendingShoveDamageUntilTick[MAXPLAYERS + 1];
float g_fWitchStaggerUntil[MAX_ENTITY_SLOTS + 1];
int g_iWitchStaggerRef[MAX_ENTITY_SLOTS + 1];
int g_iDominationDominatorUserId[MAXPLAYERS + 1];
Handle g_hDominationLOSTimer[MAXPLAYERS + 1];
Handle g_hChargerChargeLOSTimer[MAXPLAYERS + 1];
bool g_bChargerChargeLOSTracking[MAXPLAYERS + 1];
bool g_bCommandABotAvailable;

Address g_pM60DropPatch = Address_Null;
int g_iM60DropRestoreByte;
bool g_bOwnsM60DropPatch;

int g_iM60Ref[MAX_ENTITY_SLOTS + 1];
bool g_bM60AddedClip[MAX_ENTITY_SLOTS + 1];
bool g_bM60InitialReserve[MAX_ENTITY_SLOTS + 1];
Handle g_hM60PreserveTimer = null;

float g_fOriginalGLReload;
bool g_bOriginalGLReloadSaved;

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errMax, "This plugin only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    MarkNativeAsOptional("L4D2_CommandABot");
    return APLRes_Success;
}

public void OnPluginStart()
{
    g_bCommandABotAvailable = GetFeatureStatus(FeatureType_Native, "L4D2_CommandABot") == FeatureStatus_Available;

    InitSpecialPrimaryPatches();
    HookExistingSpecialPrimaryEntities();
    g_hM60PreserveTimer = CreateTimer(1.0, Timer_UpdateM60Clips, _, TIMER_REPEAT);
    HookExistingCommonInfected();
    HookExistingClientDamage();

    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);

    HookEvent("tongue_grab", Event_SmokerTongueGrab, EventHookMode_Post);
    HookEvent("ability_use", Event_AbilityUse, EventHookMode_Post);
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
    HookEvent("player_death", Event_DominationPlayerDeath, EventHookMode_Post);
    HookEvent("player_spawn", Event_DominationPlayerSpawn, EventHookMode_Post);
    HookEvent("player_team", Event_DominationPlayerTeam, EventHookMode_Post);

    StartWeaponPatchCycle();
    QueueMountedGunPatch(MOUNTED_GUN_FIRST_PATCH_DELAY);
}


public void OnMapStart()
{
    ResetStaggerDenialStates();
    ResetDominationState();
    DiscoverExistingDominationsAndStartLOSTracking();
    StartWeaponPatchCycle();
    QueueMountedGunPatch(MOUNTED_GUN_FIRST_PATCH_DELAY);
    CreateTimer(
        MOUNTED_GUN_SECOND_PATCH_DELAY,
        Timer_MountedGunSecondPatch,
        0,
        TIMER_FLAG_NO_MAPCHANGE
    );
}

public void OnConfigsExecuted()
{
    StartWeaponPatchCycle();
}

public void OnMapEnd()
{
    ResetDominationState();
    StopMountedGunPatchTimer();
    StopWeaponPatchTimers();
    ResetStaggerDenialStates();
}

public void OnPluginEnd()
{
    ResetStaggerDenialStates();
    ResetDominationState();
    StopMountedGunPatchTimer();
    StopWeaponPatchTimers();
    delete g_hM60PreserveTimer;
    RestoreM60PickupClips();
    RestoreBinaryPatches();

#if RESTORE_WEAPON_VALUES_ON_PLUGIN_END
    if (IsWeaponDatabaseReady())
    {
        RestoreOriginalWeaponValues();
        RestoreSpecialReloadSettings();
    }
#endif
}

public void OnClientPutInServer(int client)
{
    StopDominationLOSTracking(client);
    StopChargerChargeLOSTracking(client);
    g_iDominationDominatorUserId[client] = 0;
    SDKHook(client, SDKHook_OnTakeDamage, OnSurvivorTakeDamage);
    SDKHook(client, SDKHook_OnTakeDamage, OnSpecialInfectedTakeDamage);
    HookM60Client(client);
    g_iPlayerStaggerLatchUntilTick[client] = 0;
    ClearPendingStagger(client);
    ClearPendingShoveDamage(client);
}

public void OnClientDisconnect(int client)
{
    ClearDominationForClient(client);

    g_iPlayerStaggerLatchUntilTick[client] = 0;
    ClearPendingStagger(client);
    ClearPendingShoveDamage(client);
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ResetStaggerDenialStates();
    ResetDominationState();
    StartWeaponPatchCycle();
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    ResetStaggerDenialStates();
    ResetDominationState();
}

public void Event_SmokerTongueGrab(Event event, const char[] name, bool dontBroadcast)
{
    // Start Smoker rescue polling from tongue_grab itself. Do not wait for choke_start
    // or for m_tongueOwner to replicate to the Survivor.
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
    {
        StartDominationLOSTracking(victim);
    }
}

public void Event_DominationStarted(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("victim"));
    int attacker = GetClientOfUserId(event.GetInt("userid"));

    if (!IsRealHumanSurvivor(victim))
    {
        return;
    }

    if (!IsAliveRegularSpecialInfected(attacker))
    {
        attacker = GetDominatingSpecialInfected(victim);
    }

    if (!IsAliveRegularSpecialInfected(attacker))
    {
        return;
    }

    SetDominationTarget(victim, attacker);
    if (g_iDominationDominatorUserId[victim] == GetClientUserId(attacker))
    {
        // For Smoker, tongue_grab has already started this timer. For other
        // dominations, this is the event that starts the one-second LOS checks.
        StartDominationLOSTracking(victim);
    }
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

public void Event_AbilityUse(Event event, const char[] name, bool dontBroadcast)
{
    char ability[32];
    event.GetString("ability", ability, sizeof(ability));

    if (!StrEqual(ability, "ability_charge"))
    {
        return;
    }

    int charger = GetClientOfUserId(event.GetInt("userid"));
    if (!IsAliveRegularSpecialInfected(charger)
        || L4D2_GetPlayerZombieClass(charger) != L4D2ZombieClass_Charger)
    {
        return;
    }

    // Charger charge is a separate attack trigger and needs no Survivor victim.
    // Once triggered, keep polling LOS until this Charger dies or leaves the team.
    StartChargerChargeLOSTracking(charger);
}

public void Event_DominationPlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));

    if (client > 0)
    {
        ClearDominationForClient(client);
    }
}

public void Event_DominationPlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));

    if (client > 0)
    {
            ClearDominationForClient(client);
    }
}

public void Event_DominationPlayerTeam(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));

    if (client > 0)
    {
            ClearDominationForClient(client);
    }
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
    bool changed = false;

    if (IsStaggeredSpecialInfected(client))
    {
        // Keep the existing human SI and Tank melee restrictions.
        // The stagger no-hit feature also denies both attacks for regular AI SI.
        int blockedButtons;
        if (IsTankPlayer(client))
        {
            blockedButtons = IN_ATTACK;
        }
        else if (IsFakeClient(client))
        {
            blockedButtons = IN_ATTACK | IN_ATTACK2;
        }
        else
        {
            blockedButtons = IN_ATTACK2;
        }

        if ((buttons & blockedButtons) != 0)
        {
            buttons &= ~blockedButtons;
            changed = true;
        }
    }

    UpdateMountedGunAim(client, angles);

    return changed ? Plugin_Changed : Plugin_Continue;
}

public Action L4D2_OnEntityShoved(
    int client,
    int entity,
    int weapon,
    float vecDir[3],
    bool bIsHighPounce
)
{
    if (!IsAliveSurvivor(client))
    {
        return Plugin_Continue;
    }

    // A subsequent shove against anything other than a player SI is normal:
    // first remove any still-pending SI-only fatigue increment, then stop exempting it.
    if (!IsAliveSpecialInfected(entity))
    {
        return Plugin_Continue;
    }

    // Record the real shove before the engine's damage callback. The damage hook
    // below is a safety net for shove damage applied by another plugin in this call.
    g_iPendingShoveDamageAttacker[entity] = client;
    g_iPendingShoveDamageUntilTick[entity] = GetGameTickCount() + 1;

    // This is the outer CTerrorWeapon::OnHit callback. Keep the shove context
    // for the damage hook and let the native SI shove callback complete.
    // Repeat-stagger detection is handled by L4D_OnShovedBySurvivor.
    return Plugin_Continue;
}

public Action L4D_OnShovedBySurvivor(
    int client,
    int victim,
    const float vecDir[3]
)
{
    if (!IsAliveSurvivor(client) || !IsAliveSpecialInfected(victim))
    {
        return Plugin_Continue;
    }

    // Charger is intentionally excluded from Realism's custom shove-stagger
    // system. Its native shove handling is left untouched.
    if (L4D2_GetPlayerZombieClass(victim) == L4D2ZombieClass_Charger)
    {
        return Plugin_Continue;
    }

    // Let the first shove use the game's native stagger. If this SI is already
    // staggering, remember one repeat and wait for the current stagger to end.
    if (IsRepeatStaggerSpecialInfected(victim)
        && (IsStaggeredSpecialInfected(victim) || g_bPendingStagger[victim]))
    {
        QueuePendingStagger(client, victim);
    }

    // Never block the native shove callback.
    return Plugin_Continue;
}

public void L4D_OnShovedBySurvivor_Post(
    int client,
    int victim,
    const float vecDir[3]
)
{
    ResetHumanShoveFatigueAfterSIShove(client, victim);
    ApplyShoveStaggerFallback(client, victim);
}

public void L4D_OnShovedBySurvivor_PostHandled(
    int client,
    int victim,
    const float vecDir[3]
)
{
    // The shove was intercepted by another plugin. Apply the same SI-only
    // fatigue rule after the handled callback, without touching Tank.
    ResetHumanShoveFatigueAfterSIShove(client, victim);

    // If another plugin blocked the native callback, retain Realism's
    // fallback so the shove can still produce its intended stagger.
    ApplyShoveStaggerFallback(client, victim);
}

void ApplyShoveStaggerFallback(int client, int victim)
{
    if (!IsAliveSurvivor(client) || !IsAliveSpecialInfected(victim))
    {
        return;
    }

    bool repeatClass = IsRepeatStaggerSpecialInfected(victim);
    bool tankClass = L4D2_GetPlayerZombieClass(victim) == view_as<int>(L4D2ZombieClass_Tank);

    // Regular player SI supported by the custom shove system use the same
    // initial-stagger fallback. Charger is excluded; Tank keeps its separate
    // non-repeat fallback.
    if (!repeatClass && !tankClass)
    {
        return;
    }

    // Do not interrupt an active stagger or consume a queued repeat.
    if (IsStaggeredSpecialInfected(victim) || g_bPendingStagger[victim])
    {
        return;
    }

    float sourceOrigin[3];
    GetClientAbsOrigin(client, sourceOrigin);
    L4D_StaggerPlayer(victim, client, sourceOrigin);
    LatchInitialPlayerStagger(victim);
}

void QueuePendingStagger(int attacker, int victim)
{
    if (!IsAliveSurvivor(attacker) || !IsAliveSpecialInfected(victim))
    {
        return;
    }

    // One pending repeat per SI. Further shoves update the source but do not
    // create additional queued animations or additional timers.
    g_bPendingStagger[victim] = true;
    g_iPendingStaggerAttacker[victim] = attacker;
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
            g_iPendingStaggerAttacker[victim] = 0;
        }
    }
}

public Action Timer_CheckPendingStagger(Handle timer, any userid)
{
    int victim = GetClientOfUserId(userid);
    if (victim <= 0 || victim > MaxClients)
    {
        return Plugin_Stop;
    }

    if (g_hPendingStaggerTimer[victim] != timer)
    {
        return Plugin_Stop;
    }

    if (!g_bPendingStagger[victim] || !IsRepeatStaggerSpecialInfected(victim))
    {
        g_hPendingStaggerTimer[victim] = null;
        g_bPendingStagger[victim] = false;
        g_iPendingStaggerAttacker[victim] = 0;
        return Plugin_Stop;
    }

    // Use the SI network-state check, not L4D_IsPlayerStaggering (documented
    // by Left4DHooks for Survivors). Apply the queued repeat as soon as the
    // current SI stagger ends; Charger has no separate grounded-state gate.
    if (IsSpecialInfectedCurrentlyStaggering(victim))
    {
        return Plugin_Continue;
    }

    int attacker = g_iPendingStaggerAttacker[victim];
    float sourceOrigin[3];
    for (int axis = 0; axis < 3; axis++)
    {
        sourceOrigin[axis] = g_fPendingStaggerOrigin[victim][axis];
    }

    // Clear the queue before triggering the new stagger.
    g_hPendingStaggerTimer[victim] = null;
    g_bPendingStagger[victim] = false;
    g_iPendingStaggerAttacker[victim] = 0;

    // Keep the stored shove position if the original survivor has left.
    if (!IsAliveSurvivor(attacker))
    {
        attacker = 0;
    }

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
    {
        g_iPlayerStaggerLatchUntilTick[client] = 0;
    }
}

public void L4D2_OnEntityShoved_Post(
    int client,
    int entity,
    int weapon,
    const float vecDir[3],
    bool bIsHighPounce
)
{
    if (!IsWitchEntity(entity) || entity > MAX_ENTITY_SLOTS)
    {
        return;
    }

    g_iWitchStaggerRef[entity] = EntIndexToEntRef(entity);
    g_fWitchStaggerUntil[entity] = GetGameTime() + WITCH_STAGGER_BLOCK_DURATION;
}

public void OnEntityDestroyed(int entity)
{
    if (entity <= MaxClients || entity > MAX_ENTITY_SLOTS)
    {
        return;
    }

    g_iWitchStaggerRef[entity] = INVALID_ENT_REFERENCE;
    g_fWitchStaggerUntil[entity] = 0.0;
    g_iM60Ref[entity] = 0;
    g_bM60AddedClip[entity] = false;
    g_bM60InitialReserve[entity] = false;
}

public Action OnSurvivorTakeDamage(
    int victim,
    int &attacker,
    int &inflictor,
    float &damage,
    int &damageType,
    int &weapon,
    float damageForce[3],
    float damagePosition[3],
    int damageCustom
)
{
    if (damage <= 0.0 || !IsAliveSurvivor(victim))
    {
        return Plugin_Continue;
    }

    // Stagger no-hit: deny direct/claw damage, not delayed acid or projectiles.
    // The existing stagger latch also protects against hits on the initial shove tick.
    if (IsStaggeredSpecialInfected(attacker)
        && IsDirectInfectedMeleeDamage(attacker, inflictor, weapon))
    {
        damage = 0.0;
        return Plugin_Handled;
    }

    int witch = GetWitchDamageSource(attacker, inflictor);
    if (IsWitchStaggerProtected(witch)
        && IsDirectWitchMeleeDamage(witch, inflictor))
    {
        damage = 0.0;
        return Plugin_Handled;
    }

    return Plugin_Continue;
}

public Action OnSpecialInfectedTakeDamage(
    int victim,
    int &attacker,
    int &inflictor,
    float &damage,
    int &damageType,
    int &weapon,
    float damageForce[3],
    float damagePosition[3],
    int damageCustom
)
{
    if (IsPendingShoveDamage(victim, attacker, damageType))
    {
        damage = 0.0;
        return Plugin_Handled;
    }

    if (damage <= 0.0 || !IsAliveRegularSpecialInfected(victim))
    {
        return Plugin_Continue;
    }

    // Bot hitkill is independent of BOT_CMD_ATTACK: any living Survivor bot
    // instantly kills only the regular SI currently dominating a living human Survivor.
    // Smoker tongue_grab registers this relationship directly in its event hook,
    // so the grab qualifies immediately without waiting for choke_start/sendprops.
    if (IsAliveSurvivor(attacker)
        && IsFakeClient(attacker)
        && IsDominatingRealHumanSurvivor(victim))
    {
        int dominatorHealth = GetClientHealth(victim);
        if (dominatorHealth > 0)
        {
            damage = float(dominatorHealth + 1);
            return Plugin_Changed;
        }
    }

    return Plugin_Continue;
}


public void OnEntityCreated(int entity, const char[] classname)
{
    if (entity <= MaxClients)
    {
        return;
    }

    if (entity <= MAX_ENTITY_SLOTS)
    {
        if (StrEqual(classname, CLASS_M60, false))
        {
            TrackM60Entity(entity);
        }
    }

    if (IsMountedGunClass(classname))
    {
        RequestFrame(Frame_PatchMountedGun, EntIndexToEntRef(entity));
    }

    if (StrEqual(classname, "infected", false))
    {
        SDKHook(entity, SDKHook_SpawnPost, OnCommonInfectedSpawnPost);
    }
}

public void OnCommonInfectedSpawnPost(int entity)
{
    if (entity > MaxClients && IsValidEntity(entity))
    {
        SDKHook(entity, SDKHook_OnTakeDamage, OnCommonInfectedTakeDamage);
        SDKHook(entity, SDKHook_TraceAttack, OnCommonInfectedTraceAttack);
    }
}

void QueueMountedGunPatch(float delay)
{
    StopMountedGunPatchTimer();

    g_hMountedGunPatchTimer = CreateTimer(
        delay,
        Timer_MountedGunPatch,
        0,
        TIMER_FLAG_NO_MAPCHANGE
    );
}

void StopMountedGunPatchTimer()
{
    if (g_hMountedGunPatchTimer != null)
    {
        delete g_hMountedGunPatchTimer;
        g_hMountedGunPatchTimer = null;
    }
}

public Action Timer_MountedGunPatch(Handle timer)
{
    g_hMountedGunPatchTimer = null;
    PatchAllMountedGuns();
    return Plugin_Stop;
}

public Action Timer_MountedGunSecondPatch(Handle timer)
{
    PatchAllMountedGuns();
    return Plugin_Stop;
}

public void Frame_PatchMountedGun(any data)
{
    int entity = EntRefToEntIndex(data);

    if (entity == INVALID_ENT_REFERENCE || !IsValidEntity(entity))
    {
        return;
    }

    PatchMountedGun(entity);
}

int PatchAllMountedGuns()
{
    int count = 0;

    for (int i = 0; i < sizeof(g_sMountedGunClasses); i++)
    {
        int entity = -1;

        while ((entity = FindEntityByClassname(entity, g_sMountedGunClasses[i])) != -1)
        {
            if (PatchMountedGun(entity))
            {
                count++;
            }
        }
    }

    return count;
}

bool PatchMountedGun(int entity)
{
    if (!IsValidEntity(entity))
    {
        return false;
    }

    char classname[64];

    if (!GetEntityClassname(entity, classname, sizeof(classname))
        || !IsMountedGunClass(classname))
    {
        return false;
    }

    // Mounted weapons treat MaxYaw as degrees from center:
    // 180 left plus 180 right gives full 360-degree coverage.
    DispatchKeyValueFloat(entity, "MaxYaw", MOUNTED_GUN_MAX_YAW);
    DispatchKeyValueFloat(entity, "MaxPitch", MOUNTED_GUN_MAX_PITCH);
    DispatchKeyValueFloat(entity, "MinPitch", MOUNTED_GUN_MIN_PITCH);

    SetDataFloatIfExists(entity, "m_flMaxYaw", MOUNTED_GUN_MAX_YAW);
    SetDataFloatIfExists(entity, "m_flMaxPitch", MOUNTED_GUN_MAX_PITCH);
    SetDataFloatIfExists(entity, "m_flMinPitch", MOUNTED_GUN_MIN_PITCH);

    return true;
}

void UpdateMountedGunAim(int client, const float viewAngles[3])
{
    if (!IsAliveSurvivor(client) || !IsUsingMountedGun(client))
    {
        return;
    }

    int gun = GetEntPropEnt(client, Prop_Send, "m_hUseEntity");

    if (gun <= MaxClients || !IsValidEntity(gun))
    {
        return;
    }

    char classname[64];

    if (!GetEntityClassname(gun, classname, sizeof(classname))
        || !IsMountedGunClass(classname))
    {
        return;
    }

    PatchMountedGun(gun);
    RotateMountedGunBaseToView(gun, viewAngles);
}

void RotateMountedGunBaseToView(int gun, const float viewAngles[3])
{
    float gunAngles[3];
    GetEntPropVector(gun, Prop_Send, "m_angRotation", gunAngles);

    // Rotate only yaw. Pitch is controlled by the mounted-gun pitch limits.
    gunAngles[0] = 0.0;
    gunAngles[1] = NormalizeYaw(viewAngles[1]);
    gunAngles[2] = 0.0;

    TeleportEntity(gun, NULL_VECTOR, gunAngles, NULL_VECTOR);
    SetEntPropVector(gun, Prop_Send, "m_angRotation", gunAngles);
}

bool IsUsingMountedGun(int client)
{
    return GetEntProp(client, Prop_Send, "m_usingMountedWeapon") > 0
        || GetEntProp(client, Prop_Send, "m_usingMountedGun") > 0;
}

bool SetDataFloatIfExists(int entity, const char[] prop, float value)
{
    int offset = FindDataMapInfo(entity, prop);

    if (offset == -1)
    {
        return false;
    }

    SetEntDataFloat(entity, offset, value, true);
    return true;
}

bool IsMountedGunClass(const char[] classname)
{
    for (int i = 0; i < sizeof(g_sMountedGunClasses); i++)
    {
        if (StrEqual(classname, g_sMountedGunClasses[i], false))
        {
            return true;
        }
    }

    return false;
}

float NormalizeYaw(float yaw)
{
    while (yaw > 180.0)
    {
        yaw -= 360.0;
    }

    while (yaw < -180.0)
    {
        yaw += 360.0;
    }

    return yaw;
}

void HookExistingCommonInfected()
{
    int entity = -1;
    while ((entity = FindEntityByClassname(entity, "infected")) != -1)
    {
        SDKHook(entity, SDKHook_OnTakeDamage, OnCommonInfectedTakeDamage);
        SDKHook(entity, SDKHook_TraceAttack, OnCommonInfectedTraceAttack);
    }
}

public Action OnCommonInfectedTakeDamage(
    int victim,
    int &attacker,
    int &inflictor,
    float &damage,
    int &damageType,
    int &weapon,
    float damageForce[3],
    float damagePosition[3]
)
{
    if (damage <= 0.0
        || !IsAliveSurvivor(attacker)
        || !HasEntProp(victim, Prop_Data, "m_iHealth"))
    {
        return Plugin_Continue;
    }

    int health = GetEntProp(victim, Prop_Data, "m_iHealth");
    if (health <= 0)
    {
        return Plugin_Continue;
    }

    // Mounted shots identify the gun through the inflictor or weapon entity.
    // Reassert lethal damage after native trace processing, without a second hit.
    if (IsMountedGunEntity(inflictor) || IsMountedGunEntity(weapon))
    {
        return ApplyMountedGunCommonHit(health, damage, damageType);
    }

    return Plugin_Continue;
}

public Action OnCommonInfectedTraceAttack(
    int victim,
    int &attacker,
    int &inflictor,
    float &damage,
    int &damageType,
    int &ammoType,
    int hitbox,
    int hitgroup
)
{
    if (damage <= 0.0
        || !IsAliveSurvivor(attacker)
        || !IsMountedGunEntity(inflictor)
        || !HasEntProp(victim, Prop_Data, "m_iHealth"))
    {
        return Plugin_Continue;
    }

    int health = GetEntProp(victim, Prop_Data, "m_iHealth");
    if (health <= 0)
    {
        return Plugin_Continue;
    }

    // Set the native gib flag before the game processes the hit location.
    return ApplyMountedGunCommonHit(health, damage, damageType);
}

Action ApplyMountedGunCommonHit(int health, float &damage, int &damageType)
{
    bool changed = false;
    float lethalDamage = float(health + 1);
    if (damage < lethalDamage)
    {
        damage = lethalDamage;
        changed = true;
    }

    // DMG_FULLGIB is the L4D2-specific flag supplied by Left4DHooks.
    // Keep the original damage type and attribution except for the no-gib bit.
    int gibDamageType = (damageType & ~DMG_NEVERGIB) | DMG_FULLGIB;
    if (damageType != gibDamageType)
    {
        damageType = gibDamageType;
        changed = true;
    }

    return changed ? Plugin_Changed : Plugin_Continue;
}

bool IsMountedGunEntity(int entity)
{
    if (!IsValidWeaponEntity(entity))
    {
        return false;
    }

    char classname[64];
    if (!GetEntityClassname(entity, classname, sizeof(classname)))
    {
        return false;
    }

    return IsMountedGunClass(classname);
}


void StartWeaponPatchCycle()
{
    StopWeaponPatchTimers();

    if (!IsWeaponDatabaseReady())
    {
        if (!g_bLoggedWeaponDatabaseWait)
        {
            PrintToServer("[RBS REALISM] Waiting for the Left4DHooks weapon-information database.");
            g_bLoggedWeaponDatabaseWait = true;
        }

        g_hWeaponPatchRetryTimer = CreateTimer(
            WEAPON_PATCH_RETRY_INTERVAL,
            Timer_RetryWeaponPatch,
            0,
            TIMER_FLAG_NO_MAPCHANGE
        );
        return;
    }

    g_bLoggedWeaponDatabaseWait = false;
    SaveOriginalWeaponValues();
    ApplyWeaponPatch();
    CreateWeaponVerifyTimer();
}

public Action Timer_RetryWeaponPatch(Handle timer)
{
    g_hWeaponPatchRetryTimer = null;
    StartWeaponPatchCycle();
    return Plugin_Stop;
}

void CreateWeaponVerifyTimer()
{
    if (g_hWeaponVerifyTimer != null)
    {
        delete g_hWeaponVerifyTimer;
    }

    g_hWeaponVerifyTimer = CreateTimer(
        WEAPON_VERIFY_INTERVAL,
        Timer_VerifyWeaponPatch,
        0,
        TIMER_FLAG_NO_MAPCHANGE
    );
}

public Action Timer_VerifyWeaponPatch(Handle timer)
{
    g_hWeaponVerifyTimer = null;

    if (!IsWeaponDatabaseReady())
    {
        StartWeaponPatchCycle();
        return Plugin_Stop;
    }

    if (VerifyWeaponPatch())
    {
        PrintToServer("[RBS REALISM] Weapon attributes verified.");
        return Plugin_Stop;
    }

    PrintToServer("[RBS REALISM] Weapon attributes were reset. Reapplying.");
    ApplyWeaponPatch();
    CreateWeaponVerifyTimer();
    return Plugin_Stop;
}

void StopWeaponPatchTimers()
{
    if (g_hWeaponPatchRetryTimer != null)
    {
        delete g_hWeaponPatchRetryTimer;
        g_hWeaponPatchRetryTimer = null;
    }

    if (g_hWeaponVerifyTimer != null)
    {
        delete g_hWeaponVerifyTimer;
        g_hWeaponVerifyTimer = null;
    }
}

bool IsWeaponDatabaseReady()
{
    if (GetFeatureStatus(FeatureType_Native, "L4D_GetPointer") != FeatureStatus_Available)
    {
        return false;
    }

    return L4D_GetPointer(POINTER_WEAPONINFO) != Address_Null;
}

void SaveOriginalWeaponValues()
{
    for (int weaponIndex = 0; weaponIndex < sizeof(g_sSpreadWeapons); weaponIndex++)
    {
        if (g_bOriginalSpreadValuesSaved[weaponIndex]
            || !L4D2_IsValidWeapon(g_sSpreadWeapons[weaponIndex]))
        {
            continue;
        }

        for (int attribute = 0; attribute < NUM_COMMON_FLOAT_ATTRIBUTES; attribute++)
        {
            g_fOriginalCommonFloat[weaponIndex][attribute] = L4D2_GetFloatWeaponAttribute(
                g_sSpreadWeapons[weaponIndex],
                g_iCommonFloatAttributes[attribute]
            );
        }

        g_bOriginalSpreadValuesSaved[weaponIndex] = true;
    }
}

void ApplyWeaponPatch()
{
#if ENABLE_HORIZONTAL_PUNCH_CVAR
    ConVar horizontalPunch = FindConVar("z_gun_horiz_punch");
    if (horizontalPunch != null)
    {
        horizontalPunch.IntValue = 1;
    }
#endif

    for (int weaponIndex = 0; weaponIndex < sizeof(g_sSpreadWeapons); weaponIndex++)
    {
        if (!L4D2_IsValidWeapon(g_sSpreadWeapons[weaponIndex]))
        {
            continue;
        }

        for (int attribute = 0; attribute < NUM_COMMON_FLOAT_ATTRIBUTES; attribute++)
        {
            L4D2_SetFloatWeaponAttribute(
                g_sSpreadWeapons[weaponIndex],
                g_iCommonFloatAttributes[attribute],
                g_fCommonFloatTargets[attribute]
            );
        }
    }
    ApplySpecialReloadSettings();
}

bool VerifyWeaponPatch()
{
    int checkedWeapons = 0;

    for (int weaponIndex = 0; weaponIndex < sizeof(g_sSpreadWeapons); weaponIndex++)
    {
        if (!L4D2_IsValidWeapon(g_sSpreadWeapons[weaponIndex]))
        {
            continue;
        }

        checkedWeapons++;

        for (int attribute = 0; attribute < NUM_COMMON_FLOAT_ATTRIBUTES; attribute++)
        {
            float currentValue = L4D2_GetFloatWeaponAttribute(
                g_sSpreadWeapons[weaponIndex],
                g_iCommonFloatAttributes[attribute]
            );

            if (!FloatAlmostEqual(currentValue, g_fCommonFloatTargets[attribute]))
            {
                return false;
            }
        }
    }

    return checkedWeapons > 0 && VerifySpecialReloadSettings();
}

void RestoreOriginalWeaponValues()
{
    for (int weaponIndex = 0; weaponIndex < sizeof(g_sSpreadWeapons); weaponIndex++)
    {
        if (!g_bOriginalSpreadValuesSaved[weaponIndex]
            || !L4D2_IsValidWeapon(g_sSpreadWeapons[weaponIndex]))
        {
            continue;
        }

        for (int attribute = 0; attribute < NUM_COMMON_FLOAT_ATTRIBUTES; attribute++)
        {
            L4D2_SetFloatWeaponAttribute(
                g_sSpreadWeapons[weaponIndex],
                g_iCommonFloatAttributes[attribute],
                g_fOriginalCommonFloat[weaponIndex][attribute]
            );
        }
    }
}

bool FloatAlmostEqual(float first, float second)
{
    return FloatAbs(first - second) <= FLOAT_EPSILON;
}

void HookExistingClientDamage()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client))
        {
            SDKHook(client, SDKHook_OnTakeDamage, OnSurvivorTakeDamage);
            SDKHook(client, SDKHook_OnTakeDamage, OnSpecialInfectedTakeDamage);
            HookM60Client(client);
        }
    }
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
    {
        return;
    }

    int userId = GetClientUserId(client);

    // A disconnected/dead Survivor victim no longer needs a rescue poll.
    StopDominationLOSTracking(client);
    g_iDominationDominatorUserId[client] = 0;

    // A Charger that dies, disconnects or changes team stops its charge poll.
    StopChargerChargeLOSTracking(client);

    if (userId <= 0)
    {
        return;
    }

    // If this client was dominating another human Survivor, stop that victim's poll.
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
    {
        return false;
    }

    int dominatorUserId = GetClientUserId(dominator);
    if (dominatorUserId <= 0)
    {
        return false;
    }

    if (g_iDominationDominatorUserId[victim] == dominatorUserId)
    {
        return false;
    }

    g_iDominationDominatorUserId[victim] = dominatorUserId;
    return true;
}

void StartDominationLOSTracking(int victim)
{
    if (!IsRealHumanSurvivor(victim)
        || g_iDominationDominatorUserId[victim] <= 0
        || g_hDominationLOSTimer[victim] != null)
    {
        return;
    }

    int dominator = GetClientOfUserId(g_iDominationDominatorUserId[victim]);
    if (dominator > 0
        && IsAliveRegularSpecialInfected(dominator)
        && L4D2_GetPlayerZombieClass(dominator) == L4D2ZombieClass_Charger
        && g_hChargerChargeLOSTimer[dominator] != null)
    {
        // The charge-triggered loop already polls this Charger until death.
        return;
    }

    int victimUserId = GetClientUserId(victim);
    if (victimUserId <= 0)
    {
        return;
    }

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
    {
        return;
    }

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
    {
        return Plugin_Stop;
    }

    if (g_hDominationLOSTimer[victim] != timer)
    {
        return Plugin_Stop;
    }

    int dominatorUserId = g_iDominationDominatorUserId[victim];
    int dominator = GetClientOfUserId(dominatorUserId);

    if (!IsRealHumanSurvivor(victim) || !IsAliveRegularSpecialInfected(dominator))
    {
        g_iDominationDominatorUserId[victim] = 0;
        g_hDominationLOSTimer[victim] = null;
        return Plugin_Stop;
    }

    IssueAttackOrderToVisibleSurvivorBots(dominator);
    return Plugin_Continue;
}

void StartChargerChargeLOSTracking(int charger)
{
    if (!IsAliveRegularSpecialInfected(charger)
        || L4D2_GetPlayerZombieClass(charger) != L4D2ZombieClass_Charger)
    {
        return;
    }

    if (g_hChargerChargeLOSTimer[charger] != null)
    {
        g_bChargerChargeLOSTracking[charger] = true;
        return;
    }

    int chargerUserId = GetClientUserId(charger);
    if (chargerUserId <= 0)
    {
        return;
    }

    g_bChargerChargeLOSTracking[charger] = true;

    // If this Charger has already started dominating a human Survivor,
    // replace the per-domination poll with this longer-lived charge poll.
    for (int victim = 1; victim <= MaxClients; victim++)
    {
        if (g_iDominationDominatorUserId[victim] == chargerUserId)
        {
            StopDominationLOSTracking(victim);
        }
    }

    g_hChargerChargeLOSTimer[charger] = CreateTimer(
        BOT_ATTACK_LOS_CHECK_INTERVAL,
        Timer_CheckChargerChargeLOS,
        chargerUserId,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );

    if (g_hChargerChargeLOSTimer[charger] == null)
    {
        g_bChargerChargeLOSTracking[charger] = false;
    }
}

void StopChargerChargeLOSTracking(int charger)
{
    if (charger <= 0 || charger > MaxClients)
    {
        return;
    }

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
    {
        return Plugin_Stop;
    }

    if (g_hChargerChargeLOSTimer[charger] != timer)
    {
        return Plugin_Stop;
    }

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
    {
        return;
    }

    // Recheck each living bot independently every second. Only bots with a
    // clear trace to this SI receive an attack nudge on this tick.
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsAliveSurvivor(bot) || !IsFakeClient(bot))
        {
            continue;
        }

        if (HasClearViewToEntity(bot, dominator))
        {
            L4D2_CommandABot(bot, dominator, BOT_CMD_ATTACK);
        }
    }
}

bool HasClearViewToEntity(int viewer, int target)
{
    if (!IsAliveSurvivor(viewer) || !IsAliveRegularSpecialInfected(target))
    {
        return false;
    }

    float eyePosition[3];
    float targetPosition[3];

    GetClientEyePosition(viewer, eyePosition);
    GetClientAbsOrigin(target, targetPosition);
    targetPosition[2] += 40.0;

    Handle trace = TR_TraceRayFilterEx(
        eyePosition,
        targetPosition,
        MASK_SHOT,
        RayType_EndPoint,
        TraceFilter_IgnoreViewer,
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

public bool TraceFilter_IgnoreViewer(int entity, int contentsMask, any viewer)
{
    return entity != viewer;
}

void DiscoverExistingDominationsAndStartLOSTracking()
{
    for (int victim = 1; victim <= MaxClients; victim++)
    {
        if (!IsRealHumanSurvivor(victim))
        {
            continue;
        }

        int dominator = GetDominatingSpecialInfected(victim);
        if (IsAliveRegularSpecialInfected(dominator))
        {
            SetDominationTarget(victim, dominator);
            if (g_iDominationDominatorUserId[victim] == GetClientUserId(dominator))
            {
                StartDominationLOSTracking(victim);
            }
        }
    }
}

int GetDominatingSpecialInfected(int victim)
{
    if (!IsRealHumanSurvivor(victim))
    {
        return -1;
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

    return dominator;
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
    if (IsAliveSurvivor(client) && HasEntProp(client, Prop_Send, prop))
    {
        return GetEntPropEnt(client, Prop_Send, prop);
    }

    return defaultValue;
}

bool IsDominatingRealHumanSurvivor(int dominator)
{
    if (!IsAliveRegularSpecialInfected(dominator))
    {
        return false;
    }

    int dominatorUserId = GetClientUserId(dominator);
    if (dominatorUserId <= 0)
    {
        return false;
    }

    for (int victim = 1; victim <= MaxClients; victim++)
    {
        if (g_iDominationDominatorUserId[victim] != dominatorUserId)
        {
            continue;
        }

        if (!IsRealHumanSurvivor(victim))
        {
            g_iDominationDominatorUserId[victim] = 0;
            continue;
        }

        return true;
    }

    return false;
}

bool IsRealHumanSurvivor(int client)
{
    return IsAliveSurvivor(client) && !IsFakeClient(client);
}


bool IsRepeatStaggerSpecialInfected(int client)
{
    if (!IsAliveSpecialInfected(client))
    {
        return false;
    }

    switch (L4D2_GetPlayerZombieClass(client))
    {
        case L4D2ZombieClass_Smoker,
            L4D2ZombieClass_Boomer,
            L4D2ZombieClass_Hunter,
            L4D2ZombieClass_Spitter,
            L4D2ZombieClass_Jockey:
        {
            return true;
        }
    }

    return false;
}

bool IsPendingShoveDamage(int victim, int attacker, int damageType)
{
    if (victim <= 0
        || victim > MaxClients
        || attacker <= 0
        || attacker > MaxClients
        || !IsAliveSpecialInfected(victim)
        || !IsAliveSurvivor(attacker)
        || g_iPendingShoveDamageAttacker[victim] != attacker
        || GetGameTickCount() > g_iPendingShoveDamageUntilTick[victim])
    {
        return false;
    }

    // Shove damage uses the club/slash damage family. This additional check
    // prevents the short shove-context window from suppressing firearm damage.
    return (damageType & (DMG_CLUB | DMG_SLASH)) != 0
        && (damageType & DMG_SLOWBURN) == 0;
}

void ClearPendingStagger(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    if (g_hPendingStaggerTimer[client] != null)
    {
        KillTimer(g_hPendingStaggerTimer[client]);
        g_hPendingStaggerTimer[client] = null;
    }

    g_bPendingStagger[client] = false;
    g_iPendingStaggerAttacker[client] = 0;
    for (int axis = 0; axis < 3; axis++)
    {
        g_fPendingStaggerOrigin[client][axis] = 0.0;
    }
}

void ClearPendingShoveDamage(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_iPendingShoveDamageAttacker[client] = 0;
    g_iPendingShoveDamageUntilTick[client] = 0;
}

bool IsStaggeredSpecialInfected(int client)
{
    if (!IsAliveSpecialInfected(client))
    {
        return false;
    }

    // Treat an active SI stagger, the initial stagger latch, or a queued repeat
    // stagger as protected. This closes the gap between consecutive stagger
    // animations so the SI cannot attack or deal direct melee damage while a
    // repeat stagger is already scheduled.
    return g_bPendingStagger[client]
        || g_iPlayerStaggerLatchUntilTick[client] >= GetGameTickCount()
        || IsSpecialInfectedCurrentlyStaggering(client);
}

bool IsSpecialInfectedCurrentlyStaggering(int client)
{
    if (!IsAliveSpecialInfected(client))
    {
        return false;
    }

    // Left4DHooks' L4D_IsPlayerStaggering stock checks Survivor stumble
    // activities (633-636). For player SI, use the shared stagger netprops
    // directly, following the netprop portion of that stock implementation.
    static int queuedStaggerTypeOffset = -1;
    if (queuedStaggerTypeOffset == -1)
    {
        int staggerDistOffset = FindSendPropInfo("CTerrorPlayer", "m_staggerDist");
        if (staggerDistOffset == -1)
        {
            return false;
        }
        queuedStaggerTypeOffset = staggerDistOffset + 4;
    }

    // A queued stagger direction/type means a stagger is already pending.
    if (GetEntData(client, queuedStaggerTypeOffset, 4) != -1)
    {
        return true;
    }

    // Otherwise check the active stagger timer and the distance travelled
    // from the stagger start position, as Left4DHooks does for its stock.
    if (GetGameTime() >= GetEntPropFloat(client, Prop_Send, "m_staggerTimer", 1))
    {
        return false;
    }

    float staggerStart[3];
    float currentOrigin[3];
    GetEntPropVector(client, Prop_Send, "m_staggerStart", staggerStart);
    GetEntPropVector(client, Prop_Send, "m_vecOrigin", currentOrigin);

    float staggerDistance = GetEntPropFloat(client, Prop_Send, "m_staggerDist");
    return GetVectorDistance(staggerStart, currentOrigin) <= staggerDistance;
}

void LatchInitialPlayerStagger(int client)
{
    if (IsAliveSpecialInfected(client))
    {
        g_iPlayerStaggerLatchUntilTick[client] = GetGameTickCount() + 1;
    }
}

bool IsAliveSpecialInfected(int client)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || !IsPlayerAlive(client)
        || GetClientTeam(client) != TEAM_INFECTED)
    {
        return false;
    }

    switch (L4D2_GetPlayerZombieClass(client))
    {
        case L4D2ZombieClass_Smoker,
            L4D2ZombieClass_Boomer,
            L4D2ZombieClass_Hunter,
            L4D2ZombieClass_Spitter,
            L4D2ZombieClass_Jockey,
            L4D2ZombieClass_Charger,
            L4D2ZombieClass_Tank:
        {
            return true;
        }
    }

    return false;
}

bool IsAliveRegularSpecialInfected(int client)
{
    if (!IsAliveSpecialInfected(client))
    {
        return false;
    }

    switch (L4D2_GetPlayerZombieClass(client))
    {
        case L4D2ZombieClass_Smoker,
            L4D2ZombieClass_Boomer,
            L4D2ZombieClass_Hunter,
            L4D2ZombieClass_Spitter,
            L4D2ZombieClass_Jockey,
            L4D2ZombieClass_Charger:
        {
            return true;
        }
    }

    return false;
}

bool IsTankPlayer(int client)
{
    return IsAliveSpecialInfected(client)
        && L4D2_GetPlayerZombieClass(client) == L4D2ZombieClass_Tank;
}

bool IsDirectInfectedMeleeDamage(int attacker, int inflictor, int weapon)
{
    if (inflictor == attacker || inflictor <= 0)
    {
        return true;
    }

    return IsClawEntity(inflictor) || IsClawEntity(weapon);
}

bool IsClawEntity(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }

    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrContains(classname, "_claw", false) != -1;
}

bool IsWitchEntity(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }

    char classname[32];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, "witch", false)
        || StrEqual(classname, "witch_bride", false);
}

bool IsWitchStaggerProtected(int entity)
{
    if (entity <= MaxClients
        || entity > MAX_ENTITY_SLOTS
        || !IsWitchEntity(entity)
        || g_iWitchStaggerRef[entity] != EntIndexToEntRef(entity))
    {
        return false;
    }

    return GetGameTime() <= g_fWitchStaggerUntil[entity];
}

int GetWitchDamageSource(int attacker, int inflictor)
{
    if (IsWitchEntity(attacker))
    {
        return attacker;
    }

    return IsWitchEntity(inflictor) ? inflictor : -1;
}

bool IsDirectWitchMeleeDamage(int witch, int inflictor)
{
    return inflictor <= 0
        || inflictor == witch
        || IsWitchEntity(inflictor);
}

// -------------------------------------------------------------------------
// Human survivor shove-fatigue reset after successful SI shoves.
// Mirrors the direct m_iShovePenalty reset used by RBS Bots, but only for
// human survivors and only when the shoved player SI is neither Tank nor Charger.
// -------------------------------------------------------------------------

void ResetHumanShoveFatigueAfterSIShove(int survivor, int victim)
{
    if (survivor <= 0 || survivor > MaxClients
        || !IsClientInGame(survivor)
        || IsFakeClient(survivor)
        || !IsAliveSurvivor(survivor)
        || !IsAliveSpecialInfected(victim)
        || L4D2_GetPlayerZombieClass(victim) == L4D2ZombieClass_Tank
        || L4D2_GetPlayerZombieClass(victim) == L4D2ZombieClass_Charger
        || !HasEntProp(survivor, Prop_Send, "m_iShovePenalty"))
    {
        return;
    }

    // The Witch is an entity, not a player SI, and cannot reach this forward.
    // Reset only after the native shove callback so the engine's penalty
    // increment cannot occur after this write.
    SetEntProp(survivor, Prop_Send, "m_iShovePenalty", 0);
}

void ResetStaggerDenialStates()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        g_iPlayerStaggerLatchUntilTick[client] = 0;
        ClearPendingStagger(client);
        ClearPendingShoveDamage(client);
    }

    ResetWitchStaggerStates();
}

void ResetWitchStaggerStates()
{
    for (int entity = 0; entity <= MAX_ENTITY_SLOTS; entity++)
    {
        g_iWitchStaggerRef[entity] = INVALID_ENT_REFERENCE;
        g_fWitchStaggerUntil[entity] = 0.0;
    }
}

bool IsValidWeaponEntity(int entity)
{
    return entity > MaxClients && IsValidEntity(entity);
}

bool IsAliveSurvivor(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == TEAM_SURVIVOR
        && IsPlayerAlive(client);
}

// M60 pickup reserve/no-drop behavior and grenade-launcher reload settings.

void InitSpecialPrimaryPatches()
{
    GameData gamedata = new GameData(REALISM_GAMEDATA);
    if (gamedata == null)
    {
        SetFailState("[RBS REALISM] Missing gamedata file %s.", REALISM_GAMEDATA);
        return;
    }

    Address drop = gamedata.GetAddress("CRifle_M60::PrimaryAttack");
    int dropOffset = gamedata.GetOffset("CRifle_M60::PrimaryAttack");
    if (drop == Address_Null || dropOffset <= 0)
    {
        delete gamedata;
        SetFailState("[RBS REALISM] Missing M60 no-drop signature or patch offset.");
        return;
    }

    int dropByte = LoadFromAddress(drop + view_as<Address>(dropOffset), NumberType_Int8);
    if (dropByte != 0x75 && dropByte != 0x85)
    {
        delete gamedata;
        SetFailState(
            "[RBS REALISM] M60 no-drop patch byte does not match (0x%02X). Check gamedata.",
            dropByte
        );
        return;
    }

    PatchM60Drop(gamedata);
    delete gamedata;
}

void PatchM60Drop(Handle gameData)
{
    Address baseAddress = GameConfGetAddress(gameData, "CRifle_M60::PrimaryAttack");
    if (baseAddress == Address_Null)
    {
        SetFailState("Error finding the 'CRifle_M60::PrimaryAttack' signature.");
    }

    int offset = GameConfGetOffset(gameData, "CRifle_M60::PrimaryAttack");
    if (offset == -1)
    {
        SetFailState("Invalid offset for 'CRifle_M60::PrimaryAttack'.");
    }

    Address patchAddress = baseAddress + view_as<Address>(offset);
    int currentByte = LoadFromAddress(patchAddress, NumberType_Int8);

    // Original bytes from the verified standalone patch:
    // Windows: 0x75 -> 0xEB, Linux: 0x85 -> 0x8D.
    if (currentByte == 0x75 || currentByte == 0x85)
    {
        g_pM60DropPatch = patchAddress;
        g_iM60DropRestoreByte = currentByte;
        g_bOwnsM60DropPatch = true;

        StoreToAddress(
            g_pM60DropPatch,
            currentByte == 0x75 ? 0xEB : 0x8D,
            NumberType_Int8
        );

        PrintToServer("[RBS REALISM] M60 no-drop patch applied.");
        return;
    }

    // Do not share ownership with another plugin.
    if (currentByte == 0xEB || currentByte == 0x8D)
    {
        SetFailState("[RBS REALISM] M60 no-drop patch already applied by another plugin.");
        return;
    }

    SetFailState(
        "Incorrect offset for 'CRifle_M60::PrimaryAttack' (found byte 0x%02X).",
        currentByte
    );
}


void RestoreBinaryPatches()
{
    // Restore only the M60 no-drop byte owned by this plugin instance.
    if (g_bOwnsM60DropPatch && g_pM60DropPatch != Address_Null)
    {
        StoreToAddress(g_pM60DropPatch, g_iM60DropRestoreByte, NumberType_Int8);
        g_bOwnsM60DropPatch = false;
        g_pM60DropPatch = Address_Null;
        PrintToServer("[RBS REALISM] M60 no-drop patch restored.");
    }
}

int GetM60ClipSize()
{
    if (IsWeaponDatabaseReady() && L4D2_IsValidWeapon(CLASS_M60))
    {
        int clip = L4D2_GetIntWeaponAttribute(CLASS_M60, L4D2IWA_ClipSize);
        if (clip > 0)
        {
            return clip;
        }
    }

    return M60_DEFAULT_CLIP;
}

void ApplySpecialReloadSettings()
{
    if (!IsWeaponDatabaseReady() || !L4D2_IsValidWeapon(CLASS_GL))
    {
        return;
    }

    if (!g_bOriginalGLReloadSaved)
    {
        g_fOriginalGLReload = L4D2_GetFloatWeaponAttribute(CLASS_GL, L4D2FWA_ReloadDuration);
        g_bOriginalGLReloadSaved = true;
    }

    L4D2_SetFloatWeaponAttribute(CLASS_GL, L4D2FWA_ReloadDuration, GL_RELOAD_DURATION);
}

bool VerifySpecialReloadSettings()
{
    if (!IsWeaponDatabaseReady())
    {
        return false;
    }

    return !L4D2_IsValidWeapon(CLASS_GL)
        || FloatAlmostEqual(
            L4D2_GetFloatWeaponAttribute(CLASS_GL, L4D2FWA_ReloadDuration),
            GL_RELOAD_DURATION
        );
}

void RestoreSpecialReloadSettings()
{
    if (IsWeaponDatabaseReady() && g_bOriginalGLReloadSaved && L4D2_IsValidWeapon(CLASS_GL))
    {
        L4D2_SetFloatWeaponAttribute(CLASS_GL, L4D2FWA_ReloadDuration, g_fOriginalGLReload);
    }
}

bool IsM60Entity(int entity)
{
    if (!IsValidWeaponEntity(entity))
    {
        return false;
    }
    char classname[64];
    return GetEdictClassname(entity, classname, sizeof(classname)) && StrEqual(classname, CLASS_M60, false);
}

void TrackM60Entity(int entity)
{
    if (entity <= MaxClients || entity > MAX_ENTITY_SLOTS)
    {
        return;
    }
    int ref = EntIndexToEntRef(entity);
    if (g_iM60Ref[entity] == ref)
    {
        return;
    }
    g_iM60Ref[entity] = ref;
    g_bM60AddedClip[entity] = false;
    g_bM60InitialReserve[entity] = false;
}

void HookExistingSpecialPrimaryEntities()
{
    int entity = -1;
    while ((entity = FindEntityByClassname(entity, CLASS_M60)) != -1)
    {
        TrackM60Entity(entity);

        // A late load must not refill an already-owned gun for free.
        if (entity <= MAX_ENTITY_SLOTS
            && GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity") > 0)
        {
            g_bM60InitialReserve[entity] = true;
        }
    }
}


void HookM60Client(int client)
{
    SDKHook(client, SDKHook_WeaponEquipPost, OnM60EquipPost);
    SDKHook(client, SDKHook_WeaponDropPost, OnM60DropPost);
}

void PreserveDroppedM60(int weapon)
{
    if (weapon <= MaxClients || weapon > MAX_ENTITY_SLOTS || !IsM60Entity(weapon))
    {
        return;
    }
    TrackM60Entity(weapon);
    if (!g_bM60AddedClip[weapon] && GetEntProp(weapon, Prop_Send, "m_iClip1") <= 0)
    {
        // A temporary round lets the game recognize an otherwise empty pickup.
        g_bM60AddedClip[weapon] = true;
        SetEntProp(weapon, Prop_Send, "m_iClip1", 1);
    }
}

public void OnM60DropPost(int client, int weapon)
{
    PreserveDroppedM60(weapon);
}

public void OnM60EquipPost(int client, int weapon)
{
    if (!IsAliveSurvivor(client) || weapon <= MaxClients || weapon > MAX_ENTITY_SLOTS || !IsM60Entity(weapon))
    {
        return;
    }
    TrackM60Entity(weapon);
    if (g_bM60AddedClip[weapon])
    {
        g_bM60AddedClip[weapon] = false;
        int clip = GetEntProp(weapon, Prop_Send, "m_iClip1");
        if (clip > 0)
        {
            SetEntProp(weapon, Prop_Send, "m_iClip1", clip - 1);
        }
    }
    if (!g_bM60InitialReserve[weapon])
    {
        DataPack pack = new DataPack();
        pack.WriteCell(GetClientUserId(client));
        pack.WriteCell(EntIndexToEntRef(weapon));
        RequestFrame(Frame_InitialM60Reserve, pack);
    }
}

public void Frame_InitialM60Reserve(any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();
    int client = GetClientOfUserId(pack.ReadCell());
    int weapon = EntRefToEntIndex(pack.ReadCell());
    delete pack;

    if (!IsAliveSurvivor(client)
        || !IsM60Entity(weapon)
        || weapon > MAX_ENTITY_SLOTS
        || GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT) != weapon
        || g_bM60InitialReserve[weapon])
    {
        return;
    }

    g_bM60InitialReserve[weapon] = true;
    L4D_SetReserveAmmo(client, weapon, GetM60ClipSize() * M60_RESERVE_RELOADS);
}

public Action Timer_UpdateM60Clips(Handle timer)
{
    for (int entity = MaxClients + 1; entity <= MAX_ENTITY_SLOTS; entity++)
    {
        if (g_iM60Ref[entity] == 0 || EntRefToEntIndex(g_iM60Ref[entity]) != entity
            || !IsM60Entity(entity) || GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity") != -1)
        {
            continue;
        }
        PreserveDroppedM60(entity);
    }
    return Plugin_Continue;
}

void RestoreM60PickupClips()
{
    for (int entity = MaxClients + 1; entity <= MAX_ENTITY_SLOTS; entity++)
    {
        if (!g_bM60AddedClip[entity] || g_iM60Ref[entity] == 0
            || EntRefToEntIndex(g_iM60Ref[entity]) != entity || !IsM60Entity(entity))
        {
            continue;
        }
        int clip = GetEntProp(entity, Prop_Send, "m_iClip1");
        if (clip > 0)
        {
            SetEntProp(entity, Prop_Send, "m_iClip1", clip - 1);
        }
        g_bM60AddedClip[entity] = false;
    }
}

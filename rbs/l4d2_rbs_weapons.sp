#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS WEAPONS - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in
 *    the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. This plugin supports Left 4 Dead 2 only and requires Left4DHooks 1.151
 *    or newer.
 * 6. TAB owns membership checks and preference storage for the existing
 *    TAB-controlled options. Read those options only through
 *    RBS_TAB_GetPreference.
 * 7. Human players' TAB-controlled options remain preference-gated. The
 *    documented survivor-bot defaults below are independent of TAB preferences.
 * 8. Restore only weapon attributes and binary patches owned by this plugin.
 * 9. Laser mode follows l4d2_rbs_laser: OFF, Realism or Always. Realism moves
 *    only the laser bit from the exact dropped weapon to the next primary.
 *    Always adds/removes only the laser bit and preserves other upgrade bits.
 * 10. Sniper Penetration combines the former scoped-rifle common-infected
 *     hitkill and AWP regular-Special-Infected hitkill. Tanks and Witches are
 *     excluded from AWP hitkill; no shotgun attributes or native penetration
 *     are changed.
 * 11. Ammo Pickup combines reusable incendiary/explosive ammo packs and
 *     M60/Grenade Launcher ammo-pile reserve refills. Human survivors use the
 *     TAB "ammo_pickup" preference; survivor bots always have it enabled.
 *     Preserve the pre-use clip: special-ammo pickup never fills the loaded
 *     clip; ammo-pile refill changes reserve ammo only.
 * 14. Extra Light reuses TAB's "extra_light" preference. Living players get a
 *     private ambient light while their normal flashlight is ON and the
 *     preference is enabled. Spectators use their own preference; their light
 *     does not depend on the watched player's flashlight. No separate cookie,
 *     storage, ConVar or TAB input is added.
 * 15. Extra Light remains owner-only. Living players' lights follow their own
 *     viewmodel; in-eye spectators' lights follow the observed player's eyes;
 *     free-roaming spectators (observer mode 6) follow their own camera
 *     position. Spectator lights are controlled only by the spectator's own
 *     extra_light preference. Missing preference means OFF. Living-player and
 *     spectator lights have separate entity references, update paths and cleanup.
 * 16. Migrated Realism behavior includes mounted-gun 360-degree aim and
 *     common/uncommon hit-kills, shared spread/recoil attributes, M60
 *     reserve/no-drop behavior, survivor shove protections, human SI/Tank
 *     stagger protection and Witch stagger protection.
 * 17. Reload Speed reads the numeric "reload_speed" preference from TAB.
 *     Missing, unavailable or zero values leave reload timing unchanged.
 *     Apply the value as a bonus multiplier to all base-game reloadable
 *     firearms, including the Grenade Launcher. No player-facing feedback.
 * 18. Do not gate migrated Realism features through TAB preferences.
 * 19. No player-facing messages.
 * 23. Healing Speed reads TAB "heal_speed" (0.00-4.00 in 0.25 steps).
 *     Modify only first aid kit duration for the human healer (self or ally).
 *     Restore the existing game ConVar after the action starts or is blocked.
 * 20. Break Walls reuses TAB's "break_walls" preference. On the first
 *     positive survivor hit with the preference ON, enable the existing
 *     breakable flags for that entity. OFF/missing preferences and spawn
 *     alone never alter flags; enabled access lasts for that entity.
 * 21. Background Reload reads TAB's numeric "auto_reload_delay" preference.
 *     Zero/missing disables it; 1-10 sets the weapon-switch debounce in seconds.
 *     When it expires, fill the inactive primary/secondary firearm. Finite-
 *     reserve weapons consume reserve ammo; pistols use unlimited reserve.
 *     Play ui/gift_pickup.wav only when ammunition is transferred.
 * 22. Survivor bots always use Laser Realism: transfer only the laser bit from
 *     their dropped primary to their next primary. Human players continue to
 *     use their own TAB laser_mode preference without bot settings overriding it.
 */

// Version 1.16 - Add TAB-controlled first aid kit healing speed for self and teammates.
// Version 1.15 - Separate living-player viewmodel lighting from spectator camera lighting.
// Version 1.14 - Support Extra Light in free-roaming spectator mode using the spectator's own camera position.
// Version 1.13 - Fix Extra Light for in-eye spectators by positioning the private light at the observed player's eyes.
// Version 1.12 - Add pickup sound for M60/GL ammo piles and change background reload sound.
// Version 1.11 - Always enable Ammo Pickup for survivor bots; keep human TAB preferences unchanged.
// Version 1.10 - Give survivor bots Laser Realism independently of human preferences.
// Version 1.9 - Add TAB-controlled 0-10 second background reload and consolidated preference keys.
// Version 1.8 - Fix background reload for unlimited-ammo sidearms and use a two-second debounce.
// Version 1.7 - Add five-second Halo-style background reload for human survivors.
// Version 1.6 - Add TAB-controlled survivor access to breakable walls.
// Version 1.4 - Add TAB-controlled universal firearm reload speed and own gamedata.

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <dhooks>
#include <left4dhooks>
#include <l4d2_rbs_tab>

#define PLUGIN_VERSION "1.16"

#define TEAM_SURVIVOR 2
#define TEAM_INFECTED 3

#define PRIMARY_WEAPON_SLOT 0
#define SECONDARY_WEAPON_SLOT 1
#define MAX_ENTITY_SLOTS 2048

// TAB-controlled survivor access to the supported breakable entity classes.
#define CLASS_FUNC_BREAKABLE "func_breakable"
#define CLASS_PROP_WALL_BREAKABLE "prop_wall_breakable"

#define SF_BREAK_HULK_ONLY (1 << 12)
#define SF_BREAK_MOB_ONLY  (1 << 13)

#define PROPINTER_BREAK_TANK_ONLY_BIT (1 << 17)
#define PROPINTER_BREAK_MOB_ONLY_BIT  (1 << 18)
#define PROPINTER_BREAKABLE_RESTRICTION_MASK \
    (PROPINTER_BREAK_TANK_ONLY_BIT | PROPINTER_BREAK_MOB_ONLY_BIT)

#define DAMAGE_YES_VALUE 2

#define EF_DIMLIGHT 0x004
#define EF_NODRAW   0x020
#define EFL_DONTBLOCKLOS (1 << 25)

#define AMBIENT_COLOUR "95 75 50"
#define AMBIENT_BRIGHTNESS "2"
#define AMBIENT_LIGHT_SIZE 225.0

#define RBS_LIGHT_OBSERVER_MODE_IN_EYE 4
#define RBS_LIGHT_OBSERVER_MODE_ROAMING 6

#define EXTRA_LIGHT_PREFERENCE_KEY "extra_light"
#define LASER_MODE_PREFERENCE_KEY "laser_mode"
#define RELOAD_SPEED_PREFERENCE_KEY "reload_speed"
#define HEAL_SPEED_PREFERENCE_KEY "heal_speed"
#define HEAL_SPEED_MAX_BONUS 4.0
#define SNIPER_PENETRATION_PREFERENCE_KEY "sniper_penetration"
#define AMMO_PICKUP_PREFERENCE_KEY "ammo_pickup"
#define AUTO_RELOAD_DELAY_PREFERENCE_KEY "auto_reload_delay"
#define BREAK_WALLS_PREFERENCE_KEY "break_walls"

#define LASER_MODE_OFF "false"
#define LASER_MODE_REALISM "realism"
#define LASER_MODE_ALWAYS "always"

#define UPGRADE_PACK_GAMEDATA "l4d2_unlimited_upgrade_pack"
#define UPGRADE_PACK_USE_BUFFER 127

#define CLASS_M60 "weapon_rifle_m60"
#define CLASS_GL "weapon_grenade_launcher"
#define CLASS_AMMO_PILE "weapon_ammo_spawn"

#define M60_RESERVE_RELOADS 3
#define M60_DEFAULT_CLIP 150
#define GL_DEFAULT_RESERVE 30

// This plugin owns both its reload-duration offset and M60 no-drop gamedata.
#define WEAPONS_GAMEDATA "l4d2_rbs_weapons"
#define WEAPON_PATCH_RETRY_INTERVAL 1.0
#define WEAPON_VERIFY_INTERVAL 5.0
#define BACKGROUND_RELOAD_POLL_INTERVAL 0.1
#define BACKGROUND_RELOAD_SOUND "ui/gift_pickup.wav"
#define AMMO_PILE_PICKUP_SOUND "items/itempickup.wav"
#define WITCH_STAGGER_BLOCK_DURATION 1.0
#define PLAYER_STAGGER_PENDING_TIMEOUT 5.0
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

int g_AmbientLightOwner[MAX_ENTITY_SLOTS + 1];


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

// Every base-game L4D2 firearm class supported by WeaponHandling's reload hook.
// weapon_pistol also covers the dual-pistol state.
static const char g_sReloadableWeaponClasses[][] =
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
    "weapon_pumpshotgun",
    "weapon_shotgun_chrome",
    "weapon_autoshotgun",
    "weapon_shotgun_spas",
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
bool g_bLoggedWeaponDatabaseWait;

Handle g_hMountedGunPatchTimer = null;

Address g_pM60DropPatch = Address_Null;
int g_iM60DropRestoreByte;
bool g_bOwnsM60DropPatch;

int g_iM60Ref[MAX_ENTITY_SLOTS + 1];
bool g_bM60AddedClip[MAX_ENTITY_SLOTS + 1];
bool g_bM60InitialReserve[MAX_ENTITY_SLOTS + 1];
Handle g_hM60PreserveTimer = null;
Handle g_hBackgroundReloadTimer[MAXPLAYERS + 1];
ConVar g_hFirstAidUseDuration = null;
ArrayList g_hHealingDurationStack = null;
float g_fBackgroundReloadStartedAt[MAXPLAYERS + 1];

Handle g_hReloadDurationModifier = null;
bool g_bReloadDurationHooked[MAX_ENTITY_SLOTS + 1];

int g_iPendingShoveDamageAttacker[MAXPLAYERS + 1];
int g_iPendingShoveDamageUntilTick[MAXPLAYERS + 1];
int g_iPlayerStaggerLatchUntilTick[MAXPLAYERS + 1];
bool g_bPendingPlayerStaggerProtection[MAXPLAYERS + 1];
float g_fPendingPlayerStaggerUntil[MAXPLAYERS + 1];
float g_fWitchStaggerUntil[MAX_ENTITY_SLOTS + 1];
int g_iWitchStaggerRef[MAX_ENTITY_SLOTS + 1];

enum LaserMode
{
    LaserMode_Disabled = 0,
    LaserMode_Realism,
    LaserMode_Always
};

public Plugin myinfo =
{
    name = "l4d2_rbs_weapons",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

int g_iPendingLaserWeaponRef[MAXPLAYERS + 1];
int g_iPendingLaserOwnerUserId[MAXPLAYERS + 1];

// Living-player and spectator lights never share an entity or tracking state.
int g_iSurvivorLightRef[MAXPLAYERS + 1];
int g_iSurvivorLightWeaponRef[MAXPLAYERS + 1];
int g_iSurvivorLightViewModelRef[MAXPLAYERS + 1];
int g_iSpectatorLightRef[MAXPLAYERS + 1];
float g_fSpectatorLightPosition[MAXPLAYERS + 1][3];
bool g_bSpectatorLightPositionValid[MAXPLAYERS + 1];

bool g_bClientHooksApplied[MAXPLAYERS + 1];
bool g_bLightHookApplied[MAXPLAYERS + 1];

int g_iUpgradePackCanUseCount = -1;
int g_iUpgradePackRef[MAX_ENTITY_SLOTS + 1];
bool g_bUpgradePackUsed[MAX_ENTITY_SLOTS + 1][MAXPLAYERS + 1];
bool g_bUpgradePackCountSaved[MAX_ENTITY_SLOTS + 1];
bool g_bUpgradePackCountBuffered[MAX_ENTITY_SLOTS + 1];
int g_iUpgradePackOriginalCount[MAX_ENTITY_SLOTS + 1];
int g_iUpgradePackUsesAfterBuffer[MAX_ENTITY_SLOTS + 1];

int g_iUpgradeUsePackRef[MAXPLAYERS + 1];
int g_iUpgradeUseWeaponRef[MAXPLAYERS + 1];
int g_iUpgradeUseClip[MAXPLAYERS + 1];

int g_iAmmoPileRef[MAX_ENTITY_SLOTS + 1];
bool g_bCommonInfectedHooked[MAX_ENTITY_SLOTS + 1];
bool g_bSurvivorBreakableHooked[MAX_ENTITY_SLOTS + 1];
bool g_bSurvivorBreakableAccessApplied[MAX_ENTITY_SLOTS + 1];

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, err_max, "This plugin only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    MarkNativeAsOptional("RBS_TAB_GetPreference");
    return APLRes_Success;
}

public void OnPluginStart()
{
    g_hFirstAidUseDuration = FindConVar("first_aid_kit_use_duration");
    if (g_hFirstAidUseDuration != null)
    {
        g_hHealingDurationStack = new ArrayList();
    }
    else
    {
        LogError("Healing Speed unavailable: first_aid_kit_use_duration not found.");
    }

    ResetPendingLaserTransfers();
    ResetAllUpgradeUseSnapshots();
    ResetWitchStaggerStates();
    ResetPendingShoveDamageStates();
    ResetPlayerSIStaggerProtectionStates();

    for (int client = 1; client <= MAXPLAYERS; client++)
    {
        g_iSurvivorLightRef[client] = INVALID_ENT_REFERENCE;
        g_iSurvivorLightWeaponRef[client] = INVALID_ENT_REFERENCE;
        g_iSurvivorLightViewModelRef[client] = INVALID_ENT_REFERENCE;
        g_iSpectatorLightRef[client] = INVALID_ENT_REFERENCE;
        g_bSpectatorLightPositionValid[client] = false;
    }

    PrecacheSound(BACKGROUND_RELOAD_SOUND, true);
    PrecacheSound(AMMO_PILE_PICKUP_SOUND, true);

    InitUnlimitedUpgradePacks();
    InitReloadDurationHook();
    HookExistingReloadableWeapons();
    InitSpecialPrimaryPatches();
    HookExistingSpecialPrimaryEntities();
    g_hM60PreserveTimer = CreateTimer(1.0, Timer_UpdateM60Clips, _, TIMER_REPEAT);

    HookEvent("weapon_drop", Event_WeaponDropLaser, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerSpawnWeapons, EventHookMode_Post);
    HookEvent("player_death", Event_WeaponsClientReset, EventHookMode_Post);
    HookEvent("player_team", Event_WeaponsClientReset, EventHookMode_Post);
    HookEvent("receive_upgrade", Event_ReceiveUpgrade, EventHookMode_Post);
    HookEvent("round_start", Event_WeaponsRoundStart, EventHookMode_PostNoCopy);
    HookEvent("round_end", Event_WeaponsRoundEnd, EventHookMode_PostNoCopy);

    HookExistingClients();
    HookExistingCommonInfected();
    HookExistingUpgradePacks();
    HookExistingAmmoPiles();
    HookExistingSurvivorBreakables();

    StartWeaponPatchCycle();
    QueueMountedGunPatch(MOUNTED_GUN_FIRST_PATCH_DELAY);
}

public void OnMapStart()
{
    ResetBackgroundReloadTimers();
    PrecacheSound(BACKGROUND_RELOAD_SOUND, true);
    PrecacheSound(AMMO_PILE_PICKUP_SOUND, true);
    ResetPendingLaserTransfers();
    ResetAllUpgradeUseSnapshots();
    ResetWitchStaggerStates();
    ResetPendingShoveDamageStates();
    ResetPlayerSIStaggerProtectionStates();

    HookExistingClients();
    HookExistingCommonInfected();
    HookExistingUpgradePacks();
    HookExistingAmmoPiles();
    HookExistingSurvivorBreakables();
    HookExistingReloadableWeapons();
    HookExistingSpecialPrimaryEntities();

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
    ResetBackgroundReloadTimers();
    ResetPendingLaserTransfers();
    ResetAllUpgradeUseSnapshots();
    ResetWitchStaggerStates();
    ResetPendingShoveDamageStates();
    ResetPlayerSIStaggerProtectionStates();
    DeleteAllAmbientLights();
    StopMountedGunPatchTimer();
    StopWeaponPatchTimers();
}

public void OnPluginEnd()
{
    if (g_hHealingDurationStack != null)
    {
        if (g_hHealingDurationStack.Length > 0)
        {
            g_hFirstAidUseDuration.SetFloat(view_as<float>(g_hHealingDurationStack.Get(0)), false, false);
        }
        delete g_hHealingDurationStack;
    }

    ResetBackgroundReloadTimers();
    ResetPendingLaserTransfers();
    ResetAllUpgradeUseSnapshots();
    ResetWitchStaggerStates();
    ResetPendingShoveDamageStates();
    ResetPlayerSIStaggerProtectionStates();
    DeleteAllAmbientLights();
    StopMountedGunPatchTimer();
    StopWeaponPatchTimers();
    delete g_hM60PreserveTimer;
    RestoreM60PickupClips();
    RestoreBinaryPatches();
    RestoreUpgradePackUseCounts();

#if RESTORE_WEAPON_VALUES_ON_PLUGIN_END
    if (IsWeaponDatabaseReady())
    {
        RestoreOriginalWeaponValues();
    }
#endif
}

public void Event_WeaponsRoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ResetBackgroundReloadTimers();
    ResetWitchStaggerStates();
    ResetPendingShoveDamageStates();
    ResetPlayerSIStaggerProtectionStates();
    HookExistingSurvivorBreakables();
    StartWeaponPatchCycle();
}

public void Event_WeaponsRoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    ResetBackgroundReloadTimers();
    ResetWitchStaggerStates();
    ResetPendingShoveDamageStates();
    ResetPlayerSIStaggerProtectionStates();
}

public void OnClientPutInServer(int client)
{
    CancelBackgroundReloadTimer(client);
    ClearPendingLaserTransfer(client);
    ResetUpgradeUseSnapshot(client);
    ClearPendingShoveDamage(client);
    ClearPlayerSIStaggerProtection(client);
    HookWeaponsClient(client);
}

public void OnClientDisconnect(int client)
{
    CancelBackgroundReloadTimer(client);
    ClearPendingLaserTransfer(client);
    ResetUpgradeUseSnapshot(client);
    ClearPendingShoveDamage(client);
    ClearPlayerSIStaggerProtection(client);
    DeleteSurvivorLight(client);
    DeleteSpectatorLight(client);
    g_bClientHooksApplied[client] = false;
    g_bLightHookApplied[client] = false;

    for (int entity = MaxClients + 1; entity <= MAX_ENTITY_SLOTS; entity++)
        g_bUpgradePackUsed[entity][client] = false;
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (entity <= MaxClients)
        return;

    if (entity <= MAX_ENTITY_SLOTS)
    {
        g_bSurvivorBreakableHooked[entity] = false;
        g_bSurvivorBreakableAccessApplied[entity] = false;
    }

    if (IsReloadableWeaponClass(classname))
        HookReloadableWeapon(entity);

    if (entity <= MAX_ENTITY_SLOTS && StrEqual(classname, CLASS_M60, false))
        TrackM60Entity(entity);

    if (IsMountedGunClass(classname))
        RequestFrame(Frame_PatchMountedGun, EntIndexToEntRef(entity));

    if (StrEqual(classname, "infected", false))
        SDKHook(entity, SDKHook_SpawnPost, OnCommonInfectedSpawnPost);

    if (IsUpgradeAmmoPackClass(classname))
        HookUpgradePackEntity(entity);

    if (StrEqual(classname, CLASS_AMMO_PILE, false))
        HookAmmoPileEntity(entity);

    if (IsSurvivorBreakableClass(classname))
        SDKHook(entity, SDKHook_SpawnPost, OnSurvivorBreakableSpawnPost);
}

bool IsSurvivorBreakableClass(const char[] classname)
{
    return StrEqual(classname, CLASS_FUNC_BREAKABLE, false)
        || StrEqual(classname, CLASS_PROP_WALL_BREAKABLE, false);
}

public void OnSurvivorBreakableSpawnPost(int entity)
{
    HookSurvivorBreakableDamage(entity);
}

void HookExistingSurvivorBreakables()
{
    HookExistingSurvivableBreakableClass(CLASS_FUNC_BREAKABLE);
    HookExistingSurvivableBreakableClass(CLASS_PROP_WALL_BREAKABLE);
}

void HookExistingSurvivableBreakableClass(const char[] classname)
{
    int entity = -1;

    while ((entity = FindEntityByClassname(entity, classname)) != -1)
        HookSurvivorBreakableDamage(entity);
}

void HookSurvivorBreakableDamage(int entity)
{
    if (entity <= MaxClients || entity > MAX_ENTITY_SLOTS
        || !IsValidEntity(entity) || g_bSurvivorBreakableHooked[entity])
    {
        return;
    }

    SDKHook(entity, SDKHook_OnTakeDamage, OnSurvivorBreakableTakeDamage);
    SDKHook(entity, SDKHook_TraceAttack, OnSurvivorBreakableTraceAttack);
    g_bSurvivorBreakableHooked[entity] = true;
}

public Action OnSurvivorBreakableTakeDamage(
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
        || !GetClientBooleanPreference(attacker, BREAK_WALLS_PREFERENCE_KEY))
    {
        return Plugin_Continue;
    }

    ApplySurvivorBreakableAccess(victim);
    return Plugin_Continue;
}

public Action OnSurvivorBreakableTraceAttack(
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
        || !GetClientBooleanPreference(attacker, BREAK_WALLS_PREFERENCE_KEY))
    {
        return Plugin_Continue;
    }

    ApplySurvivorBreakableAccess(victim);
    return Plugin_Continue;
}

// Enable survivor damage only after a survivor with Break walls enabled hits
// one of the two supported entity classes. Normal map health is preserved.
void ApplySurvivorBreakableAccess(int entity)
{
    if (entity <= MaxClients || entity > MAX_ENTITY_SLOTS
        || !IsValidEntity(entity) || g_bSurvivorBreakableAccessApplied[entity])
    {
        return;
    }

    char classname[64];
    if (!GetEntityClassname(entity, classname, sizeof(classname)))
        return;

    bool isFuncBreakable = StrEqual(classname, CLASS_FUNC_BREAKABLE, false);
    bool isPropWallBreakable = StrEqual(classname, CLASS_PROP_WALL_BREAKABLE, false);

    if (!isFuncBreakable && !isPropWallBreakable)
        return;

    // Ensure the entity is allowed to receive damage.
    if (HasEntProp(entity, Prop_Data, "m_takedamage"))
        SetEntProp(entity, Prop_Data, "m_takedamage", DAMAGE_YES_VALUE);

    // Both classes inherit the prop-data interaction storage. Remove only the
    // Tank-only and mob-only interaction bits; preserve every unrelated bit.
    if (HasEntProp(entity, Prop_Data, "m_iInteractions"))
    {
        int interactions = GetEntProp(entity, Prop_Data, "m_iInteractions");
        interactions &= ~PROPINTER_BREAKABLE_RESTRICTION_MASK;
        SetEntProp(entity, Prop_Data, "m_iInteractions", interactions);
    }

    if (isFuncBreakable)
    {
        // Match the Workshop VScript behavior, also clearing Tank-only for
        // this unrestricted test.
        if (HasEntProp(entity, Prop_Data, "m_breakableType"))
            SetEntProp(entity, Prop_Data, "m_breakableType", 0);

        if (HasEntProp(entity, Prop_Data, "m_spawnflags"))
        {
            int flags = GetEntProp(entity, Prop_Data, "m_spawnflags");
            flags &= ~(SF_BREAK_HULK_ONLY | SF_BREAK_MOB_ONLY);
            SetEntProp(entity, Prop_Data, "m_spawnflags", flags);
        }
    }
    else if (isPropWallBreakable)
    {
        // CPropDoorRotatingBreakable exposes this input to set its private
        // m_bBreakable member. Direct SetEntProp is not possible for that field.
        AcceptEntityInput(entity, "SetBreakable");
    }

    g_bSurvivorBreakableAccessApplied[entity] = true;
}

bool IsReloadableWeaponClass(const char[] classname)
{
    for (int i = 0; i < sizeof(g_sReloadableWeaponClasses); i++)
    {
        if (StrEqual(classname, g_sReloadableWeaponClasses[i], false))
        {
            return true;
        }
    }

    return false;
}

void HookReloadableWeapon(int weapon)
{
    if (g_hReloadDurationModifier == null
        || weapon <= MaxClients
        || weapon > MAX_ENTITY_SLOTS
        || !IsValidEntity(weapon)
        || g_bReloadDurationHooked[weapon])
    {
        return;
    }

    if (DHookEntity(g_hReloadDurationModifier, true, weapon) != INVALID_HOOK_ID)
    {
        g_bReloadDurationHooked[weapon] = true;
    }
}

void HookExistingReloadableWeapons()
{
    for (int i = 0; i < sizeof(g_sReloadableWeaponClasses); i++)
    {
        int entity = -1;
        while ((entity = FindEntityByClassname(entity, g_sReloadableWeaponClasses[i])) != -1)
        {
            HookReloadableWeapon(entity);
        }
    }
}

public void OnEntityDestroyed(int entity)
{
    if (entity <= MaxClients || entity > MAX_ENTITY_SLOTS)
        return;

    g_bCommonInfectedHooked[entity] = false;
    g_AmbientLightOwner[entity] = 0;
    g_iAmmoPileRef[entity] = INVALID_ENT_REFERENCE;

    g_iUpgradePackRef[entity] = INVALID_ENT_REFERENCE;
    g_bUpgradePackCountSaved[entity] = false;
    g_bUpgradePackCountBuffered[entity] = false;
    g_iUpgradePackOriginalCount[entity] = 0;
    g_iUpgradePackUsesAfterBuffer[entity] = 0;

    g_bReloadDurationHooked[entity] = false;
    g_iM60Ref[entity] = 0;
    g_bM60AddedClip[entity] = false;
    g_bM60InitialReserve[entity] = false;
    g_iWitchStaggerRef[entity] = INVALID_ENT_REFERENCE;
    g_fWitchStaggerUntil[entity] = 0.0;

    for (int client = 1; client <= MaxClients; client++)
        g_bUpgradePackUsed[entity][client] = false;
}

void HookExistingClients()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client))
        {
            continue;
        }

        HookWeaponsClient(client);

        if (IsAliveSurvivor(client))
        {
            RequestFrame(Frame_ApplyLaserModeToInventory, GetClientUserId(client));
        }
    }
}

void HookWeaponsClient(int client)
{
    if (client <= 0 || client > MaxClients || !IsClientInGame(client))
    {
        return;
    }

    if (!g_bClientHooksApplied[client])
    {
        SDKHook(client, SDKHook_WeaponEquipPost, OnWeaponEquipPost_Laser);
        SDKHook(client, SDKHook_WeaponSwitchPost, OnWeaponSwitchPost_BackgroundReload);
        SDKHook(client, SDKHook_WeaponEquipPost, OnM60EquipPost);
        SDKHook(client, SDKHook_WeaponDropPost, OnM60DropPost);
        SDKHook(client, SDKHook_OnTakeDamage, OnSpecialInfectedTakeDamage);
        SDKHook(client, SDKHook_OnTakeDamage, OnSurvivorTakeDamage);
        g_bClientHooksApplied[client] = true;
    }

    // Extra Light is only rendered for human clients. TAB remains responsible
    // for deciding who may change the extra_light preference.
    if (IsRealInGameClient(client) && !g_bLightHookApplied[client])
    {
        SDKHook(client, SDKHook_PreThinkPost, DoLightStuff);
        g_bLightHookApplied[client] = true;
    }
}

// -----------------------------------------------------------------------------
// Halo-style background reload for real human survivors.
// -----------------------------------------------------------------------------

void CancelBackgroundReloadTimer(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    if (g_hBackgroundReloadTimer[client] != null)
    {
        delete g_hBackgroundReloadTimer[client];
        g_hBackgroundReloadTimer[client] = null;
    }
    g_fBackgroundReloadStartedAt[client] = 0.0;
}

void ResetBackgroundReloadTimers()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        CancelBackgroundReloadTimer(client);
    }
}

public void OnWeaponSwitchPost_BackgroundReload(int client, int weapon)
{
    if (!IsRealInGameClient(client) || !IsAliveSurvivor(client)
        || !IsValidWeaponEntity(weapon))
    {
        CancelBackgroundReloadTimer(client);
        return;
    }

    // A fresh switch restarts the player's selected debounce.
    CancelBackgroundReloadTimer(client);
    int delay = GetClientIntegerPreference(client, AUTO_RELOAD_DELAY_PREFERENCE_KEY, 0, 10);
    if (delay <= 0)
    {
        return;
    }

    g_fBackgroundReloadStartedAt[client] = GetGameTime();
    g_hBackgroundReloadTimer[client] = CreateTimer(
        BACKGROUND_RELOAD_POLL_INTERVAL,
        Timer_BackgroundReload,
        GetClientUserId(client),
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );
}

public Action Timer_BackgroundReload(Handle timer, any userId)
{
    int client = GetClientOfUserId(userId);
    if (client <= 0 || client > MaxClients)
    {
        return Plugin_Stop;
    }

    // Ignore an obsolete timer if a later weapon switch already replaced it.
    if (g_hBackgroundReloadTimer[client] != timer)
    {
        return Plugin_Stop;
    }

    if (!IsRealInGameClient(client) || !IsAliveSurvivor(client))
    {
        g_hBackgroundReloadTimer[client] = null;
        g_fBackgroundReloadStartedAt[client] = 0.0;
        return Plugin_Stop;
    }

    // Read the current setting on each debounce tick. Turning Auto Reload OFF
    // cancels a pending transfer; changing its delay adjusts the same timer.
    int delay = GetClientIntegerPreference(client, AUTO_RELOAD_DELAY_PREFERENCE_KEY, 0, 10);
    if (delay <= 0)
    {
        g_hBackgroundReloadTimer[client] = null;
        g_fBackgroundReloadStartedAt[client] = 0.0;
        return Plugin_Stop;
    }

    if (GetGameTime() - g_fBackgroundReloadStartedAt[client] < float(delay))
    {
        return Plugin_Continue;
    }

    g_hBackgroundReloadTimer[client] = null;
    g_fBackgroundReloadStartedAt[client] = 0.0;

    int activeWeapon = GetEntPropEnt(client, Prop_Data, "m_hActiveWeapon");
    int primary = GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT);
    int secondary = GetPlayerWeaponSlot(client, SECONDARY_WEAPON_SLOT);
    int inactiveWeapon = -1;

    if (activeWeapon == primary)
    {
        inactiveWeapon = secondary;
    }
    else if (activeWeapon == secondary)
    {
        inactiveWeapon = primary;
    }
    else
    {
        // There is no single opposite weapon slot while holding equipment.
        return Plugin_Stop;
    }

    // GetPlayerWeaponSlot() already returns an entity from this client's
    // inventory. Do not require m_hOwnerEntity here: sidearm entities can
    // expose ownership differently from primary weapons.
    if (!IsValidWeaponEntity(inactiveWeapon)
        || !HasEntProp(inactiveWeapon, Prop_Send, "m_iClip1"))
    {
        return Plugin_Stop;
    }

    char classname[64];
    if (!GetEdictClassname(inactiveWeapon, classname, sizeof(classname))
        || !IsReloadableWeaponClass(classname))
    {
        return Plugin_Stop;
    }

    // Do not interfere with a normal reload already in progress.
    if (IsWeaponReloading(inactiveWeapon))
    {
        return Plugin_Stop;
    }

    int clip = GetEntProp(inactiveWeapon, Prop_Send, "m_iClip1");
    if (clip < 0)
    {
        return Plugin_Stop;
    }

    int maxClip = GetBackgroundReloadClipSize(inactiveWeapon, classname);
    if (maxClip <= 0 || clip >= maxClip)
    {
        return Plugin_Stop;
    }

    // L4D2 sidearms have unlimited ammunition rather than a finite reserve
    // pool. Treat that as an unlimited source so background reload works in
    // the secondary slot without decrementing a reserve-ammo value.
    bool unlimitedReserve = StrEqual(classname, "weapon_pistol", false)
        || StrEqual(classname, "weapon_pistol_magnum", false);

    int reserveAmmo = 0;
    if (!unlimitedReserve)
    {
        reserveAmmo = L4D_GetReserveAmmo(client, inactiveWeapon);
        if (reserveAmmo <= 0)
        {
            return Plugin_Stop;
        }
    }

    int transfer = maxClip - clip;
    if (!unlimitedReserve && transfer > reserveAmmo)
    {
        transfer = reserveAmmo;
    }

    if (transfer <= 0)
    {
        return Plugin_Stop;
    }

    SetEntProp(inactiveWeapon, Prop_Send, "m_iClip1", clip + transfer);
    if (!unlimitedReserve)
    {
        L4D_SetReserveAmmo(client, inactiveWeapon, reserveAmmo - transfer);
    }

    // The sound is personal and only plays when ammunition actually moved.
    EmitSoundToClient(
        client,
        BACKGROUND_RELOAD_SOUND,
        SOUND_FROM_PLAYER,
        SNDCHAN_WEAPON,
        SNDLEVEL_NORMAL
    );

    return Plugin_Stop;
}

bool IsWeaponReloading(int weapon)
{
    if (HasEntProp(weapon, Prop_Send, "m_bInReload"))
    {
        return GetEntProp(weapon, Prop_Send, "m_bInReload") != 0;
    }

    if (HasEntProp(weapon, Prop_Data, "m_bInReload"))
    {
        return GetEntProp(weapon, Prop_Data, "m_bInReload") != 0;
    }

    return false;
}

int GetBackgroundReloadClipSize(int weapon, const char[] classname)
{
    if (!IsWeaponDatabaseReady() || !L4D2_IsValidWeapon(classname))
    {
        return -1;
    }

    int clipSize = L4D2_GetIntWeaponAttribute(classname, L4D2IWA_ClipSize);
    if (clipSize <= 0)
    {
        return -1;
    }

    // Dual pistols use twice the single-pistol magazine capacity.
    if (StrEqual(classname, "weapon_pistol", false))
    {
        bool dualWielding = false;

        if (HasEntProp(weapon, Prop_Send, "m_isDualWielding"))
        {
            dualWielding = GetEntProp(weapon, Prop_Send, "m_isDualWielding") != 0;
        }
        else if (HasEntProp(weapon, Prop_Data, "m_isDualWielding"))
        {
            dualWielding = GetEntProp(weapon, Prop_Data, "m_isDualWielding") != 0;
        }

        if (dualWielding)
        {
            clipSize *= 2;
        }
    }

    return clipSize;
}

public void Event_PlayerSpawnWeapons(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client > 0)
    {
        CancelBackgroundReloadTimer(client);
        ClearPlayerSIStaggerProtection(client);
    }

    if (!IsAliveSurvivor(client))
    {
        return;
    }

    RequestFrame(Frame_ApplyLaserModeToInventory, GetClientUserId(client));
}

public void Event_WeaponsClientReset(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client > 0)
    {
        CancelBackgroundReloadTimer(client);
        ClearPlayerSIStaggerProtection(client);
    }
}

public void Frame_ApplyLaserModeToInventory(any userId)
{
    int client = GetClientOfUserId(userId);
    if (!IsAliveSurvivor(client) || GetClientLaserMode(client) != LaserMode_Always)
    {
        return;
    }

    ApplyAlwaysLaserToInventory(client);
}

// -----------------------------------------------------------------------------
// Extra Light - integrated from l4d2_rbs_light, using TAB's existing preference.
// -----------------------------------------------------------------------------

bool IsRealInGameClient(int client)
{
    return client > 0 && client <= MaxClients
        && IsClientInGame(client) && !IsFakeClient(client);
}

// Only route here. Neither implementation can modify the other's light.
public void DoLightStuff(int client)
{
    if (client <= 0 || client > MaxClients)
        return;

    if (!IsRealInGameClient(client))
    {
        DeleteSurvivorLight(client);
        DeleteSpectatorLight(client);
        return;
    }

    if (IsPlayerAlive(client))
    {
        if (g_iSpectatorLightRef[client] != INVALID_ENT_REFERENCE)
            DeleteSpectatorLight(client);

        int team = GetClientTeam(client);
        if (team == TEAM_SURVIVOR || team == 4)
            UpdateSurvivorLight(client);
        else if (g_iSurvivorLightRef[client] != INVALID_ENT_REFERENCE)
            DeleteSurvivorLight(client);
        return;
    }

    if (g_iSurvivorLightRef[client] != INVALID_ENT_REFERENCE)
        DeleteSurvivorLight(client);

    UpdateSpectatorLight(client);
}

// Living player: the original viewmodel-parented light. The engine moves it.
// Never read observer properties or manually move it with the camera.
void UpdateSurvivorLight(int client)
{
    if (!(GetEntProp(client, Prop_Data, "m_fEffects") & EF_DIMLIGHT))
    {
        DeleteSurvivorLight(client);
        return;
    }

    int viewModel = GetEntPropEnt(client, Prop_Send, "m_hViewModel");
    if (viewModel <= MaxClients || !IsValidEntity(viewModel)
        || (GetEntProp(viewModel, Prop_Data, "m_fEffects") & EF_NODRAW))
    {
        DeleteSurvivorLight(client);
        return;
    }

    // TAB is checked only while the normal flashlight is ON.
    if (!GetClientBooleanPreference(client, EXTRA_LIGHT_PREFERENCE_KEY))
    {
        DeleteSurvivorLight(client);
        return;
    }

    int light = ResolveExtraLight(g_iSurvivorLightRef[client]);
    if (light == INVALID_ENT_REFERENCE)
    {
        DeleteSurvivorLight(client);
        light = CreatePrivateAmbientLight(client);
        if (light == INVALID_ENT_REFERENCE)
            return;

        g_iSurvivorLightRef[client] = EntIndexToEntRef(light);
    }

    int weapon = GetEntPropEnt(client, Prop_Data, "m_hActiveWeapon");
    int weaponRef = weapon > MaxClients ? EntIndexToEntRef(weapon) : INVALID_ENT_REFERENCE;
    int viewModelRef = EntIndexToEntRef(viewModel);
    if (g_iSurvivorLightWeaponRef[client] == weaponRef
        && g_iSurvivorLightViewModelRef[client] == viewModelRef)
        return;

    g_iSurvivorLightWeaponRef[client] = weaponRef;
    g_iSurvivorLightViewModelRef[client] = viewModelRef;

    SetVariantString("!activator");
    AcceptEntityInput(light, "SetParent", viewModel);
    TeleportEntity(light, view_as<float>({0.0, 0.0, 0.0}), NULL_VECTOR, NULL_VECTOR);
}

// Spectator: independent, unparented camera light. Never inspect any normal
// flashlight, weapon or viewmodel. The preference belongs to the spectator.
void UpdateSpectatorLight(int client)
{
    int mode = GetEntProp(client, Prop_Send, "m_iObserverMode");
    int cameraClient;

    if (mode == RBS_LIGHT_OBSERVER_MODE_ROAMING)
    {
        cameraClient = client;
    }
    else if (mode == RBS_LIGHT_OBSERVER_MODE_IN_EYE)
    {
        cameraClient = GetEntPropEnt(client, Prop_Send, "m_hObserverTarget");
        if (cameraClient <= 0 || cameraClient > MaxClients || !IsClientInGame(cameraClient))
        {
            DeleteSpectatorLight(client);
            return;
        }
    }
    else
    {
        DeleteSpectatorLight(client);
        return;
    }

    if (!GetClientBooleanPreference(client, EXTRA_LIGHT_PREFERENCE_KEY))
    {
        DeleteSpectatorLight(client);
        return;
    }

    int light = ResolveExtraLight(g_iSpectatorLightRef[client]);
    if (light == INVALID_ENT_REFERENCE)
    {
        DeleteSpectatorLight(client);
        light = CreatePrivateAmbientLight(client);
        if (light == INVALID_ENT_REFERENCE)
            return;

        g_iSpectatorLightRef[client] = EntIndexToEntRef(light);
    }

    float position[3];
    GetClientEyePosition(cameraClient, position);
    if (g_bSpectatorLightPositionValid[client]
        && position[0] == g_fSpectatorLightPosition[client][0]
        && position[1] == g_fSpectatorLightPosition[client][1]
        && position[2] == g_fSpectatorLightPosition[client][2])
        return;

    TeleportEntity(light, position, NULL_VECTOR, NULL_VECTOR);
    for (int axis = 0; axis < 3; axis++)
        g_fSpectatorLightPosition[client][axis] = position[axis];
    g_bSpectatorLightPositionValid[client] = true;
}

// Shared entity construction only: same appearance and owner-only visibility.
int CreatePrivateAmbientLight(int client)
{
    int light = CreateEntityByName("light_dynamic");
    if (light == -1 || light > MAX_ENTITY_SLOTS)
    {
        if (light != -1)
            RemoveEntity(light);
        return INVALID_ENT_REFERENCE;
    }

    DispatchKeyValue(light, "brightness", AMBIENT_BRIGHTNESS);
    DispatchKeyValueFloat(light, "distance", AMBIENT_LIGHT_SIZE);
    DispatchKeyValue(light, "style", "-1");
    DispatchKeyValue(light, "_light", AMBIENT_COLOUR);
    DispatchKeyValue(light, "spawnflags", "0");
    DispatchSpawn(light);
    AcceptEntityInput(light, "TurnOn");
    SetNoLOSBlock(light);

    g_AmbientLightOwner[light] = client;
    SDKHook(light, SDKHook_SetTransmit, HideAmbientLightFromOthers);
    return light;
}

int ResolveExtraLight(int ref)
{
    if (ref == 0 || ref == INVALID_ENT_REFERENCE)
        return INVALID_ENT_REFERENCE;

    return EntRefToEntIndex(ref);
}

void DeleteSurvivorLight(int client)
{
    int light = ResolveExtraLight(g_iSurvivorLightRef[client]);
    g_iSurvivorLightRef[client] = INVALID_ENT_REFERENCE;
    g_iSurvivorLightWeaponRef[client] = INVALID_ENT_REFERENCE;
    g_iSurvivorLightViewModelRef[client] = INVALID_ENT_REFERENCE;
    if (light != INVALID_ENT_REFERENCE)
        RemoveEntity(light);
}

void DeleteSpectatorLight(int client)
{
    int light = ResolveExtraLight(g_iSpectatorLightRef[client]);
    g_iSpectatorLightRef[client] = INVALID_ENT_REFERENCE;
    g_bSpectatorLightPositionValid[client] = false;
    if (light != INVALID_ENT_REFERENCE)
        RemoveEntity(light);
}

public Action HideAmbientLightFromOthers(int entity, int client)
{
    if (entity > 0 && entity <= MAX_ENTITY_SLOTS
        && g_AmbientLightOwner[entity] == client)
    {
        return Plugin_Continue;
    }

    return Plugin_Handled;
}

void DeleteAllAmbientLights()
{
    for (int client = 1; client <= MAXPLAYERS; client++)
    {
        DeleteSurvivorLight(client);
        DeleteSpectatorLight(client);
    }
}

void SetNoLOSBlock(int entity)
{
    if (!IsValidEntity(entity) || !HasEntProp(entity, Prop_Data, "m_iEFlags"))
    {
        return;
    }

    int flags = GetEntProp(entity, Prop_Data, "m_iEFlags");
    flags |= EFL_DONTBLOCKLOS;
    SetEntProp(entity, Prop_Data, "m_iEFlags", flags);
}

// -----------------------------------------------------------------------------
// TAB preference access
// -----------------------------------------------------------------------------

bool IsPreferenceClient(int client)
{
    return client > 0 && client <= MaxClients && IsClientInGame(client);
}

float GetClientFloatPreference(int client, const char[] preference)
{
    if (!IsPreferenceClient(client)
        || GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference") != FeatureStatus_Available)
    {
        return 0.0;
    }

    char value[32];
    if (!RBS_TAB_GetPreference(client, preference, value, sizeof(value)))
    {
        return 0.0;
    }

    float result;
    if (StringToFloatEx(value, result) <= 0 || !(result > 0.0))
    {
        return 0.0;
    }

    return result;
}

// The Left4DHooks pre/post forwards scope the native game ConVar to a single
// StartAction invocation. This affects self-healing and healing a teammate,
// without modifying other backpack items or the healing animation.
public Action L4D2_BackpackItem_StartAction(int client, int entity, any type)
{
    if (view_as<L4D2WeaponId>(type) != L4D2WeaponId_FirstAidKit
        || g_hHealingDurationStack == null)
    {
        return Plugin_Continue;
    }

    float current = g_hFirstAidUseDuration.FloatValue;
    // Preserve the outer baseline if another StartAction is nested.
    float baseline = g_hHealingDurationStack.Length == 0 ? current
        : view_as<float>(g_hHealingDurationStack.Get(0));
    g_hHealingDurationStack.Push(current);

    float bonus = 0.0;
    if (IsAliveSurvivor(client) && !IsFakeClient(client))
    {
        bonus = GetClientFloatPreference(client, HEAL_SPEED_PREFERENCE_KEY);
        if (!(bonus <= HEAL_SPEED_MAX_BONUS))
        {
            bonus = HEAL_SPEED_MAX_BONUS;
        }
    }

    float duration = baseline / (1.0 + bonus);
    if (duration != current)
    {
        g_hFirstAidUseDuration.SetFloat(duration, false, false);
    }
    return Plugin_Continue;
}

void RestoreHealingActionDuration(any type)
{
    if (view_as<L4D2WeaponId>(type) != L4D2WeaponId_FirstAidKit
        || g_hHealingDurationStack == null || g_hHealingDurationStack.Length == 0)
    {
        return;
    }

    int last = g_hHealingDurationStack.Length - 1;
    float previous = view_as<float>(g_hHealingDurationStack.Get(last));
    g_hHealingDurationStack.Erase(last);
    if (g_hFirstAidUseDuration.FloatValue != previous)
    {
        g_hFirstAidUseDuration.SetFloat(previous, false, false);
    }
}

public void L4D2_BackpackItem_StartAction_Post(int client, int entity, any type)
{
    RestoreHealingActionDuration(type);
}

public void L4D2_BackpackItem_StartAction_PostHandled(int client, int entity, any type)
{
    RestoreHealingActionDuration(type);
}

float GetClientReloadSpeedBonus(int client)
{
    return GetClientFloatPreference(client, RELOAD_SPEED_PREFERENCE_KEY);
}

public MRESReturn OnReloadDurationModifier(int weapon, Handle hReturn)
{
    int client = GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity");
    float speedBonus = GetClientReloadSpeedBonus(client);

    if (!(speedBonus > 0.0))
    {
        return MRES_Ignored;
    }

    float reloadModifier = DHookGetReturn(hReturn);
    if (!(reloadModifier > 0.0))
    {
        return MRES_Ignored;
    }

    // TAB supplies the bonus (for example, 0.90 = 90% faster).
    // Divide the game's reload-duration modifier by 1 + bonus.
    DHookSetReturn(hReturn, reloadModifier / (1.0 + speedBonus));
    return MRES_Override;
}

int GetClientIntegerPreference(int client, const char[] preference, int minimum, int maximum)
{
    if (!IsPreferenceClient(client)
        || GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference") != FeatureStatus_Available)
    {
        return 0;
    }

    char value[24];
    if (!RBS_TAB_GetPreference(client, preference, value, sizeof(value)))
    {
        return 0;
    }

    int result = StringToInt(value);
    char normalizedValue[16];
    IntToString(result, normalizedValue, sizeof(normalizedValue));
    if (result < minimum || result > maximum || !StrEqual(value, normalizedValue, false))
    {
        return 0;
    }

    return result;
}

bool GetClientBooleanPreference(int client, const char[] preference)
{
    if (!IsPreferenceClient(client)
        || GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference") != FeatureStatus_Available)
    {
        return false;
    }

    char value[24];
    if (!RBS_TAB_GetPreference(client, preference, value, sizeof(value)))
    {
        return false;
    }

    // Only explicit affirmative values enable an option.
    return StrEqual(value, "true", false)
        || StrEqual(value, "on", false)
        || StrEqual(value, "1", false);
}

bool IsAmmoPickupEnabled(int client)
{
    if (!IsAliveSurvivor(client))
    {
        return false;
    }

    // Survivor bots always receive Ammo Pickup. Human players remain governed
    // by their own member-gated TAB preference.
    if (IsFakeClient(client))
    {
        return true;
    }

    return GetClientBooleanPreference(client, AMMO_PICKUP_PREFERENCE_KEY);
}

LaserMode GetClientLaserMode(int client)
{
    // Survivor bots always use the original Realism transfer behavior.
    // Never read or inherit a human player's custom TAB laser preference.
    if (client > 0 && client <= MaxClients
        && IsClientInGame(client) && IsFakeClient(client)
        && GetClientTeam(client) == TEAM_SURVIVOR)
    {
        return LaserMode_Realism;
    }

    if (!IsPreferenceClient(client)
        || GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference") != FeatureStatus_Available)
    {
        return LaserMode_Disabled;
    }

    char value[24];
    if (!RBS_TAB_GetPreference(client, LASER_MODE_PREFERENCE_KEY, value, sizeof(value)))
    {
        return LaserMode_Disabled;
    }

    if (StrEqual(value, LASER_MODE_REALISM, false))
    {
        return LaserMode_Realism;
    }

    if (StrEqual(value, LASER_MODE_ALWAYS, false))
    {
        return LaserMode_Always;
    }

    if (StrEqual(value, LASER_MODE_OFF, false) || StrEqual(value, "0", false))
    {
        return LaserMode_Disabled;
    }

    return LaserMode_Disabled;
}

// -----------------------------------------------------------------------------
// Laser mode - same ownership and transfer behavior as l4d2_rbs_laser.
// -----------------------------------------------------------------------------

public void Event_WeaponDropLaser(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    int droppedWeapon = event.GetInt("propid");

    if (!IsSurvivorClient(client) || !IsValidWeaponEntity(droppedWeapon)
        || !HasEntProp(droppedWeapon, Prop_Send, "m_upgradeBitVec"))
    {
        return;
    }

    LaserMode mode = GetClientLaserMode(client);

    if (mode == LaserMode_Disabled)
    {
        ClearPendingLaserTransfer(client);
        return;
    }

    if (mode == LaserMode_Always)
    {
        SetWeaponLaserEnabled(droppedWeapon, false);
        ClearPendingLaserTransferForWeapon(droppedWeapon);
        return;
    }

    if (!IsAliveSurvivor(client))
    {
        return;
    }

    int droppedUpgrades = GetEntProp(droppedWeapon, Prop_Send, "m_upgradeBitVec");
    if (!(droppedUpgrades & L4D2_WEPUPGFLAG_LASER))
    {
        return;
    }

    g_iPendingLaserWeaponRef[client] = EntIndexToEntRef(droppedWeapon);
    g_iPendingLaserOwnerUserId[client] = GetClientUserId(client);
}

public void OnWeaponEquipPost_Laser(int client, int weapon)
{
    if (client <= 0 || client > MaxClients || !IsClientInGame(client)
        || !IsValidWeaponEntity(weapon))
    {
        return;
    }

    ClearPendingLaserTransferForWeapon(weapon);

    if (!IsAliveSurvivor(client))
    {
        return;
    }

    LaserMode mode = GetClientLaserMode(client);

    if (mode == LaserMode_Disabled)
    {
        ClearPendingLaserTransfer(client);
        return;
    }

    if (mode == LaserMode_Always)
    {
        ClearPendingLaserTransfer(client);
        ApplyAlwaysLaserToInventory(client);
        return;
    }

    if (GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT) == weapon)
    {
        TryTransferPendingLaserSight(client, weapon);
    }
}

void ApplyAlwaysLaserToInventory(int client)
{
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    for (int slot = 0; slot <= 1; slot++)
    {
        int weapon = GetPlayerWeaponSlot(client, slot);
        if (IsValidWeaponEntity(weapon))
        {
            SetWeaponLaserEnabled(weapon, true);
        }
    }
}

bool SetWeaponLaserEnabled(int weapon, bool enabled)
{
    if (!IsValidWeaponEntity(weapon)
        || !HasEntProp(weapon, Prop_Send, "m_upgradeBitVec"))
    {
        return false;
    }

    int upgrades = GetEntProp(weapon, Prop_Send, "m_upgradeBitVec");
    int updated = enabled
        ? (upgrades | L4D2_WEPUPGFLAG_LASER)
        : (upgrades & ~L4D2_WEPUPGFLAG_LASER);

    if (updated == upgrades)
    {
        return true;
    }

    SetEntProp(weapon, Prop_Send, "m_upgradeBitVec", updated);
    return (GetEntProp(weapon, Prop_Send, "m_upgradeBitVec") & L4D2_WEPUPGFLAG_LASER)
        == (enabled ? L4D2_WEPUPGFLAG_LASER : 0);
}

void TryTransferPendingLaserSight(int client, int newPrimary)
{
    if (!IsAliveSurvivor(client)
        || g_iPendingLaserWeaponRef[client] == INVALID_ENT_REFERENCE)
    {
        return;
    }

    int ownerUserId = g_iPendingLaserOwnerUserId[client];
    if (ownerUserId <= 0 || GetClientUserId(client) != ownerUserId)
    {
        ClearPendingLaserTransfer(client);
        return;
    }

    int droppedWeapon = EntRefToEntIndex(g_iPendingLaserWeaponRef[client]);
    if (!IsValidWeaponEntity(droppedWeapon)
        || droppedWeapon == newPrimary
        || !HasEntProp(droppedWeapon, Prop_Send, "m_hOwnerEntity")
        || GetEntPropEnt(droppedWeapon, Prop_Send, "m_hOwnerEntity") != -1
        || !HasEntProp(droppedWeapon, Prop_Send, "m_upgradeBitVec"))
    {
        ClearPendingLaserTransfer(client);
        return;
    }

    int sourceUpgrades = GetEntProp(droppedWeapon, Prop_Send, "m_upgradeBitVec");
    if (!(sourceUpgrades & L4D2_WEPUPGFLAG_LASER))
    {
        ClearPendingLaserTransfer(client);
        return;
    }

    if (!IsValidWeaponEntity(newPrimary)
        || GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT) != newPrimary
        || !HasEntProp(newPrimary, Prop_Send, "m_hOwnerEntity")
        || GetEntPropEnt(newPrimary, Prop_Send, "m_hOwnerEntity") != client
        || !HasEntProp(newPrimary, Prop_Send, "m_upgradeBitVec"))
    {
        return;
    }

    int targetUpgrades = GetEntProp(newPrimary, Prop_Send, "m_upgradeBitVec");
    if (targetUpgrades & L4D2_WEPUPGFLAG_LASER)
    {
        ClearPendingLaserTransfer(client);
        return;
    }

    SetEntProp(
        droppedWeapon,
        Prop_Send,
        "m_upgradeBitVec",
        sourceUpgrades & ~L4D2_WEPUPGFLAG_LASER
    );
    SetEntProp(
        newPrimary,
        Prop_Send,
        "m_upgradeBitVec",
        targetUpgrades | L4D2_WEPUPGFLAG_LASER
    );

    int verifiedSource = GetEntProp(droppedWeapon, Prop_Send, "m_upgradeBitVec");
    int verifiedTarget = GetEntProp(newPrimary, Prop_Send, "m_upgradeBitVec");

    if (!(verifiedSource & L4D2_WEPUPGFLAG_LASER)
        && (verifiedTarget & L4D2_WEPUPGFLAG_LASER))
    {
        ClearPendingLaserTransfer(client);
        return;
    }

    SetEntProp(droppedWeapon, Prop_Send, "m_upgradeBitVec", sourceUpgrades);
    SetEntProp(newPrimary, Prop_Send, "m_upgradeBitVec", targetUpgrades);
}

void ClearPendingLaserTransfer(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_iPendingLaserWeaponRef[client] = INVALID_ENT_REFERENCE;
    g_iPendingLaserOwnerUserId[client] = 0;
}

void ResetPendingLaserTransfers()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ClearPendingLaserTransfer(client);
    }
}

void ClearPendingLaserTransferForWeapon(int weapon)
{
    if (!IsValidWeaponEntity(weapon))
    {
        return;
    }

    int weaponRef = EntIndexToEntRef(weapon);
    for (int client = 1; client <= MaxClients; client++)
    {
        if (g_iPendingLaserWeaponRef[client] == weaponRef)
        {
            ClearPendingLaserTransfer(client);
        }
    }
}

// -----------------------------------------------------------------------------
// Scope penetration and AWP hitkill
// -----------------------------------------------------------------------------

void HookExistingCommonInfected()
{
    int entity = -1;
    while ((entity = FindEntityByClassname(entity, "infected")) != -1)
    {
        HookCommonInfectedDamage(entity);
    }
}

void HookCommonInfectedDamage(int entity)
{
    if (entity <= MaxClients || entity > MAX_ENTITY_SLOTS
        || !IsValidEntity(entity) || g_bCommonInfectedHooked[entity])
    {
        return;
    }

    SDKHook(entity, SDKHook_OnTakeDamage, OnCommonInfectedTakeDamage);
    SDKHook(entity, SDKHook_TraceAttack, OnCommonInfectedTraceAttack);
    g_bCommonInfectedHooked[entity] = true;
}

public void OnCommonInfectedSpawnPost(int entity)
{
    HookCommonInfectedDamage(entity);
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
        return Plugin_Continue;

    // Mounted miniguns and machine guns kill common/uncommon infected with
    // native full-gib damage. Other damage sources retain their normal path.
    if (IsMountedGunEntity(inflictor) || IsMountedGunEntity(weapon))
        return ApplyMountedGunCommonHit(health, damage, damageType);

    if (!GetClientBooleanPreference(attacker, SNIPER_PENETRATION_PREFERENCE_KEY)
        || !IsScopedRifleWeapon(weapon))
    {
        return Plugin_Continue;
    }

    // Reassert lethal damage after native trace/penetration processing.
    // Preserve native damage attribution and never reduce an already lethal hit.
    float lethalDamage = float(health + 1);
    if (damage >= lethalDamage)
        return Plugin_Continue;

    damage = lethalDamage;
    return Plugin_Changed;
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
        return Plugin_Continue;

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
        return false;

    char classname[64];
    if (!GetEntityClassname(entity, classname, sizeof(classname)))
        return false;

    return IsMountedGunClass(classname);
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

    if (damage <= 0.0
        || !IsAliveRegularSpecialInfected(victim)
        || !IsAliveSurvivor(attacker)
        || !GetClientBooleanPreference(attacker, SNIPER_PENETRATION_PREFERENCE_KEY)
        || !IsAwpWeapon(weapon))
    {
        return Plugin_Continue;
    }

    int health = GetClientHealth(victim);
    if (health <= 0)
    {
        return Plugin_Continue;
    }

    // Regular SI only: IsAliveRegularSpecialInfected excludes Tank.
    // Witches are entities, not player SI clients, and are never hooked here.
    damage = float(health + 1);
    return Plugin_Changed;
}

bool IsScopedRifleWeapon(int weapon)
{
    if (!IsValidWeaponEntity(weapon))
    {
        return false;
    }

    char classname[64];
    if (!GetEdictClassname(weapon, classname, sizeof(classname)))
    {
        return false;
    }

    return StrEqual(classname, "weapon_hunting_rifle", false)
        || StrEqual(classname, "weapon_sniper_military", false)
        || StrEqual(classname, "weapon_sniper_scout", false)
        || StrEqual(classname, "weapon_sniper_awp", false);
}

bool IsAwpWeapon(int weapon)
{
    if (!IsValidWeaponEntity(weapon))
    {
        return false;
    }

    char classname[64];
    return GetEdictClassname(weapon, classname, sizeof(classname))
        && StrEqual(classname, "weapon_sniper_awp", false);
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

bool IsAliveSpecialInfected(int client)
{
    if (client <= 0 || client > MaxClients || !IsClientInGame(client)
        || !IsPlayerAlive(client) || GetClientTeam(client) != TEAM_INFECTED)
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

// -----------------------------------------------------------------------------
// Migrated Realism survivor shove and Witch stagger protections.
// -----------------------------------------------------------------------------

public Action L4D2_OnEntityShoved(
    int client,
    int entity,
    int weapon,
    float vecDir[3],
    bool bIsHighPounce
)
{
    if (!IsAliveSurvivor(client) || !IsAliveSpecialInfected(entity))
        return Plugin_Continue;

    // Remember only the real shove context; the damage hook also checks damage
    // flags so this short window cannot suppress bullets or slow-burn damage.
    g_iPendingShoveDamageAttacker[entity] = client;
    g_iPendingShoveDamageUntilTick[entity] = GetGameTickCount() + 1;
    return Plugin_Continue;
}

public Action L4D_OnShovedBySurvivor(int client, int victim, const float vecDir[3])
{
    if (!IsAliveSurvivor(client)
        || !IsPlayerSIStaggerProtectionTarget(victim)
        || !IsRepeatStaggerPlayerSI(victim))
    {
        return Plugin_Continue;
    }

    if (IsPlayerSICurrentlyStaggering(victim)
        || g_iPlayerStaggerLatchUntilTick[victim] >= GetGameTickCount()
        || g_bPendingPlayerStaggerProtection[victim])
    {
        g_bPendingPlayerStaggerProtection[victim] = true;
        g_fPendingPlayerStaggerUntil[victim] = GetGameTime() + PLAYER_STAGGER_PENDING_TIMEOUT;
    }

    return Plugin_Continue;
}

public void L4D2_OnStagger_Post(int client, int source)
{
    if (!IsAliveSpecialInfected(client))
        return;

    g_iPlayerStaggerLatchUntilTick[client] = GetGameTickCount() + 1;
    g_bPendingPlayerStaggerProtection[client] = false;
    g_fPendingPlayerStaggerUntil[client] = 0.0;
}

public void L4D_OnCancelStagger_Post(int client)
{
    if (client > 0 && client <= MaxClients)
        g_iPlayerStaggerLatchUntilTick[client] = 0;
}

public void L4D_OnShovedBySurvivor_Post(int client, int victim, const float vecDir[3])
{
    ResetHumanShoveFatigueAfterSIShove(client, victim);
}

public void L4D_OnShovedBySurvivor_PostHandled(int client, int victim, const float vecDir[3])
{
    ResetHumanShoveFatigueAfterSIShove(client, victim);
}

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

    SetEntProp(survivor, Prop_Send, "m_iShovePenalty", 0);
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

    return (damageType & (DMG_CLUB | DMG_SLASH)) != 0
        && (damageType & DMG_SLOWBURN) == 0;
}

void ClearPendingShoveDamage(int client)
{
    if (client <= 0 || client > MaxClients)
        return;

    g_iPendingShoveDamageAttacker[client] = 0;
    g_iPendingShoveDamageUntilTick[client] = 0;
}

void ResetPendingShoveDamageStates()
{
    for (int client = 1; client <= MaxClients; client++)
        ClearPendingShoveDamage(client);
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
        return;

    g_iWitchStaggerRef[entity] = EntIndexToEntRef(entity);
    g_fWitchStaggerUntil[entity] = GetGameTime() + WITCH_STAGGER_BLOCK_DURATION;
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
        return Plugin_Continue;

    if (IsPlayerSIStaggerProtectionTarget(attacker)
        && IsPlayerSIStaggerProtected(attacker)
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

bool IsRepeatStaggerPlayerSI(int client)
{
    if (!IsAliveRegularSpecialInfected(client))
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

bool IsPlayerSIStaggerProtectionTarget(int client)
{
    if (!IsAliveSpecialInfected(client))
        return false;

    return L4D2_GetPlayerZombieClass(client) == L4D2ZombieClass_Tank
        || !IsFakeClient(client);
}

bool IsPlayerSIStaggerProtected(int client)
{
    if (!IsAliveSpecialInfected(client))
        return false;

    bool pending = g_bPendingPlayerStaggerProtection[client]
        && GetGameTime() <= g_fPendingPlayerStaggerUntil[client];

    if (g_bPendingPlayerStaggerProtection[client] && !pending)
    {
        g_bPendingPlayerStaggerProtection[client] = false;
        g_fPendingPlayerStaggerUntil[client] = 0.0;
    }

    return pending
        || g_iPlayerStaggerLatchUntilTick[client] >= GetGameTickCount()
        || IsPlayerSICurrentlyStaggering(client);
}

bool IsPlayerSICurrentlyStaggering(int client)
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

void ClearPlayerSIStaggerProtection(int client)
{
    if (client <= 0 || client > MaxClients)
        return;

    g_iPlayerStaggerLatchUntilTick[client] = 0;
    g_bPendingPlayerStaggerProtection[client] = false;
    g_fPendingPlayerStaggerUntil[client] = 0.0;
}

void ResetPlayerSIStaggerProtectionStates()
{
    for (int client = 1; client <= MaxClients; client++)
        ClearPlayerSIStaggerProtection(client);
}

bool IsWitchEntity(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
        return false;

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
        return attacker;

    return IsWitchEntity(inflictor) ? inflictor : -1;
}

bool IsDirectWitchMeleeDamage(int witch, int inflictor)
{
    return inflictor <= 0
        || inflictor == witch
        || IsWitchEntity(inflictor);
}

void ResetWitchStaggerStates()
{
    for (int entity = 0; entity <= MAX_ENTITY_SLOTS; entity++)
    {
        g_iWitchStaggerRef[entity] = INVALID_ENT_REFERENCE;
        g_fWitchStaggerUntil[entity] = 0.0;
    }
}

// -----------------------------------------------------------------------------
// Reusable incendiary/explosive ammo packs and reserve refill
// -----------------------------------------------------------------------------

void InitUnlimitedUpgradePacks()
{
    GameData gamedata = new GameData(UPGRADE_PACK_GAMEDATA);
    if (gamedata == null)
    {
        LogError("[RBS WEAPONS] Missing gamedata %s; unlimited ammo-pack use is unavailable.", UPGRADE_PACK_GAMEDATA);
        return;
    }

    g_iUpgradePackCanUseCount = gamedata.GetOffset("m_iUpgradePackCanUseCount");
    delete gamedata;

    if (g_iUpgradePackCanUseCount <= 0)
    {
        g_iUpgradePackCanUseCount = -1;
        LogError("[RBS WEAPONS] Invalid m_iUpgradePackCanUseCount offset; unlimited ammo-pack use is unavailable.");
    }
}

bool IsUpgradeAmmoPackClass(const char[] classname)
{
    return StrEqual(classname, "upgrade_ammo_explosive", false)
        || StrEqual(classname, "upgrade_ammo_incendiary", false);
}

void HookExistingUpgradePacks()
{
    int entity = -1;
    while ((entity = FindEntityByClassname(entity, "upgrade_ammo_explosive")) != -1)
    {
        HookUpgradePackEntity(entity);
    }

    entity = -1;
    while ((entity = FindEntityByClassname(entity, "upgrade_ammo_incendiary")) != -1)
    {
        HookUpgradePackEntity(entity);
    }
}

void HookUpgradePackEntity(int entity)
{
    if (entity <= MaxClients || entity > MAX_ENTITY_SLOTS)
    {
        return;
    }

    int ref = EntIndexToEntRef(entity);
    if (g_iUpgradePackRef[entity] == ref)
    {
        return;
    }

    g_iUpgradePackRef[entity] = ref;
    g_bUpgradePackCountSaved[entity] = false;
    g_bUpgradePackCountBuffered[entity] = false;
    g_iUpgradePackOriginalCount[entity] = 0;
    g_iUpgradePackUsesAfterBuffer[entity] = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        g_bUpgradePackUsed[entity][client] = false;
    }

    SDKHook(entity, SDKHook_Use, OnUpgradePackUse);
    SDKHook(entity, SDKHook_UsePost, OnUpgradePackUsePost);
}

int GetUpgradePackUser(int activator, int caller)
{
    if (IsAliveSurvivor(caller))
    {
        return caller;
    }

    return IsAliveSurvivor(activator) ? activator : 0;
}

public Action OnUpgradePackUse(int entity, int activator, int caller, UseType type, float value)
{
    if (entity <= MaxClients || entity > MAX_ENTITY_SLOTS || !IsValidEntity(entity))
    {
        return Plugin_Continue;
    }

    int client = GetUpgradePackUser(activator, caller);
    if (!IsAliveSurvivor(client))
    {
        return Plugin_Continue;
    }

    HookUpgradePackEntity(entity);

    bool enabled = IsAmmoPickupEnabled(client);
    bool alreadyUsed = g_bUpgradePackUsed[entity][client];
    ResetUpgradeUseSnapshot(client);

    // A player with the option OFF keeps the native one-use behavior.
    // A player with it ON may use this same pack again.
    if (alreadyUsed && !enabled)
    {
        return Plugin_Handled;
    }

    // A pack cannot be consumed without a primary weapon. Do not clear its
    // used mask or raise its use count for a failed no-primary interaction.
    int primary = GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT);
    if (!IsValidWeaponEntity(primary))
    {
        return Plugin_Continue;
    }

    if (!HasEntProp(entity, Prop_Send, "m_iUsedBySurvivorsMask"))
    {
        return Plugin_Continue;
    }

    // The mask is global to the pack. Rebuild its current-use state from our
    // per-pack/per-player history immediately before the native Use call.
    SetEntProp(entity, Prop_Send, "m_iUsedBySurvivorsMask", 0);

    if (!enabled)
    {
        return Plugin_Continue;
    }

    if (g_iUpgradePackCanUseCount > 0)
    {
        if (!g_bUpgradePackCountSaved[entity])
        {
            g_iUpgradePackOriginalCount[entity] = GetEntData(entity, g_iUpgradePackCanUseCount, 1);
            g_iUpgradePackUsesAfterBuffer[entity] = 0;
            g_bUpgradePackCountSaved[entity] = true;
        }

        SetEntData(entity, g_iUpgradePackCanUseCount, UPGRADE_PACK_USE_BUFFER, 1, true);
        g_bUpgradePackCountBuffered[entity] = true;
    }

    if (enabled
        && HasEntProp(primary, Prop_Send, "m_iClip1")
        && HasEntProp(primary, Prop_Send, "m_nUpgradedPrimaryAmmoLoaded"))
    {
        int clip = GetEntProp(primary, Prop_Send, "m_iClip1");
        if (clip >= 0)
        {
            g_iUpgradeUsePackRef[client] = EntIndexToEntRef(entity);
            g_iUpgradeUseWeaponRef[client] = EntIndexToEntRef(primary);
            g_iUpgradeUseClip[client] = clip;
        }
    }

    return Plugin_Continue;
}

public void OnUpgradePackUsePost(int entity, int activator, int caller, UseType type, float value)
{
    int client = GetUpgradePackUser(activator, caller);
    if (!IsAliveSurvivor(client)
        || entity <= MaxClients || entity > MAX_ENTITY_SLOTS
        || !IsValidEntity(entity))
    {
        return;
    }

    HookUpgradePackEntity(entity);

    int primaryNow = GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT);
    if (!IsValidWeaponEntity(primaryNow))
    {
        ResetUpgradeUseSnapshot(client);
        return;
    }

    g_bUpgradePackUsed[entity][client] = true;

    if (g_bUpgradePackCountBuffered[entity])
    {
        g_iUpgradePackUsesAfterBuffer[entity]++;
    }

    if (HasEntProp(entity, Prop_Send, "m_iUsedBySurvivorsMask"))
    {
        SetEntProp(entity, Prop_Send, "m_iUsedBySurvivorsMask", 255);
    }

    if (!IsAmmoPickupEnabled(client)
        || g_iUpgradeUsePackRef[client] == INVALID_ENT_REFERENCE
        || EntRefToEntIndex(g_iUpgradeUsePackRef[client]) != entity)
    {
        ResetUpgradeUseSnapshot(client);
        return;
    }

    int primary = EntRefToEntIndex(g_iUpgradeUseWeaponRef[client]);
    int previousClip = g_iUpgradeUseClip[client];
    ResetUpgradeUseSnapshot(client);

    if (!IsValidWeaponEntity(primary)
        || primary != primaryNow
        || GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT) != primary
        || !HasEntProp(primary, Prop_Send, "m_iClip1"))
    {
        return;
    }

    int clip = GetEntProp(primary, Prop_Send, "m_iClip1");
    int special = L4D2_GetWeaponUpgradeAmmoCount(primary);
    if (clip < 0 || special < 0)
    {
        return;
    }

    // Native pack use can fill the clip. Restore the exact pre-use clip and
    // clamp upgraded rounds to that physical ammunition count.
    bool filledClip = clip > previousClip;
    if (filledClip)
    {
        clip = previousClip;
        SetEntProp(primary, Prop_Send, "m_iClip1", clip);
    }

    if (special > clip)
    {
        L4D2_SetWeaponUpgradeAmmoCount(primary, clip);
    }

    // An empty clip must not retain a pending incendiary/explosive upgrade.
    // Preserve the laser bit and every unrelated upgrade flag.
    if (clip == 0 && (filledClip || special > 0)
        && HasEntProp(primary, Prop_Send, "m_upgradeBitVec"))
    {
        int bits = GetEntProp(primary, Prop_Send, "m_upgradeBitVec");
        bits &= ~(L4D2_WEPUPGFLAG_INCENDIARY | L4D2_WEPUPGFLAG_EXPLOSIVE);
        SetEntProp(primary, Prop_Send, "m_upgradeBitVec", bits);
    }
}

void ResetUpgradeUseSnapshot(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_iUpgradeUsePackRef[client] = INVALID_ENT_REFERENCE;
    g_iUpgradeUseWeaponRef[client] = INVALID_ENT_REFERENCE;
    g_iUpgradeUseClip[client] = 0;
}

void ResetAllUpgradeUseSnapshots()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetUpgradeUseSnapshot(client);
    }
}

public void Event_ReceiveUpgrade(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsAliveSurvivor(client)
        || !IsAmmoPickupEnabled(client))
    {
        return;
    }

    char upgradeName[64];
    event.GetString("upgrade", upgradeName, sizeof(upgradeName));
    if (StrContains(upgradeName, "INCENDIARY", false) == -1
        && StrContains(upgradeName, "EXPLOSIVE", false) == -1)
    {
        return;
    }

    int primary = GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT);
    if (!IsValidWeaponEntity(primary))
    {
        return;
    }

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteCell(EntIndexToEntRef(primary));
    RequestFrame(Frame_RefillUpgradeReserve, pack);
}

public void Frame_RefillUpgradeReserve(any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();
    int client = GetClientOfUserId(pack.ReadCell());
    int primary = EntRefToEntIndex(pack.ReadCell());
    delete pack;

    if (!IsAmmoPickupEnabled(client))
    {
        return;
    }

    RefillPrimaryReserveAmmo(client, primary);
}

bool RefillPrimaryReserveAmmo(int client, int weapon)
{
    if (!IsAliveSurvivor(client)
        || !IsValidWeaponEntity(weapon)
        || GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT) != weapon)
    {
        return false;
    }

    char classname[64];
    if (!GetEdictClassname(weapon, classname, sizeof(classname)))
    {
        return false;
    }

    if (StrEqual(classname, CLASS_M60, false) || StrEqual(classname, CLASS_GL, false))
    {
        return RefillSpecialPrimaryReserve(client, weapon, classname);
    }

    if (!HasEntProp(weapon, Prop_Send, "m_iPrimaryAmmoType")
        || !HasEntProp(client, Prop_Send, "m_iAmmo"))
    {
        return false;
    }

    int ammoType = GetEntProp(weapon, Prop_Send, "m_iPrimaryAmmoType");
    if (ammoType < 0)
    {
        return false;
    }

    int reserveAmmo = GetFullPrimaryReserveAmmo(classname);
    if (reserveAmmo < 0)
    {
        return false;
    }

    SetEntProp(client, Prop_Send, "m_iAmmo", reserveAmmo, 4, ammoType);
    return true;
}

int GetFullPrimaryReserveAmmo(const char[] classname)
{
    char convarName[64];
    int fallback;

    if (StrEqual(classname, "weapon_smg", false)
        || StrEqual(classname, "weapon_smg_silenced", false)
        || StrEqual(classname, "weapon_smg_mp5", false))
    {
        strcopy(convarName, sizeof(convarName), "ammo_smg_max");
        fallback = 650;
    }
    else if (StrEqual(classname, "weapon_rifle", false)
        || StrEqual(classname, "weapon_rifle_ak47", false)
        || StrEqual(classname, "weapon_rifle_desert", false)
        || StrEqual(classname, "weapon_rifle_sg552", false))
    {
        strcopy(convarName, sizeof(convarName), "ammo_assaultrifle_max");
        fallback = 360;
    }
    else if (StrEqual(classname, "weapon_pumpshotgun", false)
        || StrEqual(classname, "weapon_shotgun_chrome", false))
    {
        strcopy(convarName, sizeof(convarName), "ammo_shotgun_max");
        fallback = 56;
    }
    else if (StrEqual(classname, "weapon_autoshotgun", false)
        || StrEqual(classname, "weapon_shotgun_spas", false))
    {
        strcopy(convarName, sizeof(convarName), "ammo_autoshotgun_max");
        fallback = 90;
    }
    else if (StrEqual(classname, "weapon_hunting_rifle", false))
    {
        strcopy(convarName, sizeof(convarName), "ammo_huntingrifle_max");
        fallback = 150;
    }
    else if (StrEqual(classname, "weapon_sniper_military", false)
        || StrEqual(classname, "weapon_sniper_scout", false)
        || StrEqual(classname, "weapon_sniper_awp", false))
    {
        strcopy(convarName, sizeof(convarName), "ammo_sniperrifle_max");
        fallback = 180;
    }
    else
    {
        return -1;
    }

    ConVar ammoLimit = FindConVar(convarName);
    if (ammoLimit == null)
    {
        return fallback;
    }

    int value = ammoLimit.IntValue;
    return value >= 0 ? value : fallback;
}

// -----------------------------------------------------------------------------
// M60 / grenade-launcher reserve refill from ammo piles
// -----------------------------------------------------------------------------

void HookExistingAmmoPiles()
{
    int entity = -1;
    while ((entity = FindEntityByClassname(entity, CLASS_AMMO_PILE)) != -1)
    {
        HookAmmoPileEntity(entity);
    }
}

void HookAmmoPileEntity(int entity)
{
    if (entity <= MaxClients || entity > MAX_ENTITY_SLOTS)
    {
        return;
    }

    int ref = EntIndexToEntRef(entity);
    if (g_iAmmoPileRef[entity] == ref)
    {
        return;
    }

    g_iAmmoPileRef[entity] = ref;
    SDKHook(entity, SDKHook_UsePost, OnSpecialPrimaryAmmoPileUsePost);
}

public void OnSpecialPrimaryAmmoPileUsePost(int entity, int activator, int caller, UseType type, float value)
{
    int client = IsAliveSurvivor(activator) ? activator : caller;
    if (!IsAliveSurvivor(client)
        || !IsAmmoPickupEnabled(client))
    {
        return;
    }

    int weapon = GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT);
    if (!IsValidWeaponEntity(weapon))
    {
        return;
    }

    char classname[64];
    if (!GetEdictClassname(weapon, classname, sizeof(classname))
        || (!StrEqual(classname, CLASS_M60, false) && !StrEqual(classname, CLASS_GL, false)))
    {
        return;
    }

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteCell(EntIndexToEntRef(weapon));
    RequestFrame(Frame_RefillSpecialPrimaryReserveFromPile, pack);
}

public void Frame_RefillSpecialPrimaryReserveFromPile(any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();
    int client = GetClientOfUserId(pack.ReadCell());
    int weapon = EntRefToEntIndex(pack.ReadCell());
    delete pack;

    if (!IsAliveSurvivor(client)
        || !IsAmmoPickupEnabled(client)
        || !IsValidWeaponEntity(weapon)
        || GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT) != weapon)
    {
        return;
    }

    char classname[64];
    if (!GetEdictClassname(weapon, classname, sizeof(classname))
        || (!StrEqual(classname, CLASS_M60, false) && !StrEqual(classname, CLASS_GL, false)))
    {
        return;
    }

    int previousReserve = L4D_GetReserveAmmo(client, weapon);
    if (!RefillSpecialPrimaryReserve(client, weapon, classname))
    {
        return;
    }

    int currentReserve = L4D_GetReserveAmmo(client, weapon);
    if (currentReserve > previousReserve)
    {
        EmitSoundToClient(
            client,
            AMMO_PILE_PICKUP_SOUND,
            SOUND_FROM_PLAYER,
            SNDCHAN_ITEM,
            SNDLEVEL_NORMAL
        );
    }
}

bool RefillSpecialPrimaryReserve(int client, int weapon, const char[] classname)
{
    if (!IsAliveSurvivor(client)
        || !IsValidWeaponEntity(weapon)
        || GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT) != weapon)
    {
        return false;
    }

    if (StrEqual(classname, CLASS_M60, false))
    {
        L4D_SetReserveAmmo(client, weapon, GetM60ClipSize() * M60_RESERVE_RELOADS);
        return true;
    }

    if (StrEqual(classname, CLASS_GL, false))
    {
        ConVar ammoLimit = FindConVar("ammo_grenadelauncher_max");
        int reserve = ammoLimit != null ? ammoLimit.IntValue : GL_DEFAULT_RESERVE;
        L4D_SetReserveAmmo(client, weapon, reserve >= 0 ? reserve : GL_DEFAULT_RESERVE);
        return true;
    }

    return false;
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

bool IsWeaponDatabaseReady()
{
    if (GetFeatureStatus(FeatureType_Native, "L4D_GetPointer") != FeatureStatus_Available)
    {
        return false;
    }

    return L4D_GetPointer(POINTER_WEAPONINFO) != Address_Null;
}

// -----------------------------------------------------------------------------
// Upgrade-pack count cleanup
// -----------------------------------------------------------------------------

void RestoreUpgradePackUseCounts()
{
    if (g_iUpgradePackCanUseCount <= 0)
    {
        return;
    }

    for (int entity = MaxClients + 1; entity <= MAX_ENTITY_SLOTS; entity++)
    {
        if (g_iUpgradePackRef[entity] == INVALID_ENT_REFERENCE
            || EntRefToEntIndex(g_iUpgradePackRef[entity]) != entity
            || !IsValidEntity(entity)
            || !g_bUpgradePackCountSaved[entity])
        {
            continue;
        }

        int remaining = g_iUpgradePackOriginalCount[entity] - g_iUpgradePackUsesAfterBuffer[entity];
        if (remaining < 0)
        {
            remaining = 0;
        }

        SetEntData(entity, g_iUpgradePackCanUseCount, remaining, 1, true);
    }
}

// -----------------------------------------------------------------------------
// Shared entity/client helpers
// -----------------------------------------------------------------------------

bool IsValidWeaponEntity(int entity)
{
    return entity > MaxClients && IsValidEntity(entity);
}

bool IsSurvivorClient(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == TEAM_SURVIVOR;
}

bool IsAliveSurvivor(int client)
{
    return IsSurvivorClient(client) && IsPlayerAlive(client);
}


// -----------------------------------------------------------------------------
// Migrated Realism mounted-gun handling and shared weapon attributes.
// -----------------------------------------------------------------------------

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
        return;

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
                count++;
        }
    }

    return count;
}

bool PatchMountedGun(int entity)
{
    if (!IsValidEntity(entity))
        return false;

    char classname[64];
    if (!GetEntityClassname(entity, classname, sizeof(classname))
        || !IsMountedGunClass(classname))
    {
        return false;
    }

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
        return;

    int gun = GetEntPropEnt(client, Prop_Send, "m_hUseEntity");
    if (gun <= MaxClients || !IsValidEntity(gun))
        return;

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
        return false;

    SetEntDataFloat(entity, offset, value, true);
    return true;
}

bool IsMountedGunClass(const char[] classname)
{
    for (int i = 0; i < sizeof(g_sMountedGunClasses); i++)
    {
        if (StrEqual(classname, g_sMountedGunClasses[i], false))
            return true;
    }

    return false;
}

float NormalizeYaw(float yaw)
{
    while (yaw > 180.0)
        yaw -= 360.0;
    while (yaw < -180.0)
        yaw += 360.0;

    return yaw;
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

    if (IsPlayerSIStaggerProtectionTarget(client)
        && IsPlayerSIStaggerProtected(client))
    {
        int blockedButtons = L4D2_GetPlayerZombieClass(client) == L4D2ZombieClass_Tank
            ? IN_ATTACK
            : IN_ATTACK2;

        if ((buttons & blockedButtons) != 0)
        {
            buttons &= ~blockedButtons;
            changed = true;
        }
    }

    UpdateMountedGunAim(client, angles);
    return changed ? Plugin_Changed : Plugin_Continue;
}

// -----------------------------------------------------------------------------
// Shared weapon-attribute patch.
// -----------------------------------------------------------------------------

void StartWeaponPatchCycle()
{
    StopWeaponPatchTimers();

    if (!IsWeaponDatabaseReady())
    {
        if (!g_bLoggedWeaponDatabaseWait)
        {
            PrintToServer("[RBS WEAPONS] Waiting for the Left4DHooks weapon-information database.");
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
        delete g_hWeaponVerifyTimer;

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
        PrintToServer("[RBS WEAPONS] Weapon attributes verified.");
        return Plugin_Stop;
    }

    PrintToServer("[RBS WEAPONS] Weapon attributes were reset. Reapplying.");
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
        horizontalPunch.IntValue = 1;
#endif

    for (int weaponIndex = 0; weaponIndex < sizeof(g_sSpreadWeapons); weaponIndex++)
    {
        if (!L4D2_IsValidWeapon(g_sSpreadWeapons[weaponIndex]))
            continue;

        for (int attribute = 0; attribute < NUM_COMMON_FLOAT_ATTRIBUTES; attribute++)
        {
            L4D2_SetFloatWeaponAttribute(
                g_sSpreadWeapons[weaponIndex],
                g_iCommonFloatAttributes[attribute],
                g_fCommonFloatTargets[attribute]
            );
        }
    }

}

bool VerifyWeaponPatch()
{
    int checkedWeapons = 0;
    for (int weaponIndex = 0; weaponIndex < sizeof(g_sSpreadWeapons); weaponIndex++)
    {
        if (!L4D2_IsValidWeapon(g_sSpreadWeapons[weaponIndex]))
            continue;

        checkedWeapons++;
        for (int attribute = 0; attribute < NUM_COMMON_FLOAT_ATTRIBUTES; attribute++)
        {
            float currentValue = L4D2_GetFloatWeaponAttribute(
                g_sSpreadWeapons[weaponIndex],
                g_iCommonFloatAttributes[attribute]
            );

            if (!FloatAlmostEqual(currentValue, g_fCommonFloatTargets[attribute]))
                return false;
        }
    }

    return checkedWeapons > 0;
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

// -----------------------------------------------------------------------------
// Migrated Realism M60 reserve, no-drop and empty-pickup behavior.
// -----------------------------------------------------------------------------

void InitReloadDurationHook()
{
    GameData gamedata = new GameData(WEAPONS_GAMEDATA);
    if (gamedata == null)
    {
        SetFailState("[RBS WEAPONS] Missing gamedata file %s.", WEAPONS_GAMEDATA);
        return;
    }

    int offset = gamedata.GetOffset("CTerrorWeapon::GetReloadDurationModifier");
    delete gamedata;

    if (offset == -1)
    {
        SetFailState("[RBS WEAPONS] Missing CTerrorWeapon::GetReloadDurationModifier offset.");
        return;
    }

    g_hReloadDurationModifier = DHookCreate(
        offset,
        HookType_Entity,
        ReturnType_Float,
        ThisPointer_CBaseEntity,
        OnReloadDurationModifier
    );

    if (g_hReloadDurationModifier == null)
    {
        SetFailState("[RBS WEAPONS] Failed to create reload-duration hook.");
    }
}

void InitSpecialPrimaryPatches()
{
    GameData gamedata = new GameData(WEAPONS_GAMEDATA);
    if (gamedata == null)
    {
        SetFailState("[RBS WEAPONS] Missing gamedata file %s.", WEAPONS_GAMEDATA);
        return;
    }

    Address drop = gamedata.GetAddress("CRifle_M60::PrimaryAttack");
    int dropOffset = gamedata.GetOffset("CRifle_M60::PrimaryAttack");
    if (drop == Address_Null || dropOffset <= 0)
    {
        delete gamedata;
        SetFailState("[RBS WEAPONS] Missing M60 no-drop signature or patch offset.");
        return;
    }

    int dropByte = LoadFromAddress(drop + view_as<Address>(dropOffset), NumberType_Int8);
    if (dropByte != 0x75 && dropByte != 0x85)
    {
        delete gamedata;
        SetFailState(
            "[RBS WEAPONS] M60 no-drop patch byte does not match (0x%02X). Check gamedata.",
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
        SetFailState("Error finding the 'CRifle_M60::PrimaryAttack' signature.");

    int offset = GameConfGetOffset(gameData, "CRifle_M60::PrimaryAttack");
    if (offset == -1)
        SetFailState("Invalid offset for 'CRifle_M60::PrimaryAttack'.");

    Address patchAddress = baseAddress + view_as<Address>(offset);
    int currentByte = LoadFromAddress(patchAddress, NumberType_Int8);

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

        PrintToServer("[RBS WEAPONS] M60 no-drop patch applied.");
        return;
    }

    if (currentByte == 0xEB || currentByte == 0x8D)
    {
        SetFailState("[RBS WEAPONS] M60 no-drop patch already applied by another plugin.");
        return;
    }

    SetFailState(
        "Incorrect offset for 'CRifle_M60::PrimaryAttack' (found byte 0x%02X).",
        currentByte
    );
}

void RestoreBinaryPatches()
{
    if (g_bOwnsM60DropPatch && g_pM60DropPatch != Address_Null)
    {
        StoreToAddress(g_pM60DropPatch, g_iM60DropRestoreByte, NumberType_Int8);
        g_bOwnsM60DropPatch = false;
        g_pM60DropPatch = Address_Null;
        PrintToServer("[RBS WEAPONS] M60 no-drop patch restored.");
    }
}

bool IsM60Entity(int entity)
{
    if (!IsValidWeaponEntity(entity))
        return false;

    char classname[64];
    return GetEdictClassname(entity, classname, sizeof(classname))
        && StrEqual(classname, CLASS_M60, false);
}

void TrackM60Entity(int entity)
{
    if (entity <= MaxClients || entity > MAX_ENTITY_SLOTS)
        return;

    int ref = EntIndexToEntRef(entity);
    if (g_iM60Ref[entity] == ref)
        return;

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
        if (entity <= MAX_ENTITY_SLOTS
            && GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity") > 0)
        {
            g_bM60InitialReserve[entity] = true;
        }
    }
}

void PreserveDroppedM60(int weapon)
{
    if (weapon <= MaxClients || weapon > MAX_ENTITY_SLOTS || !IsM60Entity(weapon))
        return;

    TrackM60Entity(weapon);
    if (!g_bM60AddedClip[weapon] && GetEntProp(weapon, Prop_Send, "m_iClip1") <= 0)
    {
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
    if (!IsAliveSurvivor(client) || weapon <= MaxClients
        || weapon > MAX_ENTITY_SLOTS || !IsM60Entity(weapon))
    {
        return;
    }

    TrackM60Entity(weapon);
    if (g_bM60AddedClip[weapon])
    {
        g_bM60AddedClip[weapon] = false;
        int clip = GetEntProp(weapon, Prop_Send, "m_iClip1");
        if (clip > 0)
            SetEntProp(weapon, Prop_Send, "m_iClip1", clip - 1);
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
        if (g_iM60Ref[entity] == 0
            || EntRefToEntIndex(g_iM60Ref[entity]) != entity
            || !IsM60Entity(entity)
            || GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity") != -1)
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
        if (!g_bM60AddedClip[entity]
            || g_iM60Ref[entity] == 0
            || EntRefToEntIndex(g_iM60Ref[entity]) != entity
            || !IsM60Entity(entity))
        {
            continue;
        }

        int clip = GetEntProp(entity, Prop_Send, "m_iClip1");
        if (clip > 0)
            SetEntProp(entity, Prop_Send, "m_iClip1", clip - 1);

        g_bM60AddedClip[entity] = false;
    }
}

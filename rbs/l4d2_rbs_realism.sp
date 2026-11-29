#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS REALISM - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. This plugin supports Left 4 Dead 2 only and requires Left4DHooks.
 * 6. Never modify shotgun weapon attributes; preserve native pellet count, damage and spread.
 * 7. Scoped rifles must kill common infected in one hit in every game mode, including penetrated body shots.
 * 8. Never call Left4DHooks weapon-information natives until POINTER_WEAPONINFO is available.
 * 9. Do not register direct self-give commands; item requests are handled by l4d2_rbs_noob.
 * 10. Deployed incendiary and explosive ammo packs remain available for reuse.
 *     Receiving either upgrade refills the current primary weapon reserve once.
 *     Otherwise preserve native ammunition and weapon upgrade behavior; no plugin chat messages.
 * 11. AWP hits instantly kill Smoker, Boomer, Hunter, Spitter, Jockey and Charger in every game mode.
 * 12. Never apply the AWP instant kill to Tanks or Witches.
 * 13. Leave player outlines and last-life notifications entirely to native game behavior.
 * 14. Give mounted machine guns and miniguns full 360-degree yaw while preserving vertical aim limits.
 * 15. Staggered AI regular Special Infected cannot use either attack or deal direct/claw damage.
 *     Preserve existing human Special Infected, Tank and Witch stagger melee protection.
 */

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>

#define PLUGIN_VERSION "1.26"
#define UPGRADE_PACK_GAMEDATA "l4d2_unlimited_upgrade_pack"
#define UPGRADE_PACK_USE_BUFFER 127
#define PRIMARY_WEAPON_SLOT 0
#define M60_FULL_RESERVE_AMMO 500
#define GL_FULL_RESERVE_AMMO 50

#define TEAM_SURVIVOR 2
#define TEAM_INFECTED 3
#define MAX_ENTITY_SLOTS 2048

#define WEAPON_PATCH_RETRY_INTERVAL 1.0
#define WEAPON_VERIFY_INTERVAL 5.0
#define WITCH_STAGGER_BLOCK_DURATION 1.0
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
float g_fWitchStaggerUntil[MAX_ENTITY_SLOTS + 1];
int g_iWitchStaggerRef[MAX_ENTITY_SLOTS + 1];
int g_iUpgradePackCanUseCount = -1;

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errMax, "This plugin only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    InitUnlimitedUpgradePacks();
    HookExistingUpgradePacks();
    HookExistingCommonInfected();
    HookExistingClientDamage();

    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);
    HookEvent("receive_upgrade", Event_ReceiveUpgrade, EventHookMode_Post);

    StartWeaponPatchCycle();
    QueueMountedGunPatch(MOUNTED_GUN_FIRST_PATCH_DELAY);
}


public void OnMapStart()
{
    ResetStaggerDenialStates();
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
    StopMountedGunPatchTimer();
    StopWeaponPatchTimers();
    ResetStaggerDenialStates();
}

public void OnPluginEnd()
{
    StopMountedGunPatchTimer();
    StopWeaponPatchTimers();

#if RESTORE_WEAPON_VALUES_ON_PLUGIN_END
    if (IsWeaponDatabaseReady())
    {
        RestoreOriginalWeaponValues();
    }
#endif
}

public void OnClientPutInServer(int client)
{
    SDKHook(client, SDKHook_OnTakeDamage, OnSurvivorTakeDamage);
    SDKHook(client, SDKHook_OnTakeDamage, OnSpecialInfectedTakeDamage);
    g_iPlayerStaggerLatchUntilTick[client] = 0;
}

public void OnClientDisconnect(int client)
{
    g_iPlayerStaggerLatchUntilTick[client] = 0;
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ResetStaggerDenialStates();
    StartWeaponPatchCycle();
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    ResetStaggerDenialStates();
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

public void L4D_OnShovedBySurvivor_Post(
    int client,
    int victim,
    const float vecDir[3]
)
{
    LatchInitialPlayerStagger(victim);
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
    if (damage <= 0.0
        || !IsAliveRegularSpecialInfected(victim)
        || !IsAliveSurvivor(attacker)
        || !IsAwpWeapon(weapon))
    {
        return Plugin_Continue;
    }

    int health = GetClientHealth(victim);
    if (health <= 0)
    {
        return Plugin_Continue;
    }

    // Preserve normal AWP kill attribution while guaranteeing a lethal hit.
    damage = float(health + 1);

    return Plugin_Changed;
}

bool IsAwpWeapon(int weapon)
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

    return StrEqual(classname, "weapon_sniper_awp", false);
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (entity <= MaxClients)
    {
        return;
    }

    if (IsMountedGunClass(classname))
    {
        RequestFrame(Frame_PatchMountedGun, EntIndexToEntRef(entity));
    }

    if (StrEqual(classname, "infected", false))
    {
        SDKHook(entity, SDKHook_SpawnPost, OnCommonInfectedSpawnPost);
    }

    if (IsUpgradeAmmoPackClass(classname))
    {
        SDKHook(entity, SDKHook_Use, OnUpgradePackUse);
    }
}

void InitUnlimitedUpgradePacks()
{
    GameData gamedata = new GameData(UPGRADE_PACK_GAMEDATA);
    if (gamedata == null)
    {
        SetFailState("[RBS REALISM] Missing gamedata file %s.", UPGRADE_PACK_GAMEDATA);
        return;
    }

    g_iUpgradePackCanUseCount = gamedata.GetOffset("m_iUpgradePackCanUseCount");
    delete gamedata;

    if (g_iUpgradePackCanUseCount <= 0)
    {
        SetFailState("[RBS REALISM] Missing or invalid m_iUpgradePackCanUseCount offset in %s.", UPGRADE_PACK_GAMEDATA);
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
        SDKHook(entity, SDKHook_Use, OnUpgradePackUse);
    }

    entity = -1;
    while ((entity = FindEntityByClassname(entity, "upgrade_ammo_incendiary")) != -1)
    {
        SDKHook(entity, SDKHook_Use, OnUpgradePackUse);
    }
}

public Action OnUpgradePackUse(int entity, int activator, int caller, UseType type, float value)
{
    if (g_iUpgradePackCanUseCount <= 0 || !IsValidWeaponEntity(entity))
    {
        return Plugin_Continue;
    }

    // Restore the pack's use buffer before the native use consumes a charge.
    SetEntData(entity, g_iUpgradePackCanUseCount, UPGRADE_PACK_USE_BUFFER, 1, true);

    int client = caller;
    if (!IsAliveSurvivor(client))
    {
        client = activator;
    }

    // Keep the original unlimited-pack bot safeguard: do not clear the
    // used-survivor mask when a bot uses the pack.
    if (IsAliveSurvivor(client)
        && !IsFakeClient(client)
        && IsValidWeaponEntity(GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT)))
    {
        SetEntProp(entity, Prop_Send, "m_iUsedBySurvivorsMask", 0);
    }

    return Plugin_Continue;
}

public void Event_ReceiveUpgrade(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsAliveSurvivor(client))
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

    // Refill after the native pickup finishes, without changing upgrade bits
    // or loaded special-ammo counts. Bind the refill to the actual weapon.
    DataPack data = new DataPack();
    data.WriteCell(GetClientUserId(client));
    data.WriteCell(EntIndexToEntRef(primary));
    RequestFrame(Frame_RefillUpgradeReserve, data);
}

public void Frame_RefillUpgradeReserve(any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();
    int client = GetClientOfUserId(pack.ReadCell());
    int primary = EntRefToEntIndex(pack.ReadCell());
    delete pack;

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

    if (StrEqual(classname, "weapon_rifle_m60", false))
    {
        L4D_SetReserveAmmo(client, weapon, M60_FULL_RESERVE_AMMO);
        return true;
    }

    if (StrEqual(classname, "weapon_grenade_launcher", false))
    {
        L4D_SetReserveAmmo(client, weapon, GL_FULL_RESERVE_AMMO);
        return true;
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

public void OnCommonInfectedSpawnPost(int entity)
{
    if (entity > MaxClients && IsValidEntity(entity))
    {
        SDKHook(entity, SDKHook_OnTakeDamage, OnCommonInfectedTakeDamage);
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
        || !IsScopedRifleWeapon(weapon)
        || !HasEntProp(victim, Prop_Data, "m_iHealth"))
    {
        return Plugin_Continue;
    }

    int health = GetEntProp(victim, Prop_Data, "m_iHealth");
    if (health <= 0)
    {
        return Plugin_Continue;
    }

    // Restore lethal scoped-rifle penetration against every common and uncommon.
    // This keeps normal kill attribution and never lowers damage that is already lethal.
    float lethalDamage = float(health + 1);
    if (damage >= lethalDamage)
    {
        return Plugin_Continue;
    }

    damage = lethalDamage;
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

void HookExistingClientDamage()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client))
        {
            SDKHook(client, SDKHook_OnTakeDamage, OnSurvivorTakeDamage);
            SDKHook(client, SDKHook_OnTakeDamage, OnSpecialInfectedTakeDamage);
        }
    }
}

bool IsStaggeredSpecialInfected(int client)
{
    if (!IsAliveSpecialInfected(client))
    {
        return false;
    }

    // Left4DHooks exposes an animation/netprop-aware stagger helper. The short
    // forward latch also covers the exact shove/stagger tick before every state
    // field is guaranteed to be observable by a later damage callback.
    return g_iPlayerStaggerLatchUntilTick[client] >= GetGameTickCount()
        || L4D_IsPlayerStaggering(client);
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

void ResetStaggerDenialStates()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        g_iPlayerStaggerLatchUntilTick[client] = 0;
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

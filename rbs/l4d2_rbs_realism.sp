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
 * 10. Special-ammo persistence lasts only for the current round.
 * 11. Receiving incendiary or explosive ammo refills the current primary weapon's reserve ammo.
 * 12. Every round loaded from reserve remains special while the round upgrade is active.
 * 13. Common ammo removes the round upgrade only for active human players; bot pickups do not remove it.
 * 14. Keep upgrade messages localized in English, Spanish and Brazilian Portuguese.
 * 15. AWP hits instantly kill Smoker, Boomer, Hunter, Spitter, Jockey and Charger in every game mode.
 * 16. Never apply the AWP instant kill to Tanks or Witches.
 * 17. Notify human Survivors in their language when a Survivor becomes black and white.
 * 18. Use one shared one-second timer to blink every living black-and-white Survivor.
 * 19. Give mounted machine guns and miniguns full 360-degree yaw while preserving vertical aim limits.
 * 20. Bots with an active round upgrade keep the effect and must never run out of primary reserve ammo.
 * 21. Invisible/air-wall collision removal is part of realism and uses l4d2_rbs_realism gamedata.
 */

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <dhooks>
#include <left4dhooks>
#include <multicolors>

#define PLUGIN_VERSION "1.20"
#define GAMEDATA "l4d2_rbs_realism"

#define TEAM_SURVIVOR 2
#define TEAM_INFECTED 3
#define MAX_ENTITY_SLOTS 2048

#define PRIMARY_WEAPON_SLOT 0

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

#define BLACK_WHITE_BLINK_INTERVAL                  1.0
#define BLACK_WHITE_GLOW_TYPE                         3
#define BLACK_WHITE_GLOW_RANGE                    99999
#define BLACK_WHITE_GLOW_COLOR                 16777215

#define MOUNTED_GUN_MAX_YAW                         180.0
#define MOUNTED_GUN_MAX_PITCH                        89.0
#define MOUNTED_GUN_MIN_PITCH                       -89.0
#define MOUNTED_GUN_FIRST_PATCH_DELAY                 1.0
#define MOUNTED_GUN_SECOND_PATCH_DELAY                5.0

#define ENABLE_HORIZONTAL_PUNCH_CVAR 1

#define UPGRADE_INCENDIARY (1 << 0)
#define UPGRADE_EXPLOSIVE  (1 << 1)
#define UPGRADE_AMMO_MASK  (UPGRADE_INCENDIARY | UPGRADE_EXPLOSIVE)

#define M60_FULL_RESERVE_AMMO 500
#define GL_FULL_RESERVE_AMMO 50

#define NUM_COMMON_FLOAT_ATTRIBUTES 9


methodmap GameDataWrapper < GameData
{
    public GameDataWrapper(const char[] file)
    {
        GameData gd = new GameData(file);

        if (!gd)
            SetFailState("[RBS REALISM] Missing gamedata file \"%s\".", file);

        return view_as<GameDataWrapper>(gd);
    }

    public DynamicDetour CreateDetourOrFail(const char[] name,
                                             bool now = true,
                                             DHookCallback preHook = INVALID_FUNCTION,
                                             DHookCallback postHook = INVALID_FUNCTION)
    {
        DynamicDetour detour = DynamicDetour.FromConf(this, name);

        if (!detour)
            SetFailState("[RBS REALISM] Missing detour setup \"%s\".", name);

        if (now)
        {
            if (preHook != INVALID_FUNCTION && !detour.Enable(Hook_Pre, preHook))
                SetFailState("[RBS REALISM] Failed pre-detour \"%s\".", name);

            if (postHook != INVALID_FUNCTION && !detour.Enable(Hook_Post, postHook))
                SetFailState("[RBS REALISM] Failed post-detour \"%s\".", name);
        }

        return detour;
    }
}

public Plugin myinfo =
{
    name = "l4d2_rbs_realism",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

enum RbsLanguage
{
    RbsLanguage_English = 0,
    RbsLanguage_Spanish,
    RbsLanguage_Portuguese,
    RbsLanguage_Count
};

enum RoundUpgrade
{
    RoundUpgrade_None = 0,
    RoundUpgrade_Incendiary,
    RoundUpgrade_Explosive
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
Handle g_hBlackWhiteBlinkTimer = null;
bool g_bBlackWhiteTracked[MAXPLAYERS + 1];
bool g_bBlackWhiteGlowVisible[MAXPLAYERS + 1];
bool g_bBlackWhiteOriginalGlowSaved[MAXPLAYERS + 1];
int g_iBlackWhiteOriginalGlowType[MAXPLAYERS + 1];
int g_iBlackWhiteOriginalGlowRange[MAXPLAYERS + 1];
int g_iBlackWhiteOriginalGlowColor[MAXPLAYERS + 1];

int g_iPlayerStaggerLatchUntilTick[MAXPLAYERS + 1];
float g_fWitchStaggerUntil[MAX_ENTITY_SLOTS + 1];
int g_iWitchStaggerRef[MAX_ENTITY_SLOTS + 1];

RoundUpgrade g_eRoundUpgrade[MAXPLAYERS + 1];
bool g_bWatchReload[MAXPLAYERS + 1];
int g_iReloadWeaponRef[MAXPLAYERS + 1];
int g_iReloadLastClip[MAXPLAYERS + 1];
int g_iReloadIdleFrames[MAXPLAYERS + 1];

char g_sIncendiaryActivated[RbsLanguage_Count][224] =
{
    "\x05[RBS REALISM]\x01 Incendiary ammo stays active for this round. \x04Common ammo removes it.\x01",
    "\x05[RBS REALISM]\x01 La munición incendiaria permanece activa durante esta ronda. \x04La munición común la elimina.\x01",
    "\x05[RBS REALISM]\x01 A munição incendiária permanece ativa nesta rodada. \x04Munição comum remove o efeito.\x01"
};

char g_sExplosiveActivated[RbsLanguage_Count][224] =
{
    "\x05[RBS REALISM]\x01 Explosive ammo stays active for this round. \x04Common ammo removes it.\x01",
    "\x05[RBS REALISM]\x01 La munición explosiva permanece activa durante esta ronda. \x04La munición común la elimina.\x01",
    "\x05[RBS REALISM]\x01 A munição explosiva permanece ativa nesta rodada. \x04Munição comum remove o efeito.\x01"
};

char g_sUpgradeRemoved[RbsLanguage_Count][192] =
{
    "\x05[RBS REALISM]\x01 Special-ammo effect removed by common ammo.",
    "\x05[RBS REALISM]\x01 El efecto de munición especial fue eliminado por la munición común.",
    "\x05[RBS REALISM]\x01 O efeito de munição especial foi removido pela munição comum."
};

char g_sBlackWhiteNotice[RbsLanguage_Count][160] =
{
    "\x05[RBS REALISM]\x01 %s is black and white.",
    "\x05[RBS REALISM]\x01 %s está en blanco y negro.",
    "\x05[RBS REALISM]\x01 %s está em preto e branco."
};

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
    InitAirWallDetours();

    HookExistingCommonInfected();
    HookExistingClientDamage();

    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);
    HookEvent("receive_upgrade", Event_ReceiveUpgrade, EventHookMode_Post);
    HookEvent("weapon_reload", Event_WeaponReload, EventHookMode_Post);
    HookEvent("ammo_pickup", Event_AmmoPickup, EventHookMode_Post);
    HookEvent("item_pickup", Event_ItemPickup, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerSpawn, EventHookMode_Post);
    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("revive_success", Event_ReviveSuccess, EventHookMode_Post);
    HookEvent("heal_success", Event_HealSuccess, EventHookMode_Post);
    HookEvent("player_bot_replace", Event_PlayerBotReplace, EventHookMode_Post);
    HookEvent("bot_player_replace", Event_BotPlayerReplace, EventHookMode_Post);

    ResetAllRoundUpgrades(true);
    ResetAllBlackWhiteStates(false);
    StartBlackWhiteBlinkTimer();
    StartWeaponPatchCycle();
    QueueMountedGunPatch(MOUNTED_GUN_FIRST_PATCH_DELAY);
}


void InitAirWallDetours()
{
    GameDataWrapper gd = new GameDataWrapper(GAMEDATA);

    delete gd.CreateDetourOrFail(
        "CTerrorPlayer::PlayerSolidMask",
        true,
        _,
        DTR_CTerrorPlayer_PlayerSolidMask_Post
    );

    delete gd.CreateDetourOrFail(
        "CTerrorGameMovement::PlayerSolidMask",
        true,
        _,
        DTR_CTerrorGameMovement_PlayerSolidMask_Post
    );

    delete gd;
}

MRESReturn DTR_CTerrorPlayer_PlayerSolidMask_Post(int pThis, DHookReturn hReturn)
{
    hReturn.Value = MASK_SHOT_HULL;
    return MRES_Override;
}

MRESReturn DTR_CTerrorGameMovement_PlayerSolidMask_Post(int pThis, DHookReturn hReturn, DHookParam hParams)
{
    hReturn.Value = MASK_SHOT_HULL;
    return MRES_Override;
}

public void OnMapStart()
{
    ResetAllRoundUpgrades(false);
    ResetAllBlackWhiteStates(false);
    ResetStaggerDenialStates();
    StartBlackWhiteBlinkTimer();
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
    StopBlackWhiteBlinkTimer();
    ResetAllRoundUpgrades(false);
    ResetAllBlackWhiteStates(true);
    ResetStaggerDenialStates();
}

public void OnPluginEnd()
{
    StopMountedGunPatchTimer();
    StopWeaponPatchTimers();
    StopBlackWhiteBlinkTimer();
    ResetAllRoundUpgrades(true);
    ResetAllBlackWhiteStates(true);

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
    ResetClientRoundUpgrade(client, false);
    ResetBlackWhiteState(client, false);
}

public void OnClientDisconnect(int client)
{
    g_iPlayerStaggerLatchUntilTick[client] = 0;
    ResetClientRoundUpgrade(client, false);
    ResetBlackWhiteState(client, false);
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ResetAllRoundUpgrades(true);
    ResetAllBlackWhiteStates(true);
    ResetStaggerDenialStates();
    StartBlackWhiteBlinkTimer();
    StartWeaponPatchCycle();
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    StopBlackWhiteBlinkTimer();
    ResetAllRoundUpgrades(true);
    ResetAllBlackWhiteStates(true);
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
        // Normal Special Infected claw with secondary attack; the Tank punches with primary attack.
        int blockedButton = IsTankPlayer(client) ? IN_ATTACK : IN_ATTACK2;

        if ((buttons & blockedButton) != 0)
        {
            buttons &= ~blockedButton;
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

public void Event_ReceiveUpgrade(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    char upgradeName[64];
    event.GetString("upgrade", upgradeName, sizeof(upgradeName));

    RoundUpgrade upgrade = RoundUpgrade_None;
    if (StrContains(upgradeName, "INCENDIARY", false) != -1)
    {
        upgrade = RoundUpgrade_Incendiary;
    }
    else if (StrContains(upgradeName, "EXPLOSIVE", false) != -1)
    {
        upgrade = RoundUpgrade_Explosive;
    }

    if (upgrade == RoundUpgrade_None)
    {
        return;
    }

    g_eRoundUpgrade[client] = upgrade;
    StopReloadWatch(client);
    RequestFrame(Frame_ActivateRoundUpgrade, GetClientUserId(client));

    if (!IsFakeClient(client))
    {
        int language = GetRbsLanguage(client);
        if (upgrade == RoundUpgrade_Incendiary)
        {
            CPrintToChat(client, g_sIncendiaryActivated[language]);
        }
        else
        {
            CPrintToChat(client, g_sExplosiveActivated[language]);
        }
    }
}

public void Frame_ActivateRoundUpgrade(any userId)
{
    int client = GetClientOfUserId(userId);
    if (!IsAliveSurvivor(client) || g_eRoundUpgrade[client] == RoundUpgrade_None)
    {
        return;
    }

    int primary = GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT);
    if (!IsValidWeaponEntity(primary))
    {
        return;
    }

    ApplyRoundUpgradeToWeapon(client, primary, g_eRoundUpgrade[client]);
    RefillPrimaryReserveAmmo(client, primary);
}

public void Event_WeaponReload(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsAliveSurvivor(client) || g_eRoundUpgrade[client] == RoundUpgrade_None)
    {
        return;
    }

    int primary = GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT);
    if (!IsValidWeaponEntity(primary)
        || !HasEntProp(primary, Prop_Send, "m_iClip1")
        || !HasEntProp(client, Prop_Send, "m_hActiveWeapon")
        || GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon") != primary)
    {
        return;
    }

    // Upgraded bots have inexhaustible primary reserve ammo. Refill before
    // every reload so the engine can never deny a reload because reserve hit 0.
    if (IsFakeClient(client))
    {
        RefillPrimaryReserveAmmo(client, primary);
    }

    g_bWatchReload[client] = true;
    g_iReloadWeaponRef[client] = EntIndexToEntRef(primary);
    g_iReloadLastClip[client] = GetEntProp(primary, Prop_Send, "m_iClip1");
    g_iReloadIdleFrames[client] = 0;
}

public void OnGameFrame()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!g_bWatchReload[client])
        {
            continue;
        }

        if (!IsAliveSurvivor(client) || g_eRoundUpgrade[client] == RoundUpgrade_None)
        {
            StopReloadWatch(client);
            continue;
        }

        int weapon = EntRefToEntIndex(g_iReloadWeaponRef[client]);
        if (!IsValidWeaponEntity(weapon)
            || GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT) != weapon
            || !HasEntProp(weapon, Prop_Send, "m_iClip1"))
        {
            StopReloadWatch(client);
            continue;
        }

        int clip = GetEntProp(weapon, Prop_Send, "m_iClip1");
        if (clip > g_iReloadLastClip[client])
        {
            ApplyRoundUpgradeToWeapon(client, weapon, g_eRoundUpgrade[client]);
            g_iReloadLastClip[client] = clip;
            g_iReloadIdleFrames[client] = 0;
        }
        else if (clip < g_iReloadLastClip[client])
        {
            g_iReloadLastClip[client] = clip;
        }

        if (IsWeaponReloading(weapon))
        {
            g_iReloadIdleFrames[client] = 0;
            continue;
        }

        g_iReloadIdleFrames[client]++;
        if (g_iReloadIdleFrames[client] >= 3)
        {
            StopReloadWatch(client);
        }
    }
}

public void Event_AmmoPickup(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsAliveSurvivor(client)
        || IsFakeClient(client)
        || g_eRoundUpgrade[client] == RoundUpgrade_None)
    {
        return;
    }

    g_eRoundUpgrade[client] = RoundUpgrade_None;
    StopReloadWatch(client);
    RequestFrame(Frame_ClearRoundUpgrade, GetClientUserId(client));

    CPrintToChat(client, g_sUpgradeRemoved[GetRbsLanguage(client)]);
}

public void Frame_ClearRoundUpgrade(any userId)
{
    int client = GetClientOfUserId(userId);
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    int primary = GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT);
    if (IsValidWeaponEntity(primary))
    {
        ClearRoundUpgradeFromWeapon(primary);
    }
}

public void Event_ItemPickup(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (IsAliveSurvivor(client) && g_eRoundUpgrade[client] != RoundUpgrade_None)
    {
        RequestFrame(Frame_ReapplyRoundUpgrade, GetClientUserId(client));
    }
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client <= 0)
    {
        return;
    }

    ResetBlackWhiteState(client, true);

    if (g_eRoundUpgrade[client] != RoundUpgrade_None)
    {
        RequestFrame(Frame_ReapplyRoundUpgrade, GetClientUserId(client));
    }
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client > 0)
    {
        ResetBlackWhiteState(client, true);
    }
}

public void Event_ReviveSuccess(Event event, const char[] name, bool dontBroadcast)
{
    if (!event.GetBool("lastlife"))
    {
        return;
    }

    int client = GetClientOfUserId(event.GetInt("subject"));
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    NotifyBlackWhite(client);
}

public void Event_HealSuccess(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("subject"));
    if (client > 0)
    {
        ResetBlackWhiteState(client, true);
    }
}

public void Frame_ReapplyRoundUpgrade(any userId)
{
    int client = GetClientOfUserId(userId);
    if (!IsAliveSurvivor(client) || g_eRoundUpgrade[client] == RoundUpgrade_None)
    {
        return;
    }

    int primary = GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT);
    if (IsValidWeaponEntity(primary))
    {
        ApplyRoundUpgradeToWeapon(client, primary, g_eRoundUpgrade[client]);

        // Humans retain the normal one-time refill behavior. Bots are refilled
        // whenever their persistent upgrade is reapplied after a weapon/state change.
        if (IsFakeClient(client))
        {
            RefillPrimaryReserveAmmo(client, primary);
        }
    }
}

public void Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));
    TransferRoundUpgrade(player, bot);
}

public void Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));
    TransferRoundUpgrade(bot, player);
}

void TransferRoundUpgrade(int source, int destination)
{
    if (source <= 0 || source > MaxClients || destination <= 0 || destination > MaxClients)
    {
        return;
    }

    RoundUpgrade upgrade = g_eRoundUpgrade[source];

    g_eRoundUpgrade[source] = RoundUpgrade_None;
    StopReloadWatch(source);

    g_eRoundUpgrade[destination] = upgrade;
    StopReloadWatch(destination);

    if (upgrade != RoundUpgrade_None && IsClientInGame(destination))
    {
        RequestFrame(Frame_ReapplyRoundUpgrade, GetClientUserId(destination));
    }
}

void ApplyRoundUpgradeToWeapon(int client, int weapon, RoundUpgrade upgrade)
{
    if (!IsAliveSurvivor(client)
        || !IsValidWeaponEntity(weapon)
        || !HasEntProp(weapon, Prop_Send, "m_upgradeBitVec")
        || !HasEntProp(weapon, Prop_Send, "m_nUpgradedPrimaryAmmoLoaded")
        || !HasEntProp(weapon, Prop_Send, "m_iClip1"))
    {
        return;
    }

    int wantedBit;
    if (upgrade == RoundUpgrade_Incendiary)
    {
        wantedBit = UPGRADE_INCENDIARY;
    }
    else if (upgrade == RoundUpgrade_Explosive)
    {
        wantedBit = UPGRADE_EXPLOSIVE;
    }
    else
    {
        ClearRoundUpgradeFromWeapon(weapon);
        return;
    }

    int upgradeBits = GetEntProp(weapon, Prop_Send, "m_upgradeBitVec");
    int wantedBits = (upgradeBits & ~UPGRADE_AMMO_MASK) | wantedBit;
    if (upgradeBits != wantedBits)
    {
        SetEntProp(weapon, Prop_Send, "m_upgradeBitVec", wantedBits);
    }

    int clip = GetEntProp(weapon, Prop_Send, "m_iClip1");
    if (clip < 0)
    {
        clip = 0;
    }

    SetEntProp(weapon, Prop_Send, "m_nUpgradedPrimaryAmmoLoaded", clip);
}

void ClearRoundUpgradeFromWeapon(int weapon)
{
    if (!IsValidWeaponEntity(weapon))
    {
        return;
    }

    if (HasEntProp(weapon, Prop_Send, "m_upgradeBitVec"))
    {
        int upgradeBits = GetEntProp(weapon, Prop_Send, "m_upgradeBitVec");
        SetEntProp(weapon, Prop_Send, "m_upgradeBitVec", upgradeBits & ~UPGRADE_AMMO_MASK);
    }

    if (HasEntProp(weapon, Prop_Send, "m_nUpgradedPrimaryAmmoLoaded"))
    {
        SetEntProp(weapon, Prop_Send, "m_nUpgradedPrimaryAmmoLoaded", 0);
    }
}

void NotifyBlackWhite(int target)
{
    char targetName[MAX_NAME_LENGTH];
    GetClientName(target, targetName, sizeof(targetName));

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client)
            || IsFakeClient(client)
            || GetClientTeam(client) != TEAM_SURVIVOR)
        {
            continue;
        }

        CPrintToChat(
            client,
            g_sBlackWhiteNotice[GetRbsLanguage(client)],
            targetName
        );
    }
}

void StartBlackWhiteBlinkTimer()
{
    StopBlackWhiteBlinkTimer();

    g_hBlackWhiteBlinkTimer = CreateTimer(
        BLACK_WHITE_BLINK_INTERVAL,
        Timer_BlackWhiteBlink,
        _,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );
}

void StopBlackWhiteBlinkTimer()
{
    if (g_hBlackWhiteBlinkTimer != null)
    {
        delete g_hBlackWhiteBlinkTimer;
        g_hBlackWhiteBlinkTimer = null;
    }
}

public Action Timer_BlackWhiteBlink(Handle timer)
{
    if (g_hBlackWhiteBlinkTimer != timer)
    {
        return Plugin_Stop;
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        bool isBlackWhite = IsAliveSurvivor(client)
            && L4D_IsPlayerOnThirdStrike(client);

        if (!isBlackWhite)
        {
            ResetBlackWhiteState(client, true);
            continue;
        }

        if (!g_bBlackWhiteTracked[client])
        {
            SaveOriginalPlayerGlow(client);
            g_bBlackWhiteTracked[client] = true;
            g_bBlackWhiteGlowVisible[client] = true;
            ApplyBlackWhiteGlow(client, true);
            continue;
        }

        g_bBlackWhiteGlowVisible[client] = !g_bBlackWhiteGlowVisible[client];
        ApplyBlackWhiteGlow(client, g_bBlackWhiteGlowVisible[client]);
    }

    return Plugin_Continue;
}

void ResetAllBlackWhiteStates(bool restoreGlow)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetBlackWhiteState(client, restoreGlow);
    }
}

void ResetBlackWhiteState(int client, bool restoreGlow)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_bBlackWhiteTracked[client] = false;
    g_bBlackWhiteGlowVisible[client] = false;

    if (restoreGlow)
    {
        RestoreOriginalPlayerGlow(client);
    }
    else
    {
        g_bBlackWhiteOriginalGlowSaved[client] = false;
    }
}

void SaveOriginalPlayerGlow(int client)
{
    g_bBlackWhiteOriginalGlowSaved[client] = false;

    if (!IsClientInGame(client)
        || !HasEntProp(client, Prop_Send, "m_iGlowType")
        || !HasEntProp(client, Prop_Send, "m_nGlowRange")
        || !HasEntProp(client, Prop_Send, "m_glowColorOverride"))
    {
        return;
    }

    g_iBlackWhiteOriginalGlowType[client] = GetEntProp(client, Prop_Send, "m_iGlowType");
    g_iBlackWhiteOriginalGlowRange[client] = GetEntProp(client, Prop_Send, "m_nGlowRange");
    g_iBlackWhiteOriginalGlowColor[client] = GetEntProp(client, Prop_Send, "m_glowColorOverride");
    g_bBlackWhiteOriginalGlowSaved[client] = true;
}

void ApplyBlackWhiteGlow(int client, bool visible)
{
    if (!IsClientInGame(client)
        || !HasEntProp(client, Prop_Send, "m_iGlowType")
        || !HasEntProp(client, Prop_Send, "m_nGlowRange")
        || !HasEntProp(client, Prop_Send, "m_glowColorOverride"))
    {
        return;
    }

    if (!visible)
    {
        ApplyOriginalPlayerGlow(client);
        return;
    }

    SetEntProp(client, Prop_Send, "m_iGlowType", BLACK_WHITE_GLOW_TYPE);
    SetEntProp(client, Prop_Send, "m_nGlowRange", BLACK_WHITE_GLOW_RANGE);
    SetEntProp(client, Prop_Send, "m_glowColorOverride", BLACK_WHITE_GLOW_COLOR);
}

void ApplyOriginalPlayerGlow(int client)
{
    if (!g_bBlackWhiteOriginalGlowSaved[client]
        || !IsClientInGame(client)
        || !HasEntProp(client, Prop_Send, "m_iGlowType")
        || !HasEntProp(client, Prop_Send, "m_nGlowRange")
        || !HasEntProp(client, Prop_Send, "m_glowColorOverride"))
    {
        return;
    }

    SetEntProp(client, Prop_Send, "m_iGlowType", g_iBlackWhiteOriginalGlowType[client]);
    SetEntProp(client, Prop_Send, "m_nGlowRange", g_iBlackWhiteOriginalGlowRange[client]);
    SetEntProp(client, Prop_Send, "m_glowColorOverride", g_iBlackWhiteOriginalGlowColor[client]);
}

void RestoreOriginalPlayerGlow(int client)
{
    ApplyOriginalPlayerGlow(client);
    g_bBlackWhiteOriginalGlowSaved[client] = false;
}

void ResetAllRoundUpgrades(bool clearWeapons)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientRoundUpgrade(client, clearWeapons);
    }
}

void ResetClientRoundUpgrade(int client, bool clearWeapon)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_eRoundUpgrade[client] = RoundUpgrade_None;
    StopReloadWatch(client);

    if (!clearWeapon || !IsClientInGame(client))
    {
        return;
    }

    int primary = GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT);
    if (IsValidWeaponEntity(primary))
    {
        ClearRoundUpgradeFromWeapon(primary);
    }
}

void StopReloadWatch(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_bWatchReload[client] = false;
    g_iReloadWeaponRef[client] = INVALID_ENT_REFERENCE;
    g_iReloadLastClip[client] = 0;
    g_iReloadIdleFrames[client] = 0;
}

bool IsWeaponReloading(int weapon)
{
    if (!IsValidWeaponEntity(weapon))
    {
        return false;
    }

    if (HasEntProp(weapon, Prop_Send, "m_bInReload")
        && GetEntProp(weapon, Prop_Send, "m_bInReload") != 0)
    {
        return true;
    }

    if (HasEntProp(weapon, Prop_Data, "m_bInReload")
        && GetEntProp(weapon, Prop_Data, "m_bInReload") != 0)
    {
        return true;
    }

    if (HasEntProp(weapon, Prop_Send, "m_reloadState")
        && GetEntProp(weapon, Prop_Send, "m_reloadState") != 0)
    {
        return true;
    }

    if (HasEntProp(weapon, Prop_Data, "m_reloadState")
        && GetEntProp(weapon, Prop_Data, "m_reloadState") != 0)
    {
        return true;
    }

    return false;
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

int GetRbsLanguage(int client)
{
    int language = GetClientLanguage(client);

    char code[16];
    char languageName[64];
    GetLanguageInfo(language, code, sizeof(code), languageName, sizeof(languageName));

    if (StrEqual(code, "es", false)
        || StrEqual(code, "las", false)
        || StrContains(code, "es", false) == 0)
    {
        return RbsLanguage_Spanish;
    }

    if (StrEqual(code, "bp", false)
        || StrEqual(code, "pt", false)
        || StrContains(code, "pt", false) == 0)
    {
        return RbsLanguage_Portuguese;
    }

    return RbsLanguage_English;
}

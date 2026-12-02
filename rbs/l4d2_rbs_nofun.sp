/*
 * l4d2_rbs_nofun
 *
 * Unlimited-grenade exploit logic derived from:
 * "[L4D & L4D2] Exploit Fix - Unlimited Grenades" by SilverShot.
 *
 * Fast-melee exploit logic derived from:
 * "Fast melee fix" by sheo.
 *
 * Projectile-velocity-transfer exploit logic derived from:
 * "Exploit Fix - Projectile Velocity Transfer"
 * by Buster "Mr. Zero" Nielsen.
 *
 * Drowning-health exploit logic derived from:
 * "[L4D & L4D2] Engine Fix" by raziEiL [disawar1].
 *
 *  *
 * Tank movement / fire behavior inspired by:
 * "L4D2 Tank-on-fire Speed Booster" by DarkNoghri && Dirka_Dirka.
 *
 * Copyright (C) 2014 Buster "Mr. Zero" Nielsen
 * Copyright (C) 2021 Silvers / SilverShot
 * Original works released under the GNU General Public License v3 or later.
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>

#define PLUGIN_VERSION "1.15"
#define TEAM_SURVIVOR 2
#define GRENADE_EXPLOIT_WINDOW 0.5
#define FAST_MELEE_SWING_INTERVAL 0.92
#define FAST_MELEE_SWITCH_DELAY 0.5
#define DROWN_FIRST_RESTORE_TIME 0.3
#define DROWN_RESTORE_TIME 2.0
#define DROWN_MAX_HEALTH_PER_RESTORE 10
#define DROWN_MAX_HEALTH 100
#define DROWN_CONSTANT_HEALTH 1
#define DROWN_MAX_TEMP_HEALTH (DROWN_MAX_HEALTH - DROWN_CONSTANT_HEALTH)
#define RBS_MAX_EDICTS 2048
#define BOSS_PROTECTION_SECONDS 1.0
#define TEAM_INFECTED 3
#define ZOMBIECLASS_TANK 8
#define BOSS_FIRE_DAMAGE_DISTANCE 500.0

/*
 * Rules:
 * 1. No plugin ConVars and no config file.
 * 2. Always enabled.
 * 3. Unlimited-throwable, fast-melee, projectile velocity-transfer and
 *    drowning/temp-health exploit fixes remain enabled.
 * 4. NOFUN does not use OnPlayerRunCmd or any ledge-specific timer.
 * 5. Tanks cannot be staggered.
 * 6. No Tank animation hook is used.
 */

public Plugin myinfo =
{
    name = "l4d2_rbs_nofun",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

float g_fGrenadeThrowTime[MAXPLAYERS + 1];
float g_fLastMeleeSwing[MAXPLAYERS + 1];
bool g_bWeaponSwitchHooked[MAXPLAYERS + 1];
Handle g_hDrownFixTimer[MAXPLAYERS + 1];
Handle g_hDrownRestoreTimer[MAXPLAYERS + 1];
int g_iDrownHealthToRestore[MAXPLAYERS + 1];
int g_iDrownLastKnownHealth[MAXPLAYERS + 1];
float g_fPainPillsDecayRate;
ConVar g_hPainPillsDecayRate;


bool g_bTankDamageHooked[MAXPLAYERS + 1];
bool g_bTankProtectionStarted[MAXPLAYERS + 1];
float g_fTankImmuneUntil[MAXPLAYERS + 1];

float g_fWitchDamageCooldownUntil[RBS_MAX_EDICTS];

public void OnPluginStart()
{
    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("weapon_fire", Event_WeaponFire);
    HookEvent("pills_used", Event_PillsUsed);
    HookEvent("player_hurt", Event_PlayerHurt);
    HookEvent("heal_success", Event_DrownStateReset);
    HookEvent("revive_success", Event_DrownStateReset);
    HookEvent("player_incapacitated", Event_DrownStateReset);

    HookEvent("tank_spawn", Event_TankSpawn);
    HookEvent("witch_spawn", Event_WitchSpawn);
    HookEvent("witch_harasser_set", Event_WitchHarasserSet, EventHookMode_Post);
    HookEvent("witch_killed", Event_WitchKilled, EventHookMode_Post);



    g_hPainPillsDecayRate = FindConVar("pain_pills_decay_rate");
    if (g_hPainPillsDecayRate != null)
    {
        g_fPainPillsDecayRate = g_hPainPillsDecayRate.FloatValue;
        g_hPainPillsDecayRate.AddChangeHook(ConVarChanged_PainPillsDecayRate);
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        g_fGrenadeThrowTime[client] = 0.0;
        g_fLastMeleeSwing[client] = 0.0;
        g_bWeaponSwitchHooked[client] = false;
        g_hDrownFixTimer[client] = null;
        g_hDrownRestoreTimer[client] = null;
        g_iDrownHealthToRestore[client] = 0;
        g_iDrownLastKnownHealth[client] = 0;
        g_bTankDamageHooked[client] = false;
        g_bTankProtectionStarted[client] = false;
        g_fTankImmuneUntil[client] = 0.0;

        if (IsClientInGame(client))
        {
            EnsureTankDamageHook(client);

            if (!IsFakeClient(client))
            {
                EnsureWeaponSwitchHook(client);
            }
        }
    }

    int witch = -1;
    while ((witch = FindEntityByClassname(witch, "witch")) != -1)
    {
        EnsureWitchDamageHook(witch);
    }
}



public void OnPluginEnd()
{
}

public void OnMapStart()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        g_bTankProtectionStarted[client] = false;
        g_fTankImmuneUntil[client] = 0.0;
    }
}

public void OnClientPutInServer(int client)
{
    g_fGrenadeThrowTime[client] = 0.0;
    g_fLastMeleeSwing[client] = 0.0;
    g_bWeaponSwitchHooked[client] = false;
    ResetDrownState(client);
    g_bTankDamageHooked[client] = false;
    g_bTankProtectionStarted[client] = false;
    g_fTankImmuneUntil[client] = 0.0;
    
    EnsureTankDamageHook(client);

    if (!IsFakeClient(client))
    {
        EnsureWeaponSwitchHook(client);
    }
}

public void OnClientDisconnect(int client)
{
    g_fGrenadeThrowTime[client] = 0.0;
    g_fLastMeleeSwing[client] = 0.0;
    g_bWeaponSwitchHooked[client] = false;
    ResetDrownState(client);

    g_bTankDamageHooked[client] = false;
    g_bTankProtectionStarted[client] = false;
    g_fTankImmuneUntil[client] = 0.0;
    }


public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        g_fGrenadeThrowTime[client] = 0.0;
        g_fLastMeleeSwing[client] = 0.0;
        ResetDrownState(client);

        g_bTankProtectionStarted[client] = false;
        g_fTankImmuneUntil[client] = 0.0;

        if (IsHumanSurvivorAlive(client) && IsDrownPropMismatched(client))
        {
            EqualizeDrownProps(client);
        }
    }
}

public void ConVarChanged_PainPillsDecayRate(
    ConVar convar,
    const char[] oldValue,
    const char[] newValue
)
{
    g_fPainPillsDecayRate = convar.FloatValue;
}

public void Event_PlayerHurt(Event event, const char[] name, bool dontBroadcast)
{
    if (!(event.GetInt("type") & DMG_DROWN))
    {
        return;
    }

    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsHumanSurvivorAlive(client) || IsSurvivorIncapacitated(client))
    {
        return;
    }

    int health = event.GetInt("health");

    if (health == DROWN_CONSTANT_HEALTH)
    {
        int damage = event.GetInt("dmg_health");

        if (g_iDrownLastKnownHealth[client] > 0
            && damage >= g_iDrownLastKnownHealth[client])
        {
            damage -= g_iDrownLastKnownHealth[client];
            g_iDrownLastKnownHealth[client] -= DROWN_CONSTANT_HEALTH;
        }

        if (g_iDrownHealthToRestore[client] < 0)
        {
            g_iDrownHealthToRestore[client] = 0;
        }

        if (g_iDrownHealthToRestore[client] == 0)
        {
            KillDrownRestoreTimer(client);
            CreateTimer(
                DROWN_FIRST_RESTORE_TIME,
                Timer_CheckDrownRestoring,
                GetClientUserId(client),
                TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
            );
        }

        g_iDrownHealthToRestore[client] += damage;

        DataPack pack = new DataPack();
        pack.WriteCell(GetClientUserId(client));
        pack.WriteCell(
            GetEntProp(client, Prop_Data, "m_idrowndmg")
            + g_iDrownLastKnownHealth[client]
        );

        CreateTimer(
            0.1,
            Timer_SetDrownDamage,
            pack,
            TIMER_DATA_HNDL_CLOSE | TIMER_FLAG_NO_MAPCHANGE
        );

        g_iDrownLastKnownHealth[client] = 0;
    }
    else
    {
        g_iDrownLastKnownHealth[client] = health;
    }
}

public Action Timer_SetDrownDamage(Handle timer, DataPack pack)
{
    pack.Reset();

    int client = GetClientOfUserId(pack.ReadCell());
    int drownDamage = pack.ReadCell();

    if (!IsHumanSurvivorAlive(client))
    {
        return Plugin_Stop;
    }

    SetEntProp(client, Prop_Data, "m_idrowndmg", drownDamage);
    return Plugin_Stop;
}

public Action Timer_CheckDrownRestoring(Handle timer, any userId)
{
    int client = GetClientOfUserId(userId);

    if (!IsHumanSurvivorAlive(client)
        || g_iDrownHealthToRestore[client] <= 0)
    {
        if (client > 0 && client <= MaxClients)
        {
            g_iDrownHealthToRestore[client] = 0;
        }

        return Plugin_Stop;
    }

    if (IsSurvivorUnderWater(client))
    {
        return Plugin_Continue;
    }

    float restoreDifference = float(
        GetEntProp(client, Prop_Data, "m_idrowndmg")
        - GetEntProp(client, Prop_Data, "m_idrownrestored")
    );

    if (restoreDifference <= 0.0)
    {
        KillDrownRestoreTimer(client);
        g_hDrownRestoreTimer[client] = CreateTimer(
            DROWN_RESTORE_TIME,
            Timer_RestoreDrownTempHealth,
            GetClientUserId(client),
            TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
        );

        return Plugin_Stop;
    }

    int restoreCount =
        RoundToCeil(restoreDifference / float(DROWN_MAX_HEALTH_PER_RESTORE));

    CreateTimer(
        DROWN_RESTORE_TIME * float(restoreCount),
        Timer_StartDrownTempHealthRestore,
        GetClientUserId(client),
        TIMER_FLAG_NO_MAPCHANGE
    );

    return Plugin_Stop;
}

public Action Timer_StartDrownTempHealthRestore(Handle timer, any userId)
{
    int client = GetClientOfUserId(userId);

    if (!IsHumanSurvivorAlive(client)
        || g_iDrownHealthToRestore[client] <= 0)
    {
        return Plugin_Stop;
    }

    KillDrownRestoreTimer(client);

    g_hDrownRestoreTimer[client] = CreateTimer(
        DROWN_RESTORE_TIME,
        Timer_RestoreDrownTempHealth,
        GetClientUserId(client),
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );

    return Plugin_Stop;
}

public Action Timer_RestoreDrownTempHealth(Handle timer, any userId)
{
    int client = GetClientOfUserId(userId);

    if (!IsHumanSurvivorAlive(client)
        || g_iDrownHealthToRestore[client] <= 0)
    {
        if (client > 0 && client <= MaxClients)
        {
            ClearDrownRestoreVars(client);
        }

        return Plugin_Stop;
    }

    if (!IsSurvivorUnderWater(client) && !IsDrownPropMismatched(client))
    {
        float tempHealth = GetSurvivorTempHealth(client);

        int limit =
            DROWN_MAX_TEMP_HEALTH
            - (GetClientHealth(client) + RoundToFloor(tempHealth));

        int amount =
            g_iDrownHealthToRestore[client] >= DROWN_MAX_HEALTH_PER_RESTORE
            ? DROWN_MAX_HEALTH_PER_RESTORE
            : g_iDrownHealthToRestore[client];

        if (amount > limit)
        {
            amount = limit;
            g_iDrownHealthToRestore[client] = 0;

            if (amount <= 0)
            {
                return Plugin_Continue;
            }
        }

        SetSurvivorTempHealth(client, tempHealth + float(amount));
        g_iDrownHealthToRestore[client] -= DROWN_MAX_HEALTH_PER_RESTORE;
    }

    return Plugin_Continue;
}

public void Event_DrownStateReset(Event event, const char[] name, bool dontBroadcast)
{
    char key[16];

    if (StrEqual(name, "player_incapacitated"))
    {
        strcopy(key, sizeof(key), "userid");
    }
    else
    {
        strcopy(key, sizeof(key), "subject");
    }

    int client = GetClientOfUserId(event.GetInt(key));

    if (!IsHumanSurvivorAlive(client))
    {
        return;
    }

    if (IsDrownPropMismatched(client))
    {
        ClearDrownRestoreVars(client);
        EqualizeDrownProps(client);
    }
}

public void Event_PillsUsed(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));

    if (!IsHumanSurvivorAlive(client) || !IsDrownPropMismatched(client))
    {
        return;
    }

    KillDrownFixTimer(client);

    g_hDrownFixTimer[client] = CreateTimer(
        0.0,
        Timer_FixDrownTempHealth,
        GetClientUserId(client),
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );
}

public Action Timer_FixDrownTempHealth(Handle timer, any userId)
{
    int client = GetClientOfUserId(userId);

    if (IsHumanSurvivorAlive(client) && !IsSurvivorIncapacitated(client))
    {
        float tempHealth = GetSurvivorTempHealth(client);

        if (tempHealth > 0.0)
        {
            int health = GetClientHealth(client);

            if ((health + RoundToFloor(tempHealth)) > DROWN_MAX_TEMP_HEALTH)
            {
                SetSurvivorTempHealth(
                    client,
                    float(DROWN_MAX_HEALTH - health)
                );
            }
        }

        if (IsDrownPropMismatched(client))
        {
            return Plugin_Continue;
        }
    }

    if (client > 0 && client <= MaxClients)
    {
        g_hDrownFixTimer[client] = null;
    }

    return Plugin_Stop;
}

void ResetDrownState(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    KillDrownRestoreTimer(client);
    KillDrownFixTimer(client);

    g_iDrownHealthToRestore[client] = 0;
    g_iDrownLastKnownHealth[client] = 0;
}

void ClearDrownRestoreVars(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    KillDrownRestoreTimer(client);
    g_iDrownHealthToRestore[client] = 0;
    g_iDrownLastKnownHealth[client] = 0;
}

void KillDrownRestoreTimer(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    if (g_hDrownRestoreTimer[client] != null)
    {
        delete g_hDrownRestoreTimer[client];
        g_hDrownRestoreTimer[client] = null;
    }
}

void KillDrownFixTimer(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    if (g_hDrownFixTimer[client] != null)
    {
        delete g_hDrownFixTimer[client];
        g_hDrownFixTimer[client] = null;
    }
}

bool IsSurvivorUnderWater(int client)
{
    return GetEntProp(client, Prop_Send, "m_nWaterLevel") == 3;
}

bool IsSurvivorIncapacitated(int client)
{
    return GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0;
}

bool IsDrownPropMismatched(int client)
{
    return GetEntProp(client, Prop_Data, "m_idrowndmg")
        != GetEntProp(client, Prop_Data, "m_idrownrestored");
}

void EqualizeDrownProps(int client)
{
    SetEntProp(
        client,
        Prop_Data,
        "m_idrownrestored",
        GetEntProp(client, Prop_Data, "m_idrowndmg")
    );
}

void SetSurvivorTempHealth(int client, float health)
{
    SetEntPropFloat(client, Prop_Send, "m_healthBufferTime", GetGameTime());
    SetEntPropFloat(client, Prop_Send, "m_healthBuffer", health);
}

float GetSurvivorTempHealth(int client)
{
    float tempHealth = GetEntPropFloat(client, Prop_Send, "m_healthBuffer");

    tempHealth -=
        (GetGameTime() - GetEntPropFloat(client, Prop_Send, "m_healthBufferTime"))
        * g_fPainPillsDecayRate;

    return tempHealth < 0.0 ? 0.0 : tempHealth;
}



bool IsWitch(int entity)
{
    if (entity <= MaxClients || entity >= RBS_MAX_EDICTS || !IsValidEntity(entity))
    {
        return false;
    }

    char classname[32];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, "witch");
}

void EnsureWitchDamageHook(int witch)
{
    if (!IsWitch(witch))
    {
        return;
    }

    SDKHook(witch, SDKHook_OnTakeDamage, OnNoFunWitchTakeDamage);
}

public Action OnNoFunWitchTakeDamage(
    int victim,
    int &attacker,
    int &inflictor,
    float &damage,
    int &damagetype,
    int &weapon,
    float damageForce[3],
    float damagePosition[3]
)
{
    if (!IsWitch(victim) || damage <= 0.0)
    {
        return Plugin_Continue;
    }

    float now = GetGameTime();

    if (now < g_fWitchDamageCooldownUntil[victim])
    {
        damage = 0.0;
        return Plugin_Changed;
    }

    g_fWitchDamageCooldownUntil[victim] = now + BOSS_PROTECTION_SECONDS;

    return Plugin_Continue;
}

public void Event_WitchSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int witch = event.GetInt("witchid");
    if (IsWitch(witch))
    {
        g_fWitchDamageCooldownUntil[witch] = 0.0;
        EnsureWitchDamageHook(witch);
    }
}

public void Event_WitchHarasserSet(Event event, const char[] name, bool dontBroadcast)
{
    if (!event.GetBool("first"))
    {
        return;
    }

    int witch = event.GetInt("witchid");
    if (IsWitch(witch))
    {
        g_fWitchDamageCooldownUntil[witch] = GetGameTime() + BOSS_PROTECTION_SECONDS;
    }
}

public void Event_WitchKilled(Event event, const char[] name, bool dontBroadcast)
{
    int witch = event.GetInt("witchid");
    if (witch > MaxClients && witch < RBS_MAX_EDICTS)
    {
        g_fWitchDamageCooldownUntil[witch] = 0.0;
    }
}

void EnsureTankDamageHook(int client)
{
    if (client < 1
        || client > MaxClients
        || !IsClientInGame(client)
        || g_bTankDamageHooked[client])
    {
        return;
    }

    SDKHook(client, SDKHook_OnTakeDamage, OnNoFunTankTakeDamage);
    g_bTankDamageHooked[client] = true;
}

public Action OnNoFunTankTakeDamage(
    int victim,
    int &attacker,
    int &inflictor,
    float &damage,
    int &damagetype,
    int &weapon,
    float damageForce[3],
    float damagePosition[3]
)
{
    if (!IsTankClient(victim) || damage <= 0.0)
    {
        return Plugin_Continue;
    }

    float now = GetGameTime();

    if (!g_bTankProtectionStarted[victim]
        && IsSurvivorDamageSource(attacker))
    {
        g_bTankProtectionStarted[victim] = true;
        g_fTankImmuneUntil[victim] = now + BOSS_PROTECTION_SECONDS;

        damage = 0.0;
        return Plugin_Changed;
    }

    if (g_bTankProtectionStarted[victim]
        && now < g_fTankImmuneUntil[victim])
    {
        damage = 0.0;
        return Plugin_Changed;
    }

    if (damagetype & DMG_BURN)
    {
        float distance =
            GetNearestStandingSurvivorDistanceToEntity(victim);

        if (distance > BOSS_FIRE_DAMAGE_DISTANCE)
        {
            damage = 0.0;
            return Plugin_Changed;
        }
    }

    return Plugin_Continue;
}


public Action L4D2_OnStagger(int client, int source)
{
    if (IsTankClient(client))
    {
        return Plugin_Handled;
    }

    return Plugin_Continue;
}

float GetNearestStandingSurvivorDistanceToEntity(int entity)
{
    if (entity <= 0 || !IsValidEntity(entity))
    {
        return -1.0;
    }

    float entityPos[3];

    if (entity <= MaxClients)
    {
        if (!IsClientInGame(entity))
        {
            return -1.0;
        }

        GetClientAbsOrigin(entity, entityPos);
    }
    else
    {
        GetEntPropVector(entity, Prop_Data, "m_vecAbsOrigin", entityPos);
    }

    float bestDistance = -1.0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsStandingSurvivorTarget(client))
        {
            continue;
        }

        float survivorPos[3];
        GetClientAbsOrigin(client, survivorPos);

        float distance = GetVectorDistance(entityPos, survivorPos);

        if (bestDistance < 0.0 || distance < bestDistance)
        {
            bestDistance = distance;
        }
    }

    return bestDistance;
}

bool IsTankClient(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == TEAM_INFECTED
        && IsPlayerAlive(client)
        && GetEntProp(client, Prop_Send, "m_zombieClass") == ZOMBIECLASS_TANK;
}

public Action L4D2_OnEntityShoved(
    int client,
    int entity,
    int weapon,
    float vecDir[3],
    bool bIsHighPounce
)
{
    /*
     * Survivor M2/entity shove is never allowed to stagger either NOFUN boss.
     */
    if (IsTankClient(entity))
    {
        return Plugin_Handled;
    }

    return Plugin_Continue;
}

public void Event_TankSpawn(
    Event event,
    const char[] name,
    bool dontBroadcast
)
{
    int tank = GetClientOfUserId(event.GetInt("userid"));
    if (tank < 1 || tank > MaxClients)
    {
        return;
    }

    EnsureTankDamageHook(tank);
    g_bTankProtectionStarted[tank] = false;
    g_fTankImmuneUntil[tank] = 0.0;
}


bool IsStandingSurvivorTarget(int client)
{
    if (client < 1
        || client > MaxClients
        || !IsClientInGame(client)
        || GetClientTeam(client) != TEAM_SURVIVOR
        || !IsPlayerAlive(client))
    {
        return false;
    }

    if (GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0)
    {
        return false;
    }

    if (IsLedgeHangingSurvivor(client))
    {
        return false;
    }

    return true;
}

bool IsLedgeHangingSurvivor(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && IsPlayerAlive(client)
        && GetClientTeam(client) == TEAM_SURVIVOR
        && HasEntProp(client, Prop_Send, "m_isHangingFromLedge")
        && GetEntProp(client, Prop_Send, "m_isHangingFromLedge", 1) != 0;
}

bool IsSurvivorDamageSource(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == TEAM_SURVIVOR;
}

public void Event_WeaponFire(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsHumanSurvivorAlive(client))
    {
        return;
    }

    char weaponName[32];
    event.GetString("weapon", weaponName, sizeof(weaponName));

    if (StrEqual(weaponName, "pipe_bomb")
        || StrEqual(weaponName, "molotov")
        || StrEqual(weaponName, "vomitjar"))
    {
        g_fGrenadeThrowTime[client] = GetGameTime();
        return;
    }

    if (StrEqual(weaponName, "melee"))
    {
        g_fLastMeleeSwing[client] = GetGameTime();
    }
}

void EnsureWeaponSwitchHook(int client)
{
    if (client < 1
        || client > MaxClients
        || !IsClientInGame(client)
        || IsFakeClient(client)
        || g_bWeaponSwitchHooked[client])
    {
        return;
    }

    SDKHook(client, SDKHook_WeaponSwitchPost, OnWeaponSwitched);
    g_bWeaponSwitchHooked[client] = true;
}

public void OnWeaponSwitched(int client, int weapon)
{
    if (!IsHumanSurvivorAlive(client)
        || weapon <= MaxClients
        || !IsValidEntity(weapon))
    {
        return;
    }

    char classname[32];
    GetEntityClassname(weapon, classname, sizeof(classname));

    if (!StrEqual(classname, "weapon_melee"))
    {
        return;
    }

    /*
     * Fast melee fix:
     *
     * Switching away from and back to a melee weapon must not bypass the
     * normal attack recovery. Keep the original fix timings:
     *   last real swing + 0.92 seconds
     *   current switch time + 0.50 seconds
     * and enforce whichever is later.
     */
    float now = GetGameTime();
    float nextFromSwing = g_fLastMeleeSwing[client] + FAST_MELEE_SWING_INTERVAL;
    float nextFromSwitch = now + FAST_MELEE_SWITCH_DELAY;
    float nextAttack = (nextFromSwing > nextFromSwitch) ? nextFromSwing : nextFromSwitch;

    SetEntPropFloat(weapon, Prop_Send, "m_flNextPrimaryAttack", nextAttack);
}

public void OnEntityCreated(int entity, const char[] classname)
{

    bool survivorThrowable =
        StrEqual(classname, "pipe_bomb_projectile")
        || StrEqual(classname, "molotov_projectile")
        || StrEqual(classname, "vomitjar_projectile");

    /*
     * Unlimited-grenade exploit fix:
     * only Survivor throwables need the post-spawn inventory check.
     */
    if (survivorThrowable)
    {
        RequestFrame(Frame_CheckGrenadeExploit, EntIndexToEntRef(entity));
    }

    /*
     * Projectile Velocity Transfer exploit fix:
     *
     * Hook every projectile type used by the original fix. Survivors can
     * otherwise abuse projectile collision to gain unintended velocity and
     * reach positions that normal movement cannot access.
     */
    if (survivorThrowable
        || StrEqual(classname, "grenade_launcher_projectile")
        || StrEqual(classname, "spitter_projectile"))
    {
        SDKHook(entity, SDKHook_Touch, OnProjectileTouch);
    }
}

public Action OnProjectileTouch(int entity, int client)
{
    if (!IsHumanSurvivorAlive(client))
    {
        return Plugin_Continue;
    }

    /*
     * Preserve legitimate standing/contact behavior. The exploit fix only
     * applies when the projectile is not the Survivor's actual ground entity.
     */
    if (GetEntPropEnt(client, Prop_Data, "m_hGroundEntity") == entity)
    {
        return Plugin_Continue;
    }

    float velocity[3];
    GetEntPropVector(client, Prop_Data, "m_vecVelocity", velocity);

    /*
     * Re-apply the Survivor's existing velocity at touch time. This prevents
     * the projectile collision response from donating additional momentum.
     */
    TeleportEntity(client, NULL_VECTOR, NULL_VECTOR, velocity);

    return Plugin_Continue;
}

public void Frame_CheckGrenadeExploit(int entityRef)
{
    int entity = EntRefToEntIndex(entityRef);
    if (entity == INVALID_ENT_REFERENCE)
    {
        return;
    }

    int client = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
    if (!IsHumanSurvivorAlive(client))
    {
        return;
    }

    if ((GetGameTime() - g_fGrenadeThrowTime[client]) >= GRENADE_EXPLOIT_WINDOW)
    {
        return;
    }

    /*
     * Once the thrown projectile exists, a legitimate throw should no longer
     * leave another throwable usable in slot 2. If one is still there inside
     * the exploit window, remove that leftover entity.
     */
    int throwable = GetPlayerWeaponSlot(client, 2);
    if (throwable != -1 && IsValidEntity(throwable))
    {
        RemovePlayerItem(client, throwable);
        RemoveEntity(throwable);
    }
}

bool IsHumanSurvivorAlive(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client)
        && GetClientTeam(client) == TEAM_SURVIVOR
        && IsPlayerAlive(client);
}

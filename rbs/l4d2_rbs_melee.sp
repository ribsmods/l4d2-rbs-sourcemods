#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>

#define PLUGIN_VERSION "1.0.6"

#define TEAM_SURVIVOR 2
#define TEAM_INFECTED 3

#define CHAINSAW_CLASS "weapon_chainsaw"
#define CHAINSAW_NAME "chainsaw"
#define MELEE_CLASS "weapon_melee"
#define PAN_SCRIPT_NAME "frying_pan"
#define GUITAR_SCRIPT_NAME "electric_guitar"

#define CHAINSAW_MAX_FUEL 30
#define CHAINSAW_HALF_FUEL (CHAINSAW_MAX_FUEL / 2)
#define TEMP_HEALTH_CAP 100
#define TEMP_HEALTH_PER_HIT 5

#define MAX_ENTITY_INDEX 2048
#define GAMEDATA_NAME "l4d2_rbs_melee"

public Plugin myinfo =
{
    name = "l4d2_rbs_melee",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

Handle g_hChainsawStopAttack = null;
ConVar g_hPainPillsDecayRate = null;

float g_fPainPillsDecayRate = 0.27;

bool g_bDamageHooked[MAX_ENTITY_INDEX + 1];
bool g_bStartSkipQueued[MAXPLAYERS + 1];
bool g_bFirstMeleeStaggerUsed[MAX_ENTITY_INDEX + 1];
bool g_bApplyingNpcStaggerDamage;


public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errMax, "l4d2_rbs_melee only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    LoadChainsawStopAttack();

    g_hPainPillsDecayRate = FindConVar("pain_pills_decay_rate");
    if (g_hPainPillsDecayRate != null)
    {
        g_fPainPillsDecayRate = g_hPainPillsDecayRate.FloatValue;
        g_hPainPillsDecayRate.AddChangeHook(OnPainPillsDecayRateChanged);
    }

    HookEvent("infected_death", Event_InfectedDeath, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerSpawn, EventHookMode_Post);
    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("witch_killed", Event_WitchKilled, EventHookMode_Post);

    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client))
        {
            HookClient(client);
        }
    }

    HookExistingNpcTargets();
}

public void OnPainPillsDecayRateChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
    g_fPainPillsDecayRate = convar.FloatValue;
}

public void OnClientPutInServer(int client)
{
    HookClient(client);
}

public void OnClientDisconnect(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_bDamageHooked[client] = false;
    g_bStartSkipQueued[client] = false;
    g_bFirstMeleeStaggerUsed[client] = false;
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (IsStaggerableNpcClass(classname))
    {
        HookDamageTarget(entity);
    }
}

public void OnEntityDestroyed(int entity)
{
    if (entity > 0 && entity <= MAX_ENTITY_INDEX)
    {
        g_bDamageHooked[entity] = false;
        g_bFirstMeleeStaggerUsed[entity] = false;
    }
}

void HookClient(int client)
{
    HookDamageTarget(client);
    SDKHook(client, SDKHook_WeaponSwitchPost, OnWeaponSwitchPost);
}

void HookExistingNpcTargets()
{
    int maxEntities = GetMaxEntities();
    if (maxEntities > MAX_ENTITY_INDEX + 1)
    {
        maxEntities = MAX_ENTITY_INDEX + 1;
    }

    char classname[64];

    for (int entity = MaxClients + 1; entity < maxEntities; entity++)
    {
        if (!IsValidEntity(entity))
        {
            continue;
        }

        GetEntityClassname(entity, classname, sizeof(classname));

        if (IsStaggerableNpcClass(classname))
        {
            HookDamageTarget(entity);
        }
    }
}

void HookDamageTarget(int entity)
{
    if (entity <= 0 || entity > MAX_ENTITY_INDEX || g_bDamageHooked[entity])
    {
        return;
    }

    SDKHook(entity, SDKHook_OnTakeDamage, OnTakeDamage);
    g_bDamageHooked[entity] = true;
}

public void OnWeaponSwitchPost(int client, int weapon)
{
    if (!IsAliveSurvivor(client) || !IsChainsawEntity(weapon))
    {
        return;
    }

    if (g_bStartSkipQueued[client])
    {
        return;
    }

    g_bStartSkipQueued[client] = true;
    SDKHook(client, SDKHook_PostThink, OnChainsawPostThink);
}

public void OnChainsawPostThink(int client)
{
    SDKUnhook(client, SDKHook_PostThink, OnChainsawPostThink);
    g_bStartSkipQueued[client] = false;

    if (!IsAliveSurvivor(client))
    {
        return;
    }

    int chainsaw = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
    if (!IsChainsawEntity(chainsaw))
    {
        return;
    }

    SDKCall(g_hChainsawStopAttack, chainsaw);

    if (HasEntProp(chainsaw, Prop_Send, "m_flPlaybackRate"))
    {
        SetEntPropFloat(chainsaw, Prop_Send, "m_flPlaybackRate", 1.0);
    }

    if (HasEntProp(chainsaw, Prop_Send, "m_flCycle"))
    {
        SetEntPropFloat(chainsaw, Prop_Send, "m_flCycle", 1.0);
    }

    int viewmodel = GetEntPropEnt(client, Prop_Send, "m_hViewModel");
    if (viewmodel > MaxClients && IsValidEntity(viewmodel)
        && HasEntProp(viewmodel, Prop_Send, "m_nLayerSequence"))
    {
        SetEntProp(viewmodel, Prop_Send, "m_nLayerSequence", 3);
    }
}

public Action OnTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damageType)
{
    if (g_bApplyingNpcStaggerDamage)
    {
        return Plugin_Continue;
    }

    int weapon = GetSupportedHitWeapon(attacker, inflictor);

    if (weapon == -1 || victim == attacker)
    {
        return Plugin_Continue;
    }

    bool chainsawHit = IsChainsawEntity(weapon);
    bool meleeHit = IsMeleeEntity(weapon);
    bool healingMeleeHit = chainsawHit || IsHealingMeleeEntity(weapon);

    if (healingMeleeHit && damage > 0.0 && IsZombieTarget(victim))
    {
        GiveMeleeTempHealth(attacker);
    }

    // Chainsaw keeps its existing always-stagger behavior.
    if (chainsawHit && IsValidStaggerTarget(victim))
    {
        StaggerMeleeVictim(attacker, victim);

        if (victim <= MaxClients
            && GetClientTeam(victim) == TEAM_SURVIVOR
            && GetClientTeam(attacker) == TEAM_SURVIVOR)
        {
            damage = 0.0;
            return Plugin_Changed;
        }

        return Plugin_Continue;
    }

    // Every other melee weapon staggers a Special/Tank/Witch only on the
    // first damaging melee hit received by that spawned target.
    if (meleeHit
        && damage > 0.0
        && IsFirstMeleeStaggerTarget(victim)
        && !g_bFirstMeleeStaggerUsed[victim])
    {
        g_bFirstMeleeStaggerUsed[victim] = true;
        StaggerMeleeVictim(attacker, victim);
    }

    return Plugin_Continue;
}


public Action Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));

    if (client > 0 && client <= MaxClients)
    {
        g_bFirstMeleeStaggerUsed[client] = false;
    }

    return Plugin_Continue;
}

public Action Event_InfectedDeath(Event event, const char[] name, bool dontBroadcast)
{
    int attacker = GetClientOfUserId(event.GetInt("attacker"));
    RefillChainsaw(attacker);
    return Plugin_Continue;
}

public Action Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int attacker = GetClientOfUserId(event.GetInt("attacker"));
    int victim = GetClientOfUserId(event.GetInt("userid"));

    if (attacker == victim)
    {
        return Plugin_Continue;
    }

    char weapon[32];
    event.GetString("weapon", weapon, sizeof(weapon));

    if (!IsChainsawWeaponName(weapon))
    {
        return Plugin_Continue;
    }

    RefillChainsaw(attacker);
    return Plugin_Continue;
}

public Action Event_WitchKilled(Event event, const char[] name, bool dontBroadcast)
{
    int attacker = GetClientOfUserId(event.GetInt("userid"));
    RefillChainsaw(attacker);
    return Plugin_Continue;
}

void RefillChainsaw(int client)
{
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    int chainsaw = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
    if (!IsChainsawEntity(chainsaw) || !HasEntProp(chainsaw, Prop_Data, "m_iClip1"))
    {
        return;
    }

    int fuel = GetEntProp(chainsaw, Prop_Data, "m_iClip1");
    if (fuel >= CHAINSAW_MAX_FUEL)
    {
        return;
    }

    if (fuel < 0)
    {
        fuel = 0;
    }

    int newFuel;

    if (fuel > CHAINSAW_HALF_FUEL)
    {
        newFuel = CHAINSAW_MAX_FUEL;
    }
    else
    {
        newFuel = fuel + CHAINSAW_HALF_FUEL;

        if (newFuel > CHAINSAW_MAX_FUEL)
        {
            newFuel = CHAINSAW_MAX_FUEL;
        }
    }

    SetChainsawFuel(chainsaw, newFuel);
}

int GetSupportedHitWeapon(int attacker, int inflictor)
{
    if (!IsAliveSurvivor(attacker))
    {
        return -1;
    }

    if (IsSupportedWeaponEntity(inflictor))
    {
        return inflictor;
    }

    if (inflictor != attacker)
    {
        return -1;
    }

    int activeWeapon = GetEntPropEnt(attacker, Prop_Send, "m_hActiveWeapon");
    return IsSupportedWeaponEntity(activeWeapon) ? activeWeapon : -1;
}

bool IsSupportedWeaponEntity(int weapon)
{
    return IsChainsawEntity(weapon) || IsMeleeEntity(weapon);
}

bool IsMeleeEntity(int weapon)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return false;
    }

    char classname[32];
    GetEntityClassname(weapon, classname, sizeof(classname));
    return StrEqual(classname, MELEE_CLASS, false);
}

bool IsHealingMeleeEntity(int weapon)
{
    return IsMeleeScriptEntity(weapon, PAN_SCRIPT_NAME)
        || IsMeleeScriptEntity(weapon, GUITAR_SCRIPT_NAME);
}

bool IsMeleeScriptEntity(int weapon, const char[] expectedScriptName)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return false;
    }

    char classname[32];
    GetEntityClassname(weapon, classname, sizeof(classname));

    if (!StrEqual(classname, MELEE_CLASS, false))
    {
        return false;
    }

    char scriptName[64];
    GetMeleeScriptName(weapon, scriptName, sizeof(scriptName));
    return StrEqual(scriptName, expectedScriptName, false);
}

void GetMeleeScriptName(int weapon, char[] scriptName, int maxLength)
{
    scriptName[0] = '\0';

    if (HasEntProp(weapon, Prop_Data, "m_strMapSetScriptName"))
    {
        GetEntPropString(weapon, Prop_Data, "m_strMapSetScriptName", scriptName, maxLength);
    }
    else if (HasEntProp(weapon, Prop_Send, "m_strMapSetScriptName"))
    {
        GetEntPropString(weapon, Prop_Send, "m_strMapSetScriptName", scriptName, maxLength);
    }

    if (scriptName[0] != '\0')
    {
        return;
    }

    char model[PLATFORM_MAX_PATH];
    if (HasEntProp(weapon, Prop_Data, "m_ModelName"))
    {
        GetEntPropString(weapon, Prop_Data, "m_ModelName", model, sizeof(model));

        if (StrContains(model, PAN_SCRIPT_NAME, false) != -1)
        {
            strcopy(scriptName, maxLength, PAN_SCRIPT_NAME);
        }
        else if (StrContains(model, GUITAR_SCRIPT_NAME, false) != -1)
        {
            strcopy(scriptName, maxLength, GUITAR_SCRIPT_NAME);
        }
    }
}

bool IsValidStaggerTarget(int victim)
{
    if (victim <= 0 || victim > MAX_ENTITY_INDEX || !IsValidEntity(victim))
    {
        return false;
    }

    if (victim <= MaxClients)
    {
        if (!IsClientInGame(victim) || !IsPlayerAlive(victim))
        {
            return false;
        }

        int team = GetClientTeam(victim);
        return team == TEAM_SURVIVOR || team == TEAM_INFECTED;
    }

    char classname[64];
    GetEntityClassname(victim, classname, sizeof(classname));
    return IsStaggerableNpcClass(classname);
}

bool IsFirstMeleeStaggerTarget(int victim)
{
    if (victim <= 0 || victim > MAX_ENTITY_INDEX || !IsValidEntity(victim))
    {
        return false;
    }

    // All live infected-player classes qualify, including Tank.
    if (victim <= MaxClients)
    {
        return IsClientInGame(victim)
            && IsPlayerAlive(victim)
            && GetClientTeam(victim) == TEAM_INFECTED;
    }

    // For NPC entities, only Witch/Witch Bride qualify.
    // Common infected are intentionally excluded from the new first-hit rule.
    char classname[64];
    GetEntityClassname(victim, classname, sizeof(classname));

    return StrEqual(classname, "witch", false)
        || StrEqual(classname, "witch_bride", false);
}

bool IsZombieTarget(int victim)
{
    if (victim <= 0 || victim > MAX_ENTITY_INDEX || !IsValidEntity(victim))
    {
        return false;
    }

    if (victim <= MaxClients)
    {
        return IsClientInGame(victim)
            && IsPlayerAlive(victim)
            && GetClientTeam(victim) == TEAM_INFECTED;
    }

    char classname[64];
    GetEntityClassname(victim, classname, sizeof(classname));
    return IsStaggerableNpcClass(classname);
}

void StaggerMeleeVictim(int attacker, int victim)
{
    if (victim <= MaxClients)
    {
        float attackerOrigin[3];
        GetClientAbsOrigin(attacker, attackerOrigin);

        L4D_CancelStagger(victim);
        L4D_StaggerPlayer(victim, attacker, attackerOrigin);
        return;
    }

    StaggerCommonOrWitch(attacker, victim);
}

void StaggerCommonOrWitch(int attacker, int entity)
{
    if (!IsValidEntity(entity))
    {
        return;
    }

    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));

    if (!IsStaggerableNpcClass(classname))
    {
        return;
    }

    int hurt = CreateEntityByName("point_hurt");
    if (hurt <= MaxClients || !IsValidEntity(hurt))
    {
        return;
    }

    char oldName[128];
    char temporaryName[64];

    oldName[0] = '\0';
    GetEntPropString(entity, Prop_Data, "m_iName", oldName, sizeof(oldName));
    Format(temporaryName, sizeof(temporaryName), "rbs_melee_stagger_%d", entity);

    DispatchKeyValue(entity, "targetname", temporaryName);
    DispatchKeyValue(hurt, "DamageTarget", temporaryName);
    DispatchKeyValue(hurt, "Damage", "0.1");

    if (StrEqual(classname, "infected", false))
    {
        DispatchKeyValue(hurt, "DamageType", "33554432");
    }
    else
    {
        DispatchKeyValue(hurt, "DamageType", "64");
    }

    DispatchSpawn(hurt);

    float attackerOrigin[3];
    GetClientAbsOrigin(attacker, attackerOrigin);
    TeleportEntity(hurt, attackerOrigin, NULL_VECTOR, NULL_VECTOR);

    g_bApplyingNpcStaggerDamage = true;
    AcceptEntityInput(hurt, "Hurt", attacker, attacker);
    g_bApplyingNpcStaggerDamage = false;

    if (IsValidEntity(entity))
    {
        DispatchKeyValue(entity, "targetname", oldName);
    }

    if (IsValidEntity(hurt))
    {
        RemoveEntity(hurt);
    }
}

bool IsStaggerableNpcClass(const char[] classname)
{
    return StrEqual(classname, "infected", false)
        || StrEqual(classname, "witch", false)
        || StrEqual(classname, "witch_bride", false);
}

float GetTempHealth(int client)
{
    float buffer = GetEntPropFloat(client, Prop_Send, "m_healthBuffer");
    float bufferTime = GetEntPropFloat(client, Prop_Send, "m_healthBufferTime");
    float tempHealth = buffer - ((GetGameTime() - bufferTime) * g_fPainPillsDecayRate);

    return tempHealth < 0.0 ? 0.0 : tempHealth;
}

void SetTempHealth(int client, float amount)
{
    SetEntPropFloat(client, Prop_Send, "m_healthBuffer", amount);
    SetEntPropFloat(client, Prop_Send, "m_healthBufferTime", GetGameTime());
}

void GiveMeleeTempHealth(int client)
{
    if (GetEntProp(client, Prop_Send, "m_isIncapacitated")
        || GetEntProp(client, Prop_Send, "m_isHangingFromLedge"))
    {
        return;
    }

    int realHealth = GetClientHealth(client);
    float tempHealth = GetTempHealth(client);
    float combinedHealth = float(realHealth) + tempHealth;

    if (combinedHealth >= float(TEMP_HEALTH_CAP))
    {
        return;
    }

    float amountToGive = float(TEMP_HEALTH_PER_HIT);
    float missingToCap = float(TEMP_HEALTH_CAP) - combinedHealth;

    if (amountToGive > missingToCap)
    {
        amountToGive = missingToCap;
    }

    SetTempHealth(client, tempHealth + amountToGive);

    if (GetEntProp(client, Prop_Send, "m_isGoingToDie"))
    {
        SetEntProp(client, Prop_Send, "m_isGoingToDie", 0);
    }
}

void SetChainsawFuel(int chainsaw, int fuel)
{
    if (IsChainsawEntity(chainsaw) && HasEntProp(chainsaw, Prop_Data, "m_iClip1"))
    {
        SetEntProp(chainsaw, Prop_Data, "m_iClip1", fuel);
    }
}

bool IsAliveSurvivor(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && IsPlayerAlive(client)
        && GetClientTeam(client) == TEAM_SURVIVOR;
}

bool IsChainsawEntity(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }

    char classname[32];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, CHAINSAW_CLASS, false);
}

bool IsChainsawWeaponName(const char[] weapon)
{
    return StrEqual(weapon, CHAINSAW_NAME, false)
        || StrEqual(weapon, CHAINSAW_CLASS, false);
}

void LoadChainsawStopAttack()
{
    char path[PLATFORM_MAX_PATH];
    BuildPath(Path_SM, path, sizeof(path), "gamedata/%s.txt", GAMEDATA_NAME);

    if (!FileExists(path))
    {
        SetFailState("Missing required gamedata file: %s", path);
    }

    GameData gameData = new GameData(GAMEDATA_NAME);
    if (gameData == null)
    {
        SetFailState("Failed to load gamedata: %s.txt", GAMEDATA_NAME);
    }

    StartPrepSDKCall(SDKCall_Entity);

    if (!PrepSDKCall_SetFromConf(gameData, SDKConf_Signature, "CChainsaw::StopAttack"))
    {
        delete gameData;
        SetFailState("Failed to find signature: CChainsaw::StopAttack");
    }

    g_hChainsawStopAttack = EndPrepSDKCall();
    delete gameData;

    if (g_hChainsawStopAttack == null)
    {
        SetFailState("Failed to prepare SDKCall: CChainsaw::StopAttack");
    }
}

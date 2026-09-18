/**
 * l4d2_rbs_gnome.sp
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>
#include <multicolors>

#define PLUGIN_VERSION             "1.0.2"

#define MAXENTITIES                2048

#define TEAM_SURVIVOR              2
#define TEAM_INFECTED              3

#define GNOME_CLASSNAME            "weapon_gnome"
#define SHOVE_KILL_DAMAGE          100000.0
#define WITCH_SHOVE_DAMAGE         1000.0
#define SHOVE_CONFIRM_DAMAGE       100.0
#define GNOME_AIM_SHOVE_RANGE      125.0
#define GNOME_SHOVE_STAGGER_RADIUS  160.0

#define TEMP_HEALTH_CAP             100
#define TEMP_HEALTH_PER_KILL        5
#define PICKUP_CHAT_COOLDOWN         10.0

#define ZC_SMOKER                  1
#define ZC_BOOMER                  2
#define ZC_HUNTER                  3
#define ZC_SPITTER                 4
#define ZC_JOCKEY                  5
#define ZC_CHARGER                 6
#define ZC_TANK                    8

int g_iLastButtons[MAXPLAYERS + 1];

int g_iPendingKillAttackerUserid[MAXPLAYERS + 1];
int g_iPendingKillWeaponRef[MAXPLAYERS + 1];

ConVar g_hCvarChargerAllowShove = null;
ConVar g_hPainPillsDecayRate = null;
int g_iOldChargerAllowShove = 0;
bool g_bHasOldChargerAllowShove = false;

float g_fPainPillsDecayRate = 0.27;
float g_fNextPickupChatTime = 0.0;

enum AnnouncementLanguage
{
    Language_English = 0,
    Language_Portuguese,
    Language_Spanish,
    Language_Count
};

char g_sGnomePickupMessage[Language_Count][192] =
{
    "\x04[RBS GNOME]\x01 Shove the gnome into infected faces. They love it.",
    "\x04[RBS GNOME]\x01 Empurre o gnomo na cara dos infectados. Eles adoram.",
    "\x04[RBS GNOME]\x01 Empuja el gnomo contra la cara de los infectados. Les encanta."
};

public Plugin myinfo =
{
    name = "l4d2_rbs_gnome",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
    EngineVersion engine = GetEngineVersion();

    if (engine != Engine_Left4Dead2)
    {
        strcopy(error, err_max, "l4d2_rbs_gnome only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);
    HookEvent("infected_death", Event_InfectedDeath, EventHookMode_Post);
    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("witch_killed", Event_WitchKilled, EventHookMode_Post);

    g_hPainPillsDecayRate = FindConVar("pain_pills_decay_rate");
    if (g_hPainPillsDecayRate != null)
    {
        g_fPainPillsDecayRate = g_hPainPillsDecayRate.FloatValue;
        g_hPainPillsDecayRate.AddChangeHook(OnPainPillsDecayRateChanged);
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client))
        {
            HookClient(client);
        }
    }

    ApplyGameCvars();
    ResetRuntimeState();
}

public void OnPluginEnd()
{
    RestoreGameCvars();
}

public void OnMapStart()
{
    ApplyGameCvars();
    ResetRuntimeState();
}

public void OnMapEnd()
{
    ResetRuntimeState();
}

public void OnClientPutInServer(int client)
{
    HookClient(client);
}

public void OnClientDisconnect(int client)
{
    g_iLastButtons[client] = 0;
    g_iPendingKillAttackerUserid[client] = 0;
    g_iPendingKillWeaponRef[client] = INVALID_ENT_REFERENCE;
}

public void OnPainPillsDecayRateChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
    g_fPainPillsDecayRate = convar.FloatValue;
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ApplyGameCvars();
    ResetRuntimeState();
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    ResetRuntimeState();
}

public void Event_InfectedDeath(Event event, const char[] name, bool dontBroadcast)
{
    HandleGnomeKill(GetClientOfUserId(event.GetInt("attacker")), event);
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("userid"));
    int attacker = GetClientOfUserId(event.GetInt("attacker"));

    if (victim < 1 || victim > MaxClients)
        return;

    if (!IsClientInGame(victim) || GetClientTeam(victim) != TEAM_INFECTED)
        return;

    if (attacker == victim)
        return;

    HandleGnomeKill(attacker, event);
}

public void Event_WitchKilled(Event event, const char[] name, bool dontBroadcast)
{
    HandleGnomeKill(GetClientOfUserId(event.GetInt("userid")), event);
}

void HookClient(int client)
{
    SDKHook(client, SDKHook_WeaponEquipPost, OnWeaponEquipPost);
}

public void OnWeaponEquipPost(int client, int weapon)
{
    if (!IsHumanSurvivor(client) || !IsValidGnome(weapon))
        return;

    float now = GetGameTime();
    if (now < g_fNextPickupChatTime)
        return;

    g_fNextPickupChatTime = now + PICKUP_CHAT_COOLDOWN;

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsHumanSurvivor(recipient))
            continue;

        AnnouncementLanguage language = GetAnnouncementLanguage(recipient);
        CPrintToChat(recipient, "%s", g_sGnomePickupMessage[language]);
    }
}

AnnouncementLanguage GetAnnouncementLanguage(int client)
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

void ResetRuntimeState()
{
    g_fNextPickupChatTime = 0.0;

    for (int client = 1; client <= MaxClients; client++)
    {
        g_iLastButtons[client] = 0;
        g_iPendingKillAttackerUserid[client] = 0;
        g_iPendingKillWeaponRef[client] = INVALID_ENT_REFERENCE;
    }
}

void ApplyGameCvars()
{
    if (g_hCvarChargerAllowShove == null)
    {
        g_hCvarChargerAllowShove = FindConVar("z_charger_allow_shove");
    }

    if (g_hCvarChargerAllowShove != null)
    {
        if (!g_bHasOldChargerAllowShove)
        {
            g_iOldChargerAllowShove = g_hCvarChargerAllowShove.IntValue;
            g_bHasOldChargerAllowShove = true;
        }

        SetConVarInt(g_hCvarChargerAllowShove, 1, true, false);
    }
}

void RestoreGameCvars()
{
    if (g_hCvarChargerAllowShove != null && g_bHasOldChargerAllowShove)
    {
        SetConVarInt(g_hCvarChargerAllowShove, g_iOldChargerAllowShove, true, false);
    }

    g_bHasOldChargerAllowShove = false;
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
    bool pressingShove = ((buttons & IN_ATTACK2) != 0);
    bool startedShove = (pressingShove && ((g_iLastButtons[client] & IN_ATTACK2) == 0));

    g_iLastButtons[client] = buttons;

    if (!pressingShove)
        return Plugin_Continue;

    if (!IsValidSurvivor(client))
        return Plugin_Continue;

    if (!IsClientHoldingGnome(client))
        return Plugin_Continue;

    if (startedShove && CanStartGnomeShove(client))
    {
        StaggerNearbyInfected(client);
        TryAimedSpecialGnomeShoveKill(client);
    }

    return Plugin_Continue;
}

public Action L4D2_OnEntityShoved(int client, int entity, int weapon, float vecDir[3], bool bIsHighPounce)
{
    if (!IsValidSurvivor(client))
        return Plugin_Continue;

    if (!IsClientHoldingGnome(client))
        return Plugin_Continue;

    if (entity > 0 && entity <= MaxClients)
    {
        if (IsValidInfectedClient(entity))
        {
            KillShovedClient(client, entity);
        }

        return Plugin_Continue;
    }

    if (entity <= MaxClients)
        return Plugin_Continue;

    if (!IsValidEntity(entity))
        return Plugin_Continue;

    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));

    if (StrEqual(classname, "infected", false) || StrEqual(classname, "witch", false))
    {
        KillShovedEntity(client, entity);
    }

    return Plugin_Continue;
}

public Action L4D_OnShovedBySurvivor(int client, int victim, const float vecDir[3])
{
    if (!IsValidSurvivor(client))
        return Plugin_Continue;

    if (!IsClientHoldingGnome(client))
        return Plugin_Continue;

    if (!IsValidInfectedClient(victim))
        return Plugin_Continue;

    KillShovedClient(client, victim);

    return Plugin_Continue;
}

bool CanStartGnomeShove(int client)
{
    return L4D2Direct_GetNextShoveTime(client) <= GetGameTime();
}

void HandleGnomeKill(int client, Event event)
{
    if (!IsValidSurvivor(client))
        return;

    char weaponName[64];
    event.GetString("weapon", weaponName, sizeof(weaponName));

    bool identifiedAsGnome = IsGnomeWeaponName(weaponName);

    if (weaponName[0] != '\0' && !identifiedAsGnome)
        return;

    if (!identifiedAsGnome && !IsClientHoldingGnome(client))
        return;

    ResetShoveFatigue(client);
    GiveGnomeTempHealth(client);
}

bool IsGnomeWeaponName(const char[] weaponName)
{
    return StrEqual(weaponName, "gnome", false)
        || StrEqual(weaponName, GNOME_CLASSNAME, false)
        || StrContains(weaponName, "gnome", false) != -1;
}

void ResetShoveFatigue(int client)
{
    if (HasEntProp(client, Prop_Send, "m_iShovePenalty"))
    {
        SetEntProp(client, Prop_Send, "m_iShovePenalty", 0);
    }

    L4D2Direct_SetNextShoveTime(client, GetGameTime());
}

void StaggerNearbyInfected(int attacker)
{
    if (!IsValidSurvivor(attacker) || !IsClientHoldingGnome(attacker))
        return;

    float attackerPos[3];
    GetClientAbsOrigin(attacker, attackerPos);

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsValidInfectedClient(client))
            continue;

        if (IsInfectedGhost(client))
            continue;

        float targetPos[3];
        GetClientAbsOrigin(client, targetPos);

        if (GetVectorDistance(attackerPos, targetPos) > GNOME_SHOVE_STAGGER_RADIUS)
            continue;

        L4D_CancelStagger(client);
        L4D_StaggerPlayer(client, attacker, attackerPos);
    }

    int maxEntities = GetMaxEntities();

    if (maxEntities > MAXENTITIES)
    {
        maxEntities = MAXENTITIES;
    }

    for (int entity = MaxClients + 1; entity < maxEntities; entity++)
    {
        if (!IsValidEntity(entity))
            continue;

        char classname[64];
        GetEntityClassname(entity, classname, sizeof(classname));

        if (!StrEqual(classname, "infected", false)
            && !StrEqual(classname, "witch", false)
            && !StrEqual(classname, "witch_bride", false))
        {
            continue;
        }

        float targetPos[3];
        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", targetPos);

        if (GetVectorDistance(attackerPos, targetPos) > GNOME_SHOVE_STAGGER_RADIUS)
            continue;

        StaggerCommonOrWitch(attacker, entity, classname);
    }
}

void StaggerCommonOrWitch(int attacker, int entity, const char[] classname)
{
    if (!IsValidEntity(entity))
        return;

    int hurt = CreateEntityByName("point_hurt");

    if (hurt <= MaxClients || !IsValidEntity(hurt))
        return;

    char oldName[128];
    oldName[0] = '\0';
    GetEntPropString(entity, Prop_Data, "m_iName", oldName, sizeof(oldName));

    char targetName[64];
    Format(targetName, sizeof(targetName), "l4d2_rbs_gnome_stagger_%d", entity);

    DispatchKeyValue(hurt, "DamageTarget", targetName);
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

    float attackerPos[3];
    GetClientAbsOrigin(attacker, attackerPos);

    DispatchKeyValue(entity, "targetname", targetName);
    TeleportEntity(hurt, attackerPos, NULL_VECTOR, NULL_VECTOR);
    AcceptEntityInput(hurt, "Hurt", attacker, attacker);
    DispatchKeyValue(entity, "targetname", oldName);

    RemoveEntity(hurt);
}

bool TryAimedSpecialGnomeShoveKill(int client)
{
    int target = GetClientAimTarget(client, false);

    if (!IsValidInfectedClient(target))
        return false;

    if (IsInfectedGhost(target))
        return false;

    int zombieClass = GetZombieClass(target);

    /*
     * Normal shove hooks already handle most things.
     * This exact-aim fallback is only for stubborn Chargers/Tanks.
     */
    if (zombieClass != ZC_CHARGER && zombieClass != ZC_TANK)
        return false;

    float eyePos[3];
    float targetPos[3];

    GetClientEyePosition(client, eyePos);
    GetClientAbsOrigin(target, targetPos);
    targetPos[2] += 42.0;

    if (GetVectorDistance(eyePos, targetPos) > GNOME_AIM_SHOVE_RANGE)
        return false;

    if (!HasClearShovePath(client, eyePos, targetPos))
        return false;

    KillShovedClient(client, target);
    return true;
}

bool HasClearShovePath(int client, float start[3], float end[3])
{
    Handle trace = TR_TraceRayFilterEx(
        start,
        end,
        MASK_SHOT,
        RayType_EndPoint,
        TraceFilter_ShovePath,
        client
    );

    bool blocked = TR_DidHit(trace);
    delete trace;

    return !blocked;
}

public bool TraceFilter_ShovePath(int entity, int contentsMask, any client)
{
    if (entity == client)
        return false;

    if (entity >= 1 && entity <= MaxClients)
        return false;

    if (entity > MaxClients && IsValidEntity(entity))
    {
        char classname[64];
        GetEntityClassname(entity, classname, sizeof(classname));

        if (StrEqual(classname, "infected", false))
            return false;

        if (StrEqual(classname, "witch", false))
            return false;

        if (StrEqual(classname, GNOME_CLASSNAME, false))
            return false;

    }

    return true;
}

void KillShovedEntity(int attacker, int victim)
{
    if (!IsValidEntity(victim))
        return;

    char classname[64];
    GetEntityClassname(victim, classname, sizeof(classname));

    float damage = (StrEqual(classname, "witch", false)
        || StrEqual(classname, "witch_bride", false))
        ? WITCH_SHOVE_DAMAGE
        : SHOVE_KILL_DAMAGE;

    DealGnomeDamage(attacker, victim, damage);
}

void KillShovedClient(int attacker, int victim)
{
    if (!IsValidInfectedClient(victim))
        return;

    g_iPendingKillAttackerUserid[victim] = GetClientUserId(attacker);
    g_iPendingKillWeaponRef[victim] = GetClientGnomeWeaponRef(attacker);

    DealGnomeDamage(attacker, victim, SHOVE_KILL_DAMAGE);

    /*
     * No ForcePlayerSuicide.
     * Delayed attributed hit helps Chargers/Tanks without turning it into
     * suicide/world damage for stats.
     */
    CreateTimer(0.05, Timer_ConfirmAttributedClientKill, GetClientUserId(victim), TIMER_FLAG_NO_MAPCHANGE);
}

Action Timer_ConfirmAttributedClientKill(Handle timer, any userid)
{
    int victim = GetClientOfUserId(userid);

    if (!IsValidInfectedClient(victim))
        return Plugin_Stop;

    int attacker = GetClientOfUserId(g_iPendingKillAttackerUserid[victim]);

    if (!IsValidSurvivor(attacker))
        return Plugin_Stop;

    int weaponRef = g_iPendingKillWeaponRef[victim];

    SetEntityHealth(victim, 1);
    DealGnomeDamageWithWeaponRef(attacker, victim, SHOVE_CONFIRM_DAMAGE, weaponRef);

    return Plugin_Stop;
}

void DealGnomeDamage(int attacker, int victim, float damage)
{
    int weapon = GetClientGnomeWeapon(attacker);

    if (weapon == INVALID_ENT_REFERENCE)
    {
        SDKHooks_TakeDamage(victim, attacker, attacker, damage, DMG_CLUB);
        return;
    }

    /*
     * Stats-friendly:
     * inflictor = survivor
     * attacker = survivor
     * weapon = gnome
     */
    SDKHooks_TakeDamage(victim, attacker, attacker, damage, DMG_CLUB, weapon);
}

void DealGnomeDamageWithWeaponRef(int attacker, int victim, float damage, int weaponRef)
{
    int weapon = EntRefToEntIndex(weaponRef);

    if (weapon == INVALID_ENT_REFERENCE || !IsValidEntity(weapon))
    {
        SDKHooks_TakeDamage(victim, attacker, attacker, damage, DMG_CLUB);
        return;
    }

    SDKHooks_TakeDamage(victim, attacker, attacker, damage, DMG_CLUB, weapon);
}

int GetClientGnomeWeapon(int client)
{
    if (!IsValidSurvivor(client))
        return INVALID_ENT_REFERENCE;

    int activeWeapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");

    if (!IsTrackableEntityIndex(activeWeapon))
        return INVALID_ENT_REFERENCE;

    if (!IsValidEntity(activeWeapon))
        return INVALID_ENT_REFERENCE;

    char classname[64];
    GetEntityClassname(activeWeapon, classname, sizeof(classname));

    if (!StrEqual(classname, GNOME_CLASSNAME, false))
        return INVALID_ENT_REFERENCE;

    return activeWeapon;
}

int GetClientGnomeWeaponRef(int client)
{
    int weapon = GetClientGnomeWeapon(client);

    if (weapon == INVALID_ENT_REFERENCE)
        return INVALID_ENT_REFERENCE;

    return EntIndexToEntRef(weapon);
}

bool IsClientHoldingGnome(int client)
{
    return GetClientGnomeWeapon(client) != INVALID_ENT_REFERENCE;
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

void GiveGnomeTempHealth(int client)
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
        return;

    float amountToGive = float(TEMP_HEALTH_PER_KILL);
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

int GetZombieClass(int client)
{
    if (!IsValidInfectedClient(client))
        return 0;

    if (!HasEntProp(client, Prop_Send, "m_zombieClass"))
        return 0;

    return GetEntProp(client, Prop_Send, "m_zombieClass");
}

bool IsInfectedGhost(int client)
{
    if (!IsValidInfectedClient(client))
        return false;

    if (!HasEntProp(client, Prop_Send, "m_isGhost"))
        return false;

    return GetEntProp(client, Prop_Send, "m_isGhost") != 0;
}

bool IsValidGnome(int entity)
{
    if (!IsTrackableEntityIndex(entity))
        return false;

    if (!IsValidEntity(entity))
        return false;

    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));

    return StrEqual(classname, GNOME_CLASSNAME, false);
}

bool IsValidSurvivor(int client)
{
    if (client < 1 || client > MaxClients)
        return false;

    if (!IsClientInGame(client))
        return false;

    if (!IsPlayerAlive(client))
        return false;

    return GetClientTeam(client) == TEAM_SURVIVOR;
}

bool IsHumanSurvivor(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client)
        && GetClientTeam(client) == TEAM_SURVIVOR;
}

bool IsValidInfectedClient(int client)
{
    if (client < 1 || client > MaxClients)
        return false;

    if (!IsClientInGame(client))
        return false;

    if (!IsPlayerAlive(client))
        return false;

    return GetClientTeam(client) == TEAM_INFECTED;
}

bool IsTrackableEntityIndex(int entity)
{
    return entity > MaxClients && entity <= MAXENTITIES;
}
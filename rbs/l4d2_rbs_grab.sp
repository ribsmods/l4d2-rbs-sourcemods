/*
 * l4d2_rbs_grab
 * Copyright (C) 2026 ribs
 *
 * Automatic bot map pickup management extracted from l4d2_rbs_btransfer.
 *
 * This plugin ONLY handles empty-slot bot grabbing from the map.
 * Bot-to-player transfers will be added separately later.
 */

#define PLUGIN_VERSION "1.0.3"

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <left4dhooks>

float g_fCheckInterval = 10.0;
float g_fActionCooldown = 10.0;
float g_fGrabRange = 600.0; // About 3 car lengths in L4D2 units

float g_fNextAction[MAXPLAYERS + 1];
bool g_bSurvivorsLeftStartArea;

static const int g_iSlotPriority[] =
{
    view_as<int>(L4DWeaponSlot_Pills),
    view_as<int>(L4DWeaponSlot_Grenade),
    view_as<int>(L4DWeaponSlot_FirstAid)
};

public Plugin myinfo =
{
    name = "l4d2_rbs_grab",
    author = "ribs",
    description = "Automatic bot empty-slot map pickup management.",
    version = PLUGIN_VERSION,
    url = ""
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errMax, "l4d2_rbs_grab only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("player_left_start_area", Event_PlayerLeftStartArea, EventHookMode_PostNoCopy);

    CreateTimer(
        g_fCheckInterval,
        Timer_Main,
        INVALID_HANDLE,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );
}

public void OnMapStart()
{
    g_bSurvivorsLeftStartArea = false;
    ResetAllClientState();
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    g_bSurvivorsLeftStartArea = false;
    ResetAllClientState();
}

public void Event_PlayerLeftStartArea(Event event, const char[] name, bool dontBroadcast)
{
    g_bSurvivorsLeftStartArea = true;
}

public Action Timer_Main(Handle timer)
{
    if (!g_bSurvivorsLeftStartArea)
    {
        return Plugin_Continue;
    }

    RunAutomaticMapGrabs();
    return Plugin_Continue;
}

void RunAutomaticMapGrabs()
{
    float now = GetGameTime();

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsBotSurvivor(bot) || g_fNextAction[bot] > now)
        {
            continue;
        }

        for (int index = 0; index < sizeof(g_iSlotPriority); index++)
        {
            int slot = g_iSlotPriority[index];

            // Never replace existing inventory.
            if (GetPlayerWeaponSlot(bot, slot) != -1)
            {
                continue;
            }

            int entity = FindMapPickupForSlot(bot, slot);

            if (entity == -1)
            {
                continue;
            }

            if (GiveMapPickupToBot(bot, entity))
            {
                SetActionCooldown(bot);
                break;
            }
        }
    }
}

int FindMapPickupForSlot(int bot, int wantedSlot)
{
    float botPos[3];
    GetClientAbsOrigin(bot, botPos);

    int closestEntity = -1;
    float closestDistance = g_fGrabRange;

    int maxEntities = GetMaxEntities();

    for (int entity = MaxClients + 1; entity < maxEntities; entity++)
    {
        if (!IsValidEntity(entity))
        {
            continue;
        }

        char classname[64];

        if (!GetEdictClassname(entity, classname, sizeof(classname)))
        {
            continue;
        }

        if (IsAmmoPileClass(classname))
        {
            continue;
        }

        L4D2WeaponId weaponId = L4D2_GetWeaponId(entity);

        // Ignore primary and secondary weapon slots.
        // Only allow items handled by the RBS grab priority system.
        int itemSlot = GetSlotForWeaponId(weaponId);
        if (itemSlot == view_as<int>(L4DWeaponSlot_Primary)
            || itemSlot == view_as<int>(L4DWeaponSlot_Secondary))
        {
            continue;
        }

        if (GetSlotForWeaponId(weaponId) != wantedSlot)
        {
            continue;
        }

        // Only real medkits. Ignore defibs and ammo packs.
        if (wantedSlot == view_as<int>(L4DWeaponSlot_FirstAid)
            && weaponId != L4D2WeaponId_FirstAidKit)
        {
            continue;
        }

        if (!IsAvailableMapPickup(entity))
        {
            continue;
        }

        float pickupPos[3];
        float distance;

        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", pickupPos);
        distance = GetVectorDistance(botPos, pickupPos);

        if (distance <= closestDistance)
        {
            closestDistance = distance;
            closestEntity = entity;
        }
    }

    return closestEntity;
}

bool GiveMapPickupToBot(int bot, int entity)
{
    if (!IsValidEntity(entity))
    {
        return false;
    }

    char classname[64];

    if (!GetEdictClassname(entity, classname, sizeof(classname)))
    {
        return false;
    }

    if (L4D2_GetWeaponId(entity) == L4D2WeaponId_Melee
        && IsSpawnerClass(classname))
    {
        char meleeScript[64];
        GetMeleeScriptName(entity, meleeScript, sizeof(meleeScript));

        if (meleeScript[0] == '\0')
        {
            return false;
        }

        int weapon = CreateEntityByName("weapon_melee");

        if (weapon == -1)
        {
            return false;
        }

        DispatchKeyValue(weapon, "melee_script_name", meleeScript);

        if (!DispatchSpawn(weapon))
        {
            RemoveEntity(weapon);
            return false;
        }

        EquipPlayerWeapon(bot, weapon);
        ConsumeSpawner(entity);
        return true;
    }

    if (!IsAvailableMapPickup(entity))
    {
        return false;
    }

    EquipPlayerWeapon(bot, entity);
    return true;
}

bool IsAvailableMapPickup(int entity)
{
    if (!IsValidEntity(entity))
    {
        return false;
    }

    if (HasEntProp(entity, Prop_Send, "m_hOwnerEntity")
        && GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity") > 0)
    {
        return false;
    }

    return true;
}

bool IsAmmoPileClass(const char[] classname)
{
    return StrEqual(classname, "weapon_ammo_spawn");
}

bool IsSpawnerClass(const char[] classname)
{
    return StrEqual(classname, "weapon_melee_spawn");
}

void ConsumeSpawner(int entity)
{
    if (IsValidEntity(entity))
    {
        RemoveEntity(entity);
    }
}

bool IsBotSurvivor(int client)
{
    return IsValidSurvivor(client) && IsFakeClient(client);
}

bool IsValidSurvivor(int client)
{
    if (client < 1 || client > MaxClients || !IsClientInGame(client))
    {
        return false;
    }

    if (GetClientTeam(client) != 2 || !IsPlayerAlive(client))
    {
        return false;
    }

    return true;
}

int GetSlotForWeaponId(L4D2WeaponId weaponId)
{
    switch (weaponId)
    {
        case L4D2WeaponId_Smg,
             L4D2WeaponId_Pumpshotgun,
             L4D2WeaponId_Autoshotgun,
             L4D2WeaponId_Rifle,
             L4D2WeaponId_HuntingRifle,
             L4D2WeaponId_SmgSilenced,
             L4D2WeaponId_ShotgunChrome,
             L4D2WeaponId_RifleDesert,
             L4D2WeaponId_SniperMilitary,
             L4D2WeaponId_ShotgunSpas,
             L4D2WeaponId_GrenadeLauncher,
             L4D2WeaponId_RifleAK47,
             L4D2WeaponId_SmgMP5,
             L4D2WeaponId_RifleSG552,
             L4D2WeaponId_SniperAWP,
             L4D2WeaponId_SniperScout,
             L4D2WeaponId_RifleM60:
        {
            return view_as<int>(L4DWeaponSlot_Primary);
        }

        case L4D2WeaponId_Pistol,
             L4D2WeaponId_Melee,
             L4D2WeaponId_Chainsaw,
             L4D2WeaponId_PistolMagnum:
        {
            return view_as<int>(L4DWeaponSlot_Secondary);
        }

        case L4D2WeaponId_Molotov,
             L4D2WeaponId_PipeBomb,
             L4D2WeaponId_Vomitjar:
        {
            return view_as<int>(L4DWeaponSlot_Grenade);
        }

        case L4D2WeaponId_FirstAidKit,
             L4D2WeaponId_Defibrillator,
             L4D2WeaponId_IncendiaryAmmo,
             L4D2WeaponId_FragAmmo:
        {
            return view_as<int>(L4DWeaponSlot_FirstAid);
        }

        case L4D2WeaponId_PainPills,
             L4D2WeaponId_Adrenaline:
        {
            return view_as<int>(L4DWeaponSlot_Pills);
        }
    }

    return -1;
}

void SetActionCooldown(int client)
{
    g_fNextAction[client] = GetGameTime() + g_fActionCooldown;
}

void ResetAllClientState()
{
    for (int i = 1; i <= MaxClients; i++)
    {
        g_fNextAction[i] = 0.0;
    }
}


void GetMeleeScriptName(int entity, char[] meleeScript, int maxLength)
{
    meleeScript[0] = '\0';

    if (HasEntProp(entity, Prop_Data, "m_strMapSetScriptName"))
    {
        GetEntPropString(entity, Prop_Data, "m_strMapSetScriptName", meleeScript, maxLength);
    }
    else if (HasEntProp(entity, Prop_Send, "m_strMapSetScriptName"))
    {
        GetEntPropString(entity, Prop_Send, "m_strMapSetScriptName", meleeScript, maxLength);
    }

    if (meleeScript[0] != '\0')
    {
        return;
    }

    char model[PLATFORM_MAX_PATH];
    if (HasEntProp(entity, Prop_Data, "m_ModelName"))
    {
        GetEntPropString(entity, Prop_Data, "m_ModelName", model, sizeof(model));
    }
    else
    {
        return;
    }

    if (StrContains(model, "cricket_bat", false) != -1) strcopy(meleeScript, maxLength, "cricket_bat");
    else if (StrContains(model, "baseball_bat", false) != -1 || StrContains(model, "w_bat", false) != -1) strcopy(meleeScript, maxLength, "baseball_bat");
    else if (StrContains(model, "crowbar", false) != -1) strcopy(meleeScript, maxLength, "crowbar");
    else if (StrContains(model, "electric_guitar", false) != -1) strcopy(meleeScript, maxLength, "electric_guitar");
    else if (StrContains(model, "fireaxe", false) != -1) strcopy(meleeScript, maxLength, "fireaxe");
    else if (StrContains(model, "frying_pan", false) != -1) strcopy(meleeScript, maxLength, "frying_pan");
    else if (StrContains(model, "golfclub", false) != -1) strcopy(meleeScript, maxLength, "golfclub");
    else if (StrContains(model, "katana", false) != -1) strcopy(meleeScript, maxLength, "katana");
    else if (StrContains(model, "machete", false) != -1) strcopy(meleeScript, maxLength, "machete");
    else if (StrContains(model, "tonfa", false) != -1) strcopy(meleeScript, maxLength, "tonfa");
    else if (StrContains(model, "knife", false) != -1) strcopy(meleeScript, maxLength, "knife");
    else if (StrContains(model, "pitchfork", false) != -1) strcopy(meleeScript, maxLength, "pitchfork");
    else if (StrContains(model, "shovel", false) != -1) strcopy(meleeScript, maxLength, "shovel");
}

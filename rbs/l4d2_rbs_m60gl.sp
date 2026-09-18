#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>

#define PLUGIN_VERSION      "1.01"
#define GAMEDATA            "l4d2_rbs_m60gl"
#define TEAM_SURVIVOR       2
#define PRIMARY_WEAPON_SLOT 0
#define MAX_ENTITY_LIMIT    2048

#define CLASS_M60           "weapon_rifle_m60"
#define CLASS_GL            "weapon_grenade_launcher"
#define CLASS_AMMO_PILE     "weapon_ammo_spawn"

#define M60_RESERVE_AMMO    500
#define GL_RESERVE_AMMO     50
#define GL_RELOAD_DURATION  1.0

public Plugin myinfo =
{
    name = "l4d2_rbs_m60gl",
    description = "",
    author = "ribs",
    version = PLUGIN_VERSION,
    url = ""
};

ConVar g_hGrenadeLauncherAmmoMax = null;
int g_iOriginalGrenadeLauncherAmmoMax = 0;
bool g_bSavedGrenadeLauncherAmmoMax = false;

float g_fOriginalGrenadeLauncherReloadDuration = 0.0;
bool g_bSavedGrenadeLauncherReloadDuration = false;

Address g_pM60DropPatch = Address_Null;
int g_iM60DropRestoreByte = 0;
bool g_bOwnsM60DropPatch = false;

Address g_pM60AmmoPilePatch = Address_Null;
int g_iM60AmmoPileRestoreByte = 0;
bool g_bOwnsM60AmmoPilePatch = false;

Address g_pGrenadeLauncherAmmoPilePatch = Address_Null;
int g_iGrenadeLauncherAmmoPileRestoreByte = 0;
bool g_bOwnsGrenadeLauncherAmmoPilePatch = false;

bool g_bAmmoPileHooked[MAX_ENTITY_LIMIT + 1];

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    if(GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errMax, "This plugin only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    Handle gameData = LoadGameConfigFile(GAMEDATA);
    if(gameData == null)
    {
        SetFailState("Failed to load \"%s.txt\" gamedata.", GAMEDATA);
    }

    PatchM60Drop(gameData);
    PatchM60AmmoPile(gameData);
    PatchGrenadeLauncherAmmoPile(gameData);
    delete gameData;

    g_hGrenadeLauncherAmmoMax = FindConVar("ammo_grenadelauncher_max");
    if(g_hGrenadeLauncherAmmoMax != null)
    {
        g_iOriginalGrenadeLauncherAmmoMax = g_hGrenadeLauncherAmmoMax.IntValue;
        g_bSavedGrenadeLauncherAmmoMax = true;
    }

    HookExistingAmmoPiles();
    RequestFrame(Frame_ApplyWeaponSettings);
}

public void OnMapStart()
{
    RequestFrame(Frame_ApplyWeaponSettings);
}

public void OnPluginEnd()
{
    RestoreWeaponSettings();
    RestoreBinaryPatches();
}

public void Frame_ApplyWeaponSettings(any data)
{
    ApplyWeaponSettings();
}

void ApplyWeaponSettings()
{
    if(g_hGrenadeLauncherAmmoMax != null)
    {
        g_hGrenadeLauncherAmmoMax.IntValue = GL_RESERVE_AMMO;
    }

    if(!L4D2_IsValidWeapon(CLASS_GL))
    {
        return;
    }

    if(!g_bSavedGrenadeLauncherReloadDuration)
    {
        g_fOriginalGrenadeLauncherReloadDuration = L4D2_GetFloatWeaponAttribute(
            CLASS_GL,
            L4D2FWA_ReloadDuration
        );
        g_bSavedGrenadeLauncherReloadDuration = true;
    }

    L4D2_SetFloatWeaponAttribute(
        CLASS_GL,
        L4D2FWA_ReloadDuration,
        GL_RELOAD_DURATION
    );
}

void RestoreWeaponSettings()
{
    if(g_bSavedGrenadeLauncherAmmoMax && g_hGrenadeLauncherAmmoMax != null)
    {
        g_hGrenadeLauncherAmmoMax.IntValue = g_iOriginalGrenadeLauncherAmmoMax;
    }

    if(g_bSavedGrenadeLauncherReloadDuration && L4D2_IsValidWeapon(CLASS_GL))
    {
        L4D2_SetFloatWeaponAttribute(
            CLASS_GL,
            L4D2FWA_ReloadDuration,
            g_fOriginalGrenadeLauncherReloadDuration
        );
    }
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if(entity <= MaxClients || entity > MAX_ENTITY_LIMIT)
    {
        return;
    }

    g_bAmmoPileHooked[entity] = false;

    if(StrEqual(classname, CLASS_AMMO_PILE, false))
    {
        HookAmmoPile(entity);
    }
}

public void OnEntityDestroyed(int entity)
{
    if(entity > MaxClients && entity <= MAX_ENTITY_LIMIT)
    {
        g_bAmmoPileHooked[entity] = false;
    }
}

void HookExistingAmmoPiles()
{
    int maxEntities = GetMaxEntities();
    if(maxEntities > MAX_ENTITY_LIMIT + 1)
    {
        maxEntities = MAX_ENTITY_LIMIT + 1;
    }

    for(int entity = MaxClients + 1; entity < maxEntities; entity++)
    {
        if(!IsValidEntity(entity))
        {
            continue;
        }

        char classname[64];
        GetEntityClassname(entity, classname, sizeof(classname));

        if(StrEqual(classname, CLASS_AMMO_PILE, false))
        {
            HookAmmoPile(entity);
        }
    }
}

void HookAmmoPile(int entity)
{
    if(entity <= MaxClients
        || entity > MAX_ENTITY_LIMIT
        || !IsValidEntity(entity)
        || g_bAmmoPileHooked[entity])
    {
        return;
    }

    SDKHook(entity, SDKHook_Use, OnAmmoPileUse);
    g_bAmmoPileHooked[entity] = true;
}

public Action OnAmmoPileUse(int entity, int activator, int caller, UseType type, float value)
{
    if(IsAliveSurvivor(activator))
    {
        RequestFrame(Frame_RefillSpecialWeapon, GetClientUserId(activator));
    }

    return Plugin_Continue;
}

public void Frame_RefillSpecialWeapon(any userId)
{
    int client = GetClientOfUserId(userId);
    if(!IsAliveSurvivor(client))
    {
        return;
    }

    int weapon = GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT);
    if(IsWeaponClass(weapon, CLASS_M60))
    {
        L4D_SetReserveAmmo(client, weapon, M60_RESERVE_AMMO);
    }
    else if(IsWeaponClass(weapon, CLASS_GL))
    {
        L4D_SetReserveAmmo(client, weapon, GL_RESERVE_AMMO);
    }
}

bool IsWeaponClass(int entity, const char[] expectedClassname)
{
    if(entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }

    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, expectedClassname, false);
}

bool IsAliveSurvivor(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == TEAM_SURVIVOR
        && IsPlayerAlive(client);
}

void PatchM60Drop(Handle gameData)
{
    Address baseAddress = GameConfGetAddress(gameData, "CRifle_M60::PrimaryAttack");
    if(baseAddress == Address_Null)
    {
        SetFailState("Error finding the 'CRifle_M60::PrimaryAttack' signature.");
    }

    int offset = GameConfGetOffset(gameData, "CRifle_M60::PrimaryAttack");
    if(offset == -1)
    {
        SetFailState("Invalid offset for 'CRifle_M60::PrimaryAttack'.");
    }

    Address patchAddress = baseAddress + view_as<Address>(offset);
    int currentByte = LoadFromAddress(patchAddress, NumberType_Int8);

    if(currentByte == 0x75 || currentByte == 0x85)
    {
        g_pM60DropPatch = patchAddress;
        g_iM60DropRestoreByte = currentByte;
        g_bOwnsM60DropPatch = true;

        StoreToAddress(
            patchAddress,
            currentByte == 0x75 ? 0xEB : 0x8D,
            NumberType_Int8
        );
        return;
    }

    if(currentByte != 0xEB && currentByte != 0x8D)
    {
        SetFailState(
            "Incorrect offset for 'CRifle_M60::PrimaryAttack' (found byte 0x%02X).",
            currentByte
        );
    }
}

void PatchM60AmmoPile(Handle gameData)
{
    Address baseAddress = GameConfGetAddress(gameData, "CWeaponAmmoSpawn::Use");
    if(baseAddress == Address_Null)
    {
        SetFailState("Error finding the 'CWeaponAmmoSpawn::Use' signature.");
    }

    int offset = GameConfGetOffset(gameData, "CWeaponAmmoSpawn::Use_M60_Patch");
    if(offset == -1)
    {
        SetFailState("Invalid offset for 'CWeaponAmmoSpawn::Use_M60_Patch'.");
    }

    Address patchAddress = baseAddress + view_as<Address>(offset);
    int currentByte = LoadFromAddress(patchAddress, NumberType_Int8);

    if(currentByte == 0x25)
    {
        g_pM60AmmoPilePatch = patchAddress;
        g_iM60AmmoPileRestoreByte = currentByte;
        g_bOwnsM60AmmoPilePatch = true;
        StoreToAddress(patchAddress, 0xFF, NumberType_Int8);
        return;
    }

    if(currentByte != 0xFF)
    {
        SetFailState(
            "Incorrect offset for 'CWeaponAmmoSpawn::Use_M60_Patch' (found byte 0x%02X).",
            currentByte
        );
    }
}

void PatchGrenadeLauncherAmmoPile(Handle gameData)
{
    Address baseAddress = GameConfGetAddress(gameData, "CWeaponAmmoSpawn::Use");
    if(baseAddress == Address_Null)
    {
        SetFailState("Error finding the 'CWeaponAmmoSpawn::Use' signature.");
    }

    int offset = GameConfGetOffset(gameData, "CWeaponAmmoSpawn::Use_NadeLauncher_Patch");
    if(offset == -1)
    {
        SetFailState("Invalid offset for 'CWeaponAmmoSpawn::Use_NadeLauncher_Patch'.");
    }

    Address patchAddress = baseAddress + view_as<Address>(offset);
    int currentByte = LoadFromAddress(patchAddress, NumberType_Int8);

    if(currentByte == 0x15)
    {
        g_pGrenadeLauncherAmmoPilePatch = patchAddress;
        g_iGrenadeLauncherAmmoPileRestoreByte = currentByte;
        g_bOwnsGrenadeLauncherAmmoPilePatch = true;
        StoreToAddress(patchAddress, 0xFF, NumberType_Int8);
        return;
    }

    if(currentByte != 0xFF)
    {
        SetFailState(
            "Incorrect offset for 'CWeaponAmmoSpawn::Use_NadeLauncher_Patch' (found byte 0x%02X).",
            currentByte
        );
    }
}

void RestoreBinaryPatches()
{
    if(g_bOwnsGrenadeLauncherAmmoPilePatch
        && g_pGrenadeLauncherAmmoPilePatch != Address_Null)
    {
        StoreToAddress(
            g_pGrenadeLauncherAmmoPilePatch,
            g_iGrenadeLauncherAmmoPileRestoreByte,
            NumberType_Int8
        );
    }

    if(g_bOwnsM60AmmoPilePatch && g_pM60AmmoPilePatch != Address_Null)
    {
        StoreToAddress(
            g_pM60AmmoPilePatch,
            g_iM60AmmoPileRestoreByte,
            NumberType_Int8
        );
    }

    if(g_bOwnsM60DropPatch && g_pM60DropPatch != Address_Null)
    {
        StoreToAddress(
            g_pM60DropPatch,
            g_iM60DropRestoreByte,
            NumberType_Int8
        );
    }
}

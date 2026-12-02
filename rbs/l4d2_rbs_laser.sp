#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS LASER - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. This plugin supports Left 4 Dead 2 only and requires Left4DHooks 1.151 or newer.
 * 6. TAB owns membership checks and preference storage. Read laser_mode only through
 *    RBS_TAB_GetPreference; never duplicate PData, cookies or StringMap logic here.
 * 7. Missing, unavailable, false or unrecognized laser_mode values disable both modes.
 *    Only explicit "realism" or "always" values enable a laser feature.
 * 8. Realism mode follows RBS REALISM: retain the laser on the exact dropped weapon,
 *    then transfer only its laser bit to the newly equipped primary if that source
 *    still exists, remains unowned and still has its laser bit.
 * 9. Always mode adds the laser bit to supported owned primary/secondary weapons.
 *    Remove only that bit from a weapon when it is dropped. Preserve all other bits.
 * 10. Use the normal weapon_drop event and SDKHook_WeaponEquipPost pickup trigger.
 *     Do not use fixed-delay timers, force weapon drops or send player-facing messages.
 */

// Version 1.2 - Use OFF/Realism/Always values; OFF is the explicit false value.

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>
#include <l4d2_rbs_tab>

#define PLUGIN_VERSION "1.2"

#define TEAM_SURVIVOR 2
#define PRIMARY_WEAPON_SLOT 0
#define SECONDARY_WEAPON_SLOT 1
#define LASER_MODE_PREFERENCE_KEY "laser_mode"
#define LASER_MODE_OFF "false"
#define LASER_MODE_REALISM "realism"
#define LASER_MODE_ALWAYS "always"

enum LaserMode
{
    LaserMode_Disabled = 0,
    LaserMode_Realism,
    LaserMode_Always
};

public Plugin myinfo =
{
    name = "l4d2_rbs_laser",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

int g_iPendingLaserWeaponRef[MAXPLAYERS + 1];
int g_iPendingLaserOwnerUserId[MAXPLAYERS + 1];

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
    ResetPendingLaserTransfers();

    HookEvent("weapon_drop", Event_WeaponDropLaser, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerSpawnLaser, EventHookMode_Post);

    HookExistingClients();
}

public void OnMapStart()
{
    ResetPendingLaserTransfers();

    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsAliveSurvivor(client))
        {
            RequestFrame(Frame_ApplyLaserModeToInventory, GetClientUserId(client));
        }
    }
}

public void OnMapEnd()
{
    ResetPendingLaserTransfers();
}

public void OnPluginEnd()
{
    ResetPendingLaserTransfers();
}

public void OnClientPutInServer(int client)
{
    ClearPendingLaserTransfer(client);
    SDKHook(client, SDKHook_WeaponEquipPost, OnWeaponEquipPost_Laser);
}

public void OnClientDisconnect(int client)
{
    ClearPendingLaserTransfer(client);
}

void HookExistingClients()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client))
        {
            continue;
        }

        SDKHook(client, SDKHook_WeaponEquipPost, OnWeaponEquipPost_Laser);

        if (IsAliveSurvivor(client))
        {
            RequestFrame(Frame_ApplyLaserModeToInventory, GetClientUserId(client));
        }
    }
}

public void Event_PlayerSpawnLaser(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    RequestFrame(Frame_ApplyLaserModeToInventory, GetClientUserId(client));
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
        // Always mode grants lasers only while a weapon is in the player's inventory.
        // Remove only the laser flag; preserve incendiary, explosive and other bits.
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

    // Match RBS REALISM: remember the exact dropped laser weapon.
    // The laser stays on that world entity until a valid primary receives it.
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

    // If another player picks up a pending source weapon, cancel its transfer.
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

    // Realism mode uses the same primary-weapon pickup trigger as RBS REALISM.
    if (GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT) == weapon)
    {
        TryTransferPendingLaserSight(client, weapon);
    }
}

LaserMode GetClientLaserMode(int client)
{
    // TAB is authoritative: unavailable native, nonmember, missing preference,
    // explicit false, empty value or unknown text all mean no RBS laser mode.
    if (client <= 0 || client > MaxClients || !IsClientInGame(client)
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

    if (StrEqual(value, LASER_MODE_OFF, false) || StrEqual(value, "0", false))
    {
        return LaserMode_Disabled;
    }

    if (StrEqual(value, LASER_MODE_ALWAYS, false))
    {
        return LaserMode_Always;
    }

    // Includes empty and any unrecognized preference value.
    return LaserMode_Disabled;
}

void ApplyAlwaysLaserToInventory(int client)
{
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    // L4D2's primary and secondary slots cover firearms, pistols and melee.
    // Weapons without m_upgradeBitVec are safely skipped.
    for (int slot = PRIMARY_WEAPON_SLOT; slot <= SECONDARY_WEAPON_SLOT; slot++)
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
        // The exact source disappeared or was picked up; never substitute another gun.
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

    // Transfer only the laser flag and preserve every unrelated upgrade bit.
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

    // Roll back both exact entities if the transfer did not stick.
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

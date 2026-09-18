/*
 * l4d2_rbs_btransfer
 * Copyright (C) 2026 ribs
 *
 * Automatic bot inventory management extracted from l4d2_rbs_transfer.
 * Based in part on the transfer concepts from "Gear Transfer" by Silvers.
 * This program is free software: you can redistribute it and/or modify it
 * under the terms of the GNU General Public License as published by the
 * Free Software Foundation, either version 3 of the License, or any later version.
 */

#define PLUGIN_VERSION "1.0.14"

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <left4dhooks>

// Recompile-time settings. There are intentionally no ConVars.
float g_fCheckInterval = 1.0;
float g_fActionCooldown = 1.0;
float g_fItemTransferCooldown = 30.0;
float g_fAfkBotTransferGrace = 300.0;
float g_fRespawnTransferDelay = 10.0;
float g_fAutoTransferRange = 750.0; // Approximately three car lengths.
float g_fVisibleTransferLookDuration = 1.00;
float g_fVisibleTransferEquipDuration = 1.00;
float g_fVisibleTransferLookInterval = 0.05;

#define M60_TRANSFER_RESERVE_AMMO 500
#define GL_TRANSFER_RESERVE_AMMO 50
#define TRANSFER_SLOT_COUNT 5

enum ItemCooldownType
{
    ItemCooldown_None = 0,
    ItemCooldown_Throwable,
    ItemCooldown_FirstAidKit,
    ItemCooldown_TempHealth,
    ItemCooldown_Count
};

enum VisualTransferMode
{
    VisualTransfer_Slot = 0,
    VisualTransfer_Swap
};

Handle g_hMainTimer;
float g_fNextAction[MAXPLAYERS + 1];
bool g_bAwaitingRespawn[MAXPLAYERS + 1];
float g_fRespawnTransferBlockedUntil[MAXPLAYERS + 1];
float g_fAfkBotTransferBlockedUntil[MAXPLAYERS + 1];
float g_fItemTransferBlockedUntil[MAXPLAYERS + 1][ItemCooldown_Count];
bool g_bThrowableCooldownFromMolotov[MAXPLAYERS + 1];
bool g_bVisibleTransferActive[MAXPLAYERS + 1];
bool g_bVisibleTransferItemEquipped[MAXPLAYERS + 1];

// Read-only manual policy mirrored from rtransfer. btransfer never returns these
// items and never bypasses its natural item-use cooldown; it only avoids
// stealing an item while rtransfer owns a short manual hold.
int g_iRTransferBotSlotOwnerUserId[MAXPLAYERS + 1][TRANSFER_SLOT_COUNT];
bool g_bRTransferBotSlotExclusive[MAXPLAYERS + 1][TRANSFER_SLOT_COUNT];

bool g_bSurvivorsLeftStartArea;

static const int g_iSlotPriority[] =
{
    view_as<int>(L4DWeaponSlot_Pills),
    view_as<int>(L4DWeaponSlot_Grenade),
    view_as<int>(L4DWeaponSlot_FirstAid),
    view_as<int>(L4DWeaponSlot_Secondary),
    view_as<int>(L4DWeaponSlot_Primary)
};

enum struct WeaponState
{
    bool valid;
    char classname[64];
    char meleeScript[64];
    int clip1;
    int reserveAmmo;
    bool hasReserveAmmo;
    int upgrades;
    int upgradedAmmo;
    int skin;
    bool dualPistols;
}

public Plugin myinfo =
{
    name = "l4d2_rbs_btransfer",
    author = "ribs",
    description = "Automatic bot inventory transfers and map pickup management.",
    version = PLUGIN_VERSION,
    url = ""
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errMax, "l4d2_rbs_btransfer only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}

public void RBSRTransfer_OnBotSlotPolicyChanged(
    int bot,
    int slot,
    int ownerUserId,
    bool exclusive,
    bool active)
{
    if (bot < 1 || bot > MaxClients
        || slot < 0 || slot >= TRANSFER_SLOT_COUNT)
    {
        return;
    }

    if (!active)
    {
        g_iRTransferBotSlotOwnerUserId[bot][slot] = 0;
        g_bRTransferBotSlotExclusive[bot][slot] = false;
        return;
    }

    g_iRTransferBotSlotOwnerUserId[bot][slot] = ownerUserId;
    g_bRTransferBotSlotExclusive[bot][slot] = exclusive;
}



public void OnPluginStart()
{
    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("player_left_start_area", Event_PlayerLeftStartArea, EventHookMode_PostNoCopy);
    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerSpawn, EventHookMode_Post);
    HookEvent("survivor_rescued", Event_SurvivorRescued, EventHookMode_Post);
    HookEvent("player_bot_replace", Event_PlayerBotReplace, EventHookMode_Post);
    HookEvent("bot_player_replace", Event_BotPlayerReplace, EventHookMode_Post);
    HookEvent("heal_success", Event_HealSuccess, EventHookMode_Post);
    HookEvent("pills_used", Event_PillsUsed, EventHookMode_Post);
    HookEvent("adrenaline_used", Event_AdrenalineUsed, EventHookMode_Post);
    HookEvent("player_hurt", Event_PlayerHurt, EventHookMode_Post);
    HookEvent("infected_hurt", Event_InfectedHurt, EventHookMode_Post);

    g_hMainTimer = CreateTimer(g_fCheckInterval, Timer_Main, _, TIMER_REPEAT);
}

public void OnPluginEnd()
{
    delete g_hMainTimer;
}

public void OnMapStart()
{
    ResetRoundState();
}

public Action Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ResetRoundState();
    return Plugin_Continue;
}

public Action Event_PlayerLeftStartArea(Event event, const char[] name, bool dontBroadcast)
{
    g_bSurvivorsLeftStartArea = true;
    return Plugin_Continue;
}

public Action Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client >= 1 && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == 2)
    {
        g_bAwaitingRespawn[client] = true;
        g_fRespawnTransferBlockedUntil[client] = 0.0;
    }

    return Plugin_Continue;
}

public Action Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client >= 1 && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == 2
        && IsPlayerAlive(client)
        && g_bAwaitingRespawn[client])
    {
        StartRespawnTransferDelay(client);
    }

    return Plugin_Continue;
}

public Action Event_SurvivorRescued(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("victim"));
    if (client >= 1 && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == 2)
    {
        StartRespawnTransferDelay(client);
    }

    return Plugin_Continue;
}

public Action Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));
    TransferRespawnGuardState(player, bot);
    QueueAfkBotTransferGrace(player, bot);
    return Plugin_Continue;
}

public Action Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
    int bot = GetClientOfUserId(event.GetInt("bot"));
    int player = GetClientOfUserId(event.GetInt("player"));
    TransferRespawnGuardState(bot, player);
    ClearAfkBotTransferGrace(bot);
    ClearAfkBotTransferGrace(player);
    return Plugin_Continue;
}

public Action Event_HealSuccess(Event event, const char[] name, bool dontBroadcast)
{
    int healer = GetClientOfUserId(event.GetInt("userid"));
    int subject = GetClientOfUserId(event.GetInt("subject"));

    // Only apply cooldown when healing yourself.
    if (healer == subject)
    {
        StartItemTransferCooldown(healer, ItemCooldown_FirstAidKit);
    }

    return Plugin_Continue;
}
public Action Event_PillsUsed(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("subject"));
    if (!IsSurvivorClient(client))
    {
        client = GetClientOfUserId(event.GetInt("userid"));
    }

    StartItemTransferCooldown(client, ItemCooldown_TempHealth);
    return Plugin_Continue;
}

public Action Event_AdrenalineUsed(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    StartItemTransferCooldown(client, ItemCooldown_TempHealth);
    return Plugin_Continue;
}

public void L4D_MolotovProjectile_Post(
    int client,
    int projectile,
    const float vecPos[3],
    const float vecAng[3],
    const float vecVel[3],
    const float vecRot[3])
{
    StartItemTransferCooldown(client, ItemCooldown_Throwable);

    if (IsSurvivorClient(client) && !IsFakeClient(client))
    {
        g_bThrowableCooldownFromMolotov[client] = true;
    }
}

public void L4D_PipeBombProjectile_Post(
    int client,
    int projectile,
    const float vecPos[3],
    const float vecAng[3],
    const float vecVel[3],
    const float vecRot[3])
{
    StartItemTransferCooldown(client, ItemCooldown_Throwable);

    if (client >= 1 && client <= MaxClients)
    {
        g_bThrowableCooldownFromMolotov[client] = false;
    }
}

public void L4D2_VomitJarProjectile_Post(
    int client,
    int projectile,
    const float vecPos[3],
    const float vecAng[3],
    const float vecVel[3],
    const float vecRot[3])
{
    StartItemTransferCooldown(client, ItemCooldown_Throwable);

    if (client >= 1 && client <= MaxClients)
    {
        g_bThrowableCooldownFromMolotov[client] = false;
    }
}

public Action Event_PlayerHurt(Event event, const char[] name, bool dontBroadcast)
{
    int attacker = GetClientOfUserId(event.GetInt("attacker"));
    int victim = GetClientOfUserId(event.GetInt("userid"));

    if (!IsSurvivorClient(attacker)
        || victim < 1 || victim > MaxClients
        || !IsClientInGame(victim)
        || GetClientTeam(victim) != 3
        || GetEntProp(victim, Prop_Send, "m_zombieClass") != 8
        || event.GetInt("dmg_health") <= 0
        || (event.GetInt("type") & 8) == 0)
    {
        return Plugin_Continue;
    }

    char weapon[32];
    event.GetString("weapon", weapon, sizeof(weapon));
    if (!StrEqual(weapon, "inferno") && !StrEqual(weapon, "entityflame"))
    {
        return Plugin_Continue;
    }

    ClearMolotovThrowableCooldown(attacker);
    return Plugin_Continue;
}

public Action Event_InfectedHurt(Event event, const char[] name, bool dontBroadcast)
{
    int attacker = GetClientOfUserId(event.GetInt("attacker"));
    int victim = event.GetInt("entityid");

    if (!IsSurvivorClient(attacker)
        || victim <= MaxClients
        || !IsValidEntity(victim)
        || event.GetInt("amount") <= 0
        || (event.GetInt("type") & 8) == 0)
    {
        return Plugin_Continue;
    }

    char classname[16];
    GetEdictClassname(victim, classname, sizeof(classname));
    if (!StrEqual(classname, "witch"))
    {
        return Plugin_Continue;
    }

    ClearMolotovThrowableCooldown(attacker);
    return Plugin_Continue;
}

public void OnClientDisconnect(int client)
{
    ResetClientState(client);
}

void ResetRoundState()
{
    g_bSurvivorsLeftStartArea = false;
    ResetAllClientState();
}

void ResetAllClientState()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientState(client);
    }
}

void ResetClientState(int client)
{
    g_fNextAction[client] = 0.0;
    g_bAwaitingRespawn[client] = false;
    g_fRespawnTransferBlockedUntil[client] = 0.0;
    g_fAfkBotTransferBlockedUntil[client] = 0.0;
    g_bThrowableCooldownFromMolotov[client] = false;
    g_bVisibleTransferActive[client] = false;
    g_bVisibleTransferItemEquipped[client] = false;

    for (int type = 0; type < view_as<int>(ItemCooldown_Count); type++)
    {
        g_fItemTransferBlockedUntil[client][type] = 0.0;
    }

    for (int slot = 0; slot < TRANSFER_SLOT_COUNT; slot++)
    {
        g_iRTransferBotSlotOwnerUserId[client][slot] = 0;
        g_bRTransferBotSlotExclusive[client][slot] = false;
    }
}

void StartRespawnTransferDelay(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_bAwaitingRespawn[client] = false;
    g_fRespawnTransferBlockedUntil[client] = GetGameTime() + g_fRespawnTransferDelay;
}

void TransferRespawnGuardState(int fromClient, int toClient)
{
    if (fromClient < 1 || fromClient > MaxClients
        || toClient < 1 || toClient > MaxClients)
    {
        return;
    }

    g_bAwaitingRespawn[toClient] = g_bAwaitingRespawn[fromClient];
    g_fRespawnTransferBlockedUntil[toClient] = g_fRespawnTransferBlockedUntil[fromClient];

    for (int type = 0; type < view_as<int>(ItemCooldown_Count); type++)
    {
        g_fItemTransferBlockedUntil[toClient][type] = g_fItemTransferBlockedUntil[fromClient][type];
        g_fItemTransferBlockedUntil[fromClient][type] = 0.0;
    }

    g_bThrowableCooldownFromMolotov[toClient] = g_bThrowableCooldownFromMolotov[fromClient];
    g_bThrowableCooldownFromMolotov[fromClient] = false;

    g_bAwaitingRespawn[fromClient] = false;
    g_fRespawnTransferBlockedUntil[fromClient] = 0.0;
}

bool IsRespawnTransferBlocked(int client, float now)
{
    return client >= 1
        && client <= MaxClients
        && g_fRespawnTransferBlockedUntil[client] > now;
}

void QueueAfkBotTransferGrace(int player, int bot)
{
    if (player < 1 || player > MaxClients
        || bot < 1 || bot > MaxClients)
    {
        return;
    }

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(player));
    pack.WriteCell(GetClientUserId(bot));
    RequestFrame(Frame_StartAfkBotTransferGrace, pack);
}

public void Frame_StartAfkBotTransferGrace(any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();
    int player = GetClientOfUserId(pack.ReadCell());
    int bot = GetClientOfUserId(pack.ReadCell());
    delete pack;

    StartAfkBotTransferGrace(player, bot);
}

void StartAfkBotTransferGrace(int player, int bot)
{
    if (!IsIdleBotLinkedToPlayer(bot, player))
    {
        ClearAfkBotTransferGrace(bot);
        return;
    }

    g_fAfkBotTransferBlockedUntil[bot] = GetGameTime() + g_fAfkBotTransferGrace;
}

void ClearAfkBotTransferGrace(int client)
{
    if (client >= 1 && client <= MaxClients)
    {
        g_fAfkBotTransferBlockedUntil[client] = 0.0;
    }
}

bool IsAfkBotTransferBlocked(int client, float now)
{
    if (client < 1 || client > MaxClients
        || g_fAfkBotTransferBlockedUntil[client] <= now)
    {
        return false;
    }

    // Only protect bots that are still reserved by an idle human. If the
    // player disconnects or takes control again, the bot becomes pure immediately.
    if (!IsSurvivorClient(client) || !IsFakeClient(client) || !HasIdlePlayer(client))
    {
        ClearAfkBotTransferGrace(client);
        return false;
    }

    return true;
}

bool IsIdleBotLinkedToPlayer(int bot, int player)
{
    if (bot < 1 || bot > MaxClients
        || player < 1 || player > MaxClients
        || !IsClientInGame(bot)
        || !IsFakeClient(bot)
        || !IsClientInGame(player)
        || IsFakeClient(player)
        || !HasEntProp(bot, Prop_Send, "m_humanSpectatorUserID"))
    {
        return false;
    }

    return GetEntProp(bot, Prop_Send, "m_humanSpectatorUserID") == GetClientUserId(player);
}

bool HasIdlePlayer(int bot)
{
    return bot >= 1
        && bot <= MaxClients
        && IsClientInGame(bot)
        && IsFakeClient(bot)
        && HasEntProp(bot, Prop_Send, "m_humanSpectatorUserID")
        && GetEntProp(bot, Prop_Send, "m_humanSpectatorUserID") > 0;
}

public Action Timer_Main(Handle timer)
{
    UpdateSaferoomExitState();

    if (!g_bSurvivorsLeftStartArea)
    {
        return Plugin_Continue;
    }

    RunAutomaticTransfers();
    RunAutomaticMapGrabs();
    return Plugin_Continue;
}

void UpdateSaferoomExitState()
{
    if (g_bSurvivorsLeftStartArea || !L4D_HasAnySurvivorLeftSafeArea())
    {
        return;
    }

    // The native can become true before a player is fully outside on some maps.
    // Match Group Check's checkpoint test so actions only begin after a survivor
    // is actually out of the starting saferoom. This also handles late loads.
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client) || GetClientTeam(client) != 2 || !IsPlayerAlive(client))
        {
            continue;
        }

        if (!IsClientInsideSafeArea(client))
        {
            g_bSurvivorsLeftStartArea = true;
            return;
        }
    }
}

bool IsClientInsideSafeArea(int client)
{
    if (!HasEntProp(client, Prop_Send, "m_isInCheckpoint"))
    {
        return false;
    }

    return GetEntProp(client, Prop_Send, "m_isInCheckpoint") != 0;
}

void RunAutomaticTransfers()
{
    float now = GetGameTime();

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsBotSurvivor(bot)
            || g_fNextAction[bot] > now
            || IsRespawnTransferBlocked(bot, now)
            || IsAfkBotTransferBlocked(bot, now))
        {
            continue;
        }

        bool transferred = false;

        for (int player = 1; player <= MaxClients; player++)
        {
            if (!IsActivePlayerSurvivor(player)
                || g_fNextAction[player] > now
                || IsRespawnTransferBlocked(player, now)
                || !AreClientsWithinRange(bot, player, g_fAutoTransferRange))
            {
                continue;
            }

            if (TryAutomaticMeleeTransfer(bot, player))
            {
                transferred = true;
                break;
            }

            for (int index = 0; index < sizeof(g_iSlotPriority); index++)
            {
                int slot = g_iSlotPriority[index];
                int botWeapon = GetPlayerWeaponSlot(bot, slot);

                if (IsRTransferBotSlotBlockedForPlayer(bot, slot, player)
                    || !IsUsableWeaponEntity(botWeapon)
                    || GetPlayerWeaponSlot(player, slot) != -1
                    || (slot == view_as<int>(L4DWeaponSlot_Grenade)
                        && HasHigherPriorityThrowableDonor(bot, player, now)))
                {
                    continue;
                }

                if (BeginVisibleBotTransfer(
                    bot,
                    player,
                    slot,
                    VisualTransfer_Slot))
                {
                    transferred = true;
                    break;
                }
            }

            if (transferred)
            {
                break;
            }
        }
    }
}


bool HasHigherPriorityThrowableDonor(
    int currentBot,
    int receiver,
    float now)
{
    int grenadeSlot = view_as<int>(L4DWeaponSlot_Grenade);
    int currentWeapon = GetPlayerWeaponSlot(currentBot, grenadeSlot);
    if (!IsUsableWeaponEntity(currentWeapon))
    {
        return false;
    }

    int currentPriority = GetThrowableSlotPriority(
        L4D2_GetWeaponId(currentWeapon)
    );
    if (currentPriority <= 0)
    {
        return false;
    }

    for (int candidate = 1; candidate <= MaxClients; candidate++)
    {
        if (candidate == currentBot
            || !IsBotSurvivor(candidate)
            || IsRTransferBotSlotBlockedForPlayer(candidate, grenadeSlot, receiver)
            || g_fNextAction[candidate] > now
            || IsRespawnTransferBlocked(candidate, now)
            || IsAfkBotTransferBlocked(candidate, now)
            || !AreClientsWithinRange(
                candidate,
                receiver,
                g_fAutoTransferRange
            ))
        {
            continue;
        }

        int candidateWeapon = GetPlayerWeaponSlot(candidate, grenadeSlot);
        if (!IsUsableWeaponEntity(candidateWeapon)
            || IsWeaponTransferBlocked(receiver, candidateWeapon, now))
        {
            continue;
        }

        int candidatePriority = GetThrowableSlotPriority(
            L4D2_GetWeaponId(candidateWeapon)
        );
        if (candidatePriority > currentPriority)
        {
            return true;
        }
    }

    return false;
}

bool TryAutomaticMeleeTransfer(int bot, int player)
{
    int secondarySlot = view_as<int>(L4DWeaponSlot_Secondary);
    int playerSecondary = GetPlayerWeaponSlot(player, secondarySlot);
    int botSecondary = GetPlayerWeaponSlot(bot, secondarySlot);

    if (!IsSinglePistol(playerSecondary) || !IsMeleeWeapon(botSecondary))
    {
        return false;
    }

    return BeginVisibleBotTransfer(
        bot,
        player,
        secondarySlot,
        VisualTransfer_Swap);
}

void RunAutomaticMapGrabs()
{
    float now = GetGameTime();

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsBotSurvivor(bot)
            || g_fNextAction[bot] > now
            || IsRespawnTransferBlocked(bot, now)
            || IsAfkBotTransferBlocked(bot, now))
        {
            continue;
        }

        for (int index = 0; index < sizeof(g_iSlotPriority); index++)
        {
            int slot = g_iSlotPriority[index];
            int currentWeapon = GetPlayerWeaponSlot(bot, slot);

            // Never replace anything the bot already has. Automatic map
            // pickup is strictly empty-slot-only for every inventory slot.
            if (currentWeapon != -1)
            {
                continue;
            }

            int entity = FindMapPickupForSlot(slot, bot, now);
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

bool BeginVisibleBotTransfer(
    int bot,
    int player,
    int slot,
    VisualTransferMode mode)
{
    float now = GetGameTime();

    if (!IsBotSurvivor(bot)
        || !IsActivePlayerSurvivor(player)
        || g_bVisibleTransferActive[bot]
        || g_bVisibleTransferActive[player]
        || g_fNextAction[bot] > now
        || g_fNextAction[player] > now
        || IsRespawnTransferBlocked(bot, now)
        || IsRespawnTransferBlocked(player, now)
        || IsAfkBotTransferBlocked(bot, now)
        || !AreClientsWithinRange(bot, player, g_fAutoTransferRange)
        || !HasClearTransferLineOfSight(bot, player))
    {
        return false;
    }

    int botWeapon = GetPlayerWeaponSlot(bot, slot);
    if (!IsUsableWeaponEntity(botWeapon)
        || IsWeaponTransferBlocked(player, botWeapon, now))
    {
        return false;
    }

    if (mode == VisualTransfer_Slot)
    {
        if (GetPlayerWeaponSlot(player, slot) != -1)
        {
            return false;
        }
    }
    else
    {
        int playerWeapon = GetPlayerWeaponSlot(player, slot);
        if (!IsUsableWeaponEntity(playerWeapon)
            || IsWeaponTransferBlocked(bot, playerWeapon, now))
        {
            return false;
        }
    }

    g_bVisibleTransferActive[bot] = true;
    g_bVisibleTransferActive[player] = true;

    // Reserve both clients for the one-second look + one-second equip sequence.
    float reservedUntil =
        now
        + g_fVisibleTransferLookDuration
        + g_fVisibleTransferEquipDuration
        + g_fActionCooldown;

    g_fNextAction[bot] = reservedUntil;
    g_fNextAction[player] = reservedUntil;

    // First stage: look at the recipient for one full second before
    // visibly equipping the item.
    g_bVisibleTransferItemEquipped[bot] = false;
    FaceClientTowardsClient(bot, player);

    DataPack pack = new DataPack();
    CreateDataTimer(
        g_fVisibleTransferLookInterval,
        Timer_VisibleTransferLook,
        pack,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE);

    pack.WriteCell(GetClientUserId(bot));
    pack.WriteCell(GetClientUserId(player));
    pack.WriteCell(slot);
    pack.WriteCell(view_as<int>(mode));
    pack.WriteCell(EntIndexToEntRef(botWeapon));
    pack.WriteFloat(now);

    return true;
}

public Action Timer_VisibleTransferLook(Handle timer, DataPack pack)
{
    pack.Reset();

    int bot = GetClientOfUserId(pack.ReadCell());
    int player = GetClientOfUserId(pack.ReadCell());
    int slot = pack.ReadCell();
    VisualTransferMode mode = view_as<VisualTransferMode>(pack.ReadCell());
    int expectedWeapon = EntRefToEntIndex(pack.ReadCell());
    float startedAt = pack.ReadFloat();

    if (!CanContinueVisibleBotTransfer(
        bot,
        player,
        slot,
        mode,
        expectedWeapon))
    {
        CancelVisibleBotTransfer(bot, player);
        return Plugin_Stop;
    }

    float elapsed = GetGameTime() - startedAt;

    // Keep the bot facing the receiver throughout both stages.
    FaceClientTowardsClient(bot, player);

    // Stage 1: look only for one full second.
    if (elapsed < g_fVisibleTransferLookDuration)
    {
        return Plugin_Continue;
    }

    // Stage 2 begins: equip the item once, then keep it in hand for one
    // full second while continuing to face the receiver.
    if (!g_bVisibleTransferItemEquipped[bot])
    {
        SetEntPropEnt(bot, Prop_Send, "m_hActiveWeapon", expectedWeapon);
        L4D2Direct_DoAnimationEvent(
            bot,
            view_as<int>(PLAYERANIMEVENT_CHANGE_SLOT));
        g_bVisibleTransferItemEquipped[bot] = true;
    }
    else
    {
        SetEntPropEnt(bot, Prop_Send, "m_hActiveWeapon", expectedWeapon);
    }

    if (elapsed <
        (g_fVisibleTransferLookDuration + g_fVisibleTransferEquipDuration))
    {
        return Plugin_Continue;
    }

    // After one second looking and one second visibly holding the item,
    // say "Take this" and transfer immediately.
    FakeClientCommand(bot, "vocalize PlayerAlertGiveItem");

    ClearVisibleBotTransferState(bot, player);

    bool transferred;
    if (mode == VisualTransfer_Swap)
    {
        // Existing melee swap expects player first, bot second.
        transferred = SwapSlots(player, bot, slot);
    }
    else
    {
        transferred = TransferSlot(bot, player, slot);
    }

    if (!transferred)
    {
        SetActionCooldown(bot);
        SetActionCooldown(player);
    }

    return Plugin_Stop;
}

bool CanContinueVisibleBotTransfer(
    int bot,
    int player,
    int slot,
    VisualTransferMode mode,
    int expectedWeapon)
{
    float now = GetGameTime();

    if (!IsBotSurvivor(bot)
        || !IsActivePlayerSurvivor(player)
        || !g_bVisibleTransferActive[bot]
        || !g_bVisibleTransferActive[player]
        || IsRespawnTransferBlocked(bot, now)
        || IsRespawnTransferBlocked(player, now)
        || IsAfkBotTransferBlocked(bot, now)
        || !AreClientsWithinRange(bot, player, g_fAutoTransferRange)
        || !HasClearTransferLineOfSight(bot, player)
        || !IsUsableWeaponEntity(expectedWeapon)
        || GetPlayerWeaponSlot(bot, slot) != expectedWeapon
        || IsWeaponTransferBlocked(player, expectedWeapon, now))
    {
        return false;
    }

    if (mode == VisualTransfer_Slot)
    {
        return GetPlayerWeaponSlot(player, slot) == -1;
    }

    int playerWeapon = GetPlayerWeaponSlot(player, slot);
    return IsUsableWeaponEntity(playerWeapon)
        && !IsWeaponTransferBlocked(bot, playerWeapon, now);
}

bool HasClearTransferLineOfSight(int bot, int player)
{
    if (!IsSurvivorClient(bot) || !IsSurvivorClient(player))
    {
        return false;
    }

    float botEyes[3];
    float playerEyes[3];

    GetClientEyePosition(bot, botEyes);
    GetClientEyePosition(player, playerEyes);

    Handle trace = TR_TraceRayFilterEx(
        botEyes,
        playerEyes,
        MASK_VISIBLE,
        RayType_EndPoint,
        TraceFilter_IgnoreClients);

    bool clear = !TR_DidHit(trace);
    delete trace;

    return clear;
}

public bool TraceFilter_IgnoreClients(
    int entity,
    int contentsMask,
    any data)
{
    // Players themselves are not treated as visual obstructions. World
    // geometry, doors and solid props still block the trace normally.
    return entity < 1 || entity > MaxClients;
}

void ClearVisibleBotTransferState(int bot, int player)
{
    if (bot >= 1 && bot <= MaxClients)
    {
        g_bVisibleTransferActive[bot] = false;
        g_bVisibleTransferItemEquipped[bot] = false;
    }

    if (player >= 1 && player <= MaxClients)
    {
        g_bVisibleTransferActive[player] = false;
        g_bVisibleTransferItemEquipped[player] = false;
    }
}

void CancelVisibleBotTransfer(int bot, int player)
{
    ClearVisibleBotTransferState(bot, player);

    if (bot >= 1
        && bot <= MaxClients
        && IsClientInGame(bot))
    {
        SetActionCooldown(bot);
    }

    if (player >= 1
        && player <= MaxClients
        && IsClientInGame(player))
    {
        SetActionCooldown(player);
    }
}

void FaceClientTowardsClient(int client, int target)
{
    if (!IsSurvivorClient(client)
        || !IsSurvivorClient(target))
    {
        return;
    }

    // Use the recipient's actual server-side eye/head position as the target
    // point, then rotate the bot with the same simple method used by
    // l4d2_rbs_vocalize's bot-look behavior.
    float eyePosition[3];
    float targetPosition[3];
    float direction[3];
    float lookAngles[3];

    GetClientEyePosition(client, eyePosition);
    GetClientEyePosition(target, targetPosition);
    MakeVectorFromPoints(eyePosition, targetPosition, direction);

    if (GetVectorLength(direction) <= 1.0)
    {
        return;
    }

    GetVectorAngles(direction, lookAngles);
    lookAngles[2] = 0.0;

    // Rotate only. Do not force m_angRotation separately; the direct body-yaw
    // writes can fight the survivor bot's normal animation/AI orientation.
    // This intentionally mirrors the known-working vocalize implementation.
    TeleportEntity(client, NULL_VECTOR, lookAngles, NULL_VECTOR);
}


bool TransferSlot(int giver, int receiver, int slot)
{
    float now = GetGameTime();
    if (IsRespawnTransferBlocked(giver, now)
        || IsRespawnTransferBlocked(receiver, now)
        || IsAfkBotTransferBlocked(giver, now))
    {
        return false;
    }

    if (GetPlayerWeaponSlot(receiver, slot) != -1)
    {
        return false;
    }

    int weapon = GetPlayerWeaponSlot(giver, slot);
    if (!IsUsableWeaponEntity(weapon)
        || IsWeaponTransferBlocked(receiver, weapon, now))
    {
        return false;
    }

    WeaponState state;
    if (!CaptureWeaponState(giver, weapon, state))
    {
        return false;
    }

    ClearReserveAmmo(giver, weapon);
    RemoveWeaponSlot(giver, slot);

    bool createFreshPrimaryCopy = slot == view_as<int>(L4DWeaponSlot_Primary)
        && IsFakeClient(giver);

    // Bot primaries are recreated from the weapon classname instead of
    // inheriting the bot entity's clip/reserve state. This mirrors the known-
    // working respawn restore path and avoids copying a bot's zero ammo pool.
    int newWeapon = CreateWeaponFromState(receiver, state, createFreshPrimaryCopy);
    if (newWeapon == -1)
    {
        CreateWeaponFromState(giver, state);
        return false;
    }

    if (createFreshPrimaryCopy)
    {
        FillFullTransferredPrimaryAmmo(receiver, newWeapon);
    }

    SetActionCooldown(giver);
    SetActionCooldown(receiver);
    return true;
}

bool SwapSlots(int firstClient, int secondClient, int slot)
{
    float now = GetGameTime();
    if (IsRespawnTransferBlocked(firstClient, now)
        || IsRespawnTransferBlocked(secondClient, now)
        || IsAfkBotTransferBlocked(firstClient, now)
        || IsAfkBotTransferBlocked(secondClient, now))
    {
        return false;
    }

    int firstWeapon = GetPlayerWeaponSlot(firstClient, slot);
    int secondWeapon = GetPlayerWeaponSlot(secondClient, slot);

    if (!IsUsableWeaponEntity(firstWeapon) || !IsUsableWeaponEntity(secondWeapon)
        || IsWeaponTransferBlocked(firstClient, secondWeapon, now)
        || IsWeaponTransferBlocked(secondClient, firstWeapon, now))
    {
        return false;
    }

    WeaponState firstState;
    WeaponState secondState;

    if (!CaptureWeaponState(firstClient, firstWeapon, firstState)
        || !CaptureWeaponState(secondClient, secondWeapon, secondState))
    {
        return false;
    }

    ClearReserveAmmo(firstClient, firstWeapon);
    ClearReserveAmmo(secondClient, secondWeapon);
    RemoveWeaponSlot(firstClient, slot);
    RemoveWeaponSlot(secondClient, slot);

    bool freshPrimaryForFirst = slot == view_as<int>(L4DWeaponSlot_Primary)
        && IsFakeClient(secondClient);
    bool freshPrimaryForSecond = slot == view_as<int>(L4DWeaponSlot_Primary)
        && IsFakeClient(firstClient);

    int newFirst = CreateWeaponFromState(firstClient, secondState, freshPrimaryForFirst);
    int newSecond = CreateWeaponFromState(secondClient, firstState, freshPrimaryForSecond);

    if (newFirst == -1 || newSecond == -1)
    {
        RemoveWeaponSlot(firstClient, slot);
        RemoveWeaponSlot(secondClient, slot);
        CreateWeaponFromState(firstClient, firstState);
        CreateWeaponFromState(secondClient, secondState);
        return false;
    }

    if (freshPrimaryForFirst)
    {
        FillFullTransferredPrimaryAmmo(firstClient, newFirst);
    }

    if (freshPrimaryForSecond)
    {
        FillFullTransferredPrimaryAmmo(secondClient, newSecond);
    }

    SetActionCooldown(firstClient);
    SetActionCooldown(secondClient);
    return true;
}

bool CaptureWeaponState(int owner, int weapon, WeaponState state)
{
    state.valid = false;
    state.classname[0] = '\0';
    state.meleeScript[0] = '\0';
    state.clip1 = -1;
    state.reserveAmmo = 0;
    state.hasReserveAmmo = false;
    state.upgrades = 0;
    state.upgradedAmmo = 0;
    state.skin = -1;
    state.dualPistols = false;

    if (!IsUsableWeaponEntity(weapon) || !GetEdictClassname(weapon, state.classname, sizeof(state.classname)))
    {
        return false;
    }

    if (StrEqual(state.classname, "weapon_melee"))
    {
        GetMeleeScriptName(weapon, state.meleeScript, sizeof(state.meleeScript));
        if (state.meleeScript[0] == '\0')
        {
            return false;
        }
    }

    if (HasEntProp(weapon, Prop_Send, "m_iClip1"))
    {
        state.clip1 = GetEntProp(weapon, Prop_Send, "m_iClip1");
    }

    if (GetSlotForWeaponId(L4D2_GetWeaponId(weapon)) == view_as<int>(L4DWeaponSlot_Primary))
    {
        state.reserveAmmo = L4D_GetReserveAmmo(owner, weapon);
        state.hasReserveAmmo = true;
    }

    state.upgrades = L4D2_GetWeaponUpgrades(weapon);
    state.upgradedAmmo = L4D2_GetWeaponUpgradeAmmoCount(weapon);

    if (HasEntProp(weapon, Prop_Send, "m_nSkin"))
    {
        state.skin = GetEntProp(weapon, Prop_Send, "m_nSkin");
    }

    if (StrEqual(state.classname, "weapon_pistol") && HasEntProp(weapon, Prop_Send, "m_isDualWielding"))
    {
        state.dualPistols = GetEntProp(weapon, Prop_Send, "m_isDualWielding") != 0;
    }

    state.valid = true;
    return true;
}

int CreateWeaponFromState(int client, WeaponState state, bool freshPrimaryCopy = false)
{
    if (!state.valid || !IsClientInGame(client))
    {
        return -1;
    }

    int weapon;

    if (StrEqual(state.classname, "weapon_melee"))
    {
        weapon = CreateMeleeForClient(client, state.meleeScript);
    }
    else
    {
        weapon = GivePlayerItem(client, state.classname);

        if (weapon != -1 && state.dualPistols && StrEqual(state.classname, "weapon_pistol"))
        {
            GivePlayerItem(client, "weapon_pistol");
            weapon = GetPlayerWeaponSlot(client, view_as<int>(L4DWeaponSlot_Secondary));
        }
    }

    if (!IsUsableWeaponEntity(weapon))
    {
        return -1;
    }

    // A fresh bot-primary copy must keep the ammo state produced by
    // GivePlayerItem. Do not overwrite it with the bot's captured clip or
    // reserve values; the next-frame player-ammo write below normalizes both to full.
    if (!freshPrimaryCopy)
    {
        if (state.clip1 >= 0 && HasEntProp(weapon, Prop_Send, "m_iClip1"))
        {
            SetEntProp(weapon, Prop_Send, "m_iClip1", state.clip1);
        }

        if (state.hasReserveAmmo)
        {
            L4D_SetReserveAmmo(client, weapon, state.reserveAmmo);
        }
    }

    L4D2_SetWeaponUpgrades(weapon, state.upgrades);
    L4D2_SetWeaponUpgradeAmmoCount(weapon, state.upgradedAmmo);

    if (state.skin >= 0 && HasEntProp(weapon, Prop_Send, "m_nSkin"))
    {
        SetEntProp(weapon, Prop_Send, "m_nSkin", state.skin);
    }

    EquipPlayerWeapon(client, weapon);
    return weapon;
}

void FillFullTransferredPrimaryAmmo(int client, int weapon)
{
    if (!IsSurvivorClient(client) || !IsPlayerAlive(client) || !IsUsableWeaponEntity(weapon))
    {
        return;
    }

    FillTransferredPrimaryClip(weapon);

    // Reserve ammo belongs to the survivor, not the weapon entity. GivePlayerItem
    // may not have finished attaching the new primary when this function runs,
    // so perform the m_iAmmo write on the next frame, matching the reliable
    // equip-post pattern used by custom reserve-ammo plugins.
    DataPack pack = new DataPack();
    CreateDataTimer(
        0.0,
        Timer_SetTransferredPrimaryReserveAmmo,
        pack,
        TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE);
    pack.WriteCell(GetClientUserId(client));
    pack.WriteCell(EntIndexToEntRef(weapon));
}

public Action Timer_SetTransferredPrimaryReserveAmmo(Handle timer, DataPack pack)
{
    pack.Reset();

    int client = GetClientOfUserId(pack.ReadCell());
    int weapon = EntRefToEntIndex(pack.ReadCell());

    if (!IsSurvivorClient(client)
        || !IsPlayerAlive(client)
        || !IsUsableWeaponEntity(weapon)
        || GetPlayerWeaponSlot(client, view_as<int>(L4DWeaponSlot_Primary)) != weapon)
    {
        return Plugin_Stop;
    }

    if (!HasEntProp(weapon, Prop_Send, "m_iPrimaryAmmoType")
        || !HasEntProp(client, Prop_Send, "m_iAmmo"))
    {
        return Plugin_Stop;
    }

    int ammoType = GetEntProp(weapon, Prop_Send, "m_iPrimaryAmmoType");
    if (ammoType < 0)
    {
        return Plugin_Stop;
    }

    char classname[64];
    if (!GetEdictClassname(weapon, classname, sizeof(classname)))
    {
        return Plugin_Stop;
    }

    // Match l4d2_m60andgl exactly for the two special primaries. That plugin
    // maintains reserve ammunition for these weapons through Left4DHooks
    // rather than the normal weapon-family ammo-limit ConVars.
    if (StrEqual(classname, "weapon_rifle_m60", false))
    {
        L4D_SetReserveAmmo(client, weapon, M60_TRANSFER_RESERVE_AMMO);
        return Plugin_Stop;
    }

    if (StrEqual(classname, "weapon_grenade_launcher", false))
    {
        L4D_SetReserveAmmo(client, weapon, GL_TRANSFER_RESERVE_AMMO);
        return Plugin_Stop;
    }

    int reserveAmmo = GetFullPrimaryReserveAmmo(classname);
    if (reserveAmmo >= 0)
    {
        SetEntProp(client, Prop_Send, "m_iAmmo", reserveAmmo, 4, ammoType);
    }

    return Plugin_Stop;
}

int GetFullPrimaryReserveAmmo(const char[] classname)
{
    // Reserve ammunition is stored on the survivor. Resolve the maximum from
    // the game/server ConVar for the exact primary weapon family each time a
    // bot-origin weapon is copied. This respects server-side ammo changes
    // without adding any plugin ConVars.
    char ammoLimitConVar[64];
    int fallback;

    if (!GetPrimaryReserveAmmoLimit(classname, ammoLimitConVar, sizeof(ammoLimitConVar), fallback))
    {
        return -1;
    }

    return GetGameAmmoLimit(ammoLimitConVar, fallback);
}

bool GetPrimaryReserveAmmoLimit(
    const char[] classname,
    char[] convarName,
    int convarNameLength,
    int &fallback)
{
    convarName[0] = '\0';
    fallback = 0;

    // SMG family.
    if (StrEqual(classname, "weapon_smg", false)
        || StrEqual(classname, "weapon_smg_silenced", false)
        || StrEqual(classname, "weapon_smg_mp5", false))
    {
        strcopy(convarName, convarNameLength, "ammo_smg_max");
        fallback = 650;
        return true;
    }

    // Assault-rifle family.
    if (StrEqual(classname, "weapon_rifle", false)
        || StrEqual(classname, "weapon_rifle_ak47", false)
        || StrEqual(classname, "weapon_rifle_desert", false)
        || StrEqual(classname, "weapon_rifle_sg552", false))
    {
        strcopy(convarName, convarNameLength, "ammo_assaultrifle_max");
        fallback = 360;
        return true;
    }

    // Tier-1 pump shotgun family.
    if (StrEqual(classname, "weapon_pumpshotgun", false)
        || StrEqual(classname, "weapon_shotgun_chrome", false))
    {
        strcopy(convarName, convarNameLength, "ammo_shotgun_max");
        fallback = 56;
        return true;
    }

    // Tier-2 automatic shotgun family.
    if (StrEqual(classname, "weapon_autoshotgun", false)
        || StrEqual(classname, "weapon_shotgun_spas", false))
    {
        strcopy(convarName, convarNameLength, "ammo_autoshotgun_max");
        fallback = 90;
        return true;
    }

    // Hunting rifle has its own reserve limit.
    if (StrEqual(classname, "weapon_hunting_rifle", false))
    {
        strcopy(convarName, convarNameLength, "ammo_huntingrifle_max");
        fallback = 150;
        return true;
    }

    // Military and Counter-Strike sniper family.
    if (StrEqual(classname, "weapon_sniper_military", false)
        || StrEqual(classname, "weapon_sniper_scout", false)
        || StrEqual(classname, "weapon_sniper_awp", false))
    {
        strcopy(convarName, convarNameLength, "ammo_sniperrifle_max");
        fallback = 180;
        return true;
    }

    return false;
}

int GetGameAmmoLimit(const char[] convarName, int fallback)
{
    ConVar ammoLimit = FindConVar(convarName);
    if (ammoLimit == null)
    {
        return fallback;
    }

    int value = ammoLimit.IntValue;
    return value >= 0 ? value : fallback;
}

void FillTransferredPrimaryClip(int weapon)
{
    if (!IsUsableWeaponEntity(weapon) || !HasEntProp(weapon, Prop_Send, "m_iClip1"))
    {
        return;
    }

    char classname[64];
    if (!GetEdictClassname(weapon, classname, sizeof(classname)))
    {
        return;
    }

    int clipSize = GetPrimaryWeaponClipSize(classname);
    if (clipSize > 0)
    {
        SetEntProp(weapon, Prop_Send, "m_iClip1", clipSize);
    }
}

int GetPrimaryWeaponClipSize(const char[] classname)
{
    if (StrEqual(classname, "weapon_smg", false)
        || StrEqual(classname, "weapon_smg_silenced", false)
        || StrEqual(classname, "weapon_smg_mp5", false))
    {
        return 50;
    }

    if (StrEqual(classname, "weapon_rifle_desert", false))
    {
        return 60;
    }

    if (StrEqual(classname, "weapon_rifle_m60", false))
    {
        return 150;
    }

    if (StrEqual(classname, "weapon_rifle", false)
        || StrEqual(classname, "weapon_rifle_ak47", false)
        || StrEqual(classname, "weapon_rifle_sg552", false))
    {
        return 50;
    }

    if (StrEqual(classname, "weapon_pumpshotgun", false)
        || StrEqual(classname, "weapon_shotgun_chrome", false))
    {
        return 8;
    }

    if (StrEqual(classname, "weapon_autoshotgun", false)
        || StrEqual(classname, "weapon_shotgun_spas", false))
    {
        return 10;
    }

    if (StrEqual(classname, "weapon_hunting_rifle", false)
        || StrEqual(classname, "weapon_sniper_scout", false))
    {
        return 15;
    }

    if (StrEqual(classname, "weapon_sniper_military", false))
    {
        return 30;
    }

    if (StrEqual(classname, "weapon_sniper_awp", false))
    {
        return 20;
    }

    if (StrEqual(classname, "weapon_grenade_launcher", false))
    {
        return 1;
    }

    return 0;
}

int CreateMeleeForClient(int client, const char[] meleeScript)
{
    if (meleeScript[0] == '\0')
    {
        return -1;
    }

    int weapon = CreateEntityByName("weapon_melee");
    if (weapon == -1)
    {
        return -1;
    }

    DispatchKeyValue(weapon, "melee_script_name", meleeScript);
    if (!DispatchSpawn(weapon))
    {
        RemoveEntity(weapon);
        return -1;
    }

    EquipPlayerWeapon(client, weapon);
    return weapon;
}

void RemoveWeaponSlot(int client, int slot)
{
    int weapon;

    while ((weapon = GetPlayerWeaponSlot(client, slot)) != -1)
    {
        RemovePlayerItem(client, weapon);

        if (IsValidEntity(weapon))
        {
            RemoveEntity(weapon);
        }
    }
}

void ClearReserveAmmo(int client, int weapon)
{
    if (IsUsableWeaponEntity(weapon)
        && GetSlotForWeaponId(L4D2_GetWeaponId(weapon)) == view_as<int>(L4DWeaponSlot_Primary))
    {
        L4D_SetReserveAmmo(client, weapon, 0);
    }
}

void SetActionCooldown(int client)
{
    if (client >= 1 && client <= MaxClients)
    {
        g_fNextAction[client] = GetGameTime() + g_fActionCooldown;
    }
}

void StartItemTransferCooldown(int client, ItemCooldownType type)
{
    if (!IsSurvivorClient(client)
        || type <= ItemCooldown_None
        || type >= ItemCooldown_Count)
    {
        return;
    }

    g_fItemTransferBlockedUntil[client][type] = GetGameTime() + g_fItemTransferCooldown;
}

void ClearMolotovThrowableCooldown(int client)
{
    if (!IsSurvivorClient(client)
        || !g_bThrowableCooldownFromMolotov[client])
    {
        return;
    }

    float now = GetGameTime();
    if (g_fItemTransferBlockedUntil[client][ItemCooldown_Throwable] <= now)
    {
        g_bThrowableCooldownFromMolotov[client] = false;
        return;
    }

    g_fItemTransferBlockedUntil[client][ItemCooldown_Throwable] = 0.0;
    g_bThrowableCooldownFromMolotov[client] = false;
}

bool IsWeaponTransferBlocked(int receiver, int weapon, float now)
{
    if (!IsUsableWeaponEntity(weapon))
    {
        return false;
    }

    return IsWeaponIdTransferBlocked(receiver, L4D2_GetWeaponId(weapon), now);
}

bool IsWeaponIdTransferBlocked(int receiver, L4D2WeaponId weaponId, float now)
{
    ItemCooldownType type = GetItemCooldownType(weaponId);
    return type != ItemCooldown_None
        && receiver >= 1
        && receiver <= MaxClients
        && g_fItemTransferBlockedUntil[receiver][type] > now;
}

ItemCooldownType GetItemCooldownType(L4D2WeaponId weaponId)
{
    switch (weaponId)
    {
        case L4D2WeaponId_Molotov,
             L4D2WeaponId_PipeBomb,
             L4D2WeaponId_Vomitjar:
        {
            return ItemCooldown_Throwable;
        }

        case L4D2WeaponId_FirstAidKit:
        {
            return ItemCooldown_FirstAidKit;
        }

        case L4D2WeaponId_PainPills,
             L4D2WeaponId_Adrenaline:
        {
            return ItemCooldown_TempHealth;
        }
    }

    return ItemCooldown_None;
}

bool IsRTransferBotSlotBlockedForPlayer(int bot, int slot, int player)
{
    if (bot < 1 || bot > MaxClients
        || slot < 0 || slot >= TRANSFER_SLOT_COUNT)
    {
        return false;
    }

    int ownerUserId = g_iRTransferBotSlotOwnerUserId[bot][slot];
    if (ownerUserId <= 0)
    {
        return false;
    }

    // A returnable exchange is exclusive: only rtransfer may move that item
    // until the hold expires or the exchange is resolved. A normal manual give
    // only blocks the original giver, preserving the old anti-bounce behavior
    // while allowing natural bot sharing with other players.
    if (g_bRTransferBotSlotExclusive[bot][slot])
    {
        return true;
    }

    return IsSurvivorClient(player)
        && !IsFakeClient(player)
        && GetClientUserId(player) == ownerUserId;
}



bool AreClientsWithinRange(int firstClient, int secondClient, float maxDistance)
{
    float firstOrigin[3];
    float secondOrigin[3];
    GetClientAbsOrigin(firstClient, firstOrigin);
    GetClientAbsOrigin(secondClient, secondOrigin);

    return GetVectorDistance(firstOrigin, secondOrigin, true) <= maxDistance * maxDistance;
}

bool IsPistolWeapon(int weapon)
{
    if (!IsUsableWeaponEntity(weapon))
    {
        return false;
    }

    char classname[64];
    GetEdictClassname(weapon, classname, sizeof(classname));
    return StrEqual(classname, "weapon_pistol");
}

bool IsSinglePistol(int weapon)
{
    if (!IsPistolWeapon(weapon))
    {
        return false;
    }

    return !HasEntProp(weapon, Prop_Send, "m_isDualWielding")
        || GetEntProp(weapon, Prop_Send, "m_isDualWielding") == 0;
}

bool IsMeleeWeapon(int weapon)
{
    if (!IsUsableWeaponEntity(weapon))
    {
        return false;
    }

    char classname[64];
    GetEdictClassname(weapon, classname, sizeof(classname));
    return StrEqual(classname, "weapon_melee") || StrEqual(classname, "weapon_chainsaw");
}

bool IsUsableWeaponEntity(int entity)
{
    return entity > MaxClients && IsValidEntity(entity);
}

bool IsSurvivorClient(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == 2;
}

bool IsActivePlayerSurvivor(int client)
{
    return IsValidSurvivor(client) && !IsFakeClient(client);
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

    if (GetEntProp(client, Prop_Send, "m_isIncapacitated", 1) != 0)
    {
        return false;
    }

    if (GetEntPropEnt(client, Prop_Send, "m_reviveOwner") > 0)
    {
        return false;
    }

    return true;
}

int FindMapPickupForSlot(int wantedSlot, int receiver, float now)
{
    int maxEntities = GetMaxEntities();
    int bestEntity = -1;
    int bestPriority = 0;
    int highestPriority = GetHighestMapPickupPriorityForSlot(wantedSlot);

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

        if (strncmp(classname, "weapon_", 7, false) != 0 || IsAmmoPileClass(classname))
        {
            continue;
        }

        L4D2WeaponId weaponId = L4D2_GetWeaponId(entity);
        if (GetSlotForWeaponId(weaponId) != wantedSlot
            || IsWeaponIdTransferBlocked(receiver, weaponId, now))
        {
            continue;
        }

        // Backpack / slot 3 automatic pickup is medkit-only.
        // Defibrillators and incendiary/explosive ammo packs are ignored.
        if (wantedSlot == view_as<int>(L4DWeaponSlot_FirstAid)
            && weaponId != L4D2WeaponId_FirstAidKit)
        {
            continue;
        }

        if (!IsAvailableMapPickup(entity, classname) || IsEntityInStartingSaferoom(entity))
        {
            continue;
        }

        if (weaponId == L4D2WeaponId_Melee && IsSpawnerClass(classname))
        {
            char meleeScript[64];
            GetMeleeScriptName(entity, meleeScript, sizeof(meleeScript));
            if (meleeScript[0] == '\0')
            {
                continue;
            }
        }

        // Slots without an item ranking keep their original first-match logic.
        if (highestPriority <= 0)
        {
            return entity;
        }

        int priority = GetMapPickupPriority(wantedSlot, weaponId);
        if (priority <= bestPriority)
        {
            continue;
        }

        bestEntity = entity;
        bestPriority = priority;

        if (priority == highestPriority)
        {
            break;
        }
    }

    return bestEntity;
}

int GetHighestMapPickupPriorityForSlot(int slot)
{
    if (slot == view_as<int>(L4DWeaponSlot_Grenade))
    {
        return 3;
    }

    if (slot == view_as<int>(L4DWeaponSlot_FirstAid))
    {
        return 1;
    }

    return 0;
}

int GetMapPickupPriority(int slot, L4D2WeaponId weaponId)
{
    if (slot == view_as<int>(L4DWeaponSlot_Grenade))
    {
        return GetThrowableSlotPriority(weaponId);
    }

    if (slot == view_as<int>(L4DWeaponSlot_FirstAid))
    {
        return GetFirstAidSlotPriority(weaponId);
    }

    return 0;
}

int GetThrowableSlotPriority(L4D2WeaponId weaponId)
{
    switch (weaponId)
    {
	
	    case L4D2WeaponId_Molotov:
        {
            return 3;
        }
	
        case L4D2WeaponId_Vomitjar:
        {
            return 2;
        }

        case L4D2WeaponId_PipeBomb:
        {
            return 1;
        }
    }

    return 0;
}

int GetFirstAidSlotPriority(L4D2WeaponId weaponId)
{
    return weaponId == L4D2WeaponId_FirstAidKit ? 1 : 0;
}

bool GiveMapPickupToBot(int bot, int entity)
{
    float now = GetGameTime();
    if (IsRespawnTransferBlocked(bot, now)
        || IsAfkBotTransferBlocked(bot, now)
        || !IsValidEntity(entity))
    {
        return false;
    }

    char classname[64];
    if (!GetEdictClassname(entity, classname, sizeof(classname)))
    {
        return false;
    }

    L4D2WeaponId weaponId = L4D2_GetWeaponId(entity);
    if (IsWeaponIdTransferBlocked(bot, weaponId, now))
    {
        return false;
    }

    int slot = GetSlotForWeaponId(weaponId);
    if (slot < 0 || GetPlayerWeaponSlot(bot, slot) != -1)
    {
        return false;
    }

    // Slot 3/backpack is medkit-only even at the final pickup stage.
    if (slot == view_as<int>(L4DWeaponSlot_FirstAid)
        && weaponId != L4D2WeaponId_FirstAidKit)
    {
        return false;
    }

    if (!IsSpawnerClass(classname))
    {
        if (HasEntProp(entity, Prop_Send, "m_hOwnerEntity")
            && GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity") != -1)
        {
            return false;
        }

        EquipPlayerWeapon(bot, entity);
        return GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity") == bot;
    }

    char weaponName[64];

    if (L4D2_GetWeaponNameByWeaponId(weaponId, weaponName, sizeof(weaponName)) == 0)
    {
        return false;
    }

    int weapon;
    if (weaponId == L4D2WeaponId_Melee)
    {
        char meleeScript[64];
        GetMeleeScriptName(entity, meleeScript, sizeof(meleeScript));
        weapon = CreateMeleeForClient(bot, meleeScript);
    }
    else
    {
        weapon = GivePlayerItem(bot, weaponName);
    }

    if (!IsUsableWeaponEntity(weapon))
    {
        return false;
    }

    ConsumeSpawner(entity);
    return true;
}

bool IsAvailableMapPickup(int entity, const char[] classname)
{
    if (IsSpawnerClass(classname))
    {
        if (HasEntProp(entity, Prop_Data, "m_itemCount"))
        {
            int count = GetEntProp(entity, Prop_Data, "m_itemCount");
            int flags = HasEntProp(entity, Prop_Data, "m_spawnflags")
                ? GetEntProp(entity, Prop_Data, "m_spawnflags")
                : 0;

            if ((flags & (1 << 3)) == 0 && count < 0)
            {
                return false;
            }
        }

        return true;
    }

    if (!HasEntProp(entity, Prop_Send, "m_hOwnerEntity"))
    {
        return false;
    }

    return GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity") == -1;
}

void ConsumeSpawner(int entity)
{
    if (!IsValidEntity(entity))
    {
        return;
    }

    int flags = HasEntProp(entity, Prop_Data, "m_spawnflags")
        ? GetEntProp(entity, Prop_Data, "m_spawnflags")
        : 0;

    if ((flags & (1 << 3)) != 0)
    {
        return;
    }

    if (HasEntProp(entity, Prop_Data, "m_itemCount"))
    {
        int count = GetEntProp(entity, Prop_Data, "m_itemCount");
        if (count > 1)
        {
            SetEntProp(entity, Prop_Data, "m_itemCount", count - 1);
            return;
        }
    }

    RemoveEntity(entity);
}

bool IsSpawnerClass(const char[] classname)
{
    if (StrEqual(classname, "weapon_spawn"))
    {
        return true;
    }

    int length = strlen(classname);
    return length > 6 && StrEqual(classname[length - 6], "_spawn");
}

bool IsAmmoPileClass(const char[] classname)
{
    return StrEqual(classname, "weapon_ammo_spawn") || StrEqual(classname, "weapon_ammo");
}

bool IsEntityInStartingSaferoom(int entity)
{
    float origin[3];
    if (!GetEntityOrigin(entity, origin))
    {
        return false;
    }

    // Protect every map pickup physically inside the first checkpoint. Unlike
    // the old ammo-pile radius heuristic, this cannot accidentally protect
    // mid-map pickups near an ammo pile or miss starter items placed farther
    // away from the saferoom ammo pile.
    return L4D_IsPositionInFirstCheckpoint(origin);
}

bool GetEntityOrigin(int entity, float origin[3])
{
    if (HasEntProp(entity, Prop_Send, "m_vecOrigin"))
    {
        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", origin);
        return true;
    }

    if (HasEntProp(entity, Prop_Data, "m_vecOrigin"))
    {
        GetEntPropVector(entity, Prop_Data, "m_vecOrigin", origin);
        return true;
    }

    return false;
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


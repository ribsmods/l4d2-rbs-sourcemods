/*
 * l4d2_rbs_rtransfer
 * Copyright (C) 2026 ribs
 *
 * Manual Hold-R transfer/exchange behavior split from l4d2_rbs_transfer.
 * Based in part on the transfer concepts from "Gear Transfer" by Silvers.
 * This program is free software: you can redistribute it and/or modify it
 * under the terms of the GNU General Public License as published by the
 * Free Software Foundation, either version 3 of the License, or any later version.
 */

#define PLUGIN_VERSION "1.0.7"

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>
#include <multicolors>

// Recompile-time settings. There are intentionally no ConVars.
float g_fReloadHoldTime = 0.5;
float g_fReloadDropHoldTime = 5.0;
float g_fReloadDropHintDelay = 1.0;
float g_fReloadDropMovementTolerance = 1.0;
float g_fChatAnnouncementCooldown = 15.0;
float g_fNativeTransferChatCooldown = 10.0;
float g_fActionCooldown = 1.0;
float g_fAfkBotTransferGrace = 300.0;
float g_fRespawnTransferDelay = 10.0;
float g_fTransferAimDistance = 3000.0;
float g_fTransferAimHull = 16.0;
float g_fBotManualHoldCheckInterval = 1.0;
float g_fBotManualHoldWindow = 30.0;
float g_fBotExchangeReturnRange = 750.0;

#define M60_TRANSFER_RESERVE_AMMO 500
#define GL_TRANSFER_RESERVE_AMMO 50
#define SOUND_RELOAD_DROP_COUNTDOWN "buttons/blip1.wav"
#define SOUND_MANUAL_TRANSFER_LITTLE "UI/LittleReward.wav"
#define SOUND_MANUAL_TRANSFER "UI/BigReward.wav"
#define BUZZER_SOUND "buttons/button10.wav"
#define L4D2_AWARD_GIVE_PILLS 68
#define L4D2_AWARD_GIVE_ADRENALINE 69
#define TRANSFER_SLOT_COUNT 5

enum TransferLanguage
{
    Language_English = 0,
    Language_Portuguese,
    Language_Spanish,
    Language_Count
};

enum TransferAnnouncement
{
    TransferAnnouncement_Give = 0,
    TransferAnnouncement_Exchange,
    TransferAnnouncement_Count
};

enum ReloadPressMode
{
    ReloadPress_None = 0,
    ReloadPress_Transfer,
    ReloadPress_Drop,
    ReloadPress_Normal
};

float g_fNextChatAnnouncement;
float g_fNextAction[MAXPLAYERS + 1];
ReloadPressMode g_eReloadPressMode[MAXPLAYERS + 1];
float g_fReloadStarted[MAXPLAYERS + 1];
bool g_bReloadHandled[MAXPLAYERS + 1];
int g_iReloadTarget[MAXPLAYERS + 1];
bool g_bReloadButtonDown[MAXPLAYERS + 1];

Handle g_hBotManualHoldTimer;
Handle g_hForwardBotSlotPolicyChanged;

int g_iBotManualHoldOwnerUserId[MAXPLAYERS + 1][TRANSFER_SLOT_COUNT];
float g_fBotManualHoldExpires[MAXPLAYERS + 1][TRANSFER_SLOT_COUNT];
int g_iBotManualHoldWeaponId[MAXPLAYERS + 1][TRANSFER_SLOT_COUNT];
bool g_bBotManualHoldReturnable[MAXPLAYERS + 1][TRANSFER_SLOT_COUNT];

bool g_bManualExchangePending[MAXPLAYERS + 1];
int g_iManualExchangeReceiverUserId[MAXPLAYERS + 1];
int g_iManualExchangeSlot[MAXPLAYERS + 1];
int g_iManualExchangeGiverWeaponRef[MAXPLAYERS + 1];
int g_iManualExchangeReceiverWeaponRef[MAXPLAYERS + 1];
int g_iManualExchangeAcceptGiverUserId[MAXPLAYERS + 1];
float g_fManualExchangeAcceptStarted[MAXPLAYERS + 1];

float g_fReloadDropStarted[MAXPLAYERS + 1];
bool g_bReloadDropTracking[MAXPLAYERS + 1];
bool g_bReloadDropHandled[MAXPLAYERS + 1];
int g_iReloadDropLastHintSecond[MAXPLAYERS + 1];
bool g_bReloadDropHintVisible[MAXPLAYERS + 1];

float g_fNextNativeTransferChat[MAXPLAYERS + 1];
bool g_bAwaitingRespawn[MAXPLAYERS + 1];
float g_fRespawnTransferBlockedUntil[MAXPLAYERS + 1];
float g_fAfkBotTransferBlockedUntil[MAXPLAYERS + 1];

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

char g_sHintReloadDrop[Language_Count][96] =
{
    "%d - Holding R will drop the item",
    "%d - Segurar R soltará o item",
    "%d - Mantener R soltará el objeto"
};

char g_sChatReloadTransferHelp[Language_Count][192] =
{
    "\x04[RBS TRANSFER]\x01 Hold R while aiming at a bot or player to give or exchange your held item.",
    "\x04[RBS TRANSFER]\x01 Segure R mirando para um bot ou jogador para entregar ou trocar o item em mãos.",
    "\x04[RBS TRANSFER]\x01 Mantén R mientras apuntas a un bot o jugador para entregar o intercambiar el objeto que tienes."
};

char g_sChatNativeTransferAlternative[Language_Count][192] =
{
    "\x04[RBS TRANSFER]\x01 You can also give other items by looking at a survivor and holding R.",
    "\x04[RBS TRANSFER]\x01 Você também pode entregar outros itens olhando para um sobrevivente e segurando R.",
    "\x04[RBS TRANSFER]\x01 También puedes entregar otros objetos mirando a un superviviente y manteniendo R."
};

char g_sChatExchangeOfferGiverItem[Language_Count][256] =
{
    "\x04[RBS TRANSFER]\x01 You're trying to exchange your \x05%s\x01 with %N's \x05%s\x01.",
    "\x04[RBS TRANSFER]\x01 Você está tentando trocar seu \x05%s\x01 com %N pelo \x05%s\x01 dessa pessoa.",
    "\x04[RBS TRANSFER]\x01 Estás intentando intercambiar tu \x05%s\x01 con %N por su \x05%s\x01."
};

char g_sChatExchangeOfferGiverHold[Language_Count][192] =
{
    "\x04[RBS TRANSFER]\x01 Keep holding R. %N also must hold R.",
    "\x04[RBS TRANSFER]\x01 Continue segurando R. %N também precisa segurar R.",
    "\x04[RBS TRANSFER]\x01 Sigue manteniendo R. %N también debe mantener R."
};

char g_sChatExchangeOfferReceiverItem[Language_Count][256] =
{
    "\x04[RBS TRANSFER]\x01 %N wants to exchange \x05%s\x01 for your \x05%s\x01.",
    "\x04[RBS TRANSFER]\x01 %N quer trocar \x05%s\x01 pelo seu \x05%s\x01.",
    "\x04[RBS TRANSFER]\x01 %N quiere intercambiar \x05%s\x01 por tu \x05%s\x01."
};

char g_sChatExchangeOfferReceiverHold[Language_Count][192] =
{
    "\x04[RBS TRANSFER]\x01 Hold R to accept. Fast press and release to reject.",
    "\x04[RBS TRANSFER]\x01 Segure R para aceitar. Pressione e solte rápido para rejeitar.",
    "\x04[RBS TRANSFER]\x01 Mantén R para aceptar. Pulsa y suelta rápido para rechazar."
};

char g_sChatExchangeRejectedGiver[Language_Count][192] =
{
    "\x04[RBS TRANSFER]\x01 %N rejected the exchange.",
    "\x04[RBS TRANSFER]\x01 %N rejeitou a troca.",
    "\x04[RBS TRANSFER]\x01 %N rechazó el intercambio."
};

char g_sChatExchangeRejectedReceiver[Language_Count][192] =
{
    "\x04[RBS TRANSFER]\x01 Exchange with %N cancelled.",
    "\x04[RBS TRANSFER]\x01 Troca com %N cancelada.",
    "\x04[RBS TRANSFER]\x01 Intercambio con %N cancelado."
};

char g_sTransferAnnouncement[TransferAnnouncement_Count][Language_Count][192] =
{
    {
        "{teamcolor}%N {default}gave \x05%s\x01 to {teamcolor}%N",
        "{teamcolor}%N {default}deu \x05%s\x01 para {teamcolor}%N",
        "{teamcolor}%N {default}le dio \x05%s\x01 a {teamcolor}%N"
    },
    {
        "{teamcolor}%N {default}exchanged \x05%s\x01 for \x05%s\x01 with {teamcolor}%N",
        "{teamcolor}%N {default}trocou \x05%s\x01 por \x05%s\x01 com {teamcolor}%N",
        "{teamcolor}%N {default}intercambió \x05%s\x01 por \x05%s\x01 con {teamcolor}%N"
    }
};

public Plugin myinfo =
{
    name = "l4d2_rbs_rtransfer",
    author = "ribs",
    description = "Manual Hold-R survivor item transfer, exchange and drop",
    version = PLUGIN_VERSION,
    url = ""
};



public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errMax, "l4d2_rbs_rtransfer only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    RegPluginLibrary("l4d2_rbs_rtransfer");

    // rtransfer owns all policy for manual bot handoffs. Optional automatic
    // inventory plugins only listen to this policy notification so they do not
    // take an item that rtransfer is temporarily holding for the manual player.
    g_hForwardBotSlotPolicyChanged = CreateGlobalForward(
        "RBSRTransfer_OnBotSlotPolicyChanged",
        ET_Ignore,
        Param_Cell,
        Param_Cell,
        Param_Cell,
        Param_Cell,
        Param_Cell
    );

    return APLRes_Success;
}



public void OnPluginStart()
{
    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerSpawn, EventHookMode_Post);
    HookEvent("survivor_rescued", Event_SurvivorRescued, EventHookMode_Post);
    HookEvent("player_bot_replace", Event_PlayerBotReplace, EventHookMode_Post);
    HookEvent("bot_player_replace", Event_BotPlayerReplace, EventHookMode_Post);
    HookEvent("award_earned", Event_AwardEarned, EventHookMode_Post);

    PrecacheSound(SOUND_RELOAD_DROP_COUNTDOWN, true);
    PrecacheSound(SOUND_MANUAL_TRANSFER_LITTLE, true);
    PrecacheSound(SOUND_MANUAL_TRANSFER, true);
    PrecacheSound(BUZZER_SOUND, true);
    ResetRoundState();

    g_hBotManualHoldTimer = CreateTimer(
        g_fBotManualHoldCheckInterval,
        Timer_BotManualHold,
        _,
        TIMER_REPEAT);
}



public void OnPluginEnd()
{
    ClearAllBotManualHolds();
    delete g_hBotManualHoldTimer;
    delete g_hForwardBotSlotPolicyChanged;
}



public void OnMapStart()
{
    PrecacheSound(SOUND_RELOAD_DROP_COUNTDOWN, true);
    PrecacheSound(SOUND_MANUAL_TRANSFER_LITTLE, true);
    PrecacheSound(SOUND_MANUAL_TRANSFER, true);
    PrecacheSound(BUZZER_SOUND, true);
    ResetRoundState();
}



public Action Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ResetRoundState();
    return Plugin_Continue;
}



public Action Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client >= 1 && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == 2)
    {
        CancelManualExchangeOffersInvolving(client);
        ClearBotManualHoldsForOwner(GetClientUserId(client));
        ClearBotManualHolds(client);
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

    CancelManualExchangeOffersInvolving(player);
    CancelManualExchangeOffersInvolving(bot);
    if (player >= 1 && player <= MaxClients)
    {
        ClearBotManualHoldsForOwner(GetClientUserId(player));
        ClearBotManualHolds(player);
    }
    ClearBotManualHolds(bot);
    TransferRespawnGuardState(player, bot);
    QueueAfkBotTransferGrace(player, bot);
    return Plugin_Continue;
}



public Action Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
    int bot = GetClientOfUserId(event.GetInt("bot"));
    int player = GetClientOfUserId(event.GetInt("player"));

    CancelManualExchangeOffersInvolving(bot);
    CancelManualExchangeOffersInvolving(player);
    if (player >= 1 && player <= MaxClients)
    {
        ClearBotManualHoldsForOwner(GetClientUserId(player));
        ClearBotManualHolds(player);
    }
    ClearBotManualHolds(bot);
    TransferRespawnGuardState(bot, player);
    ClearAfkBotTransferGrace(bot);
    ClearAfkBotTransferGrace(player);
    return Plugin_Continue;
}



public Action Event_AwardEarned(Event event, const char[] name, bool dontBroadcast)
{
    int awardId = event.GetInt("award");
    if (awardId != L4D2_AWARD_GIVE_PILLS
        && awardId != L4D2_AWARD_GIVE_ADRENALINE)
    {
        return Plugin_Continue;
    }

    int giver = GetClientOfUserId(event.GetInt("userid"));
    int recipient = event.GetInt("subjectentid");

    if (!IsActivePlayerSurvivor(giver)
        || !IsSurvivorClient(recipient)
        || giver == recipient)
    {
        return Plugin_Continue;
    }

    float now = GetGameTime();
    if (now < g_fNextNativeTransferChat[giver])
    {
        return Plugin_Continue;
    }

    g_fNextNativeTransferChat[giver] = now + g_fNativeTransferChatCooldown;

    TransferLanguage language = GetMoreTransferLanguage(giver);
    CPrintToChat(giver, "%s", g_sChatNativeTransferAlternative[language]);
    return Plugin_Continue;
}



public void OnClientDisconnect(int client)
{
    int userId = GetClientUserId(client);
    CancelManualExchangeOffersInvolving(client);
    ClearBotManualHoldsForOwner(userId);
    ClearBotManualHolds(client);
    ResetClientState(client);
}



void ResetRoundState()
{
    g_fNextChatAnnouncement = 0.0;
    ClearAllBotManualHolds();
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
    g_eReloadPressMode[client] = ReloadPress_None;
    g_fReloadStarted[client] = 0.0;
    g_bReloadHandled[client] = false;
    g_iReloadTarget[client] = 0;
    g_bReloadButtonDown[client] = false;

    g_bManualExchangePending[client] = false;
    g_iManualExchangeReceiverUserId[client] = 0;
    g_iManualExchangeSlot[client] = -1;
    g_iManualExchangeGiverWeaponRef[client] = INVALID_ENT_REFERENCE;
    g_iManualExchangeReceiverWeaponRef[client] = INVALID_ENT_REFERENCE;
    g_iManualExchangeAcceptGiverUserId[client] = 0;
    g_fManualExchangeAcceptStarted[client] = 0.0;

    g_fReloadDropStarted[client] = 0.0;
    g_bReloadDropTracking[client] = false;
    g_bReloadDropHandled[client] = false;
    g_iReloadDropLastHintSecond[client] = 0;
    g_bReloadDropHintVisible[client] = false;

    g_fNextNativeTransferChat[client] = 0.0;
    g_bAwaitingRespawn[client] = false;
    g_fRespawnTransferBlockedUntil[client] = 0.0;
    g_fAfkBotTransferBlockedUntil[client] = 0.0;
}



void StartRespawnTransferDelay(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_bAwaitingRespawn[client] = false;
    g_fRespawnTransferBlockedUntil[client] = GetGameTime() + g_fRespawnTransferDelay;
    ResetReloadState(client);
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

    g_bAwaitingRespawn[fromClient] = false;
    g_fRespawnTransferBlockedUntil[fromClient] = 0.0;
    ResetReloadState(fromClient);
    ResetReloadState(toClient);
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
    ResetReloadState(bot);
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



public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float velocity[3], float angles[3], int &weapon)
{
    if (client >= 1 && client <= MaxClients)
    {
        // Preserve the player's raw R state before this plugin suppresses the
        // button for a completed transfer or a pending consent exchange.
        g_bReloadButtonDown[client] = (buttons & IN_RELOAD) != 0;
    }

    if (!IsActivePlayerSurvivor(client))
    {
        ResetReloadState(client);
        return Plugin_Continue;
    }

    // Manual R actions are available immediately, including inside the starting
    // saferoom. Only automatic transfers and map grabs wait for saferoom exit.
    float now = GetGameTime();
    if (IsRespawnTransferBlocked(client, now))
    {
        ResetReloadState(client);
        return Plugin_Continue;
    }

    if ((buttons & IN_RELOAD) == 0)
    {
        // Once the receiver has started holding R on a pending exchange, an
        // early release is an explicit rejection. This prevents a proposal from
        // remaining armed when the receiver only tapped R to reload, transfer,
        // or perform some other normal action.
        RejectManualExchangeOnEarlyReceiverRelease(client, now);

        // The giver must keep holding R for the entire consent window. Releasing
        // it before completion cancels the live offer and both participants hear
        // the failure cue.
        if (g_bManualExchangePending[client])
        {
            CancelManualExchangeOffer(client, true);
        }

        ResetReloadState(client);
        return Plugin_Continue;
    }

    // A pending active-player exchange is accepted by holding R for the same
    // deliberate hold time used to create the offer. The receiver does not need
    // to aim at the giver; releasing R before the timer completes rejects it.
    if (TryAcceptManualExchangeOffer(client, now))
    {
        buttons &= ~IN_RELOAD;
        return Plugin_Changed;
    }

    // Select the R action only once, on the first command frame of this press.
    // A transfer target stays locked for the rest of the hold, so a moving
    // survivor does not have to remain under the giver's crosshair.
    if (g_eReloadPressMode[client] == ReloadPress_None)
    {
        int aimedTarget = FindTransferAimTarget(client);

        if (IsValidSurvivor(aimedTarget))
        {
            if (IsRespawnTransferBlocked(aimedTarget, now))
            {
                // Keep normal reload behavior for a temporarily protected target.
                g_eReloadPressMode[client] = ReloadPress_Normal;
            }
            else
            {
                g_eReloadPressMode[client] = ReloadPress_Transfer;
                g_iReloadTarget[client] = aimedTarget;
                g_fReloadStarted[client] = now;
                g_bReloadHandled[client] = false;
                ResetReloadDropState(client);
            }
        }
        else
        {
            g_eReloadPressMode[client] = ReloadPress_Drop;
            ResetManualExchangeState(client);
        }
    }

    if (g_eReloadPressMode[client] == ReloadPress_Drop)
    {
        // R was pressed without a survivor under the crosshair, so retain the
        // normal reload/drop path for this entire press. Looking at somebody
        // later during the same hold must not change the selected action.
        ResetManualExchangeState(client);
        UpdateReloadDropHold(client, velocity, now);
        ShowReloadDropCountdown(client, now);

        if (!g_bReloadDropHandled[client]
            && now >= g_fNextAction[client]
            && now - g_fReloadDropStarted[client] >= g_fReloadDropHoldTime
            && DropHeldItem(client))
        {
            g_bReloadDropHandled[client] = true;
            ClearReloadDropHint(client);

            // Prevent this command from also starting another reload after the
            // item has been dropped.
            buttons &= ~IN_RELOAD;
            return Plugin_Changed;
        }

        return Plugin_Continue;
    }

    if (g_eReloadPressMode[client] == ReloadPress_Normal)
    {
        // After accepting an exchange, suppress R until this press is released
        // so the same hold cannot also trigger a normal reload/drop action.
        if (g_bReloadHandled[client])
        {
            buttons &= ~IN_RELOAD;
            return Plugin_Changed;
        }

        // This press began on a survivor who cannot currently receive a manual
        // transfer. Do not turn it into a drop or retarget somebody else.
        return Plugin_Continue;
    }

    int target = g_iReloadTarget[client];

    // The captured target no longer has to remain under the crosshair, but it
    // must still be a valid living survivor when the hold completes.
    if (!IsValidSurvivor(target) || IsRespawnTransferBlocked(target, now))
    {
        ResetManualExchangeState(client);
        g_eReloadPressMode[client] = ReloadPress_Normal;
        return Plugin_Continue;
    }

    ResetReloadDropState(client);

    // Once an occupied-slot exchange has been proposed, the giver no longer
    // needs to keep looking at the receiver. Keeping R held is the consent lock;
    // releasing it resets this state and cancels the pending transaction.
    if (g_bManualExchangePending[client])
    {
        if (!IsManualExchangeOfferValid(client, target))
        {
            CancelManualExchangeOffer(client, true);
            g_eReloadPressMode[client] = ReloadPress_Normal;
            return Plugin_Continue;
        }

        buttons &= ~IN_RELOAD;
        return Plugin_Changed;
    }

    // A quick R tap must reach the game unchanged so normal reload works while
    // looking at a survivor. Only suppress reload after this hold has
    // successfully performed a transfer. If the exchange is not currently
    // possible, keep allowing the game's normal reload behavior.
    if (g_bReloadHandled[client])
    {
        buttons &= ~IN_RELOAD;
        return Plugin_Changed;
    }

    if (now - g_fReloadStarted[client] < g_fReloadHoldTime)
    {
        return Plugin_Continue;
    }

    if (now >= g_fNextAction[client]
        && now >= g_fNextAction[target])
    {
        if (ManualExchange(client, target))
        {
            PlayManualTransferSound();
            g_bReloadHandled[client] = true;
            buttons &= ~IN_RELOAD;
            return Plugin_Changed;
        }

        // ManualExchange creates a consent offer instead of forcing an occupied
        // slot swap between two active players.
        if (g_bManualExchangePending[client])
        {
            buttons &= ~IN_RELOAD;
            return Plugin_Changed;
        }
    }

    return Plugin_Continue;
}



void PlayManualTransferSound()
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsSurvivorClient(recipient)
            || IsFakeClient(recipient)
            || !IsPlayerAlive(recipient))
        {
            continue;
        }

        EmitSoundToClient(
            recipient,
            SOUND_MANUAL_TRANSFER,
            SOUND_FROM_PLAYER,
            SNDCHAN_AUTO,
            SNDLEVEL_NORMAL,
            SND_NOFLAGS,
            SNDVOL_NORMAL,
            SNDPITCH_NORMAL);
    }
}



void ResetReloadState(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_eReloadPressMode[client] = ReloadPress_None;
    ResetManualExchangeState(client);
    ResetManualExchangeAcceptance(client);
    ResetReloadDropState(client);
}



void ResetManualExchangeState(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    CancelManualExchangeOffer(client);
    g_fReloadStarted[client] = 0.0;
    g_bReloadHandled[client] = false;
    g_iReloadTarget[client] = 0;
}



void ResetReloadDropState(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    ClearReloadDropHint(client);
    g_fReloadDropStarted[client] = 0.0;
    g_bReloadDropTracking[client] = false;
    g_bReloadDropHandled[client] = false;
    g_iReloadDropLastHintSecond[client] = 0;
}



void UpdateReloadDropHold(int client, const float velocity[3], float now)
{
    if (!g_bReloadDropTracking[client])
    {
        g_bReloadDropTracking[client] = true;
        g_fReloadDropStarted[client] = now;
    }

    if (IsReloadDropMovement(velocity))
    {
        // The five-second drop hold only advances while the player is physically
        // stationary. Mouse/view movement is intentionally ignored.
        g_fReloadDropStarted[client] = now;
        g_iReloadDropLastHintSecond[client] = 0;
        ClearReloadDropHint(client);
    }
}



bool IsReloadDropMovement(const float velocity[3])
{
    return FloatAbs(velocity[0]) > g_fReloadDropMovementTolerance
        || FloatAbs(velocity[1]) > g_fReloadDropMovementTolerance
        || FloatAbs(velocity[2]) > g_fReloadDropMovementTolerance;
}



void ShowReloadDropCountdown(int client, float now)
{
    if (!g_bReloadDropTracking[client]
        || g_bReloadDropHandled[client]
        || IsFakeClient(client))
    {
        return;
    }

    float stationaryTime = now - g_fReloadDropStarted[client];
    if (stationaryTime < g_fReloadDropHintDelay)
    {
        return;
    }

    int seconds = RoundToCeil(g_fReloadDropHoldTime - stationaryTime);
    int maximumSeconds = RoundToCeil(g_fReloadDropHoldTime);

    if (seconds < 1 || seconds > maximumSeconds
        || g_iReloadDropLastHintSecond[client] == seconds)
    {
        return;
    }

    g_iReloadDropLastHintSecond[client] = seconds;
    g_bReloadDropHintVisible[client] = true;

    TransferLanguage language = GetMoreTransferLanguage(client);
    PrintHintText(client, g_sHintReloadDrop[language], seconds);
    EmitSoundToClient(
        client,
        SOUND_RELOAD_DROP_COUNTDOWN,
        SOUND_FROM_PLAYER,
        SNDCHAN_STATIC,
        SNDLEVEL_NORMAL,
        SND_NOFLAGS,
        SNDVOL_NORMAL,
        SNDPITCH_NORMAL,
        -1,
        NULL_VECTOR,
        NULL_VECTOR,
        true,
        0.0
    );
}



void ClearReloadDropHint(int client)
{
    if (client < 1 || client > MaxClients
        || !g_bReloadDropHintVisible[client])
    {
        return;
    }

    // Stop tracking the countdown hint and let the game's existing hint panel
    // expire naturally instead of sending an empty HintText message.
    g_bReloadDropHintVisible[client] = false;
}



TransferLanguage GetMoreTransferLanguage(int client)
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



bool DropHeldItem(int client)
{
    int activeWeapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
    int slot = FindWeaponSlot(client, activeWeapon);

    if (slot < view_as<int>(L4DWeaponSlot_Primary)
        || slot > view_as<int>(L4DWeaponSlot_Pills)
        || !IsUsableWeaponEntity(activeWeapon))
    {
        return false;
    }

    SDKHooks_DropWeapon(client, activeWeapon);

    // A manual drop is not a "used the exchanged item" action. If this slot
    // had a returnable bot exchange waiting, cancel it instead of giving the
    // reserved item back after the slot becomes empty.
    ClearBotManualHoldsForOwnerSlot(GetClientUserId(client), slot);

    SetActionCooldown(client);
    return true;
}



bool ManualExchange(int giver, int receiver)
{
    int activeWeapon = GetEntPropEnt(giver, Prop_Send, "m_hActiveWeapon");
    int slot = FindWeaponSlot(giver, activeWeapon);

    if (slot < view_as<int>(L4DWeaponSlot_Primary)
        || slot > view_as<int>(L4DWeaponSlot_Pills))
    {
        return false;
    }

    float now = GetGameTime();
    bool protectedReceiver = IsManualTransferProtectedReceiver(receiver, now);
    bool transferred = false;
    bool swapped = false;

    int receiverWeapon = GetPlayerWeaponSlot(receiver, slot);
    int giverWeapon = GetPlayerWeaponSlot(giver, slot);
    int giverWeaponId = IsUsableWeaponEntity(giverWeapon)
        ? view_as<int>(L4D2_GetWeaponId(giverWeapon))
        : 0;

    char giverItem[64];
    char receiverItem[64];
    GetTransferItemName(giverWeapon, giverItem, sizeof(giverItem));
    GetTransferItemName(receiverWeapon, receiverItem, sizeof(receiverItem));

    if (!IsUsableWeaponEntity(receiverWeapon))
    {
        // Empty matching slots may always receive a manual transfer, including
        // active players and AFK-linked bots still inside their grace period.
        transferred = TransferSlot(giver, receiver, slot);
    }
    else if (!IsFakeClient(receiver))
    {
        // Never force an occupied-slot swap onto another active player. The
        // giver proposes the exact slot/items and keeps the offer alive by
        // continuing to hold R. The receiver accepts by holding R anywhere.
        StartManualExchangeOffer(
            giver,
            receiver,
            slot,
            giverWeapon,
            receiverWeapon,
            giverItem,
            receiverItem);
        return false;
    }
    else if (!protectedReceiver)
    {
        // Pure bots, and AFK-linked bots after their five-minute grace expires,
        // may be manually swapped in any matching inventory slot.
        transferred = SwapSlots(giver, receiver, slot);
        swapped = transferred;
    }
    else if (slot == view_as<int>(L4DWeaponSlot_Secondary)
        && IsPistolWeapon(receiverWeapon))
    {
        // Newly-AFK protected bots retain the established pistol/dual-pistol
        // secondary exception. Active humans require mutual R consent.
        transferred = SwapSlots(giver, receiver, slot);
        swapped = transferred;
    }

    if (transferred && !IsFakeClient(giver))
    {
        VocalizeGiveItem(giver);

        // Moving the item away manually is not consumption. Retire any older
        // returnable exchange tied to this player's same inventory slot.
        ClearBotManualHoldsForOwnerSlot(GetClientUserId(giver), slot);

        if (IsFakeClient(receiver))
        {
            bool returnable = swapped
                && IsReservableConsumableWeaponId(view_as<L4D2WeaponId>(giverWeaponId));

            // rtransfer owns this hold. For every deliberate human -> bot
            // handoff, btransfer is told not to immediately undo the action for
            // the same player. For consumable swaps, the bot's received item is
            // exclusively reserved so rtransfer can return it after the player
            // consumes the item received from the bot.
            StartBotManualHold(
                receiver,
                giver,
                slot,
                giverWeaponId,
                returnable);
        }

        BroadcastManualTransfer(giver, receiver, swapped, giverItem, receiverItem);
    }

    return transferred;
}



void StartManualExchangeOffer(
    int giver,
    int receiver,
    int slot,
    int giverWeapon,
    int receiverWeapon,
    const char[] giverItem,
    const char[] receiverItem)
{
    if (!IsActivePlayerSurvivor(giver)
        || !IsActivePlayerSurvivor(receiver)
        || giver == receiver
        || slot < view_as<int>(L4DWeaponSlot_Primary)
        || slot > view_as<int>(L4DWeaponSlot_Pills)
        || !IsUsableWeaponEntity(giverWeapon)
        || !IsUsableWeaponEntity(receiverWeapon))
    {
        return;
    }

    // A player may participate in only one pending exchange at a time. This
    // prevents ambiguous R acceptance when multiple players propose together.
    CancelManualExchangeOffersInvolving(giver);
    CancelManualExchangeOffersInvolving(receiver);

    g_bManualExchangePending[giver] = true;
    g_iManualExchangeReceiverUserId[giver] = GetClientUserId(receiver);
    g_iManualExchangeSlot[giver] = slot;
    g_iManualExchangeGiverWeaponRef[giver] = EntIndexToEntRef(giverWeapon);
    g_iManualExchangeReceiverWeaponRef[giver] = EntIndexToEntRef(receiverWeapon);

    TransferLanguage giverLanguage = GetMoreTransferLanguage(giver);
    TransferLanguage receiverLanguage = GetMoreTransferLanguage(receiver);

    CPrintToChat(
        giver,
        g_sChatExchangeOfferGiverItem[giverLanguage],
        giverItem,
        receiver,
        receiverItem);
    CPrintToChat(
        giver,
        g_sChatExchangeOfferGiverHold[giverLanguage],
        receiver);

    CPrintToChat(
        receiver,
        g_sChatExchangeOfferReceiverItem[receiverLanguage],
        giver,
        giverItem,
        receiverItem);
    CPrintToChat(
        receiver,
        g_sChatExchangeOfferReceiverHold[receiverLanguage]);

    // Audio consent cues: the giver hears the short blip confirming that an
    // exchange request was opened, while the receiver gets a distinct little
    // reward cue drawing attention to the incoming request.
    PlayExchangeParticipantSound(giver, SOUND_RELOAD_DROP_COUNTDOWN);
    PlayExchangeParticipantSound(receiver, SOUND_MANUAL_TRANSFER_LITTLE);
}



bool TryAcceptManualExchangeOffer(int receiver, float now)
{
    if (!IsActivePlayerSurvivor(receiver))
    {
        ResetManualExchangeAcceptance(receiver);
        return false;
    }

    int giver = FindManualExchangeOfferGiver(receiver);
    if (giver == 0)
    {
        ResetManualExchangeAcceptance(receiver);
        return false;
    }

    if (!IsManualExchangeOfferValid(giver, receiver))
    {
        CancelManualExchangeOffer(giver, true);
        ResetManualExchangeAcceptance(receiver);
        return false;
    }

    int giverUserId = GetClientUserId(giver);
    if (giverUserId <= 0)
    {
        CancelManualExchangeOffer(giver, true);
        ResetManualExchangeAcceptance(receiver);
        return false;
    }

    // The first R frame begins the receiver's consent timer. Keeping R held
    // consumes the button so a reload cannot occur while an offer is pending.
    // Releasing R before the hold completes rejects and cancels the entire
    // pending exchange rather than leaving an armed proposal behind.
    if (g_iManualExchangeAcceptGiverUserId[receiver] != giverUserId)
    {
        g_iManualExchangeAcceptGiverUserId[receiver] = giverUserId;
        g_fManualExchangeAcceptStarted[receiver] = now;
        return true;
    }

    if (now - g_fManualExchangeAcceptStarted[receiver] < g_fReloadHoldTime)
    {
        return true;
    }

    if (now < g_fNextAction[giver]
        || now < g_fNextAction[receiver]
        || IsRespawnTransferBlocked(giver, now)
        || IsRespawnTransferBlocked(receiver, now))
    {
        return true;
    }

    int slot = g_iManualExchangeSlot[giver];
    int giverWeapon = EntRefToEntIndex(g_iManualExchangeGiverWeaponRef[giver]);
    int receiverWeapon = EntRefToEntIndex(g_iManualExchangeReceiverWeaponRef[giver]);

    char giverItem[64];
    char receiverItem[64];
    GetTransferItemName(giverWeapon, giverItem, sizeof(giverItem));
    GetTransferItemName(receiverWeapon, receiverItem, sizeof(receiverItem));

    if (!SwapSlots(giver, receiver, slot))
    {
        CancelManualExchangeOffer(giver, true);
        ResetManualExchangeAcceptance(receiver);
        return true;
    }

    // Both players deliberately moved the contents of this slot, so neither
    // should receive a previously reserved bot item merely because of that
    // manual exchange.
    ClearBotManualHoldsForOwnerSlot(GetClientUserId(giver), slot);
    ClearBotManualHoldsForOwnerSlot(GetClientUserId(receiver), slot);

    CancelManualExchangeOffer(giver, false);
    ResetManualExchangeAcceptance(receiver);

    // Mark both sides handled for their current R presses. The giver keeps the
    // original locked target; the receiver uses Normal mode only as a latch so
    // holding R after acceptance cannot also reload/drop something.
    g_bReloadHandled[giver] = true;
    g_eReloadPressMode[receiver] = ReloadPress_Normal;
    g_fReloadStarted[receiver] = now;
    g_bReloadHandled[receiver] = true;
    g_iReloadTarget[receiver] = 0;
    ResetReloadDropState(receiver);

    BroadcastManualTransfer(giver, receiver, true, giverItem, receiverItem);
    PlayManualTransferSound();
    return true;
}



void RejectManualExchangeOnEarlyReceiverRelease(int receiver, float now)
{
    if (receiver < 1 || receiver > MaxClients
        || g_iManualExchangeAcceptGiverUserId[receiver] <= 0
        || g_fManualExchangeAcceptStarted[receiver] <= 0.0
        || now - g_fManualExchangeAcceptStarted[receiver] >= g_fReloadHoldTime)
    {
        return;
    }

    int giver = GetClientOfUserId(g_iManualExchangeAcceptGiverUserId[receiver]);
    if (giver < 1 || giver > MaxClients
        || !g_bManualExchangePending[giver]
        || g_iManualExchangeReceiverUserId[giver] != GetClientUserId(receiver))
    {
        ResetManualExchangeAcceptance(receiver);
        return;
    }

    if (IsClientInGame(giver) && !IsFakeClient(giver))
    {
        TransferLanguage giverLanguage = GetMoreTransferLanguage(giver);
        CPrintToChat(giver, g_sChatExchangeRejectedGiver[giverLanguage], receiver);
    }

    if (IsClientInGame(receiver) && !IsFakeClient(receiver))
    {
        TransferLanguage receiverLanguage = GetMoreTransferLanguage(receiver);
        CPrintToChat(receiver, g_sChatExchangeRejectedReceiver[receiverLanguage], giver);
    }

    CancelManualExchangeOffer(giver, true);
    ResetManualExchangeAcceptance(receiver);
}



void ResetManualExchangeAcceptance(int receiver)
{
    if (receiver < 1 || receiver > MaxClients)
    {
        return;
    }

    g_iManualExchangeAcceptGiverUserId[receiver] = 0;
    g_fManualExchangeAcceptStarted[receiver] = 0.0;
}



int FindManualExchangeOfferGiver(int receiver)
{
    int receiverUserId = GetClientUserId(receiver);
    if (receiverUserId <= 0)
    {
        return 0;
    }

    for (int giver = 1; giver <= MaxClients; giver++)
    {
        if (g_bManualExchangePending[giver]
            && g_iManualExchangeReceiverUserId[giver] == receiverUserId)
        {
            return giver;
        }
    }

    return 0;
}



bool IsManualExchangeOfferValid(int giver, int receiver)
{
    if (giver < 1 || giver > MaxClients
        || receiver < 1 || receiver > MaxClients
        || !g_bManualExchangePending[giver]
        || !IsActivePlayerSurvivor(giver)
        || !IsActivePlayerSurvivor(receiver)
        || g_iManualExchangeReceiverUserId[giver] != GetClientUserId(receiver)
        || g_eReloadPressMode[giver] != ReloadPress_Transfer
        || g_iReloadTarget[giver] != receiver
        || !g_bReloadButtonDown[giver])
    {
        return false;
    }

    int slot = g_iManualExchangeSlot[giver];
    if (slot < view_as<int>(L4DWeaponSlot_Primary)
        || slot > view_as<int>(L4DWeaponSlot_Pills))
    {
        return false;
    }

    int giverWeapon = EntRefToEntIndex(g_iManualExchangeGiverWeaponRef[giver]);
    int receiverWeapon = EntRefToEntIndex(g_iManualExchangeReceiverWeaponRef[giver]);

    if (!IsUsableWeaponEntity(giverWeapon)
        || !IsUsableWeaponEntity(receiverWeapon)
        || GetPlayerWeaponSlot(giver, slot) != giverWeapon
        || GetPlayerWeaponSlot(receiver, slot) != receiverWeapon
        || GetEntPropEnt(giver, Prop_Send, "m_hActiveWeapon") != giverWeapon)
    {
        return false;
    }

    return true;
}



void CancelManualExchangeOffer(int giver, bool playFailureSound = false)
{
    if (giver < 1 || giver > MaxClients)
    {
        return;
    }

    bool hadPendingOffer = g_bManualExchangePending[giver];
    int receiverUserId = g_iManualExchangeReceiverUserId[giver];
    int receiver = receiverUserId > 0 ? GetClientOfUserId(receiverUserId) : 0;
    int giverUserId = IsClientConnected(giver) ? GetClientUserId(giver) : 0;

    if (playFailureSound && hadPendingOffer)
    {
        PlayExchangeFailureSound(giver, receiver);
    }

    if (receiver >= 1 && receiver <= MaxClients
        && giverUserId > 0
        && g_iManualExchangeAcceptGiverUserId[receiver] == giverUserId)
    {
        ResetManualExchangeAcceptance(receiver);
    }

    g_bManualExchangePending[giver] = false;
    g_iManualExchangeReceiverUserId[giver] = 0;
    g_iManualExchangeSlot[giver] = -1;
    g_iManualExchangeGiverWeaponRef[giver] = INVALID_ENT_REFERENCE;
    g_iManualExchangeReceiverWeaponRef[giver] = INVALID_ENT_REFERENCE;
}



void PlayExchangeParticipantSound(int client, const char[] sound)
{
    if (client < 1 || client > MaxClients
        || !IsClientInGame(client)
        || IsFakeClient(client))
    {
        return;
    }

    EmitSoundToClient(
        client,
        sound,
        SOUND_FROM_PLAYER,
        SNDCHAN_AUTO,
        SNDLEVEL_NORMAL,
        SND_NOFLAGS,
        SNDVOL_NORMAL,
        SNDPITCH_NORMAL);
}



void PlayExchangeFailureSound(int giver, int receiver)
{
    PlayExchangeParticipantSound(giver, BUZZER_SOUND);

    if (receiver != giver)
    {
        PlayExchangeParticipantSound(receiver, BUZZER_SOUND);
    }
}



void CancelManualExchangeOffersInvolving(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    int clientUserId = IsClientConnected(client) ? GetClientUserId(client) : 0;

    for (int giver = 1; giver <= MaxClients; giver++)
    {
        if (!g_bManualExchangePending[giver])
        {
            continue;
        }

        if (giver == client
            || (clientUserId > 0
                && g_iManualExchangeReceiverUserId[giver] == clientUserId))
        {
            CancelManualExchangeOffer(giver, true);
        }
    }
}



void BroadcastManualTransfer(
    int giver,
    int receiver,
    bool exchanged,
    const char[] giverItem,
    const char[] receiverItem)
{
    // Only active human givers use the public transfer announcement path.
    // Keep the explicit guard so bot-origin actions cannot announce here.
    if (!IsSurvivorClient(giver) || IsFakeClient(giver) || !IsSurvivorClient(receiver))
    {
        return;
    }

    float now = GetGameTime();
    if (now < g_fNextChatAnnouncement)
    {
        return;
    }

    // Treat the transfer result and Hold R reminder as one global announcement.
    // Successful transfers during this window still happen normally, but print
    // nothing and do not extend the current cooldown.
    g_fNextChatAnnouncement = now + g_fChatAnnouncementCooldown;

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsClientInGame(recipient) || IsFakeClient(recipient))
        {
            continue;
        }

        TransferLanguage language = GetMoreTransferLanguage(recipient);

        if (exchanged)
        {
            CPrintToChatEx(
                recipient,
                giver,
                g_sTransferAnnouncement[TransferAnnouncement_Exchange][language],
                giver,
                giverItem,
                receiverItem,
                receiver);
        }
        else
        {
            CPrintToChatEx(
                recipient,
                giver,
                g_sTransferAnnouncement[TransferAnnouncement_Give][language],
                giver,
                giverItem,
                receiver);
        }

        CPrintToChat(recipient, "%s", g_sChatReloadTransferHelp[language]);
    }
}



void GetTransferItemName(int weapon, char[] itemName, int maxLength)
{
    strcopy(itemName, maxLength, "item");

    if (!IsUsableWeaponEntity(weapon))
    {
        return;
    }

    char classname[64];
    if (!GetEdictClassname(weapon, classname, sizeof(classname)))
    {
        return;
    }

    if (StrEqual(classname, "weapon_melee", false))
    {
        GetMeleeScriptName(weapon, itemName, maxLength);
        if (itemName[0] == '\0')
        {
            strcopy(itemName, maxLength, "melee weapon");
            return;
        }

        ReplaceString(itemName, maxLength, "_", " ", false);
        return;
    }

    if (StrEqual(classname, "weapon_pistol", false)
        && HasEntProp(weapon, Prop_Send, "m_isDualWielding")
        && GetEntProp(weapon, Prop_Send, "m_isDualWielding") != 0)
    {
        strcopy(itemName, maxLength, "dual pistols");
        return;
    }

    if (StrEqual(classname, "weapon_pistol", false)) strcopy(itemName, maxLength, "pistol");
    else if (StrEqual(classname, "weapon_pistol_magnum", false)) strcopy(itemName, maxLength, "Magnum");
    else if (StrEqual(classname, "weapon_chainsaw", false)) strcopy(itemName, maxLength, "chainsaw");
    else if (StrEqual(classname, "weapon_smg", false)) strcopy(itemName, maxLength, "SMG");
    else if (StrEqual(classname, "weapon_smg_silenced", false)) strcopy(itemName, maxLength, "silenced SMG");
    else if (StrEqual(classname, "weapon_smg_mp5", false)) strcopy(itemName, maxLength, "MP5");
    else if (StrEqual(classname, "weapon_pumpshotgun", false)) strcopy(itemName, maxLength, "pump shotgun");
    else if (StrEqual(classname, "weapon_shotgun_chrome", false)) strcopy(itemName, maxLength, "chrome shotgun");
    else if (StrEqual(classname, "weapon_rifle", false)) strcopy(itemName, maxLength, "assault rifle");
    else if (StrEqual(classname, "weapon_rifle_ak47", false)) strcopy(itemName, maxLength, "AK-47");
    else if (StrEqual(classname, "weapon_rifle_desert", false)) strcopy(itemName, maxLength, "combat rifle");
    else if (StrEqual(classname, "weapon_rifle_sg552", false)) strcopy(itemName, maxLength, "SG 552");
    else if (StrEqual(classname, "weapon_autoshotgun", false)) strcopy(itemName, maxLength, "automatic shotgun");
    else if (StrEqual(classname, "weapon_shotgun_spas", false)) strcopy(itemName, maxLength, "SPAS shotgun");
    else if (StrEqual(classname, "weapon_hunting_rifle", false)) strcopy(itemName, maxLength, "hunting rifle");
    else if (StrEqual(classname, "weapon_sniper_military", false)) strcopy(itemName, maxLength, "military sniper");
    else if (StrEqual(classname, "weapon_sniper_scout", false)) strcopy(itemName, maxLength, "Scout rifle");
    else if (StrEqual(classname, "weapon_sniper_awp", false)) strcopy(itemName, maxLength, "AWP");
    else if (StrEqual(classname, "weapon_rifle_m60", false)) strcopy(itemName, maxLength, "M60");
    else if (StrEqual(classname, "weapon_grenade_launcher", false)) strcopy(itemName, maxLength, "grenade launcher");
    else if (StrEqual(classname, "weapon_molotov", false)) strcopy(itemName, maxLength, "Molotov");
    else if (StrEqual(classname, "weapon_pipe_bomb", false)) strcopy(itemName, maxLength, "pipe bomb");
    else if (StrEqual(classname, "weapon_vomitjar", false)) strcopy(itemName, maxLength, "bile jar");
    else if (StrEqual(classname, "weapon_first_aid_kit", false)) strcopy(itemName, maxLength, "first aid kit");
    else if (StrEqual(classname, "weapon_defibrillator", false)) strcopy(itemName, maxLength, "defibrillator");
    else if (StrEqual(classname, "weapon_upgradepack_incendiary", false)) strcopy(itemName, maxLength, "incendiary ammo");
    else if (StrEqual(classname, "weapon_upgradepack_explosive", false)) strcopy(itemName, maxLength, "explosive ammo");
    else if (StrEqual(classname, "weapon_pain_pills", false)) strcopy(itemName, maxLength, "pain pills");
    else if (StrEqual(classname, "weapon_adrenaline", false)) strcopy(itemName, maxLength, "adrenaline");
    else
    {
        strcopy(itemName, maxLength, classname);
        ReplaceString(itemName, maxLength, "weapon_", "", false);
        ReplaceString(itemName, maxLength, "_", " ", false);
    }
}



bool IsManualTransferProtectedReceiver(int client, float now)
{
    if (!IsFakeClient(client))
    {
        return true;
    }

    // For the first five minutes after going AFK, the linked bot gets the same
    // occupied-slot protection as its active human controller.
    return IsAfkBotTransferBlocked(client, now);
}




public Action Timer_BotManualHold(Handle timer)
{
    RunBotManualHolds();
    return Plugin_Continue;
}



void RunBotManualHolds()
{
    float now = GetGameTime();

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        for (int slot = 0; slot < TRANSFER_SLOT_COUNT; slot++)
        {
            if (g_fBotManualHoldExpires[bot][slot] <= 0.0)
            {
                continue;
            }

            int owner = GetBotManualHoldOwner(bot, slot, now);
            if (owner == 0)
            {
                continue;
            }

            // Re-announce the policy while it is alive. This makes a btransfer
            // reload during the 30-second window self-heal on the next tick.
            NotifyBotSlotPolicyChanged(
                bot,
                slot,
                g_iBotManualHoldOwnerUserId[bot][slot],
                g_bBotManualHoldReturnable[bot][slot],
                true);

            if (!g_bBotManualHoldReturnable[bot][slot]
                || !IsActivePlayerSurvivor(owner)
                || g_fNextAction[bot] > now
                || g_fNextAction[owner] > now
                || IsRespawnTransferBlocked(bot, now)
                || IsRespawnTransferBlocked(owner, now)
                || IsAfkBotTransferBlocked(bot, now)
                || GetPlayerWeaponSlot(owner, slot) != -1
                || !AreClientsWithinRange(bot, owner, g_fBotExchangeReturnRange))
            {
                continue;
            }

            // The player manually swapped this exact consumable into the bot
            // and has since emptied the matching slot by using the item they
            // received. Return the reserved item directly from rtransfer; the
            // automatic bot plugin's normal use cooldown is intentionally not
            // involved in this pro-strategy exception.
            if (TransferSlot(bot, owner, slot))
            {
                ClearBotManualHold(bot, slot);
            }
        }
    }
}



void StartBotManualHold(
    int bot,
    int owner,
    int slot,
    int expectedWeaponId,
    bool returnable)
{
    if (!IsSurvivorClient(bot)
        || !IsFakeClient(bot)
        || !IsSurvivorClient(owner)
        || IsFakeClient(owner)
        || slot < 0
        || slot >= TRANSFER_SLOT_COUNT
        || expectedWeaponId <= 0)
    {
        return;
    }

    int weapon = GetPlayerWeaponSlot(bot, slot);
    if (!IsUsableWeaponEntity(weapon)
        || view_as<int>(L4D2_GetWeaponId(weapon)) != expectedWeaponId)
    {
        ClearBotManualHold(bot, slot);
        return;
    }

    if (returnable
        && !IsReservableConsumableWeaponId(view_as<L4D2WeaponId>(expectedWeaponId)))
    {
        returnable = false;
    }

    g_iBotManualHoldOwnerUserId[bot][slot] = GetClientUserId(owner);
    g_fBotManualHoldExpires[bot][slot] = GetGameTime() + g_fBotManualHoldWindow;
    g_iBotManualHoldWeaponId[bot][slot] = expectedWeaponId;
    g_bBotManualHoldReturnable[bot][slot] = returnable;

    NotifyBotSlotPolicyChanged(
        bot,
        slot,
        g_iBotManualHoldOwnerUserId[bot][slot],
        returnable,
        true);
}



int GetBotManualHoldOwner(int bot, int slot, float now)
{
    if (bot < 1 || bot > MaxClients
        || slot < 0 || slot >= TRANSFER_SLOT_COUNT
        || g_iBotManualHoldOwnerUserId[bot][slot] <= 0
        || g_fBotManualHoldExpires[bot][slot] <= 0.0)
    {
        return 0;
    }

    if (g_fBotManualHoldExpires[bot][slot] <= now
        || !IsSurvivorClient(bot)
        || !IsFakeClient(bot))
    {
        ClearBotManualHold(bot, slot);
        return 0;
    }

    int weapon = GetPlayerWeaponSlot(bot, slot);
    if (!IsUsableWeaponEntity(weapon)
        || view_as<int>(L4D2_GetWeaponId(weapon)) != g_iBotManualHoldWeaponId[bot][slot])
    {
        ClearBotManualHold(bot, slot);
        return 0;
    }

    int owner = GetClientOfUserId(g_iBotManualHoldOwnerUserId[bot][slot]);
    if (!IsSurvivorClient(owner) || IsFakeClient(owner))
    {
        ClearBotManualHold(bot, slot);
        return 0;
    }

    return owner;
}



void ClearBotManualHold(int bot, int slot)
{
    if (bot < 1 || bot > MaxClients || slot < 0 || slot >= TRANSFER_SLOT_COUNT)
    {
        return;
    }

    bool wasActive = g_fBotManualHoldExpires[bot][slot] > 0.0;
    int ownerUserId = g_iBotManualHoldOwnerUserId[bot][slot];

    g_iBotManualHoldOwnerUserId[bot][slot] = 0;
    g_fBotManualHoldExpires[bot][slot] = 0.0;
    g_iBotManualHoldWeaponId[bot][slot] = 0;
    g_bBotManualHoldReturnable[bot][slot] = false;

    if (wasActive)
    {
        NotifyBotSlotPolicyChanged(bot, slot, ownerUserId, false, false);
    }
}



void ClearBotManualHolds(int bot)
{
    if (bot < 1 || bot > MaxClients)
    {
        return;
    }

    for (int slot = 0; slot < TRANSFER_SLOT_COUNT; slot++)
    {
        ClearBotManualHold(bot, slot);
    }
}



void ClearAllBotManualHolds()
{
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        ClearBotManualHolds(bot);
    }
}



void ClearBotManualHoldsForOwner(int ownerUserId)
{
    if (ownerUserId <= 0)
    {
        return;
    }

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        for (int slot = 0; slot < TRANSFER_SLOT_COUNT; slot++)
        {
            if (g_iBotManualHoldOwnerUserId[bot][slot] == ownerUserId)
            {
                ClearBotManualHold(bot, slot);
            }
        }
    }
}



void ClearBotManualHoldsForOwnerSlot(int ownerUserId, int ownerSlot)
{
    if (ownerUserId <= 0
        || ownerSlot < 0
        || ownerSlot >= TRANSFER_SLOT_COUNT)
    {
        return;
    }

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (g_iBotManualHoldOwnerUserId[bot][ownerSlot] == ownerUserId)
        {
            ClearBotManualHold(bot, ownerSlot);
        }
    }
}



bool IsReservableConsumableWeaponId(L4D2WeaponId weaponId)
{
    switch (weaponId)
    {
        case L4D2WeaponId_Molotov,
             L4D2WeaponId_PipeBomb,
             L4D2WeaponId_Vomitjar,
             L4D2WeaponId_Defibrillator,
             L4D2WeaponId_IncendiaryAmmo,
             L4D2WeaponId_FragAmmo,
             L4D2WeaponId_PainPills,
             L4D2WeaponId_Adrenaline:
        {
            return true;
        }
    }

    return false;
}



bool AreClientsWithinRange(int firstClient, int secondClient, float maxDistance)
{
    if (!IsSurvivorClient(firstClient) || !IsSurvivorClient(secondClient))
    {
        return false;
    }

    float firstOrigin[3];
    float secondOrigin[3];
    GetClientAbsOrigin(firstClient, firstOrigin);
    GetClientAbsOrigin(secondClient, secondOrigin);

    return GetVectorDistance(firstOrigin, secondOrigin, true) <= maxDistance * maxDistance;
}



void NotifyBotSlotPolicyChanged(
    int bot,
    int slot,
    int ownerUserId,
    bool exclusive,
    bool active)
{
    if (g_hForwardBotSlotPolicyChanged == null)
    {
        return;
    }

    Call_StartForward(g_hForwardBotSlotPolicyChanged);
    Call_PushCell(bot);
    Call_PushCell(slot);
    Call_PushCell(ownerUserId);
    Call_PushCell(exclusive);
    Call_PushCell(active);
    Call_Finish();
}



bool TransferSlot(int giver, int receiver, int slot)
{
    float now = GetGameTime();
    if (IsRespawnTransferBlocked(giver, now)
        || IsRespawnTransferBlocked(receiver, now))
    {
        return false;
    }

    if (GetPlayerWeaponSlot(receiver, slot) != -1)
    {
        return false;
    }

    int weapon = GetPlayerWeaponSlot(giver, slot);
    if (!IsUsableWeaponEntity(weapon))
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

    int newWeapon = CreateWeaponFromState(receiver, state, createFreshPrimaryCopy);
    if (newWeapon == -1)
    {
        int restoredWeapon = CreateWeaponFromState(giver, state);
        if (slot == view_as<int>(L4DWeaponSlot_Primary)
            && state.hasReserveAmmo
            && IsUsableWeaponEntity(restoredWeapon))
        {
            RestoreTransferredPrimaryReserveAmmoNextFrame(giver, restoredWeapon, state.reserveAmmo);
        }
        return false;
    }

    if (slot == view_as<int>(L4DWeaponSlot_Primary))
    {
        // Any successful manual primary handoff is an ammo reward. Whether the
        // weapon came from a bot or a human, the receiver gets a full clip and
        // full reserve after the transfer completes.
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
        || IsRespawnTransferBlocked(secondClient, now))
    {
        return false;
    }

    int firstWeapon = GetPlayerWeaponSlot(firstClient, slot);
    int secondWeapon = GetPlayerWeaponSlot(secondClient, slot);

    if (!IsUsableWeaponEntity(firstWeapon)
        || !IsUsableWeaponEntity(secondWeapon))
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

        int restoredFirst = CreateWeaponFromState(firstClient, firstState);
        int restoredSecond = CreateWeaponFromState(secondClient, secondState);

        if (slot == view_as<int>(L4DWeaponSlot_Primary))
        {
            if (firstState.hasReserveAmmo && IsUsableWeaponEntity(restoredFirst))
            {
                RestoreTransferredPrimaryReserveAmmoNextFrame(firstClient, restoredFirst, firstState.reserveAmmo);
            }

            if (secondState.hasReserveAmmo && IsUsableWeaponEntity(restoredSecond))
            {
                RestoreTransferredPrimaryReserveAmmoNextFrame(secondClient, restoredSecond, secondState.reserveAmmo);
            }
        }
        return false;
    }

    if (slot == view_as<int>(L4DWeaponSlot_Primary))
    {
        // A completed primary-for-primary exchange fully stocks both newly
        // received weapons, regardless of whether either participant is human
        // or a bot. Failed exchanges still restore the original ammo exactly.
        FillFullTransferredPrimaryAmmo(firstClient, newFirst);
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



void RestoreTransferredPrimaryReserveAmmoNextFrame(int client, int weapon, int reserveAmmo)
{
    if (!IsSurvivorClient(client)
        || !IsPlayerAlive(client)
        || !IsUsableWeaponEntity(weapon)
        || reserveAmmo < 0)
    {
        return;
    }

    DataPack pack = new DataPack();
    CreateDataTimer(
        0.0,
        Timer_RestoreTransferredPrimaryReserveAmmo,
        pack,
        TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE);
    pack.WriteCell(GetClientUserId(client));
    pack.WriteCell(EntIndexToEntRef(weapon));
    pack.WriteCell(reserveAmmo);
}



public Action Timer_RestoreTransferredPrimaryReserveAmmo(Handle timer, DataPack pack)
{
    pack.Reset();

    int client = GetClientOfUserId(pack.ReadCell());
    int weapon = EntRefToEntIndex(pack.ReadCell());
    int reserveAmmo = pack.ReadCell();

    if (!IsSurvivorClient(client)
        || !IsPlayerAlive(client)
        || !IsUsableWeaponEntity(weapon)
        || GetPlayerWeaponSlot(client, view_as<int>(L4DWeaponSlot_Primary)) != weapon)
    {
        return Plugin_Stop;
    }

    L4D_SetReserveAmmo(client, weapon, reserveAmmo);
    return Plugin_Stop;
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
    // transferred primary is fully stocked. This respects server-side ammo changes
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



int FindWeaponSlot(int client, int weapon)
{
    if (!IsUsableWeaponEntity(weapon))
    {
        return -1;
    }

    for (int slot = view_as<int>(L4DWeaponSlot_Primary); slot <= view_as<int>(L4DWeaponSlot_Pills); slot++)
    {
        if (GetPlayerWeaponSlot(client, slot) == weapon)
        {
            return slot;
        }
    }

    return -1;
}



int FindTransferAimTarget(int client)
{
    // Preserve exact crosshair targeting first.
    int target = GetClientAimTarget(client, true);
    if (target != client && IsValidSurvivor(target))
    {
        return target;
    }

    // Fall back to a widened look trace. This mirrors the forgiving targeting
    // used by rbs_vocalize, with a larger hull that covers more of a Survivor's
    // body while still respecting normal world collision and line of sight.
    float eyePosition[3];
    float eyeAngles[3];
    float lookDirection[3];
    float endPosition[3];

    GetClientEyePosition(client, eyePosition);
    GetClientEyeAngles(client, eyeAngles);
    GetAngleVectors(eyeAngles, lookDirection, NULL_VECTOR, NULL_VECTOR);

    endPosition[0] = eyePosition[0] + lookDirection[0] * g_fTransferAimDistance;
    endPosition[1] = eyePosition[1] + lookDirection[1] * g_fTransferAimDistance;
    endPosition[2] = eyePosition[2] + lookDirection[2] * g_fTransferAimDistance;

    float mins[3];
    float maxs[3];
    mins[0] = -g_fTransferAimHull;
    mins[1] = -g_fTransferAimHull;
    mins[2] = -g_fTransferAimHull;
    maxs[0] = g_fTransferAimHull;
    maxs[1] = g_fTransferAimHull;
    maxs[2] = g_fTransferAimHull;

    Handle trace = TR_TraceHullFilterEx(
        eyePosition,
        endPosition,
        mins,
        maxs,
        MASK_SHOT,
        TraceFilter_TransferAim,
        client
    );

    target = -1;
    if (TR_DidHit(trace))
    {
        int hitEntity = TR_GetEntityIndex(trace);
        if (hitEntity != client && IsValidSurvivor(hitEntity))
        {
            target = hitEntity;
        }
    }

    delete trace;
    return target;
}



bool TraceFilter_TransferAim(int entity, int contentsMask, any viewer)
{
    return entity != viewer;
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


void VocalizeGiveItem(int client)
{
    if (client < 1
        || client > MaxClients
        || !IsClientInGame(client)
        || !IsPlayerAlive(client))
    {
        return;
    }

    FakeClientCommand(client, "vocalize PlayerAlertGiveItem");
}


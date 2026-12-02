/**
 * l4d2_rbs_respawn
 * Version 1.0.24
 * Author: ribs
 *
 * 1.0.24
 * - Add 10 seconds of post-respawn damage immunity, matching Vocalize's
 *   teleport protection against human Survivor bullet and melee damage.
 * - Apply the protection to the respawned Survivor (human or bot), without
 *   blocking infected damage or other damage types.
 *
 * 1.0.23
 * - Move the respawn countdown hints into l4d2_rbs_respawn.phrases.txt.
 * - Support all 12 RBS languages through SourceMod client translations.
 * - Preserve singular/plural hints, countdown sound and respawn behavior.
 *
 * 1.0.22
 * - Add l4d2_rbs_respawn_always_on (default 1) in the generated plugin CFG.
 * - With the override off, read afterhours_respawn directly from RBS TAB;
 *   missing or unavailable preferences disable respawn for that Survivor.
 * - Check eligibility on death, countdown, identity timer, watchdog and
 *   immediately before respawn. Never revive an unrelated bot in TAB mode.
 * - Do not strip weapons on unmanaged deaths. Preserve restoration of
 *   weapons already captured by a managed death, even if eligibility ends.
 * - Preserve existing game-mode restrictions, wipe protection and timings.
 *
 * 1.0.21
 * - Added a global 60-second respawn watchdog (2x the normal 30-second delay).
 * - Each watchdog pass flags every currently dead Survivor. On the following
 *   watchdog pass, any previously flagged Survivor who is still dead gets a
 *   forced respawn attempt, while newly dead Survivors are flagged.
 * - Watchdog flags transfer through bot/player replacement handoffs and are
 *   cleared when the Survivor is alive, rescued, respawned, or the round ends.
 *
 * 1.0.20
 * - Restored primary weapons now receive full reserve ammo by writing the
 *   Survivor's reserve pool directly, matching rtransfer's reliable method.
 * - Uses the live server ammo-limit ConVars for normal primary weapon families
 *   and the same M60/grenade-launcher reserve handling as rtransfer.
 *
 * 1.0.19
 * - Replaces the nearby ground trace search with a five-second cache of each
 *   standing Survivor's last grounded position.
 * - Stops updating that cache while the Survivor is incapacitated or hanging
 *   from a ledge, then respawns teammates at the target's cached safe position.
 * - Preserves cached positions through bot/player replacement and only falls
 *   back onto the target when no grounded sample exists yet.
 *
 * 1.0.18
 * - Keeps the safe grounded position search around the selected target.
 * - Falls back to dropping onto the target when no safe nearby ground is found
 *   instead of leaving the respawn pending for another retry.
 *
 * 1.0.17
 * - Searches multiple rings around the selected respawn target for a safe
 *   grounded spawn position.
 * - Validates nearby floor height, slope, drop distance, and the full Survivor
 *   hull before teleporting.
 * - Retries later instead of falling back to the target's exact position when
 *   no safe nearby ground is available.
 *
 * 1.0.15
 * - Reduced the respawn countdown from 60 seconds to 30 seconds.
 * - At the respawn deadline, prioritizes the linked dead Survivor bot and
 *   falls back to any dead Survivor bot if the replacement handoff was lost.
 * - Captures an alive bot's current loadout during bot_player_replace and
 *   restores those weapons to the human after takeover.
 *
 * 1.0.14
 * - Split the visible countdown from the actual respawn trigger.
 * - Added an independent survivor-identity timer that survives AFK and
 *   disconnect replacement handoffs.
 * - Preserves pending respawn state before a dead player moves to Spectator.
 *
 * 1.0.13
 * - Renamed the plugin to l4d2_rbs_respawn.
 * - Removed all respawn chat messages.
 * - Preserved the one-second center hint countdown and countdown sound.
 *
 * 1.0.12
 * - Plays the next-area countdown sound for the dead human client whenever
 *   the one-second respawn hint updates.
 *
 * 1.0.11
 * - Preserves a dead human survivor's remaining respawn countdown when the
 *   player disconnects and leaves a dead survivor bot behind.
 * - Transfers the countdown through player_bot_replace even when the human
 *   userid no longer resolves to an active client.
 * - Adds a short fallback scan for the matching dead replacement bot.
 *
 * 1.0.10
 * - Rebased weapon restoration on the known-working 1.0.8 implementation.
 * - Restored guns receive full magazines.
 * - Primary reserve ammo is filled after a short delayed validation, avoiding
 *   interference with the initial GivePlayerItem sequence.
 *
 * 1.0.8
 * - Timer respawns now return survivors with 50 permanent health.
 *
 * 1.0.7
 * - Changed the chat countdown to print every 5 seconds.
 * - The hint countdown continues updating every second.
 *
 * 1.0.6
 * - Simplified chat countdown text to avoid repeating the Respawn tag.
 *
 * 1.0.5
 * - Removed the temporary info_survivor_rescue respawn method.
 * - Timer respawns use L4D_RespawnPlayer directly again.
 * - Tracks the exact survivor_death_model when it is created and removes it
 *   after timer respawn, with delayed cleanup retries.
 * - Prints the large death warning once, then only the countdown each second.
 *
 * 1.0.3
 * - Tracks survivor corpse entities through dead_survivor_visible.
 * - Removes the tracked corpse immediately after a timer respawn.
 *
 * 1.0.2
 * - Prioritizes respawn targets: standing human, incapacitated human,
 *   standing bot, then incapacitated bot.
 * - Stops all pending countdowns when no survivor is alive.
 *
 * 1.0.1
 * - Prints the respawn countdown in chat every second.
 * - Tracks and restores the survivor's standing primary weapon.
 * - Removes the primary weapon before death so it is not dropped.
 * - Restores both saved weapon slots after respawn or rescue.
 *
 * 1.0.0
 * - Initial release.
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>
#include <l4d2_rbs_tab>

#define PLUGIN_VERSION "1.0.24"
#define AFTERHOURS_RESPAWN_PREFERENCE_KEY "afterhours_respawn"

#define TEAM_SURVIVOR 2
#define SOUND_COUNTDOWN "buttons/blip1.wav"
#define PRIMARY_WEAPON_SLOT 0
#define SECONDARY_WEAPON_SLOT 1

#define RESPAWN_DELAY 30
#define GLOBAL_RESPAWN_WATCHDOG_INTERVAL 35.0
#define RESPAWN_HEALTH 50
#define SURVIVOR_TRACK_INTERVAL 5.0
#define COUNTDOWN_INTERVAL 1.0
#define WEAPON_RESTORE_DELAY 1.0
#define AMMO_RESTORE_DELAY 0.2
#define M60_RESTORE_RESERVE_AMMO 500
#define GL_RESTORE_RESERVE_AMMO 50
#define DISCONNECT_TRANSFER_INTERVAL 0.2
#define DISCONNECT_TRANSFER_TIMEOUT 5.0

#define RESPAWN_TELEPORT_DAMAGE_IMMUNITY 10.0
#define RESPAWN_DAMAGE_SLASH_FLAG (1 << 2)
#define RESPAWN_DAMAGE_BUCKSHOT_FLAG (1 << 29)
#define RESPAWN_DAMAGE_CLUB_FLAG (1 << 7)

#define WEAPON_CLASS_LENGTH 64
#define MELEE_SCRIPT_LENGTH 64

#define MAX_SURVIVOR_CHARACTERS 8

public Plugin myinfo =
{
    name = "l4d2_rbs_respawn",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

bool g_bModeAllowed;
ConVar g_hRespawnAlwaysOn;

bool g_bRespawnPending[MAXPLAYERS + 1];
bool g_bGlobalDeadFlag[MAXPLAYERS + 1];
float g_fRespawnAt[MAXPLAYERS + 1];
int g_iLastDisplayedSecond[MAXPLAYERS + 1];
int g_iRespawnTimerToken[MAXPLAYERS + 1];

int g_iNextRespawnTimerToken = 1;
int g_iActiveCharacterRespawnToken[MAX_SURVIVOR_CHARACTERS];

char g_sLastPrimaryClass[MAXPLAYERS + 1][WEAPON_CLASS_LENGTH];
char g_sLastSecondaryClass[MAXPLAYERS + 1][WEAPON_CLASS_LENGTH];
char g_sLastMeleeScript[MAXPLAYERS + 1][MELEE_SCRIPT_LENGTH];
bool g_bLastSecondaryDual[MAXPLAYERS + 1];

char g_sDeathPrimaryClass[MAXPLAYERS + 1][WEAPON_CLASS_LENGTH];
char g_sDeathSecondaryClass[MAXPLAYERS + 1][WEAPON_CLASS_LENGTH];
char g_sDeathMeleeScript[MAXPLAYERS + 1][MELEE_SCRIPT_LENGTH];
bool g_bDeathSecondaryDual[MAXPLAYERS + 1];
bool g_bWeaponRestoreQueued[MAXPLAYERS + 1];
int g_iTrackedPrimaryRef[MAXPLAYERS + 1];
int g_iTrackedCorpseRef[MAXPLAYERS + 1];
int g_iDeathModelIndex[MAXPLAYERS + 1];
float g_fDeathOrigin[MAXPLAYERS + 1][3];
bool g_bHasDeathOrigin[MAXPLAYERS + 1];
bool g_bWeaponHooksInstalled[MAXPLAYERS + 1];
float g_fRespawnDamageImmunityUntil[MAXPLAYERS + 1];

float g_fLastSafePosition[MAXPLAYERS + 1][3];
bool g_bHasLastSafePosition[MAXPLAYERS + 1];

// A dead human can disconnect or go AFK before player_bot_replace resolves
// the handoff. Preserve that client's visible countdown and loadout state until
// the replacement bot becomes available.
bool g_bDisconnectedStatePending[MAXPLAYERS + 1];
bool g_bDisconnectedGlobalDeadFlag[MAXPLAYERS + 1];
int g_iDisconnectedUserId[MAXPLAYERS + 1];
float g_fDisconnectedExpireAt[MAXPLAYERS + 1];
float g_fDisconnectedRespawnAt[MAXPLAYERS + 1];
int g_iDisconnectedLastDisplayedSecond[MAXPLAYERS + 1];
int g_iDisconnectedRespawnTimerToken[MAXPLAYERS + 1];
int g_iDisconnectedSurvivorCharacter[MAXPLAYERS + 1];
int g_iDisconnectedModelIndex[MAXPLAYERS + 1];

char g_sDisconnectedLastPrimaryClass[MAXPLAYERS + 1][WEAPON_CLASS_LENGTH];
char g_sDisconnectedLastSecondaryClass[MAXPLAYERS + 1][WEAPON_CLASS_LENGTH];
char g_sDisconnectedLastMeleeScript[MAXPLAYERS + 1][MELEE_SCRIPT_LENGTH];
bool g_bDisconnectedLastSecondaryDual[MAXPLAYERS + 1];

char g_sDisconnectedDeathPrimaryClass[MAXPLAYERS + 1][WEAPON_CLASS_LENGTH];
char g_sDisconnectedDeathSecondaryClass[MAXPLAYERS + 1][WEAPON_CLASS_LENGTH];
char g_sDisconnectedDeathMeleeScript[MAXPLAYERS + 1][MELEE_SCRIPT_LENGTH];
bool g_bDisconnectedDeathSecondaryDual[MAXPLAYERS + 1];
int g_iDisconnectedTrackedCorpseRef[MAXPLAYERS + 1];
int g_iDisconnectedDeathModelIndex[MAXPLAYERS + 1];
float g_fDisconnectedDeathOrigin[MAXPLAYERS + 1][3];
bool g_bDisconnectedHasDeathOrigin[MAXPLAYERS + 1];

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errorMax)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errorMax, "This plugin only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    MarkNativeAsOptional("RBS_TAB_GetPreference");
    return APLRes_Success;
}

public void OnPluginStart()
{
    LoadTranslations("l4d2_rbs_respawn.phrases");

    g_hRespawnAlwaysOn = CreateConVar(
        "l4d2_rbs_respawn_always_on",
        "1",
        "1 = respawn all Survivors; 0 = require the TAB afterhours_respawn preference.",
        FCVAR_NONE, true, 0.0, true, 1.0
    );
    AutoExecConfig(true, "l4d2_rbs_respawn");

    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Pre);
    HookEvent("player_spawn", Event_PlayerSpawn, EventHookMode_Post);
    HookEvent("survivor_rescued", Event_SurvivorRescued, EventHookMode_Post);
    HookEvent("dead_survivor_visible", Event_DeadSurvivorVisible, EventHookMode_Post);
    HookEvent("player_team", Event_PlayerTeam, EventHookMode_Post);
    HookEvent("player_disconnect", Event_PlayerDisconnect, EventHookMode_Pre);
    HookEvent("player_bot_replace", Event_PlayerBotReplace, EventHookMode_Post);
    HookEvent("bot_player_replace", Event_BotPlayerReplace, EventHookMode_Post);

    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);
    HookEvent("map_transition", Event_RoundEnd, EventHookMode_PostNoCopy);
    HookEvent("mission_lost", Event_RoundEnd, EventHookMode_PostNoCopy);
    HookEvent("finale_vehicle_leaving", Event_RoundEnd, EventHookMode_PostNoCopy);

    CreateTimer(SURVIVOR_TRACK_INTERVAL, Timer_TrackSurvivors, _, TIMER_REPEAT);
    CreateTimer(COUNTDOWN_INTERVAL, Timer_Countdowns, _, TIMER_REPEAT);
    CreateTimer(GLOBAL_RESPAWN_WATCHDOG_INTERVAL, Timer_GlobalRespawnWatchdog, _, TIMER_REPEAT);

    PrecacheSound(SOUND_COUNTDOWN, true);
    RefreshModeState();
    ResetAllClients();

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client))
        {
            continue;
        }

        HookClientWeaponEvents(client);

        if (IsStandingSurvivor(client))
        {
            TrackWeapons(client);
            TrackSafePosition(client);
        }
    }
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (!StrEqual(classname, "survivor_death_model", false))
    {
        return;
    }

    RequestFrame(Frame_AssignDeathModel, EntIndexToEntRef(entity));
}

public void Frame_AssignDeathModel(any reference)
{
    int entity = EntRefToEntIndex(reference);
    if (entity == INVALID_ENT_REFERENCE || !IsValidEntity(entity))
    {
        return;
    }

    int modelIndex = 0;
    if (HasEntProp(entity, Prop_Send, "m_nModelIndex"))
    {
        modelIndex = GetEntProp(entity, Prop_Send, "m_nModelIndex");
    }

    float corpseOrigin[3];
    GetEntPropVector(entity, Prop_Send, "m_vecOrigin", corpseOrigin);

    int bestClient;
    float bestDistance = 999999999.0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsSurvivorClient(client)
            || IsPlayerAlive(client)
            || !g_bHasDeathOrigin[client]
            || (modelIndex > 0
                && g_iDeathModelIndex[client] > 0
                && modelIndex != g_iDeathModelIndex[client]))
        {
            continue;
        }

        float distance = GetVectorDistance(
            corpseOrigin,
            g_fDeathOrigin[client],
            true
        );

        if (distance < bestDistance)
        {
            bestDistance = distance;
            bestClient = client;
        }
    }

    if (bestClient != 0)
    {
        g_iTrackedCorpseRef[bestClient] = reference;
    }
}

public void OnClientPutInServer(int client)
{
    HookClientWeaponEvents(client);
}

public void OnMapStart()
{
    PrecacheSound(SOUND_COUNTDOWN, true);
    RefreshModeState();
    ResetAllClients();
}

public void OnMapEnd()
{
    g_bModeAllowed = false;
    ResetAllClients();
}

public void OnConfigsExecuted()
{
    RefreshModeState();
}

public void L4D_OnGameModeChange(int gamemode)
{
    RefreshModeState();
}

void HookClientWeaponEvents(int client)
{
    if (client < 1 || client > MaxClients || g_bWeaponHooksInstalled[client])
    {
        return;
    }

    SDKHook(client, SDKHook_WeaponEquipPost, OnWeaponEquipPost);
    SDKHook(client, SDKHook_WeaponDropPost, OnWeaponDropPost);
    SDKHook(client, SDKHook_OnTakeDamage, OnRespawnTakeDamage);
    g_bWeaponHooksInstalled[client] = true;
}

public void OnWeaponEquipPost(int client, int weapon)
{
    if (!IsStandingSurvivor(client)
        || weapon <= MaxClients
        || !IsValidEntity(weapon))
    {
        return;
    }

    if (GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT) == weapon)
    {
        g_iTrackedPrimaryRef[client] = EntIndexToEntRef(weapon);
    }
}

public void OnWeaponDropPost(int client, int weapon)
{
    if (client < 1 || client > MaxClients
        || !IsClientInGame(client)
        || GetClientTeam(client) != TEAM_SURVIVOR
        || weapon <= MaxClients
        || !IsValidEntity(weapon)
        || EntIndexToEntRef(weapon) != g_iTrackedPrimaryRef[client])
    {
        return;
    }

    g_iTrackedPrimaryRef[client] = INVALID_ENT_REFERENCE;

    // Check on the next frame, after the engine has finalized whether this was
    // a normal living-player drop or the automatic primary drop caused by death.
    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteCell(EntIndexToEntRef(weapon));

    CreateTimer(
        0.0,
        Timer_CheckDroppedPrimary,
        pack,
        TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE
    );
}

public Action Timer_CheckDroppedPrimary(Handle timer, DataPack pack)
{
    pack.Reset();

    int client = GetClientOfUserId(pack.ReadCell());
    int weapon = EntRefToEntIndex(pack.ReadCell());

    if (client < 1 || client > MaxClients
        || !IsClientInGame(client)
        || GetClientTeam(client) != TEAM_SURVIVOR
        || weapon == INVALID_ENT_REFERENCE
        || !IsValidEntity(weapon))
    {
        return Plugin_Stop;
    }

    // Only a death processed by Event_PlayerDeath may remove its dropped gun.
    // A preference change after capture must not leave a duplicate on the ground.
    if (g_bModeAllowed && g_bHasDeathOrigin[client]
        && (!IsPlayerAlive(client) || GetClientHealth(client) <= 0))
    {
        RemoveEntity(weapon);
    }

    return Plugin_Stop;
}

public void OnClientDisconnect(int client)
{
    // Backup path for disconnects that do not deliver player_team with the
    // disconnect flag before this callback.
    PreserveDisconnectedRespawn(client);

    g_bWeaponHooksInstalled[client] = false;
    ResetClient(client, true);
}

void RefreshModeState()
{
    bool wasAllowed = g_bModeAllowed;
    g_bModeAllowed = IsAllowedGameMode();

    if (wasAllowed && !g_bModeAllowed)
    {
        ResetAllRespawns();
    }
}

// TAB owns membership, preference persistence and the After Hours window.
// The global override does not depend on TAB being installed or loaded.
bool IsRespawnEnabled(int client)
{
    if (!g_bModeAllowed || !IsSurvivorClient(client))
    {
        return false;
    }

    if (g_hRespawnAlwaysOn.BoolValue)
    {
        return true;
    }

    if (GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference") != FeatureStatus_Available)
    {
        return false;
    }

    char value[8];
    return RBS_TAB_GetPreference(client, AFTERHOURS_RESPAWN_PREFERENCE_KEY, value, sizeof(value))
        && StrEqual(value, "1");
}

// Cancel a pending revive, not the loadout of a previously managed death.
// A normal rescue must still restore weapons that this plugin already removed.
void CancelIneligibleRespawn(int client)
{
    ClearIndependentRespawnToken(GetSurvivorCharacterIndex(client), g_iRespawnTimerToken[client]);
    ResetRespawnState(client);
    g_bGlobalDeadFlag[client] = false;
}

bool IsAllowedGameMode()
{
    if (L4D_IsVersusMode() || L4D2_IsScavengeMode())
    {
        return false;
    }

    int modeType = L4D_GetGameModeType();

    // Reject any mode reported as Versus or Scavenge, including mutations
    // and hybrid variants such as Survival Versus.
    if ((modeType & 2) != 0 || (modeType & 8) != 0)
    {
        return false;
    }

    return true;
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    RefreshModeState();
    ResetAllClients();
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    ResetAllRespawns();
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    if (!g_bModeAllowed)
    {
        return;
    }

    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsSurvivorClient(client))
    {
        return;
    }

    if (!IsRespawnEnabled(client))
    {
        CancelIneligibleRespawn(client);
        ClearDeathWeapons(client);
        g_iTrackedCorpseRef[client] = INVALID_ENT_REFERENCE;
        g_iDeathModelIndex[client] = 0;
        g_bHasDeathOrigin[client] = false;
        return;
    }

    // Remove any corpse left over from an earlier death before tracking the
    // new death model for this survivor.
    RemoveTrackedCorpse(client);
    g_iTrackedCorpseRef[client] = INVALID_ENT_REFERENCE;

    g_iDeathModelIndex[client] = HasEntProp(client, Prop_Send, "m_nModelIndex")
        ? GetEntProp(client, Prop_Send, "m_nModelIndex")
        : 0;
    GetClientAbsOrigin(client, g_fDeathOrigin[client]);
    g_bHasDeathOrigin[client] = true;

    SnapshotDeathWeapons(client);

    // Remove the exact primary while it is still attached when possible. If
    // the engine has already detached it, OnWeaponDropPost removes the tracked
    // entity instead. Both paths prevent a duplicate gun on the ground.
    RemoveWeaponInSlot(client, PRIMARY_WEAPON_SLOT);

    // When this death leaves the survivor team completely wiped, the round is
    // over. Cancel every pending countdown instead of continuing to print
    // respawn messages during the end-of-round sequence.
    if (!HasAnyLivingSurvivor(client))
    {
        ResetAllRespawns();
        return;
    }

    g_bRespawnPending[client] = true;
    g_fRespawnAt[client] = GetGameTime() + float(RESPAWN_DELAY);
    g_iLastDisplayedSecond[client] = -1;

    StartIndependentRespawnTimer(client);
    ShowCountdown(client, RESPAWN_DELAY);
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client < 1 || client > MaxClients || !IsClientInGame(client))
    {
        return;
    }

    // A spawn may come from this plugin, a rescue closet, or another plugin.
    // In every case, cancel the countdown and restore the frozen death loadout.
    if (GetClientTeam(client) == TEAM_SURVIVOR && IsPlayerAlive(client))
    {
        CancelIndependentRespawn(client);
        ResetRespawnState(client);
        g_bGlobalDeadFlag[client] = false;
        QueueDeathWeaponRestore(client);

        // player_spawn can fire before another plugin finishes placing the
        // Survivor. Sample on the next frame so the stored point reflects the
        // final grounded spawn location.
        RequestFrame(Frame_TrackSafePosition, GetClientUserId(client));
    }
}

public void Event_SurvivorRescued(Event event, const char[] name, bool dontBroadcast)
{
    if (!g_bModeAllowed)
    {
        return;
    }

    int client = GetClientOfUserId(event.GetInt("victim"));
    if (!IsSurvivorClient(client))
    {
        return;
    }

    CancelIndependentRespawn(client);
    ResetRespawnState(client);
    g_bGlobalDeadFlag[client] = false;
    QueueDeathWeaponRestore(client);
}

public void Event_DeadSurvivorVisible(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("deadplayer"));
    int corpse = event.GetInt("subject");

    if (!IsSurvivorClient(client)
        || corpse <= MaxClients
        || !IsValidEntity(corpse))
    {
        return;
    }

    g_iTrackedCorpseRef[client] = EntIndexToEntRef(corpse);

    // If the survivor has already been respawned or rescued, remove the stale
    // body immediately, matching the behavior of established respawn plugins.
    if (IsPlayerAlive(client) && (IsRespawnEnabled(client) || g_bHasDeathOrigin[client]))
    {
        AcceptEntityInput(corpse, "Kill");
        g_iTrackedCorpseRef[client] = INVALID_ENT_REFERENCE;
    }
}

public void Event_PlayerDisconnect(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client >= 1 && client <= MaxClients)
    {
        PreserveDisconnectedRespawn(client);
    }
}

public void Event_PlayerTeam(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    int oldTeam = event.GetInt("oldteam");
    int newTeam = event.GetInt("team");
    if (newTeam != TEAM_SURVIVOR)
    {
        // Going AFK and disconnecting both move the human away from the
        // Survivor team before player_bot_replace can attach the state to the
        // replacement bot. Preserve every pending dead-human respawn first.
        if (oldTeam == TEAM_SURVIVOR
            && !IsFakeClient(client)
            && !IsPlayerAlive(client)
            && g_bRespawnPending[client])
        {
            PreserveDisconnectedRespawn(client);
        }

        ResetRespawnState(client);
    }
}

public void Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
    int playerUserId = event.GetInt("player");
    int player = GetClientOfUserId(playerUserId);
    int bot = GetClientOfUserId(event.GetInt("bot"));

    if (player >= 1 && player <= MaxClients && IsClientInGame(player))
    {
        // player_team may already have cleared the spectator's client slot.
        // Prefer the preserved handoff state in that case.
        if (!g_bRespawnPending[player]
            && TransferDisconnectedStateByUserId(playerUserId, bot))
        {
            return;
        }

        TransferClientState(player, bot);
        return;
    }

    // When the player has already disconnected, GetClientOfUserId(player)
    // returns 0. Use the preserved state keyed by the event's original userid.
    TransferDisconnectedStateByUserId(playerUserId, bot);
}

public void Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
    int bot = GetClientOfUserId(event.GetInt("bot"));
    int player = GetClientOfUserId(event.GetInt("player"));

    // TakeOverBot normally carries the bot's inventory to the human, but some
    // replacement paths can leave the player without the restored death
    // loadout. Freeze the bot's current weapons before moving the state, then
    // TransferClientState queues the same loadout for the human.
    if (IsAliveSurvivor(bot) && IsRespawnEnabled(player))
    {
        TrackWeapons(bot);
        SnapshotDeathWeapons(bot);
    }

    TransferClientState(bot, player);
}

public Action Timer_TrackSurvivors(Handle timer)
{
    if (!g_bModeAllowed)
    {
        return Plugin_Continue;
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsStandingSurvivor(client))
        {
            TrackWeapons(client);
            TrackSafePosition(client);
        }
    }

    return Plugin_Continue;
}

public void Frame_TrackSafePosition(any userid)
{
    int client = GetClientOfUserId(userid);
    TrackSafePosition(client);
}

void StartIndependentRespawnTimer(int client)
{
    int character = GetSurvivorCharacterIndex(client);
    if (character < 0 || character >= MAX_SURVIVOR_CHARACTERS)
    {
        return;
    }

    int token = g_iNextRespawnTimerToken++;
    if (g_iNextRespawnTimerToken <= 0)
    {
        g_iNextRespawnTimerToken = 1;
    }

    g_iActiveCharacterRespawnToken[character] = token;
    g_iRespawnTimerToken[client] = token;

    DataPack pack;
    CreateDataTimer(
        COUNTDOWN_INTERVAL,
        Timer_IndependentRespawn,
        pack,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );

    pack.WriteCell(token);
    pack.WriteCell(character);
    pack.WriteCell(g_iDeathModelIndex[client]);
    pack.WriteFloat(g_fRespawnAt[client]);
    pack.WriteFloat(g_fDeathOrigin[client][0]);
    pack.WriteFloat(g_fDeathOrigin[client][1]);
    pack.WriteFloat(g_fDeathOrigin[client][2]);
    pack.WriteCell(g_bHasDeathOrigin[client]);
    pack.WriteString(g_sDeathPrimaryClass[client]);
    pack.WriteString(g_sDeathSecondaryClass[client]);
    pack.WriteString(g_sDeathMeleeScript[client]);
    pack.WriteCell(g_bDeathSecondaryDual[client]);
}

public Action Timer_IndependentRespawn(Handle timer, DataPack pack)
{
    pack.Reset();

    int token = pack.ReadCell();
    int character = pack.ReadCell();
    int modelIndex = pack.ReadCell();
    float respawnAt = pack.ReadFloat();

    float deathOrigin[3];
    deathOrigin[0] = pack.ReadFloat();
    deathOrigin[1] = pack.ReadFloat();
    deathOrigin[2] = pack.ReadFloat();
    bool hasDeathOrigin = view_as<bool>(pack.ReadCell());

    char primaryClass[WEAPON_CLASS_LENGTH];
    char secondaryClass[WEAPON_CLASS_LENGTH];
    char meleeScript[MELEE_SCRIPT_LENGTH];
    pack.ReadString(primaryClass, sizeof(primaryClass));
    pack.ReadString(secondaryClass, sizeof(secondaryClass));
    pack.ReadString(meleeScript, sizeof(meleeScript));
    bool secondaryDual = view_as<bool>(pack.ReadCell());

    if (!IsIndependentRespawnActive(character, token))
    {
        return Plugin_Stop;
    }

    if (!g_bModeAllowed)
    {
        ClearIndependentRespawnToken(character, token);
        return Plugin_Stop;
    }

    if (GetGameTime() < respawnAt)
    {
        return Plugin_Continue;
    }

    if (!HasAnyLivingSurvivor())
    {
        ResetAllRespawns();
        return Plugin_Stop;
    }

    bool matchingSurvivorAlive = false;

    // Prefer the dead Survivor bot that inherited this timer's state.
    int client = FindLinkedDeadSurvivorBot(token);

    if (client == 0 && !g_hRespawnAlwaysOn.BoolValue)
    {
        for (int candidate = 1; candidate <= MaxClients; candidate++)
        {
            if (IsSurvivorClient(candidate) && g_iRespawnTimerToken[candidate] == token)
            {
                client = candidate;
                matchingSurvivorAlive = IsPlayerAlive(candidate);
                break;
            }
        }
    }

    if (client == 0 && g_hRespawnAlwaysOn.BoolValue)
    {
        client = FindIndependentRespawnClient(
            token,
            character,
            modelIndex,
            deathOrigin,
            hasDeathOrigin,
            matchingSurvivorAlive
        );
    }

    if (client == 0 && g_hRespawnAlwaysOn.BoolValue)
    {
        // If AFK/disconnect replacement lost every identity marker, revive any
        // dead Survivor bot rather than allowing the timer to expire.
        client = FindAnyDeadSurvivorBot();
    }

    if (client == 0)
    {
        if (!g_hRespawnAlwaysOn.BoolValue)
        {
            ClearIndependentRespawnToken(character, token);
            return Plugin_Stop;
        }

        // A replacement body may still be entering the server. Retry once per
        // second without restarting the visible countdown.
        return Plugin_Continue;
    }

    if (matchingSurvivorAlive)
    {
        ClearIndependentRespawnToken(character, token);
        ResetRespawnState(client);
        g_bGlobalDeadFlag[client] = false;
        return Plugin_Stop;
    }

    if (!IsRespawnEnabled(client))
    {
        ClearIndependentRespawnToken(character, token);
        if (g_iRespawnTimerToken[client] == token)
        {
            CancelIneligibleRespawn(client);
        }
        return Plugin_Stop;
    }

    g_bRespawnPending[client] = true;
    g_fRespawnAt[client] = respawnAt;
    g_iRespawnTimerToken[client] = token;

    strcopy(
        g_sDeathPrimaryClass[client],
        sizeof(g_sDeathPrimaryClass[]),
        primaryClass
    );
    strcopy(
        g_sDeathSecondaryClass[client],
        sizeof(g_sDeathSecondaryClass[]),
        secondaryClass
    );
    strcopy(
        g_sDeathMeleeScript[client],
        sizeof(g_sDeathMeleeScript[]),
        meleeScript
    );
    g_bDeathSecondaryDual[client] = secondaryDual;
    g_bWeaponRestoreQueued[client] = false;
    g_iDeathModelIndex[client] = modelIndex;
    g_fDeathOrigin[client][0] = deathOrigin[0];
    g_fDeathOrigin[client][1] = deathOrigin[1];
    g_fDeathOrigin[client][2] = deathOrigin[2];
    g_bHasDeathOrigin[client] = hasDeathOrigin;

    int target = FindRespawnTarget(client);
    if (target == 0)
    {
        ResetAllRespawns();
        return Plugin_Stop;
    }

    RespawnSurvivor(client, target);

    if (IsAliveSurvivor(client))
    {
        ClearIndependentRespawnToken(character, token);
        return Plugin_Stop;
    }

    // L4D_RespawnPlayer can fail during a brief replacement transition.
    // Retry once per second without restarting the visible countdown.
    return Plugin_Continue;
}

int FindLinkedDeadSurvivorBot(int token)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsDeadSurvivorBot(client)
            && g_iRespawnTimerToken[client] == token)
        {
            return client;
        }
    }

    return 0;
}

int FindAnyDeadSurvivorBot()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsDeadSurvivorBot(client))
        {
            return client;
        }
    }

    return 0;
}

bool IsDeadSurvivorBot(int client)
{
    return IsSurvivorClient(client)
        && IsFakeClient(client)
        && !IsPlayerAlive(client);
}

int FindIndependentRespawnClient(
    int token,
    int character,
    int modelIndex,
    const float deathOrigin[3],
    bool hasDeathOrigin,
    bool &matchingSurvivorAlive
)
{
    matchingSurvivorAlive = false;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsSurvivorClient(client)
            || g_iRespawnTimerToken[client] != token)
        {
            continue;
        }

        matchingSurvivorAlive = IsPlayerAlive(client);
        return client;
    }

    int bestDeadClient;
    float bestDistance = 999999999.0;
    int aliveClient;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsSurvivorClient(client)
            || GetSurvivorCharacterIndex(client) != character)
        {
            continue;
        }

        if (IsPlayerAlive(client))
        {
            aliveClient = client;
            continue;
        }

        if (!hasDeathOrigin)
        {
            return client;
        }

        float origin[3];
        GetClientAbsOrigin(client, origin);
        float distance = GetVectorDistance(origin, deathOrigin, true);

        if (distance < bestDistance)
        {
            bestDistance = distance;
            bestDeadClient = client;
        }
    }

    if (bestDeadClient != 0)
    {
        return bestDeadClient;
    }

    if (aliveClient != 0)
    {
        matchingSurvivorAlive = true;
        return aliveClient;
    }

    // Fallback for unusual survivor-character transitions: match the model.
    if (modelIndex > 0)
    {
        for (int client = 1; client <= MaxClients; client++)
        {
            if (!IsSurvivorClient(client)
                || !HasEntProp(client, Prop_Send, "m_nModelIndex")
                || GetEntProp(client, Prop_Send, "m_nModelIndex") != modelIndex)
            {
                continue;
            }

            matchingSurvivorAlive = IsPlayerAlive(client);
            return client;
        }
    }

    return 0;
}

int GetSurvivorCharacterIndex(int client)
{
    if (client < 1 || client > MaxClients
        || !IsClientInGame(client)
        || !HasEntProp(client, Prop_Send, "m_survivorCharacter"))
    {
        return -1;
    }

    return GetEntProp(client, Prop_Send, "m_survivorCharacter");
}

bool IsIndependentRespawnActive(int character, int token)
{
    return token > 0
        && character >= 0
        && character < MAX_SURVIVOR_CHARACTERS
        && g_iActiveCharacterRespawnToken[character] == token;
}

void ClearIndependentRespawnToken(int character, int token)
{
    if (character >= 0
        && character < MAX_SURVIVOR_CHARACTERS
        && g_iActiveCharacterRespawnToken[character] == token)
    {
        g_iActiveCharacterRespawnToken[character] = 0;
    }
}

void CancelIndependentRespawn(int client)
{
    int character = GetSurvivorCharacterIndex(client);
    if (character >= 0 && character < MAX_SURVIVOR_CHARACTERS)
    {
        g_iActiveCharacterRespawnToken[character] = 0;
    }

    if (client >= 1 && client <= MaxClients)
    {
        g_iRespawnTimerToken[client] = 0;
    }
}

void ClearAllIndependentRespawns()
{
    for (int character = 0; character < MAX_SURVIVOR_CHARACTERS; character++)
    {
        g_iActiveCharacterRespawnToken[character] = 0;
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        g_iRespawnTimerToken[client] = 0;
    }
}

public Action Timer_GlobalRespawnWatchdog(Handle timer)
{
    if (!g_bModeAllowed)
    {
        return Plugin_Continue;
    }

    // Preserve the plugin's existing wipe behavior. The watchdog is only a
    // safety net for missed individual respawns; it must not undo a full wipe.
    if (!HasAnyLivingSurvivor())
    {
        ClearAllGlobalDeadFlags();
        return Plugin_Continue;
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsSurvivorClient(client))
        {
            // Do not clear the flag here. A dead human can briefly be moved to
            // Spectator before player_bot_replace transfers state to the bot.
            continue;
        }

        if (IsPlayerAlive(client))
        {
            g_bGlobalDeadFlag[client] = false;
            continue;
        }

        if (!IsRespawnEnabled(client))
        {
            g_bGlobalDeadFlag[client] = false;
            continue;
        }

        if (!g_bGlobalDeadFlag[client])
        {
            // First watchdog observation of this death. Mark it and require the
            // Survivor to still be dead on the next 60-second watchdog pass.
            g_bGlobalDeadFlag[client] = true;
            continue;
        }

        int target = FindRespawnTarget(client);
        if (target == 0)
        {
            // Keep the flag set so the next watchdog pass retries.
            continue;
        }

        // The normal timer state may have been lost during an unusual
        // player/bot handoff. Re-arm only the minimum state RespawnSurvivor()
        // requires, without restarting the normal visible countdown.
        g_bRespawnPending[client] = true;
        g_fRespawnAt[client] = GetGameTime();
        g_iLastDisplayedSecond[client] = -1;

        RespawnSurvivor(client, target);

        if (IsAliveSurvivor(client))
        {
            g_bGlobalDeadFlag[client] = false;
        }
        // If L4D_RespawnPlayer fails, keep the flag set. The next global pass
        // will make another forced attempt.
    }

    return Plugin_Continue;
}

public Action Timer_Countdowns(Handle timer)
{
    if (!g_bModeAllowed)
    {
        return Plugin_Continue;
    }

    // Also handle team wipes caused by disconnects, team changes, or other
    // plugins without waiting for the normal round-end event.
    if (!HasAnyLivingSurvivor())
    {
        ResetAllRespawns();
        return Plugin_Continue;
    }

    float gameTime = GetGameTime();

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!g_bRespawnPending[client])
        {
            continue;
        }

        if (!IsSurvivorClient(client))
        {
            ResetRespawnState(client);
            continue;
        }

        if (IsPlayerAlive(client))
        {
            CancelIndependentRespawn(client);
            ResetRespawnState(client);
            g_bGlobalDeadFlag[client] = false;
            QueueDeathWeaponRestore(client);
            continue;
        }

        if (!IsRespawnEnabled(client))
        {
            CancelIneligibleRespawn(client);
            continue;
        }

        int remaining = RoundToCeil(g_fRespawnAt[client] - gameTime);

        if (remaining > 0)
        {
            if (remaining != g_iLastDisplayedSecond[client])
            {
                ShowCountdown(client, remaining);
            }

            continue;
        }

        // The visible countdown normally does not perform the respawn. A
        // separate identity-based timer owns that action, so replacing the
        // dead human with a bot cannot cancel the actual revive.
        //
        // Keep the original path only as a safety fallback for a custom
        // Survivor that does not expose a valid m_survivorCharacter value.
        if (g_iRespawnTimerToken[client] == 0)
        {
            int target = FindRespawnTarget(client);
            if (target == 0)
            {
                ResetAllRespawns();
                return Plugin_Continue;
            }

            RespawnSurvivor(client, target);
        }
    }

    return Plugin_Continue;
}

void RespawnSurvivor(int client, int target)
{
    if (!g_bRespawnPending[client]
        || !IsRespawnEnabled(client)
        || IsPlayerAlive(client)
        || !IsAliveSurvivor(target))
    {
        return;
    }

    float position[3];
    float angles[3];

    // Use the target's last five-second grounded sample. The cache freezes as
    // soon as that Survivor becomes incapacitated or hangs from a ledge, so a
    // rescue target never contributes the unsafe ledge/incap position itself.
    if (g_bHasLastSafePosition[target])
    {
        position[0] = g_fLastSafePosition[target][0];
        position[1] = g_fLastSafePosition[target][1];
        position[2] = g_fLastSafePosition[target][2];
    }
    else
    {
        // Initial-spawn and late-load edge case: no grounded sample exists yet.
        // Preserve the established fallback by dropping onto the target.
        GetClientAbsOrigin(target, position);
    }

    position[2] += 10.0;

    GetClientEyeAngles(target, angles);
    angles[0] = 0.0;
    angles[2] = 0.0;

    // Respawn directly. No info_survivor_rescue entity is created, so this
    // does not depend on rescue closets or finale rescue-place behavior.
    L4D_RespawnPlayer(client);

    if (!IsAliveSurvivor(client))
    {
        return;
    }

    TeleportEntity(client, position, angles, NULL_VECTOR);

    // Make the respawned location immediately available as this Survivor's
    // own safe sample instead of waiting for the next five-second scan.
    TrackSafePosition(client);

    // Timer respawns return with 50 permanent health and no temporary buffer.
    SetEntityHealth(client, RESPAWN_HEALTH);

    if (HasEntProp(client, Prop_Send, "m_healthBuffer"))
    {
        SetEntPropFloat(client, Prop_Send, "m_healthBuffer", 0.0);
    }

    if (HasEntProp(client, Prop_Send, "m_healthBufferTime"))
    {
        SetEntPropFloat(client, Prop_Send, "m_healthBufferTime", GetGameTime());
    }

    // Match Vocalize's 10-second teleport protection. This prevents accidental
    // human Survivor bullet/melee damage immediately after the respawn teleport.
    g_fRespawnDamageImmunityUntil[client] =
        GetGameTime() + RESPAWN_TELEPORT_DAMAGE_IMMUNITY;

    // Remove the exact death model captured when it was created. Retry for a
    // short period because some maps create/finalize the corpse a frame later.
    ScheduleCorpseCleanup(client);

    g_bRespawnPending[client] = false;
    g_fRespawnAt[client] = 0.0;
    g_iLastDisplayedSecond[client] = -1;
    g_iRespawnTimerToken[client] = 0;
    g_bGlobalDeadFlag[client] = false;

    QueueDeathWeaponRestore(client);
}

void ScheduleCorpseCleanup(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    RemoveRespawnCorpse(client);

    int userid = GetClientUserId(client);
    if (userid == 0)
    {
        return;
    }

    CreateTimer(0.1, Timer_RemoveRespawnCorpse, userid, TIMER_FLAG_NO_MAPCHANGE);
    CreateTimer(0.5, Timer_RemoveRespawnCorpse, userid, TIMER_FLAG_NO_MAPCHANGE);
    CreateTimer(1.0, Timer_RemoveRespawnCorpse, userid, TIMER_FLAG_NO_MAPCHANGE);
}

public Action Timer_RemoveRespawnCorpse(Handle timer, int userid)
{
    int client = GetClientOfUserId(userid);
    if (client >= 1 && client <= MaxClients && IsClientInGame(client))
    {
        RemoveRespawnCorpse(client);
    }

    return Plugin_Stop;
}

void RemoveRespawnCorpse(int client)
{
    int tracked = EntRefToEntIndex(g_iTrackedCorpseRef[client]);
    g_iTrackedCorpseRef[client] = INVALID_ENT_REFERENCE;

    if (tracked != INVALID_ENT_REFERENCE && IsValidEntity(tracked))
    {
        AcceptEntityInput(tracked, "Kill");
        return;
    }

    if (!g_bHasDeathOrigin[client])
    {
        return;
    }

    int bestEntity = -1;
    float bestDistance = 999999999.0;
    int entity = -1;

    while ((entity = FindEntityByClassname(entity, "survivor_death_model")) != -1)
    {
        if (!IsValidEntity(entity))
        {
            continue;
        }

        if (g_iDeathModelIndex[client] > 0
            && HasEntProp(entity, Prop_Send, "m_nModelIndex")
            && GetEntProp(entity, Prop_Send, "m_nModelIndex")
                != g_iDeathModelIndex[client])
        {
            continue;
        }

        float corpseOrigin[3];
        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", corpseOrigin);

        float distance = GetVectorDistance(
            corpseOrigin,
            g_fDeathOrigin[client],
            true
        );

        if (distance < bestDistance)
        {
            bestDistance = distance;
            bestEntity = entity;
        }
    }

    if (bestEntity != -1 && IsValidEntity(bestEntity))
    {
        AcceptEntityInput(bestEntity, "Kill");
    }
}

void QueueDeathWeaponRestore(int client)
{
    if (client < 1 || client > MaxClients
        || g_bWeaponRestoreQueued[client]
        || !HasDeathWeaponSnapshot(client))
    {
        return;
    }

    int userid = GetClientUserId(client);
    if (userid == 0)
    {
        return;
    }

    g_bWeaponRestoreQueued[client] = true;
    CreateTimer(
        WEAPON_RESTORE_DELAY,
        Timer_RestoreDeathWeapons,
        userid,
        TIMER_FLAG_NO_MAPCHANGE
    );
}

public Action Timer_RestoreDeathWeapons(Handle timer, int userid)
{
    int client = GetClientOfUserId(userid);
    if (client < 1 || client > MaxClients)
    {
        return Plugin_Stop;
    }

    g_bWeaponRestoreQueued[client] = false;

    if (!IsAliveSurvivor(client) || !HasDeathWeaponSnapshot(client))
    {
        return Plugin_Stop;
    }

    RestoreDeathWeapons(client);
    return Plugin_Stop;
}

void ShowCountdown(int client, int seconds)
{
    g_iLastDisplayedSecond[client] = seconds;

    if (IsFakeClient(client))
    {
        return;
    }

    if (seconds == 1)
    {
        PrintHintText(client, "%T", "RESPAWN_HintCountdownOne", client);
    }
    else
    {
        PrintHintText(client, "%T", "RESPAWN_HintCountdown", client, seconds);
    }

    EmitSoundToClient(
        client,
        SOUND_COUNTDOWN,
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

bool IsSurvivorClient(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == TEAM_SURVIVOR;
}

bool IsAliveSurvivor(int client)
{
    return IsSurvivorClient(client) && IsPlayerAlive(client);
}

bool IsHumanSurvivorBulletOrMeleeDamage(int attacker, int damageType)
{
    const int HUMAN_WEAPON_DAMAGE_FLAGS = DMG_BULLET
        | RESPAWN_DAMAGE_BUCKSHOT_FLAG
        | RESPAWN_DAMAGE_SLASH_FLAG
        | RESPAWN_DAMAGE_CLUB_FLAG;

    return (damageType & HUMAN_WEAPON_DAMAGE_FLAGS) != 0
        && attacker > 0
        && attacker <= MaxClients
        && IsClientInGame(attacker)
        && !IsFakeClient(attacker)
        && GetClientTeam(attacker) == TEAM_SURVIVOR;
}

public Action OnRespawnTakeDamage(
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
    if (damage > 0.0
        && IsAliveSurvivor(victim)
        && g_fRespawnDamageImmunityUntil[victim] > GetGameTime()
        && IsHumanSurvivorBulletOrMeleeDamage(attacker, damageType))
    {
        damage = 0.0;
        return Plugin_Handled;
    }

    return Plugin_Continue;
}

bool HasAnyLivingSurvivor(int ignoredClient = 0)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (client != ignoredClient && IsAliveSurvivor(client))
        {
            return true;
        }
    }

    return false;
}

bool IsStandingSurvivor(int client)
{
    if (!IsAliveSurvivor(client))
    {
        return false;
    }

    if (HasEntProp(client, Prop_Send, "m_isIncapacitated")
        && GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0)
    {
        return false;
    }

    if (HasEntProp(client, Prop_Send, "m_isHangingFromLedge")
        && GetEntProp(client, Prop_Send, "m_isHangingFromLedge") != 0)
    {
        return false;
    }

    return true;
}

void TrackSafePosition(int client)
{
    if (!IsStandingSurvivor(client)
        || (GetEntityFlags(client) & FL_ONGROUND) == 0)
    {
        return;
    }

    GetClientAbsOrigin(client, g_fLastSafePosition[client]);
    g_bHasLastSafePosition[client] = true;
}

void TrackWeapons(int client)
{
    int primary = GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT);

    g_sLastPrimaryClass[client][0] = '\0';

    if (primary > MaxClients && IsValidEntity(primary))
    {
        g_iTrackedPrimaryRef[client] = EntIndexToEntRef(primary);

        GetEntityClassname(
            primary,
            g_sLastPrimaryClass[client],
            sizeof(g_sLastPrimaryClass[])
        );
    }
    else
    {
        g_iTrackedPrimaryRef[client] = INVALID_ENT_REFERENCE;
    }

    int secondary = GetPlayerWeaponSlot(client, SECONDARY_WEAPON_SLOT);

    g_sLastSecondaryClass[client][0] = '\0';
    g_sLastMeleeScript[client][0] = '\0';
    g_bLastSecondaryDual[client] = false;

    if (secondary <= MaxClients || !IsValidEntity(secondary))
    {
        return;
    }

    GetEntityClassname(
        secondary,
        g_sLastSecondaryClass[client],
        sizeof(g_sLastSecondaryClass[])
    );

    if (StrEqual(g_sLastSecondaryClass[client], "weapon_melee", false))
    {
        GetMeleeScriptName(
            secondary,
            g_sLastMeleeScript[client],
            sizeof(g_sLastMeleeScript[])
        );
    }
    else if (StrEqual(g_sLastSecondaryClass[client], "weapon_pistol", false)
        && HasEntProp(secondary, Prop_Send, "m_isDualWielding"))
    {
        g_bLastSecondaryDual[client] =
            GetEntProp(secondary, Prop_Send, "m_isDualWielding") != 0;
    }
}

void SnapshotDeathWeapons(int client)
{
    strcopy(
        g_sDeathPrimaryClass[client],
        sizeof(g_sDeathPrimaryClass[]),
        g_sLastPrimaryClass[client]
    );

    strcopy(
        g_sDeathSecondaryClass[client],
        sizeof(g_sDeathSecondaryClass[]),
        g_sLastSecondaryClass[client]
    );

    strcopy(
        g_sDeathMeleeScript[client],
        sizeof(g_sDeathMeleeScript[]),
        g_sLastMeleeScript[client]
    );

    g_bDeathSecondaryDual[client] = g_bLastSecondaryDual[client];
    g_bWeaponRestoreQueued[client] = false;
}

bool HasDeathWeaponSnapshot(int client)
{
    return g_sDeathPrimaryClass[client][0] != '\0'
        || g_sDeathSecondaryClass[client][0] != '\0';
}

void RestoreDeathWeapons(int client)
{
    int primary = -1;
    int secondary = -1;

    if (g_sDeathPrimaryClass[client][0] != '\0')
    {
        RemoveWeaponInSlot(client, PRIMARY_WEAPON_SLOT);
        primary = GivePlayerItem(client, g_sDeathPrimaryClass[client]);

        if (primary > MaxClients && IsValidEntity(primary))
        {
            g_iTrackedPrimaryRef[client] = EntIndexToEntRef(primary);
        }
    }

    if (g_sDeathSecondaryClass[client][0] != '\0')
    {
        RemoveWeaponInSlot(client, SECONDARY_WEAPON_SLOT);
        secondary = GiveSavedSecondary(client);
    }

    // Prefer the restored primary as the active weapon. Fall back to the
    // secondary when the survivor died without a primary weapon.
    int activeWeapon = primary;
    if (activeWeapon <= MaxClients || !IsValidEntity(activeWeapon))
    {
        activeWeapon = secondary;
    }

    if (activeWeapon > MaxClients && IsValidEntity(activeWeapon))
    {
        EquipPlayerWeapon(client, activeWeapon);

        if (HasEntProp(client, Prop_Send, "m_hActiveWeapon"))
        {
            SetEntPropEnt(client, Prop_Send, "m_hActiveWeapon", activeWeapon);
        }
    }

    // Keep the known-working 1.0.8 weapon creation path unchanged. Only
    // normalize the magazines here, then fill the primary reserve ammo after
    // the game has fully attached the restored weapons to the survivor.
    FillRestoredWeaponClip(primary, false);
    FillRestoredWeaponClip(secondary, g_bDeathSecondaryDual[client]);

    if (primary > MaxClients && IsValidEntity(primary))
    {
        QueuePrimaryReserveAmmo(client);
    }

    strcopy(
        g_sLastPrimaryClass[client],
        sizeof(g_sLastPrimaryClass[]),
        g_sDeathPrimaryClass[client]
    );

    strcopy(
        g_sLastSecondaryClass[client],
        sizeof(g_sLastSecondaryClass[]),
        g_sDeathSecondaryClass[client]
    );

    strcopy(
        g_sLastMeleeScript[client],
        sizeof(g_sLastMeleeScript[]),
        g_sDeathMeleeScript[client]
    );

    g_bLastSecondaryDual[client] = g_bDeathSecondaryDual[client];
    ClearDeathWeapons(client);
}

void FillRestoredWeaponClip(int weapon, bool dualPistols)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return;
    }

    char classname[WEAPON_CLASS_LENGTH];
    GetEntityClassname(weapon, classname, sizeof(classname));

    int clipSize = GetRestoredWeaponClipSize(classname, dualPistols);
    if (clipSize > 0 && HasEntProp(weapon, Prop_Send, "m_iClip1"))
    {
        SetEntProp(weapon, Prop_Send, "m_iClip1", clipSize);
    }
}

void QueuePrimaryReserveAmmo(int client)
{
    int userid = GetClientUserId(client);
    if (userid == 0)
    {
        return;
    }

    CreateTimer(
        AMMO_RESTORE_DELAY,
        Timer_FillPrimaryReserveAmmo,
        userid,
        TIMER_FLAG_NO_MAPCHANGE
    );
}

public Action Timer_FillPrimaryReserveAmmo(Handle timer, int userid)
{
    int client = GetClientOfUserId(userid);
    if (!IsAliveSurvivor(client))
    {
        return Plugin_Stop;
    }

    int primary = GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT);
    if (primary <= MaxClients || !IsValidEntity(primary))
    {
        return Plugin_Stop;
    }

    // Reserve ammo is stored on the Survivor, not on the weapon entity.
    // Match rtransfer's reliable delayed write instead of routing this through
    // the cheat-protected "give ammo" command.
    FillFullRestoredPrimaryReserveAmmo(client, primary);
    return Plugin_Stop;
}

void FillFullRestoredPrimaryReserveAmmo(int client, int weapon)
{
    if (!IsAliveSurvivor(client)
        || weapon <= MaxClients
        || !IsValidEntity(weapon)
        || GetPlayerWeaponSlot(client, PRIMARY_WEAPON_SLOT) != weapon
        || !HasEntProp(weapon, Prop_Send, "m_iPrimaryAmmoType")
        || !HasEntProp(client, Prop_Send, "m_iAmmo"))
    {
        return;
    }

    int ammoType = GetEntProp(weapon, Prop_Send, "m_iPrimaryAmmoType");
    if (ammoType < 0)
    {
        return;
    }

    char classname[WEAPON_CLASS_LENGTH];
    if (!GetEdictClassname(weapon, classname, sizeof(classname)))
    {
        return;
    }

    // Keep these two special primaries aligned with rtransfer. Their reserve
    // handling is maintained through Left4DHooks rather than the normal
    // weapon-family reserve array on some server setups.
    if (StrEqual(classname, "weapon_rifle_m60", false))
    {
        L4D_SetReserveAmmo(client, weapon, M60_RESTORE_RESERVE_AMMO);
        return;
    }

    if (StrEqual(classname, "weapon_grenade_launcher", false))
    {
        L4D_SetReserveAmmo(client, weapon, GL_RESTORE_RESERVE_AMMO);
        return;
    }

    int reserveAmmo = GetFullRestoredPrimaryReserveAmmo(classname);
    if (reserveAmmo >= 0)
    {
        SetEntProp(client, Prop_Send, "m_iAmmo", reserveAmmo, 4, ammoType);
    }
}

int GetFullRestoredPrimaryReserveAmmo(const char[] classname)
{
    char convarName[64];
    int fallback;

    if (!GetRestoredPrimaryReserveAmmoLimit(
            classname,
            convarName,
            sizeof(convarName),
            fallback))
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

bool GetRestoredPrimaryReserveAmmoLimit(
    const char[] classname,
    char[] convarName,
    int convarNameLength,
    int &fallback)
{
    convarName[0] = '\0';
    fallback = 0;

    if (StrEqual(classname, "weapon_smg", false)
        || StrEqual(classname, "weapon_smg_silenced", false)
        || StrEqual(classname, "weapon_smg_mp5", false))
    {
        strcopy(convarName, convarNameLength, "ammo_smg_max");
        fallback = 650;
        return true;
    }

    if (StrEqual(classname, "weapon_rifle", false)
        || StrEqual(classname, "weapon_rifle_ak47", false)
        || StrEqual(classname, "weapon_rifle_desert", false)
        || StrEqual(classname, "weapon_rifle_sg552", false))
    {
        strcopy(convarName, convarNameLength, "ammo_assaultrifle_max");
        fallback = 360;
        return true;
    }

    if (StrEqual(classname, "weapon_pumpshotgun", false)
        || StrEqual(classname, "weapon_shotgun_chrome", false))
    {
        strcopy(convarName, convarNameLength, "ammo_shotgun_max");
        fallback = 56;
        return true;
    }

    if (StrEqual(classname, "weapon_autoshotgun", false)
        || StrEqual(classname, "weapon_shotgun_spas", false))
    {
        strcopy(convarName, convarNameLength, "ammo_autoshotgun_max");
        fallback = 90;
        return true;
    }

    if (StrEqual(classname, "weapon_hunting_rifle", false))
    {
        strcopy(convarName, convarNameLength, "ammo_huntingrifle_max");
        fallback = 150;
        return true;
    }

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

int GetRestoredWeaponClipSize(const char[] classname, bool dualPistols)
{
    if (StrEqual(classname, "weapon_pistol", false))
    {
        return dualPistols ? 30 : 15;
    }
    if (StrEqual(classname, "weapon_pistol_magnum", false)) return 8;

    if (StrEqual(classname, "weapon_smg", false)
        || StrEqual(classname, "weapon_smg_silenced", false)
        || StrEqual(classname, "weapon_smg_mp5", false)) return 50;

    if (StrEqual(classname, "weapon_rifle_desert", false)) return 60;
    if (StrEqual(classname, "weapon_rifle_m60", false)) return 150;
    if (StrEqual(classname, "weapon_rifle", false)
        || StrEqual(classname, "weapon_rifle_ak47", false)
        || StrEqual(classname, "weapon_rifle_sg552", false)) return 50;

    if (StrEqual(classname, "weapon_pumpshotgun", false)
        || StrEqual(classname, "weapon_shotgun_chrome", false)) return 8;
    if (StrEqual(classname, "weapon_autoshotgun", false)
        || StrEqual(classname, "weapon_shotgun_spas", false)) return 10;

    if (StrEqual(classname, "weapon_hunting_rifle", false)
        || StrEqual(classname, "weapon_sniper_scout", false)) return 15;
    if (StrEqual(classname, "weapon_sniper_military", false)) return 30;
    if (StrEqual(classname, "weapon_sniper_awp", false)) return 20;
    if (StrEqual(classname, "weapon_grenade_launcher", false)) return 1;

    return 0;
}

int GiveSavedSecondary(int client)
{
    if (StrEqual(g_sDeathSecondaryClass[client], "weapon_melee", false))
    {
        int melee = CreateEntityByName("weapon_melee");
        if (melee == -1)
        {
            return -1;
        }

        if (g_sDeathMeleeScript[client][0] != '\0')
        {
            DispatchKeyValue(
                melee,
                "melee_script_name",
                g_sDeathMeleeScript[client]
            );
        }

        DispatchSpawn(melee);
        ActivateEntity(melee);
        EquipPlayerWeapon(client, melee);
        return melee;
    }

    int secondary = GivePlayerItem(client, g_sDeathSecondaryClass[client]);

    if (secondary > MaxClients
        && IsValidEntity(secondary)
        && g_bDeathSecondaryDual[client]
        && StrEqual(g_sDeathSecondaryClass[client], "weapon_pistol", false))
    {
        GivePlayerItem(client, "weapon_pistol");
        secondary = GetPlayerWeaponSlot(client, SECONDARY_WEAPON_SLOT);
    }

    return secondary;
}

void GetMeleeScriptName(int weapon, char[] buffer, int maxLength)
{
    buffer[0] = '\0';

    if (HasEntProp(weapon, Prop_Data, "m_strMapSetScriptName"))
    {
        GetEntPropString(
            weapon,
            Prop_Data,
            "m_strMapSetScriptName",
            buffer,
            maxLength
        );
    }

    if (buffer[0] == '\0'
        && HasEntProp(weapon, Prop_Send, "m_strMapSetScriptName"))
    {
        GetEntPropString(
            weapon,
            Prop_Send,
            "m_strMapSetScriptName",
            buffer,
            maxLength
        );
    }
}

void RemoveTrackedCorpse(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    int corpse = EntRefToEntIndex(g_iTrackedCorpseRef[client]);
    g_iTrackedCorpseRef[client] = INVALID_ENT_REFERENCE;

    if (corpse != INVALID_ENT_REFERENCE && IsValidEntity(corpse))
    {
        RemoveEntity(corpse);
    }
}

void RemoveWeaponInSlot(int client, int slot)
{
    int weapon = GetPlayerWeaponSlot(client, slot);
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return;
    }

    RemovePlayerItem(client, weapon);

    if (IsValidEntity(weapon))
    {
        RemoveEntity(weapon);
    }
}

int FindRespawnTarget(int deadClient)
{
    int standingHumans[MAXPLAYERS + 1];
    int incapacitatedHumans[MAXPLAYERS + 1];
    int standingBots[MAXPLAYERS + 1];
    int incapacitatedBots[MAXPLAYERS + 1];

    int standingHumanCount;
    int incapacitatedHumanCount;
    int standingBotCount;
    int incapacitatedBotCount;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (client == deadClient || !IsAliveSurvivor(client))
        {
            continue;
        }

        bool standing = IsStandingSurvivor(client);

        if (!IsFakeClient(client))
        {
            if (standing)
            {
                standingHumans[standingHumanCount++] = client;
            }
            else
            {
                incapacitatedHumans[incapacitatedHumanCount++] = client;
            }
        }
        else if (standing)
        {
            standingBots[standingBotCount++] = client;
        }
        else
        {
            incapacitatedBots[incapacitatedBotCount++] = client;
        }
    }

    if (standingHumanCount > 0)
    {
        return standingHumans[GetRandomInt(0, standingHumanCount - 1)];
    }

    if (incapacitatedHumanCount > 0)
    {
        return incapacitatedHumans[GetRandomInt(0, incapacitatedHumanCount - 1)];
    }

    if (standingBotCount > 0)
    {
        return standingBots[GetRandomInt(0, standingBotCount - 1)];
    }

    if (incapacitatedBotCount > 0)
    {
        return incapacitatedBots[GetRandomInt(0, incapacitatedBotCount - 1)];
    }

    return 0;
}

void PreserveDisconnectedRespawn(int client)
{
    if (!g_bModeAllowed
        || client < 1 || client > MaxClients
        || !IsClientInGame(client)
        || IsFakeClient(client)
        || IsPlayerAlive(client)
        || !g_bRespawnPending[client])
    {
        return;
    }

    int userid = GetClientUserId(client);
    if (userid == 0)
    {
        return;
    }

    int slot = FindDisconnectedStateByUserId(userid);
    bool createTransferTimer = slot == 0;

    if (slot == 0)
    {
        slot = FindFreeDisconnectedStateSlot();
    }

    if (slot == 0)
    {
        return;
    }

    g_bDisconnectedStatePending[slot] = true;
    g_bDisconnectedGlobalDeadFlag[slot] = g_bGlobalDeadFlag[client];
    g_iDisconnectedUserId[slot] = userid;
    g_fDisconnectedExpireAt[slot] = g_fRespawnAt[client]
        + DISCONNECT_TRANSFER_TIMEOUT;
    g_fDisconnectedRespawnAt[slot] = g_fRespawnAt[client];
    g_iDisconnectedLastDisplayedSecond[slot] = g_iLastDisplayedSecond[client];
    g_iDisconnectedRespawnTimerToken[slot] = g_iRespawnTimerToken[client];

    g_iDisconnectedSurvivorCharacter[slot] = HasEntProp(client, Prop_Send, "m_survivorCharacter")
        ? GetEntProp(client, Prop_Send, "m_survivorCharacter")
        : -1;
    g_iDisconnectedModelIndex[slot] = HasEntProp(client, Prop_Send, "m_nModelIndex")
        ? GetEntProp(client, Prop_Send, "m_nModelIndex")
        : 0;

    strcopy(
        g_sDisconnectedLastPrimaryClass[slot],
        sizeof(g_sDisconnectedLastPrimaryClass[]),
        g_sLastPrimaryClass[client]
    );
    strcopy(
        g_sDisconnectedLastSecondaryClass[slot],
        sizeof(g_sDisconnectedLastSecondaryClass[]),
        g_sLastSecondaryClass[client]
    );
    strcopy(
        g_sDisconnectedLastMeleeScript[slot],
        sizeof(g_sDisconnectedLastMeleeScript[]),
        g_sLastMeleeScript[client]
    );
    g_bDisconnectedLastSecondaryDual[slot] = g_bLastSecondaryDual[client];

    strcopy(
        g_sDisconnectedDeathPrimaryClass[slot],
        sizeof(g_sDisconnectedDeathPrimaryClass[]),
        g_sDeathPrimaryClass[client]
    );
    strcopy(
        g_sDisconnectedDeathSecondaryClass[slot],
        sizeof(g_sDisconnectedDeathSecondaryClass[]),
        g_sDeathSecondaryClass[client]
    );
    strcopy(
        g_sDisconnectedDeathMeleeScript[slot],
        sizeof(g_sDisconnectedDeathMeleeScript[]),
        g_sDeathMeleeScript[client]
    );
    g_bDisconnectedDeathSecondaryDual[slot] = g_bDeathSecondaryDual[client];

    g_iDisconnectedTrackedCorpseRef[slot] = g_iTrackedCorpseRef[client];
    g_iDisconnectedDeathModelIndex[slot] = g_iDeathModelIndex[client];
    g_fDisconnectedDeathOrigin[slot][0] = g_fDeathOrigin[client][0];
    g_fDisconnectedDeathOrigin[slot][1] = g_fDeathOrigin[client][1];
    g_fDisconnectedDeathOrigin[slot][2] = g_fDeathOrigin[client][2];
    g_bDisconnectedHasDeathOrigin[slot] = g_bHasDeathOrigin[client];

    if (createTransferTimer)
    {
        CreateTimer(
            DISCONNECT_TRANSFER_INTERVAL,
            Timer_AttachDisconnectedRespawn,
            userid,
            TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
        );
    }
}

public Action Timer_AttachDisconnectedRespawn(Handle timer, int userid)
{
    int slot = FindDisconnectedStateByUserId(userid);
    if (slot == 0)
    {
        return Plugin_Stop;
    }

    if (!g_bModeAllowed || GetGameTime() >= g_fDisconnectedExpireAt[slot])
    {
        ClearDisconnectedState(slot);
        return Plugin_Stop;
    }

    int bot = FindDisconnectedReplacementBot(slot);
    if (bot == 0)
    {
        return Plugin_Continue;
    }

    if (!ApplyDisconnectedState(slot, bot))
    {
        return Plugin_Continue;
    }

    return Plugin_Stop;
}

bool TransferDisconnectedStateByUserId(int userid, int bot)
{
    int slot = FindDisconnectedStateByUserId(userid);
    if (slot == 0)
    {
        return false;
    }

    return ApplyDisconnectedState(slot, bot);
}

bool ApplyDisconnectedState(int slot, int bot)
{
    if (slot < 1 || slot > MaxClients
        || !g_bDisconnectedStatePending[slot]
        || !IsSurvivorClient(bot)
        || !IsFakeClient(bot)
        || IsPlayerAlive(bot))
    {
        return false;
    }

    g_bRespawnPending[bot] = true;
    g_bGlobalDeadFlag[bot] = g_bDisconnectedGlobalDeadFlag[slot];
    g_fRespawnAt[bot] = g_fDisconnectedRespawnAt[slot];
    g_iLastDisplayedSecond[bot] = g_iDisconnectedLastDisplayedSecond[slot];
    g_iRespawnTimerToken[bot] = g_iDisconnectedRespawnTimerToken[slot];

    strcopy(
        g_sLastPrimaryClass[bot],
        sizeof(g_sLastPrimaryClass[]),
        g_sDisconnectedLastPrimaryClass[slot]
    );
    strcopy(
        g_sLastSecondaryClass[bot],
        sizeof(g_sLastSecondaryClass[]),
        g_sDisconnectedLastSecondaryClass[slot]
    );
    strcopy(
        g_sLastMeleeScript[bot],
        sizeof(g_sLastMeleeScript[]),
        g_sDisconnectedLastMeleeScript[slot]
    );
    g_bLastSecondaryDual[bot] = g_bDisconnectedLastSecondaryDual[slot];

    strcopy(
        g_sDeathPrimaryClass[bot],
        sizeof(g_sDeathPrimaryClass[]),
        g_sDisconnectedDeathPrimaryClass[slot]
    );
    strcopy(
        g_sDeathSecondaryClass[bot],
        sizeof(g_sDeathSecondaryClass[]),
        g_sDisconnectedDeathSecondaryClass[slot]
    );
    strcopy(
        g_sDeathMeleeScript[bot],
        sizeof(g_sDeathMeleeScript[]),
        g_sDisconnectedDeathMeleeScript[slot]
    );
    g_bDeathSecondaryDual[bot] = g_bDisconnectedDeathSecondaryDual[slot];
    g_bWeaponRestoreQueued[bot] = false;

    g_iTrackedPrimaryRef[bot] = INVALID_ENT_REFERENCE;
    g_iTrackedCorpseRef[bot] = g_iDisconnectedTrackedCorpseRef[slot];
    g_iDeathModelIndex[bot] = g_iDisconnectedDeathModelIndex[slot];
    g_fDeathOrigin[bot][0] = g_fDisconnectedDeathOrigin[slot][0];
    g_fDeathOrigin[bot][1] = g_fDisconnectedDeathOrigin[slot][1];
    g_fDeathOrigin[bot][2] = g_fDisconnectedDeathOrigin[slot][2];
    g_bHasDeathOrigin[bot] = g_bDisconnectedHasDeathOrigin[slot];

    ClearDisconnectedState(slot);
    if (!IsRespawnEnabled(bot))
    {
        CancelIneligibleRespawn(bot);
    }
    return true;
}

int FindDisconnectedReplacementBot(int slot)
{
    int userid = g_iDisconnectedUserId[slot];

    // Strongest match: the bot still references the departed human userid.
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsDeadSurvivorBot(bot)
            || !HasEntProp(bot, Prop_Send, "m_humanSpectatorUserID"))
        {
            continue;
        }

        if (GetEntProp(bot, Prop_Send, "m_humanSpectatorUserID") == userid)
        {
            return bot;
        }
    }

    int bestBot;
    float bestDistance = 999999999.0;

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsDeadSurvivorBot(bot) || g_bRespawnPending[bot])
        {
            continue;
        }

        if (g_iDisconnectedSurvivorCharacter[slot] >= 0
            && HasEntProp(bot, Prop_Send, "m_survivorCharacter")
            && GetEntProp(bot, Prop_Send, "m_survivorCharacter")
                != g_iDisconnectedSurvivorCharacter[slot])
        {
            continue;
        }

        if (g_iDisconnectedModelIndex[slot] > 0
            && HasEntProp(bot, Prop_Send, "m_nModelIndex")
            && GetEntProp(bot, Prop_Send, "m_nModelIndex")
                != g_iDisconnectedModelIndex[slot])
        {
            continue;
        }

        if (!g_bDisconnectedHasDeathOrigin[slot])
        {
            return bot;
        }

        float origin[3];
        GetClientAbsOrigin(bot, origin);
        float distance = GetVectorDistance(
            origin,
            g_fDisconnectedDeathOrigin[slot],
            true
        );

        if (distance < bestDistance)
        {
            bestDistance = distance;
            bestBot = bot;
        }
    }

    return bestBot;
}

int FindDisconnectedStateByUserId(int userid)
{
    if (userid == 0)
    {
        return 0;
    }

    for (int slot = 1; slot <= MaxClients; slot++)
    {
        if (g_bDisconnectedStatePending[slot]
            && g_iDisconnectedUserId[slot] == userid)
        {
            return slot;
        }
    }

    return 0;
}

int FindFreeDisconnectedStateSlot()
{
    for (int slot = 1; slot <= MaxClients; slot++)
    {
        if (!g_bDisconnectedStatePending[slot])
        {
            return slot;
        }
    }

    return 0;
}

void ClearDisconnectedState(int slot)
{
    if (slot < 1 || slot > MaxClients)
    {
        return;
    }

    g_bDisconnectedStatePending[slot] = false;
    g_bDisconnectedGlobalDeadFlag[slot] = false;
    g_iDisconnectedUserId[slot] = 0;
    g_fDisconnectedExpireAt[slot] = 0.0;
    g_fDisconnectedRespawnAt[slot] = 0.0;
    g_iDisconnectedLastDisplayedSecond[slot] = -1;
    g_iDisconnectedRespawnTimerToken[slot] = 0;
    g_iDisconnectedSurvivorCharacter[slot] = -1;
    g_iDisconnectedModelIndex[slot] = 0;

    g_sDisconnectedLastPrimaryClass[slot][0] = '\0';
    g_sDisconnectedLastSecondaryClass[slot][0] = '\0';
    g_sDisconnectedLastMeleeScript[slot][0] = '\0';
    g_bDisconnectedLastSecondaryDual[slot] = false;

    g_sDisconnectedDeathPrimaryClass[slot][0] = '\0';
    g_sDisconnectedDeathSecondaryClass[slot][0] = '\0';
    g_sDisconnectedDeathMeleeScript[slot][0] = '\0';
    g_bDisconnectedDeathSecondaryDual[slot] = false;
    g_iDisconnectedTrackedCorpseRef[slot] = INVALID_ENT_REFERENCE;
    g_iDisconnectedDeathModelIndex[slot] = 0;
    g_fDisconnectedDeathOrigin[slot][0] = 0.0;
    g_fDisconnectedDeathOrigin[slot][1] = 0.0;
    g_fDisconnectedDeathOrigin[slot][2] = 0.0;
    g_bDisconnectedHasDeathOrigin[slot] = false;
}

void ClearAllDisconnectedStates()
{
    for (int slot = 1; slot <= MaxClients; slot++)
    {
        ClearDisconnectedState(slot);
    }
}

void TransferClientState(int fromClient, int toClient)
{
    if (fromClient < 1 || fromClient > MaxClients
        || toClient < 1 || toClient > MaxClients
        || !IsClientInGame(fromClient)
        || !IsClientInGame(toClient))
    {
        return;
    }

    g_bRespawnPending[toClient] = g_bRespawnPending[fromClient];
    g_bGlobalDeadFlag[toClient] = g_bGlobalDeadFlag[fromClient];
    g_fRespawnAt[toClient] = g_fRespawnAt[fromClient];
    g_iLastDisplayedSecond[toClient] = g_iLastDisplayedSecond[fromClient];
    g_iRespawnTimerToken[toClient] = g_iRespawnTimerToken[fromClient];

    strcopy(
        g_sLastPrimaryClass[toClient],
        sizeof(g_sLastPrimaryClass[]),
        g_sLastPrimaryClass[fromClient]
    );
    strcopy(
        g_sLastSecondaryClass[toClient],
        sizeof(g_sLastSecondaryClass[]),
        g_sLastSecondaryClass[fromClient]
    );
    strcopy(
        g_sLastMeleeScript[toClient],
        sizeof(g_sLastMeleeScript[]),
        g_sLastMeleeScript[fromClient]
    );
    g_bLastSecondaryDual[toClient] = g_bLastSecondaryDual[fromClient];

    strcopy(
        g_sDeathPrimaryClass[toClient],
        sizeof(g_sDeathPrimaryClass[]),
        g_sDeathPrimaryClass[fromClient]
    );
    strcopy(
        g_sDeathSecondaryClass[toClient],
        sizeof(g_sDeathSecondaryClass[]),
        g_sDeathSecondaryClass[fromClient]
    );
    strcopy(
        g_sDeathMeleeScript[toClient],
        sizeof(g_sDeathMeleeScript[]),
        g_sDeathMeleeScript[fromClient]
    );
    g_bDeathSecondaryDual[toClient] = g_bDeathSecondaryDual[fromClient];
    g_bWeaponRestoreQueued[toClient] = false;
    g_iTrackedCorpseRef[toClient] = g_iTrackedCorpseRef[fromClient];
    g_iDeathModelIndex[toClient] = g_iDeathModelIndex[fromClient];
    g_fDeathOrigin[toClient][0] = g_fDeathOrigin[fromClient][0];
    g_fDeathOrigin[toClient][1] = g_fDeathOrigin[fromClient][1];
    g_fDeathOrigin[toClient][2] = g_fDeathOrigin[fromClient][2];
    g_bHasDeathOrigin[toClient] = g_bHasDeathOrigin[fromClient];

    g_fLastSafePosition[toClient][0] = g_fLastSafePosition[fromClient][0];
    g_fLastSafePosition[toClient][1] = g_fLastSafePosition[fromClient][1];
    g_fLastSafePosition[toClient][2] = g_fLastSafePosition[fromClient][2];
    g_bHasLastSafePosition[toClient] = g_bHasLastSafePosition[fromClient];

    int primary = GetPlayerWeaponSlot(toClient, PRIMARY_WEAPON_SLOT);
    g_iTrackedPrimaryRef[toClient] =
        (primary > MaxClients && IsValidEntity(primary))
        ? EntIndexToEntRef(primary)
        : INVALID_ENT_REFERENCE;

    ResetClient(fromClient, true);

    if (!IsRespawnEnabled(toClient))
    {
        CancelIneligibleRespawn(toClient);
    }

    if (IsAliveSurvivor(toClient))
    {
        g_bGlobalDeadFlag[toClient] = false;
        QueueDeathWeaponRestore(toClient);
    }
}

void ClearAllGlobalDeadFlags()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        g_bGlobalDeadFlag[client] = false;
    }
}

void ResetAllClients()
{
    ClearAllIndependentRespawns();
    ClearAllDisconnectedStates();
    ClearAllGlobalDeadFlags();

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClient(client, true);
    }
}

void ResetAllRespawns()
{
    ClearAllIndependentRespawns();
    ClearAllDisconnectedStates();
    ClearAllGlobalDeadFlags();

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetRespawnState(client);
        ClearDeathWeapons(client);
    }
}

void ResetClient(int client, bool clearWeapons)
{
    ResetRespawnState(client);
    g_bGlobalDeadFlag[client] = false;

    if (!clearWeapons)
    {
        return;
    }

    g_sLastPrimaryClass[client][0] = '\0';
    g_iTrackedPrimaryRef[client] = INVALID_ENT_REFERENCE;
    g_iTrackedCorpseRef[client] = INVALID_ENT_REFERENCE;
    g_iDeathModelIndex[client] = 0;
    g_fDeathOrigin[client][0] = 0.0;
    g_fDeathOrigin[client][1] = 0.0;
    g_fDeathOrigin[client][2] = 0.0;
    g_bHasDeathOrigin[client] = false;
    g_fLastSafePosition[client][0] = 0.0;
    g_fLastSafePosition[client][1] = 0.0;
    g_fLastSafePosition[client][2] = 0.0;
    g_bHasLastSafePosition[client] = false;
    g_sLastSecondaryClass[client][0] = '\0';
    g_sLastMeleeScript[client][0] = '\0';
    g_bLastSecondaryDual[client] = false;
    ClearDeathWeapons(client);
}

void ResetRespawnState(int client)
{
    g_bRespawnPending[client] = false;
    g_fRespawnAt[client] = 0.0;
    g_iLastDisplayedSecond[client] = -1;
    g_iRespawnTimerToken[client] = 0;
    g_fRespawnDamageImmunityUntil[client] = 0.0;
}

void ClearDeathWeapons(int client)
{
    g_sDeathPrimaryClass[client][0] = '\0';
    g_sDeathSecondaryClass[client][0] = '\0';
    g_sDeathMeleeScript[client][0] = '\0';
    g_bDeathSecondaryDual[client] = false;
    g_bWeaponRestoreQueued[client] = false;
}

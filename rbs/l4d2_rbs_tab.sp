// RBS TAB v1.31: private survivor glows, roster and manual TAB + Shove equipment handling.
// BUILD / UPDATE RULES:
// - Keep canonical filenames l4d2_rbs_tab.sp and l4d2_rbs_tab.smx.
// - Update from the latest approved source; preserve unrelated features and settings.
// - Keep the existing 1.xx version scheme; increment once per released update.
//   PLUGIN_VERSION is the single version source for myinfo.
// - Record changes here; keep English, Portuguese (including pt-BR), and Spanish
//   equipment messages embedded in the source, with English as fallback.
// - Deliver the complete source; compile with spcomp and all required includes
//   before claiming a verified build. Generate the SMX from that exact source.
// - Test both Coop and Realism; do not reintroduce legacy automatic transfers.
// CHANGELOG:
// 1.31 - Move all target HP hints to RBS Vocalize; retain TAB survivor glows
//        (including white third-strike glows), roster and equipment controls.
// 1.30 - Shorten private giving hint to controls only in all languages.
//        Announce both directions of each confirmed bot exchange using
//        the original item classnames; preserve optional Announce integration.
// 1.29 - Optional Announce item-give native after confirmed direct transfers
//        in either direction; raw classname and actual giver/receiver names.
//        Human giving instructions now use the private health-style hint,
//        protected briefly from TAB HP refreshes. Drop chat help unchanged.
// 1.28 - Human giving uses direct survivor speech inputs: Take this on the
//        human donor, Thanks on the bot recipient. Avoid vocalize command
//        routing/listeners for these lines; preserve all item actions.
// 1.27 - Prioritize giving into an empty held slot before bot exchanges.
//        Each fresh TAB + Shove press selects at most one action, with no
//        fall-through or retry after an attempted drop, give, or exchange.
// 1.26 - Allow direct human-to-human giving into an empty held slot; human
//        donors vocalize Take this, human recipients get private localized
//        giving help, and bot recipients retain Thanks. Human occupied slots
//        retain normal drop behavior; requests and exchanges remain bot-only.
// 1.25 - Exchange any two items in the same occupied held slot, including
//        identical item types; retain original entity and ownership checks.
// 1.24 - Different held-slot items are exchanged by dropping both originals
//        and equipping the opposite entity references; best-effort rollback
//        on failure, with primary reserve ammunition carried across.
// 1.23 - Direct player-to-bot giving into empty slots, using the same
//        entity-preserving transfer as bot-to-player giving; shorter drop help.
// 1.22 - Missing-slot bot requests give the original item directly to the player;
//        different-item requests still drop the bot item onto the ground.
// 1.21 - TAB + fresh Shove: drop held item, request bot equipment by slot
//        priority, request a different held-slot item, or give to an empty bot slot.
// 1.20 - Immediate TAB input, native-model private survivor outlines and HP.
// Dependencies: SourceMod, SDKTools, SDKHooks, MultiColors, Left4DHooks, RBS PData, SafeProxy 1.2.0+.
// Optional integration: RBS Announce v1.39+ (RBS_AnnounceItemGive).
// SafeProxy: https://github.com/Mikusch/safeproxy/releases/latest
// No explicit sound playback/downloads; equipment uses native survivor vocalizations.
// Other plugins' global survivor glows are not modified by this plugin.
#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <safeproxy>
#include <left4dhooks>
#include <multicolors>
#include <l4d2_rbs_pdata>

#define PLUGIN_VERSION "1.31"

#define TRACE_DISTANCE 3000.0
#define TRACE_HULL_SIZE 12.0
#define GLOW_CHECK_INTERVAL 0.5
#define TAB_TAP_MAX_DURATION 0.25 // Roster classification only; never delays glows.
#define TAB_DOUBLE_TAP_WINDOW 0.40
#define ROSTER_COOLDOWN 10.0
#define TAB_GLOW_RANGE 99999
#define TAB_GLOW_GREEN (25 + 255 * 256)
#define TAB_GLOW_WHITE 16777215
#define PLAYER_LIST_SEPARATOR_LENGTH 78
#define MAX_ROSTER_MESSAGE 192

#if !defined IN_SCORE
#define IN_SCORE (1 << 16)
#endif

#define TAB_EQUIP_SLOT_COUNT 5

// Same missing-slot priority as legacy BTransfer: pills, grenade, backpack,
// secondary, primary. At most one item action per fresh shove press.
static const int g_iTabEquipSlotPriority[TAB_EQUIP_SLOT_COUNT] = {4, 2, 3, 1, 0};
bool g_bTabEquipShoveDown[MAXPLAYERS + 1];
bool g_bTabEquipSuppressShove[MAXPLAYERS + 1];
bool g_bTabEquipUsed[MAXPLAYERS + 1];

bool g_bDebug = false;
bool g_bTabDown[MAXPLAYERS + 1];
float g_fTabPressedAt[MAXPLAYERS + 1];
float g_fLastTapAt[MAXPLAYERS + 1];
float g_fNextRosterAt[MAXPLAYERS + 1];
int g_iGlowColor[MAXPLAYERS + 1][MAXPLAYERS + 1];
bool g_bRoundEnded;
float g_fNextGlowCheck[MAXPLAYERS + 1];
bool g_bTargetDead[MAXPLAYERS + 1];

public Plugin myinfo =
{
    name = "l4d2_rbs_tab",
    author = "ribs",
    description = "Double-tap roster, private survivor glows and equipment handling",
    version = PLUGIN_VERSION,
    url = ""
};

public Action Command_TabDebug(int client, int args);

// Announce owns translation, public chat, counters and logging.
// Optional so TAB equipment actions never require Announce to be loaded.
native bool RBS_AnnounceItemGive(const char[] giverName,
    const char[] receiverName, const char[] itemClassname);

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    MarkNativeAsOptional("RBS_AnnounceItemGive");
    return APLRes_Success;
}

public void OnPluginStart()
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    RegAdminCmd(
        "l4d2_rbs_tab",
        Command_TabDebug,
        ADMFLAG_ROOT,
        "Toggle RBS tab debug output."
    );

    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerSpawn, EventHookMode_Post);

    HookEvent("round_start", Event_RoundStart, EventHookMode_Post);
    HookEvent("round_end", Event_RoundEnd, EventHookMode_Post);
    HookEvent("player_team", Event_PlayerTeam, EventHookMode_Post);

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetTabClient(client, true);
    }
}

public void OnMapStart()
{
    g_bRoundEnded = false;
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetTabClient(client, true);
    }
}

public void OnMapEnd()
{
    ClearAllTabGlows();
}

public void OnPluginEnd()
{
    ClearAllTabGlows();
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    g_bRoundEnded = false;
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetTabClient(client, false);
        g_bTargetDead[client] = false;
    }
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    g_bRoundEnded = true;
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetTabClient(client, false);
    }
}

public void Event_PlayerTeam(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client > 0)
    {
        RemoveTargetGlows(client);
        ResetTabClient(client, false);
    }
}

public void OnClientPutInServer(int client)
{
    ResetTabClient(client, true);
}

public void OnClientDisconnect(int client)
{
    RemoveTargetGlows(client);
    ResetTabClient(client, true);
}

void ResetTabClient(int client, bool resetCooldown)
{
    ClearViewerGlows(client);
    g_bTabDown[client] = false;
    g_bTabEquipShoveDown[client] = false;
    g_bTabEquipSuppressShove[client] = false;
    g_bTabEquipUsed[client] = false;
    g_fTabPressedAt[client] = 0.0;
    g_fLastTapAt[client] = -1.0;
    g_fNextGlowCheck[client] = 0.0;
    if (resetCooldown)
    {
        g_fNextRosterAt[client] = 0.0;
        g_bTargetDead[client] = false;
    }
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int target = GetClientOfUserId(event.GetInt("userid"));

    if (target < 1 || target > MaxClients)
    {
        return;
    }

    g_bTargetDead[target] = true;
    RemoveTargetGlows(target);
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));

    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_bTargetDead[client] = false;
}

public Action OnPlayerRunCmd(
    int client,
    int &buttons,
    int &impulse,
    float vel[3],
    float angles[3],
    int &weapon)
{
    if (!IsHumanClient(client))
    {
        return Plugin_Continue;
    }

    if (g_bRoundEnded)
    {
        return Plugin_Continue;
    }

    bool tabDown = (buttons & IN_SCORE) != 0;
    float now = GetEngineTime();

    // Run equipment input on every command, independently of the glow refresh timer.
    // Use the previous TAB state to require TAB before the fresh shove press.
    Action equipResult = HandleTabEquipInput(client, buttons, tabDown);

    if (!tabDown)
    {
        if (g_bTabDown[client])
        {
            // End the tool on the release edge, before any roster work.
            g_bTabDown[client] = false;
            ClearViewerGlows(client);
            g_fNextGlowCheck[client] = 0.0;

            // Press length is relevant only to double-tap recognition.
            if (!g_bTabEquipUsed[client] && now - g_fTabPressedAt[client] < TAB_TAP_MAX_DURATION)
            {
                if (g_fLastTapAt[client] >= 0.0
                    && g_fTabPressedAt[client] - g_fLastTapAt[client] <= TAB_DOUBLE_TAP_WINDOW)
                {
                    g_fLastTapAt[client] = -1.0;
                    if (now >= g_fNextRosterAt[client])
                    {
                        g_fNextRosterAt[client] = now + ROSTER_COOLDOWN;
                        ShowPlayersInGame(client);
                        DebugLog("%N: double tap roster shown", client);
                    }
                }
                else
                {
                    g_fLastTapAt[client] = now;
                }
            }
            else
            {
                g_fLastTapAt[client] = -1.0;
            }
        }
        return equipResult;
    }

    if (!g_bTabDown[client])
    {
        // Activate immediately on the press edge. No hold threshold.
        g_bTabDown[client] = true;
        g_bTabEquipUsed[client] = false;
        g_fTabPressedAt[client] = now;
        g_fNextGlowCheck[client] = now;
    }

    if (now < g_fNextGlowCheck[client])
    {
        return equipResult;
    }
    // First pass runs on the press itself; later passes refresh survivor glows.
    g_fNextGlowCheck[client] = now + GLOW_CHECK_INTERVAL;
    RefreshViewerGlows(client);
    return equipResult;
}


// ---------------------------------------------------------------------------
// TAB + Shove equipment handling (manual only).
// ---------------------------------------------------------------------------
Action HandleTabEquipInput(int client, int &buttons, bool tabDown)
{
    bool shoveDown = (buttons & IN_ATTACK2) != 0;
    bool shovePressed = shoveDown && !g_bTabEquipShoveDown[client];
    g_bTabEquipShoveDown[client] = shoveDown;

    if (!shoveDown)
    {
        g_bTabEquipSuppressShove[client] = false;
        return Plugin_Continue;
    }

    // Consume the entire shove press, even if TAB is released first. Never
    // turn a handled equipment gesture into a delayed normal shove.
    if (g_bTabEquipSuppressShove[client])
    {
        buttons &= ~IN_ATTACK2;
        return Plugin_Changed;
    }

    if (!tabDown || !g_bTabDown[client] || !shovePressed
        || !IsTabEquipSurvivorReady(client))
    {
        return Plugin_Continue;
    }

    g_bTabEquipSuppressShove[client] = true;
    g_bTabEquipUsed[client] = true;
    g_fLastTapAt[client] = -1.0;
    buttons &= ~IN_ATTACK2;
    // Dispatch exactly once per physical shove press. The suppression latch
    // above is set before dispatch and remains set until shove is released.
    PerformTabEquipAction(client);
    return Plugin_Changed;
}

bool IsTabEquipSurvivorReady(int client)
{
    return IsTargetLifeValid(client)
        && GetClientTeam(client) == 2
        && GetEntProp(client, Prop_Send, "m_isIncapacitated", 1) == 0
        && GetEntProp(client, Prop_Send, "m_isHangingFromLedge", 1) == 0
        && GetEntPropEnt(client, Prop_Send, "m_reviveOwner") <= 0
        && (!HasEntProp(client, Prop_Send, "m_reviveTarget")
            || GetEntPropEnt(client, Prop_Send, "m_reviveTarget") <= 0);
}

bool IsTabEquipBot(int client)
{
    // Idle players are represented by a fake survivor client.
    return IsTabEquipSurvivor(client) && IsFakeClient(client);
}

bool IsTabEquipSurvivor(int client)
{
    return client >= 1 && client <= MaxClients && IsClientInGame(client)
        && GetClientTeam(client) == 2 && IsPlayerAlive(client);
}

int FindTabEquipSurvivor(int client)
{
    // Fresh aim for manual equipment handling.
    int entity = -1;
    float hitPosition[3];
    TraceLookRay(client, entity, hitPosition);
    if (entity >= 1 && entity <= MaxClients)
    {
        return IsTabEquipSurvivor(entity) ? entity : -1;
    }
    if (IsWitchEntity(entity))
    {
        return -1;
    }

    // Small crosshair hull for near misses. A direct client hit never falls
    // through to another survivor behind or beside that client.
    entity = TraceLookHull(client);
    return IsTabEquipSurvivor(entity) && HasClearViewToPlayer(client, entity) ? entity : -1;
}

bool IsTabEquipItem(int entity)
{
    return entity > MaxClients && IsValidEntity(entity);
}

int GetTabEquipHeldSlot(int client, int &item)
{
    item = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
    if (!IsTabEquipItem(item))
    {
        return -1;
    }
    for (int slot = 0; slot < TAB_EQUIP_SLOT_COUNT; slot++)
    {
        if (GetPlayerWeaponSlot(client, slot) == item)
        {
            return slot;
        }
    }
    return -1;
}

// Every selected branch returns after its first attempt, successful or not.
// Never re-evaluate changed inventory slots within the same gesture.
void PerformTabEquipAction(int client)
{
    int heldItem;
    int heldSlot = GetTabEquipHeldSlot(client, heldItem);
    int target = FindTabEquipSurvivor(client);

    // Human targets can receive a held item into an empty slot, but cannot
    // be forced to give or exchange anything. If that slot is occupied,
    // retain the original non-bot drop behavior.
    if (target != -1 && !IsTabEquipBot(target) && heldSlot >= 0
        && !IsTabEquipItem(GetPlayerWeaponSlot(target, heldSlot)))
    {
        if (IsTabEquipSurvivorReady(target))
        {
            GiveTabEquipItem(client, target, heldSlot, heldItem);
        }
        return;
    }

    // 1. No aimed-at bot or eligible human recipient: drop the held item.
    if (!IsTabEquipBot(target))
    {
        if (heldSlot >= 0 && DropTabEquipItem(client, heldSlot, heldItem) != INVALID_ENT_REFERENCE)
        {
            ShowTabEquipDropHelp(client);
        }
        return;
    }

    int bot = target;
    // An aimed-at but temporarily unavailable bot is NOT empty space.
    if (!IsTabEquipSurvivorReady(bot))
    {
        return;
    }

    // 2. Request an item in a slot that the player is missing. Give the
    // original item directly to the player, without a ground drop.
    for (int i = 0; i < sizeof(g_iTabEquipSlotPriority); i++)
    {
        int slot = g_iTabEquipSlotPriority[i];
        int missingSlotItem = GetPlayerWeaponSlot(bot, slot);
        if (!IsTabEquipItem(GetPlayerWeaponSlot(client, slot)) && IsTabEquipItem(missingSlotItem))
        {
            GiveTabEquipItem(bot, client, slot, missingSlotItem);
            return;
        }
    }

    if (heldSlot < 0)
    {
        return;
    }

    int botItem = GetPlayerWeaponSlot(bot, heldSlot);
    if (!IsTabEquipItem(botItem))
    {
        // 3. Give into the bot's empty held slot before considering exchanges.
        // End this gesture even if the direct transfer fails.
        GiveTabEquipItem(client, bot, heldSlot, heldItem);
        return;
    }

    // 4. Same occupied slot, regardless of item type: drop both originals
    // and equip the exact opposite item entities. No further action this press.
    ExchangeTabEquipItems(client, bot, heldSlot, heldItem, botItem);
    return;
}

// Return an entity reference only for a confirmed drop of the original item.
int DropTabEquipItem(int owner, int slot, int item)
{
    if (!IsTabEquipSurvivorReady(owner) || !IsTabEquipItem(item)
        || GetPlayerWeaponSlot(owner, slot) != item
        || !HasEntProp(item, Prop_Send, "m_hOwnerEntity")
        || GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") != owner)
    {
        return INVALID_ENT_REFERENCE;
    }

    int itemRef = EntIndexToEntRef(item);
    SDKHooks_DropWeapon(owner, item);
    item = EntRefToEntIndex(itemRef);
    if (!IsTabEquipItem(item) || !IsClientInGame(owner)
        || GetPlayerWeaponSlot(owner, slot) == item
        || GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") != -1)
    {
        return INVALID_ENT_REFERENCE;
    }
    return itemRef;
}

// A human may give to any ready survivor; a bot may give only to a human.
// Idle-controlled survivors count as bots. Exchanges validate bot-only
// targeting separately, so this broader pair check cannot enable human swaps.
bool IsTabEquipGivePair(int donor, int receiver)
{
    return donor != receiver
        && IsTabEquipSurvivorReady(donor) && IsTabEquipSurvivorReady(receiver)
        && (IsHumanClient(donor)
            || (IsTabEquipBot(donor) && IsHumanClient(receiver)));
}

// Target the actual speaker directly, bypassing vocalize command listeners
// that may redirect a human's command to an aimed-at survivor bot.
void SpeakTabEquipConcept(int client, const char[] concept)
{
    if (!IsTabEquipSurvivor(client))
    {
        return;
    }
    SetVariantString(concept);
    AcceptEntityInput(client, "SpeakResponseConcept");
}

// A missing native or suppressed announcement never changes equipment success.
void AnnounceTabEquipGive(const char[] giverName, const char[] receiverName, const char[] itemClassname)
{
    if (itemClassname[0] != '\0'
        && GetFeatureStatus(FeatureType_Native, "RBS_AnnounceItemGive") == FeatureStatus_Available)
    {
        RBS_AnnounceItemGive(giverName, receiverName, itemClassname);
    }
}

// Give the existing entity directly into an empty slot in either direction.
// Never drop or recreate the weapon, or generate an ammunition reward.
bool GiveTabEquipItem(int donor, int receiver, int slot, int item)
{
    if (!IsTabEquipGivePair(donor, receiver)
        || slot < 0 || slot >= TAB_EQUIP_SLOT_COUNT
        || !IsTabEquipItem(item) || GetPlayerWeaponSlot(donor, slot) != item
        || IsTabEquipItem(GetPlayerWeaponSlot(receiver, slot))
        || !HasEntProp(item, Prop_Send, "m_hOwnerEntity")
        || GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") != donor)
    {
        return false;
    }

    // Capture the original entity classname and actual participant names
    // before changing inventory ownership. No item name translation in TAB.
    char giverName[MAX_NAME_LENGTH];
    char receiverName[MAX_NAME_LENGTH];
    char itemClassname[64];
    GetClientName(donor, giverName, sizeof(giverName));
    GetClientName(receiver, receiverName, sizeof(receiverName));
    GetEntityClassname(item, itemClassname, sizeof(itemClassname));

    bool donorIsBot = IsTabEquipBot(donor);
    int itemRef = EntIndexToEntRef(item);
    int donorUserId = GetClientUserId(donor);
    int receiverUserId = GetClientUserId(receiver);
    // Primary reserve ammo belongs to the survivor, unlike clip/upgrades.
    int reserve = slot == 0 ? L4D_GetReserveAmmo(donor, item) : 0;
    if (!RemovePlayerItem(donor, item))
    {
        return false;
    }

    item = EntRefToEntIndex(itemRef);
    if (IsTabEquipItem(item) && GetClientOfUserId(donorUserId) == donor
        && GetClientOfUserId(receiverUserId) == receiver
        && IsTabEquipGivePair(donor, receiver)
        && GetPlayerWeaponSlot(donor, slot) != item
        && !IsTabEquipItem(GetPlayerWeaponSlot(receiver, slot)))
    {
        int owner = GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity");
        if (owner == -1 || owner == donor)
        {
            if (donorIsBot)
            {
                FakeClientCommand(donor, "vocalize PlayerAlertGiveItem");
            }
            EquipPlayerWeapon(receiver, item);
            item = EntRefToEntIndex(itemRef);
            if (IsTabEquipItem(item) && GetClientOfUserId(receiverUserId) == receiver
                && GetPlayerWeaponSlot(receiver, slot) == item
                && GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") == receiver)
            {
                if (slot == 0)
                {
                    if (GetClientOfUserId(donorUserId) == donor
                        && !IsTabEquipItem(GetPlayerWeaponSlot(donor, slot)))
                    {
                        L4D_SetReserveAmmo(donor, item, 0);
                    }
                    L4D_SetReserveAmmo(receiver, item, reserve);
                }
                if (!donorIsBot)
                {
                    if (GetClientOfUserId(donorUserId) == donor && IsHumanClient(donor))
                    {
                        SpeakTabEquipConcept(donor, "PlayerAlertGiveItem");
                    }
                    if (GetClientOfUserId(receiverUserId) == receiver)
                    {
                        if (IsTabEquipBot(receiver))
                        {
                            SpeakTabEquipConcept(receiver, "PlayerThanks");
                        }
                        else if (IsHumanClient(receiver)
                            && GetClientOfUserId(donorUserId) == donor && IsHumanClient(donor))
                        {
                            ShowTabEquipReceivedHelp(receiver);
                        }
                    }
                }

                // Only a confirmed direct give is announced, once.
                AnnounceTabEquipGive(giverName, receiverName, itemClassname);
                return true;
            }
        }
    }

    // Restore the same entity to its original donor on a failed attach.
    item = EntRefToEntIndex(itemRef);
    if (IsTabEquipItem(item) && GetClientOfUserId(donorUserId) == donor
        && IsTabEquipSurvivorReady(donor))
    {
        int owner = GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity");
        if ((owner == -1 || owner == donor)
            && !IsTabEquipItem(GetPlayerWeaponSlot(donor, slot)))
        {
            EquipPlayerWeapon(donor, item);
        }
        item = EntRefToEntIndex(itemRef);
        if (IsTabEquipItem(item) && GetPlayerWeaponSlot(donor, slot) == item
            && GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") == donor)
        {
            if (slot == 0)
            {
                L4D_SetReserveAmmo(donor, item, reserve);
            }
            return false;
        }
    }
    LogError("TAB direct equipment give failed; original item could not be restored (slot %d).", slot);
    return false;
}

// Check identity and ownership after every engine operation. Entity references
// include a serial number, so a recycled entity index cannot be picked up.
bool OwnsTabEquipRef(int client, int slot, int itemRef)
{
    int item = EntRefToEntIndex(itemRef);
    return IsTabEquipSurvivorReady(client) && IsTabEquipItem(item)
        && GetPlayerWeaponSlot(client, slot) == item
        && HasEntProp(item, Prop_Send, "m_hOwnerEntity")
        && GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") == client;
}

bool EquipDroppedTabEquipRef(int client, int slot, int itemRef)
{
    int item = EntRefToEntIndex(itemRef);
    if (!IsTabEquipSurvivorReady(client) || !IsTabEquipItem(item)
        || IsTabEquipItem(GetPlayerWeaponSlot(client, slot))
        || !HasEntProp(item, Prop_Send, "m_hOwnerEntity")
        || GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") != -1)
    {
        return false;
    }
    EquipPlayerWeapon(client, item);
    return OwnsTabEquipRef(client, slot, itemRef);
}

// Restore only the original entity, never a nearby item or a new copy.
bool RestoreTabEquipExchangeItem(int client, int slot, int itemRef, int reserve)
{
    if (!OwnsTabEquipRef(client, slot, itemRef)
        && !EquipDroppedTabEquipRef(client, slot, itemRef))
    {
        return false;
    }
    if (slot == 0)
    {
        L4D_SetReserveAmmo(client, EntRefToEntIndex(itemRef), reserve);
    }
    return true;
}

bool ExchangeTabEquipItems(int client, int bot, int slot, int heldItem, int botItem)
{
    if (!IsHumanClient(client) || !IsTabEquipBot(bot)
        || !IsTabEquipGivePair(client, bot)
        || slot < 0 || slot >= TAB_EQUIP_SLOT_COUNT
        || !IsTabEquipItem(heldItem) || !IsTabEquipItem(botItem)
        || heldItem == botItem)
    {
        return false;
    }

    int playerRef = EntIndexToEntRef(heldItem);
    int botRef = EntIndexToEntRef(botItem);
    if (!OwnsTabEquipRef(client, slot, playerRef)
        || !OwnsTabEquipRef(bot, slot, botRef))
    {
        return false;
    }
    // Snapshot the original names and item classnames before either drop.
    char playerName[MAX_NAME_LENGTH];
    char botName[MAX_NAME_LENGTH];
    char playerItemClassname[64];
    char botItemClassname[64];
    GetClientName(client, playerName, sizeof(playerName));
    GetClientName(bot, botName, sizeof(botName));
    GetEntityClassname(heldItem, playerItemClassname, sizeof(playerItemClassname));
    GetEntityClassname(botItem, botItemClassname, sizeof(botItemClassname));

    int playerUserId = GetClientUserId(client);
    int botUserId = GetClientUserId(bot);
    int playerReserve = slot == 0 ? L4D_GetReserveAmmo(client, heldItem) : 0;
    int botReserve = slot == 0 ? L4D_GetReserveAmmo(bot, botItem) : 0;

    // Both drops must succeed before either pickup. Perform the entire
    // exchange in this command, with no timer or ground proximity search.
    if (DropTabEquipItem(client, slot, heldItem) == playerRef
        && GetClientOfUserId(playerUserId) == client
        && GetClientOfUserId(botUserId) == bot
        && IsTabEquipGivePair(client, bot)
        && OwnsTabEquipRef(bot, slot, botRef)
        && DropTabEquipItem(bot, slot, EntRefToEntIndex(botRef)) == botRef
        && GetClientOfUserId(playerUserId) == client
        && GetClientOfUserId(botUserId) == bot
        && IsTabEquipGivePair(client, bot)
        && EquipDroppedTabEquipRef(client, slot, botRef)
        && GetClientOfUserId(playerUserId) == client
        && GetClientOfUserId(botUserId) == bot
        && IsTabEquipGivePair(client, bot)
        && EquipDroppedTabEquipRef(bot, slot, playerRef)
        && GetClientOfUserId(playerUserId) == client
        && GetClientOfUserId(botUserId) == bot
        && IsTabEquipGivePair(client, bot)
        && OwnsTabEquipRef(client, slot, botRef)
        && OwnsTabEquipRef(bot, slot, playerRef))
    {
        if (slot == 0)
        {
            // Clear the old ammo types before assigning the incoming reserves.
            // This also handles exchanges between weapons sharing an ammo type.
            L4D_SetReserveAmmo(client, EntRefToEntIndex(playerRef), 0);
            L4D_SetReserveAmmo(bot, EntRefToEntIndex(botRef), 0);
            L4D_SetReserveAmmo(client, EntRefToEntIndex(botRef), botReserve);
            L4D_SetReserveAmmo(bot, EntRefToEntIndex(playerRef), playerReserve);
        }
        FakeClientCommand(bot, "vocalize PlayerAlertGiveItem");
        // Report both completed legs, even when the classnames are identical.
        // Neither call changes inventory or causes another equipment action.
        AnnounceTabEquipGive(playerName, botName, playerItemClassname);
        AnnounceTabEquipGive(botName, playerName, botItemClassname);
        return true;
    }

    // Roll back a partial exchange: first release any swapped entity, then
    // try to return each original. Never displace unrelated items or create
    // replacements if the engine or another plugin has removed an entity.
    if (GetClientOfUserId(playerUserId) == client && OwnsTabEquipRef(client, slot, botRef))
    {
        DropTabEquipItem(client, slot, EntRefToEntIndex(botRef));
    }
    if (GetClientOfUserId(botUserId) == bot && OwnsTabEquipRef(bot, slot, playerRef))
    {
        DropTabEquipItem(bot, slot, EntRefToEntIndex(playerRef));
    }
    bool playerRestored = GetClientOfUserId(playerUserId) == client
        && RestoreTabEquipExchangeItem(client, slot, playerRef, playerReserve);
    bool botRestored = GetClientOfUserId(botUserId) == bot
        && RestoreTabEquipExchangeItem(bot, slot, botRef, botReserve);
    if (!playerRestored || !botRestored)
    {
        LogError("TAB equipment exchange failed; original items could not both be restored (slot %d).", slot);
    }
    return false;
}

void ShowTabEquipDropHelp(int client)
{
    if (!IsHumanClient(client))
    {
        return;
    }
    char code[16];
    GetClientLanguageCode(client, code, sizeof(code));
    if (StrEqual(code, "bp", false) || StrContains(code, "pt", false) == 0)
    {
        PrintToChat(client, "\x04[RBS TAB]\x01 Segure TAB e pressione o botão de empurrar para soltar o item em mãos.");
    }
    else if (StrContains(code, "es", false) == 0)
    {
        PrintToChat(client, "\x04[RBS TAB]\x01 Mantén TAB y pulsa el botón de empujar para soltar el objeto que tienes en las manos.");
    }
    else
    {
        PrintToChat(client, "\x04[RBS TAB]\x01 Hold TAB and press Shove to drop the item you're holding.");
    }
}

// Private hint controls for the human recipient.
void ShowTabEquipReceivedHelp(int recipient)
{
    if (!IsHumanClient(recipient))
    {
        return;
    }
    char code[16];
    GetClientLanguageCode(recipient, code, sizeof(code));
    if (StrEqual(code, "bp", false) || StrContains(code, "pt", false) == 0)
    {
        PrintHintText(recipient, "Para dar um item, mire em um sobrevivente, segure TAB e pressione o botão de empurrar.");
    }
    else if (StrContains(code, "es", false) == 0)
    {
        PrintHintText(recipient, "Para dar un objeto, apunta a un superviviente, mantén TAB y pulsa el botón de empujar.");
    }
    else
    {
        PrintHintText(recipient, "To give an item, aim at a survivor, hold TAB and press Shove.");
    }
}

bool IsWitchEntity(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }
    char classname[32];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, "witch") || StrEqual(classname, "witch_bride");
}

// Override the actual survivor's networked glow for this recipient only.
// No props, model copies, animation merging, or global glow writes.
void RefreshViewerGlows(int viewer)
{
    if (!g_bTabDown[viewer])
    {
        return;
    }

    for (int target = 1; target <= MaxClients; target++)
    {
        if (target == viewer || !IsTargetLifeValid(target) || GetClientTeam(target) != 2)
        {
            RemoveTabGlow(viewer, target);
            continue;
        }
        if (!HasEntProp(target, Prop_Send, "m_iGlowType")
            || !HasEntProp(target, Prop_Send, "m_nGlowRange")
            || !HasEntProp(target, Prop_Send, "m_glowColorOverride"))
        {
            RemoveTabGlow(viewer, target);
            continue;
        }

        int color = IsBlackWhiteSurvivor(target) ? TAB_GLOW_WHITE : TAB_GLOW_GREEN;
        if (g_iGlowColor[viewer][target] == 0)
        {
            // Force the real player into this viewer's snapshots while TAB
            // is held, even when the usual PVS would omit the survivor.
            SafeProxy_SetProp(target, "m_iGlowType", 3, viewer);
            SafeProxy_SetProp(target, "m_nGlowRange", TAB_GLOW_RANGE, viewer);
            if (HasEntProp(target, Prop_Send, "m_nGlowRangeMin"))
            {
                SafeProxy_SetProp(target, "m_nGlowRangeMin", 0, viewer);
            }
            if (HasEntProp(target, Prop_Send, "m_bFlashing"))
            {
                SafeProxy_SetProp(target, "m_bFlashing", 0, viewer);
            }
            SafeProxy_SetTransmit(target, SafeProxyTransmit_Force, viewer);
        }
        if (g_iGlowColor[viewer][target] != color)
        {
            SafeProxy_SetProp(target, "m_glowColorOverride", color, viewer);
            g_iGlowColor[viewer][target] = color;
        }
    }
}

void RemoveTabGlow(int viewer, int target)
{
    if (g_iGlowColor[viewer][target] == 0)
    {
        return;
    }
    g_iGlowColor[viewer][target] = 0;

    // SafeProxy also removes overrides automatically on entity removal,
    // recipient disconnect, plugin unload and map change.
    if (!IsClientConnected(viewer) || !IsClientInGame(target))
    {
        return;
    }

    // Remove only this plugin's overrides, never restore a stale snapshot
    // or write over Vocalize, Realism, or the game's actual glow values.
    SafeProxy_UnsetProp(target, "m_iGlowType", viewer);
    SafeProxy_UnsetProp(target, "m_nGlowRange", viewer);
    SafeProxy_UnsetProp(target, "m_glowColorOverride", viewer);
    if (HasEntProp(target, Prop_Send, "m_nGlowRangeMin"))
    {
        SafeProxy_UnsetProp(target, "m_nGlowRangeMin", viewer);
    }
    if (HasEntProp(target, Prop_Send, "m_bFlashing"))
    {
        SafeProxy_UnsetProp(target, "m_bFlashing", viewer);
    }
    SafeProxy_UnsetTransmit(target, viewer);
}

void ClearViewerGlows(int viewer)
{
    for (int target = 1; target <= MaxClients; target++)
    {
        RemoveTabGlow(viewer, target);
    }
}

void RemoveTargetGlows(int target)
{
    for (int viewer = 1; viewer <= MaxClients; viewer++)
    {
        RemoveTabGlow(viewer, target);
    }
}

void ClearAllTabGlows()
{
    for (int viewer = 1; viewer <= MaxClients; viewer++)
    {
        ClearViewerGlows(viewer);
    }
}

bool TraceLookRay(int client, int &entity, float hitPosition[3])
{
    float eyePosition[3];
    float eyeAngles[3];
    float lookDirection[3];
    float endPosition[3];

    GetClientEyePosition(client, eyePosition);
    GetClientEyeAngles(client, eyeAngles);
    GetAngleVectors(eyeAngles, lookDirection, NULL_VECTOR, NULL_VECTOR);

    endPosition[0] = eyePosition[0] + lookDirection[0] * TRACE_DISTANCE;
    endPosition[1] = eyePosition[1] + lookDirection[1] * TRACE_DISTANCE;
    endPosition[2] = eyePosition[2] + lookDirection[2] * TRACE_DISTANCE;

    Handle trace = TR_TraceRayFilterEx(
        eyePosition,
        endPosition,
        MASK_SHOT,
        RayType_EndPoint,
        TraceFilter_IgnoreViewer,
        client
    );

    bool didHit = TR_DidHit(trace);
    entity = -1;

    hitPosition[0] = endPosition[0];
    hitPosition[1] = endPosition[1];
    hitPosition[2] = endPosition[2];

    if (didHit)
    {
        entity = TR_GetEntityIndex(trace);
        TR_GetEndPosition(hitPosition, trace);
    }

    delete trace;
    return didHit;
}

int TraceLookHull(int client)
{
    float eyePosition[3];
    float eyeAngles[3];
    float lookDirection[3];
    float endPosition[3];

    GetClientEyePosition(client, eyePosition);
    GetClientEyeAngles(client, eyeAngles);
    GetAngleVectors(eyeAngles, lookDirection, NULL_VECTOR, NULL_VECTOR);

    endPosition[0] = eyePosition[0] + lookDirection[0] * TRACE_DISTANCE;
    endPosition[1] = eyePosition[1] + lookDirection[1] * TRACE_DISTANCE;
    endPosition[2] = eyePosition[2] + lookDirection[2] * TRACE_DISTANCE;

    float mins[3];
    float maxs[3];

    mins[0] = -TRACE_HULL_SIZE;
    mins[1] = -TRACE_HULL_SIZE;
    mins[2] = -TRACE_HULL_SIZE;

    maxs[0] = TRACE_HULL_SIZE;
    maxs[1] = TRACE_HULL_SIZE;
    maxs[2] = TRACE_HULL_SIZE;

    Handle trace = TR_TraceHullFilterEx(
        eyePosition,
        endPosition,
        mins,
        maxs,
        MASK_SHOT,
        TraceFilter_IgnoreViewer,
        client
    );

    int entity = -1;

    if (TR_DidHit(trace))
    {
        entity = TR_GetEntityIndex(trace);
    }

    delete trace;
    return entity;
}

bool HasClearViewToPlayer(int viewer, int target)
{
    float eyePosition[3];
    GetClientEyePosition(viewer, eyePosition);

    // Try several points on the target. This lets partially visible players
    // count as visible instead of requiring one exact chest point.
    float targetPoints[3][3];

    GetClientEyePosition(target, targetPoints[0]);

    GetClientAbsOrigin(target, targetPoints[1]);
    targetPoints[1][2] += 40.0;

    GetClientAbsOrigin(target, targetPoints[2]);
    targetPoints[2][2] += 20.0;

    for (int i = 0; i < 3; i++)
    {
        Handle trace = TR_TraceRayFilterEx(
            eyePosition,
            targetPoints[i],
            MASK_SHOT,
            RayType_EndPoint,
            TraceFilter_IgnoreViewer,
            viewer
        );

        bool clear = true;

        if (TR_DidHit(trace))
        {
            int hitEntity = TR_GetEntityIndex(trace);
            float fraction = TR_GetFraction(trace);

            clear = (hitEntity == target || fraction >= 0.98);
        }

        delete trace;

        if (clear)
        {
            return true;
        }
    }

    return false;
}

public bool TraceFilter_IgnoreViewer(int entity, int contentsMask, any data)
{
    if (entity == data)
    {
        return false;
    }
    return true;
}

bool IsHumanClient(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

bool IsTargetLifeValid(int target)
{
    if (target < 1
        || target > MaxClients
        || !IsClientInGame(target)
        || g_bTargetDead[target]
        || !IsPlayerAlive(target))
    {
        return false;
    }

    if (HasEntProp(target, Prop_Send, "m_lifeState")
        && GetEntProp(target, Prop_Send, "m_lifeState") != 0)
    {
        return false;
    }

    return true;
}

bool IsBlackWhiteSurvivor(int client)
{
    return client >= 1 && client <= MaxClients && IsClientInGame(client)
        && IsPlayerAlive(client) && GetClientTeam(client) == 2
        && L4D_IsPlayerOnThirdStrike(client);
}

int GetClientPingMilliseconds(int client)
{
    int ping = RBSPData_GetPing(client);
    return ping == RBS_PDATA_PING_UNAVAILABLE ? 0 : ping;
}

void BuildDashSeparator(int length, char[] buffer, int maxlen)
{
    if (maxlen <= 0)
    {
        return;
    }

    if (length < 1)
    {
        buffer[0] = '\0';
        return;
    }

    if (length >= maxlen)
    {
        length = maxlen - 1;
    }

    for (int index = 0; index < length; index++)
    {
        buffer[index] = '-';
    }

    buffer[length] = '\0';
}

bool RosterPlayerComesBefore(
    int firstPlayer,
    bool firstMember,
    int firstRank,
    int secondPlayer,
    bool secondMember,
    int secondRank)
{
    if (firstMember != secondMember)
    {
        return firstMember;
    }

    if (firstMember && firstRank != secondRank)
    {
        return firstRank < secondRank;
    }

    char firstName[MAX_NAME_LENGTH];
    char secondName[MAX_NAME_LENGTH];

    GetClientName(firstPlayer, firstName, sizeof(firstName));
    GetClientName(secondPlayer, secondName, sizeof(secondName));

    int nameOrder = strcmp(firstName, secondName, false);
    if (nameOrder != 0)
    {
        return nameOrder < 0;
    }

    return firstPlayer < secondPlayer;
}

void GetClientLanguageCode(int client, char[] buffer, int maxlen)
{
    int language = GetClientLanguage(client);

    char languageName[64];
    GetLanguageInfo(
        language,
        buffer,
        maxlen,
        languageName,
        sizeof(languageName)
    );
}

void GetClientSteam2Id(int client, char[] buffer, int maxlen)
{
    if (client >= 1
        && client <= MaxClients
        && IsClientConnected(client)
        && !IsFakeClient(client)
        && GetClientAuthId(client, AuthId_Steam2, buffer, maxlen, false)
        && buffer[0] != '\0')
    {
        return;
    }

    strcopy(buffer, maxlen, "STEAM_ID_PENDING");
}

void FormatMemberRankText(int rank, char[] buffer, int maxlen)
{
    if (rank == RBS_PDATA_RANK_UNAVAILABLE)
    {
        buffer[0] = '\0';
        return;
    }

    Format(buffer, maxlen, "\x04#%d\x01 ", rank);
}

void ShowPlayersInGame(int recipient)
{
    if (!IsHumanClient(recipient))
    {
        return;
    }

    char separator[MAX_ROSTER_MESSAGE];
    BuildDashSeparator(
        PLAYER_LIST_SEPARATOR_LENGTH,
        separator,
        sizeof(separator)
    );

    int players[MAXPLAYERS + 1];
    bool members[MAXPLAYERS + 1];
    int ranks[MAXPLAYERS + 1];
    int playerCount = 0;

    for (int player = 1; player <= MaxClients; player++)
    {
        if (!IsHumanClient(player))
        {
            continue;
        }

        players[playerCount] = player;
        members[playerCount] = RBSPData_IsMember(player);
        ranks[playerCount] = members[playerCount]
            ? RBSPData_GetRank(player)
            : RBS_PDATA_RANK_UNAVAILABLE;

        playerCount++;
    }

    for (int first = 0; first < playerCount - 1; first++)
    {
        for (int second = first + 1; second < playerCount; second++)
        {
            if (!RosterPlayerComesBefore(
                    players[second],
                    members[second],
                    ranks[second],
                    players[first],
                    members[first],
                    ranks[first]))
            {
                continue;
            }

            int playerSwap = players[first];
            players[first] = players[second];
            players[second] = playerSwap;

            bool memberSwap = members[first];
            members[first] = members[second];
            members[second] = memberSwap;

            int rankSwap = ranks[first];
            ranks[first] = ranks[second];
            ranks[second] = rankSwap;
        }
    }

    CPrintToChat(recipient, "\x05%s\x01", separator);

    for (int index = 0; index < playerCount; index++)
    {
        int player = players[index];
        int ping = GetClientPingMilliseconds(player);

        char languageCode[16];
        GetClientLanguageCode(player, languageCode, sizeof(languageCode));

        char steamId[32];
        GetClientSteam2Id(player, steamId, sizeof(steamId));

        char rankText[16];
        char pointsText[32];
        char pointsSeparator[2];

        if (members[index])
        {
            FormatMemberRankText(ranks[index], rankText, sizeof(rankText));
            Format(pointsText, sizeof(pointsText), "(%dpts)", RBSPData_GetPoints(player));
            strcopy(pointsSeparator, sizeof(pointsSeparator), " ");
        }
        else
        {
            rankText[0] = '\0';
            pointsText[0] = '\0';
            pointsSeparator[0] = '\0';
        }

        CPrintToChatEx(
            recipient,
            player,
            "%s{teamcolor}%N {default}%dms \x05%s\x01 %s%s\x05%s\x01",
            rankText,
            player,
            ping,
            languageCode,
            steamId,
            pointsSeparator,
            pointsText
        );
    }

    CPrintToChat(recipient, "\x05%s\x01", separator);
}

public Action Command_TabDebug(int client, int args)
{
    g_bDebug = !g_bDebug;

    if (client > 0)
    {
        ReplyToCommand(
            client,
            "[RBS TAB DEBUG] Debug %s.",
            g_bDebug ? "enabled" : "disabled"
        );
    }

    PrintToServer(
        "[RBS TAB DEBUG] Debug %s.",
        g_bDebug ? "enabled" : "disabled"
    );

    return Plugin_Handled;
}

void DebugLog(const char[] format, any ...)
{
    if (!g_bDebug)
    {
        return;
    }

    char buffer[256];
    VFormat(buffer, sizeof(buffer), format, 2);
    PrintToServer("[RBS TAB] %s", buffer);
}

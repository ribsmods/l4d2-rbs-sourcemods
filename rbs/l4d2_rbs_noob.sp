/**
 * l4d2_rbs_noob
 * Version 1.0.17
 * Author: ribs
 *
 * 1.0.17
 * - Split player-facing localization into one language array per message type.
 * - Removed the combined NoobMessage enum and g_sNoobMessage message matrix.
 *
 * 1.0.15
 * - Reworded spent-grace notices to "You already claimed..." and names the requested item being searched on the map.
 * - Renamed the medkit-slot grace label from "backpack item" to "backpack".
 *
 * 1.0.13
 * - Added sm_noob ammo to refill the current primary weapon to full reserve ammo.
 * - Ammo refill has its own five-minute cooldown, reset with normal NOOB state.
 *
 * 1.0.12
 * - Resolves melee spawn types from m_ModelName when m_strMapSetScriptName is still empty.
 * - Falls back to the map MeleeWeapons string table for unresolved weapon_melee_spawn entities.
 *
 * 1.0.11
 * - Fixed melee map discovery to scan weapon_melee and weapon_melee_spawn by classname.
 * - Generic melee no longer depends on L4D2WeaponId_Melee for map spawn entities.
 *
 * 1.0.10
 * - Invalid item buckets now fail silently; the controlled L4D2 classname list is expected to resolve valid slots.
 *
 * 1.0.9
 * - Removed redundant map-entity slot re-resolution after an exact weapon-ID match.
 * - Uses Left4DHooks team/weapon-slot constants instead of local magic values.
 * - Uses L4D2IWA_ClipSize instead of a hardcoded weapon clip-size table.
 * - Audited stale messages/helpers from the recent slot/replacement refactors.
 *
 * 1.0.8
 * - Removed the stale player-facing invalid item-slot message.
 * - Invalid weapon bucket resolution is now console-only debug output.
 *
 * 1.0.7
 * - Simplified slot replacement: an empty survivor slot is normal and never blocks a give.
 * - Existing slot weapons are dropped only when present; the new item is always given/equipped afterward.
 * - Removed dropped-weapon restore and post-equip inventory verification from NOOB transfers.
 *
 * 1.0.6
 * - Added player-facing localization using each client's current SourceMod language.
 * - Supports English by default, Brazilian Portuguese (bp/pt*) and Spanish (es*).
 * - Localized NOOB messages, item names/plurals and known melee display names.
 *
 * 1.0.5
 * - Removed manually maintained weapon-ID and inventory-slot tables.
 * - Weapon IDs are resolved from the real classname through Left4DHooks.
 * - Inventory slots are read from the weapon database with L4D2IWA_Bucket.
 * - Console resolved names are derived from the real classname.
 *
 * 1.0.4
 * - Simplified item matching to use only the real L4D2 weapon classnames.
 * - Classname underscores are removed at runtime and the request is matched as
 *   a plain substring; the first classname match wins.
 *
 * 1.0.3
 * - Fixed fuzzy item matching so aliases cannot match across alias boundaries.
 *   Example: "awp" no longer falsely matches chainsaw through "saw" + "pochita".
 *
 * 1.0.2
 * - Tank kills now reset all NOOB player state exactly like a new round,
 *   including both per-slot grace and five-minute cooldowns.
 *
 * 1.0.1
 * - Matched RBS chat formatting with the multicolors header/highlight style.
 * - Resets per-slot grace for all players whenever a Tank is killed.
 *
 * 1.0.0
 * - Initial release.
 * - Adds sm_noob with first-match fuzzy item names.
 * - Gives one free item per player/inventory slot each round.
 * - After grace is used, transfers real map resources with a five-minute
 *   cooldown per player/inventory slot.
 * - Adds map-aware melee handling and full reserve ammo for firearms.
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <multicolors>
#include <left4dhooks>

#define PLUGIN_VERSION "1.0.19"

#define TRACKED_SLOT_COUNT L4D_WEAPON_SLOT_CARRIED

#define MAP_COOLDOWN_SECONDS 300.0
#define RESERVE_AMMO_DELAY   0.2

#define M60_FULL_RESERVE_AMMO 500
#define GL_FULL_RESERVE_AMMO  50
#define CHAINSAW_FULL_FUEL    30

#define SPAWNFLAG_INFINITE_ITEM (1 << 3)

#define MAX_NOOB_MESSAGE 256
#define MAX_ITEM_TEXT    64

enum NoobLanguage
{
    Language_English = 0,
    Language_Portuguese,
    Language_Spanish,
    Language_Count
};


static const char g_sItemClass[][] =
{
    "weapon_pistol",
    "weapon_smg",
    "weapon_pumpshotgun",
    "weapon_autoshotgun",
    "weapon_rifle",
    "weapon_hunting_rifle",
    "weapon_smg_silenced",
    "weapon_shotgun_chrome",
    "weapon_rifle_desert",
    "weapon_sniper_military",
    "weapon_shotgun_spas",
    "weapon_first_aid_kit",
    "weapon_molotov",
    "weapon_pipe_bomb",
    "weapon_pain_pills",
    "weapon_melee",
    "weapon_chainsaw",
    "weapon_grenade_launcher",
    "weapon_adrenaline",
    "weapon_defibrillator",
    "weapon_vomitjar",
    "weapon_rifle_ak47",
    "weapon_upgradepack_incendiary",
    "weapon_upgradepack_explosive",
    "weapon_pistol_magnum",
    "weapon_smg_mp5",
    "weapon_rifle_sg552",
    "weapon_sniper_awp",
    "weapon_sniper_scout",
    "weapon_rifle_m60"
};

static const char g_sItemName[][Language_Count][MAX_ITEM_TEXT] =
{
    { "pistol", "pistola", "pistola" },
    { "SMG", "SMG", "SMG" },
    { "pump shotgun", "escopeta pump", "escopeta de corredera" },
    { "auto shotgun", "escopeta automática", "escopeta automática" },
    { "M16", "M16", "M16" },
    { "hunting rifle", "rifle de caça", "rifle de caza" },
    { "silenced SMG", "SMG com silenciador", "SMG con silenciador" },
    { "chrome shotgun", "escopeta cromada", "escopeta cromada" },
    { "desert rifle", "rifle Desert", "rifle Desert" },
    { "military sniper", "sniper militar", "francotirador militar" },
    { "SPAS shotgun", "escopeta SPAS", "escopeta SPAS" },
    { "first aid kit", "kit médico", "botiquín" },
    { "molotov", "molotov", "molotov" },
    { "pipe bomb", "bomba caseira", "bomba casera" },
    { "pain pills", "comprimidos", "píldoras" },
    { "melee weapon", "arma corpo a corpo", "arma cuerpo a cuerpo" },
    { "chainsaw", "motosserra", "motosierra" },
    { "grenade launcher", "lança-granadas", "lanzagranadas" },
    { "adrenaline", "adrenalina", "adrenalina" },
    { "defibrillator", "desfibrilador", "desfibrilador" },
    { "bile jar", "frasco de bile", "frasco de bilis" },
    { "AK-47", "AK-47", "AK-47" },
    { "incendiary ammo pack", "pacote de munição incendiária", "paquete de munición incendiaria" },
    { "explosive ammo pack", "pacote de munição explosiva", "paquete de munición explosiva" },
    { "magnum", "magnum", "magnum" },
    { "MP5", "MP5", "MP5" },
    { "SG552", "SG552", "SG552" },
    { "AWP", "AWP", "AWP" },
    { "Scout", "Scout", "Scout" },
    { "M60", "M60", "M60" }
};

static const char g_sItemPlural[][Language_Count][MAX_ITEM_TEXT] =
{
    { "pistols", "pistolas", "pistolas" },
    { "SMGs", "SMGs", "SMGs" },
    { "pump shotguns", "escopetas pump", "escopetas de corredera" },
    { "auto shotguns", "escopetas automáticas", "escopetas automáticas" },
    { "M16s", "M16s", "M16s" },
    { "hunting rifles", "rifles de caça", "rifles de caza" },
    { "silenced SMGs", "SMGs com silenciador", "SMGs con silenciador" },
    { "chrome shotguns", "escopetas cromadas", "escopetas cromadas" },
    { "desert rifles", "rifles Desert", "rifles Desert" },
    { "military snipers", "snipers militares", "francotiradores militares" },
    { "SPAS shotguns", "escopetas SPAS", "escopetas SPAS" },
    { "first aid kits", "kits médicos", "botiquines" },
    { "molotovs", "molotovs", "molotovs" },
    { "pipe bombs", "bombas caseiras", "bombas caseras" },
    { "pain pills", "comprimidos", "píldoras" },
    { "melee weapons", "armas corpo a corpo", "armas cuerpo a cuerpo" },
    { "chainsaws", "motosserras", "motosierras" },
    { "grenade launchers", "lança-granadas", "lanzagranadas" },
    { "adrenaline shots", "doses de adrenalina", "dosis de adrenalina" },
    { "defibrillators", "desfibriladores", "desfibriladores" },
    { "bile jars", "frascos de bile", "frascos de bilis" },
    { "AK-47s", "AK-47s", "AK-47s" },
    { "incendiary ammo packs", "pacotes de munição incendiária", "paquetes de munición incendiaria" },
    { "explosive ammo packs", "pacotes de munição explosiva", "paquetes de munición explosiva" },
    { "magnums", "magnums", "magnums" },
    { "MP5s", "MP5s", "MP5s" },
    { "SG552s", "SG552s", "SG552s" },
    { "AWPs", "AWPs", "AWPs" },
    { "Scouts", "Scouts", "Scouts" },
    { "M60s", "M60s", "M60s" }
};

static const char g_sItemGrantTextEnglish[][MAX_ITEM_TEXT] =
{
    "a pistol",
    "an SMG",
    "a pump shotgun",
    "an auto shotgun",
    "an M16",
    "a hunting rifle",
    "a silenced SMG",
    "a chrome shotgun",
    "a desert rifle",
    "a military sniper",
    "a SPAS shotgun",
    "a first aid kit",
    "a molotov",
    "a pipe bomb",
    "some pain pills",
    "a melee weapon",
    "a chainsaw",
    "a grenade launcher",
    "some adrenaline",
    "a defibrillator",
    "a bile jar",
    "an AK-47",
    "an incendiary ammo pack",
    "an explosive ammo pack",
    "a magnum",
    "an MP5",
    "an SG552",
    "an AWP",
    "a Scout",
    "an M60"
};

static const char g_sMessageUsage[Language_Count][MAX_NOOB_MESSAGE] =
{ "Usage: \x03sm_noob <item>\x01", "Uso: \x03sm_noob <item>\x01", "Uso: \x03sm_noob <item>\x01" };

static const char g_sMessageNoMatch[Language_Count][MAX_NOOB_MESSAGE] =
{ "No item matches \x03\"%s\"\x01.", "Nenhum item corresponde a \x03\"%s\"\x01.", "Ningún objeto coincide con \x03\"%s\"\x01." };

static const char g_sMessageGiveFailed[Language_Count][MAX_NOOB_MESSAGE] =
{ "Could not give you \x03%s\x01.", "Não foi possível dar \x03%s\x01 para você.", "No se pudo darte \x03%s\x01." };

static const char g_sMessageGotFree[Language_Count][MAX_NOOB_MESSAGE] =
{ "You got \x03%s\x01 for free!", "Você recebeu \x03%s\x01 de graça!", "¡Recibiste \x03%s\x01 gratis!" };

static const char g_sMessageGot[Language_Count][MAX_NOOB_MESSAGE] =
{ "You got \x03%s\x01!", "Você recebeu \x03%s\x01!", "¡Recibiste \x03%s\x01!" };

static const char g_sMessageNoMap[Language_Count][MAX_NOOB_MESSAGE] =
{ "There is no \x03%s\x01 on the map. Finish the round or kill a Tank to get a new free claim.", "Não há \x03%s\x01 no mapa. Termine a rodada ou mate um Tank para ganhar uma nova chance grátis.", "No hay \x03%s\x01 en el mapa. Termina la ronda o mata a un Tank para obtener una nueva oportunidad gratis." };

static const char g_sMessageRemainingNone[Language_Count][MAX_NOOB_MESSAGE] =
{ "There are no more \x03%s\x01 on the map.", "Não há mais \x03%s\x01 no mapa.", "No quedan más \x03%s\x01 en el mapa." };

static const char g_sMessageRemainingCount[Language_Count][MAX_NOOB_MESSAGE] =
{ "There are \x05%d\x01 more \x03%s\x01 on the map.", "Há mais \x05%d\x01 \x03%s\x01 no mapa.", "Quedan \x05%d\x01 \x03%s\x01 más en el mapa." };

static const char g_sMessageCooldownSeconds[Language_Count][MAX_NOOB_MESSAGE] =
{ "Wait for \x05%d seconds\x01 to get another \x03%s\x01.", "Espere \x05%d segundos\x01 para pedir \x03%s\x01 novamente.", "Espera \x05%d segundos\x01 para pedir \x03%s\x01 de nuevo." };

static const char g_sMessageCooldownMinutes[Language_Count][MAX_NOOB_MESSAGE] =
{ "Wait for \x05%d minutes\x01 to get another \x03%s\x01.", "Espere \x05%d minutos\x01 para pedir \x03%s\x01 novamente.", "Espera \x05%d minutos\x01 para pedir \x03%s\x01 de nuevo." };

static const char g_sMessageGraceUsedPrimary[Language_Count][MAX_NOOB_MESSAGE] =
{ "You already claimed your free \x03primary weapon\x01. Checking the map for \x03%s\x01.", "Você já resgatou sua \x03arma primária\x01 grátis. Procurando \x03%s\x01 no mapa.", "Ya reclamaste tu \x03arma primaria\x01 gratis. Buscando \x03%s\x01 en el mapa." };

static const char g_sMessageGraceUsedSecondary[Language_Count][MAX_NOOB_MESSAGE] =
{ "You already claimed your free \x03secondary weapon\x01. Checking the map for \x03%s\x01.", "Você já resgatou sua \x03arma secundária\x01 grátis. Procurando \x03%s\x01 no mapa.", "Ya reclamaste tu \x03arma secundaria\x01 gratis. Buscando \x03%s\x01 en el mapa." };

static const char g_sMessageGraceUsedThrowable[Language_Count][MAX_NOOB_MESSAGE] =
{ "You already claimed your free \x03throwable\x01. Checking the map for \x03%s\x01.", "Você já resgatou seu \x03arremessável\x01 grátis. Procurando \x03%s\x01 no mapa.", "Ya reclamaste tu \x03arrojadizo\x01 gratis. Buscando \x03%s\x01 en el mapa." };

static const char g_sMessageGraceUsedBackpack[Language_Count][MAX_NOOB_MESSAGE] =
{ "You already claimed your free \x03backpack\x01. Checking the map for \x03%s\x01.", "Você já resgatou sua \x03mochila\x01 grátis. Procurando \x03%s\x01 no mapa.", "Ya reclamaste tu \x03mochila\x01 gratis. Buscando \x03%s\x01 en el mapa." };

static const char g_sMessageGraceUsedPills[Language_Count][MAX_NOOB_MESSAGE] =
{ "You already claimed your free \x03pills/adrenaline\x01. Checking the map for \x03%s\x01.", "Você já resgatou seus \x03comprimidos/adrenalina\x01 grátis. Procurando \x03%s\x01 no mapa.", "Ya reclamaste tus \x03píldoras/adrenalina\x01 gratis. Buscando \x03%s\x01 en el mapa." };

static const char g_sMessageGotAmmo[Language_Count][MAX_NOOB_MESSAGE] =
{ "You got \x03ammo\x01!", "Você recebeu \x03munição\x01!", "¡Recibiste \x03munición\x01!" };

static const char g_sMessageNoPrimaryWeapon[Language_Count][MAX_NOOB_MESSAGE] =
{ "You do not have a primary weapon to refill.", "Você não tem uma arma primária para reabastecer.", "No tienes un arma primaria para reabastecer." };

static const char g_sMessageAmmoCooldownSeconds[Language_Count][MAX_NOOB_MESSAGE] =
{ "Wait for \x05%d seconds\x01 to get \x03ammo\x01 again.", "Espere \x05%d segundos\x01 para receber \x03munição\x01 novamente.", "Espera \x05%d segundos\x01 para recibir \x03munición\x01 de nuevo." };

static const char g_sMessageAmmoCooldownMinutes[Language_Count][MAX_NOOB_MESSAGE] =
{ "Wait for \x05%d minutes\x01 to get \x03ammo\x01 again.", "Espere \x05%d minutos\x01 para receber \x03munição\x01 novamente.", "Espera \x05%d minutos\x01 para recibir \x03munición\x01 de nuevo." };







bool  g_bGraceUsed[MAXPLAYERS + 1][TRACKED_SLOT_COUNT];
float g_fCooldownUntil[MAXPLAYERS + 1][TRACKED_SLOT_COUNT];
float g_fAmmoCooldownUntil[MAXPLAYERS + 1];


public Plugin myinfo =
{
    name = "l4d2_rbs_noob",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};


public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errMax, "l4d2_rbs_noob only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}


public void OnPluginStart()
{
    RegConsoleCmd("sm_noob", Command_Noob, "Request an item.");

    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("tank_killed", Event_TankKilled, EventHookMode_PostNoCopy);

    ResetAllPlayerState();
}


public void OnMapStart()
{
    ResetAllPlayerState();
}


public void OnClientPutInServer(int client)
{
    ResetPlayerState(client);
}


public void OnClientDisconnect(int client)
{
    ResetPlayerState(client);
}


public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ResetAllPlayerState();
}


public void Event_TankKilled(Event event, const char[] name, bool dontBroadcast)
{
    ResetAllPlayerState();
    PrintToServer("[RBS NOOB] Tank killed. Grace and cooldowns reset for all players.");
}


public Action Command_Noob(int client, int args)
{
    if (!IsAliveSurvivor(client))
    {
        return Plugin_Handled;
    }

    char rawRequest[128];
    GetCmdArgString(rawRequest, sizeof(rawRequest));
    TrimString(rawRequest);

    if (rawRequest[0] == '\0')
    {
        PrintLocalizedMessage(client, g_sMessageUsage);
        PrintToServer("[RBS NOOB] %N used \"sm_noob\" NO MATCH", client);
        return Plugin_Handled;
    }

    char normalizedRequest[128];
    NormalizeSearchText(rawRequest, normalizedRequest, sizeof(normalizedRequest));

    if (StrEqual(normalizedRequest, "ammo", false))
    {
        HandleAmmoRequest(client, rawRequest);
        return Plugin_Handled;
    }

    int itemIndex = ResolveRequestedItem(rawRequest);
    if (itemIndex == -1)
    {
        PrintLocalizedMessage(client, g_sMessageNoMatch, rawRequest);
        PrintToServer("[RBS NOOB] %N used \"sm_noob %s\" NO MATCH", client, rawRequest);
        return Plugin_Handled;
    }

    if (StrEqual(g_sItemClass[itemIndex], "weapon_melee", false))
    {
        HandleMeleeRequest(client, rawRequest, itemIndex);
        return Plugin_Handled;
    }

    HandleNormalRequest(client, rawRequest, itemIndex);
    return Plugin_Handled;
}


void HandleAmmoRequest(int client, const char[] rawRequest)
{
    float remaining = g_fAmmoCooldownUntil[client] - GetGameTime();
    if (remaining > 0.0)
    {
        PrintAmmoCooldownMessage(client, remaining);
        PrintToServer(
            "[RBS NOOB] %N used \"sm_noob %s\" resolved \"ammo\" DENIED (cooldown: %d seconds)",
            client,
            rawRequest,
            RoundToCeil(remaining)
        );
        return;
    }

    int weapon = GetPlayerWeaponSlot(client, L4D_WEAPON_SLOT_PRIMARY);
    if (weapon == -1 || weapon <= MaxClients || !IsValidEntity(weapon))
    {
        PrintLocalizedMessage(client, g_sMessageNoPrimaryWeapon);
        PrintToServer(
            "[RBS NOOB] %N used \"sm_noob %s\" resolved \"ammo\" DENIED (no primary weapon)",
            client,
            rawRequest
        );
        return;
    }

    FillFullPrimaryReserveAmmo(client, weapon);
    QueueFullPrimaryReserveAmmo(client, weapon);

    g_fAmmoCooldownUntil[client] = GetGameTime() + MAP_COOLDOWN_SECONDS;

    PrintLocalizedMessage(client, g_sMessageGotAmmo);
    PrintToServer(
        "[RBS NOOB] %N used \"sm_noob %s\" resolved \"ammo\" AMMO",
        client,
        rawRequest
    );
}


void HandleNormalRequest(int client, const char[] rawRequest, int itemIndex)
{
    int slot = GetItemSlot(itemIndex);

    char logName[64];
    GetItemLogName(itemIndex, logName, sizeof(logName));

    if (slot < 0 || slot >= TRACKED_SLOT_COUNT)
    {
        return;
    }

    // Grace always has first priority. It does not inspect the map and does not
    // start the map cooldown.
    if (!g_bGraceUsed[client][slot])
    {
        int weapon = GiveFreshItem(client, itemIndex, slot);
        if (weapon == -1)
        {
            PrintLocalizedItemMessage(client, g_sMessageGiveFailed, itemIndex, true);
            PrintToServer(
                "[RBS NOOB] %N used \"sm_noob %s\" resolved \"%s\" DENIED (give failed)",
                client,
                rawRequest,
                logName
            );
            return;
        }

        g_bGraceUsed[client][slot] = true;

        PrintLocalizedItemMessage(client, g_sMessageGotFree, itemIndex, true);
        PrintToServer(
            "[RBS NOOB] %N used \"sm_noob %s\" resolved \"%s\" FREE",
            client,
            rawRequest,
            logName
        );
        return;
    }

    PrintGraceUsedMessage(client, slot, itemIndex);

    // After grace is gone, map existence is checked before cooldown.
    int mapEntity = FindFirstMapItem(itemIndex);
    if (mapEntity == -1)
    {
        PrintNoMapMessage(client, itemIndex);
        PrintToServer(
            "[RBS NOOB] %N used \"sm_noob %s\" resolved \"%s\" DENIED (no item on map)",
            client,
            rawRequest,
            logName
        );
        return;
    }

    float remaining = GetCooldownRemaining(client, slot);
    if (remaining > 0.0)
    {
        PrintCooldownMessage(client, itemIndex, remaining);
        PrintToServer(
            "[RBS NOOB] %N used \"sm_noob %s\" resolved \"%s\" DENIED (cooldown: %d seconds)",
            client,
            rawRequest,
            logName,
            RoundToCeil(remaining)
        );
        return;
    }

    int weapon = TransferMapItemToPlayer(client, itemIndex, mapEntity, slot);
    if (weapon == -1)
    {
        PrintLocalizedItemMessage(client, g_sMessageGiveFailed, itemIndex, true);
        PrintToServer(
            "[RBS NOOB] %N used \"sm_noob %s\" resolved \"%s\" DENIED (transfer failed)",
            client,
            rawRequest,
            logName
        );
        return;
    }

    StartCooldown(client, slot);

    int remainingItems = CountMapItems(itemIndex);

    PrintLocalizedItemMessage(client, g_sMessageGot, itemIndex, true);
    PrintRemainingCount(client, itemIndex, remainingItems);

    PrintToServer(
        "[RBS NOOB] %N used \"sm_noob %s\" resolved \"%s\" MAP ITEM (%d remaining)",
        client,
        rawRequest,
        logName,
        remainingItems
    );
}


void HandleMeleeRequest(int client, const char[] rawRequest, int itemIndex)
{
    int slot = L4D_WEAPON_SLOT_SECONDARY;

    char meleeScript[32];
    int mapEntity = FindFirstMapMelee(meleeScript, sizeof(meleeScript));

    // Melee grace still has first priority, but unlike named items it needs a
    // map melee to discover which script should be copied.
    if (!g_bGraceUsed[client][slot])
    {
        if (mapEntity == -1)
        {
            PrintLocalizedItemMessage(client, g_sMessageNoMap, itemIndex, false);
            PrintToServer(
                "[RBS NOOB] %N used \"sm_noob %s\" resolved \"melee\" DENIED (no melee on map)",
                client,
                rawRequest
            );
            return;
        }

        int melee = GiveMeleeCopy(client, meleeScript);
        if (melee == -1)
        {
            PrintLocalizedItemMessage(client, g_sMessageGiveFailed, itemIndex, true);
            PrintToServer(
                "[RBS NOOB] %N used \"sm_noob %s\" resolved \"%s\" DENIED (give failed)",
                client,
                rawRequest,
                meleeScript
            );
            return;
        }

        g_bGraceUsed[client][slot] = true;

        NoobLanguage language = GetNoobLanguage(client);

        char displayName[48];
        GetMeleeDisplayName(meleeScript, language, displayName, sizeof(displayName));

        char grantText[64];
        FormatMeleeGrantText(displayName, language, grantText, sizeof(grantText));

        PrintLocalizedMessage(client, g_sMessageGotFree, grantText);
        PrintToServer(
            "[RBS NOOB] %N used \"sm_noob %s\" resolved \"%s\" FREE",
            client,
            rawRequest,
            meleeScript
        );
        return;
    }

    PrintGraceUsedMessage(client, slot, itemIndex);

    // Grace is gone: require a real grounded melee before checking cooldown.
    if (mapEntity == -1)
    {
        PrintLocalizedItemMessage(client, g_sMessageNoMap, itemIndex, false);
        PrintToServer(
            "[RBS NOOB] %N used \"sm_noob %s\" resolved \"melee\" DENIED (no melee on map)",
            client,
            rawRequest
        );
        return;
    }

    float remaining = GetCooldownRemaining(client, slot);
    if (remaining > 0.0)
    {
        PrintCooldownMessage(client, itemIndex, remaining);
        PrintToServer(
            "[RBS NOOB] %N used \"sm_noob %s\" resolved \"%s\" DENIED (cooldown: %d seconds)",
            client,
            rawRequest,
            meleeScript,
            RoundToCeil(remaining)
        );
        return;
    }

    int melee = TransferMapMeleeToPlayer(client, mapEntity, meleeScript);
    if (melee == -1)
    {
        PrintLocalizedItemMessage(client, g_sMessageGiveFailed, itemIndex, true);
        PrintToServer(
            "[RBS NOOB] %N used \"sm_noob %s\" resolved \"%s\" DENIED (transfer failed)",
            client,
            rawRequest,
            meleeScript
        );
        return;
    }

    StartCooldown(client, slot);

    NoobLanguage language = GetNoobLanguage(client);

    char displayName[48];
    GetMeleeDisplayName(meleeScript, language, displayName, sizeof(displayName));

    char grantText[64];
    FormatMeleeGrantText(displayName, language, grantText, sizeof(grantText));

    int remainingMelee = CountMapMelee();

    PrintLocalizedMessage(client, g_sMessageGot, grantText);
    PrintRemainingCount(client, itemIndex, remainingMelee);

    PrintToServer(
        "[RBS NOOB] %N used \"sm_noob %s\" resolved \"%s\" MAP ITEM (%d remaining)",
        client,
        rawRequest,
        meleeScript,
        remainingMelee
    );
}



L4D2WeaponId GetItemWeaponId(int itemIndex)
{
    if (itemIndex < 0 || itemIndex >= sizeof(g_sItemClass))
    {
        return L4D2WeaponId_None;
    }

    return L4D2_GetWeaponIdByWeaponName(g_sItemClass[itemIndex]);
}


int GetItemSlot(int itemIndex)
{
    if (itemIndex < 0 || itemIndex >= sizeof(g_sItemClass))
    {
        return -1;
    }

    return L4D2_GetIntWeaponAttribute(g_sItemClass[itemIndex], L4D2IWA_Bucket);
}


void GetItemLogName(int itemIndex, char[] output, int maxLength)
{
    output[0] = '\0';

    if (itemIndex < 0 || itemIndex >= sizeof(g_sItemClass))
    {
        return;
    }

    strcopy(output, maxLength, g_sItemClass[itemIndex]);
    ReplaceString(output, maxLength, "weapon_", "", false);
}

int ResolveRequestedItem(const char[] request)
{
    char normalizedRequest[128];
    NormalizeSearchText(request, normalizedRequest, sizeof(normalizedRequest));

    if (normalizedRequest[0] == '\0')
    {
        return -1;
    }

    char normalizedClass[64];

    for (int i = 0; i < sizeof(g_sItemClass); i++)
    {
        NormalizeSearchText(g_sItemClass[i], normalizedClass, sizeof(normalizedClass));

        if (StrContains(normalizedClass, normalizedRequest, false) != -1)
        {
            return i;
        }
    }

    return -1;
}


void NormalizeSearchText(const char[] input, char[] output, int outputLength)
{
    int write = 0;

    for (int i = 0; input[i] != '\0' && write < outputLength - 1; i++)
    {
        int c = input[i];

        bool alpha = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
        bool digit = (c >= '0' && c <= '9');

        if (!alpha && !digit)
        {
            continue;
        }

        output[write++] = CharToLower(c);
    }

    output[write] = '\0';
}


int GiveFreshItem(int client, int itemIndex, int slot)
{
    DropWeaponInSlot(client, slot);

    int weapon = GivePlayerItem(client, g_sItemClass[itemIndex]);
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return -1;
    }

    NormalizeGrantedWeapon(client, weapon, slot);
    return weapon;
}


int TransferMapItemToPlayer(int client, int itemIndex, int mapEntity, int slot)
{
    if (mapEntity <= MaxClients || !IsValidEntity(mapEntity))
    {
        return -1;
    }

    DropWeaponInSlot(client, slot);

    int weapon = -1;

    if (IsSpawnerEntity(mapEntity))
    {
        weapon = GivePlayerItem(client, g_sItemClass[itemIndex]);
        if (weapon <= MaxClients || !IsValidEntity(weapon))
        {
            return -1;
        }

        ConsumeSpawnerItem(mapEntity);
    }
    else
    {
        EquipPlayerWeapon(client, mapEntity);
        weapon = mapEntity;
    }

    NormalizeGrantedWeapon(client, weapon, slot);
    return weapon;
}


int GiveMeleeCopy(int client, const char[] meleeScript)
{
    int melee = CreateMeleeEntity(meleeScript);
    if (melee == -1)
    {
        return -1;
    }

    DropWeaponInSlot(client, L4D_WEAPON_SLOT_SECONDARY);
    EquipPlayerWeapon(client, melee);
    return melee;
}


int TransferMapMeleeToPlayer(int client, int mapEntity, const char[] meleeScript)
{
    if (mapEntity <= MaxClients || !IsValidEntity(mapEntity))
    {
        return -1;
    }

    DropWeaponInSlot(client, L4D_WEAPON_SLOT_SECONDARY);

    if (IsSpawnerEntity(mapEntity))
    {
        int melee = CreateMeleeEntity(meleeScript);
        if (melee == -1)
        {
            return -1;
        }

        EquipPlayerWeapon(client, melee);
        ConsumeSpawnerItem(mapEntity);
        return melee;
    }

    EquipPlayerWeapon(client, mapEntity);
    return mapEntity;
}


int CreateMeleeEntity(const char[] meleeScript)
{
    if (meleeScript[0] == '\0')
    {
        return -1;
    }

    int melee = CreateEntityByName("weapon_melee");
    if (melee == -1)
    {
        return -1;
    }

    DispatchKeyValue(melee, "solid", "6");
    DispatchKeyValue(melee, "melee_script_name", meleeScript);

    if (!DispatchSpawn(melee))
    {
        RemoveEntity(melee);
        return -1;
    }

    ActivateEntity(melee);
    return melee;
}


void DropWeaponInSlot(int client, int slot)
{
    int weapon = GetPlayerWeaponSlot(client, slot);
    if (weapon == -1)
    {
        return;
    }

    SDKHooks_DropWeapon(client, weapon);
}


int FindFirstMapItem(int itemIndex)
{
    L4D2WeaponId wantedId = GetItemWeaponId(itemIndex);
    if (wantedId == L4D2WeaponId_None)
    {
        return -1;
    }

    int maxEntities = GetMaxEntities();
    for (int entity = MaxClients + 1; entity < maxEntities; entity++)
    {
        if (!IsAvailableWorldEntity(entity))
        {
            continue;
        }

        if (GetEntityL4D2WeaponId(entity) != wantedId)
        {
            continue;
        }

        if (GetWorldEntityQuantity(entity) <= 0)
        {
            continue;
        }

        return entity;
    }

    return -1;
}


int CountMapItems(int itemIndex)
{
    L4D2WeaponId wantedId = GetItemWeaponId(itemIndex);
    if (wantedId == L4D2WeaponId_None)
    {
        return 0;
    }

    int count = 0;
    int maxEntities = GetMaxEntities();

    for (int entity = MaxClients + 1; entity < maxEntities; entity++)
    {
        if (!IsAvailableWorldEntity(entity))
        {
            continue;
        }

        if (GetEntityL4D2WeaponId(entity) != wantedId)
        {
            continue;
        }

        count += GetWorldEntityQuantity(entity);
    }

    return count;
}


int FindFirstMapMelee(char[] meleeScript, int maxLength)
{
    meleeScript[0] = '\0';

    int maxEntities = GetMaxEntities();
    for (int entity = MaxClients + 1; entity < maxEntities; entity++)
    {
        if (!IsAvailableWorldEntity(entity))
        {
            continue;
        }

        if (!IsMeleeWorldClass(entity))
        {
            continue;
        }

        if (GetWorldEntityQuantity(entity) <= 0)
        {
            continue;
        }

        GetMeleeScriptName(entity, meleeScript, maxLength);
        if (meleeScript[0] == '\0')
        {
            continue;
        }

        return entity;
    }

    return -1;
}


int CountMapMelee()
{
    int count = 0;
    int maxEntities = GetMaxEntities();

    char meleeScript[32];

    for (int entity = MaxClients + 1; entity < maxEntities; entity++)
    {
        if (!IsAvailableWorldEntity(entity))
        {
            continue;
        }

        if (!IsMeleeWorldClass(entity))
        {
            continue;
        }

        GetMeleeScriptName(entity, meleeScript, sizeof(meleeScript));
        if (meleeScript[0] == '\0')
        {
            continue;
        }

        count += GetWorldEntityQuantity(entity);
    }

    return count;
}


bool IsMeleeWorldClass(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }

    char classname[64];
    if (!GetEdictClassname(entity, classname, sizeof(classname)))
    {
        return false;
    }

    return StrEqual(classname, "weapon_melee", false)
        || StrEqual(classname, "weapon_melee_spawn", false);
}


L4D2WeaponId GetEntityL4D2WeaponId(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return L4D2WeaponId_None;
    }

    char classname[64];
    if (!GetEdictClassname(entity, classname, sizeof(classname)))
    {
        return L4D2WeaponId_None;
    }

    // Support the generic L4D2 weapon spawners in addition to the named
    // weapon_*_spawn classes handled by Left4DHooks stocks.
    if (StrEqual(classname, "weapon_spawn", false)
        || StrEqual(classname, "weapon_item_spawn", false))
    {
        if (HasEntProp(entity, Prop_Send, "m_weaponID"))
        {
            return view_as<L4D2WeaponId>(GetEntProp(entity, Prop_Send, "m_weaponID"));
        }

        if (HasEntProp(entity, Prop_Data, "m_weaponID"))
        {
            return view_as<L4D2WeaponId>(GetEntProp(entity, Prop_Data, "m_weaponID"));
        }

        return L4D2WeaponId_None;
    }

    return L4D2_GetWeaponId(entity);
}


bool IsAvailableWorldEntity(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }

    if (HasEntProp(entity, Prop_Send, "m_hOwnerEntity"))
    {
        int owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
        if (owner > 0)
        {
            return false;
        }
    }
    else if (HasEntProp(entity, Prop_Data, "m_hOwnerEntity"))
    {
        int owner = GetEntPropEnt(entity, Prop_Data, "m_hOwnerEntity");
        if (owner > 0)
        {
            return false;
        }
    }

    // Extra guard for weapon entities that are already in a Survivor slot.
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client))
        {
            continue;
        }

        for (int slot = 0; slot < TRACKED_SLOT_COUNT; slot++)
        {
            if (GetPlayerWeaponSlot(client, slot) == entity)
            {
                return false;
            }
        }
    }

    return true;
}


bool IsSpawnerEntity(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }

    char classname[64];
    if (!GetEdictClassname(entity, classname, sizeof(classname)))
    {
        return false;
    }

    if (StrEqual(classname, "weapon_spawn", false)
        || StrEqual(classname, "weapon_item_spawn", false))
    {
        return true;
    }

    int length = strlen(classname);
    return length > 6 && StrContains(classname, "_spawn", false) == length - 6;
}


int GetWorldEntityQuantity(int entity)
{
    if (!IsSpawnerEntity(entity))
    {
        return 1;
    }

    if (IsInfiniteSpawner(entity))
    {
        // Infinite spawners stay available forever. Count them as one visible
        // source so normal "remaining" messages stay finite.
        return 1;
    }

    int itemCount = GetSpawnerItemCount(entity);
    return itemCount > 0 ? itemCount : 1;
}


bool IsInfiniteSpawner(int entity)
{
    int flags = 0;

    if (HasEntProp(entity, Prop_Data, "m_spawnflags"))
    {
        flags = GetEntProp(entity, Prop_Data, "m_spawnflags");
    }
    else if (HasEntProp(entity, Prop_Send, "m_spawnflags"))
    {
        flags = GetEntProp(entity, Prop_Send, "m_spawnflags");
    }

    return (flags & SPAWNFLAG_INFINITE_ITEM) != 0;
}


int GetSpawnerItemCount(int entity)
{
    if (HasEntProp(entity, Prop_Data, "m_itemCount"))
    {
        return GetEntProp(entity, Prop_Data, "m_itemCount");
    }

    if (HasEntProp(entity, Prop_Send, "m_itemCount"))
    {
        return GetEntProp(entity, Prop_Send, "m_itemCount");
    }

    return 1;
}


void SetSpawnerItemCount(int entity, int count)
{
    if (HasEntProp(entity, Prop_Data, "m_itemCount"))
    {
        SetEntProp(entity, Prop_Data, "m_itemCount", count);
        return;
    }

    if (HasEntProp(entity, Prop_Send, "m_itemCount"))
    {
        SetEntProp(entity, Prop_Send, "m_itemCount", count);
    }
}


void ConsumeSpawnerItem(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity) || !IsSpawnerEntity(entity))
    {
        return;
    }

    if (IsInfiniteSpawner(entity))
    {
        return;
    }

    int count = GetSpawnerItemCount(entity);
    if (count > 1)
    {
        SetSpawnerItemCount(entity, count - 1);
        return;
    }

    AcceptEntityInput(entity, "Kill");
}
void GetMeleeScriptName(int entity, char[] buffer, int maxLength)
{
    buffer[0] = '\0';

    if (HasEntProp(entity, Prop_Data, "m_strMapSetScriptName"))
    {
        GetEntPropString(entity, Prop_Data, "m_strMapSetScriptName", buffer, maxLength);
    }

    if (buffer[0] == '\0'
        && HasEntProp(entity, Prop_Send, "m_strMapSetScriptName"))
    {
        GetEntPropString(entity, Prop_Send, "m_strMapSetScriptName", buffer, maxLength);
    }

    if (buffer[0] == '\0')
    {
        GetMeleeScriptNameFromModel(entity, buffer, maxLength);
    }

    if (buffer[0] == '\0')
    {
        char classname[64];
        if (GetEdictClassname(entity, classname, sizeof(classname))
            && StrEqual(classname, "weapon_melee_spawn", false))
        {
            GetFirstMapMeleeScriptName(buffer, maxLength);
        }
    }
}

void GetMeleeScriptNameFromModel(int entity, char[] buffer, int maxLength)
{
    buffer[0] = '\0';

    if (!HasEntProp(entity, Prop_Data, "m_ModelName"))
    {
        return;
    }

    char model[PLATFORM_MAX_PATH];
    GetEntPropString(entity, Prop_Data, "m_ModelName", model, sizeof(model));

    int length = strlen(model);
    if (length < 3)
    {
        return;
    }

    int start = 0;
    for (int i = length - 1; i >= 0; i--)
    {
        if (model[i] == '/')
        {
            start = i + 1;
            break;
        }
    }

    if (start + 1 < length && model[start] == 'w' && model[start + 1] == '_')
    {
        start += 2;
    }

    int written = 0;
    for (int i = start; i < length && written < maxLength - 1; i++)
    {
        if (model[i] == '.')
        {
            break;
        }

        buffer[written++] = model[i];
    }

    buffer[written] = '\0';

    // These two stock world-model basenames differ from their melee script names.
    if (StrEqual(buffer, "bat", false))
    {
        strcopy(buffer, maxLength, "baseball_bat");
    }
    else if (StrEqual(buffer, "knife_t", false))
    {
        strcopy(buffer, maxLength, "knife");
    }

    if (buffer[0] != '\0' && L4D2_GetMeleeWeaponIndex(buffer) == -1)
    {
        buffer[0] = '\0';
    }
}

void GetFirstMapMeleeScriptName(char[] buffer, int maxLength)
{
    buffer[0] = '\0';

    int table = FindStringTable("MeleeWeapons");
    if (table == -1)
    {
        return;
    }

    int count = GetStringTableNumStrings(table);
    for (int i = 0; i < count; i++)
    {
        ReadStringTable(table, i, buffer, maxLength);

        if (buffer[0] != '\0' && L4D2_GetMeleeWeaponIndex(buffer) != -1)
        {
            return;
        }
    }

    buffer[0] = '\0';
}


void GetMeleeDisplayName(
    const char[] scriptName,
    NoobLanguage language,
    char[] displayName,
    int maxLength)
{
    if (StrEqual(scriptName, "fireaxe", false))
    {
        static const char names[][] = { "fire axe", "machado de incêndio", "hacha de bombero" };
        strcopy(displayName, maxLength, names[language]);
        return;
    }

    if (StrEqual(scriptName, "frying_pan", false))
    {
        static const char names[][] = { "frying pan", "frigideira", "sartén" };
        strcopy(displayName, maxLength, names[language]);
        return;
    }

    if (StrEqual(scriptName, "machete", false))
    {
        static const char names[][] = { "machete", "facão", "machete" };
        strcopy(displayName, maxLength, names[language]);
        return;
    }

    if (StrEqual(scriptName, "baseball_bat", false))
    {
        static const char names[][] = { "baseball bat", "taco de beisebol", "bate de béisbol" };
        strcopy(displayName, maxLength, names[language]);
        return;
    }

    if (StrEqual(scriptName, "crowbar", false))
    {
        static const char names[][] = { "crowbar", "pé-de-cabra", "palanca" };
        strcopy(displayName, maxLength, names[language]);
        return;
    }

    if (StrEqual(scriptName, "cricket_bat", false))
    {
        static const char names[][] = { "cricket bat", "taco de críquete", "bate de críquet" };
        strcopy(displayName, maxLength, names[language]);
        return;
    }

    if (StrEqual(scriptName, "tonfa", false))
    {
        static const char names[][] = { "tonfa", "tonfa", "tonfa" };
        strcopy(displayName, maxLength, names[language]);
        return;
    }

    if (StrEqual(scriptName, "katana", false))
    {
        static const char names[][] = { "katana", "katana", "katana" };
        strcopy(displayName, maxLength, names[language]);
        return;
    }

    if (StrEqual(scriptName, "electric_guitar", false))
    {
        static const char names[][] = { "electric guitar", "guitarra elétrica", "guitarra eléctrica" };
        strcopy(displayName, maxLength, names[language]);
        return;
    }

    if (StrEqual(scriptName, "knife", false))
    {
        static const char names[][] = { "knife", "faca", "cuchillo" };
        strcopy(displayName, maxLength, names[language]);
        return;
    }

    if (StrEqual(scriptName, "golfclub", false))
    {
        static const char names[][] = { "golf club", "taco de golfe", "palo de golf" };
        strcopy(displayName, maxLength, names[language]);
        return;
    }

    if (StrEqual(scriptName, "pitchfork", false))
    {
        static const char names[][] = { "pitchfork", "forcado", "horca" };
        strcopy(displayName, maxLength, names[language]);
        return;
    }

    if (StrEqual(scriptName, "shovel", false))
    {
        static const char names[][] = { "shovel", "pá", "pala" };
        strcopy(displayName, maxLength, names[language]);
        return;
    }

    if (StrEqual(scriptName, "riotshield", false))
    {
        static const char names[][] = { "riot shield", "escudo antimotim", "escudo antidisturbios" };
        strcopy(displayName, maxLength, names[language]);
        return;
    }

    strcopy(displayName, maxLength, scriptName);

    for (int i = 0; displayName[i] != '\0'; i++)
    {
        if (displayName[i] == '_')
        {
            displayName[i] = ' ';
        }
    }
}


void FormatMeleeGrantText(
    const char[] displayName,
    NoobLanguage language,
    char[] buffer,
    int maxLength)
{
    if (language != Language_English)
    {
        strcopy(buffer, maxLength, displayName);
        return;
    }

    int first = CharToLower(displayName[0]);
    bool vowel = first == 'a'
        || first == 'e'
        || first == 'i'
        || first == 'o'
        || first == 'u';

    if (vowel)
    {
        Format(buffer, maxLength, "an %s", displayName);
    }
    else
    {
        Format(buffer, maxLength, "a %s", displayName);
    }
}


void NormalizeGrantedWeapon(int client, int weapon, int slot)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return;
    }

    char classname[64];
    if (!GetEdictClassname(weapon, classname, sizeof(classname)))
    {
        return;
    }

    if (StrEqual(classname, "weapon_chainsaw", false))
    {
        SetChainsawFuel(weapon, CHAINSAW_FULL_FUEL);
        return;
    }

    FillWeaponClip(weapon);

    if (slot == L4D_WEAPON_SLOT_PRIMARY)
    {
        // Fill immediately and repeat after a short delay. The delayed write
        // matches the reliable delayed reserve-ammo pattern used by l4d2_rbs_respawn.
        FillFullPrimaryReserveAmmo(client, weapon);
        QueueFullPrimaryReserveAmmo(client, weapon);
    }
}


void SetChainsawFuel(int chainsaw, int fuel)
{
    if (chainsaw <= MaxClients || !IsValidEntity(chainsaw))
    {
        return;
    }

    if (HasEntProp(chainsaw, Prop_Data, "m_iClip1"))
    {
        SetEntProp(chainsaw, Prop_Data, "m_iClip1", fuel);
    }
    else if (HasEntProp(chainsaw, Prop_Send, "m_iClip1"))
    {
        SetEntProp(chainsaw, Prop_Send, "m_iClip1", fuel);
    }
}


void FillWeaponClip(int weapon)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon)
        || !HasEntProp(weapon, Prop_Send, "m_iClip1"))
    {
        return;
    }

    char classname[64];
    if (!GetEdictClassname(weapon, classname, sizeof(classname)))
    {
        return;
    }

    int clipSize = L4D2_GetIntWeaponAttribute(classname, L4D2IWA_ClipSize);
    if (clipSize > 0)
    {
        SetEntProp(weapon, Prop_Send, "m_iClip1", clipSize);
    }
}


void QueueFullPrimaryReserveAmmo(int client, int weapon)
{
    if (!IsAliveSurvivor(client)
        || weapon <= MaxClients
        || !IsValidEntity(weapon))
    {
        return;
    }

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteCell(EntIndexToEntRef(weapon));

    CreateTimer(
        RESERVE_AMMO_DELAY,
        Timer_FillPrimaryReserveAmmo,
        pack,
        TIMER_DATA_HNDL_CLOSE | TIMER_FLAG_NO_MAPCHANGE
    );
}


public Action Timer_FillPrimaryReserveAmmo(Handle timer, DataPack pack)
{
    pack.Reset();

    int client = GetClientOfUserId(pack.ReadCell());
    int weapon = EntRefToEntIndex(pack.ReadCell());

    if (!IsAliveSurvivor(client)
        || weapon == INVALID_ENT_REFERENCE
        || weapon <= MaxClients
        || !IsValidEntity(weapon)
        || GetPlayerWeaponSlot(client, L4D_WEAPON_SLOT_PRIMARY) != weapon)
    {
        return Plugin_Stop;
    }

    FillFullPrimaryReserveAmmo(client, weapon);
    return Plugin_Stop;
}


void FillFullPrimaryReserveAmmo(int client, int weapon)
{
    if (!IsAliveSurvivor(client)
        || weapon <= MaxClients
        || !IsValidEntity(weapon)
        || GetPlayerWeaponSlot(client, L4D_WEAPON_SLOT_PRIMARY) != weapon)
    {
        return;
    }

    char classname[64];
    if (!GetEdictClassname(weapon, classname, sizeof(classname)))
    {
        return;
    }

    if (StrEqual(classname, "weapon_rifle_m60", false))
    {
        L4D_SetReserveAmmo(client, weapon, M60_FULL_RESERVE_AMMO);
        return;
    }

    if (StrEqual(classname, "weapon_grenade_launcher", false))
    {
        L4D_SetReserveAmmo(client, weapon, GL_FULL_RESERVE_AMMO);
        return;
    }

    if (!HasEntProp(weapon, Prop_Send, "m_iPrimaryAmmoType")
        || !HasEntProp(client, Prop_Send, "m_iAmmo"))
    {
        return;
    }

    int ammoType = GetEntProp(weapon, Prop_Send, "m_iPrimaryAmmoType");
    if (ammoType < 0)
    {
        return;
    }

    int reserveAmmo = GetFullPrimaryReserveAmmo(classname);
    if (reserveAmmo >= 0)
    {
        SetEntProp(client, Prop_Send, "m_iAmmo", reserveAmmo, 4, ammoType);
    }
}


int GetFullPrimaryReserveAmmo(const char[] classname)
{
    char convarName[64];
    int fallback;

    if (!GetPrimaryReserveAmmoLimit(classname, convarName, sizeof(convarName), fallback))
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


bool GetPrimaryReserveAmmoLimit(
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


float GetCooldownRemaining(int client, int slot)
{
    float remaining = g_fCooldownUntil[client][slot] - GetGameTime();
    return remaining > 0.0 ? remaining : 0.0;
}


void StartCooldown(int client, int slot)
{
    g_fCooldownUntil[client][slot] = GetGameTime() + MAP_COOLDOWN_SECONDS;
}


NoobLanguage GetNoobLanguage(int client)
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


void GetItemMessageText(
    int itemIndex,
    NoobLanguage language,
    bool grantText,
    char[] buffer,
    int maxLength)
{
    if (grantText && language == Language_English)
    {
        strcopy(buffer, maxLength, g_sItemGrantTextEnglish[itemIndex]);
        return;
    }

    strcopy(buffer, maxLength, g_sItemName[itemIndex][language]);
}


void PrintGraceUsedMessage(int client, int slot, int itemIndex)
{
    NoobLanguage language = GetNoobLanguage(client);

    char itemName[MAX_ITEM_TEXT];
    GetItemMessageText(itemIndex, language, false, itemName, sizeof(itemName));

    switch (slot)
    {
        case L4D_WEAPON_SLOT_PRIMARY:
        {
            PrintLocalizedMessage(client, g_sMessageGraceUsedPrimary, itemName);
        }
        case L4D_WEAPON_SLOT_SECONDARY:
        {
            PrintLocalizedMessage(client, g_sMessageGraceUsedSecondary, itemName);
        }
        case L4D_WEAPON_SLOT_GRENADE:
        {
            PrintLocalizedMessage(client, g_sMessageGraceUsedThrowable, itemName);
        }
        case L4D_WEAPON_SLOT_MEDKIT:
        {
            PrintLocalizedMessage(client, g_sMessageGraceUsedBackpack, itemName);
        }
        case L4D_WEAPON_SLOT_PILLS:
        {
            PrintLocalizedMessage(client, g_sMessageGraceUsedPills, itemName);
        }
    }
}


void PrintLocalizedMessage(int client, const char[][] localizedMessage, any ...)
{
    NoobLanguage language = GetNoobLanguage(client);

    char message[MAX_NOOB_MESSAGE];
    VFormat(message, sizeof(message), localizedMessage[language], 3);

    CPrintToChat(client, "\x05[RBS NOOB]\x01 %s", message);
}


void PrintLocalizedItemMessage(
    int client,
    const char[][] localizedMessage,
    int itemIndex,
    bool grantText)
{
    NoobLanguage language = GetNoobLanguage(client);

    char itemText[MAX_ITEM_TEXT];
    GetItemMessageText(itemIndex, language, grantText, itemText, sizeof(itemText));

    PrintLocalizedMessage(client, localizedMessage, itemText);
}


void PrintNoMapMessage(int client, int itemIndex)
{
    NoobLanguage language = GetNoobLanguage(client);

    PrintLocalizedMessage(
        client,
        g_sMessageNoMap,
        g_sItemName[itemIndex][language]);
}


void PrintRemainingCount(int client, int itemIndex, int remaining)
{
    NoobLanguage language = GetNoobLanguage(client);

    if (remaining <= 0)
    {
        PrintLocalizedMessage(
            client,
            g_sMessageRemainingNone,
            g_sItemPlural[itemIndex][language]);
        return;
    }

    PrintLocalizedMessage(
        client,
        g_sMessageRemainingCount,
        remaining,
        g_sItemPlural[itemIndex][language]);
}


void PrintCooldownMessage(int client, int itemIndex, float remaining)
{
    NoobLanguage language = GetNoobLanguage(client);

    char itemName[MAX_ITEM_TEXT];
    strcopy(itemName, sizeof(itemName), g_sItemName[itemIndex][language]);

    int seconds = RoundToCeil(remaining);

    if (seconds < 60)
    {
        PrintLocalizedMessage(client, g_sMessageCooldownSeconds, seconds, itemName);
        return;
    }

    int minutes = RoundToCeil(float(seconds) / 60.0);
    PrintLocalizedMessage(client, g_sMessageCooldownMinutes, minutes, itemName);
}


void PrintAmmoCooldownMessage(int client, float remaining)
{
    int seconds = RoundToCeil(remaining);

    if (seconds < 60)
    {
        PrintLocalizedMessage(client, g_sMessageAmmoCooldownSeconds, seconds);
        return;
    }

    int minutes = RoundToCeil(float(seconds) / 60.0);
    PrintLocalizedMessage(client, g_sMessageAmmoCooldownMinutes, minutes);
}


void ResetAllPlayerState()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetPlayerState(client);
    }
}


void ResetPlayerState(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    for (int slot = 0; slot < TRACKED_SLOT_COUNT; slot++)
    {
        g_bGraceUsed[client][slot] = false;
        g_fCooldownUntil[client][slot] = 0.0;
    }

    g_fAmmoCooldownUntil[client] = 0.0;
}


bool IsAliveSurvivor(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == L4D_TEAM_SURVIVOR
        && IsPlayerAlive(client);
}

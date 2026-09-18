#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <multicolors>

#define PLUGIN_VERSION "1.0.39"
#define MAX_TRACKED_ENTITIES 2049

enum MoreVocalizeLanguage
{
    MV_LANG_EN = 0,
    MV_LANG_ES,
    MV_LANG_PTBR
};

enum VocalPhrase
{
    PHRASE_NONE = 0,
    PHRASE_THANKS,
    PHRASE_YES,
    PHRASE_NO,
    PHRASE_NICE_SHOT,
    PHRASE_SORRY,
    PHRASE_ASK_READY,
    PHRASE_READY,
    PHRASE_WAIT,
    PHRASE_BEHIND,
    PHRASE_CLEAR,
    PHRASE_WELCOME,
    PHRASE_WITH_YOU,
    PHRASE_COMING,
    PHRASE_LOOK_OUT,
    PHRASE_HERE,
    PHRASE_STAY_TOGETHER,
    PHRASE_TAKE_THIS,
    PHRASE_LEAD_ON,
    PHRASE_HURRY,
    PHRASE_HELP,
    PHRASE_MOVE_ON,
    PHRASE_FOLLOW_ME,
    PHRASE_BACK_UP,
    PHRASE_COVER_ME,
    PHRASE_NEED_HEALTH,
    PHRASE_NICE_JOB,
    PHRASE_DEAD
};

enum UsefulItem
{
    ITEM_NONE = 0,
    ITEM_AMMO,
    ITEM_FIRST_AID,
    ITEM_DEFIBRILLATOR,
    ITEM_PAIN_PILLS,
    ITEM_ADRENALINE,
    ITEM_MOLOTOV,
    ITEM_PIPE_BOMB,
    ITEM_BILE_JAR,
    ITEM_EXPLOSIVE_AMMO,
    ITEM_INCENDIARY_AMMO,
    ITEM_LASER_SIGHTS,
    ITEM_PISTOL,
    ITEM_MAGNUM,
    ITEM_SMG,
    ITEM_SILENCED_SMG,
    ITEM_MP5,
    ITEM_PUMP_SHOTGUN,
    ITEM_CHROME_SHOTGUN,
    ITEM_AUTO_SHOTGUN,
    ITEM_SPAS_SHOTGUN,
    ITEM_RIFLE,
    ITEM_AK47,
    ITEM_DESERT_RIFLE,
    ITEM_SG552,
    ITEM_M60,
    ITEM_HUNTING_RIFLE,
    ITEM_MILITARY_SNIPER,
    ITEM_SCOUT,
    ITEM_AWP,
    ITEM_GRENADE_LAUNCHER,
    ITEM_CHAINSAW,
    ITEM_MELEE,
    ITEM_BASEBALL_BAT,
    ITEM_CRICKET_BAT,
    ITEM_CROWBAR,
    ITEM_ELECTRIC_GUITAR,
    ITEM_FIRE_AXE,
    ITEM_FRYING_PAN,
    ITEM_KATANA,
    ITEM_KNIFE,
    ITEM_MACHETE,
    ITEM_TONFA,
    ITEM_GAS_CAN,
    ITEM_PROPANE_TANK,
    ITEM_OXYGEN_TANK,
    ITEM_FIREWORKS,
    ITEM_GNOME,
    ITEM_COLA,
    ITEM_MINIGUN,
    ITEM_FIFTY_CAL
};

public Plugin myinfo =
{
    name = "l4d2_rbs_vocalize",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

// -----------------------------------------------------------------------------
// Editable settings. Change these values here and recompile the plugin.
// This plugin intentionally creates no runtime console settings or configuration file.
// -----------------------------------------------------------------------------
bool g_bDebug = false;
float g_fChatSpamWindow = 10.0;
float g_fTraceDistance = 3000.0;
float g_fTraceHull = 8.0;
float g_fSmartLookProximityRadius = 64.0;
float g_fMarkDuration = 30.0;
float g_fEmptyDuration = 10.0;
int g_iGlowRange = 99999;
int g_iGlowType = 3;
char g_sMarkerColor[32] = "25 255 0";
char g_sSpriteModel[PLATFORM_MAX_PATH] = "vgui/icon_download.vmt";
float g_fSpriteHeight = 24.0;
// Incapacitated Survivors use a much higher marker so the sprite stays above
// common-infected sightlines instead of covering nearby combat.
float g_fIncapacitatedSpriteHeight = 96.0;
float g_fSpriteMinScale = 0.1;
float g_fSpriteMaxScale = 5.0;
float g_fSpriteScaleDistance = 5000.0;
float g_fSpriteScaleUpdateInterval = 1.0;
float g_fIncapacitatedSpriteScale = 1.0;
int g_iSpriteAlpha = 255;
char g_sMarkerLightColor[32] = "95 75 50";
int g_iMarkerLightBrightness = 1;
float g_fMarkerLightDistance = 72.0;

// One cooldown timestamp per player slot. Vocalizer phrases, manual SmartLook,
// and accepted player sprays all claim this same timestamp for that player.
float g_fNextPlayerChatTime[MAXPLAYERS + 1];

bool g_bGlowTracked[MAX_TRACKED_ENTITIES];
int g_iGlowEntRef[MAX_TRACKED_ENTITIES];
int g_iOldGlowType[MAX_TRACKED_ENTITIES];
int g_iOldGlowColor[MAX_TRACKED_ENTITIES];
int g_iOldGlowRange[MAX_TRACKED_ENTITIES];
int g_iOldGlowRangeMin[MAX_TRACKED_ENTITIES];
int g_iOldGlowFlashing[MAX_TRACKED_ENTITIES];
bool g_bGlowHasRange[MAX_TRACKED_ENTITIES];
bool g_bGlowHasRangeMin[MAX_TRACKED_ENTITIES];
bool g_bGlowHasFlashing[MAX_TRACKED_ENTITIES];
int g_iAppliedGlowType[MAX_TRACKED_ENTITIES];
int g_iAppliedGlowColor[MAX_TRACKED_ENTITIES];
int g_iGlowOwnerCount[MAX_TRACKED_ENTITIES];
bool g_bGlowBlinkItem[MAX_TRACKED_ENTITIES];
bool g_bGlowBlinkVisible[MAX_TRACKED_ENTITIES];
int g_iGlowBlinkGeneration[MAX_TRACKED_ENTITIES];

// Each marker sprite is private to exactly one human client.
int g_iPrivateSpriteRecipient[MAX_TRACKED_ENTITIES];
int g_iPrivateSpriteEntRef[MAX_TRACKED_ENTITIES];
bool g_bPrivateSpriteDistanceScaled[MAX_TRACKED_ENTITIES];

int g_iClientMarkerSpriteRef[MAXPLAYERS + 1][MAXPLAYERS + 1];
int g_iClientMarkerLightRef[MAXPLAYERS + 1];
int g_iClientMarkerGlowRef[MAXPLAYERS + 1];
int g_iClientMarkerGeneration[MAXPLAYERS + 1];

bool g_bIncapacitatedMarkerActive[MAXPLAYERS + 1];
int g_iIncapacitatedMarkerSpriteRef[MAXPLAYERS + 1];
int g_iIncapacitatedMarkerGlowRef[MAXPLAYERS + 1];

public void OnPluginStart()
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    AddCommandListener(Command_Vocalize, "vocalize");

    HookEvent("round_start", Event_RoundReset, EventHookMode_PostNoCopy);
    HookEvent("round_end", Event_RoundReset, EventHookMode_PostNoCopy);
    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerReset, EventHookMode_Post);
    HookEvent("player_team", Event_PlayerReset, EventHookMode_Post);

    HookEvent("player_incapacitated_start", Event_PlayerIncapacitatedStart, EventHookMode_Post);
    HookEvent("player_incapacitated", Event_PlayerIncapacitated, EventHookMode_Post);
    HookEvent("revive_success", Event_ReviveSuccess, EventHookMode_Post);

    HookEvent("player_bot_replace", Event_PlayerBotReplace, EventHookMode_Post);
    HookEvent("bot_player_replace", Event_BotPlayerReplace, EventHookMode_Post);

    CreateTimer(
        g_fSpriteScaleUpdateInterval,
        Timer_UpdatePrivateSpriteScales,
        _,
        TIMER_REPEAT
    );

    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client))
        {
            RequestFrame(Frame_DetectExistingIncapacitation, GetClientUserId(client));
        }
    }
}

public void OnPluginEnd()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ClearClientMarker(client);
        ClearIncapacitatedMarker(client);
    }
}

public void OnMapStart()
{
    ResetMarkerTracking();
    ResetAllPlayerChatCooldowns();

    if (g_sSpriteModel[0] != '\0' && !IsModelPrecached(g_sSpriteModel))
    {
        PrecacheModel(g_sSpriteModel, true);
    }
}

public void OnClientDisconnect(int client)
{
    ClearClientMarkersForTarget(client);
    ClearClientMarker(client);
    ClearIncapacitatedMarker(client);
    RemovePrivateSpritesForRecipient(client);
    ClearPlayerChatCooldown(client);
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("userid"));
    if (victim <= 0 || victim > MaxClients)
    {
        return;
    }

    ClearClientMarkersForTarget(victim);
    ClearClientMarker(victim);
    ClearIncapacitatedMarker(victim);
}

public void Event_RoundReset(Event event, const char[] name, bool dontBroadcast)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ClearIncapacitatedMarker(client);
    }
}

public void Event_PlayerReset(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    ClearClientMarkersForTarget(client);
    ClearClientMarker(client);

    bool keepTransferredIncapacitation = StrEqual(name, "player_team", false)
        && event.GetInt("team") == 2
        && g_bIncapacitatedMarkerActive[client];

    if (!keepTransferredIncapacitation)
    {
        ClearIncapacitatedMarker(client);
    }

    RequestFrame(Frame_DetectExistingIncapacitation, GetClientUserId(client));
}

public void Event_PlayerIncapacitatedStart(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client > 0)
    {
        RequestFrame(Frame_DetectExistingIncapacitation, GetClientUserId(client));
    }
}

public void Event_PlayerIncapacitated(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    ActivateIncapacitatedMarker(client);
}

public void Event_ReviveSuccess(Event event, const char[] name, bool dontBroadcast)
{
    int subject = GetClientOfUserId(event.GetInt("subject"));
    ClearIncapacitatedMarker(subject);
}

public void L4D2_OnRevived(int client)
{
    ClearIncapacitatedMarker(client);
}

public void Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));
    TransferIncapacitatedMarker(player, bot);
}

public void Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));
    TransferIncapacitatedMarker(bot, player);
}

// Called directly by l4d2_rbs_spray after a real player spray is accepted.
// Automatic cache sprays are deliberately excluded by the spray plugin.
public void L4D2_OnPlayerSpray(int client)
{
    TriggerSpraySmartLook(client);
}

void ResetMarkerTracking()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        for (int recipient = 1; recipient <= MaxClients; recipient++)
        {
            g_iClientMarkerSpriteRef[client][recipient] = INVALID_ENT_REFERENCE;
        }

        g_iClientMarkerLightRef[client] = INVALID_ENT_REFERENCE;
        g_iClientMarkerGlowRef[client] = INVALID_ENT_REFERENCE;
        g_iClientMarkerGeneration[client] = 0;

        g_bIncapacitatedMarkerActive[client] = false;
        g_iIncapacitatedMarkerSpriteRef[client] = INVALID_ENT_REFERENCE;
        g_iIncapacitatedMarkerGlowRef[client] = INVALID_ENT_REFERENCE;
    }

    for (int entity = 0; entity < MAX_TRACKED_ENTITIES; entity++)
    {
        g_bGlowTracked[entity] = false;
        g_iGlowEntRef[entity] = INVALID_ENT_REFERENCE;
        g_iGlowOwnerCount[entity] = 0;
        g_bGlowBlinkItem[entity] = false;
        g_bGlowBlinkVisible[entity] = true;
        g_iGlowBlinkGeneration[entity]++;
        g_iPrivateSpriteRecipient[entity] = 0;
        g_iPrivateSpriteEntRef[entity] = INVALID_ENT_REFERENCE;
        g_bPrivateSpriteDistanceScaled[entity] = false;
    }
}

public void Frame_DetectExistingIncapacitation(any userId)
{
    int client = GetClientOfUserId(userId);
    if (client <= 0 || client > MaxClients || !IsClientInGame(client))
    {
        return;
    }

    if (g_bIncapacitatedMarkerActive[client] || IsIncapacitatedSurvivor(client))
    {
        ActivateIncapacitatedMarker(client);
    }
    else
    {
        ClearIncapacitatedMarker(client);
    }
}

void ActivateIncapacitatedMarker(int client)
{
    if (!IsAliveSurvivor(client))
    {
        return;
    }

    g_bIncapacitatedMarkerActive[client] = true;

    int sprite = EntRefToEntIndex(g_iIncapacitatedMarkerSpriteRef[client]);
    int clientRef = EntIndexToEntRef(client);
    bool hasSprite = sprite != INVALID_ENT_REFERENCE
        && sprite > MaxClients
        && IsValidEntity(sprite);
    bool hasGlow = clientRef != INVALID_ENT_REFERENCE
        && client < MAX_TRACKED_ENTITIES
        && g_bGlowTracked[client]
        && g_iGlowEntRef[client] == clientRef
        && g_iIncapacitatedMarkerGlowRef[client] == clientRef;

    if (hasSprite && hasGlow)
    {
        return;
    }

    RemoveIncapacitatedMarkerVisuals(client);

    g_iIncapacitatedMarkerGlowRef[client] = AcquireMarkerGlow(client, false);
    g_iIncapacitatedMarkerSpriteRef[client] =
        CreateFixedScaleEntityArrowAtHeight(
            client,
            g_fIncapacitatedSpriteScale,
            g_fIncapacitatedSpriteHeight
        );
}

void TransferIncapacitatedMarker(int oldClient, int newClient)
{
    bool shouldTransfer = oldClient > 0
        && oldClient <= MaxClients
        && (g_bIncapacitatedMarkerActive[oldClient]
            || IsIncapacitatedSurvivor(oldClient));

    ClearIncapacitatedMarker(oldClient);
    ClearIncapacitatedMarker(newClient);

    if (newClient <= 0 || newClient > MaxClients || !IsClientInGame(newClient))
    {
        return;
    }

    if (shouldTransfer)
    {
        g_bIncapacitatedMarkerActive[newClient] = true;
    }

    RequestFrame(Frame_DetectExistingIncapacitation, GetClientUserId(newClient));
}

void ClearIncapacitatedMarker(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_bIncapacitatedMarkerActive[client] = false;
    RemoveIncapacitatedMarkerVisuals(client);
}

void RemoveIncapacitatedMarkerVisuals(int client)
{
    RemoveMarkerEntityByRef(g_iIncapacitatedMarkerSpriteRef[client]);
    ReleaseClientGlow(g_iIncapacitatedMarkerGlowRef[client]);

    g_iIncapacitatedMarkerSpriteRef[client] = INVALID_ENT_REFERENCE;
    g_iIncapacitatedMarkerGlowRef[client] = INVALID_ENT_REFERENCE;
}

bool IsIncapacitatedSurvivor(int client)
{
    return IsAliveSurvivor(client)
        && HasSendProp(client, "m_isIncapacitated")
        && GetEntProp(client, Prop_Send, "m_isIncapacitated", 1) != 0;
}

bool IsAliveSurvivor(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && IsPlayerAlive(client)
        && GetClientTeam(client) == 2;
}

void TriggerSpraySmartLook(int client)
{
    // Match the spray plugin's eligibility: any real in-game player may spray,
    // including dead players and spectators.
    if (!IsRealInGameClient(client))
    {
        return;
    }

    ClearClientMarker(client);
    HandleManualSmartLook(client);
}

bool IsRealInGameClient(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

public Action Command_Vocalize(int client, const char[] command, int argc)
{
    char args[160];
    GetCmdArgString(args, sizeof(args));
    TrimString(args);
    StripQuotes(args);
    TrimString(args);

    if (args[0] == '\0')
    {
        return Plugin_Continue;
    }

    // Reject automatic SmartLook before logging, clearing an existing marker,
    // creating a sprite/glow, or broadcasting any chat message.
    if (IsAutomaticSmartLook(args))
    {
        return Plugin_Continue;
    }

    DebugLog("Raw vocalize args from %N: [%s]", client, args);

    bool manualSmartLook = IsManualSmartLook(args);

    // Manual smartlook is also available to dead Survivor/Infected players who
    // are actively spectating another player. Other vocalizer phrases still
    // require a living player.
    if (manualSmartLook)
    {
        if (!CanUseManualSmartLook(client))
        {
            return Plugin_Continue;
        }

        ClearClientMarker(client);
        HandleManualSmartLook(client);
        return Plugin_Continue;
    }

    if (!IsActiveHumanPlayer(client))
    {
        return Plugin_Continue;
    }

    // Any new manual vocalize replaces this player's previous marker.
    ClearClientMarker(client);

    VocalPhrase phrase = GetVocalPhrase(args);
    if (phrase != PHRASE_NONE)
    {
        HandleLocalizedPhrase(client, phrase);
    }

    return Plugin_Continue;
}

bool CanUseManualSmartLook(int client)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || IsFakeClient(client))
    {
        return false;
    }

    int team = GetClientTeam(client);
    if (team != 2 && team != 3)
    {
        return false;
    }

    if (IsPlayerAlive(client))
    {
        return true;
    }

    return GetObservedPlayer(client) > 0;
}

int GetObservedPlayer(int client)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || IsPlayerAlive(client)
        || !HasSendProp(client, "m_iObserverMode")
        || !HasSendProp(client, "m_hObserverTarget"))
    {
        return -1;
    }

    int observerMode = GetEntProp(client, Prop_Send, "m_iObserverMode");
    if (observerMode != 4 && observerMode != 5)
    {
        return -1;
    }

    int observerTarget = GetEntPropEnt(client, Prop_Send, "m_hObserverTarget");
    if (observerTarget <= 0
        || observerTarget > MaxClients
        || !IsClientInGame(observerTarget))
    {
        return -1;
    }

    return observerTarget;
}

bool IsActiveHumanPlayer(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return false;
    }

    if (!IsClientInGame(client) || IsFakeClient(client) || !IsPlayerAlive(client))
    {
        return false;
    }

    int team = GetClientTeam(client);
    return team == 2 || team == 3;
}

bool IsSmartLookCommand(const char[] args)
{
    // Accept the normal spaced form and other game/plugin variants that begin
    // with SmartLook, such as SmartLookAuto or SmartLook_Auto.
    return StrContains(args, "smartlook", false) == 0;
}

bool IsAutomaticSmartLook(const char[] args)
{
    return IsSmartLookCommand(args)
        && StrContains(args, "auto", false) != -1;
}

bool IsManualSmartLook(const char[] args)
{
    return IsSmartLookCommand(args)
        && !IsAutomaticSmartLook(args);
}

bool CommandStartsWith(const char[] args, const char[] token)
{
    if (StrContains(args, token, false) != 0)
    {
        return false;
    }

    int tokenLength = strlen(token);
    char next = args[tokenLength];
    return next == '\0' || next == ' ' || next == '\t';
}

void HandleLocalizedPhrase(int vocalizer, VocalPhrase phrase)
{
    int target = FindVisiblePlayerTarget(vocalizer);

    if (phrase == PHRASE_HERE)
    {
        ApplyTemporaryGlow(vocalizer, vocalizer, false);
        CreateFixedScaleClientMarkerSprites(
            vocalizer,
            vocalizer,
            g_fSpriteMaxScale
        );
        g_iClientMarkerLightRef[vocalizer] =
            CreateMarkerLightForMarker(
                GetFirstValidClientMarkerSpriteRef(vocalizer),
                g_iClientMarkerGlowRef[vocalizer]
            );
        StartClientMarkerTimer(vocalizer, g_fMarkDuration);
    }

    // All plugin-generated chat shares one cooldown per speaker. A player cannot
    // bypass it by alternating vocalizer phrases, SmartLook, and player sprays.
    if (!TryUseSharedPlayerChatCooldown(vocalizer))
    {
        return;
    }

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsHumanChatRecipient(recipient))
        {
            continue;
        }

        MoreVocalizeLanguage language = GetMoreVocalizeLanguage(recipient);
        char text[128];
        char punctuation[4];
        char message[192];

        GetLocalizedPhrase(phrase, language, text, sizeof(text), punctuation, sizeof(punctuation));

        if (target > 0 && IsClientInGame(target))
        {
            Format(message, sizeof(message), "%s, %N%s", text, target, punctuation);
        }
        else
        {
            Format(message, sizeof(message), "%s%s", text, punctuation);
        }

        CPrintToChatEx(
            recipient,
            vocalizer,
            "{teamcolor}%N {default}: %s",
            vocalizer,
            message
        );
    }
}

void HandleManualSmartLook(int vocalizer)
{
    int directEntity = -1;
    float hitPosition[3];
    float hitNormal[3];
    bool didHit = TraceLookRay(vocalizer, directEntity, hitPosition, hitNormal);

    int target = FindVisibleMarkableTarget(
        vocalizer,
        directEntity,
        hitPosition
    );
    if (target > 0)
    {
        UsefulItem item = GetUsefulItem(target);
        char specialName[32];
        bool isSpecialInfected = GetSpecialInfectedName(target, specialName, sizeof(specialName));

        if (item != ITEM_NONE || isSpecialInfected)
        {
            // Vocalizer phrases, manual SmartLook, and accepted player sprays
            // share one chat cooldown per player. Markers still work while chat
            // is suppressed by the cooldown.
            if (TryUseSharedPlayerChatCooldown(vocalizer))
            {
                BroadcastSmartLookMessage(vocalizer, item, specialName, isSpecialInfected);
            }

            float duration = g_fMarkDuration;
            ApplyTemporaryGlow(vocalizer, target, item != ITEM_NONE);
            CreateDistanceScaledEntityMarkerSprites(
                vocalizer,
                target
            );
            g_iClientMarkerLightRef[vocalizer] =
                CreateMarkerLightForMarker(
                    GetFirstValidClientMarkerSpriteRef(vocalizer),
                    g_iClientMarkerGlowRef[vocalizer]
                );
            StartClientMarkerTimer(vocalizer, duration);
            return;
        }
    }

    // Survivors and any infected character that is not a supported special target
    // are deliberately never given a glow or sprite marker.
    if (directEntity > 0 && IsCharacterEntity(directEntity))
    {
        DebugLog("Manual smartlook ignored character entity %d.", directEntity);
        return;
    }

    if (didHit)
    {
        CreateDistanceScaledWorldMarkerSprites(
            vocalizer,
            hitPosition,
            hitNormal
        );
        g_iClientMarkerLightRef[vocalizer] =
            CreateMarkerLightForMarker(
                GetFirstValidClientMarkerSpriteRef(vocalizer),
                INVALID_ENT_REFERENCE
            );
        StartClientMarkerTimer(vocalizer, g_fEmptyDuration);
    }
}

void BroadcastSmartLookMessage(
    int vocalizer,
    UsefulItem item,
    const char[] specialName,
    bool isSpecialInfected
)
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsHumanChatRecipient(recipient))
        {
            continue;
        }

        char targetText[128];

        if (isSpecialInfected)
        {
            // Special-infected names intentionally stay unchanged for every language.
            strcopy(targetText, sizeof(targetText), specialName);
        }
        else
        {
            GetLocalizedItemName(
                item,
                GetMoreVocalizeLanguage(recipient),
                targetText,
                sizeof(targetText)
            );
        }

        CPrintToChatEx(
            recipient,
            vocalizer,
            "{teamcolor}%N {default}: %s!",
            vocalizer,
            targetText
        );
    }
}

bool IsHumanChatRecipient(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

MoreVocalizeLanguage GetMoreVocalizeLanguage(int client)
{
    int language = GetClientLanguage(client);

    char code[16];
    char languageName[64];
    GetLanguageInfo(language, code, sizeof(code), languageName, sizeof(languageName));

    if (StrEqual(code, "es", false))
    {
        return MV_LANG_ES;
    }

    if (StrEqual(code, "pt", false)
        || StrEqual(code, "bp", false)
        || StrEqual(code, "pt-BR", false))
    {
        return MV_LANG_PTBR;
    }

    return MV_LANG_EN;
}

VocalPhrase GetVocalPhrase(const char[] args)
{
    if (CommandStartsWith(args, "PlayerThanks")) return PHRASE_THANKS;
    if (CommandStartsWith(args, "PlayerYes")) return PHRASE_YES;
    if (CommandStartsWith(args, "PlayerNo")) return PHRASE_NO;
    if (CommandStartsWith(args, "PlayerNiceShot")) return PHRASE_NICE_SHOT;
    if (CommandStartsWith(args, "iMT_PlayerNiceShot")) return PHRASE_NICE_SHOT;
    if (CommandStartsWith(args, "PlayerSorry")) return PHRASE_SORRY;
    if (CommandStartsWith(args, "PlayerAskReady")) return PHRASE_ASK_READY;
    if (CommandStartsWith(args, "PlayerReady")) return PHRASE_READY;
    if (CommandStartsWith(args, "PlayerWaitHere")) return PHRASE_WAIT;
    if (CommandStartsWith(args, "PlayerWait")) return PHRASE_WAIT;
    if (CommandStartsWith(args, "PlayerWatchOutBehind")) return PHRASE_BEHIND;
    if (CommandStartsWith(args, "PlayerAreaClear")) return PHRASE_CLEAR;
    if (CommandStartsWith(args, "PlayerYouAreWelcome")) return PHRASE_WELCOME;
    if (CommandStartsWith(args, "PlayerImWithYou")) return PHRASE_WITH_YOU;
    if (CommandStartsWith(args, "PlayerToTheRescue")) return PHRASE_COMING;
    if (CommandStartsWith(args, "PlayerLookOut")) return PHRASE_LOOK_OUT;
    if (CommandStartsWith(args, "PlayerAnswerLostCall")) return PHRASE_HERE;
    if (CommandStartsWith(args, "PlayerStayTogether")) return PHRASE_STAY_TOGETHER;
    if (CommandStartsWith(args, "PlayerAlertGiveItem")) return PHRASE_TAKE_THIS;
    if (CommandStartsWith(args, "PlayerLeadOn")) return PHRASE_LEAD_ON;
    if (CommandStartsWith(args, "PlayerHurryUp")) return PHRASE_HURRY;
    if (CommandStartsWith(args, "PlayerHelp")) return PHRASE_HELP;
    if (CommandStartsWith(args, "PlayerMoveOn")) return PHRASE_MOVE_ON;
    if (CommandStartsWith(args, "PlayerFollowMe")) return PHRASE_FOLLOW_ME;
    if (CommandStartsWith(args, "PlayerBackUp")) return PHRASE_BACK_UP;
    if (CommandStartsWith(args, "PlayerCoverMe")) return PHRASE_COVER_ME;
    if (CommandStartsWith(args, "AskForHealth2")) return PHRASE_NEED_HEALTH;
    if (CommandStartsWith(args, "PlayerNiceJob")) return PHRASE_NICE_JOB;

    return PHRASE_NONE;
}

void GetLocalizedPhrase(
    VocalPhrase phrase,
    MoreVocalizeLanguage language,
    char[] text,
    int textLength,
    char[] punctuation,
    int punctuationLength
)
{
    if (phrase == PHRASE_ASK_READY)
    {
        strcopy(punctuation, punctuationLength, "?");
    }
    else
    {
        strcopy(punctuation, punctuationLength, "!");
    }

    switch (language)
    {
        case MV_LANG_ES:
        {
            switch (phrase)
            {
                case PHRASE_THANKS: strcopy(text, textLength, "Gracias");
                case PHRASE_YES: strcopy(text, textLength, "Sí");
                case PHRASE_NO: strcopy(text, textLength, "No");
                case PHRASE_NICE_SHOT: strcopy(text, textLength, "Buen tiro");
                case PHRASE_SORRY: strcopy(text, textLength, "Lo siento");
                case PHRASE_ASK_READY: strcopy(text, textLength, "¿Listo");
                case PHRASE_READY: strcopy(text, textLength, "Listo");
                case PHRASE_WAIT: strcopy(text, textLength, "Espera");
                case PHRASE_BEHIND: strcopy(text, textLength, "Detrás de nosotros");
                case PHRASE_CLEAR: strcopy(text, textLength, "Área despejada");
                case PHRASE_WELCOME: strcopy(text, textLength, "De nada");
                case PHRASE_WITH_YOU: strcopy(text, textLength, "Estoy contigo");
                case PHRASE_COMING: strcopy(text, textLength, "Ya voy");
                case PHRASE_LOOK_OUT: strcopy(text, textLength, "Cuidado");
                case PHRASE_HERE: strcopy(text, textLength, "Estoy aquí");
                case PHRASE_STAY_TOGETHER: strcopy(text, textLength, "Manténganse juntos");
                case PHRASE_TAKE_THIS: strcopy(text, textLength, "Toma esto");
                case PHRASE_LEAD_ON: strcopy(text, textLength, "Adelante");
                case PHRASE_HURRY: strcopy(text, textLength, "Date prisa");
                case PHRASE_HELP: strcopy(text, textLength, "Ayúdame");
                case PHRASE_MOVE_ON: strcopy(text, textLength, "Avancen");
                case PHRASE_FOLLOW_ME: strcopy(text, textLength, "Sígueme");
                case PHRASE_BACK_UP: strcopy(text, textLength, "Retrocede");
                case PHRASE_COVER_ME: strcopy(text, textLength, "Cúbreme");
                case PHRASE_NEED_HEALTH: strcopy(text, textLength, "Necesito salud");
                case PHRASE_NICE_JOB: strcopy(text, textLength, "Buen trabajo");
                case PHRASE_DEAD: strcopy(text, textLength, "Estoy muerto");
                default: strcopy(text, textLength, "Vocalización");
            }
        }
        case MV_LANG_PTBR:
        {
            switch (phrase)
            {
                case PHRASE_THANKS: strcopy(text, textLength, "Valeu");
                case PHRASE_YES: strcopy(text, textLength, "Sim");
                case PHRASE_NO: strcopy(text, textLength, "Não");
                case PHRASE_NICE_SHOT: strcopy(text, textLength, "Belo tiro");
                case PHRASE_SORRY: strcopy(text, textLength, "Desculpa");
                case PHRASE_ASK_READY: strcopy(text, textLength, "Pronto");
                case PHRASE_READY: strcopy(text, textLength, "Pronto");
                case PHRASE_WAIT: strcopy(text, textLength, "Espera");
                case PHRASE_BEHIND: strcopy(text, textLength, "Atrás de nós");
                case PHRASE_CLEAR: strcopy(text, textLength, "Área limpa");
                case PHRASE_WELCOME: strcopy(text, textLength, "De nada");
                case PHRASE_WITH_YOU: strcopy(text, textLength, "Estou com você");
                case PHRASE_COMING: strcopy(text, textLength, "Estou indo");
                case PHRASE_LOOK_OUT: strcopy(text, textLength, "Cuidado");
                case PHRASE_HERE: strcopy(text, textLength, "Estou aqui");
                case PHRASE_STAY_TOGETHER: strcopy(text, textLength, "Fiquem juntos");
                case PHRASE_TAKE_THIS: strcopy(text, textLength, "Pegue isto");
                case PHRASE_LEAD_ON: strcopy(text, textLength, "Pode ir");
                case PHRASE_HURRY: strcopy(text, textLength, "Rápido");
                case PHRASE_HELP: strcopy(text, textLength, "Me ajude");
                case PHRASE_MOVE_ON: strcopy(text, textLength, "Sigam em frente");
                case PHRASE_FOLLOW_ME: strcopy(text, textLength, "Siga-me");
                case PHRASE_BACK_UP: strcopy(text, textLength, "Recue");
                case PHRASE_COVER_ME: strcopy(text, textLength, "Me dê cobertura");
                case PHRASE_NEED_HEALTH: strcopy(text, textLength, "Preciso de vida");
                case PHRASE_NICE_JOB: strcopy(text, textLength, "Bom trabalho");
                case PHRASE_DEAD: strcopy(text, textLength, "Estou morto");
                default: strcopy(text, textLength, "Vocalização");
            }
        }
        default:
        {
            switch (phrase)
            {
                case PHRASE_THANKS: strcopy(text, textLength, "Thanks");
                case PHRASE_YES: strcopy(text, textLength, "Yes");
                case PHRASE_NO: strcopy(text, textLength, "No");
                case PHRASE_NICE_SHOT: strcopy(text, textLength, "Nice shot");
                case PHRASE_SORRY: strcopy(text, textLength, "Sorry");
                case PHRASE_ASK_READY: strcopy(text, textLength, "Ready");
                case PHRASE_READY: strcopy(text, textLength, "Ready");
                case PHRASE_WAIT: strcopy(text, textLength, "Wait");
                case PHRASE_BEHIND: strcopy(text, textLength, "Behind us");
                case PHRASE_CLEAR: strcopy(text, textLength, "Area clear");
                case PHRASE_WELCOME: strcopy(text, textLength, "You're welcome");
                case PHRASE_WITH_YOU: strcopy(text, textLength, "I'm with you");
                case PHRASE_COMING: strcopy(text, textLength, "I'm coming");
                case PHRASE_LOOK_OUT: strcopy(text, textLength, "Look out");
                case PHRASE_HERE: strcopy(text, textLength, "I'm here");
                case PHRASE_STAY_TOGETHER: strcopy(text, textLength, "Stay together");
                case PHRASE_TAKE_THIS: strcopy(text, textLength, "Take this");
                case PHRASE_LEAD_ON: strcopy(text, textLength, "Lead on");
                case PHRASE_HURRY: strcopy(text, textLength, "Hurry up");
                case PHRASE_HELP: strcopy(text, textLength, "Help me");
                case PHRASE_MOVE_ON: strcopy(text, textLength, "Move on");
                case PHRASE_FOLLOW_ME: strcopy(text, textLength, "Follow me");
                case PHRASE_BACK_UP: strcopy(text, textLength, "Back up");
                case PHRASE_COVER_ME: strcopy(text, textLength, "Cover me");
                case PHRASE_NEED_HEALTH: strcopy(text, textLength, "I need health");
                case PHRASE_NICE_JOB: strcopy(text, textLength, "Nice job");
                case PHRASE_DEAD: strcopy(text, textLength, "I'm dead");
                default: strcopy(text, textLength, "Vocalization");
            }
        }
    }
}

int FindVisiblePlayerTarget(int client)
{
    int directEntity = -1;
    float hitPosition[3];
    float hitNormal[3];
    TraceLookRay(client, directEntity, hitPosition, hitNormal);

    int candidates[3];
    candidates[0] = directEntity;
    candidates[1] = GetClientAimTarget(client, false);
    candidates[2] = TraceLookHull(client);

    for (int i = 0; i < sizeof(candidates); i++)
    {
        int entity = candidates[i];

        if (entity <= 0 || entity > MaxClients || entity == client)
        {
            continue;
        }

        if (IsDuplicateCandidate(candidates, i, entity))
        {
            continue;
        }

        if (!IsClientInGame(entity) || !IsPlayerAlive(entity))
        {
            continue;
        }

        int team = GetClientTeam(entity);
        if (team != 2 && team != 3)
        {
            continue;
        }

        if (HasClearViewToEntity(client, entity))
        {
            return entity;
        }
    }

    return -1;
}

int FindVisibleMarkableTarget(
    int client,
    int directEntity,
    const float lookEndPosition[3]
)
{
    int candidates[3];
    candidates[0] = directEntity;
    candidates[1] = GetClientAimTarget(client, false);
    candidates[2] = TraceLookHull(client);

    // Preserve the old behavior first: an exact ray, aim-target, or hull match
    // always wins over the wider proximity fallback.
    for (int i = 0; i < sizeof(candidates); i++)
    {
        int entity = candidates[i];

        if (!IsUsableEntity(entity)
            || entity == client
            || entity == GetObservedPlayer(client))
        {
            continue;
        }

        if (IsDuplicateCandidate(candidates, i, entity))
        {
            continue;
        }

        char specialName[32];
        bool markable = GetUsefulItem(entity) != ITEM_NONE
            || GetSpecialInfectedName(entity, specialName, sizeof(specialName));

        if (!markable)
        {
            continue;
        }

        if (HasClearViewToEntity(client, entity))
        {
            return entity;
        }
    }

    // If the crosshair was slightly off, search for the nearest markable entity
    // inside a narrow tube around the player's complete look path.
    return FindMarkableTargetNearLookPath(client, lookEndPosition);
}

int FindMarkableTargetNearLookPath(
    int client,
    const float lookEndPosition[3]
)
{
    if (g_fSmartLookProximityRadius <= 0.0)
    {
        return -1;
    }

    float eyePosition[3];
    GetClientEyePosition(client, eyePosition);

    int observedPlayer = GetObservedPlayer(client);
    int nearestEntity = -1;
    float nearestPathDistance = g_fSmartLookProximityRadius + 1.0;
    float nearestViewerDistance = 0.0;
    int maximumEntities = GetMaxEntities();

    for (int entity = 1; entity < maximumEntities; entity++)
    {
        if (!IsUsableEntity(entity)
            || entity == client
            || entity == observedPlayer)
        {
            continue;
        }

        char specialName[32];
        bool markable = GetUsefulItem(entity) != ITEM_NONE
            || GetSpecialInfectedName(entity, specialName, sizeof(specialName));

        if (!markable)
        {
            continue;
        }

        float entityPosition[3];
        if (!GetEntityAimPosition(entity, entityPosition))
        {
            continue;
        }

        float pathDistance = GetPointToLineSegmentDistance(
            entityPosition,
            eyePosition,
            lookEndPosition
        );

        if (pathDistance > g_fSmartLookProximityRadius)
        {
            continue;
        }

        float viewerDistance = GetVectorDistance(eyePosition, entityPosition);

        // Prefer the entity closest to the crosshair path. If two targets are
        // effectively equal, prefer the one nearer to the player.
        if (nearestEntity > 0
            && pathDistance >= nearestPathDistance - 0.01
            && (pathDistance > nearestPathDistance + 0.01
                || viewerDistance >= nearestViewerDistance))
        {
            continue;
        }

        if (!HasClearViewToEntity(client, entity))
        {
            continue;
        }

        nearestEntity = entity;
        nearestPathDistance = pathDistance;
        nearestViewerDistance = viewerDistance;
    }

    if (nearestEntity > 0)
    {
        DebugLog(
            "Smartlook proximity selected entity %d at %.1f units from the look path.",
            nearestEntity,
            nearestPathDistance
        );
    }

    return nearestEntity;
}

float GetPointToLineSegmentDistance(
    const float point[3],
    const float segmentStart[3],
    const float segmentEnd[3]
)
{
    float segment[3];
    float pointOffset[3];

    segment[0] = segmentEnd[0] - segmentStart[0];
    segment[1] = segmentEnd[1] - segmentStart[1];
    segment[2] = segmentEnd[2] - segmentStart[2];

    pointOffset[0] = point[0] - segmentStart[0];
    pointOffset[1] = point[1] - segmentStart[1];
    pointOffset[2] = point[2] - segmentStart[2];

    float segmentLengthSquared =
        segment[0] * segment[0]
        + segment[1] * segment[1]
        + segment[2] * segment[2];

    if (segmentLengthSquared <= 0.0)
    {
        return GetVectorDistance(point, segmentStart);
    }

    float fraction =
        (
            pointOffset[0] * segment[0]
            + pointOffset[1] * segment[1]
            + pointOffset[2] * segment[2]
        )
        / segmentLengthSquared;

    if (fraction < 0.0)
    {
        fraction = 0.0;
    }
    else if (fraction > 1.0)
    {
        fraction = 1.0;
    }

    float closestPoint[3];
    closestPoint[0] = segmentStart[0] + segment[0] * fraction;
    closestPoint[1] = segmentStart[1] + segment[1] * fraction;
    closestPoint[2] = segmentStart[2] + segment[2] * fraction;

    return GetVectorDistance(point, closestPoint);
}

bool IsDuplicateCandidate(const int[] candidates, int currentIndex, int entity)
{
    for (int i = 0; i < currentIndex; i++)
    {
        if (candidates[i] == entity)
        {
            return true;
        }
    }

    return false;
}

bool TraceLookRay(int client, int &entity, float hitPosition[3], float hitNormal[3])
{
    float eyePosition[3];
    float eyeAngles[3];
    float lookDirection[3];
    float endPosition[3];

    GetClientEyePosition(client, eyePosition);
    GetClientEyeAngles(client, eyeAngles);
    GetAngleVectors(eyeAngles, lookDirection, NULL_VECTOR, NULL_VECTOR);

    float distance = g_fTraceDistance;
    endPosition[0] = eyePosition[0] + lookDirection[0] * distance;
    endPosition[1] = eyePosition[1] + lookDirection[1] * distance;
    endPosition[2] = eyePosition[2] + lookDirection[2] * distance;

    Handle trace = TR_TraceRayFilterEx(
        eyePosition,
        endPosition,
        MASK_SHOT,
        RayType_EndPoint,
        TraceFilter_NoViewer,
        client
    );

    bool didHit = TR_DidHit(trace);
    entity = -1;

    // The proximity fallback uses this as the end of the look-path segment.
    hitPosition[0] = endPosition[0];
    hitPosition[1] = endPosition[1];
    hitPosition[2] = endPosition[2];
    hitNormal[0] = 0.0;
    hitNormal[1] = 0.0;
    hitNormal[2] = 0.0;

    if (didHit)
    {
        entity = TR_GetEntityIndex(trace);
        TR_GetEndPosition(hitPosition, trace);
        TR_GetPlaneNormal(trace, hitNormal);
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

    float distance = g_fTraceDistance;
    endPosition[0] = eyePosition[0] + lookDirection[0] * distance;
    endPosition[1] = eyePosition[1] + lookDirection[1] * distance;
    endPosition[2] = eyePosition[2] + lookDirection[2] * distance;

    float hullSize = g_fTraceHull;
    float mins[3] = {-8.0, -8.0, -8.0};
    float maxs[3] = {8.0, 8.0, 8.0};

    mins[0] = -hullSize;
    mins[1] = -hullSize;
    mins[2] = -hullSize;
    maxs[0] = hullSize;
    maxs[1] = hullSize;
    maxs[2] = hullSize;

    Handle trace = TR_TraceHullFilterEx(
        eyePosition,
        endPosition,
        mins,
        maxs,
        MASK_SHOT,
        TraceFilter_NoViewer,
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

bool HasClearViewToEntity(int viewer, int target)
{
    float eyePosition[3];
    float targetPosition[3];

    GetClientEyePosition(viewer, eyePosition);
    if (!GetEntityAimPosition(target, targetPosition))
    {
        return false;
    }

    Handle trace = TR_TraceRayFilterEx(
        eyePosition,
        targetPosition,
        MASK_SHOT,
        RayType_EndPoint,
        TraceFilter_NoViewer,
        viewer
    );

    bool clear = true;
    if (TR_DidHit(trace))
    {
        int hitEntity = TR_GetEntityIndex(trace);
        float fraction = TR_GetFraction(trace);
        clear = hitEntity == target || fraction >= 0.98;
    }

    delete trace;
    return clear;
}

bool TraceFilter_NoViewer(int entity, int contentsMask, any viewer)
{
    if (entity == viewer)
    {
        return false;
    }

    // A dead spectator's camera can originate inside the observed player's
    // collision bounds. Ignore that player so the trace follows the camera aim.
    return entity != GetObservedPlayer(viewer);
}

bool GetEntityAimPosition(int entity, float position[3])
{
    if (!GetEntityWorldOrigin(entity, position))
    {
        return false;
    }

    if (entity <= MaxClients)
    {
        position[2] += 40.0;
        return true;
    }

    if (HasSendProp(entity, "m_vecMins") && HasSendProp(entity, "m_vecMaxs"))
    {
        float mins[3];
        float maxs[3];
        GetEntPropVector(entity, Prop_Send, "m_vecMins", mins);
        GetEntPropVector(entity, Prop_Send, "m_vecMaxs", maxs);

        position[0] += (mins[0] + maxs[0]) * 0.5;
        position[1] += (mins[1] + maxs[1]) * 0.5;
        position[2] += (mins[2] + maxs[2]) * 0.5;
    }

    return true;
}

bool GetEntityWorldOrigin(int entity, float position[3])
{
    if (!IsUsableEntity(entity))
    {
        return false;
    }

    if (entity <= MaxClients)
    {
        GetClientAbsOrigin(entity, position);
        return true;
    }

    if (HasEntProp(entity, Prop_Send, "m_vecOrigin"))
    {
        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", position);
        return true;
    }

    if (HasEntProp(entity, Prop_Data, "m_vecAbsOrigin"))
    {
        GetEntPropVector(entity, Prop_Data, "m_vecAbsOrigin", position);
        return true;
    }

    if (HasEntProp(entity, Prop_Data, "m_vecOrigin"))
    {
        GetEntPropVector(entity, Prop_Data, "m_vecOrigin", position);
        return true;
    }

    return false;
}

bool IsUsableEntity(int entity)
{
    if (entity <= 0)
    {
        return false;
    }

    if (entity <= MaxClients)
    {
        return IsClientInGame(entity);
    }

    return IsValidEntity(entity);
}

bool IsCharacterEntity(int entity)
{
    if (entity <= 0)
    {
        return false;
    }

    if (entity <= MaxClients)
    {
        if (!IsClientInGame(entity))
        {
            return false;
        }

        int team = GetClientTeam(entity);
        return team == 2 || team == 3;
    }

    if (!IsValidEntity(entity))
    {
        return false;
    }

    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, "infected", false)
        || StrEqual(classname, "witch", false)
        || StrEqual(classname, "witch_bride", false);
}

bool GetSpecialInfectedName(int entity, char[] buffer, int maxLength)
{
    if (entity > 0 && entity <= MaxClients)
    {
        if (!IsClientInGame(entity) || !IsPlayerAlive(entity) || GetClientTeam(entity) != 3)
        {
            return false;
        }

        if (HasSendProp(entity, "m_isGhost") && GetEntProp(entity, Prop_Send, "m_isGhost") != 0)
        {
            return false;
        }

        int zombieClass = GetEntProp(entity, Prop_Send, "m_zombieClass");
        switch (zombieClass)
        {
            case 1: strcopy(buffer, maxLength, "Smoker");
            case 2: strcopy(buffer, maxLength, "Boomer");
            case 3: strcopy(buffer, maxLength, "Hunter");
            case 4: strcopy(buffer, maxLength, "Spitter");
            case 5: strcopy(buffer, maxLength, "Jockey");
            case 6: strcopy(buffer, maxLength, "Charger");
            case 8: strcopy(buffer, maxLength, "Tank");
            default: strcopy(buffer, maxLength, "Special Infected");
        }

        return true;
    }

    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }

    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));

    if (StrEqual(classname, "witch", false) || StrEqual(classname, "witch_bride", false))
    {
        strcopy(buffer, maxLength, "Witch");
        return true;
    }

    return false;
}

UsefulItem GetUsefulItem(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return ITEM_NONE;
    }

    if (HasSendProp(entity, "m_hOwnerEntity"))
    {
        int owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
        if (owner > 0)
        {
            return ITEM_NONE;
        }
    }

    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));

    // Viewmodel entities can use real weapon models but are not world items.
    // Some, such as predicted_viewmodel, also have no networked m_vecOrigin.
    if (StrContains(classname, "viewmodel", false) != -1)
    {
        return ITEM_NONE;
    }

    if (StrEqual(classname, "weapon_ammo_spawn", false)) return ITEM_AMMO;
    if (StrEqual(classname, "upgrade_laser_sight", false)) return ITEM_LASER_SIGHTS;
    if (StrEqual(classname, "upgrade_ammo_explosive", false)) return ITEM_EXPLOSIVE_AMMO;
    if (StrEqual(classname, "upgrade_ammo_incendiary", false)) return ITEM_INCENDIARY_AMMO;
    if (ClassIs(classname, "weapon_upgradepack_explosive")) return ITEM_EXPLOSIVE_AMMO;
    if (ClassIs(classname, "weapon_upgradepack_incendiary")) return ITEM_INCENDIARY_AMMO;

    if (ClassIs(classname, "weapon_first_aid_kit")) return ITEM_FIRST_AID;
    if (ClassIs(classname, "weapon_defibrillator")) return ITEM_DEFIBRILLATOR;
    if (ClassIs(classname, "weapon_pain_pills")) return ITEM_PAIN_PILLS;
    if (ClassIs(classname, "weapon_adrenaline")) return ITEM_ADRENALINE;
    if (ClassIs(classname, "weapon_molotov")) return ITEM_MOLOTOV;
    if (ClassIs(classname, "weapon_pipe_bomb")) return ITEM_PIPE_BOMB;
    if (ClassIs(classname, "weapon_vomitjar")) return ITEM_BILE_JAR;

    if (ClassIs(classname, "weapon_pistol_magnum")) return ITEM_MAGNUM;
    if (ClassIs(classname, "weapon_pistol")) return ITEM_PISTOL;
    if (ClassIs(classname, "weapon_smg_silenced")) return ITEM_SILENCED_SMG;
    if (ClassIs(classname, "weapon_smg_mp5")) return ITEM_MP5;
    if (ClassIs(classname, "weapon_smg")) return ITEM_SMG;
    if (ClassIs(classname, "weapon_pumpshotgun")) return ITEM_PUMP_SHOTGUN;
    if (ClassIs(classname, "weapon_shotgun_chrome")) return ITEM_CHROME_SHOTGUN;
    if (ClassIs(classname, "weapon_autoshotgun")) return ITEM_AUTO_SHOTGUN;
    if (ClassIs(classname, "weapon_shotgun_spas")) return ITEM_SPAS_SHOTGUN;
    if (ClassIs(classname, "weapon_rifle_ak47")) return ITEM_AK47;
    if (ClassIs(classname, "weapon_rifle_desert")) return ITEM_DESERT_RIFLE;
    if (ClassIs(classname, "weapon_rifle_sg552")) return ITEM_SG552;
    if (ClassIs(classname, "weapon_rifle_m60")) return ITEM_M60;
    if (ClassIs(classname, "weapon_rifle")) return ITEM_RIFLE;
    if (ClassIs(classname, "weapon_hunting_rifle")) return ITEM_HUNTING_RIFLE;
    if (ClassIs(classname, "weapon_sniper_military")) return ITEM_MILITARY_SNIPER;
    if (ClassIs(classname, "weapon_sniper_scout")) return ITEM_SCOUT;
    if (ClassIs(classname, "weapon_sniper_awp")) return ITEM_AWP;
    if (ClassIs(classname, "weapon_grenade_launcher")) return ITEM_GRENADE_LAUNCHER;
    if (ClassIs(classname, "weapon_chainsaw")) return ITEM_CHAINSAW;
    if (ClassIs(classname, "weapon_melee"))
    {
        UsefulItem melee = GetUsefulItemFromModel(entity);
        return melee != ITEM_NONE ? melee : ITEM_MELEE;
    }

    if (ClassIs(classname, "weapon_gascan")) return ITEM_GAS_CAN;
    if (ClassIs(classname, "weapon_propanetank")) return ITEM_PROPANE_TANK;
    if (ClassIs(classname, "weapon_oxygentank")) return ITEM_OXYGEN_TANK;
    if (ClassIs(classname, "weapon_fireworkcrate")) return ITEM_FIREWORKS;
    if (ClassIs(classname, "weapon_gnome")) return ITEM_GNOME;
    if (ClassIs(classname, "weapon_cola_bottles")) return ITEM_COLA;

    if (StrEqual(classname, "prop_minigun", false)
        || StrEqual(classname, "prop_mounted_machine_gun", false)
        || StrEqual(classname, "prop_mounted_machine_gun_l4d1", false))
    {
        return ITEM_MINIGUN;
    }

    UsefulItem modelItem = GetUsefulItemFromModel(entity);
    if (modelItem != ITEM_NONE)
    {
        return modelItem;
    }

    return ITEM_NONE;
}

bool ClassIs(const char[] classname, const char[] baseClassname)
{
    if (StrEqual(classname, baseClassname, false))
    {
        return true;
    }

    char spawnClassname[64];
    Format(spawnClassname, sizeof(spawnClassname), "%s_spawn", baseClassname);
    return StrEqual(classname, spawnClassname, false);
}

UsefulItem GetUsefulItemFromModel(int entity)
{
    char model[PLATFORM_MAX_PATH];
    char modelFile[PLATFORM_MAX_PATH];

    int length = GetEntPropString(entity, Prop_Data, "m_ModelName", model, sizeof(model));
    if (length <= 1)
    {
        return ITEM_NONE;
    }

    GetModelFileNameLower(model, modelFile, sizeof(modelFile));

    if (StrEqual(modelFile, "ammo_stack.mdl", false)
        || StrEqual(modelFile, "coffeeammo.mdl", false)) return ITEM_AMMO;
    if (StrEqual(modelFile, "w_eq_medkit.mdl", false)) return ITEM_FIRST_AID;
    if (StrContains(modelFile, "w_eq_defibrillator", false) == 0) return ITEM_DEFIBRILLATOR;
    if (StrEqual(modelFile, "w_eq_painpills.mdl", false)) return ITEM_PAIN_PILLS;
    if (StrEqual(modelFile, "w_eq_adrenaline.mdl", false)) return ITEM_ADRENALINE;
    if (StrEqual(modelFile, "w_eq_molotov.mdl", false)) return ITEM_MOLOTOV;
    if (StrEqual(modelFile, "w_eq_pipebomb.mdl", false)) return ITEM_PIPE_BOMB;
    if (StrEqual(modelFile, "w_eq_bile_flask.mdl", false)) return ITEM_BILE_JAR;
    if (StrEqual(modelFile, "w_eq_explosive_ammopack.mdl", false)
        || StrEqual(modelFile, "exploding_ammo.mdl", false)) return ITEM_EXPLOSIVE_AMMO;
    if (StrEqual(modelFile, "w_eq_incendiary_ammopack.mdl", false)
        || StrEqual(modelFile, "incendiary_ammo.mdl", false)) return ITEM_INCENDIARY_AMMO;
    if (StrEqual(modelFile, "w_laser_sights.mdl", false)) return ITEM_LASER_SIGHTS;

    if (StrEqual(modelFile, "w_pistol_a.mdl", false)
        || StrEqual(modelFile, "w_pistol_b.mdl", false)
        || StrEqual(modelFile, "w_pistol_a_dual.mdl", false)) return ITEM_PISTOL;
    if (StrEqual(modelFile, "w_desert_eagle.mdl", false)) return ITEM_MAGNUM;
    if (StrEqual(modelFile, "w_smg_uzi.mdl", false)) return ITEM_SMG;
    if (StrEqual(modelFile, "w_smg_a.mdl", false)) return ITEM_SILENCED_SMG;
    if (StrEqual(modelFile, "w_smg_mp5.mdl", false)) return ITEM_MP5;
    if (StrEqual(modelFile, "w_pumpshotgun_a.mdl", false)) return ITEM_PUMP_SHOTGUN;
    if (StrEqual(modelFile, "w_shotgun.mdl", false)) return ITEM_CHROME_SHOTGUN;
    if (StrEqual(modelFile, "w_autoshot_m4super.mdl", false)) return ITEM_AUTO_SHOTGUN;
    if (StrEqual(modelFile, "w_shotgun_spas.mdl", false)) return ITEM_SPAS_SHOTGUN;
    if (StrEqual(modelFile, "w_rifle_m16a2.mdl", false)
        || StrEqual(modelFile, "w_rifle_b.mdl", false)) return ITEM_RIFLE;
    if (StrEqual(modelFile, "w_rifle_ak47.mdl", false)) return ITEM_AK47;
    if (StrEqual(modelFile, "w_desert_rifle.mdl", false)) return ITEM_DESERT_RIFLE;
    if (StrEqual(modelFile, "w_rifle_sg552.mdl", false)) return ITEM_SG552;
    if (StrEqual(modelFile, "w_sniper_mini14.mdl", false)) return ITEM_HUNTING_RIFLE;
    if (StrEqual(modelFile, "w_sniper_military.mdl", false)) return ITEM_MILITARY_SNIPER;
    if (StrEqual(modelFile, "w_sniper_scout.mdl", false)) return ITEM_SCOUT;
    if (StrEqual(modelFile, "w_sniper_awp.mdl", false)) return ITEM_AWP;
    if (StrEqual(modelFile, "w_grenade_launcher.mdl", false)) return ITEM_GRENADE_LAUNCHER;
    if (StrEqual(modelFile, "w_chainsaw.mdl", false)) return ITEM_CHAINSAW;

    if (StrEqual(modelFile, "w_bat.mdl", false)) return ITEM_BASEBALL_BAT;
    if (StrEqual(modelFile, "w_cricket_bat.mdl", false)) return ITEM_CRICKET_BAT;
    if (StrEqual(modelFile, "w_crowbar.mdl", false)) return ITEM_CROWBAR;
    if (StrEqual(modelFile, "w_electric_guitar.mdl", false)) return ITEM_ELECTRIC_GUITAR;
    if (StrEqual(modelFile, "w_fireaxe.mdl", false)) return ITEM_FIRE_AXE;
    if (StrEqual(modelFile, "w_frying_pan.mdl", false)) return ITEM_FRYING_PAN;
    if (StrEqual(modelFile, "w_katana.mdl", false)) return ITEM_KATANA;
    if (StrEqual(modelFile, "w_knife_t.mdl", false)) return ITEM_KNIFE;
    if (StrEqual(modelFile, "w_machete.mdl", false)) return ITEM_MACHETE;
    if (StrEqual(modelFile, "w_tonfa.mdl", false)) return ITEM_TONFA;

    if (StrEqual(modelFile, "gascan001a.mdl", false)) return ITEM_GAS_CAN;
    if (StrEqual(modelFile, "propanecanister001a.mdl", false)) return ITEM_PROPANE_TANK;
    if (StrEqual(modelFile, "oxygentank01.mdl", false)) return ITEM_OXYGEN_TANK;
    if (StrEqual(modelFile, "explosive_box001.mdl", false)) return ITEM_FIREWORKS;
    if (StrEqual(modelFile, "gnome.mdl", false)) return ITEM_GNOME;
    if (StrEqual(modelFile, "w_cola.mdl", false)) return ITEM_COLA;
    if (StrEqual(modelFile, "w_minigun.mdl", false)) return ITEM_MINIGUN;
    if (StrEqual(modelFile, "50cal.mdl", false)) return ITEM_FIFTY_CAL;

    return ITEM_NONE;
}

void GetLocalizedItemName(
    UsefulItem item,
    MoreVocalizeLanguage language,
    char[] buffer,
    int maxLength
)
{
    switch (language)
    {
        case MV_LANG_ES:
        {
            switch (item)
            {
                case ITEM_AMMO: strcopy(buffer, maxLength, "Munición");
                case ITEM_FIRST_AID: strcopy(buffer, maxLength, "Botiquín");
                case ITEM_DEFIBRILLATOR: strcopy(buffer, maxLength, "Desfibrilador");
                case ITEM_PAIN_PILLS: strcopy(buffer, maxLength, "Analgésicos");
                case ITEM_ADRENALINE: strcopy(buffer, maxLength, "Adrenalina");
                case ITEM_MOLOTOV: strcopy(buffer, maxLength, "Molotov");
                case ITEM_PIPE_BOMB: strcopy(buffer, maxLength, "Bomba casera");
                case ITEM_BILE_JAR: strcopy(buffer, maxLength, "Frasco de bilis");
                case ITEM_EXPLOSIVE_AMMO: strcopy(buffer, maxLength, "Munición explosiva");
                case ITEM_INCENDIARY_AMMO: strcopy(buffer, maxLength, "Munición incendiaria");
                case ITEM_LASER_SIGHTS: strcopy(buffer, maxLength, "Miras láser");
                case ITEM_PISTOL: strcopy(buffer, maxLength, "Pistola");
                case ITEM_MAGNUM: strcopy(buffer, maxLength, "Magnum");
                case ITEM_SMG: strcopy(buffer, maxLength, "Subfusil");
                case ITEM_SILENCED_SMG: strcopy(buffer, maxLength, "Subfusil silenciado");
                case ITEM_MP5: strcopy(buffer, maxLength, "MP5");
                case ITEM_PUMP_SHOTGUN: strcopy(buffer, maxLength, "Escopeta de corredera");
                case ITEM_CHROME_SHOTGUN: strcopy(buffer, maxLength, "Escopeta cromada");
                case ITEM_AUTO_SHOTGUN: strcopy(buffer, maxLength, "Escopeta automática");
                case ITEM_SPAS_SHOTGUN: strcopy(buffer, maxLength, "Escopeta SPAS");
                case ITEM_RIFLE: strcopy(buffer, maxLength, "Rifle M16");
                case ITEM_AK47: strcopy(buffer, maxLength, "AK-47");
                case ITEM_DESERT_RIFLE: strcopy(buffer, maxLength, "Rifle de combate");
                case ITEM_SG552: strcopy(buffer, maxLength, "SG552");
                case ITEM_M60: strcopy(buffer, maxLength, "M60");
                case ITEM_HUNTING_RIFLE: strcopy(buffer, maxLength, "Rifle de caza");
                case ITEM_MILITARY_SNIPER: strcopy(buffer, maxLength, "Francotirador militar");
                case ITEM_SCOUT: strcopy(buffer, maxLength, "Scout");
                case ITEM_AWP: strcopy(buffer, maxLength, "AWP");
                case ITEM_GRENADE_LAUNCHER: strcopy(buffer, maxLength, "Lanzagranadas");
                case ITEM_CHAINSAW: strcopy(buffer, maxLength, "Motosierra");
                case ITEM_MELEE: strcopy(buffer, maxLength, "Arma cuerpo a cuerpo");
                case ITEM_BASEBALL_BAT: strcopy(buffer, maxLength, "Bate de béisbol");
                case ITEM_CRICKET_BAT: strcopy(buffer, maxLength, "Bate de críquet");
                case ITEM_CROWBAR: strcopy(buffer, maxLength, "Palanca");
                case ITEM_ELECTRIC_GUITAR: strcopy(buffer, maxLength, "Guitarra eléctrica");
                case ITEM_FIRE_AXE: strcopy(buffer, maxLength, "Hacha de bombero");
                case ITEM_FRYING_PAN: strcopy(buffer, maxLength, "Sartén");
                case ITEM_KATANA: strcopy(buffer, maxLength, "Katana");
                case ITEM_KNIFE: strcopy(buffer, maxLength, "Cuchillo");
                case ITEM_MACHETE: strcopy(buffer, maxLength, "Machete");
                case ITEM_TONFA: strcopy(buffer, maxLength, "Porra");
                case ITEM_GAS_CAN: strcopy(buffer, maxLength, "Bidón de gasolina");
                case ITEM_PROPANE_TANK: strcopy(buffer, maxLength, "Bombona de propano");
                case ITEM_OXYGEN_TANK: strcopy(buffer, maxLength, "Tanque de oxígeno");
                case ITEM_FIREWORKS: strcopy(buffer, maxLength, "Caja de fuegos artificiales");
                case ITEM_GNOME: strcopy(buffer, maxLength, "Gnomo");
                case ITEM_COLA: strcopy(buffer, maxLength, "Botellas de cola");
                case ITEM_MINIGUN: strcopy(buffer, maxLength, "Ametralladora");
                case ITEM_FIFTY_CAL: strcopy(buffer, maxLength, "Ametralladora calibre .50");
                default: strcopy(buffer, maxLength, "Objeto útil");
            }
        }
        case MV_LANG_PTBR:
        {
            switch (item)
            {
                case ITEM_AMMO: strcopy(buffer, maxLength, "Munição");
                case ITEM_FIRST_AID: strcopy(buffer, maxLength, "Kit médico");
                case ITEM_DEFIBRILLATOR: strcopy(buffer, maxLength, "Desfibrilador");
                case ITEM_PAIN_PILLS: strcopy(buffer, maxLength, "Analgésicos");
                case ITEM_ADRENALINE: strcopy(buffer, maxLength, "Adrenalina");
                case ITEM_MOLOTOV: strcopy(buffer, maxLength, "Molotov");
                case ITEM_PIPE_BOMB: strcopy(buffer, maxLength, "Bomba caseira");
                case ITEM_BILE_JAR: strcopy(buffer, maxLength, "Frasco de bile");
                case ITEM_EXPLOSIVE_AMMO: strcopy(buffer, maxLength, "Munição explosiva");
                case ITEM_INCENDIARY_AMMO: strcopy(buffer, maxLength, "Munição incendiária");
                case ITEM_LASER_SIGHTS: strcopy(buffer, maxLength, "Miras laser");
                case ITEM_PISTOL: strcopy(buffer, maxLength, "Pistola");
                case ITEM_MAGNUM: strcopy(buffer, maxLength, "Magnum");
                case ITEM_SMG: strcopy(buffer, maxLength, "Submetralhadora");
                case ITEM_SILENCED_SMG: strcopy(buffer, maxLength, "Submetralhadora silenciada");
                case ITEM_MP5: strcopy(buffer, maxLength, "MP5");
                case ITEM_PUMP_SHOTGUN: strcopy(buffer, maxLength, "Escopeta de bombeamento");
                case ITEM_CHROME_SHOTGUN: strcopy(buffer, maxLength, "Escopeta cromada");
                case ITEM_AUTO_SHOTGUN: strcopy(buffer, maxLength, "Escopeta automática");
                case ITEM_SPAS_SHOTGUN: strcopy(buffer, maxLength, "Escopeta SPAS");
                case ITEM_RIFLE: strcopy(buffer, maxLength, "Rifle M16");
                case ITEM_AK47: strcopy(buffer, maxLength, "AK-47");
                case ITEM_DESERT_RIFLE: strcopy(buffer, maxLength, "Rifle de combate");
                case ITEM_SG552: strcopy(buffer, maxLength, "SG552");
                case ITEM_M60: strcopy(buffer, maxLength, "M60");
                case ITEM_HUNTING_RIFLE: strcopy(buffer, maxLength, "Rifle de caça");
                case ITEM_MILITARY_SNIPER: strcopy(buffer, maxLength, "Rifle de precisão militar");
                case ITEM_SCOUT: strcopy(buffer, maxLength, "Scout");
                case ITEM_AWP: strcopy(buffer, maxLength, "AWP");
                case ITEM_GRENADE_LAUNCHER: strcopy(buffer, maxLength, "Lança-granadas");
                case ITEM_CHAINSAW: strcopy(buffer, maxLength, "Motosserra");
                case ITEM_MELEE: strcopy(buffer, maxLength, "Arma corpo a corpo");
                case ITEM_BASEBALL_BAT: strcopy(buffer, maxLength, "Taco de beisebol");
                case ITEM_CRICKET_BAT: strcopy(buffer, maxLength, "Taco de críquete");
                case ITEM_CROWBAR: strcopy(buffer, maxLength, "Pé de cabra");
                case ITEM_ELECTRIC_GUITAR: strcopy(buffer, maxLength, "Guitarra elétrica");
                case ITEM_FIRE_AXE: strcopy(buffer, maxLength, "Machado de incêndio");
                case ITEM_FRYING_PAN: strcopy(buffer, maxLength, "Frigideira");
                case ITEM_KATANA: strcopy(buffer, maxLength, "Katana");
                case ITEM_KNIFE: strcopy(buffer, maxLength, "Faca");
                case ITEM_MACHETE: strcopy(buffer, maxLength, "Facão");
                case ITEM_TONFA: strcopy(buffer, maxLength, "Cassetete");
                case ITEM_GAS_CAN: strcopy(buffer, maxLength, "Galão de gasolina");
                case ITEM_PROPANE_TANK: strcopy(buffer, maxLength, "Botijão de propano");
                case ITEM_OXYGEN_TANK: strcopy(buffer, maxLength, "Tanque de oxigênio");
                case ITEM_FIREWORKS: strcopy(buffer, maxLength, "Caixa de fogos de artifício");
                case ITEM_GNOME: strcopy(buffer, maxLength, "Gnomo");
                case ITEM_COLA: strcopy(buffer, maxLength, "Garrafas de cola");
                case ITEM_MINIGUN: strcopy(buffer, maxLength, "Metralhadora");
                case ITEM_FIFTY_CAL: strcopy(buffer, maxLength, "Metralhadora calibre .50");
                default: strcopy(buffer, maxLength, "Item útil");
            }
        }
        default:
        {
            switch (item)
            {
                case ITEM_AMMO: strcopy(buffer, maxLength, "Ammo");
                case ITEM_FIRST_AID: strcopy(buffer, maxLength, "First aid kit");
                case ITEM_DEFIBRILLATOR: strcopy(buffer, maxLength, "Defibrillator");
                case ITEM_PAIN_PILLS: strcopy(buffer, maxLength, "Pain pills");
                case ITEM_ADRENALINE: strcopy(buffer, maxLength, "Adrenaline");
                case ITEM_MOLOTOV: strcopy(buffer, maxLength, "Molotov");
                case ITEM_PIPE_BOMB: strcopy(buffer, maxLength, "Pipe bomb");
                case ITEM_BILE_JAR: strcopy(buffer, maxLength, "Bile jar");
                case ITEM_EXPLOSIVE_AMMO: strcopy(buffer, maxLength, "Explosive ammo");
                case ITEM_INCENDIARY_AMMO: strcopy(buffer, maxLength, "Incendiary ammo");
                case ITEM_LASER_SIGHTS: strcopy(buffer, maxLength, "Laser sights");
                case ITEM_PISTOL: strcopy(buffer, maxLength, "Pistol");
                case ITEM_MAGNUM: strcopy(buffer, maxLength, "Magnum");
                case ITEM_SMG: strcopy(buffer, maxLength, "SMG");
                case ITEM_SILENCED_SMG: strcopy(buffer, maxLength, "Silenced SMG");
                case ITEM_MP5: strcopy(buffer, maxLength, "MP5");
                case ITEM_PUMP_SHOTGUN: strcopy(buffer, maxLength, "Pump shotgun");
                case ITEM_CHROME_SHOTGUN: strcopy(buffer, maxLength, "Chrome shotgun");
                case ITEM_AUTO_SHOTGUN: strcopy(buffer, maxLength, "Auto shotgun");
                case ITEM_SPAS_SHOTGUN: strcopy(buffer, maxLength, "SPAS shotgun");
                case ITEM_RIFLE: strcopy(buffer, maxLength, "M16 rifle");
                case ITEM_AK47: strcopy(buffer, maxLength, "AK-47");
                case ITEM_DESERT_RIFLE: strcopy(buffer, maxLength, "Combat rifle");
                case ITEM_SG552: strcopy(buffer, maxLength, "SG552");
                case ITEM_M60: strcopy(buffer, maxLength, "M60");
                case ITEM_HUNTING_RIFLE: strcopy(buffer, maxLength, "Hunting rifle");
                case ITEM_MILITARY_SNIPER: strcopy(buffer, maxLength, "Military sniper");
                case ITEM_SCOUT: strcopy(buffer, maxLength, "Scout");
                case ITEM_AWP: strcopy(buffer, maxLength, "AWP");
                case ITEM_GRENADE_LAUNCHER: strcopy(buffer, maxLength, "Grenade launcher");
                case ITEM_CHAINSAW: strcopy(buffer, maxLength, "Chainsaw");
                case ITEM_MELEE: strcopy(buffer, maxLength, "Melee weapon");
                case ITEM_BASEBALL_BAT: strcopy(buffer, maxLength, "Baseball bat");
                case ITEM_CRICKET_BAT: strcopy(buffer, maxLength, "Cricket bat");
                case ITEM_CROWBAR: strcopy(buffer, maxLength, "Crowbar");
                case ITEM_ELECTRIC_GUITAR: strcopy(buffer, maxLength, "Electric guitar");
                case ITEM_FIRE_AXE: strcopy(buffer, maxLength, "Fire axe");
                case ITEM_FRYING_PAN: strcopy(buffer, maxLength, "Frying pan");
                case ITEM_KATANA: strcopy(buffer, maxLength, "Katana");
                case ITEM_KNIFE: strcopy(buffer, maxLength, "Knife");
                case ITEM_MACHETE: strcopy(buffer, maxLength, "Machete");
                case ITEM_TONFA: strcopy(buffer, maxLength, "Tonfa");
                case ITEM_GAS_CAN: strcopy(buffer, maxLength, "Gas can");
                case ITEM_PROPANE_TANK: strcopy(buffer, maxLength, "Propane tank");
                case ITEM_OXYGEN_TANK: strcopy(buffer, maxLength, "Oxygen tank");
                case ITEM_FIREWORKS: strcopy(buffer, maxLength, "Fireworks crate");
                case ITEM_GNOME: strcopy(buffer, maxLength, "Gnome");
                case ITEM_COLA: strcopy(buffer, maxLength, "Cola bottles");
                case ITEM_MINIGUN: strcopy(buffer, maxLength, "Minigun");
                case ITEM_FIFTY_CAL: strcopy(buffer, maxLength, ".50 cal machine gun");
                default: strcopy(buffer, maxLength, "Useful item");
            }
        }
    }
}

bool IsNormalSpecialInfected(int entity)
{
    if (entity <= 0
        || entity > MaxClients
        || !IsClientInGame(entity)
        || !IsPlayerAlive(entity)
        || GetClientTeam(entity) != 3)
    {
        return false;
    }

    if (HasSendProp(entity, "m_isGhost")
        && GetEntProp(entity, Prop_Send, "m_isGhost") != 0)
    {
        return false;
    }

    if (!HasSendProp(entity, "m_zombieClass"))
    {
        return false;
    }

    int zombieClass = GetEntProp(entity, Prop_Send, "m_zombieClass");

    // Smoker, Boomer, Hunter, Spitter, Jockey and Charger only.
    // Witch is not a player entity and Tank is class 8.
    return zombieClass >= 1 && zombieClass <= 6;
}

bool CommandSurvivorBotAttackTarget(int bot, int target)
{
    if (bot <= 0
        || bot > MaxClients
        || !IsClientInGame(bot)
        || !IsFakeClient(bot)
        || GetClientTeam(bot) != 2
        || !IsPlayerAlive(bot)
        || !IsNormalSpecialInfected(target))
    {
        return false;
    }

    char script[192];
    Format(
        script,
        sizeof(script),
        "CommandABot({cmd=0,bot=GetPlayerFromUserID(%d),target=GetPlayerFromUserID(%d)})",
        GetClientUserId(bot),
        GetClientUserId(target)
    );

    SetVariantString(script);
    AcceptEntityInput(bot, "RunScriptCode");
    return true;
}

void MakeSurvivorBotsLookAtMarker(const float markerPosition[3], int attackTarget)
{
    bool shouldAttack = IsNormalSpecialInfected(attackTarget);

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsClientInGame(bot)
            || !IsFakeClient(bot)
            || GetClientTeam(bot) != 2
            || !IsPlayerAlive(bot))
        {
            continue;
        }

        float eyePosition[3];
        float direction[3];
        float lookAngles[3];

        GetClientEyePosition(bot, eyePosition);
        MakeVectorFromPoints(eyePosition, markerPosition, direction);

        // Do not try to rotate a bot toward its own exact position.
        if (GetVectorLength(direction) <= 1.0)
        {
            continue;
        }

        GetVectorAngles(direction, lookAngles);
        lookAngles[2] = 0.0;

        // Rotate only. No origin or velocity is supplied, so ordinary markers
        // still do not make the bot move or follow the marked position.
        TeleportEntity(bot, NULL_VECTOR, lookAngles, NULL_VECTOR);

        // Normal Special Infected get an actual L4D2 bot attack order.
        // Tank, Witch, items, players and world markers remain look-only.
        if (shouldAttack)
        {
            CommandSurvivorBotAttackTarget(bot, attackTarget);
        }
    }
}

float GetDistanceBasedSpriteScale(int client, const float spritePosition[3])
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || g_fSpriteScaleDistance <= 0.0)
    {
        return g_fSpriteMinScale;
    }

    float clientPosition[3];
    GetClientEyePosition(client, clientPosition);

    float distance = GetVectorDistance(clientPosition, spritePosition);
    float distanceRatio = distance / g_fSpriteScaleDistance;

    if (distanceRatio < 0.0)
    {
        distanceRatio = 0.0;
    }
    else if (distanceRatio > 1.0)
    {
        distanceRatio = 1.0;
    }

    return g_fSpriteMinScale
        + (g_fSpriteMaxScale - g_fSpriteMinScale) * distanceRatio;
}

bool IsSpriteRecipient(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

void CreateDistanceScaledEntityMarkerSprites(int markerOwner, int entity)
{
    float position[3];
    if (!GetEntityArrowPosition(entity, position))
    {
        return;
    }

    MakeSurvivorBotsLookAtMarker(position, entity);

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsSpriteRecipient(recipient))
        {
            continue;
        }

        float spriteScale = GetDistanceBasedSpriteScale(recipient, position);
        g_iClientMarkerSpriteRef[markerOwner][recipient] =
            CreateAttachedArrowSprite(entity, position, spriteScale, recipient, true);
    }
}

void CreateFixedScaleClientMarkerSprites(
    int markerOwner,
    int entity,
    float spriteScale
)
{
    float position[3];
    if (!GetEntityArrowPosition(entity, position))
    {
        return;
    }

    MakeSurvivorBotsLookAtMarker(position, -1);

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsSpriteRecipient(recipient))
        {
            continue;
        }

        g_iClientMarkerSpriteRef[markerOwner][recipient] =
            CreateAttachedArrowSprite(entity, position, spriteScale, recipient, false);
    }
}

bool GetEntityArrowPosition(int entity, float position[3])
{
    return GetEntityArrowPositionAtHeight(entity, position, g_fSpriteHeight);
}

bool GetEntityArrowPositionAtHeight(
    int entity,
    float position[3],
    float spriteHeight
)
{
    if (!IsUsableEntity(entity) || !GetEntityWorldOrigin(entity, position))
    {
        return false;
    }

    if (HasSendProp(entity, "m_vecMaxs"))
    {
        float maxs[3];
        GetEntPropVector(entity, Prop_Send, "m_vecMaxs", maxs);
        position[2] += maxs[2];
    }
    else if (entity <= MaxClients)
    {
        position[2] += 72.0;
    }

    position[2] += spriteHeight;
    return true;
}

int CreateFixedScaleEntityArrowAtHeight(
    int entity,
    float spriteScale,
    float spriteHeight
)
{
    float position[3];
    if (!GetEntityArrowPositionAtHeight(entity, position, spriteHeight))
    {
        return INVALID_ENT_REFERENCE;
    }

    return CreateLegacyAttachedArrowSprite(entity, position, spriteScale);
}

int CreateLegacyAttachedArrowSprite(
    int entity,
    float position[3],
    float spriteScale
)
{
    int sprite = CreateLegacyArrowSprite(position, spriteScale);

    if (sprite > MaxClients && IsValidEntity(sprite))
    {
        SetVariantString("!activator");
        AcceptEntityInput(sprite, "SetParent", entity, sprite);
        return EntIndexToEntRef(sprite);
    }

    return INVALID_ENT_REFERENCE;
}

int CreateLegacyArrowSprite(float position[3], float scale)
{
    char spriteAlpha[8];
    char spriteScale[16];

    Format(spriteAlpha, sizeof(spriteAlpha), "%d", g_iSpriteAlpha);
    Format(spriteScale, sizeof(spriteScale), "%.2f", scale);

    if (g_sSpriteModel[0] == '\0')
    {
        return -1;
    }

    if (!IsModelPrecached(g_sSpriteModel))
    {
        PrecacheModel(g_sSpriteModel, true);
    }

    int sprite = CreateEntityByName("env_sprite");
    if (sprite <= MaxClients || !IsValidEntity(sprite))
    {
        return -1;
    }

    // Copied from the original incap sprite path. Do not register this entity
    // with the private-recipient or dynamic-scale systems.
    DispatchKeyValue(sprite, "spawnflags", "1");
    DispatchKeyValue(sprite, "model", g_sSpriteModel);
    DispatchKeyValue(sprite, "rendercolor", g_sMarkerColor);
    DispatchKeyValue(sprite, "renderamt", spriteAlpha);
    DispatchKeyValue(sprite, "scale", spriteScale);
    DispatchKeyValue(sprite, "rendermode", "5");
    DispatchKeyValue(sprite, "fademindist", "-1");
    DispatchKeyValue(sprite, "fademaxdist", "0");
    DispatchKeyValueVector(sprite, "origin", position);
    DispatchSpawn(sprite);
    AcceptEntityInput(sprite, "ShowSprite");

    return sprite;
}

int CreateAttachedArrowSprite(
    int entity,
    float position[3],
    float spriteScale,
    int recipient,
    bool distanceScaled
)
{
    int sprite = CreateArrowSprite(position, spriteScale, recipient, distanceScaled);

    if (sprite > MaxClients && IsValidEntity(sprite))
    {
        SetVariantString("!activator");
        AcceptEntityInput(sprite, "SetParent", entity, sprite);
        return EntIndexToEntRef(sprite);
    }

    return INVALID_ENT_REFERENCE;
}

void CreateDistanceScaledWorldMarkerSprites(
    int markerOwner,
    const float hitPosition[3],
    const float hitNormal[3]
)
{
    float position[3];
    float offset = 6.0;

    position[0] = hitPosition[0] + hitNormal[0] * offset;
    position[1] = hitPosition[1] + hitNormal[1] * offset;
    position[2] = hitPosition[2] + hitNormal[2] * offset + g_fSpriteHeight;

    MakeSurvivorBotsLookAtMarker(position, -1);

    // Empty/world-point SmartLook uses the original shared-sprite behavior:
    // one sprite for everybody, sized once from the caller's point of view.
    // It is intentionally NOT recipient-private and NOT dynamically resized.
    float spriteScale = GetDistanceBasedSpriteScale(markerOwner, position);
    int sprite = CreateArrowSprite(position, spriteScale, 0, false);

    if (sprite > MaxClients && IsValidEntity(sprite))
    {
        // Store the one shared sprite in the owner's own slot so all existing
        // marker cleanup/light lookup code continues to work unchanged.
        g_iClientMarkerSpriteRef[markerOwner][markerOwner] =
            EntIndexToEntRef(sprite);
    }
}

int CreateArrowSprite(float position[3], float scale, int recipient, bool distanceScaled)
{
    char spriteAlpha[8];
    char spriteScale[16];

    Format(spriteAlpha, sizeof(spriteAlpha), "%d", g_iSpriteAlpha);
    Format(spriteScale, sizeof(spriteScale), "%.2f", scale);

    if (g_sSpriteModel[0] == '\0')
    {
        return -1;
    }

    if (!IsModelPrecached(g_sSpriteModel))
    {
        PrecacheModel(g_sSpriteModel, true);
    }

    int sprite = CreateEntityByName("env_sprite");
    if (sprite <= MaxClients || !IsValidEntity(sprite))
    {
        return -1;
    }

    // Install the per-client transmit filter BEFORE the sprite is spawned or
    // shown. If we wait until after DispatchSpawn/ShowSprite, a free-standing
    // world marker can be transmitted to every client for its initial snapshot,
    // causing all recipient-specific sprite copies to overlap on one client.
    if (sprite < MAX_TRACKED_ENTITIES)
    {
        g_iPrivateSpriteRecipient[sprite] = recipient;
        g_iPrivateSpriteEntRef[sprite] = EntIndexToEntRef(sprite);
        g_bPrivateSpriteDistanceScaled[sprite] = distanceScaled;
        SDKHook(sprite, SDKHook_SetTransmit, Hook_PrivateMarkerSpriteTransmit);
    }

    DispatchKeyValue(sprite, "spawnflags", "1");
    DispatchKeyValue(sprite, "model", g_sSpriteModel);
    DispatchKeyValue(sprite, "rendercolor", g_sMarkerColor);
    DispatchKeyValue(sprite, "renderamt", spriteAlpha);
    DispatchKeyValue(sprite, "scale", spriteScale);
    DispatchKeyValue(sprite, "rendermode", "5");
    DispatchKeyValue(sprite, "fademindist", "-1");
    DispatchKeyValue(sprite, "fademaxdist", "0");
    DispatchKeyValueVector(sprite, "origin", position);
    DispatchSpawn(sprite);
    AcceptEntityInput(sprite, "ShowSprite");

    return sprite;
}

public Action Hook_PrivateMarkerSpriteTransmit(int entity, int client)
{
    if (entity <= MaxClients || entity >= MAX_TRACKED_ENTITIES)
    {
        return Plugin_Continue;
    }

    int recipient = g_iPrivateSpriteRecipient[entity];
    if (recipient > 0 && client != recipient)
    {
        return Plugin_Handled;
    }

    return Plugin_Continue;
}

public Action Timer_UpdatePrivateSpriteScales(Handle timer)
{
    for (int sprite = MaxClients + 1; sprite < MAX_TRACKED_ENTITIES; sprite++)
    {
        if (!g_bPrivateSpriteDistanceScaled[sprite])
        {
            continue;
        }

        int recipient = g_iPrivateSpriteRecipient[sprite];
        int spriteRef = g_iPrivateSpriteEntRef[sprite];

        if (spriteRef == INVALID_ENT_REFERENCE
            || EntRefToEntIndex(spriteRef) != sprite)
        {
            g_iPrivateSpriteRecipient[sprite] = 0;
            g_iPrivateSpriteEntRef[sprite] = INVALID_ENT_REFERENCE;
            g_bPrivateSpriteDistanceScaled[sprite] = false;
            continue;
        }

        if (!IsSpriteRecipient(recipient)
            || !IsValidEntity(sprite)
            || !HasSendProp(sprite, "m_flSpriteScale"))
        {
            continue;
        }

        float position[3];
        GetEntPropVector(sprite, Prop_Data, "m_vecAbsOrigin", position);

        float desiredScale = GetDistanceBasedSpriteScale(recipient, position);
        float currentScale = GetEntPropFloat(sprite, Prop_Send, "m_flSpriteScale");

        if (FloatAbs(desiredScale - currentScale) >= 0.01)
        {
            SetEntPropFloat(sprite, Prop_Send, "m_flSpriteScale", desiredScale);
        }
    }

    return Plugin_Continue;
}

int GetFirstValidClientMarkerSpriteRef(int markerOwner)
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        int spriteRef = g_iClientMarkerSpriteRef[markerOwner][recipient];
        int sprite = EntRefToEntIndex(spriteRef);

        if (sprite != INVALID_ENT_REFERENCE
            && sprite > MaxClients
            && IsValidEntity(sprite))
        {
            return spriteRef;
        }
    }

    return INVALID_ENT_REFERENCE;
}

int CreateMarkerLightForMarker(int spriteRef, int glowRef)
{
    int parent = INVALID_ENT_REFERENCE;
    float position[3];

    // Prefer the actual entity receiving the temporary glow. This keeps the
    // gentle point light on the marked item/character instead of up at the
    // arrow sprite. GetEntityAimPosition gives us the visual center of the
    // entity and works for both world items and player/SI entities.
    int glowEntity = EntRefToEntIndex(glowRef);
    if (glowEntity != INVALID_ENT_REFERENCE
        && IsUsableEntity(glowEntity)
        && GetEntityAimPosition(glowEntity, position))
    {
        parent = glowEntity;
    }
    else
    {
        // Plain world markers have no glowing entity. Keep the original
        // behavior and use the sprite itself as the light position/parent.
        int sprite = EntRefToEntIndex(spriteRef);
        if (sprite == INVALID_ENT_REFERENCE
            || sprite <= MaxClients
            || !IsValidEntity(sprite))
        {
            return INVALID_ENT_REFERENCE;
        }

        GetEntPropVector(sprite, Prop_Data, "m_vecAbsOrigin", position);
        // World markers are static, so the light does not need to be parented
        // to a recipient-private sprite.
        parent = INVALID_ENT_REFERENCE;
    }

    int light = CreateEntityByName("light_dynamic");
    if (light <= MaxClients || !IsValidEntity(light))
    {
        return INVALID_ENT_REFERENCE;
    }

    char brightness[8];
    Format(brightness, sizeof(brightness), "%d", g_iMarkerLightBrightness);

    DispatchKeyValue(light, "brightness", brightness);
    DispatchKeyValueFloat(light, "distance", g_fMarkerLightDistance);
    DispatchKeyValue(light, "style", "-1");
    DispatchKeyValue(light, "_light", g_sMarkerLightColor);
    DispatchKeyValue(light, "spawnflags", "0");
    DispatchKeyValueVector(light, "origin", position);
    DispatchSpawn(light);
    AcceptEntityInput(light, "TurnOn");

    if (parent != INVALID_ENT_REFERENCE)
    {
        SetVariantString("!activator");
        AcceptEntityInput(light, "SetParent", parent, light);
    }

    return EntIndexToEntRef(light);
}

void RemoveMarkerEntityByRef(int entRef)
{
    int entity = EntRefToEntIndex(entRef);
    if (entity != INVALID_ENT_REFERENCE
        && entity > MaxClients
        && IsValidEntity(entity))
    {
        if (entity < MAX_TRACKED_ENTITIES)
        {
            g_iPrivateSpriteRecipient[entity] = 0;
            g_iPrivateSpriteEntRef[entity] = INVALID_ENT_REFERENCE;
            g_bPrivateSpriteDistanceScaled[entity] = false;
        }

        RemoveEntity(entity);
    }
}

public Action Timer_BlinkItemGlow(Handle timer, DataPack pack)
{
    pack.Reset();
    int entRef = pack.ReadCell();
    int generation = pack.ReadCell();

    int entity = EntRefToEntIndex(entRef);
    if (entity == INVALID_ENT_REFERENCE
        || entity <= 0
        || entity >= MAX_TRACKED_ENTITIES
        || !IsUsableEntity(entity)
        || !g_bGlowTracked[entity]
        || g_iGlowEntRef[entity] != entRef
        || !g_bGlowBlinkItem[entity]
        || g_iGlowOwnerCount[entity] <= 0
        || g_iGlowBlinkGeneration[entity] != generation
        || !HasSendProp(entity, "m_iGlowType"))
    {
        return Plugin_Stop;
    }

    g_bGlowBlinkVisible[entity] = !g_bGlowBlinkVisible[entity];

    SetEntProp(
        entity,
        Prop_Send,
        "m_iGlowType",
        g_bGlowBlinkVisible[entity] ? g_iAppliedGlowType[entity] : 0
    );

    if (g_bGlowBlinkVisible[entity])
    {
        if (HasSendProp(entity, "m_glowColorOverride"))
        {
            SetEntProp(entity, Prop_Send, "m_glowColorOverride", g_iAppliedGlowColor[entity]);
        }

        if (g_bGlowHasRange[entity])
        {
            SetEntProp(entity, Prop_Send, "m_nGlowRange", g_iGlowRange);
        }

        if (g_bGlowHasRangeMin[entity])
        {
            SetEntProp(entity, Prop_Send, "m_nGlowRangeMin", 0);
        }
    }

    return Plugin_Continue;
}

void StartClientMarkerTimer(int client, float duration)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_iClientMarkerGeneration[client]++;

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteCell(g_iClientMarkerGeneration[client]);

    CreateTimer(
        duration,
        Timer_ClearClientMarker,
        pack,
        TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE
    );
}

public Action Timer_ClearClientMarker(Handle timer, DataPack pack)
{
    pack.Reset();
    int client = GetClientOfUserId(pack.ReadCell());
    int generation = pack.ReadCell();

    if (client > 0
        && client <= MaxClients
        && g_iClientMarkerGeneration[client] == generation)
    {
        ClearClientMarker(client);
    }

    return Plugin_Stop;
}

void ClearClientMarkersForTarget(int target)
{
    if (target <= 0 || target > MaxClients)
    {
        return;
    }

    int targetRef = EntIndexToEntRef(target);
    if (targetRef == INVALID_ENT_REFERENCE)
    {
        return;
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        if (g_iClientMarkerGlowRef[client] == targetRef)
        {
            ClearClientMarker(client);
        }
    }
}

void RemovePrivateSpritesForRecipient(int recipient)
{
    if (recipient <= 0 || recipient > MaxClients)
    {
        return;
    }

    for (int owner = 1; owner <= MaxClients; owner++)
    {
        RemoveMarkerEntityByRef(g_iClientMarkerSpriteRef[owner][recipient]);
        g_iClientMarkerSpriteRef[owner][recipient] = INVALID_ENT_REFERENCE;
    }
}

void ClearClientMarker(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_iClientMarkerGeneration[client]++;

    RemoveMarkerEntityByRef(g_iClientMarkerLightRef[client]);

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        RemoveMarkerEntityByRef(g_iClientMarkerSpriteRef[client][recipient]);
        g_iClientMarkerSpriteRef[client][recipient] = INVALID_ENT_REFERENCE;
    }

    ReleaseClientGlow(g_iClientMarkerGlowRef[client]);

    g_iClientMarkerLightRef[client] = INVALID_ENT_REFERENCE;
    g_iClientMarkerGlowRef[client] = INVALID_ENT_REFERENCE;
}

void ReleaseClientGlow(int entRef)
{
    int entity = EntRefToEntIndex(entRef);
    if (entity == INVALID_ENT_REFERENCE
        || entity <= 0
        || entity >= MAX_TRACKED_ENTITIES
        || !g_bGlowTracked[entity]
        || g_iGlowEntRef[entity] != entRef)
    {
        return;
    }

    if (g_iGlowOwnerCount[entity] > 0)
    {
        g_iGlowOwnerCount[entity]--;
    }

    if (g_iGlowOwnerCount[entity] <= 0)
    {
        RestoreTrackedGlow(entity);
    }
}

void ApplyTemporaryGlow(int client, int entity, bool blinkItem)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_iClientMarkerGlowRef[client] = AcquireMarkerGlow(entity, blinkItem);
}

int AcquireMarkerGlow(int entity, bool blinkItem)
{
    if (!IsUsableEntity(entity)
        || entity >= MAX_TRACKED_ENTITIES
        || !HasSendProp(entity, "m_iGlowType")
        || !HasSendProp(entity, "m_glowColorOverride"))
    {
        return INVALID_ENT_REFERENCE;
    }

    int entRef = EntIndexToEntRef(entity);
    if (!g_bGlowTracked[entity] || g_iGlowEntRef[entity] != entRef)
    {
        g_bGlowTracked[entity] = true;
        g_iGlowEntRef[entity] = entRef;
        g_iGlowOwnerCount[entity] = 0;
        g_bGlowBlinkItem[entity] = false;
        g_bGlowBlinkVisible[entity] = true;
        g_iGlowBlinkGeneration[entity]++;

        g_iOldGlowType[entity] = GetEntProp(entity, Prop_Send, "m_iGlowType");
        g_iOldGlowColor[entity] = GetEntProp(entity, Prop_Send, "m_glowColorOverride");

        g_bGlowHasRange[entity] = HasSendProp(entity, "m_nGlowRange");
        g_bGlowHasRangeMin[entity] = HasSendProp(entity, "m_nGlowRangeMin");
        g_bGlowHasFlashing[entity] = HasSendProp(entity, "m_bFlashing");

        if (g_bGlowHasRange[entity])
        {
            g_iOldGlowRange[entity] = GetEntProp(entity, Prop_Send, "m_nGlowRange");
        }

        if (g_bGlowHasRangeMin[entity])
        {
            g_iOldGlowRangeMin[entity] = GetEntProp(entity, Prop_Send, "m_nGlowRangeMin");
        }

        if (g_bGlowHasFlashing[entity])
        {
            g_iOldGlowFlashing[entity] = GetEntProp(entity, Prop_Send, "m_bFlashing");
        }
    }

    g_iGlowOwnerCount[entity]++;

    int glowType = g_iGlowType;
    int glowColor = GetGlowColor(g_sMarkerColor);

    g_iAppliedGlowType[entity] = glowType;
    g_iAppliedGlowColor[entity] = glowColor;

    SetEntProp(entity, Prop_Send, "m_iGlowType", glowType);
    SetEntProp(entity, Prop_Send, "m_glowColorOverride", glowColor);

    if (g_bGlowHasRange[entity])
    {
        SetEntProp(entity, Prop_Send, "m_nGlowRange", g_iGlowRange);
    }

    if (g_bGlowHasRangeMin[entity])
    {
        SetEntProp(entity, Prop_Send, "m_nGlowRangeMin", 0);
    }

    if (g_bGlowHasFlashing[entity])
    {
        SetEntProp(entity, Prop_Send, "m_bFlashing", 0);
    }

    if (blinkItem && !g_bGlowBlinkItem[entity])
    {
        g_bGlowBlinkItem[entity] = true;
        g_bGlowBlinkVisible[entity] = true;
        g_iGlowBlinkGeneration[entity]++;

        DataPack pack = new DataPack();
        pack.WriteCell(entRef);
        pack.WriteCell(g_iGlowBlinkGeneration[entity]);

        CreateTimer(
            1.0,
            Timer_BlinkItemGlow,
            pack,
            TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE
        );
    }

    return entRef;
}

void RestoreTrackedGlow(int entity)
{
    if (entity <= 0
        || entity >= MAX_TRACKED_ENTITIES
        || !g_bGlowTracked[entity])
    {
        return;
    }

    if (!IsUsableEntity(entity)
        || !HasSendProp(entity, "m_iGlowType")
        || !HasSendProp(entity, "m_glowColorOverride"))
    {
        g_bGlowTracked[entity] = false;
        g_iGlowEntRef[entity] = INVALID_ENT_REFERENCE;
        g_iGlowOwnerCount[entity] = 0;
        g_bGlowBlinkItem[entity] = false;
        g_bGlowBlinkVisible[entity] = true;
        g_iGlowBlinkGeneration[entity]++;
        return;
    }

    int currentGlowType = GetEntProp(entity, Prop_Send, "m_iGlowType");
    bool stillOurGlow = GetEntProp(entity, Prop_Send, "m_glowColorOverride") == g_iAppliedGlowColor[entity]
        && (currentGlowType == g_iAppliedGlowType[entity]
            || (g_bGlowBlinkItem[entity] && currentGlowType == 0));

    if (stillOurGlow)
    {
        SetEntProp(entity, Prop_Send, "m_iGlowType", g_iOldGlowType[entity]);
        SetEntProp(entity, Prop_Send, "m_glowColorOverride", g_iOldGlowColor[entity]);

        if (g_bGlowHasRange[entity])
        {
            SetEntProp(entity, Prop_Send, "m_nGlowRange", g_iOldGlowRange[entity]);
        }

        if (g_bGlowHasRangeMin[entity])
        {
            SetEntProp(entity, Prop_Send, "m_nGlowRangeMin", g_iOldGlowRangeMin[entity]);
        }

        if (g_bGlowHasFlashing[entity])
        {
            SetEntProp(entity, Prop_Send, "m_bFlashing", g_iOldGlowFlashing[entity]);
        }
    }

    g_bGlowTracked[entity] = false;
    g_iGlowEntRef[entity] = INVALID_ENT_REFERENCE;
    g_iGlowOwnerCount[entity] = 0;
    g_bGlowBlinkItem[entity] = false;
    g_bGlowBlinkVisible[entity] = true;
    g_iGlowBlinkGeneration[entity]++;
}

bool HasSendProp(int entity, const char[] property)
{
    return GetEntSendPropOffs(entity, property) != -1;
}

int GetGlowColor(const char[] value)
{
    char parts[3][8];

    int count = ExplodeString(value, " ", parts, sizeof(parts), sizeof(parts[]));
    if (count < 3)
    {
        return 255;
    }

    int red = ClampInt(StringToInt(parts[0]), 0, 255);
    int green = ClampInt(StringToInt(parts[1]), 0, 255);
    int blue = ClampInt(StringToInt(parts[2]), 0, 255);

    return red + green * 256 + blue * 65536;
}

int ClampInt(int value, int minimum, int maximum)
{
    if (value < minimum) return minimum;
    if (value > maximum) return maximum;
    return value;
}

void GetModelFileNameLower(const char[] modelPath, char[] buffer, int maxLength)
{
    int slash = -1;
    int length = strlen(modelPath);

    for (int i = length - 1; i >= 0; i--)
    {
        if (modelPath[i] == '/' || modelPath[i] == '\\')
        {
            slash = i;
            break;
        }
    }

    if (slash == -1)
    {
        strcopy(buffer, maxLength, modelPath);
    }
    else
    {
        strcopy(buffer, maxLength, modelPath[slash + 1]);
    }

    for (int i = 0; buffer[i] != '\0'; i++)
    {
        buffer[i] = CharToLower(buffer[i]);
    }
}

void ResetAllPlayerChatCooldowns()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ClearPlayerChatCooldown(client);
    }
}

void ClearPlayerChatCooldown(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_fNextPlayerChatTime[client] = 0.0;
}

bool TryUseSharedPlayerChatCooldown(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return false;
    }

    float now = GetGameTime();
    if (g_fNextPlayerChatTime[client] > now)
    {
        return false;
    }

    g_fNextPlayerChatTime[client] = now + g_fChatSpamWindow;
    return true;
}

void DebugLog(const char[] format, any ...)
{
    if (!g_bDebug)
    {
        return;
    }

    char buffer[256];
    VFormat(buffer, sizeof(buffer), format, 2);
    PrintToServer("[l4d2_morevocalize] %s", buffer);
}

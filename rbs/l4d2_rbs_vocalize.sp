// RBS VOCALIZE v1.0.91
// CHANGELOG:
// 1.0.91 - Migrate target HP hints from RBS TAB. Private owner-only HP updates
//          while an infected/Witch/Tank mark is active; one-shot survivor HP
//          on manual vocalize. No black-and-white hint or survivor target pin.
#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <multicolors>
#include <sceneprocessor>

#define PLUGIN_VERSION "1.0.91"
#define ZOMBIECLASS_TANK 8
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

enum SmartLookGuidePhase
{
    SmartLookGuide_None = 0,
    SmartLookGuide_WaitCallerVocalize,
    SmartLookGuide_WaitBotYes,
    SmartLookGuide_Moving,
    SmartLookGuide_WaitSuccessVocalize
};

enum BotPositionGuidePurpose
{
    BotPositionGuide_None = 0,
    BotPositionGuide_Inspect,
    BotPositionGuide_ComeToCaller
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
float g_fHealthHintInterval = 0.5;
float g_fEmptyDuration = 10.0;
int g_iGlowRange = 99999;
int g_iGlowType = 3;
char g_sMarkerColor[32] = "25 255 0";
char g_sSpriteModel[PLATFORM_MAX_PATH] = "vgui/rbs/rbs-pin.vmt";
char g_sSpriteMaterialDownload[PLATFORM_MAX_PATH] = "materials/vgui/rbs/rbs-pin.vmt";
char g_sSpriteTextureDownload[PLATFORM_MAX_PATH] = "materials/vgui/rbs/rbs-pin.vtf";
float g_fSpriteHeight = 7.0;
// World-space pin sizing. Nearby markers keep the same small size, while
// distant markers grow roughly in proportion to viewing distance so they stay
// readable on screen, matching the behavior of the old icon_download sprite.
float g_fSpriteMinScale = 8.0;
float g_fSpriteMaxScale = 160.0;
float g_fSpriteScaleDistance = 5000.0;
float g_fSpriteScaleUpdateInterval = 1.0;
// Use env_sprite world-space scaling for this 512x512 material. L4D2 networks
// m_flSpriteScale with only 8 bits over 0..64, so tiny fractional values get
// quantized upward and cannot make a large VTF truly small. With
// m_bWorldSpaceScale enabled, these scale values are direct world-unit sizes.
float g_fSpriteTextureScale = 1.0;
// The VTF has 4 animation frames. L4D2 env_sprite does not reliably advance
// custom VTF frames on every branch/server setup, so this plugin drives
// m_flFrame itself with one lightweight global timer.
float g_fSpriteFramerate = 8.0;
int g_iSpriteFrameCount = 4;
int g_iSpriteAnimationFrame = 0;
int g_iSpriteAlpha = 255;
char g_sMarkerLightColor[32] = "95 75 50";
int g_iMarkerLightBrightness = 1;
float g_fMarkerLightDistance = 72.0;

// SmartLook bot guide.
// Once a bot commits to moving, CommandABot MOVE remains active continuously
// until the point becomes visible, normal gameplay interrupts it, or the
// four-second movement cap is reached.
float g_fSmartLookBotGuideCheckInterval = 0.10;
float g_fSmartLookBotGuideMaxDuration = 60.0;
float g_fSmartLookBotGuideCloseDistance = 96.0;
// When an Inspect bot reaches the marked point, inject one native USE tap.
// This deliberately does not depend on identifying a func_button.
// Match announce-style progression attribution: a button/output that fires
// immediately after a bot USE tap can be linked back to that bot.
float g_fSmartLookBotUseConfirmWindow = 0.75;
float g_fBotPositionGuideRefreshInterval = 0.50;
// Position-guide vocal profiles.
// These are deliberately separate even when concepts currently match, so
// Look, Spray Look and Help/StayTogether can be tuned independently.
char g_sLookGuideAckVocalize[48] = "PlayerYes";
char g_sLookGuideTargetVocalize[48] = "SmartLook";
char g_sLookGuideEmptyVocalize[48] = "PlayerAreaClear";
char g_sLookGuideFailVocalize[48] = "ResponseSoftDispleasureSwear";

char g_sSprayGuideAckVocalize[48] = "PlayerYes";
char g_sSprayGuideTargetVocalize[48] = "SmartLook";
char g_sSprayGuideEmptyVocalize[48] = "PlayerAreaClear";
char g_sSprayGuideFailVocalize[48] = "ResponseSoftDispleasureSwear";

char g_sComeGuideAckVocalize[48] = "PlayerToTheRescue";
char g_sComeGuideTargetVocalize[48] = "PlayerAnswerLostCall";
char g_sComeGuideEmptyVocalize[48] = "PlayerAnswerLostCall";
char g_sComeGuideFailVocalize[48] = "PlayerSorry";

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
// Every RBS pin sprite. All active marker types create private per-recipient
// sprites and participate in the once-per-second distance scaling system.
// Used by the manual VTF frame animator below.
bool g_bManagedPinSprite[MAX_TRACKED_ENTITIES];

int g_iClientMarkerSpriteRef[MAXPLAYERS + 1][MAXPLAYERS + 1];
int g_iClientMarkerLightRef[MAXPLAYERS + 1];
int g_iClientMarkerGlowRef[MAXPLAYERS + 1];
int g_iClientMarkerGeneration[MAXPLAYERS + 1];
// Independent of glow acquisition: a Witch or other NPC can have a sprite
// marker even when its entity does not expose the glow sendprops.
int g_iHealthMarkerTargetRef[MAXPLAYERS + 1]; // 0 = no active HP mark.
bool g_bHealthTargetDead[MAXPLAYERS + 1];
ConVar g_cvPainPillsDecayRate = null;

int g_iSmartLookGuideGeneration[MAXPLAYERS + 1];
int g_iSmartLookGuideOwnerUserId[MAXPLAYERS + 1];
int g_iSmartLookGuideOwnerMarkerGeneration[MAXPLAYERS + 1];
int g_iSmartLookGuideTargetRef[MAXPLAYERS + 1];
float g_fSmartLookGuideWorldPosition[MAXPLAYERS + 1][3];
float g_fSmartLookGuideStartTime[MAXPLAYERS + 1];
float g_fBotPositionGuideNextRefresh[MAXPLAYERS + 1];
SmartLookGuidePhase g_iSmartLookGuidePhase[MAXPLAYERS + 1];
BotPositionGuidePurpose g_iBotPositionGuidePurpose[MAXPLAYERS + 1];
bool g_bSmartLookGuideWaitForCallerVocalize[MAXPLAYERS + 1];
bool g_bSmartLookGuideMoveActive[MAXPLAYERS + 1];
// Real player-command +USE injection used by SmartLook inspection.
bool g_bSmartLookForceUseActive[MAXPLAYERS + 1];
float g_fSmartLookLastUseCommandAt[MAXPLAYERS + 1];
// Empty/world-point Inspect waits briefly after its one-frame USE tap before
// saying AreaClear. A confirmed progression/button use replaces that fallback
// with PlayerEmphaticGo instead.
float g_fSmartLookUseResultDeadline[MAXPLAYERS + 1];
bool g_bBotPositionGuideIgnoreNextEndScene[MAXPLAYERS + 1];
char g_sBotPositionGuideAck[MAXPLAYERS + 1][48];
char g_sBotPositionGuideTargetSuccess[MAXPLAYERS + 1][48];
char g_sBotPositionGuideEmptySuccess[MAXPLAYERS + 1][48];
char g_sBotPositionGuideFailure[MAXPLAYERS + 1][48];



public Action Command_VocalizeDebug(int client, int args);

public void OnPluginStart()
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    RegAdminCmd(
        "l4d2_rbs_vocalize",
        Command_VocalizeDebug,
        ADMFLAG_ROOT,
        "Toggle RBS vocalize debug output."
    );

    AddCommandListener(Command_Vocalize, "vocalize");
    g_cvPainPillsDecayRate = FindConVar("pain_pills_decay_rate");
    HookEvent("tank_killed", Event_HealthTankKilled, EventHookMode_Post);
    HookEvent("round_end", Event_HealthRoundEnd, EventHookMode_Post);
    HookEvent("round_start", Event_HealthRoundStart, EventHookMode_Post);
    CreateTimer(g_fHealthHintInterval, Timer_RefreshMarkerHealth, _, TIMER_REPEAT);

    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerReset, EventHookMode_Post);
    HookEvent("player_team", Event_PlayerReset, EventHookMode_Post);
    HookEvent("player_hurt", Event_PlayerHurt, EventHookMode_Post);

    // Announce-style progression detection. The visible model a player aims at
    // is often only a prop_dynamic; player_use / outputs tell us when the
    // engine actually accepted a button/event interaction.
    HookEvent("player_use", Event_PlayerUse, EventHookMode_Post);
    HookEvent("success_checkpoint_button_used", Event_CheckpointButtonUsed, EventHookMode_Post);
    HookEvent("create_panic_event", Event_CreatePanicEvent, EventHookMode_Post);

    HookEntityOutput("func_button", "OnPressed", Output_ProgressionActivated);
    HookEntityOutput("func_button_timed", "OnPressed", Output_ProgressionActivated);
    HookEntityOutput("func_button_timed", "OnTimeUp", Output_ProgressionActivated);
    HookEntityOutput("func_rot_button", "OnPressed", Output_ProgressionActivated);
    HookEntityOutput("momentary_rot_button", "OnFullyOpen", Output_ProgressionActivated);
    HookEntityOutput("point_prop_use_target", "OnUseFinished", Output_ProgressionActivated);

    CreateTimer(
        g_fSpriteScaleUpdateInterval,
        Timer_UpdatePrivateSpriteScales,
        _,
        TIMER_REPEAT
    );

    CreateTimer(
        1.0 / g_fSpriteFramerate,
        Timer_AnimateManagedPinSprites,
        _,
        TIMER_REPEAT
    );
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
    if (client <= 0 || client > MaxClients || !g_bSmartLookForceUseActive[client])
    {
        return Plugin_Continue;
    }

    // Consume the request immediately. IN_USE is injected into this command
    // frame only, so the bot taps USE once instead of holding it.
    g_bSmartLookForceUseActive[client] = false;

    if (!IsClientInGame(client)
        || !IsFakeClient(client)
        || GetClientTeam(client) != 2
        || !IsPlayerAlive(client))
    {
        return Plugin_Continue;
    }

    float now = GetGameTime();

    // Keep a short announce-style attribution window. Some progression
    // outputs do not report the Survivor directly as their activator.
    g_fSmartLookLastUseCommandAt[client] = now;
    buttons |= IN_USE;

    DebugLog(
        "SmartLook USE impulse: bot=%N injected IN_USE for one command frame.",
        client
    );

    return Plugin_Changed;
}

public void OnPluginEnd()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        StopBotPositionGuide(client, true);
        ClearClientMarker(client);
    }
}

public void OnMapStart()
{
    ResetMarkerTracking();
    ResetAllPlayerChatCooldowns();

    // Register the custom pin files in the Source downloadables string table.
    // Clients can then fetch them from FastDL using the same relative paths.
    AddFileToDownloadsTable(g_sSpriteMaterialDownload);
    AddFileToDownloadsTable(g_sSpriteTextureDownload);

    if (g_sSpriteModel[0] != '\0' && !IsModelPrecached(g_sSpriteModel))
    {
        PrecacheModel(g_sSpriteModel, true);
    }
}

public void OnClientDisconnect(int client)
{
    StopBotPositionGuide(client, true);
    g_bSmartLookForceUseActive[client] = false;
    g_fSmartLookLastUseCommandAt[client] = 0.0;

    int leavingUserId = GetClientUserId(client);
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (g_iSmartLookGuideOwnerUserId[bot] == leavingUserId)
        {
            StopBotPositionGuide(bot, true);
        }
    }

    ClearClientMarkersForTarget(client);
    ClearClientMarker(client);
    g_bHealthTargetDead[client] = false;
    RemovePrivateSpritesForRecipient(client);
    ClearPlayerChatCooldown(client);
}

public int OnSceneStageChanged(int scene, SceneStages stage)
{
    if (stage != SceneStage_Started)
    {
        return 0;
    }

    int actor = GetActorFromScene(scene);

    if (actor <= 0
        || actor > MaxClients
        || !IsClientInGame(actor)
        || !IsFakeClient(actor)
        || GetClientTeam(actor) != 2)
    {
        return 0;
    }

    // A guide's own final response is expected dialogue, not a reason to make
    // the other guided bots abandon their approach. Consume this exemption
    // exactly once when that bot's completion/failure scene actually starts.
    if (g_bBotPositionGuideIgnoreNextEndScene[actor])
    {
        g_bBotPositionGuideIgnoreNextEndScene[actor] = false;
        return 0;
    }

    // Smoker smoke coughing is ambient/forced survivor speech, not a decision
    // by the bot to abandon the current movement task. Let the cough scene
    // play normally without cancelling any active position guides.
    if (IsBotPositionGuideSpeechStopException(scene))
    {
        return 0;
    }

    if (!AnyBotPositionGuideMoving())
    {
        return 0;
    }

    // Any other unrelated Survivor-bot scene while a guided MOVE is active
    // still means normal gameplay wins. Abort every active position guide.
    StopAllBotPositionGuides();

    return 0;
}

bool IsBotPositionGuideSpeechStopException(int scene)
{
    char vocalize[96];
    GetSceneVocalize(scene, vocalize, sizeof(vocalize));

    if (vocalize[0] == '\0')
    {
        return false;
    }

    return CommandStartsWith(vocalize, "iMT_PlayerCoughing")
        || CommandStartsWith(vocalize, "iMT_PlayerReloading");
}

bool AnyBotPositionGuideMoving()
{
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (g_bSmartLookGuideMoveActive[bot])
        {
            return true;
        }
    }

    return false;
}

void StopAllBotPositionGuides()
{
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (g_iSmartLookGuidePhase[bot] != SmartLookGuide_None
            || g_bSmartLookGuideMoveActive[bot]
            || g_bSmartLookForceUseActive[bot])
        {
            StopBotPositionGuide(bot, true);
        }
    }
}

bool IsActiveBotPositionGuide()
{
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (g_iSmartLookGuidePhase[bot] != SmartLookGuide_None
            || g_bSmartLookGuideMoveActive[bot]
            || g_bSmartLookForceUseActive[bot])
        {
            return true;
        }
    }

    return false;
}

bool IsSurvivorBotClient(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && IsFakeClient(client)
        && GetClientTeam(client) == 2;
}

int GetProgressionClassType(const char[] classname)
{
    static const char classes[][] =
    {
        "func_button",
        "func_button_timed",
        "func_rot_button",
        "momentary_rot_button",
        "point_prop_use_target",
        "trigger_finale",
        "prop_dynamic",
        "prop_dynamic_override"
    };

    for (int i = 0; i < sizeof(classes); i++)
    {
        if (StrEqual(classname, classes[i], false))
        {
            // The first six are progression entities by class alone. Dynamic
            // props are accepted only when their targetname looks event-like.
            return i < 6 ? 2 : 1;
        }
    }

    return 0;
}

void GetProgressionEntityTargetName(int entity, char[] buffer, int maxlen)
{
    buffer[0] = '\0';

    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return;
    }

    if (HasEntProp(entity, Prop_Data, "m_iName"))
    {
        GetEntPropString(entity, Prop_Data, "m_iName", buffer, maxlen);
    }
}

bool HasProgressionKeyword(const char[] text)
{
    if (text[0] == '\0')
    {
        return false;
    }

    static const char keywords[][] =
    {
        "event",
        "button",
        "switch",
        "generator",
        "lever",
        "elevator",
        "lift",
        "bridge",
        "finale",
        "panic",
        "crescendo",
        "radio",
        "rescue",
        "fuel",
        "gas",
        "crank",
        "control",
        "power",
        "gate",
        "ferry",
        "tram",
        "train"
    };

    for (int i = 0; i < sizeof(keywords); i++)
    {
        if (StrContains(text, keywords[i], false) != -1)
        {
            return true;
        }
    }

    return false;
}

bool IsProgressionEntity(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }

    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));

    int classType = GetProgressionClassType(classname);
    if (classType == 2)
    {
        return true;
    }

    if (classType == 0)
    {
        return false;
    }

    char targetName[128];
    GetProgressionEntityTargetName(entity, targetName, sizeof(targetName));
    return HasProgressionKeyword(targetName);
}

int FindRecentSmartLookUseBot(int preferredBot = 0)
{
    float now = GetGameTime();

    if (IsSurvivorBotClient(preferredBot)
        && g_fSmartLookLastUseCommandAt[preferredBot] > 0.0
        && now - g_fSmartLookLastUseCommandAt[preferredBot]
            <= g_fSmartLookBotUseConfirmWindow)
    {
        return preferredBot;
    }

    int bestBot = 0;
    float bestTime = 0.0;

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsSurvivorBotClient(bot))
        {
            continue;
        }

        float useAt = g_fSmartLookLastUseCommandAt[bot];
        if (useAt <= 0.0
            || now - useAt > g_fSmartLookBotUseConfirmWindow
            || useAt <= bestTime)
        {
            continue;
        }

        bestTime = useAt;
        bestBot = bot;
    }

    return bestBot;
}

void StopGuidesForBotProgressionUse(
    int bot,
    int entity,
    const char[] source
)
{
    if (!IsSurvivorBotClient(bot) || !IsActiveBotPositionGuide())
    {
        return;
    }

    char classname[64];
    char targetName[128];
    classname[0] = '\0';
    targetName[0] = '\0';

    if (entity > MaxClients && IsValidEntity(entity))
    {
        GetEntityClassname(entity, classname, sizeof(classname));
        GetProgressionEntityTargetName(entity, targetName, sizeof(targetName));
    }

    if (classname[0] == '\0')
    {
        strcopy(classname, sizeof(classname), "<none>");
    }

    if (targetName[0] == '\0')
    {
        strcopy(targetName, sizeof(targetName), "<none>");
    }

    DebugLog(
        "Bot progression interaction CONFIRMED: source=%s bot=%N entity=%d class=%s name=%s -> stopping all bot position guides; bot will vocalize PlayerEmphaticGo.",
        source,
        bot,
        entity,
        classname,
        targetName
    );

    // Stop every outstanding order first. This also prevents the other bots'
    // pending empty-result vocalizers from firing after one bot successfully
    // activated the progression object.
    StopAllBotPositionGuides();

    // A confirmed button/progression interaction is a successful action, not
    // an empty inspection. Use the positive push-forward response instead of
    // the normal PlayerAreaClear fallback.
    VocalizePositionGuideEndLine(bot, "PlayerEmphaticGo");
}

public void Event_PlayerUse(Event event, const char[] name, bool dontBroadcast)
{
    int bot = GetClientOfUserId(event.GetInt("userid"));
    int entity = event.GetInt("targetid");

    if (!IsSurvivorBotClient(bot) || !IsProgressionEntity(entity))
    {
        return;
    }

    StopGuidesForBotProgressionUse(bot, entity, "player_use");
}

public void Output_ProgressionActivated(
    const char[] output,
    int caller,
    int activator,
    float delay
)
{
    if (!IsProgressionEntity(caller))
    {
        return;
    }

    int bot = FindRecentSmartLookUseBot(activator);
    if (bot <= 0)
    {
        return;
    }

    StopGuidesForBotProgressionUse(bot, caller, output);
}

public void Event_CheckpointButtonUsed(Event event, const char[] name, bool dontBroadcast)
{
    int bot = GetClientOfUserId(event.GetInt("userid"));
    if (!IsSurvivorBotClient(bot))
    {
        bot = FindRecentSmartLookUseBot();
    }

    if (bot > 0)
    {
        StopGuidesForBotProgressionUse(bot, -1, "success_checkpoint_button_used");
    }
}

public void Event_CreatePanicEvent(Event event, const char[] name, bool dontBroadcast)
{
    int bot = GetClientOfUserId(event.GetInt("userid"));
    if (!IsSurvivorBotClient(bot))
    {
        bot = FindRecentSmartLookUseBot();
    }

    if (bot > 0)
    {
        StopGuidesForBotProgressionUse(bot, -1, "create_panic_event");
    }
}

public void Event_PlayerHurt(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));

    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || !IsFakeClient(client)
        || GetClientTeam(client) != 2)
    {
        return;
    }

    // Taking damage means real gameplay has priority over optional SmartLook.
    // Cancel at any phase and release any active MOVE order immediately.
    if (g_iSmartLookGuidePhase[client] != SmartLookGuide_None)
    {
        StopBotPositionGuide(client, true);
    }
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("userid"));
    if (victim <= 0 || victim > MaxClients)
    {
        return;
    }

    g_bHealthTargetDead[victim] = true;
    FinishHealthMarkersForTarget(victim, IsHealthTank(victim));
    ClearClientMarkersForTarget(victim);
    ClearClientMarker(victim);
}

public void Event_PlayerReset(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_bHealthTargetDead[client] = false;
    ClearClientMarkersForTarget(client);
    ClearClientMarker(client);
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
        StopBotPositionGuide(client, true);
        for (int recipient = 1; recipient <= MaxClients; recipient++)
        {
            g_iClientMarkerSpriteRef[client][recipient] = INVALID_ENT_REFERENCE;
        }

        g_iClientMarkerLightRef[client] = INVALID_ENT_REFERENCE;
        g_iClientMarkerGlowRef[client] = INVALID_ENT_REFERENCE;
        g_iClientMarkerGeneration[client] = 0;
        g_iHealthMarkerTargetRef[client] = 0;
        g_bHealthTargetDead[client] = false;
        g_bSmartLookForceUseActive[client] = false;
        g_fSmartLookLastUseCommandAt[client] = 0.0;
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
        g_bManagedPinSprite[entity] = false;
    }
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
    HandleManualSmartLook(client, false);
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
        HandleManualSmartLook(client, true);
        return Plugin_Continue;
    }

    if (!IsActiveHumanPlayer(client))
    {
        return Plugin_Continue;
    }

    // Any new manual vocalize replaces this player's previous marker.
    ClearClientMarker(client);

    // Any accepted manual vocalize aimed at a survivor gives one private HP
    // hint, independent of the shared chat cooldown or phrase recognition.
    ShowSurvivorHealthHint(client, FindVisiblePlayerTarget(client));

    VocalPhrase phrase = GetVocalPhrase(args);
    if (phrase != PHRASE_NONE)
    {
        if (phrase == PHRASE_HELP
            || phrase == PHRASE_STAY_TOGETHER
            || phrase == PHRASE_HURRY
            || phrase == PHRASE_MOVE_ON
            || phrase == PHRASE_FOLLOW_ME)
        {
            StartComeToCallerBotPositionGuides(client);
        }

        HandleLocalizedPhrase(client, phrase);
    }

    // PARROT MODULE:
    // Independent path. Any vocalizer concept can be copied to a survivor bot.
    // It does not require GetVocalPhrase() approval.
    QueueBotEchoVocalizeRaw(client, args);

    return Plugin_Continue;
}




void QueueBotEchoVocalizeRaw(int client, const char[] vocalize)
{
    if (vocalize[0] == '\0')
    {
        return;
    }

    int target = FindVisiblePlayerTarget(client);

    if (target <= 0
        || target > MaxClients
        || !IsClientInGame(target)
        || !IsFakeClient(target)
        || GetClientTeam(target) != 2)
    {
        return;
    }

    char echo[64];
    strcopy(echo, sizeof(echo), vocalize);

    int hash = FindCharInString(echo, '#');
    if (hash > 0)
    {
        echo[hash] = '\0';
        TrimString(echo);
    }

    if (echo[0] == '\0')
    {
        return;
    }

    // True parrot mode:
    // Do not wait for scenes. Every vocalize creates its own echo event.
    // This intentionally allows spam/chained vocalizations.
    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(target));
    pack.WriteString(echo);

    CreateTimer(
        0.5,
        Timer_ParrotSpamEcho,
        pack,
        TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE
    );
}


public Action Timer_ParrotSpamEcho(Handle timer, DataPack pack)
{
    pack.Reset();

    int bot = GetClientOfUserId(pack.ReadCell());

    char vocalize[64];
    pack.ReadString(vocalize, sizeof(vocalize));

    if (bot <= 0
        || bot > MaxClients
        || !IsClientInGame(bot)
        || !IsFakeClient(bot)
        || GetClientTeam(bot) != 2)
    {
        return Plugin_Stop;
    }

    if (vocalize[0] != '\0')
    {
        PerformSceneEx(
            bot,
            vocalize,
            "",
            DEFAULT_SCENE_PREDELAY,
            DEFAULT_SCENE_PITCH,
            SCENE_INITIATOR_PLUGIN
        );
    }

    return Plugin_Stop;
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
        CreateDistanceScaledEntityMarkerSprites(vocalizer, vocalizer);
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

void HandleManualSmartLook(int vocalizer, bool waitForCallerVocalize)
{
    int directEntity = -1;
    float hitPosition[3];
    float hitNormal[3];
    bool didHit = TraceLookRay(vocalizer, directEntity, hitPosition, hitNormal);

    int target = FindVisibleMarkableTarget(
        vocalizer,
        directEntity,
        hitPosition,
        waitForCallerVocalize
    );

    // Exact ray/aim/hull survivor targets receive HP instead of a pin. The
    // spray entry point keeps its original survivor behavior.
    if (waitForCallerVocalize && ShowSurvivorHealthHint(vocalizer, target))
    {
        return;
    }

    char directClass[64];
    char directName[128];
    char selectedClass[64];
    char selectedName[128];
    GetEntityDebugIdentity(
        directEntity,
        directClass,
        sizeof(directClass),
        directName,
        sizeof(directName)
    );
    GetEntityDebugIdentity(
        target,
        selectedClass,
        sizeof(selectedClass),
        selectedName,
        sizeof(selectedName)
    );
    DebugLog(
        "SmartLook trace caller=%N hit=%d hitpos=(%.1f %.1f %.1f) direct=%d/%s/%s selected=%d/%s/%s.",
        vocalizer,
        didHit,
        hitPosition[0],
        hitPosition[1],
        hitPosition[2],
        directEntity,
        directClass,
        directName,
        target,
        selectedClass,
        selectedName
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
            if (isSpecialInfected)
            {
                g_iHealthMarkerTargetRef[vocalizer] = EntIndexToEntRef(target);
                RefreshMarkerHealth(vocalizer);
            }

            StartSmartLookBotGuideToEntity(
                vocalizer,
                target,
                waitForCallerVocalize
            );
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

        float guidePosition[3];
        GetWorldMarkerPosition(hitPosition, hitNormal, guidePosition);
        StartSmartLookBotGuideToWorldPoint(vocalizer, guidePosition, waitForCallerVocalize);
    }
}

// -----------------------------------------------------------------------------
// Target health hints (private to the player who vocalized/owns the mark).
// -----------------------------------------------------------------------------
bool IsHealthSurvivor(int client)
{
    return client > 0 && client <= MaxClients && IsClientInGame(client)
        && !g_bHealthTargetDead[client] && IsPlayerAlive(client)
        && GetClientTeam(client) == 2
        && (!HasSendProp(client, "m_lifeState")
            || GetEntProp(client, Prop_Send, "m_lifeState") == 0);
}

bool ShowSurvivorHealthHint(int viewer, int target)
{
    if (!IsRealInGameClient(viewer) || !IsHealthSurvivor(target)
        || target == viewer || target == GetObservedPlayer(viewer))
    {
        return false;
    }

    PrintHintText(viewer, "%N %dhp", target,
        GetClientHealth(target) + GetSurvivorTemporaryHealth(target));
    return true;
}

bool IsHealthTank(int client)
{
    return client > 0 && client <= MaxClients && IsClientInGame(client)
        && GetClientTeam(client) == 3 && HasSendProp(client, "m_zombieClass")
        && GetEntProp(client, Prop_Send, "m_zombieClass") == ZOMBIECLASS_TANK;
}

bool IsDyingTank(int client)
{
    if (client < 1
        || client > MaxClients
        || !IsClientInGame(client)
        || GetClientTeam(client) != 3)
    {
        return false;
    }

    if (!HasEntProp(client, Prop_Send, "m_zombieClass")
        || GetEntProp(client, Prop_Send, "m_zombieClass") != ZOMBIECLASS_TANK)
    {
        return false;
    }

    return HasEntProp(client, Prop_Send, "m_isIncapacitated")
        && GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0;
}

int GetSurvivorTemporaryHealth(int client)
{
    if (!HasEntProp(client, Prop_Send, "m_healthBuffer")
        || !HasEntProp(client, Prop_Send, "m_healthBufferTime"))
    {
        return 0;
    }

    // Incapacitated survivors do not use the normal pills/adrenaline buffer
    // as their visible health value.
    if (HasEntProp(client, Prop_Send, "m_isIncapacitated")
        && GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0)
    {
        return 0;
    }

    float decayRate = 0.27;

    if (g_cvPainPillsDecayRate != null)
    {
        decayRate = g_cvPainPillsDecayRate.FloatValue;
    }

    float buffer = GetEntPropFloat(client, Prop_Send, "m_healthBuffer");
    float bufferTime = GetEntPropFloat(client, Prop_Send, "m_healthBufferTime");

    float temporaryHealth =
        buffer - ((GetGameTime() - bufferTime) * decayRate);

    /*
     * This matches the common L4D2 HUD/competitive-plugin convention:
     * ceil the live buffer and subtract one to avoid displaying the extra
     * permanent 1 HP as an additional temporary point after a revive.
     */
    int health = RoundToCeil(temporaryHealth) - 1;

    return health > 0 ? health : 0;
}

void FinishHealthMarkersForTarget(int target, bool tankDeath)
{
    if (target <= 0 || target > MaxClients || !IsClientInGame(target))
    {
        return;
    }
    int targetRef = EntIndexToEntRef(target);
    for (int owner = 1; owner <= MaxClients; owner++)
    {
        if (g_iHealthMarkerTargetRef[owner] != targetRef)
        {
            continue;
        }
        if (tankDeath && IsRealInGameClient(owner))
        {
            PrintHintText(owner, "%N x.x", target);
        }
        ClearClientMarker(owner);
    }
}

public void Event_HealthTankKilled(Event event, const char[] name, bool dontBroadcast)
{
    int tank = GetClientOfUserId(event.GetInt("userid"));
    if (tank > 0 && tank <= MaxClients)
    {
        g_bHealthTargetDead[tank] = true;
        FinishHealthMarkersForTarget(tank, true);
    }
}

public void Event_HealthRoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ClearHealthMarkers();
    for (int client = 1; client <= MaxClients; client++)
    {
        g_bHealthTargetDead[client] = false;
    }
}

public void Event_HealthRoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    ClearHealthMarkers();
}

public void OnMapEnd()
{
    ClearHealthMarkers();
}

void ClearHealthMarkers()
{
    for (int owner = 1; owner <= MaxClients; owner++)
    {
        if (g_iHealthMarkerTargetRef[owner] != 0)
        {
            ClearClientMarker(owner);
        }
    }
}

public Action Timer_RefreshMarkerHealth(Handle timer)
{
    for (int owner = 1; owner <= MaxClients; owner++)
    {
        if (g_iHealthMarkerTargetRef[owner] != 0)
        {
            RefreshMarkerHealth(owner);
        }
    }
    return Plugin_Continue;
}

void RefreshMarkerHealth(int owner)
{
    if (!IsRealInGameClient(owner))
    {
        ClearClientMarker(owner);
        return;
    }

    int target = EntRefToEntIndex(g_iHealthMarkerTargetRef[owner]);
    if (IsDyingTank(target))
    {
        // A dying Tank can temporarily reset to its original HP. Never show
        // that value; preserve the old TAB death hint and end the mark.
        g_bHealthTargetDead[target] = true;
        FinishHealthMarkersForTarget(target, true);
        return;
    }

    char specialName[32];
    if (!GetSpecialInfectedName(target, specialName, sizeof(specialName)))
    {
        ClearClientMarker(owner);
        return;
    }

    if (target <= MaxClients)
    {
        PrintHintText(owner, "%N %dhp", target, GetClientHealth(target));
    }
    else
    {
        PrintHintText(owner, "%s %dhp", specialName,
            GetEntProp(target, Prop_Data, "m_iHealth"));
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
    const float lookEndPosition[3],
    bool includeSurvivors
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

        if (includeSurvivors && IsHealthSurvivor(entity)
            && (i == 0 || HasClearViewToEntity(client, entity)))
        {
            return entity;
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

void GetEntityDebugIdentity(
    int entity,
    char[] classname,
    int classnameLength,
    char[] targetname,
    int targetnameLength
)
{
    strcopy(classname, classnameLength, "<invalid>");
    strcopy(targetname, targetnameLength, "<none>");

    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return;
    }

    GetEntityClassname(entity, classname, classnameLength);

    if (HasEntProp(entity, Prop_Data, "m_iName"))
    {
        char entityName[128];
        GetEntPropString(
            entity,
            Prop_Data,
            "m_iName",
            entityName,
            sizeof(entityName)
        );

        if (entityName[0] != '\0')
        {
            strcopy(targetname, targetnameLength, entityName);
        }
    }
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
        if (!IsClientInGame(entity) || !IsPlayerAlive(entity) || GetClientTeam(entity) != 3
            || g_bHealthTargetDead[entity] || IsDyingTank(entity)
            || (HasSendProp(entity, "m_lifeState")
                && GetEntProp(entity, Prop_Send, "m_lifeState") != 0))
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

    if ((StrEqual(classname, "witch", false) || StrEqual(classname, "witch_bride", false))
        && HasEntProp(entity, Prop_Data, "m_iHealth")
        && GetEntProp(entity, Prop_Data, "m_iHealth") > 0
        && (!HasEntProp(entity, Prop_Data, "m_lifeState")
            || GetEntProp(entity, Prop_Data, "m_lifeState") == 0))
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

bool IsSmartLookGuideCaller(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client)
        && IsPlayerAlive(client)
        && GetClientTeam(client) == 2;
}

bool IsValidSmartLookGuideOwner(
    int client,
    bool waitForCallerVocalize
)
{
    if (waitForCallerVocalize)
    {
        return IsSmartLookGuideCaller(client);
    }

    // Spray SmartLook may come from an idle/dead/spectating real player.
    return IsRealInGameClient(client);
}

bool IsSmartLookGuideBot(int client)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || !IsFakeClient(client)
        || !IsPlayerAlive(client)
        || GetClientTeam(client) != 2)
    {
        return false;
    }

    if (HasSendProp(client, "m_isIncapacitated")
        && GetEntProp(client, Prop_Send, "m_isIncapacitated", 1) != 0)
    {
        return false;
    }

    return true;
}

bool IsBotRevivingSomeone(int bot)
{
    if (!IsSmartLookGuideBot(bot)
        || !HasEntProp(bot, Prop_Send, "m_reviveTarget"))
    {
        return false;
    }

    int target = GetEntPropEnt(bot, Prop_Send, "m_reviveTarget");

    return target > 0
        && target <= MaxClients
        && IsClientInGame(target)
        && GetClientTeam(target) == 2;
}

bool CanBotAcceptPositionGuide(int bot)
{
    return IsSmartLookGuideBot(bot)
        && !IsBotRevivingSomeone(bot);
}

bool SurvivorNeedsImmediateHelp(int client)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || !IsPlayerAlive(client)
        || GetClientTeam(client) != 2)
    {
        return false;
    }

    if (HasSendProp(client, "m_isIncapacitated")
        && GetEntProp(client, Prop_Send, "m_isIncapacitated", 1) != 0)
    {
        return true;
    }

    if (HasSendProp(client, "m_isHangingFromLedge")
        && GetEntProp(client, Prop_Send, "m_isHangingFromLedge", 1) != 0)
    {
        return true;
    }

    static const char attackerProps[][] =
    {
        "m_tongueOwner",
        "m_pounceAttacker",
        "m_jockeyAttacker",
        "m_pummelAttacker"
    };

    for (int i = 0; i < sizeof(attackerProps); i++)
    {
        if (HasSendProp(client, attackerProps[i])
            && GetEntPropEnt(client, Prop_Send, attackerProps[i]) > 0)
        {
            return true;
        }
    }

    return false;
}

bool AnySurvivorNeedsImmediateHelp()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (SurvivorNeedsImmediateHelp(client))
        {
            return true;
        }
    }

    return false;
}

bool BotHasVisibleThreats(int bot)
{
    return IsSmartLookGuideBot(bot)
        && HasSendProp(bot, "m_hasVisibleThreats")
        && GetEntProp(bot, Prop_Send, "m_hasVisibleThreats") != 0;
}

void StartSmartLookBotGuideToEntity(
    int caller,
    int target,
    bool waitForCallerVocalize
)
{
    if (!IsValidSmartLookGuideOwner(caller, waitForCallerVocalize)
        || !IsUsableEntity(target))
    {
        return;
    }

    UsefulItem item = GetUsefulItem(target);
    char specialName[32];
    bool isSpecial =
        GetSpecialInfectedName(target, specialName, sizeof(specialName));

    if (item == ITEM_NONE && !isSpecial)
    {
        return;
    }

    float targetPosition[3];
    if (!GetEntityAimPosition(target, targetPosition))
    {
        return;
    }

    int targetRef = EntIndexToEntRef(target);
    if (targetRef == INVALID_ENT_REFERENCE)
    {
        return;
    }

    StartSmartLookBotGuidesForAllBots(
        caller,
        targetRef,
        targetPosition,
        waitForCallerVocalize
    );
}

void StartSmartLookBotGuideToWorldPoint(
    int caller,
    const float targetPosition[3],
    bool waitForCallerVocalize
)
{
    if (!IsValidSmartLookGuideOwner(caller, waitForCallerVocalize))
    {
        return;
    }

    StartSmartLookBotGuidesForAllBots(
        caller,
        INVALID_ENT_REFERENCE,
        targetPosition,
        waitForCallerVocalize
    );
}

void StartSmartLookBotGuidesForAllBots(
    int caller,
    int targetRef,
    const float targetPosition[3],
    bool waitForCallerVocalize
)
{
    if (!IsValidSmartLookGuideOwner(caller, waitForCallerVocalize))
    {
        return;
    }

    // SmartLook now broadcasts to every available living Survivor bot.
    // A bot already reviving someone is considered busy and ignores it.
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!CanBotAcceptPositionGuide(bot))
        {
            continue;
        }

        if (waitForCallerVocalize)
        {
            StartBotPositionGuide(
                bot,
                caller,
                targetRef,
                targetPosition,
                true,
                BotPositionGuide_Inspect,
                g_sLookGuideAckVocalize,
                g_sLookGuideTargetVocalize,
                g_sLookGuideEmptyVocalize,
                g_sLookGuideFailVocalize
            );
        }
        else
        {
            StartBotPositionGuide(
                bot,
                caller,
                targetRef,
                targetPosition,
                false,
                BotPositionGuide_Inspect,
                g_sSprayGuideAckVocalize,
                g_sSprayGuideTargetVocalize,
                g_sSprayGuideEmptyVocalize,
                g_sSprayGuideFailVocalize
            );
        }
    }
}

void StartComeToCallerBotPositionGuides(int caller)
{
    if (!IsSmartLookGuideCaller(caller))
    {
        return;
    }

    int targetRef = EntIndexToEntRef(caller);
    if (targetRef == INVALID_ENT_REFERENCE)
    {
        return;
    }

    float targetPosition[3];
    GetClientAbsOrigin(caller, targetPosition);

    // Help Me is an explicit team call, so every available living Survivor
    // bot may respond. Bots already reviving somebody ignore it.
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!CanBotAcceptPositionGuide(bot))
        {
            continue;
        }

        StartBotPositionGuide(
            bot,
            caller,
            targetRef,
            targetPosition,
            true,
            BotPositionGuide_ComeToCaller,
            g_sComeGuideAckVocalize,
            g_sComeGuideTargetVocalize,
            g_sComeGuideEmptyVocalize,
            g_sComeGuideFailVocalize
        );
    }
}

void StartBotPositionGuide(
    int bot,
    int caller,
    int targetRef,
    const float targetPosition[3],
    bool waitForCallerVocalize,
    BotPositionGuidePurpose purpose,
    const char[] ackVocalize,
    const char[] targetSuccessVocalize,
    const char[] emptySuccessVocalize,
    const char[] failureVocalize
)
{
    if (!CanBotAcceptPositionGuide(bot))
    {
        return;
    }

    StopBotPositionGuide(bot, true);

    g_iSmartLookGuideGeneration[bot]++;
    int generation = g_iSmartLookGuideGeneration[bot];

    g_iSmartLookGuideOwnerUserId[bot] = GetClientUserId(caller);
    g_iSmartLookGuideOwnerMarkerGeneration[bot] =
        g_iClientMarkerGeneration[caller];
    g_iSmartLookGuideTargetRef[bot] = targetRef;

    g_fSmartLookGuideWorldPosition[bot][0] = targetPosition[0];
    g_fSmartLookGuideWorldPosition[bot][1] = targetPosition[1];
    g_fSmartLookGuideWorldPosition[bot][2] = targetPosition[2];

    // Do not answer immediately. The human's SmartLook vocalize is allowed to
    // finish first. Movement time also does not start counting yet.
    g_fSmartLookGuideStartTime[bot] = 0.0;
    g_fBotPositionGuideNextRefresh[bot] = 0.0;
    g_iBotPositionGuidePurpose[bot] = purpose;
    g_bSmartLookGuideWaitForCallerVocalize[bot] =
        waitForCallerVocalize;

    strcopy(
        g_sBotPositionGuideAck[bot],
        sizeof(g_sBotPositionGuideAck[]),
        ackVocalize
    );
    strcopy(
        g_sBotPositionGuideTargetSuccess[bot],
        sizeof(g_sBotPositionGuideTargetSuccess[]),
        targetSuccessVocalize
    );
    strcopy(
        g_sBotPositionGuideEmptySuccess[bot],
        sizeof(g_sBotPositionGuideEmptySuccess[]),
        emptySuccessVocalize
    );
    strcopy(
        g_sBotPositionGuideFailure[bot],
        sizeof(g_sBotPositionGuideFailure[]),
        failureVocalize
    );

    g_iSmartLookGuidePhase[bot] = SmartLookGuide_WaitCallerVocalize;

    DataPack pack;

    CreateDataTimer(
        g_fSmartLookBotGuideCheckInterval,
        Timer_BotPositionGuide,
        pack,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );

    pack.WriteCell(GetClientUserId(bot));
    pack.WriteCell(generation);
}

public Action Timer_BotPositionGuide(Handle timer, DataPack pack)
{
    pack.Reset();

    int bot = GetClientOfUserId(pack.ReadCell());
    int generation = pack.ReadCell();

    if (!RunBotPositionGuideStep(bot, generation))
    {
        return Plugin_Stop;
    }

    return Plugin_Continue;
}

bool RunBotPositionGuideStep(int bot, int generation)
{
    if (!IsSmartLookGuideBot(bot)
        || g_iSmartLookGuideGeneration[bot] != generation)
    {
        return false;
    }

    // Reviving somebody always has priority over optional SmartLook/Help
    // movement. If a revive starts after this guide was accepted, release the
    // MOVE order immediately and let the native revive continue untouched.
    if (IsBotRevivingSomeone(bot))
    {
        StopBotPositionGuide(bot, true);
        return false;
    }

    int caller = GetClientOfUserId(g_iSmartLookGuideOwnerUserId[bot]);
    if (!IsValidSmartLookGuideOwner(
            caller,
            g_bSmartLookGuideWaitForCallerVocalize[bot])
        || g_iClientMarkerGeneration[caller]
            != g_iSmartLookGuideOwnerMarkerGeneration[bot])
    {
        StopBotPositionGuide(bot, true);
        return false;
    }

    float targetPosition[3];
    int targetEntity = INVALID_ENT_REFERENCE;

    if (g_iSmartLookGuideTargetRef[bot] != INVALID_ENT_REFERENCE)
    {
        targetEntity =
            EntRefToEntIndex(g_iSmartLookGuideTargetRef[bot]);

        if (targetEntity == INVALID_ENT_REFERENCE
            || !IsUsableEntity(targetEntity))
        {
            DebugLog(
                "Guide target vanished/invalid for bot=%N targetRef=%d; stopping guide.",
                bot,
                g_iSmartLookGuideTargetRef[bot]
            );
            StopBotPositionGuide(bot, true);
            return false;
        }

        if (g_iBotPositionGuidePurpose[bot] == BotPositionGuide_ComeToCaller)
        {
            if (targetEntity > MaxClients
                || !IsClientInGame(targetEntity)
                || !IsPlayerAlive(targetEntity)
                || GetClientTeam(targetEntity) != 2)
            {
                StopBotPositionGuide(bot, true);
                return false;
            }

            GetClientAbsOrigin(targetEntity, targetPosition);
        }
        else if (!GetEntityAimPosition(targetEntity, targetPosition))
        {
            StopBotPositionGuide(bot, true);
            return false;
        }
    }
    else
    {
        targetPosition[0] = g_fSmartLookGuideWorldPosition[bot][0];
        targetPosition[1] = g_fSmartLookGuideWorldPosition[bot][1];
        targetPosition[2] = g_fSmartLookGuideWorldPosition[bot][2];
    }

    if (g_iSmartLookGuidePhase[bot]
        == SmartLookGuide_WaitCallerVocalize)
    {
        // SmartLook's command listener runs before the player's scene is fully
        // established, so this repeating timer gives Scene Processor time to
        // observe it and then waits until the actor is genuinely free.
        if (g_bSmartLookGuideWaitForCallerVocalize[bot]
            && IsActorBusy(caller))
        {
            return true;
        }

        // Do not start a forced MOVE while this bot is already speaking.
        if (IsActorBusy(bot))
        {
            return true;
        }

        if (g_iBotPositionGuidePurpose[bot] == BotPositionGuide_Inspect)
        {
            MakeSingleSurvivorBotLookAtMarker(bot, targetPosition);
        }

        VocalizePositionGuideBot(
            bot,
            g_sBotPositionGuideAck[bot]
        );
        g_iSmartLookGuidePhase[bot] = SmartLookGuide_WaitBotYes;
        return true;
    }

    if (g_iSmartLookGuidePhase[bot] == SmartLookGuide_WaitBotYes)
    {
        // The profile-specific acknowledgement must finish before movement.
        if (IsActorBusy(bot))
        {
            return true;
        }

        if (g_iBotPositionGuidePurpose[bot] == BotPositionGuide_Inspect)
        {
            MakeSingleSurvivorBotLookAtMarker(bot, targetPosition);
        }

        return BeginBotPositionGuideMovement(
            bot,
            targetEntity,
            targetPosition
        );
    }

    if (g_iSmartLookGuidePhase[bot] == SmartLookGuide_Moving)
    {
        bool isHelp =
            g_iBotPositionGuidePurpose[bot] == BotPositionGuide_ComeToCaller;

        // Inspect keeps the bot visually committed to the marked point.
        // Help follows a moving player naturally without forcing view angles.
        if (!isHelp)
        {
            MakeSingleSurvivorBotLookAtMarker(bot, targetPosition);
        }

        float botPosition[3];
        GetClientAbsOrigin(bot, botPosition);

        float targetDistance = GetVectorDistance(botPosition, targetPosition);
        if (targetDistance <= g_fSmartLookBotGuideCloseDistance)
        {
            if (!isHelp)
            {
                DebugLog(
                    "SmartLook arrival: bot=%N targetEnt=%d dist=%.1f <= %.1f; looking at ping and sending one native USE impulse.",
                    bot,
                    targetEntity,
                    targetDistance,
                    g_fSmartLookBotGuideCloseDistance
                );
            }

            return CompleteBotPositionGuideAtTarget(
                bot,
                targetEntity,
                targetPosition
            );
        }

        float now = GetGameTime();

        if ((now - g_fSmartLookGuideStartTime[bot])
            >= g_fSmartLookBotGuideMaxDuration)
        {
            char failureVocalize[48];
            strcopy(
                failureVocalize,
                sizeof(failureVocalize),
                g_sBotPositionGuideFailure[bot]
            );

            StopBotPositionGuide(bot, true);

            VocalizePositionGuideEndLine(bot, failureVocalize);
            return false;
        }

        // Help's target can move. Refresh only twice per second instead of
        // hammering CommandABot every 0.1-second guide tick.
        if (isHelp
            && now >= g_fBotPositionGuideNextRefresh[bot])
        {
            CommandSurvivorBotMoveToPoint(bot, targetPosition);
            g_fBotPositionGuideNextRefresh[bot] =
                now + g_fBotPositionGuideRefreshInterval;
        }

        // Visible combat is enough to abandon optional inspection.
        // Help intentionally does not cancel merely because the caller or
        // another Survivor becomes incapacitated -- that is what Help is for.
        if (BotHasVisibleThreats(bot)
            || (!isHelp && AnySurvivorNeedsImmediateHelp()))
        {
            StopBotPositionGuide(bot, true);
            return false;
        }

        return true;
    }

    if (g_iSmartLookGuidePhase[bot]
        == SmartLookGuide_WaitSuccessVocalize)
    {
        bool inspectGuide =
            g_iBotPositionGuidePurpose[bot] == BotPositionGuide_Inspect;

        // Inspection keeps the bot aimed at the exact marked point throughout
        // the USE-confirmation wait and the eventual success vocalizer.
        // Come-to-caller does not force view angles.
        if (inspectGuide)
        {
            MakeSingleSurvivorBotLookAtMarker(bot, targetPosition);
        }

        // Empty/world-point Inspect deliberately delays PlayerAreaClear for a
        // fraction of a second after the USE tap. If announce-style button or
        // progression confirmation arrives first, StopGuidesForBotProgressionUse
        // stops every guide and gives the confirmed bot PlayerEmphaticGo.
        if (inspectGuide && g_fSmartLookUseResultDeadline[bot] > 0.0)
        {
            if (GetGameTime() < g_fSmartLookUseResultDeadline[bot])
            {
                return true;
            }

            g_fSmartLookUseResultDeadline[bot] = 0.0;

            DebugLog(
                "SmartLook USE confirmation timeout: bot=%N no progression confirmation -> normal empty success vocalizer=%s.",
                bot,
                g_sBotPositionGuideEmptySuccess[bot]
            );

            VocalizePositionGuideEndLine(
                bot,
                g_sBotPositionGuideEmptySuccess[bot]
            );
            return true;
        }

        if (IsActorBusy(bot))
        {
            return true;
        }

        bool attackTarget =
            inspectGuide && IsNormalSpecialInfected(targetEntity);

        StopBotPositionGuide(bot, true);

        if (attackTarget)
        {
            CommandSurvivorBotAttackTarget(bot, targetEntity);
        }

        return false;
    }

    StopBotPositionGuide(bot, true);
    return false;
}

bool BeginBotPositionGuideMovement(
    int bot,
    int targetEntity,
    const float targetPosition[3]
)
{
    float botPosition[3];
    GetClientAbsOrigin(bot, botPosition);

    float initialDistance = GetVectorDistance(botPosition, targetPosition);
    if (initialDistance <= g_fSmartLookBotGuideCloseDistance)
    {
        if (g_iBotPositionGuidePurpose[bot] == BotPositionGuide_Inspect)
        {
            DebugLog(
                "SmartLook arrival: bot=%N already close targetEnt=%d dist=%.1f <= %.1f; looking at ping and sending one native USE impulse.",
                bot,
                targetEntity,
                initialDistance,
                g_fSmartLookBotGuideCloseDistance
            );
        }

        return CompleteBotPositionGuideAtTarget(
            bot,
            targetEntity,
            targetPosition
        );
    }

    bool isHelp =
        g_iBotPositionGuidePurpose[bot] == BotPositionGuide_ComeToCaller;

    if (BotHasVisibleThreats(bot)
        || (!isHelp && AnySurvivorNeedsImmediateHelp()))
    {
        StopBotPositionGuide(bot, true);
        return false;
    }

    CommandSurvivorBotMoveToPoint(bot, targetPosition);

    float now = GetGameTime();

    g_bSmartLookGuideMoveActive[bot] = true;
    g_fSmartLookGuideStartTime[bot] = now;
    g_fBotPositionGuideNextRefresh[bot] =
        now + g_fBotPositionGuideRefreshInterval;
    g_iSmartLookGuidePhase[bot] = SmartLookGuide_Moving;

    return true;
}

bool CompleteBotPositionGuideAtTarget(
    int bot,
    int targetEntity,
    const float targetPosition[3]
)
{
    BeginBotPositionGuideSuccessVocalize(
        bot,
        targetEntity,
        targetPosition
    );
    return true;
}

void StartSmartLookNativeUse(
    int bot,
    const float targetPosition[3]
)
{
    if (!IsSmartLookGuideBot(bot)
        || g_iBotPositionGuidePurpose[bot] != BotPositionGuide_Inspect)
    {
        return;
    }

    float botPosition[3];
    float eyePosition[3];
    GetClientAbsOrigin(bot, botPosition);
    GetClientEyePosition(bot, eyePosition);

    float originDistance = GetVectorDistance(botPosition, targetPosition);
    float eyeDistance = GetVectorDistance(eyePosition, targetPosition);

    // Queue one native USE tap. OnPlayerRunCmd consumes this flag on the next
    // command frame and injects IN_USE exactly once. The engine itself decides
    // what the bot is actually looking at / can use.
    g_bSmartLookForceUseActive[bot] = true;

    DebugLog(
        "SmartLook USE queued: bot=%N originDist=%.1f eyeDist=%.1f one-frame impulse target=(%.1f %.1f %.1f).",
        bot,
        originDistance,
        eyeDistance,
        targetPosition[0],
        targetPosition[1],
        targetPosition[2]
    );
}

void BeginBotPositionGuideSuccessVocalize(
    int bot,
    int targetEntity,
    const float targetPosition[3]
)
{
    bool hadRealTarget =
        targetEntity != INVALID_ENT_REFERENCE
        && targetEntity > 0
        && IsUsableEntity(targetEntity);

    // LOS has been acquired. Release any active MOVE order, but deliberately
    // keep the guide/timer alive until the automatic vocal scene is finished.
    if (g_bSmartLookGuideMoveActive[bot])
    {
        ResetSurvivorBotCommand(bot);
        g_bSmartLookGuideMoveActive[bot] = false;
    }

    bool inspectGuide =
        g_iBotPositionGuidePurpose[bot] == BotPositionGuide_Inspect;

    if (inspectGuide)
    {
        MakeSingleSurvivorBotLookAtMarker(bot, targetPosition);
    }

    // Set the phase before any interaction/vocalization. Scene Processor can
    // observe a PerformSceneEx immediately, and progression outputs can also
    // arrive immediately after the one-frame USE command.
    g_iSmartLookGuidePhase[bot] =
        SmartLookGuide_WaitSuccessVocalize;

    if (inspectGuide && !hadRealTarget)
    {
        // World-point Inspect is the path used by map buttons whose visible
        // model is not itself the usable entity. Tap native USE once, then wait
        // briefly before saying AreaClear. A confirmed progression interaction
        // during this window replaces AreaClear with PlayerEmphaticGo.
        g_fSmartLookUseResultDeadline[bot] =
            GetGameTime() + g_fSmartLookBotUseConfirmWindow;

        StartSmartLookNativeUse(bot, targetPosition);

        DebugLog(
            "SmartLook empty/world USE pending: bot=%N waiting %.2fs for progression confirmation before fallback vocalizer=%s.",
            bot,
            g_fSmartLookBotUseConfirmWindow,
            g_sBotPositionGuideEmptySuccess[bot]
        );
        return;
    }

    g_fSmartLookUseResultDeadline[bot] = 0.0;

    // Real entity targets keep their existing immediate success behavior.
    VocalizePositionGuideSuccess(bot, hadRealTarget);
}

void MakeSingleSurvivorBotLookAtMarker(
    int bot,
    const float markerPosition[3]
)
{
    if (!IsSmartLookGuideBot(bot))
    {
        return;
    }

    float eyePosition[3];
    float direction[3];
    float lookAngles[3];

    GetClientEyePosition(bot, eyePosition);
    MakeVectorFromPoints(eyePosition, markerPosition, direction);

    if (GetVectorLength(direction) <= 1.0)
    {
        return;
    }

    GetVectorAngles(direction, lookAngles);
    lookAngles[2] = 0.0;

    TeleportEntity(bot, NULL_VECTOR, lookAngles, NULL_VECTOR);
}

void VocalizePositionGuideSuccess(int bot, bool hasRealTarget)
{
    if (hasRealTarget)
    {
        VocalizePositionGuideEndLine(
            bot,
            g_sBotPositionGuideTargetSuccess[bot]
        );
        return;
    }

    VocalizePositionGuideEndLine(
        bot,
        g_sBotPositionGuideEmptySuccess[bot]
    );
}

void VocalizePositionGuideEndLine(int bot, const char[] concept)
{
    if (!IsSmartLookGuideBot(bot) || concept[0] == '\0')
    {
        return;
    }

    // OnSceneStageChanged fires from PerformSceneEx. Mark only this next
    // scene-start as expected so the remaining guided bots keep moving.
    g_bBotPositionGuideIgnoreNextEndScene[bot] = true;
    VocalizePositionGuideBot(bot, concept);
}

void VocalizePositionGuideBot(int bot, const char[] concept)
{
    if (!IsSmartLookGuideBot(bot) || concept[0] == '\0')
    {
        return;
    }

    PerformSceneEx(
        bot,
        concept,
        "",
        DEFAULT_SCENE_PREDELAY,
        DEFAULT_SCENE_PITCH,
        SCENE_INITIATOR_PLUGIN
    );
}

void CommandSurvivorBotMoveToPoint(
    int bot,
    const float position[3]
)
{
    if (!IsSmartLookGuideBot(bot))
    {
        return;
    }

    char script[256];
    Format(
        script,
        sizeof(script),
        "CommandABot({cmd=1,bot=GetPlayerFromUserID(%d),pos=Vector(%f,%f,%f)})",
        GetClientUserId(bot),
        position[0],
        position[1],
        position[2]
    );

    SetVariantString(script);
    AcceptEntityInput(bot, "RunScriptCode");
}

void ResetSurvivorBotCommand(int bot)
{
    if (bot <= 0
        || bot > MaxClients
        || !IsClientInGame(bot)
        || !IsFakeClient(bot))
    {
        return;
    }

    char script[128];
    Format(
        script,
        sizeof(script),
        "CommandABot({cmd=3,bot=GetPlayerFromUserID(%d)})",
        GetClientUserId(bot)
    );

    SetVariantString(script);
    AcceptEntityInput(bot, "RunScriptCode");
}

void StopBotPositionGuide(int bot, bool resetMove)
{
    if (bot <= 0 || bot > MaxClients)
    {
        return;
    }

    if (resetMove && g_bSmartLookGuideMoveActive[bot])
    {
        ResetSurvivorBotCommand(bot);
    }

    g_bSmartLookGuideMoveActive[bot] = false;

    // Cancel a queued one-frame USE impulse if the guide is interrupted before
    // the bot's next command frame.
    g_bSmartLookForceUseActive[bot] = false;
    g_fSmartLookUseResultDeadline[bot] = 0.0;

    g_iSmartLookGuideGeneration[bot]++;
    g_iSmartLookGuideOwnerUserId[bot] = 0;
    g_iSmartLookGuideOwnerMarkerGeneration[bot] = 0;
    g_iSmartLookGuideTargetRef[bot] = INVALID_ENT_REFERENCE;
    g_fSmartLookGuideStartTime[bot] = 0.0;
    g_fBotPositionGuideNextRefresh[bot] = 0.0;
    g_iBotPositionGuidePurpose[bot] = BotPositionGuide_None;
    g_bSmartLookGuideWaitForCallerVocalize[bot] = false;
    g_bBotPositionGuideIgnoreNextEndScene[bot] = false;
    g_iSmartLookGuidePhase[bot] = SmartLookGuide_None;

    g_sBotPositionGuideAck[bot][0] = '\0';
    g_sBotPositionGuideTargetSuccess[bot][0] = '\0';
    g_sBotPositionGuideEmptySuccess[bot][0] = '\0';
    g_sBotPositionGuideFailure[bot][0] = '\0';

    g_fSmartLookGuideWorldPosition[bot][0] = 0.0;
    g_fSmartLookGuideWorldPosition[bot][1] = 0.0;
    g_fSmartLookGuideWorldPosition[bot][2] = 0.0;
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

    // With world-space sprite scaling, a constant world size naturally looks
    // smaller with distance. Grow the marker proportionally to distance so its
    // apparent on-screen size stays useful, while clamping nearby markers to
    // the small size that already looks correct.
    float scale = g_fSpriteMaxScale * distanceRatio;
    if (scale < g_fSpriteMinScale)
    {
        scale = g_fSpriteMinScale;
    }

    return scale;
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

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsSpriteRecipient(recipient))
        {
            continue;
        }

        float spriteScale = GetDistanceBasedSpriteScale(recipient, position);
        g_iClientMarkerSpriteRef[markerOwner][recipient] =
            CreateAttachedArrowSprite(entity, position, spriteScale, recipient);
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

float GetMaterialAdjustedSpriteScale(float scale)
{
    return scale * g_fSpriteTextureScale;
}

int CreateAttachedArrowSprite(
    int entity,
    float position[3],
    float spriteScale,
    int recipient
)
{
    int sprite = CreateArrowSprite(position, spriteScale, recipient);

    if (sprite > MaxClients && IsValidEntity(sprite))
    {
        SetVariantString("!activator");
        AcceptEntityInput(sprite, "SetParent", entity, sprite);
        return EntIndexToEntRef(sprite);
    }

    return INVALID_ENT_REFERENCE;
}

void GetWorldMarkerPosition(
    const float hitPosition[3],
    const float hitNormal[3],
    float position[3]
)
{
    float offset = 1.0;

    position[0] = hitPosition[0] + hitNormal[0] * offset;
    position[1] = hitPosition[1] + hitNormal[1] * offset;
    position[2] = hitPosition[2] + hitNormal[2] * offset + g_fSpriteHeight;
}

void CreateDistanceScaledWorldMarkerSprites(
    int markerOwner,
    const float hitPosition[3],
    const float hitNormal[3]
)
{
    float position[3];
    GetWorldMarkerPosition(hitPosition, hitNormal, position);

    // World/empty-space pings follow the same per-recipient sizing rules as
    // item/look and spray markers. Each human recipient gets a private sprite
    // copy, initially sized from that recipient's own distance to the ping.
    // Timer_UpdatePrivateSpriteScales recalculates each copy every second as
    // that recipient moves closer to or farther from the marked point.
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsSpriteRecipient(recipient))
        {
            continue;
        }

        float spriteScale = GetDistanceBasedSpriteScale(recipient, position);
        g_iClientMarkerSpriteRef[markerOwner][recipient] =
            CreateArrowSprite(position, spriteScale, recipient);
    }
}

int CreateArrowSprite(float position[3], float scale, int recipient)
{
    char spriteAlpha[8];
    char spriteScale[16];
    char spriteFramerate[16];

    Format(spriteAlpha, sizeof(spriteAlpha), "%d", g_iSpriteAlpha);
    Format(spriteScale, sizeof(spriteScale), "%.4f", GetMaterialAdjustedSpriteScale(scale));
    Format(spriteFramerate, sizeof(spriteFramerate), "%.2f", 0.0);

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
        g_bPrivateSpriteDistanceScaled[sprite] = true;
        g_bManagedPinSprite[sprite] = true;
        SDKHook(sprite, SDKHook_SetTransmit, Hook_PrivateMarkerSpriteTransmit);
    }

    // Treat m_flSpriteScale as world-unit size instead of a multiplier of the
    // 512x512 texture dimensions.
    if (HasSendProp(sprite, "m_bWorldSpaceScale"))
    {
        SetEntProp(sprite, Prop_Send, "m_bWorldSpaceScale", 1);
    }

    DispatchKeyValue(sprite, "spawnflags", "1");
    DispatchKeyValue(sprite, "model", g_sSpriteModel);
    DispatchKeyValue(sprite, "rendercolor", g_sMarkerColor);
    DispatchKeyValue(sprite, "renderamt", spriteAlpha);
    DispatchKeyValue(sprite, "scale", spriteScale);
    DispatchKeyValue(sprite, "framerate", spriteFramerate);
    DispatchKeyValue(sprite, "frame", "0");
    DispatchKeyValue(sprite, "rendermode", "5");
    DispatchKeyValue(sprite, "fademindist", "-1");
    DispatchKeyValue(sprite, "fademaxdist", "0");
    DispatchKeyValueVector(sprite, "origin", position);
    DispatchSpawn(sprite);
    AcceptEntityInput(sprite, "ShowSprite");

    // env_sprite may mark itself FL_EDICT_ALWAYS/FL_EDICT_PVSCHECK while it is
    // spawned/turned on. Those optimized transmit modes bypass SetTransmit(),
    // which would make every recipient-specific copy visible to every player.
    // Clear them only after the sprite is fully spawned and shown so the engine
    // performs a per-client FULLCHECK and our SDKHook_SetTransmit can filter it.
    if (IsValidEdict(sprite))
    {
        int edictFlags = GetEdictFlags(sprite);
        edictFlags &= ~FL_EDICT_ALWAYS;
        edictFlags &= ~FL_EDICT_PVSCHECK;
        SetEdictFlags(sprite, edictFlags);
    }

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

public Action Timer_AnimateManagedPinSprites(Handle timer)
{
    g_iSpriteAnimationFrame++;
    if (g_iSpriteAnimationFrame >= g_iSpriteFrameCount)
    {
        g_iSpriteAnimationFrame = 0;
    }

    float frame = float(g_iSpriteAnimationFrame);

    for (int sprite = MaxClients + 1; sprite < MAX_TRACKED_ENTITIES; sprite++)
    {
        if (!g_bManagedPinSprite[sprite])
        {
            continue;
        }

        if (!IsValidEntity(sprite))
        {
            g_bManagedPinSprite[sprite] = false;
            continue;
        }

        if (HasSendProp(sprite, "m_flFrame"))
        {
            SetEntPropFloat(sprite, Prop_Send, "m_flFrame", frame);
        }
    }

    return Plugin_Continue;
}

public Action Timer_UpdatePrivateSpriteScales(Handle timer)
{
    // Keep every active pin on the same policy: one private copy per human
    // recipient, with that recipient's size recalculated once per second.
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
            g_bManagedPinSprite[sprite] = false;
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

        float desiredScale = GetMaterialAdjustedSpriteScale(
            GetDistanceBasedSpriteScale(recipient, position)
        );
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
        if (g_iClientMarkerGlowRef[client] == targetRef
            || g_iHealthMarkerTargetRef[client] == targetRef)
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
    g_iHealthMarkerTargetRef[client] = 0;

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

public Action Command_VocalizeDebug(int client, int args)
{
    g_bDebug = !g_bDebug;

    if (client > 0)
    {
        ReplyToCommand(
            client,
            "[RBS VOCALIZE DEBUG] Debug %s.",
            g_bDebug ? "enabled" : "disabled"
        );
    }

    PrintToServer(
        "[RBS VOCALIZE DEBUG] Debug %s.",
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
    PrintToServer("[RBS VOCALIZE] %s", buffer);
}

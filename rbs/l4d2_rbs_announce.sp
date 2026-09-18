#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS ANNOUNCE - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. Use l4d2_rbs_pdata as the source for membership, rank, points, ping and GeoIP player data.
 * 6. Write plugin activity to logs/l4d2_rbs_announce.log.
 * 7. Keep player-facing text localized in English, Spanish and Portuguese.
 * 8. Read each client's current SourceMod language whenever a message needs it.
 * 9. Keep the L4D chat color formatting established by the original announce plugin.
 * 10. Own the saferoom-exit membership roster and resolve all roster player data through l4d2_rbs_pdata.
 */

// Version 1.33 - Ignore fake clients in disconnect handling so zombie bot churn is not written to the announce audit log.
// Version 1.32 - Fix connect/disconnect chat formatting after GeoIP fields were removed from player-facing messages.
// Version 1.31 - Remove all GeoIP/location information from player-facing chat while keeping pdata and audit-log location data unchanged.
// Version 1.30 - Show empty GeoIP fields instead of question marks, format connect/disconnect location fields with dashes, and display unavailable average ping as 0ms.
// Version 1.29 - Delay connection announcements by five seconds and show pdata average ping and GeoIP names on connect/disconnect, plus live ping and region/country on the TAB roster.
// Version 1.28 - Move the saferoom-exit membership roster from MOTD into announce using pdata only.
// Version 1.27 - Played the chat notification sound for the client opening the TAB roster and restored the one-second hold time.
// Version 1.26 - Fixed native pills/adrenaline handoff detection using L4D2 award events.
// Version 1.25 - Increased the scoreboard TAB hold time to 1.5 seconds.
// Version 1.24 - Added separate campaign announcements for giving pills and adrenaline.
// Version 1.23 - Changed the scoreboard roster trigger to require holding TAB for one second.
// Version 1.22 - Added normal self-heal, pills and adrenaline announcements with separate counters.
// Version 1.21 - Added normal other-player heal announcements with a counter separate from high-health heals.
// Version 1.20 - Announced revives and ledge saves of survivor bots by active players.
// Version 1.19 - Omitted unavailable member ranks from roster and connection announcements.
// Version 1.18 - Displayed unavailable member ranks as #last instead of the sentinel integer.
// Version 1.17 - Sorted the scoreboard roster by membership, rank and player name.
// Version 1.16 - Added player language and member rank to connection announcements.
// Version 1.15 - Changed action counters to green and preserved them across maps in the same campaign.
// Version 1.14 - Removed the unnecessary chat-color mode from round counter formatting.
// Version 1.13 - Applied olive highlighting to every per-round action counter.
// Version 1.12 - Highlighted the first per-round action count with green.
// Version 1.11 - Replaced connection status details with localized sentence-style notices.
// Version 1.10 - Removed rank padding and omitted the rank field for non-members.
// Version 1.09 - Replaced numeric zero padding with left spaces while keeping the rank green.
// Version 1.08 - Highlighted the rank prefix and padding with olive while keeping rank digits default.
// Version 1.07 - Kept rank padding in default color and highlighted only rank digits with olive.
// Version 1.06 - Fixed roster team color by using a single team-color transition per line.
// Version 1.05 - Highlighted significant roster rank digits while leaving zero padding unhighlighted.
// Version 1.04 - Padded roster ranks and removed the non-member points label.
// Version 1.03 - Unified roster formatting with rank and points display variables.
// Version 1.02 - Combined roster details into one line and removed connection time.
// Version 1.01 - Added localized member rank and points to the scoreboard roster.
// Version 1.00 - Initial RBS announce release using l4d2_rbs_pdata for ping.

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <multicolors>
#include <l4d2_rbs_pdata>

// Left 4 DHooks runtime native. The forward is discovered by name.
native float L4D_GetTempHealth(int client);

#define PLUGIN_VERSION "1.33"

#define TEAM_SURVIVOR  2
#define TEAM_INFECTED  3

#define ZCLASS_SMOKER  1
#define ZCLASS_BOOMER  2
#define ZCLASS_HUNTER  3
#define ZCLASS_SPITTER 4
#define ZCLASS_JOCKEY  5
#define ZCLASS_CHARGER 6
#define ZCLASS_TANK    8

#define MAX_ENTITY_SLOTS 2048
#define MAX_TRANSLATION_LENGTH 64
#define MAX_ANNOUNCEMENT_MESSAGE 192
#define MAX_MELEE_NAME 64
#define MAX_AUDIT_LOG_MESSAGE 512

#define L4D2_AWARD_GIVE_PILLS      68
#define L4D2_AWARD_GIVE_ADRENALINE 69

#define HEALTH_WASTE_THRESHOLD 80

#define FRIENDLY_FIRE_ANNOUNCE_THRESHOLD 2
#define FRIENDLY_FIRE_HIT_DEBOUNCE 0.35
#define FRIENDLY_FIRE_ANNOUNCE_COOLDOWN 1.0

#define SAFEROOM_SPAM_THRESHOLD 6
#define SAFEROOM_SPAM_WINDOW 12.0
#define SAFEROOM_SPAM_COOLDOWN 30.0

#define DEFAULT_ANNOUNCE_COOLDOWN 0.50
#define EVENT_ACTIVATION_DEDUPE 1.0
#define EVENT_ACTIVATOR_MEMORY 3.0
#define USE_COMMAND_CONFIRM_WINDOW 0.75
#define TANK_ACTIVATION_LINK_WINDOW 4.0
#define HEAL_BEGIN_TIMEOUT 10.0
#define ITEM_USE_SNAPSHOT_TIMEOUT 1.5
#define ENTITY_OWNERSHIP_DURATION 45.0
#define AFK_ATTRIBUTION_DURATION 10.0
#define PLAYER_LIST_SCOREBOARD_HOLD_TIME 1.0
#define CONNECTION_ANNOUNCEMENT_DELAY 5.0
#define PLAYER_LIST_SEPARATOR_LENGTH 78
#define SOUND_CHAT_MESSAGE "UI/beepclear.wav"
#define DELAYED_DAMAGE_ATTRIBUTION_DURATION 10.0
#define THROW_DETONATION_MEMORY 2.0
#define BOOMER_EVENT_MEMORY 0.40
#define BOOMER_COLLECTION_DELAY 0.20
#define MOLOTOV_TANK_RADIUS 320.0
#define BILE_TANK_RADIUS 320.0

#define MODEL_GASCAN          "models/props_junk/gascan001a.mdl"
#define MODEL_PROPANE_TANK    "models/props_junk/propanecanister001a.mdl"

#if !defined IN_ATTACK
#define IN_ATTACK (1 << 0)
#endif

#if !defined IN_USE
#define IN_USE (1 << 5)
#endif

#if !defined IN_SCORE
#define IN_SCORE (1 << 16)
#endif

enum AnnouncementLanguage
{
    Language_English = 0,
    Language_Portuguese,
    Language_Spanish,
    Language_Count
};


char g_sSaferoomRosterNonMembersLabel[Language_Count][64] =
{
    "Not members:",
    "Não membros:",
    "No miembros:"
};

char g_sSaferoomRosterThanks[Language_Count][160] =
{
    "\x05[RBS ANNOUNCE]\x01 \x03Thank you for being a member!\x01",
    "\x05[RBS ANNOUNCE]\x01 \x03Obrigado por ser membro!\x01",
    "\x05[RBS ANNOUNCE]\x01 \x03¡Gracias por ser miembro!\x01"
};

char g_sSaferoomRosterBenefits[Language_Count][192] =
{
    "\x05[RBS ANNOUNCE]\x01 Join the group for \x03rank, voting and friendly-fire protection\x01!",
    "\x05[RBS ANNOUNCE]\x01 Entre no grupo para ter \x03rank, votação e proteção contra fogo amigo\x01!",
    "\x05[RBS ANNOUNCE]\x01 Entra al grupo para obtener \x03rango, votación y protección contra fuego amigo\x01!"
};

enum AnnouncementId
{
    Announce_PropaneExploded = 0,
    Announce_GasCanExploded,
    Announce_PipeBombThrown,
    Announce_BileJarThrown,
    Announce_MolotovThrown,
    Announce_TankBiled,
    Announce_MedkitSelf,
    Announce_MedkitOther,
    Announce_MedkitOtherHighHealth,
    Announce_PillsUsed,
    Announce_AdrenalineUsed,
    Announce_SurvivorRevived,
    Announce_SurvivorSaved,
    Announce_WitchStartled,
    Announce_InfectedKilled,
    Announce_FFShot,
    Announce_FFBurned,
    Announce_FFHit,
    Announce_FFCut,
    Announce_FFChainsawed,
    Announce_SurvivorIncapacitated,
    Announce_SurvivorKilled,
    Announce_EventActivated,
    Announce_CarAlarm,
    Announce_TankActivated,
    Announce_SaferoomSpam,
    Announce_BoomerOne,
    Announce_BoomerMany,
    Announce_SurvivorRescued,
    Announce_MedkitSelfNormal,
    Announce_PillsSelfNormal,
    Announce_AdrenalineSelfNormal,
    Announce_PillsGiven,
    Announce_AdrenalineGiven,
    Announcement_Count
};

enum ExplodableType
{
    Explodable_None = 0,
    Explodable_GasCan,
    Explodable_Propane
};

enum ActionKind
{
    Action_None = 0,
    Action_Direct,
    Action_MolotovProjectile,
    Action_MolotovFire,
    Action_BileProjectile,
    Action_PipeBombProjectile,
    Action_ExplosiveProp
};

enum DamageVerb
{
    Verb_Hit = 0,
    Verb_Shot,
    Verb_Burned,
    Verb_Cut,
    Verb_Chainsawed
};

enum DoorAction
{
    DoorAction_None = 0,
    DoorAction_Open,
    DoorAction_Close
};

enum PendingItem
{
    PendingItem_None = 0,
    PendingItem_Pills,
    PendingItem_Adrenaline
};

#define ENTITY_TYPE_MASK        0x03
#define ENTITY_DAMAGE_HOOKED    (1 << 2)
#define ENTITY_OUTPUT_HOOKED    (1 << 3)
#define ENTITY_ANNOUNCED        (1 << 4)
#define ENTITY_USE_HOOKED       (1 << 5)

public Plugin myinfo =
{
    name = "l4d2_rbs_announce",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

char g_sFriendlyFireAction[Language_Count][MAX_TRANSLATION_LENGTH] =
{
    "friendly fire",
    "fogo amigo",
    "fuego amigo"
};

char g_sConnectingMessage[Language_Count][MAX_ANNOUNCEMENT_MESSAGE] =
{
    "%s{teamcolor}%N {default}%s (\x05%s\x01) is \x05connecting \x04:D\x01",
    "%s{teamcolor}%N {default}%s (\x05%s\x01) está se \x05conectando \x04:D\x01",
    "%s{teamcolor}%N {default}%s (\x05%s\x01) se está \x05conectando \x04:D\x01"
};

char g_sDisconnectedMessage[Language_Count][MAX_ANNOUNCEMENT_MESSAGE] =
{
    "%s{teamcolor}%N {default}%s (\x05%s\x01) has \x05disconnected \x04D:\x01",
    "%s{teamcolor}%N {default}%s (\x05%s\x01) se \x05desconectou \x04D:\x01",
    "%s{teamcolor}%N {default}%s (\x05%s\x01) se ha \x05desconectado \x04D:\x01"
};

char g_sAnnouncement[Announcement_Count][Language_Count][MAX_TRANSLATION_LENGTH] =
{
    { "\x05%s\x01 exploded a \x05propane tank\x01", "\x05%s\x01 explodiu um \x05tanque de propano\x01", "\x05%s\x01 hizo explotar un \x05tanque de propano\x01" },
    { "\x05%s\x01 exploded a \x05gas can\x01", "\x05%s\x01 explodiu um \x05galão de gasolina\x01", "\x05%s\x01 hizo explotar un \x05bidón de gasolina\x01" },
    { "\x05%s\x01 threw a \x05pipe bomb\x01", "\x05%s\x01 jogou uma \x05bomba caseira\x01", "\x05%s\x01 lanzó una \x05bomba casera\x01" },
    { "\x05%s\x01 threw a \x05bile jar\x01", "\x05%s\x01 jogou um \x05frasco de bile\x01", "\x05%s\x01 lanzó un \x05frasco de bilis\x01" },
    { "\x05%s\x01 threw a \x05Molotov\x01", "\x05%s\x01 jogou um \x05Molotov\x01", "\x05%s\x01 lanzó un \x05cóctel molotov\x01" },
    { "\x05%s\x01 biled the \x05Tank\x01", "\x05%s\x01 cobriu \x05Tank\x01 de bile", "\x05%s\x01 cubrió a \x05Tank\x01 de bilis" },
    { "\x05%s\x01 used a \x05medkit\x01 at %d health", "\x05%s\x01 usou um \x05kit médico\x01 com %d de vida", "\x05%s\x01 usó un \x05botiquín\x01 con %d de vida" },
    { "\x05%s\x01 healed \x05%s\x01", "\x05%s\x01 curou \x05%s\x01", "\x05%s\x01 curó a \x05%s\x01" },
    { "\x05%s\x01 healed \x05%s\x01 at %d health", "\x05%s\x01 curou \x05%s\x01 com %d de vida", "\x05%s\x01 curó a \x05%s\x01 con %d de vida" },
    { "\x05%s\x01 used \x05pills\x01 at %d health", "\x05%s\x01 usou \x05comprimidos\x01 com %d de vida", "\x05%s\x01 usó \x05píldoras\x01 con %d de vida" },
    { "\x05%s\x01 used \x05adrenaline\x01 at %d health", "\x05%s\x01 usou \x05adrenalina\x01 com %d de vida", "\x05%s\x01 usó \x05adrenalina\x01 con %d de vida" },
    { "\x05%s\x01 revived \x05%s\x01", "\x05%s\x01 reanimou \x05%s\x01", "\x05%s\x01 reanimó a \x05%s\x01" },
    { "\x05%s\x01 saved \x05%s\x01", "\x05%s\x01 salvou \x05%s\x01", "\x05%s\x01 salvó a \x05%s\x01" },
    { "\x05%s\x01 startled the \x05Witch\x01", "\x05%s\x01 assustou \x05Witch\x01", "\x05%s\x01 asustó a \x05Witch\x01" },
    { "\x05%s\x01 killed \x05%s\x01", "\x05%s\x01 matou \x05%s\x01", "\x05%s\x01 mató a \x05%s\x01" },
    { "\x05%s\x01 shot \x05%s\x01", "\x05%s\x01 atirou em \x05%s\x01", "\x05%s\x01 disparó a \x05%s\x01" },
    { "\x05%s\x01 burned \x05%s\x01", "\x05%s\x01 queimou \x05%s\x01", "\x05%s\x01 quemó a \x05%s\x01" },
    { "\x05%s\x01 hit \x05%s\x01", "\x05%s\x01 acertou \x05%s\x01", "\x05%s\x01 golpeó a \x05%s\x01" },
    { "\x05%s\x01 cut \x05%s\x01", "\x05%s\x01 cortou \x05%s\x01", "\x05%s\x01 cortó a \x05%s\x01" },
    { "\x05%s\x01 chainsawed \x05%s\x01", "\x05%s\x01 serrou \x05%s\x01 com uma motosserra", "\x05%s\x01 atacó a \x05%s\x01 con una motosierra" },
    { "\x05%s\x01 incapacitated \x05%s\x01", "\x05%s\x01 incapacitou \x05%s\x01", "\x05%s\x01 incapacitó a \x05%s\x01" },
    { "\x05%s\x01 killed \x05%s\x01", "\x05%s\x01 matou \x05%s\x01", "\x05%s\x01 mató a \x05%s\x01" },
    { "\x05%s\x01 pressed a \x05button\x01", "\x05%s\x01 apertou um \x05botão\x01", "\x05%s\x01 pulsó un \x05botón\x01" },
    { "\x05%s\x01 triggered the \x05car alarm\x01", "\x05%s\x01 acionou o \x05alarme do carro\x01", "\x05%s\x01 activó la \x05alarma del coche\x01" },
    { "\x05%s\x01 triggered the \x05Tank\x01", "\x05%s\x01 ativou \x05Tank\x01", "\x05%s\x01 activó a \x05Tank\x01" },
    { "\x05%s\x01 is spamming the \x05saferoom door\x01", "\x05%s\x01 está abusando da \x05porta da sala segura\x01", "\x05%s\x01 está abusando de la \x05puerta de la sala segura\x01" },
    { "\x05%s\x01 exploded a \x05Boomer\x01 on \x05%s\x01", "\x05%s\x01 explodiu um \x05Boomer\x01 em \x05%s\x01", "\x05%s\x01 hizo explotar un \x05Boomer\x01 sobre \x05%s\x01" },
    { "\x05%s\x01 exploded a \x05Boomer\x01 on \x05%d survivors\x01", "\x05%s\x01 explodiu um \x05Boomer\x01 em \x05%d sobreviventes\x01", "\x05%s\x01 hizo explotar un \x05Boomer\x01 sobre \x05%d supervivientes\x01" },
    { "\x05%s\x01 rescued \x05%s\x01", "\x05%s\x01 resgatou \x05%s\x01", "\x05%s\x01 rescató a \x05%s\x01" },
    { "\x05%s\x01 healed himself", "\x05%s\x01 se curou", "\x05%s\x01 se curó" },
    { "\x05%s\x01 took \x05pills\x01", "\x05%s\x01 tomou \x05comprimidos\x01", "\x05%s\x01 tomó \x05píldoras\x01" },
    { "\x05%s\x01 used \x05adrenaline\x01", "\x05%s\x01 usou \x05adrenalina\x01", "\x05%s\x01 usó \x05adrenalina\x01" },
    { "\x05%s\x01 gave \x05pills\x01 to \x05%s\x01", "\x05%s\x01 deu \x05comprimidos\x01 para \x05%s\x01", "\x05%s\x01 le dio \x05píldoras\x01 a \x05%s\x01" },
    { "\x05%s\x01 gave \x05adrenaline\x01 to \x05%s\x01", "\x05%s\x01 deu \x05adrenalina\x01 para \x05%s\x01", "\x05%s\x01 le dio \x05adrenalina\x01 a \x05%s\x01" }
};

int g_iModelGasCan;
int g_iModelPropane;

char g_iEntityFlags[MAX_ENTITY_SLOTS];
char g_iEntityAction[MAX_ENTITY_SLOTS];
int g_iEntityOwnerUserId[MAX_ENTITY_SLOTS];
float g_fEntityActionCreatedAt[MAX_ENTITY_SLOTS];
int g_iEntityLastUserId[MAX_ENTITY_SLOTS];
float g_fEntityTime[MAX_ENTITY_SLOTS];

float g_fAfkAt[MAXPLAYERS + 1];
int g_iAfkBotUserId[MAXPLAYERS + 1];
float g_fLastAnnouncement[MAXPLAYERS + 1][Announcement_Count];

int g_iHealSubjectUserId[MAXPLAYERS + 1];
int g_iHealStartHealth[MAXPLAYERS + 1];
float g_fHealStartedAt[MAXPLAYERS + 1];

int g_iLastButtons[MAXPLAYERS + 1];
float g_fScoreboardHeldAt[MAXPLAYERS + 1];
bool g_bScoreboardRosterShownForHold[MAXPLAYERS + 1];
bool g_bSaferoomExitSignaled;
bool g_bSaferoomRosterBroadcast;
float g_fLastUseCommandAt[MAXPLAYERS + 1];
int g_iPendingItemHealth[MAXPLAYERS + 1];
float g_fPendingItemAt[MAXPLAYERS + 1];
char g_iPendingItem[MAXPLAYERS + 1];

int g_iFriendlyFireCount[MAXPLAYERS + 1];
float g_fFriendlyFireLastPairHit[MAXPLAYERS + 1][MAXPLAYERS + 1];
float g_fFriendlyFireLastAnnounce[MAXPLAYERS + 1];

int g_iLastDamageOwnerUserId[MAXPLAYERS + 1];
float g_fLastDamageAt[MAXPLAYERS + 1];
float g_fLastDamageActionCreatedAt[MAXPLAYERS + 1];

char g_iLastDoorAction[MAXPLAYERS + 1];
char g_iDoorSpamCount[MAXPLAYERS + 1];
float g_fDoorSpamWindowStarted[MAXPLAYERS + 1];
float g_fDoorSpamLastAnnounce[MAXPLAYERS + 1];

int g_iLastProgressionUserId;
float g_fLastProgressionUseAt;
int g_iLastReliableEventUserId;
float g_fLastReliableEventAt;
float g_fLastReliableEventActionAt;
int g_iLastEventAnnouncedUserId;
float g_fLastEventAnnouncedAt;

float g_fRecentMolotovDetonationAt[MAXPLAYERS + 1];
float g_vRecentMolotovOrigin[MAXPLAYERS + 1][3];
float g_fRecentBileDetonationAt[MAXPLAYERS + 1];
float g_vRecentBileOrigin[MAXPLAYERS + 1][3];
char g_bTankBiled[MAXPLAYERS + 1];

char g_sAuditLogPath[PLATFORM_MAX_PATH];
StringMap g_mCampaignActionCounts;
bool g_bContinueCampaignOnNextMap;
bool g_bCampaignEnding;
char g_sClientLogName[MAXPLAYERS + 1][MAX_NAME_LENGTH];
char g_sClientLogSteamId[MAXPLAYERS + 1][64];
char g_sClientLogIp[MAXPLAYERS + 1][64];
int g_iClientLogUserId[MAXPLAYERS + 1];

float g_fRecentBoomedAt[MAXPLAYERS + 1];
int g_iRecentBoomerUserId[MAXPLAYERS + 1];

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errorMax)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errorMax, "This plugin only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    g_mCampaignActionCounts = new StringMap();
    BuildPath(Path_SM, g_sAuditLogPath, sizeof(g_sAuditLogPath), "logs/l4d2_rbs_announce.log");

    AddCommandListener(Command_LogChat, "say");
    AddCommandListener(Command_LogChat, "say_team");
    AddCommandListener(Command_LogCallVote, "callvote");

    // Stock L4D2 sound used as a notification whenever a human sends a
    // visible public or team-chat message.
    PrecacheSound(SOUND_CHAT_MESSAGE, true);

    HookEventEx("round_start", Event_RuntimeReset, EventHookMode_PostNoCopy);
    HookEventEx("round_end", Event_RuntimeReset, EventHookMode_PostNoCopy);
    HookEventEx("mission_lost", Event_RuntimeReset, EventHookMode_PostNoCopy);
    HookEventEx("map_transition", Event_MapTransition, EventHookMode_PostNoCopy);
    HookEventEx("finale_vehicle_leaving", Event_CampaignEnded, EventHookMode_PostNoCopy);
    HookEventEx("finale_win", Event_CampaignEnded, EventHookMode_PostNoCopy);

    HookEventEx("player_bot_replace", Event_PlayerBotReplace, EventHookMode_Post);
    HookEventEx("bot_player_replace", Event_BotPlayerReplace, EventHookMode_Post);
    HookEventEx("player_disconnect", Event_PlayerDisconnect, EventHookMode_Pre);

    HookEventEx("heal_begin", Event_HealBegin, EventHookMode_Post);
    HookEventEx("heal_success", Event_HealSuccess, EventHookMode_Post);
    HookEventEx("pills_used", Event_PillsUsed, EventHookMode_Post);
    HookEventEx("adrenaline_used", Event_AdrenalineUsed, EventHookMode_Post);
    HookEventEx("defibrillator_used", Event_DefibrillatorUsed, EventHookMode_Post);
    HookEventEx("revive_success", Event_ReviveSuccess, EventHookMode_Post);
    HookEventEx("award_earned", Event_AwardEarned, EventHookMode_Post);

    HookEventEx("witch_harasser_set", Event_WitchHarasserSet, EventHookMode_Post);
    HookEventEx("witch_killed", Event_WitchKilled, EventHookMode_Post);

    HookEventEx("player_incapacitated", Event_PlayerIncapacitated, EventHookMode_Post);
    HookEventEx("player_death", Event_PlayerDeath, EventHookMode_Post);

    HookEventEx("create_panic_event", Event_CreatePanicEvent, EventHookMode_Post);
    HookEventEx("success_checkpoint_button_used", Event_CheckpointButtonUsed, EventHookMode_Post);
    HookEventEx("triggered_car_alarm", Event_CarAlarm, EventHookMode_Post);
    HookEventEx("tank_spawn", Event_TankSpawn, EventHookMode_Post);
    HookEventEx("player_use", Event_PlayerUse, EventHookMode_Post);

    HookEventEx("player_left_start_area", Event_PlayerLeftStartArea, EventHookMode_PostNoCopy);
    HookEventEx("door_open", Event_DoorOpen, EventHookMode_Post);
    HookEventEx("door_close", Event_DoorClose, EventHookMode_Post);

    HookEventEx("boomer_exploded", Event_BoomerExploded, EventHookMode_Post);
    HookEventEx("player_now_it", Event_PlayerNowIt, EventHookMode_Post);

    HookEventEx("survivor_rescued", Event_SurvivorRescued, EventHookMode_Post);

    HookEventEx("break_prop", Event_BreakProp, EventHookMode_Post);
    HookEventEx("break_breakable", Event_BreakProp, EventHookMode_Post);

    HookEntityOutput("func_button", "OnPressed", Output_ProgressionActivated);
    HookEntityOutput("func_button_timed", "OnPressed", Output_ProgressionActivated);
    HookEntityOutput("func_button_timed", "OnTimeUp", Output_ProgressionActivated);
    HookEntityOutput("func_rot_button", "OnPressed", Output_ProgressionActivated);
    HookEntityOutput("momentary_rot_button", "OnFullyOpen", Output_ProgressionActivated);
    HookEntityOutput("point_prop_use_target", "OnUseFinished", Output_ProgressionActivated);

    ResetRuntimeState(false);
    WriteAuditLog("PLUGIN", "l4d2_rbs_announce version %s loaded.", PLUGIN_VERSION);

    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client))
        {
            CacheClientConnectionInfo(client);
            OnClientPutInServer(client);
        }
    }

    // A late plugin reload does not replay player_bot_replace for players who
    // were already idle. Rebuild that state from the survivor bots on the next
    // frame so action attribution remains available while they are idle.
    RequestFrame(Frame_RebuildExistingAfkState);

    int maxEntities = GetMaxEntities();
    for (int entity = MaxClients + 1; entity < maxEntities && entity < MAX_ENTITY_SLOTS; entity++)
    {
        if (IsValidEntity(entity))
        {
            InspectEntity(entity);
        }
    }
}

public void OnPluginEnd()
{
    delete g_mCampaignActionCounts;
}

public void OnMapStart()
{
    g_iModelGasCan = PrecacheModel(MODEL_GASCAN, true);
    g_iModelPropane = PrecacheModel(MODEL_PROPANE_TANK, true);
    PrecacheSound(SOUND_CHAT_MESSAGE, true);

    bool continuingCampaign = g_bContinueCampaignOnNextMap && !g_bCampaignEnding;
    if (!continuingCampaign)
    {
        ResetCampaignActionCounters();
    }

    g_bContinueCampaignOnNextMap = false;
    g_bCampaignEnding = false;

    ResetRuntimeState(false);
    RequestFrame(Frame_RebuildExistingAfkState);
}

public void OnMapEnd()
{
    ResetRuntimeState(false);
}

public void OnClientPutInServer(int client)
{
    // Bot slots can reuse a slot that previously belonged to a human. Clear
    // any cached human identity immediately so it can never be used by a
    // later bot disconnect.
    if (IsFakeClient(client))
    {
        ClearClientConnectionInfo(client);
    }

    SDKHook(client, SDKHook_OnTakeDamage, OnPlayerTakeDamage);
    ResetClientState(client);
}

public void OnClientPostAdminCheck(int client)
{
    if (client < 1 || client > MaxClients || !IsClientConnected(client) || IsFakeClient(client))
    {
        return;
    }

    CacheClientConnectionInfo(client);

    // Give pdata five seconds to finish its connect-time membership, GeoIP
    // and player-history work before announce reads those natives.
    CreateTimer(
        CONNECTION_ANNOUNCEMENT_DELAY,
        Timer_DelayedConnectionAnnouncement,
        GetClientUserId(client),
        TIMER_FLAG_NO_MAPCHANGE);
}

public void OnClientDisconnect(int client)
{
    ClearClientConnectionInfo(client);
    ResetClientState(client);
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (!IsTrackableEntity(entity))
    {
        return;
    }

    if (StrEqual(classname, "weapon_gascan", false))
    {
        SetExplodableType(entity, Explodable_GasCan);
        HookExplodableEntity(entity);
        return;
    }

    if (StrEqual(classname, "inferno", false)
        || StrEqual(classname, "entityflame", false)
        || StrEqual(classname, "env_explosion", false))
    {
        RequestFrame(Frame_CaptureCreatedEntityOwner, EntIndexToEntRef(entity));
    }

    if (IsPotentialPhysicsExplodableClass(classname))
    {
        SDKHook(entity, SDKHook_SpawnPost, OnPhysicsEntitySpawned);
    }

    if (GetProgressionClassType(classname) != 0)
    {
        HookEntityUse(entity);
    }
}

public void OnEntityDestroyed(int entity)
{
    if (entity <= MaxClients || entity >= MAX_ENTITY_SLOTS)
    {
        return;
    }

    ResetEntityState(entity, false);
}

void ResetRuntimeState(bool preserveHooks)
{
    g_bSaferoomExitSignaled = false;
    g_bSaferoomRosterBroadcast = false;

    g_iLastProgressionUserId = 0;
    g_fLastProgressionUseAt = 0.0;
    g_iLastReliableEventUserId = 0;
    g_fLastReliableEventAt = 0.0;
    g_fLastReliableEventActionAt = 0.0;
    g_iLastEventAnnouncedUserId = 0;
    g_fLastEventAnnouncedAt = 0.0;

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientState(client);
    }

    for (int entity = MaxClients + 1; entity < MAX_ENTITY_SLOTS; entity++)
    {
        ResetEntityState(entity, preserveHooks);
    }
}

void ResetClientState(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_fAfkAt[client] = 0.0;
    g_iAfkBotUserId[client] = 0;

    g_iHealSubjectUserId[client] = 0;
    g_iHealStartHealth[client] = 0;
    g_fHealStartedAt[client] = 0.0;

    g_iLastButtons[client] = 0;
    g_fScoreboardHeldAt[client] = -1.0;
    g_bScoreboardRosterShownForHold[client] = false;
    g_fLastUseCommandAt[client] = 0.0;
    g_iPendingItemHealth[client] = 0;
    g_fPendingItemAt[client] = 0.0;
    g_iPendingItem[client] = view_as<char>(PendingItem_None);

    g_iFriendlyFireCount[client] = 0;
    g_fFriendlyFireLastAnnounce[client] = 0.0;

    g_iLastDamageOwnerUserId[client] = 0;
    g_fLastDamageAt[client] = 0.0;
    g_fLastDamageActionCreatedAt[client] = 0.0;

    g_iLastDoorAction[client] = view_as<char>(DoorAction_None);
    g_iDoorSpamCount[client] = 0;
    g_fDoorSpamWindowStarted[client] = 0.0;
    g_fDoorSpamLastAnnounce[client] = 0.0;

    g_fRecentMolotovDetonationAt[client] = 0.0;
    g_fRecentBileDetonationAt[client] = 0.0;
    g_bTankBiled[client] = 0;

    g_fRecentBoomedAt[client] = 0.0;
    g_iRecentBoomerUserId[client] = 0;

    for (int target = 1; target <= MaxClients; target++)
    {
        g_fFriendlyFireLastPairHit[client][target] = 0.0;
        g_fFriendlyFireLastPairHit[target][client] = 0.0;
    }

    for (int message = 0; message < view_as<int>(Announcement_Count); message++)
    {
        g_fLastAnnouncement[client][message] = 0.0;
    }
}

public void Event_RuntimeReset(Event event, const char[] name, bool dontBroadcast)
{
    ResetRuntimeState(true);

    if (StrEqual(name, "round_start", false))
    {
        RequestFrame(Frame_ReinspectEntities);
        RequestFrame(Frame_RebuildExistingAfkState);
    }
}

public void Event_MapTransition(Event event, const char[] name, bool dontBroadcast)
{
    if (!g_bCampaignEnding)
    {
        g_bContinueCampaignOnNextMap = true;
    }

    ResetRuntimeState(true);
}

public void Event_CampaignEnded(Event event, const char[] name, bool dontBroadcast)
{
    g_bCampaignEnding = true;
    g_bContinueCampaignOnNextMap = false;
    ResetRuntimeState(true);
}


public void Frame_ReinspectEntities(any data)
{
    int maxEntities = GetMaxEntities();
    for (int entity = MaxClients + 1; entity < maxEntities && entity < MAX_ENTITY_SLOTS; entity++)
    {
        if (IsValidEntity(entity))
        {
            InspectEntity(entity);
        }
    }
}

AnnouncementLanguage GetAnnouncementLanguage(int client)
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

void GetClientLanguageCode(int client, char[] buffer, int maxlen)
{
    int language = GetClientLanguage(client);

    // Preserve the exact language code registered in SourceMod's
    // languages.cfg. No normalization, translation, or case conversion.
    char languageName[64];
    GetLanguageInfo(
        language,
        buffer,
        maxlen,
        languageName,
        sizeof(languageName));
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

void GetPdataGeoName(int client, int field, char[] buffer, int maxlen)
{
    if (maxlen <= 0)
    {
        return;
    }

    buffer[0] = '\0';

    switch (field)
    {
        case 0:
        {
            RBSPData_GetCity(client, buffer, maxlen);
        }
        case 1:
        {
            RBSPData_GetRegion(client, buffer, maxlen);
        }
        case 2:
        {
            RBSPData_GetCountry(client, buffer, maxlen);
        }
        case 3:
        {
            RBSPData_GetRegionCode(client, buffer, maxlen);
        }
    }
}

void GetAveragePingText(int client, char[] buffer, int maxlen)
{
    int ping = RBSPData_GetAveragePing(client);
    if (ping == RBS_PDATA_PING_UNAVAILABLE || ping < 0)
    {
        ping = 0;
    }

    FormatEx(buffer, maxlen, "%dms", ping);
}

void WriteConnectionStatusLog(int client, bool connecting)
{
    char identity[256];
    char pingText[16];
    char languageCode[16];
    char city[64];
    char region[64];
    char country[64];

    GetClientLogIdentity(client, identity, sizeof(identity), true, true);
    GetAveragePingText(client, pingText, sizeof(pingText));
    GetClientLanguageCode(client, languageCode, sizeof(languageCode));
    GetPdataGeoName(client, 0, city, sizeof(city));
    GetPdataGeoName(client, 1, region, sizeof(region));
    GetPdataGeoName(client, 2, country, sizeof(country));

    if (connecting)
    {
        WriteAuditLog(
            "CONNECT",
            "%s connected. average_ping=%s language=%s city=\"%s\" region=\"%s\" country=\"%s\".",
            identity,
            pingText,
            languageCode,
            city,
            region,
            country);
    }
    else
    {
        WriteAuditLog(
            "DISCONNECT",
            "%s disconnected. average_ping=%s language=%s city=\"%s\" region=\"%s\" country=\"%s\".",
            identity,
            pingText,
            languageCode,
            city,
            region,
            country);
    }
}

void PrintConnectionStatus(int client, bool connecting, bool excludeClient = false)
{
    if (client < 1
        || client > MaxClients
        || !IsClientConnected(client)
        || IsFakeClient(client))
    {
        return;
    }

    char rankText[16];
    char pingText[16];
    char languageCode[16];

    GetAveragePingText(client, pingText, sizeof(pingText));
    GetClientLanguageCode(client, languageCode, sizeof(languageCode));

    if (RBSPData_IsMember(client))
    {
        FormatMemberRankText(
            RBSPData_GetRank(client),
            rankText,
            sizeof(rankText));
    }
    else
    {
        rankText[0] = '\0';
    }

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsHumanClient(recipient)
            || (excludeClient && recipient == client))
        {
            continue;
        }

        AnnouncementLanguage language = GetAnnouncementLanguage(recipient);

        if (connecting)
        {
            CPrintToChatEx(
                recipient,
                client,
                g_sConnectingMessage[language],
                rankText,
                client,
                pingText,
                languageCode);
        }
        else
        {
            CPrintToChatEx(
                recipient,
                client,
                g_sDisconnectedMessage[language],
                rankText,
                client,
                pingText,
                languageCode);
        }
    }
}

void AnnounceClientConnected(int client)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    CacheClientConnectionInfo(client);
    WriteConnectionStatusLog(client, true);
    PrintConnectionStatus(client, true);

    char playerName[MAX_NAME_LENGTH];
    GetClientName(client, playerName, sizeof(playerName));
    SanitizeLogText(playerName, sizeof(playerName));

    WriteAuditLog(
        "ANNOUNCEMENT",
        "[Connecting] %s",
        playerName);
}

public Action Timer_DelayedConnectionAnnouncement(Handle timer, any userId)
{
    int client = GetClientOfUserId(userId);
    if (client > 0)
    {
        AnnounceClientConnected(client);
    }

    return Plugin_Stop;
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

void ShowPlayersInGame(int recipient)
{
    if (!IsHumanClient(recipient))
    {
        return;
    }

    // Use the known maximum-safe visible chat width as a fixed delimiter.
    // This avoids proportional-font estimates and keeps every roster framed
    // by the same 78-character line without wrapping the separator itself.
    char separator[MAX_ANNOUNCEMENT_MESSAGE];
    BuildDashSeparator(
        PLAYER_LIST_SEPARATOR_LENGTH,
        separator,
        sizeof(separator));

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
            pointsText);
    }

    CPrintToChat(recipient, "\x05%s\x01", separator);
}


void TryBroadcastSaferoomRoster(int client, int buttons, float vel[3])
{
    if (g_bSaferoomRosterBroadcast
        || !g_bSaferoomExitSignaled
        || !IsActiveHumanSurvivor(client)
        || !DidClientStartMoving(buttons, vel)
        || IsClientInsideSafeArea(client))
    {
        return;
    }

    g_bSaferoomRosterBroadcast = true;
    BroadcastSaferoomMembershipRoster();

    char identity[256];
    GetClientLogIdentity(client, identity, sizeof(identity));
    WriteAuditLog(
        "SAFEROOM_ROSTER",
        "%s triggered the saferoom-exit membership roster.",
        identity);
}

void BroadcastSaferoomMembershipRoster()
{
    int players[MAXPLAYERS + 1];
    bool members[MAXPLAYERS + 1];
    int ranks[MAXPLAYERS + 1];
    int playerCount = 0;
    int memberCount = 0;
    int nonMemberCount = 0;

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

        if (members[playerCount])
        {
            memberCount++;
        }
        else
        {
            nonMemberCount++;
        }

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

    char separator[MAX_ANNOUNCEMENT_MESSAGE];
    BuildDashSeparator(
        PLAYER_LIST_SEPARATOR_LENGTH,
        separator,
        sizeof(separator));

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsHumanClient(recipient))
        {
            continue;
        }

        AnnouncementLanguage language = GetAnnouncementLanguage(recipient);

        if (memberCount > 0)
        {
            CPrintToChat(
                recipient,
                "%s",
                g_sSaferoomRosterThanks[language]);
        }

        CPrintToChat(recipient, "\x05%s\x01", separator);

        int firstNonMember = 0;
        int listedNonMembers = 0;
        char nonMemberLine[1024];
        FormatEx(
            nonMemberLine,
            sizeof(nonMemberLine),
            "\x01%s ",
            g_sSaferoomRosterNonMembersLabel[language]);

        for (int index = 0; index < playerCount; index++)
        {
            int player = players[index];

            if (members[index])
            {
                int points = RBSPData_GetPoints(player);

                if (ranks[index] != RBS_PDATA_RANK_UNAVAILABLE)
                {
                    CPrintToChatEx(
                        recipient,
                        player,
                        "\x04#%d\x01 {teamcolor}%N {default}(\x05%dpts\x01)",
                        ranks[index],
                        player,
                        points);
                }
                else
                {
                    CPrintToChatEx(
                        recipient,
                        player,
                        "{teamcolor}%N {default}(\x05%dpts\x01)",
                        player,
                        points);
                }

                continue;
            }

            if (firstNonMember == 0)
            {
                firstNonMember = player;
            }

            char safeName[MAX_NAME_LENGTH];
            GetSafeRosterName(player, safeName, sizeof(safeName));

            char namePart[MAX_NAME_LENGTH + 32];
            FormatEx(
                namePart,
                sizeof(namePart),
                "%s{teamcolor}%s{default}",
                listedNonMembers > 0 ? " " : "",
                safeName);
            StrCat(nonMemberLine, sizeof(nonMemberLine), namePart);
            listedNonMembers++;
        }

        if (firstNonMember > 0)
        {
            CPrintToChatEx(recipient, firstNonMember, "%s", nonMemberLine);
        }

        CPrintToChat(recipient, "\x05%s\x01", separator);

        if (nonMemberCount > 0)
        {
            CPrintToChat(
                recipient,
                "%s",
                g_sSaferoomRosterBenefits[language]);
        }
    }

    WriteAuditLog(
        "SAFEROOM_ROSTER",
        "Broadcast membership roster: players=%d members=%d non_members=%d.",
        playerCount,
        memberCount,
        nonMemberCount);
}

bool IsClientInsideSafeArea(int client)
{
    if (!HasEntProp(client, Prop_Send, "m_isInCheckpoint"))
    {
        return false;
    }

    return GetEntProp(client, Prop_Send, "m_isInCheckpoint") != 0;
}

bool DidClientStartMoving(int buttons, float vel[3])
{
    if ((buttons & (
        IN_FORWARD
        | IN_BACK
        | IN_MOVELEFT
        | IN_MOVERIGHT
        | IN_JUMP
        | IN_DUCK
        | IN_ATTACK
        | IN_ATTACK2
    )) != 0)
    {
        return true;
    }

    return vel[0] != 0.0 || vel[1] != 0.0;
}

void GetSafeRosterName(int client, char[] buffer, int maxlen)
{
    GetClientName(client, buffer, maxlen);

    int writeAt = 0;
    for (int readAt = 0; buffer[readAt] != '\0'; readAt++)
    {
        int character = buffer[readAt];
        if (character >= 1 && character <= 16)
        {
            continue;
        }

        buffer[writeAt++] = buffer[readAt];
    }
    buffer[writeAt] = '\0';

    ReplaceString(buffer, maxlen, "{", "(");
    ReplaceString(buffer, maxlen, "}", ")");
    ReplaceString(buffer, maxlen, "\r", " ");
    ReplaceString(buffer, maxlen, "\n", " ");
}

void UpdateScoreboardRosterHold(int client, bool holdingScoreboard, bool wasHoldingScoreboard)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    if (!holdingScoreboard)
    {
        g_fScoreboardHeldAt[client] = -1.0;
        g_bScoreboardRosterShownForHold[client] = false;
        return;
    }

    float now = GetGameTime();
    if (!wasHoldingScoreboard)
    {
        g_fScoreboardHeldAt[client] = now;
        g_bScoreboardRosterShownForHold[client] = false;
        return;
    }

    if (g_bScoreboardRosterShownForHold[client]
        || g_fScoreboardHeldAt[client] < 0.0
        || now - g_fScoreboardHeldAt[client] < PLAYER_LIST_SCOREBOARD_HOLD_TIME)
    {
        return;
    }

    g_bScoreboardRosterShownForHold[client] = true;
    PlayChatMessageSoundToClient(client);
    ShowPlayersInGame(client);
}

bool CanAnnounce(int actor, AnnouncementId announcement, float cooldown = DEFAULT_ANNOUNCE_COOLDOWN)
{
    if (!IsHumanClient(actor))
    {
        return false;
    }

    float now = GetGameTime();
    if (g_fLastAnnouncement[actor][announcement] > 0.0
        && now - g_fLastAnnouncement[actor][announcement] < cooldown)
    {
        return false;
    }

    g_fLastAnnouncement[actor][announcement] = now;
    return true;
}

void ResetCampaignActionCounters()
{
    if (g_mCampaignActionCounts != null)
    {
        g_mCampaignActionCounts.Clear();
    }
}

void GetCampaignCounterIdentity(int client, char[] buffer, int maxlen)
{
    if (client >= 1 && client <= MaxClients && IsClientConnected(client) && !IsFakeClient(client))
    {
        if (GetClientAuthId(client, AuthId_Steam2, buffer, maxlen, false)
            && buffer[0] != '\0'
            && !StrEqual(buffer, "STEAM_ID_PENDING", false))
        {
            return;
        }
    }

    int userid = 0;
    if (client >= 1 && client <= MaxClients && IsClientConnected(client))
    {
        userid = GetClientUserId(client);
    }

    FormatEx(buffer, maxlen, "userid:%d", userid);
}

int IncrementCampaignActionCount(int actor, AnnouncementId announcement, const char[] extra)
{
    if (g_mCampaignActionCounts == null)
    {
        g_mCampaignActionCounts = new StringMap();
    }

    char identity[64];
    char key[160];
    GetCampaignCounterIdentity(actor, identity, sizeof(identity));

    if (announcement == Announce_InfectedKilled && extra[0] != '\0')
    {
        FormatEx(key, sizeof(key), "%s|%d|%s", identity, view_as<int>(announcement), extra);
    }
    else
    {
        FormatEx(key, sizeof(key), "%s|%d", identity, view_as<int>(announcement));
    }

    int count = 0;
    g_mCampaignActionCounts.GetValue(key, count);
    count++;
    g_mCampaignActionCounts.SetValue(key, count);
    return count;
}

void AppendCampaignActionCount(char[] message, int maxlen, int count)
{
    char baseMessage[MAX_ANNOUNCEMENT_MESSAGE];
    strcopy(baseMessage, sizeof(baseMessage), message);

    FormatEx(message, maxlen, "%s \x04%dx\x01", baseMessage, count);
}

void FormatAnnouncementMessage(
    AnnouncementId announcement,
    AnnouncementLanguage language,
    const char[] actorName,
    const char[] targetName,
    int value,
    const char[] extra,
    char[] message,
    int maxlen)
{
    switch (announcement)
    {
        case Announce_MedkitSelf, Announce_PillsUsed, Announce_AdrenalineUsed:
        {
            FormatEx(message, maxlen, g_sAnnouncement[announcement][language], actorName, value);
        }
        case Announce_MedkitOtherHighHealth:
        {
            FormatEx(message, maxlen, g_sAnnouncement[announcement][language], actorName, targetName, value);
        }
        case Announce_MedkitOther,
             Announce_SurvivorRevived,
             Announce_SurvivorSaved,
             Announce_FFShot,
             Announce_FFBurned,
             Announce_FFHit,
             Announce_FFCut,
             Announce_FFChainsawed,
             Announce_SurvivorIncapacitated,
             Announce_SurvivorKilled,
             Announce_BoomerOne,
             Announce_SurvivorRescued,
             Announce_PillsGiven,
             Announce_AdrenalineGiven:
        {
            FormatEx(message, maxlen, g_sAnnouncement[announcement][language], actorName, targetName);
        }
        case Announce_BoomerMany:
        {
            FormatEx(message, maxlen, g_sAnnouncement[announcement][language], actorName, value);
        }
        case Announce_InfectedKilled:
        {
            FormatEx(message, maxlen, g_sAnnouncement[announcement][language], actorName, extra);
        }
        default:
        {
            FormatEx(message, maxlen, g_sAnnouncement[announcement][language], actorName);
        }
    }
}

void BroadcastAnnouncement(
    AnnouncementId announcement,
    int actor,
    int target = 0,
    int value = 0,
    const char[] extra = "",
    float cooldown = DEFAULT_ANNOUNCE_COOLDOWN)
{
    if (!CanAnnounce(actor, announcement, cooldown))
    {
        return;
    }

    int campaignCount = IncrementCampaignActionCount(actor, announcement, extra);

    char actorName[MAX_NAME_LENGTH];
    char targetName[MAX_NAME_LENGTH];
    GetClientName(actor, actorName, sizeof(actorName));

    if (target >= 1 && target <= MaxClients && IsClientInGame(target))
    {
        GetClientName(target, targetName, sizeof(targetName));
    }
    else
    {
        targetName[0] = '\0';
    }

    char message[MAX_ANNOUNCEMENT_MESSAGE];
    FormatAnnouncementMessage(
        announcement,
        Language_English,
        actorName,
        targetName,
        value,
        extra,
        message,
        sizeof(message));
    AppendCampaignActionCount(message, sizeof(message), campaignCount);
    StripChatControlCodes(message);
    WriteAuditLog("ANNOUNCEMENT", "%s", message);

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsHumanClient(recipient))
        {
            continue;
        }

        // Achievement-style chat formatting:
        // actor name = team color, action words = default color,
        // target/item and the per-campaign counter = green.
        // The localized templates already color their target/item green.
        FormatAnnouncementMessage(
            announcement,
            GetAnnouncementLanguage(recipient),
            "",
            targetName,
            value,
            extra,
            message,
            sizeof(message));
        RemoveLeadingActorFormatting(message);
        AppendCampaignActionCount(message, sizeof(message), campaignCount);

        CPrintToChatEx(
            recipient,
            actor,
            "{teamcolor}%N {default}%s",
            actor,
            message
        );
    }
}

void RemoveLeadingActorFormatting(char[] text)
{
    int readAt = 0;

    // Formatting an announcement with an empty actor leaves the template's
    // leading actor color/reset bytes and a space. Remove only that prefix so
    // the action stays default-colored and the target/item color is preserved.
    while (text[readAt] != '\0')
    {
        int character = text[readAt];
        if (character == ' ' || (character >= 1 && character <= 16))
        {
            readAt++;
            continue;
        }

        break;
    }

    if (readAt == 0)
    {
        return;
    }

    int writeAt = 0;
    while (text[readAt] != '\0')
    {
        text[writeAt++] = text[readAt++];
    }

    text[writeAt] = '\0';
}

void StripChatControlCodes(char[] text)
{
    int writeAt = 0;

    for (int readAt = 0; text[readAt] != '\0'; readAt++)
    {
        int character = text[readAt];
        if (character >= 1 && character <= 16)
        {
            continue;
        }

        text[writeAt++] = text[readAt];
    }

    text[writeAt] = '\0';
}

void SanitizeLogText(char[] text, int maxlen)
{
    ReplaceString(text, maxlen, "\r", " ");
    ReplaceString(text, maxlen, "\n", " ");
}

void WriteAuditLog(const char[] category, const char[] format, any ...)
{
    if (g_sAuditLogPath[0] == '\0')
    {
        return;
    }

    char message[MAX_AUDIT_LOG_MESSAGE];
    VFormat(message, sizeof(message), format, 3);
    SanitizeLogText(message, sizeof(message));
    LogToFileEx(g_sAuditLogPath, "[%s] %s", category, message);
}

void CacheClientConnectionInfo(int client)
{
    if (client < 1 || client > MaxClients || !IsClientConnected(client) || IsFakeClient(client))
    {
        return;
    }

    char steamId[64];
    char ip[64];

    GetClientName(client, g_sClientLogName[client], sizeof(g_sClientLogName[]));
    SanitizeLogText(g_sClientLogName[client], sizeof(g_sClientLogName[]));

    if (GetClientAuthId(client, AuthId_Steam2, steamId, sizeof(steamId), false))
    {
        strcopy(g_sClientLogSteamId[client], sizeof(g_sClientLogSteamId[]), steamId);
    }
    else if (g_sClientLogSteamId[client][0] == '\0')
    {
        strcopy(g_sClientLogSteamId[client], sizeof(g_sClientLogSteamId[]), "STEAM_ID_PENDING");
    }

    if (GetClientIP(client, ip, sizeof(ip), true))
    {
        strcopy(g_sClientLogIp[client], sizeof(g_sClientLogIp[]), ip);
    }
    else if (g_sClientLogIp[client][0] == '\0')
    {
        strcopy(g_sClientLogIp[client], sizeof(g_sClientLogIp[]), "IP_UNAVAILABLE");
    }

    g_iClientLogUserId[client] = GetClientUserId(client);
}

void ClearClientConnectionInfo(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_sClientLogName[client][0] = '\0';
    g_sClientLogSteamId[client][0] = '\0';
    g_sClientLogIp[client][0] = '\0';
    g_iClientLogUserId[client] = 0;
}

void GetClientLogIdentity(
    int client,
    char[] buffer,
    int maxlen,
    bool includeSteamId = false,
    bool includeIp = false)
{
    if (client < 1 || client > MaxClients)
    {
        strcopy(buffer, maxlen, "<unknown client>");
        return;
    }

    if (IsClientConnected(client) && IsFakeClient(client))
    {
        char botName[MAX_NAME_LENGTH];
        GetClientName(client, botName, sizeof(botName));
        SanitizeLogText(botName, sizeof(botName));
        FormatEx(buffer, maxlen, "\"%s\" <BOT> (userid:%d)", botName, GetClientUserId(client));
        return;
    }

    if (IsClientConnected(client))
    {
        CacheClientConnectionInfo(client);
    }

    if (g_sClientLogName[client][0] == '\0')
    {
        strcopy(buffer, maxlen, "<unknown client>");
        return;
    }

    if (includeIp)
    {
        FormatEx(
            buffer,
            maxlen,
            "\"%s\" <%s> (userid:%d, ip:%s)",
            g_sClientLogName[client],
            g_sClientLogSteamId[client],
            g_iClientLogUserId[client],
            g_sClientLogIp[client]);
    }
    else if (includeSteamId)
    {
        FormatEx(
            buffer,
            maxlen,
            "\"%s\" <%s> (userid:%d)",
            g_sClientLogName[client],
            g_sClientLogSteamId[client],
            g_iClientLogUserId[client]);
    }
    else
    {
        FormatEx(
            buffer,
            maxlen,
            "\"%s\" (userid:%d)",
            g_sClientLogName[client],
            g_iClientLogUserId[client]);
    }
}

public Action Command_LogChat(int client, const char[] command, int argc)
{
    if (!IsHumanClient(client) || argc < 1)
    {
        return Plugin_Continue;
    }

    char text[256];
    GetCmdArgString(text, sizeof(text));
    StripQuotes(text);
    TrimString(text);
    SanitizeLogText(text, sizeof(text));

    if (text[0] == '\0')
    {
        return Plugin_Continue;
    }

    // Slash-prefixed SourceMod chat triggers are silent commands rather than
    // visible chat messages, so they should not produce a chat notification.
    if (text[0] != '/')
    {
        PlayChatMessageSound();
    }

    char identity[256];
    char channel[16];
    GetClientLogIdentity(client, identity, sizeof(identity));
    if (StrEqual(command, "say_team", false))
    {
        strcopy(channel, sizeof(channel), "say_team");
    }
    else
    {
        strcopy(channel, sizeof(channel), "say");
    }
    WriteAuditLog("CHAT", "%s %s: %s", identity, channel, text);
    return Plugin_Continue;
}

void PlayChatMessageSound()
{
    for (int target = 1; target <= MaxClients; target++)
    {
        PlayChatMessageSoundToClient(target);
    }
}

void PlayChatMessageSoundToClient(int client)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    EmitSoundToClient(
        client,
        SOUND_CHAT_MESSAGE,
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

public Action Command_LogCallVote(int client, const char[] command, int argc)
{
    if (!IsHumanClient(client))
    {
        return Plugin_Continue;
    }

    char issue[64];
    char voteArgument[160];
    issue[0] = '\0';
    voteArgument[0] = '\0';

    if (argc >= 1)
    {
        GetCmdArg(1, issue, sizeof(issue));
        StripQuotes(issue);
        TrimString(issue);
    }

    if (argc >= 2)
    {
        GetCmdArg(2, voteArgument, sizeof(voteArgument));
        StripQuotes(voteArgument);
        TrimString(voteArgument);
    }

    if (issue[0] == '\0')
    {
        strcopy(issue, sizeof(issue), "<missing>");
    }

    if (voteArgument[0] == '\0')
    {
        strcopy(voteArgument, sizeof(voteArgument), "<none>");
    }

    char identity[256];
    GetClientLogIdentity(client, identity, sizeof(identity), true);
    WriteAuditLog(
        "VOTE_ATTEMPT",
        "%s tried to start vote issue=\"%s\" argument=\"%s\".",
        identity,
        issue,
        voteArgument);
    return Plugin_Continue;
}

bool IsHumanClient(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

bool IsSurvivorClient(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == TEAM_SURVIVOR;
}

bool IsHumanSurvivor(int client)
{
    return IsSurvivorClient(client) && !IsFakeClient(client);
}

bool IsActiveHumanSurvivor(int client)
{
    return IsHumanSurvivor(client)
        && IsPlayerAlive(client)
        && g_fAfkAt[client] <= 0.0;
}

bool IsInfectedClient(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == TEAM_INFECTED;
}

bool IsTankClient(int client)
{
    return IsInfectedClient(client)
        && HasEntProp(client, Prop_Send, "m_zombieClass")
        && GetEntProp(client, Prop_Send, "m_zombieClass") == ZCLASS_TANK;
}

bool IsTrackableEntity(int entity)
{
    return entity > MaxClients && entity < MAX_ENTITY_SLOTS;
}

void ResetEntityState(int entity, bool preserveHooks)
{
    if (preserveHooks)
    {
        g_iEntityFlags[entity] = view_as<char>(
            g_iEntityFlags[entity]
            & (ENTITY_TYPE_MASK | ENTITY_DAMAGE_HOOKED | ENTITY_OUTPUT_HOOKED | ENTITY_USE_HOOKED)
        );
    }
    else
    {
        g_iEntityFlags[entity] = '\0';
    }

    g_iEntityAction[entity] = view_as<char>(Action_None);
    g_iEntityOwnerUserId[entity] = 0;
    g_fEntityActionCreatedAt[entity] = 0.0;
    g_iEntityLastUserId[entity] = 0;
    g_fEntityTime[entity] = 0.0;
}

ExplodableType GetExplodableType(int entity)
{
    return view_as<ExplodableType>(g_iEntityFlags[entity] & ENTITY_TYPE_MASK);
}

void SetExplodableType(int entity, ExplodableType type)
{
    g_iEntityFlags[entity] = view_as<char>((g_iEntityFlags[entity] & ~ENTITY_TYPE_MASK) | view_as<int>(type));
}

bool HasEntityFlag(int entity, int flag)
{
    return (g_iEntityFlags[entity] & flag) != 0;
}

void SetEntityFlag(int entity, int flag)
{
    g_iEntityFlags[entity] = view_as<char>(g_iEntityFlags[entity] | flag);
}

ActionKind GetEntityAction(int entity)
{
    return view_as<ActionKind>(g_iEntityAction[entity]);
}

void SetEntityAction(int entity, ActionKind action)
{
    g_iEntityAction[entity] = view_as<char>(action);
}

bool IsPotentialPhysicsExplodableClass(const char[] classname)
{
    static const char classes[][] =
    {
        "prop_physics",
        "prop_physics_multiplayer",
        "physics_prop",
        "prop_fuel_barrel"
    };

    for (int i = 0; i < sizeof(classes); i++)
    {
        if (StrEqual(classname, classes[i], false))
        {
            return true;
        }
    }

    return false;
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
            return i < 6 ? 2 : 1;
        }
    }

    return 0;
}

void InspectEntity(int entity)
{
    if (!IsTrackableEntity(entity) || !IsValidEntity(entity))
    {
        return;
    }

    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));

    if (StrEqual(classname, "weapon_gascan", false))
    {
        SetExplodableType(entity, Explodable_GasCan);
        HookExplodableEntity(entity);
    }
    else if (IsPotentialPhysicsExplodableClass(classname))
    {
        InspectPhysicsExplodable(entity);
    }

    if (StrEqual(classname, "inferno", false)
        || StrEqual(classname, "entityflame", false)
        || StrEqual(classname, "env_explosion", false))
    {
        RequestFrame(Frame_CaptureCreatedEntityOwner, EntIndexToEntRef(entity));
    }

    if (GetProgressionClassType(classname) != 0)
    {
        HookEntityUse(entity);
    }
}

public void OnPhysicsEntitySpawned(int entity)
{
    InspectPhysicsExplodable(entity);
}

void InspectPhysicsExplodable(int entity)
{
    if (!IsTrackableEntity(entity) || !IsValidEntity(entity))
    {
        return;
    }

    int modelIndex = -1;
    if (HasEntProp(entity, Prop_Send, "m_nModelIndex"))
    {
        modelIndex = GetEntProp(entity, Prop_Send, "m_nModelIndex");
    }

    if (modelIndex == g_iModelGasCan)
    {
        SetExplodableType(entity, Explodable_GasCan);
        HookExplodableEntity(entity);
        return;
    }

    if (modelIndex == g_iModelPropane)
    {
        SetExplodableType(entity, Explodable_Propane);
        HookExplodableEntity(entity);
        return;
    }

    char modelName[PLATFORM_MAX_PATH];
    modelName[0] = '\0';
    if (HasEntProp(entity, Prop_Data, "m_ModelName"))
    {
        GetEntPropString(entity, Prop_Data, "m_ModelName", modelName, sizeof(modelName));
    }

    if (StrEqual(modelName, MODEL_GASCAN, false))
    {
        SetExplodableType(entity, Explodable_GasCan);
        HookExplodableEntity(entity);
    }
    else if (StrEqual(modelName, MODEL_PROPANE_TANK, false))
    {
        SetExplodableType(entity, Explodable_Propane);
        HookExplodableEntity(entity);
    }
}

void HookExplodableEntity(int entity)
{
    if (!IsTrackableEntity(entity) || !IsValidEntity(entity))
    {
        return;
    }

    if (!HasEntityFlag(entity, ENTITY_DAMAGE_HOOKED))
    {
        SDKHook(entity, SDKHook_OnTakeDamage, OnExplodableTakeDamage);
        SetEntityFlag(entity, ENTITY_DAMAGE_HOOKED);
    }

    if (!HasEntityFlag(entity, ENTITY_OUTPUT_HOOKED))
    {
        HookSingleEntityOutput(entity, "OnKilled", Output_ExplodableKilled, true);
        SetEntityFlag(entity, ENTITY_OUTPUT_HOOKED);
    }
}

void HookEntityUse(int entity)
{
    if (!IsTrackableEntity(entity) || !IsValidEntity(entity) || HasEntityFlag(entity, ENTITY_USE_HOOKED))
    {
        return;
    }

    SDKHook(entity, SDKHook_UsePost, OnProgressionUsePost);
    SetEntityFlag(entity, ENTITY_USE_HOOKED);
}

public void OnProgressionUsePost(int entity, int activator, int caller, UseType type, float value)
{
    if (IsProgressionEntity(entity))
    {
        RecordProgressionUse(entity, activator);
    }
}

void RecordProgressionUse(int entity, int actor)
{
    float useAt;
    int human = ResolveRecentUseCommandActor(actor, useAt);
    if (human == 0)
    {
        return;
    }

    int userId = GetClientUserId(human);
    g_iEntityLastUserId[entity] = userId;
    g_fEntityTime[entity] = useAt;
    g_iLastProgressionUserId = userId;
    g_fLastProgressionUseAt = useAt;
}

int ResolveRecentUseCommandActor(int actor, float &useAt)
{
    useAt = 0.0;

    if (actor < 1 || actor > MaxClients || !IsClientInGame(actor))
    {
        return 0;
    }

    float commandAt = g_fLastUseCommandAt[actor];
    if (commandAt <= 0.0 || GetGameTime() - commandAt > USE_COMMAND_CONFIRM_WINDOW)
    {
        return 0;
    }

    if (IsActiveHumanSurvivor(actor))
    {
        useAt = commandAt;
        return actor;
    }

    if (!IsFakeClient(actor) || GetClientTeam(actor) != TEAM_SURVIVOR)
    {
        return 0;
    }

    int botUserId = GetClientUserId(actor);
    for (int human = 1; human <= MaxClients; human++)
    {
        if (IsHumanClient(human) && g_iAfkBotUserId[human] == botUserId)
        {
            useAt = commandAt;
            return human;
        }
    }

    return 0;
}

public void Frame_CaptureCreatedEntityOwner(int entityRef)
{
    int entity = EntRefToEntIndex(entityRef);
    if (entity == INVALID_ENT_REFERENCE || !IsTrackableEntity(entity))
    {
        return;
    }

    int ownerEntity = GetEntityOwnerCandidate(entity);
    float createdAt;
    ActionKind action;
    int owner = ResolveActionOwnerFromEntity(ownerEntity, createdAt, action);

    if (owner > 0)
    {
        if (action == Action_MolotovProjectile)
        {
            action = Action_MolotovFire;
        }

        SetEntityActionOwner(entity, owner, createdAt, action);
        return;
    }

    float origin[3];
    if (!GetEntityOriginSafe(entity, origin))
    {
        return;
    }

    owner = FindRecentThrowableOwner(origin, true, THROW_DETONATION_MEMORY, MOLOTOV_TANK_RADIUS);
    if (owner > 0)
    {
        SetEntityActionOwner(entity, owner, g_fRecentMolotovDetonationAt[owner], Action_MolotovFire);
    }
}

int GetEntityOwnerCandidate(int entity)
{
    static const char ownerProps[][] =
    {
        "m_hOwnerEntity",
        "m_hThrower",
        "m_hOwner"
    };

    for (int i = 0; i < sizeof(ownerProps); i++)
    {
        if (HasEntProp(entity, Prop_Send, ownerProps[i]))
        {
            int owner = GetEntPropEnt(entity, Prop_Send, ownerProps[i]);
            if (owner > 0)
            {
                return owner;
            }
        }

        if (HasEntProp(entity, Prop_Data, ownerProps[i]))
        {
            int owner = GetEntPropEnt(entity, Prop_Data, ownerProps[i]);
            if (owner > 0)
            {
                return owner;
            }
        }
    }

    return -1;
}

void SetEntityActionOwner(int entity, int owner, float actionCreatedAt, ActionKind action)
{
    if (!IsTrackableEntity(entity) || !IsHumanClient(owner))
    {
        return;
    }

    g_iEntityOwnerUserId[entity] = GetClientUserId(owner);
    g_fEntityActionCreatedAt[entity] = actionCreatedAt;
    g_fEntityTime[entity] = GetGameTime() + ENTITY_OWNERSHIP_DURATION;
    SetEntityAction(entity, action);
}

int ResolveActionOwnerFromEntity(int entity, float &actionCreatedAt, ActionKind &action)
{
    actionCreatedAt = 0.0;
    action = Action_None;

    if (!IsTrackableEntity(entity))
    {
        return 0;
    }

    if (g_iEntityOwnerUserId[entity] == 0 || GetGameTime() > g_fEntityTime[entity])
    {
        return 0;
    }

    int owner = ResolveStoredHumanOwner(g_iEntityOwnerUserId[entity], g_fEntityActionCreatedAt[entity]);
    if (owner == 0)
    {
        return 0;
    }

    actionCreatedAt = g_fEntityActionCreatedAt[entity];
    action = GetEntityAction(entity);
    return owner;
}

int ResolveStoredHumanOwner(int userId, float actionCreatedAt)
{
    int client = GetClientOfUserId(userId);
    if (!IsHumanClient(client))
    {
        return 0;
    }

    if (g_fAfkAt[client] <= 0.0)
    {
        return GetClientTeam(client) == TEAM_SURVIVOR ? client : 0;
    }

    float now = GetGameTime();
    if (now - g_fAfkAt[client] > AFK_ATTRIBUTION_DURATION)
    {
        return 0;
    }

    if (actionCreatedAt > g_fAfkAt[client] + 0.05)
    {
        return 0;
    }

    return client;
}

int ResolveDamageOwner(
    int attacker,
    int inflictor,
    int weapon,
    float &actionCreatedAt,
    ActionKind &action)
{
    int candidates[3];
    candidates[0] = inflictor;
    candidates[1] = weapon;
    candidates[2] = attacker;

    for (int i = 0; i < sizeof(candidates); i++)
    {
        int owner = ResolveActionOwnerFromEntity(candidates[i], actionCreatedAt, action);
        if (owner > 0)
        {
            return owner;
        }
    }

    if (IsActiveHumanSurvivor(attacker))
    {
        actionCreatedAt = GetGameTime();
        action = Action_Direct;
        return attacker;
    }

    actionCreatedAt = 0.0;
    action = Action_None;
    return 0;
}

public void Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    int bot = GetClientOfUserId(event.GetInt("bot"));

    if (!IsHumanClient(player))
    {
        return;
    }

    char identity[256];
    GetClientLogIdentity(player, identity, sizeof(identity));
    WriteAuditLog("IDLE", "%s went idle.", identity);

    g_fAfkAt[player] = GetGameTime();
    g_iAfkBotUserId[player] = bot > 0 ? GetClientUserId(bot) : 0;
}

int FindIdleBotForHuman(int client)
{
    if (!IsHumanClient(client))
    {
        return 0;
    }

    int playerUserId = GetClientUserId(client);
    if (playerUserId <= 0)
    {
        return 0;
    }

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsClientInGame(bot)
            || !IsFakeClient(bot)
            || GetClientTeam(bot) != TEAM_SURVIVOR
            || !HasEntProp(bot, Prop_Send, "m_humanSpectatorUserID"))
        {
            continue;
        }

        if (GetEntProp(bot, Prop_Send, "m_humanSpectatorUserID") == playerUserId)
        {
            return bot;
        }
    }

    return 0;
}

public void Frame_RebuildExistingAfkState(any data)
{
    float now = GetGameTime();

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsHumanClient(client) || g_fAfkAt[client] > 0.0)
        {
            continue;
        }

        int bot = FindIdleBotForHuman(client);
        if (bot <= 0)
        {
            continue;
        }

        // SourceMod cannot recover when the player originally went idle before
        // a plugin reload, so begin attribution tracking from this rebuild.
        g_fAfkAt[client] = now;
        g_iAfkBotUserId[client] = GetClientUserId(bot);
    }
}

public void Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
    int player = GetClientOfUserId(event.GetInt("player"));
    if (!IsHumanClient(player))
    {
        return;
    }

    char identity[256];
    GetClientLogIdentity(player, identity, sizeof(identity));
    WriteAuditLog("IDLE", "%s returned from idle.", identity);

    g_fAfkAt[player] = 0.0;
    g_iAfkBotUserId[player] = 0;
}

public Action Event_PlayerDisconnect(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client < 1
        || client > MaxClients
        || event.GetBool("bot")
        || IsFakeClient(client))
    {
        return Plugin_Continue;
    }

    // Read pdata while the human client is still available, then replace the
    // game's default "left the game" line with our detailed disconnect line.
    CacheClientConnectionInfo(client);
    WriteConnectionStatusLog(client, false);
    PrintConnectionStatus(client, false, true);

    event.BroadcastDisabled = true;
    return Plugin_Changed;
}

public void L4D_MolotovProjectile_Post(
    int client,
    int projectile,
    const float vecPos[3],
    const float vecAng[3],
    const float vecVel[3],
    const float vecRot[3])
{
    HandleThrowableCreated(client, projectile, Action_MolotovProjectile, Announce_MolotovThrown);
}

public void L4D_PipeBombProjectile_Post(
    int client,
    int projectile,
    const float vecPos[3],
    const float vecAng[3],
    const float vecVel[3],
    const float vecRot[3])
{
    HandleThrowableCreated(client, projectile, Action_PipeBombProjectile, Announce_PipeBombThrown);
}

public void L4D2_VomitJarProjectile_Post(
    int client,
    int projectile,
    const float vecPos[3],
    const float vecAng[3],
    const float vecVel[3],
    const float vecRot[3])
{
    HandleThrowableCreated(client, projectile, Action_BileProjectile, Announce_BileJarThrown);
}

void HandleThrowableCreated(int client, int projectile, ActionKind action, AnnouncementId announcement)
{
    if (!IsActiveHumanSurvivor(client))
    {
        return;
    }

    float now = GetGameTime();
    SetEntityActionOwner(projectile, client, now, action);
    BroadcastAnnouncement(announcement, client);
}

public void L4D_Molotov_Detonate_Post(int entity, int client)
{
    RememberThrowableDetonation(entity, client, true);
}

public void L4D2_VomitJar_Detonate_Post(int entity, int client)
{
    RememberThrowableDetonation(entity, client, false);
}

void RememberThrowableDetonation(int entity, int reportedClient, bool molotov)
{
    float actionCreatedAt;
    ActionKind action;
    int owner = ResolveActionOwnerFromEntity(entity, actionCreatedAt, action);

    if (owner == 0 && IsHumanSurvivor(reportedClient))
    {
        owner = reportedClient;
        actionCreatedAt = GetGameTime();
    }

    if (owner == 0)
    {
        return;
    }

    float origin[3];
    if (!GetEntityOriginSafe(entity, origin))
    {
        GetClientAbsOrigin(owner, origin);
    }

    if (molotov)
    {
        g_fRecentMolotovDetonationAt[owner] = GetGameTime();
        CopyVector(origin, g_vRecentMolotovOrigin[owner]);
    }
    else
    {
        g_fRecentBileDetonationAt[owner] = GetGameTime();
        CopyVector(origin, g_vRecentBileOrigin[owner]);
    }
}

public void L4D2_OnHitByVomitJar_Post(int victim, int attacker)
{
    if (!IsTankClient(victim) || g_bTankBiled[victim] != 0)
    {
        return;
    }

    int owner = 0;
    if (IsActiveHumanSurvivor(attacker))
    {
        owner = attacker;
    }
    else
    {
        float origin[3];
        GetClientAbsOrigin(victim, origin);
        owner = FindRecentThrowableOwner(origin, false, THROW_DETONATION_MEMORY, BILE_TANK_RADIUS);
    }

    if (owner == 0)
    {
        return;
    }

    g_bTankBiled[victim] = 1;
    BroadcastAnnouncement(Announce_TankBiled, owner);
}

int FindRecentThrowableOwner(const float origin[3], bool molotov, float memory, float radius)
{
    float now = GetGameTime();
    float bestDistance = radius + 1.0;
    int bestOwner = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsHumanClient(client))
        {
            continue;
        }

        float detonationAt = molotov
            ? g_fRecentMolotovDetonationAt[client]
            : g_fRecentBileDetonationAt[client];

        if (detonationAt <= 0.0 || now - detonationAt > memory)
        {
            continue;
        }

        int resolved = ResolveStoredHumanOwner(GetClientUserId(client), detonationAt);
        if (resolved == 0)
        {
            continue;
        }

        float detonationOrigin[3];
        if (molotov)
        {
            CopyVector(g_vRecentMolotovOrigin[client], detonationOrigin);
        }
        else
        {
            CopyVector(g_vRecentBileOrigin[client], detonationOrigin);
        }

        float distance = GetVectorDistance(origin, detonationOrigin);

        if (distance <= radius && distance < bestDistance)
        {
            bestDistance = distance;
            bestOwner = resolved;
        }
    }

    return bestOwner;
}

public Action OnExplodableTakeDamage(
    int victim,
    int &attacker,
    int &inflictor,
    float &damage,
    int &damagetype,
    int &weapon,
    float damageForce[3],
    float damagePosition[3])
{
    if (damage <= 0.0 || !IsTrackableEntity(victim))
    {
        return Plugin_Continue;
    }

    float actionCreatedAt;
    ActionKind action;
    int owner = ResolveDamageOwner(attacker, inflictor, weapon, actionCreatedAt, action);

    if (owner == 0 && (damagetype & DMG_BURN) != 0)
    {
        float origin[3];
        if (GetEntityOriginSafe(victim, origin))
        {
            owner = FindRecentThrowableOwner(
                origin,
                true,
                THROW_DETONATION_MEMORY,
                MOLOTOV_TANK_RADIUS);

            if (owner > 0)
            {
                actionCreatedAt = g_fRecentMolotovDetonationAt[owner];
            }
        }
    }

    if (owner > 0)
    {
        SetEntityActionOwner(victim, owner, actionCreatedAt, Action_ExplosiveProp);
    }
    else
    {
        ClearEntityActionOwner(victim);
    }

    return Plugin_Continue;
}

void ClearEntityActionOwner(int entity)
{
    if (!IsTrackableEntity(entity))
    {
        return;
    }

    g_iEntityOwnerUserId[entity] = 0;
    g_fEntityActionCreatedAt[entity] = 0.0;
    g_fEntityTime[entity] = 0.0;
    SetEntityAction(entity, Action_None);
}

public void Output_ExplodableKilled(const char[] output, int caller, int activator, float delay)
{
    if (!IsTrackableEntity(caller))
    {
        return;
    }

    if (activator >= 1 && activator <= MaxClients
        && IsClientInGame(activator)
        && IsFakeClient(activator))
    {
        ClearEntityActionOwner(caller);
        return;
    }

    if (IsActiveHumanSurvivor(activator))
    {
        SetEntityActionOwner(caller, activator, GetGameTime(), Action_ExplosiveProp);
    }
    else if (g_iEntityOwnerUserId[caller] == 0)
    {
        float actionCreatedAt;
        ActionKind action;
        int owner = ResolveDamageOwner(activator, caller, -1, actionCreatedAt, action);
        if (owner > 0)
        {
            SetEntityActionOwner(caller, owner, actionCreatedAt, Action_ExplosiveProp);
        }
    }

    AnnounceExplodable(caller);
}

public void Event_BreakProp(Event event, const char[] name, bool dontBroadcast)
{
    int entity = event.GetInt("entindex");
    if (!IsTrackableEntity(entity) || GetExplodableType(entity) == Explodable_None)
    {
        return;
    }

    int actor = GetClientOfUserId(event.GetInt("userid"));
    if (IsActiveHumanSurvivor(actor))
    {
        SetEntityActionOwner(entity, actor, GetGameTime(), Action_ExplosiveProp);
    }
    else if (actor >= 1 && actor <= MaxClients && IsClientInGame(actor))
    {
        ClearEntityActionOwner(entity);
        return;
    }

    AnnounceExplodable(entity);
}

void AnnounceExplodable(int entity)
{
    if (!IsTrackableEntity(entity)
        || GetExplodableType(entity) == Explodable_None
        || HasEntityFlag(entity, ENTITY_ANNOUNCED))
    {
        return;
    }

    float actionCreatedAt;
    ActionKind action;
    int owner = ResolveActionOwnerFromEntity(entity, actionCreatedAt, action);
    if (owner == 0)
    {
        return;
    }

    SetEntityFlag(entity, ENTITY_ANNOUNCED);

    if (GetExplodableType(entity) == Explodable_GasCan)
    {
        BroadcastAnnouncement(Announce_GasCanExploded, owner);
    }
    else if (GetExplodableType(entity) == Explodable_Propane)
    {
        BroadcastAnnouncement(Announce_PropaneExploded, owner);
    }
}

public void Event_HealBegin(Event event, const char[] name, bool dontBroadcast)
{
    int healer = GetClientOfUserId(event.GetInt("userid"));
    int subject = GetClientOfUserId(event.GetInt("subject"));

    if (!IsActiveHumanSurvivor(healer) || !IsSurvivorClient(subject))
    {
        return;
    }

    g_iHealSubjectUserId[healer] = GetClientUserId(subject);
    g_iHealStartHealth[healer] = GetClientHealth(subject);
    g_fHealStartedAt[healer] = GetGameTime();
}

public void Event_HealSuccess(Event event, const char[] name, bool dontBroadcast)
{
    int healer = GetClientOfUserId(event.GetInt("userid"));
    int subject = GetClientOfUserId(event.GetInt("subject"));

    if (!IsActiveHumanSurvivor(healer) || !IsSurvivorClient(subject))
    {
        return;
    }

    int startingHealth = 0;
    float now = GetGameTime();

    if (g_iHealSubjectUserId[healer] == GetClientUserId(subject)
        && now - g_fHealStartedAt[healer] <= HEAL_BEGIN_TIMEOUT)
    {
        startingHealth = g_iHealStartHealth[healer];
    }
    else
    {
        startingHealth = GetClientHealth(subject) - event.GetInt("health_restored");
        if (startingHealth < 0)
        {
            startingHealth = 0;
        }
    }

    g_iHealSubjectUserId[healer] = 0;
    g_iHealStartHealth[healer] = 0;
    g_fHealStartedAt[healer] = 0.0;

    char healerIdentity[256];
    char subjectIdentity[256];
    GetClientLogIdentity(healer, healerIdentity, sizeof(healerIdentity));
    GetClientLogIdentity(subject, subjectIdentity, sizeof(subjectIdentity));
    WriteAuditLog(
        "HEAL",
        "%s healed %s with a medkit (health before:%d, restored:%d).",
        healerIdentity,
        subjectIdentity,
        startingHealth,
        event.GetInt("health_restored"));

    if (healer == subject)
    {
        if (startingHealth >= HEALTH_WASTE_THRESHOLD)
        {
            BroadcastAnnouncement(Announce_MedkitSelf, healer, 0, startingHealth);
        }
        else
        {
            BroadcastAnnouncement(Announce_MedkitSelfNormal, healer);
        }

        return;
    }

    if (startingHealth >= HEALTH_WASTE_THRESHOLD)
    {
        BroadcastAnnouncement(Announce_MedkitOtherHighHealth, healer, subject, startingHealth);
    }
    else
    {
        BroadcastAnnouncement(Announce_MedkitOther, healer, subject);
    }
}

public Action OnPlayerRunCmd(
    int client,
    int &buttons,
    int &impulse,
    float vel[3],
    float angles[3],
    int &weapon)
{
    if (client >= 1 && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == TEAM_SURVIVOR
        && (buttons & IN_USE) != 0)
    {
        g_fLastUseCommandAt[client] = GetGameTime();
    }

    TryBroadcastSaferoomRoster(client, buttons, vel);

    bool holdingScoreboard = IsHumanClient(client)
        && (buttons & IN_SCORE) != 0;
    bool wasHoldingScoreboard = IsHumanClient(client)
        && (g_iLastButtons[client] & IN_SCORE) != 0;
    bool pressedAttack = (buttons & IN_ATTACK) != 0
        && (g_iLastButtons[client] & IN_ATTACK) == 0;

    UpdateScoreboardRosterHold(client, holdingScoreboard, wasHoldingScoreboard);
    g_iLastButtons[client] = buttons;

    if (!IsActiveHumanSurvivor(client) || !pressedAttack)
    {
        return Plugin_Continue;
    }

    int activeWeapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
    if (activeWeapon <= MaxClients || !IsValidEntity(activeWeapon))
    {
        return Plugin_Continue;
    }

    char classname[64];
    GetEntityClassname(activeWeapon, classname, sizeof(classname));

    if (!StrEqual(classname, "weapon_pain_pills", false)
        && !StrEqual(classname, "weapon_adrenaline", false))
    {
        return Plugin_Continue;
    }

    g_iPendingItemHealth[client] = GetTotalSurvivorHealth(client);
    g_fPendingItemAt[client] = GetGameTime();
    g_iPendingItem[client] = StrEqual(classname, "weapon_pain_pills", false)
        ? view_as<char>(PendingItem_Pills)
        : view_as<char>(PendingItem_Adrenaline);
    return Plugin_Continue;
}

public void Event_PillsUsed(Event event, const char[] name, bool dontBroadcast)
{
    int subject = GetClientOfUserId(event.GetInt("subject"));
    if (!IsHumanSurvivor(subject))
    {
        subject = GetClientOfUserId(event.GetInt("userid"));
    }

    HandleHealthItemUsed(
        subject,
        PendingItem_Pills,
        Announce_PillsUsed,
        Announce_PillsSelfNormal,
        50);
}

public void Event_AdrenalineUsed(Event event, const char[] name, bool dontBroadcast)
{
    int subject = GetClientOfUserId(event.GetInt("userid"));
    HandleHealthItemUsed(
        subject,
        PendingItem_Adrenaline,
        Announce_AdrenalineUsed,
        Announce_AdrenalineSelfNormal,
        25);
}

void HandleHealthItemUsed(
    int client,
    PendingItem expectedItem,
    AnnouncementId highHealthAnnouncement,
    AnnouncementId normalAnnouncement,
    int fallbackAddedHealth)
{
    if (!IsActiveHumanSurvivor(client))
    {
        return;
    }

    int startingHealth;
    float now = GetGameTime();

    if (now - g_fPendingItemAt[client] <= ITEM_USE_SNAPSHOT_TIMEOUT
        && g_iPendingItem[client] == view_as<char>(expectedItem))
    {
        startingHealth = g_iPendingItemHealth[client];
    }
    else
    {
        startingHealth = GetTotalSurvivorHealth(client) - fallbackAddedHealth;
        if (startingHealth < 0)
        {
            startingHealth = 0;
        }
    }

    g_iPendingItemHealth[client] = 0;
    g_fPendingItemAt[client] = 0.0;
    g_iPendingItem[client] = view_as<char>(PendingItem_None);

    char identity[256];
    char itemName[32];
    GetClientLogIdentity(client, identity, sizeof(identity));

    if (expectedItem == PendingItem_Pills)
    {
        strcopy(itemName, sizeof(itemName), "pain pills");
    }
    else
    {
        strcopy(itemName, sizeof(itemName), "adrenaline");
    }

    WriteAuditLog(
        "ITEM_USE",
        "%s used %s (health before:%d).",
        identity,
        itemName,
        startingHealth);

    if (startingHealth >= HEALTH_WASTE_THRESHOLD)
    {
        BroadcastAnnouncement(highHealthAnnouncement, client, 0, startingHealth);
    }
    else
    {
        BroadcastAnnouncement(normalAnnouncement, client);
    }
}

public void Event_ReviveSuccess(Event event, const char[] name, bool dontBroadcast)
{
    int reviver = GetClientOfUserId(event.GetInt("userid"));
    int subject = GetClientOfUserId(event.GetInt("subject"));

    if (!IsActiveHumanSurvivor(reviver) || !IsSurvivorClient(subject) || reviver == subject)
    {
        return;
    }

    char reviverIdentity[256];
    char subjectIdentity[256];
    GetClientLogIdentity(reviver, reviverIdentity, sizeof(reviverIdentity));
    GetClientLogIdentity(subject, subjectIdentity, sizeof(subjectIdentity));
    bool ledgeHang = event.GetBool("ledge_hang");

    WriteAuditLog(
        "REVIVE",
        "%s revived %s (ledge_hang:%d, last_life:%d).",
        reviverIdentity,
        subjectIdentity,
        ledgeHang ? 1 : 0,
        event.GetBool("lastlife") ? 1 : 0);

    BroadcastAnnouncement(
        ledgeHang ? Announce_SurvivorSaved : Announce_SurvivorRevived,
        reviver,
        subject);
}

public void Event_AwardEarned(Event event, const char[] name, bool dontBroadcast)
{
    int awardId = event.GetInt("award");
    char itemName[32];
    AnnouncementId announcement;

    if (awardId == L4D2_AWARD_GIVE_PILLS)
    {
        strcopy(itemName, sizeof(itemName), "pain pills");
        announcement = Announce_PillsGiven;
    }
    else if (awardId == L4D2_AWARD_GIVE_ADRENALINE)
    {
        strcopy(itemName, sizeof(itemName), "adrenaline");
        announcement = Announce_AdrenalineGiven;
    }
    else
    {
        return;
    }

    int giver = GetClientOfUserId(event.GetInt("userid"));
    int recipient = event.GetInt("subjectentid");

    if (!IsActiveHumanSurvivor(giver) || !IsSurvivorClient(recipient) || giver == recipient)
    {
        return;
    }

    char giverIdentity[256];
    char recipientIdentity[256];
    GetClientLogIdentity(giver, giverIdentity, sizeof(giverIdentity));
    GetClientLogIdentity(recipient, recipientIdentity, sizeof(recipientIdentity));
    WriteAuditLog("ITEM_GIVE", "%s gave %s to %s.", giverIdentity, itemName, recipientIdentity);

    BroadcastAnnouncement(announcement, giver, recipient);
}

public void Event_DefibrillatorUsed(Event event, const char[] name, bool dontBroadcast)
{
    int actor = GetClientOfUserId(event.GetInt("userid"));
    int subject = GetClientOfUserId(event.GetInt("subject"));

    if (!IsActiveHumanSurvivor(actor) || !IsSurvivorClient(subject) || actor == subject)
    {
        return;
    }

    char actorIdentity[256];
    char subjectIdentity[256];
    GetClientLogIdentity(actor, actorIdentity, sizeof(actorIdentity));
    GetClientLogIdentity(subject, subjectIdentity, sizeof(subjectIdentity));
    WriteAuditLog("REVIVE", "%s revived %s with a defibrillator.", actorIdentity, subjectIdentity);

    BroadcastAnnouncement(Announce_SurvivorRevived, actor, subject);
}

public void Event_WitchHarasserSet(Event event, const char[] name, bool dontBroadcast)
{
    if (!event.GetBool("first"))
    {
        return;
    }

    int actor = GetClientOfUserId(event.GetInt("userid"));
    if (IsActiveHumanSurvivor(actor))
    {
        BroadcastAnnouncement(Announce_WitchStartled, actor);
    }
}

public void Event_WitchKilled(Event event, const char[] name, bool dontBroadcast)
{
    int actor = GetClientOfUserId(event.GetInt("userid"));
    if (IsActiveHumanSurvivor(actor))
    {
        BroadcastAnnouncement(Announce_InfectedKilled, actor, 0, 0, "Witch");
    }
}

public Action OnPlayerTakeDamage(
    int victim,
    int &attacker,
    int &inflictor,
    float &damage,
    int &damagetype,
    int &weapon,
    float damageForce[3],
    float damagePosition[3])
{
    if (damage <= 0.0 || victim < 1 || victim > MaxClients || !IsClientInGame(victim))
    {
        return Plugin_Continue;
    }

    float actionCreatedAt;
    ActionKind action;
    int owner = ResolveDamageOwner(attacker, inflictor, weapon, actionCreatedAt, action);

    if (owner == 0 && (damagetype & DMG_BURN) != 0)
    {
        float victimOrigin[3];
        if (GetEntityOriginSafe(victim, victimOrigin))
        {
            owner = FindRecentThrowableOwner(
                victimOrigin,
                true,
                THROW_DETONATION_MEMORY,
                MOLOTOV_TANK_RADIUS);

            if (owner > 0)
            {
                actionCreatedAt = g_fRecentMolotovDetonationAt[owner];
                action = Action_MolotovFire;
            }
        }
    }

    if (owner == 0)
    {
        ClearLastDamageOwner(victim);
        return Plugin_Continue;
    }

    DamageVerb verb = GetDamageVerb(owner, inflictor, weapon, damagetype, action);

    g_iLastDamageOwnerUserId[victim] = GetClientUserId(owner);
    g_fLastDamageAt[victim] = GetGameTime();
    g_fLastDamageActionCreatedAt[victim] = actionCreatedAt;

    if (!IsHumanSurvivor(victim) || owner == victim)
    {
        return Plugin_Continue;
    }

    TrackFriendlyFire(owner, victim, verb, damage);
    return Plugin_Continue;
}

void ClearLastDamageOwner(int victim)
{
    if (victim < 1 || victim > MaxClients)
    {
        return;
    }

    g_iLastDamageOwnerUserId[victim] = 0;
    g_fLastDamageAt[victim] = 0.0;
    g_fLastDamageActionCreatedAt[victim] = 0.0;
}

void TrackFriendlyFire(int attacker, int victim, DamageVerb verb, float damage)
{
    if (!IsHumanClient(attacker) || !IsHumanSurvivor(victim) || attacker == victim)
    {
        return;
    }

    char attackerIdentity[256];
    char victimIdentity[256];
    char verbName[24];
    GetClientLogIdentity(attacker, attackerIdentity, sizeof(attackerIdentity));
    GetClientLogIdentity(victim, victimIdentity, sizeof(victimIdentity));
    GetDamageVerbLogName(verb, verbName, sizeof(verbName));
    WriteAuditLog(
        "FRIENDLY_FIRE",
        "%s %s %s for %.1f damage.",
        attackerIdentity,
        verbName,
        victimIdentity,
        damage);

    float now = GetGameTime();

    if (g_fFriendlyFireLastPairHit[attacker][victim] > 0.0
        && now - g_fFriendlyFireLastPairHit[attacker][victim] < FRIENDLY_FIRE_HIT_DEBOUNCE)
    {
        return;
    }
    g_fFriendlyFireLastPairHit[attacker][victim] = now;

    g_iFriendlyFireCount[attacker]++;

    if (g_iFriendlyFireCount[attacker] < FRIENDLY_FIRE_ANNOUNCE_THRESHOLD)
    {
        return;
    }

    if (g_fFriendlyFireLastAnnounce[attacker] > 0.0
        && now - g_fFriendlyFireLastAnnounce[attacker] < FRIENDLY_FIRE_ANNOUNCE_COOLDOWN)
    {
        return;
    }

    g_fFriendlyFireLastAnnounce[attacker] = now;
    BroadcastFriendlyFireAnnouncement(attacker, g_iFriendlyFireCount[attacker]);
}

void BroadcastFriendlyFireAnnouncement(int attacker, int count)
{
    char attackerName[MAX_NAME_LENGTH];
    GetClientName(attacker, attackerName, sizeof(attackerName));

    char auditMessage[MAX_ANNOUNCEMENT_MESSAGE];
    FormatEx(
        auditMessage,
        sizeof(auditMessage),
        "%s %s %dx",
        attackerName,
        g_sFriendlyFireAction[Language_English],
        count);
    WriteAuditLog("ANNOUNCEMENT", "%s", auditMessage);

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsHumanClient(recipient))
        {
            continue;
        }

        AnnouncementLanguage language = GetAnnouncementLanguage(recipient);
        CPrintToChatEx(
            recipient,
            attacker,
            "{teamcolor}%N {default}%s \x05%dx\x01",
            attacker,
            g_sFriendlyFireAction[language],
            count);
    }
}

void GetDamageVerbLogName(DamageVerb verb, char[] buffer, int maxlen)
{
    switch (verb)
    {
        case Verb_Shot:
        {
            strcopy(buffer, maxlen, "shot");
        }
        case Verb_Burned:
        {
            strcopy(buffer, maxlen, "burned");
        }
        case Verb_Cut:
        {
            strcopy(buffer, maxlen, "cut");
        }
        case Verb_Chainsawed:
        {
            strcopy(buffer, maxlen, "chainsawed");
        }
        default:
        {
            strcopy(buffer, maxlen, "hit");
        }
    }
}

DamageVerb GetDamageVerb(int attacker, int inflictor, int weapon, int damagetype, ActionKind action)
{
    if (action == Action_MolotovFire || (damagetype & DMG_BURN) != 0)
    {
        return Verb_Burned;
    }

    int weaponEntity = weapon;
    if (weaponEntity <= MaxClients || !IsValidEntity(weaponEntity))
    {
        if (attacker >= 1 && attacker <= MaxClients && IsClientInGame(attacker))
        {
            weaponEntity = GetEntPropEnt(attacker, Prop_Send, "m_hActiveWeapon");
        }
    }

    char classname[64];
    classname[0] = '\0';

    if (weaponEntity > MaxClients && IsValidEntity(weaponEntity))
    {
        GetEntityClassname(weaponEntity, classname, sizeof(classname));
    }
    else if (inflictor > MaxClients && IsValidEntity(inflictor))
    {
        GetEntityClassname(inflictor, classname, sizeof(classname));
    }

    if (StrContains(classname, "chainsaw", false) != -1)
    {
        return Verb_Chainsawed;
    }

    if (StrEqual(classname, "weapon_melee", false))
    {
        char meleeName[MAX_MELEE_NAME];
        GetMeleeScriptName(weaponEntity, meleeName, sizeof(meleeName));
        return IsSharpMelee(meleeName) ? Verb_Cut : Verb_Hit;
    }

    if ((damagetype & DMG_SLASH) != 0)
    {
        return Verb_Cut;
    }

    if ((damagetype & DMG_CLUB) != 0)
    {
        return Verb_Hit;
    }

    if ((damagetype & DMG_BULLET) != 0
        || StrContains(classname, "weapon_", false) == 0)
    {
        return Verb_Shot;
    }

    return Verb_Hit;
}

void GetMeleeScriptName(int weapon, char[] buffer, int maxlen)
{
    buffer[0] = '\0';

    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return;
    }

    if (HasEntProp(weapon, Prop_Data, "m_strMapSetScriptName"))
    {
        GetEntPropString(weapon, Prop_Data, "m_strMapSetScriptName", buffer, maxlen);
    }
}

bool IsSharpMelee(const char[] meleeName)
{
    static const char sharpMelee[][] =
    {
        "fireaxe",
        "katana",
        "machete",
        "knife",
        "pitchfork"
    };

    for (int i = 0; i < sizeof(sharpMelee); i++)
    {
        if (StrEqual(meleeName, sharpMelee[i], false))
        {
            return true;
        }
    }

    return false;
}

int ResolveEventDamageActor(int victim, int reportedAttacker)
{
    if (IsHumanSurvivor(reportedAttacker))
    {
        return reportedAttacker;
    }

    if (victim < 1 || victim > MaxClients)
    {
        return 0;
    }

    float now = GetGameTime();
    if (g_iLastDamageOwnerUserId[victim] == 0
        || now - g_fLastDamageAt[victim] > DELAYED_DAMAGE_ATTRIBUTION_DURATION)
    {
        return 0;
    }

    return ResolveStoredHumanOwner(
        g_iLastDamageOwnerUserId[victim],
        g_fLastDamageActionCreatedAt[victim]);
}

public void Event_PlayerIncapacitated(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("userid"));
    int reportedAttacker = GetClientOfUserId(event.GetInt("attacker"));

    if (!IsHumanSurvivor(victim))
    {
        return;
    }

    int actor = ResolveEventDamageActor(victim, reportedAttacker);
    if (actor == 0 || actor == victim)
    {
        return;
    }

    char actorIdentity[256];
    char victimIdentity[256];
    GetClientLogIdentity(actor, actorIdentity, sizeof(actorIdentity), true);
    GetClientLogIdentity(victim, victimIdentity, sizeof(victimIdentity), true);
    WriteAuditLog(
        "INCAPACITATION",
        "%s incapacitated %s.",
        actorIdentity,
        victimIdentity);

    BroadcastAnnouncement(Announce_SurvivorIncapacitated, actor, victim);
}

void LogPlayerDeath(Event event, int victim, int attacker)
{
    if (!IsHumanClient(victim))
    {
        return;
    }

    char victimIdentity[256];
    char attackerIdentity[256];
    char weapon[64];
    bool playerKilledPlayer = IsHumanClient(attacker) && attacker != victim;
    GetClientLogIdentity(
        victim,
        victimIdentity,
        sizeof(victimIdentity),
        playerKilledPlayer);
    event.GetString("weapon", weapon, sizeof(weapon), "unknown");
    SanitizeLogText(weapon, sizeof(weapon));

    if (attacker >= 1 && attacker <= MaxClients && IsClientConnected(attacker))
    {
        GetClientLogIdentity(
            attacker,
            attackerIdentity,
            sizeof(attackerIdentity),
            playerKilledPlayer);
    }
    else
    {
        char attackerName[64];
        event.GetString("attackername", attackerName, sizeof(attackerName), "world/environment");
        SanitizeLogText(attackerName, sizeof(attackerName));

        if (attackerName[0] == '\0')
        {
            strcopy(attackerName, sizeof(attackerName), "world/environment");
        }

        FormatEx(attackerIdentity, sizeof(attackerIdentity), "<%s>", attackerName);
    }

    if (weapon[0] == '\0')
    {
        strcopy(weapon, sizeof(weapon), "unknown");
    }

    WriteAuditLog(
        "DEATH",
        "%s died; killer=%s; weapon=\"%s\".",
        victimIdentity,
        attackerIdentity,
        weapon);
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("userid"));
    int reportedAttacker = GetClientOfUserId(event.GetInt("attacker"));
    int resolvedAttacker = reportedAttacker;

    if (!IsHumanClient(resolvedAttacker))
    {
        resolvedAttacker = ResolveEventDamageActor(victim, reportedAttacker);
    }

    LogPlayerDeath(event, victim, resolvedAttacker);

    if (IsHumanSurvivor(victim))
    {
        int actor = ResolveEventDamageActor(victim, reportedAttacker);
        if (actor > 0 && actor != victim)
        {
            BroadcastAnnouncement(Announce_SurvivorKilled, actor, victim);
        }
        return;
    }

    if (!IsInfectedClient(victim))
    {
        return;
    }

    int actor = ResolveEventDamageActor(victim, reportedAttacker);
    if (!IsHumanClient(actor))
    {
        return;
    }

    int zombieClass = 0;
    if (HasEntProp(victim, Prop_Send, "m_zombieClass"))
    {
        zombieClass = GetEntProp(victim, Prop_Send, "m_zombieClass");
    }

    // Boomer deaths are announced by the delayed explosion collector. This
    // avoids printing both a generic kill and a nearby-teammate announcement.
    if (zombieClass == ZCLASS_BOOMER)
    {
        return;
    }

    char infectedName[16];
    if (GetZombieClassName(zombieClass, infectedName, sizeof(infectedName)))
    {
        BroadcastAnnouncement(Announce_InfectedKilled, actor, 0, 0, infectedName);
    }
}

bool GetZombieClassName(int zombieClass, char[] buffer, int maxlen)
{
    switch (zombieClass)
    {
        case ZCLASS_SMOKER:
        {
            strcopy(buffer, maxlen, "Smoker");
        }
        case ZCLASS_BOOMER:
        {
            strcopy(buffer, maxlen, "Boomer");
        }
        case ZCLASS_HUNTER:
        {
            strcopy(buffer, maxlen, "Hunter");
        }
        case ZCLASS_SPITTER:
        {
            strcopy(buffer, maxlen, "Spitter");
        }
        case ZCLASS_JOCKEY:
        {
            strcopy(buffer, maxlen, "Jockey");
        }
        case ZCLASS_CHARGER:
        {
            strcopy(buffer, maxlen, "Charger");
        }
        case ZCLASS_TANK:
        {
            strcopy(buffer, maxlen, "Tank");
        }
        default:
        {
            buffer[0] = '\0';
            return false;
        }
    }

    return true;
}

public void Event_PlayerUse(Event event, const char[] name, bool dontBroadcast)
{
    int entity = event.GetInt("targetid");
    if (IsProgressionEntity(entity))
    {
        RecordProgressionUse(entity, GetClientOfUserId(event.GetInt("userid")));
    }
}

public void Output_ProgressionActivated(const char[] output, int caller, int activator, float delay)
{
    if (!IsProgressionEntity(caller))
    {
        return;
    }

    float actionAt;
    int actor = ResolveProgressionActor(caller, activator, actionAt);
    if (actor == 0)
    {
        return;
    }

    RecordProgressionActivation(actor, actionAt);
}

int ResolveProgressionActor(int entity, int activator, float &actionAt)
{
    float now = GetGameTime();

    if (IsTrackableEntity(entity)
        && g_iEntityLastUserId[entity] > 0
        && now - g_fEntityTime[entity] <= EVENT_ACTIVATOR_MEMORY)
    {
        actionAt = g_fEntityTime[entity];
        return ResolveStoredHumanOwner(g_iEntityLastUserId[entity], actionAt);
    }

    int actor = ResolveRecentUseCommandActor(activator, actionAt);
    if (actor > 0)
    {
        return actor;
    }

    if (g_iLastProgressionUserId != 0
        && now - g_fLastProgressionUseAt <= EVENT_ACTIVATOR_MEMORY)
    {
        actionAt = g_fLastProgressionUseAt;
        return ResolveStoredHumanOwner(g_iLastProgressionUserId, actionAt);
    }

    actionAt = 0.0;
    return 0;
}

void RecordProgressionActivation(int actor, float actionAt)
{
    if (!IsHumanClient(actor))
    {
        return;
    }

    int resolved = ResolveStoredHumanOwner(GetClientUserId(actor), actionAt);
    if (resolved == 0)
    {
        return;
    }

    float now = GetGameTime();
    g_iLastReliableEventUserId = GetClientUserId(resolved);
    g_fLastReliableEventAt = now;
    g_fLastReliableEventActionAt = actionAt;

    if (g_iLastEventAnnouncedUserId == GetClientUserId(resolved)
        && now - g_fLastEventAnnouncedAt <= EVENT_ACTIVATION_DEDUPE)
    {
        return;
    }

    g_iLastEventAnnouncedUserId = GetClientUserId(resolved);
    g_fLastEventAnnouncedAt = now;
    BroadcastAnnouncement(Announce_EventActivated, resolved, 0, 0, "", EVENT_ACTIVATION_DEDUPE);
}

public void Event_CreatePanicEvent(Event event, const char[] name, bool dontBroadcast)
{
    float actionAt;
    int actor = ResolveRecentUseCommandActor(
        GetClientOfUserId(event.GetInt("userid")),
        actionAt);

    if (actor == 0
        && g_iLastProgressionUserId != 0
        && GetGameTime() - g_fLastProgressionUseAt <= USE_COMMAND_CONFIRM_WINDOW)
    {
        actionAt = g_fLastProgressionUseAt;
        actor = ResolveStoredHumanOwner(g_iLastProgressionUserId, actionAt);
    }

    if (actor > 0)
    {
        RecordProgressionActivation(actor, actionAt);
    }
}

public void Event_CheckpointButtonUsed(Event event, const char[] name, bool dontBroadcast)
{
    float actionAt;
    int actor = ResolveRecentUseCommandActor(
        GetClientOfUserId(event.GetInt("userid")),
        actionAt);

    if (actor > 0)
    {
        RecordProgressionActivation(actor, actionAt);
    }
}

public void Event_CarAlarm(Event event, const char[] name, bool dontBroadcast)
{
    int actor = GetClientOfUserId(event.GetInt("userid"));
    if (!IsActiveHumanSurvivor(actor))
    {
        return;
    }

    g_iLastReliableEventUserId = GetClientUserId(actor);
    g_fLastReliableEventAt = GetGameTime();
    g_fLastReliableEventActionAt = g_fLastReliableEventAt;
    BroadcastAnnouncement(Announce_CarAlarm, actor);
}

public void Event_TankSpawn(Event event, const char[] name, bool dontBroadcast)
{
    float now = GetGameTime();
    if (g_iLastReliableEventUserId == 0
        || now - g_fLastReliableEventAt > TANK_ACTIVATION_LINK_WINDOW)
    {
        return;
    }

    int actor = ResolveStoredHumanOwner(
        g_iLastReliableEventUserId,
        g_fLastReliableEventActionAt);
    if (actor > 0)
    {
        BroadcastAnnouncement(Announce_TankActivated, actor);
    }
}

bool IsProgressionEntity(int entity)
{
    if (!IsTrackableEntity(entity) || !IsValidEntity(entity))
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
    GetEntityTargetName(entity, targetName, sizeof(targetName));
    return HasProgressionKeyword(targetName);
}

void GetEntityTargetName(int entity, char[] buffer, int maxlen)
{
    buffer[0] = '\0';

    if (!IsTrackableEntity(entity) || !IsValidEntity(entity))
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

public void Event_PlayerLeftStartArea(Event event, const char[] name, bool dontBroadcast)
{
    if (!g_bSaferoomRosterBroadcast)
    {
        g_bSaferoomExitSignaled = true;
    }
}

public void Event_DoorOpen(Event event, const char[] name, bool dontBroadcast)
{
    if (!g_bSaferoomRosterBroadcast
        && event.GetBool("checkpoint")
        && event.GetBool("closed"))
    {
        g_bSaferoomExitSignaled = true;
    }

    TrackSaferoomDoorAction(event, DoorAction_Open);
}

public void Event_DoorClose(Event event, const char[] name, bool dontBroadcast)
{
    TrackSaferoomDoorAction(event, DoorAction_Close);
}

void TrackSaferoomDoorAction(Event event, DoorAction action)
{
    if (!event.GetBool("checkpoint"))
    {
        return;
    }

    int actor = GetClientOfUserId(event.GetInt("userid"));
    if (!IsActiveHumanSurvivor(actor))
    {
        return;
    }

    float now = GetGameTime();
    if (g_fDoorSpamWindowStarted[actor] <= 0.0
        || now - g_fDoorSpamWindowStarted[actor] > SAFEROOM_SPAM_WINDOW)
    {
        g_fDoorSpamWindowStarted[actor] = now;
        g_iDoorSpamCount[actor] = 1;
        g_iLastDoorAction[actor] = view_as<char>(action);
        return;
    }

    if (g_iLastDoorAction[actor] == view_as<char>(action))
    {
        return;
    }

    g_iLastDoorAction[actor] = view_as<char>(action);
    g_iDoorSpamCount[actor]++;

    if (g_iDoorSpamCount[actor] < SAFEROOM_SPAM_THRESHOLD
        || (g_fDoorSpamLastAnnounce[actor] > 0.0
            && now - g_fDoorSpamLastAnnounce[actor] < SAFEROOM_SPAM_COOLDOWN))
    {
        return;
    }

    g_fDoorSpamLastAnnounce[actor] = now;
    g_iDoorSpamCount[actor] = 0;
    g_fDoorSpamWindowStarted[actor] = now;
    BroadcastAnnouncement(Announce_SaferoomSpam, actor, 0, 0, "", SAFEROOM_SPAM_COOLDOWN);
}

public void Event_PlayerNowIt(Event event, const char[] name, bool dontBroadcast)
{
    if (!event.GetBool("exploded"))
    {
        return;
    }

    int victim = GetClientOfUserId(event.GetInt("userid"));
    if (!IsActiveHumanSurvivor(victim))
    {
        return;
    }

    g_fRecentBoomedAt[victim] = GetGameTime();
    g_iRecentBoomerUserId[victim] = event.GetInt("attacker");
}

public void Event_BoomerExploded(Event event, const char[] name, bool dontBroadcast)
{
    int boomerUserId = event.GetInt("userid");
    int boomer = GetClientOfUserId(boomerUserId);
    int reportedAttacker = GetClientOfUserId(event.GetInt("attacker"));
    int actor = ResolveEventDamageActor(boomer, reportedAttacker);

    if (actor == 0)
    {
        return;
    }

    float actionAt = GetGameTime();
    if (boomer >= 1 && boomer <= MaxClients && g_fLastDamageActionCreatedAt[boomer] > 0.0)
    {
        actionAt = g_fLastDamageActionCreatedAt[boomer];
    }

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(actor));
    pack.WriteFloat(actionAt);
    pack.WriteCell(boomerUserId);
    CreateTimer(
        BOOMER_COLLECTION_DELAY,
        Timer_AnnounceBoomerExplosion,
        pack,
        TIMER_DATA_HNDL_CLOSE | TIMER_FLAG_NO_MAPCHANGE);
}

public Action Timer_AnnounceBoomerExplosion(Handle timer, any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();

    int actorUserId = pack.ReadCell();
    float actionAt = pack.ReadFloat();
    int boomerUserId = pack.ReadCell();

    int actor = ResolveStoredHumanOwner(actorUserId, actionAt);
    if (actor == 0)
    {
        return Plugin_Stop;
    }

    int coveredCount = 0;
    int onlyVictim = 0;
    float now = GetGameTime();

    for (int victim = 1; victim <= MaxClients; victim++)
    {
        if (!IsActiveHumanSurvivor(victim) || victim == actor)
        {
            continue;
        }

        if (g_iRecentBoomerUserId[victim] != boomerUserId
            || now - g_fRecentBoomedAt[victim] > BOOMER_EVENT_MEMORY + BOOMER_COLLECTION_DELAY)
        {
            continue;
        }

        coveredCount++;
        onlyVictim = victim;
    }

    if (coveredCount == 1)
    {
        BroadcastAnnouncement(Announce_BoomerOne, actor, onlyVictim);
    }
    else if (coveredCount > 1)
    {
        BroadcastAnnouncement(Announce_BoomerMany, actor, 0, coveredCount);
    }
    else
    {
        BroadcastAnnouncement(Announce_InfectedKilled, actor, 0, 0, "Boomer");
    }

    return Plugin_Stop;
}

public void Event_SurvivorRescued(Event event, const char[] name, bool dontBroadcast)
{
    int rescuer = GetClientOfUserId(event.GetInt("rescuer"));
    int victim = GetClientOfUserId(event.GetInt("victim"));

    if (IsHumanSurvivor(victim) && rescuer >= 1 && rescuer <= MaxClients && IsClientConnected(rescuer))
    {
        char rescuerIdentity[256];
        char victimIdentity[256];
        GetClientLogIdentity(rescuer, rescuerIdentity, sizeof(rescuerIdentity));
        GetClientLogIdentity(victim, victimIdentity, sizeof(victimIdentity));
        WriteAuditLog("RESCUE", "%s rescued %s.", rescuerIdentity, victimIdentity);
    }

    if (!IsHumanSurvivor(rescuer) || !IsHumanSurvivor(victim) || rescuer == victim)
    {
        return;
    }

    BroadcastAnnouncement(Announce_SurvivorRescued, rescuer, victim);
}

int GetTotalSurvivorHealth(int client)
{
    if (!IsHumanSurvivor(client))
    {
        return 0;
    }

    int permanentHealth = GetClientHealth(client);
    int temporaryHealth = RoundToFloor(L4D_GetTempHealth(client));
    if (temporaryHealth < 0)
    {
        temporaryHealth = 0;
    }

    return permanentHealth + temporaryHealth;
}

bool GetEntityOriginSafe(int entity, float origin[3])
{
    if (entity >= 1 && entity <= MaxClients && IsClientInGame(entity))
    {
        GetClientAbsOrigin(entity, origin);
        return true;
    }

    if (!IsTrackableEntity(entity) || !IsValidEntity(entity))
    {
        return false;
    }

    if (HasEntProp(entity, Prop_Send, "m_vecOrigin"))
    {
        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", origin);
        return true;
    }

    if (HasEntProp(entity, Prop_Data, "m_vecAbsOrigin"))
    {
        GetEntPropVector(entity, Prop_Data, "m_vecAbsOrigin", origin);
        return true;
    }

    return false;
}

void CopyVector(const float source[3], float destination[3])
{
    destination[0] = source[0];
    destination[1] = source[1];
    destination[2] = source[2];
}

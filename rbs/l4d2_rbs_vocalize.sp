// RBS VOCALIZE v2.74: Show eligible human entity marks to non-members.
// CHANGELOG:
// 2.74 - Non-members can see human-created item/character marks when the
//        creator had Glow and Mark ON at the time of marking. Use PData
//        membership, the existing 120-second non-member duration, and the
//        same glow/arrow/light audience. No world-point or bot-mark access.
//        Member viewer preferences and all other features remain unchanged.
// 2.73 - Remove damage-type filtering from AutoMark for SI and Witches.
//        Any positive damage credited to an eligible human survivor can
//        select the target, including fire, blast and generic damage.
//        Keep existing SmartLook visuals and separate bot-guide immunity.
// 2.72 - Accept confirmed bullet, buckshot, slash and club damage for
//        AutoMark hit tracking on SI and Witches. Reuse the existing human
//        survivor bullet/melee damage predicate and existing damage callbacks.
//        Keep the human SmartLook visuals and same-target suppression.
// 2.71 - Bullet/buckshot hits with AutoMark ON call the same human visual
//        marker path as manual SmartLook, including arrow, color, glow,
//        light and private HP tracking. Convert existing bot-style marks.
//        Skip repeated hits on the same active human mark; renew expired
//        marks. Do not trigger chat, vocalizations or bot movement orders.
// 2.70 - When AutoMark is enabled, a positive bullet/buckshot hit on a living
//        SI or Witch selects it as the shooter's private current HP target.
//        Preserve shared marks, colors and origins; create an unmarked target
//        with the existing bot-style AutoMark visuals. Only refresh an existing
//        shared lifetime on a target switch if the shooter's duration expired.
//        No per-frame polling, new arrow sprites or automatic bot orders.
// 2.69 - Always show the white Black & White survivor outline regardless
//        of distance. Keep the 250-unit proximity cutoff for normal
//        standing survivor glows; incapacitated survivors retain their
//        existing cutoff bypass.
// 2.68 - Change the pending AutoMark visibility retry from 0.25s to 1.0s.
//        Keep the immediate next-frame visibility attempt after SI spawn;
//        only subsequent retries for still-hidden SI use the one-second
//        cadence. Leave unrelated gameplay timing intervals unchanged.
// 2.67 - Gate spawn-triggered AutoMark on the engine's normal player visibility
//        test. Only mark an SI when at least one living human survivor with
//        AutoMark enabled can actually see it; use the viewer-angle check, not
//        a crosshair ray. Keep hidden SI pending and retry until they become
//        visible. Existing human/bot marks bypass this AutoMark-only gate.
// 2.66 - Suppress recipient-private arrow sprites for every bot-created entity
//        mark, including bot item/SI callouts and spawn-triggered AutoMark.
//        Track mark origin independently of color. Keep entity glow, marker
//        light, viewer preferences, human-created sprites, and cleanup intact.
// 2.65 - Rework AutoMark as spawn-triggered, SI-only marking. Mark each newly
//        spawned Special Infected/Witch with a shared default-blue bot-style
//        marker. Remove item and human-vocalize AutoMark triggers; keep the
//        existing bot callout and manual SmartLook paths unchanged.
// 2.64 - Make Glow Time a viewer-side lifetime for every mark, not a creator
//        setting. Each viewer sees shared entity and world-point marks for their
//        own selected duration (0 hides marks for that viewer but never blocks
//        mark creation). Different viewers can therefore see the same mark for
//        different lengths of time. Bots follow the same viewer-side timing.
//        Keep shared marker data for the maximum supported ten minutes, refresh
//        per-viewer visibility each second, and preserve Glow & Mark as the
//        independent viewer toggle for marker visuals and survivor outlines.
// 2.63 - Decouple mark creation from the creator's Glow and Mark preference.
//        Eligible humans can create item/character/world-point marks, and
//        survivor bots can create their supported item/character marks.
//        Only viewers with Glow and Mark ON see entity glows, marker sprites
//        and survivor outlines. Creators' OFF settings no longer hide their
//        marks from opted-in viewers. Preserve per-creator marker colors where
//        available, with default blue for bots/missing colors.
// 2.62 - New, unmarked item targets bypass the per-player chat cooldown, so
//        different items can be marked and announced immediately. Suppress
//        SmartLook chat when the target item already has a shared Vocalize
//        item mark, preventing repeat announcements while allowing the marker
//        itself to refresh. Character/world SmartLook and normal phrase chat
//        retain their existing per-player cooldown behavior.
// 2.61 - Do not broadcast a text-chat message for the human Help vocal phrase.
//        Keep the Help voice command, bot Emergency Help movement, and parrot
//        behavior unchanged. Other vocal phrases continue to use Vocalize Chat.
// 2.56 - Replace the single-entity crosshair hit requirement with a wider
//        look corridor centered on the player's actual viewing direction.
//        Use the same point-to-look-path distance and clear-LOS trace as
//        Vocalize SmartLook, but scan every eligible item in the corridor.
//        The item-scan corridor is 128 units (twice SmartLook's 64-unit
//        proximity radius), allowing multiple visible items to glow.
//        Keep the 600-unit all-around radar and the 256-unit vanilla-glow
//        handoff unchanged. Audio discovery uses the same wider corridor.
// 2.55 - Replace the broad 45-degree cone/endpoint visibility test with the
//        same exact TraceLookRay used by Vocalize SmartLook. Once per second,
//        only the item directly hit by the player's crosshair ray qualifies
//        for the beyond-radar-area glow and LOS-based group discovery.
//        Check both Send and Data m_hOwnerEntity properties independently.
//        After equip, prune tracked exact entities that now have an owner
//        or are no longer valid world pickups, across every radar viewer.
// 2.54 - Keep the 600-unit 360-degree radar area, but also glow unmarked
//        items beyond that area when they are in the player's forward view
//        cone with clear LOS. The 256-unit close-range exclusion always
//        wins, including for items directly in view, so vanilla glow can
//        take precedence. Remove the distance cap from the shared LOS
//        helper; audio discovery remains limited to the radar area by its
//        existing group-distance filter.
// 2.53 - Follow the existing marker pickup path: OnMarkedWeaponEquipped
//        clears radar glow for the exact equipped entity reference for all
//        radar viewers. Do not suppress other pickups of the same type.
//        The one-second scan also excludes an exact entity while it is in
//        any survivor's weapon slot, and the existing range-diff cleanup
//        removes glow as soon as an entity leaves the radar glow radius.
// 2.52 - Increase the personal radar-glow handoff distance from 96 to 256
//        units. Nearby items around the player's current area (such as the
//        items on the bus in the reported screenshot) no longer get radar
//        glow, while items farther away remain highlighted. Sound and its
//        LOS discovery rules are unchanged.
// 2.51 - Radar glow is now a 360-degree proximity indicator: every
//        unmarked item within 600 units glows regardless of direction,
//        view cone or obstruction. The glow turns off within 96 units so
//        vanilla item glow can take precedence. LOS checks remain solely
//        in the audio-discovery path. Continue scanning once per second
//        only for clients with scan_items enabled.
// 2.50 - Reworked Scan Items into two independent personal feedback paths.
//        Apply steady survivor-style SafeProxy glow to every unmarked item
//        within 600 units that is inside the player's forward view cone and
//        clear LOS, except within 96 units so vanilla glow can take over.
//        Audio is reserved for undiscovered groups with no item in LOS
//        (behind, beside, or occluded). Removed the single-target radar
//        glow and the close-range engaged-group lock. Scan Items glow is
//        private to the enabled viewer and independent of Automark/Glow
//        and Mark; it uses the viewer's Glow Color or default blue.
// 2.49 - Rename the local LOS direction vector from 'forward' to
//        'viewForward'; 'forward' is reserved by SourcePawn and prevented
//        the 2.48 source from compiling. No runtime behavior changed.
// 2.48 - Removed item-scan blinking and its 0.05s glow timer. Introduced a
//        steady SafeProxy glow and forward LOS filtering. Its single-target
//        glow and close approach/abandon behavior were superseded in 2.50.
// 2.47 - Removed automatic Vocalize item marks. On approach within 96 units,
//        stop radar audio and keep the selected item highlighted with a
//        personal SafeProxy glow. The group remains locked until the player
//        leaves beyond 192 units. No marker, sprite or mark timer is created.
// 2.46 - Automatically placed a standard Vocalize item mark on approach;
//        superseded in 2.47 by a personal glow with no marker.
// 2.45 - Set the Scan Items glow phase to toggle every 0.25 seconds,
//        producing two complete on/off blink cycles per second. Superseded
//        in 2.48 by a steady non-blinking glow.
// 2.44 - Set the Scan Items glow to toggle every 0.5 seconds, completing
//        one full on/off blink cycle per second. Superseded in 2.48.
// 2.43 - Added the TAB-controlled Scan Items feature: one-second world-item
//        scans, nearest-group private 3D half-beeps, 10-second per-client
//        audio spacing, approach/abandon discovery, and a blinking glow on
//        the sound-emitting item using the viewer's glow color.
//        Existing Vocalize item marks discover the entire item group.
// 2.42 - Match TAB Steam Group onboarding for nonmembers: two-line join hint,
//        three localized chat messages, and !groupcheck instructions. Keep
//        members who manually disable Vocalize on separate !menu guidance.
//        Show hints and play the private klaxon on every blocked attempt;
//        throttle chat messages to 10 seconds. TAB remains preference authority.
// 2.40 - Play a private rejection klaxon whenever SceneProcessor blocks a
//        direct human vocalize request because vocalize_enabled is OFF.
//        Precache on plugin/map start; sound is independent of the existing
//        five-second localized chat/hint cooldown. Preserve TAB preference
//        authority and the existing Vocalize_Disabled chat/hint messages.
// 2.39 - Show a localized chat and hint notice when a player's direct vocalize
//        request is blocked. Throttle repeated notices to avoid chat spam.
// 2.38 - Read automark from TAB (OFF by default). Mark visible matching SI
//        and item targets on actual human callout scenes; no bot orders.
//        Preserve the manual SmartLook path and existing bot callouts.
// 2.37 - Separate mark_commands from vocalize_commands.
// BUILD / UPDATE RULES:
// - Name versioned source releases l4d2_rbs_vocalize_<version>.sp; deploy the compiled plugin as l4d2_rbs_vocalize.smx.
// - Preserve existing Vocalize behavior; TAB is the only membership/preference authority.
// - Read all eleven Vocalize preferences through RBS_TAB_GetPreference. Missing,
//   unavailable or non-member feature toggles are OFF. Glow Time defaults to
//   120 seconds when no member duration preference is available.
// - vocalize_enabled gates direct vocalize commands from active human players
//   through SceneProcessor. Bots, idle-player-controlled bots, and world/plugin
//   initiated vocalizations always pass. Missing preference means OFF.
// - mark_commands gates SmartLook/spray bot orders; vocalize_commands gates
//   voice-directed bot orders (Help, Regroup, Behind). Cancel only orders of
//   the disabled feature; chat, marker visuals and parrot stay independent.
// - automark is a TAB preference (OFF when missing). Queue each newly spawned
//   active Special Infected (Smoker, Boomer, Hunter, Spitter, Jockey, Charger,
//   Tank, Witch and Witch Bride) only when at least one living human survivor
//   has AutoMark ON. Create the shared default-blue bot-style entity marker
//   only when at least one such viewer can currently see the target according
//   to Left4DHooks L4D2_IsVisibleToPlayer, with team_target 0 so the viewer's
//   normal view angle is considered (not a crosshair ray or SmartLook beam).
//   Keep hidden targets pending and retry until visible; stop pending when the
//   target becomes invalid/dies, is marked by a human/bot, all AutoMark viewers
//   turn it OFF, or the round/map ends. Existing human/bot marks are never
//   blocked by this AutoMark-only visibility gate. Bot-style marks, including
//   AutoMark, never create recipient-private arrow sprites. They retain
//   viewer-controlled entity glow and marker light. AutoMark never marks items,
//   waits for vocalizations or issues bot orders. Spawn AutoMark never creates
//   player-owned HP hints. Any confirmed positive damage credited to a living
//   human survivor with AutoMark ON uses the manual SmartLook human visual marker
//   path on that exact living SI/Witch. This includes the human marker color,
//   shared glow/light and recipient-private arrows, plus the shooter's HP
//   tracking. Existing bot-style marks are converted to human marks. Repeated
//   hits on the same active human mark do not rebuild or extend it; expired
//   marks can be renewed. Other shared marks remain intact. Hit marking does
//   not trigger chat, vocalizations, aim traces or bot movement orders. Glow
//   and Mark, Glow Time and HP Hint remain viewer-side.
// - scan_items is a TAB boolean preference (OFF when missing). When ON, Vocalize
//   checks world items every second for that viewer. Every unmarked item within
//   600 units in any direction glows; beyond 600 units, glow every item within
//   the 128-unit corridor around the player's viewing direction, using the same
//   point-to-look-path distance and clear-LOS trace as Vocalize SmartLook. This
//   is wider than SmartLook's 64-unit mark radius, and can include multiple
//   items; walls and blocking entities still prevent visibility. The close-range
//   exclusion always wins: do not radar-glow items within 256 units, so vanilla
//   item glows can take over. Only glow real renderable pickup entities, using
//   the same required m_iGlowType/m_glowColorOverride SendProps as marker glow;
//   skip model-less entities and EF_NODRAW helpers to prevent outline-only
//   glows. Glow is steady, non-flashing, private to that
//   viewer, and uses their Glow Color or default blue. It is independent of
//   Automark and Glow and Mark. The same wider clear-LOS corridor determines
//   whether an item group has been seen for audio discovery: play a reminder
//   for the closest undiscovered group with no item in the viewer's corridor
//   (behind, beside or occluded), with
//   at least 10 seconds between sends per viewer. Seeing any item in a group
//   discovers the whole group and stops its audio reminders. Existing Vocalize
//   item marks also discover their group. Radar glow never creates markers,
//   sprites or marker timers.
// - Glow and Mark is a viewer preference for members, controlling entity glows,
//   marker sprites/world pins and survivor outlines. Members with it OFF see
//   none; members with it ON see marks independently of creator preferences.
//   Non-members may see human item/character marks created with Glow and Mark
//   ON, for the existing 120-second fallback; no bot or world-point marks.
//   PData confirms membership; TAB remains the sole preference authority.
//   Glow Time is also viewer-side:
//   each viewer applies their selected duration (0-600 seconds) to every mark.
//   Scan Items remains a separate, private feature controlled by scan_items.
// - Mark creation is independent of Glow and Mark and Glow Time. Eligible humans
//   can create item, character and world-point marks, and survivor bots can create
//   their supported item/character callout marks. Bot-created entity marks never
//   create arrow sprites, regardless of mark kind; human-created entity/world-point
//   marks retain their normal sprites. Each viewer's Glow Time controls
//   how long they see each mark (0-600 seconds); 0 hides marks for that viewer but
//   never blocks creation. Missing Glow Time keeps the 120-second fallback.
//   Human marks use their selected Glow Color when available; bots/missing colors
//   use default blue.
// - A viewer with Glow and Mark ON sees every other living survivor, including
//   bots, regardless of the target's Glow and Mark setting. Use the target's
//   selected color when available, otherwise the viewer's selected color, then
//   default blue. Black & White white glow overrides selected colors. Never show
//   self-glow; preserve the 250-unit cutoff for standing survivors. Incapacitated
//   survivors bypass it.
// - Entity marks are shared state keyed by entity, not by marker client. Every new
//   mark replaces that entity's color and creation timestamp. Each viewer evaluates
//   that timestamp against their own Glow Time. HP hints remain per-client.
// - Increment PLUGIN_VERSION with each update; keep author "ribs" and description empty.
// - Localize plugin-authored player-facing messages through native SourceMod
//   phrases in translations/l4d2_rbs_vocalize.phrases.txt; use %T per recipient.
//   Keep English source phrases in that file; no embedded multilingual tables,
//   custom language enums or runtime LibreTranslate requests. Keep logs in English.
// - No local preference cookies, membership cache, TAB gesture bridge, ConVars
//   or runtime configuration file. Deliver complete source; do not
//   compile when preparing source-only updates or claim an unverified build.
// - Send localized plugin chat through multicolors CPrintToChatEx so it
//   bypasses RBS Translate usermessage hooks; keep recipient localization.
#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <multicolors>
#include <sceneprocessor>
#include <safeproxy>
#include <left4dhooks>
#include <l4d2_rbs_tab>
#include <l4d2_rbs_pdata>

#define PLUGIN_VERSION "2.74"

#define PREF_VOCALIZE_CHAT "vocalize_chat"
#define PREF_GLOW_AND_MARK "glow_and_mark"
#define PREF_HP_HINT "hp_hint"
#define PREF_GLOW_TIME "glow_time"
#define PREF_GLOW_COLOR "glow_color"
#define PREF_VOCALIZE_PARROT "vocalize_parrot"
#define PREF_VOCALIZE_COMMANDS "vocalize_commands"
#define PREF_MARK_COMMANDS "mark_commands"
#define PREF_AUTOMARK "automark"
#define PREF_VOCALIZE_ENABLED "vocalize_enabled"
#define PREF_SCAN_ITEMS "scan_items"

#define ITEM_SCAN_CHECK_INTERVAL 1.0
#define AUTOMARK_VISIBILITY_CHECK_INTERVAL 1.0 // Retry hidden SI once per second.
#define ITEM_SCAN_MAX_DISTANCE 600.0
#define ITEM_SCAN_GLOW_DISABLE_DISTANCE 256.0
#define ITEM_SCAN_GROUP_RADIUS 160.0
#define ITEM_SCAN_GROUP_MATCH_RADIUS 160.0
#define ITEM_SCAN_AUDIO_COOLDOWN 10.0
#define ITEM_SCAN_MAX_ITEMS 512
#define ITEM_SCAN_MAX_GROUPS 512
#define ITEM_SCAN_SOUND "animation/10_sec_half_beeps.wav"
#define ITEM_SCAN_SOUND_CHANNEL SNDCHAN_ITEM
#define ITEM_SCAN_EF_NODRAW (1 << 5) // Source SDK EF_NODRAW.


// Dedicated Scene Processor initiator for RBS parrot scenes.
#define SCENE_INITIATOR_RBS_PARROT -1213
#define ZOMBIECLASS_TANK 8
#define MAX_TRACKED_ENTITIES 2049

#define BOT_MOVEMENT_ORDER_COOLDOWN 10.0
#define BLOCKED_VOCALIZE_CHAT_COOLDOWN 10.0
#define VOCALIZE_DISABLED_SOUND "ambient/alarms/klaxon1.wav"
#define EMERGENCY_SHOVE_REACH 75.0
#define EMERGENCY_SHOVE_RETRY 0.15
#define EMERGENCY_CLOSE_STEER_RANGE 96.0
#define EMERGENCY_CONTACT_FALLBACK 32.0
#define EMERGENCY_CONTACT_MARGIN 2.0
#define EMERGENCY_CONTACT_HEIGHT 24.0
#define CALLER_GUIDE_STUCK_SECONDS 1.0
#define CALLER_GUIDE_STUCK_AXIS 8.0
#define CALLER_TELEPORT_DAMAGE_IMMUNITY 10.0
#define EMERGENCY_HUMAN_NEAR_BOT_DISTANCE 500.0 // 3D units around the bot.
#define BOT_HASTE_PROP "m_flLaggedMovementValue"
#define ACID_CHECK_INTERVAL 0.1
#define ACID_FALLBACK_RADIUS 165.0
#define ACID_PATCH_RADIUS 72.0
#define ACID_HEIGHT 110.0
#define ACID_SAFE_MARGIN 20.0
#define ACID_DEATH_DURATION 4.0
#define ACID_MAX_ZONES 512
#define ACID_MAX_DEATH_POOLS 32
#define ACID_PROJECTILE_STEP 0.08
#define ACID_PROJECTILE_STEPS 40
#define REVIVE_TANK_RANGE 400.0
#define RESCUE_HOLD_RANGE 425.0

#define SURVIVOR_GLOW_CHECK_INTERVAL 1.0
#define SURVIVOR_GLOW_RANGE 0 // Engine glow max range: 0 = unlimited.
#define SURVIVOR_GLOW_DISABLE_DISTANCE 250.0
#define SURVIVOR_GLOW_BLUE (77 + 102 * 256 + 255 * 65536)
#define SURVIVOR_GLOW_WHITE 16777215
#define NONMEMBER_MARKER_DURATION_SECONDS 120.0
#define MAX_GLOW_TIME_SECONDS 600.0

// Ordered SmartLook target classes; zero means no entity target.
#define SPOT_PRIORITY_NONE 0
#define SPOT_PRIORITY_COMMON 1
#define SPOT_PRIORITY_ITEM 2
#define SPOT_PRIORITY_SI 3

enum VocalPhrase
{
    PHRASE_NONE = 0,
    PHRASE_THANKS,
    PHRASE_NICE_SHOT,
    PHRASE_SORRY,
    PHRASE_ASK_READY,
    PHRASE_READY,
    PHRASE_WAIT,
    PHRASE_BEHIND,
    PHRASE_CLEAR,
    PHRASE_WELCOME,
    PHRASE_COMING,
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
    PHRASE_RUN,
    PHRASE_GO,
    PHRASE_HEAL_OTHER,
    PHRASE_WARN_CAREFUL,
    PHRASE_WARN_TANK,
    PHRASE_WARN_CHARGER,
    PHRASE_WARN_JOCKEY,
    PHRASE_WARN_SPITTER,
    PHRASE_WARN_WITCH,
    PHRASE_WARN_SMOKER,
    PHRASE_WARN_HUNTER,
    PHRASE_WARN_BOOMER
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
    BotPositionGuide_ComeToCaller,
    BotPositionGuide_ApproachInfected,
    BotPositionGuide_EmergencyHelp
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

enum BotSpotKind
{
    BotSpot_None = 0,
    BotSpot_Ammo,
    BotSpot_ExplosiveAmmo,
    BotSpot_IncendiaryAmmo,
    BotSpot_LaserSights,
    BotSpot_FirstAid,
    BotSpot_Pills,
    BotSpot_Grenades,
    BotSpot_Weapons
};

enum MarkerKind
{
    Marker_None = 0,
    Marker_Item,
    Marker_Character,
    Marker_World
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
// Automatic bot SI/item callouts use the shared marker lifecycle; no bot chat.
bool g_bBotVocalizeCallouts = true;
// cos(15 degrees): conservative fallback when the bot is not aiming exactly.
float g_fBotWarningMinAimDot = 0.9659258;
float g_fChatSpamWindow = 10.0;
float g_fTraceDistance = 3000.0;
float g_fTraceHull = 8.0;
float g_fSmartLookProximityRadius = 64.0;
float g_fItemScanLookRadius = 512.0; // Wider than SmartLook's 64-unit look-path radius.
float g_fBotItemSearchRadius = 600.0; // Search radius around bots after an empty/world-point Look.
float g_fBotItemSearchLookHoldDuration = 5.0;
float g_fHealthHintInterval = 1.0;
int g_iGlowRange = 0; // Marker glow max range: 0 = unlimited.
int g_iGlowType = 3;
char g_sSpriteModel[PLATFORM_MAX_PATH] = "vgui/icon_download.vmt";
float g_fSpriteHeight = 7.0;
// World-space pin sizing. Nearby markers keep the same small size, while
// distant markers grow roughly in proportion to viewing distance so they stay
// readable on screen, matching the behavior of the old icon_download sprite.
float g_fSpriteMinScale = 8.0;
float g_fSpriteMaxScale = 160.0;
float g_fSpriteScaleDistance = 5000.0;
float g_fSpriteScaleUpdateInterval = 1.0;
// Use env_sprite world-space scaling. With m_bWorldSpaceScale enabled,
// these values are direct world-unit sizes instead of texture multipliers.
float g_fSpriteTextureScale = 1.0;
int g_iSpriteAlpha = 255;
char g_sMarkerLightColor[32] = "95 75 50";
int g_iMarkerLightBrightness = 1;
float g_fMarkerLightDistance = 72.0;


// Human vocalizer phrases and character/world SmartLook announcements use a
// per-player chat timestamp. New item marks bypass it; existing shared item
// marks suppress repeat item announcements. The cooldown never limits markers
// or actual speech; bots do not generate chat.
float g_fNextPlayerChatTime[MAXPLAYERS + 1];
float g_fNextBlockedVocalizeChatAt[MAXPLAYERS + 1];

bool g_bGlowTracked[MAX_TRACKED_ENTITIES];
int g_iGlowEntRef[MAX_TRACKED_ENTITIES];
int g_iGlowOwnerCount[MAX_TRACKED_ENTITIES];

// Personal item-scan state. Audio and glow are private to each viewer.
bool g_bItemScanPreferenceEnabled[MAXPLAYERS + 1];
int g_iItemScanSoundEntityRef[MAXPLAYERS + 1];
int g_iItemScanSoundGroup[MAXPLAYERS + 1];
float g_fItemScanNextSoundTime[MAXPLAYERS + 1];
int g_iItemScanGroupCount[MAXPLAYERS + 1];
float g_fItemScanGroupPositions[MAXPLAYERS + 1][ITEM_SCAN_MAX_GROUPS][3];
bool g_bItemScanGroupFound[MAXPLAYERS + 1][ITEM_SCAN_MAX_GROUPS];
int g_iItemScanGlowEntityRefs[MAXPLAYERS + 1][ITEM_SCAN_MAX_ITEMS];
int g_iItemScanGlowColors[MAXPLAYERS + 1][ITEM_SCAN_MAX_ITEMS];
int g_iItemScanGlowCount[MAXPLAYERS + 1];
Handle g_hItemScanTimer = null;

// Each marker sprite is private to exactly one human client.
int g_iPrivateSpriteRecipient[MAX_TRACKED_ENTITIES];
int g_iPrivateSpriteEntRef[MAX_TRACKED_ENTITIES];
bool g_bPrivateSpriteDistanceScaled[MAX_TRACKED_ENTITIES];
// Human-created item and SI marks create recipient-private sprites with distance
// scaling. Bot-created entity marks suppress these sprites for every mark kind.

// Entity marker state is indexed directly by target entity index. The shared
// color, origin classification and creation timestamp belong to the marked entity.
int g_iSharedMarkerTargetRef[MAX_TRACKED_ENTITIES];
int g_iSharedMarkerSpriteRef[MAX_TRACKED_ENTITIES][MAXPLAYERS + 1];
int g_iSharedMarkerLightRef[MAX_TRACKED_ENTITIES];
int g_iSharedMarkerGlowRef[MAX_TRACKED_ENTITIES];
int g_iSharedMarkerColor[MAX_TRACKED_ENTITIES];
MarkerKind g_iSharedMarkerKind[MAX_TRACKED_ENTITIES];
bool g_bSharedMarkerBotCreated[MAX_TRACKED_ENTITIES];
bool g_bSharedMarkerPublicToNonmembers[MAX_TRACKED_ENTITIES];
float g_fSharedMarkerCreatedAt[MAX_TRACKED_ENTITIES];
// Positive visual key = owner-specific world point; negative key = entity index.
int g_iVisualMarkerKey[MAX_TRACKED_ENTITIES];
// World-point markers have no entity identity and retain owner-specific visuals.
int g_iClientMarkerSpriteRef[MAXPLAYERS + 1][MAXPLAYERS + 1];
int g_iClientMarkerLightRef[MAXPLAYERS + 1];
int g_iClientMarkerGeneration[MAXPLAYERS + 1];
float g_fClientMarkerCreatedAt[MAXPLAYERS + 1]; // World-point marker creation time.
MarkerKind g_iMarkerKind[MAXPLAYERS + 1];
int g_iMarkerTargetRef[MAXPLAYERS + 1]; // Per-client HP hint/guide target.
int g_iMarkerItemCount[MAXPLAYERS + 1]; // -1 = no finite stock counter.
float g_fMarkerWorldPosition[MAXPLAYERS + 1][3]; // Static world-point position.
bool g_bMarkerHealthHintShown[MAXPLAYERS + 1]; // Live private hint to clear on removal.
char g_sMarkerHealthPhrase[MAXPLAYERS + 1][64]; // Cache the SI name before death.
bool g_bHealthTargetDead[MAXPLAYERS + 1];
// TAB is the only preference and membership authority. These values are
// cache snapshots used only to detect preference changes for visual refreshes.
bool g_bVisualPreferenceCacheReady[MAXPLAYERS + 1];
int g_iCachedGlowTimeMinutes[MAXPLAYERS + 1];
bool g_bCachedTeamGlow[MAXPLAYERS + 1];
bool g_bCachedVocalizeCommands[MAXPLAYERS + 1];
bool g_bCachedMarkCommands[MAXPLAYERS + 1];
char g_sCachedGlowColor[MAXPLAYERS + 1][16];

bool g_bSurvivorGlowApplied[MAXPLAYERS + 1][MAXPLAYERS + 1];
int g_iSurvivorGlowColor[MAXPLAYERS + 1][MAXPLAYERS + 1];
int g_iSurvivorGlowRange[MAXPLAYERS + 1][MAXPLAYERS + 1];
float g_fNextSurvivorGlowCheck[MAXPLAYERS + 1];
bool g_bMarkerRoundEnded;
bool g_bVocalMapActive;
float g_fNextBotMovementOrderAt;
float g_fTeleportDamageImmunityUntil[MAXPLAYERS + 1];
ConVar g_cvVocalGravity = null;
float g_fNextAcidCheck;
float g_fNextAutomaticSIMarkCheckAt;
int g_iAutomaticSIMarkPendingRef[MAX_TRACKED_ENTITIES];
int g_iAutomaticSIMarkPendingCount;
bool g_bAutoMarkVisibilityNativeWarningLogged;
int g_iZoneCount;
float g_fZoneOrigin[ACID_MAX_ZONES][3];
float g_fZoneRadius[ACID_MAX_ZONES];
float g_fDeathOrigin[ACID_MAX_DEATH_POOLS][3];
float g_fDeathExpiry[ACID_MAX_DEATH_POOLS];

// Migrated RBS Bots vocalization guide state. The guide engine now lives
// entirely in Vocalize; no RBS Bots native or plugin is required.
#define DAMAGE_SLASH_FLAG       (1 << 2)
#define DAMAGE_BUCKSHOT_FLAG    (1 << 29)
#define DAMAGE_CLUB_FLAG        (1 << 7)

bool g_bVocalSafetyYield[MAXPLAYERS + 1];
float g_fRegroupAckDelay = 0.50;
float g_fRegroupArrivalVoiceGrace = 3.0;
float g_fBotHasteMultiplier = 1.60;
float g_fRegroupAckAt[MAXPLAYERS + 1];
float g_fRegroupHereAt[MAXPLAYERS + 1];
float g_fRegroupAckIssuedAt[MAXPLAYERS + 1];
float g_fBotHasteOriginal[MAXPLAYERS + 1];
float g_fBotHasteApplied[MAXPLAYERS + 1];
int g_iBotHasteUserId[MAXPLAYERS + 1];
float g_fBotAmmoUseDistance = 96.0;
float g_fSmartLookBotGuideCheckInterval = 0.10;
float g_fSmartLookBotGuideMaxDuration = 60.0;
float g_fSmartLookBotGuideCloseDistance = 96.0;
float g_fInfectedApproachProximityDistance = 256.0;
float g_fBotLookHoldDuration = 0.65;
float g_fSmartLookBotUseConfirmWindow = 0.75;
float g_fBotPositionGuideRefreshInterval = 0.50;

char g_sLookGuideAckVocalize[48] = "PlayerYes";
char g_sLookGuideTargetVocalize[48] = "SmartLook";
char g_sLookGuideEmptyVocalize[48] = "PlayerAreaClear";
char g_sLookGuideFailVocalize[48] = "ResponseSoftDispleasureSwear";
char g_sComeGuideAckVocalize[48] = "PlayerToTheRescue";
char g_sComeGuideTargetVocalize[48] = "PlayerAnswerLostCall";
char g_sComeGuideEmptyVocalize[48] = "PlayerAnswerLostCall";
char g_sComeGuideFailVocalize[48] = "PlayerSorry";

float g_fBotLookUntil[MAXPLAYERS + 1];
float g_fBotLookAngles[MAXPLAYERS + 1][3];
int g_iBotLookUserId[MAXPLAYERS + 1]; // Bot identity, not the caller.
int g_iBotLookVocalCallerUserId[MAXPLAYERS + 1]; // Standalone Behind order.
int g_iSmartLookGuideGeneration[MAXPLAYERS + 1];
int g_iSmartLookGuideOwnerUserId[MAXPLAYERS + 1];
int g_iSmartLookGuideOwnerMarkerGeneration[MAXPLAYERS + 1];
bool g_bGuideDetachedFromMarker[MAXPLAYERS + 1];
int g_iGuideItemCount[MAXPLAYERS + 1];
int g_iSmartLookGuideTargetRef[MAXPLAYERS + 1];
float g_fSmartLookGuideWorldPosition[MAXPLAYERS + 1][3];
float g_fSmartLookGuideStartTime[MAXPLAYERS + 1];
float g_fBotPositionGuideNextRefresh[MAXPLAYERS + 1];
SmartLookGuidePhase g_iSmartLookGuidePhase[MAXPLAYERS + 1];
BotPositionGuidePurpose g_iBotPositionGuidePurpose[MAXPLAYERS + 1];
float g_fEmergencyGuideUntil[MAXPLAYERS + 1];
float g_fEmergencyNextShoveAt[MAXPLAYERS + 1];
bool g_bEmergencyCallEndCheckDone[MAXPLAYERS + 1];
bool g_bSmartLookGuideWaitForCallerVocalize[MAXPLAYERS + 1];
bool g_bSmartLookGuideCommandActive[MAXPLAYERS + 1];
bool g_bCallerGuideStuckSample[MAXPLAYERS + 1];
float g_fCallerGuideStuckOrigin[MAXPLAYERS + 1][3];
float g_fCallerGuideStuckSince[MAXPLAYERS + 1];
bool g_bSmartLookForceUseActive[MAXPLAYERS + 1];
UsefulItem g_iBotItemUsePending[MAXPLAYERS + 1];
float g_fSmartLookLastUseCommandAt[MAXPLAYERS + 1];
float g_fSmartLookUseResultDeadline[MAXPLAYERS + 1];
int g_iBotItemSearchTargetRef[MAXPLAYERS + 1];
bool g_bBotItemSearchLookPending[MAXPLAYERS + 1];
bool g_bBotItemSearchSceneStarted[MAXPLAYERS + 1];
float g_fBotItemSearchSceneDeadline[MAXPLAYERS + 1];
bool g_bBotPositionGuideIgnoreNextEndScene[MAXPLAYERS + 1];
char g_sBotPositionGuideAck[MAXPLAYERS + 1][48];
char g_sBotPositionGuideTargetSuccess[MAXPLAYERS + 1][48];
char g_sBotPositionGuideEmptySuccess[MAXPLAYERS + 1][48];
char g_sBotPositionGuideFailure[MAXPLAYERS + 1][48];

public Action Command_VocalizeDebug(int client, int args);

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
    MarkNativeAsOptional("RBS_TAB_GetPreference");
    MarkNativeAsOptional("RBSPData_IsMember");
    return APLRes_Success;
}

public void OnPluginStart()
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    LoadTranslations("l4d2_rbs_vocalize.phrases");
    PrecacheSound(VOCALIZE_DISABLED_SOUND, true);
    PrecacheItemScanSound();
    ResetAllItemScanClients();
    g_cvVocalGravity = FindConVar("sv_gravity");

    RegAdminCmd(
        "l4d2_rbs_vocalize",
        Command_VocalizeDebug,
        ADMFLAG_ROOT,
        "Toggle RBS vocalize debug output."
    );

    AddCommandListener(Command_Vocalize, "vocalize");
    HookEvent("tank_killed", Event_HealthTankKilled, EventHookMode_Post);
    HookEvent("witch_killed", Event_MarkedWitchKilled, EventHookMode_Post);
    HookEvent("round_end", Event_HealthRoundEnd, EventHookMode_Post);
    HookEvent("round_start", Event_HealthRoundStart, EventHookMode_Post);

    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerReset, EventHookMode_Post);
    HookEvent("player_team", Event_PlayerReset, EventHookMode_Post);
    HookEvent("player_hurt", Event_PlayerHurt, EventHookMode_Post);
    HookEvent("weapon_fire", Event_GuideWeaponFire, EventHookMode_Post);
    HookEvent("player_use", Event_PlayerUse, EventHookMode_Post);
    HookEvent("success_checkpoint_button_used", Event_CheckpointButtonUsed, EventHookMode_Post);
    HookEvent("create_panic_event", Event_CreatePanicEvent, EventHookMode_Post);
    HookEvent("player_incapacitated", Event_HumanRescuePriority, EventHookMode_Post);
    HookEvent("player_ledge_grab", Event_HumanRescuePriority, EventHookMode_Post);

    HookEntityOutput("func_button", "OnPressed", Output_ProgressionActivated);
    HookEntityOutput("func_button_timed", "OnPressed", Output_ProgressionActivated);
    HookEntityOutput("func_button_timed", "OnTimeUp", Output_ProgressionActivated);
    HookEntityOutput("func_rot_button", "OnPressed", Output_ProgressionActivated);
    HookEntityOutput("momentary_rot_button", "OnFullyOpen", Output_ProgressionActivated);
    HookEntityOutput("point_prop_use_target", "OnUseFinished", Output_ProgressionActivated);

    g_bVocalMapActive = true;
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client))
        {
            OnClientPutInServer(client);
        }
    }

    // Late-load support: OnEntityCreated handles future Witch entities.
    HookExistingAutoMarkWitches("witch");
    HookExistingAutoMarkWitches("witch_bride");

    CreateTimer(g_fHealthHintInterval, Timer_RefreshMarkerHealth, _, TIMER_REPEAT);
    StartItemScanTimer();
    CreateTimer(
        g_fSpriteScaleUpdateInterval,
        Timer_UpdatePrivateSpriteScales,
        _,
        TIMER_REPEAT
    );
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (StrEqual(classname, "spitter_projectile") || StrEqual(classname, "insect_swarm"))
    {
        SDKHook(entity, SDKHook_SpawnPost, OnAcidSpawned);
    }
    else if (StrEqual(classname, "witch") || StrEqual(classname, "witch_bride"))
    {
        SDKHook(entity, SDKHook_OnTakeDamagePost, OnAutoMarkWitchTakeDamagePost);
    }
}

void HookExistingAutoMarkWitches(const char[] classname)
{
    int entity = -1;
    while ((entity = FindEntityByClassname(entity, classname)) != -1)
    {
        SDKHook(entity, SDKHook_OnTakeDamagePost, OnAutoMarkWitchTakeDamagePost);
    }
}

public void OnAutoMarkWitchTakeDamagePost(
    int victim, int attacker, int inflictor, float damage, int damageType)
{
    // Accept all positive damage types; the shared selector validates the attacker.
    if (damage > 0.0)
    {
        SelectAutoMarkHitTarget(attacker, victim);
    }
}

public void OnAcidSpawned(int entity)
{
    g_fNextAcidCheck = 0.0;
}

public void OnGameFrame()
{
    if (!g_bVocalMapActive || g_bMarkerRoundEnded) return;

    float now = GetGameTime();
    if (now >= g_fNextAutomaticSIMarkCheckAt)
    {
        g_fNextAutomaticSIMarkCheckAt = now + AUTOMARK_VISIBILITY_CHECK_INTERVAL;
        MaintainPendingAutomaticSIMarks();
    }

    if (now < g_fNextAcidCheck) return;

    g_fNextAcidCheck = now + ACID_CHECK_INTERVAL;
    BuildAcidZones(now);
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
    if (!IsSurvivorBotClient(client) || g_bMarkerRoundEnded)
    {
        return Plugin_Continue;
    }

    float now = GetGameTime();
    bool hasVocalizeControl = g_iSmartLookGuidePhase[client] != SmartLookGuide_None
        || g_bSmartLookGuideCommandActive[client]
        || g_bSmartLookForceUseActive[client]
        || g_iBotItemUsePending[client] != ITEM_NONE
        || g_fBotLookUntil[client] > now;

    if (!hasVocalizeControl)
    {
        return Plugin_Continue;
    }

    int guideOwner = GetClientOfUserId(g_iSmartLookGuideOwnerUserId[client]);
    if (guideOwner > 0
        && !IsGuideCommandEnabled(guideOwner, g_iBotPositionGuidePurpose[client]))
    {
        StopBotPositionGuide(client, true, true);
        g_iBotItemUsePending[client] = ITEM_NONE;
        return Plugin_Continue;
    }

    // Behind is a standalone voice order, not a SmartLook position guide.
    // Do not use the bot's own userid as the preference owner (parrot look
    // has no command preference owner and remains independently controlled).
    int lookCallerUserId = g_iBotLookVocalCallerUserId[client];
    if (lookCallerUserId > 0 && g_fBotLookUntil[client] > now
        && !GetVocalizeBooleanPreference(GetClientOfUserId(lookCallerUserId), PREF_VOCALIZE_COMMANDS))
    {
        ClearBotLook(client);
    }

    if (VocalRescueHasPriority())
    {
        ClearAllVocalGuideInput();
        return Plugin_Continue;
    }

    if (!CanMoveBot(client))
    {
        YieldVocalGuideToSafety(client);
        return Plugin_Continue;
    }

    g_bVocalSafetyYield[client] = false;

    return ApplyVocalGuideInput(client, buttons, vel, angles)
        ? Plugin_Changed : Plugin_Continue;
}

// Only deployed ammo and actual upgrade piles; never pick up boxed packs.


// Only a real deployed ammo/upgrade entity selected by the player's guide
// can request a pickup. Boxed packs share UsefulItem values but are excluded.


// Ordinary guides keep their original arrival threshold. Ammo and deployed
// upgrades must also be visible and within eye-to-item USE range before release.
// Infected guides use only their separate nearby-infected distance + LOS handoff.


// One nearby-pile search and one normal USE command; no movement or retries.


public void OnPluginEnd()
{
    ResetAllItemScanClients();
    StopItemScanTimer();
    ClearAllVocalGuideInput();
    for (int client = 1; client <= MaxClients; client++)
    {
        ClearClientMarker(client);
    }
    for (int viewer = 1; viewer <= MaxClients; viewer++)
    {
        ClearMarkerGlowVisibilityOverridesForViewer(viewer);
        ClearSurvivorGlowsForViewer(viewer);
    }
}

public void OnMapStart()
{
    PrecacheSound(VOCALIZE_DISABLED_SOUND, true);
    PrecacheItemScanSound();
    ResetAllItemScanClients();
    StartItemScanTimer();
    g_bVocalMapActive = true;
    g_bMarkerRoundEnded = false;
    ResetPendingAutomaticSIMarks();
    g_fNextAcidCheck = 0.0;
    g_fNextBotMovementOrderAt = 0.0;
    ClearAllVocalGuideInput();
    ResetMarkerTracking();
    ResetAllPlayerChatCooldowns();

    // The stock download icon is supplied by the game; no custom files need
    // to be added to the downloads table.
    if (g_sSpriteModel[0] != '\0' && !IsModelPrecached(g_sSpriteModel))
    {
        PrecacheModel(g_sSpriteModel, true);
    }
}

public void OnMapEnd()
{
    ResetAllItemScanClients();
    StopItemScanTimer();
    g_bVocalMapActive = false;
    g_bMarkerRoundEnded = true;
    ClearAllVocalGuideInput();
    ClearAllMarkers();
    ResetAllMarkerGlowRuntime();
}

public void OnClientPutInServer(int client)
{
    ResetItemScanClient(client);
    g_fNextBlockedVocalizeChatAt[client] = 0.0;
    g_bHealthTargetDead[client] = false;
    g_fClientMarkerCreatedAt[client] = 0.0;
    g_iCachedGlowTimeMinutes[client] = -1;
    g_fNextSurvivorGlowCheck[client] = 0.0;
    g_bVisualPreferenceCacheReady[client] = false;
    ClearSurvivorGlowsForViewer(client);
    ClearMarkerGlowVisibilityOverridesForViewer(client);
    ResetVocalGuideClient(client);
    SDKHook(client, SDKHook_WeaponEquipPost, OnMarkedWeaponEquipped);
    SDKHook(client, SDKHook_OnTakeDamage, OnVocalGuideTakeDamage);
    RefreshClientVocalizeVisualPreferences(client);
    EnsureExistingMarkerVisualsForRecipient(client);
}

public void OnMarkedWeaponEquipped(int client, int weapon)
{
    VocalGuideWeaponEquipped(client, weapon);
    if (!IsClientInGame(client) || GetClientTeam(client) != 2
        || !IsUsableEntity(weapon))
    {
        return;
    }

    int targetRef = EntIndexToEntRef(weapon);

    for (int owner = 1; owner <= MaxClients; owner++)
    {
        if (g_iMarkerKind[owner] == Marker_Item
            && g_iMarkerTargetRef[owner] == targetRef)
        {
            ClearClientMarker(owner);
        }
    }

    // Match the marker pickup path: this exact entity is no longer a world
    // pickup, so remove its private radar glow for every enabled viewer.
    // Run after marker cleanup so only a still-valid shared marker can restore
    // its own glow when the radar override is removed.
    ClearItemScanGlowForEntity(targetRef);
    ClearItemScanGlowForCarriedEntities();
}

public void OnClientDisconnect(int client)
{
    ResetItemScanClient(client);
    ResetVocalGuideClient(client);
    ClearSurvivorGlowsForViewer(client);
    RemoveSurvivorGlowsForTarget(client);
    ClearMarkerGlowVisibilityOverridesForViewer(client);
    ClearClientMarkersForTarget(client);
    ClearClientMarker(client);
    g_bHealthTargetDead[client] = false;
    g_bVisualPreferenceCacheReady[client] = false;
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
        || !IsClientInGame(actor))
    {
        return 0;
    }

    // Human vocalizations no longer trigger AutoMark. Automatic SI marks are
    // created by the spawn/materialization callbacks below; the bot scene path
    // remains unchanged.
    if (!IsFakeClient(actor))
    {
        return 0;
    }

    // Log actual bot scene starts, including automatic engine speech and
    // plugin-driven scenes, before any guide-specific filtering or returns.
    // Automatic scenes may have no vocalize concept; the VCD identifies them.
    char vocalize[160];
    char sceneFile[PLATFORM_MAX_PATH];
    GetSceneVocalize(scene, vocalize, sizeof(vocalize));
    GetSceneFile(scene, sceneFile, sizeof(sceneFile));
    if (g_bDebug)
    {
        DebugLog("Bot vocalize from %N: concept=[%s] scene=[%s]",
            actor,
            vocalize[0] != '\0' ? vocalize : "unknown/automatic",
            sceneFile[0] != '\0' ? sceneFile : "unknown");
    }

    // Keep the existing position-guide behavior restricted to survivors.
    if (GetClientTeam(actor) != 2)
    {
        return 0;
    }

    // Parrot and haste replies are voice-only. Keep scene debug above, but skip all
    // chat/marker processing and guide-speech cancellation for this echo.
    // The tag belongs to the scene, not a pending per-bot flag, so a failed
    // echo or overlapping natural scene cannot consume an exemption.
    if (GetSceneInitiator(scene) == SCENE_INITIATOR_RBS_PARROT)
    {
        return 0;
    }

    bool itemSearchCallout =
        GetSceneInitiator(scene) == SCENE_INITIATOR_PLUGIN
        && g_bBotItemSearchLookPending[actor]
        && GetGameTime() <= g_fBotItemSearchSceneDeadline[actor]
        && IsSmartLookCommand(vocalize);

    if (itemSearchCallout)
    {
        g_bBotItemSearchSceneStarted[actor] = true;
    }

    HandleBotPositionGuideSceneStart(scene, actor);

    // Observe the actual speech once, not the raw command (which may never play).
    // The empty/world-point Look sweep marks only from this SmartLook scene.
    if (g_bBotVocalizeCallouts && IsHealthSurvivor(actor))
    {
        HandleBotSceneCallout(actor, vocalize, sceneFile, itemSearchCallout);
    }

    return 0;
}


// AutoMark is a team-shared spawn response, not a player callout. Because the
// mark has no human creator, any living human survivor with the TAB AutoMark
// preference enabled can qualify it, but only while the SI is actually visible
// to that viewer in the game's normal view.
bool IsAutomaticSIMarkingEnabled()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsRealInGameClient(client)
            && IsHealthSurvivor(client)
            && GetVocalizeBooleanPreference(client, PREF_AUTOMARK))
        {
            return true;
        }
    }

    return false;
}

bool IsAutoMarkVisibilityNativeAvailable()
{
    if (GetFeatureStatus(FeatureType_Native, "L4D2_IsVisibleToPlayer")
        == FeatureStatus_Available)
    {
        return true;
    }

    if (!g_bAutoMarkVisibilityNativeWarningLogged)
    {
        LogError("[RBS VOCALIZE] AutoMark visibility requires Left4DHooks native L4D2_IsVisibleToPlayer.");
        g_bAutoMarkVisibilityNativeWarningLogged = true;
    }

    return false;
}

bool HasAutomaticSIMarkViewerLOS(int target)
{
    if (!IsAutoMarkVisibilityNativeAvailable())
    {
        return false;
    }

    float targetPosition[3];
    if (!GetEntityAimPosition(target, targetPosition))
    {
        return false;
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsRealInGameClient(client)
            || !IsHealthSurvivor(client)
            || !GetVocalizeBooleanPreference(client, PREF_AUTOMARK))
        {
            continue;
        }

        // team_target 0 tells the engine to consider this viewer's normal
        // viewing angle as well as visibility. This is not a crosshair ray.
        // NavArea 0 lets Left4DHooks resolve the target's nearest nav area.
        if (L4D2_IsVisibleToPlayer(client, 2, 0, 0, targetPosition))
        {
            return true;
        }
    }

    return false;
}

void SetAutomaticSIMarkPending(int target, int targetRef)
{
    if (target <= 0 || target >= MAX_TRACKED_ENTITIES)
    {
        return;
    }

    int existingRef = g_iAutomaticSIMarkPendingRef[target];
    if (existingRef == targetRef)
    {
        return;
    }

    if (existingRef != 0 && existingRef != INVALID_ENT_REFERENCE
        && g_iAutomaticSIMarkPendingCount > 0)
    {
        g_iAutomaticSIMarkPendingCount--;
    }

    g_iAutomaticSIMarkPendingRef[target] = targetRef;
    g_iAutomaticSIMarkPendingCount++;
}

void ClearAutomaticSIMarkPending(int target, int expectedRef = 0)
{
    if (target <= 0 || target >= MAX_TRACKED_ENTITIES)
    {
        return;
    }

    int existingRef = g_iAutomaticSIMarkPendingRef[target];
    if (existingRef == 0 || existingRef == INVALID_ENT_REFERENCE
        || (expectedRef != 0 && existingRef != expectedRef))
    {
        return;
    }

    g_iAutomaticSIMarkPendingRef[target] = INVALID_ENT_REFERENCE;
    if (g_iAutomaticSIMarkPendingCount > 0)
    {
        g_iAutomaticSIMarkPendingCount--;
    }
}

void ResetPendingAutomaticSIMarks()
{
    for (int target = 0; target < MAX_TRACKED_ENTITIES; target++)
    {
        g_iAutomaticSIMarkPendingRef[target] = INVALID_ENT_REFERENCE;
    }

    g_iAutomaticSIMarkPendingCount = 0;
    g_fNextAutomaticSIMarkCheckAt = 0.0;
}

void QueueAutomaticSIMark(int target)
{
    if (!g_bVocalMapActive || g_bMarkerRoundEnded
        || !IsAutomaticSIMarkingEnabled()
        || !IsAutoMarkVisibilityNativeAvailable()
        || !IsUsableEntity(target)
        || target >= MAX_TRACKED_ENTITIES)
    {
        return;
    }

    int targetRef = EntIndexToEntRef(target);
    if (targetRef == INVALID_ENT_REFERENCE || targetRef == 0)
    {
        return;
    }

    // A manual or bot mark already satisfies the shared-marker requirement.
    if (FindSharedMarkerSlot(targetRef) > 0)
    {
        return;
    }

    SetAutomaticSIMarkPending(target, targetRef);

    // Check on the next frame after the new SI has its final class/life state.
    // If it is hidden, the visibility maintenance below keeps it pending.
    RequestFrame(Frame_CreateAutomaticSIMark, targetRef);
}

bool TryCreateAutomaticSIMark(int targetRef)
{
    int target = EntRefToEntIndex(targetRef);
    if (target <= 0 || target >= MAX_TRACKED_ENTITIES
        || g_iAutomaticSIMarkPendingRef[target] != targetRef
        || !g_bVocalMapActive || g_bMarkerRoundEnded
        || !IsUsableEntity(target))
    {
        if (target > 0 && target < MAX_TRACKED_ENTITIES)
        {
            ClearAutomaticSIMarkPending(target, targetRef);
        }
        return false;
    }

    if (!IsAutomaticSIMarkingEnabled())
    {
        ClearAutomaticSIMarkPending(target, targetRef);
        return false;
    }

    char specialName[32];
    if (!GetSpecialInfectedName(target, specialName, sizeof(specialName)))
    {
        ClearAutomaticSIMarkPending(target, targetRef);
        return false;
    }

    // If a human or bot marks this SI while it is hidden, keep that normal
    // shared mark and stop AutoMark from replacing or duplicating it.
    if (FindSharedMarkerSlot(targetRef) > 0)
    {
        ClearAutomaticSIMarkPending(target, targetRef);
        return false;
    }

    if (!HasAutomaticSIMarkViewerLOS(target))
    {
        return false;
    }

    // Owner 0 deliberately selects the default bot-blue color. This creates
    // only shared entity state on spawn: no human owns this mark, receives
    // an HP hint from spawning alone, or gets a bot movement order.
    UpdateSharedEntityMarker(0, targetRef, Marker_Character);
    ClearAutomaticSIMarkPending(target, targetRef);
    DebugLog("AutoMark: visible SI target=%d class=%s (shared bot-style marker).",
        target, specialName);
    return true;
}

public void Frame_CreateAutomaticSIMark(any targetRef)
{
    TryCreateAutomaticSIMark(targetRef);
}

void MaintainPendingAutomaticSIMarks()
{
    if (g_iAutomaticSIMarkPendingCount <= 0)
    {
        return;
    }

    if (!IsAutomaticSIMarkingEnabled())
    {
        ResetPendingAutomaticSIMarks();
        return;
    }

    for (int target = 1; target < MAX_TRACKED_ENTITIES; target++)
    {
        int targetRef = g_iAutomaticSIMarkPendingRef[target];
        if (targetRef == 0 || targetRef == INVALID_ENT_REFERENCE)
        {
            continue;
        }

        int resolvedTarget = EntRefToEntIndex(targetRef);
        if (resolvedTarget != target || !IsUsableEntity(resolvedTarget))
        {
            ClearAutomaticSIMarkPending(target, targetRef);
            continue;
        }

        TryCreateAutomaticSIMark(targetRef);
    }
}


// Left4DHooks covers director-spawned bot SI, player SI materializing from
// ghost mode, Tanks, and both Witch entity types. player_spawn below is an
// additional catch for direct non-ghost player spawns; duplicate callbacks are
// harmless because Frame_CreateAutomaticSIMark ignores an existing mark.
public void L4D_OnSpawnSpecial_Post(
    int client,
    int zombieClass,
    const float vecPos[3],
    const float vecAng[3]
)
{
    QueueAutomaticSIMark(client);
}

public void L4D_OnSpawnTank_Post(
    int client,
    const float vecPos[3],
    const float vecAng[3]
)
{
    QueueAutomaticSIMark(client);
}

public void L4D_OnMaterializeFromGhost(int client)
{
    QueueAutomaticSIMark(client);
}

public void L4D_OnSpawnWitch_Post(
    int entity,
    const float vecPos[3],
    const float vecAng[3]
)
{
    QueueAutomaticSIMark(entity);
}

public void L4D2_OnSpawnWitchBride_Post(
    int entity,
    const float vecPos[3],
    const float vecAng[3]
)
{
    QueueAutomaticSIMark(entity);
}


// Bot SI and item callouts are visual only. Never route these through manual SmartLook,
// which can recruit other bots, trigger USE, and grant private HP hints.
bool IsVocalMarkerOwner(int owner)
{
    return (IsRealInGameClient(owner)
            && IsEntityMarkingEnabled(owner))
        || (IsSurvivorBotClient(owner) && IsHealthSurvivor(owner));
}

void GetBotWarningInfectedName(VocalPhrase phrase, char[] name, int maxLength)
{
    name[0] = '\0';
    switch (phrase)
    {
        case PHRASE_WARN_TANK: strcopy(name, maxLength, "Tank");
        case PHRASE_WARN_CHARGER: strcopy(name, maxLength, "Charger");
        case PHRASE_WARN_JOCKEY: strcopy(name, maxLength, "Jockey");
        case PHRASE_WARN_SPITTER: strcopy(name, maxLength, "Spitter");
        case PHRASE_WARN_WITCH: strcopy(name, maxLength, "Witch");
        case PHRASE_WARN_SMOKER: strcopy(name, maxLength, "Smoker");
        case PHRASE_WARN_HUNTER: strcopy(name, maxLength, "Hunter");
        case PHRASE_WARN_BOOMER: strcopy(name, maxLength, "Boomer");
    }
}

bool IsBotWarningTarget(int target, const char[] expected)
{
    char actual[32];
    return IsUsableEntity(target)
        && GetSpecialInfectedName(target, actual, sizeof(actual))
        && StrEqual(actual, expected);
}

BotSpotKind GetBotSpotKind(const char[] concept, const char[] sceneBase)
{
    // Prefer specific upgrade scenes before a generic ammo concept.
    if (StrContains(sceneBase, "explosiveammo", false) == 0
        || StrContains(sceneBase, "spotexplosiveammo", false) == 0) return BotSpot_ExplosiveAmmo;
    if (StrContains(sceneBase, "incendammo", false) == 0
        || StrContains(sceneBase, "incendiaryammo", false) == 0
        || StrContains(sceneBase, "spotincendiaryammo", false) == 0) return BotSpot_IncendiaryAmmo;
    if (StrContains(sceneBase, "lasersight", false) == 0
        || StrContains(sceneBase, "spotlasersight", false) == 0) return BotSpot_LaserSights;

    // Concept aliases also cover plugin-driven speech with no usable scene name.
    // Strip the plugin's iMT_ prefix once, then use the normalized token for
    // every category so prefixed and native concepts behave identically.
    char token[160];
    if (StrContains(concept, "iMT_", false) == 0)
        strcopy(token, sizeof(token), concept[4]);
    else strcopy(token, sizeof(token), concept);

    if (CommandStartsWith(token, "PlayerExplosiveAmmo")
        || CommandStartsWith(token, "PlayerSpotExplosiveAmmo")) return BotSpot_ExplosiveAmmo;
    if (CommandStartsWith(token, "PlayerIncendAmmo")
        || CommandStartsWith(token, "PlayerIncendiaryAmmo")
        || CommandStartsWith(token, "PlayerSpotIncendiaryAmmo")) return BotSpot_IncendiaryAmmo;
    if (CommandStartsWith(token, "PlayerLaserSight")
        || CommandStartsWith(token, "PlayerLaserSights")
        || CommandStartsWith(token, "PlayerSpotLaserSight")
        || CommandStartsWith(token, "PlayerSpotLaserSights")) return BotSpot_LaserSights;

    if (StrContains(sceneBase, "spotammo", false) == 0
        || CommandStartsWith(token, "PlayerSpotAmmo")) return BotSpot_Ammo;
    if (StrContains(sceneBase, "spotfirstaid", false) == 0
        || CommandStartsWith(token, "PlayerSpotFirstAid")) return BotSpot_FirstAid;
    if (StrContains(sceneBase, "spotpills", false) == 0
        || CommandStartsWith(token, "PlayerSpotPills")) return BotSpot_Pills;
    if (StrContains(sceneBase, "spotgrenade", false) == 0
        || CommandStartsWith(token, "PlayerSpotGrenade")) return BotSpot_Grenades;
    if (StrContains(sceneBase, "spotweapon", false) == 0
        || StrContains(sceneBase, "spot_weapon", false) == 0
        || StrContains(sceneBase, "player_spot_weapon", false) == 0
        || CommandStartsWith(token, "PlayerSpotWeapon")
        || CommandStartsWith(token, "PlayerSpotWeapons")) return BotSpot_Weapons;
    return BotSpot_None;
}

int FindBotCalloutTarget(int bot, const char[] expected)
{
    int direct = -1;
    float hitPosition[3], hitNormal[3];
    TraceLookRay(bot, direct, hitPosition, hitNormal);
    int candidates[3];
    candidates[0] = direct;
    candidates[1] = GetClientAimTarget(bot, false);
    candidates[2] = TraceLookHull(bot);
    float eye[3], angles[3], forwardVec[3], pos[3];
    GetClientEyePosition(bot, eye);
    for (int i = 0; i < sizeof(candidates); i++)
    {
        int target = candidates[i];
        if (!IsBotWarningTarget(target, expected)
            || !GetEntityAimPosition(target, pos)
            || GetVectorDistance(eye, pos) > g_fTraceDistance)
        {
            continue;
        }
        if (i == 0 || HasClearSmartLookViewToEntity(bot, target, SPOT_PRIORITY_SI)) return target;
    }

    // Engine scenes may start a little after the AI first noticed its target.
    // Search only the warned infected type in a narrow, unobstructed forward cone.
    GetClientEyeAngles(bot, angles);
    GetAngleVectors(angles, forwardVec, NULL_VECTOR, NULL_VECTOR);
    int best = -1;
    float bestDot = g_fBotWarningMinAimDot;
    float bestDistance = g_fTraceDistance;
    bool nonClient = StrEqual(expected, "Witch");
    int first = nonClient ? MaxClients + 1 : 1;
    int last = nonClient ? GetMaxEntities() - 1 : MaxClients;
    for (int target = first; target <= last; target++)
    {
        if (!IsBotWarningTarget(target, expected) || !GetEntityAimPosition(target, pos)) continue;
        float direction[3];
        MakeVectorFromPoints(eye, pos, direction);
        float distance = GetVectorLength(direction);
        if (distance <= 1.0 || distance > g_fTraceDistance) continue;
        NormalizeVector(direction, direction);
        float dot = GetVectorDotProduct(forwardVec, direction);
        if (dot < g_fBotWarningMinAimDot) continue;
        if (best > 0 && (dot < bestDot - 0.0001
            || (FloatAbs(dot - bestDot) <= 0.0001 && distance >= bestDistance))) continue;
        if (!HasClearSmartLookViewToEntity(bot, target, SPOT_PRIORITY_SI)) continue;
        best = target;
        bestDot = dot;
        bestDistance = distance;
    }
    return best;
}

bool IsBotCalloutItemTarget(int target, BotSpotKind spotKind)
{
    if (target <= MaxClients || !IsUsableEntity(target))
    {
        return false;
    }

    UsefulItem item = GetUsefulItem(target);
    switch (spotKind)
    {
        case BotSpot_Ammo:
            return item == ITEM_AMMO;
        case BotSpot_ExplosiveAmmo:
            return item == ITEM_EXPLOSIVE_AMMO;
        case BotSpot_IncendiaryAmmo:
            return item == ITEM_INCENDIARY_AMMO;
        case BotSpot_LaserSights:
            return item == ITEM_LASER_SIGHTS;
        case BotSpot_FirstAid:
            return item == ITEM_FIRST_AID;
        case BotSpot_Pills:
            return item == ITEM_PAIN_PILLS || item == ITEM_ADRENALINE;
        case BotSpot_Grenades:
            return item == ITEM_MOLOTOV
                || item == ITEM_PIPE_BOMB
                || item == ITEM_BILE_JAR;
        case BotSpot_Weapons:
            return (item >= ITEM_PISTOL && item <= ITEM_CHAINSAW)
                || (item >= ITEM_MELEE && item <= ITEM_TONFA)
                || item == ITEM_MINIGUN
                || item == ITEM_FIFTY_CAL;
    }

    return false;
}

int FindBotCalloutItemTarget(int bot, BotSpotKind spotKind)
{
    int direct = -1;
    float hitPosition[3], hitNormal[3];
    TraceLookRay(bot, direct, hitPosition, hitNormal, SPOT_PRIORITY_ITEM);

    int candidates[3];
    candidates[0] = direct;
    candidates[1] = GetClientAimTarget(bot, false);
    candidates[2] = TraceLookHull(bot, SPOT_PRIORITY_ITEM);

    float eye[3], angles[3], forwardVector[3], position[3];
    GetClientEyePosition(bot, eye);

    // Prefer the bot's exact ray, aim target, and narrow look hull.
    for (int i = 0; i < sizeof(candidates); i++)
    {
        int target = candidates[i];
        if (!IsBotCalloutItemTarget(target, spotKind)
            || !GetEntityAimPosition(target, position)
            || GetVectorDistance(eye, position) > g_fTraceDistance)
        {
            continue;
        }

        if (i == 0 || HasClearSmartLookViewToEntity(bot, target, SPOT_PRIORITY_ITEM))
        {
            return target;
        }
    }

    // Some callout scenes start just after the bot first notices an item.
    // Fall back to the closest matching item in a narrow, unobstructed
    // forward cone, using the same visibility rules as SmartLook.
    GetClientEyeAngles(bot, angles);
    GetAngleVectors(angles, forwardVector, NULL_VECTOR, NULL_VECTOR);

    int best = -1;
    float bestDot = g_fBotWarningMinAimDot;
    float bestDistance = g_fTraceDistance;
    int maximumEntities = GetMaxEntities();

    for (int target = MaxClients + 1; target < maximumEntities; target++)
    {
        if (!IsBotCalloutItemTarget(target, spotKind)
            || !GetEntityAimPosition(target, position))
        {
            continue;
        }

        float direction[3];
        MakeVectorFromPoints(eye, position, direction);
        float distance = GetVectorLength(direction);
        if (distance <= 1.0 || distance > g_fTraceDistance)
        {
            continue;
        }

        NormalizeVector(direction, direction);
        float dot = GetVectorDotProduct(forwardVector, direction);
        if (dot < g_fBotWarningMinAimDot)
        {
            continue;
        }

        if (best > 0 && (dot < bestDot - 0.0001
            || (FloatAbs(dot - bestDot) <= 0.0001 && distance >= bestDistance)))
        {
            continue;
        }

        if (!HasClearSmartLookViewToEntity(bot, target, SPOT_PRIORITY_ITEM))
        {
            continue;
        }

        best = target;
        bestDot = dot;
        bestDistance = distance;
    }

    return best;
}

bool IsBotItemSearchTargetReserved(int targetRef, int requestingBot)
{
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (bot == requestingBot || !g_bBotItemSearchLookPending[bot])
        {
            continue;
        }

        if (g_iBotItemSearchTargetRef[bot] == targetRef)
        {
            return true;
        }
    }

    return false;
}

int FindNearestUnmarkedVisibleItemAroundBot(int bot)
{
    if (!IsSmartLookGuideBot(bot) || !IsPlayerAlive(bot))
    {
        return -1;
    }

    float botOrigin[3], itemPosition[3];
    GetClientAbsOrigin(bot, botOrigin);

    float radiusSquared = g_fBotItemSearchRadius * g_fBotItemSearchRadius;
    float bestDistanceSquared = radiusSquared + 1.0;
    int bestTarget = -1;

    // Search in every direction around the bot. Only real, unowned item
    // entities with unobstructed line of sight are eligible.
    for (int target = MaxClients + 1; target < GetMaxEntities(); target++)
    {
        if (GetUsefulItem(target) == ITEM_NONE
            || !GetEntityAimPosition(target, itemPosition))
        {
            continue;
        }

        float distanceSquared = GetVectorDistance(botOrigin, itemPosition, true);
        if (distanceSquared > radiusSquared
            || distanceSquared >= bestDistanceSquared)
        {
            continue;
        }

        int targetRef = EntIndexToEntRef(target);
        if (targetRef == INVALID_ENT_REFERENCE
            || FindSharedMarkerSlot(targetRef) > 0
            || IsBotItemSearchTargetReserved(targetRef, bot))
        {
            continue;
        }

        if (!HasClearSmartLookViewToEntity(bot, target, SPOT_PRIORITY_ITEM))
        {
            continue;
        }

        bestTarget = target;
        bestDistanceSquared = distanceSquared;
    }

    return bestTarget;
}

void HandleBotItemSearchSceneCallout(int bot)
{
    int targetRef = g_iBotItemSearchTargetRef[bot];
    int target = EntRefToEntIndex(targetRef);

    if (targetRef == INVALID_ENT_REFERENCE
        || target <= MaxClients
        || !IsUsableEntity(target)
        || GetUsefulItem(target) == ITEM_NONE)
    {
        DebugLog("Bot item sweep vocalize: bot=%N target became invalid; no mark.",
            bot);
        return;
    }

    // A human or another bot may have marked it between selection and speech.
    if (FindSharedMarkerSlot(targetRef) > 0)
    {
        DebugLog("Bot item sweep vocalize: bot=%N target=%d already marked.",
            bot, target);
        return;
    }

    if (!HasClearSmartLookViewToEntity(bot, target, SPOT_PRIORITY_ITEM))
    {
        DebugLog("Bot item sweep vocalize: bot=%N lost line of sight to target=%d.",
            bot, target);
        return;
    }

    MarkBotSceneItemTarget(bot, target);
}

void MarkBotSceneItemTarget(int bot, int target)
{
    if (!IsVocalMarkerOwner(bot) || GetUsefulItem(target) == ITEM_NONE)
    {
        return;
    }

    BeginPersistentEntityMarker(bot, target, Marker_Item);
    char classname[64], name[128];
    GetEntityDebugIdentity(target, classname, sizeof(classname), name, sizeof(name));
    DebugLog("Bot SmartLook item mark: bot=%N target=%d/%s/%s.",
        bot, target, classname, name);
}

void MarkBotSceneTarget(int bot, int target)
{
    char characterName[MAX_NAME_LENGTH];
    if (!GetSpecialInfectedName(target, characterName, sizeof(characterName))) return;

    BeginPersistentEntityMarker(bot, target, Marker_Character);
    char classname[64], name[128];
    GetEntityDebugIdentity(target, classname, sizeof(classname), name, sizeof(name));
    DebugLog("Bot SmartLook SI mark: bot=%N target=%d/%s/%s.",
        bot, target, classname, name);
}

void HandleBotSceneCallout(
    int bot,
    const char[] concept,
    const char[] sceneFile,
    bool itemSearchCallout = false
)
{
    if (itemSearchCallout)
    {
        HandleBotItemSearchSceneCallout(bot);
        return;
    }

    char sceneBase[PLATFORM_MAX_PATH];
    GetModelFileNameLower(sceneFile, sceneBase, sizeof(sceneBase));
    // The actual scene can identify a typed warning even when the concept
    // is absent or generic (e.g. SmartLook). Otherwise prefer the concept.
    VocalPhrase scenePhrase = GetVocalPhrase(sceneBase, true);
    VocalPhrase phrase = GetVocalPhrase(concept);
    if (IsWarningPhrase(scenePhrase) || phrase == PHRASE_NONE)
    {
        phrase = scenePhrase;
    }
    if (IsWarningPhrase(phrase))
    {
        char expected[32];
        GetBotWarningInfectedName(phrase, expected, sizeof(expected));
        int target = -1;
        if (expected[0] != '\0') target = FindBotCalloutTarget(bot, expected);
        if (target > 0)
        {
            MarkBotSceneTarget(bot, target);
        }
        else
        {
            DebugLog("Bot SmartLook warning: bot=%N type=%s no visible matching target; voice only.",
                bot, expected[0] != '\0' ? expected : "Careful");
        }
        return;
    }

    // Typed item callouts create the same shared entity marks as SI warnings.
    // Match the called-out item category so a nearby unrelated item is never pinned.
    BotSpotKind spotKind = GetBotSpotKind(concept, sceneBase);
    if (spotKind != BotSpot_None)
    {
        int itemTarget = FindBotCalloutItemTarget(bot, spotKind);
        if (itemTarget > 0)
        {
            MarkBotSceneItemTarget(bot, itemTarget);
        }
        else
        {
            DebugLog("Bot item callout: bot=%N kind=%d no visible matching item; voice only.",
                bot, view_as<int>(spotKind));
        }
        return;
    }

    // Ordinary bot dialogue remains voice-only. Generic SmartLook scenes
    // can still mark visible special infected; typed item scenes are handled above.
    if (!IsSmartLookCommand(concept)) return;
    int direct = -1;
    float hitPosition[3], hitNormal[3];
    TraceLookRay(bot, direct, hitPosition, hitNormal);
    int target = FindVisibleMarkableTarget(bot, direct, true);
    if (target > 0)
    {
        MarkBotSceneTarget(bot, target);
    }
    else
    {
        DebugLog("Bot SmartLook: bot=%N no markable target.", bot);
    }
}


bool IsSurvivorBotClient(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && IsFakeClient(client)
        && GetClientTeam(client) == 2;
}


// A shot means normal combat has taken over. Release the shooting bot's
// order, or all infected-approach orders issued by a shooting human caller. Do not
// remove their shared markers or affect ordinary inspection/regroup guides.


public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("userid"));
    if (victim <= 0 || victim > MaxClients)
    {
        return;
    }

    g_bHealthTargetDead[victim] = true;
    ResetVocalGuideClient(victim);
    RemoveSurvivorGlowsForTarget(victim);
    ClearClientMarkersForTarget(victim, true);
    // Human owners can still spectate; a dead bot no longer needs its pin.
    if (IsSurvivorBotClient(victim))
    {
        ClearClientMarker(victim);
    }

    // Preserve the old short-lived Spitter death-pool safety area.
    if (g_bVocalMapActive && GetClientTeam(victim) == 3
        && HasSendProp(victim, "m_zombieClass")
        && GetEntProp(victim, Prop_Send, "m_zombieClass") == 4
        && (!HasSendProp(victim, "m_isGhost")
            || GetEntProp(victim, Prop_Send, "m_isGhost") == 0))
    {
        float position[3];
        GetClientAbsOrigin(victim, position);
        SnapToGround(position, 256.0);

        int slot = 0;
        for (int i = 1; i < ACID_MAX_DEATH_POOLS; i++)
        {
            if (g_fDeathExpiry[i] < g_fDeathExpiry[slot])
                slot = i;
        }

        for (int axis = 0; axis < 3; axis++)
            g_fDeathOrigin[slot][axis] = position[axis];

        g_fDeathExpiry[slot] = GetGameTime() + ACID_DEATH_DURATION;
        g_fNextAcidCheck = 0.0;
    }
}

public void Event_PlayerReset(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_bHealthTargetDead[client] = false;
    ResetVocalGuideClient(client);
    ClearClientMarkersForTarget(client);
    // A spawn only invalidates marks ON that client. Team changes release
    // their own mark as well, so it cannot leak into a different team/life.
    if (StrEqual(name, "player_team") && event.GetInt("team") != event.GetInt("oldteam"))
    {
        ClearClientMarker(client);
        RemoveSurvivorGlowsForTarget(client);
    }

    // Refresh this target for every human viewer after spawn/team changes.
    // IsHealthSurvivor intentionally includes both human survivors and bots.
    if (IsHealthSurvivor(client))
    {
        RefreshSurvivorGlowsForTarget(client);
    }

    // player_spawn does not cover ghost materialization, so Left4DHooks handles
    // that path above. Keep this as a catch-all for direct active SI spawns.
    if (StrEqual(name, "player_spawn") && GetClientTeam(client) == 3)
    {
        QueueAutomaticSIMark(client);
    }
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
        ClearMarkerGlowVisibilityOverridesForViewer(client);
        ClearSurvivorGlowsForViewer(client);
        g_bVisualPreferenceCacheReady[client] = false;
        g_iCachedGlowTimeMinutes[client] = -1;
        g_bCachedTeamGlow[client] = false;
        g_bCachedVocalizeCommands[client] = false;
        g_bCachedMarkCommands[client] = false;
        g_sCachedGlowColor[client][0] = '\0';

        for (int recipient = 1; recipient <= MaxClients; recipient++)
        {
            g_iClientMarkerSpriteRef[client][recipient] = INVALID_ENT_REFERENCE;
        }

        g_iClientMarkerLightRef[client] = INVALID_ENT_REFERENCE;
        g_iClientMarkerGeneration[client] = 0;
        g_fClientMarkerCreatedAt[client] = 0.0;
        g_iMarkerKind[client] = Marker_None;
        g_iMarkerTargetRef[client] = INVALID_ENT_REFERENCE;
        g_iMarkerItemCount[client] = -1;
        g_bMarkerHealthHintShown[client] = false;
        g_sMarkerHealthPhrase[client][0] = '\0';
        g_bHealthTargetDead[client] = false;
    }

    for (int slot = 1; slot < MAX_TRACKED_ENTITIES; slot++)
    {
        for (int recipient = 1; recipient <= MaxClients; recipient++)
        {
            g_iSharedMarkerSpriteRef[slot][recipient] = INVALID_ENT_REFERENCE;
        }
        g_iSharedMarkerTargetRef[slot] = INVALID_ENT_REFERENCE;
        g_iSharedMarkerLightRef[slot] = INVALID_ENT_REFERENCE;
        g_iSharedMarkerGlowRef[slot] = INVALID_ENT_REFERENCE;
        g_iSharedMarkerColor[slot] = SURVIVOR_GLOW_BLUE;
        g_iSharedMarkerKind[slot] = Marker_None;
        g_bSharedMarkerBotCreated[slot] = false;
        g_bSharedMarkerPublicToNonmembers[slot] = false;
        g_fSharedMarkerCreatedAt[slot] = 0.0;
    }

    g_iAutomaticSIMarkPendingCount = 0;
    g_fNextAutomaticSIMarkCheckAt = 0.0;
    g_iZoneCount = 0;
    g_fNextAcidCheck = 0.0;
    for (int i = 0; i < ACID_MAX_DEATH_POOLS; i++)
    {
        g_fDeathExpiry[i] = 0.0;
    }

    for (int entity = 0; entity < MAX_TRACKED_ENTITIES; entity++)
    {
        g_bGlowTracked[entity] = false;
        g_iGlowEntRef[entity] = INVALID_ENT_REFERENCE;
        g_iGlowOwnerCount[entity] = 0;
        g_iVisualMarkerKey[entity] = 0;
        g_iAutomaticSIMarkPendingRef[entity] = INVALID_ENT_REFERENCE;
        g_iPrivateSpriteRecipient[entity] = 0;
        g_iPrivateSpriteEntRef[entity] = INVALID_ENT_REFERENCE;
        g_bPrivateSpriteDistanceScaled[entity] = false;
    }
}

void TriggerSpraySmartLook(int client)
{
    // Accepted sprays use the same independent TAB preferences as manual SmartLook.
    if (!IsRealInGameClient(client))
    {
        return;
    }

    HandleManualSmartLook(client, false);
}

bool IsRealInGameClient(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

bool GetVocalizePreferenceValue(int client, const char[] key, char[] value, int maxlen)
{
    value[0] = '\0';
    if (!IsRealInGameClient(client)
        || GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference") != FeatureStatus_Available)
    {
        return false;
    }

    return RBS_TAB_GetPreference(client, key, value, maxlen);
}

bool GetVocalizeBooleanPreference(int client, const char[] key)
{
    char value[16];
    if (!GetVocalizePreferenceValue(client, key, value, sizeof(value)))
    {
        return false;
    }

    return StrEqual(value, "1", false)
        || StrEqual(value, "true", false)
        || StrEqual(value, "on", false);
}

int GetVocalizeGlowTimeMinutes(int client)
{
    char value[16];
    if (!GetVocalizePreferenceValue(client, PREF_GLOW_TIME, value, sizeof(value))
        || value[0] == '\0')
    {
        return -1;
    }

    int minutes = StringToInt(value);
    char normalized[16];
    IntToString(minutes, normalized, sizeof(normalized));
    if (minutes < 0 || minutes > 10 || !StrEqual(value, normalized, false))
    {
        return -1;
    }

    return minutes;
}

float GetMarkerDurationForViewer(int viewer)
{
    int minutes = GetVocalizeGlowTimeMinutes(viewer);
    if (minutes < 0)
    {
        // Missing/invalid Glow Time retains the existing two-minute fallback.
        return NONMEMBER_MARKER_DURATION_SECONDS;
    }

    return float(minutes) * 60.0;
}

// Mark creation is independent of both viewer-side visibility preferences.
// Any real human can create marks; Glow & Mark and Glow Time are evaluated
// separately for each recipient when deciding whether to display them.
bool IsEntityMarkingEnabled(int client)
{
    return IsRealInGameClient(client);
}


// A present TAB preference confirms member access even when its value is OFF.
// Check every key because individual preferences may be absent. Feature
// toggles stay OFF when missing; only Glow Time has its 120-second fallback.
bool HasVocalizeMemberPreferences(int client)
{
    if (!IsRealInGameClient(client))
    {
        return false;
    }

    char value[32];
    return GetVocalizePreferenceValue(client, PREF_VOCALIZE_CHAT, value, sizeof(value))
        || GetVocalizePreferenceValue(client, PREF_GLOW_AND_MARK, value, sizeof(value))
        || GetVocalizePreferenceValue(client, PREF_HP_HINT, value, sizeof(value))
        || GetVocalizePreferenceValue(client, PREF_GLOW_TIME, value, sizeof(value))
        || GetVocalizePreferenceValue(client, PREF_GLOW_COLOR, value, sizeof(value))
        || GetVocalizePreferenceValue(client, PREF_VOCALIZE_PARROT, value, sizeof(value))
        || GetVocalizePreferenceValue(client, PREF_VOCALIZE_COMMANDS, value, sizeof(value))
        || GetVocalizePreferenceValue(client, PREF_MARK_COMMANDS, value, sizeof(value))
        || GetVocalizePreferenceValue(client, PREF_AUTOMARK, value, sizeof(value))
        || GetVocalizePreferenceValue(client, PREF_VOCALIZE_ENABLED, value, sizeof(value))
        || GetVocalizePreferenceValue(client, PREF_SCAN_ITEMS, value, sizeof(value));
}

void SetDefaultVocalizeGlowColor(int color[3])
{
    color[0] = 77;
    color[1] = 102;
    color[2] = 255;
}

bool GetVocalizeGlowColor(int client, int color[3])
{
    char value[24];
    if (!GetVocalizePreferenceValue(client, PREF_GLOW_COLOR, value, sizeof(value)))
    {
        return false;
    }

    if (StrEqual(value, "blue", false))
    {
        // Keep the existing blue: it already has the desired appearance.
        color[0] = 77; color[1] = 102; color[2] = 255;
    }
    else if (StrEqual(value, "red", false))
    {
        color[0] = 220; color[1] = 35; color[2] = 35;
    }
    else if (StrEqual(value, "green", false))
    {
        color[0] = 40; color[1] = 170; color[2] = 65;
    }
    else if (StrEqual(value, "cyan", false))
    {
        color[0] = 34; color[1] = 211; color[2] = 238;
    }
    else if (StrEqual(value, "yellow", false))
    {
        color[0] = 255; color[1] = 212; color[2] = 59;
    }
    else if (StrEqual(value, "orange", false))
    {
        // Vanilla L4D2 vomit-glow RGB.
        color[0] = 255; color[1] = 102; color[2] = 0;
    }
    else if (StrEqual(value, "purple", false))
    {
        // Darker purple, with more separation from pink and blue.
        color[0] = 112; color[1] = 45; color[2] = 168;
    }
    else if (StrEqual(value, "pink", false))
    {
        color[0] = 245; color[1] = 70; color[2] = 145;
    }
    else
    {
        return false;
    }

    return true;
}

int PackVocalizeGlowColor(const int color[3])
{
    return color[0] + color[1] * 256 + color[2] * 65536;
}

// Gate only direct vocalize commands issued by active human players.
// SceneProcessor reports bot, idle-player-controlled, world and plugin
// vocalizations with a different initiator; those must remain unaffected.
public Action OnVocalizeCommand(int client, const char[] vocalize, int initiator)
{
    if (client != initiator || !IsRealInGameClient(client))
    {
        return Plugin_Continue;
    }

    int team = GetClientTeam(client);
    if (team != 2 && team != 3)
    {
        return Plugin_Continue;
    }

    if (GetVocalizeBooleanPreference(client, PREF_VOCALIZE_ENABLED))
    {
        return Plugin_Continue;
    }

    DebugLog("Blocked player vocalize from %N: vocalize_enabled is OFF [%s].",
        client, vocalize);
    NotifyBlockedVocalize(client);
    return Plugin_Stop;
}

void PlayVocalizeDisabledSound(int client)
{
    if (!IsRealInGameClient(client))
    {
        return;
    }

    // Match the private five-argument EmitSoundToClient pattern used by RBS TAB.
    EmitSoundToClient(
        client,
        VOCALIZE_DISABLED_SOUND,
        SOUND_FROM_PLAYER,
        SNDCHAN_ITEM,
        SNDLEVEL_NORMAL
    );
}

void NotifyBlockedVocalize(int client)
{
    if (!IsRealInGameClient(client))
    {
        return;
    }

    // Sound and the private hint are shown on every blocked attempt.
    PlayVocalizeDisabledSound(client);

    bool isMember = HasVocalizeMemberPreferences(client);
    char hint[192];
    if (isMember)
    {
        FormatEx(hint, sizeof(hint), "%T", "Vocalize_Disabled_Hint", client);
    }
    else
    {
        FormatEx(hint, sizeof(hint), "%T", "Vocalize_MemberRequired", client);
    }
    PrintHintText(client, "%s", hint);

    // Only chat messages are throttled; hints and sound remain independent.
    float now = GetGameTime();
    if (g_fNextBlockedVocalizeChatAt[client] > now)
    {
        return;
    }

    g_fNextBlockedVocalizeChatAt[client] = now + BLOCKED_VOCALIZE_CHAT_COOLDOWN;

    char message[192];
    if (isMember)
    {
        FormatEx(message, sizeof(message), "%T", "Vocalize_Disabled", client);
        CPrintToChatEx(
            client,
            client,
            "{olive}[RBS VOCALIZE]{default} %s",
            message
        );

        FormatEx(message, sizeof(message), "%T", "Vocalize_Disabled_ChatHelp", client);
        CPrintToChatEx(
            client,
            client,
            "{olive}[RBS VOCALIZE]{default} %s",
            message
        );
        return;
    }

    FormatEx(message, sizeof(message), "%T", "Vocalize_MemberRequiredChat", client);
    CPrintToChatEx(
        client,
        client,
        "{olive}[RBS VOCALIZE]{default} %s",
        message
    );

    FormatEx(message, sizeof(message), "%T", "Vocalize_JoinGroupInstructions", client);
    CPrintToChatEx(
        client,
        client,
        "{olive}[RBS VOCALIZE]{default} %s",
        message
    );

    FormatEx(message, sizeof(message), "%T", "Vocalize_GroupCheckInstructions", client);
    CPrintToChatEx(
        client,
        client,
        "{olive}[RBS VOCALIZE]{default} %s",
        message
    );
}

public Action Command_Vocalize(int client, const char[] command, int argc)
{
    // TAB is the only membership/preference authority. Missing preferences,
    // nonmembers and an unavailable TAB native all leave the game vanilla.
    if (!IsRealInGameClient(client))
    {
        return Plugin_Continue;
    }

    char args[160];
    GetCmdArgString(args, sizeof(args));
    TrimString(args);
    StripQuotes(args);
    TrimString(args);

    if (args[0] == '\0')
    {
        return Plugin_Continue;
    }

    if (IsAutomaticSmartLook(args))
    {
        return Plugin_Continue;
    }

    bool chatEnabled = GetVocalizeBooleanPreference(client, PREF_VOCALIZE_CHAT);
    bool markEnabled = IsEntityMarkingEnabled(client);
    bool commandsEnabled = GetVocalizeBooleanPreference(client, PREF_VOCALIZE_COMMANDS);
    bool markCommandsEnabled = GetVocalizeBooleanPreference(client, PREF_MARK_COMMANDS);
    bool parrotEnabled = GetVocalizeBooleanPreference(client, PREF_VOCALIZE_PARROT);

    DebugLog("Raw vocalize args from %N: [%s]", client, args);

    bool manualSmartLook = IsManualSmartLook(args);
    if (manualSmartLook)
    {
        if (CanUseManualSmartLook(client) && (chatEnabled || markEnabled || markCommandsEnabled))
        {
            HandleManualSmartLook(client, true);
        }
        return Plugin_Continue;
    }

    if (!IsActiveHumanPlayer(client))
    {
        return Plugin_Continue;
    }

    VocalPhrase phrase = GetVocalPhrase(args);
    bool regroup = commandsEnabled && IsSmartLookGuideCaller(client)
        && IsRegroupPhrase(phrase);
    bool behind = commandsEnabled && IsSmartLookGuideCaller(client)
        && phrase == PHRASE_BEHIND;
    bool movementOrder = regroup || behind;
    bool movementAllowed = !movementOrder || IsBotMovementOrderReady();

    // Preserve the old interruption behavior, but only while the TAB
    // Vocalize Commands preference is enabled.
    if (commandsEnabled && movementAllowed)
    {
        InterruptVocalGuidesOwnedBy(client);
        if (regroup)
        {
            StartComeToCallerBotPositionGuides(client, GetRegroupGuidePurpose(phrase));
        }
        if (behind)
        {
            TurnBotsInCallerDirection(client);
        }
    }

    if (chatEnabled && phrase != PHRASE_NONE && phrase != PHRASE_HELP)
    {
        HandleVocalPhrase(client, phrase);
    }

    // Keep the existing parrot behavior and timing. Regroup has its own
    // Coming/Here voice responses, so it does not receive a duplicate echo.
    if (parrotEnabled && !regroup)
    {
        QueueBotEchoVocalizeRaw(client, args);
    }

    return Plugin_Continue;
}


// -----------------------------------------------------------------------------
// Voice-command haste. Only real living Survivors can initiate it, and only
// eligible Survivor bots receive it. Natural bot speech cannot trigger it.
// -----------------------------------------------------------------------------


// Reserve once per accepted order, not once for each recruited bot.


bool IsRegroupPhrase(VocalPhrase phrase)
{
    return phrase == PHRASE_RUN || phrase == PHRASE_GO
        || phrase == PHRASE_HURRY || phrase == PHRASE_HELP
        || phrase == PHRASE_STAY_TOGETHER || phrase == PHRASE_MOVE_ON
        || phrase == PHRASE_FOLLOW_ME;
}

// Add further emergency vocalizers here without changing ordinary regroup.
BotPositionGuidePurpose GetRegroupGuidePurpose(VocalPhrase phrase)
{
    if (phrase == PHRASE_HELP) return BotPositionGuide_EmergencyHelp;
    return BotPositionGuide_ComeToCaller;
}

void QueueBotEchoVocalizeRaw(int client, const char[] vocalize)
{
    if (!GetVocalizeBooleanPreference(client, PREF_VOCALIZE_PARROT)
        || vocalize[0] == '\0')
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
    pack.WriteCell(GetClientUserId(client));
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
    int caller = GetClientOfUserId(pack.ReadCell());

    char vocalize[64];
    pack.ReadString(vocalize, sizeof(vocalize));

    if (bot <= 0
        || bot > MaxClients
        || !IsClientInGame(bot)
        || !IsFakeClient(bot)
        || !IsPlayerAlive(bot)
        || GetClientTeam(bot) != 2
        || !IsActiveHumanPlayer(caller)
        || !GetVocalizeBooleanPreference(caller, PREF_VOCALIZE_PARROT)
        || vocalize[0] == '\0')
    {
        return Plugin_Stop;
    }

    // Behind Us already turns all eligible bots in the caller's direction.
    // Do not undo that command when a delayed parrot echo plays.
    if (GetVocalPhrase(vocalize) != PHRASE_BEHIND)
    {
        float callerEye[3];
        GetClientEyePosition(caller, callerEye);
        MakeSingleSurvivorBotLookAtMarker(bot, callerEye);
    }

    // Use a scene-local initiator to distinguish echoes from natural speech
    // and guide responses, without touching the human chat cooldown.
    PerformSceneEx(
        bot,
        vocalize,
        "",
        DEFAULT_SCENE_PREDELAY,
        DEFAULT_SCENE_PITCH,
        SCENE_INITIATOR_RBS_PARROT
    );

    return Plugin_Stop;
}

bool CanUseManualSmartLook(int client)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || IsFakeClient(client)
        || (!GetVocalizeBooleanPreference(client, PREF_VOCALIZE_CHAT)
            && !IsEntityMarkingEnabled(client)
            && !GetVocalizeBooleanPreference(client, PREF_MARK_COMMANDS)))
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

bool IsWarningPhrase(VocalPhrase phrase)
{
    return phrase >= PHRASE_WARN_CAREFUL && phrase <= PHRASE_WARN_BOOMER;
}

void HandleVocalPhrase(int vocalizer, VocalPhrase phrase)
{
    if (IsFakeClient(vocalizer)
        || !GetVocalizeBooleanPreference(vocalizer, PREF_VOCALIZE_CHAT))
    {
        return;
    }

    int target = FindVisiblePlayerTarget(vocalizer);
    if (phrase == PHRASE_HEAL_OTHER && !IsHealthSurvivor(target)) target = -1;

    // Chat only: humans retain their individual cooldown windows.
    if (!TryUseVocalChatCooldown(vocalizer))
    {
        return;
    }

    BroadcastVocalPhrase(vocalizer, phrase, target);
}

// Localized chat formatting for human phrases.
// Callers must claim their chat cooldown before broadcasting.
void BroadcastVocalPhrase(int vocalizer, VocalPhrase phrase, int target)
{
    char key[64];
    GetVocalPhraseKey(phrase, key, sizeof(key));

    bool addressed = target > 0 && IsClientInGame(target);
    if (addressed)
    {
        StrCat(key, sizeof(key), "_Target");
    }

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsHumanChatRecipient(recipient)) continue;

        char message[192];
        if (addressed)
        {
            Format(message, sizeof(message), "%T", key, recipient, target);
        }
        else
        {
            Format(message, sizeof(message), "%T", key, recipient);
        }
        SendVocalChat(vocalizer, recipient, message);
    }
}

void HandleManualSmartLook(int vocalizer, bool waitForCallerVocalize)
{
    bool chatEnabled = GetVocalizeBooleanPreference(vocalizer, PREF_VOCALIZE_CHAT);
    bool markEnabled = IsEntityMarkingEnabled(vocalizer);
    bool hpHintEnabled = GetVocalizeBooleanPreference(vocalizer, PREF_HP_HINT);
    bool markCommandsEnabled = GetVocalizeBooleanPreference(vocalizer, PREF_MARK_COMMANDS);

    if (!chatEnabled && !markEnabled && !markCommandsEnabled)
    {
        return;
    }

    // During the shared movement cooldown, visual marks and chat still work,
    // but they cannot interrupt or replace existing bot movement guides.
    bool movementAllowed = markCommandsEnabled && IsBotMovementOrderReady();
    bool detachedFromMarker = !markEnabled;
    if (movementAllowed)
    {
        StopInfectedApproachGuidesForClient(vocalizer);
    }

    int directEntity = -1;
    float hitPosition[3];
    float hitNormal[3];
    bool didHit = TraceLookRay(vocalizer, directEntity, hitPosition, hitNormal);

    int target = FindVisibleMarkableTarget(vocalizer, directEntity);
    int visiblePriority = GetSmartLookTargetPriority(vocalizer, target);

    // Explicit human SmartLook and accepted sprays may search through solid
    // obstructions. A hidden target must have strictly higher priority than
    // the best visible target; visible targets win class ties.
    bool occludedMark = false;
    if (visiblePriority < SPOT_PRIORITY_SI && didHit
        && IsRealInGameClient(vocalizer))
    {
        float eye[3], angles[3], direction[3], endPosition[3], toHit[3];
        GetClientEyePosition(vocalizer, eye);
        GetClientEyeAngles(vocalizer, angles);
        GetAngleVectors(angles, direction, NULL_VECTOR, NULL_VECTOR);
        MakeVectorFromPoints(eye, hitPosition, toHit);
        float obstructionDistance = GetVectorDotProduct(toHit, direction);
        if (obstructionDistance < g_fTraceDistance)
        {
            for (int axis = 0; axis < 3; axis++)
            {
                endPosition[axis] = eye[axis] + direction[axis] * g_fTraceDistance;
            }
            int occludedTarget = FindMarkableTargetNearLookPath(vocalizer, endPosition,
                true, obstructionDistance, false, visiblePriority);
            if (occludedTarget > 0)
            {
                target = occludedTarget;
                occludedMark = true;
                DebugLog("SmartLook through obstruction: caller=%N target=%d.", vocalizer, target);
            }
        }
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
        char characterName[MAX_NAME_LENGTH];
        bool isSpecial = GetSpecialInfectedName(target, characterName, sizeof(characterName));
        bool isCommon = !isSpecial && IsLivingCommonInfected(target);
        bool isInfected = isSpecial || isCommon;
        if (isCommon) strcopy(characterName, sizeof(characterName), "A zombie");

        if (item != ITEM_NONE || isInfected)
        {
            // Item marks are shared by entity, not owned by a player. A new
            // item can therefore be announced immediately without claiming the
            // player's chat cooldown. Once any player/bot has marked that
            // entity, suppress further item announcements until its shared
            // marker expires, while still allowing the mark itself to refresh.
            if (chatEnabled)
            {
                bool itemAlreadyMarked = item != ITEM_NONE && IsVocalizeItemMarked(target);
                bool newMarkBypassesCooldown = item != ITEM_NONE && markEnabled;
                bool canAnnounce = !itemAlreadyMarked
                    && (newMarkBypassesCooldown || TryUseVocalChatCooldown(vocalizer));

                if (canAnnounce)
                {
                    BroadcastSmartLookMessage(vocalizer, item, characterName, isInfected);
                }
            }

            if (markEnabled)
            {
                BeginPersistentEntityMarker(vocalizer, target,
                    item != ITEM_NONE ? Marker_Item : Marker_Character, !movementAllowed);

                if (isSpecial && hpHintEnabled)
                {
                    RefreshMarkerHealth(vocalizer);
                }
            }

            // Manual human SI/common marks use the migrated local guide engine.
            // A guide can be detached from marker visuals when entity marking is OFF.
            // Witch pins remain informational for either manual input.
            // Occluded item pins retain their existing informational behavior.
            if (!movementAllowed)
            {
                return;
            }

            if (isInfected)
            {
                if (IsSmartLookGuideCaller(vocalizer)
                    && IsApproachableInfected(target))
                {
                    DebugLog("Infected guide requested: caller=%N target=%d occluded=%d.",
                        vocalizer, target, occludedMark);
                    StartInfectedApproachGuides(
                        vocalizer, target, waitForCallerVocalize, detachedFromMarker);
                }
            }
            else if (!occludedMark)
            {
                StartSmartLookBotGuideToEntity(
                    vocalizer, target, waitForCallerVocalize, detachedFromMarker);
            }
            return;
        }
    }

    // Dead, ghost or otherwise unsupported characters are not world pings.
    // An unsuccessful mark attempt must not erase the previous pin.
    if (directEntity > 0 && IsCharacterEntity(directEntity))
    {
        DebugLog("Manual smartlook ignored character entity %d.", directEntity);
        return;
    }

    if (didHit)
    {
        float guidePosition[3];
        GetWorldMarkerPosition(hitPosition, hitNormal, guidePosition);

        if (markEnabled)
        {
            BeginWorldPointMarker(vocalizer, guidePosition, !movementAllowed);
        }

        if (movementAllowed)
        {
            StartSmartLookBotGuideToWorldPoint(
                vocalizer, guidePosition, waitForCallerVocalize, detachedFromMarker);
        }
    }
}

// -----------------------------------------------------------------------------
// Live target health hints (private to the human owner of an SI mark).
// -----------------------------------------------------------------------------
bool IsHealthSurvivor(int client)
{
    return client > 0 && client <= MaxClients && IsClientInGame(client)
        && !g_bHealthTargetDead[client] && IsPlayerAlive(client)
        && GetClientTeam(client) == 2
        && (!HasSendProp(client, "m_lifeState")
            || GetEntProp(client, Prop_Send, "m_lifeState") == 0);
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

// Distinguish actual death from invalidation (ghosts, disconnects, team changes).
// The refresh may observe death before the corresponding game event.
bool IsMarkedInfectedDead(int target)
{
    if (!IsUsableEntity(target))
    {
        return false;
    }
    if (target <= MaxClients)
    {
        if (GetClientTeam(target) != 3
            || (HasSendProp(target, "m_isGhost")
                && GetEntProp(target, Prop_Send, "m_isGhost") != 0))
        {
            return false;
        }
        return (g_bHealthTargetDead[target] || IsDyingTank(target)
                || !IsPlayerAlive(target)
                || (HasSendProp(target, "m_lifeState")
                    && GetEntProp(target, Prop_Send, "m_lifeState") != 0));
    }
    // Only called for an existing character mark (Witch or Witch bride).
    return (HasEntProp(target, Prop_Data, "m_iHealth")
            && GetEntProp(target, Prop_Data, "m_iHealth") <= 0)
        || (HasEntProp(target, Prop_Data, "m_lifeState")
            && GetEntProp(target, Prop_Data, "m_lifeState") != 0);
}

// The single hint slot belongs exclusively to this enabled member's own
// SI mark. Never use shared marker slots or another owner's target for HP.
bool CanShowOwnMarkerHealthHint(int owner)
{
    if (!GetVocalizeBooleanPreference(owner, PREF_HP_HINT)
        || g_iMarkerKind[owner] != Marker_Character
        || g_sMarkerHealthPhrase[owner][0] == '\0')
    {
        return false;
    }

    int slot = FindSharedMarkerSlot(g_iMarkerTargetRef[owner]);
    return slot != 0
        && CanViewerSeeTimedMarker(owner, g_fSharedMarkerCreatedAt[slot]);
}

void FinishDeadInfectedMarker(int owner)
{
    char key[64];
    strcopy(key, sizeof(key), g_sMarkerHealthPhrase[owner]);
    bool showDeath = CanShowOwnMarkerHealthHint(owner);

    // The entity mark ends when the infected dies. HP hints remain private
    // to this client and are cleared independently.
    ClearSharedEntityMarker(g_iMarkerTargetRef[owner]);
    ClearClientMarker(owner);
    if (showDeath)
    {
        PrintHintText(owner, "%T x.x", key, owner);
    }
}

public void Event_HealthTankKilled(Event event, const char[] name, bool dontBroadcast)
{
    int tank = GetClientOfUserId(event.GetInt("userid"));
    if (tank > 0 && tank <= MaxClients)
    {
        g_bHealthTargetDead[tank] = true;
        ClearClientMarkersForTarget(tank, true);
    }
}

public void Event_MarkedWitchKilled(Event event, const char[] name, bool dontBroadcast)
{
    ClearClientMarkersForTarget(event.GetInt("witchid"), true);
}

public void Event_HealthRoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ResetAllItemScanClients();
    g_bMarkerRoundEnded = false;
    g_bVocalMapActive = true;
    g_fNextAcidCheck = 0.0;
    g_iZoneCount = 0;
    for (int i = 0; i < ACID_MAX_DEATH_POOLS; i++)
        g_fDeathExpiry[i] = 0.0;
    ClearAllVocalGuideInput();
    ClearAllMarkers();
    ResetAllMarkerGlowRuntime();
    for (int client = 1; client <= MaxClients; client++)
    {
        g_bHealthTargetDead[client] = false;
    }
}

public void Event_HealthRoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    ResetAllItemScanClients();
    g_bMarkerRoundEnded = true;
    g_iZoneCount = 0;
    for (int i = 0; i < ACID_MAX_DEATH_POOLS; i++)
        g_fDeathExpiry[i] = 0.0;
    ClearAllVocalGuideInput();
    ClearAllMarkers();
    ResetAllMarkerGlowRuntime();
}

void ClearAllMarkers()
{
    ResetPendingAutomaticSIMarks();
    ClearAllVocalGuideInput();
    for (int owner = 1; owner <= MaxClients; owner++)
    {
        ClearClientMarker(owner);
    }

    for (int slot = 1; slot < MAX_TRACKED_ENTITIES; slot++)
    {
        ClearSharedMarkerSlot(slot);
    }
}

public Action Timer_RefreshMarkerHealth(Handle timer)
{
    float now = GetEngineTime();
    for (int owner = 1; owner <= MaxClients; owner++)
    {
        if (IsRealInGameClient(owner))
        {
            RefreshClientVocalizeVisualPreferences(owner);
        }

        // Glow and Mark targets include survivor bots. Refresh every in-game
        // survivor slot on the same cadence; non-survivors/dead targets are
        // removed by RefreshSurvivorGlowForPair.
        if (!g_bMarkerRoundEnded && IsClientInGame(owner)
            && now >= g_fNextSurvivorGlowCheck[owner])
        {
            g_fNextSurvivorGlowCheck[owner] = now + SURVIVOR_GLOW_CHECK_INTERVAL;
            RefreshSurvivorGlowsForTarget(owner);
        }

        MaintainPersistentMarker(owner);
        if (g_iMarkerKind[owner] == Marker_Character && IsRealInGameClient(owner))
        {
            RefreshMarkerHealth(owner);
        }
    }

    MaintainSharedEntityMarkers();
    return Plugin_Continue;
}


// -----------------------------------------------------------------------------
// TAB-controlled personal 3D item radar.
// -----------------------------------------------------------------------------

void StartItemScanTimer()
{
    if (g_hItemScanTimer != null)
    {
        return;
    }

    g_hItemScanTimer = CreateTimer(
        ITEM_SCAN_CHECK_INTERVAL,
        Timer_ItemScan,
        0,
        TIMER_REPEAT
    );

    if (g_hItemScanTimer == null)
    {
        LogError("[RBS VOCALIZE] Could not create the item-scan timer.");
    }
}

void StopItemScanTimer()
{
    if (g_hItemScanTimer != null)
    {
        KillTimer(g_hItemScanTimer);
        g_hItemScanTimer = null;
    }
}

void PrecacheItemScanSound()
{
    if (!PrecacheSound(ITEM_SCAN_SOUND, true))
    {
        LogError("[RBS VOCALIZE] Failed to precache item-scan sound \"%s\".", ITEM_SCAN_SOUND);
    }
}

public Action Timer_ItemScan(Handle timer, any data)
{
    if (g_hItemScanTimer != timer)
    {
        return Plugin_Stop;
    }

    UpdateItemScanForAllClients(GetEngineTime());
    return Plugin_Continue;
}

void UpdateItemScanForAllClients(float now)
{
    if (!g_bVocalMapActive || g_bMarkerRoundEnded)
    {
        ResetAllItemScanClients();
        return;
    }

    bool anyEnabled = false;

    // TAB is the only preference authority. Missing preferences are OFF.
    // The one-second scan is performed only for clients with Scan Items ON.
    for (int client = 1; client <= MaxClients; client++)
    {
        bool enabled = IsRealInGameClient(client)
            && GetVocalizeBooleanPreference(client, PREF_SCAN_ITEMS);

        if (enabled != g_bItemScanPreferenceEnabled[client])
        {
            ResetItemScanClient(client);
            g_bItemScanPreferenceEnabled[client] = enabled;
        }

        if (enabled)
        {
            anyEnabled = true;
        }
    }

    if (!anyEnabled)
    {
        return;
    }

    int itemEntities[ITEM_SCAN_MAX_ITEMS];
    float itemPositions[ITEM_SCAN_MAX_ITEMS][3];
    bool itemMarked[ITEM_SCAN_MAX_ITEMS];

    int itemCount = CollectItemScanItems(
        itemEntities,
        itemPositions,
        itemMarked
    );

    int itemGroups[ITEM_SCAN_MAX_ITEMS];
    float groupAnchors[ITEM_SCAN_MAX_GROUPS][3];
    int groupCount = BuildItemScanGroups(
        itemPositions,
        itemCount,
        itemGroups,
        groupAnchors
    );

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!g_bItemScanPreferenceEnabled[client]
            || !IsRealInGameClient(client))
        {
            continue;
        }

        UpdateItemScanPlayer(
            client,
            itemEntities,
            itemPositions,
            itemMarked,
            itemCount,
            itemGroups,
            groupAnchors,
            groupCount,
            now
        );
    }
}

bool IsItemScanGlowRenderableEntity(int entity)
{
    if (entity <= MaxClients
        || entity >= MAX_TRACKED_ENTITIES
        || !IsUsableEntity(entity))
    {
        return false;
    }

    // Match AcquireMarkerGlow(): only entities with the actual networked
    // glow properties supported by Vocalize marker glow are eligible.
    if (!HasSendProp(entity, "m_iGlowType")
        || !HasSendProp(entity, "m_glowColorOverride"))
    {
        return false;
    }

    // A zero model index cannot render a pickup model, even if another
    // entity property makes it look like a useful item to the classifier.
    if (!HasSendProp(entity, "m_nModelIndex")
        || GetEntProp(entity, Prop_Send, "m_nModelIndex") <= 0)
    {
        return false;
    }

    // Do not outline entities the game itself has explicitly hidden.
    if (HasSendProp(entity, "m_fEffects")
        && (GetEntProp(entity, Prop_Send, "m_fEffects") & ITEM_SCAN_EF_NODRAW) != 0)
    {
        return false;
    }

    if (HasEntProp(entity, Prop_Data, "m_fEffects")
        && (GetEntProp(entity, Prop_Data, "m_fEffects") & ITEM_SCAN_EF_NODRAW) != 0)
    {
        return false;
    }

    return true;
}

int CollectItemScanItems(
    int itemEntities[ITEM_SCAN_MAX_ITEMS],
    float itemPositions[ITEM_SCAN_MAX_ITEMS][3],
    bool itemMarked[ITEM_SCAN_MAX_ITEMS]
)
{
    int itemCount = 0;
    int maxEntities = GetMaxEntities();

    for (int entity = MaxClients + 1; entity < maxEntities; entity++)
    {
        if (entity >= MAX_TRACKED_ENTITIES
            || !IsUsableEntity(entity)
            || IsItemScanEntityCarriedByAnyPlayer(entity)
            || GetUsefulItem(entity) == ITEM_NONE)
        {
            continue;
        }

        if (itemCount >= ITEM_SCAN_MAX_ITEMS)
        {
            break;
        }

        if (!GetEntityAimPosition(entity, itemPositions[itemCount]))
        {
            continue;
        }

        itemEntities[itemCount] = entity;
        itemMarked[itemCount] = IsVocalizeItemMarked(entity);
        itemCount++;
    }

    return itemCount;
}

bool IsItemScanEntityCarriedByAnyPlayer(int entity)
{
    if (entity <= MaxClients || !IsUsableEntity(entity))
    {
        return false;
    }

    if (HasSendProp(entity, "m_hOwnerEntity"))
    {
        int sendOwner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
        if (sendOwner > 0 && sendOwner <= MaxClients && IsClientInGame(sendOwner))
        {
            return true;
        }
    }

    if (HasEntProp(entity, Prop_Data, "m_hOwnerEntity"))
    {
        int dataOwner = GetEntPropEnt(entity, Prop_Data, "m_hOwnerEntity");
        if (dataOwner > 0 && dataOwner <= MaxClients && IsClientInGame(dataOwner))
        {
            return true;
        }
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client))
        {
            continue;
        }

        for (int slot = 0; slot <= 4; slot++)
        {
            if (GetPlayerWeaponSlot(client, slot) == entity)
            {
                return true;
            }
        }
    }

    return false;
}

int BuildItemScanGroups(
    float itemPositions[ITEM_SCAN_MAX_ITEMS][3],
    int itemCount,
    int itemGroups[ITEM_SCAN_MAX_ITEMS],
    float groupAnchors[ITEM_SCAN_MAX_GROUPS][3]
)
{
    bool assigned[ITEM_SCAN_MAX_ITEMS];

    for (int i = 0; i < itemCount; i++)
    {
        assigned[i] = false;
        itemGroups[i] = -1;
    }

    int groupCount = 0;
    float groupRadiusSquared =
        ITEM_SCAN_GROUP_RADIUS * ITEM_SCAN_GROUP_RADIUS;

    // Anchor-based grouping avoids transitive chains merging distant piles.
    for (int i = 0; i < itemCount; i++)
    {
        if (assigned[i])
        {
            continue;
        }

        groupAnchors[groupCount][0] = itemPositions[i][0];
        groupAnchors[groupCount][1] = itemPositions[i][1];
        groupAnchors[groupCount][2] = itemPositions[i][2];

        for (int j = i; j < itemCount; j++)
        {
            if (assigned[j])
            {
                continue;
            }

            if (GetVectorDistance(
                groupAnchors[groupCount],
                itemPositions[j],
                true
            ) <= groupRadiusSquared)
            {
                assigned[j] = true;
                itemGroups[j] = groupCount;
            }
        }

        groupCount++;
        if (groupCount >= ITEM_SCAN_MAX_GROUPS)
        {
            break;
        }
    }

    return groupCount;
}

void UpdateItemScanPlayer(
    int client,
    int itemEntities[ITEM_SCAN_MAX_ITEMS],
    float itemPositions[ITEM_SCAN_MAX_ITEMS][3],
    bool itemMarked[ITEM_SCAN_MAX_ITEMS],
    int itemCount,
    int itemGroups[ITEM_SCAN_MAX_ITEMS],
    float groupAnchors[ITEM_SCAN_MAX_GROUPS][3],
    int groupCount,
    float now
)
{
    int radarGlowEntities[ITEM_SCAN_MAX_ITEMS];
    int radarGlowCount = 0;

    if (itemCount <= 0 || groupCount <= 0)
    {
        StopItemScanAudio(client);
        UpdateItemScanGlowTargets(client, radarGlowEntities, 0);
        return;
    }

    float eyePosition[3];
    GetClientEyePosition(client, eyePosition);

    float maxDistanceSquared = ITEM_SCAN_MAX_DISTANCE * ITEM_SCAN_MAX_DISTANCE;
    float closeDistanceSquared =
        ITEM_SCAN_GLOW_DISABLE_DISTANCE * ITEM_SCAN_GLOW_DISABLE_DISTANCE;

    // Match Vocalize SmartLook's viewing path, but use a wider corridor so
    // multiple items near the aim line can qualify instead of only one ray hit.
    float eyeAngles[3], lookDirection[3], lookEndPosition[3];
    GetClientEyeAngles(client, eyeAngles);
    GetAngleVectors(eyeAngles, lookDirection, NULL_VECTOR, NULL_VECTOR);
    for (int axis = 0; axis < 3; axis++)
    {
        lookEndPosition[axis] =
            eyePosition[axis] + lookDirection[axis] * g_fTraceDistance;
    }

    // Radar glow has two zones:
    // 1) Inside the 600-unit radar area, glow all around the player.
    // 2) Beyond that area, glow every item in the wider clear-LOS look corridor.
    //    The close-range vanilla-glow handoff always wins.
    for (int i = 0; i < itemCount; i++)
    {
        if (itemMarked[i] || !IsItemScanGlowRenderableEntity(itemEntities[i]))
        {
            continue;
        }

        float distanceSquared = GetVectorDistance(
            eyePosition,
            itemPositions[i],
            true
        );

        // Vanilla item glow takes precedence at close range, even when the
        // player is looking directly at the item.
        if (distanceSquared <= closeDistanceSquared)
        {
            continue;
        }

        bool insideRadarArea = distanceSquared <= maxDistanceSquared;
        if (!insideRadarArea
            && !IsItemScanEntityInPlayerLookCorridor(
                client,
                itemEntities[i],
                itemPositions[i],
                eyePosition,
                lookDirection,
                lookEndPosition
            ))
        {
            continue;
        }

        if (radarGlowCount < ITEM_SCAN_MAX_ITEMS)
        {
            radarGlowEntities[radarGlowCount++] = itemEntities[i];
        }
    }

    int groupRecords[ITEM_SCAN_MAX_GROUPS];
    int groupNearestItems[ITEM_SCAN_MAX_GROUPS];
    float groupNearestDistances[ITEM_SCAN_MAX_GROUPS];
    bool groupMarked[ITEM_SCAN_MAX_GROUPS];
    bool groupVisible[ITEM_SCAN_MAX_GROUPS];

    for (int group = 0; group < groupCount; group++)
    {
        groupRecords[group] = FindOrCreateItemScanGroupRecord(
            client,
            groupAnchors[group]
        );
        groupNearestItems[group] = -1;
        groupNearestDistances[group] = maxDistanceSquared + 1.0;
        groupMarked[group] = false;
        groupVisible[group] = false;

        for (int i = 0; i < itemCount; i++)
        {
            if (itemGroups[i] != group)
            {
                continue;
            }

            // A pre-existing Vocalize item mark discovers the entire pile.
            if (itemMarked[i])
            {
                groupMarked[group] = true;
                continue;
            }

            float distanceSquared = GetVectorDistance(
                eyePosition,
                itemPositions[i],
                true
            );

            if (distanceSquared > maxDistanceSquared)
            {
                continue;
            }

            if (distanceSquared < groupNearestDistances[group])
            {
                groupNearestDistances[group] = distanceSquared;
                groupNearestItems[group] = i;
            }

            // Any item in the wider Vocalize-style look corridor with clear
            // LOS counts as seen, matching the extended-range glow test.
            if (IsItemScanEntityInPlayerLookCorridor(
                client,
                itemEntities[i],
                itemPositions[i],
                eyePosition,
                lookDirection,
                lookEndPosition
            ))
            {
                groupVisible[group] = true;
            }
        }

        int record = groupRecords[group];
        if (record != -1 && (groupMarked[group] || groupVisible[group]))
        {
            // Once the player sees any item in a pile, the whole group is
            // considered found and will never produce another audio reminder.
            g_bItemScanGroupFound[client][record] = true;
        }
    }

    // Audio is exclusively a reminder for groups the player has not seen:
    // no member of the group is in the wider look corridor with clear LOS.
    // Only the closest eligible group is selected for this player.
    int selectedGroupRecord = -1;
    int selectedEntity = -1;
    float selectedDistanceSquared = maxDistanceSquared + 1.0;

    for (int group = 0; group < groupCount; group++)
    {
        int groupRecord = groupRecords[group];
        int nearestItem = groupNearestItems[group];

        if (groupRecord == -1
            || nearestItem == -1
            || groupMarked[group]
            || groupVisible[group]
            || g_bItemScanGroupFound[client][groupRecord])
        {
            continue;
        }

        if (groupNearestDistances[group] < selectedDistanceSquared)
        {
            selectedDistanceSquared = groupNearestDistances[group];
            selectedGroupRecord = groupRecord;
            selectedEntity = itemEntities[nearestItem];
        }
    }

    // No hidden, undiscovered target: stop any reminder but keep the complete
    // 360-degree radar glow set active.
    if (selectedGroupRecord == -1 || selectedEntity == -1)
    {
        StopItemScanAudio(client);
        UpdateItemScanGlowTargets(client, radarGlowEntities, radarGlowCount);
        return;
    }

    // A group change stops the old spatial sound. The global per-player
    // 10-second cooldown is deliberately preserved across target changes.
    if (g_iItemScanSoundGroup[client] != -1
        && g_iItemScanSoundGroup[client] != selectedGroupRecord)
    {
        StopItemScanAudio(client);
    }

    int activeSoundEntity = EntRefToEntIndex(g_iItemScanSoundEntityRef[client]);

    if (activeSoundEntity != INVALID_ENT_REFERENCE
        && (!IsUsableEntity(activeSoundEntity)
            || GetUsefulItem(activeSoundEntity) == ITEM_NONE
            || IsVocalizeItemMarked(activeSoundEntity)))
    {
        StopItemScanAudio(client);
    }

    if (now < g_fItemScanNextSoundTime[client])
    {
        UpdateItemScanGlowTargets(client, radarGlowEntities, radarGlowCount);
        return;
    }

    float soundPosition[3];
    if (!GetEntityAimPosition(selectedEntity, soundPosition))
    {
        StopItemScanAudio(client);
        UpdateItemScanGlowTargets(client, radarGlowEntities, radarGlowCount);
        return;
    }

    // One spatial reminder at a time. The 10-second per-player cooldown
    // prevents back-to-back clips even when the closest hidden group changes.
    StopItemScanAudio(client);

    EmitSoundToClient(
        client,
        ITEM_SCAN_SOUND,
        selectedEntity,
        ITEM_SCAN_SOUND_CHANNEL,
        SNDLEVEL_NORMAL,
        SND_NOFLAGS,
        1.0,
        SNDPITCH_NORMAL,
        -1,
        soundPosition,
        NULL_VECTOR,
        false
    );

    g_iItemScanSoundEntityRef[client] = EntIndexToEntRef(selectedEntity);
    g_iItemScanSoundGroup[client] = selectedGroupRecord;
    g_fItemScanNextSoundTime[client] = now + ITEM_SCAN_AUDIO_COOLDOWN;

    UpdateItemScanGlowTargets(client, radarGlowEntities, radarGlowCount);
}

int FindOrCreateItemScanGroupRecord(int client, const float anchor[3])
{
    float matchDistanceSquared =
        ITEM_SCAN_GROUP_MATCH_RADIUS * ITEM_SCAN_GROUP_MATCH_RADIUS;

    for (int i = 0; i < g_iItemScanGroupCount[client]; i++)
    {
        if (GetVectorDistance(
            g_fItemScanGroupPositions[client][i],
            anchor,
            true
        ) <= matchDistanceSquared)
        {
            return i;
        }
    }

    if (g_iItemScanGroupCount[client] >= ITEM_SCAN_MAX_GROUPS)
    {
        return -1;
    }

    int record = g_iItemScanGroupCount[client]++;
    g_fItemScanGroupPositions[client][record][0] = anchor[0];
    g_fItemScanGroupPositions[client][record][1] = anchor[1];
    g_fItemScanGroupPositions[client][record][2] = anchor[2];
    g_bItemScanGroupFound[client][record] = false;

    return record;
}

bool IsVocalizeItemMarked(int entity)
{
    if (!IsUsableEntity(entity) || entity >= MAX_TRACKED_ENTITIES)
    {
        return false;
    }

    int slot = FindSharedMarkerSlot(EntIndexToEntRef(entity));
    return slot != 0 && g_iSharedMarkerKind[slot] == Marker_Item;
}

bool IsItemScanEntityInPlayerLookCorridor(
    int client,
    int entity,
    const float entityPosition[3],
    const float eyePosition[3],
    const float lookDirection[3],
    const float lookEndPosition[3]
)
{
    // CollectItemScanItems already filters carried/owned and marked entities;
    // the caller also skips marked entries. Recheck only client/entity validity
    // here so each corridor candidate does not repeat the full inventory scan.
    if (!IsRealInGameClient(client) || !IsUsableEntity(entity))
    {
        return false;
    }

    float offset[3];
    MakeVectorFromPoints(eyePosition, entityPosition, offset);

    float forwardDistance = GetVectorDotProduct(offset, lookDirection);
    float viewerDistance = GetVectorLength(offset);

    // Match SmartLook: candidates must be in front of the viewer and within
    // the same maximum aim distance.
    if (forwardDistance <= 0.0 || viewerDistance > g_fTraceDistance)
    {
        return false;
    }

    // Match SmartLook's point-to-look-path test, with a wider independent
    // radius so the radar can discover several items around the aim line.
    float pathDistance = GetPointToLineSegmentDistance(
        entityPosition,
        eyePosition,
        lookEndPosition
    );
    if (pathDistance > g_fItemScanLookRadius)
    {
        return false;
    }

    // Use the same priority-aware endpoint visibility trace as Vocalize marks.
    // Walls and blocking entities reject the candidate even when it is nearby
    // on screen; other eligible items may be considered independently.
    return HasClearSmartLookViewToEntity(client, entity, SPOT_PRIORITY_ITEM);
}

void StopItemScanAudio(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    int entity = EntRefToEntIndex(g_iItemScanSoundEntityRef[client]);
    if (entity != INVALID_ENT_REFERENCE
        && IsUsableEntity(entity)
        && IsRealInGameClient(client))
    {
        EmitSoundToClient(
            client,
            ITEM_SCAN_SOUND,
            entity,
            ITEM_SCAN_SOUND_CHANNEL,
            SNDLEVEL_NORMAL,
            SND_STOP,
            1.0,
            SNDPITCH_NORMAL,
            -1,
            NULL_VECTOR,
            NULL_VECTOR,
            false
        );
    }

    g_iItemScanSoundEntityRef[client] = INVALID_ENT_REFERENCE;
    g_iItemScanSoundGroup[client] = -1;
}

void UpdateItemScanGlowTargets(
    int client,
    int glowEntities[ITEM_SCAN_MAX_ITEMS],
    int glowCount
)
{
    if (!IsRealInGameClient(client))
    {
        ClearItemScanGlow(client);
        return;
    }

    int color[3];
    if (!GetVocalizeGlowColor(client, color))
    {
        SetDefaultVocalizeGlowColor(color);
    }

    int packedColor = PackVocalizeGlowColor(color);

    // First retain only previously glowing entities that are still in radar range.
    // Compact the tracked list in place to avoid large temporary stack arrays.
    int oldCount = g_iItemScanGlowCount[client];
    int keptCount = 0;

    for (int old = 0; old < oldCount; old++)
    {
        int oldRef = g_iItemScanGlowEntityRefs[client][old];
        bool stillInRadarRange = false;

        for (int current = 0; current < glowCount; current++)
        {
            int entity = glowEntities[current];
            if (IsUsableEntity(entity)
                && EntIndexToEntRef(entity) == oldRef)
            {
                stillInRadarRange = true;
                break;
            }
        }

        if (stillInRadarRange)
        {
            g_iItemScanGlowEntityRefs[client][keptCount] = oldRef;
            g_iItemScanGlowColors[client][keptCount] =
                g_iItemScanGlowColors[client][old];
            keptCount++;
        }
        else
        {
            int oldEntity = EntRefToEntIndex(oldRef);
            if (oldEntity != INVALID_ENT_REFERENCE)
            {
                ClearItemScanGlowEntity(client, oldEntity);
            }
        }
    }

    g_iItemScanGlowCount[client] = keptCount;

    // Apply a private survivor-style glow to every newly detected nearby item. Existing
    // entries are only rewritten when the player's selected color changes.
    for (int i = 0; i < glowCount; i++)
    {
        int entity = glowEntities[i];

        if (!IsItemScanGlowRenderableEntity(entity)
            || IsItemScanEntityCarriedByAnyPlayer(entity)
            || GetUsefulItem(entity) == ITEM_NONE
            || IsVocalizeItemMarked(entity))
        {
            continue;
        }

        int entityRef = EntIndexToEntRef(entity);
        int trackedSlot = -1;

        for (int slot = 0; slot < g_iItemScanGlowCount[client]; slot++)
        {
            if (g_iItemScanGlowEntityRefs[client][slot] == entityRef)
            {
                trackedSlot = slot;
                break;
            }
        }

        if (trackedSlot != -1)
        {
            if (g_iItemScanGlowColors[client][trackedSlot] != packedColor)
            {
                ApplyItemScanGlowEntity(client, entity, color);
                g_iItemScanGlowColors[client][trackedSlot] = packedColor;
            }
            continue;
        }

        if (g_iItemScanGlowCount[client] >= ITEM_SCAN_MAX_ITEMS)
        {
            break;
        }

        ApplyItemScanGlowEntity(client, entity, color);

        int newSlot = g_iItemScanGlowCount[client]++;
        g_iItemScanGlowEntityRefs[client][newSlot] = entityRef;
        g_iItemScanGlowColors[client][newSlot] = packedColor;
    }
}

void ApplyItemScanGlowEntity(int client, int entity, const int color[3])
{
    if (!IsRealInGameClient(client)
        || !IsItemScanGlowRenderableEntity(entity)
        || IsItemScanEntityCarriedByAnyPlayer(entity)
        || GetUsefulItem(entity) == ITEM_NONE
        || IsVocalizeItemMarked(entity))
    {
        return;
    }

    // Match survivor glow exactly: type 3, unlimited engine range, steady
    // non-flashing color override, and transmit only to this radar viewer.
    SafeProxy_SetProp(entity, "m_iGlowType", 3, client);
    SafeProxy_SetProp(
        entity,
        "m_glowColorOverride",
        PackVocalizeGlowColor(color),
        client
    );

    if (HasSendProp(entity, "m_nGlowRange"))
    {
        SafeProxy_SetProp(entity, "m_nGlowRange", SURVIVOR_GLOW_RANGE, client);
    }
    if (HasSendProp(entity, "m_nGlowRangeMin"))
    {
        SafeProxy_SetProp(entity, "m_nGlowRangeMin", 0, client);
    }
    if (HasSendProp(entity, "m_bFlashing"))
    {
        SafeProxy_SetProp(entity, "m_bFlashing", 0, client);
    }

    SafeProxy_SetTransmit(entity, SafeProxyTransmit_Force, client);
}

void ClearItemScanGlowEntity(int client, int entity)
{
    if (client <= 0 || client > MaxClients
        || entity <= 0 || entity >= MAX_TRACKED_ENTITIES
        || !IsUsableEntity(entity)
        || !IsClientConnected(client))
    {
        return;
    }

    SafeProxy_UnsetProp(entity, "m_iGlowType", client);
    SafeProxy_UnsetProp(entity, "m_glowColorOverride", client);
    if (HasSendProp(entity, "m_nGlowRange"))
    {
        SafeProxy_UnsetProp(entity, "m_nGlowRange", client);
    }
    if (HasSendProp(entity, "m_nGlowRangeMin"))
    {
        SafeProxy_UnsetProp(entity, "m_nGlowRangeMin", client);
    }
    if (HasSendProp(entity, "m_bFlashing"))
    {
        SafeProxy_UnsetProp(entity, "m_bFlashing", client);
    }
    SafeProxy_UnsetTransmit(entity, client);

    // If a normal Vocalize marker exists, restore its visibility after the
    // temporary personal radar override is removed.
    SetMarkerGlowVisibilityForViewer(entity, client);
}

void ClearItemScanGlowForEntity(int targetRef)
{
    if (targetRef == INVALID_ENT_REFERENCE || targetRef == 0)
    {
        return;
    }

    int entity = EntRefToEntIndex(targetRef);

    for (int viewer = 1; viewer <= MaxClients; viewer++)
    {
        int count = g_iItemScanGlowCount[viewer];

        for (int i = 0; i < count; i++)
        {
            if (g_iItemScanGlowEntityRefs[viewer][i] != targetRef)
            {
                continue;
            }

            if (entity != INVALID_ENT_REFERENCE)
            {
                ClearItemScanGlowEntity(viewer, entity);
            }

            // Compact this viewer's tracked list, matching the marker system's
            // exact target-reference handling and preventing a stale reapply.
            for (int move = i; move < count - 1; move++)
            {
                g_iItemScanGlowEntityRefs[viewer][move] =
                    g_iItemScanGlowEntityRefs[viewer][move + 1];
                g_iItemScanGlowColors[viewer][move] =
                    g_iItemScanGlowColors[viewer][move + 1];
            }

            g_iItemScanGlowCount[viewer]--;
            g_iItemScanGlowEntityRefs[viewer][g_iItemScanGlowCount[viewer]] =
                INVALID_ENT_REFERENCE;
            g_iItemScanGlowColors[viewer][g_iItemScanGlowCount[viewer]] = 0;
            count--;
            i--;
        }
    }
}

void ClearItemScanGlowForCarriedEntities()
{
    // WeaponEquipPost can provide the newly equipped weapon entity while the
    // tracked world pickup uses a different entity reference. Re-check every
    // tracked exact entity after equip and remove only entities that are no
    // longer world items or now have an owner.
    for (int viewer = 1; viewer <= MaxClients; viewer++)
    {
        int index = 0;
        while (index < g_iItemScanGlowCount[viewer])
        {
            int targetRef = g_iItemScanGlowEntityRefs[viewer][index];
            int entity = EntRefToEntIndex(targetRef);

            if (entity == INVALID_ENT_REFERENCE
                || !IsUsableEntity(entity)
                || GetUsefulItem(entity) == ITEM_NONE
                || IsItemScanEntityCarriedByAnyPlayer(entity))
            {
                // This removes the exact EntRef from every viewer's list.
                ClearItemScanGlowForEntity(targetRef);
                continue;
            }

            index++;
        }
    }
}

void ClearItemScanGlow(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    for (int i = 0; i < g_iItemScanGlowCount[client]; i++)
    {
        int entity = EntRefToEntIndex(g_iItemScanGlowEntityRefs[client][i]);
        if (entity != INVALID_ENT_REFERENCE)
        {
            ClearItemScanGlowEntity(client, entity);
        }

        g_iItemScanGlowEntityRefs[client][i] = INVALID_ENT_REFERENCE;
        g_iItemScanGlowColors[client][i] = 0;
    }

    g_iItemScanGlowCount[client] = 0;
}

void ResetItemScanClient(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    StopItemScanAudio(client);
    ClearItemScanGlow(client);

    g_bItemScanPreferenceEnabled[client] = false;
    g_iItemScanSoundEntityRef[client] = INVALID_ENT_REFERENCE;
    g_iItemScanSoundGroup[client] = -1;
    g_fItemScanNextSoundTime[client] = 0.0;
    g_iItemScanGroupCount[client] = 0;
}

void ResetAllItemScanClients()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetItemScanClient(client);
    }
}

void ClearMarkerHealthHint(int owner)
{
    if (owner <= 0 || owner > MaxClients)
    {
        return;
    }
    if (g_bMarkerHealthHintShown[owner] && IsRealInGameClient(owner))
    {
        PrintHintText(owner, " ");
    }
    g_bMarkerHealthHintShown[owner] = false;
}

void RefreshMarkerHealth(int owner)
{
    if (!CanShowOwnMarkerHealthHint(owner))
    {
        ClearMarkerHealthHint(owner);
        return;
    }

    int target = EntRefToEntIndex(g_iMarkerTargetRef[owner]);
    char specialName[32];
    if (!GetSpecialInfectedName(target, specialName, sizeof(specialName)))
    {
        if (IsMarkedInfectedDead(target))
        {
            FinishDeadInfectedMarker(owner);
        }
        else
        {
            ClearClientMarker(owner);
        }
        return;
    }

    // Localize the infected name only; hp is universal. Never broadcast HP.
    char key[64];
    GetInfectedPhraseKey(specialName, key, sizeof(key));
    int health = target <= MaxClients
        ? GetClientHealth(target)
        : GetEntProp(target, Prop_Data, "m_iHealth");
    PrintHintText(owner, "%T %dhp", key, owner, health);
    g_bMarkerHealthHintShown[owner] = true;
}

void BroadcastSmartLookMessage(
    int vocalizer,
    UsefulItem item,
    const char[] characterName,
    bool isInfected
)
{
    char key[64];
    if (isInfected)
    {
        if (StrEqual(characterName, "A zombie", false))
            strcopy(key, sizeof(key), "Infected_A_zombie_Mark");
        else
        {
            GetInfectedPhraseKey(characterName, key, sizeof(key));
            StrCat(key, sizeof(key), "_Mark");
        }
    }
    else
    {
        GetItemPhraseKey(item, key, sizeof(key));
    }

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsHumanChatRecipient(recipient)) continue;

        char message[192];
        Format(message, sizeof(message), "%T", key, recipient);
        SendVocalChat(vocalizer, recipient, message);
    }
}

void GetInfectedPhraseKey(const char[] name, char[] key, int maxLength)
{
    // English internal labels are classification identifiers, never displayed
    // directly. Localize only at the final recipient-facing output.
    if (StrEqual(name, "Tank")) strcopy(key, maxLength, "Infected_Tank");
    else if (StrEqual(name, "Charger")) strcopy(key, maxLength, "Infected_Charger");
    else if (StrEqual(name, "Jockey")) strcopy(key, maxLength, "Infected_Jockey");
    else if (StrEqual(name, "Spitter")) strcopy(key, maxLength, "Infected_Spitter");
    else if (StrEqual(name, "Witch")) strcopy(key, maxLength, "Infected_Witch");
    else if (StrEqual(name, "Smoker")) strcopy(key, maxLength, "Infected_Smoker");
    else if (StrEqual(name, "Hunter")) strcopy(key, maxLength, "Infected_Hunter");
    else if (StrEqual(name, "Boomer")) strcopy(key, maxLength, "Infected_Boomer");
    else if (StrEqual(name, "A zombie", false)) strcopy(key, maxLength, "Infected_A_zombie");
    else strcopy(key, maxLength, "Infected_Special_Infected");
}

// Restore the original Vocalize colored chat sender. multicolors uses
// USERMSG_BLOCKHOOKS so already-localized plugin messages bypass RBS Translate.
// Each human still receives their own native SourceMod translation.
void SendVocalChat(int vocalizer, int recipient, const char[] text)
{
    if (vocalizer <= 0 || vocalizer > MaxClients || !IsClientInGame(vocalizer)) return;
    if (!GetVocalizeBooleanPreference(vocalizer, PREF_VOCALIZE_CHAT)
        || !IsHumanChatRecipient(recipient)) return;

    CPrintToChatEx(
        recipient,
        vocalizer,
        "{teamcolor}%N {default}: %s",
        vocalizer,
        text
    );
}

bool IsHumanChatRecipient(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

// One mapping for both raw vocalize concepts and recognizable VCD basenames.
// A scene fallback is deliberately conservative: require a numbered variant,
// exact stem or character-specific suffix (e.g. NiceShotGambler01.vcd).
// Preserve the legacy prefix recognition for thanks and typed warning scenes.
bool MatchesVocalPhrase(const char[] value, const char[] concept, const char[] stem, bool sceneName)
{
    if (!sceneName) return CommandStartsWith(value, concept);
    if (StrContains(value, stem, false) != 0) return false;
    if (StrContains(stem, "warn", false) == 0 || StrEqual(stem, "thanks")) return true;
    int offset = strlen(stem);
    if (value[offset] == '\0' || StrEqual(value[offset], ".vcd", false)) return true;

    static const char characterSuffixes[][] =
    {
        "gambler", "producer", "coach", "mechanic", "namvet", "biker",
        "manager", "teengirl", "nick", "rochelle", "ellis", "bill",
        "francis", "louis", "zoey"
    };
    for (int i = 0; i < sizeof(characterSuffixes); i++)
    {
        if (StrContains(value[offset], characterSuffixes[i], false) == 0)
        {
            offset += strlen(characterSuffixes[i]);
            break;
        }
    }
    if (value[offset] < '0' || value[offset] > '9') return false;
    while (value[offset] >= '0' && value[offset] <= '9') offset++;
    return value[offset] == '\0' || StrEqual(value[offset], ".vcd", false);
}

VocalPhrase GetVocalPhrase(const char[] args, bool sceneName = false)
{
    // iMT concepts use the same vocabulary, including NiceShot and NiceJob.
    if (!sceneName && StrContains(args, "iMT_", false) == 0)
    {
        return GetVocalPhrase(args[4]);
    }

    if (MatchesVocalPhrase(args, "PlayerThanks", "thanks", sceneName)) return PHRASE_THANKS;
    if (MatchesVocalPhrase(args, "PlayerNiceShot", "niceshot", sceneName)) return PHRASE_NICE_SHOT;
    if (MatchesVocalPhrase(args, "PlayerSorry", "sorry", sceneName)) return PHRASE_SORRY;
    if (MatchesVocalPhrase(args, "PlayerAskReady", "askready", sceneName)) return PHRASE_ASK_READY;
    if (MatchesVocalPhrase(args, "PlayerReady", "ready", sceneName)) return PHRASE_READY;
    if (MatchesVocalPhrase(args, "PlayerWaitHere", "waithere", sceneName)) return PHRASE_WAIT;
    if (MatchesVocalPhrase(args, "PlayerWait", "wait", sceneName)) return PHRASE_WAIT;
    if (MatchesVocalPhrase(args, "PlayerWatchOutBehind", "watchoutbehind", sceneName)) return PHRASE_BEHIND;
    if (MatchesVocalPhrase(args, "PlayerAreaClear", "areaclear", sceneName)) return PHRASE_CLEAR;
    if (MatchesVocalPhrase(args, "PlayerYouAreWelcome", "youarewelcome", sceneName)) return PHRASE_WELCOME;
    if (MatchesVocalPhrase(args, "PlayerToTheRescue", "totherescue", sceneName)) return PHRASE_COMING;
    if (MatchesVocalPhrase(args, "PlayerAnswerLostCall", "answerlostcall", sceneName)) return PHRASE_HERE;
    if (MatchesVocalPhrase(args, "PlayerStayTogether", "staytogether", sceneName)) return PHRASE_STAY_TOGETHER;
    if (MatchesVocalPhrase(args, "PlayerAlertGiveItem", "alertgiveitem", sceneName)) return PHRASE_TAKE_THIS;
    if (MatchesVocalPhrase(args, "PlayerLeadOn", "leadon", sceneName)) return PHRASE_LEAD_ON;
    if (MatchesVocalPhrase(args, "PlayerHurryUp", "hurryup", sceneName)) return PHRASE_HURRY;
    if (MatchesVocalPhrase(args, "PlayerHelp", "help", sceneName)) return PHRASE_HELP;
    if (MatchesVocalPhrase(args, "PlayerMoveOn", "moveon", sceneName)) return PHRASE_MOVE_ON;
    if (MatchesVocalPhrase(args, "PlayerFollowMe", "followme", sceneName)) return PHRASE_FOLLOW_ME;
    if (MatchesVocalPhrase(args, "PlayerBackUp", "backup", sceneName)) return PHRASE_BACK_UP;
    if (MatchesVocalPhrase(args, "PlayerCoverMe", "coverme", sceneName)) return PHRASE_COVER_ME;
    if (MatchesVocalPhrase(args, "AskForHealth2", "askforhealth", sceneName)) return PHRASE_NEED_HEALTH;
    if (MatchesVocalPhrase(args, "PlayerNiceJob", "nicejob", sceneName)) return PHRASE_NICE_JOB;
    if (MatchesVocalPhrase(args, "PlayerYellRun", "yellrun", sceneName)) return PHRASE_RUN;
    if (MatchesVocalPhrase(args, "PlayerEmphaticGo", "emphaticgo", sceneName)) return PHRASE_GO;
    if (MatchesVocalPhrase(args, "PlayerHealOther", "healother", sceneName)) return PHRASE_HEAL_OTHER;
    if (sceneName && MatchesVocalPhrase(args, "PlayerYellRun", "run", true)) return PHRASE_RUN;
    if (sceneName && MatchesVocalPhrase(args, "PlayerEmphaticGo", "go", true)) return PHRASE_GO;
    if (MatchesVocalPhrase(args, "PlayerWarnCareful", "warncareful", sceneName)) return PHRASE_WARN_CAREFUL;
    if (MatchesVocalPhrase(args, "PlayerWarnTank", "warntank", sceneName)) return PHRASE_WARN_TANK;
    if (MatchesVocalPhrase(args, "PlayerWarnCharger", "warncharger", sceneName)) return PHRASE_WARN_CHARGER;
    if (MatchesVocalPhrase(args, "PlayerWarnJockey", "warnjockey", sceneName)) return PHRASE_WARN_JOCKEY;
    if (MatchesVocalPhrase(args, "PlayerWarnSpitter", "warnspitter", sceneName)) return PHRASE_WARN_SPITTER;
    if (MatchesVocalPhrase(args, "PlayerWarnWitch", "warnwitch", sceneName)) return PHRASE_WARN_WITCH;
    if (MatchesVocalPhrase(args, "PlayerWarnSmoker", "warnsmoker", sceneName)) return PHRASE_WARN_SMOKER;
    if (MatchesVocalPhrase(args, "PlayerWarnHunter", "warnhunter", sceneName)) return PHRASE_WARN_HUNTER;
    if (MatchesVocalPhrase(args, "PlayerWarnBoomer", "warnboomer", sceneName)) return PHRASE_WARN_BOOMER;
    if (MatchesVocalPhrase(args, "PlayerAlsoWarnTank", "alsowarntank", sceneName)) return PHRASE_WARN_TANK;
    if (MatchesVocalPhrase(args, "PlayerAlsoWarnHunter", "alsowarnhunter", sceneName)) return PHRASE_WARN_HUNTER;
    if (MatchesVocalPhrase(args, "PlayerAlsoWarnSmoker", "alsowarnsmoker", sceneName)) return PHRASE_WARN_SMOKER;
    if (MatchesVocalPhrase(args, "PlayerAlsoWarnBoomer", "alsowarnboomer", sceneName)) return PHRASE_WARN_BOOMER;
    if (MatchesVocalPhrase(args, "PlayerWatchOutBehind", "behind", sceneName)) return PHRASE_BEHIND;
    if (MatchesVocalPhrase(args, "PlayerYouAreWelcome", "welcome", sceneName)) return PHRASE_WELCOME;
    if (MatchesVocalPhrase(args, "PlayerToTheRescue", "coming", sceneName)) return PHRASE_COMING;
    if (MatchesVocalPhrase(args, "PlayerAnswerLostCall", "imhere", sceneName)) return PHRASE_HERE;
    if (MatchesVocalPhrase(args, "PlayerAlertGiveItem", "giveitem", sceneName)) return PHRASE_TAKE_THIS;
    if (MatchesVocalPhrase(args, "PlayerHurryUp", "hurry", sceneName)) return PHRASE_HURRY;
    if (MatchesVocalPhrase(args, "AskForHealth2", "needhealth", sceneName)) return PHRASE_NEED_HEALTH;

    return PHRASE_NONE;
}

void GetVocalPhraseKey(VocalPhrase phrase, char[] key, int maxLength)
{
    switch (phrase)
    {
        case PHRASE_THANKS: strcopy(key, maxLength, "Vocal_THANKS");
        case PHRASE_NICE_SHOT: strcopy(key, maxLength, "Vocal_NICE_SHOT");
        case PHRASE_SORRY: strcopy(key, maxLength, "Vocal_SORRY");
        case PHRASE_ASK_READY: strcopy(key, maxLength, "Vocal_ASK_READY");
        case PHRASE_READY: strcopy(key, maxLength, "Vocal_READY");
        case PHRASE_WAIT: strcopy(key, maxLength, "Vocal_WAIT");
        case PHRASE_BEHIND: strcopy(key, maxLength, "Vocal_BEHIND");
        case PHRASE_CLEAR: strcopy(key, maxLength, "Vocal_CLEAR");
        case PHRASE_WELCOME: strcopy(key, maxLength, "Vocal_WELCOME");
        case PHRASE_COMING: strcopy(key, maxLength, "Vocal_COMING");
        case PHRASE_HERE: strcopy(key, maxLength, "Vocal_HERE");
        case PHRASE_STAY_TOGETHER: strcopy(key, maxLength, "Vocal_STAY_TOGETHER");
        case PHRASE_TAKE_THIS: strcopy(key, maxLength, "Vocal_TAKE_THIS");
        case PHRASE_LEAD_ON: strcopy(key, maxLength, "Vocal_LEAD_ON");
        case PHRASE_HURRY: strcopy(key, maxLength, "Vocal_HURRY");
        case PHRASE_HELP: strcopy(key, maxLength, "Vocal_HELP");
        case PHRASE_MOVE_ON: strcopy(key, maxLength, "Vocal_MOVE_ON");
        case PHRASE_FOLLOW_ME: strcopy(key, maxLength, "Vocal_FOLLOW_ME");
        case PHRASE_BACK_UP: strcopy(key, maxLength, "Vocal_BACK_UP");
        case PHRASE_COVER_ME: strcopy(key, maxLength, "Vocal_COVER_ME");
        case PHRASE_NEED_HEALTH: strcopy(key, maxLength, "Vocal_NEED_HEALTH");
        case PHRASE_NICE_JOB: strcopy(key, maxLength, "Vocal_NICE_JOB");
        case PHRASE_RUN: strcopy(key, maxLength, "Vocal_RUN");
        case PHRASE_GO: strcopy(key, maxLength, "Vocal_GO");
        case PHRASE_HEAL_OTHER: strcopy(key, maxLength, "Vocal_HEAL_OTHER");
        case PHRASE_WARN_CAREFUL: strcopy(key, maxLength, "Vocal_WARN_CAREFUL");
        case PHRASE_WARN_TANK: strcopy(key, maxLength, "Vocal_WARN_TANK");
        case PHRASE_WARN_CHARGER: strcopy(key, maxLength, "Vocal_WARN_CHARGER");
        case PHRASE_WARN_JOCKEY: strcopy(key, maxLength, "Vocal_WARN_JOCKEY");
        case PHRASE_WARN_SPITTER: strcopy(key, maxLength, "Vocal_WARN_SPITTER");
        case PHRASE_WARN_WITCH: strcopy(key, maxLength, "Vocal_WARN_WITCH");
        case PHRASE_WARN_SMOKER: strcopy(key, maxLength, "Vocal_WARN_SMOKER");
        case PHRASE_WARN_HUNTER: strcopy(key, maxLength, "Vocal_WARN_HUNTER");
        case PHRASE_WARN_BOOMER: strcopy(key, maxLength, "Vocal_WARN_BOOMER");
        default: strcopy(key, maxLength, "Vocal_DEFAULT");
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

int GetSmartLookTargetPriority(int client, int entity, bool infectedOnly = false)
{
    if (!IsUsableEntity(entity) || entity == client || entity == GetObservedPlayer(client))
    {
        return SPOT_PRIORITY_NONE;
    }

    char specialName[32];
    if (GetSpecialInfectedName(entity, specialName, sizeof(specialName)))
    {
        return SPOT_PRIORITY_SI;
    }

    if (infectedOnly) return SPOT_PRIORITY_NONE;
    if (GetUsefulItem(entity) != ITEM_NONE) return SPOT_PRIORITY_ITEM;
    if (IsRealInGameClient(client) && IsLivingCommonInfected(entity))
    {
        return SPOT_PRIORITY_COMMON;
    }

    return SPOT_PRIORITY_NONE;
}

int FindVisibleMarkableTarget(int client, int directEntity, bool infectedOnly = false)
{
    int candidates[3];
    candidates[0] = directEntity;
    candidates[1] = GetClientAimTarget(client, false);
    candidates[2] = TraceLookHull(client);

    int bestEntity = -1;
    int bestPriority = SPOT_PRIORITY_NONE;

    // Exact ray, aim-target and hull retain their original order within a
    // class, but must never beat a higher-priority eligible target.
    for (int i = 0; i < sizeof(candidates); i++)
    {
        int entity = candidates[i];
        if (IsDuplicateCandidate(candidates, i, entity)) continue;
        int priority = GetSmartLookTargetPriority(client, entity, infectedOnly);
        if (priority <= bestPriority) continue;
        if (!HasClearSmartLookViewToEntity(client, entity, priority)) continue;
        bestEntity = entity;
        bestPriority = priority;
        if (bestPriority == SPOT_PRIORITY_SI) return bestEntity;
    }

    // Re-run exact traces for higher classes without lower-priority targets
    // blocking them. Real geometry and other characters remain solid.
    // This also catches a large SI whose collision hull intersects the ray
    // but whose aim center lies outside the proximity radius.
    int lowestPriority = infectedOnly ? SPOT_PRIORITY_SI : SPOT_PRIORITY_ITEM;
    for (int priority = SPOT_PRIORITY_SI; priority >= lowestPriority && priority > bestPriority; priority--)
    {
        int rayEntity = -1;
        float hitPosition[3], hitNormal[3];
        TraceLookRay(client, rayEntity, hitPosition, hitNormal, priority);
        if (GetSmartLookTargetPriority(client, rayEntity, infectedOnly) == priority
            && HasClearSmartLookViewToEntity(client, rayEntity, priority))
        {
            bestEntity = rayEntity;
            bestPriority = priority;
        }
        else
        {
            int hullEntity = TraceLookHull(client, priority);
            if (GetSmartLookTargetPriority(client, hullEntity, infectedOnly) == priority
                && HasClearSmartLookViewToEntity(client, hullEntity, priority))
            {
                bestEntity = hullEntity;
                bestPriority = priority;
            }
        }
        if (bestPriority == SPOT_PRIORITY_SI) return bestEntity;
    }

    // Search the full existing aim range, not just up to the first body hit.
    // Visibility checks below still reject walls/doors for visible spotting.
    float eyePosition[3], angles[3], direction[3], lookEndPosition[3];
    GetClientEyePosition(client, eyePosition);
    GetClientEyeAngles(client, angles);
    GetAngleVectors(angles, direction, NULL_VECTOR, NULL_VECTOR);
    for (int axis = 0; axis < 3; axis++)
    {
        lookEndPosition[axis] = eyePosition[axis] + direction[axis] * g_fTraceDistance;
    }

    int nearby = FindMarkableTargetNearLookPath(client, lookEndPosition,
        false, 0.0, infectedOnly, bestPriority);
    return nearby > 0 ? nearby : bestEntity;
}

int FindMarkableTargetNearLookPath(
    int client,
    const float lookEndPosition[3],
    bool throughObstruction = false,
    float obstructionDistance = 0.0,
    bool infectedOnly = false,
    int minimumPriority = SPOT_PRIORITY_NONE
)
{
    if (g_fSmartLookProximityRadius <= 0.0 || minimumPriority >= SPOT_PRIORITY_SI)
    {
        return -1;
    }

    float eyePosition[3];
    GetClientEyePosition(client, eyePosition);

    float lookDirection[3];
    MakeVectorFromPoints(eyePosition, lookEndPosition, lookDirection);
    NormalizeVector(lookDirection, lookDirection);

    int nearestEntity = -1;
    int bestPriority = minimumPriority;
    float nearestPathDistance = g_fSmartLookProximityRadius + 1.0;
    float nearestViewerDistance = 0.0;
    int maximumEntities = GetMaxEntities();

    for (int entity = 1; entity < maximumEntities; entity++)
    {
        // Once only SI can improve or tie the current result, skip item and
        // common classification for the remaining entities.
        bool onlySI = infectedOnly || minimumPriority >= SPOT_PRIORITY_ITEM
            || bestPriority == SPOT_PRIORITY_SI;
        int priority = GetSmartLookTargetPriority(client, entity, onlySI);
        if (priority <= minimumPriority || priority < bestPriority) continue;

        float entityPosition[3];
        if (!GetEntityAimPosition(entity, entityPosition)) continue;

        float offset[3];
        MakeVectorFromPoints(eyePosition, entityPosition, offset);
        float forwardDistance = GetVectorDotProduct(offset, lookDirection);
        float viewerDistance = GetVectorLength(offset);
        // Do not select behind the viewer or beyond the existing trace range.
        // Manual obstruction candidates must also be past the original hit.
        if (forwardDistance <= 0.0 || viewerDistance > g_fTraceDistance
            || (throughObstruction && forwardDistance <= obstructionDistance))
        {
            continue;
        }

        float pathDistance = GetPointToLineSegmentDistance(entityPosition, eyePosition, lookEndPosition);
        if (pathDistance > g_fSmartLookProximityRadius) continue;

        // Rank first; use crosshair proximity and viewer distance only for
        // candidates within the same class.
        if (nearestEntity > 0 && priority == bestPriority
            && pathDistance >= nearestPathDistance - 0.01
            && (pathDistance > nearestPathDistance + 0.01
                || viewerDistance >= nearestViewerDistance))
        {
            continue;
        }

        if (!throughObstruction && !HasClearSmartLookViewToEntity(client, entity, priority))
        {
            continue;
        }

        nearestEntity = entity;
        bestPriority = priority;
        nearestPathDistance = pathDistance;
        nearestViewerDistance = viewerDistance;
    }

    if (nearestEntity > 0)
    {
        DebugLog("Smartlook proximity selected entity %d at %.1f units from the look path (priority=%d).",
            nearestEntity, nearestPathDistance, bestPriority);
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

bool TraceLookRay(int client, int &entity, float hitPosition[3], float hitNormal[3],
    int spotPriority = SPOT_PRIORITY_NONE)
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
        TraceFilter_SmartLookPriority,
        (client << 2) | spotPriority
    );

    bool didHit = TR_DidHit(trace);
    entity = -1;

    // Preserve the raw hit position for world pins and obstruction fallback.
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

int TraceLookHull(int client, int spotPriority = SPOT_PRIORITY_NONE)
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
        TraceFilter_SmartLookPriority,
        (client << 2) | spotPriority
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

// Spotting-only visibility. Other gameplay (player targeting, bot USE, etc.)
// continues to use HasClearViewToEntity with the original collision filter.
bool HasClearSmartLookViewToEntity(int viewer, int target, int priority)
{
    float eyePosition[3], targetPosition[3];
    GetClientEyePosition(viewer, eyePosition);
    if (!GetEntityAimPosition(target, targetPosition)) return false;

    Handle trace = TR_TraceRayFilterEx(eyePosition, targetPosition, MASK_SHOT,
        RayType_EndPoint, TraceFilter_SmartLookPriority, (viewer << 2) | priority);
    bool clear = !TR_DidHit(trace) || TR_GetEntityIndex(trace) == target
        || TR_GetFraction(trace) >= 0.98;
    delete trace;
    return clear;
}

bool TraceFilter_SmartLookPriority(int entity, int contentsMask, any data)
{
    // The low two bits encode the target class; the remaining bits the viewer.
    int viewer = data >> 2;
    int priority = data & 3;
    if (!TraceFilter_NoViewer(entity, contentsMask, viewer)) return false;

    if (priority > SPOT_PRIORITY_COMMON && IsLivingCommonInfected(entity)) return false;
    if (priority > SPOT_PRIORITY_ITEM && GetUsefulItem(entity) != ITEM_NONE) return false;
    return true;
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

bool IsLivingCommonInfected(int entity)
{
    if (entity <= MaxClients || !IsUsableEntity(entity)) return false;
    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, "infected", false)
        && HasEntProp(entity, Prop_Data, "m_iHealth")
        && GetEntProp(entity, Prop_Data, "m_iHealth") > 0
        && (!HasEntProp(entity, Prop_Data, "m_lifeState")
            || GetEntProp(entity, Prop_Data, "m_lifeState") == 0);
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

UsefulItem GetUsefulItemFromWeaponSpawn(int entity)
{
    if (!HasSendProp(entity, "m_weaponID"))
    {
        return ITEM_NONE;
    }

    int weaponId = GetEntProp(entity, Prop_Send, "m_weaponID");
    // L4D2's weapon_spawn m_weaponID values (the IDs are engine-defined).
    switch (weaponId)
    {
        case 1: return ITEM_PISTOL;
        case 2: return ITEM_SMG;
        case 3: return ITEM_PUMP_SHOTGUN;
        case 4: return ITEM_AUTO_SHOTGUN;
        case 5: return ITEM_RIFLE;
        case 6: return ITEM_HUNTING_RIFLE;
        case 7: return ITEM_SILENCED_SMG;
        case 8: return ITEM_CHROME_SHOTGUN;
        case 9: return ITEM_DESERT_RIFLE;
        case 10: return ITEM_MILITARY_SNIPER;
        case 11: return ITEM_SPAS_SHOTGUN;
        case 12: return ITEM_FIRST_AID;
        case 13: return ITEM_MOLOTOV;
        case 14: return ITEM_PIPE_BOMB;
        case 15: return ITEM_PAIN_PILLS;
        case 16: return ITEM_GAS_CAN;
        case 17: return ITEM_PROPANE_TANK;
        case 18: return ITEM_OXYGEN_TANK;
        case 19: return ITEM_MELEE;
        case 20: return ITEM_CHAINSAW;
        case 21: return ITEM_GRENADE_LAUNCHER;
        case 23: return ITEM_ADRENALINE;
        case 24: return ITEM_DEFIBRILLATOR;
        case 25: return ITEM_BILE_JAR;
        case 26: return ITEM_AK47;
        case 27: return ITEM_GNOME;
        case 28: return ITEM_COLA;
        case 29: return ITEM_FIREWORKS;
        case 30: return ITEM_INCENDIARY_AMMO;
        case 31: return ITEM_EXPLOSIVE_AMMO;
        case 32: return ITEM_MAGNUM;
        case 33: return ITEM_MP5;
        case 34: return ITEM_SG552;
        case 35: return ITEM_AWP;
        case 36: return ITEM_SCOUT;
        case 37: return ITEM_M60;
        case 45: return ITEM_MINIGUN;
    }

    return ITEM_NONE;
}

UsefulItem GetUsefulItem(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity) || IsCharacterEntity(entity))
    {
        return ITEM_NONE;
    }

    if (HasSendProp(entity, "m_hOwnerEntity"))
    {
        int sendOwner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
        if (sendOwner > 0)
        {
            return ITEM_NONE;
        }
    }

    if (HasEntProp(entity, Prop_Data, "m_hOwnerEntity"))
    {
        int dataOwner = GetEntPropEnt(entity, Prop_Data, "m_hOwnerEntity");
        if (dataOwner > 0)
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

    if (StrEqual(classname, "weapon_spawn", false))
    {
        UsefulItem spawnItem = GetUsefulItemFromWeaponSpawn(entity);
        if (spawnItem != ITEM_NONE)
        {
            return spawnItem;
        }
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
    if (!IsUsableEntity(entity) || !HasEntProp(entity, Prop_Data, "m_ModelName"))
    {
        return ITEM_NONE;
    }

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

void GetItemPhraseKey(UsefulItem item, char[] key, int maxLength)
{
    switch (item)
    {
        case ITEM_AMMO: strcopy(key, maxLength, "Item_AMMO");
        case ITEM_FIRST_AID: strcopy(key, maxLength, "Item_FIRST_AID");
        case ITEM_DEFIBRILLATOR: strcopy(key, maxLength, "Item_DEFIBRILLATOR");
        case ITEM_PAIN_PILLS: strcopy(key, maxLength, "Item_PAIN_PILLS");
        case ITEM_ADRENALINE: strcopy(key, maxLength, "Item_ADRENALINE");
        case ITEM_MOLOTOV: strcopy(key, maxLength, "Item_MOLOTOV");
        case ITEM_PIPE_BOMB: strcopy(key, maxLength, "Item_PIPE_BOMB");
        case ITEM_BILE_JAR: strcopy(key, maxLength, "Item_BILE_JAR");
        case ITEM_EXPLOSIVE_AMMO: strcopy(key, maxLength, "Item_EXPLOSIVE_AMMO");
        case ITEM_INCENDIARY_AMMO: strcopy(key, maxLength, "Item_INCENDIARY_AMMO");
        case ITEM_LASER_SIGHTS: strcopy(key, maxLength, "Item_LASER_SIGHTS");
        case ITEM_PISTOL: strcopy(key, maxLength, "Item_PISTOL");
        case ITEM_MAGNUM: strcopy(key, maxLength, "Item_MAGNUM");
        case ITEM_SMG: strcopy(key, maxLength, "Item_SMG");
        case ITEM_SILENCED_SMG: strcopy(key, maxLength, "Item_SILENCED_SMG");
        case ITEM_MP5: strcopy(key, maxLength, "Item_MP5");
        case ITEM_PUMP_SHOTGUN: strcopy(key, maxLength, "Item_PUMP_SHOTGUN");
        case ITEM_CHROME_SHOTGUN: strcopy(key, maxLength, "Item_CHROME_SHOTGUN");
        case ITEM_AUTO_SHOTGUN: strcopy(key, maxLength, "Item_AUTO_SHOTGUN");
        case ITEM_SPAS_SHOTGUN: strcopy(key, maxLength, "Item_SPAS_SHOTGUN");
        case ITEM_RIFLE: strcopy(key, maxLength, "Item_RIFLE");
        case ITEM_AK47: strcopy(key, maxLength, "Item_AK47");
        case ITEM_DESERT_RIFLE: strcopy(key, maxLength, "Item_DESERT_RIFLE");
        case ITEM_SG552: strcopy(key, maxLength, "Item_SG552");
        case ITEM_M60: strcopy(key, maxLength, "Item_M60");
        case ITEM_HUNTING_RIFLE: strcopy(key, maxLength, "Item_HUNTING_RIFLE");
        case ITEM_MILITARY_SNIPER: strcopy(key, maxLength, "Item_MILITARY_SNIPER");
        case ITEM_SCOUT: strcopy(key, maxLength, "Item_SCOUT");
        case ITEM_AWP: strcopy(key, maxLength, "Item_AWP");
        case ITEM_GRENADE_LAUNCHER: strcopy(key, maxLength, "Item_GRENADE_LAUNCHER");
        case ITEM_CHAINSAW: strcopy(key, maxLength, "Item_CHAINSAW");
        case ITEM_MELEE: strcopy(key, maxLength, "Item_MELEE");
        case ITEM_BASEBALL_BAT: strcopy(key, maxLength, "Item_BASEBALL_BAT");
        case ITEM_CRICKET_BAT: strcopy(key, maxLength, "Item_CRICKET_BAT");
        case ITEM_CROWBAR: strcopy(key, maxLength, "Item_CROWBAR");
        case ITEM_ELECTRIC_GUITAR: strcopy(key, maxLength, "Item_ELECTRIC_GUITAR");
        case ITEM_FIRE_AXE: strcopy(key, maxLength, "Item_FIRE_AXE");
        case ITEM_FRYING_PAN: strcopy(key, maxLength, "Item_FRYING_PAN");
        case ITEM_KATANA: strcopy(key, maxLength, "Item_KATANA");
        case ITEM_KNIFE: strcopy(key, maxLength, "Item_KNIFE");
        case ITEM_MACHETE: strcopy(key, maxLength, "Item_MACHETE");
        case ITEM_TONFA: strcopy(key, maxLength, "Item_TONFA");
        case ITEM_GAS_CAN: strcopy(key, maxLength, "Item_GAS_CAN");
        case ITEM_PROPANE_TANK: strcopy(key, maxLength, "Item_PROPANE_TANK");
        case ITEM_OXYGEN_TANK: strcopy(key, maxLength, "Item_OXYGEN_TANK");
        case ITEM_FIREWORKS: strcopy(key, maxLength, "Item_FIREWORKS");
        case ITEM_GNOME: strcopy(key, maxLength, "Item_GNOME");
        case ITEM_COLA: strcopy(key, maxLength, "Item_COLA");
        case ITEM_MINIGUN: strcopy(key, maxLength, "Item_MINIGUN");
        case ITEM_FIFTY_CAL: strcopy(key, maxLength, "Item_FIFTY_CAL");
        default: strcopy(key, maxLength, "Item_DEFAULT");
    }
}



// The emergency profile is independent of marker generation, combat, and arrival.
// Only the accepted order deadline or invalid participants/lifecycle ends it.


// Strict LOS for infected MOVE handoff only. Unlike spotting, this trace
// does not ignore lower-priority targets or accept a near-end obstruction.


// Cheap distance rejection before tracing. Use the existing living-infected
// eligibility rules, including Tank support and ghost/dead/Witch exclusion.


// Any nearby visible living SI/common can release this bot's infected MOVE.
// The marked target remains the destination/marker validity reference only.
// Stop on the first qualifying infected; never reset the whole team.


// Scene-local exemption: neither Coming nor Here can cancel other guides,
// generate bot chat, or mark items. Natural SI callouts remain unchanged.


bool IsApproachableInfected(int entity)
{
    // Common NPCs share the same guide and must still be alive.
    if (IsLivingCommonInfected(entity)) return true;

    // Witches are NPC entities, never infected clients. Include Tanks while
    // using the same living/ghost/dying checks as the shared marker system.
    if (entity <= 0 || entity > MaxClients) return false;
    char specialName[32];
    if (!GetSpecialInfectedName(entity, specialName, sizeof(specialName))
        || !HasSendProp(entity, "m_zombieClass")) return false;

    int zombieClass = GetEntProp(entity, Prop_Send, "m_zombieClass");
    return (zombieClass >= 1 && zombieClass <= 6) || zombieClass == 8;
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
    else if (IsCharacterEntity(entity))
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
    int recipient,
    int markerKey
)
{
    int sprite = CreateArrowSprite(position, spriteScale, recipient, markerKey);

    if (sprite > MaxClients && IsValidEntity(sprite))
    {
        SetVariantString("!activator");
        AcceptEntityInput(sprite, "SetParent", entity, sprite);
        EnforcePrivateEntityTransmit(sprite);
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

void EnsureMarkerSprites(int owner)
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        EnsureMarkerSpriteForRecipient(owner, recipient);
    }
}

void EnsureMarkerSpriteForRecipient(int owner, int recipient)
{
    if (!IsSpriteRecipient(recipient) || g_iMarkerKind[owner] != Marker_World)
    {
        return;
    }

    int existing = EntRefToEntIndex(g_iClientMarkerSpriteRef[owner][recipient]);
    if (existing > MaxClients && IsValidEntity(existing))
    {
        return;
    }

    float position[3];
    for (int axis = 0; axis < 3; axis++)
    {
        position[axis] = g_fMarkerWorldPosition[owner][axis];
    }
    float scale = GetDistanceBasedSpriteScale(recipient, position);
    int sprite = CreateArrowSprite(position, scale, recipient, owner);
    if (sprite > MaxClients && IsValidEntity(sprite))
    {
        g_iClientMarkerSpriteRef[owner][recipient] = EntIndexToEntRef(sprite);
    }
}

int CreateArrowSprite(float position[3], float scale, int recipient, int markerKey)
{
    char spriteAlpha[8];
    char spriteScale[16];
    char markerColor[32];
    int color[3];

    if (!GetMarkerColorForViewer(recipient, markerKey, color))
    {
        return -1;
    }
    FormatEx(markerColor, sizeof(markerColor), "%d %d %d",
        color[0], color[1], color[2]);

    Format(spriteAlpha, sizeof(spriteAlpha), "%d", g_iSpriteAlpha);
    Format(spriteScale, sizeof(spriteScale), "%.4f", GetMaterialAdjustedSpriteScale(scale));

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
    if (sprite >= MAX_TRACKED_ENTITIES)
    {
        RemoveEntity(sprite);
        return -1;
    }
    g_iVisualMarkerKey[sprite] = markerKey;
    g_iPrivateSpriteRecipient[sprite] = recipient;
    g_iPrivateSpriteEntRef[sprite] = EntIndexToEntRef(sprite);
    g_bPrivateSpriteDistanceScaled[sprite] = true;
    SDKHook(sprite, SDKHook_SetTransmit, Hook_PrivateMarkerSpriteTransmit);

    // Treat m_flSpriteScale as world-unit size instead of a multiplier of the
    // 512x512 texture dimensions.
    if (HasSendProp(sprite, "m_bWorldSpaceScale"))
    {
        SetEntProp(sprite, Prop_Send, "m_bWorldSpaceScale", 1);
    }

    DispatchKeyValue(sprite, "spawnflags", "1");
    DispatchKeyValue(sprite, "model", g_sSpriteModel);
    DispatchKeyValue(sprite, "rendercolor", markerColor);
    DispatchKeyValue(sprite, "renderamt", spriteAlpha);
    DispatchKeyValue(sprite, "scale", spriteScale);
    DispatchKeyValue(sprite, "frame", "0");
    DispatchKeyValue(sprite, "rendermode", "5");
    DispatchKeyValue(sprite, "fademindist", "-1");
    DispatchKeyValue(sprite, "fademaxdist", "0");
    DispatchKeyValueVector(sprite, "origin", position);
    DispatchSpawn(sprite);
    AcceptEntityInput(sprite, "ShowSprite");
    if (!CanViewerSeeMarker(recipient, markerKey))
    {
        AcceptEntityInput(sprite, "HideSprite");
    }

    // Marker entities may mark themselves FL_EDICT_ALWAYS/FL_EDICT_PVSCHECK while they are
    // spawned/turned on. Those optimized transmit modes bypass SetTransmit(),
    // which would make every recipient-specific copy visible to every player.
    // Clear them only after the entity is fully spawned and shown so the engine
    // performs a per-client FULLCHECK and our SDKHook_SetTransmit can filter it.
    EnforcePrivateEntityTransmit(sprite);
    return sprite;
}

void EnforcePrivateEntityTransmit(int sprite)
{
    if (IsValidEdict(sprite))
    {
        int flags = GetEdictFlags(sprite);
        int filtered = flags & ~(FL_EDICT_ALWAYS | FL_EDICT_PVSCHECK);
        if (flags != filtered)
        {
            SetEdictFlags(sprite, filtered);
        }
    }
}

public Action Hook_PrivateMarkerSpriteTransmit(int entity, int client)
{
    if (entity <= MaxClients || entity >= MAX_TRACKED_ENTITIES)
    {
        return Plugin_Continue;
    }

    int recipient = g_iPrivateSpriteRecipient[entity];
    if (recipient <= 0 || client != recipient
        || !CanViewerSeeMarker(client, g_iVisualMarkerKey[entity]))
    {
        return Plugin_Handled;
    }

    return Plugin_Continue;
}

public Action Hook_MarkerLightTransmit(int entity, int client)
{
    if (entity <= MaxClients || entity >= MAX_TRACKED_ENTITIES
        || !CanViewerSeeMarker(client, g_iVisualMarkerKey[entity]))
    {
        return Plugin_Handled;
    }
    return Plugin_Continue;
}

void SetMarkerSpriteVisibility(int spriteRef, bool visible)
{
    int sprite = EntRefToEntIndex(spriteRef);
    if (sprite <= MaxClients || !IsValidEntity(sprite))
    {
        return;
    }

    int recipient = g_iPrivateSpriteRecipient[sprite];
    if (visible && IsSpriteRecipient(recipient))
    {
        int color[3];
        if (GetMarkerColorForViewer(recipient, g_iVisualMarkerKey[sprite], color))
        {
            SetEntityRenderColor(sprite, color[0], color[1], color[2], g_iSpriteAlpha);
        }
        else
        {
            visible = false;
        }
    }

    AcceptEntityInput(sprite, visible ? "ShowSprite" : "HideSprite");
    EnforcePrivateEntityTransmit(sprite);
}

void RefreshMarkerSpritesForViewer(int viewer)
{
    if (!IsRealInGameClient(viewer))
    {
        return;
    }

    // World-point pins are owner-specific; entity pins are shared by target.
    for (int owner = 1; owner <= MaxClients; owner++)
    {
        SetMarkerSpriteVisibility(g_iClientMarkerSpriteRef[owner][viewer], CanViewerSeeMarker(viewer, owner));
    }
    for (int slot = 1; slot < MAX_TRACKED_ENTITIES; slot++)
    {
        if (g_iSharedMarkerTargetRef[slot] != INVALID_ENT_REFERENCE
            && g_iSharedMarkerTargetRef[slot] != 0)
        {
            SetMarkerSpriteVisibility(
                g_iSharedMarkerSpriteRef[slot][viewer],
                CanViewerSeeMarker(viewer, -slot)
            );
        }
    }
}

void SetMarkerGlowVisibilityForViewer(int entity, int viewer)
{
    if (!IsRealInGameClient(viewer) || entity <= 0
        || entity >= MAX_TRACKED_ENTITIES || !IsUsableEntity(entity)
        || !g_bGlowTracked[entity] || g_iGlowOwnerCount[entity] <= 0
        || g_iGlowEntRef[entity] != EntIndexToEntRef(entity))
    {
        return;
    }

    int color[3];
    bool visible = GetEntityMarkerColorForViewer(entity, viewer, color);

    if (visible)
    {
        SafeProxy_SetProp(entity, "m_iGlowType", g_iGlowType, viewer);
        SafeProxy_SetProp(entity, "m_glowColorOverride", PackVocalizeGlowColor(color), viewer);
        if (HasSendProp(entity, "m_nGlowRange"))
        {
            SafeProxy_SetProp(entity, "m_nGlowRange", g_iGlowRange, viewer);
        }
        if (HasSendProp(entity, "m_nGlowRangeMin"))
        {
            SafeProxy_SetProp(entity, "m_nGlowRangeMin", 0, viewer);
        }
        if (HasSendProp(entity, "m_bFlashing"))
        {
            SafeProxy_SetProp(entity, "m_bFlashing", 0, viewer);
        }
        SafeProxy_SetTransmit(entity, SafeProxyTransmit_Force, viewer);
    }
    else
    {
        // No custom override means the viewer keeps the game's vanilla glow.
        SafeProxy_UnsetProp(entity, "m_iGlowType", viewer);
        SafeProxy_UnsetProp(entity, "m_glowColorOverride", viewer);
        if (HasSendProp(entity, "m_nGlowRange"))
            SafeProxy_UnsetProp(entity, "m_nGlowRange", viewer);
        if (HasSendProp(entity, "m_nGlowRangeMin"))
            SafeProxy_UnsetProp(entity, "m_nGlowRangeMin", viewer);
        if (HasSendProp(entity, "m_bFlashing"))
            SafeProxy_UnsetProp(entity, "m_bFlashing", viewer);
        SafeProxy_UnsetTransmit(entity, viewer);
    }
}

void ApplyMarkerGlowVisibilityToAllViewers(int entity)
{
    for (int viewer = 1; viewer <= MaxClients; viewer++)
    {
        SetMarkerGlowVisibilityForViewer(entity, viewer);
    }
}

void ApplyMarkerGlowVisibilityToViewer(int viewer)
{
    if (!IsRealInGameClient(viewer))
    {
        return;
    }

    for (int entity = 1; entity < MAX_TRACKED_ENTITIES; entity++)
    {
        if (!g_bGlowTracked[entity] || g_iGlowOwnerCount[entity] <= 0
            || g_iGlowEntRef[entity] != EntIndexToEntRef(entity))
        {
            continue;
        }
        SetMarkerGlowVisibilityForViewer(entity, viewer);
    }
}

void ClearMarkerGlowVisibilityForEntity(int entity)
{
    if (entity <= 0 || entity >= MAX_TRACKED_ENTITIES || !IsUsableEntity(entity))
    {
        return;
    }

    for (int viewer = 1; viewer <= MaxClients; viewer++)
    {
        if (!IsClientConnected(viewer))
        {
            continue;
        }
        SafeProxy_UnsetProp(entity, "m_iGlowType", viewer);
        SafeProxy_UnsetProp(entity, "m_glowColorOverride", viewer);
        if (HasSendProp(entity, "m_nGlowRange"))
            SafeProxy_UnsetProp(entity, "m_nGlowRange", viewer);
        if (HasSendProp(entity, "m_nGlowRangeMin"))
            SafeProxy_UnsetProp(entity, "m_nGlowRangeMin", viewer);
        if (HasSendProp(entity, "m_bFlashing"))
            SafeProxy_UnsetProp(entity, "m_bFlashing", viewer);
        SafeProxy_UnsetTransmit(entity, viewer);
    }
}

void ClearMarkerGlowVisibilityOverridesForViewer(int viewer)
{
    if (viewer <= 0 || viewer > MaxClients || !IsClientConnected(viewer))
    {
        return;
    }

    for (int entity = 1; entity < MAX_TRACKED_ENTITIES; entity++)
    {
        if (!g_bGlowTracked[entity] || !IsUsableEntity(entity)
            || g_iGlowEntRef[entity] != EntIndexToEntRef(entity))
        {
            continue;
        }
        SafeProxy_UnsetProp(entity, "m_iGlowType", viewer);
        SafeProxy_UnsetProp(entity, "m_glowColorOverride", viewer);
        if (HasSendProp(entity, "m_nGlowRange"))
            SafeProxy_UnsetProp(entity, "m_nGlowRange", viewer);
        if (HasSendProp(entity, "m_nGlowRangeMin"))
            SafeProxy_UnsetProp(entity, "m_nGlowRangeMin", viewer);
        if (HasSendProp(entity, "m_bFlashing"))
            SafeProxy_UnsetProp(entity, "m_bFlashing", viewer);
        SafeProxy_UnsetTransmit(entity, viewer);
    }
}

void ResetAllMarkerGlowRuntime()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ClearMarkerGlowVisibilityOverridesForViewer(client);
        ClearSurvivorGlowsForViewer(client);
        g_fNextSurvivorGlowCheck[client] = 0.0;
        g_bVisualPreferenceCacheReady[client] = false;
        g_iCachedGlowTimeMinutes[client] = -1;
        g_bCachedTeamGlow[client] = false;
        g_bCachedVocalizeCommands[client] = false;
        g_bCachedMarkCommands[client] = false;
        g_sCachedGlowColor[client][0] = '\0';
    }
}

// Member Glow and Mark controls normal viewer visibility. Glow Time separately
// controls each viewer's mark lifetime; neither setting gates mark creation.
bool CanViewerSeeMarkerAudience(int viewer)
{
    return IsRealInGameClient(viewer)
        && GetVocalizeBooleanPreference(viewer, PREF_GLOW_AND_MARK);
}

// A marker has one creation time, but each recipient applies their own Glow
// Time to that timestamp. Zero means this viewer never sees marker visuals.
bool CanViewerSeeTimedMarker(int viewer, float createdAt)
{
    if (!CanViewerSeeMarkerAudience(viewer) || createdAt <= 0.0)
    {
        return false;
    }

    float duration = GetMarkerDurationForViewer(viewer);
    if (duration <= 0.0)
    {
        return false;
    }

    float age = GetEngineTime() - createdAt;
    return age >= 0.0 && age < duration;
}

// Entity-only exception: PData is authoritative for membership. If the native
// is unavailable, preserve the old viewer-only policy (fail closed).
// World pins and private HP hints still use CanViewerSeeTimedMarker directly.
bool CanViewerSeeSharedEntityMarker(int viewer, int slot)
{
    if (!IsRealInGameClient(viewer) || slot <= 0 || slot >= MAX_TRACKED_ENTITIES
        || g_fSharedMarkerCreatedAt[slot] <= 0.0)
    {
        return false;
    }

    if (GetFeatureStatus(FeatureType_Native, "RBSPData_IsMember") != FeatureStatus_Available
        || RBSPData_IsMember(viewer))
    {
        return CanViewerSeeTimedMarker(viewer, g_fSharedMarkerCreatedAt[slot]);
    }

    if (!g_bSharedMarkerPublicToNonmembers[slot]
        || g_bSharedMarkerBotCreated[slot]
        || (g_iSharedMarkerKind[slot] != Marker_Item
            && g_iSharedMarkerKind[slot] != Marker_Character))
    {
        return false;
    }

    float age = GetEngineTime() - g_fSharedMarkerCreatedAt[slot];
    return age >= 0.0 && age < NONMEMBER_MARKER_DURATION_SECONDS;
}

// Marker color belongs to the creator, not their visibility preference.
// Bots and clients without a saved color use the standard blue.
bool GetClientGlowMarkColor(int owner, int color[3])
{
    if (!IsRealInGameClient(owner) || !GetVocalizeGlowColor(owner, color))
    {
        SetDefaultVocalizeGlowColor(color);
    }
    return true;
}

void GetSharedEntityMarkerColor(int slot, int color[3])
{
    int packed = g_iSharedMarkerColor[slot];
    color[0] = packed & 0xFF;
    color[1] = (packed >> 8) & 0xFF;
    color[2] = (packed >> 16) & 0xFF;
}

bool GetEntityMarkerColorForViewer(int entity, int viewer, int color[3])
{
    if (!IsRealInGameClient(viewer) || !IsUsableEntity(entity))
    {
        return false;
    }

    int slot = FindSharedMarkerSlot(EntIndexToEntRef(entity));
    if (slot == 0
        || !CanViewerSeeSharedEntityMarker(viewer, slot))
    {
        return false;
    }

    GetSharedEntityMarkerColor(slot, color);
    return true;
}

bool GetMarkerColorForViewer(int viewer, int markerKey, int color[3])
{
    if (!IsRealInGameClient(viewer))
    {
        return false;
    }

    if (markerKey > 0 && markerKey <= MaxClients)
    {
        return g_iMarkerKind[markerKey] == Marker_World
            && CanViewerSeeTimedMarker(viewer, g_fClientMarkerCreatedAt[markerKey])
            && GetClientGlowMarkColor(markerKey, color);
    }

    if (markerKey < 0)
    {
        int slot = -markerKey;
        if (slot <= 0 || slot >= MAX_TRACKED_ENTITIES
            || g_iSharedMarkerTargetRef[slot] == INVALID_ENT_REFERENCE
            || g_iSharedMarkerTargetRef[slot] == 0
            || EntRefToEntIndex(g_iSharedMarkerTargetRef[slot]) != slot)
        {
            return false;
        }

        if (!CanViewerSeeSharedEntityMarker(viewer, slot))
        {
            return false;
        }

        GetSharedEntityMarkerColor(slot, color);
        return true;
    }

    return false;
}

bool CanViewerSeeMarker(int viewer, int markerKey)
{
    if (!IsRealInGameClient(viewer))
    {
        return false;
    }

    if (markerKey > 0 && markerKey <= MaxClients)
    {
        return g_iMarkerKind[markerKey] == Marker_World
            && CanViewerSeeTimedMarker(viewer, g_fClientMarkerCreatedAt[markerKey]);
    }

    if (markerKey < 0)
    {
        int slot = -markerKey;
        return slot > 0 && slot < MAX_TRACKED_ENTITIES
            && g_iSharedMarkerTargetRef[slot] != INVALID_ENT_REFERENCE
            && g_iSharedMarkerTargetRef[slot] != 0
            && EntRefToEntIndex(g_iSharedMarkerTargetRef[slot]) == slot
            && CanViewerSeeSharedEntityMarker(viewer, slot);
    }

    return false;
}

void RefreshOwnedMarkerVisuals(int owner)
{
    if (!IsRealInGameClient(owner))
    {
        return;
    }

    if (g_iMarkerKind[owner] == Marker_World)
    {
        EnsureMarkerSprites(owner);
        for (int recipient = 1; recipient <= MaxClients; recipient++)
        {
            SetMarkerSpriteVisibility(
                g_iClientMarkerSpriteRef[owner][recipient],
                CanViewerSeeMarker(recipient, owner)
            );
        }
    }
    else if (g_iMarkerKind[owner] == Marker_Item
        || g_iMarkerKind[owner] == Marker_Character)
    {
        // Entity color is a snapshot of the latest mark event. A later TAB
        // color preference change does not rewrite an existing entity mark.
        EnsureEntityMarkerVisuals(g_iMarkerTargetRef[owner]);
        RefreshEntityMarkerAudience(g_iMarkerTargetRef[owner]);
    }
}

void RefreshEntityMarkerAudience(int targetRef)
{
    if (targetRef == INVALID_ENT_REFERENCE || targetRef == 0) return;

    int entity = EntRefToEntIndex(targetRef);
    if (IsUsableEntity(entity))
    {
        ApplyMarkerGlowVisibilityToAllViewers(entity);
    }

    int slot = FindSharedMarkerSlot(targetRef);
    if (slot == 0) return;

    for (int viewer = 1; viewer <= MaxClients; viewer++)
    {
        if (IsRealInGameClient(viewer))
        {
            SetMarkerSpriteVisibility(
                g_iSharedMarkerSpriteRef[slot][viewer],
                CanViewerSeeMarker(viewer, -slot)
            );
        }
    }
}

void RefreshClientVocalizeVisualPreferences(int client)
{
    if (!IsRealInGameClient(client))
    {
        return;
    }

    bool viewerGlowEnabled = GetVocalizeBooleanPreference(client, PREF_GLOW_AND_MARK);
    int glowTimeMinutes = GetVocalizeGlowTimeMinutes(client);
    bool commands = GetVocalizeBooleanPreference(client, PREF_VOCALIZE_COMMANDS);
    bool markCommands = GetVocalizeBooleanPreference(client, PREF_MARK_COMMANDS);
    char color[16];
    if (!GetVocalizePreferenceValue(client, PREF_GLOW_COLOR, color, sizeof(color)))
    {
        color[0] = '\0';
    }

    bool firstRead = !g_bVisualPreferenceCacheReady[client];
    bool glowTimeChanged = firstRead
        || g_iCachedGlowTimeMinutes[client] != glowTimeMinutes;
    bool teamChanged = firstRead || g_bCachedTeamGlow[client] != viewerGlowEnabled;
    bool commandsDisabled = !firstRead && g_bCachedVocalizeCommands[client] && !commands;
    bool markCommandsDisabled = !firstRead && g_bCachedMarkCommands[client] && !markCommands;
    bool colorChanged = firstRead || !StrEqual(g_sCachedGlowColor[client], color, false);

    if (commandsDisabled || markCommandsDisabled)
    {
        StopVocalGuidesOwnedBy(client, true, commandsDisabled, markCommandsDisabled);
    }

    if (teamChanged || colorChanged)
    {
        // Refresh this player's color for every viewer, then refresh the set of
        // survivors this viewer is allowed to see using their own Glow and Mark.
        RefreshSurvivorGlowsForTarget(client);
        RefreshSurvivorGlowsForViewer(client);
        RefreshSurvivorGlowsForControlledBots(client);
        g_fNextSurvivorGlowCheck[client] = GetEngineTime() + SURVIVOR_GLOW_CHECK_INTERVAL;
    }

    if (colorChanged)
    {
        // Refresh this client's own marker color/state without making its
        // Glow and Mark setting a condition for other recipients.
        RefreshOwnedMarkerVisuals(client);
    }

    if (teamChanged || glowTimeChanged || colorChanged)
    {
        // Recipient visibility uses this viewer's Glow & Mark toggle and
        // their own Glow Time, independently of the mark creator.
        EnsureExistingMarkerVisualsForRecipient(client);
        ApplyMarkerGlowVisibilityToViewer(client);
        RefreshMarkerSpritesForViewer(client);
    }

    if (!GetVocalizeBooleanPreference(client, PREF_HP_HINT))
    {
        ClearMarkerHealthHint(client);
    }

    g_iCachedGlowTimeMinutes[client] = glowTimeMinutes;
    g_bCachedTeamGlow[client] = viewerGlowEnabled;
    g_bCachedVocalizeCommands[client] = commands;
    g_bCachedMarkCommands[client] = markCommands;
    strcopy(g_sCachedGlowColor[client], sizeof(g_sCachedGlowColor[]), color);
    g_bVisualPreferenceCacheReady[client] = true;
}

void RefreshSurvivorGlowsForTarget(int target)
{
    if (target <= 0 || target > MaxClients)
    {
        return;
    }

    for (int viewer = 1; viewer <= MaxClients; viewer++)
    {
        RefreshSurvivorGlowForPair(viewer, target);
    }
}

void RefreshSurvivorGlowsForControlledBots(int controller)
{
    if (!IsRealInGameClient(controller))
    {
        return;
    }

    int controllerUserId = GetClientUserId(controller);
    for (int target = 1; target <= MaxClients; target++)
    {
        if (!IsClientInGame(target)
            || !IsFakeClient(target)
            || GetClientTeam(target) != 2
            || !HasSendProp(target, "m_humanSpectatorUserID"))
        {
            continue;
        }

        if (GetEntProp(target, Prop_Send, "m_humanSpectatorUserID") == controllerUserId)
        {
            RefreshSurvivorGlowsForTarget(target);
        }
    }
}

void RefreshSurvivorGlowsForViewer(int viewer)
{
    if (!IsRealInGameClient(viewer) || g_bMarkerRoundEnded)
    {
        return;
    }

    for (int target = 1; target <= MaxClients; target++)
    {
        RefreshSurvivorGlowForPair(viewer, target);
    }
}

// Returns the human whose selected Glow Color represents this survivor.
// An idle human is represented by a SurvivorBot; read its
// m_humanSpectatorUserID so the bot can use the controlling player's color.
int GetSurvivorGlowColorOwner(int target)
{
    if (target <= 0 || target > MaxClients
        || !IsClientInGame(target)
        || GetClientTeam(target) != 2)
    {
        return 0;
    }

    if (!IsFakeClient(target))
    {
        return IsRealInGameClient(target) ? target : 0;
    }

    if (!HasSendProp(target, "m_humanSpectatorUserID"))
    {
        return 0;
    }

    int ownerUserId = GetEntProp(target, Prop_Send, "m_humanSpectatorUserID");
    if (ownerUserId <= 0)
    {
        return 0;
    }

    int owner = GetClientOfUserId(ownerUserId);
    return IsRealInGameClient(owner) ? owner : 0;
}

void RefreshSurvivorGlowForPair(int viewer, int target)
{
    if (!IsRealInGameClient(viewer)
        || !IsHealthSurvivor(target)
        || g_bMarkerRoundEnded)
    {
        RemoveSurvivorGlow(viewer, target);
        return;
    }

    int colorOwner = GetSurvivorGlowColorOwner(target);

    // An idle player's survivor bot is still that player's own survivor.
    // Never show its outline to the human controlling it.
    if (viewer == target || viewer == colorOwner)
    {
        RemoveSurvivorGlow(viewer, target);
        return;
    }

    // Glow and Mark is exclusively a viewer preference. An opted-in viewer
    // sees every eligible survivor, regardless of the target's own setting.
    bool viewerTeamGlow = GetVocalizeBooleanPreference(viewer, PREF_GLOW_AND_MARK);

    if (!viewerTeamGlow)
    {
        RemoveSurvivorGlow(viewer, target);
        return;
    }

    if (!HasEntProp(target, Prop_Send, "m_iGlowType")
        || !HasEntProp(target, Prop_Send, "m_nGlowRange")
        || !HasEntProp(target, Prop_Send, "m_glowColorOverride"))
    {
        RemoveSurvivorGlow(viewer, target);
        return;
    }

    bool blackWhite = IsBlackWhiteSurvivor(target);

    // Keep the proximity cutoff for normal standing survivors so nearby
    // outlines do not interfere with one another. Incapacitated and Black &
    // White survivors bypass it: their status outlines must remain visible
    // even when the viewer is nearby. Black & White is checked first because
    // its white warning glow must never be hidden by the normal cutoff.
    if (!IsDowned(target) && !blackWhite)
    {
        float viewerOrigin[3];
        float targetOrigin[3];
        GetClientAbsOrigin(viewer, viewerOrigin);
        GetClientAbsOrigin(target, targetOrigin);
        if (GetVectorDistance(viewerOrigin, targetOrigin) <= SURVIVOR_GLOW_DISABLE_DISTANCE)
        {
            RemoveSurvivorGlow(viewer, target);
            return;
        }
    }

    int color = 0;
    if (blackWhite)
    {
        // Black & White is the highest-priority survivor status color.
        color = SURVIVOR_GLOW_WHITE;
    }
    else
    {
        // Normal and incapacitated survivors share the same color priority:
        // target/controller's selected color, then viewer's selected color,
        // then default blue. The target's visibility toggle is irrelevant.
        GetNormalSurvivorGlowColor(
            colorOwner > 0 ? colorOwner : target,
            viewer,
            color
        );
    }

    int range = SURVIVOR_GLOW_RANGE;

    if (!g_bSurvivorGlowApplied[viewer][target])
    {
        SafeProxy_SetProp(target, "m_iGlowType", 3, viewer);
        SafeProxy_SetProp(target, "m_nGlowRange", range, viewer);
        SafeProxy_SetProp(target, "m_glowColorOverride", color, viewer);
        if (HasEntProp(target, Prop_Send, "m_nGlowRangeMin"))
        {
            SafeProxy_SetProp(target, "m_nGlowRangeMin", 0, viewer);
        }
        if (HasEntProp(target, Prop_Send, "m_bFlashing"))
        {
            SafeProxy_SetProp(target, "m_bFlashing", 0, viewer);
        }
        SafeProxy_SetTransmit(target, SafeProxyTransmit_Force, viewer);
        g_iSurvivorGlowColor[viewer][target] = color;
        g_iSurvivorGlowRange[viewer][target] = range;
        g_bSurvivorGlowApplied[viewer][target] = true;
    }
    else if (g_iSurvivorGlowColor[viewer][target] != color
        || g_iSurvivorGlowRange[viewer][target] != range)
    {
        SafeProxy_SetProp(target, "m_nGlowRange", range, viewer);
        SafeProxy_SetProp(target, "m_glowColorOverride", color, viewer);
        SafeProxy_SetProp(target, "m_iGlowType", 3, viewer);
        g_iSurvivorGlowColor[viewer][target] = color;
        g_iSurvivorGlowRange[viewer][target] = range;
    }
}

// The target/controller's selected color takes priority regardless of their
// visibility toggle. Targets without a saved color (including unowned bots)
// use the viewer's selected color, then default blue.
void GetNormalSurvivorGlowColor(int colorOwner, int viewer, int &color)
{
    int selectedColor[3];
    if (colorOwner > 0 && GetVocalizeGlowColor(colorOwner, selectedColor))
    {
        color = PackVocalizeGlowColor(selectedColor);
        return;
    }

    if (GetVocalizeGlowColor(viewer, selectedColor))
    {
        color = PackVocalizeGlowColor(selectedColor);
        return;
    }

    color = SURVIVOR_GLOW_BLUE;
}

void RemoveSurvivorGlow(int viewer, int target)
{
    if (!g_bSurvivorGlowApplied[viewer][target])
    {
        return;
    }
    g_bSurvivorGlowApplied[viewer][target] = false;
    g_iSurvivorGlowColor[viewer][target] = 0;
    g_iSurvivorGlowRange[viewer][target] = 0;

    // SafeProxy also removes overrides automatically on entity removal,
    // recipient disconnect, plugin unload and map change.
    if (!IsClientConnected(viewer) || !IsClientInGame(target))
    {
        return;
    }

    // Remove only this plugin's overrides, never restore a stale snapshot
    // or write over Realism or the game's actual glow values.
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

void ClearSurvivorGlowsForViewer(int viewer)
{
    for (int target = 1; target <= MaxClients; target++)
    {
        RemoveSurvivorGlow(viewer, target);
    }
}

void RemoveSurvivorGlowsForTarget(int target)
{
    for (int viewer = 1; viewer <= MaxClients; viewer++)
    {
        RemoveSurvivorGlow(viewer, target);
    }
}

bool IsBlackWhiteSurvivor(int client)
{
    return IsHealthSurvivor(client) && L4D_IsPlayerOnThirdStrike(client);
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
            g_iVisualMarkerKey[sprite] = 0;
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

        EnforcePrivateEntityTransmit(sprite);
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

int CreateMarkerLightForMarker(int spriteRef, int glowRef, int markerKey)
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

    if (light >= MAX_TRACKED_ENTITIES)
    {
        RemoveEntity(light);
        return INVALID_ENT_REFERENCE;
    }
    g_iVisualMarkerKey[light] = markerKey;
    char brightness[8];
    Format(brightness, sizeof(brightness), "%d", g_iMarkerLightBrightness);

    DispatchKeyValue(light, "brightness", brightness);
    DispatchKeyValueFloat(light, "distance", g_fMarkerLightDistance);
    DispatchKeyValue(light, "style", "-1");
    DispatchKeyValue(light, "_light", g_sMarkerLightColor);
    DispatchKeyValue(light, "spawnflags", "0");
    DispatchKeyValueVector(light, "origin", position);
    SDKHook(light, SDKHook_SetTransmit, Hook_MarkerLightTransmit);
    DispatchSpawn(light);
    EnforcePrivateEntityTransmit(light);
    AcceptEntityInput(light, "TurnOn");

    if (parent != INVALID_ENT_REFERENCE)
    {
        SetVariantString("!activator");
        AcceptEntityInput(light, "SetParent", parent, light);
    }

    EnforcePrivateEntityTransmit(light);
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
            g_iVisualMarkerKey[entity] = 0;
            g_iPrivateSpriteRecipient[entity] = 0;
            g_iPrivateSpriteEntRef[entity] = INVALID_ENT_REFERENCE;
            g_bPrivateSpriteDistanceScaled[entity] = false;
        }

        RemoveEntity(entity);
    }
}

int GetMarkerItemCount(int entity)
{
    if (IsUsableEntity(entity))
    {
        if (HasEntProp(entity, Prop_Data, "m_itemCount"))
        {
            return GetEntProp(entity, Prop_Data, "m_itemCount");
        }
        if (HasSendProp(entity, "m_itemCount"))
        {
            return GetEntProp(entity, Prop_Send, "m_itemCount");
        }
    }
    return -1;
}

// Shared visual slots are keyed by full entity reference, not client index.
// Private copies are keyed by viewer inside the slot, never by marker owner.
int FindSharedMarkerSlot(int targetRef)
{
    if (targetRef == INVALID_ENT_REFERENCE || targetRef == 0)
    {
        return 0;
    }

    int entity = EntRefToEntIndex(targetRef);
    if (entity <= 0 || entity >= MAX_TRACKED_ENTITIES
        || g_iSharedMarkerTargetRef[entity] != targetRef)
    {
        return 0;
    }

    return entity;
}

int GetOrCreateSharedMarkerSlot(int targetRef)
{
    int entity = EntRefToEntIndex(targetRef);
    if (!IsUsableEntity(entity) || entity >= MAX_TRACKED_ENTITIES)
    {
        return 0;
    }

    if (g_iSharedMarkerTargetRef[entity] != targetRef)
    {
        // Entity indexes can be reused. Remove stale visuals before assigning
        // this entity index to the new full EntRef.
        if (g_iSharedMarkerTargetRef[entity] != INVALID_ENT_REFERENCE
            && g_iSharedMarkerTargetRef[entity] != 0)
        {
            ClearSharedMarkerSlot(entity);
        }

        g_iSharedMarkerTargetRef[entity] = targetRef;
        g_iSharedMarkerLightRef[entity] = INVALID_ENT_REFERENCE;
        g_iSharedMarkerGlowRef[entity] = INVALID_ENT_REFERENCE;
        g_iSharedMarkerColor[entity] = SURVIVOR_GLOW_BLUE;
        g_iSharedMarkerKind[entity] = Marker_None;
        g_bSharedMarkerBotCreated[entity] = false;
        g_bSharedMarkerPublicToNonmembers[entity] = false;
        g_fSharedMarkerCreatedAt[entity] = 0.0;
        for (int recipient = 1; recipient <= MaxClients; recipient++)
        {
            g_iSharedMarkerSpriteRef[entity][recipient] = INVALID_ENT_REFERENCE;
        }
    }

    return entity;
}

void EnsureExistingMarkerVisualsForRecipient(int recipient)
{
    if (!IsSpriteRecipient(recipient))
    {
        return;
    }

    // World-point pins remain private to their creating client.
    for (int owner = 1; owner <= MaxClients; owner++)
    {
        if (g_iMarkerKind[owner] == Marker_World)
        {
            EnsureMarkerSpriteForRecipient(owner, recipient);
        }
    }

    // Entity pins are independent of the clients who originally marked them.
    for (int slot = 1; slot < MAX_TRACKED_ENTITIES; slot++)
    {
        int targetRef = g_iSharedMarkerTargetRef[slot];
        if (targetRef != INVALID_ENT_REFERENCE && targetRef != 0
            && EntRefToEntIndex(targetRef) == slot)
        {
            EnsureEntityMarkerVisuals(targetRef);
        }
    }
}

void EnsureEntityMarkerVisuals(int targetRef)
{
    int target = EntRefToEntIndex(targetRef);
    if (!IsUsableEntity(target))
    {
        return;
    }

    int slot = GetOrCreateSharedMarkerSlot(targetRef);
    if (slot == 0)
    {
        return;
    }

    // One glow lease belongs to the entity marker itself, not to each client
    // that happened to mark it. Apply the glow even if a sprite position cannot
    // be resolved for this entity.
    int glowEntity = EntRefToEntIndex(g_iSharedMarkerGlowRef[slot]);
    if (glowEntity != target)
    {
        if (g_iSharedMarkerGlowRef[slot] != INVALID_ENT_REFERENCE
            && g_iSharedMarkerGlowRef[slot] != 0)
        {
            ReleaseTrackedGlow(g_iSharedMarkerGlowRef[slot]);
        }
        g_iSharedMarkerGlowRef[slot] = AcquireMarkerGlow(target);
    }

    int firstSpriteRef = INVALID_ENT_REFERENCE;
    if (g_bSharedMarkerBotCreated[slot])
    {
        // Bot-created marks (including AutoMark's owner-0 marks) never show an
        // arrow sprite. Remove any old copies if a bot mark replaces a human one.
        for (int recipient = 1; recipient <= MaxClients; recipient++)
        {
            RemoveMarkerEntityByRef(g_iSharedMarkerSpriteRef[slot][recipient]);
            g_iSharedMarkerSpriteRef[slot][recipient] = INVALID_ENT_REFERENCE;
        }
    }
    else
    {
        float position[3];
        if (!GetEntityArrowPosition(target, position))
        {
            return;
        }

        // Human-created marks retain one distance-scaled copy per recipient.
        for (int recipient = 1; recipient <= MaxClients; recipient++)
        {
            if (!IsSpriteRecipient(recipient))
            {
                continue;
            }

            int existing = EntRefToEntIndex(g_iSharedMarkerSpriteRef[slot][recipient]);
            if (existing <= MaxClients || !IsValidEntity(existing))
            {
                float scale = GetDistanceBasedSpriteScale(recipient, position);
                g_iSharedMarkerSpriteRef[slot][recipient] =
                    CreateAttachedArrowSprite(target, position, scale, recipient, -slot);
            }

            if (firstSpriteRef == INVALID_ENT_REFERENCE)
            {
                firstSpriteRef = g_iSharedMarkerSpriteRef[slot][recipient];
            }
        }
    }

    int light = EntRefToEntIndex(g_iSharedMarkerLightRef[slot]);
    if (light <= MaxClients || !IsValidEntity(light))
    {
        g_iSharedMarkerLightRef[slot] =
            CreateMarkerLightForMarker(firstSpriteRef, targetRef, -slot);
    }
}

void ClearSharedMarkerSlot(int slot)
{
    if (slot <= 0 || slot >= MAX_TRACKED_ENTITIES
        || g_iSharedMarkerTargetRef[slot] == INVALID_ENT_REFERENCE
        || g_iSharedMarkerTargetRef[slot] == 0)
    {
        return;
    }

    RemoveMarkerEntityByRef(g_iSharedMarkerLightRef[slot]);
    g_iSharedMarkerLightRef[slot] = INVALID_ENT_REFERENCE;

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        RemoveMarkerEntityByRef(g_iSharedMarkerSpriteRef[slot][recipient]);
        g_iSharedMarkerSpriteRef[slot][recipient] = INVALID_ENT_REFERENCE;
    }

    int glowRef = g_iSharedMarkerGlowRef[slot];
    g_iSharedMarkerGlowRef[slot] = INVALID_ENT_REFERENCE;
    ReleaseTrackedGlow(glowRef);

    g_iSharedMarkerTargetRef[slot] = INVALID_ENT_REFERENCE;
    g_iSharedMarkerColor[slot] = SURVIVOR_GLOW_BLUE;
    g_iSharedMarkerKind[slot] = Marker_None;
    g_bSharedMarkerBotCreated[slot] = false;
    g_bSharedMarkerPublicToNonmembers[slot] = false;
    g_fSharedMarkerCreatedAt[slot] = 0.0;
}

void ClearSharedEntityMarker(int targetRef)
{
    int slot = FindSharedMarkerSlot(targetRef);
    if (slot != 0)
    {
        ClearSharedMarkerSlot(slot);
    }
}

void UpdateSharedEntityMarker(int markerClient, int targetRef, MarkerKind kind)
{
    int slot = GetOrCreateSharedMarkerSlot(targetRef);
    if (slot == 0)
    {
        return;
    }

    int color[3];
    GetClientGlowMarkColor(markerClient, color);

    // One shared creation timestamp is evaluated against each viewer's own
    // Glow Time. A new mark event refreshes that timestamp for everyone.
    g_iSharedMarkerColor[slot] = PackVocalizeGlowColor(color);
    g_iSharedMarkerKind[slot] = kind;
    g_bSharedMarkerBotCreated[slot] = markerClient == 0
        || IsSurvivorBotClient(markerClient);
    // Snapshot sharing permission on the latest actual mark, not the owner's
    // client slot. Shared marks may outlive the creator or their HP target.
    g_bSharedMarkerPublicToNonmembers[slot] = !g_bSharedMarkerBotCreated[slot]
        && IsRealInGameClient(markerClient)
        && GetVocalizeBooleanPreference(markerClient, PREF_GLOW_AND_MARK);
    RefreshSharedEntityMarkerLifetime(slot, targetRef, kind);
}

// Refresh a shared mark without changing its color or human/bot origin.
void RefreshSharedEntityMarkerLifetime(int slot, int targetRef, MarkerKind kind)
{
    g_fSharedMarkerCreatedAt[slot] = GetEngineTime();

    int itemCount = kind == Marker_Item
        ? GetMarkerItemCount(EntRefToEntIndex(targetRef))
        : -1;
    for (int owner = 1; owner <= MaxClients; owner++)
    {
        if (g_iMarkerKind[owner] == kind
            && g_iMarkerTargetRef[owner] == targetRef)
        {
            if (kind == Marker_Item)
            {
                g_iMarkerItemCount[owner] = itemCount;
            }
            StartClientMarkerTimer(owner, MAX_GLOW_TIME_SECONDS);
        }
    }

    EnsureEntityMarkerVisuals(targetRef);
    RefreshEntityMarkerAudience(targetRef);
}

void BeginPersistentEntityMarker(int owner, int target, MarkerKind kind, bool visualOnly = false)
{
    char specialName[32];
    bool isSpecial = kind == Marker_Character
        && GetSpecialInfectedName(target, specialName, sizeof(specialName));
    bool isCommon = kind == Marker_Character && IsRealInGameClient(owner)
        && IsLivingCommonInfected(target);
    if ((kind == Marker_Item && (!IsVocalMarkerOwner(owner) || GetUsefulItem(target) == ITEM_NONE))
        || (kind == Marker_Character && !isSpecial && !isCommon)
        || (kind != Marker_Item && kind != Marker_Character))
    {
        return;
    }

    int targetRef = EntIndexToEntRef(target);
    if (visualOnly) DetachGuidesForVisualOnlyMark(owner);

    bool sameOwnerMarker = g_iMarkerKind[owner] == kind
        && g_iMarkerTargetRef[owner] == targetRef;
    if (!sameOwnerMarker)
    {
        // Per-client state exists only for that client's HP hint and guide.
        // Clearing it must not clear the entity's shared mark/timestamp.
        ClearClientMarker(owner);
        g_iMarkerKind[owner] = kind;
        g_iMarkerTargetRef[owner] = targetRef;
    }

    if (isSpecial && IsRealInGameClient(owner))
    {
        GetInfectedPhraseKey(specialName, g_sMarkerHealthPhrase[owner],
            sizeof(g_sMarkerHealthPhrase[]));
    }
    if (kind == Marker_Item)
    {
        g_iMarkerItemCount[owner] = GetMarkerItemCount(target);
    }

    // The shared mark timestamp is independent of the creator's preferences.
    // UpdateSharedEntityMarker also snapshots non-member sharing permission
    // and refreshes matching private guide/HP state.
    UpdateSharedEntityMarker(owner, targetRef, kind);
}

void BeginWorldPointMarker(int owner, const float position[3], bool visualOnly = false)
{
    if (!IsRealInGameClient(owner))
    {
        return;
    }

    if (visualOnly) DetachGuidesForVisualOnlyMark(owner);
    ClearClientMarker(owner);
    g_iMarkerKind[owner] = Marker_World;
    g_fClientMarkerCreatedAt[owner] = GetEngineTime();
    for (int axis = 0; axis < 3; axis++)
    {
        g_fMarkerWorldPosition[owner][axis] = position[axis];
    }
    EnsureMarkerSprites(owner);
    g_iClientMarkerLightRef[owner] = CreateMarkerLightForMarker(
        GetFirstValidClientMarkerSpriteRef(owner), INVALID_ENT_REFERENCE, owner);
    StartClientMarkerTimer(owner, MAX_GLOW_TIME_SECONDS);
}

void MaintainPersistentMarker(int owner)
{
    MarkerKind kind = g_iMarkerKind[owner];
    if (kind == Marker_None)
    {
        return;
    }
    if (!IsVocalMarkerOwner(owner)
        || (kind == Marker_World && !IsRealInGameClient(owner)))
    {
        ClearClientMarker(owner);
        return;
    }

    int targetRef = g_iMarkerTargetRef[owner];
    int target = EntRefToEntIndex(targetRef);
    if (kind == Marker_Item)
    {
        if (!IsUsableEntity(target) || GetUsefulItem(target) == ITEM_NONE)
        {
            ClearSharedEntityMarker(targetRef);
            ClearClientMarker(owner);
            return;
        }

        int count = GetMarkerItemCount(target);
        if (g_iMarkerItemCount[owner] > 0 && count >= 0
            && count < g_iMarkerItemCount[owner])
        {
            ClearSharedEntityMarker(targetRef);
            ClearClientMarker(owner);
            return;
        }
        g_iMarkerItemCount[owner] = count;
    }
    else if (kind == Marker_Character)
    {
        // A dying Tank can briefly reset its HP. Do not allow a new mark
        // until the next spawn, even if that dying state later clears.
        if (IsDyingTank(target))
        {
            g_bHealthTargetDead[target] = true;
        }
        if (IsMarkedInfectedDead(target))
        {
            ClearSharedEntityMarker(targetRef);
            FinishDeadInfectedMarker(owner);
            return;
        }
        // Validate both human and bot SI pins, even when no HP is displayed.
        char specialName[32];
        if (!GetSpecialInfectedName(target, specialName, sizeof(specialName))
            && !(IsRealInGameClient(owner) && IsLivingCommonInfected(target)))
        {
            ClearSharedEntityMarker(targetRef);
            ClearClientMarker(owner);
            return;
        }
    }
    else if (kind == Marker_World)
    {
        if (g_fClientMarkerCreatedAt[owner] <= 0.0
            || GetEngineTime() - g_fClientMarkerCreatedAt[owner] >= MAX_GLOW_TIME_SECONDS)
        {
            ClearClientMarker(owner);
            return;
        }

        EnsureMarkerSprites(owner);
        for (int recipient = 1; recipient <= MaxClients; recipient++)
        {
            SetMarkerSpriteVisibility(
                g_iClientMarkerSpriteRef[owner][recipient],
                CanViewerSeeMarker(recipient, owner)
            );
        }
    }
}

void MaintainSharedEntityMarkers()
{
    float now = GetEngineTime();
    for (int slot = 1; slot < MAX_TRACKED_ENTITIES; slot++)
    {
        int targetRef = g_iSharedMarkerTargetRef[slot];
        if (targetRef == INVALID_ENT_REFERENCE || targetRef == 0)
        {
            continue;
        }

        if (g_fSharedMarkerCreatedAt[slot] <= 0.0
            || now - g_fSharedMarkerCreatedAt[slot] >= MAX_GLOW_TIME_SECONDS)
        {
            ClearSharedMarkerSlot(slot);
            continue;
        }

        int target = EntRefToEntIndex(targetRef);
        if (target != slot || !IsUsableEntity(target))
        {
            ClearSharedMarkerSlot(slot);
            continue;
        }

        if (g_iSharedMarkerKind[slot] == Marker_Item)
        {
            if (GetUsefulItem(target) == ITEM_NONE)
            {
                ClearSharedMarkerSlot(slot);
                continue;
            }
        }
        else if (g_iSharedMarkerKind[slot] == Marker_Character)
        {
            char specialName[32];
            bool isSpecial = GetSpecialInfectedName(target, specialName, sizeof(specialName));
            bool isCommon = !isSpecial && IsLivingCommonInfected(target);
            if (IsMarkedInfectedDead(target) || (!isSpecial && !isCommon))
            {
                ClearSharedMarkerSlot(slot);
                continue;
            }
        }
        else
        {
            ClearSharedMarkerSlot(slot);
            continue;
        }

        EnsureEntityMarkerVisuals(targetRef);
        // Expiry is per viewer, so refresh the glow and each recipient's pin
        // visibility on the maintenance tick. Never clear a shared mark just
        // because one creator's or viewer's selected duration has elapsed.
        RefreshEntityMarkerAudience(targetRef);
    }
}

void StartClientMarkerTimer(int client, float duration)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    if (duration <= 0.0)
    {
        return;
    }
    if (duration > MAX_GLOW_TIME_SECONDS)
    {
        duration = MAX_GLOW_TIME_SECONDS;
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

void ClearClientMarkersForTarget(int target, bool killed = false)
{
    if (!IsUsableEntity(target))
    {
        return;
    }

    int targetRef = EntIndexToEntRef(target);
    if (targetRef == INVALID_ENT_REFERENCE)
    {
        return;
    }

    InvalidateVocalGuideTarget(targetRef);
    for (int client = 1; client <= MaxClients; client++)
    {
        if (g_iMarkerTargetRef[client] == targetRef)
        {
            if (killed && g_iMarkerKind[client] == Marker_Character)
            {
                FinishDeadInfectedMarker(client);
            }
            else
            {
                ClearClientMarker(client);
            }
        }
    }

    // The marked entity owns one shared glow, cleared only when the entity
    // itself is invalidated/killed or its maximum retention window expires.
    ClearSharedEntityMarker(targetRef);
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

    for (int slot = 1; slot < MAX_TRACKED_ENTITIES; slot++)
    {
        RemoveMarkerEntityByRef(g_iSharedMarkerSpriteRef[slot][recipient]);
        g_iSharedMarkerSpriteRef[slot][recipient] = INVALID_ENT_REFERENCE;
    }
}

void ClearClientMarker(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    if (IsRealInGameClient(client)) StopInfectedApproachGuidesForClient(client, true);
    g_iClientMarkerGeneration[client]++;
    if (g_bMarkerHealthHintShown[client] && IsRealInGameClient(client))
    {
        PrintHintText(client, " ");
    }
    g_bMarkerHealthHintShown[client] = false;
    g_sMarkerHealthPhrase[client][0] = '\0';

    g_iMarkerKind[client] = Marker_None;
    g_iMarkerTargetRef[client] = INVALID_ENT_REFERENCE;
    g_iMarkerItemCount[client] = -1;
    g_fClientMarkerCreatedAt[client] = 0.0;

    // Only world-point visuals are client-owned. Entity marker visuals and
    // their shared timestamp are deliberately not released with this client's state.
    RemoveMarkerEntityByRef(g_iClientMarkerLightRef[client]);
    g_iClientMarkerLightRef[client] = INVALID_ENT_REFERENCE;

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        RemoveMarkerEntityByRef(g_iClientMarkerSpriteRef[client][recipient]);
        g_iClientMarkerSpriteRef[client][recipient] = INVALID_ENT_REFERENCE;
    }
}

void ReleaseTrackedGlow(int entRef)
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

int AcquireMarkerGlow(int entity)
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
    }

    g_iGlowOwnerCount[entity]++;
    ApplyMarkerGlowVisibilityToAllViewers(entity);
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

    if (IsUsableEntity(entity)
        && g_iGlowEntRef[entity] == EntIndexToEntRef(entity))
    {
        // All glow changes are viewer-specific SafeProxy overrides. Removing
        // the marker clears only those overrides and leaves global game props
        // untouched.
        ClearMarkerGlowVisibilityForEntity(entity);
    }

    g_bGlowTracked[entity] = false;
    g_iGlowEntRef[entity] = INVALID_ENT_REFERENCE;
    g_iGlowOwnerCount[entity] = 0;
}

bool HasSendProp(int entity, const char[] property)
{
    return GetEntSendPropOffs(entity, property) != -1;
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

// Only claim a chat slot immediately before broadcasting. A rejected call
// does not extend the window, and never gates marking or vocalizing.
bool TryUseVocalChatCooldown(int client)
{
    if (client <= 0 || client > MaxClients || !IsClientInGame(client))
    {
        return false;
    }

    if (IsFakeClient(client)) return false;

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
            "[RBS VOCALIZE DEBUG] %T",
            g_bDebug ? "Debug_Enabled" : "Debug_Disabled",
            client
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

    char buffer[512];
    VFormat(buffer, sizeof(buffer), format, 2);
    PrintToServer("[RBS VOCALIZE] %s", buffer);
}

void VocalGuideWeaponEquipped(int client, int weapon)
{
    if (!IsAliveSurvivor(client) || !IsUsableEntity(weapon)) return;
    int ref = EntIndexToEntRef(weapon);
    for (int bot = 1; bot <= MaxClients; bot++)
        if (g_bGuideDetachedFromMarker[bot] && g_iBotPositionGuidePurpose[bot] == BotPositionGuide_Inspect
            && g_iSmartLookGuideTargetRef[bot] == ref) StopBotPositionGuide(bot, true);
}

void YieldVocalGuideToSafety(int bot)
{
    ResetCallerGuideStuck(bot);
    g_bVocalSafetyYield[bot] = true;
    ClearBotLook(bot);
    g_iBotItemUsePending[bot] = ITEM_NONE;
    g_bSmartLookForceUseActive[bot] = false;
    g_fSmartLookLastUseCommandAt[bot] = 0.0;
    if (IsEmergencyGuidePurpose(g_iBotPositionGuidePurpose[bot]))
    {
        if (g_bSmartLookGuideCommandActive[bot]) ResetSurvivorBotCommand(bot);
        g_bSmartLookGuideCommandActive[bot] = false;
        g_fBotPositionGuideNextRefresh[bot] = 0.0;
        ClearBotHaste(bot);
    }
    else if (g_iSmartLookGuidePhase[bot] != SmartLookGuide_None || g_bSmartLookGuideCommandActive[bot])
        StopBotPositionGuide(bot, true);
}

bool ApplyVocalGuideInput(int client, int &buttons, float vel[3], float angles[3])
{
    // Emergency movement owns input only while its accepted order is active.
    if (IsEmergencyGuidePurpose(g_iBotPositionGuidePurpose[client]))
    {
        return ApplyEmergencyGuideInput(client, buttons, vel, angles)
            ? true : false;
    }

    bool changedLook = ApplyBotLookCommand(client, buttons, angles);

    // Leave an existing progression-button USE request untouched.
    if (!g_bSmartLookForceUseActive[client])
    {
        if (g_iBotItemUsePending[client] != ITEM_NONE)
        {
            UsefulItem item = g_iBotItemUsePending[client];
            g_iBotItemUsePending[client] = ITEM_NONE;
            if (TryBotItemUse(client, item, buttons, angles)) return true;
        }
        return changedLook;
    }

    // Consume the request immediately. IN_USE is injected into this command
    // frame only, so the bot taps USE once instead of holding it.
    g_bSmartLookForceUseActive[client] = false;

    if (!IsClientInGame(client)
        || !IsFakeClient(client)
        || GetClientTeam(client) != 2
        || !IsPlayerAlive(client))
    {
        return false;
    }

    float now = GetGameTime();

    // Keep a short announce-style attribution window. Some progression
    // outputs do not report the Survivor directly as their activator.
    g_fSmartLookLastUseCommandAt[client] = now;
    buttons |= IN_USE;


    return true;
}

void GetBotUseItemClass(UsefulItem item, char[] classname, int maxLength)
{
    classname[0] = '\0';
    switch (item)
    {
        case ITEM_AMMO: strcopy(classname, maxLength, "weapon_ammo_spawn");
        case ITEM_EXPLOSIVE_AMMO: strcopy(classname, maxLength, "upgrade_ammo_explosive");
        case ITEM_INCENDIARY_AMMO: strcopy(classname, maxLength, "upgrade_ammo_incendiary");
        case ITEM_LASER_SIGHTS: strcopy(classname, maxLength, "upgrade_laser_sight");
    }
}

UsefulItem GetBotGuideUseItem(int target)
{
    if (target <= MaxClients || !IsUsableEntity(target)) return ITEM_NONE;

    UsefulItem item = GetUsefulItem(target);
    char expected[64], actual[64];
    GetBotUseItemClass(item, expected, sizeof(expected));
    if (expected[0] == '\0') return ITEM_NONE;

    GetEntityClassname(target, actual, sizeof(actual));
    return StrEqual(actual, expected, false) ? item : ITEM_NONE;
}

bool HasBotReachedGuideTarget(int bot, int target, const float pos[3], float originDistance)
{
    if (g_iBotPositionGuidePurpose[bot] == BotPositionGuide_ApproachInfected) return false;
    if (originDistance > g_fSmartLookBotGuideCloseDistance) return false;
    if (IsCallerGuidePurpose(g_iBotPositionGuidePurpose[bot]))
    {
        float origin[3];
        GetClientAbsOrigin(bot, origin);
        return FloatAbs(origin[2] - pos[2]) <= EMERGENCY_CONTACT_HEIGHT
            && HasClearViewToEntity(bot, target);
    }
    if (g_iBotPositionGuidePurpose[bot] != BotPositionGuide_Inspect
        || GetBotGuideUseItem(target) == ITEM_NONE) return true;

    float eye[3];
    GetClientEyePosition(bot, eye);
    return GetVectorDistance(eye, pos) <= g_fBotAmmoUseDistance
        && HasClearViewToEntity(bot, target);
}

bool TryBotItemUse(int bot, UsefulItem item, int &buttons, float angles[3])
{
    if (!CanBotAcceptPositionGuide(bot) || SurvivorNeedsImmediateHelp(bot))
    {
        return false;
    }

    char classname[64];
    GetBotUseItemClass(item, classname, sizeof(classname));
    if (classname[0] == '\0') return false;

    float eye[3], pos[3], bestPos[3];
    GetClientEyePosition(bot, eye);
    float bestDistance = g_fBotAmmoUseDistance;
    int best = -1;
    int entity = -1;
    while ((entity = FindEntityByClassname(entity, classname)) != -1)
    {
        if (!GetEntityAimPosition(entity, pos)) continue;
        float distance = GetVectorDistance(eye, pos);
        if (distance <= 1.0 || distance > bestDistance) continue;
        if (!HasClearViewToEntity(bot, entity)) continue;
        best = entity;
        bestDistance = distance;
        for (int axis = 0; axis < 3; axis++) bestPos[axis] = pos[axis];
    }
    if (best == -1) return false;

    float direction[3];
    MakeVectorFromPoints(eye, bestPos, direction);
    GetVectorAngles(direction, angles);
    angles[2] = 0.0;
    BeginBotLookAngles(bot, angles);
    buttons |= IN_USE;

    return true;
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

bool AnyBotPositionGuideCommandActive()
{
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (g_bSmartLookGuideCommandActive[bot]
            && !IsEmergencyGuidePurpose(g_iBotPositionGuidePurpose[bot]))
        {
            return true;
        }
    }

    return false;
}

void StopAllBotPositionGuides(bool force = false)
{
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (g_iSmartLookGuidePhase[bot] != SmartLookGuide_None
            || g_bSmartLookGuideCommandActive[bot]
            || g_bSmartLookForceUseActive[bot])
        {
            StopBotPositionGuide(bot, true, force);
        }
    }
}

bool IsActiveBotPositionGuide()
{
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (IsEmergencyGuidePurpose(g_iBotPositionGuidePurpose[bot])) continue;
        if (g_iSmartLookGuidePhase[bot] != SmartLookGuide_None
            || g_bSmartLookGuideCommandActive[bot]
            || g_bSmartLookForceUseActive[bot])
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
            // The first six are progression entities by class alone. Dynamic
            // props are accepted only when their targetname looks event-like.
            return i < 6 ? 2 : 1;
        }
    }

    return 0;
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

void StopGuidesForBotProgressionUse(int bot)
{
    if (!IsSurvivorBotClient(bot) || !IsActiveBotPositionGuide())
    {
        return;
    }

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

    StopGuidesForBotProgressionUse(bot);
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

    StopGuidesForBotProgressionUse(bot);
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
        StopGuidesForBotProgressionUse(bot);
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
        StopGuidesForBotProgressionUse(bot);
    }
}

public void Event_GuideWeaponFire(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client > 0 && client <= MaxClients) ClearBotLook(client);
    StopInfectedApproachGuidesForClient(client);
}

void StopInfectedApproachGuidesForClient(int client, bool markerCleanup = false)
{
    if (client <= 0 || client > MaxClients || !IsClientInGame(client)) return;

    int userId = GetClientUserId(client);
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (g_iBotPositionGuidePurpose[bot] == BotPositionGuide_ApproachInfected
            && (bot == client || g_iSmartLookGuideOwnerUserId[bot] == userId)
            && (!markerCleanup || !g_bGuideDetachedFromMarker[bot]))
        {
            StopBotPositionGuide(bot, true);
        }
    }
}

// A confirmed hit selects the exact SI using the same human visual marker
// path as manual SmartLook. Do not retrace aim or trigger voice/chat/orders.
void SelectAutoMarkHitTarget(int shooter, int target)
{
    if (!g_bVocalMapActive || g_bMarkerRoundEnded
        || target <= 0 || target >= MAX_TRACKED_ENTITIES
        || !IsRealInGameClient(shooter) || !IsHealthSurvivor(shooter))
    {
        return;
    }

    char specialName[32];
    if (!GetSpecialInfectedName(target, specialName, sizeof(specialName)))
    {
        return;
    }

    int targetRef = EntIndexToEntRef(target);
    if (targetRef == INVALID_ENT_REFERENCE || targetRef == 0)
    {
        return;
    }

    // TAB is the only preference authority. Missing or OFF never marks.
    if (!GetVocalizeBooleanPreference(shooter, PREF_AUTOMARK))
    {
        return;
    }

    int slot = FindSharedMarkerSlot(targetRef);
    bool sameTarget = g_iMarkerKind[shooter] == Marker_Character
        && g_iMarkerTargetRef[shooter] == targetRef;

    // Never skip conversion of a spawn/bot mark to a human SmartLook mark.
    // Avoid repeatedly refreshing the shared visuals for automatic fire.
    if (sameTarget && slot != 0 && !g_bSharedMarkerBotCreated[slot])
    {
        float duration = GetMarkerDurationForViewer(shooter);
        if (duration <= 0.0
            || GetEngineTime() - g_fSharedMarkerCreatedAt[slot] < duration)
        {
            return;
        }
    }

    // Exactly the same visual marker routine used by HandleManualSmartLook.
    // visualOnly preserves detached guides and does not issue new bot orders.
    BeginPersistentEntityMarker(shooter, target, Marker_Character, true);
    ClearAutomaticSIMarkPending(target, targetRef);
    if (GetVocalizeBooleanPreference(shooter, PREF_HP_HINT))
    {
        RefreshMarkerHealth(shooter);
    }
}

public void Event_PlayerHurt(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));

    // Reuse the existing player_hurt hook; do not add a common-infected hook.
    if (client > 0 && client <= MaxClients && IsClientInGame(client)
        && GetClientTeam(client) == 3 && event.GetInt("health") > 0
        && event.GetInt("dmg_health") > 0)
    {
        int attacker = GetClientOfUserId(event.GetInt("attacker"));
        // No damage-type filter: the selector validates the human survivor.
        SelectAutoMarkHitTarget(attacker, client);
    }

    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || !IsFakeClient(client)
        || GetClientTeam(client) != 2)
    {
        return;
    }

    ClearBotLook(client);
    // Taking damage means real gameplay has priority over optional SmartLook.
    // Cancel at any phase and release any active native order immediately.
    if (g_iSmartLookGuidePhase[client] != SmartLookGuide_None)
    {
        StopBotPositionGuide(client, true);
    }
}

bool TryReserveBotMovementOrder()
{
    if (!IsBotMovementOrderReady()) return false;
    g_fNextBotMovementOrderAt = GetGameTime() + BOT_MOVEMENT_ORDER_COOLDOWN;
    return true;
}

bool IsEmergencyGuidePurpose(BotPositionGuidePurpose purpose)
{
    return purpose == BotPositionGuide_EmergencyHelp;
}

bool IsCallerGuidePurpose(BotPositionGuidePurpose purpose)
{
    return purpose == BotPositionGuide_ComeToCaller || IsEmergencyGuidePurpose(purpose);
}

bool IsMarkGuidePurpose(BotPositionGuidePurpose purpose)
{
    return purpose == BotPositionGuide_Inspect || purpose == BotPositionGuide_ApproachInfected;
}

bool IsGuideCommandEnabled(int caller, BotPositionGuidePurpose purpose)
{
    if (IsMarkGuidePurpose(purpose))
    {
        return GetVocalizeBooleanPreference(caller, PREF_MARK_COMMANDS);
    }
    return GetVocalizeBooleanPreference(caller, PREF_VOCALIZE_COMMANDS);
}

void StartBotHaste(int bot)
{
    if (!CanBotAcceptPositionGuide(bot) || SurvivorNeedsImmediateHelp(bot)
        || !HasSendProp(bot, BOT_HASTE_PROP))
    {
        return;
    }

    int userId = GetClientUserId(bot);
    float current = GetEntPropFloat(bot, Prop_Send, BOT_HASTE_PROP);
    if (current <= 0.0)
    {
        return;
    }

    // Never multiply our own boosted value a second time.
    if (g_iBotHasteUserId[bot] != userId
        || FloatAbs(current - g_fBotHasteApplied[bot]) > 0.001)
    {
        g_fBotHasteOriginal[bot] = current;
        g_fBotHasteApplied[bot] = current * g_fBotHasteMultiplier;
        SetEntPropFloat(bot, Prop_Send, BOT_HASTE_PROP, g_fBotHasteApplied[bot]);
    }
    g_iBotHasteUserId[bot] = userId;
}

void ClearBotHaste(int bot)
{
    if (g_iBotHasteUserId[bot] != 0
        && IsClientInGame(bot)
        && GetClientUserId(bot) == g_iBotHasteUserId[bot]
        && HasSendProp(bot, BOT_HASTE_PROP))
    {
        // Only undo our own value; do not clobber another plugin's changes.
        float current = GetEntPropFloat(bot, Prop_Send, BOT_HASTE_PROP);
        if (FloatAbs(current - g_fBotHasteApplied[bot]) <= 0.001)
        {
            SetEntPropFloat(bot, Prop_Send, BOT_HASTE_PROP, g_fBotHasteOriginal[bot]);
        }
    }
    g_iBotHasteUserId[bot] = 0;
    g_fBotHasteOriginal[bot] = 0.0;
    g_fBotHasteApplied[bot] = 0.0;
}

void ClearAllBotHaste()
{
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (IsCallerGuidePurpose(g_iBotPositionGuidePurpose[bot]))
        {
            StopBotPositionGuide(bot, true, true);
        }
        else
        {
            ClearBotHaste(bot);
        }
    }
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
        && !IsBotRevivingSomeone(bot) && !GuideSafetyBlocked(bot);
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

int GetEmergencyGuideCaller(int bot)
{
    int caller = GetClientOfUserId(g_iSmartLookGuideOwnerUserId[bot]);
    if (!IsSmartLookGuideCaller(caller)
        || EntRefToEntIndex(g_iSmartLookGuideTargetRef[bot]) != caller) return 0;
    return caller;
}

bool HasEmergencyReachedCallerFeet(int bot, int caller)
{
    float origin[3], feet[3];
    GetClientAbsOrigin(bot, origin);
    GetClientAbsOrigin(caller, feet);
    if (FloatAbs(origin[2] - feet[2]) > EMERGENCY_CONTACT_HEIGHT) return false;

    float botMins[3], botMaxs[3], callerMins[3], callerMaxs[3];
    bool haveBounds = HasSendProp(bot, "m_vecMins") && HasSendProp(bot, "m_vecMaxs")
        && HasSendProp(caller, "m_vecMins") && HasSendProp(caller, "m_vecMaxs");
    if (haveBounds)
    {
        GetEntPropVector(bot, Prop_Send, "m_vecMins", botMins);
        GetEntPropVector(bot, Prop_Send, "m_vecMaxs", botMaxs);
        GetEntPropVector(caller, Prop_Send, "m_vecMins", callerMins);
        GetEntPropVector(caller, Prop_Send, "m_vecMaxs", callerMaxs);
    }
    for (int axis = 0; axis < 2; axis++)
    {
        float delta = feet[axis] - origin[axis];
        float limit = EMERGENCY_CONTACT_FALLBACK;
        if (haveBounds)
        {
            float extent = delta >= 0.0 ? botMaxs[axis] - callerMins[axis]
                : callerMaxs[axis] - botMins[axis];
            if (extent > 0.0) limit = extent;
        }
        if (FloatAbs(delta) > limit + EMERGENCY_CONTACT_MARGIN) return false;
    }
    return HasClearViewToEntity(bot, caller);
}

void ResetCallerGuideStuck(int bot)
{
    g_bCallerGuideStuckSample[bot] = false;
    g_fCallerGuideStuckSince[bot] = 0.0;
}

void SampleCallerGuideStuckOrigin(int bot, const float origin[3], float now)
{
    g_bCallerGuideStuckSample[bot] = true;
    g_fCallerGuideStuckSince[bot] = now;
    for (int axis = 0; axis < 3; axis++)
        g_fCallerGuideStuckOrigin[bot][axis] = origin[axis];
}

void CompleteEmergencyGuideArrival(int bot)
{
    char success[48];
    strcopy(success, sizeof(success), g_sBotPositionGuideTargetSuccess[bot]);
    // Arrival is a successful completion, not an ordinary interruption.
    // Force cleanup despite the emergency deadline; leave cooldown untouched.
    StopBotPositionGuide(bot, true, true);
    VocalizeRegroupBot(bot, success);
}

bool RunEmergencyGuideStep(int bot)
{
    int caller = GetEmergencyGuideCaller(bot);
    float now = GetGameTime();
    if (!IsSurvivorBotClient(bot) || !IsPlayerAlive(bot) || caller == 0
        || g_bMarkerRoundEnded)
    {
        // Invalid callers, dead bots and ended rounds are cancelled paths:
        // do not run the successful end-of-call precaution on them.
        StopBotPositionGuide(bot, true, true);
        return false;
    }

    if (now >= g_fEmergencyGuideUntil[bot])
    {
        // The first guide to reach its natural deadline verifies actual
        // arrival for every bot still assigned to this caller. A bot may
        // have stopped moving after a vocalization, so do not infer arrival
        // from its command or scene state.
        // Cancelled calls never reach this branch because their guides are
        // invalidated earlier by the normal cancellation/priority paths.
        if (!g_bEmergencyCallEndCheckDone[caller])
        {
            g_bEmergencyCallEndCheckDone[caller] = true;
            CheckEmergencyBotsForCaller(caller, true);
        }

        StopEmergencyGuidesOwnedByCaller(caller);
        return false;
    }

    if (GuideSafetyBlocked(bot)) { YieldVocalGuideToSafety(bot); return true; }
    // An incapacitated/pinned bot cannot walk or shove. Keep the order alive
    // so it can resume if freed before the same deadline.
    if (!IsSmartLookGuideBot(bot) || SurvivorNeedsImmediateHelp(bot))
    {
        ResetCallerGuideStuck(bot);
        return true;
    }

    if (HasEmergencyReachedCallerFeet(bot, caller))
    {
        CompleteEmergencyGuideArrival(bot);
        return false;
    }
    if (!g_bSmartLookGuideCommandActive[bot]) StartBotHaste(bot);

    if (g_fRegroupAckAt[bot] > 0.0 && now >= g_fRegroupAckAt[bot])
    {
        g_fRegroupAckAt[bot] = 0.0;
        VocalizeRegroupBot(bot, g_sBotPositionGuideAck[bot]);
    }

    float feet[3];
    GetClientAbsOrigin(caller, feet);
    // Native nav MOVE targets the live foot position until contact or timeout.
    if (now >= g_fBotPositionGuideNextRefresh[bot])
    {
        CommandSurvivorBotMoveToPoint(bot, feet);
        g_bSmartLookGuideCommandActive[bot] = true;
        g_iSmartLookGuidePhase[bot] = SmartLookGuide_Moving;
        g_fBotPositionGuideNextRefresh[bot] = now + g_fBotPositionGuideRefreshInterval;
    }

    if (TryCallerGuideStuckTeleport(bot, caller)) return false;
    return true;
}

void ConsiderEmergencyShoveTarget(int bot, int target, const float eye[3],
    int &best, float &bestDistance, float bestPosition[3])
{
    if (!IsApproachableInfected(target)) return;
    float pos[3];
    if (!GetEntityAimPosition(target, pos)) return;
    float distance = GetVectorDistance(eye, pos);
    if (distance > EMERGENCY_SHOVE_REACH || distance >= bestDistance
        || !HasClearInfectedApproachLOS(bot, target)) return;
    best = target;
    bestDistance = distance;
    for (int axis = 0; axis < 3; axis++) bestPosition[axis] = pos[axis];
}

bool ApplyEmergencyGuideInput(int bot, int &buttons, float vel[3], float angles[3])
{
    if (GetGameTime() >= g_fEmergencyGuideUntil[bot] || !IsSmartLookGuideBot(bot)
        || SurvivorNeedsImmediateHelp(bot) || g_bMarkerRoundEnded) return false;
    int caller = GetEmergencyGuideCaller(bot);
    if (caller == 0) return false;

    // Check before injecting shove or steering, without waiting for the timer.
    if (HasEmergencyReachedCallerFeet(bot, caller))
    {
        CompleteEmergencyGuideArrival(bot);
        return false;
    }

    bool changed = false;
    float now = GetGameTime();
    if (now >= g_fEmergencyNextShoveAt[bot])
    {
        // Attempt native shove only; leave attack timing/fatigue and actual
        // hit resolution to the engine. Scan nearest visible infected first.
        g_fEmergencyNextShoveAt[bot] = now + EMERGENCY_SHOVE_RETRY;
        float eye[3], pos[3], bestDistance = EMERGENCY_SHOVE_REACH + 1.0;
        GetClientEyePosition(bot, eye);
        int best = -1;
        for (int target = 1; target <= MaxClients; target++)
            ConsiderEmergencyShoveTarget(bot, target, eye, best, bestDistance, pos);
        int target = -1;
        while ((target = FindEntityByClassname(target, "infected")) != -1)
            ConsiderEmergencyShoveTarget(bot, target, eye, best, bestDistance, pos);
        if (best != -1)
        {
            float direction[3];
            MakeVectorFromPoints(eye, pos, direction);
            if (GetVectorLength(direction) > 1.0)
            {
                // Preserve the native movement direction when turning to shove.
                float oldYaw[3] = {0.0, 0.0, 0.0};
                float oldForward[3], oldRight[3], worldMove[3];
                oldYaw[1] = angles[1];
                GetAngleVectors(oldYaw, oldForward, oldRight, NULL_VECTOR);
                for (int axis = 0; axis < 3; axis++)
                    worldMove[axis] = oldForward[axis] * vel[0] + oldRight[axis] * vel[1];

                GetVectorAngles(direction, angles);
                if (angles[0] > 180.0) angles[0] -= 360.0;
                if (angles[0] > 89.0) angles[0] = 89.0;
                if (angles[0] < -89.0) angles[0] = -89.0;
                angles[2] = 0.0;
                float newYaw[3] = {0.0, 0.0, 0.0};
                float newForward[3], newRight[3];
                newYaw[1] = angles[1];
                GetAngleVectors(newYaw, newForward, newRight, NULL_VECTOR);
                vel[0] = GetVectorDotProduct(worldMove, newForward);
                vel[1] = GetVectorDotProduct(worldMove, newRight);
                buttons &= ~IN_ATTACK;
                buttons |= IN_ATTACK2;
                changed = true;
            }
        }
    }

    // Native nav may consider a nearby point reached too early. Steer the
    // final short, visible, same-level segment without teleporting or
    // attempting to cross a wall. Use the final command yaw even when shoving.
    float origin[3], feet[3], delta[3];
    GetClientAbsOrigin(bot, origin);
    GetClientAbsOrigin(caller, feet);
    MakeVectorFromPoints(origin, feet, delta);
    float height = FloatAbs(delta[2]);
    delta[2] = 0.0;
    float distance = GetVectorLength(delta);
    if (height <= 24.0 && distance <= EMERGENCY_CLOSE_STEER_RANGE
        && HasClearViewToEntity(bot, caller))
    {
        if (distance > 0.0)
        {
            float yaw[3] = {0.0, 0.0, 0.0};
            float forwardDir[3], rightDir[3];
            yaw[1] = angles[1];
            GetAngleVectors(yaw, forwardDir, rightDir, NULL_VECTOR);
            NormalizeVector(delta, delta);
            float speed = 450.0;
            if (distance < 32.0) speed = 180.0;
            vel[0] = GetVectorDotProduct(delta, forwardDir) * speed;
            vel[1] = GetVectorDotProduct(delta, rightDir) * speed;
        }
        changed = true;
    }
    return changed;
}

bool HasClearInfectedApproachLOS(int bot, int target)
{
    float eyePosition[3], targetPosition[3];
    GetClientEyePosition(bot, eyePosition);
    if (!GetEntityAimPosition(target, targetPosition)) return false;

    Handle trace = TR_TraceRayFilterEx(eyePosition, targetPosition, MASK_SHOT,
        RayType_EndPoint, TraceFilter_NoViewer, bot);
    bool clear = !TR_StartSolid(trace)
        && (!TR_DidHit(trace) || TR_GetEntityIndex(trace) == target);
    delete trace;
    return clear;
}

bool TryCancelInfectedApproachForNearby(int bot, int infected,
    const float botPosition[3])
{
    if (!IsApproachableInfected(infected)) return false;

    float infectedPosition[3];
    if (!GetEntityWorldOrigin(infected, infectedPosition)) return false;
    float distance = GetVectorDistance(botPosition, infectedPosition);
    if (distance > g_fInfectedApproachProximityDistance) return false;
    if (!HasClearInfectedApproachLOS(bot, infected)) return false;


    StopBotPositionGuide(bot, true);
    return true;
}

bool CancelInfectedApproachAtProximity(int bot, int target)
{
    if (g_iBotPositionGuidePurpose[bot] != BotPositionGuide_ApproachInfected)
        return false;

    float botPosition[3];
    GetClientAbsOrigin(bot, botPosition);

    // Test the marked infected first, then other SI clients and common NPCs.
    if (TryCancelInfectedApproachForNearby(bot, target, botPosition))
        return true;

    for (int infected = 1; infected <= MaxClients; infected++)
    {
        if (infected == target || infected == bot) continue;
        if (TryCancelInfectedApproachForNearby(bot, infected, botPosition))
            return true;
    }

    int infected = -1;
    while ((infected = FindEntityByClassname(infected, "infected")) != -1)
    {
        if (infected == target) continue;
        if (TryCancelInfectedApproachForNearby(bot, infected, botPosition))
            return true;
    }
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

    // Any infected may have approached while the acknowledgement played.
    // Do not issue MOVE if this bot is already near a visible SI/common.
    if (CancelInfectedApproachAtProximity(bot, targetEntity)) return false;

    float initialDistance = GetVectorDistance(botPosition, targetPosition);
    if (HasBotReachedGuideTarget(bot, targetEntity, targetPosition, initialDistance))
    {
        if (g_iBotPositionGuidePurpose[bot] == BotPositionGuide_Inspect)
        {

        }

        return CompleteBotPositionGuideAtTarget(
            bot,
            targetEntity,
            targetPosition
        );
    }

    bool isHelp =
        g_iBotPositionGuidePurpose[bot] == BotPositionGuide_ComeToCaller;

    // An infected is itself a visible threat. Do not reject an explicit infected MOVE
    // on this flag alone; actual fire, damage, speech and help still cancel.
    if ((g_iBotPositionGuidePurpose[bot] != BotPositionGuide_ApproachInfected
            && BotHasVisibleThreats(bot))
        || (!isHelp && AnySurvivorNeedsImmediateHelp()))
    {
        StopBotPositionGuide(bot, true);
        return false;
    }

    if (isHelp)
    {
        StartBotHaste(bot);
    }
    CommandSurvivorBotMoveToPoint(bot, targetPosition);

    float now = GetGameTime();

    g_bSmartLookGuideCommandActive[bot] = true;
    g_fSmartLookGuideStartTime[bot] = now;
    g_fBotPositionGuideNextRefresh[bot] =
        now + g_fBotPositionGuideRefreshInterval;
    g_iSmartLookGuidePhase[bot] = SmartLookGuide_Moving;
    if (isHelp) SampleCallerGuideStuckOrigin(bot, botPosition, now);

    return true;
}

bool CompleteBotPositionGuideAtTarget(
    int bot,
    int targetEntity,
    const float targetPosition[3]
)
{
    if (g_iBotPositionGuidePurpose[bot] == BotPositionGuide_ApproachInfected)
    {
        // Defensive handoff only; infected arrival uses the nearby-infected proximity + LOS check.
        StopBotPositionGuide(bot, true);
        return false;
    }

    BeginBotPositionGuideSuccessVocalize(
        bot,
        targetEntity,
        targetPosition
    );
    return true;
}

void StartSmartLookNativeUse(int bot)
{
    if (!IsSmartLookGuideBot(bot)
        || g_iBotPositionGuidePurpose[bot] != BotPositionGuide_Inspect)
    {
        return;
    }

    // Queue one native USE tap. OnPlayerRunCmd consumes this flag on the next
    // command frame and injects IN_USE exactly once. The engine itself decides
    // what the bot is actually looking at / can use.
    g_bSmartLookForceUseActive[bot] = true;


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

    // Arrival releases movement and the speed boost immediately; the guide
    // can remain alive briefly to finish its voice-only response.
    ResetCallerGuideStuck(bot);
    ClearBotHaste(bot);
    if (g_bSmartLookGuideCommandActive[bot])
    {
        ResetSurvivorBotCommand(bot);
        g_bSmartLookGuideCommandActive[bot] = false;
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

    if (!inspectGuide)
    {
        // If Coming has not played yet, the guide tick will issue it first.
        g_fRegroupHereAt[bot] = GetGameTime() + g_fSmartLookBotGuideCheckInterval;
        float earliest = g_fRegroupAckIssuedAt[bot] + g_fRegroupAckDelay;
        if (g_fRegroupHereAt[bot] < earliest) g_fRegroupHereAt[bot] = earliest;
        return;
    }

    if (inspectGuide && !hadRealTarget)
    {
        // World-point Inspect is the path used by map buttons whose visible
        // model is not itself the usable entity. Tap native USE once, then wait
        // briefly before saying AreaClear. A confirmed progression interaction
        // during this window replaces AreaClear with PlayerEmphaticGo.
        g_fSmartLookUseResultDeadline[bot] =
            GetGameTime() + g_fSmartLookBotUseConfirmWindow;

        StartSmartLookNativeUse(bot);


        return;
    }

    g_fSmartLookUseResultDeadline[bot] = 0.0;

    // The player's inspection target, not a bot's speech, decides which pile
    // to search for. MOVE has already been released above (or was unnecessary
    // if the bot started nearby). The next command frame performs the one-shot
    // search, aim and USE even if no success scene or chat message is produced.
    if (inspectGuide && hadRealTarget)
    {
        UsefulItem item = GetBotGuideUseItem(targetEntity);
        if (item != ITEM_NONE)
        {
            g_iBotItemUsePending[bot] = item;

        }
    }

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

    BeginBotLookAngles(bot, lookAngles);
}

void ClearBotLook(int bot)
{
    g_fBotLookUntil[bot] = 0.0;
    g_iBotLookUserId[bot] = 0;
    g_iBotLookVocalCallerUserId[bot] = 0;
}

void BeginBotLookAngles(int bot, const float angles[3], int vocalCallerUserId = 0)
{
    if (!CanBotAcceptPositionGuide(bot) || SurvivorNeedsImmediateHelp(bot)) return;
    for (int axis = 0; axis < 3; axis++) g_fBotLookAngles[bot][axis] = angles[axis];
    // Source view pitch is limited; keep roll flat and preserve requested yaw.
    if (g_fBotLookAngles[bot][0] > 180.0) g_fBotLookAngles[bot][0] -= 360.0;
    if (g_fBotLookAngles[bot][0] > 89.0) g_fBotLookAngles[bot][0] = 89.0;
    if (g_fBotLookAngles[bot][0] < -89.0) g_fBotLookAngles[bot][0] = -89.0;
    g_fBotLookAngles[bot][2] = 0.0;
    g_iBotLookUserId[bot] = GetClientUserId(bot);
    g_iBotLookVocalCallerUserId[bot] = vocalCallerUserId;
    g_fBotLookUntil[bot] = GetGameTime() + g_fBotLookHoldDuration;

}

bool ApplyBotLookCommand(int bot, int buttons, float angles[3])
{
    if (g_fBotLookUntil[bot] <= 0.0) return false;
    if (GetGameTime() >= g_fBotLookUntil[bot]
        || !CanBotAcceptPositionGuide(bot) || SurvivorNeedsImmediateHelp(bot)
        || GetClientUserId(bot) != g_iBotLookUserId[bot]
        || (buttons & (IN_ATTACK | IN_ATTACK2)) != 0)
    {
        ClearBotLook(bot);
        return false;
    }
    for (int axis = 0; axis < 3; axis++) angles[axis] = g_fBotLookAngles[bot][axis];
    return true;
}

void TurnBotsInCallerDirection(int caller)
{
    float angles[3];
    if (!GetClientEyeAngles(caller, angles)) return;
    // Use caller's absolute facing direction, not the direction to caller.
    if (!IsBotMovementOrderReady()) return;
    bool reserved = false;
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!CanBotAcceptPositionGuide(bot) || SurvivorNeedsImmediateHelp(bot)) continue;
        if (!reserved)
        {
            if (!TryReserveBotMovementOrder()) return;
            reserved = true;
        }

        BeginBotLookAngles(bot, angles, GetClientUserId(caller));
    }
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

void VocalizeRegroupBot(int bot, const char[] concept)
{
    if (!IsSmartLookGuideBot(bot) || concept[0] == '\0') return;
    PerformSceneEx(bot, concept, "", 0.0, DEFAULT_SCENE_PITCH, SCENE_INITIATOR_RBS_PARROT);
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
    if (!IsSmartLookGuideBot(bot) || GuideSafetyBlocked(bot) || VocalRescueHasPriority())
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

void StopBotPositionGuide(int bot, bool resetMove, bool force = false)
{
    if (bot <= 0 || bot > MaxClients)
    {
        return;
    }

    // Combat, speech, new marks and other normal interruptions cannot
    // terminate an accepted emergency order before arrival or its deadline.
    if (!force && IsEmergencyGuidePurpose(g_iBotPositionGuidePurpose[bot])
        && GetGameTime() < g_fEmergencyGuideUntil[bot]) return;

    ResetCallerGuideStuck(bot);
    g_fEmergencyGuideUntil[bot] = 0.0;
    g_fEmergencyNextShoveAt[bot] = 0.0;


    ClearBotLook(bot);
    ClearBotHaste(bot);
    g_fRegroupAckAt[bot] = 0.0;
    g_fRegroupHereAt[bot] = 0.0;
    g_fRegroupAckIssuedAt[bot] = 0.0;

    if (resetMove && g_bSmartLookGuideCommandActive[bot])
    {
        ResetSurvivorBotCommand(bot);
    }

    g_bSmartLookGuideCommandActive[bot] = false;

    // Cancel a queued one-frame USE impulse if the guide is interrupted before
    // the bot's next command frame.
    g_bSmartLookForceUseActive[bot] = false;
    g_fSmartLookUseResultDeadline[bot] = 0.0;
    g_iBotItemSearchTargetRef[bot] = INVALID_ENT_REFERENCE;
    g_bBotItemSearchLookPending[bot] = false;
    g_bBotItemSearchSceneStarted[bot] = false;
    g_fBotItemSearchSceneDeadline[bot] = 0.0;

    g_iSmartLookGuideGeneration[bot]++;
    g_iSmartLookGuideOwnerUserId[bot] = 0;
    g_iSmartLookGuideOwnerMarkerGeneration[bot] = 0;
    g_bGuideDetachedFromMarker[bot] = false;
    g_iGuideItemCount[bot] = -1;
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

void DetachGuidesForVisualOnlyMark(int owner)
{
    if (!IsRealInGameClient(owner)) return;
    int userId = GetClientUserId(owner);
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (g_iSmartLookGuideOwnerUserId[bot] == userId
            && g_iSmartLookGuidePhase[bot] != SmartLookGuide_None
            && g_iSmartLookGuideOwnerMarkerGeneration[bot] == g_iClientMarkerGeneration[owner])
        {
            g_bGuideDetachedFromMarker[bot] = true;
        }
    }
}

void ClearAllVocalGuideInput()
{
    StopAllBotPositionGuides(true);
    ClearAllBotHaste();
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        ClearBotLook(bot);
        g_iBotItemUsePending[bot] = ITEM_NONE;
        g_bSmartLookForceUseActive[bot] = false;
        g_fSmartLookLastUseCommandAt[bot] = 0.0;
    }
}

void ResetVocalGuideClient(int client)
{
    if (client <= 0 || client > MaxClients) return;

    StopVocalGuidesOwnedBy(client, true);
    StopInfectedApproachGuidesForClient(client, true);
    StopBotPositionGuide(client, true, true);
    ClearBotLook(client);
    ClearBotHaste(client);

    g_iBotItemUsePending[client] = ITEM_NONE;
    g_fSmartLookLastUseCommandAt[client] = 0.0;
    g_fSmartLookUseResultDeadline[client] = 0.0;
    g_bSmartLookForceUseActive[client] = false;
    g_bVocalSafetyYield[client] = false;
    g_fTeleportDamageImmunityUntil[client] = 0.0;
    g_bEmergencyCallEndCheckDone[client] = false;
}



bool GuideSafetyBlocked(int bot)
{
    if (!CanMoveBot(bot) || g_bMarkerRoundEnded || g_bVocalSafetyYield[bot]
        || IsBotRevivingSomeone(bot))
    {
        return true;
    }

    float origin[3];
    GetClientAbsOrigin(bot, origin);
    return InAcid(origin, ACID_SAFE_MARGIN) || FindUnsafeRescueNear(origin) > 0;
}



bool IsSmartLookGuideCaller(int client)
{
    return IsRealInGameClient(client)
        && IsPlayerAlive(client)
        && GetClientTeam(client) == 2;
}


bool IsBotMovementOrderReady()
{
    return g_bVocalMapActive
        && !g_bMarkerRoundEnded
        && GetGameTime() >= g_fNextBotMovementOrderAt
        && !VocalRescueHasPriority();
}

void StartSmartLookBotGuideToEntity(
    int caller,
    int target,
    bool waitForCallerVocalize,
    bool detachedFromMarker = false
)
{
    if (!GetVocalizeBooleanPreference(caller, PREF_MARK_COMMANDS)
        || !IsValidSmartLookGuideOwner(caller, waitForCallerVocalize)
        || !IsUsableEntity(target))
    {
        return;
    }

    UsefulItem item = GetUsefulItem(target);
    if (item == ITEM_NONE)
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
        waitForCallerVocalize,
        BotPositionGuide_Inspect,
        detachedFromMarker
    );
}

void StartInfectedApproachGuides(
    int caller,
    int target,
    bool waitForCallerVocalize,
    bool detachedFromMarker = false
)
{
    if (!GetVocalizeBooleanPreference(caller, PREF_MARK_COMMANDS)
        || !IsSmartLookGuideCaller(caller)
        || !IsApproachableInfected(target))
    {
        return;
    }

    float targetPosition[3];
    if (!GetEntityWorldOrigin(target, targetPosition)) return;
    int targetRef = EntIndexToEntRef(target);
    if (targetRef == INVALID_ENT_REFERENCE) return;

    StartSmartLookBotGuidesForAllBots(
        caller,
        targetRef,
        targetPosition,
        waitForCallerVocalize,
        BotPositionGuide_ApproachInfected,
        detachedFromMarker
    );
}

void StartSmartLookBotGuideToWorldPoint(
    int caller,
    const float targetPosition[3],
    bool waitForCallerVocalize,
    bool detachedFromMarker = false
)
{
    if (!GetVocalizeBooleanPreference(caller, PREF_MARK_COMMANDS)
        || !IsValidSmartLookGuideOwner(caller, waitForCallerVocalize))
    {
        return;
    }

    StartSmartLookBotGuidesForAllBots(
        caller,
        INVALID_ENT_REFERENCE,
        targetPosition,
        waitForCallerVocalize,
        BotPositionGuide_Inspect,
        detachedFromMarker
    );
}

void StartSmartLookBotGuidesForAllBots(
    int caller,
    int targetRef,
    const float targetPosition[3],
    bool waitForCallerVocalize,
    BotPositionGuidePurpose purpose = BotPositionGuide_Inspect,
    bool detachedFromMarker = false
)
{
    if (!GetVocalizeBooleanPreference(caller, PREF_MARK_COMMANDS)
        || !IsValidSmartLookGuideOwner(caller, waitForCallerVocalize))
    {
        return;
    }

    // One shared cooldown reservation covers every bot recruited by this order.
    if (!IsBotMovementOrderReady()) return;
    bool reserved = false;

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!CanBotAcceptPositionGuide(bot)
            || (purpose == BotPositionGuide_ApproachInfected && SurvivorNeedsImmediateHelp(bot)))
        {
            continue;
        }

        if (!reserved)
        {
            if (!TryReserveBotMovementOrder()) return;
            reserved = true;
        }

        StartBotPositionGuide(
            bot,
            caller,
            targetRef,
            targetPosition,
            waitForCallerVocalize,
            purpose,
            detachedFromMarker,
            g_sLookGuideAckVocalize,
            g_sLookGuideTargetVocalize,
            g_sLookGuideEmptyVocalize,
            g_sLookGuideFailVocalize
        );
    }
}

bool HasActiveHumanSurvivorNearBot(int bot)
{
    if (!IsSurvivorBotClient(bot) || !IsPlayerAlive(bot)) return false;

    float botOrigin[3], playerOrigin[3];
    GetClientAbsOrigin(bot, botOrigin);
    float maxDistanceSquared =
        EMERGENCY_HUMAN_NEAR_BOT_DISTANCE * EMERGENCY_HUMAN_NEAR_BOT_DISTANCE;

    for (int player = 1; player <= MaxClients; player++)
    {
        if (!IsActiveHumanPlayer(player) || GetClientTeam(player) != 2)
        {
            continue;
        }

        GetClientAbsOrigin(player, playerOrigin);
        if (GetVectorDistance(botOrigin, playerOrigin, true) <= maxDistanceSquared)
        {
            return true;
        }
    }

    return false;
}

void StartComeToCallerBotPositionGuides(int caller, BotPositionGuidePurpose purpose)
{
    if (!GetVocalizeBooleanPreference(caller, PREF_VOCALIZE_COMMANDS)
        || !IsSmartLookGuideCaller(caller))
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

    // Emergency Help retains the old recruitment and movement behavior.
    if (!IsBotMovementOrderReady()) return;
    bool reserved = false;

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (IsEmergencyGuidePurpose(purpose)
            ? (!IsSmartLookGuideBot(bot) || GuideSafetyBlocked(bot))
            : (!CanBotAcceptPositionGuide(bot) || SurvivorNeedsImmediateHelp(bot)))
        {
            continue;
        }

        if (!reserved)
        {
            if (!TryReserveBotMovementOrder()) return;
            reserved = true;

            if (IsEmergencyGuidePurpose(purpose))
            {
                // Each accepted emergency call gets exactly one natural-end
                // precaution, even when several bots share the same deadline.
                g_bEmergencyCallEndCheckDone[caller] = false;
            }
        }

        StartBotPositionGuide(
            bot,
            caller,
            targetRef,
            targetPosition,
            true,
            purpose,
            false,
            g_sComeGuideAckVocalize,
            g_sComeGuideTargetVocalize,
            g_sComeGuideEmptyVocalize,
            g_sComeGuideFailVocalize
        );
    }

    // Run the start-of-call check after all eligible bots have received their
    // guide. The natural-end check is separate and verifies actual arrival.
    if (reserved && IsEmergencyGuidePurpose(purpose))
    {
        CheckEmergencyBotsForCaller(caller, false);
    }
}

void CheckEmergencyBotsForCaller(int caller, bool checkArrival)
{
    // Do not move bots to a caller who is currently incapacitated, pinned,
    // hanging or otherwise asking for immediate rescue.
    if (!IsSmartLookGuideCaller(caller) || SurvivorNeedsImmediateHelp(caller)
        || g_bMarkerRoundEnded
        || !GetVocalizeBooleanPreference(caller, PREF_VOCALIZE_COMMANDS))
    {
        return;
    }

    int callerUserId = GetClientUserId(caller);

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        // Only inspect bots that still belong to this caller's active
        // Emergency Help order. Other guide types and other callers are
        // never affected by this precaution.
        if (g_iSmartLookGuidePhase[bot] == SmartLookGuide_None
            || !IsEmergencyGuidePurpose(g_iBotPositionGuidePurpose[bot])
            || g_iSmartLookGuideOwnerUserId[bot] != callerUserId)
        {
            continue;
        }

        if (checkArrival)
        {
            // At the natural end, verify the actual destination test used by
            // the movement guide. Vocalizing does not count as arrival.
            if (HasEmergencyReachedCallerFeet(bot, caller))
            {
                continue;
            }
        }
        else
        {
            // At call start, only teleport bots that have no active human
            // survivor nearby. The caller and other living human survivors
            // all count as nearby players.
            if (HasActiveHumanSurvivorNearBot(bot))
            {
                continue;
            }
        }

        float feet[3];
        if (TeleportSurvivorBotToCallerFeet(bot, caller, feet))
        {
            CompleteEmergencyGuideArrival(bot);
        }
    }
}

void StopEmergencyGuidesOwnedByCaller(int caller)
{
    if (caller <= 0 || caller > MaxClients || !IsClientInGame(caller)) return;

    int callerUserId = GetClientUserId(caller);
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (g_iSmartLookGuideOwnerUserId[bot] == callerUserId
            && g_iSmartLookGuidePhase[bot] != SmartLookGuide_None
            && IsEmergencyGuidePurpose(g_iBotPositionGuidePurpose[bot]))
        {
            StopBotPositionGuide(bot, true, true);
        }
    }
}

void StartBotPositionGuide(
    int bot,
    int caller,
    int targetRef,
    const float targetPosition[3],
    bool waitForCallerVocalize,
    BotPositionGuidePurpose purpose,
    bool detachedFromMarker,
    const char[] ackVocalize,
    const char[] targetSuccessVocalize,
    const char[] emptySuccessVocalize,
    const char[] failureVocalize
)
{
    if (GuideSafetyBlocked(bot) || (IsEmergencyGuidePurpose(purpose) ? !IsSmartLookGuideBot(bot) : !CanBotAcceptPositionGuide(bot)))
    {
        return;
    }

    StopBotPositionGuide(bot, true, true);
    g_iBotItemUsePending[bot] = ITEM_NONE;

    g_iSmartLookGuideGeneration[bot]++;
    int generation = g_iSmartLookGuideGeneration[bot];

    g_iSmartLookGuideOwnerUserId[bot] = GetClientUserId(caller);
    g_iSmartLookGuideOwnerMarkerGeneration[bot] =
        g_iClientMarkerGeneration[caller];
    g_iSmartLookGuideTargetRef[bot] = targetRef;
    g_bGuideDetachedFromMarker[bot] = detachedFromMarker;
    g_iGuideItemCount[bot] = (purpose == BotPositionGuide_Inspect
        && targetRef != INVALID_ENT_REFERENCE) ? GetMarkerItemCount(EntRefToEntIndex(targetRef)) : -1;

    g_fSmartLookGuideWorldPosition[bot][0] = targetPosition[0];
    g_fSmartLookGuideWorldPosition[bot][1] = targetPosition[1];
    g_fSmartLookGuideWorldPosition[bot][2] = targetPosition[2];

    // Inspect waits for speech; regroup moves immediately with delayed voice only.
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


    if (IsEmergencyGuidePurpose(purpose))
    {
        g_fEmergencyGuideUntil[bot] = g_fNextBotMovementOrderAt;
        g_fEmergencyNextShoveAt[bot] = 0.0;
        StartBotHaste(bot);
    }

    if (IsCallerGuidePurpose(purpose))
    {
        g_fRegroupAckAt[bot] = GetGameTime() + g_fRegroupAckDelay;
        if (!RunBotPositionGuideStep(bot, generation))
        {
            return;
        }
    }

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

bool RunBotPositionGuideStep(int bot, int generation)
{
    if (bot <= 0 || bot > MaxClients
        || g_iSmartLookGuideGeneration[bot] != generation)
    {
        return false;
    }

    int preferenceOwner = GetClientOfUserId(g_iSmartLookGuideOwnerUserId[bot]);
    if (!IsGuideCommandEnabled(preferenceOwner, g_iBotPositionGuidePurpose[bot]))
    {
        StopBotPositionGuide(bot, true, true);
        g_iBotItemUsePending[bot] = ITEM_NONE;
        return false;
    }

    if (VocalRescueHasPriority())
    {
        ClearAllVocalGuideInput();
        return false;
    }

    if (IsEmergencyGuidePurpose(g_iBotPositionGuidePurpose[bot]))
        return RunEmergencyGuideStep(bot);

    if (GuideSafetyBlocked(bot)) { YieldVocalGuideToSafety(bot); return false; }

    bool regroup = g_iBotPositionGuidePurpose[bot] == BotPositionGuide_ComeToCaller;
    bool approach = g_iBotPositionGuidePurpose[bot] == BotPositionGuide_ApproachInfected;
    if (!IsSmartLookGuideBot(bot))
    {
        if (regroup || approach) StopBotPositionGuide(bot, true);
        return false;
    }
    if ((regroup || approach) && SurvivorNeedsImmediateHelp(bot))
    {
        StopBotPositionGuide(bot, true);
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
        || (!g_bGuideDetachedFromMarker[bot]
            && g_iClientMarkerGeneration[caller] != g_iSmartLookGuideOwnerMarkerGeneration[bot]))
    {
        StopBotPositionGuide(bot, true);
        return false;
    }

    // Infected orders share the normal guide phases; keep only the target validity
    // checks here. The target reference is for cancellation, not pursuit.
    if (approach && (!IsSmartLookGuideCaller(caller)
        || !IsApproachableInfected(EntRefToEntIndex(g_iSmartLookGuideTargetRef[bot]))
        || AnySurvivorNeedsImmediateHelp()
        || (!g_bGuideDetachedFromMarker[bot]
            && (g_iMarkerKind[caller] != Marker_Character
                || g_iMarkerTargetRef[caller] != g_iSmartLookGuideTargetRef[bot]))))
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

            StopBotPositionGuide(bot, true);
            return false;
        }

        if (g_bGuideDetachedFromMarker[bot]
            && g_iBotPositionGuidePurpose[bot] == BotPositionGuide_Inspect)
        {
            int count = GetMarkerItemCount(targetEntity);
            if (GetUsefulItem(targetEntity) == ITEM_NONE
                || (g_iGuideItemCount[bot] > 0 && count >= 0 && count < g_iGuideItemCount[bot]))
            {
                StopBotPositionGuide(bot, true);
                return false;
            }
            g_iGuideItemCount[bot] = count;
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
        else if (approach)
        {
            // Seek the position selected when the player pointed, not a
            // moving infected. Normal MOVE is issued once, like a world ping.
            for (int axis = 0; axis < 3; axis++)
                targetPosition[axis] = g_fSmartLookGuideWorldPosition[bot][axis];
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

    if (regroup && g_fRegroupAckAt[bot] > 0.0
        && GetGameTime() >= g_fRegroupAckAt[bot])
    {
        g_fRegroupAckAt[bot] = 0.0;
        g_fRegroupAckIssuedAt[bot] = GetGameTime();
        VocalizeRegroupBot(bot, g_sBotPositionGuideAck[bot]);
        // If arrival was very fast, leave a gap before requesting Here.
        if (g_fRegroupHereAt[bot] > 0.0)
        {
            g_fRegroupHereAt[bot] = GetGameTime() + g_fRegroupAckDelay;
        }
    }

    if (g_iSmartLookGuidePhase[bot]
        == SmartLookGuide_WaitCallerVocalize)
    {
        // Regroup starts movement immediately; only Coming speech is delayed.
        if (regroup)
        {
            return BeginBotPositionGuideMovement(bot, targetEntity, targetPosition);
        }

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

        if (!regroup)
        {
            MakeSingleSurvivorBotLookAtMarker(bot, targetPosition);
        }

        if (approach)
        {
            // Expected acknowledgement must not cancel another bot's MOVE.

            VocalizePositionGuideEndLine(bot, g_sBotPositionGuideAck[bot]);
        }
        else
        {
            VocalizePositionGuideBot(bot, g_sBotPositionGuideAck[bot]);
        }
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

        if (!regroup)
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
        // Release before applying another forced look or arrival action.
        if (approach && CancelInfectedApproachAtProximity(bot, targetEntity))
        {
            return false;
        }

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
        if (HasBotReachedGuideTarget(bot, targetEntity, targetPosition, targetDistance))
        {
            if (!isHelp && !approach)
            {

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

            if (regroup)
            {
                VocalizeRegroupBot(bot, failureVocalize);
            }
            else
            {
                VocalizePositionGuideEndLine(bot, failureVocalize);
            }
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

        // Visible combat is enough to abandon optional inspection, but an
        // explicit infected order is not cancelled by visibility alone.
        // Help intentionally does not cancel merely because the caller or
        // another Survivor becomes incapacitated -- that is what Help is for.
        if ((!approach && BotHasVisibleThreats(bot))
            || (!isHelp && AnySurvivorNeedsImmediateHelp()))
        {
            StopBotPositionGuide(bot, true);
            return false;
        }

        // Only caller-directed guides get the stuck recovery perk.
        if (isHelp) TryCallerGuideStuckTeleport(bot, caller);
        return true;
    }

    if (g_iSmartLookGuidePhase[bot]
        == SmartLookGuide_WaitSuccessVocalize)
    {
        if (regroup)
        {
            // Arrival has already released MOVE and restored speed. Keep this
            // short voice-only phase so Coming always precedes Here.
            float now = GetGameTime();
            if (g_fRegroupAckAt[bot] > 0.0 || now < g_fRegroupHereAt[bot])
            {
                return true;
            }
            if (IsActorBusy(bot) && now < g_fRegroupHereAt[bot] + g_fRegroupArrivalVoiceGrace)
            {
                return true;
            }
            VocalizeRegroupBot(bot, g_sBotPositionGuideTargetSuccess[bot]);
            StopBotPositionGuide(bot, true);
            return false;
        }

        bool inspectGuide =
            g_iBotPositionGuidePurpose[bot] == BotPositionGuide_Inspect;

        // Before the item sweep, inspection keeps the bot aimed at the
        // original world point. During the sweep, preserve its item-facing aim.
        // Come-to-caller does not force view angles.
        if (inspectGuide && !g_bBotItemSearchLookPending[bot])
        {
            MakeSingleSurvivorBotLookAtMarker(bot, targetPosition);
        }

        // Empty/world-point Inspect delays its final response after the one-shot
        // USE tap. Search nearby unmarked items before deciding whether to
        // say AreaClear or finish with a SmartLook item callout.
        if (inspectGuide && g_fSmartLookUseResultDeadline[bot] > 0.0)
        {
            if (GetGameTime() < g_fSmartLookUseResultDeadline[bot])
            {
                return true;
            }

            g_fSmartLookUseResultDeadline[bot] = 0.0;

            int itemTarget = FindNearestUnmarkedVisibleItemAroundBot(bot);
            if (itemTarget > 0)
            {
                float itemPosition[3];
                int itemTargetRef = EntIndexToEntRef(itemTarget);
                if (itemTargetRef != INVALID_ENT_REFERENCE
                    && GetEntityAimPosition(itemTarget, itemPosition))
                {
                    g_iBotItemSearchTargetRef[bot] = itemTargetRef;
                    g_bBotItemSearchLookPending[bot] = true;
                    g_bBotItemSearchSceneStarted[bot] = false;
                    g_fBotItemSearchSceneDeadline[bot] =
                        GetGameTime() + 2.0;

                    MakeSingleSurvivorBotLookAtMarker(bot, itemPosition);
                    g_fBotLookUntil[bot] =
                        GetGameTime() + g_fBotItemSearchLookHoldDuration;

                    DebugLog("Bot empty Look sweep: bot=%N found unmarked item=%d/type=%d; vocalizing SmartLook without Clear.",
                        bot, itemTarget, view_as<int>(GetUsefulItem(itemTarget)));

                    VocalizePositionGuideEndLine(bot, g_sLookGuideTargetVocalize);
                    return true;
                }
            }

            DebugLog("Bot empty Look sweep: bot=%N found no visible unmarked item; vocalizing Clear.",
                bot);
            VocalizePositionGuideEndLine(
                bot,
                g_sBotPositionGuideEmptySuccess[bot]
            );
            return true;
        }

        // Wait for the requested SmartLook scene to start and finish before
        // releasing the reservation and ending the guide without AreaClear.
        if (inspectGuide && g_bBotItemSearchLookPending[bot])
        {
            // Keep the bot looking at the selected item for the full vocalization,
            // not just the initial short look-command window.
            g_fBotLookUntil[bot] =
                GetGameTime() + g_fBotLookHoldDuration;

            if (!g_bBotItemSearchSceneStarted[bot]
                && GetGameTime() < g_fBotItemSearchSceneDeadline[bot])
            {
                return true;
            }

            if (IsActorBusy(bot))
            {
                return true;
            }

            if (!g_bBotItemSearchSceneStarted[bot])
            {
                DebugLog("Bot empty Look sweep: bot=%N found an item but SmartLook scene did not start; ending guide without Clear.",
                    bot);
            }
            else
            {
                DebugLog("Bot empty Look sweep: bot=%N finished SmartLook; ending guide without Clear.",
                    bot);
            }

            // Finding an item is the successful response: the bot has already
            // vocalized SmartLook and marked the item. Never follow it with
            // PlayerAreaClear for this guide.
            StopBotPositionGuide(bot, true);
            return false;
        }

        if (IsActorBusy(bot))
        {
            return true;
        }

        StopBotPositionGuide(bot, true);
        return false;
    }

    StopBotPositionGuide(bot, true);
    return false;
}

bool TeleportSurvivorBotToCallerFeet(int bot, int caller, float feet[3])
{
    if (!IsSmartLookGuideBot(bot) || !IsSmartLookGuideCaller(caller)
        || GuideSafetyBlocked(bot))
    {
        return false;
    }

    // Use the caller's live XYZ, not the original nav target or a floor below.
    // Ignore moving actors for the hull test: survivor overlap is intentional.
    GetClientAbsOrigin(caller, feet);
    if (InAcid(feet, ACID_SAFE_MARGIN) || FindUnsafeRescueNear(feet) > 0) return false;

    float mins[3] = {-16.0, -16.0, 0.0}, maxs[3] = {16.0, 16.0, 70.0};
    if (HasSendProp(bot, "m_vecMins") && HasSendProp(bot, "m_vecMaxs"))
    {
        GetEntPropVector(bot, Prop_Send, "m_vecMins", mins);
        GetEntPropVector(bot, Prop_Send, "m_vecMaxs", maxs);
    }

    Handle trace = TR_TraceHullFilterEx(feet, feet, mins, maxs, MASK_PLAYERSOLID, TraceStatic);
    bool blocked = TR_StartSolid(trace) || TR_AllSolid(trace);
    delete trace;
    if (blocked) return false;

    float velocity[3] = {0.0, 0.0, 0.0};
    TeleportEntity(bot, feet, NULL_VECTOR, velocity);
    g_fTeleportDamageImmunityUntil[bot] =
        GetGameTime() + CALLER_TELEPORT_DAMAGE_IMMUNITY;
    ResetCallerGuideStuck(bot);
    return true;
}

bool TryCallerGuideStuckTeleport(int bot, int caller)
{
    if (!IsCallerGuidePurpose(g_iBotPositionGuidePurpose[bot])
        || g_iSmartLookGuidePhase[bot] != SmartLookGuide_Moving
        || !g_bSmartLookGuideCommandActive[bot] || !g_bVocalMapActive
        || !IsSmartLookGuideCaller(caller)
        || GetClientOfUserId(g_iSmartLookGuideOwnerUserId[bot]) != caller
        || EntRefToEntIndex(g_iSmartLookGuideTargetRef[bot]) != caller
        || VocalRescueHasPriority() || GuideSafetyBlocked(bot)
        || SurvivorNeedsImmediateHelp(bot))
    {
        ResetCallerGuideStuck(bot);
        return false;
    }

    float origin[3];
    GetClientAbsOrigin(bot, origin);
    float now = GetGameTime();
    if (!g_bCallerGuideStuckSample[bot])
    {
        SampleCallerGuideStuckOrigin(bot, origin, now);
        return false;
    }
    for (int axis = 0; axis < 3; axis++)
    {
        if (FloatAbs(origin[axis] - g_fCallerGuideStuckOrigin[bot][axis]) > CALLER_GUIDE_STUCK_AXIS)
        {
            SampleCallerGuideStuckOrigin(bot, origin, now);
            return false;
        }
    }
    if (now - g_fCallerGuideStuckSince[bot] < CALLER_GUIDE_STUCK_SECONDS) return false;

    float feet[3];
    if (!TeleportSurvivorBotToCallerFeet(bot, caller, feet)) return false;

    // Complete the guide using the normal success path: no further MOVE,
    // forced Help shove or speed boost. The global cooldown is untouched.
    bool emergency = IsEmergencyGuidePurpose(g_iBotPositionGuidePurpose[bot]);
    if (emergency) CompleteEmergencyGuideArrival(bot);
    else BeginBotPositionGuideSuccessVocalize(bot, caller, feet);
    return true;
}


bool IsAliveSurvivor(int client)
{
    return client > 0 && client <= MaxClients && IsClientInGame(client)
        && GetClientTeam(client) == 2 && IsPlayerAlive(client);
}

bool IsDowned(int client)
{
    return client > 0 && client <= MaxClients && IsClientInGame(client)
        && HasSendProp(client, "m_isIncapacitated")
        && GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0;
}

bool IsHanging(int client)
{
    return client > 0 && client <= MaxClients && IsClientInGame(client)
        && HasSendProp(client, "m_isHangingFromLedge")
        && GetEntProp(client, Prop_Send, "m_isHangingFromLedge") != 0;
}

bool IsStandingBot(int client)
{
    return IsSurvivorBotClient(client)
        && IsPlayerAlive(client)
        && !IsDowned(client)
        && !IsHanging(client);
}

bool CanMoveBot(int client)
{
    return IsStandingBot(client) && L4D2_GetInfectedAttacker(client) <= 0;
}

bool VocalRescueHasPriority()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsAliveSurvivor(client)) continue;

        if (IsFakeClient(client))
        {
            if (IsBotRevivingSomeone(client)) return true;
        }
        else if (IsDowned(client) || IsHanging(client))
        {
            return true;
        }
    }
    return false;
}

bool HasClass(int entity, const char[] expected)
{
    if (entity <= MaxClients || !IsValidEntity(entity)) return false;
    char classname[64];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, expected);
}

public bool TraceStatic(int entity, int contentsMask, any data)
{
    if (entity == 0) return true;
    if (entity <= MaxClients || !IsValidEntity(entity)) return false;
    if (HasClass(entity, "infected") || HasClass(entity, "witch")
        || HasClass(entity, "spitter_projectile") || HasClass(entity, "insect_swarm"))
    {
        return false;
    }
    return true;
}

bool IsHumanSurvivorBulletOrMeleeDamage(int attacker, int damagetype)
{
    const int HUMAN_WEAPON_DAMAGE_FLAGS = DMG_BULLET | DAMAGE_BUCKSHOT_FLAG
        | DAMAGE_SLASH_FLAG | DAMAGE_CLUB_FLAG;

    return (damagetype & HUMAN_WEAPON_DAMAGE_FLAGS) != 0
        && attacker > 0 && attacker <= MaxClients
        && IsClientInGame(attacker) && !IsFakeClient(attacker)
        && GetClientTeam(attacker) == 2;
}

public Action OnVocalGuideTakeDamage(
    int victim,
    int &attacker,
    int &inflictor,
    float &damage,
    int &damagetype,
    int &weapon,
    float damageForce[3],
    float damagePosition[3],
    int damageCustom
)
{
    if (damage > 0.0
        && IsSurvivorBotClient(victim)
        && g_fTeleportDamageImmunityUntil[victim] > GetGameTime()
        && IsHumanSurvivorBulletOrMeleeDamage(attacker, damagetype))
    {
        damage = 0.0;
        return Plugin_Handled;
    }

    return Plugin_Continue;
}

void InterruptVocalGuidesOwnedBy(int caller)
{
    if (caller <= 0 || caller > MaxClients || !IsClientConnected(caller)) return;

    int userId = GetClientUserId(caller);
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (g_iSmartLookGuideOwnerUserId[bot] == userId
            && g_iSmartLookGuidePhase[bot] != SmartLookGuide_None)
        {
            // Preserve the old emergency-order interruption protection.
            StopBotPositionGuide(bot, true);
        }
    }
}

void StopVocalGuidesOwnedBy(int caller, bool force, bool stopVocalCommands = true, bool stopMarkCommands = true)
{
    if (caller <= 0 || caller > MaxClients || !IsClientConnected(caller)) return;

    int userId = GetClientUserId(caller);
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        bool markGuide = IsMarkGuidePurpose(g_iBotPositionGuidePurpose[bot]);
        if (g_iSmartLookGuideOwnerUserId[bot] == userId
            && g_iSmartLookGuidePhase[bot] != SmartLookGuide_None
            && (markGuide ? stopMarkCommands : stopVocalCommands))
        {
            StopBotPositionGuide(bot, true, force);
            if (force) g_iBotItemUsePending[bot] = ITEM_NONE;
        }

        if (stopVocalCommands && g_iBotLookVocalCallerUserId[bot] == userId
            && g_fBotLookUntil[bot] > GetGameTime())
        {
            ClearBotLook(bot);
        }
    }
}

void InvalidateVocalGuideTarget(int targetRef)
{
    if (targetRef == INVALID_ENT_REFERENCE || targetRef == 0) return;

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (g_bGuideDetachedFromMarker[bot]
            && g_iSmartLookGuideTargetRef[bot] == targetRef
            && !IsCallerGuidePurpose(g_iBotPositionGuidePurpose[bot]))
        {
            StopBotPositionGuide(bot, true, true);
        }
    }
}

void HandleBotPositionGuideSceneStart(int scene, int actor)
{
    if (!IsSurvivorBotClient(actor)) return;

    if (g_bBotPositionGuideIgnoreNextEndScene[actor])
    {
        g_bBotPositionGuideIgnoreNextEndScene[actor] = false;
        return;
    }

    if (IsBotPositionGuideSpeechStopException(scene)) return;
    if (AnyBotPositionGuideCommandActive())
    {
        StopAllBotPositionGuides();
    }
}

bool AnyVocalGuideControlActive()
{
    float now = GetGameTime();
    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (g_iSmartLookGuidePhase[bot] != SmartLookGuide_None
            || g_bSmartLookGuideCommandActive[bot]
            || g_bSmartLookForceUseActive[bot]
            || g_iBotItemUsePending[bot] != ITEM_NONE
            || g_fBotLookUntil[bot] > now)
        {
            return true;
        }
    }
    return false;
}

public void Event_HumanRescuePriority(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (g_bVocalMapActive && IsAliveSurvivor(client) && !IsFakeClient(client)
        && AnyVocalGuideControlActive())
    {
        ClearAllVocalGuideInput();
    }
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


// Acid-zone and unsafe-rescue checks retained from the old guide safety layer.
bool EntityOrigin(int entity, float pos[3])
{
    if (!IsValidEntity(entity)) return false;
    if (HasEntProp(entity, Prop_Send, "m_vecOrigin"))
        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", pos);
    else if (HasEntProp(entity, Prop_Data, "m_vecAbsOrigin"))
        GetEntPropVector(entity, Prop_Data, "m_vecAbsOrigin", pos);
    else return false;
    return true;
}

void AddAcidZone(const float pos[3], float radius)
{
    if (g_iZoneCount >= ACID_MAX_ZONES) return;
    for (int axis = 0; axis < 3; axis++) g_fZoneOrigin[g_iZoneCount][axis] = pos[axis];
    g_fZoneRadius[g_iZoneCount++] = radius;
}

void BuildAcidZones(float now)
{
    g_iZoneCount = 0;
    int entity = -1;
    float pos[3], velocity[3], impact[3];
    while ((entity = FindEntityByClassname(entity, "spitter_projectile")) != -1)
    {
        if (!EntityOrigin(entity, pos) || !HasEntProp(entity, Prop_Data, "m_vecVelocity")) continue;
        GetEntPropVector(entity, Prop_Data, "m_vecVelocity", velocity);
        if (GetVectorLength(velocity, true) < 1.0) continue;
        float gravity = g_cvVocalGravity != null ? g_cvVocalGravity.FloatValue : 800.0;
        if (HasEntProp(entity, Prop_Data, "m_flGravity"))
        {
            float scale = GetEntPropFloat(entity, Prop_Data, "m_flGravity");
            if (scale > 0.0) gravity *= scale;
        }
        if (PredictAcidImpact(pos, velocity, gravity, impact))
            AddAcidZone(impact, ACID_FALLBACK_RADIUS);
    }
    for (int i = 0; i < ACID_MAX_DEATH_POOLS; i++)
        if (g_fDeathExpiry[i] > now) AddAcidZone(g_fDeathOrigin[i], ACID_FALLBACK_RADIUS);

    entity = -1;
    while ((entity = FindEntityByClassname(entity, "insect_swarm")) != -1)
    {
        if (!EntityOrigin(entity, pos)) continue;
        if (!ReadAcidPatches(entity, pos)) AddAcidZone(pos, ACID_FALLBACK_RADIUS);
    }
}

bool ReadAcidPatches(int entity, const float origin[3])
{
    if (!HasEntProp(entity, Prop_Send, "m_fireCount")
        || !HasEntProp(entity, Prop_Send, "m_fireXDelta")
        || !HasEntProp(entity, Prop_Send, "m_fireYDelta")
        || !HasEntProp(entity, Prop_Send, "m_fireZDelta")) return false;
    int count = GetEntProp(entity, Prop_Send, "m_fireCount");
    if (count <= 0) return false;
    int size = GetEntPropArraySize(entity, Prop_Send, "m_fireXDelta");
    if (count > size) count = size;
    size = GetEntPropArraySize(entity, Prop_Send, "m_fireYDelta");
    if (count > size) count = size;
    size = GetEntPropArraySize(entity, Prop_Send, "m_fireZDelta");
    if (count > size) count = size;
    bool hasBurning = HasEntProp(entity, Prop_Send, "m_bFireIsBurning");
    if (hasBurning)
    {
        size = GetEntPropArraySize(entity, Prop_Send, "m_bFireIsBurning");
        if (count > size) count = size;
    }
    if (count <= 0) return false;
    float patch[3];
    for (int i = 0; i < count && g_iZoneCount < ACID_MAX_ZONES; i++)
    {
        if (hasBurning && !GetEntProp(entity, Prop_Send, "m_bFireIsBurning", _, i)) continue;
        patch[0] = origin[0] + float(GetEntProp(entity, Prop_Send, "m_fireXDelta", _, i));
        patch[1] = origin[1] + float(GetEntProp(entity, Prop_Send, "m_fireYDelta", _, i));
        patch[2] = origin[2] + float(GetEntProp(entity, Prop_Send, "m_fireZDelta", _, i));
        AddAcidZone(patch, ACID_PATCH_RADIUS);
    }
    return true;
}

bool PredictAcidImpact(const float origin[3], const float initialVelocity[3],
    float gravity, float impact[3])
{
    float pos[3], velocity[3], next[3];
    for (int axis = 0; axis < 3; axis++)
    {
        pos[axis] = origin[axis];
        velocity[axis] = initialVelocity[axis];
    }
    for (int i = 0; i < ACID_PROJECTILE_STEPS; i++)
    {
        for (int axis = 0; axis < 3; axis++)
            next[axis] = pos[axis] + velocity[axis] * ACID_PROJECTILE_STEP;
        next[2] -= 0.5 * gravity * ACID_PROJECTILE_STEP * ACID_PROJECTILE_STEP;
        Handle trace = TR_TraceRayFilterEx(pos, next, MASK_SOLID, RayType_EndPoint, TraceStatic);
        bool hit = TR_DidHit(trace) && !TR_StartSolid(trace);
        if (hit) TR_GetEndPosition(impact, trace);
        delete trace;
        if (hit)
        {
            SnapToGround(impact, 256.0);
            return true;
        }
        velocity[2] -= gravity * ACID_PROJECTILE_STEP;
        pos = next;
    }
    return false;
}

bool SnapToGround(float pos[3], float drop)
{
    float start[3], end[3], normal[3];
    start = pos;
    end = pos;
    start[2] += 36.0;
    end[2] -= drop;
    Handle trace = TR_TraceRayFilterEx(start, end, MASK_PLAYERSOLID, RayType_EndPoint, TraceStatic);
    bool ok = TR_DidHit(trace) && !TR_StartSolid(trace);
    if (ok)
    {
        TR_GetPlaneNormal(trace, normal);
        ok = normal[2] >= 0.65;
        if (ok)
        {
            TR_GetEndPosition(pos, trace);
            pos[2] += 2.0;
        }
    }
    delete trace;
    return ok;
}

bool InsideZone(int zone, const float pos[3], float margin = 0.0)
{
    if (FloatAbs(pos[2] - g_fZoneOrigin[zone][2]) > ACID_HEIGHT) return false;
    float dx = pos[0] - g_fZoneOrigin[zone][0];
    float dy = pos[1] - g_fZoneOrigin[zone][1];
    float radius = g_fZoneRadius[zone] + margin;
    return dx * dx + dy * dy <= radius * radius;
}

bool InAcid(const float pos[3], float margin = 0.0)
{
    for (int i = 0; i < g_iZoneCount; i++)
        if (InsideZone(i, pos, margin)) return true;
    return false;
}

bool IsReviveRecipient(int client)
{
    return IsAliveSurvivor(client) && IsDowned(client) && !IsHanging(client);
}

int FindRescueTank(int target, float range)
{
    if (!IsReviveRecipient(target)) return 0;
    float origin[3], pos[3];
    GetClientAbsOrigin(target, origin);
    int nearest = 0;
    float best = range * range;
    for (int infected = 1; infected <= MaxClients; infected++)
    {
        if (!IsClientInGame(infected) || GetClientTeam(infected) != 3
            || !IsPlayerAlive(infected)
            || !HasSendProp(infected, "m_zombieClass")
            || GetEntProp(infected, Prop_Send, "m_zombieClass") != 8
            || (HasSendProp(infected, "m_isGhost")
                && GetEntProp(infected, Prop_Send, "m_isGhost") != 0))
        {
            continue;
        }
        GetClientAbsOrigin(infected, pos);
        float distance = GetVectorDistance(origin, pos, true);
        if (distance > best) continue;
        best = distance;
        nearest = infected;
    }
    return nearest;
}

int FindUnsafeRescueNear(const float origin[3])
{
    int nearest = 0;
    float best = RESCUE_HOLD_RANGE * RESCUE_HOLD_RANGE;
    float pos[3];

    for (int target = 1; target <= MaxClients; target++)
    {
        if (!IsReviveRecipient(target) || FindRescueTank(target, REVIVE_TANK_RANGE) <= 0)
            continue;

        GetClientAbsOrigin(target, pos);
        float distance = GetVectorDistance(origin, pos, true);
        if (distance > best) continue;

        best = distance;
        nearest = target;
    }

    return nearest;
}


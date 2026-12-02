#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS VOTE - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. Write plugin activity to logs/l4d2_rbs_vote.log.
 * 6. Use native SourceMod phrase files for all fixed player-facing text in the 12 RBS languages.
 * 7. Use %T with the actual recipient; localize shared vote panels per voter.
 * 8. Use the established RBS chat colors: {teamcolor} for connected player names, \x05 for green, \x04 for yellow and \x01 for default.
 * 9. Use l4d2_rbs_pdata as the source for membership, rank and points.
 * 10. Use RBS_TAB_GetPreference as the only source for member vote preferences. Missing preferences are OFF.
 * 11. Inactive/AFK players may never initiate native or RBS SourceMod votes.
 * 12. Evaluate every connected confirmed group member independently for each supported vote.
 * 13. If an evaluated member is AFK and has AFK Bypass ON, ignore that member completely for every caller.
 * 14. For non-member callers, ignore Rank Bypass and evaluate every applicable member's vote protection.
 * 15. For member callers, ignore self and members with Rank Bypass ON; otherwise compare member priority.
 * 16. Smaller rank is higher priority; break equal ranks by higher points, then lower client index. An unavailable member rank cannot veto; an unavailable caller rank is lowest priority.
 * 17. Any applicable member with the matching protection ON blocks the vote. If nobody blocks it, allow it.
 * 18. Kick Protection is target-specific and evaluates only the player targeted by the Kick vote.
 * 19. Never interfere with yes/no vote casting; restrict only vote initiation.
 * 20. Log every blocked vote with caller, blocker/target and present-member context.
 * 21. Send localized chat using MultiColors C_SayText2 (USERMSG_BLOCKHOOKS); never use runtime LibreTranslate for plugin text.
 * 22. Keep vote option IDs, map names, command names and server logs unchanged.
 * 23. Hard Mode kill-to-refill adds only normal primary (excluding M60 and Grenade Launcher) and pistol/magnum secondary clip ammo; never modify ammo-upgrade state or reserve ammo.
 * 24. When the Hard Mode Tank Gate Tank spawns, refill living survivors' primary reserve ammo to the weapon maximum once; preserve clips and do not alter upgrades.
 * 25. Hard Mode can start from a successful vote or saferoom exit. One per-round flag is set when its countdown starts; it blocks the other activation path until round_start resets it.
 * 26. When a survivor becomes incapacitated while Hard Mode is active, fully deactivate Hard Mode and immediately start a 30-second reactivation countdown. Further incapacitations do not cancel or restart that countdown. Pending countdowns and activation audio continue even while survivors remain incapacitated.
 * 27. Saferoom exit starts the configured Hard Mode countdown only when the per-round activation flag is false. A Hard Mode vote that was already in progress is ignored if saferoom activation starts first.
 * 28. When the Hard Mode countdown reaches 1 second remaining, start churchbell_begin_loop at normal volume. After 15 seconds, stop the church bell for every client and begin Hard Mode application. Emit npc/mega_mob/mega_mob_incoming.wav only from ApplyHardMode after the difficulty application succeeds. Do not use a delayed bell-volume reduction timer.
 * 29. ApplyHardMode accepts an explicit playMegaMob flag. Only the deliberate activation/re-activation path passes true; config reload/re-application passes false. Emit the mega-mob cue once, after all Hard Mode application steps succeed, so failure cleanup cannot immediately stop it.
 * 30. Do not automatically spawn forward mobs based on team progress. Keep the existing saferoom Tank Gate and all unrelated Hard Mode behaviour unchanged.
 * 31. When a valid Hard Mode activation countdown starts, immediately apply the ambient density boost. Keep it active for the rest of the round, even if the countdown is interrupted or Hard Mode is later deactivated. Reset the boost only at round/map reset or plugin unload. Do not use survivor-flow detection. The idle-horde fallback sets its exact queue amount from the original mob-size range multiplied by the same Hard Mode quantity factor.
 * 32. On every survivor use of the Hard Mode Tank Gate checkpoint door, recheck the tracked Tank. Keep the door locked while that Tank is alive; if it is dead or no longer exists, unlock and open the door. Once unlocked, retry Unlock/Open on every later door interaction without spawning another Tank or repeating completion announcements.
 */

// Version 1.68 - Remove the all-members-only Hard Mode activation restriction; retain TAB vote protections.
// Version 1.62 - Keep ambient density boost active and override only the fallback SpawnMob queue amount: random original min/max base size multiplied by the Hard Mode quantity factor.
// Version 1.61 - Temporarily restore baseline population settings for fallback mob queueing, then reapply Hard Mode and ambient density boost after SpawnMob.
// Version 1.60 - While Hard Mode is active, request one fallback mob only when no common infected has died AND no horde has started for 5 seconds.
// Version 1.59 - Move mega-mob playback into ApplyHardMode after successful application; only activation paths request it, never config re-application.
// Version 1.58 - Stop the church bell for all clients at the exact transition to mega-mob; remove the unreliable delayed volume-reduction timer.
// Version 1.57 - Restore church-bell volume reduction as an independent timer after the full WAV playback; it does not delay the 15-second mega-mob cue or Hard Mode activation.
// Version 1.56 - Start the church bell when the Hard Mode countdown reaches 1 second remaining; after 15 seconds of bell playback, start mega-mob and apply Hard Mode.
// Version 1.55 - On incap, deactivate Hard Mode and immediately run a non-pausing 30-second restart countdown; after 15 seconds of church bell, start mega-mob and apply Hard Mode without bell volume reduction.
// Version 1.54 - Remove survivor-flow/rushing detection; activate ambient density immediately when a valid Hard Mode countdown starts and keep it for the rest of the round.
// Version 1.53 - Latch the ambient density boost for the entire round after the first fast-pace detection while Hard Mode is active; set incap recovery to 10 seconds and activation countdown to 30 seconds.
// Version 1.52 - Expanded the fast-pace ambient override with additional wanderer, culling, fog and threat-clear settings.
// Version 1.51 - Reintroduce average survivor-flow detection as a temporary ambient-density boost while the team advances quickly; restore current Hard Mode values when pace drops. No forward mob spawning.
// Version 1.50 - Remove automatic forward mob spawning and its team-progress monitor; retain all other Hard Mode systems, including the saferoom Tank Gate.
// Version 1.49 - Replace zombie counting with average team-flow progress; request a forward mob when the team advances 300 flow units in 2 seconds, with checkpoint safeguards.
// Version 1.48 - Check forward zombie coverage every 2 seconds and require at least 10 common infected ahead.
// Version 1.47 - Replace rush punishment with 3-second forward zombie coverage checks; spawn a mob only when the path ahead is under-populated and keep checkpoint areas clear.
// Version 1.46 - Use one per-round flag set when the Hard Mode countdown starts; vote and saferoom activation share it.
// Version 1.44 - Apply Hard Mode immediately after starting the mega-mob transition cue, while the cue is still playing; no transition-sound wait timer.
// Version 1.43 - Remove all saferoom-exit auto-activation; Hard Mode initial activation now depends exclusively on a successful vote.
// Version 1.42 - Enforce exact audio order: full church bell, reduce bell volume, play mega-mob cue, wait for cue completion, then apply Hard Mode; timer failures cannot activate early.
// Version 1.41 - Play the full activation bell, then the 6.3-second mega-mob transition, before applying Hard Mode; cancel the pre-activation audio sequence on incap.
// Version 1.40 - Replay the Hard Mode pause bell on repeated incap during recovery; play the full 16.318-second activation bell, then blend into reduced volume with the mega-mob incoming cue.
// Version 1.39 - Allow Hard Mode votes at any time; start activation countdown on vote pass and limit to one successful vote per round.
// Version 1.38 - Exclude M60 and Grenade Launcher from Hard Mode kill-to-refill; Tank Gate reserve refill remains unchanged.
// Version 1.37 - Skip the Hard Mode Tank Gate on finale maps and known saferoom-bug maps, matching Lockdown System safeguards.
// Version 1.36 - Refill living survivors primary reserve ammo once when the Hard Mode Tank Gate Tank spawns.
// Version 1.35 - Extend round-scoped kill-to-refill to pistols and Magnum; +1 normal clip round per qualifying shot kill.
// Version 1.34 - Add round-scoped primary-weapon kill-to-refill: +1 normal clip round per qualifying shot kill; reset on round start.
// Version 1.33 - Remove the Hard Mode infinite reserve ammunition feature.
// Version 1.32 - Spawn forward hordes on Hard Mode activation and for leading rushers; make Tank Gate alarm one-shot with chat + hint broadcasts.
// Version 1.31 - Lock the last saferoom door during Hard Mode and require a spawned Tank to be killed before opening.
// Version 1.30 - Remove plus signs from Hard Mode percentages and pass literal percent signs as phrase arguments.
// Version 1.29 - Reuse the shared Hard Mode activation countdown for incap recovery; remove the deactivation hint.
// Version 1.28 - Remove obsolete Director pause helpers and enable engine-level infinite reserve ammo during Hard Mode.
// Version 1.27 - Lower the activation bell after 15 seconds; play the end bell and pause hint on deactivation.
// Version 1.26 - Fully deactivate Hard Mode on survivor incap; reactivate 30 seconds after the last incap clears.
// Version 1.25 - Stop the Hard Mode activation church bell after 15 seconds.
// Version 1.24 - Reset Hard Mode to original difficulty at round start; reactivate after saferoom exit.
// Version 1.23 - Use klaxon countdown alerts and a final Good Luck hint/church bell when Hard Mode activates.
// Version 1.22 - Add a localized 10-second hint/sound countdown before Hard Mode applies on saferoom exit.
// Version 1.21 - Pause common/SI spawn pressure while any survivor is incapacitated; resume 30 seconds after the last incap ends.
// Version 1.16 - Keep Hard Mode configured across rounds/maps; only a saferoom !hard 0 vote disables it.
// Version 1.13 - Remove plugin-imposed difficulty caps; scale ConVars and Director script values from original baselines.
// Version 1.12 - Remove Tank and special infected health regeneration.
// Version 1.09 - Simplify Hard Mode baselines and apply only on vote/loss events.
// Version 1.07 - Native 12-language phrase file, per-voter localized menus, hook-bypassing colored chat.
// Version 1.06 - Extract tickrate voting into l4d2_rbs_tickrate; retain native, lobby and map votes.
// Version 1.04 - Integrate RBS-controlled SourceMod votes for tickrate, lobby return and direct map changes.
// Version 1.03 - Keep vote control active while any member is present and require the highest-ranked active member.
// Version 1.02 - Add separate no-member, inactive-member-only and active-member vote-calling rules.
// Version 1.01 - Activate vote control only while at least one confirmed group member is active.
// Version 1.00 - Convert l4d2_rank_vote to l4d2_rbs_vote and use l4d2_rbs_pdata.

#include <sourcemod>
#include <sdktools>
#include <l4d2_rbs_pdata>
#include <l4d2_rbs_tab>
#include <multicolors>
#include <left4dhooks>

#define PLUGIN_VERSION "1.68"
#define RBS_HARD_MIN_PERCENT 0
#define RBS_HARD_MAX_PERCENT 800
#define RBS_DIRECTOR_SPAWN_TIMER_INTERVAL 0.25
#define RBS_SI_SPAWN_ATTEMPT_INTERVAL 1.0
#define RBS_MOB_SPAWN_INTERVAL 1.0
#define RBS_DIRECTOR_SUSTAIN_TIME 999999.0
#define RBS_INCAP_RECOVERY_SECONDS 30
#define RBS_HARD_MODE_COUNTDOWN_SECONDS 30
#define HARD_MODE_COUNTDOWN_SOUND "ambient/alarms/klaxon1.wav"
#define HARD_MODE_AMBIENT_WANDERING_DENSITY 0.20
#define HARD_MODE_AMBIENT_COMMON_LIMIT 200
#define HARD_MODE_AMBIENT_ALWAYS_ALLOW_WANDERERS 1
#define HARD_MODE_AMBIENT_NO_CULL 0
#define HARD_MODE_AMBIENT_DONT_CLEAR 0
#define HARD_MODE_AMBIENT_FOG_SPAWN 1
#define HARD_MODE_AMBIENT_THREAT_CLEAR_RADIUS 0
#define HARD_MODE_TANK_SPAWN_COMMAND "z_spawn_old"
#define HARD_MODE_TANK_GATE_M60_DEFAULT_CLIP 150
#define HARD_MODE_TANK_GATE_M60_RESERVE_RELOADS 3
#define HARD_MODE_TANK_GATE_GL_DEFAULT_RESERVE 30
#define HARD_MODE_ACTIVATION_SOUND "plats/churchbell_begin_loop.wav"
#define HARD_MODE_DEACTIVATION_SOUND "plats/churchbell_end.wav"
#define HARD_MODE_VOLUME_TRANSITION_SOUND "npc/mega_mob/mega_mob_incoming.wav"
#define HARD_MODE_MOB_SPAWN_COMMAND "z_spawn"
#define HARD_MODE_HORDE_IDLE_SECONDS 5.0
#define HARD_MODE_HORDE_CHECK_INTERVAL 1.0
#define RBS_HARD_MODE_ACTIVATION_SOUND_SECONDS 15.0
#define RBS_HARD_MODE_VOLUME_TRANSITION_SOUND_SECONDS 6.300
#define MAX_DIFFICULTY_CVARS 25
#define BUZZER_SOUND "buttons/button10.wav"
#define CUSTOM_VOTE_CALLED_SOUND "ui/beep_synthtone01.wav"
#define CUSTOM_VOTE_DECIDED_SOUND "ui/menu_enter05.wav"
#define RBS_VOTE_LOG_FILE "logs/l4d2_rbs_vote.log"
#define RBS_CUSTOM_VOTE_DURATION 20
#define RBS_VOTE_ACTION_DELAY 1.0

#define VOTE_AFK_BYPASS_PREFERENCE "vote_afk_bypass"
#define VOTE_RANK_BYPASS_PREFERENCE "vote_rank_bypass"
#define VOTE_KICK_PROTECTION_PREFERENCE "vote_kick_protection"
#define VOTE_DIFFICULTY_PROTECTION_PREFERENCE "vote_difficulty_protection"
#define VOTE_RESTART_PROTECTION_PREFERENCE "vote_restart_protection"
#define VOTE_CAMPAIGN_PROTECTION_PREFERENCE "vote_campaign_protection"
#define VOTE_LOBBY_PROTECTION_PREFERENCE "vote_lobby_protection"
#define VOTE_CHAPTER_PROTECTION_PREFERENCE "vote_chapter_protection"
#define VOTE_ALLTALK_PROTECTION_PREFERENCE "vote_alltalk_protection"
#define VOTE_MAP_PROTECTION_PREFERENCE "vote_map_protection"
#define VOTE_HARDMODE_PROTECTION_PREFERENCE "vote_hardmode_protection"


#define CHAT_PREFIX "\x05[RBS VOTE]\x01"

public Plugin myinfo =
{
    name = "l4d2_rbs_vote",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
    // TAB owns member preferences. Keep the native optional so Vote can load
    // independently; unavailable or missing preferences are treated as OFF.
    MarkNativeAsOptional("RBS_TAB_GetPreference");
    return APLRes_Success;
}

ConVar g_hVoteCreationTimer = null;
int g_iOriginalVoteCreationTimer;
char g_sRbsVoteLogPath[PLATFORM_MAX_PATH];

enum RbsCustomVoteType
{
    RbsCustomVote_None = 0,
    RbsCustomVote_Map,
    RbsCustomVote_Hard
};

RbsCustomVoteType g_eCustomVoteType = RbsCustomVote_None;
char g_sPendingMap[PLATFORM_MAX_PATH];
int g_iPendingHardPercent;
int g_iHardBasePercent; // Persistent configured percentage until a successful !hard 0 vote.
int g_iHardPercent;     // Percentage currently applied to the server.
bool g_bHardModeActive; // Whether Hard Mode is currently applied; separate from its saved percentage.
bool g_bHardModeActivatedThisRound; // Set when the activation countdown starts; reset at the next round.
bool g_bSaferoomExitSignaled;
bool g_bLeftSafeAreaOccurred;
bool g_bHardModeKillRefillEnabled; // Remains enabled for the round once Hard Mode first activates.
int g_iHardModeShotSequence[MAXPLAYERS + 1];
int g_iHardModeLastShotSerial[MAXPLAYERS + 1][2];
int g_iHardModeRewardedShotSerial[MAXPLAYERS + 1][2];
int g_iHardModeLastShotWeaponRef[MAXPLAYERS + 1][2];

ConVar g_hDifficultyCvars[MAX_DIFFICULTY_CVARS];
char g_sDifficultyCvarNames[MAX_DIFFICULTY_CVARS][64];
char g_sDifficultyOriginalStrings[MAX_DIFFICULTY_CVARS][64];
float g_fDifficultyOriginalValues[MAX_DIFFICULTY_CVARS];
bool g_bDifficultyUseFloat[MAX_DIFFICULTY_CVARS];
bool g_bDifficultyDivide[MAX_DIFFICULTY_CVARS];
bool g_bDifficultyAvailable[MAX_DIFFICULTY_CVARS];
bool g_bDifficultyBaselinesCaptured;
int g_iDifficultyCvarCount;

Handle g_hDirectorPressureTimer = null;
Handle g_hAllSurvivorsDeadCheckTimer = null;
Handle g_hHardModeCountdownTimer = null;
Handle g_hHardModeActivationSoundTimer = null;
Handle g_hHardModeHordeWatchdogTimer = null;
float g_fHardModeLastCommonKillTime;
float g_fHardModeLastHordeTime;
bool g_bHardModeHordeWatchdogWarningLogged;
int g_iHardModeCountdown;
int g_iHardModeActivatorUserId;
bool g_bHardModeIncapRecoveryPending;
bool g_bHardModeActivationSequencePending;
bool g_bHardModeAmbientDensityBoostActive;
bool g_bHardModeFallbackMobRequestPending;
bool g_bHardModeFallbackMobPreHookObserved;
int g_iHardModeFallbackMobRequestedAmount;
bool g_bHardModeDensityBoostTriggeredThisRound;
bool g_bHardModeAmbientCvarWarningLogged;
ConVar g_hHardModeAmbientWanderingDensity = null;
ConVar g_hHardModeAmbientCommonLimit = null;
ConVar g_hHardModeAmbientNoCull = null;
ConVar g_hHardModeAmbientAlwaysAllowWanderers = null;
ConVar g_hHardModeAmbientDontClear = null;
ConVar g_hHardModeAmbientFogSpawn = null;
ConVar g_hHardModeAmbientThreatClearRadius = null;
char g_sHardModeAmbientNoCullOriginal[64];
char g_sHardModeAmbientAlwaysAllowWanderersOriginal[64];
char g_sHardModeAmbientDontClearOriginal[64];
char g_sHardModeAmbientFogSpawnOriginal[64];
char g_sHardModeAmbientThreatClearRadiusOriginal[64];
bool g_bHardModeAmbientNoCullBaselineCaptured;
bool g_bHardModeAmbientAlwaysAllowWanderersBaselineCaptured;
bool g_bHardModeAmbientDontClearBaselineCaptured;
bool g_bHardModeAmbientFogSpawnBaselineCaptured;
bool g_bHardModeAmbientThreatClearRadiusBaselineCaptured;
int g_iHardModeTankGateDoorRef = INVALID_ENT_REFERENCE;
int g_iHardModeTankGateTankUserId;
bool g_bHardModeTankGateLocked;
bool g_bHardModeTankGateTriggered;
bool g_bHardModeTankGateAwaitingTankSpawn;
bool g_bHardModeTankGateUnlocked;
bool g_bDirectorOverridesLogged;
bool g_bLeft4DHooksWarningLogged;


public void OnPluginStart()
{
    EngineVersion game = GetEngineVersion();

    if (game != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    LoadTranslations("l4d2_rbs_vote.phrases");

    g_hVoteCreationTimer = FindConVar("sv_vote_creation_timer");

    if (g_hVoteCreationTimer == null)
    {
        SetFailState("Could not find sv_vote_creation_timer.");
    }

    g_iOriginalVoteCreationTimer = g_hVoteCreationTimer.IntValue;
    g_hVoteCreationTimer.AddChangeHook(ConVarChanged_VoteCreationTimer);
    RemoveNativeVoteCooldown();

    BuildPath(Path_SM, g_sRbsVoteLogPath, sizeof(g_sRbsVoteLogPath), RBS_VOTE_LOG_FILE);
    RbsVoteLog("Plugin loaded: version=\"%s\" dedicated_vote_log=\"%s\".", PLUGIN_VERSION, RBS_VOTE_LOG_FILE);

    RegisterDifficultyCvars();

    // A successful vote or saferoom exit can start Hard Mode; one flag prevents either path from starting it twice.
    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("player_left_start_area", Event_PlayerLeftStartArea, EventHookMode_PostNoCopy);
    HookEvent("door_open", Event_DoorOpen, EventHookMode_Post);
    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("infected_death", Event_InfectedDeath, EventHookMode_Post);
    HookEvent("witch_killed", Event_WitchKilled, EventHookMode_Post);
    HookEvent("weapon_fire", Event_WeaponFire, EventHookMode_Post);
    HookEvent("player_incapacitated", Event_PlayerIncapacitated, EventHookMode_Post);
    HookEvent("player_use", Event_PlayerUse, EventHookMode_Pre);
    HookEvent("tank_spawn", Event_TankSpawn, EventHookMode_Post);
    HookEvent("tank_killed", Event_TankKilled, EventHookMode_Post);

    AddCommandListener(Command_CallVote, "callvote");
    RegisterRbsVoteCommands();
}


public void OnClientDisconnect(int client)
{
    ResetHardModeKillRefillClient(client);
}

public void OnPluginEnd()
{
    if (g_hAllSurvivorsDeadCheckTimer != null)
    {
        delete g_hAllSurvivorsDeadCheckTimer;
        g_hAllSurvivorsDeadCheckTimer = null;
    }

    ResetCustomVoteState();
    ResetHardModeRoundState();
    DisableHardModeKillRefill("plugin_end");
    StopHardModeActivationSound();
    DeactivateHardMode("plugin_end");

    if (g_hVoteCreationTimer != null)
    {
        g_hVoteCreationTimer.RemoveChangeHook(ConVarChanged_VoteCreationTimer);
        g_hVoteCreationTimer.IntValue = g_iOriginalVoteCreationTimer;
    }
}

public void OnConfigsExecuted()
{
    RemoveNativeVoteCooldown();

    if (!g_bDifficultyBaselinesCaptured)
    {
        CaptureDifficultyBaselines();
    }

    // Keep an already-active mode applied after map configs execute.
    // The saved percentage can activate after saferoom exit or through a successful vote.
    if (g_bHardModeActive && g_iHardPercent > 0)
    {
        ApplyHardMode(false);
    }
    else
    {
        RestoreOriginalDifficultyValues();
        if (g_bHardModeAmbientDensityBoostActive)
        {
            ApplyHardModeAmbientDensityOverrides();
        }
        StopDirectorSpawnPressure();
    }
}

public void OnMapStart()
{
    g_bHardModeActivatedThisRound = false;
    DisableHardModeKillRefill("map_start");
    ResetHardModeIncapRecoveryState("map_start");
    ResetCustomVoteState();
    StopDirectorSpawnPressure();
    ResetHardModeRoundState();
    RemoveNativeVoteCooldown();
    g_bDirectorOverridesLogged = false;
    PrecacheSound(BUZZER_SOUND, true);
    PrecacheSound(CUSTOM_VOTE_CALLED_SOUND, true);
    PrecacheSound(CUSTOM_VOTE_DECIDED_SOUND, true);
    PrecacheSound(HARD_MODE_COUNTDOWN_SOUND, true);
    PrecacheSound(HARD_MODE_ACTIVATION_SOUND, true);
    PrecacheSound(HARD_MODE_DEACTIVATION_SOUND, true);
    PrecacheSound(HARD_MODE_VOLUME_TRANSITION_SOUND, true);
}

public void OnMapEnd()
{
    ResetHardModeIncapRecoveryState("map_end");
    StopHardModeActivationSound();

    // A delayed survivor-death check must not leak into the next map.
    if (g_hAllSurvivorsDeadCheckTimer != null)
    {
        delete g_hAllSurvivorsDeadCheckTimer;
        g_hAllSurvivorsDeadCheckTimer = null;
    }

    // The no-map-change timer must be recreated on the next map, but the
    // configured percentage and currently active difficulty remain untouched.
    StopDirectorSpawnPressure();
    ResetHardModeRoundState();
}

public void OnLibraryAdded(const char[] name)
{
    if (StrEqual(name, "left4dhooks", false))
    {
        g_bLeft4DHooksWarningLogged = false;
        g_bHardModeHordeWatchdogWarningLogged = false;
        UpdateDirectorSpawnPressure();

        if (g_bHardModeActive && g_iHardPercent > 0)
        {
            StartHardModeHordeWatchdog();
        }
    }
}

public void OnLibraryRemoved(const char[] name)
{
    if (StrEqual(name, "left4dhooks", false))
    {
        StopDirectorSpawnPressure();
        StopHardModeHordeWatchdog();
    }
}

public void ConVarChanged_VoteCreationTimer(ConVar convar, const char[] oldValue, const char[] newValue)
{
    RemoveNativeVoteCooldown();
}

void RemoveNativeVoteCooldown()
{
    if (g_hVoteCreationTimer != null && g_hVoteCreationTimer.IntValue != 0)
    {
        g_hVoteCreationTimer.IntValue = 0;
    }
}

public Action Command_CallVote(int client, const char[] command, int argc)
{
    if (!IsValidHumanClient(client))
    {
        return Plugin_Handled;
    }

    if (argc < 1)
    {
        return Plugin_Continue;
    }

    char issue[64];
    char voteArgument[128];

    GetCmdArg(1, issue, sizeof(issue));
    voteArgument[0] = '\0';

    if (argc >= 2)
    {
        GetCmdArg(2, voteArgument, sizeof(voteArgument));
        StripQuotes(voteArgument);
        TrimString(voteArgument);
    }

    if (!CanClientStartRbsVote(client, issue, voteArgument, true))
    {
        return Plugin_Handled;
    }

    return Plugin_Continue;
}

void RegisterRbsVoteCommands()
{
    /*
     * sm_map normally belongs to SourceMod's basecommands plugin. If it already
     * exists, intercept it before the normal admin map command executes. If it
     * does not exist, create it ourselves.
     */
    if (CommandExists("sm_map"))
    {
        AddCommandListener(Command_MapVoteListener, "sm_map");
    }
    else
    {
        RegConsoleCmd("sm_map", Command_MapVote, "Start an RBS vote to change directly to a map.");
    }

    if (CommandExists("sm_hard"))
    {
        AddCommandListener(Command_HardVoteListener, "sm_hard");
    }
    else
    {
        RegConsoleCmd("sm_hard", Command_HardVote, "Start an RBS vote to set infected difficulty.");
    }
}

public Action Command_MapVoteListener(int client, const char[] command, int argc)
{
    if (!StrEqual(command, "sm_map", false))
    {
        return Plugin_Continue;
    }

    if (client == 0)
    {
        // Keep server-console sm_map behavior available to basecommands.
        return Plugin_Continue;
    }

    return HandleMapVoteCommand(client, argc);
}

public Action Command_MapVote(int client, int argc)
{
    if (client == 0)
    {
        return Plugin_Continue;
    }

    return HandleMapVoteCommand(client, argc);
}


public Action Command_HardVoteListener(int client, const char[] command, int argc)
{
    if (!StrEqual(command, "sm_hard", false))
    {
        return Plugin_Continue;
    }

    if (client == 0)
    {
        return Plugin_Continue;
    }

    return Command_HardVote(client, argc);
}

public Action Command_HardVote(int client, int argc)
{
    if (!IsValidHumanClient(client))
    {
        return Plugin_Handled;
    }

    if (g_bHardModeActivatedThisRound)
    {
        VoteChat(client, 0, "%T", "Vote_HardActivationAlreadyUsed", client);
        RbsVoteLog(
            "Hard Mode vote blocked: another activation source has already claimed this round; caller=%L.",
            client
        );
        return Plugin_Handled;
    }

    if (argc != 1)
    {
        PrintLocalizedCommandUsage(client, RbsCustomVote_Hard);
        return Plugin_Handled;
    }

    char argument[32];
    GetCmdArg(1, argument, sizeof(argument));
    TrimString(argument);

    int requestedPercent;
    if (StrEqual(argument, "max", false))
    {
        requestedPercent = RBS_HARD_MAX_PERCENT;
    }
    else if (!ParseHardPercent(argument, requestedPercent))
    {
        VoteChat(client, 0, "%T", "Vote_HardRange", client, RBS_HARD_MAX_PERCENT, "%");
        PrintHintText(client, "%T", "Vote_HardHintRange", client, RBS_HARD_MAX_PERCENT);
        return Plugin_Handled;
    }

    char value[16];
    IntToString(requestedPercent, value, sizeof(value));

    if (!CanBeginCustomVote(client, "HardDifficulty", value))
    {
        return Plugin_Handled;
    }

    g_iPendingHardPercent = requestedPercent;
    StartCustomVote(client, RbsCustomVote_Hard);

    return Plugin_Handled;
}

bool ParseHardPercent(const char[] text, int &percent)
{
    int length = strlen(text);
    if (length == 0)
    {
        return false;
    }

    for (int i = 0; i < length; i++)
    {
        if (text[i] < '0' || text[i] > '9')
        {
            return false;
        }
    }

    percent = StringToInt(text);

    return percent >= RBS_HARD_MIN_PERCENT
        && percent <= RBS_HARD_MAX_PERCENT;
}

Action HandleMapVoteCommand(int client, int argc)
{
    if (!IsValidHumanClient(client))
    {
        return Plugin_Handled;
    }

    if (argc != 1)
    {
        PrintLocalizedCommandUsage(client, RbsCustomVote_Map);
        return Plugin_Handled;
    }

    char mapName[PLATFORM_MAX_PATH];
    GetCmdArg(1, mapName, sizeof(mapName));
    StripQuotes(mapName);
    TrimString(mapName);

    if (mapName[0] == '\0')
    {
        PrintLocalizedCommandUsage(client, RbsCustomVote_Map);
        return Plugin_Handled;
    }

    /*
     * Intentionally do not call IsMapValid()/FindMap(). The requested map name
     * is passed directly to ForceChangeLevel() if the vote succeeds.
     */
    if (!CanBeginCustomVote(client, "ChangeMap", mapName))
    {
        return Plugin_Handled;
    }

    strcopy(g_sPendingMap, sizeof(g_sPendingMap), mapName);
    StartCustomVote(client, RbsCustomVote_Map);
    return Plugin_Handled;
}

bool CanBeginCustomVote(int client, const char[] issue, const char[] voteArgument)
{
    if (IsAnyRbsOrNativeVoteInProgress())
    {
        PrintLocalizedVoteInProgress(client);
        return false;
    }

    return CanClientStartRbsVote(client, issue, voteArgument, true);
}

bool CanClientStartRbsVote(int client, const char[] issue, const char[] voteArgument, bool announceAllowed)
{
    if (!IsValidHumanClient(client))
    {
        return false;
    }

    // AFK/inactive callers may never initiate native or RBS SourceMod votes.
    if (!IsActivePlayer(client))
    {
        AnnounceBlockedIdleCaller(client, issue, voteArgument);
        PlayBuzzer();
        LogBlockedVoteDetails(client, 0, issue, voteArgument, VoteBlock_IdleCaller, "");
        return false;
    }

    char protectionPreference[64];
    if (!GetVoteProtectionPreferenceKey(issue, protectionPreference, sizeof(protectionPreference)))
    {
        // Unknown or unsupported vote types are not governed by member options.
        if (announceAllowed)
        {
            AnnounceAllowedVote(client, issue);
        }
        return true;
    }

    int blocker = FindVoteProtectionBlocker(
        client,
        issue,
        voteArgument,
        protectionPreference
    );

    if (blocker > 0)
    {
        AnnounceBlockedByProtection(client, issue, voteArgument);
        PlayBuzzer();
        LogBlockedVoteDetails(
            client,
            blocker,
            issue,
            voteArgument,
            VoteBlock_MemberProtection,
            protectionPreference
        );
        return false;
    }

    if (announceAllowed)
    {
        AnnounceAllowedVote(client, issue);
    }

    return true;
}

int FindVoteProtectionBlocker(
    int caller,
    const char[] issue,
    const char[] voteArgument,
    const char[] protectionPreference
)
{
    bool callerIsMember = RBSPData_IsMember(caller);
    int callerRank = callerIsMember ? RBSPData_GetRank(caller) : RBS_PDATA_RANK_UNAVAILABLE;
    int callerPoints = callerIsMember ? RBSPData_GetPoints(caller) : RBS_PDATA_POINTS_UNAVAILABLE;

    bool isKickVote = StrEqual(issue, "Kick", false);
    int kickTarget = 0;

    if (isKickVote)
    {
        kickTarget = ResolveKickVoteTarget(voteArgument);

        // Kick Protection belongs only to the targeted player. If the target
        // cannot be resolved, do not let an unrelated member veto the kick.
        if (kickTarget <= 0)
        {
            RbsVoteLog(
                "Kick vote target could not be resolved; target-specific protection was not applied: caller=\"%L\" argument=\"%s\".",
                caller,
                voteArgument
            );
            return 0;
        }

        if (!RBSPData_IsMember(kickTarget))
        {
            return 0;
        }
    }

    for (int member = 1; member <= MaxClients; member++)
    {
        if (!IsValidHumanClient(member) || !RBSPData_IsMember(member))
        {
            continue;
        }

        if (isKickVote && member != kickTarget)
        {
            continue;
        }

        // AFK Bypass is evaluated first and applies to every caller.
        // When enabled by an AFK member, ignore that member completely.
        if (IsClientIdle(member)
            && GetVotePreferenceEnabled(member, VOTE_AFK_BYPASS_PREFERENCE))
        {
            continue;
        }

        if (callerIsMember)
        {
            // A member's own preferences never veto their own vote.
            if (member == caller)
            {
                continue;
            }

            // Rank Bypass only affects member-to-member evaluation.
            // Non-member callers must still respect this member's protections.
            if (GetVotePreferenceEnabled(member, VOTE_RANK_BYPASS_PREFERENCE))
            {
                continue;
            }

            int memberRank = RBSPData_GetRank(member);
            int memberPoints = RBSPData_GetPoints(member);

            // An unavailable member rank cannot establish veto priority.
            if (!IsMemberHigherPriority(
                member,
                memberRank,
                memberPoints,
                caller,
                callerRank,
                callerPoints
            ))
            {
                continue;
            }
        }

        if (GetVotePreferenceEnabled(member, protectionPreference))
        {
            return member;
        }
    }

    return 0;
}

bool IsMemberHigherPriority(
    int member,
    int memberRank,
    int memberPoints,
    int caller,
    int callerRank,
    int callerPoints
)
{
    if (memberRank == RBS_PDATA_RANK_UNAVAILABLE)
    {
        return false;
    }

    // An unavailable caller rank is treated as the lowest possible priority.
    if (callerRank == RBS_PDATA_RANK_UNAVAILABLE)
    {
        return true;
    }

    // PData rank 1 is the best rank.
    if (memberRank < callerRank)
    {
        return true;
    }

    if (memberRank > callerRank)
    {
        return false;
    }

    // Preserve the existing equal-rank tie-break: more points wins.
    if (memberPoints != callerPoints)
    {
        if (memberPoints == RBS_PDATA_POINTS_UNAVAILABLE)
        {
            return false;
        }

        if (callerPoints == RBS_PDATA_POINTS_UNAVAILABLE)
        {
            return true;
        }

        return memberPoints > callerPoints;
    }

    // Final deterministic tie-break: lower client index has priority.
    return member < caller;
}

bool GetVoteProtectionPreferenceKey(const char[] issue, char[] preference, int maxlen)
{
    preference[0] = '\0';

    if (StrEqual(issue, "Kick", false))
        strcopy(preference, maxlen, VOTE_KICK_PROTECTION_PREFERENCE);
    else if (StrEqual(issue, "ChangeDifficulty", false))
        strcopy(preference, maxlen, VOTE_DIFFICULTY_PROTECTION_PREFERENCE);
    else if (StrEqual(issue, "RestartGame", false))
        strcopy(preference, maxlen, VOTE_RESTART_PROTECTION_PREFERENCE);
    else if (StrEqual(issue, "ChangeMission", false))
        strcopy(preference, maxlen, VOTE_CAMPAIGN_PROTECTION_PREFERENCE);
    else if (StrEqual(issue, "ReturnToLobby", false))
        strcopy(preference, maxlen, VOTE_LOBBY_PROTECTION_PREFERENCE);
    else if (StrEqual(issue, "ChangeChapter", false))
        strcopy(preference, maxlen, VOTE_CHAPTER_PROTECTION_PREFERENCE);
    else if (StrEqual(issue, "ChangeAllTalk", false))
        strcopy(preference, maxlen, VOTE_ALLTALK_PROTECTION_PREFERENCE);
    else if (StrEqual(issue, "ChangeMap", false))
        strcopy(preference, maxlen, VOTE_MAP_PROTECTION_PREFERENCE);
    else if (StrEqual(issue, "HardDifficulty", false))
        strcopy(preference, maxlen, VOTE_HARDMODE_PROTECTION_PREFERENCE);

    return preference[0] != '\0';
}

bool GetVotePreferenceEnabled(int client, const char[] preference)
{
    if (!IsValidHumanClient(client)
        || GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference") != FeatureStatus_Available)
    {
        return false;
    }

    char value[16];
    value[0] = '\0';

    // TAB returns false for missing preferences and clears the output value.
    // Both cases are intentionally treated as OFF.
    if (!RBS_TAB_GetPreference(client, preference, value, sizeof(value)))
    {
        return false;
    }

    return StrEqual(value, "1", false)
        || StrEqual(value, "true", false)
        || StrEqual(value, "on", false);
}

bool IsAnyRbsOrNativeVoteInProgress()
{
    if (g_eCustomVoteType != RbsCustomVote_None || IsVoteInProgress())
    {
        return true;
    }

    int voteController = FindEntityByClassname(-1, "vote_controller");

    if (voteController > MaxClients
        && IsValidEntity(voteController)
        && HasEntProp(voteController, Prop_Send, "m_activeIssueIndex"))
    {
        return GetEntProp(voteController, Prop_Send, "m_activeIssueIndex") != -1;
    }

    return false;
}

bool StartCustomVote(int client, RbsCustomVoteType type)
{
    int voters[MAXPLAYERS + 1];
    int voterCount;

    for (int i = 1; i <= MaxClients; i++)
    {
        if (!IsValidHumanClient(i))
        {
            continue;
        }

        voters[voterCount++] = i;
    }

    if (voterCount == 0)
    {
        PrintLocalizedNoVoters(client);
        ResetCustomVoteState();
        return false;
    }

    Menu vote = new Menu(CustomVoteMenuHandler, MENU_ACTIONS_ALL);
    vote.VoteResultCallback = CustomVoteResultHandler;

    switch (type)
    {
        case RbsCustomVote_Map:
        {
            vote.SetTitle("%T", "Vote_MenuMap", LANG_SERVER, g_sPendingMap);
        }
        case RbsCustomVote_Hard:
        {
            if (g_iPendingHardPercent == 0)
                vote.SetTitle("%T", "Vote_MenuHardReset", LANG_SERVER);
            else
                vote.SetTitle("%T", "Vote_MenuHard", LANG_SERVER, g_iPendingHardPercent, "%");
        }
        default:
        {
            delete vote;
            ResetCustomVoteState();
            return false;
        }
    }

    char option[64];
    FormatEx(option, sizeof(option), "%T", "Vote_MenuYes", LANG_SERVER);
    vote.AddItem("yes", option);
    FormatEx(option, sizeof(option), "%T", "Vote_MenuNo", LANG_SERVER);
    vote.AddItem("no", option);
    vote.ExitButton = false;

    g_eCustomVoteType = type;

    if (!vote.DisplayVote(voters, voterCount, RBS_CUSTOM_VOTE_DURATION, VOTEFLAG_NO_REVOTES))
    {
        delete vote;
        ResetCustomVoteState();
        PrintLocalizedVoteStartFailed(client);
        return false;
    }

    EmitSoundToAll(CUSTOM_VOTE_CALLED_SOUND);
    AnnounceCustomVoteStarted(client, type);
    LogCustomVoteStarted(client, type);
    return true;
}

public int CustomVoteMenuHandler(Menu menu, MenuAction action, int param1, int param2)
{
    // A single shared vote, with per-recipient presentation only.
    if (action == MenuAction_Display)
    {
        char title[512];
        Panel panel = view_as<Panel>(param2);
        switch (g_eCustomVoteType)
        {
            case RbsCustomVote_Map: FormatEx(title, sizeof(title), "%T", "Vote_MenuMap", param1, g_sPendingMap);
            case RbsCustomVote_Hard:
            {
                FormatEx(title, sizeof(title), "%T", "Vote_MenuHard", param1, g_iPendingHardPercent, "%");
            }
            default: return 0;
        }
        panel.SetTitle(title);
        return 0;
    }
    else if (action == MenuAction_DisplayItem)
    {
        char item[16];
        char label[64];
        if (!menu.GetItem(param2, item, sizeof(item))) return 0;
        if (StrEqual(item, "yes", false))
            FormatEx(label, sizeof(label), "%T", "Vote_MenuYes", param1);
        else if (StrEqual(item, "no", false))
            FormatEx(label, sizeof(label), "%T", "Vote_MenuNo", param1);
        else
            return 0;
        return RedrawMenuItem(label);
    }
    else if (action == MenuAction_VoteCancel)
    {
        RbsCustomVoteType type = g_eCustomVoteType;
        ResetCustomVoteState();

        AnnounceCustomVoteCancelled(type);
        char typeName[16];
        GetCustomVoteTypeLogName(type, typeName, sizeof(typeName));

        RbsVoteLog("RBS SourceMod vote cancelled: type=\"%s\" reason=%d.",
                   typeName, param1);
    }
    else if (action == MenuAction_End)
    {
        delete menu;
    }

    return 0;
}

public void CustomVoteResultHandler(
    Menu menu,
    int numVotes,
    int numClients,
    const int[][] clientInfo,
    int numItems,
    const int[][] itemInfo)
{
    int yesVotes;
    int noVotes;

    for (int i = 0; i < numItems; i++)
    {
        char item[16];
        menu.GetItem(itemInfo[i][VOTEINFO_ITEM_INDEX], item, sizeof(item));

        if (StrEqual(item, "yes", false))
        {
            yesVotes = itemInfo[i][VOTEINFO_ITEM_VOTES];
        }
        else if (StrEqual(item, "no", false))
        {
            noVotes = itemInfo[i][VOTEINFO_ITEM_VOTES];
        }
    }

    EmitSoundToAll(CUSTOM_VOTE_DECIDED_SOUND);

    RbsCustomVoteType type = g_eCustomVoteType;
    int hardPercent = g_iPendingHardPercent;
    char mapName[PLATFORM_MAX_PATH];
    strcopy(mapName, sizeof(mapName), g_sPendingMap);

    int eligibleClients;
    for (int i = 0; i < numClients; i++)
    {
        if (clientInfo[i][VOTEINFO_CLIENT_INDEX] > 0)
        {
            eligibleClients++;
        }
    }

    char typeName[16];
    GetCustomVoteTypeLogName(type, typeName, sizeof(typeName));

    bool passed = yesVotes > noVotes;
    ResetCustomVoteState();

    if (!passed)
    {
        AnnounceCustomVoteResult(type, false, yesVotes, noVotes, mapName, hardPercent);
        RbsVoteLog(
            "RBS SourceMod vote failed: type=\"%s\" yes=%d no=%d votes=%d eligible=%d.",
            typeName,
            yesVotes,
            noVotes,
            numVotes,
            eligibleClients
        );
        return;
    }

    if (passed && type == RbsCustomVote_Hard && g_bHardModeActivatedThisRound)
    {
        for (int recipient = 1; recipient <= MaxClients; recipient++)
        {
            if (IsValidHumanClient(recipient))
            {
                VoteChat(recipient, 0, "%T", "Vote_HardActivationAlreadyUsed", recipient);
            }
        }

        RbsVoteLog(
            "Hard Mode vote result ignored: the activation countdown already started this round."
        );
        return;
    }

    AnnounceCustomVoteResult(type, true, yesVotes, noVotes, mapName, hardPercent);
    RbsVoteLog(
        "RBS SourceMod vote passed: type=\"%s\" yes=%d no=%d votes=%d eligible=%d map=\"%s\".",
        typeName,
        yesVotes,
        noVotes,
        numVotes,
        eligibleClients,
        mapName
    );

    switch (type)
    {
        case RbsCustomVote_Map:
        {
            DataPack pack = new DataPack();
            pack.WriteString(mapName);

            CreateTimer(
                RBS_VOTE_ACTION_DELAY,
                Timer_ChangeMap,
                pack,
                TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE
            );
        }
        case RbsCustomVote_Hard:
        {
            g_iHardBasePercent = hardPercent;

            if (hardPercent == 0)
            {
                // A successful disable vote also consumes this round's shared activation lock.
                DeactivateHardMode("disabled_by_hard_mode_vote");
                RbsVoteLog("Hard Mode disabled by successful vote: original difficulty values restored; activation lock remains consumed until next round.");
            }
            else if (g_bHardModeActive && g_iHardPercent == g_iHardBasePercent)
            {
                // Hard Mode is already active; do not restart its systems.
                RbsVoteLog(
                    "Hard Mode vote passed at the already-active percentage: active_percent=%d; shared activation lock engaged.",
                    g_iHardPercent
                );
            }
            else if (g_bHardModeIncapRecoveryPending || HasIncapacitatedSurvivors())
            {
                // Keep the new percentage and start/reuse the non-pausing incap restart countdown.
                g_bHardModeIncapRecoveryPending = true;
                g_iHardModeActivatorUserId = 0;
                StartHardModeCountdown(RBS_INCAP_RECOVERY_SECONDS, true);
                RbsVoteLog(
                    "Hard Mode percentage updated by vote while a survivor is incapacitated: configured_percent=%d; the 30-second restart countdown continues regardless of incap state.",
                    g_iHardBasePercent
                );
            }
            else
            {
                // A passed vote is the only way to start initial activation.
                g_iHardModeActivatorUserId = 0;
                StartHardModeCountdown(RBS_HARD_MODE_COUNTDOWN_SECONDS);
                RbsVoteLog(
                    "Hard Mode vote passed: configured_percent=%d factor=%.2f; activation_countdown_started=yes; activation_source=vote; saferoom_carryover_suppressed=yes; next_activation_available=next_round.",
                    g_iHardBasePercent,
                    1.0 + float(g_iHardBasePercent) / 100.0
                );
            }
        }
    }
}

public Action Timer_ChangeMap(Handle timer, DataPack pack)
{
    pack.Reset();

    char mapName[PLATFORM_MAX_PATH];
    pack.ReadString(mapName, sizeof(mapName));

    // Deliberately no map validation: let the engine attempt the requested map.
    ForceChangeLevel(mapName, "RBS map vote passed");
    return Plugin_Stop;
}

void ResetCustomVoteState()
{
    g_eCustomVoteType = RbsCustomVote_None;
    g_sPendingMap[0] = '\0';
    g_iPendingHardPercent = 0;
}


bool IsActivePlayer(int client)
{
    if (!IsValidHumanClient(client))
    {
        return false;
    }

    int team = GetClientTeam(client);

    // Survivor and infected players are active only when they are not idling.
    return (team == 2 || team == 3) && !IsClientIdle(client);
}

enum VoteBlockReason
{
    VoteBlock_IdleCaller = 0,
    VoteBlock_MemberProtection
};

void LogBlockedVoteDetails(
    int caller,
    int blocker,
    const char[] issue,
    const char[] voteArgument,
    VoteBlockReason reason,
    const char[] protectionPreference
)
{
    char callerSteamId[64];
    char callerIp[64];
    char callerLanguage[8];
    char callerRank[64];
    char callerMember[4];
    char callerActive[4];
    char reasonName[64];
    char argument[128];

    GetClientSteamIdForLog(caller, callerSteamId, sizeof(callerSteamId));
    GetClientIpForLog(caller, callerIp, sizeof(callerIp));
    GetClientLanguageForLog(caller, callerLanguage, sizeof(callerLanguage));
    GetClientRankForLog(caller, callerRank, sizeof(callerRank));
    GetBoolForLog(RBSPData_IsMember(caller), callerMember, sizeof(callerMember));
    GetBoolForLog(IsActivePlayer(caller), callerActive, sizeof(callerActive));
    GetVoteBlockReasonForLog(reason, reasonName, sizeof(reasonName));

    if (voteArgument[0] == '\0')
        strcopy(argument, sizeof(argument), "<none>");
    else
        strcopy(argument, sizeof(argument), voteArgument);

    int target = 0;
    if (StrEqual(issue, "Kick", false))
    {
        target = ResolveKickVoteTarget(voteArgument);
    }

    char blockerName[128];
    if (blocker > 0 && IsValidHumanClient(blocker))
        FormatEx(blockerName, sizeof(blockerName), "%N", blocker);
    else
        strcopy(blockerName, sizeof(blockerName), "none");

    RbsVoteLog(
        "Blocked vote: caller=\"%L\" steamid=\"%s\" ip=\"%s\" language=\"%s\" group_member=%s active=%s rank=%s issue=\"%s\" argument=\"%s\" reason=\"%s\" blocker=\"%s\" protection=\"%s\".",
        caller,
        callerSteamId,
        callerIp,
        callerLanguage,
        callerMember,
        callerActive,
        callerRank,
        issue,
        argument,
        reasonName,
        blockerName,
        protectionPreference
    );

    if (StrEqual(issue, "Kick", false))
    {
        if (target > 0)
            LogVoteKickTargetDetails(target, issue);
        else
            RbsVoteLog(
                "Blocked kick target could not be resolved: caller=\"%L\" raw_argument=\"%s\".",
                caller,
                argument
            );
    }

    if (blocker > 0 && IsValidHumanClient(blocker))
    {
        char blockerRank[64];
        GetClientRankForLog(blocker, blockerRank, sizeof(blockerRank));
        RbsVoteLog(
            "Vote protection blocker: member=\"%L\" rank=%s preference=\"%s\".",
            blocker,
            blockerRank,
            protectionPreference
        );
    }

    LogPresentGroupMembers(blocker, issue, protectionPreference);
}

void LogVoteKickTargetDetails(int target, const char[] issue)
{
    char steamId[64];
    char ip[64];
    char language[8];
    char rank[64];
    char member[4];
    char active[4];

    GetClientSteamIdForLog(target, steamId, sizeof(steamId));
    GetClientIpForLog(target, ip, sizeof(ip));
    GetClientLanguageForLog(target, language, sizeof(language));
    GetClientRankForLog(target, rank, sizeof(rank));
    GetBoolForLog(RBSPData_IsMember(target), member, sizeof(member));
    GetBoolForLog(IsActivePlayer(target), active, sizeof(active));

    RbsVoteLog(
        "Blocked vote target: issue=\"%s\" target=\"%L\" steamid=\"%s\" ip=\"%s\" language=\"%s\" group_member=%s active=%s rank=%s.",
        issue,
        target,
        steamId,
        ip,
        language,
        member,
        active,
        rank
    );
}

void LogPresentGroupMembers(int blocker, const char[] issue, const char[] protectionPreference)
{
    for (int member = 1; member <= MaxClients; member++)
    {
        if (!IsValidHumanClient(member) || !RBSPData_IsMember(member))
        {
            continue;
        }

        char steamId[64];
        char ip[64];
        char language[8];
        char rank[64];
        char active[4];
        char afk[4];
        char afkBypass[4];
        char rankBypass[4];
        char protection[4];
        char isBlocker[4];

        GetClientSteamIdForLog(member, steamId, sizeof(steamId));
        GetClientIpForLog(member, ip, sizeof(ip));
        GetClientLanguageForLog(member, language, sizeof(language));
        GetClientRankForLog(member, rank, sizeof(rank));
        GetBoolForLog(IsActivePlayer(member), active, sizeof(active));
        GetBoolForLog(IsClientIdle(member), afk, sizeof(afk));
        GetBoolForLog(
            GetVotePreferenceEnabled(member, VOTE_AFK_BYPASS_PREFERENCE),
            afkBypass,
            sizeof(afkBypass)
        );
        GetBoolForLog(
            GetVotePreferenceEnabled(member, VOTE_RANK_BYPASS_PREFERENCE),
            rankBypass,
            sizeof(rankBypass)
        );
        GetBoolForLog(
            protectionPreference[0] != '\0'
                && GetVotePreferenceEnabled(member, protectionPreference),
            protection,
            sizeof(protection)
        );
        GetBoolForLog(member == blocker, isBlocker, sizeof(isBlocker));

        RbsVoteLog(
            "Group member present during blocked vote: issue=\"%s\" member=\"%L\" steamid=\"%s\" ip=\"%s\" language=\"%s\" active=%s afk=%s afk_bypass=%s rank_bypass=%s protection=%s blocker=%s rank=%s.",
            issue,
            member,
            steamId,
            ip,
            language,
            active,
            afk,
            afkBypass,
            rankBypass,
            protection,
            isBlocker,
            rank
        );
    }
}

void GetClientSteamIdForLog(int client, char[] buffer, int maxlen)
{
    if (!IsValidHumanClient(client)
        || !GetClientAuthId(client, AuthId_Steam2, buffer, maxlen, true))
    {
        strcopy(buffer, maxlen, "UNKNOWN");
    }
}

void GetClientIpForLog(int client, char[] buffer, int maxlen)
{
    if (!IsValidHumanClient(client)
        || !GetClientIP(client, buffer, maxlen, true))
    {
        strcopy(buffer, maxlen, "UNKNOWN");
    }
}

void GetClientLanguageForLog(int client, char[] buffer, int maxlen)
{
    if (!IsValidHumanClient(client))
    {
        strcopy(buffer, maxlen, "UNKNOWN");
        return;
    }

    int language = GetClientLanguage(client);
    char code[8];
    char languageName[64];
    GetLanguageInfo(language, code, sizeof(code), languageName, sizeof(languageName));

    if (StrEqual(code, "pt", false)
        || StrEqual(code, "bp", false)
        || StrEqual(code, "pt-BR", false))
    {
        strcopy(buffer, maxlen, "ptbr");
        return;
    }

    if (code[0] == '\0')
    {
        strcopy(buffer, maxlen, "UNKNOWN");
        return;
    }

    strcopy(buffer, maxlen, code);
}

void GetClientRankForLog(int client, char[] buffer, int maxlen)
{
    if (!IsValidHumanClient(client))
    {
        strcopy(buffer, maxlen, "unavailable");
        return;
    }

    int rank = RBSPData_GetRank(client);

    if (rank == RBS_PDATA_RANK_UNAVAILABLE)
    {
        strcopy(buffer, maxlen, "unavailable");
        return;
    }

    int points = RBSPData_GetPoints(client);

    if (points == RBS_PDATA_POINTS_UNAVAILABLE)
    {
        Format(buffer, maxlen, "#%d (points unavailable)", rank);
        return;
    }

    Format(buffer, maxlen, "#%d (%d points)", rank, points);
}

void GetBoolForLog(bool value, char[] buffer, int maxlen)
{
    if (value)
    {
        strcopy(buffer, maxlen, "yes");
    }
    else
    {
        strcopy(buffer, maxlen, "no");
    }
}

void GetVoteBlockReasonForLog(VoteBlockReason reason, char[] buffer, int maxlen)
{
    switch (reason)
    {
        case VoteBlock_IdleCaller: strcopy(buffer, maxlen, "caller_inactive_or_afk");
        case VoteBlock_MemberProtection: strcopy(buffer, maxlen, "member_vote_protection_enabled");
        default: strcopy(buffer, maxlen, "unknown");
    }
}

void RbsVoteLog(const char[] message, any ...)
{
    char formatted[2048];
    VFormat(formatted, sizeof(formatted), message, 2);

    if (g_sRbsVoteLogPath[0] == '\0')
    {
        BuildPath(Path_SM, g_sRbsVoteLogPath, sizeof(g_sRbsVoteLogPath), RBS_VOTE_LOG_FILE);
    }

    LogToFileEx(g_sRbsVoteLogPath, "%s", formatted);
}

void AnnounceBlockedIdleCaller(int caller, const char[] issue, const char[] voteArgument)
{
    BroadcastBlockedVote(caller, issue, voteArgument, VoteBlock_IdleCaller);
    PrintLocalizedBlockHint(caller, VoteBlock_IdleCaller);
}

void AnnounceBlockedByProtection(int caller, const char[] issue, const char[] voteArgument)
{
    BroadcastBlockedVote(caller, issue, voteArgument, VoteBlock_MemberProtection);
}

// All fixed chat is localized before sending. The low-level MultiColors sender
// always sets USERMSG_BLOCKHOOKS (including messages without a team color).
// Wrap unusually long UTF-8 lines within the library's chat packet limit.
void VoteChat(int recipient, int author, const char[] format, any ...)
{
    char message[2048];
    VFormat(message, sizeof(message), format, 4);
    ReplaceString(message, sizeof(message), "{teamcolor}", "\x03");
    ReplaceString(message, sizeof(message), "{green}", "\x05");
    ReplaceString(message, sizeof(message), "{yellow}", "\x04");
    ReplaceString(message, sizeof(message), "{default}", "\x01");

    int length = strlen(message);
    int offset = 0;
    char color = '\x01';
    while (offset < length)
    {
        char packet[MAX_MESSAGE_LENGTH];
        int header = FormatEx(packet, sizeof(packet), "\x01%s ", CHAT_PREFIX);
        packet[header++] = color;
        int available = sizeof(packet) - header - 1;
        int end = offset + available;
        if (end > length) end = length;
        if (end < length)
        {
            // Don't split a UTF-8 character. Prefer a nearby word boundary.
            while (end > offset && (message[end] & 0xC0) == 0x80) end--;
            int space = end;
            while (space > offset && message[space] != ' ') space--;
            if (space > offset + available / 2) end = space;
        }
        if (end <= offset) break;
        for (int i = offset; i < end; i++)
        {
            char c = message[i];
            packet[header++] = c;
            if (c == '\x01' || c == '\x03' || c == '\x04' || c == '\x05') color = c;
        }
        packet[header] = '\0';
        C_SayText2(recipient, author, packet);
        offset = end;
        while (offset < length && message[offset] == ' ') offset++;
    }
}

void BroadcastBlockedVote(int caller, const char[] issue, const char[] voteArgument, VoteBlockReason reason)
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient)) continue;

        char voteAction[1024];
        GetLocalizedVoteAction(caller, issue, voteArgument, recipient, voteAction, sizeof(voteAction));
        VoteChat(recipient, caller, "%T", "Vote_Blocked", recipient, voteAction);
        PrintLocalizedKickTarget(recipient, issue, voteArgument);

        if (reason == VoteBlock_IdleCaller)
        {
            VoteChat(recipient, caller, "%T", "Vote_ReasonIdle", recipient, caller);
        }
    }
}

void AnnounceAllowedVote(int caller, const char[] issue)
{
    // The existing allowed-vote phrase includes member rank and points.
    // Do not display fabricated rank data for non-members or unavailable ranks.
    if (!RBSPData_IsMember(caller))
    {
        return;
    }

    int rank = RBSPData_GetRank(caller);
    if (rank == RBS_PDATA_RANK_UNAVAILABLE)
    {
        return;
    }

    int points = RBSPData_GetPoints(caller);

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient)) continue;
        char voteName[256];
        GetLocalizedVoteIssue(issue, recipient, voteName, sizeof(voteName));
        VoteChat(recipient, caller, "%T", "Vote_Allowed", recipient, caller, voteName, rank, points);
    }
}

void PrintLocalizedBlockHint(int caller, VoteBlockReason reason)
{
    if (!IsValidHumanClient(caller)) return;

    if (reason == VoteBlock_IdleCaller)
    {
        PrintHintText(caller, "%T", "Vote_HintIdle", caller);
    }
}

void PrintLocalizedKickTarget(int recipient, const char[] issue, const char[] voteArgument)
{
    if (!StrEqual(issue, "Kick", false) || voteArgument[0] == '\0') return;
    int target = ResolveKickVoteTarget(voteArgument);
    if (target > 0)
        VoteChat(recipient, target, "%T", "Vote_TargetPlayer", recipient, target);
    else
        VoteChat(recipient, 0, "%T", "Vote_TargetValue", recipient, voteArgument);
}

void GetLocalizedVoteAction(int caller, const char[] issue, const char[] voteArgument, int recipient, char[] buffer, int maxlen)
{
    if (StrEqual(issue, "Kick", false))
    {
        FormatEx(buffer, maxlen, "%T", "Vote_ActionKick", recipient, caller);
        return;
    }
    if (StrEqual(issue, "RestartGame", false))
    {
        FormatEx(buffer, maxlen, "%T", "Vote_ActionRestart", recipient, caller);
        return;
    }
    if (StrEqual(issue, "HardDifficulty", false))
    {
        int percent = StringToInt(voteArgument);
        if (percent == 0)
            FormatEx(buffer, maxlen, "%T", "Vote_ActionHardReset", recipient, caller);
        else
            FormatEx(buffer, maxlen, "%T", "Vote_ActionHardValue", recipient, caller, percent, "%");
        return;
    }
    if (StrEqual(issue, "ChangeDifficulty", false))
    {
        char value[256];
        GetLocalizedVoteValue(issue, voteArgument, recipient, value, sizeof(value));
        if (value[0] != '\0')
            FormatEx(buffer, maxlen, "%T", "Vote_ActionDifficultyValue", recipient, caller, value);
        else
            FormatEx(buffer, maxlen, "%T", "Vote_ActionDifficulty", recipient, caller);
        return;
    }
    if (StrEqual(issue, "ChangeMission", false))
    {
        if (voteArgument[0] != '\0')
            FormatEx(buffer, maxlen, "%T", "Vote_ActionCampaignValue", recipient, caller, voteArgument);
        else
            FormatEx(buffer, maxlen, "%T", "Vote_ActionCampaign", recipient, caller);
        return;
    }
    if (StrEqual(issue, "ChangeChapter", false))
    {
        if (voteArgument[0] != '\0')
            FormatEx(buffer, maxlen, "%T", "Vote_ActionChapterValue", recipient, caller, voteArgument);
        else
            FormatEx(buffer, maxlen, "%T", "Vote_ActionChapter", recipient, caller);
        return;
    }
    if (StrEqual(issue, "ReturnToLobby", false))
    {
        FormatEx(buffer, maxlen, "%T", "Vote_ActionLobby", recipient, caller);
        return;
    }
    if (StrEqual(issue, "ChangeAllTalk", false))
    {
        char value[256];
        GetLocalizedVoteValue(issue, voteArgument, recipient, value, sizeof(value));
        if (value[0] != '\0')
            FormatEx(buffer, maxlen, "%T", "Vote_ActionAllTalkValue", recipient, caller, value);
        else
            FormatEx(buffer, maxlen, "%T", "Vote_ActionAllTalk", recipient, caller);
        return;
    }
    char voteName[256];
    GetLocalizedVoteIssue(issue, recipient, voteName, sizeof(voteName));
    if (voteArgument[0] != '\0')
        FormatEx(buffer, maxlen, "%T", "Vote_ActionOtherValue", recipient, caller, voteName, voteArgument);
    else
        FormatEx(buffer, maxlen, "%T", "Vote_ActionOther", recipient, caller, voteName);
}

int ResolveKickVoteTarget(const char[] voteArgument)
{
    if (voteArgument[0] == '\0')
    {
        return 0;
    }

    int targetIdentifier = StringToInt(voteArgument);
    int target = GetClientOfUserId(targetIdentifier);

    if (IsValidHumanClient(target))
    {
        return target;
    }

    // Some vote callers/plugins may pass a client index instead of a user ID.
    if (IsValidHumanClient(targetIdentifier))
    {
        return targetIdentifier;
    }

    return 0;
}

void GetLocalizedVoteValue(const char[] issue, const char[] voteArgument, int recipient, char[] buffer, int maxlen)
{
    buffer[0] = '\0';
    if (voteArgument[0] == '\0') return;
    char key[48];
    key[0] = '\0';
    if (StrEqual(issue, "ChangeDifficulty", false))
    {
        if (StrEqual(voteArgument, "Easy", false)) strcopy(key, sizeof(key), "Vote_Easy");
        else if (StrEqual(voteArgument, "Normal", false)) strcopy(key, sizeof(key), "Vote_Normal");
        else if (StrEqual(voteArgument, "Hard", false)) strcopy(key, sizeof(key), "Vote_Advanced");
        else if (StrEqual(voteArgument, "Impossible", false)) strcopy(key, sizeof(key), "Vote_Expert");
    }
    if (StrEqual(issue, "ChangeAllTalk", false))
    {
        bool enabled = StrEqual(voteArgument, "1", false)
            || StrEqual(voteArgument, "On", false)
            || StrEqual(voteArgument, "Enable", false)
            || StrEqual(voteArgument, "Enabled", false);
        bool disabled = StrEqual(voteArgument, "0", false)
            || StrEqual(voteArgument, "Off", false)
            || StrEqual(voteArgument, "Disable", false)
            || StrEqual(voteArgument, "Disabled", false);
        if (enabled) strcopy(key, sizeof(key), "Vote_Enabled");
        else if (disabled) strcopy(key, sizeof(key), "Vote_Disabled");
    }
    if (key[0] != '\0') FormatEx(buffer, maxlen, "%T", key, recipient);
    else strcopy(buffer, maxlen, voteArgument);
}

void GetLocalizedVoteIssue(const char[] issue, int recipient, char[] buffer, int maxlen)
{
    char key[48];
    key[0] = '\0';
    if (StrEqual(issue, "Kick", false)) strcopy(key, sizeof(key), "Vote_IssueKick");
    else if (StrEqual(issue, "RestartGame", false)) strcopy(key, sizeof(key), "Vote_IssueRestart");
    else if (StrEqual(issue, "ChangeDifficulty", false)) strcopy(key, sizeof(key), "Vote_IssueDifficulty");
    else if (StrEqual(issue, "ChangeMission", false)) strcopy(key, sizeof(key), "Vote_IssueCampaign");
    else if (StrEqual(issue, "ChangeChapter", false)) strcopy(key, sizeof(key), "Vote_IssueChapter");
    else if (StrEqual(issue, "ReturnToLobby", false)) strcopy(key, sizeof(key), "Vote_IssueLobby");
    else if (StrEqual(issue, "ChangeAllTalk", false)) strcopy(key, sizeof(key), "Vote_IssueAllTalk");
    else if (StrEqual(issue, "ChangeMap", false)) strcopy(key, sizeof(key), "Vote_IssueMap");
    else if (StrEqual(issue, "HardDifficulty", false)) strcopy(key, sizeof(key), "Vote_IssueHard");
    if (key[0] != '\0') FormatEx(buffer, maxlen, "%T", key, recipient);
    else strcopy(buffer, maxlen, issue);
}

void PrintLocalizedCommandUsage(int client, RbsCustomVoteType type)
{
    switch (type)
    {
        case RbsCustomVote_Map: VoteChat(client, 0, "%T", "Vote_UsageMap", client);
        case RbsCustomVote_Hard:
        {
            VoteChat(client, 0, "%T", "Vote_HardUsage", client, RBS_HARD_MAX_PERCENT);
            PrintHintText(client, "%T", "Vote_HardHintUsage", client, RBS_HARD_MAX_PERCENT);
        }
    }
}

void PrintLocalizedVoteInProgress(int client)
{
    VoteChat(client, 0, "%T", "Vote_InProgress", client);
}

void PrintLocalizedNoVoters(int client)
{
    VoteChat(client, 0, "%T", "Vote_NoVoters", client);
}

void PrintLocalizedVoteStartFailed(int client)
{
    VoteChat(client, 0, "%T", "Vote_StartFailed", client);
}

void AnnounceCustomVoteStarted(int caller, RbsCustomVoteType type)
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient)) continue;
        switch (type)
        {
            case RbsCustomVote_Map: VoteChat(recipient, caller, "%T", "Vote_StartedMap", recipient, caller, g_sPendingMap);
            case RbsCustomVote_Hard:
            {
                if (g_iPendingHardPercent == 0)
                    VoteChat(recipient, caller, "%T", "Vote_StartedHardReset", recipient, caller);
                else
                    VoteChat(recipient, caller, "%T", "Vote_StartedHard", recipient, caller, g_iPendingHardPercent, "%");
            }
        }
    }
}

void AnnounceCustomVoteCancelled(RbsCustomVoteType type)
{
    if (type == RbsCustomVote_None) return;
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient)) continue;
        VoteChat(recipient, 0, "%T", "Vote_Cancelled", recipient);
    }
}

void AnnounceCustomVoteResult(RbsCustomVoteType type, bool passed, int yesVotes, int noVotes, const char[] mapName, int hardPercent)
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient)) continue;
        if (!passed)
        {
            if (type == RbsCustomVote_Hard)
            {
                if (hardPercent == 0)
                    VoteChat(recipient, 0, "%T", "Vote_FailedHardReset", recipient, yesVotes, noVotes);
                else
                    VoteChat(recipient, 0, "%T", "Vote_FailedHard", recipient, hardPercent, yesVotes, noVotes, "%");
            }
            else
                VoteChat(recipient, 0, "%T", "Vote_Failed", recipient, yesVotes, noVotes);
            continue;
        }
        switch (type)
        {
            case RbsCustomVote_Map: VoteChat(recipient, 0, "%T", "Vote_PassedMap", recipient, yesVotes, noVotes, mapName);
            case RbsCustomVote_Hard:
            {
                if (hardPercent == 0)
                    VoteChat(recipient, 0, "%T", "Vote_PassedHardReset", recipient, yesVotes, noVotes);
                else
                    VoteChat(recipient, 0, "%T", "Vote_PassedHard", recipient, hardPercent, yesVotes, noVotes, "%");
            }
        }
    }
}

void LogCustomVoteStarted(int caller, RbsCustomVoteType type)
{
    char value[PLATFORM_MAX_PATH];
    value[0] = '\0';

    if (type == RbsCustomVote_Map)
    {
        strcopy(value, sizeof(value), g_sPendingMap);
    }
    else if (type == RbsCustomVote_Hard)
    {
        IntToString(g_iPendingHardPercent, value, sizeof(value));
    }

    char typeName[16];
    GetCustomVoteTypeLogName(type, typeName, sizeof(typeName));

    RbsVoteLog(
        "RBS SourceMod vote started: caller=\"%L\" type=\"%s\" value=\"%s\".",
        caller,
        typeName,
        value
    );
}

void GetCustomVoteTypeLogName(RbsCustomVoteType type, char[] buffer, int maxlen)
{
    switch (type)
    {
        case RbsCustomVote_Map: strcopy(buffer, maxlen, "map");
        case RbsCustomVote_Hard: strcopy(buffer, maxlen, "hard");
        default: strcopy(buffer, maxlen, "none");
    }
}

void PlayBuzzer()
{
    EmitSoundToAll(BUZZER_SOUND);
}


// -----------------------------------------------------------------------------
// Integrated infected Hard Mode engine.
// No plugin ConVars or difficulty change hooks are created. Original values
// are captured once, then scaling is applied after a passed vote countdown;
// incap recovery can reactivate a mode previously enabled by a passed vote. A full team
// wipe (every survivor human or bot dead) resets Hard Mode to 0.
// !hard accepts 1..800; "max" selects 800. A full survivor team wipe resets it to 0.
// -----------------------------------------------------------------------------

void RegisterDifficultyCvars()
{
    // Population quantity: these scale with the approved percentage.
    AddDifficultyCvar("z_common_limit", false, false);
    AddDifficultyCvar("z_mob_spawn_min_size", false, false);
    AddDifficultyCvar("z_mob_spawn_max_size", false, false);
    AddDifficultyCvar("z_mega_mob_size", false, false);
    AddDifficultyCvar("z_mob_population_density", true, false);
    AddDifficultyCvar("z_wandering_density", true, false);

    // Spawn faucet: these are fixed to one second at every positive percentage.
    AddDifficultyCvar("z_mob_spawn_min_interval_expert", true, false);
    AddDifficultyCvar("z_mob_spawn_max_interval_expert", true, false);
    AddDifficultyCvar("director_special_respawn_interval", true, false);

    // Only Tank health scales; all other infected and Witch health stay vanilla.
    AddDifficultyCvar("z_tank_health", false, false);

    // Temporary pace-based ambient population override; these are not plugin ConVars.
    g_hHardModeAmbientWanderingDensity = FindConVar("z_wandering_density");
    g_hHardModeAmbientCommonLimit = FindConVar("z_common_limit");
    g_hHardModeAmbientNoCull = FindConVar("z_no_cull");
    g_hHardModeAmbientAlwaysAllowWanderers = FindConVar("director_always_allow_wanderers");
    g_hHardModeAmbientDontClear = FindConVar("z_dont_clear");
    g_hHardModeAmbientFogSpawn = FindConVar("z_fog_spawn");
    g_hHardModeAmbientThreatClearRadius = FindConVar("director_threat_clear_radius");
}

void AddDifficultyCvar(const char[] name, bool useFloat, bool divide)
{
    if (g_iDifficultyCvarCount >= MAX_DIFFICULTY_CVARS)
    {
        RbsVoteLog("Difficulty registry full; skipped ConVar \"%s\".", name);
        return;
    }

    int index = g_iDifficultyCvarCount++;
    strcopy(g_sDifficultyCvarNames[index], sizeof(g_sDifficultyCvarNames[]), name);
    g_bDifficultyUseFloat[index] = useFloat;
    g_bDifficultyDivide[index] = divide;

    g_hDifficultyCvars[index] = FindConVar(name);
    if (g_hDifficultyCvars[index] == null)
    {
        RbsVoteLog("Difficulty ConVar unavailable; skipped \"%s\".", name);
        return;
    }

    g_bDifficultyAvailable[index] = true;
}

void CaptureDifficultyBaselines()
{
    int found = 0;

    for (int i = 0; i < g_iDifficultyCvarCount; i++)
    {
        ConVar convar = g_hDifficultyCvars[i];
        if (convar == null || !g_bDifficultyAvailable[i])
        {
            continue;
        }

        // Keep the original server-configured value privately in memory.
        convar.GetString(g_sDifficultyOriginalStrings[i], sizeof(g_sDifficultyOriginalStrings[]));

        if (g_bDifficultyUseFloat[i])
        {
            g_fDifficultyOriginalValues[i] = convar.FloatValue;
        }
        else
        {
            g_fDifficultyOriginalValues[i] = float(convar.IntValue);
        }

        found++;
    }

    g_bHardModeAmbientNoCullBaselineCaptured = false;
    if (g_hHardModeAmbientNoCull != null)
    {
        g_hHardModeAmbientNoCull.GetString(g_sHardModeAmbientNoCullOriginal, sizeof(g_sHardModeAmbientNoCullOriginal));
        g_bHardModeAmbientNoCullBaselineCaptured = true;
    }
    g_bHardModeAmbientAlwaysAllowWanderersBaselineCaptured = false;
    if (g_hHardModeAmbientAlwaysAllowWanderers != null)
    {
        g_hHardModeAmbientAlwaysAllowWanderers.GetString(g_sHardModeAmbientAlwaysAllowWanderersOriginal, sizeof(g_sHardModeAmbientAlwaysAllowWanderersOriginal));
        g_bHardModeAmbientAlwaysAllowWanderersBaselineCaptured = true;
    }
    g_bHardModeAmbientDontClearBaselineCaptured = false;
    if (g_hHardModeAmbientDontClear != null)
    {
        g_hHardModeAmbientDontClear.GetString(g_sHardModeAmbientDontClearOriginal, sizeof(g_sHardModeAmbientDontClearOriginal));
        g_bHardModeAmbientDontClearBaselineCaptured = true;
    }
    g_bHardModeAmbientFogSpawnBaselineCaptured = false;
    if (g_hHardModeAmbientFogSpawn != null)
    {
        g_hHardModeAmbientFogSpawn.GetString(g_sHardModeAmbientFogSpawnOriginal, sizeof(g_sHardModeAmbientFogSpawnOriginal));
        g_bHardModeAmbientFogSpawnBaselineCaptured = true;
    }
    g_bHardModeAmbientThreatClearRadiusBaselineCaptured = false;
    if (g_hHardModeAmbientThreatClearRadius != null)
    {
        g_hHardModeAmbientThreatClearRadius.GetString(g_sHardModeAmbientThreatClearRadiusOriginal, sizeof(g_sHardModeAmbientThreatClearRadiusOriginal));
        g_bHardModeAmbientThreatClearRadiusBaselineCaptured = true;
    }

    g_bDifficultyBaselinesCaptured = true;

    RbsVoteLog(
        "Hard Mode original baselines captured once: available_cvars=%d registered=%d; plugin min/max clamps disabled.",
        found,
        g_iDifficultyCvarCount
    );
    RbsVoteLog(
        "Hard Mode ambient control baselines captured: director_always_allow_wanderers=%s z_no_cull=%s z_dont_clear=%s z_fog_spawn=%s director_threat_clear_radius=%s.",
        g_bHardModeAmbientAlwaysAllowWanderersBaselineCaptured ? g_sHardModeAmbientAlwaysAllowWanderersOriginal : "unavailable",
        g_bHardModeAmbientNoCullBaselineCaptured ? g_sHardModeAmbientNoCullOriginal : "unavailable",
        g_bHardModeAmbientDontClearBaselineCaptured ? g_sHardModeAmbientDontClearOriginal : "unavailable",
        g_bHardModeAmbientFogSpawnBaselineCaptured ? g_sHardModeAmbientFogSpawnOriginal : "unavailable",
        g_bHardModeAmbientThreatClearRadiusBaselineCaptured ? g_sHardModeAmbientThreatClearRadiusOriginal : "unavailable"
    );
}

void RestoreOriginalDifficultyValues()
{
    if (!g_bDifficultyBaselinesCaptured)
    {
        return;
    }

    for (int i = 0; i < g_iDifficultyCvarCount; i++)
    {
        if (g_hDifficultyCvars[i] == null || !g_bDifficultyAvailable[i])
        {
            continue;
        }

        g_hDifficultyCvars[i].SetString(g_sDifficultyOriginalStrings[i]);
    }
}

bool ApplyDifficultyPercent()
{
    if (!g_bDifficultyBaselinesCaptured)
    {
        return false;
    }

    if (g_iHardPercent <= 0)
    {
        RestoreOriginalDifficultyValues();
        return true;
    }

    float factor = 1.0 + (float(g_iHardPercent) / 100.0);
    int appliedCount = 0;

    for (int i = 0; i < g_iDifficultyCvarCount; i++)
    {
        if (g_hDifficultyCvars[i] == null || !g_bDifficultyAvailable[i])
        {
            continue;
        }

        float baseline = g_fDifficultyOriginalValues[i];

        bool isContinuousSpawnInterval =
            StrEqual(g_sDifficultyCvarNames[i], "z_mob_spawn_min_interval_expert", false)
            || StrEqual(g_sDifficultyCvarNames[i], "z_mob_spawn_max_interval_expert", false)
            || StrEqual(g_sDifficultyCvarNames[i], "director_special_respawn_interval", false);

        // Preserve zero and negative sentinel values for ordinary ConVars.
        // The three spawn-interval ConVars are deliberately forced to one
        // second at every positive percentage, even if their baseline was zero.
        if (baseline <= 0.0 && !isContinuousSpawnInterval)
        {
            continue;
        }

        // Spawn frequency is a binary faucet; percentage scales quantities only.
        float targetValue = isContinuousSpawnInterval
            ? 1.0
            : (g_bDifficultyDivide[i] ? baseline / factor : baseline * factor);

        if (g_bDifficultyUseFloat[i])
        {
            g_hDifficultyCvars[i].FloatValue = targetValue;
        }
        else
        {
            targetValue = float(RoundToNearest(targetValue));
            g_hDifficultyCvars[i].IntValue = RoundToNearest(targetValue);
        }

        float actualValue = g_bDifficultyUseFloat[i]
            ? g_hDifficultyCvars[i].FloatValue
            : float(g_hDifficultyCvars[i].IntValue);

        bool engineAdjusted = actualValue < targetValue - 0.00001
            || actualValue > targetValue + 0.00001;

        RbsVoteLog(
            "Hard Mode ConVar: name=\"%s\" baseline=%.8f target=%.8f actual=%.8f engine_adjusted=%s.",
            g_sDifficultyCvarNames[i],
            baseline,
            targetValue,
            actualValue,
            engineAdjusted ? "yes" : "no"
        );

        appliedCount++;
    }

    RbsVoteLog(
        "Hard Mode values applied from immutable baselines: percent=%d quantity_factor=%.2f spawn_faucet=ON at every positive percentage applied_cvars=%d.",
        g_iHardPercent,
        factor,
        appliedCount
    );

    return appliedCount > 0;
}

bool ApplyHardMode(bool playMegaMob)
{
    if (!g_bDifficultyBaselinesCaptured || g_iHardPercent <= 0)
    {
        return false;
    }

    g_bHardModeActive = true;
    bool applied = ApplyDifficultyPercent();

    if (!applied)
    {
        g_bHardModeActive = false;
        g_iHardPercent = 0;
        StopDirectorSpawnPressure();
        StopHardModeHordeWatchdog();
        return false;
    }

    if (g_bHardModeAmbientDensityBoostActive)
    {
        ApplyHardModeAmbientDensityOverrides();
    }

    g_bDirectorOverridesLogged = false;
    UpdateDirectorSpawnPressure();
    StartHardModeHordeWatchdog();

    // Play the transition cue only for an intentional activation/re-activation,
    // and only after every Hard Mode application step has succeeded. Config
    // reloads call ApplyHardMode(false), so they never replay this sound.
    if (playMegaMob)
    {
        int soundRecipients = 0;

        for (int client = 1; client <= MaxClients; client++)
        {
            if (!IsValidHumanClient(client) || GetClientTeam(client) != 2)
            {
                continue;
            }

            EmitSoundToClient(
                client,
                HARD_MODE_VOLUME_TRANSITION_SOUND,
                SOUND_FROM_PLAYER,
                SNDCHAN_ITEM,
                SNDLEVEL_NORMAL,
                SND_NOFLAGS,
                SNDVOL_NORMAL,
                SNDPITCH_NORMAL
            );
            soundRecipients++;
        }

        RbsVoteLog(
            "Hard Mode ApplyHardMode succeeded; mega-mob transition cue emitted once: recipients=%d sound=%s duration=%.3f.",
            soundRecipients,
            HARD_MODE_VOLUME_TRANSITION_SOUND,
            RBS_HARD_MODE_VOLUME_TRANSITION_SOUND_SECONDS
        );
    }

    return true;
}


// -----------------------------------------------------------------------------
// Hard Mode idle-horde fallback.
// Request one mob only when BOTH conditions have been quiet for five seconds:
// no common infected death and no Director/mob horde activity.
// -----------------------------------------------------------------------------

void StartHardModeHordeWatchdog()
{
    if (!g_bHardModeActive || g_iHardPercent <= 0)
    {
        StopHardModeHordeWatchdog();
        return;
    }

    if (!LibraryExists("left4dhooks"))
    {
        if (!g_bHardModeHordeWatchdogWarningLogged)
        {
            RbsVoteLog(
                "Hard Mode idle-horde fallback unavailable: Left4DHooks is not loaded, so natural horde activity cannot be detected."
            );
            g_bHardModeHordeWatchdogWarningLogged = true;
        }
        return;
    }

    if (g_hHardModeHordeWatchdogTimer != null)
    {
        return;
    }

    float now = GetGameTime();
    g_fHardModeLastCommonKillTime = now;
    g_fHardModeLastHordeTime = now;

    g_hHardModeHordeWatchdogTimer = CreateTimer(
        HARD_MODE_HORDE_CHECK_INTERVAL,
        Timer_CheckHardModeHordeActivity,
        _,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );

    if (g_hHardModeHordeWatchdogTimer == null)
    {
        RbsVoteLog("WARNING: Could not create the Hard Mode idle-horde watchdog timer.");
        return;
    }

    RbsVoteLog(
        "Hard Mode idle-horde fallback started: request one mob only when no common infected death AND no horde activity have occurred for %.1f seconds; check_interval=%.1f seconds.",
        HARD_MODE_HORDE_IDLE_SECONDS,
        HARD_MODE_HORDE_CHECK_INTERVAL
    );
}

void StopHardModeHordeWatchdog()
{
    if (g_hHardModeHordeWatchdogTimer != null)
    {
        delete g_hHardModeHordeWatchdogTimer;
        g_hHardModeHordeWatchdogTimer = null;
    }

    g_fHardModeLastCommonKillTime = 0.0;
    g_fHardModeLastHordeTime = 0.0;
}

int FindHardModeMobSpawnIssuer()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client)
            && GetClientTeam(client) == 2
            && IsPlayerAlive(client))
        {
            return client;
        }
    }

    return 0;
}

bool GetHardModeOriginalIntCvar(const char[] name, int &value)
{
    for (int i = 0; i < g_iDifficultyCvarCount; i++)
    {
        if (g_bDifficultyAvailable[i]
            && StrEqual(g_sDifficultyCvarNames[i], name, false))
        {
            value = RoundToNearest(g_fDifficultyOriginalValues[i]);
            return true;
        }
    }

    return false;
}

bool CalculateHardModeFallbackMobAmount(int &baseAmount, int &scaledAmount, float &factor)
{
    int baseMin;
    int baseMax;

    if (!g_bDifficultyBaselinesCaptured
        || !GetHardModeOriginalIntCvar("z_mob_spawn_min_size", baseMin)
        || !GetHardModeOriginalIntCvar("z_mob_spawn_max_size", baseMax)
        || baseMin < 1
        || baseMax < baseMin)
    {
        RbsVoteLog(
            "Hard Mode idle-horde fallback cancelled: original z_mob_spawn_min_size/max_size baselines are unavailable or invalid."
        );
        return false;
    }

    // Preserve the server's normal mob-size variability, then apply the
    // exact same quantity multiplier used by ApplyDifficultyPercent().
    baseAmount = GetRandomInt(baseMin, baseMax);
    factor = 1.0 + (float(g_iHardPercent) / 100.0);
    scaledAmount = RoundToNearest(float(baseAmount) * factor);

    if (scaledAmount < 1)
    {
        scaledAmount = 1;
    }

    return true;
}

public Action L4D_OnSpawnMob(int &amount)
{
    if (!g_bHardModeFallbackMobRequestPending)
    {
        return Plugin_Continue;
    }

    int directorCalculatedAmount = amount;
    amount = g_iHardModeFallbackMobRequestedAmount;
    g_bHardModeFallbackMobPreHookObserved = true;

    RbsVoteLog(
        "Hard Mode fallback mob amount overridden in L4D_OnSpawnMob: director_auto_amount=%d base_amount_scaled=%d hard_percent=%d quantity_factor=%.2f.",
        directorCalculatedAmount,
        amount,
        g_iHardPercent,
        1.0 + (float(g_iHardPercent) / 100.0)
    );

    return Plugin_Changed;
}

bool RequestHardModeFallbackMob(int issuer, float secondsSinceCommonKill, float secondsSinceHorde)
{
    if (issuer <= 0
        || issuer > MaxClients
        || !IsClientInGame(issuer)
        || GetClientTeam(issuer) != 2
        || !IsPlayerAlive(issuer))
    {
        return false;
    }

    int baseAmount;
    int scaledAmount;
    float factor;

    if (!CalculateHardModeFallbackMobAmount(baseAmount, scaledAmount, factor))
    {
        return false;
    }

    // Keep the round-long ambient density boost untouched. Only override the
    // amount passed to ZombieManager::SpawnMob for this one fallback request.
    g_fHardModeLastHordeTime = GetGameTime();
    g_iHardModeFallbackMobRequestedAmount = scaledAmount;
    g_bHardModeFallbackMobPreHookObserved = false;
    g_bHardModeFallbackMobRequestPending = true;

    int commandFlags = GetCommandFlags(HARD_MODE_MOB_SPAWN_COMMAND);
    SetCommandFlags(HARD_MODE_MOB_SPAWN_COMMAND, commandFlags & ~FCVAR_CHEAT);
    FakeClientCommand(issuer, "%s mob auto", HARD_MODE_MOB_SPAWN_COMMAND);
    SetCommandFlags(HARD_MODE_MOB_SPAWN_COMMAND, commandFlags);

    g_bHardModeFallbackMobRequestPending = false;

    if (!g_bHardModeFallbackMobPreHookObserved)
    {
        RbsVoteLog(
            "WARNING: Hard Mode fallback mob command did not reach L4D_OnSpawnMob pre-hook; exact-size override was not confirmed. issuer=%L requested_amount=%d.",
            issuer,
            scaledAmount
        );
        g_iHardModeFallbackMobRequestedAmount = 0;
        return false;
    }

    RbsVoteLog(
        "Hard Mode idle-horde fallback requested: no_common_kill_for=%.1f seconds; no_horde_for=%.1f seconds; issuer=%L base_amount=%d hard_percent=%d quantity_factor=%.2f exact_queued_amount=%d density_boost_left_active=yes.",
        secondsSinceCommonKill,
        secondsSinceHorde,
        issuer,
        baseAmount,
        g_iHardPercent,
        factor,
        scaledAmount
    );

    g_bHardModeFallbackMobPreHookObserved = false;
    g_iHardModeFallbackMobRequestedAmount = 0;
    return true;
}

public Action Timer_CheckHardModeHordeActivity(Handle timer)
{
    if (timer != g_hHardModeHordeWatchdogTimer)
    {
        return Plugin_Stop;
    }

    if (!g_bHardModeActive || g_iHardPercent <= 0 || !LibraryExists("left4dhooks"))
    {
        g_hHardModeHordeWatchdogTimer = null;
        return Plugin_Stop;
    }

    float now = GetGameTime();
    float secondsSinceCommonKill = now - g_fHardModeLastCommonKillTime;
    float secondsSinceHorde = now - g_fHardModeLastHordeTime;

    // Both conditions must be true. A recent common kill OR a recent horde
    // prevents a fallback mob request.
    if (secondsSinceCommonKill < HARD_MODE_HORDE_IDLE_SECONDS
        || secondsSinceHorde < HARD_MODE_HORDE_IDLE_SECONDS)
    {
        return Plugin_Continue;
    }

    int issuer = FindHardModeMobSpawnIssuer();
    if (issuer == 0)
    {
        return Plugin_Continue;
    }

    RequestHardModeFallbackMob(
        issuer,
        secondsSinceCommonKill,
        secondsSinceHorde
    );

    return Plugin_Continue;
}


// -----------------------------------------------------------------------------
// Director integration.
// At every positive percentage, keep the Director mob and SI spawn-attempt
// timers at a one-second faucet, maintain SustainPeak and disable relaxation.
// Survivor incap fully deactivates Hard Mode and restores original ConVars;
// after all incaps clear, a 30-second recovery timer reactivates the configured
// percentage. Difficulty quantities and Tank health scale only while Hard Mode
// is active. The Director owns normal infected spawning; the
// separate Hard Mode Tank Gate explicitly spawns one Tank when its door is used.
// -----------------------------------------------------------------------------

bool HasDirectorScriptScopeNative()
{
    return GetFeatureStatus(FeatureType_Native, "L4D2_GetDirectorScriptScope")
        == FeatureStatus_Available;
}

bool HasDirectorTimerNatives()
{
    return GetFeatureStatus(FeatureType_Native, "L4D2Direct_GetMobSpawnTimer")
            == FeatureStatus_Available
        && GetFeatureStatus(FeatureType_Native, "L4D2Direct_GetSIClassSpawnTimer")
            == FeatureStatus_Available
        && GetFeatureStatus(FeatureType_Native, "CTimer_Start")
            == FeatureStatus_Available
        && GetFeatureStatus(FeatureType_Native, "CTimer_HasStarted")
            == FeatureStatus_Available
        && GetFeatureStatus(FeatureType_Native, "CTimer_GetRemainingTime")
            == FeatureStatus_Available;
}

bool IsDirectorOptionsScope(int hScope)
{
    if (hScope == 0 || !HasDirectorScriptScopeNative())
    {
        return false;
    }

    int directorOptionsScope = L4D2_GetDirectorScriptScope(4);
    return directorOptionsScope != 0 && hScope == directorOptionsScope;
}

void LogDirectorOverridesOnce()
{
    if (g_bDirectorOverridesLogged)
    {
        return;
    }

    g_bDirectorOverridesLogged = true;
    float factor = 1.0 + (float(g_iHardPercent) / 100.0);
    RbsVoteLog("Hard Mode Director script scaling active: percent=%d factor=%.2f; plugin script-value caps removed.", g_iHardPercent, factor);
}

public Action L4D2_OnGetScriptValueInt(const char[] key, int &retVal, int hScope)
{
    if (!g_bHardModeActive || g_iHardPercent <= 0 || !IsDirectorOptionsScope(hScope))
    {
        return Plugin_Continue;
    }

    if (StrEqual(key, "LockTempo", false))
    {
        // Boolean pressure options switch ON as soon as Hard Mode is active.
        retVal = 1;
    }
    else if (StrEqual(key, "CommonLimit", false)
        || StrEqual(key, "MobMinSize", false)
        || StrEqual(key, "MobMaxSize", false)
        || StrEqual(key, "MegaMobSize", false))
    {
        if (retVal <= 0)
        {
            return Plugin_Continue;
        }

        float factor = 1.0 + (float(g_iHardPercent) / 100.0);
        retVal = RoundToNearest(float(retVal) * factor);
    }
    else
    {
        return Plugin_Continue;
    }

    LogDirectorOverridesOnce();
    return Plugin_Handled;
}

public Action L4D2_OnGetScriptValueFloat(const char[] key, float &retVal, int hScope)
{
    if (!g_bHardModeActive || g_iHardPercent <= 0 || !IsDirectorOptionsScope(hScope))
    {
        return Plugin_Continue;
    }

    float factor = 1.0 + (float(g_iHardPercent) / 100.0);

    if (StrEqual(key, "SpecialRespawnInterval", false)
        || StrEqual(key, "MobSpawnMinTime", false)
        || StrEqual(key, "MobSpawnMaxTime", false)
        || StrEqual(key, "SpecialInitialSpawnDelayMin", false)
        || StrEqual(key, "SpecialInitialSpawnDelayMax", false))
    {
        // The faucet is binary: one second at every positive percentage.
        retVal = 1.0;
    }
    else if (StrEqual(key, "WanderingZombieDensityModifier", false))
    {
        if (retVal <= 0.0)
        {
            return Plugin_Continue;
        }

        // Wandering infected density is a population quantity, not a timer.
        retVal *= factor;
    }
    else if (StrEqual(key, "SustainPeakMinTime", false)
        || StrEqual(key, "SustainPeakMaxTime", false))
    {
        // Keep the Director in SustainPeak at every positive percentage.
        retVal = RBS_DIRECTOR_SUSTAIN_TIME;
    }
    else if (StrEqual(key, "IntensityRelaxThreshold", false)
        || StrEqual(key, "RelaxMinInterval", false)
        || StrEqual(key, "RelaxMaxInterval", false)
        || StrEqual(key, "RelaxMaxFlowTravel", false))
    {
        // Do not let the Director enter its normal relaxation phase.
        retVal = 0.0;
    }
    else
    {
        return Plugin_Continue;
    }

    LogDirectorOverridesOnce();
    return Plugin_Handled;
}

void StopDirectorSpawnPressure()
{
    if (g_hDirectorPressureTimer != null)
    {
        delete g_hDirectorPressureTimer;
        g_hDirectorPressureTimer = null;
    }
}

void ResetHardModeIncapRecoveryState(const char[] reason)
{
    bool wasPending = g_bHardModeIncapRecoveryPending;
    g_bHardModeIncapRecoveryPending = false;

    if (wasPending)
    {
        RbsVoteLog("Hard Mode incap recovery state cleared: reason=%s.", reason);
    }
}

bool IsSurvivorIncapacitated(int client)
{
    if (!IsClientInGame(client)
        || GetClientTeam(client) != 2
        || !IsPlayerAlive(client)
        || !HasEntProp(client, Prop_Send, "m_isIncapacitated"))
    {
        return false;
    }

    return GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0;
}

bool HasIncapacitatedSurvivors()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsSurvivorIncapacitated(client))
        {
            return true;
        }
    }

    return false;
}

void UpdateDirectorSpawnPressure()
{
    // Common horde and SI spawn faucets are active at every positive Hard Mode value.
    if (!g_bHardModeActive || g_iHardPercent <= 0)
    {
        StopDirectorSpawnPressure();
        return;
    }

    if (!HasDirectorScriptScopeNative() && !g_bLeft4DHooksWarningLogged)
    {
        RbsVoteLog(
            "Hard Mode is +%d%% but Left4DHooks Director script hooks are unavailable; SustainPeak and relaxation overrides cannot run.",
            g_iHardPercent
        );
        g_bLeft4DHooksWarningLogged = true;
    }

    if (!HasDirectorTimerNatives())
    {
        if (!g_bLeft4DHooksWarningLogged)
        {
            RbsVoteLog(
                "Hard Mode is +%d%% but Left4DHooks timer natives are unavailable; continuous common horde and SI spawn faucets cannot run.",
                g_iHardPercent
            );
            g_bLeft4DHooksWarningLogged = true;
        }
        return;
    }

    if (g_hDirectorPressureTimer == null)
    {
        g_hDirectorPressureTimer = CreateTimer(
            RBS_DIRECTOR_SPAWN_TIMER_INTERVAL,
            Timer_ApplyDirectorSpawnPressure,
            _,
            TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
        );

        RbsVoteLog(
            "Hard Mode spawn faucet started: percent=%d common_mob_timer=%.1f seconds SI_respawn_interval=1.0 per_class_attempt_interval=%.1f seconds; no manual spawning; Director population limits unchanged.",
            g_iHardPercent,
            RBS_MOB_SPAWN_INTERVAL,
            RBS_SI_SPAWN_ATTEMPT_INTERVAL
        );
    }
}

public Action Timer_ApplyDirectorSpawnPressure(Handle timer)
{
    if (!g_bHardModeActive || g_iHardPercent <= 0 || !HasDirectorTimerNatives())
    {
        g_hDirectorPressureTimer = null;
        return Plugin_Stop;
    }

    // Keep all six class-specific SI attempt timers short at every positive
    // percentage. The Director still chooses and creates each infected.
    for (int zombieClass = 1; zombieClass <= 6; zombieClass++)
    {
        CountdownTimer spawnTimer = L4D2Direct_GetSIClassSpawnTimer(zombieClass);
        ShortenDirectorCountdownTimer(spawnTimer, RBS_SI_SPAWN_ATTEMPT_INTERVAL);
    }

    // Keep the natural common-mob countdown on the same one-second faucet
    // at every positive percentage. This requests Director mobs; it does
    // not manually spawn or bypass the Director's population accounting.
    CountdownTimer mobTimer = L4D2Direct_GetMobSpawnTimer();
    ShortenDirectorCountdownTimer(mobTimer, RBS_MOB_SPAWN_INTERVAL);

    return Plugin_Continue;
}

void ShortenDirectorCountdownTimer(CountdownTimer timer, float targetSeconds)
{
    if (timer == CTimer_Null)
    {
        return;
    }

    if (!CTimer_HasStarted(timer)
        || CTimer_GetRemainingTime(timer) > targetSeconds)
    {
        CTimer_Start(timer, targetSeconds);
    }
}

public void Event_PlayerIncapacitated(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("userid"));
    if (victim <= 0 || !IsClientInGame(victim) || GetClientTeam(victim) != 2)
    {
        return;
    }

    if (g_bHardModeActive && g_iHardPercent > 0)
    {
        int previousPercent = g_iHardPercent;
        DeactivateHardMode("survivor_incapacitated");
        g_bHardModeIncapRecoveryPending = (g_iHardBasePercent > 0);

        if (g_bHardModeIncapRecoveryPending)
        {
            StartHardModeCountdown(RBS_INCAP_RECOVERY_SECONDS, true);
        }

        RbsVoteLog(
            "Survivor incapacitated: client=%L; Hard Mode fully deactivated; previous_active_percent=%d; configured_percent=%d preserved; 30_second_restart_countdown_started=%s.",
            victim,
            previousPercent,
            g_iHardBasePercent,
            g_bHardModeIncapRecoveryPending ? "yes" : "no"
        );
        return;
    }

    // An incap never pauses an existing countdown or activation sound sequence.
    // Repeated incaps share the original 30-second restart timer.
    if (g_iHardBasePercent > 0
        && (g_hHardModeCountdownTimer != null
            || g_bHardModeActivationSequencePending
            || g_bHardModeIncapRecoveryPending))
    {
        RbsVoteLog(
            "Additional survivor incap does not interrupt Hard Mode restart: client=%L; countdown_or_audio_continues=yes; configured_percent=%d.",
            victim,
            g_iHardBasePercent
        );
    }
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("userid"));

    // Special infected kills use player_death; common infected and Witches
    // are handled by their dedicated events below.
    if (victim > 0 && IsClientInGame(victim) && GetClientTeam(victim) == 3)
    {
        int attacker = GetClientOfUserId(event.GetInt("attacker"));
        if (attacker != victim)
        {
            RewardHardModeClipKillShot(attacker, event);
        }
        return;
    }

    if (victim <= 0 || !IsClientInGame(victim) || GetClientTeam(victim) != 2)
    {
        return;
    }

    ResetHardModeKillRefillClient(victim);

    // Check after the death event has fully updated the survivor's alive state.
    if (g_hAllSurvivorsDeadCheckTimer == null)
    {
        g_hAllSurvivorsDeadCheckTimer = CreateTimer(
            0.2,
            Timer_CheckAllSurvivorsDead,
            _,
            TIMER_FLAG_NO_MAPCHANGE
        );
    }
}

public Action Timer_CheckAllSurvivorsDead(Handle timer, any data)
{
    g_hAllSurvivorsDeadCheckTimer = null;

    int survivorCount;
    int aliveSurvivorCount;

    // Include every survivor client: human players and survivor bots.
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client) || GetClientTeam(client) != 2)
        {
            continue;
        }

        survivorCount++;

        if (IsPlayerAlive(client))
        {
            aliveSurvivorCount++;
        }
    }

    // Do not treat an empty survivor team as a team wipe.
    if (survivorCount == 0)
    {
        return Plugin_Stop;
    }

    if (aliveSurvivorCount > 0)
    {
        // The restart countdown begins when an incap is detected, or when a
        // Hard Mode vote passes while a survivor is already incapacitated.
        // A subsequent survivor death does not restart or extend that countdown.
        return Plugin_Stop;
    }

    bool hardVotePending = (g_eCustomVoteType == RbsCustomVote_Hard);
    int previousActivePercent = g_iHardPercent;
    int previousConfiguredPercent = g_iHardBasePercent;
    bool hadHardMode = g_bHardModeActive
        || previousActivePercent > 0
        || previousConfiguredPercent > 0;

    // A team wipe invalidates any unfinished Hard Mode vote as well.
    if (hardVotePending)
    {
        if (IsVoteInProgress())
        {
            CancelVote();
        }
        else
        {
            ResetCustomVoteState();
        }
    }

    if (!hadHardMode && !hardVotePending)
    {
        return Plugin_Stop;
    }

    // All survivors are dead: clear both active and configured percentages.
    DeactivateHardMode("all_survivors_dead");
    g_iHardBasePercent = 0;
    ResetHardModeRoundState();

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (IsValidHumanClient(recipient))
        {
            VoteChat(recipient, 0, "%T", "Vote_HardResetAllDead", recipient);
        }
    }

    RbsVoteLog(
        "All survivors dead: Hard Mode reset to 0: survivors=%d alive=%d previous_active_percent=%d previous_configured_percent=%d hard_vote_cancelled=%s; original difficulty values restored.",
        survivorCount,
        aliveSurvivorCount,
        previousActivePercent,
        previousConfiguredPercent,
        hardVotePending ? "yes" : "no"
    );

    return Plugin_Stop;
}


// -----------------------------------------------------------------------------
// Hard Mode kill-to-refill.
// Primary weapons and pistol/Magnum secondaries can each earn one normal clip
// round per qualifying shot kill. A single shot that kills multiple infected
// still awards only one round. Only m_iClip1 changes; no reserve or upgrades.
// -----------------------------------------------------------------------------

bool IsHardModeKillRefillSurvivor(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == 2
        && IsPlayerAlive(client);
}

void EnableHardModeKillRefill()
{
    if (g_bHardModeKillRefillEnabled)
    {
        return;
    }

    g_bHardModeKillRefillEnabled = true;
    ResetHardModeKillRefillTracking();

    RbsVoteLog(
        "Hard Mode kill-to-refill enabled for this round: reward=+1 normal clip round per qualifying primary (excluding M60 and Grenade Launcher), pistol or Magnum shot kill; reserve ammo and ammo-upgrade state unchanged."
    );
}

void DisableHardModeKillRefill(const char[] reason)
{
    bool wasEnabled = g_bHardModeKillRefillEnabled;
    g_bHardModeKillRefillEnabled = false;
    ResetHardModeKillRefillTracking();

    if (wasEnabled)
    {
        RbsVoteLog(
            "Hard Mode kill-to-refill disabled: reason=%s; normal clip ammunition restored to standard kill behaviour.",
            reason
        );
    }
}

void ResetHardModeKillRefillClient(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    g_iHardModeShotSequence[client] = 0;

    for (int slot = 0; slot < 2; slot++)
    {
        g_iHardModeLastShotSerial[client][slot] = 0;
        g_iHardModeRewardedShotSerial[client][slot] = 0;
        g_iHardModeLastShotWeaponRef[client][slot] = INVALID_ENT_REFERENCE;
    }
}

void ResetHardModeKillRefillTracking()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetHardModeKillRefillClient(client);
    }
}

bool IsHardModePistolOrMagnum(int weapon)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return false;
    }

    char classname[64];
    GetEntityClassname(weapon, classname, sizeof(classname));

    return StrEqual(classname, "weapon_pistol", false)
        || StrEqual(classname, "weapon_pistol_magnum", false);
}

bool IsHardModeKillRefillExcludedWeapon(int weapon)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return false;
    }

    char classname[64];
    GetEntityClassname(weapon, classname, sizeof(classname));

    return StrEqual(classname, "weapon_rifle_m60", false)
        || StrEqual(classname, "weapon_grenade_launcher", false);
}

bool IsHardModeKillRefillExcludedEventWeapon(const char[] eventWeapon)
{
    if (eventWeapon[0] == '\0')
    {
        return false;
    }

    char weaponName[64];
    strcopy(weaponName, sizeof(weaponName), eventWeapon);
    StripHardModeWeaponPrefix(weaponName, sizeof(weaponName));

    return StrEqual(weaponName, "rifle_m60", false)
        || StrEqual(weaponName, "m60", false)
        || StrContains(weaponName, "grenade_launcher", false) != -1;
}

public void Event_WeaponFire(Event event, const char[] name, bool dontBroadcast)
{
    if (!g_bHardModeKillRefillEnabled)
    {
        return;
    }

    int client = GetClientOfUserId(event.GetInt("userid"));
    if (!IsHardModeKillRefillSurvivor(client)
        || !HasEntProp(client, Prop_Send, "m_hActiveWeapon"))
    {
        return;
    }

    int activeWeapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
    if (activeWeapon <= MaxClients
        || !IsValidEntity(activeWeapon)
        || GetHardModeWeaponClip(activeWeapon) < 0)
    {
        return;
    }

    int trackedSlot = -1;

    int primary = GetPlayerWeaponSlot(client, 0);
    if (activeWeapon == primary)
    {
        trackedSlot = 0;
    }
    else
    {
        int secondary = GetPlayerWeaponSlot(client, 1);
        if (activeWeapon == secondary && IsHardModePistolOrMagnum(secondary))
        {
            trackedSlot = 1;
        }
    }

    if (trackedSlot == -1)
    {
        return;
    }

    if (trackedSlot == 0 && IsHardModeKillRefillExcludedWeapon(activeWeapon))
    {
        // Do not let a later kill event with an empty weapon field be credited
        // to an earlier primary-weapon shot.
        g_iHardModeLastShotSerial[client][0] = 0;
        g_iHardModeRewardedShotSerial[client][0] = 0;
        g_iHardModeLastShotWeaponRef[client][0] = INVALID_ENT_REFERENCE;
        return;
    }

    g_iHardModeShotSequence[client]++;
    if (g_iHardModeShotSequence[client] <= 0)
    {
        // Extremely defensive overflow reset.
        g_iHardModeShotSequence[client] = 1;
        for (int slot = 0; slot < 2; slot++)
        {
            g_iHardModeLastShotSerial[client][slot] = 0;
            g_iHardModeRewardedShotSerial[client][slot] = 0;
        }
    }

    g_iHardModeLastShotSerial[client][trackedSlot] = g_iHardModeShotSequence[client];
    g_iHardModeLastShotWeaponRef[client][trackedSlot] = EntIndexToEntRef(activeWeapon);
}

public void Event_InfectedDeath(Event event, const char[] name, bool dontBroadcast)
{
    // Any common infected death resets the fallback horde's kill-idle clock.
    if (g_bHardModeActive && g_iHardPercent > 0)
    {
        g_fHardModeLastCommonKillTime = GetGameTime();
    }

    if (!g_bHardModeKillRefillEnabled)
    {
        return;
    }

    RewardHardModeClipKillShot(
        GetClientOfUserId(event.GetInt("attacker")),
        event
    );
}

// Left4DHooks horde activity callbacks. OnMobRushStart covers random,
// mini, finale and boomer hordes. SpawnMob covers natural and z_spawn mob
// queue requests; SpawnITMob covers infected-type mob queue requests.
public void L4D_OnMobRushStart_Post()
{
    if (g_bHardModeActive && g_iHardPercent > 0)
    {
        g_fHardModeLastHordeTime = GetGameTime();
    }
}

public void L4D_OnSpawnMob_Post(int amount)
{
    if (g_bHardModeActive && g_iHardPercent > 0)
    {
        g_fHardModeLastHordeTime = GetGameTime();
    }

    if (g_bHardModeFallbackMobRequestPending)
    {
        RbsVoteLog(
            "Hard Mode fallback mob queued: requested_amount=%d actual_post_hook_amount=%d.",
            g_iHardModeFallbackMobRequestedAmount,
            amount
        );
    }
}

public void L4D_OnSpawnITMob_Post(int amount)
{
    if (g_bHardModeActive && g_iHardPercent > 0)
    {
        g_fHardModeLastHordeTime = GetGameTime();
    }
}

public void Event_WitchKilled(Event event, const char[] name, bool dontBroadcast)
{
    if (!g_bHardModeKillRefillEnabled)
    {
        return;
    }

    RewardHardModeClipKillShot(
        GetClientOfUserId(event.GetInt("userid")),
        event
    );
}

void RewardHardModeClipKillShot(int client, Event event)
{
    if (!g_bHardModeKillRefillEnabled || !IsHardModeKillRefillSurvivor(client))
    {
        return;
    }

    char eventWeapon[64];
    event.GetString("weapon", eventWeapon, sizeof(eventWeapon));

    if (IsHardModeKillRefillExcludedEventWeapon(eventWeapon))
    {
        return;
    }

    int trackedSlot = -1;
    int trackedWeapon = INVALID_ENT_REFERENCE;
    int shotSerial = 0;

    // Prefer the exact weapon reported by the death event.
    if (eventWeapon[0] != '\0')
    {
        for (int slot = 0; slot < 2; slot++)
        {
            int candidate = EntRefToEntIndex(g_iHardModeLastShotWeaponRef[client][slot]);
            if (g_iHardModeLastShotSerial[client][slot] <= 0
                || candidate <= MaxClients
                || !IsValidEntity(candidate)
                || GetPlayerWeaponSlot(client, slot) != candidate)
            {
                continue;
            }

            if (slot == 1 && !IsHardModePistolOrMagnum(candidate))
            {
                continue;
            }

            if (slot == 0 && IsHardModeKillRefillExcludedWeapon(candidate))
            {
                continue;
            }

            if (DoesHardModeEventWeaponMatchEntity(eventWeapon, candidate))
            {
                trackedSlot = slot;
                trackedWeapon = candidate;
                shotSerial = g_iHardModeLastShotSerial[client][slot];
                break;
            }
        }

        // A non-empty event weapon that matches neither tracked weapon must not
        // be credited to a different weapon.
        if (trackedSlot == -1)
        {
            return;
        }
    }
    else
    {
        // Some kill events (notably certain Witch/projectile cases) omit the
        // weapon name. Use the most recently fired valid tracked slot.
        int newestShotSerial = 0;

        for (int slot = 0; slot < 2; slot++)
        {
            int candidate = EntRefToEntIndex(g_iHardModeLastShotWeaponRef[client][slot]);
            if (g_iHardModeLastShotSerial[client][slot] <= 0
                || candidate <= MaxClients
                || !IsValidEntity(candidate)
                || GetPlayerWeaponSlot(client, slot) != candidate)
            {
                continue;
            }

            if (slot == 1 && !IsHardModePistolOrMagnum(candidate))
            {
                continue;
            }

            if (slot == 0 && IsHardModeKillRefillExcludedWeapon(candidate))
            {
                continue;
            }

            if (g_iHardModeLastShotSerial[client][slot] > newestShotSerial)
            {
                newestShotSerial = g_iHardModeLastShotSerial[client][slot];
                trackedSlot = slot;
                trackedWeapon = candidate;
                shotSerial = newestShotSerial;
            }
        }
    }

    if (trackedSlot == -1
        || shotSerial <= 0
        || g_iHardModeRewardedShotSerial[client][trackedSlot] == shotSerial)
    {
        return;
    }

    int clip = GetHardModeWeaponClip(trackedWeapon);
    if (clip < 0)
    {
        return;
    }

    // One reward per shot, even if a shotgun blast or penetrating bullet kills
    // multiple infected. Only m_iClip1 is changed; no reserve or upgrade data.
    g_iHardModeRewardedShotSerial[client][trackedSlot] = shotSerial;
    SetHardModeWeaponClip(trackedWeapon, clip + 1);
}

int GetHardModeWeaponClip(int weapon)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return -1;
    }

    if (HasEntProp(weapon, Prop_Data, "m_iClip1"))
    {
        return GetEntProp(weapon, Prop_Data, "m_iClip1");
    }

    if (HasEntProp(weapon, Prop_Send, "m_iClip1"))
    {
        return GetEntProp(weapon, Prop_Send, "m_iClip1");
    }

    return -1;
}

void SetHardModeWeaponClip(int weapon, int clip)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return;
    }

    if (HasEntProp(weapon, Prop_Data, "m_iClip1"))
    {
        SetEntProp(weapon, Prop_Data, "m_iClip1", clip);
    }
    else if (HasEntProp(weapon, Prop_Send, "m_iClip1"))
    {
        SetEntProp(weapon, Prop_Send, "m_iClip1", clip);
    }
}

bool DoesHardModeEventWeaponMatchEntity(const char[] eventWeapon, int weapon)
{
    if (weapon <= MaxClients || !IsValidEntity(weapon))
    {
        return false;
    }

    char eventName[64];
    char entityName[64];
    strcopy(eventName, sizeof(eventName), eventWeapon);
    GetEntityClassname(weapon, entityName, sizeof(entityName));

    StripHardModeWeaponPrefix(eventName, sizeof(eventName));
    StripHardModeWeaponPrefix(entityName, sizeof(entityName));

    if (StrEqual(eventName, entityName, false))
    {
        return true;
    }

    return false;
}

void StripHardModeWeaponPrefix(char[] weaponName, int maxLength)
{
    if (StrContains(weaponName, "weapon_", false) == 0)
    {
        strcopy(weaponName, maxLength, weaponName[7]);
    }
}

public Action Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    g_bHardModeActivatedThisRound = false;
    ResetHardModeRoundState();
    DisableHardModeKillRefill("round_start");
    DeactivateHardMode("round_start");

    RbsVoteLog(
        "Round started: original difficulty values restored; configured_percent=%d; Hard Mode activation flag reset.",
        g_iHardBasePercent
    );

    return Plugin_Continue;
}


public Action Event_PlayerLeftStartArea(Event event, const char[] name, bool dontBroadcast)
{
    g_bSaferoomExitSignaled = true;
    RbsVoteLog(
        "player_left_start_area fired; waiting for active survivor movement outside the checkpoint."
    );
    return Plugin_Continue;
}

public Action Event_DoorOpen(Event event, const char[] name, bool dontBroadcast)
{
    if (!event.GetBool("checkpoint") || !event.GetBool("closed"))
    {
        return Plugin_Continue;
    }

    g_bSaferoomExitSignaled = true;
    RbsVoteLog(
        "Starting checkpoint door opened; waiting for active survivor movement outside the checkpoint."
    );
    return Plugin_Continue;
}

public Action OnPlayerRunCmd(
    int client,
    int &buttons,
    int &impulse,
    float vel[3],
    float angles[3],
    int &weapon
)
{
    if (g_bLeftSafeAreaOccurred || !g_bSaferoomExitSignaled)
    {
        return Plugin_Continue;
    }

    if (!IsClientActiveSurvivorForHardMode(client) || !DidClientStartMoving(buttons, vel))
    {
        return Plugin_Continue;
    }

    if (IsClientInsideSafeArea(client))
    {
        return Plugin_Continue;
    }

    g_bLeftSafeAreaOccurred = true;
    RbsVoteLog(
        "First active survivor movement outside the checkpoint detected: client=%L; checking previous-map Hard Mode carry-over.",
        client
    );
    ActivateHardModeAfterSaferoomExit(client);
    return Plugin_Continue;
}

void ActivateHardModeAfterSaferoomExit(int client)
{
    if (g_bHardModeActivatedThisRound)
    {
        RbsVoteLog("Saferoom exit ignored: Hard Mode activation has already started this round.");
        return;
    }

    if (g_iHardBasePercent <= 0)
    {
        RbsVoteLog("Saferoom exit ignored: no Hard Mode percentage is configured.");
        return;
    }

    if (!g_bDifficultyBaselinesCaptured)
    {
        RbsVoteLog("Saferoom exit ignored: original difficulty baselines were not captured.");
        return;
    }

    g_iHardModeActivatorUserId = GetClientUserId(client);
    StartHardModeCountdown(RBS_HARD_MODE_COUNTDOWN_SECONDS);
}

bool IsClientActiveSurvivorForHardMode(int client)
{
    return IsValidHumanClient(client)
        && GetClientTeam(client) == 2
        && IsPlayerAlive(client)
        && !IsClientIdle(client);
}

bool IsClientInsideSafeArea(int client)
{
    if (!IsValidHumanClient(client) || !HasEntProp(client, Prop_Send, "m_isInCheckpoint"))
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

bool IsClientIdle(int client)
{
    if (!IsValidHumanClient(client))
    {
        return false;
    }

    int userid = GetClientUserId(client);
    if (userid <= 0)
    {
        return false;
    }

    for (int bot = 1; bot <= MaxClients; bot++)
    {
        if (!IsClientInGame(bot) || !IsFakeClient(bot) || GetClientTeam(bot) != 2)
        {
            continue;
        }

        if (HasEntProp(bot, Prop_Send, "m_humanSpectatorUserID")
            && GetEntProp(bot, Prop_Send, "m_humanSpectatorUserID") == userid)
        {
            return true;
        }

        if (HasEntProp(bot, Prop_Send, "m_humanSpectatorEntIndex")
            && GetEntProp(bot, Prop_Send, "m_humanSpectatorEntIndex") == client)
        {
            return true;
        }
    }

    return false;
}

void StartHardModeCountdown(int counter, bool incapRecovery = false)
{
    if (incapRecovery)
    {
        if (!g_bHardModeIncapRecoveryPending || g_iHardBasePercent <= 0)
        {
            return;
        }

        if (g_hHardModeCountdownTimer != null
            || g_bHardModeActivationSequencePending)
        {
            return;
        }

        g_iHardModeActivatorUserId = 0;
    }
    else if (g_bHardModeActivatedThisRound
        || g_hHardModeCountdownTimer != null
        || g_bHardModeActivationSequencePending)
    {
        RbsVoteLog(
            "Hard Mode countdown request ignored: activation has already started this round."
        );
        return;
    }

    // Both vote and saferoom activation paths use this one flag.
    // Set it only after the countdown request has passed its validation.
    g_bHardModeActivatedThisRound = true;
    g_iHardModeCountdown = counter;

    // Apply ambient density immediately when a valid Hard Mode countdown starts.
    // This intentionally precedes the countdown, activation sounds and difficulty application.
    if (g_iHardBasePercent > 0)
    {
        EnableHardModeAmbientDensityBoost(
            incapRecovery ? "incap_recovery_countdown_started" : "activation_countdown_started"
        );
    }

    if (g_iHardModeCountdown <= 0)
    {
        BeginHardModeActivationSequence();
        return;
    }

    ShowHardModeCountdown(g_iHardModeCountdown);
    g_hHardModeCountdownTimer = CreateTimer(
        1.0,
        Timer_HardModeCountdown,
        _,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );

    if (g_hHardModeCountdownTimer == null)
    {
        RbsVoteLog(
            "Hard Mode countdown timer could not be created; starting the pre-activation sound sequence immediately for configured_percent=%d.",
            g_iHardBasePercent
        );
        g_iHardModeCountdown = 0;
        BeginHardModeActivationSequence();
        return;
    }

    if (incapRecovery)
    {
        RbsVoteLog(
            "Hard Mode restart countdown started immediately after survivor incap: seconds=%d configured_percent=%d.",
            counter,
            g_iHardBasePercent
        );
    }
    else
    {
        RbsVoteLog(
            "Hard Mode activation countdown started: seconds=%d configured_percent=%d.",
            counter,
            g_iHardBasePercent
        );
    }
}

public Action Timer_HardModeCountdown(Handle timer, any data)
{
    if (timer != g_hHardModeCountdownTimer)
    {
        return Plugin_Stop;
    }

    g_iHardModeCountdown--;

    // Start the church bell at the final second of the countdown.
    // The bell then runs for its full 15-second interval before the mega-mob
    // cue starts and Hard Mode is applied.
    if (g_iHardModeCountdown <= 1)
    {
        g_iHardModeCountdown = 1;
        g_hHardModeCountdownTimer = null;
        ShowHardModeCountdown(1);
        BeginHardModeActivationSequence();
        return Plugin_Stop;
    }

    ShowHardModeCountdown(g_iHardModeCountdown);
    return Plugin_Continue;
}

void ShowHardModeCountdown(int counter)
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient) || GetClientTeam(recipient) != 2)
        {
            continue;
        }

        if (counter <= 1)
        {
            PrintHintText(recipient, "%T", "Vote_HardCountdownFinal", recipient);
            continue;
        }

        PrintHintText(recipient, "%T", "Vote_HardCountdown", recipient, counter);
        EmitSoundToClient(
            recipient,
            HARD_MODE_COUNTDOWN_SOUND,
            SOUND_FROM_PLAYER,
            SNDCHAN_STATIC,
            SNDLEVEL_NORMAL,
            SND_NOFLAGS,
            SNDVOL_NORMAL,
            SNDPITCH_NORMAL
        );
    }
}

void BeginHardModeActivationSequence()
{
    if (g_iHardBasePercent <= 0)
    {
        g_bHardModeIncapRecoveryPending = false;
        RbsVoteLog("Hard Mode activation sequence skipped: configured percentage is now 0.");
        return;
    }

    if (g_bHardModeActive && g_iHardPercent == g_iHardBasePercent)
    {
        InitializeHardModeTankGate();
        g_bHardModeIncapRecoveryPending = false;
        RbsVoteLog(
            "Hard Mode activation sequence skipped; mode is already active at configured_percent=%d.",
            g_iHardBasePercent
        );
        return;
    }

    if (!g_bDifficultyBaselinesCaptured)
    {
        g_bHardModeIncapRecoveryPending = false;
        RbsVoteLog(
            "Hard Mode activation sequence could not start: original ConVar baselines were not captured; the selected activation source remains locked until next round."
        );
        return;
    }

    if (g_bHardModeActivationSequencePending)
    {
        RbsVoteLog("Hard Mode pre-activation audio sequence is already running; duplicate start ignored.");
        return;
    }

    StartHardModeActivationSoundSequence();
    RbsVoteLog(
        "Hard Mode activation audio sequence started: church_bell_stops_at_mega_mob_after=%.3f seconds; transition_sound=%s (%.3f seconds); Hard Mode starts immediately with mega-mob.",
        RBS_HARD_MODE_ACTIVATION_SOUND_SECONDS,
        HARD_MODE_VOLUME_TRANSITION_SOUND,
        RBS_HARD_MODE_VOLUME_TRANSITION_SOUND_SECONDS
    );
}

void CompleteHardModeActivation()
{
    bool incapRecovery = g_bHardModeIncapRecoveryPending;

    int client = GetClientOfUserId(g_iHardModeActivatorUserId);
    if (!IsValidHumanClient(client))
    {
        client = 0;
    }
    g_iHardModeActivatorUserId = 0;
    g_iHardModeCountdown = 0;

    if (g_iHardBasePercent <= 0)
    {
        StopHardModeActivationSound();
        g_bHardModeIncapRecoveryPending = false;
        RbsVoteLog("Hard Mode audio sequence ended without activation: configured percentage is now 0.");
        return;
    }

    if (g_bHardModeActive && g_iHardPercent == g_iHardBasePercent)
    {
        StopHardModeActivationSound();
        InitializeHardModeTankGate();
        g_bHardModeIncapRecoveryPending = false;
        RbsVoteLog(
            "Hard Mode audio sequence ended; mode is already active at configured_percent=%d.",
            g_iHardBasePercent
        );
        return;
    }

    if (!g_bDifficultyBaselinesCaptured)
    {
        StopHardModeActivationSound();
        g_bHardModeIncapRecoveryPending = false;
        RbsVoteLog(
            "Hard Mode activation failed after the pre-activation audio sequence: original ConVar baselines were not captured; the selected activation source remains locked until next round."
        );
        return;
    }

    bool wasAlreadyActive = g_bHardModeActive;
    int previousPercent = g_iHardPercent;

    g_iHardPercent = g_iHardBasePercent;
    bool applied = ApplyHardMode(true);

    if (!applied)
    {
        g_iHardPercent = 0;
        g_bHardModeActive = false;
        g_bHardModeIncapRecoveryPending = false;
        StopHardModeActivationSound();
        PlayHardModeDeactivationFeedback();
        StopDirectorSpawnPressure();
        PrintHardApplyFailedAll(g_iHardBasePercent);

        if (incapRecovery)
        {
            RbsVoteLog(
                "Hard Mode reactivation after the incap restart countdown failed following the audio sequence: configured_percent=%d.",
                g_iHardBasePercent
            );
        }
        else
        {
            RbsVoteLog(
                "Hard Mode activation failed after the pre-activation audio sequence: configured_percent=%d.",
                g_iHardBasePercent
            );
        }
        return;
    }

    g_bHardModeIncapRecoveryPending = false;
    g_bHardModeActivationSequencePending = false;
    EnableHardModeKillRefill();
    InitializeHardModeTankGate();

    // Do not wait for the independent bell volume-reduction timer here.
    // It will lower the church bell after its full WAV playback has elapsed.

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (IsValidHumanClient(recipient))
        {
            VoteChat(recipient, client, "%T", "Vote_HardActivated", recipient, g_iHardPercent, "%");
        }
    }

    if (incapRecovery)
    {
        RbsVoteLog(
            "Hard Mode reactivated after the incap restart countdown and 15-second church bell; mega-mob cue started concurrently: configured_percent=%d active_percent=%d factor=%.2f restart_countdown_seconds=%d.",
            g_iHardBasePercent,
            g_iHardPercent,
            1.0 + float(g_iHardPercent) / 100.0,
            RBS_INCAP_RECOVERY_SECONDS
        );
    }
    else
    {
        RbsVoteLog(
            "Hard Mode %s after the 15-second church bell; mega-mob cue started and Hard Mode applied immediately: previous_active_percent=%d configured_percent=%d active_percent=%d factor=%.2f.",
            wasAlreadyActive ? "updated" : "activated",
            previousPercent,
            g_iHardBasePercent,
            g_iHardPercent,
            1.0 + float(g_iHardPercent) / 100.0
        );
    }
}

void StartHardModeActivationSoundSequence()
{
    // Cancel any older sequence before starting the full-volume church bell.
    StopHardModeActivationSound();
    g_bHardModeActivationSequencePending = true;

    int recipients = 0;
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient) || GetClientTeam(recipient) != 2)
        {
            continue;
        }

        EmitSoundToClient(
            recipient,
            HARD_MODE_ACTIVATION_SOUND,
            SOUND_FROM_PLAYER,
            SNDCHAN_STATIC,
            SNDLEVEL_NORMAL,
            SND_NOFLAGS,
            SNDVOL_NORMAL,
            SNDPITCH_NORMAL
        );
        recipients++;
    }

    // Keep the sequence timer even with no human recipients so the server
    // cannot become stuck waiting for a sound that nobody can hear.
    g_hHardModeActivationSoundTimer = CreateTimer(
        RBS_HARD_MODE_ACTIVATION_SOUND_SECONDS,
        Timer_StartHardModeTransitionSound,
        _,
        TIMER_FLAG_NO_MAPCHANGE
    );

    if (g_hHardModeActivationSoundTimer == null)
    {
        AbortHardModeActivationSoundSequence("activation_bell_timer_creation_failed");
        return;
    }

    RbsVoteLog(
        "Hard Mode activation church bell started: recipients=%d; church bell will stop when mega-mob starts after %.3f seconds.",
        recipients,
        RBS_HARD_MODE_ACTIVATION_SOUND_SECONDS
    );
}

public Action Timer_StartHardModeTransitionSound(Handle timer, any data)
{
    if (timer != g_hHardModeActivationSoundTimer
        || !g_bHardModeActivationSequencePending)
    {
        return Plugin_Stop;
    }

    g_hHardModeActivationSoundTimer = null;

    // Stop the church bell immediately as the 15-second transition begins.
    // Do not rely on a volume-change command or a second delayed timer.
    StopHardModeChurchBellForAllClients();

    RbsVoteLog(
        "Hard Mode church bell stopped for all clients after %.3f seconds; beginning Hard Mode application. The mega-mob cue will be emitted by ApplyHardMode only after successful application.",
        RBS_HARD_MODE_ACTIVATION_SOUND_SECONDS
    );

    // Complete the application. ApplyHardMode(true) emits mega-mob only after
    // difficulty, ambient overrides and Director pressure have been applied.
    CompleteHardModeActivation();
    return Plugin_Stop;
}

void AbortHardModeActivationSoundSequence(const char[] reason)
{
    StopHardModeActivationSound();
    g_bHardModeIncapRecoveryPending = false;
    RbsVoteLog(
        "Hard Mode activation aborted before ApplyHardMode: reason=%s; required audio sequence did not finish; the selected activation source remains locked until next round.",
        reason
    );
}

void StopHardModeActivationSound()
{
    if (g_hHardModeActivationSoundTimer != null)
    {
        delete g_hHardModeActivationSoundTimer;
        g_hHardModeActivationSoundTimer = null;
    }

    g_bHardModeActivationSequencePending = false;
    StopHardModeActivationSoundForAllClients();
}

void StopHardModeChurchBellForAllClients()
{
    int stopped = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client))
        {
            continue;
        }

        StopSound(client, SNDCHAN_STATIC, HARD_MODE_ACTIVATION_SOUND);
        stopped++;
    }

    RbsVoteLog(
        "Church bell explicitly stopped for all connected clients at mega-mob transition: recipients=%d.",
        stopped
    );
}

void StopHardModeActivationSoundForAllClients()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client))
        {
            StopSound(client, SNDCHAN_STATIC, HARD_MODE_ACTIVATION_SOUND);
            StopSound(client, SNDCHAN_ITEM, HARD_MODE_VOLUME_TRANSITION_SOUND);
        }
    }
}

void PlayHardModeDeactivationFeedback()
{
    int soundRecipients = 0;

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient) || GetClientTeam(recipient) != 2)
        {
            continue;
        }

        EmitSoundToClient(
            recipient,
            HARD_MODE_DEACTIVATION_SOUND,
            SOUND_FROM_PLAYER,
            SNDCHAN_STATIC,
            SNDLEVEL_NORMAL,
            SND_NOFLAGS,
            SNDVOL_NORMAL,
            SNDPITCH_NORMAL
        );
        soundRecipients++;
    }

    RbsVoteLog(
        "Hard Mode deactivation sound sent: churchbell_end_recipients=%d.",
        soundRecipients
    );
}

void StopHardModeCountdown()
{
    if (g_hHardModeCountdownTimer != null)
    {
        delete g_hHardModeCountdownTimer;
        g_hHardModeCountdownTimer = null;
    }

    g_iHardModeCountdown = 0;
    g_iHardModeActivatorUserId = 0;
}

void DeactivateHardMode(const char[] reason)
{
    StopHardModeCountdown();
    bool wasActive = g_bHardModeActive || g_iHardPercent > 0;
    int previousPercent = g_iHardPercent;

    StopHardModeActivationSound();
    g_bHardModeActive = false;
    g_iHardPercent = 0;
    ResetHardModeIncapRecoveryState(reason);
    StopDirectorSpawnPressure();
    StopHardModeHordeWatchdog();

    if (g_bDifficultyBaselinesCaptured)
    {
        RestoreOriginalDifficultyValues();
    }

    // The countdown-triggered density boost is a round-level latch. Hard Mode can be
    // deactivated later, but the ambient density boost remains until round reset.
    if (g_bHardModeAmbientDensityBoostActive)
    {
        ApplyHardModeAmbientDensityOverrides();
    }

    g_bDirectorOverridesLogged = false;

    if (wasActive)
    {
        if (!StrEqual(reason, "plugin_end", false) && !StrEqual(reason, "map_end", false))
        {
            PlayHardModeDeactivationFeedback();
        }

        RbsVoteLog(
            "Hard Mode deactivated: reason=%s previous_active_percent=%d configured_percent=%d; original ConVar values restored.",
            reason,
            previousPercent,
            g_iHardBasePercent
        );
    }
}

void ResetHardModeRoundState()
{
    StopHardModeCountdown();
    StopHardModeHordeWatchdog();
    StopHardModeActivationSound();
    ResetHardModeAmbientDensityBoostForRound("round_or_map_reset");
    g_bSaferoomExitSignaled = false;
    g_bLeftSafeAreaOccurred = false;
    ResetHardModeTankGate();
}

bool HasHardModeAmbientDensityConVars()
{
    return g_hHardModeAmbientWanderingDensity != null
        && g_hHardModeAmbientCommonLimit != null
        && g_hHardModeAmbientAlwaysAllowWanderers != null
        && g_hHardModeAmbientNoCull != null
        && g_hHardModeAmbientDontClear != null
        && g_hHardModeAmbientFogSpawn != null
        && g_hHardModeAmbientThreatClearRadius != null
        && g_bHardModeAmbientAlwaysAllowWanderersBaselineCaptured
        && g_bHardModeAmbientNoCullBaselineCaptured
        && g_bHardModeAmbientDontClearBaselineCaptured
        && g_bHardModeAmbientFogSpawnBaselineCaptured
        && g_bHardModeAmbientThreatClearRadiusBaselineCaptured;
}

bool ApplyHardModeAmbientDensityOverrides()
{
    if (!HasHardModeAmbientDensityConVars())
    {
        return false;
    }

    g_hHardModeAmbientWanderingDensity.FloatValue = HARD_MODE_AMBIENT_WANDERING_DENSITY;
    g_hHardModeAmbientCommonLimit.IntValue = HARD_MODE_AMBIENT_COMMON_LIMIT;
    g_hHardModeAmbientAlwaysAllowWanderers.IntValue = HARD_MODE_AMBIENT_ALWAYS_ALLOW_WANDERERS;
    g_hHardModeAmbientNoCull.IntValue = HARD_MODE_AMBIENT_NO_CULL;
    g_hHardModeAmbientDontClear.IntValue = HARD_MODE_AMBIENT_DONT_CLEAR;
    g_hHardModeAmbientFogSpawn.IntValue = HARD_MODE_AMBIENT_FOG_SPAWN;
    g_hHardModeAmbientThreatClearRadius.IntValue = HARD_MODE_AMBIENT_THREAT_CLEAR_RADIUS;
    return true;
}

bool EnableHardModeAmbientDensityBoost(const char[] reason)
{
    // A validated Hard Mode countdown is the trigger. The configured Hard
    // Mode percentage must be positive; the boost then stays latched this round.
    if (!g_bHardModeActivatedThisRound || g_iHardBasePercent <= 0
        || g_bHardModeAmbientDensityBoostActive
        || g_bHardModeDensityBoostTriggeredThisRound)
    {
        return false;
    }

    if (!HasHardModeAmbientDensityConVars())
    {
        if (!g_bHardModeAmbientCvarWarningLogged)
        {
            RbsVoteLog(
                "Hard Mode ambient density boost unavailable: one or more requested ConVars or their original baselines are missing."
            );
            g_bHardModeAmbientCvarWarningLogged = true;
        }
        return false;
    }

    if (!ApplyHardModeAmbientDensityOverrides())
    {
        return false;
    }

    g_bHardModeAmbientDensityBoostActive = true;
    g_bHardModeDensityBoostTriggeredThisRound = true;
    RbsVoteLog(
        "Hard Mode ambient density boost activated at countdown start: reason=%s configured_percent=%d; z_wandering_density=%.2f z_common_limit=%d director_always_allow_wanderers=%d z_no_cull=%d z_dont_clear=%d z_fog_spawn=%d director_threat_clear_radius=%d. Density boost remains active until round reset.",
        reason,
        g_iHardBasePercent,
        g_hHardModeAmbientWanderingDensity.FloatValue,
        g_hHardModeAmbientCommonLimit.IntValue,
        g_hHardModeAmbientAlwaysAllowWanderers.IntValue,
        g_hHardModeAmbientNoCull.IntValue,
        g_hHardModeAmbientDontClear.IntValue,
        g_hHardModeAmbientFogSpawn.IntValue,
        g_hHardModeAmbientThreatClearRadius.IntValue
    );
    return true;
}

void ResetHardModeAmbientDensityBoostForRound(const char[] reason)
{
    bool wasActive = g_bHardModeAmbientDensityBoostActive;

    if (wasActive)
    {
        // Restore the percentage-scaled ConVars to the current Hard Mode
        // percentage if it is still active; otherwise restore server baselines.
        if (g_bHardModeActive && g_iHardPercent > 0)
        {
            if (!ApplyDifficultyPercent())
            {
                RestoreOriginalDifficultyValues();
            }
        }
        else
        {
            RestoreOriginalDifficultyValues();
        }

        // Restore the remaining non-percentage ambient controls to their
        // server-configured values captured after configs executed.
        if (g_hHardModeAmbientAlwaysAllowWanderers != null && g_bHardModeAmbientAlwaysAllowWanderersBaselineCaptured)
        {
            g_hHardModeAmbientAlwaysAllowWanderers.SetString(g_sHardModeAmbientAlwaysAllowWanderersOriginal);
        }
        if (g_hHardModeAmbientNoCull != null && g_bHardModeAmbientNoCullBaselineCaptured)
        {
            g_hHardModeAmbientNoCull.SetString(g_sHardModeAmbientNoCullOriginal);
        }
        if (g_hHardModeAmbientDontClear != null && g_bHardModeAmbientDontClearBaselineCaptured)
        {
            g_hHardModeAmbientDontClear.SetString(g_sHardModeAmbientDontClearOriginal);
        }
        if (g_hHardModeAmbientFogSpawn != null && g_bHardModeAmbientFogSpawnBaselineCaptured)
        {
            g_hHardModeAmbientFogSpawn.SetString(g_sHardModeAmbientFogSpawnOriginal);
        }
        if (g_hHardModeAmbientThreatClearRadius != null && g_bHardModeAmbientThreatClearRadiusBaselineCaptured)
        {
            g_hHardModeAmbientThreatClearRadius.SetString(g_sHardModeAmbientThreatClearRadiusOriginal);
        }
    }

    g_bHardModeAmbientDensityBoostActive = false;
    g_bHardModeDensityBoostTriggeredThisRound = false;

    if (wasActive)
    {
        RbsVoteLog(
            "Hard Mode ambient density boost reset: reason=%s restored_active_percent=%d; director_always_allow_wanderers=%s z_no_cull=%s z_dont_clear=%s z_fog_spawn=%s director_threat_clear_radius=%s.",
            reason,
            g_bHardModeActive ? g_iHardPercent : 0,
            g_bHardModeAmbientAlwaysAllowWanderersBaselineCaptured ? g_sHardModeAmbientAlwaysAllowWanderersOriginal : "unavailable",
            g_bHardModeAmbientNoCullBaselineCaptured ? g_sHardModeAmbientNoCullOriginal : "unavailable",
            g_bHardModeAmbientDontClearBaselineCaptured ? g_sHardModeAmbientDontClearOriginal : "unavailable",
            g_bHardModeAmbientFogSpawnBaselineCaptured ? g_sHardModeAmbientFogSpawnOriginal : "unavailable",
            g_bHardModeAmbientThreatClearRadiusBaselineCaptured ? g_sHardModeAmbientThreatClearRadiusOriginal : "unavailable"
        );
    }
}

bool IsHardModeTankGateUnsupportedMap()
{
    // Left4DHooks detects the campaign finale. Pass true so custom campaigns
    // with more than one finale map are also excluded.
    if (GetFeatureStatus(FeatureType_Native, "L4D_IsMissionFinalMap") == FeatureStatus_Available
        && L4D_IsMissionFinalMap(true))
    {
        return true;
    }

    // Match Lockdown System's entity-based finale detection as a fallback.
    int finaleTrigger = -1;
    while ((finaleTrigger = FindEntityByClassname(finaleTrigger, "trigger_finale")) != -1)
    {
        if (IsValidEntity(finaleTrigger) && IsValidEdict(finaleTrigger))
        {
            return true;
        }
    }

    // Match Lockdown System's known maps where checkpoint-door handling is unsafe.
    char mapName[64];
    GetCurrentMap(mapName, sizeof(mapName));

    if (StrEqual(mapName, "c10m3_ranchhouse", false)
        || StrEqual(mapName, "l4d_reverse_hos03_sewers", false)
        || StrEqual(mapName, "l4d2_stadium4_city2", false)
        || StrEqual(mapName, "l4d_fairview10_church", false)
        || StrEqual(mapName, "l4d2_wanli01", false))
    {
        return true;
    }

    return false;
}

void InitializeHardModeTankGate()
{
    if (IsHardModeTankGateUnsupportedMap())
    {
        // Match Lockdown System: never lock checkpoint doors on finales or maps with known saferoom-door bugs.
        ResetHardModeTankGate();

        char mapName[64];
        GetCurrentMap(mapName, sizeof(mapName));
        RbsVoteLog(
            "Hard Mode Tank Gate skipped: finale or known saferoom-bug map; map=%s. Hard Mode remains active.",
            mapName
        );
        return;
    }

    if (g_bHardModeTankGateLocked || g_bHardModeTankGateTriggered || g_bHardModeTankGateUnlocked)
    {
        return;
    }

    int door = -1;
    if (GetFeatureStatus(FeatureType_Native, "L4D_GetCheckpointLast") == FeatureStatus_Available)
    {
        // Left4DHooks resolves the checkpoint door with the greatest map-flow
        // distance, i.e. the saferoom at the opposite end of the map.
        door = L4D_GetCheckpointLast();
    }

    if (door <= MaxClients || !IsValidEntity(door) || !IsValidEdict(door))
    {
        // Fallback for older Left4DHooks builds: the end-of-map checkpoint
        // door is normally named checkpoint_exit.
        int entity = -1;
        while ((entity = FindEntityByClassname(entity, "prop_door_rotating_checkpoint")) != -1)
        {
            if (!IsValidEntity(entity) || !IsValidEdict(entity) || !HasEntProp(entity, Prop_Data, "m_iName"))
            {
                continue;
            }

            char targetName[64];
            GetEntPropString(entity, Prop_Data, "m_iName", targetName, sizeof(targetName));
            if (StrEqual(targetName, "checkpoint_exit", false))
            {
                door = entity;
                break;
            }
        }
    }

    if (door <= MaxClients || !IsValidEntity(door) || !IsValidEdict(door))
    {
        RbsVoteLog(
            "Hard Mode Tank Gate could not initialize: last checkpoint door was not found; no saferoom door was locked."
        );
        return;
    }

    // Match the Lockdown System's checkpoint-door locking sequence.
    AcceptEntityInput(door, "Close");
    AcceptEntityInput(door, "Lock");
    AcceptEntityInput(door, "ForceClosed");
    if (HasEntProp(door, Prop_Data, "m_hasUnlockSequence"))
    {
        SetEntProp(door, Prop_Data, "m_hasUnlockSequence", 1);
    }

    g_iHardModeTankGateDoorRef = EntIndexToEntRef(door);
    g_bHardModeTankGateLocked = true;
    g_bHardModeTankGateTriggered = false;
    g_bHardModeTankGateAwaitingTankSpawn = false;
    g_bHardModeTankGateUnlocked = false;
    g_iHardModeTankGateTankUserId = 0;

    RbsVoteLog(
        "Hard Mode Tank Gate initialized: last_checkpoint_door=%d entref=%d; door locked until its gate Tank is killed.",
        door,
        g_iHardModeTankGateDoorRef
    );
}

public Action Event_PlayerUse(Event event, const char[] name, bool dontBroadcast)
{
    // Keep listening after the Tank Gate has triggered or unlocked so every
    // later attempt to use this door can recover a missed Tank-killed event
    // or retry an engine door-open operation that did not take effect.
    if (!g_bHardModeTankGateLocked
        && !g_bHardModeTankGateTriggered
        && !g_bHardModeTankGateUnlocked)
    {
        return Plugin_Continue;
    }

    if (IsHardModeTankGateUnsupportedMap())
    {
        ResetHardModeTankGate();
        return Plugin_Continue;
    }

    int door = EntRefToEntIndex(g_iHardModeTankGateDoorRef);
    if (door == INVALID_ENT_REFERENCE || !IsValidEntity(door) || !IsValidEdict(door))
    {
        RbsVoteLog("Hard Mode Tank Gate use ignored: stored checkpoint door reference is no longer valid.");
        ResetHardModeTankGate();
        return Plugin_Continue;
    }

    if (event.GetInt("targetid") != door)
    {
        return Plugin_Continue;
    }

    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client <= 0 || !IsClientInGame(client) || GetClientTeam(client) != 2 || !IsPlayerAlive(client))
    {
        return Plugin_Continue;
    }

    // Once the Tank Gate is unlocked, every door interaction retries the
    // unlock/open inputs. Do not ForceClosed here, which could make an
    // already-open door visibly close before reopening.
    if (g_bHardModeTankGateUnlocked)
    {
        RetryOpenHardModeTankGateDoor();
        return Plugin_Continue;
    }

    // A Tank is spawned only on the first interaction. Later interactions
    // check that same Tank instead of spawning another one.
    if (g_bHardModeTankGateTriggered)
    {
        if (!g_bHardModeTankGateAwaitingTankSpawn && IsHardModeTankGateTankDead())
        {
            CompleteHardModeTankGate();
        }

        return Plugin_Continue;
    }

    TriggerHardModeTankGate(client);
    return Plugin_Continue;
}

bool IsHardModeTankGateTankDead()
{
    if (g_bHardModeTankGateAwaitingTankSpawn || g_iHardModeTankGateTankUserId <= 0)
    {
        return false;
    }

    int tankClient = GetClientOfUserId(g_iHardModeTankGateTankUserId);

    // If the tracked Tank client no longer exists, there is no remaining
    // gate Tank to keep the checkpoint door locked against.
    if (tankClient <= 0 || !IsClientInGame(tankClient))
    {
        return true;
    }

    return !IsPlayerAlive(tankClient);
}

void RetryOpenHardModeTankGateDoor()
{
    int door = EntRefToEntIndex(g_iHardModeTankGateDoorRef);
    if (door == INVALID_ENT_REFERENCE || !IsValidEntity(door) || !IsValidEdict(door))
    {
        return;
    }

    if (HasEntProp(door, Prop_Data, "m_hasUnlockSequence"))
    {
        SetEntProp(door, Prop_Data, "m_hasUnlockSequence", 0);
    }

    AcceptEntityInput(door, "Unlock");
    AcceptEntityInput(door, "Open");
}

void TriggerHardModeTankGate(int client)
{
    if (g_bHardModeTankGateTriggered || g_bHardModeTankGateUnlocked)
    {
        return;
    }

    g_bHardModeTankGateTriggered = true;
    g_bHardModeTankGateAwaitingTankSpawn = true;
    g_iHardModeTankGateTankUserId = 0;

    int commandFlags = GetCommandFlags(HARD_MODE_TANK_SPAWN_COMMAND);
    SetCommandFlags(HARD_MODE_TANK_SPAWN_COMMAND, commandFlags & ~FCVAR_CHEAT);
    FakeClientCommand(client, "%s tank auto", HARD_MODE_TANK_SPAWN_COMMAND);
    SetCommandFlags(HARD_MODE_TANK_SPAWN_COMMAND, commandFlags);

    // One-shot feedback: never loop klaxon1 while the Tank is alive.
    ShowHardModeTankGateWarning();

    RbsVoteLog(
        "Hard Mode Tank Gate triggered: client=%L door_entref=%d; sent one klaxon and chat+hint warning; requested one z_spawn_old tank auto; gate remains locked until that Tank dies.",
        client,
        g_iHardModeTankGateDoorRef
    );
}

public void Event_TankSpawn(Event event, const char[] name, bool dontBroadcast)
{
    if (!g_bHardModeTankGateTriggered || !g_bHardModeTankGateAwaitingTankSpawn)
    {
        return;
    }

    int userid = event.GetInt("userid");
    if (userid <= 0)
    {
        return;
    }

    g_iHardModeTankGateTankUserId = userid;
    g_bHardModeTankGateAwaitingTankSpawn = false;

    // Refill reserve ammo on the next frame, after the Tank spawn event
    // has completed. This preserves every survivor's loaded magazine.
    RequestFrame(Frame_RefillHardModeTankGateReserveAmmo);

    RbsVoteLog(
        "Hard Mode Tank Gate Tank spawned: userid=%d tank_entity=%d; waiting for this Tank's tank_killed event.",
        userid,
        event.GetInt("tankid")
    );
}


void Frame_RefillHardModeTankGateReserveAmmo(any data)
{
    int livingSurvivors = 0;
    int refilledWeapons = 0;
    int skippedWeapons = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client)
            || GetClientTeam(client) != 2
            || !IsPlayerAlive(client))
        {
            continue;
        }

        livingSurvivors++;

        int primary = GetPlayerWeaponSlot(client, 0);
        if (primary <= MaxClients || !IsValidEntity(primary) || !IsValidEdict(primary))
        {
            continue;
        }

        if (RefillHardModeTankGatePrimaryReserve(client, primary))
        {
            refilledWeapons++;
        }
        else
        {
            skippedWeapons++;
        }
    }

    RbsVoteLog(
        "Hard Mode Tank Gate ammo refill completed: living_survivors=%d primary_reserves_refilled=%d primary_weapons_skipped=%d; loaded clips, secondary ammo and ammo-upgrade state unchanged.",
        livingSurvivors,
        refilledWeapons,
        skippedWeapons
    );
}

bool RefillHardModeTankGatePrimaryReserve(int client, int weapon)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || GetClientTeam(client) != 2
        || !IsPlayerAlive(client)
        || weapon <= MaxClients
        || !IsValidEntity(weapon)
        || !IsValidEdict(weapon)
        || GetPlayerWeaponSlot(client, 0) != weapon)
    {
        return false;
    }

    char classname[64];
    if (!GetEdictClassname(weapon, classname, sizeof(classname)))
    {
        return false;
    }

    // These two weapons use Left4DHooks reserve-ammo handling rather than
    // the ordinary m_iAmmo array.
    if (StrEqual(classname, "weapon_rifle_m60", false))
    {
        if (GetFeatureStatus(FeatureType_Native, "L4D_SetReserveAmmo") != FeatureStatus_Available)
        {
            return false;
        }

        L4D_SetReserveAmmo(
            client,
            weapon,
            GetHardModeTankGateM60ClipSize() * HARD_MODE_TANK_GATE_M60_RESERVE_RELOADS
        );
        return true;
    }

    if (StrEqual(classname, "weapon_grenade_launcher", false))
    {
        if (GetFeatureStatus(FeatureType_Native, "L4D_SetReserveAmmo") != FeatureStatus_Available)
        {
            return false;
        }

        ConVar ammoLimit = FindConVar("ammo_grenadelauncher_max");
        int reserve = ammoLimit != null ? ammoLimit.IntValue : HARD_MODE_TANK_GATE_GL_DEFAULT_RESERVE;
        if (reserve < 0)
        {
            reserve = HARD_MODE_TANK_GATE_GL_DEFAULT_RESERVE;
        }

        L4D_SetReserveAmmo(client, weapon, reserve);
        return true;
    }

    if (!HasEntProp(weapon, Prop_Send, "m_iPrimaryAmmoType")
        || !HasEntProp(client, Prop_Send, "m_iAmmo"))
    {
        return false;
    }

    int ammoType = GetEntProp(weapon, Prop_Send, "m_iPrimaryAmmoType");
    if (ammoType < 0)
    {
        return false;
    }

    int reserveAmmo = GetHardModeTankGateFullPrimaryReserveAmmo(classname);
    if (reserveAmmo < 0)
    {
        return false;
    }

    // Only the reserve array is changed. m_iClip1 is deliberately untouched.
    SetEntProp(client, Prop_Send, "m_iAmmo", reserveAmmo, 4, ammoType);
    return true;
}

int GetHardModeTankGateFullPrimaryReserveAmmo(const char[] classname)
{
    char convarName[64];
    int fallback;

    if (StrEqual(classname, "weapon_smg", false)
        || StrEqual(classname, "weapon_smg_silenced", false)
        || StrEqual(classname, "weapon_smg_mp5", false))
    {
        strcopy(convarName, sizeof(convarName), "ammo_smg_max");
        fallback = 650;
    }
    else if (StrEqual(classname, "weapon_rifle", false)
        || StrEqual(classname, "weapon_rifle_ak47", false)
        || StrEqual(classname, "weapon_rifle_desert", false)
        || StrEqual(classname, "weapon_rifle_sg552", false))
    {
        strcopy(convarName, sizeof(convarName), "ammo_assaultrifle_max");
        fallback = 360;
    }
    else if (StrEqual(classname, "weapon_pumpshotgun", false)
        || StrEqual(classname, "weapon_shotgun_chrome", false))
    {
        strcopy(convarName, sizeof(convarName), "ammo_shotgun_max");
        fallback = 56;
    }
    else if (StrEqual(classname, "weapon_autoshotgun", false)
        || StrEqual(classname, "weapon_shotgun_spas", false))
    {
        strcopy(convarName, sizeof(convarName), "ammo_autoshotgun_max");
        fallback = 90;
    }
    else if (StrEqual(classname, "weapon_hunting_rifle", false))
    {
        strcopy(convarName, sizeof(convarName), "ammo_huntingrifle_max");
        fallback = 150;
    }
    else if (StrEqual(classname, "weapon_sniper_military", false)
        || StrEqual(classname, "weapon_sniper_scout", false)
        || StrEqual(classname, "weapon_sniper_awp", false))
    {
        strcopy(convarName, sizeof(convarName), "ammo_sniperrifle_max");
        fallback = 180;
    }
    else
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

int GetHardModeTankGateM60ClipSize()
{
    if (GetFeatureStatus(FeatureType_Native, "L4D2_IsValidWeapon") == FeatureStatus_Available
        && GetFeatureStatus(FeatureType_Native, "L4D2_GetIntWeaponAttribute") == FeatureStatus_Available
        && L4D2_IsValidWeapon("weapon_rifle_m60"))
    {
        int clipSize = L4D2_GetIntWeaponAttribute("weapon_rifle_m60", L4D2IWA_ClipSize);
        if (clipSize > 0)
        {
            return clipSize;
        }
    }

    return HARD_MODE_TANK_GATE_M60_DEFAULT_CLIP;
}

public void Event_TankKilled(Event event, const char[] name, bool dontBroadcast)
{
    if (!g_bHardModeTankGateTriggered || g_bHardModeTankGateUnlocked)
    {
        return;
    }

    int userid = event.GetInt("userid");
    if (g_iHardModeTankGateTankUserId <= 0 || userid != g_iHardModeTankGateTankUserId)
    {
        return;
    }

    CompleteHardModeTankGate();
}

void ShowHardModeTankGateWarning()
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient))
        {
            continue;
        }

        VoteChat(recipient, 0, "%T", "Vote_HardModeTankGate", recipient);
        PrintHintText(recipient, "%T", "Vote_HardModeTankGate", recipient);
        EmitSoundToClient(
            recipient,
            HARD_MODE_COUNTDOWN_SOUND,
            SOUND_FROM_PLAYER,
            SNDCHAN_STATIC,
            SNDLEVEL_RAIDSIREN,
            SND_NOFLAGS,
            SNDVOL_NORMAL,
            SNDPITCH_LOW
        );
    }
}

void CompleteHardModeTankGate()
{
    g_bHardModeTankGateUnlocked = true;
    g_bHardModeTankGateLocked = false;
    g_bHardModeTankGateAwaitingTankSpawn = false;

    int tankUserid = g_iHardModeTankGateTankUserId;

    // Keep the Tank userid until round reset. Door-use recovery can then
    // independently confirm the Tank is dead if tank_killed was missed.
    UnlockHardModeTankGateDoor();

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (IsValidHumanClient(recipient))
        {
            VoteChat(recipient, 0, "%T", "Vote_HardModeTankGateOpened", recipient);
            PrintHintText(recipient, "%T", "Vote_HardModeTankGateOpened", recipient);
        }
    }

    RbsVoteLog(
        "Hard Mode Tank Gate completed: tracked_tank_userid=%d killed; last saferoom door unlocked and opened.",
        tankUserid
    );
}

void UnlockHardModeTankGateDoor()
{
    // First unlock after Tank death: preserve the original full reset/open sequence.
    int door = EntRefToEntIndex(g_iHardModeTankGateDoorRef);
    if (door == INVALID_ENT_REFERENCE || !IsValidEntity(door) || !IsValidEdict(door))
    {
        return;
    }

    // Match the Lockdown System's checkpoint-door unlock sequence.
    if (HasEntProp(door, Prop_Data, "m_hasUnlockSequence"))
    {
        SetEntProp(door, Prop_Data, "m_hasUnlockSequence", 0);
    }
    AcceptEntityInput(door, "Unlock");
    AcceptEntityInput(door, "ForceClosed");
    AcceptEntityInput(door, "Open");
}

void ResetHardModeTankGate()
{
    // If the plugin is unloaded, the round restarts, or the map ends before
    // the Tank dies, do not leave the checkpoint door permanently locked.
    UnlockHardModeTankGateDoor();

    g_iHardModeTankGateDoorRef = INVALID_ENT_REFERENCE;
    g_iHardModeTankGateTankUserId = 0;
    g_bHardModeTankGateLocked = false;
    g_bHardModeTankGateTriggered = false;
    g_bHardModeTankGateAwaitingTankSpawn = false;
    g_bHardModeTankGateUnlocked = false;
}


void PrintHardApplyFailedAll(int percent)
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsValidHumanClient(recipient))
            continue;

        VoteChat(recipient, 0, "%T", "Vote_HardApplyFailed", recipient, percent, "%");
    }
}


bool IsValidHumanClient(int client)
{
    return client >= 1 && client <= MaxClients && IsClientInGame(client) && !IsFakeClient(client);
}

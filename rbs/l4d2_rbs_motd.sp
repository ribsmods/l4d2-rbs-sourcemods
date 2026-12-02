#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS MOTD - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. Use l4d2_rbs_pdata as the authoritative source for player membership.
 * 6. Write plugin activity to logs/l4d2_rbs_motd.log.
 * 7. Use native SourceMod phrase files for all player-facing text (12 RBS languages).
 * 8. Use %T with the actual recipient; do not maintain language-selection arrays.
 * 9. Keep the L4D chat color formatting established by l4d2_rbs_announce.
 * 10. This plugin owns MOTD display, group invitations, automatic MOTD situations and the saferoom-exit membership roster and hint.
 * 11. Do not register sm_groupcheck here; l4d2_rbs_pdata owns manual group validation.
 * 12. MOTD situations only use RBSPData_IsMember; the saferoom roster may also read pdata rank and points.
 * 13. Do not connect to databases or SteamWorks; all shared player data belongs to l4d2_rbs_pdata.
 * 14. Do not expose natives or register a shared library; consume RBS_TAB_ShowPanel as an optional native.
 * 15. Send localized chat through MultiColors C_SayText2 with USERMSG_BLOCKHOOKS.
 * 16. Show the private post-MOTD hint for up to 120 seconds only for unconfirmed members; !motdtest may force it.
 * 17. Show one private saferoom-exit hint to unconfirmed members; do not send recurring group reminders.
 * 18. Keep MOTD_GroupJoinHint to exactly two lines, max 70 Unicode characters per line in all 12 locales.
 * 19. Line 1 invites players to join and enjoy perks; line 2 explains how to open H and join the Steam Group.
 */

// Version 1.45 - Replace the custom FastDL laugh MP3 with the native L4D2 female infected rage sound.
// Version 1.44 - Simplify group chat invitations, add a private saferoom-exit hint, and validate the 70-character line limit.
// Version 1.43 - Remove TAB chat tips and open the RBS TAB panel after the saferoom roster.
// Version 1.41 - Simplify the post-MOTD hint to the first action only; all 12 locales use two lines of max 70 characters.
// Version 1.34 - Remove all recurring group reminders; extend the one-time post-MOTD hint to 120 seconds.
// Version 1.28 - Let !motdtest force the post-close hint for testing, even when PData confirms membership.
// Version 1.27 - Explicitly convert translated \n escapes to real line breaks before displaying hint text.
// Version 1.26 - Keep the private post-MOTD membership hint visible for 60 seconds using PrintHintText refreshes.
// Version 1.25 - Show member TAB tips only after the automatic saferoom roster, once per round.
// Version 1.24 - Merge TAB tip phrases into the canonical MOTD translation file.
// Version 1.23 - Own the two localized TAB hold tips (members only; independent 300-second cooldown).
// Version 1.22 - Match RBS TAB chat prefix and roster colors while preserving hook-bypassing chat.
// Version 1.21 - Native 12-language localization, hook-bypassing chat, and a private post-MOTD membership hint.
// Version 1.20 - Move the saferoom-exit roster back into MOTD without opening the MOTD there, and trigger MOTD for the survivor who first startles the Witch.

#include <sourcemod>
#include <sdktools>
#include <left4dhooks>
#include <multicolors>
#include <l4d2_rbs_pdata>
#include <l4d2_rbs_tab>

#define PLUGIN_VERSION "1.45"
#define CHAT_PREFIX "\x05[RBS MOTD]\x01"

#define MOTD_INPUT_GRACE 1.0
#define MOTD_CLOSE_HINT_DELAY 0.25
#define MOTD_CLOSE_HINT_DURATION 120.0
#define MOTD_CLOSE_HINT_REFRESH 3.0
#define AFK_MOTD_RETRY_INTERVAL 0.10
#define AFK_MOTD_RETRY_WINDOW 5.0
#define BOOMER_MOTD_DEDUPE_WINDOW 2.0

#define MAX_LOG_MESSAGE 1024
#define MAX_ROSTER_MESSAGE 192
#define PLAYER_LIST_SEPARATOR_LENGTH 78

#define RBS_MOTD_LOG_FILE "logs/l4d2_rbs_motd.log"
#define MOTD_LAUGH_SOUND "npc/infected/action/rage/female/rage_50.wav"


public Plugin myinfo =
{
    name = "l4d2_rbs_motd",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

char g_sRbsMotdLogPath[PLATFORM_MAX_PATH];

Handle g_hPostMotdHintTimer[MAXPLAYERS + 1];
bool g_bAwaitingMotdClose[MAXPLAYERS + 1];
bool g_bMotdInputWasActive[MAXPLAYERS + 1];
bool g_bForcePostMotdHintForTest[MAXPLAYERS + 1];
float g_fMotdInputAfter[MAXPLAYERS + 1];
float g_fPostMotdHintUntil[MAXPLAYERS + 1];
float g_fNextBoomerMotdAllowed[MAXPLAYERS + 1];

bool g_bSaferoomExitSignaled = false;
bool g_bLeftSafeAreaOccurred = false;

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
    MarkNativeAsOptional("RBS_TAB_ShowPanel");
    return APLRes_Success;
}


public void OnPluginStart()
{
    EngineVersion game = GetEngineVersion();
    if (game != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    LoadTranslations("l4d2_rbs_motd.phrases");
    PrecacheSound(MOTD_LAUGH_SOUND, true);

    BuildPath(Path_SM, g_sRbsMotdLogPath, sizeof(g_sRbsMotdLogPath), RBS_MOTD_LOG_FILE);

    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("player_left_start_area", Event_PlayerLeftStartArea, EventHookMode_PostNoCopy);
    HookEvent("door_open", Event_DoorOpen, EventHookMode_Post);

    HookEvent("player_bot_replace", Event_PlayerBotReplace, EventHookMode_Post);
    HookEvent("witch_harasser_set", Event_WitchHarasserSet, EventHookMode_Post);
    HookEvent("lunge_pounce", Event_SpecialVictim, EventHookMode_Post);
    HookEvent("tongue_grab", Event_SpecialVictim, EventHookMode_Post);
    HookEvent("jockey_ride", Event_SpecialVictim, EventHookMode_Post);
    HookEvent("charger_carry_start", Event_SpecialVictim, EventHookMode_Post);

    RegConsoleCmd("sm_motdtest", Command_MotdTest, "Test the RBS MOTD and infected laugh for yourself.");

    // Not all L4D2 clients/panels send this close command. Retain the
    // native MOTD and also observe fresh gameplay input after opening it.
    if (!AddCommandListener(Command_MotdClosed, "closed_htmlpage"))
    {
        RbsMotdLog("MOTD_CLOSE", "Close command listener unavailable; using gameplay input fallback.");
    }

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientState(client);
    }

    ResetSaferoomRoundState();
    RbsMotdLog("PLUGIN", "l4d2_rbs_motd version %s loaded.", PLUGIN_VERSION);
}

public void OnConfigsExecuted()
{
}

public void OnPluginEnd()
{
    RbsMotdLog("PLUGIN", "l4d2_rbs_motd version %s unloaded.", PLUGIN_VERSION);

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientState(client);
    }

}

public void OnMapStart()
{
    ResetSaferoomRoundState();

    for (int client = 1; client <= MaxClients; client++)
    {
        g_fNextBoomerMotdAllowed[client] = 0.0;
    }

    // This sound is already included with Left 4 Dead 2; precache it directly.
    // No FastDL download entry is required.
    PrecacheSound(MOTD_LAUGH_SOUND, true);
    RbsMotdLog(
        "SOUND",
        "Precaching native L4D2 sound \"%s\".",
        MOTD_LAUGH_SOUND
    );
}

public void OnMapEnd()
{
    ResetSaferoomRoundState();

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetClientState(client);
    }
}

public Action Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    ResetSaferoomRoundState();
    RbsMotdLog("SAFEROOM", "Saferoom roster trigger state reset.");
    return Plugin_Continue;
}

public Action Event_PlayerLeftStartArea(Event event, const char[] name, bool dontBroadcast)
{
    g_bSaferoomExitSignaled = true;
    RbsMotdLog(
        "SAFEROOM",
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
    RbsMotdLog(
        "SAFEROOM",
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
    CheckMotdCloseInput(client, buttons, vel);

    if (g_bLeftSafeAreaOccurred || !g_bSaferoomExitSignaled)
    {
        return Plugin_Continue;
    }

    if (!IsClientActiveSurvivor(client) || !DidClientStartMoving(buttons, vel))
    {
        return Plugin_Continue;
    }

    if (IsClientInsideSafeArea(client))
    {
        return Plugin_Continue;
    }

    g_bLeftSafeAreaOccurred = true;
    RbsMotdLogClient(
        client,
        "SAFEROOM",
        "First active survivor movement outside the checkpoint detected; broadcasting membership roster without opening MOTD."
    );
    BroadcastSaferoomMembershipRoster();
    return Plugin_Continue;
}

public void OnClientPutInServer(int client)
{
    ResetClientState(client);
}


public void OnClientDisconnect(int client)
{
    ResetClientState(client);
}


void ResetClientState(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    StopMotdCloseTracking(client);
    g_fNextBoomerMotdAllowed[client] = 0.0;
}


void ResetSaferoomRoundState()
{
    g_bSaferoomExitSignaled = false;
    g_bLeftSafeAreaOccurred = false;
}

bool IsHumanClient(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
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

    char separator[MAX_ROSTER_MESSAGE];
    BuildDashSeparator(
        PLAYER_LIST_SEPARATOR_LENGTH,
        separator,
        sizeof(separator)
    );

    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsHumanClient(recipient))
        {
            continue;
        }

        if (memberCount > 0)
        {
            MotdChat(recipient, 0, "%s %T", CHAT_PREFIX, "MOTD_Thanks", recipient);
        }

        MotdChat(recipient, 0, "\x05%s\x01", separator);

        int firstNonMember = 0;
        int listedNonMembers = 0;
        char nonMemberLine[(MAXPLAYERS + 1) * (MAX_NAME_LENGTH + 4) + 128];

        FormatEx(
            nonMemberLine,
            sizeof(nonMemberLine),
            "\x01%T ",
            "MOTD_NonMembers", recipient
        );

        for (int index = 0; index < playerCount; index++)
        {
            int player = players[index];

            if (members[index])
            {
                int points = RBSPData_GetPoints(player);

                char memberName[MAX_NAME_LENGTH];
                GetSafeRosterName(player, memberName, sizeof(memberName));
                char pointsText[128];
                FormatEx(pointsText, sizeof(pointsText), "%T", "MOTD_RosterPoints", recipient, points);

                if (ranks[index] != RBS_PDATA_RANK_UNAVAILABLE)
                {
                    MotdChat(recipient, player, "\x04#%d\x01 \x03%s\x01 \x05%s\x01",
                        ranks[index], memberName, pointsText);
                }
                else
                {
                    MotdChat(recipient, player, "\x03%s\x01 \x05%s\x01", memberName, pointsText);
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
                "%s\x03%s\x01",
                listedNonMembers > 0 ? " " : "",
                safeName
            );

            StrCat(nonMemberLine, sizeof(nonMemberLine), namePart);
            listedNonMembers++;
        }

        if (firstNonMember > 0)
        {
            MotdChat(recipient, firstNonMember, "%s", nonMemberLine);
        }

        MotdChat(recipient, 0, "\x05%s\x01", separator);

        if (nonMemberCount > 0 && !RBSPData_IsMember(recipient))
        {
            MotdChat(recipient, 0, "%s %T", CHAT_PREFIX, "MOTD_JoinBenefits", recipient);
        }

    }

    RbsMotdLog(
        "SAFEROOM_ROSTER",
        "Broadcast membership roster: players=%d members=%d non_members=%d.",
        playerCount,
        memberCount,
        nonMemberCount
    );

    // Send member TAB instructions separately from the roster composition.
    // This still runs when nonMemberCount is zero (all players are members).
    OpenTabPanelForPlayers();

    // Give each unconfirmed human a private two-line group invitation once
    // when the first active Survivor leaves the starting saferoom.
    ShowSaferoomExitHintsForNonMembers();
}

void ShowSaferoomExitHintsForNonMembers()
{
    int recipients = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientReadyForMotd(client) || RBSPData_IsMember(client))
        {
            continue;
        }

        PrintLocalizedHint(client, "MOTD_GroupJoinHint");
        recipients++;
    }

    RbsMotdLog(
        "SAFEROOM_HINT",
        "Displayed the private two-line Steam Group hint to %d unconfirmed human players.",
        recipients
    );
}

void OpenTabPanelForPlayers()
{
    if (GetFeatureStatus(FeatureType_Native, "RBS_TAB_ShowPanel") != FeatureStatus_Available)
    {
        RbsMotdLog(
            "TAB_PANEL",
            "RBS_TAB_ShowPanel is unavailable; ensure l4d2_rbs_tab v1.69 or newer is loaded."
        );
        return;
    }

    int recipients = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsHumanClient(client))
        {
            continue;
        }

        RBS_TAB_ShowPanel(client);
        recipients++;

        RbsMotdLogClient(
            client,
            "TAB_PANEL",
            "Opened the RBS TAB panel after the saferoom membership roster."
        );
    }

    RbsMotdLog(
        "TAB_PANEL",
        "Opened the RBS TAB panel for %d human players; membership is checked by TAB when an option is selected.",
        recipients
    );
}


public Action Event_PlayerBotReplace(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("player"));
    if (!IsClientReadyForMotd(client))
    {
        return Plugin_Continue;
    }

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteFloat(GetGameTime() + AFK_MOTD_RETRY_WINDOW);

    CreateTimer(
        AFK_MOTD_RETRY_INTERVAL,
        Timer_OpenMotdAfterAfk,
        pack,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE
    );

    RbsMotdLogClient(client, "MOTD_TRIGGER", "Verifying AFK transition after player_bot_replace.");
    return Plugin_Continue;
}

public Action Timer_OpenMotdAfterAfk(Handle timer, any data)
{
    DataPack pack = view_as<DataPack>(data);
    pack.Reset();

    int userid = pack.ReadCell();
    float checkUntil = pack.ReadFloat();
    int client = GetClientOfUserId(userid);

    if (!IsClientReadyForMotd(client))
    {
        return Plugin_Stop;
    }

    if (IsClientIdle(client))
    {
        HandleMotdSituation(client, "player_afk");
        return Plugin_Stop;
    }

    if (GetGameTime() >= checkUntil)
    {
        return Plugin_Stop;
    }

    return Plugin_Continue;
}

public Action Event_WitchHarasserSet(Event event, const char[] name, bool dontBroadcast)
{
    if (!event.GetBool("first"))
    {
        return Plugin_Continue;
    }

    int client = GetClientOfUserId(event.GetInt("userid"));

    if (!IsClientReadyForMotd(client) || GetClientTeam(client) != 2)
    {
        return Plugin_Continue;
    }

    RbsMotdLogClient(
        client,
        "MOTD_TRIGGER",
        "First survivor to startle the Witch."
    );

    HandleMotdSituation(client, "witch_startled");
    return Plugin_Continue;
}

public Action Event_SpecialVictim(Event event, const char[] name, bool dontBroadcast)
{
    int victim = GetClientOfUserId(event.GetInt("victim"));
    HandleMotdSituation(victim, name);
    return Plugin_Continue;
}

public void L4D_OnVomitedUpon_Post(int victim, int attacker, bool boomerExplosion)
{
    // Only direct Boomer vomit should trigger the MOTD. Ignore bile applied
    // by a nearby Boomer explosion.
    if (boomerExplosion)
    {
        return;
    }

    if (!IsClientReadyForMotd(victim) || GetClientTeam(victim) != 2)
    {
        return;
    }

    // Left4DHooks can report the same direct spray repeatedly while bile is
    // being applied. Treat those callbacks as one MOTD situation instead of
    // reopening the panel and replaying the sound for every callback.
    float now = GetGameTime();
    if (now < g_fNextBoomerMotdAllowed[victim])
    {
        return;
    }

    g_fNextBoomerMotdAllowed[victim] = now + BOOMER_MOTD_DEDUPE_WINDOW;
    HandleMotdSituation(victim, "boomer_vomit");
}

public Action Command_MotdTest(int client, int args)
{
    if (!IsClientReadyForMotd(client))
    {
        return Plugin_Handled;
    }

    RbsMotdLogClient(client, "MOTD_TEST", "Manual !motdtest requested; forcing post-close hint test regardless of PData membership.");
    MotdChat(client, 0, "%s %T", CHAT_PREFIX, "MOTD_TestSoundSending", client, MOTD_LAUGH_SOUND);
    PlayMotdLaugh(client);
    MotdChat(client, 0, "%s %T", CHAT_PREFIX, "MOTD_TestSoundSent", client);
    SendJoinGroupWarning(client);
    OpenTrackedMotd(client, true);
    return Plugin_Handled;
}

void HandleMotdSituation(int client, const char[] reason)
{
    if (!IsClientReadyForMotd(client))
    {
        return;
    }

    bool isMember = RBSPData_IsMember(client);
    RbsMotdLogClient(
        client,
        "MOTD_TRIGGER",
        "Reason=\"%s\" pdata_member=%d left_safe_area=%d.",
        reason,
        isMember,
        g_bLeftSafeAreaOccurred
    );

    if (isMember)
    {
            StopMotdCloseTracking(client);
        return;
    }

    ShowMotdForConfirmedNonMember(client, reason);
}


void ShowMotdForConfirmedNonMember(int client, const char[] reason)
{
    if (!IsClientReadyForMotd(client))
    {
        return;
    }

    // MOTD + laugh are one behavior: every automatic situation that
    // opens the MOTD also plays the sound first.
    RbsMotdLogClient(client, "MOTD", "Opening MOTD reason=\"%s\".", reason);
    PlayMotdLaugh(client);
    SendJoinGroupWarning(client);
    OpenTrackedMotd(client);
}

void PlayMotdLaugh(int client)
{
    if (!IsClientReadyForMotd(client))
    {
        return;
    }

    EmitSoundToClient(
        client,
        MOTD_LAUGH_SOUND,
        client,
        SNDCHAN_AUTO,
        SNDLEVEL_NORMAL,
        SND_NOFLAGS,
        1.0
    );
    RbsMotdLogClient(client, "SOUND", "Played native L4D2 sound \"%s\" privately.", MOTD_LAUGH_SOUND);
}


// Keep the native MOTD command, including the server's configured page.
void OpenTrackedMotd(int client, bool forcePostCloseHintForTest = false)
{
    StopMotdCloseTracking(client);
    g_bForcePostMotdHintForTest[client] = forcePostCloseHintForTest;
    if (!RBSPData_IsMember(client) || forcePostCloseHintForTest)
    {
        g_bAwaitingMotdClose[client] = true;
        // Require fresh input, not movement already held when the panel opens.
        g_bMotdInputWasActive[client] = true;
        g_fMotdInputAfter[client] = GetGameTime() + MOTD_INPUT_GRACE;
        if (forcePostCloseHintForTest)
        {
            RbsMotdLogClient(client, "MOTD_CLOSE", "Awaiting dismissal; !motdtest override will show the post-close hint even for a confirmed member.");
        }
        else
        {
            RbsMotdLogClient(client, "MOTD_CLOSE", "Awaiting dismissal; close command or fresh gameplay input.");
        }
    }
    else
    {
        RbsMotdLogClient(client, "MOTD_CLOSE", "Post-close recruitment hint not armed: PData confirms membership.");
    }
    FakeClientCommandEx(client, "motd");
}

void StopMotdCloseTracking(int client)
{
    if (g_hPostMotdHintTimer[client] != null)
    {
        delete g_hPostMotdHintTimer[client];
        g_hPostMotdHintTimer[client] = null;
    }
    g_bAwaitingMotdClose[client] = false;
    g_bMotdInputWasActive[client] = false;
    g_bForcePostMotdHintForTest[client] = false;
    g_fMotdInputAfter[client] = 0.0;
    g_fPostMotdHintUntil[client] = 0.0;
}

public Action Command_MotdClosed(int client, const char[] command, int argc)
{
    if (IsClientReadyForMotd(client) && g_bAwaitingMotdClose[client])
    {
        QueuePostMotdHint(client, "closed_htmlpage");
    }
    // Never change or block the game's dismissal command.
    return Plugin_Continue;
}

void CheckMotdCloseInput(int client, int buttons, float vel[3])
{
    if (client <= 0 || client > MaxClients || !g_bAwaitingMotdClose[client]
        || g_hPostMotdHintTimer[client] != null || !IsClientReadyForMotd(client))
    {
        return;
    }

    bool active = DidClientStartMoving(buttons, vel);
    bool freshInput = active && !g_bMotdInputWasActive[client];
    g_bMotdInputWasActive[client] = active;
    if (GetGameTime() >= g_fMotdInputAfter[client] && freshInput)
    {
        QueuePostMotdHint(client, "gameplay_input_fallback");
    }
}

void QueuePostMotdHint(int client, const char[] reason)
{
    if (!g_bAwaitingMotdClose[client] || g_hPostMotdHintTimer[client] != null)
    {
        return;
    }
    if (RBSPData_IsMember(client) && !g_bForcePostMotdHintForTest[client])
    {
        StopMotdCloseTracking(client);
        return;
    }

    g_hPostMotdHintTimer[client] = CreateTimer(
        MOTD_CLOSE_HINT_DELAY, Timer_PostMotdHint, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
    RbsMotdLogClient(client, "MOTD_CLOSE", "Dismissal signal: %s; queued private hint.", reason);
}

public Action Timer_PostMotdHint(Handle timer, any userid)
{
    int client = GetClientOfUserId(userid);
    if (client <= 0 || client > MaxClients || g_hPostMotdHintTimer[client] != timer)
    {
        return Plugin_Stop;
    }

    g_hPostMotdHintTimer[client] = null;
    g_bAwaitingMotdClose[client] = false;
    g_bMotdInputWasActive[client] = false;
    g_fMotdInputAfter[client] = 0.0;

    if (!IsClientReadyForMotd(client)
        || (RBSPData_IsMember(client) && !g_bForcePostMotdHintForTest[client]))
    {
        g_bForcePostMotdHintForTest[client] = false;
        g_fPostMotdHintUntil[client] = 0.0;
        return Plugin_Stop;
    }

    // PrintHintText is refreshed periodically because the game hint expires.
    // The timer is private to this client and stops after 120 seconds or membership validation.
    g_fPostMotdHintUntil[client] = GetGameTime() + MOTD_CLOSE_HINT_DURATION;
    PrintLocalizedHint(client, "MOTD_GroupJoinHint");

    g_hPostMotdHintTimer[client] = CreateTimer(
        MOTD_CLOSE_HINT_REFRESH,
        Timer_RepeatPostMotdHint,
        GetClientUserId(client),
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );

    RbsMotdLogClient(
        client,
        "MOTD_CLOSE",
        "Displayed private post-MOTD membership hint for %.0f seconds; refresh interval %.1f seconds.",
        MOTD_CLOSE_HINT_DURATION,
        MOTD_CLOSE_HINT_REFRESH
    );
    return Plugin_Stop;
}


public Action Timer_RepeatPostMotdHint(Handle timer, any userid)
{
    int client = GetClientOfUserId(userid);
    if (client <= 0 || client > MaxClients || g_hPostMotdHintTimer[client] != timer)
    {
        return Plugin_Stop;
    }

    if (!IsClientReadyForMotd(client)
        || (RBSPData_IsMember(client) && !g_bForcePostMotdHintForTest[client])
        || GetGameTime() >= g_fPostMotdHintUntil[client])
    {
        g_hPostMotdHintTimer[client] = null;
        g_bForcePostMotdHintForTest[client] = false;
        g_fPostMotdHintUntil[client] = 0.0;
        RbsMotdLogClient(client, "MOTD_CLOSE", "Stopped private post-MOTD hint refresh.");
        return Plugin_Stop;
    }

    PrintLocalizedHint(client, "MOTD_GroupJoinHint");
    return Plugin_Continue;
}

// Translate first, then normalize the literal \n sequence. This guarantees real line breaks
// even if the phrase loader preserves the escape characters as text.
bool IsHintWithinLimits(const char[] hint, int &lineCount, int &longestLine)
{
    lineCount = 1;
    longestLine = 0;
    int currentLineLength = 0;

    // Count UTF-8 code points, not bytes, so accented and CJK text are handled
    // consistently with the 70-character limit.
    for (int index = 0; hint[index] != '\0'; index++)
    {
        if (hint[index] == '\n')
        {
            if (currentLineLength > longestLine)
            {
                longestLine = currentLineLength;
            }

            currentLineLength = 0;
            lineCount++;
            continue;
        }

        if ((hint[index] & 0xC0) != 0x80)
        {
            currentLineLength++;
        }
    }

    if (currentLineLength > longestLine)
    {
        longestLine = currentLineLength;
    }

    return lineCount == 2 && longestLine <= 70;
}

void PrintLocalizedHint(int client, const char[] phrase)
{
    if (!IsClientReadyForMotd(client))
    {
        return;
    }

    char hint[512];
    Format(hint, sizeof(hint), "%T", phrase, client);
    ReplaceString(hint, sizeof(hint), "\\n", "\n");

    int lineCount;
    int longestLine;
    if (!IsHintWithinLimits(hint, lineCount, longestLine))
    {
        RbsMotdLogClient(
            client,
            "HINT",
            "Skipped invalid phrase \"%s\": expected exactly 2 lines, max 70 Unicode characters per line; found %d lines and max %d characters.",
            phrase,
            lineCount,
            longestLine
        );
        return;
    }

    PrintHintText(client, "%s", hint);
}

void SendJoinGroupWarning(int client)
{
    // Keep recruitment chat concise; the hint carries the join instructions.
    MotdChat(client, 0, "%s %T", CHAT_PREFIX, "MOTD_JoinBenefits", client);
}

// All localized chat must bypass usermessage hooks, including separators.
// MultiColors C_SayText2 uses USERMSG_RELIABLE | USERMSG_BLOCKHOOKS.
void MotdChat(int recipient, int author, const char[] format, any ...)
{
    if (!IsHumanClient(recipient)) return;

    char message[(MAXPLAYERS + 1) * (MAX_NAME_LENGTH + 4) + 128];
    VFormat(message, sizeof(message), format, 4);
    ReplaceString(message, sizeof(message), "{teamcolor}", "\x03");
    ReplaceString(message, sizeof(message), "{yellow}", "\x04");
    ReplaceString(message, sizeof(message), "{green}", "\x04");
    ReplaceString(message, sizeof(message), "{olive}", "\x05");
    ReplaceString(message, sizeof(message), "{default}", "\x01");

    // Keep UTF-8 characters and the active color intact when wrapping.
    int length = strlen(message);
    int offset = 0;
    char color = '\x01';
    while (offset < length)
    {
        char packet[MAX_MESSAGE_LENGTH];
        int written = 0;
        packet[written++] = '\x01';
        if (color != '\x01') packet[written++] = color;
        int available = sizeof(packet) - written - 1;
        int end = offset + available;
        if (end > length) end = length;
        if (end < length)
        {
            while (end > offset && (message[end] & 0xC0) == 0x80) end--;
            int space = end;
            while (space > offset && message[space] != ' ') space--;
            if (space > offset + available / 2) end = space;
        }
        if (end <= offset) break;
        for (int i = offset; i < end; i++)
        {
            char c = message[i];
            packet[written++] = c;
            if (c == '\x01' || c == '\x03' || c == '\x04' || c == '\x05') color = c;
        }
        packet[written] = '\0';
        C_SayText2(recipient, author, packet);
        offset = end;
        while (offset < length && message[offset] == ' ') offset++;
    }
}

bool IsClientReadyForMotd(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client)
        && IsClientAuthorized(client);
}

bool IsClientActiveSurvivor(int client)
{
    return IsClientReadyForMotd(client)
        && GetClientTeam(client) == 2
        && IsPlayerAlive(client)
        && !IsClientIdle(client);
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

bool IsClientIdle(int client)
{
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

bool GetClientSteam2Id(int client, char[] steamId, int maxlen)
{
    return IsClientReadyForMotd(client)
        && GetClientAuthId(client, AuthId_Steam2, steamId, maxlen, true);
}


void SanitizeLogText(char[] text, int maxlen)
{
    ReplaceString(text, maxlen, "\r", " ");
    ReplaceString(text, maxlen, "\n", " ");
}

void RbsMotdLog(const char[] category, const char[] format, any ...)
{
    if (g_sRbsMotdLogPath[0] == '\0')
    {
        BuildPath(Path_SM, g_sRbsMotdLogPath, sizeof(g_sRbsMotdLogPath), RBS_MOTD_LOG_FILE);
    }

    char message[MAX_LOG_MESSAGE];
    VFormat(message, sizeof(message), format, 3);
    SanitizeLogText(message, sizeof(message));
    LogToFileEx(g_sRbsMotdLogPath, "[%s] %s", category, message);
}

void RbsMotdLogClient(int client, const char[] category, const char[] format, any ...)
{
    char action[MAX_LOG_MESSAGE];
    VFormat(action, sizeof(action), format, 4);
    SanitizeLogText(action, sizeof(action));

    char playerName[MAX_NAME_LENGTH];
    char steamId[32];

    if (client > 0 && client <= MaxClients && IsClientConnected(client))
    {
        GetClientName(client, playerName, sizeof(playerName));
    }
    else
    {
        strcopy(playerName, sizeof(playerName), "unknown");
    }

    if (!GetClientSteam2Id(client, steamId, sizeof(steamId)))
    {
        strcopy(steamId, sizeof(steamId), "unknown");
    }

    RbsMotdLog(
        category,
        "client=%d userid=%d name=\"%s\" steamid=\"%s\" %s",
        client,
        client > 0 && client <= MaxClients && IsClientConnected(client) ? GetClientUserId(client) : 0,
        playerName,
        steamId,
        action
    );
}

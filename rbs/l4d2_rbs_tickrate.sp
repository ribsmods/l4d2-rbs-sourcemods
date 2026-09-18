#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>

#define PLUGIN_VERSION "1.0.1"
#define MIN_TICKRATE 30
#define MAX_TICKRATE 100
#define VOTE_DURATION 20
#define MAP_RELOAD_DELAY 2.0

public Plugin myinfo =
{
    name = "l4d2_rbs_tickrate",
    author = "Ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

bool g_VoteActive;
bool g_ChangeQueued;
int g_PendingTickrate;
char g_CurrentMap[PLATFORM_MAX_PATH];

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    char game[32];
    GetGameFolderName(game, sizeof(game));

    if (!StrEqual(game, "left4dead2", false))
    {
        strcopy(error, errMax, "This plugin only supports Left 4 Dead 2.");
        return APLRes_Failure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    RegConsoleCmd("sm_tickrate", Command_Tickrate);
}

public void OnMapStart()
{
    g_VoteActive = false;
    g_ChangeQueued = false;
    g_PendingTickrate = 0;
    g_CurrentMap[0] = '\0';
}

public Action Command_Tickrate(int client, int args)
{
    if (client <= 0 || !IsClientInGame(client))
    {
        ReplyToCommand(client, "[Tickrate] This command must be used by a player in chat.");
        return Plugin_Handled;
    }

    if (args != 1)
    {
        ReplyToCommand(client, "[Tickrate] Usage: !tickrate <30-100>");
        return Plugin_Handled;
    }

    if (g_ChangeQueued)
    {
        ReplyToCommand(client, "[Tickrate] A tickrate change is already queued.");
        return Plugin_Handled;
    }

    if (g_VoteActive || IsVoteInProgress())
    {
        ReplyToCommand(client, "[Tickrate] Another vote is already in progress.");
        return Plugin_Handled;
    }

    if (GetCommandFlags("sv_tickrate") == INVALID_FCVAR_FLAGS)
    {
        ReplyToCommand(client, "[Tickrate] The server does not expose the sv_tickrate command.");
        return Plugin_Handled;
    }

    char argument[16];
    GetCmdArg(1, argument, sizeof(argument));
    TrimString(argument);

    int requestedTickrate;
    int consumed = StringToIntEx(argument, requestedTickrate);

    if (consumed == 0 || consumed != strlen(argument))
    {
        ReplyToCommand(client, "[Tickrate] The tickrate must be a whole number from %d to %d.", MIN_TICKRATE, MAX_TICKRATE);
        return Plugin_Handled;
    }

    if (requestedTickrate < MIN_TICKRATE || requestedTickrate > MAX_TICKRATE)
    {
        ReplyToCommand(client, "[Tickrate] Choose a tickrate from %d to %d.", MIN_TICKRATE, MAX_TICKRATE);
        return Plugin_Handled;
    }

    int voters[MAXPLAYERS + 1];
    int voterCount;

    for (int i = 1; i <= MaxClients; i++)
    {
        if (!IsClientInGame(i) || IsFakeClient(i))
        {
            continue;
        }

        voters[voterCount++] = i;
    }

    if (voterCount == 0)
    {
        ReplyToCommand(client, "[Tickrate] No eligible players are available to vote.");
        return Plugin_Handled;
    }

    Menu vote = new Menu(VoteMenuHandler, MENU_ACTIONS_ALL);
    vote.SetTitle("Change server tickrate to %d?", requestedTickrate);
    vote.AddItem("yes", "Yes");
    vote.AddItem("no", "No");
    vote.ExitButton = false;

    g_PendingTickrate = requestedTickrate;
    g_VoteActive = true;

    if (!vote.DisplayVote(voters, voterCount, VOTE_DURATION, VOTEFLAG_NO_REVOTES))
    {
        g_VoteActive = false;
        g_PendingTickrate = 0;
        delete vote;

        ReplyToCommand(client, "[Tickrate] The vote could not be started.");
        return Plugin_Handled;
    }

    PrintToChatAll("\x04[Tickrate]\x01 %N started a vote for \x05%d tick\x01.", client, requestedTickrate);
    return Plugin_Handled;
}

public int VoteMenuHandler(Menu menu, MenuAction action, int param1, int param2)
{
    if (action == MenuAction_VoteEnd)
    {
        g_VoteActive = false;

        // SourceMod's normal vote system selects the option with the most votes.
        // In a tie, SourceMod selects one of the tied options.
        if (param1 != 0)
        {
            PrintToChatAll("\x04[Tickrate]\x01 Vote failed. The server tickrate will not be changed.");
            g_PendingTickrate = 0;
            return 0;
        }

        if (GetCurrentMap(g_CurrentMap, sizeof(g_CurrentMap)) <= 0 || !IsMapValid(g_CurrentMap))
        {
            PrintToChatAll("\x04[Tickrate]\x01 Vote passed, but the current map could not be identified.");
            g_PendingTickrate = 0;
            g_CurrentMap[0] = '\0';
            return 0;
        }

        g_ChangeQueued = true;

        PrintToChatAll(
            "\x04[Tickrate]\x01 Vote passed. Changing to \x05%d tick\x01 and reloading \x05%s\x01.",
            g_PendingTickrate,
            g_CurrentMap
        );

        ServerCommand("sv_tickrate %d", g_PendingTickrate);
        ServerExecute();

        CreateTimer(MAP_RELOAD_DELAY, Timer_ReloadCurrentMap, _, TIMER_FLAG_NO_MAPCHANGE);
    }
    else if (action == MenuAction_VoteCancel)
    {
        g_VoteActive = false;
        g_PendingTickrate = 0;
        PrintToChatAll("\x04[Tickrate]\x01 The tickrate vote was cancelled.");
    }
    else if (action == MenuAction_End)
    {
        delete menu;
    }

    return 0;
}

public Action Timer_ReloadCurrentMap(Handle timer)
{
    if (!g_ChangeQueued || g_CurrentMap[0] == '\0')
    {
        return Plugin_Stop;
    }

    ForceChangeLevel(g_CurrentMap, "Tickrate changed by player vote");
    return Plugin_Stop;
}

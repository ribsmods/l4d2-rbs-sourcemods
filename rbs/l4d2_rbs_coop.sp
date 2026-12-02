#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <left4dhooks>

// Version 1.36 - At successful map/finale completion, retain one Survivor
// per connected in-game human (all teams, including spectators and idle
// players), plus one spare, with a minimum roster of four. Only unowned
// bots may be kicked; never remove bots during gameplay.
#define PLUGIN_VERSION "1.36"
#define TEAM_SURVIVOR 2
#define MIN_SURVIVOR_ROSTER 4
#define AVAILABLE_SURVIVOR_BOT_TARGET 1
#define MIN_REAL_PLAYERS_FOR_SPARE_BOT 4
#define BOT_RECONCILE_WATCHDOG_DELAY 60.0
#define JOIN_TAKEOVER_INTERVAL 5.0

public Plugin myinfo =
{
	name = "l4d2_rbs_coop",
	description = "",
	author = "ribs",
	version = PLUGIN_VERSION,
	url = ""
};

Handle g_hBotReconcileTimer = null;
Handle g_hJoinTakeoverTimer[MAXPLAYERS + 1];
bool g_bJoinTakeoverPending[MAXPLAYERS + 1];
bool g_bJoinTransferInProgress[MAXPLAYERS + 1];
bool g_bRoundEnding = false;

public void OnPluginStart()
{
	HookEvent("bot_player_replace", Event_BotPlayerReplace);
	HookEvent("player_bot_replace", Event_SurvivorRosterChanged);
	HookEvent("player_team", Event_SurvivorRosterChanged);
	HookEvent("player_spawn", Event_JoinPlayerSpawn);

	// Same successful chapter/finale completion signals used by RBS Laugh.
	// Once either fires, freeze normal roster mutation and trim excess bots once.
	HookEvent("map_transition", Event_RoundCompleted, EventHookMode_PostNoCopy);
	HookEvent("finale_vehicle_leaving", Event_RoundCompleted, EventHookMode_PostNoCopy);

	// Mid-map plugin loads only arm reconciliation when the server already has
	// at least four real players.
	StartBotReconcileTimer();
}

public void OnMapStart()
{
	g_bRoundEnding = false;

	// TIMER_FLAG_NO_MAPCHANGE kills the old timer. The new map only starts a
	// watchdog if at least four real players are already fully in game.
	StartBotReconcileTimer();
}

public void OnMapEnd()
{
	g_bRoundEnding = true;
	CancelAllJoinTakeovers();
	CancelBotReconcileTimer();
}

public void OnClientConnected(int client)
{
	if(client <= 0 || client > MaxClients || IsFakeClient(client))
	{
		return;
	}

	// Cancel the one shared pending check while a human is connecting.
	// OnClientPutInServer restarts the 60-second debounce once the client is
	// fully established in-game.
	CancelBotReconcileTimer();
}

public void OnClientPutInServer(int client)
{
	if(client <= 0 || client > MaxClients)
	{
		return;
	}

	if(!IsRealPlayer(client))
	{
		return;
	}

	// Every real-player connection resets the single shared 60-second
	// debounce. AFK humans count exactly like active humans. Existing Survivor
	// and Infected bots are never removed during normal gameplay.
	StartBotReconcileTimer();
	StartJoinTakeover(client);
}

public void OnClientDisconnect(int client)
{
	if(client <= 0 || client > MaxClients)
	{
		return;
	}

	StopJoinTakeover(client);
	g_bJoinTransferInProgress[client] = false;

	if(IsFakeClient(client))
	{
		return;
	}

	// The human leaving changes the stable roster. Reset the shared 60-second
	// debounce so only one roster check remains pending.
	StartBotReconcileTimer();
}

public void OnPluginEnd()
{
	CancelAllJoinTakeovers();
	CancelBotReconcileTimer();
}

public void Event_RoundCompleted(Event event, const char[] name, bool dontBroadcast)
{
	if(g_bRoundEnding)
	{
		return;
	}

	g_bRoundEnding = true;
	CancelAllJoinTakeovers();

	// Never create Survivor bots while the chapter is committing the saferoom
	// transition or finale completion. Start clean on the next map.
	CancelBotReconcileTimer();

	LogMessage(
		"[RBS COOP] Round completion detected (%s): Survivor bot reconciliation frozen until the next map.",
		name
	);

	RebalanceSurvivorsAtCompletion();
}

// The completion event is the only path that removes Survivor bots.
void RebalanceSurvivorsAtCompletion()
{
	if(!g_bRoundEnding)
	{
		return;
	}

	// Every Survivor body that is not a free bot is protected, including
	// dead humans, AFK-owned bots, and bots with unknown ownership.
	int totalSurvivors = CountSurvivorClients();
	int freeBots = CountPureSurvivorBots();
	int protectedSurvivors = totalSurvivors - freeBots;

	// Count each connected, fully in-game human once, regardless of team or
	// life/idle state. Pure spectators reserve a Survivor slot too. Do not
	// add idle-owned bodies separately: their human owners already count.
	int realPlayers = CountRealPlayersInGame();
	int target = realPlayers + AVAILABLE_SURVIVOR_BOT_TARGET;
	if(target < MIN_SURVIVOR_ROSTER)
	{
		target = MIN_SURVIVOR_ROSTER;
	}

	int kicked = 0;
	// Remove dead bots first, then non-standing living bots, then standing
	// living bots. Revalidate ownership and the roster before each kick.
	for(int priority = 0; priority < 3; priority++)
	{
		for(int bot = 1; bot <= MaxClients; bot++)
		{
			if(CountSurvivorClients() <= target)
			{
				break;
			}
			if(!IsPureSurvivorBot(bot))
			{
				continue;
			}

			int botPriority = 0;
			if(IsPlayerAlive(bot))
			{
				botPriority = IsStandingSurvivor(bot) ? 2 : 1;
			}
			if(botPriority != priority)
			{
				continue;
			}

			LogMessage("[RBS COOP] Round completion: removing excess Survivor bot '%N' (alive=%d).", bot, IsPlayerAlive(bot));
			// KickClient queues the kick for a safe frame. Both count helpers
			// exclude clients in the kick queue, so do not count them twice.
			KickClient(bot, "Excess Survivor bot (map completed)");
			kicked++;
		}
	}

	// Undo inflated survivor_limit values so the excess is not requested
	// again on the next map. Never lower below retained Survivor bodies.
	// Keep the ConVar upper bound untouched for future watchdog additions.
	int retained = CountSurvivorClients();
	int limit = target;
	if(retained > limit)
	{
		limit = retained;
	}
	ConVar survivorLimit = FindConVar("survivor_limit");
	if(survivorLimit != null && survivorLimit.IntValue > limit)
	{
		survivorLimit.IntValue = limit;
	}

	LogMessage("[RBS COOP] Round completion rebalance: humans=%d before=%d protected=%d target=%d kicks_queued=%d retained=%d.",
		realPlayers, totalSurvivors, protectedSurvivors, target, kicked, retained);
}

public void Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
	int player = GetClientOfUserId(event.GetInt("player"));
	if(!IsRealPlayer(player))
	{
		return;
	}

	// Normal takeovers still reset the spare-bot watchdog. Our own transfer
	// resets it only after an actual successful transfer, not on each retry.
	if(!g_bJoinTransferInProgress[player])
	{
		StartBotReconcileTimer();
	}

	ObserveJoinAliveNextFrame(player);
}

public void L4D_OnTakeOverBot_Post(int client, bool success)
{
	if(success)
	{
		ObserveJoinAliveNextFrame(client);
	}
}

public void Event_JoinPlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
	int player = GetClientOfUserId(event.GetInt("userid"));
	ObserveJoinAliveNextFrame(player);
}

void ObserveJoinAliveNextFrame(int player)
{
	if(IsRealPlayer(player) && g_bJoinTakeoverPending[player])
	{
		// Observe only; never transfer from an event callback. Waiting a frame
		// allows the engine to finish updating the player's team/life state.
		RequestFrame(Frame_CheckJoinAlive, GetClientUserId(player));
	}
}

public void Frame_CheckJoinAlive(any userid)
{
	int player = GetClientOfUserId(userid);
	if(IsRealPlayer(player) && g_bJoinTakeoverPending[player]
		&& IsAliveSurvivor(player))
	{
		StopJoinTakeover(player);
	}
}

void StartJoinTakeover(int player)
{
	StopJoinTakeover(player);
	if(g_bRoundEnding || !IsRealPlayer(player))
	{
		return;
	}

	g_bJoinTakeoverPending[player] = true;
	ScheduleJoinTakeover(player);
	ObserveJoinAliveNextFrame(player);
}

void ScheduleJoinTakeover(int player)
{
	if(g_bRoundEnding || !IsRealPlayer(player)
		|| !g_bJoinTakeoverPending[player] || g_hJoinTakeoverTimer[player] != null)
	{
		return;
	}

	// Re-arm the same 5-second interval without overlapping timers for one
	// player. A one-shot handle is cleared before takeover callbacks run.
	g_hJoinTakeoverTimer[player] = CreateTimer(
		JOIN_TAKEOVER_INTERVAL, Timer_CheckDeadBotTakeover, GetClientUserId(player),
		TIMER_FLAG_NO_MAPCHANGE
	);
}

void StopJoinTakeover(int player)
{
	g_bJoinTakeoverPending[player] = false;
	if(g_hJoinTakeoverTimer[player] != null)
	{
		delete g_hJoinTakeoverTimer[player];
		g_hJoinTakeoverTimer[player] = null;
	}
}

void CancelAllJoinTakeovers()
{
	for(int player = 1; player <= MaxClients; player++)
	{
		StopJoinTakeover(player);
	}
}

public Action Timer_CheckDeadBotTakeover(Handle timer, any userid)
{
	int player = GetClientOfUserId(userid);
	if(player <= 0 || player > MaxClients || g_hJoinTakeoverTimer[player] != timer)
	{
		return Plugin_Stop;
	}

	// The current one-shot timer is executing; clear its stored handle before
	// any events or functions can cancel or schedule the next timer.
	g_hJoinTakeoverTimer[player] = null;
	if(g_bRoundEnding || !IsRealPlayer(player) || !g_bJoinTakeoverPending[player])
	{
		StopJoinTakeover(player);
		return Plugin_Stop;
	}

	if(IsAliveSurvivor(player))
	{
		StopJoinTakeover(player);
		return Plugin_Stop;
	}

	// Spectators (including idle humans), unassigned clients and infected
	// are never moved by this timer. Let the engine finish joining normally.
	if(GetClientTeam(player) == TEAM_SURVIVOR && !IsPlayerAlive(player))
	{
		TryJoinAliveBotTransfer(player);
	}

	// Native return values alone do not prove that the human is now alive.
	// Verify the state and stop forever for this connection on success.
	player = GetClientOfUserId(userid);
	if(IsRealPlayer(player) && g_bJoinTakeoverPending[player])
	{
		if(IsAliveSurvivor(player))
		{
			StopJoinTakeover(player);
		}
		else
		{
			ScheduleJoinTakeover(player);
		}
	}

	return Plugin_Stop;
}

void TryJoinAliveBotTransfer(int player)
{
	if(g_bRoundEnding || !IsRealPlayer(player) || !g_bJoinTakeoverPending[player]
		|| GetClientTeam(player) != TEAM_SURVIVOR || IsPlayerAlive(player))
	{
		return;
	}

	// No candidate means no team change, respawn, bot creation or bot kick.
	int bot = FindAvailableAliveSurvivorBot();
	if(bot == 0)
	{
		return;
	}

	if(GetFeatureStatus(FeatureType_Native, "L4D_SetHumanSpec") != FeatureStatus_Available
		|| GetFeatureStatus(FeatureType_Native, "L4D_TakeOverBot") != FeatureStatus_Available)
	{
		return;
	}

	int playerUserId = GetClientUserId(player);
	int botUserId = GetClientUserId(bot);
	char playerName[MAX_NAME_LENGTH];
	char botName[MAX_NAME_LENGTH];
	GetClientName(player, playerName, sizeof(playerName));
	GetClientName(bot, botName, sizeof(botName));

	// This team-0 transition is required by the supplied Left4DHooks include.
	// It is performed only on a dead human Survivor with a living free target.
	g_bJoinTransferInProgress[player] = true;
	ChangeClientTeam(player, 0);

	bot = GetClientOfUserId(botUserId);
	bool accepted = false;
	if(GetClientOfUserId(playerUserId) == player && IsRealPlayer(player)
		&& !g_bRoundEnding && g_bJoinTakeoverPending[player]
		&& !IsAliveSurvivor(player)
		&& IsPureSurvivorBot(bot) && IsAliveSurvivor(bot)
		&& L4D_SetHumanSpec(bot, player))
	{
		accepted = L4D_TakeOverBot(player);
	}

	if(GetClientOfUserId(playerUserId) != player || !IsRealPlayer(player))
	{
		// OnClientDisconnect clears the per-slot transfer state.
		return;
	}

	// If a native fails after our own temporary team change, restore the
	// original Survivor team. Never do this for an initially spectating human.
	if(!accepted && GetClientTeam(player) != TEAM_SURVIVOR && !g_bRoundEnding)
	{
		ChangeClientTeam(player, TEAM_SURVIVOR);
	}

	g_bJoinTransferInProgress[player] = false;
	if(IsAliveSurvivor(player))
	{
		StopJoinTakeover(player);
		StartBotReconcileTimer();
		LogMessage("[RBS COOP] Join recovery: '%s' is now a living Survivor (target '%s').", playerName, botName);
	}
	else if(!accepted)
	{
		LogMessage("[RBS COOP] Join recovery: transfer of '%s' to '%s' failed; will check again.", playerName, botName);
	}
	else
	{
		LogMessage("[RBS COOP] Join recovery: transfer requested for '%s' to '%s'; awaiting living Survivor state.", playerName, botName);
	}
}

int FindAvailableAliveSurvivorBot()
{
	int standing[MAXPLAYERS + 1];
	int otherAlive[MAXPLAYERS + 1];
	int standingCount;
	int otherAliveCount;

	for(int client = 1; client <= MaxClients; client++)
	{
		if(!IsPureSurvivorBot(client) || !IsAliveSurvivor(client))
		{
			continue;
		}

		// Prefer standing bots, but incapacitated/hanging bots are alive too.
		if(IsStandingSurvivor(client))
		{
			standing[standingCount++] = client;
		}
		else
		{
			otherAlive[otherAliveCount++] = client;
		}
	}

	if(standingCount > 0)
	{
		return standing[GetRandomInt(0, standingCount - 1)];
	}
	if(otherAliveCount > 0)
	{
		return otherAlive[GetRandomInt(0, otherAliveCount - 1)];
	}
	return 0;
}

public void Event_SurvivorRosterChanged(Event event, const char[] name, bool dontBroadcast)
{
	// player_bot_replace uses "player"; player_team uses "userid".
	int userid;
	if(StrEqual(name, "player_bot_replace"))
	{
		userid = event.GetInt("player");
	}
	else
	{
		userid = event.GetInt("userid");
	}
	int client = GetClientOfUserId(userid);
	if(!IsRealPlayer(client))
	{
		return;
	}

	if(!g_bJoinTransferInProgress[client])
	{
		StartBotReconcileTimer();
	}

	ObserveJoinAliveNextFrame(client);
}

void StartBotReconcileTimer()
{
	// One shared trailing-edge debounce handles connections, disconnects,
	// takeovers, roster changes, and the periodic safety watchdog. Every new
	// trigger resets this same timer; a burst of connections therefore queues
	// only one check, 60 seconds after the most recent trigger.
	CancelBotReconcileTimer();

	if(g_bRoundEnding || CountRealPlayersInGame() < MIN_REAL_PLAYERS_FOR_SPARE_BOT)
	{
		return;
	}

	g_hBotReconcileTimer = CreateTimer(
		BOT_RECONCILE_WATCHDOG_DELAY,
		Timer_ReconcileSurvivorBots,
		_,
		TIMER_FLAG_NO_MAPCHANGE
	);
}

void CancelBotReconcileTimer()
{
	if(g_hBotReconcileTimer != null)
	{
		delete g_hBotReconcileTimer;
		g_hBotReconcileTimer = null;
	}
}

public Action Timer_ReconcileSurvivorBots(Handle timer)
{
	g_hBotReconcileTimer = null;

	if(g_bRoundEnding)
	{
		return Plugin_Stop;
	}

	int realPlayers = CountRealPlayersInGame();
	if(realPlayers < MIN_REAL_PLAYERS_FOR_SPARE_BOT)
	{
		LogMessage(
			"[RBS COOP] Bot reconciliation inactive: %d/%d real players in game.",
			realPlayers,
			MIN_REAL_PLAYERS_FOR_SPARE_BOT
		);
		return Plugin_Stop;
	}

	// Never mutate the bot roster while a real human is still connecting.
	if(HasHumanClientConnecting())
	{
		LogMessage(
			"[RBS COOP] Bot reconciliation deferred: a real player is still connecting; waiting another %.0f seconds.",
			BOT_RECONCILE_WATCHDOG_DELAY
		);
		StartBotReconcileTimer();
		return Plugin_Stop;
	}

	// The shared debounced watchdog adds one spare Survivor bot only when none
	// is available. It never removes or kicks bots during gameplay.
	TryEnsureSurvivorBotTarget();

	LogMessage(
		"[RBS COOP] Bot preservation active during gameplay; excess Survivor bots are trimmed only at successful map completion."
	);

	StartBotReconcileTimer();
	return Plugin_Stop;
}

bool TryEnsureSurvivorBotTarget()
{
	if(g_bRoundEnding
		|| CountRealPlayersInGame() < MIN_REAL_PLAYERS_FOR_SPARE_BOT
		|| HasHumanClientConnecting())
	{
		return false;
	}

	// Keep exactly one unowned Survivor bot available for the next incoming player.
	// Dead and alive bots both count. Bots currently owned by an idle human do not
	// count because they are not available for another player to take over.
	int availableBotCount = CountPureSurvivorBots();
	if(availableBotCount >= AVAILABLE_SURVIVOR_BOT_TARGET)
	{
		return false;
	}

	int botsNeeded = AVAILABLE_SURVIVOR_BOT_TARGET - availableBotCount;

	LogMessage(
		"[RBS COOP] Spare-bot check: available_bots=%d/%d; need %d bot(s).",
		availableBotCount,
		AVAILABLE_SURVIVOR_BOT_TARGET,
		botsNeeded
	);

	// Never kick an existing bot to make room. If the server is full, leave
	// every current bot alone; the shared watchdog retries after 60 seconds.
	int connectedClients = GetClientCount(false);
	int freeSlots = MaxClients - connectedClients;
	int infectedSlotsNeeded = botsNeeded - freeSlots;

	if(infectedSlotsNeeded > 0)
	{
		LogMessage(
			"[RBS COOP] Cannot add %d Survivor bot(s): only %d/%d client slot(s) are free. Existing bots are preserved; no clients will be kicked. Retrying in %.0f seconds.",
			botsNeeded,
			freeSlots,
			MaxClients,
			BOT_RECONCILE_WATCHDOG_DELAY
		);

		return true;
	}

	if(GetFeatureStatus(FeatureType_Native, "L4D2Direct_AddSurvivorBot") != FeatureStatus_Available)
	{
		LogMessage(
			"[RBS COOP] Missing-bot check cannot add: L4D2Direct_AddSurvivorBot is unavailable."
		);
		return true;
	}

	RaiseSurvivorLimitForNewBodies(botsNeeded);

	// Only create the bot. The separate Respawn plugin handles its lifecycle.
	LogMessage(
		"[RBS COOP] Creating %d spare Survivor bot(s): no available Survivor bot exists.",
		botsNeeded
	);

	for(int i = 0; i < botsNeeded; i++)
	{
		L4D2Direct_AddSurvivorBot(SurvivorCharacter_Random);
	}

	return true;
}

bool IsAliveSurvivor(int client)
{
	return client > 0
		&& client <= MaxClients
		&& IsClientInGame(client)
		&& GetClientTeam(client) == TEAM_SURVIVOR
		&& IsPlayerAlive(client);
}

bool IsStandingSurvivor(int client)
{
	if(!IsAliveSurvivor(client))
	{
		return false;
	}

	if(HasEntProp(client, Prop_Send, "m_isIncapacitated")
		&& GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0)
	{
		return false;
	}

	if(HasEntProp(client, Prop_Send, "m_isHangingFromLedge")
		&& GetEntProp(client, Prop_Send, "m_isHangingFromLedge") != 0)
	{
		return false;
	}

	return true;
}

// Counts all connected, in-game human clients. There is deliberately no AFK
// test: AFK players count toward the four-human threshold.
int CountRealPlayersInGame()
{
	int count = 0;

	for(int client = 1; client <= MaxClients; client++)
	{
		if(IsClientConnected(client)
			&& IsClientInGame(client)
			&& !IsFakeClient(client)
			&& !IsClientInKickQueue(client))
		{
			count++;
		}
	}

	return count;
}

bool HasHumanClientConnecting()
{
	for(int client = 1; client <= MaxClients; client++)
	{
		if(!IsClientConnected(client)
			|| IsClientInGame(client)
			|| IsClientBot(client))
		{
			continue;
		}

		return true;
	}

	return false;
}

bool IsRealPlayer(int client)
{
	return client > 0
		&& client <= MaxClients
		&& IsClientConnected(client)
		&& IsClientInGame(client)
		&& !IsClientBot(client);
}

bool IsClientBot(int client)
{
	if(client <= 0 || client > MaxClients || !IsClientConnected(client) || IsFakeClient(client))
	{
		return true;
	}

	char authId[32];
	if(GetClientAuthId(client, AuthId_Engine, authId, sizeof(authId))
		&& StrEqual(authId, "BOT", false))
	{
		return true;
	}

	return false;
}

bool IsSurvivorBot(int client)
{
	return client > 0
		&& client <= MaxClients
		&& IsClientConnected(client)
		&& IsClientInGame(client)
		&& IsFakeClient(client)
		&& !IsClientInKickQueue(client)
		&& GetClientTeam(client) == TEAM_SURVIVOR;
}

// An available ("pure") bot has no real player idling through it. Dead and
// alive bots both count. The m_humanSpectatorUserID netprop identifies an
// idle spectator who currently owns the Survivor bot.
bool IsPureSurvivorBot(int client)
{
	if(!IsSurvivorBot(client))
	{
		return false;
	}

	// Fail safe: if this build does not expose the ownership property, do not
	// risk treating a player-owned idle bot as disposable.
	if(!HasEntProp(client, Prop_Send, "m_humanSpectatorUserID"))
	{
		return false;
	}

	int humanUserId = GetEntProp(client, Prop_Send, "m_humanSpectatorUserID");
	if(humanUserId <= 0)
	{
		return true;
	}

	int human = GetClientOfUserId(humanUserId);
	if(human > 0
		&& human <= MaxClients
		&& IsClientConnected(human)
		&& !IsFakeClient(human))
	{
		return false;
	}

	// The owner userid is stale/no longer connected, so this bot is now free.
	return true;
}

int CountPureSurvivorBots()
{
	int count = 0;

	for(int client = 1; client <= MaxClients; client++)
	{
		if(IsPureSurvivorBot(client))
		{
			count++;
		}
	}

	return count;
}

int CountSurvivorClients()
{
	int count = 0;

	for(int client = 1; client <= MaxClients; client++)
	{
		if(IsClientConnected(client)
			&& IsClientInGame(client)
			&& !IsClientInKickQueue(client)
			&& GetClientTeam(client) == TEAM_SURVIVOR)
		{
			count++;
		}
	}

	return count;
}

void RaiseSurvivorLimitForNewBodies(int additionalBodies)
{
	if(additionalBodies <= 0)
	{
		return;
	}

	ConVar survivorLimit = FindConVar("survivor_limit");
	if(survivorLimit == null)
	{
		return;
	}

	int requiredLimit = CountSurvivorClients() + additionalBodies;
	if(requiredLimit <= survivorLimit.IntValue)
	{
		return;
	}

	SetConVarBounds(survivorLimit, ConVarBound_Upper, true, float(requiredLimit));
	survivorLimit.IntValue = requiredLimit;
}

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <left4dhooks>

#define PLUGIN_VERSION "1.19"
#define TEAM_SURVIVOR 2
#define TEAM_INFECTED 3
#define PURE_SURVIVOR_BOT_TARGET 2
#define MIN_REAL_PLAYERS_FOR_RECONCILE 3
#define SURVIVOR_PRUNE_FLOOR 4
#define SPARE_BOT_CHECK_DELAY 60.0
#define INFECTED_SLOT_RELEASE_RETRY_DELAY 1.0
#define SURPLUS_BOT_CLEANUP_DELAY 60.0

public Plugin myinfo =
{
	name = "l4d2_rbs_coop",
	description = "",
	author = "ribs",
	version = PLUGIN_VERSION,
	url = ""
};

Handle g_hSpareBotCheckTimer = null;
Handle g_hSurplusBotCleanupTimer = null;
bool g_bSurvivorAddInProgress = false;
bool g_bRoundEnding = false;

public void OnPluginStart()
{
	HookEvent("bot_player_replace", Event_BotPlayerReplace);
	HookEvent("player_bot_replace", Event_SurvivorRosterChanged);
	HookEvent("player_team", Event_SurvivorRosterChanged);

	// Same successful chapter/finale completion signals used by RBS Laugh.
	// Once either fires, freeze roster mutation for the rest of this map.
	HookEvent("map_transition", Event_RoundCompleted, EventHookMode_PostNoCopy);
	HookEvent("finale_vehicle_leaving", Event_RoundCompleted, EventHookMode_PostNoCopy);

	// Mid-map plugin loads only arm reconciliation when the server already has
	// enough real players for this plugin to be active.
	StartSurplusBotCleanupTimer();
}

public void OnMapStart()
{
	g_bSurvivorAddInProgress = false;
	g_bRoundEnding = false;

	// TIMER_FLAG_NO_MAPCHANGE kills the old timer. The new map only starts a
	// watchdog if at least three real players are already fully in game.
	StartSurplusBotCleanupTimer();
}

public void OnMapEnd()
{
	g_bSurvivorAddInProgress = false;
	g_bRoundEnding = true;
	CancelSpareBotCheckTimer();
	CancelSurplusBotCleanupTimer();
}

public void OnClientConnected(int client)
{
	if(client <= 0 || client > MaxClients || IsFakeClient(client))
	{
		return;
	}

	// Immediately cancel any pending mutation as soon as a real connection
	// starts. OnClientPutInServer will begin a brand-new full settle window once
	// the client is actually established in-game.
	CancelSpareBotCheckTimer();
	CancelSurplusBotCleanupTimer();
}

public void OnClientPutInServer(int client)
{
	if(client <= 0 || client > MaxClients || IsFakeClient(client))
	{
		return;
	}

	// Full connection completed: postpone BOTH add and delete directions for a
	// fresh minute. If this is the third real player, this is also the moment
	// the coop reconciler becomes active for the first time.
	StartSpareBotCheckTimer();
	StartSurplusBotCleanupTimer();
}

public void OnClientDisconnect(int client)
{
	if(client <= 0 || client > MaxClients || IsFakeClient(client))
	{
		return;
	}

	// The human leaving changes the stable roster just as much as joining does.
	// Re-evaluate both directions only after another full settle minute.
	StartSpareBotCheckTimer();
	StartSurplusBotCleanupTimer();
}

public void OnPluginEnd()
{
	g_bSurvivorAddInProgress = false;
	CancelSpareBotCheckTimer();
	CancelSurplusBotCleanupTimer();
}

public void Event_RoundCompleted(Event event, const char[] name, bool dontBroadcast)
{
	if(g_bRoundEnding)
	{
		return;
	}

	g_bRoundEnding = true;

	// Never create/delete Survivor bots while the chapter is committing the
	// saferoom transition or finale completion. Start clean on the next map.
	CancelSpareBotCheckTimer();
	CancelSurplusBotCleanupTimer();

	LogMessage(
		"[RBS COOP] Round completion detected (%s): Survivor bot reconciliation frozen until the next map.",
		name
	);
}

public void Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
	// Any roster change can leave behind surplus pure bots. Check shortly
	// after the game has finished moving clients between human/bot slots.
	StartSurplusBotCleanupTimer();

	int player = GetClientOfUserId(event.GetInt("player"));
	if(!IsRealPlayer(player))
	{
		return;
	}

	// A real player taking over a Survivor bot can reduce the number of
	// Survivor bots. Re-check after the usual delay.
	StartSpareBotCheckTimer();
}

public void Event_SurvivorRosterChanged(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if(!IsRealPlayer(client))
	{
		return;
	}

	// Only a real human roster transition postpones reconciliation. The old
	// unfiltered player_team hook could be hit by unrelated bot/team churn and
	// continually push the cleanup timer forward.
	StartSpareBotCheckTimer();
	StartSurplusBotCleanupTimer();
}

void StartSpareBotCheckTimer()
{
	CancelSpareBotCheckTimer();

	if(g_bRoundEnding || CountRealPlayersInGame() < MIN_REAL_PLAYERS_FOR_RECONCILE)
	{
		return;
	}

	g_hSpareBotCheckTimer = CreateTimer(
		SPARE_BOT_CHECK_DELAY,
		Timer_CheckForSpareSurvivorBot,
		_,
		TIMER_FLAG_NO_MAPCHANGE
	);
}

void CancelSpareBotCheckTimer()
{
	if(g_hSpareBotCheckTimer != null)
	{
		delete g_hSpareBotCheckTimer;
		g_hSpareBotCheckTimer = null;
	}
}

void StartSurplusBotCleanupTimer()
{
	// Self-rearming watchdog plus debounce, but only while this plugin is
	// actually active: >=3 real players and the round is not ending.
	CancelSurplusBotCleanupTimer();

	if(g_bRoundEnding || CountRealPlayersInGame() < MIN_REAL_PLAYERS_FOR_RECONCILE)
	{
		return;
	}

	g_hSurplusBotCleanupTimer = CreateTimer(
		SURPLUS_BOT_CLEANUP_DELAY,
		Timer_RemoveSurplusPureSurvivorBots,
		_,
		TIMER_FLAG_NO_MAPCHANGE
	);
}

void CancelSurplusBotCleanupTimer()
{
	if(g_hSurplusBotCleanupTimer != null)
	{
		delete g_hSurplusBotCleanupTimer;
		g_hSurplusBotCleanupTimer = null;
	}
}

public Action Timer_RemoveSurplusPureSurvivorBots(Handle timer)
{
	g_hSurplusBotCleanupTimer = null;

	if(g_bRoundEnding)
	{
		return Plugin_Stop;
	}

	int realPlayers = CountRealPlayersInGame();
	if(realPlayers < MIN_REAL_PLAYERS_FOR_RECONCILE)
	{
		LogMessage(
			"[RBS COOP] Reconciliation inactive: %d/%d real players in game.",
			realPlayers,
			MIN_REAL_PLAYERS_FOR_RECONCILE
		);
		return Plugin_Stop;
	}

	// Never trim the roster while a real human is still connecting. Their
	// eventual team/takeover state may consume one of these bots. Wait for the
	// same stable one-minute window used by the add-bot path.
	if(HasHumanClientConnecting())
	{
		LogMessage(
			"[RBS COOP] Surplus cleanup deferred: a real player is still connecting; waiting another %.0f seconds.",
			SURPLUS_BOT_CLEANUP_DELAY
		);

		StartSurplusBotCleanupTimer();
		return Plugin_Stop;
	}

	// The permanent one-minute watchdog now covers BOTH directions. Cancel any
	// duplicate event-driven add timer that reached the same settled roster.
	CancelSpareBotCheckTimer();

	if(g_bSurvivorAddInProgress)
	{
		LogMessage(
			"[RBS COOP] Roster watchdog: Survivor creation is already in progress; cleanup deferred to the next minute."
		);

		StartSurplusBotCleanupTimer();
		return Plugin_Stop;
	}

	// First run the exact same missing-bot logic used by the event-driven add
	// timer. If it needed to add/retry anything, do not remove bots in the same
	// reconciliation pass.
	if(TryEnsureSurvivorBotTarget())
	{
		StartSurplusBotCleanupTimer();
		return Plugin_Stop;
	}

	int survivorCount = CountSurvivorClients();
	int pureBotCount = CountPureSurvivorBots();

	LogMessage(
		"[RBS COOP] Pure-bot reconciliation: survivors=%d, pure_bots=%d, pure_target=%d, survivor_floor=%d.",
		survivorCount,
		pureBotCount,
		PURE_SURVIVOR_BOT_TARGET,
		SURVIVOR_PRUNE_FLOOR
	);

	// Pure bots are still the target, but pruning is only allowed when the
	// Survivor roster itself is above 4. Never reduce total Survivor bodies
	// below four just to reach the pure-bot target.
	if(pureBotCount <= PURE_SURVIVOR_BOT_TARGET
		|| survivorCount <= SURVIVOR_PRUNE_FLOOR)
	{
		LogMessage(
			"[RBS COOP] Pure-bot cleanup skipped: requires pure_bots>%d AND survivors>%d.",
			PURE_SURVIVOR_BOT_TARGET,
			SURVIVOR_PRUNE_FLOOR
		);

		StartSurplusBotCleanupTimer();
		return Plugin_Stop;
	}

	int pureExcess = pureBotCount - PURE_SURVIVOR_BOT_TARGET;
	int survivorExcess = survivorCount - SURVIVOR_PRUNE_FLOOR;
	int maxRemovals = pureExcess;

	if(survivorExcess < maxRemovals)
	{
		maxRemovals = survivorExcess;
	}

	LogMessage(
		"[RBS COOP] Pure-bot cleanup will remove %d bot(s): pure_excess=%d, survivor_excess=%d.",
		maxRemovals,
		pureExcess,
		survivorExcess
	);

	int removed = 0;
	for(int client = 1; client <= MaxClients && removed < maxRemovals; client++)
	{
		if(!IsPureSurvivorBot(client))
		{
			continue;
		}

		LogMessage(
			"[RBS COOP] Kick attempt %d/%d: client=%d userid=%d name=\"%N\".",
			removed + 1,
			maxRemovals,
			client,
			GetClientUserId(client),
			client
		);

		KickClient(client, "Removing surplus Survivor bot");
		removed++;
	}

	if(removed == 0)
	{
		LogMessage(
			"[RBS COOP] Pure-bot cleanup wanted removals, but found no eligible pure Survivor bot to kick."
		);
	}
	else
	{
		LogMessage(
			"[RBS COOP] Pure-bot cleanup issued %d KickClient request(s).",
			removed
		);
	}

	// Permanent watchdog: regardless of what happened, check the settled roster
	// again in one minute. Any relevant human connection/takeover before then
	// cancels this timer and restarts the full 60-second wait.
	StartSurplusBotCleanupTimer();
	return Plugin_Stop;
}

public Action Timer_CheckForSpareSurvivorBot(Handle timer)
{
	g_hSpareBotCheckTimer = null;

	if(g_bRoundEnding)
	{
		return Plugin_Stop;
	}

	int realPlayers = CountRealPlayersInGame();
	if(realPlayers < MIN_REAL_PLAYERS_FOR_RECONCILE)
	{
		LogMessage(
			"[RBS COOP] Spare-bot check inactive: %d/%d real players in game.",
			realPlayers,
			MIN_REAL_PLAYERS_FOR_RECONCILE
		);
		return Plugin_Stop;
	}

	// Add and remove operations use the same roster-settle rule. A human that
	// has connected but is not fully in-game yet can change the required bot
	// count, so do not mutate the Survivor roster underneath that transition.
	if(HasHumanClientConnecting())
	{
		LogMessage(
			"[RBS COOP] Spare-bot check deferred: a real player is still connecting; waiting another %.0f seconds.",
			SPARE_BOT_CHECK_DELAY
		);

		StartSpareBotCheckTimer();
		return Plugin_Stop;
	}

	if(g_bSurvivorAddInProgress)
	{
		return Plugin_Stop;
	}

	TryEnsureSurvivorBotTarget();
	return Plugin_Stop;
}

bool TryEnsureSurvivorBotTarget()
{
	if(g_bRoundEnding
		|| CountRealPlayersInGame() < MIN_REAL_PLAYERS_FOR_RECONCILE
		|| HasHumanClientConnecting())
	{
		return false;
	}

	// The sole roster invariant is exactly two completely unowned Survivor
	// bots. Idle/player-owned bots do not satisfy this target.
	int pureBotCount = CountPureSurvivorBots();
	if(pureBotCount >= PURE_SURVIVOR_BOT_TARGET)
	{
		return false;
	}

	int botsNeeded = PURE_SURVIVOR_BOT_TARGET - pureBotCount;

	LogMessage(
		"[RBS COOP] Missing pure-bot check: pure_bots=%d/%d; need %d bot(s).",
		pureBotCount,
		PURE_SURVIVOR_BOT_TARGET,
		botsNeeded
	);

	// Survivor helpers have priority over disposable AI infected when client
	// slots are exhausted. Only free exactly as many slots as this add needs.
	int connectedClients = GetClientCount(false);
	int freeSlots = MaxClients - connectedClients;
	int infectedSlotsNeeded = botsNeeded - freeSlots;

	if(infectedSlotsNeeded > 0)
	{
		LogMessage(
			"[RBS COOP] Need %d Survivor bot(s), but only %d/%d client slot(s) are free; trying to free %d infected-bot slot(s).",
			botsNeeded,
			freeSlots,
			MaxClients,
			infectedSlotsNeeded
		);

		int kicked = KickDisposableInfectedBots(infectedSlotsNeeded);

		if(kicked > 0)
		{
			LogMessage(
				"[RBS COOP] Issued %d infected-bot kick(s); retrying Survivor creation in %.1f second(s).",
				kicked,
				INFECTED_SLOT_RELEASE_RETRY_DELAY
			);

			// KickClient releases the slot asynchronously. The short retry uses
			// the existing add timer; the permanent watchdog remains a 60s backup.
			CancelSpareBotCheckTimer();
			g_hSpareBotCheckTimer = CreateTimer(
				INFECTED_SLOT_RELEASE_RETRY_DELAY,
				Timer_CheckForSpareSurvivorBot,
				_,
				TIMER_FLAG_NO_MAPCHANGE
			);
		}
		else
		{
			LogMessage(
				"[RBS COOP] Survivor creation blocked by client-slot pressure, but no disposable AI infected bot was available; retrying in %.0f seconds.",
				SPARE_BOT_CHECK_DELAY
			);

			StartSpareBotCheckTimer();
		}

		return true;
	}

	if(GetFeatureStatus(FeatureType_Native, "L4D2Direct_AddSurvivorBot") != FeatureStatus_Available)
	{
		LogMessage(
			"[RBS COOP] Missing-bot check cannot add: L4D2Direct_AddSurvivorBot is unavailable."
		);
		return true;
	}

	if(GetFeatureStatus(FeatureType_Native, "L4D_RespawnPlayer") != FeatureStatus_Available)
	{
		LogMessage(
			"[RBS COOP] Missing-bot check cannot add: L4D_RespawnPlayer is unavailable."
		);
		return true;
	}

	DataPack botSnapshot = new DataPack();

	// Snapshot ALL existing fake Survivor clients, including idle/player-owned
	// bots. That way the follow-up timer can identify only newly created bodies.
	int existingBotCount = CountSurvivorBots();

	botSnapshot.WriteCell(existingBotCount);
	botSnapshot.WriteCell(botsNeeded);

	for(int client = 1; client <= MaxClients; client++)
	{
		if(IsSurvivorBot(client))
		{
			botSnapshot.WriteCell(GetClientUserId(client));
		}
	}

	RaiseSurvivorLimitForNewBodies(botsNeeded);

	// Set this before issuing any native add so a simultaneous watchdog/add
	// timer cannot duplicate the same request.
	g_bSurvivorAddInProgress = true;

	LogMessage(
		"[RBS COOP] Creating %d Survivor bot(s) to restore the pure-bot target.",
		botsNeeded
	);

	for(int i = 0; i < botsNeeded; i++)
	{
		L4D2Direct_AddSurvivorBot(SurvivorCharacter_Random);
	}

	botSnapshot.WriteFloat(GetGameTime() + 5.0);
	CreateTimer(
		1.0,
		Timer_ReviveAddedSurvivorBot,
		botSnapshot,
		TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE
	);

	return true;
}

public Action Timer_ReviveAddedSurvivorBot(Handle timer, DataPack botSnapshot)
{
	if(g_bRoundEnding)
	{
		g_bSurvivorAddInProgress = false;
		return Plugin_Stop;
	}

	botSnapshot.Reset();

	int existingBotCount = botSnapshot.ReadCell();
	int expectedNewBots = botSnapshot.ReadCell();
	int existingBotUserIds[MAXPLAYERS + 1];

	for(int i = 0; i < existingBotCount; i++)
	{
		existingBotUserIds[i] = botSnapshot.ReadCell();
	}

	float deadline = botSnapshot.ReadFloat();
	int newBotsFound = 0;

	for(int client = 1; client <= MaxClients; client++)
	{
		if(!IsSurvivorBot(client))
		{
			continue;
		}

		int userid = GetClientUserId(client);
		bool existedBefore = false;

		for(int i = 0; i < existingBotCount; i++)
		{
			if(existingBotUserIds[i] == userid)
			{
				existedBefore = true;
				break;
			}
		}

		if(existedBefore)
		{
			continue;
		}

		newBotsFound++;

		// L4D2Direct_AddSurvivorBot can create a new body dead. Revive every
		// newly-created helper, not only the first one we find.
		if(!IsPlayerAlive(client))
		{
			L4D_RespawnPlayer(client, true);
		}
	}

	if(newBotsFound >= expectedNewBots)
	{
		g_bSurvivorAddInProgress = false;
		return Plugin_Stop;
	}

	// Bot creation can complete a little after the first callback. Retry for
	// a few seconds instead of abandoning valid late-created clients.
	if(GetGameTime() < deadline)
	{
		return Plugin_Continue;
	}

	g_bSurvivorAddInProgress = false;
	LogMessage(
		"[RBS COOP] Survivor creation follow-up expired: found %d/%d newly created bot(s).",
		newBotsFound,
		expectedNewBots
	);
	return Plugin_Stop;
}

bool IsDisposableInfectedBot(int client)
{
	return client > 0
		&& client <= MaxClients
		&& IsClientConnected(client)
		&& IsClientInGame(client)
		&& IsFakeClient(client)
		&& !IsClientInKickQueue(client)
		&& GetClientTeam(client) == TEAM_INFECTED;
}

int KickDisposableInfectedBots(int maxToKick)
{
	if(maxToKick <= 0)
	{
		return 0;
	}

	int kicked = 0;

	for(int client = 1; client <= MaxClients && kicked < maxToKick; client++)
	{
		if(!IsDisposableInfectedBot(client))
		{
			continue;
		}

		LogMessage(
			"[RBS COOP] Free-slot kick %d/%d: infected AI client=%d userid=%d name=\"%N\".",
			kicked + 1,
			maxToKick,
			client,
			GetClientUserId(client),
			client
		);

		KickClient(client, "Freeing slot for Survivor bot");
		kicked++;
	}

	return kicked;
}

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

// A "pure" bot has no real player idling through it. The
// m_humanSpectatorUserID netprop is how L4D2 associates an idle spectator
// with the Survivor bot carrying that player's character.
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

int CountSurvivorBots()
{
	int count = 0;

	for(int client = 1; client <= MaxClients; client++)
	{
		if(IsSurvivorBot(client))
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

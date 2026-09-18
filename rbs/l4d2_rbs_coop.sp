#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <left4dhooks>

#define PLUGIN_VERSION "1.05"
#define TEAM_SURVIVOR 2
#define MIN_HUMAN_PLAYERS 4
#define SPARE_BOT_CHECK_DELAY 60.0

public Plugin myinfo =
{
	name = "l4d2_rbs_coop",
	description = "",
	author = "ribs",
	version = PLUGIN_VERSION,
	url = ""
};

Handle g_hSpareBotCheckTimer = null;

public void OnPluginStart()
{
	HookEvent("bot_player_replace", Event_BotPlayerReplace);
}

public void OnMapEnd()
{
	CancelSpareBotCheckTimer();
}

public void OnPluginEnd()
{
	CancelSpareBotCheckTimer();
}

public void Event_BotPlayerReplace(Event event, const char[] name, bool dontBroadcast)
{
	int player = GetClientOfUserId(event.GetInt("player"));
	if(!IsRealPlayer(player))
	{
		return;
	}

	// The original four Survivor bodies cover the first four real players.
	// From the fourth takeover onward, verify that one unclaimed bot remains.
	if(CountRealPlayers() < MIN_HUMAN_PLAYERS)
	{
		return;
	}

	StartSpareBotCheckTimer();
}

void StartSpareBotCheckTimer()
{
	CancelSpareBotCheckTimer();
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

public Action Timer_CheckForSpareSurvivorBot(Handle timer)
{
	g_hSpareBotCheckTimer = null;

	if(CountRealPlayers() < MIN_HUMAN_PLAYERS)
	{
		return Plugin_Stop;
	}

	// Count actual fake Survivor clients instead of deriving bots by
	// subtracting all real players from the number of Survivor bodies.
	if(CountSurvivorBots() >= 2)
	{
		return Plugin_Stop;
	}

	if(GetClientCount(false) >= MaxClients)
	{
		return Plugin_Stop;
	}

	if(GetFeatureStatus(FeatureType_Native, "L4D2Direct_AddSurvivorBot") != FeatureStatus_Available)
	{
		return Plugin_Stop;
	}

	if(GetFeatureStatus(FeatureType_Native, "L4D_RespawnPlayer") != FeatureStatus_Available)
	{
		return Plugin_Stop;
	}

	DataPack botSnapshot = new DataPack();
	int existingBotCount = CountSurvivorBots();

	botSnapshot.WriteCell(existingBotCount);
	for(int client = 1; client <= MaxClients; client++)
	{
		if(IsSurvivorBot(client))
		{
			botSnapshot.WriteCell(GetClientUserId(client));
		}
	}

	// Give the Director room for one more Survivor body, then remember the
	// bots that already existed so the follow-up timer revives only the new one.
	RaiseSurvivorLimitForNewBody();
	L4D2Direct_AddSurvivorBot(SurvivorCharacter_Random);

	botSnapshot.WriteFloat(GetGameTime() + 5.0);
	CreateTimer(
		1.0,
		Timer_ReviveAddedSurvivorBot,
		botSnapshot,
		TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE
	);

	return Plugin_Stop;
}

public Action Timer_ReviveAddedSurvivorBot(Handle timer, DataPack botSnapshot)
{
	botSnapshot.Reset();

	int existingBotCount = botSnapshot.ReadCell();
	int existingBotUserIds[MAXPLAYERS + 1];

	for(int i = 0; i < existingBotCount; i++)
	{
		existingBotUserIds[i] = botSnapshot.ReadCell();
	}

	float deadline = botSnapshot.ReadFloat();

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

		// L4D2Direct_AddSurvivorBot can create the new body dead. The old
		// morecoop plugin explicitly revived that newly created client.
		if(!IsPlayerAlive(client))
		{
			L4D_RespawnPlayer(client, true);
		}

		return Plugin_Stop;
	}

	// Bot creation can complete a little after the first callback. Retry for
	// a few seconds instead of abandoning a valid late-created client.
	return GetGameTime() < deadline ? Plugin_Continue : Plugin_Stop;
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

int CountRealPlayers()
{
	int count = 0;

	for(int client = 1; client <= MaxClients; client++)
	{
		if(IsClientConnected(client)
			&& IsClientInGame(client)
			&& !IsClientBot(client))
		{
			count++;
		}
	}

	return count;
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
			&& GetClientTeam(client) == TEAM_SURVIVOR)
		{
			count++;
		}
	}

	return count;
}

void RaiseSurvivorLimitForNewBody()
{
	ConVar survivorLimit = FindConVar("survivor_limit");
	if(survivorLimit == null)
	{
		return;
	}

	int requiredLimit = CountSurvivorClients() + 1;
	if(requiredLimit <= survivorLimit.IntValue)
	{
		return;
	}

	SetConVarBounds(survivorLimit, ConVarBound_Upper, true, float(requiredLimit));
	survivorLimit.IntValue = requiredLimit;
}

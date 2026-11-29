#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <left4dhooks>

#define PLUGIN_VERSION "1.17"

#define TEAM_SURVIVOR 2
#define MAX_SURVIVORS 8

#define FIRST_PLAYER_DELAY 1.0
#define FIRST_BOT_DELAY 0.10
#define NEXT_BOT_DELAY 0.15
#define BOT_POLL_DELAY 0.05
#define BOT_CREATE_TIMEOUT 2.0
#define START_MEDKIT_COUNT 4
#define START_MEDKIT_Z_OFFSET 10.0
#define MEDKIT_RETRY_DELAY 0.10

public Plugin myinfo =
{
	name = "l4d2_rbs_c8p",
	description = "Creates survivor bots until 8 survivors exist when first player joins",
	author = "ribs",
	version = PLUGIN_VERSION,
	url = ""
};

Handle g_hStartTimer = null;
Handle g_hFillTimer = null;
Handle g_hMedkitTimer = null;
bool g_bStarted = false;
bool g_bMedkitsSpawned = false;

public void OnPluginStart()
{
	HookEvent("round_start", Event_RoundStart);
}

public void OnMapStart()
{
	StopStartTimer();
	StopFillTimer();
	StopMedkitTimer();
	g_bStarted = false;
	g_bMedkitsSpawned = false;
}

public void OnMapEnd()
{
	StopStartTimer();
	StopFillTimer();
	StopMedkitTimer();
}

public void OnClientPutInServer(int client)
{
	if(g_bStarted || IsFakeClient(client))
	{
		return;
	}

	ScheduleStartFill(FIRST_PLAYER_DELAY);
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	if(!g_bStarted && CountSurvivorClients() < MAX_SURVIVORS)
	{
		ScheduleStartFill(FIRST_PLAYER_DELAY);
	}
}

void ScheduleStartFill(float delay)
{
	if(g_bStarted || g_hStartTimer != null)
	{
		return;
	}

	g_hStartTimer = CreateTimer(
		delay,
		Timer_StartFill,
		_,
		TIMER_FLAG_NO_MAPCHANGE
	);
}

void StopStartTimer()
{
	if(g_hStartTimer != null)
	{
		delete g_hStartTimer;
		g_hStartTimer = null;
	}
}

public Action Timer_StartFill(Handle timer)
{
	g_hStartTimer = null;

	if(g_bStarted)
	{
		return Plugin_Stop;
	}

	// Start filling immediately. The medkits are intentionally spawned only
	// after the survivor team has actually reached MAX_SURVIVORS.
	g_bStarted = true;
	StartFillTimer();

	return Plugin_Stop;
}

void TrySpawnStartingMedkits()
{
	if(g_bMedkitsSpawned)
	{
		return;
	}

	// Never spawn the extra medkits until the survivor fill is complete.
	if(CountSurvivorClients() < MAX_SURVIVORS)
	{
		return;
	}

	int survivor = FindAnySurvivor();
	if(survivor == 0)
	{
		ScheduleMedkitRetry();
		return;
	}

	float origin[3];
	GetClientAbsOrigin(survivor, origin);
	origin[2] += START_MEDKIT_Z_OFFSET;

	if(!SpawnStartingMedkits(origin))
	{
		ScheduleMedkitRetry();
		return;
	}

	g_bMedkitsSpawned = true;
	StopMedkitTimer();
	LogMessage("Starting medkits: spawned %d kits at survivor %N after survivor fill reached %d.", START_MEDKIT_COUNT, survivor, MAX_SURVIVORS);
}

void ScheduleMedkitRetry()
{
	if(g_bMedkitsSpawned || g_hMedkitTimer != null)
	{
		return;
	}

	g_hMedkitTimer = CreateTimer(
		MEDKIT_RETRY_DELAY,
		Timer_RetryMedkits,
		_,
		TIMER_FLAG_NO_MAPCHANGE
	);
}

void StopMedkitTimer()
{
	if(g_hMedkitTimer != null)
	{
		delete g_hMedkitTimer;
		g_hMedkitTimer = null;
	}
}

public Action Timer_RetryMedkits(Handle timer)
{
	g_hMedkitTimer = null;
	TrySpawnStartingMedkits();
	return Plugin_Stop;
}

bool SpawnStartingMedkits(float origin[3])
{
	int spawned[START_MEDKIT_COUNT];
	int created = 0;

	// Put them around the same survivor spawn point instead of stacking four
	// physics pickups at exactly the same coordinates.
	static const float offsets[4][2] =
	{
		{ 20.0,  20.0 },
		{ 20.0, -20.0 },
		{-20.0,  20.0 },
		{-20.0, -20.0 }
	};

	for(int i = 0; i < START_MEDKIT_COUNT; i++)
	{
		float itemOrigin[3];
		itemOrigin[0] = origin[0] + offsets[i][0];
		itemOrigin[1] = origin[1] + offsets[i][1];
		itemOrigin[2] = origin[2];

		int entity = SpawnWorldItem("weapon_first_aid_kit", itemOrigin);
		if(entity == -1)
		{
			// Roll back a partial set so a retry can never duplicate kits.
			for(int j = 0; j < created; j++)
			{
				if(IsValidEntity(spawned[j]))
				{
					AcceptEntityInput(spawned[j], "Kill");
				}
			}

			LogError("Starting medkits: failed after creating %d/%d; retrying.", created, START_MEDKIT_COUNT);
			return false;
		}

		spawned[created++] = entity;
	}

	return true;
}

int FindAnySurvivor()
{
	// Prefer a living survivor so the pickup location is guaranteed to be useful.
	for(int client = 1; client <= MaxClients; client++)
	{
		if(IsClientInGame(client)
			&& GetClientTeam(client) == TEAM_SURVIVOR
			&& IsPlayerAlive(client))
		{
			return client;
		}
	}

	// Fallback to any in-game survivor if none are currently alive.
	for(int client = 1; client <= MaxClients; client++)
	{
		if(IsClientInGame(client)
			&& GetClientTeam(client) == TEAM_SURVIVOR)
		{
			return client;
		}
	}

	return 0;
}

int SpawnWorldItem(const char[] classname, float origin[3])
{
	int entity = CreateEntityByName(classname);

	if(entity == -1)
	{
		return -1;
	}

	DispatchKeyValue(entity, "spawn_without_director", "1");
	DispatchKeyValue(entity, "solid", "6");

	TeleportEntity(entity, origin, NULL_VECTOR, NULL_VECTOR);

	if(!DispatchSpawn(entity))
	{
		AcceptEntityInput(entity, "Kill");
		return -1;
	}

	return entity;
}

void StartFillTimer()
{
	ScheduleNextBot(FIRST_BOT_DELAY);
}

void ScheduleNextBot(float delay)
{
	StopFillTimer();

	if(CountSurvivorClients() >= MAX_SURVIVORS)
	{
		TrySpawnStartingMedkits();
		return;
	}

	g_hFillTimer = CreateTimer(
		delay,
		Timer_FillSurvivors,
		_,
		TIMER_FLAG_NO_MAPCHANGE
	);
}

void StopFillTimer()
{
	if(g_hFillTimer != null)
	{
		delete g_hFillTimer;
		g_hFillTimer = null;
	}
}

public Action Timer_FillSurvivors(Handle timer)
{
	// This is a one-shot timer. Do not request another bot until this one
	// has actually appeared (or its short timeout expires).
	g_hFillTimer = null;

	if(CountSurvivorClients() >= MAX_SURVIVORS)
	{
		TrySpawnStartingMedkits();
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

	DataPack snapshot = new DataPack();

	int oldBots = CountSurvivorBots();
	snapshot.WriteCell(oldBots);

	for(int client = 1; client <= MaxClients; client++)
	{
		if(IsSurvivorBot(client))
		{
			snapshot.WriteCell(GetClientUserId(client));
		}
	}

	RaiseSurvivorLimitForNewBody();

	L4D2Direct_AddSurvivorBot(SurvivorCharacter_Random);

	snapshot.WriteFloat(GetGameTime() + BOT_CREATE_TIMEOUT);

	CreateTimer(
		BOT_POLL_DELAY,
		Timer_ReviveAddedBot,
		snapshot,
		TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE
	);

	return Plugin_Stop;
}

public Action Timer_ReviveAddedBot(Handle timer, DataPack snapshot)
{
	snapshot.Reset();

	int oldBots = snapshot.ReadCell();
	int oldBotIds[MAXPLAYERS + 1];

	for(int i = 0; i < oldBots; i++)
	{
		oldBotIds[i] = snapshot.ReadCell();
	}

	float deadline = snapshot.ReadFloat();

	for(int client = 1; client <= MaxClients; client++)
	{
		if(!IsSurvivorBot(client))
		{
			continue;
		}

		bool existed = false;
		int userid = GetClientUserId(client);

		for(int i = 0; i < oldBots; i++)
		{
			if(oldBotIds[i] == userid)
			{
				existed = true;
				break;
			}
		}

		if(existed)
		{
			continue;
		}

		if(!IsPlayerAlive(client))
		{
			L4D_RespawnPlayer(client, true);
		}

		// The new body exists and is ready. Only now request the next one.
		ScheduleNextBot(NEXT_BOT_DELAY);
		return Plugin_Stop;
	}

	if(GetGameTime() < deadline)
	{
		return Plugin_Continue;
	}

	// The create request did not materialize in time. Retry serially instead
	// of stacking another spawn request on top of a pending one.
	ScheduleNextBot(NEXT_BOT_DELAY);
	return Plugin_Stop;
}

void RaiseSurvivorLimitForNewBody()
{
	ConVar survivorLimit = FindConVar("survivor_limit");

	if(survivorLimit == null)
	{
		return;
	}

	int requiredLimit = CountSurvivorClients() + 1;

	if(requiredLimit > survivorLimit.IntValue)
	{
		SetConVarBounds(survivorLimit, ConVarBound_Upper, true, float(requiredLimit));
		survivorLimit.IntValue = requiredLimit;
	}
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

bool IsSurvivorBot(int client)
{
	return client > 0
		&& client <= MaxClients
		&& IsClientConnected(client)
		&& IsClientInGame(client)
		&& IsFakeClient(client)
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

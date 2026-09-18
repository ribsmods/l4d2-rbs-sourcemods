#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <left4dhooks>

#define PLUGIN_VERSION "1.13"

#define TEAM_SURVIVOR 2
#define MAX_SURVIVORS 8

#define FIRST_PLAYER_DELAY 5.0
#define ADD_DELAY 1.0
#define START_MEDKIT_COUNT 4
#define START_MEDKIT_Z_OFFSET 10.0

public Plugin myinfo =
{
	name = "l4d2_rbs_c8p",
	description = "Creates survivor bots until 8 survivors exist when first player joins",
	author = "ribs",
	version = PLUGIN_VERSION,
	url = ""
};

Handle g_hFillTimer = null;
bool g_bStarted = false;

public void OnPluginStart()
{
	HookEvent("round_start", Event_RoundStart);
}

public void OnMapStart()
{
	StopFillTimer();
	g_bStarted = false;
}

public void OnMapEnd()
{
	StopFillTimer();
}

public void OnClientPutInServer(int client)
{
	if(g_bStarted || IsFakeClient(client))
	{
		return;
	}

	CreateTimer(FIRST_PLAYER_DELAY, Timer_StartFill, _, TIMER_FLAG_NO_MAPCHANGE);
}

public Action Timer_StartFill(Handle timer)
{
	if(g_bStarted)
	{
		return Plugin_Stop;
	}

	g_bStarted = true;
	SpawnStartingMedkits();
	StartFillTimer();

	return Plugin_Stop;
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	if(!g_bStarted && CountSurvivorClients() < MAX_SURVIVORS)
	{
		CreateTimer(FIRST_PLAYER_DELAY, Timer_StartFill, _, TIMER_FLAG_NO_MAPCHANGE);
	}
}

void SpawnStartingMedkits()
{
	int survivor = FindAnySurvivor();

	if(survivor == 0)
	{
		LogError("Unable to spawn starting medkits: no survivor position is available.");
		return;
	}

	float origin[3];
	GetClientAbsOrigin(survivor, origin);
	origin[2] += START_MEDKIT_Z_OFFSET;

	for(int i = 0; i < START_MEDKIT_COUNT; i++)
	{
		SpawnWorldItem("weapon_first_aid_kit", origin);
	}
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

bool SpawnWorldItem(const char[] classname, float origin[3])
{
	int entity = CreateEntityByName(classname);

	if(entity == -1)
	{
		return false;
	}

	DispatchKeyValue(entity, "spawn_without_director", "1");
	DispatchKeyValue(entity, "solid", "6");

	TeleportEntity(entity, origin, NULL_VECTOR, NULL_VECTOR);

	if(!DispatchSpawn(entity))
	{
		AcceptEntityInput(entity, "Kill");
		return false;
	}

	return true;
}

void StartFillTimer()
{
	StopFillTimer();

	g_hFillTimer = CreateTimer(
		ADD_DELAY,
		Timer_FillSurvivors,
		_,
		TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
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
	if(CountSurvivorClients() >= MAX_SURVIVORS)
	{
		g_hFillTimer = null;
		return Plugin_Stop;
	}

	if(GetFeatureStatus(FeatureType_Native, "L4D2Direct_AddSurvivorBot") != FeatureStatus_Available)
	{
		g_hFillTimer = null;
		return Plugin_Stop;
	}

	if(GetFeatureStatus(FeatureType_Native, "L4D_RespawnPlayer") != FeatureStatus_Available)
	{
		g_hFillTimer = null;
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

	snapshot.WriteFloat(GetGameTime() + 5.0);

	CreateTimer(
		1.0,
		Timer_ReviveAddedBot,
		snapshot,
		TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE
	);

	return Plugin_Continue;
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

		return Plugin_Stop;
	}

	return GetGameTime() < deadline ? Plugin_Continue : Plugin_Stop;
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

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>

#define PLUGIN_VERSION "1.09"
#define TEAM_INFECTED 3

#define ZOMBIECLASS_SMOKER  1
#define ZOMBIECLASS_BOOMER  2
#define ZOMBIECLASS_HUNTER  3
#define ZOMBIECLASS_SPITTER 4
#define ZOMBIECLASS_JOCKEY  5
#define ZOMBIECLASS_CHARGER 6
#define ZOMBIECLASS_TANK    8

#define RAGDOLL_FADE_DELAY       60.0
#define RAGDOLL_CAPTURE_ATTEMPTS 5
#define RAGDOLL_FADER_SIZE       160.0
#define MAX_TRACKED_ENTITIES     2049

int g_iScheduledRagdollRef[MAX_TRACKED_ENTITIES];
int g_iFadeGeneration = 0;

public Plugin myinfo =
{
	name = "l4d2_rbs_ragdoll",
	description = "",
	author = "ribs",
	version = PLUGIN_VERSION,
	url = ""
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
	if(GetEngineVersion() != Engine_Left4Dead2)
	{
		strcopy(error, errMax, "This plugin only supports Left 4 Dead 2.");
		return APLRes_SilentFailure;
	}

	return APLRes_Success;
}

public void OnPluginStart()
{
	HookEvent("player_death", Event_PlayerDeath, EventHookMode_Pre);
	HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
}

public void OnMapStart()
{
	g_iFadeGeneration++;
	ClearScheduledRagdolls();
}

public void OnMapEnd()
{
	ClearScheduledRagdolls();
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	g_iFadeGeneration++;
	ClearScheduledRagdolls();
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
	int userid = event.GetInt("userid");
	int victim = GetClientOfUserId(userid);

	if(!IsFadeTargetInfected(victim))
	{
		return;
	}

	float deathPosition[3];
	GetClientAbsOrigin(victim, deathPosition);

	int ragdoll = GetClientRagdoll(victim);
	if(ragdoll != -1)
	{
		ScheduleRagdollFade(ragdoll, deathPosition);
		return;
	}

	DataPack pack = new DataPack();
	pack.WriteCell(userid);
	pack.WriteCell(0);
	pack.WriteFloat(deathPosition[0]);
	pack.WriteFloat(deathPosition[1]);
	pack.WriteFloat(deathPosition[2]);
	RequestFrame(Frame_CaptureRagdoll, pack);
}

public void Frame_CaptureRagdoll(any data)
{
	DataPack pack = view_as<DataPack>(data);
	pack.Reset();

	int userid = pack.ReadCell();
	int attempts = pack.ReadCell();

	float deathPosition[3];
	deathPosition[0] = pack.ReadFloat();
	deathPosition[1] = pack.ReadFloat();
	deathPosition[2] = pack.ReadFloat();

	int victim = GetClientOfUserId(userid);
	int ragdoll = GetClientRagdoll(victim);

	if(ragdoll != -1)
	{
		ScheduleRagdollFade(ragdoll, deathPosition);
		delete pack;
		return;
	}

	attempts++;
	if(attempts >= RAGDOLL_CAPTURE_ATTEMPTS)
	{
		ScheduleRagdollFade(-1, deathPosition);
		delete pack;
		return;
	}

	pack.Reset();
	pack.WriteCell(userid);
	pack.WriteCell(attempts);
	pack.WriteFloat(deathPosition[0]);
	pack.WriteFloat(deathPosition[1]);
	pack.WriteFloat(deathPosition[2]);
	RequestFrame(Frame_CaptureRagdoll, pack);
}

void ScheduleRagdollFade(int entity, const float fallbackPosition[3])
{
	int entityRef = 0;
	float position[3];
	position[0] = fallbackPosition[0];
	position[1] = fallbackPosition[1];
	position[2] = fallbackPosition[2];

	if(IsValidNonClientEntity(entity))
	{
		entityRef = EntIndexToEntRef(entity);

		if(IsRagdollFadeScheduled(entity, entityRef))
		{
			return;
		}

		MarkRagdollFadeScheduled(entity, entityRef);
		GetEntPropVector(entity, Prop_Data, "m_vecOrigin", position);
	}

	DataPack pack;
	CreateDataTimer(RAGDOLL_FADE_DELAY, Timer_FadeRagdoll, pack, TIMER_FLAG_NO_MAPCHANGE);
	pack.WriteCell(g_iFadeGeneration);
	pack.WriteCell(entityRef);
	pack.WriteFloat(position[0]);
	pack.WriteFloat(position[1]);
	pack.WriteFloat(position[2]);
}

public Action Timer_FadeRagdoll(Handle timer, DataPack pack)
{
	pack.Reset();

	int fadeGeneration = pack.ReadCell();
	int entityRef = pack.ReadCell();

	if(fadeGeneration != g_iFadeGeneration)
	{
		return Plugin_Stop;
	}

	float position[3];
	position[0] = pack.ReadFloat();
	position[1] = pack.ReadFloat();
	position[2] = pack.ReadFloat();

	int entity = INVALID_ENT_REFERENCE;
	if(entityRef != 0)
	{
		entity = EntRefToEntIndex(entityRef);
		ClearScheduledRagdoll(entityRef, entity);
	}

	FadeRagdoll(entity, position);
	return Plugin_Stop;
}

void FadeRagdoll(int entity, const float fallbackPosition[3])
{
	float position[3];
	position[0] = fallbackPosition[0];
	position[1] = fallbackPosition[1];
	position[2] = fallbackPosition[2];

	if(IsValidNonClientEntity(entity))
	{
		GetEntPropVector(entity, Prop_Data, "m_vecOrigin", position);
	}

	PulseRagdollFader(position);

	if(IsValidNonClientEntity(entity))
	{
		SetVariantString("OnUser1 !self:Kill::0.5:-1");
		AcceptEntityInput(entity, "AddOutput");
		AcceptEntityInput(entity, "FireUser1");
	}
}

bool IsRagdollFadeScheduled(int entity, int entityRef)
{
	return entity > MaxClients
		&& entity < MAX_TRACKED_ENTITIES
		&& g_iScheduledRagdollRef[entity] == entityRef;
}

void MarkRagdollFadeScheduled(int entity, int entityRef)
{
	if(entity > MaxClients && entity < MAX_TRACKED_ENTITIES)
	{
		g_iScheduledRagdollRef[entity] = entityRef;
	}
}

void ClearScheduledRagdoll(int entityRef, int entity)
{
	if(entity > MaxClients
		&& entity < MAX_TRACKED_ENTITIES
		&& g_iScheduledRagdollRef[entity] == entityRef)
	{
		g_iScheduledRagdollRef[entity] = 0;
		return;
	}

	for(int index = MaxClients + 1; index < MAX_TRACKED_ENTITIES; index++)
	{
		if(g_iScheduledRagdollRef[index] == entityRef)
		{
			g_iScheduledRagdollRef[index] = 0;
			return;
		}
	}
}

void ClearScheduledRagdolls()
{
	for(int entity = 0; entity < MAX_TRACKED_ENTITIES; entity++)
	{
		g_iScheduledRagdollRef[entity] = 0;
	}
}

void PulseRagdollFader(const float position[3])
{
	int fader = CreateEntityByName("func_ragdoll_fader");
	if(fader == -1)
	{
		return;
	}

	float mins[3] =
	{
		-RAGDOLL_FADER_SIZE,
		-RAGDOLL_FADER_SIZE,
		-RAGDOLL_FADER_SIZE
	};

	float maxs[3] =
	{
		RAGDOLL_FADER_SIZE,
		RAGDOLL_FADER_SIZE,
		RAGDOLL_FADER_SIZE
	};

	TeleportEntity(fader, position, NULL_VECTOR, NULL_VECTOR);
	DispatchSpawn(fader);

	SetEntPropVector(fader, Prop_Send, "m_vecMins", mins);
	SetEntPropVector(fader, Prop_Send, "m_vecMaxs", maxs);
	SetEntProp(fader, Prop_Send, "m_nSolidType", 2);

	SetVariantString("OnUser1 !self:Kill::0.2:-1");
	AcceptEntityInput(fader, "AddOutput");
	AcceptEntityInput(fader, "FireUser1");
}

int GetClientRagdoll(int client)
{
	if(!IsValidClient(client) || !HasEntProp(client, Prop_Send, "m_hRagdoll"))
	{
		return -1;
	}

	int ragdoll = GetEntPropEnt(client, Prop_Send, "m_hRagdoll");
	if(!IsValidNonClientEntity(ragdoll))
	{
		return -1;
	}

	return ragdoll;
}

bool IsFadeTargetInfected(int client)
{
	if(!IsInfectedClient(client) || !HasEntProp(client, Prop_Send, "m_zombieClass"))
	{
		return false;
	}

	int zombieClass = GetEntProp(client, Prop_Send, "m_zombieClass");
	return zombieClass == ZOMBIECLASS_SMOKER
		|| zombieClass == ZOMBIECLASS_BOOMER
		|| zombieClass == ZOMBIECLASS_HUNTER
		|| zombieClass == ZOMBIECLASS_SPITTER
		|| zombieClass == ZOMBIECLASS_JOCKEY
		|| zombieClass == ZOMBIECLASS_CHARGER
		|| zombieClass == ZOMBIECLASS_TANK;
}

bool IsInfectedClient(int client)
{
	return IsValidClient(client)
		&& GetClientTeam(client) == TEAM_INFECTED;
}

bool IsValidClient(int client)
{
	return client > 0
		&& client <= MaxClients
		&& IsClientInGame(client);
}

bool IsValidNonClientEntity(int entity)
{
	return entity > MaxClients
		&& IsValidEntity(entity);
}

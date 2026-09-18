#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>

#define PLUGIN_VERSION "1.26"
#define TEAM_SURVIVOR 2
#define TEAM_INFECTED 3

// Survivor death ragdoll physics.
// The engine-provided damage force is multiplied directly; no fixed launch vector.
#define RAGDOLL_FORCE_MULTIPLIER          1.0
#define SURVIVOR_IMPACT_CACHE_MAX_AGE     1.0
#define SURVIVOR_DEATH_MATCH_MAX_DISTANCE 256.0
#define SURVIVOR_DEATH_MODEL_WAIT          0.050
#define SURVIVOR_FALLBACK_ROOT_HEIGHT      48.0
#define COLLISION_GROUP_DEBRIS             1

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
bool g_bDebug = false;
Handle g_hApplyAbsVelocityImpulse = null;

float g_fLastDamageForce[MAXPLAYERS + 1][3];
float g_fLastDamagePosition[MAXPLAYERS + 1][3];
float g_fLastVictimVelocity[MAXPLAYERS + 1][3];
float g_fLastDamageTime[MAXPLAYERS + 1];
float g_fLastReplacementTime[MAXPLAYERS + 1];
int g_iLastDamageType[MAXPLAYERS + 1];
int g_iLastForceBone[MAXPLAYERS + 1];

bool g_bPendingSurvivorDeath[MAXPLAYERS + 1];
int g_iPendingDeathUserId[MAXPLAYERS + 1];
float g_fPendingDeathTime[MAXPLAYERS + 1];
float g_fPendingDeathOrigin[MAXPLAYERS + 1][3];


public Plugin myinfo =
{
	name = "l4d2_rbs_ragdoll",
	author = "ribs",
	description = "",
	version = PLUGIN_VERSION,
	url = ""
};

public Action Command_RagdollDebug(int client, int args);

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
	RegAdminCmd(
		"l4d2_rbs_ragdoll",
		Command_RagdollDebug,
		ADMFLAG_ROOT,
		"Toggle RBS ragdoll debug output."
	);

	HookEvent("player_death", Event_PlayerDeath, EventHookMode_Pre);
	HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);

	GameData gameData = new GameData("l4d2_rbs_ragdoll");
	if (gameData == null)
	{
		SetFailState("Unable to load gamedata: l4d2_rbs_ragdoll.txt");
	}

	StartPrepSDKCall(SDKCall_Entity);
	if (!PrepSDKCall_SetFromConf(gameData, SDKConf_Signature, "ApplyAbsVelocityImpulse"))
	{
		delete gameData;
		SetFailState("Unable to find ApplyAbsVelocityImpulse signature in l4d2_rbs_ragdoll.txt");
	}
	PrepSDKCall_AddParameter(SDKType_Vector, SDKPass_ByRef);
	g_hApplyAbsVelocityImpulse = EndPrepSDKCall();
	delete gameData;

	if (g_hApplyAbsVelocityImpulse == null)
	{
		SetFailState("Unable to prepare ApplyAbsVelocityImpulse SDKCall.");
	}

	DebugLog("ApplyAbsVelocityImpulse SDKCall prepared successfully.");

	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client))
		{
			SDKHook(client, SDKHook_OnTakeDamage, OnSurvivorTakeDamage);
		}
	}
}

public void OnClientPutInServer(int client)
{
	ResetSurvivorImpactState(client);
	SDKHook(client, SDKHook_OnTakeDamage, OnSurvivorTakeDamage);
}

public void OnClientDisconnect(int client)
{
	ResetSurvivorImpactState(client);
}

public void OnMapStart()
{
	g_iFadeGeneration++;
	ClearScheduledRagdolls();
	ClearSurvivorImpactState();
}

public void OnMapEnd()
{
	ClearScheduledRagdolls();
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	g_iFadeGeneration++;
	ClearScheduledRagdolls();
	ClearSurvivorImpactState();
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
	int userid = event.GetInt("userid");
	int victim = GetClientOfUserId(userid);

	// Survivor replacement is normally created from survivor_death_model in
	// SpawnPostDeathModel so the prop_ragdoll can inherit the game's actual
	// death/collapse pose. A one-frame client fallback covers deaths where no
	// death model is produced.
	if (IsValidClient(victim) && GetClientTeam(victim) == TEAM_SURVIVOR)
	{
		if ((GetGameTime() - g_fLastReplacementTime[victim]) > 0.25)
		{
			g_bPendingSurvivorDeath[victim] = true;
			g_iPendingDeathUserId[victim] = userid;
			g_fPendingDeathTime[victim] = GetGameTime();
			GetClientAbsOrigin(victim, g_fPendingDeathOrigin[victim]);
			RequestFrame(Frame_CreateSurvivorRagdollFallback, userid);
		}
		return;
	}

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


public void OnEntityCreated(int entity, const char[] classname)
{
	if (strcmp(classname, "survivor_death_model", false) == 0)
	{
		SDKHook(entity, SDKHook_SpawnPost, SpawnPostDeathModel);
	}
	
	if(StrEqual(classname, "weapon_defibrillator_spawn") || StrEqual(classname, "weapon_defibrillator"))
	{
		SDKHook(entity, SDKHook_SpawnPost, OnDefibSpawn);
	}
}


public void OnDefibSpawn(int entity)
{
	if(IsValidEntity(entity))
	{
		AcceptEntityInput(entity, "Kill");
	}
}

void SpawnPostDeathModel(int entity)
{
	if (!IsValidEntity(entity))
	{
		return;
	}

	SDKUnhook(entity, SDKHook_SpawnPost, SpawnPostDeathModel);

	// Never leave the stock survivor corpse visible. We keep it alive only long
	// enough to use its already-computed death pose as the ragdoll pose donor.
	SetEntityRenderMode(entity, RENDER_NONE);
	SetEntityRenderColor(entity, 255, 255, 255, 0);

	int client = FindSurvivorForDeathModel(entity);
	if (client > 0)
	{
		g_bPendingSurvivorDeath[client] = false;
		CreateSurvivorRagdoll(entity, client);
	}

	AcceptEntityInput(entity, "Kill");
}

public Action OnSurvivorTakeDamage(
	int victim,
	int &attacker,
	int &inflictor,
	float &damage,
	int &damagetype,
	int &weapon,
	float damageForce[3],
	float damagePosition[3]
)
{
	if (!IsValidClient(victim) || GetClientTeam(victim) != TEAM_SURVIVOR)
	{
		return Plugin_Continue;
	}

	g_fLastDamageTime[victim] = GetGameTime();
	g_iLastDamageType[victim] = damagetype;

	g_fLastDamagePosition[victim][0] = damagePosition[0];
	g_fLastDamagePosition[victim][1] = damagePosition[1];
	g_fLastDamagePosition[victim][2] = damagePosition[2];

	if (HasEntProp(victim, Prop_Data, "m_vecAbsVelocity"))
	{
		GetEntPropVector(victim, Prop_Data, "m_vecAbsVelocity", g_fLastVictimVelocity[victim]);
	}
	else
	{
		g_fLastVictimVelocity[victim][0] = 0.0;
		g_fLastVictimVelocity[victim][1] = 0.0;
		g_fLastVictimVelocity[victim][2] = 0.0;
	}

	if (HasEntProp(victim, Prop_Send, "m_nForceBone"))
	{
		g_iLastForceBone[victim] = GetEntProp(victim, Prop_Send, "m_nForceBone");
	}

	if (damagetype & DMG_FALL)
	{
		// Fall damage often has no useful damageForce. Preserve the real falling
		// velocity; CreateSurvivorRagdoll reflects negative Z upward before launch.
		g_fLastDamageForce[victim][0] = 0.0;
		g_fLastDamageForce[victim][1] = 0.0;
		g_fLastDamageForce[victim][2] = 0.0;

		if (HasEntProp(victim, Prop_Send, "m_flFallVelocity"))
		{
			float fallVelocity = GetEntPropFloat(victim, Prop_Send, "m_flFallVelocity");
			if (fallVelocity > FloatAbs(g_fLastVictimVelocity[victim][2]))
			{
				g_fLastVictimVelocity[victim][2] = -fallVelocity;
			}
		}
	}
	else
	{
		// This vector already contains both direction and magnitude from the
		// engine's damage calculation. Shotguns, explosions, Tank hits, etc.
		// therefore keep their own characteristic push instead of a fake fixed
		// attacker-to-victim launch vector.
		g_fLastDamageForce[victim][0] = damageForce[0];
		g_fLastDamageForce[victim][1] = damageForce[1];
		g_fLastDamageForce[victim][2] = damageForce[2];
	}

	return Plugin_Continue;
}

public void Frame_CreateSurvivorRagdollFallback(any userid)
{
	int client = GetClientOfUserId(userid);
	if (!IsValidClient(client)
		|| GetClientTeam(client) != TEAM_SURVIVOR
		|| !g_bPendingSurvivorDeath[client]
		|| g_iPendingDeathUserId[client] != userid)
	{
		return;
	}

	// Give the game's survivor_death_model a few frames to reach SpawnPost.
	// The death model is the preferred pose/root donor; falling back too early
	// means using the player origin, which is located at the survivor's feet.
	if ((GetGameTime() - g_fPendingDeathTime[client]) < SURVIVOR_DEATH_MODEL_WAIT)
	{
		RequestFrame(Frame_CreateSurvivorRagdollFallback, userid);
		return;
	}

	g_bPendingSurvivorDeath[client] = false;

	// No survivor_death_model arrived in the grace period. Use the dead player
	// as the pose source; CreateSurvivorRagdoll will align its ragdoll root to
	// floor + SURVIVOR_FALLBACK_ROOT_HEIGHT instead of spawning at foot level.
	CreateSurvivorRagdoll(client, client);
}

int FindSurvivorForDeathModel(int deathModel)
{
	if (!IsValidEntity(deathModel))
	{
		return 0;
	}

	float bodyPos[3];
	GetEntPropVector(deathModel, Prop_Data, "m_vecAbsOrigin", bodyPos);

	int targetCharacter = -1;
	if (HasEntProp(deathModel, Prop_Send, "m_nCharacterType"))
	{
		targetCharacter = GetEntProp(deathModel, Prop_Send, "m_nCharacterType");
	}

	int bestClient = 0;
	float bestDistance = SURVIVOR_DEATH_MATCH_MAX_DISTANCE;
	float now = GetGameTime();

	// Prefer the player_death event we are explicitly waiting for.
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsValidClient(client)
			|| GetClientTeam(client) != TEAM_SURVIVOR
			|| !g_bPendingSurvivorDeath[client])
		{
			continue;
		}

		if (targetCharacter >= 0
			&& HasEntProp(client, Prop_Send, "m_survivorCharacter")
			&& GetEntProp(client, Prop_Send, "m_survivorCharacter") != targetCharacter)
		{
			continue;
		}

		float distance = GetVectorDistance(bodyPos, g_fPendingDeathOrigin[client]);
		if (distance < bestDistance)
		{
			bestDistance = distance;
			bestClient = client;
		}
	}

	if (bestClient > 0)
	{
		return bestClient;
	}

	// The game can create the death model before the player_death forward reaches
	// SourceMod. In that ordering, use the recently damaged dead survivor.
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsValidClient(client)
			|| GetClientTeam(client) != TEAM_SURVIVOR
			|| IsPlayerAlive(client)
			|| (now - g_fLastDamageTime[client]) > SURVIVOR_IMPACT_CACHE_MAX_AGE
			|| (now - g_fLastReplacementTime[client]) < 0.25)
		{
			continue;
		}

		if (targetCharacter >= 0
			&& HasEntProp(client, Prop_Send, "m_survivorCharacter")
			&& GetEntProp(client, Prop_Send, "m_survivorCharacter") != targetCharacter)
		{
			continue;
		}

		float clientPos[3];
		GetClientAbsOrigin(client, clientPos);

		float distance = GetVectorDistance(bodyPos, clientPos);
		if (distance < bestDistance)
		{
			bestDistance = distance;
			bestClient = client;
		}
	}

	return bestClient;
}

void CreateSurvivorRagdoll(int poseSource, int client)
{
	if (!IsValidClient(client) || !IsValidEntity(poseSource))
	{
		return;
	}

	char model[PLATFORM_MAX_PATH];
	GetEntPropString(poseSource, Prop_Data, "m_ModelName", model, sizeof(model));
	if (model[0] == '\0')
	{
		GetEntPropString(client, Prop_Data, "m_ModelName", model, sizeof(model));
	}

	if (model[0] == '\0')
	{
		return;
	}

	float position[3], angles[3];
	bool fallbackRootAligned = false;
	if (poseSource == client)
	{
		GetClientAbsOrigin(client, position);
		GetClientAbsAngles(client, angles);

		// Player origins are at foot level. A prop_ragdoll initialized there can
		// create its pelvis/legs below the world floor. This mirrors the faint
		// mod's root alignment: trace the floor and put the ragdoll root +48 up.
		fallbackRootAligned = AlignFallbackRagdollRootToFloor(client, position);
	}
	else
	{
		GetEntPropVector(poseSource, Prop_Data, "m_vecAbsOrigin", position);
		GetEntPropVector(poseSource, Prop_Data, "m_angAbsRotation", angles);
	}

	float inheritedVelocity[3] = { 0.0, 0.0, 0.0 };
	float impactImpulse[3] = { 0.0, 0.0, 0.0 };
	float now = GetGameTime();
	bool freshImpact = g_fLastDamageTime[client] > 0.0
		&& (now - g_fLastDamageTime[client]) <= SURVIVOR_IMPACT_CACHE_MAX_AGE;

	if (freshImpact)
	{
		inheritedVelocity[0] = g_fLastVictimVelocity[client][0];
		inheritedVelocity[1] = g_fLastVictimVelocity[client][1];
		inheritedVelocity[2] = g_fLastVictimVelocity[client][2];

		impactImpulse[0] = g_fLastDamageForce[client][0] * RAGDOLL_FORCE_MULTIPLIER;
		impactImpulse[1] = g_fLastDamageForce[client][1] * RAGDOLL_FORCE_MULTIPLIER;
		impactImpulse[2] = g_fLastDamageForce[client][2] * RAGDOLL_FORCE_MULTIPLIER;
	}
	else if (HasEntProp(client, Prop_Data, "m_vecAbsVelocity"))
	{
		GetEntPropVector(client, Prop_Data, "m_vecAbsVelocity", inheritedVelocity);
	}

	// Preserve the known-good ragdoll spawn/placement path and use the engine motion as-is.

	int sequence = -1;
	float cycle = 0.0;
	float playbackRate = 1.0;
	GetAnimationState(poseSource, sequence, cycle, playbackRate);

	int ragdoll = CreateEntityByName("prop_ragdoll");
	if (ragdoll == -1)
	{
		return;
	}

	DispatchKeyValue(ragdoll, "model", model);
	DispatchKeyValue(ragdoll, "solid", "0");
	DispatchKeyValue(ragdoll, "spawnflags", "32772");
	DispatchKeyValueVector(ragdoll, "origin", position);
	DispatchKeyValueVector(ragdoll, "angles", angles);

	// SetModel before copying animation data. DispatchKeyValue("model") alone only
	// stores the model name; CRagdollProp::Spawn later calls SetModel itself.
	SetEntityModel(ragdoll, model);
	CopyAnimationState(poseSource, ragdoll, sequence, cycle, playbackRate);

	// Valve's server ragdoll code gets the initial bone matrices from the source
	// animating entity. We cannot call InitRagdoll directly from SourcePawn, but
	// parenting the same-model ragdoll to the pose source before DispatchSpawn
	// lets Spawn()->SetupBones() resolve against that source's current skeleton.
	SetVariantString("!activator");
	bool poseParented = AcceptEntityInput(ragdoll, "SetParent", poseSource, ragdoll, 0);

	DispatchSpawn(ragdoll);
	ActivateEntity(ragdoll);

	if (poseParented)
	{
		AcceptEntityInput(ragdoll, "ClearParent");
	}

	// Do not reapply angles here: the physics bones were initialized in world
	// space from the pose donor. Only synchronize the root and inherited motion.
	TeleportEntity(ragdoll, position, NULL_VECTOR, inheritedVelocity);

	SetEntProp(ragdoll, Prop_Send, "m_CollisionGroup", COLLISION_GROUP_DEBRIS);
	SetEntProp(ragdoll, Prop_Send, "m_fEffects", (1 << 17));

	if (HasEntProp(ragdoll, Prop_Send, "m_nForceBone"))
	{
		int forceBone = freshImpact ? g_iLastForceBone[client] : -1;
		if (forceBone >= 0)
		{
			SetEntProp(ragdoll, Prop_Send, "m_nForceBone", forceBone);
		}
	}

	if (HasEntProp(ragdoll, Prop_Send, "m_hOwnerEntity"))
	{
		SetEntPropEnt(ragdoll, Prop_Send, "m_hOwnerEntity", client);
	}

	AcceptEntityInput(ragdoll, "Wake");

	g_fLastReplacementTime[client] = now;

	int ragdollRef = EntIndexToEntRef(ragdoll);
	ScheduleRagdollFade(ragdoll, position);

	// Fall deaths are carried by inheritedVelocity. Other damage uses the exact
	// engine damageForce vector multiplied by RAGDOLL_FORCE_MULTIPLIER.
	if (GetVectorLength(impactImpulse) > 0.001)
	{
		DataPack pack = new DataPack();
		pack.WriteCell(ragdollRef);
		pack.WriteFloat(position[0]);
		pack.WriteFloat(position[1]);
		pack.WriteFloat(position[2]);
		pack.WriteFloat(impactImpulse[0]);
		pack.WriteFloat(impactImpulse[1]);
		pack.WriteFloat(impactImpulse[2]);
		RequestFrame(Frame_ApplySurvivorRagdollImpulse, pack);
	}

	DebugLog(
		"Survivor ragdoll: client=%d source=%d ragdoll=%d parented=%d fallbackRootAligned=%d rootZ=%.2f damageType=%d multiplier=%.3f inherited=(%.2f %.2f %.2f) force=(%.2f %.2f %.2f) impulse=(%.2f %.2f %.2f).",
		client,
		poseSource,
		ragdoll,
		poseParented,
		fallbackRootAligned,
		position[2],
		freshImpact ? g_iLastDamageType[client] : 0,
		RAGDOLL_FORCE_MULTIPLIER,
		inheritedVelocity[0], inheritedVelocity[1], inheritedVelocity[2],
		freshImpact ? g_fLastDamageForce[client][0] : 0.0,
		freshImpact ? g_fLastDamageForce[client][1] : 0.0,
		freshImpact ? g_fLastDamageForce[client][2] : 0.0,
		impactImpulse[0], impactImpulse[1], impactImpulse[2]
	);
}

bool AlignFallbackRagdollRootToFloor(int client, float position[3])
{
	float traceStart[3];
	float traceEnd[3];

	traceStart[0] = position[0];
	traceStart[1] = position[1];
	traceStart[2] = position[2] + 10.0;

	traceEnd[0] = position[0];
	traceEnd[1] = position[1];
	traceEnd[2] = position[2] - 64.0;

	Handle trace = TR_TraceRayFilterEx(
		traceStart,
		traceEnd,
		MASK_PLAYERSOLID_BRUSHONLY,
		RayType_EndPoint,
		TraceFilter_IgnoreClient,
		client
	);

	if (TR_DidHit(trace))
	{
		float floorPos[3];
		TR_GetEndPosition(floorPos, trace);
		position[2] = floorPos[2] + SURVIVOR_FALLBACK_ROOT_HEIGHT;
		delete trace;
		return true;
	}

	delete trace;
	position[2] += SURVIVOR_FALLBACK_ROOT_HEIGHT;
	return false;
}

public bool TraceFilter_IgnoreClient(int entity, int contentsMask, any data)
{
	return entity != data;
}

void GetAnimationState(int source, int &sequence, float &cycle, float &playbackRate)
{
	sequence = -1;
	cycle = 0.0;
	playbackRate = 1.0;

	if (HasEntProp(source, Prop_Send, "m_nSequence"))
	{
		sequence = GetEntProp(source, Prop_Send, "m_nSequence");
	}
	if (HasEntProp(source, Prop_Send, "m_flCycle"))
	{
		cycle = GetEntPropFloat(source, Prop_Send, "m_flCycle");
	}
	if (HasEntProp(source, Prop_Send, "m_flPlaybackRate"))
	{
		playbackRate = GetEntPropFloat(source, Prop_Send, "m_flPlaybackRate");
	}
}

void CopyAnimationState(int source, int ragdoll, int sequence, float cycle, float playbackRate)
{
	if (sequence >= 0 && HasEntProp(ragdoll, Prop_Send, "m_nSequence"))
	{
		SetEntProp(ragdoll, Prop_Send, "m_nSequence", sequence);
	}

	if (HasEntProp(ragdoll, Prop_Send, "m_flCycle"))
	{
		SetEntPropFloat(ragdoll, Prop_Send, "m_flCycle", cycle);
	}

	if (HasEntProp(ragdoll, Prop_Send, "m_flPlaybackRate"))
	{
		SetEntPropFloat(ragdoll, Prop_Send, "m_flPlaybackRate", playbackRate);
	}

	if (HasEntProp(source, Prop_Send, "m_nSkin") && HasEntProp(ragdoll, Prop_Send, "m_nSkin"))
	{
		SetEntProp(ragdoll, Prop_Send, "m_nSkin", GetEntProp(source, Prop_Send, "m_nSkin"));
	}

	if (HasEntProp(source, Prop_Send, "m_nBody") && HasEntProp(ragdoll, Prop_Send, "m_nBody"))
	{
		SetEntProp(ragdoll, Prop_Send, "m_nBody", GetEntProp(source, Prop_Send, "m_nBody"));
	}

	if (HasEntProp(source, Prop_Send, "m_flPoseParameter")
		&& HasEntProp(ragdoll, Prop_Send, "m_flPoseParameter"))
	{
		int sourcePoseCount = GetEntPropArraySize(source, Prop_Send, "m_flPoseParameter");
		int ragdollPoseCount = GetEntPropArraySize(ragdoll, Prop_Send, "m_flPoseParameter");
		int poseCount = sourcePoseCount < ragdollPoseCount ? sourcePoseCount : ragdollPoseCount;

		for (int i = 0; i < poseCount; i++)
		{
			SetEntPropFloat(
				ragdoll,
				Prop_Send,
				"m_flPoseParameter",
				GetEntPropFloat(source, Prop_Send, "m_flPoseParameter", i),
				i
			);
		}
	}
}

public void Frame_ApplySurvivorRagdollImpulse(any data)
{
	DataPack pack = view_as<DataPack>(data);
	pack.Reset();

	int ragdollRef = pack.ReadCell();
	float spawnPos[3];
	float impulse[3];
	spawnPos[0] = pack.ReadFloat();
	spawnPos[1] = pack.ReadFloat();
	spawnPos[2] = pack.ReadFloat();
	impulse[0] = pack.ReadFloat();
	impulse[1] = pack.ReadFloat();
	impulse[2] = pack.ReadFloat();
	delete pack;

	int ragdoll = EntRefToEntIndex(ragdollRef);
	if (!IsValidNonClientEntity(ragdoll))
	{
		return;
	}

	AcceptEntityInput(ragdoll, "Wake");
	SDKCall(g_hApplyAbsVelocityImpulse, ragdoll, impulse);

	if (g_bDebug)
	{
		DataPack verify = new DataPack();
		verify.WriteCell(ragdollRef);
		verify.WriteFloat(spawnPos[0]);
		verify.WriteFloat(spawnPos[1]);
		verify.WriteFloat(spawnPos[2]);
		verify.WriteFloat(impulse[0]);
		verify.WriteFloat(impulse[1]);
		verify.WriteFloat(impulse[2]);
		RequestFrame(Frame_DebugSurvivorPhysicsRagdoll, verify);
	}
}

public void Frame_DebugSurvivorPhysicsRagdoll(any data)
{
	DataPack pack = view_as<DataPack>(data);
	pack.Reset();

	int ragdollRef = pack.ReadCell();
	float spawnPos[3];
	float requestedImpulse[3];
	spawnPos[0] = pack.ReadFloat();
	spawnPos[1] = pack.ReadFloat();
	spawnPos[2] = pack.ReadFloat();
	requestedImpulse[0] = pack.ReadFloat();
	requestedImpulse[1] = pack.ReadFloat();
	requestedImpulse[2] = pack.ReadFloat();
	delete pack;

	int ragdoll = EntRefToEntIndex(ragdollRef);
	if (!IsValidNonClientEntity(ragdoll))
	{
		return;
	}

	float currentPos[3], currentVelocity[3];
	GetEntPropVector(ragdoll, Prop_Data, "m_vecOrigin", currentPos);
	GetEntPropVector(ragdoll, Prop_Data, "m_vecAbsVelocity", currentVelocity);

	DebugLog(
		"Ragdoll verify: entity=%d moved=%.2f requestedImpulse=(%.2f %.2f %.2f) velocity=(%.2f %.2f %.2f).",
		ragdoll,
		GetVectorDistance(spawnPos, currentPos),
		requestedImpulse[0], requestedImpulse[1], requestedImpulse[2],
		currentVelocity[0], currentVelocity[1], currentVelocity[2]
	);
}

void ResetSurvivorImpactState(int client)
{
	if (client < 1 || client > MaxClients)
	{
		return;
	}

	g_fLastDamageForce[client][0] = 0.0;
	g_fLastDamageForce[client][1] = 0.0;
	g_fLastDamageForce[client][2] = 0.0;

	g_fLastDamagePosition[client][0] = 0.0;
	g_fLastDamagePosition[client][1] = 0.0;
	g_fLastDamagePosition[client][2] = 0.0;

	g_fLastVictimVelocity[client][0] = 0.0;
	g_fLastVictimVelocity[client][1] = 0.0;
	g_fLastVictimVelocity[client][2] = 0.0;

	g_fLastDamageTime[client] = 0.0;
	g_fLastReplacementTime[client] = 0.0;
	g_iLastDamageType[client] = 0;
	g_iLastForceBone[client] = -1;

	g_bPendingSurvivorDeath[client] = false;
	g_iPendingDeathUserId[client] = 0;
	g_fPendingDeathTime[client] = 0.0;
	g_fPendingDeathOrigin[client][0] = 0.0;
	g_fPendingDeathOrigin[client][1] = 0.0;
	g_fPendingDeathOrigin[client][2] = 0.0;
}

void ClearSurvivorImpactState()
{
	for (int client = 1; client <= MaxClients; client++)
	{
		ResetSurvivorImpactState(client);
	}
}

public Action Command_RagdollDebug(int client, int args)
{
	g_bDebug = !g_bDebug;

	if (client > 0)
	{
		ReplyToCommand(
			client,
			"[RBS RAGDOLL DEBUG] Debug %s.",
			g_bDebug ? "enabled" : "disabled"
		);
	}

	PrintToServer(
		"[RBS RAGDOLL DEBUG] Debug %s.",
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
	PrintToServer("[RBS RAGDOLL] %s", buffer);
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

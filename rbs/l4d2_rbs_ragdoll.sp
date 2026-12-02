#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <l4d2_rbs_tab>

// Version 1.31.8 - Read the independent TAB Common Infected gib mode
// (off/always/full). OFF preserves native gib flags; preserve bot behavior,
// mounted-gun/incoming FULLGIB priority, damage and both force settings.
// Version 1.31.7 - Preserve FULLGIB priority on mounted-gun and incoming
// full-gib lethal Common Infected hits; avoid combining gib flags.
// Version 1.31.6 - Test DMG_ALWAYSGIB instead of DMG_FULLGIB for enabled
// Common Infected ragdolls; preserve the supplied force multipliers.
// Version 1.31.5 - Survivor bots always use 5.0 infected ragdoll force;
// Common Infected bot kills use the existing full-gib path.
// Version 1.31.4 - Use native full-gib deaths for enabled Common Infected
// ragdoll force, preserving damage amounts and the Special Infected path.
// Version 1.31.3 - Read per-attacker TAB infected ragdoll force; default OFF.
// Version 1.31.2 - Skip the laser-sight replacement when one already exists on the map.
#define PLUGIN_VERSION "1.31.8"
#define TEAM_SURVIVOR 2
#define TEAM_INFECTED 3

// L4D2-specific damage flag (also defined in Left4DHooks Lux library).
#if !defined DMG_FULLGIB
#define DMG_FULLGIB (1 << 24)
#endif

// Survivor death ragdoll physics stays unchanged.
// Human survivors choose independent Common and Special Infected force
// multipliers in TAB. Missing/OFF human preferences leave engine force unchanged.
// Survivor bots use BOT_INFECTED_FORCE_MULTIPLIER, independently of TAB.
// Horizontal impact direction is retained. Vertical force depends on hit height.
#define RAGDOLL_FORCE_MULTIPLIER          1.0
#define BOT_INFECTED_FORCE_MULTIPLIER     0.5
// Replace the killing hit's damage force with the same deliberately huge
// launch force for every infected death, regardless of weapon or damage type.
#define INFECTED_FIXED_HORIZONTAL_FORCE   90000.0
#define INFECTED_FIXED_VERTICAL_FORCE       65000.0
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
#define DEFIB_FALLBACK_SCAN_DELAY       2.0

int g_iScheduledRagdollRef[MAX_TRACKED_ENTITIES];
int g_iFadeGeneration = 0;
// Current position in the defibrillator replacement sequence for this map.
// Sequence: laser sight (unless one already exists), incendiary, explosive, then a random medkit, bile, or Molotov.
int g_iDefibReplacementCount = 0;
Handle g_hDefibFallbackTimer = null;
bool g_bDefibSpawnerScanComplete = false;
bool g_bMapRunning = false;
bool g_bLateLoad = false;
bool g_bDebug = false;
Handle g_hApplyAbsVelocityImpulse = null;
#define RAGDOLL_COMMON_FORCE_PREFERENCE_KEY "ragdoll_common_force"
#define RAGDOLL_SPECIAL_FORCE_PREFERENCE_KEY "ragdoll_special_force"
#define RAGDOLL_COMMON_GIB_PREFERENCE_KEY "ragdoll_common_gib"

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
	description = "Adds ragdoll physics and balances converted defibrillator spawns, skipping duplicate laser sights.",
	version = PLUGIN_VERSION,
	url = ""
};

public Action Command_RagdollDebug(int client, int args);

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
	g_bLateLoad = late;

	if(GetEngineVersion() != Engine_Left4Dead2)
	{
		strcopy(error, errMax, "This plugin only supports Left 4 Dead 2.");
		return APLRes_SilentFailure;
	}

	MarkNativeAsOptional("RBS_TAB_GetPreference");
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

	HookExistingCommonInfected();

	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client))
		{
			SDKHook(client, SDKHook_OnTakeDamage, OnPlayerTakeDamage);
		}
	}

	// OnEntityCreated catches future defibs. The delayed startup scan converts
	// map defibrillator spawners that existed before their creation hooks were active.
	if (g_bLateLoad)
	{
		g_bMapRunning = true;
		StartDefibrillatorFallbackScan();
	}
}

public void OnPluginEnd()
{
	KillDefibrillatorFallbackTimer();
}

public void OnClientPutInServer(int client)
{
	ResetPlayerImpactState(client);
	SDKHook(client, SDKHook_OnTakeDamage, OnPlayerTakeDamage);
}

public void OnClientDisconnect(int client)
{
	ResetPlayerImpactState(client);
}

public void OnMapStart()
{
	g_bMapRunning = true;
	g_iDefibReplacementCount = 0;
	g_iFadeGeneration++;
	ClearScheduledRagdolls();
	ClearSurvivorImpactState();
	StartDefibrillatorFallbackScan();
}

public void OnMapEnd()
{
	g_bMapRunning = false;
	g_bDefibSpawnerScanComplete = false;
	KillDefibrillatorFallbackTimer();
	ClearScheduledRagdolls();
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	g_iFadeGeneration++;
	ClearScheduledRagdolls();
	ClearSurvivorImpactState();
	StartDefibrillatorFallbackScan();
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
	int userid = event.GetInt("userid");

	// Common infected are non-client entities. In player_death, userid is 0
	// and entityid identifies the infected entity. Keep the original fade path.
	if (userid == 0)
	{
		int infected = event.GetInt("entityid");
		if (IsValidNonClientEntity(infected))
		{
			char classname[32];
			GetEntityClassname(infected, classname, sizeof(classname));
			if (StrEqual(classname, "infected", false))
			{
				float infectedPosition[3];
				GetEntPropVector(infected, Prop_Data, "m_vecOrigin", infectedPosition);
				ScheduleRagdollFade(infected, infectedPosition);
				DebugLog("Common infected death event: entity=%d.", infected);
			}
		}
		return;
	}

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
	if (!g_bMapRunning)
	{
		return;
	}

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

	if (StrEqual(classname, "infected", false))
	{
		SDKHook(entity, SDKHook_SpawnPost, SpawnPostCommonInfected);
	}

	// Hook only weapon spawners. A dedicated defib spawner is explicit;
	// generic weapon_spawn entities are checked by m_weaponID after SpawnPost.
	if (StrEqual(classname, "weapon_defibrillator_spawn", false)
		|| StrEqual(classname, "weapon_spawn", false))
	{
		SDKHook(entity, SDKHook_SpawnPost, SpawnPostDefibSpawner);
	}
}


void HookExistingCommonInfected()
{
	int entity = -1;
	while ((entity = FindEntityByClassname(entity, "infected")) != -1)
	{
		HookCommonInfected(entity);
	}
}

public void SpawnPostCommonInfected(int entity)
{
	if (!IsValidNonClientEntity(entity))
	{
		return;
	}

	SDKUnhook(entity, SDKHook_SpawnPost, SpawnPostCommonInfected);
	HookCommonInfected(entity);
}

void HookCommonInfected(int entity)
{
	if (!IsValidNonClientEntity(entity))
	{
		return;
	}

	SDKUnhook(entity, SDKHook_OnTakeDamage, OnCommonInfectedTakeDamage);
	SDKHook(entity, SDKHook_OnTakeDamage, OnCommonInfectedTakeDamage);
}

// TAB owns human membership and persistence; no separate preference cache.
// Survivor bots always use the fixed multiplier without consulting TAB.
float GetInfectedRagdollForceMultiplier(int attacker, const char[] preference)
{
	if (!IsValidClient(attacker) || GetClientTeam(attacker) != TEAM_SURVIVOR)
	{
		return 0.0;
	}

	if (IsFakeClient(attacker))
	{
		return BOT_INFECTED_FORCE_MULTIPLIER;
	}

	if (GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference") != FeatureStatus_Available)
	{
		return 0.0;
	}

	char value[32];
	float multiplier;
	if (!RBS_TAB_GetPreference(attacker, preference, value, sizeof(value))
		|| StringToFloatEx(value, multiplier) != strlen(value)
		|| !(multiplier >= 0.1 && multiplier <= 5.0))
	{
		return 0.0;
	}

	int percent = RoundToNearest(multiplier * 100.0);
	if (percent % 10 != 0 || FloatAbs(multiplier - float(percent) / 100.0) > 0.001)
	{
		return 0.0;
	}

	return float(percent) / 100.0;
}

// Return only an explicitly requested gib flag; missing, invalid or masked
// human preferences are OFF. Bots retain the previous automatic gib mode.
int GetCommonInfectedGibFlag(int attacker)
{
	if (!IsValidClient(attacker) || GetClientTeam(attacker) != TEAM_SURVIVOR)
	{
		return 0;
	}

	if (IsFakeClient(attacker))
	{
		return DMG_ALWAYSGIB;
	}

	if (GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference") != FeatureStatus_Available)
	{
		return 0;
	}

	char mode[16];
	if (!RBS_TAB_GetPreference(attacker, RAGDOLL_COMMON_GIB_PREFERENCE_KEY, mode, sizeof(mode)))
	{
		return 0;
	}

	if (StrEqual(mode, "always"))
	{
		return DMG_ALWAYSGIB;
	}
	if (StrEqual(mode, "full"))
	{
		return DMG_FULLGIB;
	}
	return 0;
}

// Match the mounted-gun classnames used by RBS Weapons. Inspect the actual
// damage source, not the attacker's current mounted-weapon state.
bool IsMountedGunDamageEntity(int entity)
{
	if (!IsValidNonClientEntity(entity))
	{
		return false;
	}

	char classname[64];
	if (!GetEntityClassname(entity, classname, sizeof(classname)))
	{
		return false;
	}

	return StrEqual(classname, "prop_mounted_machine_gun", false)
		|| StrEqual(classname, "prop_minigun", false)
		|| StrEqual(classname, "prop_minigun_l4d1", false);
}

public Action OnCommonInfectedTakeDamage(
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
	if (!IsValidNonClientEntity(victim)
		|| !HasEntProp(victim, Prop_Data, "m_iHealth"))
	{
		return Plugin_Continue;
	}

	int health = GetEntProp(victim, Prop_Data, "m_iHealth");

	// Common infected ignore direct velocity changes while alive. Their death
	// ragdolls do use the lethal damage force, so replace it on the killing hit.
	// This also supplies a direction when the damage type (e.g. fire/fall) has
	// no useful force vector.
	if (health <= 0 || damage < float(health))
	{
		return Plugin_Continue;
	}

	float forceMultiplier = GetInfectedRagdollForceMultiplier(attacker, RAGDOLL_COMMON_FORCE_PREFERENCE_KEY);
	int gibFlag = GetCommonInfectedGibFlag(attacker);
	if (forceMultiplier <= 0.0 && gibFlag == 0)
	{
		return Plugin_Continue;
	}

	float originalForce[3];
	originalForce[0] = damageForce[0];
	originalForce[1] = damageForce[1];
	originalForce[2] = damageForce[2];

	int originalDamageType = damagetype;

	// The force and gib choices are independent. Force OFF leaves the
	// incoming force vector and physics-force flag untouched.
	if (forceMultiplier > 0.0)
	{
		SetFixedInfectedLaunchForce(victim, attacker, inflictor, damageForce, damagePosition, forceMultiplier);
		damagetype &= ~DMG_PREVENT_PHYSICS_FORCE;
	}

	// Gib OFF does not impose any gib flag. In enabled modes, FULLGIB takes
	// priority, including when Weapons has not run yet on a mounted-gun hit.
	// Preserve unrelated flags; never combine the two gib flags or increase damage.
	if (gibFlag != 0)
	{
		bool fullGib = gibFlag == DMG_FULLGIB
			|| (damagetype & DMG_FULLGIB) != 0
			|| IsMountedGunDamageEntity(inflictor)
			|| IsMountedGunDamageEntity(weapon);

		damagetype &= ~(DMG_NEVERGIB | DMG_ALWAYSGIB | DMG_FULLGIB);
		damagetype |= fullGib ? DMG_FULLGIB : DMG_ALWAYSGIB;
	}

	DebugLog(
		"Common infected lethal gib force: entity=%d attacker=%d health=%d damage=%.2f type=%d->%d multiplier=%.1f original=(%.2f %.2f %.2f) fixed=(%.2f %.2f %.2f).",
		victim,
		attacker,
		health,
		damage,
		originalDamageType, damagetype, forceMultiplier,
		originalForce[0], originalForce[1], originalForce[2],
		damageForce[0], damageForce[1], damageForce[2]
	);

	return Plugin_Changed;
}

void StartDefibrillatorFallbackScan()
{
	KillDefibrillatorFallbackTimer();
	g_bDefibSpawnerScanComplete = false;

	if (!g_bMapRunning)
	{
		return;
	}

	g_hDefibFallbackTimer = CreateTimer(
		DEFIB_FALLBACK_SCAN_DELAY,
		Timer_FallbackDefibrillatorScan,
		_,
		TIMER_FLAG_NO_MAPCHANGE
	);

	if (g_hDefibFallbackTimer == null)
	{
		DebugLog("StartDefibrillatorFallbackScan: failed to create the delayed scan timer; scanning immediately.");
		Timer_FallbackDefibrillatorScan(null);
	}
	else
	{
		DebugLog(
			"StartDefibrillatorFallbackScan: one-time fallback scan scheduled in %.1f seconds.",
			DEFIB_FALLBACK_SCAN_DELAY
		);
	}
}

void KillDefibrillatorFallbackTimer()
{
	if (g_hDefibFallbackTimer != null)
	{
		KillTimer(g_hDefibFallbackTimer);
		g_hDefibFallbackTimer = null;
	}
}

public void SpawnPostDefibSpawner(int entity)
{
	if (!IsValidNonClientEntity(entity))
	{
		return;
	}

	SDKUnhook(entity, SDKHook_SpawnPost, SpawnPostDefibSpawner);

	if (!g_bMapRunning)
	{
		return;
	}

	// During map startup, defer conversion until the delayed map scan completes.
	// Defibs created later are converted immediately.
	if (!g_bDefibSpawnerScanComplete)
	{
		DebugLog("SpawnPostDefibSpawner: deferring entity %d until the map spawner scan completes.", entity);
		return;
	}

	ReplaceDefibrillatorSpawner(entity);
}


public Action Timer_FallbackDefibrillatorScan(Handle timer)
{
	g_hDefibFallbackTimer = null;

	if (!g_bMapRunning)
	{
		return Plugin_Stop;
	}

	int scanned = 0;
	int found = 0;
	int replaced = 0;
	int failed = 0;

	// Scan only the two weapon-spawner class types that can represent a defib.
	// This delayed pass also catches entities that existed before our hooks
	// were active (for example, when the plugin is late-loaded).
	int entity = -1;
	while ((entity = FindEntityByClassname(entity, "weapon_defibrillator_spawn")) != -1)
	{
		scanned++;
		found++;

		if (ReplaceDefibrillatorSpawner(entity))
		{
			replaced++;
		}
		else
		{
			failed++;
		}
	}

	entity = -1;
	while ((entity = FindEntityByClassname(entity, "weapon_spawn")) != -1)
	{
		scanned++;

		if (!IsGenericDefibrillatorSpawner(entity))
		{
			continue;
		}

		found++;

		if (ReplaceDefibrillatorSpawner(entity))
		{
			replaced++;
		}
		else
		{
			failed++;
		}
	}

	g_bDefibSpawnerScanComplete = true;

	DebugLog(
		"Timer_FallbackDefibrillatorScan: DONE. relevantSpawners=%d defibSpawners=%d replaced=%d failed=%d.",
		scanned,
		found,
		replaced,
		failed
	);

	return Plugin_Stop;
}



bool IsGenericDefibrillatorSpawner(int entity)
{
	if (!IsValidNonClientEntity(entity))
	{
		return false;
	}

	if (!HasEntProp(entity, Prop_Send, "m_weaponID"))
	{
		return false;
	}

	return GetEntProp(entity, Prop_Send, "m_weaponID") == 24;
}


int FindExistingLaserSight()
{
	int entity = -1;

	while ((entity = FindEntityByClassname(entity, "upgrade_laser_sight")) != -1)
	{
		if (IsValidNonClientEntity(entity))
		{
			return entity;
		}
	}

	return -1;
}


bool ReplaceDefibrillatorSpawner(int entity)
{
	if (!g_bMapRunning || !IsValidNonClientEntity(entity))
	{
		return false;
	}

	char classname[64];
	GetEntityClassname(entity, classname, sizeof(classname));

	bool isDedicatedDefibSpawner = StrEqual(classname, "weapon_defibrillator_spawn", false);
	bool isGenericDefibSpawner = StrEqual(classname, "weapon_spawn", false)
		&& IsGenericDefibrillatorSpawner(entity);

	if (!isDedicatedDefibSpawner && !isGenericDefibSpawner)
	{
		return false;
	}

	float origin[3];
	float angles[3];

	GetEntPropVector(entity, Prop_Send, "m_vecOrigin", origin);

	if (HasEntProp(entity, Prop_Send, "m_angRotation"))
	{
		GetEntPropVector(entity, Prop_Send, "m_angRotation", angles);
	}
	else if (HasEntProp(entity, Prop_Data, "m_angRotation"))
	{
		GetEntPropVector(entity, Prop_Data, "m_angRotation", angles);
	}
	else
	{
		angles[0] = 0.0;
		angles[1] = 0.0;
		angles[2] = 0.0;
	}

	// Preserve the map spawner's item count. The common ConvertWeaponSpawn
	// helper defaults to 5, which would create extra medkits for a single defib.
	int itemCount = 1;
	if (HasEntProp(entity, Prop_Data, "m_itemCount"))
	{
		itemCount = GetEntProp(entity, Prop_Data, "m_itemCount");
	}

	// Preserve spawnflags when the entity exposes them.
	int spawnFlags = 0;
	bool hasSpawnFlags = HasEntProp(entity, Prop_Data, "m_spawnflags");
	if (hasSpawnFlags)
	{
		spawnFlags = GetEntProp(entity, Prop_Data, "m_spawnflags");
	}

	// Fixed first three replacements, then an equal 1-in-3 random pool:
	// 1st defib = laser sight (unless one already exists), 2nd = incendiary pack,
	// 3rd = explosive pack, 4th+ = medkit, bile bomb, or Molotov.
	// If the map already has a laser sight, skip directly to replacement #2.
	// The counter advances after a successful replacement spawn, except when
	// slot #1 is intentionally skipped because the map already has a laser sight.
	if (g_iDefibReplacementCount == 0)
	{
		int existingLaserSight = FindExistingLaserSight();
		if (existingLaserSight != -1)
		{
			g_iDefibReplacementCount = 1;
			DebugLog(
				"ReplaceDefibrillatorSpawner: found existing upgrade_laser_sight entity %d; skipping the laser-sight replacement.",
				existingLaserSight
			);
		}
	}

	int replacementNumber = g_iDefibReplacementCount + 1;
	char replacementClass[64];
	int replacementSpawner = -1;
	bool isLaserSightReplacement = (replacementNumber == 1);

	if (isLaserSightReplacement)
	{
		// Laser sights are not weapon_*_spawn entities. Create the actual
		// pickup entity directly: upgrade_laser_sight.
		strcopy(replacementClass, sizeof(replacementClass), "upgrade_laser_sight");

		replacementSpawner = CreateEntityByName("upgrade_laser_sight");
		if (replacementSpawner == -1)
		{
			DebugLog(
				"ReplaceDefibrillatorSpawner: failed to create upgrade_laser_sight for entity %d.",
				entity
			);
			return false;
		}

		// The actual laser-sight pickup can be positioned with TeleportEntity
		// before DispatchSpawn (unlike the upgrade_spawn map spawner).
		TeleportEntity(replacementSpawner, origin, angles, NULL_VECTOR);

		if (!DispatchSpawn(replacementSpawner))
		{
			AcceptEntityInput(replacementSpawner, "Kill");
			DebugLog(
				"ReplaceDefibrillatorSpawner: DispatchSpawn failed for upgrade_laser_sight replacing entity %d.",
				entity
			);
			return false;
		}
	}
	else
	{
		switch (replacementNumber)
		{
			case 2:
			{
				strcopy(replacementClass, sizeof(replacementClass), "weapon_upgradepack_incendiary_spawn");
			}
			case 3:
			{
				strcopy(replacementClass, sizeof(replacementClass), "weapon_upgradepack_explosive_spawn");
			}
			default:
			{
				// Every 4th and later defib gets an independent, equal 1-in-3 roll.
				switch (GetRandomInt(0, 2))
				{
					case 0:
					{
						strcopy(replacementClass, sizeof(replacementClass), "weapon_first_aid_kit_spawn");
					}
					case 1:
					{
						strcopy(replacementClass, sizeof(replacementClass), "weapon_vomitjar_spawn");
					}
					default:
					{
						strcopy(replacementClass, sizeof(replacementClass), "weapon_molotov_spawn");
					}
				}
			}
		}

		// Create the replacement weapon spawner first; keep the defib spawner
		// if creation or DispatchSpawn fails.
		replacementSpawner = CreateEntityByName(replacementClass);
		if (replacementSpawner == -1)
		{
			DebugLog(
				"ReplaceDefibrillatorSpawner: failed to create %s for entity %d.",
				replacementClass,
				entity
			);
			return false;
		}

		DispatchKeyValueInt(replacementSpawner, "count", itemCount);

		if (hasSpawnFlags)
		{
			DispatchKeyValueInt(replacementSpawner, "spawnflags", spawnFlags);
		}

		TeleportEntity(replacementSpawner, origin, angles, NULL_VECTOR);

		if (!DispatchSpawn(replacementSpawner))
		{
			AcceptEntityInput(replacementSpawner, "Kill");
			DebugLog(
				"ReplaceDefibrillatorSpawner: DispatchSpawn failed for %s replacing entity %d.",
				replacementClass,
				entity
			);
			return false;
		}

		// CWeaponSpawn stores "count" in m_itemCount. Set it after DispatchSpawn
		// as well in case the replacement entity overwrites the keyvalue.
		if (HasEntProp(replacementSpawner, Prop_Data, "m_itemCount"))
		{
			SetEntProp(replacementSpawner, Prop_Data, "m_itemCount", itemCount);
		}

		SetEntityMoveType(replacementSpawner, MOVETYPE_NONE);
	}

	AcceptEntityInput(entity, "Kill");

	g_iDefibReplacementCount++;

	DebugLog(
		"ReplaceDefibrillatorSpawner: defib #%d replaced %s entity %d with %s entity %d at %.1f %.1f %.1f (count=%d).",
		replacementNumber,
		classname,
		entity,
		replacementClass,
		replacementSpawner,
		origin[0],
		origin[1],
		origin[2],
		itemCount
	);

	return true;
}


void SpawnPostDeathModel(int entity)
{
	if (!g_bMapRunning || !IsValidEntity(entity))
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

public Action OnPlayerTakeDamage(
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
	if (!IsValidClient(victim))
	{
		return Plugin_Continue;
	}

	int victimTeam = GetClientTeam(victim);
	if (victimTeam != TEAM_SURVIVOR && victimTeam != TEAM_INFECTED)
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
		// Cache the original impact force for the existing survivor ragdoll path.
		// Infected lethal hits are replaced with the fixed launch force below.
		g_fLastDamageForce[victim][0] = damageForce[0];
		g_fLastDamageForce[victim][1] = damageForce[1];
		g_fLastDamageForce[victim][2] = damageForce[2];
	}

	// Special Infected (including Tank) use the killing human survivor's TAB
	// multiplier when enabled, or the fixed bot multiplier, on lethal hits.
	if (victimTeam == TEAM_INFECTED
		&& damage >= float(GetClientHealth(victim)))
	{
		float forceMultiplier = GetInfectedRagdollForceMultiplier(attacker, RAGDOLL_SPECIAL_FORCE_PREFERENCE_KEY);
		if (forceMultiplier <= 0.0)
		{
			return Plugin_Continue;
		}

		float originalForce[3];
		originalForce[0] = damageForce[0];
		originalForce[1] = damageForce[1];
		originalForce[2] = damageForce[2];

		SetFixedInfectedLaunchForce(victim, attacker, inflictor, damageForce, damagePosition, forceMultiplier);

		DebugLog(
			"Special Infected fixed lethal force: client=%d class=%d damage=%.2f health=%d original=(%.2f %.2f %.2f) fixed=(%.2f %.2f %.2f).",
			victim,
			HasEntProp(victim, Prop_Send, "m_zombieClass") ? GetEntProp(victim, Prop_Send, "m_zombieClass") : 0,
			damage,
			GetClientHealth(victim),
			originalForce[0], originalForce[1], originalForce[2],
			damageForce[0], damageForce[1], damageForce[2]
		);

		return Plugin_Changed;
	}

	return Plugin_Continue;
}

// Preserve the working horizontal launch. Low hits lift the ragdoll, high
// hits push it down, and hits near the middle have little vertical force.
void SetFixedInfectedLaunchForce(int victim, int attacker, int inflictor, float damageForce[3], const float damagePosition[3], float forceMultiplier)
{
	float verticalBias = GetInfectedVerticalBias(victim, damagePosition, damageForce);
	float direction[3];
	direction[0] = damageForce[0];
	direction[1] = damageForce[1];
	direction[2] = 0.0;

	if (NormalizeVector(direction, direction) <= 0.001)
	{
		float victimPosition[3];
		float sourcePosition[3];
		bool haveVictimPosition = GetLaunchEntityOrigin(victim, victimPosition);
		bool haveSourcePosition = false;

		if (haveVictimPosition && IsValidClient(attacker))
		{
			GetClientEyePosition(attacker, sourcePosition);
			haveSourcePosition = true;
		}
		else if (haveVictimPosition && GetLaunchEntityOrigin(inflictor, sourcePosition))
		{
			haveSourcePosition = true;
		}

		if (haveVictimPosition && haveSourcePosition)
		{
			MakeVectorFromPoints(sourcePosition, victimPosition, direction);
			direction[2] = 0.0;
		}
	}

	if (NormalizeVector(direction, direction) <= 0.001
		&& HasEntProp(victim, Prop_Data, "m_vecAbsVelocity"))
	{
		GetEntPropVector(victim, Prop_Data, "m_vecAbsVelocity", direction);
		direction[2] = 0.0;
	}

	if (NormalizeVector(direction, direction) <= 0.001)
	{
		float angle = DegToRad(GetRandomFloat(0.0, 360.0));
		direction[0] = Cosine(angle);
		direction[1] = Sine(angle);
		direction[2] = 0.0;
	}

	damageForce[0] = direction[0] * INFECTED_FIXED_HORIZONTAL_FORCE * forceMultiplier;
	damageForce[1] = direction[1] * INFECTED_FIXED_HORIZONTAL_FORCE * forceMultiplier;
	damageForce[2] = INFECTED_FIXED_VERTICAL_FORCE * forceMultiplier * verticalBias;
}

float GetInfectedVerticalBias(int victim, const float hitPosition[3], const float incomingForce[3])
{
	float origin[3];
	// Damage without a useful hit position uses its original vertical direction.
	// A zero vector is commonly supplied by damage sources with no impact point.
	if (GetLaunchEntityOrigin(victim, origin)
		&& (hitPosition[0] != 0.0 || hitPosition[1] != 0.0 || hitPosition[2] != 0.0))
	{
		// Use the current collision bounds if available (e.g. crouching infected).
		// Fall back to a typical standing infected hull otherwise.
		float bottom = 0.0;
		float top = 72.0;
		float mins[3], maxs[3];
		bool haveBounds = false;
		if (HasEntProp(victim, Prop_Send, "m_vecMins") && HasEntProp(victim, Prop_Send, "m_vecMaxs"))
		{
			GetEntPropVector(victim, Prop_Send, "m_vecMins", mins);
			GetEntPropVector(victim, Prop_Send, "m_vecMaxs", maxs);
			haveBounds = true;
		}
		else if (HasEntProp(victim, Prop_Data, "m_vecMins") && HasEntProp(victim, Prop_Data, "m_vecMaxs"))
		{
			GetEntPropVector(victim, Prop_Data, "m_vecMins", mins);
			GetEntPropVector(victim, Prop_Data, "m_vecMaxs", maxs);
			haveBounds = true;
		}
		if (haveBounds && maxs[2] - mins[2] > 8.0)
		{
			bottom = mins[2];
			top = maxs[2];
		}

		float hitHeight = hitPosition[2] - origin[2];
		float dx = hitPosition[0] - origin[0];
		float dy = hitPosition[1] - origin[1];
		// Some damage types report the source rather than the contact point.
		// Ignore clearly distant points instead of treating them as head/foot hits.
		if (hitHeight >= bottom - 24.0 && hitHeight <= top + 24.0
			&& dx * dx + dy * dy <= 96.0 * 96.0)
		{
			float bias = 1.0 - 2.0 * ((hitHeight - bottom) / (top - bottom));
			if (bias > 1.0)
			{
				return 1.0;
			}
			if (bias < -1.0)
			{
				return -1.0;
			}
			return bias;
		}
	}

	float length = GetVectorLength(incomingForce);
	return length > 0.001 ? incomingForce[2] / length : 0.0;
}

bool GetLaunchEntityOrigin(int entity, float position[3])
{
	if (IsValidClient(entity))
	{
		GetClientAbsOrigin(entity, position);
		return true;
	}

	if (IsValidNonClientEntity(entity))
	{
		if (HasEntProp(entity, Prop_Data, "m_vecAbsOrigin"))
		{
			GetEntPropVector(entity, Prop_Data, "m_vecAbsOrigin", position);
			return true;
		}
		if (HasEntProp(entity, Prop_Data, "m_vecOrigin"))
		{
			GetEntPropVector(entity, Prop_Data, "m_vecOrigin", position);
			return true;
		}
	}

	return false;
}

public void Frame_CreateSurvivorRagdollFallback(any userid)
{
	if (!g_bMapRunning)
	{
		return;
	}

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
	if (!g_bMapRunning || !IsValidClient(client) || !IsValidEntity(poseSource))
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

void ResetPlayerImpactState(int client)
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
		ResetPlayerImpactState(client);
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

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>

#define PLUGIN_VERSION "1.0.3"

#define TEAM_SURVIVOR 2
#define TEAM_INFECTED 3

#define MAX_TRACKED_ENTITIES 2049
#define GORE_EVENT_COOLDOWN 0.05

#define BULLET_RADIAL_DECALS 8
#define BULLET_FLOOR_DECALS 3
#define MELEE_RADIAL_DECALS 12
#define MELEE_FLOOR_DECALS 5

#define BULLET_PARTICLES 3
#define MELEE_PARTICLES 5

#define BULLET_DECAL_RADIUS 145.0
#define MELEE_DECAL_RADIUS 190.0
#define FLOOR_TRACE_HEIGHT 56.0
#define FLOOR_TRACE_DEPTH 220.0
#define PARTICLE_KNEE_MIN_HEIGHT 18.0
#define PARTICLE_KNEE_MAX_HEIGHT 28.0
#define PARTICLE_KNEE_HORIZONTAL_OFFSET 8.0

static const char g_sBloodParticles[][] =
{
    "blood_impact_arterial_spray",
    "blood_impact_arterial_spray_5",
    "blood_impact_arterial_spray_drippy",
    "gore_wound_arterial_spray_2",
    "gore_wound_fullbody_1",
    "gore_wound_fullbody_2",
    "gore_wound_fullbody_3",
    "gore_wound_fullbody_4",
    "gore_wound_brain",
    "gore_wound_belly_left",
    "gore_entrails"
};

static const char g_sBloodDecals[][] =
{
    "decals/blood1",
    "decals/blood2",
    "decals/blood3",
    "decals/blood4",
    "decals/blood5",
    "decals/blood6",
    "decals/blood7",
    "decals/blood8"
};

public Plugin myinfo =
{
    name = "RBS Gore",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

bool g_bDamageHooked[MAX_TRACKED_ENTITIES];
float g_fNextGoreTime[MAX_TRACKED_ENTITIES];

int g_iBloodDecalIndexes[sizeof(g_sBloodDecals)];
int g_iBloodDecalCount;

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errorMax)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errorMax, "This plugin supports Left 4 Dead 2 only.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    HookCurrentBloodEntities();
}

public void OnMapStart()
{
    g_iBloodDecalCount = 0;
    for (int i = 0; i < sizeof(g_sBloodDecals); i++)
    {
        int decalIndex = PrecacheDecal(g_sBloodDecals[i], true);
        if (decalIndex > 0)
        {
            g_iBloodDecalIndexes[g_iBloodDecalCount++] = decalIndex;
        }
    }

    for (int i = 0; i < sizeof(g_sBloodParticles); i++)
    {
        PrecacheParticle(g_sBloodParticles[i]);
    }

    for (int entity = 0; entity < MAX_TRACKED_ENTITIES; entity++)
    {
        g_fNextGoreTime[entity] = 0.0;
    }

    HookCurrentBloodEntities();
}

public void OnMapEnd()
{
    for (int entity = 1; entity < MAX_TRACKED_ENTITIES; entity++)
    {
        if (g_bDamageHooked[entity] && IsValidEntity(entity))
        {
            SDKUnhook(entity, SDKHook_OnTakeDamagePost, OnTakeDamagePost);
        }

        g_bDamageHooked[entity] = false;
        g_fNextGoreTime[entity] = 0.0;
    }
}

public void OnClientPutInServer(int client)
{
    HookDamageEntity(client);
}

public void OnClientDisconnect(int client)
{
    if (client > 0 && client < MAX_TRACKED_ENTITIES)
    {
        g_bDamageHooked[client] = false;
        g_fNextGoreTime[client] = 0.0;
    }
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (entity <= MaxClients || entity >= MAX_TRACKED_ENTITIES)
    {
        return;
    }

    if (StrEqual(classname, "infected") || StrEqual(classname, "witch"))
    {
        HookDamageEntity(entity);
    }
}

public void OnEntityDestroyed(int entity)
{
    if (entity > 0 && entity < MAX_TRACKED_ENTITIES)
    {
        g_bDamageHooked[entity] = false;
        g_fNextGoreTime[entity] = 0.0;
    }
}

void HookCurrentBloodEntities()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client))
        {
            HookDamageEntity(client);
        }
    }

    HookExistingClass("infected");
    HookExistingClass("witch");
}

void HookExistingClass(const char[] classname)
{
    int entity = -1;
    while ((entity = FindEntityByClassname(entity, classname)) != -1)
    {
        HookDamageEntity(entity);
    }
}

void HookDamageEntity(int entity)
{
    if (entity <= 0 || entity >= MAX_TRACKED_ENTITIES || g_bDamageHooked[entity])
    {
        return;
    }

    SDKHook(entity, SDKHook_OnTakeDamagePost, OnTakeDamagePost);
    g_bDamageHooked[entity] = true;
}

public void OnTakeDamagePost(int victim, int attacker, int inflictor, float damage, int damageType, int weapon,
    const float damageForce[3], const float damagePosition[3])
{
    if (damage <= 0.0 || !IsBloodVictim(victim) || !IsBloodyDamageType(damageType))
    {
        return;
    }

    float gameTime = GetGameTime();
    if (victim >= MAX_TRACKED_ENTITIES || gameTime < g_fNextGoreTime[victim])
    {
        return;
    }

    g_fNextGoreTime[victim] = gameTime + GORE_EVENT_COOLDOWN;

    bool meleeDamage = (damageType & (DMG_SLASH | DMG_CLUB)) != 0;

    float impactPosition[3];
    ResolveImpactPosition(victim, damagePosition, impactPosition);

    float particlePosition[3];
    ResolveParticlePosition(victim, particlePosition);

    float sprayDirection[3];
    ResolveSprayDirection(attacker, particlePosition, damageForce, sprayDirection);

    CreateBloodParticles(particlePosition, sprayDirection, meleeDamage);

    if (meleeDamage)
    {
        PaintWorldAroundImpact(impactPosition, MELEE_RADIAL_DECALS, MELEE_DECAL_RADIUS);
        PaintFloorPool(impactPosition, MELEE_FLOOR_DECALS);
    }
    else
    {
        PaintWorldAroundImpact(impactPosition, BULLET_RADIAL_DECALS, BULLET_DECAL_RADIUS);
        PaintFloorPool(impactPosition, BULLET_FLOOR_DECALS);
    }
}

bool IsBloodVictim(int entity)
{
    if (entity <= 0 || entity >= MAX_TRACKED_ENTITIES)
    {
        return false;
    }

    if (entity <= MaxClients)
    {
        if (!IsClientInGame(entity))
        {
            return false;
        }

        int team = GetClientTeam(entity);
        return team == TEAM_SURVIVOR || team == TEAM_INFECTED;
    }

    if (!IsValidEntity(entity))
    {
        return false;
    }

    char classname[32];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, "infected") || StrEqual(classname, "witch");
}

bool IsBloodyDamageType(int damageType)
{
    return (damageType & (DMG_BULLET | DMG_BUCKSHOT | DMG_SLASH | DMG_CLUB)) != 0;
}

void ResolveImpactPosition(int victim, const float damagePosition[3], float output[3])
{
    float victimOrigin[3];
    GetEntPropVector(victim, Prop_Send, "m_vecOrigin", victimOrigin);

    bool validDamagePosition = GetVectorLength(damagePosition) > 1.0
        && GetVectorDistance(victimOrigin, damagePosition) < 220.0;

    if (validDamagePosition)
    {
        CopyVector(damagePosition, output);
        return;
    }

    CopyVector(victimOrigin, output);
    output[0] += GetRandomFloat(-8.0, 8.0);
    output[1] += GetRandomFloat(-8.0, 8.0);
    output[2] += GetRandomFloat(28.0, 55.0);
}

void ResolveParticlePosition(int victim, float output[3])
{
    GetEntPropVector(victim, Prop_Send, "m_vecOrigin", output);
    output[0] += GetRandomFloat(-PARTICLE_KNEE_HORIZONTAL_OFFSET, PARTICLE_KNEE_HORIZONTAL_OFFSET);
    output[1] += GetRandomFloat(-PARTICLE_KNEE_HORIZONTAL_OFFSET, PARTICLE_KNEE_HORIZONTAL_OFFSET);
    output[2] += GetRandomFloat(PARTICLE_KNEE_MIN_HEIGHT, PARTICLE_KNEE_MAX_HEIGHT);
}

void ResolveSprayDirection(int attacker, const float impactPosition[3], const float damageForce[3], float output[3])
{
    CopyVector(damageForce, output);

    if (GetVectorLength(output) > 1.0)
    {
        NormalizeVector(output, output);
        return;
    }

    if (attacker > 0 && attacker < MAX_TRACKED_ENTITIES && IsValidEntity(attacker))
    {
        float attackerPosition[3];

        if (attacker <= MaxClients && IsClientInGame(attacker))
        {
            GetClientEyePosition(attacker, attackerPosition);
        }
        else
        {
            GetEntPropVector(attacker, Prop_Send, "m_vecOrigin", attackerPosition);
        }

        MakeVectorFromPoints(attackerPosition, impactPosition, output);
        if (GetVectorLength(output) > 1.0)
        {
            NormalizeVector(output, output);
            return;
        }
    }

    GetRandomDirection(output);
}

void CreateBloodParticles(const float impactPosition[3], const float direction[3], bool meleeDamage)
{
    int particleCount = meleeDamage ? MELEE_PARTICLES : BULLET_PARTICLES;

    for (int i = 0; i < particleCount; i++)
    {
        int particleIndex;

        if (i < 2)
        {
            particleIndex = GetRandomInt(0, 3);
        }
        else
        {
            particleIndex = GetRandomInt(0, sizeof(g_sBloodParticles) - 1);
        }

        float particlePosition[3];
        CopyVector(impactPosition, particlePosition);
        particlePosition[0] += GetRandomFloat(-10.0, 10.0);
        particlePosition[1] += GetRandomFloat(-10.0, 10.0);
        particlePosition[2] += GetRandomFloat(-6.0, 12.0);

        float particleDirection[3];
        CopyVector(direction, particleDirection);
        particleDirection[0] += GetRandomFloat(-0.35, 0.35);
        particleDirection[1] += GetRandomFloat(-0.35, 0.35);
        particleDirection[2] += GetRandomFloat(-0.25, 0.45);

        if (GetVectorLength(particleDirection) < 0.1)
        {
            GetRandomDirection(particleDirection);
        }
        else
        {
            NormalizeVector(particleDirection, particleDirection);
        }

        SpawnParticle(particlePosition, particleDirection, g_sBloodParticles[particleIndex]);
    }
}

void SpawnParticle(const float position[3], const float direction[3], const char[] particleName)
{
    int particle = CreateEntityByName("info_particle_system");
    if (particle == -1)
    {
        return;
    }

    float angles[3];
    GetVectorAngles(direction, angles);

    DispatchKeyValue(particle, "effect_name", particleName);
    DispatchSpawn(particle);
    TeleportEntity(particle, position, angles, NULL_VECTOR);
    ActivateEntity(particle);
    AcceptEntityInput(particle, "Start");

    CreateTimer(GetRandomFloat(0.65, 1.15), Timer_DeleteParticle, EntIndexToEntRef(particle), TIMER_FLAG_NO_MAPCHANGE);
}

public Action Timer_DeleteParticle(Handle timer, any entityReference)
{
    int particle = EntRefToEntIndex(entityReference);
    if (particle != INVALID_ENT_REFERENCE && IsValidEntity(particle))
    {
        AcceptEntityInput(particle, "Kill");
    }

    return Plugin_Stop;
}

void PaintWorldAroundImpact(const float impactPosition[3], int decalCount, float radius)
{
    if (g_iBloodDecalCount == 0)
    {
        return;
    }

    for (int i = 0; i < decalCount; i++)
    {
        float traceStart[3];
        CopyVector(impactPosition, traceStart);
        traceStart[0] += GetRandomFloat(-18.0, 18.0);
        traceStart[1] += GetRandomFloat(-18.0, 18.0);
        traceStart[2] += GetRandomFloat(-15.0, 30.0);

        float direction[3];
        GetRandomDirection(direction);

        float traceEnd[3];
        traceEnd[0] = traceStart[0] + direction[0] * radius;
        traceEnd[1] = traceStart[1] + direction[1] * radius;
        traceEnd[2] = traceStart[2] + direction[2] * radius;

        TraceAndPaintWorld(traceStart, traceEnd);
    }
}

void PaintFloorPool(const float impactPosition[3], int decalCount)
{
    if (g_iBloodDecalCount == 0)
    {
        return;
    }

    for (int i = 0; i < decalCount; i++)
    {
        float traceStart[3];
        CopyVector(impactPosition, traceStart);
        traceStart[0] += GetRandomFloat(-52.0, 52.0);
        traceStart[1] += GetRandomFloat(-52.0, 52.0);
        traceStart[2] += FLOOR_TRACE_HEIGHT;

        float traceEnd[3];
        CopyVector(traceStart, traceEnd);
        traceEnd[2] -= FLOOR_TRACE_DEPTH;

        TraceAndPaintWorld(traceStart, traceEnd);
    }
}

void TraceAndPaintWorld(const float traceStart[3], const float traceEnd[3])
{
    Handle trace = TR_TraceRayFilterEx(traceStart, traceEnd, MASK_SHOT, RayType_EndPoint, TraceFilter_WorldOnly);

    if (TR_DidHit(trace))
    {
        float hitPosition[3];
        TR_GetEndPosition(hitPosition, trace);

        int decalIndex = g_iBloodDecalIndexes[GetRandomInt(0, g_iBloodDecalCount - 1)];
        TE_Start("World Decal");
        TE_WriteVector("m_vecOrigin", hitPosition);
        TE_WriteNum("m_nIndex", decalIndex);
        TE_SendToAll();
    }

    delete trace;
}

public bool TraceFilter_WorldOnly(int entity, int contentsMask, any data)
{
    return entity == 0;
}

void GetRandomDirection(float direction[3])
{
    do
    {
        direction[0] = GetRandomFloat(-1.0, 1.0);
        direction[1] = GetRandomFloat(-1.0, 1.0);
        direction[2] = GetRandomFloat(-1.0, 1.0);
    }
    while (GetVectorLength(direction) < 0.1);

    NormalizeVector(direction, direction);
}

void PrecacheParticle(const char[] particleName)
{
    int table = FindStringTable("ParticleEffectNames");
    if (table == INVALID_STRING_TABLE)
    {
        return;
    }

    bool wasLocked = LockStringTables(false);

    if (FindStringIndex(table, particleName) == INVALID_STRING_INDEX)
    {
        AddToStringTable(table, particleName);
    }

    LockStringTables(wasLocked);
}

void CopyVector(const float source[3], float destination[3])
{
    destination[0] = source[0];
    destination[1] = source[1];
    destination[2] = source[2];
}

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdkhooks>
#include <sdktools>

#define MAX_TRACKED_ENTITIES 2048
#define TOUCH_GRACE_TIME 1.0

float g_fTransmitUntil[MAX_TRACKED_ENTITIES + 1][MAXPLAYERS + 1];
bool g_bFollowerHooked[MAX_TRACKED_ENTITIES + 1];
bool g_bParentHooked[MAX_TRACKED_ENTITIES + 1];

public Plugin myinfo =
{
    name = "l4d2_rbs_lag",
    author = "ribs",
    description = "Reduces phys_bone_follower network traffic while preserving collision prediction.",
    version = "1.0",
    url = ""
};

public void OnPluginStart()
{
    RequestFrame(HookExistingFollowers);
}

public void OnMapStart()
{
    ResetState();
}

public void OnClientDisconnect(int client)
{
    if (client < 1 || client > MaxClients)
        return;

    for (int entity = MaxClients + 1; entity <= MAX_TRACKED_ENTITIES; entity++)
        g_fTransmitUntil[entity][client] = 0.0;
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (!IsTrackedIndex(entity) || !StrEqual(classname, "phys_bone_follower"))
        return;

    RequestFrame(SetupFollower, EntIndexToEntRef(entity));
}

public void OnEntityDestroyed(int entity)
{
    if (!IsTrackedIndex(entity))
        return;

    g_bFollowerHooked[entity] = false;
    g_bParentHooked[entity] = false;

    for (int client = 1; client <= MaxClients; client++)
        g_fTransmitUntil[entity][client] = 0.0;
}

void HookExistingFollowers(any data)
{
    int entity = -1;

    while ((entity = FindEntityByClassname(entity, "phys_bone_follower")) != -1)
    {
        if (IsTrackedEntity(entity))
            SetupFollower(EntIndexToEntRef(entity));
    }
}

void SetupFollower(any entityRef)
{
    int entity = EntRefToEntIndex(entityRef);
    if (!IsTrackedEntity(entity))
        return;

    if (!g_bFollowerHooked[entity])
    {
        SDKHook(entity, SDKHook_SetTransmit, OnSetTransmit);
        g_bFollowerHooked[entity] = true;
    }

    int owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
    if (!IsTrackedEntity(owner) || g_bParentHooked[owner])
        return;

    SDKHook(owner, SDKHook_TouchPost, OnTouchPost);
    g_bParentHooked[owner] = true;
}

Action OnSetTransmit(int entity, int client)
{
    if (!IsHumanClient(client))
        return Plugin_Continue;

    int owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
    if (!IsTrackedEntity(owner))
        return Plugin_Handled;

    if (g_fTransmitUntil[owner][client] <= GetGameTime())
        return Plugin_Handled;

    return Plugin_Continue;
}

void OnTouchPost(int entity, int other)
{
    if (!IsTrackedEntity(entity) || !IsHumanClient(other))
        return;

    g_fTransmitUntil[entity][other] = GetGameTime() + TOUCH_GRACE_TIME;
}

void ResetState()
{
    for (int entity = 0; entity <= MAX_TRACKED_ENTITIES; entity++)
    {
        g_bFollowerHooked[entity] = false;
        g_bParentHooked[entity] = false;

        for (int client = 1; client <= MaxClients; client++)
            g_fTransmitUntil[entity][client] = 0.0;
    }
}

bool IsHumanClient(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

bool IsTrackedIndex(int entity)
{
    return entity > MaxClients
        && entity < MAX_TRACKED_ENTITIES
        && entity < GetMaxEntities();
}

bool IsTrackedEntity(int entity)
{
    return IsTrackedIndex(entity) && IsValidEntity(entity);
}

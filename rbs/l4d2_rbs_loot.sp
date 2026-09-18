/**
 * l4d2_rbs_loot.sp
 *
 * RBS style loot drops for Tank and Witch deaths.
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <left4dhooks>
#include <multicolors>

#define PLUGIN_VERSION         "1.0.13"
#define L4D2_ZOMBIECLASS_TANK 8
#define ITEM_RELOCATION_LIMIT  8
#define SAFEROOM_KIT_RESERVE   4


public Plugin myinfo =
{
    name = "l4d2_rbs_loot",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, err_max, "l4d2_rbs_loot only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    HookEvent("tank_killed", Event_TankKilled, EventHookMode_Post);
    HookEvent("witch_killed", Event_WitchKilled, EventHookMode_PostNoCopy);
}

public void Event_TankKilled(Event event, const char[] name, bool dontBroadcast)
{
    /*
     * "userid" is the Tank victim's userid. Prefer the Tank client itself
     * while it is still valid; otherwise fall back to the coordinates
     * supplied by the tank_killed event.
     */
    int tank = GetClientOfUserId(event.GetInt("userid"));

    float origin[3];

    if (tank > 0 && tank <= MaxClients && IsClientInGame(tank))
    {
        GetClientAbsOrigin(tank, origin);
    }
    else
    {
        origin[0] = event.GetFloat("x");
        origin[1] = event.GetFloat("y");
        origin[2] = event.GetFloat("z");
    }

    CreateLoot(origin);
}

public void Event_WitchKilled(Event event, const char[] name, bool dontBroadcast)
{
    int witch = FindDeadWitch();

    if (witch == -1)
    {
        return;
    }

    float origin[3];
    GetEntPropVector(witch, Prop_Send, "m_vecOrigin", origin);

    CreateLoot(origin);
}

char g_HealthLoot[][] =
{
    "weapon_first_aid_kit"
};

char g_PillLoot[][] =
{
    "weapon_pain_pills",
    "weapon_adrenaline"
};

char g_ThrowableLoot[][] =
{
    "weapon_pipe_bomb",
    "weapon_molotov",
    "weapon_vomitjar"
};


void CreateLoot(float origin[3])
{
    origin[2] += 10.0;

    // Fixed loot slots:
    // Slot 1: Health
    // Slot 2: Pills/Adrenaline
    // Slot 3: Throwable
    DropLootSlot(origin, g_HealthLoot, sizeof(g_HealthLoot));
    DropLootSlot(origin, g_PillLoot, sizeof(g_PillLoot));
    DropLootSlot(origin, g_ThrowableLoot, sizeof(g_ThrowableLoot));
}

// Always chooses from the complete slot list. Nothing is filtered out.
void DropLootSlot(float origin[3], const char[][] items, int count)
{
    if (count <= 0)
    {
        return;
    }

    char classname[64];
    strcopy(classname, sizeof(classname), items[GetRandomInt(0, count - 1)]);

    // Once there are already more than eight of the selected item, recycle the
    // furthest free world pickup instead of creating another entity.
    if (CountMapItem(classname) > ITEM_RELOCATION_LIMIT)
    {
        TeleportFurthestMapItem(classname, origin);
        return;
    }

    SpawnItem(classname, origin);
}

bool TeleportFurthestMapItem(const char[] classname, float destination[3])
{
    int max = GetMaxEntities();
    int furthestEntity = -1;
    float furthestDistance = -1.0;

    bool isFirstAidKit = StrEqual(classname, "weapon_first_aid_kit");
    int saferoomKitCount = isFirstAidKit ? CountSaferoomKits() : 0;

    for (int entity = MaxClients + 1; entity < max; entity++)
    {
        if (!IsValidEntity(entity))
        {
            continue;
        }

        char entityName[64];
        GetEntityClassname(entity, entityName, sizeof(entityName));

        if (!StrEqual(entityName, classname))
        {
            continue;
        }

        // Never relocate an item that is currently owned/carried.
        if (!IsFreeWorldPickup(entity))
        {
            continue;
        }

        // Match btransfer's checkpoint rule. Keep four first-aid kits protected
        // inside the starting saferoom. Surplus saferoom kits may be recycled.
        if (isFirstAidKit
            && saferoomKitCount <= SAFEROOM_KIT_RESERVE
            && IsEntityInStartingSaferoom(entity))
        {
            continue;
        }

        float itemOrigin[3];
        if (!GetEntityOrigin(entity, itemOrigin))
        {
            continue;
        }

        float distance = GetVectorDistance(itemOrigin, destination, true);
        if (distance <= furthestDistance)
        {
            continue;
        }

        furthestEntity = entity;
        furthestDistance = distance;
    }

    if (furthestEntity == -1)
    {
        return false;
    }

    TeleportEntity(furthestEntity, destination, NULL_VECTOR, NULL_VECTOR);
    return true;
}

int CountSaferoomKits()
{
    int count = 0;
    int max = GetMaxEntities();

    for (int entity = MaxClients + 1; entity < max; entity++)
    {
        if (!IsValidEntity(entity))
        {
            continue;
        }

        char entityName[64];
        GetEntityClassname(entity, entityName, sizeof(entityName));

        if (!StrEqual(entityName, "weapon_first_aid_kit")
            || !IsFreeWorldPickup(entity)
            || !IsEntityInStartingSaferoom(entity))
        {
            continue;
        }

        count++;
    }

    return count;
}

bool IsFreeWorldPickup(int entity)
{
    if (!HasEntProp(entity, Prop_Send, "m_hOwnerEntity"))
    {
        return true;
    }

    return GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity") == -1;
}

bool IsEntityInStartingSaferoom(int entity)
{
    float origin[3];
    if (!GetEntityOrigin(entity, origin))
    {
        return false;
    }

    // Same checkpoint test used by btransfer.
    return L4D_IsPositionInFirstCheckpoint(origin);
}

bool GetEntityOrigin(int entity, float origin[3])
{
    if (HasEntProp(entity, Prop_Send, "m_vecOrigin"))
    {
        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", origin);
        return true;
    }

    if (HasEntProp(entity, Prop_Data, "m_vecOrigin"))
    {
        GetEntPropVector(entity, Prop_Data, "m_vecOrigin", origin);
        return true;
    }

    return false;
}

bool SpawnItem(const char[] classname, float origin[3])
{
    int entity = CreateEntityByName(classname);

    if (entity == -1)
    {
        return false;
    }

    DispatchKeyValue(entity, "spawn_without_director", "1");
    DispatchKeyValue(entity, "solid", "6");

    TeleportEntity(entity, origin, NULL_VECTOR, NULL_VECTOR);

    if (!DispatchSpawn(entity))
    {
        AcceptEntityInput(entity, "Kill");
        return false;
    }

    return true;
}

int FindDeadWitch()
{
    int max = GetMaxEntities();

    for (int i = MaxClients + 1; i < max; i++)
    {
        if (!IsValidEntity(i))
            continue;

        char classname[64];
        GetEntityClassname(i, classname, sizeof(classname));

        if (StrEqual(classname, "witch"))
            return i;
    }

    return -1;
}

int CountMapItem(const char[] classname)
{
    int count = 0;
    int max = GetMaxEntities();

    for (int i = MaxClients + 1; i < max; i++)
    {
        if (!IsValidEntity(i))
            continue;

        char entityName[64];
        GetEntityClassname(i, entityName, sizeof(entityName));

        if (StrEqual(entityName, classname))
        {
            count++;
        }
    }

    return count;
}

/**
 * l4d2_rbs_survival.sp
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <multicolors>

#define PLUGIN_VERSION         "1.6.2"

#define MAX_SAVED_ITEMS        512
#define ITEM_CHECK_DISTANCE    32.0
#define SNAPSHOT_DELAY         2.0
#define REFILL_DELAY           0.5
#define BONUS_SPAWN_DELAY      2.5
#define BONUS_M60_COUNT        4
#define TEAM_SURVIVOR          2
#define TEAM_INFECTED          3
#define SLOT_HEALTH_ITEM        3
#define SLOT_TEMP_HEALTH        4
#define L4D2_ZOMBIECLASS_TANK  8

char  g_sSavedClass[MAX_SAVED_ITEMS][64];
char  g_sSavedMelee[MAX_SAVED_ITEMS][32];
float g_vSavedOrigin[MAX_SAVED_ITEMS][3];
float g_vSavedAngles[MAX_SAVED_ITEMS][3];
int   g_iSavedItems = 0;

bool g_bSnapshotReady = false;
Handle g_hSnapshotTimer = null;
Handle g_hRefillTimer = null;
Handle g_hBonusSpawnTimer = null;
bool g_bBonusSpawnDone = false;

ConVar g_hGameMode = null;
ConVar g_hDebug = null;


enum AnnouncementLanguage
{
    Language_English = 0,
    Language_Portuguese,
    Language_Spanish,
    Language_Count
};

char g_sTankSlainMessage[Language_Count][192] =
{
    "\x04[RBS SURVIVAL]\x01 The Tank is slain! Supplies have been restocked.",
    "\x04[RBS SURVIVAL]\x01 O Tank foi derrotado! Os suprimentos foram reabastecidos.",
    "\x04[RBS SURVIVAL]\x01 ¡El Tank ha sido derrotado! Los suministros han sido reabastecidos."
};

public Plugin myinfo =
{
    name = "l4d2_rbs_survival",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
    EngineVersion engine = GetEngineVersion();

    if (engine != Engine_Left4Dead2)
    {
        strcopy(error, err_max, "l4d2_rbs_survival only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    g_hDebug = CreateConVar(
        "l4d2_rbs_survival_debug",
        "0",
        "Enable debug logging for l4d2_rbs_survival. 0=off, 1=on.",
        FCVAR_NOTIFY,
        true, 0.0,
        true, 1.0
    );

    DebugLog("OnPluginStart: plugin loaded.");

    g_hGameMode = FindConVar("mp_gamemode");

    if (g_hGameMode == null)
    {
        DebugLog("OnPluginStart: ERROR - could not find mp_gamemode ConVar. Plugin will not operate.");
    }
    else
    {
        char gamemode[32];
        g_hGameMode.GetString(gamemode, sizeof(gamemode));
        DebugLog("OnPluginStart: mp_gamemode currently '%s'. Survival=%d.", gamemode, IsSurvivalMode());
    }

    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("tank_killed", Event_TankKilled, EventHookMode_PostNoCopy);

    DebugLog("OnPluginStart: hooked round_start and tank_killed.");
}

public void OnMapStart()
{
    DebugLog("OnMapStart: clearing old snapshot/timers.");

    ClearSnapshot();
    KillSnapshotTimer();
    KillRefillTimer();
    KillBonusSpawnTimer();

    g_bBonusSpawnDone = false;

    if (IsSurvivalMode())
    {
        DebugLog("OnMapStart: Survival detected. Starting snapshot timer and M60 bonus timer.");
        StartSnapshotTimer();
        StartBonusSpawnTimer();
    }
    else
    {
        DebugLog("OnMapStart: not Survival. Plugin stays inactive on this map.");
    }
}

public void OnMapEnd()
{
    DebugLog("OnMapEnd: clearing snapshot and killing timers.");

    ClearSnapshot();
    KillSnapshotTimer();
    KillRefillTimer();
    KillBonusSpawnTimer();

    g_bBonusSpawnDone = false;
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    DebugLog("Event_RoundStart: received round_start. Clearing old snapshot/timers.");

    ClearSnapshot();
    KillSnapshotTimer();
    KillRefillTimer();
    KillBonusSpawnTimer();

    // Survival rounds can restart without changing the map.
    // Reset this so bonus M60s spawn again after a wipe/lost round.
    g_bBonusSpawnDone = false;

    if (IsSurvivalMode())
    {
        DebugLog("Event_RoundStart: Survival detected. Starting snapshot timer and M60 bonus timer.");
        StartSnapshotTimer();
        StartBonusSpawnTimer();
    }
    else
    {
        DebugLog("Event_RoundStart: not Survival. No snapshot or bonus M60s will be made.");
    }
}

public void Event_TankKilled(Event event, const char[] name, bool dontBroadcast)
{
    DebugLog("Event_TankKilled: received tank_killed.");

    if (!IsSurvivalMode())
    {
        DebugLog("Event_TankKilled: ignored because current mode is not Survival. Clearing state just in case.");
        ClearSnapshot();
        KillSnapshotTimer();
        KillRefillTimer();
        KillBonusSpawnTimer();
        return;
    }

    DebugLog("Event_TankKilled: Survival Tank death confirmed. Killing non-Tank special infected.");
    KillNonTankSpecialInfected();

    DebugLog("Event_TankKilled: starting refill timer %.2f sec. SnapshotReady=%d SavedItems=%d.",
        REFILL_DELAY,
        g_bSnapshotReady,
        g_iSavedItems);

    // Survivor medkits/adrenaline do not depend on the map-resource snapshot,
    // so always run the refill timer even if the snapshot was not ready yet.
    KillRefillTimer();
    g_hRefillTimer = CreateTimer(REFILL_DELAY, Timer_RefillMissingResources, _, TIMER_FLAG_NO_MAPCHANGE);

    if (g_hRefillTimer == null)
    {
        DebugLog("Event_TankKilled: ERROR - failed to create refill timer.");
        return;
    }

    AnnounceTankSlain();
}


void AnnounceTankSlain()
{
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsClientInGame(recipient) || IsFakeClient(recipient))
        {
            continue;
        }

        AnnouncementLanguage language = GetAnnouncementLanguage(recipient);
        CPrintToChat(recipient, "%s", g_sTankSlainMessage[language]);
    }
}

AnnouncementLanguage GetAnnouncementLanguage(int client)
{
    int language = GetClientLanguage(client);

    char code[16];
    char languageName[64];
    GetLanguageInfo(language, code, sizeof(code), languageName, sizeof(languageName));

    if (StrEqual(code, "bp", false)
        || StrContains(code, "pt", false) == 0)
    {
        return Language_Portuguese;
    }

    if (StrContains(code, "es", false) == 0)
    {
        return Language_Spanish;
    }

    return Language_English;
}

void KillNonTankSpecialInfected()
{
    if (!IsSurvivalMode())
    {
        DebugLog("KillNonTankSpecialInfected: ignored because current mode is not Survival.");
        return;
    }

    int killed = 0;
    int skippedTanks = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client) || GetClientTeam(client) != TEAM_INFECTED || !IsPlayerAlive(client))
        {
            continue;
        }

        int zombieClass = GetEntProp(client, Prop_Send, "m_zombieClass");

        if (zombieClass == L4D2_ZOMBIECLASS_TANK)
        {
            skippedTanks++;
            DebugLog("KillNonTankSpecialInfected: skipping Tank client=%d.", client);
            continue;
        }

        DebugLog("KillNonTankSpecialInfected: killing infected client=%d zombieClass=%d.", client, zombieClass);

        ForcePlayerSuicide(client);
        killed++;
    }

    DebugLog("KillNonTankSpecialInfected: DONE. killed=%d skippedTanks=%d.", killed, skippedTanks);
}

void StartSnapshotTimer()
{
    DebugLog("StartSnapshotTimer: killing old snapshot timer, then creating new %.2f sec timer.", SNAPSHOT_DELAY);

    KillSnapshotTimer();

    g_hSnapshotTimer = CreateTimer(SNAPSHOT_DELAY, Timer_SaveMapResources, _, TIMER_FLAG_NO_MAPCHANGE);

    if (g_hSnapshotTimer == null)
    {
        DebugLog("StartSnapshotTimer: ERROR - failed to create snapshot timer.");
    }
    else
    {
        DebugLog("StartSnapshotTimer: snapshot timer created.");
    }
}

void KillSnapshotTimer()
{
    if (g_hSnapshotTimer != null)
    {
        DebugLog("KillSnapshotTimer: killing active snapshot timer.");
        KillTimer(g_hSnapshotTimer);
        g_hSnapshotTimer = null;
    }
    else
    {
        DebugLog("KillSnapshotTimer: no snapshot timer to kill.");
    }
}

void KillRefillTimer()
{
    if (g_hRefillTimer != null)
    {
        DebugLog("KillRefillTimer: killing active refill timer.");
        KillTimer(g_hRefillTimer);
        g_hRefillTimer = null;
    }
    else
    {
        DebugLog("KillRefillTimer: no refill timer to kill.");
    }
}

void StartBonusSpawnTimer()
{
    DebugLog("StartBonusSpawnTimer: requested. BonusSpawnDone=%d delay=%.2f.", g_bBonusSpawnDone, BONUS_SPAWN_DELAY);

    if (g_bBonusSpawnDone)
    {
        DebugLog("StartBonusSpawnTimer: M60 bonus already spawned this round. Ignoring request.");
        return;
    }

    KillBonusSpawnTimer();

    g_hBonusSpawnTimer = CreateTimer(BONUS_SPAWN_DELAY, Timer_SpawnAmmoCacheBonusM60s, _, TIMER_FLAG_NO_MAPCHANGE);

    if (g_hBonusSpawnTimer == null)
    {
        DebugLog("StartBonusSpawnTimer: ERROR - failed to create M60 bonus spawn timer.");
    }
    else
    {
        DebugLog("StartBonusSpawnTimer: M60 bonus spawn timer created.");
    }
}

void KillBonusSpawnTimer()
{
    if (g_hBonusSpawnTimer != null)
    {
        DebugLog("KillBonusSpawnTimer: killing active M60 bonus spawn timer.");
        KillTimer(g_hBonusSpawnTimer);
        g_hBonusSpawnTimer = null;
    }
    else
    {
        DebugLog("KillBonusSpawnTimer: no M60 bonus timer to kill.");
    }
}

Action Timer_SpawnAmmoCacheBonusM60s(Handle timer)
{
    DebugLog("Timer_SpawnAmmoCacheBonusM60s: M60 bonus timer fired.");

    g_hBonusSpawnTimer = null;

    if (g_bBonusSpawnDone)
    {
        DebugLog("Timer_SpawnAmmoCacheBonusM60s: aborting because M60 bonus already spawned this round.");
        return Plugin_Stop;
    }

    if (!IsSurvivalMode())
    {
        DebugLog("Timer_SpawnAmmoCacheBonusM60s: aborting because mode is not Survival.");
        return Plugin_Stop;
    }

    int ammoCaches = 0;
    int totalCreated = 0;
    int totalFailed = 0;

    int entity = -1;
    while ((entity = FindEntityByClassname(entity, "weapon_ammo_spawn")) != INVALID_ENT_REFERENCE)
    {
        if (!IsValidEntity(entity))
        {
            DebugLog("Timer_SpawnAmmoCacheBonusM60s: found invalid weapon_ammo_spawn entity=%d. Skipping.", entity);
            continue;
        }

        ammoCaches++;

        float origin[3];
        float angles[3];

        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", origin);
        GetEntPropVector(entity, Prop_Send, "m_angRotation", angles);

        DebugLog("Timer_SpawnAmmoCacheBonusM60s: ammo cache #%d entity=%d origin=%.2f %.2f %.2f angles=%.2f %.2f %.2f.",
            ammoCaches,
            entity,
            origin[0], origin[1], origin[2],
            angles[0], angles[1], angles[2]);

        int created = 0;
        int failed = 0;

        SpawnM60sAtAmmoCache(entity, origin, angles, created, failed);

        totalCreated += created;
        totalFailed += failed;

        DebugLog("Timer_SpawnAmmoCacheBonusM60s: ammo cache #%d done. created=%d failed=%d.", ammoCaches, created, failed);
    }

    g_bBonusSpawnDone = true;

    DebugLog("Timer_SpawnAmmoCacheBonusM60s: DONE. ammoCaches=%d totalCreated=%d totalFailed=%d. BonusSpawnDone=%d.",
        ammoCaches, totalCreated, totalFailed, g_bBonusSpawnDone);

    return Plugin_Stop;
}

void SpawnM60sAtAmmoCache(int ammoCache, const float origin[3], const float angles[3], int &created, int &failed)
{
    DebugLog("SpawnM60sAtAmmoCache: ammoCache=%d spawning %d M60s.", ammoCache, BONUS_M60_COUNT);

    float offsets[4][3] =
    {
        {  48.0,   0.0, 10.0 },
        { -48.0,   0.0, 10.0 },
        {   0.0,  48.0, 10.0 },
        {   0.0, -48.0, 10.0 }
    };

    float itemAngles[3];
    itemAngles[0] = 0.0;
    itemAngles[1] = angles[1];
    itemAngles[2] = 0.0;

    for (int i = 0; i < BONUS_M60_COUNT; i++)
    {
        float itemOrigin[3];

        ApplyYawOffset(origin, angles[1], offsets[i], itemOrigin);

        DebugLog("SpawnM60sAtAmmoCache: spawning M60 #%d near ammoCache=%d at %.2f %.2f %.2f.",
            i + 1,
            ammoCache,
            itemOrigin[0],
            itemOrigin[1],
            itemOrigin[2]);

        if (CreateBonusM60(itemOrigin, itemAngles))
        {
            created++;
        }
        else
        {
            failed++;
        }
    }
}

bool CreateBonusM60(const float origin[3], const float angles[3])
{
    int entity = CreateEntityByName("weapon_rifle_m60");

    if (entity == -1)
    {
        DebugLog("CreateBonusM60: ERROR - CreateEntityByName failed.");
        return false;
    }

    DispatchKeyValue(entity, "spawn_without_director", "1");
    DispatchKeyValue(entity, "count", "1");
    DispatchKeyValue(entity, "solid", "6");

    TeleportEntity(entity, origin, angles, NULL_VECTOR);

    if (!DispatchSpawn(entity))
    {
        DebugLog("CreateBonusM60: ERROR - DispatchSpawn failed for entity=%d. Removing entity.", entity);
        AcceptEntityInput(entity, "Kill");
        return false;
    }

    DebugLog("CreateBonusM60: SUCCESS entity=%d origin=%.2f %.2f %.2f.",
        entity,
        origin[0],
        origin[1],
        origin[2]);

    return true;
}

void ApplyYawOffset(const float base[3], float yaw, const float offset[3], float output[3])
{
    float radians = DegToRad(yaw);
    float cosine = Cosine(radians);
    float sine = Sine(radians);

    output[0] = base[0] + (offset[0] * cosine) - (offset[1] * sine);
    output[1] = base[1] + (offset[0] * sine) + (offset[1] * cosine);
    output[2] = base[2] + offset[2];
}

Action Timer_SaveMapResources(Handle timer)
{
    DebugLog("Timer_SaveMapResources: snapshot timer fired.");

    g_hSnapshotTimer = null;

    ClearSnapshot();

    if (!IsSurvivalMode())
    {
        DebugLog("Timer_SaveMapResources: aborting because mode is not Survival.");
        return Plugin_Stop;
    }

    int maxEntities = GetMaxEntities();
    int scanned = 0;
    int matched = 0;
    int skippedInvalid = 0;

    DebugLog("Timer_SaveMapResources: scanning entities from %d to %d.", MaxClients + 1, maxEntities - 1);

    for (int entity = MaxClients + 1; entity < maxEntities; entity++)
    {
        if (!IsValidEntity(entity))
        {
            skippedInvalid++;
            continue;
        }

        scanned++;

        char classname[64];
        GetEntityClassname(entity, classname, sizeof(classname));

        if (!IsSafeResourceClass(classname))
        {
            continue;
        }

        matched++;

        DebugLog("Timer_SaveMapResources: matched safe resource entity=%d classname=%s.", entity, classname);

        SaveResourceEntity(entity, classname);
    }

    g_bSnapshotReady = true;

    DebugLog("Timer_SaveMapResources: DONE. scanned=%d invalidSkipped=%d matched=%d saved=%d.",
        scanned,
        skippedInvalid,
        matched,
        g_iSavedItems);

    return Plugin_Stop;
}

Action Timer_RefillMissingResources(Handle timer)
{
    ClearSnapshot();
    return Plugin_Stop;

    DebugLog("Timer_RefillMissingResources: refill timer fired.");

    g_hRefillTimer = null;

    if (!IsSurvivalMode())
    {
        DebugLog("Timer_RefillMissingResources: aborting because mode is not Survival. Clearing snapshot.");
        ClearSnapshot();
        return Plugin_Stop;
    }

    GiveMissingSurvivorSupplies();

    if (!g_bSnapshotReady)
    {
        DebugLog("Timer_RefillMissingResources: map-resource snapshot is not ready. Survivor supplies were still processed. SavedItems=%d.",
            g_iSavedItems);
        return Plugin_Stop;
    }

    int existing = 0;
    int missing = 0;
    int created = 0;
    int failed = 0;
    bool resourceExists[MAX_SAVED_ITEMS];

    DebugLog("Timer_RefillMissingResources: checking %d saved items.", g_iSavedItems);

    MarkExistingSavedResources(resourceExists);

    for (int i = 0; i < g_iSavedItems; i++)
    {
        DebugLog("Timer_RefillMissingResources: checking index=%d class=%s origin=%.2f %.2f %.2f.",
            i,
            g_sSavedClass[i],
            g_vSavedOrigin[i][0],
            g_vSavedOrigin[i][1],
            g_vSavedOrigin[i][2]);

        if (resourceExists[i])
        {
            existing++;

            DebugLog("Timer_RefillMissingResources: index=%d already exists. Skipping.", i);

            continue;
        }

        missing++;

        DebugLog("Timer_RefillMissingResources: index=%d missing. Attempting recreate.", i);

        if (CreateSavedResource(i))
        {
            created++;

            DebugLog("Timer_RefillMissingResources: index=%d recreated successfully.", i);
        }
        else
        {
            failed++;

            DebugLog("Timer_RefillMissingResources: ERROR - index=%d failed to recreate.", i);
        }
    }

    DebugLog("Timer_RefillMissingResources: DONE. existing=%d missing=%d created=%d failed=%d.",
        existing,
        missing,
        created,
        failed);

    return Plugin_Stop;
}

void GiveMissingSurvivorSupplies()
{
    int medkitsGiven = 0;
    int adrenalineGiven = 0;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client) || GetClientTeam(client) != TEAM_SURVIVOR || !IsPlayerAlive(client))
        {
            continue;
        }

        // Slot 3 is shared by first-aid kits and defibrillators. Do not replace
        // an existing defibrillator; only give a medkit when the slot is empty.
        if (GetPlayerWeaponSlot(client, SLOT_HEALTH_ITEM) == -1)
        {
            int medkit = GivePlayerItem(client, "weapon_first_aid_kit");

            if (medkit != -1)
            {
                medkitsGiven++;
                DebugLog("GiveMissingSurvivorSupplies: gave medkit to client=%d.", client);
            }
            else
            {
                DebugLog("GiveMissingSurvivorSupplies: ERROR - failed to give medkit to client=%d.", client);
            }
        }

        // Slot 4 is shared by pain pills and adrenaline. Preserve anything the
        // survivor already carries and give adrenaline only when the slot is empty.
        if (GetPlayerWeaponSlot(client, SLOT_TEMP_HEALTH) == -1)
        {
            int adrenaline = GivePlayerItem(client, "weapon_adrenaline");

            if (adrenaline != -1)
            {
                adrenalineGiven++;
                DebugLog("GiveMissingSurvivorSupplies: gave adrenaline to client=%d.", client);
            }
            else
            {
                DebugLog("GiveMissingSurvivorSupplies: ERROR - failed to give adrenaline to client=%d.", client);
            }
        }
    }

    DebugLog("GiveMissingSurvivorSupplies: DONE. medkitsGiven=%d adrenalineGiven=%d.",
        medkitsGiven,
        adrenalineGiven);
}

void SaveResourceEntity(int entity, const char[] classname)
{
    if (g_iSavedItems >= MAX_SAVED_ITEMS)
    {
        DebugLog("SaveResourceEntity: ERROR - max saved items reached (%d). Skipping entity=%d class=%s.",
            MAX_SAVED_ITEMS,
            entity,
            classname);

        return;
    }

    char meleeScript[32];
    meleeScript[0] = '\0';

    if (IsMeleeClass(classname))
    {
        DebugLog("SaveResourceEntity: entity=%d is melee class=%s. Reading melee script.", entity, classname);

        GetMeleeScriptName(entity, meleeScript, sizeof(meleeScript));

        if (meleeScript[0] == '\0')
        {
            DebugLog("SaveResourceEntity: entity=%d melee script empty. Trying random map melee fallback.", entity);

            GetRandomMeleeScriptName(meleeScript, sizeof(meleeScript));
        }

        if (meleeScript[0] == '\0')
        {
            DebugLog("SaveResourceEntity: SKIP entity=%d class=%s because no valid melee script was found.",
                entity,
                classname);

            return;
        }

        DebugLog("SaveResourceEntity: entity=%d melee script resolved as '%s'.", entity, meleeScript);
    }

    strcopy(g_sSavedClass[g_iSavedItems], sizeof(g_sSavedClass[]), classname);
    strcopy(g_sSavedMelee[g_iSavedItems], sizeof(g_sSavedMelee[]), meleeScript);

    GetEntPropVector(entity, Prop_Send, "m_vecOrigin", g_vSavedOrigin[g_iSavedItems]);
    GetEntPropVector(entity, Prop_Send, "m_angRotation", g_vSavedAngles[g_iSavedItems]);

    DebugLog("SaveResourceEntity: saved index=%d entity=%d class=%s melee=%s origin=%.2f %.2f %.2f angles=%.2f %.2f %.2f.",
        g_iSavedItems,
        entity,
        g_sSavedClass[g_iSavedItems],
        g_sSavedMelee[g_iSavedItems],
        g_vSavedOrigin[g_iSavedItems][0],
        g_vSavedOrigin[g_iSavedItems][1],
        g_vSavedOrigin[g_iSavedItems][2],
        g_vSavedAngles[g_iSavedItems][0],
        g_vSavedAngles[g_iSavedItems][1],
        g_vSavedAngles[g_iSavedItems][2]);

    g_iSavedItems++;
}

void MarkExistingSavedResources(bool resourceExists[MAX_SAVED_ITEMS])
{
    static const char resourceClasses[][] =
    {
        "weapon_molotov_spawn",
        "weapon_molotov",
        "weapon_vomitjar_spawn",
        "weapon_vomitjar"
    };

    for (int i = 0; i < g_iSavedItems; i++)
    {
        resourceExists[i] = false;
    }

    int candidatesChecked = 0;
    int savedSpotsFound = 0;

    // Scan each supported classname once, then compare those few candidates to
    // the saved locations. This keeps the work bounded even when the overall
    // entity count becomes very large late in a Survival round.
    for (int classIndex = 0; classIndex < sizeof(resourceClasses); classIndex++)
    {
        int entity = -1;

        while ((entity = FindEntityByClassname(entity, resourceClasses[classIndex])) != INVALID_ENT_REFERENCE)
        {
            if (!IsValidEntity(entity))
            {
                continue;
            }

            candidatesChecked++;

            float origin[3];
            GetEntPropVector(entity, Prop_Send, "m_vecOrigin", origin);

            for (int i = 0; i < g_iSavedItems; i++)
            {
                if (resourceExists[i] || !StrEqual(g_sSavedClass[i], resourceClasses[classIndex], false))
                {
                    continue;
                }

                if (GetVectorDistance(origin, g_vSavedOrigin[i]) <= ITEM_CHECK_DISTANCE)
                {
                    resourceExists[i] = true;
                    savedSpotsFound++;

                    DebugLog("MarkExistingSavedResources: FOUND index=%d class=%s entity=%d.",
                        i,
                        resourceClasses[classIndex],
                        entity);
                }
            }
        }
    }

    DebugLog("MarkExistingSavedResources: DONE. candidatesChecked=%d savedSpotsFound=%d.",
        candidatesChecked,
        savedSpotsFound);
}

bool CreateSavedResource(int index)
{
    DebugLog("CreateSavedResource: index=%d class=%s melee=%s.",
        index,
        g_sSavedClass[index],
        g_sSavedMelee[index]);

    if (IsMeleeClass(g_sSavedClass[index]))
    {
        DebugLog("CreateSavedResource: index=%d routed to CreateMeleeWeapon.", index);

        return CreateMeleeWeapon(index);
    }

    int entity = CreateEntityByName(g_sSavedClass[index]);

    if (entity == -1)
    {
        DebugLog("CreateSavedResource: ERROR - CreateEntityByName failed for class=%s index=%d.",
            g_sSavedClass[index],
            index);

        return false;
    }

    DebugLog("CreateSavedResource: created raw entity=%d class=%s index=%d. Applying keyvalues.",
        entity,
        g_sSavedClass[index],
        index);

    DispatchKeyValue(entity, "spawn_without_director", "1");
    DispatchKeyValue(entity, "count", "1");
    DispatchKeyValue(entity, "solid", "6");

    DebugLog("CreateSavedResource: teleporting entity=%d to %.2f %.2f %.2f angles %.2f %.2f %.2f.",
        entity,
        g_vSavedOrigin[index][0],
        g_vSavedOrigin[index][1],
        g_vSavedOrigin[index][2],
        g_vSavedAngles[index][0],
        g_vSavedAngles[index][1],
        g_vSavedAngles[index][2]);

    TeleportEntity(entity, g_vSavedOrigin[index], g_vSavedAngles[index], NULL_VECTOR);

    if (!DispatchSpawn(entity))
    {
        DebugLog("CreateSavedResource: ERROR - DispatchSpawn failed for entity=%d class=%s index=%d. Removing entity.",
            entity,
            g_sSavedClass[index],
            index);

        AcceptEntityInput(entity, "Kill");

        return false;
    }

    DebugLog("CreateSavedResource: SUCCESS entity=%d class=%s index=%d.",
        entity,
        g_sSavedClass[index],
        index);

    return true;
}

bool CreateMeleeWeapon(int index)
{
    DebugLog("CreateMeleeWeapon: index=%d meleeScript='%s'.",
        index,
        g_sSavedMelee[index]);

    if (g_sSavedMelee[index][0] == '\0')
    {
        DebugLog("CreateMeleeWeapon: ERROR - empty melee script for index=%d.", index);

        return false;
    }

    int entity = CreateEntityByName("weapon_melee");

    if (entity == -1)
    {
        DebugLog("CreateMeleeWeapon: ERROR - CreateEntityByName failed for melee='%s' index=%d.",
            g_sSavedMelee[index],
            index);

        return false;
    }

    DebugLog("CreateMeleeWeapon: created raw melee entity=%d. Applying script '%s'.",
        entity,
        g_sSavedMelee[index]);

    DispatchKeyValue(entity, "solid", "6");
    DispatchKeyValue(entity, "melee_script_name", g_sSavedMelee[index]);

    DebugLog("CreateMeleeWeapon: teleporting entity=%d to %.2f %.2f %.2f angles %.2f %.2f %.2f.",
        entity,
        g_vSavedOrigin[index][0],
        g_vSavedOrigin[index][1],
        g_vSavedOrigin[index][2],
        g_vSavedAngles[index][0],
        g_vSavedAngles[index][1],
        g_vSavedAngles[index][2]);

    TeleportEntity(entity, g_vSavedOrigin[index], g_vSavedAngles[index], NULL_VECTOR);

    if (!DispatchSpawn(entity))
    {
        DebugLog("CreateMeleeWeapon: ERROR - DispatchSpawn failed for entity=%d melee='%s' index=%d. Removing entity.",
            entity,
            g_sSavedMelee[index],
            index);

        AcceptEntityInput(entity, "Kill");

        return false;
    }

    DebugLog("CreateMeleeWeapon: SUCCESS entity=%d melee='%s' index=%d.",
        entity,
        g_sSavedMelee[index],
        index);

    return true;
}

void ClearSnapshot()
{
    DebugLog("ClearSnapshot: clearing %d saved items. SnapshotReady was %d.",
        g_iSavedItems,
        g_bSnapshotReady);

    g_iSavedItems = 0;
    g_bSnapshotReady = false;

    for (int i = 0; i < MAX_SAVED_ITEMS; i++)
    {
        g_sSavedClass[i][0] = '\0';
        g_sSavedMelee[i][0] = '\0';

        g_vSavedOrigin[i][0] = 0.0;
        g_vSavedOrigin[i][1] = 0.0;
        g_vSavedOrigin[i][2] = 0.0;

        g_vSavedAngles[i][0] = 0.0;
        g_vSavedAngles[i][1] = 0.0;
        g_vSavedAngles[i][2] = 0.0;
    }

    DebugLog("ClearSnapshot: done.");
}

bool IsSurvivalMode()
{
    if (g_hGameMode == null)
    {
        DebugLog("IsSurvivalMode: mp_gamemode ConVar is null -> false.");

        return false;
    }

    char gamemode[32];
    g_hGameMode.GetString(gamemode, sizeof(gamemode));

    bool survival = StrEqual(gamemode, "survival", false);

    DebugLog("IsSurvivalMode: mp_gamemode='%s' survival=%d.", gamemode, survival);

    return survival;
}

bool IsMeleeClass(const char[] classname)
{
    return StrEqual(classname, "weapon_melee", false) || StrEqual(classname, "weapon_melee_spawn", false);
}

void GetMeleeScriptName(int entity, char[] buffer, int maxlen)
{
    buffer[0] = '\0';

    DebugLog("GetMeleeScriptName: entity=%d checking m_strMapSetScriptName.", entity);

    if (HasEntProp(entity, Prop_Data, "m_strMapSetScriptName"))
    {
        GetEntPropString(entity, Prop_Data, "m_strMapSetScriptName", buffer, maxlen);

        DebugLog("GetMeleeScriptName: entity=%d m_strMapSetScriptName='%s'.", entity, buffer);
    }
    else
    {
        DebugLog("GetMeleeScriptName: entity=%d has no m_strMapSetScriptName property.", entity);
    }
}

void GetRandomMeleeScriptName(char[] buffer, int maxlen)
{
    buffer[0] = '\0';

    DebugLog("GetRandomMeleeScriptName: looking for MeleeWeapons string table.");

    int table = FindStringTable("MeleeWeapons");

    if (table == -1)
    {
        DebugLog("GetRandomMeleeScriptName: ERROR - MeleeWeapons string table not found.");

        return;
    }

    int count = GetStringTableNumStrings(table);

    DebugLog("GetRandomMeleeScriptName: MeleeWeapons count=%d.", count);

    if (count <= 0)
    {
        DebugLog("GetRandomMeleeScriptName: ERROR - MeleeWeapons table is empty.");

        return;
    }

    int randomIndex = GetRandomInt(0, count - 1);

    ReadStringTable(table, randomIndex, buffer, maxlen);

    DebugLog("GetRandomMeleeScriptName: selected tableIndex=%d melee='%s'.", randomIndex, buffer);
}

bool IsSafeResourceClass(const char[] classname)
{
    // Only these map resources are snapshotted and restored after a Tank dies.
    // Medkits and adrenaline are handled directly per survivor instead.
    if (StrEqual(classname, "weapon_molotov_spawn", false)) return true;
    if (StrEqual(classname, "weapon_molotov", false)) return true;
    if (StrEqual(classname, "weapon_vomitjar_spawn", false)) return true;
    if (StrEqual(classname, "weapon_vomitjar", false)) return true;

    return false;
}

void DebugLog(const char[] format, any ...)
{
    if (g_hDebug == null || !g_hDebug.BoolValue)
    {
        return;
    }

    char buffer[256];
    VFormat(buffer, sizeof(buffer), format, 2);

    PrintToServer("[RBS SURVIVAL DEBUG] %s", buffer);
}
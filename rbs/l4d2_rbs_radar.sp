#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS RADAR - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in
 *    the source filename.
 * 3. Deliver complete source-only updates. Do not compile this plugin.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. This plugin supports Left 4 Dead 2 only.
 * 6. Use only SourceMod and SDKTools; no unnecessary external dependencies.
 * 7. sm_radar toggles a personal radar. Only the enabled client hears sounds.
 * 8. One global timer scans all supported world items and checks every enabled
 *    player once per second. Only groups within RADAR_MAX_DISTANCE are eligible.
 * 9. Items within RADAR_ITEM_GROUP_RADIUS of a group's anchor are treated as
 *    one item group. Only one group can beep for each player: the closest
 *    eligible group, or the currently approached group while it is locked.
 * 10. Play animation/10_sec_half_beeps.wav with a global 10-second cooldown
 *     per player. At least 10 seconds must pass between any two audio sends.
 * 11. When the player comes within RADAR_FOUND_DISTANCE of a group, mark it
 *     as being investigated, but keep it as the player's locked active group.
 *     Continue its normal audio cadence and do not switch to another group.
 * 12. Only after the player moves beyond RADAR_LEAVE_DISTANCE from that group
 *     is it marked found and permanently silenced for that radar session.
 * 13. Group discovery and audio cooldowns are independent for every player.
 * 14. Radar is proximity-only. There are no line-of-sight traces or aim checks.
 * 15. Item recognition follows RBS VOCALIZE's weapon_spawn IDs, classnames
 *     and world-model checks.
 * 16. Turning the radar off/on resets that player's group states and cooldown.
 *     Disconnect, map end and plugin end also clear player state.
 *
 * CHANGELOG:
 * 1.11 - Reduced the maximum item detection radius from 1,200 to 600 units.
 *        After abandoning an investigated group, the next closest undiscovered
 *        group within that radius is selected on the same scan. No distant
 *        group can trigger audio; the player must move within range first.
 * 1.10 - Added an approached/investigating state. The active group remains
 *        locked and can continue its 10-second audio cadence until the player
 *        leaves its area. Only then is it marked found. Added a global
 *        per-player 10-second send cooldown to prevent back-to-back groups.
 * 1.09 - Removed the close-range sound. Groups are marked found per player
 *        after approaching within 96 units. Found groups stay silent after
 *        the player leaves. Normal half-beeps use a 10-second per-group
 *        cooldown.
 * 1.08 - Updated the close-range feedback sound (removed in 1.09).
 * 1.07 - Simplified playback: one-second global scan and 10-second normal
 *        sound cooldown. Removed rapid distance-scaled playback.
 * 1.06 - Added a separate playback scheduler, selected only the nearest item,
 *        removed LOS and aim requirements, and restored distance-scaled audio.
 * 1.05 - Replaced the normal radar ping with animation/10_sec_half_beeps.wav.
 * 1.04 - Replaced per-client rapid timers with one global 1-second scan.
 *        Removed found/abandoned muting. Fixed item recognition by matching
 *        RBS VOCALIZE's classname, weapon_spawn ID and model checks.
 * 1.03 - Added per-player found/abandoned item groups.
 * 1.02 - Added distance-scaled proximity pings, close-look bell and LOS checks.
 * 1.01 - Added private chat feedback for radar enable/disable and initial scan.
 * 1.00 - Initial personal 3D item radar.
 */

#include <sourcemod>
#include <sdktools>

#define PLUGIN_VERSION "1.11"

#define RADAR_CHECK_INTERVAL 1.0
#define RADAR_MAX_DISTANCE 600.0
#define RADAR_FOUND_DISTANCE 96.0
#define RADAR_LEAVE_DISTANCE 192.0
#define RADAR_ITEM_GROUP_RADIUS 160.0
#define RADAR_GROUP_MATCH_RADIUS 160.0
#define RADAR_AUDIO_COOLDOWN 10.0
#define RADAR_MAX_TRACKED_ITEMS 512
#define RADAR_MAX_TRACKED_GROUPS 512

#define RADAR_SOUND "animation/10_sec_half_beeps.wav"
#define RADAR_SOUND_CHANNEL SNDCHAN_ITEM

bool g_bRadarEnabled[MAXPLAYERS + 1];
int g_iRadarHalfSoundEntityRef[MAXPLAYERS + 1];
int g_iRadarHalfSoundGroup[MAXPLAYERS + 1];
int g_iRadarEngagedGroup[MAXPLAYERS + 1];
float g_fRadarNextSoundTime[MAXPLAYERS + 1];

int g_iRadarGroupCount[MAXPLAYERS + 1];
float g_fRadarGroupPositions[MAXPLAYERS + 1][RADAR_MAX_TRACKED_GROUPS][3];
bool g_bRadarGroupEntered[MAXPLAYERS + 1][RADAR_MAX_TRACKED_GROUPS];
bool g_bRadarGroupFound[MAXPLAYERS + 1][RADAR_MAX_TRACKED_GROUPS];

Handle g_hRadarGlobalTimer;

public Plugin myinfo =
{
    name = "l4d2_rbs_radar",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

public APLRes AskPluginLoad2(
    Handle myself,
    bool late,
    char[] error,
    int err_max
)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, err_max, "This plugin only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    RegConsoleCmd(
        "sm_radar",
        Command_Radar,
        "Toggle your personal 3D weapon and item radar."
    );

    PrecacheRadarSounds();
    ResetAllRadarClients();
    StartGlobalRadarTimer();
}

public void OnMapStart()
{
    PrecacheRadarSounds();
    StartGlobalRadarTimer();
}

public void OnMapEnd()
{
    ResetAllRadarClients();
    StopGlobalRadarTimer();
}

public void OnPluginEnd()
{
    ResetAllRadarClients();
    StopGlobalRadarTimer();
}

public void OnClientPutInServer(int client)
{
    ResetRadarClient(client);
}

public void OnClientDisconnect(int client)
{
    ResetRadarClient(client);
}

public Action Command_Radar(int client, int args)
{
    if (client <= 0
        || client > MaxClients
        || !IsClientInGame(client)
        || IsFakeClient(client))
    {
        return Plugin_Handled;
    }

    if (g_bRadarEnabled[client])
    {
        ResetRadarClient(client);
        PrintToChat(client, "[RBS RADAR] Radar disabled.");
        return Plugin_Handled;
    }

    ResetRadarClient(client);
    g_bRadarEnabled[client] = true;

    PrintToChat(
        client,
        "[RBS RADAR] Enabled. Nearby item groups beep every 10 seconds until you leave their area."
    );

    return Plugin_Handled;
}

void StartGlobalRadarTimer()
{
    if (g_hRadarGlobalTimer != null)
    {
        return;
    }

    // This single global timer scans items and updates sound playback once
    // per second for every player who enabled the radar.
    g_hRadarGlobalTimer = CreateTimer(
        RADAR_CHECK_INTERVAL,
        Timer_RadarGlobalScan,
        0,
        TIMER_REPEAT
    );

    if (g_hRadarGlobalTimer == null)
    {
        LogError("[RBS RADAR] Could not create the global radar timer.");
    }
}

void StopGlobalRadarTimer()
{
    if (g_hRadarGlobalTimer != null)
    {
        KillTimer(g_hRadarGlobalTimer);
        g_hRadarGlobalTimer = null;
    }
}

public Action Timer_RadarGlobalScan(Handle timer, any data)
{
    if (g_hRadarGlobalTimer != timer)
    {
        return Plugin_Stop;
    }

    int itemEntities[RADAR_MAX_TRACKED_ITEMS];
    float itemPositions[RADAR_MAX_TRACKED_ITEMS][3];
    int itemCount = CollectRadarItems(itemEntities, itemPositions);

    int itemGroups[RADAR_MAX_TRACKED_ITEMS];
    float groupAnchors[RADAR_MAX_TRACKED_ITEMS][3];
    int groupCount = BuildRadarItemGroups(
        itemPositions,
        itemCount,
        itemGroups,
        groupAnchors
    );

    float now = GetGameTime();

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!g_bRadarEnabled[client]
            || !IsClientInGame(client)
            || IsFakeClient(client))
        {
            StopRadarHalfSound(client);
            continue;
        }

        UpdateRadarPlayer(
            client,
            itemEntities,
            itemPositions,
            itemCount,
            itemGroups,
            groupAnchors,
            groupCount,
            now
        );
    }

    return Plugin_Continue;
}

int CollectRadarItems(
    int itemEntities[RADAR_MAX_TRACKED_ITEMS],
    float itemPositions[RADAR_MAX_TRACKED_ITEMS][3]
)
{
    int itemCount = 0;
    int maxEntities = GetMaxEntities();

    for (int entity = MaxClients + 1; entity < maxEntities; entity++)
    {
        if (!IsValidEntity(entity) || !IsRadarItemEntity(entity))
        {
            continue;
        }

        if (itemCount >= RADAR_MAX_TRACKED_ITEMS)
        {
            break;
        }

        if (!GetRadarEntityAimPosition(entity, itemPositions[itemCount]))
        {
            continue;
        }

        itemEntities[itemCount] = entity;
        itemCount++;
    }

    return itemCount;
}

int BuildRadarItemGroups(
    float itemPositions[RADAR_MAX_TRACKED_ITEMS][3],
    int itemCount,
    int itemGroups[RADAR_MAX_TRACKED_ITEMS],
    float groupAnchors[RADAR_MAX_TRACKED_ITEMS][3]
)
{
    bool assigned[RADAR_MAX_TRACKED_ITEMS];
    for (int i = 0; i < itemCount; i++)
    {
        assigned[i] = false;
        itemGroups[i] = -1;
    }

    int groupCount = 0;
    float groupRadiusSquared =
        RADAR_ITEM_GROUP_RADIUS * RADAR_ITEM_GROUP_RADIUS;

    // Each group is anchored to its first world item. This avoids long
    // transitive chains merging separate piles across a large area.
    for (int i = 0; i < itemCount; i++)
    {
        if (assigned[i])
        {
            continue;
        }

        groupAnchors[groupCount][0] = itemPositions[i][0];
        groupAnchors[groupCount][1] = itemPositions[i][1];
        groupAnchors[groupCount][2] = itemPositions[i][2];

        for (int j = i; j < itemCount; j++)
        {
            if (assigned[j])
            {
                continue;
            }

            if (GetVectorDistance(
                groupAnchors[groupCount],
                itemPositions[j],
                true
            ) <= groupRadiusSquared)
            {
                assigned[j] = true;
                itemGroups[j] = groupCount;
            }
        }

        groupCount++;
        if (groupCount >= RADAR_MAX_TRACKED_GROUPS)
        {
            break;
        }
    }

    return groupCount;
}

void UpdateRadarPlayer(
    int client,
    int itemEntities[RADAR_MAX_TRACKED_ITEMS],
    float itemPositions[RADAR_MAX_TRACKED_ITEMS][3],
    int itemCount,
    int itemGroups[RADAR_MAX_TRACKED_ITEMS],
    float groupAnchors[RADAR_MAX_TRACKED_ITEMS][3],
    int groupCount,
    float now
)
{
    if (itemCount <= 0 || groupCount <= 0)
    {
        int engagedRecord = g_iRadarEngagedGroup[client];

        if (engagedRecord >= 0
            && engagedRecord < g_iRadarGroupCount[client])
        {
            g_bRadarGroupEntered[client][engagedRecord] = false;
            g_bRadarGroupFound[client][engagedRecord] = true;
        }

        g_iRadarEngagedGroup[client] = -1;
        StopRadarHalfSound(client);
        return;
    }

    float eyePosition[3];
    GetClientEyePosition(client, eyePosition);

    float maxDistanceSquared = RADAR_MAX_DISTANCE * RADAR_MAX_DISTANCE;
    float foundDistanceSquared = RADAR_FOUND_DISTANCE * RADAR_FOUND_DISTANCE;
    float leaveDistanceSquared = RADAR_LEAVE_DISTANCE * RADAR_LEAVE_DISTANCE;

    int groupRecords[RADAR_MAX_TRACKED_GROUPS];
    int groupNearestItems[RADAR_MAX_TRACKED_GROUPS];
    float groupNearestDistances[RADAR_MAX_TRACKED_GROUPS];

    for (int group = 0; group < groupCount; group++)
    {
        groupRecords[group] = FindOrCreateRadarGroupRecord(
            client,
            groupAnchors[group]
        );
        groupNearestItems[group] = -1;
        groupNearestDistances[group] = maxDistanceSquared;

        if (groupRecords[group] == -1)
        {
            continue;
        }

        for (int i = 0; i < itemCount; i++)
        {
            if (itemGroups[i] != group)
            {
                continue;
            }

            float distanceSquared = GetVectorDistance(
                eyePosition,
                itemPositions[i],
                true
            );

            if (distanceSquared < groupNearestDistances[group])
            {
                groupNearestDistances[group] = distanceSquared;
                groupNearestItems[group] = i;
            }
        }
    }

    int selectedGroupRecord = -1;
    int selectedEntity = -1;
    float selectedDistanceSquared = maxDistanceSquared;

    // If the player has already approached a group, keep that group locked
    // until they move beyond the leave radius. This prevents another pile from
    // taking over and beeping while the player is still investigating this one.
    int engagedRecord = g_iRadarEngagedGroup[client];

    if (engagedRecord != -1)
    {
        int engagedGroupIndex = -1;

        for (int group = 0; group < groupCount; group++)
        {
            if (groupRecords[group] == engagedRecord
                && groupNearestItems[group] != -1)
            {
                engagedGroupIndex = group;
                break;
            }
        }

        if (engagedGroupIndex != -1
            && g_bRadarGroupEntered[client][engagedRecord]
            && groupNearestDistances[engagedGroupIndex] <= leaveDistanceSquared)
        {
            selectedGroupRecord = engagedRecord;
            selectedEntity = itemEntities[groupNearestItems[engagedGroupIndex]];
            selectedDistanceSquared = groupNearestDistances[engagedGroupIndex];
        }
        else
        {
            // The player has now left the investigated item's area. Only now
            // mark the group found and allow another group to become active.
            if (engagedRecord >= 0
                && engagedRecord < g_iRadarGroupCount[client])
            {
                g_bRadarGroupEntered[client][engagedRecord] = false;
                g_bRadarGroupFound[client][engagedRecord] = true;
            }

            g_iRadarEngagedGroup[client] = -1;
            StopRadarHalfSound(client);
        }
    }

    // No group is currently locked: select the closest undiscovered group.
    if (selectedGroupRecord == -1)
    {
        int closestGroupIndex = -1;

        for (int group = 0; group < groupCount; group++)
        {
            int groupRecord = groupRecords[group];
            int nearestItem = groupNearestItems[group];

            if (groupRecord == -1
                || nearestItem == -1
                || g_bRadarGroupFound[client][groupRecord])
            {
                continue;
            }

            if (groupNearestDistances[group] < selectedDistanceSquared)
            {
                selectedDistanceSquared = groupNearestDistances[group];
                closestGroupIndex = group;
            }
        }

        if (closestGroupIndex != -1)
        {
            selectedGroupRecord = groupRecords[closestGroupIndex];
            selectedEntity = itemEntities[groupNearestItems[closestGroupIndex]];

            // Reaching the discovery radius starts the investigate state.
            // Do not mark found and do not stop the current sound here.
            if (selectedDistanceSquared <= foundDistanceSquared)
            {
                g_bRadarGroupEntered[client][selectedGroupRecord] = true;
                g_iRadarEngagedGroup[client] = selectedGroupRecord;
            }
        }
    }

    if (selectedGroupRecord == -1 || selectedEntity == -1)
    {
        StopRadarHalfSound(client);
        return;
    }

    // Keep only one audio source per player. If the selected group changes,
    // stop the old source, but preserve the global 10-second send cooldown.
    if (g_iRadarHalfSoundGroup[client] != -1
        && g_iRadarHalfSoundGroup[client] != selectedGroupRecord)
    {
        StopRadarHalfSound(client);
    }

    if (now < g_fRadarNextSoundTime[client])
    {
        return;
    }

    float soundPosition[3];
    if (!GetRadarEntityAimPosition(selectedEntity, soundPosition))
    {
        return;
    }

    // Stop any previous instance before sending another, so audio clips never
    // overlap. The global per-player cooldown guarantees 10 seconds between
    // every pair of audio sends, even when switching to a different group.
    StopRadarHalfSound(client);

    EmitRadarSound(
        client,
        selectedEntity,
        RADAR_SOUND,
        RADAR_SOUND_CHANNEL,
        soundPosition
    );

    g_iRadarHalfSoundEntityRef[client] = EntIndexToEntRef(selectedEntity);
    g_iRadarHalfSoundGroup[client] = selectedGroupRecord;
    g_fRadarNextSoundTime[client] = now + RADAR_AUDIO_COOLDOWN;
}

int FindOrCreateRadarGroupRecord(int client, const float anchor[3])
{
    float matchDistanceSquared =
        RADAR_GROUP_MATCH_RADIUS * RADAR_GROUP_MATCH_RADIUS;

    // Reuse a stored location when the current pile still occupies the same
    // area, even if one of its individual entities has been removed.
    for (int i = 0; i < g_iRadarGroupCount[client]; i++)
    {
        if (GetVectorDistance(
            g_fRadarGroupPositions[client][i],
            anchor,
            true
        ) <= matchDistanceSquared)
        {
            return i;
        }
    }

    if (g_iRadarGroupCount[client] >= RADAR_MAX_TRACKED_GROUPS)
    {
        return -1;
    }

    int record = g_iRadarGroupCount[client]++;
    g_fRadarGroupPositions[client][record][0] = anchor[0];
    g_fRadarGroupPositions[client][record][1] = anchor[1];
    g_fRadarGroupPositions[client][record][2] = anchor[2];
    g_bRadarGroupEntered[client][record] = false;
    g_bRadarGroupFound[client][record] = false;

    return record;
}

void StopRadarHalfSound(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    int entity = EntRefToEntIndex(g_iRadarHalfSoundEntityRef[client]);
    if (entity != INVALID_ENT_REFERENCE
        && IsValidEntity(entity)
        && IsClientInGame(client))
    {
        EmitSoundToClient(
            client,
            RADAR_SOUND,
            entity,
            RADAR_SOUND_CHANNEL,
            SNDLEVEL_NORMAL,
            SND_STOP,
            1.0,
            SNDPITCH_NORMAL,
            -1,
            NULL_VECTOR,
            NULL_VECTOR,
            false
        );
    }

    g_iRadarHalfSoundEntityRef[client] = INVALID_ENT_REFERENCE;
    g_iRadarHalfSoundGroup[client] = -1;
}

void ResetRadarClient(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    StopRadarHalfSound(client);
    g_bRadarEnabled[client] = false;
    g_iRadarGroupCount[client] = 0;
    g_iRadarHalfSoundGroup[client] = -1;
    g_iRadarEngagedGroup[client] = -1;
    g_fRadarNextSoundTime[client] = 0.0;
}

void PrecacheRadarSounds()
{
    if (!PrecacheSound(RADAR_SOUND, true))
    {
        LogError("[RBS RADAR] Failed to precache sound \"%s\".", RADAR_SOUND);
    }
}

void ResetAllRadarClients()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetRadarClient(client);
    }
}

void EmitRadarSound(
    int client,
    int entity,
    const char[] sound,
    int channel,
    const float position[3]
)
{
    // EmitSoundToClient keeps the sound private and spatially positioned.
    EmitSoundToClient(
        client,
        sound,
        entity,
        channel,
        SNDLEVEL_NORMAL,
        SND_NOFLAGS,
        1.0,
        SNDPITCH_NORMAL,
        -1,
        position,
        NULL_VECTOR,
        false
    );
}

bool GetRadarEntityAimPosition(int entity, float position[3])
{
    if (!GetRadarEntityWorldOrigin(entity, position))
    {
        return false;
    }

    // Use the center of the entity's collision bounds where available.
    if (GetEntSendPropOffs(entity, "m_vecMins") != -1
        && GetEntSendPropOffs(entity, "m_vecMaxs") != -1)
    {
        float mins[3];
        float maxs[3];

        GetEntPropVector(entity, Prop_Send, "m_vecMins", mins);
        GetEntPropVector(entity, Prop_Send, "m_vecMaxs", maxs);

        position[0] += (mins[0] + maxs[0]) * 0.5;
        position[1] += (mins[1] + maxs[1]) * 0.5;
        position[2] += (mins[2] + maxs[2]) * 0.5;
    }

    return true;
}

bool GetRadarEntityWorldOrigin(int entity, float position[3])
{
    if (GetEntSendPropOffs(entity, "m_vecOrigin") != -1)
    {
        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", position);
        return true;
    }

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

    return false;
}

bool IsRadarItemEntity(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }

    // Match RBS VOCALIZE's owner check: carried items are not world pickups.
    if (GetEntSendPropOffs(entity, "m_hOwnerEntity") != -1)
    {
        if (GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity") > 0)
        {
            return false;
        }
    }
    else if (HasEntProp(entity, Prop_Data, "m_hOwnerEntity"))
    {
        if (GetEntPropEnt(entity, Prop_Data, "m_hOwnerEntity") > 0)
        {
            return false;
        }
    }

    char classname[64];
    if (!GetEntityClassname(entity, classname, sizeof(classname)))
    {
        return false;
    }

    if (StrContains(classname, "viewmodel", false) != -1)
    {
        return false;
    }

    if (StrEqual(classname, "weapon_spawn", false))
    {
        return IsSupportedWeaponSpawn(entity);
    }

    if (StrEqual(classname, "weapon_ammo_spawn", false)
        || StrEqual(classname, "upgrade_laser_sight", false)
        || StrEqual(classname, "upgrade_ammo_explosive", false)
        || StrEqual(classname, "upgrade_ammo_incendiary", false))
    {
        return true;
    }

    if (ClassIs(classname, "weapon_upgradepack_explosive")
        || ClassIs(classname, "weapon_upgradepack_incendiary")
        || ClassIs(classname, "weapon_first_aid_kit")
        || ClassIs(classname, "weapon_defibrillator")
        || ClassIs(classname, "weapon_pain_pills")
        || ClassIs(classname, "weapon_adrenaline")
        || ClassIs(classname, "weapon_molotov")
        || ClassIs(classname, "weapon_pipe_bomb")
        || ClassIs(classname, "weapon_vomitjar")
        || ClassIs(classname, "weapon_pistol_magnum")
        || ClassIs(classname, "weapon_pistol")
        || ClassIs(classname, "weapon_smg_silenced")
        || ClassIs(classname, "weapon_smg_mp5")
        || ClassIs(classname, "weapon_smg")
        || ClassIs(classname, "weapon_pumpshotgun")
        || ClassIs(classname, "weapon_shotgun_chrome")
        || ClassIs(classname, "weapon_autoshotgun")
        || ClassIs(classname, "weapon_shotgun_spas")
        || ClassIs(classname, "weapon_rifle_ak47")
        || ClassIs(classname, "weapon_rifle_desert")
        || ClassIs(classname, "weapon_rifle_sg552")
        || ClassIs(classname, "weapon_rifle_m60")
        || ClassIs(classname, "weapon_rifle")
        || ClassIs(classname, "weapon_hunting_rifle")
        || ClassIs(classname, "weapon_sniper_military")
        || ClassIs(classname, "weapon_sniper_scout")
        || ClassIs(classname, "weapon_sniper_awp")
        || ClassIs(classname, "weapon_grenade_launcher")
        || ClassIs(classname, "weapon_chainsaw")
        || ClassIs(classname, "weapon_melee")
        || ClassIs(classname, "weapon_gascan")
        || ClassIs(classname, "weapon_propanetank")
        || ClassIs(classname, "weapon_oxygentank")
        || ClassIs(classname, "weapon_fireworkcrate")
        || ClassIs(classname, "weapon_gnome")
        || ClassIs(classname, "weapon_cola_bottles"))
    {
        return true;
    }

    if (StrEqual(classname, "prop_minigun", false)
        || StrEqual(classname, "prop_mounted_machine_gun", false)
        || StrEqual(classname, "prop_mounted_machine_gun_l4d1", false))
    {
        return true;
    }

    // Last-resort model recognition, copied from RBS VOCALIZE.
    return IsRadarItemModel(entity);
}

bool IsSupportedWeaponSpawn(int entity)
{
    if (GetEntSendPropOffs(entity, "m_weaponID") == -1)
    {
        return false;
    }

    // L4D2 weapon_spawn IDs from RBS VOCALIZE.
    switch (GetEntProp(entity, Prop_Send, "m_weaponID"))
    {
        case 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11,
             12, 13, 14, 15, 16, 17, 18, 19, 20, 21,
             23, 24, 25, 26, 27, 28, 29, 30, 31, 32,
             33, 34, 35, 36, 37, 45:
        {
            return true;
        }
    }

    return false;
}

bool ClassIs(const char[] classname, const char[] baseClassname)
{
    if (StrEqual(classname, baseClassname, false))
    {
        return true;
    }

    char spawnClassname[64];
    FormatEx(spawnClassname, sizeof(spawnClassname), "%s_spawn", baseClassname);
    return StrEqual(classname, spawnClassname, false);
}

bool IsRadarItemModel(int entity)
{
    if (!HasEntProp(entity, Prop_Data, "m_ModelName"))
    {
        return false;
    }

    char model[PLATFORM_MAX_PATH];
    char modelFile[PLATFORM_MAX_PATH];

    int length = GetEntPropString(
        entity,
        Prop_Data,
        "m_ModelName",
        model,
        sizeof(model)
    );

    if (length <= 1)
    {
        return false;
    }

    GetModelFileNameLower(model, modelFile, sizeof(modelFile));

    if (StrEqual(modelFile, "ammo_stack.mdl", false)
        || StrEqual(modelFile, "coffeeammo.mdl", false)
        || StrEqual(modelFile, "w_eq_medkit.mdl", false)
        || StrContains(modelFile, "w_eq_defibrillator", false) == 0
        || StrEqual(modelFile, "w_eq_painpills.mdl", false)
        || StrEqual(modelFile, "w_eq_adrenaline.mdl", false)
        || StrEqual(modelFile, "w_eq_molotov.mdl", false)
        || StrEqual(modelFile, "w_eq_pipebomb.mdl", false)
        || StrEqual(modelFile, "w_eq_bile_flask.mdl", false)
        || StrEqual(modelFile, "w_eq_explosive_ammopack.mdl", false)
        || StrEqual(modelFile, "exploding_ammo.mdl", false)
        || StrEqual(modelFile, "w_eq_incendiary_ammopack.mdl", false)
        || StrEqual(modelFile, "incendiary_ammo.mdl", false)
        || StrEqual(modelFile, "w_laser_sights.mdl", false)
        || StrEqual(modelFile, "w_pistol_a.mdl", false)
        || StrEqual(modelFile, "w_pistol_b.mdl", false)
        || StrEqual(modelFile, "w_pistol_a_dual.mdl", false)
        || StrEqual(modelFile, "w_desert_eagle.mdl", false)
        || StrEqual(modelFile, "w_smg_uzi.mdl", false)
        || StrEqual(modelFile, "w_smg_a.mdl", false)
        || StrEqual(modelFile, "w_smg_mp5.mdl", false)
        || StrEqual(modelFile, "w_pumpshotgun_a.mdl", false)
        || StrEqual(modelFile, "w_shotgun.mdl", false)
        || StrEqual(modelFile, "w_autoshot_m4super.mdl", false)
        || StrEqual(modelFile, "w_shotgun_spas.mdl", false)
        || StrEqual(modelFile, "w_rifle_m16a2.mdl", false)
        || StrEqual(modelFile, "w_rifle_b.mdl", false)
        || StrEqual(modelFile, "w_rifle_ak47.mdl", false)
        || StrEqual(modelFile, "w_desert_rifle.mdl", false)
        || StrEqual(modelFile, "w_rifle_sg552.mdl", false)
        || StrEqual(modelFile, "w_sniper_mini14.mdl", false)
        || StrEqual(modelFile, "w_sniper_military.mdl", false)
        || StrEqual(modelFile, "w_sniper_scout.mdl", false)
        || StrEqual(modelFile, "w_sniper_awp.mdl", false)
        || StrEqual(modelFile, "w_grenade_launcher.mdl", false)
        || StrEqual(modelFile, "w_chainsaw.mdl", false)
        || StrEqual(modelFile, "w_bat.mdl", false)
        || StrEqual(modelFile, "w_cricket_bat.mdl", false)
        || StrEqual(modelFile, "w_crowbar.mdl", false)
        || StrEqual(modelFile, "w_electric_guitar.mdl", false)
        || StrEqual(modelFile, "w_fireaxe.mdl", false)
        || StrEqual(modelFile, "w_frying_pan.mdl", false)
        || StrEqual(modelFile, "w_katana.mdl", false)
        || StrEqual(modelFile, "w_knife_t.mdl", false)
        || StrEqual(modelFile, "w_machete.mdl", false)
        || StrEqual(modelFile, "w_tonfa.mdl", false)
        || StrEqual(modelFile, "gascan001a.mdl", false)
        || StrEqual(modelFile, "propanecanister001a.mdl", false)
        || StrEqual(modelFile, "oxygentank01.mdl", false)
        || StrEqual(modelFile, "explosive_box001.mdl", false)
        || StrEqual(modelFile, "gnome.mdl", false)
        || StrEqual(modelFile, "w_cola.mdl", false)
        || StrEqual(modelFile, "w_minigun.mdl", false)
        || StrEqual(modelFile, "50cal.mdl", false))
    {
        return true;
    }

    return false;
}

void GetModelFileNameLower(
    const char[] modelPath,
    char[] buffer,
    int maxLength
)
{
    int slash = -1;
    int length = strlen(modelPath);

    for (int i = length - 1; i >= 0; i--)
    {
        if (modelPath[i] == '/' || modelPath[i] == '\\')
        {
            slash = i;
            break;
        }
    }

    if (slash == -1)
    {
        strcopy(buffer, maxLength, modelPath);
    }
    else
    {
        strcopy(buffer, maxLength, modelPath[slash + 1]);
    }

    for (int i = 0; buffer[i] != '\0'; i++)
    {
        buffer[i] = CharToLower(buffer[i]);
    }
}

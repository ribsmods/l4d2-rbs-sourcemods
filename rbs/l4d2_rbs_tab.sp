#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <multicolors>
#include <l4d2_rbs_pdata>

#define PLUGIN_VERSION "1.16"

#define TRACE_DISTANCE 3000.0
#define TRACE_HULL_SIZE 12.0
#define LOOK_PATH_RADIUS 128.0
#define CHECK_INTERVAL 0.5
#define ROSTER_HOLD_TIME 1.0
#define PLAYER_LIST_SEPARATOR_LENGTH 78
#define MAX_ROSTER_MESSAGE 192
#define SOUND_CHAT_MESSAGE_DOWNLOAD "sound/rbs/rbs-msn-message.mp3"
#define SOUND_CHAT_MESSAGE_PLAY "rbs/rbs-msn-message.mp3"
#define ZOMBIECLASS_TANK 8

#if !defined IN_SCORE
#define IN_SCORE (1 << 16)
#endif

bool g_bDebug = false;
bool g_bTabDown[MAXPLAYERS + 1];
bool g_bRosterShownForHold[MAXPLAYERS + 1];
float g_fNextCheck[MAXPLAYERS + 1];
float g_fNoTargetHeldAt[MAXPLAYERS + 1];
int g_iRememberedTargetUserId[MAXPLAYERS + 1];
bool g_bDeadOrDying[MAXPLAYERS + 1];
ConVar g_cvPainPillsDecayRate = null;

public Plugin myinfo =
{
    name = "l4d2_rbs_tab",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

public Action Command_TabDebug(int client, int args);

public void OnPluginStart()
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    RegAdminCmd(
        "l4d2_rbs_tab",
        Command_TabDebug,
        ADMFLAG_ROOT,
        "Toggle RBS tab debug output."
    );

    AddFileToDownloadsTable(SOUND_CHAT_MESSAGE_DOWNLOAD);

    g_cvPainPillsDecayRate = FindConVar("pain_pills_decay_rate");

    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("tank_killed", Event_TankKilled, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerSpawn, EventHookMode_Post);

    for (int client = 1; client <= MaxClients; client++)
    {
        g_bTabDown[client] = false;
        g_bRosterShownForHold[client] = false;
        g_fNextCheck[client] = 0.0;
        g_fNoTargetHeldAt[client] = -1.0;
        g_iRememberedTargetUserId[client] = 0;
        g_bDeadOrDying[client] = false;
    }
}

public void OnMapStart()
{
    AddFileToDownloadsTable(SOUND_CHAT_MESSAGE_DOWNLOAD);
}

public void OnClientPutInServer(int client)
{
    g_bTabDown[client] = false;
    g_bRosterShownForHold[client] = false;
    g_fNextCheck[client] = 0.0;
    g_fNoTargetHeldAt[client] = -1.0;
    g_iRememberedTargetUserId[client] = 0;
    g_bDeadOrDying[client] = false;
}

public void OnClientDisconnect(int client)
{
    g_bTabDown[client] = false;
    g_bRosterShownForHold[client] = false;
    g_fNextCheck[client] = 0.0;
    g_fNoTargetHeldAt[client] = -1.0;
    g_iRememberedTargetUserId[client] = 0;
    g_bDeadOrDying[client] = false;
}

void MarkTargetDead(int target, const char[] reason)
{
    if (target < 1 || target > MaxClients || !IsClientInGame(target))
    {
        return;
    }

    int deadUserId = GetClientUserId(target);
    g_bDeadOrDying[target] = true;

    for (int viewer = 1; viewer <= MaxClients; viewer++)
    {
        if (g_iRememberedTargetUserId[viewer] != deadUserId)
        {
            continue;
        }

        g_iRememberedTargetUserId[viewer] = 0;

        if (IsClientInGame(viewer))
        {
            DebugLog(
                "%N: remembered target cleared because %N %s",
                viewer,
                target,
                reason
            );
        }
    }
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int target = GetClientOfUserId(event.GetInt("userid"));

    if (target < 1 || target > MaxClients)
    {
        return;
    }

    MarkTargetDead(target, "died");
}

public void Event_TankKilled(Event event, const char[] name, bool dontBroadcast)
{
    int tank = GetClientOfUserId(event.GetInt("userid"));

    if (tank < 1 || tank > MaxClients)
    {
        return;
    }

    MarkTargetDead(tank, "triggered tank_killed");
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));

    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_bDeadOrDying[client] = false;
}

public Action OnPlayerRunCmd(
    int client,
    int &buttons,
    int &impulse,
    float vel[3],
    float angles[3],
    int &weapon)
{
    if (!IsHumanClient(client))
    {
        return Plugin_Continue;
    }

    bool tabDown = (buttons & IN_SCORE) != 0;

    if (!tabDown)
    {
        if (g_bTabDown[client])
        {
            g_bTabDown[client] = false;
            g_fNextCheck[client] = 0.0;
            g_fNoTargetHeldAt[client] = -1.0;
            g_bRosterShownForHold[client] = false;
            g_iRememberedTargetUserId[client] = 0;

            DebugLog(
                "%N: TAB OFF - checks stopped, remembered target cleared; hint left to expire naturally",
                client
            );
        }

        return Plugin_Continue;
    }

    float now = GetGameTime();

    if (!g_bTabDown[client])
    {
        g_bTabDown[client] = true;
        g_bRosterShownForHold[client] = false;
        g_fNoTargetHeldAt[client] = -1.0;
        g_iRememberedTargetUserId[client] = 0;
        g_fNextCheck[client] = now;

        DebugLog("%N: TAB ON - checks started", client);
    }

    if (now < g_fNextCheck[client])
    {
        return Plugin_Continue;
    }

    g_fNextCheck[client] = now + CHECK_INTERVAL;

    /*
     * A newly visible player becomes the remembered target.
     * If this check does not hit anybody, keep using the last remembered
     * player for the remainder of this TAB hold.
     */
    int visibleTarget = FindVisiblePlayerTarget(client);

    if (IsValidPlayerTarget(client, visibleTarget))
    {
        int newUserId = GetClientUserId(visibleTarget);

        if (g_iRememberedTargetUserId[client] != newUserId)
        {
            int oldTarget = GetClientOfUserId(g_iRememberedTargetUserId[client]);

            if (IsRememberedPlayerTargetValid(client, oldTarget))
            {
                DebugLog(
                    "%N: remembered target changed %N -> %N",
                    client,
                    oldTarget,
                    visibleTarget
                );
            }
            else
            {
                DebugLog(
                    "%N: remembered target set -> %N",
                    client,
                    visibleTarget
                );
            }
        }

        g_iRememberedTargetUserId[client] = newUserId;
        g_fNoTargetHeldAt[client] = -1.0;
    }

    int target = GetClientOfUserId(g_iRememberedTargetUserId[client]);

    if (!IsRememberedPlayerTargetValid(client, target))
    {
        if (g_iRememberedTargetUserId[client] != 0)
        {
            DebugLog("%N: remembered target no longer exists", client);
        }

        g_iRememberedTargetUserId[client] = 0;
        target = 0;
    }

    if (target > 0)
    {
        int health = GetDisplayedPlayerHealth(target);
        bool blackWhite = IsPlayerAlive(target) && IsBlackWhiteSurvivor(target);

        if (blackWhite)
        {
            PrintHintText(client, "%N %dhp [bw]", target, health);
            DebugLog("%N: hint pulse -> %N %dhp [bw]", client, target, health);
        }
        else
        {
            PrintHintText(client, "%N %dhp", target, health);
            DebugLog("%N: hint pulse -> %N %dhp", client, target, health);
        }

        // A remembered target suppresses the no-target roster path.
        g_fNoTargetHeldAt[client] = -1.0;
        return Plugin_Continue;
    }

    DebugLog("%N: check - no visible or remembered player", client);

    if (!g_bRosterShownForHold[client])
    {
        if (g_fNoTargetHeldAt[client] < 0.0)
        {
            g_fNoTargetHeldAt[client] = now;
            DebugLog("%N: roster hold started", client);
        }
        else if (now - g_fNoTargetHeldAt[client] >= ROSTER_HOLD_TIME)
        {
            g_bRosterShownForHold[client] = true;

            PlayRosterSoundToClient(client);
            ShowPlayersInGame(client);

            DebugLog(
                "%N: roster shown after %.1fs without a target",
                client,
                ROSTER_HOLD_TIME
            );
        }
    }

    return Plugin_Continue;
}

int FindVisiblePlayerTarget(int client)
{
    int directEntity = -1;
    float lookEnd[3];

    TraceLookRay(client, directEntity, lookEnd);

    // 1) Exact ray hit always wins.
    if (IsValidPlayerTarget(client, directEntity)
        && HasClearViewToPlayer(client, directEntity))
    {
        DebugLog("%N: selected exact ray -> %N", client, directEntity);
        return directEntity;
    }

    // 2) Small hull around the crosshair path.
    int hullEntity = TraceLookHull(client);
    if (IsValidPlayerTarget(client, hullEntity)
        && HasClearViewToPlayer(client, hullEntity))
    {
        DebugLog("%N: selected hull -> %N", client, hullEntity);
        return hullEntity;
    }

    // 3) Wider fallback: nearest visible player inside a narrow tube around
    // the look path. The path ends at the first world/entity obstruction.
    int proximityEntity = FindPlayerNearLookPath(client, lookEnd);
    if (proximityEntity > 0)
    {
        DebugLog("%N: selected proximity -> %N", client, proximityEntity);
        return proximityEntity;
    }

    return -1;
}

bool TraceLookRay(int client, int &entity, float hitPosition[3])
{
    float eyePosition[3];
    float eyeAngles[3];
    float lookDirection[3];
    float endPosition[3];

    GetClientEyePosition(client, eyePosition);
    GetClientEyeAngles(client, eyeAngles);
    GetAngleVectors(eyeAngles, lookDirection, NULL_VECTOR, NULL_VECTOR);

    endPosition[0] = eyePosition[0] + lookDirection[0] * TRACE_DISTANCE;
    endPosition[1] = eyePosition[1] + lookDirection[1] * TRACE_DISTANCE;
    endPosition[2] = eyePosition[2] + lookDirection[2] * TRACE_DISTANCE;

    Handle trace = TR_TraceRayFilterEx(
        eyePosition,
        endPosition,
        MASK_SHOT,
        RayType_EndPoint,
        TraceFilter_IgnoreViewer,
        client
    );

    bool didHit = TR_DidHit(trace);
    entity = -1;

    hitPosition[0] = endPosition[0];
    hitPosition[1] = endPosition[1];
    hitPosition[2] = endPosition[2];

    if (didHit)
    {
        entity = TR_GetEntityIndex(trace);
        TR_GetEndPosition(hitPosition, trace);
    }

    delete trace;
    return didHit;
}

int TraceLookHull(int client)
{
    float eyePosition[3];
    float eyeAngles[3];
    float lookDirection[3];
    float endPosition[3];

    GetClientEyePosition(client, eyePosition);
    GetClientEyeAngles(client, eyeAngles);
    GetAngleVectors(eyeAngles, lookDirection, NULL_VECTOR, NULL_VECTOR);

    endPosition[0] = eyePosition[0] + lookDirection[0] * TRACE_DISTANCE;
    endPosition[1] = eyePosition[1] + lookDirection[1] * TRACE_DISTANCE;
    endPosition[2] = eyePosition[2] + lookDirection[2] * TRACE_DISTANCE;

    float mins[3];
    float maxs[3];

    mins[0] = -TRACE_HULL_SIZE;
    mins[1] = -TRACE_HULL_SIZE;
    mins[2] = -TRACE_HULL_SIZE;

    maxs[0] = TRACE_HULL_SIZE;
    maxs[1] = TRACE_HULL_SIZE;
    maxs[2] = TRACE_HULL_SIZE;

    Handle trace = TR_TraceHullFilterEx(
        eyePosition,
        endPosition,
        mins,
        maxs,
        MASK_SHOT,
        TraceFilter_IgnoreViewer,
        client
    );

    int entity = -1;

    if (TR_DidHit(trace))
    {
        entity = TR_GetEntityIndex(trace);
    }

    delete trace;
    return entity;
}

int FindPlayerNearLookPath(int client, const float lookEnd[3])
{
    float eyePosition[3];
    GetClientEyePosition(client, eyePosition);

    int nearestPlayer = -1;
    float nearestPathDistance = LOOK_PATH_RADIUS + 1.0;
    float nearestViewerDistance = 0.0;

    for (int target = 1; target <= MaxClients; target++)
    {
        if (!IsValidPlayerTarget(client, target))
        {
            continue;
        }

        float targetPosition[3];
        GetPlayerAimPosition(target, targetPosition);

        float pathDistance = GetPointToLineSegmentDistance(
            targetPosition,
            eyePosition,
            lookEnd
        );

        if (pathDistance > LOOK_PATH_RADIUS)
        {
            continue;
        }

        if (!HasClearViewToPlayer(client, target))
        {
            continue;
        }

        float viewerDistance = GetVectorDistance(eyePosition, targetPosition);

        // Prefer whoever is closest to the crosshair path.
        // If almost tied, prefer the nearer player.
        if (nearestPlayer > 0
            && pathDistance >= nearestPathDistance - 0.01
            && (pathDistance > nearestPathDistance + 0.01
                || viewerDistance >= nearestViewerDistance))
        {
            continue;
        }

        nearestPlayer = target;
        nearestPathDistance = pathDistance;
        nearestViewerDistance = viewerDistance;
    }

    if (nearestPlayer > 0)
    {
        DebugLog(
            "%N: proximity candidate %N is %.1f units from look path",
            client,
            nearestPlayer,
            nearestPathDistance
        );
    }

    return nearestPlayer;
}

bool HasClearViewToPlayer(int viewer, int target)
{
    float eyePosition[3];
    GetClientEyePosition(viewer, eyePosition);

    // Try several points on the target. This lets partially visible players
    // count as visible instead of requiring one exact chest point.
    float targetPoints[3][3];

    GetClientEyePosition(target, targetPoints[0]);

    GetClientAbsOrigin(target, targetPoints[1]);
    targetPoints[1][2] += 40.0;

    GetClientAbsOrigin(target, targetPoints[2]);
    targetPoints[2][2] += 20.0;

    for (int i = 0; i < 3; i++)
    {
        Handle trace = TR_TraceRayFilterEx(
            eyePosition,
            targetPoints[i],
            MASK_SHOT,
            RayType_EndPoint,
            TraceFilter_IgnoreViewer,
            viewer
        );

        bool clear = true;

        if (TR_DidHit(trace))
        {
            int hitEntity = TR_GetEntityIndex(trace);
            float fraction = TR_GetFraction(trace);

            clear = (hitEntity == target || fraction >= 0.98);
        }

        delete trace;

        if (clear)
        {
            return true;
        }
    }

    return false;
}

void GetPlayerAimPosition(int target, float position[3])
{
    GetClientAbsOrigin(target, position);
    position[2] += 40.0;
}

float GetPointToLineSegmentDistance(
    const float point[3],
    const float segmentStart[3],
    const float segmentEnd[3])
{
    float segment[3];
    float pointOffset[3];

    segment[0] = segmentEnd[0] - segmentStart[0];
    segment[1] = segmentEnd[1] - segmentStart[1];
    segment[2] = segmentEnd[2] - segmentStart[2];

    pointOffset[0] = point[0] - segmentStart[0];
    pointOffset[1] = point[1] - segmentStart[1];
    pointOffset[2] = point[2] - segmentStart[2];

    float segmentLengthSquared =
        segment[0] * segment[0]
        + segment[1] * segment[1]
        + segment[2] * segment[2];

    if (segmentLengthSquared <= 0.0)
    {
        return GetVectorDistance(point, segmentStart);
    }

    float fraction =
        (
            pointOffset[0] * segment[0]
            + pointOffset[1] * segment[1]
            + pointOffset[2] * segment[2]
        )
        / segmentLengthSquared;

    if (fraction < 0.0)
    {
        fraction = 0.0;
    }
    else if (fraction > 1.0)
    {
        fraction = 1.0;
    }

    float closestPoint[3];
    closestPoint[0] = segmentStart[0] + segment[0] * fraction;
    closestPoint[1] = segmentStart[1] + segment[1] * fraction;
    closestPoint[2] = segmentStart[2] + segment[2] * fraction;

    return GetVectorDistance(point, closestPoint);
}

public bool TraceFilter_IgnoreViewer(int entity, int contentsMask, any data)
{
    return entity != data;
}

bool IsHumanClient(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}

bool IsTargetLifeValid(int target)
{
    if (target < 1
        || target > MaxClients
        || !IsClientInGame(target)
        || g_bDeadOrDying[target]
        || !IsPlayerAlive(target))
    {
        return false;
    }

    if (HasEntProp(target, Prop_Send, "m_lifeState")
        && GetEntProp(target, Prop_Send, "m_lifeState") != 0)
    {
        return false;
    }

    if (GetClientTeam(target) == 3)
    {
        // Do not treat an infected ghost as a live visible target.
        if (HasEntProp(target, Prop_Send, "m_isGhost")
            && GetEntProp(target, Prop_Send, "m_isGhost") != 0)
        {
            return false;
        }

        /*
         * L4D2 keeps a dying Tank alive as a client entity for a short
         * transition and can reset its health near z_tank_health during that
         * window. m_isIncapacitated is the reliable "Tank is dying" signal
         * used by established Tank damage plugins.
         */
        if (HasEntProp(target, Prop_Send, "m_zombieClass")
            && GetEntProp(target, Prop_Send, "m_zombieClass") == ZOMBIECLASS_TANK
            && HasEntProp(target, Prop_Send, "m_isIncapacitated")
            && GetEntProp(target, Prop_Send, "m_isIncapacitated") != 0)
        {
            return false;
        }
    }

    return true;
}

bool IsValidPlayerTarget(int viewer, int target)
{
    if (target == viewer || !IsTargetLifeValid(target))
    {
        return false;
    }

    int team = GetClientTeam(target);
    return team == 2 || team == 3;
}

bool IsRememberedPlayerTargetValid(int viewer, int target)
{
    if (target == viewer || !IsTargetLifeValid(target))
    {
        return false;
    }

    int team = GetClientTeam(target);
    return team == 2 || team == 3;
}

int GetDisplayedPlayerHealth(int client)
{
    if (!IsTargetLifeValid(client))
    {
        return 0;
    }

    int permanentHealth = GetClientHealth(client);

    if (GetClientTeam(client) != 2 || !IsPlayerAlive(client))
    {
        return permanentHealth;
    }

    return permanentHealth + GetSurvivorTemporaryHealth(client);
}

int GetSurvivorTemporaryHealth(int client)
{
    if (!HasEntProp(client, Prop_Send, "m_healthBuffer")
        || !HasEntProp(client, Prop_Send, "m_healthBufferTime"))
    {
        return 0;
    }

    // Incapacitated survivors do not use the normal pills/adrenaline buffer
    // as their visible health value.
    if (HasEntProp(client, Prop_Send, "m_isIncapacitated")
        && GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0)
    {
        return 0;
    }

    float decayRate = 0.27;

    if (g_cvPainPillsDecayRate != null)
    {
        decayRate = g_cvPainPillsDecayRate.FloatValue;
    }

    float buffer = GetEntPropFloat(client, Prop_Send, "m_healthBuffer");
    float bufferTime = GetEntPropFloat(client, Prop_Send, "m_healthBufferTime");

    float temporaryHealth =
        buffer - ((GetGameTime() - bufferTime) * decayRate);

    /*
     * This matches the common L4D2 HUD/competitive-plugin convention:
     * ceil the live buffer and subtract one to avoid displaying the extra
     * permanent 1 HP as an additional temporary point after a revive.
     */
    int health = RoundToCeil(temporaryHealth) - 1;

    return health > 0 ? health : 0;
}

bool IsBlackWhiteSurvivor(int client)
{
    if (client < 1
        || client > MaxClients
        || !IsClientInGame(client)
        || GetClientTeam(client) != 2
        || !HasEntProp(client, Prop_Send, "m_currentReviveCount"))
    {
        return false;
    }

    ConVar maxIncaps = FindConVar("survivor_max_incapacitated_count");
    int maxCount = 2;

    if (maxIncaps != null)
    {
        maxCount = maxIncaps.IntValue;
    }

    return GetEntProp(client, Prop_Send, "m_currentReviveCount") >= maxCount;
}

void PlayRosterSoundToClient(int client)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    ClientCommand(
        client,
        "play \"%s\"",
        SOUND_CHAT_MESSAGE_PLAY
    );
}

int GetClientPingMilliseconds(int client)
{
    int ping = RBSPData_GetPing(client);
    return ping == RBS_PDATA_PING_UNAVAILABLE ? 0 : ping;
}

void BuildDashSeparator(int length, char[] buffer, int maxlen)
{
    if (maxlen <= 0)
    {
        return;
    }

    if (length < 1)
    {
        buffer[0] = '\0';
        return;
    }

    if (length >= maxlen)
    {
        length = maxlen - 1;
    }

    for (int index = 0; index < length; index++)
    {
        buffer[index] = '-';
    }

    buffer[length] = '\0';
}

bool RosterPlayerComesBefore(
    int firstPlayer,
    bool firstMember,
    int firstRank,
    int secondPlayer,
    bool secondMember,
    int secondRank)
{
    if (firstMember != secondMember)
    {
        return firstMember;
    }

    if (firstMember && firstRank != secondRank)
    {
        return firstRank < secondRank;
    }

    char firstName[MAX_NAME_LENGTH];
    char secondName[MAX_NAME_LENGTH];

    GetClientName(firstPlayer, firstName, sizeof(firstName));
    GetClientName(secondPlayer, secondName, sizeof(secondName));

    int nameOrder = strcmp(firstName, secondName, false);
    if (nameOrder != 0)
    {
        return nameOrder < 0;
    }

    return firstPlayer < secondPlayer;
}

void GetClientLanguageCode(int client, char[] buffer, int maxlen)
{
    int language = GetClientLanguage(client);

    char languageName[64];
    GetLanguageInfo(
        language,
        buffer,
        maxlen,
        languageName,
        sizeof(languageName)
    );
}

void GetClientSteam2Id(int client, char[] buffer, int maxlen)
{
    if (client >= 1
        && client <= MaxClients
        && IsClientConnected(client)
        && !IsFakeClient(client)
        && GetClientAuthId(client, AuthId_Steam2, buffer, maxlen, false)
        && buffer[0] != '\0')
    {
        return;
    }

    strcopy(buffer, maxlen, "STEAM_ID_PENDING");
}

void FormatMemberRankText(int rank, char[] buffer, int maxlen)
{
    if (rank == RBS_PDATA_RANK_UNAVAILABLE)
    {
        buffer[0] = '\0';
        return;
    }

    Format(buffer, maxlen, "\x04#%d\x01 ", rank);
}

void ShowPlayersInGame(int recipient)
{
    if (!IsHumanClient(recipient))
    {
        return;
    }

    char separator[MAX_ROSTER_MESSAGE];
    BuildDashSeparator(
        PLAYER_LIST_SEPARATOR_LENGTH,
        separator,
        sizeof(separator)
    );

    int players[MAXPLAYERS + 1];
    bool members[MAXPLAYERS + 1];
    int ranks[MAXPLAYERS + 1];
    int playerCount = 0;

    for (int player = 1; player <= MaxClients; player++)
    {
        if (!IsHumanClient(player))
        {
            continue;
        }

        players[playerCount] = player;
        members[playerCount] = RBSPData_IsMember(player);
        ranks[playerCount] = members[playerCount]
            ? RBSPData_GetRank(player)
            : RBS_PDATA_RANK_UNAVAILABLE;

        playerCount++;
    }

    for (int first = 0; first < playerCount - 1; first++)
    {
        for (int second = first + 1; second < playerCount; second++)
        {
            if (!RosterPlayerComesBefore(
                    players[second],
                    members[second],
                    ranks[second],
                    players[first],
                    members[first],
                    ranks[first]))
            {
                continue;
            }

            int playerSwap = players[first];
            players[first] = players[second];
            players[second] = playerSwap;

            bool memberSwap = members[first];
            members[first] = members[second];
            members[second] = memberSwap;

            int rankSwap = ranks[first];
            ranks[first] = ranks[second];
            ranks[second] = rankSwap;
        }
    }

    CPrintToChat(recipient, "\x05%s\x01", separator);

    for (int index = 0; index < playerCount; index++)
    {
        int player = players[index];
        int ping = GetClientPingMilliseconds(player);

        char languageCode[16];
        GetClientLanguageCode(player, languageCode, sizeof(languageCode));

        char steamId[32];
        GetClientSteam2Id(player, steamId, sizeof(steamId));

        char rankText[16];
        char pointsText[32];
        char pointsSeparator[2];

        if (members[index])
        {
            FormatMemberRankText(ranks[index], rankText, sizeof(rankText));
            Format(pointsText, sizeof(pointsText), "(%dpts)", RBSPData_GetPoints(player));
            strcopy(pointsSeparator, sizeof(pointsSeparator), " ");
        }
        else
        {
            rankText[0] = '\0';
            pointsText[0] = '\0';
            pointsSeparator[0] = '\0';
        }

        CPrintToChatEx(
            recipient,
            player,
            "%s{teamcolor}%N {default}%dms \x05%s\x01 %s%s\x05%s\x01",
            rankText,
            player,
            ping,
            languageCode,
            steamId,
            pointsSeparator,
            pointsText
        );
    }

    CPrintToChat(recipient, "\x05%s\x01", separator);
}

public Action Command_TabDebug(int client, int args)
{
    g_bDebug = !g_bDebug;

    if (client > 0)
    {
        ReplyToCommand(
            client,
            "[RBS TAB DEBUG] Debug %s.",
            g_bDebug ? "enabled" : "disabled"
        );
    }

    PrintToServer(
        "[RBS TAB DEBUG] Debug %s.",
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

    char buffer[256];
    VFormat(buffer, sizeof(buffer), format, 2);
    PrintToServer("[RBS TAB] %s", buffer);
}

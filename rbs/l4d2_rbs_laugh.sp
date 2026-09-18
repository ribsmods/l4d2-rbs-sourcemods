#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sceneprocessor>

#define VERSION "2.17"
#define TEAM_SURVIVOR 2
#define LAUGH_VOCALIZE "PlayerLaugh"
#define TAUNT_VOCALIZE "PlayerTaunt"
// Use the standard survivor hurrah concept as the battle-cry half of the
// shared taunt/battle-cry group.
#define BATTLECRY_VOCALIZE "PlayerHurrah"

// Approximately four car lengths, preserving the previous plugin radius.
#define LAUGH_RADIUS 600.0

// Passed-around shared cooldown:
// - the player who most recently triggered a laugh party owns the cooldown;
// - that same player cannot trigger another party until it expires;
// - a different player may trigger immediately, becomes the new owner, and
//   restarts the shared timer;
// - with exactly one real Survivor, use a short anti-spam cooldown.
#define LAUGH_COOLDOWN 120.0
#define SINGLE_ACTIVE_SURVIVOR_COOLDOWN 10.0

// Nearby survivors wait before reacting.
#define LAUGH_REACTION_DELAY 1.0
#define VOCALIZE_RETRY_INTERVAL 0.10

// Normal laugh parties are exactly:
// 1: laugh, 2: taunt/battle-cry group, 3: laugh.
// End-of-round celebration ignores this limit and alternates forever.
int g_iLaughRepeatCount = 3;

// Starting with reaction two, every client receives an independent random
// delay before the next reaction. Reaction one is not randomized.
#define LAUGH_RANDOM_DELAY_MIN 2.0
#define LAUGH_RANDOM_DELAY_MAX 3.5

float g_fNextLaughAllowed;
int g_iLastLaughSourceUserId;
bool g_bRoundEndLaughTriggered;

enum ReactionChainPhase
{
    ReactionChain_None = 0,
    ReactionChain_ReadyToEmit,
    ReactionChain_WaitingForSceneEnd
};

int g_iReactionGeneration[MAXPLAYERS + 1];
int g_iReactionStep[MAXPLAYERS + 1];
bool g_bReactionEndless[MAXPLAYERS + 1];
ReactionChainPhase g_ReactionPhase[MAXPLAYERS + 1];

public Plugin myinfo =
{
    name = "l4d2_rbs_laugh",
    author = "ribs",
    description = "",
    version = VERSION,
    url = ""
};

public void OnPluginStart()
{
    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("map_transition", Event_RoundCompleted, EventHookMode_PostNoCopy);
    HookEvent("finale_vehicle_leaving", Event_RoundCompleted, EventHookMode_PostNoCopy);
}

public void OnMapStart()
{
    g_bRoundEndLaughTriggered = false;
    CancelAllReactionChains();
    ResetLaughCooldown();
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    g_bRoundEndLaughTriggered = false;
    CancelAllReactionChains();
}

public void Event_RoundCompleted(Event event, const char[] name, bool dontBroadcast)
{
    if (g_bRoundEndLaughTriggered)
    {
        return;
    }

    g_bRoundEndLaughTriggered = true;

    // Successful chapter/finale completion starts one endless per-survivor
    // chain: laugh -> taunt/battle-cry -> laugh -> taunt/battle-cry ...
    // Each next scene is scheduled only after the previous scene finishes.
    TriggerRoundEndCelebration();
}

void TriggerRoundEndCelebration()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsValidSurvivor(client))
        {
            continue;
        }

        StartReactionChain(client, 1, true, 0.0);
    }
}

public void OnClientPutInServer(int client)
{
    CancelReactionChain(client);
}

public void OnClientDisconnect(int client)
{
    if (GetClientUserId(client) == g_iLastLaughSourceUserId)
    {
        g_iLastLaughSourceUserId = 0;
    }

    CancelReactionChain(client);
}


void ResetLaughCooldown()
{
    g_fNextLaughAllowed = 0.0;
    g_iLastLaughSourceUserId = 0;
}



public Action OnVocalizeCommand(int client, const char[] vocalize, int initiator)
{
    if (initiator != client || !IsValidSurvivor(client))
    {
        return Plugin_Continue;
    }

    char clean[MAX_VOCALIZE_LENGTH];
    strcopy(clean, sizeof(clean), vocalize);

    int len = strlen(clean);

    for (int i = 1; i < len; i++)
    {
        if (IsCharMB(clean[i]))
        {
            return Plugin_Continue;
        }
    }

    if (!StrEqual(clean, LAUGH_VOCALIZE, false))
    {
        return Plugin_Continue;
    }

    // Once the chapter/finale completion loop is active, manual laughs still
    // play normally but do not restart or duplicate the endless chains.
    if (g_bRoundEndLaughTriggered)
    {
        return Plugin_Continue;
    }

    float now = GetGameTime();
    int userid = GetClientUserId(client);

    // Restore the original passed-around shared cooldown:
    // only the player who most recently triggered a party is blocked.
    // A different player can trigger immediately, becomes the new owner,
    // and restarts the timer. The player's manual laugh itself is never
    // blocked; this only suppresses starting another generated party.
    if (now < g_fNextLaughAllowed
        && userid == g_iLastLaughSourceUserId)
    {
        return Plugin_Continue;
    }

    float cooldown = (CountActiveHumanSurvivors() == 1)
        ? SINGLE_ACTIVE_SURVIVOR_COOLDOWN
        : LAUGH_COOLDOWN;

    g_iLastLaughSourceUserId = userid;
    g_fNextLaughAllowed = now + cooldown;

    TriggerLaughParty(client);

    return Plugin_Continue;
}

void TriggerLaughParty(int source)
{
    if (g_iLaughRepeatCount <= 0)
    {
        return;
    }

    for (int target = 1; target <= MaxClients; target++)
    {
        if (!IsValidSurvivor(target))
        {
            continue;
        }

        if (target == source)
        {
            // The source player's manual PlayerLaugh is reaction 1 already.
            // Start their generated chain at reaction 2 after the usual gap.
            StartReactionChain(
                target,
                2,
                false,
                LAUGH_REACTION_DELAY
                    + GetRandomFloat(
                        LAUGH_RANDOM_DELAY_MIN,
                        LAUGH_RANDOM_DELAY_MAX)
            );
            continue;
        }

        if (!IsWithinLaughRadius(source, target))
        {
            continue;
        }

        // Nearby Survivors begin with generated reaction 1: laugh.
        StartReactionChain(
            target,
            1,
            false,
            LAUGH_REACTION_DELAY
        );
    }
}

void StartReactionChain(
    int client,
    int firstStep,
    bool endless,
    float initialDelay)
{
    if (!IsValidSurvivor(client))
    {
        return;
    }

    g_iReactionGeneration[client]++;
    g_iReactionStep[client] = firstStep;
    g_bReactionEndless[client] = endless;
    g_ReactionPhase[client] = ReactionChain_ReadyToEmit;

    ScheduleReactionChainTick(
        client,
        initialDelay,
        g_iReactionGeneration[client]
    );
}

void CancelReactionChain(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_iReactionGeneration[client]++;
    g_iReactionStep[client] = 0;
    g_bReactionEndless[client] = false;
    g_ReactionPhase[client] = ReactionChain_None;
}

void CancelAllReactionChains()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        CancelReactionChain(client);
    }
}

void ScheduleReactionChainTick(
    int client,
    float delay,
    int generation)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteCell(generation);

    CreateTimer(
        delay,
        Timer_ReactionChain,
        pack,
        TIMER_DATA_HNDL_CLOSE | TIMER_FLAG_NO_MAPCHANGE
    );
}

public Action Timer_ReactionChain(Handle timer, DataPack pack)
{
    pack.Reset();

    int client = GetClientOfUserId(pack.ReadCell());
    int generation = pack.ReadCell();

    if (!IsValidSurvivor(client)
        || generation != g_iReactionGeneration[client]
        || g_ReactionPhase[client] == ReactionChain_None)
    {
        return Plugin_Stop;
    }

    if (g_ReactionPhase[client] == ReactionChain_ReadyToEmit)
    {
        // Never interrupt another vocal scene. This includes game/world lines,
        // player lines and a previous generated reaction.
        if (IsActorBusy(client))
        {
            ScheduleReactionChainTick(
                client,
                VOCALIZE_RETRY_INTERVAL,
                generation
            );
            return Plugin_Stop;
        }

        EmitReactionScene(client, g_iReactionStep[client]);
        g_ReactionPhase[client] = ReactionChain_WaitingForSceneEnd;

        // Scene Processor may need a frame before IsActorBusy() reflects the
        // newly created scene, so check shortly afterward.
        ScheduleReactionChainTick(
            client,
            VOCALIZE_RETRY_INTERVAL,
            generation
        );
        return Plugin_Stop;
    }

    // WaitingForSceneEnd: do absolutely nothing until the actor is free.
    if (IsActorBusy(client))
    {
        ScheduleReactionChainTick(
            client,
            VOCALIZE_RETRY_INTERVAL,
            generation
        );
        return Plugin_Stop;
    }

    // The previous vocal scene has now ended. Advance only now, so reactions
    // can never stack behind one another.
    if (g_bReactionEndless[client])
    {
        g_iReactionStep[client] =
            (g_iReactionStep[client] == 1) ? 2 : 1;
    }
    else
    {
        g_iReactionStep[client]++;

        if (g_iReactionStep[client] > g_iLaughRepeatCount)
        {
            CancelReactionChain(client);
            return Plugin_Stop;
        }
    }

    g_ReactionPhase[client] = ReactionChain_ReadyToEmit;

    ScheduleReactionChainTick(
        client,
        GetRandomFloat(
            LAUGH_RANDOM_DELAY_MIN,
            LAUGH_RANDOM_DELAY_MAX),
        generation
    );

    return Plugin_Stop;
}

void EmitReactionScene(int client, int reactionStep)
{
    if (!IsValidSurvivor(client) || IsActorBusy(client))
    {
        return;
    }

    char concept[32];

    // Odd reactions laugh. Even reactions use one shared taunt/battle-cry
    // group, randomly selecting a normal taunt or battle-cry/hurrah concept.
    if ((reactionStep % 2) == 1)
    {
        strcopy(concept, sizeof(concept), LAUGH_VOCALIZE);
    }
    else
    {
        GetRandomTauntBattleCryConcept(concept, sizeof(concept));
    }

    PerformSceneEx(
        client,
        concept,
        "",
        DEFAULT_SCENE_PREDELAY,
        DEFAULT_SCENE_PITCH,
        SCENE_INITIATOR_PLUGIN
    );
}

void GetRandomTauntBattleCryConcept(char[] concept, int maxlen)
{
    if (GetRandomInt(0, 1) == 0)
    {
        strcopy(concept, maxlen, TAUNT_VOCALIZE);
    }
    else
    {
        strcopy(concept, maxlen, BATTLECRY_VOCALIZE);
    }
}

int CountActiveHumanSurvivors()
{
    int count;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsValidSurvivor(client) || IsFakeClient(client))
        {
            continue;
        }

        count++;
    }

    return count;
}

bool IsWithinLaughRadius(int source, int target)
{
    float sourcePos[3];
    float targetPos[3];

    GetClientAbsOrigin(source, sourcePos);
    GetClientAbsOrigin(target, targetPos);

    return GetVectorDistance(sourcePos, targetPos) <= LAUGH_RADIUS;
}

bool IsValidSurvivor(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && GetClientTeam(client) == TEAM_SURVIVOR
        && IsPlayerAlive(client);
}

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sceneprocessor>

#define VERSION "2.12"
#define TEAM_SURVIVOR 2
#define LAUGH_VOCALIZE "PlayerLaugh"

// Approximately four car lengths, preserving the previous plugin radius.
#define LAUGH_RADIUS 600.0

// One shared cooldown blocks only repeated triggers from the player who
// activated the latest laugh party. A different player may trigger immediately
// and becomes the new blocked source while restarting the shared cooldown.
#define LAUGH_COOLDOWN 120.0
#define SINGLE_ACTIVE_SURVIVOR_COOLDOWN 10.0

// Nearby survivors wait before reacting.
#define LAUGH_REACTION_DELAY 1.0

// After a successful round, every survivor repeats the full three-reaction
// laugh/taunt sequence at this interval until the next map loads.
#define ROUND_END_CELEBRATION_INTERVAL 10.0

// Number of generated reactions played by each survivor. The default sequence is:
// 1: laugh, 2: taunt or battle cry, 3: laugh.
// If increased, reaction 4 onward alternates between any category and laugh:
// 4: laugh/taunt/battle cry, 5: laugh, 6: laugh/taunt/battle cry, and so on.
// This is intentionally not a ConVar.
int g_iLaughRepeatCount = 3;

// Starting with reaction two, every client receives an independent random
// delay before the next reaction. Reaction one is not randomized.
#define LAUGH_RANDOM_DELAY_MIN 2.0
#define LAUGH_RANDOM_DELAY_MAX 3.5

#define COACH_MDL       "models/survivors/survivor_coach.mdl"
#define NICK_MDL        "models/survivors/survivor_gambler.mdl"
#define ELLIS_MDL       "models/survivors/survivor_mechanic.mdl"
#define ROCHELLE_MDL    "models/survivors/survivor_producer.mdl"
#define FRANCIS_MDL     "models/survivors/survivor_biker.mdl"
#define BILL_MDL        "models/survivors/survivor_namvet.mdl"
#define ZOEY_MDL        "models/survivors/survivor_teenangst.mdl"
#define LOUIS_MDL       "models/survivors/survivor_manager.mdl"

enum SoundCategory
{
    SoundCategory_Laugh = 0,
    SoundCategory_Taunt,
    SoundCategory_BattleCry
};

enum SurvivorCharacter
{
    SurvivorCharacter_Unknown = -1,
    SurvivorCharacter_Coach = 0,
    SurvivorCharacter_Nick,
    SurvivorCharacter_Ellis,
    SurvivorCharacter_Rochelle,
    SurvivorCharacter_Francis,
    SurvivorCharacter_Bill,
    SurvivorCharacter_Zoey,
    SurvivorCharacter_Louis
};

float g_fNextLaughAllowed;
int g_iLastLaughSourceUserId;
bool g_bRoundEndLaughTriggered;

#define SURVIVOR_CHARACTER_COUNT 8

// Histories persist between laugh parties and are separated by client, survivor
// model and sound category. Switching models does not mix one model's sounds
// into another model's history.
ArrayList g_aUsedLaughs[MAXPLAYERS + 1][SURVIVOR_CHARACTER_COUNT];
ArrayList g_aUsedTaunts[MAXPLAYERS + 1][SURVIVOR_CHARACTER_COUNT];
ArrayList g_aUsedBattleCries[MAXPLAYERS + 1][SURVIVOR_CHARACTER_COUNT];

static const char g_sCoachLaughs[][] =
{
    "player/survivor/voice/coach/laughter01.wav",
    "player/survivor/voice/coach/laughter03.wav",
    "player/survivor/voice/coach/laughter04.wav",
    "player/survivor/voice/coach/laughter05.wav",
    "player/survivor/voice/coach/laughter06.wav",
    "player/survivor/voice/coach/laughter07.wav",
    "player/survivor/voice/coach/laughter11.wav",
    "player/survivor/voice/coach/laughter13.wav",
    "player/survivor/voice/coach/laughter14.wav",
    "player/survivor/voice/coach/laughter15.wav",
    "player/survivor/voice/coach/laughter16.wav",
    "player/survivor/voice/coach/laughter20.wav",
    "player/survivor/voice/coach/laughter21.wav",
    "player/survivor/voice/coach/laughter22.wav",
    "player/survivor/voice/coach/laughter23.wav"
};

static const char g_sCoachTaunts[][] =
{
    "player/survivor/voice/coach/taunt01.wav",
    "player/survivor/voice/coach/taunt02.wav",
    "player/survivor/voice/coach/taunt03.wav",
    "player/survivor/voice/coach/taunt04.wav",
    "player/survivor/voice/coach/taunt05.wav",
    "player/survivor/voice/coach/taunt06.wav",
    "player/survivor/voice/coach/taunt07.wav",
    "player/survivor/voice/coach/taunt08.wav"
};

static const char g_sCoachBattleCries[][] =
{
    "player/survivor/voice/coach/battlecry04.wav",
    "player/survivor/voice/coach/battlecry06.wav",
    "player/survivor/voice/coach/battlecry09.wav"
};

static const char g_sNickLaughs[][] =
{
    "player/survivor/voice/gambler/laughter01.wav",
    "player/survivor/voice/gambler/laughter02.wav",
    "player/survivor/voice/gambler/laughter03.wav",
    "player/survivor/voice/gambler/laughter17.wav"
};

static const char g_sNickTaunts[][] =
{
    "player/survivor/voice/gambler/taunt03.wav",
    "player/survivor/voice/gambler/taunt04.wav",
    "player/survivor/voice/gambler/taunt06.wav"
};

static const char g_sNickBattleCries[][] =
{
    "player/survivor/voice/gambler/battlecry01.wav",
    "player/survivor/voice/gambler/battlecry02.wav",
    "player/survivor/voice/gambler/battlecry04.wav"
};

static const char g_sEllisLaughs[][] =
{
    "player/survivor/voice/mechanic/laughter04.wav",
    "player/survivor/voice/mechanic/laughter05.wav",
    "player/survivor/voice/mechanic/laughter06.wav",
    "player/survivor/voice/mechanic/laughter08.wav",
    "player/survivor/voice/mechanic/laughter10.wav",
    "player/survivor/voice/mechanic/laughter11.wav",
    "player/survivor/voice/mechanic/laughter12.wav",
    "player/survivor/voice/mechanic/laughter13.wav",
    "player/survivor/voice/mechanic/laughter13b.wav",
    "player/survivor/voice/mechanic/laughter13c.wav",
    "player/survivor/voice/mechanic/laughter13d.wav"
};

static const char g_sEllisTaunts[][] =
{
    "player/survivor/voice/mechanic/taunt04.wav"
};

static const char g_sEllisBattleCries[][] =
{
    "player/survivor/voice/mechanic/battlecry01.wav",
    "player/survivor/voice/mechanic/battlecry02.wav",
    "player/survivor/voice/mechanic/battlecry03.wav",
    "player/survivor/voice/mechanic/battlecry04.wav"
};

static const char g_sRochelleLaughs[][] =
{
    "player/survivor/voice/producer/laughter03.wav",
    "player/survivor/voice/producer/laughter04.wav",
    "player/survivor/voice/producer/laughter08.wav",
    "player/survivor/voice/producer/laughter11.wav",
    "player/survivor/voice/producer/laughter13.wav",
    "player/survivor/voice/producer/laughter15.wav",
    "player/survivor/voice/producer/laughter16.wav"
};

static const char g_sRochelleTaunts[][] =
{
    "player/survivor/voice/producer/taunt02.wav",
    "player/survivor/voice/producer/taunt04.wav",
    "player/survivor/voice/producer/taunt06.wav",
    "player/survivor/voice/producer/taunt08.wav"
};

static const char g_sBillLaughs[][] =
{
    "player/survivor/voice/namvet/laughter04.wav",
    "player/survivor/voice/namvet/laughter11.wav"
};

static const char g_sBillTaunts[][] =
{
    "player/survivor/voice/namvet/taunt07.wav",
    "player/survivor/voice/namvet/taunt08.wav",
    "player/survivor/voice/namvet/taunt09.wav"
};

static const char g_sFrancisLaughs[][] =
{
    "player/survivor/voice/biker/laughter04.wav",
    "player/survivor/voice/biker/laughter12.wav",
    "player/survivor/voice/biker/laughter13.wav",
    "player/survivor/voice/biker/laughter14.wav",
    "player/survivor/voice/biker/laughter15.wav"
};

static const char g_sFrancisTaunts[][] =
{
    "player/survivor/voice/biker/taunt02.wav",
    "player/survivor/voice/biker/taunt03.wav",
    "player/survivor/voice/biker/taunt04.wav",
    "player/survivor/voice/biker/taunt07.wav",
    "player/survivor/voice/biker/taunt08.wav",
    "player/survivor/voice/biker/taunt09.wav",
    "player/survivor/voice/biker/taunt10.wav"
};

static const char g_sLouisLaughs[][] =
{
    "player/survivor/voice/manager/laughter04.wav",
    "player/survivor/voice/manager/laughter05.wav",
    "player/survivor/voice/manager/laughter13.wav",
    "player/survivor/voice/manager/laughter14.wav",
    "player/survivor/voice/manager/laughter16.wav",
    "player/survivor/voice/manager/laughter17.wav",
    "player/survivor/voice/manager/laughter20.wav",
    "player/survivor/voice/manager/laughter21.wav"
};

static const char g_sLouisTaunts[][] =
{
    "player/survivor/voice/manager/taunt01.wav",
    "player/survivor/voice/manager/taunt02.wav",
    "player/survivor/voice/manager/taunt03.wav",
    "player/survivor/voice/manager/taunt05.wav",
    "player/survivor/voice/manager/taunt06.wav",
    "player/survivor/voice/manager/taunt07.wav",
    "player/survivor/voice/manager/taunt08.wav",
    "player/survivor/voice/manager/taunt09.wav",
    "player/survivor/voice/manager/taunt10.wav"
};

static const char g_sZoeyLaughs[][] =
{
    "player/survivor/voice/teengirl/laughter01.wav",
    "player/survivor/voice/teengirl/laughter02.wav",
    "player/survivor/voice/teengirl/laughter04.wav",
    "player/survivor/voice/teengirl/laughter05.wav",
    "player/survivor/voice/teengirl/laughter06.wav",
    "player/survivor/voice/teengirl/laughter08.wav",
    "player/survivor/voice/teengirl/laughter11.wav",
    "player/survivor/voice/teengirl/laughter14.wav",
    "player/survivor/voice/teengirl/laughter21.wav"
};

static const char g_sZoeyTaunts[][] =
{
    "player/survivor/voice/teengirl/taunt29.wav",
    "player/survivor/voice/teengirl/taunt39.wav"
};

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

    for (int client = 1; client <= MaxClients; client++)
    {
        for (int character = 0; character < SURVIVOR_CHARACTER_COUNT; character++)
        {
            g_aUsedLaughs[client][character] = new ArrayList(ByteCountToCells(PLATFORM_MAX_PATH));
            g_aUsedTaunts[client][character] = new ArrayList(ByteCountToCells(PLATFORM_MAX_PATH));
            g_aUsedBattleCries[client][character] = new ArrayList(ByteCountToCells(PLATFORM_MAX_PATH));
        }
    }
}

public void OnPluginEnd()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        for (int character = 0; character < SURVIVOR_CHARACTER_COUNT; character++)
        {
            delete g_aUsedLaughs[client][character];
            delete g_aUsedTaunts[client][character];
            delete g_aUsedBattleCries[client][character];
        }
    }
}

public void OnMapStart()
{
    g_bRoundEndLaughTriggered = false;
    ResetLaughCooldown();
    ClearAllSoundHistories();

    PrecacheSoundSet(g_sCoachLaughs, sizeof(g_sCoachLaughs));
    PrecacheSoundSet(g_sCoachTaunts, sizeof(g_sCoachTaunts));
    PrecacheSoundSet(g_sCoachBattleCries, sizeof(g_sCoachBattleCries));

    PrecacheSoundSet(g_sNickLaughs, sizeof(g_sNickLaughs));
    PrecacheSoundSet(g_sNickTaunts, sizeof(g_sNickTaunts));
    PrecacheSoundSet(g_sNickBattleCries, sizeof(g_sNickBattleCries));

    PrecacheSoundSet(g_sEllisLaughs, sizeof(g_sEllisLaughs));
    PrecacheSoundSet(g_sEllisTaunts, sizeof(g_sEllisTaunts));
    PrecacheSoundSet(g_sEllisBattleCries, sizeof(g_sEllisBattleCries));

    PrecacheSoundSet(g_sRochelleLaughs, sizeof(g_sRochelleLaughs));
    PrecacheSoundSet(g_sRochelleTaunts, sizeof(g_sRochelleTaunts));

    PrecacheSoundSet(g_sBillLaughs, sizeof(g_sBillLaughs));
    PrecacheSoundSet(g_sBillTaunts, sizeof(g_sBillTaunts));

    PrecacheSoundSet(g_sFrancisLaughs, sizeof(g_sFrancisLaughs));
    PrecacheSoundSet(g_sFrancisTaunts, sizeof(g_sFrancisTaunts));

    PrecacheSoundSet(g_sLouisLaughs, sizeof(g_sLouisLaughs));
    PrecacheSoundSet(g_sLouisTaunts, sizeof(g_sLouisTaunts));

    PrecacheSoundSet(g_sZoeyLaughs, sizeof(g_sZoeyLaughs));
    PrecacheSoundSet(g_sZoeyTaunts, sizeof(g_sZoeyTaunts));
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    g_bRoundEndLaughTriggered = false;
}

public void Event_RoundCompleted(Event event, const char[] name, bool dontBroadcast)
{
    if (g_bRoundEndLaughTriggered)
    {
        return;
    }

    g_bRoundEndLaughTriggered = true;

    // Start immediately, then repeat the same laugh/taunt/laugh celebration
    // every ten seconds. TIMER_FLAG_NO_MAPCHANGE stops the loop when the next
    // map begins loading.
    TriggerRoundEndCelebration();
    CreateTimer(
        ROUND_END_CELEBRATION_INTERVAL,
        Timer_RoundEndCelebration,
        _,
        TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE
    );
}

public Action Timer_RoundEndCelebration(Handle timer)
{
    // This also safely stops the loop if a round is restarted on the same map.
    if (!g_bRoundEndLaughTriggered)
    {
        return Plugin_Stop;
    }

    TriggerRoundEndCelebration();
    return Plugin_Continue;
}

void TriggerRoundEndCelebration()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsValidSurvivor(client))
        {
            continue;
        }

        // Reuse the normal party sequence: laugh, taunt/battle cry, laugh.
        // Each survivor receives independent randomized spacing between lines.
        ScheduleReactionSequence(client, 1);
    }
}

public void OnClientPutInServer(int client)
{
    ClearClientSoundHistory(client);
}

public void OnClientDisconnect(int client)
{
    if (GetClientUserId(client) == g_iLastLaughSourceUserId)
    {
        g_iLastLaughSourceUserId = 0;
    }

    ClearClientSoundHistory(client);
}

void PrecacheSoundSet(const char[][] sounds, int count)
{
    for (int i = 0; i < count; i++)
    {
        PrefetchSound(sounds[i]);
        PrecacheSound(sounds[i], true);
    }
}

void ResetLaughCooldown()
{
    g_fNextLaughAllowed = 0.0;
    g_iLastLaughSourceUserId = 0;
}

void ClearAllSoundHistories()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        ClearClientSoundHistory(client);
    }
}

void ClearClientSoundHistory(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    for (int character = 0; character < SURVIVOR_CHARACTER_COUNT; character++)
    {
        if (g_aUsedLaughs[client][character] != null)
        {
            g_aUsedLaughs[client][character].Clear();
        }

        if (g_aUsedTaunts[client][character] != null)
        {
            g_aUsedTaunts[client][character].Clear();
        }

        if (g_aUsedBattleCries[client][character] != null)
        {
            g_aUsedBattleCries[client][character].Clear();
        }
    }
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

    float now = GetGameTime();
    int userid = GetClientUserId(client);

    // The shared cooldown blocks only consecutive party triggers from the
    // player who activated the latest party. A different player may trigger
    // immediately, becoming the new blocked source and restarting the timer.
    // The player's normal manual laugh is never blocked.
    if (now < g_fNextLaughAllowed && userid == g_iLastLaughSourceUserId)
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
            // The source player's manual laugh is reaction one. They join the
            // generated sequence from reaction two onward.
            ScheduleReactionSequence(target, 2);
            continue;
        }

        if (!IsWithinLaughRadius(source, target))
        {
            continue;
        }

        ScheduleReactionSequence(target, 1);
    }
}

void ScheduleReactionSequence(int client, int firstReactionNumber)
{
    // Reaction one always happens at exactly LAUGH_REACTION_DELAY.
    // Every later reaction adds only its own random delay to the previous
    // slot, keeping the sequence ordered while desynchronizing clients.
    float reactionDelay = LAUGH_REACTION_DELAY;

    for (int reactionNumber = 1; reactionNumber <= g_iLaughRepeatCount; reactionNumber++)
    {
        if (reactionNumber > 1)
        {
            reactionDelay += GetRandomFloat(LAUGH_RANDOM_DELAY_MIN, LAUGH_RANDOM_DELAY_MAX);
        }

        if (reactionNumber < firstReactionNumber)
        {
            continue;
        }

        int requestedCategory;

        if (reactionNumber == 2)
        {
            // The second reaction is always a taunt or battle cry.
            requestedCategory = -1;
        }
        else if (reactionNumber >= 4 && (reactionNumber % 2) == 0)
        {
            // From reaction four onward, even reactions can use any category.
            requestedCategory = -2;
        }
        else
        {
            // Reactions one and three, plus odd reactions from five onward, laugh.
            requestedCategory = view_as<int>(SoundCategory_Laugh);
        }

        ScheduleReaction(
            client,
            reactionDelay,
            reactionNumber == 1,
            requestedCategory
        );
    }
}

void ScheduleReaction(int client, float delay, bool firstReaction, int requestedCategory)
{
    DataPack pack = new DataPack();
    pack.WriteCell(GetClientUserId(client));
    pack.WriteCell(firstReaction);
    pack.WriteCell(requestedCategory);

    CreateTimer(
        delay,
        Timer_EmitReaction,
        pack,
        TIMER_DATA_HNDL_CLOSE | TIMER_FLAG_NO_MAPCHANGE
    );
}

public Action Timer_EmitReaction(Handle timer, DataPack pack)
{
    pack.Reset();

    int userid = pack.ReadCell();
    bool firstReaction = pack.ReadCell() != 0;
    int requestedCategory = pack.ReadCell();

    int client = GetClientOfUserId(userid);

    if (!IsValidSurvivor(client))
    {
        return Plugin_Stop;
    }

    SoundCategory category;

    if (requestedCategory == -1)
    {
        category = GetRandomTauntOrBattleCryCategory(client);

        if (category == view_as<SoundCategory>(-1))
        {
            return Plugin_Stop;
        }
    }
    else if (requestedCategory == -2)
    {
        category = GetRandomSoundCategory(client);

        if (category == view_as<SoundCategory>(-1))
        {
            return Plugin_Stop;
        }
    }
    else
    {
        category = view_as<SoundCategory>(requestedCategory);
    }

    char sound[PLATFORM_MAX_PATH];

    // Select and remember the WAV only when it is actually going to play.
    // Dead, disconnected or otherwise invalid clients do not consume history.
    if (!GetNextSoundForClient(client, category, sound, sizeof(sound)))
    {
        return Plugin_Stop;
    }

    if (firstReaction)
    {
        StopCurrentVocal(client);
    }

    EmitSoundToAll(sound, client, SNDCHAN_VOICE);
    return Plugin_Stop;
}

void StopCurrentVocal(int client)
{
    int scene = GetSceneFromActor(client);

    if (scene != INVALID_ENT_REFERENCE)
    {
        CancelScene(scene);
    }
}

SoundCategory GetRandomTauntOrBattleCryCategory(int client)
{
    SurvivorCharacter character = GetSurvivorCharacter(client);
    int choices[3];
    int choiceCount;

    if (GetSoundCount(character, SoundCategory_Taunt) > 0)
    {
        choices[choiceCount++] = view_as<int>(SoundCategory_Taunt);
    }

    if (GetSoundCount(character, SoundCategory_BattleCry) > 0)
    {
        choices[choiceCount++] = view_as<int>(SoundCategory_BattleCry);
    }

    if (choiceCount == 0)
    {
        return view_as<SoundCategory>(-1);
    }

    return view_as<SoundCategory>(choices[GetRandomInt(0, choiceCount - 1)]);
}

SoundCategory GetRandomSoundCategory(int client)
{
    SurvivorCharacter character = GetSurvivorCharacter(client);
    int choices[3];
    int choiceCount;

    if (GetSoundCount(character, SoundCategory_Laugh) > 0)
    {
        choices[choiceCount++] = view_as<int>(SoundCategory_Laugh);
    }

    if (GetSoundCount(character, SoundCategory_Taunt) > 0)
    {
        choices[choiceCount++] = view_as<int>(SoundCategory_Taunt);
    }

    if (GetSoundCount(character, SoundCategory_BattleCry) > 0)
    {
        choices[choiceCount++] = view_as<int>(SoundCategory_BattleCry);
    }

    if (choiceCount == 0)
    {
        return view_as<SoundCategory>(-1);
    }

    return view_as<SoundCategory>(choices[GetRandomInt(0, choiceCount - 1)]);
}

bool GetNextSoundForClient(int client, SoundCategory category, char[] sound, int maxlen)
{
    SurvivorCharacter character = GetSurvivorCharacter(client);

    // Custom survivor models use Rochelle's sound pool and Rochelle's separate
    // history for this client.
    if (character == SurvivorCharacter_Unknown)
    {
        character = SurvivorCharacter_Rochelle;
    }

    ArrayList usedSounds = GetUsedSoundHistory(client, character, category);

    if (usedSounds == null)
    {
        return false;
    }

    switch (character)
    {
        case SurvivorCharacter_Coach:
        {
            switch (category)
            {
                case SoundCategory_Laugh:
                    return GetNextSoundFromList(g_sCoachLaughs, sizeof(g_sCoachLaughs), usedSounds, sound, maxlen);
                case SoundCategory_Taunt:
                    return GetNextSoundFromList(g_sCoachTaunts, sizeof(g_sCoachTaunts), usedSounds, sound, maxlen);
                case SoundCategory_BattleCry:
                    return GetNextSoundFromList(g_sCoachBattleCries, sizeof(g_sCoachBattleCries), usedSounds, sound, maxlen);
            }
        }
        case SurvivorCharacter_Nick:
        {
            switch (category)
            {
                case SoundCategory_Laugh:
                    return GetNextSoundFromList(g_sNickLaughs, sizeof(g_sNickLaughs), usedSounds, sound, maxlen);
                case SoundCategory_Taunt:
                    return GetNextSoundFromList(g_sNickTaunts, sizeof(g_sNickTaunts), usedSounds, sound, maxlen);
                case SoundCategory_BattleCry:
                    return GetNextSoundFromList(g_sNickBattleCries, sizeof(g_sNickBattleCries), usedSounds, sound, maxlen);
            }
        }
        case SurvivorCharacter_Ellis:
        {
            switch (category)
            {
                case SoundCategory_Laugh:
                    return GetNextSoundFromList(g_sEllisLaughs, sizeof(g_sEllisLaughs), usedSounds, sound, maxlen);
                case SoundCategory_Taunt:
                    return GetNextSoundFromList(g_sEllisTaunts, sizeof(g_sEllisTaunts), usedSounds, sound, maxlen);
                case SoundCategory_BattleCry:
                    return GetNextSoundFromList(g_sEllisBattleCries, sizeof(g_sEllisBattleCries), usedSounds, sound, maxlen);
            }
        }
        case SurvivorCharacter_Rochelle:
        {
            switch (category)
            {
                case SoundCategory_Laugh:
                    return GetNextSoundFromList(g_sRochelleLaughs, sizeof(g_sRochelleLaughs), usedSounds, sound, maxlen);
                case SoundCategory_Taunt:
                    return GetNextSoundFromList(g_sRochelleTaunts, sizeof(g_sRochelleTaunts), usedSounds, sound, maxlen);
            }
        }
        case SurvivorCharacter_Francis:
        {
            switch (category)
            {
                case SoundCategory_Laugh:
                    return GetNextSoundFromList(g_sFrancisLaughs, sizeof(g_sFrancisLaughs), usedSounds, sound, maxlen);
                case SoundCategory_Taunt:
                    return GetNextSoundFromList(g_sFrancisTaunts, sizeof(g_sFrancisTaunts), usedSounds, sound, maxlen);
            }
        }
        case SurvivorCharacter_Bill:
        {
            switch (category)
            {
                case SoundCategory_Laugh:
                    return GetNextSoundFromList(g_sBillLaughs, sizeof(g_sBillLaughs), usedSounds, sound, maxlen);
                case SoundCategory_Taunt:
                    return GetNextSoundFromList(g_sBillTaunts, sizeof(g_sBillTaunts), usedSounds, sound, maxlen);
            }
        }
        case SurvivorCharacter_Zoey:
        {
            switch (category)
            {
                case SoundCategory_Laugh:
                    return GetNextSoundFromList(g_sZoeyLaughs, sizeof(g_sZoeyLaughs), usedSounds, sound, maxlen);
                case SoundCategory_Taunt:
                    return GetNextSoundFromList(g_sZoeyTaunts, sizeof(g_sZoeyTaunts), usedSounds, sound, maxlen);
            }
        }
        case SurvivorCharacter_Louis:
        {
            switch (category)
            {
                case SoundCategory_Laugh:
                    return GetNextSoundFromList(g_sLouisLaughs, sizeof(g_sLouisLaughs), usedSounds, sound, maxlen);
                case SoundCategory_Taunt:
                    return GetNextSoundFromList(g_sLouisTaunts, sizeof(g_sLouisTaunts), usedSounds, sound, maxlen);
            }
        }
    }

    // Fallback for custom survivor models.
    switch (category)
    {
        case SoundCategory_Laugh:
            return GetNextSoundFromList(g_sRochelleLaughs, sizeof(g_sRochelleLaughs), usedSounds, sound, maxlen);
        case SoundCategory_Taunt:
            return GetNextSoundFromList(g_sRochelleTaunts, sizeof(g_sRochelleTaunts), usedSounds, sound, maxlen);
    }

    return false;
}

bool GetNextSoundFromList(const char[][] sounds, int count, ArrayList usedSounds, char[] sound, int maxlen)
{
    if (count <= 0)
    {
        return false;
    }

    int remaining;

    // Random without replacement: every WAV is played once before this
    // category can start a new cycle.
    for (int i = 0; i < count; i++)
    {
        if (IsSoundUsed(usedSounds, sounds[i]))
        {
            continue;
        }

        remaining++;

        if (GetRandomInt(1, remaining) == 1)
        {
            strcopy(sound, maxlen, sounds[i]);
        }
    }

    if (remaining > 0)
    {
        usedSounds.PushString(sound);
        return true;
    }

    // The category is exhausted. Replay the WAV that was selected first in the
    // completed cycle because it is now the farthest-played sound. Then clear
    // the completed cycle and remember that replay as the first sound of the
    // new cycle, preventing an immediate duplicate on the following selection.
    usedSounds.GetString(0, sound, maxlen);
    usedSounds.Clear();
    usedSounds.PushString(sound);
    return true;
}

ArrayList GetUsedSoundHistory(int client, SurvivorCharacter character, SoundCategory category)
{
    int characterIndex = view_as<int>(character);

    if (client < 1 || client > MaxClients
        || characterIndex < 0 || characterIndex >= SURVIVOR_CHARACTER_COUNT)
    {
        return null;
    }

    switch (category)
    {
        case SoundCategory_Laugh:
            return g_aUsedLaughs[client][characterIndex];
        case SoundCategory_Taunt:
            return g_aUsedTaunts[client][characterIndex];
        case SoundCategory_BattleCry:
            return g_aUsedBattleCries[client][characterIndex];
    }

    return null;
}

int GetSoundCount(SurvivorCharacter character, SoundCategory category)
{
    switch (character)
    {
        case SurvivorCharacter_Coach:
        {
            switch (category)
            {
                case SoundCategory_Laugh: return sizeof(g_sCoachLaughs);
                case SoundCategory_Taunt: return sizeof(g_sCoachTaunts);
                case SoundCategory_BattleCry: return sizeof(g_sCoachBattleCries);
            }
        }
        case SurvivorCharacter_Nick:
        {
            switch (category)
            {
                case SoundCategory_Laugh: return sizeof(g_sNickLaughs);
                case SoundCategory_Taunt: return sizeof(g_sNickTaunts);
                case SoundCategory_BattleCry: return sizeof(g_sNickBattleCries);
            }
        }
        case SurvivorCharacter_Ellis:
        {
            switch (category)
            {
                case SoundCategory_Laugh: return sizeof(g_sEllisLaughs);
                case SoundCategory_Taunt: return sizeof(g_sEllisTaunts);
                case SoundCategory_BattleCry: return sizeof(g_sEllisBattleCries);
            }
        }
        case SurvivorCharacter_Rochelle:
        {
            switch (category)
            {
                case SoundCategory_Laugh: return sizeof(g_sRochelleLaughs);
                case SoundCategory_Taunt: return sizeof(g_sRochelleTaunts);
            }
        }
        case SurvivorCharacter_Francis:
        {
            switch (category)
            {
                case SoundCategory_Laugh: return sizeof(g_sFrancisLaughs);
                case SoundCategory_Taunt: return sizeof(g_sFrancisTaunts);
            }
        }
        case SurvivorCharacter_Bill:
        {
            switch (category)
            {
                case SoundCategory_Laugh: return sizeof(g_sBillLaughs);
                case SoundCategory_Taunt: return sizeof(g_sBillTaunts);
            }
        }
        case SurvivorCharacter_Zoey:
        {
            switch (category)
            {
                case SoundCategory_Laugh: return sizeof(g_sZoeyLaughs);
                case SoundCategory_Taunt: return sizeof(g_sZoeyTaunts);
            }
        }
        case SurvivorCharacter_Louis:
        {
            switch (category)
            {
                case SoundCategory_Laugh: return sizeof(g_sLouisLaughs);
                case SoundCategory_Taunt: return sizeof(g_sLouisTaunts);
            }
        }
        case SurvivorCharacter_Unknown:
        {
            switch (category)
            {
                case SoundCategory_Laugh: return sizeof(g_sRochelleLaughs);
                case SoundCategory_Taunt: return sizeof(g_sRochelleTaunts);
            }
        }
    }

    return 0;
}

SurvivorCharacter GetSurvivorCharacter(int client)
{
    char model[PLATFORM_MAX_PATH];
    GetClientModel(client, model, sizeof(model));

    if (StrEqual(model, COACH_MDL, false))
    {
        return SurvivorCharacter_Coach;
    }
    else if (StrEqual(model, NICK_MDL, false))
    {
        return SurvivorCharacter_Nick;
    }
    else if (StrEqual(model, ELLIS_MDL, false))
    {
        return SurvivorCharacter_Ellis;
    }
    else if (StrEqual(model, ROCHELLE_MDL, false))
    {
        return SurvivorCharacter_Rochelle;
    }
    else if (StrEqual(model, FRANCIS_MDL, false))
    {
        return SurvivorCharacter_Francis;
    }
    else if (StrEqual(model, BILL_MDL, false))
    {
        return SurvivorCharacter_Bill;
    }
    else if (StrEqual(model, ZOEY_MDL, false))
    {
        return SurvivorCharacter_Zoey;
    }
    else if (StrEqual(model, LOUIS_MDL, false))
    {
        return SurvivorCharacter_Louis;
    }

    return SurvivorCharacter_Unknown;
}

bool IsSoundUsed(ArrayList usedSounds, const char[] candidate)
{
    char usedSound[PLATFORM_MAX_PATH];

    for (int i = 0; i < usedSounds.Length; i++)
    {
        usedSounds.GetString(i, usedSound, sizeof(usedSound));

        if (StrEqual(usedSound, candidate, false))
        {
            return true;
        }
    }

    return false;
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

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>

#define PLUGIN_VERSION "2.5"
#define MAX_ITEMS 64
#define MAX_VALUE_LEN 64
#define MAX_MAP_LEN 128

public Plugin myinfo =
{
    name = "l4d2_rbs_lock",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

ConVar g_hGametypeAllowed;
ConVar g_hGametypeBlocked;
ConVar g_hDifficultyAllowed;
ConVar g_hDifficultyBlocked;
ConVar g_hMpGamemode;
ConVar g_hZDifficulty;

char g_sGametypeAllowed[MAX_ITEMS][MAX_VALUE_LEN];
char g_sGametypeBlocked[MAX_ITEMS][MAX_VALUE_LEN];
char g_sDifficultyAllowed[MAX_ITEMS][MAX_VALUE_LEN];
char g_sDifficultyBlocked[MAX_ITEMS][MAX_VALUE_LEN];

int g_iGametypeAllowedCount;
int g_iGametypeBlockedCount;
int g_iDifficultyAllowedCount;
int g_iDifficultyBlockedCount;

Handle g_hTimer = null;

bool g_bChanging = false;
bool g_bChangingMap = false;

public void OnPluginStart()
{
    g_hGametypeAllowed = CreateConVar(
        "l4d2_rbs_lock_gametype_allowed",
        "",
        "",
        FCVAR_NONE
    );
    g_hGametypeBlocked = CreateConVar(
        "l4d2_rbs_lock_gametype_blocked",
        "",
        "",
        FCVAR_NONE
    );
    g_hDifficultyAllowed = CreateConVar(
        "l4d2_rbs_lock_difficulty_allowed",
        "",
        "",
        FCVAR_NONE
    );
    g_hDifficultyBlocked = CreateConVar(
        "l4d2_rbs_lock_difficulty_blocked",
        "",
        "",
        FCVAR_NONE
    );

    AutoExecConfig(true, "l4d2_rbs_lock");


    g_hMpGamemode = FindConVar("mp_gamemode");
    g_hZDifficulty = FindConVar("z_difficulty");

    g_hGametypeAllowed.AddChangeHook(OnLockCvarChanged);
    g_hGametypeBlocked.AddChangeHook(OnLockCvarChanged);
    g_hDifficultyAllowed.AddChangeHook(OnLockCvarChanged);
    g_hDifficultyBlocked.AddChangeHook(OnLockCvarChanged);

    if (g_hMpGamemode != null)
    {
        g_hMpGamemode.AddChangeHook(OnGameCvarChanged);
    }

    if (g_hZDifficulty != null)
    {
        g_hZDifficulty.AddChangeHook(OnGameCvarChanged);
    }

    ParseAllLists();
}

public void OnConfigsExecuted()
{
    ParseAllLists();
    ScheduleCheck(0.5);
}


public void OnMapStart()
{
    g_bChangingMap = false;
    ScheduleCheck(1.0);
}

public void OnMapEnd()
{
    StopCheckTimer();
}

public void OnPluginEnd()
{
    StopCheckTimer();
}

public void OnLockCvarChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
    ParseAllLists();
    ScheduleCheck(0.1);
}

public void OnGameCvarChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
    if (g_bChanging)
    {
        return;
    }

    ScheduleCheck(0.1);
}

public Action Timer_Check(Handle timer)
{
    g_hTimer = null;
    CheckDifficulty();
    CheckGametype();
    return Plugin_Stop;
}

void ScheduleCheck(float delay)
{
    StopCheckTimer();
    g_hTimer = CreateTimer(delay, Timer_Check, _, TIMER_FLAG_NO_MAPCHANGE);
}

void StopCheckTimer()
{
    if (g_hTimer != null)
    {
        KillTimer(g_hTimer);
        g_hTimer = null;
    }
}

void ParseAllLists()
{
    ParseCvarList(g_hGametypeAllowed, g_sGametypeAllowed, g_iGametypeAllowedCount);
    ParseCvarList(g_hGametypeBlocked, g_sGametypeBlocked, g_iGametypeBlockedCount);
    ParseCvarList(g_hDifficultyAllowed, g_sDifficultyAllowed, g_iDifficultyAllowedCount);
    ParseCvarList(g_hDifficultyBlocked, g_sDifficultyBlocked, g_iDifficultyBlockedCount);
}

void ParseCvarList(ConVar cvar, char list[MAX_ITEMS][MAX_VALUE_LEN], int &count)
{
    count = 0;

    for (int i = 0; i < MAX_ITEMS; i++)
    {
        list[i][0] = '\0';
    }

    if (cvar == null)
    {
        return;
    }

    char value[1024];
    cvar.GetString(value, sizeof(value));

    int len = strlen(value);
    int start = 0;

    for (int i = 0; i <= len && count < MAX_ITEMS; i++)
    {
        if (value[i] == ',' || value[i] == '\0')
        {
            int out = 0;

            for (int j = start; j < i && out < MAX_VALUE_LEN - 1; j++)
            {
                list[count][out++] = value[j];
            }

            list[count][out] = '\0';
            TrimString(list[count]);

            if (list[count][0] != '\0')
            {
                count++;
            }

            start = i + 1;
        }
    }
}

void CheckGametype()
{
    if (g_hMpGamemode == null)
    {
        return;
    }

    char current[MAX_VALUE_LEN];
    g_hMpGamemode.GetString(current, sizeof(current));
    TrimString(current);

    if (PassesGametype(current))
    {
        return;
    }

    if (g_iGametypeAllowedCount < 1)
    {
        return;
    }

    g_bChanging = true;
    g_hMpGamemode.SetString(g_sGametypeAllowed[0], false, false);
    g_bChanging = false;

    ChangeCurrentMap();
}

void CheckDifficulty()
{
    if (g_hZDifficulty == null)
    {
        return;
    }

    char current[MAX_VALUE_LEN];
    g_hZDifficulty.GetString(current, sizeof(current));
    TrimString(current);

    if (PassesDifficulty(current))
    {
        return;
    }

    if (g_iDifficultyAllowedCount < 1)
    {
        return;
    }

    g_bChanging = true;
    g_hZDifficulty.SetString(g_sDifficultyAllowed[0], false, false);
    g_bChanging = false;
}

bool PassesGametype(const char[] value)
{
    if (HasExact(g_sGametypeBlocked, g_iGametypeBlockedCount, value))
    {
        return false;
    }

    if (g_iGametypeAllowedCount > 0 && !HasSubstring(g_sGametypeAllowed, g_iGametypeAllowedCount, value))
    {
        return false;
    }

    return true;
}

bool PassesDifficulty(const char[] value)
{
    if (HasExact(g_sDifficultyBlocked, g_iDifficultyBlockedCount, value))
    {
        return false;
    }

    if (g_iDifficultyAllowedCount > 0 && !HasExact(g_sDifficultyAllowed, g_iDifficultyAllowedCount, value))
    {
        return false;
    }

    return true;
}

bool HasExact(char list[MAX_ITEMS][MAX_VALUE_LEN], int count, const char[] value)
{
    for (int i = 0; i < count; i++)
    {
        if (StrEqual(list[i], value, false))
        {
            return true;
        }
    }

    return false;
}

bool HasSubstring(char list[MAX_ITEMS][MAX_VALUE_LEN], int count, const char[] value)
{
    for (int i = 0; i < count; i++)
    {
        if (StrContains(value, list[i], false) != -1)
        {
            return true;
        }
    }

    return false;
}



void ChangeCurrentMap()
{
    if (g_bChangingMap)
    {
        return;
    }

    char map[MAX_MAP_LEN];
    GetCurrentMap(map, sizeof(map));

    if (map[0] == '\0')
    {
        return;
    }

    g_bChangingMap = true;
    ServerCommand("changelevel %s", map);
}

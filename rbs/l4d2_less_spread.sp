#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <left4dhooks>

#define PLUGIN_VERSION "1.0.7"

// ============================================================================
// Edit these values, then recompile.
// 0.0 = no spread / no recoil for that attribute.
// ============================================================================
#define SPREAD_PER_SHOT          0.0
#define MAX_SPREAD               0.0
#define SPREAD_DECAY             9999.0
#define MIN_DUCKING_SPREAD       0.0
#define MIN_STANDING_SPREAD      0.0
#define MIN_IN_AIR_SPREAD        0.0
#define MAX_MOVEMENT_SPREAD      0.0
#define VERTICAL_PUNCH           0.0
#define HORIZONTAL_PUNCH         0.0

// Left4DHooks notes HorizontalPunch may need this game cvar enabled.
// This does NOT create a custom ConVar; it only sets Valve's existing cvar.
#define ENABLE_HORIZONTAL_PUNCH_CVAR 1

// Restore original weapon attributes when the plugin unloads/reloads.
#define RESTORE_ON_PLUGIN_END    1

#define NUM_FLOAT_ATTRS          9
#define VERIFY_INTERVAL          5.0
#define READY_RETRY_INTERVAL     2.0
#define FLOAT_EPSILON            0.001

public Plugin myinfo =
{
    name = "[L4D2] Less Spread",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

static const char g_sWeapons[][] =
{
    // Pistols
    "weapon_pistol",
    "weapon_pistol_magnum",

    // SMGs
    "weapon_smg",
    "weapon_smg_silenced",
    "weapon_smg_mp5",

    // Rifles
    "weapon_rifle",
    "weapon_rifle_ak47",
    "weapon_rifle_desert",
    "weapon_rifle_sg552",
    "weapon_rifle_m60",

    // Snipers
    "weapon_hunting_rifle",
    "weapon_sniper_military",
    "weapon_sniper_scout",
    "weapon_sniper_awp",

    // Shotguns
    "weapon_pumpshotgun",
    "weapon_shotgun_chrome",
    "weapon_autoshotgun",
    "weapon_shotgun_spas",

    // Explosive launcher
    "weapon_grenade_launcher"
};

static const L4D2FloatWeaponAttributes g_iFloatAttrs[NUM_FLOAT_ATTRS] =
{
    L4D2FWA_SpreadPerShot,
    L4D2FWA_MaxSpread,
    L4D2FWA_SpreadDecay,
    L4D2FWA_MinDuckingSpread,
    L4D2FWA_MinStandingSpread,
    L4D2FWA_MinInAirSpread,
    L4D2FWA_MaxMovementSpread,
    L4D2FWA_VerticalPunch,
    L4D2FWA_HorizontalPunch
};

static const float g_fTargetFloat[NUM_FLOAT_ATTRS] =
{
    SPREAD_PER_SHOT,
    MAX_SPREAD,
    SPREAD_DECAY,
    MIN_DUCKING_SPREAD,
    MIN_STANDING_SPREAD,
    MIN_IN_AIR_SPREAD,
    MAX_MOVEMENT_SPREAD,
    VERTICAL_PUNCH,
    HORIZONTAL_PUNCH
};

float g_fOriginalFloat[sizeof(g_sWeapons)][NUM_FLOAT_ATTRS];
bool g_bSaved[sizeof(g_sWeapons)];

Handle g_hVerifyTimer = null;
Handle g_hReadyTimer = null;
bool g_bPatchFrameQueued = false;
bool g_bDatabaseWarningShown = false;

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errMax, "This plugin only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);

    // Do not call the weapon natives directly during plugin startup. Depending
    // on plugin load order, Left4DHooks may not have finished resolving its
    // WeaponInfoDatabase pointer yet.
    QueuePatchCycle();
}

public void OnMapStart()
{
    QueuePatchCycle();
}

public void OnConfigsExecuted()
{
    QueuePatchCycle();
}

public void OnMapEnd()
{
    StopVerifyTimer();
    StopReadyTimer();
    g_bPatchFrameQueued = false;
}

public void OnPluginEnd()
{
    StopVerifyTimer();
    StopReadyTimer();

#if RESTORE_ON_PLUGIN_END
    // Never call weapon natives while Left4DHooks or its database is missing.
    if (WeaponDatabaseReady())
    {
        RestoreOriginalValues();
    }
#endif
}

public void OnLibraryAdded(const char[] name)
{
    if (StrEqual(name, "left4dhooks"))
    {
        QueuePatchCycle();
    }
}

public void OnLibraryRemoved(const char[] name)
{
    if (StrEqual(name, "left4dhooks"))
    {
        StopVerifyTimer();
        StopReadyTimer();
        g_bDatabaseWarningShown = false;
    }
}

// Left4DHooks 1.167+ include forward name.
public void L4D_OnLeft4DHooks_OnMapStart()
{
    QueuePatchCycle();
}

// Runtime forward name used by Left4DHooks 1.168.
public void L4D_OnMapStart_Left4DHooks()
{
    QueuePatchCycle();
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    QueuePatchCycle();
}

void QueuePatchCycle()
{
    if (g_bPatchFrameQueued)
    {
        return;
    }

    g_bPatchFrameQueued = true;
    RequestFrame(Frame_StartPatchCycle);
}

public void Frame_StartPatchCycle(any data)
{
    g_bPatchFrameQueued = false;
    StartPatchCycle();
}

void StartPatchCycle()
{
    StopVerifyTimer();

    if (!WeaponDatabaseReady())
    {
        ScheduleReadyTimer();
        return;
    }

    StopReadyTimer();

    if (g_bDatabaseWarningShown)
    {
        PrintToServer("[Less Spread] Left4DHooks weapon database is now available; applying patch.");
        g_bDatabaseWarningShown = false;
    }

    // 1. Save original values.
    SaveOriginalValues();

    // 2. Apply modified values immediately.
    ApplyWeaponPatch();

    // 3. Create a 5 second timer to check if the values stayed applied.
    CreateVerifyTimer();
}

bool WeaponDatabaseReady()
{
    if (GetFeatureStatus(FeatureType_Native, "L4D_GetPointer") != FeatureStatus_Available
        || GetFeatureStatus(FeatureType_Native, "L4D2_IsValidWeapon") != FeatureStatus_Available
        || GetFeatureStatus(FeatureType_Native, "L4D2_GetFloatWeaponAttribute") != FeatureStatus_Available
        || GetFeatureStatus(FeatureType_Native, "L4D2_SetFloatWeaponAttribute") != FeatureStatus_Available)
    {
        return false;
    }

    // L4D_GetPointer returns Address_Null safely. In contrast,
    // L4D2_IsValidWeapon throws when this database pointer is null.
    return L4D_GetPointer(POINTER_WEAPONINFO) != Address_Null;
}

void ScheduleReadyTimer()
{
    if (!g_bDatabaseWarningShown)
    {
        LogError("[Less Spread] Left4DHooks WeaponInfoDatabase is unavailable. Waiting and retrying; verify that left4dhooks.smx and left4dhooks.l4d2.txt are a matching, current pair.");
        g_bDatabaseWarningShown = true;
    }

    if (g_hReadyTimer == null)
    {
        g_hReadyTimer = CreateTimer(
            READY_RETRY_INTERVAL,
            Timer_WaitForWeaponDatabase,
            0,
            TIMER_FLAG_NO_MAPCHANGE
        );
    }
}

void StopReadyTimer()
{
    if (g_hReadyTimer != null)
    {
        delete g_hReadyTimer;
        g_hReadyTimer = null;
    }
}

public Action Timer_WaitForWeaponDatabase(Handle timer, any data)
{
    g_hReadyTimer = null;
    QueuePatchCycle();
    return Plugin_Stop;
}

void CreateVerifyTimer()
{
    StopVerifyTimer();

    g_hVerifyTimer = CreateTimer(
        VERIFY_INTERVAL,
        Timer_VerifyWeaponPatch,
        0,
        TIMER_FLAG_NO_MAPCHANGE
    );
}

void StopVerifyTimer()
{
    if (g_hVerifyTimer != null)
    {
        delete g_hVerifyTimer;
        g_hVerifyTimer = null;
    }
}

public Action Timer_VerifyWeaponPatch(Handle timer, any data)
{
    g_hVerifyTimer = null;

    if (!WeaponDatabaseReady())
    {
        ScheduleReadyTimer();
        return Plugin_Stop;
    }

    // 4. Check if the modified values are still applied.
    if (VerifyWeaponPatch())
    {
        // 5. If applied, do nothing.
        PrintToServer("[Less Spread] Weapon attributes verified. No further action needed.");
        return Plugin_Stop;
    }

    // 6. If not applied, apply values again and create another 5 second timer.
    PrintToServer("[Less Spread] Weapon attributes were not applied or were reset. Reapplying.");

    ApplyWeaponPatch();
    CreateVerifyTimer();

    return Plugin_Stop;
}

void ApplyWeaponPatch()
{
#if ENABLE_HORIZONTAL_PUNCH_CVAR
    ConVar hHorizPunch = FindConVar("z_gun_horiz_punch");
    if (hHorizPunch != null)
    {
        hHorizPunch.IntValue = 1;
    }
#endif

    for (int i = 0; i < sizeof(g_sWeapons); i++)
    {
        if (!L4D2_IsValidWeapon(g_sWeapons[i]))
        {
            continue;
        }

        ApplyTargetValues(g_sWeapons[i]);
    }
}

void ApplyTargetValues(const char[] weapon)
{
    for (int attr = 0; attr < NUM_FLOAT_ATTRS; attr++)
    {
        L4D2_SetFloatWeaponAttribute(
            weapon,
            g_iFloatAttrs[attr],
            g_fTargetFloat[attr]
        );
    }
}

bool VerifyWeaponPatch()
{
    int checkedWeapons = 0;

    for (int i = 0; i < sizeof(g_sWeapons); i++)
    {
        if (!L4D2_IsValidWeapon(g_sWeapons[i]))
        {
            continue;
        }

        checkedWeapons++;

        for (int attr = 0; attr < NUM_FLOAT_ATTRS; attr++)
        {
            float currentValue = L4D2_GetFloatWeaponAttribute(
                g_sWeapons[i],
                g_iFloatAttrs[attr]
            );

            if (!FloatAlmostEqual(currentValue, g_fTargetFloat[attr]))
            {
                return false;
            }
        }
    }

    // If no weapons are valid yet, the patch has not really applied.
    return checkedWeapons > 0;
}

bool FloatAlmostEqual(float a, float b)
{
    return FloatAbs(a - b) <= FLOAT_EPSILON;
}

void SaveOriginalValues()
{
    for (int i = 0; i < sizeof(g_sWeapons); i++)
    {
        if (g_bSaved[i])
        {
            continue;
        }

        if (!L4D2_IsValidWeapon(g_sWeapons[i]))
        {
            continue;
        }

        for (int attr = 0; attr < NUM_FLOAT_ATTRS; attr++)
        {
            g_fOriginalFloat[i][attr] = L4D2_GetFloatWeaponAttribute(
                g_sWeapons[i],
                g_iFloatAttrs[attr]
            );
        }

        g_bSaved[i] = true;
    }
}

void RestoreOriginalValues()
{
    for (int i = 0; i < sizeof(g_sWeapons); i++)
    {
        if (!g_bSaved[i])
        {
            continue;
        }

        if (!L4D2_IsValidWeapon(g_sWeapons[i]))
        {
            continue;
        }

        for (int attr = 0; attr < NUM_FLOAT_ATTRS; attr++)
        {
            L4D2_SetFloatWeaponAttribute(
                g_sWeapons[i],
                g_iFloatAttrs[attr],
                g_fOriginalFloat[i][attr]
            );
        }
    }
}
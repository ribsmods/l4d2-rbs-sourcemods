#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS WALL - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. This plugin supports Left 4 Dead 2 only and requires DHooks, SDKHooks, and Left4DHooks.
 * 6. Preserve both original player collision-mask detours and their MASK_SHOT_HULL overrides.
 * 7. Reuse l4d2_rbs_realism gamedata; do not change detour signatures without verification.
 * 8. RBS TAB is the sole source of truth for all player-facing feature preferences.
 * 9. Read all four afterhours_ preferences directly through RBS_TAB_GetPreference.
 * 10. Never cache preference values; missing, unavailable, or disabled preferences mean OFF.
 * 11. No commands, ConVars, menus, cookies, or independent activation/persistence state.
 * 12. Mid-air jumps require a fresh jump press while airborne; there is no jump limit.
 * 13. Each accepted mid-air jump converts 25% of downward velocity into horizontal speed in the current travel direction.
 * 14. Ledge protection follows the supplied RBS BHOP ledge-prevention/release mechanism.
 * 15. Fall protection blocks DMG_FALL only; all other damage remains unchanged.
 *
 * CHANGELOG:
 * 1.09 - Match TAB 1.125 shortened No Invisible Walls and Ledge Protection preference keys.
 *        No movement, collision or damage behavior changes.
 * 1.08 - Convert 25% of downward velocity into horizontal acceleration on each accepted mid-air jump.
 * 1.07 - Add cumulative horizontal acceleration to each accepted mid-air jump.
 * 1.06 - Restore fall-damage immunity as an independent TAB preference.
 */

#include <sourcemod>
#include <sdktools>
#include <dhooks>
#include <sdkhooks>
#include <left4dhooks>
#include <l4d2_rbs_tab>

#define PLUGIN_VERSION "1.09"
#define GAMEDATA "l4d2_rbs_realism"

#define AIR_JUMP_VELOCITY 290.0
#define AIR_JUMP_FALL_SPEED_TRANSFER 0.25
#define LEDGE_REENABLE_DELAY 1.0
#define LEDGE_RELEASE_UP_SPEED 180.0

#define AFTERHOURS_NO_INVISIBLE_WALLS "afterhours_no_inv_walls"
#define AFTERHOURS_UNLIMITED_JUMP "afterhours_unlimited_jump"
#define AFTERHOURS_LEDGE_PROTECTION "afterhours_ledge_guard"
#define AFTERHOURS_NO_FALL_DAMAGE "afterhours_no_fall_damage"

#if !defined DMG_FALL
#define DMG_FALL (1 << 5)
#endif

public Plugin myinfo =
{
    name = "l4d2_rbs_wall",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

bool g_bWasJumpHeld[MAXPLAYERS + 1];
bool g_bLedgeReleasePending[MAXPLAYERS + 1];
bool g_bHasSafeMotion[MAXPLAYERS + 1];

float g_fSafeOrigin[MAXPLAYERS + 1][3];
float g_fSafeVelocity[MAXPLAYERS + 1][3];

int g_iMovementClient;

methodmap GameDataWrapper < GameData
{
    public GameDataWrapper(const char[] file)
    {
        GameData gd = new GameData(file);

        if (!gd)
            SetFailState("[RBS WALL] Missing gamedata file \"%s\".", file);

        return view_as<GameDataWrapper>(gd);
    }

    public DynamicDetour CreateDetourOrFail(const char[] name,
                                             bool now = true,
                                             DHookCallback preHook = INVALID_FUNCTION,
                                             DHookCallback postHook = INVALID_FUNCTION)
    {
        DynamicDetour detour = DynamicDetour.FromConf(this, name);

        if (!detour)
            SetFailState("[RBS WALL] Missing detour setup \"%s\".", name);

        if (now)
        {
            if (preHook != INVALID_FUNCTION && !detour.Enable(Hook_Pre, preHook))
                SetFailState("[RBS WALL] Failed pre-detour \"%s\".", name);

            if (postHook != INVALID_FUNCTION && !detour.Enable(Hook_Post, postHook))
                SetFailState("[RBS WALL] Failed post-detour \"%s\".", name);
        }

        return detour;
    }
}

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errMax, "This plugin only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    MarkNativeAsOptional("RBS_TAB_GetPreference");
    return APLRes_Success;
}

public void OnPluginStart()
{
    HookEvent("player_ledge_grab", Event_WallLedgeGrab, EventHookMode_Post);
    HookEvent("player_spawn", Event_ResetMovementState, EventHookMode_Post);
    HookEvent("player_death", Event_ResetMovementState, EventHookMode_Post);
    HookEvent("player_team", Event_ResetMovementState, EventHookMode_Post);

    // Fall immunity is independently authorized by TAB for each damage event.
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client))
            SDKHook(client, SDKHook_OnTakeDamage, OnTakeDamage);
    }

    InitAirWallDetours();
}

public void OnClientPutInServer(int client)
{
    ResetClientState(client);
    SDKHook(client, SDKHook_OnTakeDamage, OnTakeDamage);
}

public void OnClientDisconnect(int client)
{
    ResetClientState(client);

    if (g_iMovementClient == client)
        g_iMovementClient = 0;
}

void ResetClientState(int client)
{
    g_bWasJumpHeld[client] = false;
    g_bLedgeReleasePending[client] = false;
    g_bHasSafeMotion[client] = false;

    for (int axis = 0; axis < 3; axis++)
    {
        g_fSafeOrigin[client][axis] = 0.0;
        g_fSafeVelocity[client][axis] = 0.0;
    }
}

public Action Event_ResetMovementState(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));

    if (client >= 1 && client <= MaxClients)
    {
        g_bWasJumpHeld[client] = false;
        g_bLedgeReleasePending[client] = false;
        g_bHasSafeMotion[client] = false;
    }

    return Plugin_Continue;
}

/*
 * TAB is authoritative. Every call performs a fresh native read so a preference
 * becoming unavailable (including outside TAB's After Hours window) takes effect
 * immediately. Any failed read or value other than "1" is OFF.
 */
bool IsAfterHoursPreferenceEnabled(int client, const char[] preference)
{
    if (client < 1 || client > MaxClients || !IsClientInGame(client))
        return false;

    if (GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference") != FeatureStatus_Available)
        return false;

    char value[8];
    if (!RBS_TAB_GetPreference(client, preference, value, sizeof(value)))
        return false;

    return StrEqual(value, "1");
}

bool IsValidWallClient(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && IsPlayerAlive(client);
}

bool IsValidWallSurvivor(int client)
{
    return IsValidWallClient(client) && GetClientTeam(client) == 2;
}

bool IsInLedgeState(int client)
{
    if (client < 1 || client > MaxClients || !IsClientInGame(client))
        return false;

    if (HasEntProp(client, Prop_Send, "m_isHangingFromLedge")
        && GetEntProp(client, Prop_Send, "m_isHangingFromLedge") != 0)
    {
        return true;
    }

    if (HasEntProp(client, Prop_Send, "m_isFallingFromLedge")
        && GetEntProp(client, Prop_Send, "m_isFallingFromLedge") != 0)
    {
        return true;
    }

    return false;
}

bool IsSurvivorIncapacitated(int client)
{
    if (client < 1 || client > MaxClients || !IsClientInGame(client))
        return true;

    if (IsInLedgeState(client))
        return false;

    return HasEntProp(client, Prop_Send, "m_isIncapacitated")
        && GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0;
}

bool IsLedgeProtectionActive(int client)
{
    return IsValidWallSurvivor(client)
        && IsAfterHoursPreferenceEnabled(client, AFTERHOURS_LEDGE_PROTECTION);
}

void RememberSafeMotion(int client)
{
    if (!IsLedgeProtectionActive(client) || IsInLedgeState(client))
        return;

    GetClientAbsOrigin(client, g_fSafeOrigin[client]);
    GetEntPropVector(client, Prop_Data, "m_vecAbsVelocity", g_fSafeVelocity[client]);
    g_bHasSafeMotion[client] = true;
}

/*
 * The shared movement detour is evaluated during each client's movement command.
 * Keep that client context until OnPlayerRunCmdPost.
 */
public Action OnTakeDamage(int victim,
                           int &attacker,
                           int &inflictor,
                           float &damage,
                           int &damagetype)
{
    if (victim < 1 || victim > MaxClients
        || !IsClientInGame(victim)
        || (damagetype & DMG_FALL) == 0)
    {
        return Plugin_Continue;
    }

    // TAB alone controls fall immunity. Every read is fresh; all other damage is untouched.
    if (!IsAfterHoursPreferenceEnabled(victim, AFTERHOURS_NO_FALL_DAMAGE))
        return Plugin_Continue;

    damage = 0.0;
    return Plugin_Handled;
}

public Action OnPlayerRunCmd(int client,
                             int &buttons,
                             int &impulse,
                             float vel[3],
                             float angles[3],
                             int &weapon,
                             int &subtype,
                             int &cmdnum,
                             int &tickcount,
                             int &seed,
                             int mouse[2])
{
    g_iMovementClient = client;

    bool wantsJump = (buttons & IN_JUMP) != 0;
    bool jumpPressed = wantsJump && !g_bWasJumpHeld[client];
    g_bWasJumpHeld[client] = wantsJump;

    if (!IsValidWallClient(client))
        return Plugin_Continue;

    if (IsLedgeProtectionActive(client) && IsInLedgeState(client))
    {
        ScheduleLedgeRelease(client);
        return Plugin_Continue;
    }

    // Unlimited mid-air jumps: each fresh press while airborne resets vertical speed.
    // Half of any downward velocity is converted into horizontal speed in the
    // current travel direction, creating a momentum-based rubber-ball rebound.
    // The 290-unit upward impulse remains unchanged.
    if (jumpPressed
        && IsAfterHoursPreferenceEnabled(client, AFTERHOURS_UNLIMITED_JUMP)
        && (GetEntityFlags(client) & FL_ONGROUND) == 0
        && GetEntityMoveType(client) != MOVETYPE_LADDER
        && GetEntProp(client, Prop_Data, "m_nWaterLevel") < 2
        && !IsSurvivorIncapacitated(client))
    {
        float currentVelocity[3];
        GetEntPropVector(client, Prop_Data, "m_vecAbsVelocity", currentVelocity);

        // Convert 50% of downward velocity into horizontal acceleration.
        // Upward or neutral vertical velocity contributes no bonus.
        float horizontalBoost = 0.0;
        if (currentVelocity[2] < 0.0)
            horizontalBoost = -currentVelocity[2] * AIR_JUMP_FALL_SPEED_TRANSFER;

        float horizontalSpeed = SquareRoot(
            (currentVelocity[0] * currentVelocity[0])
            + (currentVelocity[1] * currentVelocity[1])
        );

        if (horizontalBoost > 0.0)
        {
            if (horizontalSpeed > 1.0)
            {
                // Preserve the current horizontal travel direction.
                currentVelocity[0] += (currentVelocity[0] / horizontalSpeed) * horizontalBoost;
                currentVelocity[1] += (currentVelocity[1] / horizontalSpeed) * horizontalBoost;
            }
            else
            {
                // If nearly stationary, use the player's view direction.
                float yaw = DegToRad(angles[1]);
                currentVelocity[0] += Cosine(yaw) * horizontalBoost;
                currentVelocity[1] += Sine(yaw) * horizontalBoost;
            }
        }

        currentVelocity[2] = AIR_JUMP_VELOCITY;
        TeleportEntity(client, NULL_VECTOR, NULL_VECTOR, currentVelocity);

        // The custom air jump supplies the impulse; do not let the engine process this press.
        buttons &= ~IN_JUMP;
        return Plugin_Changed;
    }

    return Plugin_Continue;
}

public void OnPlayerRunCmdPost(int client,
                               int buttons,
                               int impulse,
                               const float vel[3],
                               const float angles[3],
                               int weapon,
                               int subtype,
                               int cmdnum,
                               int tickcount,
                               int seed,
                               const int mouse[2])
{
    if (g_iMovementClient == client)
        g_iMovementClient = 0;
}

public void OnGameFrame()
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsLedgeProtectionActive(client))
            continue;

        if (IsInLedgeState(client))
        {
            ScheduleLedgeRelease(client);
            continue;
        }

        if (!IsSurvivorIncapacitated(client))
            RememberSafeMotion(client);
    }
}

public Action L4D_OnLedgeGrabbed(int client)
{
    if (!IsLedgeProtectionActive(client))
        return Plugin_Continue;

    RememberSafeMotion(client);
    return Plugin_Handled;
}

public void L4D_OnLedgeGrabbed_PostHandled(int client)
{
    if (!IsLedgeProtectionActive(client))
        return;

    AcceptEntityInput(client, "DisableLedgeHang");
    RequestFrame(Frame_RestoreWallAfterLedge, GetClientUserId(client));
    CreateTimer(LEDGE_REENABLE_DELAY, Timer_EnableLedgeHang,
                GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
}

public void L4D_OnLedgeGrabbed_Post(int client)
{
    if (!IsLedgeProtectionActive(client))
        return;

    ScheduleLedgeRelease(client);
}

public Action Event_WallLedgeGrab(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));

    if (client >= 1 && client <= MaxClients && IsLedgeProtectionActive(client))
        ScheduleLedgeRelease(client);

    return Plugin_Continue;
}

void ScheduleLedgeRelease(int client)
{
    if (client < 1 || client > MaxClients || g_bLedgeReleasePending[client])
        return;

    g_bLedgeReleasePending[client] = true;
    RequestFrame(Frame_ReleaseWallLedge, GetClientUserId(client));
}

public void Frame_ReleaseWallLedge(any userId)
{
    int client = GetClientOfUserId(userId);

    if (client < 1 || client > MaxClients)
        return;

    g_bLedgeReleasePending[client] = false;

    if (!IsLedgeProtectionActive(client) || !IsInLedgeState(client))
        return;

    AcceptEntityInput(client, "DisableLedgeHang");
    L4D_StopBeingRevived(client, false);
    L4D_ReviveSurvivor(client);
    ClearLedgeState(client);

    RequestFrame(Frame_RestoreWallAfterLedge, userId);
    CreateTimer(LEDGE_REENABLE_DELAY, Timer_EnableLedgeHang,
                userId, TIMER_FLAG_NO_MAPCHANGE);
}

void ClearLedgeState(int client)
{
    if (client < 1 || client > MaxClients || !IsClientInGame(client))
        return;

    if (HasEntProp(client, Prop_Send, "m_reviveOwner"))
    {
        int owner = GetEntPropEnt(client, Prop_Send, "m_reviveOwner");
        SetEntPropEnt(client, Prop_Send, "m_reviveOwner", -1);

        if (owner > 0 && owner <= MaxClients && IsClientInGame(owner))
        {
            if (HasEntProp(owner, Prop_Send, "m_reviveOwner"))
                SetEntPropEnt(owner, Prop_Send, "m_reviveOwner", -1);

            if (HasEntProp(owner, Prop_Send, "m_reviveTarget"))
                SetEntPropEnt(owner, Prop_Send, "m_reviveTarget", -1);
        }
    }

    if (HasEntProp(client, Prop_Send, "m_reviveTarget"))
    {
        int target = GetEntPropEnt(client, Prop_Send, "m_reviveTarget");
        SetEntPropEnt(client, Prop_Send, "m_reviveTarget", -1);

        if (target > 0 && target <= MaxClients && IsClientInGame(target))
        {
            if (HasEntProp(target, Prop_Send, "m_reviveOwner"))
                SetEntPropEnt(target, Prop_Send, "m_reviveOwner", -1);

            if (HasEntProp(target, Prop_Send, "m_reviveTarget"))
                SetEntPropEnt(target, Prop_Send, "m_reviveTarget", -1);
        }
    }

    if (HasEntProp(client, Prop_Send, "m_isIncapacitated"))
        SetEntProp(client, Prop_Send, "m_isIncapacitated", 0);

    if (HasEntProp(client, Prop_Send, "m_isHangingFromLedge"))
        SetEntProp(client, Prop_Send, "m_isHangingFromLedge", 0);

    if (HasEntProp(client, Prop_Send, "m_isFallingFromLedge"))
        SetEntProp(client, Prop_Send, "m_isFallingFromLedge", 0);
}

public void Frame_RestoreWallAfterLedge(any userId)
{
    int client = GetClientOfUserId(userId);

    if (!IsLedgeProtectionActive(client))
        return;

    float origin[3];
    float velocity[3];

    if (g_bHasSafeMotion[client])
    {
        for (int axis = 0; axis < 3; axis++)
        {
            origin[axis] = g_fSafeOrigin[client][axis];
            velocity[axis] = g_fSafeVelocity[client][axis];
        }

        origin[2] += 8.0;
    }
    else
    {
        GetClientAbsOrigin(client, origin);
        GetEntPropVector(client, Prop_Data, "m_vecAbsVelocity", velocity);
    }

    if (velocity[2] < LEDGE_RELEASE_UP_SPEED)
        velocity[2] = LEDGE_RELEASE_UP_SPEED;

    TeleportEntity(client, origin, NULL_VECTOR, velocity);
}

public Action Timer_EnableLedgeHang(Handle timer, any userId)
{
    int client = GetClientOfUserId(userId);

    if (client >= 1 && client <= MaxClients && IsClientInGame(client))
        AcceptEntityInput(client, "EnableLedgeHang");

    return Plugin_Stop;
}

void InitAirWallDetours()
{
    GameDataWrapper gd = new GameDataWrapper(GAMEDATA);

    delete gd.CreateDetourOrFail(
        "CTerrorPlayer::PlayerSolidMask",
        true,
        _,
        DTR_CTerrorPlayer_PlayerSolidMask_Post
    );

    delete gd.CreateDetourOrFail(
        "CTerrorGameMovement::PlayerSolidMask",
        true,
        _,
        DTR_CTerrorGameMovement_PlayerSolidMask_Post
    );

    delete gd;
}

int FindClientFromEntityAddress(int pThis)
{
    Address entityAddress = view_as<Address>(pThis);

    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client) && GetEntityAddress(client) == entityAddress)
            return client;
    }

    return 0;
}

MRESReturn DTR_CTerrorPlayer_PlayerSolidMask_Post(int pThis, DHookReturn hReturn)
{
    int client = FindClientFromEntityAddress(pThis);

    if (client == 0
        || !IsAfterHoursPreferenceEnabled(client, AFTERHOURS_NO_INVISIBLE_WALLS))
    {
        return MRES_Ignored;
    }

    hReturn.Value = MASK_SHOT_HULL;
    return MRES_Override;
}

MRESReturn DTR_CTerrorGameMovement_PlayerSolidMask_Post(int pThis, DHookReturn hReturn, DHookParam hParams)
{
    int client = g_iMovementClient;

    if (client < 1 || client > MaxClients
        || !IsAfterHoursPreferenceEnabled(client, AFTERHOURS_NO_INVISIBLE_WALLS))
    {
        return MRES_Ignored;
    }

    hReturn.Value = MASK_SHOT_HULL;
    return MRES_Override;
}

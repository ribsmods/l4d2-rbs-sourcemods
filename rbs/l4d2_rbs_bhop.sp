#pragma semicolon 1

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>
#include <l4d2_rbs_tab>

#define PLUGIN_VERSION "1.05"
#define AFTERHOURS_SUPER_BHOP "afterhours_super_bhop"

#if !defined DMG_FALL
#define DMG_FALL              (1 << 5)
#endif

/*
    l4d2_rbs_bhop

    Author: ribs
    Description: blank by request.

    No cvars.
    No auto-bhop.
    No hardcoded speed boost.
    No walking speed modification.

    CHANGELOG:
    1.05 - Replace center-screen BHOP notices with native localized hints.
           Use a separate SourceMod phrases file for all 12 TAB languages;
           keep every hint at 70 characters or fewer.
    1.04 - Require the RBS TAB Super BHOP After Hours preference before
           building or maintaining a jump chain. Revoke active effects and
           reset progress when the preference is OFF or unavailable.

    TAB preference behavior:

    - RBS TAB is authoritative; read afterhours_super_bhop directly without caching.
    - Missing native, failed read, or any value other than "1" means OFF.
    - TAB handles membership and the After Hours access window.
    - Only fresh jump presses while enabled count toward MIN_JUMPS.
    - Turning OFF or losing access ends the chain, releases any wall stick,
      restores saved maxspeed, and requires a new three-press sequence.

    Qualified bhop immunity:

    - Activates after three distinct jump presses with Super BHOP enabled in TAB.
    - Blocks fall damage, Spitter acid, and Molotov fire while the chain is active.
    - Sends localized activation and deactivation hints.
    - Any damage hit while qualified refreshes a three-second grounded grace period.

    Behavior:

    - Player must gain speed naturally by bhopping / air-strafing.
    - When the player presses jump, the plugin remembers their current speed.
    - The highest speed earned is stored while the player is chaining jumps.
    - While the player is AIRBORNE, the grace timer does NOT count down.
    - While the player is ON THE GROUND / WALKING, the plugin does not change velocity.
      It only keeps the remembered speed alive for BHOP_GRACE_TIME.
    - If the player is grounded and stops refreshing jump/airborne state for BHOP_GRACE_TIME,
      the memory resets.

    Ladder behavior:

    - Ladders no longer kill an active bhop chain.
    - While on a ladder, the grace timer is refreshed so the stored bhop speed survives.
    - The plugin does not restore or limit maxspeed while on ladders.
    - It still avoids teleport/preserve velocity while MOVETYPE_LADDER is active,
      so the ladder itself is free to do whatever ridiculous speed behavior it allows.

    Stagger behavior:

    - Once the survivor reaches MIN_JUMPS, every infected inside BHOP_STAGGER_RADIUS
      is staggered automatically for the full lifetime of the qualified chain.
    - The effect follows the player while airborne, on ladders, wall-sticking, and
      during the grounded BHOP_GRACE_TIME window.
    - It no longer requires another jump press or a minimum stored speed.
    - Captures by Smoker/Charger/Hunter/Jockey do not disable stagger during a bhop frenzy.
    - Dead or incapacitated survivors cannot stagger.
    - A per-entity cooldown prevents excessive repeated stagger calls.
    - Nearby common infected, witches, specials, and tanks are staggered.

    Common-hit behavior:

    - Common infected attacks do not apply their movement-speed penalty after
      the survivor has reached MIN_JUMPS.
    - The velocity modifier is cleared after the hit and airborne bhop velocity
      is restored on the following frame.

    Ledge behavior:

    - Bhop players who reached MIN_JUMPS are immune to ledge grabs for the full
      lifetime of the bhop chain, including the grounded BHOP_GRACE_TIME window.
    - Ledge protection has its own grace-aware eligibility check instead of relying
      on the generic effect check.
    - Left4DHooks pre/post forwards block the grab and restore bhop motion.
    - If an unusual ledge case bypasses the pre-hook, the player is automatically
      released, engine ledge flags are cleared, and safe bhop motion is restored.
    - A protected ledge contact never resets jump count, stored speed, or grace.

    Wall stick behavior:

    - Wall sticking never starts automatically from collision alone.
    - A survivor with an active bhop effect must hold jump while airborne and touching
      a mostly vertical wall for WALL_STICK_HOLD_TIME before attaching.
    - A quick jump tap does not attach. Releasing jump or losing wall contact cancels
      the pending wall stick.
    - Once attached, the wall stick lasts for WALL_STICK_DURATION.
    - During that window, forward/back climbs up/down and left/right moves across the wall.
    - The survivor must release jump and press it again to launch from the wall.
    - If the timer expires, the player is safely detached without losing the bhop chain,
      jump count, or stored speed.
    - Wall jumping is separate from normal bhop speed preservation.
    - The launch uses the player's stored speed as the full 3D velocity magnitude
      in the exact direction they are looking, including straight up or down.
    - For a short window after launch, continued wall contact automatically restores
      the stick state. This prevents an aim-into-wall jump from losing all velocity
      and freezing against the surface.
    - Wall traces ignore survivor/infected players, common infected, and witches, so
      zombie bodies can never be selected as an attachable wall.
    - Once a wall stick starts, the current bhop chain receives WALL_STICK_GRACE_TIME
      instead of the normal grounded grace time. This longer grace remains until that
      chain ends, including after a wall jump or automatic wall-stick timeout.

    Minimum chain behavior:

    - MIN_JUMPS controls when every bhop effect becomes active.
    - The first two distinct jump presses only build the chain; speed preservation,
      stagger, ledge immunity/release, wall sticking, and hazard protection begin at three.
    - If the grounded grace period expires, the chain resets and the survivor must
      make three distinct jump presses again.
*/

#define BHOP_GRACE_TIME        0.5
#define DAMAGE_GRACE_TIME      3.0
#define WALL_STICK_GRACE_TIME  3.0
#define SPEED_EPSILON         1.0
#define MIN_PRESERVE_SPEED    10.0
#define FALLBACK_NORMAL_SPEED  220.0
#define UNLIMITED_MAXSPEED    99999.0

#define BHOP_STAGGER_RADIUS    120.0
#define BHOP_STAGGER_COOLDOWN  0.75
#define BHOP_STAGGER_SCAN_TIME  0.10

#define MIN_JUMPS               3

#define LEDGE_REENABLE_DELAY       1.0
#define LEDGE_RELEASE_UP_SPEED     180.0

#define WALL_STICK_MIN_SPEED     300.0
#define WALL_STICK_HOLD_TIME       0.20
#define WALL_STICK_DURATION         3.0
#define WALL_CONTACT_DISTANCE      6.0
#define WALL_TRACE_DISTANCE       48.0
#define WALL_STICK_OFFSET        2.0
#define WALL_RELEASE_OFFSET      10.0
#define WALL_REATTACH_DELAY      0.35
#define WALL_RESTICK_CHECK_WINDOW 0.30
#define WALL_CLIMB_SPEED         220.0
#define WALL_INPUT_MAX           450.0
#define WALL_NORMAL_MAX_Z        0.35

#define MAX_ENTITY_INDEX       2048

new bool:g_bActive[MAXPLAYERS + 1];
new bool:g_bSavedMaxspeed[MAXPLAYERS + 1];
new bool:g_bWasJumpHeld[MAXPLAYERS + 1];
new bool:g_bLedgeReleasePending[MAXPLAYERS + 1];
new bool:g_bHasSafeMotion[MAXPLAYERS + 1];
new bool:g_bWallStuck[MAXPLAYERS + 1];
new bool:g_bWallDirectedFlight[MAXPLAYERS + 1];
new bool:g_bWallRestickPending[MAXPLAYERS + 1];
new bool:g_bWallStickHoldPending[MAXPLAYERS + 1];
new bool:g_bCommonHitRestorePending[MAXPLAYERS + 1];
new bool:g_bBhopNoticeActive[MAXPLAYERS + 1];

new g_iChainJumps[MAXPLAYERS + 1];

new bool:g_bCheckedProps;
new bool:g_bHasMaxspeedSend;
new bool:g_bHasMaxspeedData;


new Float:g_fLastChainRefresh[MAXPLAYERS + 1];
new Float:g_fChainGraceTime[MAXPLAYERS + 1];
new Float:g_fBestSpeed[MAXPLAYERS + 1];
new Float:g_fSavedMaxspeed[MAXPLAYERS + 1];
new Float:g_fSafeOrigin[MAXPLAYERS + 1][3];
new Float:g_fSafeVelocity[MAXPLAYERS + 1][3];
new Float:g_fWallNormal[MAXPLAYERS + 1][3];
new Float:g_fWallStickPos[MAXPLAYERS + 1][3];
new Float:g_fWallSpeed[MAXPLAYERS + 1];
new Float:g_fWallReattachTime[MAXPLAYERS + 1];
new Float:g_fWallStickEndTime[MAXPLAYERS + 1];
new Float:g_fWallRestickUntil[MAXPLAYERS + 1];
new Float:g_fWallStickHoldStart[MAXPLAYERS + 1];
new Float:g_fCommonHitVelocity[MAXPLAYERS + 1][3];
new Float:g_fNextStaggerScan[MAXPLAYERS + 1];

new Float:g_fNextStagger[MAX_ENTITY_INDEX + 1];

public Plugin:myinfo =
{
    name = "l4d2_rbs_bhop",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    MarkNativeAsOptional("RBS_TAB_GetPreference");
    return APLRes_Success;
}

public OnPluginStart()
{
    LoadTranslations("l4d2_rbs_bhop.phrases");

    HookEvent("player_spawn", Event_ResetPlayer, EventHookMode_Post);
    HookEvent("player_death", Event_ResetPlayer, EventHookMode_Post);
    HookEvent("player_team", Event_ResetPlayer, EventHookMode_Post);
    HookEvent("player_ledge_grab", Event_BhopLedgeGrab, EventHookMode_Post);

    for (new client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client))
        {
            SDKHook(client, SDKHook_OnTakeDamage, OnTakeDamage);
        }
    }

    DisableValveJumpLimit();
}

public OnMapStart()
{
    DisableValveJumpLimit();

    for (new i = 0; i <= MAX_ENTITY_INDEX; i++)
    {
        g_fNextStagger[i] = 0.0;
    }
}

DisableValveJumpLimit()
{
    new Handle:hLimitJumpSpeed = FindConVar("player_limit_jump_speed");

    if (hLimitJumpSpeed != INVALID_HANDLE)
    {
        SetConVarInt(hLimitJumpSpeed, 0, true, false);
    }
}

public OnClientPutInServer(client)
{

    SDKHook(client, SDKHook_OnTakeDamage, OnTakeDamage);
    ResetPlayer(client);
}

public OnClientDisconnect(client)
{
    ResetPlayer(client);
}

public Action:Event_ResetPlayer(Handle:event, const String:name[], bool:dontBroadcast)
{
    new client = GetClientOfUserId(GetEventInt(event, "userid"));
    ResetPlayer(client);

    return Plugin_Continue;
}

ResetPlayer(client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    if (g_bBhopNoticeActive[client])
    {
        NotifyBhopDeactivated(client);
    }

    EndWallStick(client, false);
    RestoreOriginalMaxspeed(client);

    g_bActive[client] = false;
    g_bSavedMaxspeed[client] = false;
    g_bWasJumpHeld[client] = false;
    g_bLedgeReleasePending[client] = false;
    g_bHasSafeMotion[client] = false;
    g_bWallStuck[client] = false;
    g_bWallDirectedFlight[client] = false;
    g_bWallRestickPending[client] = false;
    g_bWallStickHoldPending[client] = false;
    g_bCommonHitRestorePending[client] = false;
    g_bBhopNoticeActive[client] = false;
    g_iChainJumps[client] = 0;
    g_fLastChainRefresh[client] = 0.0;
    g_fChainGraceTime[client] = BHOP_GRACE_TIME;
    g_fBestSpeed[client] = 0.0;
    g_fNextStaggerScan[client] = 0.0;
    g_fSavedMaxspeed[client] = 0.0;
    g_fWallSpeed[client] = 0.0;
    g_fWallReattachTime[client] = 0.0;
    g_fWallStickEndTime[client] = 0.0;
    g_fWallRestickUntil[client] = 0.0;
    g_fWallStickHoldStart[client] = 0.0;

    for (new axis = 0; axis < 3; axis++)
    {
        g_fSafeOrigin[client][axis] = 0.0;
        g_fSafeVelocity[client][axis] = 0.0;
        g_fWallNormal[client][axis] = 0.0;
        g_fWallStickPos[client][axis] = 0.0;
        g_fCommonHitVelocity[client][axis] = 0.0;
    }

    if (client <= MAX_ENTITY_INDEX)
    {
        g_fNextStagger[client] = 0.0;
    }
}

bool:IsValidBhopClient(client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && IsPlayerAlive(client)
        && GetClientTeam(client) == 2;
}

/*
    Match the RBS WALL preference contract. Read TAB live; membership and
    the After Hours time window are enforced by the native itself.
*/
bool:IsSuperBhopEnabled(client)
{
    if (client < 1 || client > MaxClients || !IsClientInGame(client))
    {
        return false;
    }

    if (GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference") != FeatureStatus_Available)
    {
        return false;
    }

    decl String:value[8];
    if (!RBS_TAB_GetPreference(client, AFTERHOURS_SUPER_BHOP, value, sizeof(value)))
    {
        return false;
    }

    return StrEqual(value, "1");
}

bool:IsInLedgeState(client)
{
    if (client < 1 || client > MaxClients || !IsClientInGame(client))
    {
        return false;
    }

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

bool:IsSurvivorIncapacitated(client)
{
    if (client < 1 || client > MaxClients || !IsClientInGame(client))
    {
        return true;
    }

    if (IsInLedgeState(client))
    {
        return false;
    }

    return HasEntProp(client, Prop_Send, "m_isIncapacitated")
        && GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0;
}

bool:IsPlayerOnLadder(client)
{
    return GetEntityMoveType(client) == MOVETYPE_LADDER;
}

bool:IsBlockedMove(client)
{
    return GetEntProp(client, Prop_Data, "m_nWaterLevel") >= 2;
}

bool:IsBhopEffectActive(client)
{
    return IsValidBhopClient(client)
        && g_bActive[client]
        && g_iChainJumps[client] >= MIN_JUMPS
        && IsSuperBhopEnabled(client);
}

Float:GetChainGraceTime(client)
{
    if (client < 1 || client > MaxClients || g_fChainGraceTime[client] <= 0.0)
    {
        return BHOP_GRACE_TIME;
    }

    return g_fChainGraceTime[client];
}

bool:IsLedgeProtectionActive(client)
{
    if (!IsValidBhopClient(client)
        || !g_bActive[client]
        || g_iChainJumps[client] < MIN_JUMPS
        || !IsSuperBhopEnabled(client))
    {
        return false;
    }

    /*
        Airborne, ladder, wall-stick, and ledge time do not consume grace.
        On the ground, protection remains active until the current chain's grace
        duration expires (normal grace, or the longer wall-stick grace).
        This check is deliberately independent from IsBhopEffectActive so ledge
        handling cannot be lost between the engine hook and the next game frame.
    */
    if (IsInLedgeState(client)
        || g_bWallStuck[client]
        || IsPlayerOnLadder(client)
        || (GetEntityFlags(client) & FL_ONGROUND) == 0)
    {
        return true;
    }

    return GetGameTime() - g_fLastChainRefresh[client] <= GetChainGraceTime(client);
}

public Action:L4D_OnLedgeGrabbed(client)
{
    if (!IsLedgeProtectionActive(client))
    {
        return Plugin_Continue;
    }

    /*
        Primary ledge immunity: prevent the ledge state before the engine applies it.
        The post-handled forward restores motion and briefly disables re-grabbing.
    */
    g_fLastChainRefresh[client] = GetGameTime();
    TrackBestSpeed(client);
    return Plugin_Handled;
}

public void L4D_OnLedgeGrabbed_PostHandled(int client)
{
    if (!IsLedgeProtectionActive(client))
    {
        return;
    }

    g_fLastChainRefresh[client] = GetGameTime();
    EndWallStick(client, false);
    AcceptEntityInput(client, "DisableLedgeHang");

    RequestFrame(Frame_RestoreBhopAfterLedge, GetClientUserId(client));
    CreateTimer(LEDGE_REENABLE_DELAY, Timer_EnableLedgeHang, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
}

public void L4D_OnLedgeGrabbed_Post(int client)
{
    if (!IsLedgeProtectionActive(client))
    {
        return;
    }

    g_fLastChainRefresh[client] = GetGameTime();
    ScheduleLedgeRelease(client);
}

public Action:Event_BhopLedgeGrab(Handle:event, const String:name[], bool:dontBroadcast)
{
    new client = GetClientOfUserId(GetEventInt(event, "userid"));

    if (client > 0 && client <= MaxClients && IsLedgeProtectionActive(client))
    {
        g_fLastChainRefresh[client] = GetGameTime();
        ScheduleLedgeRelease(client);
    }

    return Plugin_Continue;
}

ScheduleLedgeRelease(client)
{
    if (client < 1 || client > MaxClients || g_bLedgeReleasePending[client])
    {
        return;
    }

    g_bLedgeReleasePending[client] = true;
    RequestFrame(Frame_ReleaseBhopLedge, GetClientUserId(client));
}

public void Frame_ReleaseBhopLedge(any userId)
{
    new client = GetClientOfUserId(userId);

    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_bLedgeReleasePending[client] = false;

    if (!IsLedgeProtectionActive(client) || !IsInLedgeState(client))
    {
        return;
    }

    g_fLastChainRefresh[client] = GetGameTime();
    EndWallStick(client, false);

    /*
        Left4DHooks handles the engine-side revive cleanup. The explicit property
        clears mirror the supplied Ledge Release plugin and cover unusual cases
        where the engine has already committed part of the ledge state.
    */
    AcceptEntityInput(client, "DisableLedgeHang");
    L4D_StopBeingRevived(client, false);
    L4D_ReviveSurvivor(client);
    ClearBhopLedgeState(client);

    RequestFrame(Frame_RestoreBhopAfterLedge, userId);
    CreateTimer(LEDGE_REENABLE_DELAY, Timer_EnableLedgeHang, userId, TIMER_FLAG_NO_MAPCHANGE);
}

ClearBhopLedgeState(client)
{
    if (client < 1 || client > MaxClients || !IsClientInGame(client))
    {
        return;
    }

    if (HasEntProp(client, Prop_Send, "m_reviveOwner"))
    {
        new owner = GetEntPropEnt(client, Prop_Send, "m_reviveOwner");
        SetEntPropEnt(client, Prop_Send, "m_reviveOwner", -1);

        if (owner > 0 && owner <= MaxClients && IsClientInGame(owner))
        {
            if (HasEntProp(owner, Prop_Send, "m_reviveOwner"))
            {
                SetEntPropEnt(owner, Prop_Send, "m_reviveOwner", -1);
            }

            if (HasEntProp(owner, Prop_Send, "m_reviveTarget"))
            {
                SetEntPropEnt(owner, Prop_Send, "m_reviveTarget", -1);
            }
        }
    }

    if (HasEntProp(client, Prop_Send, "m_reviveTarget"))
    {
        new target = GetEntPropEnt(client, Prop_Send, "m_reviveTarget");
        SetEntPropEnt(client, Prop_Send, "m_reviveTarget", -1);

        if (target > 0 && target <= MaxClients && IsClientInGame(target))
        {
            if (HasEntProp(target, Prop_Send, "m_reviveOwner"))
            {
                SetEntPropEnt(target, Prop_Send, "m_reviveOwner", -1);
            }

            if (HasEntProp(target, Prop_Send, "m_reviveTarget"))
            {
                SetEntPropEnt(target, Prop_Send, "m_reviveTarget", -1);
            }
        }
    }

    if (HasEntProp(client, Prop_Send, "m_isIncapacitated"))
    {
        SetEntProp(client, Prop_Send, "m_isIncapacitated", 0);
    }

    if (HasEntProp(client, Prop_Send, "m_isHangingFromLedge"))
    {
        SetEntProp(client, Prop_Send, "m_isHangingFromLedge", 0);
    }

    if (HasEntProp(client, Prop_Send, "m_isFallingFromLedge"))
    {
        SetEntProp(client, Prop_Send, "m_isFallingFromLedge", 0);
    }
}

public void Frame_RestoreBhopAfterLedge(any userId)
{
    new client = GetClientOfUserId(userId);

    if (!IsLedgeProtectionActive(client))
    {
        return;
    }

    new Float:origin[3];
    new Float:velocity[3];

    if (g_bHasSafeMotion[client])
    {
        for (new axis = 0; axis < 3; axis++)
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

    new Float:horizontalSpeed = GetHorizontalSpeed(velocity);

    if (horizontalSpeed + SPEED_EPSILON < g_fBestSpeed[client])
    {
        new Float:dir[3];

        if (horizontalSpeed > 1.0)
        {
            dir[0] = velocity[0] / horizontalSpeed;
            dir[1] = velocity[1] / horizontalSpeed;
            dir[2] = 0.0;
        }
        else
        {
            GetAimForward2D(client, dir);
        }

        velocity[0] = dir[0] * g_fBestSpeed[client];
        velocity[1] = dir[1] * g_fBestSpeed[client];
    }

    if (velocity[2] < LEDGE_RELEASE_UP_SPEED)
    {
        velocity[2] = LEDGE_RELEASE_UP_SPEED;
    }

    SaveOriginalMaxspeed(client);
    SetPlayerMaxspeed(client, UNLIMITED_MAXSPEED);
    TeleportEntity(client, origin, NULL_VECTOR, velocity);

    g_fLastChainRefresh[client] = GetGameTime();
}

public Action:Timer_EnableLedgeHang(Handle:timer, any:userId)
{
    new client = GetClientOfUserId(userId);

    if (client > 0 && client <= MaxClients && IsClientInGame(client))
    {
        AcceptEntityInput(client, "EnableLedgeHang");
    }

    return Plugin_Stop;
}

bool:IsBhopFallProtected(client)
{
    return IsValidBhopClient(client)
        && IsBhopEffectActive(client);
}

bool:IsCommonInfectedEntity(entity)
{
    if (entity <= MaxClients || !IsValidEdict(entity))
    {
        return false;
    }

    decl String:classname[64];
    classname[0] = '\0';
    GetEdictClassname(entity, classname, sizeof(classname));

    return strcmp(classname, "infected") == 0;
}

bool:IsSpitterAcidDamage(inflictor)
{
    if (inflictor <= MaxClients || !IsValidEdict(inflictor))
    {
        return false;
    }

    decl String:classname[64];
    classname[0] = '\0';
    GetEdictClassname(inflictor, classname, sizeof(classname));

    return strcmp(classname, "insect_swarm") == 0
        || strcmp(classname, "spitter_projectile") == 0;
}

bool:IsMolotovDamage(inflictor, damagetype)
{
    if ((damagetype & DMG_BURN) == 0
        || inflictor <= MaxClients
        || !IsValidEdict(inflictor))
    {
        return false;
    }

    decl String:classname[64];
    classname[0] = '\0';
    GetEdictClassname(inflictor, classname, sizeof(classname));

    return strcmp(classname, "inferno") == 0
        || strcmp(classname, "entityflame") == 0;
}

bool:CanReceiveBhopNotice(client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client)
        && GetClientTeam(client) == 2;
}

NotifyBhopActivated(client)
{
    if (client < 1 || client > MaxClients || g_bBhopNoticeActive[client])
    {
        return;
    }

    g_bBhopNoticeActive[client] = true;

    if (!CanReceiveBhopNotice(client))
    {
        return;
    }

    PrintHintText(client, "%T", "BHOP_HintActivated", client);
}

NotifyBhopDeactivated(client)
{
    if (client < 1 || client > MaxClients || !g_bBhopNoticeActive[client])
    {
        return;
    }

    g_bBhopNoticeActive[client] = false;

    if (!CanReceiveBhopNotice(client))
    {
        return;
    }

    PrintHintText(client, "%T", "BHOP_HintDeactivated", client);
}

UpdateBhopNotice(client)
{
    if (IsBhopEffectActive(client))
    {
        NotifyBhopActivated(client);
    }
    else
    {
        NotifyBhopDeactivated(client);
    }
}

ClearCommonHitVelocityModifier(client)
{
    if (client < 1 || client > MaxClients || !IsClientInGame(client))
    {
        return;
    }

    if (HasEntProp(client, Prop_Send, "m_flVelocityModifier"))
    {
        SetEntPropFloat(client, Prop_Send, "m_flVelocityModifier", 1.0);
    }

    if (HasEntProp(client, Prop_Data, "m_flVelocityModifier"))
    {
        SetEntPropFloat(client, Prop_Data, "m_flVelocityModifier", 1.0);
    }
}

QueueCommonHitSpeedRestore(client)
{
    if (!IsValidBhopClient(client) || !IsBhopEffectActive(client))
    {
        return;
    }

    new Float:velocity[3];
    GetEntPropVector(client, Prop_Data, "m_vecAbsVelocity", velocity);

    if (!g_bCommonHitRestorePending[client]
        || GetHorizontalSpeed(velocity) > GetHorizontalSpeed(g_fCommonHitVelocity[client]))
    {
        for (new axis = 0; axis < 3; axis++)
        {
            g_fCommonHitVelocity[client][axis] = velocity[axis];
        }
    }

    ClearCommonHitVelocityModifier(client);

    if (!g_bCommonHitRestorePending[client])
    {
        g_bCommonHitRestorePending[client] = true;
        RequestFrame(Frame_RestoreAfterCommonHit, GetClientUserId(client));
    }
}

public void Frame_RestoreAfterCommonHit(any userId)
{
    new client = GetClientOfUserId(userId);

    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_bCommonHitRestorePending[client] = false;

    if (!IsValidBhopClient(client) || !IsBhopEffectActive(client))
    {
        return;
    }

    ClearCommonHitVelocityModifier(client);

    if (g_bWallStuck[client]
        || IsInLedgeState(client)
        || IsPlayerOnLadder(client)
        || (GetEntityFlags(client) & FL_ONGROUND) != 0)
    {
        return;
    }

    new Float:velocity[3];

    for (new axis = 0; axis < 3; axis++)
    {
        velocity[axis] = g_fCommonHitVelocity[client][axis];
    }

    /*
        Preserve the exact full 3D vector for directed wall flight. Normal bhop
        recovery keeps its usual horizontal behavior while restoring at least
        the best speed earned before the common hit.
    */
    if (!g_bWallDirectedFlight[client])
    {
        new Float:horizontalSpeed = GetHorizontalSpeed(velocity);
        new Float:targetSpeed = horizontalSpeed;

        if (g_fBestSpeed[client] > targetSpeed)
        {
            targetSpeed = g_fBestSpeed[client];
        }

        if (targetSpeed > 0.0)
        {
            new Float:dir[3];

            if (horizontalSpeed > 1.0)
            {
                dir[0] = velocity[0] / horizontalSpeed;
                dir[1] = velocity[1] / horizontalSpeed;
                dir[2] = 0.0;
            }
            else
            {
                GetAimForward2D(client, dir);
            }

            velocity[0] = dir[0] * targetSpeed;
            velocity[1] = dir[1] * targetSpeed;
        }
    }

    SaveOriginalMaxspeed(client);
    SetPlayerMaxspeed(client, UNLIMITED_MAXSPEED);
    TeleportEntity(client, NULL_VECTOR, NULL_VECTOR, velocity);
    g_fLastChainRefresh[client] = GetGameTime();
}

public Action:OnTakeDamage(victim, &attacker, &inflictor, &Float:damage, &damagetype)
{
    if (victim < 1 || victim > MaxClients)
    {
        return Plugin_Continue;
    }

    /*
        Common infected normally apply a temporary survivor speed modifier when
        their attack connects. Qualified bhoppers keep their pre-hit movement.
    */
    if (IsCommonInfectedEntity(attacker) || IsCommonInfectedEntity(inflictor))
    {
        QueueCommonHitSpeedRestore(victim);
    }

    if (!IsBhopFallProtected(victim))
    {
        return Plugin_Continue;
    }

    /*
        Any hit received during a qualified chain refreshes the chain and grants
        three seconds of grounded grace. Like the longer wall-stick grace, this
        duration remains attached to the current chain until that chain resets.
    */
    if (damage > 0.0)
    {
        g_fLastChainRefresh[victim] = GetGameTime();

        if (g_fChainGraceTime[victim] < DAMAGE_GRACE_TIME)
        {
            g_fChainGraceTime[victim] = DAMAGE_GRACE_TIME;
        }
    }

    /*
        Once the qualified bhop state is active, block fall damage,
        Spitter acid, and Molotov fire. All other damage remains normal.
    */
    if ((damagetype & DMG_FALL) != 0
        || IsSpitterAcidDamage(inflictor)
        || IsMolotovDamage(inflictor, damagetype))
    {
        damage = 0.0;
        return Plugin_Handled;
    }

    return Plugin_Continue;
}

Float:GetHorizontalSpeed(const Float:velocity[3])
{
    return SquareRoot((velocity[0] * velocity[0]) + (velocity[1] * velocity[1]));
}

bool:IsInsideRadius(const Float:originA[3], const Float:originB[3], Float:radius)
{
    new Float:dx = originA[0] - originB[0];
    new Float:dy = originA[1] - originB[1];
    new Float:dz = originA[2] - originB[2];

    return ((dx * dx) + (dy * dy) + (dz * dz)) <= (radius * radius);
}

GetPinnedAttacker(client)
{
    static const String:pinProps[][] =
    {
        "m_tongueOwner",
        "m_pounceAttacker",
        "m_jockeyAttacker",
        "m_pummelAttacker",
        "m_carryAttacker"
    };

    for (new i = 0; i < sizeof(pinProps); i++)
    {
        if (!HasEntProp(client, Prop_Send, pinProps[i]))
        {
            continue;
        }

        new attacker = GetEntPropEnt(client, Prop_Send, pinProps[i]);

        if (attacker > 0
            && attacker <= MaxClients
            && IsClientInGame(attacker)
            && IsPlayerAlive(attacker)
            && GetClientTeam(attacker) == 3)
        {
            return attacker;
        }
    }

    return 0;
}

CheckProps(client)
{
    if (g_bCheckedProps)
    {
        return;
    }

    decl String:netclass[128];
    netclass[0] = '\0';

    GetEntityNetClass(client, netclass, sizeof(netclass));

    g_bHasMaxspeedSend = FindSendPropInfo(netclass, "m_flMaxspeed") != -1;
    g_bHasMaxspeedData = FindDataMapInfo(client, "m_flMaxspeed") != -1;

    g_bCheckedProps = true;
}

Float:GetPlayerMaxspeed(client)
{
    CheckProps(client);

    if (g_bHasMaxspeedSend)
    {
        return GetEntPropFloat(client, Prop_Send, "m_flMaxspeed");
    }

    if (g_bHasMaxspeedData)
    {
        return GetEntPropFloat(client, Prop_Data, "m_flMaxspeed");
    }

    return FALLBACK_NORMAL_SPEED;
}

SetPlayerMaxspeed(client, Float:value)
{
    CheckProps(client);

    if (g_bHasMaxspeedSend)
    {
        SetEntPropFloat(client, Prop_Send, "m_flMaxspeed", value);
    }

    if (g_bHasMaxspeedData)
    {
        SetEntPropFloat(client, Prop_Data, "m_flMaxspeed", value);
    }
}

SaveOriginalMaxspeed(client)
{
    if (g_bSavedMaxspeed[client])
    {
        return;
    }

    g_fSavedMaxspeed[client] = GetPlayerMaxspeed(client);

    if (g_fSavedMaxspeed[client] <= 1.0)
    {
        g_fSavedMaxspeed[client] = FALLBACK_NORMAL_SPEED;
    }

    g_bSavedMaxspeed[client] = true;
}

RestoreOriginalMaxspeed(client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    if (!g_bSavedMaxspeed[client])
    {
        return;
    }

    if (IsClientInGame(client))
    {
        SetPlayerMaxspeed(client, g_fSavedMaxspeed[client]);
    }

    g_bSavedMaxspeed[client] = false;
    g_fSavedMaxspeed[client] = 0.0;
}

GetAimForward2D(client, Float:dir[3])
{
    new Float:angles[3];
    GetClientEyeAngles(client, angles);

    new Float:yaw = DegToRad(angles[1]);

    dir[0] = Cosine(yaw);
    dir[1] = Sine(yaw);
    dir[2] = 0.0;
}

GetWallLaunchDirection(client, Float:dir[3])
{
    new Float:angles[3];
    GetClientEyeAngles(client, angles);
    GetAngleVectors(angles, dir, NULL_VECTOR, NULL_VECTOR);

    if (NormalizeVector(dir, dir) <= 0.0)
    {
        dir[0] = 1.0;
        dir[1] = 0.0;
        dir[2] = 0.0;
    }
}

TrackBestSpeed(client)
{
    new Float:velocity[3];
    GetEntPropVector(client, Prop_Data, "m_vecAbsVelocity", velocity);

    new Float:currentSpeed = GetHorizontalSpeed(velocity);

    if (currentSpeed > g_fBestSpeed[client] + SPEED_EPSILON)
    {
        g_fBestSpeed[client] = currentSpeed;
    }
}


RememberSafeMotion(client)
{
    if (!IsValidBhopClient(client) || IsInLedgeState(client) || g_bWallStuck[client])
    {
        return;
    }

    GetClientAbsOrigin(client, g_fSafeOrigin[client]);
    GetEntPropVector(client, Prop_Data, "m_vecAbsVelocity", g_fSafeVelocity[client]);
    g_bHasSafeMotion[client] = true;
}

public bool:TraceFilter_BhopWall(entity, contentsMask, any:client)
{
    if (entity == client)
    {
        return false;
    }

    /*
        World geometry is entity 0 and remains attachable. Ignore every player,
        including infected players, so a survivor can never stick to a client.
    */
    if (entity > 0 && entity <= MaxClients)
    {
        return false;
    }

    /*
        Common infected and witches are non-player entities. Without this class
        check their collision hulls can be mistaken for a vertical wall.
    */
    if (entity > MaxClients && IsValidEntity(entity))
    {
        new String:classname[64];
        GetEntityClassname(entity, classname, sizeof(classname));

        if (StrEqual(classname, "infected", false)
            || StrEqual(classname, "witch", false))
        {
            return false;
        }
    }

    return true;
}


bool:TraceWallContact(client, const Float:direction[3], Float:normal[3], Float:stickPos[3])
{
    new Float:start[3];
    new Float:endPos[3];
    new Float:mins[3];
    new Float:maxs[3];

    GetClientAbsOrigin(client, start);
    GetClientMins(client, mins);
    GetClientMaxs(client, maxs);

    endPos[0] = start[0] + (direction[0] * WALL_CONTACT_DISTANCE);
    endPos[1] = start[1] + (direction[1] * WALL_CONTACT_DISTANCE);
    endPos[2] = start[2];

    new Handle:trace = TR_TraceHullFilterEx(
        start,
        endPos,
        mins,
        maxs,
        MASK_PLAYERSOLID,
        TraceFilter_BhopWall,
        client
    );

    if (trace == INVALID_HANDLE)
    {
        return false;
    }

    if (!TR_DidHit(trace) || TR_StartSolid(trace) || TR_AllSolid(trace))
    {
        CloseHandle(trace);
        return false;
    }

    TR_GetPlaneNormal(trace, normal);
    TR_GetEndPosition(stickPos, trace);
    CloseHandle(trace);

    if (FloatAbs(normal[2]) > WALL_NORMAL_MAX_Z)
    {
        return false;
    }

    normal[2] = 0.0;

    return NormalizeVector(normal, normal) > 0.0;
}

bool:FindTouchingWall(client, Float:normal[3], Float:stickPos[3])
{
    new Float:velocity[3];
    GetEntPropVector(client, Prop_Data, "m_vecAbsVelocity", velocity);

    new Float:direction[3];
    direction[0] = velocity[0];
    direction[1] = velocity[1];
    direction[2] = 0.0;

    /*
        Prefer the direction of travel because that is normally the wall the
        survivor just reached. If collision already erased horizontal speed,
        scan around the hull so jump-to-stick still works while touching any side.
    */
    if (NormalizeVector(direction, direction) > 0.0
        && TraceWallContact(client, direction, normal, stickPos))
    {
        return true;
    }

    static const Float:wallDirections[8][3] =
    {
        { 1.0,  0.0, 0.0},
        {-1.0,  0.0, 0.0},
        { 0.0,  1.0, 0.0},
        { 0.0, -1.0, 0.0},
        { 0.707106,  0.707106, 0.0},
        { 0.707106, -0.707106, 0.0},
        {-0.707106,  0.707106, 0.0},
        {-0.707106, -0.707106, 0.0}
    };

    for (new i = 0; i < sizeof(wallDirections); i++)
    {
        direction[0] = wallDirections[i][0];
        direction[1] = wallDirections[i][1];
        direction[2] = 0.0;

        if (TraceWallContact(client, direction, normal, stickPos))
        {
            return true;
        }
    }

    return false;
}

CancelWallStickHold(client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_bWallStickHoldPending[client] = false;
    g_fWallStickHoldStart[client] = 0.0;
}

StartWallStick(client, const Float:normal[3], const Float:stickPos[3], Float:speed)
{
    CancelWallStickHold(client);
    for (new axis = 0; axis < 3; axis++)
    {
        g_fWallNormal[client][axis] = normal[axis];
        g_fWallStickPos[client][axis] = stickPos[axis] + (normal[axis] * WALL_STICK_OFFSET);
    }

    g_bWallStuck[client] = true;
    g_bWallDirectedFlight[client] = false;
    g_bWallRestickPending[client] = false;
    g_fWallRestickUntil[client] = 0.0;
    g_fWallSpeed[client] = speed;
    g_fWallStickEndTime[client] = GetGameTime() + WALL_STICK_DURATION;
    g_fLastChainRefresh[client] = GetGameTime();
    g_fChainGraceTime[client] = WALL_STICK_GRACE_TIME;

    SaveOriginalMaxspeed(client);
    SetPlayerMaxspeed(client, UNLIMITED_MAXSPEED);
    SetEntityMoveType(client, MOVETYPE_NONE);

    new Float:zeroVelocity[3];
    zeroVelocity[0] = 0.0;
    zeroVelocity[1] = 0.0;
    zeroVelocity[2] = 0.0;

    TeleportEntity(client, g_fWallStickPos[client], NULL_VECTOR, zeroVelocity);
}

bool:TryStartWallStickWhileHeld(client)
{
    if (g_bWallStuck[client]
        || GetGameTime() < g_fWallReattachTime[client]
        || !IsBhopEffectActive(client)
        || IsInLedgeState(client)
        || IsPlayerOnLadder(client)
        || (GetEntityFlags(client) & FL_ONGROUND) != 0)
    {
        CancelWallStickHold(client);
        return false;
    }

    new Float:normal[3];
    new Float:stickPos[3];

    if (!FindTouchingWall(client, normal, stickPos))
    {
        CancelWallStickHold(client);
        return false;
    }

    new Float:now = GetGameTime();

    if (!g_bWallStickHoldPending[client])
    {
        g_bWallStickHoldPending[client] = true;
        g_fWallStickHoldStart[client] = now;
        return false;
    }

    if (now - g_fWallStickHoldStart[client] < WALL_STICK_HOLD_TIME)
    {
        return false;
    }

    TrackBestSpeed(client);

    new Float:velocity[3];
    GetEntPropVector(client, Prop_Data, "m_vecAbsVelocity", velocity);

    new Float:speed = GetHorizontalSpeed(velocity);

    if (g_fBestSpeed[client] > speed)
    {
        speed = g_fBestSpeed[client];
    }

    if (speed < WALL_STICK_MIN_SPEED)
    {
        CancelWallStickHold(client);
        return false;
    }

    StartWallStick(client, normal, stickPos, speed);
    return true;
}

ScheduleWallRestickCheck(client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_bWallRestickPending[client] = true;
    g_fWallRestickUntil[client] = GetGameTime() + WALL_RESTICK_CHECK_WINDOW;
    RequestFrame(Frame_CheckWallRestick, GetClientUserId(client));
}

public void Frame_CheckWallRestick(any userId)
{
    new client = GetClientOfUserId(userId);

    if (client < 1 || client > MaxClients || !g_bWallRestickPending[client])
    {
        return;
    }

    if (!IsValidBhopClient(client)
        || !IsBhopEffectActive(client)
        || g_bWallStuck[client]
        || IsInLedgeState(client)
        || IsPlayerOnLadder(client)
        || (GetEntityFlags(client) & FL_ONGROUND) != 0)
    {
        g_bWallRestickPending[client] = false;
        g_fWallRestickUntil[client] = 0.0;
        return;
    }

    new Float:normal[3];
    new Float:stickPos[3];

    if (FindTouchingWall(client, normal, stickPos))
    {
        new Float:speed = g_fBestSpeed[client];

        if (speed < WALL_STICK_MIN_SPEED)
        {
            speed = WALL_STICK_MIN_SPEED;
        }

        /*
            This is an intentional exception to WALL_REATTACH_DELAY. A directed
            jump aimed into the wall can have its velocity erased immediately by
            collision. Reattach while contact remains so the player can release
            jump and choose another launch direction instead of freezing.
        */
        StartWallStick(client, normal, stickPos, speed);
        return;
    }

    if (GetGameTime() < g_fWallRestickUntil[client])
    {
        RequestFrame(Frame_CheckWallRestick, userId);
        return;
    }

    g_bWallRestickPending[client] = false;
    g_fWallRestickUntil[client] = 0.0;
}

MaintainWallStick(client)
{
    if (!g_bWallStuck[client])
    {
        return;
    }

    g_fLastChainRefresh[client] = GetGameTime();

    SaveOriginalMaxspeed(client);
    SetPlayerMaxspeed(client, UNLIMITED_MAXSPEED);

    if (GetEntityMoveType(client) != MOVETYPE_NONE)
    {
        SetEntityMoveType(client, MOVETYPE_NONE);
    }

    new Float:zeroVelocity[3];
    zeroVelocity[0] = 0.0;
    zeroVelocity[1] = 0.0;
    zeroVelocity[2] = 0.0;

    TeleportEntity(client, g_fWallStickPos[client], NULL_VECTOR, zeroVelocity);
}

MoveAlongWall(client, const Float:move[3])
{
    if (!g_bWallStuck[client])
    {
        return;
    }

    new Float:forwardInput = move[0] / WALL_INPUT_MAX;
    new Float:sideInput = move[1] / WALL_INPUT_MAX;

    if (forwardInput > 1.0)
    {
        forwardInput = 1.0;
    }
    else if (forwardInput < -1.0)
    {
        forwardInput = -1.0;
    }

    if (sideInput > 1.0)
    {
        sideInput = 1.0;
    }
    else if (sideInput < -1.0)
    {
        sideInput = -1.0;
    }

    if (FloatAbs(forwardInput) < 0.01 && FloatAbs(sideInput) < 0.01)
    {
        return;
    }

    new Float:tangent[3];
    tangent[0] = -g_fWallNormal[client][1];
    tangent[1] = g_fWallNormal[client][0];
    tangent[2] = 0.0;

    new Float:step = WALL_CLIMB_SPEED * GetTickInterval();

    new Float:desired[3];
    desired[0] = g_fWallStickPos[client][0] + (tangent[0] * sideInput * step);
    desired[1] = g_fWallStickPos[client][1] + (tangent[1] * sideInput * step);
    desired[2] = g_fWallStickPos[client][2] + (forwardInput * step);

    new Float:mins[3];
    new Float:maxs[3];
    GetClientMins(client, mins);
    GetClientMaxs(client, maxs);

    new Handle:moveTrace = TR_TraceHullFilterEx(
        g_fWallStickPos[client],
        desired,
        mins,
        maxs,
        MASK_PLAYERSOLID,
        TraceFilter_BhopWall,
        client
    );

    if (moveTrace == INVALID_HANDLE)
    {
        return;
    }

    if (TR_StartSolid(moveTrace) || TR_AllSolid(moveTrace))
    {
        CloseHandle(moveTrace);
        return;
    }

    if (TR_DidHit(moveTrace))
    {
        TR_GetEndPosition(desired, moveTrace);
    }

    CloseHandle(moveTrace);

    /*
        Confirm that the wall still exists beside the desired position. This
        lets the survivor climb and move sideways without drifting away from
        the surface or walking through the end of the wall while frozen.
    */
    new Float:probeEnd[3];
    probeEnd[0] = desired[0] - (g_fWallNormal[client][0] * WALL_TRACE_DISTANCE);
    probeEnd[1] = desired[1] - (g_fWallNormal[client][1] * WALL_TRACE_DISTANCE);
    probeEnd[2] = desired[2];

    new Handle:wallTrace = TR_TraceRayFilterEx(
        desired,
        probeEnd,
        MASK_PLAYERSOLID,
        RayType_EndPoint,
        TraceFilter_BhopWall,
        client
    );

    if (wallTrace == INVALID_HANDLE)
    {
        return;
    }

    new bool:stillOnWall = TR_DidHit(wallTrace);
    CloseHandle(wallTrace);

    if (!stillOnWall)
    {
        return;
    }

    for (new axis = 0; axis < 3; axis++)
    {
        g_fWallStickPos[client][axis] = desired[axis];
    }

    MaintainWallStick(client);
}

EndWallStick(client, bool:keepDirectedFlight)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    if (!g_bWallStuck[client])
    {
        if (!keepDirectedFlight)
        {
            g_bWallDirectedFlight[client] = false;
        }

        return;
    }

    g_bWallStuck[client] = false;
    g_bWallDirectedFlight[client] = keepDirectedFlight;
    g_bWallRestickPending[client] = false;
    g_fWallRestickUntil[client] = 0.0;
    g_fWallSpeed[client] = 0.0;
    g_fWallStickEndTime[client] = 0.0;
    g_fWallReattachTime[client] = GetGameTime() + WALL_REATTACH_DELAY;

    for (new axis = 0; axis < 3; axis++)
    {
        g_fWallNormal[client][axis] = 0.0;
        g_fWallStickPos[client][axis] = 0.0;
    }

    if (!IsClientInGame(client) || !IsPlayerAlive(client))
    {
        return;
    }

    if (GetEntityMoveType(client) == MOVETYPE_NONE)
    {
        SetEntityMoveType(client, MOVETYPE_WALK);
    }
}

ExpireWallStick(client)
{
    if (!g_bWallStuck[client])
    {
        return;
    }

    new Float:normal[3];
    new Float:position[3];

    for (new axis = 0; axis < 3; axis++)
    {
        normal[axis] = g_fWallNormal[client][axis];
        position[axis] = g_fWallStickPos[client][axis];
    }

    /*
        Detach slightly away from the wall and let gravity take over. Directed
        flight remains enabled until landing so normal horizontal bhop recovery
        does not turn the timeout into an unintended automatic wall launch.
    */
    EndWallStick(client, true);

    position[0] += normal[0] * WALL_RELEASE_OFFSET;
    position[1] += normal[1] * WALL_RELEASE_OFFSET;
    position[2] += 2.0;

    new Float:zeroVelocity[3];
    zeroVelocity[0] = 0.0;
    zeroVelocity[1] = 0.0;
    zeroVelocity[2] = 0.0;

    SaveOriginalMaxspeed(client);
    SetPlayerMaxspeed(client, UNLIMITED_MAXSPEED);
    TeleportEntity(client, position, NULL_VECTOR, zeroVelocity);

    for (new axis = 0; axis < 3; axis++)
    {
        g_fSafeOrigin[client][axis] = position[axis];
        g_fSafeVelocity[client][axis] = zeroVelocity[axis];
    }

    /*
        Preserve every part of the qualified chain. The survivor will fall,
        land, and still have the normal grace period to continue bhopping.
    */
    g_bHasSafeMotion[client] = true;
    g_bActive[client] = true;
    g_fLastChainRefresh[client] = GetGameTime();

    if (g_iChainJumps[client] < MIN_JUMPS)
    {
        g_iChainJumps[client] = MIN_JUMPS;
    }
}

PerformWallAimJump(client)
{
    if (!g_bWallStuck[client])
    {
        return;
    }

    new Float:normal[3];
    new Float:position[3];

    for (new axis = 0; axis < 3; axis++)
    {
        normal[axis] = g_fWallNormal[client][axis];
        position[axis] = g_fWallStickPos[client][axis];
    }

    new Float:speed = g_fWallSpeed[client];

    if (g_fBestSpeed[client] > speed)
    {
        speed = g_fBestSpeed[client];
    }

    if (speed < WALL_STICK_MIN_SPEED)
    {
        speed = WALL_STICK_MIN_SPEED;
    }

    new Float:direction[3];
    GetWallLaunchDirection(client, direction);

    EndWallStick(client, true);

    position[0] += normal[0] * WALL_RELEASE_OFFSET;
    position[1] += normal[1] * WALL_RELEASE_OFFSET;
    position[2] += 2.0;

    new Float:velocity[3];
    velocity[0] = direction[0] * speed;
    velocity[1] = direction[1] * speed;
    velocity[2] = direction[2] * speed;

    /*
        Keep this separate from PreserveAirSpeed. This is the reliable v2.4
        wall-jump path: restore walking movement and apply position plus the
        complete custom velocity immediately in the jump-command tick.
    */
    SaveOriginalMaxspeed(client);
    SetPlayerMaxspeed(client, UNLIMITED_MAXSPEED);
    TeleportEntity(client, position, NULL_VECTOR, velocity);

    for (new axis = 0; axis < 3; axis++)
    {
        g_fSafeOrigin[client][axis] = position[axis];
        g_fSafeVelocity[client][axis] = velocity[axis];
    }

    g_bHasSafeMotion[client] = true;
    g_fBestSpeed[client] = speed;
    g_fLastChainRefresh[client] = GetGameTime();
    g_bActive[client] = true;

    if (g_iChainJumps[client] > 0)
    {
        g_iChainJumps[client]++;
    }
    else
    {
        g_iChainJumps[client] = 1;
    }

    ScheduleWallRestickCheck(client);
}

bool:CanStaggerEntity(entity)
{
    if (entity <= 0 || entity > MAX_ENTITY_INDEX)
    {
        return false;
    }

    new Float:now = GetGameTime();

    if (g_fNextStagger[entity] > now)
    {
        return false;
    }

    g_fNextStagger[entity] = now + BHOP_STAGGER_COOLDOWN;
    return true;
}

StaggerInfectedPlayer(attacker, victim)
{
    if (!CanStaggerEntity(victim))
    {
        return;
    }

    if (!IsClientInGame(victim) || !IsPlayerAlive(victim))
    {
        return;
    }

    if (GetClientTeam(victim) != 3)
    {
        return;
    }

    /*
        Do not require the infected to be grounded.
        Pinners like Hunter/Jockey/Charger/Smoker can be in special attack states,
        and those are exactly the cases where the bhop stagger must still work.
    */

    new Float:pos[3];
    GetClientAbsOrigin(attacker, pos);

    L4D_CancelStagger(victim);
    L4D_StaggerPlayer(victim, attacker, pos);
}

StaggerCommonOrWitch(attacker, entity, const String:classname[])
{
    if (!CanStaggerEntity(entity))
    {
        return;
    }

    new Float:pos[3];
    GetClientAbsOrigin(attacker, pos);

    new hurt = CreateEntityByName("point_hurt");

    if (hurt <= 0 || !IsValidEdict(hurt))
    {
        return;
    }

    DispatchKeyValue(hurt, "DamageTarget", "ribs_bhop_stagger");
    DispatchKeyValue(hurt, "Damage", "0.1");

    if (strcmp(classname, "infected") == 0)
    {
        DispatchKeyValue(hurt, "DamageType", "33554432");
    }
    else
    {
        DispatchKeyValue(hurt, "DamageType", "64");
    }

    DispatchSpawn(hurt);

    decl String:oldName[128];
    oldName[0] = '\0';

    GetEntPropString(entity, Prop_Data, "m_iName", oldName, sizeof(oldName));

    DispatchKeyValue(entity, "targetname", "ribs_bhop_stagger");
    TeleportEntity(hurt, pos, NULL_VECTOR, NULL_VECTOR);
    AcceptEntityInput(hurt, "Hurt", attacker, attacker);
    DispatchKeyValue(entity, "targetname", oldName);

    RemoveEdict(hurt);
}

StaggerNearbyInfected(attacker)
{
    if (!IsValidBhopClient(attacker) || !IsBhopEffectActive(attacker))
    {
        return;
    }

    new Float:attackerPos[3];
    GetClientAbsOrigin(attacker, attackerPos);

    /*
        If the bhopper is pinned, always try the captor directly.
        This ignores normal movement/capture conditions, but still respects
        alive/not-incapped/bhop-frenzy checks from the caller and cooldown here.
    */
    new pinnedAttacker = GetPinnedAttacker(attacker);

    if (pinnedAttacker > 0)
    {
        StaggerInfectedPlayer(attacker, pinnedAttacker);
    }

    /*
        Special infected and tanks.
    */
    for (new client = 1; client <= MaxClients; client++)
    {
        if (client == attacker)
        {
            continue;
        }

        if (!IsClientInGame(client) || !IsPlayerAlive(client))
        {
            continue;
        }

        if (GetClientTeam(client) != 3)
        {
            continue;
        }

        new Float:targetPos[3];
        GetClientAbsOrigin(client, targetPos);

        if (!IsInsideRadius(attackerPos, targetPos, BHOP_STAGGER_RADIUS))
        {
            continue;
        }

        StaggerInfectedPlayer(attacker, client);
    }

    /*
        Common infected and witches.
    */
    new maxEntities = GetMaxEntities();

    if (maxEntities > MAX_ENTITY_INDEX)
    {
        maxEntities = MAX_ENTITY_INDEX;
    }

    for (new entity = MaxClients + 1; entity < maxEntities; entity++)
    {
        if (!IsValidEdict(entity))
        {
            continue;
        }

        decl String:classname[64];
        classname[0] = '\0';

        GetEdictClassname(entity, classname, sizeof(classname));

        if (strcmp(classname, "infected") != 0
            && strcmp(classname, "witch") != 0
            && strcmp(classname, "witch_bride") != 0)
        {
            continue;
        }

        new Float:targetPos[3];
        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", targetPos);

        if (!IsInsideRadius(attackerPos, targetPos, BHOP_STAGGER_RADIUS))
        {
            continue;
        }

        StaggerCommonOrWitch(attacker, entity, classname);
    }
}

PreserveAirSpeed(client)
{
    if (g_fBestSpeed[client] < MIN_PRESERVE_SPEED)
    {
        return;
    }

    SaveOriginalMaxspeed(client);
    SetPlayerMaxspeed(client, UNLIMITED_MAXSPEED);

    new Float:velocity[3];
    GetEntPropVector(client, Prop_Data, "m_vecAbsVelocity", velocity);

    new Float:currentSpeed = GetHorizontalSpeed(velocity);

    if (currentSpeed + SPEED_EPSILON >= g_fBestSpeed[client])
    {
        return;
    }

    new Float:dir[3];
    GetAimForward2D(client, dir);

    velocity[0] = dir[0] * g_fBestSpeed[client];
    velocity[1] = dir[1] * g_fBestSpeed[client];

    TeleportEntity(client, NULL_VECTOR, NULL_VECTOR, velocity);

    /*
        Normal bhop speed preservation stays horizontal and keeps the engine's
        current vertical velocity. Wall jumping uses its own separate function.
    */
}

StopSpeedMemory(client)
{
    NotifyBhopDeactivated(client);
    CancelWallStickHold(client);
    EndWallStick(client, false);
    RestoreOriginalMaxspeed(client);

    g_bActive[client] = false;
    g_bWallDirectedFlight[client] = false;
    g_bCommonHitRestorePending[client] = false;
    g_bBhopNoticeActive[client] = false;
    g_iChainJumps[client] = 0;
    g_fLastChainRefresh[client] = 0.0;
    g_fChainGraceTime[client] = BHOP_GRACE_TIME;
    g_fBestSpeed[client] = 0.0;
    g_fNextStaggerScan[client] = 0.0;
}

/*
    Preference loss cancels both qualified effects and unfinished chains.
    Preserve the real jump-button state so enabling while held cannot count
    as a fresh press. The existing ledge re-enable timer still performs cleanup.
*/
StopBhopForDisabledPreference(client)
{
    StopSpeedMemory(client);
    g_bLedgeReleasePending[client] = false;
    g_bHasSafeMotion[client] = false;
    g_bWallRestickPending[client] = false;
    g_fWallRestickUntil[client] = 0.0;
    g_fWallReattachTime[client] = 0.0;
}

public OnGameFrame()
{
    new Float:now = GetGameTime();

    for (new client = 1; client <= MaxClients; client++)
    {
        if (!g_bActive[client])
        {
            continue;
        }

        if (!IsValidBhopClient(client))
        {
            StopSpeedMemory(client);
            continue;
        }

        if (!IsSuperBhopEnabled(client))
        {
            StopBhopForDisabledPreference(client);
            continue;
        }

        /*
            Once MIN_JUMPS is reached, a ledge state cannot erase the bhop chain.
            Before activation, a ledge grab behaves normally and resets the chain.
        */
        if (IsInLedgeState(client))
        {
            if (IsLedgeProtectionActive(client))
            {
                g_fLastChainRefresh[client] = now;
                ScheduleLedgeRelease(client);
            }
            else
            {
                StopSpeedMemory(client);
            }

            continue;
        }

        if (IsSurvivorIncapacitated(client) || IsBlockedMove(client))
        {
            StopSpeedMemory(client);
            continue;
        }

        /*
            Once MIN_JUMPS is reached, stagger every infected currently inside
            the radius. Per-entity cooldowns keep this continuous scan safe.
        */
        if (IsBhopEffectActive(client) && now >= g_fNextStaggerScan[client])
        {
            g_fNextStaggerScan[client] = now + BHOP_STAGGER_SCAN_TIME;
            StaggerNearbyInfected(client);
        }

        if (g_bWallStuck[client])
        {
            if (g_fWallStickEndTime[client] > 0.0
                && now >= g_fWallStickEndTime[client])
            {
                ExpireWallStick(client);
                continue;
            }

            MaintainWallStick(client);
            continue;
        }

        new bool:onLadder = IsPlayerOnLadder(client);
        new bool:onGround = (GetEntityFlags(client) & FL_ONGROUND) != 0;

        /*
            While on a ladder:
            - keep the bhop chain alive
            - do not count down the grace timer
            - do not restore or limit maxspeed here
            - do not teleport/preserve velocity while MOVETYPE_LADDER is active
        */
        if (onLadder)
        {
            g_fLastChainRefresh[client] = now;
            g_bWallDirectedFlight[client] = false;

            TrackBestSpeed(client);
            RememberSafeMotion(client);

            continue;
        }

        /*
            While airborne:
            - grace timer does NOT count down
            - refresh the chain timer every frame
            - track speed
            - wall sticking is input-driven in OnPlayerRunCmd
            - preserve speed if the engine cuts it
        */
        if (!onGround)
        {
            g_fLastChainRefresh[client] = now;

            TrackBestSpeed(client);
            RememberSafeMotion(client);

            if (IsBhopEffectActive(client))
            {
                /*
                    A directed wall launch owns the full velocity vector for this
                    airborne segment. Do not let normal horizontal bhop recovery
                    bend an upward, downward, or sideways wall jump.
                */
                if (!g_bWallDirectedFlight[client])
                {
                    PreserveAirSpeed(client);
                }
            }

            continue;
        }

        /*
            While grounded:
            - restore normal maxspeed
            - remember speed
            - do NOT change velocity
            - only now does the grace timer count down
        */
        g_bWallDirectedFlight[client] = false;
        g_bWallRestickPending[client] = false;
        g_fWallRestickUntil[client] = 0.0;
        RestoreOriginalMaxspeed(client);
        TrackBestSpeed(client);
        RememberSafeMotion(client);

        if (now - g_fLastChainRefresh[client] > GetChainGraceTime(client))
        {
            StopSpeedMemory(client);
            continue;
        }
    }
}

public Action:OnPlayerRunCmd(client, &buttons, &impulse, Float:move[3], Float:angles[3], &weapon)
{
    if (!IsValidBhopClient(client))
    {
        if (client >= 1 && client <= MaxClients)
        {
            g_bWasJumpHeld[client] = false;
            CancelWallStickHold(client);
        }

        return Plugin_Continue;
    }

    new bool:wantsJump = (buttons & IN_JUMP) != 0;

    // No jump-chain progress or custom movement while TAB denies Super BHOP.
    if (!IsSuperBhopEnabled(client))
    {
        if (g_bActive[client])
        {
            StopBhopForDisabledPreference(client);
        }

        g_bWasJumpHeld[client] = wantsJump;
        return Plugin_Continue;
    }

    if (IsInLedgeState(client))
    {
        CancelWallStickHold(client);
        g_bWasJumpHeld[client] = wantsJump;

        if (IsLedgeProtectionActive(client))
        {
            g_fLastChainRefresh[client] = GetGameTime();
            ScheduleLedgeRelease(client);
        }
        else
        {
            StopSpeedMemory(client);
        }

        return Plugin_Continue;
    }

    if (IsSurvivorIncapacitated(client))
    {
        CancelWallStickHold(client);
        g_bWasJumpHeld[client] = wantsJump;
        StopSpeedMemory(client);
        return Plugin_Continue;
    }

    if (IsBlockedMove(client))
    {
        CancelWallStickHold(client);
        g_bWasJumpHeld[client] = wantsJump;
        StopSpeedMemory(client);
        return Plugin_Continue;
    }

    new bool:jumpStarted = wantsJump && !g_bWasJumpHeld[client];

    if (g_bWallStuck[client])
    {
        if (g_fWallStickEndTime[client] > 0.0
            && GetGameTime() >= g_fWallStickEndTime[client])
        {
            ExpireWallStick(client);
            g_bWasJumpHeld[client] = wantsJump;

            return Plugin_Continue;
        }

        MoveAlongWall(client, move);

        if (jumpStarted)
        {
            PerformWallAimJump(client);

            /*
                The custom wall launch is the complete jump. Remove the engine
                jump bit for this command so it cannot add another impulse.
            */
            buttons &= ~IN_JUMP;
            g_bWasJumpHeld[client] = true;

            return Plugin_Changed;
        }

        g_fLastChainRefresh[client] = GetGameTime();
        g_bWasJumpHeld[client] = wantsJump;

        return Plugin_Continue;
    }

    /*
        Initial wall attachment requires sustained jump input. A quick tap only
        performs the normal jump and cannot attach. The hold timer advances only
        while the qualified survivor remains airborne, keeps holding jump, and
        continuously touches a valid vertical wall.
    */
    if (wantsJump && IsBhopEffectActive(client))
    {
        if (TryStartWallStickWhileHeld(client))
        {
            buttons &= ~IN_JUMP;
            g_bWasJumpHeld[client] = true;

            return Plugin_Changed;
        }
    }
    else
    {
        CancelWallStickHold(client);
    }

    /*
        No auto-bhop:
        - We do not force IN_JUMP.
        - We do not remove IN_JUMP.
        - We read the real jump input and use it to refresh the chain.
        - Distinct jump presses are counted so holding space for multiple ticks
          does not fake the fall-protection chain count.
    */
    if (wantsJump && (jumpStarted || g_bActive[client]))
    {
        /*
            Build the chain from real, distinct jump presses while TAB allows it.
            A held button may refresh an existing chain but cannot start one.
            The visible effects remain disabled until the count reaches MIN_JUMPS.
        */
        new bool:wasChainActive = g_bActive[client];

        if (jumpStarted)
        {
            if (wasChainActive && g_iChainJumps[client] > 0)
            {
                g_iChainJumps[client]++;
            }
            else
            {
                g_iChainJumps[client] = 1;
            }
        }

        g_fLastChainRefresh[client] = GetGameTime();
        g_bActive[client] = true;

        TrackBestSpeed(client);
        UpdateBhopNotice(client);

        /*
            The third distinct jump activates the global bhop effects. Stagger
            is handled continuously in OnGameFrame instead of only on jump input.
        */
    }

    g_bWasJumpHeld[client] = wantsJump;

    return Plugin_Continue;
}

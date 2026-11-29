#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS NOWALL - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. This plugin supports Left 4 Dead 2 only and requires DHooks.
 * 6. Preserve both original player collision-mask detours and their MASK_SHOT_HULL overrides.
 * 7. Reuse l4d2_rbs_realism gamedata; do not change detour signatures without verification.
 * 8. Keep this plugin limited to invisible/air-wall collision removal; no unrelated gameplay features.
 */

#include <sourcemod>
#include <sdktools>
#include <dhooks>

#define PLUGIN_VERSION "1.00"
#define GAMEDATA "l4d2_rbs_realism"

public Plugin myinfo =
{
    name = "l4d2_rbs_nowall",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

methodmap GameDataWrapper < GameData
{
    public GameDataWrapper(const char[] file)
    {
        GameData gd = new GameData(file);

        if (!gd)
            SetFailState("[RBS NOWALL] Missing gamedata file \"%s\".", file);

        return view_as<GameDataWrapper>(gd);
    }

    public DynamicDetour CreateDetourOrFail(const char[] name,
                                             bool now = true,
                                             DHookCallback preHook = INVALID_FUNCTION,
                                             DHookCallback postHook = INVALID_FUNCTION)
    {
        DynamicDetour detour = DynamicDetour.FromConf(this, name);

        if (!detour)
            SetFailState("[RBS NOWALL] Missing detour setup \"%s\".", name);

        if (now)
        {
            if (preHook != INVALID_FUNCTION && !detour.Enable(Hook_Pre, preHook))
                SetFailState("[RBS NOWALL] Failed pre-detour \"%s\".", name);

            if (postHook != INVALID_FUNCTION && !detour.Enable(Hook_Post, postHook))
                SetFailState("[RBS NOWALL] Failed post-detour \"%s\".", name);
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

    return APLRes_Success;
}

public void OnPluginStart()
{
    InitAirWallDetours();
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

MRESReturn DTR_CTerrorPlayer_PlayerSolidMask_Post(int pThis, DHookReturn hReturn)
{
    hReturn.Value = MASK_SHOT_HULL;
    return MRES_Override;
}

MRESReturn DTR_CTerrorGameMovement_PlayerSolidMask_Post(int pThis, DHookReturn hReturn, DHookParam hParams)
{
    hReturn.Value = MASK_SHOT_HULL;
    return MRES_Override;
}

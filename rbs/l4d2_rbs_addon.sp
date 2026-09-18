#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <dhooks>

#define PLUGIN_VERSION "1.4.0"
#define GAMEDATA       "l4d2_rbs_addon"

/*
 * L4D2 RBS Addon
 *
 * Script-layer isolation build.
 *
 * IMPORTANT:
 *   - Never edits addonlist.txt.
 *   - Never calls update_addon_paths.
 *   - Never mounts/unmounts VPKs.
 *   - Never patches/NOPs engine executable bytes.
 *
 * It consumes the OnVScriptExecuted forward provided by Silvers'
 * "VScript File Replacer" plugin. A script is blocked only when:
 *
 *   1) it is one of L4D2's global *_addon hook scripts;
 *   2) the callback exposes a concrete source path containing "<name>.vpk";
 *   3) that VPK is classified by L4D2 as a mission/campaign VPK; and
 *   4) the VPK is foreign to the current campaign.
 *
 * If the source VPK cannot be proven, the script is left untouched.
 */

methodmap GameDataWrapper < GameData
{
    public GameDataWrapper(const char[] file)
    {
        GameData gameData = new GameData(file);

        if (!gameData)
            SetFailState("[RBS ADDON] Missing gamedata file \"%s\".", file);

        return view_as<GameDataWrapper>(gameData);
    }

    public DynamicDetour CreateDetourOrFail(const char[] name,
                                            bool now = true,
                                            DHookCallback preHook = INVALID_FUNCTION,
                                            DHookCallback postHook = INVALID_FUNCTION)
    {
        DynamicDetour setup = DynamicDetour.FromConf(this, name);

        if (!setup)
            SetFailState("[RBS ADDON] Missing detour setup \"%s\".", name);

        if (now)
        {
            if (preHook != INVALID_FUNCTION && !setup.Enable(Hook_Pre, preHook))
                SetFailState("[RBS ADDON] Failed pre-detour \"%s\".", name);

            if (postHook != INVALID_FUNCTION && !setup.Enable(Hook_Post, postHook))
                SetFailState("[RBS ADDON] Failed post-detour \"%s\".", name);
        }

        return setup;
    }
}

enum AddonMetadataType
{
    Metadata_Mission = 1,
    Metadata_Mode    = 2
};

enum struct AddonMetadata
{
    char              file[128];
    char              name[128];
    AddonMetadataType type;
    int               unknown;
}

public Plugin myinfo =
{
    name        = "l4d2_rbs_addon",
    author      = "ribs",
    description = "Blocks foreign campaign addon VScripts at script execution time",
    version     = PLUGIN_VERSION,
    url         = ""
};

static const char g_sOfficialStatsMaps[][] =
{
    "c1m1_hotel",
    "c1m2_streets",
    "c1m3_mall",
    "c1m4_atrium",
    "c2m1_highway",
    "c2m2_fairgrounds",
    "c2m3_coaster",
    "c2m4_barns",
    "c2m5_concert",
    "c3m1_plankcountry",
    "c3m2_swamp",
    "c3m3_shantytown",
    "c3m4_plantation",
    "c4m1_milltown_a",
    "c4m2_sugarmill_a",
    "c4m3_sugarmill_b",
    "c4m4_milltown_b",
    "c4m5_milltown_escape",
    "c5m1_waterfront_sndscape",
    "c5m1_waterfront",
    "c5m2_park",
    "c5m3_cemetery",
    "c5m4_quarter",
    "c5m5_bridge",
    "c6m1_riverbank",
    "c6m2_bedlam",
    "c6m3_port",
    "c7m1_docks",
    "c7m2_barge",
    "c7m3_port",
    "c8m1_apartment",
    "c8m2_subway",
    "c8m3_sewers",
    "c8m4_interior",
    "c8m5_rooftop",
    "c9m1_alleys",
    "c9m2_lots",
    "c10m1_caves",
    "c10m2_drainage",
    "c10m3_ranchhouse",
    "c10m4_mainstreet",
    "c10m5_houseboat",
    "c11m1_greenhouse",
    "c11m2_offices",
    "c11m3_garage",
    "c11m4_terminal",
    "c11m5_runway",
    "c12m1_hilltop",
    "c12m2_traintunnel",
    "c12m3_bridge",
    "c12m4_barn",
    "c12m5_cornfield",
    "c13m1_alpinecreek",
    "c13m2_southpinestream",
    "c13m3_memorialbridge",
    "c13m4_cutthroatcreek",
    "c14m1_junkyard",
    "c14m2_lighthouse"
};

Address g_pAddonMetadataVector;

bool g_bMissionReload;
bool g_bFoundCurrentMission;
bool g_bCurrentMapOfficial;
bool g_bWarnedNoSource[4];

char g_sCurrentMap[128];
char g_sParsingMissionPath[256];
char g_sCurrentMissionPath[256];
char g_sCurrentMissionVpk[256];

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
    if (GetEngineVersion() != Engine_Left4Dead2 || !IsDedicatedServer())
    {
        strcopy(error, err_max, "L4D2 RBS Addon supports dedicated Left 4 Dead 2 servers only.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    InitGameData();
}

public void OnAllPluginsLoaded()
{
    if (!LibraryExists("vscript_replacer"))
    {
        SetFailState("[RBS ADDON] Required plugin library \"vscript_replacer\" is not loaded.");
    }
}

public void OnLibraryRemoved(const char[] name)
{
    if (StrEqual(name, "vscript_replacer"))
    {
        SetFailState("[RBS ADDON] Required plugin library \"vscript_replacer\" was unloaded.");
    }
}

public void OnMapInit(const char[] mapName)
{
    strcopy(g_sCurrentMap, sizeof(g_sCurrentMap), mapName);

    g_sParsingMissionPath[0] = '\0';
    g_sCurrentMissionPath[0] = '\0';
    g_sCurrentMissionVpk[0] = '\0';

    g_bMissionReload = false;
    g_bFoundCurrentMission = false;
    g_bCurrentMapOfficial = IsOfficialMap(mapName);

    for (int i = 0; i < sizeof(g_bWarnedNoSource); i++)
        g_bWarnedNoSource[i] = false;

    if (g_bCurrentMapOfficial)
    {
        PrintToServer("[RBS ADDON] %s is official; foreign campaign addon scripts can be blocked when their source VPK is identified.",
                      g_sCurrentMap);
        return;
    }

    /*
     * This is only used to resolve the current custom campaign owner.
     * It does NOT change addon search paths or mount/unmount any VPK.
     */
    ServerCommand("mission_reload");
    ServerExecute();

    ResolveCurrentMissionVpk();

    if (g_sCurrentMissionVpk[0] != '\0')
    {
        PrintToServer("[RBS ADDON] Current custom campaign owner: %s", g_sCurrentMissionVpk);
    }
    else
    {
        PrintToServer("[RBS ADDON] WARNING: custom map %s owner could not be resolved; foreign campaign scripts will fail open.",
                      g_sCurrentMap);
    }
}

/*
 * Forward supplied by VScript File Replacer.
 *
 * We deliberately do not include its .inc so this source only needs the
 * standard SourceMod/DHooks includes at compile time. Runtime presence is
 * enforced through LibraryExists("vscript_replacer").
 */
public Action OnVScriptExecuted(const char[] sScript,
                                char sOverride[PLATFORM_MAX_PATH],
                                bool bOverride)
{
    int hookType = GetGlobalAddonHookType(sScript);

    if (hookType == -1 && bOverride)
        hookType = GetGlobalAddonHookType(sOverride);

    if (hookType == -1)
        return Plugin_Continue;

    char hookName[32];
    GetHookName(hookType, hookName, sizeof(hookName));

    char sourceVpk[256];

    if (!ExtractVpkName(sScript, sourceVpk, sizeof(sourceVpk)))
    {
        if (!bOverride || !ExtractVpkName(sOverride, sourceVpk, sizeof(sourceVpk)))
        {
            if (!g_bWarnedNoSource[hookType])
            {
                g_bWarnedNoSource[hookType] = true;

                PrintToServer("[RBS ADDON] Script hook \"%s\" reached script-layer interception, but no source .vpk path was exposed (raw=\"%s\", override=\"%s\", override_active=%d). Leaving it untouched.",
                              hookName, sScript, sOverride, bOverride);
            }

            return Plugin_Continue;
        }
    }

    if (!IsMissionVpk(sourceVpk))
        return Plugin_Continue;

    /*
     * Official campaigns have no Workshop owner, so any mission VPK executing
     * a global addon hook is foreign.
     */
    if (g_bCurrentMapOfficial)
    {
        PrintToServer("[RBS ADDON] Blocked foreign campaign script \"%s\" from %s on official map %s.",
                      hookName, sourceVpk, g_sCurrentMap);
        return Plugin_Handled;
    }

    /*
     * On a custom map, never guess. If owner resolution failed, allow scripts
     * rather than accidentally suppressing the current campaign.
     */
    if (g_sCurrentMissionVpk[0] == '\0')
        return Plugin_Continue;

    if (StrEqual(sourceVpk, g_sCurrentMissionVpk, false))
        return Plugin_Continue;

    PrintToServer("[RBS ADDON] Blocked foreign campaign script \"%s\" from %s; current campaign is %s.",
                  hookName, sourceVpk, g_sCurrentMissionVpk);

    return Plugin_Handled;
}

MRESReturn DTR_PreParseMissionFromFile(Address pMatchExtL4D,
                                       DHookReturn hReturn,
                                       DHookParam hParams)
{
    if (g_bCurrentMapOfficial || g_bFoundCurrentMission)
        return MRES_Ignored;

    g_bMissionReload = true;
    g_sParsingMissionPath[0] = '\0';

    char path[256];
    DHookGetParamString(hParams, 1, path, sizeof(path));

    if (StrContains(path, "missions", false) != -1)
        strcopy(g_sParsingMissionPath, sizeof(g_sParsingMissionPath), path);

    return MRES_Ignored;
}

MRESReturn DTR_ParseMissionFromFile_Post(Address pMatchExtL4D,
                                         DHookReturn hReturn,
                                         DHookParam hParams)
{
    g_bMissionReload = false;
    g_sParsingMissionPath[0] = '\0';
    return MRES_Ignored;
}

MRESReturn DTR_KeyValues_GetString_Post(Address pKeyValue,
                                        DHookReturn hReturn,
                                        DHookParam hParams)
{
    if (!g_bMissionReload
        || g_bCurrentMapOfficial
        || g_bFoundCurrentMission
        || g_sParsingMissionPath[0] == '\0')
    {
        return MRES_Ignored;
    }

    if (DHookIsNullParam(hParams, 1))
        return MRES_Ignored;

    char key[64];
    DHookGetParamString(hParams, 1, key, sizeof(key));

    if (!StrEqual(key, "map", false))
        return MRES_Ignored;

    char value[256];
    DHookGetReturnString(hReturn, value, sizeof(value));

    if (StrEqual(g_sCurrentMap, value, false))
    {
        strcopy(g_sCurrentMissionPath, sizeof(g_sCurrentMissionPath), g_sParsingMissionPath);
        g_bFoundCurrentMission = true;
    }

    return MRES_Ignored;
}

void ResolveCurrentMissionVpk()
{
    g_sCurrentMissionVpk[0] = '\0';

    if (g_sCurrentMissionPath[0] == '\0' || g_pAddonMetadataVector == Address_Null)
        return;

    Address memory = LoadFromAddress(g_pAddonMetadataVector, NumberType_Int32);
    int size = LoadFromAddress(g_pAddonMetadataVector + view_as<Address>(12), NumberType_Int32);

    if (memory == Address_Null || size <= 0)
        return;

    AddonMetadata metadata;

    for (int i = 0; i < size; i++)
    {
        ReadMemoryString(memory + view_as<Address>(i * 4 * sizeof(metadata) + 4 * AddonMetadata::file),
                         metadata.file, sizeof(metadata.file));
        ReadMemoryString(memory + view_as<Address>(i * 4 * sizeof(metadata) + 4 * AddonMetadata::name),
                         metadata.name, sizeof(metadata.name));

        metadata.type = LoadFromAddress(
            memory + view_as<Address>(i * 4 * sizeof(metadata) + 4 * AddonMetadata::type),
            NumberType_Int32);

        if (metadata.type != Metadata_Mission || metadata.name[0] == '\0')
            continue;

        if (StrContains(g_sCurrentMissionPath, metadata.name, false) == -1)
            continue;

        GetBaseNameFromPath(metadata.file, g_sCurrentMissionVpk, sizeof(g_sCurrentMissionVpk));
        return;
    }
}

bool IsMissionVpk(const char[] vpkName)
{
    if (g_pAddonMetadataVector == Address_Null)
        return false;

    Address memory = LoadFromAddress(g_pAddonMetadataVector, NumberType_Int32);
    int size = LoadFromAddress(g_pAddonMetadataVector + view_as<Address>(12), NumberType_Int32);

    if (memory == Address_Null || size <= 0)
        return false;

    AddonMetadata metadata;

    for (int i = 0; i < size; i++)
    {
        ReadMemoryString(memory + view_as<Address>(i * 4 * sizeof(metadata) + 4 * AddonMetadata::file),
                         metadata.file, sizeof(metadata.file));

        char candidate[256];
        GetBaseNameFromPath(metadata.file, candidate, sizeof(candidate));

        if (!StrEqual(candidate, vpkName, false))
            continue;

        metadata.type = LoadFromAddress(
            memory + view_as<Address>(i * 4 * sizeof(metadata) + 4 * AddonMetadata::type),
            NumberType_Int32);

        return metadata.type == Metadata_Mission;
    }

    return false;
}

int GetGlobalAddonHookType(const char[] script)
{
    char leaf[256];
    GetScriptLeaf(script, leaf, sizeof(leaf));

    if (StrEqual(leaf, "mapspawn_addon", false))
        return 0;

    if (StrEqual(leaf, "response_testbed_addon", false))
        return 1;

    if (StrEqual(leaf, "scriptedmode_addon", false))
        return 2;

    if (StrEqual(leaf, "director_base_addon", false))
        return 3;

    return -1;
}

void GetHookName(int type, char[] output, int maxlen)
{
    switch (type)
    {
        case 0: strcopy(output, maxlen, "mapspawn_addon");
        case 1: strcopy(output, maxlen, "response_testbed_addon");
        case 2: strcopy(output, maxlen, "scriptedmode_addon");
        case 3: strcopy(output, maxlen, "director_base_addon");
        default: strcopy(output, maxlen, "unknown");
    }
}

void GetScriptLeaf(const char[] path, char[] output, int maxlen)
{
    int len = strlen(path);
    int start = 0;

    for (int i = 0; i < len; i++)
    {
        if (path[i] == '/' || path[i] == '\\')
            start = i + 1;
    }

    int out = 0;

    for (int i = start; i < len && out < maxlen - 1; i++)
    {
        if (path[i] == '.')
            break;

        output[out++] = path[i];
    }

    output[out] = '\0';
}

bool ExtractVpkName(const char[] value, char[] output, int maxlen)
{
    int dot = StrContains(value, ".vpk", false);

    if (dot == -1)
        return false;

    int end = dot + 4;
    int start = 0;

    for (int i = dot - 1; i >= 0; i--)
    {
        if (value[i] == '/' || value[i] == '\\')
        {
            start = i + 1;
            break;
        }
    }

    int out = 0;

    for (int i = start; i < end && out < maxlen - 1; i++)
        output[out++] = value[i];

    output[out] = '\0';

    return out > 4;
}

bool IsOfficialMap(const char[] mapName)
{
    for (int i = 0; i < sizeof(g_sOfficialStatsMaps); i++)
    {
        if (StrEqual(mapName, g_sOfficialStatsMaps[i], false))
            return true;
    }

    return false;
}

void GetBaseNameFromPath(const char[] path, char[] output, int maxlen)
{
    int lastSlash = -1;
    int len = strlen(path);

    for (int i = 0; i < len; i++)
    {
        if (path[i] == '/' || path[i] == '\\')
            lastSlash = i;
    }

    if (lastSlash == -1)
        strcopy(output, maxlen, path);
    else
        strcopy(output, maxlen, path[lastSlash + 1]);
}

void ReadMemoryString(Address addr, char[] buffer, int size)
{
    if (addr == Address_Null || size <= 0)
    {
        if (size > 0)
            buffer[0] = '\0';
        return;
    }

    int i;

    for (i = 0; i < size - 1; i++)
    {
        buffer[i] = view_as<char>(
            LoadFromAddress(addr + view_as<Address>(i), NumberType_Int8)
        );

        if (buffer[i] == '\0')
            return;
    }

    buffer[i] = '\0';
}

void InitGameData()
{
    GameDataWrapper gd = new GameDataWrapper(GAMEDATA);

    g_pAddonMetadataVector = gd.GetAddress("s_vecAddonMetadata");

    if (g_pAddonMetadataVector == Address_Null)
        SetFailState("[RBS ADDON] Required addon metadata address could not be resolved.");

    delete gd.CreateDetourOrFail("KeyValues::GetString", true, _,
                                 DTR_KeyValues_GetString_Post);

    delete gd.CreateDetourOrFail("CMatchExtL4D::ParseMissionFromFile", true,
                                 DTR_PreParseMissionFromFile,
                                 DTR_ParseMissionFromFile_Post);

    delete gd;
}

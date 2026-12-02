#pragma semicolon 1
#pragma newdecls required

/*
 * L4D2 RBS LOGON - BUILD RULES
 *
 * 1. The plugin author is always "ribs" and the description stays empty.
 * 2. Bump PLUGIN_VERSION for every fix or feature and use the same version in the source filename.
 * 3. Do not compile the plugin when preparing a source update.
 * 4. Do not add plugin ConVars, including a version ConVar.
 * 5. Support Left 4 Dead 2 only.
 * 6. Keep the no-Steam-logon bypass limited to auth responses 1, 6, 7 and 8.
 * 7. Preserve the original timeout protection: genuinely timed-out clients are disconnected, not bypassed.
 * 8. Write only successful bypass events to logs/l4d2_rbs_logon.log.
 * 9. Every bypass log must include the player's nickname, user ID, Steam2 ID, response code and reason.
 * 10. Announce each bypass to every current human player using the RBS chat format.
 * 11. Broadcast one concise, fixed-English error message to every current human player.
 * 12. Include the affected player's name, Steam error description and numeric response code.
 * 13. Keep using the dedicated l4d2_rbs_logon gamedata file.
 */

// Version 1.01 - Remove internal translations and extra announcements; broadcast one concise English Steam error line.

#include <sourcemod>
#include <dhooks>
#include <gamedata_wrapper>
#include <multicolors>

#define PLUGIN_VERSION "1.01"
#define GAMEDATA_FILE "l4d2_rbs_logon"
#define RBS_LOGON_LOG_FILE "logs/l4d2_rbs_logon.log"

#define DETOUR_FUNCTION "CSteam3Server::OnValidateAuthTicketResponseHelper"
#define SDKCALL_GETCLIENT "CBaseServer::GetClient"
#define SDKCALL_GETCLIENTNAME "CBaseClient::GetClientName"
#define SDKCALL_ISTIMINGOUT "CNetChan::IsTimingOut"
#define SDKCALL_DISCONNECT "CBaseClient::Disconnect"
#define SDKCALL_GETNETCHANNEL "CBaseClient::GetNetChannel"
#define OFFSET_NAME "CBaseClient->m_Name"

#define CLIENTNAME_TIMED_OUT "%s timed out."
#define CHAT_PREFIX "\x05[RBS LOGON]\x01"
#define MAX_LOG_MESSAGE 1024

Handle g_hSDKCall_GetClient = null;
Handle g_hSDKCall_GetClientName = null;
Handle g_hSDKCall_IsTimingOut = null;
Handle g_hSDKCall_Disconnect = null;
Handle g_hSDKCall_GetNetChannel = null;

OperatingSystem g_iOS = OS_UnknownPlatform;
int g_iOff_CBaseClient_m_Name = -1;
char g_sRbsLogonLogPath[PLATFORM_MAX_PATH];

enum EAuthSessionResponse
{
    k_EAuthSessionResponseOK = 0,
    k_EAuthSessionResponseUserNotConnectedToSteam = 1,
    k_EAuthSessionResponseNoLicenseOrExpired = 2,
    k_EAuthSessionResponseVACBanned = 3,
    k_EAuthSessionResponseLoggedInElseWhere = 4,
    k_EAuthSessionResponseVACCheckTimedOut = 5,
    k_EAuthSessionResponseAuthTicketCanceled = 6,
    k_EAuthSessionResponseAuthTicketInvalidAlreadyUsed = 7,
    k_EAuthSessionResponseAuthTicketInvalid = 8
};

methodmap INetChannel
{
    public bool IsTimingOut()
    {
        return SDKCall(g_hSDKCall_IsTimingOut, view_as<Address>(this));
    }
}

methodmap CBaseClient
{
    public INetChannel GetNetChannel()
    {
        return view_as<INetChannel>(SDKCall(g_hSDKCall_GetNetChannel, view_as<Address>(this)));
    }

    public void Disconnect(const char[] reason)
    {
        SDKCall(g_hSDKCall_Disconnect, view_as<Address>(this), reason);
    }

    public void GetClientName(char[] name, int maxlen)
    {
        SDKCall(g_hSDKCall_GetClientName, view_as<Address>(this), name, maxlen);
    }
}

methodmap CBaseServer
{
    public static CBaseClient GetClient(int client)
    {
        return view_as<CBaseClient>(SDKCall(g_hSDKCall_GetClient, client - 1));
    }
}

public Plugin myinfo =
{
    name = "l4d2_rbs_logon",
    author = "ribs",
    description = "",
    version = PLUGIN_VERSION,
    url = ""
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int errMax)
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        strcopy(error, errMax, "Plugin only supports Left 4 Dead 2.");
        return APLRes_SilentFailure;
    }

    return APLRes_Success;
}

public void OnPluginStart()
{
    BuildPath(Path_SM, g_sRbsLogonLogPath, sizeof(g_sRbsLogonLogPath), RBS_LOGON_LOG_FILE);
    InitGameData();
}

MRESReturn DTR_OnValidateAuthTicketResponseHelper_Pre(DHookParam hParam)
{
    CBaseClient baseClient = view_as<CBaseClient>(hParam.Get(1));
    if (view_as<Address>(baseClient) == Address_Null)
    {
        return MRES_Ignored;
    }

    char playerName[MAX_NAME_LENGTH];
    GetEngineClientName(baseClient, playerName, sizeof(playerName));

    int client = FindSourceModClient(baseClient);
    if (client > 0)
    {
        GetClientName(client, playerName, sizeof(playerName));
    }

    INetChannel netChannel = baseClient.GetNetChannel();
    if (netChannel && netChannel.IsTimingOut())
    {
        char disconnectReason[128];
        Format(disconnectReason, sizeof(disconnectReason), CLIENTNAME_TIMED_OUT, playerName);
        baseClient.Disconnect(disconnectReason);
        return MRES_Supercede;
    }

    EAuthSessionResponse response = view_as<EAuthSessionResponse>(hParam.Get(2));
    if (!IsBypassResponse(response))
    {
        return MRES_Ignored;
    }

    LogBypass(client, playerName, response);
    AnnounceBypass(playerName, response);
    return MRES_Supercede;
}

bool IsBypassResponse(EAuthSessionResponse response)
{
    return response == k_EAuthSessionResponseUserNotConnectedToSteam
        || response == k_EAuthSessionResponseAuthTicketCanceled
        || response == k_EAuthSessionResponseAuthTicketInvalidAlreadyUsed
        || response == k_EAuthSessionResponseAuthTicketInvalid;
}

void GetEngineClientName(CBaseClient baseClient, char[] playerName, int maxlen)
{
    playerName[0] = '\0';

    switch (g_iOS)
    {
        case OS_Windows:
        {
            ReadMemoryString(
                view_as<Address>(baseClient) + view_as<Address>(g_iOff_CBaseClient_m_Name),
                playerName,
                maxlen
            );
        }
        case OS_Linux:
        {
            baseClient.GetClientName(playerName, maxlen);
            if (playerName[0] == '\0')
            {
                ReadMemoryString(
                    view_as<Address>(baseClient) + view_as<Address>(g_iOff_CBaseClient_m_Name),
                    playerName,
                    maxlen
                );
            }
        }
    }

    if (playerName[0] == '\0')
    {
        strcopy(playerName, maxlen, "unknown");
    }
}

int FindSourceModClient(CBaseClient baseClient)
{
    Address targetAddress = view_as<Address>(baseClient);

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientConnected(client)
            || IsFakeClient(client)
            || IsClientSourceTV(client)
            || IsClientReplay(client))
        {
            continue;
        }

        CBaseClient candidate = CBaseServer.GetClient(client);
        if (view_as<Address>(candidate) == targetAddress)
        {
            return client;
        }
    }

    return 0;
}

void LogBypass(int client, const char[] originalPlayerName, EAuthSessionResponse response)
{
    char playerName[MAX_NAME_LENGTH];
    char steamId[32];
    char reason[192];
    int userId = 0;

    strcopy(playerName, sizeof(playerName), originalPlayerName);
    steamId[0] = '\0';

    if (client > 0 && client <= MaxClients && IsClientConnected(client))
    {
        GetClientName(client, playerName, sizeof(playerName));
        GetClientAuthId(client, AuthId_Steam2, steamId, sizeof(steamId), false);
        userId = GetClientUserId(client);
    }

    if (playerName[0] == '\0')
    {
        strcopy(playerName, sizeof(playerName), "unknown");
    }

    if (steamId[0] == '\0')
    {
        strcopy(steamId, sizeof(steamId), "unavailable");
    }

    GetAuthResponseReason(response, reason, sizeof(reason));
    SanitizeLogText(playerName, sizeof(playerName));
    SanitizeLogText(steamId, sizeof(steamId));
    SanitizeLogText(reason, sizeof(reason));

    RbsLogonLog(
        "BYPASS",
        "client=\"%s\" userid=%d steamid=\"%s\" response=%d reason=\"%s\".",
        playerName,
        userId,
        steamId,
        view_as<int>(response),
        reason
    );
}

void AnnounceBypass(const char[] originalPlayerName, EAuthSessionResponse response)
{
    char playerName[MAX_NAME_LENGTH];
    char reason[128];

    strcopy(playerName, sizeof(playerName), originalPlayerName);
    SanitizeChatText(playerName, sizeof(playerName));
    GetAuthResponseReason(response, reason, sizeof(reason));

    int responseCode = view_as<int>(response);

    // One concise, fixed-English line, broadcast to every current human player.
    for (int recipient = 1; recipient <= MaxClients; recipient++)
    {
        if (!IsChatRecipient(recipient))
        {
            continue;
        }

        CPrintToChat(
            recipient,
            "%s \x05%s\x01: %s (code %d).",
            CHAT_PREFIX,
            playerName,
            reason,
            responseCode
        );
    }
}

void GetAuthResponseReason(
    EAuthSessionResponse response,
    char[] reason,
    int maxlen
)
{
    switch (response)
    {
        case k_EAuthSessionResponseUserNotConnectedToSteam:
            strcopy(reason, maxlen, "User not connected to Steam");
        case k_EAuthSessionResponseAuthTicketCanceled:
            strcopy(reason, maxlen, "Auth ticket canceled");
        case k_EAuthSessionResponseAuthTicketInvalidAlreadyUsed:
            strcopy(reason, maxlen, "Auth ticket already used");
        case k_EAuthSessionResponseAuthTicketInvalid:
            strcopy(reason, maxlen, "Invalid auth ticket");
        default:
            Format(reason, maxlen, "Steam auth error");
    }
}

bool IsChatRecipient(int client)
{
    return client > 0
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client)
        && !IsClientSourceTV(client)
        && !IsClientReplay(client);
}

void SanitizeLogText(char[] text, int maxlen)
{
    ReplaceString(text, maxlen, "\r", " ");
    ReplaceString(text, maxlen, "\n", " ");
}

void SanitizeChatText(char[] text, int maxlen)
{
    ReplaceString(text, maxlen, "\r", " ");
    ReplaceString(text, maxlen, "\n", " ");
    ReplaceString(text, maxlen, "{", "(");
    ReplaceString(text, maxlen, "}", ")");
}

void RbsLogonLog(const char[] category, const char[] format, any ...)
{
    if (g_sRbsLogonLogPath[0] == '\0')
    {
        BuildPath(Path_SM, g_sRbsLogonLogPath, sizeof(g_sRbsLogonLogPath), RBS_LOGON_LOG_FILE);
    }

    char message[MAX_LOG_MESSAGE];
    VFormat(message, sizeof(message), format, 3);
    SanitizeLogText(message, sizeof(message));
    LogToFileEx(g_sRbsLogonLogPath, "[%s] %s", category, message);
}

void InitGameData()
{
    GameDataWrapper gameData = new GameDataWrapper(GAMEDATA_FILE);

    g_iOS = gameData.OS;
    if (g_iOS == OS_UnknownPlatform)
    {
        SetFailState("Invalid operating system.");
    }

    g_iOff_CBaseClient_m_Name = gameData.GetOffset(OFFSET_NAME);
    gameData.CreateDetourOrFailEx(DETOUR_FUNCTION, DTR_OnValidateAuthTicketResponseHelper_Pre);

    SDKCallParamsWrapper getClientParams[] =
    {
        { SDKType_PlainOldData, SDKPass_Plain }
    };
    SDKCallParamsWrapper getClientReturn = { SDKType_PlainOldData, SDKPass_Plain };
    g_hSDKCall_GetClient = gameData.CreateSDKCallOrFail(
        SDKCall_Server,
        SDKConf_Signature,
        SDKCALL_GETCLIENT,
        getClientParams,
        sizeof(getClientParams),
        true,
        getClientReturn
    );

    if (g_iOS == OS_Linux)
    {
        SDKCallParamsWrapper getClientNameReturn = { SDKType_String, SDKPass_Pointer };
        g_hSDKCall_GetClientName = gameData.CreateSDKCallOrFail(
            SDKCall_Raw,
            SDKConf_Signature,
            SDKCALL_GETCLIENTNAME,
            _,
            _,
            true,
            getClientNameReturn
        );
    }

    SDKCallParamsWrapper isTimingOutReturn = { SDKType_Bool, SDKPass_Plain };
    g_hSDKCall_IsTimingOut = gameData.CreateSDKCallOrFail(
        SDKCall_Raw,
        SDKConf_Virtual,
        SDKCALL_ISTIMINGOUT,
        _,
        _,
        true,
        isTimingOutReturn
    );

    SDKCallParamsWrapper disconnectParams[] =
    {
        { SDKType_String, SDKPass_Pointer }
    };
    g_hSDKCall_Disconnect = gameData.CreateSDKCallOrFail(
        SDKCall_Raw,
        SDKConf_Signature,
        SDKCALL_DISCONNECT,
        disconnectParams,
        sizeof(disconnectParams)
    );

    SDKCallParamsWrapper getNetChannelReturn = { SDKType_PlainOldData, SDKPass_Plain };
    g_hSDKCall_GetNetChannel = gameData.CreateSDKCallOrFail(
        SDKCall_Raw,
        SDKConf_Virtual,
        SDKCALL_GETNETCHANNEL,
        _,
        _,
        true,
        getNetChannelReturn
    );

    delete gameData;
}

// From Left4DHooks' L4D_ReadMemoryString helper.
void ReadMemoryString(Address address, char[] buffer, int size)
{
    int max = size - 1;
    int index = 0;

    for (; index < max; index++)
    {
        buffer[index] = view_as<char>(LoadFromAddress(address + view_as<Address>(index), NumberType_Int8));
        if (buffer[index] == '\0')
        {
            return;
        }
    }

    buffer[index] = '\0';
}

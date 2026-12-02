// RBS LIGHT v0.10.8
// - RBS TAB owns the preference, ClientPrefs cookie, Steam2 StringMap and TAB+F trigger.
// - This plugin reads the shared preference only when the normal flashlight is ON.
// - Missing preference values are treated as OFF.
// - TAB checks membership before changing the preference; Light never checks membership.
// - Preserve owner-only ambient lighting, viewmodel attachment and spectator behavior.
// CHANGELOG:
// 0.10.8 - Light is a phrase-free mechanic only. TAB owns TAB+F, panel,
//         membership checks, preference storage and localized hints.
//         Light only reads extra_light while the flashlight is ON.
// 0.10.7 - Remove PData membership checks and preference-change notification.
//         When flashlight is OFF, remove ambient light without reading TAB.
//         When ON, read extra_light from TAB; missing value means OFF.
// 0.10.6 - Delegate Extra Lights preference storage, cookies, TAB+F input,
//         membership hints and status hints to RBS TAB. Read the shared
//         preference only when the flashlight is on; missing means OFF.
// 0.10.4 - Preserve Extra Lights across map-change disconnect/reconnect cycles using
//         a plugin-lifetime StringMap keyed by the player's unvalidated Steam2 ID.
//         Restore after reconnect; retry identity lookup when it is not ready.
// 0.10.0 - Remove ClientPrefs loading as a requirement for manually changing
//         Extra Lights. Cookie restores the local setting when available.
// 0.9.9 - TAB + F sets Extra Lights to the flashlight's post-command state.
//        F without TAB leaves the saved setting unchanged.
// 0.9.8 - Add PData membership gating and concise Extra Lights ON/OFF hints.
// 0.9.7 - TAB + F toggles the saved extra-light switch; normal F remains active.
// 0.9.5 - Remove player-facing feedback and phrase dependencies.
// 0.9.4 - Add private ClientPrefs cookie; default extra light OFF.

#pragma semicolon 1

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>
#include <l4d2_rbs_tab>

#pragma newdecls required

#define PLUGIN_VERSION "0.10.8"

#define EF_DIMLIGHT 0x004
#define EF_NODRAW   0x020

#define AMBIENT_COLOUR "95 75 50"
#define AMBIENT_BRIGHTNESS "2"
#define AMBIENT_LIGHT_SIZE 225.0

public Plugin myinfo =
{
	name = "l4d2_rbs_light",
	author = "ribs",
	description = "Extra ambient light mechanic driven by RBS TAB preferences",
	version = PLUGIN_VERSION,
	url = "-"
};

int g_AmbientLightOwner[2048 + 1];
int g_Spec[MAXPLAYERS + 1];


enum struct FlashLightData
{
	int m_client;
	int m_ambientLightRef;
	int m_ambientLastActiveWeaponRef;

	void DoLighting()
	{
		this.SetupAmbientLight(this.m_client);
	}

	bool MakeAmbientLight()
	{
		if (this.AmbientLightIsValid())
		{
			return true;
		}

		this.m_ambientLightRef = CreateEntityByName("light_dynamic");
		if (this.m_ambientLightRef == -1)
		{
			return false;
		}

		DispatchKeyValue(this.m_ambientLightRef, "brightness", AMBIENT_BRIGHTNESS);
		DispatchKeyValueFloat(this.m_ambientLightRef, "distance", AMBIENT_LIGHT_SIZE);
		DispatchKeyValue(this.m_ambientLightRef, "style", "-1");
		DispatchKeyValue(this.m_ambientLightRef, "_light", AMBIENT_COLOUR);
		DispatchKeyValue(this.m_ambientLightRef, "spawnflags", "0");

		DispatchSpawn(this.m_ambientLightRef);
		AcceptEntityInput(this.m_ambientLightRef, "TurnOn");
		SetNoLOSBlock(this.m_ambientLightRef);

		g_AmbientLightOwner[this.m_ambientLightRef] = this.m_client;
		this.m_ambientLightRef = EntIndexToEntRef(this.m_ambientLightRef);
		SDKHook(this.m_ambientLightRef, SDKHook_SetTransmit, HideAmbientLightFromOthers);
		return true;
	}

	void SetupAmbientLight(int clientToCheck)
	{
		// TAB performs membership checks when the preference is changed.
		// This plugin only follows flashlight state and reads the preference
		// while the normal flashlight is ON.
		if (!IsRealInGameClient(this.m_client))
		{
			this.DeleteAmbientLight();
			return;
		}

		int viewModel = GetEntPropEnt(clientToCheck, Prop_Send, "m_hViewModel");
		if (viewModel == -1)
		{
			this.DeleteAmbientLight();
			return;
		}

		int iFlags = GetEntProp(viewModel, Prop_Data, "m_fEffects");
		if (iFlags & EF_NODRAW)
		{
			this.DeleteAmbientLight();
			return;
		}

		iFlags = GetEntProp(clientToCheck, Prop_Data, "m_fEffects");
		if (iFlags & EF_DIMLIGHT)
		{
			if (!IsExtraLightPreferenceEnabled(this.m_client))
			{
				this.DeleteAmbientLight();
				return;
			}

			if (this.MakeAmbientLight())
			{
				int weaponRef = GetEntPropEnt(clientToCheck, Prop_Data, "m_hActiveWeapon");
				if (weaponRef != INVALID_ENT_REFERENCE)
				{
					weaponRef = EntIndexToEntRef(weaponRef);
				}

				if (this.m_ambientLastActiveWeaponRef != weaponRef)
				{
					this.m_ambientLastActiveWeaponRef = weaponRef;

					// Follow the existing view model without creating or moving
					// any additional directional flashlight beam.
					SetVariantString("!activator");
					AcceptEntityInput(this.m_ambientLightRef, "SetParent", viewModel);

					// Zero local offset: no forward flashlight-position adjustment.
					TeleportEntity(this.m_ambientLightRef, view_as<float>({0.0, 0.0, 0.0}), NULL_VECTOR, NULL_VECTOR);
				}
			}
		}
		else
		{
			this.DeleteAmbientLight();
		}
	}

	void DeleteAmbientLight()
	{
		this.m_ambientLastActiveWeaponRef = INVALID_ENT_REFERENCE;

		if (this.AmbientLightIsValid())
		{
			RemoveEntity(this.m_ambientLightRef);
		}
	}

	bool AmbientLightIsValid()
	{
		return IsValidEntRef(this.m_ambientLightRef);
	}
}

FlashLightData g_FlashLightData[MAXPLAYERS + 1];

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	MarkNativeAsOptional("RBS_TAB_GetPreference");
	return APLRes_Success;
}

public void OnPluginStart()
{
	CreateConVar("l4d2_rbs_light_version", PLUGIN_VERSION, "", FCVAR_NOTIFY | FCVAR_DONTRECORD);

	for (int i = 1; i <= MAXPLAYERS; ++i)
	{
		g_FlashLightData[i].m_client = i;
	}

	for (int i = 1; i <= MaxClients; ++i)
	{
		if (IsRealInGameClient(i))
		{
			OnClientPutInServer(i);
		}
	}
}

public void OnPluginEnd()
{
	for (int i = 1; i <= MAXPLAYERS; ++i)
	{
		g_FlashLightData[i].DeleteAmbientLight();
	}
}

public void OnClientPutInServer(int client)
{
	if (!IsRealInGameClient(client))
	{
		return;
	}

	SDKHook(client, SDKHook_PreThinkPost, DoLightStuff);
}

public void OnClientDisconnect(int client)
{
	g_FlashLightData[client].DeleteAmbientLight();
}

bool IsRealInGameClient(int client)
{
	return client > 0 && client <= MaxClients
		&& IsClientInGame(client) && !IsFakeClient(client);
}

bool IsExtraLightPreferenceEnabled(int client)
{
	if (GetFeatureStatus(FeatureType_Native, "RBS_TAB_GetPreference") != FeatureStatus_Available)
	{
		return false;
	}

	char value[16];
	if (!RBS_TAB_GetPreference(client, "extra_light", value, sizeof(value)))
	{
		return false;
	}

	return StrEqual(value, "1");
}

public void DoLightStuff(int client)
{
	int team = GetClientTeam(client);
	bool alive = IsPlayerAlive(client);

	if (alive && (team == 2 || team == 4))
	{
		g_FlashLightData[client].DoLighting();
		return;
	}

	g_Spec[client] = -1;
	if (alive || IsFakeClient(client) || GetEntProp(client, Prop_Send, "m_iObserverMode") != 4)
	{
		g_FlashLightData[client].DeleteAmbientLight();
		return;
	}

	g_Spec[client] = GetEntPropEnt(client, Prop_Send, "m_hObserverTarget");
	if (g_Spec[client] != -1)
	{
		g_FlashLightData[client].SetupAmbientLight(g_Spec[client]);
	}
	else
	{
		g_FlashLightData[client].DeleteAmbientLight();
	}
}

public Action HideAmbientLightFromOthers(int entity, int client)
{
	if (g_AmbientLightOwner[entity] == client)
	{
		return Plugin_Continue;
	}

	return Plugin_Handled;
}

stock bool IsValidEntRef(int iEntRef)
{
	return (iEntRef != 0 && EntRefToEntIndex(iEntRef) != INVALID_ENT_REFERENCE);
}

#define EFL_DONTBLOCKLOS (1 << 25)
stock void SetNoLOSBlock(int iEntity)
{
	int iFlags = GetEntProp(iEntity, Prop_Data, "m_iEFlags");
	iFlags |= EFL_DONTBLOCKLOS;
	SetEntProp(iEntity, Prop_Data, "m_iEFlags", iFlags);
}

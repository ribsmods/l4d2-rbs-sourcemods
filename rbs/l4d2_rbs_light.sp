/*  
*    Copyright (C) 2021  LuxLuma
*
*    This program is free software: you can redistribute it and/or modify
*    it under the terms of the GNU General Public License as published by
*    the Free Software Foundation, either version 3 of the License, or
*    (at your option) any later version.
*
*    This program is distributed in the hope that it will be useful,
*    but WITHOUT ANY WARRANTY; without even the implied warranty of
*    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
*    GNU General Public License for more details.
*
*    You should have received a copy of the GNU General Public License
*    along with this program.  If not, see <https://www.gnu.org/licenses/>.
*/

#pragma semicolon 1

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>

#pragma newdecls required

#define PLUGIN_VERSION "0.9.3"

#define EF_DIMLIGHT 0x004
#define EF_NODRAW   0x020

#define AMBIENT_COLOUR "95 75 50"
#define AMBIENT_BRIGHTNESS "2"
#define AMBIENT_LIGHT_SIZE 225.0

public Plugin myinfo =
{
	name = "l4d2_rbs_light",
	author = "Lux, modified by ribs",
	description = "Owner-only ambient room illumination while the flashlight is on",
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
		// Bots do not need an owner-only client light.
		if (IsFakeClient(this.m_client))
		{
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

public void OnPluginStart()
{
	CreateConVar("l4d2_rbs_light_version", PLUGIN_VERSION, "", FCVAR_NOTIFY | FCVAR_DONTRECORD);

	for (int i = 1; i <= MAXPLAYERS; ++i)
	{
		g_FlashLightData[i].m_client = i;
	}

	for (int i = 1; i <= MaxClients; ++i)
	{
		if (IsClientInGame(i))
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
	SDKHook(client, SDKHook_PreThinkPost, DoLightStuff);
}

public void OnClientDisconnect(int client)
{
	g_FlashLightData[client].DeleteAmbientLight();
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

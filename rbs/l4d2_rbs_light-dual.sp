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

#define PLUGIN_VERSION "0.9.13"

#define EF_DIMLIGHT 0x004
#define EF_NODRAW   0x020

// Private first-person ambient light.
// This restores the original owner-only surround illumination.
#define AMBIENT_COLOUR "95 75 50"
#define AMBIENT_BRIGHTNESS "2"
#define AMBIENT_LIGHT_SIZE 225.0

// Shared directional cone: previous working intensity, distance and cone settings.
// Only the colour temperature is shifted from warm amber toward neutral-cool white.
#define SHARED_LIGHT_COLOUR "78 80 86"
#define SHARED_LIGHT_BRIGHTNESS "2"
#define SHARED_LIGHT_DISTANCE 550.0
#define SHARED_LIGHT_INNER_CONE "5"
#define SHARED_LIGHT_OUTER_CONE "42"
#define SHARED_LIGHT_SPOT_RADIUS 220.0
#define SHARED_LIGHT_SPAWNFLAGS "0"

public Plugin myinfo =
{
	name = "l4d2_rbs_light",
	author = "ribs",
	description = "lights",
	version = PLUGIN_VERSION,
	url = "-"
};

int g_AmbientLightOwner[2048 + 1];
int g_SharedLightOwner[2048 + 1];
int g_Spec[MAXPLAYERS + 1];

enum struct FlashLightData
{
	int m_client;
	int m_ambientLightRef;
	int m_ambientLastActiveWeaponRef;
	int m_sharedLightRef;

	void DoLighting()
	{
		// The owner gets the original private ambient surround effect.
		this.SetupAmbientLight(this.m_client);

		// Everyone else gets the earlier working eye-position directional cone.
		this.SetupSharedLight();
	}

	bool MakeAmbientLight()
	{
		if (this.AmbientLightIsValid())
		{
			return true;
		}

		int entity = CreateEntityByName("light_dynamic");
		if (entity == -1)
		{
			return false;
		}

		DispatchKeyValue(entity, "brightness", AMBIENT_BRIGHTNESS);
		DispatchKeyValueFloat(entity, "distance", AMBIENT_LIGHT_SIZE);
		DispatchKeyValue(entity, "style", "-1");
		DispatchKeyValue(entity, "_light", AMBIENT_COLOUR);
		DispatchKeyValue(entity, "spawnflags", "0");

		DispatchSpawn(entity);
		AcceptEntityInput(entity, "TurnOn");
		SetNoLOSBlock(entity);

		g_AmbientLightOwner[entity] = this.m_client;
		SDKHook(entity, SDKHook_SetTransmit, HideAmbientLightFromOthers);
		this.m_ambientLightRef = EntIndexToEntRef(entity);

		return true;
	}

		bool MakeSharedLight()
	{
		if (this.SharedLightIsValid())
		{
			return true;
		}

		int entity = CreateEntityByName("light_dynamic");
		if (entity == -1)
		{
			return false;
		}

		// Restore the earlier working shared cone. It uses the same eye-position
		// transform as the stock flashlight, with the softened cone settings.
		DispatchKeyValue(entity, "brightness", SHARED_LIGHT_BRIGHTNESS);
		DispatchKeyValueFloat(entity, "distance", SHARED_LIGHT_DISTANCE);
		DispatchKeyValue(entity, "_inner_cone", SHARED_LIGHT_INNER_CONE);
		DispatchKeyValue(entity, "_cone", SHARED_LIGHT_OUTER_CONE);
		DispatchKeyValueFloat(entity, "spotlight_radius", SHARED_LIGHT_SPOT_RADIUS);
		DispatchKeyValue(entity, "style", "-1");
		DispatchKeyValue(entity, "_light", SHARED_LIGHT_COLOUR);
		DispatchKeyValue(entity, "spawnflags", SHARED_LIGHT_SPAWNFLAGS);

		DispatchSpawn(entity);
		AcceptEntityInput(entity, "TurnOn");
		SetNoLOSBlock(entity);

		g_SharedLightOwner[entity] = this.m_client;
		SDKHook(entity, SDKHook_SetTransmit, HideSharedLightFromOwner);
		this.m_sharedLightRef = EntIndexToEntRef(entity);

		return true;
	}

	void SetupAmbientLight(int clientToCheck)
	{
		// The private first-person surround effect is for human clients.
		if (!IsClientInGame(clientToCheck) || IsFakeClient(this.m_client))
		{
			return;
		}

		int viewModel = GetEntPropEnt(clientToCheck, Prop_Send, "m_hViewModel");
		if (viewModel == -1 || !IsValidEntity(viewModel))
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

					int ambientLight = EntRefToEntIndex(this.m_ambientLightRef);
					if (ambientLight != INVALID_ENT_REFERENCE)
					{
						// Preserve the original viewmodel-parented ambient effect.
						SetVariantString("!activator");
						AcceptEntityInput(ambientLight, "SetParent", viewModel);
						TeleportEntity(ambientLight, view_as<float>({0.0, 0.0, 0.0}), NULL_VECTOR, NULL_VECTOR);
					}
				}
			}
		}
		else
		{
			this.DeleteAmbientLight();
		}
	}

		void SetupSharedLight()
	{
		int client = this.m_client;

		if (!IsClientInGame(client) || !IsPlayerAlive(client))
		{
			this.DeleteSharedLight();
			return;
		}

		int team = GetClientTeam(client);
		if (team != 2 && team != 4)
		{
			this.DeleteSharedLight();
			return;
		}

		int viewModel = GetEntPropEnt(client, Prop_Send, "m_hViewModel");
		if (viewModel == -1 || !IsValidEntity(viewModel))
		{
			this.DeleteSharedLight();
			return;
		}

		int iFlags = GetEntProp(viewModel, Prop_Data, "m_fEffects");
		if (iFlags & EF_NODRAW)
		{
			this.DeleteSharedLight();
			return;
		}

		iFlags = GetEntProp(client, Prop_Data, "m_fEffects");
		if (!(iFlags & EF_DIMLIGHT))
		{
			this.DeleteSharedLight();
			return;
		}

		if (!this.MakeSharedLight())
		{
			return;
		}

		float vecPos[3];
		float vecAng[3];

		// Use the last working shared-cone transform: stock eye position and
		// eye angles, with no weapon attachment or forward offset.
		GetClientEyePosition(client, vecPos);
		GetClientEyeAngles(client, vecAng);

		int sharedLight = EntRefToEntIndex(this.m_sharedLightRef);
		if (sharedLight != INVALID_ENT_REFERENCE)
		{
			TeleportEntity(sharedLight, vecPos, vecAng, NULL_VECTOR);
		}
	}

	void DeleteAmbientLight()
	{
		this.m_ambientLastActiveWeaponRef = INVALID_ENT_REFERENCE;

		if (this.AmbientLightIsValid())
		{
			int entity = EntRefToEntIndex(this.m_ambientLightRef);
			if (entity != INVALID_ENT_REFERENCE)
			{
				RemoveEntity(entity);
			}
		}

		this.m_ambientLightRef = 0;
	}

	void DeleteSharedLight()
	{
		if (this.SharedLightIsValid())
		{
			int entity = EntRefToEntIndex(this.m_sharedLightRef);
			if (entity != INVALID_ENT_REFERENCE)
			{
				RemoveEntity(entity);
			}
		}

		this.m_sharedLightRef = 0;
	}

	bool AmbientLightIsValid()
	{
		return IsValidEntRef(this.m_ambientLightRef);
	}

	bool SharedLightIsValid()
	{
		return IsValidEntRef(this.m_sharedLightRef);
	}

	void DeleteAllLights()
	{
		this.DeleteAmbientLight();
		this.DeleteSharedLight();
	}
}

FlashLightData g_FlashLightData[MAXPLAYERS + 1];

public void OnPluginStart()
{
	CreateConVar("l4d2_rbs_light_version", PLUGIN_VERSION, "", FCVAR_NOTIFY | FCVAR_DONTRECORD);

	for (int i = 1; i <= MAXPLAYERS; ++i)
	{
		g_FlashLightData[i].m_client = i;
		g_Spec[i] = -1;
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
		g_FlashLightData[i].DeleteAllLights();
	}
}

public void OnClientPutInServer(int client)
{
	g_Spec[client] = -1;
	SDKHook(client, SDKHook_PreThinkPost, DoLightStuff);
}

public void OnClientDisconnect(int client)
{
	g_FlashLightData[client].DeleteAllLights();
	g_Spec[client] = -1;
}

public void DoLightStuff(int client)
{
	int team = GetClientTeam(client);
	bool alive = IsPlayerAlive(client);

	g_Spec[client] = -1;

	if (alive && (team == 2 || team == 4))
	{
		g_FlashLightData[client].DoLighting();
		return;
	}

	// Spectators do not own a shared light. In-eye spectators get the
	// private ambient light attached to the target's first-person viewmodel.
	g_FlashLightData[client].DeleteSharedLight();

	if (alive || IsFakeClient(client) || GetEntProp(client, Prop_Send, "m_iObserverMode") != 4)
	{
		g_FlashLightData[client].DeleteAmbientLight();
		return;
	}

	g_Spec[client] = GetEntPropEnt(client, Prop_Send, "m_hObserverTarget");
	if (g_Spec[client] != -1 && IsClientInGame(g_Spec[client]))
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

public Action HideSharedLightFromOwner(int entity, int client)
{
	int owner = g_SharedLightOwner[entity];

	// The owner uses their original private ambient light instead.
	// In-eye spectators also receive the target's private ambient view light.
	if (owner == client || g_Spec[client] == owner)
	{
		return Plugin_Handled;
	}

	// Every other connected client receives the model-only directional cone.
	return Plugin_Continue;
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

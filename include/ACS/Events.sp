/*======================================================================================
#################                     E V E N T S                      #################
======================================================================================*/

void SetUpEvents()
{
    // Hook the game events
	HookEvent("round_start", Event_RoundStart);
	HookEvent("player_left_start_area", Event_PlayerLeftStartArea);
	HookEvent("round_end", Event_RoundEnd);
	HookEvent("finale_win", Event_FinaleWin);
	HookEvent("player_disconnect", Event_PlayerDisconnect);

	// This one is important. It is used to intercept the end of game vote panel
	// as well as capture when the map should be switched for all the game modes other
	// than Coop and Survival.
	// https://wiki.alliedmods.net/User_messages was very helpful here
	HookUserMessage(GetUserMessageId("PZEndGamePanelMsg"), OnPZEndGamePanelMsg, true);
	// Hook the Return to Lobby events
}

public void OnMapStart()
{
	//Execute config file
	char strFileName[64];
	Format(strFileName, sizeof(strFileName), "Automatic_Campaign_Switcher_%s", PLUGIN_VERSION);
	AutoExecConfig(true, strFileName);

	// Check if the Maps List File has changed, if so reload it into the Map List Array
	bool bMapListChanged = false;
	int iNewMapListFileTimeStamp = GetACSMapListFileTimeStampValue();
	if (iNewMapListFileTimeStamp > 0 && 
		iNewMapListFileTimeStamp > g_iUsedMapListFileModifiedTimeStamp)
	{
		SetupMapListArrayFromFile();
		bMapListChanged = true;
	}
	
	// Set the game mode
	bool bGameModeChanged = FindGameMode();

	// If the game mode or map list has changed, adjust the index range to match
	// the game mode so that other functions know which maps to look at.
	if (bGameModeChanged == true || bMapListChanged == true)
		SetCurrentMapIndexRangeForCurrentGameMode();
	
	// Precache models (This fixes missing Witch model on "The Passing")
	if(IsModelPrecached("models/infected/witch.mdl") == false)
		PrecacheModel("models/infected/witch.mdl");
	if(IsModelPrecached("models/infected/witch_bride.mdl") == false)
		PrecacheModel("models/infected/witch_bride.mdl");

	// Precache sounds
	PrecacheSound(SOUND_NEW_VOTE_START);
	PrecacheSound(SOUND_NEW_VOTE_WINNER);
	
	g_iRoundEndCounter = 0;			//Reset the round end counter on every map start
	g_bCanIncrementRoundEndCounter = true;
	g_iCoopFinaleFailureCount = 0;	//Reset the amount of Survivor failures
	g_bFinaleWon = false;			//Reset the finale won variable
	ResetAllVotes();				//Reset every player's vote
	ACSDebug("OnMapStart: gamemode=%d, mapRange=%d-%d, votingEnabled=%d, votingAdMode=%d", g_iGameMode, g_iMapsIndexStartForCurrentGameMode, g_iMapsIndexEndForCurrentGameMode, g_bVotingEnabled, g_iVotingAdDisplayMode);
}

public void OnMapEnd()
{
	// Timers with TIMER_FLAG_NO_MAPCHANGE are killed by SourceMod on map change.
	// Clear the saved handles so the next map never tries to kill stale timers.
	for(int iClient = 1; iClient <= MaxClients; iClient++)
		g_hVotePanelRetryTimer[iClient] = INVALID_HANDLE;

	g_hVoteAdTimer = INVALID_HANDLE;
	ACSDebug("OnMapEnd: cleared vote timers");
}

public void OnClientDisconnect(int iClient)
{
	ACSDebug("OnClientDisconnect: client=%d voted=%d vote=%d shownAd=%d", iClient, g_bClientVoted[iClient], g_iClientVote[iClient], g_bClientShownVoteAd[iClient]);
	CancelVotePanelRetryTimer(iClient);

	bool bClientHadVote = g_bClientVoted[iClient] && g_iClientVote[iClient] >= 0;
	g_bClientVoted[iClient] = false;
	g_iClientVote[iClient] = -1;
	g_bClientShownVoteAd[iClient] = false;

	if(bClientHadVote == true)
		SetTheCurrentVoteWinner();
}

//Client has passed admin checks. This catches players who were not ready when round_start fired.
public void OnClientPostAdminCheck(int iClient)
{
	if(iClient < 1 || iClient > MaxClients || IsFakeClient(iClient) == true)
		return;

	if(g_bVotingEnabled == false || OnFinaleOrScavengeOrSurvivalMap() == false)
	{
		ACSDebug("OnClientPostAdminCheck: %N ready, not scheduling vote panel check. votingEnabled=%d finale/scavenge/survival=%d", iClient, g_bVotingEnabled, OnFinaleOrScavengeOrSurvivalMap());
		return;
	}

	ACSDebug("OnClientPostAdminCheck: %N ready, scheduling vote panel check in %.1f seconds", iClient, VOTE_PANEL_LATE_CLIENT_DELAY);
	CreateTimer(VOTE_PANEL_LATE_CLIENT_DELAY, Timer_DisplayVoteAdToClient, GetClientUserId(iClient), TIMER_FLAG_NO_MAPCHANGE);
}

//Event fired when a round starts. This makes the ACS vote panel appear while players are still in the safehouse.
public Action Event_RoundStart(Handle hEvent, const char[] strName, bool bDontBroadcast)
{
	ACSDebug("Event_RoundStart: scheduling safehouse vote prompt. votingEnabled=%d finale/scavenge/survival=%d delay=%.2f", g_bVotingEnabled, OnFinaleOrScavengeOrSurvivalMap(), g_fVotingAdDelayTime);
	ScheduleVoteAdToAll(g_fVotingAdDelayTime, "round_start/safehouse");

	return Plugin_Continue;
}

//Event fired when the Survivors leave the start area
public Action Event_PlayerLeftStartArea(Handle hEvent, const char[] strName, bool bDontBroadcast)
{
	ACSDebug("Event_PlayerLeftStartArea: fallback vote prompt. votingEnabled=%d finale/scavenge/survival=%d", g_bVotingEnabled, OnFinaleOrScavengeOrSurvivalMap());
	ScheduleVoteAdToAll(0.1, "player_left_start_area/fallback");
	
	return Plugin_Continue;
}

//Event fired when the Round Ends
public Action Event_RoundEnd(Handle hEvent, const char[] strName, bool bDontBroadcast)
{
	//Check to see if on a finale map, if so change to the next campaign after two rounds
	switch (g_iGameMode)
	{
		//If in Coop and on a finale, check to see if the survivors have lost the max amount of times
		case GAMEMODE_COOP:
		{
			if (OnFinaleOrScavengeOrSurvivalMap() == true &&
				g_iMaxCoopFinaleFailures > 0 && 
				g_bFinaleWon == false &&
				++g_iCoopFinaleFailureCount >= g_iMaxCoopFinaleFailures)
				ChangeMapIfNeeded();
		}
		//If in Survival, check to see if round ends have reached the max amount of times
		case GAMEMODE_SURVIVAL:
		{
			// This uses round end counter to check the rounds
			// This can be fired multiple times, and this function helps handle that
			if (g_bSurvivalMapSwitchEnabled == true && IncrementRoundEndCounter() >= 2)	
				ChangeMapIfNeeded();
		}
	}
	return Plugin_Continue;
}

//Event fired when a finale is won
public Action Event_FinaleWin(Handle hEvent, const char[] strName, bool bDontBroadcast)
{
	g_bFinaleWon = true;	//This is used so that the finale does not switch twice if this event
							//happens to land on a max failure count as well as this
	
	//Change to the next campaign
	if(g_iGameMode == GAMEMODE_COOP)
		ChangeMapIfNeeded();
	
	return Plugin_Continue;
}

//Event fired when a player disconnects from the server
public Action Event_PlayerDisconnect(Handle hEvent, const char[] strName, bool bDontBroadcast)
{
	int iClient = GetClientOfUserId(GetEventInt(hEvent, "userid"));
	
	if(iClient	< 1)
		return Plugin_Continue;

	ACSDebug("Event_PlayerDisconnect: client=%d voted=%d vote=%d shownAd=%d", iClient, g_bClientVoted[iClient], g_iClientVote[iClient], g_bClientShownVoteAd[iClient]);
	CancelVotePanelRetryTimer(iClient);
	
	// Reset the client's votes.
	bool bClientHadVote = g_bClientVoted[iClient] && g_iClientVote[iClient] >= 0;
	g_bClientVoted[iClient] = false;
	g_iClientVote[iClient] = -1;

	// Check to see if there is a new vote winner only if this client had a real vote.
	if(bClientHadVote == true)
		SetTheCurrentVoteWinner();

	return Plugin_Continue;
}


// This event is responsible for most of the map transitions in every game mode except 
// for Coop and Survival where it is not triggered because they can continue forever.
// It also intercepts the vote to play with the team again or return to lobby
public Action OnPZEndGamePanelMsg(UserMsg msg_id, Handle bf, const int[] players, int playersNum, bool reliable, bool init)
{
	// ACS recently changed the map, ignore duplicate transition message
	if (g_bStopACSChangeMap == true)
		return Plugin_Continue;

	// Try ACS map handling
	if (ChangeMapIfNeeded())
	{
		// ACS handled the transition, block Valve default handling
		return Plugin_Handled;
	}

	// ACS did nothing, give control back to Valve
	return Plugin_Continue;
}
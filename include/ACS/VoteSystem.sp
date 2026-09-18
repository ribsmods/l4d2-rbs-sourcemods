/*======================================================================================
#################              V O T I N G   S Y S T E M               #################
======================================================================================*/

/*======================================================================================
###############                   V O T E   M E N U                       ##############
======================================================================================*/

#define VOTE_OPTION_DONT_CARE            -1
#define VOTE_OPTION_RANDOM               -2

// Stock campaign order shown after "I Don't Care" and "Random".
// L4D2 campaigns are listed in reverse release/rotation order first,
// followed by the L4D1 campaigns in reverse order.
char g_strCampaignVoteOrder[][] =
{
	"c14m1_junkyard",       // The Last Stand
	"c13m1_alpinecreek",    // Cold Stream
	"c5m1_waterfront",      // The Parish
	"c4m1_milltown_a",      // Hard Rain
	"c3m1_plankcountry",    // Swamp Fever
	"c2m1_highway",         // Dark Carnival
	"c6m1_riverbank",       // The Passing
	"c1m1_hotel",           // Dead Center
	"c7m1_docks",           // The Sacrifice
	"c12m1_hilltop",        // Blood Harvest
	"c11m1_greenhouse",     // Dead Air
	"c10m1_caves",          // Death Toll
	"c9m1_alleys",          // Crash Course
	"c8m1_apartment"        // No Mercy
};

// Schedule the first vote advertisement/panel for all eligible players.
void ScheduleVoteAdToAll(float fDelay, const char[] strReason)
{
	if (g_bVotingEnabled == false)
	{
		ACSDebug("ScheduleVoteAdToAll skipped: voting disabled. reason=%s", strReason);
		return;
	}

	if (OnFinaleOrScavengeOrSurvivalMap() == false)
	{
		ACSDebug("ScheduleVoteAdToAll skipped: not finale/scavenge/survival. reason=%s gamemode=%d", strReason, g_iGameMode);
		return;
	}

	if (g_hVoteAdTimer != INVALID_HANDLE)
	{
		ACSDebug("ScheduleVoteAdToAll skipped: existing vote ad timer already active. reason=%s", strReason);
		return;
	}

	if (fDelay < 0.1)
		fDelay = 0.1;

	g_hVoteAdTimer = CreateTimer(fDelay, Timer_DisplayVoteAdToAll, _, TIMER_FLAG_NO_MAPCHANGE);
	ACSDebug("ScheduleVoteAdToAll: scheduled vote ad in %.2f seconds. reason=%s", fDelay, strReason);
}

// Timer to show the menu to one player if they have not voted yet.
public Action Timer_DisplayVoteAdToClient(Handle timer, int iUserId)
{
	int iClient = GetClientOfUserId(iUserId);

	if (g_bVotingEnabled == false || OnFinaleOrScavengeOrSurvivalMap() == false)
	{
		ACSDebug("Timer_DisplayVoteAdToClient stopped: votingEnabled=%d finale/scavenge/survival=%d userid=%d", g_bVotingEnabled, OnFinaleOrScavengeOrSurvivalMap(), iUserId);
		return Plugin_Stop;
	}

	if (ClientCanReceiveVoteMenu(iClient) == false)
	{
		ACSDebug("Timer_DisplayVoteAdToClient stopped: client from userid %d cannot receive menu", iUserId);
		return Plugin_Stop;
	}

	ShowVoteAdToClientIfNeeded(iClient, "late-client-check");
	return Plugin_Stop;
}

// Timer to show the menu to the players if they have not voted yet.
public Action Timer_DisplayVoteAdToAll(Handle timer, int iData)
{
	if (g_hVoteAdTimer == timer)
		g_hVoteAdTimer = INVALID_HANDLE;

	if (g_bVotingEnabled == false || OnFinaleOrScavengeOrSurvivalMap() == false)
	{
		ACSDebug("Timer_DisplayVoteAdToAll stopped: votingEnabled=%d finale/scavenge/survival=%d", g_bVotingEnabled, OnFinaleOrScavengeOrSurvivalMap());
		return Plugin_Stop;
	}

	ACSDebug("Timer_DisplayVoteAdToAll fired: displayMode=%d", g_iVotingAdDisplayMode);
	
	// Loop through each player and show them the ACS advertisement based on the display mode
	for (int iClient = 1; iClient <= MaxClients; iClient++)
		ShowVoteAdToClientIfNeeded(iClient, "all-players-timer");
	
	return Plugin_Stop;
}

// Show the voting advertisement/panel to a single client if they still need it.
void ShowVoteAdToClientIfNeeded(int iClient, const char[] strReason)
{
	if (iClient < 1 || iClient > MaxClients)
		return;

	if (g_bVotingEnabled == false || OnFinaleOrScavengeOrSurvivalMap() == false)
	{
		ACSDebug("ShowVoteAdToClientIfNeeded skipped: client=%d votingEnabled=%d finale/scavenge/survival=%d reason=%s", iClient, g_bVotingEnabled, OnFinaleOrScavengeOrSurvivalMap(), strReason);
		return;
	}

	if (g_bClientShownVoteAd[iClient] == true || g_bClientVoted[iClient] == true)
	{
		ACSDebug("ShowVoteAdToClientIfNeeded skipped: client=%d shownAd=%d voted=%d reason=%s", iClient, g_bClientShownVoteAd[iClient], g_bClientVoted[iClient], strReason);
		return;
	}

	if (IsClientInGame(iClient) == false || IsFakeClient(iClient) == true)
	{
		ACSDebug("ShowVoteAdToClientIfNeeded skipped: client=%d inGame=%d fake=%d reason=%s", iClient, IsClientInGame(iClient), (iClient >= 1 && iClient <= MaxClients && IsClientInGame(iClient)) ? IsFakeClient(iClient) : false, strReason);
		return;
	}

	if (g_iVotingAdDisplayMode == DISPLAY_MODE_DISABLED)
	{
		ACSDebug("ShowVoteAdToClientIfNeeded skipped for %N: voting ad mode disabled. reason=%s", iClient, strReason);
		return;
	}

	ACSDebug("ShowVoteAdToClientIfNeeded: showing vote ad to %N. mode=%d reason=%s", iClient, g_iVotingAdDisplayMode, strReason);

	switch(g_iVotingAdDisplayMode)
	{
		case DISPLAY_MODE_MENU: VoteMenuDraw(iClient);
		case DISPLAY_MODE_HINT: PrintHintText(iClient, "To vote for the next map, type: !mapvote\nTo see all the votes, type: !mapvotes");
		case DISPLAY_MODE_CHAT: PrintToChat(iClient, "\x03[ACS] \x05To vote for the next map, type: \x04!mapvote\n           \x05To see all the votes, type: \x04!mapvotes");
	}
	
	g_bClientShownVoteAd[iClient] = true;
}

// Draw the menu for voting
public Action VoteMenuDraw(int iClient)
{
	if (iClient < 1 || 
		IsClientInGame(iClient) == false ||
		IsFakeClient(iClient) == true)
	{
		ACSDebug("VoteMenuDraw blocked: client=%d inGame=%d", iClient, (iClient >= 1 && iClient <= MaxClients) ? IsClientInGame(iClient) : false);
		return Plugin_Handled;
	}

	if (g_bVotingEnabled == false || OnFinaleOrScavengeOrSurvivalMap() == false)
	{
		ACSDebug("VoteMenuDraw blocked for %N: votingEnabled=%d finale/scavenge/survival=%d", iClient, g_bVotingEnabled, OnFinaleOrScavengeOrSurvivalMap());
		PrintToChat(iClient, "\x03[ACS] \x05Voting is only enabled on a Scavenge, Survival, or Finale maps.");
		return Plugin_Handled;
	}
	
	if (CurrentMapIndexRangeValid() == false)
	{
		ACSDebug("VoteMenuDraw blocked for %N: invalid map range start=%d end=%d", iClient, g_iMapsIndexStartForCurrentGameMode, g_iMapsIndexEndForCurrentGameMode);
		PrintToChat(iClient, "\x03[ACS] \x05No ACS map list entries are available for the current game mode.");
		return Plugin_Handled;
	}

	// Create the menu
	Menu menu = CreateMenu(VoteMenuHandler);
	
	// Keep the first two choices fixed. Store real vote values in the menu item info
	// field so the handler never has to guess from the visible menu position.
	AddMenuItem(menu, "-1", "I Don't Care");
	AddMenuItem(menu, "-2", "Random");
	
	// Set the wording to be more accurate based on game mode
	if(g_iGameMode == GAMEMODE_COOP || g_iGameMode == GAMEMODE_VERSUS)
		SetMenuTitle(menu, "Vote for the next campaign\n ");
	else
		SetMenuTitle(menu, "Vote for the next map\n ");

	int iCurrentMapIndex = FindCurrentMapIndex();
	int iVoteOptionCount = 0;

	// Campaign menus use the requested order: reverse L4D2 campaigns, then reverse
	// L4D1 campaigns. Other modes keep their configured map-list order.
	if(g_iGameMode == GAMEMODE_COOP || g_iGameMode == GAMEMODE_VERSUS)
		iVoteOptionCount = AddCampaignVoteOptions(menu, iCurrentMapIndex);
	else
		iVoteOptionCount = AddConfiguredVoteOptions(menu, iCurrentMapIndex);

	if(iVoteOptionCount == 0)
	{
		delete menu;
		PrintToChat(iClient, "\x03[ACS] \x05No other ACS campaign/map entries are available to vote for.");
		ACSDebug("VoteMenuDraw blocked for %N: no vote options after hiding current map index=%d", iClient, iCurrentMapIndex);
		return Plugin_Handled;
	}
	
	// Add an exit button
	SetMenuExitButton(menu, true);
	
	// And finally, show the menu to the client. If the menu display fails,
	// delete the menu here because MenuAction_End will not be called.
	bool bMenuDisplayed = DisplayMenu(menu, iClient, MENU_TIME_FOREVER);
	if(bMenuDisplayed == false)
	{
		delete menu;
		PrintToServer("[ACS] Failed to display the vote menu to %N. Retrying in %.1f seconds.", iClient, VOTE_PANEL_RETRY_TIME);
		ACSDebug("VoteMenuDraw: DisplayMenu FAILED for %N. voted=%d shownAd=%d", iClient, g_bClientVoted[iClient], g_bClientShownVoteAd[iClient]);
	}
	else
	{
		ACSDebug("VoteMenuDraw: DisplayMenu succeeded for %N. retry in %.1f if no selection", iClient, VOTE_PANEL_RETRY_TIME);
		// Play a sound to indicate that the user can vote on a map
		EmitSoundToClient(iClient, SOUND_NEW_VOTE_START);
	}
	
	// Keep retrying the panel until this client makes a selection.
	StartVotePanelRetryTimer(iClient);
	
	return Plugin_Handled;
}

// Handle the menu selection the client chose for voting
public int VoteMenuHandler(Menu menu, MenuAction action, int iClient, int iItemNum)
{
	if (action == MenuAction_End)
	{
		delete menu;
	}
	else if(action == MenuAction_Cancel)
	{
		if (iClient >= 1 && iClient <= MaxClients)
			ACSDebug("VoteMenuHandler: menu cancelled for client=%d item=%d, voted=%d", iClient, iItemNum, g_bClientVoted[iClient]);
	}
	else if(action == MenuAction_Select) 
	{
		if (iClient < 1 || iClient > MaxClients)
			return 0;

		if (g_bVotingEnabled == false || OnFinaleOrScavengeOrSurvivalMap() == false || CurrentMapIndexRangeValid() == false)
		{
			ACSDebug("VoteMenuHandler ignored stale/invalid selection: client=%d item=%d votingEnabled=%d finale/scavenge/survival=%d mapRangeValid=%d", iClient, iItemNum, g_bVotingEnabled, OnFinaleOrScavengeOrSurvivalMap(), CurrentMapIndexRangeValid());
			return 0;
		}

		char strMapIndex[12];
		if(GetMenuItem(menu, iItemNum, strMapIndex, sizeof(strMapIndex)) == false)
		{
			ACSDebug("VoteMenuHandler ignored invalid menu item: client=%d item=%d", iClient, iItemNum);
			return 0;
		}

		int iSelectedMapIndex = StringToInt(strMapIndex);
		int iCurrentMapIndex = FindCurrentMapIndex();
		bool bRandomSelection = (iSelectedMapIndex == VOTE_OPTION_RANDOM);

		if(bRandomSelection == true)
		{
			iSelectedMapIndex = FindRandomVoteMapIndex(iCurrentMapIndex);

			if(iSelectedMapIndex < 0)
			{
				ACSDebug("VoteMenuHandler could not find a random eligible map: client=%d currentMapIndex=%d", iClient, iCurrentMapIndex);
				PrintToChat(iClient, "\x03[ACS] \x05No eligible campaign/map is available for a random vote.");
				VoteMenuDraw(iClient);
				return 0;
			}
		}

		if(iSelectedMapIndex >= 0 &&
			(iSelectedMapIndex < g_iMapsIndexStartForCurrentGameMode ||
			iSelectedMapIndex > g_iMapsIndexEndForCurrentGameMode ||
			IsMapIndexValid(iSelectedMapIndex) == false))
		{
			ACSDebug("VoteMenuHandler ignored out-of-range map index: client=%d item=%d selectedMapIndex=%d", iClient, iItemNum, iSelectedMapIndex);
			return 0;
		}

		if(iSelectedMapIndex >= 0 && iSelectedMapIndex == iCurrentMapIndex)
		{
			ACSDebug("VoteMenuHandler blocked current map vote: client=%d item=%d selectedMapIndex=%d", iClient, iItemNum, iSelectedMapIndex);
			PrintToChat(iClient, "\x03[ACS] \x05You cannot vote for the current campaign/map. Please choose another option.");
			VoteMenuDraw(iClient);
			return 0;
		}

		g_bClientVoted[iClient] = true;
		CancelVotePanelRetryTimer(iClient);
		ACSDebug("VoteMenuHandler: %N selected item=%d mapIndex=%d", iClient, iItemNum, iSelectedMapIndex);
		
		// Set the player's current vote. The value came from the menu item info field,
		// so hiding the current campaign/map does not shift votes onto the wrong entry.
		g_iClientVote[iClient] = iSelectedMapIndex;
			
		// Check to see if theres a new winner to the vote
		SetTheCurrentVoteWinner();
		
		// Display the appropriate message to the voter
		if(iSelectedMapIndex == VOTE_OPTION_DONT_CARE)
			PrintHintText(iClient, "You did not vote.\nTo vote, type: !mapvote");
		else if(bRandomSelection == true)
			PrintHintText(iClient,
				"Random selected %s.\n- To change your vote, type: !mapvote\n- To see all the votes, type: !mapvotes",
				g_strMapListArray[iSelectedMapIndex][MAP_LIST_COLUMN_MAP_DESCRIPTION]);
		else
			PrintHintText(iClient, 
				"You voted for %s.\n- To change your vote, type: !mapvote\n- To see all the votes, type: !mapvotes",
				g_strMapListArray[iSelectedMapIndex][MAP_LIST_COLUMN_MAP_DESCRIPTION]);
	}

	return 0;
}

/*======================================================================================
#########       M I S C E L L A N E O U S   V O T E   F U N C T I O N S        #########
======================================================================================*/

// Add one map to the vote menu unless it is the current campaign/map.
bool AddVoteMapMenuItem(Menu menu, int iMapIndex, int iCurrentMapIndex)
{
	if(iMapIndex < g_iMapsIndexStartForCurrentGameMode ||
		iMapIndex > g_iMapsIndexEndForCurrentGameMode ||
		iMapIndex == iCurrentMapIndex)
		return false;

	char strMapIndex[12];
	IntToString(iMapIndex, strMapIndex, sizeof(strMapIndex));
	AddMenuItem(menu, strMapIndex, g_strMapListArray[iMapIndex][MAP_LIST_COLUMN_MAP_DESCRIPTION]);
	return true;
}

// Add entries in the order they appear in the current ACS map-list configuration.
int AddConfiguredVoteOptions(Menu menu, int iCurrentMapIndex)
{
	int iVoteOptionCount = 0;

	for(int iMapIndex = g_iMapsIndexStartForCurrentGameMode; iMapIndex <= g_iMapsIndexEndForCurrentGameMode; iMapIndex++)
		if(AddVoteMapMenuItem(menu, iMapIndex, iCurrentMapIndex) == true)
			iVoteOptionCount++;

	return iVoteOptionCount;
}

// Add stock campaigns in the requested order. Any custom campaigns not present in
// the stock list are appended afterward in reverse configured order so they remain votable.
int AddCampaignVoteOptions(Menu menu, int iCurrentMapIndex)
{
	bool bMapAdded[MAX_TOTAL_MAP_COUNT];
	int iVoteOptionCount = 0;

	for(int iOrderIndex = 0; iOrderIndex < sizeof(g_strCampaignVoteOrder); iOrderIndex++)
	{
		for(int iMapIndex = g_iMapsIndexStartForCurrentGameMode; iMapIndex <= g_iMapsIndexEndForCurrentGameMode; iMapIndex++)
		{
			if(StrEqual(g_strMapListArray[iMapIndex][MAP_LIST_COLUMN_MAP_NAME_START], g_strCampaignVoteOrder[iOrderIndex], false) == false)
				continue;

			bMapAdded[iMapIndex] = true;
			if(AddVoteMapMenuItem(menu, iMapIndex, iCurrentMapIndex) == true)
				iVoteOptionCount++;
			break;
		}
	}

	for(int iMapIndex = g_iMapsIndexEndForCurrentGameMode; iMapIndex >= g_iMapsIndexStartForCurrentGameMode; iMapIndex--)
	{
		if(bMapAdded[iMapIndex] == true)
			continue;

		if(AddVoteMapMenuItem(menu, iMapIndex, iCurrentMapIndex) == true)
			iVoteOptionCount++;
	}

	return iVoteOptionCount;
}

// Pick one valid map uniformly at random, excluding the current campaign/map.
int FindRandomVoteMapIndex(int iCurrentMapIndex)
{
	int iEligibleMapCount = 0;

	for(int iMapIndex = g_iMapsIndexStartForCurrentGameMode; iMapIndex <= g_iMapsIndexEndForCurrentGameMode; iMapIndex++)
	{
		if(iMapIndex != iCurrentMapIndex && IsMapIndexValid(iMapIndex) == true)
			iEligibleMapCount++;
	}

	if(iEligibleMapCount < 1)
		return -1;

	int iRandomPosition = GetRandomInt(0, iEligibleMapCount - 1);

	for(int iMapIndex = g_iMapsIndexStartForCurrentGameMode; iMapIndex <= g_iMapsIndexEndForCurrentGameMode; iMapIndex++)
	{
		if(iMapIndex == iCurrentMapIndex || IsMapIndexValid(iMapIndex) == false)
			continue;

		if(iRandomPosition == 0)
			return iMapIndex;

		iRandomPosition--;
	}

	return -1;
}

// Checks if the client can still receive the voting menu.
bool ClientCanReceiveVoteMenu(int iClient)
{
	if (iClient < 1 ||
		iClient > MaxClients ||
		IsClientInGame(iClient) == false ||
		IsFakeClient(iClient) == true)
		return false;

	return true;
}

// Stop the retry timer for one client.
void CancelVotePanelRetryTimer(int iClient)
{
	if (iClient < 1 || iClient > MaxClients)
		return;

	if (g_hVotePanelRetryTimer[iClient] != INVALID_HANDLE)
	{
		KillTimer(g_hVotePanelRetryTimer[iClient]);
		g_hVotePanelRetryTimer[iClient] = INVALID_HANDLE;
	}
}

// Start/restart the retry timer that reopens the vote panel until the client votes.
void StartVotePanelRetryTimer(int iClient)
{
	if (ClientCanReceiveVoteMenu(iClient) == false)
	{
		ACSDebug("StartVotePanelRetryTimer skipped: client=%d cannot receive menu", iClient);
		return;
	}

	CancelVotePanelRetryTimer(iClient);

	if (g_bVotingEnabled == false ||
		g_bClientVoted[iClient] == true ||
		OnFinaleOrScavengeOrSurvivalMap() == false)
	{
		ACSDebug("StartVotePanelRetryTimer skipped for %N: votingEnabled=%d voted=%d finale/scavenge/survival=%d", iClient, g_bVotingEnabled, g_bClientVoted[iClient], OnFinaleOrScavengeOrSurvivalMap());
		return;
	}

	g_hVotePanelRetryTimer[iClient] = CreateTimer(VOTE_PANEL_RETRY_TIME, Timer_ForceVotePanelIfNoVote, GetClientUserId(iClient), TIMER_FLAG_NO_MAPCHANGE);
	ACSDebug("StartVotePanelRetryTimer: %N will be checked again in %.1f seconds", iClient, VOTE_PANEL_RETRY_TIME);
}

// If the client still has not voted after the grace period, reopen the vote panel.
public Action Timer_ForceVotePanelIfNoVote(Handle timer, int iUserId)
{
	int iClient = GetClientOfUserId(iUserId);

	if (iClient > 0 && iClient <= MaxClients && g_hVotePanelRetryTimer[iClient] == timer)
		g_hVotePanelRetryTimer[iClient] = INVALID_HANDLE;

	if (ClientCanReceiveVoteMenu(iClient) == false)
	{
		ACSDebug("Timer_ForceVotePanelIfNoVote stopped: userid=%d client=%d cannot receive menu", iUserId, iClient);
		return Plugin_Stop;
	}

	if (g_bVotingEnabled == false ||
		g_bClientVoted[iClient] == true ||
		OnFinaleOrScavengeOrSurvivalMap() == false)
	{
		ACSDebug("Timer_ForceVotePanelIfNoVote stopped for %N: votingEnabled=%d voted=%d finale/scavenge/survival=%d", iClient, g_bVotingEnabled, g_bClientVoted[iClient], OnFinaleOrScavengeOrSurvivalMap());
		return Plugin_Stop;
	}

	ACSDebug("Timer_ForceVotePanelIfNoVote: %N has not voted, reopening vote menu", iClient);
	VoteMenuDraw(iClient);

	return Plugin_Stop;
}

// Resets all the votes for every player
void ResetAllVotes()
{
	for(int iClient = 1; iClient <= MaxClients; iClient++)
	{
		CancelVotePanelRetryTimer(iClient);
		g_bClientVoted[iClient] = false;
		g_iClientVote[iClient] = -1;
		
		// Reset so that the player can see the advertisement
		g_bClientShownVoteAd[iClient] = false;
	}
	
	if(g_hVoteAdTimer != INVALID_HANDLE)
	{
		KillTimer(g_hVoteAdTimer);
		g_hVoteAdTimer = INVALID_HANDLE;
	}

	// Reset the winning map to NULL
	g_iWinningMapIndex = -1;
	g_iWinningMapVotes = 0;
	ACSDebug("ResetAllVotes: cleared votes and vote timers");
}

// Tally up all the votes and set the current winner
void SetTheCurrentVoteWinner()
{
	// Store the current winner to see if there is a change.
	int iOldWinningMapIndex = g_iWinningMapIndex;

	// Always start from a safe empty state. A disconnected player's vote is -1.
	g_iWinningMapIndex = -1;
	g_iWinningMapVotes = 0;

	if (CurrentMapIndexRangeValid() == false)
	{
		ACSDebug("SetTheCurrentVoteWinner skipped: invalid current map range start=%d end=%d", g_iMapsIndexStartForCurrentGameMode, g_iMapsIndexEndForCurrentGameMode);
		return;
	}

	int iCurrentMapIndex = FindCurrentMapIndex();

	// Loop through all maps and get the highest voted map.
	// Do not allocate an int[MAX_TOTAL_MAP_COUNT] vote array here: if servers raise
	// MAX_TOTAL_MAP_COUNT into the thousands, that temporary array becomes fragile,
	// and stale -1 votes from disconnects should never be usable as an index anyway.
	// Also ignore the current campaign/map so a stale vote can never make ACS replay it.
	for(int iMap = g_iMapsIndexStartForCurrentGameMode; iMap <= g_iMapsIndexEndForCurrentGameMode; iMap++)
	{
		if(iMap == iCurrentMapIndex)
			continue;

		int iMapVotes = 0;

		// Tally votes for the current map. Ignore stale/no-vote values such as -1.
		for(int iPlayer = 1; iPlayer <= MaxClients; iPlayer++)
		{
			if(g_iClientVote[iPlayer] == iMap)
				iMapVotes++;
		}

		// Check if the current map has more votes than the currently highest voted map.
		if(iMapVotes > g_iWinningMapVotes)
		{
			g_iWinningMapIndex = iMap;
			g_iWinningMapVotes = iMapVotes;
		}
	}

	// If the vote winner has changed then display the new winner to all the players.
	if (g_iWinningMapIndex > -1 && iOldWinningMapIndex != g_iWinningMapIndex)
	{
		// Send sound notification to all players.
		if(g_bVoteWinnerSoundEnabled == true)
			for(int iPlayer = 1; iPlayer <= MaxClients; iPlayer++)
				if(IsClientInGame(iPlayer) == true && IsFakeClient(iPlayer) == false)
					EmitSoundToClient(iPlayer, SOUND_NEW_VOTE_WINNER);

		// Show message to all the players of the new vote winner.
		PrintToChatAll("\x03[ACS] \x04%s \x05is now winning the vote.",
			g_strMapListArray[g_iWinningMapIndex][MAP_LIST_COLUMN_MAP_DESCRIPTION]);
	}
}

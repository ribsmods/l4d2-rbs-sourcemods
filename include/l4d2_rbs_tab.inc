#if defined _l4d2_rbs_tab_included
    #endinput
#endif
#define _l4d2_rbs_tab_included

/**
 * Reads a preference from RBS TAB's Steam2-keyed StringMap.
 *
 * Values are always strings. The caller interprets the value (for example,
 * "1"/"0" for a boolean or arbitrary text for a future preference).
 *
 * @param client    Connected human client.
 * @param key       Preference key.
 * @param value     Output buffer.
 * @param maxlen    Output buffer size.
 * @return          True when the caller is a confirmed group member and the
 *                  key exists; false for nonmembers or missing/unavailable values.
 */
native bool RBS_TAB_GetPreference(int client, const char[] key, char[] value, int maxlen);

/**
 * Opens the RBS TAB preference panel for a connected human client.
 *
 * @param client    Client index.
 */
native void RBS_TAB_ShowPanel(int client);

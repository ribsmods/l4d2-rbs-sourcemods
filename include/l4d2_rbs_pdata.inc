#if defined _l4d2_rbs_pdata_included
    #endinput
#endif
#define _l4d2_rbs_pdata_included

/*
 * L4D2 RBS PDATA - PUBLIC INCLUDE
 *
 * Version 1.17 - Add chat submission/completion natives for announce-owned chat capture.
 * Version 1.16 - Average the latest 30 stored minute-ping samples and return 0 when a player has no ping history yet.
 * Version 1.15 - Mirror the SourceMod GeoIP city/region-code/code2/region/country interfaces.
 */

/**
 * Returned by RBSPData_GetPoints when the player's points cannot be resolved.
 */
#define RBS_PDATA_POINTS_UNAVAILABLE -1

/**
 * Returned by RBSPData_GetRank when the player's global rank cannot be resolved.
 *
 * Rank 1 is the best rank, so this value deliberately behaves as the worst
 * possible rank in comparisons.
 */
#define RBS_PDATA_RANK_UNAVAILABLE 2147483647

/**
 * Returned by RBSPData_GetPing and RBSPData_GetAveragePing when ping data
 * cannot be resolved.
 *
 * This value deliberately behaves as an unacceptable ping in comparisons.
 */
#define RBS_PDATA_PING_UNAVAILABLE 2147483647

/**
 * Returns whether the client is a confirmed member according to
 * gamesdb.steam_users, with membership data updated within the last week.
 *
 * @param client    SourceMod client index.
 * @return          True for a confirmed current member; otherwise false.
 */
native bool RBSPData_IsMember(int client);

/**
 * Resolves the client's current total points from the l4dstats players table.
 *
 * @param client    SourceMod client index.
 * @return          Total points, or RBS_PDATA_POINTS_UNAVAILABLE.
 */
native int RBSPData_GetPoints(int client);

/**
 * Resolves the client's current global leaderboard rank from the l4dstats
 * players table. Rank 1 is the best rank.
 *
 * @param client    SourceMod client index.
 * @return          Global rank, or RBS_PDATA_RANK_UNAVAILABLE.
 */
native int RBSPData_GetRank(int client);

/**
 * Returns the client's corrected and smoothed scoreboard ping from m_iPing.
 *
 * @param client    SourceMod client index.
 * @return          Ping in milliseconds, or RBS_PDATA_PING_UNAVAILABLE.
 */
native int RBSPData_GetPing(int client);

/**
 * Resolves the rounded SQL average of the player's latest 30 stored
 * one-minute ping averages, regardless of when those samples were recorded.
 *
 * @param client    SourceMod client index.
 * @return          Average ping in milliseconds; 0 when the player has no
 *                  stored ping samples yet; RBS_PDATA_PING_UNAVAILABLE when
 *                  the average cannot be resolved because player/database
 *                  data is unavailable.
 */
native int RBSPData_GetAveragePing(int client);

/**
 * Resolves the client's current connection IP address with the port removed.
 * The output buffer is cleared when the address cannot be resolved.
 *
 * @param client    SourceMod client index.
 * @param ip        Buffer that receives the current IP address.
 * @param maxlen    Maximum length of the output buffer.
 * @return          True when a non-empty IP address was resolved; otherwise false.
 */
native bool RBSPData_GetIP(int client, char[] ip, int maxlen);

/**
 * Mirrors SourceMod GeoipCity for the client's current connection.
 * Example: Curitiba
 *
 * @param client    SourceMod client index.
 * @param city      Buffer that receives the GeoIP city name.
 * @param maxlen    Maximum length of the output buffer.
 * @return          True when a non-empty city was resolved; otherwise false.
 */
native bool RBSPData_GetCity(int client, char[] city, int maxlen);

/**
 * Mirrors SourceMod GeoipRegionCode for the client's current connection.
 * Example: BR-PR
 *
 * @param client        SourceMod client index.
 * @param regionCode    Buffer that receives the GeoIP region code.
 * @param maxlen        Maximum length of the output buffer.
 * @return              True when a non-empty region code was resolved; otherwise false.
 */
native bool RBSPData_GetRegionCode(int client, char[] regionCode, int maxlen);

/**
 * Mirrors SourceMod GeoipCode2 for the client's current connection.
 * Example: BR
 *
 * @param client    SourceMod client index.
 * @param code2     Buffer that receives the two-letter country code.
 * @param maxlen    Maximum length of the output buffer.
 * @return          True when a non-empty code was resolved; otherwise false.
 */
native bool RBSPData_GetCode2(int client, char[] code2, int maxlen);

/**
 * Mirrors SourceMod GeoipRegion for the client's current connection.
 * Example: Parana
 *
 * @param client    SourceMod client index.
 * @param region    Buffer that receives the GeoIP region/subdivision name.
 * @param maxlen    Maximum length of the output buffer.
 * @return          True when a non-empty region was resolved; otherwise false.
 */
native bool RBSPData_GetRegion(int client, char[] region, int maxlen);

/**
 * Mirrors SourceMod GeoipCountry for the client's current connection.
 * Example: Brazil
 *
 * @param client    SourceMod client index.
 * @param country   Buffer that receives the GeoIP country name.
 * @param maxlen    Maximum length of the output buffer.
 * @return          True when a non-empty country was resolved; otherwise false.
 */
native bool RBSPData_GetCountry(int client, char[] country, int maxlen);

/**
 * Snapshot a human client's original chat, Steam2 ID, name, room and time.
 * No SQL is executed; the ticket survives client disconnect/slot reuse.
 * @return  Nonzero ticket, or 0 if the submission could not be captured.
 */
native int RBSPData_BeginChat(int client, const char[] original);

/**
 * Complete a ticket with the English translation (empty = original only).
 * Queues one original ~ English row for the existing minute transaction.
 * Expired or previously completed tickets are rejected; no duplicate rows.
 * @return  True if buffered, false if the ticket is no longer pending.
 */
native bool RBSPData_CompleteChat(int ticket, const char[] english);

public SharedPlugin __pl_l4d2_rbs_pdata =
{
    name = "l4d2_rbs_pdata",
    file = "l4d2_rbs_pdata.smx",
#if defined REQUIRE_PLUGIN
    required = 1,
#else
    required = 0,
#endif
};

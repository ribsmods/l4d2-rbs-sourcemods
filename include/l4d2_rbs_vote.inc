#if defined _l4d2_rbs_vote_included
    #endinput
#endif
#define _l4d2_rbs_vote_included

/**
 * Queues a trusted native Left 4 Dead 2 vote request through l4d2_rbs_vote.
 *
 * The vote plugin bypasses its normal player callvote eligibility rules only
 * for the exact command it generates. The game still decides whether the vote
 * can actually start (for example, another vote may already be active).
 *
 * @param initiator     Human client that should appear as the vote caller.
 * @param issue         Native L4D2 vote issue, such as "Kick" or "RestartGame".
 * @param voteArgument  Vote argument, or an empty string when the issue has none.
 * @return              true if the request was accepted for next-frame dispatch,
 *                      false if the request was invalid.
 */
native bool RBSVote_CallVote(int initiator, const char[] issue, const char[] voteArgument);

/**
 * Queues a trusted native Left 4 Dead 2 kick vote through l4d2_rbs_vote.
 *
 * The target is converted to the current user ID by the vote plugin. Both the
 * initiator and target are revalidated before the command is dispatched.
 *
 * @param initiator     Human client that should appear as the vote caller.
 * @param target        Human client to target with the kick vote.
 * @return              true if the request was accepted for next-frame dispatch,
 *                      false if the request was invalid.
 */
native bool RBSVote_CallKickVote(int initiator, int target);

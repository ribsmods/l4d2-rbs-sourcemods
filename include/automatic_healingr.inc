public SharedPlugin __pl_automatic_healingr = 
{
    name = "automatic_healingr",
    file = "automatic_healingr.smx",
#if defined REQUIRE_PLUGIN
    required = 1,
#else
    required = 0,
#endif
};

#if !defined REQUIRE_PLUGIN
public void __pl_automatic_healingr_SetNTVOptional()
{
    MarkNativeAsOptional("AutomaticHealingR_WaitToHeal");
    MarkNativeAsOptional("AutomaticHealingR_HasGameStart");
}
#endif

/**
 * @brief restart someone's healing
 *
 * @param client        client index
 *
 * @noreturn
 */
native bool AutomaticHealingR_WaitToHeal(int client);

/**
 * @brief check if the game has start and survivors can heal
 *
 * @return	true if the game has start
 */
native bool AutomaticHealingR_HasGameStart();

/**
 * @brief called when game start and can heal
 *
 * @noreturn
 */
forward void AutomaticHealingR_OnGameStart();

/**
 * @brief called when game stop and can't heal
 *
 * @noreturn
 */
forward void AutomaticHealingR_OnGameEnd();

/**
 * @brief called when someone has healed once
 *
 * @param client        client index
 * @param amount       how many health healed at this time
 *
 * @noreturn
 */
forward void AutomaticHealingR_OnHealed(int client, int amount);
// RBS TAB v1.161: add a per-member Common Infected gib mode.
// BUILD / UPDATE RULES:
// - Keep canonical filenames l4d2_rbs_tab.sp and l4d2_rbs_tab.smx.
// - Update from the latest approved source; preserve unrelated features and settings.
// - Keep the existing 1.xx version scheme; increment once per released update.
//   PLUGIN_VERSION is the single version source for myinfo.
// - Record changes here. Localize player-facing prose with native SourceMod
//   phrases in translations/l4d2_rbs_tab.phrases.txt; use %T per recipient.
//   Keep English as the canonical phrase text and logs in English; no embedded
//   multilingual arrays, language-selection branches or runtime HTTP translation.
//   Use MultiColors for localized chat and native PrintHintText for private hints.
//   Keep every TAB hint line, including both TAB_MemberRequired lines, at 70
//   characters or fewer in every supported language.
//   RBS Translate is reserved for real player chat; preserve roster metadata.
// - Friendly Fire preferences are member-only and default OFF. Keys:
//   ff_reflect_non_member (0/1); ff_incap_fire (off/nullify); ff_bullet_mode,
//   ff_melee_mode and ff_explosive_mode (off/grace/nullify); ff_fire_mode
//   (off/heat/nullify). Grace uses the existing LOS-based mechanism.
// - Deliver complete source-only updates; do not compile or claim a verified
//   build unless compilation was explicitly requested.
// - Votes preferences are member-only, default OFF and stored in TAB's existing
//   preference database under the vote_ keys.
// - TAB owns member-gated preference writes through the Weapons, INCAP,
//   Notifications, Vocalize, Friendly Fire, Votes, Sprays, TAB Shortcuts and
//   Ragdoll and After Hours submenus.
// - Ragdoll preferences are member-only, default OFF, and use 0.1-5.0
//   multipliers in 0.1 steps. OFF leaves engine damage force untouched.
//   ragdoll_common_gib is independent of force: off/always/full. OFF preserves
//   native gib behavior; only non-OFF modes show localized activation hints.
// - External afterhours_ preferences are available only from 03:00 to 05:59
//   in the server local timezone; TAB can configure them at any time.
// - TAB Shortcuts default to ON for members to preserve existing gesture behavior.
// - Nonmembers see every feature option OFF and cannot preview, toggle or use it.
// - Only Steam Group members can edit and persist TAB preferences.
// - Vocalize submenu starts with vocalize_enabled; member-persisted, OFF by default.
// - INCAP preferences default OFF. Human settings control self-revive, crawl,
//   incapacitated Use, Bot Rescue and Incap Bot eligibility; bots never read them.
// - RBS_TAB_GetPreference checks PData membership on every external read.
// - Shared preferences are Steam2-keyed strings; consumers read through the native.
// - TAB owns its independent gamesdb.l4d2_tab table; PDATA is not modified or
//   required to know this table exists. ClientPrefs cookies are migration-only.
// - Test both Coop and Realism; do not reintroduce legacy automatic transfers.
// - Disable Menu is a member-only, default-OFF master switch. It masks
//   effective preferences and TAB gestures without changing saved settings.
//   Menu navigation, configuration and Block help remain available.
// CHANGELOG:
// 1.161 - Add Common Gib to Ragdoll (OFF/Always Gib/Full Gib), saved in
//         TAB's preference database and masked by Disable Menu. Localize
//         menu states and non-OFF hints in all 12 languages (<=70 chars).
// 1.160 - Shorten the Disable Menu ON hint in all 12 languages.
// 1.159 - Add Disable Menu as the last main-menu toggle. Return explicit OFF
//         values to consumers, suppress TAB gestures, preserve saved values,
//         and persist the master switch with an ON-only localized hint.
// 1.158 - Add member-only Block help below TAB Shortcuts: nine topics with
//         two-line hints (70 characters per line) and private chat examples
//         in all 12 languages. Preserve the selected page; no rule writes.
//         Shorten the existing French membership hint to the 70-char limit.
// 1.157 - Add member-only Healing Speed (OFF, +25% to +400%) for first aid
//         kits; reorder Weapons on one page and localize non-OFF speed hints.
// 1.156 - Add Ragdoll before After Hours with independent Common and Special
//         Infected force settings (OFF, 10%-500%). Persist through TAB
//         database keys and show localized non-OFF hints in all 12 languages.
// 1.155 - Open the TAB panel when a player sends an exact plain-chat
//         alias (tab, menu, buy, bhop, shop, perks or help). Support
//         public and team chat; ignore longer messages and preserve
//         native !command and /command handling.
// 1.154 - Add member-only Votes submenu with AFK Bypass, Rank Bypass and
//        nine vote protections. Move Votes into the former TAB Shortcuts
//        slot and place TAB Shortcuts after Friendly Fire. Persist all
//        settings in TAB's existing preference database and show localized
//        ON-only hints with a 70-character per-line limit.
// 1.153 - Change Incap Fire from a boolean to OFF/NULLIFY. OFF keeps
//        vanilla fire behaviour; NULLIFY blocks fire FF involving
//        the member while incapacitated or hanging. Keep the same key.
// 1.152 - Correct Friendly Fire terminology in all 12 languages. Use
//        the established localized term for Friendly Fire, shorten
//        Reflect Damage and Incap Fire labels, and keep explanations
//        in the existing non-OFF hints. No menu logic or preference-key
//        changes.
// 1.151 - Add member-only Friendly Fire preferences after Vocalize:
//        Reflect Non Member, Incap Fire, Bullet, Melee, Explosive and Fire.
//        Use OFF/Grace/Nullify for Bullet, Melee and Explosive; OFF/Heat/
//        Nullify for Fire. Show concise non-OFF hints (70-char limit).
//        Persist all six settings in TAB's existing preference database.
// 1.150 - Show each Survivor's detected character name beside their
//         player name in the roster. Match CHAR's actual model-index
//         identity and m_Gender fallback for custom models.
// 1.149 - Add Player Join/Leave notifications. Change Zombie Kill to OFF,
//        Always and Domination modes; legacy ON values remain Always.
//        Shorten all notification hints in 12 languages (70-char limit).
//        Keep preferences in TAB only; announce dispatch is unchanged.
// 1.148 - Move all former Bots submenu options into INCAP and remove the
//        Bots entry. Replace it with Notifications: six member-only toggles
//        for chat sound, friendly fire, item use, team support, zombie kills
//        and map events. Preserve existing bot preference keys; notification
//        preferences default ON and save in the TAB preference database.
// 1.147 - Remove the obsolete IsTargetLifeValid helper after equipment
//        eligibility was consolidated into IsTabEquipSurvivor.
//        No runtime behavior changed; removes compiler warning 203.
// 1.146 - TAB equipment gestures now require only a living Survivor client.
//        Allow incapacitated, ledge-hanging, reviving and being-revived
//        humans and bots to cycle, request, give, exchange and deposit items.
//        Dead players and non-Survivors remain ineligible.
// 1.145 - Move Secure Incap to the INCAP submenu and Bot Rescue to the
//        Bots submenu. Preserve both preference keys and their behavior.
//        Remove the donor's same-slot exchange fallback from TAB Deposit;
//        retain teammate transfers and self-pickup when the slot is empty.
// 1.144 - Add Bot Rescue and Incap Bot to the INCAP submenu. Both are
//        member-only, default OFF, persisted in the existing TAB database,
//        and display concise ON-only hints (70 characters maximum).
// 1.143 - Add the INCAP submenu with Auto Revive, Crawl and Incap Action.
//        Persist human-player preferences in the existing TAB database; show
//        concise ON-only hints (70 characters maximum in every language).
// 1.142 - Add Scan Items after AutoMark in the Vocalize submenu (OFF by default).
//         Persist scan_items for members; retain local previews and pagination.
//         Localize the ON-only hint in all 12 languages (70-character limit).
//         Show the !menu command in the Members title in all 12 languages.
// 1.141 - Remove the sound flag from NotifyTabPreferenceToggleDenied to keep
//         its forward declaration and definition identical. Follow the
//         Weapons plugin sound pattern: precache on plugin/map start and
//         call EmitSoundToClient directly at denied option-selection gates.
//         Menu navigation remains silent; hint/chat behavior is unchanged.
// 1.140 - Add a private klaxon for denied nonmember TAB option selections.
// 1.139 - Show nonmembers the two-line TAB-specific Steam Group hint on every
//         denied action (each line <=70 characters). Send three localized
//         chat reminders (member-only access, H join instructions and
//         !groupcheck verification) on a separate per-player 10-second
//         cooldown. The hint itself is never throttled.
// 1.138 - Keep all TAB feature options OFF for nonmembers; deny menu toggles
//         before changing local values or showing activation feedback.
//         Gate all TAB equipment shortcuts on current PData membership.
//         Show a localized Steam Group join hint via PrintHintText, at most
//         once every 10 seconds; keep every translation at <=70 characters.
// 1.137 - Expand the nonmember option-denial notice into a localized
//         four-line Steam Group onboarding message. Explain the TAB
//         membership requirement, how to join through H, and how to
//         verify membership with !groupcheck. Throttle the sequence
//         to once per player every 60 seconds; preserve preview behavior.
// 1.136 - Keep the initiator's same-slot exchange as the final TAB Deposit
//         fallback after all eligible human survivors and bots have been
//         attempted, including when a recipient's give attempt fails.
// 1.135 - Prioritize the initiating survivor for TAB + Shove Deposit when
//         their matching inventory slot is empty. Only search eligible human
//         survivors and then bots when the initiator already has that slot
//         occupied; preserve the existing same-slot exchange fallback.
// 1.134 - Wrap roster entries at the existing 78-character line budget,
//         breaking only between fields without truncating player data.
//         Append the PDATA GeoIP country beside each language code when
//         available; omit the country suffix when GeoIP has no result.
// 1.133 - Mark all ten TAB preference database helpers public to match their
//         forward declarations and eliminate SourcePawn warning 245.
//         No runtime behavior or persistence logic changed.
// 1.132 - Move preference persistence to TAB-owned gamesdb.l4d2_tab.
//         Create the table from TAB using the PDATA schema-bootstrap pattern;
//         load by Steam2 without requiring a validated Steam auth ticket;
//         batch upserts and retry database failures. Keep cookies read-only
//         as one-time migration sources. PDATA remains untouched.
// 1.131 - Skip the self-exchange fallback when the held item and the
//         ground pickup have the same normalized weapon classname. Check
//         before dropping the held entity; preserve teammate deposit priority.
// 1.130 - If no eligible teammate can accept a world pickup and the
//         initiator already owns its matching slot, exchange the exact held
//         item with the ground item. Keep the existing self-pickup fallback
//         when the initiator's slot is empty and preserve transfer priority.
// 1.129 - Allow manual TAB + Shove Deposit to give the world pickup to the
//         initiating survivor if no eligible teammate accepts it and the
//         matching inventory slot is empty. Preserve human/bot priority,
//         pickup validation, broader targeting and identical-item cycling.
// 1.128 - Skip bots holding the same item type during TAB + Shove cycling.
//         Continue scanning in the same press; do nothing if no different
//         item is available. Preserve missing-slot requests, aimed exchanges,
//         Deposit targeting and the existing transfer/rollback rules.
// 1.127 - Add SmartLook-style 64-unit proximity and engine aim-target
//         fallback to manual TAB Deposit, with visible world items only.
//         Preserve exact ray priority, 12-unit hull, 3000-unit range,
//         Share/Deposit/Cycle ordering and existing transfer rules.
// 1.126 - Add Respawn as the sixth After Hours toggle (default OFF).
//         Persist afterhours_respawn for members; localize the dynamic menu
//         label and ON-only hint in all 12 languages (70-character limit).
//         Keep membership and After Hours eligibility private to TAB.
// 1.125 - Align No Invisible Walls and Ledge Protection preference keys
//         and menu IDs with their existing shortened cookie names.
//         Requires WALL 1.09; preserve cookie values and all other behavior.
// 1.124 - Shorten No Invisible Walls and Ledge Protection cookie names
//         to fit ClientPrefs (29 usable characters). Preserve external
//         preference keys, member gating and all other behavior.
//         Members must re-enable the two settings once; no cookie migration.
// 1.123 - Rename Ammo Pickup to Infinite Ammo Supply and shorten its hint
//         in all 12 languages (70-character limit). Keep ammo_pickup.
//         Use one parameterized menu phrase per setting, with shared ON/OFF
//         values and localized laser modes, reload delay and speed values.
//         Preserve all preference keys, menu ordering, hints and pagination;
//         no gameplay changes.
// 1.122 - Add AutoMark below Mark Commands (OFF by default).
//         Persist automark for members; retain local previews and pagination.
//         Localize ON/OFF labels and the ON-only hint in all 12 languages.
// 1.121 - Keep the current Vocalize submenu page after changing any option.
//         Use SourceMod selection position and DisplayAt; fresh entry starts
//         at page 1. No preference, gameplay or translation changes.
// 1.120 - Add independent Mark Commands below Vocalize Commands.
//         Persist mark_commands through its own cookie and shared StringMap;
//         initialize from the previous combined setting (OFF for new users).
//         Localize ON/OFF labels and the ON-only hint in all 12 languages.
//         Keep member-gated writes and local previews.
// 1.119 - Add Super BHOP as the fifth After Hours toggle (default OFF).
//         Persist the member preference afterhours_super_bhop; keep the
//         menu label identical in all languages and localize the ON-only hint.
//         Preserve the existing After Hours access window and local previews.
// 1.118 - Rename the three item shortcut labels to Exchange Items, Cycle Items
//         and Give Items. Update their usage hints and received-item help in
//         all 12 languages. No gameplay, preference key or gesture changes.
// 1.117 - Give Share Items, Cycle Items and Deposit Items separate menu
//         toggles and persisted preferences. Remove shortcut text from
//         menu labels; explain each control in its own hint, including the
//         Players and Drop actions. Explain TAB + Shove and its aim condition
//         in a separate hint for each action. Deposit is now controlled
//         independently from no-target bot cycling. All hints <=70 chars.
// 1.116 - Restore the missing RestoreTabEquipExchangeItem helper used by
//         both sides of the failed-exchange rollback path. No behavior or
//         translation changes.
// 1.115 - Remove TAB + Use deposit. TAB + Shove now checks line of sight:
//         aim at a world item to transfer it to the nearest eligible human
//         with an empty matching slot, then survivor bots; aim at no item or
//         survivor to cycle bot inventory; aim at a survivor to share/request
//         or exchange as before. The world pickup stays untouched if no
//         recipient qualifies. Merge Cycle and Deposit into one menu toggle
//         and hint, with every localized hint <=70 characters.
// 1.114 - Snapshot the item already occupying the picked-up item's slot.
//         After a successful TAB + Use deposit, restore that exact displaced
//         entity to the donor if the game dropped it during the pickup. Restore
//         its active selection too when it was active before pickup. This keeps
//         same-slot items (e.g. incendiary pack -> medkit) from being lost.
//         No new phrases or hint text.
// 1.113 - Defer TAB + Use deposit until the picked-up weapon has settled
//         into the player's inventory, so replacing an occupied same-type slot
//         is detected reliably. Try eligible active humans nearest-first; if
//         none accepts the item, try survivor bots nearest-first. Recipients
//         must have an empty matching slot. No new phrases or hint text.
// 1.112 - Remove the requirement that the picker already own an item in
//         the picked-up weapon's slot. Every TAB + Use weapon pickup can be
//         deposited to the nearest active human survivor with an empty matching
//         slot; only if no human qualifies, check survivor bots. If nobody
//         qualifies, the picker keeps the item. No new phrases or hint text.
// 1.111 - TAB + Use deposit requires the picker to have already owned an
//         item in the picked-up weapon's same slot before pickup. If eligible,
//         prefer the nearest active human survivor with an empty matching slot;
//         only if none qualify, check survivor bots. If the picker had no
//         same-slot item or no recipient qualifies, keep the pickup. No new
//         phrases or hint text.
// 1.110 - Use primary/secondary (or no active equipment slot) as request
//         mode for no-aim TAB + Shove: cycle bots and receive the first item
//         in a missing slot using the aimed-request priority. Holding a
//         throwable, medical item or pills/adrenaline continues to exchange
//         only that same slot with the next bot; do not request other slots
//         during an equipment-slot cycle. No new phrases or hint text.
// 1.109 - Extend no-aim TAB + Shove cycling to request items from bots when
//         the player is missing the corresponding inventory slot, using the
//         same slot priority as aimed bot requests. If no missing-slot item
//         is available, preserve the existing exchange with the next bot in
//         the currently held slot. Works even when no item is actively held.
//         No new phrases or hint text.
// 1.108 - Localize TAB Cycle and TAB Deposit labels/hints in all 12 languages.
//         Persist both toggles for members (default ON) while keeping local
//         previews for everyone. TAB + Use while picking up a weapon gives
//         it to the nearest ready survivor with an empty matching slot.
//         Preserve TAB + double-tap Use item drop. Keep player-to-bot
//         exchanges silent and every TAB hint at 70 characters or fewer.
// 1.107 - Add a session-local Cycle Items toggle below Share Items.
//         When ON, no-aim TAB + Shove cycles bots' items in the held slot;
//         aimed sharing remains unchanged. Show a 58-character private hint
//         when enabled. Available to everyone; no new translations.
// 1.106 - Make no-aim TAB + Shove cycle only the currently held inventory slot
//         (in-game slots 3, 4 or 5), exchanging the original item entities
//         with the next alive survivor bot carrying that same slot. Keep the
//         received item active for consecutive presses. Skip bot transfer
//         announcements to reduce chat spam; preserve human-to-human ones.
//         No translations or preference changes.
// 1.105 - Replace the failed TAB + 3 test with no-aim TAB + Shove inventory
//         cycling. Keep aimed TAB + Shove behavior unchanged. Cycle alive
//         survivor bots' slots 3, 4 and 5 (throwable, medkit/defib/ammo pack,
//         pills/adrenaline) in bot/slot order, exchanging or transferring the
//         original item entities. No-aim cycling is available to every player;
//         no translations or new preferences added.
// 1.104 - Add TAB + 3 throwable cycling for every player. Cycle through alive
//         survivor bots carrying slot-2 throwables and exchange the exact
//         item entities. No preference gate or translation changes; normal
//         slot3 behavior remains unchanged when TAB is not held.
// 1.103 - Merge Glow Mark and Team Glow into one Glow and Mark preference
//         controlling survivor outlines and entity marks. Migrate either
//         legacy ON setting. Add Glow Time (0-10 minutes, 3-minute default),
//         member persistence, ON-only hints and localized menu labels.
// 1.102 - Consolidate Scope Penetration/AWP Hitkill into Sniper Penetration and
//         Ammo Packs/M60-GL Refill into Ammo Pickup. Add Auto Reload (OFF/1-10s),
//         localized labels and activation hints. Migrate legacy cookie settings.
// 1.101 - Add Break walls to Weapons with a member-persisted preference and
//         ON-only localized hint. Keep OFF selections silent.
// 1.100 - Shorten the Spray Marks & Bots menu label in all 12 languages.
//         Use fresh spray-specific cookie names; do not migrate legacy spray cookies.
//         Keep all spray activation hints ON-only and within 70 characters.
// 1.99 - Replace Misc with the Sprays submenu; add spray_enabled, spray_spam,
//        spray_keep and spray_mark member preferences with ON-only hints.
//        Retain legacy spray cookies; spray_spam defaults ON.
// 1.98 - Show Close Menu for members instead of Warnings: OFF; preserve
//        the member thank-you hint and nonmember Warnings: ON behavior.
// 1.97 - Add a localized Misc submenu between Vocalizations and After Hours.
//        Add member-persisted spray preferences with ON-only hints; keep OFF
//        selections silent.
// 1.96 - Add Vocalize ON/OFF as the first Vocalize submenu preference.
//        Persist vocalize_enabled through its own cookie and shared StringMap;
//        show a localized activation hint (all hint translations <=70 chars).
// 1.95 - Use a plugin-specific static phrase key for the main menu title
//        to avoid formatting-key collisions with other loaded translations.
// 1.94 - Add After Hours fall-damage immunity as a fourth independent preference.
//        Persist the member setting and localize its ON/OFF labels and activation hint.
// 1.93 - Add the localized After Hours submenu as the last Members Menu entry.
//        Persist three member preferences and display the server-local clock.
//        Gate external afterhours_ preference reads to 03:00-05:59 server time.
// 1.92 - Remove the triple-TAB survivor glow shortcut from TAB ownership:
//        remove its menu entry, hint, preference state/cookie and optional
//        Vocalize native call. Keep Players double-TAB and both equipment
//        shortcuts; Vocalize continues to own survivor glow preferences.
// 1.91 - Replace the direct Players roster action with a TAB Shortcuts submenu.
//        Add independent, persistent ON/OFF settings for Players (double-TAB),
//        survivor glows (triple-TAB), TAB + double-tap Use item drop and
//        TAB + Shove equipment sharing. Default all four to ON to preserve
//        existing behavior; explain each shortcut when enabled and keep OFF
//        selections silent. Keep member-gated writes and local previews.
// 1.90 - Register sm_tab, sm_menu, sm_buy and sm_bhop as aliases that all
//        open the same Members Menu. Remove the redundant menu entries;
//        preserve the RBS_TAB_ShowPanel native and existing TAB gestures.
// 1.89 - Remove the hold-TAB gesture for opening the Members Menu; keep
//        sm_tab and the RBS_TAB_ShowPanel native. Add localized shortcuts
//        that invoke sm_menu, sm_buy and sm_bhop from the panel.
// 1.88 - Match Weapons/Bots hint behavior in Vocalize: show hints only
//        when enabling a resource; keep OFF toggles silent. Keep Glow Color
//        selection hints because color changes always select an active value.
// 1.87 - Fix the v1.86 changelog entry: prefix its description lines
//        with comment markers so SourcePawn does not parse them as code.
//        No runtime behavior changed.
// 1.86 - Synchronize TAB Glow Color validation, labels and cycling with
//        Vocalize 2.19: Blue, Red, Green, Cyan, Yellow, Orange, Purple and
//        Pink. Remove the obsolete Teal option.
// 1.85 - Rename the roster entry to Players/Jogadores (TAB double-tap),
//        localized in all 12 languages. Add private ON/OFF hints for all
//        Vocalize toggles and a color-change hint. Share the Glow Color
//        label across nine separately translated color names.
// 1.84 - Restore the Vocalize submenu from v1.82: Chat, Glow Mark, HP Hint,
//        Team Glow, nine Glow Colors, Vocalize Parrot and Vocalize Commands.
//        Persist all seven preferences through dedicated cookies and the shared
//        Steam2 StringMap; keep nonmember previews local and membership-gated.
// 1.83 - Expand Reload Speed from +15%-+90% to +25%-+300% in 25-point
//        steps. Store the matching bonus as 0.25-3.00 for RBS Weapons.
// 1.82 - Add Reload Speed as the last Weapons submenu option. Cycle OFF,
//        then +15% through +90% in 15-point steps. Persist the numeric
//        reload_speed preference through its own cookie and shared StringMap.
// 1.81 - Remove Vocalize Calling from the Bots submenu and TAB preference
//        storage. Keep the remaining four Bots preferences unchanged.
// 1.80 - Mark six helper implementations public to match their forward
//        declarations and eliminate SourcePawn warning 245. No behavior changed.
// 1.79 - Add an accessible Bots submenu with five persistent preferences.
//        Let everyone preview Weapons and Bots toggles locally while only
//        members write StringMap/cookie values. Keep preview values separate
//        from the membership-gated native and resync on submenu reopen.
//        Add Bots preferences to cookie restoration and localization.
//        Retry cookie restoration when a Steam2-keyed StringMap write is not
//        yet possible, and keep failed preference writes unresolved.
// 1.78 - Move Extra Light, Laser, Scope Penetration, AWP Hitkill, Ammo
//        Packs and M60/GL Refill into a member-only Weapons submenu.
//        Keep preference keys, persistence, defaults and native behavior.
// 1.77 - Add Scope Penetration, AWP Hitkill, Ammo Packs and M60/GL Ammo
//        Refill to the Members Menu. Persist each option through TAB cookies
//        and the Steam2-keyed StringMap; expose values through the existing
//        RBS_TAB_GetPreference native. New preferences default to OFF.
// 1.76 - Make the menu and double-TAB roster actions share the same 10-second
//        cooldown and localized remaining-time hint. Show the roster hint only
//        when the roster is actually displayed. Keep OFF toggles silent.
// 1.75 - Delay the member thank-you hint until the menu selection has closed
//        the panel. Clear the panel-open state after selection. A clean TAB
//        hold always displays the Members Menu, even if its cached open state
//        was left stale.
// 1.74 - Remove parenthetical membership labels from Warnings. A member
//        selecting Warnings receives a thank-you hint and the panel closes;
//        nonmembers still receive the membership hint. Short TAB taps no
//        longer cancel/invalidate the panel. Shorten the Realism laser hint.
// 1.73 - Add a first-row Warnings status based on PData membership. Members
//        see warnings disabled; nonmembers see warnings enabled. Add private
//        hints for denied menu actions, Extra Light, each Laser mode and roster
//        chat output. Keep every localized hint at 70 characters or fewer.
// 1.72 - Add a localized three-state Laser menu option: OFF, Realism, Always.
//        Persist laser_mode through its own ClientPrefs cookie and the shared
//        Steam2 StringMap. Enforce PData membership on every external preference read.
// 1.71 - Previously added single-TAB panel dismissal; superseded in 1.74.
// 1.70 - Localize the Members Menu title and both action labels. Check PData
//        membership before every selected menu action and show the existing
//        TAB_MemberRequired message to nonmembers.
// 1.69 - Remove manual item numbers from the menu labels; SourceMod numbers
//        menu entries itself. Reduce hold-to-open from 1.0s to 0.5s.
//        Register RBS_TAB_ShowPanel as a native for other plugins.
// 1.68 - Hold TAB for 1 second to open the TAB panel. Keep double-tap TAB
//        for the player roster and triple-tap behavior for survivor glows.
//        Equipment gestures do not trigger the hold panel.
// 1.67 - Number the panel entries: 1. Player roster, 2. Extra light: ON/OFF.
// 1.66 - Remove the TAB + F flashlight shortcut and its post-command preference
//        synchronization. Extra Lights can now be changed only from the panel.
//        Remove the private ON/OFF hint function and its translation phrases.
// 1.65 - Move Extra Lights ON/OFF hints into TAB translations; TAB owns
//        TAB+F, panel toggling, PData checks and preference writes. Keep
//        the panel itself English-only. No preference-change forward.
// 1.64 - Remove the generic preference-change forward. Consumers read the
//        Steam2-keyed StringMap directly through RBS_TAB_GetPreference.
//        TAB remains the sole owner of membership checks and preference writes.
// 1.63 - Own shared Steam2-keyed string preferences and ClientPrefs fallback.
//        Add generic GetPreference native and preference-change forward.
//        Move Extra Lights TAB+F synchronization, hints and member gating here;
//        make sm_tab a dynamic roster/Extra Lights menu. Keep panel English.
// 1.62 - Mark ShowTabPanel public to match its forward declaration and remove
//        SourcePawn warning 245. Keep sm_tab panel text hardcoded in English;
//        no panel phrase translations added. No gameplay behavior changed.
// 1.61 - Add the sm_tab console command to display a read-only panel listing
//        the existing TAB gestures. No gameplay or membership behavior changed.
// 1.60 - Require holding TAB and double-tapping E within 0.40 seconds to
//        drop the held item. Consume both E presses; keep TAB + Shove,
//        roster, glows, membership checks and other behavior unchanged.
// 1.59 - Report confirmed gives and both exchange directions to optional
//        Announce entity native; keep item handling and membership unchanged.
// 1.58 - Keep only equipment hints, membership denial, and roster/admin text.
//        MOTD owns the two instructional chat tips; use a shorter member notice.
// 1.57 - Move the two TAB chat tips to RBS MOTD. Require confirmed group
//        membership for roster, glows, drop and exchange; warn privately
//        on denied gestures. Keep ordinary controls and roster timing.
// 1.56 - Increase the independent per-player chat tip cooldown to 5 minutes.
//        Keep the roster cooldown at 10 seconds.
// 1.55 - Add the standard green [RBS TAB] prefix to both chat tips.
// 1.54 - Keep TAB + Use for held-item drops; restore TAB + Shove for
//        manual gives, bot requests and bot exchanges. Human targets can
//        only receive items. Add two localized chat tips on a long TAB
//        hold, with an independent 10-second per-player cooldown.
// 1.53 - Move survivor glows into RBS Vocalize 2.5. Delegate the existing
//        triple-tap gesture; keep roster, equipment and their timing intact.
// 1.52 - Mark FinalizeTabTapSequence public to match its forward declaration
//        and remove SourcePawn warning 245. No gameplay behavior changed.
// 1.51 - Separate TAB gestures: exactly two quick taps show the roster
//        (still subject to its cooldown); three or more quick taps toggle
//        survivor glows. Single taps do nothing. Equipment handling is kept.
// 1.50 - Increase the close-range glow cutoff from 100 to 250 units.
//        Keep the once-per-second proximity check and roster cooldown.
// 1.49 - Simplify proximity handling: check once per second and switch
//        each survivor glow fully off within 100 units, back on when farther.
//        No smooth fade or high-frequency updates.
// 1.48 - Add distance-based survivor glow fade: fully visible at/after
//        500 units and fully faded at/inside 100 units, with third-strike
//        white glows fading as well.
// 1.47 - Correct the vanilla teammate glow color to RGB(77, 102, 255).
//        Restore the independent 10-second roster cooldown; glow switching
//        remains available on every double-tap.
// 1.46 - Replace the green survivor glow with the vanilla blue glow; keep
//        third-strike survivors white and preserve TAB controls.
// 1.45 - Restore the 10-second roster cooldown independently of the glow
//        switch. Every double-tap toggles glows; roster respects cooldown.
// 1.44 - Move the survivor glow switch to the same double-tap trigger as
//        the roster. Each double-tap toggles glows and shows the roster;
//        temporarily remove the roster cooldown. Preserve TAB + Use equipment.
// 1.43 - Make survivor glows a TAB toggle: tap once to show and tap again
//        to hide. Glows remain active after TAB is released and refresh in
//        the background; retain double-tap roster and TAB + Use equipment.
// 1.42 - Consolidate equipment actions onto TAB + Use (IN_USE): drop when
//        not aiming at a survivor; give to eligible humans; request, give
//        or exchange with bots. Remove the custom Fast Switch command.
// 1.41 - Tried a dedicated Fast Switch command for drops; superseded by the
//        unified TAB + Use handling in 1.42. Initialize TAB state before
//        processing equipment input so simultaneous presses are not lost.
// 1.40 - Detect TAB + Fast Switch through the exact lastinv command instead
//        of weapon-selection entity changes. Number keys and other weapon
//        selection binds no longer trigger drops. Preserve normal lastinv
//        behavior and TAB + Shove transfers.
// 1.39 - Shorten both private equipment hints to concise control labels:
//        TAB + Fast Switch drops the held item; TAB + Shove gives, requests
//        or exchanges equipment. No equipment input behavior changes.
// 1.38 - Move standalone item drops from TAB + Shove to TAB + Fast Switch
//        (weapon-selection input). TAB + Shove only gives, requests or
//        exchanges equipment; no target or occupied human slot is a no-op.
//        Preserve normal weapon selection and one action per gesture.
// 1.37 - Remove RBS Announce integration for TAB item gives and exchanges;
//        retain private control hints, roster, vocalizations and glows.
// 1.36 - Restore green private survivor TAB glows regardless of health;
//        third-strike (black-and-white) survivors always glow white.
// 1.35 - Color private survivor TAB glows by permanent health (green 40+,
//        yellow 25-39, red below 25); third-strike white always wins.
//        Downed survivors are red; hanging survivors use pre-incap health.
// 1.34 - Display equipment drop help as a private localized hint without
//        the RBS TAB prefix. Giving hints and chat roster unchanged.
// 1.33 - Native SourceMod localization in 12 languages for equipment help,
//        roster points and player-facing debug responses. Preserve private
//        hints, chat colors, technical roster fields and all gameplay.
// 1.32 - Remove embedded Portuguese and Spanish equipment messages and
//        language selection branches; retain English chat and hint text.
//        Preserve roster language codes as player metadata.
// 1.31 - Move all target HP hints to RBS Vocalize; retain TAB survivor glows
//        (including white third-strike glows), roster and equipment controls.
// 1.30 - Shorten private giving hint to controls only in all languages.
//        Announce both directions of each confirmed bot exchange using
//        the original item classnames; preserve optional Announce integration.
// 1.29 - Optional Announce item-give native after confirmed direct transfers
//        in either direction; raw classname and actual giver/receiver names.
//        Human giving instructions now use the private health-style hint,
//        protected briefly from TAB HP refreshes. Drop chat help unchanged.
// 1.28 - Human giving uses direct survivor speech inputs: Take this on the
//        human donor, Thanks on the bot recipient. Avoid vocalize command
//        routing/listeners for these lines; preserve all item actions.
// 1.27 - Prioritize giving into an empty held slot before bot exchanges.
//        Each fresh TAB + Shove press selects at most one action, with no
//        fall-through or retry after an attempted drop, give, or exchange.
// 1.26 - Allow direct human-to-human giving into an empty held slot; human
//        donors vocalize Take this, human recipients get private localized
//        giving help, and bot recipients retain Thanks. Human occupied slots
//        retain normal drop behavior; requests and exchanges remain bot-only.
// 1.25 - Exchange any two items in the same occupied held slot, including
//        identical item types; retain original entity and ownership checks.
// 1.24 - Different held-slot items are exchanged by dropping both originals
//        and equipping the opposite entity references; best-effort rollback
//        on failure, with primary reserve ammunition carried across.
// 1.23 - Direct player-to-bot giving into empty slots, using the same
//        entity-preserving transfer as bot-to-player giving; shorter drop help.
// 1.22 - Missing-slot bot requests give the original item directly to the player;
//        different-item requests still drop the bot item onto the ground.
// 1.21 - TAB + fresh Shove: drop held item, request bot equipment by slot
//        priority, request a different held-slot item, or give to an empty bot slot.
// 1.20 - Immediate TAB input, native-model private survivor outlines and HP.
// Dependencies: SourceMod, ClientPrefs (legacy migration only), SDKTools, SDKHooks, MultiColors, Left4DHooks, RBS PData.
// RBS Vocalize preferences (including mark_commands, automark and scan_items) are exposed through RBS_TAB_GetPreference.
// No explicit sound playback/downloads; equipment uses native survivor vocalizations.
// Other plugins' global survivor glows are not modified by this plugin.
#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <clientprefs>
#include <sdktools>
#include <sdkhooks>
#include <left4dhooks>
#include <multicolors>
#include <l4d2_rbs_pdata>

#define PLUGIN_VERSION "1.161"
#define CHAT_PREFIX "\x05[RBS TAB]\x01"

#define TRACE_DISTANCE 3000.0
#define TRACE_HULL_SIZE 12.0
#define TAB_EQUIP_PICKUP_PROXIMITY_RADIUS 64.0
#define TAB_TAP_MAX_DURATION 0.25 // A valid tap must be shorter than this.
#define TAB_TAP_SEQUENCE_WINDOW 0.40
#define TAB_EQUIP_DOUBLE_TAP_WINDOW 0.40
#define ROSTER_COOLDOWN 10.0
#define TAB_MEMBER_CHAT_COOLDOWN 10.0
#define TAB_NONMEMBER_DENIED_SOUND "ambient/alarms/klaxon1.wav"
#define PLAYER_LIST_LINE_LIMIT 78
#define PLAYER_LIST_SEPARATOR_LENGTH PLAYER_LIST_LINE_LIMIT
#define MAX_ROSTER_MESSAGE 192
#define TAB_SURVIVOR_CHARACTER_COUNT 8
#define TAB_TEAM_SURVIVOR 2

static const char g_sTabSurvivorNames[TAB_SURVIVOR_CHARACTER_COUNT][] =
{
    "Nick", "Rochelle", "Coach", "Ellis",
    "Bill", "Zoey", "Francis", "Louis"
};

static const char g_sTabSurvivorModels[TAB_SURVIVOR_CHARACTER_COUNT][] =
{
    "models/survivors/survivor_gambler.mdl",
    "models/survivors/survivor_producer.mdl",
    "models/survivors/survivor_coach.mdl",
    "models/survivors/survivor_mechanic.mdl",
    "models/survivors/survivor_namvet.mdl",
    "models/survivors/survivor_teenangst.mdl",
    "models/survivors/survivor_biker.mdl",
    "models/survivors/survivor_manager.mdl"
};

int g_iTabStockModelIds[TAB_SURVIVOR_CHARACTER_COUNT];

#if !defined IN_SCORE
#define IN_SCORE (1 << 16)
#endif

#define TAB_EQUIP_SLOT_COUNT 5

// Same missing-slot priority as legacy BTransfer: pills, grenade, backpack,
// secondary, primary. At most one item action per fresh equipment press.
static const int g_iTabEquipSlotPriority[TAB_EQUIP_SLOT_COUNT] = {4, 2, 3, 1, 0};
bool g_bTabEquipUseDown[MAXPLAYERS + 1];
int g_iTabEquipUseTapCount[MAXPLAYERS + 1];
float g_fLastTabEquipUseTapAt[MAXPLAYERS + 1];
bool g_bTabEquipSuppressUse[MAXPLAYERS + 1];
bool g_bTabEquipShoveDown[MAXPLAYERS + 1];
bool g_bTabEquipSuppressShove[MAXPLAYERS + 1];
bool g_bTabEquipUsed[MAXPLAYERS + 1];
int g_iTabEquipCycleCursor[MAXPLAYERS + 1];

bool g_bDebug = false;
bool g_bTabLateLoad;
bool g_bTabDown[MAXPLAYERS + 1]; // Physical TAB key state.
bool g_bTabPanelOpen[MAXPLAYERS + 1];
// Runtime cache of the DB-only master switch; never reset on round changes.
bool g_bTabMenuDisabled[MAXPLAYERS + 1];
float g_fTabPressedAt[MAXPLAYERS + 1];
float g_fLastTapAt[MAXPLAYERS + 1];
int g_iTabTapCount[MAXPLAYERS + 1];
float g_fNextRosterAt[MAXPLAYERS + 1];
float g_fNextTabMemberChatAt[MAXPLAYERS + 1];

#define TAB_DISABLE_MENU_PREFERENCE_KEY "disable_menu"
#define EXTRA_LIGHT_PREFERENCE_KEY "extra_light"
#define LASER_MODE_PREFERENCE_KEY "laser_mode"
#define SNIPER_PENETRATION_PREFERENCE_KEY "sniper_penetration"
#define AMMO_PICKUP_PREFERENCE_KEY "ammo_pickup"
#define AUTO_RELOAD_DELAY_PREFERENCE_KEY "auto_reload_delay"
#define BREAK_WALLS_PREFERENCE_KEY "break_walls"
#define INCAP_AUTO_REVIVE_PREFERENCE_KEY "incap_auto_revive"
#define INCAP_CRAWL_PREFERENCE_KEY "incap_crawl"
#define INCAP_ACTION_PREFERENCE_KEY "incap_action"
#define INCAP_BOT_RESCUE_PREFERENCE_KEY "bot_rescue"
#define INCAP_BOT_PREFERENCE_KEY "incap_bot"
#define RELOAD_SPEED_PREFERENCE_KEY "reload_speed"
#define HEAL_SPEED_PREFERENCE_KEY "heal_speed"
#define RAGDOLL_COMMON_FORCE_PREFERENCE_KEY "ragdoll_common_force"
#define RAGDOLL_SPECIAL_FORCE_PREFERENCE_KEY "ragdoll_special_force"
#define RAGDOLL_COMMON_GIB_PREFERENCE_KEY "ragdoll_common_gib"
#define RAGDOLL_GIB_MODE_OFF "off"
#define RAGDOLL_GIB_MODE_ALWAYS "always"
#define RAGDOLL_GIB_MODE_FULL "full"
#define RAGDOLL_FORCE_STEP_PERCENT 50
#define RAGDOLL_FORCE_MAX_PERCENT 300
#define BOTS_FASTER_REACTION_PREFERENCE_KEY "bots_faster_reaction"
#define BOTS_SECURE_REVIVE_PREFERENCE_KEY "bots_secure_revive"
#define BOTS_SECURE_INCAP_PREFERENCE_KEY "bots_secure_incap"
#define BOTS_SECURE_STAGGER_PREFERENCE_KEY "bots_secure_stagger"
#define NOTIFY_CHAT_SOUND_PREFERENCE_KEY "notify_chat_sound"
#define NOTIFY_FRIENDLY_FIRE_PREFERENCE_KEY "notify_friendly_fire"
#define NOTIFY_ITEM_USE_PREFERENCE_KEY "notify_item_use"
#define NOTIFY_TEAM_SUPPORT_PREFERENCE_KEY "notify_team_support"
#define NOTIFY_ZOMBIE_KILL_PREFERENCE_KEY "notify_zombie_kill"
#define NOTIFY_MAP_EVENTS_PREFERENCE_KEY "notify_map_events"
#define NOTIFY_PLAYER_JOIN_PREFERENCE_KEY "notify_player_join"

#define NOTIFY_ZOMBIE_KILL_MODE_OFF "off"
#define NOTIFY_ZOMBIE_KILL_MODE_ALWAYS "always"
#define NOTIFY_ZOMBIE_KILL_MODE_DOMINATION "domination"
#define FF_REFLECT_NON_MEMBER_PREFERENCE_KEY "ff_reflect_non_member"
#define FF_INCAP_FIRE_PREFERENCE_KEY "ff_incap_fire"
#define FF_BULLET_MODE_PREFERENCE_KEY "ff_bullet_mode"
#define FF_MELEE_MODE_PREFERENCE_KEY "ff_melee_mode"
#define FF_EXPLOSIVE_MODE_PREFERENCE_KEY "ff_explosive_mode"
#define FF_FIRE_MODE_PREFERENCE_KEY "ff_fire_mode"
#define FF_MODE_OFF "off"
#define FF_MODE_GRACE "grace"
#define FF_MODE_NULLIFY "nullify"
#define FF_MODE_HEAT "heat"
#define VOCALIZE_ENABLED_PREFERENCE_KEY "vocalize_enabled"
#define VOCALIZE_CHAT_PREFERENCE_KEY "vocalize_chat"
#define GLOW_AND_MARK_PREFERENCE_KEY "glow_and_mark"
#define LEGACY_GLOW_MARK_PREFERENCE_KEY "glow_mark"
#define HP_HINT_PREFERENCE_KEY "hp_hint"
#define LEGACY_TEAM_GLOW_PREFERENCE_KEY "team_glow"
#define GLOW_TIME_PREFERENCE_KEY "glow_time"
#define GLOW_COLOR_PREFERENCE_KEY "glow_color"
#define VOCALIZE_PARROT_PREFERENCE_KEY "vocalize_parrot"
#define VOCALIZE_COMMANDS_PREFERENCE_KEY "vocalize_commands"
#define MARK_COMMANDS_PREFERENCE_KEY "mark_commands"
#define AUTOMARK_PREFERENCE_KEY "automark"
#define SCAN_ITEMS_PREFERENCE_KEY "scan_items"
#define SPRAY_ENABLED_PREFERENCE_KEY "spray_enabled"
#define SPRAY_SPAM_PREFERENCE_KEY "spray_spam"
#define SPRAY_KEEP_PREFERENCE_KEY "spray_keep"
#define SPRAY_MARK_PREFERENCE_KEY "spray_mark"
#define TAB_SHORTCUT_PLAYERS_PREFERENCE_KEY "tab_shortcut_players"
#define TAB_SHORTCUT_DROP_PREFERENCE_KEY "tab_shortcut_drop"
#define TAB_SHORTCUT_SHARE_PREFERENCE_KEY "tab_shortcut_share"
#define TAB_SHORTCUT_CYCLE_PREFERENCE_KEY "tab_shortcut_cycle"
#define TAB_SHORTCUT_DEPOSIT_PREFERENCE_KEY "tab_shortcut_deposit"
#define VOTE_AFK_BYPASS_PREFERENCE_KEY "vote_afk_bypass"
#define VOTE_RANK_BYPASS_PREFERENCE_KEY "vote_rank_bypass"
#define VOTE_KICK_PROTECTION_PREFERENCE_KEY "vote_kick_protection"
#define VOTE_DIFFICULTY_PROTECTION_PREFERENCE_KEY "vote_difficulty_protection"
#define VOTE_RESTART_PROTECTION_PREFERENCE_KEY "vote_restart_protection"
#define VOTE_CAMPAIGN_PROTECTION_PREFERENCE_KEY "vote_campaign_protection"
#define VOTE_LOBBY_PROTECTION_PREFERENCE_KEY "vote_lobby_protection"
#define VOTE_CHAPTER_PROTECTION_PREFERENCE_KEY "vote_chapter_protection"
#define VOTE_ALLTALK_PROTECTION_PREFERENCE_KEY "vote_alltalk_protection"
#define VOTE_MAP_PROTECTION_PREFERENCE_KEY "vote_map_protection"
#define VOTE_HARDMODE_PROTECTION_PREFERENCE_KEY "vote_hardmode_protection"
#define AFTERHOURS_NO_INVISIBLE_WALLS_PREFERENCE_KEY "afterhours_no_inv_walls"
#define AFTERHOURS_UNLIMITED_JUMP_PREFERENCE_KEY "afterhours_unlimited_jump"
#define AFTERHOURS_LEDGE_PROTECTION_PREFERENCE_KEY "afterhours_ledge_guard"
#define AFTERHOURS_NO_FALL_DAMAGE_PREFERENCE_KEY "afterhours_no_fall_damage"
#define AFTERHOURS_SUPER_BHOP_PREFERENCE_KEY "afterhours_super_bhop"
#define AFTERHOURS_RESPAWN_PREFERENCE_KEY "afterhours_respawn"
#define AFTERHOURS_START_HHMM 300
#define AFTERHOURS_END_HHMM 800
#define LASER_MODE_COOKIE_NAME "rbs_laser_mode"
#define SNIPER_PENETRATION_COOKIE_NAME "rbs_sniper_penetration"
#define AMMO_PICKUP_COOKIE_NAME "rbs_ammo_pickup"
#define AUTO_RELOAD_DELAY_COOKIE_NAME "rbs_auto_reload_delay"
#define LEGACY_SCOPE_PENETRATION_COOKIE_NAME "rbs_scope_penetration"
#define LEGACY_AWP_HITKILL_COOKIE_NAME "rbs_awp_hitkill"
#define LEGACY_AMMO_PACKS_COOKIE_NAME "rbs_ammo_packs"
#define LEGACY_M60_GL_REFILL_COOKIE_NAME "rbs_m60_gl_refill"
#define BREAK_WALLS_COOKIE_NAME "rbs_break_walls"
#define RELOAD_SPEED_COOKIE_NAME "rbs_reload_speed"
#define BOTS_FASTER_REACTION_COOKIE_NAME "rbs_bots_faster_reaction"
#define BOTS_SECURE_REVIVE_COOKIE_NAME "rbs_bots_secure_revive"
#define BOTS_SECURE_INCAP_COOKIE_NAME "rbs_bots_secure_incap"
#define BOTS_SECURE_STAGGER_COOKIE_NAME "rbs_bots_secure_stagger"
#define VOCALIZE_ENABLED_COOKIE_NAME "rbs_vocalize_enabled"
#define VOCALIZE_CHAT_COOKIE_NAME "rbs_vocalize_chat"
#define GLOW_AND_MARK_COOKIE_NAME "rbs_glow_and_mark"
#define LEGACY_GLOW_MARK_COOKIE_NAME "rbs_glow_mark"
#define HP_HINT_COOKIE_NAME "rbs_hp_hint"
#define LEGACY_TEAM_GLOW_COOKIE_NAME "rbs_team_glow"
#define GLOW_TIME_COOKIE_NAME "rbs_glow_time"
#define GLOW_COLOR_COOKIE_NAME "rbs_glow_color"
#define GLOW_TIME_DEFAULT_MINUTES 3
#define GLOW_TIME_MAX_MINUTES 10
#define VOCALIZE_PARROT_COOKIE_NAME "rbs_vocalize_parrot"
#define VOCALIZE_COMMANDS_COOKIE_NAME "rbs_vocalize_commands"
#define MARK_COMMANDS_COOKIE_NAME "rbs_mark_commands"
#define AUTOMARK_COOKIE_NAME "rbs_automark"
#define SCAN_ITEMS_COOKIE_NAME "rbs_scan_items"
#define SPRAY_ENABLED_COOKIE_NAME "rbs_spray_enabled"
#define SPRAY_SPAM_COOKIE_NAME "rbs_spray_spam"
#define SPRAY_KEEP_COOKIE_NAME "rbs_spray_keep"
#define SPRAY_MARK_COOKIE_NAME "rbs_spray_mark"
#define TAB_SHORTCUT_PLAYERS_COOKIE_NAME "rbs_tab_shortcut_players"
#define TAB_SHORTCUT_DROP_COOKIE_NAME "rbs_tab_shortcut_drop"
#define TAB_SHORTCUT_SHARE_COOKIE_NAME "rbs_tab_shortcut_share"
#define TAB_SHORTCUT_CYCLE_COOKIE_NAME "rbs_tab_shortcut_cycle"
#define TAB_SHORTCUT_DEPOSIT_COOKIE_NAME "rbs_tab_shortcut_deposit"
#define AFTERHOURS_NO_INVISIBLE_WALLS_COOKIE_NAME "rbs_afterhours_no_inv_walls"
#define AFTERHOURS_UNLIMITED_JUMP_COOKIE_NAME "rbs_afterhours_unlimited_jump"
#define AFTERHOURS_LEDGE_PROTECTION_COOKIE_NAME "rbs_afterhours_ledge_guard"
#define AFTERHOURS_NO_FALL_DAMAGE_COOKIE_NAME "rbs_afterhours_no_fall_damage"
#define AFTERHOURS_SUPER_BHOP_COOKIE_NAME "rbs_afterhours_super_bhop"
#define AFTERHOURS_RESPAWN_COOKIE_NAME "rbs_afterhours_respawn"
#define GLOW_COLOR_DEFAULT "blue"
#define LASER_MODE_OFF "false"
#define LASER_MODE_REALISM "realism"
#define LASER_MODE_ALWAYS "always"
#define RELOAD_SPEED_STEP_PERCENT 25
#define RELOAD_SPEED_MAX_PERCENT 300
#define HEAL_SPEED_STEP_PERCENT 25
#define HEAL_SPEED_MAX_PERCENT 400
#define EXTRA_LIGHT_COOKIE_NAME "rbs_light_extra_ambient"
#define TAB_PREFERENCE_RESTORE_INTERVAL 1.0
#define TAB_DATABASE_CONFIG "gamesdb"
#define TAB_PREFERENCE_DATABASE_TABLE "l4d2_tab"
#define TAB_DATABASE_RETRY_INTERVAL 5.0
#define TAB_PREFERENCE_FLUSH_DELAY 0.20
#define TAB_PREFERENCE_FLUSH_RETRY_INTERVAL 5.0
#define TAB_PREFERENCE_KEY_MAX 128
#define TAB_PREFERENCE_VALUE_MAX 512

StringMap g_hTabPreferences = null;
StringMap g_hTabPendingPreferenceWrites = null;
bool g_bTabPreferenceSchemaReady = false;
bool g_bTabPreferenceSchemaConnectPending = false;
bool g_bTabPreferenceFlushConnectPending = false;
bool g_bTabPreferenceDatabaseLoaded[MAXPLAYERS + 1];
bool g_bTabPreferenceDatabaseLoadPending[MAXPLAYERS + 1];
float g_fTabPreferenceDatabaseNextLoadAttempt[MAXPLAYERS + 1];
Handle g_hTabPreferenceSchemaRetryTimer = null;
Handle g_hTabPreferenceFlushTimer = null;
Cookie g_hExtraLightCookie = null;
Cookie g_hLaserModeCookie = null;
Cookie g_hSniperPenetrationCookie = null;
Cookie g_hAmmoPickupCookie = null;
Cookie g_hAutoReloadDelayCookie = null;
Cookie g_hLegacyScopePenetrationCookie = null;
Cookie g_hLegacyAwpHitkillCookie = null;
Cookie g_hLegacyAmmoPacksCookie = null;
Cookie g_hLegacyM60GLRefillCookie = null;
Cookie g_hBreakWallsCookie = null;
Cookie g_hReloadSpeedCookie = null;
Cookie g_hBotsFasterReactionCookie = null;
Cookie g_hBotsSecureReviveCookie = null;
Cookie g_hBotsSecureIncapCookie = null;
Cookie g_hBotsSecureStaggerCookie = null;
Cookie g_hVocalizeEnabledCookie = null;
Cookie g_hVocalizeChatCookie = null;
Cookie g_hGlowAndMarkCookie = null;
Cookie g_hLegacyGlowMarkCookie = null;
Cookie g_hHpHintCookie = null;
Cookie g_hLegacyTeamGlowCookie = null;
Cookie g_hGlowTimeCookie = null;
Cookie g_hGlowColorCookie = null;
Cookie g_hVocalizeParrotCookie = null;
Cookie g_hVocalizeCommandsCookie = null;
Cookie g_hMarkCommandsCookie = null;
Cookie g_hAutoMarkCookie = null;
Cookie g_hScanItemsCookie = null;
Cookie g_hSprayEnabledCookie = null;
Cookie g_hSpraySpamCookie = null;
Cookie g_hSprayKeepCookie = null;
Cookie g_hSprayMarkCookie = null;
Cookie g_hTabShortcutPlayersCookie = null;
Cookie g_hTabShortcutDropCookie = null;
Cookie g_hTabShortcutShareCookie = null;
Cookie g_hTabShortcutCycleCookie = null;
Cookie g_hTabShortcutDepositCookie = null;
Cookie g_hAfterHoursNoInvisibleWallsCookie = null;
Cookie g_hAfterHoursUnlimitedJumpCookie = null;
Cookie g_hAfterHoursLedgeProtectionCookie = null;
Cookie g_hAfterHoursNoFallDamageCookie = null;
Cookie g_hAfterHoursSuperBhopCookie = null;
Cookie g_hAfterHoursRespawnCookie = null;
Handle g_hPreferenceRestoreTimer[MAXPLAYERS + 1];
bool g_bExtraLightPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bLaserModePreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bSniperPenetrationPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bAmmoPickupPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bAutoReloadDelayPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bBreakWallsPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bReloadSpeedPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bBotsFasterReactionPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bBotsSecureRevivePreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bBotsSecureIncapPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bBotsSecureStaggerPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bVocalizeEnabledPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bVocalizeChatPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bGlowAndMarkPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bHpHintPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bGlowTimePreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bGlowColorPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bVocalizeParrotPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bVocalizeCommandsPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bMarkCommandsPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bAutoMarkPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bScanItemsPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bSprayEnabledPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bSpraySpamPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bSprayKeepPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bSprayMarkPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bTabShortcutPlayersPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bTabShortcutDropPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bTabShortcutSharePreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bTabShortcutCyclePreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bTabShortcutDepositPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bAfterHoursNoInvisibleWallsPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bAfterHoursUnlimitedJumpPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bAfterHoursLedgeProtectionPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bAfterHoursNoFallDamagePreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bAfterHoursSuperBhopPreferenceLoadResolved[MAXPLAYERS + 1];
bool g_bAfterHoursRespawnPreferenceLoadResolved[MAXPLAYERS + 1];

// Per-client menu previews. These never represent or overwrite actual preferences.
bool g_bTabLocalExtraLight[MAXPLAYERS + 1];
char g_sTabLocalLaserMode[MAXPLAYERS + 1][32];
bool g_bTabLocalSniperPenetration[MAXPLAYERS + 1];
bool g_bTabLocalAmmoPickup[MAXPLAYERS + 1];
int g_iTabLocalAutoReloadDelay[MAXPLAYERS + 1];
bool g_bTabLocalBreakWalls[MAXPLAYERS + 1];
bool g_bTabLocalIncapAutoRevive[MAXPLAYERS + 1];
bool g_bTabLocalIncapCrawl[MAXPLAYERS + 1];
bool g_bTabLocalIncapAction[MAXPLAYERS + 1];
bool g_bTabLocalIncapBotRescue[MAXPLAYERS + 1];
bool g_bTabLocalIncapBot[MAXPLAYERS + 1];
int g_iTabLocalReloadSpeedPercent[MAXPLAYERS + 1];
int g_iTabLocalHealSpeedPercent[MAXPLAYERS + 1];
int g_iTabLocalRagdollCommonForcePercent[MAXPLAYERS + 1];
int g_iTabLocalRagdollSpecialForcePercent[MAXPLAYERS + 1];
char g_sTabLocalRagdollCommonGibMode[MAXPLAYERS + 1][16];
bool g_bTabLocalBotsFasterReaction[MAXPLAYERS + 1];
bool g_bTabLocalBotsSecureRevive[MAXPLAYERS + 1];
bool g_bTabLocalBotsSecureIncap[MAXPLAYERS + 1];
bool g_bTabLocalBotsSecureStagger[MAXPLAYERS + 1];
bool g_bTabLocalNotifyChatSound[MAXPLAYERS + 1];
bool g_bTabLocalNotifyFriendlyFire[MAXPLAYERS + 1];
bool g_bTabLocalNotifyItemUse[MAXPLAYERS + 1];
bool g_bTabLocalNotifyTeamSupport[MAXPLAYERS + 1];
char g_sTabLocalNotifyZombieKillMode[MAXPLAYERS + 1][16];
bool g_bTabLocalNotifyMapEvents[MAXPLAYERS + 1];
bool g_bTabLocalNotifyPlayerJoin[MAXPLAYERS + 1];
bool g_bTabLocalFriendlyFireReflectNonMember[MAXPLAYERS + 1];
char g_sTabLocalFriendlyFireIncapFire[MAXPLAYERS + 1][16];
char g_sTabLocalFriendlyFireBulletMode[MAXPLAYERS + 1][16];
char g_sTabLocalFriendlyFireMeleeMode[MAXPLAYERS + 1][16];
char g_sTabLocalFriendlyFireExplosiveMode[MAXPLAYERS + 1][16];
char g_sTabLocalFriendlyFireFireMode[MAXPLAYERS + 1][16];
bool g_bTabLocalVocalizeEnabled[MAXPLAYERS + 1];
bool g_bTabLocalVocalizeChat[MAXPLAYERS + 1];
bool g_bTabLocalGlowAndMark[MAXPLAYERS + 1];
bool g_bTabLocalHpHint[MAXPLAYERS + 1];
int g_iTabLocalGlowTimeMinutes[MAXPLAYERS + 1];
char g_sTabLocalGlowColor[MAXPLAYERS + 1][16];
bool g_bTabLocalVocalizeParrot[MAXPLAYERS + 1];
bool g_bTabLocalVocalizeCommands[MAXPLAYERS + 1];
bool g_bTabLocalMarkCommands[MAXPLAYERS + 1];
bool g_bTabLocalAutoMark[MAXPLAYERS + 1];
bool g_bTabLocalScanItems[MAXPLAYERS + 1];
bool g_bTabLocalSprayEnabled[MAXPLAYERS + 1];
bool g_bTabLocalSpraySpam[MAXPLAYERS + 1];
bool g_bTabLocalSprayKeep[MAXPLAYERS + 1];
bool g_bTabLocalSprayMark[MAXPLAYERS + 1];
bool g_bTabLocalShortcutPlayers[MAXPLAYERS + 1];
bool g_bTabLocalShortcutDrop[MAXPLAYERS + 1];
bool g_bTabLocalShortcutShare[MAXPLAYERS + 1];
bool g_bTabLocalShortcutCycle[MAXPLAYERS + 1];
bool g_bTabLocalShortcutDeposit[MAXPLAYERS + 1];
bool g_bTabLocalVoteAfkBypass[MAXPLAYERS + 1];
bool g_bTabLocalVoteRankBypass[MAXPLAYERS + 1];
bool g_bTabLocalVoteKickProtection[MAXPLAYERS + 1];
bool g_bTabLocalVoteDifficultyProtection[MAXPLAYERS + 1];
bool g_bTabLocalVoteRestartProtection[MAXPLAYERS + 1];
bool g_bTabLocalVoteCampaignProtection[MAXPLAYERS + 1];
bool g_bTabLocalVoteLobbyProtection[MAXPLAYERS + 1];
bool g_bTabLocalVoteChapterProtection[MAXPLAYERS + 1];
bool g_bTabLocalVoteAllTalkProtection[MAXPLAYERS + 1];
bool g_bTabLocalVoteMapProtection[MAXPLAYERS + 1];
bool g_bTabLocalVoteHardModeProtection[MAXPLAYERS + 1];
bool g_bTabLocalAfterHoursNoInvisibleWalls[MAXPLAYERS + 1];
bool g_bTabLocalAfterHoursUnlimitedJump[MAXPLAYERS + 1];
bool g_bTabLocalAfterHoursLedgeProtection[MAXPLAYERS + 1];
bool g_bTabLocalAfterHoursNoFallDamage[MAXPLAYERS + 1];
bool g_bTabLocalAfterHoursSuperBhop[MAXPLAYERS + 1];
bool g_bTabLocalAfterHoursRespawn[MAXPLAYERS + 1];
char g_sClientSteam2[MAXPLAYERS + 1][32];
bool g_bRoundEnded;
bool g_bTargetDead[MAXPLAYERS + 1];

public Plugin myinfo =
{
    name = "l4d2_rbs_tab",
    author = "ribs",
    description = "TAB shortcuts, gestures, equipment and shared player preferences",
    version = PLUGIN_VERSION,
    url = ""
};

public Action Command_TabDebug(int client, int args);
public Action Command_TabPanel(int client, int args);
public Action Command_TabSay(int client, const char[] command, int argc);
public int TabPanelHandler(Menu menu, MenuAction action, int param1, int param2);
public int TabShortcutsMenuHandler(Menu menu, MenuAction action, int param1, int param2);
public int BlockMenuHandler(Menu menu, MenuAction action, int param1, int param2);
public int VotesMenuHandler(Menu menu, MenuAction action, int param1, int param2);
public int WeaponsMenuHandler(Menu menu, MenuAction action, int param1, int param2);
public int IncapMenuHandler(Menu menu, MenuAction action, int param1, int param2);
public int NotificationsMenuHandler(Menu menu, MenuAction action, int param1, int param2);
public int VocalizeMenuHandler(Menu menu, MenuAction action, int param1, int param2);
public int FriendlyFireMenuHandler(Menu menu, MenuAction action, int param1, int param2);
public int SpraysMenuHandler(Menu menu, MenuAction action, int param1, int param2);
public int RagdollMenuHandler(Menu menu, MenuAction action, int param1, int param2);
public int AfterHoursMenuHandler(Menu menu, MenuAction action, int param1, int param2);
public Action Timer_RestoreTabPreferences(Handle timer, any serial);
public Action Timer_RetryTabPreferenceSchema(Handle timer, any data);
public Action Timer_FlushTabPreferenceWrites(Handle timer, any data);
public void SQL_OnTabPreferenceSchemaConnect(Handle owner, Handle hndl, const char[] error, any data);
public void SQL_OnTabPreferenceLoadConnect(Handle owner, Handle hndl, const char[] error, any data);
public void SQL_OnTabPreferenceFlushConnect(Handle owner, Handle hndl, const char[] error, any data);
public Action Timer_ShowMemberThanksHint(Handle timer, any serial);
public any Native_RBS_TAB_GetPreference(Handle plugin, int numParams);
public any Native_RBS_TAB_ShowPanel(Handle plugin, int numParams);
void ShowTabPanel(int client);
void ShowTabShortcutsMenu(int client, bool synchronize);
public void ShowBlockMenu(int client, int firstItem);
void ShowVotesMenu(int client, bool synchronize, int firstItem);
void ShowWeaponsMenu(int client, bool synchronize);
void ShowIncapMenu(int client, bool synchronize, int firstItem);
void ShowNotificationsMenu(int client, bool synchronize, int firstItem);
void ShowVocalizeMenu(int client, bool synchronize, int firstItem);
void ShowFriendlyFireMenu(int client, bool synchronize, int firstItem);
void ShowSpraysMenu(int client, bool synchronize);
void ShowRagdollMenu(int client, bool synchronize);
void ShowAfterHoursMenu(int client, bool synchronize);
void ResetLocalTabPreferences(int client);
void SyncWeaponsMenuLocalValues(int client);
void SyncIncapMenuLocalValues(int client);
void SyncNotificationsMenuLocalValues(int client);
void SyncVocalizeMenuLocalValues(int client);
void SyncFriendlyFireMenuLocalValues(int client);
void SyncSpraysMenuLocalValues(int client);
void SyncRagdollMenuLocalValues(int client);
void SyncAfterHoursMenuLocalValues(int client);
void SyncTabShortcutsMenuLocalValues(int client);
void SyncVotesMenuLocalValues(int client);
void SyncAllTabMenuLocalValues(int client);
bool ReadRawBooleanTabPreference(int client, const char[] preference);
void NotifyTabPreferenceToggleDenied(int client);
void FinalizeTabTapSequence(int client);
bool TryLoadExtraLightPreference(int client);
bool TryLoadLaserModePreference(int client);
public bool TryLoadReloadSpeedPreference(int client);
public int ParseReloadSpeedPercent(const char[] value);
public void FormatReloadSpeedPreferenceValue(int percent, char[] value, int maxlen);
public void SetReloadSpeedPreference(int client, int percent);
bool TryLoadTabPreferences(int client);
void GetLaserModePreference(int client, char[] mode, int maxlen);
void SetLaserModePreference(int client, const char[] mode);
bool GetTabPreferenceValue(int client, const char[] preference, char[] value, int maxlen);
bool SetTabPreferenceValue(int client, const char[] preference, const char[] value);
bool GetTabSteam2Id(int client, char[] steam2, int maxlen);
void StartTabPreferenceRestoreTimer(int client);
void StopTabPreferenceRestoreTimer(int client);
public void PrepareTabPreferenceSchema();
public bool EnsureTabPreferenceTable(Database db);
public bool StartTabPreferenceDatabaseLoad(int client);
public void ScheduleTabPreferenceFlush(float delay);
public void StartTabPreferenceFlush();
public bool IsTabPreferenceWriteReady(const char[] steam2);
public bool HasReadyTabPreferenceWrites();
public void ClearTabPreferenceCacheForSteam2(const char[] steam2);
public void OverlayPendingTabPreferenceWrites(const char[] steam2);
public void CacheTabSteam2IdFromAuth(int client, const char[] auth);
void SetExtraLightPreference(int client, bool enabled);
bool GetExtraLightPreferenceEnabled(int client);
bool TryLoadBooleanTabPreference(int client, const char[] preference, Cookie cookie, bool &resolved);
public bool TryLoadMergedBooleanTabPreference(int client, const char[] preference, Cookie cookie, Cookie legacyCookieA, Cookie legacyCookieB, bool &resolved);
public bool TryLoadAutoReloadDelayPreference(int client);
public int ParseAutoReloadDelay(const char[] value);
public int ParseGlowTimeMinutes(const char[] value);
public void SetAutoReloadDelayPreference(int client, int delay);
bool TryLoadBooleanTabPreferenceDefault(int client, const char[] preference, Cookie cookie, bool &resolved, bool defaultValue);
bool TryLoadTabShortcutPreference(int client, const char[] preference, Cookie cookie, bool &resolved);
bool IsTabShortcutEnabled(int client, const char[] preference);
bool GetBooleanTabPreference(int client, const char[] preference);
void SetBooleanTabPreference(int client, const char[] preference, Cookie cookie, bool &resolved, bool enabled);
bool AreAllTabPreferencesLoaded(int client);
bool TryLoadGlowColorPreference(int client);
void SetGlowColorPreference(int client, const char[] color);
bool IsValidGlowColor(const char[] color);
void CycleGlowColor(char[] color, int maxlen);
void GetGlowColorPhraseKey(const char[] color, char[] phrase, int maxlen);
bool IsValidZombieKillNotificationMode(const char[] mode);
void CycleZombieKillNotificationMode(char[] mode, int maxlen);
void GetZombieKillNotificationModePhraseKey(const char[] mode, char[] phrase, int maxlen);
int ShowRosterWithCooldown(int client, bool checkMembership);

native void RBS_AnnounceTabTransfer(int giver, int receiver, int item);

public void GetGlowColorPhraseKey(const char[] color, char[] phrase, int maxlen)
{
    if (StrEqual(color, "red", false))
        strcopy(phrase, maxlen, "TAB_GlowColorRed");
    else if (StrEqual(color, "green", false))
        strcopy(phrase, maxlen, "TAB_GlowColorGreen");
    else if (StrEqual(color, "cyan", false))
        strcopy(phrase, maxlen, "TAB_GlowColorCyan");
    else if (StrEqual(color, "yellow", false))
        strcopy(phrase, maxlen, "TAB_GlowColorYellow");
    else if (StrEqual(color, "orange", false))
        strcopy(phrase, maxlen, "TAB_GlowColorOrange");
    else if (StrEqual(color, "purple", false))
        strcopy(phrase, maxlen, "TAB_GlowColorPurple");
    else if (StrEqual(color, "pink", false))
        strcopy(phrase, maxlen, "TAB_GlowColorPink");
    else
        strcopy(phrase, maxlen, "TAB_GlowColorBlue");
}

public void CycleGlowColor(char[] color, int maxlen)
{
    if (StrEqual(color, "blue", false))
        strcopy(color, maxlen, "red");
    else if (StrEqual(color, "red", false))
        strcopy(color, maxlen, "green");
    else if (StrEqual(color, "green", false))
        strcopy(color, maxlen, "cyan");
    else if (StrEqual(color, "cyan", false))
        strcopy(color, maxlen, "yellow");
    else if (StrEqual(color, "yellow", false))
        strcopy(color, maxlen, "orange");
    else if (StrEqual(color, "orange", false))
        strcopy(color, maxlen, "purple");
    else if (StrEqual(color, "purple", false))
        strcopy(color, maxlen, "pink");
    else
        strcopy(color, maxlen, "blue");
}

public bool IsValidZombieKillNotificationMode(const char[] mode)
{
    return StrEqual(mode, NOTIFY_ZOMBIE_KILL_MODE_OFF, false)
        || StrEqual(mode, NOTIFY_ZOMBIE_KILL_MODE_ALWAYS, false)
        || StrEqual(mode, NOTIFY_ZOMBIE_KILL_MODE_DOMINATION, false);
}

public void CycleZombieKillNotificationMode(char[] mode, int maxlen)
{
    if (StrEqual(mode, NOTIFY_ZOMBIE_KILL_MODE_OFF, false))
        strcopy(mode, maxlen, NOTIFY_ZOMBIE_KILL_MODE_ALWAYS);
    else if (StrEqual(mode, NOTIFY_ZOMBIE_KILL_MODE_ALWAYS, false))
        strcopy(mode, maxlen, NOTIFY_ZOMBIE_KILL_MODE_DOMINATION);
    else
        strcopy(mode, maxlen, NOTIFY_ZOMBIE_KILL_MODE_OFF);
}

public void GetZombieKillNotificationModePhraseKey(
    const char[] mode,
    char[] phrase,
    int maxlen
)
{
    if (StrEqual(mode, NOTIFY_ZOMBIE_KILL_MODE_OFF, false))
        strcopy(phrase, maxlen, "TAB_MenuNotifyModeOff");
    else if (StrEqual(mode, NOTIFY_ZOMBIE_KILL_MODE_DOMINATION, false))
        strcopy(phrase, maxlen, "TAB_MenuNotifyModeDomination");
    else
        strcopy(phrase, maxlen, "TAB_MenuNotifyModeAlways");
}

public bool IsValidFriendlyFireMode(const char[] mode, bool fireMode)
{
    if (StrEqual(mode, FF_MODE_OFF, false)
        || StrEqual(mode, FF_MODE_NULLIFY, false))
    {
        return true;
    }

    if (fireMode)
        return StrEqual(mode, FF_MODE_HEAT, false);

    return StrEqual(mode, FF_MODE_GRACE, false);
}

public void CycleFriendlyFireMode(char[] mode, int maxlen, bool fireMode)
{
    if (StrEqual(mode, FF_MODE_OFF, false))
        strcopy(mode, maxlen, fireMode ? FF_MODE_HEAT : FF_MODE_GRACE);
    else if (StrEqual(mode, fireMode ? FF_MODE_HEAT : FF_MODE_GRACE, false))
        strcopy(mode, maxlen, FF_MODE_NULLIFY);
    else
        strcopy(mode, maxlen, FF_MODE_OFF);
}

public void GetFriendlyFireModePhraseKey(const char[] mode, char[] phrase, int maxlen)
{
    if (StrEqual(mode, FF_MODE_GRACE, false))
        strcopy(phrase, maxlen, "TAB_FFModeGrace");
    else if (StrEqual(mode, FF_MODE_NULLIFY, false))
        strcopy(phrase, maxlen, "TAB_FFModeNullify");
    else if (StrEqual(mode, FF_MODE_HEAT, false))
        strcopy(phrase, maxlen, "TAB_FFModeHeat");
    else
        strcopy(phrase, maxlen, "TAB_MenuStateOff");
}

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
    g_bTabLateLoad = late;
    RegPluginLibrary("rbs_tab_marker_gesture");
    RegPluginLibrary("rbs_tab_preferences");
    CreateNative("RBS_TAB_GetPreference", Native_RBS_TAB_GetPreference);
    CreateNative("RBS_TAB_ShowPanel", Native_RBS_TAB_ShowPanel);
    MarkNativeAsOptional("RBS_AnnounceTabTransfer");
    return APLRes_Success;
}

public void OnPluginStart()
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        SetFailState("This plugin is for Left 4 Dead 2 only.");
    }

    LoadTranslations("l4d2_rbs_tab.phrases");
    PrecacheSound(TAB_NONMEMBER_DENIED_SOUND, true);

    if (g_bTabLateLoad)
    {
        PrecacheTabRosterModels();
    }

    g_hTabPreferences = new StringMap();
    g_hTabPendingPreferenceWrites = new StringMap();
    g_hExtraLightCookie = new Cookie(
        EXTRA_LIGHT_COOKIE_NAME,
        "RBS Extra Lights preference (0/1)",
        CookieAccess_Private
    );
    g_hLaserModeCookie = new Cookie(
        LASER_MODE_COOKIE_NAME,
        "RBS Laser mode preference (false/realism/always)",
        CookieAccess_Private
    );
    g_hSniperPenetrationCookie = new Cookie(
        SNIPER_PENETRATION_COOKIE_NAME,
        "RBS Sniper Penetration preference (0/1)",
        CookieAccess_Private
    );
    g_hAmmoPickupCookie = new Cookie(
        AMMO_PICKUP_COOKIE_NAME,
        "RBS Ammo Pickup preference (0/1)",
        CookieAccess_Private
    );
    g_hAutoReloadDelayCookie = new Cookie(
        AUTO_RELOAD_DELAY_COOKIE_NAME,
        "RBS background auto reload delay (0=OFF, 1-10 seconds)",
        CookieAccess_Private
    );

    // Legacy cookies are read-only migration sources; new writes go to
    // the TAB-owned gamesdb.l4d2_tab preference table.
    g_hLegacyScopePenetrationCookie = new Cookie(
        LEGACY_SCOPE_PENETRATION_COOKIE_NAME,
        "Legacy RBS Scope Penetration preference",
        CookieAccess_Private
    );
    g_hLegacyAwpHitkillCookie = new Cookie(
        LEGACY_AWP_HITKILL_COOKIE_NAME,
        "Legacy RBS AWP Hitkill preference",
        CookieAccess_Private
    );
    g_hLegacyAmmoPacksCookie = new Cookie(
        LEGACY_AMMO_PACKS_COOKIE_NAME,
        "Legacy RBS Ammo Packs preference",
        CookieAccess_Private
    );
    g_hLegacyM60GLRefillCookie = new Cookie(
        LEGACY_M60_GL_REFILL_COOKIE_NAME,
        "Legacy RBS M60/GL refill preference",
        CookieAccess_Private
    );
    g_hBreakWallsCookie = new Cookie(
        BREAK_WALLS_COOKIE_NAME,
        "RBS Break walls preference (0/1)",
        CookieAccess_Private
    );
    g_hReloadSpeedCookie = new Cookie(
        RELOAD_SPEED_COOKIE_NAME,
        "RBS universal weapon reload speed bonus (0.00-3.00 in 0.25 steps)",
        CookieAccess_Private
    );
    g_hBotsFasterReactionCookie = new Cookie(
        BOTS_FASTER_REACTION_COOKIE_NAME,
        "RBS Bots faster reaction preference (0/1)",
        CookieAccess_Private
    );
    g_hBotsSecureReviveCookie = new Cookie(
        BOTS_SECURE_REVIVE_COOKIE_NAME,
        "RBS Bots secure revive preference (0/1)",
        CookieAccess_Private
    );
    g_hBotsSecureIncapCookie = new Cookie(
        BOTS_SECURE_INCAP_COOKIE_NAME,
        "RBS Bots secure incap preference (0/1)",
        CookieAccess_Private
    );
    g_hBotsSecureStaggerCookie = new Cookie(
        BOTS_SECURE_STAGGER_COOKIE_NAME,
        "RBS Bots secure stagger preference (0/1)",
        CookieAccess_Private
    );
    g_hVocalizeEnabledCookie = new Cookie(
        VOCALIZE_ENABLED_COOKIE_NAME,
        "RBS Vocalize Enabled preference (0/1)",
        CookieAccess_Private
    );
    g_hVocalizeChatCookie = new Cookie(
        VOCALIZE_CHAT_COOKIE_NAME,
        "RBS Vocalize Chat preference (0/1)",
        CookieAccess_Private
    );
    g_hGlowAndMarkCookie = new Cookie(
        GLOW_AND_MARK_COOKIE_NAME,
        "RBS Vocalize Glow and Mark preference (0/1)",
        CookieAccess_Private
    );
    g_hLegacyGlowMarkCookie = new Cookie(
        LEGACY_GLOW_MARK_COOKIE_NAME,
        "Legacy RBS Vocalize Glow Mark preference (0/1)",
        CookieAccess_Private
    );
    g_hHpHintCookie = new Cookie(
        HP_HINT_COOKIE_NAME,
        "RBS Vocalize HP Hint preference (0/1)",
        CookieAccess_Private
    );
    g_hLegacyTeamGlowCookie = new Cookie(
        LEGACY_TEAM_GLOW_COOKIE_NAME,
        "Legacy RBS Vocalize Team Glow preference (0/1)",
        CookieAccess_Private
    );
    g_hGlowTimeCookie = new Cookie(
        GLOW_TIME_COOKIE_NAME,
        "RBS Vocalize Glow Time preference (0-10 minutes)",
        CookieAccess_Private
    );
    g_hGlowColorCookie = new Cookie(
        GLOW_COLOR_COOKIE_NAME,
        "RBS Vocalize Glow Color preference",
        CookieAccess_Private
    );
    g_hVocalizeParrotCookie = new Cookie(
        VOCALIZE_PARROT_COOKIE_NAME,
        "RBS Vocalize Parrot preference (0/1)",
        CookieAccess_Private
    );
    g_hVocalizeCommandsCookie = new Cookie(
        VOCALIZE_COMMANDS_COOKIE_NAME,
        "RBS Vocalize Commands preference (0/1)",
        CookieAccess_Private
    );
    g_hMarkCommandsCookie = new Cookie(
        MARK_COMMANDS_COOKIE_NAME,
        "RBS Mark Commands preference (0/1)",
        CookieAccess_Private
    );
    g_hAutoMarkCookie = new Cookie(
        AUTOMARK_COOKIE_NAME,
        "RBS AutoMark preference (0/1)",
        CookieAccess_Private
    );
    g_hScanItemsCookie = new Cookie(
        SCAN_ITEMS_COOKIE_NAME,
        "RBS Scan Items preference (0/1)",
        CookieAccess_Private
    );
    g_hSprayEnabledCookie = new Cookie(
        SPRAY_ENABLED_COOKIE_NAME,
        "RBS Spray enabled preference (0/1)",
        CookieAccess_Private
    );
    g_hSpraySpamCookie = new Cookie(
        SPRAY_SPAM_COOKIE_NAME,
        "RBS Spray spam preference (0/1; default ON)",
        CookieAccess_Private
    );
    g_hSprayKeepCookie = new Cookie(
        SPRAY_KEEP_COOKIE_NAME,
        "RBS Keep larger spray preference (0/1)",
        CookieAccess_Private
    );
    g_hSprayMarkCookie = new Cookie(
        SPRAY_MARK_COOKIE_NAME,
        "RBS Spray marks and bot commands preference (0/1)",
        CookieAccess_Private
    );
    g_hTabShortcutPlayersCookie = new Cookie(
        TAB_SHORTCUT_PLAYERS_COOKIE_NAME,
        "RBS TAB Players shortcut preference (0/1; default ON)",
        CookieAccess_Private
    );
    g_hTabShortcutDropCookie = new Cookie(
        TAB_SHORTCUT_DROP_COOKIE_NAME,
        "RBS TAB item drop shortcut preference (0/1; default ON)",
        CookieAccess_Private
    );
    g_hTabShortcutShareCookie = new Cookie(
        TAB_SHORTCUT_SHARE_COOKIE_NAME,
        "RBS TAB item sharing shortcut preference (0/1; default ON)",
        CookieAccess_Private
    );
    g_hTabShortcutCycleCookie = new Cookie(
        TAB_SHORTCUT_CYCLE_COOKIE_NAME,
        "RBS TAB item cycling shortcut preference (0/1; default ON)",
        CookieAccess_Private
    );
    g_hTabShortcutDepositCookie = new Cookie(
        TAB_SHORTCUT_DEPOSIT_COOKIE_NAME,
        "RBS TAB ground item deposit preference (0/1; default ON)",
        CookieAccess_Private
    );
    g_hAfterHoursNoInvisibleWallsCookie = new Cookie(
        AFTERHOURS_NO_INVISIBLE_WALLS_COOKIE_NAME,
        "RBS After Hours no invisible walls preference (0/1)",
        CookieAccess_Private
    );
    g_hAfterHoursUnlimitedJumpCookie = new Cookie(
        AFTERHOURS_UNLIMITED_JUMP_COOKIE_NAME,
        "RBS After Hours unlimited jump preference (0/1)",
        CookieAccess_Private
    );
    g_hAfterHoursLedgeProtectionCookie = new Cookie(
        AFTERHOURS_LEDGE_PROTECTION_COOKIE_NAME,
        "RBS After Hours ledge protection preference (0/1)",
        CookieAccess_Private
    );
    g_hAfterHoursNoFallDamageCookie = new Cookie(
        AFTERHOURS_NO_FALL_DAMAGE_COOKIE_NAME,
        "RBS After Hours fall damage immunity preference (0/1)",
        CookieAccess_Private
    );
    g_hAfterHoursSuperBhopCookie = new Cookie(
        AFTERHOURS_SUPER_BHOP_COOKIE_NAME,
        "RBS After Hours Super BHOP preference (0/1)",
        CookieAccess_Private
    );
    g_hAfterHoursRespawnCookie = new Cookie(
        AFTERHOURS_RESPAWN_COOKIE_NAME,
        "RBS After Hours respawn preference (0/1)",
        CookieAccess_Private
    );

    RegAdminCmd(
        "l4d2_rbs_tab",
        Command_TabDebug,
        ADMFLAG_ROOT,
        "Toggle RBS tab debug output."
    );

    RegConsoleCmd("sm_tab", Command_TabPanel, "Open the RBS TAB controls panel.");
    RegConsoleCmd("sm_menu", Command_TabPanel, "Open the RBS TAB controls panel.");
    RegConsoleCmd("sm_buy", Command_TabPanel, "Open the RBS TAB controls panel.");
    RegConsoleCmd("sm_bhop", Command_TabPanel, "Open the RBS TAB controls panel.");
    RegConsoleCmd("sm_shop", Command_TabPanel, "Open the RBS TAB controls panel.");
	RegConsoleCmd("sm_perks", Command_TabPanel, "Open the RBS TAB controls panel.");
	RegConsoleCmd("sm_perks", Command_TabPanel, "Open the RBS TAB controls panel.");
	RegConsoleCmd("sm_help", Command_TabPanel, "Open the RBS TAB controls panel.");

    AddCommandListener(Command_TabSay, "say");
    AddCommandListener(Command_TabSay, "say_team");


    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerSpawn, EventHookMode_Post);

    HookEvent("round_start", Event_RoundStart, EventHookMode_Post);
    HookEvent("round_end", Event_RoundEnd, EventHookMode_Post);
    HookEvent("player_team", Event_PlayerTeam, EventHookMode_Post);

    PrepareTabPreferenceSchema();

    for (int client = 1; client <= MaxClients; client++)
    {
        ResetTabClient(client, true);
        g_bTabLocalShortcutCycle[client] = true;
    g_bTabLocalShortcutDeposit[client] = true;
        if (IsHumanClient(client))
        {
            StartTabPreferenceDatabaseLoad(client);
            StartTabPreferenceRestoreTimer(client);
        }
    }
}

public void OnPluginEnd()
{
    delete g_hTabPreferenceSchemaRetryTimer;
    g_hTabPreferenceSchemaRetryTimer = null;
    delete g_hTabPreferenceFlushTimer;
    g_hTabPreferenceFlushTimer = null;
    for (int client = 1; client <= MaxClients; client++)
    {
        StopTabPreferenceRestoreTimer(client);
    }
    delete g_hTabPreferences;
    delete g_hTabPendingPreferenceWrites;
    if (g_hExtraLightCookie != null)
    {
        CloseHandle(g_hExtraLightCookie);
        g_hExtraLightCookie = null;
    }
    if (g_hLaserModeCookie != null)
    {
        CloseHandle(g_hLaserModeCookie);
        g_hLaserModeCookie = null;
    }
    if (g_hSniperPenetrationCookie != null)
    {
        CloseHandle(g_hSniperPenetrationCookie);
        g_hSniperPenetrationCookie = null;
    }
    if (g_hAmmoPickupCookie != null)
    {
        CloseHandle(g_hAmmoPickupCookie);
        g_hAmmoPickupCookie = null;
    }
    if (g_hAutoReloadDelayCookie != null)
    {
        CloseHandle(g_hAutoReloadDelayCookie);
        g_hAutoReloadDelayCookie = null;
    }
    if (g_hLegacyScopePenetrationCookie != null)
    {
        CloseHandle(g_hLegacyScopePenetrationCookie);
        g_hLegacyScopePenetrationCookie = null;
    }
    if (g_hLegacyAwpHitkillCookie != null)
    {
        CloseHandle(g_hLegacyAwpHitkillCookie);
        g_hLegacyAwpHitkillCookie = null;
    }
    if (g_hLegacyAmmoPacksCookie != null)
    {
        CloseHandle(g_hLegacyAmmoPacksCookie);
        g_hLegacyAmmoPacksCookie = null;
    }
    if (g_hLegacyM60GLRefillCookie != null)
    {
        CloseHandle(g_hLegacyM60GLRefillCookie);
        g_hLegacyM60GLRefillCookie = null;
    }
    if (g_hBreakWallsCookie != null)
    {
        CloseHandle(g_hBreakWallsCookie);
        g_hBreakWallsCookie = null;
    }
    if (g_hReloadSpeedCookie != null)
    {
        CloseHandle(g_hReloadSpeedCookie);
        g_hReloadSpeedCookie = null;
    }
    if (g_hBotsFasterReactionCookie != null)
    {
        CloseHandle(g_hBotsFasterReactionCookie);
        g_hBotsFasterReactionCookie = null;
    }
    if (g_hBotsSecureReviveCookie != null)
    {
        CloseHandle(g_hBotsSecureReviveCookie);
        g_hBotsSecureReviveCookie = null;
    }
    if (g_hBotsSecureIncapCookie != null)
    {
        CloseHandle(g_hBotsSecureIncapCookie);
        g_hBotsSecureIncapCookie = null;
    }
    if (g_hBotsSecureStaggerCookie != null)
    {
        CloseHandle(g_hBotsSecureStaggerCookie);
        g_hBotsSecureStaggerCookie = null;
    }
    if (g_hVocalizeEnabledCookie != null)
    {
        CloseHandle(g_hVocalizeEnabledCookie);
        g_hVocalizeEnabledCookie = null;
    }
    if (g_hVocalizeChatCookie != null)
    {
        CloseHandle(g_hVocalizeChatCookie);
        g_hVocalizeChatCookie = null;
    }
    if (g_hGlowAndMarkCookie != null)
    {
        CloseHandle(g_hGlowAndMarkCookie);
        g_hGlowAndMarkCookie = null;
    }
    if (g_hLegacyGlowMarkCookie != null)
    {
        CloseHandle(g_hLegacyGlowMarkCookie);
        g_hLegacyGlowMarkCookie = null;
    }
    if (g_hHpHintCookie != null)
    {
        CloseHandle(g_hHpHintCookie);
        g_hHpHintCookie = null;
    }
    if (g_hLegacyTeamGlowCookie != null)
    {
        CloseHandle(g_hLegacyTeamGlowCookie);
        g_hLegacyTeamGlowCookie = null;
    }
    if (g_hGlowTimeCookie != null)
    {
        CloseHandle(g_hGlowTimeCookie);
        g_hGlowTimeCookie = null;
    }
    if (g_hGlowColorCookie != null)
    {
        CloseHandle(g_hGlowColorCookie);
        g_hGlowColorCookie = null;
    }
    if (g_hVocalizeParrotCookie != null)
    {
        CloseHandle(g_hVocalizeParrotCookie);
        g_hVocalizeParrotCookie = null;
    }
    if (g_hVocalizeCommandsCookie != null)
    {
        CloseHandle(g_hVocalizeCommandsCookie);
        g_hVocalizeCommandsCookie = null;
    }
    if (g_hMarkCommandsCookie != null)
    {
        CloseHandle(g_hMarkCommandsCookie);
        g_hMarkCommandsCookie = null;
    }
    if (g_hAutoMarkCookie != null)
    {
        CloseHandle(g_hAutoMarkCookie);
        g_hAutoMarkCookie = null;
    }
    if (g_hScanItemsCookie != null)
    {
        CloseHandle(g_hScanItemsCookie);
        g_hScanItemsCookie = null;
    }
    if (g_hSprayEnabledCookie != null)
    {
        CloseHandle(g_hSprayEnabledCookie);
        g_hSprayEnabledCookie = null;
    }
    if (g_hSpraySpamCookie != null)
    {
        CloseHandle(g_hSpraySpamCookie);
        g_hSpraySpamCookie = null;
    }
    if (g_hSprayKeepCookie != null)
    {
        CloseHandle(g_hSprayKeepCookie);
        g_hSprayKeepCookie = null;
    }
    if (g_hSprayMarkCookie != null)
    {
        CloseHandle(g_hSprayMarkCookie);
        g_hSprayMarkCookie = null;
    }
    if (g_hTabShortcutPlayersCookie != null)
    {
        CloseHandle(g_hTabShortcutPlayersCookie);
        g_hTabShortcutPlayersCookie = null;
    }
    if (g_hTabShortcutDropCookie != null)
    {
        CloseHandle(g_hTabShortcutDropCookie);
        g_hTabShortcutDropCookie = null;
    }
    if (g_hTabShortcutShareCookie != null)
    {
        CloseHandle(g_hTabShortcutShareCookie);
        g_hTabShortcutShareCookie = null;
    }
    if (g_hTabShortcutCycleCookie != null)
    {
        CloseHandle(g_hTabShortcutCycleCookie);
        g_hTabShortcutCycleCookie = null;
    }
    if (g_hTabShortcutDepositCookie != null)
    {
        CloseHandle(g_hTabShortcutDepositCookie);
        g_hTabShortcutDepositCookie = null;
    }
    if (g_hAfterHoursNoInvisibleWallsCookie != null)
    {
        CloseHandle(g_hAfterHoursNoInvisibleWallsCookie);
        g_hAfterHoursNoInvisibleWallsCookie = null;
    }
    if (g_hAfterHoursUnlimitedJumpCookie != null)
    {
        CloseHandle(g_hAfterHoursUnlimitedJumpCookie);
        g_hAfterHoursUnlimitedJumpCookie = null;
    }
    if (g_hAfterHoursLedgeProtectionCookie != null)
    {
        CloseHandle(g_hAfterHoursLedgeProtectionCookie);
        g_hAfterHoursLedgeProtectionCookie = null;
    }
    if (g_hAfterHoursNoFallDamageCookie != null)
    {
        CloseHandle(g_hAfterHoursNoFallDamageCookie);
        g_hAfterHoursNoFallDamageCookie = null;
    }
    if (g_hAfterHoursSuperBhopCookie != null)
    {
        CloseHandle(g_hAfterHoursSuperBhopCookie);
        g_hAfterHoursSuperBhopCookie = null;
    }
    if (g_hAfterHoursRespawnCookie != null)
    {
        CloseHandle(g_hAfterHoursRespawnCookie);
        g_hAfterHoursRespawnCookie = null;
    }
}

public void OnMapStart()
{
    PrecacheSound(TAB_NONMEMBER_DENIED_SOUND, true);
    PrecacheTabRosterModels();

    g_bRoundEnded = false;
    for (int client = 1; client <= MaxClients; client++)
    {
        g_bTabPanelOpen[client] = false;
        ResetTabClient(client, true);
    }
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    g_bRoundEnded = false;
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetTabClient(client, false);
        g_bTargetDead[client] = false;
    }
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
    g_bRoundEnded = true;
    for (int client = 1; client <= MaxClients; client++)
    {
        ResetTabClient(client, false);
    }
}

public void Event_PlayerTeam(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (client > 0)
    {
        ResetTabClient(client, false);
    }
}

public void OnClientConnected(int client)
{
    g_fNextTabMemberChatAt[client] = 0.0;
    StopTabPreferenceRestoreTimer(client);
    g_bTabPreferenceDatabaseLoaded[client] = false;
    g_bTabMenuDisabled[client] = false;
    g_bTabPreferenceDatabaseLoadPending[client] = false;
    g_fTabPreferenceDatabaseNextLoadAttempt[client] = 0.0;
    g_bExtraLightPreferenceLoadResolved[client] = false;
    g_bLaserModePreferenceLoadResolved[client] = false;
    g_bSniperPenetrationPreferenceLoadResolved[client] = false;
    g_bAmmoPickupPreferenceLoadResolved[client] = false;
    g_bAutoReloadDelayPreferenceLoadResolved[client] = false;
    g_bBreakWallsPreferenceLoadResolved[client] = false;
    g_bReloadSpeedPreferenceLoadResolved[client] = false;
    g_bBotsFasterReactionPreferenceLoadResolved[client] = false;
    g_bBotsSecureRevivePreferenceLoadResolved[client] = false;
    g_bBotsSecureIncapPreferenceLoadResolved[client] = false;
    g_bBotsSecureStaggerPreferenceLoadResolved[client] = false;
    g_bVocalizeEnabledPreferenceLoadResolved[client] = false;
    g_bVocalizeChatPreferenceLoadResolved[client] = false;
    g_bGlowAndMarkPreferenceLoadResolved[client] = false;
    g_bHpHintPreferenceLoadResolved[client] = false;
    g_bGlowTimePreferenceLoadResolved[client] = false;
    g_bGlowColorPreferenceLoadResolved[client] = false;
    g_bVocalizeParrotPreferenceLoadResolved[client] = false;
    g_bVocalizeCommandsPreferenceLoadResolved[client] = false;
    g_bMarkCommandsPreferenceLoadResolved[client] = false;
    g_bAutoMarkPreferenceLoadResolved[client] = false;
    g_bScanItemsPreferenceLoadResolved[client] = false;
    g_bSprayEnabledPreferenceLoadResolved[client] = false;
    g_bSpraySpamPreferenceLoadResolved[client] = false;
    g_bSprayKeepPreferenceLoadResolved[client] = false;
    g_bSprayMarkPreferenceLoadResolved[client] = false;
    g_bTabShortcutPlayersPreferenceLoadResolved[client] = false;
    g_bTabShortcutDropPreferenceLoadResolved[client] = false;
    g_bTabShortcutSharePreferenceLoadResolved[client] = false;
    g_bTabShortcutCyclePreferenceLoadResolved[client] = false;
    g_bAfterHoursNoInvisibleWallsPreferenceLoadResolved[client] = false;
    g_bAfterHoursUnlimitedJumpPreferenceLoadResolved[client] = false;
    g_bAfterHoursLedgeProtectionPreferenceLoadResolved[client] = false;
    g_bAfterHoursNoFallDamagePreferenceLoadResolved[client] = false;
    g_bAfterHoursSuperBhopPreferenceLoadResolved[client] = false;
    g_bAfterHoursRespawnPreferenceLoadResolved[client] = false;
    ResetLocalTabPreferences(client);
    g_sClientSteam2[client][0] = '\0';
}

public void OnClientAuthorized(int client, const char[] auth)
{
    CacheTabSteam2IdFromAuth(client, auth);
    if (IsHumanClient(client) && !TryLoadTabPreferences(client))
    {
        StartTabPreferenceDatabaseLoad(client);
        StartTabPreferenceRestoreTimer(client);
    }
}

public void OnClientPutInServer(int client)
{
    g_bTabPanelOpen[client] = false;
    ResetTabClient(client, true);
    if (IsHumanClient(client) && !TryLoadTabPreferences(client))
    {
        StartTabPreferenceDatabaseLoad(client);
        StartTabPreferenceRestoreTimer(client);
    }
}

public void OnClientCookiesCached(int client)
{
    if (IsHumanClient(client) && !TryLoadTabPreferences(client))
    {
        StartTabPreferenceDatabaseLoad(client);
        StartTabPreferenceRestoreTimer(client);
    }
}

public void OnClientDisconnect(int client)
{
    g_bTabPanelOpen[client] = false;
    StopTabPreferenceRestoreTimer(client);
    g_bTabPreferenceDatabaseLoaded[client] = false;
    g_bTabMenuDisabled[client] = false;
    g_bTabPreferenceDatabaseLoadPending[client] = false;
    g_fTabPreferenceDatabaseNextLoadAttempt[client] = 0.0;
    ResetTabClient(client, true);
    g_bExtraLightPreferenceLoadResolved[client] = false;
    g_bLaserModePreferenceLoadResolved[client] = false;
    g_bSniperPenetrationPreferenceLoadResolved[client] = false;
    g_bAmmoPickupPreferenceLoadResolved[client] = false;
    g_bAutoReloadDelayPreferenceLoadResolved[client] = false;
    g_bBreakWallsPreferenceLoadResolved[client] = false;
    g_bReloadSpeedPreferenceLoadResolved[client] = false;
    g_bBotsFasterReactionPreferenceLoadResolved[client] = false;
    g_bBotsSecureRevivePreferenceLoadResolved[client] = false;
    g_bBotsSecureIncapPreferenceLoadResolved[client] = false;
    g_bBotsSecureStaggerPreferenceLoadResolved[client] = false;
    g_bVocalizeEnabledPreferenceLoadResolved[client] = false;
    g_bVocalizeChatPreferenceLoadResolved[client] = false;
    g_bGlowAndMarkPreferenceLoadResolved[client] = false;
    g_bHpHintPreferenceLoadResolved[client] = false;
    g_bGlowTimePreferenceLoadResolved[client] = false;
    g_bGlowColorPreferenceLoadResolved[client] = false;
    g_bVocalizeParrotPreferenceLoadResolved[client] = false;
    g_bVocalizeCommandsPreferenceLoadResolved[client] = false;
    g_bMarkCommandsPreferenceLoadResolved[client] = false;
    g_bAutoMarkPreferenceLoadResolved[client] = false;
    g_bScanItemsPreferenceLoadResolved[client] = false;
    g_bSprayEnabledPreferenceLoadResolved[client] = false;
    g_bSpraySpamPreferenceLoadResolved[client] = false;
    g_bSprayKeepPreferenceLoadResolved[client] = false;
    g_bSprayMarkPreferenceLoadResolved[client] = false;
    g_bTabShortcutPlayersPreferenceLoadResolved[client] = false;
    g_bTabShortcutDropPreferenceLoadResolved[client] = false;
    g_bTabShortcutSharePreferenceLoadResolved[client] = false;
    g_bTabShortcutCyclePreferenceLoadResolved[client] = false;
    g_bAfterHoursNoInvisibleWallsPreferenceLoadResolved[client] = false;
    g_bAfterHoursUnlimitedJumpPreferenceLoadResolved[client] = false;
    g_bAfterHoursLedgeProtectionPreferenceLoadResolved[client] = false;
    g_bAfterHoursNoFallDamagePreferenceLoadResolved[client] = false;
    g_bAfterHoursSuperBhopPreferenceLoadResolved[client] = false;
    g_bAfterHoursRespawnPreferenceLoadResolved[client] = false;
    ResetLocalTabPreferences(client);
    g_sClientSteam2[client][0] = '\0';
    ScheduleTabPreferenceFlush(TAB_PREFERENCE_FLUSH_DELAY);
}

void ResetTabClient(int client, bool resetTargetState)
{
    g_bTabDown[client] = false;
    g_bTabEquipUseDown[client] = false;
    g_iTabEquipUseTapCount[client] = 0;
    g_fLastTabEquipUseTapAt[client] = -1.0;
    g_bTabEquipSuppressUse[client] = false;
    g_bTabEquipShoveDown[client] = false;
    g_bTabEquipSuppressShove[client] = false;
    g_bTabEquipUsed[client] = false;
    g_iTabEquipCycleCursor[client] = -1;
    g_fTabPressedAt[client] = 0.0;
    g_fLastTapAt[client] = -1.0;
    g_iTabTapCount[client] = 0;
    g_fNextRosterAt[client] = 0.0;
    if (resetTargetState)
    {
        g_bTargetDead[client] = false;
    }
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int target = GetClientOfUserId(event.GetInt("userid"));

    if (target < 1 || target > MaxClients)
    {
        return;
    }

    g_bTargetDead[target] = true;
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));

    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_bTargetDead[client] = false;
}

public Action OnPlayerRunCmd(
    int client,
    int &buttons,
    int &impulse,
    float vel[3],
    float angles[3],
    int &weapon,
    int &subtype,
    int &cmdnum,
    int &tickcount,
    int &seed,
    int mouse[2])
{
    if (!IsHumanClient(client))
    {
        return Plugin_Continue;
    }

    if (g_bRoundEnded)
    {
        return Plugin_Continue;
    }

    if (g_bTabMenuDisabled[client])
    {
        return Plugin_Continue;
    }

    bool tabDown = (buttons & IN_SCORE) != 0;
    float now = GetEngineTime();
    Action equipResult = Plugin_Continue;

    // Finalize a completed tap sequence only after its window expires.
    // While TAB is physically down, wait for that press to be classified.
    if (!g_bTabDown[client] && g_iTabTapCount[client] > 0
        && now - g_fLastTapAt[client] > TAB_TAP_SEQUENCE_WINDOW)
    {
        FinalizeTabTapSequence(client);
    }

    if (!tabDown)
    {
        // Always process release/suppression state, even after TAB is released.
        equipResult = HandleTabEquipInput(client, buttons, false);

        if (g_bTabDown[client])
        {
            // The physical key was released; count only short, unused TAB taps.
            g_bTabDown[client] = false;

            if (!g_bTabEquipUsed[client] && now - g_fTabPressedAt[client] < TAB_TAP_MAX_DURATION)
            {
                // A short TAB tap is only part of the normal multi-tap sequence.
                if (g_iTabTapCount[client] > 0
                    && g_fTabPressedAt[client] - g_fLastTapAt[client] <= TAB_TAP_SEQUENCE_WINDOW)
                {
                    g_iTabTapCount[client]++;
                }
                else
                {
                    g_iTabTapCount[client] = 1;
                }

                g_fLastTapAt[client] = now;
            }
            else
            {
                // A long press or equipment action cancels any pending tap sequence.
                g_iTabTapCount[client] = 0;
                g_fLastTapAt[client] = -1.0;
            }
        }
    }
    else
    {
        if (!g_bTabDown[client])
        {
            // If a new press starts after the previous sequence window, finish
            // that sequence before beginning a new one.
            if (g_iTabTapCount[client] > 0
                && now - g_fLastTapAt[client] > TAB_TAP_SEQUENCE_WINDOW)
            {
                FinalizeTabTapSequence(client);
            }

            g_bTabDown[client] = true;
            g_bTabEquipUsed[client] = false;
            g_fTabPressedAt[client] = now;
        }

        // TAB state is current before either equipment press is evaluated.
        equipResult = HandleTabEquipInput(client, buttons, true);
    }

    return equipResult;
}

// PData is authoritative; unknown membership is denied by PData v1.43.
// Only attempted custom actions call this helper. No warning for a normal TAB tap.
bool HasTabMemberAccess(int client)
{
    if (!IsHumanClient(client))
    {
        return false;
    }
    if (RBSPData_IsMember(client))
    {
        return true;
    }

    NotifyTabPreferenceToggleDenied(client);
    return false;
}

// Resolve a completed sequence after the multi-tap window has elapsed.
// Exactly two taps show the roster; other tap counts have no TAB action.
public void FinalizeTabTapSequence(int client)
{
    int tapCount = g_iTabTapCount[client];
    g_iTabTapCount[client] = 0;
    g_fLastTapAt[client] = -1.0;

    if (tapCount != 2 || !HasTabMemberAccess(client)
        || !IsTabShortcutEnabled(client, TAB_SHORTCUT_PLAYERS_PREFERENCE_KEY))
    {
        return;
    }

    int rosterWait = ShowRosterWithCooldown(client, false);
    ShowRosterFeedback(client, rosterWait);
}

// ---------------------------------------------------------------------------
// TAB equipment actions: double-tap Use drops; TAB + Shove shares, deposits or cycles.
// ---------------------------------------------------------------------------
Action HandleTabEquipInput(int client, int &buttons, bool tabDown)
{
    // Sample both physical button states before suppressing either command.
    bool useDown = (buttons & IN_USE) != 0;
    bool shoveDown = (buttons & IN_ATTACK2) != 0;
    bool usePressed = useDown && !g_bTabEquipUseDown[client];
    bool shovePressed = shoveDown && !g_bTabEquipShoveDown[client];
    g_bTabEquipUseDown[client] = useDown;
    g_bTabEquipShoveDown[client] = shoveDown;

    if (!useDown)
    {
        g_bTabEquipSuppressUse[client] = false;
    }
    if (!shoveDown)
    {
        g_bTabEquipSuppressShove[client] = false;
    }

    float now = GetEngineTime();
    bool hasMemberAccess = RBSPData_IsMember(client);

    if (!hasMemberAccess && tabDown && (usePressed || shovePressed))
    {
        NotifyTabPreferenceToggleDenied(client);
    }

    // TAB + double-tap Use remains the standalone held-item drop shortcut.
    if (!tabDown)
    {
        g_iTabEquipUseTapCount[client] = 0;
        g_fLastTabEquipUseTapAt[client] = -1.0;
    }

    bool dropShortcutPressed = hasMemberAccess && usePressed
        && IsTabShortcutEnabled(client, TAB_SHORTCUT_DROP_PREFERENCE_KEY);

    int aimedSurvivor = -1;
    int pickupTarget = -1;
    char pickupClass[64];
    pickupClass[0] = '\0';

    bool canHandleShove = hasMemberAccess && shovePressed && tabDown && g_bTabDown[client]
        && IsTabEquipSurvivorReady(client);
    if (canHandleShove)
    {
        // A survivor under the crosshair keeps the existing Share Items action.
        aimedSurvivor = FindTabEquipSurvivor(client);

        // If no survivor is aimed at, detect a ground item independently
        // from the Deposit and Cycle toggles. This prevents aiming at an item
        // from accidentally triggering bot cycling when Deposit is disabled.
        if (aimedSurvivor == -1)
        {
            pickupTarget = FindTabEquipPickupTarget(
                client, pickupClass, sizeof(pickupClass));
        }
    }

    bool worldDepositShortcutPressed = hasMemberAccess && pickupTarget != -1
        && g_bTabLocalShortcutDeposit[client];
    bool cycleShortcutPressed = canHandleShove
        && g_bTabLocalShortcutCycle[client]
        && !dropShortcutPressed
        && aimedSurvivor == -1
        && pickupTarget == -1;
    bool shareShortcutPressed = canHandleShove
        && g_bTabLocalShortcutShare[client]
        && aimedSurvivor != -1
        && hasMemberAccess;

    if (tabDown && g_bTabDown[client]
        && (dropShortcutPressed || shareShortcutPressed
            || cycleShortcutPressed || worldDepositShortcutPressed)
        && IsTabEquipSurvivorReady(client))
    {
        g_bTabEquipUsed[client] = true;
        g_iTabTapCount[client] = 0;
        g_fLastTapAt[client] = -1.0;

        if (worldDepositShortcutPressed)
        {
            // Consume Shove and transfer the world pickup. The initiator
            // has first priority when their matching inventory slot is empty.
            g_bTabEquipSuppressShove[client] = true;
            g_iTabEquipUseTapCount[client] = 0;
            g_fLastTabEquipUseTapAt[client] = -1.0;

            int slot = GetTabEquipSlotForClass(pickupClass);
            if (slot >= 0)
            {
                bool deposited = TryDepositWorldTabEquipItem(
                    client, pickupTarget, slot, pickupClass);
                DebugLog("%N: TAB + Shove world-item deposit %s for %s",
                    client, deposited ? "succeeded" : "found no recipient", pickupClass);
            }
            else
            {
                DebugLog("%N: TAB + Shove ignored unsupported world item %s",
                    client, pickupClass);
            }
        }
        else if (dropShortcutPressed || shareShortcutPressed || cycleShortcutPressed)
        {
            // Consume only enabled shortcut buttons. Use and Shove are
            // independent: Use still handles the double-tap drop gesture.
            if (dropShortcutPressed)
            {
                g_bTabEquipSuppressUse[client] = true;
            }
            if (shareShortcutPressed || cycleShortcutPressed)
            {
                g_bTabEquipSuppressShove[client] = true;
            }

            if (dropShortcutPressed)
            {
                if (g_iTabEquipUseTapCount[client] > 0
                    && now - g_fLastTabEquipUseTapAt[client] <= TAB_EQUIP_DOUBLE_TAP_WINDOW)
                {
                    g_iTabEquipUseTapCount[client] = 0;
                    g_fLastTabEquipUseTapAt[client] = -1.0;
                    DebugLog("%N: TAB + double-tap Use; dropping held item", client);
                    PerformTabEquipDrop(client);
                }
                else
                {
                    g_iTabEquipUseTapCount[client] = 1;
                    g_fLastTabEquipUseTapAt[client] = now;
                    DebugLog("%N: first TAB + Use tap registered; press Use again to drop", client);
                }
            }
            else if (shareShortcutPressed || cycleShortcutPressed)
            {
                // A Shove action breaks any unfinished Use double-tap sequence.
                g_iTabEquipUseTapCount[client] = 0;
                g_fLastTabEquipUseTapAt[client] = -1.0;

                if (cycleShortcutPressed)
                {
                    DebugLog("%N: TAB + Shove without target; cycling bot inventory", client);
                    PerformTabEquipCycle(client);
                }
                else
                {
                    PerformTabEquipAction(client);
                }
            }
        }
    }

    // Consume a handled press until its own release, even if TAB is released
    // first. TAB + Shove deposits never trigger the normal shove or pickup.
    bool changed = false;
    if (useDown && g_bTabEquipSuppressUse[client])
    {
        buttons &= ~IN_USE;
        changed = true;
    }
    if (shoveDown && g_bTabEquipSuppressShove[client])
    {
        buttons &= ~IN_ATTACK2;
        changed = true;
    }
    return changed ? Plugin_Changed : Plugin_Continue;
}

// TAB equipment gestures only require a living Survivor. Humans and bots
// remain eligible while incapacitated, hanging, reviving or being revived.
bool IsTabEquipSurvivorReady(int client)
{
    return IsTabEquipSurvivor(client);
}

bool IsTabEquipBot(int client)
{
    // Idle players are represented by a fake survivor client.
    return IsTabEquipSurvivor(client) && IsFakeClient(client);
}

bool IsTabEquipSurvivor(int client)
{
    return client >= 1 && client <= MaxClients && IsClientInGame(client)
        && GetClientTeam(client) == 2 && IsPlayerAlive(client);
}

// With no survivor under the crosshair, cycle through alive survivor bots
// in client-index order. Holding a primary/secondary weapon (or having no
// active equipment slot) requests the first item in a slot the player lacks,
// using the same priority as aimed bot requests. Holding slot 3/4/5 equipment
// exchanges only that same slot with the next bot carrying it.
bool PerformTabEquipCycle(int client)
{
    if (!IsTabEquipSurvivorReady(client))
    {
        return false;
    }

    int heldItem;
    int heldSlot = GetTabEquipHeldSlot(client, heldItem);
    bool requestMissingItem = (heldSlot < 0 || heldSlot == 0 || heldSlot == 1);
    // Compare item types, not entity indices: two Molotovs are identical
    // for cycling purposes even when they are different entities.
    char heldClass[64];
    if (!requestMissingItem)
    {
        if (!IsTabEquipItem(heldItem)
            || !GetEntityClassname(heldItem, heldClass, sizeof(heldClass)))
        {
            return false;
        }
        NormalizeTabEquipWeaponClass(heldClass);
    }

    int candidateCount = MaxClients;
    if (candidateCount <= 0)
    {
        return false;
    }

    int lastCandidate = g_iTabEquipCycleCursor[client];
    for (int offset = 1; offset <= candidateCount; offset++)
    {
        int candidate = (lastCandidate + offset) % candidateCount;
        int bot = candidate + 1;

        if (bot == client || !IsTabEquipBot(bot)
            || !IsTabEquipGivePair(client, bot))
        {
            continue;
        }

        if (requestMissingItem)
        {
            // Primary/secondary are the request gesture: ask this bot for
            // the first inventory item in a slot the player does not own.
            for (int i = 0; i < sizeof(g_iTabEquipSlotPriority); i++)
            {
                int slot = g_iTabEquipSlotPriority[i];
                if (IsTabEquipItem(GetPlayerWeaponSlot(client, slot)))
                {
                    continue;
                }

                int missingSlotItem = GetPlayerWeaponSlot(bot, slot);
                if (!IsTabEquipItem(missingSlotItem)
                    || !HasEntProp(missingSlotItem, Prop_Send, "m_hOwnerEntity")
                    || GetEntPropEnt(missingSlotItem, Prop_Send, "m_hOwnerEntity") != bot)
                {
                    continue;
                }

                // Advance after selecting a bot, even if the engine rejects
                // the transfer, so one problematic entity cannot trap cycling.
                g_iTabEquipCycleCursor[client] = candidate;
                GiveTabEquipItem(bot, client, slot, missingSlotItem);
                return true;
            }

            // This bot has nothing in a slot the player is missing; check next.
            continue;
        }

        // Holding an equipment item means exchange only this exact slot.
        // Do not request other missing slots during a throwable/medical cycle.
        if (!IsTabEquipItem(heldItem))
        {
            continue;
        }

        int botItem = GetPlayerWeaponSlot(bot, heldSlot);
        if (!IsTabEquipItem(botItem)
            || !HasEntProp(botItem, Prop_Send, "m_hOwnerEntity")
            || GetEntPropEnt(botItem, Prop_Send, "m_hOwnerEntity") != bot)
        {
            continue;
        }

        // Skip identical item types without moving the cycle cursor or
        // consuming this press. Continue until a different item is found.
        char botClass[64];
        if (!GetEntityClassname(botItem, botClass, sizeof(botClass)))
        {
            continue;
        }
        NormalizeTabEquipWeaponClass(botClass);
        if (StrEqual(heldClass, botClass, false))
        {
            continue;
        }

        // Advance after selecting a candidate, even if the engine rejects
        // the exchange, so one problematic entity cannot trap the cycle.
        g_iTabEquipCycleCursor[client] = candidate;
        if (ExchangeTabEquipItems(client, bot, heldSlot, heldItem, botItem))
        {
            // Keep the received item active; the next TAB + Shove press will
            // therefore continue cycling this same inventory slot.
            int receivedItem = GetPlayerWeaponSlot(client, heldSlot);
            if (IsTabEquipItem(receivedItem))
            {
                char classname[64];
                if (GetEntityClassname(receivedItem, classname, sizeof(classname)))
                {
                    FakeClientCommand(client, "use %s", classname);
                }
            }
        }
        return true;
    }

    return false;
}

void NormalizeTabEquipWeaponClass(char[] classname)
{
    int length = strlen(classname);
    if (length > 6
        && classname[length - 6] == '_'
        && classname[length - 5] == 's'
        && classname[length - 4] == 'p'
        && classname[length - 3] == 'a'
        && classname[length - 2] == 'w'
        && classname[length - 1] == 'n')
    {
        classname[length - 6] = '\0';
    }
}

// Keep direct weapon hits (including unsupported classes) recognizable so
// looking at a pickup cannot accidentally turn into a Cycle Items action.
bool GetTabEquipPickupClass(int entity, char[] classname, int maxlen)
{
    if (entity <= MaxClients || !IsValidEntity(entity)
        || !GetEntityClassname(entity, classname, maxlen)
        || StrContains(classname, "weapon_", false) != 0)
    {
        return false;
    }

    if (HasEntProp(entity, Prop_Send, "m_hOwnerEntity")
        && GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity") > 0)
    {
        return false;
    }

    NormalizeTabEquipWeaponClass(classname);
    return true;
}

bool GetTabEquipPickupAimPosition(int entity, float position[3], float origin[3])
{
    // Use the absolute origin when available, including parented map items.
    if (HasEntProp(entity, Prop_Data, "m_vecAbsOrigin"))
    {
        GetEntPropVector(entity, Prop_Data, "m_vecAbsOrigin", origin);
    }
    else if (HasEntProp(entity, Prop_Send, "m_vecOrigin"))
    {
        GetEntPropVector(entity, Prop_Send, "m_vecOrigin", origin);
    }
    else
    {
        return false;
    }

    for (int axis = 0; axis < 3; axis++)
    {
        position[axis] = origin[axis];
    }
    if (HasEntProp(entity, Prop_Send, "m_vecMins")
        && HasEntProp(entity, Prop_Send, "m_vecMaxs"))
    {
        float mins[3], maxs[3];
        GetEntPropVector(entity, Prop_Send, "m_vecMins", mins);
        GetEntPropVector(entity, Prop_Send, "m_vecMaxs", maxs);
        for (int axis = 0; axis < 3; axis++)
        {
            position[axis] += (mins[axis] + maxs[axis]) * 0.5;
        }
    }
    return true;
}

bool HasClearTabEquipPickupView(int client, int entity, const float eyePosition[3],
    const float position[3], const float origin[3])
{
    // A hull or proximity hit alone does not prove that the item is visible.
    // Try its center and origin; keep walls, doors and other entities solid.
    for (int i = 0; i < 2; i++)
    {
        float point[3];
        for (int axis = 0; axis < 3; axis++)
        {
            point[axis] = i == 0 ? position[axis] : origin[axis];
        }

        Handle trace = TR_TraceRayFilterEx(eyePosition, point, MASK_SHOT,
            RayType_EndPoint, TraceFilter_IgnoreViewer, client);
        bool clear = !TR_DidHit(trace) || TR_GetEntityIndex(trace) == entity;
        delete trace;
        if (clear)
        {
            return true;
        }
    }
    return false;
}

bool GetTabEquipPickupPathDistances(const float eyePosition[3],
    const float direction[3], const float position[3],
    float &pathDistanceSq, float &viewerDistanceSq)
{
    float offset[3];
    MakeVectorFromPoints(eyePosition, position, offset);
    float forwardDistance = GetVectorDotProduct(offset, direction);
    viewerDistanceSq = GetVectorDotProduct(offset, offset);
    if (forwardDistance <= 0.0 || viewerDistanceSq > TRACE_DISTANCE * TRACE_DISTANCE)
    {
        return false;
    }

    // The forward projection lies within the finite 3000-unit aim segment.
    pathDistanceSq = viewerDistanceSq - forwardDistance * forwardDistance;
    if (pathDistanceSq < 0.0)
    {
        pathDistanceSq = 0.0;
    }
    return true;
}

int FindTabEquipPickupTarget(int client, char[] expectedClass, int maxlen)
{
    expectedClass[0] = '\0';

    int entity = -1;
    float hitPosition[3];
    TraceLookRay(client, entity, hitPosition);

    char classname[64];
    if (GetTabEquipPickupClass(entity, classname, sizeof(classname)))
    {
        strcopy(expectedClass, maxlen, classname);
        return entity;
    }

    float eyePosition[3], eyeAngles[3], direction[3];
    GetClientEyePosition(client, eyePosition);
    GetClientEyeAngles(client, eyeAngles);
    GetAngleVectors(eyeAngles, direction, NULL_VECTOR, NULL_VECTOR);

    // Preserve the original exact ray / small hull behavior and add the
    // engine aim target before the hull, as in Vocalize's SmartLook.
    int candidates[2];
    candidates[0] = GetClientAimTarget(client, false);
    candidates[1] = TraceLookHull(client);
    for (int i = 0; i < sizeof(candidates); i++)
    {
        entity = candidates[i];
        if (i == 1 && entity == candidates[0])
        {
            continue;
        }
        if (!GetTabEquipPickupClass(entity, classname, sizeof(classname)))
        {
            continue;
        }

        float position[3], origin[3], pathDistanceSq, viewerDistanceSq;
        if (GetTabEquipPickupAimPosition(entity, position, origin)
            && GetTabEquipPickupPathDistances(eyePosition, direction, position,
                pathDistanceSq, viewerDistanceSq)
            && HasClearTabEquipPickupView(client, entity, eyePosition, position, origin))
        {
            strcopy(expectedClass, maxlen, classname);
            return entity;
        }
    }

    // SmartLook-style proximity fallback, for fresh TAB + Shove presses only.
    // Select the visible, transferable world item closest to the look path.
    int bestEntity = -1;
    float bestPathDistanceSq = TAB_EQUIP_PICKUP_PROXIMITY_RADIUS * TAB_EQUIP_PICKUP_PROXIMITY_RADIUS;
    float bestViewerDistanceSq = TRACE_DISTANCE * TRACE_DISTANCE;
    int maximumEntities = GetMaxEntities();

    for (entity = MaxClients + 1; entity < maximumEntities; entity++)
    {
        if (!GetTabEquipPickupClass(entity, classname, sizeof(classname))
            || GetTabEquipSlotForClass(classname) < 0
            || !HasEntProp(entity, Prop_Send, "m_hOwnerEntity"))
        {
            continue;
        }

        float position[3], origin[3], pathDistanceSq, viewerDistanceSq;
        if (!GetTabEquipPickupAimPosition(entity, position, origin)
            || !GetTabEquipPickupPathDistances(eyePosition, direction, position,
                pathDistanceSq, viewerDistanceSq)
            || pathDistanceSq > bestPathDistanceSq)
        {
            continue;
        }
        if (bestEntity != -1 && pathDistanceSq == bestPathDistanceSq
            && viewerDistanceSq >= bestViewerDistanceSq)
        {
            continue;
        }
        if (!HasClearTabEquipPickupView(client, entity, eyePosition, position, origin))
        {
            continue;
        }

        bestEntity = entity;
        bestPathDistanceSq = pathDistanceSq;
        bestViewerDistanceSq = viewerDistanceSq;
        strcopy(expectedClass, maxlen, classname);
    }

    return bestEntity;
}

int FindTabEquipSurvivor(int client)
{
    // Fresh aim for manual equipment handling.
    int entity = -1;
    float hitPosition[3];
    TraceLookRay(client, entity, hitPosition);
    if (entity >= 1 && entity <= MaxClients)
    {
        return IsTabEquipSurvivor(entity) ? entity : -1;
    }
    if (IsWitchEntity(entity))
    {
        return -1;
    }

    // Small crosshair hull for near misses. A direct client hit never falls
    // through to another survivor behind or beside that client.
    entity = TraceLookHull(client);
    return IsTabEquipSurvivor(entity) && HasClearViewToPlayer(client, entity) ? entity : -1;
}

bool IsTabEquipItem(int entity)
{
    return entity > MaxClients && IsValidEntity(entity);
}

int GetTabEquipSlotForItem(int client, int item)
{
    if (!IsTabEquipSurvivorReady(client) || !IsTabEquipItem(item))
    {
        return -1;
    }

    for (int slot = 0; slot < TAB_EQUIP_SLOT_COUNT; slot++)
    {
        if (GetPlayerWeaponSlot(client, slot) == item)
        {
            return slot;
        }
    }
    return -1;
}

int GetTabEquipHeldSlot(int client, int &item)
{
    item = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
    return GetTabEquipSlotForItem(client, item);
}

// TAB + double-tap Use is a standalone held-item drop. Keep the original
// drop routine and private hint, independently of the survivor under the crosshair.
void PerformTabEquipDrop(int client)
{
    int heldItem;
    int heldSlot = GetTabEquipHeldSlot(client, heldItem);
    if (heldSlot >= 0
        && DropTabEquipItem(client, heldSlot, heldItem) != INVALID_ENT_REFERENCE)
    {
        ShowTabEquipDropHelp(client);
    }
}

// TAB + Shove only gives, requests or exchanges. Every selected branch
// returns after its first attempt, successful or not; never fall back to drop.
void PerformTabEquipAction(int client)
{
    int target = FindTabEquipSurvivor(client);
    if (target == -1)
    {
        return;
    }

    int heldItem;
    int heldSlot = GetTabEquipHeldSlot(client, heldItem);

    // An aimed-at but temporarily unavailable survivor is not empty space.
    // A downed/hanging player cannot participate in an equipment exchange.
    if (!IsTabEquipSurvivorReady(target))
    {
        return;
    }

    // Human targets can receive the held item into an empty matching slot.
    // A human cannot be forced to give an item or exchange equipment.
    if (!IsTabEquipBot(target))
    {
        if (heldSlot >= 0 && !IsTabEquipItem(GetPlayerWeaponSlot(target, heldSlot)))
        {
            GiveTabEquipItem(client, target, heldSlot, heldItem);
        }
        return;
    }

    int bot = target;

    // 1. Request an item in a slot that the player is missing. Give the
    // original item directly to the player, without a ground drop.
    for (int i = 0; i < sizeof(g_iTabEquipSlotPriority); i++)
    {
        int slot = g_iTabEquipSlotPriority[i];
        int missingSlotItem = GetPlayerWeaponSlot(bot, slot);
        if (!IsTabEquipItem(GetPlayerWeaponSlot(client, slot)) && IsTabEquipItem(missingSlotItem))
        {
            GiveTabEquipItem(bot, client, slot, missingSlotItem);
            return;
        }
    }

    if (heldSlot < 0)
    {
        return;
    }

    int botItem = GetPlayerWeaponSlot(bot, heldSlot);
    if (!IsTabEquipItem(botItem))
    {
        // 2. Give into the bot's empty held slot before considering exchanges.
        // End this gesture even if the direct transfer fails.
        GiveTabEquipItem(client, bot, heldSlot, heldItem);
        return;
    }

    // 3. Same occupied slot, regardless of item type: drop both originals
    // and equip the exact opposite item entities. No further action this press.
    ExchangeTabEquipItems(client, bot, heldSlot, heldItem, botItem);
    return;
}

// Return an entity reference only for a confirmed drop of the original item.
int DropTabEquipItem(int owner, int slot, int item)
{
    if (!IsTabEquipSurvivorReady(owner) || !IsTabEquipItem(item)
        || GetPlayerWeaponSlot(owner, slot) != item
        || !HasEntProp(item, Prop_Send, "m_hOwnerEntity")
        || GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") != owner)
    {
        return INVALID_ENT_REFERENCE;
    }

    int itemRef = EntIndexToEntRef(item);
    SDKHooks_DropWeapon(owner, item);
    item = EntRefToEntIndex(itemRef);
    if (!IsTabEquipItem(item) || !IsClientInGame(owner)
        || GetPlayerWeaponSlot(owner, slot) == item
        || GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") > 0)
    {
        return INVALID_ENT_REFERENCE;
    }
    return itemRef;
}

// A human may give to any ready survivor; a bot may give only to a human.
// Idle-controlled survivors count as bots. Exchanges validate bot-only
// targeting separately, so this broader pair check cannot enable human swaps.
bool IsTabEquipGivePair(int donor, int receiver)
{
    return donor != receiver
        && IsTabEquipSurvivorReady(donor) && IsTabEquipSurvivorReady(receiver)
        && (IsHumanClient(donor)
            || (IsTabEquipBot(donor) && IsHumanClient(receiver)));
}

// Target the actual speaker directly, bypassing vocalize command listeners
// that may redirect a human's command to an aimed-at survivor bot.
void SpeakTabEquipConcept(int client, const char[] concept)
{
    if (!IsTabEquipSurvivor(client))
    {
        return;
    }
    SetVariantString(concept);
    AcceptEntityInput(client, "SpeakResponseConcept");
}

// Announce is optional: gameplay continues without it, including on older versions.
void AnnounceConfirmedTabTransfer(int giver, int receiver, int item)
{
    if (GetFeatureStatus(FeatureType_Native, "RBS_AnnounceTabTransfer") == FeatureStatus_Available)
    {
        RBS_AnnounceTabTransfer(giver, receiver, item);
    }
}

// Give the existing entity directly into an empty slot in either direction.
// Never drop or recreate the weapon, or generate an ammunition reward.
bool GiveTabEquipItem(int donor, int receiver, int slot, int item)
{
    if (!IsTabEquipGivePair(donor, receiver)
        || slot < 0 || slot >= TAB_EQUIP_SLOT_COUNT
        || !IsTabEquipItem(item) || GetPlayerWeaponSlot(donor, slot) != item
        || IsTabEquipItem(GetPlayerWeaponSlot(receiver, slot))
        || !HasEntProp(item, Prop_Send, "m_hOwnerEntity")
        || GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") != donor)
    {
        return false;
    }

    bool donorIsBot = IsTabEquipBot(donor);
    int itemRef = EntIndexToEntRef(item);
    int donorUserId = GetClientUserId(donor);
    int receiverUserId = GetClientUserId(receiver);
    // Primary reserve ammo belongs to the survivor, unlike clip/upgrades.
    int reserve = slot == 0 ? L4D_GetReserveAmmo(donor, item) : 0;
    if (!RemovePlayerItem(donor, item))
    {
        return false;
    }

    item = EntRefToEntIndex(itemRef);
    if (IsTabEquipItem(item) && GetClientOfUserId(donorUserId) == donor
        && GetClientOfUserId(receiverUserId) == receiver
        && IsTabEquipGivePair(donor, receiver)
        && GetPlayerWeaponSlot(donor, slot) != item
        && !IsTabEquipItem(GetPlayerWeaponSlot(receiver, slot)))
    {
        int owner = GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity");
        if (owner == -1 || owner == donor)
        {
            if (donorIsBot)
            {
                FakeClientCommand(donor, "vocalize PlayerAlertGiveItem");
            }
            EquipPlayerWeapon(receiver, item);
            item = EntRefToEntIndex(itemRef);
            if (IsTabEquipItem(item) && GetClientOfUserId(receiverUserId) == receiver
                && GetPlayerWeaponSlot(receiver, slot) == item
                && GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") == receiver)
            {
                if (slot == 0)
                {
                    if (GetClientOfUserId(donorUserId) == donor
                        && !IsTabEquipItem(GetPlayerWeaponSlot(donor, slot)))
                    {
                        L4D_SetReserveAmmo(donor, item, 0);
                    }
                    L4D_SetReserveAmmo(receiver, item, reserve);
                }
                // Bot transfers are intentionally silent to avoid repeated
                // chat announcements during TAB + Shove inventory cycling.
                if (GetClientOfUserId(donorUserId) == donor
                    && !IsTabEquipBot(donor) && !IsTabEquipBot(receiver))
                {
                    AnnounceConfirmedTabTransfer(donor, receiver, item);
                }
                // Player-to-bot deposits/shares stay silent. Keep the
                // existing voice/help feedback for human-to-human transfers.
                if (!donorIsBot && !IsTabEquipBot(receiver))
                {
                    if (GetClientOfUserId(donorUserId) == donor && IsHumanClient(donor))
                    {
                        SpeakTabEquipConcept(donor, "PlayerAlertGiveItem");
                    }
                    if (GetClientOfUserId(receiverUserId) == receiver
                        && IsHumanClient(receiver)
                        && GetClientOfUserId(donorUserId) == donor && IsHumanClient(donor))
                    {
                        ShowTabEquipReceivedHelp(receiver);
                    }
                }

                return true;
            }
        }
    }

    // Restore the same entity to its original donor on a failed attach.
    item = EntRefToEntIndex(itemRef);
    if (IsTabEquipItem(item) && GetClientOfUserId(donorUserId) == donor
        && IsTabEquipSurvivorReady(donor))
    {
        int owner = GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity");
        if ((owner == -1 || owner == donor)
            && !IsTabEquipItem(GetPlayerWeaponSlot(donor, slot)))
        {
            EquipPlayerWeapon(donor, item);
        }
        item = EntRefToEntIndex(itemRef);
        if (IsTabEquipItem(item) && GetPlayerWeaponSlot(donor, slot) == item
            && GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") == donor)
        {
            if (slot == 0)
            {
                L4D_SetReserveAmmo(donor, item, reserve);
            }
            return false;
        }
    }
    LogError("TAB direct equipment give failed; original item could not be restored (slot %d).", slot);
    return false;
}

// Check identity and ownership after every engine operation. Entity references
// include a serial number, so a recycled entity index cannot be picked up.
bool OwnsTabEquipRef(int client, int slot, int itemRef)
{
    int item = EntRefToEntIndex(itemRef);
    return IsTabEquipSurvivorReady(client) && IsTabEquipItem(item)
        && GetPlayerWeaponSlot(client, slot) == item
        && HasEntProp(item, Prop_Send, "m_hOwnerEntity")
        && GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") == client;
}

bool EquipDroppedTabEquipRef(int client, int slot, int itemRef)
{
    int item = EntRefToEntIndex(itemRef);
    if (!IsTabEquipSurvivorReady(client) || !IsTabEquipItem(item)
        || IsTabEquipItem(GetPlayerWeaponSlot(client, slot))
        || !HasEntProp(item, Prop_Send, "m_hOwnerEntity")
        || GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") != -1)
    {
        return false;
    }
    EquipPlayerWeapon(client, item);
    return OwnsTabEquipRef(client, slot, itemRef);
}

bool RestoreTabEquipExchangeItem(int client, int slot, int itemRef, int reserve)
{
    if (!OwnsTabEquipRef(client, slot, itemRef)
        && !EquipDroppedTabEquipRef(client, slot, itemRef))
    {
        return false;
    }
    if (slot == 0)
    {
        L4D_SetReserveAmmo(client, EntRefToEntIndex(itemRef), reserve);
    }
    return true;
}

// Resolve the inventory slot from the normalized world weapon classname.
int GetTabEquipSlotForClass(const char[] classname)
{
    // Slot 0: primary weapons.
    if (StrEqual(classname, "weapon_rifle", false)
        || StrContains(classname, "weapon_rifle_", false) == 0
        || StrEqual(classname, "weapon_smg", false)
        || StrContains(classname, "weapon_smg_", false) == 0
        || StrEqual(classname, "weapon_pumpshotgun", false)
        || StrEqual(classname, "weapon_shotgun_chrome", false)
        || StrEqual(classname, "weapon_autoshotgun", false)
        || StrEqual(classname, "weapon_shotgun_spas", false)
        || StrEqual(classname, "weapon_hunting_rifle", false)
        || StrContains(classname, "weapon_sniper_", false) == 0
        || StrEqual(classname, "weapon_grenade_launcher", false))
    {
        return 0;
    }

    // Slot 1: pistols and melee weapons.
    if (StrEqual(classname, "weapon_pistol", false)
        || StrEqual(classname, "weapon_pistol_magnum", false)
        || StrEqual(classname, "weapon_melee", false)
        || StrEqual(classname, "weapon_chainsaw", false))
    {
        return 1;
    }

    // Slot 2: throwables.
    if (StrEqual(classname, "weapon_pipe_bomb", false)
        || StrEqual(classname, "weapon_molotov", false)
        || StrEqual(classname, "weapon_vomitjar", false))
    {
        return 2;
    }

    // Slot 3: medical items and upgrade packs.
    if (StrEqual(classname, "weapon_first_aid_kit", false)
        || StrEqual(classname, "weapon_defibrillator", false)
        || StrEqual(classname, "weapon_upgradepack_incendiary", false)
        || StrEqual(classname, "weapon_upgradepack_explosive", false))
    {
        return 3;
    }

    // Slot 4: pills and adrenaline.
    if (StrEqual(classname, "weapon_pain_pills", false)
        || StrEqual(classname, "weapon_adrenaline", false))
    {
        return 4;
    }

    return -1;
}

bool IsTabEquipSpawnEntity(int item)
{
    if (!IsTabEquipItem(item))
    {
        return false;
    }

    char classname[64];
    if (!GetEntityClassname(item, classname, sizeof(classname)))
    {
        return false;
    }

    int length = strlen(classname);
    return length > 6
        && classname[length - 6] == '_'
        && classname[length - 5] == 's'
        && classname[length - 4] == 'p'
        && classname[length - 3] == 'a'
        && classname[length - 2] == 'w'
        && classname[length - 1] == 'n';
}

// Give an existing dropped weapon entity when possible. Map spawn entities
// are converted through GivePlayerItem, then removed only after confirmation.
bool GiveWorldTabEquipItem(int receiver, int slot, int itemRef, const char[] classname)
{
    int item = EntRefToEntIndex(itemRef);
    if (!IsTabEquipSurvivorReady(receiver) || slot < 0
        || slot >= TAB_EQUIP_SLOT_COUNT || !IsTabEquipItem(item)
        || IsTabEquipItem(GetPlayerWeaponSlot(receiver, slot))
        || !HasEntProp(item, Prop_Send, "m_hOwnerEntity")
        || GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") > 0)
    {
        return false;
    }

    if (!IsTabEquipSpawnEntity(item))
    {
        if (EquipDroppedTabEquipRef(receiver, slot, itemRef))
        {
            return true;
        }

        // If the exact entity attached somewhere unexpected, do not create
        // another item or risk replacing a different inventory slot.
        item = EntRefToEntIndex(itemRef);
        if (!IsTabEquipItem(item))
        {
            return false;
        }

        int owner = GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity");
        if (owner == receiver)
        {
            // The class-to-slot mapping did not match the engine's slot.
            // Detach the exact entity again instead of leaving it in the
            // recipient's wrong slot or creating a replacement.
            RemovePlayerItem(receiver, item);
            item = EntRefToEntIndex(itemRef);
            return false;
        }
        if (owner > 0 && owner <= MaxClients)
        {
            return false;
        }
    }

    int receiverUserId = GetClientUserId(receiver);
    int givenItem = GivePlayerItem(receiver, classname);
    if (givenItem <= MaxClients || !IsValidEntity(givenItem))
    {
        return false;
    }

    if (GetClientOfUserId(receiverUserId) == receiver
        && GetPlayerWeaponSlot(receiver, slot) == givenItem
        && GetEntPropEnt(givenItem, Prop_Send, "m_hOwnerEntity") == receiver)
    {
        item = EntRefToEntIndex(itemRef);
        if (IsTabEquipItem(item) && item != givenItem
            && GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") <= 0)
        {
            RemoveEntity(item);
        }
        return true;
    }

    // Roll back a GivePlayerItem result that did not enter the expected slot.
    if (IsTabEquipItem(givenItem)
        && GetEntPropEnt(givenItem, Prop_Send, "m_hOwnerEntity") == receiver)
    {
        int givenItemRef = EntIndexToEntRef(givenItem);
        RemovePlayerItem(receiver, givenItem);
        givenItem = EntRefToEntIndex(givenItemRef);
        if (IsTabEquipItem(givenItem)
            && GetEntPropEnt(givenItem, Prop_Send, "m_hOwnerEntity") == -1)
        {
            RemoveEntity(givenItem);
        }
    }
    return false;
}

// If the donor's matching slot is empty, give them the pickup first.
// Otherwise prefer active human survivors, nearest first, then survivor bots.
// Never exchange the world pickup with the donor's own occupied slot.
bool TryDepositWorldTabEquipItem(int donor, int item, int slot, const char[] classname)
{
    if (!IsTabEquipSurvivorReady(donor) || !IsTabEquipItem(item)
        || slot < 0 || slot >= TAB_EQUIP_SLOT_COUNT
        || !HasEntProp(item, Prop_Send, "m_hOwnerEntity")
        || GetEntPropEnt(item, Prop_Send, "m_hOwnerEntity") > 0)
    {
        return false;
    }

    int itemRef = EntIndexToEntRef(item);

    // The initiator has first refusal when their matching slot is empty.
    // If this exact-entity pickup fails, continue to eligible teammates.
    bool triedSelfPickup = false;
    if (!IsTabEquipItem(GetPlayerWeaponSlot(donor, slot)))
    {
        triedSelfPickup = true;
        if (GiveWorldTabEquipItem(donor, slot, itemRef, classname))
        {
            DebugLog("%N: picked up world item %s through TAB Deposit priority",
                donor, classname);
            return true;
        }
    }

    bool tried[MAXPLAYERS + 1];
    for (int i = 1; i <= MaxClients; i++)
    {
        tried[i] = false;
    }

    float donorOrigin[3];
    GetClientAbsOrigin(donor, donorOrigin);

    for (int pass = 0; pass < 2; pass++)
    {
        for (int attempt = 0; attempt < MaxClients; attempt++)
        {
            float nearestDistance = 999999999.0;
            int nearestRecipient = -1;

            for (int candidate = 1; candidate <= MaxClients; candidate++)
            {
                if (tried[candidate] || candidate == donor
                    || !IsTabEquipGivePair(donor, candidate)
                    || IsTabEquipItem(GetPlayerWeaponSlot(candidate, slot)))
                {
                    continue;
                }

                if (pass == 0 && !IsHumanClient(candidate))
                {
                    continue;
                }
                if (pass == 1 && !IsTabEquipBot(candidate))
                {
                    continue;
                }

                float candidateOrigin[3];
                GetClientAbsOrigin(candidate, candidateOrigin);
                float distance = GetVectorDistance(donorOrigin, candidateOrigin, true);
                if (distance < nearestDistance)
                {
                    nearestDistance = distance;
                    nearestRecipient = candidate;
                }
            }

            if (nearestRecipient == -1)
            {
                break;
            }

            tried[nearestRecipient] = true;
            if (GiveWorldTabEquipItem(nearestRecipient, slot, itemRef, classname))
            {
                int givenItem = GetPlayerWeaponSlot(nearestRecipient, slot);
                if (IsHumanClient(nearestRecipient))
                {
                    AnnounceConfirmedTabTransfer(donor, nearestRecipient, givenItem);
                    SpeakTabEquipConcept(donor, "PlayerAlertGiveItem");
                    ShowTabEquipReceivedHelp(nearestRecipient);
                }
                DebugLog("%N: deposited world item %s to %N",
                    donor, classname, nearestRecipient);
                return true;
            }

            DebugLog("%N: world-item deposit to %N failed; trying next recipient",
                donor, nearestRecipient);
        }
    }

    // Keep the self-pickup fallback if the donor's slot became empty while
    // teammate recipients were being checked. Do not retry a failed first
    // priority attempt from the start of this function.
    if (!triedSelfPickup && GiveWorldTabEquipItem(donor, slot, itemRef, classname))
    {
        DebugLog("%N: picked up world item %s through TAB Deposit fallback",
            donor, classname);
        return true;
    }

    return false;
}

bool ExchangeTabEquipItems(int client, int bot, int slot, int heldItem, int botItem)
{
    if (!IsHumanClient(client) || !IsTabEquipBot(bot)
        || !IsTabEquipGivePair(client, bot)
        || slot < 0 || slot >= TAB_EQUIP_SLOT_COUNT
        || !IsTabEquipItem(heldItem) || !IsTabEquipItem(botItem)
        || heldItem == botItem)
    {
        return false;
    }

    int playerRef = EntIndexToEntRef(heldItem);
    int botRef = EntIndexToEntRef(botItem);
    if (!OwnsTabEquipRef(client, slot, playerRef)
        || !OwnsTabEquipRef(bot, slot, botRef))
    {
        return false;
    }
    int playerUserId = GetClientUserId(client);
    int botUserId = GetClientUserId(bot);
    int playerReserve = slot == 0 ? L4D_GetReserveAmmo(client, heldItem) : 0;
    int botReserve = slot == 0 ? L4D_GetReserveAmmo(bot, botItem) : 0;

    // Both drops must succeed before either pickup. Perform the entire
    // exchange in this command, with no timer or ground proximity search.
    if (DropTabEquipItem(client, slot, heldItem) == playerRef
        && GetClientOfUserId(playerUserId) == client
        && GetClientOfUserId(botUserId) == bot
        && IsTabEquipGivePair(client, bot)
        && OwnsTabEquipRef(bot, slot, botRef)
        && DropTabEquipItem(bot, slot, EntRefToEntIndex(botRef)) == botRef
        && GetClientOfUserId(playerUserId) == client
        && GetClientOfUserId(botUserId) == bot
        && IsTabEquipGivePair(client, bot)
        && EquipDroppedTabEquipRef(client, slot, botRef)
        && GetClientOfUserId(playerUserId) == client
        && GetClientOfUserId(botUserId) == bot
        && IsTabEquipGivePair(client, bot)
        && EquipDroppedTabEquipRef(bot, slot, playerRef)
        && GetClientOfUserId(playerUserId) == client
        && GetClientOfUserId(botUserId) == bot
        && IsTabEquipGivePair(client, bot)
        && OwnsTabEquipRef(client, slot, botRef)
        && OwnsTabEquipRef(bot, slot, playerRef))
    {
        if (slot == 0)
        {
            // Clear the old ammo types before assigning the incoming reserves.
            // This also handles exchanges between weapons sharing an ammo type.
            L4D_SetReserveAmmo(client, EntRefToEntIndex(playerRef), 0);
            L4D_SetReserveAmmo(bot, EntRefToEntIndex(botRef), 0);
            L4D_SetReserveAmmo(client, EntRefToEntIndex(botRef), botReserve);
            L4D_SetReserveAmmo(bot, EntRefToEntIndex(playerRef), playerReserve);
        }
        // Player-to-bot inventory cycling is intentionally silent.
        return true;
    }

    // Roll back a partial exchange: first release any swapped entity, then
    // try to return each original. Never displace unrelated items or create
    // replacements if the engine or another plugin has removed an entity.
    if (GetClientOfUserId(playerUserId) == client && OwnsTabEquipRef(client, slot, botRef))
    {
        DropTabEquipItem(client, slot, EntRefToEntIndex(botRef));
    }
    if (GetClientOfUserId(botUserId) == bot && OwnsTabEquipRef(bot, slot, playerRef))
    {
        DropTabEquipItem(bot, slot, EntRefToEntIndex(playerRef));
    }
    bool playerRestored = GetClientOfUserId(playerUserId) == client
        && RestoreTabEquipExchangeItem(client, slot, playerRef, playerReserve);
    bool botRestored = GetClientOfUserId(botUserId) == bot
        && RestoreTabEquipExchangeItem(bot, slot, botRef, botReserve);
    if (!playerRestored || !botRestored)
    {
        LogError("TAB equipment exchange failed; original items could not both be restored (slot %d).", slot);
    }
    return false;
}

void ShowTabEquipDropHelp(int client)
{
    if (!IsHumanClient(client))
    {
        return;
    }
    PrintHintText(client, "%T", "TAB_EquipDropHelp", client);
}

// Private hint controls for the human recipient.
void ShowTabEquipReceivedHelp(int recipient)
{
    if (!IsHumanClient(recipient) || !RBSPData_IsMember(recipient))
    {
        return;
    }
    PrintHintText(recipient, "%T", "TAB_EquipGiveHelp", recipient);
}

bool IsWitchEntity(int entity)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        return false;
    }
    char classname[32];
    GetEntityClassname(entity, classname, sizeof(classname));
    return StrEqual(classname, "witch") || StrEqual(classname, "witch_bride");
}

bool TraceLookRay(int client, int &entity, float hitPosition[3])
{
    float eyePosition[3];
    float eyeAngles[3];
    float lookDirection[3];
    float endPosition[3];

    GetClientEyePosition(client, eyePosition);
    GetClientEyeAngles(client, eyeAngles);
    GetAngleVectors(eyeAngles, lookDirection, NULL_VECTOR, NULL_VECTOR);

    endPosition[0] = eyePosition[0] + lookDirection[0] * TRACE_DISTANCE;
    endPosition[1] = eyePosition[1] + lookDirection[1] * TRACE_DISTANCE;
    endPosition[2] = eyePosition[2] + lookDirection[2] * TRACE_DISTANCE;

    Handle trace = TR_TraceRayFilterEx(
        eyePosition,
        endPosition,
        MASK_SHOT,
        RayType_EndPoint,
        TraceFilter_IgnoreViewer,
        client
    );

    bool didHit = TR_DidHit(trace);
    entity = -1;

    hitPosition[0] = endPosition[0];
    hitPosition[1] = endPosition[1];
    hitPosition[2] = endPosition[2];

    if (didHit)
    {
        entity = TR_GetEntityIndex(trace);
        TR_GetEndPosition(hitPosition, trace);
    }

    delete trace;
    return didHit;
}

int TraceLookHull(int client)
{
    float eyePosition[3];
    float eyeAngles[3];
    float lookDirection[3];
    float endPosition[3];

    GetClientEyePosition(client, eyePosition);
    GetClientEyeAngles(client, eyeAngles);
    GetAngleVectors(eyeAngles, lookDirection, NULL_VECTOR, NULL_VECTOR);

    endPosition[0] = eyePosition[0] + lookDirection[0] * TRACE_DISTANCE;
    endPosition[1] = eyePosition[1] + lookDirection[1] * TRACE_DISTANCE;
    endPosition[2] = eyePosition[2] + lookDirection[2] * TRACE_DISTANCE;

    float mins[3];
    float maxs[3];

    mins[0] = -TRACE_HULL_SIZE;
    mins[1] = -TRACE_HULL_SIZE;
    mins[2] = -TRACE_HULL_SIZE;

    maxs[0] = TRACE_HULL_SIZE;
    maxs[1] = TRACE_HULL_SIZE;
    maxs[2] = TRACE_HULL_SIZE;

    Handle trace = TR_TraceHullFilterEx(
        eyePosition,
        endPosition,
        mins,
        maxs,
        MASK_SHOT,
        TraceFilter_IgnoreViewer,
        client
    );

    int entity = -1;

    if (TR_DidHit(trace))
    {
        entity = TR_GetEntityIndex(trace);
    }

    delete trace;
    return entity;
}

bool HasClearViewToPlayer(int viewer, int target)
{
    float eyePosition[3];
    GetClientEyePosition(viewer, eyePosition);

    // Try several points on the target. This lets partially visible players
    // count as visible instead of requiring one exact chest point.
    float targetPoints[3][3];

    GetClientEyePosition(target, targetPoints[0]);

    GetClientAbsOrigin(target, targetPoints[1]);
    targetPoints[1][2] += 40.0;

    GetClientAbsOrigin(target, targetPoints[2]);
    targetPoints[2][2] += 20.0;

    for (int i = 0; i < 3; i++)
    {
        Handle trace = TR_TraceRayFilterEx(
            eyePosition,
            targetPoints[i],
            MASK_SHOT,
            RayType_EndPoint,
            TraceFilter_IgnoreViewer,
            viewer
        );

        bool clear = true;

        if (TR_DidHit(trace))
        {
            int hitEntity = TR_GetEntityIndex(trace);
            float fraction = TR_GetFraction(trace);

            clear = (hitEntity == target || fraction >= 0.98);
        }

        delete trace;

        if (clear)
        {
            return true;
        }
    }

    return false;
}

public bool TraceFilter_IgnoreViewer(int entity, int contentsMask, any data)
{
    if (entity == data)
    {
        return false;
    }
    return true;
}

bool IsHumanClient(int client)
{
    return client >= 1
        && client <= MaxClients
        && IsClientInGame(client)
        && !IsFakeClient(client);
}


void PrecacheTabRosterModels()
{
    for (int index = 0; index < TAB_SURVIVOR_CHARACTER_COUNT; index++)
    {
        g_iTabStockModelIds[index] = PrecacheModel(
            g_sTabSurvivorModels[index],
            true
        );

        if (g_iTabStockModelIds[index] <= 0)
        {
            LogError(
                "[RBS TAB] Could not precache Survivor model %s.",
                g_sTabSurvivorModels[index]
            );
            g_iTabStockModelIds[index] = -1;
        }
    }
}

int GetTabStockCharacterIndex(int modelId)
{
    for (int index = 0; index < TAB_SURVIVOR_CHARACTER_COUNT; index++)
    {
        if (g_iTabStockModelIds[index] > 0
            && g_iTabStockModelIds[index] == modelId)
        {
            return index;
        }
    }

    return -1;
}

int GetTabModelCharacterIndex(int client)
{
    if (client < 1
        || client > MaxClients
        || !IsClientInGame(client)
        || GetClientTeam(client) != TAB_TEAM_SURVIVOR)
    {
        return -1;
    }

    // Match CHAR: the actual networked model is authoritative for stock
    // survivors. Do not infer identity from m_survivorCharacter.
    int modelId = GetEntProp(client, Prop_Send, "m_nModelIndex");
    int characterIndex = GetTabStockCharacterIndex(modelId);
    if (characterIndex != -1)
    {
        return characterIndex;
    }

    // Match CHAR's fallback for custom model paths.
    int gender = GetEntProp(client, Prop_Send, "m_Gender");
    switch (gender)
    {
        case 3: return 4; // Bill
        case 4: return 5; // Zoey
        case 5: return 6; // Francis
        case 6: return 7; // Louis
        case 7: return 0; // Nick
        case 8: return 1; // Rochelle
        case 9: return 2; // Coach
        case 10: return 3; // Ellis
    }

    return -1;
}

void GetTabRosterCharacterName(int client, char[] buffer, int maxlen)
{
    buffer[0] = '\0';

    int characterIndex = GetTabModelCharacterIndex(client);
    if (characterIndex == -1)
    {
        return;
    }

    strcopy(buffer, maxlen, g_sTabSurvivorNames[characterIndex]);
}

int GetClientPingMilliseconds(int client)
{
    int ping = RBSPData_GetPing(client);
    return ping == RBS_PDATA_PING_UNAVAILABLE ? 0 : ping;
}

void BuildDashSeparator(int length, char[] buffer, int maxlen)
{
    if (maxlen <= 0)
    {
        return;
    }

    if (length < 1)
    {
        buffer[0] = '\0';
        return;
    }

    if (length >= maxlen)
    {
        length = maxlen - 1;
    }

    for (int index = 0; index < length; index++)
    {
        buffer[index] = '-';
    }

    buffer[length] = '\0';
}

bool RosterPlayerComesBefore(
    int firstPlayer,
    bool firstMember,
    int firstRank,
    int secondPlayer,
    bool secondMember,
    int secondRank)
{
    if (firstMember != secondMember)
    {
        return firstMember;
    }

    if (firstMember && firstRank != secondRank)
    {
        return firstRank < secondRank;
    }

    char firstName[MAX_NAME_LENGTH];
    char secondName[MAX_NAME_LENGTH];

    GetClientName(firstPlayer, firstName, sizeof(firstName));
    GetClientName(secondPlayer, secondName, sizeof(secondName));

    int nameOrder = strcmp(firstName, secondName, false);
    if (nameOrder != 0)
    {
        return nameOrder < 0;
    }

    return firstPlayer < secondPlayer;
}

void GetClientLanguageCode(int client, char[] buffer, int maxlen)
{
    int language = GetClientLanguage(client);

    char languageName[64];
    GetLanguageInfo(
        language,
        buffer,
        maxlen,
        languageName,
        sizeof(languageName)
    );
}

void GetClientSteam2Id(int client, char[] buffer, int maxlen)
{
    if (client >= 1
        && client <= MaxClients
        && IsClientConnected(client)
        && !IsFakeClient(client)
        && GetClientAuthId(client, AuthId_Steam2, buffer, maxlen, false)
        && buffer[0] != '\0')
    {
        return;
    }

    strcopy(buffer, maxlen, "STEAM_ID_PENDING");
}

void FormatMemberRankText(int rank, char[] buffer, int maxlen)
{
    if (rank == RBS_PDATA_RANK_UNAVAILABLE)
    {
        buffer[0] = '\0';
        return;
    }

    Format(buffer, maxlen, "\x04#%d\x01", rank);
}

int AppendRosterField(
    int recipient,
    int colorClient,
    char[] line,
    int maxlen,
    int lineLength,
    const char[] visibleText,
    const char[] formattedText)
{
    int fieldLength = strlen(visibleText);
    if (fieldLength <= 0)
    {
        return lineLength;
    }

    int separatorLength = lineLength > 0 ? 1 : 0;
    if (lineLength > 0
        && lineLength + separatorLength + fieldLength > PLAYER_LIST_LINE_LIMIT)
    {
        CPrintToChatEx(recipient, colorClient, "%s", line);
        strcopy(line, maxlen, "    ");
        lineLength = 4;
        separatorLength = 1;
    }

    if (lineLength > 0)
    {
        StrCat(line, maxlen, " ");
    }

    StrCat(line, maxlen, formattedText);

    // strlen counts UTF-8 bytes, keeping the budget conservative for
    // multibyte names and GeoIP values as well as the engine chat payload.
    return lineLength + separatorLength + fieldLength;
}

void ShowPlayersInGame(int recipient)
{
    if (!IsHumanClient(recipient))
    {
        return;
    }

    char separator[MAX_ROSTER_MESSAGE];
    BuildDashSeparator(
        PLAYER_LIST_SEPARATOR_LENGTH,
        separator,
        sizeof(separator)
    );

    int players[MAXPLAYERS + 1];
    bool members[MAXPLAYERS + 1];
    int ranks[MAXPLAYERS + 1];
    int playerCount = 0;

    for (int player = 1; player <= MaxClients; player++)
    {
        if (!IsHumanClient(player))
        {
            continue;
        }

        players[playerCount] = player;
        members[playerCount] = RBSPData_IsMember(player);
        ranks[playerCount] = members[playerCount]
            ? RBSPData_GetRank(player)
            : RBS_PDATA_RANK_UNAVAILABLE;

        playerCount++;
    }

    for (int first = 0; first < playerCount - 1; first++)
    {
        for (int second = first + 1; second < playerCount; second++)
        {
            if (!RosterPlayerComesBefore(
                    players[second],
                    members[second],
                    ranks[second],
                    players[first],
                    members[first],
                    ranks[first]))
            {
                continue;
            }

            int playerSwap = players[first];
            players[first] = players[second];
            players[second] = playerSwap;

            bool memberSwap = members[first];
            members[first] = members[second];
            members[second] = memberSwap;

            int rankSwap = ranks[first];
            ranks[first] = ranks[second];
            ranks[second] = rankSwap;
        }
    }

    CPrintToChat(recipient, "\x05%s\x01", separator);

    for (int index = 0; index < playerCount; index++)
    {
        int player = players[index];
        int ping = GetClientPingMilliseconds(player);

        char languageCode[16];
        GetClientLanguageCode(player, languageCode, sizeof(languageCode));

        char country[64];
        bool hasCountry = RBSPData_GetCountry(player, country, sizeof(country))
            && country[0] != '\0';

        char languageCountry[96];
        if (languageCode[0] != '\0' && hasCountry)
        {
            Format(languageCountry, sizeof(languageCountry), "%s - %s", languageCode, country);
        }
        else if (languageCode[0] != '\0')
        {
            strcopy(languageCountry, sizeof(languageCountry), languageCode);
        }
        else if (hasCountry)
        {
            strcopy(languageCountry, sizeof(languageCountry), country);
        }
        else
        {
            languageCountry[0] = '\0';
        }

        char steamId[32];
        GetClientSteam2Id(player, steamId, sizeof(steamId));

        char rankText[16];
        char rankVisible[16];
        char pointsText[64];

        rankText[0] = '\0';
        rankVisible[0] = '\0';
        pointsText[0] = '\0';

        if (members[index])
        {
            FormatMemberRankText(ranks[index], rankText, sizeof(rankText));
            if (rankText[0] != '\0')
            {
                Format(rankVisible, sizeof(rankVisible), "#%d", ranks[index]);
            }

            Format(
                pointsText,
                sizeof(pointsText),
                "%T",
                "TAB_RosterPoints",
                recipient,
                RBSPData_GetPoints(player)
            );
        }

        char line[MAX_ROSTER_MESSAGE];
        char visibleField[MAX_ROSTER_MESSAGE];
        char formattedField[MAX_ROSTER_MESSAGE];
        int lineLength = 0;
        line[0] = '\0';

        if (rankText[0] != '\0')
        {
            lineLength = AppendRosterField(
                recipient,
                player,
                line,
                sizeof(line),
                lineLength,
                rankVisible,
                rankText
            );
        }

        char playerName[MAX_NAME_LENGTH];
        GetClientName(player, playerName, sizeof(playerName));
        Format(formattedField, sizeof(formattedField), "{teamcolor}%s{default}", playerName);
        lineLength = AppendRosterField(
            recipient,
            player,
            line,
            sizeof(line),
            lineLength,
            playerName,
            formattedField
        );

        char survivorName[16];
        GetTabRosterCharacterName(player, survivorName, sizeof(survivorName));
        if (survivorName[0] != '\0')
        {
            Format(visibleField, sizeof(visibleField), "(%s)", survivorName);
            strcopy(formattedField, sizeof(formattedField), visibleField);
            lineLength = AppendRosterField(
                recipient,
                player,
                line,
                sizeof(line),
                lineLength,
                visibleField,
                formattedField
            );
        }

        Format(visibleField, sizeof(visibleField), "%dms", ping);
        strcopy(formattedField, sizeof(formattedField), visibleField);
        lineLength = AppendRosterField(
            recipient,
            player,
            line,
            sizeof(line),
            lineLength,
            visibleField,
            formattedField
        );

        if (languageCountry[0] != '\0')
        {
            Format(formattedField, sizeof(formattedField), "\x05%s\x01", languageCountry);
            lineLength = AppendRosterField(
                recipient,
                player,
                line,
                sizeof(line),
                lineLength,
                languageCountry,
                formattedField
            );
        }

        if (steamId[0] != '\0')
        {
            strcopy(visibleField, sizeof(visibleField), steamId);
            strcopy(formattedField, sizeof(formattedField), steamId);
            lineLength = AppendRosterField(
                recipient,
                player,
                line,
                sizeof(line),
                lineLength,
                visibleField,
                formattedField
            );
        }

        if (pointsText[0] != '\0')
        {
            Format(formattedField, sizeof(formattedField), "\x05%s\x01", pointsText);
            lineLength = AppendRosterField(
                recipient,
                player,
                line,
                sizeof(line),
                lineLength,
                pointsText,
                formattedField
            );
        }

        if (lineLength > 0)
        {
            CPrintToChatEx(recipient, player, "%s", line);
        }
    }

    CPrintToChat(recipient, "\x05%s\x01", separator);
}

public void PrepareTabPreferenceSchema()
{
    if (g_bTabPreferenceSchemaReady || g_bTabPreferenceSchemaConnectPending)
    {
        return;
    }

    g_bTabPreferenceSchemaConnectPending = true;
    SQL_TConnect(SQL_OnTabPreferenceSchemaConnect, TAB_DATABASE_CONFIG);
}

public void SQL_OnTabPreferenceSchemaConnect(Handle owner, Handle hndl, const char[] error, any data)
{
    g_bTabPreferenceSchemaConnectPending = false;

    if (hndl == null)
    {
        g_bTabPreferenceSchemaReady = false;
        LogError(
            "[RBS TAB] [SQL] Schema database connection failed for configuration=\"%s\": %s",
            TAB_DATABASE_CONFIG,
            error
        );
        if (g_hTabPreferenceSchemaRetryTimer == null)
        {
            g_hTabPreferenceSchemaRetryTimer = CreateTimer(
                TAB_DATABASE_RETRY_INTERVAL,
                Timer_RetryTabPreferenceSchema
            );
        }
        return;
    }

    Database db = view_as<Database>(hndl);
    g_bTabPreferenceSchemaReady = EnsureTabPreferenceTable(db);
    delete db;

    if (!g_bTabPreferenceSchemaReady)
    {
        if (g_hTabPreferenceSchemaRetryTimer == null)
        {
            g_hTabPreferenceSchemaRetryTimer = CreateTimer(
                TAB_DATABASE_RETRY_INTERVAL,
                Timer_RetryTabPreferenceSchema
            );
        }
        return;
    }

    delete g_hTabPreferenceSchemaRetryTimer;
    g_hTabPreferenceSchemaRetryTimer = null;

    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsHumanClient(client))
        {
            StartTabPreferenceDatabaseLoad(client);
        }
    }

    ScheduleTabPreferenceFlush(TAB_PREFERENCE_FLUSH_DELAY);
}

public Action Timer_RetryTabPreferenceSchema(Handle timer, any data)
{
    g_hTabPreferenceSchemaRetryTimer = null;
    PrepareTabPreferenceSchema();
    return Plugin_Stop;
}

public bool EnsureTabPreferenceTable(Database db)
{
    if (db == null)
    {
        return false;
    }

    char query[1024];
    FormatEx(
        query,
        sizeof(query),
        "CREATE TABLE IF NOT EXISTS `%s` ("
        ... "`steamid` VARCHAR(32) NOT NULL,"
        ... "`preference` VARCHAR(64) NOT NULL,"
        ... "`value` VARCHAR(512) NOT NULL,"
        ... "`updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,"
        ... "PRIMARY KEY (`steamid`, `preference`),"
        ... "KEY `idx_preference_updated` (`preference`, `updated_at`)"
        ... ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;",
        TAB_PREFERENCE_DATABASE_TABLE
    );

    if (!SQL_FastQuery(db, query))
    {
        char error[256];
        SQL_GetError(db, error, sizeof(error));
        if (error[0] == '\0')
        {
            strcopy(error, sizeof(error), "unknown database error");
        }
        LogError(
            "[RBS TAB] [SQL] Failed to ensure table=\"%s\": %s",
            TAB_PREFERENCE_DATABASE_TABLE,
            error
        );
        return false;
    }

    return true;
}

public bool StartTabPreferenceDatabaseLoad(int client)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    if (g_bTabPreferenceDatabaseLoaded[client]
        || g_bTabPreferenceDatabaseLoadPending[client])
    {
        return g_bTabPreferenceDatabaseLoaded[client];
    }

    if (!g_bTabPreferenceSchemaReady)
    {
        PrepareTabPreferenceSchema();
        return false;
    }

    if (GetEngineTime() < g_fTabPreferenceDatabaseNextLoadAttempt[client])
    {
        return false;
    }

    char steam2[32];
    if (!GetTabSteam2Id(client, steam2, sizeof(steam2)))
    {
        g_fTabPreferenceDatabaseNextLoadAttempt[client] = GetEngineTime() + TAB_DATABASE_RETRY_INTERVAL;
        return false;
    }

    g_bTabPreferenceDatabaseLoadPending[client] = true;
    SQL_TConnect(
        SQL_OnTabPreferenceLoadConnect,
        TAB_DATABASE_CONFIG,
        GetClientSerial(client)
    );
    return true;
}

public void SQL_OnTabPreferenceLoadConnect(Handle owner, Handle hndl, const char[] error, any data)
{
    int client = GetClientFromSerial(data);
    if (client == 0)
    {
        if (hndl != null)
        {
            Database staleDb = view_as<Database>(hndl);
            delete staleDb;
        }
        return;
    }

    g_bTabPreferenceDatabaseLoadPending[client] = false;

    if (hndl == null)
    {
        char steam2[32];
        GetTabSteam2Id(client, steam2, sizeof(steam2));
        LogError(
            "[RBS TAB] [SQL] Preference load connection failed for client=%d steamid=\"%s\": %s",
            client,
            steam2,
            error
        );
        g_fTabPreferenceDatabaseNextLoadAttempt[client] = GetEngineTime() + TAB_DATABASE_RETRY_INTERVAL;
        StartTabPreferenceRestoreTimer(client);
        return;
    }

    Database db = view_as<Database>(hndl);
    char steam2[32];
    if (!IsHumanClient(client) || !GetTabSteam2Id(client, steam2, sizeof(steam2)))
    {
        delete db;
        g_fTabPreferenceDatabaseNextLoadAttempt[client] = GetEngineTime() + TAB_DATABASE_RETRY_INTERVAL;
        return;
    }

    char escapedSteam2[65];
    db.Escape(steam2, escapedSteam2, sizeof(escapedSteam2));

    char query[512];
    FormatEx(
        query,
        sizeof(query),
        "SELECT `preference`, `value` FROM `%s` WHERE `steamid` = '%s';",
        TAB_PREFERENCE_DATABASE_TABLE,
        escapedSteam2
    );

    DBResultSet results = SQL_Query(db, query);
    if (results == null || !results.HasResults)
    {
        char queryError[256];
        queryError[0] = '\0';
        SQL_GetError(db, queryError, sizeof(queryError));
        if (results != null)
        {
            delete results;
        }
        delete db;

        if (queryError[0] == '\0')
        {
            strcopy(queryError, sizeof(queryError), "query returned no result set");
        }
        LogError(
            "[RBS TAB] [SQL] Preference load query failed for client=%d steamid=\"%s\": %s",
            client,
            steam2,
            queryError
        );
        g_fTabPreferenceDatabaseNextLoadAttempt[client] = GetEngineTime() + TAB_DATABASE_RETRY_INTERVAL;
        StartTabPreferenceRestoreTimer(client);
        return;
    }

    ClearTabPreferenceCacheForSteam2(steam2);

    char preference[64];
    char value[TAB_PREFERENCE_VALUE_MAX];
    char mapKey[TAB_PREFERENCE_KEY_MAX];
    while (results.FetchRow())
    {
        results.FetchString(0, preference, sizeof(preference));
        results.FetchString(1, value, sizeof(value));
        if (preference[0] == '\0')
        {
            continue;
        }

        FormatEx(mapKey, sizeof(mapKey), "steam2:%s:%s", steam2, preference);
        g_hTabPreferences.SetString(mapKey, value, true);
    }

    delete results;
    delete db;

    OverlayPendingTabPreferenceWrites(steam2);
    g_bTabPreferenceDatabaseLoaded[client] = true;
    ApplyTabMenuDisabled(client,
        ReadRawBooleanTabPreference(client, TAB_DISABLE_MENU_PREFERENCE_KEY));
    g_fTabPreferenceDatabaseNextLoadAttempt[client] = 0.0;
    ScheduleTabPreferenceFlush(TAB_PREFERENCE_FLUSH_DELAY);

    if (!TryLoadTabPreferences(client))
    {
        StartTabPreferenceRestoreTimer(client);
    }
    else
    {
        StopTabPreferenceRestoreTimer(client);
    }
}

public void ClearTabPreferenceCacheForSteam2(const char[] steam2)
{
    if (g_hTabPreferences == null)
    {
        return;
    }

    char prefix[48];
    FormatEx(prefix, sizeof(prefix), "steam2:%s:", steam2);
    StringMapSnapshot snapshot = g_hTabPreferences.Snapshot();
    char key[TAB_PREFERENCE_KEY_MAX];
    for (int i = 0; i < snapshot.Length; i++)
    {
        snapshot.GetKey(i, key, sizeof(key));
        if (StrContains(key, prefix, false) == 0)
        {
            g_hTabPreferences.Remove(key);
        }
    }
    delete snapshot;
}

public void OverlayPendingTabPreferenceWrites(const char[] steam2)
{
    if (g_hTabPreferences == null || g_hTabPendingPreferenceWrites == null)
    {
        return;
    }

    char prefix[40];
    FormatEx(prefix, sizeof(prefix), "%s|", steam2);
    StringMapSnapshot snapshot = g_hTabPendingPreferenceWrites.Snapshot();
    char pendingKey[TAB_PREFERENCE_KEY_MAX];
    char value[TAB_PREFERENCE_VALUE_MAX];
    char mapKey[TAB_PREFERENCE_KEY_MAX];
    for (int i = 0; i < snapshot.Length; i++)
    {
        snapshot.GetKey(i, pendingKey, sizeof(pendingKey));
        if (StrContains(pendingKey, prefix, false) != 0
            || !g_hTabPendingPreferenceWrites.GetString(pendingKey, value, sizeof(value)))
        {
            continue;
        }

        int separator = StrContains(pendingKey, "|");
        if (separator <= 0 || pendingKey[separator + 1] == '\0')
        {
            continue;
        }

        FormatEx(mapKey, sizeof(mapKey), "steam2:%s:%s", steam2, pendingKey[separator + 1]);
        g_hTabPreferences.SetString(mapKey, value, true);
    }
    delete snapshot;
}

public bool IsTabPreferenceWriteReady(const char[] steam2)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsHumanClient(client) && StrEqual(g_sClientSteam2[client], steam2, false)
            && !g_bTabPreferenceDatabaseLoaded[client])
        {
            return false;
        }
    }

    return true;
}

public bool HasReadyTabPreferenceWrites()
{
    if (g_hTabPendingPreferenceWrites == null || g_hTabPendingPreferenceWrites.Size == 0)
    {
        return false;
    }

    StringMapSnapshot snapshot = g_hTabPendingPreferenceWrites.Snapshot();
    char pendingKey[TAB_PREFERENCE_KEY_MAX];
    char steam2[32];
    bool ready = false;

    for (int i = 0; i < snapshot.Length; i++)
    {
        snapshot.GetKey(i, pendingKey, sizeof(pendingKey));
        int separator = StrContains(pendingKey, "|");
        if (separator <= 0)
        {
            continue;
        }

        strcopy(steam2, sizeof(steam2), pendingKey);
        steam2[separator] = '\0';
        if (IsTabPreferenceWriteReady(steam2))
        {
            ready = true;
            break;
        }
    }

    delete snapshot;
    return ready;
}

public void ScheduleTabPreferenceFlush(float delay)
{
    if (g_hTabPreferenceFlushTimer != null
        || !g_bTabPreferenceSchemaReady
        || !HasReadyTabPreferenceWrites())
    {
        return;
    }

    g_hTabPreferenceFlushTimer = CreateTimer(
        delay,
        Timer_FlushTabPreferenceWrites
    );
}

public Action Timer_FlushTabPreferenceWrites(Handle timer, any data)
{
    g_hTabPreferenceFlushTimer = null;
    StartTabPreferenceFlush();
    return Plugin_Stop;
}

public void StartTabPreferenceFlush()
{
    if (!g_bTabPreferenceSchemaReady
        || g_bTabPreferenceFlushConnectPending
        || !HasReadyTabPreferenceWrites())
    {
        return;
    }

    g_bTabPreferenceFlushConnectPending = true;
    SQL_TConnect(SQL_OnTabPreferenceFlushConnect, TAB_DATABASE_CONFIG);
}

public void SQL_OnTabPreferenceFlushConnect(Handle owner, Handle hndl, const char[] error, any data)
{
    g_bTabPreferenceFlushConnectPending = false;

    if (hndl == null)
    {
        LogError(
            "[RBS TAB] [SQL] Preference flush connection failed for configuration=\"%s\": %s",
            TAB_DATABASE_CONFIG,
            error
        );
        ScheduleTabPreferenceFlush(TAB_PREFERENCE_FLUSH_RETRY_INTERVAL);
        return;
    }

    Database db = view_as<Database>(hndl);
    if (!SQL_FastQuery(db, "START TRANSACTION;"))
    {
        char queryError[256];
        SQL_GetError(db, queryError, sizeof(queryError));
        LogError("[RBS TAB] [SQL] Could not start preference transaction: %s", queryError);
        delete db;
        ScheduleTabPreferenceFlush(TAB_PREFERENCE_FLUSH_RETRY_INTERVAL);
        return;
    }

    StringMapSnapshot snapshot = g_hTabPendingPreferenceWrites.Snapshot();
    char pendingKey[TAB_PREFERENCE_KEY_MAX];
    char steam2[32];
    char preference[64];
    char value[TAB_PREFERENCE_VALUE_MAX];
    char escapedSteam2[65];
    char escapedPreference[129];
    char escapedValue[(TAB_PREFERENCE_VALUE_MAX * 2) + 1];
    char query[2048];
    bool failed = false;

    for (int i = 0; i < snapshot.Length; i++)
    {
        snapshot.GetKey(i, pendingKey, sizeof(pendingKey));
        if (!g_hTabPendingPreferenceWrites.GetString(pendingKey, value, sizeof(value)))
        {
            continue;
        }

        int separator = StrContains(pendingKey, "|");
        if (separator <= 0 || pendingKey[separator + 1] == '\0')
        {
            LogError("[RBS TAB] [SQL] Invalid pending preference key; transaction cancelled.");
            failed = true;
            break;
        }

        strcopy(steam2, sizeof(steam2), pendingKey);
        steam2[separator] = '\0';
        strcopy(preference, sizeof(preference), pendingKey[separator + 1]);

        if (!IsTabPreferenceWriteReady(steam2))
        {
            continue;
        }

        db.Escape(steam2, escapedSteam2, sizeof(escapedSteam2));
        db.Escape(preference, escapedPreference, sizeof(escapedPreference));
        db.Escape(value, escapedValue, sizeof(escapedValue));

        FormatEx(
            query,
            sizeof(query),
            "INSERT INTO `%s` (`steamid`, `preference`, `value`) "
            ... "VALUES ('%s', '%s', '%s') "
            ... "ON DUPLICATE KEY UPDATE `value` = VALUES(`value`), `updated_at` = CURRENT_TIMESTAMP;",
            TAB_PREFERENCE_DATABASE_TABLE,
            escapedSteam2,
            escapedPreference,
            escapedValue
        );

        if (!SQL_FastQuery(db, query))
        {
            char queryError[256];
            SQL_GetError(db, queryError, sizeof(queryError));
            LogError(
                "[RBS TAB] [SQL] Preference upsert failed for steamid=\"%s\" preference=\"%s\": %s",
                steam2,
                preference,
                queryError
            );
            failed = true;
            break;
        }
    }

    if (failed)
    {
        SQL_FastQuery(db, "ROLLBACK;");
        delete snapshot;
        delete db;
        ScheduleTabPreferenceFlush(TAB_PREFERENCE_FLUSH_RETRY_INTERVAL);
        return;
    }

    if (!SQL_FastQuery(db, "COMMIT;"))
    {
        char queryError[256];
        SQL_GetError(db, queryError, sizeof(queryError));
        LogError("[RBS TAB] [SQL] Preference transaction commit failed: %s", queryError);
        SQL_FastQuery(db, "ROLLBACK;");
        delete snapshot;
        delete db;
        ScheduleTabPreferenceFlush(TAB_PREFERENCE_FLUSH_RETRY_INTERVAL);
        return;
    }

    for (int i = 0; i < snapshot.Length; i++)
    {
        snapshot.GetKey(i, pendingKey, sizeof(pendingKey));
        int separator = StrContains(pendingKey, "|");
        if (separator <= 0)
        {
            continue;
        }

        strcopy(steam2, sizeof(steam2), pendingKey);
        steam2[separator] = '\0';
        if (IsTabPreferenceWriteReady(steam2))
        {
            g_hTabPendingPreferenceWrites.Remove(pendingKey);
        }
    }

    delete snapshot;
    delete db;
    ScheduleTabPreferenceFlush(TAB_PREFERENCE_FLUSH_DELAY);
}

public void CacheTabSteam2IdFromAuth(int client, const char[] auth)
{
    if (client < 1 || client > MaxClients || auth[0] == '\0')
    {
        return;
    }

    if (StrContains(auth, "STEAM_", false) == 0 && StrContains(auth, ":") != -1)
    {
        strcopy(g_sClientSteam2[client], sizeof(g_sClientSteam2[]), auth);
    }
}

public bool GetTabSteam2Id(int client, char[] steam2, int maxlen)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    if (g_sClientSteam2[client][0] == '\0')
    {
        char retrieved[32];
        if (!GetClientAuthId(client, AuthId_Steam2, retrieved, sizeof(retrieved), false))
        {
            return false;
        }

        if (StrContains(retrieved, "STEAM_", false) != 0
            || StrContains(retrieved, ":") == -1)
        {
            return false;
        }

        strcopy(g_sClientSteam2[client], sizeof(g_sClientSteam2[]), retrieved);
    }

    strcopy(steam2, maxlen, g_sClientSteam2[client]);
    return true;
}

bool BuildTabPreferenceMapKey(int client, const char[] preference, char[] mapKey, int maxlen)
{
    if (preference[0] == '\0')
    {
        return false;
    }

    char steam2[32];
    if (!GetTabSteam2Id(client, steam2, sizeof(steam2)))
    {
        return false;
    }

    FormatEx(mapKey, maxlen, "steam2:%s:%s", steam2, preference);
    return true;
}

public bool GetTabPreferenceValue(int client, const char[] preference, char[] value, int maxlen)
{
    value[0] = '\0';

    if (g_hTabPreferences == null
        || client < 1 || client > MaxClients
        || !g_bTabPreferenceDatabaseLoaded[client])
    {
        return false;
    }

    char mapKey[TAB_PREFERENCE_KEY_MAX];
    if (!BuildTabPreferenceMapKey(client, preference, mapKey, sizeof(mapKey)))
    {
        return false;
    }

    int bytes;
    return g_hTabPreferences.GetString(mapKey, value, maxlen, bytes);
}

int GetServerTimeHHMM(char[] formattedTime, int maxlen)
{
    int timestamp = GetTime();
    FormatTime(formattedTime, maxlen, "%H:%M", timestamp);

    char numericTime[8];
    FormatTime(numericTime, sizeof(numericTime), "%H%M", timestamp);
    return StringToInt(numericTime);
}

bool IsAfterHoursActive()
{
    char serverTime[8];
    int currentTime = GetServerTimeHHMM(serverTime, sizeof(serverTime));
    return currentTime >= AFTERHOURS_START_HHMM
        && currentTime < AFTERHOURS_END_HHMM;
}

public bool SetTabPreferenceValue(int client, const char[] preference, const char[] value)
{
    if (g_hTabPreferences == null || g_hTabPendingPreferenceWrites == null
        || client < 1 || client > MaxClients)
    {
        return false;
    }

    char steam2[32];
    if (!GetTabSteam2Id(client, steam2, sizeof(steam2)))
    {
        return false;
    }

    char mapKey[TAB_PREFERENCE_KEY_MAX];
    if (!BuildTabPreferenceMapKey(client, preference, mapKey, sizeof(mapKey)))
    {
        return false;
    }

    if (!g_hTabPreferences.SetString(mapKey, value, true))
    {
        return false;
    }

    char pendingKey[TAB_PREFERENCE_KEY_MAX];
    FormatEx(pendingKey, sizeof(pendingKey), "%s|%s", steam2, preference);
    if (!g_hTabPendingPreferenceWrites.SetString(pendingKey, value, true))
    {
        return false;
    }

    if (g_bTabPreferenceSchemaReady && g_bTabPreferenceDatabaseLoaded[client])
    {
        ScheduleTabPreferenceFlush(TAB_PREFERENCE_FLUSH_DELAY);
    }
    else
    {
        StartTabPreferenceDatabaseLoad(client);
    }
    return true;
}

// Local menu values are synchronized only from the raw Steam2 StringMap.
// They are visual previews and are never exposed through the public native.
public void ResetLocalTabPreferences(int client)
{
    g_iTabLocalRagdollCommonForcePercent[client] = 0;
    g_iTabLocalRagdollSpecialForcePercent[client] = 0;
    strcopy(g_sTabLocalRagdollCommonGibMode[client],
        sizeof(g_sTabLocalRagdollCommonGibMode[]), RAGDOLL_GIB_MODE_OFF);
    g_bTabLocalExtraLight[client] = false;
    strcopy(g_sTabLocalLaserMode[client], sizeof(g_sTabLocalLaserMode[]), LASER_MODE_OFF);
    g_bTabLocalSniperPenetration[client] = false;
    g_bTabLocalAmmoPickup[client] = false;
    g_iTabLocalAutoReloadDelay[client] = 0;
    g_bTabLocalBreakWalls[client] = false;
    g_bTabLocalIncapAutoRevive[client] = false;
    g_bTabLocalIncapCrawl[client] = false;
    g_bTabLocalIncapAction[client] = false;
    g_bTabLocalIncapBotRescue[client] = false;
    g_bTabLocalIncapBot[client] = false;
    g_iTabLocalReloadSpeedPercent[client] = 0;
    g_iTabLocalHealSpeedPercent[client] = 0;
    g_bTabLocalBotsFasterReaction[client] = false;
    g_bTabLocalBotsSecureRevive[client] = false;
    g_bTabLocalBotsSecureIncap[client] = false;
    g_bTabLocalBotsSecureStagger[client] = false;
    g_bTabLocalNotifyChatSound[client] = false;
    g_bTabLocalNotifyFriendlyFire[client] = false;
    g_bTabLocalNotifyItemUse[client] = false;
    g_bTabLocalNotifyTeamSupport[client] = false;
    strcopy(g_sTabLocalNotifyZombieKillMode[client],
        sizeof(g_sTabLocalNotifyZombieKillMode[]), NOTIFY_ZOMBIE_KILL_MODE_OFF);
    g_bTabLocalNotifyMapEvents[client] = false;
    g_bTabLocalNotifyPlayerJoin[client] = false;
    g_bTabLocalFriendlyFireReflectNonMember[client] = false;
    strcopy(g_sTabLocalFriendlyFireIncapFire[client],
        sizeof(g_sTabLocalFriendlyFireIncapFire[]), FF_MODE_OFF);
    strcopy(g_sTabLocalFriendlyFireBulletMode[client],
        sizeof(g_sTabLocalFriendlyFireBulletMode[]), FF_MODE_OFF);
    strcopy(g_sTabLocalFriendlyFireMeleeMode[client],
        sizeof(g_sTabLocalFriendlyFireMeleeMode[]), FF_MODE_OFF);
    strcopy(g_sTabLocalFriendlyFireExplosiveMode[client],
        sizeof(g_sTabLocalFriendlyFireExplosiveMode[]), FF_MODE_OFF);
    strcopy(g_sTabLocalFriendlyFireFireMode[client],
        sizeof(g_sTabLocalFriendlyFireFireMode[]), FF_MODE_OFF);
    g_bTabLocalVocalizeEnabled[client] = false;
    g_bTabLocalVocalizeChat[client] = false;
    g_bTabLocalGlowAndMark[client] = false;
    g_bTabLocalHpHint[client] = false;
    g_iTabLocalGlowTimeMinutes[client] = GLOW_TIME_DEFAULT_MINUTES;
    strcopy(g_sTabLocalGlowColor[client], sizeof(g_sTabLocalGlowColor[]), GLOW_COLOR_DEFAULT);
    g_bTabLocalVocalizeParrot[client] = false;
    g_bTabLocalVocalizeCommands[client] = false;
    g_bTabLocalMarkCommands[client] = false;
    g_bTabLocalAutoMark[client] = false;
    g_bTabLocalScanItems[client] = false;
    g_bTabLocalSprayEnabled[client] = false;
    g_bTabLocalSpraySpam[client] = true;
    g_bTabLocalSprayKeep[client] = false;
    g_bTabLocalSprayMark[client] = false;
    g_bTabLocalShortcutPlayers[client] = true;
    g_bTabLocalShortcutDrop[client] = true;
    g_bTabLocalShortcutShare[client] = true;
    g_bTabLocalShortcutCycle[client] = true;
    g_bTabLocalShortcutDeposit[client] = true;
    g_bTabLocalVoteAfkBypass[client] = false;
    g_bTabLocalVoteRankBypass[client] = false;
    g_bTabLocalVoteKickProtection[client] = false;
    g_bTabLocalVoteDifficultyProtection[client] = false;
    g_bTabLocalVoteRestartProtection[client] = false;
    g_bTabLocalVoteCampaignProtection[client] = false;
    g_bTabLocalVoteLobbyProtection[client] = false;
    g_bTabLocalVoteChapterProtection[client] = false;
    g_bTabLocalVoteAllTalkProtection[client] = false;
    g_bTabLocalVoteMapProtection[client] = false;
    g_bTabLocalVoteHardModeProtection[client] = false;
    g_bTabLocalAfterHoursNoInvisibleWalls[client] = false;
    g_bTabLocalAfterHoursUnlimitedJump[client] = false;
    g_bTabLocalAfterHoursLedgeProtection[client] = false;
    g_bTabLocalAfterHoursNoFallDamage[client] = false;
    g_bTabLocalAfterHoursSuperBhop[client] = false;
    g_bTabLocalAfterHoursRespawn[client] = false;
}

// Nonmembers can browse the menus, but every feature is displayed OFF.
// This changes only per-client menu preview values, never saved preferences.
void ResetTabMenuLocalValuesForNonMember(int client)
{
    ResetLocalTabPreferences(client);
    g_iTabLocalGlowTimeMinutes[client] = 0;
    g_bTabLocalSpraySpam[client] = false;
    g_bTabLocalShortcutPlayers[client] = false;
    g_bTabLocalShortcutDrop[client] = false;
    g_bTabLocalShortcutShare[client] = false;
    g_bTabLocalShortcutCycle[client] = false;
    g_bTabLocalShortcutDeposit[client] = false;
}

public bool ReadRawBooleanTabPreference(int client, const char[] preference)
{
    char value[16];
    if (!GetTabPreferenceValue(client, preference, value, sizeof(value)))
    {
        return false;
    }

    return StrEqual(value, "1", false)
        || StrEqual(value, "true", false)
        || StrEqual(value, "on", false);
}

public bool ReadRawBooleanTabPreferenceDefault(
    int client,
    const char[] preference,
    bool defaultValue
)
{
    char value[16];
    if (!GetTabPreferenceValue(client, preference, value, sizeof(value)))
    {
        return defaultValue;
    }

    if (StrEqual(value, "1", false)
        || StrEqual(value, "true", false)
        || StrEqual(value, "on", false))
    {
        return true;
    }

    if (StrEqual(value, "0", false)
        || StrEqual(value, "false", false)
        || StrEqual(value, "off", false))
    {
        return false;
    }

    return defaultValue;
}

void ReadZombieKillNotificationMode(int client)
{
    char mode[16];
    if (GetTabPreferenceValue(client, NOTIFY_ZOMBIE_KILL_PREFERENCE_KEY, mode, sizeof(mode))
        && IsValidZombieKillNotificationMode(mode))
    {
        strcopy(g_sTabLocalNotifyZombieKillMode[client],
            sizeof(g_sTabLocalNotifyZombieKillMode[]), mode);
    }
    else
    {
        strcopy(g_sTabLocalNotifyZombieKillMode[client],
            sizeof(g_sTabLocalNotifyZombieKillMode[]), NOTIFY_ZOMBIE_KILL_MODE_ALWAYS);
    }
}

void ApplyTabMenuDisabled(int client, bool disabled)
{
    if (g_bTabMenuDisabled[client] == disabled)
    {
        return;
    }

    g_bTabMenuDisabled[client] = disabled;
    // Discard pending taps and input suppression, but retain roster cooldown.
    float nextRosterAt = g_fNextRosterAt[client];
    ResetTabClient(client, false);
    g_fNextRosterAt[client] = nextRosterAt;
}

public bool IsTabShortcutEnabled(int client, const char[] preference)
{
    return IsHumanClient(client)
        && RBSPData_IsMember(client)
        && !g_bTabMenuDisabled[client]
        && ReadRawBooleanTabPreferenceDefault(client, preference, true);
}

// New preferences are DB-only; missing or invalid values mean OFF.
int ReadHealSpeedPercent(int client)
{
    char value[32];
    float bonus;
    if (!GetTabPreferenceValue(client, HEAL_SPEED_PREFERENCE_KEY, value, sizeof(value))
        || value[0] == '\0' || StringToFloatEx(value, bonus) != strlen(value)
        || !(bonus >= 0.0 && bonus <= 4.0))
    {
        return 0;
    }
    int percent = RoundToNearest(bonus * 100.0);
    if (percent % HEAL_SPEED_STEP_PERCENT != 0
        || FloatAbs(bonus - float(percent) / 100.0) > 0.001)
    {
        return 0;
    }
    return percent;
}

public void SyncWeaponsMenuLocalValues(int client)
{
    if (!RBSPData_IsMember(client))
    {
        ResetTabMenuLocalValuesForNonMember(client);
        return;
    }

    g_bTabLocalExtraLight[client] = ReadRawBooleanTabPreference(client, EXTRA_LIGHT_PREFERENCE_KEY);

    char laserMode[32];
    if (GetTabPreferenceValue(client, LASER_MODE_PREFERENCE_KEY, laserMode, sizeof(laserMode)))
    {
        if (StrEqual(laserMode, "switch", false)
            || StrEqual(laserMode, LASER_MODE_REALISM, false))
        {
            strcopy(g_sTabLocalLaserMode[client], sizeof(g_sTabLocalLaserMode[]), LASER_MODE_REALISM);
        }
        else if (StrEqual(laserMode, LASER_MODE_ALWAYS, false))
        {
            strcopy(g_sTabLocalLaserMode[client], sizeof(g_sTabLocalLaserMode[]), LASER_MODE_ALWAYS);
        }
        else
        {
            strcopy(g_sTabLocalLaserMode[client], sizeof(g_sTabLocalLaserMode[]), LASER_MODE_OFF);
        }
    }
    else
    {
        strcopy(g_sTabLocalLaserMode[client], sizeof(g_sTabLocalLaserMode[]), LASER_MODE_OFF);
    }

    g_iTabLocalHealSpeedPercent[client] = ReadHealSpeedPercent(client);
    g_bTabLocalSniperPenetration[client] = ReadRawBooleanTabPreference(client, SNIPER_PENETRATION_PREFERENCE_KEY);
    g_bTabLocalAmmoPickup[client] = ReadRawBooleanTabPreference(client, AMMO_PICKUP_PREFERENCE_KEY);
    g_bTabLocalBreakWalls[client] = ReadRawBooleanTabPreference(client, BREAK_WALLS_PREFERENCE_KEY);

    char autoReloadDelayValue[16];
    g_iTabLocalAutoReloadDelay[client] = 0;
    if (GetTabPreferenceValue(client, AUTO_RELOAD_DELAY_PREFERENCE_KEY, autoReloadDelayValue, sizeof(autoReloadDelayValue)))
    {
        int autoReloadDelay = ParseAutoReloadDelay(autoReloadDelayValue);
        if (autoReloadDelay >= 0)
        {
            g_iTabLocalAutoReloadDelay[client] = autoReloadDelay;
        }
    }

    char reloadSpeedValue[16];
    g_iTabLocalReloadSpeedPercent[client] = 0;
    if (GetTabPreferenceValue(client, RELOAD_SPEED_PREFERENCE_KEY, reloadSpeedValue, sizeof(reloadSpeedValue)))
    {
        int reloadSpeedPercent = ParseReloadSpeedPercent(reloadSpeedValue);
        if (reloadSpeedPercent >= 0)
        {
            g_iTabLocalReloadSpeedPercent[client] = reloadSpeedPercent;
        }
    }
}


public void SyncIncapMenuLocalValues(int client)
{
    if (!RBSPData_IsMember(client))
    {
        ResetTabMenuLocalValuesForNonMember(client);
        return;
    }

    g_bTabLocalIncapAutoRevive[client] =
        ReadRawBooleanTabPreference(client, INCAP_AUTO_REVIVE_PREFERENCE_KEY);
    g_bTabLocalIncapCrawl[client] =
        ReadRawBooleanTabPreference(client, INCAP_CRAWL_PREFERENCE_KEY);
    g_bTabLocalIncapAction[client] =
        ReadRawBooleanTabPreference(client, INCAP_ACTION_PREFERENCE_KEY);
    g_bTabLocalBotsSecureIncap[client] =
        ReadRawBooleanTabPreference(client, BOTS_SECURE_INCAP_PREFERENCE_KEY);
    g_bTabLocalIncapBot[client] =
        ReadRawBooleanTabPreference(client, INCAP_BOT_PREFERENCE_KEY);
    g_bTabLocalBotsFasterReaction[client] =
        ReadRawBooleanTabPreference(client, BOTS_FASTER_REACTION_PREFERENCE_KEY);
    g_bTabLocalBotsSecureRevive[client] =
        ReadRawBooleanTabPreference(client, BOTS_SECURE_REVIVE_PREFERENCE_KEY);
    g_bTabLocalBotsSecureStagger[client] =
        ReadRawBooleanTabPreference(client, BOTS_SECURE_STAGGER_PREFERENCE_KEY);
    g_bTabLocalIncapBotRescue[client] =
        ReadRawBooleanTabPreference(client, INCAP_BOT_RESCUE_PREFERENCE_KEY);
}

public void SyncNotificationsMenuLocalValues(int client)
{
    if (!RBSPData_IsMember(client))
    {
        ResetTabMenuLocalValuesForNonMember(client);
        return;
    }

    // Defaults: toggles ON; Zombie Kill uses Always.
    g_bTabLocalNotifyChatSound[client] = ReadRawBooleanTabPreferenceDefault(
        client, NOTIFY_CHAT_SOUND_PREFERENCE_KEY, true);
    g_bTabLocalNotifyFriendlyFire[client] = ReadRawBooleanTabPreferenceDefault(
        client, NOTIFY_FRIENDLY_FIRE_PREFERENCE_KEY, true);
    g_bTabLocalNotifyItemUse[client] = ReadRawBooleanTabPreferenceDefault(
        client, NOTIFY_ITEM_USE_PREFERENCE_KEY, true);
    g_bTabLocalNotifyTeamSupport[client] = ReadRawBooleanTabPreferenceDefault(
        client, NOTIFY_TEAM_SUPPORT_PREFERENCE_KEY, true);
    ReadZombieKillNotificationMode(client);
    g_bTabLocalNotifyMapEvents[client] = ReadRawBooleanTabPreferenceDefault(
        client, NOTIFY_MAP_EVENTS_PREFERENCE_KEY, true);
    g_bTabLocalNotifyPlayerJoin[client] = ReadRawBooleanTabPreferenceDefault(
        client, NOTIFY_PLAYER_JOIN_PREFERENCE_KEY, true);
}

public void SyncVocalizeMenuLocalValues(int client)
{
    if (!RBSPData_IsMember(client))
    {
        ResetTabMenuLocalValuesForNonMember(client);
        return;
    }

    g_bTabLocalVocalizeEnabled[client] = ReadRawBooleanTabPreference(client, VOCALIZE_ENABLED_PREFERENCE_KEY);
    g_bTabLocalVocalizeChat[client] = ReadRawBooleanTabPreference(client, VOCALIZE_CHAT_PREFERENCE_KEY);
    g_bTabLocalGlowAndMark[client] = ReadRawBooleanTabPreference(client, GLOW_AND_MARK_PREFERENCE_KEY);
    g_bTabLocalHpHint[client] = ReadRawBooleanTabPreference(client, HP_HINT_PREFERENCE_KEY);

    char glowTimeValue[16];
    g_iTabLocalGlowTimeMinutes[client] = GLOW_TIME_DEFAULT_MINUTES;
    if (GetTabPreferenceValue(client, GLOW_TIME_PREFERENCE_KEY, glowTimeValue, sizeof(glowTimeValue)))
    {
        int glowMinutes = ParseGlowTimeMinutes(glowTimeValue);
        if (glowMinutes >= 0)
        {
            g_iTabLocalGlowTimeMinutes[client] = glowMinutes;
        }
    }

    g_bTabLocalVocalizeParrot[client] = ReadRawBooleanTabPreference(client, VOCALIZE_PARROT_PREFERENCE_KEY);
    g_bTabLocalVocalizeCommands[client] = ReadRawBooleanTabPreference(client, VOCALIZE_COMMANDS_PREFERENCE_KEY);
    g_bTabLocalMarkCommands[client] = ReadRawBooleanTabPreference(client, MARK_COMMANDS_PREFERENCE_KEY);
    g_bTabLocalAutoMark[client] = ReadRawBooleanTabPreference(client, AUTOMARK_PREFERENCE_KEY);
    g_bTabLocalScanItems[client] = ReadRawBooleanTabPreference(client, SCAN_ITEMS_PREFERENCE_KEY);

    char color[16];
    if (GetTabPreferenceValue(client, GLOW_COLOR_PREFERENCE_KEY, color, sizeof(color))
        && IsValidGlowColor(color))
    {
        strcopy(g_sTabLocalGlowColor[client], sizeof(g_sTabLocalGlowColor[]), color);
    }
    else
    {
        strcopy(g_sTabLocalGlowColor[client], sizeof(g_sTabLocalGlowColor[]), GLOW_COLOR_DEFAULT);
    }
}

public void SyncFriendlyFireMenuLocalValues(int client)
{
    if (!RBSPData_IsMember(client))
    {
        ResetTabMenuLocalValuesForNonMember(client);
        return;
    }

    g_bTabLocalFriendlyFireReflectNonMember[client] =
        ReadRawBooleanTabPreference(client, FF_REFLECT_NON_MEMBER_PREFERENCE_KEY);
    char incapFireMode[16];
    if (GetTabPreferenceValue(client, FF_INCAP_FIRE_PREFERENCE_KEY,
        incapFireMode, sizeof(incapFireMode))
        && (StrEqual(incapFireMode, FF_MODE_NULLIFY, false)
            || StrEqual(incapFireMode, "1", false)
            || StrEqual(incapFireMode, "true", false)
            || StrEqual(incapFireMode, "on", false)))
    {
        strcopy(g_sTabLocalFriendlyFireIncapFire[client],
            sizeof(g_sTabLocalFriendlyFireIncapFire[]), FF_MODE_NULLIFY);
    }
    else
    {
        strcopy(g_sTabLocalFriendlyFireIncapFire[client],
            sizeof(g_sTabLocalFriendlyFireIncapFire[]), FF_MODE_OFF);
    }

    char mode[16];
    if (GetTabPreferenceValue(client, FF_BULLET_MODE_PREFERENCE_KEY, mode, sizeof(mode))
        && IsValidFriendlyFireMode(mode, false))
    {
        strcopy(g_sTabLocalFriendlyFireBulletMode[client],
            sizeof(g_sTabLocalFriendlyFireBulletMode[]), mode);
    }
    else
    {
        strcopy(g_sTabLocalFriendlyFireBulletMode[client],
            sizeof(g_sTabLocalFriendlyFireBulletMode[]), FF_MODE_OFF);
    }

    if (GetTabPreferenceValue(client, FF_MELEE_MODE_PREFERENCE_KEY, mode, sizeof(mode))
        && IsValidFriendlyFireMode(mode, false))
    {
        strcopy(g_sTabLocalFriendlyFireMeleeMode[client],
            sizeof(g_sTabLocalFriendlyFireMeleeMode[]), mode);
    }
    else
    {
        strcopy(g_sTabLocalFriendlyFireMeleeMode[client],
            sizeof(g_sTabLocalFriendlyFireMeleeMode[]), FF_MODE_OFF);
    }

    if (GetTabPreferenceValue(client, FF_EXPLOSIVE_MODE_PREFERENCE_KEY, mode, sizeof(mode))
        && IsValidFriendlyFireMode(mode, false))
    {
        strcopy(g_sTabLocalFriendlyFireExplosiveMode[client],
            sizeof(g_sTabLocalFriendlyFireExplosiveMode[]), mode);
    }
    else
    {
        strcopy(g_sTabLocalFriendlyFireExplosiveMode[client],
            sizeof(g_sTabLocalFriendlyFireExplosiveMode[]), FF_MODE_OFF);
    }

    if (GetTabPreferenceValue(client, FF_FIRE_MODE_PREFERENCE_KEY, mode, sizeof(mode))
        && IsValidFriendlyFireMode(mode, true))
    {
        strcopy(g_sTabLocalFriendlyFireFireMode[client],
            sizeof(g_sTabLocalFriendlyFireFireMode[]), mode);
    }
    else
    {
        strcopy(g_sTabLocalFriendlyFireFireMode[client],
            sizeof(g_sTabLocalFriendlyFireFireMode[]), FF_MODE_OFF);
    }
}

public void SyncSpraysMenuLocalValues(int client)
{
    if (!RBSPData_IsMember(client))
    {
        ResetTabMenuLocalValuesForNonMember(client);
        return;
    }

    g_bTabLocalSprayEnabled[client] = ReadRawBooleanTabPreference(client, SPRAY_ENABLED_PREFERENCE_KEY);
    g_bTabLocalSpraySpam[client] = ReadRawBooleanTabPreferenceDefault(
        client, SPRAY_SPAM_PREFERENCE_KEY, true);
    g_bTabLocalSprayKeep[client] = ReadRawBooleanTabPreference(client, SPRAY_KEEP_PREFERENCE_KEY);
    g_bTabLocalSprayMark[client] = ReadRawBooleanTabPreference(client, SPRAY_MARK_PREFERENCE_KEY);
}

int ReadRagdollForcePercent(int client, const char[] preference)
{
    char value[32];
    float multiplier;
    if (!GetTabPreferenceValue(client, preference, value, sizeof(value))
        || StringToFloatEx(value, multiplier) != strlen(value)
        || !(multiplier >= 0.1 && multiplier <= 5.0))
    {
        return 0;
    }

    int percent = RoundToNearest(multiplier * 100.0);
    if (percent % RAGDOLL_FORCE_STEP_PERCENT != 0
        || FloatAbs(multiplier - float(percent) / 100.0) > 0.001)
    {
        return 0;
    }
    return percent;
}

public void SyncRagdollMenuLocalValues(int client)
{
    if (!RBSPData_IsMember(client))
    {
        ResetTabMenuLocalValuesForNonMember(client);
        return;
    }

    g_iTabLocalRagdollCommonForcePercent[client] = ReadRagdollForcePercent(
        client, RAGDOLL_COMMON_FORCE_PREFERENCE_KEY);
    g_iTabLocalRagdollSpecialForcePercent[client] = ReadRagdollForcePercent(
        client, RAGDOLL_SPECIAL_FORCE_PREFERENCE_KEY);

    char mode[16];
    if (GetTabPreferenceValue(client, RAGDOLL_COMMON_GIB_PREFERENCE_KEY, mode, sizeof(mode))
        && (StrEqual(mode, RAGDOLL_GIB_MODE_ALWAYS) || StrEqual(mode, RAGDOLL_GIB_MODE_FULL)))
    {
        strcopy(g_sTabLocalRagdollCommonGibMode[client],
            sizeof(g_sTabLocalRagdollCommonGibMode[]), mode);
    }
    else
    {
        strcopy(g_sTabLocalRagdollCommonGibMode[client],
            sizeof(g_sTabLocalRagdollCommonGibMode[]), RAGDOLL_GIB_MODE_OFF);
    }
}

public void SyncAfterHoursMenuLocalValues(int client)
{
    if (!RBSPData_IsMember(client))
    {
        ResetTabMenuLocalValuesForNonMember(client);
        return;
    }

    g_bTabLocalAfterHoursNoInvisibleWalls[client] = ReadRawBooleanTabPreference(
        client, AFTERHOURS_NO_INVISIBLE_WALLS_PREFERENCE_KEY);
    g_bTabLocalAfterHoursUnlimitedJump[client] = ReadRawBooleanTabPreference(
        client, AFTERHOURS_UNLIMITED_JUMP_PREFERENCE_KEY);
    g_bTabLocalAfterHoursLedgeProtection[client] = ReadRawBooleanTabPreference(
        client, AFTERHOURS_LEDGE_PROTECTION_PREFERENCE_KEY);
    g_bTabLocalAfterHoursNoFallDamage[client] = ReadRawBooleanTabPreference(
        client, AFTERHOURS_NO_FALL_DAMAGE_PREFERENCE_KEY);
    g_bTabLocalAfterHoursSuperBhop[client] = ReadRawBooleanTabPreference(
        client, AFTERHOURS_SUPER_BHOP_PREFERENCE_KEY);
    g_bTabLocalAfterHoursRespawn[client] = ReadRawBooleanTabPreference(
        client, AFTERHOURS_RESPAWN_PREFERENCE_KEY);
}

public void SyncTabShortcutsMenuLocalValues(int client)
{
    if (!RBSPData_IsMember(client))
    {
        ResetTabMenuLocalValuesForNonMember(client);
        return;
    }

    g_bTabLocalShortcutPlayers[client] = ReadRawBooleanTabPreferenceDefault(
        client, TAB_SHORTCUT_PLAYERS_PREFERENCE_KEY, true);
    g_bTabLocalShortcutDrop[client] = ReadRawBooleanTabPreferenceDefault(
        client, TAB_SHORTCUT_DROP_PREFERENCE_KEY, true);
    g_bTabLocalShortcutShare[client] = ReadRawBooleanTabPreferenceDefault(
        client, TAB_SHORTCUT_SHARE_PREFERENCE_KEY, true);
    g_bTabLocalShortcutCycle[client] = ReadRawBooleanTabPreferenceDefault(
        client, TAB_SHORTCUT_CYCLE_PREFERENCE_KEY, true);
    g_bTabLocalShortcutDeposit[client] = ReadRawBooleanTabPreferenceDefault(
        client, TAB_SHORTCUT_DEPOSIT_PREFERENCE_KEY, true);
}

public void SyncVotesMenuLocalValues(int client)
{
    if (!RBSPData_IsMember(client))
    {
        ResetTabMenuLocalValuesForNonMember(client);
        return;
    }

    g_bTabLocalVoteAfkBypass[client] = ReadRawBooleanTabPreference(
        client, VOTE_AFK_BYPASS_PREFERENCE_KEY);
    g_bTabLocalVoteRankBypass[client] = ReadRawBooleanTabPreference(
        client, VOTE_RANK_BYPASS_PREFERENCE_KEY);
    g_bTabLocalVoteKickProtection[client] = ReadRawBooleanTabPreference(
        client, VOTE_KICK_PROTECTION_PREFERENCE_KEY);
    g_bTabLocalVoteDifficultyProtection[client] = ReadRawBooleanTabPreference(
        client, VOTE_DIFFICULTY_PROTECTION_PREFERENCE_KEY);
    g_bTabLocalVoteRestartProtection[client] = ReadRawBooleanTabPreference(
        client, VOTE_RESTART_PROTECTION_PREFERENCE_KEY);
    g_bTabLocalVoteCampaignProtection[client] = ReadRawBooleanTabPreference(
        client, VOTE_CAMPAIGN_PROTECTION_PREFERENCE_KEY);
    g_bTabLocalVoteLobbyProtection[client] = ReadRawBooleanTabPreference(
        client, VOTE_LOBBY_PROTECTION_PREFERENCE_KEY);
    g_bTabLocalVoteChapterProtection[client] = ReadRawBooleanTabPreference(
        client, VOTE_CHAPTER_PROTECTION_PREFERENCE_KEY);
    g_bTabLocalVoteAllTalkProtection[client] = ReadRawBooleanTabPreference(
        client, VOTE_ALLTALK_PROTECTION_PREFERENCE_KEY);
    g_bTabLocalVoteMapProtection[client] = ReadRawBooleanTabPreference(
        client, VOTE_MAP_PROTECTION_PREFERENCE_KEY);
    g_bTabLocalVoteHardModeProtection[client] = ReadRawBooleanTabPreference(
        client, VOTE_HARDMODE_PROTECTION_PREFERENCE_KEY);
}

public void SyncAllTabMenuLocalValues(int client)
{
    if (!RBSPData_IsMember(client))
    {
        ResetTabMenuLocalValuesForNonMember(client);
        return;
    }

    SyncWeaponsMenuLocalValues(client);
    SyncIncapMenuLocalValues(client);
    SyncNotificationsMenuLocalValues(client);
    SyncVocalizeMenuLocalValues(client);
    SyncFriendlyFireMenuLocalValues(client);
    SyncVotesMenuLocalValues(client);
    SyncSpraysMenuLocalValues(client);
    SyncTabShortcutsMenuLocalValues(client);
    SyncRagdollMenuLocalValues(client);
    SyncAfterHoursMenuLocalValues(client);
}

void PlayTabNonMemberDeniedSound(int client)
{
    if (!IsHumanClient(client) || RBSPData_IsMember(client))
    {
        return;
    }

    // Match the direct, client-only EmitSoundToClient pattern used by RBS Weapons.
    EmitSoundToClient(
        client,
        TAB_NONMEMBER_DENIED_SOUND,
        SOUND_FROM_PLAYER,
        SNDCHAN_ITEM,
        SNDLEVEL_NORMAL
    );
}

public void NotifyTabPreferenceToggleDenied(int client)
{
    if (!IsHumanClient(client) || RBSPData_IsMember(client))
    {
        return;
    }

    // The private hint is intentionally not throttled.
    PrintHintText(client, "%T", "TAB_MemberRequired", client);

    // Only the chat onboarding sequence has a per-player cooldown.
    float now = GetEngineTime();
    if (now < g_fNextTabMemberChatAt[client])
    {
        return;
    }

    g_fNextTabMemberChatAt[client] = now + TAB_MEMBER_CHAT_COOLDOWN;
    CPrintToChat(client, "%s %T", CHAT_PREFIX, "TAB_MemberRequiredChat", client);
    CPrintToChat(client, "%s %T", CHAT_PREFIX, "TAB_JoinGroupInstructions", client);
    CPrintToChat(client, "%s %T", CHAT_PREFIX, "TAB_GroupCheckInstructions", client);
}

// Effective OFF values are explicit, not missing: some consumers default to
// ON when a key is absent. Keep the raw DB values available to menu editors.
static const char g_sTabDisabledZeroKeys[][] =
{
    EXTRA_LIGHT_PREFERENCE_KEY,
    SNIPER_PENETRATION_PREFERENCE_KEY,
    AMMO_PICKUP_PREFERENCE_KEY,
    AUTO_RELOAD_DELAY_PREFERENCE_KEY,
    BREAK_WALLS_PREFERENCE_KEY,
    INCAP_AUTO_REVIVE_PREFERENCE_KEY,
    INCAP_CRAWL_PREFERENCE_KEY,
    INCAP_ACTION_PREFERENCE_KEY,
    INCAP_BOT_RESCUE_PREFERENCE_KEY,
    INCAP_BOT_PREFERENCE_KEY,
    BOTS_FASTER_REACTION_PREFERENCE_KEY,
    BOTS_SECURE_REVIVE_PREFERENCE_KEY,
    BOTS_SECURE_INCAP_PREFERENCE_KEY,
    BOTS_SECURE_STAGGER_PREFERENCE_KEY,
    NOTIFY_CHAT_SOUND_PREFERENCE_KEY,
    NOTIFY_FRIENDLY_FIRE_PREFERENCE_KEY,
    NOTIFY_ITEM_USE_PREFERENCE_KEY,
    NOTIFY_TEAM_SUPPORT_PREFERENCE_KEY,
    NOTIFY_MAP_EVENTS_PREFERENCE_KEY,
    NOTIFY_PLAYER_JOIN_PREFERENCE_KEY,
    FF_REFLECT_NON_MEMBER_PREFERENCE_KEY,
    VOCALIZE_ENABLED_PREFERENCE_KEY,
    VOCALIZE_CHAT_PREFERENCE_KEY,
    GLOW_AND_MARK_PREFERENCE_KEY,
    LEGACY_GLOW_MARK_PREFERENCE_KEY,
    HP_HINT_PREFERENCE_KEY,
    LEGACY_TEAM_GLOW_PREFERENCE_KEY,
    GLOW_TIME_PREFERENCE_KEY,
    VOCALIZE_PARROT_PREFERENCE_KEY,
    VOCALIZE_COMMANDS_PREFERENCE_KEY,
    MARK_COMMANDS_PREFERENCE_KEY,
    AUTOMARK_PREFERENCE_KEY,
    SCAN_ITEMS_PREFERENCE_KEY,
    SPRAY_ENABLED_PREFERENCE_KEY,
    SPRAY_SPAM_PREFERENCE_KEY,
    SPRAY_KEEP_PREFERENCE_KEY,
    SPRAY_MARK_PREFERENCE_KEY,
    TAB_SHORTCUT_PLAYERS_PREFERENCE_KEY,
    TAB_SHORTCUT_DROP_PREFERENCE_KEY,
    TAB_SHORTCUT_SHARE_PREFERENCE_KEY,
    TAB_SHORTCUT_CYCLE_PREFERENCE_KEY,
    TAB_SHORTCUT_DEPOSIT_PREFERENCE_KEY,
    VOTE_AFK_BYPASS_PREFERENCE_KEY,
    VOTE_RANK_BYPASS_PREFERENCE_KEY,
    VOTE_KICK_PROTECTION_PREFERENCE_KEY,
    VOTE_DIFFICULTY_PROTECTION_PREFERENCE_KEY,
    VOTE_RESTART_PROTECTION_PREFERENCE_KEY,
    VOTE_CAMPAIGN_PROTECTION_PREFERENCE_KEY,
    VOTE_LOBBY_PROTECTION_PREFERENCE_KEY,
    VOTE_CHAPTER_PROTECTION_PREFERENCE_KEY,
    VOTE_ALLTALK_PROTECTION_PREFERENCE_KEY,
    VOTE_MAP_PROTECTION_PREFERENCE_KEY,
    VOTE_HARDMODE_PROTECTION_PREFERENCE_KEY,
    AFTERHOURS_NO_INVISIBLE_WALLS_PREFERENCE_KEY,
    AFTERHOURS_UNLIMITED_JUMP_PREFERENCE_KEY,
    AFTERHOURS_LEDGE_PROTECTION_PREFERENCE_KEY,
    AFTERHOURS_NO_FALL_DAMAGE_PREFERENCE_KEY,
    AFTERHOURS_SUPER_BHOP_PREFERENCE_KEY,
    AFTERHOURS_RESPAWN_PREFERENCE_KEY,
};

bool GetDisabledTabPreferenceValue(const char[] preference, char[] value, int maxlen)
{
    if (StrEqual(preference, LASER_MODE_PREFERENCE_KEY)
        || StrEqual(preference, NOTIFY_ZOMBIE_KILL_PREFERENCE_KEY)
        || StrEqual(preference, FF_INCAP_FIRE_PREFERENCE_KEY)
        || StrEqual(preference, FF_BULLET_MODE_PREFERENCE_KEY)
        || StrEqual(preference, FF_MELEE_MODE_PREFERENCE_KEY)
        || StrEqual(preference, FF_EXPLOSIVE_MODE_PREFERENCE_KEY)
        || StrEqual(preference, FF_FIRE_MODE_PREFERENCE_KEY)
        || StrEqual(preference, RAGDOLL_COMMON_GIB_PREFERENCE_KEY))
    {
        strcopy(value, maxlen, "off");
        return true;
    }

    if (StrEqual(preference, RELOAD_SPEED_PREFERENCE_KEY)
        || StrEqual(preference, HEAL_SPEED_PREFERENCE_KEY)
        || StrEqual(preference, RAGDOLL_COMMON_FORCE_PREFERENCE_KEY)
        || StrEqual(preference, RAGDOLL_SPECIAL_FORCE_PREFERENCE_KEY))
    {
        strcopy(value, maxlen, "0.00");
        return true;
    }

    // Glow color has no OFF mode; use the normal default while glow is OFF.
    if (StrEqual(preference, GLOW_COLOR_PREFERENCE_KEY))
    {
        strcopy(value, maxlen, GLOW_COLOR_DEFAULT);
        return true;
    }

    for (int i = 0; i < sizeof(g_sTabDisabledZeroKeys); i++)
    {
        if (StrEqual(preference, g_sTabDisabledZeroKeys[i]))
        {
            strcopy(value, maxlen, "0");
            return true;
        }
    }

    value[0] = '\0';
    return false;
}

public any Native_RBS_TAB_GetPreference(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    char preference[64];
    char value[TAB_PREFERENCE_VALUE_MAX];
    int maxlen = GetNativeCell(4);

    GetNativeString(2, preference, sizeof(preference));

    // Every external consumer must pass TAB's authoritative PData membership check.
    // Keep this silent: consumers may query automatically on spawn or weapon events.
    if (!IsHumanClient(client) || !RBSPData_IsMember(client))
    {
        SetNativeString(3, "", maxlen, true);
        return false;
    }

    // After Hours keys are only available from 03:00 through 05:59 server-local time.
    // TAB can still load, display and save these preferences outside the window.
    if (StrContains(preference, "afterhours_", false) == 0 && !IsAfterHoursActive())
    {
        SetNativeString(3, "", maxlen, true);
        return false;
    }

    if (g_bTabMenuDisabled[client] && !StrEqual(preference, TAB_DISABLE_MENU_PREFERENCE_KEY))
    {
        bool disabledValueFound = GetDisabledTabPreferenceValue(preference, value, sizeof(value));
        SetNativeString(3, value, maxlen, true);
        return disabledValueFound;
    }

    bool found = GetTabPreferenceValue(client, preference, value, sizeof(value));
    SetNativeString(3, value, maxlen, true);
    return found;
}

public any Native_RBS_TAB_ShowPanel(Handle plugin, int numParams)
{
    int client = GetNativeCell(1);
    if (IsHumanClient(client))
    {
        ShowTabPanel(client);
    }
    return 0;
}

public bool TryLoadExtraLightPreference(int client)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    if (g_bExtraLightPreferenceLoadResolved[client])
    {
        return true;
    }

    char existingValue[TAB_PREFERENCE_VALUE_MAX];
    if (GetTabPreferenceValue(client, EXTRA_LIGHT_PREFERENCE_KEY, existingValue, sizeof(existingValue)))
    {
        g_bExtraLightPreferenceLoadResolved[client] = true;
        return true;
    }

    if (!AreClientCookiesCached(client))
    {
        return false;
    }

    char cookieValue[16];
    g_hExtraLightCookie.Get(client, cookieValue, sizeof(cookieValue));

    if (cookieValue[0] != '\0'
        && !SetTabPreferenceValue(client, EXTRA_LIGHT_PREFERENCE_KEY, cookieValue))
    {
        // Keep the preference unresolved so the restoration timer can retry
        // once the client's Steam2 ID is available.
        return false;
    }

    // Empty/unset cookie means OFF; the consumer's default remains false.
    g_bExtraLightPreferenceLoadResolved[client] = true;
    return true;
}

public bool TryLoadLaserModePreference(int client)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    if (g_bLaserModePreferenceLoadResolved[client])
    {
        return true;
    }

    char existingValue[TAB_PREFERENCE_VALUE_MAX];
    if (GetTabPreferenceValue(client, LASER_MODE_PREFERENCE_KEY, existingValue, sizeof(existingValue)))
    {
        // Migrate the previous experimental value without changing its behavior.
        if (StrEqual(existingValue, "switch", false))
        {
            if (!SetTabPreferenceValue(client, LASER_MODE_PREFERENCE_KEY, LASER_MODE_REALISM))
            {
                return false;
            }
        }

        g_bLaserModePreferenceLoadResolved[client] = true;
        return true;
    }

    if (!AreClientCookiesCached(client))
    {
        return false;
    }

    char cookieValue[32];
    g_hLaserModeCookie.Get(client, cookieValue, sizeof(cookieValue));

    if (StrEqual(cookieValue, "switch", false))
    {
        strcopy(cookieValue, sizeof(cookieValue), LASER_MODE_REALISM);
    }

    if (StrEqual(cookieValue, LASER_MODE_OFF, false)
        || StrEqual(cookieValue, "0", false)
        || StrEqual(cookieValue, LASER_MODE_REALISM, false)
        || StrEqual(cookieValue, LASER_MODE_ALWAYS, false))
    {
        if (!SetTabPreferenceValue(client, LASER_MODE_PREFERENCE_KEY, cookieValue))
        {
            return false;
        }
    }

    // Empty/unset cookie means OFF; no laser feature is enabled by default.
    g_bLaserModePreferenceLoadResolved[client] = true;
    return true;
}

public bool IsValidGlowColor(const char[] color)
{
    return StrEqual(color, "blue", false)
        || StrEqual(color, "red", false)
        || StrEqual(color, "green", false)
        || StrEqual(color, "cyan", false)
        || StrEqual(color, "yellow", false)
        || StrEqual(color, "orange", false)
        || StrEqual(color, "purple", false)
        || StrEqual(color, "pink", false);
}

public bool TryLoadGlowColorPreference(int client)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    if (g_bGlowColorPreferenceLoadResolved[client])
    {
        return true;
    }

    char existingValue[32];
    if (GetTabPreferenceValue(client, GLOW_COLOR_PREFERENCE_KEY, existingValue, sizeof(existingValue)))
    {
        if (!IsValidGlowColor(existingValue))
        {
            if (!SetTabPreferenceValue(client, GLOW_COLOR_PREFERENCE_KEY, GLOW_COLOR_DEFAULT))
            {
                return false;
            }
        }

        g_bGlowColorPreferenceLoadResolved[client] = true;
        return true;
    }

    if (!AreClientCookiesCached(client) || g_hGlowColorCookie == null)
    {
        return false;
    }

    char cookieValue[32];
    g_hGlowColorCookie.Get(client, cookieValue, sizeof(cookieValue));
    if (!IsValidGlowColor(cookieValue))
    {
        strcopy(cookieValue, sizeof(cookieValue), GLOW_COLOR_DEFAULT);
    }

    if (!SetTabPreferenceValue(client, GLOW_COLOR_PREFERENCE_KEY, cookieValue))
    {
        return false;
    }

    g_bGlowColorPreferenceLoadResolved[client] = true;
    return true;
}

public void SetGlowColorPreference(int client, const char[] color)
{
    if (!IsHumanClient(client) || !RBSPData_IsMember(client)
        || g_hGlowColorCookie == null || !IsValidGlowColor(color))
    {
        return;
    }

    if (SetTabPreferenceValue(client, GLOW_COLOR_PREFERENCE_KEY, color))
    {
        g_bGlowColorPreferenceLoadResolved[client] = true;
        if (AreAllTabPreferencesLoaded(client))
        {
            StopTabPreferenceRestoreTimer(client);
        }
    }
    else
    {
        g_bGlowColorPreferenceLoadResolved[client] = false;
        StartTabPreferenceRestoreTimer(client);
    }
}

public int ParseReloadSpeedPercent(const char[] value)
{
    if (value[0] == '\0')
    {
        return -1;
    }

    float parsed = StringToFloat(value);
    if (parsed < 0.0 || parsed > 3.00)
    {
        return -1;
    }

    int percent = RoundToNearest(parsed * 100.0);
    if (percent == 0)
    {
        return (FloatAbs(parsed) <= 0.001) ? 0 : -1;
    }

    if (percent < RELOAD_SPEED_STEP_PERCENT
        || percent > RELOAD_SPEED_MAX_PERCENT
        || percent % RELOAD_SPEED_STEP_PERCENT != 0)
    {
        return -1;
    }

    float expected = float(percent) / 100.0;
    if (FloatAbs(parsed - expected) > 0.001)
    {
        return -1;
    }

    return percent;
}

public void FormatReloadSpeedPreferenceValue(int percent, char[] value, int maxlen)
{
    if (percent <= 0)
    {
        FormatEx(value, maxlen, "0.00");
        return;
    }

    FormatEx(value, maxlen, "%d.%02d", percent / 100, percent % 100);
}

public bool TryLoadReloadSpeedPreference(int client)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    if (g_bReloadSpeedPreferenceLoadResolved[client])
    {
        return true;
    }

    char existingValue[16];
    if (GetTabPreferenceValue(client, RELOAD_SPEED_PREFERENCE_KEY, existingValue, sizeof(existingValue)))
    {
        int percent = ParseReloadSpeedPercent(existingValue);
        if (percent < 0)
        {
            percent = 0;
        }

        char normalizedValue[16];
        FormatReloadSpeedPreferenceValue(percent, normalizedValue, sizeof(normalizedValue));

        if (!StrEqual(existingValue, normalizedValue, false))
        {
            if (!SetTabPreferenceValue(client, RELOAD_SPEED_PREFERENCE_KEY, normalizedValue))
            {
                return false;
            }

        }

        g_bReloadSpeedPreferenceLoadResolved[client] = true;
        return true;
    }

    if (!AreClientCookiesCached(client) || g_hReloadSpeedCookie == null)
    {
        return false;
    }

    char cookieValue[16];
    g_hReloadSpeedCookie.Get(client, cookieValue, sizeof(cookieValue));

    int percent = (cookieValue[0] == '\0') ? 0 : ParseReloadSpeedPercent(cookieValue);
    if (percent < 0)
    {
        percent = 0;
    }

    char normalizedValue[16];
    FormatReloadSpeedPreferenceValue(percent, normalizedValue, sizeof(normalizedValue));

    if (!SetTabPreferenceValue(client, RELOAD_SPEED_PREFERENCE_KEY, normalizedValue))
    {
        return false;
    }

    g_bReloadSpeedPreferenceLoadResolved[client] = true;
    return true;
}

public void SetReloadSpeedPreference(int client, int percent)
{
    if (!IsHumanClient(client)
        || !RBSPData_IsMember(client)
        || g_hReloadSpeedCookie == null)
    {
        return;
    }

    if (percent < 0
        || percent > RELOAD_SPEED_MAX_PERCENT
        || (percent != 0 && percent % RELOAD_SPEED_STEP_PERCENT != 0))
    {
        percent = 0;
    }

    char value[16];
    FormatReloadSpeedPreferenceValue(percent, value, sizeof(value));

    if (SetTabPreferenceValue(client, RELOAD_SPEED_PREFERENCE_KEY, value))
    {
        g_bReloadSpeedPreferenceLoadResolved[client] = true;
        if (AreAllTabPreferencesLoaded(client))
        {
            StopTabPreferenceRestoreTimer(client);
        }
    }
    else
    {
        g_bReloadSpeedPreferenceLoadResolved[client] = false;
        StartTabPreferenceRestoreTimer(client);
    }
}

public bool TryLoadTabShortcutPreference(
    int client,
    const char[] preference,
    Cookie cookie,
    bool &resolved
)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    if (resolved)
    {
        return true;
    }

    char existingValue[16];
    if (GetTabPreferenceValue(client, preference, existingValue, sizeof(existingValue)))
    {
        if (StrEqual(existingValue, "1", false)
            || StrEqual(existingValue, "true", false)
            || StrEqual(existingValue, "on", false)
            || StrEqual(existingValue, "0", false)
            || StrEqual(existingValue, "false", false)
            || StrEqual(existingValue, "off", false))
        {
            resolved = true;
            return true;
        }
    }

    if (!AreClientCookiesCached(client) || cookie == null)
    {
        return false;
    }

    char cookieValue[16];
    cookie.Get(client, cookieValue, sizeof(cookieValue));

    // New shortcut preferences default ON, preserving all existing gestures.
    bool enabled = !(StrEqual(cookieValue, "0", false)
        || StrEqual(cookieValue, "false", false)
        || StrEqual(cookieValue, "off", false));

    char storedValue[2];
    strcopy(storedValue, sizeof(storedValue), enabled ? "1" : "0");

    if (!SetTabPreferenceValue(client, preference, storedValue))
    {
        return false;
    }

    resolved = true;
    return true;
}

public bool TryLoadBooleanTabPreferenceDefault(
    int client,
    const char[] preference,
    Cookie cookie,
    bool &resolved,
    bool defaultValue
)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    if (resolved)
    {
        return true;
    }

    char existingValue[16];
    if (GetTabPreferenceValue(client, preference, existingValue, sizeof(existingValue)))
    {
        resolved = true;
        return true;
    }

    if (!AreClientCookiesCached(client) || cookie == null)
    {
        return false;
    }

    char cookieValue[16];
    cookie.Get(client, cookieValue, sizeof(cookieValue));

    bool enabled = defaultValue;
    if (StrEqual(cookieValue, "1", false)
        || StrEqual(cookieValue, "true", false)
        || StrEqual(cookieValue, "on", false))
    {
        enabled = true;
    }
    else if (StrEqual(cookieValue, "0", false)
        || StrEqual(cookieValue, "false", false)
        || StrEqual(cookieValue, "off", false))
    {
        enabled = false;
    }

    char storedValue[2];
    strcopy(storedValue, sizeof(storedValue), enabled ? "1" : "0");

    if (!SetTabPreferenceValue(client, preference, storedValue))
    {
        return false;
    }

    resolved = true;
    return true;
}

public bool IsTabPreferenceValueOn(const char[] value)
{
    return StrEqual(value, "1", false)
        || StrEqual(value, "true", false)
        || StrEqual(value, "on", false);
}

public bool TryLoadGlowAndMarkPreference(int client)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    char combinedValue[16];
    if (g_bGlowAndMarkPreferenceLoadResolved[client])
    {
        return true;
    }

    char normalizedValue[2];
    bool enabled = false;
    bool hasCombinedPreference = GetTabPreferenceValue(
        client, GLOW_AND_MARK_PREFERENCE_KEY, combinedValue, sizeof(combinedValue));

    if (hasCombinedPreference)
    {
        enabled = IsTabPreferenceValueOn(combinedValue);
    }
    else
    {
        if (!AreClientCookiesCached(client)
            || g_hGlowAndMarkCookie == null
            || g_hLegacyGlowMarkCookie == null
            || g_hLegacyTeamGlowCookie == null)
        {
            return false;
        }

        char combinedCookie[16];
        g_hGlowAndMarkCookie.Get(client, combinedCookie, sizeof(combinedCookie));

        if (combinedCookie[0] != '\0')
        {
            // Once the new cookie exists, it is authoritative, including OFF.
            enabled = IsTabPreferenceValueOn(combinedCookie);
        }
        else
        {
            // First migration: preserve either legacy ON setting from the
            // Steam2 preference map or its cookie.
            char legacyMarkValue[16], legacyTeamValue[16];
            char legacyMarkCookie[16], legacyTeamCookie[16];
            legacyMarkValue[0] = '\0';
            legacyTeamValue[0] = '\0';
            g_hLegacyGlowMarkCookie.Get(client, legacyMarkCookie, sizeof(legacyMarkCookie));
            g_hLegacyTeamGlowCookie.Get(client, legacyTeamCookie, sizeof(legacyTeamCookie));

            GetTabPreferenceValue(
                client, LEGACY_GLOW_MARK_PREFERENCE_KEY,
                legacyMarkValue, sizeof(legacyMarkValue));
            GetTabPreferenceValue(
                client, LEGACY_TEAM_GLOW_PREFERENCE_KEY,
                legacyTeamValue, sizeof(legacyTeamValue));

            enabled = IsTabPreferenceValueOn(legacyMarkValue)
                || IsTabPreferenceValueOn(legacyTeamValue)
                || IsTabPreferenceValueOn(legacyMarkCookie)
                || IsTabPreferenceValueOn(legacyTeamCookie);
        }
    }

    strcopy(normalizedValue, sizeof(normalizedValue), enabled ? "1" : "0");

    if (!SetTabPreferenceValue(client, GLOW_AND_MARK_PREFERENCE_KEY, normalizedValue)
        || !SetTabPreferenceValue(client, LEGACY_GLOW_MARK_PREFERENCE_KEY, normalizedValue)
        || !SetTabPreferenceValue(client, LEGACY_TEAM_GLOW_PREFERENCE_KEY, normalizedValue))
    {
        return false;
    }

    g_bGlowAndMarkPreferenceLoadResolved[client] = true;
    return true;
}

public int ParseGlowTimeMinutes(const char[] value)
{
    if (value[0] == '\0')
    {
        return -1;
    }

    int minutes = StringToInt(value);
    char normalizedValue[16];
    IntToString(minutes, normalizedValue, sizeof(normalizedValue));

    if (minutes < 0 || minutes > GLOW_TIME_MAX_MINUTES
        || !StrEqual(value, normalizedValue, false))
    {
        return -1;
    }

    return minutes;
}

public bool TryLoadGlowTimePreference(int client)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    char storedValue[16];
    if (g_bGlowTimePreferenceLoadResolved[client])
    {
        if (AreClientCookiesCached(client) && g_hGlowTimeCookie != null
            && GetTabPreferenceValue(
                client, GLOW_TIME_PREFERENCE_KEY, storedValue, sizeof(storedValue)))
        {
            int cachedMinutes = ParseGlowTimeMinutes(storedValue);
            if (cachedMinutes < 0)
                cachedMinutes = GLOW_TIME_DEFAULT_MINUTES;
            char normalizedCached[16];
            IntToString(cachedMinutes, normalizedCached, sizeof(normalizedCached));
        }
        return true;
    }

    if (GetTabPreferenceValue(client, GLOW_TIME_PREFERENCE_KEY, storedValue, sizeof(storedValue)))
    {
        int minutes = ParseGlowTimeMinutes(storedValue);
        if (minutes < 0)
        {
            minutes = GLOW_TIME_DEFAULT_MINUTES;
        }

        char normalizedValue[16];
        IntToString(minutes, normalizedValue, sizeof(normalizedValue));
        if (!StrEqual(storedValue, normalizedValue, false)
            && !SetTabPreferenceValue(client, GLOW_TIME_PREFERENCE_KEY, normalizedValue))
        {
            return false;
        }

        g_bGlowTimePreferenceLoadResolved[client] = true;
        return true;
    }

    if (!AreClientCookiesCached(client) || g_hGlowTimeCookie == null)
    {
        return false;
    }

    char cookieValue[16];
    g_hGlowTimeCookie.Get(client, cookieValue, sizeof(cookieValue));
    int minutes = (cookieValue[0] == '\0')
        ? GLOW_TIME_DEFAULT_MINUTES
        : ParseGlowTimeMinutes(cookieValue);
    if (minutes < 0)
    {
        minutes = GLOW_TIME_DEFAULT_MINUTES;
    }

    char normalizedValue[16];
    IntToString(minutes, normalizedValue, sizeof(normalizedValue));

    if (!SetTabPreferenceValue(client, GLOW_TIME_PREFERENCE_KEY, normalizedValue))
    {
        return false;
    }

    g_bGlowTimePreferenceLoadResolved[client] = true;
    return true;
}

public bool TryLoadTabPreferences(int client)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    if (!g_bTabPreferenceDatabaseLoaded[client])
    {
        StartTabPreferenceDatabaseLoad(client);
        return false;
    }

    bool extraLightLoaded = TryLoadExtraLightPreference(client);
    bool laserLoaded = TryLoadLaserModePreference(client);
    bool reloadSpeedLoaded = TryLoadReloadSpeedPreference(client);
    bool sniperPenetrationLoaded = TryLoadMergedBooleanTabPreference(
        client,
        SNIPER_PENETRATION_PREFERENCE_KEY,
        g_hSniperPenetrationCookie,
        g_hLegacyScopePenetrationCookie,
        g_hLegacyAwpHitkillCookie,
        g_bSniperPenetrationPreferenceLoadResolved[client]
    );
    bool ammoPickupLoaded = TryLoadMergedBooleanTabPreference(
        client,
        AMMO_PICKUP_PREFERENCE_KEY,
        g_hAmmoPickupCookie,
        g_hLegacyAmmoPacksCookie,
        g_hLegacyM60GLRefillCookie,
        g_bAmmoPickupPreferenceLoadResolved[client]
    );
    bool autoReloadDelayLoaded = TryLoadAutoReloadDelayPreference(client);
    bool breakWallsLoaded = TryLoadBooleanTabPreference(
        client,
        BREAK_WALLS_PREFERENCE_KEY,
        g_hBreakWallsCookie,
        g_bBreakWallsPreferenceLoadResolved[client]
    );
    bool botsFasterReactionLoaded = TryLoadBooleanTabPreference(
        client, BOTS_FASTER_REACTION_PREFERENCE_KEY, g_hBotsFasterReactionCookie,
        g_bBotsFasterReactionPreferenceLoadResolved[client]
    );
    bool botsSecureReviveLoaded = TryLoadBooleanTabPreference(
        client, BOTS_SECURE_REVIVE_PREFERENCE_KEY, g_hBotsSecureReviveCookie,
        g_bBotsSecureRevivePreferenceLoadResolved[client]
    );
    bool botsSecureIncapLoaded = TryLoadBooleanTabPreference(
        client, BOTS_SECURE_INCAP_PREFERENCE_KEY, g_hBotsSecureIncapCookie,
        g_bBotsSecureIncapPreferenceLoadResolved[client]
    );
    bool botsSecureStaggerLoaded = TryLoadBooleanTabPreference(
        client, BOTS_SECURE_STAGGER_PREFERENCE_KEY, g_hBotsSecureStaggerCookie,
        g_bBotsSecureStaggerPreferenceLoadResolved[client]
    );
    bool vocalizeEnabledLoaded = TryLoadBooleanTabPreference(
        client, VOCALIZE_ENABLED_PREFERENCE_KEY, g_hVocalizeEnabledCookie,
        g_bVocalizeEnabledPreferenceLoadResolved[client]
    );
    bool vocalizeChatLoaded = TryLoadBooleanTabPreference(
        client, VOCALIZE_CHAT_PREFERENCE_KEY, g_hVocalizeChatCookie,
        g_bVocalizeChatPreferenceLoadResolved[client]
    );
    bool glowAndMarkLoaded = TryLoadGlowAndMarkPreference(client);
    bool hpHintLoaded = TryLoadBooleanTabPreference(
        client, HP_HINT_PREFERENCE_KEY, g_hHpHintCookie,
        g_bHpHintPreferenceLoadResolved[client]
    );
    bool glowTimeLoaded = TryLoadGlowTimePreference(client);
    bool glowColorLoaded = TryLoadGlowColorPreference(client);
    bool vocalizeParrotLoaded = TryLoadBooleanTabPreference(
        client, VOCALIZE_PARROT_PREFERENCE_KEY, g_hVocalizeParrotCookie,
        g_bVocalizeParrotPreferenceLoadResolved[client]
    );
    bool vocalizeCommandsLoaded = TryLoadBooleanTabPreference(
        client, VOCALIZE_COMMANDS_PREFERENCE_KEY, g_hVocalizeCommandsCookie,
        g_bVocalizeCommandsPreferenceLoadResolved[client]
    );
    // Only a missing Mark Commands cookie inherits the old combined setting.
    // Once saved, its value is independent of Vocalize Commands.
    bool markCommandsLoaded = vocalizeCommandsLoaded && TryLoadBooleanTabPreferenceDefault(
        client, MARK_COMMANDS_PREFERENCE_KEY, g_hMarkCommandsCookie,
        g_bMarkCommandsPreferenceLoadResolved[client],
        ReadRawBooleanTabPreference(client, VOCALIZE_COMMANDS_PREFERENCE_KEY)
    );
    bool autoMarkLoaded = TryLoadBooleanTabPreference(
        client, AUTOMARK_PREFERENCE_KEY, g_hAutoMarkCookie,
        g_bAutoMarkPreferenceLoadResolved[client]
    );
    bool scanItemsLoaded = TryLoadBooleanTabPreference(
        client, SCAN_ITEMS_PREFERENCE_KEY, g_hScanItemsCookie,
        g_bScanItemsPreferenceLoadResolved[client]
    );
    bool sprayEnabledLoaded = TryLoadBooleanTabPreference(
        client, SPRAY_ENABLED_PREFERENCE_KEY, g_hSprayEnabledCookie,
        g_bSprayEnabledPreferenceLoadResolved[client]
    );
    bool spraySpamLoaded = TryLoadBooleanTabPreferenceDefault(
        client, SPRAY_SPAM_PREFERENCE_KEY, g_hSpraySpamCookie,
        g_bSpraySpamPreferenceLoadResolved[client], true
    );
    bool sprayKeepLoaded = TryLoadBooleanTabPreference(
        client, SPRAY_KEEP_PREFERENCE_KEY, g_hSprayKeepCookie,
        g_bSprayKeepPreferenceLoadResolved[client]
    );
    bool sprayMarkLoaded = TryLoadBooleanTabPreference(
        client, SPRAY_MARK_PREFERENCE_KEY, g_hSprayMarkCookie,
        g_bSprayMarkPreferenceLoadResolved[client]
    );
    bool shortcutPlayersLoaded = TryLoadTabShortcutPreference(
        client, TAB_SHORTCUT_PLAYERS_PREFERENCE_KEY, g_hTabShortcutPlayersCookie,
        g_bTabShortcutPlayersPreferenceLoadResolved[client]
    );
    bool shortcutDropLoaded = TryLoadTabShortcutPreference(
        client, TAB_SHORTCUT_DROP_PREFERENCE_KEY, g_hTabShortcutDropCookie,
        g_bTabShortcutDropPreferenceLoadResolved[client]
    );
    bool shortcutShareLoaded = TryLoadTabShortcutPreference(
        client, TAB_SHORTCUT_SHARE_PREFERENCE_KEY, g_hTabShortcutShareCookie,
        g_bTabShortcutSharePreferenceLoadResolved[client]
    );
    bool shortcutCycleLoaded = TryLoadTabShortcutPreference(
        client, TAB_SHORTCUT_CYCLE_PREFERENCE_KEY, g_hTabShortcutCycleCookie,
        g_bTabShortcutCyclePreferenceLoadResolved[client]
    );
    bool shortcutDepositLoaded = TryLoadTabShortcutPreference(
        client, TAB_SHORTCUT_DEPOSIT_PREFERENCE_KEY, g_hTabShortcutDepositCookie,
        g_bTabShortcutDepositPreferenceLoadResolved[client]
    );
    bool afterHoursNoInvisibleWallsLoaded = TryLoadBooleanTabPreference(
        client, AFTERHOURS_NO_INVISIBLE_WALLS_PREFERENCE_KEY,
        g_hAfterHoursNoInvisibleWallsCookie,
        g_bAfterHoursNoInvisibleWallsPreferenceLoadResolved[client]
    );
    bool afterHoursUnlimitedJumpLoaded = TryLoadBooleanTabPreference(
        client, AFTERHOURS_UNLIMITED_JUMP_PREFERENCE_KEY,
        g_hAfterHoursUnlimitedJumpCookie,
        g_bAfterHoursUnlimitedJumpPreferenceLoadResolved[client]
    );
    bool afterHoursLedgeProtectionLoaded = TryLoadBooleanTabPreference(
        client, AFTERHOURS_LEDGE_PROTECTION_PREFERENCE_KEY,
        g_hAfterHoursLedgeProtectionCookie,
        g_bAfterHoursLedgeProtectionPreferenceLoadResolved[client]
    );
    bool afterHoursNoFallDamageLoaded = TryLoadBooleanTabPreference(
        client, AFTERHOURS_NO_FALL_DAMAGE_PREFERENCE_KEY,
        g_hAfterHoursNoFallDamageCookie,
        g_bAfterHoursNoFallDamagePreferenceLoadResolved[client]
    );
    bool afterHoursSuperBhopLoaded = TryLoadBooleanTabPreference(
        client, AFTERHOURS_SUPER_BHOP_PREFERENCE_KEY,
        g_hAfterHoursSuperBhopCookie,
        g_bAfterHoursSuperBhopPreferenceLoadResolved[client]
    );
    bool afterHoursRespawnLoaded = TryLoadBooleanTabPreference(
        client, AFTERHOURS_RESPAWN_PREFERENCE_KEY,
        g_hAfterHoursRespawnCookie,
        g_bAfterHoursRespawnPreferenceLoadResolved[client]
    );

    if (shortcutPlayersLoaded && shortcutDropLoaded
        && shortcutShareLoaded && shortcutCycleLoaded && shortcutDepositLoaded)
    {
        SyncTabShortcutsMenuLocalValues(client);
    }

    return extraLightLoaded
        && laserLoaded
        && reloadSpeedLoaded
        && sniperPenetrationLoaded
        && ammoPickupLoaded
        && autoReloadDelayLoaded
        && breakWallsLoaded
        && botsFasterReactionLoaded
        && botsSecureReviveLoaded
        && botsSecureIncapLoaded
        && botsSecureStaggerLoaded
        && vocalizeEnabledLoaded
        && vocalizeChatLoaded
        && glowAndMarkLoaded
        && hpHintLoaded
        && glowTimeLoaded
        && glowColorLoaded
        && vocalizeParrotLoaded
        && vocalizeCommandsLoaded
        && markCommandsLoaded
        && autoMarkLoaded
        && scanItemsLoaded
        && sprayEnabledLoaded
        && spraySpamLoaded
        && sprayKeepLoaded
        && sprayMarkLoaded
        && shortcutPlayersLoaded
        && shortcutDropLoaded
        && shortcutShareLoaded
        && shortcutCycleLoaded
        && shortcutDepositLoaded
        && afterHoursNoInvisibleWallsLoaded
        && afterHoursUnlimitedJumpLoaded
        && afterHoursLedgeProtectionLoaded
        && afterHoursNoFallDamageLoaded
        && afterHoursSuperBhopLoaded
        && afterHoursRespawnLoaded;
}

public void StartTabPreferenceRestoreTimer(int client)
{
    if (!IsHumanClient(client)
        || AreAllTabPreferencesLoaded(client)
        || g_hPreferenceRestoreTimer[client] != null)
    {
        return;
    }

    g_hPreferenceRestoreTimer[client] = CreateTimer(
        TAB_PREFERENCE_RESTORE_INTERVAL,
        Timer_RestoreTabPreferences,
        GetClientSerial(client),
        TIMER_REPEAT
    );
}

public void StopTabPreferenceRestoreTimer(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return;
    }

    if (g_hPreferenceRestoreTimer[client] != null)
    {
        KillTimer(g_hPreferenceRestoreTimer[client]);
        g_hPreferenceRestoreTimer[client] = null;
    }

}

public Action Timer_RestoreTabPreferences(Handle timer, any serial)
{
    int client = GetClientFromSerial(serial);
    if (client == 0)
    {
        return Plugin_Stop;
    }

    if (!IsHumanClient(client))
    {
        g_hPreferenceRestoreTimer[client] = null;
        return Plugin_Stop;
    }

    if (TryLoadTabPreferences(client))
    {
        g_hPreferenceRestoreTimer[client] = null;
        return Plugin_Stop;
    }

    return Plugin_Continue;
}

public bool TryLoadBooleanTabPreference(
    int client,
    const char[] preference,
    Cookie cookie,
    bool &resolved
)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    if (resolved)
    {
        return true;
    }

    char existingValue[16];
    if (GetTabPreferenceValue(client, preference, existingValue, sizeof(existingValue)))
    {
        resolved = true;
        return true;
    }

    if (!AreClientCookiesCached(client) || cookie == null)
    {
        return false;
    }

    char cookieValue[16];
    cookie.Get(client, cookieValue, sizeof(cookieValue));

    if (StrEqual(cookieValue, "1", false)
        || StrEqual(cookieValue, "true", false)
        || StrEqual(cookieValue, "on", false))
    {
        if (!SetTabPreferenceValue(client, preference, "1"))
        {
            return false;
        }
    }
    else if (StrEqual(cookieValue, "0", false)
        || StrEqual(cookieValue, "false", false)
        || StrEqual(cookieValue, "off", false))
    {
        if (!SetTabPreferenceValue(client, preference, "0"))
        {
            return false;
        }
    }

    // Empty/unrecognized cookies remain OFF; consumers also default to false.
    resolved = true;
    return true;
}

public bool TryLoadMergedBooleanTabPreference(
    int client,
    const char[] preference,
    Cookie cookie,
    Cookie legacyCookieA,
    Cookie legacyCookieB,
    bool &resolved
)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    if (resolved)
    {
        return true;
    }

    char existingValue[16];
    if (GetTabPreferenceValue(client, preference, existingValue, sizeof(existingValue)))
    {
        resolved = true;
        return true;
    }

    if (!AreClientCookiesCached(client) || cookie == null)
    {
        return false;
    }

    char cookieValue[16];
    cookie.Get(client, cookieValue, sizeof(cookieValue));

    bool enabled = StrEqual(cookieValue, "1", false)
        || StrEqual(cookieValue, "true", false)
        || StrEqual(cookieValue, "on", false);

    // If the consolidated cookie has never been written, preserve either
    // legacy ON setting. Once the new cookie exists, it is authoritative.
    if (cookieValue[0] == '\0')
    {
        char legacyValueA[16];
        char legacyValueB[16];
        legacyValueA[0] = '\0';
        legacyValueB[0] = '\0';
        if (legacyCookieA != null)
        {
            legacyCookieA.Get(client, legacyValueA, sizeof(legacyValueA));
        }
        if (legacyCookieB != null)
        {
            legacyCookieB.Get(client, legacyValueB, sizeof(legacyValueB));
        }

        enabled = StrEqual(legacyValueA, "1", false)
            || StrEqual(legacyValueA, "true", false)
            || StrEqual(legacyValueA, "on", false)
            || StrEqual(legacyValueB, "1", false)
            || StrEqual(legacyValueB, "true", false)
            || StrEqual(legacyValueB, "on", false);
    }

    char normalizedValue[2];
    strcopy(normalizedValue, sizeof(normalizedValue), enabled ? "1" : "0");

    if (!SetTabPreferenceValue(client, preference, normalizedValue))
    {
        return false;
    }

    resolved = true;
    return true;
}

public int ParseAutoReloadDelay(const char[] value)
{
    if (value[0] == '\0')
    {
        return -1;
    }

    int delay = StringToInt(value);
    char normalizedValue[16];
    IntToString(delay, normalizedValue, sizeof(normalizedValue));

    if (delay < 0 || delay > 10 || !StrEqual(value, normalizedValue, false))
    {
        return -1;
    }

    return delay;
}

public bool TryLoadAutoReloadDelayPreference(int client)
{
    if (!IsHumanClient(client))
    {
        return false;
    }

    if (g_bAutoReloadDelayPreferenceLoadResolved[client])
    {
        return true;
    }

    char storedValue[16];
    if (GetTabPreferenceValue(client, AUTO_RELOAD_DELAY_PREFERENCE_KEY, storedValue, sizeof(storedValue)))
    {
        int delay = ParseAutoReloadDelay(storedValue);
        if (delay < 0)
        {
            delay = 0;
        }

        char normalizedValue[16];
        IntToString(delay, normalizedValue, sizeof(normalizedValue));
        if (!StrEqual(storedValue, normalizedValue, false)
            && !SetTabPreferenceValue(client, AUTO_RELOAD_DELAY_PREFERENCE_KEY, normalizedValue))
        {
            return false;
        }
        g_bAutoReloadDelayPreferenceLoadResolved[client] = true;
        return true;
    }

    if (!AreClientCookiesCached(client) || g_hAutoReloadDelayCookie == null)
    {
        return false;
    }

    char cookieValue[16];
    g_hAutoReloadDelayCookie.Get(client, cookieValue, sizeof(cookieValue));
    int delay = (cookieValue[0] == '\0') ? 0 : ParseAutoReloadDelay(cookieValue);
    if (delay < 0)
    {
        delay = 0;
    }

    char normalizedValue[16];
    IntToString(delay, normalizedValue, sizeof(normalizedValue));

    if (!SetTabPreferenceValue(client, AUTO_RELOAD_DELAY_PREFERENCE_KEY, normalizedValue))
    {
        return false;
    }

    g_bAutoReloadDelayPreferenceLoadResolved[client] = true;
    return true;
}

public void SetAutoReloadDelayPreference(int client, int delay)
{
    if (!IsHumanClient(client)
        || !RBSPData_IsMember(client)
        || g_hAutoReloadDelayCookie == null)
    {
        return;
    }

    if (delay < 0 || delay > 10)
    {
        delay = 0;
    }

    char value[16];
    IntToString(delay, value, sizeof(value));

    if (SetTabPreferenceValue(client, AUTO_RELOAD_DELAY_PREFERENCE_KEY, value))
    {
        g_bAutoReloadDelayPreferenceLoadResolved[client] = true;
        if (AreAllTabPreferencesLoaded(client))
        {
            StopTabPreferenceRestoreTimer(client);
        }
    }
    else
    {
        g_bAutoReloadDelayPreferenceLoadResolved[client] = false;
        StartTabPreferenceRestoreTimer(client);
    }
}

public void SetGlowAndMarkPreference(int client, bool enabled)
{
    if (!IsHumanClient(client) || !RBSPData_IsMember(client)
        || g_hGlowAndMarkCookie == null)
    {
        return;
    }

    char value[2];
    strcopy(value, sizeof(value), enabled ? "1" : "0");

    // Keep legacy preference aliases synchronized for older TAB consumers.
    bool storedCombined = SetTabPreferenceValue(client, GLOW_AND_MARK_PREFERENCE_KEY, value);
    bool storedLegacyMark = SetTabPreferenceValue(client, LEGACY_GLOW_MARK_PREFERENCE_KEY, value);
    bool storedLegacyTeam = SetTabPreferenceValue(client, LEGACY_TEAM_GLOW_PREFERENCE_KEY, value);

    if (storedCombined && storedLegacyMark && storedLegacyTeam)
    {
        g_bGlowAndMarkPreferenceLoadResolved[client] = true;
        if (AreAllTabPreferencesLoaded(client))
        {
            StopTabPreferenceRestoreTimer(client);
        }
    }
    else
    {
        g_bGlowAndMarkPreferenceLoadResolved[client] = false;
        StartTabPreferenceRestoreTimer(client);
    }
}

public void SetGlowTimePreference(int client, int minutes)
{
    if (!IsHumanClient(client) || !RBSPData_IsMember(client)
        || g_hGlowTimeCookie == null)
    {
        return;
    }

    if (minutes < 0 || minutes > GLOW_TIME_MAX_MINUTES)
    {
        minutes = GLOW_TIME_DEFAULT_MINUTES;
    }

    char value[16];
    IntToString(minutes, value, sizeof(value));

    if (SetTabPreferenceValue(client, GLOW_TIME_PREFERENCE_KEY, value))
    {
        g_bGlowTimePreferenceLoadResolved[client] = true;
        if (AreAllTabPreferencesLoaded(client))
        {
            StopTabPreferenceRestoreTimer(client);
        }
    }
    else
    {
        g_bGlowTimePreferenceLoadResolved[client] = false;
        StartTabPreferenceRestoreTimer(client);
    }
}

public bool GetBooleanTabPreference(int client, const char[] preference)
{
    if (!IsHumanClient(client) || !RBSPData_IsMember(client) || g_bTabMenuDisabled[client])
    {
        return false;
    }

    char value[16];
    if (!GetTabPreferenceValue(client, preference, value, sizeof(value)))
    {
        return false;
    }

    return StrEqual(value, "1", false)
        || StrEqual(value, "true", false)
        || StrEqual(value, "on", false);
}

public void SetBooleanTabPreference(
    int client,
    const char[] preference,
    Cookie cookie,
    bool &resolved,
    bool enabled
)
{
    if (!IsHumanClient(client) || !RBSPData_IsMember(client) || cookie == null)
    {
        return;
    }

    char value[2];
    strcopy(value, sizeof(value), enabled ? "1" : "0");

    if (SetTabPreferenceValue(client, preference, value))
    {
        resolved = true;
        if (AreAllTabPreferencesLoaded(client))
        {
            StopTabPreferenceRestoreTimer(client);
        }
    }
    else
    {
        resolved = false;
        StartTabPreferenceRestoreTimer(client);
    }
}

public bool AreAllTabPreferencesLoaded(int client)
{
    if (client <= 0 || client > MaxClients)
    {
        return false;
    }

    return g_bTabPreferenceDatabaseLoaded[client]
        && g_bExtraLightPreferenceLoadResolved[client]
        && g_bLaserModePreferenceLoadResolved[client]
        && g_bSniperPenetrationPreferenceLoadResolved[client]
        && g_bAmmoPickupPreferenceLoadResolved[client]
        && g_bAutoReloadDelayPreferenceLoadResolved[client]
        && g_bBreakWallsPreferenceLoadResolved[client]
        && g_bReloadSpeedPreferenceLoadResolved[client]
        && g_bBotsFasterReactionPreferenceLoadResolved[client]
        && g_bBotsSecureRevivePreferenceLoadResolved[client]
        && g_bBotsSecureIncapPreferenceLoadResolved[client]
        && g_bBotsSecureStaggerPreferenceLoadResolved[client]
        && g_bVocalizeEnabledPreferenceLoadResolved[client]
        && g_bVocalizeChatPreferenceLoadResolved[client]
        && g_bGlowAndMarkPreferenceLoadResolved[client]
        && g_bHpHintPreferenceLoadResolved[client]
        && g_bGlowTimePreferenceLoadResolved[client]
        && g_bGlowColorPreferenceLoadResolved[client]
        && g_bVocalizeParrotPreferenceLoadResolved[client]
        && g_bVocalizeCommandsPreferenceLoadResolved[client]
        && g_bMarkCommandsPreferenceLoadResolved[client]
        && g_bAutoMarkPreferenceLoadResolved[client]
        && g_bScanItemsPreferenceLoadResolved[client]
        && g_bSprayEnabledPreferenceLoadResolved[client]
        && g_bSpraySpamPreferenceLoadResolved[client]
        && g_bSprayKeepPreferenceLoadResolved[client]
        && g_bSprayMarkPreferenceLoadResolved[client]
        && g_bTabShortcutPlayersPreferenceLoadResolved[client]
        && g_bTabShortcutDropPreferenceLoadResolved[client]
        && g_bTabShortcutSharePreferenceLoadResolved[client]
        && g_bTabShortcutCyclePreferenceLoadResolved[client]
        && g_bAfterHoursNoInvisibleWallsPreferenceLoadResolved[client]
        && g_bAfterHoursUnlimitedJumpPreferenceLoadResolved[client]
        && g_bAfterHoursLedgeProtectionPreferenceLoadResolved[client]
        && g_bAfterHoursNoFallDamagePreferenceLoadResolved[client]
        && g_bAfterHoursSuperBhopPreferenceLoadResolved[client]
        && g_bAfterHoursRespawnPreferenceLoadResolved[client];
}

public void SetExtraLightPreference(int client, bool enabled)
{
    if (!IsHumanClient(client) || !RBSPData_IsMember(client) || g_hExtraLightCookie == null)
    {
        return;
    }

    char newValue[2];
    strcopy(newValue, sizeof(newValue), enabled ? "1" : "0");

    // The database is persistent; StringMap is the shared runtime cache.
    bool saved = SetTabPreferenceValue(client, EXTRA_LIGHT_PREFERENCE_KEY, newValue);

    if (saved)
    {
        g_bExtraLightPreferenceLoadResolved[client] = true;
        if (AreAllTabPreferencesLoaded(client))
        {
            StopTabPreferenceRestoreTimer(client);
        }
    }
    else
    {
        g_bExtraLightPreferenceLoadResolved[client] = false;
        StartTabPreferenceRestoreTimer(client);
    }
}

public bool GetExtraLightPreferenceEnabled(int client)
{
    if (!IsHumanClient(client) || !RBSPData_IsMember(client) || g_bTabMenuDisabled[client])
    {
        return false;
    }

    char value[16];
    return GetTabPreferenceValue(client, EXTRA_LIGHT_PREFERENCE_KEY, value, sizeof(value))
        && StrEqual(value, "1");
}

public void GetLaserModePreference(int client, char[] mode, int maxlen)
{
    if (!IsHumanClient(client) || !RBSPData_IsMember(client) || g_bTabMenuDisabled[client])
    {
        strcopy(mode, maxlen, LASER_MODE_OFF);
        return;
    }

    char value[32];
    if (!GetTabPreferenceValue(client, LASER_MODE_PREFERENCE_KEY, value, sizeof(value)))
    {
        strcopy(mode, maxlen, LASER_MODE_OFF);
        return;
    }

    if (StrEqual(value, "switch", false))
    {
        strcopy(mode, maxlen, LASER_MODE_REALISM);
    }
    else if (StrEqual(value, LASER_MODE_REALISM, false)
        || StrEqual(value, LASER_MODE_ALWAYS, false)
        || StrEqual(value, LASER_MODE_OFF, false))
    {
        strcopy(mode, maxlen, value);
    }
    else
    {
        strcopy(mode, maxlen, LASER_MODE_OFF);
    }
}

public void SetLaserModePreference(int client, const char[] mode)
{
    if (!IsHumanClient(client) || !RBSPData_IsMember(client) || g_hLaserModeCookie == null)
    {
        return;
    }

    if (!StrEqual(mode, LASER_MODE_OFF, false)
        && !StrEqual(mode, LASER_MODE_REALISM, false)
        && !StrEqual(mode, LASER_MODE_ALWAYS, false))
    {
        return;
    }

    bool saved = SetTabPreferenceValue(client, LASER_MODE_PREFERENCE_KEY, mode);

    if (saved)
    {
        g_bLaserModePreferenceLoadResolved[client] = true;
        if (AreAllTabPreferencesLoaded(client))
        {
            StopTabPreferenceRestoreTimer(client);
        }
    }
    else
    {
        g_bLaserModePreferenceLoadResolved[client] = false;
        StartTabPreferenceRestoreTimer(client);
    }
}

public int ShowRosterWithCooldown(int client, bool checkMembership)
{
    if (!IsHumanClient(client))
    {
        return -1;
    }

    if (checkMembership && !HasTabMemberAccess(client))
    {
        return -1;
    }

    float now = GetEngineTime();
    if (now >= g_fNextRosterAt[client])
    {
        g_fNextRosterAt[client] = now + ROSTER_COOLDOWN;
        ShowPlayersInGame(client);
        DebugLog("%N: roster shown", client);
        return 0;
    }

    int secondsRemaining = RoundToCeil(g_fNextRosterAt[client] - now);
    if (secondsRemaining < 1)
    {
        secondsRemaining = 1;
    }

    DebugLog("%N: roster cooldown active (%d seconds)", client, secondsRemaining);
    return secondsRemaining;
}

public void ShowRosterFeedback(int client, int secondsRemaining)
{
    if (!IsHumanClient(client) || secondsRemaining < 0)
    {
        return;
    }

    if (secondsRemaining == 0)
    {
        PrintHintText(client, "%T", "TAB_HintRosterChat", client);
    }
    else
    {
        PrintHintText(client, "%T", "TAB_HintRosterWait", client, secondsRemaining);
    }
}

public Action Command_TabPanel(int client, int args)
{
    if (!IsHumanClient(client))
    {
        return Plugin_Handled;
    }

    ShowTabPanel(client);
    return Plugin_Handled;
}

public Action Command_TabSay(int client, const char[] command, int argc)
{
    if (!IsHumanClient(client) || argc < 1)
    {
        return Plugin_Continue;
    }

    char text[128];
    GetCmdArgString(text, sizeof(text));
    StripQuotes(text);
    TrimString(text);

    // Leave SourceMod's native !command and /command handling untouched.
    if (text[0] == '!' || text[0] == '/')
    {
        return Plugin_Continue;
    }

    // Match the entire message; phrases containing an alias do not trigger.
    if (StrEqual(text, "tab", false)
        || StrEqual(text, "menu", false)
        || StrEqual(text, "buy", false)
        || StrEqual(text, "bhop", false)
        || StrEqual(text, "shop", false)
        || StrEqual(text, "perks", false)
        || StrEqual(text, "help", false))
    {
        Command_TabPanel(client, 0);
        return Plugin_Handled;
    }

    return Plugin_Continue;
}

// Menu labels have a single string parameter; state text is translated separately.
// Keep the existing ON/OFF spelling conventions for each menu.
void FormatTabMenuToggle(char[] buffer, int maxlen, int client, const char[] phrase, bool enabled, bool localizedState = false)
{
    char state[32];
    if (localizedState)
    {
        Format(state, sizeof(state), "%T", enabled ? "TAB_MenuStateOn" : "TAB_MenuStateOff", client);
    }
    else
    {
        Format(state, sizeof(state), "%T",
            enabled ? "TAB_MenuStateInvariantOn" : "TAB_MenuStateInvariantOff", client);
    }
    Format(buffer, maxlen, "%T", phrase, client, state);
}

public void ShowTabPanel(int client)
{
    ShowTabPanelAt(client, 0);
}

void ShowTabPanelAt(int client, int firstItem)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    SyncAllTabMenuLocalValues(client);

    Menu menu = new Menu(TabPanelHandler);
    menu.SetTitle("%T", "RBS_TAB_MainMenuTitle", client);

    char warningsLine[128];
    if (RBSPData_IsMember(client))
    {
        Format(warningsLine, sizeof(warningsLine), "%T", "TAB_MenuCloseMenu", client);
    }
    else
    {
        FormatTabMenuToggle(warningsLine, sizeof(warningsLine), client, "TAB_MenuWarnings", true);
    }
    menu.AddItem("warnings", warningsLine);

    char votesLine[128];
    Format(votesLine, sizeof(votesLine), "%T", "TAB_MenuVotes", client);
    menu.AddItem("votes", votesLine);

    char weaponsLine[128];
    Format(weaponsLine, sizeof(weaponsLine), "%T", "TAB_MenuWeapons", client);
    menu.AddItem("weapons", weaponsLine);

    char incapLine[128];
    Format(incapLine, sizeof(incapLine), "%T", "TAB_MenuIncap", client);
    menu.AddItem("incap", incapLine);

    char notificationsLine[128];
    Format(notificationsLine, sizeof(notificationsLine), "%T", "TAB_MenuNotifications", client);
    menu.AddItem("notifications", notificationsLine);

    char vocalizeLine[128];
    Format(vocalizeLine, sizeof(vocalizeLine), "%T", "TAB_MenuVocalize", client);
    menu.AddItem("vocalize", vocalizeLine);

    char friendlyFireLine[128];
    Format(friendlyFireLine, sizeof(friendlyFireLine), "%T", "TAB_MenuFriendlyFire", client);
    menu.AddItem("friendlyfire", friendlyFireLine);

    char shortcutsLine[128];
    Format(shortcutsLine, sizeof(shortcutsLine), "%T", "TAB_MenuShortcuts", client);
    menu.AddItem("shortcuts", shortcutsLine);

    char blockLine[128];
    Format(blockLine, sizeof(blockLine), "%T", "TAB_MenuBlock", client);
    menu.AddItem("block", blockLine);

    char spraysLine[128];
    Format(spraysLine, sizeof(spraysLine), "%T", "TAB_MenuSprays", client);
    menu.AddItem("sprays", spraysLine);

    char ragdollLine[128];
    Format(ragdollLine, sizeof(ragdollLine), "%T", "TAB_MenuRagdoll", client);
    menu.AddItem("ragdoll", ragdollLine);

    char afterHoursLine[128];
    Format(afterHoursLine, sizeof(afterHoursLine), "%T", "TAB_MenuAfterHoursEntry", client);
    menu.AddItem("afterhours", afterHoursLine);

    char disableMenuLine[128];
    bool member = RBSPData_IsMember(client);
    FormatTabMenuToggle(disableMenuLine, sizeof(disableMenuLine), client,
        "TAB_MenuDisableMenu", member && g_bTabMenuDisabled[client]);
    // Wait for the saved master state before allowing it to be changed.
    menu.AddItem(TAB_DISABLE_MENU_PREFERENCE_KEY, disableMenuLine,
        member && !g_bTabPreferenceDatabaseLoaded[client] ? ITEMDRAW_DISABLED : ITEMDRAW_DEFAULT);

    menu.ExitButton = true;
    menu.DisplayAt(client, firstItem, 30);
    g_bTabPanelOpen[client] = true;
    if (!RBSPData_IsMember(client))
    {
        NotifyTabPreferenceToggleDenied(client);
    }
}

static const char g_sBlockHelpTopics[][] =
{
    "List",
    "Exception",
    "Language",
    "SteamID",
    "Rank",
    "Points",
    "Ping",
    "Nonmember",
    "RemoveAll",
};

static const char g_sBlockHelpExamples[][] =
{
    "!block list",
    "!block exception STEAM_1:1:1234567890",
    "!block lang en",
    "!block steamid STEAM_1:1:1234567890",
    "!block rank 500",
    "!block points 1000",
    "!block ping 200",
    "!block nonmember",
    "!unblock all",
};

static const char g_sBlockHelpRemove[][] =
{
    "",
    "!unblock exception STEAM_1:1:1234567890",
    "!unblock lang en",
    "!unblock steamid STEAM_1:1:1234567890",
    "!unblock rank",
    "!unblock points",
    "!unblock ping",
    "!unblock nonmember",
    "",
};

static const char g_sBlockHelpRemoveType[][] =
{
    "",
    "!unblock exception all",
    "!unblock lang all",
    "!unblock steamid all",
    "",
    "",
    "",
    "",
    "",
};

public void ShowBlockMenu(int client, int firstItem)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    if (!RBSPData_IsMember(client))
    {
        PlayTabNonMemberDeniedSound(client);
        ShowTabPanel(client);
        return;
    }

    Menu menu = new Menu(BlockMenuHandler);
    menu.SetTitle("%T", "TAB_MenuBlock", client);

    char phrase[64];
    char line[128];
    for (int i = 0; i < sizeof(g_sBlockHelpTopics); i++)
    {
        FormatEx(phrase, sizeof(phrase), "TAB_MenuBlock%s", g_sBlockHelpTopics[i]);
        Format(line, sizeof(line), "%T", phrase, client);
        menu.AddItem(g_sBlockHelpTopics[i], line);
    }

    menu.ExitBackButton = true;
    menu.ExitButton = true;
    menu.DisplayAt(client, firstItem, 30);
    g_bTabPanelOpen[client] = true;
}

public int BlockMenuHandler(Menu menu, MenuAction action, int param1, int param2)
{
    if (action == MenuAction_Select)
    {
        int client = param1;
        if (!IsHumanClient(client))
        {
            return 0;
        }

        if (!RBSPData_IsMember(client))
        {
            PlayTabNonMemberDeniedSound(client);
            ShowTabPanel(client);
            return 0;
        }

        int firstItem = GetMenuSelectionPosition();
        if (param2 < 0 || param2 >= sizeof(g_sBlockHelpTopics))
        {
            return 0;
        }

        char topic[32];
        menu.GetItem(param2, topic, sizeof(topic));
        char hintPhrase[64];
        FormatEx(hintPhrase, sizeof(hintPhrase), "TAB_HintBlock%s", topic);

        // Reopen the same page before showing private help. Never execute a rule command.
        ShowBlockMenu(client, firstItem);
        PrintHintText(client, "%T\n%s", hintPhrase, client, g_sBlockHelpExamples[param2]);
        CPrintToChat(client, "%s %T", CHAT_PREFIX, hintPhrase, client);

        if (StrEqual(topic, "List"))
        {
            CPrintToChat(client, "%s %T", CHAT_PREFIX, "TAB_ChatBlockListOwn", client, g_sBlockHelpExamples[param2]);
            CPrintToChat(client, "%s %T", CHAT_PREFIX, "TAB_ChatBlockListCurrent", client, "!block list all");
            CPrintToChat(client, "%s %T", CHAT_PREFIX, "TAB_ChatBlockListPlayer", client, "!block list STEAM_1:1:1234567890");
        }
        else if (StrEqual(topic, "RemoveAll"))
        {
            CPrintToChat(client, "%s %T", CHAT_PREFIX, "TAB_ChatBlockDeleteAll", client, g_sBlockHelpExamples[param2]);
        }
        else
        {
            bool singleton = StrEqual(topic, "Rank") || StrEqual(topic, "Points")
                || StrEqual(topic, "Ping") || StrEqual(topic, "Nonmember");
            CPrintToChat(client, "%s %T", CHAT_PREFIX,
                singleton ? "TAB_ChatBlockSet" : "TAB_ChatBlockAdd", client, g_sBlockHelpExamples[param2]);
            CPrintToChat(client, "%s %T", CHAT_PREFIX, "TAB_ChatBlockRemove", client, g_sBlockHelpRemove[param2]);
            if (g_sBlockHelpRemoveType[param2][0] != '\0')
            {
                CPrintToChat(client, "%s %T", CHAT_PREFIX, "TAB_ChatBlockRemoveType", client, g_sBlockHelpRemoveType[param2]);
            }
            if (StrEqual(topic, "Exception"))
            {
                CPrintToChat(client, "%s %T", CHAT_PREFIX, "TAB_ChatBlockExceptionPing", client);
            }
        }
    }
    else if (action == MenuAction_Cancel)
    {
        int client = param1;
        if (client > 0 && client <= MaxClients)
        {
            if (param2 == MenuCancel_ExitBack)
                ShowTabPanel(client);
            else
                g_bTabPanelOpen[client] = false;
        }
    }
    else if (action == MenuAction_End)
    {
        delete menu;
    }

    return 0;
}

public void ShowVotesMenu(int client, bool synchronize, int firstItem)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    if (synchronize)
    {
        SyncVotesMenuLocalValues(client);
    }

    Menu menu = new Menu(VotesMenuHandler);
    menu.SetTitle("%T", "TAB_MenuVotes", client);

    char preferenceLine[160];

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuVoteAfkBypass", g_bTabLocalVoteAfkBypass[client]);
    menu.AddItem("vote_afk_bypass", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuVoteRankBypass", g_bTabLocalVoteRankBypass[client]);
    menu.AddItem("vote_rank_bypass", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuVoteKickProtection", g_bTabLocalVoteKickProtection[client]);
    menu.AddItem("vote_kick_protection", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuVoteDifficultyProtection", g_bTabLocalVoteDifficultyProtection[client]);
    menu.AddItem("vote_difficulty_protection", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuVoteRestartProtection", g_bTabLocalVoteRestartProtection[client]);
    menu.AddItem("vote_restart_protection", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuVoteCampaignProtection", g_bTabLocalVoteCampaignProtection[client]);
    menu.AddItem("vote_campaign_protection", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuVoteLobbyProtection", g_bTabLocalVoteLobbyProtection[client]);
    menu.AddItem("vote_lobby_protection", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuVoteChapterProtection", g_bTabLocalVoteChapterProtection[client]);
    menu.AddItem("vote_chapter_protection", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuVoteAllTalkProtection", g_bTabLocalVoteAllTalkProtection[client]);
    menu.AddItem("vote_alltalk_protection", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuVoteMapProtection", g_bTabLocalVoteMapProtection[client]);
    menu.AddItem("vote_map_protection", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuVoteHardModeProtection", g_bTabLocalVoteHardModeProtection[client]);
    menu.AddItem("vote_hardmode_protection", preferenceLine);

    menu.ExitBackButton = true;
    menu.ExitButton = true;
    menu.DisplayAt(client, firstItem, 30);
    g_bTabPanelOpen[client] = true;
    if (!RBSPData_IsMember(client))
    {
        NotifyTabPreferenceToggleDenied(client);
    }
}

public void ShowTabShortcutsMenu(int client, bool synchronize)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    if (synchronize)
    {
        SyncTabShortcutsMenuLocalValues(client);
    }

    Menu menu = new Menu(TabShortcutsMenuHandler);
    menu.SetTitle("%T", "TAB_MenuShortcuts", client);

    char preferenceLine[128];

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuShortcutPlayers", g_bTabLocalShortcutPlayers[client]);
    menu.AddItem("shortcut_players", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuShortcutDrop", g_bTabLocalShortcutDrop[client]);
    menu.AddItem("shortcut_drop", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuShortcutShare", g_bTabLocalShortcutShare[client]);
    menu.AddItem("shortcut_share", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuShortcutCycle", g_bTabLocalShortcutCycle[client]);
    menu.AddItem("shortcut_cycle", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuShortcutDeposit", g_bTabLocalShortcutDeposit[client]);
    menu.AddItem("shortcut_deposit", preferenceLine);

    menu.ExitBackButton = true;
    menu.ExitButton = true;
    menu.Display(client, 30);
    g_bTabPanelOpen[client] = true;
    if (!RBSPData_IsMember(client))
    {
        NotifyTabPreferenceToggleDenied(client);
    }
}

public void ShowWeaponsMenu(int client, bool synchronize)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    if (synchronize)
    {
        SyncWeaponsMenuLocalValues(client);
    }

    Menu menu = new Menu(WeaponsMenuHandler);
    menu.SetTitle("%T", "TAB_MenuWeapons", client);

    char preferenceLine[128];

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuExtraLight", g_bTabLocalExtraLight[client]);
    menu.AddItem("extra_light", preferenceLine);

    char laserPhrase[64];
    if (StrEqual(g_sTabLocalLaserMode[client], LASER_MODE_REALISM, false))
    {
        strcopy(laserPhrase, sizeof(laserPhrase), "TAB_LaserModeRealism");
    }
    else if (StrEqual(g_sTabLocalLaserMode[client], LASER_MODE_ALWAYS, false))
    {
        strcopy(laserPhrase, sizeof(laserPhrase), "TAB_LaserModeAlways");
    }
    else
    {
        strcopy(laserPhrase, sizeof(laserPhrase), "TAB_MenuStateInvariantOff");
    }

    char laserValue[32];
    Format(laserValue, sizeof(laserValue), "%T", laserPhrase, client);
    Format(preferenceLine, sizeof(preferenceLine), "%T", "TAB_MenuLaser", client, laserValue);
    menu.AddItem("laser_mode", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuInfiniteAmmoSupply", g_bTabLocalAmmoPickup[client]);
    menu.AddItem("ammo_pickup", preferenceLine);

    char healSpeedValue[32];
    if (g_iTabLocalHealSpeedPercent[client] <= 0)
    {
        Format(healSpeedValue, sizeof(healSpeedValue), "%T", "TAB_MenuNumericOff", client);
    }
    else
    {
        Format(healSpeedValue, sizeof(healSpeedValue), "%T", "TAB_MenuPercentBonus", client, g_iTabLocalHealSpeedPercent[client]);
    }
    Format(preferenceLine, sizeof(preferenceLine), "%T", "TAB_MenuHealingSpeed", client, healSpeedValue);
    menu.AddItem(HEAL_SPEED_PREFERENCE_KEY, preferenceLine);

    char reloadSpeedValue[32];
    if (g_iTabLocalReloadSpeedPercent[client] <= 0)
    {
        Format(reloadSpeedValue, sizeof(reloadSpeedValue), "%T", "TAB_MenuNumericOff", client);
    }
    else
    {
        Format(reloadSpeedValue, sizeof(reloadSpeedValue), "%T", "TAB_MenuPercentBonus", client, g_iTabLocalReloadSpeedPercent[client]);
    }
    Format(preferenceLine, sizeof(preferenceLine), "%T", "TAB_MenuReloadSpeed", client, reloadSpeedValue);
    menu.AddItem("reload_speed", preferenceLine);

    char reloadDelayValue[32];
    if (g_iTabLocalAutoReloadDelay[client] <= 0)
    {
        Format(reloadDelayValue, sizeof(reloadDelayValue), "%T", "TAB_MenuNumericOff", client);
    }
    else
    {
        Format(reloadDelayValue, sizeof(reloadDelayValue), "%T", "TAB_MenuSeconds", client, g_iTabLocalAutoReloadDelay[client]);
    }
    Format(preferenceLine, sizeof(preferenceLine), "%T", "TAB_MenuAutoReload", client, reloadDelayValue);
    menu.AddItem("auto_reload_delay", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuBreakWalls", g_bTabLocalBreakWalls[client]);
    menu.AddItem("break_walls", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuSniperPenetration", g_bTabLocalSniperPenetration[client]);
    menu.AddItem("sniper_penetration", preferenceLine);

    // Eight options + Back + Exit fit on a single radio-menu page.
    menu.Pagination = MENU_NO_PAGINATION;
    Format(preferenceLine, sizeof(preferenceLine), "%T", "TAB_MenuWeaponsBack", client);
    menu.AddItem("weapons_back", preferenceLine);
    menu.ExitButton = true;
    menu.Display(client, 30);
    g_bTabPanelOpen[client] = true;
    if (!RBSPData_IsMember(client))
    {
        NotifyTabPreferenceToggleDenied(client);
    }
}


public void ShowIncapMenu(int client, bool synchronize, int firstItem)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    if (synchronize)
    {
        SyncIncapMenuLocalValues(client);
    }

    Menu menu = new Menu(IncapMenuHandler);
    menu.SetTitle("%T", "TAB_MenuIncap", client);

    char preferenceLine[128];

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuIncapAutoRevive", g_bTabLocalIncapAutoRevive[client]);
    menu.AddItem("incap_auto_revive", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuSecureIncap", g_bTabLocalBotsSecureIncap[client]);
    menu.AddItem("bots_secure_incap", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuIncapCrawl", g_bTabLocalIncapCrawl[client]);
    menu.AddItem("incap_crawl", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuIncapAction", g_bTabLocalIncapAction[client]);
    menu.AddItem("incap_action", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuIncapBot", g_bTabLocalIncapBot[client]);
    menu.AddItem("incap_bot", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuFasterReaction", g_bTabLocalBotsFasterReaction[client]);
    menu.AddItem("bots_faster_reaction", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuSecureRevive", g_bTabLocalBotsSecureRevive[client]);
    menu.AddItem("bots_secure_revive", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuSecureStagger", g_bTabLocalBotsSecureStagger[client]);
    menu.AddItem("bots_secure_stagger", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuBotRescue", g_bTabLocalIncapBotRescue[client]);
    menu.AddItem("incap_bot_rescue", preferenceLine);

    menu.ExitBackButton = true;
    menu.ExitButton = true;
    menu.DisplayAt(client, firstItem, 30);
    g_bTabPanelOpen[client] = true;
    if (!RBSPData_IsMember(client))
    {
        NotifyTabPreferenceToggleDenied(client);
    }
}

public void ShowNotificationsMenu(int client, bool synchronize, int firstItem)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    if (synchronize)
    {
        SyncNotificationsMenuLocalValues(client);
    }

    Menu menu = new Menu(NotificationsMenuHandler);
    menu.SetTitle("%T", "TAB_MenuNotifications", client);

    char preferenceLine[128];

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuNotifyChatSound", g_bTabLocalNotifyChatSound[client]);
    menu.AddItem("notify_chat_sound", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuNotifyFriendlyFire", g_bTabLocalNotifyFriendlyFire[client]);
    menu.AddItem("notify_friendly_fire", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuNotifyItemUse", g_bTabLocalNotifyItemUse[client]);
    menu.AddItem("notify_item_use", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuNotifyTeamSupport", g_bTabLocalNotifyTeamSupport[client]);
    menu.AddItem("notify_team_support", preferenceLine);

    char zombieKillModePhrase[64];
    char zombieKillMode[32];
    GetZombieKillNotificationModePhraseKey(
        g_sTabLocalNotifyZombieKillMode[client],
        zombieKillModePhrase,
        sizeof(zombieKillModePhrase)
    );
    Format(zombieKillMode, sizeof(zombieKillMode), "%T", zombieKillModePhrase, client);
    Format(preferenceLine, sizeof(preferenceLine), "%T",
        "TAB_MenuNotifyZombieKill", client, zombieKillMode);
    menu.AddItem("notify_zombie_kill", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuNotifyMapEvents", g_bTabLocalNotifyMapEvents[client]);
    menu.AddItem("notify_map_events", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuNotifyPlayerJoin", g_bTabLocalNotifyPlayerJoin[client]);
    menu.AddItem("notify_player_join", preferenceLine);

    menu.ExitBackButton = true;
    menu.ExitButton = true;
    menu.DisplayAt(client, firstItem, 30);
    g_bTabPanelOpen[client] = true;
    if (!RBSPData_IsMember(client))
    {
        NotifyTabPreferenceToggleDenied(client);
    }
}

void FormatRagdollMenuOption(char[] line, int maxlen, int client, const char[] phrase, int percent)
{
    char value[32];
    if (percent == 0)
    {
        Format(value, sizeof(value), "%T", "TAB_MenuNumericOff", client);
    }
    else
    {
        FormatEx(value, sizeof(value), "%d%%", percent);
    }
    Format(line, maxlen, "%T", phrase, client, value);
}

public void ShowRagdollMenu(int client, bool synchronize)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    if (synchronize)
    {
        SyncRagdollMenuLocalValues(client);
    }

    Menu menu = new Menu(RagdollMenuHandler);
    menu.SetTitle("%T", "TAB_MenuRagdoll", client);

    char preferenceLine[128];
    FormatRagdollMenuOption(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuRagdollCommonForce", g_iTabLocalRagdollCommonForcePercent[client]);
    menu.AddItem(RAGDOLL_COMMON_FORCE_PREFERENCE_KEY, preferenceLine);

    FormatRagdollMenuOption(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuRagdollSpecialForce", g_iTabLocalRagdollSpecialForcePercent[client]);
    menu.AddItem(RAGDOLL_SPECIAL_FORCE_PREFERENCE_KEY, preferenceLine);

    char modeName[96];
    if (StrEqual(g_sTabLocalRagdollCommonGibMode[client], RAGDOLL_GIB_MODE_ALWAYS))
        Format(modeName, sizeof(modeName), "%T", "TAB_RagdollGibAlways", client);
    else if (StrEqual(g_sTabLocalRagdollCommonGibMode[client], RAGDOLL_GIB_MODE_FULL))
        Format(modeName, sizeof(modeName), "%T", "TAB_RagdollGibFull", client);
    else
        Format(modeName, sizeof(modeName), "%T", "TAB_RagdollGibOff", client);

    Format(preferenceLine, sizeof(preferenceLine), "%T",
        "TAB_MenuRagdollCommonGib", client, modeName);
    menu.AddItem(RAGDOLL_COMMON_GIB_PREFERENCE_KEY, preferenceLine);

    menu.ExitBackButton = true;
    menu.ExitButton = true;
    menu.Display(client, 30);
    g_bTabPanelOpen[client] = true;
    if (!RBSPData_IsMember(client))
    {
        NotifyTabPreferenceToggleDenied(client);
    }
}

public void ShowAfterHoursMenu(int client, bool synchronize)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    if (synchronize)
    {
        SyncAfterHoursMenuLocalValues(client);
    }

    Menu menu = new Menu(AfterHoursMenuHandler);

    char serverTime[8];
    GetServerTimeHHMM(serverTime, sizeof(serverTime));
    menu.SetTitle("%T", "TAB_MenuAfterHours", client, serverTime);

    char preferenceLine[128];
    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuAfterHoursNoInvisibleWalls", g_bTabLocalAfterHoursNoInvisibleWalls[client], true);
    menu.AddItem(AFTERHOURS_NO_INVISIBLE_WALLS_PREFERENCE_KEY, preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuAfterHoursUnlimitedJump", g_bTabLocalAfterHoursUnlimitedJump[client], true);
    menu.AddItem("afterhours_unlimited_jump", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuAfterHoursLedgeProtection", g_bTabLocalAfterHoursLedgeProtection[client], true);
    menu.AddItem(AFTERHOURS_LEDGE_PROTECTION_PREFERENCE_KEY, preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuAfterHoursFallDamageImmunity", g_bTabLocalAfterHoursNoFallDamage[client], true);
    menu.AddItem("afterhours_no_fall_damage", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuAfterHoursSuperBhop", g_bTabLocalAfterHoursSuperBhop[client]);
    menu.AddItem("afterhours_super_bhop", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuAfterHoursRespawn", g_bTabLocalAfterHoursRespawn[client], true);
    menu.AddItem(AFTERHOURS_RESPAWN_PREFERENCE_KEY, preferenceLine);

    menu.ExitBackButton = true;
    menu.ExitButton = true;
    menu.Display(client, 30);
    g_bTabPanelOpen[client] = true;
    if (!RBSPData_IsMember(client))
    {
        NotifyTabPreferenceToggleDenied(client);
    }
}

public void ShowVocalizeMenu(int client, bool synchronize, int firstItem)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    if (synchronize)
    {
        SyncVocalizeMenuLocalValues(client);
    }

    Menu menu = new Menu(VocalizeMenuHandler);
    menu.SetTitle("%T", "TAB_MenuVocalize", client);

    char preferenceLine[128];

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuVocalizeEnabled", g_bTabLocalVocalizeEnabled[client], true);
    menu.AddItem("vocalize_enabled", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuVocalizeChat", g_bTabLocalVocalizeChat[client], true);
    menu.AddItem("vocalize_chat", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuGlowAndMark", g_bTabLocalGlowAndMark[client], true);
    menu.AddItem("glow_and_mark", preferenceLine);

    char glowTimeValue[32];
    if (g_iTabLocalGlowTimeMinutes[client] <= 0)
    {
        Format(glowTimeValue, sizeof(glowTimeValue), "%T", "TAB_GlowTimeOff", client);
    }
    else
    {
        Format(glowTimeValue, sizeof(glowTimeValue), "%T",
            "TAB_GlowTimeMinutes", client, g_iTabLocalGlowTimeMinutes[client]);
    }
    Format(preferenceLine, sizeof(preferenceLine), "%T",
        "TAB_MenuGlowTime", client, glowTimeValue);
    menu.AddItem("glow_time", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuHpHint", g_bTabLocalHpHint[client], true);
    menu.AddItem("hp_hint", preferenceLine);

    char colorPhrase[64];
    char colorName[32];
    GetGlowColorPhraseKey(g_sTabLocalGlowColor[client], colorPhrase, sizeof(colorPhrase));
    Format(colorName, sizeof(colorName), "%T", colorPhrase, client);
    Format(preferenceLine, sizeof(preferenceLine), "%T",
        "TAB_MenuGlowColor", client, colorName);
    menu.AddItem("glow_color", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuVocalizeParrot", g_bTabLocalVocalizeParrot[client], true);
    menu.AddItem("vocalize_parrot", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuVocalizeCommands", g_bTabLocalVocalizeCommands[client], true);
    menu.AddItem("vocalize_commands", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuMarkCommands", g_bTabLocalMarkCommands[client], true);
    menu.AddItem("mark_commands", preferenceLine);
    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuAutoMark", g_bTabLocalAutoMark[client], true);
    menu.AddItem("automark", preferenceLine);
    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuScanItems", g_bTabLocalScanItems[client], true);
    menu.AddItem("scan_items", preferenceLine);

    menu.ExitBackButton = true;
    menu.ExitButton = true;
    menu.DisplayAt(client, firstItem, 30);
    g_bTabPanelOpen[client] = true;
    if (!RBSPData_IsMember(client))
    {
        NotifyTabPreferenceToggleDenied(client);
    }
}


public void ShowFriendlyFireMenu(int client, bool synchronize, int firstItem)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    if (synchronize)
    {
        SyncFriendlyFireMenuLocalValues(client);
    }

    Menu menu = new Menu(FriendlyFireMenuHandler);
    menu.SetTitle("%T", "TAB_MenuFriendlyFire", client);

    char preferenceLine[128];
    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuFFReflectNonMember", g_bTabLocalFriendlyFireReflectNonMember[client], true);
    menu.AddItem("ff_reflect_non_member", preferenceLine);

    char modePhrase[64];
    char modeName[32];
    GetFriendlyFireModePhraseKey(
        g_sTabLocalFriendlyFireIncapFire[client], modePhrase, sizeof(modePhrase));
    Format(modeName, sizeof(modeName), "%T", modePhrase, client);
    Format(preferenceLine, sizeof(preferenceLine), "%T",
        "TAB_MenuFFIncapFire", client, modeName);
    menu.AddItem("ff_incap_fire", preferenceLine);

    GetFriendlyFireModePhraseKey(
        g_sTabLocalFriendlyFireBulletMode[client], modePhrase, sizeof(modePhrase));
    Format(modeName, sizeof(modeName), "%T", modePhrase, client);
    Format(preferenceLine, sizeof(preferenceLine), "%T",
        "TAB_MenuFFBullet", client, modeName);
    menu.AddItem("ff_bullet_mode", preferenceLine);

    GetFriendlyFireModePhraseKey(
        g_sTabLocalFriendlyFireMeleeMode[client], modePhrase, sizeof(modePhrase));
    Format(modeName, sizeof(modeName), "%T", modePhrase, client);
    Format(preferenceLine, sizeof(preferenceLine), "%T",
        "TAB_MenuFFMelee", client, modeName);
    menu.AddItem("ff_melee_mode", preferenceLine);

    GetFriendlyFireModePhraseKey(
        g_sTabLocalFriendlyFireExplosiveMode[client], modePhrase, sizeof(modePhrase));
    Format(modeName, sizeof(modeName), "%T", modePhrase, client);
    Format(preferenceLine, sizeof(preferenceLine), "%T",
        "TAB_MenuFFExplosive", client, modeName);
    menu.AddItem("ff_explosive_mode", preferenceLine);

    GetFriendlyFireModePhraseKey(
        g_sTabLocalFriendlyFireFireMode[client], modePhrase, sizeof(modePhrase));
    Format(modeName, sizeof(modeName), "%T", modePhrase, client);
    Format(preferenceLine, sizeof(preferenceLine), "%T",
        "TAB_MenuFFFire", client, modeName);
    menu.AddItem("ff_fire_mode", preferenceLine);

    menu.ExitBackButton = true;
    menu.ExitButton = true;
    menu.DisplayAt(client, firstItem, 30);
    g_bTabPanelOpen[client] = true;
    if (!RBSPData_IsMember(client))
    {
        NotifyTabPreferenceToggleDenied(client);
    }
}

public int FriendlyFireMenuHandler(Menu menu, MenuAction action, int param1, int param2)
{
    if (action == MenuAction_Select)
    {
        int client = param1;
        if (!IsHumanClient(client))
        {
            return 0;
        }

        int firstItem = GetMenuSelectionPosition();
        if (!RBSPData_IsMember(client))
        {
            ResetTabMenuLocalValuesForNonMember(client);
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            ShowFriendlyFireMenu(client, false, firstItem);
            return 0;
        }

        char info[40];
        char hintPhrase[64];
        menu.GetItem(param2, info, sizeof(info));
        hintPhrase[0] = '\0';

        if (StrEqual(info, "ff_reflect_non_member"))
        {
            g_bTabLocalFriendlyFireReflectNonMember[client] =
                !g_bTabLocalFriendlyFireReflectNonMember[client];
            if (g_bTabLocalFriendlyFireReflectNonMember[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintFFReflectNonMemberOn");
            }
        }
        else if (StrEqual(info, "ff_incap_fire"))
        {
            if (StrEqual(g_sTabLocalFriendlyFireIncapFire[client], FF_MODE_OFF, false))
            {
                strcopy(g_sTabLocalFriendlyFireIncapFire[client],
                    sizeof(g_sTabLocalFriendlyFireIncapFire[]), FF_MODE_NULLIFY);
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintFFIncapFireNullify");
            }
            else
            {
                strcopy(g_sTabLocalFriendlyFireIncapFire[client],
                    sizeof(g_sTabLocalFriendlyFireIncapFire[]), FF_MODE_OFF);
            }
        }
        else if (StrEqual(info, "ff_bullet_mode"))
        {
            CycleFriendlyFireMode(
                g_sTabLocalFriendlyFireBulletMode[client],
                sizeof(g_sTabLocalFriendlyFireBulletMode[]),
                false
            );
            if (StrEqual(g_sTabLocalFriendlyFireBulletMode[client], FF_MODE_GRACE, false))
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintFFBulletGrace");
            else if (StrEqual(g_sTabLocalFriendlyFireBulletMode[client], FF_MODE_NULLIFY, false))
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintFFBulletNullify");
        }
        else if (StrEqual(info, "ff_melee_mode"))
        {
            CycleFriendlyFireMode(
                g_sTabLocalFriendlyFireMeleeMode[client],
                sizeof(g_sTabLocalFriendlyFireMeleeMode[]),
                false
            );
            if (StrEqual(g_sTabLocalFriendlyFireMeleeMode[client], FF_MODE_GRACE, false))
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintFFMeleeGrace");
            else if (StrEqual(g_sTabLocalFriendlyFireMeleeMode[client], FF_MODE_NULLIFY, false))
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintFFMeleeNullify");
        }
        else if (StrEqual(info, "ff_explosive_mode"))
        {
            CycleFriendlyFireMode(
                g_sTabLocalFriendlyFireExplosiveMode[client],
                sizeof(g_sTabLocalFriendlyFireExplosiveMode[]),
                false
            );
            if (StrEqual(g_sTabLocalFriendlyFireExplosiveMode[client], FF_MODE_GRACE, false))
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintFFExplosiveGrace");
            else if (StrEqual(g_sTabLocalFriendlyFireExplosiveMode[client], FF_MODE_NULLIFY, false))
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintFFExplosiveNullify");
        }
        else if (StrEqual(info, "ff_fire_mode"))
        {
            CycleFriendlyFireMode(
                g_sTabLocalFriendlyFireFireMode[client],
                sizeof(g_sTabLocalFriendlyFireFireMode[]),
                true
            );
            if (StrEqual(g_sTabLocalFriendlyFireFireMode[client], FF_MODE_HEAT, false))
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintFFFireHeat");
            else if (StrEqual(g_sTabLocalFriendlyFireFireMode[client], FF_MODE_NULLIFY, false))
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintFFFireNullify");
        }
        else
        {
            return 0;
        }

        ShowFriendlyFireMenu(client, false, firstItem);

        if (hintPhrase[0] != '\0')
        {
            PrintHintText(client, "%T", hintPhrase, client);
        }

        if (!RBSPData_IsMember(client))
        {
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            return 0;
        }

        if (StrEqual(info, "ff_reflect_non_member"))
            SetTabPreferenceValue(client, FF_REFLECT_NON_MEMBER_PREFERENCE_KEY,
                g_bTabLocalFriendlyFireReflectNonMember[client] ? "1" : "0");
        else if (StrEqual(info, "ff_incap_fire"))
            SetTabPreferenceValue(client, FF_INCAP_FIRE_PREFERENCE_KEY,
                g_sTabLocalFriendlyFireIncapFire[client]);
        else if (StrEqual(info, "ff_bullet_mode"))
            SetTabPreferenceValue(client, FF_BULLET_MODE_PREFERENCE_KEY,
                g_sTabLocalFriendlyFireBulletMode[client]);
        else if (StrEqual(info, "ff_melee_mode"))
            SetTabPreferenceValue(client, FF_MELEE_MODE_PREFERENCE_KEY,
                g_sTabLocalFriendlyFireMeleeMode[client]);
        else if (StrEqual(info, "ff_explosive_mode"))
            SetTabPreferenceValue(client, FF_EXPLOSIVE_MODE_PREFERENCE_KEY,
                g_sTabLocalFriendlyFireExplosiveMode[client]);
        else if (StrEqual(info, "ff_fire_mode"))
            SetTabPreferenceValue(client, FF_FIRE_MODE_PREFERENCE_KEY,
                g_sTabLocalFriendlyFireFireMode[client]);
    }
    else if (action == MenuAction_Cancel)
    {
        int client = param1;
        if (client > 0 && client <= MaxClients)
        {
            if (param2 == MenuCancel_ExitBack)
                ShowTabPanel(client);
            else
                g_bTabPanelOpen[client] = false;
        }
    }
    else if (action == MenuAction_End)
    {
        delete menu;
    }

    return 0;
}

public void ShowSpraysMenu(int client, bool synchronize)
{
    if (!IsHumanClient(client))
    {
        return;
    }

    if (synchronize)
    {
        SyncSpraysMenuLocalValues(client);
    }

    Menu menu = new Menu(SpraysMenuHandler);
    menu.SetTitle("%T", "TAB_MenuSprays", client);

    char preferenceLine[128];

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuSprayEnabled", g_bTabLocalSprayEnabled[client], true);
    menu.AddItem("spray_enabled", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuSpraySpam", g_bTabLocalSpraySpam[client], true);
    menu.AddItem("spray_spam", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuSprayKeep", g_bTabLocalSprayKeep[client], true);
    menu.AddItem("spray_keep", preferenceLine);

    FormatTabMenuToggle(preferenceLine, sizeof(preferenceLine), client,
        "TAB_MenuSprayMark", g_bTabLocalSprayMark[client], true);
    menu.AddItem("spray_mark", preferenceLine);

    menu.ExitBackButton = true;
    menu.ExitButton = true;
    menu.Display(client, 30);
    g_bTabPanelOpen[client] = true;
    if (!RBSPData_IsMember(client))
    {
        NotifyTabPreferenceToggleDenied(client);
    }
}

public int SpraysMenuHandler(Menu menu, MenuAction action, int param1, int param2)
{
    if (action == MenuAction_Select)
    {
        int client = param1;
        if (!IsHumanClient(client))
        {
            return 0;
        }

        if (!RBSPData_IsMember(client))
        {
            ResetTabMenuLocalValuesForNonMember(client);
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            ShowSpraysMenu(client, false);
            return 0;
        }

        char info[48];
        char hintPhrase[64];
        menu.GetItem(param2, info, sizeof(info));
        hintPhrase[0] = '\0';

        if (StrEqual(info, "spray_enabled"))
        {
            g_bTabLocalSprayEnabled[client] = !g_bTabLocalSprayEnabled[client];
            if (g_bTabLocalSprayEnabled[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintSprayEnabledOn");
        }
        else if (StrEqual(info, "spray_spam"))
        {
            g_bTabLocalSpraySpam[client] = !g_bTabLocalSpraySpam[client];
            if (g_bTabLocalSpraySpam[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintSpraySpamOn");
        }
        else if (StrEqual(info, "spray_keep"))
        {
            g_bTabLocalSprayKeep[client] = !g_bTabLocalSprayKeep[client];
            if (g_bTabLocalSprayKeep[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintSprayKeepOn");
        }
        else if (StrEqual(info, "spray_mark"))
        {
            g_bTabLocalSprayMark[client] = !g_bTabLocalSprayMark[client];
            if (g_bTabLocalSprayMark[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintSprayMarkOn");
        }
        else
        {
            return 0;
        }

        // Members may change these settings; nonmembers are denied before this point.
        ShowSpraysMenu(client, false);

        // Activation hints are intentionally silent when an option is disabled.
        if (hintPhrase[0] != '\0')
            PrintHintText(client, "%T", hintPhrase, client);

        if (!RBSPData_IsMember(client))
        {
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            return 0;
        }

        if (StrEqual(info, "spray_enabled"))
            SetBooleanTabPreference(client, SPRAY_ENABLED_PREFERENCE_KEY,
                g_hSprayEnabledCookie, g_bSprayEnabledPreferenceLoadResolved[client],
                g_bTabLocalSprayEnabled[client]);
        else if (StrEqual(info, "spray_spam"))
            SetBooleanTabPreference(client, SPRAY_SPAM_PREFERENCE_KEY,
                g_hSpraySpamCookie, g_bSpraySpamPreferenceLoadResolved[client],
                g_bTabLocalSpraySpam[client]);
        else if (StrEqual(info, "spray_keep"))
            SetBooleanTabPreference(client, SPRAY_KEEP_PREFERENCE_KEY,
                g_hSprayKeepCookie, g_bSprayKeepPreferenceLoadResolved[client],
                g_bTabLocalSprayKeep[client]);
        else if (StrEqual(info, "spray_mark"))
            SetBooleanTabPreference(client, SPRAY_MARK_PREFERENCE_KEY,
                g_hSprayMarkCookie, g_bSprayMarkPreferenceLoadResolved[client],
                g_bTabLocalSprayMark[client]);
    }
    else if (action == MenuAction_Cancel)
    {
        int client = param1;
        if (client > 0 && client <= MaxClients)
        {
            if (param2 == MenuCancel_ExitBack)
                ShowTabPanel(client);
            else
                g_bTabPanelOpen[client] = false;
        }
    }
    else if (action == MenuAction_End)
    {
        delete menu;
    }

    return 0;
}

public int AfterHoursMenuHandler(Menu menu, MenuAction action, int param1, int param2)
{
    if (action == MenuAction_Select)
    {
        int client = param1;
        if (!IsHumanClient(client))
        {
            return 0;
        }

        if (!RBSPData_IsMember(client))
        {
            ResetTabMenuLocalValuesForNonMember(client);
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            ShowAfterHoursMenu(client, false);
            return 0;
        }

        char info[48];
        char hintPhrase[64];
        menu.GetItem(param2, info, sizeof(info));
        hintPhrase[0] = '\0';

        if (StrEqual(info, AFTERHOURS_NO_INVISIBLE_WALLS_PREFERENCE_KEY))
        {
            g_bTabLocalAfterHoursNoInvisibleWalls[client] = !g_bTabLocalAfterHoursNoInvisibleWalls[client];
            if (g_bTabLocalAfterHoursNoInvisibleWalls[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintAfterHoursNoInvisibleWallsOn");
        }
        else if (StrEqual(info, "afterhours_unlimited_jump"))
        {
            g_bTabLocalAfterHoursUnlimitedJump[client] = !g_bTabLocalAfterHoursUnlimitedJump[client];
            if (g_bTabLocalAfterHoursUnlimitedJump[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintAfterHoursUnlimitedJumpOn");
        }
        else if (StrEqual(info, AFTERHOURS_LEDGE_PROTECTION_PREFERENCE_KEY))
        {
            g_bTabLocalAfterHoursLedgeProtection[client] = !g_bTabLocalAfterHoursLedgeProtection[client];
            if (g_bTabLocalAfterHoursLedgeProtection[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintAfterHoursLedgeProtectionOn");
        }
        else if (StrEqual(info, "afterhours_no_fall_damage"))
        {
            g_bTabLocalAfterHoursNoFallDamage[client] = !g_bTabLocalAfterHoursNoFallDamage[client];
            if (g_bTabLocalAfterHoursNoFallDamage[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintAfterHoursFallDamageImmunityOn");
        }
        else if (StrEqual(info, "afterhours_super_bhop"))
        {
            g_bTabLocalAfterHoursSuperBhop[client] = !g_bTabLocalAfterHoursSuperBhop[client];
            if (g_bTabLocalAfterHoursSuperBhop[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintAfterHoursSuperBhopOn");
        }
        else if (StrEqual(info, AFTERHOURS_RESPAWN_PREFERENCE_KEY))
        {
            g_bTabLocalAfterHoursRespawn[client] = !g_bTabLocalAfterHoursRespawn[client];
            if (g_bTabLocalAfterHoursRespawn[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintAfterHoursRespawnOn");
        }
        else
        {
            return 0;
        }

        // Members may change these settings; nonmembers are denied before this point.
        ShowAfterHoursMenu(client, false);

        if (hintPhrase[0] != '\0')
            PrintHintText(client, "%T", hintPhrase, client);

        if (!RBSPData_IsMember(client))
        {
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            return 0;
        }

        if (StrEqual(info, AFTERHOURS_NO_INVISIBLE_WALLS_PREFERENCE_KEY))
            SetBooleanTabPreference(client, AFTERHOURS_NO_INVISIBLE_WALLS_PREFERENCE_KEY,
                g_hAfterHoursNoInvisibleWallsCookie,
                g_bAfterHoursNoInvisibleWallsPreferenceLoadResolved[client],
                g_bTabLocalAfterHoursNoInvisibleWalls[client]);
        else if (StrEqual(info, "afterhours_unlimited_jump"))
            SetBooleanTabPreference(client, AFTERHOURS_UNLIMITED_JUMP_PREFERENCE_KEY,
                g_hAfterHoursUnlimitedJumpCookie,
                g_bAfterHoursUnlimitedJumpPreferenceLoadResolved[client],
                g_bTabLocalAfterHoursUnlimitedJump[client]);
        else if (StrEqual(info, AFTERHOURS_LEDGE_PROTECTION_PREFERENCE_KEY))
            SetBooleanTabPreference(client, AFTERHOURS_LEDGE_PROTECTION_PREFERENCE_KEY,
                g_hAfterHoursLedgeProtectionCookie,
                g_bAfterHoursLedgeProtectionPreferenceLoadResolved[client],
                g_bTabLocalAfterHoursLedgeProtection[client]);
        else if (StrEqual(info, "afterhours_no_fall_damage"))
            SetBooleanTabPreference(client, AFTERHOURS_NO_FALL_DAMAGE_PREFERENCE_KEY,
                g_hAfterHoursNoFallDamageCookie,
                g_bAfterHoursNoFallDamagePreferenceLoadResolved[client],
                g_bTabLocalAfterHoursNoFallDamage[client]);
        else if (StrEqual(info, "afterhours_super_bhop"))
            SetBooleanTabPreference(client, AFTERHOURS_SUPER_BHOP_PREFERENCE_KEY,
                g_hAfterHoursSuperBhopCookie,
                g_bAfterHoursSuperBhopPreferenceLoadResolved[client],
                g_bTabLocalAfterHoursSuperBhop[client]);
        else if (StrEqual(info, AFTERHOURS_RESPAWN_PREFERENCE_KEY))
            SetBooleanTabPreference(client, AFTERHOURS_RESPAWN_PREFERENCE_KEY,
                g_hAfterHoursRespawnCookie,
                g_bAfterHoursRespawnPreferenceLoadResolved[client],
                g_bTabLocalAfterHoursRespawn[client]);
    }
    else if (action == MenuAction_Cancel)
    {
        int client = param1;
        if (client > 0 && client <= MaxClients)
        {
            if (param2 == MenuCancel_ExitBack)
                ShowTabPanel(client);
            else
                g_bTabPanelOpen[client] = false;
        }
    }
    else if (action == MenuAction_End)
    {
        delete menu;
    }

    return 0;
}

public int VocalizeMenuHandler(Menu menu, MenuAction action, int param1, int param2)
{
    if (action == MenuAction_Select)
    {
        int client = param1;
        if (!IsHumanClient(client))
        {
            return 0;
        }

        int firstItem = GetMenuSelectionPosition();
        if (!RBSPData_IsMember(client))
        {
            ResetTabMenuLocalValuesForNonMember(client);
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            ShowVocalizeMenu(client, false, firstItem);
            return 0;
        }


        char info[32];
        char hintPhrase[64];
        char hintColorName[32];
        bool hintHasColorArgument = false;
        bool hintHasGlowTimeArgument = false;
        int hintGlowTimeMinutes = 0;
        menu.GetItem(param2, info, sizeof(info));
        hintPhrase[0] = '\0';
        hintColorName[0] = '\0';

        if (StrEqual(info, "vocalize_enabled"))
        {
            g_bTabLocalVocalizeEnabled[client] = !g_bTabLocalVocalizeEnabled[client];
            if (g_bTabLocalVocalizeEnabled[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintVocalizeEnabledOn");
            }
        }
        else if (StrEqual(info, "vocalize_chat"))
        {
            g_bTabLocalVocalizeChat[client] = !g_bTabLocalVocalizeChat[client];
            if (g_bTabLocalVocalizeChat[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintVocalizeChatOn");
            }
        }
        else if (StrEqual(info, "glow_and_mark"))
        {
            g_bTabLocalGlowAndMark[client] = !g_bTabLocalGlowAndMark[client];
            if (g_bTabLocalGlowAndMark[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintGlowAndMarkOn");
            }
        }
        else if (StrEqual(info, "glow_time"))
        {
            // Cycle down from 10 minutes to 0 (OFF), then wrap to 10.
            if (g_iTabLocalGlowTimeMinutes[client] <= 0)
            {
                g_iTabLocalGlowTimeMinutes[client] = GLOW_TIME_MAX_MINUTES;
            }
            else
            {
                g_iTabLocalGlowTimeMinutes[client]--;
            }

            if (g_iTabLocalGlowTimeMinutes[client] > 0)
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintGlowTimeOn");
                hintHasGlowTimeArgument = true;
                hintGlowTimeMinutes = g_iTabLocalGlowTimeMinutes[client];
            }
        }
        else if (StrEqual(info, "hp_hint"))
        {
            g_bTabLocalHpHint[client] = !g_bTabLocalHpHint[client];
            if (g_bTabLocalHpHint[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintHpHintOn");
            }
        }
        else if (StrEqual(info, "glow_color"))
        {
            CycleGlowColor(g_sTabLocalGlowColor[client], sizeof(g_sTabLocalGlowColor[]));

            char colorPhrase[64];
            GetGlowColorPhraseKey(
                g_sTabLocalGlowColor[client],
                colorPhrase,
                sizeof(colorPhrase)
            );
            Format(hintColorName, sizeof(hintColorName), "%T", colorPhrase, client);
            strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintGlowColor");
            hintHasColorArgument = true;
        }
        else if (StrEqual(info, "vocalize_parrot"))
        {
            g_bTabLocalVocalizeParrot[client] = !g_bTabLocalVocalizeParrot[client];
            if (g_bTabLocalVocalizeParrot[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintVocalizeParrotOn");
            }
        }
        else if (StrEqual(info, "vocalize_commands"))
        {
            g_bTabLocalVocalizeCommands[client] = !g_bTabLocalVocalizeCommands[client];
            if (g_bTabLocalVocalizeCommands[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintVocalizeCommandsOn");
            }
        }
        else if (StrEqual(info, "mark_commands"))
        {
            g_bTabLocalMarkCommands[client] = !g_bTabLocalMarkCommands[client];
            if (g_bTabLocalMarkCommands[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintMarkCommandsOn");
            }
        }
        else if (StrEqual(info, "automark"))
        {
            g_bTabLocalAutoMark[client] = !g_bTabLocalAutoMark[client];
            if (g_bTabLocalAutoMark[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintAutoMarkOn");
            }
        }
        else if (StrEqual(info, "scan_items"))
        {
            g_bTabLocalScanItems[client] = !g_bTabLocalScanItems[client];
            if (g_bTabLocalScanItems[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintScanItemsOn");
            }
        }
        else
        {
            return 0;
        }

        // Nonmembers are denied before changing local values; members refresh the menu.
        ShowVocalizeMenu(client, false, firstItem);

        if (hintPhrase[0] != '\0')
        {
            if (hintHasColorArgument)
            {
                PrintHintText(client, "%T", hintPhrase, client, hintColorName);
            }
            else if (hintHasGlowTimeArgument)
            {
                PrintHintText(client, "%T", hintPhrase, client, hintGlowTimeMinutes);
            }
            else
            {
                PrintHintText(client, "%T", hintPhrase, client);
            }
        }

        if (!RBSPData_IsMember(client))
        {
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            return 0;
        }

        if (StrEqual(info, "vocalize_enabled"))
            SetBooleanTabPreference(client, VOCALIZE_ENABLED_PREFERENCE_KEY,
                g_hVocalizeEnabledCookie, g_bVocalizeEnabledPreferenceLoadResolved[client],
                g_bTabLocalVocalizeEnabled[client]);
        else if (StrEqual(info, "vocalize_chat"))
            SetBooleanTabPreference(client, VOCALIZE_CHAT_PREFERENCE_KEY,
                g_hVocalizeChatCookie, g_bVocalizeChatPreferenceLoadResolved[client],
                g_bTabLocalVocalizeChat[client]);
        else if (StrEqual(info, "glow_and_mark"))
            SetGlowAndMarkPreference(client, g_bTabLocalGlowAndMark[client]);
        else if (StrEqual(info, "glow_time"))
            SetGlowTimePreference(client, g_iTabLocalGlowTimeMinutes[client]);
        else if (StrEqual(info, "hp_hint"))
            SetBooleanTabPreference(client, HP_HINT_PREFERENCE_KEY,
                g_hHpHintCookie, g_bHpHintPreferenceLoadResolved[client],
                g_bTabLocalHpHint[client]);
        else if (StrEqual(info, "glow_color"))
            SetGlowColorPreference(client, g_sTabLocalGlowColor[client]);
        else if (StrEqual(info, "vocalize_parrot"))
            SetBooleanTabPreference(client, VOCALIZE_PARROT_PREFERENCE_KEY,
                g_hVocalizeParrotCookie, g_bVocalizeParrotPreferenceLoadResolved[client],
                g_bTabLocalVocalizeParrot[client]);
        else if (StrEqual(info, "vocalize_commands"))
            SetBooleanTabPreference(client, VOCALIZE_COMMANDS_PREFERENCE_KEY,
                g_hVocalizeCommandsCookie, g_bVocalizeCommandsPreferenceLoadResolved[client],
                g_bTabLocalVocalizeCommands[client]);
        else if (StrEqual(info, "mark_commands"))
            SetBooleanTabPreference(client, MARK_COMMANDS_PREFERENCE_KEY,
                g_hMarkCommandsCookie, g_bMarkCommandsPreferenceLoadResolved[client],
                g_bTabLocalMarkCommands[client]);
        else if (StrEqual(info, "automark"))
            SetBooleanTabPreference(client, AUTOMARK_PREFERENCE_KEY,
                g_hAutoMarkCookie, g_bAutoMarkPreferenceLoadResolved[client],
                g_bTabLocalAutoMark[client]);
        else if (StrEqual(info, "scan_items"))
            SetBooleanTabPreference(client, SCAN_ITEMS_PREFERENCE_KEY,
                g_hScanItemsCookie, g_bScanItemsPreferenceLoadResolved[client],
                g_bTabLocalScanItems[client]);
    }
    else if (action == MenuAction_Cancel)
    {
        int client = param1;
        if (client > 0 && client <= MaxClients)
        {
            if (param2 == MenuCancel_ExitBack)
                ShowTabPanel(client);
            else
                g_bTabPanelOpen[client] = false;
        }
    }
    else if (action == MenuAction_End)
    {
        delete menu;
    }

    return 0;
}

public int TabPanelHandler(Menu menu, MenuAction action, int param1, int param2)
{
    if (action == MenuAction_Select)
    {
        int client = param1;
        if (!IsHumanClient(client))
        {
            return 0;
        }

        char info[32];
        menu.GetItem(param2, info, sizeof(info));

        // Members select Close Menu and receive the existing thank-you hint.
        // Nonmembers still see Warnings: ON and the membership-required hint.
        if (StrEqual(info, "warnings"))
        {
            if (RBSPData_IsMember(client))
            {
                g_bTabPanelOpen[client] = false;
                CreateTimer(
                    0.1,
                    Timer_ShowMemberThanksHint,
                    GetClientSerial(client),
                    TIMER_FLAG_NO_MAPCHANGE
                );
            }
            else
            {
                PlayTabNonMemberDeniedSound(client);
                NotifyTabPreferenceToggleDenied(client);
                ShowTabPanel(client);
            }

            return 0;
        }

        if (StrEqual(info, "votes"))
        {
            ShowVotesMenu(client, true, 0);
        }
        else if (StrEqual(info, "weapons"))
        {
            ShowWeaponsMenu(client, true);
        }
        else if (StrEqual(info, "incap"))
        {
            ShowIncapMenu(client, true, 0);
        }
        else if (StrEqual(info, "notifications"))
        {
            ShowNotificationsMenu(client, true, 0);
        }
        else if (StrEqual(info, "vocalize"))
        {
            ShowVocalizeMenu(client, true, 0);
        }
        else if (StrEqual(info, "friendlyfire"))
        {
            ShowFriendlyFireMenu(client, true, 0);
        }
        else if (StrEqual(info, "shortcuts"))
        {
            ShowTabShortcutsMenu(client, true);
        }
        else if (StrEqual(info, "block"))
        {
            ShowBlockMenu(client, 0);
        }
        else if (StrEqual(info, "sprays"))
        {
            ShowSpraysMenu(client, true);
        }
        else if (StrEqual(info, "ragdoll"))
        {
            ShowRagdollMenu(client, true);
        }
        else if (StrEqual(info, "afterhours"))
        {
            ShowAfterHoursMenu(client, true);
        }
        else if (StrEqual(info, TAB_DISABLE_MENU_PREFERENCE_KEY))
        {
            int firstItem = GetMenuSelectionPosition();
            if (!RBSPData_IsMember(client))
            {
                PlayTabNonMemberDeniedSound(client);
                ShowTabPanelAt(client, firstItem);
                return 0;
            }

            if (!g_bTabPreferenceDatabaseLoaded[client])
            {
                StartTabPreferenceDatabaseLoad(client);
                ShowTabPanelAt(client, firstItem);
                return 0;
            }

            bool disabled = !g_bTabMenuDisabled[client];
            if (!SetTabPreferenceValue(client, TAB_DISABLE_MENU_PREFERENCE_KEY, disabled ? "1" : "0"))
            {
                ShowTabPanelAt(client, firstItem);
                return 0;
            }

            ApplyTabMenuDisabled(client, disabled);
            ShowTabPanelAt(client, firstItem);
            if (disabled)
            {
                PrintHintText(client, "%T", "TAB_HintDisableMenuOn", client);
            }
        }
    }
    else if (action == MenuAction_Cancel)
    {
        int client = param1;
        if (client > 0 && client <= MaxClients)
        {
            g_bTabPanelOpen[client] = false;
        }
    }
    else if (action == MenuAction_End)
    {
        delete menu;
    }

    return 0;
}

public int RagdollMenuHandler(Menu menu, MenuAction action, int param1, int param2)
{
    if (action == MenuAction_Select)
    {
        int client = param1;
        if (!IsHumanClient(client))
        {
            return 0;
        }

        if (!RBSPData_IsMember(client))
        {
            ResetTabMenuLocalValuesForNonMember(client);
            PlayTabNonMemberDeniedSound(client);
            ShowRagdollMenu(client, false);
            return 0;
        }

        char info[48];
        menu.GetItem(param2, info, sizeof(info));
        if (StrEqual(info, RAGDOLL_COMMON_GIB_PREFERENCE_KEY))
        {
            char mode[16];
            if (StrEqual(g_sTabLocalRagdollCommonGibMode[client], RAGDOLL_GIB_MODE_ALWAYS))
                strcopy(mode, sizeof(mode), RAGDOLL_GIB_MODE_FULL);
            else if (StrEqual(g_sTabLocalRagdollCommonGibMode[client], RAGDOLL_GIB_MODE_FULL))
                strcopy(mode, sizeof(mode), RAGDOLL_GIB_MODE_OFF);
            else
                strcopy(mode, sizeof(mode), RAGDOLL_GIB_MODE_ALWAYS);

            if (!SetTabPreferenceValue(client, RAGDOLL_COMMON_GIB_PREFERENCE_KEY, mode))
            {
                ShowRagdollMenu(client, true);
                return 0;
            }

            strcopy(g_sTabLocalRagdollCommonGibMode[client],
                sizeof(g_sTabLocalRagdollCommonGibMode[]), mode);
            ShowRagdollMenu(client, false);

            if (StrEqual(mode, RAGDOLL_GIB_MODE_ALWAYS))
                PrintHintText(client, "%T", "TAB_HintRagdollGibAlwaysOn", client);
            else if (StrEqual(mode, RAGDOLL_GIB_MODE_FULL))
                PrintHintText(client, "%T", "TAB_HintRagdollGibFullOn", client);

            return 0;
        }

        bool common = StrEqual(info, RAGDOLL_COMMON_FORCE_PREFERENCE_KEY);
        if (!common && !StrEqual(info, RAGDOLL_SPECIAL_FORCE_PREFERENCE_KEY))
        {
            return 0;
        }

        int percent = common ? g_iTabLocalRagdollCommonForcePercent[client]
            : g_iTabLocalRagdollSpecialForcePercent[client];
        percent = (percent >= RAGDOLL_FORCE_MAX_PERCENT) ? 0
            : percent + RAGDOLL_FORCE_STEP_PERCENT;

        char value[16];
        FormatEx(value, sizeof(value), "%d.%d", percent / 100, (percent % 100) / 10);
        if (!SetTabPreferenceValue(client, info, value))
        {
            ShowRagdollMenu(client, true);
            return 0;
        }

        if (common)
        {
            g_iTabLocalRagdollCommonForcePercent[client] = percent;
        }
        else
        {
            g_iTabLocalRagdollSpecialForcePercent[client] = percent;
        }

        ShowRagdollMenu(client, false);
        if (percent > 0)
        {
            if (common)
            {
                PrintHintText(client, "%T", "TAB_HintRagdollCommonForceOn", client, percent);
            }
            else
            {
                PrintHintText(client, "%T", "TAB_HintRagdollSpecialForceOn", client, percent);
            }
        }
    }
    else if (action == MenuAction_Cancel)
    {
        int client = param1;
        if (client > 0 && client <= MaxClients)
        {
            if (param2 == MenuCancel_ExitBack)
                ShowTabPanel(client);
            else
                g_bTabPanelOpen[client] = false;
        }
    }
    else if (action == MenuAction_End)
    {
        delete menu;
    }

    return 0;
}

public int VotesMenuHandler(Menu menu, MenuAction action, int param1, int param2)
{
    if (action == MenuAction_Select)
    {
        int client = param1;
        if (!IsHumanClient(client))
        {
            return 0;
        }

        int firstItem = GetMenuSelectionPosition();
        if (!RBSPData_IsMember(client))
        {
            ResetTabMenuLocalValuesForNonMember(client);
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            ShowVotesMenu(client, false, firstItem);
            return 0;
        }

        char info[48];
        char hintPhrase[64];
        menu.GetItem(param2, info, sizeof(info));
        hintPhrase[0] = '\0';

        if (StrEqual(info, "vote_afk_bypass"))
        {
            g_bTabLocalVoteAfkBypass[client] = !g_bTabLocalVoteAfkBypass[client];
            if (g_bTabLocalVoteAfkBypass[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintVoteAfkBypassOn");
        }
        else if (StrEqual(info, "vote_rank_bypass"))
        {
            g_bTabLocalVoteRankBypass[client] = !g_bTabLocalVoteRankBypass[client];
            if (g_bTabLocalVoteRankBypass[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintVoteRankBypassOn");
        }
        else if (StrEqual(info, "vote_kick_protection"))
        {
            g_bTabLocalVoteKickProtection[client] = !g_bTabLocalVoteKickProtection[client];
            if (g_bTabLocalVoteKickProtection[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintVoteKickProtectionOn");
        }
        else if (StrEqual(info, "vote_difficulty_protection"))
        {
            g_bTabLocalVoteDifficultyProtection[client] = !g_bTabLocalVoteDifficultyProtection[client];
            if (g_bTabLocalVoteDifficultyProtection[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintVoteDifficultyProtectionOn");
        }
        else if (StrEqual(info, "vote_restart_protection"))
        {
            g_bTabLocalVoteRestartProtection[client] = !g_bTabLocalVoteRestartProtection[client];
            if (g_bTabLocalVoteRestartProtection[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintVoteRestartProtectionOn");
        }
        else if (StrEqual(info, "vote_campaign_protection"))
        {
            g_bTabLocalVoteCampaignProtection[client] = !g_bTabLocalVoteCampaignProtection[client];
            if (g_bTabLocalVoteCampaignProtection[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintVoteCampaignProtectionOn");
        }
        else if (StrEqual(info, "vote_lobby_protection"))
        {
            g_bTabLocalVoteLobbyProtection[client] = !g_bTabLocalVoteLobbyProtection[client];
            if (g_bTabLocalVoteLobbyProtection[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintVoteLobbyProtectionOn");
        }
        else if (StrEqual(info, "vote_chapter_protection"))
        {
            g_bTabLocalVoteChapterProtection[client] = !g_bTabLocalVoteChapterProtection[client];
            if (g_bTabLocalVoteChapterProtection[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintVoteChapterProtectionOn");
        }
        else if (StrEqual(info, "vote_alltalk_protection"))
        {
            g_bTabLocalVoteAllTalkProtection[client] = !g_bTabLocalVoteAllTalkProtection[client];
            if (g_bTabLocalVoteAllTalkProtection[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintVoteAllTalkProtectionOn");
        }
        else if (StrEqual(info, "vote_map_protection"))
        {
            g_bTabLocalVoteMapProtection[client] = !g_bTabLocalVoteMapProtection[client];
            if (g_bTabLocalVoteMapProtection[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintVoteMapProtectionOn");
        }
        else if (StrEqual(info, "vote_hardmode_protection"))
        {
            g_bTabLocalVoteHardModeProtection[client] = !g_bTabLocalVoteHardModeProtection[client];
            if (g_bTabLocalVoteHardModeProtection[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintVoteHardModeProtectionOn");
        }
        else
        {
            return 0;
        }

        ShowVotesMenu(client, false, firstItem);

        if (hintPhrase[0] != '\0')
        {
            PrintHintText(client, "%T", hintPhrase, client);
        }

        if (!RBSPData_IsMember(client))
        {
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            return 0;
        }

        if (StrEqual(info, "vote_afk_bypass"))
            SetTabPreferenceValue(client, VOTE_AFK_BYPASS_PREFERENCE_KEY,
                g_bTabLocalVoteAfkBypass[client] ? "1" : "0");
        else if (StrEqual(info, "vote_rank_bypass"))
            SetTabPreferenceValue(client, VOTE_RANK_BYPASS_PREFERENCE_KEY,
                g_bTabLocalVoteRankBypass[client] ? "1" : "0");
        else if (StrEqual(info, "vote_kick_protection"))
            SetTabPreferenceValue(client, VOTE_KICK_PROTECTION_PREFERENCE_KEY,
                g_bTabLocalVoteKickProtection[client] ? "1" : "0");
        else if (StrEqual(info, "vote_difficulty_protection"))
            SetTabPreferenceValue(client, VOTE_DIFFICULTY_PROTECTION_PREFERENCE_KEY,
                g_bTabLocalVoteDifficultyProtection[client] ? "1" : "0");
        else if (StrEqual(info, "vote_restart_protection"))
            SetTabPreferenceValue(client, VOTE_RESTART_PROTECTION_PREFERENCE_KEY,
                g_bTabLocalVoteRestartProtection[client] ? "1" : "0");
        else if (StrEqual(info, "vote_campaign_protection"))
            SetTabPreferenceValue(client, VOTE_CAMPAIGN_PROTECTION_PREFERENCE_KEY,
                g_bTabLocalVoteCampaignProtection[client] ? "1" : "0");
        else if (StrEqual(info, "vote_lobby_protection"))
            SetTabPreferenceValue(client, VOTE_LOBBY_PROTECTION_PREFERENCE_KEY,
                g_bTabLocalVoteLobbyProtection[client] ? "1" : "0");
        else if (StrEqual(info, "vote_chapter_protection"))
            SetTabPreferenceValue(client, VOTE_CHAPTER_PROTECTION_PREFERENCE_KEY,
                g_bTabLocalVoteChapterProtection[client] ? "1" : "0");
        else if (StrEqual(info, "vote_alltalk_protection"))
            SetTabPreferenceValue(client, VOTE_ALLTALK_PROTECTION_PREFERENCE_KEY,
                g_bTabLocalVoteAllTalkProtection[client] ? "1" : "0");
        else if (StrEqual(info, "vote_map_protection"))
            SetTabPreferenceValue(client, VOTE_MAP_PROTECTION_PREFERENCE_KEY,
                g_bTabLocalVoteMapProtection[client] ? "1" : "0");
        else if (StrEqual(info, "vote_hardmode_protection"))
            SetTabPreferenceValue(client, VOTE_HARDMODE_PROTECTION_PREFERENCE_KEY,
                g_bTabLocalVoteHardModeProtection[client] ? "1" : "0");
    }
    else if (action == MenuAction_Cancel)
    {
        int client = param1;
        if (client > 0 && client <= MaxClients)
        {
            if (param2 == MenuCancel_ExitBack)
                ShowTabPanel(client);
            else
                g_bTabPanelOpen[client] = false;
        }
    }
    else if (action == MenuAction_End)
    {
        delete menu;
    }

    return 0;
}

public int TabShortcutsMenuHandler(Menu menu, MenuAction action, int param1, int param2)
{
    if (action == MenuAction_Select)
    {
        int client = param1;
        if (!IsHumanClient(client))
        {
            return 0;
        }

        if (!RBSPData_IsMember(client))
        {
            ResetTabMenuLocalValuesForNonMember(client);
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            ShowTabShortcutsMenu(client, false);
            return 0;
        }

        char info[32];
        char hintPhrase[64];
        menu.GetItem(param2, info, sizeof(info));
        hintPhrase[0] = '\0';

        if (StrEqual(info, "shortcut_players"))
        {
            g_bTabLocalShortcutPlayers[client] = !g_bTabLocalShortcutPlayers[client];
            if (g_bTabLocalShortcutPlayers[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintShortcutPlayers");
        }
        else if (StrEqual(info, "shortcut_drop"))
        {
            g_bTabLocalShortcutDrop[client] = !g_bTabLocalShortcutDrop[client];
            if (g_bTabLocalShortcutDrop[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintShortcutDrop");
        }
        else if (StrEqual(info, "shortcut_share"))
        {
            g_bTabLocalShortcutShare[client] = !g_bTabLocalShortcutShare[client];
            if (g_bTabLocalShortcutShare[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintShortcutShare");
        }
        else if (StrEqual(info, "shortcut_cycle"))
        {
            g_bTabLocalShortcutCycle[client] = !g_bTabLocalShortcutCycle[client];
            if (g_bTabLocalShortcutCycle[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintShortcutCycle");
        }
        else if (StrEqual(info, "shortcut_deposit"))
        {
            g_bTabLocalShortcutDeposit[client] = !g_bTabLocalShortcutDeposit[client];
            if (g_bTabLocalShortcutDeposit[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintShortcutDeposit");
        }
        else
        {
            return 0;
        }

        // Render the local preview first; only members persist shortcut settings.
        ShowTabShortcutsMenu(client, false);

        if (hintPhrase[0] != '\0')
        {
            PrintHintText(client, "%T", hintPhrase, client);
        }

        if (!RBSPData_IsMember(client))
        {
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            return 0;
        }

        if (StrEqual(info, "shortcut_players"))
            SetBooleanTabPreference(client, TAB_SHORTCUT_PLAYERS_PREFERENCE_KEY,
                g_hTabShortcutPlayersCookie, g_bTabShortcutPlayersPreferenceLoadResolved[client],
                g_bTabLocalShortcutPlayers[client]);
        else if (StrEqual(info, "shortcut_drop"))
            SetBooleanTabPreference(client, TAB_SHORTCUT_DROP_PREFERENCE_KEY,
                g_hTabShortcutDropCookie, g_bTabShortcutDropPreferenceLoadResolved[client],
                g_bTabLocalShortcutDrop[client]);
        else if (StrEqual(info, "shortcut_share"))
            SetBooleanTabPreference(client, TAB_SHORTCUT_SHARE_PREFERENCE_KEY,
                g_hTabShortcutShareCookie, g_bTabShortcutSharePreferenceLoadResolved[client],
                g_bTabLocalShortcutShare[client]);
        else if (StrEqual(info, "shortcut_cycle"))
            SetBooleanTabPreference(client, TAB_SHORTCUT_CYCLE_PREFERENCE_KEY,
                g_hTabShortcutCycleCookie, g_bTabShortcutCyclePreferenceLoadResolved[client],
                g_bTabLocalShortcutCycle[client]);
        else if (StrEqual(info, "shortcut_deposit"))
            SetBooleanTabPreference(client, TAB_SHORTCUT_DEPOSIT_PREFERENCE_KEY,
                g_hTabShortcutDepositCookie, g_bTabShortcutDepositPreferenceLoadResolved[client],
                g_bTabLocalShortcutDeposit[client]);
    }
    else if (action == MenuAction_Cancel)
    {
        int client = param1;
        if (client > 0 && client <= MaxClients)
        {
            if (param2 == MenuCancel_ExitBack)
                ShowTabPanel(client);
            else
                g_bTabPanelOpen[client] = false;
        }
    }
    else if (action == MenuAction_End)
    {
        delete menu;
    }

    return 0;
}

public int WeaponsMenuHandler(Menu menu, MenuAction action, int param1, int param2)
{
    if (action == MenuAction_Select)
    {
        int client = param1;
        if (!IsHumanClient(client))
        {
            return 0;
        }

        char info[32];
        menu.GetItem(param2, info, sizeof(info));
        if (StrEqual(info, "weapons_back"))
        {
            ShowTabPanel(client);
            return 0;
        }

        if (!RBSPData_IsMember(client))
        {
            ResetTabMenuLocalValuesForNonMember(client);
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            ShowWeaponsMenu(client, false);
            return 0;
        }

        char hintPhrase[64];
        hintPhrase[0] = '\0';

        // Nonmembers are denied before any local value is changed.
        if (StrEqual(info, "extra_light"))
        {
            g_bTabLocalExtraLight[client] = !g_bTabLocalExtraLight[client];
            if (g_bTabLocalExtraLight[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintExtraLightOn");
            }
        }
        else if (StrEqual(info, "laser_mode"))
        {
            if (StrEqual(g_sTabLocalLaserMode[client], LASER_MODE_OFF, false))
            {
                strcopy(g_sTabLocalLaserMode[client], sizeof(g_sTabLocalLaserMode[]), LASER_MODE_REALISM);
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintLaserRealism");
            }
            else if (StrEqual(g_sTabLocalLaserMode[client], LASER_MODE_REALISM, false))
            {
                strcopy(g_sTabLocalLaserMode[client], sizeof(g_sTabLocalLaserMode[]), LASER_MODE_ALWAYS);
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintLaserAlways");
            }
            else
            {
                strcopy(g_sTabLocalLaserMode[client], sizeof(g_sTabLocalLaserMode[]), LASER_MODE_OFF);
            }
        }
        else if (StrEqual(info, "sniper_penetration"))
        {
            g_bTabLocalSniperPenetration[client] = !g_bTabLocalSniperPenetration[client];
            if (g_bTabLocalSniperPenetration[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintSniperPenetrationOn");
            }
        }
        else if (StrEqual(info, "ammo_pickup"))
        {
            g_bTabLocalAmmoPickup[client] = !g_bTabLocalAmmoPickup[client];
            if (g_bTabLocalAmmoPickup[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintInfiniteAmmoSupplyOn");
            }
        }
        else if (StrEqual(info, "auto_reload_delay"))
        {
            if (g_iTabLocalAutoReloadDelay[client] <= 0)
            {
                g_iTabLocalAutoReloadDelay[client] = 10;
            }
            else if (g_iTabLocalAutoReloadDelay[client] <= 1)
            {
                g_iTabLocalAutoReloadDelay[client] = 0;
            }
            else
            {
                g_iTabLocalAutoReloadDelay[client]--;
            }

            if (g_iTabLocalAutoReloadDelay[client] > 0)
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintAutoReloadOn");
            }
        }
        else if (StrEqual(info, HEAL_SPEED_PREFERENCE_KEY))
        {
            int percent = g_iTabLocalHealSpeedPercent[client];
            percent = (percent >= HEAL_SPEED_MAX_PERCENT) ? 0
                : percent + HEAL_SPEED_STEP_PERCENT;
            char value[16];
            FormatReloadSpeedPreferenceValue(percent, value, sizeof(value));
            if (!SetTabPreferenceValue(client, HEAL_SPEED_PREFERENCE_KEY, value))
            {
                ShowWeaponsMenu(client, true);
                return 0;
            }
            g_iTabLocalHealSpeedPercent[client] = percent;
            ShowWeaponsMenu(client, false);
            if (percent > 0)
            {
                PrintHintText(client, "%T", "TAB_HintHealingSpeedOn", client);
            }
            return 0;
        }
        else if (StrEqual(info, "reload_speed"))
        {
            if (g_iTabLocalReloadSpeedPercent[client] >= RELOAD_SPEED_MAX_PERCENT)
            {
                g_iTabLocalReloadSpeedPercent[client] = 0;
            }
            else
            {
                g_iTabLocalReloadSpeedPercent[client] += RELOAD_SPEED_STEP_PERCENT;
            }
            if (g_iTabLocalReloadSpeedPercent[client] > 0)
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintReloadSpeedOn");
            }
        }
        else if (StrEqual(info, "break_walls"))
        {
            g_bTabLocalBreakWalls[client] = !g_bTabLocalBreakWalls[client];
            if (g_bTabLocalBreakWalls[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintBreakWallsOn");
            }
        }
        else
        {
            return 0;
        }

        // Refresh from the local preview. Never resync from StringMap here.
        ShowWeaponsMenu(client, false);

        if (hintPhrase[0] != '\0')
        {
            if (StrEqual(hintPhrase, "TAB_HintAutoReloadOn", false))
            {
                PrintHintText(client, "%T", hintPhrase, client, g_iTabLocalAutoReloadDelay[client]);
            }
            else
            {
                PrintHintText(client, "%T", hintPhrase, client);
            }
        }

        // Membership was checked before changing the local value or displayed label.
        if (!RBSPData_IsMember(client))
        {
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            return 0;
        }

        if (StrEqual(info, "extra_light"))
        {
            SetExtraLightPreference(client, g_bTabLocalExtraLight[client]);
        }
        else if (StrEqual(info, "laser_mode"))
        {
            SetLaserModePreference(client, g_sTabLocalLaserMode[client]);
        }
        else if (StrEqual(info, "sniper_penetration"))
        {
            SetBooleanTabPreference(client, SNIPER_PENETRATION_PREFERENCE_KEY,
                g_hSniperPenetrationCookie, g_bSniperPenetrationPreferenceLoadResolved[client],
                g_bTabLocalSniperPenetration[client]);
        }
        else if (StrEqual(info, "ammo_pickup"))
        {
            SetBooleanTabPreference(client, AMMO_PICKUP_PREFERENCE_KEY,
                g_hAmmoPickupCookie, g_bAmmoPickupPreferenceLoadResolved[client],
                g_bTabLocalAmmoPickup[client]);
        }
        else if (StrEqual(info, "auto_reload_delay"))
        {
            SetAutoReloadDelayPreference(client, g_iTabLocalAutoReloadDelay[client]);
        }
        else if (StrEqual(info, "reload_speed"))
        {
            SetReloadSpeedPreference(client, g_iTabLocalReloadSpeedPercent[client]);
        }
        else if (StrEqual(info, "break_walls"))
        {
            SetBooleanTabPreference(client, BREAK_WALLS_PREFERENCE_KEY,
                g_hBreakWallsCookie, g_bBreakWallsPreferenceLoadResolved[client],
                g_bTabLocalBreakWalls[client]);
        }
    }
    else if (action == MenuAction_Cancel)
    {
        int client = param1;
        if (client > 0 && client <= MaxClients)
        {
            if (param2 == MenuCancel_ExitBack)
            {
                ShowTabPanel(client);
            }
            else
            {
                g_bTabPanelOpen[client] = false;
            }
        }
    }
    else if (action == MenuAction_End)
    {
        delete menu;
    }

    return 0;
}


public int IncapMenuHandler(Menu menu, MenuAction action, int param1, int param2)
{
    if (action == MenuAction_Select)
    {
        int client = param1;
        if (!IsHumanClient(client))
        {
            return 0;
        }

        int firstItem = GetMenuSelectionPosition();
        if (!RBSPData_IsMember(client))
        {
            ResetTabMenuLocalValuesForNonMember(client);
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            ShowIncapMenu(client, false, firstItem);
            return 0;
        }

        char info[40];
        char hintPhrase[64];
        menu.GetItem(param2, info, sizeof(info));
        hintPhrase[0] = '\0';

        if (StrEqual(info, "incap_auto_revive"))
        {
            g_bTabLocalIncapAutoRevive[client] =
                !g_bTabLocalIncapAutoRevive[client];
            if (g_bTabLocalIncapAutoRevive[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintIncapAutoReviveOn");
            }
        }
        else if (StrEqual(info, "bots_secure_incap"))
        {
            g_bTabLocalBotsSecureIncap[client] = !g_bTabLocalBotsSecureIncap[client];
            if (g_bTabLocalBotsSecureIncap[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintSecureIncapOn");
            }
        }
        else if (StrEqual(info, "incap_crawl"))
        {
            g_bTabLocalIncapCrawl[client] = !g_bTabLocalIncapCrawl[client];
            if (g_bTabLocalIncapCrawl[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintIncapCrawlOn");
            }
        }
        else if (StrEqual(info, "incap_action"))
        {
            g_bTabLocalIncapAction[client] = !g_bTabLocalIncapAction[client];
            if (g_bTabLocalIncapAction[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintIncapActionOn");
            }
        }
        else if (StrEqual(info, "incap_bot"))
        {
            g_bTabLocalIncapBot[client] = !g_bTabLocalIncapBot[client];
            if (g_bTabLocalIncapBot[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintIncapBotOn");
            }
        }
        else if (StrEqual(info, "bots_faster_reaction"))
        {
            g_bTabLocalBotsFasterReaction[client] = !g_bTabLocalBotsFasterReaction[client];
            if (g_bTabLocalBotsFasterReaction[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintFasterReactionOn");
            }
        }
        else if (StrEqual(info, "bots_secure_revive"))
        {
            g_bTabLocalBotsSecureRevive[client] = !g_bTabLocalBotsSecureRevive[client];
            if (g_bTabLocalBotsSecureRevive[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintSecureReviveOn");
            }
        }
        else if (StrEqual(info, "bots_secure_stagger"))
        {
            g_bTabLocalBotsSecureStagger[client] = !g_bTabLocalBotsSecureStagger[client];
            if (g_bTabLocalBotsSecureStagger[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintSecureStaggerOn");
            }
        }
        else if (StrEqual(info, "incap_bot_rescue"))
        {
            g_bTabLocalIncapBotRescue[client] = !g_bTabLocalIncapBotRescue[client];
            if (g_bTabLocalIncapBotRescue[client])
            {
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintBotRescueOn");
            }
        }
        else
        {
            return 0;
        }

        ShowIncapMenu(client, false, firstItem);

        if (hintPhrase[0] != '\0')
        {
            PrintHintText(client, "%T", hintPhrase, client);
        }

        // Recheck membership immediately before writing the preference.
        if (!RBSPData_IsMember(client))
        {
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            return 0;
        }

        // Persist only to TAB's existing Steam2-keyed preference database.
        if (StrEqual(info, "incap_auto_revive"))
        {
            SetTabPreferenceValue(
                client,
                INCAP_AUTO_REVIVE_PREFERENCE_KEY,
                g_bTabLocalIncapAutoRevive[client] ? "1" : "0"
            );
        }
        else if (StrEqual(info, "bots_secure_incap"))
        {
            SetBooleanTabPreference(client, BOTS_SECURE_INCAP_PREFERENCE_KEY,
                g_hBotsSecureIncapCookie, g_bBotsSecureIncapPreferenceLoadResolved[client],
                g_bTabLocalBotsSecureIncap[client]);
        }
        else if (StrEqual(info, "incap_crawl"))
        {
            SetTabPreferenceValue(
                client,
                INCAP_CRAWL_PREFERENCE_KEY,
                g_bTabLocalIncapCrawl[client] ? "1" : "0"
            );
        }
        else if (StrEqual(info, "incap_action"))
        {
            SetTabPreferenceValue(
                client,
                INCAP_ACTION_PREFERENCE_KEY,
                g_bTabLocalIncapAction[client] ? "1" : "0"
            );
        }
        else if (StrEqual(info, "incap_bot"))
        {
            SetTabPreferenceValue(
                client,
                INCAP_BOT_PREFERENCE_KEY,
                g_bTabLocalIncapBot[client] ? "1" : "0"
            );
        }
        else if (StrEqual(info, "bots_faster_reaction"))
        {
            SetBooleanTabPreference(client, BOTS_FASTER_REACTION_PREFERENCE_KEY,
                g_hBotsFasterReactionCookie, g_bBotsFasterReactionPreferenceLoadResolved[client],
                g_bTabLocalBotsFasterReaction[client]);
        }
        else if (StrEqual(info, "bots_secure_revive"))
        {
            SetBooleanTabPreference(client, BOTS_SECURE_REVIVE_PREFERENCE_KEY,
                g_hBotsSecureReviveCookie, g_bBotsSecureRevivePreferenceLoadResolved[client],
                g_bTabLocalBotsSecureRevive[client]);
        }
        else if (StrEqual(info, "bots_secure_stagger"))
        {
            SetBooleanTabPreference(client, BOTS_SECURE_STAGGER_PREFERENCE_KEY,
                g_hBotsSecureStaggerCookie, g_bBotsSecureStaggerPreferenceLoadResolved[client],
                g_bTabLocalBotsSecureStagger[client]);
        }
        else if (StrEqual(info, "incap_bot_rescue"))
        {
            SetTabPreferenceValue(
                client,
                INCAP_BOT_RESCUE_PREFERENCE_KEY,
                g_bTabLocalIncapBotRescue[client] ? "1" : "0"
            );
        }
    }
    else if (action == MenuAction_Cancel)
    {
        int client = param1;
        if (client > 0 && client <= MaxClients)
        {
            if (param2 == MenuCancel_ExitBack)
            {
                ShowTabPanel(client);
            }
            else
            {
                g_bTabPanelOpen[client] = false;
            }
        }
    }
    else if (action == MenuAction_End)
    {
        delete menu;
    }

    return 0;
}

public int NotificationsMenuHandler(Menu menu, MenuAction action, int param1, int param2)
{
    if (action == MenuAction_Select)
    {
        int client = param1;
        if (!IsHumanClient(client))
        {
            return 0;
        }

        int firstItem = GetMenuSelectionPosition();
        if (!RBSPData_IsMember(client))
        {
            ResetTabMenuLocalValuesForNonMember(client);
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            ShowNotificationsMenu(client, false, firstItem);
            return 0;
        }

        char info[40];
        char hintPhrase[64];
        menu.GetItem(param2, info, sizeof(info));
        hintPhrase[0] = '\0';

        if (StrEqual(info, "notify_chat_sound"))
        {
            g_bTabLocalNotifyChatSound[client] = !g_bTabLocalNotifyChatSound[client];
            if (g_bTabLocalNotifyChatSound[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintNotifyChatSoundOn");
        }
        else if (StrEqual(info, "notify_friendly_fire"))
        {
            g_bTabLocalNotifyFriendlyFire[client] = !g_bTabLocalNotifyFriendlyFire[client];
            if (g_bTabLocalNotifyFriendlyFire[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintNotifyFriendlyFireOn");
        }
        else if (StrEqual(info, "notify_item_use"))
        {
            g_bTabLocalNotifyItemUse[client] = !g_bTabLocalNotifyItemUse[client];
            if (g_bTabLocalNotifyItemUse[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintNotifyItemUseOn");
        }
        else if (StrEqual(info, "notify_team_support"))
        {
            g_bTabLocalNotifyTeamSupport[client] = !g_bTabLocalNotifyTeamSupport[client];
            if (g_bTabLocalNotifyTeamSupport[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintNotifyTeamSupportOn");
        }
        else if (StrEqual(info, "notify_zombie_kill"))
        {
            CycleZombieKillNotificationMode(
                g_sTabLocalNotifyZombieKillMode[client],
                sizeof(g_sTabLocalNotifyZombieKillMode[])
            );

            if (StrEqual(g_sTabLocalNotifyZombieKillMode[client], NOTIFY_ZOMBIE_KILL_MODE_ALWAYS, false))
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintNotifyZombieKillAlways");
            else if (StrEqual(g_sTabLocalNotifyZombieKillMode[client], NOTIFY_ZOMBIE_KILL_MODE_DOMINATION, false))
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintNotifyZombieKillDomination");
        }
        else if (StrEqual(info, "notify_map_events"))
        {
            g_bTabLocalNotifyMapEvents[client] = !g_bTabLocalNotifyMapEvents[client];
            if (g_bTabLocalNotifyMapEvents[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintNotifyMapEventsOn");
        }
        else if (StrEqual(info, "notify_player_join"))
        {
            g_bTabLocalNotifyPlayerJoin[client] = !g_bTabLocalNotifyPlayerJoin[client];
            if (g_bTabLocalNotifyPlayerJoin[client])
                strcopy(hintPhrase, sizeof(hintPhrase), "TAB_HintNotifyPlayerJoinOn");
        }
        else
        {
            return 0;
        }

        ShowNotificationsMenu(client, false, firstItem);

        if (hintPhrase[0] != '\0')
        {
            PrintHintText(client, "%T", hintPhrase, client);
        }

        if (!RBSPData_IsMember(client))
        {
            PlayTabNonMemberDeniedSound(client);
            NotifyTabPreferenceToggleDenied(client);
            return 0;
        }

        if (StrEqual(info, "notify_chat_sound"))
            SetTabPreferenceValue(client, NOTIFY_CHAT_SOUND_PREFERENCE_KEY,
                g_bTabLocalNotifyChatSound[client] ? "1" : "0");
        else if (StrEqual(info, "notify_friendly_fire"))
            SetTabPreferenceValue(client, NOTIFY_FRIENDLY_FIRE_PREFERENCE_KEY,
                g_bTabLocalNotifyFriendlyFire[client] ? "1" : "0");
        else if (StrEqual(info, "notify_item_use"))
            SetTabPreferenceValue(client, NOTIFY_ITEM_USE_PREFERENCE_KEY,
                g_bTabLocalNotifyItemUse[client] ? "1" : "0");
        else if (StrEqual(info, "notify_team_support"))
            SetTabPreferenceValue(client, NOTIFY_TEAM_SUPPORT_PREFERENCE_KEY,
                g_bTabLocalNotifyTeamSupport[client] ? "1" : "0");
        else if (StrEqual(info, "notify_zombie_kill"))
            SetTabPreferenceValue(client, NOTIFY_ZOMBIE_KILL_PREFERENCE_KEY,
                g_sTabLocalNotifyZombieKillMode[client]);
        else if (StrEqual(info, "notify_map_events"))
            SetTabPreferenceValue(client, NOTIFY_MAP_EVENTS_PREFERENCE_KEY,
                g_bTabLocalNotifyMapEvents[client] ? "1" : "0");
        else if (StrEqual(info, "notify_player_join"))
            SetTabPreferenceValue(client, NOTIFY_PLAYER_JOIN_PREFERENCE_KEY,
                g_bTabLocalNotifyPlayerJoin[client] ? "1" : "0");
    }
    else if (action == MenuAction_Cancel)
    {
        int client = param1;
        if (client > 0 && client <= MaxClients)
        {
            if (param2 == MenuCancel_ExitBack)
                ShowTabPanel(client);
            else
                g_bTabPanelOpen[client] = false;
        }
    }
    else if (action == MenuAction_End)
    {
        delete menu;
    }

    return 0;
}

public Action Timer_ShowMemberThanksHint(Handle timer, any serial)
{
    int client = GetClientFromSerial(serial);
    if (!IsHumanClient(client))
    {
        return Plugin_Stop;
    }

    g_bTabPanelOpen[client] = false;
    PrintHintText(client, "%T", "TAB_HintMemberThanks", client);
    return Plugin_Stop;
}

public Action Command_TabDebug(int client, int args)
{
    g_bDebug = !g_bDebug;

    if (client > 0)
    {
        ReplyToCommand(
            client,
            "[RBS TAB DEBUG] %T",
            g_bDebug ? "TAB_DebugEnabled" : "TAB_DebugDisabled",
            client
        );
    }

    PrintToServer(
        "[RBS TAB DEBUG] Debug %s.",
        g_bDebug ? "enabled" : "disabled"
    );

    return Plugin_Handled;
}

void DebugLog(const char[] format, any ...)
{
    if (!g_bDebug)
    {
        return;
    }

    char buffer[256];
    VFormat(buffer, sizeof(buffer), format, 2);
    PrintToServer("[RBS TAB] %s", buffer);
}

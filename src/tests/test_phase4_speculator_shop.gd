extends GutTest
## Phase 4 Acceptance Tests — The Factor's Speculator Shop Alcove:
## 1. Purchasing with OpSec Intel writes to sold_intel_flags, floor rumor graph, and EventLogger.
## 2. HARD_FAIL on d20 Haggle locks the target item until current_tier increments.
## Plus: Alcove patrol pause & camp/rotation block, once-per-visit haggle, CLEAN/COSTLY haggle,
## companion bonuses/low-Nerve penalty, District Wager acceptance, and Fallen Lead fallout stock.


func _make_shop_context() -> Dictionary:
	DataLoader.ensure_loaded()
	var ldtk := LdtkMap.new()
	ldtk.load_from_file("res://assets/maps/zone0_dry_sluices_floor.ldtk")

	var exp_state := ExplorationState.new()
	exp_state.salvage_count = 3
	exp_state.add_party_unit(CombatUnit.create_party_member("PROTAGONIST", DataLoader.get_playable_lead("TESSA"), true))
	exp_state.add_party_unit(CombatUnit.create_party_member("COMPANION_A", DataLoader.get_playable_lead("MILOS"), false))
	exp_state.add_party_unit(CombatUnit.create_party_member("COMPANION_B", DataLoader.get_playable_lead("CLARA"), false))

	var logger := EventLogger.new()
	var resolver := D20Resolver.new(515)
	var engine := ExplorationEngine.new(ldtk, exp_state, DataLoader.store, logger, resolver)
	var shop := SpeculatorShop.new(DataLoader.store)
	var codebook := CodebookLedger.new(DataLoader.get_dialect_deck("BENCH_MARK_CANT"), "PROTAGONIST", 3)

	return {
		"engine": engine,
		"state": exp_state,
		"shop": shop,
		"logger": logger,
		"resolver": resolver,
		"codebook": codebook,
	}


func test_acceptance_1_purchasing_with_opsec_intel_writes_to_floor_rumor_graph() -> void:
	var ctx := _make_shop_context()
	var shop: SpeculatorShop = ctx["shop"]
	var exp_state: ExplorationState = ctx["state"]
	var logger: EventLogger = ctx["logger"]
	var codebook: CodebookLedger = ctx["codebook"]

	shop.enter_alcove(exp_state)

	# CHIPPED_BONE_DIE costs 2 Salvage; leaking NEXT_TARGET_WARD (-1) + COPY_FRESH_DIALECT_DECK (-1) drops cost to 0!
	var price := shop.get_effective_cost(
		"CHIPPED_BONE_DIE",
		["NEXT_TARGET_WARD", "COPY_FRESH_DIALECT_DECK"] as Array[String]
	)
	assert_eq(int(price["effective_cost"]), 0)
	assert_eq(int(price["intel_discount"]), 2)

	var slv_before := exp_state.salvage_count
	var buy := shop.purchase_item(
		"CHIPPED_BONE_DIE",
		exp_state,
		["NEXT_TARGET_WARD", "COPY_FRESH_DIALECT_DECK"] as Array[String],
		codebook,
		logger
	)
	assert_true(bool(buy["ok"]), "Discounted Intel purchase must succeed")
	assert_eq(int(buy["salvage_paid"]), 0)
	assert_eq(exp_state.salvage_count, slv_before)
	assert_true(exp_state.has_item("CHIPPED_BONE_DIE"), "Purchased item must enter party inventory")

	# Verify BOTH OpSec Intel flags wrote into SpeculatorShop, ExplorationState floor rumor graph, AND EventLogger!
	assert_true(shop.sold_intel_flags.has("NEXT_TARGET_WARD"))
	assert_true(shop.sold_intel_flags.has("COPY_FRESH_DIALECT_DECK"))
	assert_true(exp_state.has_sold_intel("NEXT_TARGET_WARD"), "Must write sold intel to floor_knowledge")
	assert_true(exp_state.has_sold_intel("COPY_FRESH_DIALECT_DECK"))
	assert_eq(exp_state.floor_knowledge["rumor_graph"].size(), 2, "Floor rumor graph must record every leaked intel entry")
	assert_eq(logger.get_sold_intel().size(), 2, "EventLogger must log every sold intel transaction")

	# COPY_FRESH_DIALECT_DECK fallout marks a Codebook slot RED_UNDERLINE!
	assert_eq(String(codebook.get_slot(CodebookLedger.SLOT_HOLD)["shout_ink"]), CodebookLedger.INK_RED_UNDERLINE)


func test_acceptance_2_hard_fail_haggle_locks_item_until_tier_increments() -> void:
	var ctx := _make_shop_context()
	var shop: SpeculatorShop = ctx["shop"]
	var exp_state: ExplorationState = ctx["state"]
	var logger: EventLogger = ctx["logger"]
	var resolver: D20Resolver = ctx["resolver"]

	shop.enter_alcove(exp_state)
	assert_eq(shop.current_tier, 1)

	# Force HARD_FAIL (Nat 1) haggling on LOCK_KEEPER_CANT -> item latches shut!
	var hag := shop.haggle_item("LOCK_KEEPER_CANT", exp_state, resolver, 1, logger)
	assert_true(bool(hag["ok"]))
	assert_eq(String(hag["outcome"]), D20Resolver.OUTCOME_HARD_FAIL)
	assert_true(bool(hag["locked_item"]))
	assert_true(shop.is_item_locked("LOCK_KEEPER_CANT"))
	assert_true(shop.haggle_used_this_visit, "Haggle is strictly once-per-visit")

	# Cannot buy locked item even with plenty of Salvage!
	exp_state.salvage_count = 10
	var blocked_buy := shop.purchase_item("LOCK_KEEPER_CANT", exp_state, [] as Array[String], null, logger)
	assert_false(bool(blocked_buy["ok"]))
	assert_eq(String(blocked_buy["reason"]), "ITEM_LOCKED_BY_HAGGLE_FAIL")

	# Cannot haggle a second time during the same alcove visit!
	var second_hag := shop.haggle_item("WAXED_CHALK", exp_state, resolver, 20, logger)
	assert_false(bool(second_hag["ok"]))
	assert_eq(String(second_hag["reason"]), "HAGGLE_ALREADY_USED_THIS_VISIT")

	# Leaving and re-entering at Tier 1 STILL keeps LOCK_KEEPER_CANT locked!
	shop.leave_alcove(exp_state)
	shop.enter_alcove(exp_state)
	assert_true(shop.is_item_locked("LOCK_KEEPER_CANT"), "Locked item must stay locked until Story Tier increments")

	# Escalating Story Tier (1 -> 2) clears prior haggle locks AND unlocks Tier 2 items!
	var esc := shop.on_avatar_defeated()
	assert_eq(int(esc["current_tier"]), 2)
	assert_true(esc["cleared_locked_item_ids"].has("LOCK_KEEPER_CANT"))
	assert_false(shop.is_item_locked("LOCK_KEEPER_CANT"), "Incrementing current_tier must unlock previously haggle-locked items")
	assert_false(shop.get_stock_entry("LEAD_DAMPENER_BELL").is_empty(), "Tier 2 stock must unlock")

	var buy_now := shop.purchase_item("LOCK_KEEPER_CANT", exp_state, [] as Array[String], null, logger)
	assert_true(bool(buy_now["ok"]), "Item must be purchasable after tier escalation unlocks it")
	assert_true(exp_state.unlocked_decks.has("LOCK_KEEPER_CANT"))


func test_alcove_pauses_patrols_and_blocks_camp_and_codebook_rotation() -> void:
	var ctx := _make_shop_context()
	var shop: SpeculatorShop = ctx["shop"]
	var eng: ExplorationEngine = ctx["engine"]
	var exp_state: ExplorationState = ctx["state"]

	var enter := shop.enter_alcove(exp_state)
	assert_true(bool(enter["patrols_paused"]))
	assert_true(exp_state.patrols_paused_in_alcove)
	assert_false(shop.can_camp_or_rotate_codebook())
	var camp_try := shop.attempt_camp_or_rotation()
	assert_false(bool(camp_try["ok"]))
	assert_eq(String(camp_try["reason"]), "ALCOVE_BLOCKS_CAMP_AND_ROTATION")

	# While patrols are paused in Alcove, CREEP ticks do NOT advance roaming Stalker patrol counters.
	var before_ticks := int(exp_state.patrols[0]["patrol_ticks"])
	eng.move_step(Vector2i(0, 1))
	assert_eq(int(exp_state.patrols[0]["patrol_ticks"]), before_ticks, "Patrols must stay paused while Alcove is open")

	shop.leave_alcove(exp_state)
	assert_false(exp_state.patrols_paused_in_alcove)


func test_haggle_clean_and_costly_outcomes_companion_bonus_wager_and_fallout_stock() -> void:
	var ctx := _make_shop_context()
	var shop: SpeculatorShop = ctx["shop"]
	var exp_state: ExplorationState = ctx["state"]
	var logger: EventLogger = ctx["logger"]
	var resolver: D20Resolver = ctx["resolver"]

	shop.enter_alcove(exp_state)

	# CLARA in party grants +2 broker bonus; acute Nerve adds -2 low-nerve penalty.
	var req1 := shop.build_haggle_request("CHIPPED_BONE_DIE", exp_state)
	var p1 := resolver.preview_odds(req1)
	assert_eq(int(p1["net_modifier"]), 2, "CLARA in party must grant +2 to Factor d20 Haggle")

	# COSTLY_SUCCESS (roll 10 + 2 = 12 vs DC 14 -> DC - 2) grants -1 discount AND leaks camp detail into rumor graph!
	var costly_hag := shop.haggle_item("CHIPPED_BONE_DIE", exp_state, resolver, 10, logger)
	assert_eq(String(costly_hag["outcome"]), D20Resolver.OUTCOME_COSTLY_SUCCESS)
	assert_eq(int(costly_hag["discount_granted"]), 1)
	assert_true(bool(costly_hag["leaked_camp_detail"]))
	assert_true(exp_state.has_sold_intel(SpeculatorShop.INTEL_HAGGLE_CAMP_LEAK))
	assert_eq(int(shop.get_effective_cost("CHIPPED_BONE_DIE")["effective_cost"]), 1)

	# Re-enter with acute Nerve on party -> low_nerve_penalty (-2) cancels CLARA (+2) -> net 0; CLEAN_SUCCESS grants clean -1!
	shop.leave_alcove(exp_state)
	exp_state.psychology.on_acute_threat(["COMPANION_A"] as Array[String], 30, true)
	shop.enter_alcove(exp_state)
	var req2 := shop.build_haggle_request("WAXED_CHALK", exp_state)
	assert_eq(int(resolver.preview_odds(req2)["net_modifier"]), 0, "Low party Nerve (-2) must offset CLARA (+2)")
	var clean_hag := shop.haggle_item("WAXED_CHALK", exp_state, resolver, 14, logger)
	assert_eq(String(clean_hag["outcome"]), D20Resolver.OUTCOME_CLEAN_SUCCESS)
	assert_false(bool(clean_hag["leaked_camp_detail"]))
	assert_eq(int(shop.get_effective_cost("WAXED_CHALK")["effective_cost"]), 0)

	# Accept District Wager (only 1 active per district) and inject Fallen Lead Fallout Stock.
	var w_res := shop.accept_wager("WAGER_CANALS_NO_ROTATE", logger)
	assert_true(bool(w_res["ok"]))
	assert_eq(String(shop.active_wager["status"]), SpeculatorShop.WAGER_STATUS_ACTIVE)
	var dup_w := shop.accept_wager("WAGER_VAULTS_NO_PASSPHRASE", logger)
	assert_false(bool(dup_w["ok"]))

	var fo := shop.inject_fallen_lead_fallout("TESSA")
	assert_true(bool(fo["ok"]))
	assert_eq(String(fo["item_id"]), "BRASS_PLUMB_MIRROR")
	assert_false(shop.get_stock_entry("BRASS_PLUMB_MIRROR").is_empty())

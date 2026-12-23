extends GutTest
## Phase 3 Headless Scene Tests:
## Verifies the 480x270 RollTrayOverlay layout, zero scrollbars/sanity bars, live Push Your Luck
## odds preview, deterministic resolution signal, and full CombatScene cost integration.


func _has_node_of_class(root: Node, target_class: String) -> bool:
	if root.is_class(target_class):
		return true
	for child in root.get_children():
		if _has_node_of_class(child, target_class):
			return true
	return false


func test_roll_tray_scene_meets_480x270_zero_scroll_and_no_sanity_bars() -> void:
	var packed: PackedScene = load("res://src/scenes/ui/roll_tray_overlay.tscn")
	assert_not_null(packed, "roll_tray_overlay.tscn must load cleanly")
	var overlay: RollTrayOverlay = packed.instantiate()
	add_child_autofree(overlay)

	assert_eq(overlay.size, Vector2(480.0, 270.0), "RollTrayOverlay must target exact 480x270 native canvas")
	assert_false(overlay.visible, "RollTrayOverlay must start hidden until a high-stakes gamble triggers")
	assert_false(_has_node_of_class(overlay, "ScrollContainer"), "RollTrayOverlay must have zero ScrollContainers")
	assert_false(_has_node_of_class(overlay, "ProgressBar"), "RollTrayOverlay must have zero numeric ProgressBars")
	assert_false(_has_node_of_class(overlay, "TextureProgressBar"), "RollTrayOverlay must have zero TextureProgressBars")


func test_roll_tray_live_modifier_chips_and_push_your_luck_odds_update() -> void:
	var overlay := RollTrayOverlay.new()
	add_child_autofree(overlay)
	var resolver := D20Resolver.new(77)

	var req := {
		"check_id": "BLIND_TOUCH_CRATE",
		"title": "BLIND-TOUCH LOCKED CRATE",
		"actor_id": "PROTAGONIST",
		"trigger_category": D20Resolver.TRIGGER_EXPLORATION_GAMBLE,
		"target_dc": 14,
		"modifiers": [
			D20Resolver.make_modifier("TUNNEL_VISION_FOCUS", 4),
			D20Resolver.make_modifier("DARKNESS", -3),
		],
		"push_options": [
			D20Resolver.make_push_option("STRIKE_MATCH", 3, "ROOM_EXPOSURE", 1, false),
			D20Resolver.make_push_option("ALLY_SPOT", 2, "DROP_REAR_GAZE", 1, false),
		],
		"costly_cost_type": "ROOM_EXPOSURE",
		"costly_cost_value": 1,
	}

	overlay.open_check(req, resolver)
	assert_true(overlay.visible)
	var p0 := overlay.get_current_preview()
	assert_eq(int(p0["net_modifier"]), 1, "Initial net mod must be +4 - 3 = +1")
	var clean_prob_before := float(p0["probabilities"][D20Resolver.OUTCOME_CLEAN_SUCCESS]) + float(p0["probabilities"][D20Resolver.OUTCOME_CRITICAL_SUCCESS])

	# Toggling Push Your Luck updates NET MOD and probabilities live before rolling.
	var p1 := overlay.toggle_push_option("STRIKE_MATCH")
	assert_eq(int(p1["net_modifier"]), 4, "Toggling STRIKE_MATCH (+3) must update net mod live to +4")
	var clean_prob_after := float(p1["probabilities"][D20Resolver.OUTCOME_CLEAN_SUCCESS]) + float(p1["probabilities"][D20Resolver.OUTCOME_CRITICAL_SUCCESS])
	assert_gt(clean_prob_after, clean_prob_before, "Buying odds must visibly raise success probability live")

	var p2 := overlay.toggle_push_option("ALLY_SPOT")
	assert_eq(int(p2["net_modifier"]), 6, "Toggling both Push options must yield +6")
	var p3 := overlay.toggle_push_option("STRIKE_MATCH")
	assert_eq(int(p3["net_modifier"]), 3, "Untoggling STRIKE_MATCH must revert to +3")


func test_roll_tray_commit_roll_emits_signal_and_updates_die_tray() -> void:
	var overlay := RollTrayOverlay.new()
	add_child_autofree(overlay)
	var resolver := D20Resolver.new(88)
	var logger := EventLogger.new()

	var captured: Array[Dictionary] = []
	overlay.check_resolved.connect(func(res: Dictionary) -> void: captured.append(res))

	var req := {
		"check_id": "CALL_OUT_MIMIC",
		"actor_id": "PROTAGONIST",
		"trigger_category": D20Resolver.TRIGGER_OPSEC_SOCIAL,
		"target_dc": 14,
		"modifiers": [D20Resolver.make_modifier("CLEAN_BLACK_INK", 2)],
		"push_options": [],
		"costly_cost_type": "DOUBT_SPIKE",
		"costly_cost_value": 15,
	}
	overlay.open_check(req, resolver, logger)

	# Raw roll 10 + mod +2 = 12 vs DC 14 (DC - 2) -> COSTLY_SUCCESS!
	var res := overlay.commit_roll(10)
	assert_eq(captured.size(), 1, "check_resolved signal must fire once on commit_roll")
	assert_eq(String(res["outcome"]), D20Resolver.OUTCOME_COSTLY_SUCCESS)
	assert_eq(int(res["total"]), 12)
	assert_true(overlay.is_resolved())
	assert_eq(overlay._die_tray.raw_roll, 10)
	assert_eq(overlay._die_tray.final_total, 12)

	# Second commit_roll must be idempotent and not emit again.
	var res2 := overlay.commit_roll(20)
	assert_eq(captured.size(), 1)
	assert_eq(int(res2["raw_roll"]), 10)


func test_combat_scene_roll_tray_integration_applies_tunnel_vision_and_costs() -> void:
	var packed: PackedScene = load("res://src/scenes/combat/combat_scene.tscn")
	var scene: CombatScene = packed.instantiate()
	add_child_autofree(scene)

	# Trigger TUNNEL_VISION on COMPANION_A via PsychologyEngine.
	scene.engine.state.psychology.on_acute_threat(["COMPANION_A"] as Array[String], 25, true, scene.engine.event_logger)
	scene.engine.state.psychology.sync_all_to_units(scene.engine.state.units)
	scene.set_selected_ally("COMPANION_A")

	assert_true(scene.companion_tells_label.text.contains("RIGID"), "Diegetic companion tell must show RIGID for TUNNEL_VISION")
	assert_false(scene.roll_tray_overlay.visible)

	# Open combat improvisation Roll Tray -> automatically includes +4 TUNNEL_VISION_FOCUS!
	scene.open_combat_risk_check()
	assert_true(scene.roll_tray_overlay.visible)
	var p_open := scene.roll_tray_overlay.get_current_preview()
	assert_eq(int(p_open["net_modifier"]), 4, "Combat Roll Tray must include COMPANION_A's +4 TUNNEL_VISION_FOCUS modifier")

	# Toggle ALLY_SPOT (+2, DROP_REAR_GAZE) -> net mod +6.
	var p_push := scene.roll_tray_overlay.toggle_push_option("ALLY_SPOT")
	assert_eq(int(p_push["net_modifier"]), 6)

	# Commit raw roll 6 + mod 6 = 12 vs DC 14 -> COSTLY_SUCCESS (+1 ROOM_EXPOSURE + DROP_REAR_GAZE)!
	var exp_before := scene.engine.state.room_exposure
	var roll_res := scene.roll_tray_overlay.commit_roll(6)
	assert_eq(String(roll_res["outcome"]), D20Resolver.OUTCOME_COSTLY_SUCCESS)
	assert_eq(scene.engine.state.room_exposure, exp_before + 1, "COSTLY_SUCCESS must apply +1 ROOM_EXPOSURE to CombatState")
	assert_eq(
		scene.engine.state.gaze_graph.get_primary_target("COMPANION_B"),
		"",
		"ALLY_SPOT push cost must drop rear companion's Gaze lock"
	)
	assert_true(
		scene.engine.state.has_invert_bluff("COMPANION_A"),
		"Successful Unscripted Bluff check must arm invert_next_shout on selected ally"
	)
	assert_true(scene.companion_tells_label.text.contains("BLF"), "HUD diegetic tells must immediately reflect armed Bluff")

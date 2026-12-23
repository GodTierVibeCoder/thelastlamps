extends GutTest
## Phase 2 Headless Scene Integration GUT Tests:
## Verifies the 480x270 Over-the-Shoulder CombatScene layout, Optical Focus/Defocus shader
## uniform updates, party head-turn poses, zero-scroll pinned-parchment 6-Slot Codebook,
## absence of numeric Sanity/Nerve/Doubt bars, TIGHT/BROAD toggles, deterministic hover
## previews (Glance Arrow & Delay Tick), perforated Passphrase stubs, and Bluff Key flow.

const COMBAT_SCENE_PATH := "res://src/scenes/combat/combat_scene.tscn"


func _instantiate_combat_scene(options: Dictionary = {}) -> CombatScene:
	var packed: PackedScene = load(COMBAT_SCENE_PATH)
	assert_not_null(packed, "CombatScene .tscn must load cleanly")
	var scene: CombatScene = packed.instantiate()
	add_child_autofree(scene)
	if not options.is_empty():
		scene.setup_vertical_slice_encounter(options)
	return scene


func _collect_descendants(root: Node) -> Array[Node]:
	var all: Array[Node] = []
	for child in root.get_children():
		all.append(child)
		all.append_array(_collect_descendants(child))
	return all


func test_combat_scene_meets_480x270_zero_scroll_and_no_sanity_bar_constraints() -> void:
	var scene := _instantiate_combat_scene()
	assert_eq(scene.size, Vector2(480.0, 270.0), "CombatScene must target 480x270 native viewport")
	assert_not_null(scene.engine, "CombatScene must initialize CombatEngine")
	assert_not_null(scene.gaze_overlay, "CombatScene must mount GazeOverlay")
	assert_not_null(scene.canal_backdrop, "CombatScene must mount CanalBackdrop")
	assert_not_null(scene.card_decor, "CombatScene must mount parchment CodebookCardDecor")

	# Hard UI rules: zero ScrollContainers (zero-scroll index card) and zero ProgressBar/Range Sanity bars
	for node in _collect_descendants(scene):
		assert_false(node is ScrollContainer, "6-Slot Codebook HUD must be zero-scroll")
		assert_false(node is ProgressBar, "HUD must never render numeric Sanity/Nerve/Doubt bars")

	# Verify dialect slang loaded from /data/dialect_decks.json (not hardcoded placeholders)
	var hold_slang: Label = scene.slot_widgets[CodebookLedger.SLOT_HOLD]["slang_label"]
	assert_eq(
		hold_slang.text,
		scene.engine.state.codebook.get_slot_shout_text(CodebookLedger.SLOT_HOLD)
	)
	assert_ne(hold_slang.text, "HOLD", "Slang label should display loaded dialect deck text")


func test_focus_defocus_shader_and_party_head_turns_respond_to_gaze_and_hover() -> void:
	var scene := _instantiate_combat_scene({"fog_hold_for_comp_a": true})
	scene.set_selected_ally("COMPANION_A")

	# Baseline: STALKER_02 is watched by COMPANION_A -> sharp focus (1.0), zero preview blur, head facing right!
	assert_almost_eq(scene.get_enemy_focus_amount("STALKER_02"), 1.0, 0.001)
	assert_almost_eq(scene.get_enemy_preview_blur("STALKER_02"), 0.0, 0.001)
	assert_eq(scene.get_party_pose_tag("COMPANION_A"), "watch_right")

	# Hovering foggy HOLD [SHOUT] previews Glance Arrow -> COMPANION_A turns head back (glance_protag)
	# and STALKER_02 live-blurs (preview_blur == 1.0)!
	var shout_preview := scene.set_hover_command(
		CommandChannel.make_coded_callout("COMPANION_A", CodebookLedger.SLOT_HOLD)
	)
	assert_true(bool(shout_preview["will_trigger_glance_arrow"]))
	assert_true(scene.gaze_overlay.is_showing_glance_arrow(), "GazeOverlay must draw Glance Arrow on foggy Shout")
	assert_false(scene.gaze_overlay.is_showing_delay_tick())
	assert_eq(scene.get_party_pose_tag("COMPANION_A"), "glance_protag", "Ally head must turn toward Protagonist on Glance preview")
	assert_almost_eq(scene.get_enemy_preview_blur("STALKER_02"), 1.0, 0.001, "Exposed Slip must preview optical defocus")
	assert_true(scene.hover_status_label.text.contains("GLANCE ARROW"))

	# Hovering foggy HOLD [SIGN] previews Delay Tick WITHOUT breaking Gaze or defocusing STALKER_02!
	var sign_preview := scene.set_hover_command(
		CommandChannel.make_hand_signal("COMPANION_A", CodebookLedger.SLOT_HOLD)
	)
	assert_true(bool(sign_preview["will_trigger_delay_tick"]))
	assert_false(bool(sign_preview["will_break_gaze"]))
	assert_true(scene.gaze_overlay.is_showing_delay_tick(), "GazeOverlay must draw Delay Tick on foggy Hand Sign")
	assert_eq(scene.get_party_pose_tag("COMPANION_A"), "watch_right", "Foggy Hand Sign keeps ally focused on Slip")
	assert_almost_eq(scene.get_enemy_preview_blur("STALKER_02"), 0.0, 0.001)
	assert_true(scene.hover_status_label.text.contains("DELAY TICK"))

	scene.clear_hover_command()
	assert_false(scene.gaze_overlay.is_showing_delay_tick())

	# Dropping Gaze to LANE_REAR snaps STALKER_02 into full Optical Defocus (focus_amount == 0.0)!
	scene.assign_gaze_lock("COMPANION_A", "LANE_REAR")
	assert_almost_eq(scene.get_enemy_focus_amount("STALKER_02"), 0.0, 0.001, "Unwatched Slip must defocus to 0.0")
	assert_true(scene.gaze_overlay.unwatched_unit_ids.has("STALKER_02"))
	assert_eq(scene.get_party_pose_tag("COMPANION_A"), "glance_protag")

	# Re-locking Gaze snaps STALKER_02 sharply back into focus (1.0)!
	scene.assign_gaze_lock("COMPANION_A", "STALKER_02")
	assert_almost_eq(scene.get_enemy_focus_amount("STALKER_02"), 1.0, 0.001, "Re-watched Slip must snap back to 1.0 focus")


func test_tight_broad_toggle_updates_codebook_and_tunnel_vision_hover_preview() -> void:
	var scene := _instantiate_combat_scene({"tunnel_vision_comp_a": true})
	scene.set_selected_ally("COMPANION_A")

	var width_btn: Button = scene.slot_widgets[CodebookLedger.SLOT_BREAK]["width_btn"]
	assert_eq(width_btn.text, CodebookLedger.WIDTH_TIGHT)

	var tight_preview := scene.set_hover_command(
		CommandChannel.make_hand_signal("COMPANION_A", CodebookLedger.SLOT_BREAK, "STALKER_01", CodebookLedger.WIDTH_TIGHT)
	)
	assert_true(bool(tight_preview["will_miss_tunnel_vision"]))
	assert_true(scene.hover_status_label.text.contains("TUNNEL VISION"))

	assert_eq(scene.toggle_slot_width(CodebookLedger.SLOT_BREAK), CodebookLedger.WIDTH_BROAD)
	assert_eq(width_btn.text, CodebookLedger.WIDTH_BROAD)
	var broad_preview := scene.set_hover_command(
		CommandChannel.make_hand_signal("COMPANION_A", CodebookLedger.SLOT_BREAK, "STALKER_01", CodebookLedger.WIDTH_BROAD)
	)
	assert_false(bool(broad_preview["will_miss_tunnel_vision"]))


func test_interactive_bluff_key_to_fake_shout_and_passphrase_stub_tearing() -> void:
	var scene := _instantiate_combat_scene({"demo_fog_tool_for_comp_b": false})

	scene.set_selected_ally("COMPANION_B")
	assert_true(scene.bluff_shout_btn.disabled, "Bluff Shout button starts disabled until Bluff Key armed")

	# Turn 1: Flash BLUFF_KEY to COMPANION_B
	scene.execute_command_turn(CommandChannel.make_bluff_key_sign("COMPANION_B"))
	assert_false(scene.bluff_shout_btn.disabled, "Bluff Shout button enables once Bluff Key armed")
	assert_eq(scene.top_turn_label.text, "[TURN 02]")
	assert_eq(scene.get_party_pose_tag("COMPANION_B"), "glance_protag", "COMPANION_B looking at Protagonist after Bluff Key")

	# Hovering Bluff Shout previews Listener bait
	var bluff_preview := scene.set_hover_command(
		CommandChannel.make_tactical_bluff("COMPANION_B", CodebookLedger.SLOT_HOLD, "LISTENER_01")
	)
	assert_true(bool(bluff_preview["will_bait_listener"]))
	assert_true(scene.gaze_overlay.is_showing_bluff_bait())

	# Turn 2: Execute fake HOLD bluff -> Listener baited, ink stamps update, button resets to UNARMED
	var res := scene.execute_command_turn(
		CommandChannel.make_tactical_bluff("COMPANION_B", CodebookLedger.SLOT_HOLD, "LISTENER_01")
	)
	assert_eq(res["baited_reactions"].size(), 1)
	assert_true(scene.bluff_shout_btn.disabled, "Bluff Shout button disables after invert flag consumed")
	var hold_ink_lbl: Label = scene.slot_widgets[CodebookLedger.SLOT_HOLD]["ink_label"]
	assert_true(hold_ink_lbl.text.contains("RED_"), "HUD ink stamp reflects RED_UNDERLINE after exposure")

	# Spending a Passphrase tears away the first perforated stub on the parchment card!
	assert_true(scene.pass_stub_labels[0].visible)
	scene.engine.state.codebook.consume_passphrase("COMPANION_A")
	scene.set_selected_ally("COMPANION_A")
	assert_false(scene.pass_stub_labels[0].visible, "Spent Passphrase stub must tear away from bottom strip")
	assert_true(scene.pass_stub_labels[1].visible)

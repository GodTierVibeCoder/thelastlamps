extends GutTest
## Phase 6 GUT Tests — Tampion Pixel-Art Spritesheets, LeadSelectScene,
## NpcEncounterOverlay, and CombatScene Multi-Phase Avatar Boss Integration.


func test_tampion_leads_avatar_bosses_and_stub_walker_spritesheets_load() -> void:
	var leads := AsepriteSheet.new()
	assert_true(leads.load_from_file("res://assets/sprites/tampion_leads_sheet.json"))
	assert_eq(leads.tags.size(), 5, "All 5 Playable Leads must exist in tampion_leads_sheet.")
	var leads_img := Image.load_from_file(ProjectSettings.globalize_path(leads.image_path))
	assert_not_null(leads_img)
	var leads_frames := AsepriteSpriteFrames.build(leads, ImageTexture.create_from_image(leads_img), true)
	assert_true(leads_frames.has_animation("tessa"))
	assert_true(leads_frames.has_animation("joram"))

	var avatars := AsepriteSheet.new()
	assert_true(avatars.load_from_file("res://assets/sprites/avatar_bosses_sheet.json"))
	assert_eq(avatars.tags.size(), 4, "All 4 Rival Avatars must exist in avatar_bosses_sheet.")
	var av_img := Image.load_from_file(ProjectSettings.globalize_path(avatars.image_path))
	assert_not_null(av_img)
	var av_frames := AsepriteSpriteFrames.build(avatars, ImageTexture.create_from_image(av_img), true)
	assert_true(av_frames.has_animation("the_parhelion"))
	assert_true(av_frames.has_animation("the_overgraft"))

	var stub := AsepriteSheet.new()
	assert_true(stub.load_from_file("res://assets/sprites/stub_walker_sheet.json"))
	assert_true(stub.tags.has("idle"))


func test_lead_select_npc_overlay_and_avatar_boss_combat_scene_constraints() -> void:
	var lead_scene := LeadSelectScene.new()
	add_child_autofree(lead_scene)
	assert_eq(lead_scene.size, Vector2(480.0, 270.0), "LeadSelectScene must target native 480x270.")
	assert_eq(_count_nodes_of_type(lead_scene, "ScrollContainer"), 0, "Zero ScrollContainers allowed on LeadSelectScene.")
	assert_eq(_count_nodes_of_type(lead_scene, "ProgressBar"), 0, "Zero Sanity/ProgressBars allowed on LeadSelectScene.")

	# Switch through leads and verify opening briefing & CampaignState update cleanly
	lead_scene.select_lead("JORAM")
	assert_eq(lead_scene.active_campaign.lead_id, "JORAM")
	assert_eq(lead_scene.active_campaign.get_anchor_weight(), 1)
	lead_scene.select_lead("CLARA")
	assert_true(lead_scene.active_campaign.knows_mortal_name("THE_RED_INDENTURE"))

	# Launch ExplorationScene & open NpcEncounterOverlay
	var exp_scene := lead_scene.launch_dry_sluices()
	assert_not_null(exp_scene)
	assert_true(exp_scene.open_npc_encounter("NPC_SLUICE_SCAVENGER"))
	assert_true(exp_scene.npc_overlay.visible)
	assert_eq(_count_nodes_of_type(exp_scene.npc_overlay, "ScrollContainer"), 0)
	var npc_res := exp_scene.npc_overlay.choose_by_id("DECEIVE_OPSEC_D20", 14)
	assert_true(bool(npc_res["ok"]))
	assert_true(exp_scene.active_campaign.knows_mortal_name("THE_CAST_TONGUE"))

	# Launch Avatar Boss Fight (The Parhelion) & verify Naming Disruption button + phase drop!
	var boss_scene := lead_scene.launch_avatar_boss("THE_PARHELION")
	assert_not_null(boss_scene)
	assert_true(boss_scene.avatar_banner_label.visible, "Avatar phase banner must show during Avatar boss fight.")
	assert_true(boss_scene.naming_btn.visible, "Naming button must show when Mortal True Name is known.")
	assert_false(boss_scene.naming_btn.disabled)
	assert_true(boss_scene.avatar_banner_label.text.contains("WITNESS BEAM"))

	var dis_res := boss_scene.trigger_mortal_name_disruption(18)
	assert_true(bool(dis_res["ok"]))
	assert_true(bool(dis_res["disruption"]["succeeded"]))
	assert_true(boss_scene.avatar_banner_label.text.contains("FURNACE EXPOSED"), "Phase banner must update live after Naming Disruption.")


func _count_nodes_of_type(node: Node, type_name: String) -> int:
	var total := 1 if node.is_class(type_name) else 0
	for child in node.get_children():
		total += _count_nodes_of_type(child, type_name)
	return total

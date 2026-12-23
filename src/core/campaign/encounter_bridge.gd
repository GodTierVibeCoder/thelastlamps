class_name EncounterBridge
extends RefCounted
## Pure headless Exploration <-> Combat state handoff bridge.
## Builds live CombatState from current ExplorationState + CodebookLedger + CampaignState,
## applies Turn 1 Doorway Scouting pre-locks / free signs or 0-Gaze Ambushes, and commits
## Victory / Defeat / Retreat outcomes (HP, Nerve/Doubt, floor_knowledge, finite salvage,
## patrol removal, and Rival Avatar Anchor awards) back into Exploration & Campaign state.
## Zero Node or UI imports; zero hardcoded lore prose.

const OUTCOME_VICTORY := "VICTORY"
const OUTCOME_DEFEAT := "DEFEAT"
const OUTCOME_RETREAT := "RETREAT"


static func build_room_combat_state(
	exp_engine: ExplorationEngine,
	codebook: CodebookLedger,
	game_data: GameData,
	patrol_ids: Array[String] = [],
	options: Dictionary = {}
) -> Dictionary:
	var exp_state := exp_engine.state
	var is_boss := bool(options.get("is_boss", false))
	var boss_avatar_id := String(options.get("boss_avatar_id", ""))
	var force_zero_gaze := bool(options.get("is_zero_gaze_ambush", false))

	var cs := CombatState.new()
	cs.district_id = exp_state.district_id
	cs.room_id = exp_state.current_room_id
	cs.room_exposure = exp_state.room_exposure
	cs.lantern_lit = exp_state.lantern_lit
	cs.floor_knowledge = exp_state.floor_knowledge.duplicate(true)
	cs.codebook = codebook if codebook != null else CodebookLedger.new(game_data.get_dialect_deck("BENCH_MARK_CANT"), exp_state.protagonist_id, 3)
	cs.psychology = exp_state.psychology
	cs.known_mortal_names = exp_state.known_mortal_names.duplicate()

	for item_k in exp_state.inventory.keys():
		cs.add_combat_item(String(item_k), int(exp_state.inventory[item_k]))

	# Register party members preserving current HP, traits, and lanes
	for i in range(exp_state.party_order.size()):
		var uid := exp_state.party_order[i]
		var src_u: CombatUnit = exp_state.party_units.get(uid, null)
		if src_u == null:
			continue
		src_u.lane = CombatUnit.LANE_REAR if i >= 2 else CombatUnit.LANE_FRONT
		cs.add_unit(src_u)

	# Build enemy roster from Boss or active room Patrols
	var engaged_patrol_ids: Array[String] = []
	if is_boss and not boss_avatar_id.is_empty():
		var av_prof := game_data.get_rival_avatar(boss_avatar_id)
		if not av_prof.is_empty():
			cs.add_unit(CombatUnit.create_enemy(boss_avatar_id, av_prof, CombatUnit.LANE_FRONT))
		var escort_id := _boss_escort_archetype(boss_avatar_id)
		var esc_prof := game_data.get_enemy_archetype(escort_id)
		if not esc_prof.is_empty():
			cs.add_unit(CombatUnit.create_enemy("%s_1" % escort_id, esc_prof, CombatUnit.LANE_MID))
	else:
		var matched_patrols: Array[Dictionary] = []
		for p in exp_state.patrols:
			var pid := String(p.get("patrol_id", ""))
			if not patrol_ids.is_empty():
				if patrol_ids.has(pid):
					matched_patrols.append(p)
			elif String(p.get("room_id", "")) == exp_state.current_room_id:
				matched_patrols.append(p)

		for idx in range(matched_patrols.size()):
			var p: Dictionary = matched_patrols[idx]
			var pid := String(p.get("patrol_id", "PATROL_%d" % (idx + 1)))
			engaged_patrol_ids.append(pid)
			var eid := String(p.get("enemy_id", "SLIP_STALKER"))
			var e_prof := game_data.get_enemy(eid)
			if e_prof.is_empty():
				e_prof = game_data.get_enemy_by_archetype_type(String(p.get("archetype", CombatUnit.ARCHETYPE_SIGHT_SENSITIVE)))
			var unit_id := "%s_%d" % [eid, idx + 1]
			cs.add_unit(CombatUnit.create_enemy(unit_id, e_prof, CombatUnit.LANE_FRONT))

			# Tactical depth: pair single room Listener or Mimic with a flanking Slip so Sight vs. Sound stays active!
			if matched_patrols.size() == 1 and eid != "SLIP_STALKER":
				var slip_prof := game_data.get_enemy_archetype("SLIP_STALKER")
				if not slip_prof.is_empty():
					cs.add_unit(CombatUnit.create_enemy("SLIP_ESCORT_1", slip_prof, CombatUnit.LANE_FRONT))

		# Fallback if triggered by Forged Ambush in a cleared room
		if cs.enemy_order.is_empty():
			var slip_prof := game_data.get_enemy_archetype("SLIP_STALKER")
			cs.add_unit(CombatUnit.create_enemy("AMBUSH_SLIP_1", slip_prof, CombatUnit.LANE_FRONT))
			var mimic_prof := game_data.get_enemy_archetype("STUB_WALKER_MIMIC")
			if not mimic_prof.is_empty():
				cs.add_unit(CombatUnit.create_enemy("AMBUSH_MIMIC_1", mimic_prof, CombatUnit.LANE_MID))

	# Resolve Turn 1 Gaze setup: 0-Gaze Ambush vs. Scouted Pre-Lock vs. Standard Marching Watch lock
	var handoff_res: Dictionary = {"applied": false, "is_zero_gaze_ambush": false}
	if force_zero_gaze or bool(exp_state.pending_combat_setup.get("is_zero_gaze_ambush", false)):
		cs.gaze_graph.clear()
		exp_state.pending_combat_setup.clear()
		handoff_res = {"applied": true, "is_zero_gaze_ambush": true, "pre_locked_count": 0, "free_sign_applied": false}
	elif not exp_state.pending_combat_setup.is_empty():
		# Remap placeholder pre_locked_gaze targets onto real spawned enemy IDs if needed
		_remap_pending_gaze_targets(exp_state.pending_combat_setup, cs)
		handoff_res = exp_engine.apply_pending_combat_setup(cs)
	else:
		_apply_default_marching_gaze(exp_state, cs, boss_avatar_id)

	# Ensure Turn 1 solid state matches starting Gaze locks
	for eid in cs.enemy_order:
		var eu := cs.get_unit(eid)
		if eu != null and eu.archetype == CombatUnit.ARCHETYPE_SIGHT_SENSITIVE:
			eu.is_solid = cs.gaze_graph.get_gaze_count(eid, cs.units) >= 1

	return {
		"combat_state": cs,
		"engaged_patrol_ids": engaged_patrol_ids,
		"is_boss": is_boss,
		"boss_avatar_id": boss_avatar_id,
		"handoff": handoff_res,
	}


static func commit_combat_outcome(
	combat_state: CombatState,
	exp_state: ExplorationState,
	campaign: CampaignState,
	outcome_type: String,
	engaged_patrol_ids: Array[String],
	event_logger: EventLogger,
	options: Dictionary = {}
) -> Dictionary:
	if combat_state == null or exp_state == null:
		return {"ok": false, "reason": "MISSING_STATE"}

	var is_boss := bool(options.get("is_boss", false))
	var boss_avatar_id := String(options.get("boss_avatar_id", ""))
	var shatter_anchor := bool(options.get("shatter_anchor", false))

	# 1. Sync persistent OpSec knowledge, exposure, inventory, and party HP back to ExplorationState!
	exp_state.room_exposure = combat_state.room_exposure
	exp_state.lantern_lit = combat_state.lantern_lit
	for fk_key in ["burned_shouts", "clocked_shouts", "burned_signs", "mimic_voice_samples", "leaked_names"]:
		if combat_state.floor_knowledge.has(fk_key):
			exp_state.floor_knowledge[fk_key] = combat_state.floor_knowledge[fk_key].duplicate(true)
	for item_k in combat_state.combat_inventory.keys():
		exp_state.inventory[String(item_k)] = int(combat_state.combat_inventory[item_k])
	for uid in combat_state.party_order:
		var cu := combat_state.get_unit(uid)
		var eu := exp_state.get_party_unit(uid)
		if cu != null and eu != null:
			eu.hp = cu.hp
			eu.is_alive = cu.is_alive
			eu.active_nerve_states = cu.active_nerve_states.duplicate()
			eu.active_doubt_states = cu.active_doubt_states.duplicate()

	var salvage_gained := 0
	var patrols_cleared: Array[String] = []
	var boss_defeat_report: Dictionary = {}

	match outcome_type:
		OUTCOME_VICTORY:
			# Remove defeated room patrols permanently (finite encounters, zero grinding!)
			if not engaged_patrol_ids.is_empty():
				var remaining: Array[Dictionary] = []
				for p in exp_state.patrols:
					var pid := String(p.get("patrol_id", ""))
					if engaged_patrol_ids.has(pid):
						patrols_cleared.append(pid)
					else:
						remaining.append(p)
				exp_state.patrols = remaining
				salvage_gained += patrols_cleared.size()

			if is_boss and not boss_avatar_id.is_empty():
				salvage_gained += 2
				if campaign != null:
					boss_defeat_report = campaign.on_avatar_defeated(boss_avatar_id, shatter_anchor)

			exp_state.salvage_count += salvage_gained
			if event_logger != null:
				event_logger.record_evidence(
					exp_state.current_room_id,
					"ENCOUNTER_CLEARED_%s" % (boss_avatar_id if is_boss else exp_state.current_room_id),
					exp_state.protagonist_id,
					{"patrols_cleared": patrols_cleared, "salvage_gained": salvage_gained, "is_boss": is_boss}
				)
		OUTCOME_RETREAT:
			exp_state.room_exposure += 2
			if event_logger != null:
				event_logger.record_friction(
					"TACTICAL_RETREAT",
					exp_state.protagonist_id,
					{"room_id": exp_state.current_room_id, "exposure_added": 2}
				)
		OUTCOME_DEFEAT:
			if event_logger != null:
				event_logger.record_friction(
					"PARTY_DEFEATED",
					exp_state.protagonist_id,
					{"room_id": exp_state.current_room_id}
				)

	# 2. Mirror updated ExplorationState back into CampaignState
	if campaign != null:
		campaign.salvage_count = exp_state.salvage_count
		campaign.room_exposure = exp_state.room_exposure
		campaign.inventory = exp_state.inventory.duplicate(true)
		for fk_key in ["burned_shouts", "clocked_shouts", "burned_signs", "mimic_voice_samples", "leaked_names"]:
			if exp_state.floor_knowledge.has(fk_key):
				campaign.floor_knowledge[fk_key] = exp_state.floor_knowledge[fk_key].duplicate(true)

	return {
		"ok": true,
		"outcome": outcome_type,
		"salvage_gained": salvage_gained,
		"patrols_cleared": patrols_cleared,
		"remaining_patrols_on_floor": exp_state.patrols.size(),
		"boss_defeat": boss_defeat_report,
		"party_wiped": (outcome_type == OUTCOME_DEFEAT),
	}


static func _remap_pending_gaze_targets(setup: Dictionary, cs: CombatState) -> void:
	if cs.enemy_order.is_empty():
		return
	var gaze_map: Dictionary = setup.get("pre_locked_gaze", {})
	var updated: Dictionary = {}
	var enemy_idx := 0
	for wid_v in gaze_map.keys():
		var wid := String(wid_v)
		var resolved_wid := wid
		if cs.get_unit(resolved_wid) == null:
			if wid == "PROTAGONIST":
				resolved_wid = cs.protagonist_id
			elif wid == "COMPANION_A" and cs.party_order.size() > 1:
				resolved_wid = cs.party_order[1]
			elif wid == "COMPANION_B" and cs.party_order.size() > 2:
				resolved_wid = cs.party_order[2]
		var tid := String(gaze_map[wid_v])
		if cs.get_unit(tid) == null:
			tid = cs.enemy_order[enemy_idx % cs.enemy_order.size()]
			enemy_idx += 1
		updated[resolved_wid] = tid
	setup["pre_locked_gaze"] = updated

	var free_sign: Dictionary = setup.get("free_pre_combat_sign", {})
	if not free_sign.is_empty():
		var aid := String(free_sign.get("target_ally_id", ""))
		if cs.get_unit(aid) == null and cs.party_order.size() > 1:
			free_sign["target_ally_id"] = cs.party_order[1]
			setup["free_pre_combat_sign"] = free_sign


static func _apply_default_marching_gaze(exp_state: ExplorationState, cs: CombatState, boss_avatar_id: String) -> void:
	if cs.enemy_order.is_empty():
		return
	var sight_enemies: Array[String] = []
	for eid in cs.enemy_order:
		var eu := cs.get_unit(eid)
		if eu != null and (eu.archetype == CombatUnit.ARCHETYPE_SIGHT_SENSITIVE or eu.archetype == CombatUnit.ARCHETYPE_AVATAR):
			sight_enemies.append(eid)
	var target_pool: Array[String] = sight_enemies if not sight_enemies.is_empty() else cs.enemy_order
	for i in range(cs.party_order.size()):
		var uid := cs.party_order[i]
		var u := cs.get_unit(uid)
		if u == null or not u.is_alive or u.is_blind or u.base_gaze_locks <= 0:
			continue
		var tid := target_pool[i % target_pool.size()]
		var mirror := (tid == AvatarBossAI.AVATAR_PARHELION and exp_state.has_item("BRASS_PLUMB_MIRROR"))
		cs.gaze_graph.set_gaze(u, tid, 0, mirror, false)


static func _boss_escort_archetype(avatar_id: String) -> String:
	match avatar_id:
		AvatarBossAI.AVATAR_CAST_TONGUE:
			return "BELL_EAR_LISTENER"
		AvatarBossAI.AVATAR_RED_INDENTURE:
			return "STUB_WALKER_MIMIC"
		_:
			return "SLIP_STALKER"

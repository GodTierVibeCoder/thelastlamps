class_name ExplorationEngine
extends RefCounted
## Pure headless Phase 4 Top-Down Exploration simulation core.
## Implements Marching Watch roles, SPRINT/CREEP noise & patrol ticks, Doorway Scouting
## (raw sensory cues + Turn 1 Pre-Locked Gaze & free Hand Sign), Sensory Scavenging
## (LAMP_SWEEP, PROBE_AND_TAP, BLIND_TOUCH wired to D20Resolver + finite Salvage),
## Physical Breadcrumbs & off-screen Enemy Forgery (0-Gaze Ambush), and Hand-Drawn Map sketching.
## Zero Node/UI imports and zero hardcoded narrative prose.

const SCAVENGE_LAMP_SWEEP := "LAMP_SWEEP"
const SCAVENGE_PROBE_AND_TAP := "PROBE_AND_TAP"
const SCAVENGE_BLIND_TOUCH := "BLIND_TOUCH"

const BREADCRUMB_CHALK := "WAXED_CHALK"
const BREADCRUMB_TWINE := "KNOTTED_TWINE"
const BREADCRUMB_PINS := "IRON_FORGERY_PINS"

const ANOMALY_BACKWARDS_CHALK := "BACKWARDS_CHALK_STROKE"
const ANOMALY_WRONG_HANDED_KNOT := "WRONG_HANDED_KNOT"

var map: LdtkMap
var state: ExplorationState
var game_data: GameData
var event_logger: EventLogger
var d20_resolver: D20Resolver
var _next_breadcrumb_seq: int = 1


func _init(
	ldtk_map: LdtkMap,
	exploration_state: ExplorationState = null,
	data_store: GameData = null,
	logger: EventLogger = null,
	resolver: D20Resolver = null
) -> void:
	map = ldtk_map
	state = exploration_state if exploration_state != null else ExplorationState.new()
	game_data = data_store
	event_logger = logger if logger != null else EventLogger.new()
	d20_resolver = resolver if resolver != null else D20Resolver.new(404)
	_bootstrap_from_map()


func _bootstrap_from_map() -> void:
	if map == null or not map.is_loaded:
		return

	if state.current_room_id.is_empty() or not map.has_room(state.current_room_id):
		var spawn := map.find_entity_by_field("spawn_id", "SPAWN_NORTH_GATE")
		if not spawn.is_empty():
			state.current_room_id = String(spawn["room_id"])
			state.party_cell = spawn["entity"]["grid"]
		else:
			var rids := map.get_room_ids()
			if not rids.is_empty():
				state.current_room_id = rids[0]
				state.party_cell = Vector2i(2, 2)

	var cur_room := map.get_room(state.current_room_id)
	if not cur_room.is_empty():
		state.district_id = String(cur_room.get("district_id", state.district_id))
	event_logger.set_context(state.district_id, state.current_room_id, state.step_count)

	if not state.patrols_initialized:
		if state.patrols.is_empty():
			for rid in map.get_room_ids():
				for ent in map.get_entities(rid, "EnemyPatrol"):
					var fields: Dictionary = ent.get("fields", {})
					state.patrols.append({
						"patrol_id": String(fields.get("patrol_id", ent.get("iid", "PATROL"))),
						"room_id": rid,
						"cell": ent["grid"],
						"archetype": String(fields.get("archetype", CombatUnit.ARCHETYPE_SIGHT_SENSITIVE)),
						"enemy_id": String(fields.get("enemy_id", "SLIP_STALKER")),
						"patrol_ticks": 0,
						"alerted": false,
						"alert_source": "",
					})
		state.patrols_initialized = true

	# Ensure party_cell is walkable in the active room (critical when starting in non-R1 Lead opening rooms)
	if not map.is_walkable(state.current_room_id, state.party_cell):
		state.party_cell = _find_safe_room_cell(state.current_room_id)


func _find_safe_room_cell(room_id: String) -> Vector2i:
	var spawns := map.get_entities(room_id, "PlayerSpawn")
	if not spawns.is_empty():
		var sg: Vector2i = spawns[0]["grid"]
		if map.is_walkable(room_id, sg):
			return sg
	var room := map.get_room(room_id)
	var gw := int(room.get("grid_width", 12))
	var gh := int(room.get("grid_height", 8))
	var fallback := Vector2i(2, 1)
	var found_fallback := false
	for y in range(1, gh - 1):
		for x in range(1, gw - 1):
			var c := Vector2i(x, y)
			if not map.is_walkable(room_id, c):
				continue
			if not found_fallback:
				fallback = c
				found_fallback = true
			var too_close := false
			for p in state.patrols:
				if String(p.get("room_id", "")) == room_id:
					var pc: Vector2i = p["cell"]
					if absi(pc.x - c.x) + absi(pc.y - c.y) <= 2:
						too_close = true
						break
			if not too_close:
				return c
	return fallback


func set_pace(new_pace: String) -> String:
	if new_pace == ExplorationState.PACE_SPRINT:
		state.pace = ExplorationState.PACE_SPRINT
	else:
		state.pace = ExplorationState.PACE_CREEP
	return state.pace


func toggle_pace() -> String:
	return set_pace(
		ExplorationState.PACE_SPRINT
		if state.pace == ExplorationState.PACE_CREEP
		else ExplorationState.PACE_CREEP
	)


func assign_marching_watch(role: String, unit_id: String) -> Dictionary:
	if role != ExplorationState.WATCH_POINT and role != ExplorationState.WATCH_REARGUARD and role != ExplorationState.WATCH_LISTENER:
		return {"ok": false, "reason": "INVALID_WATCH_ROLE"}
	var previous_holder := String(state.marching_watch.get(role, ""))
	# Swap if unit already holds another role so roles stay distinct.
	for r in state.marching_watch.keys():
		if String(state.marching_watch[r]) == unit_id and String(r) != role:
			state.marching_watch[r] = previous_holder
	state.marching_watch[role] = unit_id
	return {"ok": true, "role": role, "unit_id": unit_id, "marching_watch": state.marching_watch.duplicate(true)}


func move_step(direction: Vector2i) -> Dictionary:
	if direction == Vector2i.ZERO:
		return {"moved": false, "reason": "ZERO_DIRECTION"}
	var norm_dir := Vector2i(clampi(direction.x, -1, 1), clampi(direction.y, -1, 1))
	state.facing = norm_dir

	var max_tiles := 2 if state.pace == ExplorationState.PACE_SPRINT else 1
	var tiles_moved := 0
	var hit_wall := false
	var stepped_water := false
	var triggered_ambush := false
	var sniffed_forgery_ids: Array[String] = []
	var alerted_patrol_ids: Array[String] = []
	var advanced_stalker_ids: Array[String] = []
	var contact_patrol_ids: Array[String] = []

	for _i in range(max_tiles):
		var next_cell := state.party_cell + norm_dir
		if not map.is_walkable(state.current_room_id, next_cell):
			hit_wall = true
			break
		state.party_cell = next_cell
		tiles_moved += 1
		state.step_count += 1
		event_logger.set_context(state.district_id, state.current_room_id, state.step_count)

		if map.has_tile_flag(state.current_room_id, state.party_cell, LdtkMap.FLAG_WATER):
			stepped_water = true
			_emit_noise_ripple(state.current_room_id, state.party_cell, 3, "TILE_WATER_SPLASH", alerted_patrol_ids, false)

		# Check for forged breadcrumb trap on this tile.
		var crumb_check := _check_forged_breadcrumb_at_party()
		if bool(crumb_check.get("ambush", false)):
			triggered_ambush = true
			break
		for sid in crumb_check.get("sniffed_ids", []):
			sniffed_forgery_ids.append(String(sid))

		# Check for patrol contact (Manhattan distance <= 1) unless paused in alcove.
		if not state.patrols_paused_in_alcove:
			var nearby := get_contact_patrol_ids(1)
			if not nearby.is_empty():
				contact_patrol_ids = nearby
				break

		# Stop early if stepping onto a Doorway or SpeculatorAlcove tile.
		if not get_doorway_at(state.party_cell).is_empty() or not get_alcove_at(state.party_cell).is_empty():
			break

	if tiles_moved > 0:
		if state.pace == ExplorationState.PACE_SPRINT:
			state.room_exposure += 1
			_emit_noise_ripple(state.current_room_id, state.party_cell, 5, "SPRINT_FOOTSTEPS", alerted_patrol_ids, true)
		elif not state.patrols_paused_in_alcove:
			# CREEP stays silent (except TILE_WATER), but advances roaming Sight-Sensitive Stalker patrol ticks.
			for i in range(state.patrols.size()):
				var p: Dictionary = state.patrols[i]
				if String(p["archetype"]) == CombatUnit.ARCHETYPE_SIGHT_SENSITIVE:
					p["patrol_ticks"] = int(p["patrol_ticks"]) + 1
					state.patrols[i] = p
					advanced_stalker_ids.append(String(p["patrol_id"]))

	return {
		"moved": tiles_moved > 0,
		"tiles_moved": tiles_moved,
		"room_id": state.current_room_id,
		"party_cell": state.party_cell,
		"pace": state.pace,
		"hit_wall": hit_wall,
		"stepped_water": stepped_water,
		"alerted_patrol_ids": alerted_patrol_ids,
		"advanced_stalker_ids": advanced_stalker_ids,
		"triggered_zero_gaze_ambush": triggered_ambush,
		"sniffed_forgery_ids": sniffed_forgery_ids,
		"contact_patrol_ids": contact_patrol_ids,
	}


func get_room_patrols(room_id: String = "") -> Array[Dictionary]:
	var target_room := room_id if not room_id.is_empty() else state.current_room_id
	var found: Array[Dictionary] = []
	for p in state.patrols:
		if String(p.get("room_id", "")) == target_room:
			found.append(p.duplicate(true))
	return found


func get_contact_patrol_ids(max_manhattan: int = 1) -> Array[String]:
	var ids: Array[String] = []
	for p in state.patrols:
		if String(p.get("room_id", "")) != state.current_room_id:
			continue
		var pc: Vector2i = p["cell"]
		var dist := absi(pc.x - state.party_cell.x) + absi(pc.y - state.party_cell.y)
		if dist <= max_manhattan:
			ids.append(String(p.get("patrol_id", "")))
	return ids


func get_doorway_at(cell: Vector2i) -> Dictionary:
	for ent in map.get_entities(state.current_room_id, "Doorway"):
		if ent["grid"] == cell:
			return ent
	return {}


func get_adjacent_doorway() -> Dictionary:
	for ent in map.get_entities(state.current_room_id, "Doorway"):
		var d: Vector2i = ent["grid"]
		var manhattan := absi(d.x - state.party_cell.x) + absi(d.y - state.party_cell.y)
		if manhattan <= 1:
			return ent
	return {}


func get_adjacent_scavenge_node() -> Dictionary:
	for ent in map.get_entities(state.current_room_id, "ScavengeNode"):
		var n: Vector2i = ent["grid"]
		var manhattan := absi(n.x - state.party_cell.x) + absi(n.y - state.party_cell.y)
		if manhattan <= 1:
			return ent
	return {}


func get_alcove_at(cell: Vector2i) -> Dictionary:
	for ent in map.get_entities(state.current_room_id, "SpeculatorAlcove"):
		if ent["grid"] == cell:
			return ent
	return {}


func get_adjacent_alcove() -> Dictionary:
	for ent in map.get_entities(state.current_room_id, "SpeculatorAlcove"):
		var a: Vector2i = ent["grid"]
		var manhattan := absi(a.x - state.party_cell.x) + absi(a.y - state.party_cell.y)
		if manhattan <= 1:
			return ent
	return {}


func scout_doorway(door_id: String) -> Dictionary:
	var door := _find_doorway_in_current_room(door_id)
	if door.is_empty():
		return {"ok": false, "reason": "DOORWAY_NOT_FOUND"}

	var fields: Dictionary = door.get("fields", {})
	var target_room_id := String(fields.get("target_room_id", ""))
	var audio_cue_id := String(fields.get("audio_cue_id", ""))
	var visual_cue_id := String(fields.get("visual_cue_id", ""))

	var audio_data := game_data.get_audio_cue(audio_cue_id) if game_data != null else {}
	var visual_data := game_data.get_visual_cue(visual_cue_id) if game_data != null else {}

	var listen_cues: Array[String] = []
	if not audio_cue_id.is_empty():
		listen_cues.append(String(audio_data.get("text", audio_cue_id)))

	# Passive trait synergy: LISTENER role with ACOUSTIC_EAR confirms Bell-Ear presence without numeric count.
	var listener_unit := state.get_party_unit(String(state.marching_watch.get(ExplorationState.WATCH_LISTENER, "")))
	var listener_detected_bell_ear := false
	if listener_unit != null and listener_unit.has_trait("ACOUSTIC_EAR"):
		for p in state.patrols:
			if String(p["room_id"]) == target_room_id and String(p["archetype"]) == CombatUnit.ARCHETYPE_SOUND_SENSITIVE:
				listener_detected_bell_ear = true
				break

	var peek_cues: Array[String] = []
	if not visual_cue_id.is_empty():
		peek_cues.append(String(visual_data.get("text", visual_cue_id)))

	var report := {
		"ok": true,
		"door_id": door_id,
		"from_room_id": state.current_room_id,
		"target_room_id": target_room_id,
		"audio_cue_id": audio_cue_id,
		"visual_cue_id": visual_cue_id,
		"listen_cues": listen_cues,
		"peek_cues": peek_cues,
		"acoustic_ear_confirmed": listener_detected_bell_ear,
		"grants_turn1_pre_lock_gaze": true,
		"grants_free_pre_combat_sign": true,
	}
	state.scouted_doors[door_id] = report.duplicate(true)

	event_logger.record_room_sighting(
		state.current_room_id,
		"DOORWAY_SCOUT_%s" % door_id,
		String(state.marching_watch.get(ExplorationState.WATCH_POINT, state.protagonist_id)),
		{"door_id": door_id, "target_room_id": target_room_id, "audio_cue_id": audio_cue_id, "visual_cue_id": visual_cue_id}
	)
	return report


func breach_doorway(
	door_id: String,
	pre_locked_gaze: Dictionary = {},
	pre_combat_sign: Dictionary = {}
) -> Dictionary:
	var door := _find_doorway_in_current_room(door_id)
	if door.is_empty():
		return {"ok": false, "reason": "DOORWAY_NOT_FOUND"}

	var fields: Dictionary = door.get("fields", {})
	var target_room_id := String(fields.get("target_room_id", ""))
	if not map.has_room(target_room_id):
		return {"ok": false, "reason": "TARGET_ROOM_MISSING"}

	var was_scouted := state.scouted_doors.has(door_id)
	var old_room := state.current_room_id
	state.current_room_id = target_room_id
	state.party_cell = Vector2i(int(fields.get("target_x", 1)), int(fields.get("target_y", 1)))
	state.step_count += 1
	event_logger.set_context(state.district_id, state.current_room_id, state.step_count)

	# Crossing into a new room advances Binding Promise room counters.
	var fulfilled_promises := state.psychology.advance_room_for_all()

	if was_scouted:
		state.pending_combat_setup = {
			"source": "DOORWAY_SCOUT_BREACH",
			"door_id": door_id,
			"room_id": target_room_id,
			"is_zero_gaze_ambush": false,
			"pre_locked_gaze": pre_locked_gaze.duplicate(true),
			"free_pre_combat_sign": pre_combat_sign.duplicate(true),
		}
	else:
		state.pending_combat_setup = {
			"source": "UNSCOUTED_BREACH",
			"door_id": door_id,
			"room_id": target_room_id,
			"is_zero_gaze_ambush": false,
			"pre_locked_gaze": {},
			"free_pre_combat_sign": {},
		}

	return {
		"ok": true,
		"from_room_id": old_room,
		"to_room_id": target_room_id,
		"party_cell": state.party_cell,
		"was_scouted": was_scouted,
		"fulfilled_promises": fulfilled_promises,
		"pending_combat_setup": state.pending_combat_setup.duplicate(true),
	}


func apply_pending_combat_setup(combat_state: CombatState) -> Dictionary:
	if combat_state == null or state.pending_combat_setup.is_empty():
		return {"applied": false}

	var setup: Dictionary = state.pending_combat_setup.duplicate(true)
	if bool(setup.get("is_zero_gaze_ambush", false)):
		combat_state.gaze_graph.clear()
		state.pending_combat_setup.clear()
		return {
			"applied": true,
			"is_zero_gaze_ambush": true,
			"pre_locked_count": 0,
			"free_sign_applied": false,
		}

	var locked_count := 0
	var gaze_map: Dictionary = setup.get("pre_locked_gaze", {})
	for wid_var in gaze_map.keys():
		var wid := String(wid_var)
		var u := combat_state.get_unit(wid)
		var tid := String(gaze_map[wid_var])
		if u != null and not tid.is_empty():
			var res := combat_state.gaze_graph.set_gaze(u, tid, 0, false, false)
			if bool(res.get("ok", false)):
				locked_count += 1

	var free_sign_applied := false
	var free_sign: Dictionary = setup.get("free_pre_combat_sign", {})
	if not free_sign.is_empty():
		var ally_id := String(free_sign.get("target_ally_id", ""))
		var slot_id := String(free_sign.get("slot_id", ""))
		if not ally_id.is_empty():
			combat_state.record_prior_sign(ally_id)
			if slot_id == CodebookLedger.SLOT_BLUFF_KEY:
				combat_state.set_invert_bluff(ally_id)
			free_sign_applied = true

	state.pending_combat_setup.clear()
	return {
		"applied": true,
		"is_zero_gaze_ambush": false,
		"pre_locked_count": locked_count,
		"free_sign_applied": free_sign_applied,
	}


func build_blind_touch_request(
	node_id: String,
	actor_id: String = "",
	extra_context: Dictionary = {}
) -> Dictionary:
	var node := _find_scavenge_node_in_current_room(node_id)
	if node.is_empty():
		return {}
	var fields: Dictionary = node.get("fields", {})
	var resolved_actor := actor_id if not actor_id.is_empty() else state.protagonist_id
	var trap_dc := int(fields.get("trap_dc", 14))

	var ctx: Dictionary = extra_context.duplicate(true)
	if not ctx.has("pitch_darkness") and not state.lantern_lit:
		ctx["pitch_darkness"] = true
	if state.has_item("OIL_SOAKED_RAG") or state.has_item("LEAD_LINED_DREDGE_HOOK"):
		ctx["proper_tool"] = true

	var mods: Array[Dictionary] = D20Resolver.build_standard_modifiers(ctx)
	var psych_mods := state.psychology.collect_risk_check_modifiers(resolved_actor, ["FOCUS", "STEADY_HAND"] as Array[String])
	for pm in psych_mods:
		mods.append(pm)

	var actor_unit := state.get_party_unit(resolved_actor)
	if actor_unit != null:
		var d20_m: Dictionary = actor_unit.profile_data.get("d20_modifiers", {})
		if d20_m.has("blind_touch_scavenge"):
			mods.append(D20Resolver.make_modifier("BLIND_TOUCH_TRAINING", int(d20_m["blind_touch_scavenge"])))

	var pushes: Array[Dictionary] = [
		D20Resolver.make_push_option("STRIKE_MATCH", 3, "ROOM_EXPOSURE", 1, false),
		D20Resolver.make_push_option("ALLY_SPOT", 2, "DOUBT_SPIKE", 10, false),
	]

	return {
		"check_id": "BLIND_TOUCH_%s" % node_id,
		"title": "BLIND-TOUCH %s" % String(fields.get("display_name", node_id)).to_upper(),
		"node_id": node_id,
		"actor_id": resolved_actor,
		"trigger_category": D20Resolver.TRIGGER_EXPLORATION_GAMBLE,
		"target_dc": trap_dc,
		"modifiers": mods,
		"push_options": pushes,
		"costly_cost_type": "ROOM_EXPOSURE",
		"costly_cost_value": 1,
	}


func scavenge_node(
	node_id: String,
	mode: String,
	actor_id: String = "",
	forced_roll: int = -1,
	extra_context: Dictionary = {}
) -> Dictionary:
	var node := _find_scavenge_node_in_current_room(node_id)
	if node.is_empty():
		return {"ok": false, "reason": "SCAVENGE_NODE_NOT_FOUND"}
	if state.scavenged_nodes.has(node_id):
		return {"ok": false, "reason": "ALREADY_SCAVENGED"}

	var fields: Dictionary = node.get("fields", {})
	var salvage_yield := int(fields.get("salvage_yield", 1))
	var bonus_item := String(fields.get("bonus_item_id", ""))
	var alerted: Array[String] = []

	match mode:
		SCAVENGE_LAMP_SWEEP:
			state.lantern_lit = true
			state.room_exposure += 1
			state.scavenged_nodes[node_id] = true
			state.salvage_count += salvage_yield
			_grant_bonus_item(bonus_item)
			for i in range(state.patrols.size()):
				var p: Dictionary = state.patrols[i]
				if String(p["room_id"]) == state.current_room_id and String(p["archetype"]) == CombatUnit.ARCHETYPE_SIGHT_SENSITIVE:
					p["alerted"] = true
					p["alert_source"] = "LAMP_SWEEP"
					state.patrols[i] = p
					alerted.append(String(p["patrol_id"]))
			event_logger.record_evidence(state.current_room_id, "SCAVENGED_%s" % node_id, state.protagonist_id, {"mode": mode, "salvage": salvage_yield})
			return {
				"ok": true,
				"mode": mode,
				"node_id": node_id,
				"salvage_gained": salvage_yield,
				"bonus_item_id": bonus_item,
				"room_exposure_delta": 1,
				"alerted_patrol_ids": alerted,
			}

		SCAVENGE_PROBE_AND_TAP:
			state.scavenged_nodes[node_id] = true
			state.salvage_count += salvage_yield
			_grant_bonus_item(bonus_item)
			_emit_noise_ripple(state.current_room_id, node["grid"], 4, "PROBE_AND_TAP_CLINK", alerted, true)
			event_logger.record_evidence(state.current_room_id, "SCAVENGED_%s" % node_id, state.protagonist_id, {"mode": mode, "salvage": salvage_yield})
			return {
				"ok": true,
				"mode": mode,
				"node_id": node_id,
				"salvage_gained": salvage_yield,
				"bonus_item_id": bonus_item,
				"noise_emitted": true,
				"alerted_patrol_ids": alerted,
			}

		SCAVENGE_BLIND_TOUCH:
			var req := build_blind_touch_request(node_id, actor_id, extra_context)
			var roll_res := d20_resolver.resolve(req, forced_roll, event_logger)
			return apply_blind_touch_roll_result(node_id, roll_res)

		_:
			return {"ok": false, "reason": "INVALID_SCAVENGE_MODE"}


func apply_blind_touch_roll_result(node_id: String, roll_result: Dictionary) -> Dictionary:
	var node := _find_scavenge_node_in_current_room(node_id)
	if node.is_empty():
		return {"ok": false, "reason": "SCAVENGE_NODE_NOT_FOUND"}
	if state.scavenged_nodes.has(node_id):
		return {"ok": false, "reason": "ALREADY_SCAVENGED"}

	var fields: Dictionary = node.get("fields", {})
	var salvage_yield := int(fields.get("salvage_yield", 1))
	var trap_damage := int(fields.get("trap_damage", 6))
	var bonus_item := String(fields.get("bonus_item_id", ""))
	var outcome := String(roll_result.get("outcome", D20Resolver.OUTCOME_HARD_FAIL))
	var actor_id := String(roll_result.get("actor_id", state.protagonist_id))

	var exposure_added := 0
	var doubt_spiked := false
	for cost in roll_result.get("applied_costs", []):
		if typeof(cost) != TYPE_DICTIONARY:
			continue
		var ctype := String(cost.get("cost_type", ""))
		var cval := int(cost.get("cost_value", 1))
		if ctype == "ROOM_EXPOSURE":
			state.room_exposure += cval
			exposure_added += cval
		elif ctype == "DOUBT_SPIKE":
			var comp_ids: Array[String] = []
			for uid in state.party_order:
				if uid != state.protagonist_id:
					comp_ids.append(uid)
			state.psychology.apply_doubt_spike(comp_ids, cval, "BLIND_TOUCH_COST", event_logger)
			state.psychology.sync_all_to_units(state.party_units)
			doubt_spiked = true

	var salvage_gained := 0
	var damage_taken := 0
	if outcome == D20Resolver.OUTCOME_HARD_FAIL:
		state.scavenged_nodes[node_id] = true
		var actor := state.get_party_unit(actor_id)
		if actor != null:
			var dmg_res := actor.take_damage(trap_damage)
			damage_taken = int(dmg_res["applied"])
			state.psychology.on_unit_damaged(actor, event_logger)
		event_logger.record_friction(actor_id, "BLIND_TOUCH_TRAP_SPRUNG", {"node_id": node_id, "damage": damage_taken})
	else:
		state.scavenged_nodes[node_id] = true
		salvage_gained = salvage_yield + (1 if outcome == D20Resolver.OUTCOME_CRITICAL_SUCCESS else 0)
		state.salvage_count += salvage_gained
		_grant_bonus_item(bonus_item)
		event_logger.record_evidence(state.current_room_id, "SCAVENGED_%s" % node_id, actor_id, {"mode": SCAVENGE_BLIND_TOUCH, "outcome": outcome, "salvage": salvage_gained})

	return {
		"ok": true,
		"mode": SCAVENGE_BLIND_TOUCH,
		"node_id": node_id,
		"outcome": outcome,
		"succeeded": outcome != D20Resolver.OUTCOME_HARD_FAIL,
		"salvage_gained": salvage_gained,
		"bonus_item_id": bonus_item if salvage_gained > 0 else "",
		"trap_sprung": outcome == D20Resolver.OUTCOME_HARD_FAIL,
		"damage_taken": damage_taken,
		"room_exposure_added": exposure_added,
		"doubt_spiked": doubt_spiked,
		"roll_result": roll_result.duplicate(true),
	}


func place_breadcrumb(item_id: String, direction: Vector2i = Vector2i.ZERO) -> Dictionary:
	if item_id != BREADCRUMB_CHALK and item_id != BREADCRUMB_TWINE and item_id != BREADCRUMB_PINS:
		return {"ok": false, "reason": "INVALID_BREADCRUMB_ITEM"}
	if not state.consume_item(item_id, 1):
		return {"ok": false, "reason": "OUT_OF_BREADCRUMB_USES"}

	var marker_dir := direction if direction != Vector2i.ZERO else state.facing
	var bid := "CRUMB_%03d" % _next_breadcrumb_seq
	_next_breadcrumb_seq += 1

	var entry := {
		"id": bid,
		"room_id": state.current_room_id,
		"cell": state.party_cell,
		"item_id": item_id,
		"direction": marker_dir,
		"forged": false,
		"anomaly_code": "",
		"erased": false,
		"verified_safe": false,
	}
	state.breadcrumbs.append(entry)
	event_logger.record_evidence(
		state.current_room_id,
		"BREADCRUMB_PLACED_%s" % bid,
		state.protagonist_id,
		{"item_id": item_id, "cell": [state.party_cell.x, state.party_cell.y]}
	)
	return {"ok": true, "breadcrumb": entry.duplicate(true)}


func advance_offscreen_forgery(only_room_id: String = "") -> Array[Dictionary]:
	var mutated: Array[Dictionary] = []
	for i in range(state.breadcrumbs.size()):
		var crumb: Dictionary = state.breadcrumbs[i]
		var rid := String(crumb["room_id"])
		if not only_room_id.is_empty() and rid != only_room_id:
			continue
		if only_room_id.is_empty() and rid == state.current_room_id:
			continue # Forgery occurs strictly off-screen
		if bool(crumb["forged"]) or bool(crumb["erased"]):
			continue

		var item_id := String(crumb["item_id"])
		if item_id == BREADCRUMB_PINS:
			continue # IRON_FORGERY_PINS cannot be erased or forged!

		crumb["forged"] = true
		var orig_dir: Vector2i = crumb["direction"]
		crumb["direction"] = -orig_dir
		crumb["anomaly_code"] = ANOMALY_WRONG_HANDED_KNOT if item_id == BREADCRUMB_TWINE else ANOMALY_BACKWARDS_CHALK
		state.breadcrumbs[i] = crumb
		mutated.append(crumb.duplicate(true))
		event_logger.record(
			"BREADCRUMB_FORGED_OFFSCREEN",
			"ROAMING_PREDATOR",
			{"breadcrumb_id": String(crumb["id"]), "room_id": rid, "anomaly_code": String(crumb["anomaly_code"])},
			{"room_id": rid}
		)
	return mutated


func inspect_breadcrumb_d20(
	breadcrumb_id: String,
	actor_id: String = "",
	forced_roll: int = -1
) -> Dictionary:
	var idx := -1
	for i in range(state.breadcrumbs.size()):
		if String(state.breadcrumbs[i]["id"]) == breadcrumb_id:
			idx = i
			break
	if idx == -1:
		return {"ok": false, "reason": "BREADCRUMB_NOT_FOUND"}

	var crumb: Dictionary = state.breadcrumbs[idx]
	if state.has_party_trait("DEAF_DUAL_GAZE"):
		crumb["verified_safe"] = true
		state.breadcrumbs[idx] = crumb
		return {
			"ok": true,
			"auto_sniffed": true,
			"spotted_forgery": bool(crumb["forged"]),
			"anomaly_code": String(crumb["anomaly_code"]),
			"breadcrumb_id": breadcrumb_id,
		}

	var resolved_actor := actor_id if not actor_id.is_empty() else state.protagonist_id
	var mods: Array[Dictionary] = []
	if String(crumb["item_id"]) == BREADCRUMB_TWINE:
		mods.append(D20Resolver.make_modifier("KNOTTED_TWINE_SPOT", 2))
	if state.has_item("BRASS_PLUMB_MIRROR"):
		mods.append(D20Resolver.make_modifier("BRASS_PLUMB_MIRROR", 2))
	var actor_u := state.get_party_unit(resolved_actor)
	if actor_u != null:
		var d20_m: Dictionary = actor_u.profile_data.get("d20_modifiers", {})
		if d20_m.has("spot_forged_chalk"):
			mods.append(D20Resolver.make_modifier("SPOT_FORGED_CHALK", int(d20_m["spot_forged_chalk"])))

	var req := {
		"check_id": "SPOT_FORGED_%s" % breadcrumb_id,
		"actor_id": resolved_actor,
		"trigger_category": D20Resolver.TRIGGER_EXPLORATION_GAMBLE,
		"target_dc": 13,
		"modifiers": mods,
		"push_options": [],
		"costly_cost_type": "ROOM_EXPOSURE",
		"costly_cost_value": 1,
	}
	var res := d20_resolver.resolve(req, forced_roll, event_logger)
	var spotted := bool(res.get("succeeded", false))
	if spotted:
		crumb["verified_safe"] = true
		state.breadcrumbs[idx] = crumb

	return {
		"ok": true,
		"auto_sniffed": false,
		"spotted_forgery": spotted and bool(crumb["forged"]),
		"anomaly_code": String(crumb["anomaly_code"]) if spotted else "",
		"roll_result": res,
		"breadcrumb_id": breadcrumb_id,
	}


func sketch_current_room(mapper_id: String = "") -> Dictionary:
	var resolved_mapper := mapper_id if not mapper_id.is_empty() else state.protagonist_id
	var psych := state.psychology.get_profile(resolved_mapper)
	var reliable := true
	if psych != null:
		if psych.nerve_hidden >= CompanionPsychology.NERVE_ACUTE_THRESHOLD or not psych.active_nerve_states.is_empty():
			reliable = false

	var notes: Array[String] = []
	var room := map.get_room(state.current_room_id)
	if not room.is_empty():
		var doors := map.get_entities(state.current_room_id, "Doorway")
		notes.append("EXITS:%d" % doors.size())
		if not map.get_entities(state.current_room_id, "SpeculatorAlcove").is_empty():
			notes.append("ALCOVE_MARKED")
		if not map.get_entities(state.current_room_id, "CampSpot").is_empty():
			notes.append("CAMP_SPOT")

	var entry := {
		"sketched": true,
		"room_id": state.current_room_id,
		"mapper_id": resolved_mapper,
		"reliable": reliable,
		"notes": notes,
	}
	state.hand_drawn_map[state.current_room_id] = entry.duplicate(true)
	return entry


func _check_forged_breadcrumb_at_party() -> Dictionary:
	var sniffed: Array[String] = []
	for i in range(state.breadcrumbs.size()):
		var crumb: Dictionary = state.breadcrumbs[i]
		if String(crumb["room_id"]) != state.current_room_id:
			continue
		if crumb["cell"] != state.party_cell:
			continue
		if not bool(crumb["forged"]) or bool(crumb["verified_safe"]):
			continue

		if state.has_party_trait("DEAF_DUAL_GAZE"):
			crumb["verified_safe"] = true
			state.breadcrumbs[i] = crumb
			sniffed.append(String(crumb["id"]))
			continue

		# Stepping onto an unspotted forged breadcrumb triggers a 0-Gaze Ambush!
		crumb["verified_safe"] = true
		state.breadcrumbs[i] = crumb
		state.pending_combat_setup = {
			"source": "FORGED_BREADCRUMB_AMBUSH",
			"breadcrumb_id": String(crumb["id"]),
			"room_id": state.current_room_id,
			"is_zero_gaze_ambush": true,
			"pre_locked_gaze": {},
			"free_pre_combat_sign": {},
		}
		event_logger.record_friction(
			state.protagonist_id,
			"FORGED_BREADCRUMB_ZERO_GAZE_AMBUSH",
			{"breadcrumb_id": String(crumb["id"]), "anomaly_code": String(crumb["anomaly_code"])}
		)
		return {"ambush": true, "breadcrumb_id": String(crumb["id"]), "sniffed_ids": sniffed}

	return {"ambush": false, "sniffed_ids": sniffed}


func _emit_noise_ripple(
	room_id: String,
	cell: Vector2i,
	radius: int,
	source: String,
	alerted_out: Array[String],
	spread_to_adjacent_rooms: bool
) -> void:
	state.noise_ripples.append({
		"room_id": room_id,
		"cell": cell,
		"radius": radius,
		"source": source,
		"step": state.step_count,
	})
	if state.noise_ripples.size() > 16:
		state.noise_ripples.pop_front()

	if state.patrols_paused_in_alcove:
		return

	var target_rooms: Array[String] = [room_id]
	if spread_to_adjacent_rooms:
		for door in map.get_entities(room_id, "Doorway"):
			var fields: Dictionary = door.get("fields", {})
			var tr := String(fields.get("target_room_id", ""))
			if not tr.is_empty() and not target_rooms.has(tr):
				target_rooms.append(tr)

	for i in range(state.patrols.size()):
		var p: Dictionary = state.patrols[i]
		if String(p["archetype"]) != CombatUnit.ARCHETYPE_SOUND_SENSITIVE:
			continue
		if target_rooms.has(String(p["room_id"])):
			p["alerted"] = true
			p["alert_source"] = source
			state.patrols[i] = p
			var pid := String(p["patrol_id"])
			if not alerted_out.has(pid):
				alerted_out.append(pid)


func _grant_bonus_item(item_id: String) -> void:
	if item_id.is_empty():
		return
	var uses := 1
	if game_data != null:
		var item_def := game_data.get_item(item_id)
		var raw_uses: Variant = item_def.get("uses", 1)
		if typeof(raw_uses) == TYPE_STRING and String(raw_uses) == "REUSABLE":
			uses = -1
		else:
			uses = int(raw_uses)
	state.add_item(item_id, uses)


func _find_doorway_in_current_room(door_id: String) -> Dictionary:
	for ent in map.get_entities(state.current_room_id, "Doorway"):
		var fields: Dictionary = ent.get("fields", {})
		if String(fields.get("door_id", "")) == door_id:
			return ent
	return {}


func _find_scavenge_node_in_current_room(node_id: String) -> Dictionary:
	for ent in map.get_entities(state.current_room_id, "ScavengeNode"):
		var fields: Dictionary = ent.get("fields", {})
		if String(fields.get("node_id", "")) == node_id:
			return ent
	return {}

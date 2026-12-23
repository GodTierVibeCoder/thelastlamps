class_name PsychologyEngine
extends RefCounted
## Pure headless party-wide Psychology coordinator managing CompanionPsychology records,
## combat/exploration triggers, and all 5 deterministic psychological state liabilities & upsides.

var profiles: Dictionary = {} # unit_id -> CompanionPsychology


func register_unit(unit: CombatUnit) -> CompanionPsychology:
	if unit == null or unit.team != CombatUnit.TEAM_PARTY:
		return null
	var p := CompanionPsychology.from_profile(unit.unit_id, unit.profile_data)
	if unit.is_protagonist:
		p.immune_to_doubt = true
	# Preserve any pre-applied states already on the unit.
	for ns in unit.active_nerve_states:
		p.activate_nerve_state(ns)
	for ds in unit.active_doubt_states:
		p.activate_doubt_state(ds)
	profiles[unit.unit_id] = p
	p.sync_to_unit(unit)
	return p


func get_profile(unit_id: String) -> CompanionPsychology:
	return profiles.get(unit_id, null)


func sync_all_to_units(units: Dictionary) -> void:
	for uid in profiles.keys():
		if units.has(uid):
			var p: CompanionPsychology = profiles[uid]
			p.sync_to_unit(units[uid])


func sync_from_unit_states(units: Dictionary) -> void:
	for uid in profiles.keys():
		if not units.has(uid):
			continue
		var u: CombatUnit = units[uid]
		var p: CompanionPsychology = profiles[uid]
		p.absorb_external_unit_states(u)


func on_acute_threat(unit_ids: Array[String], amount: int = 25, is_visual_horror: bool = true, event_logger: EventLogger = null) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	for uid in unit_ids:
		var p := get_profile(uid)
		if p != null:
			results.append(p.apply_nerve_delta(amount, "ACUTE_THREAT", is_visual_horror, event_logger))
	return results


func on_ambient_noise(unit_ids: Array[String], amount: int = 25, event_logger: EventLogger = null) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	for uid in unit_ids:
		var p := get_profile(uid)
		if p != null:
			results.append(p.apply_nerve_delta(amount, "AMBIENT_NOISE", false, event_logger))
	return results


func on_unit_damaged(unit: CombatUnit, event_logger: EventLogger = null) -> Dictionary:
	if unit == null or unit.team != CombatUnit.TEAM_PARTY:
		return {}
	var p := get_profile(unit.unit_id)
	if p == null:
		return {}
	var hp_ratio := float(unit.hp) / float(maxi(1, unit.max_hp))
	if hp_ratio <= 0.35:
		var res := p.apply_nerve_delta(30, "LOW_HP", false, event_logger)
		p.sync_to_unit(unit)
		return res
	return {}


func on_listener_interrupt(target_ally: CombatUnit, event_logger: EventLogger = null) -> Dictionary:
	if target_ally == null:
		return {}
	var p := get_profile(target_ally.unit_id)
	if p == null:
		return {}
	var n_res := p.apply_nerve_delta(15, "AMBIENT_NOISE", false, event_logger)
	var d_res := p.apply_doubt_delta(12, "HURT_BY_SHOUT_INTERRUPT", event_logger)
	p.sync_to_unit(target_ally)
	return {"nerve": n_res, "doubt": d_res}


func on_fooled_by_mimic(target_ally: CombatUnit, event_logger: EventLogger = null) -> Dictionary:
	if target_ally == null:
		return {}
	var p := get_profile(target_ally.unit_id)
	if p == null:
		return {}
	var d_res := p.apply_doubt_delta(25, "FOOLED_BY_MIMIC", event_logger)
	p.sync_to_unit(target_ally)
	return d_res


func apply_doubt_spike(unit_ids: Array[String], amount: int, trigger_code: String = "COSTLY_RISK_CHECK", event_logger: EventLogger = null) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	for uid in unit_ids:
		var p := get_profile(uid)
		if p != null:
			results.append(p.apply_doubt_delta(amount, trigger_code, event_logger))
	return results


func advance_room_for_all() -> Dictionary:
	var fulfilled_by_unit: Dictionary = {}
	for uid in profiles.keys():
		var p: CompanionPsychology = profiles[uid]
		var done := p.advance_room()
		if not done.is_empty():
			fulfilled_by_unit[String(uid)] = done
	return fulfilled_by_unit


func check_all_promises(action_context: Dictionary, units: Dictionary, event_logger: EventLogger = null) -> Array[Dictionary]:
	var violations: Array[Dictionary] = []
	for uid in profiles.keys():
		var p: CompanionPsychology = profiles[uid]
		var ctx: Dictionary = action_context.duplicate(true)
		if units.has(uid):
			var u: CombatUnit = units[uid]
			ctx["ally_low_hp"] = float(u.hp) / float(maxi(1, u.max_hp)) <= 0.35
		var res := p.check_promise_violation(ctx, event_logger)
		if bool(res.get("violated", false)):
			if units.has(uid):
				p.sync_to_unit(units[uid])
			violations.append(res)
	return violations


func resolve_jumpy_eyes_off_flank_snap(
	units: Dictionary,
	party_order: Array[String],
	gaze_graph: GazeGraph,
	event_logger: EventLogger = null
) -> Array[Dictionary]:
	## Liability of JUMPY_EYES: snaps Gaze toward off-flank noise (risking Stalker drop).
	## Upside of TUNNEL_VISION: immune to distraction mechanics, refuses to break Stalker pin!
	var snaps: Array[Dictionary] = []
	for uid in party_order:
		var p := get_profile(uid)
		var u: CombatUnit = units.get(uid, null)
		if p == null or u == null or not u.is_alive or u.is_protagonist:
			continue
		if not p.has_nerve_state(CompanionPsychology.STATE_JUMPY_EYES):
			continue
		if p.is_immune_to_distraction():
			snaps.append({
				"unit_id": uid,
				"snapped": false,
				"blocked_by": CompanionPsychology.STATE_TUNNEL_VISION,
			})
			continue
		var old_target := gaze_graph.get_primary_target(uid)
		var gaze_res := gaze_graph.set_gaze(u, "LANE_FLANK", 0, false, false)
		if bool(gaze_res.get("ok", false)):
			if event_logger != null:
				event_logger.record(
					EventLogger.EVT_GAZE_CHANGED,
					uid,
					{"old_target": old_target, "new_target": "LANE_FLANK", "reason": "JUMPY_EYES_OFF_FLANK_SNAP"}
				)
			snaps.append({
				"unit_id": uid,
				"snapped": true,
				"old_target": old_target,
				"new_target": "LANE_FLANK",
			})
	return snaps


func detect_stealth_hazards_via_jumpy_eyes(
	units: Dictionary,
	party_order: Array[String],
	stealth_hazards: Array
) -> Array[Dictionary]:
	## Upside of JUMPY_EYES: auto-detects hidden flankers and traps early without rolling.
	if stealth_hazards.is_empty():
		return []
	var spotters: Array[String] = []
	for uid in party_order:
		var p := get_profile(uid)
		var u: CombatUnit = units.get(uid, null)
		if p != null and u != null and u.is_alive and p.has_nerve_state(CompanionPsychology.STATE_JUMPY_EYES):
			spotters.append(uid)
	if spotters.is_empty():
		return []

	var detected: Array[Dictionary] = []
	for h in stealth_hazards:
		var hid := String(h) if typeof(h) != TYPE_DICTIONARY else String(h.get("id", "HAZARD"))
		detected.append({
			"hazard_id": hid,
			"detected_by": spotters.duplicate(),
			"auto_detected": true,
		})
	return detected


func resolve_broken_noise_emissions(
	combat_state: CombatState,
	stub_walker_ais: Dictionary,
	event_logger: EventLogger = null,
	bell_ear_ais: Dictionary = {}
) -> Dictionary:
	## BROKEN_NOISE liability: audible muttering feeds Stub-Walker Mimic voice samples, alerts Listeners, & adds Room Exposure.
	## BROKEN_NOISE upside: passively reveals enemy stagger thresholds and Mimic tells!
	var mutterers: Array[String] = []
	var mimic_samples_fed: Array[Dictionary] = []
	var listeners_alerted: Array[String] = []
	var revealed_enemies: Array[Dictionary] = []

	for uid in combat_state.party_order:
		var p := get_profile(uid)
		var u := combat_state.get_unit(uid)
		if p == null or u == null or not u.is_alive:
			continue
		if not p.has_nerve_state(CompanionPsychology.STATE_BROKEN_NOISE):
			continue
		mutterers.append(uid)
		combat_state.room_exposure += 1

		for eid in bell_ear_ais.keys():
			var listener_unit := combat_state.get_unit(String(eid))
			var listener_ai: BellEarAI = bell_ear_ais[eid]
			if listener_unit != null and listener_unit.is_alive:
				if listener_ai.state == BellEarAI.STATE_LISTENING:
					listener_ai.state = BellEarAI.STATE_CLOCKING
				if not listeners_alerted.has(String(eid)):
					listeners_alerted.append(String(eid))

		for eid in stub_walker_ais.keys():
			var mimic_unit := combat_state.get_unit(String(eid))
			var mimic_ai: StubWalkerAI = stub_walker_ais[eid]
			if mimic_unit != null and mimic_unit.is_alive:
				var sample := mimic_ai.on_voice_sample(
					mimic_unit,
					uid,
					"BROKEN_NOISE_MUTTER",
					combat_state,
					event_logger
				)
				mimic_samples_fed.append(sample)

	if not mutterers.is_empty():
		for enemy in combat_state.get_living_enemies():
			var remaining_to_stagger := maxi(0, enemy.stagger_threshold - enemy.stagger_damage)
			var raw_tells: Array = enemy.profile_data.get("tells", [])
			var tells: Array = raw_tells.duplicate()
			revealed_enemies.append({
				"enemy_id": enemy.unit_id,
				"stagger_threshold": enemy.stagger_threshold,
				"stagger_remaining": remaining_to_stagger,
				"tells": tells,
				"revealed_by": mutterers.duplicate(),
			})
		if event_logger != null:
			event_logger.record(
				"BROKEN_NOISE_EMITTED",
				mutterers[0],
				{
					"mutterers": mutterers.duplicate(),
					"listeners_alerted": listeners_alerted.duplicate(),
					"mimic_samples_count": mimic_samples_fed.size(),
					"revealed_enemy_count": revealed_enemies.size(),
				}
			)

	return {
		"mutterers": mutterers,
		"listeners_alerted": listeners_alerted,
		"mimic_samples_fed": mimic_samples_fed,
		"revealed_enemy_intel": revealed_enemies,
	}


func collect_risk_check_modifiers(actor_id: String, check_tags: Array[String]) -> Array[Dictionary]:
	var p := get_profile(actor_id)
	if p == null:
		return []
	return p.get_risk_check_modifiers(check_tags)


func to_schema_dict() -> Dictionary:
	var out: Dictionary = {}
	for uid in profiles.keys():
		var p: CompanionPsychology = profiles[uid]
		out[String(uid)] = p.to_schema_dict()
	return out

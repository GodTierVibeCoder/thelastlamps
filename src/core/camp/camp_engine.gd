class_name CampEngine
extends RefCounted
## Pure headless Phase 5 Blackout Camp 3-Shift OpSec simulation core.
## Implements Posture (COLD_CAMP vs SHUTTERED_LIGHT), Watch Roster (SLEEP / LIGHT_DOZE /
## PAIRED_WATCH Anchor Method / SOLO_WATCH), After-Action Friction Log Debriefs
## (OWN_THE_CALL, CROSS_EXAMINE, CUT_IT_SHORT), Codebook rotation actions (Cycle, Authorship,
## Tear Card, Vocal Drill, Coin Memory), and post-camp exploration/ambush consequence handoff.
## Zero Node/UI imports and zero hardcoded lore prose.

const DEBRIEF_OWN_THE_CALL := "OWN_THE_CALL"
const DEBRIEF_CROSS_EXAMINE := "CROSS_EXAMINE"
const DEBRIEF_CUT_IT_SHORT := "CUT_IT_SHORT"

var camp_state: CampState
var exploration_state: ExplorationState
var codebook: CodebookLedger
var event_logger: EventLogger


func _init(
	exp_state: ExplorationState,
	ledger: CodebookLedger,
	logger: EventLogger = null
) -> void:
	exploration_state = exp_state
	codebook = ledger
	event_logger = logger if logger != null else EventLogger.new()
	camp_state = CampState.new()


func start_camp() -> Dictionary:
	if exploration_state == null:
		return {"ok": false, "reason": "NO_EXPLORATION_STATE"}
	if exploration_state.patrols_paused_in_alcove:
		return {"ok": false, "reason": "ALCOVE_BLOCKS_CAMP_AND_ROTATION"}

	camp_state.reset_for_camp(
		exploration_state.district_id,
		exploration_state.current_room_id,
		exploration_state.party_order
	)

	# Auto-queue unresolved friction logs from EventLogger for After-Action Debrief.
	var frictions := event_logger.get_friction_logs()
	for f in frictions:
		var copy: Dictionary = f.duplicate(true)
		camp_state.pending_debriefs.append(copy)

	event_logger.set_context(camp_state.district_id, camp_state.room_id, 0)
	event_logger.record(
		EventLogger.EVT_CAMP_POSTURE_SET,
		exploration_state.protagonist_id,
		{"posture": camp_state.posture, "phase": "CAMP_OPEN"}
	)

	return {
		"ok": true,
		"shifts_remaining": camp_state.shifts_remaining,
		"pending_debriefs": camp_state.pending_debriefs.size(),
		"posture": camp_state.posture,
	}


func set_posture(new_posture: String) -> Dictionary:
	if new_posture != CampState.POSTURE_COLD_CAMP and new_posture != CampState.POSTURE_SHUTTERED_LIGHT:
		return {"ok": false, "reason": "INVALID_POSTURE"}
	camp_state.posture = new_posture
	event_logger.record(
		EventLogger.EVT_CAMP_POSTURE_SET,
		exploration_state.protagonist_id,
		{"posture": new_posture}
	)
	return {"ok": true, "posture": new_posture}


func toggle_posture() -> Dictionary:
	var next := CampState.POSTURE_SHUTTERED_LIGHT if camp_state.posture == CampState.POSTURE_COLD_CAMP else CampState.POSTURE_COLD_CAMP
	return set_posture(next)


func assign_watch_role(unit_id: String, role: String) -> Dictionary:
	if role != CampState.ROLE_SLEEP and role != CampState.ROLE_SOLO_WATCH and role != CampState.ROLE_PAIRED_WATCH:
		return {"ok": false, "reason": "INVALID_WATCH_ROLE"}
	var u := exploration_state.get_party_unit(unit_id)
	if u == null or not u.is_alive:
		return {"ok": false, "reason": "UNIT_NOT_FOUND"}

	# Trait rule: Hector (UNCANNY_CAMP_PRESENCE) is forbidden from SOLO_WATCH.
	if role == CampState.ROLE_SOLO_WATCH and u.has_trait("UNCANNY_CAMP_PRESENCE"):
		return {"ok": false, "reason": "FORBIDDEN_FROM_SOLO_WATCH"}

	camp_state.watch_roster[unit_id] = role
	return {"ok": true, "unit_id": unit_id, "role": role, "watch_roster": camp_state.watch_roster.duplicate(true)}


func execute_watch_shift() -> Dictionary:
	if not camp_state.camp_active:
		return {"ok": false, "reason": "CAMP_NOT_ACTIVE"}
	if camp_state.shifts_remaining <= 0:
		return {"ok": false, "reason": "NO_SHIFTS_REMAINING"}

	camp_state.shifts_remaining -= 1
	camp_state.shifts_spent += 1

	# Log active posture for this shift so COLD_CAMP-only District Wagers verify accurately.
	event_logger.record(
		EventLogger.EVT_CAMP_POSTURE_SET,
		exploration_state.protagonist_id,
		{"posture": camp_state.posture, "shift": camp_state.shifts_spent}
	)

	var has_flameless_stew := exploration_state.has_party_trait("FLAMELESS_LIME_STEW")
	var has_savory_scent := exploration_state.has_party_trait("SAVORY_SCENT")
	var has_earplugs := exploration_state.has_item("TALLOW_EARPLUGS")

	var nerve_heal := 22 if (camp_state.posture == CampState.POSTURE_SHUTTERED_LIGHT or has_flameless_stew) else 10
	if camp_state.posture == CampState.POSTURE_SHUTTERED_LIGHT:
		camp_state.exposure_gained += 1
	if has_savory_scent:
		camp_state.exposure_gained += 1

	var solo_watchers: Array[String] = []
	var paired_watchers: Array[String] = []
	var sleepers: Array[String] = []
	for uid in exploration_state.party_order:
		var u := exploration_state.get_party_unit(uid)
		if u == null or not u.is_alive:
			continue
		var role := String(camp_state.watch_roster.get(uid, CampState.ROLE_SLEEP))
		match role:
			CampState.ROLE_SOLO_WATCH:
				solo_watchers.append(uid)
			CampState.ROLE_PAIRED_WATCH:
				paired_watchers.append(uid)
			_:
				sleepers.append(uid)

	var unit_results: Dictionary = {}

	# 1. SOLO_WATCH drains watchman Nerve (+15) while freeing up to 2 allies to sleep.
	for wid in solo_watchers:
		var p := exploration_state.psychology.get_profile(wid)
		if p != null:
			p.apply_nerve_delta(15, "SOLO_WATCH_STRAIN", false, event_logger)
		camp_state.sleep_outcomes[wid] = CampState.ROLE_SOLO_WATCH
		unit_results[wid] = {"outcome": CampState.ROLE_SOLO_WATCH, "nerve_delta": 15}

	# 2. PAIRED_WATCH (Anchor Method): steady ally paired with JUMPY_EYES ally removes JUMPY_EYES cleanly!
	var pair_has_steady := false
	for pid in paired_watchers:
		var p := exploration_state.psychology.get_profile(pid)
		if p != null and not p.has_nerve_state(CompanionPsychology.STATE_JUMPY_EYES):
			pair_has_steady = true
			break

	for pid in paired_watchers:
		var p := exploration_state.psychology.get_profile(pid)
		var cleared_jumpy := false
		if p != null:
			if paired_watchers.size() >= 2 and pair_has_steady and p.has_nerve_state(CompanionPsychology.STATE_JUMPY_EYES):
				cleared_jumpy = p.clear_nerve_state(CompanionPsychology.STATE_JUMPY_EYES)
				p.apply_nerve_delta(-20, "PAIRED_WATCH_ANCHOR", false, event_logger)
			else:
				p.apply_nerve_delta(-5, "PAIRED_WATCH", false, event_logger)
		camp_state.sleep_outcomes[pid] = CampState.ROLE_PAIRED_WATCH
		unit_results[pid] = {
			"outcome": CampState.ROLE_PAIRED_WATCH,
			"cleared_jumpy_eyes": cleared_jumpy,
		}

	# 3. SLEEP: clears TUNNEL_VISION / JUMPY_EYES ONLY if sleeper's Doubt toward watchman < threshold!
	# Otherwise degrades to LIGHT_DOZE (stamina/HP only, symptoms remain).
	var has_watch_cover := (not solo_watchers.is_empty()) or (not paired_watchers.is_empty())
	var watchman_is_protagonist := solo_watchers.has(exploration_state.protagonist_id) or paired_watchers.has(exploration_state.protagonist_id)

	for sid in sleepers:
		var u := exploration_state.get_party_unit(sid)
		var p := exploration_state.psychology.get_profile(sid)
		var trusts_watch := has_watch_cover
		if p != null and watchman_is_protagonist:
			if p.doubt_hidden >= CompanionPsychology.DOUBT_VERIFY_THRESHOLD or p.has_doubt_state(CompanionPsychology.STATE_MANDATORY_VERIFICATION) or p.has_doubt_state(CompanionPsychology.STATE_BLUFF_REFUSAL):
				trusts_watch = false
		if not trusts_watch and has_earplugs and has_watch_cover:
			# Earplugs prevent vibration LIGHT_DOZE when watch cover exists, but high Doubt still degrades trust.
			pass

		if trusts_watch:
			u.hp = mini(u.max_hp, u.hp + 8)
			var cleared_states: Array[String] = []
			if p != null:
				var n_res := p.apply_nerve_delta(-nerve_heal, "RESTED_SLEEP", false, event_logger)
				for cs in n_res.get("cleared_states", []):
					cleared_states.append(String(cs))
				if camp_state.posture == CampState.POSTURE_SHUTTERED_LIGHT or has_flameless_stew:
					if p.clear_nerve_state(CompanionPsychology.STATE_TUNNEL_VISION) and not cleared_states.has(CompanionPsychology.STATE_TUNNEL_VISION):
						cleared_states.append(CompanionPsychology.STATE_TUNNEL_VISION)
					if p.clear_nerve_state(CompanionPsychology.STATE_JUMPY_EYES) and not cleared_states.has(CompanionPsychology.STATE_JUMPY_EYES):
						cleared_states.append(CompanionPsychology.STATE_JUMPY_EYES)
			camp_state.sleep_outcomes[sid] = "RESTED_SLEEP"
			unit_results[sid] = {
				"outcome": "RESTED_SLEEP",
				"degraded_to_light_doze": false,
				"nerve_healed": nerve_heal,
				"cleared_states": cleared_states,
			}
		else:
			# Degraded to LIGHT_DOZE: minor stamina/HP only, acute symptoms persist!
			u.hp = mini(u.max_hp, u.hp + 3)
			camp_state.sleep_outcomes[sid] = "LIGHT_DOZE"
			unit_results[sid] = {
				"outcome": "LIGHT_DOZE",
				"degraded_to_light_doze": true,
				"nerve_healed": 0,
				"cleared_states": [] as Array[String],
			}

	# Trait rule: Hector generates passive Doubt for human companions during camp shift.
	if exploration_state.has_party_trait("UNCANNY_CAMP_PRESENCE"):
		for uid in exploration_state.party_order:
			var u := exploration_state.get_party_unit(uid)
			if u != null and not u.is_protagonist and not u.has_trait("UNCANNY_CAMP_PRESENCE"):
				var p := exploration_state.psychology.get_profile(uid)
				if p != null:
					p.apply_doubt_delta(5, "UNCANNY_CAMP_PRESENCE", event_logger)

	exploration_state.psychology.sync_all_to_units(exploration_state.party_units)

	return {
		"ok": true,
		"shift_number": camp_state.shifts_spent,
		"shifts_remaining": camp_state.shifts_remaining,
		"posture": camp_state.posture,
		"exposure_gained_total": camp_state.exposure_gained,
		"unit_results": unit_results,
	}


func resolve_debrief(
	debrief_index: int,
	mode: String,
	options: Dictionary = {}
) -> Dictionary:
	if not camp_state.camp_active:
		return {"ok": false, "reason": "CAMP_NOT_ACTIVE"}
	if debrief_index < 0 or debrief_index >= camp_state.pending_debriefs.size():
		return {"ok": false, "reason": "INVALID_DEBRIEF_INDEX"}
	if mode != DEBRIEF_OWN_THE_CALL and mode != DEBRIEF_CROSS_EXAMINE and mode != DEBRIEF_CUT_IT_SHORT:
		return {"ok": false, "reason": "INVALID_DEBRIEF_MODE"}

	var spend_shift := (mode != DEBRIEF_CUT_IT_SHORT)
	if spend_shift and camp_state.shifts_remaining <= 0:
		return {"ok": false, "reason": "NO_SHIFTS_REMAINING"}

	var entry: Dictionary = camp_state.pending_debriefs[debrief_index]
	camp_state.pending_debriefs.remove_at(debrief_index)

	var payload: Dictionary = entry.get("payload", {})
	var subject_id := String(payload.get("subject_unit_id", entry.get("actor_id", "")))
	var subject_psych := exploration_state.psychology.get_profile(subject_id)
	var noise_added := 0
	var extra_noise := 1 if exploration_state.has_party_trait("PENSION_RANTS") else 0

	var result: Dictionary = {
		"ok": true,
		"mode": mode,
		"subject_unit_id": subject_id,
	}

	match mode:
		DEBRIEF_OWN_THE_CALL:
			camp_state.shifts_remaining -= 1
			camp_state.shifts_spent += 1
			noise_added = 1 + extra_noise
			camp_state.camp_noise += noise_added
			var promise_rule := String(options.get("binding_rule", CompanionPsychology.PROMISE_NO_BLIND_SHOUT_WITHOUT_SIGN))
			var promise_rooms := int(options.get("rooms_remaining", 2))
			if subject_psych != null:
				var p_res := subject_psych.add_binding_promise(promise_rule, promise_rooms, 25, event_logger)
				result["binding_promise"] = p_res
			result["doubt_delta"] = -25

		DEBRIEF_CROSS_EXAMINE:
			camp_state.shifts_remaining -= 1
			camp_state.shifts_spent += 1
			noise_added = 1 + extra_noise
			camp_state.camp_noise += noise_added
			var cited_evidence_id := String(options.get("cited_evidence_id", ""))
			var verified := _verify_logged_evidence(cited_evidence_id)
			result["evidence_verified"] = verified
			if verified:
				var cleared_ids: Array[String] = []
				for uid in exploration_state.party_order:
					if uid == exploration_state.protagonist_id:
						continue
					var p := exploration_state.psychology.get_profile(uid)
					if p != null:
						p.apply_doubt_delta(-18, "CROSS_EXAMINE_VERIFIED", event_logger)
						cleared_ids.append(uid)
				result["doubt_delta"] = -18
				result["affected_units"] = cleared_ids
			else:
				if subject_psych != null:
					subject_psych.apply_doubt_delta(20, "WRONGFUL_DISMISSAL", event_logger)
				result["doubt_delta"] = 20

		DEBRIEF_CUT_IT_SHORT:
			noise_added = 0
			result["doubt_delta"] = 0

	exploration_state.psychology.sync_all_to_units(exploration_state.party_units)

	result["noise_added"] = noise_added
	result["camp_noise_total"] = camp_state.camp_noise
	result["shifts_remaining"] = camp_state.shifts_remaining
	camp_state.resolved_debriefs.append(result.duplicate(true))

	event_logger.record(
		"CAMP_DEBRIEF_RESOLVED",
		exploration_state.protagonist_id,
		result
	)
	return result


func rotate_cycle_slot(slot_id: String) -> Dictionary:
	if codebook == null:
		return {"ok": false, "reason": "NO_CODEBOOK"}
	var comps := _get_companion_ids()
	var res := codebook.cycle_slot(slot_id, comps, event_logger)
	if bool(res.get("ok", false)):
		camp_state.codebook_actions.append({"action": "CYCLE", "slot_id": slot_id})
	return res


func rotate_assign_authorship(slot_id: String, author_unit_id: String, custom_text: String = "") -> Dictionary:
	if codebook == null:
		return {"ok": false, "reason": "NO_CODEBOOK"}
	var comps := _get_companion_ids()
	var res := codebook.assign_authorship(slot_id, author_unit_id, comps, custom_text, event_logger)
	if bool(res.get("ok", false)):
		var delta := int(res.get("author_doubt_delta", CodebookLedger.AUTHORSHIP_DOUBT_DELTA))
		var p := exploration_state.psychology.get_profile(author_unit_id)
		if p != null:
			p.apply_doubt_delta(delta, "CODEBOOK_AUTHORSHIP", event_logger)
			exploration_state.psychology.sync_all_to_units(exploration_state.party_units)
		camp_state.codebook_actions.append({"action": "AUTHORSHIP", "slot_id": slot_id, "author_id": author_unit_id})
	return res


func rotate_tear_card(new_deck_data: Dictionary = {}) -> Dictionary:
	if codebook == null:
		return {"ok": false, "reason": "NO_CODEBOOK"}
	var comps := _get_companion_ids()
	var res := codebook.tear_card(new_deck_data, comps, event_logger)
	if bool(res.get("ok", false)):
		camp_state.codebook_actions.append({"action": "TEAR_CARD", "deck_id": String(res.get("deck_id", ""))})
	return res


func run_vocal_drill_shift() -> Dictionary:
	if not camp_state.camp_active:
		return {"ok": false, "reason": "CAMP_NOT_ACTIVE"}
	if camp_state.shifts_remaining <= 0:
		return {"ok": false, "reason": "NO_SHIFTS_REMAINING"}
	if codebook == null:
		return {"ok": false, "reason": "NO_CODEBOOK"}

	camp_state.shifts_remaining -= 1
	camp_state.shifts_spent += 1
	camp_state.camp_noise += 2

	var cleared_count := 0
	var comps := _get_companion_ids()
	for slot_id in CodebookLedger.TACTICAL_SLOTS:
		for uid in comps:
			if codebook.clear_fog_for_unit(slot_id, uid):
				cleared_count += 1
	for uid in comps:
		if codebook.clear_fog_for_unit(CodebookLedger.SLOT_BLUFF_KEY, uid):
			cleared_count += 1

	camp_state.codebook_actions.append({"action": "VOCAL_DRILL", "cleared_count": cleared_count})
	return {
		"ok": true,
		"cleared_fog_entries": cleared_count,
		"camp_noise_total": camp_state.camp_noise,
		"shifts_remaining": camp_state.shifts_remaining,
	}


func get_coin_memory_candidates() -> Array[Dictionary]:
	return event_logger.get_coin_memory_candidates(2)


func mint_coin_memory_passphrase(candidate_index: int = 0) -> Dictionary:
	if codebook == null:
		return {"ok": false, "reason": "NO_CODEBOOK"}
	var candidates := get_coin_memory_candidates()
	if candidate_index < 0 or candidate_index >= candidates.size():
		return {"ok": false, "reason": "NO_COIN_MEMORY_CANDIDATES"}
	var slip := codebook.replenish_passphrase_from_coin_memory(candidates[candidate_index], event_logger)
	camp_state.codebook_actions.append({"action": "COIN_MEMORY", "passphrase_id": String(slip.get("id", ""))})
	return {"ok": true, "slip": slip}


func break_camp() -> Dictionary:
	if not camp_state.camp_active:
		return {"ok": false, "reason": "CAMP_NOT_ACTIVE"}
	camp_state.camp_active = false

	# Wire Camp Noise, Exposure, and Speculator Shop leaked intel into post-camp exploration state!
	var total_exposure_added := camp_state.exposure_gained + camp_state.camp_noise
	exploration_state.room_exposure += total_exposure_added

	var leaked_camp := (
		exploration_state.has_sold_intel(SpeculatorShop.INTEL_HAGGLE_CAMP_LEAK)
		or exploration_state.has_sold_intel("RIVAL_CAMP_COORDINATES")
	)
	var leaked_next_ward := exploration_state.has_sold_intel("NEXT_TARGET_WARD")

	var mimic_sampled := false
	if camp_state.camp_noise >= 2:
		var prev_samples := int(exploration_state.floor_knowledge["mimic_voice_samples"].get(exploration_state.protagonist_id, 0))
		exploration_state.floor_knowledge["mimic_voice_samples"][exploration_state.protagonist_id] = prev_samples + 1
		mimic_sampled = true
		event_logger.record(
			EventLogger.EVT_MIMIC_SAMPLE_GAINED,
			"FLOOR_MIMIC",
			{
				"speaker_id": exploration_state.protagonist_id,
				"source": "LOUD_CAMP_DEBRIEF",
				"total_samples": prev_samples + 1,
			}
		)

	var alerted_patrol_ids: Array[String] = []
	if camp_state.camp_noise >= 2 or camp_state.exposure_gained >= 2 or leaked_camp or leaked_next_ward:
		for i in range(exploration_state.patrols.size()):
			var p: Dictionary = exploration_state.patrols[i]
			p["alerted"] = true
			p["alert_source"] = "CAMP_INTEL_LEAK" if leaked_camp else "POST_CAMP_NOISE"
			exploration_state.patrols[i] = p
			alerted_patrol_ids.append(String(p["patrol_id"]))

	var ambush_armed := false
	var ambush_reason := ""
	if leaked_camp:
		ambush_armed = true
		ambush_reason = "SPECULATOR_CAMP_INTEL_LEAK"
		exploration_state.pending_combat_setup = {
			"source": "POST_CAMP_LEAK_AMBUSH",
			"room_id": exploration_state.current_room_id,
			"is_zero_gaze_ambush": true,
			"pre_locked_gaze": {},
			"free_pre_combat_sign": {},
			"camp_noise": camp_state.camp_noise,
			"leaked_intel_triggered": true,
		}
	elif camp_state.camp_noise >= 3 or camp_state.exposure_gained >= 3:
		ambush_armed = true
		ambush_reason = "POST_CAMP_HIGH_EXPOSURE"
		exploration_state.pending_combat_setup = {
			"source": "POST_CAMP_NOISE_AMBUSH",
			"room_id": exploration_state.current_room_id,
			"is_zero_gaze_ambush": false,
			"pre_locked_gaze": {},
			"free_pre_combat_sign": {},
			"camp_noise": camp_state.camp_noise,
			"exposure_gained": camp_state.exposure_gained,
		}

	event_logger.record(
		"BLACKOUT_CAMP_COMPLETED",
		exploration_state.protagonist_id,
		{
			"shifts_spent": camp_state.shifts_spent,
			"camp_noise": camp_state.camp_noise,
			"exposure_gained": camp_state.exposure_gained,
			"mimic_sampled": mimic_sampled,
			"ambush_armed": ambush_armed,
			"ambush_reason": ambush_reason,
			"alerted_patrol_count": alerted_patrol_ids.size(),
		}
	)

	return {
		"ok": true,
		"total_exposure_added": total_exposure_added,
		"camp_noise": camp_state.camp_noise,
		"exposure_gained": camp_state.exposure_gained,
		"mimic_sampled": mimic_sampled,
		"alerted_patrol_ids": alerted_patrol_ids,
		"ambush_armed": ambush_armed,
		"ambush_reason": ambush_reason,
		"sleep_outcomes": camp_state.sleep_outcomes.duplicate(true),
	}


func _verify_logged_evidence(cited_evidence_id: String) -> bool:
	if cited_evidence_id.is_empty():
		return false
	for e in event_logger.query_by_type(EventLogger.EVT_EVIDENCE_LOGGED):
		var pl: Dictionary = e.get("payload", {})
		if String(pl.get("evidence_id", "")) == cited_evidence_id:
			return true
	for e in event_logger.query_by_type(EventLogger.EVT_ROOM_SIGHTING):
		var pl: Dictionary = e.get("payload", {})
		if String(pl.get("sighting_code", "")) == cited_evidence_id:
			return true
	return false


func _get_companion_ids() -> Array[String]:
	var ids: Array[String] = []
	for uid in exploration_state.party_order:
		if uid != exploration_state.protagonist_id:
			ids.append(uid)
	return ids

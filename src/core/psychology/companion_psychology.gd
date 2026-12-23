class_name CompanionPsychology
extends RefCounted
## Pure headless hidden Nerve & Doubt tracker for a single companion matching Section 2 & 3.4.
## Hard Rule: Never render nerve_hidden or doubt_hidden as numeric HUD bars.
## Communicate state strictly via deterministic behavioral states and diegetic tells.

const STATE_TUNNEL_VISION := "TUNNEL_VISION"
const STATE_JUMPY_EYES := "JUMPY_EYES"
const STATE_BROKEN_NOISE := "BROKEN_NOISE"
const STATE_MANDATORY_VERIFICATION := "MANDATORY_VERIFICATION"
const STATE_BLUFF_REFUSAL := "BLUFF_REFUSAL"

const PROMISE_NO_BLIND_SHOUT_WITHOUT_SIGN := "NO_BLIND_SHOUT_WITHOUT_SIGN"
const PROMISE_NO_BLUFF_BAIT_ON_ME := "NO_BLUFF_BAIT_ON_ME"
const PROMISE_KEEP_LANTERN_LIT := "KEEP_LANTERN_LIT"
const PROMISE_NO_SILENT_ABANDON := "NO_SILENT_ABANDON"

const NERVE_ACUTE_THRESHOLD := 40
const NERVE_SEVERE_THRESHOLD := 65
const NERVE_CLEAR_THRESHOLD := 30
const NERVE_BROKEN_CLEAR_THRESHOLD := 50

const DOUBT_VERIFY_THRESHOLD := 50
const DOUBT_REFUSAL_THRESHOLD := 75
const DOUBT_VERIFY_CLEAR_THRESHOLD := 40
const DOUBT_REFUSAL_CLEAR_THRESHOLD := 60

var unit_id: String = ""
var nerve_hidden: int = 0
var doubt_hidden: int = 0
var primary_nerve_state: String = STATE_TUNNEL_VISION
var immune_to_doubt: bool = false
var traits: Array[String] = []
var active_nerve_states: Array[String] = []
var active_doubt_states: Array[String] = []
var binding_promises: Array[Dictionary] = [] # [{rule, rooms_remaining}]
var silent_ai_profile: Dictionary = {}
var _last_synced_nerve_states: Array[String] = []
var _last_synced_doubt_states: Array[String] = []
var _had_bluff_refusal_override: bool = false
var _saved_priority: String = ""


static func from_profile(uid: String, profile: Dictionary = {}) -> CompanionPsychology:
	var p := CompanionPsychology.new()
	p.unit_id = uid
	p.nerve_hidden = clampi(int(profile.get("starting_nerve", 15)), 0, 100)
	p.doubt_hidden = clampi(int(profile.get("starting_doubt_toward_protagonist", 10)), 0, 100)
	p.immune_to_doubt = bool(profile.get("immune_to_doubt", false))

	var primary := String(profile.get("primary_nerve_state", STATE_TUNNEL_VISION))
	if primary == STATE_TUNNEL_VISION or primary == STATE_JUMPY_EYES or primary == STATE_BROKEN_NOISE:
		p.primary_nerve_state = primary
	else:
		p.primary_nerve_state = STATE_TUNNEL_VISION

	for t in profile.get("special_traits", []):
		if typeof(t) == TYPE_DICTIONARY and t.has("trait_id"):
			p.traits.append(String(t["trait_id"]))
	var rb: Variant = profile.get("rule_break", {})
	if typeof(rb) == TYPE_DICTIONARY and rb.has("id"):
		p.traits.append(String(rb["id"]))
	var liab: Variant = profile.get("liability", {})
	if typeof(liab) == TYPE_DICTIONARY and liab.has("id"):
		p.traits.append(String(liab["id"]))

	var ai_prof: Variant = profile.get("silent_ai_profile", {})
	if typeof(ai_prof) == TYPE_DICTIONARY and not ai_prof.is_empty():
		p.silent_ai_profile = ai_prof.duplicate(true)
	else:
		p.silent_ai_profile = {"priority": "HOLD_LANE"}

	return p


func has_trait(trait_id: String) -> bool:
	return traits.has(trait_id)


func is_immune_to_tunnel_vision() -> bool:
	return has_trait("WALKING_BLIND_SPOT") or has_trait("SMOKED_GLASS_BUCKLER")


func is_immune_to_distraction() -> bool:
	return has_nerve_state(STATE_TUNNEL_VISION)


func has_nerve_state(state_id: String) -> bool:
	return active_nerve_states.has(state_id)


func has_doubt_state(state_id: String) -> bool:
	return active_doubt_states.has(state_id)


func activate_nerve_state(state_id: String) -> bool:
	if state_id == STATE_TUNNEL_VISION and is_immune_to_tunnel_vision():
		return false
	if not active_nerve_states.has(state_id):
		active_nerve_states.append(state_id)
		return true
	return false


func clear_nerve_state(state_id: String) -> bool:
	if active_nerve_states.has(state_id):
		active_nerve_states.erase(state_id)
		return true
	return false


func activate_doubt_state(state_id: String) -> bool:
	if immune_to_doubt:
		return false
	if not active_doubt_states.has(state_id):
		active_doubt_states.append(state_id)
		return true
	return false


func clear_doubt_state(state_id: String) -> bool:
	if active_doubt_states.has(state_id):
		active_doubt_states.erase(state_id)
		return true
	return false


func apply_nerve_delta(
	delta: int,
	trigger_code: String = "",
	is_visual_horror: bool = false,
	event_logger: EventLogger = null
) -> Dictionary:
	var effective := delta
	if effective > 0 and is_visual_horror and has_trait("CLINICAL_CALM"):
		effective = maxi(1, int(floor(float(effective) * 0.5)))

	var before := nerve_hidden
	nerve_hidden = clampi(nerve_hidden + effective, 0, 100)
	var added: Array[String] = []
	var cleared: Array[String] = []

	if effective > 0:
		match trigger_code:
			"ACUTE_THREAT", "LOW_REST":
				if nerve_hidden >= NERVE_ACUTE_THRESHOLD and activate_nerve_state(STATE_TUNNEL_VISION):
					added.append(STATE_TUNNEL_VISION)
			"AMBIENT_NOISE", "AMBUSH_START", "TOLL_CYCLE":
				if nerve_hidden >= NERVE_ACUTE_THRESHOLD and activate_nerve_state(STATE_JUMPY_EYES):
					added.append(STATE_JUMPY_EYES)
			"LOW_HP", "SEVERE_EXHAUSTION":
				if nerve_hidden >= NERVE_ACUTE_THRESHOLD and activate_nerve_state(STATE_BROKEN_NOISE):
					added.append(STATE_BROKEN_NOISE)
			_:
				if nerve_hidden >= NERVE_ACUTE_THRESHOLD and activate_nerve_state(primary_nerve_state):
					added.append(primary_nerve_state)

		if nerve_hidden >= NERVE_SEVERE_THRESHOLD:
			if activate_nerve_state(STATE_BROKEN_NOISE):
				added.append(STATE_BROKEN_NOISE)
	elif effective < 0:
		if nerve_hidden <= NERVE_BROKEN_CLEAR_THRESHOLD and clear_nerve_state(STATE_BROKEN_NOISE):
			cleared.append(STATE_BROKEN_NOISE)
		if nerve_hidden <= NERVE_CLEAR_THRESHOLD:
			if clear_nerve_state(STATE_TUNNEL_VISION):
				cleared.append(STATE_TUNNEL_VISION)
			if clear_nerve_state(STATE_JUMPY_EYES):
				cleared.append(STATE_JUMPY_EYES)

	if event_logger != null and (not added.is_empty() or not cleared.is_empty()):
		event_logger.record(
			"PSYCHOLOGY_STATE_CHANGED",
			unit_id,
			{
				"axis": "NERVE",
				"trigger": trigger_code,
				"added_states": added,
				"cleared_states": cleared,
			}
		)

	return {
		"unit_id": unit_id,
		"before": before,
		"after": nerve_hidden,
		"effective_delta": effective,
		"added_states": added,
		"cleared_states": cleared,
	}


func apply_doubt_delta(
	delta: int,
	trigger_code: String = "",
	event_logger: EventLogger = null
) -> Dictionary:
	if immune_to_doubt:
		return {
			"unit_id": unit_id,
			"before": doubt_hidden,
			"after": doubt_hidden,
			"effective_delta": 0,
			"added_states": [] as Array[String],
			"cleared_states": [] as Array[String],
		}

	var before := doubt_hidden
	doubt_hidden = clampi(doubt_hidden + delta, 0, 100)
	var added: Array[String] = []
	var cleared: Array[String] = []

	if delta > 0:
		if trigger_code == "FOOLED_BY_MIMIC" or trigger_code == "HURT_BY_BLUFF" or doubt_hidden >= DOUBT_VERIFY_THRESHOLD:
			if activate_doubt_state(STATE_MANDATORY_VERIFICATION):
				added.append(STATE_MANDATORY_VERIFICATION)
		if trigger_code == "BROKEN_BINDING_PROMISE" or doubt_hidden >= DOUBT_REFUSAL_THRESHOLD:
			if activate_doubt_state(STATE_BLUFF_REFUSAL):
				added.append(STATE_BLUFF_REFUSAL)
	elif delta < 0:
		if doubt_hidden <= DOUBT_REFUSAL_CLEAR_THRESHOLD and clear_doubt_state(STATE_BLUFF_REFUSAL):
			cleared.append(STATE_BLUFF_REFUSAL)
		if doubt_hidden <= DOUBT_VERIFY_CLEAR_THRESHOLD and clear_doubt_state(STATE_MANDATORY_VERIFICATION):
			cleared.append(STATE_MANDATORY_VERIFICATION)

	if event_logger != null and (not added.is_empty() or not cleared.is_empty()):
		event_logger.record(
			"PSYCHOLOGY_STATE_CHANGED",
			unit_id,
			{
				"axis": "DOUBT",
				"trigger": trigger_code,
				"added_states": added,
				"cleared_states": cleared,
			}
		)

	return {
		"unit_id": unit_id,
		"before": before,
		"after": doubt_hidden,
		"effective_delta": delta,
		"added_states": added,
		"cleared_states": cleared,
	}


func add_binding_promise(
	rule: String,
	rooms_remaining: int = 2,
	doubt_reduction: int = 20,
	event_logger: EventLogger = null
) -> Dictionary:
	for i in range(binding_promises.size()):
		if String(binding_promises[i]["rule"]) == rule:
			binding_promises[i]["rooms_remaining"] = maxi(int(binding_promises[i]["rooms_remaining"]), rooms_remaining)
			return {"added": false, "refreshed": true, "rule": rule}

	binding_promises.append({
		"rule": rule,
		"rooms_remaining": maxi(1, rooms_remaining),
	})
	var doubt_res := apply_doubt_delta(-absi(doubt_reduction), "BINDING_PROMISE_ACCEPTED", event_logger)
	if event_logger != null:
		event_logger.record(
			"BINDING_PROMISE_MADE",
			unit_id,
			{"rule": rule, "rooms_remaining": rooms_remaining, "doubt_delta": -absi(doubt_reduction)}
		)
	return {
		"added": true,
		"rule": rule,
		"rooms_remaining": rooms_remaining,
		"doubt_result": doubt_res,
	}


func advance_room() -> Array[Dictionary]:
	var fulfilled: Array[Dictionary] = []
	var remaining: Array[Dictionary] = []
	for p in binding_promises:
		var next_rooms := int(p["rooms_remaining"]) - 1
		if next_rooms <= 0:
			var done_copy: Dictionary = p.duplicate(true)
			fulfilled.append(done_copy)
		else:
			var copy: Dictionary = p.duplicate(true)
			copy["rooms_remaining"] = next_rooms
			remaining.append(copy)
	binding_promises = remaining
	return fulfilled


func check_promise_violation(action_context: Dictionary, event_logger: EventLogger = null) -> Dictionary:
	if binding_promises.is_empty():
		return {"violated": false}

	var channel := String(action_context.get("channel", ""))
	var target_ally_id := String(action_context.get("target_ally_id", ""))
	var slot_id := String(action_context.get("slot_id", ""))
	var had_prior_sign := bool(action_context.get("had_prior_sign", false))
	var lantern_extinguished := bool(action_context.get("lantern_extinguished", false))
	var ally_low_hp := bool(action_context.get("ally_low_hp", false))

	var broken_rules: Array[String] = []
	var kept: Array[Dictionary] = []

	for p in binding_promises:
		var rule := String(p["rule"])
		var violated := false
		match rule:
			PROMISE_NO_BLIND_SHOUT_WITHOUT_SIGN:
				if target_ally_id == unit_id and (channel == CommandChannel.SHOUT or channel == CommandChannel.CODED_CALLOUT) and not had_prior_sign:
					violated = true
			PROMISE_NO_BLUFF_BAIT_ON_ME:
				if target_ally_id == unit_id and (channel == CommandChannel.TACTICAL_BLUFF or (channel == CommandChannel.HAND_SIGNAL and slot_id == CodebookLedger.SLOT_BLUFF_KEY)):
					violated = true
			PROMISE_KEEP_LANTERN_LIT:
				if lantern_extinguished:
					violated = true
			PROMISE_NO_SILENT_ABANDON:
				if channel == CommandChannel.TOTAL_SILENCE and ally_low_hp:
					violated = true

		if violated:
			broken_rules.append(rule)
		else:
			kept.append(p)

	if broken_rules.is_empty():
		return {"violated": false}

	binding_promises = kept
	var doubt_res := apply_doubt_delta(35, "BROKEN_BINDING_PROMISE", event_logger)
	if event_logger != null:
		event_logger.record_friction(
			unit_id,
			"BROKEN_BINDING_PROMISE",
			{"broken_rules": broken_rules}
		)

	return {
		"violated": true,
		"unit_id": unit_id,
		"broken_rules": broken_rules,
		"doubt_result": doubt_res,
		"bluff_refusal_active": has_doubt_state(STATE_BLUFF_REFUSAL),
	}


func get_risk_check_modifiers(check_tags: Array[String]) -> Array[Dictionary]:
	var mods: Array[Dictionary] = []
	if has_nerve_state(STATE_TUNNEL_VISION) and check_tags.has("FOCUS"):
		mods.append(D20Resolver.make_modifier("TUNNEL_VISION_FOCUS", 4))
	if has_nerve_state(STATE_JUMPY_EYES):
		if check_tags.has("AMBUSH"):
			mods.append(D20Resolver.make_modifier("JUMPY_EYES_AMBUSH", 3))
		if check_tags.has("STEADY_HAND"):
			mods.append(D20Resolver.make_modifier("JUMPY_EYES_STEADY_HAND", -3))
	if (doubt_hidden >= DOUBT_VERIFY_THRESHOLD or has_doubt_state(STATE_MANDATORY_VERIFICATION) or has_doubt_state(STATE_BLUFF_REFUSAL)) and check_tags.has("COOP"):
		mods.append(D20Resolver.make_modifier("HIGH_DOUBT_COOP", -3))
	if has_trait("WALKING_BLIND_SPOT"):
		mods.append(D20Resolver.make_modifier("WALKING_BLIND_SPOT_GAMBLE", 2))
	return mods


func get_diegetic_tells() -> Array[String]:
	var tells: Array[String] = []
	if has_nerve_state(STATE_TUNNEL_VISION):
		tells.append("RIGID_STARE")
	if has_nerve_state(STATE_JUMPY_EYES):
		tells.append("SHIFTY_EYES")
	if has_nerve_state(STATE_BROKEN_NOISE):
		tells.append("MUTTERING")
	if has_doubt_state(STATE_MANDATORY_VERIFICATION):
		tells.append("CHECKS_FACE")
	if has_doubt_state(STATE_BLUFF_REFUSAL):
		tells.append("ARMS_CROSSED")
	if not binding_promises.is_empty():
		tells.append("BOUND_OATH")
	if tells.is_empty():
		tells.append("STEADY")
	return tells


func absorb_external_unit_states(unit: CombatUnit) -> void:
	if unit == null:
		return
	for ns in unit.active_nerve_states:
		if not _last_synced_nerve_states.has(ns):
			activate_nerve_state(ns)
	for prev_ns in _last_synced_nerve_states:
		if not unit.active_nerve_states.has(prev_ns) and active_nerve_states.has(prev_ns):
			clear_nerve_state(prev_ns)

	for ds in unit.active_doubt_states:
		if not _last_synced_doubt_states.has(ds):
			activate_doubt_state(ds)
	for prev_ds in _last_synced_doubt_states:
		if not unit.active_doubt_states.has(prev_ds) and active_doubt_states.has(prev_ds):
			clear_doubt_state(prev_ds)


func sync_to_unit(unit: CombatUnit) -> void:
	if unit == null:
		return
	unit.active_nerve_states = active_nerve_states.duplicate()
	unit.active_doubt_states = active_doubt_states.duplicate()
	_last_synced_nerve_states = active_nerve_states.duplicate()
	_last_synced_doubt_states = active_doubt_states.duplicate()
	if has_doubt_state(STATE_BLUFF_REFUSAL):
		if not _had_bluff_refusal_override:
			_saved_priority = String(unit.silent_ai_profile.get("priority", silent_ai_profile.get("priority", "HOLD_LANE")))
			_had_bluff_refusal_override = true
		unit.silent_ai_profile["priority"] = "SELF_PRESERVE"
	elif _had_bluff_refusal_override:
		unit.silent_ai_profile["priority"] = _saved_priority
		_had_bluff_refusal_override = false


func to_schema_dict() -> Dictionary:
	return {
		"unit_id": unit_id,
		"nerve_hidden": nerve_hidden,
		"doubt_hidden": doubt_hidden,
		"active_nerve_states": active_nerve_states.duplicate(),
		"active_doubt_states": active_doubt_states.duplicate(),
		"binding_promises": binding_promises.duplicate(true),
		"silent_ai_profile": silent_ai_profile.duplicate(true),
	}

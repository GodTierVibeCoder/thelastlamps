class_name D20Resolver
extends RefCounted
## Pure headless d20 Risk Check resolver with live modifier aggregation,
## Push Your Luck ("Buying the Odds"), deterministic seeded RNG, and Four-Tier resolution.
##
## Hard Rule: Never invoke for baseline actions (Gaze locks, clean Codebook commands,
## Listener interrupts, or deterministic Code Fog). Reserve strictly for high-stakes gambles.

const OUTCOME_CRITICAL_SUCCESS := "CRITICAL_SUCCESS"
const OUTCOME_CLEAN_SUCCESS := "CLEAN_SUCCESS"
const OUTCOME_COSTLY_SUCCESS := "COSTLY_SUCCESS"
const OUTCOME_HARD_FAIL := "HARD_FAIL"

const TRIGGER_EXPLORATION_GAMBLE := "EXPLORATION_GAMBLE"
const TRIGGER_COMBAT_IMPROVISATION := "COMBAT_IMPROVISATION"
const TRIGGER_OPSEC_SOCIAL := "OPSEC_SOCIAL"
const TRIGGER_SHOP_HAGGLE := "SHOP_HAGGLE"
const TRIGGER_NAMING_DISRUPTION := "NAMING_DISRUPTION"

const VALID_TRIGGERS: Array[String] = [
	TRIGGER_EXPLORATION_GAMBLE,
	TRIGGER_COMBAT_IMPROVISATION,
	TRIGGER_OPSEC_SOCIAL,
	TRIGGER_SHOP_HAGGLE,
	TRIGGER_NAMING_DISRUPTION,
]

const COSTLY_MARGIN := 3
const CRIT_MARGIN := 5

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _seed_value: int = 0


func _init(seed_value: int = 0) -> void:
	set_seed(seed_value)


func set_seed(seed_value: int) -> void:
	_seed_value = seed_value
	if seed_value == 0:
		_rng.randomize()
	else:
		_rng.seed = seed_value


func get_seed() -> int:
	return _seed_value


static func is_valid_trigger(trigger_category: String) -> bool:
	return VALID_TRIGGERS.has(trigger_category)


static func make_modifier(source: String, value: int) -> Dictionary:
	return {
		"source": source,
		"value": value,
		"type": "BUFF" if value >= 0 else "DEBUFF",
	}


static func make_push_option(
	id: String,
	bonus: int,
	cost_type: String,
	cost_value: int = 1,
	selected: bool = false
) -> Dictionary:
	return {
		"id": id,
		"bonus": bonus,
		"cost_type": cost_type,
		"cost_value": cost_value,
		"selected": selected,
	}


static func set_push_option_selected(request: Dictionary, push_id: String, selected: bool) -> Dictionary:
	var updated: Dictionary = request.duplicate(true)
	var options: Array = updated.get("push_options", [])
	for i in range(options.size()):
		var opt: Dictionary = options[i]
		if String(opt.get("id", "")) == push_id:
			opt["selected"] = selected
			options[i] = opt
	updated["push_options"] = options
	return updated


static func build_standard_modifiers(context: Dictionary) -> Array[Dictionary]:
	var mods: Array[Dictionary] = []
	if bool(context.get("doorway_scouted", false)):
		mods.append(make_modifier("DOORWAY_SCOUTED", 3))
	if bool(context.get("ally_spotter", false)):
		mods.append(make_modifier("ALLY_SPOTTER", 2))
	if bool(context.get("pitch_darkness", false)):
		mods.append(make_modifier("DARKNESS", -3))
	if bool(context.get("high_room_noise", false)):
		mods.append(make_modifier("HIGH_ROOM_NOISE", -2))
	if bool(context.get("tunnel_vision_focus", false)):
		mods.append(make_modifier("TUNNEL_VISION_FOCUS", 4))
	if bool(context.get("jumpy_eyes_ambush", false)):
		mods.append(make_modifier("JUMPY_EYES_AMBUSH", 3))
	if bool(context.get("jumpy_eyes_steady_hand", false)):
		mods.append(make_modifier("JUMPY_EYES_STEADY_HAND", -3))
	if bool(context.get("high_doubt_coop", false)):
		mods.append(make_modifier("HIGH_DOUBT_COOP", -3))
	if bool(context.get("clean_black_ink", false)):
		mods.append(make_modifier("CLEAN_BLACK_INK", 2))
	if bool(context.get("rested_sleep", false)):
		mods.append(make_modifier("RESTED_SLEEP", 2))
	if bool(context.get("light_doze", false)):
		mods.append(make_modifier("LIGHT_DOZE", -2))
	if bool(context.get("pencil_fog", false)):
		mods.append(make_modifier("PENCIL_FOG", -2))
	if bool(context.get("proper_tool", false)):
		mods.append(make_modifier("PROPER_TOOL", 2))
	if bool(context.get("bare_handed", false)):
		mods.append(make_modifier("BARE_HANDED", -2))
	return mods


func classify_outcome(
	raw_roll: int,
	net_modifier: int,
	target_dc: int,
	convert_nat1_to_costly: bool = false
) -> String:
	var total := raw_roll + net_modifier
	if raw_roll == 1:
		if convert_nat1_to_costly:
			return OUTCOME_COSTLY_SUCCESS
		return OUTCOME_HARD_FAIL
	if raw_roll == 20 or total >= target_dc + CRIT_MARGIN:
		return OUTCOME_CRITICAL_SUCCESS
	if total >= target_dc:
		return OUTCOME_CLEAN_SUCCESS
	if total >= target_dc - COSTLY_MARGIN:
		return OUTCOME_COSTLY_SUCCESS
	return OUTCOME_HARD_FAIL


func preview_odds(request: Dictionary) -> Dictionary:
	var target_dc := int(request.get("target_dc", 10))
	var convert_nat1 := bool(request.get("convert_nat1_to_costly", false))

	var base_total := 0
	var push_total := 0
	var buffs: Array[Dictionary] = []
	var debuffs: Array[Dictionary] = []
	var selected_pushes: Array[Dictionary] = []
	var push_costs: Array[Dictionary] = []

	for mod in request.get("modifiers", []):
		if typeof(mod) != TYPE_DICTIONARY:
			continue
		var val := int(mod.get("value", 0))
		base_total += val
		var entry := {
			"source": String(mod.get("source", "UNKNOWN")),
			"value": val,
			"type": String(mod.get("type", "BUFF" if val >= 0 else "DEBUFF")),
		}
		if val >= 0:
			buffs.append(entry)
		else:
			debuffs.append(entry)

	for opt in request.get("push_options", []):
		if typeof(opt) != TYPE_DICTIONARY:
			continue
		if bool(opt.get("selected", false)):
			var bonus := int(opt.get("bonus", 0))
			push_total += bonus
			var push_entry: Dictionary = opt.duplicate(true)
			selected_pushes.append(push_entry)
			buffs.append({
				"source": String(opt.get("id", "PUSH")),
				"value": bonus,
				"type": "PUSH_BUFF",
			})
			push_costs.append({
				"source": String(opt.get("id", "PUSH")),
				"cost_type": String(opt.get("cost_type", "")),
				"cost_value": int(opt.get("cost_value", 1)),
			})

	var net_modifier := base_total + push_total

	var counts := {
		OUTCOME_CRITICAL_SUCCESS: 0,
		OUTCOME_CLEAN_SUCCESS: 0,
		OUTCOME_COSTLY_SUCCESS: 0,
		OUTCOME_HARD_FAIL: 0,
	}
	for face in range(1, 21):
		var tier := classify_outcome(face, net_modifier, target_dc, convert_nat1)
		counts[tier] = int(counts[tier]) + 1

	return {
		"check_id": String(request.get("check_id", "")),
		"actor_id": String(request.get("actor_id", "PROTAGONIST")),
		"target_dc": target_dc,
		"base_modifier": base_total,
		"push_modifier": push_total,
		"net_modifier": net_modifier,
		"buffs": buffs,
		"debuffs": debuffs,
		"selected_pushes": selected_pushes,
		"push_costs": push_costs,
		"total_bands": {
			"critical_min_total": target_dc + CRIT_MARGIN,
			"clean_min_total": target_dc,
			"costly_min_total": target_dc - COSTLY_MARGIN,
			"hard_fail_max_total": target_dc - COSTLY_MARGIN - 1,
		},
		"face_counts": counts,
		"probabilities": {
			OUTCOME_CRITICAL_SUCCESS: float(counts[OUTCOME_CRITICAL_SUCCESS]) / 20.0,
			OUTCOME_CLEAN_SUCCESS: float(counts[OUTCOME_CLEAN_SUCCESS]) / 20.0,
			OUTCOME_COSTLY_SUCCESS: float(counts[OUTCOME_COSTLY_SUCCESS]) / 20.0,
			OUTCOME_HARD_FAIL: float(counts[OUTCOME_HARD_FAIL]) / 20.0,
		},
	}


func resolve(
	request: Dictionary,
	forced_roll: int = -1,
	event_logger: EventLogger = null
) -> Dictionary:
	var trigger_category := String(request.get("trigger_category", TRIGGER_EXPLORATION_GAMBLE))
	if not is_valid_trigger(trigger_category):
		return {
			"ok": false,
			"error": "INVALID_TRIGGER_CATEGORY",
			"trigger_category": trigger_category,
		}

	var preview := preview_odds(request)
	var target_dc := int(preview["target_dc"])
	var net_modifier := int(preview["net_modifier"])
	var convert_nat1 := bool(request.get("convert_nat1_to_costly", false))

	var raw_roll: int
	if forced_roll >= 1 and forced_roll <= 20:
		raw_roll = forced_roll
	else:
		raw_roll = _rng.randi_range(1, 20)

	var total := raw_roll + net_modifier
	var outcome := classify_outcome(raw_roll, net_modifier, target_dc, convert_nat1)
	var nat1_converted := (raw_roll == 1 and convert_nat1)

	var applied_costs: Array[Dictionary] = []
	for cost in preview["push_costs"]:
		applied_costs.append(cost.duplicate(true))

	var costly_penalty: Dictionary = {}
	if outcome == OUTCOME_COSTLY_SUCCESS:
		var custom_costs: Array = request.get("costly_costs", [])
		if not custom_costs.is_empty():
			for cc in custom_costs:
				if typeof(cc) == TYPE_DICTIONARY:
					var c_entry: Dictionary = {
						"source": "COSTLY_SUCCESS",
						"cost_type": String(cc.get("cost_type", "ROOM_EXPOSURE")),
						"cost_value": int(cc.get("cost_value", 1)),
					}
					if cc.has("target_unit_ids"):
						c_entry["target_unit_ids"] = cc["target_unit_ids"].duplicate()
					applied_costs.append(c_entry)
			if not applied_costs.is_empty():
				costly_penalty = applied_costs[applied_costs.size() - 1].duplicate(true)
		else:
			costly_penalty = {
				"source": "COSTLY_SUCCESS",
				"cost_type": String(request.get("costly_cost_type", "ROOM_EXPOSURE")),
				"cost_value": int(request.get("costly_cost_value", 1)),
			}
			applied_costs.append(costly_penalty.duplicate(true))

	var result := {
		"ok": true,
		"check_id": String(request.get("check_id", "")),
		"actor_id": String(request.get("actor_id", "PROTAGONIST")),
		"trigger_category": trigger_category,
		"target_dc": target_dc,
		"raw_roll": raw_roll,
		"base_modifier": int(preview["base_modifier"]),
		"push_modifier": int(preview["push_modifier"]),
		"net_modifier": net_modifier,
		"total": total,
		"outcome": outcome,
		"succeeded": outcome != OUTCOME_HARD_FAIL,
		"is_critical": outcome == OUTCOME_CRITICAL_SUCCESS,
		"is_costly": outcome == OUTCOME_COSTLY_SUCCESS,
		"nat1_converted": nat1_converted,
		"bonus_granted": outcome == OUTCOME_CRITICAL_SUCCESS,
		"push_costs": preview["push_costs"],
		"costly_penalty": costly_penalty,
		"applied_costs": applied_costs,
	}

	if event_logger != null:
		event_logger.record(
			EventLogger.EVT_RISK_CHECK,
			String(result["actor_id"]),
			{
				"check_id": result["check_id"],
				"trigger_category": trigger_category,
				"raw_roll": raw_roll,
				"net_modifier": net_modifier,
				"total": total,
				"target_dc": target_dc,
				"outcome": outcome,
				"applied_costs": applied_costs,
			}
		)

	return result

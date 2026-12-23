class_name CombatState
extends RefCounted
## Pure headless CombatState container matching Section 2 data schema.

var turn: int = 1
var room_exposure: int = 0
var lantern_lit: bool = true
var district_id: String = "ZONE_0_DRY_SLUICES"
var room_id: String = "ROOM_01"
var protagonist_id: String = "PROTAGONIST"

var floor_knowledge: Dictionary = {
	"burned_shouts": [] as Array[String],
	"clocked_shouts": [] as Array[String],
	"burned_signs": [] as Array[String],
	"mimic_voice_samples": {} as Dictionary,
	"leaked_names": [] as Array[String],
}

var active_bluff_flags: Dictionary = {} # unit_id -> {"invert_next_shout": bool, "setup_turn": int}
var prior_sign_allies: Dictionary = {} # ally_id -> bool (tracks whether ally received a Hand Sign in current room)

var gaze_graph: GazeGraph = GazeGraph.new()
var codebook: CodebookLedger = CodebookLedger.new()
var psychology: PsychologyEngine = PsychologyEngine.new()

var units: Dictionary = {} # unit_id -> CombatUnit
var party_order: Array[String] = []
var enemy_order: Array[String] = []


func add_unit(unit: CombatUnit) -> void:
	units[unit.unit_id] = unit
	if unit.team == CombatUnit.TEAM_PARTY:
		if not party_order.has(unit.unit_id):
			party_order.append(unit.unit_id)
		if unit.is_protagonist:
			protagonist_id = unit.unit_id
		psychology.register_unit(unit)
	else:
		if not enemy_order.has(unit.unit_id):
			enemy_order.append(unit.unit_id)


func get_unit(unit_id: String) -> CombatUnit:
	if units.has(unit_id):
		return units[unit_id]
	return null


func get_living_party() -> Array[CombatUnit]:
	var result: Array[CombatUnit] = []
	for uid in party_order:
		var u: CombatUnit = units[uid]
		if u.is_alive:
			result.append(u)
	return result


func get_living_companions() -> Array[CombatUnit]:
	var result: Array[CombatUnit] = []
	for uid in party_order:
		var u: CombatUnit = units[uid]
		if u.is_alive and not u.is_protagonist:
			result.append(u)
	return result


func get_living_enemies() -> Array[CombatUnit]:
	var result: Array[CombatUnit] = []
	for eid in enemy_order:
		var e: CombatUnit = units[eid]
		if e.is_alive:
			result.append(e)
	return result


func mark_clocked_shout(slot_id: String) -> void:
	var clocked: Array = floor_knowledge["clocked_shouts"]
	if not clocked.has(slot_id) and not floor_knowledge["burned_shouts"].has(slot_id):
		clocked.append(slot_id)


func mark_burned_shout(slot_id: String) -> void:
	var burned: Array = floor_knowledge["burned_shouts"]
	if not burned.has(slot_id):
		burned.append(slot_id)
	floor_knowledge["clocked_shouts"].erase(slot_id)


func mark_burned_sign(slot_id: String) -> void:
	var burned: Array = floor_knowledge["burned_signs"]
	if not burned.has(slot_id):
		burned.append(slot_id)


func get_mimic_voice_samples(speaker_id: String) -> int:
	return int(floor_knowledge["mimic_voice_samples"].get(speaker_id, 0))


func add_mimic_voice_sample(speaker_id: String, amount: int = 1) -> int:
	var updated := get_mimic_voice_samples(speaker_id) + amount
	floor_knowledge["mimic_voice_samples"][speaker_id] = updated
	return updated


func has_invert_bluff(unit_id: String) -> bool:
	if not active_bluff_flags.has(unit_id):
		return false
	return bool(active_bluff_flags[unit_id].get("invert_next_shout", false))


func set_invert_bluff(unit_id: String) -> void:
	active_bluff_flags[unit_id] = {
		"invert_next_shout": true,
		"setup_turn": turn,
	}


func consume_invert_bluff(unit_id: String) -> bool:
	if not has_invert_bluff(unit_id):
		return false
	active_bluff_flags.erase(unit_id)
	return true


func record_prior_sign(ally_id: String) -> void:
	if not ally_id.is_empty():
		prior_sign_allies[ally_id] = true


func has_prior_sign(ally_id: String) -> bool:
	return bool(prior_sign_allies.get(ally_id, false))


func to_schema_dict() -> Dictionary:
	return {
		"turn": turn,
		"room_exposure": room_exposure,
		"floor_knowledge": floor_knowledge.duplicate(true),
		"gaze_locks": gaze_graph.to_schema_dict(),
		"active_bluff_flags": active_bluff_flags.duplicate(true),
		"psychology": psychology.to_schema_dict(),
	}

class_name ExplorationState
extends RefCounted
## Pure headless state container for Phase 4 top-down dungeon exploration.
## Zero Node or UI imports. Tracks Marching Watch roles, Pace, finite Salvage/Inventory,
## roaming enemy patrols, physical breadcrumbs, anti-automap hand sketches, floor rumor graph,
## and Turn 1 combat handoff state.

const PACE_CREEP := "CREEP"
const PACE_SPRINT := "SPRINT"

const WATCH_POINT := "POINT"
const WATCH_REARGUARD := "REARGUARD"
const WATCH_LISTENER := "LISTENER"

var district_id: String = "ZONE_0_DRY_SLUICES"
var current_room_id: String = ""
var party_cell: Vector2i = Vector2i(2, 1)
var facing: Vector2i = Vector2i(1, 0)
var pace: String = PACE_CREEP
var step_count: int = 0

var marching_watch: Dictionary = {
	WATCH_POINT: "PROTAGONIST",
	WATCH_REARGUARD: "COMPANION_A",
	WATCH_LISTENER: "COMPANION_B",
}

var party_units: Dictionary = {} # unit_id -> CombatUnit
var party_order: Array[String] = []
var protagonist_id: String = "PROTAGONIST"
var psychology: PsychologyEngine = PsychologyEngine.new()

var salvage_count: int = 2
var inventory: Dictionary = {} # item_id -> int uses (-1 = reusable)
var unlocked_decks: Array[String] = []
var passphrase_bonus_slips: int = 0
var known_mortal_names: Array[String] = []

var room_exposure: int = 0
var lantern_lit: bool = true
var patrols_paused_in_alcove: bool = false

var patrols: Array[Dictionary] = []         # roaming enemies loaded from LDtk
var patrols_initialized: bool = false
var scavenged_nodes: Dictionary = {}        # node_id -> true (finite non-respawning)
var scouted_doors: Dictionary = {}          # door_id -> scout report dict
var breadcrumbs: Array[Dictionary] = []     # placed physical trail markers
var hand_drawn_map: Dictionary = {}         # room_id -> {sketched, mapper_id, reliable, notes}
var noise_ripples: Array[Dictionary] = []   # [{room_id, cell, radius, source, step}]
var pending_combat_setup: Dictionary = {}   # Turn 1 pre-locked Gaze, free sign, or 0-Gaze ambush

var floor_knowledge: Dictionary = {
	"burned_shouts": [] as Array[String],
	"clocked_shouts": [] as Array[String],
	"burned_signs": [] as Array[String],
	"mimic_voice_samples": {} as Dictionary,
	"leaked_names": [] as Array[String],
	"sold_intel_flags": [] as Array[String],
	"rumor_graph": [] as Array[Dictionary],
}


func add_party_unit(unit: CombatUnit) -> void:
	if unit == null:
		return
	party_units[unit.unit_id] = unit
	if not party_order.has(unit.unit_id):
		party_order.append(unit.unit_id)
	if unit.is_protagonist:
		protagonist_id = unit.unit_id
	psychology.register_unit(unit)


func get_party_unit(unit_id: String) -> CombatUnit:
	return party_units.get(unit_id, null)


func add_item(item_id: String, uses: int = 1) -> void:
	if item_id.is_empty():
		return
	if uses < 0:
		inventory[item_id] = -1
		return
	var existing := int(inventory.get(item_id, 0))
	if existing < 0:
		return
	inventory[item_id] = existing + uses


func has_item(item_id: String) -> bool:
	if not inventory.has(item_id):
		return false
	var count := int(inventory[item_id])
	return count < 0 or count > 0


func get_item_uses(item_id: String) -> int:
	return int(inventory.get(item_id, 0))


func consume_item(item_id: String, amount: int = 1) -> bool:
	if not has_item(item_id):
		return false
	var count := int(inventory[item_id])
	if count < 0:
		return true # Reusable item
	if count < amount:
		return false
	var remaining := count - amount
	if remaining <= 0:
		inventory.erase(item_id)
	else:
		inventory[item_id] = remaining
	return true


func unlock_deck(deck_id: String) -> void:
	if not deck_id.is_empty() and not unlocked_decks.has(deck_id):
		unlocked_decks.append(deck_id)


func record_rumor_intel(intel_type: String, buyer_id: String, details: Dictionary = {}) -> void:
	var flags: Array = floor_knowledge["sold_intel_flags"]
	if not flags.has(intel_type):
		flags.append(intel_type)
	var graph: Array = floor_knowledge["rumor_graph"]
	var entry: Dictionary = {
		"intel_type": intel_type,
		"buyer_id": buyer_id,
		"district_id": district_id,
		"room_id": current_room_id,
		"details": details.duplicate(true),
	}
	graph.append(entry)


func has_sold_intel(intel_type: String) -> bool:
	var flags: Array = floor_knowledge.get("sold_intel_flags", [])
	return flags.has(intel_type)


func has_party_trait(trait_id: String) -> bool:
	for uid in party_order:
		var u: CombatUnit = party_units.get(uid, null)
		if u != null and u.is_alive and u.has_trait(trait_id):
			return true
	return false


func to_schema_dict() -> Dictionary:
	return {
		"district_id": district_id,
		"current_room_id": current_room_id,
		"party_cell": [party_cell.x, party_cell.y],
		"pace": pace,
		"marching_watch": marching_watch.duplicate(true),
		"salvage_count": salvage_count,
		"inventory": inventory.duplicate(true),
		"room_exposure": room_exposure,
		"patrols_paused_in_alcove": patrols_paused_in_alcove,
		"scavenged_nodes": scavenged_nodes.duplicate(true),
		"breadcrumbs": breadcrumbs.duplicate(true),
		"hand_drawn_map": hand_drawn_map.duplicate(true),
		"floor_knowledge": floor_knowledge.duplicate(true),
		"pending_combat_setup": pending_combat_setup.duplicate(true),
	}

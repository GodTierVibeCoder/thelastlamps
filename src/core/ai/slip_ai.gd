class_name SlipAI
extends RefCounted
## Pure headless state machine for Sight-Sensitive enemies (e.g. SLIP_STALKER).
## Reads all behavior tables from CombatUnit.profile_data (/data/enemies.json).

const STATE_WATCHED := "WATCHED"
const STATE_UNWATCHED := "UNWATCHED"
const STATE_AMBUSH_PREPPED := "AMBUSH_PREPPED"
const STATE_STAGGERED := "STAGGERED"
const STATE_DEFEATED := "DEFEATED"

const DEFAULT_WATCHED_ACTIONS: Array[String] = [
	"TELEGRAPHED_LUNGE",
	"GUARD_STANCE",
]

const DEFAULT_UNWATCHED_DISRUPTIONS: Array[String] = [
	"SILENT_FLANK_REPOSITION",
	"SNUFF_LANTERN",
	"PREP_UNBLOCKABLE_AMBUSH",
]

var unit_id: String = ""
var state: String = STATE_WATCHED
var watched_actions: Array[String] = []
var unwatched_disruptions: Array[String] = []
var unwatched_threshold: int = 0

var _watched_cursor: int = 0
var _disruption_cursor: int = 0


func _init(unit: CombatUnit) -> void:
	unit_id = unit.unit_id
	var watched_cfg: Dictionary = unit.profile_data.get("watched_behavior", {})
	var unwatched_cfg: Dictionary = unit.profile_data.get("unwatched_behavior", {})

	for act in watched_cfg.get("actions", DEFAULT_WATCHED_ACTIONS):
		watched_actions.append(String(act))
	if watched_actions.is_empty():
		watched_actions = DEFAULT_WATCHED_ACTIONS.duplicate()

	for dis in unwatched_cfg.get("disruptions", DEFAULT_UNWATCHED_DISRUPTIONS):
		unwatched_disruptions.append(String(dis))
	if unwatched_disruptions.is_empty():
		unwatched_disruptions = DEFAULT_UNWATCHED_DISRUPTIONS.duplicate()

	unwatched_threshold = int(unwatched_cfg.get("triggers_when_gaze_locks_eq", 0))
	state = STATE_WATCHED


func evaluate_gaze(unit: CombatUnit, gaze_count: int) -> Dictionary:
	if not unit.is_alive:
		state = STATE_DEFEATED
		unit.is_solid = false
		return {"unit_id": unit.unit_id, "state": state, "gaze_count": gaze_count, "is_solid": false}

	if unit.is_staggered:
		state = STATE_STAGGERED
		unit.is_solid = true
		return {"unit_id": unit.unit_id, "state": state, "gaze_count": gaze_count, "is_solid": true}

	if gaze_count <= unwatched_threshold:
		if state != STATE_AMBUSH_PREPPED:
			state = STATE_UNWATCHED
		unit.is_solid = false
	else:
		state = STATE_WATCHED
		unit.is_solid = true

	return {
		"unit_id": unit.unit_id,
		"state": state,
		"gaze_count": gaze_count,
		"is_solid": unit.is_solid,
	}


func select_watched_action(unit: CombatUnit, living_party: Array[CombatUnit]) -> Dictionary:
	if not unit.is_alive:
		state = STATE_DEFEATED
		return {"actor_id": unit.unit_id, "action": "NONE", "state": state}

	if unit.is_staggered:
		unit.is_staggered = false
		state = STATE_WATCHED
		return {
			"actor_id": unit.unit_id,
			"action": "RECOVER_STAGGER",
			"target_id": "",
			"damage": 0,
			"state": state,
		}

	if unit.ambush_prepped and not living_party.is_empty():
		unit.ambush_prepped = false
		var ambush_target := _select_party_target(living_party)
		var ambush_dmg := 12
		var dmg_res := ambush_target.take_damage(ambush_dmg)
		return {
			"actor_id": unit.unit_id,
			"action": "EXECUTE_UNBLOCKABLE_AMBUSH",
			"target_id": ambush_target.unit_id,
			"damage": int(dmg_res["applied"]),
			"state": state,
		}

	var action := watched_actions[_watched_cursor % watched_actions.size()]
	_watched_cursor += 1
	unit.guarding = false

	if action == "GUARD_STANCE":
		unit.guarding = true
		return {
			"actor_id": unit.unit_id,
			"action": action,
			"target_id": unit.unit_id,
			"damage": 0,
			"state": state,
		}

	var target := _select_party_target(living_party)
	if target == null:
		return {"actor_id": unit.unit_id, "action": action, "target_id": "", "damage": 0, "state": state}

	var dmg_res := target.take_damage(6)
	return {
		"actor_id": unit.unit_id,
		"action": action,
		"target_id": target.unit_id,
		"damage": int(dmg_res["applied"]),
		"state": state,
	}


func execute_unwatched_disruption(
	unit: CombatUnit,
	combat_state: CombatState,
	event_logger: EventLogger = null
) -> Dictionary:
	if not unit.is_alive:
		state = STATE_DEFEATED
		return {"triggered": false, "unit_id": unit.unit_id}

	state = STATE_UNWATCHED
	unit.is_solid = false
	var disruption := unwatched_disruptions[_disruption_cursor % unwatched_disruptions.size()]
	_disruption_cursor += 1

	var effect_detail: Dictionary = {}
	match disruption:
		"SILENT_FLANK_REPOSITION":
			var old_lane := unit.lane
			unit.lane = CombatUnit.LANE_FLANK if old_lane != CombatUnit.LANE_FLANK else CombatUnit.LANE_REAR
			effect_detail = {"old_lane": old_lane, "new_lane": unit.lane}
		"SNUFF_LANTERN":
			combat_state.lantern_lit = false
			effect_detail = {"lantern_lit": false}
		"PREP_UNBLOCKABLE_AMBUSH":
			unit.ambush_prepped = true
			state = STATE_AMBUSH_PREPPED
			effect_detail = {"ambush_prepped": true}
		_:
			effect_detail = {"disruption": disruption}

	if event_logger != null:
		event_logger.record(
			EventLogger.EVT_UNWATCHED_TRIGGERED,
			unit.unit_id,
			{
				"enemy_id": unit.unit_id,
				"disruption": disruption,
				"state": state,
				"effect": effect_detail,
			}
		)

	return {
		"triggered": true,
		"unit_id": unit.unit_id,
		"state": state,
		"disruption": disruption,
		"effect": effect_detail,
	}


func _select_party_target(living_party: Array[CombatUnit]) -> CombatUnit:
	if living_party.is_empty():
		return null
	for member in living_party:
		if member.lane == CombatUnit.LANE_FRONT:
			return member
	return living_party[0]

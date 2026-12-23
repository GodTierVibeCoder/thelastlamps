class_name BellEarAI
extends RefCounted
## Pure headless state machine for Sound-Sensitive enemies (e.g. BELL_EAR_LISTENER).
## Blind (ignores Gaze count). Tracks shouted slot exposures, adapts via floor memory,
## fires pre-turn counter interrupts on burned slots, and can be baited by Tactical Bluffs.

const STATE_LISTENING := "LISTENING"
const STATE_CLOCKING := "CLOCKING"
const STATE_READY_INTERRUPT := "READY_INTERRUPT"
const STATE_BAITED := "BAITED"
const STATE_STAGGERED := "STAGGERED"
const STATE_DEFEATED := "DEFEATED"

const ACTION_INTERRUPT := "COUNTER_INTERRUPT_SLAM"
const ACTION_BLIND_SWEEP := "BLIND_SWEEP"
const ACTION_RESONANCE_SCREECH := "RESONANCE_SCREECH"

var unit_id: String = ""
var state: String = STATE_LISTENING
var clock_on_exposure: int = 1
var burn_on_exposure: int = 2
var interrupt_priority: String = "BEFORE_COMMANDED_ALLY_ACTION"
var persists_on_floor_if_survives: bool = true

var slot_exposures: Dictionary = {} # slot_id -> int
var pending_interrupt: Dictionary = {}
var baited_counter: Dictionary = {}
var _action_cursor: int = 0


func _init(unit: CombatUnit) -> void:
	unit_id = unit.unit_id
	var audio_cfg: Dictionary = unit.profile_data.get("audio_adaptation", {})
	clock_on_exposure = int(audio_cfg.get("clock_on_exposure", 1))
	burn_on_exposure = int(audio_cfg.get("burn_on_exposure", 2))
	interrupt_priority = String(audio_cfg.get("interrupt_priority", "BEFORE_COMMANDED_ALLY_ACTION"))
	persists_on_floor_if_survives = bool(audio_cfg.get("persists_on_floor_if_survives", true))
	state = STATE_LISTENING


func sync_from_floor_knowledge(floor_knowledge: Dictionary) -> void:
	for slot_id in floor_knowledge.get("clocked_shouts", []):
		var sid := String(slot_id)
		slot_exposures[sid] = maxi(int(slot_exposures.get(sid, 0)), clock_on_exposure)
		if state == STATE_LISTENING:
			state = STATE_CLOCKING

	for slot_id in floor_knowledge.get("burned_shouts", []):
		var sid := String(slot_id)
		slot_exposures[sid] = maxi(int(slot_exposures.get(sid, 0)), burn_on_exposure)
		if state == STATE_LISTENING:
			state = STATE_CLOCKING


func get_slot_exposure(slot_id: String) -> int:
	return int(slot_exposures.get(slot_id, 0))


func will_interrupt_on_shout(
	slot_id: String,
	extra_buffer: int,
	floor_knowledge: Dictionary
) -> bool:
	var already_burned: bool = floor_knowledge.get("burned_shouts", []).has(slot_id)
	var next_exposure := get_slot_exposure(slot_id) + 1
	var effective_burn := burn_on_exposure + extra_buffer
	return already_burned or next_exposure >= effective_burn


func reset_turn_reactions() -> void:
	pending_interrupt.clear()
	baited_counter.clear()
	if state == STATE_READY_INTERRUPT or state == STATE_BAITED:
		state = STATE_CLOCKING if not slot_exposures.is_empty() else STATE_LISTENING


func on_shout_heard(
	unit: CombatUnit,
	slot_id: String,
	target_ally_id: String,
	extra_buffer: int,
	is_bluff_bait: bool,
	combat_state: CombatState,
	event_logger: EventLogger = null
) -> Dictionary:
	if not unit.is_alive:
		state = STATE_DEFEATED
		return {"heard": false, "unit_id": unit.unit_id}

	if unit.is_staggered:
		state = STATE_STAGGERED
		return {"heard": false, "unit_id": unit.unit_id, "staggered": true}

	var already_burned: bool = combat_state.floor_knowledge["burned_shouts"].has(slot_id)
	var exposures := get_slot_exposure(slot_id) + 1
	slot_exposures[slot_id] = exposures

	var effective_burn := burn_on_exposure + extra_buffer

	if is_bluff_bait:
		# Listener hears the fake shouted command and commits onto the decoy,
		# leaving the ally's actual inverted action uninterrupted.
		state = STATE_BAITED
		baited_counter = {
			"listener_id": unit.unit_id,
			"fake_slot_id": slot_id,
			"decoy_target_ally_id": target_ally_id,
			"action": "BAITED_COUNTER_WHIFF",
		}
		if exposures >= effective_burn or already_burned:
			if persists_on_floor_if_survives:
				combat_state.mark_burned_shout(slot_id)
		elif exposures >= clock_on_exposure:
			if persists_on_floor_if_survives:
				combat_state.mark_clocked_shout(slot_id)

		if event_logger != null:
			event_logger.record(
				EventLogger.EVT_LISTENER_BAITED,
				unit.unit_id,
				{
					"listener_id": unit.unit_id,
					"fake_slot_id": slot_id,
					"decoy_target_ally_id": target_ally_id,
					"exposures": exposures,
				}
			)

		return {
			"heard": true,
			"unit_id": unit.unit_id,
			"slot_id": slot_id,
			"exposures": exposures,
			"baited": true,
			"queued_interrupt": false,
			"state": state,
		}

	if already_burned or exposures >= effective_burn:
		if persists_on_floor_if_survives:
			combat_state.mark_burned_shout(slot_id)
		state = STATE_READY_INTERRUPT
		pending_interrupt = {
			"listener_id": unit.unit_id,
			"target_ally_id": target_ally_id,
			"slot_id": slot_id,
			"action": ACTION_INTERRUPT,
			"priority": interrupt_priority,
		}
		if event_logger != null:
			event_logger.record(
				EventLogger.EVT_LISTENER_BURNED,
				unit.unit_id,
				{
					"listener_id": unit.unit_id,
					"slot_id": slot_id,
					"exposures": exposures,
					"effective_burn_threshold": effective_burn,
				}
			)
		return {
			"heard": true,
			"unit_id": unit.unit_id,
			"slot_id": slot_id,
			"exposures": exposures,
			"clocked": false,
			"burned": true,
			"baited": false,
			"queued_interrupt": true,
			"state": state,
		}

	if exposures >= clock_on_exposure:
		if persists_on_floor_if_survives:
			combat_state.mark_clocked_shout(slot_id)
		state = STATE_CLOCKING
		if event_logger != null:
			event_logger.record(
				EventLogger.EVT_LISTENER_CLOCKED,
				unit.unit_id,
				{
					"listener_id": unit.unit_id,
					"slot_id": slot_id,
					"exposures": exposures,
				}
			)
		return {
			"heard": true,
			"unit_id": unit.unit_id,
			"slot_id": slot_id,
			"exposures": exposures,
			"clocked": true,
			"burned": false,
			"baited": false,
			"queued_interrupt": false,
			"state": state,
		}

	return {
		"heard": true,
		"unit_id": unit.unit_id,
		"slot_id": slot_id,
		"exposures": exposures,
		"clocked": false,
		"burned": false,
		"baited": false,
		"queued_interrupt": false,
		"state": state,
	}


func has_pending_interrupt() -> bool:
	return not pending_interrupt.is_empty()


func is_baited() -> bool:
	return not baited_counter.is_empty()


func consume_pending_interrupt(
	unit: CombatUnit,
	target_ally: CombatUnit,
	event_logger: EventLogger = null
) -> Dictionary:
	if pending_interrupt.is_empty() or not unit.is_alive:
		return {}

	var interrupt_data := pending_interrupt.duplicate(true)
	pending_interrupt.clear()

	var dmg_applied := 0
	if target_ally != null and target_ally.is_alive:
		var dmg_res := target_ally.take_damage(8)
		dmg_applied = int(dmg_res["applied"])

	interrupt_data["damage"] = dmg_applied
	interrupt_data["executed"] = true

	if event_logger != null:
		event_logger.record(
			EventLogger.EVT_LISTENER_INTERRUPT,
			unit.unit_id,
			{
				"listener_id": unit.unit_id,
				"target_ally_id": String(interrupt_data.get("target_ally_id", "")),
				"slot_id": String(interrupt_data.get("slot_id", "")),
				"action": String(interrupt_data.get("action", ACTION_INTERRUPT)),
				"damage": dmg_applied,
			}
		)

	return interrupt_data


func consume_baited_counter() -> Dictionary:
	if baited_counter.is_empty():
		return {}
	var data := baited_counter.duplicate(true)
	baited_counter.clear()
	data["executed"] = true
	data["wasted_on_decoy"] = true
	return data


func select_standard_action(unit: CombatUnit, living_party: Array[CombatUnit]) -> Dictionary:
	if not unit.is_alive:
		state = STATE_DEFEATED
		return {"actor_id": unit.unit_id, "action": "NONE", "state": state}

	if unit.is_staggered:
		unit.is_staggered = false
		state = STATE_CLOCKING if not slot_exposures.is_empty() else STATE_LISTENING
		return {
			"actor_id": unit.unit_id,
			"action": "RECOVER_STAGGER",
			"target_id": "",
			"damage": 0,
			"state": state,
		}

	var standard_actions: Array[String] = [ACTION_BLIND_SWEEP, ACTION_RESONANCE_SCREECH]
	var action := standard_actions[_action_cursor % standard_actions.size()]
	_action_cursor += 1

	if living_party.is_empty():
		return {"actor_id": unit.unit_id, "action": action, "target_id": "", "damage": 0, "state": state}

	var target := living_party[0]
	var dmg := 5 if action == ACTION_BLIND_SWEEP else 3
	var dmg_res := target.take_damage(dmg)
	return {
		"actor_id": unit.unit_id,
		"action": action,
		"target_id": target.unit_id,
		"damage": int(dmg_res["applied"]),
		"state": state,
	}

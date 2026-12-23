class_name EventLogger
extends RefCounted
## Pure headless deterministic event logger.
## Records room sightings, shouts, hand signs, bluffs, interrupts, unwatched triggers,
## evidence, friction events, risk checks, and sold intel for Debriefs, Coin Memory,
## and District Wager verification.

const EVT_ROOM_SIGHTING := "ROOM_SIGHTING"
const EVT_EVIDENCE_LOGGED := "EVIDENCE_LOGGED"
const EVT_SHOUT_ISSUED := "SHOUT_ISSUED"
const EVT_SIGN_ISSUED := "SIGN_ISSUED"
const EVT_BLUFF_KEY_SET := "BLUFF_KEY_SET"
const EVT_BLUFF_EXECUTED := "BLUFF_EXECUTED"
const EVT_GAZE_CHANGED := "GAZE_CHANGED"
const EVT_UNWATCHED_TRIGGERED := "UNWATCHED_TRIGGERED"
const EVT_LISTENER_CLOCKED := "LISTENER_CLOCKED"
const EVT_LISTENER_BURNED := "LISTENER_BURNED"
const EVT_LISTENER_INTERRUPT := "LISTENER_INTERRUPT"
const EVT_LISTENER_BAITED := "LISTENER_BAITED"
const EVT_MIMIC_SAMPLE_GAINED := "MIMIC_SAMPLE_GAINED"
const EVT_MIMIC_FAKE_SHOUT := "MIMIC_FAKE_SHOUT"
const EVT_PASSPHRASE_USED := "PASSPHRASE_USED"
const EVT_CODEBOOK_ROTATED := "CODEBOOK_ROTATED"
const EVT_CAMP_POSTURE_SET := "CAMP_POSTURE_SET"
const EVT_INTEL_SOLD := "INTEL_SOLD"
const EVT_FRICTION := "FRICTION_EVENT"
const EVT_RISK_CHECK := "RISK_CHECK_RESOLVED"
const EVT_SILENT_AI_ACTION := "SILENT_AI_ACTION"
const EVT_UNIT_ACTION := "UNIT_ACTION"
const EVT_CODE_FOG_CLEARED := "CODE_FOG_CLEARED"
const EVT_AVATAR_PHASE := "AVATAR_PHASE"
const EVT_NAMING_DISRUPTION := "NAMING_DISRUPTION"
const EVT_ITEM_USED := "ITEM_USED"
const EVT_NPC_ENCOUNTER := "NPC_ENCOUNTER"
const EVT_APOTHEOSIS := "APOTHEOSIS_EVENT"

var _events: Array[Dictionary] = []
var _next_seq: int = 1
var current_district_id: String = ""
var current_room_id: String = ""
var current_turn: int = 0


func set_context(district_id: String, room_id: String, turn: int = 0) -> void:
	current_district_id = district_id
	current_room_id = room_id
	current_turn = turn


func record(
	event_type: String,
	actor_id: String = "",
	payload: Dictionary = {},
	options: Dictionary = {}
) -> Dictionary:
	var entry := {
		"seq": _next_seq,
		"turn": int(options.get("turn", current_turn)),
		"district_id": String(options.get("district_id", current_district_id)),
		"room_id": String(options.get("room_id", current_room_id)),
		"event_type": event_type,
		"actor_id": actor_id,
		"payload": payload.duplicate(true),
		"is_friction": bool(options.get("is_friction", event_type == EVT_FRICTION)),
		"coin_memory_eligible": bool(
			options.get(
				"coin_memory_eligible",
				event_type == EVT_ROOM_SIGHTING or event_type == EVT_EVIDENCE_LOGGED
			)
		),
	}
	_next_seq += 1
	_events.append(entry)
	return entry.duplicate(true)


func record_room_sighting(
	room_id: String,
	sighting_code: String,
	actor_id: String = "PROTAGONIST",
	extra: Dictionary = {},
	mimic_was_trailing: bool = false
) -> Dictionary:
	var payload := extra.duplicate(true)
	payload["sighting_code"] = sighting_code
	payload["mimic_was_trailing"] = mimic_was_trailing
	return record(
		EVT_ROOM_SIGHTING,
		actor_id,
		payload,
		{"room_id": room_id, "coin_memory_eligible": true}
	)


func record_evidence(
	room_id: String,
	evidence_id: String,
	actor_id: String = "PROTAGONIST",
	extra: Dictionary = {}
) -> Dictionary:
	var payload := extra.duplicate(true)
	payload["evidence_id"] = evidence_id
	return record(
		EVT_EVIDENCE_LOGGED,
		actor_id,
		payload,
		{"room_id": room_id, "coin_memory_eligible": true}
	)


func record_friction(
	subject_unit_id: String,
	cause_code: String,
	details: Dictionary = {}
) -> Dictionary:
	var payload := details.duplicate(true)
	payload["subject_unit_id"] = subject_unit_id
	payload["cause_code"] = cause_code
	return record(EVT_FRICTION, subject_unit_id, payload, {"is_friction": true})


func record_sold_intel(intel_type: String, buyer_id: String = "SPECULATOR_NPC", extra: Dictionary = {}) -> Dictionary:
	var payload := extra.duplicate(true)
	payload["intel_type"] = intel_type
	payload["buyer_id"] = buyer_id
	return record(EVT_INTEL_SOLD, "PROTAGONIST", payload)


func clear() -> void:
	_events.clear()
	_next_seq = 1


func get_count() -> int:
	return _events.size()


func get_events() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for e in _events:
		result.append(e.duplicate(true))
	return result


func query_by_type(event_type: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for e in _events:
		if String(e["event_type"]) == event_type:
			result.append(e.duplicate(true))
	return result


func query_by_district(district_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for e in _events:
		if String(e["district_id"]) == district_id:
			result.append(e.duplicate(true))
	return result


func query_by_room(room_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for e in _events:
		if String(e["room_id"]) == room_id:
			result.append(e.duplicate(true))
	return result


func get_friction_logs() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for e in _events:
		if bool(e.get("is_friction", false)):
			result.append(e.duplicate(true))
	return result


func get_coin_memory_candidates(limit: int = 2) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var seen_rooms: Dictionary = {}
	for i in range(_events.size() - 1, -1, -1):
		var e: Dictionary = _events[i]
		if not bool(e.get("coin_memory_eligible", false)):
			continue
		var rid := String(e.get("room_id", ""))
		if seen_rooms.has(rid):
			continue
		seen_rooms[rid] = true
		result.append(e.duplicate(true))
		if result.size() >= limit:
			break
	return result


func get_sold_intel(district_id: String = "") -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for e in _events:
		if String(e["event_type"]) != EVT_INTEL_SOLD:
			continue
		if not district_id.is_empty() and String(e["district_id"]) != district_id:
			continue
		result.append(e.duplicate(true))
	return result


func verify_wager_condition(condition: String, district_id: String) -> bool:
	var district_events := query_by_district(district_id)
	match condition:
		"CLEAR_WITHOUT_CODEBOOK_ROTATION", "NO_CODEBOOK_ROTATION", "WAGER_CANALS_NO_ROTATE":
			for e in district_events:
				if String(e["event_type"]) == EVT_CODEBOOK_ROTATED:
					return false
			return true
		"NO_PASSPHRASE_USED", "WAGER_VAULTS_NO_PASSPHRASE":
			for e in district_events:
				if String(e["event_type"]) == EVT_PASSPHRASE_USED:
					return false
			return true
		"COLD_CAMP_ONLY", "WAGER_CISTERNS_COLD_ONLY":
			for e in district_events:
				if String(e["event_type"]) == EVT_CAMP_POSTURE_SET:
					if String(e["payload"].get("posture", "")) != "COLD_CAMP":
						return false
			return true
		_:
			return false


func to_canonical_json() -> String:
	return JSON.stringify(_events, "", true)


func get_deterministic_digest() -> String:
	return to_canonical_json().sha256_text()

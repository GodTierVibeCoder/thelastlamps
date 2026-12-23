class_name CommandChannel
extends RefCounted
## Command channel constants, tactical inversion table, and structured command builders.

const SHOUT := "SHOUT"
const HAND_SIGNAL := "HAND_SIGNAL"
const CODED_CALLOUT := "CODED_CALLOUT"
const TACTICAL_BLUFF := "TACTICAL_BLUFF"
const TOTAL_SILENCE := "TOTAL_SILENCE"

const INVERTED_SLOT_MAP := {
	"HOLD": "BREAK",
	"BREAK": "HOLD",
	"SHIFT": "TOOL",
	"TOOL": "SHIFT",
}


static func get_inverted_slot(slot_id: String) -> String:
	return String(INVERTED_SLOT_MAP.get(slot_id, "BREAK"))


static func make_shout(
	target_ally_id: String,
	slot_id: String,
	action_target_id: String = "",
	muffled: bool = false
) -> Dictionary:
	return {
		"channel": SHOUT,
		"target_ally_id": target_ally_id,
		"slot_id": slot_id,
		"action_target_id": action_target_id,
		"muffled": muffled,
	}


static func make_coded_callout(
	target_ally_id: String,
	slot_id: String,
	action_target_id: String = "",
	muffled: bool = false
) -> Dictionary:
	return {
		"channel": CODED_CALLOUT,
		"target_ally_id": target_ally_id,
		"slot_id": slot_id,
		"action_target_id": action_target_id,
		"muffled": muffled,
	}


static func make_hand_signal(
	target_ally_id: String,
	slot_id: String,
	action_target_id: String = "",
	sign_width: String = ""
) -> Dictionary:
	return {
		"channel": HAND_SIGNAL,
		"target_ally_id": target_ally_id,
		"slot_id": slot_id,
		"action_target_id": action_target_id,
		"sign_width": sign_width,
	}


static func make_bluff_key_sign(
	target_ally_id: String,
	sign_width: String = ""
) -> Dictionary:
	return {
		"channel": HAND_SIGNAL,
		"target_ally_id": target_ally_id,
		"slot_id": CodebookLedger.SLOT_BLUFF_KEY,
		"action_target_id": "",
		"sign_width": sign_width,
	}


static func make_tactical_bluff(
	target_ally_id: String,
	fake_slot_id: String,
	inverted_action_target_id: String = "",
	inverted_slot_override: String = "",
	allow_unscripted_d20: bool = false,
	d20_request: Dictionary = {},
	forced_d20_roll: int = -1
) -> Dictionary:
	return {
		"channel": TACTICAL_BLUFF,
		"target_ally_id": target_ally_id,
		"slot_id": fake_slot_id,
		"inverted_slot_override": inverted_slot_override,
		"action_target_id": inverted_action_target_id,
		"allow_unscripted_d20": allow_unscripted_d20,
		"d20_request": d20_request,
		"forced_d20_roll": forced_d20_roll,
	}


static func make_total_silence() -> Dictionary:
	return {
		"channel": TOTAL_SILENCE,
	}

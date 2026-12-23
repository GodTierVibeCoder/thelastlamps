class_name CodebookLedger
extends RefCounted
## Pure headless 6-Slot Codebook Ledger matching Section 2 & 3.3 specs.
## Manages the 4 tactical slots (HOLD, BREAK, SHIFT, TOOL), Bluff Key, Passphrase Strip,
## Ink State transitions, Tight/Broad sign toggles, and deterministic Code Fog.

const INK_BLACK := "BLACK"
const INK_RED_UNDERLINE := "RED_UNDERLINE"
const INK_BURNED_EAR := "BURNED_EAR"
const INK_BURNED_EYE := "BURNED_EYE"
const INK_PENCIL_FOG := "PENCIL_FOG"

const WIDTH_TIGHT := "TIGHT"
const WIDTH_BROAD := "BROAD"

const SLOT_HOLD := "HOLD"
const SLOT_BREAK := "BREAK"
const SLOT_SHIFT := "SHIFT"
const SLOT_TOOL := "TOOL"
const SLOT_BLUFF_KEY := "BLUFF_KEY"

const TACTICAL_SLOTS: Array[String] = [
	SLOT_HOLD,
	SLOT_BREAK,
	SLOT_SHIFT,
	SLOT_TOOL,
]

var active_dialect_deck_id: String = "DIALECT_DECK_01"
var deck_bonus: Dictionary = {}
var slots: Dictionary = {}
var bluff_key: Dictionary = {}
var passphrase_strip: Array[Dictionary] = []


func _init(deck_data: Dictionary = {}, author_id: String = "PROTAGONIST", passphrase_count: int = 3) -> void:
	setup_from_deck(deck_data, author_id, passphrase_count)


func setup_from_deck(
	deck_data: Dictionary = {},
	author_id: String = "PROTAGONIST",
	passphrase_count: int = 3
) -> void:
	active_dialect_deck_id = String(deck_data.get("deck_id", "DIALECT_DECK_01"))
	deck_bonus = deck_data.get("mechanical_bonus", {}).duplicate(true)
	slots.clear()

	var deck_slots: Dictionary = deck_data.get("slots", {})
	for slot_id in TACTICAL_SLOTS:
		var entries: Array = deck_slots.get(slot_id, [])
		var first_id := "%s_%s_1" % [active_dialect_deck_id, slot_id]
		if not entries.is_empty() and typeof(entries[0]) == TYPE_DICTIONARY:
			first_id = String(entries[0].get("id", first_id))
		slots[slot_id] = {
			"slot_id": slot_id,
			"entry_index": 0,
			"shout_text_id": first_id,
			"shout_ink": INK_BLACK,
			"sign_ink": INK_BLACK,
			"sign_width": WIDTH_TIGHT,
			"author_id": author_id,
			"fog_unit_ids": [] as Array[String],
			"shout_exposures": 0,
			"sign_exposures": 0,
		}

	var bluff_data: Dictionary = deck_data.get("bluff_key", {})
	bluff_key = {
		"slot_id": SLOT_BLUFF_KEY,
		"sign_text_id": String(bluff_data.get("id", "%s_BLUFF" % active_dialect_deck_id)),
		"sign_ink": INK_BLACK,
		"sign_width": WIDTH_TIGHT,
		"fog_unit_ids": [] as Array[String],
		"sign_exposures": 0,
	}

	passphrase_strip.clear()
	for i in range(passphrase_count):
		passphrase_strip.append({
			"id": "PASS_%d" % (i + 1),
			"source_event_id": "START_DEFAULT",
			"used": false,
		})


func has_slot(slot_id: String) -> bool:
	return slots.has(slot_id) or slot_id == SLOT_BLUFF_KEY


func get_slot(slot_id: String) -> Dictionary:
	if slot_id == SLOT_BLUFF_KEY:
		return bluff_key.duplicate(true)
	if slots.has(slot_id):
		return slots[slot_id].duplicate(true)
	return {}


func set_sign_width(slot_id: String, width: String) -> bool:
	if width != WIDTH_TIGHT and width != WIDTH_BROAD:
		return false
	if slot_id == SLOT_BLUFF_KEY:
		bluff_key["sign_width"] = width
		return true
	if slots.has(slot_id):
		slots[slot_id]["sign_width"] = width
		return true
	return false


func get_sign_width(slot_id: String) -> String:
	if slot_id == SLOT_BLUFF_KEY:
		return String(bluff_key.get("sign_width", WIDTH_TIGHT))
	if slots.has(slot_id):
		return String(slots[slot_id].get("sign_width", WIDTH_TIGHT))
	return WIDTH_TIGHT


func add_fog_for_unit(slot_id: String, unit_id: String) -> bool:
	var target: Dictionary
	if slot_id == SLOT_BLUFF_KEY:
		target = bluff_key
	elif slots.has(slot_id):
		target = slots[slot_id]
	else:
		return false

	var fog_list: Array = target["fog_unit_ids"]
	if not fog_list.has(unit_id):
		fog_list.append(unit_id)
	if slot_id != SLOT_BLUFF_KEY and String(target["shout_ink"]) == INK_BLACK:
		target["shout_ink"] = INK_PENCIL_FOG
	if String(target["sign_ink"]) == INK_BLACK:
		target["sign_ink"] = INK_PENCIL_FOG
	return true


func is_foggy_for_unit(slot_id: String, unit_id: String) -> bool:
	if slot_id == SLOT_BLUFF_KEY:
		return bluff_key["fog_unit_ids"].has(unit_id)
	if slots.has(slot_id):
		return slots[slot_id]["fog_unit_ids"].has(unit_id)
	return false


func clear_fog_for_unit(slot_id: String, unit_id: String) -> bool:
	var target: Dictionary
	if slot_id == SLOT_BLUFF_KEY:
		target = bluff_key
	elif slots.has(slot_id):
		target = slots[slot_id]
	else:
		return false

	var fog_list: Array = target["fog_unit_ids"]
	if not fog_list.has(unit_id):
		return false
	fog_list.erase(unit_id)
	if fog_list.is_empty():
		if slot_id != SLOT_BLUFF_KEY and String(target["shout_ink"]) == INK_PENCIL_FOG:
			target["shout_ink"] = INK_BLACK
		if String(target["sign_ink"]) == INK_PENCIL_FOG:
			target["sign_ink"] = INK_BLACK
	return true


func get_extra_shout_buffer() -> int:
	return int(deck_bonus.get("extra_exposures_before_burn", 0))


func get_extra_tight_sign_buffer() -> int:
	return int(deck_bonus.get("extra_visual_exposures_before_burn", 0))


func record_shout_exposure(
	slot_id: String,
	clock_threshold: int = 1,
	burn_threshold: int = 2,
	extra_buffer: int = 0
) -> Dictionary:
	if not slots.has(slot_id):
		return {"ok": false, "slot_id": slot_id}

	var slot: Dictionary = slots[slot_id]
	var ink_before := String(slot["shout_ink"])
	var exposures := int(slot["shout_exposures"]) + 1
	slot["shout_exposures"] = exposures

	var effective_burn := burn_threshold + extra_buffer
	var ink_after := ink_before
	var clocked_now := false
	var burned_now := false

	if exposures >= effective_burn or ink_before == INK_BURNED_EAR:
		ink_after = INK_BURNED_EAR
		burned_now = true
	elif exposures >= clock_threshold:
		if ink_before != INK_BURNED_EAR:
			ink_after = INK_RED_UNDERLINE
			clocked_now = (ink_before != INK_RED_UNDERLINE)

	slot["shout_ink"] = ink_after
	return {
		"ok": true,
		"slot_id": slot_id,
		"exposures": exposures,
		"effective_burn_threshold": effective_burn,
		"ink_before": ink_before,
		"ink_after": ink_after,
		"clocked_now": clocked_now,
		"burned_now": burned_now,
		"is_burned": ink_after == INK_BURNED_EAR,
	}


func record_sign_exposure(
	slot_id: String,
	sign_width: String = "",
	burn_threshold: int = 2
) -> Dictionary:
	var target: Dictionary
	if slot_id == SLOT_BLUFF_KEY:
		target = bluff_key
	elif slots.has(slot_id):
		target = slots[slot_id]
	else:
		return {"ok": false, "slot_id": slot_id}

	var width := sign_width if not sign_width.is_empty() else String(target.get("sign_width", WIDTH_TIGHT))
	var delta := 2 if width == WIDTH_BROAD else 1
	var extra := get_extra_tight_sign_buffer() if width == WIDTH_TIGHT else 0
	var effective_burn := burn_threshold + extra

	var ink_before := String(target["sign_ink"])
	var exposures := int(target["sign_exposures"]) + delta
	target["sign_exposures"] = exposures

	var ink_after := ink_before
	if exposures >= effective_burn or ink_before == INK_BURNED_EYE:
		ink_after = INK_BURNED_EYE
	elif exposures >= 1:
		ink_after = INK_RED_UNDERLINE

	target["sign_ink"] = ink_after
	return {
		"ok": true,
		"slot_id": slot_id,
		"sign_width": width,
		"delta": delta,
		"exposures": exposures,
		"effective_burn_threshold": effective_burn,
		"ink_before": ink_before,
		"ink_after": ink_after,
		"is_burned": ink_after == INK_BURNED_EYE,
	}


func sync_from_floor_knowledge(floor_knowledge: Dictionary) -> void:
	var burned_shouts: Array = floor_knowledge.get("burned_shouts", [])
	var clocked_shouts: Array = floor_knowledge.get("clocked_shouts", [])
	var burned_signs: Array = floor_knowledge.get("burned_signs", [])

	for slot_id in TACTICAL_SLOTS:
		var slot: Dictionary = slots[slot_id]
		if burned_shouts.has(slot_id):
			slot["shout_ink"] = INK_BURNED_EAR
			slot["shout_exposures"] = maxi(int(slot["shout_exposures"]), 2)
		elif clocked_shouts.has(slot_id) and String(slot["shout_ink"]) != INK_BURNED_EAR:
			slot["shout_ink"] = INK_RED_UNDERLINE
			slot["shout_exposures"] = maxi(int(slot["shout_exposures"]), 1)

		if burned_signs.has(slot_id):
			slot["sign_ink"] = INK_BURNED_EYE
			slot["sign_exposures"] = maxi(int(slot["sign_exposures"]), 2)

	if burned_signs.has(SLOT_BLUFF_KEY):
		bluff_key["sign_ink"] = INK_BURNED_EYE
		bluff_key["sign_exposures"] = maxi(int(bluff_key["sign_exposures"]), 2)


func has_unused_passphrase() -> bool:
	for slip in passphrase_strip:
		if not bool(slip.get("used", false)):
			return true
	return false


func get_unused_passphrase_count() -> int:
	var count := 0
	for slip in passphrase_strip:
		if not bool(slip.get("used", false)):
			count += 1
	return count


func consume_passphrase(verifier_id: String = "") -> Dictionary:
	for i in range(passphrase_strip.size()):
		if not bool(passphrase_strip[i].get("used", false)):
			passphrase_strip[i]["used"] = true
			passphrase_strip[i]["used_by"] = verifier_id
			return passphrase_strip[i].duplicate(true)
	return {}


func mint_passphrase(source_event_id: String) -> Dictionary:
	var next_num := passphrase_strip.size() + 1
	var slip := {
		"id": "PASS_%d" % next_num,
		"source_event_id": source_event_id,
		"used": false,
	}
	passphrase_strip.append(slip)
	return slip.duplicate(true)


func to_schema_dict() -> Dictionary:
	var slot_list: Array[Dictionary] = []
	for slot_id in TACTICAL_SLOTS:
		slot_list.append(slots[slot_id].duplicate(true))
	return {
		"active_dialect_deck_id": active_dialect_deck_id,
		"slots": slot_list,
		"bluff_key": bluff_key.duplicate(true),
		"passphrase_strip": passphrase_strip.duplicate(true),
	}

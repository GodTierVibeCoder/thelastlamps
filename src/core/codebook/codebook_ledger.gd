class_name CodebookLedger
extends RefCounted
## Pure headless 6-Slot Codebook Ledger matching Section 2, 3.3, and 3.6 specs.
## Manages the 4 tactical slots (HOLD, BREAK, SHIFT, TOOL), Bluff Key, Passphrase Strip,
## Ink State transitions, Tight/Broad sign toggles, deterministic Code Fog,
## Codebook rotations (Cycle, Authorship, Tear Card), and Coin Memory passphrases.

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

const AUTHORSHIP_DOUBT_DELTA := -15

var active_dialect_deck_id: String = "DIALECT_DECK_01"
var active_deck_display_name: String = "DIALECT_DECK_01"
var deck_bonus: Dictionary = {}
var slots: Dictionary = {}
var bluff_key: Dictionary = {}
var passphrase_strip: Array[Dictionary] = []

var _deck_data: Dictionary = {}


func _init(deck_data: Dictionary = {}, author_id: String = "PROTAGONIST", passphrase_count: int = 3) -> void:
	setup_from_deck(deck_data, author_id, passphrase_count)


func setup_from_deck(
	deck_data: Dictionary = {},
	author_id: String = "PROTAGONIST",
	passphrase_count: int = 3
) -> void:
	_deck_data = deck_data.duplicate(true)
	active_dialect_deck_id = String(deck_data.get("deck_id", "DIALECT_DECK_01"))
	active_deck_display_name = String(deck_data.get("display_name", active_dialect_deck_id))
	deck_bonus = deck_data.get("mechanical_bonus", {}).duplicate(true)
	slots.clear()

	var deck_slots: Dictionary = deck_data.get("slots", {})
	for slot_id in TACTICAL_SLOTS:
		var entries: Array = deck_slots.get(slot_id, [])
		var first_id := "%s_%s_1" % [active_dialect_deck_id, slot_id]
		var shout_text := slot_id
		var sign_text := slot_id
		if not entries.is_empty() and typeof(entries[0]) == TYPE_DICTIONARY:
			first_id = String(entries[0].get("id", first_id))
			shout_text = String(entries[0].get("shout", slot_id))
			sign_text = String(entries[0].get("sign", slot_id))
		slots[slot_id] = {
			"slot_id": slot_id,
			"entry_index": 0,
			"shout_text_id": first_id,
			"shout_text": shout_text,
			"sign_text": sign_text,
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
		"sign_text": String(bluff_data.get("sign", SLOT_BLUFF_KEY)),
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
			"compromised": false,
		})


func has_slot(slot_id: String) -> bool:
	return slots.has(slot_id) or slot_id == SLOT_BLUFF_KEY


func get_slot(slot_id: String) -> Dictionary:
	if slot_id == SLOT_BLUFF_KEY:
		return bluff_key.duplicate(true)
	if slots.has(slot_id):
		return slots[slot_id].duplicate(true)
	return {}


func get_slot_shout_text(slot_id: String) -> String:
	if slots.has(slot_id):
		return String(slots[slot_id].get("shout_text", slot_id))
	return slot_id


func get_slot_sign_text(slot_id: String) -> String:
	if slot_id == SLOT_BLUFF_KEY:
		return String(bluff_key.get("sign_text", SLOT_BLUFF_KEY))
	if slots.has(slot_id):
		return String(slots[slot_id].get("sign_text", slot_id))
	return slot_id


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


func toggle_sign_width(slot_id: String) -> String:
	var current := get_sign_width(slot_id)
	var next := WIDTH_BROAD if current == WIDTH_TIGHT else WIDTH_TIGHT
	set_sign_width(slot_id, next)
	return next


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


func get_fog_units(slot_id: String) -> Array[String]:
	var result: Array[String] = []
	var raw: Array = []
	if slot_id == SLOT_BLUFF_KEY:
		raw = bluff_key.get("fog_unit_ids", [])
	elif slots.has(slot_id):
		raw = slots[slot_id].get("fog_unit_ids", [])
	for u in raw:
		result.append(String(u))
	return result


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


func cycle_slot(
	slot_id: String,
	companion_ids: Array[String],
	event_logger: EventLogger = null
) -> Dictionary:
	if not slots.has(slot_id):
		return {"ok": false, "slot_id": slot_id}

	var slot: Dictionary = slots[slot_id]
	var deck_slots: Dictionary = _deck_data.get("slots", {})
	var entries: Array = deck_slots.get(slot_id, [])
	var next_idx := int(slot["entry_index"]) + 1
	if not entries.is_empty():
		next_idx = next_idx % entries.size()
		var entry: Dictionary = entries[next_idx]
		slot["shout_text_id"] = String(entry.get("id", "%s_%s_%d" % [active_dialect_deck_id, slot_id, next_idx + 1]))
		slot["shout_text"] = String(entry.get("shout", slot_id))
		slot["sign_text"] = String(entry.get("sign", slot_id))
	else:
		slot["shout_text_id"] = "%s_%s_%d" % [active_dialect_deck_id, slot_id, next_idx + 1]

	slot["entry_index"] = next_idx
	slot["shout_exposures"] = 0
	slot["sign_exposures"] = 0
	slot["shout_ink"] = INK_BLACK
	slot["sign_ink"] = INK_BLACK
	slot["fog_unit_ids"] = [] as Array[String]
	slot["author_id"] = "PROTAGONIST"

	for uid in companion_ids:
		add_fog_for_unit(slot_id, uid)

	if event_logger != null:
		event_logger.record(
			EventLogger.EVT_CODEBOOK_ROTATED,
			"PROTAGONIST",
			{
				"action_type": "CYCLE",
				"slot_id": slot_id,
				"deck_id": active_dialect_deck_id,
				"shout_text_id": slot["shout_text_id"],
				"fog_unit_ids": get_fog_units(slot_id),
			}
		)

	return {
		"ok": true,
		"slot_id": slot_id,
		"shout_text_id": String(slot["shout_text_id"]),
		"fog_unit_ids": get_fog_units(slot_id),
		"shout_ink": String(slot["shout_ink"]),
	}


func assign_authorship(
	slot_id: String,
	author_unit_id: String,
	all_companion_ids: Array[String],
	custom_callout_text: String = "",
	event_logger: EventLogger = null
) -> Dictionary:
	if not slots.has(slot_id):
		return {"ok": false, "slot_id": slot_id}

	var slot: Dictionary = slots[slot_id]
	var next_idx := int(slot["entry_index"]) + 1
	var deck_slots: Dictionary = _deck_data.get("slots", {})
	var entries: Array = deck_slots.get(slot_id, [])
	if not entries.is_empty():
		next_idx = next_idx % entries.size()
		var entry: Dictionary = entries[next_idx]
		slot["shout_text_id"] = "%s_%s_AUTH_%s" % [active_dialect_deck_id, slot_id, author_unit_id]
		slot["shout_text"] = custom_callout_text if not custom_callout_text.is_empty() else String(entry.get("shout", slot_id))
		slot["sign_text"] = String(entry.get("sign", slot_id))
	else:
		slot["shout_text_id"] = "%s_%s_AUTH_%s" % [active_dialect_deck_id, slot_id, author_unit_id]
		if not custom_callout_text.is_empty():
			slot["shout_text"] = custom_callout_text

	slot["entry_index"] = next_idx
	slot["author_id"] = author_unit_id
	slot["shout_exposures"] = 0
	slot["sign_exposures"] = 0
	slot["shout_ink"] = INK_BLACK
	slot["sign_ink"] = INK_BLACK
	slot["fog_unit_ids"] = [] as Array[String]

	# Hand Over the Pencil: zero Code Fog for author; heavier fog for all other companions.
	for uid in all_companion_ids:
		if uid != author_unit_id:
			add_fog_for_unit(slot_id, uid)

	if event_logger != null:
		event_logger.record(
			EventLogger.EVT_CODEBOOK_ROTATED,
			author_unit_id,
			{
				"action_type": "AUTHORSHIP",
				"slot_id": slot_id,
				"author_id": author_unit_id,
				"author_doubt_delta": AUTHORSHIP_DOUBT_DELTA,
				"fog_unit_ids": get_fog_units(slot_id),
			}
		)

	return {
		"ok": true,
		"slot_id": slot_id,
		"author_id": author_unit_id,
		"author_doubt_delta": AUTHORSHIP_DOUBT_DELTA,
		"fog_unit_ids": get_fog_units(slot_id),
		"author_has_fog": is_foggy_for_unit(slot_id, author_unit_id),
	}


func tear_card(
	new_deck_data: Dictionary,
	all_companion_ids: Array[String],
	event_logger: EventLogger = null
) -> Dictionary:
	var preserved_passphrases := passphrase_strip.duplicate(true)
	var deck_to_use := new_deck_data if not new_deck_data.is_empty() else _deck_data
	setup_from_deck(deck_to_use, "PROTAGONIST", 0)
	passphrase_strip = preserved_passphrases

	# LOW_CODE_FOG deck bonus (e.g. Lock-Keeper Cant): inflicts Code Fog on 1 fewer ally.
	var fog_targets: Array[String] = all_companion_ids.duplicate()
	if String(deck_bonus.get("type", "")) == "LOW_CODE_FOG" and not fog_targets.is_empty():
		fog_targets.pop_back()

	for slot_id in TACTICAL_SLOTS:
		for uid in fog_targets:
			add_fog_for_unit(slot_id, uid)
	for uid in fog_targets:
		add_fog_for_unit(SLOT_BLUFF_KEY, uid)

	if event_logger != null:
		event_logger.record(
			EventLogger.EVT_CODEBOOK_ROTATED,
			"PROTAGONIST",
			{
				"action_type": "TEAR_CARD",
				"deck_id": active_dialect_deck_id,
				"fogged_unit_ids": fog_targets,
			}
		)

	return {
		"ok": true,
		"deck_id": active_dialect_deck_id,
		"fogged_unit_ids": fog_targets,
	}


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


func mint_passphrase(source_event_id: String, compromised: bool = false) -> Dictionary:
	var next_num := passphrase_strip.size() + 1
	var slip := {
		"id": "PASS_%d" % next_num,
		"source_event_id": source_event_id,
		"used": false,
		"compromised": compromised,
	}
	passphrase_strip.append(slip)
	return slip.duplicate(true)


func replenish_passphrase_from_coin_memory(
	room_event: Dictionary,
	event_logger: EventLogger = null
) -> Dictionary:
	var room_id := String(room_event.get("room_id", "UNKNOWN_ROOM"))
	var payload: Dictionary = room_event.get("payload", {})
	var compromised := bool(payload.get("mimic_was_trailing", false))
	var slip := mint_passphrase(room_id, compromised)
	if event_logger != null:
		event_logger.record(
			"PASSPHRASE_MINTED",
			"PROTAGONIST",
			{
				"passphrase_id": slip["id"],
				"source_event_id": room_id,
				"compromised": compromised,
			}
		)
	return slip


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

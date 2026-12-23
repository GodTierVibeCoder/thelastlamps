class_name GameData
extends RefCounted
## Pure headless loader and typed registry for /data/*.json tables.
## Decouples all lore, strings, dialect decks, enemies, companions, items, and shop stock
## from core simulation rules in /src/core/.

const DEFAULT_DATA_DIR := "res://data"

const FILE_COMPANIONS := "companions.json"
const FILE_DIALECT_DECKS := "dialect_decks.json"
const FILE_ENEMIES := "enemies.json"
const FILE_ITEMS := "items_sensory.json"
const FILE_SHOP_STOCK := "shop_stock.json"
const FILE_EXPLORATION_CUES := "exploration_cues.json"
const FILE_DISTRICTS := "districts.json"
const FILE_NPC_ENCOUNTERS := "npc_encounters.json"
const FILE_APOTHEOSIS := "apotheosis_ritual.json"

var data_dir: String = DEFAULT_DATA_DIR
var is_loaded: bool = false
var load_errors: Array[String] = []

var _schema_versions: Dictionary = {}
var _playable_leads: Dictionary = {}
var _side_companions: Dictionary = {}
var _dialect_decks: Dictionary = {}
var _base_enemies: Dictionary = {}
var _base_enemies_by_archetype: Dictionary = {}
var _rival_avatars: Dictionary = {}
var _items: Dictionary = {}
var _shop_config: Dictionary = {}
var _exploration_cues: Dictionary = {}
var _districts_config: Dictionary = {}
var _districts: Dictionary = {}
var _openings: Dictionary = {}
var _ritual_anchors: Dictionary = {}
var _npc_encounters: Dictionary = {}
var _apotheosis_config: Dictionary = {}


func load_all(dir_path: String = DEFAULT_DATA_DIR) -> bool:
	data_dir = dir_path
	_reset()

	var ok := true
	ok = _load_companions() and ok
	ok = _load_dialect_decks() and ok
	ok = _load_enemies() and ok
	ok = _load_items() and ok
	ok = _load_shop_stock() and ok
	ok = _load_exploration_cues() and ok
	ok = _load_districts() and ok
	ok = _load_npc_encounters() and ok
	ok = _load_apotheosis() and ok

	is_loaded = ok and load_errors.is_empty()
	return is_loaded


func reload() -> bool:
	return load_all(data_dir)


func _reset() -> void:
	is_loaded = false
	load_errors.clear()
	_schema_versions.clear()
	_playable_leads.clear()
	_side_companions.clear()
	_dialect_decks.clear()
	_base_enemies.clear()
	_base_enemies_by_archetype.clear()
	_rival_avatars.clear()
	_items.clear()
	_shop_config.clear()
	_exploration_cues.clear()
	_districts_config.clear()
	_districts.clear()
	_openings.clear()
	_ritual_anchors.clear()
	_npc_encounters.clear()
	_apotheosis_config.clear()


func _read_json_file(filename: String) -> Dictionary:
	var full_path := data_dir.path_join(filename)
	if not FileAccess.file_exists(full_path):
		load_errors.append("Missing data file: %s" % full_path)
		return {}

	var file := FileAccess.open(full_path, FileAccess.READ)
	if file == null:
		load_errors.append("Failed to open data file: %s (err=%d)" % [full_path, FileAccess.get_open_error()])
		return {}

	var raw_text := file.get_as_text()
	file.close()

	var json := JSON.new()
	var parse_err := json.parse(raw_text)
	if parse_err != OK:
		load_errors.append("JSON parse error in %s line %d: %s" % [full_path, json.get_error_line(), json.get_error_message()])
		return {}

	if typeof(json.data) != TYPE_DICTIONARY:
		load_errors.append("Root JSON value must be a Dictionary in %s" % full_path)
		return {}

	var parsed: Dictionary = json.data
	if parsed.has("schema_version"):
		_schema_versions[filename] = String(parsed["schema_version"])
	return parsed


func _load_companions() -> bool:
	var parsed := _read_json_file(FILE_COMPANIONS)
	if parsed.is_empty():
		return false

	if not parsed.has("playable_leads") or typeof(parsed["playable_leads"]) != TYPE_ARRAY:
		load_errors.append("%s missing playable_leads array" % FILE_COMPANIONS)
		return false
	if not parsed.has("side_companions") or typeof(parsed["side_companions"]) != TYPE_ARRAY:
		load_errors.append("%s missing side_companions array" % FILE_COMPANIONS)
		return false

	for entry in parsed["playable_leads"]:
		if typeof(entry) == TYPE_DICTIONARY and entry.has("unit_id"):
			var uid := String(entry["unit_id"])
			var copy: Dictionary = entry.duplicate(true)
			copy["companion_group"] = "PLAYABLE_LEAD"
			_playable_leads[uid] = copy

	for entry in parsed["side_companions"]:
		if typeof(entry) == TYPE_DICTIONARY and entry.has("unit_id"):
			var uid := String(entry["unit_id"])
			var copy: Dictionary = entry.duplicate(true)
			copy["companion_group"] = "SIDE_COMPANION"
			_side_companions[uid] = copy

	return not _playable_leads.is_empty()


func _load_dialect_decks() -> bool:
	var parsed := _read_json_file(FILE_DIALECT_DECKS)
	if parsed.is_empty():
		return false

	if not parsed.has("decks") or typeof(parsed["decks"]) != TYPE_ARRAY:
		load_errors.append("%s missing decks array" % FILE_DIALECT_DECKS)
		return false

	for entry in parsed["decks"]:
		if typeof(entry) == TYPE_DICTIONARY and entry.has("deck_id"):
			var did := String(entry["deck_id"])
			_dialect_decks[did] = entry.duplicate(true)

	return not _dialect_decks.is_empty()


func _load_enemies() -> bool:
	var parsed := _read_json_file(FILE_ENEMIES)
	if parsed.is_empty():
		return false

	if not parsed.has("base_archetypes") or typeof(parsed["base_archetypes"]) != TYPE_ARRAY:
		load_errors.append("%s missing base_archetypes array" % FILE_ENEMIES)
		return false

	for entry in parsed["base_archetypes"]:
		if typeof(entry) == TYPE_DICTIONARY and entry.has("enemy_id"):
			var eid := String(entry["enemy_id"])
			var copy: Dictionary = entry.duplicate(true)
			copy["enemy_group"] = "BASE_ARCHETYPE"
			_base_enemies[eid] = copy
			if copy.has("archetype"):
				_base_enemies_by_archetype[String(copy["archetype"])] = copy

	if parsed.has("rival_avatars") and typeof(parsed["rival_avatars"]) == TYPE_ARRAY:
		for entry in parsed["rival_avatars"]:
			if typeof(entry) == TYPE_DICTIONARY and entry.has("enemy_id"):
				var eid := String(entry["enemy_id"])
				var copy: Dictionary = entry.duplicate(true)
				copy["enemy_group"] = "RIVAL_AVATAR"
				_rival_avatars[eid] = copy

	return not _base_enemies.is_empty()


func _load_items() -> bool:
	var parsed := _read_json_file(FILE_ITEMS)
	if parsed.is_empty():
		return false

	if not parsed.has("items") or typeof(parsed["items"]) != TYPE_ARRAY:
		load_errors.append("%s missing items array" % FILE_ITEMS)
		return false

	for entry in parsed["items"]:
		if typeof(entry) == TYPE_DICTIONARY and entry.has("item_id"):
			var iid := String(entry["item_id"])
			_items[iid] = entry.duplicate(true)

	return not _items.is_empty()


func _load_shop_stock() -> bool:
	var parsed := _read_json_file(FILE_SHOP_STOCK)
	if parsed.is_empty():
		return false

	if not parsed.has("tiers") or typeof(parsed["tiers"]) != TYPE_ARRAY:
		load_errors.append("%s missing tiers array" % FILE_SHOP_STOCK)
		return false

	_shop_config = parsed.duplicate(true)
	return true


func _load_exploration_cues() -> bool:
	var full_path := data_dir.path_join(FILE_EXPLORATION_CUES)
	if not FileAccess.file_exists(full_path):
		return true
	var parsed := _read_json_file(FILE_EXPLORATION_CUES)
	if parsed.is_empty():
		return false
	_exploration_cues = parsed.duplicate(true)
	return true


func _load_districts() -> bool:
	var full_path := data_dir.path_join(FILE_DISTRICTS)
	if not FileAccess.file_exists(full_path):
		return true
	var parsed := _read_json_file(FILE_DISTRICTS)
	if parsed.is_empty():
		return false
	if not parsed.has("districts") or typeof(parsed["districts"]) != TYPE_ARRAY:
		load_errors.append("%s missing districts array" % FILE_DISTRICTS)
		return false
	_districts_config = parsed.duplicate(true)
	for entry in parsed["districts"]:
		if typeof(entry) == TYPE_DICTIONARY and entry.has("district_id"):
			_districts[String(entry["district_id"])] = entry.duplicate(true)
	var openings: Variant = parsed.get("openings", {})
	if typeof(openings) == TYPE_DICTIONARY:
		_openings = openings.duplicate(true)
	var anchors: Variant = parsed.get("ritual_anchors", {})
	if typeof(anchors) == TYPE_DICTIONARY:
		_ritual_anchors = anchors.duplicate(true)
	return not _districts.is_empty()


func _load_npc_encounters() -> bool:
	var full_path := data_dir.path_join(FILE_NPC_ENCOUNTERS)
	if not FileAccess.file_exists(full_path):
		return true
	var parsed := _read_json_file(FILE_NPC_ENCOUNTERS)
	if parsed.is_empty():
		return false
	if not parsed.has("encounters") or typeof(parsed["encounters"]) != TYPE_ARRAY:
		load_errors.append("%s missing encounters array" % FILE_NPC_ENCOUNTERS)
		return false
	for entry in parsed["encounters"]:
		if typeof(entry) == TYPE_DICTIONARY and entry.has("encounter_id"):
			_npc_encounters[String(entry["encounter_id"])] = entry.duplicate(true)
	return not _npc_encounters.is_empty()


func _load_apotheosis() -> bool:
	var full_path := data_dir.path_join(FILE_APOTHEOSIS)
	if not FileAccess.file_exists(full_path):
		return true
	var parsed := _read_json_file(FILE_APOTHEOSIS)
	if parsed.is_empty():
		return false
	_apotheosis_config = parsed.duplicate(true)
	return true


func get_schema_versions() -> Dictionary:
	return _schema_versions.duplicate(true)


func get_playable_lead(unit_id: String) -> Dictionary:
	if _playable_leads.has(unit_id):
		return _playable_leads[unit_id].duplicate(true)
	return {}


func get_side_companion(unit_id: String) -> Dictionary:
	if _side_companions.has(unit_id):
		return _side_companions[unit_id].duplicate(true)
	return {}


func get_companion(unit_id: String) -> Dictionary:
	if _playable_leads.has(unit_id):
		return _playable_leads[unit_id].duplicate(true)
	if _side_companions.has(unit_id):
		return _side_companions[unit_id].duplicate(true)
	return {}


func get_all_playable_lead_ids() -> Array[String]:
	var ids: Array[String] = []
	for key in _playable_leads.keys():
		ids.append(String(key))
	ids.sort()
	return ids


func get_all_side_companion_ids() -> Array[String]:
	var ids: Array[String] = []
	for key in _side_companions.keys():
		ids.append(String(key))
	ids.sort()
	return ids


func get_dialect_deck(deck_id: String) -> Dictionary:
	if _dialect_decks.has(deck_id):
		return _dialect_decks[deck_id].duplicate(true)
	return {}


func get_all_dialect_deck_ids() -> Array[String]:
	var ids: Array[String] = []
	for key in _dialect_decks.keys():
		ids.append(String(key))
	ids.sort()
	return ids


func get_enemy_archetype(enemy_id: String) -> Dictionary:
	if _base_enemies.has(enemy_id):
		return _base_enemies[enemy_id].duplicate(true)
	return {}


func get_enemy_by_archetype_type(archetype: String) -> Dictionary:
	if _base_enemies_by_archetype.has(archetype):
		return _base_enemies_by_archetype[archetype].duplicate(true)
	return {}


func get_rival_avatar(enemy_id: String) -> Dictionary:
	if _rival_avatars.has(enemy_id):
		return _rival_avatars[enemy_id].duplicate(true)
	return {}


func get_enemy(enemy_id: String) -> Dictionary:
	if _base_enemies.has(enemy_id):
		return _base_enemies[enemy_id].duplicate(true)
	if _rival_avatars.has(enemy_id):
		return _rival_avatars[enemy_id].duplicate(true)
	return {}


func get_all_base_enemy_ids() -> Array[String]:
	var ids: Array[String] = []
	for key in _base_enemies.keys():
		ids.append(String(key))
	ids.sort()
	return ids


func get_all_rival_avatar_ids() -> Array[String]:
	var ids: Array[String] = []
	for key in _rival_avatars.keys():
		ids.append(String(key))
	ids.sort()
	return ids


func get_item(item_id: String) -> Dictionary:
	if _items.has(item_id):
		return _items[item_id].duplicate(true)
	return {}


func get_all_item_ids() -> Array[String]:
	var ids: Array[String] = []
	for key in _items.keys():
		ids.append(String(key))
	ids.sort()
	return ids


func get_shop_config() -> Dictionary:
	return _shop_config.duplicate(true)


func get_shop_tier(tier_number: int) -> Dictionary:
	var tiers: Array = _shop_config.get("tiers", [])
	var idx := tier_number - 1
	if idx >= 0 and idx < tiers.size():
		return tiers[idx].duplicate(true)
	return {}


func get_district_wager(wager_id: String) -> Dictionary:
	var wagers: Array = _shop_config.get("district_wagers", [])
	for wager in wagers:
		if typeof(wager) == TYPE_DICTIONARY and String(wager.get("wager_id", "")) == wager_id:
			return wager.duplicate(true)
	return {}


func get_exploration_cues() -> Dictionary:
	return _exploration_cues.duplicate(true)


func get_audio_cue(cue_id: String) -> Dictionary:
	var table: Dictionary = _exploration_cues.get("audio_cues", {})
	if table.has(cue_id):
		return table[cue_id].duplicate(true)
	return {}


func get_visual_cue(cue_id: String) -> Dictionary:
	var table: Dictionary = _exploration_cues.get("visual_cues", {})
	if table.has(cue_id):
		return table[cue_id].duplicate(true)
	return {}


func get_forgery_anomaly_text(anomaly_code: String) -> String:
	var table: Dictionary = _exploration_cues.get("forgery_anomalies", {})
	return String(table.get(anomaly_code, anomaly_code))


func get_district(district_id: String) -> Dictionary:
	if _districts.has(district_id):
		return _districts[district_id].duplicate(true)
	return {}


func get_all_district_ids() -> Array[String]:
	var ids: Array[String] = []
	for key in _districts.keys():
		ids.append(String(key))
	ids.sort()
	return ids


func get_opening(lead_id: String) -> Dictionary:
	if _openings.has(lead_id):
		return _openings[lead_id].duplicate(true)
	return {}


func get_ritual_anchor(anchor_id: String) -> Dictionary:
	if _ritual_anchors.has(anchor_id):
		return _ritual_anchors[anchor_id].duplicate(true)
	return {}


func get_npc_encounter(encounter_id: String) -> Dictionary:
	if _npc_encounters.has(encounter_id):
		return _npc_encounters[encounter_id].duplicate(true)
	return {}


func get_all_npc_encounter_ids() -> Array[String]:
	var ids: Array[String] = []
	for key in _npc_encounters.keys():
		ids.append(String(key))
	ids.sort()
	return ids


func get_apotheosis_config() -> Dictionary:
	return _apotheosis_config.duplicate(true)


func validate_cross_references() -> Array[String]:
	var issues: Array[String] = []

	for lead_id in _playable_leads.keys():
		var lead: Dictionary = _playable_leads[lead_id]
		var deck_id := String(lead.get("starting_dialect_deck_id", ""))
		if not deck_id.is_empty() and not _dialect_decks.has(deck_id):
			issues.append("Lead %s references missing dialect deck %s" % [lead_id, deck_id])

		var partner_id := String(lead.get("tutorial_partner_id", ""))
		if not partner_id.is_empty() and not _playable_leads.has(partner_id):
			issues.append("Lead %s references missing tutorial partner %s" % [lead_id, partner_id])

		for item_id in lead.get("starting_items", []):
			if not _items.has(String(item_id)):
				issues.append("Lead %s references missing starting item %s" % [lead_id, String(item_id)])

	for tier in _shop_config.get("tiers", []):
		for entry in tier.get("stock", []):
			if entry.has("item_id") and not _items.has(String(entry["item_id"])):
				issues.append("Shop tier %s references missing item %s" % [String(tier.get("tier_id", "")), String(entry["item_id"])])
			if entry.has("deck_unlock_id") and not _dialect_decks.has(String(entry["deck_unlock_id"])):
				issues.append("Shop tier %s references missing deck %s" % [String(tier.get("tier_id", "")), String(entry["deck_unlock_id"])])

	for wager in _shop_config.get("district_wagers", []):
		var reward: Dictionary = wager.get("reward", {})
		if reward.has("item_id") and not _items.has(String(reward["item_id"])):
			issues.append("Wager %s references missing reward item %s" % [String(wager.get("wager_id", "")), String(reward["item_id"])])

	var fallout: Dictionary = _shop_config.get("fallen_lead_fallout_stock", {})
	for lead_id in fallout.keys():
		if not _playable_leads.has(String(lead_id)):
			issues.append("Shop fallout stock references unknown lead %s" % String(lead_id))
		var item_id := String(fallout[lead_id].get("item_id", ""))
		if not item_id.is_empty() and not _items.has(item_id):
			issues.append("Shop fallout stock for %s references missing item %s" % [String(lead_id), item_id])

	for dist_id in _districts.keys():
		var dist: Dictionary = _districts[dist_id]
		var avatar_id := String(dist.get("dominant_avatar_id", ""))
		if not avatar_id.is_empty() and not _rival_avatars.has(avatar_id):
			issues.append("District %s references unknown avatar %s" % [dist_id, avatar_id])
		var anchor_id := String(dist.get("ritual_anchor_id", ""))
		if not anchor_id.is_empty() and not _ritual_anchors.has(anchor_id):
			issues.append("District %s references unknown anchor %s" % [dist_id, anchor_id])

	for lead_id in _openings.keys():
		if not _playable_leads.has(String(lead_id)):
			issues.append("Opening references unknown lead %s" % String(lead_id))
		var partner_id := String(_openings[lead_id].get("tutorial_partner_id", ""))
		if not partner_id.is_empty() and not _playable_leads.has(partner_id):
			issues.append("Opening for %s references unknown partner %s" % [String(lead_id), partner_id])

	for enc_id in _npc_encounters.keys():
		var enc: Dictionary = _npc_encounters[enc_id]
		var rec_id := String(enc.get("recruit_unit_id", ""))
		if not rec_id.is_empty() and not _side_companions.has(rec_id) and not _playable_leads.has(rec_id):
			issues.append("NPC encounter %s references unknown recruit %s" % [enc_id, rec_id])
		for choice in enc.get("choices", []):
			if typeof(choice) != TYPE_DICTIONARY:
				continue
			_validate_npc_effect_refs(enc_id, choice.get("effects", {}), issues)
			var outcomes: Dictionary = choice.get("outcomes", {})
			for out_k in outcomes.keys():
				_validate_npc_effect_refs(enc_id, outcomes[out_k].get("effects", {}), issues)

	return issues


func _validate_npc_effect_refs(enc_id: String, effects: Dictionary, issues: Array[String]) -> void:
	if effects.is_empty():
		return
	var reveal_avatar := String(effects.get("reveal_mortal_name_avatar", ""))
	if not reveal_avatar.is_empty() and not _rival_avatars.has(reveal_avatar):
		issues.append("NPC encounter %s references unknown avatar %s" % [enc_id, reveal_avatar])
	var recruit_id := String(effects.get("recruit_companion_id", ""))
	if not recruit_id.is_empty() and not _side_companions.has(recruit_id) and not _playable_leads.has(recruit_id):
		issues.append("NPC encounter %s effect references unknown companion %s" % [enc_id, recruit_id])
	var grant_items: Dictionary = effects.get("grant_items", {})
	for item_id in grant_items.keys():
		if not _items.has(String(item_id)):
			issues.append("NPC encounter %s grants unknown item %s" % [enc_id, String(item_id)])


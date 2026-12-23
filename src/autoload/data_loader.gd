extends Node
## Godot Autoload wrapper around pure headless GameData.
## Automatically loads /data/*.json when entering the SceneTree.

var store: GameData = GameData.new()


func _ready() -> void:
	ensure_loaded()


func ensure_loaded() -> bool:
	if not store.is_loaded:
		return store.load_all()
	return true


func reload(dir_path: String = GameData.DEFAULT_DATA_DIR) -> bool:
	return store.load_all(dir_path)


func is_loaded() -> bool:
	return store.is_loaded


func get_load_errors() -> Array[String]:
	return store.load_errors.duplicate()


func get_playable_lead(unit_id: String) -> Dictionary:
	ensure_loaded()
	return store.get_playable_lead(unit_id)


func get_side_companion(unit_id: String) -> Dictionary:
	ensure_loaded()
	return store.get_side_companion(unit_id)


func get_companion(unit_id: String) -> Dictionary:
	ensure_loaded()
	return store.get_companion(unit_id)


func get_dialect_deck(deck_id: String) -> Dictionary:
	ensure_loaded()
	return store.get_dialect_deck(deck_id)


func get_enemy_archetype(enemy_id: String) -> Dictionary:
	ensure_loaded()
	return store.get_enemy_archetype(enemy_id)


func get_enemy_by_archetype_type(archetype: String) -> Dictionary:
	ensure_loaded()
	return store.get_enemy_by_archetype_type(archetype)


func get_rival_avatar(enemy_id: String) -> Dictionary:
	ensure_loaded()
	return store.get_rival_avatar(enemy_id)


func get_enemy(enemy_id: String) -> Dictionary:
	ensure_loaded()
	return store.get_enemy(enemy_id)


func get_item(item_id: String) -> Dictionary:
	ensure_loaded()
	return store.get_item(item_id)


func get_shop_config() -> Dictionary:
	ensure_loaded()
	return store.get_shop_config()


func get_shop_tier(tier_number: int) -> Dictionary:
	ensure_loaded()
	return store.get_shop_tier(tier_number)


func get_district_wager(wager_id: String) -> Dictionary:
	ensure_loaded()
	return store.get_district_wager(wager_id)


func get_exploration_cues() -> Dictionary:
	ensure_loaded()
	return store.get_exploration_cues()


func get_audio_cue(cue_id: String) -> Dictionary:
	ensure_loaded()
	return store.get_audio_cue(cue_id)


func get_visual_cue(cue_id: String) -> Dictionary:
	ensure_loaded()
	return store.get_visual_cue(cue_id)


func get_forgery_anomaly_text(anomaly_code: String) -> String:
	ensure_loaded()
	return store.get_forgery_anomaly_text(anomaly_code)


func get_district(district_id: String) -> Dictionary:
	ensure_loaded()
	return store.get_district(district_id)


func get_all_district_ids() -> Array[String]:
	ensure_loaded()
	return store.get_all_district_ids()


func get_opening(lead_id: String) -> Dictionary:
	ensure_loaded()
	return store.get_opening(lead_id)


func get_ritual_anchor(anchor_id: String) -> Dictionary:
	ensure_loaded()
	return store.get_ritual_anchor(anchor_id)


func get_npc_encounter(encounter_id: String) -> Dictionary:
	ensure_loaded()
	return store.get_npc_encounter(encounter_id)


func get_all_npc_encounter_ids() -> Array[String]:
	ensure_loaded()
	return store.get_all_npc_encounter_ids()


func get_apotheosis_config() -> Dictionary:
	ensure_loaded()
	return store.get_apotheosis_config()


func validate_cross_references() -> Array[String]:
	ensure_loaded()
	return store.validate_cross_references()

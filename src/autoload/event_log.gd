extends Node
## Godot Autoload wrapper around pure headless EventLogger.

var logger: EventLogger = EventLogger.new()


func set_context(district_id: String, room_id: String, turn: int = 0) -> void:
	logger.set_context(district_id, room_id, turn)


func record(
	event_type: String,
	actor_id: String = "",
	payload: Dictionary = {},
	options: Dictionary = {}
) -> Dictionary:
	return logger.record(event_type, actor_id, payload, options)


func clear() -> void:
	logger.clear()


func get_events() -> Array[Dictionary]:
	return logger.get_events()


func get_friction_logs() -> Array[Dictionary]:
	return logger.get_friction_logs()


func get_coin_memory_candidates(limit: int = 2) -> Array[Dictionary]:
	return logger.get_coin_memory_candidates(limit)


func verify_wager_condition(condition: String, district_id: String) -> bool:
	return logger.verify_wager_condition(condition, district_id)


func get_deterministic_digest() -> String:
	return logger.get_deterministic_digest()

class_name GazeGraph
extends RefCounted
## Pure headless Gaze Lock graph.
## Enforces 1 active Gaze lock per standard party unit (or base_gaze_locks for rule-breakers),
## tracks Sight-Sensitive enemy pin counts, handles Gaze breaks during Hand Signals / Glance Arrows,
## and checks sightline screening in front of PROTAGONIST.

var _locks: Dictionary = {} # watcher_id: String -> Array[String]
var _mirror_bounced: Dictionary = {} # watcher_id: String -> bool


func clear() -> void:
	_locks.clear()
	_mirror_bounced.clear()


func set_gaze(
	watcher: CombatUnit,
	target_id: String,
	slot_index: int = 0,
	is_mirror_bounce: bool = false,
	enforce_tunnel_vision: bool = false
) -> Dictionary:
	if watcher == null or not watcher.is_alive:
		return {"ok": false, "reason": "WATCHER_INACTIVE"}
	if watcher.is_blind or watcher.base_gaze_locks <= 0:
		return {"ok": false, "reason": "UNIT_CANNOT_GAZE"}
	if slot_index < 0 or slot_index >= watcher.base_gaze_locks:
		return {"ok": false, "reason": "GAZE_SLOT_OUT_OF_RANGE"}

	var current: Array[String] = _get_mutable_lock_list(watcher.unit_id)
	var old_target := current[slot_index] if slot_index < current.size() else ""

	if enforce_tunnel_vision and watcher.has_nerve_state("TUNNEL_VISION") and not old_target.is_empty() and old_target != target_id:
		return {
			"ok": false,
			"reason": "LOCKED_BY_TUNNEL_VISION",
			"watcher_id": watcher.unit_id,
			"locked_target": old_target,
		}

	while current.size() <= slot_index:
		current.append("")
	current[slot_index] = target_id
	_locks[watcher.unit_id] = current
	_mirror_bounced[watcher.unit_id] = is_mirror_bounce

	return {
		"ok": true,
		"watcher_id": watcher.unit_id,
		"slot_index": slot_index,
		"old_target": old_target,
		"new_target": target_id,
		"mirror_bounced": is_mirror_bounce,
	}


func set_multi_gaze(watcher: CombatUnit, targets: Array[String]) -> Dictionary:
	if watcher == null or not watcher.is_alive:
		return {"ok": false, "reason": "WATCHER_INACTIVE"}
	if watcher.is_blind or watcher.base_gaze_locks <= 0:
		return {"ok": false, "reason": "UNIT_CANNOT_GAZE"}

	var clamped: Array[String] = []
	for i in range(mini(targets.size(), watcher.base_gaze_locks)):
		if not targets[i].is_empty():
			clamped.append(targets[i])
	var previous := get_targets_of(watcher.unit_id)
	_locks[watcher.unit_id] = clamped
	return {
		"ok": true,
		"watcher_id": watcher.unit_id,
		"old_targets": previous,
		"new_targets": clamped.duplicate(),
	}


func drop_gaze(watcher_id: String, target_id: String = "") -> Array[String]:
	if not _locks.has(watcher_id):
		return []
	var current: Array[String] = _get_mutable_lock_list(watcher_id)
	var dropped: Array[String] = []
	if target_id.is_empty():
		for t in current:
			if not t.is_empty():
				dropped.append(t)
		_locks[watcher_id] = [] as Array[String]
	else:
		var kept: Array[String] = []
		for t in current:
			if t == target_id:
				dropped.append(t)
			elif not t.is_empty():
				kept.append(t)
		_locks[watcher_id] = kept
	return dropped


func redirect_gaze_to_protagonist(watcher: CombatUnit, protagonist_id: String) -> Dictionary:
	if watcher == null or not watcher.is_alive or watcher.is_blind or watcher.base_gaze_locks <= 0:
		return {"broke_gaze": false, "old_target": "", "new_target": ""}
	if is_watching(watcher.unit_id, protagonist_id):
		return {
			"broke_gaze": false,
			"old_target": protagonist_id,
			"new_target": protagonist_id,
		}
	var old_target := get_primary_target(watcher.unit_id)
	var res := set_gaze(watcher, protagonist_id, 0, false, false)
	return {
		"broke_gaze": bool(res.get("ok", false)) and old_target != protagonist_id,
		"old_target": old_target,
		"new_target": protagonist_id if bool(res.get("ok", false)) else old_target,
	}


func get_targets_of(watcher_id: String) -> Array[String]:
	var result: Array[String] = []
	if not _locks.has(watcher_id):
		return result
	for t in _locks[watcher_id]:
		var s := String(t)
		if not s.is_empty():
			result.append(s)
	return result


func get_primary_target(watcher_id: String) -> String:
	var targets := get_targets_of(watcher_id)
	return targets[0] if not targets.is_empty() else ""


func is_watching(watcher_id: String, target_id: String) -> bool:
	return get_targets_of(watcher_id).has(target_id)


func is_mirror_bounced(watcher_id: String) -> bool:
	return bool(_mirror_bounced.get(watcher_id, false))


func get_watchers_of(target_id: String, units: Dictionary) -> Array[String]:
	var watchers: Array[String] = []
	for watcher_id in _locks.keys():
		var wid := String(watcher_id)
		if units.has(wid):
			var u: CombatUnit = units[wid]
			if not u.is_alive or u.is_blind or u.base_gaze_locks <= 0:
				continue
		if is_watching(wid, target_id):
			watchers.append(wid)
	watchers.sort()
	return watchers


func get_gaze_count(target_id: String, units: Dictionary) -> int:
	return get_watchers_of(target_id, units).size()


func get_unwatched_sight_enemies(units: Dictionary, enemy_order: Array[String]) -> Array[CombatUnit]:
	var unwatched: Array[CombatUnit] = []
	for eid in enemy_order:
		if not units.has(eid):
			continue
		var enemy: CombatUnit = units[eid]
		if not enemy.is_alive:
			continue
		if enemy.ignores_gaze_locks:
			continue
		if enemy.archetype != CombatUnit.ARCHETYPE_SIGHT_SENSITIVE:
			continue
		if get_gaze_count(eid, units) == 0:
			unwatched.append(enemy)
	return unwatched


func is_protagonist_screened(units: Dictionary, party_order: Array[String]) -> bool:
	for uid in party_order:
		if not units.has(uid):
			continue
		var u: CombatUnit = units[uid]
		if u.is_alive and not u.is_protagonist and u.is_screening_protagonist:
			return true
	return false


func get_enemies_decoding_protagonist(
	units: Dictionary,
	party_order: Array[String],
	enemy_order: Array[String],
	protagonist_id: String
) -> Array[CombatUnit]:
	if is_protagonist_screened(units, party_order):
		return []
	var decoders: Array[CombatUnit] = []
	for eid in enemy_order:
		if not units.has(eid):
			continue
		var enemy: CombatUnit = units[eid]
		if not enemy.is_alive or enemy.is_blind:
			continue
		if not enemy.is_intelligent_observer:
			continue
		if enemy.has_unobstructed_los_to_protagonist or is_watching(eid, protagonist_id):
			decoders.append(enemy)
	return decoders


func to_schema_dict() -> Dictionary:
	var out: Dictionary = {}
	for watcher_id in _locks.keys():
		var targets := get_targets_of(String(watcher_id))
		if targets.size() == 1:
			out[String(watcher_id)] = targets[0]
		elif targets.size() > 1:
			out[String(watcher_id)] = targets
		else:
			out[String(watcher_id)] = ""
	return out


func _get_mutable_lock_list(watcher_id: String) -> Array[String]:
	var list: Array[String] = []
	if _locks.has(watcher_id):
		for t in _locks[watcher_id]:
			list.append(String(t))
	return list

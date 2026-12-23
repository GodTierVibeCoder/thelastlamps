class_name CompanionSilentAI
extends RefCounted
## Pure headless Autonomous Silent AI for uncommanded companions and TOTAL_SILENCE turns.
## Reads priority/secondary profiles loaded from /data/companions.json.


static func decide_and_execute(
	unit: CombatUnit,
	combat_state: CombatState,
	event_logger: EventLogger = null
) -> Dictionary:
	if unit == null or not unit.is_alive or unit.is_protagonist:
		return {"executed": false}

	var priority := String(unit.silent_ai_profile.get("priority", "HOLD_LANE"))
	var codename := String(unit.silent_ai_profile.get("codename", "DEFAULT_SILENT"))
	var living_enemies := combat_state.get_living_enemies()

	var action := "GUARD_LANE"
	var target_id := unit.unit_id
	var damage_dealt := 0
	var metadata: Dictionary = {}

	match priority:
		"HOLD_GAZE_ON_SLIP":
			var unwatched_slips := combat_state.gaze_graph.get_unwatched_sight_enemies(
				combat_state.units,
				combat_state.enemy_order
			)
			if not unwatched_slips.is_empty() and not unit.is_blind and unit.base_gaze_locks > 0:
				var slip := unwatched_slips[0]
				combat_state.gaze_graph.set_gaze(unit, slip.unit_id, 0, false, false)
				action = "PIN_UNWATCHED_SLIP"
				target_id = slip.unit_id
			else:
				var current_target_id := combat_state.gaze_graph.get_primary_target(unit.unit_id)
				var current_target := combat_state.get_unit(current_target_id)
				if current_target != null and current_target.team == CombatUnit.TEAM_ENEMY and current_target.is_alive:
					var dmg_res := current_target.take_damage(6)
					action = "SUPPRESS_WATCHED_TARGET"
					target_id = current_target.unit_id
					damage_dealt = int(dmg_res["applied"])
				else:
					unit.guarding = true
					action = "OVERWATCH_HOLD"

		"PIN_MULTIPLE_SLIPS":
			var slips: Array[String] = []
			for e in living_enemies:
				if e.archetype == CombatUnit.ARCHETYPE_SIGHT_SENSITIVE:
					slips.append(e.unit_id)
			if not slips.is_empty() and unit.base_gaze_locks > 0:
				combat_state.gaze_graph.set_multi_gaze(unit, slips)
				action = "PIN_MULTIPLE_SLIPS"
				target_id = slips[0]
				metadata["pinned_targets"] = combat_state.gaze_graph.get_targets_of(unit.unit_id)
			else:
				unit.guarding = true
				action = "GUARD_PROTAGONIST"

		"INTERRUPT_AUDIO_WINDUP":
			var listener := _find_enemy_by_archetype(living_enemies, CombatUnit.ARCHETYPE_SOUND_SENSITIVE)
			if listener != null:
				var dmg_res := listener.take_damage(7)
				action = "DISRUPT_LISTENER"
				target_id = listener.unit_id
				damage_dealt = int(dmg_res["applied"])
			else:
				unit.guarding = true
				action = "HOLD_COUNTER_BEAT"

		"SCREEN_PROTAGONIST_LOS":
			unit.is_screening_protagonist = true
			unit.guarding = true
			action = "SCREEN_PROTAGONIST_LOS"
			target_id = combat_state.protagonist_id
			metadata["screening_active"] = true

		"INTERCEPT_PROTAGONIST_THREAT", "INTERCEPT_FLANK":
			unit.guarding = true
			var flank_enemy := _find_flank_enemy(living_enemies)
			if flank_enemy != null:
				var dmg_res := flank_enemy.take_damage(6)
				action = "INTERCEPT_FLANK_STRIKE"
				target_id = flank_enemy.unit_id
				damage_dealt = int(dmg_res["applied"])
			else:
				action = "GUARD_PROTAGONIST_LANE"
				target_id = combat_state.protagonist_id

		"FLANK_DISTRACTED_ENEMY", "FOCUS_WOUNDED":
			var weakest := _find_lowest_hp_solid_enemy(living_enemies)
			if weakest != null:
				var dmg_res := weakest.take_damage(7)
				action = "STRIKE_VULNERABLE_ENEMY"
				target_id = weakest.unit_id
				damage_dealt = int(dmg_res["applied"])
			else:
				unit.guarding = true
				action = "SELF_PRESERVE"

		"SELF_PRESERVE":
			unit.guarding = true
			action = "SELF_PRESERVE"
			target_id = unit.unit_id

		_:
			# HOLD_LANE default: maintain current Gaze lock and guard lane.
			unit.guarding = true
			action = "HOLD_LANE"
			target_id = combat_state.gaze_graph.get_primary_target(unit.unit_id)
			if target_id.is_empty():
				target_id = unit.unit_id

	if event_logger != null:
		event_logger.record(
			EventLogger.EVT_SILENT_AI_ACTION,
			unit.unit_id,
			{
				"unit_id": unit.unit_id,
				"codename": codename,
				"priority": priority,
				"action": action,
				"target_id": target_id,
				"damage": damage_dealt,
				"metadata": metadata,
			}
		)

	return {
		"executed": true,
		"actor_id": unit.unit_id,
		"codename": codename,
		"priority": priority,
		"action": action,
		"target_id": target_id,
		"damage": damage_dealt,
		"metadata": metadata,
	}


static func _find_enemy_by_archetype(enemies: Array[CombatUnit], archetype: String) -> CombatUnit:
	for e in enemies:
		if e.archetype == archetype:
			return e
	return null


static func _find_flank_enemy(enemies: Array[CombatUnit]) -> CombatUnit:
	for e in enemies:
		if e.lane == CombatUnit.LANE_FLANK or e.lane == CombatUnit.LANE_REAR:
			return e
	return enemies[0] if not enemies.is_empty() else null


static func _find_lowest_hp_solid_enemy(enemies: Array[CombatUnit]) -> CombatUnit:
	var best: CombatUnit = null
	for e in enemies:
		if e.archetype == CombatUnit.ARCHETYPE_SIGHT_SENSITIVE and not e.is_solid:
			continue
		if best == null or e.hp < best.hp:
			best = e
	return best

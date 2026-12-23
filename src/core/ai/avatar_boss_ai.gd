class_name AvatarBossAI
extends RefCounted
## Pure headless multi-phase Rival Avatar Boss state machine (Phase 6).
## Driven strictly by /data/enemies.json rival_avatars profiles with zero hardcoded lore prose.
## Supports all 4 canonical Tampion Avatars:
##   - THE_PARHELION: Sweeping Witness Beam (forces BROAD signs), direct-Gaze blind/Tunnel Vision penalty
##     (countered by mirror_bounce), Altar Pillar overwrite tracking, and Naming Disruption (drop beam).
##   - THE_CAST_TONGUE: Blind/ignores Gaze, Toll Cycle every N turns drowning Shouts, Stolen Liturgy
##     replaying floor burned shouts, and Naming Disruption (cancel Toll + reset burned slot).
##   - THE_RED_INDENTURE: Voice Audit seeding samples from leaked names/intel, Passphrase Subpoena
##     (d20 OpSec check or tear Passphrase slip, counterable by Counterfeit Probate Wax), and
##     Naming Disruption (shatter voice boxes & clear samples).
##   - THE_OVERGRAFT: Pitch Blackout arena, round-by-round Grafted Sense Swap alternating between
##     EYES_UNBUTTONED (Stalker rules) and EARS_UNCOVERED (Listener rules), and Naming Disruption
##     (lock current graft for 2 turns).

const AVATAR_PARHELION := "THE_PARHELION"
const AVATAR_CAST_TONGUE := "THE_CAST_TONGUE"
const AVATAR_RED_INDENTURE := "THE_RED_INDENTURE"
const AVATAR_OVERGRAFT := "THE_OVERGRAFT"

const GRAFT_EYES_UNBUTTONED := "EYES_UNBUTTONED"
const GRAFT_EARS_UNCOVERED := "EARS_UNCOVERED"

var enemy_id: String = ""
var template_id: String = ""
var base_damage: int = 8

# Shared disruption state
var disruption_turns_remaining: int = 0
var disruption_dc: int = 14
var disruption_type: String = ""
var exposed_bonus_damage: int = 0

# Parhelion state
var witness_beam_active: bool = false
var direct_gaze_nerve_spike: int = 30
var overwritten_pillars: Array[String] = []

# Cast-Tongue state
var toll_cycle_interval: int = 3
var toll_nerve_spike: int = 15
var next_toll_cancelled: bool = false

# Red Indenture state
var subpoena_dc: int = 13
var subpoena_interval: int = 2
var voice_boxes_shattered: bool = false

# Overgraft state
var active_graft_mode: String = GRAFT_EYES_UNBUTTONED
var graft_locked_turns: int = 0

# Embedded sensory sub-behaviors (for Cast-Tongue / Red Indenture / Overgraft)
var embedded_slip: SlipAI
var embedded_listener: BellEarAI
var embedded_mimic: StubWalkerAI


func _init(unit: CombatUnit) -> void:
	if unit == null:
		return
	enemy_id = unit.unit_id
	template_id = unit.template_id
	var prof: Dictionary = unit.profile_data
	base_damage = int(prof.get("base_damage", 8))

	var disrupt: Dictionary = prof.get("mortal_name_disruption", {})
	disruption_dc = int(disrupt.get("d20_dc", 14))
	disruption_type = String(disrupt.get("disruption_type", ""))
	exposed_bonus_damage = int(disrupt.get("exposed_bonus_damage", 6))

	var mech: Dictionary = prof.get("mechanics", {})
	match template_id:
		AVATAR_PARHELION:
			witness_beam_active = true
			direct_gaze_nerve_spike = int(mech.get("direct_gaze_nerve_spike", 30))
		AVATAR_CAST_TONGUE:
			toll_cycle_interval = int(mech.get("toll_cycle_interval_turns", 3))
			toll_nerve_spike = int(mech.get("toll_nerve_spike", 15))
			embedded_listener = BellEarAI.new(unit)
		AVATAR_RED_INDENTURE:
			subpoena_dc = int(mech.get("subpoena_dc", 13))
			subpoena_interval = int(mech.get("subpoena_interval_turns", 2))
			embedded_mimic = StubWalkerAI.new(unit)
		AVATAR_OVERGRAFT:
			active_graft_mode = String(mech.get("starting_graft_mode", GRAFT_EYES_UNBUTTONED))
			embedded_slip = SlipAI.new(unit)
			embedded_listener = BellEarAI.new(unit)


func on_combat_start(unit: CombatUnit, state: CombatState, event_logger: EventLogger) -> Dictionary:
	var report: Dictionary = {"avatar_id": template_id, "effects": []}
	if unit == null or state == null:
		return report

	match template_id:
		AVATAR_CAST_TONGUE:
			if embedded_listener != null:
				embedded_listener.sync_from_floor_knowledge(state.floor_knowledge)
			report["effects"].append("STOLEN_LITURGY_SYNCED")
		AVATAR_RED_INDENTURE:
			var leaked_names: Array = state.floor_knowledge.get("leaked_names", [])
			var bonus_samples := leaked_names.size()
			if bonus_samples > 0:
				state.add_mimic_voice_sample(state.protagonist_id, bonus_samples)
				report["voice_audit_bonus_samples"] = bonus_samples
				report["effects"].append("VOICE_AUDIT_SAMPLES_SEEDED")
			if embedded_mimic != null:
				embedded_mimic.sync_from_floor_knowledge(state.protagonist_id, state.floor_knowledge)
		AVATAR_OVERGRAFT:
			state.lantern_lit = false
			_sync_overgraft_unit_flags(unit)
			report["effects"].append("PITCH_BLACKOUT_ACTIVE")
		AVATAR_PARHELION:
			witness_beam_active = true
			report["effects"].append("WITNESS_BEAM_ACTIVE")

	if event_logger != null:
		event_logger.record(EventLogger.EVT_AVATAR_PHASE, enemy_id, report)
	return report


func get_phase_badge(turn: int) -> String:
	match template_id:
		AVATAR_PARHELION:
			return "FURNACE EXPOSED (%dT)" % disruption_turns_remaining if not witness_beam_active else "WITNESS BEAM"
		AVATAR_CAST_TONGUE:
			if is_toll_turn(turn):
				return "TOLL CANCELLED" if next_toll_cancelled else "TOLL CYCLE!"
			var rem := toll_cycle_interval - (turn % toll_cycle_interval)
			return "TOLL IN %dT" % rem
		AVATAR_RED_INDENTURE:
			return "VOICE-BOXES SHATTERED" if voice_boxes_shattered else "VOICE AUDIT"
		AVATAR_OVERGRAFT:
			var lock_txt := " [LOCKED]" if graft_locked_turns > 0 else ""
			return "%s%s" % [active_graft_mode, lock_txt]
	return "AVATAR"


func is_acting_as_stalker() -> bool:
	return template_id == AVATAR_OVERGRAFT and active_graft_mode == GRAFT_EYES_UNBUTTONED


func is_acting_as_listener() -> bool:
	if template_id == AVATAR_CAST_TONGUE:
		return true
	return template_id == AVATAR_OVERGRAFT and active_graft_mode == GRAFT_EARS_UNCOVERED


func is_acting_as_mimic() -> bool:
	return template_id == AVATAR_RED_INDENTURE and not voice_boxes_shattered


func is_witness_beam_forcing_broad(state: CombatState) -> bool:
	if template_id != AVATAR_PARHELION or not witness_beam_active:
		return false
	if state != null and state.shadow_pocket_turns > 0:
		return false
	# Kes Brimm's SMOKED_GLASS_BUCKLER projects a mobile shadow cone shielding TIGHT signs.
	if state != null:
		for u in state.get_living_party():
			if u.has_trait("SMOKED_GLASS_BUCKLER"):
				return false
	return true


func is_toll_turn(turn: int) -> bool:
	if template_id != AVATAR_CAST_TONGUE or toll_cycle_interval <= 0:
		return false
	return turn > 0 and (turn % toll_cycle_interval == 0)


func is_shouts_drowned_this_turn(turn: int) -> bool:
	return is_toll_turn(turn) and not next_toll_cancelled


func get_bonus_incoming_damage() -> int:
	if template_id == AVATAR_PARHELION and disruption_turns_remaining > 0:
		return exposed_bonus_damage
	return 0


func record_clean_pillar_slot(slot_id: String) -> bool:
	if template_id != AVATAR_PARHELION:
		return false
	if not CodebookLedger.TACTICAL_SLOTS.has(slot_id):
		return false
	if not overwritten_pillars.has(slot_id):
		overwritten_pillars.append(slot_id)
		return true
	return false


func evaluate_direct_gaze_penalties(unit: CombatUnit, state: CombatState, event_logger: EventLogger) -> Array[Dictionary]:
	var penalized: Array[Dictionary] = []
	if template_id != AVATAR_PARHELION or not witness_beam_active or unit == null or not unit.is_alive:
		return penalized
	if state.shadow_pocket_turns > 0:
		return penalized

	var watchers := state.gaze_graph.get_watchers_of(unit.unit_id, state.units)
	for wid in watchers:
		if state.gaze_graph.is_mirror_bounced(wid):
			continue
		var watcher := state.get_unit(wid)
		if watcher == null or not watcher.is_alive:
			continue
		if watcher.has_trait("SMOKED_GLASS_BUCKLER") or watcher.is_blind:
			continue
		var nerve_gain := direct_gaze_nerve_spike
		if watcher.has_trait("VOID_SEAM_STATIC"):
			nerve_gain *= 2
		state.psychology.on_acute_threat([wid] as Array[String], nerve_gain, true, event_logger)
		# Direct unfiltered stare blinds the watcher's lock unless they are immune to TUNNEL_VISION.
		var gaze_dropped := false
		if not watcher.has_trait("WALKING_BLIND_SPOT"):
			state.gaze_graph.drop_gaze(wid, unit.unit_id)
			gaze_dropped = true
		penalized.append({
			"watcher_id": wid,
			"nerve_gain": nerve_gain,
			"gaze_dropped": gaze_dropped,
			"reason": "PARHELION_DIRECT_GAZE",
		})
	return penalized


func apply_mortal_name_disruption(
	unit: CombatUnit,
	state: CombatState,
	d20_result: Dictionary,
	event_logger: EventLogger
) -> Dictionary:
	var succeeded := bool(d20_result.get("succeeded", false))
	var duration := int(unit.profile_data.get("mortal_name_disruption", {}).get("duration_turns", 2))
	var out := {
		"avatar_id": template_id,
		"disruption_type": disruption_type,
		"succeeded": succeeded,
		"outcome": String(d20_result.get("outcome", "")),
		"effects": [] as Array[String],
	}
	if not succeeded:
		return out

	disruption_turns_remaining = duration
	match disruption_type:
		"DROP_WITNESS_BEAM":
			witness_beam_active = false
			out["effects"].append("WITNESS_BEAM_DROPPED")
			out["effects"].append("FURNACE_EXPOSED")
		"CANCEL_TOLL_AND_RESET_BURN":
			next_toll_cancelled = true
			out["effects"].append("NEXT_TOLL_CANCELLED")
			# Reset 1 burned shout slot back to BLACK ink.
			var burned: Array = state.floor_knowledge.get("burned_shouts", [])
			if not burned.is_empty():
				var reset_slot := String(burned[0])
				burned.erase(reset_slot)
				state.floor_knowledge["burned_shouts"] = burned
				if state.codebook.slots.has(reset_slot):
					state.codebook.slots[reset_slot]["shout_ink"] = CodebookLedger.INK_BLACK
					state.codebook.slots[reset_slot]["shout_exposures"] = 0
				if embedded_listener != null:
					embedded_listener.slot_exposures.erase(reset_slot)
				out["reset_slot_id"] = reset_slot
				out["effects"].append("BURNED_SLOT_RESET")
		"SHATTER_VOICE_BOXES":
			voice_boxes_shattered = true
			state.floor_knowledge["mimic_voice_samples"] = {}
			if embedded_mimic != null:
				embedded_mimic.state = StubWalkerAI.STATE_HARVESTING
			out["effects"].append("VOICE_BOXES_SHATTERED")
			out["effects"].append("MIMIC_SAMPLES_CLEARED")
		"LOCK_SENSORY_GRAFT":
			graft_locked_turns = duration
			out["locked_graft_mode"] = active_graft_mode
			out["effects"].append("GRAFT_LOCKED")

	if event_logger != null:
		event_logger.record(EventLogger.EVT_NAMING_DISRUPTION, state.protagonist_id, out)
	return out


func resolve_toll_cycle_if_due(unit: CombatUnit, state: CombatState, event_logger: EventLogger) -> Dictionary:
	if template_id != AVATAR_CAST_TONGUE or unit == null or not unit.is_alive:
		return {}
	if not is_toll_turn(state.turn):
		return {}
	if next_toll_cancelled:
		next_toll_cancelled = false
		return {"toll_triggered": false, "cancelled_by_naming": true}

	var affected: Array[String] = []
	for u in state.get_living_party():
		if u.is_deaf or state.has_active_buff("TALLOW_EARPLUGS"):
			continue
		affected.append(u.unit_id)
	if not affected.is_empty():
		state.psychology.on_acute_threat(affected, toll_nerve_spike, false, event_logger)

	var res := {
		"toll_triggered": true,
		"shouts_drowned": true,
		"affected_units": affected,
		"nerve_spike": toll_nerve_spike,
	}
	if event_logger != null:
		event_logger.record(EventLogger.EVT_AVATAR_PHASE, enemy_id, res)
	return res


func resolve_passphrase_subpoena(
	unit: CombatUnit,
	state: CombatState,
	d20_resolver: D20Resolver,
	event_logger: EventLogger,
	forced_roll: int = -1,
	use_counterfeit_wax: bool = false
) -> Dictionary:
	if template_id != AVATAR_RED_INDENTURE or unit == null or not unit.is_alive:
		return {"triggered": false}
	if voice_boxes_shattered:
		return {"triggered": false, "blocked_by": "VOICE_BOXES_SHATTERED"}

	if use_counterfeit_wax:
		return {
			"triggered": true,
			"negated_by_wax": true,
			"slip_torn": false,
		}

	var req := {
		"check_id": "SUBPOENA_PASSPHRASE_T%d" % state.turn,
		"actor_id": state.protagonist_id,
		"trigger_category": D20Resolver.TRIGGER_OPSEC_SOCIAL,
		"target_dc": subpoena_dc,
		"modifiers": state.psychology.collect_risk_check_modifiers(state.protagonist_id, ["OPSEC_LIE", "FOCUS"]),
	}
	var roll_res := d20_resolver.resolve(req, forced_roll, event_logger)
	var slip_torn := false
	var torn_id := ""
	if not bool(roll_res.get("succeeded", false)):
		var burned: Dictionary = state.codebook.consume_passphrase(enemy_id)
		if not burned.is_empty():
			slip_torn = true
			torn_id = String(burned.get("id", ""))
			if event_logger != null:
				event_logger.record(EventLogger.EVT_PASSPHRASE_USED, enemy_id, {"id": torn_id, "reason": "SUBPOENA"})

	return {
		"triggered": true,
		"negated_by_wax": false,
		"d20_result": roll_res,
		"slip_torn": slip_torn,
		"torn_passphrase_id": torn_id,
	}


func select_avatar_action(
	unit: CombatUnit,
	state: CombatState,
	living_party: Array[CombatUnit]
) -> Dictionary:
	if unit == null or not unit.is_alive or living_party.is_empty():
		return {"actor_id": enemy_id, "action": "IDLE", "damage": 0}
	var target: CombatUnit = living_party[0]
	var action_name := "AVATAR_STRIKE"
	var dmg := base_damage
	match template_id:
		AVATAR_PARHELION:
			action_name = "WITNESS_SWEEP" if witness_beam_active else "SHUTTER_BASH"
			if not witness_beam_active:
				dmg = maxi(3, base_damage - 3)
		AVATAR_CAST_TONGUE:
			action_name = "RESONANT_TOLL_SLAM" if is_toll_turn(state.turn) else "CHAIN_SWEEP"
		AVATAR_RED_INDENTURE:
			action_name = "PROBATE_SPIKE"
		AVATAR_OVERGRAFT:
			action_name = "STILT_LUNGE" if active_graft_mode == GRAFT_EYES_UNBUTTONED else "EAR_RESONANCE_LASH"

	var dmg_res := target.take_damage(dmg)
	return {
		"actor_id": enemy_id,
		"avatar_id": template_id,
		"action": action_name,
		"target_id": target.unit_id,
		"damage": int(dmg_res["applied"]),
		"target_hp": int(dmg_res["hp"]),
	}


func on_round_end(unit: CombatUnit, state: CombatState, event_logger: EventLogger) -> Dictionary:
	var summary := {"avatar_id": template_id, "swapped_graft": false}
	if unit == null or not unit.is_alive:
		return summary

	if disruption_turns_remaining > 0:
		disruption_turns_remaining -= 1
		if disruption_turns_remaining == 0:
			if template_id == AVATAR_PARHELION:
				witness_beam_active = true
			elif template_id == AVATAR_RED_INDENTURE:
				voice_boxes_shattered = false

	if template_id == AVATAR_OVERGRAFT:
		if graft_locked_turns > 0:
			graft_locked_turns -= 1
		else:
			active_graft_mode = (
				GRAFT_EARS_UNCOVERED
				if active_graft_mode == GRAFT_EYES_UNBUTTONED
				else GRAFT_EYES_UNBUTTONED
			)
			summary["swapped_graft"] = true
			summary["new_graft_mode"] = active_graft_mode
			_sync_overgraft_unit_flags(unit)
			if event_logger != null:
				event_logger.record(EventLogger.EVT_AVATAR_PHASE, enemy_id, summary)

	return summary


func _sync_overgraft_unit_flags(unit: CombatUnit) -> void:
	if unit == null:
		return
	if active_graft_mode == GRAFT_EYES_UNBUTTONED:
		unit.ignores_gaze_locks = false
		unit.is_blind = false
	else:
		unit.ignores_gaze_locks = true
		unit.is_blind = true
		unit.is_solid = true

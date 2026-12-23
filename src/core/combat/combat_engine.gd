class_name CombatEngine
extends RefCounted
## Pure headless turn-based combat simulation engine (Phase 1 Vertical Slice Core).
## Executes the deterministic 5-stage round pipeline:
##   1. Pre-Turn Gaze Setup
##   2. Command Channel Selection (Shout, Hand Signal, Coded Callout, Tactical Bluff, Total Silence)
##   3. Enemy Interrupt Check (Bell-Ear pre-turn interrupts & baited decoys)
##   4. Action Resolution (Protagonist, Commanded Allies, Silent AI, Enemies, Delayed Fog Signs)
##   5. End-of-Round Unwatched Check (Sight-Sensitive Slips with 0 Gaze locks trigger disruptions)

const PHASE_IDLE := "IDLE"
const PHASE_PRE_TURN_GAZE := "PRE_TURN_GAZE"
const PHASE_COMMAND_CHANNEL := "COMMAND_CHANNEL"
const PHASE_ENEMY_INTERRUPT := "ENEMY_INTERRUPT"
const PHASE_ACTION_RESOLUTION := "ACTION_RESOLUTION"
const PHASE_END_OF_ROUND_UNWATCHED := "END_OF_ROUND_UNWATCHED"

var state: CombatState
var event_logger: EventLogger
var d20_resolver: D20Resolver
var current_phase: String = PHASE_IDLE

var slip_ais: Dictionary = {} # enemy_id -> SlipAI
var bell_ear_ais: Dictionary = {} # enemy_id -> BellEarAI
var stub_walker_ais: Dictionary = {} # enemy_id -> StubWalkerAI


func _init(
	combat_state: CombatState,
	logger: EventLogger = null,
	resolver: D20Resolver = null
) -> void:
	state = combat_state
	event_logger = logger if logger != null else EventLogger.new()
	d20_resolver = resolver if resolver != null else D20Resolver.new(1337)
	event_logger.set_context(state.district_id, state.room_id, state.turn)
	_initialize_enemy_ais()
	state.codebook.sync_from_floor_knowledge(state.floor_knowledge)


func _initialize_enemy_ais() -> void:
	slip_ais.clear()
	bell_ear_ais.clear()
	stub_walker_ais.clear()

	for eid in state.enemy_order:
		var enemy := state.get_unit(eid)
		if enemy == null:
			continue
		match enemy.archetype:
			CombatUnit.ARCHETYPE_SIGHT_SENSITIVE:
				slip_ais[eid] = SlipAI.new(enemy)
			CombatUnit.ARCHETYPE_SOUND_SENSITIVE:
				var ai := BellEarAI.new(enemy)
				ai.sync_from_floor_knowledge(state.floor_knowledge)
				bell_ear_ais[eid] = ai
			CombatUnit.ARCHETYPE_TRUST_PREDATOR:
				var mimic_ai := StubWalkerAI.new(enemy)
				mimic_ai.sync_from_floor_knowledge(state.protagonist_id, state.floor_knowledge)
				stub_walker_ais[eid] = mimic_ai


func get_slip_ai(enemy_id: String) -> SlipAI:
	return slip_ais.get(enemy_id, null)


func get_bell_ear_ai(enemy_id: String) -> BellEarAI:
	return bell_ear_ais.get(enemy_id, null)


func get_stub_walker_ai(enemy_id: String) -> StubWalkerAI:
	return stub_walker_ais.get(enemy_id, null)


func preview_command(command: Dictionary) -> Dictionary:
	var channel := String(command.get("channel", CommandChannel.TOTAL_SILENCE))
	var ally_id := String(command.get("target_ally_id", ""))
	var slot_id := String(command.get("slot_id", ""))
	var muffled := bool(command.get("muffled", false))
	var ally := state.get_unit(ally_id)
	var sign_width := String(command.get("sign_width", ""))
	if sign_width.is_empty() and not slot_id.is_empty():
		sign_width = state.codebook.get_sign_width(slot_id)

	var will_break_gaze := false
	var will_trigger_glance_arrow := false
	var will_trigger_delay_tick := false
	var will_trigger_listener_interrupt := false
	var will_bait_listener := false
	var will_miss_tunnel_vision := false
	var unwatched_risk_targets: Array[String] = []

	if ally != null and ally.is_alive:
		var foggy := (not slot_id.is_empty()) and state.codebook.is_foggy_for_unit(slot_id, ally_id)
		match channel:
			CommandChannel.SHOUT, CommandChannel.CODED_CALLOUT:
				if foggy:
					will_trigger_glance_arrow = true
					will_break_gaze = not state.gaze_graph.is_watching(ally_id, state.protagonist_id)
				if ally.has_doubt_state("MANDATORY_VERIFICATION") and not state.gaze_graph.is_watching(ally_id, state.protagonist_id):
					will_break_gaze = true
				if not muffled:
					var extra_buf := _compute_shout_buffer(channel, ally)
					for eid in bell_ear_ais.keys():
						var listener_unit := state.get_unit(String(eid))
						if listener_unit == null or not listener_unit.is_alive:
							continue
						var listener_ai: BellEarAI = bell_ear_ais[eid]
						if listener_ai.will_interrupt_on_shout(slot_id, extra_buf, state.floor_knowledge):
							will_trigger_listener_interrupt = true

			CommandChannel.HAND_SIGNAL:
				if ally.has_nerve_state("TUNNEL_VISION") and sign_width == CodebookLedger.WIDTH_TIGHT:
					will_miss_tunnel_vision = true
				elif foggy and slot_id != CodebookLedger.SLOT_BLUFF_KEY:
					will_trigger_delay_tick = true
					will_break_gaze = false
				else:
					will_break_gaze = not state.gaze_graph.is_watching(ally_id, state.protagonist_id)

			CommandChannel.TACTICAL_BLUFF:
				if state.has_invert_bluff(ally_id):
					will_bait_listener = true

		if will_break_gaze:
			var prev_target := state.gaze_graph.get_primary_target(ally_id)
			if not prev_target.is_empty():
				var watchers := state.gaze_graph.get_watchers_of(prev_target, state.units)
				if watchers.size() == 1 and watchers[0] == ally_id:
					var t_unit := state.get_unit(prev_target)
					if t_unit != null and t_unit.archetype == CombatUnit.ARCHETYPE_SIGHT_SENSITIVE:
						unwatched_risk_targets.append(prev_target)

	return {
		"channel": channel,
		"target_ally_id": ally_id,
		"slot_id": slot_id,
		"will_break_gaze": will_break_gaze,
		"will_trigger_glance_arrow": will_trigger_glance_arrow,
		"will_trigger_delay_tick": will_trigger_delay_tick,
		"will_trigger_listener_interrupt": will_trigger_listener_interrupt,
		"will_bait_listener": will_bait_listener,
		"will_miss_tunnel_vision": will_miss_tunnel_vision,
		"unwatched_risk_targets": unwatched_risk_targets,
	}


func resolve_turn(turn_input: Dictionary = {}) -> Dictionary:
	var completed_turn := state.turn
	event_logger.set_context(state.district_id, state.room_id, completed_turn)

	state.psychology.sync_from_unit_states(state.units)
	state.psychology.sync_all_to_units(state.units)

	for uid in state.party_order:
		var u := state.get_unit(uid)
		if u != null:
			u.guarding = false

	for eid in bell_ear_ais.keys():
		var b_ai: BellEarAI = bell_ear_ais[eid]
		b_ai.reset_turn_reactions()

	var execution_order: Array[Dictionary] = []
	var promise_violations: Array[Dictionary] = []

	var stealth_hazards: Array = turn_input.get("stealth_hazards", [])
	var detected_hazards := state.psychology.detect_stealth_hazards_via_jumpy_eyes(
		state.units,
		state.party_order,
		stealth_hazards
	)

	# STAGE 1: Pre-Turn Gaze Setup
	current_phase = PHASE_PRE_TURN_GAZE
	var gaze_assignments: Dictionary = turn_input.get("gaze_assignments", {})
	var gaze_results := _stage_pre_turn_gaze(gaze_assignments)

	var jumpy_snaps: Array[Dictionary] = []
	if bool(turn_input.get("off_flank_sound", false)):
		jumpy_snaps = state.psychology.resolve_jumpy_eyes_off_flank_snap(
			state.units,
			state.party_order,
			state.gaze_graph,
			event_logger
		)
		_sync_slip_gaze_states()

	# STAGE 2: Command Channel Selection
	current_phase = PHASE_COMMAND_CHANNEL
	var commands: Array = turn_input.get("commands", [])
	var command_stage := _stage_command_channels(commands, promise_violations)

	# STAGE 3: Enemy Interrupt Check (fires BEFORE commanded ally actions)
	current_phase = PHASE_ENEMY_INTERRUPT
	var interrupt_stage := _stage_enemy_interrupts(command_stage["queued_actions"], execution_order)

	# STAGE 4: Action Resolution
	current_phase = PHASE_ACTION_RESOLUTION
	var protag_action: Dictionary = turn_input.get("protagonist_action", {})
	var mimic_choices: Dictionary = turn_input.get("mimic_verification_choices", {})
	var action_stage := _stage_action_resolution(
		protag_action,
		command_stage["queued_actions"],
		command_stage["delayed_actions"],
		command_stage["commanded_allies"],
		mimic_choices,
		execution_order,
		promise_violations
	)

	# STAGE 5: End-of-Round Unwatched Check
	current_phase = PHASE_END_OF_ROUND_UNWATCHED
	var unwatched_results := _stage_end_of_round_unwatched(execution_order)

	state.psychology.sync_all_to_units(state.units)
	state.turn += 1
	current_phase = PHASE_IDLE

	return {
		"turn": completed_turn,
		"gaze_results": gaze_results,
		"detected_hazards": detected_hazards,
		"jumpy_snaps": jumpy_snaps,
		"promise_violations": promise_violations,
		"command_outcomes": command_stage["command_outcomes"],
		"interrupts": interrupt_stage["interrupts"],
		"baited_reactions": interrupt_stage["baited_reactions"],
		"actions": action_stage,
		"broken_noise": action_stage.get("broken_noise", {}),
		"unwatched_triggers": unwatched_results,
		"execution_order": execution_order,
		"state_snapshot": state.to_schema_dict(),
	}


func _stage_pre_turn_gaze(gaze_assignments: Dictionary) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	for watcher_id_variant in gaze_assignments.keys():
		var watcher_id := String(watcher_id_variant)
		var watcher := state.get_unit(watcher_id)
		if watcher == null:
			continue
		var assignment: Variant = gaze_assignments[watcher_id_variant]
		if typeof(assignment) == TYPE_ARRAY:
			var targets: Array[String] = []
			for t in assignment:
				targets.append(String(t))
			var res := state.gaze_graph.set_multi_gaze(watcher, targets)
			results.append(res)
			if bool(res.get("ok", false)):
				event_logger.record(EventLogger.EVT_GAZE_CHANGED, watcher_id, res)
		elif typeof(assignment) == TYPE_STRING:
			var target_id := String(assignment)
			if target_id.is_empty():
				var dropped := state.gaze_graph.drop_gaze(watcher_id)
				var res := {"ok": true, "watcher_id": watcher_id, "dropped": dropped}
				results.append(res)
				event_logger.record(EventLogger.EVT_GAZE_CHANGED, watcher_id, res)
			else:
				var res := state.gaze_graph.set_gaze(watcher, target_id, 0, false, true)
				results.append(res)
				if bool(res.get("ok", false)):
					event_logger.record(EventLogger.EVT_GAZE_CHANGED, watcher_id, res)
		elif typeof(assignment) == TYPE_DICTIONARY:
			var target_id := String(assignment.get("target_id", ""))
			var slot_idx := int(assignment.get("slot_index", 0))
			var mirror := bool(assignment.get("mirror_bounce", false))
			var res := state.gaze_graph.set_gaze(watcher, target_id, slot_idx, mirror, true)
			results.append(res)
			if bool(res.get("ok", false)):
				event_logger.record(EventLogger.EVT_GAZE_CHANGED, watcher_id, res)

	_sync_slip_gaze_states()
	return results


func _sync_slip_gaze_states() -> void:
	# Sync Slip watched/solid state before actions resolve.
	for eid in slip_ais.keys():
		var slip_unit := state.get_unit(String(eid))
		var slip_ai: SlipAI = slip_ais[eid]
		if slip_unit != null:
			var count := state.gaze_graph.get_gaze_count(String(eid), state.units)
			slip_ai.evaluate_gaze(slip_unit, count)


func _stage_command_channels(commands: Array, promise_violations: Array[Dictionary]) -> Dictionary:
	var command_outcomes: Array[Dictionary] = []
	var queued_actions: Array[Dictionary] = []
	var delayed_actions: Array[Dictionary] = []
	var commanded_allies: Dictionary = {}

	for cmd_variant in commands:
		if typeof(cmd_variant) != TYPE_DICTIONARY:
			continue
		var cmd: Dictionary = cmd_variant
		var channel := String(cmd.get("channel", CommandChannel.TOTAL_SILENCE))
		var target_ally_id := String(cmd.get("target_ally_id", ""))
		var slot_id := String(cmd.get("slot_id", ""))

		var viols := state.psychology.check_all_promises(
			{
				"channel": channel,
				"target_ally_id": target_ally_id,
				"slot_id": slot_id,
				"had_prior_sign": state.has_prior_sign(target_ally_id),
				"lantern_extinguished": false,
			},
			state.units,
			event_logger
		)
		for v in viols:
			promise_violations.append(v)

		match channel:
			CommandChannel.TOTAL_SILENCE:
				command_outcomes.append({
					"channel": CommandChannel.TOTAL_SILENCE,
					"enemies_heard": false,
					"broke_gaze": false,
					"intel_leaked": false,
				})

			CommandChannel.SHOUT, CommandChannel.CODED_CALLOUT:
				var outcome := _handle_shout_command(cmd, channel, queued_actions, commanded_allies)
				command_outcomes.append(outcome)

			CommandChannel.HAND_SIGNAL:
				var outcome := _handle_hand_signal_command(cmd, queued_actions, delayed_actions, commanded_allies)
				if bool(outcome.get("ally_obeyed", false)):
					state.record_prior_sign(target_ally_id)
				command_outcomes.append(outcome)

			CommandChannel.TACTICAL_BLUFF:
				var outcome := _handle_tactical_bluff_command(cmd, queued_actions, commanded_allies)
				command_outcomes.append(outcome)

	return {
		"command_outcomes": command_outcomes,
		"queued_actions": queued_actions,
		"delayed_actions": delayed_actions,
		"commanded_allies": commanded_allies,
	}


func _handle_shout_command(
	cmd: Dictionary,
	channel: String,
	queued_actions: Array[Dictionary],
	commanded_allies: Dictionary
) -> Dictionary:
	var ally_id := String(cmd.get("target_ally_id", ""))
	var slot_id := String(cmd.get("slot_id", CodebookLedger.SLOT_HOLD))
	var action_target_id := String(cmd.get("action_target_id", ""))
	var muffled := bool(cmd.get("muffled", false))
	var ally := state.get_unit(ally_id)

	var broke_gaze := false
	var glance_arrow := false
	var dropped_gaze_target := ""
	var ally_obeyed := false
	var listener_reactions: Array[Dictionary] = []
	var mimic_reactions: Array[Dictionary] = []
	var ink_before := String(state.codebook.get_slot(slot_id).get("shout_ink", CodebookLedger.INK_BLACK))

	# Enemies hear the shout regardless of whether a deaf companion hears it (unless muffled).
	if not muffled:
		var extra_buf := _compute_shout_buffer(channel, ally)
		var any_listener_heard := false
		for eid in state.enemy_order:
			var enemy := state.get_unit(eid)
			if enemy == null or not enemy.is_alive:
				continue
			if bell_ear_ais.has(eid):
				var b_ai: BellEarAI = bell_ear_ais[eid]
				var react := b_ai.on_shout_heard(enemy, slot_id, ally_id, extra_buf, false, state, event_logger)
				listener_reactions.append(react)
				if bool(react.get("heard", false)):
					any_listener_heard = true
			if stub_walker_ais.has(eid):
				var m_ai: StubWalkerAI = stub_walker_ais[eid]
				var m_react := m_ai.on_voice_sample(enemy, state.protagonist_id, "COMBAT_SHOUT", state, event_logger)
				mimic_reactions.append(m_react)

		if any_listener_heard:
			state.codebook.record_shout_exposure(slot_id, 1, 2, extra_buf)
		state.codebook.sync_from_floor_knowledge(state.floor_knowledge)

	var ink_after := String(state.codebook.get_slot(slot_id).get("shout_ink", ink_before))

	if ally != null and ally.is_alive and not ally.is_deaf:
		ally_obeyed = true
		commanded_allies[ally_id] = true

		# Foggy Shout: Glance Arrow briefly drops Gaze to look at Protagonist.
		var foggy := state.codebook.is_foggy_for_unit(slot_id, ally_id)
		if foggy:
			glance_arrow = true
			var redir := state.gaze_graph.redirect_gaze_to_protagonist(ally, state.protagonist_id)
			broke_gaze = bool(redir.get("broke_gaze", false))
			dropped_gaze_target = String(redir.get("old_target", ""))
			if broke_gaze:
				event_logger.record(
					EventLogger.EVT_GAZE_CHANGED,
					ally_id,
					{"old_target": dropped_gaze_target, "new_target": state.protagonist_id, "reason": "PENCIL_FOG_GLANCE"}
				)
		elif ally.has_doubt_state("MANDATORY_VERIFICATION"):
			var redir := state.gaze_graph.redirect_gaze_to_protagonist(ally, state.protagonist_id)
			broke_gaze = bool(redir.get("broke_gaze", false))
			dropped_gaze_target = String(redir.get("old_target", ""))
			if broke_gaze:
				event_logger.record(
					EventLogger.EVT_GAZE_CHANGED,
					ally_id,
					{"old_target": dropped_gaze_target, "new_target": state.protagonist_id, "reason": "MANDATORY_VERIFICATION"}
				)

		queued_actions.append({
			"actor_id": ally_id,
			"slot_id": slot_id,
			"action_target_id": action_target_id,
			"channel": channel,
			"was_foggy": foggy,
			"interrupted": false,
			"is_bluff_inverted": false,
		})

	event_logger.record(
		EventLogger.EVT_SHOUT_ISSUED,
		state.protagonist_id,
		{
			"channel": channel,
			"target_ally_id": ally_id,
			"slot_id": slot_id,
			"muffled": muffled,
			"ally_obeyed": ally_obeyed,
			"broke_gaze": broke_gaze,
			"glance_arrow": glance_arrow,
			"ink_before": ink_before,
			"ink_after": ink_after,
		}
	)

	return {
		"channel": channel,
		"target_ally_id": ally_id,
		"slot_id": slot_id,
		"enemies_heard": not muffled,
		"ally_obeyed": ally_obeyed,
		"broke_gaze": broke_gaze,
		"glance_arrow": glance_arrow,
		"dropped_gaze_target": dropped_gaze_target,
		"ink_before": ink_before,
		"ink_after": ink_after,
		"listener_reactions": listener_reactions,
		"mimic_reactions": mimic_reactions,
	}


func _handle_hand_signal_command(
	cmd: Dictionary,
	queued_actions: Array[Dictionary],
	delayed_actions: Array[Dictionary],
	commanded_allies: Dictionary
) -> Dictionary:
	var ally_id := String(cmd.get("target_ally_id", ""))
	var slot_id := String(cmd.get("slot_id", CodebookLedger.SLOT_HOLD))
	var action_target_id := String(cmd.get("action_target_id", ""))
	var sign_width := String(cmd.get("sign_width", ""))
	if sign_width.is_empty():
		sign_width = state.codebook.get_sign_width(slot_id)

	var ally := state.get_unit(ally_id)
	var broke_gaze := false
	var dropped_gaze_target := ""
	var ally_obeyed := false
	var missed_reason := ""
	var delay_tick := false
	var bluff_key_armed := false
	var decoded_by: Array[String] = []

	# Intelligent enemies with unobstructed Gaze on Protagonist visually decode Hand Signals.
	var decoders := state.gaze_graph.get_enemies_decoding_protagonist(
		state.units,
		state.party_order,
		state.enemy_order,
		state.protagonist_id
	)
	if not decoders.is_empty():
		for enemy in decoders:
			decoded_by.append(enemy.unit_id)
		var exp_res := state.codebook.record_sign_exposure(slot_id, sign_width)
		if bool(exp_res.get("is_burned", false)):
			state.mark_burned_sign(slot_id)

	if ally == null or not ally.is_alive:
		missed_reason = "ALLY_INACTIVE"
	elif ally.is_blind:
		missed_reason = "ALLY_BLIND"
	elif ally.has_nerve_state("TUNNEL_VISION") and sign_width == CodebookLedger.WIDTH_TIGHT:
		missed_reason = "TUNNEL_VISION_MISSED_TIGHT_SIGN"
	else:
		var foggy := state.codebook.is_foggy_for_unit(slot_id, ally_id)

		if slot_id == CodebookLedger.SLOT_BLUFF_KEY:
			# Turn 1 Bluff Key setup breaks Gaze to look at Protagonist.
			var redir := state.gaze_graph.redirect_gaze_to_protagonist(ally, state.protagonist_id)
			broke_gaze = bool(redir.get("broke_gaze", false))
			dropped_gaze_target = String(redir.get("old_target", ""))
			if broke_gaze:
				event_logger.record(
					EventLogger.EVT_GAZE_CHANGED,
					ally_id,
					{"old_target": dropped_gaze_target, "new_target": state.protagonist_id, "reason": "BLUFF_KEY_SIGN"}
				)
			if ally.has_doubt_state("BLUFF_REFUSAL"):
				missed_reason = "BLUFF_REFUSAL"
			else:
				ally_obeyed = true
				bluff_key_armed = true
				commanded_allies[ally_id] = true
				state.set_invert_bluff(ally_id)
				if foggy:
					state.codebook.clear_fog_for_unit(slot_id, ally_id)
				queued_actions.append({
					"actor_id": ally_id,
					"slot_id": "BLUFF_KEY_ACK",
					"action_target_id": state.protagonist_id,
					"channel": CommandChannel.HAND_SIGNAL,
					"was_foggy": false,
					"interrupted": false,
					"is_bluff_inverted": false,
				})
				event_logger.record(
					EventLogger.EVT_BLUFF_KEY_SET,
					state.protagonist_id,
					{"target_ally_id": ally_id, "broke_gaze": broke_gaze, "dropped_gaze_target": dropped_gaze_target}
				)
		else:
			ally_obeyed = true
			commanded_allies[ally_id] = true
			if foggy:
				# Deterministic Code Fog (Hand Sign): Ally obeys WITHOUT dropping Gaze,
				# but action resolves at the end of the round (Delay Tick).
				delay_tick = true
				delayed_actions.append({
					"actor_id": ally_id,
					"slot_id": slot_id,
					"action_target_id": action_target_id,
					"channel": CommandChannel.HAND_SIGNAL,
					"was_foggy": true,
					"interrupted": false,
					"is_bluff_inverted": false,
				})
			else:
				var redir := state.gaze_graph.redirect_gaze_to_protagonist(ally, state.protagonist_id)
				broke_gaze = bool(redir.get("broke_gaze", false))
				dropped_gaze_target = String(redir.get("old_target", ""))
				if broke_gaze:
					event_logger.record(
						EventLogger.EVT_GAZE_CHANGED,
						ally_id,
						{"old_target": dropped_gaze_target, "new_target": state.protagonist_id, "reason": "HAND_SIGNAL"}
					)
				queued_actions.append({
					"actor_id": ally_id,
					"slot_id": slot_id,
					"action_target_id": action_target_id,
					"channel": CommandChannel.HAND_SIGNAL,
					"was_foggy": false,
					"interrupted": false,
					"is_bluff_inverted": false,
				})

	event_logger.record(
		EventLogger.EVT_SIGN_ISSUED,
		state.protagonist_id,
		{
			"target_ally_id": ally_id,
			"slot_id": slot_id,
			"sign_width": sign_width,
			"ally_obeyed": ally_obeyed,
			"missed_reason": missed_reason,
			"broke_gaze": broke_gaze,
			"delay_tick": delay_tick,
			"bluff_key_armed": bluff_key_armed,
			"decoded_by": decoded_by,
		}
	)

	return {
		"channel": CommandChannel.HAND_SIGNAL,
		"target_ally_id": ally_id,
		"slot_id": slot_id,
		"sign_width": sign_width,
		"enemies_heard": false,
		"ally_obeyed": ally_obeyed,
		"missed_reason": missed_reason,
		"broke_gaze": broke_gaze,
		"dropped_gaze_target": dropped_gaze_target,
		"delay_tick": delay_tick,
		"bluff_key_armed": bluff_key_armed,
		"decoded_by": decoded_by,
	}


func _handle_tactical_bluff_command(
	cmd: Dictionary,
	queued_actions: Array[Dictionary],
	commanded_allies: Dictionary
) -> Dictionary:
	var ally_id := String(cmd.get("target_ally_id", ""))
	var fake_slot_id := String(cmd.get("slot_id", CodebookLedger.SLOT_HOLD))
	var action_target_id := String(cmd.get("action_target_id", ""))
	var inverted_override := String(cmd.get("inverted_slot_override", ""))
	var allow_unscripted_d20 := bool(cmd.get("allow_unscripted_d20", false))
	var ally := state.get_unit(ally_id)

	if ally != null and ally.has_doubt_state("BLUFF_REFUSAL"):
		state.consume_invert_bluff(ally_id)
		for eid in state.enemy_order:
			var enemy := state.get_unit(eid)
			if enemy == null or not enemy.is_alive:
				continue
			if stub_walker_ais.has(eid):
				var m_ai: StubWalkerAI = stub_walker_ais[eid]
				m_ai.on_voice_sample(enemy, state.protagonist_id, "COMBAT_SHOUT", state, event_logger)
		return {
			"channel": CommandChannel.TACTICAL_BLUFF,
			"target_ally_id": ally_id,
			"fake_slot_id": fake_slot_id,
			"enemies_heard": true,
			"broke_gaze": false,
			"bluff_succeeded": false,
			"ally_obeyed": false,
			"missed_reason": "BLUFF_REFUSAL",
			"unscripted_d20": {},
		}

	var is_scripted := state.consume_invert_bluff(ally_id)
	var unscripted_result: Dictionary = {}
	var bluff_succeeded := is_scripted

	if not is_scripted and allow_unscripted_d20:
		var raw_req: Dictionary = cmd.get("d20_request", {})
		var req: Dictionary = raw_req.duplicate(true)
		if req.is_empty():
			req = build_risk_check_request(
				"UNSCRIPTED_BLUFF_%s" % ally_id,
				state.protagonist_id,
				D20Resolver.TRIGGER_COMBAT_IMPROVISATION,
				14,
				["FOCUS", "COOP"] as Array[String]
			)
		else:
			req["trigger_category"] = D20Resolver.TRIGGER_COMBAT_IMPROVISATION
			if req.has("check_tags"):
				var tags: Array[String] = []
				for tg in req["check_tags"]:
					tags.append(String(tg))
				var actor := String(req.get("actor_id", state.protagonist_id))
				var mods: Array = req.get("modifiers", [])
				var psych_mods := state.psychology.collect_risk_check_modifiers(actor, tags)
				_append_unique_modifiers(mods, psych_mods)
				req["modifiers"] = mods
		var forced_roll := int(cmd.get("forced_d20_roll", -1))
		unscripted_result = d20_resolver.resolve(req, forced_roll, event_logger)
		bluff_succeeded = bool(unscripted_result.get("succeeded", false))
		apply_risk_check_result(unscripted_result)

	if not bluff_succeeded:
		# Unarmed / failed bluff falls back to an ordinary shouted command (vulnerable to Listener interrupt).
		var fallback := _handle_shout_command(
			CommandChannel.make_shout(ally_id, fake_slot_id, action_target_id),
			CommandChannel.SHOUT,
			queued_actions,
			commanded_allies
		)
		fallback["channel"] = CommandChannel.TACTICAL_BLUFF
		fallback["bluff_succeeded"] = false
		fallback["unscripted_d20"] = unscripted_result
		return fallback

	var actual_slot := inverted_override if not inverted_override.is_empty() else CommandChannel.get_inverted_slot(fake_slot_id)
	var baited_listeners: Array[String] = []

	for eid in state.enemy_order:
		var enemy := state.get_unit(eid)
		if enemy == null or not enemy.is_alive:
			continue
		if bell_ear_ais.has(eid):
			var b_ai: BellEarAI = bell_ear_ais[eid]
			var react := b_ai.on_shout_heard(enemy, fake_slot_id, ally_id, 0, true, state, event_logger)
			if bool(react.get("baited", false)):
				baited_listeners.append(eid)
		if stub_walker_ais.has(eid):
			var m_ai: StubWalkerAI = stub_walker_ais[eid]
			m_ai.on_voice_sample(enemy, state.protagonist_id, "COMBAT_SHOUT", state, event_logger)

	state.codebook.sync_from_floor_knowledge(state.floor_knowledge)

	var ally_obeyed := false
	if ally != null and ally.is_alive and not ally.is_deaf:
		ally_obeyed = true
		commanded_allies[ally_id] = true
		queued_actions.append({
			"actor_id": ally_id,
			"slot_id": actual_slot,
			"fake_slot_id": fake_slot_id,
			"action_target_id": action_target_id,
			"channel": CommandChannel.TACTICAL_BLUFF,
			"was_foggy": false,
			"interrupted": false,
			"is_bluff_inverted": true,
		})

	event_logger.record(
		EventLogger.EVT_BLUFF_EXECUTED,
		state.protagonist_id,
		{
			"target_ally_id": ally_id,
			"fake_slot_id": fake_slot_id,
			"actual_slot_id": actual_slot,
			"baited_listeners": baited_listeners,
			"was_scripted": is_scripted,
			"unscripted_d20": unscripted_result,
		}
	)

	return {
		"channel": CommandChannel.TACTICAL_BLUFF,
		"target_ally_id": ally_id,
		"fake_slot_id": fake_slot_id,
		"actual_slot_id": actual_slot,
		"enemies_heard": true,
		"broke_gaze": false,
		"bluff_succeeded": true,
		"was_scripted": is_scripted,
		"baited_listeners": baited_listeners,
		"ally_obeyed": ally_obeyed,
		"unscripted_d20": unscripted_result,
	}


func _stage_enemy_interrupts(
	queued_actions: Array[Dictionary],
	execution_order: Array[Dictionary]
) -> Dictionary:
	var interrupts: Array[Dictionary] = []
	var baited_reactions: Array[Dictionary] = []

	for eid in state.enemy_order:
		if not bell_ear_ais.has(eid):
			continue
		var enemy := state.get_unit(eid)
		var b_ai: BellEarAI = bell_ear_ais[eid]
		if enemy == null or not enemy.is_alive:
			continue

		if b_ai.has_pending_interrupt():
			var target_ally_id := String(b_ai.pending_interrupt.get("target_ally_id", ""))
			var target_ally := state.get_unit(target_ally_id)
			var fired := b_ai.consume_pending_interrupt(enemy, target_ally, event_logger)
			if not fired.is_empty():
				if target_ally != null:
					state.psychology.on_listener_interrupt(target_ally, event_logger)
					if int(fired.get("damage", 0)) > 0:
						state.psychology.on_unit_damaged(target_ally, event_logger)
				interrupts.append(fired)
				execution_order.append({
					"stage": PHASE_ENEMY_INTERRUPT,
					"actor_id": eid,
					"action": String(fired["action"]),
					"target_id": target_ally_id,
					"slot_id": String(fired.get("slot_id", "")),
				})
				# Pre-turn interrupt disrupts the commanded ally's queued action.
				for i in range(queued_actions.size()):
					var qa: Dictionary = queued_actions[i]
					if String(qa["actor_id"]) == target_ally_id and String(qa["slot_id"]) == String(fired.get("slot_id", "")):
						qa["interrupted"] = true
						qa["interrupted_by"] = eid
						queued_actions[i] = qa
		elif b_ai.is_baited():
			var baited := b_ai.consume_baited_counter()
			if not baited.is_empty():
				baited_reactions.append(baited)
				execution_order.append({
					"stage": PHASE_ENEMY_INTERRUPT,
					"actor_id": eid,
					"action": String(baited["action"]),
					"fake_slot_id": String(baited.get("fake_slot_id", "")),
					"wasted_on_decoy": true,
				})

	return {
		"interrupts": interrupts,
		"baited_reactions": baited_reactions,
	}


func _stage_action_resolution(
	protag_action: Dictionary,
	queued_actions: Array[Dictionary],
	delayed_actions: Array[Dictionary],
	commanded_allies: Dictionary,
	mimic_choices: Dictionary,
	execution_order: Array[Dictionary],
	promise_violations: Array[Dictionary]
) -> Dictionary:
	var protagonist_res: Dictionary = {}
	var ally_results: Array[Dictionary] = []
	var silent_ai_results: Array[Dictionary] = []
	var enemy_results: Array[Dictionary] = []
	var delayed_results: Array[Dictionary] = []

	# 1. Protagonist action
	if not protag_action.is_empty():
		var protag := state.get_unit(state.protagonist_id)
		if protag != null and protag.is_alive:
			var was_lantern_lit := state.lantern_lit
			protagonist_res = _execute_unit_slot_action(
				protag,
				String(protag_action.get("action", "HOLD")),
				String(protag_action.get("target_id", "")),
				"PROTAGONIST_DIRECT"
			)
			if was_lantern_lit and not state.lantern_lit:
				var lamp_viols := state.psychology.check_all_promises(
					{"lantern_extinguished": true},
					state.units,
					event_logger
				)
				for lv in lamp_viols:
					promise_violations.append(lv)
			execution_order.append({
				"stage": PHASE_ACTION_RESOLUTION,
				"actor_id": protag.unit_id,
				"action": String(protagonist_res["action"]),
				"target_id": String(protagonist_res["target_id"]),
			})

	# 2. Commanded Ally Actions (non-delayed)
	for qa in queued_actions:
		var actor_id := String(qa["actor_id"])
		var ally := state.get_unit(actor_id)
		if ally == null or not ally.is_alive:
			continue
		if bool(qa.get("interrupted", false)):
			var canceled := {
				"actor_id": actor_id,
				"slot_id": String(qa["slot_id"]),
				"action": "INTERRUPTED_CANCELED",
				"interrupted": true,
				"interrupted_by": String(qa.get("interrupted_by", "")),
				"executed": false,
			}
			ally_results.append(canceled)
			execution_order.append({
				"stage": PHASE_ACTION_RESOLUTION,
				"actor_id": actor_id,
				"action": "INTERRUPTED_CANCELED",
				"interrupted_by": String(qa.get("interrupted_by", "")),
			})
			continue

		var res := _execute_unit_slot_action(
			ally,
			String(qa["slot_id"]),
			String(qa.get("action_target_id", "")),
			String(qa.get("channel", ""))
		)
		res["is_bluff_inverted"] = bool(qa.get("is_bluff_inverted", false))
		if bool(qa.get("was_foggy", false)):
			if state.codebook.clear_fog_for_unit(String(qa["slot_id"]), actor_id):
				res["cleared_code_fog"] = true
				event_logger.record(
					EventLogger.EVT_CODE_FOG_CLEARED,
					actor_id,
					{"slot_id": String(qa["slot_id"]), "unit_id": actor_id}
				)
		ally_results.append(res)
		execution_order.append({
			"stage": PHASE_ACTION_RESOLUTION,
			"actor_id": actor_id,
			"action": String(res["action"]),
			"slot_id": String(qa["slot_id"]),
			"target_id": String(res["target_id"]),
			"is_bluff_inverted": bool(res["is_bluff_inverted"]),
		})

	# 3. Uncommanded Companions run Autonomous Silent AI
	for comp in state.get_living_companions():
		if commanded_allies.has(comp.unit_id):
			continue
		var ai_res := CompanionSilentAI.decide_and_execute(comp, state, event_logger)
		silent_ai_results.append(ai_res)
		execution_order.append({
			"stage": PHASE_ACTION_RESOLUTION,
			"actor_id": comp.unit_id,
			"action": String(ai_res.get("action", "HOLD_LANE")),
			"silent_ai": true,
			"target_id": String(ai_res.get("target_id", "")),
		})

	# 4. Living Enemy Standard Actions
	var living_party := state.get_living_party()
	var acted_listeners: Dictionary = {}
	for entry in execution_order:
		if String(entry.get("stage", "")) == PHASE_ENEMY_INTERRUPT:
			acted_listeners[String(entry.get("actor_id", ""))] = true

	for eid in state.enemy_order:
		var enemy := state.get_unit(eid)
		if enemy == null or not enemy.is_alive:
			continue

		if slip_ais.has(eid):
			var slip_ai: SlipAI = slip_ais[eid]
			var gaze_count := state.gaze_graph.get_gaze_count(eid, state.units)
			slip_ai.evaluate_gaze(enemy, gaze_count)
			if gaze_count > slip_ai.unwatched_threshold:
				var e_res := slip_ai.select_watched_action(enemy, living_party)
				_notify_damaged_party_unit(String(e_res.get("target_id", "")), int(e_res.get("damage", 0)))
				enemy_results.append(e_res)
				execution_order.append({
					"stage": PHASE_ACTION_RESOLUTION,
					"actor_id": eid,
					"action": String(e_res["action"]),
					"target_id": String(e_res.get("target_id", "")),
				})
		elif bell_ear_ais.has(eid):
			if acted_listeners.has(eid):
				continue
			var b_ai: BellEarAI = bell_ear_ais[eid]
			var b_res := b_ai.select_standard_action(enemy, living_party)
			_notify_damaged_party_unit(String(b_res.get("target_id", "")), int(b_res.get("damage", 0)))
			enemy_results.append(b_res)
			execution_order.append({
				"stage": PHASE_ACTION_RESOLUTION,
				"actor_id": eid,
				"action": String(b_res["action"]),
				"target_id": String(b_res.get("target_id", "")),
			})
		elif stub_walker_ais.has(eid):
			var m_ai: StubWalkerAI = stub_walker_ais[eid]
			if m_ai.can_issue_fake_shout(state.protagonist_id, state):
				var target_ally := m_ai.select_fake_shout_target(
					state.get_living_companions(),
					state.gaze_graph,
					state.protagonist_id
				)
				if target_ally != null:
					var choice := String(mimic_choices.get(target_ally.unit_id, StubWalkerAI.VERIFY_NONE))
					var fake_res := m_ai.resolve_fake_shout(
						enemy,
						target_ally,
						CodebookLedger.SLOT_SHIFT,
						choice,
						state,
						event_logger
					)
					if bool(fake_res.get("fooled", false)):
						state.psychology.on_fooled_by_mimic(target_ally, event_logger)
					enemy_results.append(fake_res)
					execution_order.append({
						"stage": PHASE_ACTION_RESOLUTION,
						"actor_id": eid,
						"action": "ISSUE_FAKE_SHOUT",
						"target_id": target_ally.unit_id,
						"fooled": bool(fake_res.get("fooled", false)),
						"verified_via": String(fake_res.get("verified_via", "")),
					})
					continue
			var m_res := m_ai.select_standard_action(enemy, living_party)
			_notify_damaged_party_unit(String(m_res.get("target_id", "")), int(m_res.get("damage", 0)))
			enemy_results.append(m_res)
			execution_order.append({
				"stage": PHASE_ACTION_RESOLUTION,
				"actor_id": eid,
				"action": String(m_res["action"]),
				"target_id": String(m_res.get("target_id", "")),
			})

	# 4b. BROKEN_NOISE passive muttering (feeds Listeners/Mimics, exposes stagger thresholds & tells)
	var broken_noise := state.psychology.resolve_broken_noise_emissions(
		state,
		stub_walker_ais,
		event_logger,
		bell_ear_ais
	)

	# 5. Delayed Foggy Hand Sign Actions resolve at end of round (Delay Tick)
	for da in delayed_actions:
		var actor_id := String(da["actor_id"])
		var ally := state.get_unit(actor_id)
		if ally == null or not ally.is_alive:
			continue
		var res := _execute_unit_slot_action(
			ally,
			String(da["slot_id"]),
			String(da.get("action_target_id", "")),
			String(da.get("channel", ""))
		)
		res["delayed_end_of_round"] = true
		if state.codebook.clear_fog_for_unit(String(da["slot_id"]), actor_id):
			res["cleared_code_fog"] = true
			event_logger.record(
				EventLogger.EVT_CODE_FOG_CLEARED,
				actor_id,
				{"slot_id": String(da["slot_id"]), "unit_id": actor_id}
			)
		delayed_results.append(res)
		execution_order.append({
			"stage": PHASE_ACTION_RESOLUTION,
			"actor_id": actor_id,
			"action": String(res["action"]),
			"slot_id": String(da["slot_id"]),
			"delayed_end_of_round": true,
		})

	return {
		"protagonist": protagonist_res,
		"allies": ally_results,
		"silent_ai": silent_ai_results,
		"enemies": enemy_results,
		"delayed": delayed_results,
		"broken_noise": broken_noise,
	}


func _stage_end_of_round_unwatched(execution_order: Array[Dictionary]) -> Array[Dictionary]:
	var triggered: Array[Dictionary] = []
	for eid in state.enemy_order:
		if not slip_ais.has(eid):
			continue
		var enemy := state.get_unit(eid)
		var slip_ai: SlipAI = slip_ais[eid]
		if enemy == null or not enemy.is_alive:
			continue
		var gaze_count := state.gaze_graph.get_gaze_count(eid, state.units)
		if gaze_count <= slip_ai.unwatched_threshold:
			var res := slip_ai.execute_unwatched_disruption(enemy, state, event_logger)
			triggered.append(res)
			execution_order.append({
				"stage": PHASE_END_OF_ROUND_UNWATCHED,
				"actor_id": eid,
				"action": String(res.get("disruption", "")),
				"state": String(res.get("state", SlipAI.STATE_UNWATCHED)),
			})
			var party_ids: Array[String] = []
			for u in state.get_living_party():
				party_ids.append(u.unit_id)
			state.psychology.on_acute_threat(party_ids, 15, true, event_logger)
		else:
			slip_ai.evaluate_gaze(enemy, gaze_count)
	return triggered


func _execute_unit_slot_action(
	actor: CombatUnit,
	slot_id: String,
	target_id: String,
	source_channel: String
) -> Dictionary:
	var action_name := slot_id
	var resolved_target_id := target_id
	var damage_dealt := 0
	var extra: Dictionary = {}

	match slot_id:
		CodebookLedger.SLOT_HOLD, "GUARD":
			actor.guarding = true
			action_name = "HOLD_GUARD"
			if resolved_target_id.is_empty():
				resolved_target_id = actor.unit_id
		"BLUFF_KEY_ACK":
			actor.guarding = true
			action_name = "BLUFF_KEY_ACK"
			resolved_target_id = state.protagonist_id
		CodebookLedger.SLOT_BREAK, "STRIKE":
			actor.is_screening_protagonist = false
			action_name = "BREAK_STRIKE"
			var target := state.get_unit(resolved_target_id)
			if target == null or not target.is_alive:
				var enemies := state.get_living_enemies()
				target = enemies[0] if not enemies.is_empty() else null
			if target != null:
				resolved_target_id = target.unit_id
				var dmg_res := target.take_damage(10)
				damage_dealt = int(dmg_res["applied"])
				extra["damage_result"] = dmg_res
		CodebookLedger.SLOT_SHIFT, "SCREEN":
			action_name = "SHIFT_REPOSITION"
			var old_lane := actor.lane
			actor.lane = CombatUnit.LANE_REAR if old_lane == CombatUnit.LANE_FRONT else CombatUnit.LANE_FRONT
			if slot_id == "SCREEN" or target_id == state.protagonist_id:
				actor.is_screening_protagonist = true
			else:
				actor.is_screening_protagonist = false
			extra["old_lane"] = old_lane
			extra["new_lane"] = actor.lane
			if resolved_target_id.is_empty():
				resolved_target_id = actor.unit_id
		CodebookLedger.SLOT_TOOL, "USE_TOOL":
			action_name = "TOOL_DEPLOY"
			state.lantern_lit = true
			if resolved_target_id.is_empty():
				resolved_target_id = actor.unit_id
			extra["lantern_lit"] = true
		"SNUFF_LANTERN":
			action_name = "SNUFF_LANTERN"
			state.lantern_lit = false
			if resolved_target_id.is_empty():
				resolved_target_id = actor.unit_id
			extra["lantern_lit"] = false
		_:
			actor.guarding = true
			action_name = slot_id
			if resolved_target_id.is_empty():
				resolved_target_id = actor.unit_id

	event_logger.record(
		EventLogger.EVT_UNIT_ACTION,
		actor.unit_id,
		{
			"slot_id": slot_id,
			"action": action_name,
			"target_id": resolved_target_id,
			"damage": damage_dealt,
			"channel": source_channel,
			"extra": extra,
		}
	)

	return {
		"executed": true,
		"actor_id": actor.unit_id,
		"slot_id": slot_id,
		"action": action_name,
		"target_id": resolved_target_id,
		"damage": damage_dealt,
		"channel": source_channel,
		"extra": extra,
	}


func _compute_shout_buffer(channel: String, ally: CombatUnit) -> int:
	if channel != CommandChannel.CODED_CALLOUT:
		return 0
	var deck_buf := state.codebook.get_extra_shout_buffer()
	var unit_buf := 0
	var protag := state.get_unit(state.protagonist_id)
	if protag != null:
		unit_buf = maxi(unit_buf, protag.get_shout_burn_bonus())
	if ally != null:
		unit_buf = maxi(unit_buf, ally.get_shout_burn_bonus())
	return maxi(deck_buf, unit_buf)


func _notify_damaged_party_unit(target_id: String, damage: int) -> void:
	if damage <= 0 or target_id.is_empty():
		return
	var u := state.get_unit(target_id)
	if u != null and u.team == CombatUnit.TEAM_PARTY:
		state.psychology.on_unit_damaged(u, event_logger)


func build_risk_check_request(
	check_id: String,
	actor_id: String,
	trigger_category: String,
	target_dc: int,
	check_tags: Array[String] = [],
	extra_context: Dictionary = {},
	push_options: Array[Dictionary] = [],
	costly_cost_type: String = "ROOM_EXPOSURE",
	costly_cost_value: int = 1
) -> Dictionary:
	state.psychology.sync_from_unit_states(state.units)
	var ctx: Dictionary = extra_context.duplicate(true)
	if not ctx.has("pitch_darkness") and not state.lantern_lit:
		ctx["pitch_darkness"] = true
	if not ctx.has("high_room_noise") and state.room_exposure >= 3:
		ctx["high_room_noise"] = true

	var mods: Array[Dictionary] = D20Resolver.build_standard_modifiers(ctx)
	var psych_mods := state.psychology.collect_risk_check_modifiers(actor_id, check_tags)
	_append_unique_modifiers(mods, psych_mods)

	var cloned_pushes: Array[Dictionary] = []
	for p in push_options:
		var p_copy: Dictionary = p.duplicate(true)
		cloned_pushes.append(p_copy)

	return {
		"check_id": check_id,
		"actor_id": actor_id,
		"trigger_category": trigger_category,
		"target_dc": target_dc,
		"check_tags": check_tags.duplicate(),
		"modifiers": mods,
		"push_options": cloned_pushes,
		"costly_cost_type": costly_cost_type,
		"costly_cost_value": costly_cost_value,
	}


func apply_risk_check_result(result: Dictionary) -> Dictionary:
	return _apply_risk_check_costs(result)


func _apply_risk_check_costs(result: Dictionary) -> Dictionary:
	var exposure_added := 0
	var dropped_gaze_units: Array[String] = []
	var doubt_spiked_units: Array[String] = []

	for cost in result.get("applied_costs", []):
		if typeof(cost) != TYPE_DICTIONARY:
			continue
		var ctype := String(cost.get("cost_type", ""))
		var cval := int(cost.get("cost_value", 1))
		match ctype:
			"ROOM_EXPOSURE":
				state.room_exposure += cval
				exposure_added += cval
			"DROP_REAR_GAZE":
				var comps := state.get_living_companions()
				if not comps.is_empty():
					var rear_id := comps[comps.size() - 1].unit_id
					state.gaze_graph.drop_gaze(rear_id)
					dropped_gaze_units.append(rear_id)
			"DOUBT_SPIKE":
				var target_ids: Array[String] = []
				if cost.has("target_unit_ids"):
					for tid in cost["target_unit_ids"]:
						target_ids.append(String(tid))
				else:
					for comp in state.get_living_companions():
						target_ids.append(comp.unit_id)
				state.psychology.apply_doubt_spike(target_ids, cval, "COSTLY_RISK_CHECK", event_logger)
				state.psychology.sync_all_to_units(state.units)
				for tid in target_ids:
					if not doubt_spiked_units.has(tid):
						doubt_spiked_units.append(tid)

	_sync_slip_gaze_states()
	return {
		"room_exposure_added": exposure_added,
		"dropped_gaze_units": dropped_gaze_units,
		"doubt_spiked_units": doubt_spiked_units,
	}


func _append_unique_modifiers(target: Array, additions: Array[Dictionary]) -> void:
	var existing_sources: Dictionary = {}
	for m in target:
		if typeof(m) == TYPE_DICTIONARY:
			existing_sources[String(m.get("source", ""))] = true
	for add_m in additions:
		var src := String(add_m.get("source", ""))
		if not existing_sources.has(src):
			target.append(add_m)
			existing_sources[src] = true

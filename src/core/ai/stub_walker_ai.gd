class_name StubWalkerAI
extends RefCounted
## Pure headless state machine for Trust-Predator Mimic enemies (e.g. STUB_WALKER_MIMIC).
## Tracks voice samples in floor_knowledge, unlocks ISSUE_FAKE_SHOUT once threshold is met,
## targets allies whose Gaze is not on PROTAGONIST, and resolves Voice Verification
## (already watching, trait auto-reject, burn Gaze, Passphrase match, or fooled).

const STATE_HARVESTING := "HARVESTING"
const STATE_READY_MIMIC := "READY_MIMIC"
const STATE_MIMICKING := "MIMICKING"
const STATE_EXPOSED := "EXPOSED"
const STATE_STAGGERED := "STAGGERED"
const STATE_DEFEATED := "DEFEATED"

const VERIFY_NONE := "NONE"
const VERIFY_BURN_GAZE := "BURN_GAZE"
const VERIFY_PASSPHRASE := "PASSPHRASE"

const DEFAULT_GAINED_FROM: Array[String] = [
	"COMBAT_SHOUT",
	"LOUD_CAMP_DEBRIEF",
	"LEAKED_NPC_DIALOGUE",
	"BROKEN_NOISE_MUTTER",
]

var unit_id: String = ""
var state: String = STATE_HARVESTING
var samples_needed_for_fake_shout: int = 2
var valid_sample_sources: Array[String] = []
var tells: Array[String] = []


func _init(unit: CombatUnit) -> void:
	unit_id = unit.unit_id
	var harvest_cfg: Dictionary = unit.profile_data.get("voice_harvesting", {})
	samples_needed_for_fake_shout = int(harvest_cfg.get("samples_needed_for_fake_shout", 2))

	for src in harvest_cfg.get("gained_from", DEFAULT_GAINED_FROM):
		valid_sample_sources.append(String(src))
	if valid_sample_sources.is_empty():
		valid_sample_sources = DEFAULT_GAINED_FROM.duplicate()

	for t in unit.profile_data.get("tells", []):
		tells.append(String(t))

	state = STATE_HARVESTING


func sync_from_floor_knowledge(protagonist_id: String, floor_knowledge: Dictionary) -> void:
	var samples := int(floor_knowledge.get("mimic_voice_samples", {}).get(protagonist_id, 0))
	if samples >= samples_needed_for_fake_shout:
		state = STATE_READY_MIMIC
	else:
		state = STATE_HARVESTING


func on_voice_sample(
	unit: CombatUnit,
	speaker_id: String,
	source: String,
	combat_state: CombatState,
	event_logger: EventLogger = null
) -> Dictionary:
	if not unit.is_alive:
		state = STATE_DEFEATED
		return {"sampled": false, "unit_id": unit.unit_id}

	if not valid_sample_sources.has(source):
		return {"sampled": false, "unit_id": unit.unit_id, "reason": "INVALID_SOURCE"}

	var total_samples := combat_state.add_mimic_voice_sample(speaker_id, 1)
	if total_samples >= samples_needed_for_fake_shout and state != STATE_EXPOSED:
		state = STATE_READY_MIMIC

	if event_logger != null:
		event_logger.record(
			EventLogger.EVT_MIMIC_SAMPLE_GAINED,
			unit.unit_id,
			{
				"mimic_id": unit.unit_id,
				"speaker_id": speaker_id,
				"source": source,
				"total_samples": total_samples,
				"ready_to_mimic": total_samples >= samples_needed_for_fake_shout,
			}
		)

	return {
		"sampled": true,
		"unit_id": unit.unit_id,
		"speaker_id": speaker_id,
		"source": source,
		"total_samples": total_samples,
		"ready_to_mimic": total_samples >= samples_needed_for_fake_shout,
		"state": state,
	}


func can_issue_fake_shout(speaker_id: String, combat_state: CombatState) -> bool:
	return combat_state.get_mimic_voice_samples(speaker_id) >= samples_needed_for_fake_shout


func select_fake_shout_target(
	living_companions: Array[CombatUnit],
	gaze_graph: GazeGraph,
	protagonist_id: String
) -> CombatUnit:
	for comp in living_companions:
		if not comp.is_alive or comp.is_protagonist:
			continue
		if not gaze_graph.is_watching(comp.unit_id, protagonist_id):
			return comp
	return null


func resolve_fake_shout(
	mimic: CombatUnit,
	target_ally: CombatUnit,
	fake_slot_id: String,
	verification_choice: String,
	combat_state: CombatState,
	event_logger: EventLogger = null
) -> Dictionary:
	if not mimic.is_alive or target_ally == null or not target_ally.is_alive:
		return {"executed": false, "mimic_id": mimic.unit_id}

	state = STATE_MIMICKING
	var protagonist_id := combat_state.protagonist_id
	var verified_via := ""
	var fooled := false
	var broke_gaze := false
	var dropped_gaze_target := ""
	var consumed_passphrase_id := ""

	if combat_state.gaze_graph.is_watching(target_ally.unit_id, protagonist_id):
		verified_via = "ALREADY_WATCHING_PROTAGONIST"
		state = STATE_EXPOSED
	elif target_ally.is_deaf:
		verified_via = "DEAF_IMMUNITY"
		state = STATE_EXPOSED
	elif target_ally.has_trait("SUSPICIOUS_AUDIT") or target_ally.has_doubt_state("BLUFF_REFUSAL"):
		verified_via = "TRAIT_OR_DOUBT_AUTO_REJECT"
		state = STATE_EXPOSED
	elif verification_choice == VERIFY_PASSPHRASE and combat_state.codebook.has_unused_passphrase():
		var slip := combat_state.codebook.consume_passphrase(target_ally.unit_id)
		consumed_passphrase_id = String(slip.get("id", ""))
		if bool(slip.get("compromised", false)):
			# Coin Memory fails if a Mimic was secretly trailing the party in that specific room.
			fooled = true
			var dropped := combat_state.gaze_graph.drop_gaze(target_ally.unit_id)
			broke_gaze = not dropped.is_empty()
			dropped_gaze_target = dropped[0] if not dropped.is_empty() else ""
			target_ally.add_doubt_state("MANDATORY_VERIFICATION")
			verified_via = "PASSPHRASE_COMPROMISED_BY_TRAILING_MIMIC"
			if event_logger != null:
				event_logger.record_friction(
					target_ally.unit_id,
					"COMPROMISED_COIN_MEMORY_PASSPHRASE",
					{
						"mimic_id": mimic.unit_id,
						"passphrase_id": consumed_passphrase_id,
						"source_event_id": String(slip.get("source_event_id", "")),
					}
				)
		else:
			verified_via = "PASSPHRASE_MATCH"
			state = STATE_EXPOSED
		if event_logger != null:
			event_logger.record(
				EventLogger.EVT_PASSPHRASE_USED,
				target_ally.unit_id,
				{
					"passphrase_id": consumed_passphrase_id,
					"mimic_id": mimic.unit_id,
					"compromised": bool(slip.get("compromised", false)),
					"context": "MIMIC_VOICE_VERIFICATION",
				}
			)
	elif verification_choice == VERIFY_BURN_GAZE or target_ally.has_doubt_state("MANDATORY_VERIFICATION"):
		var redir := combat_state.gaze_graph.redirect_gaze_to_protagonist(target_ally, protagonist_id)
		broke_gaze = bool(redir.get("broke_gaze", false))
		dropped_gaze_target = String(redir.get("old_target", ""))
		verified_via = "BURNED_GAZE_VISUAL_VERIFY"
		state = STATE_EXPOSED
		if event_logger != null and broke_gaze:
			event_logger.record(
				EventLogger.EVT_GAZE_CHANGED,
				target_ally.unit_id,
				{
					"old_target": dropped_gaze_target,
					"new_target": protagonist_id,
					"reason": "MIMIC_VISUAL_VERIFICATION",
				}
			)
	else:
		# Unverified fake shout fools the ally: ally obeys bad command, drops current Gaze,
		# takes minor disruption, and gains MANDATORY_VERIFICATION doubt state.
		fooled = true
		var dropped := combat_state.gaze_graph.drop_gaze(target_ally.unit_id)
		broke_gaze = not dropped.is_empty()
		dropped_gaze_target = dropped[0] if not dropped.is_empty() else ""
		target_ally.add_doubt_state("MANDATORY_VERIFICATION")
		verified_via = "UNVERIFIED_FOOLED"
		if event_logger != null:
			event_logger.record_friction(
				target_ally.unit_id,
				"FOOLED_BY_MIMIC_FAKE_SHOUT",
				{
					"mimic_id": mimic.unit_id,
					"fake_slot_id": fake_slot_id,
					"dropped_gaze_target": dropped_gaze_target,
				}
			)

	if event_logger != null:
		event_logger.record(
			EventLogger.EVT_MIMIC_FAKE_SHOUT,
			mimic.unit_id,
			{
				"mimic_id": mimic.unit_id,
				"target_ally_id": target_ally.unit_id,
				"imitated_unit_id": protagonist_id,
				"fake_slot_id": fake_slot_id,
				"verified_via": verified_via,
				"fooled": fooled,
				"broke_gaze": broke_gaze,
				"dropped_gaze_target": dropped_gaze_target,
				"consumed_passphrase_id": consumed_passphrase_id,
				"state": state,
			}
		)

	return {
		"executed": true,
		"actor_id": mimic.unit_id,
		"action": "ISSUE_FAKE_SHOUT",
		"target_ally_id": target_ally.unit_id,
		"fake_slot_id": fake_slot_id,
		"verified_via": verified_via,
		"fooled": fooled,
		"broke_gaze": broke_gaze,
		"dropped_gaze_target": dropped_gaze_target,
		"consumed_passphrase_id": consumed_passphrase_id,
		"state": state,
	}


func select_standard_action(unit: CombatUnit, living_party: Array[CombatUnit]) -> Dictionary:
	if not unit.is_alive:
		state = STATE_DEFEATED
		return {"actor_id": unit.unit_id, "action": "NONE", "state": state}

	if unit.is_staggered:
		unit.is_staggered = false
		state = STATE_HARVESTING
		return {
			"actor_id": unit.unit_id,
			"action": "RECOVER_STAGGER",
			"target_id": "",
			"damage": 0,
			"state": state,
		}

	if living_party.is_empty():
		return {"actor_id": unit.unit_id, "action": "SPEAKING_TUBE_WHISPER", "target_id": "", "damage": 0, "state": state}

	var target := living_party[0]
	var dmg_res := target.take_damage(5)
	return {
		"actor_id": unit.unit_id,
		"action": "IDENTITY_GRAPPLE",
		"target_id": target.unit_id,
		"damage": int(dmg_res["applied"]),
		"state": state,
	}

class_name CombatUnit
extends RefCounted
## Pure headless combatant state loaded from /data/companions.json or /data/enemies.json.
## Contains zero hardcoded lore or display text.

const TEAM_PARTY := "PARTY"
const TEAM_ENEMY := "ENEMY"

const ARCHETYPE_PARTY := "PARTY"
const ARCHETYPE_SIGHT_SENSITIVE := "SIGHT_SENSITIVE"
const ARCHETYPE_SOUND_SENSITIVE := "SOUND_SENSITIVE"
const ARCHETYPE_TRUST_PREDATOR := "TRUST_PREDATOR"
const ARCHETYPE_AVATAR := "AVATAR"

const LANE_FRONT := "FRONT"
const LANE_MID := "MID"
const LANE_REAR := "REAR"
const LANE_FLANK := "FLANK"

var unit_id: String = ""
var template_id: String = ""
var team: String = TEAM_PARTY
var is_protagonist: bool = false
var archetype: String = ARCHETYPE_PARTY

var max_hp: int = 30
var hp: int = 30
var stagger_threshold: int = 15
var stagger_damage: int = 0
var is_staggered: bool = false
var is_alive: bool = true

var lane: String = LANE_FRONT
var base_gaze_locks: int = 1
var is_blind: bool = false
var is_deaf: bool = false
var ignores_gaze_locks: bool = false
var is_intelligent_observer: bool = false
var has_unobstructed_los_to_protagonist: bool = false

var is_screening_protagonist: bool = false
var guarding: bool = false
var is_solid: bool = true
var ambush_prepped: bool = false

var active_nerve_states: Array[String] = []
var active_doubt_states: Array[String] = []
var traits: Array[String] = []
var silent_ai_profile: Dictionary = {}
var profile_data: Dictionary = {}


static func create_party_member(
	id: String,
	profile: Dictionary = {},
	protagonist: bool = false,
	initial_lane: String = LANE_FRONT
) -> CombatUnit:
	var u := CombatUnit.new()
	u.unit_id = id
	u.template_id = String(profile.get("unit_id", id))
	u.team = TEAM_PARTY
	u.is_protagonist = protagonist
	u.archetype = ARCHETYPE_PARTY
	u.lane = initial_lane
	u.max_hp = int(profile.get("max_hp", 30))
	u.hp = u.max_hp
	u.stagger_threshold = int(profile.get("stagger_threshold", 15))
	u.base_gaze_locks = int(profile.get("base_gaze_locks", 1))
	u.is_blind = bool(profile.get("is_blind", false))
	u.is_deaf = bool(profile.get("is_deaf", false))
	u.profile_data = profile.duplicate(true)

	var ai_prof: Variant = profile.get("silent_ai_profile", {})
	if typeof(ai_prof) == TYPE_DICTIONARY and not ai_prof.is_empty():
		u.silent_ai_profile = ai_prof.duplicate(true)
	else:
		u.silent_ai_profile = {
			"codename": "DEFAULT_SILENT",
			"priority": "HOLD_LANE",
			"secondary": "SELF_PRESERVE",
		}

	for t in profile.get("special_traits", []):
		if typeof(t) == TYPE_DICTIONARY and t.has("trait_id"):
			u.traits.append(String(t["trait_id"]))
	var rb: Variant = profile.get("rule_break", {})
	if typeof(rb) == TYPE_DICTIONARY and rb.has("id"):
		u.traits.append(String(rb["id"]))
	var liab: Variant = profile.get("liability", {})
	if typeof(liab) == TYPE_DICTIONARY and liab.has("id"):
		u.traits.append(String(liab["id"]))

	return u


static func create_enemy(
	id: String,
	profile: Dictionary = {},
	initial_lane: String = LANE_FRONT
) -> CombatUnit:
	var u := CombatUnit.new()
	u.unit_id = id
	u.template_id = String(profile.get("enemy_id", id))
	u.team = TEAM_ENEMY
	u.is_protagonist = false
	u.archetype = String(profile.get("archetype", ARCHETYPE_SIGHT_SENSITIVE))
	u.lane = initial_lane
	u.max_hp = int(profile.get("max_hp", 32))
	u.hp = u.max_hp
	u.stagger_threshold = int(profile.get("stagger_threshold", 14))
	u.is_blind = bool(profile.get("is_blind", false))
	u.ignores_gaze_locks = bool(profile.get("ignores_gaze_locks", u.archetype == ARCHETYPE_SOUND_SENSITIVE))
	u.base_gaze_locks = 0 if u.is_blind else 1
	u.is_intelligent_observer = bool(
		profile.get(
			"is_intelligent_observer",
			u.archetype == ARCHETYPE_TRUST_PREDATOR or u.archetype == ARCHETYPE_AVATAR
		)
	)
	u.has_unobstructed_los_to_protagonist = u.is_intelligent_observer and not u.is_blind
	u.profile_data = profile.duplicate(true)
	return u


func has_trait(trait_id: String) -> bool:
	return traits.has(trait_id)


func has_nerve_state(state_id: String) -> bool:
	return active_nerve_states.has(state_id)


func add_nerve_state(state_id: String) -> void:
	if not active_nerve_states.has(state_id):
		active_nerve_states.append(state_id)


func remove_nerve_state(state_id: String) -> void:
	active_nerve_states.erase(state_id)


func has_doubt_state(state_id: String) -> bool:
	return active_doubt_states.has(state_id)


func add_doubt_state(state_id: String) -> void:
	if not active_doubt_states.has(state_id):
		active_doubt_states.append(state_id)


func remove_doubt_state(state_id: String) -> void:
	active_doubt_states.erase(state_id)


func get_shout_burn_bonus() -> int:
	if has_trait("WHISTLE_CODE"):
		return 2
	if has_trait("CLIPPED_CADENCE"):
		return 1
	return 0


func get_display_name() -> String:
	if profile_data.has("display_name"):
		return String(profile_data["display_name"])
	if profile_data.has("liturgy_title"):
		return String(profile_data["liturgy_title"])
	if profile_data.has("street_name"):
		return String(profile_data["street_name"])
	return unit_id


func get_street_name() -> String:
	if profile_data.has("street_name"):
		return String(profile_data["street_name"])
	return get_display_name()


func take_damage(amount: int) -> Dictionary:
	if not is_alive:
		return {"applied": 0, "hp": 0, "defeated": false, "staggered_now": false}

	var effective := amount
	if guarding:
		effective = maxi(1, int(floor(float(effective) * 0.5)))
	var blocked_unwatched := (
		team == TEAM_ENEMY
		and (archetype == ARCHETYPE_SIGHT_SENSITIVE or archetype == ARCHETYPE_AVATAR)
		and not is_solid
	)
	if blocked_unwatched:
		# Unwatched Sight-Sensitive enemies slip sideways out of solid physics.
		effective = 0

	hp = maxi(0, hp - effective)
	stagger_damage += effective
	var staggered_now := false
	if effective > 0 and stagger_threshold > 0 and stagger_damage >= stagger_threshold and not is_staggered:
		is_staggered = true
		staggered_now = true

	var defeated := false
	if hp == 0:
		is_alive = false
		defeated = true

	return {
		"applied": effective,
		"hp": hp,
		"defeated": defeated,
		"staggered_now": staggered_now,
		"blocked_unwatched": blocked_unwatched,
	}

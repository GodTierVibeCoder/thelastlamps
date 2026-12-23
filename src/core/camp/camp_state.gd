class_name CampState
extends RefCounted
## Pure headless state container for the Phase 5 Blackout Camp 3-Shift OpSec loop.
## Zero Node/UI imports and zero hardcoded narrative prose.

const POSTURE_COLD_CAMP := "COLD_CAMP"
const POSTURE_SHUTTERED_LIGHT := "SHUTTERED_LIGHT"

const ROLE_SLEEP := "SLEEP"
const ROLE_SOLO_WATCH := "SOLO_WATCH"
const ROLE_PAIRED_WATCH := "PAIRED_WATCH"

const MAX_SHIFTS := 3

var district_id: String = "ZONE_0_DRY_SLUICES"
var room_id: String = "ROOM_06_TALLY_BOOTH"
var shifts_remaining: int = MAX_SHIFTS
var shifts_spent: int = 0
var posture: String = POSTURE_COLD_CAMP
var camp_noise: int = 0
var exposure_gained: int = 0
var camp_active: bool = false

var watch_roster: Dictionary = {}        # unit_id -> ROLE_SLEEP | ROLE_SOLO_WATCH | ROLE_PAIRED_WATCH
var sleep_outcomes: Dictionary = {}      # unit_id -> RESTED_SLEEP | LIGHT_DOZE | PAIRED_WATCH | SOLO_WATCH
var pending_debriefs: Array[Dictionary] = []
var resolved_debriefs: Array[Dictionary] = []
var codebook_actions: Array[Dictionary] = []


func reset_for_camp(dist_id: String, r_id: String, party_order: Array[String]) -> void:
	district_id = dist_id
	room_id = r_id
	shifts_remaining = MAX_SHIFTS
	shifts_spent = 0
	posture = POSTURE_COLD_CAMP
	camp_noise = 0
	exposure_gained = 0
	camp_active = true
	watch_roster.clear()
	sleep_outcomes.clear()
	pending_debriefs.clear()
	resolved_debriefs.clear()
	codebook_actions.clear()

	# Default Watch Roster: Protagonist on Solo Watch, companions sleeping.
	for i in range(party_order.size()):
		var uid := party_order[i]
		watch_roster[uid] = ROLE_SOLO_WATCH if i == 0 else ROLE_SLEEP


func to_schema_dict() -> Dictionary:
	return {
		"district_id": district_id,
		"room_id": room_id,
		"shifts_remaining": shifts_remaining,
		"shifts_spent": shifts_spent,
		"posture": posture,
		"camp_noise": camp_noise,
		"exposure_gained": exposure_gained,
		"watch_roster": watch_roster.duplicate(true),
		"sleep_outcomes": sleep_outcomes.duplicate(true),
		"pending_debriefs_count": pending_debriefs.size(),
		"resolved_debriefs_count": resolved_debriefs.size(),
	}

class_name CampCodebookSlotRow
extends Panel
## Drop-target row for a Codebook slot inside BlackoutCampScene.
## Accepts CampPortraitToken drags to execute Hand Over the Pencil (Authorship).

signal author_dropped(slot_id: String, author_unit_id: String)

var slot_id: String = ""


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	return typeof(data) == TYPE_DICTIONARY and String(data.get("type", "")) == "CAMP_AUTHOR_PORTRAIT"


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	if _can_drop_data(Vector2.ZERO, data):
		author_dropped.emit(slot_id, String(data["unit_id"]))

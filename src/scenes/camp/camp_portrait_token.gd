class_name CampPortraitToken
extends Button
## Draggable companion portrait badge inside the Blackout Camp Watch Roster.
## Drag onto any Codebook slot row to execute Hand Over the Pencil (Authorship).

signal token_selected(unit_id: String)

var unit_id: String = ""


func _ready() -> void:
	pressed.connect(func() -> void: token_selected.emit(unit_id))


func _get_drag_data(_at_position: Vector2) -> Variant:
	if unit_id.is_empty():
		return null
	var preview := Label.new()
	preview.text = "[PEN: %s]" % text
	set_drag_preview(preview)
	return {"type": "CAMP_AUTHOR_PORTRAIT", "unit_id": unit_id}

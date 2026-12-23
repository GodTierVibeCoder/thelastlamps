class_name AsepriteSpriteFrames
extends RefCounted
## Builds a Godot SpriteFrames Resource from a parsed AsepriteSheet and Texture2D.
## Uses pure Resource objects (SpriteFrames + AtlasTexture) with zero Node dependencies.


static func build(sheet: AsepriteSheet, texture: Texture2D, default_loop: bool = true) -> SpriteFrames:
	var sf := SpriteFrames.new()
	if sheet == null or not sheet.is_loaded or texture == null:
		return sf

	if sf.has_animation("default"):
		sf.remove_animation("default")

	var tag_names := sheet.get_tag_names()
	if tag_names.is_empty():
		_add_animation_frames(sf, "default", sheet.frames, texture, default_loop)
		return sf

	for tag_name in tag_names:
		var tag_frames := sheet.get_tag_frames(tag_name)
		_add_animation_frames(sf, tag_name, tag_frames, texture, default_loop)

	return sf


static func _add_animation_frames(
	sf: SpriteFrames,
	anim_name: String,
	frame_list: Array[Dictionary],
	texture: Texture2D,
	loop: bool
) -> void:
	if frame_list.is_empty():
		return
	sf.add_animation(anim_name)
	sf.set_animation_loop(anim_name, loop)
	# Base speed 10 FPS (100 ms per duration unit); each frame scales relative to 100 ms.
	sf.set_animation_speed(anim_name, 10.0)
	for f in frame_list:
		var atlas := AtlasTexture.new()
		atlas.atlas = texture
		atlas.region = Rect2(f["rect"])
		var duration_units := maxf(0.1, float(int(f.get("duration_ms", 100))) / 100.0)
		sf.add_frame(anim_name, atlas, duration_units)

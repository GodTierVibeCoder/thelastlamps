shader_type canvas_item;
// Optical Focus / Defocus & Chromatic Smear shader for Sight-Sensitive enemies.
// focus_amount = 1.0 -> crisp nearest-neighbor pixel art (WATCHED / solidified).
// focus_amount = 0.0 -> blurred double-exposed dark shadow smear (UNWATCHED / slipping).
// preview_blur > 0.0 -> live hover preview showing an enemy beginning to slip out of focus.

uniform float focus_amount : hint_range(0.0, 1.0) = 1.0;
uniform float preview_blur : hint_range(0.0, 1.0) = 0.0;
uniform float time_sec = 0.0;
uniform vec4 afterimage_tint : source_color = vec4(0.95, 0.16, 0.22, 0.78);
uniform vec4 shadow_tint : source_color = vec4(0.11, 0.10, 0.16, 1.0);

void fragment() {
	float defocus = clamp(max(1.0 - focus_amount, preview_blur * 0.78), 0.0, 1.0);
	vec4 base = texture(TEXTURE, UV);

	if (defocus < 0.02) {
		COLOR = base * COLOR;
	} else {
		// Unstable horizontal reality-slip shear bands when unwatched.
		float band = floor(UV.y * 22.0);
		float shear = sin(band * 2.1 + time_sec * 6.0) * 0.028 * defocus;
		vec2 jitter_uv = UV + vec2(shear, 0.0);

		// Wide multi-tap optical defocus blur (scaled to texture pixel size so atlas frames stay clean).
		vec2 px = TEXTURE_PIXEL_SIZE * (2.6 * defocus);
		vec4 accum = texture(TEXTURE, jitter_uv) * 0.20;
		accum += texture(TEXTURE, jitter_uv + vec2(px.x, 0.0)) * 0.12;
		accum += texture(TEXTURE, jitter_uv - vec2(px.x, 0.0)) * 0.12;
		accum += texture(TEXTURE, jitter_uv + vec2(0.0, px.y)) * 0.10;
		accum += texture(TEXTURE, jitter_uv - vec2(0.0, px.y)) * 0.10;
		accum += texture(TEXTURE, jitter_uv + vec2(px.x * 2.2, px.y * 0.8)) * 0.09;
		accum += texture(TEXTURE, jitter_uv - vec2(px.x * 2.2, px.y * 0.8)) * 0.09;
		accum += texture(TEXTURE, jitter_uv + vec2(px.x * 3.2, -px.y)) * 0.09;
		accum += texture(TEXTURE, jitter_uv - vec2(px.x * 3.2, -px.y)) * 0.09;

		// Separated crimson double-exposure ghost drifting sideways out of phase.
		vec2 ghost_off = vec2(TEXTURE_PIXEL_SIZE.x * (4.5 + 1.5 * sin(time_sec * 4.2)) * defocus, 0.0);
		vec4 ghost_l = texture(TEXTURE, UV + ghost_off);
		vec4 ghost_r = texture(TEXTURE, UV - ghost_off * 0.8);
		float ghost_a = max(ghost_l.a, ghost_r.a) * afterimage_tint.a * defocus;

		// Fade defocused body into dark shadow smear while remaining softly visible & clickable.
		vec3 dark_body = mix(accum.rgb, shadow_tint.rgb * (0.35 + 0.65 * accum.rgb), defocus * 0.84);
		float body_alpha = accum.a * mix(1.0, 0.42, defocus);

		vec3 final_rgb = mix(dark_body, afterimage_tint.rgb, clamp(ghost_a * 0.78, 0.0, 0.70));
		float final_a = max(body_alpha, ghost_a * 0.56);
		COLOR = vec4(final_rgb, final_a) * COLOR;
	}
}

shader_type canvas_item;
// Compatibility-safe (GLES3 / Mobile / Desktop) unified pixel character shader.
// Provides: uniform 1px outer pixel outline clipped to region_uv_bounds
// (prevents atlas cell bleeding!), flip-aware directional Rim Light,
// hit-flash overlay, and passive/buff aura tint.

uniform vec4 outline_color : source_color = vec4(0.06, 0.05, 0.11, 1.0);
uniform float outline_width : hint_range(0.0, 2.0) = 1.0;
uniform vec4 region_uv_bounds = vec4(0.0, 0.0, 1.0, 1.0);

uniform vec4 rim_color : source_color = vec4(0.48, 0.43, 1.0, 1.0);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.42;
uniform vec2 rim_dir = vec2(0.0, -1.0);

uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;

uniform vec4 aura_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float aura_strength : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec4 base = texture(TEXTURE, UV);
	vec2 px = TEXTURE_PIXEL_SIZE * outline_width;

	if (base.a < 0.1) {
		float neighbor_a = 0.0;
		vec2 uv_r = UV + vec2(px.x, 0.0);
		if (uv_r.x >= region_uv_bounds.x && uv_r.x <= region_uv_bounds.z && uv_r.y >= region_uv_bounds.y && uv_r.y <= region_uv_bounds.w) {
			neighbor_a = max(neighbor_a, texture(TEXTURE, uv_r).a);
		}
		vec2 uv_l = UV - vec2(px.x, 0.0);
		if (uv_l.x >= region_uv_bounds.x && uv_l.x <= region_uv_bounds.z && uv_l.y >= region_uv_bounds.y && uv_l.y <= region_uv_bounds.w) {
			neighbor_a = max(neighbor_a, texture(TEXTURE, uv_l).a);
		}
		vec2 uv_d = UV + vec2(0.0, px.y);
		if (uv_d.x >= region_uv_bounds.x && uv_d.x <= region_uv_bounds.z && uv_d.y >= region_uv_bounds.y && uv_d.y <= region_uv_bounds.w) {
			neighbor_a = max(neighbor_a, texture(TEXTURE, uv_d).a);
		}
		vec2 uv_u = UV - vec2(0.0, px.y);
		if (uv_u.x >= region_uv_bounds.x && uv_u.x <= region_uv_bounds.z && uv_u.y >= region_uv_bounds.y && uv_u.y <= region_uv_bounds.w) {
			neighbor_a = max(neighbor_a, texture(TEXTURE, uv_u).a);
		}
		if (neighbor_a > 0.5) {
			vec3 edge_col = mix(outline_color.rgb, aura_color.rgb, aura_strength * 0.75);
			COLOR = vec4(edge_col, 1.0);
		} else {
			COLOR = vec4(0.0);
		}
	} else {
		vec3 col = base.rgb;
		vec2 rim_uv = UV + normalize(rim_dir + vec2(0.0001, 0.0)) * TEXTURE_PIXEL_SIZE * 1.4;
		float rim_neighbor_a = 0.0;
		if (rim_uv.x >= region_uv_bounds.x && rim_uv.x <= region_uv_bounds.z && rim_uv.y >= region_uv_bounds.y && rim_uv.y <= region_uv_bounds.w) {
			rim_neighbor_a = texture(TEXTURE, rim_uv).a;
		}
		float rim_mask = step(rim_neighbor_a, 0.2);
		col = mix(col, rim_color.rgb, rim_mask * rim_strength);

		col = mix(col, aura_color.rgb, aura_strength * 0.28);
		col = mix(col, flash_color.rgb, flash_amount);
		COLOR = vec4(col, base.a);
	}
}

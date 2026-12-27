shader_type canvas_item;
render_mode blend_add;
// Compatibility-safe (GLES3 / Mobile / Desktop) pixel dissolve shader with black_cut filter.
// Ideal for black-background Hi-Bit VFX sprites (yellow_talisman, talisman_fly, bagua_disc, cinnabar_seal).

uniform float dissolve_amount : hint_range(0.0, 1.0) = 0.0;
uniform float pixel_size : hint_range(1.0, 8.0) = 2.0;
uniform float black_cut : hint_range(0.0, 0.4) = 0.08;
uniform float edge_width : hint_range(0.01, 0.35) = 0.14;
uniform vec4 burn_color : source_color = vec4(1.0, 0.56, 0.14, 1.0);
uniform float tint_alpha : hint_range(0.0, 1.0) = 1.0;

float hash21(vec2 p) {
	vec2 q = fract(p * vec2(123.34, 456.21));
	q += dot(q, q + 45.32);
	return fract(q.x * q.y);
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float luma = max(tex.r, max(tex.g, tex.b));
	if (luma < black_cut || tex.a < 0.05) {
		COLOR = vec4(0.0);
	} else {
		// Soften near-black floor cleanly for seamless additive compositing
		float bg_mask = smoothstep(black_cut, black_cut + 0.08, luma);
		vec2 grid = floor(UV / (TEXTURE_PIXEL_SIZE * max(1.0, pixel_size)));
		float n = hash21(grid);

		if (dissolve_amount >= 0.999 || n < dissolve_amount) {
			COLOR = vec4(0.0);
		} else {
			float edge = 1.0 - smoothstep(dissolve_amount, dissolve_amount + edge_width, n);
			// Only show fiery burn edge while actively dissolving
			float burn_active = step(0.01, dissolve_amount);
			vec3 col = mix(tex.rgb, burn_color.rgb * 1.45, edge * burn_active);
			float a = bg_mask * tint_alpha * tex.a * (1.0 + edge * burn_active * 0.5);
			COLOR = vec4(col * a, a);
		}
	}
}

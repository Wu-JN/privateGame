shader_type canvas_item;
render_mode blend_add;
// Compatibility-safe expanding pixel-stepped radial shockwave ring shader.

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float ring_thickness : hint_range(0.02, 0.35) = 0.14;
uniform vec4 ring_color : source_color = vec4(1.0, 0.38, 0.18, 1.0);
uniform float pixel_steps : hint_range(12.0, 96.0) = 48.0;

void fragment() {
	vec2 q_uv = (floor(UV * pixel_steps) + 0.5) / pixel_steps;
	vec2 d = (q_uv - vec2(0.5)) * 2.0;
	// Slight perspective squash for horizontal fighting arena ground rings
	float dist = length(vec2(d.x, d.y * 1.0));
	float r_out = progress;
	float r_in = max(0.0, r_out - ring_thickness * (1.0 - progress * 0.55));
	float ring = smoothstep(r_in, r_in + 0.03, dist) * (1.0 - smoothstep(r_out - 0.03, r_out, dist));
	float fade = 1.0 - progress;
	vec3 col = mix(ring_color.rgb, vec3(1.0, 0.96, 0.78), smoothstep(0.45, 0.95, ring) * 0.65);
	float alpha = ring * fade * ring_color.a;
	COLOR = vec4(col * alpha, alpha);
}

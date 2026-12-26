shader_type canvas_item;

// Full-bleed pointy-top hexagon SDF shader with continuous world-space ground/fog tiling
// and seamless edge transitions between adjacent revealed/cleared hexes (GL Compatibility safe).

uniform sampler2D base_ground_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D fog_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D tile_tex : filter_linear_mipmap;

uniform bool has_base_ground = false;
uniform bool has_fog_tex = false;
uniform bool has_tile_tex = false;

uniform vec2 tile_world_offset = vec2(0.0, 0.0);
uniform vec2 tile_pixel_size = vec2(128.0, 148.0);
uniform float board_uv_scale = 0.0022;

// 0 = HIDDEN, 1 = REVEALED, 2 = CLEARED
uniform int tile_state = 0;
// 6-bit mask matching HexMath dirs: 0=E, 1=NE, 2=NW, 3=W, 4=SW, 5=SE
uniform int neighbor_revealed_mask = 0;

uniform float edge_feather = 0.22;
uniform float is_hovered = 0.0;
uniform float is_selected = 0.0;
uniform float time_sec = 0.0;
uniform vec4 state_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 fallback_ground_color : source_color = vec4(0.137, 0.204, 0.290, 1.0);
uniform vec4 fallback_fog_color : source_color = vec4(0.055, 0.110, 0.184, 1.0);

const float SQRT3 = 1.7320508;
const float APOTHEM = 0.8660254;

float pointy_hex_sdf(vec2 p, float apothem) {
	vec2 q = abs(p);
	float d = max(q.x, q.x * 0.5 + q.y * APOTHEM);
	return d - apothem;
}

bool is_dir_open(int mask, int idx) {
	float bit = mod(floor(float(mask) / pow(2.0, float(idx))), 2.0);
	return bit > 0.5;
}

void fragment() {
	// Map UV [0..1] inside exact pointy-top hex bounding box (SQRT3*R, 2*R) to hex space where apothem = 0.866
	vec2 p = vec2((UV.x - 0.5) * SQRT3, (UV.y - 0.5) * 2.0);
	float sdf = pointy_hex_sdf(p, APOTHEM);

	// Anti-aliased full-bleed hex mask (zero rectangular corners)
	float aa = max(fwidth(sdf), 0.006);
	float alpha = 1.0 - smoothstep(-aa, aa, sdf);
	if (alpha <= 0.001) {
		discard;
	}

	vec2 world_uv = (tile_world_offset + (UV * tile_pixel_size)) * board_uv_scale;
	vec3 ground_col = has_base_ground ? texture(base_ground_tex, world_uv).rgb : fallback_ground_color.rgb;
	vec3 fog_col = has_fog_tex ? texture(fog_tex, world_uv).rgb : fallback_fog_color.rgb;

	vec3 final_rgb = ground_col;
	if (tile_state == 0) {
		// Continuous seamless radar fog veil across unexplored hexes
		float scan = 0.03 * sin(world_uv.y * 42.0 - time_sec * 1.4);
		final_rgb = fog_col + vec3(0.0, 0.06, 0.10) * max(0.0, scan);
		// Subtle dark hex seam between fogged tiles
		float inner_groove = smoothstep(-0.045, 0.0, sdf);
		final_rgb = mix(final_rgb, final_rgb * 0.68, inner_groove * 0.35);
	} else {
		// Pointy-top hex bounding box is (SQRT3*R, 2*R) = 0.866:1, so compress U around center to keep 1:1 textures unstretched
		vec2 tile_uv = vec2((UV.x - 0.5) * (SQRT3 * 0.5) + 0.5, UV.y);
		vec3 tile_rgb = has_tile_tex ? texture(tile_tex, tile_uv).rgb : (ground_col * state_tint.rgb);
		if (tile_state == 2) {
			tile_rgb = mix(tile_rgb, ground_col * vec3(0.92, 1.06, 0.96), 0.30);
		} else {
			tile_rgb *= state_tint.rgb;
		}

		// Seamless edge feather toward each of the 6 neighboring edges
		vec2 normals[6];
		normals[0] = vec2(1.0, 0.0);         // E
		normals[1] = vec2(0.5, -APOTHEM);    // NE
		normals[2] = vec2(-0.5, -APOTHEM);   // NW
		normals[3] = vec2(-1.0, 0.0);        // W
		normals[4] = vec2(-0.5, APOTHEM);    // SW
		normals[5] = vec2(0.5, APOTHEM);     // SE

		float open_blend = 0.0;
		float frontier_glow = 0.0;
		for (int i = 0; i < 6; i++) {
			float edge_dist = APOTHEM - dot(p, normals[i]);
			float band = 1.0 - smoothstep(0.0, edge_feather, edge_dist);
			if (is_dir_open(neighbor_revealed_mask, i)) {
				open_blend = max(open_blend, band);
			} else {
				float rim = 1.0 - smoothstep(0.0, 0.055, edge_dist);
				frontier_glow = max(frontier_glow, rim);
			}
		}

		// Blend outer edge into seamless shared ground texture where neighbors are revealed/cleared
		final_rgb = mix(tile_rgb, ground_col, open_blend * 0.72);

		// Crisp cyan frontier shimmer along fogged/boundary edges
		float pulse = 0.65 + 0.35 * sin(time_sec * 2.6);
		final_rgb = mix(final_rgb, vec3(0.0, 0.831, 1.0), frontier_glow * (0.42 * pulse));
	}

	// Crisp hover / selection rim highlights drawn directly in hex SDF space
	float border_mask = smoothstep(-0.085, -0.025, sdf) * (1.0 - smoothstep(-0.01, 0.015, sdf));
	if (is_selected > 0.5) {
		float sel_band = smoothstep(-0.095, -0.02, sdf);
		final_rgb = mix(final_rgb, vec3(1.0, 0.84, 0.35), sel_band * 0.92);
	} else if (is_hovered > 0.5 && tile_state == 1) {
		float hov_band = smoothstep(-0.085, -0.02, sdf);
		final_rgb = mix(final_rgb, vec3(0.0, 0.92, 1.0), hov_band * 0.85);
		final_rgb += vec3(0.05, 0.10, 0.14) * border_mask;
	}

	COLOR = vec4(final_rgb, alpha);
}

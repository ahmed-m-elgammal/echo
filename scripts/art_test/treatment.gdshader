shader_type canvas_item;
render_mode unshaded;
// One treatment pass over the whole corner. The geometry is identical in all
// three looks; only this shader changes, plus a rebuilt palette at night.
// Built-ins like TEXTURE are only readable inside fragment(), so every sample
// is written inline here.

uniform int treatment : hint_range(0, 2) = 0;
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform float grain : hint_range(0.0, 0.3) = 0.075;
uniform float edge_strength : hint_range(0.0, 1.0) = 0.45;
uniform float softness : hint_range(0.5, 4.0) = 2.4;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float lum(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

void fragment() {
	vec2 uv = UV;
	vec2 px = TEXTURE_PIXEL_SIZE;
	vec2 size = 1.0 / px;
	vec3 col = texture(TEXTURE, uv).rgb;

	if (treatment == 0) {
		// flat vector: crisp, only a half-texel resolve so hard edges do not
		// stair-step at phone size.
		vec2 q = px * 0.5;
		col = (col * 2.0
			+ texture(TEXTURE, uv + vec2(q.x, 0.0)).rgb
			+ texture(TEXTURE, uv - vec2(q.x, 0.0)).rgb
			+ texture(TEXTURE, uv + vec2(0.0, q.y)).rgb
			+ texture(TEXTURE, uv - vec2(0.0, q.y)).rgb) / 6.0;
	} else if (treatment == 1) {
		// paper: each colour boundary is a cut edge, every piece drops a soft
		// shadow down-right onto what sits behind it, and the whole sheet has
		// fibre grain.
		float l0 = lum(col);
		float lx = lum(texture(TEXTURE, uv + vec2(px.x * 1.6, 0.0)).rgb) - lum(texture(TEXTURE, uv - vec2(px.x * 1.6, 0.0)).rgb);
		float ly = lum(texture(TEXTURE, uv + vec2(0.0, px.y * 1.6)).rgb) - lum(texture(TEXTURE, uv - vec2(0.0, px.y * 1.6)).rgb);
		vec2 g = vec2(lx, ly);
		float e = clamp(length(g) * 2.2, 0.0, 1.0);
		vec2 dir = g / max(length(g), 0.0001);
		float away = clamp(dot(dir, normalize(vec2(-0.45, 0.89))), 0.0, 1.0);
		col *= 1.0 - edge_strength * e * away;
		col += vec3(0.10, 0.09, 0.06) * e * (1.0 - away);
		// cast shadow of the piece in front onto the piece behind it
		vec2 lo = normalize(vec2(0.34, 0.94)) * px * 4.5;
		float lmax = max(max(lum(texture(TEXTURE, uv + lo).rgb), lum(texture(TEXTURE, uv + lo * 1.7).rgb)),
			lum(texture(TEXTURE, uv + lo * 2.5).rgb));
		float band = clamp((lmax - l0) * 2.6, 0.0, 1.0);
		col *= 1.0 - 0.30 * band;
		float n = hash21(uv * size * 0.5);
		float fibre = hash21(vec2(uv.x * 24.0, uv.y * 620.0));
		col *= 1.0 - grain + grain * (1.55 * n + 0.22);
		col *= 0.975 + 0.05 * fibre;
		col *= 0.985 + 0.03 * l0;
	} else {
		// clay: soft blur, rounded shading read off the blurred gradient, and
		// a matte surface so nothing reads glossy.
		vec2 sp = px * softness;
		vec3 acc = vec3(0.0);
		float wsum = 0.0;
		for (int i = -2; i <= 2; i++) {
			for (int j = -2; j <= 2; j++) {
				float w = exp(-float(i * i + j * j) * 0.34);
				acc += texture(TEXTURE, uv + vec2(float(i), float(j)) * sp).rgb * w;
				wsum += w;
			}
		}
		col = acc / wsum;
		float lx = lum(texture(TEXTURE, uv + vec2(sp.x * 1.8, 0.0)).rgb) - lum(texture(TEXTURE, uv - vec2(sp.x * 1.8, 0.0)).rgb);
		float ly = lum(texture(TEXTURE, uv + vec2(0.0, sp.y * 1.8)).rgb) - lum(texture(TEXTURE, uv - vec2(0.0, sp.y * 1.8)).rgb);
		float e = clamp(length(vec2(lx, ly)) * 1.7, 0.0, 1.0);
		float lit = clamp(dot(normalize(vec2(lx, ly) + vec2(0.0001)), normalize(vec2(-0.45, 0.89))), 0.0, 1.0);
		col *= 1.0 - 0.30 * e * lit;
		col *= 1.0 + 0.07 * e * (1.0 - lit);
		float bump = hash21(uv * size * 0.22);
		col *= 0.955 + 0.08 * bump;
		col = mix(vec3(lum(col)), col, 0.9);
		col *= vec3(1.03, 1.0, 0.96);
	}

	// late afternoon grade
	col = clamp(col * vec3(1.04, 1.0, 0.93), 0.0, 1.0);
	col = mix(col, col * col * (3.0 - 2.0 * col), 0.12);

	if (night > 0.001) {
		float l = lum(col);
		vec3 cool = col * vec3(0.34, 0.43, 0.72) + vec3(0.01, 0.015, 0.05);
		vec3 warm = col * vec3(1.04, 0.88, 0.64) + vec3(0.03, 0.02, 0.0);
		col = mix(col, mix(cool, warm, smoothstep(0.60, 0.96, l)), night);
	}
	// gentle vignette so the corner sits in the frame
	vec2 d = (uv - vec2(0.5, 0.55)) * vec2(1.05, 1.0);
	col *= 1.0 - 0.22 * smoothstep(0.35, 0.95, length(d) * 1.6);
	COLOR = vec4(col, 1.0);
}

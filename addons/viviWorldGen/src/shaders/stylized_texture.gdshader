shader_type canvas_item;

//soft value noise in map space to break up the flat stylized cells
//uv comes in as tuned pixels, so the noise scales with the map

uniform float texture_strength : hint_range(0.0, 0.5) = 0.09;
uniform float texture_scale : hint_range(0.001, 0.5) = 0.05;

varying vec2 map_position;

void vertex() {
	map_position = UV;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

void fragment() {
	//two octaves, the second one finer and fainter
	float n = value_noise(map_position * texture_scale) * 0.65 + value_noise(map_position * texture_scale * 2.7) * 0.35;
	COLOR.rgb *= 1.0 + (n - 0.5) * 2.0 * texture_strength;
}

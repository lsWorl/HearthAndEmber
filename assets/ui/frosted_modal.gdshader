shader_type canvas_item;
render_mode unshaded;

uniform sampler2D backdrop : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(0.065, 0.043, 0.055, 0.66);
uniform float blur_level : hint_range(0.0, 5.0) = 2.25;

void fragment() {
	vec3 softened = textureLod(backdrop, SCREEN_UV, blur_level).rgb;
	float edge = smoothstep(0.22, 0.72, length(UV - vec2(0.5)));
	COLOR = vec4(mix(softened, tint.rgb, clamp(tint.a + edge * 0.09, 0.0, 1.0)), 1.0);
}

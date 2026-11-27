shader_type canvas_item;

// GPU 逐帧单位动画：每个部件每帧 stride 个 RGBA32F 像元。
//   t0 = (m11, m21, tx, visible)
//   t1 = (m12, m22, ty, 0)
//   t2 = (u0, v0, u1, v1)
//   t3 = (r, g, b, a) 该帧 modulate，仅 stride >= 4
// 顶点属性：CUSTOM0.r = part，CUSTOM1.xy = 部件基准像素尺寸。
// 实例：INSTANCE_CUSTOM.x = 帧号，.yzw = 运行时 tint（受击闪白 / 冰冻变蓝）。
uniform sampler2D anim_tex : filter_nearest, repeat_disable;
uniform vec2 tex_size = vec2(512.0, 1024.0);
uniform int stride = 4;

varying vec4 v_tint;

void vertex() {
	int part = int(CUSTOM0.r + 0.5);
	vec2 base_px = CUSTOM1.xy;
	float frame = INSTANCE_CUSTOM.x;
	vec2 tsz = vec2(textureSize(anim_tex, 0));
	float x0 = (float(part * stride) + 0.5) / tsz.x;
	float y = (frame + 0.5) / tsz.y;
	vec4 t0 = textureLod(anim_tex, vec2(x0, y), 0.0);
	vec4 t1 = textureLod(anim_tex, vec2(x0 + 1.0 / tsz.x, y), 0.0);
	vec4 t2 = textureLod(anim_tex, vec2(x0 + 2.0 / tsz.x, y), 0.0);
	v_tint = vec4(1.0);
	if (stride > 3) {
		v_tint = textureLod(anim_tex, vec2(x0 + 3.0 / tsz.x, y), 0.0);
	}
	v_tint *= vec4(INSTANCE_CUSTOM.y, INSTANCE_CUSTOM.z, INSTANCE_CUSTOM.w, 1.0);

	mat2 m = mat2(vec2(t0.x, t0.y), vec2(t1.x, t1.y));
	vec2 uv_px = vec2(abs(t2.z - t2.x), abs(t2.w - t2.y)) * tex_size;
	vec2 p = m * (VERTEX * (uv_px / base_px)) + vec2(t0.z, t1.z);
	if (t0.w < 0.5) {
		p = vec2(0.0);
	}
	VERTEX = p;
	UV = vec2(t2.x, t2.y) + UV * vec2(abs(t2.z - t2.x), abs(t2.w - t2.y));
}

void fragment() {
	COLOR = texture(TEXTURE, UV) * v_tint;
}

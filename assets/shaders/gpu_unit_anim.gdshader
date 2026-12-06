shader_type canvas_item;

// GPU 逐帧单位动画：每个部件每帧 stride 个 RGBA32F 像元。
//   t0 = (m11, m21, tx, visible)
//   t1 = (m12, m22, ty, 0)
//   t2 = (u0, v0, u1, v1)
//   t3 = (r, g, b, a) 该帧 modulate，仅 stride >= 4
// 顶点属性：CUSTOM0.r = part，CUSTOM1.xy = 部件基准像素尺寸，
//           CUSTOM1.zw = 该副本的适用帧区间（起, 止；相等 = 全帧有效）。
//
// 实例：INSTANCE_CUSTOM.x = **浮点帧位置**（整数部分 = 当前帧，小数部分 = 到下一帧的
// 插值权重）；.yzw = 运行时 tint（受击闪白 / 冰冻变蓝）。
//
// **姿态插值（M9，对齐参考实现的 CurrentPoseIndex / NextPoseIndex / Blend）**：
// 烘焙数据是 30 fps，逻辑 30 Hz，而渲染可能 60–144 fps —— 不做插值时每个动画帧会被
// 重复 2–4 次，快速动作（啃食、抬手）看起来一顿一顿。
// 这里用帧号的**小数部分**当 blend，在两帧之间线性插值，代价是采样次数翻倍。
//
// 三条必须硬切、不能 mix 的量（否则画面会花）：
//   1. **UV**（t2）：相邻帧的部件可能指向不同图块，插值会采样到别的图。
//   2. **visible**（t0.w / t1.w）：插出 0.5 会让 `if (t0.w < 0.5)` 变成"半透明"，
//      正确做法是取当前帧的值。
//   3. **逐帧 modulate**（t3）：颜色插值没有意义，取当前帧。
// 只有部件矩阵（t0.xyz / t1.xyz）参与插值 —— 它们主要是平移 + 缩放，线性近似够用。
uniform sampler2D anim_tex : filter_nearest, repeat_disable;
uniform vec2 tex_size = vec2(512.0, 1024.0);
uniform int stride = 4;

varying vec4 v_tint;

// 采样某个部件的某一行（part 列、y 行）的第 k 个 texel。
vec4 fetch(int part, int k, float y, vec2 tsz) {
	float x = (float(part * stride + k) + 0.5) / tsz.x;
	return textureLod(anim_tex, vec2(x, y), 0.0);
}

void vertex() {
	int part = int(CUSTOM0.r + 0.5);
	vec2 base_px = CUSTOM1.xy;
	vec2 tsz = vec2(textureSize(anim_tex, 0));

	// 浮点帧 -> 当前帧 / 下一帧 / 权重
	float ff = INSTANCE_CUSTOM.x;
	float fa = floor(ff);
	float blend = ff - fa;
	float fb = fa + 1.0;
	float ya = (fa + 0.5) / tsz.y;
	float yb = (fb + 0.5) / tsz.y;

	vec4 t0a = fetch(part, 0, ya, tsz);
	vec4 t1a = fetch(part, 1, ya, tsz);
	vec4 t0b = fetch(part, 0, yb, tsz);
	vec4 t1b = fetch(part, 1, yb, tsz);
	// **两帧可见性不同时硬切到当前帧**（blend=0）。
	// 隐藏帧在纹理里是 `t0 = (0,0,0,0)`（零尺寸 + visible=0）。如果让它参与 `mix`，
	// 部件会在显隐边界那一两帧里"缩小并滑向单位原点"——实测表现：僵尸手臂/脚、
	// 坚果眼皮、巨人绳子在眨眼/换姿势时飞走或消失（2026-11-29 用户报的 bug）。
	float vb = (abs(t0a.w - t0b.w) < 0.5) ? blend : 0.0;
	// 矩阵参与插值；visible 取当前帧（硬切）。
	vec4 t0 = vec4(mix(t0a.xyz, t0b.xyz, vb), t0a.w);
	vec4 t1 = vec4(mix(t1a.xyz, t1b.xyz, vb), t1a.w);
	// UV 与逐帧颜色硬切。
	vec4 t2 = fetch(part, 2, ya, tsz);
	v_tint = vec4(1.0);
	if (stride > 3) {
		v_tint = fetch(part, 3, ya, tsz);
	}
	v_tint *= vec4(INSTANCE_CUSTOM.y, INSTANCE_CUSTOM.z, INSTANCE_CUSTOM.w, 1.0);

	mat2 m = mat2(vec2(t0.x, t0.y), vec2(t1.x, t1.y));
	vec2 uv_px = vec2(abs(t2.z - t2.x), abs(t2.w - t2.y)) * tex_size;
	vec2 p = m * (VERTEX * (uv_px / base_px)) + vec2(t0.z, t1.z);
	if (t0.w < 0.5) {
		p = vec2(0.0);
	}
	// **一条序列装下多个状态的绘制顺序**（`state_orders` 类型，见 `_merge_state_orders`）：
	// CUSTOM1.zw = (起始绝对帧号, 结束绝对帧号)，同一部件在序列里可以出现多次、每次带一段
	// 只在自己状态里生效的区间。当前帧不在区间内 → 压成零面积（等价于不画）。
	// 普通类型不写这段 → (0,0) → 恒通过（跨类型共用同一个 shader）。
	vec2 fr = CUSTOM1.zw;
	if (fr.x != fr.y && (fa < fr.x || fa >= fr.y)) {
		p = vec2(0.0);
	}
	VERTEX = p;
	UV = vec2(t2.x, t2.y) + UV * vec2(abs(t2.z - t2.x), abs(t2.w - t2.y));
}

void fragment() {
	// COLOR 进来是引擎算好的 CanvasItem modulate × MultiMesh instance color。
	// **只取 alpha**：普通槽位没开 use_colors 时 instance color 的 RGB 可能是黑的，
	// 把整个 COLOR 乘进去会把所有单位压暗（实测整只发黑）。颜色仍按原来的
	// texture × v_tint 算，虚影半透明只用 instance color 的 alpha 这一路。
	float incoming_alpha = COLOR.a;
	COLOR = texture(TEXTURE, UV) * v_tint;
	COLOR.a *= incoming_alpha;
}

extends RefCounted

## **全局调参表**：跨单位共享的玩法数值（阳光经济 / 掉落碎片 / 场外规则）。
##
## 只有一条（`id = &"default"`）。**所有数字写在这里**，组件和脚本不许再各写一份：
##   - 单位自己的数值在各自域的表里（plants_all / zombies_all / projectiles_all / ...）；
##   - 这里放"所有单位共用"的那部分。
##
## 改完直接 `.\tools\dev.ps1 validate`，校验器会检查取值是否合法。

const ROWS := [
	{
		"id": &"default",
		"name": "默认调参",

		# —— 音频槽位：只填注册表的语义 id，不写路径 / 不写播放参数 ——
		# 开场三段字幕的槽位（按字幕 index 取）。
		"intro_sfx": [&"ready", &"ready", &"ready2"],
		"menu_music": &"menu",
		"world_map_music": &"world_map",
		# UI 音效：只填 sfx_all.gd 的键名，触发时机仍由各业务脚本决定。
		"start_game_sfx": &"start_game",
		"speed_on_sfx": &"speed",
		"speed_off_sfx": &"cancel_speed",
		"shovel_pick_sfx": &"pick_up_shovel",
		"card_on_sfx": &"card_on",
		"card_off_sfx": &"card_off",
		"card_fail_sfx": &"card_fail",
		"sun_collect_sfx": &"sun_collect",

		# —— 阳光经济 ——
		"sun_value": 50,          # PvZ2 同人的阳光基数（不是 PvZ1 的 25）
		"sun_lifetime": 8.0,
		"sun_fade_time": 0.6,
		"sun_fly_duration": 0.45,

		# —— 天降阳光（只决定掉什么；一颗值多少由阳光自己取 sun_value）——
		"sun_rain_interval": 9.0,
		"sun_rain_fall_speed": 400.0,
		"sun_rain_spawn_y": -840.0,
		"sun_rain_margin": 60.0,

		# —— 阳光演出 ——
		"sun_pop_height": 130.0,
		"sun_pop_duration": 0.7,
		"sun_scatter": 60.0,

		# —— 掉落碎片 ——
		"drop_gravity": 2600.0,
		"drop_bounce": 0.45,
		"drop_friction": 0.72,
		"drop_angular_damp": 0.9,
		"drop_min_bounce_speed": 100.0,
		"drop_fade_time": 0.35,
		"drop_lifetime": 6.0,
		"drop_vx_base": 90.0,
		"drop_vx_per_damage": 1.37,
		"drop_vx_min": 90.0,
		"drop_vx_jitter": 0.06,
		# 落点距离上限（px）：WOC 的掉落飞行是**有界**的（预计算落点表），
		# 我们的线性初速没有上限，1100 点爆炸能把碎片甩到屏幕外。这里按"最多崩这么远"
		# 反解横向初速，正常伤害区间（豌豆 20 / 铁桶 1100 以下）手感不变。
		"drop_dist_max_px": 700.0,
		"drop_ash_mult": 1.5,
		"drop_ash_vertical_mult": 1.5,
		"drop_uppercut_head_mult": 2.2,
		"drop_base_spin": 7.0,
		"drop_spin_per_damage": 0.005,
		"drop_spin_min": 0.4,
		"drop_spin_max": 3.0,
		"drop_launch_offset": Vector2(18.0, -4.0),

		# 叶绿素 on/off 两段演出片段的播放倍率（<1 = 放慢、更有存在感）。
		# 正片 plantfood 的倍率按"片段长度 / plantfood_time"自动算，不在这里配。
		"plantfood_transition_rate": 0.7,
		# on 段最短可感知时长（逻辑秒）。0 = 只按倍率播。
		# 只为"片段太短看不见"兜底（菜问/双子 on 只有 7 帧），不会改逻辑时长与出伤。
		"plantfood_on_min_time": 0.45,
		# on 段最长时长（逻辑秒）。0 = 不封顶。
		# XFL 直烘后菜问 on 是 30 帧 / 1.0 s，按 0.7 倍速会拖到 1.44 s；这里封到 0.6 s。
		"plantfood_on_max_time": 0.6,

		# —— 临界（掉头） ——
		# 每秒流掉**最大血量**的比例：0.25 = 25%/秒（和血量比例同量纲，巨人/普通僵尸一致）。
		"crit_bleed_ratio": 0.25,

		# —— 小推车（实体/预制体不留默认值，全在这里）——
		"mower_speed_cells": 2.0,
		"mower_despawn_pad_px": 120.0,
		"mower_smash_damage": 9999.0,
		"mower_entry_slide_px": 100.0,
		"mower_entry_time": 0.5,
		"mower_entry_stagger": 0.08,

		# —— 抛投落点 ——
		"lob_track_max_diff_cells": 1.25,

		# —— 场外规则 ——
		"off_lawn_speed_boost": 2.0,
		"spawn_padding_x": 40.0,
		"field_right_padding_cells": 1.0,

		# —— 叶绿素库存（图标暂用色块占位）——
		# 大招的次数 / 时长按植物配在 plants_all.gd 的 plantfood_*（PvZ2 Props 风格）
		"plantfood_start": 2,
		"plantfood_max": 3,          # PvZ2 同人 PlantFoodCount.maxCount = 3

		# —— 植物大招特效序列（只有 plantfood 的植物用固定 on/off 时长）——
		# 有 plantfood_on/off 的植物跟随自己的动画；没有的用这两个时间，待调试。
		"plantfood_fx_on_time": 0.23,
		"plantfood_fx_off_time": 0.27,

		# —— 叶绿素掉落物：随机游走（Gardendless 没有这套，自己磨的）——
		"plantfood_wander_speed": 150.0,
		"plantfood_wander_turn_time": 1.2,
		"plantfood_wander_bob_height": 10.0,
		"plantfood_wander_bob_speed": 2.4,
		"plantfood_wander_edge_margin_px": 64.0,
		# 点击收集半径（世界像素）：掉落物不自动吸附 HUD，靠点击判定。
		"plantfood_collect_radius": 90.0,
		# 掉落物寿命 / 淡出：和阳光一样会过期，快到期时闪烁（见下方警示参数）。
		"plantfood_lifetime": 12.0,
		"plantfood_fade_time": 0.6,

		# —— 掉落物警示（阳光 / 叶绿素快消失时闪）——
		# 剩余时间进入 warn_time 后开始闪；剩余越少，频率从 min 线性升到 max。
		"drop_warn_time": 3.0,
		"drop_blink_hz_min": 3.0,
		"drop_blink_hz_max": 8.0,

		# —— 铲子：手持提示动效（慢-快-慢 的前后「突突」）——
		"shovel_hint_distance_px": 14.0,
		"shovel_hint_cycle_time": 1.3,
		"shovel_hint_pulses": 2,
		"shovel_hint_dir_deg": 180.0,       # 180° = 朝铲头方向（左）推
		"shovel_hint_tilt_deg": 5.0,

		# —— 铲子：铲除时的弧线挥动（n° 待视觉调，指令栏 `shovel <角度>` 可实时覆盖）——
		"shovel_swing_arc_deg": 70.0,
		"shovel_swing_radius_px": 96.0,
		"shovel_swing_duration": 0.42,
		# 90° = 圆心在点击点上方 → 往左上扫（铲起来）；-90° 会变成往右下拍。
		"shovel_swing_start_deg": 90.0,
		# —— 铲子：铲尖朝向（手持与挥铲共用同一个基准）——
		# 坐标：**铲尖朝上 = 0°，顺时针为正**（90 = 朝右，180 = 朝下，-90 = 朝左）。
		# -137 ≈ 朝左下；觉得偏了就直接改这个数，不用管网格。
		"shovel_blade_deg": -137.0,

		# 以下数值只在挥铲时用。
		# 一次挥铲里铲尖再转多少（0 = 全程保持同一个朝向）。
		"shovel_swing_blade_spin_deg": 60.0,
	},
]


## 查表：按 id 取一行（没有返回空字典）。运行时请走 GameData。
static func get_row(id: StringName) -> Dictionary:
	for row: Dictionary in ROWS:
		if row["id"] == id:
			return row
	return {}


## 数据包契约：把表转成类型化数组（字段名在这里与 Definition 对齐）。
static func create_entries() -> Array[TuningDefinition]:
	var out: Array[TuningDefinition] = []
	for row: Dictionary in ROWS:
		var d: TuningDefinition = TuningDefinition.new()
		d.id = row["id"]
		d.display_name = row["name"]
		for key: String in row:
			if key == "id" or key == "name":
				continue
			if not (key in d):
				push_error("tuning_all: 未知字段 %s（检查 TuningDefinition）" % key)
				continue
			# 类型化数组不能用 d.set() 塞普通 Array（会静默留空），必须 assign。
			if key == "intro_sfx":
				d.intro_sfx.assign(row[key])
				continue
			d.set(key, row[key])
		out.append(d)
	return out

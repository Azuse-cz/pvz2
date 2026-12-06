extends Node

## 暂停 / 加速按钮点击回弹不得改变按钮位置。
## 回归 2026-12-06 的缺陷：UiMotion._animate_scale() 在按下时把 pivot_offset
## 改成 size/2，而这两个按钮在场景里自带 0.4 / 0.45 的 scale，
## 轴心变化把矩形原点挪走了 (1 - scale) × size/2（肉眼就是"点一下跑位"）。
## 这里只断言纯 UI 几何量，不依赖战斗逻辑或截图。

var _ok := 0
var _bad := 0


func _check(cond: bool, label: String) -> void:
	if cond:
		_ok += 1
		print("  PASS  %s" % label)
	else:
		_bad += 1
		print("  FAIL  %s" % label)


func _ready() -> void:
	print("== UI 按钮点击位置稳定性 ==")
	var hud: CanvasLayer = load("res://scenes/battle_hud.tscn").instantiate() as CanvasLayer
	add_child(hud)
	await get_tree().process_frame
	for path in ["Root/Stop/PauseButton", "Root/Speed/SpeedButton"]:
		var b := hud.get_node(path) as TextureButton
		if b == null:
			_check(false, "%s 存在" % path)
			continue
		var before := _center(b)
		var pivot_before: Vector2 = b.pivot_offset
		var scale_before: Vector2 = b.scale
		_check(absf(scale_before.x - 1.0) > 0.01,
			"%s 场景自带缩放（%.2f）" % [path, scale_before.x])
		b.button_down.emit()
		await get_tree().create_timer(0.25).timeout
		var pressed := _center(b)
		b.button_up.emit()
		await get_tree().create_timer(0.25).timeout
		var released := _center(b)
		_check(_same(before, pressed),
			"%s 按下时视觉中心不移动（%s → %s）" % [path, str(before), str(pressed)])
		_check(_same(before, released),
			"%s 松开时视觉中心不移动（%s → %s）" % [path, str(before), str(released)])
		_check(b.pivot_offset == pivot_before,
			"%s 点击不改轴心（%s）" % [path, str(b.pivot_offset)])
	# idempotent：重复绑定不应二次补偿位置
	var pause := hud.get_node("Root/Stop/PauseButton") as TextureButton
	var before_rebind: Vector2 = pause.position
	UiMotion.bind_press(pause)
	_check(pause.position == before_rebind, "重复绑定不会二次补偿位置")
	hud.queue_free()
	print("=== %d/%d ===" % [_ok, _ok + _bad])
	get_tree().quit(0 if _bad == 0 else 1)


func _center(b: Control) -> Vector2:
	return b.get_global_transform_with_canvas() * (b.size * 0.5)


func _same(a: Vector2, b: Vector2) -> bool:
	return absf(a.x - b.x) <= 0.05 and absf(a.y - b.y) <= 0.05

extends Node

## 一次性探针：确认当前跑的是 debug 还是 release 构建。
##
## 为什么重要：社区与官方文档都指出 **debug 构建下 GDScript 慢 5–10 倍**
## （带边界检查、Variant 运行时校验、无优化 opcode）。本项目此前所有性能数字
## 都是拿编辑器二进制 `Godot_v4.7-stable_win64_console.exe` 跑的 —— 那是 debug。
##
## 运行：res://tools/_perf_build_info.tscn

func _ready() -> void:
	print("=== 构建信息 ===")
	print("OS.is_debug_build()      = %s" % OS.is_debug_build())
	print("OS.has_feature(debug)    = %s" % OS.has_feature("debug"))
	print("OS.has_feature(editor)   = %s" % OS.has_feature("editor"))
	print("OS.has_feature(template) = %s" % OS.has_feature("template"))
	print("OS.has_feature(release)  = %s" % OS.has_feature("release"))
	print("Engine.is_editor_hint()  = %s" % Engine.is_editor_hint())
	print("engine                   = %s" % Engine.get_version_info()["string"])
	print("cmdline                  = %s" % OS.get_cmdline_args())
	get_tree().quit(0)

class_name GameDefinition
extends Resource

## 所有游戏静态定义的基类。
##
## 只放“这条数据是谁”：稳定 ID + 显示名。
## **不放运行时状态**（当前血量、冷却、动画进度、护具阶段……），
## 那些属于场景实例 / 组件 / 状态机。

## 稳定唯一标识。跨数据域引用、存档、关卡布阵都用它，不用文件名或数组下标。
@export var id: StringName = &""

## 显示名（HUD / 图鉴 / 错误信息）。不参与查表。
@export var display_name: String = ""


## 表 → 定义的键名校验：ROWS 里的每个键都必须是本定义（含父类）的属性。
##
## 为什么需要：`create_entries()` 用 `row.get("键", 默认值)` 取值，**键名拼错不会报错**，
## 那一项会静默停在默认值（例：`fire_interval` 写成 `fire_intreval` → 射速永远是 1.4，
## 而且没有任何提示）。这里把拼错的键当场喊出来。
##
## 白名单就是定义自己的属性（`key in self` 走继承链），**不维护第二份字段清单**：
## 给 Definition 加一个 `@export var`，白名单自动包含它。
## `name` 是 `display_name` 在表里的写法，属于约定别名。
##
## 只在数据加载时跑一次（行数 × 键数），不进战斗热路径。
##
## `aliases`：表里写的是"注册表键"、定义里是"解析后字段"的那些键（例：舞台的
## `mower_skin` → `mower_scene`）。**由调用方在解析处声明**，不在这里集中维护。
func check_row_keys(domain: String, row: Dictionary,
		aliases: PackedStringArray = PackedStringArray()) -> void:
	for key: String in row:
		if key == "name" or key in self or aliases.has(key):
			continue
		push_error("数据表 %s：未知字段 `%s`（拼错，或 Definition 缺该属性）—— 该字段会被静默忽略"
			% [domain, key])

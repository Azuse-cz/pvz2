class_name LevelEventEntry
extends Resource

## 关卡对某个事件的一次调用（关卡局部记录，不进 Catalog）。
##
## 与 pre_plants / waves 同一类数据：只描述“这一关在什么时候调用哪个事件”，
## 事件实现与参数默认值在 `LevelEventDefinition` 里，跨关卡复用。

## 指向 `LevelEventDefinition.id`。
@export var event_id: StringName = &""

## 战斗开始后的触发时间（秒）。0 = 开战即触发（可做常驻规则类事件）。
@export var at: float = 0.0

## 覆盖事件默认参数（空 = 全用默认）。
@export var params: Dictionary = {}

## 属于第几波（0 起，对应关卡 JSON 的 wave_N）。事件写在该波里，靠它保留归属。
@export var wave_index: int = 0

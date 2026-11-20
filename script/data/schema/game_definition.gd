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

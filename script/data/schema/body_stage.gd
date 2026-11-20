class_name BodyStage
extends Resource

## 僵尸「身体阶段」：血量跌破 `threshold` 时，切换一组**容器**的显隐
## （断臂 / 掉头），可选掉下一片。
##
## 移植自参考工程「新建游戏项目」的 DamageStateComponent：
## 它的 `ResourceBodyChange` 就是这三条 —— `sprite_appear` / `sprite_disappear` / `node_drop`。
##
## **这里填的是容器名，不是精灵名**（`part_arm_outer`，不是 `zombie_arm_outer_upper`）。
## 原因：转换器的动画会把每个精灵自己的 `visible` 逐帧写一遍，直接隐藏精灵
## 下一帧就会被动画写回来；容器节点不在任何动画轨道里，隐藏容器则子节点整体不画
## （CanvasItem 的显隐是父子相乘的），动画怎么写都不影响。
## 详细流程见 `docs/部件阶段与容器显隐.md`。

## 进入本阶段的血量阈值（比例，0~1）。断臂 0.66，掉头 0.33。
@export var threshold: float = 0.66

## 进入本阶段时**隐藏**的容器名（`part_arm_outer` / `part_head`）。
@export var hide_parts: Array[StringName] = []

## 进入本阶段时**显示**的容器名。用于断臂骨头这类"备用件"——
## 转换器把它放在 `part_arm_outer_break` 里，场景里默认 `visible = false`。
@export var show_parts: Array[StringName] = []

## 掉下来的那一片：
##   - 运行时**首选 `Point/anim/ParticleDrops/<head|arm>`**（转换器烘好的整套掉落件），
##     按身体容器的世界缩放归一化后整组飞出。数据里不用填，按 `hide_parts` 自动判断。
##   - `drop_group`：显式指定掉落组。
##       `part_head` / `part_arm_outer` = 角色身上的容器（粒子件缺失时备用）；
##       `particles:head` / `particles:arm` = 明确指定粒子里的那一组。
##   - `drop_texture`：**专用掉落图**（参考工程 `Art/Zombies/<名>/drop/hand.png`、`head.png`）。
##     没有组时用它——从角色身上摘**单个精灵**只会得到手掌 / 缺眼睛的头骨，玩家看着就是碎片。
##   - `drop_part`：没有专用图时的退路，填**精灵**名（摘它的贴图）。
##     同时也是"从哪里开始掉"的锚点（有图时位置仍取这个部件的世界坐标）。
@export var drop_texture: Texture2D = null
@export var drop_part: StringName = &""
## 整组掉落的容器名。粒子掉落件存在时会被它接管（自动归一化尺寸）；
## 这里填 `part_head` / `part_arm_outer` 作为备用，或 `particles:head` 明确指定粒子组。
@export var drop_group: StringName = &""

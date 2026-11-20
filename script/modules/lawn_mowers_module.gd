class_name LawnMowersModule
extends LevelModule

## 小推车开关：关卡启用 `lawn_mowers` 模块后，开局每行生成一辆小推车。
##
## 本模块是**系统开关 + 参数位**，不自己碰舞台：
## 小推车皮肤 / 待命位来自舞台数据（`StageDefinition`），生成与碾压逻辑在
## `BattleStagePresenter` / `LawnMower`。battle 读取本模块是否存在来决定
## 开局与重开时是否铺小推车 —— 这样"这关有没有小推车"只由关卡 JSON 决定。

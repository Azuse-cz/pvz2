class_name PlantFoodFeedEvent
extends LevelEvent

## 一次性强制喂食叶绿素：不消耗库存，直接触发目标植物的 `food()`。
##
## 关卡 JSON 的 waves 里写：
##   {"at": 30.0, "event": "feed_plantfood",
##    "params": {"column": 5, "row": 3, "plant_id": "sunflower"}}
##
## column / row = 0 表示不限；plant_id 空 = 任意植物；max_feed 默认 1。
## 参数默认值只写在 events_all.gd 的 ROWS 里，这里只做 0 / 空兜底。

var _column: int = 0
var _row: int = 0
var _plant_id: StringName = &""
var _max_feed: int = 1


func _on_start() -> void:
	_column = maxi(0, param_int(&"column"))
	_row = maxi(0, param_int(&"row"))
	_plant_id = param_stringname(&"plant_id")
	_max_feed = maxi(1, param_int(&"max_feed"))
	_feed()
	finish()


func _feed() -> void:
	if ctx == null:
		return
	var fed: int = 0
	for raw in ctx.registry.of_kind(GameEnums.KIND_PLANT):
		if fed >= _max_feed:
			break
		var p := raw as PlantBase
		if p == null or not is_instance_valid(p) or not p.alive:
			continue
		if _column > 0 and p.grid_pos.x != _column:
			continue
		if _row > 0 and p.grid_pos.y != _row:
			continue
		if _plant_id != &"" and p.plant_data.id != _plant_id:
			continue
		if p.activate_plantfood():
			fed += 1

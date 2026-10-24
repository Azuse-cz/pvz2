extends SceneTree
func _initialize() -> void:
	var f = load("res://game/factory/entity_factory.gd").new()
	f.load_all()
	print("PLANTS=", f.plant_ids(), " ZOMBIES=", f.zombie_ids(), " PROJECTILES=", f._projectile_datas.keys())
	quit(0)

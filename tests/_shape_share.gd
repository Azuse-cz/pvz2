extends SceneTree
func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/character/zombie/zombie_tutorial.tscn")
	var a: Node = ps.instantiate()
	var b: Node = ps.instantiate()
	root.add_child(a); root.add_child(b)
	var sa := a.get_node("HurtBox/CollisionShape2D") as CollisionShape2D
	var sb := b.get_node("HurtBox/CollisionShape2D") as CollisionShape2D
	print("[t] shape same instance? ", sa.shape == sb.shape, "  id_a=", sa.shape.get_instance_id(), " id_b=", sb.shape.get_instance_id())
	(sa.shape as RectangleShape2D).size = Vector2(999, 999)
	print("[t] after changing A: A=", (sa.shape as RectangleShape2D).size, " B=", (sb.shape as RectangleShape2D).size)
	a.free(); b.free()
	quit()

extends Node

func _ready() -> void:
	var battle: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	for i in 6:
		await get_tree().process_frame
	var panel: Control = battle.find_child("SeedPanel", true, false)
	if panel == null:
		for c in battle.get_children():
			print("  子节点: ", c.name, " (", c.get_class(), ")")
	var clip: Control = panel.get_node("Art/SeedBank")
	var bg: Node2D = panel.get_node("Art/BankBG")
	print("[clip] pos=%s size=%s" % [clip.global_position, clip.size])
	print("[bg]   pos=%s scale=%s" % [bg.global_position, bg.scale])
	for card in clip.get_children():
		if card is Control:
			print("[card] %-18s pos=%s global=%s" % [card.name,
				card.position, card.global_position])
	var cards := clip.get_children()
	if not cards.is_empty():
		var first: Control = cards[0] as Control
		var last: Control = cards[cards.size() - 1] as Control
		print("[row] 左缘 %.0f 右缘 %.0f 宽 %.0f（含卡宽 %d）" % [
			first.global_position.x, last.global_position.x + last.size.x * last.scale.x,
			(last.global_position.x + last.size.x * last.scale.x) - first.global_position.x,
			cards.size()])
	var vp := get_viewport().get_visible_rect()
	print("[viewport] %s" % vp)
	get_tree().quit(0)

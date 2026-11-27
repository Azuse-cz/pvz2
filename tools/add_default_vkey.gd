extends SceneTree
## 给每份 gpu data.json 补 `default_vkey`：按 prefab 里各 gate 容器的初始 visible，
## 拼出该单位「默认变体位」。
##
## 为什么需要：独立模式会删掉美术树，运行时读不到容器 visible。
## 没有默认位就只能瞎猜——全 0 会隐藏身体，全 1 会把皮肤/装备全显示出来。

const MANIFEST := "res://assets/gpu_anim/manifest.json"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var m: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	var done := 0
	for prefab in m.keys():
		var data_path := String(m[prefab])
		if not FileAccess.file_exists(data_path):
			continue
		var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data_path))
		if doc == null:
			continue
		# 组名在 parts[].groups 里（数据文件没有顶层 groups），按首次出现收集
		var groups: Array = []
		for part in (doc.get("parts", []) as Array):
			for g in ((part as Dictionary).get("groups", []) as Array):
				if not groups.has(String(g)):
					groups.append(String(g))
		if groups.is_empty():
			doc["default_vkey"] = ""
			_write(data_path, doc)
			done += 1
			continue
		var tscn := FileAccess.get_file_as_string(String(prefab))
		var key := ""
		for g in groups:
			key += "0" if _is_hidden(tscn, String(g)) else "1"
		doc["default_vkey"] = key
		_write(data_path, doc)
		done += 1
		print("[vkey] %s  groups=%d  default=%s" % [String(prefab).get_file(), groups.size(), key])
	print("[vkey] done=%d" % done)
	quit(0)


func _write(path: String, doc: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(doc))
	f.close()


## 在 tscn 文本里找 name="<group>" 的节点块，看它是否 visible = false。
func _is_hidden(tscn: String, group: String) -> bool:
	var needle := 'node name="%s"' % group
	var at := tscn.find(needle)
	if at < 0:
		# 找不到容器：保守当隐藏（不显示皮肤），身体部件一般不挂 gate
		return true
	var next := tscn.find("\n[node ", at + needle.length())
	var block := tscn.substr(at, (next - at) if next > at else 400)
	return block.contains("visible = false")

extends SceneTree
## 战报分析 CLI：读取 RiftAtlas 官方回放（riftatlas-replay v2）或本机复盘 JSON，
## 输出 Markdown 复盘报告（默认 reports/<文件名>_insights.md）和结构化 JSON。
##
## godot --headless --path . --script res://tools/replay_insights.gd -- \
##   --in=riftatlas-replay-9H3TS-....json [--in=...] [--out-dir=reports]

const RiftatlasReplay := preload("res://scripts/RiftatlasReplay.gd")
const ReplayInsights := preload("res://scripts/ReplayInsights.gd")

var args: Dictionary = {}


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			var k := t.substr(0, eq)
			var v := t.substr(eq + 1)
			if k == "in":
				if not args.has("in"):
					args["in"] = []
				(args["in"] as Array).append(v)
			else:
				args[k] = v
	var out_dir := String(args.get("out-dir", "reports"))
	var inputs: Array = args.get("in", [])
	if inputs.is_empty():
		printerr("用法：--in=<replay.json> [--in=...] [--out-dir=reports]")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + out_dir))
	var ok := true
	for path_v in inputs:
		var path := String(path_v)
		var txt := ""
		if FileAccess.file_exists(path):
			txt = FileAccess.get_file_as_string(path)
		else:
			txt = FileAccess.get_file_as_string("res://" + path)
		var parsed: Variant = JSON.parse_string(txt)
		if typeof(parsed) != TYPE_DICTIONARY:
			printerr("解析失败：", path)
			ok = false
			continue
		var data: Dictionary = parsed
		if RiftatlasReplay.is_official(data):
			data = RiftatlasReplay.to_replay(data)
		if data.is_empty() or String(data.get("format", "")) != "riftbound-replay":
			printerr("不是受支持的战报：", path)
			ok = false
			continue
		var ins: Dictionary = ReplayInsights.analyze(data)
		if ins.is_empty():
			printerr("分析失败：", path)
			ok = false
			continue
		var base := path.get_file().get_basename()
		for suffix in ["(1)", "(2)", "_insights"]:
			base = base.trim_suffix(suffix)
		var md_path := "%s/%s_insights.md" % [out_dir, base]
		var json_path := "%s/%s_insights.json" % [out_dir, base]
		var f := FileAccess.open("res://" + md_path, FileAccess.WRITE)
		if f != null:
			f.store_string(ReplayInsights.to_markdown(ins))
			f.close()
		var jf := FileAccess.open("res://" + json_path, FileAccess.WRITE)
		if jf != null:
			jf.store_string(JSON.stringify(ins, "  "))
			jf.close()
		print("INSIGHTS ", base, " -> ", md_path, " / ", json_path,
			" turns=", (ins.get("turns", []) as Array).size(),
			" highlights=", (ins.get("highlights", []) as Array).size())
	quit(0 if ok else 1)
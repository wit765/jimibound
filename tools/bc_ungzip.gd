extends SceneTree
## 把 Godot open_compressed 写出的 GCPF 分片转成普通 JSONL（Python 可直接读）。
## godot --headless --path . --script res://tools/bc_ungzip.gd -- \
##   --in=res://data/bc/run_20261120/shard_0.jsonl.gz --out=res://data/bc/run_20261120/plain_0.jsonl

func _init() -> void:
	var args: Dictionary = {}
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	var inp := String(args.get("in", ""))
	var outp := String(args.get("out", ""))
	if inp == "" or outp == "":
		printerr("需要 --in= 和 --out=")
		quit(2)
		return
	var f := FileAccess.open_compressed(inp, FileAccess.READ, FileAccess.COMPRESSION_GZIP)
	if f == null:
		printerr("无法打开压缩分片 ", inp)
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(outp).get_base_dir())
	var o := FileAccess.open(outp, FileAccess.WRITE)
	if o == null:
		printerr("无法写 ", outp)
		quit(2)
		return
	var n := 0
	while not f.eof_reached():
		var line := f.get_line()
		if line != "":
			o.store_line(line)
			n += 1
	o.close()
	f.close()
	print("UNGZIP in=%s out=%s rows=%d" % [inp, outp, n])
	quit(0)
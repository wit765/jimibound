extends SceneTree
## 生成安卓移动端高清图：assets/mobile/cards/<id>.bin（内容是 WebP 字节）
## - 横向图（战场）缩到宽 1024
## - 竖向图（卡牌）缩到最长边 512
## - 质量 0.82；.bin 不是 Godot 识别的资源，不会被导入；
##   Android 导出通过 include_filter 原样打进 PCK，运行时用
##   Image.load_webp_from_buffer 解码。
##
## 用法：
##   godot --headless --path . --script res://tools/gen_mobile_art.gd
##   godot ... --script res://tools/gen_mobile_art.gd -- --limit=20

const SRC_DIR := "res://assets/cards/images"
const OUT_DIR := "res://assets/mobile/cards"
const CARD_MAX := 512
const BF_WIDTH := 1024
const QUALITY := 0.82


func _init() -> void:
	var limit := -1
	for arg in OS.get_cmdline_user_args():
		if String(arg).begins_with("--limit="):
			limit = int(String(arg).split("=")[1])
	var src_abs := ProjectSettings.globalize_path(SRC_DIR)
	var out_abs := ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(out_abs)
	# .bin 不会被 Godot 识别为资源，不需要 .gdignore；清掉旧版留下的标记。
	var gdignore := out_abs.path_join(".gdignore")
	if FileAccess.file_exists(gdignore):
		DirAccess.remove_absolute(gdignore)
	if not DirAccess.dir_exists_absolute(src_abs):
		printerr("源目录不存在：", src_abs)
		quit(1)
		return
	var files := DirAccess.get_files_at(src_abs)
	var done := 0
	var skipped := 0
	var total_bytes := 0
	for f in files:
		var name := String(f)
		var low_name := name.to_lower()
		# 新补的异画/签名版来自 RiftAtlas，部分是 .webp；UNL 符文也是 .webp。
		if not (low_name.ends_with(".png") or low_name.ends_with(".webp")
				or low_name.ends_with(".jpg") or low_name.ends_with(".jpeg")):
			continue
		if limit >= 0 and done >= limit:
			break
		var id := name.get_basename()
		var out_path := out_abs.path_join(id + ".bin")
		if FileAccess.file_exists(out_path):
			skipped += 1
			continue
		var img := Image.load_from_file(src_abs.path_join(name))
		if img == null or img.is_empty():
			printerr("读取失败：", name)
			continue
		var w := img.get_width()
		var h := img.get_height()
		if w <= 0 or h <= 0:
			continue
		if w > h:
			var nw := mini(w, BF_WIDTH)
			var nh := int(round(float(h) * float(nw) / float(w)))
			img.resize(nw, maxi(1, nh), Image.INTERPOLATE_LANCZOS)
		else:
			var longest := maxi(w, h)
			if longest > CARD_MAX:
				var scale := float(CARD_MAX) / float(longest)
				img.resize(maxi(1, int(round(w * scale))),
					maxi(1, int(round(h * scale))), Image.INTERPOLATE_LANCZOS)
		var buf := img.save_webp_to_buffer(QUALITY)
		if buf.is_empty():
			printerr("编码失败：", id)
			continue
		var wf := FileAccess.open(out_path, FileAccess.WRITE)
		if wf == null:
			printerr("写入失败：", id)
			continue
		wf.store_buffer(buf)
		wf.close()
		done += 1
		total_bytes += buf.size()
		if done % 100 == 0:
			print("  ... %d 张" % done)
	print("完成：生成 %d，跳过已存在 %d，新增 %.1f MB → %s" % [
		done, skipped, float(total_bytes) / 1048576.0, out_abs])
	quit(0)
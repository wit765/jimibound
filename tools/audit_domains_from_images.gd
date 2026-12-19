extends SceneTree
## 领域数据核查 v4：用「卡图右下角徽记的经验色板」识别领域。
## 经验色板来自已人工确认的徽记采样（与 UI domain_palette 亮度不同，勿混用）：
##   fury=(0.87,0.13,0.16) chaos=(0.43,0.26,0.59) order=(0.80,0.68,0.01)
##   mind=(0.07,0.44,0.65) body=(0.90,0.48,0.04) calm=(0.32,0.58,0.23)
## 徽记位置（归一化，各系列一致）：单领域 x 0.913–0.949，y 0.951–0.977；双领域两枚并排。
## 输出：reports/domain_image_audit.json。
## godot --headless --path . --script res://tools/audit_domains_from_images.gd

const PALETTE := {
	"fury": Color(0.87, 0.13, 0.16),
	"calm": Color(0.32, 0.58, 0.23),
	"mind": Color(0.07, 0.44, 0.65),
	"body": Color(0.90, 0.48, 0.04),
	"chaos": Color(0.43, 0.26, 0.59),
	"order": Color(0.80, 0.68, 0.01),
}
const TOL := 0.30

func _match(c: Color) -> String:
	var best := ""
	var best_d := 1e9
	for k in PALETTE:
		var p: Color = PALETTE[k]
		var d := absf(c.r - p.r) + absf(c.g - p.g) + absf(c.b - p.b)
		if d < best_d:
			best_d = d
			best = k
	if best_d > TOL:
		return ""
	return best

func _detect(img: Image) -> Array:
	var w := img.get_width()
	var h := img.get_height()
	var x0 := int(w * 0.80)
	var x1 := int(w * 0.97)
	var y0 := int(h * 0.942)
	var y1 := int(h * 0.984)
	var cand := {}
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var c := img.get_pixel(x, y)
			var mx := maxf(c.r, maxf(c.g, c.b))
			var mn := minf(c.r, minf(c.g, c.b))
			if mx < 0.22 or (mx - mn) < 0.16:
				continue
			var k := _match(c)
			if k == "":
				continue
			if not cand.has(k):
				cand[k] = []
			(cand[k] as Array).append(Vector2(x, y))
	var found := []
	for k in cand:
		var pts: Array = cand[k]
		var used := {}
		for i in range(pts.size()):
			if used.has(i):
				continue
			var stack := [i]
			used[i] = true
			var cl: Array = []
			while not stack.is_empty():
				var j: int = stack.pop_back()
				cl.append(pts[j])
				for m in range(pts.size()):
					if used.has(m):
						continue
					if absf((pts[m] as Vector2).x - (pts[j] as Vector2).x) < w * 0.006 \
							and absf((pts[m] as Vector2).y - (pts[j] as Vector2).y) < w * 0.006:
						used[m] = true
						stack.append(m)
			if cl.size() < 20:
				continue
			var minx := 1e9
			var maxx := -1e9
			var miny := 1e9
			var maxy := -1e9
			for p2 in cl:
				var v: Vector2 = p2
				minx = minf(minx, v.x)
				maxx = maxf(maxx, v.x)
				miny = minf(miny, v.y)
				maxy = maxf(maxy, v.y)
			var bw := maxx - minx + 1.0
			var bh := maxy - miny + 1.0
			if bw < 8 or bh < 8:
				continue
			var aspect := bw / bh
			if aspect < 0.5 or aspect > 2.0:
				continue
			var fill := float(cl.size()) / (bw * bh)
			if fill < 0.40:
				continue
			found.append({"domain": k, "cx": (minx + maxx) / 2.0, "n": cl.size()})
	found.sort_custom(func(a, b): return a["cx"] < b["cx"])
	var seen := {}
	var doms := []
	for o in found:
		if seen.has(o["domain"]):
			continue
		seen[o["domain"]] = true
		doms.append(o["domain"])
	return doms

func _init() -> void:
	var f := FileAccess.open("res://data/cards.json", FileAccess.READ)
	var data: Variant = JSON.parse_string(f.get_as_text())
	var arr: Array = (data as Dictionary).get("cards", []) if data is Dictionary else (data as Array)
	var out := []
	var n_ok := 0
	var n_mismatch := 0
	var n_nobadge := 0
	var n_small := 0
	for c in arr:
		var cd: Dictionary = c
		var id := String(cd.get("id", ""))
		var data_doms: Array = []
		for d in (cd.get("domains", []) as Array):
			data_doms.append(String(d))
		var path := "res://assets/cards/images/%s.png" % id
		if not FileAccess.file_exists(path):
			continue
		var img := Image.new()
		if img.load(path) != OK:
			out.append({"id": id, "status": "imgfail", "data": data_doms})
			continue
		if img.get_width() < 240:
			n_small += 1
			out.append({"id": id, "name": String(cd.get("name", "")), "status": "small",
				"data": data_doms})
			continue
		var img_doms := _detect(img)
		if img_doms.is_empty():
			n_nobadge += 1
			out.append({"id": id, "name": String(cd.get("name", "")), "status": "nobadge",
				"data": data_doms})
			continue
		var a: Array = data_doms.duplicate()
		a.sort()
		var b: Array = img_doms.duplicate()
		b.sort()
		if a == b:
			n_ok += 1
			out.append({"id": id, "name": String(cd.get("name", "")), "status": "ok",
				"data": data_doms, "img": img_doms})
		else:
			n_mismatch += 1
			out.append({"id": id, "name": String(cd.get("name", "")), "status": "MISMATCH",
				"data": data_doms, "img": img_doms})
	print("带图=%d 一致=%d 不一致=%d 无徽记=%d 小图=%d" % [out.size(), n_ok, n_mismatch, n_nobadge, n_small])
	var fo := FileAccess.open("res://reports/domain_image_audit.json", FileAccess.WRITE)
	fo.store_string(JSON.stringify({"ok": n_ok, "mismatch": n_mismatch,
		"nobadge": n_nobadge, "small": n_small, "results": out}, "  "))
	fo.close()
	for r2 in out:
		if r2["status"] == "MISMATCH":
			print("MISMATCH %s 「%s」 数据=%s 图像=%s" % [r2["id"], r2["name"],
				str(r2["data"]), str(r2["img"])])
	quit(0)

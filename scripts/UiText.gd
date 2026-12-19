extends RefCounted
## 文本排版小工具：把原生 tooltip 文本按固定「半角宽度」预换行。
## Godot 原生 tooltip 的 Label 不自动换行，长卡牌描述会把浮层撑得很宽；
## 统一预换行后，所有卡牌描述的浮层最大宽度一致。

const DEFAULT_HALF_WIDTH := 58


static func _half_width(ch: String) -> int:
	var code := ch.unicode_at(0)
	# CJK / 全角标点 / 常见 emoji 按 2 个半角计
	if code >= 0x2E80 and code <= 0x9FFF:
		return 2
	if code >= 0x3000 and code <= 0x303F:
		return 2
	if code >= 0xF900 and code <= 0xFAFF:
		return 2
	if code >= 0xFF00 and code <= 0xFFEF:
		return 2
	if code >= 0x1F300:
		return 2
	return 1


## 保留原始换行；每个物理行按 max_half 个半角宽度切分。
static func wrap_tip(text: String, max_half: int = DEFAULT_HALF_WIDTH) -> String:
	if text == "":
		return ""
	if max_half <= 4:
		max_half = DEFAULT_HALF_WIDTH
	var out: Array = []
	for raw in text.split("\n"):
		if raw == "":
			out.append("")
			continue
		var cur := ""
		var w := 0
		for i in range(raw.length()):
			var ch := raw.substr(i, 1)
			var cw := _half_width(ch)
			if w > 0 and w + cw > max_half:
				out.append(cur)
				cur = ""
				w = 0
			cur += ch
			w += cw
		if cur != "":
			out.append(cur)
	return "\n".join(out)
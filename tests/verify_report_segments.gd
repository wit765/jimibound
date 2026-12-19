extends "res://tests/EffectTestBase.gd"
## 手机战报分段复制：长 Markdown 按段切分，不丢字符，优先在换行处断开。
## godot --headless --path . --script res://tests/verify_report_segments.gd

const BS := preload("res://scripts/BattleScreen.gd")



func run() -> void:
	var bs: Control = BS.new()
	var md := ""
	for i in range(240):
		md += "- 第 %d 行战报：这是一段用来测试分段复制的文本。\n" % i
	var segs: PackedStringArray = bs._split_report_segments(md, 6000)
	check(segs.size() > 1, "长战报应切成多段（实际 %d）" % segs.size())
	check("".join(segs) == md, "分段拼接后应完整还原原文")
	var over := 0
	for s in segs:
		if s.length() > 6000:
			over += 1
	check(over == 0, "每段不应超过 6000 字符（超限 %d 段）" % over)
	check(segs[0].ends_with("\n"), "第一段应在换行处断开")

	var short_md := "# 短战报\n\n一局很快结束。\n"
	var one: PackedStringArray = bs._split_report_segments(short_md, 6000)
	check(one.size() == 1 and one[0] == short_md, "短战报应只有一段且原样保留")

	var empty: PackedStringArray = bs._split_report_segments("", 6000)
	check(empty.size() == 1 and empty[0] == "", "空战报也应返回一段空字符串")

	print("REPORT_SEGMENTS ", passc, " / ", fails.size())
	for f in fails:
		print("  FAIL ", f)
	bs.free()
	quit()
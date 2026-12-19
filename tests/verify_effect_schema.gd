extends "res://tests/EffectTestBase.gd"
## 效果表静态校验回归（只读，不构造对局）。
##
## 覆盖：
##   - 数据里声明的 op 必须有引擎处理分支（静默空放 = 失败）；
##   - 同一张卡不能同时落在多张效果表（设计内 RAD 新旧表合并只给警告）；
##   - template / flow 引用必须存在；
##   - EffectOps.RAD_ALIASES 必须指向已登记原语。
##
## 运行：
##   godot --headless --path . --script res://tests/verify_effect_schema.gd

const VALIDATOR := preload("res://scripts/EffectValidation.gd")


func run() -> void:
	var report: Dictionary = VALIDATOR.audit()
	var stats: Dictionary = report.get("stats", {})
	print("EFFECT_SCHEMA data_ops=%d handlers=%d duplicate_ids=%d templates=%d flows=%d" % [
		int(stats.get("data_ops", 0)), int(stats.get("handlers", 0)),
		int(stats.get("duplicate_ids", 0)), int(stats.get("templates", 0)),
		int(stats.get("flows", 0))])
	for w in (report.get("warnings", []) as Array):
		print("  WARN  ", w)
	for e in (report.get("errors", []) as Array):
		print("  ERROR ", e)
	var ok := bool(report.get("ok", false))
	print("EFFECT_SCHEMA ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
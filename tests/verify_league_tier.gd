extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-07）：专家/联赛档映射。
##   专家（ppo）= pre-PIMC 纯 PPO；联赛（league）= PPO + PIMC，权重同一份。
##   BCPolicy/DeckModelStore 必须把 league 归一化到 ppo 的模型路径。
## godot --headless --path . --script res://tests/verify_league_tier.gd

const BCPOLICY := preload("res://scripts/BCPolicy.gd")
const DeckModelStore := preload("res://scripts/DeckModelStore.gd")
const AppState := preload("res://scripts/AppState.gd")



func run() -> void:
	# 1. 档位表：标准/强化/专家/联赛；专家默认。
	var keys: Array = []
	for t in AppState.AI_TIERS:
		keys.append(String((t as Dictionary).get("key", "")))
	check(keys == ["easy", "guard", "ppo", "league", "claude"],
		"档位顺序应为 标准/强化/专家/联赛/Claude（实际 %s）" % str(keys))
	check(AppState.ai_strength == "ppo", "默认档位应为专家 ppo（实际 %s）" % AppState.ai_strength)

	# 2. 全局模型路径：league 与 ppo 都是标准 PPO。
	var p_ppo := BCPOLICY.model_path_for("ppo", "normal", "")
	var p_league := BCPOLICY.model_path_for("league", "normal", "")
	check(p_ppo == BCPOLICY.STD_PPO_MODEL, "专家应加载 STD_PPO_MODEL（%s）" % p_ppo)
	check(p_league == p_ppo, "联赛应加载同一份 PPO 权重（%s vs %s）" % [p_league, p_ppo])

	# 3. 注册表路径：league 查的是该签名的 ppo 条目。
	var txt := FileAccess.get_file_as_string("res://data/policy_bc/deck_models.json")
	var reg: Variant = JSON.parse_string(txt)
	var norm: Dictionary = (reg as Dictionary).get("normal", {}) if typeof(reg) == TYPE_DICTIONARY else {}
	var sig := ""
	for k in norm.keys():
		var e: Dictionary = norm[k]
		if String(e.get("ppo", "")) != "":
			sig = String(k)
			break
	check(sig != "", "deck_models.json 应至少有一个登记 ppo 的标准卡组")
	if sig != "":
		var e2: Dictionary = norm[sig]
		var want := String(e2.get("ppo", ""))
		check(DeckModelStore.model_path("league", "normal", sig) == want,
			"联赛注册表路径应等于该卡组 ppo（%s）" % want)
		check(DeckModelStore.model_path("ppo", "normal", sig) == want,
			"专家注册表路径应等于该卡组 ppo（%s）" % want)

	print("verify_league_tier: %d/%d passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)
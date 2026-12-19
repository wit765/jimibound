extends SceneTree
## 导出音频试听文件（不依赖音频设备，可 headless 运行）。
## 运行：godot --headless --path . --script res://tests/export_audio_preview.gd
## 产出：reports/audio_preview/<方案>/<cue>.wav + _all_cues.wav（按对战流程顺序连播）
## 方案：ink 水墨（默认）/ arcade 电玩 / crystal 水晶 / lol 联盟；顶层 _all_cues.wav 保留为 ink 连播（旧文档兼容）。

const AudioDirectorScript := preload("res://scripts/AudioDirector.gd")

const ORDER := [
	"turn_start", "card_draw", "card_play", "damage_hit", "unit_destroyed",
	"card_discard", "score_up", "buff_apply", "chain_trigger", "legendary",
	"victory", "defeat", "ui_click", "turn_end",
]

const PROFILES := ["ink", "arcade", "crystal", "lol"]
const RATE := 44100


func _silence(sec: float) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(int(RATE * sec) * 2)
	return b


func _init() -> void:
	var ad: Node = AudioDirectorScript.new()
	var root: String = ProjectSettings.globalize_path("res://reports/audio_preview")
	DirAccess.make_dir_recursive_absolute(root)

	var total: int = 0
	for profile in PROFILES:
		var out_dir: String = root.path_join(String(profile))
		DirAccess.make_dir_recursive_absolute(out_dir)
		var all := PackedByteArray()
		var count: int = 0

		for cue in ORDER:
			var spec: Dictionary = ad.CUES.get(cue, {})
			if spec.is_empty():
				print("  跳过未登记 cue: %s" % cue)
				continue
			var st: AudioStreamWAV = ad.synth(String(spec["kind"]),
				float(spec["hz"]), float(spec["dur"]), String(profile))
			var path: String = out_dir.path_join("%s.wav" % cue)
			var err: int = st.save_to_wav(path)
			if err != OK:
				print("  FAIL 写入 %s（err=%d）" % [path, err])
				continue
			count += 1
			var frames: int = st.data.size() / 2
			print("  ok   [%s] %-16s %-6s %5.0f Hz  %3.0f ms  %6d 帧" % [
				String(profile), cue, String(spec["kind"]),
				float(spec["hz"]), float(spec["dur"]) * 1000.0, frames])
			all.append_array(st.data)
			all.append_array(_silence(0.18))

		var combined := AudioStreamWAV.new()
		combined.format = AudioStreamWAV.FORMAT_16_BITS
		combined.mix_rate = RATE
		combined.stereo = false
		combined.data = all
		var all_path: String = out_dir.path_join("_all_cues.wav")
		var e2: int = combined.save_to_wav(all_path)
		if profile == "ink":
			# 旧文档/旧脚本仍指向顶层，保留一份水墨连播，避免外部引用失效。
			combined.save_to_wav(root.path_join("_all_cues.wav"))
		print("  → %s：%d 个音效，连播 %.2f 秒（err=%d）" % [
			String(profile), count, float(all.size() / 2) / float(RATE), e2])
		total += count

	print("")
	print("导出 %d 个音效（%d 方案）→ %s" % [total, PROFILES.size(), root])
	ad.free()
	quit(0 if total == ORDER.size() * PROFILES.size() else 1)

extends Node2D
## 一次性特效通用脚本（2026-12-17）：进场时重启所有子粒子，最长寿命 + 0.2 秒余量后自动销毁
## 新特效场景不用单独写脚本：根节点挂这个脚本即可
## （会遍历所有 GPUParticles2D 子节点——2026-12-13 枪口火光同款坑：只认一个节点名会漏掉后加的粒子）
## ⚠️ 销毁用计时器而不用粒子的 finished 信号：one_shot 模式下实测该信号不可靠（2026-12-17 实锤，节点残留）

func _ready() -> void:
	var max_life := 0.0
	for c in get_children():
		if c is GPUParticles2D:
			c.restart()
			c.emitting = true
			max_life = maxf(max_life, c.lifetime)
	if max_life <= 0.0:
		queue_free()  # 场景里没有粒子节点（防呆），直接销毁
		return
	await get_tree().create_timer(max_life + 0.2).timeout
	queue_free()

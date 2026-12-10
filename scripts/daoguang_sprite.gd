extends SpineSprite

## daoguang01 刀光节点驱动（2026-12-11）
## 本版本 spine-godot 不会自动推进动画，必须每帧手动调 update_skeleton
## （和 zhujue1_skin.gd 的 _process 做法一致，否则动画停在第0帧、完成事件永不触发）
func _process(delta: float) -> void:
	update_skeleton(delta)

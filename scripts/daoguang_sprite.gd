extends SpineSprite

## daoguang01 刀光节点驱动（2026-12-11）
## 必须每帧手动调 update_skeleton（否则动画停在第0帧、完成事件永不触发）
## ⚠️ 但必须设 Manual 模式：不设的话引擎自动推进 + 手动推进 = 2倍速播放
## （2026-12-14 在怪物击退诊断中发现，刀光此前一直2倍速）
func _ready() -> void:
	set_update_mode(SpineConstant.UpdateMode_Manual)

func _process(delta: float) -> void:
	update_skeleton(delta)

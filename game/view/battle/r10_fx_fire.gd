extends Node2D
## R10 additive fire layer. The node and its additive CanvasItemMaterial are
## created once during battle_fx.setup(). _draw only asks the owning battle_fx
## for read-only flash samples and never mutates another CanvasItem.

var fx = null


func _draw() -> void:
	if fx != null and is_instance_valid(fx):
		fx._draw_r10_fire(self)

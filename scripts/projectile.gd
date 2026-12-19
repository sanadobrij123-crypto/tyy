class_name Projectile
extends Node3D
# Снаряд босса: летит по прямой, бьёт игрока при попадании.

var dir: Vector3 = Vector3.FORWARD
var speed: float = 15.0
var dmg: float = 10.0
var life: float = 4.0
var player: Player = null


func _ready() -> void:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.35
	s.height = 0.7
	s.radial_segments = 6
	s.rings = 3
	mi.mesh = s
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.7, 0.9, 1.0)
	m.emission_enabled = true
	m.emission = Color(0.4, 0.7, 1.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _process(delta: float) -> void:
	if Game.paused:
		return
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	position += dir * speed * delta
	if player and not player.dead:
		var d: Vector3 = player.position + Vector3(0, 1.0, 0) - position
		if d.length() < 1.1:
			player.take_damage(dmg)
			queue_free()

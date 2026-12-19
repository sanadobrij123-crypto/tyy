class_name Enemy
extends Node3D
# Враги, животные и боссы. Тела собираются из простых фигур (дёшево для телефона).

var kind: String = ""
var def: Dictionary = {}
var boss_id: int = 0
var hp: float = 10.0
var max_hp: float = 10.0
var dmg: float = 0.0
var spd: float = 3.0
var sc: float = 1.0
var passive: bool = false
var aggro_r: float = 20.0
var dead: bool = false
var hit_r: float = 0.6
var main: Node = null
var world: World = null
var player: Player = null
var cd: float = 1.0
var windup: float = 0.0
var move_t: float = 4.0
var tele: float = 0.0
var tele_kind: String = ""
var engaged: bool = false
var flee_t: float = 0.0
var wander_t: float = 0.0
var wander_dir: Vector3 = Vector3.ZERO
var walk_t: float = 0.0
var flash: float = 0.0
var body: Node3D
var arm_l: Node3D
var arm_r: Node3D
var tele_mesh: MeshInstance3D
var quad: bool = false
var y: float = 0.0


func setup(k: String, pos: Vector3, m: Node, w: World, p: Player, boss: int = 0) -> void:
	kind = k
	boss_id = boss
	main = m
	world = w
	player = p
	if boss > 0:
		def = Game.BOSSES[boss]
		hp = float(def["hp"])
		dmg = float(def["dmg"])
		spd = float(def["spd"])
		sc = float(def["sc"])
		aggro_r = 60.0
		passive = false
		quad = false
		engaged = true
	else:
		def = Game.ENEMIES[k]
		hp = float(def["hp"])
		dmg = float(def["dmg"])
		spd = float(def["spd"])
		sc = float(def["sc"])
		aggro_r = float(def["aggro"])
		passive = bool(def["passive"])
		quad = str(def["shape"]) == "quad"
	max_hp = hp
	hit_r = 0.5 * sc + 0.3
	position = pos
	y = pos.y
	_build()


func _mi(parent: Node3D, mesh: Mesh, pos: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.9
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _bx(x: float, yy: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, yy, z)
	return b


func _sp(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 8
	s.rings = 4
	return s


func _build() -> void:
	var col: Color = def["col"]
	body = Node3D.new()
	add_child(body)
	if quad:
		_mi(body, _bx(0.7 * sc, 0.6 * sc, 1.3 * sc), Vector3(0, 0.75 * sc, 0), col)
		_mi(body, _bx(0.45 * sc, 0.45 * sc, 0.55 * sc), Vector3(0, 0.95 * sc, -0.85 * sc), col.lightened(0.1))
		for sx in [-0.25, 0.25]:
			for sz in [-0.45, 0.45]:
				_mi(body, _bx(0.16 * sc, 0.55 * sc, 0.16 * sc), Vector3(sx * sc, 0.28 * sc, sz * sc), col.darkened(0.25))
		if kind == "deer":
			_mi(body, _bx(0.08, 0.5 * sc, 0.08), Vector3(-0.12 * sc, 1.35 * sc, -0.85 * sc), Color(0.8, 0.75, 0.6))
			_mi(body, _bx(0.08, 0.5 * sc, 0.08), Vector3(0.12 * sc, 1.35 * sc, -0.85 * sc), Color(0.8, 0.75, 0.6))
	else:
		_mi(body, _bx(0.7 * sc, 0.9 * sc, 0.4 * sc), Vector3(0, 1.15 * sc, 0), col)
		_mi(body, _sp(0.26 * sc), Vector3(0, 1.85 * sc, 0), col.lightened(0.15))
		_mi(body, _bx(0.22 * sc, 0.7 * sc, 0.22 * sc), Vector3(-0.2 * sc, 0.35 * sc, 0), col.darkened(0.3))
		_mi(body, _bx(0.22 * sc, 0.7 * sc, 0.22 * sc), Vector3(0.2 * sc, 0.35 * sc, 0), col.darkened(0.3))
		arm_l = Node3D.new()
		arm_l.position = Vector3(-0.48 * sc, 1.5 * sc, 0)
		body.add_child(arm_l)
		_mi(arm_l, _bx(0.18 * sc, 0.8 * sc, 0.18 * sc), Vector3(0, -0.35 * sc, 0), col.darkened(0.1))
		arm_r = Node3D.new()
		arm_r.position = Vector3(0.48 * sc, 1.5 * sc, 0)
		body.add_child(arm_r)
		_mi(arm_r, _bx(0.18 * sc, 0.8 * sc, 0.18 * sc), Vector3(0, -0.35 * sc, 0), col.darkened(0.1))
		var eye := Color(1.0, 0.2, 0.1)
		if kind == "skeleton":
			eye = Color(0.3, 0.9, 1.0)
		_mi(body, _bx(0.08 * sc, 0.06 * sc, 0.05 * sc), Vector3(-0.1 * sc, 1.9 * sc, -0.24 * sc), eye)
		_mi(body, _bx(0.08 * sc, 0.06 * sc, 0.05 * sc), Vector3(0.1 * sc, 1.9 * sc, -0.24 * sc), eye)
		if boss_id == 1:
			for sx2 in [-1.0, 1.0]:
				_mi(body, _bx(0.12 * sc, 0.7 * sc, 0.12 * sc), Vector3(sx2 * 0.35 * sc, 2.35 * sc, 0), Color(0.25, 0.18, 0.08))
		elif boss_id == 2:
			_mi(body, _bx(1.2 * sc, 0.5 * sc, 0.7 * sc), Vector3(0, 1.75 * sc, 0), Color(0.38, 0.38, 0.42))
		elif boss_id == 3:
			for sx3 in [-1.0, 1.0]:
				_mi(body, _bx(1.4 * sc, 0.05 * sc, 0.9 * sc), Vector3(sx3 * 1.0 * sc, 1.7 * sc, 0.2 * sc), Color(0.75, 0.9, 1.0))
	if boss_id > 0:
		tele_mesh = MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 1.0
		cm.bottom_radius = 1.0
		cm.height = 0.1
		cm.radial_segments = 20
		cm.rings = 1
		tele_mesh.mesh = cm
		var tm := StandardMaterial3D.new()
		tm.albedo_color = Color(1.0, 0.2, 0.1, 0.4)
		tm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tele_mesh.material_override = tm
		tele_mesh.visible = false
		tele_mesh.top_level = true
		add_child(tele_mesh)


func _move(dir: Vector3, speed: float, delta: float) -> void:
	if dir.length() < 0.001:
		return
	var d: Vector3 = dir.normalized()
	var np: Vector3 = position + d * speed * delta
	np.y = y
	np = world.resolve(np, 0.45 * sc)
	var gy: float = world.ground_y(np, y)
	if gy - y > 1.0:
		return
	if not world.in_mine and world.terrain_y(np.x, np.z) < -1.2:
		return
	y = gy
	position = Vector3(np.x, y, np.z)
	rotation.y = lerp_angle(rotation.y, atan2(-d.x, -d.z), minf(1.0, delta * 8.0))
	walk_t += delta * speed * 1.6


func _process(delta: float) -> void:
	if dead or Game.paused:
		return
	if flash > 0.0:
		flash -= delta
		scale = Vector3.ONE * (1.0 + clampf(flash, 0.0, 0.15))
	var to: Vector3 = player.position - position
	to.y = 0.0
	var dist: float = to.length()
	cd -= delta
	if passive:
		_passive(delta, to, dist)
	else:
		_hostile(delta, to, dist)
	if body:
		body.position.y = absf(sin(walk_t)) * 0.06 * sc
		var sw: float = sin(walk_t) * 0.6
		if arm_l:
			arm_l.rotation.x = sw
		if arm_r and windup <= 0.0:
			arm_r.rotation.x = -sw
	if boss_id > 0 and tele > 0.0:
		pass


func _passive(delta: float, to: Vector3, dist: float) -> void:
	if flee_t > 0.0:
		flee_t -= delta
		_move(-to, spd, delta)
		return
	wander_t -= delta
	if wander_t <= 0.0:
		wander_t = randf_range(2.0, 5.0)
		wander_dir = Vector3.ZERO if randf() < 0.4 else Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
	if dist < 9.0:
		flee_t = 3.0
	_move(wander_dir, spd * 0.35, delta)


func _hostile(delta: float, to: Vector3, dist: float) -> void:
	if player.dead:
		return
	if not engaged and dist < aggro_r:
		engaged = true
	if engaged and dist > aggro_r * 1.8 and boss_id == 0:
		engaged = false
	if not engaged:
		return
	var reach: float = 1.5 * sc * 0.6 + 1.0
	if boss_id > 0:
		_boss_logic(delta, to, dist)
	if windup > 0.0:
		windup -= delta
		if arm_r:
			arm_r.rotation.x = -1.8
		if windup <= 0.0:
			if dist < reach + 0.7:
				player.take_damage(dmg)
			cd = 1.1
		return
	if tele > 0.0:
		return
	if dist > reach:
		_move(to, spd, delta)
	elif cd <= 0.0:
		windup = 0.45
		rotation.y = atan2(-to.x, -to.z)


func _boss_logic(delta: float, to: Vector3, dist: float) -> void:
	if tele > 0.0:
		tele -= delta
		if tele_mesh:
			tele_mesh.visible = true
			tele_mesh.global_position = Vector3(position.x, y + 0.08, position.z)
			var r: float = 6.0
			tele_mesh.scale = Vector3(r, 1.0, r)
		if tele <= 0.0:
			if tele_mesh:
				tele_mesh.visible = false
			if tele_kind == "slam" and dist < 6.0 and absf(player.position.y - y) < 2.5:
				player.take_damage(dmg * 1.4)
			cd = 0.8
		return
	move_t -= delta
	if move_t > 0.0:
		return
	var moves: Array = def["moves"]
	var mv: String = moves[randi() % moves.size()]
	move_t = randf_range(4.0, 6.5)
	match mv:
		"slam":
			tele = 1.2
			tele_kind = "slam"
		"summon":
			var cnt: int = 0
			for e in main.enemies:
				if is_instance_valid(e) and not e.dead and e.boss_id == 0 and not e.passive:
					cnt += 1
			if cnt < 4:
				for i in range(2):
					var a: float = randf() * TAU
					main.spawn_enemy("rotter", position + Vector3(cos(a) * 4.0, 0, sin(a) * 4.0))
		"throw":
			_shoot(to, 1, 0.0, dmg * 0.8, 16.0)
		"volley":
			_shoot(to, 3, 0.28, dmg * 0.5, 20.0)


func _shoot(to: Vector3, n: int, spread: float, d: float, speed: float) -> void:
	var base: float = atan2(to.x, to.z)
	for i in range(n):
		var a: float = base + (i - (n - 1) * 0.5) * spread
		var pr := Projectile.new()
		pr.dir = Vector3(sin(a), 0.0, cos(a))
		pr.speed = speed
		pr.dmg = d
		pr.player = player
		pr.position = position + Vector3(0, 1.8 * sc, 0)
		get_parent().add_child(pr)


func take_damage(d: float) -> void:
	if dead:
		return
	hp -= d
	flash = 0.15
	if passive:
		flee_t = 5.0
	else:
		engaged = true
	if hp <= 0.0:
		dead = true
		if tele_mesh:
			tele_mesh.visible = false
		main.enemy_died(self)
		queue_free()

class_name Player
extends Node3D
# Игрок: движение, камера от третьего лица, бой, добыча, взаимодействие.

var main: Node = null
var world: World = null
var builder: Builder = null

var yaw: float = 0.0
var pitch: float = -0.35
var face: float = 0.0
var vy: float = 0.0
var grounded: bool = true
var hp: float = 100.0
var stamina: float = 100.0
var hunger: float = 80.0
var dead: bool = false
var atk_cd: float = 0.0
var hit_timer: float = -1.0
var swing: float = 0.0
var invuln: float = 0.0
var hurt_flash: float = 0.0
var move_vec: Vector2 = Vector2.ZERO
var jump_req: bool = false
var attack_held: bool = false
var cam: Camera3D
var pivot: Node3D
var arm: Node3D
var model: Node3D
var torch_light: OmniLight3D
var interact: Dictionary = {}
var _scan_t: float = 0.0
var spawn_point: Vector3 = Vector3(0, 0, 0)
var last_surface: Vector3 = Vector3.ZERO


func setup(m: Node, w: World) -> void:
	main = m
	world = w
	pivot = Node3D.new()
	add_child(pivot)
	pivot.top_level = true
	cam = Camera3D.new()
	cam.fov = 70.0
	cam.near = 0.15
	cam.far = 400.0
	cam.current = true
	pivot.add_child(cam)
	model = Node3D.new()
	add_child(model)
	var skin := Color(0.9, 0.72, 0.55)
	var cloth := Color(0.22, 0.38, 0.55)
	_part(model, _bx(0.6, 0.8, 0.35), Vector3(0, 1.15, 0), cloth)
	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.23
	sph.height = 0.46
	sph.radial_segments = 8
	sph.rings = 4
	head.mesh = sph
	head.position = Vector3(0, 1.78, 0)
	head.material_override = _m(skin)
	model.add_child(head)
	_part(model, _bx(0.2, 0.7, 0.2), Vector3(-0.17, 0.35, 0), Color(0.3, 0.25, 0.2))
	_part(model, _bx(0.2, 0.7, 0.2), Vector3(0.17, 0.35, 0), Color(0.3, 0.25, 0.2))
	_part(model, _bx(0.16, 0.7, 0.16), Vector3(-0.4, 1.1, 0), skin)
	arm = Node3D.new()
	arm.position = Vector3(0.4, 1.5, 0)
	model.add_child(arm)
	_part(arm, _bx(0.16, 0.7, 0.16), Vector3(0, -0.3, 0), skin)
	_part(arm, _bx(0.08, 0.9, 0.08), Vector3(0, -0.6, -0.3), Color(0.45, 0.3, 0.15))
	torch_light = OmniLight3D.new()
	torch_light.position = Vector3(0, 2.2, 0)
	torch_light.light_color = Color(1.0, 0.75, 0.45)
	torch_light.light_energy = 1.2
	torch_light.omni_range = 14.0
	torch_light.visible = false
	add_child(torch_light)
	hp = Game.max_hp()
	stamina = Game.max_stamina()


func _bx(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b


func _m(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m


func _part(parent: Node3D, mesh: Mesh, pos: Vector3, col: Color) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = _m(col)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func add_look(dx: float, dy: float) -> void:
	var s: float = float(Game.settings.get("look", 1.0))
	yaw -= dx * 0.0042 * s
	var inv: float = -1.0 if bool(Game.settings.get("invert", false)) else 1.0
	pitch = clampf(pitch - dy * 0.0036 * s * inv, -1.3, 0.45)


func forward() -> Vector3:
	return Vector3(-sin(face), 0.0, -cos(face))


func cam_forward() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


func _process(delta: float) -> void:
	if Game.paused:
		_update_camera()
		return
	if dead:
		_update_camera()
		return
	invuln = maxf(0.0, invuln - delta)
	hurt_flash = maxf(0.0, hurt_flash - delta * 2.0)
	atk_cd -= delta
	# --- ввод
	var mv: Vector2 = move_vec
	if Input.is_key_pressed(KEY_W):
		mv.y += 1.0
	if Input.is_key_pressed(KEY_S):
		mv.y -= 1.0
	if Input.is_key_pressed(KEY_A):
		mv.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		mv.x += 1.0
	if Input.is_key_pressed(KEY_SPACE):
		jump_req = true
	if Input.is_key_pressed(KEY_J):
		attack_held = true
	mv = mv.limit_length(1.0)
	var fwd_c: Vector3 = Vector3(-sin(yaw), 0, -cos(yaw))
	var right_c: Vector3 = Vector3(cos(yaw), 0, -sin(yaw))
	var dir: Vector3 = right_c * mv.x + fwd_c * mv.y
	var moving: bool = dir.length() > 0.05
	var wading: bool = (not world.in_mine) and world.terrain_y(position.x, position.z) < -0.4
	var sprint: bool = mv.length() > 0.92 and stamina > 4.0 and not wading
	var speed: float = 5.0
	if sprint:
		speed = 7.4
		stamina -= 9.0 * delta
	elif wading:
		speed = 3.0
	if moving:
		face = lerp_angle(face, atan2(-dir.x, -dir.z), minf(1.0, delta * 12.0))
		var step: Vector3 = dir.normalized() * speed * delta * clampf(mv.length(), 0.35, 1.0) * (1.0 if mv.length() > 0.5 else 0.7)
		_try_move(step)
	# --- вертикаль
	var g: float = world.ground_y(position, position.y)
	if jump_req and grounded and stamina > 8.0:
		vy = 6.2
		stamina -= 7.0
		grounded = false
	jump_req = false
	if not grounded:
		vy -= 18.0 * delta
		position.y += vy * delta
		if position.y <= g and vy <= 0.0:
			position.y = g
			vy = 0.0
			grounded = true
	else:
		if position.y > g + 0.01:
			if position.y - g < 0.7:
				position.y = g
			else:
				grounded = false
				vy = 0.0
		else:
			position.y = g
	# --- статы
	var drain: float = 0.17
	hunger = maxf(0.0, hunger - delta * drain)
	var smax: float = Game.max_stamina()
	if not sprint:
		stamina = minf(smax, stamina + (14.0 if hunger > 8.0 else 5.0) * delta)
	var hmax: float = Game.max_hp()
	if hunger > 40.0 and hp < hmax:
		hp = minf(hmax, hp + 0.7 * delta)
	if hunger <= 0.0:
		hp -= 1.2 * delta
		if hp <= 0.0:
			die()
	# --- бой
	if attack_held and atk_cd <= 0.0 and stamina > 5.0 and not build_active():
		start_attack()
	if hit_timer >= 0.0:
		hit_timer -= delta
		swing = clampf(1.0 - hit_timer / 0.25, 0.0, 1.0)
		arm.rotation.x = -swing * 2.0
		if hit_timer <= 0.0:
			hit_timer = -1.0
			arm.rotation.x = 0.0
			do_hit()
	model.rotation.y = face
	model.position.y = absf(sin(Time.get_ticks_msec() * 0.012)) * 0.05 if moving and grounded else 0.0
	# --- свет факела
	var night: bool = main.is_night() if main else false
	torch_light.visible = Game.count("torch") > 0 and (night or world.in_mine)
	# --- контекст взаимодействия
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.15
		interact = _scan_interact()
	_update_camera()


func build_active() -> bool:
	return builder != null and builder.active


func _try_move(step: Vector3) -> void:
	var tried: Array = [step, Vector3(step.x, 0, 0), Vector3(0, 0, step.z)]
	for s in tried:
		var sv: Vector3 = s
		if sv.length() < 0.0001:
			continue
		var np: Vector3 = position + sv
		np = world.resolve(np, 0.42)
		if not world.in_mine and world.terrain_y(np.x, np.z) < -2.2:
			continue
		var gy: float = world.ground_y(np, position.y)
		if grounded and gy - position.y > 0.7:
			continue
		position.x = np.x
		position.z = np.z
		return


func _update_camera() -> void:
	var head: Vector3 = position + Vector3(0, 1.6, 0)
	pivot.global_position = head
	pivot.rotation = Vector3(pitch, yaw, 0.0)
	var dist: float = 5.2 if not world.in_mine else 3.6
	if build_active():
		dist = 6.5
	var b: Basis = Basis.from_euler(Vector3(pitch, yaw, 0.0))
	var back: Vector3 = b.z
	var d: float = dist
	while d > 1.2:
		var wp: Vector3 = head + back * d
		if world.in_mine:
			break
		if wp.y > world.terrain_y(wp.x, wp.z) + 0.5:
			break
		d -= 0.6
	cam.position = Vector3(0, 0, d)


func start_attack() -> void:
	atk_cd = 0.55
	hit_timer = 0.25
	stamina -= 5.0


func do_hit() -> void:
	var fwd: Vector3 = forward()
	# враги
	var best: Enemy = null
	var bd: float = 99.0
	for e in main.enemies:
		if not is_instance_valid(e) or e.dead:
			continue
		var en: Enemy = e
		var off: Vector3 = en.position - position
		off.y = 0.0
		var d: float = off.length() - en.hit_r
		if d < 2.1 and (off.length() < 0.6 or off.normalized().dot(fwd) > 0.15) and d < bd:
			bd = d
			best = en
	if best != null:
		var dmg: float = Game.best_dmg() * Game.dmg_mult() * randf_range(0.9, 1.1)
		best.take_damage(dmg)
		return
	var nd: Dictionary = world.nearest_node(position + fwd * 0.8, 2.0, fwd)
	if nd.is_empty():
		return
	var od: Dictionary = Game.OBJ[str(nd["t"])]
	var kind: String = str(od["tool"])
	var tl: Dictionary = {"tier": 0, "power": 4.0}
	if kind != "hand":
		tl = Game.best_tool(kind)
	else:
		tl = {"tier": 9, "power": 20.0}
	if int(tl["tier"]) < int(od["tier"]):
		Game.note("Нужен инструмент получше: %s" % ("кирка" if kind == "pick" else "топор"))
		return
	var power: float = float(tl["power"]) * Game.harvest_mult() * randf_range(0.9, 1.1)
	if world.hit_node(nd, power):
		var got: PackedStringArray = []
		for dr in od["drops"]:
			var arr: Array = dr
			var n: int = randi_range(int(arr[1]), int(arr[2]))
			if n > 0:
				Game.add_item(str(arr[0]), n)
				got.append("+%d %s" % [n, Game.item_name(str(arr[0]))])
		if got.size() > 0:
			Game.note(", ".join(got))


func take_damage(d: float) -> void:
	if dead or invuln > 0.0:
		return
	var a: float = Game.armor()
	var real: float = d * 100.0 / (100.0 + a * 4.0)
	hp -= real
	invuln = 0.35
	hurt_flash = 1.0
	if hp <= 0.0:
		die()


func die() -> void:
	if dead:
		return
	dead = true
	hp = 0.0
	main.player_died()


func revive(pos: Vector3) -> void:
	dead = false
	hp = Game.max_hp()
	stamina = Game.max_stamina()
	hunger = maxf(hunger, 50.0)
	position = pos
	vy = 0.0
	grounded = true


func eat(id: String) -> void:
	if Game.count(id) <= 0 or not Game.ITEMS.has(id):
		return
	var d: Dictionary = Game.ITEMS[id]
	if not d.has("food"):
		return
	if hunger >= 99.0:
		Game.note("Вы сыты")
		return
	Game.inv[id] = Game.count(id) - 1
	hunger = minf(100.0, hunger + float(d["food"]))
	hp = minf(Game.max_hp(), hp + float(d["heal"]))
	Game.inv_changed.emit()
	Game.note("Съедено: %s" % Game.item_name(id))


# ---------------------------------------------------------------- взаимодействие

func _scan_interact() -> Dictionary:
	if world.in_mine:
		var m: Mine = world.mine
		if m == null:
			return {}
		if Vector2(position.x - m.start_pos.x, position.z - m.start_pos.z).length() < 3.0:
			return {"label": "Выйти", "kind": "exit_mine"}
		if not bool(m.chest["looted"]):
			var cp: Vector3 = m.chest["pos"]
			if Vector2(position.x - cp.x, position.z - cp.z).length() < 3.0:
				return {"label": "Сундук", "kind": "chest"}
		return {}
	for a in world.altars:
		var ap: Vector3 = a["pos"]
		if Vector2(position.x - ap.x, position.z - ap.z).length() < 5.0:
			var bid: int = int(a["id"])
			if Game.trophies.has(bid):
				return {"label": "Алтарь (пуст)", "kind": "none"}
			var bd: Dictionary = Game.BOSSES[bid]
			return {"label": "Призвать: %s" % str(bd["n"]), "kind": "altar", "id": bid}
	for me in world.mine_entries:
		var mp: Vector3 = me["pos"]
		if Vector2(position.x - mp.x, position.z - mp.z).length() < 4.5:
			return {"label": "В шахту", "kind": "mine", "id": int(me["id"])}
	var bed: int = world.find_piece_of(position, "bed", 3.5)
	if bed >= 0:
		return {"label": "Кровать", "kind": "bed", "id": bed}
	if Game.count("meat_raw") > 0 and world.station_near(position, "fire", 3.5):
		return {"label": "Жарить мясо", "kind": "cook"}
	return {}


func do_interact() -> void:
	if interact.is_empty():
		return
	var k: String = str(interact["kind"])
	match k:
		"exit_mine":
			main.exit_mine()
		"mine":
			main.enter_mine(int(interact["id"]))
		"altar":
			main.summon_boss(int(interact["id"]))
		"chest":
			main.open_chest()
		"bed":
			main.use_bed(int(interact["id"]))
		"cook":
			var n: int = Game.count("meat_raw")
			Game.inv["meat_raw"] = 0
			Game.add_item("meat_cooked", n)
			Game.note("Приготовлено мяса: %d" % n)
	interact = {}
	_scan_t = 0.0

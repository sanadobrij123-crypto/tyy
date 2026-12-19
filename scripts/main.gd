extends Node3D
# Главный сценарий: сборка игры, день/ночь, спавн существ, боссы, шахты, сохранение.

const DAY_LENGTH: float = 660.0

var world: World
var player: Player
var builder: Builder
var hud: TouchHud
var panels: Panels
var sun: DirectionalLight3D
var env: Environment
var enemies: Array = []
var ents: Node3D
var time_of_day: float = 0.3
var day_count: int = 1
var world_seed: int = 1337
var spawn_t: float = 2.0
var save_t: float = 0.0
var bosses: Dictionary = {}
var home_spawn: Vector3 = Vector3(0, 0, 0)
var saved_entry: Vector3 = Vector3.ZERO
var test_mode: bool = false


func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	test_mode = OS.has_environment("MISTY_TEST")
	var save: Dictionary = {}
	if Game.has_save() and not test_mode:
		save = Game.read_save()
	world_seed = int(save.get("seed", 1337))
	_make_env()
	world = World.new()
	world.name = "World"
	add_child(world)
	world.setup(world_seed)
	ents = Node3D.new()
	ents.name = "Entities"
	add_child(ents)
	player = Player.new()
	player.name = "Player"
	add_child(player)
	player.setup(self, world)
	builder = Builder.new()
	add_child(builder)
	builder.setup(world, player)
	player.builder = builder
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	hud = TouchHud.new()
	hud.main = self
	hud.player = player
	hud.builder = builder
	layer.add_child(hud)
	panels = Panels.new()
	panels.main = self
	add_child(panels)
	apply_settings()
	_load_or_start(save)
	hud.boss = null
	if test_mode:
		var st: Node = load("res://scripts/selftest.gd").new()
		st.main = self
		add_child(st)


func _load_or_start(save: Dictionary) -> void:
	var start := Vector3(0, 0, 0)
	if save.is_empty():
		start = Vector3(2.0, 0, 2.0)
		Game.reset_progress()
		time_of_day = 0.3
		day_count = 1
	else:
		world.deserialize(save.get("world", {}))
		var inv: Dictionary = save.get("inv", {})
		Game.inv.clear()
		for k in inv.keys():
			Game.inv[str(k)] = int(inv[k])
		Game.trophies.clear()
		var tr: Array = save.get("trophies", [])
		for t in tr:
			Game.trophies[int(t)] = true
		time_of_day = float(save.get("time", 0.3))
		day_count = int(save.get("day", 1))
		var pp: Array = save.get("pos", [2.0, 0.0, 2.0])
		start = Vector3(float(pp[0]), 0.0, float(pp[2]))
		player.hp = float(save.get("hp", Game.max_hp()))
		player.hunger = float(save.get("hunger", 80.0))
		var sp: Array = save.get("spawn", [])
		if sp.size() == 3:
			home_spawn = Vector3(float(sp[0]), 0.0, float(sp[2]))
	world.load_blocking(start, 1)
	start.y = world.terrain_y(start.x, start.z)
	player.position = start
	player.last_surface = start
	if save.is_empty():
		Game.note("Добро пожаловать в Мглистый Край!")
		Game.note("Бейте деревья и собирайте камни. Откройте «Дом» и «Крафт».")
	world.load_blocking(start, 2)


func new_game(new_seed: int = -1) -> void:
	Game.delete_save()
	for e in enemies:
		if is_instance_valid(e):
			e.queue_free()
	enemies.clear()
	bosses.clear()
	hud.boss = null
	if world.in_mine:
		world.exit_mine()
	if new_seed > 0:
		world_seed = new_seed
	world.finish_tasks()
	world.clear_all_chunks()
	world.destroyed.clear()
	for pid in world.pieces.keys().duplicate():
		world.remove_piece(int(pid))
	world.pieces_by_chunk.clear()
	world.occupied.clear()
	world.setup(world_seed)
	home_spawn = Vector3.ZERO
	_load_or_start({})
	player.revive(player.position)
	player.hunger = 80.0


# ---------------------------------------------------------------- окружение

func _make_env() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.fog_enabled = true
	env.fog_sky_affect = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = false
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(sun)


func apply_settings() -> void:
	var s: Dictionary = Game.settings
	Engine.max_fps = int(s["fps"])
	var vp: Viewport = get_viewport()
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = float(s["scale"])
	vp.msaa_3d = Viewport.MSAA_DISABLED
	sun.shadow_enabled = bool(s["shadows"])
	sun.directional_shadow_max_distance = 70.0
	world.view_radius = int(s["view"])
	world.terrain_res = int(s["tres"])
	world.tree_density = float(s["density"])
	world.shadows_on = bool(s["shadows"])
	_update_env()


func is_night() -> bool:
	var e: float = sin((time_of_day - 0.25) * TAU)
	return e < 0.05


func _update_env() -> void:
	var e: float = sin((time_of_day - 0.25) * TAU)
	var day: float = clampf(e * 1.6, 0.0, 1.0)
	var twi: float = 1.0 - clampf(absf(e) * 4.0, 0.0, 1.0)
	var fog_col: Color = Color(0.03, 0.04, 0.09).lerp(Color(0.62, 0.76, 0.9), day)
	fog_col = fog_col.lerp(Color(0.9, 0.55, 0.35), twi * 0.5)
	var view_m: float = float(Game.settings["view"]) * Game.CHUNK
	if world and world.in_mine:
		env.background_color = Color(0, 0, 0)
		env.fog_light_color = Color(0.02, 0.02, 0.03)
		env.fog_density = 0.045
		env.ambient_light_color = Color(0.4, 0.4, 0.5)
		env.ambient_light_energy = 0.35
		sun.light_energy = 0.0
		return
	env.background_color = fog_col
	env.fog_light_color = fog_col
	env.fog_density = 2.7 / maxf(view_m, 60.0)
	env.ambient_light_color = Color(0.2, 0.25, 0.45).lerp(Color(0.8, 0.85, 0.95), day)
	env.ambient_light_energy = lerpf(0.35, 0.7, day)
	sun.rotation = Vector3(-(time_of_day - 0.25) * TAU, deg_to_rad(-40.0), 0.0)
	sun.light_energy = 1.15 * day
	sun.light_color = Color(1.0, 0.8, 0.6).lerp(Color(1.0, 0.97, 0.92), clampf(day * 1.5, 0.0, 1.0))


# ---------------------------------------------------------------- цикл

func _process(delta: float) -> void:
	if Game.paused:
		return
	if not player.dead:
		var prev: float = time_of_day
		time_of_day += delta / DAY_LENGTH
		if time_of_day >= 1.0:
			time_of_day -= 1.0
			day_count += 1
		if prev < 0.25 and time_of_day >= 0.25:
			Game.note("Наступило утро")
		_update_env()
	world.update_stream(player.position, player.cam_forward(), delta)
	_spawner(delta)
	_boss_watch()
	save_t += delta
	if save_t > 90.0:
		save_t = 0.0
		save_game()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if panels.is_open():
			panels.close_panel()
		else:
			panels.open("game")
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()
		get_tree().quit()
	elif what == NOTIFICATION_APPLICATION_PAUSED:
		save_game()


func open_panel(p: String) -> void:
	panels.open(p)


# ---------------------------------------------------------------- существа

func spawn_enemy(k: String, pos: Vector3, boss: int = 0) -> Enemy:
	var e := Enemy.new()
	ents.add_child(e)
	var gy: float = world.ground_y(pos, pos.y + 2.0)
	e.setup(k, Vector3(pos.x, gy, pos.z), self, world, player, boss)
	enemies.append(e)
	return e


func _spawner(delta: float) -> void:
	for i in range(enemies.size() - 1, -1, -1):
		var e: Variant = enemies[i]
		if not is_instance_valid(e) or e.dead:
			enemies.remove_at(i)
	if world.in_mine or player.dead:
		return
	spawn_t -= delta
	if spawn_t > 0.0:
		return
	spawn_t = 2.5
	var cap: int = int(Game.settings["enemies"])
	var count: int = 0
	for e in enemies:
		if not is_instance_valid(e):
			continue
		var en: Enemy = e
		if en.boss_id > 0:
			continue
		count += 1
		var d: float = Vector2(en.position.x - player.position.x, en.position.z - player.position.z).length()
		if d > 95.0:
			en.queue_free()
			en.dead = true
	if count >= cap:
		return
	var ang: float = randf() * TAU
	var dist: float = randf_range(30.0, 58.0)
	var px: float = player.position.x + cos(ang) * dist
	var pz: float = player.position.z + sin(ang) * dist
	var v: Vector2 = world.hb(px, pz)
	var b: int = int(v.y)
	if v.x < 0.4:
		return
	var night: bool = is_night()
	var r: float = randf()
	var kind: String = ""
	var dd: float = Vector2(px, pz).length() / Game.WORLD_R
	match b:
		0:
			if r < 0.5:
				kind = "boar" if randf() < 0.6 else "deer"
			elif night and r < 0.85:
				kind = "rotter"
		1:
			if night:
				kind = "rotter" if r < 0.6 else ("troll" if dd > 0.3 and r < 0.8 else "wolf")
			elif r < 0.4:
				kind = "deer" if randf() < 0.6 else "boar"
			elif r < 0.55 and dd > 0.25:
				kind = "wolf"
		2:
			if night or r < 0.5:
				kind = "marsh"
		3:
			if r < 0.6:
				kind = "wolf"
			elif night:
				kind = "rotter"
		4:
			if r < 0.5:
				kind = "wolf"
	if kind != "":
		spawn_enemy(kind, Vector3(px, v.x, pz))


func enemy_died(e: Enemy) -> void:
	var got: PackedStringArray = []
	if e.boss_id > 0:
		var bd: Dictionary = Game.BOSSES[e.boss_id]
		Game.trophies[e.boss_id] = true
		Game.add_item(str(bd["trophy"]), 1)
		got.append(Game.item_name(str(bd["trophy"])))
		var loot: Dictionary = bd["loot"]
		for k in loot.keys():
			Game.add_item(str(k), int(loot[k]))
			got.append("%s x%d" % [Game.item_name(str(k)), int(loot[k])])
		Game.note("%s повержен!" % str(bd["n"]))
		Game.note("Новая сила — %s" % str(bd["power"]))
		bosses.erase(e.boss_id)
		hud.boss = null
		if Game.trophies.size() >= 3:
			Game.note("Все три стража пали. Мглистый Край свободен!")
		player.hp = minf(Game.max_hp(), player.hp + 30.0)
	else:
		var drops: Array = e.def["drops"]
		for dr in drops:
			var arr: Array = dr
			if randf() <= float(arr[3]):
				var n: int = randi_range(int(arr[1]), int(arr[2]))
				if n > 0:
					Game.add_item(str(arr[0]), n)
					got.append("%d %s" % [n, Game.item_name(str(arr[0]))])
	if got.size() > 0:
		Game.note("Добыча: " + ", ".join(got))


# ---------------------------------------------------------------- боссы

func summon_boss(id: int) -> void:
	if bosses.has(id):
		Game.note("Страж уже здесь!")
		return
	var bd: Dictionary = Game.BOSSES[id]
	var req: int = int(bd["req"])
	if req > 0 and not Game.trophies.has(req):
		var pb: Dictionary = Game.BOSSES[req]
		Game.note("Сначала победите: %s" % str(pb["n"]))
		return
	var off: Dictionary = bd["off"]
	if not Game.can_afford(off):
		Game.note("Нужно подношение: %s" % Game.cost_text(off))
		return
	Game.pay(off)
	var altar_pos: Vector3 = Vector3.ZERO
	for a in world.altars:
		if int(a["id"]) == id:
			altar_pos = a["pos"]
	var away: Vector3 = (altar_pos - player.position)
	away.y = 0.0
	away = away.normalized() if away.length() > 0.1 else Vector3(1, 0, 0)
	var e: Enemy = spawn_enemy("boss", altar_pos + away * 7.0, id)
	bosses[id] = e
	hud.boss = e
	Game.note("%s пробуждается!" % str(bd["n"]))


func _boss_watch() -> void:
	for id in bosses.keys():
		var e: Variant = bosses[id]
		if not is_instance_valid(e) or e.dead:
			bosses.erase(id)
			continue
		var d: float = Vector2(e.position.x - player.position.x, e.position.z - player.position.z).length()
		if d > 120.0 or player.dead:
			var bd: Dictionary = Game.BOSSES[id]
			var off: Dictionary = bd["off"]
			for k in off.keys():
				Game.add_item(str(k), int(off[k]))
			e.dead = true
			e.queue_free()
			bosses.erase(id)
			hud.boss = null
			if not player.dead:
				Game.note("Страж ушёл. Подношение возвращено.")


# ---------------------------------------------------------------- шахты

func enter_mine(idx: int) -> void:
	var me: Dictionary = world.mine_entries[idx]
	saved_entry = me["pos"]
	player.last_surface = saved_entry
	for e in enemies:
		if is_instance_valid(e):
			e.queue_free()
	enemies.clear()
	bosses.clear()
	hud.boss = null
	builder.stop()
	var sp: Vector3 = world.enter_mine(idx)
	player.position = sp
	player.vy = 0.0
	player.grounded = true
	for p in world.mine.skel_spots:
		var pos: Vector3 = p
		spawn_enemy("skeleton", pos)
	_update_env()
	Game.note("В шахте тьма. Факел поможет (крафт: дерево + смола).")


func exit_mine() -> void:
	for e in enemies:
		if is_instance_valid(e):
			e.queue_free()
	enemies.clear()
	world.exit_mine()
	var pos: Vector3 = saved_entry + Vector3(0, 0, 5.0)
	world.load_blocking(pos, 1)
	pos.y = world.terrain_y(pos.x, pos.z)
	player.position = pos
	player.vy = 0.0
	_update_env()


func open_chest() -> void:
	var m: Mine = world.mine
	if m == null or bool(m.chest["looted"]):
		return
	m.chest["looted"] = true
	var cv: Node3D = m.chest["vis"]
	cv.queue_free()
	var loot: Dictionary = {"iron_ore": randi_range(4, 8), "coal": randi_range(3, 6), "copper_ore": randi_range(2, 4), "hide": randi_range(1, 3), "resin": randi_range(1, 3)}
	var parts: PackedStringArray = []
	for k in loot.keys():
		Game.add_item(str(k), int(loot[k]))
		parts.append("%s x%d" % [Game.item_name(str(k)), int(loot[k])])
	Game.note("Сундук: " + ", ".join(parts))


# ---------------------------------------------------------------- кровать, смерть

func use_bed(pid: int) -> void:
	var pd: Dictionary = world.pieces[pid]
	var pp: Vector3 = pd["pos"]
	home_spawn = pp
	if is_night():
		time_of_day = 0.27
		day_count += 1
		player.hp = Game.max_hp()
		Game.note("Вы выспались. Утро! Точка возрождения сохранена.")
	else:
		Game.note("Точка возрождения сохранена. Спать можно ночью.")
	save_game()


func player_died() -> void:
	Game.note("Вы погибли. Часть сил вернётся у точки возрождения.")
	for id in bosses.keys():
		var e: Variant = bosses[id]
		if is_instance_valid(e):
			var bd: Dictionary = Game.BOSSES[id]
			var off: Dictionary = bd["off"]
			for k in off.keys():
				Game.add_item(str(k), int(off[k]))
			e.dead = true
			e.queue_free()
	bosses.clear()
	hud.boss = null
	builder.stop()
	await get_tree().create_timer(2.5).timeout
	if world.in_mine:
		for e2 in enemies:
			if is_instance_valid(e2):
				e2.queue_free()
		enemies.clear()
		world.exit_mine()
	var pos: Vector3 = home_spawn + Vector3(0, 0, 1.5)
	world.load_blocking(pos, 1)
	pos.y = world.ground_y(pos, pos.y + 5.0)
	player.revive(pos)
	player.hunger = 60.0
	_update_env()


# ---------------------------------------------------------------- сохранение

func save_game() -> void:
	if player == null or player.dead:
		return
	var p: Vector3 = player.position
	if world.in_mine:
		p = saved_entry + Vector3(0, 0, 5.0)
	var tr: Array = []
	for k in Game.trophies.keys():
		tr.append(int(k))
	var d: Dictionary = {
		"seed": world_seed,
		"pos": [p.x, p.y, p.z],
		"hp": player.hp,
		"hunger": player.hunger,
		"inv": Game.inv,
		"trophies": tr,
		"time": time_of_day,
		"day": day_count,
		"spawn": [home_spawn.x, home_spawn.y, home_spawn.z],
		"world": world.serialize(),
	}
	Game.write_save(d)
	Game.save_settings()

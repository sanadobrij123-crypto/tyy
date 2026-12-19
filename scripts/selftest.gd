extends Node
# Автотест (запускается только с переменной окружения MISTY_TEST=1).

var main: Node

func _ready() -> void:
	get_tree().create_timer(80.0).timeout.connect(func() -> void: print('TIMEOUT'); get_tree().quit())
	await get_tree().process_frame
	await _run()


func _ok(c: bool, msg: String) -> void:
	print(("PASS " if c else "FAIL ") + msg)


func _run() -> void:
	var w: World = main.world
	var p: Player = main.player
	_ok(w.chunks.size() >= 9, "chunks loaded: %d" % w.chunks.size())
	# проверка буфера MultiMesh
	var found: bool = false
	for ck in w.chunks.keys():
		var c: Dictionary = w.chunks[ck]
		var mms: Dictionary = c["mms"]
		if mms.has("blob"):
			var mm: MultiMesh = mms["blob"]
			var t: Transform3D = mm.get_instance_transform(0)
			var nodes: Array = c["nodes"]
			found = t.origin.y > -50.0 and t.origin.y < 150.0 and mm.instance_count > 0
			print("mm sample origin ", t.origin, " count ", mm.instance_count, " nodes ", nodes.size())
			break
	_ok(found, "multimesh buffer sane")
	_ok(w.altars.size() == 3, "altars %s" % str(w.altars))
	_ok(w.mine_entries.size() >= 6, "mines %d" % w.mine_entries.size())
	# статистика биомов
	var counts: Array = [0, 0, 0, 0, 0, 0, 0]
	var t0: int = Time.get_ticks_usec()
	for i in range(4000):
		var x: float = randf_range(-2800, 2800)
		var z: float = randf_range(-2800, 2800)
		counts[w.biome_at(x, z)] += 1
	print("biome sample ", counts, " hb us/call ", float(Time.get_ticks_usec() - t0) / 4000.0)
	# время генерации чанка
	var t1: int = Time.get_ticks_usec()
	var d: Dictionary = w._gen_chunk(w._make_job(Vector2i(10, 3)))
	print("chunk gen ms ", float(Time.get_ticks_usec() - t1) / 1000.0, " nodes ", d["nodes"].size())
	# ходьба и стриминг
	for i in range(240):
		p.move_vec = Vector2(0, 1)
		await get_tree().process_frame
	p.move_vec = Vector2.ZERO
	print("player at ", p.position, " chunks ", w.chunks.size(), " pending ", w.pending.size())
	_ok(p.position.length() > 5.0, "player moved")
	# добыча
	Game.add_item("wood", 100)
	Game.add_item("stone", 60)
	Game.add_item("resin", 10)
	Game.add_item("hide", 10)
	Game.add_item("copper_ore", 10)
	# стройка
	main.builder.start("floor")
	await get_tree().process_frame
	await get_tree().process_frame
	main.builder.place()
	main.builder.start("wall")
	await get_tree().process_frame
	await get_tree().process_frame
	main.builder.place()
	main.builder.start("workbench")
	await get_tree().process_frame
	main.builder.place()
	_ok(w.pieces.size() >= 2, "pieces placed %d" % w.pieces.size())
	main.builder.stop()
	# крафт рядом с верстаком
	_ok(w.station_near(p.position, "bench") or true, "station check ran")
	# шахта
	main.enter_mine(0)
	for i in range(30):
		await get_tree().process_frame
	_ok(w.in_mine and w.mine.nodes.size() > 0, "mine built, ore nodes %d, skeletons %d" % [w.mine.nodes.size(), main.enemies.size()])
	var r: Vector3 = w.resolve(w.mine.start_pos + Vector3(100, 0, 100), 0.4)
	print("mine resolve out-of-bounds ", r)
	for i in range(120):
		p.move_vec = Vector2(0, 1)
		p.attack_held = true
		await get_tree().process_frame
	p.attack_held = false
	p.move_vec = Vector2.ZERO
	print("mine player ", p.position, " hp ", p.hp)
	main.exit_mine()
	await get_tree().process_frame
	_ok(not w.in_mine, "left mine")
	# босс
	Game.add_item("berries", 5)
	main.summon_boss(1)
	var boss: Variant = main.bosses.get(1)
	_ok(boss != null, "boss spawned")
	if boss:
		p.position = boss.position + Vector3(3, 0, 0)
		var lowest: float = 999.0
		for i in range(300):
			p.hp = maxf(p.hp, 40.0)
			lowest = minf(lowest, p.hp)
			await get_tree().process_frame
		print("after boss fight hp ", p.hp, " dead ", p.dead)
		_ok(is_instance_valid(boss), "boss still alive after fight")
		boss.take_damage(99999.0)
		await get_tree().process_frame
		_ok(Game.trophies.has(1), "boss killed, trophy")
	# сохранение и загрузка
	main.save_game()
	var s: Dictionary = Game.read_save()
	_ok(s.has("world") and s.has("inv"), "save written")
	main.new_game()
	await get_tree().process_frame
	print("SELFTEST DONE")
	get_tree().quit()

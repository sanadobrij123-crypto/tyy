class_name Builder
extends Node3D
# Режим строительства: призрак детали перед игроком, привязка к сетке 4 м.

const CELL: float = 4.0
const MAX_PIECES: int = 700

var world: World = null
var player: Player = null
var active: bool = false
var piece: String = "floor"
var level: int = 0
var cur: Dictionary = {}
var valid: bool = false
var ghost: Node3D = null
var ghost_sig: String = ""
var ok_mat: StandardMaterial3D
var bad_mat: StandardMaterial3D


func setup(w: World, p: Player) -> void:
	world = w
	player = p
	ok_mat = _gm(Color(0.3, 1.0, 0.4, 0.45))
	bad_mat = _gm(Color(1.0, 0.25, 0.25, 0.45))


func _gm(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func start(id: String) -> void:
	piece = id
	active = true
	ghost_sig = ""


func stop() -> void:
	active = false
	if ghost:
		ghost.queue_free()
		ghost = null
	ghost_sig = ""


func change_level(d: int) -> void:
	level = clampi(level + d, 0, 3)
	ghost_sig = ""


func base_y(ci: int, cj: int) -> float:
	var x0: float = ci * CELL
	var z0: float = cj * CELL
	return maxf(maxf(world.terrain_y(x0, z0), world.terrain_y(x0 + CELL, z0)), maxf(world.terrain_y(x0, z0 + CELL), world.terrain_y(x0 + CELL, z0 + CELL)))


func compute() -> Dictionary:
	var def: Dictionary = Game.PIECES[piece]
	var k: String = str(def["k"])
	var target: Vector3 = player.position + player.forward() * 3.6
	var ci: int = floori(target.x / CELL)
	var cj: int = floori(target.z / CELL)
	var out: Dictionary = {"t": piece, "k": k, "lvl": level, "rot": 0, "key": ""}
	if k == "floor":
		var y: float = base_y(ci, cj) + level * 3.0
		out["pos"] = Vector3((ci + 0.5) * CELL, y, (cj + 0.5) * CELL)
		out["key"] = "f:%d:%d:%d" % [ci, cj, level]
	elif k == "wall" or k == "door":
		var cx: float = (ci + 0.5) * CELL
		var cz: float = (cj + 0.5) * CELL
		var lx: float = target.x - cx
		var lz: float = target.z - cz
		var ec: int = ci
		var ej: int = cj
		var rot: int = 0
		if absf(lx) > absf(lz):
			if lx > 0.0:
				ec = ci + 1
			rot = 3
		else:
			if lz > 0.0:
				ej = cj + 1
			rot = 0
		var y2: float = base_y(ec, ej) + level * 3.0
		if rot == 3:
			y2 = maxf(y2, base_y(ec - 1, ej) + level * 3.0)
		else:
			y2 = maxf(y2, base_y(ec, ej - 1) + level * 3.0)
		out["pos"] = Vector3((ec + 0.5) * CELL, y2, (ej + 0.5) * CELL)
		out["rot"] = rot
		out["key"] = "w:%d:%d:%d:%d" % [ec, ej, rot, level]
	else:
		var gy: float = world.ground_y(target, player.position.y + 1.0)
		out["pos"] = Vector3(target.x, gy, target.z)
		out["rot"] = int(roundf(player.face / (PI * 0.5))) & 3
	return out


func is_valid(c: Dictionary) -> bool:
	var def: Dictionary = Game.PIECES[piece]
	if not Game.can_afford(def["c"]):
		return false
	if world.pieces.size() >= MAX_PIECES:
		return false
	var key: String = str(c["key"])
	if key != "" and world.occupied.has(key):
		return false
	var pos: Vector3 = c["pos"]
	if world.terrain_y(pos.x, pos.z) < 0.2 and level == 0:
		return false
	if str(c["k"]) == "furn":
		var near: int = world.nearest_piece(pos, 0.9)
		if near >= 0:
			var pd: Dictionary = world.pieces[near]
			if str(pd["k"]) == "furn":
				return false
	return true


func _process(_delta: float) -> void:
	if not active:
		return
	cur = compute()
	valid = is_valid(cur)
	var pos: Vector3 = cur["pos"]
	var sig: String = "%s|%s|%s|%d" % [piece, str(pos), str(cur["rot"]), int(valid)]
	if sig != ghost_sig:
		ghost_sig = sig
		if ghost:
			ghost.queue_free()
		ghost = Node3D.new()
		add_child(ghost)
		var pd: Dictionary = {"id": -1, "t": piece, "k": cur["k"], "pos": pos, "rot": cur["rot"], "lvl": level, "key": ""}
		for b in world.piece_boxes(pd):
			var bb: AABB = b["a"]
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = bb.size * 1.02
			mi.mesh = bm
			mi.position = bb.position + bb.size * 0.5
			mi.material_override = ok_mat if valid else bad_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ghost.add_child(mi)


func place() -> void:
	if not active or cur.is_empty():
		return
	if not valid:
		if not Game.can_afford(Game.PIECES[piece]["c"]):
			Game.note("Не хватает материалов")
		else:
			Game.note("Сюда нельзя поставить")
		return
	Game.pay(Game.PIECES[piece]["c"])
	world.add_piece(piece, cur["pos"], int(cur["rot"]), int(cur["lvl"]), str(cur["key"]))
	ghost_sig = ""


func demolish() -> void:
	if not active:
		return
	var target: Vector3 = player.position + player.forward() * 3.0
	var pid: int = world.nearest_piece(target, 3.5)
	if pid < 0:
		Game.note("Рядом нечего сносить")
		return
	var pd: Dictionary = world.pieces[pid]
	var cost: Dictionary = Game.PIECES[str(pd["t"])]["c"]
	for k in cost.keys():
		Game.add_item(str(k), int(cost[k]))
	world.remove_piece(pid)
	ghost_sig = ""

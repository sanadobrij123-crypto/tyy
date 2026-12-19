class_name Mine
extends Node3D
# Шахта: случайные комнаты и коридоры на сетке 30x30 клеток по 4 м.

const W: int = 30
const CELL: float = 4.0
const HGT: float = 4.0

var solid := PackedByteArray()
var start_pos: Vector3
var nodes: Array = []
var skel_spots: Array = []
var chest: Dictionary = {}
var rng := RandomNumberGenerator.new()
var y0: float = 0.0


func _open(x: int, y: int) -> void:
	if x >= 1 and y >= 1 and x < W - 1 and y < W - 1:
		solid[y * W + x] = 0


func _is_solid(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= W or y >= W:
		return true
	return solid[y * W + x] == 1


func build(seed_value: int) -> void:
	y0 = Game.MINE_Y
	rng.seed = seed_value
	solid.resize(W * W)
	solid.fill(1)
	var rooms: Array = []
	for t in range(80):
		if rooms.size() >= 9:
			break
		var w: int = rng.randi_range(3, 6)
		var h: int = rng.randi_range(3, 6)
		var x: int = rng.randi_range(2, W - w - 2)
		var y: int = rng.randi_range(2, W - h - 2)
		var r := Rect2i(x, y, w, h)
		var ok: bool = true
		for o in rooms:
			var orr: Rect2i = o
			if r.grow(1).intersects(orr):
				ok = false
		if ok:
			rooms.append(r)
			for yy in range(y, y + h):
				for xx in range(x, x + w):
					_open(xx, yy)
	if rooms.size() < 2:
		rooms = [Rect2i(3, 3, 4, 4), Rect2i(20, 20, 5, 5)]
		for rr in rooms:
			var rect: Rect2i = rr
			for yy in range(rect.position.y, rect.end.y):
				for xx in range(rect.position.x, rect.end.x):
					_open(xx, yy)
	for i in range(1, rooms.size()):
		var a: Rect2i = rooms[i - 1]
		var b: Rect2i = rooms[i]
		var ca: Vector2i = a.position + a.size / 2
		var cb: Vector2i = b.position + b.size / 2
		var sx: int = 1 if cb.x >= ca.x else -1
		var x2: int = ca.x
		while x2 != cb.x:
			_open(x2, ca.y)
			_open(x2, ca.y + 1)
			x2 += sx
		var sy: int = 1 if cb.y >= ca.y else -1
		var y2: int = ca.y
		while y2 != cb.y:
			_open(cb.x, y2)
			_open(cb.x + 1, y2)
			y2 += sy
		_open(cb.x, cb.y)
		_open(cb.x + 1, cb.y)
	var r0: Rect2i = rooms[0]
	var c0: Vector2i = r0.position + r0.size / 2
	start_pos = Vector3(c0.x * CELL + CELL * 0.5, y0, c0.y * CELL + CELL * 0.5)
	var rl: Rect2i = rooms[rooms.size() - 1]
	var cl: Vector2i = rl.position + rl.size / 2
	var open_cells: Array = []
	var edge_cells: Array = []
	for y in range(W):
		for x in range(W):
			if _is_solid(x, y):
				continue
			var cp := Vector3(x * CELL + CELL * 0.5, y0, y * CELL + CELL * 0.5)
			if Vector2(cp.x - start_pos.x, cp.z - start_pos.z).length() < 10.0:
				continue
			open_cells.append(Vector2i(x, y))
			if _is_solid(x - 1, y) or _is_solid(x + 1, y) or _is_solid(x, y - 1) or _is_solid(x, y + 1):
				edge_cells.append(Vector2i(x, y))
	_shuffle(open_cells)
	_shuffle(edge_cells)
	for i in range(mini(10, open_cells.size())):
		var oc: Vector2i = open_cells[i]
		skel_spots.append(Vector3(oc.x * CELL + CELL * 0.5, y0, oc.y * CELL + CELL * 0.5))
	_build_visuals(rooms)
	var ore_types: Array = ["coal", "coal", "coal", "copper", "copper", "tin", "tin", "iron", "iron", "iron", "iron"]
	for i in range(mini(26, edge_cells.size())):
		var ec: Vector2i = edge_cells[i]
		var off := Vector3.ZERO
		if _is_solid(ec.x - 1, ec.y):
			off.x = -1.3
		elif _is_solid(ec.x + 1, ec.y):
			off.x = 1.3
		elif _is_solid(ec.x, ec.y - 1):
			off.z = -1.3
		else:
			off.z = 1.3
		var t: String = ore_types[rng.randi() % ore_types.size()]
		_make_ore(t, Vector3(ec.x * CELL + CELL * 0.5, y0, ec.y * CELL + CELL * 0.5) + off)
	var chp := Vector3(cl.x * CELL + CELL * 0.5, y0, cl.y * CELL + CELL * 0.5)
	var cvis := Node3D.new()
	cvis.position = chp
	add_child(cvis)
	_box(cvis, Vector3(1.4, 0.9, 0.9), Vector3(0, 0.45, 0), Color(0.5, 0.33, 0.15))
	_box(cvis, Vector3(1.5, 0.2, 1.0), Vector3(0, 0.95, 0), Color(0.85, 0.7, 0.2))
	chest = {"pos": chp, "looted": false, "vis": cvis}


func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi() % (i + 1)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _box(parent: Node3D, size: Vector3, pos: Vector3, col: Color, emit: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 1.0
	if emit:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = 1.6
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _build_visuals(rooms: Array) -> void:
	# стены: только клетки породы рядом с пустотой
	var list: Array = []
	for y in range(W):
		for x in range(W):
			if not _is_solid(x, y):
				continue
			var near: bool = false
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					if not _is_solid(x + dx, y + dy):
						near = true
			if near:
				list.append(Vector2i(x, y))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bm := BoxMesh.new()
	bm.size = Vector3(CELL, HGT, CELL)
	mm.mesh = bm
	mm.instance_count = list.size()
	for i in range(list.size()):
		var c: Vector2i = list[i]
		var t := Transform3D(Basis.IDENTITY, Vector3(c.x * CELL + CELL * 0.5, y0 + HGT * 0.5, c.y * CELL + CELL * 0.5))
		mm.set_instance_transform(i, t)
		var g: float = 0.22 + 0.08 * float(((c.x * 7919) ^ (c.y * 104729)) & 15) / 15.0
		mm.set_instance_color(i, Color(g, g * 0.92, g * 0.85))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	# пол и потолок
	var pm := PlaneMesh.new()
	pm.size = Vector2(W * CELL, W * CELL)
	var floor_mi := MeshInstance3D.new()
	floor_mi.mesh = pm
	floor_mi.position = Vector3(W * CELL * 0.5, y0, W * CELL * 0.5)
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.2, 0.17, 0.14)
	fm.roughness = 1.0
	floor_mi.material_override = fm
	floor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(floor_mi)
	var ceil_mi := MeshInstance3D.new()
	ceil_mi.mesh = pm
	ceil_mi.position = Vector3(W * CELL * 0.5, y0 + HGT, W * CELL * 0.5)
	ceil_mi.rotation.x = PI
	ceil_mi.material_override = fm
	ceil_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ceil_mi)
	# выход
	_box(self, Vector3(0.8, 2.4, 0.8), start_pos + Vector3(0, 1.2, 0), Color(0.4, 0.8, 1.0), true)
	# огни в нескольких комнатах
	for i in range(rooms.size()):
		if i % 2 != 0 and i != 0:
			continue
		var rr: Rect2i = rooms[i]
		var cc: Vector2i = rr.position + rr.size / 2
		var l := OmniLight3D.new()
		l.position = Vector3(cc.x * CELL + CELL * 0.5, y0 + 3.0, cc.y * CELL + CELL * 0.5)
		l.light_color = Color(1.0, 0.7, 0.4)
		l.light_energy = 1.4
		l.omni_range = 15.0
		add_child(l)


func _make_ore(t: String, pos: Vector3) -> void:
	var od: Dictionary = Game.OBJ[t]
	var vis := Node3D.new()
	vis.position = pos
	add_child(vis)
	var oc: Color = Color(0.8, 0.5, 0.25)
	if t == "tin":
		oc = Color(0.78, 0.82, 0.88)
	elif t == "coal":
		oc = Color(0.1, 0.1, 0.12)
	elif t == "iron":
		oc = Color(0.6, 0.3, 0.25)
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 6
	sm.rings = 3
	for part in [[Vector3(0, 0.6, 0), Vector3(1.2, 0.9, 1.1), Color(0.4, 0.4, 0.43)], [Vector3(0.5, 1.15, 0.2), Vector3(0.5, 0.4, 0.5), oc], [Vector3(-0.4, 0.9, -0.5), Vector3(0.45, 0.4, 0.45), oc]]:
		var mi := MeshInstance3D.new()
		mi.mesh = sm
		mi.position = part[0]
		mi.scale = part[1]
		var m := StandardMaterial3D.new()
		m.albedo_color = part[2]
		m.roughness = 1.0
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vis.add_child(mi)
	nodes.append({"t": t, "p": pos, "r": float(od["r"]), "hp": float(od["hp"]), "vis": vis, "key": ""})


func nearest_node(p: Vector3, radius: float, fwd: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var bd: float = 99999.0
	for nd in nodes:
		var hp: float = nd["hp"]
		if hp <= 0.0:
			continue
		var np: Vector3 = nd["p"]
		var r: float = nd["r"]
		var off := Vector3(np.x - p.x, 0.0, np.z - p.z)
		var d: float = off.length() - r
		if d < radius and d < bd:
			if off.length() > 0.5 and off.normalized().dot(fwd) < 0.1:
				continue
			bd = d
			best = nd
	return best


func resolve(p: Vector3, rad: float) -> Vector3:
	var ci: int = floori(p.x / CELL)
	var cj: int = floori(p.z / CELL)
	var out: Vector3 = p
	for dj in range(-1, 2):
		for di in range(-1, 2):
			var i: int = ci + di
			var j: int = cj + dj
			if not _is_solid(i, j):
				continue
			var minx: float = i * CELL
			var minz: float = j * CELL
			var qx: float = clampf(out.x, minx, minx + CELL)
			var qz: float = clampf(out.z, minz, minz + CELL)
			var dx: float = out.x - qx
			var dz: float = out.z - qz
			var d2: float = dx * dx + dz * dz
			if d2 < rad * rad and d2 > 0.000001:
				var d: float = sqrt(d2)
				var k: float = (rad - d) / d
				out.x += dx * k
				out.z += dz * k
	for nd in nodes:
		var hp: float = nd["hp"]
		if hp <= 0.0:
			continue
		var np: Vector3 = nd["p"]
		var r: float = nd["r"]
		var ddx: float = out.x - np.x
		var ddz: float = out.z - np.z
		var rr: float = rad + r
		var dd2: float = ddx * ddx + ddz * ddz
		if dd2 < rr * rr and dd2 > 0.000001:
			var dd: float = sqrt(dd2)
			var kk: float = (rr - dd) / dd
			out.x += ddx * kk
			out.z += ddz * kk
	return out

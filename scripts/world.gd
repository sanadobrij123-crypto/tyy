class_name World
extends Node3D
# Большой остров. Мир режется на чанки 40 м; чанки впереди подгружаются в потоке,
# чанки сзади выгружаются. Земля, деревья и руды рисуются MultiMesh (мало draw call'ов).

const CH: float = 40.0
const R: float = 2800.0
const BIOME_COL: Array[Color] = [
	Color(0.36, 0.55, 0.22), # 0 луг
	Color(0.2, 0.4, 0.18),   # 1 лес
	Color(0.3, 0.36, 0.2),   # 2 болото
	Color(0.46, 0.42, 0.4),  # 3 горы
	Color(0.93, 0.95, 1.0),  # 4 снег
	Color(0.78, 0.72, 0.5),  # 5 пляж
	Color(0.2, 0.3, 0.4),    # 6 дно
]

var n_h := FastNoiseLite.new()
var n_d := FastNoiseLite.new()
var n_m := FastNoiseLite.new()
var n_w := FastNoiseLite.new()
var n_f := FastNoiseLite.new()
var world_seed: int = 1337

var chunks: Dictionary = {}
var pending: Dictionary = {}
var results: Dictionary = {}
var mutex := Mutex.new()
var destroyed: Dictionary = {}
var pieces: Dictionary = {}
var pieces_by_chunk: Dictionary = {}
var occupied: Dictionary = {}
var next_piece_id: int = 1
var altars: Array = []
var mine_entries: Array = []
var specials: Dictionary = {}

var in_mine: bool = false
var mine: Mine = null
var chunk_root: Node3D
var water: MeshInstance3D
var view_radius: int = 4
var back_radius: int = 2
var terrain_res: int = 10
var tree_density: float = 1.0
var shadows_on: bool = false
var map_image: Image
var map_ready: bool = false
var map_task: int = -1

var terrain_mat: StandardMaterial3D
var mm_mat: StandardMaterial3D
var mesh_lib: Dictionary = {}
var mat_cache: Dictionary = {}
var _acc: float = 0.0
var last_gen_ms: float = 0.0


func setup(seed_value: int) -> void:
	world_seed = seed_value
	n_h.seed = seed_value
	n_h.frequency = 0.0016
	n_h.fractal_octaves = 4
	n_d.seed = seed_value + 1
	n_d.frequency = 0.03
	n_d.fractal_octaves = 2
	n_m.seed = seed_value + 2
	n_m.frequency = 0.0009
	n_m.fractal_octaves = 3
	n_w.seed = seed_value + 3
	n_w.frequency = 0.0014
	n_w.fractal_octaves = 2
	n_f.seed = seed_value + 4
	n_f.frequency = 0.004
	n_f.fractal_octaves = 2

	if map_task >= 0:
		WorkerThreadPool.wait_for_task_completion(map_task)
		map_task = -1
	map_ready = false
	if chunk_root != null:
		_init_specials()
		map_task = WorkerThreadPool.add_task(_make_map)
		return
	terrain_mat = StandardMaterial3D.new()
	terrain_mat.vertex_color_use_as_albedo = true
	terrain_mat.roughness = 1.0
	terrain_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mm_mat = StandardMaterial3D.new()
	mm_mat.vertex_color_use_as_albedo = true
	mm_mat.roughness = 1.0

	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.18
	trunk.bottom_radius = 0.26
	trunk.height = 1.0
	trunk.radial_segments = 5
	trunk.rings = 1
	trunk.cap_top = false
	trunk.cap_bottom = false
	mesh_lib["trunk"] = trunk
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 1.0
	cone.height = 1.0
	cone.radial_segments = 6
	cone.rings = 1
	cone.cap_top = false
	mesh_lib["cone"] = cone
	var blob := SphereMesh.new()
	blob.radius = 1.0
	blob.height = 2.0
	blob.radial_segments = 6
	blob.rings = 3
	mesh_lib["blob"] = blob

	chunk_root = Node3D.new()
	chunk_root.name = "Chunks"
	add_child(chunk_root)

	water = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1600.0, 1600.0)
	water.mesh = pm
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.1, 0.32, 0.45, 0.72)
	wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wm.roughness = 0.25
	water.material_override = wm
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)

	_init_specials()
	map_task = WorkerThreadPool.add_task(_make_map)


# ---------------------------------------------------------------- рельеф

func hb(x: float, z: float) -> Vector2:
	var len: float = Vector2(x, z).length()
	var d: float = len / R
	var mask: float = 1.0 - smoothstep(0.74, 0.98, d)
	var hills: float = n_h.get_noise_2d(x, z) * 8.0 + n_d.get_noise_2d(x, z) * 1.0
	var mt_raw: float = n_m.get_noise_2d(x + 4000.0, z - 3000.0)
	var mt: float = clampf((mt_raw - 0.05) * 2.4, 0.0, 1.0) * smoothstep(0.10, 0.30, d)
	var wet: float = n_w.get_noise_2d(x, z)
	var h: float = 3.2 + hills + pow(mt, 1.4) * 95.0
	var swamp: float = smoothstep(0.30, 0.45, wet) * (1.0 - clampf(mt * 4.0, 0.0, 1.0)) * smoothstep(0.12, 0.25, d)
	h = lerpf(h, 0.3 + n_d.get_noise_2d(x * 2.0, z * 2.0) * 0.7, swamp)
	var near: float = 1.0 - smoothstep(0.0, 90.0, len)
	h = lerpf(h, 3.4 + hills * 0.15, near)
	h = lerpf(-26.0, h, mask)
	var b: int = 0
	if h < -2.5:
		b = 6
	elif h < 0.7:
		b = 2 if swamp > 0.5 else 5
	elif mt > 0.12 and h > 8.0:
		b = 4 if h > 58.0 else 3
	elif swamp > 0.5:
		b = 2
	elif n_f.get_noise_2d(x, z) > -0.05 or d > 0.5:
		b = 1
	return Vector2(h, float(b))


func height(x: float, z: float) -> float:
	return hb(x, z).x


func terrain_y(x: float, z: float) -> float:
	var cx: int = floori(x / CH)
	var cz: int = floori(z / CH)
	if not chunks.has(Vector2i(cx, cz)):
		return hb(x, z).x
	var c: Dictionary = chunks[Vector2i(cx, cz)]
	var res: int = c["res"]
	var hs: PackedFloat32Array = c["heights"]
	var fx: float = (x - cx * CH) / CH * res
	var fz: float = (z - cz * CH) / CH * res
	var i: int = clampi(floori(fx), 0, res - 1)
	var j: int = clampi(floori(fz), 0, res - 1)
	var u: float = fx - i
	var v: float = fz - j
	var n: int = res + 1
	var h00: float = hs[j * n + i]
	var h10: float = hs[j * n + i + 1]
	var h01: float = hs[(j + 1) * n + i]
	var h11: float = hs[(j + 1) * n + i + 1]
	if u + v <= 1.0:
		return h00 + (h10 - h00) * u + (h01 - h00) * v
	return h11 + (h01 - h11) * (1.0 - u) + (h10 - h11) * (1.0 - v)


func ground_y(p: Vector3, cur_y: float) -> float:
	if in_mine:
		return Game.MINE_Y
	var best: float = terrain_y(p.x, p.z)
	var ck := Vector2i(floori(p.x / CH), floori(p.z / CH))
	if chunks.has(ck):
		var c: Dictionary = chunks[ck]
		var fl: Array = c["floors"]
		for a in fl:
			var bb: AABB = a
			if p.x >= bb.position.x and p.x <= bb.end.x and p.z >= bb.position.z and p.z <= bb.end.z:
				var top: float = bb.end.y
				if top <= cur_y + 0.75 and top > best:
					best = top
	return best


func biome_at(x: float, z: float) -> int:
	return int(hb(x, z).y)


# ---------------------------------------------------------------- спецобъекты

func _init_specials() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed + 77
	altars.clear()
	mine_entries.clear()
	specials.clear()
	var wants: Array = [[1, 0.30, 0.50], [3, 0.45, 0.80], [4, 0.50, 0.85]]
	for i in range(3):
		var w: Array = wants[i]
		var best: Vector3 = Vector3(0, -999, 0)
		var found: bool = false
		for t in range(6000):
			var ang: float = rng.randf() * TAU
			var dd: float = rng.randf_range(float(w[1]), float(w[2])) * R
			var px: float = cos(ang) * dd
			var pz: float = sin(ang) * dd
			var v: Vector2 = hb(px, pz)
			var b: int = int(v.y)
			if i == 0 and b == 1:
				best = Vector3(px, v.x, pz)
				found = true
				break
			if i == 1 and b == 3 and v.x > 14.0 and v.x < 52.0:
				best = Vector3(px, v.x, pz)
				found = true
				break
			if i == 2 and b >= 3 and v.x > best.y:
				best = Vector3(px, v.x, pz)
				found = true
		if not found:
			best = Vector3(R * 0.4 * (i + 1) * 0.5, 5.0, 0.0)
		altars.append({"id": i + 1, "pos": best})
	var tries: int = 0
	while mine_entries.size() < 12 and tries < 8000:
		tries += 1
		var ang2: float = rng.randf() * TAU
		var dd2: float = rng.randf_range(0.3, 0.8) * R
		var px2: float = cos(ang2) * dd2
		var pz2: float = sin(ang2) * dd2
		var v2: Vector2 = hb(px2, pz2)
		if int(v2.y) < 3 or v2.x < 10.0 or v2.x > 70.0:
			continue
		var p3 := Vector3(px2, v2.x, pz2)
		var far: bool = true
		for m in mine_entries:
			var mp: Vector3 = m["pos"]
			if Vector2(mp.x - p3.x, mp.z - p3.z).length() < 220.0:
				far = false
		for a in altars:
			var ap: Vector3 = a["pos"]
			if Vector2(ap.x - p3.x, ap.z - p3.z).length() < 60.0:
				far = false
		if far:
			mine_entries.append({"id": mine_entries.size(), "pos": p3, "seed": rng.randi()})
	for a in altars:
		var ap2: Vector3 = a["pos"]
		_add_special(Vector2i(floori(ap2.x / CH), floori(ap2.z / CH)), {"k": "altar", "id": a["id"], "pos": ap2})
	for m in mine_entries:
		var mp2: Vector3 = m["pos"]
		_add_special(Vector2i(floori(mp2.x / CH), floori(mp2.z / CH)), {"k": "mine", "id": m["id"], "pos": mp2})


func _add_special(ck: Vector2i, d: Dictionary) -> void:
	if not specials.has(ck):
		specials[ck] = []
	var arr: Array = specials[ck]
	arr.append(d)


func _make_map() -> void:
	var size: int = 160
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var cols: Array[Color] = [Color(0.4, 0.62, 0.3), Color(0.2, 0.4, 0.2), Color(0.35, 0.4, 0.28), Color(0.5, 0.46, 0.44), Color(0.95, 0.97, 1.0), Color(0.85, 0.8, 0.58), Color(0.12, 0.25, 0.4)]
	var span: float = R * 1.05
	for py in range(size):
		for px in range(size):
			var wx: float = (float(px) / size - 0.5) * 2.0 * span
			var wz: float = (float(py) / size - 0.5) * 2.0 * span
			var v: Vector2 = hb(wx, wz)
			var c: Color = cols[int(v.y)]
			if int(v.y) == 6 or v.x < 0.0:
				c = Color(0.12, 0.28, 0.45).lerp(Color(0.2, 0.45, 0.6), clampf((v.x + 20.0) / 20.0, 0.0, 1.0))
			else:
				c = c * (0.85 + clampf(v.x / 120.0, 0.0, 0.3))
			img.set_pixel(px, py, c)
	map_image = img
	map_ready = true


# ---------------------------------------------------------------- генерация чанка (поток)

func _pk(arr: PackedFloat32Array, pos: Vector3, scl: Vector3, yaw: float, col: Color) -> int:
	var idx: int = arr.size() / 16
	var b: Basis = Basis(Vector3.UP, yaw) * Basis.from_scale(scl)
	arr.append(b.x.x)
	arr.append(b.y.x)
	arr.append(b.z.x)
	arr.append(pos.x)
	arr.append(b.x.y)
	arr.append(b.y.y)
	arr.append(b.z.y)
	arr.append(pos.y)
	arr.append(b.x.z)
	arr.append(b.y.z)
	arr.append(b.z.z)
	arr.append(pos.z)
	arr.append(col.r)
	arr.append(col.g)
	arr.append(col.b)
	arr.append(1.0)
	return idx


func _pick_type(b: int, roll: float, keep: float, dens: float) -> String:
	var vis: bool = keep < dens
	match b:
		0:
			if roll < 0.10:
				return "birch" if vis else ""
			if roll < 0.16:
				return "bush" if vis else ""
			if roll < 0.22:
				return "rock"
			if roll < 0.235:
				return "boulder"
		1:
			if roll < 0.55:
				return "pine" if vis else ""
			if roll < 0.60:
				return "birch" if vis else ""
			if roll < 0.65:
				return "bush" if vis else ""
			if roll < 0.70:
				return "mushroom" if vis else ""
			if roll < 0.76:
				return "rock"
			if roll < 0.785:
				return "boulder"
			if roll < 0.80:
				return "copper"
		2:
			if roll < 0.22:
				return "dead" if vis else ""
			if roll < 0.30:
				return "mushroom" if vis else ""
			if roll < 0.34:
				return "rock"
			if roll < 0.37:
				return "tin"
		3:
			if roll < 0.06:
				return "pine" if vis else ""
			if roll < 0.22:
				return "boulder"
			if roll < 0.30:
				return "rock"
			if roll < 0.33:
				return "iron"
			if roll < 0.37:
				return "coal"
			if roll < 0.385:
				return "copper"
		4:
			if roll < 0.10:
				return "rock"
			if roll < 0.20:
				return "boulder"
			if roll < 0.23:
				return "iron"
			if roll < 0.25:
				return "coal"
		5:
			if roll < 0.05:
				return "rock"
			if roll < 0.065:
				return "tin"
	return ""


func _gen_chunk(job: Dictionary) -> Dictionary:
	var cx: int = job["cx"]
	var cz: int = job["cz"]
	var res: int = job["res"]
	var dens: float = job["dens"]
	var dead: Dictionary = job["dead"]
	var ox: float = cx * CH
	var oz: float = cz * CH
	var step: float = CH / float(res)
	var n: int = res + 1
	var m: int = n + 2
	var hs := PackedFloat32Array()
	var bs := PackedByteArray()
	hs.resize(m * m)
	bs.resize(m * m)
	for j in range(m):
		for i in range(m):
			var v: Vector2 = hb(ox + (i - 1) * step, oz + (j - 1) * step)
			hs[j * m + i] = v.x
			bs[j * m + i] = int(v.y)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idxs := PackedInt32Array()
	var heights := PackedFloat32Array()
	heights.resize(n * n)
	for j in range(n):
		for i in range(n):
			var k: int = (j + 1) * m + (i + 1)
			var h: float = hs[k]
			heights[j * n + i] = h
			verts.append(Vector3(ox + i * step, h, oz + j * step))
			norms.append(Vector3(hs[k - 1] - hs[k + 1], 2.0 * step, hs[k - m] - hs[k + m]).normalized())
			var gi: int = cx * res + i
			var gj: int = cz * res + j
			var hv: int = ((gi * 73856093) ^ (gj * 19349663)) & 255
			var tint: float = 0.9 + 0.2 * float(hv) / 255.0
			var c: Color = BIOME_COL[bs[k]] * tint
			c.a = 1.0
			cols.append(c)
	for j in range(res):
		for i in range(res):
			var a: int = j * n + i
			var b: int = a + 1
			var c2: int = a + n
			var d: int = c2 + 1
			idxs.append(a)
			idxs.append(b)
			idxs.append(c2)
			idxs.append(b)
			idxs.append(d)
			idxs.append(c2)

	var rng := RandomNumberGenerator.new()
	rng.seed = ((cx * 73856093) ^ (cz * 19349663) ^ world_seed) & 0x7fffffff
	var nodes: Array = []
	var tr := PackedFloat32Array()
	var co := PackedFloat32Array()
	var bl := PackedFloat32Array()
	var N: int = 7
	var cell: float = CH / float(N)
	for gj in range(N):
		for gi in range(N):
			var px: float = ox + (gi + rng.randf_range(0.1, 0.9)) * cell
			var pz: float = oz + (gj + rng.randf_range(0.1, 0.9)) * cell
			var roll: float = rng.randf()
			var keep: float = rng.randf()
			var sz: float = rng.randf_range(0.8, 1.35)
			var yaw: float = rng.randf() * TAU
			if Vector2(px, pz).length() < 8.0:
				continue
			var v: Vector2 = hb(px, pz)
			var t: String = _pick_type(int(v.y), roll, keep, dens)
			if t == "":
				continue
			var key: String = "%d,%d" % [roundi(px * 3.0), roundi(pz * 3.0)]
			if dead.has(key):
				continue
			var od: Dictionary = Game.OBJ[t]
			var base: float = v.x - 0.1
			var refs: Array = []
			var s: float = sz
			match t:
				"pine":
					s = sz * 1.15
					var g: float = 0.16 + 0.05 * keep
					refs.append(["trunk", _pk(tr, Vector3(px, base + 1.6 * s, pz), Vector3(0.9 * s, 3.2 * s, 0.9 * s), yaw, Color(0.33, 0.22, 0.12))])
					refs.append(["cone", _pk(co, Vector3(px, base + 3.4 * s, pz), Vector3(1.9 * s, 3.2 * s, 1.9 * s), yaw, Color(g, 0.36 + 0.08 * keep, 0.17))])
					refs.append(["cone", _pk(co, Vector3(px, base + 5.2 * s, pz), Vector3(1.4 * s, 2.6 * s, 1.4 * s), yaw, Color(g + 0.04, 0.42 + 0.06 * keep, 0.2))])
				"birch":
					refs.append(["trunk", _pk(tr, Vector3(px, base + 1.5 * s, pz), Vector3(0.7 * s, 3.0 * s, 0.7 * s), yaw, Color(0.85, 0.85, 0.8))])
					refs.append(["blob", _pk(bl, Vector3(px, base + 3.3 * s, pz), Vector3(1.5 * s, 1.2 * s, 1.5 * s), yaw, Color(0.45 + 0.1 * keep, 0.62, 0.22))])
				"dead":
					refs.append(["trunk", _pk(tr, Vector3(px, base + 1.8 * s, pz), Vector3(0.7 * s, 3.6 * s, 0.7 * s), yaw, Color(0.3, 0.26, 0.22))])
					refs.append(["cone", _pk(co, Vector3(px, base + 3.9 * s, pz), Vector3(0.8 * s, 1.4 * s, 0.8 * s), yaw, Color(0.28, 0.24, 0.2))])
				"bush":
					refs.append(["blob", _pk(bl, Vector3(px, base + 0.35 * s, pz), Vector3(0.9 * s, 0.6 * s, 0.9 * s), yaw, Color(0.2, 0.46, 0.2))])
					refs.append(["blob", _pk(bl, Vector3(px + 0.3, base + 0.75 * s, pz), Vector3(0.25, 0.2, 0.25), yaw, Color(0.75, 0.15, 0.25))])
				"mushroom":
					refs.append(["trunk", _pk(tr, Vector3(px, base + 0.2, pz), Vector3(0.15, 0.4, 0.15), yaw, Color(0.9, 0.88, 0.8))])
					refs.append(["blob", _pk(bl, Vector3(px, base + 0.42, pz), Vector3(0.35, 0.2, 0.35), yaw, Color(0.7, 0.3, 0.2))])
				"rock":
					refs.append(["blob", _pk(bl, Vector3(px, base + 0.2 * s, pz), Vector3(0.6 * s, 0.4 * s, 0.6 * s), yaw, Color(0.5, 0.5, 0.52))])
				"boulder":
					refs.append(["blob", _pk(bl, Vector3(px, base + 0.7 * s, pz), Vector3(1.7 * s, 1.3 * s, 1.5 * s), yaw, Color(0.48, 0.48, 0.5))])
				_:
					var oc: Color = Color(0.8, 0.5, 0.25)
					if t == "tin":
						oc = Color(0.78, 0.82, 0.88)
					elif t == "coal":
						oc = Color(0.1, 0.1, 0.12)
					elif t == "iron":
						oc = Color(0.6, 0.3, 0.25)
					refs.append(["blob", _pk(bl, Vector3(px, base + 0.6 * s, pz), Vector3(1.3 * s, 1.0 * s, 1.2 * s), yaw, Color(0.4, 0.4, 0.43))])
					refs.append(["blob", _pk(bl, Vector3(px + 0.5, base + 1.2 * s, pz + 0.2), Vector3(0.5, 0.4, 0.5), yaw, oc)])
					refs.append(["blob", _pk(bl, Vector3(px - 0.4, base + 0.9 * s, pz - 0.5), Vector3(0.45, 0.4, 0.45), yaw, oc)])
			nodes.append({"t": t, "p": Vector3(px, v.x, pz), "r": float(od["r"]) * s, "hp": float(od["hp"]), "key": key, "refs": refs})
	return {"cx": cx, "cz": cz, "res": res, "verts": verts, "norms": norms, "cols": cols, "idx": idxs,
		"heights": heights, "nodes": nodes, "trunk": tr, "cone": co, "blob": bl}


func _job(job: Dictionary) -> void:
	var d: Dictionary = _gen_chunk(job)
	mutex.lock()
	results[Vector2i(int(job["cx"]), int(job["cz"]))] = d
	mutex.unlock()


# ---------------------------------------------------------------- сборка чанка (главный поток)

func _finish_chunk(ck: Vector2i, d: Dictionary) -> void:
	if chunks.has(ck):
		return
	var root := Node3D.new()
	root.name = "C%d_%d" % [ck.x, ck.y]
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = d["verts"]
	arrays[Mesh.ARRAY_NORMAL] = d["norms"]
	arrays[Mesh.ARRAY_COLOR] = d["cols"]
	arrays[Mesh.ARRAY_INDEX] = d["idx"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = terrain_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	var mms: Dictionary = {}
	for kind in ["trunk", "cone", "blob"]:
		var arr: PackedFloat32Array = d[kind]
		if arr.size() == 0:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh_lib[kind]
		mm.instance_count = arr.size() / 16
		mm.buffer = arr
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mm_mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows_on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mmi)
		mms[kind] = mm
	var c: Dictionary = {"root": root, "res": d["res"], "heights": d["heights"], "nodes": d["nodes"], "mms": mms,
		"boxes": [], "floors": [], "sobs": [], "pnodes": {}}
	chunks[ck] = c
	chunk_root.add_child(root)
	if specials.has(ck):
		var sl: Array = specials[ck]
		for sp in sl:
			_make_special(c, sp)
	if pieces_by_chunk.has(ck):
		var pl: Array = pieces_by_chunk[ck]
		for pid in pl:
			_spawn_piece_node(c, pieces[pid])
		_rebuild_colliders(ck)


func _make_special(c: Dictionary, sp: Dictionary) -> void:
	var root: Node3D = c["root"]
	var pos: Vector3 = sp["pos"]
	var sobs: Array = c["sobs"]
	var n3 := Node3D.new()
	n3.position = pos
	root.add_child(n3)
	if sp["k"] == "altar":
		_box(n3, Vector3(5.0, 0.3, 5.0), Vector3(0, 0.0, 0), Color(0.35, 0.35, 0.38))
		_box(n3, Vector3(1.0, 3.2, 1.0), Vector3(0, 1.6, 0), Color(0.28, 0.28, 0.32))
		var orb := _box(n3, Vector3(0.7, 0.7, 0.7), Vector3(0, 3.6, 0), Color(0.4, 0.9, 1.0))
		var om := StandardMaterial3D.new()
		om.albedo_color = Color(0.4, 0.9, 1.0)
		om.emission_enabled = true
		om.emission = Color(0.3, 0.8, 1.0)
		om.emission_energy_multiplier = 2.0
		orb.material_override = om
		for k in range(4):
			var ang: float = k * PI * 0.5 + 0.4
			_box(n3, Vector3(0.5, 1.6, 0.5), Vector3(cos(ang) * 2.4, 0.8, sin(ang) * 2.4), Color(0.3, 0.3, 0.34))
		sobs.append(Vector3(pos.x, pos.z, 1.0))
	else:
		var dark := Color(0.05, 0.05, 0.06)
		_box(n3, Vector3(3.0, 3.2, 0.4), Vector3(0, 1.6, 0.0), dark)
		_box(n3, Vector3(0.6, 3.6, 1.0), Vector3(-1.9, 1.8, 0), Color(0.4, 0.3, 0.2))
		_box(n3, Vector3(0.6, 3.6, 1.0), Vector3(1.9, 1.8, 0), Color(0.4, 0.3, 0.2))
		_box(n3, Vector3(4.4, 0.6, 1.0), Vector3(0, 3.7, 0), Color(0.4, 0.3, 0.2))
		sobs.append(Vector3(pos.x - 1.9, pos.z, 0.7))
		sobs.append(Vector3(pos.x + 1.9, pos.z, 0.7))
		sobs.append(Vector3(pos.x, pos.z, 1.4))


func _box(parent: Node3D, size: Vector3, pos: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = _mat(col)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _mat(col: Color) -> StandardMaterial3D:
	var k: int = col.to_rgba32()
	if mat_cache.has(k):
		return mat_cache[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.9
	mat_cache[k] = m
	return m


# ---------------------------------------------------------------- стриминг

func load_blocking(ppos: Vector3, rad: int) -> void:
	var pc := Vector2i(floori(ppos.x / CH), floori(ppos.z / CH))
	for dz in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			var ck := Vector2i(pc.x + dx, pc.y + dz)
			if chunks.has(ck):
				continue
			var job: Dictionary = _make_job(ck)
			var d: Dictionary = _gen_chunk(job)
			_finish_chunk(ck, d)


func _make_job(ck: Vector2i) -> Dictionary:
	var dead: Dictionary = {}
	if destroyed.has(ck):
		var dd: Dictionary = destroyed[ck]
		dead = dd.duplicate()
	return {"cx": ck.x, "cz": ck.y, "res": terrain_res, "dens": tree_density, "dead": dead}


func update_stream(ppos: Vector3, fwd: Vector3, delta: float) -> void:
	if water:
		water.position = Vector3(snappedf(ppos.x, 40.0), 0.0, snappedf(ppos.z, 40.0))
	if in_mine:
		return
	# забрать готовые чанки (не больше 2 за кадр)
	var ready: Array = []
	mutex.lock()
	for k in results.keys():
		ready.append(k)
		if ready.size() >= 2:
			break
	var got: Array = []
	for k in ready:
		got.append([k, results[k]])
		results.erase(k)
	mutex.unlock()
	for g in got:
		var ck: Vector2i = g[0]
		if pending.has(ck):
			WorkerThreadPool.wait_for_task_completion(int(pending[ck]))
			pending.erase(ck)
		var t0: int = Time.get_ticks_usec()
		_finish_chunk(ck, g[1])
		last_gen_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	_acc += delta
	if _acc < 0.2:
		return
	_acc = 0.0
	var pc := Vector2i(floori(ppos.x / CH), floori(ppos.z / CH))
	var f2 := Vector2(fwd.x, fwd.z)
	if f2.length() < 0.01:
		f2 = Vector2(0, -1)
	f2 = f2.normalized()
	var r: int = view_radius
	var cand: Array = []
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var d2: int = dx * dx + dz * dz
			if d2 > r * r + r:
				continue
			if d2 > back_radius * back_radius:
				var dv := Vector2(dx, dz).normalized()
				if dv.dot(f2) < -0.35:
					continue
			cand.append([d2, Vector2i(pc.x + dx, pc.y + dz)])
	cand.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	for c in cand:
		if pending.size() >= 3:
			break
		var ck2: Vector2i = c[1]
		if chunks.has(ck2) or pending.has(ck2):
			continue
		var job: Dictionary = _make_job(ck2)
		pending[ck2] = WorkerThreadPool.add_task(_job.bind(job), false, "chunk")
	# выгрузка сзади и далеко
	var unload: Array = []
	for ck3 in chunks.keys():
		var c3: Vector2i = ck3
		var dx3: int = c3.x - pc.x
		var dz3: int = c3.y - pc.y
		var d3: int = dx3 * dx3 + dz3 * dz3
		var far: bool = d3 > (r + 1) * (r + 1)
		var behind: bool = false
		if d3 > (back_radius + 1) * (back_radius + 1):
			behind = Vector2(dx3, dz3).normalized().dot(f2) < -0.6
		if far or behind:
			unload.append(c3)
	var cnt: int = 0
	for u in unload:
		_unload(u)
		cnt += 1
		if cnt >= 2:
			break


func _unload(ck: Vector2i) -> void:
	if not chunks.has(ck):
		return
	var c: Dictionary = chunks[ck]
	var root: Node3D = c["root"]
	root.queue_free()
	chunks.erase(ck)


func finish_tasks() -> void:
	for ck in pending.keys():
		WorkerThreadPool.wait_for_task_completion(int(pending[ck]))
	pending.clear()
	mutex.lock()
	results.clear()
	mutex.unlock()
	if map_task >= 0:
		WorkerThreadPool.wait_for_task_completion(map_task)
		map_task = -1


func _exit_tree() -> void:
	finish_tasks()


func clear_all_chunks() -> void:
	for ck in chunks.keys():
		_unload(ck)


# ---------------------------------------------------------------- столкновения

func _circle_push(p: Vector3, rad: float, cx: float, cz: float, cr: float) -> Vector3:
	var dx: float = p.x - cx
	var dz: float = p.z - cz
	var rr: float = rad + cr
	var d2: float = dx * dx + dz * dz
	if d2 < rr * rr:
		var d: float = sqrt(d2)
		if d < 0.0001:
			return Vector3(p.x + rr, p.y, p.z)
		var k: float = (rr - d) / d
		return Vector3(p.x + dx * k, p.y, p.z + dz * k)
	return p


func resolve(p: Vector3, rad: float) -> Vector3:
	if in_mine:
		return mine.resolve(p, rad)
	var cx: int = floori(p.x / CH)
	var cz: int = floori(p.z / CH)
	var lx: float = p.x - cx * CH
	var lz: float = p.z - cz * CH
	var xs: Array = [0]
	var zs: Array = [0]
	if lx < 3.0:
		xs.append(-1)
	elif lx > CH - 3.0:
		xs.append(1)
	if lz < 3.0:
		zs.append(-1)
	elif lz > CH - 3.0:
		zs.append(1)
	var out: Vector3 = p
	for dx in xs:
		for dz in zs:
			var ck := Vector2i(cx + int(dx), cz + int(dz))
			if not chunks.has(ck):
				continue
			var c: Dictionary = chunks[ck]
			var nodes: Array = c["nodes"]
			for nd in nodes:
				var hp: float = nd["hp"]
				var r: float = nd["r"]
				if hp <= 0.0 or r <= 0.0:
					continue
				var np: Vector3 = nd["p"]
				out = _circle_push(out, rad, np.x, np.z, r)
			var sobs: Array = c["sobs"]
			for so in sobs:
				var sv: Vector3 = so
				out = _circle_push(out, rad, sv.x, sv.y, sv.z)
			var boxes: Array = c["boxes"]
			for bx in boxes:
				var bb: AABB = bx
				if out.y + 1.6 <= bb.position.y or out.y >= bb.end.y - 0.05:
					continue
				var qx: float = clampf(out.x, bb.position.x, bb.end.x)
				var qz: float = clampf(out.z, bb.position.z, bb.end.z)
				var ddx: float = out.x - qx
				var ddz: float = out.z - qz
				var d2: float = ddx * ddx + ddz * ddz
				if d2 < rad * rad:
					if d2 > 0.000001:
						var d: float = sqrt(d2)
						var k: float = (rad - d) / d
						out.x += ddx * k
						out.z += ddz * k
					else:
						# внутри коробки: выталкиваем по ближайшей грани
						var l: float = out.x - bb.position.x
						var rr: float = bb.end.x - out.x
						var u: float = out.z - bb.position.z
						var dn: float = bb.end.z - out.z
						var m: float = minf(minf(l, rr), minf(u, dn))
						if m == l:
							out.x = bb.position.x - rad
						elif m == rr:
							out.x = bb.end.x + rad
						elif m == u:
							out.z = bb.position.z - rad
						else:
							out.z = bb.end.z + rad
	return out


# ---------------------------------------------------------------- добыча

func nearest_node(p: Vector3, radius: float, fwd: Vector3) -> Dictionary:
	if in_mine:
		return mine.nearest_node(p, radius, fwd)
	var cx: int = floori(p.x / CH)
	var cz: int = floori(p.z / CH)
	var best: Dictionary = {}
	var bd: float = 99999.0
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var ck := Vector2i(cx + dx, cz + dz)
			if not chunks.has(ck):
				continue
			var c: Dictionary = chunks[ck]
			var nodes: Array = c["nodes"]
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


func hit_node(nd: Dictionary, dmg: float) -> bool:
	var hp: float = nd["hp"]
	hp -= dmg
	nd["hp"] = hp
	if hp > 0.0:
		return false
	if nd.has("vis"):
		var vis: Node3D = nd["vis"]
		if is_instance_valid(vis):
			vis.queue_free()
		return true
	var np: Vector3 = nd["p"]
	var ck := Vector2i(floori(np.x / CH), floori(np.z / CH))
	if not destroyed.has(ck):
		destroyed[ck] = {}
	var dd: Dictionary = destroyed[ck]
	dd[nd["key"]] = true
	if chunks.has(ck):
		var c: Dictionary = chunks[ck]
		var mms: Dictionary = c["mms"]
		var refs: Array = nd["refs"]
		for r in refs:
			var kind: String = r[0]
			var idx: int = r[1]
			if mms.has(kind):
				var mm: MultiMesh = mms[kind]
				mm.set_instance_transform(idx, Transform3D(Basis.from_scale(Vector3.ZERO), np))
	return true


# ---------------------------------------------------------------- постройки

func piece_chunk(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CH), floori(p.z / CH))


# Возвращает список коробок: {"a": AABB, "c": Color, "col": bool, "floor": bool}
func piece_boxes(pd: Dictionary) -> Array:
	var out: Array = []
	var k: String = pd["k"]
	var t: String = pd["t"]
	var pos: Vector3 = pd["pos"]
	var rot: int = pd["rot"]
	var lvl: int = pd["lvl"]
	var wood := Color(0.55, 0.38, 0.2)
	var dark := Color(0.4, 0.27, 0.15)
	if k == "floor":
		out.append({"a": AABB(Vector3(pos.x - 2.0, pos.y, pos.z - 2.0), Vector3(4.0, 0.4, 4.0)), "c": wood, "col": false, "floor": true})
		if lvl == 0:
			var tm: float = minf(minf(terrain_y(pos.x - 2, pos.z - 2), terrain_y(pos.x + 2, pos.z - 2)), minf(terrain_y(pos.x - 2, pos.z + 2), terrain_y(pos.x + 2, pos.z + 2)))
			if pos.y - tm > 0.3:
				out.append({"a": AABB(Vector3(pos.x - 1.9, tm - 0.5, pos.z - 1.9), Vector3(3.8, pos.y - tm + 0.5, 3.8)), "c": dark, "col": false, "floor": false})
	elif k == "wall" or k == "door":
		var y0: float = pos.y + 0.4
		var skirt: float = 1.1 if lvl == 0 else 0.0
		var h: float = 2.6 + skirt
		var ya: float = y0 - skirt
		var north: bool = rot == 0
		var cx0: float = pos.x
		var cz0: float = pos.z
		if k == "wall":
			if north:
				out.append({"a": AABB(Vector3(cx0 - 2.0, ya, cz0 - 2.15), Vector3(4.0, h, 0.3)), "c": wood, "col": true, "floor": false})
			else:
				out.append({"a": AABB(Vector3(cx0 - 2.15, ya, cz0 - 2.0), Vector3(0.3, h, 4.0)), "c": wood, "col": true, "floor": false})
		else:
			if north:
				out.append({"a": AABB(Vector3(cx0 - 2.0, ya, cz0 - 2.15), Vector3(1.0, h, 0.3)), "c": wood, "col": true, "floor": false})
				out.append({"a": AABB(Vector3(cx0 + 1.0, ya, cz0 - 2.15), Vector3(1.0, h, 0.3)), "c": wood, "col": true, "floor": false})
				out.append({"a": AABB(Vector3(cx0 - 1.0, y0 + 2.0, cz0 - 2.15), Vector3(2.0, 0.6, 0.3)), "c": dark, "col": true, "floor": false})
			else:
				out.append({"a": AABB(Vector3(cx0 - 2.15, ya, cz0 - 2.0), Vector3(0.3, h, 1.0)), "c": wood, "col": true, "floor": false})
				out.append({"a": AABB(Vector3(cx0 - 2.15, ya, cz0 + 1.0), Vector3(0.3, h, 1.0)), "c": wood, "col": true, "floor": false})
				out.append({"a": AABB(Vector3(cx0 - 2.15, y0 + 2.0, cz0 - 1.0), Vector3(0.3, 0.6, 2.0)), "c": dark, "col": true, "floor": false})
	else:
		var odd: bool = rot % 2 == 1
		var sz: Vector3 = Vector3(1.0, 1.0, 1.0)
		var col: Color = wood
		match t:
			"workbench":
				sz = Vector3(2.0, 1.0, 0.9)
			"campfire":
				sz = Vector3(0.9, 0.35, 0.9)
				col = Color(0.3, 0.3, 0.32)
			"forge":
				sz = Vector3(1.6, 1.4, 1.2)
				col = Color(0.28, 0.28, 0.3)
			"bed":
				sz = Vector3(2.0, 0.5, 1.0)
				col = Color(0.65, 0.25, 0.25)
			"torch_stand":
				sz = Vector3(0.2, 2.0, 0.2)
				col = Color(0.35, 0.25, 0.15)
		if odd:
			sz = Vector3(sz.z, sz.y, sz.x)
		out.append({"a": AABB(Vector3(pos.x - sz.x * 0.5, pos.y, pos.z - sz.z * 0.5), sz), "c": col, "col": t != "campfire" and t != "torch_stand", "floor": false})
	return out


func _spawn_piece_node(c: Dictionary, pd: Dictionary) -> void:
	var root: Node3D = c["root"]
	var holder := Node3D.new()
	root.add_child(holder)
	var boxes: Array = piece_boxes(pd)
	for b in boxes:
		var bb: AABB = b["a"]
		var mi := _box(holder, bb.size, bb.position + bb.size * 0.5, b["c"])
		if bb.size.y < 0.5 or bb.size.x > 3.0 or bb.size.z > 3.0:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var t: String = pd["t"]
	var pos: Vector3 = pd["pos"]
	if t == "campfire" or t == "forge" or t == "torch_stand":
		var l := OmniLight3D.new()
		l.position = Vector3(pos.x, pos.y + (2.1 if t == "torch_stand" else 1.4), pos.z)
		l.light_color = Color(1.0, 0.65, 0.3)
		l.light_energy = 1.3
		l.omni_range = 10.0
		holder.add_child(l)
		var fm := _box(holder, Vector3(0.3, 0.3, 0.3), Vector3(pos.x, pos.y + (2.0 if t == "torch_stand" else 0.45), pos.z), Color(1.0, 0.55, 0.15))
		var em := StandardMaterial3D.new()
		em.albedo_color = Color(1.0, 0.55, 0.15)
		em.emission_enabled = true
		em.emission = Color(1.0, 0.5, 0.1)
		fm.material_override = em
	var pn: Dictionary = c["pnodes"]
	pn[pd["id"]] = holder


func _rebuild_colliders(ck: Vector2i) -> void:
	if not chunks.has(ck):
		return
	var c: Dictionary = chunks[ck]
	var boxes: Array = []
	var floors: Array = []
	if pieces_by_chunk.has(ck):
		var pl: Array = pieces_by_chunk[ck]
		for pid in pl:
			for b in piece_boxes(pieces[pid]):
				var bb: AABB = b["a"]
				if b["col"]:
					boxes.append(bb)
				if b["floor"]:
					floors.append(bb)
	c["boxes"] = boxes
	c["floors"] = floors


func add_piece(t: String, pos: Vector3, rot: int, lvl: int, key: String) -> int:
	var def: Dictionary = Game.PIECES[t]
	var pd: Dictionary = {"id": next_piece_id, "t": t, "k": def["k"], "pos": pos, "rot": rot, "lvl": lvl, "key": key}
	next_piece_id += 1
	pieces[pd["id"]] = pd
	var ck: Vector2i = piece_chunk(pos)
	if not pieces_by_chunk.has(ck):
		pieces_by_chunk[ck] = []
	var pl: Array = pieces_by_chunk[ck]
	pl.append(pd["id"])
	if key != "":
		occupied[key] = pd["id"]
	if chunks.has(ck):
		_spawn_piece_node(chunks[ck], pd)
		_rebuild_colliders(ck)
	return pd["id"]


func remove_piece(id: int) -> void:
	if not pieces.has(id):
		return
	var pd: Dictionary = pieces[id]
	var ck: Vector2i = piece_chunk(pd["pos"])
	if pieces_by_chunk.has(ck):
		var pl: Array = pieces_by_chunk[ck]
		pl.erase(id)
	var key: String = pd["key"]
	if key != "":
		occupied.erase(key)
	if chunks.has(ck):
		var c: Dictionary = chunks[ck]
		var pn: Dictionary = c["pnodes"]
		if pn.has(id):
			var nd: Node3D = pn[id]
			nd.queue_free()
			pn.erase(id)
	pieces.erase(id)
	_rebuild_colliders(ck)


func nearest_piece(p: Vector3, radius: float) -> int:
	var best: int = -1
	var bd: float = radius
	var cx: int = floori(p.x / CH)
	var cz: int = floori(p.z / CH)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var ck := Vector2i(cx + dx, cz + dz)
			if not pieces_by_chunk.has(ck):
				continue
			var pl: Array = pieces_by_chunk[ck]
			for pid in pl:
				var pd: Dictionary = pieces[pid]
				var bxs: Array = piece_boxes(pd)
				for b in bxs:
					var bb: AABB = b["a"]
					var cen: Vector3 = bb.position + bb.size * 0.5
					var d: float = Vector2(cen.x - p.x, cen.z - p.z).length()
					if bb.size.x > 3.0 or bb.size.z > 3.0:
						d = maxf(0.0, d - 1.8)
					if d < bd and absf(cen.y - p.y) < 4.0:
						bd = d
						best = pid
	return best


func station_near(p: Vector3, st: String, radius: float = 10.0) -> bool:
	if st == "hand":
		return true
	var cx: int = floori(p.x / CH)
	var cz: int = floori(p.z / CH)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var ck := Vector2i(cx + dx, cz + dz)
			if not pieces_by_chunk.has(ck):
				continue
			var pl: Array = pieces_by_chunk[ck]
			for pid in pl:
				var pd: Dictionary = pieces[pid]
				var def: Dictionary = Game.PIECES[pd["t"]]
				if def.get("st", "") == st:
					var pp: Vector3 = pd["pos"]
					if Vector2(pp.x - p.x, pp.z - p.z).length() <= radius:
						return true
	return false


func find_piece_of(p: Vector3, st: String, radius: float) -> int:
	var cx: int = floori(p.x / CH)
	var cz: int = floori(p.z / CH)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var ck := Vector2i(cx + dx, cz + dz)
			if not pieces_by_chunk.has(ck):
				continue
			var pl: Array = pieces_by_chunk[ck]
			for pid in pl:
				var pd: Dictionary = pieces[pid]
				var def: Dictionary = Game.PIECES[pd["t"]]
				if def.get("st", "") == st:
					var pp: Vector3 = pd["pos"]
					if Vector2(pp.x - p.x, pp.z - p.z).length() <= radius:
						return int(pid)
	return -1


# ---------------------------------------------------------------- шахты

func enter_mine(idx: int) -> Vector3:
	var me: Dictionary = mine_entries[idx]
	mine = Mine.new()
	add_child(mine)
	mine.build(int(me["seed"]))
	in_mine = true
	chunk_root.visible = false
	water.visible = false
	return mine.start_pos


func exit_mine() -> void:
	if mine:
		mine.queue_free()
		mine = null
	in_mine = false
	chunk_root.visible = true
	water.visible = true


# ---------------------------------------------------------------- сохранение

func serialize() -> Dictionary:
	var dead: Dictionary = {}
	for ck in destroyed.keys():
		var c: Vector2i = ck
		var dd: Dictionary = destroyed[ck]
		dead["%d,%d" % [c.x, c.y]] = dd.keys()
	var pl: Array = []
	for pid in pieces.keys():
		var pd: Dictionary = pieces[pid]
		var pp: Vector3 = pd["pos"]
		pl.append({"t": pd["t"], "x": pp.x, "y": pp.y, "z": pp.z, "r": pd["rot"], "l": pd["lvl"], "k": pd["key"]})
	return {"dead": dead, "pieces": pl}


func deserialize(d: Dictionary) -> void:
	destroyed.clear()
	var dead: Dictionary = d.get("dead", {})
	for k in dead.keys():
		var parts: PackedStringArray = str(k).split(",")
		if parts.size() != 2:
			continue
		var ck := Vector2i(int(parts[0]), int(parts[1]))
		var dd: Dictionary = {}
		for key in dead[k]:
			dd[str(key)] = true
		destroyed[ck] = dd
	var pl: Array = d.get("pieces", [])
	for p in pl:
		var pr: Dictionary = p
		if not Game.PIECES.has(str(pr["t"])):
			continue
		add_piece(str(pr["t"]), Vector3(float(pr["x"]), float(pr["y"]), float(pr["z"])), int(pr["r"]), int(pr["l"]), str(pr["k"]))

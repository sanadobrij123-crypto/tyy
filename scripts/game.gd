extends Node
# Глобальные данные: предметы, рецепты, настройки, инвентарь.

signal toast(text: String)
signal inv_changed

const SAVE_PATH := "user://save_v1.json"
const SET_PATH := "user://settings_v1.json"
const CHUNK: float = 40.0
const WORLD_R: float = 2800.0
const MINE_Y: float = -300.0

const ITEMS := {
	"wood": {"n": "Дерево"},
	"stone": {"n": "Камень"},
	"resin": {"n": "Смола"},
	"flint": {"n": "Кремень"},
	"hide": {"n": "Шкура"},
	"meat_raw": {"n": "Сырое мясо"},
	"copper_ore": {"n": "Медная руда"},
	"tin_ore": {"n": "Оловянная руда"},
	"iron_ore": {"n": "Железная руда"},
	"coal": {"n": "Уголь"},
	"bronze": {"n": "Бронза"},
	"iron": {"n": "Железо"},
	"berries": {"n": "Ягоды", "food": 8.0, "heal": 3.0},
	"mushroom": {"n": "Гриб", "food": 10.0, "heal": 2.0},
	"meat_cooked": {"n": "Жареное мясо", "food": 35.0, "heal": 15.0},
	"club": {"n": "Дубина", "dmg": 14.0},
	"spear": {"n": "Копьё", "dmg": 21.0},
	"sword_bronze": {"n": "Бронзовый меч", "dmg": 31.0},
	"sword_iron": {"n": "Железный меч", "dmg": 47.0},
	"axe_stone": {"n": "Каменный топор", "axe": 1, "power": 14.0, "dmg": 13.0},
	"axe_bronze": {"n": "Бронзовый топор", "axe": 2, "power": 22.0, "dmg": 21.0},
	"axe_iron": {"n": "Железный топор", "axe": 3, "power": 34.0, "dmg": 32.0},
	"pick_stone": {"n": "Каменная кирка", "pick": 1, "power": 14.0, "dmg": 9.0},
	"pick_bronze": {"n": "Бронзовая кирка", "pick": 2, "power": 22.0, "dmg": 15.0},
	"pick_iron": {"n": "Железная кирка", "pick": 3, "power": 34.0, "dmg": 22.0},
	"armor_leather": {"n": "Кожаная броня", "armor": 4.0},
	"armor_bronze": {"n": "Бронзовая броня", "armor": 10.0},
	"armor_iron": {"n": "Железная броня", "armor": 18.0},
	"torch": {"n": "Факел"},
	"trophy_1": {"n": "Сердце Корнехода"},
	"trophy_2": {"n": "Ядро Колосса"},
	"trophy_3": {"n": "Клык Виверны"},
}

# s: hand (руками), bench (верстак), forge (кузница), fire (костёр)
const RECIPES := [
	{"o": "club", "c": {"wood": 6}, "s": "hand"},
	{"o": "axe_stone", "c": {"wood": 4, "stone": 4}, "s": "hand"},
	{"o": "pick_stone", "c": {"wood": 4, "stone": 4}, "s": "hand"},
	{"o": "spear", "c": {"wood": 4, "flint": 3}, "s": "hand"},
	{"o": "torch", "c": {"wood": 2, "resin": 2}, "s": "hand"},
	{"o": "meat_cooked", "c": {"meat_raw": 1}, "s": "fire"},
	{"o": "armor_leather", "c": {"hide": 6, "resin": 2}, "s": "bench"},
	{"o": "bronze", "n": 2, "c": {"copper_ore": 2, "tin_ore": 1, "coal": 1}, "s": "forge"},
	{"o": "axe_bronze", "c": {"wood": 4, "bronze": 6}, "s": "bench"},
	{"o": "pick_bronze", "c": {"wood": 4, "bronze": 6}, "s": "bench"},
	{"o": "sword_bronze", "c": {"wood": 2, "bronze": 8}, "s": "bench"},
	{"o": "armor_bronze", "c": {"bronze": 12, "hide": 4}, "s": "bench"},
	{"o": "iron", "n": 1, "c": {"iron_ore": 2, "coal": 1}, "s": "forge"},
	{"o": "axe_iron", "c": {"wood": 4, "iron": 8}, "s": "forge"},
	{"o": "pick_iron", "c": {"wood": 4, "iron": 8}, "s": "forge"},
	{"o": "sword_iron", "c": {"wood": 2, "iron": 12}, "s": "forge"},
	{"o": "armor_iron", "c": {"iron": 16, "hide": 6}, "s": "forge"},
]

const STATION_NAMES := {"hand": "Руками", "bench": "Нужен верстак", "forge": "Нужна кузница", "fire": "Нужен костёр"}

# k: floor / wall / door / furn
const PIECES := {
	"floor": {"n": "Пол / перекрытие", "c": {"wood": 4}, "k": "floor"},
	"wall": {"n": "Стена", "c": {"wood": 3}, "k": "wall"},
	"door": {"n": "Дверной проём", "c": {"wood": 4}, "k": "door"},
	"workbench": {"n": "Верстак", "c": {"wood": 10}, "k": "furn", "st": "bench"},
	"campfire": {"n": "Костёр", "c": {"wood": 5, "stone": 4}, "k": "furn", "st": "fire"},
	"forge": {"n": "Кузница", "c": {"stone": 20, "copper_ore": 4}, "k": "furn", "st": "forge"},
	"bed": {"n": "Кровать", "c": {"wood": 8, "hide": 4}, "k": "furn", "st": "bed"},
	"torch_stand": {"n": "Факельная стойка", "c": {"wood": 2, "resin": 1}, "k": "furn", "st": "light"},
}

# Объекты мира. tool: axe / pick / hand
const OBJ := {
	"pine": {"n": "Сосна", "hp": 45.0, "tool": "axe", "tier": 0, "r": 0.6, "drops": [["wood", 4, 6], ["resin", 0, 2]]},
	"birch": {"n": "Берёза", "hp": 35.0, "tool": "axe", "tier": 0, "r": 0.4, "drops": [["wood", 3, 4]]},
	"dead": {"n": "Сухое дерево", "hp": 28.0, "tool": "axe", "tier": 0, "r": 0.4, "drops": [["wood", 2, 3], ["resin", 0, 1]]},
	"bush": {"n": "Куст", "hp": 4.0, "tool": "hand", "tier": 0, "r": 0.0, "drops": [["berries", 2, 4]]},
	"mushroom": {"n": "Гриб", "hp": 1.0, "tool": "hand", "tier": 0, "r": 0.0, "drops": [["mushroom", 1, 2]]},
	"rock": {"n": "Камни", "hp": 10.0, "tool": "hand", "tier": 0, "r": 0.4, "drops": [["stone", 2, 3], ["flint", 0, 2]]},
	"boulder": {"n": "Валун", "hp": 70.0, "tool": "pick", "tier": 1, "r": 1.3, "drops": [["stone", 6, 9], ["flint", 0, 2]]},
	"copper": {"n": "Медная жила", "hp": 80.0, "tool": "pick", "tier": 1, "r": 1.1, "drops": [["copper_ore", 3, 5], ["stone", 1, 2]]},
	"tin": {"n": "Оловянная жила", "hp": 80.0, "tool": "pick", "tier": 1, "r": 1.1, "drops": [["tin_ore", 3, 5], ["stone", 1, 2]]},
	"coal": {"n": "Угольный пласт", "hp": 70.0, "tool": "pick", "tier": 1, "r": 1.1, "drops": [["coal", 3, 5]]},
	"iron": {"n": "Железная жила", "hp": 130.0, "tool": "pick", "tier": 2, "r": 1.1, "drops": [["iron_ore", 3, 5], ["stone", 1, 2]]},
}

# drops: [предмет, мин, макс, шанс]
const ENEMIES := {
	"boar": {"n": "Кабан", "hp": 28.0, "dmg": 0.0, "spd": 4.6, "sc": 1.0, "col": Color(0.4, 0.28, 0.2), "aggro": 0.0, "passive": true, "shape": "quad", "drops": [["meat_raw", 2, 2, 1.0], ["hide", 1, 1, 0.8]]},
	"deer": {"n": "Олень", "hp": 22.0, "dmg": 0.0, "spd": 6.2, "sc": 1.1, "col": Color(0.62, 0.45, 0.28), "aggro": 0.0, "passive": true, "shape": "quad", "drops": [["meat_raw", 2, 3, 1.0], ["hide", 1, 2, 0.9]]},
	"rotter": {"n": "Гнилушка", "hp": 34.0, "dmg": 9.0, "spd": 3.3, "sc": 1.0, "col": Color(0.3, 0.38, 0.2), "aggro": 20.0, "passive": false, "shape": "humanoid", "drops": [["wood", 1, 3, 0.8], ["resin", 1, 2, 0.5]]},
	"wolf": {"n": "Серый волк", "hp": 50.0, "dmg": 13.0, "spd": 6.4, "sc": 1.0, "col": Color(0.45, 0.45, 0.5), "aggro": 26.0, "passive": false, "shape": "quad", "drops": [["hide", 1, 2, 1.0], ["meat_raw", 1, 1, 0.7]]},
	"marsh": {"n": "Болотный бродяга", "hp": 75.0, "dmg": 16.0, "spd": 3.1, "sc": 1.15, "col": Color(0.25, 0.4, 0.35), "aggro": 20.0, "passive": false, "shape": "humanoid", "drops": [["tin_ore", 1, 2, 0.5], ["resin", 1, 3, 0.6]]},
	"troll": {"n": "Лесной великан", "hp": 240.0, "dmg": 30.0, "spd": 3.5, "sc": 2.2, "col": Color(0.3, 0.45, 0.4), "aggro": 22.0, "passive": false, "shape": "humanoid", "drops": [["hide", 3, 5, 1.0], ["resin", 2, 4, 0.8], ["flint", 1, 3, 0.5]]},
	"skeleton": {"n": "Скелет-шахтёр", "hp": 60.0, "dmg": 15.0, "spd": 3.7, "sc": 1.0, "col": Color(0.85, 0.85, 0.78), "aggro": 18.0, "passive": false, "shape": "humanoid", "drops": [["coal", 1, 2, 0.7], ["iron_ore", 1, 2, 0.4]]},
}

const BOSSES := {
	1: {"n": "Корнеход", "hp": 750.0, "dmg": 26.0, "spd": 3.7, "sc": 3.0, "col": Color(0.32, 0.22, 0.1), "moves": ["slam", "summon"],
		"off": {"berries": 5}, "req": 0, "trophy": "trophy_1", "loot": {"wood": 20, "resin": 10, "flint": 6},
		"power": "Хватка корня: добыча +30%"},
	2: {"n": "Каменный Колосс", "hp": 1500.0, "dmg": 36.0, "spd": 3.1, "sc": 3.6, "col": Color(0.45, 0.45, 0.5), "moves": ["slam", "throw"],
		"off": {"coal": 5}, "req": 1, "trophy": "trophy_2", "loot": {"stone": 30, "iron_ore": 8, "coal": 10},
		"power": "Каменная кожа: броня +6, здоровье +40"},
	3: {"n": "Ледяная Виверна", "hp": 2700.0, "dmg": 46.0, "spd": 5.0, "sc": 3.4, "col": Color(0.6, 0.8, 0.95), "moves": ["slam", "volley"],
		"off": {"iron": 5}, "req": 2, "trophy": "trophy_3", "loot": {"iron": 10, "hide": 10, "coal": 10},
		"power": "Дыхание льда: урон +25%, выносливость +40"},
}

var settings: Dictionary = {}
var inv: Dictionary = {}
var trophies: Dictionary = {}
var paused: bool = false
var ui_open: bool = false


func _ready() -> void:
	settings = default_settings()
	load_settings()


func preset(q: int) -> Dictionary:
	match q:
		0:
			return {"view": 3, "scale": 0.6, "shadows": false, "density": 0.55, "tres": 8, "enemies": 6}
		2:
			return {"view": 5, "scale": 0.9, "shadows": true, "density": 1.0, "tres": 14, "enemies": 12}
		_:
			return {"view": 4, "scale": 0.72, "shadows": false, "density": 0.8, "tres": 10, "enemies": 9}


func default_settings() -> Dictionary:
	var d: Dictionary = {"quality": 1, "fps": 30, "joy": 1.0, "look": 1.0, "btn": 1.0, "showfps": false, "invert": false}
	d.merge(preset(1))
	return d


func apply_preset(q: int) -> void:
	settings["quality"] = q
	settings.merge(preset(q), true)


func load_settings() -> void:
	if not FileAccess.file_exists(SET_PATH):
		return
	var f := FileAccess.open(SET_PATH, FileAccess.READ)
	if f == null:
		return
	var p: Variant = JSON.parse_string(f.get_as_text())
	if p is Dictionary:
		settings.merge(p, true)


func save_settings() -> void:
	var f := FileAccess.open(SET_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings))


func item_name(id: String) -> String:
	if ITEMS.has(id):
		var d: Dictionary = ITEMS[id]
		return str(d["n"])
	return id


func count(id: String) -> int:
	return int(inv.get(id, 0))


func add_item(id: String, n: int = 1) -> void:
	inv[id] = count(id) + n
	inv_changed.emit()


func can_afford(cost: Dictionary) -> bool:
	for k in cost.keys():
		if count(str(k)) < int(cost[k]):
			return false
	return true


func pay(cost: Dictionary) -> void:
	for k in cost.keys():
		inv[str(k)] = count(str(k)) - int(cost[k])
	inv_changed.emit()


func cost_text(cost: Dictionary) -> String:
	var parts: PackedStringArray = []
	for k in cost.keys():
		parts.append("%s x%d" % [item_name(str(k)), int(cost[k])])
	return ", ".join(parts)


func best_tool(kind: String) -> Dictionary:
	var best: Dictionary = {"tier": 0, "power": 4.0, "id": ""}
	for id in inv.keys():
		if count(str(id)) <= 0 or not ITEMS.has(id):
			continue
		var d: Dictionary = ITEMS[id]
		if d.has(kind):
			var t: int = int(d[kind])
			if t > int(best["tier"]):
				best = {"tier": t, "power": float(d["power"]), "id": str(id)}
	return best


func best_dmg() -> float:
	var best: float = 4.0
	for id in inv.keys():
		if count(str(id)) <= 0 or not ITEMS.has(id):
			continue
		var d: Dictionary = ITEMS[id]
		if d.has("dmg"):
			best = maxf(best, float(d["dmg"]))
	return best


func armor() -> float:
	var best: float = 0.0
	for id in inv.keys():
		if count(str(id)) <= 0 or not ITEMS.has(id):
			continue
		var d: Dictionary = ITEMS[id]
		if d.has("armor"):
			best = maxf(best, float(d["armor"]))
	if trophies.has(2):
		best += 6.0
	return best


func max_hp() -> float:
	return 100.0 + (40.0 if trophies.has(2) else 0.0)


func max_stamina() -> float:
	return 100.0 + (40.0 if trophies.has(3) else 0.0)


func dmg_mult() -> float:
	return 1.25 if trophies.has(3) else 1.0


func harvest_mult() -> float:
	return 1.3 if trophies.has(1) else 1.0


func note(text: String) -> void:
	toast.emit(text)


func reset_progress() -> void:
	inv.clear()
	trophies.clear()
	inv_changed.emit()


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


func write_save(d: Dictionary) -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d))


func read_save() -> Dictionary:
	if not FileAccess.file_exists(SAVE_PATH):
		return {}
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return {}
	var p: Variant = JSON.parse_string(f.get_as_text())
	if p is Dictionary:
		return p
	return {}


func delete_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))

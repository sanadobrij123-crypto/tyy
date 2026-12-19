class_name TouchHud
extends Control
# Весь игровой интерфейс рисуется одним Control: джойстик, кнопки, полосы, подсказки.
# Мультитач обрабатывается вручную по индексам пальцев.

var main: Node = null
var player: Player = null
var builder: Builder = null
var boss: Enemy = null
var toasts: Array = []
var buttons: Dictionary = {}
var held: Dictionary = {}
var touch_role: Dictionary = {}
var joy_center: Vector2 = Vector2.ZERO
var joy_pos: Vector2 = Vector2.ZERO
var joy_idx: int = -1
var look_idx: int = -1
var font: Font
var fps_text: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	font = ThemeDB.fallback_font
	Game.toast.connect(_on_toast)
	resized.connect(_layout)
	_layout()


func _on_toast(t: String) -> void:
	toasts.append([t, 3.2])
	if toasts.size() > 4:
		toasts.pop_front()


func _layout() -> void:
	var s: float = float(Game.settings.get("btn", 1.0))
	var w: float = size.x
	var h: float = size.y
	buttons.clear()
	buttons["attack"] = {"c": Vector2(w - 110 * s, h - 120 * s), "r": 62.0 * s, "t": "Удар"}
	buttons["jump"] = {"c": Vector2(w - 235 * s, h - 80 * s), "r": 42.0 * s, "t": "Прыг"}
	buttons["act"] = {"c": Vector2(w - 235 * s, h - 185 * s), "r": 46.0 * s, "t": "Действие"}
	buttons["menu"] = {"c": Vector2(w - 50, 40), "r": 30.0, "t": "Меню"}
	buttons["bag"] = {"c": Vector2(w - 120, 40), "r": 30.0, "t": "Сумка"}
	buttons["build"] = {"c": Vector2(w - 190, 40), "r": 30.0, "t": "Дом"}
	buttons["map"] = {"c": Vector2(w - 260, 40), "r": 30.0, "t": "Карта"}
	# кнопки режима строительства
	buttons["b_place"] = {"c": Vector2(w - 110 * s, h - 120 * s), "r": 62.0 * s, "t": "Поставить"}
	buttons["b_del"] = {"c": Vector2(w - 235 * s, h - 80 * s), "r": 42.0 * s, "t": "Снести"}
	buttons["b_up"] = {"c": Vector2(w - 235 * s, h - 185 * s), "r": 40.0 * s, "t": "Выше"}
	buttons["b_down"] = {"c": Vector2(w - 330 * s, h - 130 * s), "r": 40.0 * s, "t": "Ниже"}
	buttons["b_pick"] = {"c": Vector2(w - 330 * s, h - 40 * s - 20), "r": 36.0 * s, "t": "Выбор"}
	buttons["b_done"] = {"c": Vector2(w - 50, 110), "r": 34.0, "t": "Готово"}


func _build_mode() -> bool:
	return builder != null and builder.active


func _visible_buttons() -> Array:
	if _build_mode():
		return ["b_place", "b_del", "b_up", "b_down", "b_pick", "b_done", "menu"]
	return ["attack", "jump", "act", "menu", "bag", "build", "map"]


func _hit(pos: Vector2) -> String:
	for n in _visible_buttons():
		var b: Dictionary = buttons[n]
		var c: Vector2 = b["c"]
		if pos.distance_to(c) <= float(b["r"]) + 8.0:
			return str(n)
	return ""


func _press(name: String) -> void:
	match name:
		"attack":
			player.attack_held = true
		"jump":
			player.jump_req = true
		"act":
			player.do_interact()
		"menu":
			main.open_panel("game")
		"bag":
			main.open_panel("bag")
		"build":
			main.open_panel("build")
		"map":
			main.open_panel("map")
		"b_place":
			builder.place()
		"b_del":
			builder.demolish()
		"b_up":
			builder.change_level(1)
		"b_down":
			builder.change_level(-1)
		"b_pick":
			main.open_panel("build")
		"b_done":
			builder.stop()


func _release(name: String) -> void:
	if name == "attack":
		player.attack_held = false


func _input(ev: InputEvent) -> void:
	if player == null or Game.ui_open:
		return
	if ev is InputEventScreenTouch:
		var t: InputEventScreenTouch = ev
		if t.pressed:
			var hit: String = _hit(t.position)
			if hit != "":
				touch_role[t.index] = "b:" + hit
				held[hit] = true
				_press(hit)
			elif t.position.x < size.x * 0.45 and t.position.y > size.y * 0.2 and joy_idx == -1:
				joy_idx = t.index
				touch_role[t.index] = "joy"
				joy_center = t.position
				joy_pos = t.position
			elif look_idx == -1:
				look_idx = t.index
				touch_role[t.index] = "look"
		else:
			var role: String = str(touch_role.get(t.index, ""))
			if role.begins_with("b:"):
				var bn: String = role.substr(2)
				held.erase(bn)
				_release(bn)
			elif role == "joy":
				joy_idx = -1
				player.move_vec = Vector2.ZERO
			elif role == "look":
				look_idx = -1
			touch_role.erase(t.index)
	elif ev is InputEventScreenDrag:
		var d: InputEventScreenDrag = ev
		var role2: String = str(touch_role.get(d.index, ""))
		if role2 == "joy":
			joy_pos = d.position
			var rad: float = 70.0 * float(Game.settings.get("joy", 1.0))
			var v: Vector2 = (joy_pos - joy_center) / rad
			if v.length() > 1.0:
				v = v.normalized()
				joy_center = joy_pos - v * rad
			if v.length() < 0.12:
				v = Vector2.ZERO
			player.move_vec = Vector2(v.x, -v.y)
		elif role2 == "look":
			player.add_look(d.relative.x, d.relative.y)


func _process(delta: float) -> void:
	for i in range(toasts.size() - 1, -1, -1):
		toasts[i][1] -= delta
		if toasts[i][1] <= 0.0:
			toasts.remove_at(i)
	if bool(Game.settings.get("showfps", false)):
		fps_text = "%d FPS  чанков:%d" % [Engine.get_frames_per_second(), main.world.chunks.size()]
	else:
		fps_text = ""
	queue_redraw()


func _txt(pos: Vector2, text: String, fs: int, col: Color, align: int = HORIZONTAL_ALIGNMENT_LEFT, w: float = -1.0) -> void:
	draw_string_outline(font, pos, text, align, w, fs, 4, Color(0, 0, 0, 0.8))
	draw_string(font, pos, text, align, w, fs, col)


func _bar(pos: Vector2, w: float, h: float, frac: float, col: Color, label: String) -> void:
	draw_rect(Rect2(pos, Vector2(w, h)), Color(0, 0, 0, 0.55))
	draw_rect(Rect2(pos + Vector2(2, 2), Vector2((w - 4) * clampf(frac, 0.0, 1.0), h - 4)), col)
	_txt(pos + Vector2(8, h - 4), label, 14, Color.WHITE)


func _draw() -> void:
	if player == null:
		return
	# вспышка урона
	if player.hurt_flash > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.8, 0.0, 0.0, 0.3 * player.hurt_flash))
	# полосы
	_bar(Vector2(16, 14), 230, 22, player.hp / Game.max_hp(), Color(0.85, 0.2, 0.2), "Здоровье %d" % int(player.hp))
	_bar(Vector2(16, 40), 230, 18, player.stamina / Game.max_stamina(), Color(0.9, 0.8, 0.2), "Выносливость")
	_bar(Vector2(16, 62), 230, 18, player.hunger / 100.0, Color(0.85, 0.5, 0.2), "Сытость")
	# время
	var tt: float = main.time_of_day
	var hh: int = int(tt * 24.0)
	var mm: int = int((tt * 24.0 - hh) * 60.0)
	_txt(Vector2(size.x * 0.5, 28), "День %d   %02d:%02d" % [main.day_count, hh, mm], 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 0.0)
	if main.world.in_mine:
		_txt(Vector2(size.x * 0.5, 52), "Шахта", 16, Color(0.8, 0.8, 1.0), HORIZONTAL_ALIGNMENT_CENTER, 0.0)
	# босс
	if boss != null and is_instance_valid(boss) and not boss.dead:
		var bw: float = 420.0
		var bp := Vector2((size.x - bw) * 0.5, 64)
		_bar(bp, bw, 22, boss.hp / boss.max_hp, Color(0.7, 0.1, 0.5), str(boss.def["n"]))
	# уровень строительства
	if _build_mode():
		var d: Dictionary = Game.PIECES[builder.piece]
		_txt(Vector2(size.x * 0.5, size.y - 90), "%s — %s | уровень %d" % [str(d["n"]), Game.cost_text(d["c"]), builder.level], 18, Color(0.7, 1.0, 0.7) if builder.valid else Color(1.0, 0.6, 0.6), HORIZONTAL_ALIGNMENT_CENTER, 0.0)
	# кнопки
	for n in _visible_buttons():
		var b: Dictionary = buttons[n]
		var c: Vector2 = b["c"]
		var r: float = b["r"]
		var down: bool = held.has(n)
		var col: Color = Color(0.1, 0.1, 0.12, 0.55)
		if n == "attack" or n == "b_place":
			col = Color(0.7, 0.15, 0.15, 0.6)
		elif n == "act":
			col = Color(0.15, 0.5, 0.25, 0.6) if not player.interact.is_empty() else Color(0.1, 0.1, 0.12, 0.3)
		if down:
			col = col.lightened(0.35)
		draw_circle(c, r, col)
		draw_arc(c, r, 0.0, TAU, 28, Color(1, 1, 1, 0.55), 2.0)
		var label: String = str(b["t"])
		var fs: int = 15 if r < 40.0 else 18
		if n == "act" and not player.interact.is_empty():
			label = str(player.interact["label"])
			fs = 13
			if label.length() > 9:
				fs = 11
		_txt(c + Vector2(0, 6), label, fs, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 0.0)
		if n == "act":
			pass
	# джойстик
	if joy_idx != -1:
		var rad: float = 70.0 * float(Game.settings.get("joy", 1.0))
		draw_circle(joy_center, rad, Color(1, 1, 1, 0.12))
		draw_arc(joy_center, rad, 0.0, TAU, 32, Color(1, 1, 1, 0.5), 2.0)
		draw_circle(joy_pos, 28.0, Color(1, 1, 1, 0.4))
	# прицел-подсказка
	if _build_mode():
		pass
	# тосты
	var y: float = size.y * 0.62
	for t in toasts:
		var a: float = clampf(float(t[1]), 0.0, 1.0)
		_txt(Vector2(size.x * 0.5, y), str(t[0]), 20, Color(1, 1, 1, a), HORIZONTAL_ALIGNMENT_CENTER, 0.0)
		y += 26.0
	if fps_text != "":
		_txt(Vector2(16, 104), fps_text, 14, Color(0.8, 1, 0.8))
	if player.dead:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.6))
		_txt(Vector2(size.x * 0.5, size.y * 0.5), "Вы погибли...", 36, Color(1, 0.4, 0.4), HORIZONTAL_ALIGNMENT_CENTER, 0.0)

class_name Panels
extends CanvasLayer
# Меню: сумка, крафт, постройка, настройки, карта, пауза. Строится кодом.

var main: Node = null
var root: Control
var body: VBoxContainer
var tabs: HBoxContainer
var page: String = "bag"
var map_tex: TextureRect
var map_marks: Control
var theme_res: Theme

const PAGES := [["bag", "Сумка"], ["craft", "Крафт"], ["build", "Дом"], ["settings", "Настройки"], ["map", "Карта"], ["game", "Игра"]]


func _ready() -> void:
	layer = 20
	theme_res = Theme.new()
	theme_res.default_font_size = 22
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = theme_res
	root.visible = false
	add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 70
	panel.offset_right = -70
	panel.offset_top = 24
	panel.offset_bottom = -24
	root.add_child(panel)
	var vb := VBoxContainer.new()
	panel.add_child(vb)
	var head := HBoxContainer.new()
	vb.add_child(head)
	tabs = HBoxContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tabs)
	for p in PAGES:
		var b := Button.new()
		b.text = str(p[1])
		b.custom_minimum_size = Vector2(110, 52)
		var pid: String = str(p[0])
		b.pressed.connect(func() -> void: show_page(pid))
		tabs.add_child(b)
	var close := Button.new()
	close.text = "Закрыть"
	close.custom_minimum_size = Vector2(130, 52)
	close.pressed.connect(close_panel)
	head.add_child(close)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(sc)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(body)
	Game.inv_changed.connect(_on_inv)


func _on_inv() -> void:
	if root.visible and (page == "bag" or page == "craft" or page == "build"):
		show_page(page)


func open(p: String) -> void:
	root.visible = true
	Game.ui_open = true
	Game.paused = true
	show_page(p)


func close_panel() -> void:
	root.visible = false
	Game.ui_open = false
	Game.paused = false
	Game.save_settings()
	main.apply_settings()


func is_open() -> bool:
	return root.visible


func _clear() -> void:
	for c in body.get_children():
		c.queue_free()


func _label(text: String, col: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", col)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(l)
	return l


func _row(text: String, btn_text: String, enabled: bool, cb: Callable, col: Color = Color.WHITE) -> void:
	var h := HBoxContainer.new()
	body.add_child(h)
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_color_override("font_color", col)
	h.add_child(l)
	if btn_text != "":
		var b := Button.new()
		b.text = btn_text
		b.disabled = not enabled
		b.custom_minimum_size = Vector2(170, 52)
		b.pressed.connect(cb)
		h.add_child(b)


func show_page(p: String) -> void:
	page = p
	_clear()
	match p:
		"bag":
			_page_bag()
		"craft":
			_page_craft()
		"build":
			_page_build()
		"settings":
			_page_settings()
		"map":
			_page_map()
		"game":
			_page_game()


func _page_bag() -> void:
	var pl: Player = main.player
	_label("Здоровье %d/%d   Броня %d   Урон %d" % [int(pl.hp), int(Game.max_hp()), int(Game.armor()), int(Game.best_dmg() * Game.dmg_mult())], Color(1, 0.9, 0.6))
	var bt: Dictionary = Game.best_tool("axe")
	var bp: Dictionary = Game.best_tool("pick")
	_label("Топор: уровень %d   Кирка: уровень %d   (лучшее оружие и броня выбираются автоматически)" % [int(bt["tier"]), int(bp["tier"])], Color(0.8, 0.9, 1.0))
	for k in Game.trophies.keys():
		var bd: Dictionary = Game.BOSSES[int(k)]
		_label("Сила: %s" % str(bd["power"]), Color(0.7, 1.0, 0.8))
	var any: bool = false
	for id in Game.ITEMS.keys():
		var n: int = Game.count(str(id))
		if n <= 0:
			continue
		any = true
		var d: Dictionary = Game.ITEMS[id]
		var is_food: bool = d.has("food")
		var sid: String = str(id)
		_row("%s  x%d" % [str(d["n"]), n], "Съесть" if is_food else "", true, func() -> void: pl.eat(sid))
	if not any:
		_label("Сумка пуста. Бейте деревья и собирайте камни, ягоды и грибы.")


func _page_craft() -> void:
	var pl: Player = main.player
	_label("Верстак, кузница и костёр нужно построить во вкладке «Дом» и стоять рядом (до 10 м).", Color(0.8, 0.9, 1.0))
	for r in Game.RECIPES:
		var rd: Dictionary = r
		var out: String = str(rd["o"])
		var st: String = str(rd["s"])
		var cost: Dictionary = rd["c"]
		var n: int = int(rd.get("n", 1))
		var near: bool = main.world.station_near(pl.position, st)
		var afford: bool = Game.can_afford(cost)
		var txt: String = "%s%s\n   %s  [%s]" % [Game.item_name(out), (" x%d" % n) if n > 1 else "", Game.cost_text(cost), "ок" if near else str(Game.STATION_NAMES[st])]
		var rr: Dictionary = rd
		_row(txt, "Создать", near and afford, func() -> void: _craft(rr), Color.WHITE if (near and afford) else Color(0.6, 0.6, 0.6))


func _craft(rd: Dictionary) -> void:
	var cost: Dictionary = rd["c"]
	if not Game.can_afford(cost):
		return
	Game.pay(cost)
	Game.add_item(str(rd["o"]), int(rd.get("n", 1)))
	Game.note("Создано: %s" % Game.item_name(str(rd["o"])))


func _page_build() -> void:
	_label("Выберите деталь. Потом закройте меню и жмите «Поставить». Стены крепятся к краям клеток 4×4 м. Сносить можно кнопкой «Снести» (материалы возвращаются).", Color(0.8, 0.9, 1.0))
	for id in Game.PIECES.keys():
		var d: Dictionary = Game.PIECES[id]
		var cost: Dictionary = d["c"]
		var afford: bool = Game.can_afford(cost)
		var sid: String = str(id)
		_row("%s\n   %s" % [str(d["n"]), Game.cost_text(cost)], "Строить", true, func() -> void: _start_build(sid), Color.WHITE if afford else Color(0.75, 0.6, 0.6))


func _start_build(id: String) -> void:
	main.builder.start(id)
	close_panel()


func _slider(label: String, val: float, mn: float, mx: float, step: float, cb: Callable) -> void:
	var h := HBoxContainer.new()
	body.add_child(h)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(300, 0)
	h.add_child(l)
	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.value = val
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size = Vector2(300, 44)
	s.value_changed.connect(cb)
	h.add_child(s)
	var v := Label.new()
	v.text = str(snappedf(val, 0.01))
	v.custom_minimum_size = Vector2(70, 0)
	s.value_changed.connect(func(x: float) -> void: v.text = str(snappedf(x, 0.01)))
	h.add_child(v)


func _check(label: String, val: bool, cb: Callable) -> void:
	var c := CheckButton.new()
	c.text = label
	c.button_pressed = val
	c.custom_minimum_size = Vector2(0, 52)
	c.toggled.connect(cb)
	body.add_child(c)


func _page_settings() -> void:
	var s: Dictionary = Game.settings
	_label("Качество графики (сразу ставит все параметры ниже):")
	var h := HBoxContainer.new()
	body.add_child(h)
	for q in [[0, "Низкое (Poco M5s)"], [1, "Среднее"], [2, "Высокое"]]:
		var b := Button.new()
		b.text = str(q[1])
		b.custom_minimum_size = Vector2(0, 56)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var qi: int = int(q[0])
		b.pressed.connect(func() -> void:
			Game.apply_preset(qi)
			main.apply_settings()
			show_page("settings"))
		h.add_child(b)
	_label("Частота кадров:")
	var h2 := HBoxContainer.new()
	body.add_child(h2)
	for f in [30, 45, 60]:
		var b2 := Button.new()
		b2.text = "%d FPS%s" % [f, " *" if int(s["fps"]) == f else ""]
		b2.custom_minimum_size = Vector2(0, 52)
		b2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var fi: int = f
		b2.pressed.connect(func() -> void:
			Game.settings["fps"] = fi
			main.apply_settings()
			show_page("settings"))
		h2.add_child(b2)
	_slider("Дальность прорисовки (чанки)", float(s["view"]), 2.0, 6.0, 1.0, func(x: float) -> void: Game.settings["view"] = int(x); main.apply_settings())
	_slider("Разрешение 3D", float(s["scale"]), 0.45, 1.0, 0.05, func(x: float) -> void: Game.settings["scale"] = x; main.apply_settings())
	_slider("Плотность леса", float(s["density"]), 0.2, 1.0, 0.05, func(x: float) -> void: Game.settings["density"] = x)
	_slider("Детальность рельефа", float(s["tres"]), 6.0, 16.0, 2.0, func(x: float) -> void: Game.settings["tres"] = int(x))
	_slider("Макс. существ вокруг", float(s["enemies"]), 2.0, 16.0, 1.0, func(x: float) -> void: Game.settings["enemies"] = int(x))
	_check("Тени", bool(s["shadows"]), func(v: bool) -> void: Game.settings["shadows"] = v; main.apply_settings())
	_check("Показывать FPS", bool(s["showfps"]), func(v: bool) -> void: Game.settings["showfps"] = v)
	_check("Инвертировать камеру по вертикали", bool(s["invert"]), func(v: bool) -> void: Game.settings["invert"] = v)
	_slider("Размер джойстика", float(s["joy"]), 0.7, 1.5, 0.1, func(x: float) -> void: Game.settings["joy"] = x)
	_slider("Чувствительность камеры", float(s["look"]), 0.4, 2.5, 0.1, func(x: float) -> void: Game.settings["look"] = x)
	_slider("Размер кнопок", float(s["btn"]), 0.7, 1.4, 0.1, func(x: float) -> void: Game.settings["btn"] = x; main.hud._layout())
	_label("Плотность леса и детальность рельефа применятся к новым чанкам при движении.", Color(0.7, 0.7, 0.7))


func _page_map() -> void:
	var w: World = main.world
	if not w.map_ready:
		_label("Карта рисуется...")
		return
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(380, 380)
	body.add_child(holder)
	map_tex = TextureRect.new()
	map_tex.texture = ImageTexture.create_from_image(w.map_image)
	map_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	map_tex.stretch_mode = TextureRect.STRETCH_SCALE
	map_tex.size = Vector2(380, 380)
	holder.add_child(map_tex)
	map_marks = Control.new()
	map_marks.size = Vector2(380, 380)
	holder.add_child(map_marks)
	map_marks.draw.connect(_draw_marks)
	map_marks.queue_redraw()
	_label("Красные точки: алтари боссов (в порядке силы: лес, горы, снег). Серые: входы в шахты. Белая: вы.", Color(0.85, 0.85, 0.85))


func _w2m(x: float, z: float) -> Vector2:
	var span: float = Game.WORLD_R * 1.05
	return Vector2((x / (2.0 * span) + 0.5) * 380.0, (z / (2.0 * span) + 0.5) * 380.0)


func _draw_marks() -> void:
	var w: World = main.world
	for a in w.altars:
		var ap: Vector3 = a["pos"]
		var c: Vector2 = _w2m(ap.x, ap.z)
		map_marks.draw_circle(c, 6.0, Color(0.9, 0.1, 0.1))
		map_marks.draw_string(ThemeDB.fallback_font, c + Vector2(8, 5), str(a["id"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
	for m in w.mine_entries:
		var mp: Vector3 = m["pos"]
		map_marks.draw_circle(_w2m(mp.x, mp.z), 4.0, Color(0.25, 0.25, 0.3))
	var pp: Vector3 = main.player.position
	if w.in_mine:
		pp = main.player.last_surface
	map_marks.draw_circle(_w2m(pp.x, pp.z), 6.0, Color.WHITE)
	map_marks.draw_arc(_w2m(pp.x, pp.z), 8.0, 0.0, TAU, 16, Color.BLACK, 2.0)


func _page_game() -> void:
	_row("Продолжить", "Играть", true, close_panel)
	_row("Сохранить игру", "Сохранить", true, func() -> void:
		main.save_game()
		Game.note("Игра сохранена"))
	_row("Новая игра (сохранение будет стёрто)", "Новая игра", true, func() -> void:
		main.new_game()
		close_panel())
	_row("Сменить зерно мира: новая карта (сброс прогресса)", "Другая карта", true, func() -> void:
		main.new_game(randi() % 100000 + 1)
		close_panel())
	_row("Выйти из игры (прогресс сохранится)", "Выйти", true, func() -> void:
		main.save_game()
		get_tree().quit())
	_label("Управление: левый палец — движение (толкните до упора — бег), правый — камера, «Удар» — бить врагов и добывать, «Действие» — алтарь, шахта, кровать, костёр, «Дом» — строительство.", Color(0.8, 0.9, 1.0))
	_label("На ПК: WASD, пробел, J — удар, мышь — камера (зажать ЛКМ).", Color(0.7, 0.7, 0.7))

extends Node2D
## Main menu: pick a Commander, build an 8-card deck, choose difficulty, start a battle.

const D := preload("res://scripts/data/game_data.gd")
const C_INK := Color("#1A1420")
const C_GOLD := Color("#E8B547")
const C_GOLD_LIGHT := Color("#F5D27A")
const DIFFS := ["Easy", "Normal", "Hard"]

var font: Font
var tex := {}
var vs := Vector2(720, 1280)
var top := 0.0
var msg := ""
var msg_time := 0.0


func _ready() -> void:
	font = ThemeDB.fallback_font
	for id in D.CARDS.keys():
		tex["card_" + id] = load("res://assets/art/cards/%s.svg" % id)
	for key in D.COMMANDERS.keys():
		tex["cmd_" + key] = load("res://assets/art/commanders/%s_blue.svg" % key)
	tex["crest"] = load("res://assets/art/crest.svg")
	if OS.get_environment("WC_AUTOSTART") == "1":
		get_tree().change_scene_to_file.call_deferred("res://scenes/battle.tscn")


func _process(delta: float) -> void:
	vs = get_viewport_rect().size
	top = maxf(0.0, (vs.y - 1280.0) * 0.5)
	msg_time = maxf(0.0, msg_time - delta)
	queue_redraw()


func _cmd_rect(i: int) -> Rect2:
	return Rect2(24 + i * 348, top + 262, 324, 290)


func _card_rect(i: int) -> Rect2:
	var col := i % 6
	var row := i / 6
	return Rect2(18 + col * 116, top + 612 + row * 162, 106, 150)


func _diff_rect(i: int) -> Rect2:
	return Rect2(60 + i * 206, top + 968, 190, 60)


func _battle_rect() -> Rect2:
	return Rect2(vs.x * 0.5 - 210, top + 1100, 420, 110)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventScreenTouch and event.pressed):
		return
	var p: Vector2 = event.position
	for i in 2:
		if _cmd_rect(i).has_point(p):
			AppState.commander = D.COMMANDERS.keys()[i]
			AppState.save_state()
			return
	var ids: Array = D.CARDS.keys()
	for i in ids.size():
		if _card_rect(i).has_point(p):
			var id: String = ids[i]
			if AppState.deck.has(id):
				AppState.deck.erase(id)
			elif AppState.deck.size() < D.DECK_SIZE:
				AppState.deck.append(id)
			else:
				_say("Deck is full: tap a card to take it out first")
			AppState.save_state()
			return
	for i in 3:
		if _diff_rect(i).has_point(p):
			AppState.difficulty = i
			AppState.save_state()
			return
	if _battle_rect().has_point(p):
		if AppState.deck.size() != D.DECK_SIZE:
			_say("Pick exactly 8 cards")
			return
		get_tree().change_scene_to_file("res://scenes/battle.tscn")


func _say(t: String) -> void:
	msg = t
	msg_time = 1.6


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, vs), Color("#10162A"))
	draw_rect(Rect2(0, 0, vs.x, top + 236), Color("#1B2446"))
	draw_texture_rect(tex["crest"], Rect2(vs.x * 0.5 - 233, top + 34, 112, 127), false)
	_text("WARCROWN", Vector2(vs.x * 0.5 + 60, top + 120), 66, C_GOLD_LIGHT, true)
	draw_string(font, Vector2(vs.x * 0.5 - 100, top + 162), "Lead your army. Win the Hill.", HORIZONTAL_ALIGNMENT_CENTER, 320, 20, Color("#D6CFC0"))
	draw_string(font, Vector2(0, top + 214), "Record %d-%d   Win streak %d" % [AppState.wins, AppState.losses, AppState.streak], HORIZONTAL_ALIGNMENT_CENTER, vs.x, 18, Color("#9FB4E6"))
	draw_string(font, Vector2(24, top + 252), "COMMANDER", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, C_GOLD)
	var keys: Array = D.COMMANDERS.keys()
	for i in 2:
		var r := _cmd_rect(i)
		var c: Dictionary = D.COMMANDERS[keys[i]]
		var sel: bool = AppState.commander == keys[i]
		draw_rect(r, Color("#22305E") if sel else Color("#182040"))
		draw_texture_rect(tex["cmd_" + keys[i]], Rect2(r.position + Vector2(8, 10), Vector2(132, 169)), false, Color.WHITE if sel else Color(0.6, 0.6, 0.7))
		draw_string(font, r.position + Vector2(146, 44), c.name, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 150, 24, C_GOLD_LIGHT)
		draw_string(font, r.position + Vector2(146, 72), c.role + "  ·  HP %d" % c.hp, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color("#BDB5A4"))
		draw_string(font, r.position + Vector2(146, 110), "Ultimate", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, C_GOLD)
		draw_string(font, r.position + Vector2(146, 134), c.ult_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color.WHITE)
		_wrap(c.ult_desc, Vector2(r.position.x + 14, r.position.y + 210), r.size.x - 28, 16, Color("#D6CFC0"))
		draw_rect(r, C_GOLD if sel else Color("#3A3F55"), false, 4.0 if sel else 2.0)
	draw_string(font, Vector2(24, top + 598), "DECK  %d/%d   (tap to add or remove)" % [AppState.deck.size(), D.DECK_SIZE], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, C_GOLD)
	var ids: Array = D.CARDS.keys()
	for i in ids.size():
		var r := _card_rect(i)
		var id: String = ids[i]
		var c: Dictionary = D.CARDS[id]
		var inn: bool = AppState.deck.has(id)
		draw_rect(r, Color("#1B2446"))
		draw_texture_rect(tex["card_" + id], Rect2(r.position + Vector2(3, 3), Vector2(r.size.x - 6, (r.size.x - 6) * 0.85)), false, Color.WHITE if inn else Color(0.4, 0.4, 0.46))
		draw_string(font, r.position + Vector2(0, 112), c.name, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 14, C_GOLD_LIGHT if inn else Color("#7A7F93"))
		draw_string(font, r.position + Vector2(0, 134), c.type.capitalize(), HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 12, Color("#BDB5A4"))
		draw_rect(r, D.RARITY_COLORS[c.rarity] if inn else Color("#3A3F55"), false, 4.0)
		var gem := r.position + Vector2(16, 16)
		draw_circle(gem, 13.0, Color("#B04DFF"))
		_text(str(c.cost), gem + Vector2(0, 7), 18, Color.WHITE, true)
		if inn:
			draw_circle(r.end - Vector2(16, 16), 11.0, C_GOLD)
			draw_polyline(PackedVector2Array([r.end - Vector2(21, 16), r.end - Vector2(17, 11), r.end - Vector2(10, 21)]), C_INK, 3.0)
	draw_string(font, Vector2(24, top + 956), "DIFFICULTY", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, C_GOLD)
	for i in 3:
		var r := _diff_rect(i)
		var sel: bool = AppState.difficulty == i
		draw_rect(r, C_GOLD if sel else Color("#182040"))
		draw_rect(r, C_GOLD, false, 2.0)
		draw_string(font, r.position + Vector2(0, 40), DIFFS[i], HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 22, C_INK if sel else C_GOLD_LIGHT)
	var b := _battle_rect()
	var ok: bool = AppState.deck.size() == D.DECK_SIZE
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 300.0)
	if ok:
		draw_rect(b.grow(4 + pulse * 4), Color(C_GOLD, 0.25))
	draw_rect(b, C_GOLD if ok else Color("#3A3F55"))
	draw_rect(b, C_INK, false, 4.0)
	_text("BATTLE", b.get_center() + Vector2(0, 18), 50, C_INK if ok else Color("#7A7F93"), false)
	if msg_time > 0.0:
		draw_string(font, Vector2(0, top + 1080), msg, HORIZONTAL_ALIGNMENT_CENTER, vs.x, 20, Color("#FF9A9A"))


func _text(t: String, center: Vector2, size: int, col: Color, outline: bool) -> void:
	var origin := center - Vector2(400, 0)
	if outline:
		draw_string_outline(font, origin, t, HORIZONTAL_ALIGNMENT_CENTER, 800, size, 8, C_INK)
	draw_string(font, origin, t, HORIZONTAL_ALIGNMENT_CENTER, 800, size, col)


func _wrap(text: String, at: Vector2, width: float, size: int, col: Color) -> void:
	var line := ""
	var y := at.y
	for w in text.split(" "):
		var test: String = w if line == "" else line + " " + w
		if font.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width and line != "":
			draw_string(font, Vector2(at.x, y), line, HORIZONTAL_ALIGNMENT_LEFT, width, size, col)
			y += size + 6
			line = w
		else:
			line = test
	if line != "":
		draw_string(font, Vector2(at.x, y), line, HORIZONTAL_ALIGNMENT_LEFT, width, size, col)

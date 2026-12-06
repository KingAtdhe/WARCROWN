extends Node2D
## Battle screen: renders BattleSim in a 2.5D style using the WARCROWN Art sprites, handles touch
## input (drag cards, steer the Commander, perks, captures, ultimate) and adds game feel.

const D := preload("res://scripts/data/game_data.gd")

const TOP_H := 78.0
const HUD_H := 300.0
const C_INK := Color("#1A1420")
const C_GOLD := Color("#E8B547")
const C_GOLD_LIGHT := Color("#F5D27A")
const C_NIGHT := Color("#1B2446")
const C_VALOR := Color("#B04DFF")
const ENEMY_NAMES := ["Lord Harrow", "Baron Ashveil", "Warlord Grimtooth"]

var sim: BattleSim
var bot: BotAI
var player_bot: BotAI  # only for the attract/demo mode
var demo := false
var font: Font
var tex := {}
var acc := 0.0
var started := false
var countdown := 2.2
var hitstop := 0.0
var shake := 0.0
var prev_pos := {}
var flash := {}
var effects: Array = []
var floaters: Array = []
var banner_text := ""
var banner_sub := ""
var banner_time := 0.0
var banner_color := C_GOLD
var selected_slot := -1
var dragging := false
var drag_pos := Vector2.ZERO
var cmd_drag := false
var touch_start := Vector2.ZERO
var result_shown := false
var result_time := 0.0
var enemy_name := "Lord Harrow"
var time_scale := 1.0
# Commanders rendered from the 3D model in Blender (sprite atlases + meta).
var cmd_sprites := {}
var cmd_anim := [{"name": "idle", "t": 0.0, "dir": Vector2(0, 1)}, {"name": "idle", "t": 0.0, "dir": Vector2(0, -1)}]
var corpses: Array = []

# Layout, recomputed every frame from the viewport size.
var vs := Vector2(720, 1280)
var tw := 40.0
var th := 28.0
var arena_y := 80.0
var hud_y := 980.0


func _ready() -> void:
	font = ThemeDB.fallback_font
	_load_textures()
	sim = BattleSim.new()
	var seed_value := int(Time.get_unix_time_from_system()) & 0x7FFFFFFF
	var ai_deck: Array = D.AI_DECKS[seed_value % D.AI_DECKS.size()]
	var ai_cmd := "kaela" if seed_value % 2 == 0 else "vael"
	if OS.get_environment("WC_ENEMY_CMD") != "":
		ai_cmd = OS.get_environment("WC_ENEMY_CMD")
	enemy_name = ENEMY_NAMES[seed_value % ENEMY_NAMES.size()]
	demo = OS.get_environment("WC_DEMO") == "1"
	sim.setup(seed_value, AppState.deck, ai_deck, AppState.commander, ai_cmd)
	bot = BotAI.new(1, AppState.difficulty, seed_value ^ 0x5A5A)
	if demo:
		player_bot = BotAI.new(0, 2, seed_value ^ 0x1234)
		var ts := OS.get_environment("WC_TIMESCALE")
		if ts != "":
			time_scale = float(ts)
	if OS.get_environment("WC_SHOTS") != "":
		_shot_times = Array(OS.get_environment("WC_SHOTS").split(","))
	_snapshot_positions()
	_banner("BATTLE!", "Win Banner Hill. Break their castle.", C_GOLD, 2.0)


func _load_textures() -> void:
	for id in D.CARDS.keys():
		tex["card_" + id] = load("res://assets/art/cards/%s.svg" % id)
	for key in D.UNITS.keys():
		var art: String = D.UNITS[key].art
		tex["unit_%s_0" % key] = load("res://assets/art/units/%s_blue.svg" % art)
		tex["unit_%s_1" % key] = load("res://assets/art/units/%s_red.svg" % art)
	for key in D.COMMANDERS.keys():
		tex["cmd_%s_0" % key] = load("res://assets/art/commanders/%s_blue.svg" % key)
		tex["cmd_%s_1" % key] = load("res://assets/art/commanders/%s_red.svg" % key)
	tex["crest"] = load("res://assets/art/crest.svg")
	for key in D.COMMANDERS.keys():
		var mp := "res://assets/art/sprites/%s/meta.json" % key
		if not ResourceLoader.exists(mp):
			continue
		var meta: Dictionary = load(mp).data
		var tx := {}
		for a in meta.anims.keys():
			for t in 2:
				tx["%s_%d" % [a, t]] = load("res://assets/art/sprites/%s/%s_%d.png" % [key, a, t])
		cmd_sprites[key] = {"meta": meta, "tex": tx}


# ---------------------------------------------------------------- loop

var _shot_times: Array = []
var _clock := 0.0


func _capture_shots(delta: float) -> void:
	# Dev aid: WC_SHOTS="5,30,90" WC_SHOT_DIR=/tmp saves screenshots at those sim seconds.
	if _shot_times.is_empty():
		return
	_clock = sim.tick * D.DT
	if _clock >= float(_shot_times[0]):
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/battle_%03d.png" % [OS.get_environment("WC_SHOT_DIR"), int(_shot_times[0])])
		_shot_times.pop_front()
		if _shot_times.is_empty():
			get_tree().quit()


func _process(delta: float) -> void:
	_capture_shots(delta)
	_layout()
	delta *= time_scale
	shake = maxf(0.0, shake - delta * 30.0)
	banner_time = maxf(0.0, banner_time - delta)
	for k in flash.keys():
		flash[k] -= delta
		if flash[k] <= 0.0:
			flash.erase(k)
	for f in floaters:
		f.t += delta
	floaters = floaters.filter(func(f): return f.t < f.dur)
	for e in effects:
		e.t += delta
	effects = effects.filter(func(e): return e.t < e.dur)
	for st in cmd_anim:
		st.t += delta
	for c in corpses:
		c.t += delta
	corpses = corpses.filter(func(c): return c.t < 3.0)
	if not started:
		countdown -= delta
		if countdown <= 0.0:
			started = true
		queue_redraw()
		return
	if sim.result != -2:
		if not result_shown:
			result_shown = true
			AppState.record_result(sim.result)
		result_time += delta
		queue_redraw()
		return
	if hitstop > 0.0:
		hitstop -= delta
		queue_redraw()
		return
	acc += delta
	var steps := 0
	while acc >= D.DT and steps < 6:
		acc -= D.DT
		steps += 1
		_snapshot_positions()
		for a in bot.think(sim):
			sim.apply(a)
		if player_bot != null:
			for a in player_bot.think(sim):
				sim.apply(a)
		sim.step()
		_consume_events()
		if sim.result != -2:
			break
	_update_cmd_anims()
	queue_redraw()


func _update_cmd_anims() -> void:
	for team in 2:
		var c := sim.commander(team)
		if c == null or not cmd_sprites.has(c.unit):
			continue
		var st: Dictionary = cmd_anim[team]
		var meta: Dictionary = cmd_sprites[c.unit].meta
		var tgt = sim.get_ent(c.target_id)
		var moved: Vector2 = c.pos - prev_pos.get(c.id, c.pos)
		if c.moving and moved.length() > 0.0005:
			st.dir = moved.normalized()
		elif tgt != null and tgt.alive:
			st.dir = (tgt.pos - c.pos).normalized()
		var busy: bool = (st.name == "attack" or st.name == "ult") and st.t < meta.anims[st.name].frames / float(meta.anims[st.name].fps)
		if busy:
			continue
		# Start the swing a little before the blow lands so the strike frame meets the hit.
		if tgt != null and tgt.alive and sim._in_range(c, tgt) and c.cooldown <= 0.5 and not c.moving:
			st.name = "attack"
			st.t = 0.0
			continue
		var want := "walk" if c.moving else "idle"
		if st.name != want:
			st.name = want
			st.t = 0.0


func _dir_row(d: Vector2) -> Array:
	var ang := rad_to_deg(atan2(absf(d.x), d.y))
	var row := clampi(int(round(ang / 45.0)), 0, 4)
	return [row, d.x < -0.05]


func _snapshot_positions() -> void:
	prev_pos.clear()
	for e in sim.ents:
		prev_pos[e.id] = e.pos


func _layout() -> void:
	vs = get_viewport_rect().size
	tw = vs.x / D.ARENA_W
	var avail := vs.y - TOP_H - HUD_H
	th = clampf(avail / D.ARENA_H, 22.0, 36.0)
	arena_y = TOP_H + (avail - th * D.ARENA_H) * 0.5
	hud_y = vs.y - HUD_H


func to_screen(p: Vector2) -> Vector2:
	return Vector2(p.x * tw, arena_y + p.y * th)


func to_tile(s: Vector2) -> Vector2:
	return Vector2(s.x / tw, (s.y - arena_y) / th)


func _ipos(e) -> Vector2:
	var a: float = clampf(acc / D.DT, 0.0, 1.0)
	var p0: Vector2 = prev_pos.get(e.id, e.pos)
	return p0.lerp(e.pos, a)


# ---------------------------------------------------------------- events -> feel

func _consume_events() -> void:
	for ev in sim.events:
		match ev.t:
			"hit":
				flash[ev.id] = 0.12
				var tgt = sim.get_ent(ev.id)
				var is_tower: bool = tgt != null and (tgt.kind == "tower" or tgt.kind == "king")
				if ev.big or is_tower:
					floaters.append({"text": "-%d" % int(ev.amount), "pos": ev.pos, "t": 0.0, "dur": 0.8,
						"color": Color.WHITE if not is_tower else Color("#FFD9D9"), "size": 30 if ev.big else 24})
				if ev.big:
					shake = maxf(shake, 7.0)
					hitstop = maxf(hitstop, 0.05)
				elif is_tower and tgt.team == 0:
					shake = maxf(shake, 2.5)
			"death":
				if ev.kind == "commander" and cmd_sprites.has(ev.unit):
					corpses.append({"unit": ev.unit, "team": ev.team, "pos": ev.pos, "dir": cmd_anim[ev.team].dir, "t": 0.0})
					cmd_anim[ev.team].name = "idle"
				effects.append({"kind": "puff", "pos": ev.pos, "t": 0.0, "dur": 0.45,
					"color": D.TEAM_COLORS[ev.team] if ev.team >= 0 else C_GOLD})
				if ev.kind == "tower" or ev.kind == "king":
					shake = 14.0
					hitstop = 0.12
					effects.append({"kind": "blast", "pos": ev.pos, "t": 0.0, "dur": 0.7, "radius": 2.6,
						"color": Color("#F26B2E")})
			"crown":
				var mine: bool = ev.team == 0
				_banner("CROWN!" if mine else "TOWER LOST", "%d crown%s" % [ev.crowns, "s" if ev.crowns != 1 else ""],
					D.TEAM_COLORS[ev.team], 1.6)
			"spell":
				var col := Color("#F26B2E")
				if ev.card == "frost_burst":
					col = Color("#9FDCF5")
				elif ev.card == "healing_banner":
					col = Color("#7BE07B")
				effects.append({"kind": "blast", "pos": ev.pos, "t": 0.0, "dur": 0.55, "radius": ev.radius, "color": col})
				if ev.card == "fireball":
					shake = maxf(shake, 6.0)
			"splash":
				effects.append({"kind": "blast", "pos": ev.pos, "t": 0.0, "dur": 0.3, "radius": ev.radius,
					"color": Color("#D9A6FF")})
			"play":
				if D.CARDS[ev.card].type != "spell":
					effects.append({"kind": "ring", "pos": ev.pos, "t": 0.0, "dur": 0.5, "radius": 1.4,
						"color": D.TEAM_COLORS[ev.team]})
				if ev.card == "war_drums":
					_banner("WAR DRUMS", "+35% attack speed" if ev.team == 0 else "Enemy drums are beating", C_GOLD, 1.2)
			"hill":
				_banner("BANNER HILL TAKEN" if ev.team == 0 else "HILL LOST", "+%d%% Valor speed" % int((1.0 if sim.rally_horn else D.HILL_BONUS) * 100) if ev.team == 0 else "Take it back!", D.TEAM_COLORS[ev.team], 1.4)
				effects.append({"kind": "ring", "pos": D.HILL_POS, "t": 0.0, "dur": 0.8, "radius": 2.8,
					"color": D.TEAM_COLORS[ev.team]})
			"omen_warn":
				_banner("WAR OMEN", D.OMENS[ev.omen].name + " in 5 s", Color("#E5484D"), 2.0)
			"omen_start":
				_banner(D.OMENS[ev.omen].name.to_upper(), D.OMENS[ev.omen].desc, Color("#E5484D"), 2.2)
				shake = maxf(shake, 6.0)
			"capture_drop":
				if ev.team == 0:
					floaters.append({"text": "BROKEN BANNER! TAP", "pos": ev.pos + Vector2(0, -1.2), "t": 0.0,
						"dur": 1.2, "color": C_GOLD_LIGHT, "size": 22})
			"captured":
				if ev.team == 0:
					_banner("CAPTURED", D.CARDS[ev.card].name + " joins your hand", C_GOLD, 1.2)
			"level_up":
				if ev.team == 0:
					_banner("LEVEL %d" % ev.level, "Pick a perk", C_GOLD, 1.0)
				effects.append({"kind": "ring", "pos": _cmd_pos(ev.team), "t": 0.0, "dur": 0.7, "radius": 1.8, "color": C_GOLD})
			"ult":
				cmd_anim[ev.team].name = "ult"
				cmd_anim[ev.team].t = 0.0
				shake = maxf(shake, 9.0)
				hitstop = maxf(hitstop, 0.08)
				if ev.kind == "volley":
					effects.append({"kind": "volley", "pos": ev.pos, "t": 0.0, "dur": 0.7, "color": D.TEAM_COLORS[ev.team]})
				else:
					effects.append({"kind": "ring", "pos": ev.pos, "t": 0.0, "dur": 0.6, "radius": 3.5, "color": C_GOLD})
			"gold":
				floaters.append({"text": "+3 VALOR", "pos": ev.pos, "t": 0.0, "dur": 1.2, "color": Color("#D9A6FF"), "size": 28})
			"overtime":
				_banner("OVERTIME", "Double Valor. Next crown wins!", Color("#E5484D"), 2.0)
			"end":
				var w: int = ev.winner
				_banner("VICTORY" if w == 0 else ("DEFEAT" if w == 1 else "DRAW"), "", C_GOLD if w == 0 else Color("#E5484D"), 99.0)


func _cmd_pos(team: int) -> Vector2:
	var c := sim.commander(team)
	return c.pos if c != null else D.HILL_POS


func _banner(text: String, sub: String, color: Color, dur: float) -> void:
	banner_text = text
	banner_sub = sub
	banner_color = color
	banner_time = dur


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_on_press(event.position)
		else:
			_on_release(event.position)
	elif event is InputEventScreenDrag:
		drag_pos = event.position
		if selected_slot >= 0 and event.position.distance_to(touch_start) > 12.0:
			dragging = true


func _on_press(p: Vector2) -> void:
	touch_start = p
	drag_pos = p
	if sim.result != -2:
		if result_time > 0.6:
			_result_tap(p)
		return
	if p.y < TOP_H and p.x < 110:
		AppState.record_result(1)
		get_tree().change_scene_to_file("res://scenes/menu.tscn")
		return
	if not started:
		return
	# Perk choice.
	if not sim.perk_offer[0].is_empty():
		for i in sim.perk_offer[0].size():
			if _perk_rect(i).has_point(p):
				sim.apply({"type": "perk", "team": 0, "index": i})
				return
	# Ultimate.
	if p.distance_to(_ult_center()) <= 50.0:
		if sim.ult_ready(0):
			sim.apply({"type": "ult", "team": 0})
		return
	# Hand.
	for slot in [0, 1, 2, 3, 4]:
		if _slot_rect(slot).has_point(p):
			if slot == 4 and sim.bonus_card[0] == "":
				if not sim.capture[0].is_empty():
					sim.apply({"type": "capture", "team": 0})
				return
			selected_slot = -1 if selected_slot == slot else slot
			dragging = false
			return
	if p.y >= hud_y:
		return
	# Broken Banner on the field.
	if not sim.capture[0].is_empty():
		if p.distance_to(to_screen(sim.capture[0].pos)) <= 48.0:
			sim.apply({"type": "capture", "team": 0})
			return
	# Commander drag.
	var c := sim.commander(0)
	if c != null and selected_slot < 0 and p.distance_to(to_screen(c.pos)) <= 56.0:
		cmd_drag = true


func _on_release(p: Vector2) -> void:
	if sim.result != -2 or not started:
		return
	if cmd_drag:
		cmd_drag = false
		if p.distance_to(touch_start) > 16.0 and p.y < hud_y:
			sim.apply({"type": "move", "team": 0, "pos": to_tile(p)})
		return
	if selected_slot >= 0:
		if p.y < hud_y and p.y > TOP_H:
			var tile := to_tile(p)
			if sim.apply({"type": "card", "team": 0, "slot": selected_slot, "pos": tile}):
				selected_slot = -1
			elif dragging:
				floaters.append({"text": _why_not(selected_slot, tile), "pos": tile, "t": 0.0, "dur": 0.9,
					"color": Color("#FFD9D9"), "size": 22})
		dragging = false
		return
	# A plain tap on the arena steers the Commander.
	if p.y < hud_y and p.y > TOP_H and p.distance_to(touch_start) < 16.0:
		if sim.commander(0) != null:
			sim.apply({"type": "move", "team": 0, "pos": to_tile(p)})
			effects.append({"kind": "ring", "pos": sim.commander(0).move_target, "t": 0.0, "dur": 0.4, "radius": 0.8, "color": C_GOLD})


func _why_not(slot: int, tile: Vector2) -> String:
	var card := sim.card_in_slot(0, slot)
	if card == "":
		return ""
	var c: Dictionary = D.CARDS[card]
	if sim.valor[0] < c.cost:
		return "Not enough Valor"
	if c.type == "banner" and sim.hill_owner != 0:
		return "Hold Banner Hill first"
	return "Can't deploy there"


func _result_tap(p: Vector2) -> void:
	if _button_rect(0).has_point(p):
		get_tree().reload_current_scene()
	elif _button_rect(1).has_point(p):
		get_tree().change_scene_to_file("res://scenes/menu.tscn")


# ---------------------------------------------------------------- HUD geometry

func _slot_rect(slot: int) -> Rect2:
	if slot == 4:
		return Rect2(10, hud_y + 70, 88, 118)
	return Rect2(106 + slot * 128, hud_y + 54, 120, 172)


func _ult_center() -> Vector2:
	return Vector2(vs.x - 50, hud_y + 120)


func _perk_rect(i: int) -> Rect2:
	var w := (vs.x - 40) / 3.0
	return Rect2(10 + i * (w + 10), hud_y - 150, w, 132)


func _button_rect(i: int) -> Rect2:
	return Rect2(vs.x * 0.5 - 220 + i * 230, vs.y * 0.5 + 120, 210, 84)


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	var sh := Vector2.ZERO
	if shake > 0.0:
		sh = Vector2(randf_range(-shake, shake), randf_range(-shake, shake))
	_current_shake = sh
	draw_set_transform(sh)
	_draw_arena()
	_draw_placement_hint()
	_draw_world()
	_draw_effects()
	draw_set_transform(Vector2.ZERO)
	_draw_top()
	_draw_hud()
	_draw_banner()
	if sim.result != -2:
		_draw_result()


func _draw_arena() -> void:
	draw_rect(Rect2(0, 0, vs.x, vs.y), Color("#10162A"))
	var g1 := Color("#6FBF4A")
	var g2 := Color("#66B342")
	for y in int(D.ARENA_H):
		for x in int(D.ARENA_W):
			draw_rect(Rect2(x * tw, arena_y + y * th, tw + 1, th + 1), g1 if (x + y) % 2 == 0 else g2)
	# Lane paths.
	for lx in [3.5, 14.5]:
		draw_rect(Rect2((lx - 0.45) * tw, arena_y + 6.0 * th, 0.9 * tw, 20.0 * th), Color(0.79, 0.7, 0.49, 0.45))
	# River.
	var ry := arena_y + D.RIVER_TOP * th
	var rh := (D.RIVER_BOTTOM - D.RIVER_TOP) * th
	draw_rect(Rect2(0, ry, vs.x, rh), Color("#3FA7D6"))
	var tt := Time.get_ticks_msec() / 1000.0
	for k in 2:
		var pts := PackedVector2Array()
		for i in 25:
			var x := i * vs.x / 24.0
			pts.append(Vector2(x, ry + rh * (0.3 + 0.4 * k) + sin(tt * 2.0 + i * 0.7 + k) * 3.0))
		draw_polyline(pts, Color("#9FDCF5", 0.7), 2.0)
	# Bridges.
	for i in [0, 2]:
		var cx: float = D.CROSSINGS[i].x
		var hw: float = D.CROSSING_HALF_WIDTH[i] + 0.25
		var r := Rect2((cx - hw) * tw, ry - 6, hw * 2.0 * tw, rh + 12)
		draw_rect(r, Color("#A9784A"))
		for j in 5:
			var yy := r.position.y + (j + 0.5) * r.size.y / 5.0
			draw_line(Vector2(r.position.x, yy), Vector2(r.end.x, yy), C_INK, 2.0)
		draw_rect(r, C_INK, false, 3.0)
	_draw_hill()


func _draw_hill() -> void:
	var c := to_screen(D.HILL_POS)
	var rx := D.HILL_RADIUS * tw
	var ry2 := D.HILL_RADIUS * th * 1.05
	_ellipse(c + Vector2(0, 8), rx * 1.08, ry2, Color("#7B6A52"))
	_ellipse(c, rx, ry2 * 0.95, Color("#B9A88A"))
	_ellipse(c, rx * 0.72, ry2 * 0.62, Color("#8FCB66"))
	_ellipse_outline(c, rx, ry2 * 0.95, C_INK, 3.0)
	# Capture progress.
	if sim.hill_capturer >= 0 and sim.hill_timer > 0.0:
		var frac := sim.hill_timer / D.HILL_CAPTURE_SECONDS
		draw_arc(c, rx * 1.2, -PI / 2, -PI / 2 + TAU * frac, 48, D.TEAM_COLORS[sim.hill_capturer], 6.0)
	if sim.hill_owner >= 0:
		draw_arc(c, rx * 1.2, 0, TAU, 48, Color(D.TEAM_COLORS[sim.hill_owner], 0.55), 3.0)
	# Banner pole.
	var top := c + Vector2(0, -th * 2.4)
	draw_line(c, top, C_INK, 4.0)
	var col: Color = D.TEAM_COLORS[sim.hill_owner] if sim.hill_owner >= 0 else Color("#E9E1CC")
	var wave := sin(Time.get_ticks_msec() / 220.0) * 4.0
	var flag := PackedVector2Array([top, top + Vector2(38, 8 + wave), top + Vector2(0, 20)])
	draw_colored_polygon(flag, col)
	draw_polyline(PackedVector2Array([top, top + Vector2(38, 8 + wave), top + Vector2(0, 20)]), C_INK, 2.5)


func _draw_placement_hint() -> void:
	if selected_slot < 0:
		return
	var card := sim.card_in_slot(0, selected_slot)
	if card == "":
		return
	var c: Dictionary = D.CARDS[card]
	if c.type == "troop" or c.type == "building":
		# Shade the area where troops can't go.
		var forbid := Color(0.8, 0.1, 0.15, 0.22)
		var left_open: bool = not sim.get_ent(sim.tower_ids[1][0]).alive
		var right_open: bool = not sim.get_ent(sim.tower_ids[1][1]).alive
		var y_end := arena_y + (D.RIVER_BOTTOM + 0.5) * th
		var pocket := arena_y + 11.5 * th
		draw_rect(Rect2(0, arena_y, vs.x * 0.5, (pocket if left_open else y_end) - arena_y), forbid)
		draw_rect(Rect2(vs.x * 0.5, arena_y, vs.x * 0.5, (pocket if right_open else y_end) - arena_y), forbid)
		if left_open or right_open:
			draw_rect(Rect2(0, arena_y + D.RIVER_TOP * th, vs.x, (D.RIVER_BOTTOM - D.RIVER_TOP + 0.5) * th), forbid)
	if dragging and drag_pos.y < hud_y:
		var tile := to_tile(drag_pos)
		var ok := sim.can_play(0, selected_slot, tile)
		var col := Color(1, 1, 1, 0.5) if ok else Color(1, 0.3, 0.3, 0.5)
		var rad: float = c.get("radius", 1.0)
		_ellipse(to_screen(tile), rad * tw, rad * th, Color(col, 0.2))
		_ellipse_outline(to_screen(tile), rad * tw, rad * th, col, 3.0)
		var t: Texture2D = tex["card_" + card]
		var sz := Vector2(80, 68)
		draw_texture_rect(t, Rect2(to_screen(tile) - Vector2(sz.x * 0.5, sz.y + 18), sz), false, Color(1, 1, 1, 0.75))


func _draw_world() -> void:
	var list: Array = []
	for e in sim.ents:
		list.append(e)
	list.sort_custom(func(a, b): return (a.pos.y + (100.0 if a.air else 0.0)) < (b.pos.y + (100.0 if b.air else 0.0)))
	_draw_corpses()
	# Shadows first.
	for e in list:
		if not e.alive or e.kind == "tower" or e.kind == "king":
			continue
		var p := to_screen(_ipos(e))
		_ellipse(p + Vector2(0, 2), e.radius * tw * 1.1, e.radius * th * 0.55, Color(0, 0, 0, 0.25))
	for e in list:
		match e.kind:
			"tower", "king":
				_draw_tower(e)
			"cart":
				_draw_cart(e)
			_:
				_draw_unit(e)
	for p in sim.projectiles:
		var a := to_screen(p.pos)
		var b := to_screen(p.to)
		var dir := (b - a).normalized()
		match p.kind:
			"orb":
				draw_circle(a + Vector2(0, -18), 8.0, Color("#D9A6FF"))
				draw_circle(a + Vector2(0, -18), 4.0, Color.WHITE)
			"bolt":
				draw_line(a + Vector2(0, -30), a + Vector2(0, -30) - dir * 18.0, C_INK, 5.0)
				draw_line(a + Vector2(0, -30), a + Vector2(0, -30) - dir * 18.0, Color("#E6EBF2"), 3.0)
			_:
				draw_line(a + Vector2(0, -16), a + Vector2(0, -16) - dir * 16.0, Color("#6B4423"), 3.0)
	# Broken Banner pickup.
	if not sim.capture[0].is_empty():
		var cp := to_screen(sim.capture[0].pos)
		var pulse := 1.0 + 0.15 * sin(Time.get_ticks_msec() / 90.0)
		draw_circle(cp, 30.0 * pulse, Color(C_GOLD, 0.35))
		draw_line(cp + Vector2(-6, 18), cp + Vector2(-6, -22), C_INK, 4.0)
		draw_colored_polygon(PackedVector2Array([cp + Vector2(-6, -22), cp + Vector2(20, -16), cp + Vector2(4, -10), cp + Vector2(18, -2), cp + Vector2(-6, -4)]), C_GOLD)
	# Commander move target marker.
	var me := sim.commander(0)
	if me != null and me.has_move:
		var mt := to_screen(me.move_target)
		_ellipse_outline(mt, 14, 8, C_GOLD, 3.0)
	if cmd_drag and me != null:
		draw_line(to_screen(_ipos(me)), drag_pos, Color(C_GOLD, 0.8), 4.0)
		draw_circle(drag_pos, 10.0, C_GOLD)


func _draw_unit(e) -> void:
	if not e.alive:
		return
	var p := to_screen(_ipos(e))
	var t: Texture2D
	var base_h: float
	var is_cmd: bool = e.kind == "commander"
	if is_cmd and cmd_sprites.has(e.unit):
		_ellipse_outline(p, tw * 0.95, th * 0.55, C_GOLD, 3.0)
		if sim.tick < sim.shield_until[e.team]:
			_ellipse(p + Vector2(0, -th), tw * 3.5, th * 3.5, Color(C_GOLD, 0.12))
			_ellipse_outline(p + Vector2(0, -th), tw * 3.5, th * 3.5, Color(C_GOLD, 0.7), 3.0)
		var col2 := Color(2.0, 2.0, 2.0) if flash.has(e.id) else (Color(0.6, 0.85, 1.4) if e.frozen > 0.0 else Color.WHITE)
		var drop := 0.0
		if e.deploy > 0.0:
			drop = clampf(e.deploy, 0.0, 1.0) * 40.0
		var hgt := _draw_cmd_sprite(e.unit, e.team, cmd_anim[e.team], p + Vector2(0, -drop), col2)
		var head2 := p + Vector2(0, -hgt - 4)
		draw_circle(head2, 5.0, D.TEAM_COLORS[e.team])
		draw_arc(head2, 5.0, 0, TAU, 12, C_INK, 2.0)
		_hp_bar(head2 + Vector2(-22, -14), 44, e.hp / e.max_hp, e.team)
		var lvl2: int = sim.level[e.team]
		for i in 3:
			draw_circle(head2 + Vector2(-12 + i * 12, -24), 4.0, C_GOLD if i < lvl2 else Color("#3A3F55"))
		return
	if is_cmd:
		t = tex["cmd_%s_%d" % [e.unit, e.team]]
		base_h = th * 3.0
		# Gold command ring.
		_ellipse_outline(p, tw * 0.95, th * 0.55, C_GOLD, 3.0)
		if sim.tick < sim.shield_until[e.team]:
			_ellipse(p + Vector2(0, -th), tw * 3.5, th * 3.5, Color(C_GOLD, 0.12))
			_ellipse_outline(p + Vector2(0, -th), tw * 3.5, th * 3.5, Color(C_GOLD, 0.7), 3.0)
	else:
		t = tex["unit_%s_%d" % [e.unit, e.team]]
		base_h = th * 2.0 * D.UNITS[e.unit].scale
	var size := Vector2(base_h * t.get_width() / t.get_height(), base_h)
	var lift := 0.0
	if e.air:
		lift = th * 2.2 + sin(Time.get_ticks_msec() / 160.0 + e.id) * 4.0
	var sx := 1.0
	var sy := 1.0
	if e.moving:
		lift += absf(sin(Time.get_ticks_msec() / 110.0 + e.id)) * 4.0
	if e.attack_anim > 0.0:
		sx = 1.12
		sy = 0.9
	if e.deploy > 0.0:
		var k: float = clampf(1.0 - e.deploy, 0.0, 1.0)
		sy *= 0.4 + 0.6 * k
		lift += (1.0 - k) * 40.0
	var col := Color.WHITE
	if flash.has(e.id):
		col = Color(2.2, 2.2, 2.2)
	elif e.frozen > 0.0:
		col = Color(0.6, 0.85, 1.4)
	elif e.deploy > 0.0:
		col = Color(1, 1, 1, 0.65)
	var facing: float = e.facing
	draw_set_transform(p + Vector2(0, -lift) + _shake_offset(), 0.0, Vector2(sx * (1.0 if facing >= 0.0 else -1.0), sy))
	draw_texture_rect(t, Rect2(Vector2(-size.x * 0.5, -size.y * 0.92), size), false, col)
	draw_set_transform(_shake_offset())
	# Team pip so sides read instantly even for neutral-looking art.
	var head := p + Vector2(0, -size.y * 0.92 * sy - lift - 6)
	draw_circle(head, 5.0, D.TEAM_COLORS[e.team])
	draw_arc(head, 5.0, 0, TAU, 12, C_INK, 2.0)
	if e.hp < e.max_hp or is_cmd:
		var w := maxf(30.0, size.x * 0.7)
		_hp_bar(head + Vector2(-w * 0.5, -14), w, e.hp / e.max_hp, e.team)
	if is_cmd:
		var lvl: int = sim.level[e.team]
		for i in 3:
			draw_circle(head + Vector2(-12 + i * 12, -24), 4.0, C_GOLD if i < lvl else Color("#3A3F55"))


const CMD_UNIT_TILES := 1.0  # one Blender unit = this many tiles on screen


func _draw_cmd_sprite(unit: String, team: int, st: Dictionary, p: Vector2, col: Color) -> float:
	var cs: Dictionary = cmd_sprites[unit]
	var meta: Dictionary = cs.meta
	var a: Dictionary = meta.anims[st.name]
	var fi := int(st.t * a.fps)
	if a.loop:
		fi = fi % int(a.frames)
	else:
		fi = mini(fi, int(a.frames) - 1)
	var rf: Array = _dir_row(st.dir)
	var cell: float = meta.cell
	var sc: float = CMD_UNIT_TILES * tw / meta.px_per_unit
	var pivot := Vector2(meta.pivot[0], meta.pivot[1])
	var texr: Texture2D = cs.tex["%s_%d" % [st.name, team]]
	draw_set_transform(p + _shake_offset(), 0.0, Vector2(sc * (-1.0 if rf[1] else 1.0), sc))
	draw_texture_rect_region(texr, Rect2(-pivot, Vector2(cell, cell)), Rect2(fi * cell, rf[0] * cell, cell, cell), col)
	draw_set_transform(_shake_offset())
	return 2.35 * CMD_UNIT_TILES * tw


func _draw_corpses() -> void:
	for c in corpses:
		var fade := clampf((3.0 - c.t) / 0.8, 0.0, 1.0)
		var st := {"name": "death", "t": c.t, "dir": c.dir}
		_draw_cmd_sprite(c.unit, c.team, st, to_screen(c.pos), Color(1, 1, 1, fade))


func _shake_offset() -> Vector2:
	return _current_shake


var _current_shake := Vector2.ZERO


func _draw_tower(e) -> void:
	var p := to_screen(e.pos)
	var king: bool = e.kind == "king"
	var w := (3.2 if king else 2.3) * tw
	var h := (3.0 if king else 2.6) * th
	var team_col: Color = D.TEAM_COLORS[e.team]
	if not e.alive:
		# Rubble.
		for i in 6:
			var o := Vector2(((i * 37) % 7 - 3) * tw * 0.25, ((i * 53) % 5 - 2) * th * 0.2)
			_ellipse(p + o, tw * 0.4, th * 0.3, Color("#7B6A52"))
		return
	var col := Color.WHITE
	if flash.has(e.id):
		col = Color(1.6, 1.6, 1.6)
	if e.frozen > 0.0:
		col = Color(0.7, 0.9, 1.3)
	_ellipse(p + Vector2(0, h * 0.1), w * 0.62, th * 0.6, Color(0, 0, 0, 0.28))
	var body := Rect2(p.x - w * 0.5, p.y - h * 0.75, w, h * 0.85)
	draw_rect(body, Color("#9C8B70") * col)
	draw_rect(Rect2(body.position.x + w * 0.55, body.position.y, w * 0.45, body.size.y), Color("#8A7A60") * col)
	var top := Rect2(body.position.x - 4, body.position.y - h * 0.2, w + 8, h * 0.22)
	draw_rect(top, Color("#C9B89A") * col)
	for i in 4:
		var mx := top.position.x + (i * 2 + 0.5) * top.size.x / 8.0
		draw_rect(Rect2(mx, top.position.y - h * 0.12, top.size.x / 8.0, h * 0.13), Color("#C9B89A") * col)
		draw_rect(Rect2(mx, top.position.y - h * 0.12, top.size.x / 8.0, h * 0.13), C_INK, false, 2.0)
	draw_rect(body, C_INK, false, 3.0)
	draw_rect(top, C_INK, false, 3.0)
	# Door / crown emblem in team colour.
	if king:
		var cc := body.get_center() + Vector2(0, -h * 0.05)
		var crown := PackedVector2Array([cc + Vector2(-w * 0.28, h * 0.12), cc + Vector2(-w * 0.22, -h * 0.12),
			cc + Vector2(-w * 0.1, h * 0.02), cc + Vector2(0, -h * 0.18), cc + Vector2(w * 0.1, h * 0.02),
			cc + Vector2(w * 0.22, -h * 0.12), cc + Vector2(w * 0.28, h * 0.12)])
		draw_colored_polygon(crown, team_col)
		draw_polyline(crown + PackedVector2Array([crown[0]]), C_INK, 2.5)
		if not e.active:
			draw_string(font, Vector2(body.position.x, body.end.y - 6), "zz", HORIZONTAL_ALIGNMENT_CENTER, w, 16, Color(1, 1, 1, 0.6))
	else:
		var pole_top := Vector2(p.x, top.position.y - h * 0.55)
		draw_line(Vector2(p.x, top.position.y - h * 0.1), pole_top, C_INK, 3.0)
		var wave := sin(Time.get_ticks_msec() / 250.0 + e.id) * 3.0
		draw_colored_polygon(PackedVector2Array([pole_top, pole_top + Vector2(26, 6 + wave), pole_top + Vector2(0, 14)]), team_col)
		draw_rect(Rect2(p.x - w * 0.14, body.end.y - h * 0.32, w * 0.28, h * 0.32), Color("#5C4A32"))
	_hp_bar(Vector2(p.x - w * 0.5, body.end.y + 6), w, e.hp / e.max_hp, e.team)


func _draw_cart(e) -> void:
	if not e.alive:
		return
	var p := to_screen(e.pos)
	var r := Rect2(p.x - 28, p.y - 30, 56, 30)
	draw_rect(r, Color("#8B5E3C"))
	draw_rect(Rect2(r.position.x + 4, r.position.y - 10, 48, 12), C_GOLD)
	draw_rect(r, C_INK, false, 3.0)
	draw_circle(p + Vector2(-16, 2), 8.0, Color("#3E2A1C"))
	draw_circle(p + Vector2(16, 2), 8.0, Color("#3E2A1C"))
	_hp_bar(p + Vector2(-30, -52), 60, e.hp / e.max_hp, -1)


func _hp_bar(at: Vector2, w: float, frac: float, team: int) -> void:
	var col: Color = D.TEAM_COLORS[team] if team >= 0 else C_GOLD
	draw_rect(Rect2(at, Vector2(w, 8)), Color("#1A1420"))
	draw_rect(Rect2(at + Vector2(1, 1), Vector2((w - 2) * clampf(frac, 0.0, 1.0), 6)), col)


func _draw_effects() -> void:
	for e in effects:
		var k: float = e.t / e.dur
		var p := to_screen(e.pos)
		match e.kind:
			"blast":
				var r: float = e.radius * (0.4 + 0.6 * k)
				_ellipse(p, r * tw, r * th, Color(e.color, 0.45 * (1.0 - k)))
				_ellipse_outline(p, r * tw, r * th, Color(e.color, 1.0 - k), 4.0)
			"ring":
				var r2: float = e.radius * (0.3 + 0.7 * k)
				_ellipse_outline(p, r2 * tw, r2 * th, Color(e.color, 1.0 - k), 4.0)
			"puff":
				for i in 6:
					var ang := i * TAU / 6.0
					var o := Vector2(cos(ang), sin(ang) * 0.6) * 26.0 * k
					draw_circle(p + o + Vector2(0, -12), 8.0 * (1.0 - k) + 2.0, Color(e.color.lightened(0.4), 1.0 - k))
			"volley":
				var x0: float = (e.pos.x - 3.0) * tw
				draw_rect(Rect2(x0, arena_y, 6.0 * tw, D.ARENA_H * th), Color(e.color, 0.18 * (1.0 - k)))
				for i in 14:
					var ax := x0 + fmod(i * 37.0, 6.0 * tw)
					var ay := arena_y + fmod(i * 131.0 + k * 900.0, D.ARENA_H * th)
					draw_line(Vector2(ax, ay), Vector2(ax, ay + 22), C_INK, 3.0)
	for f in floaters:
		var k2: float = f.t / f.dur
		var p2 := to_screen(f.pos) + Vector2(0, -40 - 50 * k2)
		_text_outline(f.text, p2, f.size, Color(f.color, 1.0 - k2 * k2), HORIZONTAL_ALIGNMENT_CENTER)


func _draw_top() -> void:
	draw_rect(Rect2(0, 0, vs.x, TOP_H), C_NIGHT)
	draw_rect(Rect2(0, TOP_H - 3, vs.x, 3), C_GOLD)
	draw_string(font, Vector2(14, 48), "< Menu", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color("#BDB5A4"))
	_crowns(Vector2(150, 40), sim.crowns[1], 1)
	draw_string(font, Vector2(150, 70), enemy_name, HORIZONTAL_ALIGNMENT_LEFT, 200, 18, Color("#FFB3B3"))
	var tl := sim.time_left()
	var ts := "%d:%02d" % [int(tl) / 60, int(tl) % 60]
	_text_outline(ts, Vector2(vs.x * 0.5, 52), 40, Color("#FF8080") if sim.overtime else C_GOLD_LIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	_crowns(Vector2(vs.x - 150, 40), sim.crowns[0], 0)
	draw_string(font, Vector2(vs.x - 200, 70), "You", HORIZONTAL_ALIGNMENT_RIGHT, 190, 18, Color("#B3CCFF"))
	# Omen pill.
	if sim.omen_state > 0:
		var txt: String = D.OMENS[sim.omen].name
		if sim.omen_state == 1:
			txt = "Omen coming: " + txt
		elif sim.omen == "blood_moon" and sim.tick >= sim.blood_until:
			txt = ""
		elif sim.omen == "gold_rush" and sim.omen_state == 2 and not sim.ents.any(func(x): return x.kind == "cart"):
			txt = ""
		if txt != "":
			var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 36
			var r := Rect2(vs.x * 0.5 - w * 0.5, TOP_H + 8, w, 32)
			draw_rect(r, Color("#5A1020"))
			draw_rect(r, Color("#E5484D"), false, 2.0)
			draw_string(font, r.position + Vector2(0, 23), txt, HORIZONTAL_ALIGNMENT_CENTER, w, 18, Color("#FFD9D9"))


func _crowns(c: Vector2, n: int, team: int) -> void:
	for i in 3:
		var p := c + Vector2((i - 1) * 30, 0)
		var col: Color = D.TEAM_COLORS[team] if i < n else Color("#3A3F55")
		var poly := PackedVector2Array([p + Vector2(-12, 8), p + Vector2(-12, -6), p + Vector2(-6, 2), p + Vector2(0, -10),
			p + Vector2(6, 2), p + Vector2(12, -6), p + Vector2(12, 8)])
		draw_colored_polygon(poly, col)
		draw_polyline(poly + PackedVector2Array([poly[0]]), C_INK, 2.0)


func _draw_hud() -> void:
	var r := Rect2(0, hud_y, vs.x, vs.y - hud_y)
	draw_rect(r, Color("#141B33"))
	draw_rect(Rect2(0, hud_y, vs.x, 3), C_GOLD)
	# Valor bar.
	var v: float = sim.valor[0]
	var bar := Rect2(60, hud_y + 16, vs.x - 200, 26)
	draw_rect(bar, Color("#2A1A44"))
	draw_rect(Rect2(bar.position + Vector2(2, 2), Vector2((bar.size.x - 4) * v / D.MAX_VALOR, bar.size.y - 4)), C_VALOR)
	for i in range(1, 10):
		var x := bar.position.x + bar.size.x * i / 10.0
		draw_line(Vector2(x, bar.position.y), Vector2(x, bar.end.y), Color("#1A1420", 0.6), 2.0)
	draw_rect(bar, Color("#4C1D95"), false, 2.0)
	_text_outline(str(int(v)), Vector2(32, hud_y + 40), 30, Color("#E3C2FF"), HORIZONTAL_ALIGNMENT_CENTER)
	if sim.hill_owner == 0:
		draw_string(font, Vector2(bar.end.x + 8, hud_y + 36), "HILL +%d%%" % int((1.0 if sim.rally_horn else D.HILL_BONUS) * 100), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color("#9FB4E6"))
	# Cards.
	for slot in 4:
		_draw_card(slot, _slot_rect(slot), sim.card_in_slot(0, slot))
	# Bonus / next.
	var bonus: String = sim.bonus_card[0]
	if bonus != "":
		_draw_card(4, _slot_rect(4), bonus)
		draw_string(font, _slot_rect(4).position + Vector2(0, -6), "BONUS", HORIZONTAL_ALIGNMENT_CENTER, 88, 15, C_GOLD)
	elif not sim.capture[0].is_empty():
		var rr := _slot_rect(4)
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 90.0)
		draw_rect(rr, Color(C_GOLD, 0.25 + 0.3 * pulse))
		draw_rect(rr, C_GOLD, false, 3.0)
		draw_string(font, rr.position + Vector2(0, 54), "CLAIM", HORIZONTAL_ALIGNMENT_CENTER, rr.size.x, 20, C_GOLD_LIGHT)
		draw_string(font, rr.position + Vector2(0, 78), D.CARDS[sim.capture[0].card].name, HORIZONTAL_ALIGNMENT_CENTER, rr.size.x, 13, Color.WHITE)
	elif not sim.queue[0].is_empty():
		var nr := Rect2(18, hud_y + 92, 72, 90)
		draw_string(font, nr.position + Vector2(0, -8), "NEXT", HORIZONTAL_ALIGNMENT_CENTER, nr.size.x, 15, Color("#BDB5A4"))
		var t: Texture2D = tex["card_" + sim.queue[0][0]]
		draw_texture_rect(t, Rect2(nr.position, Vector2(nr.size.x, nr.size.x * 0.85)), false, Color(1, 1, 1, 0.7))
		draw_rect(Rect2(nr.position, Vector2(nr.size.x, nr.size.x * 0.85)), Color("#9AA4B5"), false, 2.0)
	_draw_commander_button()
	if not sim.perk_offer[0].is_empty():
		_draw_perks()


func _draw_card(slot: int, r: Rect2, card: String) -> void:
	if card == "":
		return
	var c: Dictionary = D.CARDS[card]
	var playable: bool = sim.valor[0] >= c.cost and (c.type != "banner" or sim.hill_owner == 0)
	var lift := -14.0 if slot == selected_slot else 0.0
	var rr := Rect2(r.position + Vector2(0, lift), r.size)
	draw_rect(rr, Color("#1B2446"))
	var art := Rect2(rr.position + Vector2(4, 4), Vector2(rr.size.x - 8, (rr.size.x - 8) * 0.85))
	draw_texture_rect(tex["card_" + card], art, false, Color.WHITE if playable else Color(0.45, 0.45, 0.5))
	var border: Color = D.RARITY_COLORS[c.rarity]
	draw_rect(rr, border, false, 5.0 if slot != selected_slot else 7.0)
	if slot == selected_slot:
		draw_rect(rr.grow(4), Color.WHITE, false, 2.0)
	var name_y := art.end.y + 24
	if rr.size.y > 140:
		draw_string(font, Vector2(rr.position.x, name_y), c.name, HORIZONTAL_ALIGNMENT_CENTER, rr.size.x, 17, C_GOLD_LIGHT if playable else Color("#8A8FA3"))
		if c.type == "banner":
			draw_string(font, Vector2(rr.position.x, name_y + 20), "Hold the Hill" if sim.hill_owner != 0 else "READY", HORIZONTAL_ALIGNMENT_CENTER, rr.size.x, 13, C_GOLD)
	# Cost gem.
	var gem := rr.position + Vector2(18, 18)
	draw_circle(gem, 16.0, C_VALOR)
	draw_arc(gem, 16.0, 0, TAU, 20, Color("#4C1D95"), 3.0)
	_text_outline(str(c.cost), gem + Vector2(0, 8), 22, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	# Valor fill-up hint.
	if not playable and sim.valor[0] < c.cost:
		var frac: float = sim.valor[0] / c.cost
		draw_rect(Rect2(rr.position.x + 4, rr.end.y - 8, (rr.size.x - 8) * frac, 4), C_VALOR)


func _draw_commander_button() -> void:
	var c := _ult_center()
	var key: String = sim.commander_key[0]
	var ready := sim.ult_ready(0)
	var frac := clampf(sim.ult_charge[0] / sim.ult_need(0), 0.0, 1.0)
	draw_circle(c, 46.0, Color("#22305E"))
	var t: Texture2D = tex["cmd_%s_0" % key]
	draw_texture_rect(t, Rect2(c - Vector2(36, 50), Vector2(72, 92)), false, Color.WHITE if sim.commander(0) != null else Color(0.4, 0.4, 0.45))
	draw_arc(c, 46.0, -PI / 2, -PI / 2 + TAU * frac, 48, C_GOLD if ready else Color("#8A7440"), 6.0)
	if ready:
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 120.0)
		draw_arc(c, 52.0 + pulse * 4.0, 0, TAU, 48, Color(C_GOLD, 0.6), 3.0)
		_text_outline("ULT!", c + Vector2(0, 66), 18, C_GOLD_LIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	elif sim.commander(0) == null:
		var left := maxf(0.0, (sim.respawn_at[0] - sim.tick) * D.DT)
		_text_outline("%ds" % ceili(left), c + Vector2(0, 8), 26, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	# Level pips and XP.
	var lvl: int = sim.level[0]
	for i in 3:
		draw_circle(c + Vector2(-16 + i * 16, 86), 5.0, C_GOLD if i < lvl else Color("#3A3F55"))
	if lvl < 3:
		var need: float = D.LEVEL_XP[lvl]
		var prev: float = D.LEVEL_XP[lvl - 1]
		var xf := clampf((sim.xp[0] - prev) / (need - prev), 0.0, 1.0)
		draw_rect(Rect2(c.x - 40, c.y + 98, 80, 6), Color("#3A3F55"))
		draw_rect(Rect2(c.x - 40, c.y + 98, 80 * xf, 6), C_GOLD)


func _draw_perks() -> void:
	var offer: Array = sim.perk_offer[0]
	var left := maxf(0.0, (sim.perk_deadline[0] - sim.tick) * D.DT)
	var head := Rect2(10, hud_y - 186, vs.x - 20, 30)
	draw_string(font, head.position + Vector2(0, 22), "LEVEL %d: PICK A PERK  (%ds)" % [sim.level[0], ceili(left)], HORIZONTAL_ALIGNMENT_CENTER, head.size.x, 20, C_GOLD_LIGHT)
	for i in offer.size():
		var r := _perk_rect(i)
		var p: Dictionary = D.PERKS[offer[i]]
		draw_rect(r, Color("#1B2446", 0.95))
		draw_rect(r, C_GOLD, false, 3.0)
		draw_string(font, r.position + Vector2(8, 32), p.name, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 16, 19, C_GOLD_LIGHT)
		_wrap(p.desc, Vector2(r.position.x + 10, r.position.y + 62), r.size.x - 20, 15, Color("#D6CFC0"))


func _wrap(text: String, at: Vector2, width: float, size: int, col: Color) -> void:
	var words := text.split(" ")
	var line := ""
	var y := at.y
	for w in words:
		var test := w if line == "" else line + " " + w
		if font.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width and line != "":
			draw_string(font, Vector2(at.x, y), line, HORIZONTAL_ALIGNMENT_CENTER, width, size, col)
			y += size + 5
			line = w
		else:
			line = test
	if line != "":
		draw_string(font, Vector2(at.x, y), line, HORIZONTAL_ALIGNMENT_CENTER, width, size, col)


func _draw_banner() -> void:
	if banner_time <= 0.0 and started:
		return
	var text := banner_text
	var sub := banner_sub
	if not started:
		text = "%d" % ceili(countdown) if countdown > 0.4 else "FIGHT!"
		sub = "Drag cards onto your half. Tap the field to move your Commander."
	var y := arena_y + D.ARENA_H * th * 0.42
	var a := clampf(banner_time * 3.0, 0.0, 1.0) if started else 1.0
	draw_rect(Rect2(0, y - 54, vs.x, 96 if sub != "" else 70), Color(0.06, 0.08, 0.16, 0.72 * a))
	_text_outline(text, Vector2(vs.x * 0.5, y), 52, Color(banner_color, a) if started else C_GOLD_LIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	if sub != "":
		draw_string(font, Vector2(0, y + 32), sub, HORIZONTAL_ALIGNMENT_CENTER, vs.x, 19, Color(1, 1, 1, a))


func _draw_result() -> void:
	var a := clampf(result_time * 2.0, 0.0, 1.0)
	draw_rect(Rect2(Vector2.ZERO, vs), Color(0.04, 0.05, 0.1, 0.72 * a))
	var w: int = sim.result
	var title := "VICTORY" if w == 0 else ("DEFEAT" if w == 1 else "DRAW")
	var crest: Texture2D = tex["crest"]
	draw_texture_rect(crest, Rect2(vs.x * 0.5 - 84, vs.y * 0.5 - 380, 168, 190), false, Color(1, 1, 1, a))
	_text_outline(title, Vector2(vs.x * 0.5, vs.y * 0.5 - 120), 72, Color(C_GOLD_LIGHT if w == 0 else Color("#FF9A9A"), a), HORIZONTAL_ALIGNMENT_CENTER)
	_crowns(Vector2(vs.x * 0.5 - 90, vs.y * 0.5 - 40), sim.crowns[0], 0)
	draw_string(font, Vector2(vs.x * 0.5 - 140, vs.y * 0.5 - 4), "You", HORIZONTAL_ALIGNMENT_CENTER, 100, 18, Color(1, 1, 1, a))
	_crowns(Vector2(vs.x * 0.5 + 90, vs.y * 0.5 - 40), sim.crowns[1], 1)
	draw_string(font, Vector2(vs.x * 0.5 + 40, vs.y * 0.5 - 4), enemy_name, HORIZONTAL_ALIGNMENT_CENTER, 100, 18, Color(1, 1, 1, a))
	var line := "Win streak: %d   Record: %d-%d" % [AppState.streak, AppState.wins, AppState.losses]
	draw_string(font, Vector2(0, vs.y * 0.5 + 60), line, HORIZONTAL_ALIGNMENT_CENTER, vs.x, 20, Color(1, 1, 1, a))
	var labels := ["Play again", "Menu"]
	for i in 2:
		var r := _button_rect(i)
		draw_rect(r, Color(C_GOLD if i == 0 else C_NIGHT, a))
		draw_rect(r, Color(C_INK if i == 0 else C_GOLD, a), false, 3.0)
		draw_string(font, r.position + Vector2(0, 52), labels[i], HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 26, Color(C_INK if i == 0 else C_GOLD_LIGHT, a))


# ---------------------------------------------------------------- helpers

func _ellipse(c: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 28:
		var ang := i * TAU / 28.0
		pts.append(c + Vector2(cos(ang) * rx, sin(ang) * ry))
	draw_colored_polygon(pts, col)


func _ellipse_outline(c: Vector2, rx: float, ry: float, col: Color, width: float) -> void:
	var pts := PackedVector2Array()
	for i in 29:
		var ang := i * TAU / 28.0
		pts.append(c + Vector2(cos(ang) * rx, sin(ang) * ry))
	draw_polyline(pts, col, width)


func _text_outline(text: String, pos: Vector2, size: int, col: Color, align: HorizontalAlignment) -> void:
	var w := 600.0
	var origin := pos - Vector2(w * 0.5, 0) if align == HORIZONTAL_ALIGNMENT_CENTER else pos
	draw_string_outline(font, origin, text, align, w, size, 6, Color(C_INK, col.a))
	draw_string(font, origin, text, align, w, size, col)

class_name BattleSim
extends RefCounted
## Deterministic WARCROWN battle simulation. No nodes, no rendering: the view, the bot and the
## tests all drive it through apply() and step(). Team 0 defends the bottom half, team 1 the top.

const D := preload("res://scripts/data/game_data.gd")


class Ent:
	var id := 0
	var team := 0  # 0 bottom, 1 top, -1 neutral
	var kind := ""  # troop | building | tower | king | commander | cart
	var unit := ""
	var card := ""
	var pos := Vector2.ZERO
	var hp := 0.0
	var max_hp := 0.0
	var radius := 0.5
	var speed := 0.0
	var dmg := 0.0
	var hit := 1.0
	var attack_range := 1.0
	var sight := 5.5
	var targets := "ground"
	var air := false
	var splash := 0.0
	var projectile := ""
	var cooldown := 0.0
	var target_id := -1
	var alive := true
	var deploy := 0.0
	var frozen := 0.0
	var lifetime := -1.0
	var active := true
	var retarget := 0.0
	var last_hit_team := -1
	var last_hit_id := -1
	var has_move := false
	var move_target := Vector2.ZERO
	var anchor := Vector2.ZERO
	var attack_anim := 0.0
	var facing := 1.0
	var moving := false


var rng: SimRng
var tick := 0
var ents: Array = []
var by_id := {}
var next_id := 1
var valor := [5.0, 5.0]
var decks := [[], []]
var hand := [[], []]
var queue := [[], []]
var bonus_card := ["", ""]
var commander_key := ["vael", "vael"]
var commander_id := [-1, -1]
var respawn_at := [-1, -1]
var xp := [0.0, 0.0]
var level := [1, 1]
var perks := [[], []]
var perk_offer := [[], []]
var perk_deadline := [0, 0]
var ult_charge := [0.0, 0.0]
var shield_until := [0, 0]
var drums_until := [0, 0]
var hill_owner := -1
var hill_capturer := -1
var hill_timer := 0.0
var crowns := [0, 0]
var tower_ids := [[], []]
var omen := ""
var omen_state := 0  # 0 hidden, 1 warned, 2 active
var blood_until := 0
var rally_horn := false
var projectiles: Array = []
var pending_spells: Array = []
var capture := [{}, {}]
var capture_cooldown_until := [0, 0]  # Broken Banners stay rare: one drop per 45 s.
var events: Array = []
var result := -2  # -2 running, -1 draw, 0/1 winner
var overtime := false
var stats := {"cards": [{}, {}], "captures": [0, 0], "ults": [0, 0], "hill_caps": [0, 0]}


func setup(seed_value: int, deck0: Array, deck1: Array, cmd0: String, cmd1: String) -> void:
	rng = SimRng.new(seed_value)
	decks = [deck0.duplicate(), deck1.duplicate()]
	commander_key = [cmd0, cmd1]
	for t in 2:
		var order: Array = decks[t].duplicate()
		# Deterministic shuffle.
		for i in range(order.size() - 1, 0, -1):
			var j := rng.randi_n(i + 1)
			var tmp = order[i]
			order[i] = order[j]
			order[j] = tmp
		hand[t] = order.slice(0, D.HAND_SIZE)
		queue[t] = order.slice(D.HAND_SIZE)
		var left := _spawn_static(t, "tower", Vector2(3.5, 26.0), D.TOWER)
		var right := _spawn_static(t, "tower", Vector2(14.5, 26.0), D.TOWER)
		var king := _spawn_static(t, "king", Vector2(9.0, 29.0), D.KING)
		king.active = false
		tower_ids[t] = [left.id, right.id, king.id]
		_spawn_commander(t)
	omen = rng.pick(D.OMENS.keys())


# ---------------------------------------------------------------- coordinates

static func to_world(team: int, local: Vector2) -> Vector2:
	return local if team == 0 else Vector2(local.x, D.ARENA_H - local.y)


static func side_of(y: float) -> int:
	if y >= D.RIVER_BOTTOM:
		return 0
	if y <= D.RIVER_TOP:
		return 1
	return 2


static func nearest_crossing(x: float) -> int:
	var best := 0
	for i in D.CROSSINGS.size():
		if absf(D.CROSSINGS[i].x - x) < absf(D.CROSSINGS[best].x - x):
			best = i
	return best


func get_ent(id: int) -> Ent:
	return by_id.get(id, null)


func commander(team: int) -> Ent:
	var e: Ent = by_id.get(commander_id[team], null)
	return e if e != null and e.alive else null


func time_left() -> float:
	var end := D.MATCH_SECONDS + (D.OVERTIME_SECONDS if overtime else 0)
	return maxf(0.0, end - tick * D.DT)


func ult_need(team: int) -> float:
	return D.ULT_COST * (0.7 if perks[team].has("swift_ult") else 1.0)


func ult_ready(team: int) -> bool:
	return ult_charge[team] >= ult_need(team) and commander(team) != null


# ---------------------------------------------------------------- spawning

func _new_ent(team: int, kind: String, world_pos: Vector2) -> Ent:
	var e := Ent.new()
	e.id = next_id
	next_id += 1
	e.team = team
	e.kind = kind
	e.pos = world_pos
	ents.append(e)
	by_id[e.id] = e
	return e


func _spawn_static(team: int, kind: String, local: Vector2, s: Dictionary) -> Ent:
	var e := _new_ent(team, kind, to_world(team, local))
	e.hp = s.hp
	e.max_hp = s.hp
	e.dmg = s.dmg
	e.hit = s.hit
	e.attack_range = s.range
	e.sight = s.range
	e.radius = s.radius
	e.targets = "all"
	e.projectile = "bolt"
	return e


func _spawn_unit(team: int, unit_key: String, card_id: String, world_pos: Vector2) -> Ent:
	var s: Dictionary = D.UNITS[unit_key]
	var kind := "building" if s.speed == 0.0 else "troop"
	var e := _new_ent(team, kind, world_pos)
	e.unit = unit_key
	e.card = card_id
	e.hp = s.hp
	e.max_hp = s.hp
	e.dmg = s.dmg
	e.hit = s.hit
	e.attack_range = s.range
	e.sight = s.sight
	e.speed = s.speed
	e.radius = s.radius
	e.targets = s.targets
	e.air = s.air
	e.splash = s.get("splash", 0.0)
	e.projectile = s.get("projectile", "")
	e.lifetime = s.get("lifetime", -1.0)
	e.deploy = 1.0
	e.cooldown = e.hit * 0.3
	return e


func commander_stats(team: int) -> Dictionary:
	var s: Dictionary = D.COMMANDERS[commander_key[team]].duplicate()
	var lvl_mult: float = 1.0 + 0.1 * (level[team] - 1)
	s.hp = s.hp * lvl_mult * (1.3 if perks[team].has("hardened") else 1.0)
	s.dmg = s.dmg * lvl_mult * (1.25 if perks[team].has("fury") else 1.0)
	return s


func _spawn_commander(team: int) -> void:
	var s := commander_stats(team)
	var e := _new_ent(team, "commander", to_world(team, Vector2(9.0, 26.5)))
	e.unit = commander_key[team]
	e.hp = s.hp
	e.max_hp = s.hp
	e.dmg = s.dmg
	e.hit = s.hit
	e.attack_range = s.range
	e.sight = s.sight
	e.speed = s.speed
	e.radius = s.radius
	e.targets = s.targets
	e.projectile = s.get("projectile", "")
	e.anchor = e.pos
	e.deploy = 0.5
	commander_id[team] = e.id
	respawn_at[team] = -1
	events.append({"t": "commander_spawn", "team": team, "id": e.id})


# ---------------------------------------------------------------- actions

func placement_ok(team: int, card_id: String, world_pos: Vector2) -> bool:
	if world_pos.x < 0.5 or world_pos.x > D.ARENA_W - 0.5 or world_pos.y < 0.5 or world_pos.y > D.ARENA_H - 0.5:
		return false
	var c: Dictionary = D.CARDS[card_id]
	if c.type == "spell" or c.type == "banner":
		return true
	var lp := to_world(team, world_pos)  # mirror is its own inverse
	if lp.y >= D.RIVER_BOTTOM + 0.5:
		return true
	if lp.y < 11.5 or side_of(lp.y) == 2:
		return false
	var lane := 0 if lp.x < 9.0 else 1
	var enemy_tower: Ent = by_id[tower_ids[1 - team][lane]]
	return not enemy_tower.alive


func can_play(team: int, slot: int, world_pos: Vector2) -> bool:
	if result != -2:
		return false
	var card_id := card_in_slot(team, slot)
	if card_id == "":
		return false
	var c: Dictionary = D.CARDS[card_id]
	if valor[team] < c.cost:
		return false
	if c.type == "banner" and hill_owner != team:
		return false
	return placement_ok(team, card_id, world_pos)


func card_in_slot(team: int, slot: int) -> String:
	if slot == 4:
		return bonus_card[team]
	if slot < 0 or slot >= hand[team].size():
		return ""
	return hand[team][slot]


## Validates and applies a player action. Returns true when it took effect.
func apply(a: Dictionary) -> bool:
	var team: int = a.team
	match a.type:
		"card":
			return _play_card(team, a.slot, a.pos)
		"move":
			var c := commander(team)
			if c == null:
				return false
			c.anchor = clamp_commander_target(team, a.pos)
			c.move_target = c.anchor
			c.has_move = true
			c.target_id = -1
			return true
		"ult":
			return _use_ult(team)
		"perk":
			if perk_offer[team].is_empty():
				return false
			_take_perk(team, perk_offer[team][clampi(a.index, 0, perk_offer[team].size() - 1)])
			return true
		"capture":
			if capture[team].is_empty() or bonus_card[team] != "":
				return false
			bonus_card[team] = capture[team].card
			capture[team] = {}
			stats.captures[team] += 1
			events.append({"t": "captured", "team": team, "card": bonus_card[team]})
			return true
	return false


func clamp_commander_target(team: int, world_pos: Vector2) -> Vector2:
	var p := Vector2(clampf(world_pos.x, 0.6, D.ARENA_W - 0.6), clampf(world_pos.y, 0.6, D.ARENA_H - 0.6))
	if hill_owner == team:
		return p
	var lp := to_world(team, p)
	if lp.y >= D.RIVER_BOTTOM + 0.2:
		return p
	if lp.distance_to(D.HILL_POS) <= D.HILL_RADIUS + 1.5:
		return to_world(team, D.HILL_POS + (lp - D.HILL_POS).limit_length(D.HILL_RADIUS * 0.6))
	return to_world(team, Vector2(lp.x, D.RIVER_BOTTOM + 0.4))


func _play_card(team: int, slot: int, world_pos: Vector2) -> bool:
	if not can_play(team, slot, world_pos):
		return false
	var card_id := card_in_slot(team, slot)
	var c: Dictionary = D.CARDS[card_id]
	valor[team] -= c.cost
	ult_charge[team] = minf(ult_charge[team] + c.cost, 99.0)
	xp[team] += c.cost * 6.0
	stats.cards[team][card_id] = stats.cards[team].get(card_id, 0) + 1
	if slot == 4:
		bonus_card[team] = ""
	else:
		hand[team][slot] = queue[team].pop_front()
		queue[team].push_back(card_id)
	match c.type:
		"troop", "building":
			var offsets := _formation(c.count)
			for o in offsets:
				var p: Vector2 = world_pos + o
				p.x = clampf(p.x, 0.5, D.ARENA_W - 0.5)
				_spawn_unit(team, c.unit, card_id, p)
		"spell":
			pending_spells.append({"team": team, "card": card_id, "pos": world_pos,
				"at": tick + int(round(c.delay * D.TICK_RATE))})
		"banner":
			drums_until[team] = tick + int(c.duration * D.TICK_RATE)
	events.append({"t": "play", "team": team, "card": card_id, "pos": world_pos})
	return true


func _formation(count: int) -> Array:
	match count:
		2:
			return [Vector2(-0.55, 0.0), Vector2(0.55, 0.0)]
		3:
			return [Vector2(0.0, -0.5), Vector2(-0.6, 0.4), Vector2(0.6, 0.4)]
		4:
			return [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(-0.5, 0.5), Vector2(0.5, 0.5)]
	return [Vector2.ZERO]


func _use_ult(team: int) -> bool:
	if not ult_ready(team):
		return false
	var c := commander(team)
	ult_charge[team] = 0.0
	stats.ults[team] += 1
	match D.COMMANDERS[commander_key[team]].ult:
		"shield_wall":
			shield_until[team] = tick + 5 * D.TICK_RATE
		"volley":
			for e in ents:
				if e.alive and e.team != team and absf(e.pos.x - c.pos.x) <= 3.0:
					var amount := 300.0
					if e.kind == "tower" or e.kind == "king":
						amount = 100.0
					_deal(team, c.id, e, amount)
	events.append({"t": "ult", "team": team, "kind": D.COMMANDERS[commander_key[team]].ult, "pos": c.pos})
	return true


func _take_perk(team: int, perk: String) -> void:
	perks[team].append(perk)
	perk_offer[team] = []
	var c := commander(team)
	var s := commander_stats(team)
	if c != null:
		var ratio := c.hp / c.max_hp
		c.max_hp = s.hp
		c.hp = s.hp if perk == "hardened" else s.hp * ratio
		c.dmg = s.dmg
	events.append({"t": "perk", "team": team, "perk": perk})


# ---------------------------------------------------------------- simulation step

func step() -> void:
	if result != -2:
		return
	events.clear()
	tick += 1
	_update_valor()
	_update_spells()
	_update_commanders()
	_update_omen()
	for e in ents:
		if e.alive:
			_update_ent(e)
	_update_projectiles()
	_separate()
	_update_hill()
	_cleanup()
	_check_end()


func _update_valor() -> void:
	for t in 2:
		var rate: float = D.VALOR_PER_SECOND * (2.0 if overtime else 1.0)
		if hill_owner == t:
			rate *= 1.0 + (1.0 if rally_horn else D.HILL_BONUS)
		valor[t] = minf(D.MAX_VALOR, valor[t] + rate * D.DT)


func _update_spells() -> void:
	var keep: Array = []
	for s in pending_spells:
		if s.at > tick:
			keep.append(s)
			continue
		var c: Dictionary = D.CARDS[s.card]
		var team: int = s.team
		for e in ents:
			if not e.alive or e.pos.distance_to(s.pos) > c.radius + e.radius:
				continue
			var is_tower: bool = e.kind == "tower" or e.kind == "king"
			if s.card == "healing_banner":
				if e.team == team and not is_tower:
					e.hp = minf(e.max_hp, e.hp + c.heal)
				continue
			if e.team == team:
				continue
			var amount: float = c.damage * (c.tower_pct if is_tower else 1.0)
			_deal(team, -1, e, amount)
			if c.has("freeze"):
				e.frozen = maxf(e.frozen, c.freeze * (0.5 if is_tower else 1.0))
		events.append({"t": "spell", "team": team, "card": s.card, "pos": s.pos, "radius": c.radius})
	pending_spells = keep


func _update_commanders() -> void:
	for t in 2:
		if respawn_at[t] >= 0 and tick >= respawn_at[t]:
			_spawn_commander(t)
		if not perk_offer[t].is_empty() and tick >= perk_deadline[t]:
			_take_perk(t, perk_offer[t][0])
		if perk_offer[t].is_empty() and level[t] < 3 and xp[t] >= D.LEVEL_XP[level[t]]:
			level[t] += 1
			var c := commander(t)
			if c != null:
				var s := commander_stats(t)
				var gain: float = s.hp - c.max_hp
				c.max_hp = s.hp
				c.hp += gain
				c.dmg = s.dmg
			var pool: Array = []
			for p in D.PERKS.keys():
				if not perks[t].has(p):
					pool.append(p)
			var offer: Array = []
			while offer.size() < 3 and not pool.is_empty():
				offer.append(pool.pop_at(rng.randi_n(pool.size())))
			perk_offer[t] = offer
			perk_deadline[t] = tick + 8 * D.TICK_RATE
			events.append({"t": "level_up", "team": t, "level": level[t]})
		if not capture[t].is_empty() and tick > capture[t].until:
			capture[t] = {}


func _update_omen() -> void:
	var reveal := int(D.OMEN_REVEAL * D.TICK_RATE)
	var start := reveal + int(D.OMEN_WARNING * D.TICK_RATE)
	if tick == reveal:
		omen_state = 1
		events.append({"t": "omen_warn", "omen": omen})
	elif tick == start:
		omen_state = 2
		events.append({"t": "omen_start", "omen": omen})
		match omen:
			"blood_moon":
				blood_until = tick + 30 * D.TICK_RATE
			"gold_rush":
				var cart := _new_ent(-1, "cart", D.HILL_POS)
				cart.hp = 700.0
				cart.max_hp = 700.0
				cart.radius = 0.7
			"rally_horn":
				rally_horn = true


func _can_target(e: Ent, o: Ent) -> bool:
	if not o.alive or o.team == e.team or o.deploy > 0.6:
		return false
	if e.targets == "buildings":
		return o.kind == "tower" or o.kind == "king" or o.kind == "building"
	if o.air and e.targets == "ground":
		return false
	return true


func _find_target(e: Ent) -> Ent:
	var best: Ent = null
	var best_d := INF
	var look := e.sight if e.speed > 0.0 else e.attack_range
	for o in ents:
		if not _can_target(e, o):
			continue
		var d: float = e.pos.distance_to(o.pos) - o.radius
		if d <= look and d < best_d:
			best = o
			best_d = d
	if best != null or e.speed == 0.0:
		return best
	if e.kind == "commander":
		return null
	# Default: march on the nearest enemy building, preferring this lane.
	for o in ents:
		if not o.alive or o.team == e.team or o.team < 0:
			continue
		if not (o.kind == "tower" or o.kind == "king" or o.kind == "building"):
			continue
		var d: float = e.pos.distance_to(o.pos)
		if o.kind == "king":
			d += 4.0
		if (o.pos.x < 9.0) != (e.pos.x < 9.0) and o.kind == "tower":
			d += 6.0
		if d < best_d:
			best = o
			best_d = d
	return best


func _update_ent(e: Ent) -> void:
	e.attack_anim = maxf(0.0, e.attack_anim - D.DT)
	e.moving = false
	if e.deploy > 0.0:
		e.deploy -= D.DT
		return
	if e.lifetime > 0.0:
		e.lifetime -= D.DT
		e.hp -= e.max_hp / D.UNITS[e.unit].lifetime * D.DT
		if e.hp <= 0.0:
			_kill(e)
			return
	if e.frozen > 0.0:
		e.frozen -= D.DT
		return
	if e.kind == "cart":
		return
	if e.kind == "king" and not e.active:
		return
	var haste := 1.0 + (D.CARDS.war_drums.haste if tick < drums_until[e.team] else 0.0)
	e.cooldown -= D.DT * haste
	if e.kind == "commander":
		_update_commander_ai(e)
		return
	var t: Ent = by_id.get(e.target_id, null)
	if t != null and not _can_target(e, t):
		t = null
	e.retarget -= D.DT
	if t == null or (e.retarget <= 0.0 and not _in_range(e, t)):
		var nt := _find_target(e)
		if nt != t:
			t = nt
			e.cooldown = maxf(e.cooldown, e.hit * 0.35)
		e.retarget = 0.5
	e.target_id = t.id if t != null else -1
	if t == null:
		return
	if _in_range(e, t):
		_try_attack(e, t)
	elif e.speed > 0.0:
		_move_toward(e, t.pos)


func _update_commander_ai(e: Ent) -> void:
	if e.has_move:
		var d: float = e.pos.distance_to(e.move_target)
		if d <= 0.15:
			e.has_move = false
		else:
			_move_toward(e, e.move_target)
			# Fire while walking when something is already in range.
			var near := _find_target(e)
			if near != null and _in_range(e, near):
				_try_attack(e, near)
			return
	var t: Ent = by_id.get(e.target_id, null)
	if t == null or not _can_target(e, t) or t.pos.distance_to(e.anchor) > 4.5:
		t = null
		var cand := _find_target(e)
		if cand != null and cand.pos.distance_to(e.anchor) <= 4.5:
			t = cand
	e.target_id = t.id if t != null else -1
	if t != null:
		if _in_range(e, t):
			_try_attack(e, t)
		else:
			_move_toward(e, t.pos)
	elif e.pos.distance_to(e.anchor) > 0.3:
		_move_toward(e, e.anchor)


func _in_range(e: Ent, t: Ent) -> bool:
	return e.pos.distance_to(t.pos) <= e.attack_range + e.radius + t.radius


func _try_attack(e: Ent, t: Ent) -> void:
	if t.pos.x != e.pos.x:
		e.facing = signf(t.pos.x - e.pos.x)
	if e.cooldown > 0.0:
		return
	var haste := 1.0 + (D.CARDS.war_drums.haste if tick < drums_until[e.team] else 0.0)
	e.cooldown = e.hit
	e.attack_anim = minf(0.3, e.hit * 0.5 / haste)
	var amount := e.dmg * _damage_mult(e)
	if e.projectile != "":
		projectiles.append({"team": e.team, "src": e.id, "tgt": t.id, "pos": e.pos, "to": t.pos,
			"dmg": amount, "splash": e.splash, "kind": e.projectile, "air_ok": e.targets != "ground"})
		events.append({"t": "shoot", "id": e.id, "kind": e.projectile})
	else:
		_deal(e.team, e.id, t, amount)
		events.append({"t": "swing", "id": e.id})


func _damage_mult(e: Ent) -> float:
	var m := 1.0
	if tick < blood_until:
		m *= 1.3
	if e.kind != "commander" and e.team >= 0 and perks[e.team].has("warhorn"):
		var c := commander(e.team)
		if c != null and c.pos.distance_to(e.pos) <= 3.0:
			m *= 1.15
	return m


func _move_toward(e: Ent, dest: Vector2) -> void:
	var wp := _waypoint(e, dest)
	var delta := wp - e.pos
	var step_len := e.speed * D.DT
	var dir := delta.normalized() if delta.length() > 0.001 else Vector2.ZERO
	var steered := false
	if not e.air and dir != Vector2.ZERO:
		# Walk around towers and buildings that stand in the way (unless they are the target).
		for s in ents:
			if not s.alive or s == e or s.id == e.target_id:
				continue
			if not (s.kind == "tower" or s.kind == "king" or s.kind == "building"):
				continue
			var to_s: Vector2 = s.pos - e.pos
			var along := dir.dot(to_s)
			var clear: float = s.radius + e.radius + 0.25
			if along <= 0.0 or along > clear + 1.5 or along > delta.length() + clear:
				continue
			var lateral: Vector2 = to_s - dir * along
			if lateral.length() >= clear:
				continue
			var away: Vector2
			if lateral.length() > 0.05:
				away = -lateral.normalized()
			else:
				away = Vector2(-dir.y, dir.x) * (1.0 if e.pos.x < 9.0 else -1.0)
			dir = (dir + away * 1.3).normalized()
			steered = true
	if delta.length() <= step_len and not steered:
		e.pos = wp
	else:
		e.pos += dir * step_len
	if absf(delta.x) > 0.05:
		e.facing = signf(delta.x)
	e.moving = true


func _waypoint(e: Ent, dest: Vector2) -> Vector2:
	if e.air:
		return dest
	var my_side := side_of(e.pos.y)
	var dest_side := side_of(dest.y)
	if my_side == 2:
		if dest_side == 2:
			return dest
		var c: Vector2 = D.CROSSINGS[nearest_crossing(e.pos.x)]
		var exit_y := D.RIVER_BOTTOM + 0.3 if dest.y > 16.0 else D.RIVER_TOP - 0.3
		if absf(e.pos.y - exit_y) > 0.3:
			return Vector2(c.x, exit_y)
		return dest
	if dest_side == my_side:
		return dest
	var best := 0
	var best_cost := INF
	for i in D.CROSSINGS.size():
		var cx: float = D.CROSSINGS[i].x
		var cost := absf(e.pos.x - cx) + absf(cx - dest.x)
		if cost < best_cost:
			best_cost = cost
			best = i
	var cxb: float = D.CROSSINGS[best].x
	var entry_y := D.RIVER_BOTTOM + 0.3 if my_side == 0 else D.RIVER_TOP - 0.3
	var entry := Vector2(cxb, entry_y)
	if e.pos.distance_to(entry) > 0.35:
		return entry
	if dest_side == 2:
		return dest
	return Vector2(cxb, D.RIVER_TOP - 0.3 if my_side == 0 else D.RIVER_BOTTOM + 0.3)


func _deal(team: int, src_id: int, t: Ent, amount: float) -> void:
	if not t.alive:
		return
	if t.team >= 0 and tick < shield_until[t.team]:
		var c := commander(t.team)
		if c != null and c.pos.distance_to(t.pos) <= 3.5:
			amount *= 0.3
	t.hp -= amount
	t.last_hit_team = team
	t.last_hit_id = src_id
	if team >= 0 and src_id == commander_id[team]:
		xp[team] += amount / 8.0
	if t.kind == "king" and not t.active:
		t.active = true
	events.append({"t": "hit", "id": t.id, "amount": amount, "pos": t.pos, "big": amount >= 300.0})
	if t.hp <= 0.0:
		_kill(t)


func _kill(e: Ent) -> void:
	if not e.alive:
		return
	e.alive = false
	e.hp = 0.0
	events.append({"t": "death", "id": e.id, "kind": e.kind, "team": e.team, "pos": e.pos, "unit": e.unit})
	var other := 1 - e.team
	match e.kind:
		"tower":
			crowns[other] += 1
			var king: Ent = by_id[tower_ids[e.team][2]]
			king.active = true
			events.append({"t": "crown", "team": other, "crowns": crowns[other]})
		"king":
			crowns[other] = 3
			events.append({"t": "crown", "team": other, "crowns": 3})
			_finish(other)
		"cart":
			if e.last_hit_team >= 0:
				valor[e.last_hit_team] = minf(D.MAX_VALOR, valor[e.last_hit_team] + 3.0)
				events.append({"t": "gold", "team": e.last_hit_team, "pos": e.pos})
		"commander":
			var delay := 8.0 if perks[e.team].has("rally") else D.COMMANDER_RESPAWN
			respawn_at[e.team] = tick + int(delay * D.TICK_RATE)
			if perks[e.team].has("wolf_bond"):
				_spawn_unit(e.team, "wolf", "wolf_pack", e.pos + Vector2(-0.5, 0))
				_spawn_unit(e.team, "wolf", "wolf_pack", e.pos + Vector2(0.5, 0))
		"troop":
			var ht := e.last_hit_team
			if ht >= 0 and e.last_hit_id == commander_id[ht] and e.card != "" and tick >= capture_cooldown_until[ht] and capture[ht].is_empty():
				capture_cooldown_until[ht] = tick + 45 * D.TICK_RATE
				capture[e.last_hit_team] = {"card": e.card, "until": tick + int(D.CAPTURE_WINDOW * D.TICK_RATE),
					"pos": e.pos}
				events.append({"t": "capture_drop", "team": e.last_hit_team, "card": e.card, "pos": e.pos})


func _update_projectiles() -> void:
	var keep: Array = []
	for p in projectiles:
		var t: Ent = by_id.get(p.tgt, null)
		if t != null and t.alive:
			p.to = t.pos
		var speed := 11.0 if p.kind != "orb" else 8.0
		var delta: Vector2 = p.to - p.pos
		if delta.length() > speed * D.DT:
			p.pos += delta.normalized() * speed * D.DT
			keep.append(p)
			continue
		if t != null and t.alive:
			_deal(p.team, p.src, t, p.dmg)
		if p.splash > 0.0:
			for o in ents:
				if o.alive and o != t and o.team != p.team and o.pos.distance_to(p.to) <= p.splash + o.radius:
					if o.air and not p.air_ok:
						continue
					_deal(p.team, p.src, o, p.dmg)
			events.append({"t": "splash", "pos": p.to, "radius": p.splash})
	projectiles = keep


func _separate() -> void:
	var movers: Array = []
	var statics: Array = []
	for e in ents:
		if not e.alive or e.air:
			continue
		if e.kind == "troop" or e.kind == "commander":
			movers.append(e)
		else:
			statics.append(e)
	for i in movers.size():
		var a: Ent = movers[i]
		for j in range(i + 1, movers.size()):
			var b: Ent = movers[j]
			var d: Vector2 = a.pos - b.pos
			var min_d := (a.radius + b.radius) * 0.9
			var dist := d.length()
			if dist < min_d:
				var n := d / dist if dist > 0.001 else Vector2(1.0 if a.id < b.id else -1.0, 0.0)
				var push := (min_d - dist)
				var wa := b.max_hp / (a.max_hp + b.max_hp)
				a.pos += n * push * wa
				b.pos -= n * push * (1.0 - wa)
		for s in statics:
			var d2: Vector2 = a.pos - s.pos
			var min_d2: float = a.radius + s.radius * 0.8
			if d2.length() < min_d2:
				a.pos = s.pos + (d2.normalized() if d2.length() > 0.001 else Vector2(0, 1)) * min_d2
	for a in movers:
		a.pos.x = clampf(a.pos.x, 0.3, D.ARENA_W - 0.3)
		a.pos.y = clampf(a.pos.y, 0.3, D.ARENA_H - 0.3)
		if side_of(a.pos.y) == 2:
			var ci := nearest_crossing(a.pos.x)
			var cx: float = D.CROSSINGS[ci].x
			var hw: float = D.CROSSING_HALF_WIDTH[ci]
			a.pos.x = clampf(a.pos.x, cx - hw, cx + hw)


func _update_hill() -> void:
	var present := [false, false]
	for e in ents:
		if e.alive and not e.air and e.deploy <= 0.0 and (e.kind == "troop" or e.kind == "commander"):
			if e.pos.distance_to(D.HILL_POS) <= D.HILL_RADIUS:
				present[e.team] = true
	var only := -1
	if present[0] and not present[1]:
		only = 0
	elif present[1] and not present[0]:
		only = 1
	if only == -1:
		if not present[0] and not present[1]:
			hill_timer = maxf(0.0, hill_timer - D.DT)
		return
	if only == hill_owner:
		hill_timer = 0.0
		return
	if hill_capturer != only:
		hill_capturer = only
		hill_timer = 0.0
	hill_timer += D.DT
	if hill_timer >= D.HILL_CAPTURE_SECONDS:
		hill_owner = only
		hill_timer = 0.0
		stats.hill_caps[only] += 1
		events.append({"t": "hill", "team": only})
		# A commander across the river must head home when the hill is lost.
		var loser := 1 - only
		var c := commander(loser)
		if c != null:
			c.anchor = clamp_commander_target(loser, c.anchor)
			if c.has_move:
				c.move_target = clamp_commander_target(loser, c.move_target)


func _cleanup() -> void:
	var keep: Array = []
	for e in ents:
		if e.alive or e.kind == "tower" or e.kind == "king":
			keep.append(e)
		else:
			by_id.erase(e.id)
	ents = keep


func _check_end() -> void:
	if result != -2:
		return
	var regulation := D.MATCH_SECONDS * D.TICK_RATE
	if tick < regulation:
		return
	if crowns[0] != crowns[1]:
		_finish(0 if crowns[0] > crowns[1] else 1)
		return
	if tick == regulation and not overtime:
		overtime = true
		events.append({"t": "overtime"})
		return
	if tick >= regulation + D.OVERTIME_SECONDS * D.TICK_RATE:
		var hp := [0.0, 0.0]
		for t in 2:
			for id in tower_ids[t]:
				var tw: Ent = by_id[id]
				hp[t] += tw.hp / tw.max_hp
		if absf(hp[0] - hp[1]) < 0.001:
			_finish(-1)
		else:
			_finish(0 if hp[0] > hp[1] else 1)


func _finish(winner: int) -> void:
	if result != -2:
		return
	result = winner
	events.append({"t": "end", "winner": winner})


## Compact fingerprint of the state, used by the determinism test.
func state_hash() -> int:
	var h: int = tick * 31 + crowns[0] * 7 + crowns[1] * 13
	for e in ents:
		h = (h * 131 + int(e.pos.x * 1000.0) * 7 + int(e.pos.y * 1000.0) * 3 + int(e.hp * 10.0)) & 0x7FFFFFFF
	h = (h + int(valor[0] * 1000.0) * 17 + int(valor[1] * 1000.0) * 19) & 0x7FFFFFFF
	return h

class_name BotAI
extends RefCounted
## Rule-based opponent. Works for either team: everything is reasoned in the team's own
## "local" frame (its half at the bottom) and mirrored with BattleSim.to_world.

const D := preload("res://scripts/data/game_data.gd")

var team := 1
var difficulty := 1  # 0 easy, 1 normal, 2 hard
var rng: SimRng
var next_think := 0
var last_cmd_move := -999

const REACT := [18, 10, 6]
const PUSH_VALOR := [9.6, 8.6, 7.6]
const AIM_ERROR := [1.4, 0.7, 0.25]
const DEFEND_CHANCE := [0.7, 0.92, 1.0]
const CAPTURE_CHANCE := [0.45, 0.8, 0.97]


func _init(p_team: int, p_difficulty: int, seed_value: int) -> void:
	team = p_team
	difficulty = clampi(p_difficulty, 0, 2)
	rng = SimRng.new(seed_value)


func _w(local: Vector2) -> Vector2:
	return BattleSim.to_world(team, local)


func _l(world: Vector2) -> Vector2:
	return BattleSim.to_world(team, world)


func think(sim: BattleSim) -> Array:
	var out: Array = []
	if sim.result != -2 or sim.tick < next_think:
		return out
	next_think = sim.tick + REACT[difficulty] + rng.randi_n(5)
	if not sim.perk_offer[team].is_empty():
		out.append({"type": "perk", "team": team, "index": _pick_perk(sim)})
	if not sim.capture[team].is_empty() and sim.bonus_card[team] == "" and rng.randf() < CAPTURE_CHANCE[difficulty]:
		out.append({"type": "capture", "team": team})
	var threat := _threat(sim)
	var ult := _ult(sim)
	if not ult.is_empty():
		out.append(ult)
	var mv := _commander_move(sim, threat)
	if not mv.is_empty():
		out.append(mv)
	var play := _choose_play(sim, threat)
	if not play.is_empty():
		out.append(play)
	return out


func _pick_perk(sim: BattleSim) -> int:
	var offer: Array = sim.perk_offer[team]
	var prefs := ["fury", "hardened", "warhorn", "swift_ult", "rally", "wolf_bond"]
	if difficulty == 0:
		return rng.randi_n(offer.size())
	var best := 0
	for i in offer.size():
		if prefs.find(offer[i]) < prefs.find(offer[best]):
			best = i
	return best


func _threat(sim: BattleSim) -> Dictionary:
	var info := {"hp": 0.0, "count": 0, "air": false, "tank": false, "center": Vector2.ZERO, "spread": 0.0,
		"closest": 99.0}
	var pts: Array = []
	for e in sim.ents:
		if not e.alive or e.team != 1 - team or not (e.kind == "troop" or e.kind == "commander"):
			continue
		var lp := _l(e.pos)
		if lp.y < 15.5:
			continue
		pts.append(lp)
		info.hp += e.hp
		info.count += 1
		if e.air:
			info.air = true
		if e.max_hp >= 2000.0:
			info.tank = true
		info.closest = minf(info.closest, 31.0 - lp.y)
	if pts.is_empty():
		return info
	var c := Vector2.ZERO
	for p in pts:
		c += p
	c /= pts.size()
	var spread := 0.0
	for p in pts:
		spread = maxf(spread, p.distance_to(c))
	info.center = c
	info.spread = spread
	return info


func _ult(sim: BattleSim) -> Dictionary:
	if not sim.ult_ready(team):
		return {}
	var c := sim.commander(team)
	var allies := 0
	var foes := 0
	var lane_hp := 0.0
	var lane_n := 0
	for e in sim.ents:
		if not e.alive or e.kind == "tower" or e.kind == "king":
			continue
		var d: float = e.pos.distance_to(c.pos)
		if e.team == team and e != c and d <= 3.5:
			allies += 1
		elif e.team == 1 - team:
			if d <= 4.0:
				foes += 1
			if absf(e.pos.x - c.pos.x) <= 3.0:
				lane_hp += e.hp
				lane_n += 1
	if sim.commander_key[team] == "vael":
		if (allies >= 2 and foes >= 2) or (c.hp < c.max_hp * 0.4 and foes >= 1):
			return {"type": "ult", "team": team}
	elif lane_n >= 3 or lane_hp >= 1500.0:
		return {"type": "ult", "team": team}
	return {}


func _commander_move(sim: BattleSim, threat: Dictionary) -> Dictionary:
	var c := sim.commander(team)
	if c == null or sim.tick - last_cmd_move < 30:
		return {}
	var goal: Vector2
	if threat.count > 0 and threat.closest < 14.0:
		goal = threat.center + Vector2(0, 1.5)
	elif sim.hill_owner != team:
		goal = D.HILL_POS + Vector2(0, 0.6)
	else:
		goal = D.HILL_POS + Vector2(0, 0.3)
		# Holding the hill: join a push that is already across.
		var front := _front_ally(sim)
		if front.y < 13.0 and difficulty > 0:
			goal = front + Vector2(0, 1.5)
	var world_goal := _w(goal)
	if world_goal.distance_to(c.anchor) < 1.2:
		return {}
	last_cmd_move = sim.tick
	return {"type": "move", "team": team, "pos": world_goal}


func _front_ally(sim: BattleSim) -> Vector2:
	var best := Vector2(9, 40)
	for e in sim.ents:
		if e.alive and e.team == team and e.kind == "troop":
			var lp := _l(e.pos)
			if lp.y < best.y:
				best = lp
	return best


func _hand(sim: BattleSim) -> Array:
	var out: Array = []
	for slot in [0, 1, 2, 3, 4]:
		var cid := sim.card_in_slot(team, slot)
		if cid != "":
			out.append({"slot": slot, "card": cid, "def": D.CARDS[cid]})
	return out


func _choose_play(sim: BattleSim, threat: Dictionary) -> Dictionary:
	var hand := _hand(sim)
	var v: float = sim.valor[team]
	# 1) Defend.
	if threat.count > 0 and (threat.hp >= 300.0 or threat.closest < 9.0):
		if rng.randf() < DEFEND_CHANCE[difficulty]:
			var best := {}
			var best_score := 0.0
			for h in hand:
				if h.def.cost > v:
					continue
				var s := _defense_score(h.card, threat)
				if s > best_score:
					best_score = s
					best = h
			if not best.is_empty() and best_score >= 1.0:
				var pos := _defense_pos(best.card, threat)
				if sim.can_play(team, best.slot, pos):
					return {"type": "card", "team": team, "slot": best.slot, "pos": pos}
	# 2) Heal a hurt group.
	for h in hand:
		if h.card == "healing_banner" and h.def.cost <= v:
			var spot := _hurt_group(sim)
			if spot.x >= 0.0:
				return {"type": "card", "team": team, "slot": h.slot, "pos": spot}
	# 2b) Finish a weak tower with a spell.
	for h in hand:
		if h.card == "fireball" and h.def.cost <= v:
			for id in sim.tower_ids[1 - team]:
				var tw: BattleSim.Ent = sim.get_ent(id)
				if tw.alive and tw.hp <= D.CARDS.fireball.damage * D.CARDS.fireball.tower_pct:
					return {"type": "card", "team": team, "slot": h.slot, "pos": tw.pos}
	# 3) Banner card while a push is across.
	if sim.hill_owner == team:
		var across := 0
		for e in sim.ents:
			if e.alive and e.team == team and e.kind == "troop" and _l(e.pos).y < 15.0:
				across += 1
		if across >= 2:
			for h in hand:
				if h.card == "war_drums" and h.def.cost <= v:
					return {"type": "card", "team": team, "slot": h.slot, "pos": _w(Vector2(9, 24))}
	# 4) Support troops that are already pushing.
	var front := _front_ally(sim)
	if front.y < 20.0 and v >= 4.0:
		for h in hand:
			if h.def.cost <= v and (h.def.role == "ranged" or h.def.role == "splash"):
				var pos := _w(Vector2(clampf(front.x, 1.0, 17.0), 18.2))
				if sim.can_play(team, h.slot, pos):
					return {"type": "card", "team": team, "slot": h.slot, "pos": pos}
	# 5) Start a push when Valor is high.
	var push_at: float = PUSH_VALOR[difficulty] + rng.randf() * 0.6
	if v >= push_at:
		var lane_x := _weak_lane_x(sim)
		var order := ["tank", "melee", "air", "swarm", "splash", "ranged"]
		for role in order:
			for h in hand:
				if h.def.role != role or h.def.cost > v:
					continue
				var y := 30.0 if role == "tank" else 18.5
				var pos := _w(Vector2(lane_x, y))
				if sim.can_play(team, h.slot, pos):
					return {"type": "card", "team": team, "slot": h.slot, "pos": pos}
	return {}


func _hurt_group(sim: BattleSim) -> Vector2:
	for e in sim.ents:
		if not e.alive or e.team != team or not (e.kind == "troop" or e.kind == "commander"):
			continue
		var missing := 0.0
		var n := 0
		for o in sim.ents:
			if o.alive and o.team == team and (o.kind == "troop" or o.kind == "commander") and o.pos.distance_to(e.pos) <= 2.5:
				missing += o.max_hp - o.hp
				n += 1
		if n >= 2 and missing >= 700.0:
			return e.pos
	return Vector2(-1, -1)


func _defense_score(card: String, threat: Dictionary) -> float:
	var s := 0.0
	match card:
		"knights":
			s = 2.0 + (1.0 if threat.tank else 0.0)
		"spearmen":
			s = 1.6 + (1.2 if threat.tank else 0.0)
		"wolf_pack":
			s = 1.5 + (1.4 if threat.tank else 0.0) - (0.8 if threat.count >= 3 else 0.0)
		"archers":
			s = 1.5 + (2.0 if threat.air else 0.0)
		"war_mage":
			s = 1.6 + (1.5 if threat.count >= 3 else 0.0) + (1.0 if threat.air else 0.0)
		"watch_tower":
			s = 1.2 + (1.5 if threat.tank else 0.0) + (1.0 if threat.air else 0.0)
		"griffin_rider":
			s = 1.0 + (1.0 if not threat.air else -1.0)
		"shield_giant":
			s = 0.3
		"fireball":
			s = (2.6 if threat.count >= 3 and threat.spread <= 2.5 else 0.4) + (0.6 if threat.hp >= 1200.0 else 0.0)
		"frost_burst":
			s = 1.0 if threat.count >= 3 and threat.closest < 8.0 else 0.2
		"healing_banner":
			s = 0.2
		"war_drums":
			s = 0.0
	return s


func _defense_pos(card: String, threat: Dictionary) -> Vector2:
	var err: float = AIM_ERROR[difficulty]
	var jitter := Vector2(rng.randf() * 2.0 - 1.0, rng.randf() * 2.0 - 1.0) * err
	var c: Vector2 = threat.center
	if D.CARDS[card].type == "spell":
		return _w(c + Vector2(0, 0.8) + jitter)
	var y := clampf(c.y + 2.5, 18.0, 27.5)
	var x := clampf(c.x, 1.0, 17.0)
	if card == "watch_tower":
		y = clampf(c.y + 4.0, 20.0, 24.0)
		x = clampf(lerpf(c.x, 9.0, 0.5), 4.0, 14.0)
	return _w(Vector2(x, y) + jitter * 0.5)


func _weak_lane_x(sim: BattleSim) -> float:
	var left: BattleSim.Ent = sim.get_ent(sim.tower_ids[1 - team][0])
	var right: BattleSim.Ent = sim.get_ent(sim.tower_ids[1 - team][1])
	var lhp := left.hp if left.alive else 99999.0
	var rhp := right.hp if right.alive else 99999.0
	if not left.alive:
		return 3.5
	if not right.alive:
		return 14.5
	if absf(lhp - rhp) < 200.0:
		return 3.5 if rng.randf() < 0.5 else 14.5
	return 3.5 if lhp < rhp else 14.5

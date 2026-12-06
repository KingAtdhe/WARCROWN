extends SceneTree
## Headless test runner: godot --headless --path . --script res://tests/run_tests.gd
## Runs the determinism check and a bot-vs-bot tournament used for balance.

const D := preload("res://scripts/data/game_data.gd")

var failures := 0


func _init() -> void:
	var t0 := Time.get_ticks_msec()
	_test_placement()
	_test_determinism()
	_test_tournament(int(OS.get_environment("WC_MATCHES")) if OS.get_environment("WC_MATCHES") != "" else 24)
	print("[tests] done in %d ms, failures=%d" % [Time.get_ticks_msec() - t0, failures])
	quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		print("[FAIL] ", msg)


func run_match(seed_value: int, deck0: Array, deck1: Array, cmd0: String, cmd1: String, diff0: int, diff1: int) -> Dictionary:
	var sim := BattleSim.new()
	sim.setup(seed_value, deck0, deck1, cmd0, cmd1)
	var bots := [BotAI.new(0, diff0, seed_value * 7 + 1), BotAI.new(1, diff1, seed_value * 13 + 5)]
	var log: Array = []
	var guard := 0
	while sim.result == -2 and guard < 6000:
		for b in bots:
			for a in b.think(sim):
				if sim.apply(a):
					var rec: Dictionary = a.duplicate()
					rec.tick = sim.tick
					log.append(rec)
		sim.step()
		guard += 1
	return {"sim": sim, "log": log}


func _test_placement() -> void:
	var sim := BattleSim.new()
	sim.setup(1, D.DEFAULT_DECK, D.DEFAULT_DECK, "vael", "kaela")
	sim.valor = [10.0, 10.0]
	var slot := -1
	for i in 4:
		if D.CARDS[sim.hand[0][i]].type == "troop":
			slot = i
	check(slot >= 0, "a troop in the opening hand")
	check(sim.can_play(0, slot, Vector2(5, 24)), "troop on own half allowed")
	check(not sim.can_play(0, slot, Vector2(5, 10)), "troop on enemy half refused")
	check(not sim.can_play(0, slot, Vector2(5, 16)), "troop in the river refused")
	check(sim.clamp_commander_target(0, Vector2(9, 5)).y >= 15.0, "commander kept home without the hill")
	sim.hill_owner = 0
	check(sim.clamp_commander_target(0, Vector2(9, 5)).y < 6.0, "commander may cross with the hill")


func _test_determinism() -> void:
	var a := run_match(42, D.AI_DECKS[0], D.AI_DECKS[1], "vael", "kaela", 2, 1)
	var sim_a: BattleSim = a.sim
	var replay := BattleSim.new()
	replay.setup(42, D.AI_DECKS[0], D.AI_DECKS[1], "vael", "kaela")
	var log: Array = a.log
	var i := 0
	var guard := 0
	while replay.result == -2 and guard < 6000:
		while i < log.size() and log[i].tick == replay.tick:
			replay.apply(log[i])
			i += 1
		replay.step()
		guard += 1
	check(replay.state_hash() == sim_a.state_hash(), "replay reproduces the match (%d vs %d)" % [replay.state_hash(), sim_a.state_hash()])
	check(sim_a.result != -2, "match finished")
	print("[determinism] result=%d crowns=%s ticks=%d actions=%d" % [sim_a.result, str(sim_a.crowns), sim_a.tick, log.size()])


func _test_tournament(n: int) -> void:
	var wins := [0, 0, 0]
	var cmd_wins := {"vael": 0, "kaela": 0}
	var cmd_games := {"vael": 0, "kaela": 0}
	var card_plays := {}
	var card_wins := {}
	var total_ticks := 0
	var captures := 0
	var ults := 0
	var hill_caps := 0
	var three_crowns := 0
	var omen_counts := {}
	var lengths: Array = []
	for m in n:
		var d0: Array = D.AI_DECKS[m % 3]
		var d1: Array = D.AI_DECKS[(m + 1) % 3]
		var c0 := "vael" if m % 2 == 0 else "kaela"
		var c1 := "kaela" if m % 4 < 2 else "vael"
		var r := run_match(1000 + m, d0, d1, c0, c1, 1, 1)
		var sim: BattleSim = r.sim
		check(sim.result != -2, "match %d finished" % m)
		wins[sim.result if sim.result >= 0 else 2] += 1
		cmd_games[c0] += 1
		cmd_games[c1] += 1
		if sim.result == 0:
			cmd_wins[c0] += 1
		elif sim.result == 1:
			cmd_wins[c1] += 1
		if sim.result >= 0 and sim.crowns[sim.result] == 3:
			three_crowns += 1
		total_ticks += sim.tick
		lengths.append(sim.tick / 20)
		captures += sim.stats.captures[0] + sim.stats.captures[1]
		ults += sim.stats.ults[0] + sim.stats.ults[1]
		hill_caps += sim.stats.hill_caps[0] + sim.stats.hill_caps[1]
		omen_counts[sim.omen] = omen_counts.get(sim.omen, 0) + 1
		for t in 2:
			for card in sim.stats.cards[t]:
				card_plays[card] = card_plays.get(card, 0) + sim.stats.cards[t][card]
				if sim.result == t:
					card_wins[card] = card_wins.get(card, 0) + 1
	print("[tournament] matches=%d bottom=%d top=%d draws=%d three-crown=%d" % [n, wins[0], wins[1], wins[2], three_crowns])
	print("[tournament] avg length %.0f s, lengths=%s" % [total_ticks / 20.0 / n, str(lengths)])
	print("[tournament] per match: ults %.1f, captures %.1f, hill captures %.1f" % [ults / float(n), captures / float(n), hill_caps / float(n)])
	print("[tournament] commander wins: vael %d/%d, kaela %d/%d" % [cmd_wins.vael, cmd_games.vael, cmd_wins.kaela, cmd_games.kaela])
	print("[tournament] omens: ", omen_counts)
	print("[tournament] card plays: ", card_plays)
	for card in D.CARDS.keys():
		check(card_plays.get(card, 0) > 0, "card %s gets played" % card)
	check(hill_caps > 0, "Banner Hill changes hands")
	check(ults > 0, "ultimates get used")

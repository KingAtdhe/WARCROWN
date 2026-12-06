extends Node
## Player choices and progress, saved to user://warcrown.cfg.

const D := preload("res://scripts/data/game_data.gd")
const SAVE_PATH := "user://warcrown.cfg"

var commander := "vael"
var deck: Array = D.DEFAULT_DECK.duplicate()
var difficulty := 1
var wins := 0
var losses := 0
var streak := 0
var last_result := -2


func _ready() -> void:
	load_state()


func load_state() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	commander = cfg.get_value("player", "commander", commander)
	var saved: Array = cfg.get_value("player", "deck", deck)
	if saved.size() == D.DECK_SIZE and saved.all(func(c): return D.CARDS.has(c)):
		deck = saved
	difficulty = cfg.get_value("player", "difficulty", difficulty)
	wins = cfg.get_value("stats", "wins", 0)
	losses = cfg.get_value("stats", "losses", 0)
	streak = cfg.get_value("stats", "streak", 0)


func save_state() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("player", "commander", commander)
	cfg.set_value("player", "deck", deck)
	cfg.set_value("player", "difficulty", difficulty)
	cfg.set_value("stats", "wins", wins)
	cfg.set_value("stats", "losses", losses)
	cfg.set_value("stats", "streak", streak)
	cfg.save(SAVE_PATH)


func record_result(winner: int) -> void:
	last_result = winner
	if winner == 0:
		wins += 1
		streak += 1
	elif winner == 1:
		losses += 1
		streak = 0
	save_state()

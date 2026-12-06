class_name SimRng
extends RefCounted
## Small deterministic xorshift32 generator so matches replay identically from a seed.

var state: int = 1


func _init(seed_value: int = 1) -> void:
	state = seed_value & 0xFFFFFFFF
	if state == 0:
		state = 0x9E3779B9


func next_u32() -> int:
	var x := state
	x ^= (x << 13) & 0xFFFFFFFF
	x ^= x >> 17
	x ^= (x << 5) & 0xFFFFFFFF
	state = x & 0xFFFFFFFF
	return state


## Float in [0, 1).
func randf() -> float:
	return float(next_u32()) / 4294967296.0


## Integer in [0, n).
func randi_n(n: int) -> int:
	return next_u32() % n


func pick(arr: Array):
	return arr[randi_n(arr.size())]

class_name GameData
## Static game data for the phase-1 battle: cards, Commanders, perks, Omens.
## Distances are in arena tiles (18 wide x 32 tall), times in seconds.

const TICK_RATE := 20
const DT := 1.0 / TICK_RATE
const ARENA_W := 18.0
const ARENA_H := 32.0
const RIVER_TOP := 15.0
const RIVER_BOTTOM := 17.0
const MATCH_SECONDS := 180
const OVERTIME_SECONDS := 60
const MAX_VALOR := 10.0
const VALOR_PER_SECOND := 1.0 / 2.8
const HILL_POS := Vector2(9.0, 16.0)
const HILL_RADIUS := 1.9
const HILL_CAPTURE_SECONDS := 5.0
const HILL_BONUS := 0.25
const CROSSINGS := [Vector2(3.5, 16.0), Vector2(9.0, 16.0), Vector2(14.5, 16.0)]
const CROSSING_HALF_WIDTH := [0.8, 1.3, 0.8]
const DECK_SIZE := 8
const HAND_SIZE := 4
const COMMANDER_RESPAWN := 15.0
const CAPTURE_WINDOW := 3.0
const OMEN_REVEAL := 90.0
const OMEN_WARNING := 5.0

## Card definitions. "units" lists what a troop card spawns.
const CARDS := {
	"knights": {"name": "Knights", "cost": 3, "type": "troop", "rarity": "common", "role": "melee",
		"count": 1, "unit": "knight"},
	"archers": {"name": "Archers", "cost": 3, "type": "troop", "rarity": "common", "role": "ranged",
		"count": 2, "unit": "archer"},
	"spearmen": {"name": "Spearmen", "cost": 2, "type": "troop", "rarity": "common", "role": "swarm",
		"count": 3, "unit": "spearman"},
	"shield_giant": {"name": "Shield Giant", "cost": 5, "type": "troop", "rarity": "rare", "role": "tank",
		"count": 1, "unit": "giant"},
	"wolf_pack": {"name": "Wolf Pack", "cost": 3, "type": "troop", "rarity": "common", "role": "swarm",
		"count": 4, "unit": "wolf"},
	"war_mage": {"name": "War Mage", "cost": 4, "type": "troop", "rarity": "rare", "role": "splash",
		"count": 1, "unit": "mage"},
	"griffin_rider": {"name": "Griffin Rider", "cost": 4, "type": "troop", "rarity": "epic", "role": "air",
		"count": 1, "unit": "griffin"},
	"fireball": {"name": "Fireball", "cost": 4, "type": "spell", "rarity": "rare", "role": "spell_dmg",
		"radius": 2.5, "damage": 520, "tower_pct": 0.3, "delay": 0.6},
	"frost_burst": {"name": "Frost Burst", "cost": 3, "type": "spell", "rarity": "epic", "role": "spell_ctrl",
		"radius": 3.0, "damage": 90, "tower_pct": 0.3, "freeze": 3.0, "delay": 0.2},
	"healing_banner": {"name": "Healing Banner", "cost": 3, "type": "spell", "rarity": "rare", "role": "heal",
		"radius": 3.0, "heal": 420, "delay": 0.1},
	"watch_tower": {"name": "Watch Tower", "cost": 4, "type": "building", "rarity": "common", "role": "building",
		"count": 1, "unit": "watchtower"},
	"war_drums": {"name": "War Drums", "cost": 2, "type": "banner", "rarity": "banner", "role": "banner",
		"duration": 6.0, "haste": 0.35},
}

## Unit stats. targets: ground | all | buildings. speed in tiles/s, hit in seconds.
const UNITS := {
	"knight": {"hp": 1450, "dmg": 165, "hit": 1.2, "range": 1.1, "sight": 5.5, "speed": 1.0,
		"radius": 0.55, "targets": "ground", "air": false, "art": "knights", "scale": 0.95},
	"archer": {"hp": 300, "dmg": 92, "hit": 1.0, "range": 5.0, "sight": 5.5, "speed": 1.2,
		"radius": 0.4, "targets": "all", "air": false, "art": "archers", "scale": 0.8, "projectile": "arrow"},
	"spearman": {"hp": 260, "dmg": 72, "hit": 1.0, "range": 1.2, "sight": 5.5, "speed": 1.4,
		"radius": 0.35, "targets": "ground", "air": false, "art": "spearmen", "scale": 0.7},
	"giant": {"hp": 3400, "dmg": 210, "hit": 1.5, "range": 1.2, "sight": 7.0, "speed": 0.75,
		"radius": 0.8, "targets": "buildings", "air": false, "art": "shield_giant", "scale": 1.3},
	"wolf": {"hp": 210, "dmg": 58, "hit": 0.8, "range": 0.8, "sight": 5.5, "speed": 2.0,
		"radius": 0.35, "targets": "ground", "air": false, "art": "wolf_pack", "scale": 0.65},
	"mage": {"hp": 620, "dmg": 150, "hit": 1.5, "range": 5.0, "sight": 5.5, "speed": 1.0,
		"radius": 0.5, "targets": "all", "air": false, "art": "war_mage", "scale": 0.95,
		"splash": 1.5, "projectile": "orb"},
	"griffin": {"hp": 820, "dmg": 140, "hit": 1.3, "range": 1.4, "sight": 5.5, "speed": 1.5,
		"radius": 0.6, "targets": "ground", "air": true, "art": "griffin_rider", "scale": 1.1},
	"watchtower": {"hp": 1250, "dmg": 105, "hit": 0.8, "range": 6.0, "sight": 6.0, "speed": 0.0,
		"radius": 0.9, "targets": "all", "air": false, "art": "watch_tower", "scale": 1.15,
		"lifetime": 30.0, "projectile": "arrow"},
}

const TOWER := {"hp": 2400, "dmg": 92, "hit": 0.8, "range": 7.5, "radius": 1.2}
const KING := {"hp": 4000, "dmg": 115, "hit": 1.0, "range": 7.0, "radius": 1.8}

const COMMANDERS := {
	"vael": {"name": "Ser Vael", "role": "Tank", "hp": 1800, "dmg": 120, "hit": 1.1, "range": 1.2,
		"sight": 4.0, "speed": 1.15, "radius": 0.65, "targets": "ground", "ult": "shield_wall",
		"ult_name": "Shield Wall", "ult_desc": "Allies near him take 70% less damage for 5 s.",
		"art": "vael"},
	"kaela": {"name": "Kaela Swiftbow", "role": "Ranged", "hp": 1000, "dmg": 112, "hit": 0.9, "range": 5.5,
		"sight": 6.0, "speed": 1.3, "radius": 0.5, "targets": "all", "ult": "volley",
		"ult_name": "Volley", "ult_desc": "Arrows rain on every enemy in her lane: 300 damage.",
		"art": "kaela", "projectile": "arrow"},
}
const ULT_COST := 12.0  # Valor spent to charge the ultimate.
const LEVEL_XP := [0, 100, 260]  # XP needed for level 1, 2, 3.

const PERKS := {
	"hardened": {"name": "Battle Hardened", "desc": "+30% max HP, fully healed"},
	"swift_ult": {"name": "Swift Ultimate", "desc": "Ultimate charges 30% faster"},
	"fury": {"name": "Fury", "desc": "+25% damage"},
	"warhorn": {"name": "Warhorn", "desc": "Nearby allies deal +15% damage"},
	"wolf_bond": {"name": "Wolf Bond", "desc": "Summons 2 wolves when he falls"},
	"rally": {"name": "Rally", "desc": "Returns after 8 s instead of 15 s"},
}

const OMENS := {
	"blood_moon": {"name": "Blood Moon", "desc": "All units deal +30% damage for 30 s"},
	"gold_rush": {"name": "Gold Rush", "desc": "Break the treasure cart on the Hill for +3 Valor"},
	"rally_horn": {"name": "Rally Horn", "desc": "Banner Hill now doubles Valor speed"},
}

const DEFAULT_DECK := ["knights", "archers", "spearmen", "shield_giant", "wolf_pack", "war_mage",
	"fireball", "war_drums"]
const AI_DECKS := [
	["knights", "archers", "spearmen", "shield_giant", "fireball", "frost_burst", "watch_tower", "war_drums"],
	["wolf_pack", "war_mage", "griffin_rider", "knights", "fireball", "healing_banner", "spearmen", "archers"],
	["shield_giant", "war_mage", "wolf_pack", "archers", "frost_burst", "watch_tower", "griffin_rider", "war_drums"],
]

const RARITY_COLORS := {"common": Color("#9AA4B5"), "rare": Color("#F2A33A"), "epic": Color("#B04DFF"),
	"banner": Color("#E8B547")}
const TEAM_COLORS := [Color("#3B82F6"), Color("#E5484D")]


static func card_ids() -> Array:
	return CARDS.keys()

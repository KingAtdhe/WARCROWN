# WARCROWN

Portrait card battler for Android (Godot 4.7, GDScript). Lead your Commander in person, win Banner Hill, break the enemy castle.

Design doc: https://claude.ai/artifact/A4HT89n5XnabEneaPnJhPc · Art canvas: https://claude.ai/artifact/71zg7dJXjHm9uSmXUMS6F9

## Phase 1: playable battle vs AI

- 3-minute 1v1 on a two-lane arena with a river, two bridges and Banner Hill (+25% Valor while held)
- 12 cards (troops, spells, a building, the War Drums banner card), 8-card deck builder
- 2 Commanders you steer by tapping the field: Ser Vael (Shield Wall) and Kaela Swiftbow (Volley)
- In-match level-ups 1→3 with a perk pick each time; Broken Banner unit capture
- War Omens at 1:30: Blood Moon, Gold Rush, Rally Horn; overtime with double Valor
- Bot opponent (Easy / Normal / Hard)

## Art pipeline (3D → sprites)

Commanders are modelled, rigged and animated in Blender from scratch, then rendered from the fixed game camera (45°) into sprite atlases: 5 facings (mirrored for the other 3) × idle/walk/attack/ult/death, blue and red teams.

```
python -m venv bvenv && bvenv/bin/pip install bpy==5.3.0 pillow
bvenv/bin/python tools/blender/inspect_model.py out/inspect      # turnaround check
bvenv/bin/python tools/blender/pose_check.py out/poses           # contact sheet per animation
bvenv/bin/python tools/blender/render_sprites.py .               # assets/art/sprites/vael/*
bvenv/bin/python tools/blender/render_preview.py out/vael.mp4    # real-speed preview
```

## Layout

- `scripts/sim/battle_sim.gd`: deterministic battle simulation (20 ticks/s), no nodes
- `scripts/ai/bot_ai.gd`: rule-based opponent, works for either side
- `scripts/view/battle_view.gd`: rendering, touch input, game feel
- `scripts/ui/menu.gd`: Commander, deck and difficulty
- `scripts/data/game_data.gd`: all numbers
- `assets/art/`: SVG sprites extracted from the art canvas with `tools/extract_art.py`
- `tests/run_tests.gd`: placement rules, replay determinism and a bot-vs-bot tournament

## Run tests

```
godot --headless --path . --import
WC_MATCHES=30 godot --headless --path . --script res://tests/run_tests.gd
```

Every push to `main` builds a debug APK and attaches it to a GitHub Release (`apk-<version>`).

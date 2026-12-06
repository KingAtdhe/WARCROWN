"""Render Ser Vael's sprite atlases for the game.

Output (per team): assets/art/sprites/vael/<anim>_<team>.png, rows = 5 facings
(0 toward camera, 45, 90 = facing screen right, 135, 180 = away), columns = frames.
meta.json holds frame counts, fps, cell size and the ground pivot.
Usage: python render_sprites.py GAME_REPO_DIR [cell]"""
import json, math, os, sys
sys.path.insert(0, os.path.dirname(__file__))
import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector
from PIL import Image
import vael_model, vael_anims, render_common

repo = sys.argv[1]
cell = int(sys.argv[2]) if len(sys.argv) > 2 else 256
out = os.path.join(repo, "assets", "art", "sprites", "vael")
os.makedirs(out, exist_ok=True)
DIRS = [0, 45, 90, 135, 180]
ORTHO = 3.5
TARGET_Z = 1.0

arm, parts = vael_model.build()
acts = vael_anims.build_actions(arm)
s = render_common.setup_scene(res=cell, samples=12)
cam = render_common.make_camera(pitch_deg=render_common.GAME_PITCH, yaw_deg=0, target=(0, 0, TARGET_Z), ortho=ORTHO)
bpy.context.view_layer.update()
uv = world_to_camera_view(s, cam, Vector((0, 0, 0)))
pivot = [round(uv.x * cell, 2), round((1 - uv.y) * cell, 2)]
tmp = os.path.join(out, "_frame.png")
meta = {"cell": cell, "dirs": DIRS, "pivot": pivot, "px_per_unit": cell / ORTHO, "anims": {}}
for team in (0, 1):
    vael_model.set_team(team)
    for name, (n, every, loop, fps) in vael_anims.ANIMS.items():
        vael_anims.use_action(arm, acts[name])
        frames = list(range(1, n + 1, every))
        if loop and frames[-1] == n + 1 - every and (n % every == 0):
            pass
        sheet = Image.new("RGBA", (cell * len(frames), cell * len(DIRS)), (0, 0, 0, 0))
        for r, yaw in enumerate(DIRS):
            arm.rotation_euler = (0, 0, math.radians(yaw))
            for c, f in enumerate(frames):
                s.frame_set(f)
                s.render.filepath = tmp
                bpy.ops.render.render(write_still=True)
                sheet.alpha_composite(Image.open(tmp), (c * cell, r * cell))
        sheet.save(os.path.join(out, "%s_%d.png" % (name, team)), optimize=True)
        meta["anims"][name] = {"frames": len(frames), "fps": fps, "loop": loop}
        print("atlas", name, team, len(frames), flush=True)
arm.rotation_euler = (0, 0, 0)
os.remove(tmp)
json.dump(meta, open(os.path.join(out, "meta.json"), "w"), indent=1)
print("pivot", pivot)

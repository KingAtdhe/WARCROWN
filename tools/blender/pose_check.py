"""Contact sheets of every animation from the game camera and from the side.
Usage: python pose_check.py OUTDIR [anim ...]"""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
import bpy
from PIL import Image
import vael_model, vael_anims, render_common

out = sys.argv[1]
only = sys.argv[2:]
os.makedirs(out, exist_ok=True)
arm, parts = vael_model.build()
acts = vael_anims.build_actions(arm)
s = render_common.setup_scene(res=256, samples=8)
for name, (n, every, loop, fps) in vael_anims.ANIMS.items():
    if only and name not in only:
        continue
    vael_anims.use_action(arm, acts[name])
    frames = list(range(1, n + 1, every))
    rows = []
    for (yaw, pitch) in ((20, 45), (90, 5)):
        render_common.make_camera(pitch_deg=pitch, yaw_deg=yaw, target=(0, 0, 1.0), ortho=3.5)
        row = []
        for f in frames:
            s.frame_set(f)
            p = os.path.join(out, "_tmp.png")
            s.render.filepath = p
            bpy.ops.render.render(write_still=True)
            row.append(Image.open(p).copy())
        rows.append(row)
    W = 256 * len(frames)
    sheet = Image.new("RGBA", (W, 512), (200, 205, 215, 255))
    for r, row in enumerate(rows):
        for i, im in enumerate(row):
            sheet.alpha_composite(im, (i * 256, r * 256))
    sheet.save(os.path.join(out, "anim_%s.png" % name))
    print("sheet", name, len(frames))

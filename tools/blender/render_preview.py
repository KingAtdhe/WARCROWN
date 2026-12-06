"""Real-speed preview video of Ser Vael's animations from the game camera.
Usage: python render_preview.py OUT.mp4 [yaw]"""
import os, subprocess, sys, shutil
sys.path.insert(0, os.path.dirname(__file__))
import bpy
from PIL import Image, ImageDraw
import vael_model, vael_anims, render_common

out_mp4 = sys.argv[1]
yaw = float(sys.argv[2]) if len(sys.argv) > 2 else 25.0
work = out_mp4 + "_frames"
shutil.rmtree(work, ignore_errors=True)
os.makedirs(work)
arm, parts = vael_model.build()
acts = vael_anims.build_actions(arm)
RES = 540
s = render_common.setup_scene(res=RES, samples=12)
render_common.make_camera(pitch_deg=render_common.GAME_PITCH, yaw_deg=0, target=(0, 0, 1.0), ortho=3.6)
import math
arm.rotation_euler = (0, 0, math.radians(yaw))

# Grass backdrop like the arena.
bg = Image.new("RGBA", (RES, RES))
d = ImageDraw.Draw(bg)
cs = 54
for y in range(0, RES, cs):
    for x in range(0, RES, cs):
        d.rectangle((x, y, x + cs, y + cs), fill=(0x6F, 0xBF, 0x4A, 255) if ((x + y) // cs) % 2 == 0 else (0x66, 0xB3, 0x42, 255))
shadow = Image.new("RGBA", (RES, RES), (0, 0, 0, 0))
ImageDraw.Draw(shadow).ellipse((RES / 2 - 70, RES * 0.79 - 20, RES / 2 + 70, RES * 0.79 + 20), fill=(0, 0, 0, 60))

plan = [("idle", 2), ("walk", 4), ("attack", 3), ("ult", 2), ("death", 1)]
rendered = {}
for name, _ in plan:
    n = vael_anims.ANIMS[name][0]
    vael_anims.use_action(arm, acts[name])
    frames = []
    for f in range(1, n + 1):
        s.frame_set(f)
        p = os.path.join(work, "_r.png")
        s.render.filepath = p
        bpy.ops.render.render(write_still=True)
        im = bg.copy()
        im.alpha_composite(shadow)
        im.alpha_composite(Image.open(p))
        frames.append(im.convert("RGB"))
    rendered[name] = frames
    print("rendered", name, flush=True)
k = 0
for name, reps in plan:
    seq = rendered[name] * reps
    if name == "death":
        seq += [rendered[name][-1]] * 18
    if name in ("attack", "ult"):
        # a short idle beat between one-shots, as in the game
        pass
    for im in seq:
        im.save(os.path.join(work, "f%05d.png" % k))
        k += 1
subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-framerate", "24", "-i", os.path.join(work, "f%05d.png"),
                "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "18", "-preset", "veryfast", out_mp4], check=True)
shutil.rmtree(work)
print("video", out_mp4, k)

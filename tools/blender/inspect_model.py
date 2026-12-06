"""Render Ser Vael from several angles for checking. Usage: python inspect_model.py OUTDIR"""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
import bpy
import vael_model, render_common

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
arm, parts = vael_model.build()
render_common.setup_scene(res=512, samples=16)
views = [("front", 0, 5), ("q34", 35, 15), ("side", 90, 0), ("back", 180, 10), ("game", 25, 45)]
for name, yaw, pitch in views:
    render_common.make_camera(pitch_deg=pitch, yaw_deg=yaw, target=(0, 0, 1.08), ortho=2.7)
    bpy.context.scene.render.filepath = os.path.join(out, "view_%s.png" % name)
    bpy.ops.render.render(write_still=True)
print("done")

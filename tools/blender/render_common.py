"""Shared render setup for WARCROWN sprite renders (Cycles, emission cel shading)."""
import math
import bpy
from mathutils import Vector

GAME_PITCH = 45.0  # camera looks down 45 degrees, matching the arena's foreshortening


def setup_scene(res=256, samples=12):
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.device = "CPU"
    s.cycles.samples = samples
    s.cycles.use_denoising = False
    s.cycles.max_bounces = 0
    s.cycles.transparent_max_bounces = 16
    s.render.film_transparent = True
    s.render.resolution_x = res
    s.render.resolution_y = res
    s.render.filter_size = 1.2
    s.view_settings.view_transform = "Standard"
    s.view_settings.look = "None"
    s.render.image_settings.file_format = "PNG"
    s.render.image_settings.color_mode = "RGBA"
    s.render.fps = 24
    return s


def make_camera(pitch_deg=GAME_PITCH, yaw_deg=0.0, target=(0, 0, 1.0), ortho=3.2, dist=12.0):
    s = bpy.context.scene
    cam = s.camera
    if cam is None:
        cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
        s.collection.objects.link(cam)
        s.camera = cam
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = ortho
    cam.data.clip_end = 100
    p = math.radians(pitch_deg)
    y = math.radians(yaw_deg)
    d = Vector((math.sin(y) * math.cos(p), -math.cos(y) * math.cos(p), math.sin(p)))
    cam.location = Vector(target) + d * dist
    cam.rotation_euler = (math.pi / 2 - p, 0.0, y)
    return cam

"""Ser Vael, WARCROWN Commander: built from scratch in Blender (no base mesh).

Chibi armoured knight after Saba's reference art: open-faced steel helmet with a tall
blue plume, brown beard, steel pauldrons/vambraces/greaves, royal blue tabard with a gold
crown, brown belt, blue cape, blue kite shield with a gold rim and gold star, longsword.

Cel shading is done with emission shaders driven by a fixed light direction (fast in
Cycles, no lamps), and outlines with an inverted hull. Armour pieces are rigid children
of their bones; cloth (tabard, cape) and the plume deform with the armature.

Character faces -Y, up is +Z, its left is +X.
"""
import math
import bmesh
import bpy
from mathutils import Matrix, Vector

LIGHT = Vector((-0.45, -0.55, 0.70)).normalized()   # from the top left, in front
HALF = (LIGHT + Vector((0.0, -0.7071, 0.7071))).normalized()  # light + camera half vector

PALETTE = {
    "steel": ("#CDD3DD", "#8B93A6", True),
    "steel_dark": ("#9AA3B4", "#646C80", True),
    "gold": ("#EDBB4A", "#AE7A1E", True),
    "team": ("#2F62D6", "#1C3C94", False),
    "team_light": ("#3B78F0", "#2450B8", False),
    "team_dark": ("#2A4FB4", "#182F78", False),
    "cloth_dark": ("#3C4150", "#262A36", False),
    "glove": ("#343C58", "#20263A", False),
    "skin": ("#F3C6A0", "#D69E78", False),
    "beard": ("#7E4C2A", "#55311A", False),
    "leather": ("#6E4424", "#47290F", False),
    "eye": ("#1A1420", "#1A1420", False),
    "white": ("#FFFFFF", "#E8E8F0", False),
    "sole": ("#3A2A22", "#241812", False),
}
RED_SWAP = {
    "team": ("#D2383E", "#8E1C25"),
    "team_light": ("#E84C50", "#AE2A31"),
    "team_dark": ("#B83036", "#7A1820"),
}
OUTLINE = "#24162E"


def hexcol(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    # sRGB -> linear so emission reproduces the hex exactly with the Standard view.
    lin = [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c]
    return (*lin, 1.0)


# ------------------------------------------------------------------ materials

def cel_material(name, base, shadow, metal):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    dot = nt.nodes.new("ShaderNodeVectorMath")
    dot.operation = "DOT_PRODUCT"
    dot.inputs[1].default_value = LIGHT
    nt.links.new(geo.outputs["Normal"], dot.inputs[0])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.interpolation = "CONSTANT"
    ramp.color_ramp.elements[0].position = 0.0
    ramp.color_ramp.elements[0].color = hexcol(shadow)
    ramp.color_ramp.elements[1].position = 0.08
    ramp.color_ramp.elements[1].color = hexcol(base)
    # Map dot from [-1,1] to [0,1].
    mr = nt.nodes.new("ShaderNodeMapRange")
    mr.inputs["From Min"].default_value = -1.0
    mr.inputs["From Max"].default_value = 1.0
    nt.links.new(dot.outputs["Value"], mr.inputs["Value"])
    ramp.color_ramp.elements[1].position = 0.56
    nt.links.new(mr.outputs["Result"], ramp.inputs["Fac"])
    color_out = ramp.outputs["Color"]
    if metal:
        dot2 = nt.nodes.new("ShaderNodeVectorMath")
        dot2.operation = "DOT_PRODUCT"
        dot2.inputs[1].default_value = HALF
        nt.links.new(geo.outputs["Normal"], dot2.inputs[0])
        r2 = nt.nodes.new("ShaderNodeValToRGB")
        r2.color_ramp.interpolation = "CONSTANT"
        r2.color_ramp.elements[0].color = (0, 0, 0, 1)
        r2.color_ramp.elements[1].position = 0.93
        r2.color_ramp.elements[1].color = (1, 1, 1, 1)
        nt.links.new(dot2.outputs["Value"], r2.inputs["Fac"])
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.blend_type = "SCREEN"
        mix.inputs["Factor"].default_value = 0.75
        nt.links.new(color_out, mix.inputs[6])
        nt.links.new(r2.outputs["Color"], mix.inputs[7])
        color_out = mix.outputs[2]
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(color_out, em.inputs["Color"])
    nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
    m["ramp_node"] = ramp.name
    return m


def outline_material():
    m = bpy.data.materials.new("outline")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs["Color"].default_value = hexcol(OUTLINE)
    tr = nt.nodes.new("ShaderNodeBsdfTransparent")
    mix = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(geo.outputs["Backfacing"], mix.inputs["Fac"])
    nt.links.new(em.outputs["Emission"], mix.inputs[1])
    nt.links.new(tr.outputs["BSDF"], mix.inputs[2])
    nt.links.new(mix.outputs["Shader"], out.inputs["Surface"])
    return m


MATS = {}


def make_materials():
    for k, (b, s, metal) in PALETTE.items():
        MATS[k] = cel_material(k, b, s, metal)
    MATS["outline"] = outline_material()


def set_team(team):
    """Recolour the team materials: 0 blue, 1 red."""
    for k in RED_SWAP:
        base, shadow = (PALETTE[k][0], PALETTE[k][1]) if team == 0 else RED_SWAP[k]
        ramp = MATS[k].node_tree.nodes[MATS[k]["ramp_node"]].color_ramp
        ramp.elements[0].color = hexcol(shadow)
        ramp.elements[1].color = hexcol(base)


# ------------------------------------------------------------------ mesh helpers

def _link(name, bm, mat, smooth=True, subsurf=1, outline=0.022):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    me.materials.append(MATS[mat])
    for p in me.polygons:
        p.use_smooth = smooth
    if subsurf:
        mod = ob.modifiers.new("subsurf", "SUBSURF")
        mod.levels = subsurf
        mod.render_levels = subsurf
    if outline > 0:
        me.materials.append(MATS["outline"])
        sol = ob.modifiers.new("outline", "SOLIDIFY")
        sol.thickness = outline
        sol.offset = 1.0
        sol.use_flip_normals = True
        sol.use_rim = False
        sol.material_offset = 1
    return ob


def lathe(name, profile, mat, segs=20, sx=1.0, sy=1.0, a0=0.0, a1=2 * math.pi, cap=True,
          subsurf=1, outline=0.022, frame=None):
    """Surface of revolution around local Z. profile = [(radius, z), ...] bottom to top.
    frame: Matrix placing local space in the world."""
    bm = bmesh.new()
    full = abs((a1 - a0) - 2 * math.pi) < 1e-6
    n = segs if full else segs + 1
    rings = []
    for (r, z) in profile:
        ring = []
        for i in range(n):
            t = a0 + (a1 - a0) * i / segs
            ring.append(bm.verts.new((math.sin(t) * r * sx, -math.cos(t) * r * sy, z)))
        rings.append(ring)
    for k in range(len(rings) - 1):
        for i in range(segs if full else segs):
            j = (i + 1) % n if full else i + 1
            bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
    if cap and full:
        for ring, top in ((rings[0], False), (rings[-1], True)):
            if ring and profile[0 if not top else -1][0] > 1e-4:
                f = bm.faces.new(ring if top else list(reversed(ring)))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if frame is not None:
        bmesh.ops.transform(bm, matrix=frame, verts=bm.verts)
    return _link(name, bm, mat, subsurf=subsurf, outline=outline)


def blob(name, center, radii, mat, segs=16, rings=10, subsurf=1, outline=0.022, frame=None, squash=None):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * radii[0], v.co.y * radii[1], v.co.z * radii[2]))
        if squash:
            v.co = squash(v.co)
    m = Matrix.Translation(center)
    if frame is not None:
        m = frame @ Matrix.Translation(center)
    bmesh.ops.transform(bm, matrix=m, verts=bm.verts)
    return _link(name, bm, mat, subsurf=subsurf, outline=outline)


def extrude_shape(name, pts2d, depth, mat, frame, subsurf=0, outline=0.018, bevel=0.0):
    """Flat polygon in XZ (x right, z up), extruded along -Y by depth (toward the front)."""
    bm = bmesh.new()
    back = [bm.verts.new((x, 0.0, z)) for (x, z) in pts2d]
    face = bm.faces.new(back)
    ret = bmesh.ops.extrude_face_region(bm, geom=[face])
    verts = [e for e in ret["geom"] if isinstance(e, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, vec=(0, -depth, 0), verts=verts)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bmesh.ops.transform(bm, matrix=frame, verts=bm.verts)
    ob = _link(name, bm, mat, smooth=False, subsurf=subsurf, outline=outline)
    if bevel > 0:
        bv = ob.modifiers.new("bevel", "BEVEL")
        bv.width = bevel
        bv.segments = 2
        ob.modifiers.move(len(ob.modifiers) - 1, 0)
    return ob


def sweep(bm, pts, rads, segs=8, flatten=1.0):
    """Tube along a polyline into an existing bmesh; flatten squashes it sideways (x)."""
    rings = []
    for i, p in enumerate(pts):
        d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        side = Vector((1, 0, 0))
        up = d.cross(side).normalized()
        side = up.cross(d).normalized()
        ring = []
        for k in range(segs):
            a = 2 * math.pi * k / segs
            off = side * math.cos(a) * rads[i] * flatten + up * math.sin(a) * rads[i]
            ring.append(bm.verts.new(p + off))
        rings.append(ring)
    for i in range(len(rings) - 1):
        for k in range(segs):
            j = (k + 1) % segs
            bm.faces.new((rings[i][k], rings[i][j], rings[i + 1][j], rings[i + 1][k]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])


def seg_frame(a, b):
    """Matrix mapping local +Z (0..1 scaled) onto segment a->b."""
    a, b = Vector(a), Vector(b)
    d = b - a
    rot = Vector((0, 0, 1)).rotation_difference(d.normalized()).to_matrix().to_4x4()
    return Matrix.Translation(a) @ rot, d.length


def limb(name, a, b, radii, mat, segs=14, sx=1.0, sy=1.0, outline=0.022, subsurf=1):
    """Tapered tube from a to b; radii = list of radius at evenly spaced stations."""
    fr, ln = seg_frame(a, b)
    n = len(radii)
    prof = [(radii[i], ln * i / (n - 1)) for i in range(n)]
    prof = [(radii[0] * 0.55, -radii[0] * 0.35)] + prof + [(radii[-1] * 0.55, ln + radii[-1] * 0.35)]
    return lathe(name, prof, mat, segs=segs, sx=sx, sy=sy, frame=fr, outline=outline, subsurf=subsurf)


# ------------------------------------------------------------------ the knight

J = {  # rest-pose joints (world)
    "hips": Vector((0, 0, 0.80)),
    "spine": Vector((0, 0, 0.98)),
    "chest": Vector((0, 0, 1.16)),
    "neck": Vector((0, 0, 1.36)),
    "head": Vector((0, 0, 1.44)),
    "head_top": Vector((0, 0, 2.02)),
}
for side, s in (("L", 1), ("R", -1)):
    J["shoulder." + side] = Vector((0.20 * s, 0.0, 1.26))
    J["upper_arm." + side] = Vector((0.37 * s, 0.0, 1.22))
    J["forearm." + side] = Vector((0.46 * s, -0.02, 0.98))
    J["hand." + side] = Vector((0.50 * s, -0.07, 0.79))
    J["hand_end." + side] = Vector((0.51 * s, -0.10, 0.69))
    J["thigh." + side] = Vector((0.15 * s, 0.0, 0.78))
    J["shin." + side] = Vector((0.19 * s, -0.02, 0.45))
    J["foot." + side] = Vector((0.22 * s, 0.02, 0.13))
    J["toe." + side] = Vector((0.24 * s, -0.20, 0.06))

BONES = [
    # name, head, tail, parent
    ("root", Vector((0, 0, 0)), Vector((0, 0, 0.3)), None),
    ("hips", J["hips"], J["spine"], "root"),
    ("spine", J["spine"], J["chest"], "hips"),
    ("chest", J["chest"], J["neck"], "spine"),
    ("neck", J["neck"], J["head"], "chest"),
    ("head", J["head"], J["head_top"], "neck"),
    ("plume", Vector((0, 0.02, 1.98)), Vector((0, 0.16, 2.30)), "head"),
    ("cape.1", Vector((0, 0.24, 1.30)), Vector((0, 0.28, 0.95)), "chest"),
    ("cape.2", Vector((0, 0.28, 0.95)), Vector((0, 0.31, 0.62)), "cape.1"),
    ("cape.3", Vector((0, 0.31, 0.62)), Vector((0, 0.34, 0.30)), "cape.2"),
    ("tabard.F", Vector((0, -0.30, 0.82)), Vector((0, -0.33, 0.48)), "hips"),
    ("tabard.B", Vector((0, 0.28, 0.82)), Vector((0, 0.31, 0.48)), "hips"),
]
for side, sx in (("L", 1), ("R", -1)):
    BONES += [
        ("foot_ik." + side, J["foot." + side], J["toe." + side], "root"),
        ("knee_pole." + side, Vector((0.19 * sx, -0.9, 0.45)), Vector((0.19 * sx, -0.9, 0.6)), "root"),
    ]
for side in ("L", "R"):
    BONES += [
        ("shoulder." + side, J["shoulder." + side], J["upper_arm." + side], "chest"),
        ("upper_arm." + side, J["upper_arm." + side], J["forearm." + side], "shoulder." + side),
        ("forearm." + side, J["forearm." + side], J["hand." + side], "upper_arm." + side),
        ("hand." + side, J["hand." + side], J["hand_end." + side], "forearm." + side),
        ("thigh." + side, J["thigh." + side], J["shin." + side], "hips"),
        ("shin." + side, J["shin." + side], J["foot." + side], "thigh." + side),
        ("foot." + side, J["foot." + side], J["toe." + side], "shin." + side),
    ]


def build_armature():
    arm_data = bpy.data.armatures.new("vael_rig")
    arm = bpy.data.objects.new("vael_rig", arm_data)
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    for name, h, t, parent in BONES:
        eb = arm_data.edit_bones.new(name)
        eb.head = h
        eb.tail = t
        d = (t - h).normalized()
        eb.align_roll(Vector((0, -1, 0)) if abs(d.y) < 0.9 else Vector((0, 0, 1)))
        if parent:
            eb.parent = arm_data.edit_bones[parent]
            eb.use_connect = False
    bpy.ops.object.mode_set(mode="OBJECT")
    for side in ("L", "R"):
        ik = arm.pose.bones["shin." + side].constraints.new("IK")
        ik.target = arm
        ik.subtarget = "foot_ik." + side
        ik.pole_target = arm
        ik.pole_subtarget = "knee_pole." + side
        ik.pole_angle = math.radians(-90)
        ik.chain_count = 2
        cr = arm.pose.bones["foot." + side].constraints.new("COPY_ROTATION")
        cr.target = arm
        cr.subtarget = "foot_ik." + side
    return arm


def parent_rigid(ob, arm, bone):
    ob.parent = arm
    ob.parent_type = "BONE"
    ob.parent_bone = bone
    pb = arm.pose.bones[bone]
    tail = arm.matrix_world @ pb.bone.matrix_local @ Matrix.Translation((0, pb.bone.length, 0))
    ob.matrix_parent_inverse = tail.inverted()


def parent_deform(ob, arm, weights):
    """weights: function(world co) -> {bone: w}."""
    ob.parent = arm
    mod = ob.modifiers.new("rig", "ARMATURE")
    mod.object = arm
    ob.modifiers.move(len(ob.modifiers) - 1, 0)
    groups = {}
    for v in ob.data.vertices:
        for b, w in weights(ob.matrix_world @ v.co).items():
            if w <= 0:
                continue
            if b not in groups:
                groups[b] = ob.vertex_groups.new(name=b)
            groups[b].add([v.index], w, "REPLACE")


def _kite(w, h):
    pts = []
    # top edge (left corner -> right corner), arched
    for i in range(9):
        t = i / 8
        pts.append((-w * 0.5 + w * t, h + 0.06 * math.sin(math.pi * t)))
    # right side down to the tip
    for i in range(1, 16):
        t = i / 16
        if t < 0.35:
            x = w * 0.5
        else:
            u = (t - 0.35) / 0.65
            x = w * 0.5 * (1.0 - u ** 1.6)
        pts.append((x, h * (1.0 - t)))
    pts.append((0.0, 0.0))
    # left side back up
    left = [(-x, z) for (x, z) in reversed(pts[9:-1])]
    return pts + left


def star_points(r_out, r_in, n=7, jitter=None):
    pts = []
    for i in range(n * 2):
        ang = math.pi * i / n + math.pi / 2
        r = r_out if i % 2 == 0 else r_in
        if jitter and i % 2 == 0:
            r *= jitter[(i // 2) % len(jitter)]
        pts.append((math.cos(ang) * r, math.sin(ang) * r))
    return pts


def crown_points(w, h):
    return [(-w / 2, 0), (w / 2, 0), (w / 2, h * 0.55), (w * 0.3, h * 0.3), (w * 0.15, h),
            (0, h * 0.42), (-w * 0.15, h), (-w * 0.3, h * 0.3), (-w / 2, h * 0.55)]


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    make_materials()
    arm = build_armature()
    parts = []

    def rig(ob, bone):
        parent_rigid(ob, arm, bone)
        parts.append(ob)
        return ob

    # ---------------- legs
    for side, s in (("L", 1), ("R", -1)):
        hip, knee, ankle, toe = J["thigh." + side], J["shin." + side], J["foot." + side], J["toe." + side]
        rig(limb("thigh." + side, hip + Vector((0, 0, 0.04)), knee, [0.125, 0.12, 0.10], "cloth_dark"), "thigh." + side)
        rig(blob("knee." + side, knee + Vector((0, -0.035, 0.0)), (0.105, 0.09, 0.095), "steel"), "shin." + side)
        rig(limb("greave." + side, knee + Vector((0, -0.01, -0.03)), ankle + Vector((0, 0, 0.02)), [0.10, 0.108, 0.095, 0.098], "steel", sy=1.05), "shin." + side)
        # Sabaton: rounded wedge from heel to toe.
        foot_c = (ankle + toe) * 0.5 + Vector((0, 0.0, -0.03))
        boot = blob("boot." + side, Vector((0, 0, 0)), (0.115, 0.19, 0.085), "steel",
                    frame=Matrix.Translation(foot_c + Vector((0, -0.02, 0.0))),
                    squash=lambda c: Vector((c.x, c.y, max(c.z, -0.055) + (0.03 if c.y > 0.05 else 0.0) * (c.z > 0))))
        rig(boot, "foot." + side)
        sole = blob("sole." + side, Vector((0, 0, 0)), (0.118, 0.2, 0.03), "sole", outline=0.015,
                    frame=Matrix.Translation(foot_c + Vector((0, -0.02, -0.055))))
        rig(sole, "foot." + side)
        for k, z in enumerate((0.0, 0.05)):
            band = limb("boot_band%d.%s" % (k, side), ankle + Vector((0, -0.02, -0.02 - z)), ankle + Vector((0, -0.02, 0.0 - z)), [0.112, 0.112], "steel_dark", outline=0.012)
            rig(band, "foot." + side)

    # ---------------- torso
    torso = lathe("torso", [(0.20, 0.78), (0.27, 0.84), (0.30, 0.96), (0.31, 1.10), (0.30, 1.22), (0.24, 1.32), (0.14, 1.38)],
                  "team", segs=24, sx=1.0, sy=0.80)
    rig(torso, "spine")
    belt = lathe("belt", [(0.285, 0.80), (0.295, 0.83), (0.295, 0.87), (0.285, 0.90)], "leather", segs=24, sy=0.82, cap=False, outline=0.016)
    rig(belt, "hips")
    buckle = extrude_shape("buckle", [(-0.06, -0.05), (0.06, -0.05), (0.06, 0.05), (-0.06, 0.05)], 0.03, "gold",
                           Matrix.Translation((0, -0.235, 0.85)), outline=0.012, bevel=0.01)
    rig(buckle, "hips")
    buckle_in = extrude_shape("buckle_in", [(-0.032, -0.026), (0.032, -0.026), (0.032, 0.026), (-0.032, 0.026)], 0.012, "leather",
                              Matrix.Translation((0, -0.262, 0.85)), outline=0)
    rig(buckle_in, "hips")
    crown = extrude_shape("chest_crown", crown_points(0.15, 0.10), 0.02, "gold",
                          Matrix.Translation((0, -0.245, 1.10)) @ Matrix.Rotation(math.radians(-8), 4, "X"), outline=0.010)
    rig(crown, "chest")
    for i, gx in enumerate((-0.075, 0.0, 0.075)):
        gem = blob("crown_tip%d" % i, Vector((gx * 0.98, -0.262, 1.20 if i != 1 else 1.155)), (0.014, 0.01, 0.014), "gold", outline=0.0, subsurf=0)
        rig(gem, "chest")
    gorget = lathe("gorget", [(0.25, 1.28), (0.27, 1.31), (0.23, 1.38), (0.17, 1.42)], "steel", segs=24, sy=0.84, cap=False)
    rig(gorget, "chest")
    hood = lathe("hood", [(0.22, 1.36), (0.245, 1.40), (0.22, 1.47), (0.17, 1.49)], "team_dark", segs=24, sy=0.86, cap=False)
    rig(hood, "neck")

    # ---------------- tabard skirt panels (deforming cloth)
    def panel(name, y_sign, bone):
        bm = bmesh.new()
        cols, rows = 7, 6
        grid = []
        for r in range(rows):
            t = r / (rows - 1)
            z = 0.84 - 0.42 * t
            half = 0.20 + 0.06 * t
            row = []
            for c in range(cols):
                u = c / (cols - 1) * 2 - 1
                x = u * half
                y = y_sign * (0.25 + 0.035 * t + 0.04 * (1 - u * u))
                row.append(bm.verts.new((x, y, z)))
            grid.append(row)
        for r in range(rows - 1):
            for c in range(cols - 1):
                f = (grid[r][c], grid[r][c + 1], grid[r + 1][c + 1], grid[r + 1][c])
                bm.faces.new(f if y_sign < 0 else tuple(reversed(f)))
        ob = _link(name, bm, "team", subsurf=1, outline=0.02)
        sol = ob.modifiers.new("thick", "SOLIDIFY")
        sol.thickness = 0.025
        sol.offset = 0.0
        ob.modifiers.move(len(ob.modifiers) - 1, 0)
        gold = None
        return ob

    def skirt_weights(co, front):
        t = max(0.0, min(1.0, (0.84 - co.z) / 0.42))
        bone = "tabard.F" if front else "tabard.B"
        return {"hips": 1.0 - t, bone: t}

    for front, ys in ((True, -1), (False, 1)):
        p = panel("tabard_" + ("front" if front else "back"), ys, None)
        parent_deform(p, arm, lambda co, f=front: skirt_weights(co, f))
        parts.append(p)
    # gold trim at the hem of the front panel
    trim = extrude_shape("tabard_trim", [(-0.25, 0.0), (0.25, 0.0), (0.25, 0.03), (-0.25, 0.03)], 0.012, "gold",
                         Matrix.Translation((0, -0.345, 0.43)), outline=0.008)
    rig(trim, "tabard.F")
    # dark under-skirt between the legs
    under = lathe("underskirt", [(0.27, 0.86), (0.28, 0.70), (0.25, 0.56)], "cloth_dark", segs=20, sy=0.78, cap=False, outline=0.0)
    rig(under, "hips")

    # ---------------- cape (deforming)
    bm = bmesh.new()
    cols, rows = 9, 8
    grid = []
    for r in range(rows):
        t = r / (rows - 1)
        z = 1.32 - 1.0 * t
        half = 0.30 + 0.20 * t
        row = []
        for c in range(cols):
            u = c / (cols - 1) * 2 - 1
            x = u * half
            y = 0.24 + 0.07 * t + 0.05 * (1 - u * u) * (0.3 + t) - 0.03 * (u * u) * t
            wave = 0.025 * math.sin(u * math.pi * 2.0) * t
            row.append(bm.verts.new((x, y + wave, z)))
        grid.append(row)
    for r in range(rows - 1):
        for c in range(cols - 1):
            bm.faces.new((grid[r][c], grid[r + 1][c], grid[r + 1][c + 1], grid[r][c + 1]))
    cape = _link("cape", bm, "team_light", subsurf=1, outline=0.022)
    sol = cape.modifiers.new("thick", "SOLIDIFY")
    sol.thickness = 0.03
    cape.modifiers.move(len(cape.modifiers) - 1, 0)

    def cape_w(co):
        t = max(0.0, min(1.0, (1.32 - co.z) / 1.0))
        if t < 0.12:
            return {"chest": 1.0}
        k = t * 3.0
        out = {}
        for i, b in enumerate(("cape.1", "cape.2", "cape.3")):
            w = max(0.0, 1.0 - abs(k - (i + 0.5)))
            if w > 0:
                out[b] = w
        return out
    parent_deform(cape, arm, cape_w)
    parts.append(cape)

    # ---------------- arms
    for side, s in (("L", 1), ("R", -1)):
        sh, el, wr, he = J["upper_arm." + side], J["forearm." + side], J["hand." + side], J["hand_end." + side]
        rig(limb("upper_arm." + side, sh + Vector((0, 0, 0.02)), el, [0.085, 0.088, 0.08], "cloth_dark"), "upper_arm." + side)
        rig(blob("elbow." + side, el + Vector((0, 0.01, 0)), (0.085, 0.085, 0.075), "steel"), "forearm." + side)
        rig(limb("vambrace." + side, el + (wr - el) * 0.12, wr, [0.082, 0.086, 0.092, 0.10], "steel"), "forearm." + side)
        fist_c = (wr + he) * 0.5
        rig(blob("fist." + side, fist_c, (0.075, 0.07, 0.078), "glove"), "hand." + side)
        rig(blob("thumb." + side, fist_c + Vector((-0.035 * s, -0.055, 0.02)), (0.03, 0.035, 0.03), "glove", outline=0.012), "hand." + side)
        # Pauldron: layered steel domes.
        pc = J["upper_arm." + side] + Vector((0.02 * s, 0.0, 0.06))
        fr = Matrix.Translation(pc) @ Matrix.Rotation(math.radians(-38 * s), 4, "Y")
        rig(lathe("pauldron." + side, [(0.0, 0.11), (0.08, 0.10), (0.15, 0.05), (0.18, -0.03), (0.17, -0.07)],
                  "steel", segs=20, sx=1.0, sy=0.95, frame=fr, cap=False), "shoulder." + side)
        rig(lathe("pauldron2." + side, [(0.175, -0.07), (0.19, -0.11), (0.17, -0.14)], "steel_dark", segs=20, sy=0.95,
                  frame=fr, cap=False, outline=0.016), "shoulder." + side)
        rig(blob("pauldron_rivet." + side, Vector((0.0, -0.165, 0.0)), (0.016, 0.012, 0.016), "gold", outline=0.0, subsurf=0,
                 frame=fr), "shoulder." + side)

    # ---------------- head
    face = blob("face", Vector((0, -0.02, 1.62)), (0.235, 0.215, 0.245), "skin", segs=20, rings=12,
                squash=lambda c: Vector((c.x * (1.0 - 0.18 * max(0.0, -c.z / 0.245)), c.y, c.z)))
    rig(face, "head")
    rig(blob("nose", Vector((0, -0.235, 1.60)), (0.04, 0.035, 0.035), "skin", outline=0.012), "head")
    rig(blob("ear.L", Vector((0.225, 0.0, 1.62)), (0.03, 0.05, 0.06), "skin", outline=0.012), "head")
    rig(blob("ear.R", Vector((-0.225, 0.0, 1.62)), (0.03, 0.05, 0.06), "skin", outline=0.012), "head")
    # beard: jaw wrap + chin point + moustache
    rig(lathe("beard", [(0.0, 1.38), (0.12, 1.40), (0.205, 1.47), (0.23, 1.56), (0.225, 1.62)], "beard", segs=20,
              a0=-1.75, a1=1.75, sy=0.97, cap=False, frame=Matrix.Translation((0, -0.02, 0))), "head")
    rig(blob("chin", Vector((0, -0.17, 1.42)), (0.09, 0.07, 0.07), "beard", outline=0.016), "head")
    for side, s in (("L", 1), ("R", -1)):
        mo = limb("moustache." + side, Vector((0.0, -0.228, 1.555)), Vector((0.095 * s, -0.19, 1.525)), [0.024, 0.026, 0.012], "beard", outline=0.012)
        rig(mo, "head")
        rig(blob("eye." + side, Vector((0.082 * s, -0.198, 1.655)), (0.034, 0.02, 0.048), "eye", outline=0.0), "head")
        rig(blob("glint." + side, Vector((0.074 * s, -0.215, 1.672)), (0.011, 0.006, 0.013), "white", outline=0.0, subsurf=0), "head")
        brow = limb("brow." + side, Vector((0.035 * s, -0.205, 1.705)), Vector((0.13 * s, -0.175, 1.735)), [0.018, 0.02, 0.013], "beard", outline=0.010)
        rig(brow, "head")
    mouth = limb("mouth", Vector((-0.04, -0.215, 1.505)), Vector((0.04, -0.215, 1.505)), [0.008, 0.009, 0.008], "eye", outline=0)
    rig(mouth, "head")

    # helmet: dome + brow band + cheek guards + neck guard
    rig(lathe("helmet", [(0.255, 1.70), (0.268, 1.78), (0.25, 1.88), (0.20, 1.96), (0.12, 2.01), (0.0, 2.03)], "steel",
              segs=24, sy=0.98, cap=False), "head")
    rig(lathe("helmet_brow", [(0.262, 1.69), (0.278, 1.70), (0.278, 1.735), (0.262, 1.745)], "steel_dark", segs=24, sy=0.98,
              cap=False, outline=0.016), "head")
    rig(lathe("neck_guard", [(0.27, 1.40), (0.275, 1.52), (0.268, 1.66), (0.258, 1.72)], "steel", segs=24,
              a0=math.radians(115), a1=math.radians(245), sy=0.98, cap=False), "head")
    for side, s in (("L", 1), ("R", -1)):
        a0, a1 = (math.radians(58), math.radians(118)) if s > 0 else (math.radians(242), math.radians(302))
        rig(lathe("cheek." + side, [(0.262, 1.48), (0.27, 1.56), (0.272, 1.64), (0.265, 1.72)], "steel", segs=8,
                  a0=a0, a1=a1, sy=0.98, cap=False), "head")
        for k, z in enumerate((1.53, 1.62)):
            rig(blob("helm_rivet%d.%s" % (k, side), Vector((0.265 * s * 0.93, -0.11, z)), (0.012, 0.012, 0.012), "steel_dark",
                     outline=0.0, subsurf=0), "head")
    rig(lathe("crest_ridge", [(0.0, 1.70), (0.05, 1.72), (0.05, 2.0)], "steel_dark", segs=8, sx=0.25, sy=1.0, cap=False,
              outline=0.012, frame=Matrix.Translation((0, 0, 0.035))), "head")
    rig(lathe("plume_socket", [(0.05, 1.98), (0.055, 2.04), (0.04, 2.07)], "gold", segs=12, outline=0.012), "head")

    # plume: a crest of thick curved feathers (deforms with the plume bone)
    bm = bmesh.new()
    for k in range(7):
        side = (k - 3) / 3.0
        base = Vector((side * 0.03, 0.03 + 0.02 * abs(side), 2.04))
        n = 12
        length = 0.66 - 0.12 * abs(side)
        pts, rads = [], []
        for i in range(n + 1):
            t = i / n
            ang = math.radians(-10 + 128 * t ** 1.25)
            p = base + Vector((side * 0.10 * t, math.sin(ang) * length * t * 0.72, math.cos(ang) * length * t * 0.72 + 0.22 * t))
            pts.append(p)
            rads.append(0.055 * math.sin(math.pi * min(1.0, 0.15 + t * 0.95)) + 0.008)
        sweep(bm, pts, rads, segs=8, flatten=0.7)
    plume = _link("plume", bm, "team_light", subsurf=1, outline=0.018)

    def plume_w(co):
        t = max(0.0, min(1.0, (co.z - 2.05) / 0.35 + (co.y - 0.02) / 0.6))
        return {"head": 1.0 - t, "plume": t}
    parent_deform(plume, arm, plume_w)
    parts.append(plume)

    # ---------------- shield (left forearm)
    sh_w, sh_h = 0.64, 0.84
    wr = J["hand.L"]
    sh_origin = wr + Vector((0.13, -0.17, -0.18))
    sh_frame = Matrix.Translation(sh_origin) @ Matrix.Rotation(math.radians(24), 4, "Z") @ Matrix.Rotation(math.radians(-6), 4, "X") @ Matrix.Translation((0, 0, 0))
    outline_pts = _kite(sh_w, sh_h)
    body = extrude_shape("shield", outline_pts, 0.05, "team", sh_frame, outline=0.022, bevel=0.012)
    rig(body, "hand.L")
    # gold rim: slightly larger shape behind + inset blue face in front
    rim = extrude_shape("shield_rim", _kite(sh_w + 0.07, sh_h + 0.08), 0.04, "gold",
                        sh_frame @ Matrix.Translation((0, 0.015, -0.05)), outline=0.022, bevel=0.01)
    rig(rim, "hand.L")
    inner = extrude_shape("shield_face", _kite(sh_w - 0.09, sh_h - 0.12), 0.012, "team_light",
                          sh_frame @ Matrix.Translation((0, -0.05, 0.075)), outline=0.0)
    rig(inner, "hand.L")
    star = extrude_shape("shield_star", star_points(0.21, 0.07, 7, jitter=[1.0, 0.8, 1.05, 0.75, 0.95, 0.85, 1.1]), 0.02, "gold",
                         sh_frame @ Matrix.Translation((0, -0.062, sh_h * 0.52)), outline=0.012, bevel=0.004)
    rig(star, "hand.L")
    for k, (rx, rz) in enumerate(((-0.27, 0.80), (0.27, 0.80), (-0.25, 0.42), (0.25, 0.42), (0.0, 0.06))):
        rig(blob("shield_rivet%d" % k, Vector((rx, -0.07, rz)), (0.014, 0.01, 0.014), "steel_dark", outline=0.0, subsurf=0,
                 frame=sh_frame), "hand.L")

    # ---------------- sword (right hand): blade forward-up in rest
    grip = (J["hand.R"] + J["hand_end.R"]) * 0.5
    sw_frame = Matrix.Translation(grip) @ Matrix.Rotation(math.radians(90), 4, "X") @ Matrix.Rotation(math.radians(-8), 4, "Y")
    blade_pts = [(-0.05, 0.10), (0.05, 0.10), (0.045, 1.05), (0.0, 1.18), (-0.045, 1.05)]
    blade = extrude_shape("blade", blade_pts, 0.022, "steel", sw_frame @ Matrix.Translation((0, 0.011, 0)) @ Matrix.Rotation(math.radians(0), 4, "X"),
                          outline=0.016, bevel=0.004)
    rig(blade, "hand.R")
    edge = extrude_shape("blade_edge", [(-0.007, 0.12), (0.007, 0.12), (0.007, 1.02), (-0.007, 1.02)], 0.004, "steel_dark",
                         sw_frame @ Matrix.Translation((0, -0.012, 0)), outline=0.0)
    rig(edge, "hand.R")
    guard = limb("crossguard", (sw_frame @ Vector((-0.15, 0, 0.12))), (sw_frame @ Vector((0.15, 0, 0.12))), [0.022, 0.03, 0.026, 0.03, 0.022], "gold", outline=0.014)
    rig(guard, "hand.R")
    rig(limb("grip", sw_frame @ Vector((0, 0, -0.12)), sw_frame @ Vector((0, 0, 0.11)), [0.026, 0.028, 0.026], "leather", outline=0.012), "hand.R")
    rig(blob("pommel", sw_frame @ Vector((0, 0, -0.14)), (0.04, 0.04, 0.04), "gold", outline=0.012), "hand.R")

    return arm, parts


if __name__ == "__main__":
    build()

"""Ser Vael's animations: idle, walk, attack, ult (Shield Wall), death.

Poses are written as rotations about armature axes (X = his left, Y = backward, Z = up),
which are converted to each bone's local space. Rotating about +X tips an upward bone
forward and swings a downward-hanging limb backward. Legs use IK: feet are placed with
the foot_ik bones and the hips carry the body.
"""
import math
import bpy
from mathutils import Matrix, Quaternion, Vector

FPS = 24

# name: (frame_count, sample_every, loop, sprite_fps)
ANIMS = {
    "idle": (48, 3, True, 8),
    "walk": (24, 2, True, 12),
    "attack": (24, 2, False, 12),
    "ult": (32, 2, False, 12),
    "death": (30, 2, False, 12),
}


def _q(pb, rots):
    m = Matrix.Identity(3)
    for axis, deg in rots:
        m = Matrix.Rotation(math.radians(deg), 3, axis) @ m
    r0 = pb.bone.matrix_local.to_3x3()
    return (r0.inverted() @ m @ r0).to_quaternion()


def apply_pose(arm, spec):
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion()
        pb.location = Vector()
    for bone, val in spec.items():
        pb = arm.pose.bones[bone]
        rots = [v for v in val if isinstance(v, tuple) and isinstance(v[0], str)]
        locs = [v for v in val if isinstance(v, Vector)]
        if rots:
            pb.rotation_quaternion = _q(pb, rots)
        if locs:
            r0 = pb.bone.matrix_local.to_3x3()
            pb.location = r0.inverted() @ locs[0]


def key(arm, frame, spec):
    apply_pose(arm, spec)
    for pb in arm.pose.bones:
        pb.keyframe_insert("rotation_quaternion", frame=frame)
        pb.keyframe_insert("location", frame=frame)


def V(x=0.0, y=0.0, z=0.0):
    return Vector((x, y, z))


def merge(*specs):
    out = {}
    for s in specs:
        for k, v in s.items():
            out[k] = list(out.get(k, [])) + list(v)
    return out


# ------------------------------------------------------------------ base stance

def stance(breath=0.0, sway=0.0):
    """Ready stance from the reference: knees soft, sword up at his right, shield in front
    of his left side. breath in [-1, 1] drives chest/shoulders; sway drives cloth."""
    return {
        "hips": [V(0, 0.01, -0.035 - 0.008 * breath), ("Z", 6)],
        "spine": [("X", 3 + 1.0 * breath), ("Z", -3)],
        "chest": [("X", 2 + 1.5 * breath)],
        "neck": [("X", -3 - 0.5 * breath)],
        "head": [("X", -2), ("Z", -6)],
        "foot_ik.L": [V(0.03, 0.06, 0)],
        "foot_ik.R": [V(-0.03, -0.08, 0), ("Z", 12)],
        "shoulder.R": [("X", -1.0 * breath)],
        "upper_arm.R": [("X", -30), ("Y", 22)],
        "forearm.R": [("X", -62), ("Z", -12)],
        "hand.R": [("X", -4), ("Y", -22)],
        "shoulder.L": [("X", -1.0 * breath)],
        "upper_arm.L": [("X", -28), ("Y", -8), ("Z", 12)],
        "forearm.L": [("X", -58), ("Z", 28)],
        "hand.L": [("X", 62), ("Z", -10)],
        "cape.1": [("X", 4 + 2 * sway)],
        "cape.2": [("X", 3 + 3 * sway)],
        "cape.3": [("X", 3 + 4 * sway)],
        "plume": [("X", 3 * sway)],
    }


def make_idle(arm):
    n = ANIMS["idle"][0]
    for f in range(0, n + 1, 4):
        ph = 2 * math.pi * f / n
        key(arm, f + 1, stance(breath=math.sin(ph), sway=math.sin(ph - 0.9)))


def make_walk(arm):
    n = ANIMS["walk"][0]
    stride = 0.17
    for f in range(0, n + 1, 2):
        ph = 2 * math.pi * f / n
        spec = stance(sway=0.0)
        # Foot cycle: planted half slides back, swing half lifts and comes forward.
        feet = {}
        for side, off in (("L", 0.0), ("R", math.pi)):
            p = (ph + off) % (2 * math.pi)
            if p < math.pi:  # stance: from front (-stride) to back (+stride)
                y = -stride + 2 * stride * (p / math.pi)
                z = 0.0
                pitch = 0.0
            else:  # swing
                u = (p - math.pi) / math.pi
                y = stride - 2 * stride * (0.5 - 0.5 * math.cos(math.pi * u))
                z = 0.10 * math.sin(math.pi * u)
                pitch = -18 * math.sin(math.pi * u) + 10 * (1 - u) * (u < 0.3)
            x = 0.02 if side == "L" else -0.02
            feet[side] = (y, z, pitch)
            spec["foot_ik." + side] = [V(x, y, z), ("X", pitch)]
        bob = math.cos(2 * ph)  # two bobs per cycle
        hip_twist = 7 * math.sin(ph)
        spec["hips"] = [V(0.012 * math.sin(ph), 0.0, -0.055 + 0.025 * bob), ("Z", hip_twist)]
        spec["spine"] = [("X", 6), ("Z", -hip_twist * 0.8)]
        spec["chest"] = [("X", 2 + 1.5 * bob), ("Z", -hip_twist * 0.5)]
        spec["head"] = [("X", -6), ("Z", hip_twist * 0.6)]
        # Arms: sword arm swings a little against the right leg, shield stays up.
        spec["upper_arm.R"] = [("X", -30 + 10 * math.sin(ph)), ("Y", 22)]
        spec["upper_arm.L"] = [("X", -28 - 4 * math.sin(ph)), ("Y", -8), ("Z", 12)]
        spec["cape.1"] = [("X", 10 + 3 * bob)]
        spec["cape.2"] = [("X", 8 + 4 * math.sin(ph * 2 - 1.0)), ("Z", 4 * math.sin(ph))]
        spec["cape.3"] = [("X", 8 + 6 * math.sin(ph * 2 - 1.8)), ("Z", 6 * math.sin(ph - 0.6))]
        spec["plume"] = [("X", 6 * math.sin(ph * 2 - 1.2))]
        key(arm, f + 1, spec)


def make_attack(arm):
    base = stance()
    wind = merge(base, {
        "hips": [V(0, 0.05, -0.02), ("Z", 12)],
        "spine": [("X", -6), ("Z", 5)],
        "chest": [("X", -4), ("Z", 3)],
        "head": [("Z", -12), ("X", 4)],
    })
    wind["upper_arm.R"] = [("X", -165), ("Y", 18)]
    wind["forearm.R"] = [("X", -55)]
    wind["hand.R"] = [("X", 15)]
    wind["upper_arm.L"] = [("X", -40), ("Y", -10), ("Z", 20)]
    wind["hand.L"] = [("X", 70)]
    wind["foot_ik.R"] = [V(-0.03, 0.02, 0), ("Z", 12)]
    strike = merge(stance(), {
        "hips": [V(0, -0.08, -0.07), ("Z", -8)],
        "spine": [("X", 16), ("Z", -6)],
        "chest": [("X", 8), ("Z", -4)],
        "head": [("Z", 10), ("X", -6)],
    })
    strike["upper_arm.R"] = [("X", -68), ("Y", 6), ("Z", -12)]
    strike["forearm.R"] = [("X", -6)]
    strike["hand.R"] = [("X", 60)]
    strike["foot_ik.R"] = [V(-0.05, -0.24, 0), ("Z", 10)]
    strike["upper_arm.L"] = [("X", -18), ("Y", -20), ("Z", 20)]
    strike["hand.L"] = [("X", 50)]
    follow = merge(stance(), {
        "hips": [V(0, -0.07, -0.08), ("Z", -12)],
        "spine": [("X", 18), ("Z", -8)],
        "chest": [("X", 6), ("Z", -6)],
        "head": [("Z", 10), ("X", -4)],
    })
    follow["upper_arm.R"] = [("X", -22), ("Y", -8), ("Z", -40)]
    follow["forearm.R"] = [("X", -8)]
    follow["hand.R"] = [("X", 55)]
    follow["foot_ik.R"] = [V(-0.05, -0.24, 0), ("Z", 10)]
    follow["cape.1"] = [("X", -10)]
    follow["cape.2"] = [("X", 4)]
    follow["cape.3"] = [("X", 6)]
    key(arm, 1, base)
    key(arm, 8, wind)
    key(arm, 10, wind)
    key(arm, 13, strike)
    key(arm, 16, follow)
    key(arm, 25, base)


def make_ult(arm):
    base = stance()
    crouch = merge(stance(), {"hips": [V(0, 0.03, -0.12)], "spine": [("X", 14)], "chest": [("X", 6)]})
    crouch["upper_arm.L"] = [("X", -20), ("Y", -5)]
    crouch["forearm.L"] = [("X", -70), ("Z", 20)]
    crouch["hand.L"] = [("X", 70)]
    crouch["upper_arm.R"] = [("X", 10), ("Y", 20)]
    crouch["forearm.R"] = [("X", -30)]
    raise_ = merge(stance(), {"hips": [V(0, 0.0, 0.03)], "spine": [("X", -8)], "chest": [("X", -6)], "head": [("X", 14)]})
    raise_["upper_arm.L"] = [("X", -168), ("Y", -10)]
    raise_["forearm.L"] = [("X", -20), ("Z", 10)]
    raise_["hand.L"] = [("X", -60)]
    raise_["upper_arm.R"] = [("X", -150), ("Y", 25)]
    raise_["forearm.R"] = [("X", -20)]
    raise_["hand.R"] = [("X", -30)]
    raise_["cape.2"] = [("X", -6)]
    raise_["cape.3"] = [("X", -10)]
    raise_["plume"] = [("X", -10)]
    slam = merge(stance(), {"hips": [V(0, -0.08, -0.22)], "spine": [("X", 26)], "chest": [("X", 12)], "head": [("X", -14)]})
    slam["foot_ik.L"] = [V(0.04, -0.22, 0)]
    slam["foot_ik.R"] = [V(-0.05, 0.14, 0), ("Z", 12)]
    slam["upper_arm.L"] = [("X", -55), ("Y", -5), ("Z", 15)]
    slam["forearm.L"] = [("X", -25), ("Z", 15)]
    slam["hand.L"] = [("X", 38)]
    slam["upper_arm.R"] = [("X", -20), ("Y", 40)]
    slam["forearm.R"] = [("X", -40)]
    slam["cape.1"] = [("X", -28)]
    slam["cape.2"] = [("X", 6)]
    slam["cape.3"] = [("X", 8)]
    slam["plume"] = [("X", 14)]
    key(arm, 1, base)
    key(arm, 7, crouch)
    key(arm, 13, raise_)
    key(arm, 15, raise_)
    key(arm, 19, slam)
    key(arm, 26, slam)
    key(arm, 33, base)


def make_death(arm):
    base = stance()
    recoil = merge(stance(), {"hips": [V(0, 0.08, -0.02)], "spine": [("X", -16)], "chest": [("X", -8)], "head": [("X", 18)]})
    recoil["upper_arm.R"] = [("X", -10), ("Y", 45)]
    recoil["forearm.R"] = [("X", -30)]
    recoil["upper_arm.L"] = [("X", -10), ("Y", -40)]
    recoil["foot_ik.R"] = [V(-0.03, 0.10, 0)]
    kneel = merge(stance(), {"hips": [V(0, 0.10, -0.36)], "spine": [("X", 22)], "chest": [("X", 10)], "head": [("X", -20)]})
    kneel["foot_ik.L"] = [V(0.03, -0.18, 0)]
    kneel["foot_ik.R"] = [V(-0.03, 0.34, 0.04), ("X", 60)]
    kneel["upper_arm.R"] = [("X", 5), ("Y", 15)]
    kneel["forearm.R"] = [("X", -15)]
    kneel["upper_arm.L"] = [("X", -10), ("Y", -15)]
    kneel["forearm.L"] = [("X", -30)]
    fall = merge(kneel, {"root": [V(0.0, 0.30, 0.10), ("X", -80)], "hips": [V(0, 0.0, -0.10)], "spine": [("X", -14)], "head": [("X", 10), ("Z", -25)]})
    fall["foot_ik.R"] = [V(-0.06, 0.10, 0.0), ("X", 20)]
    fall["foot_ik.L"] = [V(0.04, -0.20, 0.0)]
    fall["upper_arm.R"] = [("X", -60), ("Y", 75)]
    fall["forearm.R"] = [("X", -10)]
    fall["upper_arm.L"] = [("X", -50), ("Y", -55)]
    fall["hand.L"] = [("X", 20)]
    key(arm, 1, base)
    key(arm, 5, recoil)
    key(arm, 13, kneel)
    key(arm, 16, kneel)
    key(arm, 24, fall)
    key(arm, 31, fall)


BUILDERS = {"idle": make_idle, "walk": make_walk, "attack": make_attack, "ult": make_ult, "death": make_death}


def build_actions(arm):
    actions = {}
    arm.animation_data_create()
    for name, fn in BUILDERS.items():
        arm.animation_data.action = None
        fn(arm)
        act = arm.animation_data.action
        act.name = name
        act.use_fake_user = True
        actions[name] = act
    return actions


def use_action(arm, act):
    arm.animation_data.action = act
    try:
        if act.slots and arm.animation_data.action_slot is None:
            arm.animation_data.action_slot = act.slots[0]
    except AttributeError:
        pass

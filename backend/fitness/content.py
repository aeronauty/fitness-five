"""Workout content: what each block of a plan contains, exercise by exercise, with an animated figure.

Files, one per thing, so several authors can add them without touching each other's:
- `content/segments/<segment>.json`: the design of one block (the `segment` on rules.Block).
- `content/exercises/<id>.json`: one exercise: cues, faults, easier and harder versions, animation.

The rule engine still decides what a block is worth (sets, contacts, minutes); a segment only fills it in.
`check_segment` holds a design to that, and `guide` scales it to the plan as offered (deloaded or shortened).

Animation: a 3-D skeleton, the body facing +x, y up, z to its right; lengths in body heights. A pose gives
joint angles in degrees; `points` turns it into 3-D positions, and `check_motion` holds a whole animation to
what a body can do. Seen from +z (the side view) a pose with no 3-D angles is exactly the old 2-D figure.
See CONTRIBUTING.md for rebuilding the app and browser resources.
"""
import json
from functools import cache, reduce
from math import cos, dist, radians, sin
from pathlib import Path

from .rules import Plan, lifts_in

ROOT = Path(__file__).parent / "content"

# Segment lengths, as a fraction of standing height (rounded from Winter's anthropometric tables).
TRUNK, NECK, HEAD_R = 0.30, 0.05, 0.065
UPPER_ARM, FOREARM = 0.186, 0.19          # forearm includes the hand
THIGH, SHIN = 0.245, 0.246
HEEL_DROP, HEEL_BACK, FOOT = 0.045, 0.03, 0.15
HIP_W, SHOULDER_W = 0.05, 0.13           # half the distance between the hip joints, and the shoulders

# Degrees of freedom, (low, high) in degrees; 0 is standing tall, arms by the sides, feet forward. Each limit is
# normal adult range of motion, AAOS (Greene & Heckman 1994) unless noted; signs and sources on the docs page.
_BODY = {
    "trunk": (-180, 180),        # orientation, not a joint: hip-to-shoulder lean from vertical; + forward
    "yaw": (-180, 180),          # orientation: the pelvis turned about the vertical; + towards its right (+z)
    "roll": (-180, 180),         # orientation: the pelvis tipped about its forward axis; + right side down
    "trunk_side": (-35, 35),     # thoracolumbar side-bend; + shoulders to the right
    "trunk_twist": (-45, 45),    # thoracolumbar rotation; + chest turns right
    "head": (-45, 45),           # cervical flexion; + chin down
}
_SIDED = {
    "hip": (-40, 150),           # thigh forward of the trunk line: hip 120/30 plus the lumbar spine's share
    "hip_abd": (-30, 45),        # thigh out to the side
    "hip_rot": (-45, 45),        # + external: with the knee bent, the foot swings in
    "knee": (0, 163),            # flexion; squatting, 157 +- 6 (Hemmerich 2006), mean + 1 SD
    "ankle": (-50, 44),          # dorsiflexion; loaded squat 38.5 +- 5.9 (Int J Exerc Sci 2018), mean + 1 SD
    "shoulder": (-60, 180),      # flexion: arm forward of the trunk line
    "shoulder_abd": (-40, 180),  # arm out to the side; - across the body
    "shoulder_rot": (-70, 90),   # + external: with the elbow bent, the hand swings out
    "elbow": (0, 150),           # flexion: forearm forward
}
JOINTS = _BODY | {f"{j}_{s}": lim for j, lim in _SIDED.items() for s in "lr"}
PLACEMENT = {"x", "z", "air", "hip_y", "hands_y", "pin"}
STATIC_PROPS = {"box", "bench", "step", "wall", "mat", "pullup_bar", "rack", "rower", "bike", "medball"}
HELD_AT = ("hands", "hand_l", "hand_r", "back")
HELD_PROPS = {"barbell", "dumbbell", "kettlebell", "medball", "plate", "band"}

# Every tolerance the motion checks use, in one place. Lengths are in body heights: HEIGHT_M turns metres into
# them for a nominal 1.75 m adult. A file that legitimately breaks a rule says so in `breaks`; nothing here moves.
HEIGHT_M = 1.75
TOL = {
    "planted": 0.02 / HEIGHT_M,     # a foot on the floor at two keyframes stays within this between them
    "floor": 0.02 / HEIGHT_M,       # nothing below the floor by more than this
    "clash": 0.015 / HEIGHT_M,      # limb capsules may press into each other this far (soft tissue), no more
    "bar": 0.05 / HEIGHT_M,         # a barbell over mid-foot, front to back
    "joint_speed": 1500.0,          # deg/s; maximal jumps peak near 1000 deg/s at the knee
    "point_speed": 10.0 / HEIGHT_M,  # body heights per second (10 m/s)
    "loop": 0.02 / HEIGHT_M,        # the last keyframe lands on the first
}
RULES = ("planted", "floor", "clash", "bar", "speed", "loop")
SAMPLE_HZ = 60

# Limb volumes for the clash check: (from, to, radius in body heights). A skeleton's flesh, roughly.
CAPSULES = {"trunk": ("hip", "shoulder", 0.06), "head": ("head", "head", HEAD_R)} | {
    f"{name}_{s}": (a.format(s=s), b.format(s=s), r) for s in "lr" for name, a, b, r in (
        ("thigh", "hip_{s}", "knee_{s}", 0.035), ("shin", "knee_{s}", "ankle_{s}", 0.028),
        ("foot", "heel_{s}", "toe_{s}", 0.02), ("upper_arm", "shoulder_{s}", "elbow_{s}", 0.025),
        ("forearm", "elbow_{s}", "hand_{s}", 0.022))}
# Pairs that meet at a joint, so they always touch there.
JOINED = {frozenset(p) for p in [("trunk", "head")] + [x for s in "lr" for x in (
    ("trunk", f"thigh_{s}"), ("trunk", f"upper_arm_{s}"), ("thigh_" + s, "shin_" + s), ("shin_" + s, "foot_" + s),
    ("upper_arm_" + s, "forearm_" + s), ("head", f"upper_arm_{s}"))]}


def _rot(axis: str, deg: float):
    """Right-handed rotation by `deg` about the x, y or z axis, as a 3x3 matrix (rows)."""
    c, s = cos(radians(deg)), sin(radians(deg))
    if axis == "x":
        return ((1.0, 0.0, 0.0), (0.0, c, -s), (0.0, s, c))
    if axis == "y":
        return ((c, 0.0, s), (0.0, 1.0, 0.0), (-s, 0.0, c))
    return ((c, -s, 0.0), (s, c, 0.0), (0.0, 0.0, 1.0))


def _mul(a, b):
    return tuple(tuple(a[i][0] * b[0][j] + a[i][1] * b[1][j] + a[i][2] * b[2][j] for j in range(3)) for i in range(3))


def _chain(m, *turns):
    """`m` followed by each (axis, degrees) turn, in the segment's own frame."""
    return reduce(lambda acc, t: _mul(acc, _rot(*t)), turns, m)


def _at(p, m, v):
    """The point `v` in the frame `m`, from `p`."""
    return tuple(p[i] + m[i][0] * v[0] + m[i][1] * v[1] + m[i][2] * v[2] for i in range(3))


def skeleton(pose: dict) -> dict[str, tuple[float, float, float]]:
    """Every joint for one pose in the body's own frame, the pelvis at the origin, before it is placed.

    Each segment's orientation is its parent's times its own turns: flexion about z, then abduction about the
    new x, then rotation about the segment's long axis (the ISB order)."""
    a = {j: float(pose.get(j, 0)) for j in JOINTS}
    pelvis = _chain(_rot("y", -a["yaw"]), ("z", -a["trunk"]), ("x", a["roll"]))
    chest = _chain(pelvis, ("x", a["trunk_side"]), ("y", -a["trunk_twist"]))
    o = (0.0, 0.0, 0.0)
    p = {"hip": o, "shoulder": _at(o, chest, (0, TRUNK, 0))}
    p["head"] = _at(p["shoulder"], _chain(chest, ("z", -a["head"])), (0, NECK + HEAD_R, 0))
    for s, side in (("l", -1), ("r", 1)):
        thigh = _chain(pelvis, ("z", a[f"hip_{s}"]), ("x", -side * a[f"hip_abd_{s}"]), ("y", -side * a[f"hip_rot_{s}"]))
        shin = _chain(thigh, ("z", -a[f"knee_{s}"]))
        foot = _chain(shin, ("z", a[f"ankle_{s}"]))
        p[f"hip_{s}"] = _at(o, pelvis, (0, 0, side * HIP_W))
        p[f"knee_{s}"] = _at(p[f"hip_{s}"], thigh, (0, -THIGH, 0))
        p[f"ankle_{s}"] = _at(p[f"knee_{s}"], shin, (0, -SHIN, 0))
        p[f"heel_{s}"] = _at(p[f"ankle_{s}"], foot, (-HEEL_BACK, -HEEL_DROP, 0))
        p[f"toe_{s}"] = _at(p[f"heel_{s}"], foot, (FOOT, 0, 0))
        upper = _chain(chest, ("z", a[f"shoulder_{s}"]), ("x", -side * a[f"shoulder_abd_{s}"]),
                       ("y", -side * a[f"shoulder_rot_{s}"]))
        p[f"shoulder_{s}"] = _at(p["shoulder"], chest, (0, 0, side * SHOULDER_W))
        p[f"elbow_{s}"] = _at(p[f"shoulder_{s}"], upper, (0, -UPPER_ARM, 0))
        p[f"hand_{s}"] = _at(p[f"elbow_{s}"], _chain(upper, ("z", a[f"elbow_{s}"])), (0, -FOREARM, 0))
    p["hands"] = tuple((u + v) / 2 for u, v in zip(p["hand_l"], p["hand_r"]))
    p["feet"] = tuple((u + v) / 2 for u, v in zip(p["ankle_l"], p["ankle_r"]))
    return p


REST_Z = {k: q[2] for k, q in skeleton({}).items()} | {"foot_l": -HIP_W, "foot_r": HIP_W}


def _anchor(sk: dict, pin: str):
    return sk[{"foot_r": "ankle_r", "foot_l": "ankle_l"}.get(pin, pin)]


def _repin(pose: dict, pin: str) -> dict:
    """The same placed pose with its `x` and `z` given for another pin, so a move can change pins smoothly."""
    if pose.get("pin", "foot_r") == pin:
        return pose
    sk, old = skeleton(pose), pose.get("pin", "foot_r")
    a, b = _anchor(sk, pin), _anchor(sk, old)
    return {**pose, "pin": pin, "x": float(pose.get("x", 0)) + a[0] - b[0],
            "z": float(pose.get("z", 0)) + REST_Z[old] - b[2] - REST_Z[pin] + a[2]}


def points(pose: dict) -> dict[str, tuple[float, float, float]]:
    """3-D positions of every joint for one pose, placed on the floor (y = 0) unless told otherwise.

    Placement keys: `pin` names the point held at x = `x` (default the right foot; `feet` is between the
    ankles, `hands` between the hands, or any joint's name), `z` moves the body sideways from where the pin
    has it standing, `air` lifts it off the floor, `hands_y` hangs it from the hands at that height, `hip_y`
    places the hip exactly. With no 3-D angles the pelvis stays at z = 0 whatever the pin."""
    sk = skeleton(pose)
    pin = pose.get("pin", "foot_r")
    anchor = _anchor(sk, pin)
    p = {k: q for k, q in sk.items() if k not in ("hands", "feet")}
    if "hip_y" in pose:
        dy = float(pose["hip_y"])
    elif "hands_y" in pose:
        dy = float(pose["hands_y"]) - sk["hands"][1]
    else:
        dy = -min(q[1] - (HEAD_R if k == "head" else 0) for k, q in p.items())
    d = (float(pose.get("x", 0)) - anchor[0], dy + float(pose.get("air", 0)),
         float(pose.get("z", 0)) + REST_Z[pin] - anchor[2])
    return {k: (q[0] + d[0], q[1] + d[1], q[2] + d[2]) for k, q in p.items()}


PINS = tuple(REST_Z)

def held(prop: dict, p: dict) -> tuple[float, float, float] | None:
    """Where a held prop sits: between the hands, in one hand, or across the upper back. None if static."""
    if prop.get("at") in ("hand_l", "hand_r"):
        return p[prop["at"]]
    if prop.get("at") == "hands":
        return tuple((u + v) / 2 for u, v in zip(p["hand_l"], p["hand_r"]))
    if prop.get("at") == "back":
        return p["shoulder"][0] - 0.03, p["shoulder"][1] - 0.02, p["shoulder"][2]
    return None


def ease(u: float) -> float:
    return u * u * (3 - 2 * u)


def pose_at(anim: dict, time: float) -> dict:
    """The pose `time` seconds into a looping animation, eased between keyframes.

    Each move eases from rest to rest between stops. A keyframe marked `"via": true` is passed through without
    stopping: the ease runs over the whole stretch between stops, and the pose follows the via keyframes in
    between by their times. With no via keyframes every keyframe is a stop."""
    frames = anim["keyframes"]
    time %= frames[-1]["t"] or 1
    stops = [k for k, f in enumerate(frames) if not f.get("via") or k in (0, len(frames) - 1)]
    s0 = max(k for k in stops if frames[k]["t"] <= time)
    s1 = min([k for k in stops if k > s0] or [s0])
    t0, t1 = frames[s0]["t"], frames[s1]["t"]
    te = t0 + ease((time - t0) / (t1 - t0)) * (t1 - t0) if t1 > t0 else t0
    i = max(k for k in range(s0, s1 + 1) if frames[k]["t"] <= te)
    a, b = frames[i], frames[min(i + 1, s1)]
    u = (te - a["t"]) / (b["t"] - a["t"]) if b["t"] > a["t"] else 0.0
    pa = a["pose"]
    pb = _repin(b["pose"], pa.get("pin", "foot_r"))  # the next keyframe, placed by this one's pin
    out = {"pin": pa["pin"]} if "pin" in pa else {}
    for k in (set(pa) | set(pb)) - {"pin"}:
        # A height pin missing on one side holds the other's value; joints, x, z and air default to 0.
        held_key = k in ("hip_y", "hands_y")
        va, vb = pa.get(k, pb.get(k) if held_key else 0), pb.get(k, pa.get(k) if held_key else 0)
        out[k] = va + (vb - va) * u
    return out


def props_at(anim: dict, time: float) -> list[dict]:
    """The props showing at `time`: the current keyframe's, if it sets them, else the animation's."""
    end = anim["keyframes"][-1]["t"]
    frame = [f for f in anim["keyframes"] if f["t"] <= (time % end if end else 0)][-1]
    return frame["props"] if frame.get("props") is not None else anim.get("props", [])


# ---- motion checks -------------------------------------------------------

def _seg_dist(p1, q1, p2, q2) -> float:
    """Shortest distance between segments p1-q1 and p2-q2 (Ericson, Real-Time Collision Detection, 5.1.9)."""
    sub = lambda u, v: (u[0] - v[0], u[1] - v[1], u[2] - v[2])
    dot = lambda u, v: u[0] * v[0] + u[1] * v[1] + u[2] * v[2]
    d1, d2, r = sub(q1, p1), sub(q2, p2), sub(p1, p2)
    a, e, f = dot(d1, d1), dot(d2, d2), dot(d2, r)
    clamp = lambda x: min(1.0, max(0.0, x))
    if a < 1e-12 and e < 1e-12:
        s = t = 0.0
    elif a < 1e-12:
        s, t = 0.0, clamp(f / e)
    else:
        c = dot(d1, r)
        if e < 1e-12:
            s, t = clamp(-c / a), 0.0
        else:
            b = dot(d1, d2)
            den = a * e - b * b
            s = clamp((b * f - c * e) / den) if den > 1e-12 else 0.0
            t = (b * s + f) / e
            if t < 0:
                s, t = clamp(-c / a), 0.0
            elif t > 1:
                s, t = clamp((b - c) / a), 1.0
    return dist(tuple(p1[i] + d1[i] * s for i in range(3)), tuple(p2[i] + d2[i] * t for i in range(3)))


def clashes(p: dict) -> list[tuple[str, str, float]]:
    """Pairs of limbs that press into each other further than TOL['clash'], with the depth in body heights."""
    names, out = list(CAPSULES), []
    for i, m in enumerate(names):
        for n in names[i + 1:]:
            if frozenset((m, n)) in JOINED:
                continue
            (a1, b1, r1), (a2, b2, r2) = CAPSULES[m], CAPSULES[n]
            depth = r1 + r2 - _seg_dist(p[a1], p[b1], p[a2], p[b2])
            if depth > TOL["clash"]:
                out.append((m, n, depth))
    return out


def _cm(x: float) -> str:
    return f"{x * HEIGHT_M * 100:.1f} cm"


def check_motion(anim: dict) -> list[str]:
    """What a body couldn't do in this animation, rule by rule (RULES), less what the file declares in `breaks`.

    Samples the loop at SAMPLE_HZ and at every keyframe, so nothing between keyframes escapes. Each rule
    reports its first failure only, with the time."""
    frames, end = anim["keyframes"], anim["keyframes"][-1]["t"]
    ts = sorted({round(i / SAMPLE_HZ, 6) for i in range(int(end * SAMPLE_HZ) + 1)} | {f["t"] for f in frames})
    poses = [pose_at(anim, t) for t in ts[:-1]] + [frames[-1]["pose"]]  # pose_at(end) wraps to the start
    pts = [points(q) for q in poses]
    found: dict[str, str] = {}

    def fail(rule, msg):
        found.setdefault(rule, msg)

    # floor: nothing below it
    for t, p in zip(ts, pts):
        k, y = min(((k, q[1] - (HEAD_R if k == "head" else 0)) for k, q in p.items()), key=lambda kv: kv[1])
        if y < -TOL["floor"]:
            fail("floor", f"t={t:g}s: {k} is {_cm(-y)} below the floor")
            break
    # planted: a foot point on the floor at two keyframes in a row stays put, on the floor, between them
    kf = [ts.index(f["t"]) for f in frames]
    for s in "lr":
        for part in ("heel", "toe"):
            k = f"{part}_{s}"
            for i0, i1 in zip(kf, kf[1:]):
                a, b = pts[i0][k], pts[i1][k]
                if a[1] > TOL["planted"] or b[1] > TOL["planted"]:
                    continue
                for j in range(i0, i1 + 1):
                    q = pts[j][k]
                    moved = dist((q[0], q[2]), (a[0], a[2]))
                    if moved > TOL["planted"] or abs(q[1]) > TOL["planted"]:
                        what = f"slides {_cm(moved)}" if moved > TOL["planted"] else f"{'sinks' if q[1] < 0 else 'lifts'} {_cm(abs(q[1]))}"
                        fail("planted", f"t={ts[j]:g}s: {k}, on the floor at {ts[i0]:g}s and {ts[i1]:g}s, {what}")
                        break
    # clash: limbs through limbs (every 4th sample: limbs move little in 1/15 s)
    for j in sorted(set(range(0, len(pts), 4)) | set(kf)):
        if c := clashes(pts[j]):
            m, n, depth = max(c, key=lambda x: x[2])
            fail("clash", f"t={ts[j]:g}s: {m} and {n} overlap by {_cm(depth)}")
            break
    # bar: a barbell held standing stays over mid-foot
    bars = [pr for f in [anim] + frames for pr in f.get("props") or [] if pr.get("kind") == "barbell" and pr.get("at")]
    if bars:
        for t, p in zip(ts, pts):
            bar = next((held(pr, p) for pr in props_at(anim, t) if pr.get("kind") == "barbell" and pr.get("at")), None)
            if bar is None or max(p[f"{x}_{s}"][1] for x in ("heel", "toe") for s in "lr") > TOL["planted"]:
                continue  # no bar now, or not standing on both feet (a jump, a lunge)
            mid = sum(p[f"{x}_{s}"][0] for x in ("heel", "toe") for s in "lr") / 4
            if abs(bar[0] - mid) > TOL["bar"]:
                fail("bar", f"t={t:g}s: bar {_cm(abs(bar[0] - mid))} {'in front of' if bar[0] > mid else 'behind'} mid-foot")
                break
    # speed: no joint or point moves impossibly fast between samples
    for j in range(1, len(pts)):
        dt = ts[j] - ts[j - 1]
        for k in JOINTS:
            w = abs(float(poses[j].get(k, 0)) - float(poses[j - 1].get(k, 0))) / dt
            if w > TOL["joint_speed"]:
                fail("speed", f"t={ts[j]:g}s: {k} turns at {w:.0f} deg/s")
        for k in pts[j]:
            v = dist(pts[j][k], pts[j - 1][k]) / dt
            if v > TOL["point_speed"]:
                fail("speed", f"t={ts[j]:g}s: {k} moves at {v * HEIGHT_M:.1f} m/s")
        if "speed" in found:
            break
    # loop: the last keyframe lands on the first
    a, b = pts[kf[0]], pts[kf[-1]]
    if (gap := max(dist(a[k], b[k]) for k in a)) > TOL["loop"]:
        fail("loop", f"last keyframe is {_cm(gap)} from the first")
    elif props_at(anim, 0) != (frames[-1]["props"] if frames[-1].get("props") is not None else anim.get("props", [])):
        fail("loop", "props at the last keyframe differ from the first")

    breaks = anim.get("breaks", {})
    errs = [f"{rule}: {msg}" for rule, msg in found.items() if rule not in breaks]
    errs += [f"breaks {rule!r} but that rule holds; remove it" for rule in breaks if rule in RULES and rule not in found]
    return errs


# ---- loading and checking ----------------------------------------------

@cache
def exercise(ex_id: str) -> dict:
    return json.loads((ROOT / "exercises" / f"{ex_id}.json").read_text())


@cache
def segment(seg: str) -> dict | None:
    path = ROOT / "segments" / f"{seg}.json"
    return json.loads(path.read_text()) if path.exists() else None


def check_animation(anim: dict) -> list[str]:
    errs = []
    frames = anim.get("keyframes", [])
    if len(frames) < 2:
        errs.append("needs at least 2 keyframes")
    ts = [f.get("t") for f in frames]
    if frames and (ts[0] != 0 or any(not isinstance(t, (int, float)) for t in ts)
                   or any(b <= a for a, b in zip(ts, ts[1:])) or ts[-1] > 30):
        errs.append("keyframe times must start at 0, rise strictly, and end by 30 s")
    if any(not isinstance(f.get("via", False), bool) for f in frames) or (frames and (frames[0].get("via")
                                                                                     or frames[-1].get("via"))):
        errs.append("via is true or absent, and the first and last keyframes are stops")
    cam = anim.get("camera", {})
    if not isinstance(cam, dict) or set(cam) - {"az", "el"} or not all(isinstance(v, (int, float)) for v in cam.values()):
        errs.append("camera is {az, el} in degrees")
    for i, f in enumerate(frames):
        for k, v in f.get("pose", {}).items():
            if k in JOINTS:
                lo, hi = JOINTS[k]
                if not isinstance(v, (int, float)) or not lo <= v <= hi:
                    errs.append(f"keyframe {i}: {k} = {v} outside {lo} to {hi}")
            elif k == "pin":
                if v not in PINS:
                    errs.append(f"keyframe {i}: pin {v!r} not one of {PINS}")
            elif k not in PLACEMENT:
                errs.append(f"keyframe {i}: unknown pose key {k!r}")
    breaks = anim.get("breaks", {})
    if not isinstance(breaks, dict) or any(r not in RULES or not isinstance(w, str) or not w.strip()
                                           for r, w in breaks.items()):
        errs.append(f"breaks must map rules {RULES} to the reason the move breaks them")
    for prop in anim.get("props", []) + [p for f in frames for p in f.get("props") or []]:
        kind = prop.get("kind")
        if prop.get("at") in HELD_AT:
            if kind not in HELD_PROPS:
                errs.append(f"{kind!r} can't be held; held props: {sorted(HELD_PROPS)}")
        elif kind not in STATIC_PROPS:
            errs.append(f"unknown prop {kind!r}; static props: {sorted(STATIC_PROPS)}")
    return errs


def check_exercise(ex_id: str) -> list[str]:
    ex = exercise(ex_id)
    errs = [f"missing {k}" for k in ("id", "name", "cues") if not ex.get(k)]
    if ex.get("id") != ex_id:
        errs.append(f"id {ex.get('id')!r} doesn't match the file name")
    if not 1 <= len(ex.get("cues", [])) <= 6:
        errs.append("1 to 6 cues")
    if ex.get("animation") is not None:
        errs += check_animation(ex["animation"])
        if not errs:
            errs += check_motion(ex["animation"])
    return errs


def counted(item: dict, unit: str) -> float:
    """What one item contributes to its block's amount, in the block's unit."""
    if unit == "sets":
        return item.get("sets", 0)
    if unit == "contacts":
        return item.get("sets", 1) * item.get("reps", 0) * item.get("contacts_per_rep", 1)
    return item.get("minutes", 0)


def check_segment(seg: str, plans: dict[str, Plan]) -> list[str]:
    """A design must fill every block that uses it exactly, and name exercises that exist.

    A strength block lists its lifts in the plan's order, with the plan's sets, so set logging and
    progression keep working."""
    d = segment(seg)
    errs = []
    if d.get("segment") != seg:
        errs.append(f"segment {d.get('segment')!r} doesn't match the file name")
    items = d.get("items", [])
    if not items:
        errs.append("no items")
    for it in items:
        if not (ROOT / "exercises" / f"{it.get('exercise')}.json").exists():
            errs.append(f"exercise {it.get('exercise')!r} has no file")
    for plan in plans.values():
        for b in plan.blocks:
            if b.segment != seg:
                continue
            total = sum(counted(it, b.unit) for it in items)
            if abs(total - b.amount) > 1e-6:
                errs.append(f"{plan.kind} {b.name}: items add up to {total:g} {b.unit}, the plan says {b.amount:g}")
            if b.unit == "sets":
                want = [(ex, n) for _, ex, n in lifts_in(plan)]
                got = [(exercise(it["exercise"]).get("library_id"), it.get("sets")) for it in items
                       if (ROOT / "exercises" / f"{it.get('exercise')}.json").exists()]
                if got != want:
                    errs.append(f"{plan.kind}: lifts and sets {got} should be {want} (library_id, sets), "
                                f"from the plan's detail and LIFT_IDS")
    return errs


# ---- serving -------------------------------------------------------------

# The exercise each cardio segment uses for a chosen activity; items may carry `notes_by_activity`.
SWAP = {
    "zone2": {"row": "rowing", "ride": "cycling", "run": "easy_run"},
    "long_easy": {"row": "rowing", "ride": "cycling", "run": "easy_run"},
    "intervals": {"row": "cardio_interval", "ride": "cycling", "run": "easy_run"},
    "warm_up": {"run": "easy_run"},
}
ACTIVITY_OF = {"rowing": "row", "cardio_interval": "row", "cycling": "ride", "easy_run": "run"}


def default_activity(plan: Plan) -> str | None:
    """The activity the designs use when none is chosen: the first cardio item's machine."""
    for b in plan.blocks:
        d = b.segment in SWAP and b.segment != "warm_up" and segment(b.segment)
        if d:
            return ACTIVITY_OF.get(d["items"][0]["exercise"])
    return None


def guide(plan: Plan, activity: str | None = None) -> list[dict | None]:
    """For each block of the plan, its design scaled to what the block holds today, or None if it has none.

    With `activity`, cardio items swap to that activity's exercise and notes.

    Minutes and contacts scale in proportion (whole sets, at least one); a strength block keeps the lifts
    still in the plan, with their sets."""
    out = []
    for b in plan.blocks:
        d = b.segment and segment(b.segment)
        if not d:
            out.append(None)
            continue
        items = d["items"]
        if b.unit == "sets":
            keep = {ex: n for _, ex, n in lifts_in(plan)}
            items = [dict(it, sets=keep[lib]) for it in items
                     if (lib := exercise(it["exercise"]).get("library_id")) in keep]
        else:
            full = sum(counted(it, b.unit) for it in items)
            f = b.amount / full if full else 1
            if b.unit == "contacts":  # rounded down, so a deload never gives more than the plan
                items = [dict(it, sets=max(1, int(it.get("sets", 1) * f))) for it in items]
            elif d.get("shrink") == "drop" and f < 1:  # intervals: whole reps go from the end
                left, kept = b.amount, []
                for it in items:
                    if left <= 0:
                        break
                    kept.append(dict(it, minutes=min(it.get("minutes", 0), left)))
                    left -= it.get("minutes", 0)
                items = kept
            else:
                items = [dict(it, minutes=round(it.get("minutes", 0) * f * 2) / 2) for it in items]
        if activity and (swap := SWAP.get(b.segment, {}).get(activity)):
            items = [dict(it, exercise=swap if it["exercise"] in ACTIVITY_OF or it["exercise"] == "easy_row_or_bike"
                          else it["exercise"], notes=it.get("notes_by_activity", {}).get(activity, it.get("notes")))
                     for it in items]
        out.append({**{k: v for k, v in d.items() if k not in ("items", "shrink")},
                    "items": [dict({k: v for k, v in it.items() if k != "notes_by_activity"},
                                   detail=exercise(it["exercise"])) for it in items]})
    return out

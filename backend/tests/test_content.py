"""Every workout design and exercise file must pass these; they run over whatever files exist."""
import json
import shutil
import subprocess
from pathlib import Path

import pytest

from fitness import content
from fitness.rules import KITS, PLANS, deloaded, fit, with_kit

EXERCISES = sorted(p.stem for p in (content.ROOT / "exercises").glob("*.json"))
SEGMENTS = sorted(p.stem for p in (content.ROOT / "segments").glob("*.json"))
# Every plan as offered with each kit, so the away designs are held to the same amounts (S25).
ALL_PLANS = {f"{k}@{kit}": with_kit(p, kit) for k, p in PLANS.items() for kit in KITS}
USED = {b.segment for p in ALL_PLANS.values() for b in p.blocks}


@pytest.mark.parametrize("ex", EXERCISES)
def test_exercise_file(ex):
    assert content.check_exercise(ex) == []


@pytest.mark.parametrize("seg", SEGMENTS)
def test_segment_file(seg):
    assert seg in USED, f"no block uses segment {seg!r}; segments in use: {sorted(USED)}"
    assert content.check_segment(seg, ALL_PLANS) == []


def _points_2d(pose):
    """The side-view model as it was before the 3-D skeleton, kept to prove old poses still draw the same."""
    from math import cos, radians, sin
    a = {j: float(pose.get(j, 0)) for j in content.JOINTS}
    add = lambda p, l, phi: (p[0] + l * sin(radians(phi)), p[1] - l * cos(radians(phi)))
    t, p = a["trunk"], {"hip": (0.0, 0.0)}
    p["shoulder"] = add(p["hip"], content.TRUNK, 180 - t)
    p["head"] = add(p["shoulder"], content.NECK + content.HEAD_R, 180 - t - a["head"])
    for s in "lr":
        th = -t + a[f"hip_{s}"]
        sh = th - a[f"knee_{s}"]
        ft = sh + 90 + a[f"ankle_{s}"]
        p[f"knee_{s}"] = add(p["hip"], content.THIGH, th)
        p[f"ankle_{s}"] = add(p[f"knee_{s}"], content.SHIN, sh)
        p[f"heel_{s}"] = add(add(p[f"ankle_{s}"], content.HEEL_DROP, ft - 90), -content.HEEL_BACK, ft)
        p[f"toe_{s}"] = add(p[f"heel_{s}"], content.FOOT, ft)
        up = -t + a[f"shoulder_{s}"]
        p[f"elbow_{s}"] = add(p["shoulder"], content.UPPER_ARM, up)
        p[f"hand_{s}"] = add(p[f"elbow_{s}"], content.FOREARM, up + a[f"elbow_{s}"])
    pin = pose.get("pin", "foot_r")
    px = {"foot_r": p["ankle_r"][0], "foot_l": p["ankle_l"][0], "hip": 0.0,
          "hands": (p["hand_l"][0] + p["hand_r"][0]) / 2}[pin]
    if "hip_y" in pose:
        dy = float(pose["hip_y"])
    elif "hands_y" in pose:
        dy = float(pose["hands_y"]) - (p["hand_l"][1] + p["hand_r"][1]) / 2
    else:
        dy = -min(y - (content.HEAD_R if k == "head" else 0) for k, (x, y) in p.items())
    dx, dy = float(pose.get("x", 0)) - px, dy + float(pose.get("air", 0))
    return {k: (x + dx, y + dy) for k, (x, y) in p.items()}


def test_side_view_poses_draw_as_they_did_in_2d():
    """Seen from the side, a pose with no 3-D angles is exactly the old figure: every 2-D keyframe ever written."""
    # Keep the 2-D reference poses in the release so source archives and
    # shallow clones have the same coverage as a development checkout.
    samples = json.loads(Path(__file__).with_name("poses_2d.json").read_text())
    n = 0
    for name, frames in samples.items():
        for f in frames:
            if f["pose"].get("pin", "foot_r") not in ("foot_r", "foot_l", "hip", "hands"):
                continue
            new, ref = content.points(f["pose"]), _points_2d(f["pose"])
            for k, (x, y) in ref.items():
                assert new[k][:2] == pytest.approx((x, y), abs=1e-12), (name, f["t"], k)
            n += 1
    assert n > 250


def test_standing_pose_is_upright_on_the_floor():
    p = content.points({})
    assert p["heel_r"][1] == pytest.approx(0) and p["toe_r"][1] == pytest.approx(0)
    assert p["head"][1] == pytest.approx(content.THIGH + content.SHIN + content.HEEL_DROP + content.TRUNK
                                         + content.NECK + content.HEAD_R)
    assert p["hand_r"][0] == pytest.approx(0) and p["toe_r"][0] > p["heel_r"][0]   # faces +x


def test_signs_match_the_docs():
    assert content.points({"shoulder_r": 90})["hand_r"][0] > 0.3                    # arm forward
    assert content.points({"hip_r": 90, "pin": "hip"})["knee_r"][0] > 0.2            # thigh forward
    assert content.points({"knee_r": 90, "pin": "hip", "hip_y": 1})["ankle_r"][0] < -0.2   # shin back
    assert content.points({"trunk": 90, "pin": "hip", "hip_y": 1})["shoulder"][0] > 0.25  # leaning forward
    hang = content.points({"shoulder_l": 180, "shoulder_r": 180, "hands_y": 2.2, "pin": "hands"})
    assert hang["hand_r"][1] == pytest.approx(2.2) and hang["toe_r"][1] > 0          # hanging off the floor


def test_3d_signs_match_the_docs():
    """z is the body's right (the near side in the side view); each new angle moves the way the docs say."""
    P = lambda **k: content.points({"pin": "hip", "hip_y": 1, **k})
    assert P()["hand_r"][2] > 0 > P()["hand_l"][2] and P()["knee_r"][2] == pytest.approx(content.HIP_W)
    assert P(shoulder_abd_r=90)["hand_r"][2] > 0.4 and P(shoulder_abd_l=90)["hand_l"][2] < -0.4   # arms out
    assert P(hip_abd_r=30)["ankle_r"][2] > 0.2 and P(hip_abd_l=30)["ankle_l"][2] < -0.2          # legs out
    assert P(hip_abd_r=-20)["ankle_r"][2] < 0                                                   # across
    bent = dict(hip_r=90, knee_r=90, hip_l=90, knee_l=90)
    assert P(**bent, hip_rot_r=30)["ankle_r"][2] < P(**bent)["ankle_r"][2]                     # external: foot in
    assert P(**bent, hip_rot_l=30)["ankle_l"][2] > P(**bent)["ankle_l"][2]
    elbow = dict(elbow_r=90, elbow_l=90)
    assert P(**elbow, shoulder_rot_r=45)["hand_r"][2] > P(**elbow)["hand_r"][2]                # external: hand out
    assert P(trunk_side=20)["shoulder"][2] > 0.05                                               # bends right
    assert P(trunk_twist=30)["shoulder_r"][0] < 0 < P(trunk_twist=30)["shoulder_l"][0]          # chest turns right
    assert P(roll=90)["head"][2] > 0.3 and abs(P(roll=90)["head"][1] - 1) < 0.01                     # lying on the right side
    yawed = P(yaw=90)
    assert yawed["toe_r"][2] > yawed["heel_r"][2] + 0.1 and abs(yawed["toe_r"][0] - yawed["heel_r"][0]) < 1e-9
    for k, q in P(hip_r=50, knee_r=70, hip_abd_r=20, hip_rot_r=-30, trunk_twist=25, yaw=40).items():
        assert len(q) == 3                                                                      # bone lengths below
    q = P(hip_r=50, knee_r=70, hip_abd_r=20, hip_rot_r=-30, trunk_side=10, yaw=40, shoulder_abd_r=60, elbow_r=40)
    from math import dist
    for a, b, length in [("hip_r", "knee_r", content.THIGH), ("knee_r", "ankle_r", content.SHIN),
                         ("shoulder_r", "elbow_r", content.UPPER_ARM), ("elbow_r", "hand_r", content.FOREARM),
                         ("hip", "shoulder", content.TRUNK), ("heel_r", "toe_r", content.FOOT)]:
        assert dist(q[a], q[b]) == pytest.approx(length)


def _anim(*poses, dt=1.0, **extra):
    return {"keyframes": [{"t": i * dt, "pose": p} for i, p in enumerate(poses)], **extra}


def test_each_motion_rule_catches_its_fault():
    stand, squat = {}, {"trunk": 40, "hip_l": 115, "hip_r": 115, "knee_l": 120, "knee_r": 120, "ankle_l": 44,
                        "ankle_r": 44}
    assert content.check_motion(_anim(stand, squat, stand)) == []
    rule = lambda anim: {e.split(":")[0] for e in content.check_motion(anim)}
    assert rule(_anim(stand, {"x": 0.1}, stand)) == {"planted"}                        # feet skate
    assert rule(_anim({"pin": "hip", "hip_y": 0.4}, {"pin": "hip", "hip_y": 0.4})) == {"floor", "planted"}  # sunk
    assert rule(_anim(stand, {"x": 0.5}, dt=0.05)) >= {"speed"}                       # a teleport
    assert "loop" in rule(_anim(stand, squat))
    crossed = {"hip_abd_l": -25, "hip_abd_r": -25}                                    # legs through each other
    assert rule(_anim(crossed, crossed)) == {"clash"}
    bar = {"props": [{"kind": "barbell", "at": "hands"}]}
    lockout = {"trunk": 3, "ankle_l": 3, "ankle_r": 3}                                # weight over mid-foot
    assert rule(_anim(lockout, lockout, **bar)) == set()
    reach = {"shoulder_l": 60, "shoulder_r": 60}
    assert rule(_anim(reach, reach, **bar)) == {"bar"}                                # held out in front
    assert content.check_motion(_anim(reach, reach, breaks={"bar": "a front raise"}, **bar)) == []
    assert content.check_motion(_anim(lockout, lockout, breaks={"bar": "not true"}, **bar)) == [
        "breaks 'bar' but that rule holds; remove it"]


def test_via_keyframes_pass_through_without_stopping():
    stop = {"keyframes": [{"t": 0, "pose": {"knee_r": 0}}, {"t": 1, "pose": {"knee_r": 50}}, {"t": 2, "pose": {"knee_r": 100}}]}
    via = {"keyframes": [dict(f, via=True) if f["t"] == 1 else f for f in stop["keyframes"]]}
    speed = lambda a, t: (content.pose_at(a, t + 1e-3)["knee_r"] - content.pose_at(a, t - 1e-3)["knee_r"]) / 2e-3
    assert abs(speed(stop, 1)) < 1 and speed(via, 1) > 50                     # a stop rests; a via keeps moving
    assert content.pose_at(via, 1)["knee_r"] == pytest.approx(50)             # and still passes through its pose
    assert content.pose_at(via, 0.5)["knee_r"] < 25                           # eased from the stop before it


def test_changing_pin_between_keyframes_does_not_jump():
    a = {"keyframes": [{"t": 0, "pose": {}}, {"t": 1, "pose": {"pin": "hip", "x": 0.3}}, {"t": 2, "pose": {}}]}
    end = content.points(content.pose_at(a, 0.9999))
    assert end["hip"][0] == pytest.approx(content.points(a["keyframes"][1]["pose"])["hip"][0], abs=1e-3)


def test_pose_at_eases_between_keyframes_and_loops():
    anim = {"keyframes": [{"t": 0, "pose": {"knee_r": 0}}, {"t": 2, "pose": {"knee_r": 100}}]}
    assert content.pose_at(anim, 1)["knee_r"] == pytest.approx(50)
    assert content.pose_at(anim, 0.5)["knee_r"] < 25                                 # eased, not linear
    assert content.pose_at(anim, 2.5)["knee_r"] == pytest.approx(content.pose_at(anim, 0.5)["knee_r"])


def test_check_catches_bad_files():
    assert content.check_animation({"keyframes": [{"t": 0, "pose": {"knee_r": 200, "elbow": 5}}]}) == [
        "needs at least 2 keyframes", "keyframe 0: knee_r = 200 outside 0 to 163",
        "keyframe 0: unknown pose key 'elbow'"]


def test_guide_scales_to_the_plan_as_offered(tmp_path, monkeypatch):
    """Uses throwaway files, so it holds whatever designs exist."""
    (tmp_path / "exercises").mkdir()
    (tmp_path / "segments").mkdir()
    for ex, lib in [("box_jump", None), ("squat", "Barbell_Squat"), ("bench", "Barbell_Bench_Press_-_Medium_Grip"),
                    ("row", "Bent_Over_Barbell_Row"), ("flow", None)]:
        (tmp_path / "exercises" / f"{ex}.json").write_text(f'{{"id": "{ex}", "name": "{ex}", "cues": ["x"], '
                                                           f'"library_id": {"null" if lib is None else repr(lib).replace(chr(39), chr(34))}}}')
    (tmp_path / "segments" / "power_a.json").write_text(
        '{"segment": "power_a", "items": [{"exercise": "box_jump", "sets": 5, "reps": 5}, '
        '{"exercise": "box_jump", "sets": 5, "reps": 5}]}')
    (tmp_path / "segments" / "strength_a.json").write_text(
        '{"segment": "strength_a", "items": [{"exercise": "squat", "sets": 5}, {"exercise": "bench", "sets": 5}, '
        '{"exercise": "row", "sets": 5}]}')
    (tmp_path / "segments" / "mobility_flow.json").write_text(
        '{"segment": "mobility_flow", "items": [{"exercise": "flow", "minutes": 20}, {"exercise": "flow", "minutes": 10}]}')
    monkeypatch.setattr(content, "ROOT", tmp_path)
    content.exercise.cache_clear(); content.segment.cache_clear()
    try:
        for seg in ("power_a", "strength_a", "mobility_flow"):
            assert content.check_segment(seg, ALL_PLANS) == []
        g = content.guide(deloaded(PLANS["power_strength_a"]))
        assert g[0] is None and g[3] is None                                  # no warm-up or cool-down design
        assert [it["sets"] for it in g[1]["items"]] == [2, 2]                 # 50 contacts -> 25
        assert [it["sets"] for it in g[2]["items"]] == [3, 2, 2]              # 15 sets -> 7, by lifts_in
        g = content.guide(fit(PLANS["power_strength_a"], 45))                 # time for the squat only
        assert [it["exercise"] for it in g[2]["items"]] == ["squat"]
        g = content.guide(fit(PLANS["mobility_30"], 20))                      # 15 min of flow left
        assert [it["minutes"] for it in g[0]["items"]] == [10, 5]
        assert g[0]["items"][0]["detail"]["name"] == "flow"
    finally:
        content.exercise.cache_clear(); content.segment.cache_clear()


def test_short_intervals_drop_whole_reps():
    g = content.guide(fit(PLANS["intervals"], 45))   # 20 min of intervals: four reps
    items = g[[b.segment for b in fit(PLANS["intervals"], 45).blocks].index("intervals")]["items"]
    assert sum(it["minutes"] for it in items) == 20 and [it["minutes"] for it in items] == [3, 2] * 4


def test_deload_never_gives_more_contacts_than_the_plan():
    for kind in ("power_strength_a", "power_strength_b"):
        plan = deloaded(PLANS[kind])
        for b, g in zip(plan.blocks, content.guide(plan)):
            if b.unit == "contacts" and g:
                assert sum(content.counted(it, "contacts") for it in g["items"]) <= b.amount


@pytest.mark.skipif(not shutil.which("swiftc"), reason="needs swiftc (macOS)")
def test_swift_port_matches_python(tmp_path):
    """The app's Figure.swift and content.py give the same points, to 1e-9 body heights, for every exercise."""
    ios = content.ROOT.parents[2] / "ios"
    exe = tmp_path / "parity"
    subprocess.run(["swiftc", "-O", str(ios / "Fitness/Figure.swift"), str(ios / "FigureParity/main.swift"),
                    "-o", str(exe)], check=True)
    cases = []
    for ex in EXERCISES:
        anim = content.exercise(ex).get("animation")
        if anim:
            end = anim["keyframes"][-1]["t"]
            cases.append({"animation": anim, "times": [end * i / 40 + 0.013 for i in range(40)]})
    got = json.loads(subprocess.run([str(exe)], input=json.dumps(cases), capture_output=True, text=True,
                                    check=True).stdout)
    for c, frames in zip(cases, got):
        for t, swift in zip(c["times"], frames):
            pose, p = content.pose_at(c["animation"], t), None
            p = content.points(pose)
            for i, prop in enumerate(content.props_at(c["animation"], t)):
                if (h := content.held(prop, p)) is not None:
                    p[f"prop{i}"] = h
            assert set(swift) == set(p)
            for k, q in p.items():
                assert swift[k] == pytest.approx(q, abs=1e-9), (t, k)


@pytest.mark.skipif(not shutil.which("node"), reason="needs node")
def test_docs_widget_matches_python():
    """docs-site/src/components/figure3d.js draws the same points, from the same limits, as content.py."""
    src = content.ROOT.parents[2] / "docs-site/src/components/figure3d.js"
    poses = [{}, {"trunk": 40, "hip_l": 115, "hip_r": 115, "knee_l": 119, "knee_r": 119, "ankle_l": 44, "ankle_r": 44},
             {"roll": 70, "yaw": 30, "trunk_side": -20, "trunk_twist": 25, "hip_abd_r": 30, "hip_rot_l": -40,
              "shoulder_abd_l": 120, "shoulder_rot_r": 60, "elbow_r": 90, "head": 20}]
    js = (f"import {{points, LIMITS}} from '{src.as_uri()}';"
          f"console.log(JSON.stringify({{p: {json.dumps(poses)}.map(points), limits: LIMITS}}))")
    out = json.loads(subprocess.run(["node", "--input-type=module", "-e", js], capture_output=True, text=True,
                                    check=True).stdout)
    for pose, got in zip(poses, out["p"]):
        for k, q in content.points(pose).items():
            assert got[k] == pytest.approx(q, abs=1e-12), (pose, k)
    for k, lim in out["limits"].items():
        assert tuple(lim) == content.JOINTS.get(k, content.JOINTS.get(f"{k}_r")), k

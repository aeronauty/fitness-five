// content.points in JavaScript, for the docs widget: a port of backend/fitness/content.py `skeleton` and `points`.
// Plain JS (no JSX), so backend/tests/test_content.py can run it under node and check it against Python.

export const L = {trunk: 0.30, neck: 0.05, headR: 0.065, upper: 0.186, fore: 0.19, thigh: 0.245, shin: 0.246,
  drop: 0.045, back: 0.03, foot: 0.15, hipW: 0.05, shoulderW: 0.13};

// The joint limits the widget's sliders use; the test holds them equal to content.JOINTS.
export const LIMITS = {trunk: [-180, 180], yaw: [-180, 180], roll: [-180, 180], trunk_side: [-35, 35],
  trunk_twist: [-45, 45], head: [-45, 45], hip: [-40, 150], hip_abd: [-30, 45], hip_rot: [-45, 45], knee: [0, 163],
  ankle: [-50, 44], shoulder: [-60, 180], shoulder_abd: [-40, 180], shoulder_rot: [-70, 90], elbow: [0, 150]};

function rot(axis, deg) {
  const r = deg * (Math.PI / 180), c = Math.cos(r), s = Math.sin(r);
  if (axis === 'x') return [[1, 0, 0], [0, c, -s], [0, s, c]];
  if (axis === 'y') return [[c, 0, s], [0, 1, 0], [-s, 0, c]];
  return [[c, -s, 0], [s, c, 0], [0, 0, 1]];
}
const mul = (a, b) => a.map((row, i) => [0, 1, 2].map(j => a[i][0] * b[0][j] + a[i][1] * b[1][j] + a[i][2] * b[2][j]));
const chain = (m, ...turns) => turns.reduce((acc, [axis, deg]) => mul(acc, rot(axis, deg)), m);
const at = (p, m, v) => [0, 1, 2].map(i => p[i] + m[i][0] * v[0] + m[i][1] * v[1] + m[i][2] * v[2]);

export function skeleton(pose) {
  const a = k => Number(pose[k] || 0);
  const pelvis = chain(rot('y', -a('yaw')), ['z', -a('trunk')], ['x', a('roll')]);
  const chest = chain(pelvis, ['x', a('trunk_side')], ['y', -a('trunk_twist')]);
  const o = [0, 0, 0], p = {hip: o, shoulder: at(o, chest, [0, L.trunk, 0])};
  p.head = at(p.shoulder, chain(chest, ['z', -a('head')]), [0, L.neck + L.headR, 0]);
  for (const [s, side] of [['l', -1], ['r', 1]]) {
    const thigh = chain(pelvis, ['z', a(`hip_${s}`)], ['x', -side * a(`hip_abd_${s}`)], ['y', -side * a(`hip_rot_${s}`)]);
    const shin = chain(thigh, ['z', -a(`knee_${s}`)]), foot = chain(shin, ['z', a(`ankle_${s}`)]);
    p[`hip_${s}`] = at(o, pelvis, [0, 0, side * L.hipW]);
    p[`knee_${s}`] = at(p[`hip_${s}`], thigh, [0, -L.thigh, 0]);
    p[`ankle_${s}`] = at(p[`knee_${s}`], shin, [0, -L.shin, 0]);
    p[`heel_${s}`] = at(p[`ankle_${s}`], foot, [-L.back, -L.drop, 0]);
    p[`toe_${s}`] = at(p[`heel_${s}`], foot, [L.foot, 0, 0]);
    const upper = chain(chest, ['z', a(`shoulder_${s}`)], ['x', -side * a(`shoulder_abd_${s}`)], ['y', -side * a(`shoulder_rot_${s}`)]);
    p[`shoulder_${s}`] = at(p.shoulder, chest, [0, 0, side * L.shoulderW]);
    p[`elbow_${s}`] = at(p[`shoulder_${s}`], upper, [0, -L.upper, 0]);
    p[`hand_${s}`] = at(p[`elbow_${s}`], chain(upper, ['z', a(`elbow_${s}`)]), [0, -L.fore, 0]);
  }
  return p;
}

// Placed on the floor with the right foot at x = 0, as content.points does with no placement keys.
export function points(pose) {
  const p = skeleton(pose), restZ = L.hipW;
  const dy = -Math.min(...Object.entries(p).map(([k, v]) => v[1] - (k === 'head' ? L.headR : 0)));
  const d = [-p.ankle_r[0], dy, restZ - p.ankle_r[2]];
  return Object.fromEntries(Object.entries(p).map(([k, v]) => [k, [v[0] + d[0], v[1] + d[1], v[2] + d[2]]]));
}

// Screen right, screen up and towards-the-viewer for a camera `az` degrees round from the side view, `el` up.
export function camera(az, el) {
  const a = az * Math.PI / 180, e = el * Math.PI / 180;
  return [[Math.cos(a), 0, -Math.sin(a)], [-Math.sin(e) * Math.sin(a), Math.cos(e), -Math.sin(e) * Math.cos(a)],
    [Math.sin(a) * Math.cos(e), Math.sin(e), Math.cos(a) * Math.cos(e)]];
}

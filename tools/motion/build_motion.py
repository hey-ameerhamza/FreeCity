"""Turns CMU motion-capture BVH files into compact pose clips for the game.

python build_motion.py <folder with .bvh files> <out.json>

Each clip stores, per frame, the model-space rotation of every tracked joint
relative to the capture's T-pose, plus the hip height. Gaits are cut to one
exact cycle starting at left heel strike, turned to face +Z, and loop-closed.
"""
import json, math, sys

SRC, OUT = sys.argv[1], sys.argv[2]
JOINTS = {"pelvis": "Hips", "spine_01": "LowerBack", "spine_02": "Spine", "spine_03": "Spine1", "neck_01": "Neck1", "head": "Head",
          "clavicle_l": "LeftShoulder", "upperarm_l": "LeftArm", "lowerarm_l": "LeftForeArm", "hand_l": "LeftHand",
          "clavicle_r": "RightShoulder", "upperarm_r": "RightArm", "lowerarm_r": "RightForeArm", "hand_r": "RightHand",
          "thigh_l": "LeftUpLeg", "calf_l": "LeftLeg", "foot_l": "LeftFoot", "ball_l": "LeftToeBase",
          "thigh_r": "RightUpLeg", "calf_r": "RightLeg", "foot_r": "RightFoot", "ball_r": "RightToeBase"}
NEXT = {"upperarm": "ForeArm", "lowerarm": "Hand", "hand": "HandIndex1", "thigh": "Leg", "calf": "Foot", "foot": "ToeBase"}


def qmul(a, b):
    ax, ay, az, aw = a; bx, by, bz, bw = b
    return (aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx, aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz)


def qaxis(axis, deg):
    h = math.radians(deg) / 2; s = math.sin(h)
    return (s * (axis == "X"), s * (axis == "Y"), s * (axis == "Z"), math.cos(h))


def rot(q, v):
    x, y, z, w = q; vx, vy, vz = v
    tx, ty, tz = 2 * (y * vz - z * vy), 2 * (z * vx - x * vz), 2 * (x * vy - y * vx)
    return (vx + w * tx + y * tz - z * ty, vy + w * ty + z * tx - x * tz, vz + w * tz + x * ty - y * tx)


def slerp(a, b, t):
    d = sum(i * j for i, j in zip(a, b))
    if d < 0: b, d = tuple(-i for i in b), -d
    if d > .9995: r = [i + (j - i) * t for i, j in zip(a, b)]
    else:
        th = math.acos(d); s = math.sin(th); r = [(i * math.sin((1 - t) * th) + j * math.sin(t * th)) / s for i, j in zip(a, b)]
    n = math.sqrt(sum(i * i for i in r)); return tuple(i / n for i in r)


class Bvh:
    def __init__(self, path):
        tok = open(path).read().split(); i = 0; stack = []; self.j = []; name = None
        while tok[i] != "MOTION":
            t = tok[i]
            if t in ("ROOT", "JOINT"): self.j.append({"n": tok[i + 1], "p": stack[-1] if stack else -1, "o": None, "c": []}); stack.append(len(self.j) - 1); i += 2
            elif t == "End": stack.append(-2); i += 2
            elif t == "OFFSET":
                if stack[-1] >= 0: self.j[stack[-1]]["o"] = tuple(float(x) for x in tok[i + 1:i + 4])
                i += 4
            elif t == "CHANNELS": k = int(tok[i + 1]); self.j[stack[-1]]["c"] = tok[i + 2:i + 2 + k]; i += 2 + k
            elif t == "}": stack.pop(); i += 1
            else: i += 1
        self.n = int(tok[i + 2]); self.dt = float(tok[i + 5]); v = list(map(float, tok[i + 6:])); w = sum(len(j["c"]) for j in self.j)
        self.rows = [v[k * w:(k + 1) * w] for k in range(self.n)]
        self.ix = {j["n"]: k for k, j in enumerate(self.j)}

    def pose(self, f):
        """global rotations and positions"""
        r = self.rows[f]; c = 0; G, P = [], []
        for j in self.j:
            off = list(j["o"]); q = (0, 0, 0, 1)
            for ch in j["c"]:
                if ch.endswith("position"): off["XYZ".index(ch[0])] = r[c]
                else: q = qmul(q, qaxis(ch[0], r[c]))
                c += 1
            if j["p"] < 0: G.append(q); P.append(tuple(off))
            else:
                g = G[j["p"]]; d = rot(g, off); p = P[j["p"]]
                G.append(qmul(g, q)); P.append(tuple(a + b for a, b in zip(p, d)))
        return G, P


def rest_dirs(b):
    out = {}
    for k in JOINTS:
        base = k.split("_")[0]
        if base in NEXT:
            side = "Left" if k.endswith("_l") else "Right"
            o = b.j[b.ix[side + NEXT[base]]]["o"]; n = math.sqrt(sum(x * x for x in o)); out[k] = [round(x / n, 4) for x in o]
    return out


def leg(b): return sum(math.sqrt(sum(x * x for x in b.j[b.ix[n]]["o"])) for n in ("LeftLeg", "LeftFoot"))


def sample(poses, f):
    a = int(f); a1 = min(a + 1, len(poses) - 1); t = f - a
    return {k: slerp(poses[a][k], poses[a1][k], t) for k in poses[0]}


def convert(b, f0, f1, n, loop, fwd=None, travel=True):
    P0, P1 = b.pose(f0)[1][0], b.pose(f1)[1][0]
    if fwd is None: fwd = math.atan2(P1[0] - P0[0], P1[2] - P0[2])
    turn = qaxis("Y", -math.degrees(fwd)); L = leg(b); poses, ys, sw = [], [], []; cx = sum(b.pose(f)[1][0][0] for f in range(f0, f1 + 1, 4)) / len(range(f0, f1 + 1, 4)); cz = sum(b.pose(f)[1][0][2] for f in range(f0, f1 + 1, 4)) / len(range(f0, f1 + 1, 4))
    for f in range(f0, f1 + 1):
        G, P = b.pose(f); poses.append({k: qmul(turn, G[b.ix[v]]) for k, v in JOINTS.items()}); ys.append(P[0][1] / L); u = (f - f0) / (f1 - f0); u = u if travel else 0; o = (P0[0] + (P1[0] - P0[0]) * u, P0[2] + (P1[2] - P0[2]) * u) if travel else (cx, cz); sw.append(rot(turn, ((P[0][0] - o[0]) / L, 0, (P[0][2] - o[1]) / L)))
    last = f1 - f0; keys = []; hips = []; sway = []
    for i in range(n):
        f = last * i / (n if loop else n - 1); q = sample(poses, f); a = int(f); y = ys[a] + (ys[min(a + 1, last)] - ys[a]) * (f - a)
        keys.append(q); hips.append(y); sway += [round(sw[a][0], 4), round(sw[a][2], 4)]
    if loop:  # spread the end-to-start mismatch over the last quarter
        for i in range(n):
            u = max(0, (i / n - .75) / .25); u = u * u * (3 - 2 * u) * .5
            if u: 
                v = last * (i / n - 1.0)
                g = b.pose(max(0, min(b.n - 1, round(f0 + v))))[0]
                keys[i] = {k: slerp(keys[i][k], qmul(turn, g[b.ix[JOINTS[k]]]), u) for k in JOINTS}
    dist = math.hypot(P1[0] - P0[0], P1[2] - P0[2]) / L
    return {"frames": n, "seconds": round(last * b.dt, 4), "stride": round(dist, 4), "hips": [round(y, 4) for y in hips], "sway": sway,
            "rot": {k: [round(x, 4) for q in keys for x in q[k]] for k in JOINTS}}


def mirror(q):
    """swap left and right"""
    sw = lambda k: k[:-1] + {"l": "r", "r": "l"}[k[-1]] if k[-2:] in ("_l", "_r") else k
    return {sw(k): (v[0], -v[1], -v[2], v[3]) for k, v in q.items()}


def half_cycle(b, f0, f1, n, left_first):
    """One step plus its mirror image. Used for takes too short for a full stride."""
    fa, fb = 0, b.n - 1; A, B = b.pose(fa)[1][0], b.pose(fb)[1][0]; fwd = math.atan2(B[0] - A[0], B[2] - A[2])
    a = convert(b, f0, f1, n // 2, False, fwd); h = n // 2
    get = lambda i: {k: tuple(a["rot"][k][i * 4:i * 4 + 4]) for k in JOINTS}
    one = [get(i) for i in range(h)]; end = mirror(b_pose(b, f1, fwd)); 
    for i in range(h):  # make the step end exactly where its mirror begins
        u = i / h; e = {k: slerp(one[0][k], end[k], 0) for k in JOINTS}
        one[i] = {k: slerp(one[i][k], qmul(one[i][k], qmul(conj(end[k]), e[k])), u * .5) if u > 0 else slerp(e[k], end[k], .5) for k in JOINTS}
    two = [mirror(q) for q in one]; keys = one + two if left_first else two + one; hp = a["hips"]
    return {"frames": 2 * h, "seconds": round(2 * (f1 - f0) * b.dt, 4), "stride": round(2 * a["stride"], 4), "hips": hp + hp, "sway": [0] * (4 * h),
            "rot": {k: [round(x, 4) for q in keys for x in q[k]] for k in JOINTS}}


def conj(q): return (-q[0], -q[1], -q[2], q[3])


def b_pose(b, f, fwd):
    turn = qaxis("Y", -math.degrees(fwd)); G = b.pose(f)[0]
    return {k: qmul(turn, G[b.ix[v]]) for k, v in JOINTS.items()}


def strikes(b):
    P0, P1 = b.pose(0)[1][0], b.pose(b.n - 1)[1][0]; d = (P1[0] - P0[0], P1[2] - P0[2]); n = math.hypot(*d); s = []
    for f in range(b.n):
        P = b.pose(f)[1]; l, r = P[b.ix["LeftFoot"]], P[b.ix["RightFoot"]]; s.append(((l[0] - r[0]) * d[0] + (l[2] - r[2]) * d[1]) / n)
    out = [(f, s[f] > 0) for f in range(3, b.n - 3) if abs(s[f]) == max(abs(x) for x in s[max(0, f - 14):f + 15])]
    return out


def steady(b, length):
    """start of the stretch in which feet and hips travel least"""
    pts = [b.pose(f)[1] for f in range(0, b.n, 20)]; w = length // 20; best = None
    for i in range(len(pts) - w):
        e = 0
        for j in ("LeftFoot", "RightFoot", "Hips"):
            q = [p[b.ix[j]] for p in pts[i:i + w]]; e += max(p[0] for p in q) - min(p[0] for p in q) + max(p[2] for p in q) - min(p[2] for p in q)
        if best is None or e < best[0]: best = (e, i * 20)
    return best


def cycles(b):
    """frames where the left foot is furthest ahead"""
    P0, P1 = b.pose(0)[1][0], b.pose(b.n - 1)[1][0]; d = (P1[0] - P0[0], P1[2] - P0[2]); n = math.hypot(*d); d = (d[0] / n, d[1] / n); s = []
    for f in range(b.n):
        P = b.pose(f)[1]; l, r = P[b.ix["LeftFoot"]], P[b.ix["RightFoot"]]; s.append((l[0] - r[0]) * d[0] + (l[2] - r[2]) * d[1])
    return [f for f in range(4, b.n - 4) if s[f] == max(s[max(0, f - 25):f + 26]) and s[f] > 0]


def mismatch(b, f0, f1):
    A, B = b.pose(f0)[0], b.pose(f1)[0]
    return sum(1 - abs(sum(x * y for x, y in zip(A[b.ix[v]], B[b.ix[v]]))) for v in JOINTS.values())


def mismatch_m(b, f0, f1):
    A, B = b_pose(b, f0, 0), mirror(b_pose(b, f1, 0))
    return sum(1 - abs(sum(x * y for x, y in zip(A[k], B[k]))) for k in JOINTS)


if __name__ == "__main__":
    clips = {}; dirs = None
    for name, file, n in [("walk", "35_01", 32), ("walk_b", "07_01", 32), ("walk_c", "08_01", 32), ("jog", "35_18", 28), ("run", "16_45", 28)]:
        b = Bvh(f"{SRC}/{file}.bvh"); dirs = dirs or rest_dirs(b); c = cycles(b); pairs = [(mismatch(b, x, y), x, y) for x, y in zip(c, c[1:])]
        if not pairs:
            st = strikes(b); st = [(mismatch_m(b, x[0], y[0]), x, y) for x, y in zip(st, st[1:]) if x[1] != y[1]]
            if not st: print(name, "nothing usable", strikes(b)); continue
            e, x, y = min(st); clips[name] = half_cycle(b, x[0], y[0], n, x[1]); k = clips[name]
            print(f"{name:7} half {x}-{y} mismatch {e:.4f} cycle {k['seconds']:.2f}s stride {k['stride']:.2f} legs = {k['stride'] / k['seconds'] * .86:.2f} m/s"); continue
        e, x, y = min(pairs); clips[name] = convert(b, x, y, n, True); k = clips[name]
        print(f"{name:7} frames {x}-{y} mismatch {e:.4f} cycle {k['seconds']:.2f}s stride {k['stride']:.2f} legs = {k['stride'] / k['seconds'] * .86:.2f} m/s")
    for name, file, length, n in [("idle", "40_12", 960, 81), ("idle_b", "137_30", 960, 81), ("talk", "18_08", 1200, 121), ("talk_b", "19_08", 1200, 121)]:
        b = Bvh(f"{SRC}/{file}.bvh"); e, a = steady(b, length); z = a + length; P = b.pose((a + z) // 2)[1]
        l, r = P[b.ix["LeftUpLeg"]], P[b.ix["RightUpLeg"]]; fwd = math.atan2(-(l[2] - r[2]), l[0] - r[0])
        clips[name] = convert(b, a, z, n, False, fwd, False); print(f"{name:7} from frame {a}, total travel {e:.2f} (leg {leg(b):.1f})")
    json.dump({"dirs": dirs, "clips": clips}, open(OUT, "w"), separators=(",", ":"))

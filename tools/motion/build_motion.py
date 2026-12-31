"""Turns CMU and 100STYLE motion-capture BVH files, and Quaternius Universal
Animation Library clips, into compact pose clips for the game.

python build_motion.py <CMU .bvh folder> <AnimationLibrary_Godot_Standard.glb> <UAL2_Standard.glb> <100STYLE Neutral folder> <out.json>

Each clip stores, per frame, the model-space rotation of every tracked joint
relative to the capture's T-pose, plus the hip height. Gaits are cut to one
exact cycle starting at left heel strike, turned to face +Z, and loop-closed.
Strikes are turned so the blow lands along +Z and record the moment it lands.
"""
import json, math, struct, sys

SRC, UAL, UAL2, STYLE, OUT = sys.argv[1:6]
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


class Style(Bvh):
    """100STYLE skeleton under the joint names used above. Its T-pose has straight limbs."""
    MAP = {"Hips": "Hips", "LowerBack": "Chest", "Spine": "Chest2", "Spine1": "Chest4", "Neck1": "Neck", "Head": "Head",
           **{a + b: a + c for a in ("Left", "Right") for b, c in (("Shoulder", "Collar"), ("Arm", "Shoulder"), ("ForeArm", "Elbow"), ("Hand", "Wrist"), ("UpLeg", "Hip"), ("Leg", "Knee"), ("Foot", "Ankle"), ("ToeBase", "Toe"))}}

    def __init__(self, path):
        super().__init__(path); self.ix = {k: self.ix[v] for k, v in self.MAP.items()}

    def cycle(self, f0, f1, n, dirs, flip=False):
        """One stride, turned so that the body (not the travel) faces +Z. `flip` mirrors it."""
        yaw = [rot(self.pose(f)[0][0], (0, 0, 1)) for f in range(f0, f1, 3)]; c = convert(self, f0, f1, n, True, math.atan2(sum(v[0] for v in yaw), sum(v[2] for v in yaw)))
        A, B = self.pose(f0)[1][0], self.pose(f1)[1][0]; a = math.atan2(B[0] - A[0], B[2] - A[2]) - math.atan2(sum(v[0] for v in yaw), sum(v[2] for v in yaw)); c["way"] = [round(math.sin(a), 3), round(math.cos(a), 3)]
        return self.fit(c, dirs, flip)

    def fit(self, c, dirs, flip=False):
        fix = {k: between(dirs[k], {"thigh": (0, -1, 0), "calf": (0, -1, 0)}.get(k.split("_")[0], (1 if k.endswith("_l") else -1, 0, 0))) for k in JOINTS if k.split("_")[0] in ("upperarm", "lowerarm", "hand", "thigh", "calf")}
        n = c["frames"]; keys = [{k: tuple(c["rot"][k][i * 4:i * 4 + 4]) for k in JOINTS} for i in range(n)]
        if flip:  # the other foot leads after half a cycle
            h = n // 2; keys = [mirror(q) for q in keys]; keys = keys[h:] + keys[:h]; c["hips"] = c["hips"][h:] + c["hips"][:h]; c["sway"] = c["sway"][2 * h:] + c["sway"][:2 * h]
            c["sway"] = [-v if i % 2 == 0 else v for i, v in enumerate(c["sway"])]; c["way"][0] *= -1
            fix = {k: v for k, v in fix.items()}
        # The actor watched the floor: bring the face up, shared between neck and head.
        look = [rot(q["head"], (0, 0, 1)) for q in keys]; down = -math.degrees(math.atan2(sum(v[1] for v in look), sum(math.hypot(v[0], v[2]) for v in look))) - 3
        for q in keys: q["neck_01"] = qmul(qaxis("X", -down * .5), q["neck_01"]); q["head"] = qmul(qaxis("X", -down), q["head"])
        c["rot"] = {k: [round(x, 4) for q in keys for x in (qmul(q[k], fix[k]) if k in fix else q[k])] for k in JOINTS}
        return c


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


def action(b, f0, f1, hz=40, aim=None, hit=None, end="LeftHand"):
    """A one-shot move. `aim` is the frame whose `end` joint shows where forward is."""
    if aim is None: aim = hit
    P = b.pose(aim)[1]; h, e = P[b.ix["Hips"]], P[b.ix[end]]
    return finish(convert(b, f0, f1, round((f1 - f0) * b.dt * hz) + 1, False, math.atan2(e[0] - h[0], e[2] - h[2]), False), hit and (hit - f0) * b.dt)


def finish(c, hit=None):
    """Measure the hips' travel from where the move starts."""
    x, z = c["sway"][0], c["sway"][1]; c["sway"] = [round(v - (z if i % 2 else x), 4) for i, v in enumerate(c["sway"])]
    if hit: c["hit"] = round(hit, 3)
    return c


class Glb:
    """Just enough glTF to sample the Universal Animation Library's skeleton."""
    NAMES = dict(zip(JOINTS, ["hips", "spine.001", "spine.002", "spine.003", "neck", "head", "shoulder.L", "upper_arm.L", "forearm.L", "hand.L",
                              "shoulder.R", "upper_arm.R", "forearm.R", "hand.R", "thigh.L", "shin.L", "foot.L", "toe.L", "thigh.R", "shin.R", "foot.R", "toe.R"]))
    NEXT = {"upperarm": "forearm", "lowerarm": "hand", "hand": "f_middle.01", "thigh": "shin", "calf": "foot", "foot": "toe"}

    PRE, EXTRA, HIPJ = "DEF-", ["f_middle.01.L", "f_middle.01.R"], ("thigh.L", "shin.L", "foot.L")

    def __init__(self, path):
        d = open(path, "rb").read(); n = struct.unpack("<I", d[12:16])[0]; self.g = json.loads(d[20:20 + n]); self.bin = d[28 + n:]
        self.nodes = self.g["nodes"]; self.up = {c: i for i, x in enumerate(self.nodes) for c in x.get("children", [])}
        self.ix = {x.get("name", ""): i for i, x in enumerate(self.nodes)}; self.anims = {a["name"]: a for a in self.g["animations"]}

    def floats(self, i):
        a = self.g["accessors"][i]; v = self.g["bufferViews"][a["bufferView"]]; k = {"SCALAR": 1, "VEC3": 3, "VEC4": 4}[a["type"]]; o = v.get("byteOffset", 0) + a.get("byteOffset", 0)
        f = struct.unpack_from("<%df" % (k * a["count"]), self.bin, o); return [f[j:j + k] for j in range(0, len(f), k)]

    def tracks(self, name):
        a = self.anims[name]; return {(c["target"]["node"], c["target"]["path"]): (self.floats(a["samplers"][c["sampler"]]["input"]), self.floats(a["samplers"][c["sampler"]]["output"])) for c in a["channels"]}

    def pose(self, tr, t):
        """global rotations and positions, by node"""
        G, P = {}, {}
        def at(i, path, default):
            if (i, path) not in tr: return tuple(self.nodes[i].get(path, default))
            ts, vs = tr[i, path]; k = 0
            while k < len(ts) - 2 and ts[k + 1][0] <= t: k += 1
            if len(ts) == 1: return vs[0]
            u = max(0, min(1, (t - ts[k][0]) / (ts[k + 1][0] - ts[k][0]))); return slerp(vs[k], vs[k + 1], u) if path == "rotation" else tuple(x + (y - x) * u for x, y in zip(vs[k], vs[k + 1]))
        def go(i):
            if i in G: return
            q, p, s = at(i, "rotation", (0, 0, 0, 1)), at(i, "translation", (0, 0, 0)), self.nodes[i].get("scale", (1, 1, 1))
            if i in self.up:
                u = self.up[i]; go(u); us = self.nodes[u].get("scale", (1, 1, 1)) if u not in self.up else (1, 1, 1)
                G[i] = qmul(G[u], q); P[i] = tuple(a + b for a, b in zip(P[u], rot(G[u], tuple(x * y for x, y in zip(p, us)))))
            else: G[i], P[i] = q, p
        for n in list(self.NAMES.values()) + self.EXTRA: go(self.ix[self.PRE + n])
        return G, P

    def clip(self, name, dirs, t0=0.0, t1=None, hz=30, hit=None):
        """Same layout as convert(): rotations relative to the capture's T-pose."""
        T, TP = self.pose(self.tracks("A_TPose"), 0); tr = self.tracks(name); t1 = t1 or max(k[0][-1][0] for k in tr.values()); n = max(2, round((t1 - t0) * hz) + 1); fix = {}
        at = lambda P, j: P[self.ix[self.PRE + j]]
        for k, j in self.NAMES.items():
            base = k.split("_")[0]
            if base in self.NEXT:
                a, b = at(TP, j), at(TP, self.NEXT[base] + j[-2:]); d = tuple(y - x for x, y in zip(a, b)); fix[k] = between(dirs[k], d)
            else: fix[k] = (0, 0, 0, 1)
        a, b, c = (at(TP, j) for j in self.HIPJ); L = math.dist(a, b) + math.dist(b, c); keys, hips, sway = [], [], []
        for i in range(n):
            G, P = self.pose(tr, t0 + (t1 - t0) * i / (n - 1)); h = at(P, self.NAMES["pelvis"]); hips.append(round(h[1] / L, 4)); sway += [h[0] / L, h[2] / L]
            keys.append({k: qmul(qmul(G[self.ix[self.PRE + j]], conj(T[self.ix[self.PRE + j]])), fix[k]) for k, j in self.NAMES.items()})
        return finish({"frames": n, "seconds": round(t1 - t0, 4), "stride": 0, "hips": hips, "sway": sway, "rot": {k: [round(x, 4) for q in keys for x in q[k]] for k in JOINTS}}, hit)


class Glb2(Glb):
    NAMES = {**{k: k for k in JOINTS}, "head": "Head"}
    NEXT = {"upperarm": "lowerarm", "lowerarm": "hand", "hand": "middle_01", "thigh": "calf", "calf": "foot", "foot": "ball"}
    PRE, EXTRA, HIPJ = "", ["middle_01_l", "middle_01_r"], ("thigh_l", "calf_l", "foot_l")


def between(a, b):
    """shortest rotation taking direction a to direction b"""
    n = math.sqrt(sum(x * x for x in a)); m = math.sqrt(sum(x * x for x in b)); a = [x / n for x in a]; b = [x / m for x in b]
    q = (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0], 1 + sum(x * y for x, y in zip(a, b))); n = math.sqrt(sum(x * x for x in q)); return tuple(x / n for x in q)


if __name__ == "__main__":
    clips = {}; dirs = None
    for name, file, n in [("walk", "35_01", 32), ("walk_b", "07_01", 32), ("walk_c", "08_01", 32), ("brisk", "132_17", 32), ("jog", "35_18", 28), ("run", "16_45", 28)]:
        b = Bvh(f"{SRC}/{file}.bvh"); dirs = dirs or rest_dirs(b); c = cycles(b); pairs = [(mismatch(b, x, y), x, y) for x, y in zip(c, c[1:]) if 60 < y - x < 170]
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
    # Fighting, from three different boxers and a martial artist: first and last frame, moment of contact.
    for name, file, f0, f1, hit, end in [("jab", "143_23", 190, 268, 228, "LeftHand"), ("cross", "143_23", 278, 358, 316, "RightHand"), ("hook", "13_17", 346, 436, 390, "RightHand"),
                                         ("kick", "143_24", 226, 372, 294, "LeftFoot"), ("kick_b", "135_04", 756, 880, 812, "RightFoot")]:
        clips[name] = action(Bvh(f"{SRC}/{file}.bvh"), f0, f1, 40, None, hit, end)
    clips["guard"] = action(Bvh(f"{SRC}/14_01.bvh"), 2700, 2764, 20, 2608, None, "RightHand")
    clips["getup"] = finish(convert(Bvh(f"{SRC}/139_18.bvh"), 230, 700, 95, False, 0, False))
    g = Glb(UAL)
    for name, src, t0, t1, hit in [("fall", "Death01", 0, None, None), ("hit_a", "Hit_Chest", 0, None, None), ("hit_b", "Hit_Head", 0, None, None), ("swing", "Sword_Attack", .1, 1.35, .36), ("air", "Jump_Loop", 0, .5, None), ("land", "Jump_Land", .08, .95, None)]:
        clips[name] = g.clip(src, dirs, t0, t1, 30, hit)
    # True backward and sideways steps, a quiet stance, all by one actor.
    for name, take, f0, f1, flip in [("stroll", "FW", 575, 657, False), ("trot", "FR", 495, 543, False), ("back", "BW", 6122, 6192, False), ("left", "SW", 831, 909, False), ("right", "SW", 831, 909, True), ("left_run", "SR", 552, 595, False), ("right_run", "SR", 552, 595, True)]:
        c = clips[name] = Style(f"{STYLE}/Neutral_{take}.bvh").cycle(f0, f1, 32, dirs, flip); print(f"{name:9} stride {c['stride']:.2f} legs = {c['stride'] / c['seconds'] * .86:.2f} m/s, way {c['way']}")
    b = Style(f"{STYLE}/Neutral_ID.bvh"); yaw = rot(b.pose(1100)[0][0], (0, 0, 1)); clips["idle_c"] = b.fit(convert(b, 660, 1550, 101, False, math.atan2(yaw[0], yaw[2]), False), dirs)
    # Sitting, talking and everyday gestures.
    for name, src in [("sit_down", "Sitting_Enter"), ("sit", "Sitting_Idle_Loop"), ("sit_talk", "Sitting_Talking_Loop"), ("stand_up", "Sitting_Exit"), ("talk_c", "Idle_Talking_Loop"), ("reach", "Interact"), ("pick_up", "PickUp_Table"), ("crouch", "Crouch_Idle_Loop")]:
        clips[name] = g.clip(src, dirs, 0, None, 20)
    g2 = Glb2(UAL2)
    for name, src in [("phone", "Idle_TalkingPhone_Loop"), ("arms", "Idle_FoldArms_Loop"), ("nod", "Yes"), ("shake", "Idle_No_Loop"), ("eat", "Consume")]:
        clips[name] = g2.clip(src, dirs, 0, None, 20)
    for name in ("jog", "run", "trot", "left_run", "right_run", "fall", "getup", "air", "land"): clips[name]["free"] = True
    print(", ".join(f"{k} {v['seconds']:.2f}s" for k, v in clips.items()))
    json.dump({"dirs": dirs, "clips": clips}, open(OUT, "w"), separators=(",", ":"))

"""Original FreeCity vehicles, modelled as sub-D cages and exported to GLB.

blender -b --python build_vehicles.py -- <out dir> <preview dir|-> [name ...]

Blender axes while modelling: +X = nose, Y = side, Z = up. Exported so the nose
faces -Z in Godot. Materials keep stable names (paint, glass, headlight ...) so
the game can recolour paint and switch lights. Dimensions go to vehicles.json.
"""
import bpy, bmesh, sys, os, json, math
from mathutils import Vector, Matrix

args = sys.argv[sys.argv.index("--") + 1:]
OUT, PREVIEW, ONLY = args[0], args[1], args[2:]
COLS = [-1, -.66, -.26, 0, .26, .66, 1]

MATS = {  # colour, metallic, roughness, alpha, emission
    "paint": ((.35, .04, .05), .55, .28, 1, 0), "glass": ((.03, .04, .045), .0, .04, .38, 0),
    "trim": ((.018, .018, .02), .0, .55, 1, 0), "chrome": ((.75, .76, .78), 1, .16, 1, 0),
    "headlight": ((.85, .9, .95), .1, .08, 1, 0), "taillight": ((.42, .01, .012), .0, .16, 1, 0),
    "interior": ((.045, .043, .042), .0, .8, 1, 0), "seat": ((.12, .095, .075), .0, .65, 1, 0),
    "tyre": ((.014, .014, .015), .0, .88, 1, 0), "rim": ((.55, .56, .58), .95, .26, 1, 0),
    "disc": ((.20, .20, .205), .85, .42, 1, 0),
    "plate": ((.8, .8, .76), .0, .5, 1, 0), "screen": ((.02, .05, .08), .0, .1, 1, 0),
}

# stations: (x, z_bottom, z_top, half_width). cabin: base/top x for each pillar edge.
SPECS = {
    "sedan": dict(L=4.72, base=2.78, track=1.58, r=.335, tyre=.225, mass=1480, power=165, seats=5,
        body=[(2.33, .30, .62, .74), (2.20, .20, .74, .86), (1.85, .18, .83, .915), (1.39, .18, .90, .93), (.85, .18, .95, .93), (.0, .17, .97, .925), (-.8, .17, .99, .925), (-1.39, .18, 1.01, .93), (-1.85, .20, 1.03, .91), (-2.22, .24, 1.01, .86), (-2.36, .34, .93, .76)],
        cabin=dict(b=(1.12, .98, -.08, -.16, -1.12, -1.72), t=(.28, .20, -.10, -.18, -.86, -1.02), z=.95, h=1.45, wb=.80, wt=.60)),
    "hatch": dict(L=4.05, base=2.55, track=1.52, r=.32, tyre=.205, mass=1180, power=95, seats=5,
        body=[(2.0, .30, .66, .72), (1.88, .20, .78, .83), (1.6, .18, .89, .885), (1.27, .18, .95, .90), (.8, .18, .99, .90), (.0, .17, 1.01, .895), (-.7, .17, 1.03, .895), (-1.27, .18, 1.05, .90), (-1.65, .20, 1.05, .885), (-1.93, .24, 1.02, .84), (-2.03, .34, .92, .75)],
        cabin=dict(b=(1.08, .96, -.05, -.13, -1.15, -1.88), t=(.38, .30, -.07, -.15, -1.10, -1.55), z=.99, h=1.50, wb=.78, wt=.61)),
    "suv": dict(L=4.78, base=2.85, track=1.64, r=.385, tyre=.255, mass=2050, power=210, seats=5,
        body=[(2.36, .42, .86, .80), (2.24, .30, 1.00, .92), (1.9, .27, 1.09, .965), (1.42, .27, 1.13, .975), (.9, .27, 1.15, .975), (.0, .26, 1.16, .97), (-.8, .26, 1.17, .97), (-1.42, .27, 1.18, .975), (-1.9, .29, 1.18, .96), (-2.26, .33, 1.15, .91), (-2.38, .44, 1.04, .82)],
        cabin=dict(b=(1.18, 1.05, -.02, -.12, -1.12, -2.2), t=(.52, .42, -.04, -.14, -1.12, -1.95), z=1.14, h=1.74, wb=.85, wt=.70)),
    "coupe": dict(L=4.46, base=2.62, track=1.66, r=.345, tyre=.275, mass=1420, power=330, seats=2,
        body=[(2.20, .22, .48, .78), (2.06, .14, .60, .90), (1.75, .12, .72, .955), (1.31, .12, .80, .965), (.75, .12, .83, .95), (.0, .12, .84, .945), (-.7, .12, .87, .955), (-1.31, .13, .93, .985), (-1.75, .15, .94, .965), (-2.10, .22, .91, .90), (-2.24, .34, .82, .80)],
        cabin=dict(b=(.92, .78, -.32, -.42, -.80, -1.75), t=(.02, -.06, -.34, -.44, -.62, -.78), z=.82, h=1.22, wb=.80, wt=.56)),
    "van": dict(L=5.30, base=3.25, track=1.70, r=.35, tyre=.225, mass=2250, power=120, seats=3,
        body=[(2.62, .36, .80, .82), (2.52, .24, 1.00, .94), (2.25, .22, 1.16, .985), (1.72, .22, 1.24, .99), (1.1, .22, 1.26, .99), (.2, .22, 1.27, .99), (-.7, .22, 1.27, .99), (-1.53, .22, 1.27, .99), (-2.1, .23, 1.27, .99), (-2.60, .26, 1.27, .97), (-2.66, .34, 1.22, .94)],
        cabin=dict(b=(2.02, 1.9, .95, .8, -2.3, -2.63), t=(1.18, 1.08, .93, .78, -2.3, -2.58), z=1.24, h=2.18, wb=.94, wt=.86, cargo=True)),
    "pickup": dict(L=5.35, base=3.35, track=1.68, r=.395, tyre=.265, mass=2180, power=220, seats=2, bed=(-.62, -2.5),
        body=[(2.60, .46, .90, .82), (2.48, .34, 1.05, .94), (2.15, .30, 1.13, .975), (1.67, .30, 1.17, .985), (1.1, .30, 1.19, .985), (.3, .29, 1.20, .98), (-.6, .29, 1.21, .98), (-1.68, .30, 1.21, .985), (-2.2, .33, 1.21, .98), (-2.58, .38, 1.20, .96), (-2.66, .48, 1.12, .93)],
        cabin=dict(b=(1.35, 1.22, .22, .12, -.40, -.55), t=(.66, .56, .20, .10, -.34, -.46), z=1.18, h=1.78, wb=.85, wt=.70)),
}


def mat(n):
    m = bpy.data.materials.get(n)
    if m:
        return m
    c, me, ro, al, _ = MATS[n]
    m = bpy.data.materials.new(n)
    m.use_nodes = True
    b = next(x for x in m.node_tree.nodes if x.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*c, 1)
    b.inputs["Metallic"].default_value = me
    b.inputs["Roughness"].default_value = ro
    b.inputs["Alpha"].default_value = al
    m.diffuse_color = (*c, al)
    m.metallic, m.roughness = me, ro
    if al < 1:
        m.surface_render_method = "BLENDED"
    return m


def obj(name, bm, mats):
    me = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    for m in mats:
        me.materials.append(mat(m))
    return o


def cage(nx, nrow, pos, cell):
    """Surface of an nx * 7 * nrow box, displaced by pos(s, c, r)."""
    bm = bmesh.new()
    V = {}
    nc = len(COLS)
    def v(s, c, r):
        if (s, c, r) not in V:
            V[s, c, r] = bm.verts.new(pos(s, c, r))
        return V[s, c, r]
    def f(kind, a, b, *vs):
        try:
            bm.faces.new([v(*q) for q in vs]).material_index = cell(kind, a, b)
        except ValueError:
            pass
    for s in range(nx - 1):
        for r in range(nrow - 1):
            f("side", s, r, (s, 0, r), (s + 1, 0, r), (s + 1, 0, r + 1), (s, 0, r + 1))
            f("side", s, r, (s, nc - 1, r), (s, nc - 1, r + 1), (s + 1, nc - 1, r + 1), (s + 1, nc - 1, r))
        for c in range(nc - 1):
            f("top", s, c, (s, c, nrow - 1), (s + 1, c, nrow - 1), (s + 1, c + 1, nrow - 1), (s, c + 1, nrow - 1))
            f("bottom", s, c, (s, c, 0), (s, c + 1, 0), (s + 1, c + 1, 0), (s + 1, c, 0))
    for c in range(nc - 1):
        for r in range(nrow - 1):
            f("front", c, r, (0, c, r), (0, c, r + 1), (0, c + 1, r + 1), (0, c + 1, r))
            f("rear", c, r, (nx - 1, c, r), (nx - 1, c + 1, r), (nx - 1, c + 1, r + 1), (nx - 1, c, r + 1))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def modify(o, kind, **kw):
    m = o.modifiers.new("m", kind)
    for k, v in kw.items():
        setattr(m, k, v)
    with bpy.context.temp_override(object=o, active_object=o, selected_objects=[o]):
        bpy.ops.object.modifier_apply(modifier="m")


def crease(bm, test, val):
    lay = bm.edges.layers.float.get("crease_edge") or bm.edges.layers.float.new("crease_edge")
    for e in bm.edges:
        if test(e):
            e[lay] = val


def box(name, size, loc, m, bevel=.03, rot=(0, 0, 0), seg=3):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    o = obj(name, bm, [m])
    if bevel:
        modify(o, "BEVEL", width=bevel, segments=seg, limit_method="NONE")
    o.data.transform(Matrix.Translation(loc) @ __import__("mathutils").Euler(rot).to_matrix().to_4x4())
    return o


def lathe(name, prof, m, seg=40):
    """prof: (radius, y) spun around Y."""
    bm = bmesh.new()
    rings = [[bm.verts.new((r * math.cos(a), y, r * math.sin(a))) for a in (2 * math.pi * k / seg for k in range(seg))] for r, y in prof]
    for a, b in zip(rings, rings[1:]):
        for k in range(seg):
            bm.faces.new((a[k], a[(k + 1) % seg], b[(k + 1) % seg], b[k]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return obj(name, bm, [m])


def join(name, objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    objs[0].name = objs[0].data.name = name
    return objs[0]


def smooth(o, angle=32):
    with bpy.context.temp_override(object=o, active_object=o, selected_objects=[o], selected_editable_objects=[o]):
        bpy.ops.object.shade_smooth_by_angle(angle=math.radians(angle))


def wheel(sp, spokes):
    R, W = sp["r"], sp["tyre"]
    rr = R * .70
    h = W / 2
    tyre = lathe("t", [(rr, -h * .8), (rr + .015, -h * .96), (R - .035, -h), (R - .008, -h * .86), (R, -h * .6), (R, -h * .22), (R - .008, -h * .2), (R - .008, -h * .12), (R, -h * .1), (R, h * .1), (R - .008, h * .12), (R - .008, h * .2), (R, h * .22), (R, h * .6), (R - .008, h * .86), (R - .035, h), (rr + .015, h * .96), (rr, h * .8)], "tyre", 36)
    rim = lathe("r", [(rr, -h * .82), (rr + .012, -h * .9), (rr - .012, -h * .92), (rr - .03, -h * .7), (rr - .04, h * .3), (rr - .012, h * .8), (rr, h * .82)], "rim", 36)
    disc = lathe("d", [(.05, h * .05), (rr * .72, h * .05), (rr * .72, h * .15), (.05, h * .15)], "disc", 28)
    hub = lathe("h", [(0.001, -h * .80), (.045, -h * .80), (.062, -h * .7), (.066, h * .1)], "rim", 20)
    parts = [tyre, rim, disc, hub]
    for k in range(spokes):
        s = box("s", (.034 if spokes > 7 else .042, .030, rr - .06), (0, -h * .66, (rr - .06) / 2 + .045), "rim", .010, (math.radians(7), 0, 0), 1)
        s.data.transform(Matrix.Rotation(2 * math.pi * k / spokes, 4, "Y"))
        parts.append(s)
    w = join("wheel", parts)
    smooth(w, 40)
    return w


def build(name):
    sp = SPECS[name]
    bpy.ops.wm.read_homefile(use_empty=True)
    st, cab = sp["body"], sp["cabin"]
    n = len(st)
    # Vertical rows: sill, bumper line, mid, lamp line, shoulder. Side section bulges at mid.
    RZ, RW = [0, .24, .52, .80, 1], [.93, .985, 1, .975, .90]

    def pos(s, c, r):
        x, zb, zt, w = st[s]
        y = COLS[c]
        z = zb + (zt - zb) * RZ[r]
        if r == 4:
            z += .035 * (1 - y * y)
        if s == 0:
            x -= .16 * y * y - .05 * (1 if r in (1, 2) else 0)
        if s == n - 1:
            x += .11 * y * y - .035 * (1 if r in (1,) else 0)
        return (x, y * w * RW[r], z)

    BM = ["paint", "trim", "headlight", "taillight", "chrome", "plate"]
    def cell(kind, a, b):
        if kind == "bottom":
            return 1
        if kind == "side" and b == 0:
            return 1 if name in ("suv", "pickup", "van") else 0
        if kind == "front":
            if b == 0 or (b == 1 and 1 <= a <= 4):
                return 1
            if b == 2:
                return 2 if a in (0, 5) else 1
        if kind == "rear":
            if b == 0:
                return 1
            if b == 2:
                return 3 if (a in (0, 5) or name in ("sedan", "coupe") and a in (1, 4)) else 0
        if kind == "side" and b == 2:
            if a == 0:
                return 2
            if a == n - 2:
                return 3
        return 0

    bm = cage(n, 5, pos, cell)
    lamp = {2, 3}
    crease(bm, lambda e: len({f.material_index for f in e.link_faces}) > 1, .75)
    shoulder = {round(pos(s, c, 4)[2], 4) for s in range(n) for c in (0, 6)}
    crease(bm, lambda e: all(round(v.co.z, 4) in shoulder and abs(v.co.y) > .6 for v in e.verts), .45)
    body = obj("body", bm, BM)
    modify(body, "SUBSURF", levels=2, render_levels=2)

    cutters = []
    ax = sp["base"] / 2
    for x in (ax, -ax):
        for side in (1, -1):
            c = lathe("c", [(.001, -.17), (sp["r"] * 1.16, -.17), (sp["r"] * 1.16, .3), (.001, .3)], "trim", 40)
            c.data.transform(Matrix.Translation((x, side * (sp["track"] / 2) if side > 0 else -sp["track"] / 2, sp["r"] + .02)) @ Matrix.Rotation(0 if side > 0 else math.pi, 4, "Z"))
            cutters.append(c)
    b, t = cab["b"], cab["t"]
    floor = st[5][1] + .10
    rear_cut = b[3] - .02 if (cab.get("cargo") or sp["seats"] == 2) else b[4] + .02
    cx0, cx1 = b[0] - .30, rear_cut - (.35 if sp["seats"] == 2 and "bed" not in sp else 0)
    cut = box("cc", (cx0 - cx1, cab["wb"] * 1.86, 1.2), ((cx0 + cx1) / 2, 0, floor + .6), "interior", 0)
    cutters.append(cut)
    if "bed" in sp:
        x0, x1 = sp["bed"]
        cutters.append(box("cb", (x0 - x1, 1.62, 1.0), ((x0 + x1) / 2, 0, st[7][1] + .42 + .5), "trim", 0))
    # Shut lines: thin slots cut into the skin around each door.
    seams = [b[1] - .10, b[2] - .04] + ([b[4] + .06] if sp["seats"] == 5 else [])
    zs0, zs1 = st[5][1] + (st[5][2] - st[5][1]) * .27, st[5][2] + .2
    for side in (1, -1):
        y = side * st[5][3]
        for x in seams:
            cutters.append(box("seam", (.007, .07, zs1 - zs0), (x, y, (zs0 + zs1) / 2), "trim", 0))
        cutters.append(box("seam", (seams[0] - seams[-1], .07, .007), ((seams[0] + seams[-1]) / 2, y, zs0), "trim", 0))
    for c in cutters:
        modify(body, "BOOLEAN", object=c, operation="DIFFERENCE", solver="EXACT", material_mode="TRANSFER")
        bpy.data.objects.remove(c)

    # Greenhouse: six pillar edges, rows base / belt / header / roof.
    GZ = [-.12, .06, .84, 1.0]
    def gpos(s, c, r):
        y = COLS[c] if abs(COLS[c]) < 1 else math.copysign(1, COLS[c])
        y = math.copysign(.90, y) if c in (1, 5) else (y * 1.15 if c in (2, 4) else y)
        u = max(0, GZ[r])
        z = cab["z"] + (cab["h"] - cab["z"]) * GZ[r]
        w = cab["wb"] + (cab["wt"] - cab["wb"]) * u
        x = b[s] + (t[s] - b[s]) * u
        if r == 3:
            z += .03 * (1 - y * y)
            w *= .93
            x += -.05 if s == 0 else (.05 if s == 5 else 0)
        bow = .12 * (1 - y * y)
        if s == 0: x += bow
        if s == 5: x -= bow * .6
        return (x, y * w, z)
    cargo = cab.get("cargo")
    def gcell(kind, a, r):
        if kind == "bottom": return 3
        if kind == "top": return 0
        if kind in ("front", "rear"):
            if cargo and kind == "rear": return 0
            return 1 if 1 <= a <= 4 and r == 1 else 0
        if r != 1: return 0
        if a in (1, 3): return 0 if (cargo and a == 3) else 1
        return 2 if a == 2 and not cargo else 0
    bm = cage(6, 4, gpos, gcell)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index == 3], context="FACES_ONLY")
    crease(bm, lambda e: len({f.material_index for f in e.link_faces}) > 1, .8)
    top = obj("cabin", bm, ["paint", "glass", "trim"])
    modify(top, "SUBSURF", levels=2, render_levels=2)
    modify(top, "SOLIDIFY", thickness=.025, offset=-1)
    # The inner skin is headlining, not paint.
    mid = sum((p.center for p in top.data.polygons), Vector()) / len(top.data.polygons)
    for p in top.data.polygons:
        if p.material_index == 0 and p.normal.dot((mid - p.center).normalized()) > .15:
            p.material_index = 2
    # One pane is enough: the inner copy of the glass would fog the driver's view.
    bm = bmesh.new()
    bm.from_mesh(top.data)
    inner = [f for f in bm.faces if f.material_index == 1 and f.normal.dot((mid - f.calc_center_median()).normalized()) > .15]
    bmesh.ops.delete(bm, geom=inner, context="FACES_ONLY")
    bm.to_mesh(top.data)
    bm.free()

    # Details that catch the eye: mirrors, handles, plates, sills, exhaust.
    ext = []
    for s in (1, -1):
        ext.append(box("mir", (.12, .20, .13), (b[1] - .10, s * (cab["wb"] + .10), cab["z"] + .09), "paint", .035))
        ext.append(box("mirg", (.01, .15, .095), (b[1] - .163, s * (cab["wb"] + .11), cab["z"] + .09), "chrome", .003))
        w = st[5][3]
        hz = st[5][1] + (st[5][2] - st[5][1]) * .80
        for hx in [b[2] + .16] + ([b[4] + .22] if sp["seats"] == 5 else []):
            ext.append(box("han", (.17, .03, .028), (hx, s * (w * .972), hz), "chrome" if name != "coupe" else "trim", .01))
    fx, rx = st[0][0], st[-1][0]
    ext.append(box("pf", (.02, .46, .11), (fx + .045, 0, st[0][1] + .10), "plate", .004))
    ext.append(box("pr", (.02, .46, .11), (rx - .02, 0, st[-1][1] + (st[-1][2] - st[-1][1]) * .38), "plate", .004))
    for k in range(4):
        z = st[0][1] + (st[0][2] - st[0][1]) * (.56 + .07 * k)
        ext.append(box("gr", (.02, st[0][3] * .98, .012), (fx + .042, 0, z), "chrome", .003))
    for s in ((1, -1) if name in ("coupe", "sedan") else (1,)):
        e = lathe("ex", [(.030, -.07), (.036, -.07), (.036, .07), (.028, .07), (.028, -.05)], "chrome", 18)
        e.data.transform(Matrix.Translation((rx + .10, s * .52, st[-1][1] - .06)) @ Matrix.Rotation(math.pi / 2, 4, "Z"))
        ext.append(e)
    if name == "coupe":
        ext.append(box("sp", (.26, 1.5, .025), (rx + .24, 0, .985), "trim", .01, (0, math.radians(-6), 0)))
        for s in (1, -1):
            ext.append(box("sps", (.12, .03, .16), (rx + .26, s * .5, .92), "trim", .008))
    if name in ("suv", "van"):
        for s in (1, -1):
            ext.append(box("rail", (abs(t[5] - t[1]) * .8, .035, .035), ((t[1] + t[5]) / 2, s * cab["wt"] * .84, cab["h"] - .012), "trim", .012))

    # Cabin interior, visible through the glass and used by the cockpit camera.
    inn = []
    seat_y = .37
    fxs = b[2] + .10 if not cargo else b[2] + .15
    rows = [fxs] + ([fxs - .88] if sp["seats"] == 5 else [])
    for x in rows:
        for s in (1, -1):
            inn.append(box("sb", (.50, .48, .16), (x, s * seat_y, floor + .24), "seat", .055))
            low = .16 if name == "coupe" else 0
            inn.append(box("sk", (.14, .46, .60), (x - .29, s * seat_y, floor + .55 - low), "seat", .055, (0, math.radians(-13), 0)))
            inn.append(box("sh", (.09, .25, .17), (x - .39, s * seat_y, floor + .95 - low), "seat", .04, (0, math.radians(-8), 0)))
    dx = b[0] - .20
    inn.append(box("dash", (.42, cab["wb"] * 1.80, .22), (dx, 0, cab["z"] - .07), "interior", .06))
    inn.append(box("cluster", (.10, .34, .10), (dx - .22, seat_y, cab["z"] + .03), "interior", .03))
    inn.append(box("gauge", (.01, .29, .07), (dx - .275, seat_y, cab["z"] + .035), "screen", .004))
    inn.append(box("tablet", (.015, .26, .15), (dx - .235, 0, cab["z"] + .03), "screen", .006))
    inn.append(box("console", (.95, .20, .20), (fxs + .25, 0, floor + .20), "interior", .04))
    # A second copy of the shell with the driver's door cut free, shown only while
    # someone gets in or out. Ordinary cars keep the cheaper one-piece body.
    shell = join("Body", [body, top] + ext)
    open_ = shell.copy(); open_.data = shell.data.copy(); open_.name = open_.data.name = "BodyOpen"
    bpy.context.scene.collection.objects.link(open_)
    x0, x1 = seams[0], seams[1]
    ztop = cab["z"] + (cab["h"] - cab["z"]) * .90
    def is_door(c):
        w = cab["wb"] + (cab["wt"] - cab["wb"]) * min(1, max(0, (c.z - cab["z"]) / (cab["h"] - cab["z"])))
        return x1 < c.x < x0 and zs0 < c.z < ztop and c.y > w * .80
    bm = bmesh.new(); bm.from_mesh(open_.data)
    for co, no in (((x0, 0, 0), (1, 0, 0)), ((x1, 0, 0), (1, 0, 0)), ((0, 0, zs0), (0, 0, 1)), ((0, 0, ztop), (0, 0, 1))):
        fs = [f for f in bm.faces if f.calc_center_median().y > cab["wt"] * .6]
        bmesh.ops.bisect_plane(bm, geom=fs + list({e for f in fs for e in f.edges}) + list({v for f in fs for v in f.verts}), plane_co=co, plane_no=no)
    bm.normal_update()
    dm = bm.copy()
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if is_door(f.calc_center_median())], context="FACES")
    bmesh.ops.delete(dm, geom=[f for f in dm.faces if not is_door(f.calc_center_median())], context="FACES")
    door = open_.copy(); door.data = open_.data.copy(); door.name = door.data.name = "DoorL"
    bpy.context.scene.collection.objects.link(door)
    bm.to_mesh(open_.data); dm.to_mesh(door.data); bm.free(); dm.free()
    hinge = Vector((x0, st[5][3] * .96, 0))
    door.data.transform(Matrix.Translation(-hinge)); door.location = hinge
    smooth(open_); smooth(door)
    cabin = join("Cabin", inn)
    smooth(shell); smooth(cabin)

    sw = [lathe("swr", [(.185 + .016 * math.cos(a), .016 * math.sin(a)) for a in (2 * math.pi * k / 10 for k in range(11))], "interior", 32)]
    sw.append(box("swh", (.13, .04, .10), (0, 0, 0), "interior", .02))
    for a in (0, 180, 270):
        q = box("sws", (.15, .016, .028), (.115, 0, 0), "trim", .006)
        q.data.transform(Matrix.Rotation(math.radians(a), 4, "Y"))
        sw.append(q)
    steer = join("SteeringWheel", sw)
    smooth(steer)
    # Lathe axis is Y; turn it towards the driver and rake it.
    steer.data.transform(Matrix.Rotation(math.pi / 2, 4, "Z"))
    steer.location = (dx - .36, seat_y, cab["z"] - .03)
    steer.rotation_euler = (0, math.radians(24), 0)

    w = wheel(sp, {"coupe": 10, "sedan": 5, "hatch": 6, "suv": 6, "van": 8, "pickup": 6}[name])
    for tag, x, s in (("FL", ax, 1), ("FR", ax, -1), ("RL", -ax, 1), ("RR", -ax, -1)):
        o = w if tag == "FL" else bpy.data.objects.new("x", w.data)
        if o is not w:
            bpy.context.scene.collection.objects.link(o)
        o.name = "Wheel" + tag
        o.location = (x, s * sp["track"] / 2, sp["r"])
        o.rotation_euler = (0, 0, math.pi if s > 0 else 0)
    tri = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in bpy.data.objects if o.type == "MESH")
    print("BUILT", name, "tris", tri)
    if PREVIEW != "-":
        open_.hide_render = door.hide_render = True
        preview(name)
    # Nose +X -> Godot -Z: rotate +90 about Z so the nose is Blender +Y.
    root = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(root)
    for o in list(bpy.data.objects):
        if o.type == "MESH":
            o.parent = root
    root.rotation_euler = (0, 0, math.pi / 2)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), export_format="GLB", use_selection=True, export_yup=True, export_animations=False)
    return dict(wheelbase=sp["base"], track=sp["track"], radius=sp["r"], length=sp["L"], width=round(st[5][3] * 2, 3), height=cab["h"],
                mass=sp["mass"], power_kw=sp["power"], seats=sp["seats"], belt=cab["z"], seat=[-seat_y, round(floor + .32, 3), round(-fxs, 3)],
                eye=[-seat_y, round(min(cab["h"] - .17, floor + 1.0), 3), round(-(fxs - .10), 3)], steer=[-seat_y, round(cab["z"] - .03, 3), round(-(dx - .36), 3)],
                gauge=[-seat_y, round(cab["z"] + .035, 3), round(-(dx - .282), 3)], tablet=[0, round(cab["z"] + .03, 3), round(-(dx - .245), 3)],
                spokes={"coupe": 10, "sedan": 5, "hatch": 6, "suv": 6, "van": 8, "pickup": 6}[name])


def preview(name):
    s = bpy.context.scene
    for k, (loc, rot) in {"a": ((6.2, -5.2, 2.3), None), "b": ((-6.6, -4.6, 2.6), None)}.items():
        cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
        s.collection.objects.link(cam)
        cam.data.lens = 52
        cam.location = loc
        cam.rotation_euler = (Vector((0, 0, .65)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        s.camera = cam
        s.render.engine = "BLENDER_WORKBENCH"
        sh = s.display.shading
        sh.light, sh.color_type, sh.show_cavity, sh.show_specular_highlight = "STUDIO", "MATERIAL", True, True
        s.render.resolution_x, s.render.resolution_y = 640, 360
        s.render.film_transparent = False
        s.view_settings.view_transform = "Standard"
        s.render.filepath = os.path.join(PREVIEW, f"car_{name}_{k}.png")
        bpy.ops.render.render(write_still=True)
        bpy.data.objects.remove(cam)


os.makedirs(OUT, exist_ok=True)
for n in ONLY or SPECS:
    info = build(n)
    with open(os.path.join(OUT, n + ".json"), "w") as fh:
        json.dump(info, fh, indent=1)

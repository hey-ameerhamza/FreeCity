"""Street trees, palms, pines and shrubs: branching trunks + alpha leaf cards.
blender -b --python build_trees.py -- <out dir> <bark.jpg> <palm_bark.jpg> <preview.png|->"""
import bpy, bmesh, sys, os, math, random
import numpy as np
from mathutils import Vector, Matrix
OUT, BARK, PALM, PREVIEW = sys.argv[sys.argv.index("--") + 1:][:4]
bpy.ops.wm.read_homefile(use_empty=True)
os.makedirs(OUT, exist_ok=True)
rng = random.Random(11)


def leaf_texture(name, n, count, shape, base, seed):
    """Paint a leaf cluster: each leaf is an ellipse with a midrib and its own tone."""
    r = np.random.default_rng(seed)
    img = np.zeros((n, n, 4), np.float32)
    img[..., :3] = np.array(base) * .7
    yy, xx = np.mgrid[0:n, 0:n] / n
    for k in range(count):
        t = k / count
        if shape == "broad":
            a = r.uniform(0, 2 * np.pi); d = (1 - t) ** .6 * .43 * r.uniform(.45, 1.08)
            cx, cy = .5 + math.cos(a) * d, .5 + math.sin(a) * d
            ang = a + r.uniform(-.7, .7); L, W = r.uniform(.034, .050), r.uniform(.015, .022)
        elif shape == "needle":
            y = t; s = r.choice([-1, 1]); cx, cy = .5 + s * .13 * (1.05 - y) * 1.6, .06 + y * .86
            ang = s * -.65 + (np.pi if s < 0 else 0) + .3 * s; L, W = .17 * (1.12 - y), .0062
        else:
            y = t; s = 1 if k % 2 else -1; w = math.sin(math.pi * min(1, .15 + y * .9)) * .40
            cx, cy = .5 + s * w * .5, .03 + y * .93
            ang = (0 if s > 0 else math.pi) + s * .55; L, W = w * .56, .011
        dx, dy = xx - cx, yy - cy
        u = dx * math.cos(ang) + dy * math.sin(ang); v = -dx * math.sin(ang) + dy * math.cos(ang)
        m = (np.abs(u) < L) & (np.abs(v) < W * np.clip(1 - (u / L) ** 2, 0, 1) ** .8)
        tone = r.uniform(.62, 1.25) * (.75 + .5 * t)
        c = np.array(base) * tone * np.array([r.uniform(.85, 1.25), 1, r.uniform(.8, 1.1)])
        img[m, :3] = c * (1 - .22 * (np.abs(v[m]) < W * .12))[:, None]
        img[m, 3] = 1
    im = bpy.data.images.new(name, n, n, alpha=True)
    im.pixels.foreach_set(np.clip(img, 0, 1).ravel())
    im.filepath_raw = os.path.join(OUT, name + ".png"); im.file_format = "PNG"; im.save()
    return im


def mat(name, img, cut=False):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = next(x for x in m.node_tree.nodes if x.type == "BSDF_PRINCIPLED")
    t = m.node_tree.nodes.new("ShaderNodeTexImage"); t.image = img
    m.node_tree.links.new(t.outputs[0], b.inputs["Base Color"]); b.inputs["Roughness"].default_value = .85
    if cut:
        g = m.node_tree.nodes.new("ShaderNodeMath"); g.operation = "GREATER_THAN"; g.inputs[1].default_value = .5
        m.node_tree.links.new(t.outputs[1], g.inputs[0]); m.node_tree.links.new(g.outputs[0], b.inputs["Alpha"])
    return m


def load(p):
    i = bpy.data.images.load(p); i.scale(512, 512); i.file_format = "JPEG"; return i


broad = mat("leaves_broad", leaf_texture("leaf_broad", 512, 330, "broad", (.135, .185, .062), 1), True)
needle = mat("leaves_pine", leaf_texture("leaf_pine", 512, 620, "needle", (.085, .125, .068), 2), True)
frond = mat("leaves_palm", leaf_texture("leaf_palm", 512, 92, "frond", (.14, .23, .06), 3), True)
bark, pbark = mat("bark", load(BARK)), mat("bark_palm", load(PALM))


class T:
    def __init__(s):
        s.bm = bmesh.new(); s.uv = s.bm.loops.layers.uv.new(); s.col = s.bm.loops.layers.color.new("Color"); s.normals = {}
    def tube(s, pts, radii, seg):
        rings = []; v0 = 0
        for i, (p, r) in enumerate(zip(pts, radii)):
            d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            q = d.to_track_quat("Z", "Y")
            rings.append([s.bm.verts.new(p + q @ Vector((math.cos(a) * r, math.sin(a) * r, 0))) for a in (2 * math.pi * k / seg for k in range(seg))])
        for i in range(len(rings) - 1):
            l = (pts[i + 1] - pts[i]).length
            for k in range(seg):
                f = s.bm.faces.new((rings[i][k], rings[i][(k + 1) % seg], rings[i + 1][(k + 1) % seg], rings[i + 1][k])); f.smooth = True
                for lp, (u, v) in zip(f.loops, ((k, 0), (k + 1, 0), (k + 1, 1), (k, 1))):
                    lp[s.uv].uv = (u / seg * 2, (v0 + v * l) * .8); lp[s.col] = (1, 1, 1, 0)
            v0 += l
    def card(s, c, x, y, center, mi=1, sway=1.0, shade=1.0):
        vs = [s.bm.verts.new(p) for p in (c - x - y, c + x - y, c + x + y, c - x + y)]
        f = s.bm.faces.new(vs); f.material_index = mi
        for lp, uv in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
            lp[s.uv].uv = uv; lp[s.col] = (shade, shade, shade, sway)
        # Normals point out from the crown so cards shade as one volume.
        for v in vs: s.normals[v] = ((v.co - center) + Vector((0, 0, .6))).normalized()
    def done(s, name, mats):
        me = bpy.data.meshes.new(name); s.bm.verts.index_update(); custom = {v.index: n for v, n in s.normals.items()}
        s.bm.normal_update(); s.bm.to_mesh(me); s.bm.free()
        me.normals_split_custom_set_from_vertices([custom.get(v.index, v.normal.copy()) for v in me.vertices])
        o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o)
        for m in mats: me.materials.append(m)
        print("BUILT", name, len(me.polygons)); return o


def rnd(): return Vector((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0, 1))).normalized()


def broadleaf(name, h, spread, cards, size):
    t = T(); top = Vector((rng.uniform(-.2, .2), rng.uniform(-.2, .2), h * .45))
    t.tube([Vector((0, 0, -.1)), Vector((.02, 0, h * .2)), top], [.20, .14, .11], 9)
    center = Vector((0, 0, h * .66)); tips = []
    for k in range(7):
        a = k * 2.4 + rng.uniform(-.3, .3); up = rng.uniform(.45, 1.0)
        mid = top + Vector((math.cos(a) * spread * .4, math.sin(a) * spread * .4, h * .16 * up))
        end = top + Vector((math.cos(a) * spread * .85, math.sin(a) * spread * .85, h * .42 * up))
        t.tube([top - Vector((0, 0, .25)), mid, end], [.075, .045, .015], 5); tips += [mid.lerp(end, .5), end]
    lobes = [(e + Vector((0, 0, .15)), spread * rng.uniform(.38, .56)) for e in tips[1::2]]
    lobes += [(top + Vector((rng.uniform(-.4, .4) * spread, rng.uniform(-.4, .4) * spread, h * z)), spread * .46) for z in (.24, .38, .50)]
    for k in range(cards):
        # Foliage grows in masses at the ends of the limbs, with gaps between them.
        lc, lr = lobes[k % len(lobes)]
        d = rnd(); d.z = d.z * .8 + .12; r = rng.uniform(.35, 1) ** .5
        c = lc + Vector((d.x, d.y, d.z * .72)) * lr * r
        depth = min(1, max(0, ((c - center).length / spread - .25) / .8)); r = .30 + .70 * depth * (.55 + .45 * max(0, min(1, (c.z - lc.z) / lr + .6)))
        x = rnd(); y = (d * .5 + rnd()).cross(x).normalized(); x = y.cross(x.cross(y)).normalized().cross(y).normalized()
        sz = size * rng.uniform(.75, 1.2); t.card(c, x * sz, y * sz, center, shade=.40 + .60 * r)
    return t.done(name, [bark, broad])


def palm(name, h):
    t = T(); pts = [Vector((math.sin(i / 7 * 1.1) * .5, 0, h * i / 7 - .1)) for i in range(8)]
    t.tube(pts, [.21, .16, .145, .14, .135, .13, .125, .14], 10); top = pts[-1]
    for k in range(20):
        a = k * 2.39996; lift = 1.0 - (k / 20) * 1.35; d = Vector((math.cos(a), math.sin(a), 0)); side = Vector((-d.y, d.x, 0)); prev = top; L = 2.5
        for q in range(4):
            u0, u1 = q / 4, (q + 1) / 4
            nxt = top + d * (L * u1) + Vector((0, 0, lift * L * u1 * .75 - 1.7 * u1 * u1))
            w = .62; vs = [t.bm.verts.new(p) for p in (prev - side * w, prev + side * w, nxt + side * w, nxt - side * w)]
            f = t.bm.faces.new(vs); f.material_index = 1
            for lp, uv in zip(f.loops, ((0, u0), (1, u0), (1, u1), (0, u1))): lp[t.uv].uv = uv; lp[t.col] = (.95, .95, .95, u1)
            for v in vs: t.normals[v] = (Vector((0, 0, 1)) + d * .4).normalized()
            prev = nxt
    return t.done(name, [pbark, frond])


def pine(name, h):
    t = T(); t.tube([Vector((0, 0, -.1)), Vector((0, 0, h * .5)), Vector((0, 0, h))], [.18, .11, .02], 7)
    N = 19
    for lv in range(N):
        z = h * (.14 + .85 * lv / N); R = (1 - lv / (N + .6)) * h * .25 + .12
        for k in range(8 if lv < 13 else 5):
            a = k * 2 * math.pi / (8 if lv < 13 else 5) + lv * .7; d = Vector((math.cos(a), math.sin(a), -.28)).normalized()
            side = Vector((-d.y, d.x, 0)).normalized(); c = Vector((0, 0, z)) + d * R * .5
            # Several small sprays fanned along each bough, drooping at the tips.
            for q, (f, turn) in enumerate(((.30, .5), (.52, -.6), (.70, .35), (.86, -.1))):
                e = (d + side * turn).normalized(); s2 = side - e * side.dot(e); s2.normalize(); L = R * (.34 - .05 * q) + .06
                tilt = Vector((0, 0, rng.uniform(-.35, .35)))
                t.card(Vector((0, 0, z)) + d * R * f + Vector((0, 0, -.10 * f * f * R)), (s2 + tilt).normalized() * L * .62, e * L, Vector((0, 0, z - .8)), sway=.5, shade=(.45 + .55 * f))
    return t.done(name, [bark, needle])


def shrub(name):
    t = T(); c0 = Vector((0, 0, .35))
    for k in range(34):
        d = rnd(); d.z = abs(d.z); c = Vector((d.x * .55, d.y * .55, .12 + d.z * .55)); x = rnd(); y = x.cross(rnd()).normalized()
        t.card(c, x * .34, y * .34, c0, sway=.25, shade=.6 + .4 * d.z)
    return t.done(name, [bark, broad])


objs = [broadleaf("plane_tree", 9.5, 3.1, 260, .74), broadleaf("maple", 7.2, 2.4, 200, .64), palm("palm", 8.5), pine("pine", 11.0), shrub("shrub")]
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "trees.glb"), export_format="GLB", use_selection=True, export_yup=True, export_vertex_color="ACTIVE", export_all_vertex_colors=True, export_animations=False)
for f in ("leaf_broad", "leaf_pine", "leaf_palm"): os.remove(os.path.join(OUT, f + ".png"))
if PREVIEW != "-":
    for i, o in enumerate(objs): o.location.x = i * 6.5
    s = bpy.context.scene; cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); s.collection.objects.link(cam); s.camera = cam
    cam.data.type = "ORTHO"; cam.data.ortho_scale = 33; cam.location = (13, -40, 5.5); cam.rotation_euler = (math.pi / 2, 0, 0)
    s.render.engine = "BLENDER_WORKBENCH"; s.display.shading.color_type = "TEXTURE"; s.render.resolution_x, s.render.resolution_y = 1000, 400
    s.view_settings.view_transform = "Standard"; s.render.filepath = PREVIEW; bpy.ops.render.render(write_still=True)

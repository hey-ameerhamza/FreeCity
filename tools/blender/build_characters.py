"""Builds FreeCity's rigged, clothed characters with MPFB and exports GLB.

blender -b --python build_characters.py -- <mhdata dir> <out dir> <preview dir|-> [name ...]

Exported characters are CC0 under MakeHuman's output exception; the raw
MakeHuman source data is not redistributed.
"""
import os, sys, glob, math
import bpy, numpy as np, addon_utils

args = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT, PREVIEW, ONLY = args[0], args[1], args[2], args[3:]
addon_utils.enable("bl_ext.user_default.mpfb")
from bl_ext.user_default.mpfb.services.humanservice import HumanService
from bl_ext.user_default.mpfb.services.targetservice import TargetService

# gender, age, muscle, weight, height, race(asian,caucasian,african), skin texture, suit, shoes, hair, eyes
C = {
    "marcus": (1.0, .52, .72, .48, .56, (0, .1, .9), "young_darkskinned_male_diffuse", "male_casualsuit01", "shoes01", "short04", "brown"),
    "elena":  (0.0, .50, .55, .45, .62, (.05, .95, 0), "young_lightskinned_female_diffuse2", "female_casualsuit01", "shoes05", "ponytail01", "green"),
    "kenji":  (1.0, .50, .55, .42, .48, (.95, .05, 0), "young_lightskinned_male_diffuse2", "male_casualsuit04", "shoes03", "short02", "brown"),
    "amara":  (0.0, .52, .55, .48, .60, (0, .05, .95), "young_darkskinned_female_diffuse", "female_casualsuit02", "shoes01", "afro01", "brown"),
    "viktor": (1.0, .72, .55, .62, .55, (0, 1, 0), "middleage_lightskinned_male_diffuse", "male_elegantsuit01", "shoes02", "short03", "grey"),
    "ines":   (0.0, .68, .48, .52, .58, (.3, .7, 0), "middleage_lightskinned_female_diffuse", "female_elegantsuit01", "shoes04", "bob01", "brownlight"),
    "tomas":  (1.0, .60, .75, .60, .53, (.1, .6, .3), "middleage_lightskinned_male_diffuse2", "male_worksuit01", "shoes06", "short01", "brown"),
    "june":   (0.0, .46, .62, .42, .66, (.8, .2, 0), "young_lightskinned_female_diffuse3", "female_sportsuit01", "shoes03", "long01", "brown"),
    "walter": (1.0, .90, .42, .55, .46, (0, .9, .1), "old_lightskinned_male_diffuse", "male_casualsuit05", "shoes02", "short03", "blue"),
    "dara":   (1.0, .46, .58, .40, .52, (.2, .3, .5), "young_darkskinned_male_diffuse", "male_casualsuit06", "shoes03", "short04", "brown"),
}
BUDGET = {"body": 5200, "suit": 5200, "shoes": 1500, "hair": 3600}


def npz_to_obj(folder):
    for f in glob.glob(os.path.join(folder, "*.npz")):
        dst = f[:-4] + ".obj"
        if os.path.exists(dst):
            continue
        z = np.load(f, allow_pickle=False)
        co, vt, fv, fu = z["coord"], z["texco"], z["fvert"], z["fuvs"]
        with open(dst, "w") as o:
            o.writelines("v %.5f %.5f %.5f\n" % tuple(v) for v in co)
            o.writelines("vt %.5f %.5f\n" % tuple(v) for v in vt)
            for a, b in zip(fv, fu):
                idx = list(dict.fromkeys(zip(a.tolist(), b.tolist())))
                seen, keep = set(), []
                for i, u in idx:
                    if i not in seen:
                        seen.add(i)
                        keep.append((i, u))
                o.write("f " + " ".join(f"{i+1}/{u+1}" for i, u in keep) + "\n")


# Printed logos are covered with neighbouring fabric, then the shirt is re-dyed.
# Boxes are x0, y0, x1, y1 on a 420 px grid from the top left; shift is (dx, dy).
GARMENT = {
    "female_casualsuit01": dict(patch=[((296, 62, 368, 132), (-74, 0))], shirt=[(0, 0, 420, 182), (300, 236, 420, 364)], dye=(.17, .27, .22), trim=(.70, .66, .56)),
    "female_casualsuit02": dict(patch=[((296, 62, 368, 132), (-74, 0))], shirt=[(0, 0, 420, 170), (300, 236, 420, 364)], dye=(.66, .43, .12), trim=(.80, .76, .66)),
    "male_casualsuit04": dict(patch=[((206, 40, 262, 98), (0, 56))], shirt=[(0, 0, 420, 166)], dye=(.16, .17, .19), trim=(.42, .43, .45)),
    "male_casualsuit06": dict(patch=[((78, 44, 126, 72), (0, 32)), ((184, 46, 266, 88), (0, 46))], shirt=[(0, 0, 420, 170)], dye=None, trim=None),
}


def redress(img, g):
    n = img.size[0]
    a = np.empty(n * n * 4, dtype=np.float32)
    img.pixels.foreach_get(a)
    a = a.reshape(n, n, 4)[::-1].copy()
    k = n / 420
    for (x0, y0, x1, y1), (dx, dy) in g["patch"]:
        x0, y0, x1, y1, dx, dy = (int(v * k) for v in (x0, y0, x1, y1, dx, dy))
        a[y0:y1, x0:x1] = a[y0 + dy:y1 + dy, x0 + dx:x1 + dx].copy()
    if g["dye"]:
        for box in g["shirt"]:
            x0, y0, x1, y1 = (int(v * k) for v in box)
            r = a[y0:y1, x0:x1, :3]
            blue = r[..., 2] > r[..., 0] * 1.5
            orange = r[..., 0] > r[..., 2] * 1.5
            lum = r.mean(-1, keepdims=True)
            r[blue] = (np.array(g["dye"]) * lum / np.median(lum[blue]))[blue]
            r[orange] = (np.array(g["trim"]) * lum / np.median(lum[orange]))[orange]
    img.pixels.foreach_set(np.clip(a[::-1], 0, 1).astype(np.float32).ravel())


def image(path, size, alpha=False):
    img = bpy.data.images.load(path)
    key = os.path.basename(os.path.dirname(path))
    if key in GARMENT and "diffuse" in path:
        redress(img, GARMENT[key])
    if img.size[0] > size:
        img.scale(size, int(size * img.size[1] / img.size[0]))
    img.file_format = "PNG" if alpha else "JPEG"
    return img


def material(name, diffuse, size, rough, normal=None, alpha=False):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = image(diffuse, size, alpha)
    nt.links.new(t.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = rough
    if alpha:
        m.surface_render_method = "DITHERED"
        # An explicit threshold exports as glTF MASK, which sorts correctly in game.
        g = nt.nodes.new("ShaderNodeMath")
        g.operation = "GREATER_THAN"
        g.inputs[1].default_value = 0.45
        nt.links.new(t.outputs["Alpha"], g.inputs[0])
        nt.links.new(g.outputs[0], bsdf.inputs["Alpha"])
    if normal and os.path.exists(normal):
        n = nt.nodes.new("ShaderNodeTexImage")
        n.image = image(normal, size)
        n.image.colorspace_settings.name = "Non-Color"
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(n.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    return m


def tris(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def freeze(o, budget):
    """Apply shape keys, masks and decimation, keeping the armature modifier."""
    bpy.context.view_layer.objects.active = o
    if o.data.shape_keys:
        TargetService.bake_targets(o)
    for m in list(o.modifiers):
        if m.type == "ARMATURE":
            continue
        if m.type == "MASK":
            _apply(o, m.name)
        else:
            o.modifiers.remove(m)
    n = tris(o)
    if n > budget:
        d = o.modifiers.new("dec", "DECIMATE")
        d.ratio = budget / n
        _apply(o, "dec")


def _apply(o, name):
    with bpy.context.temp_override(object=o, active_object=o, selected_objects=[o]):
        while o.modifiers[0].name != name:
            bpy.ops.object.modifier_move_up(modifier=name)
        bpy.ops.object.modifier_apply(modifier=name)


def build(name, spec):
    gender, age, muscle, weight, height, race, skin, suit, shoes, hair, eyes = spec
    bpy.ops.wm.read_homefile(use_empty=True)
    macro = TargetService.get_default_macro_info_dict()
    macro.update(gender=gender, age=age, muscle=muscle, weight=weight, height=height, proportions=.72)
    macro["race"] = dict(zip(("asian", "caucasian", "african"), race))
    body = HumanService.create_human(macro_detail_dict=macro)
    rig = HumanService.add_builtin_rig(body, "game_engine")
    parts = {"body": body}
    for key, folder, fname, kind in (
        ("suit", "clothes/" + suit, suit, "Clothes"), ("shoes", "clothes/" + shoes, shoes, "Clothes"),
        ("hair", "hair/" + hair, hair, "Hair"), ("eyes", "eyes/low-poly", "low-poly", "Eyes"),
        ("brows", "eyebrows/eyebrow00%d" % (1 + sum(map(ord, name)) % 9), None, "Eyebrows"),
        ("lashes", "eyelashes/eyelashes0%d" % (1 + len(name) % 4), None, "Eyelashes")):
        d = os.path.join(SRC, folder)
        npz_to_obj(d)
        clo = glob.glob(os.path.join(d, (fname or "*") + ".mhclo"))[0]
        parts[key] = HumanService.add_mhclo_asset(clo, body, asset_type=kind, subdiv_levels=0, material_type="MAKESKIN")

    def tex(kind, folder, suffix):
        p = os.path.join(SRC, kind, folder, folder + suffix)
        if os.path.exists(p) or "normal" in suffix:
            return p
        return next(q for q in sorted(glob.glob(os.path.join(SRC, kind, folder, "*.png"))) if "normal" not in q and "_ao" not in q)

    mats = {
        "body": material("skin", os.path.join(SRC, "skins/textures", skin + ".png"), 1024, .52),
        "suit": material("suit", tex("clothes", suit, "_diffuse.png"), 1024, .82, tex("clothes", suit, "_normal.png")),
        "shoes": material("shoes", tex("clothes", shoes, "_diffuse.png"), 512, .55, tex("clothes", shoes, "_normal.png")),
        "hair": material("hair", tex("hair", hair, "_diffuse.png"), 1024, .58, None, True),
        "eyes": material("eyes", os.path.join(SRC, "eyes/materials", eyes + "_eye.png"), 256, .12),
    }
    for k in ("brows", "lashes"):
        f = os.path.dirname(glob.glob(os.path.join(SRC, "eyebrows" if k == "brows" else "eyelashes", "*0%d" % ((1 + sum(map(ord, name)) % 9) if k == "brows" else (1 + len(name) % 4)), "*.mhclo"))[0])
        png = [p for p in glob.glob(os.path.join(f, "*.png")) if "normal" not in p]
        mats[k] = material(k, png[0], 256, .7, None, True)
    for k, o in parts.items():
        freeze(o, BUDGET.get(k, 900))
        o.data.materials.clear()
        o.data.materials.append(mats[k])
        for p in o.data.polygons:
            p.material_index = 0
            p.use_smooth = True
        o.name = o.data.name = k
        # Four influences per vertex is what the engine skins with.
        with bpy.context.temp_override(object=o, active_object=o, selected_objects=[o]):
            bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
    rig.name = "Armature"
    print("BUILT", name, {k: tris(o) for k, o in parts.items()}, "height %.2f" % max((body.matrix_world @ v.co).z for v in body.data.vertices))
    if PREVIEW != "-":
        preview(name)
    for o in list(bpy.data.objects):
        o.select_set(o is rig or o in parts.values())
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), export_format="GLB", use_selection=True,
                              export_animations=False, export_image_format="AUTO", export_yup=True, export_apply=False)


def preview(name):
    s = bpy.context.scene
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    s.collection.objects.link(cam)
    cam.data.lens = 70
    cam.location = (1.1, -5.4, 1.25)
    cam.rotation_euler = (math.radians(86.5), 0, math.radians(11.5))
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    s.collection.objects.link(sun)
    sun.rotation_euler = (math.radians(50), 0, math.radians(30))
    sun.data.energy = 3
    s.world = bpy.data.worlds.new("w")
    s.world.use_nodes = True
    s.world.node_tree.nodes["Background"].inputs[0].default_value = (.55, .6, .68, 1)
    s.camera = cam
    s.render.engine = "BLENDER_WORKBENCH"
    s.display.shading.light = "STUDIO"
    s.display.shading.color_type = "TEXTURE"
    s.render.resolution_x, s.render.resolution_y = 360, 640
    s.view_settings.view_transform = "Standard"
    s.render.filepath = os.path.join(PREVIEW, name + ".png")
    bpy.ops.render.render(write_still=True)
    for o in (cam, sun):
        bpy.data.objects.remove(o)


os.makedirs(OUT, exist_ok=True)
for n in ONLY or C:
    build(n, C[n])

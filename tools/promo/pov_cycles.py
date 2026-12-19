"""Renders pov_pro.py's scene bundle with Blender's Cycles path tracer.
Runs under a Python with Blender's module (bpy) and OpenEXR:

    BPY_PYTHON tools/promo/pov_cycles.py BUNDLE OUT.npz [SAMPLES]

BUNDLE is pov_pro.py's folder (scene.json, an .npz per object, the maps);
OUT.npz gets "beauty" (linear radiance, the units the trailer's light
uses: a white face under light of strength E looks E) and "position" (the
world point each pixel shows, in game coordinates; inf where nothing).

Game coordinates are Y up; Blender's are Z up: (x, y, z) -> (x, -z, y).
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector

BUNDLE = Path(sys.argv[1])
OUT = Path(sys.argv[2])
S = json.loads((BUNDLE / "scene.json").read_text())
if len(sys.argv) > 3:  # a quick look with fewer samples
    S["samples"] = int(sys.argv[3])


def g2b(p) -> np.ndarray:
    p = np.asarray(p, np.float64)
    return np.stack([p[..., 0], -p[..., 2], p[..., 1]], -1)


def b2g(p) -> np.ndarray:
    p = np.asarray(p, np.float64)
    return np.stack([p[..., 0], p[..., 2], -p[..., 1]], -1)


# ------------------------------------------------------------------ meshes
def mesh_object(name: str, tris, uv=None, vn=None, col=None):
    T = len(tris)
    me = bpy.data.meshes.new(name)
    me.vertices.add(T * 3)
    me.vertices.foreach_set("co", g2b(np.asarray(tris).reshape(-1, 3)).astype(np.float32).ravel())
    me.loops.add(T * 3)
    me.loops.foreach_set("vertex_index", np.arange(T * 3, dtype=np.int32))
    me.polygons.add(T)
    me.polygons.foreach_set("loop_start", np.arange(0, T * 3, 3, dtype=np.int32))
    if uv is not None:
        layer = me.uv_layers.new(name="UVMap")
        layer.data.foreach_set("uv", np.asarray(uv, np.float32).reshape(-1, 2).ravel())
    if col is not None:
        attr = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        c = np.asarray(col, np.float32).reshape(-1, 3)
        attr.data.foreach_set("color", np.concatenate([c, np.ones((len(c), 1), np.float32)], 1).ravel())
    me.update(calc_edges=True)
    me.validate()
    if vn is not None:
        n = g2b(np.asarray(vn, np.float64).reshape(-1, 3))
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        me.polygons.foreach_set("use_smooth", np.ones(T, bool))
        me.normals_split_custom_set(n.tolist())
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


# ------------------------------------------------------------------ nodes
def node(nt, kind: str, **props):
    n = nt.nodes.new(kind)
    for k, v in props.items():
        setattr(n, k, v)
    return n


def image(path: str, colour: bool):
    img = bpy.data.images.load(str(BUNDLE / path), check_existing=True)
    img.colorspace_settings.name = "sRGB" if colour else "Non-Color"
    return img


def tex(nt, path: str, colour: bool, interp: str = "Cubic"):
    return node(nt, "ShaderNodeTexImage", image=image(path, colour), interpolation=interp)


def multiply(nt, a, rgb):
    m = node(nt, "ShaderNodeVectorMath", operation="MULTIPLY")
    nt.links.new(a, m.inputs[0])
    m.inputs[1].default_value = rgb
    return m.outputs["Vector"]


def new_material(name: str):
    m = bpy.data.materials.new(name)
    try:
        m.use_nodes = True
    except AttributeError:
        pass
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = node(nt, "ShaderNodeOutputMaterial")
    return m, nt, out


def surface(name: str, rec: dict):
    """A Principled BSDF from the record's maps, with the bevel, relief and
    coat for this picture."""
    m, nt, out = new_material(name)
    kind = rec["kind"]
    if kind == "glow":
        attr = node(nt, "ShaderNodeAttribute", attribute_name="Col")
        em = node(nt, "ShaderNodeEmission")
        nt.links.new(attr.outputs["Color"], em.inputs["Color"])
        em.inputs["Strength"].default_value = rec["neon"]
        nt.links.new(em.outputs[0], out.inputs["Surface"])
        return m
    if kind == "sheet":
        t = tex(nt, rec["image"], True, "Linear")
        t.extension = "EXTEND"
        em = node(nt, "ShaderNodeEmission")
        nt.links.new(t.outputs["Color"], em.inputs["Color"])
        nt.links.new(em.outputs[0], out.inputs["Surface"])
        return m
    b = node(nt, "ShaderNodeBsdfPrincipled")
    nt.links.new(b.outputs[0], out.inputs["Surface"])
    normal = None
    if kind == "maps":
        c = tex(nt, rec["Color"], True)
        base = c.outputs["Color"]
        if abs(rec["dim"] - 1) > 1e-6:
            base = multiply(nt, base, (rec["dim"],) * 3)
        nt.links.new(base, b.inputs["Base Color"])
        if "Roughness" in rec:
            nt.links.new(tex(nt, rec["Roughness"], False).outputs["Color"], b.inputs["Roughness"])
        else:
            b.inputs["Roughness"].default_value = 0.8
        if "Metalness" in rec:
            nt.links.new(tex(nt, rec["Metalness"], False).outputs["Color"], b.inputs["Metallic"])
        if "Normal" in rec:
            nm = node(nt, "ShaderNodeNormalMap", uv_map="UVMap")
            nt.links.new(tex(nt, rec["Normal"], False).outputs["Color"], nm.inputs["Color"])
            normal = nm.outputs["Normal"]
        if "Emissive" in rec and rec["strength"] > 0:
            e = tex(nt, rec["Emissive"], False)
            nt.links.new(multiply(nt, e.outputs["Color"], rec["tint"]), b.inputs["Emission Color"])
            b.inputs["Emission Strength"].default_value = rec["strength"]
    elif kind == "tex":
        c = tex(nt, rec["image"], True)
        nt.links.new(multiply(nt, c.outputs["Color"], rec["color"]), b.inputs["Base Color"])
        b.inputs["Roughness"].default_value = rec["rough"]
    elif kind == "flat":
        attr = node(nt, "ShaderNodeAttribute", attribute_name="Col")
        nt.links.new(attr.outputs["Color"], b.inputs["Base Color"])
        b.inputs["Roughness"].default_value = rec["rough"]
    elif kind == "court":
        attr = node(nt, "ShaderNodeAttribute", attribute_name="Col")
        t = tex(nt, rec["atlas"], True, "Linear")
        mul = node(nt, "ShaderNodeVectorMath", operation="MULTIPLY")
        nt.links.new(attr.outputs["Color"], mul.inputs[0])
        nt.links.new(t.outputs["Color"], mul.inputs[1])
        nt.links.new(mul.outputs["Vector"], b.inputs["Base Color"])
        b.inputs["Roughness"].default_value = rec["rough"]
        # relief from the painted atlas: its light and dark as height
        bump = node(nt, "ShaderNodeBump")
        bump.inputs["Strength"].default_value = 0.35
        bump.inputs["Distance"].default_value = 0.03
        bw = node(nt, "ShaderNodeRGBToBW")
        nt.links.new(t.outputs["Color"], bw.inputs[0])
        nt.links.new(bw.outputs[0], bump.inputs["Height"])
        normal = bump.outputs["Normal"]
    if rec.get("coat"):
        w, r = rec["coat"]
        b.inputs["Coat Weight"].default_value = w
        b.inputs["Coat Roughness"].default_value = r
        if normal is not None:
            nt.links.new(normal, b.inputs["Coat Normal"])
    if rec.get("bevel", 0) > 0:
        bv = node(nt, "ShaderNodeBevel", samples=8)
        bv.inputs["Radius"].default_value = rec["bevel"]
        if normal is not None:
            nt.links.new(normal, bv.inputs["Normal"])
        normal = bv.outputs["Normal"]
    if normal is not None:
        nt.links.new(normal, b.inputs["Normal"])
    return m


# ------------------------------------------------------------------ world
def world(w: dict):
    wd = bpy.data.worlds.new("Sky")
    bpy.context.scene.world = wd
    try:
        wd.use_nodes = True
    except AttributeError:
        pass
    nt = wd.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = node(nt, "ShaderNodeOutputWorld")
    tc = node(nt, "ShaderNodeTexCoord")
    sep = node(nt, "ShaderNodeSeparateXYZ")
    nt.links.new(tc.outputs["Generated"], sep.inputs[0])
    z = sep.outputs["Z"]
    mx = node(nt, "ShaderNodeMath", operation="MAXIMUM")
    nt.links.new(z, mx.inputs[0])
    mx.inputs[1].default_value = 0.0
    sq = node(nt, "ShaderNodeMath", operation="SQRT")
    nt.links.new(mx.outputs[0], sq.inputs[0])

    def lerp(fac, a, b):
        """a + fac (b - a), as vectors."""
        d = node(nt, "ShaderNodeVectorMath", operation="SUBTRACT")
        if isinstance(b, (list, tuple)):
            d.inputs[0].default_value = b
        else:
            nt.links.new(b, d.inputs[0])
        if isinstance(a, (list, tuple)):
            d.inputs[1].default_value = a
        else:
            nt.links.new(a, d.inputs[1])
        s = node(nt, "ShaderNodeVectorMath", operation="SCALE")
        nt.links.new(d.outputs["Vector"], s.inputs[0])
        nt.links.new(fac, s.inputs["Scale"])
        ad = node(nt, "ShaderNodeVectorMath", operation="ADD")
        nt.links.new(s.outputs["Vector"], ad.inputs[0])
        if isinstance(a, (list, tuple)):
            ad.inputs[1].default_value = a
        else:
            nt.links.new(a, ad.inputs[1])
        return ad.outputs["Vector"]

    up = lerp(sq.outputs[0], list(w["horizon"]), list(w["zenith"]))
    above = node(nt, "ShaderNodeMath", operation="GREATER_THAN")
    nt.links.new(z, above.inputs[0])
    above.inputs[1].default_value = 0.0
    sky = lerp(above.outputs[0], list(w["ground"]), up)
    # what diffuse bounces see: the sky at EnvironmentDiffuseScale, plus the
    # Ambient and OutdoorAmbient (occluded where the roofs cover it)
    sc = node(nt, "ShaderNodeVectorMath", operation="SCALE")
    nt.links.new(sky, sc.inputs[0])
    sc.inputs["Scale"].default_value = w["diffuse"]
    ad = node(nt, "ShaderNodeVectorMath", operation="ADD")
    nt.links.new(sc.outputs["Vector"], ad.inputs[0])
    ad.inputs[1].default_value = w["ambient"]
    lp = node(nt, "ShaderNodeLightPath")
    col = lerp(lp.outputs["Is Diffuse Ray"], sky, ad.outputs["Vector"])
    bg = node(nt, "ShaderNodeBackground")
    nt.links.new(col, bg.inputs["Color"])
    nt.links.new(bg.outputs[0], out.inputs["Surface"])


def aim(ob, pos, direction):
    """Places a light (it shines down its local -Z) at pos along direction."""
    ob.location = Vector(g2b(pos).tolist())
    d = Vector(g2b(direction).tolist()).normalized()
    ob.rotation_euler = (-d).to_track_quat("Z", "Y").to_euler()


def roblox_falloff(ld, rng: float) -> None:
    """The light's strength times d^2 (1 - d^2 / range^2)^2: the square law
    cancelled and Roblox's curve put in its place."""
    ld.use_nodes = True
    nt = ld.node_tree
    em = next(n for n in nt.nodes if n.bl_idname == "ShaderNodeEmission")
    fo = node(nt, "ShaderNodeLightFalloff")
    fo.inputs["Strength"].default_value = 1.0
    fo.inputs["Smooth"].default_value = 0.0
    q = fo.outputs["Constant"]  # d^2

    def math_node(op, a, b):
        m = node(nt, "ShaderNodeMath", operation=op)
        for k, v in enumerate((a, b)):
            if isinstance(v, (int, float)):
                m.inputs[k].default_value = v
            else:
                nt.links.new(v, m.inputs[k])
        return m.outputs[0]

    t = math_node("MAXIMUM", math_node("SUBTRACT", 1.0, math_node("DIVIDE", q, rng * rng)), 0.0)
    nt.links.new(math_node("MULTIPLY", q, math_node("MULTIPLY", t, t)), em.inputs["Strength"])
    em.inputs["Color"].default_value = (1, 1, 1, 1)


def lights():
    s = S["sun"]
    ld = bpy.data.lights.new("Sun", "SUN")
    ld.energy = s["strength"]
    ld.color = s["colour"]
    ld.angle = math.radians(s["angle"])
    ob = bpy.data.objects.new("Sun", ld)
    bpy.context.scene.collection.objects.link(ob)
    aim(ob, np.zeros(3), -np.asarray(s["dir"]))
    for k, lt in enumerate(S["lights"]):
        if lt["kind"] == "spot":
            ld = bpy.data.lights.new(f"Key{k}", "SPOT")
            ld.spot_size = math.radians(lt["size"])
            ld.spot_blend = lt["blend"]
        else:
            ld = bpy.data.lights.new(f"Lamp{k}", "POINT")
        ld.energy = lt["power"]
        ld.color = lt["colour"]
        ld.shadow_soft_size = lt["radius"]
        if "range" in lt:
            roblox_falloff(ld, lt["range"])
        ob = bpy.data.objects.new(ld.name, ld)
        bpy.context.scene.collection.objects.link(ob)
        target = np.asarray(lt.get("target", np.asarray(lt["pos"]) - [0, 1, 0]))
        aim(ob, np.asarray(lt["pos"]), target - np.asarray(lt["pos"]))


def camera():
    c = S["camera"]
    eye, look = np.asarray(c["eye"]), np.asarray(c["look"])
    f = look - eye
    f /= np.linalg.norm(f)
    r = np.cross(f, [0, 1, 0])
    r /= np.linalg.norm(r)
    u = np.cross(r, f)
    fb, rb, ub = g2b(f), g2b(r), g2b(u)
    cd = bpy.data.cameras.new("Eye")
    cd.sensor_fit = "VERTICAL"
    cd.sensor_height = 24.0
    cd.lens = 12.0 / math.tan(math.radians(c["fov"]) / 2)
    cd.clip_start, cd.clip_end = 0.05, 2000.0
    cd.dof.use_dof = True
    cd.dof.focus_distance = c["focus"]
    # aperture radius = focal length / (2 f-stop), focal length in metres
    cd.dof.aperture_fstop = (cd.lens / 1000.0) / (2 * c["aperture"])
    ob = bpy.data.objects.new("Eye", cd)
    bpy.context.scene.collection.objects.link(ob)
    M = Matrix(((rb[0], ub[0], -fb[0]), (rb[1], ub[1], -fb[1]), (rb[2], ub[2], -fb[2])))
    ob.matrix_world = Matrix.Translation(Vector(g2b(eye).tolist())) @ M.to_4x4()
    bpy.context.scene.camera = ob


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = {name: surface(name, rec) for name, rec in S["materials"].items()}
    for o in S["objects"]:
        a = np.load(BUNDLE / o["file"])
        ob = mesh_object(o["name"], a["tris"], a["uv"] if "uv" in a else None, a["vn"] if "vn" in a else None,
                         a["col"] if "col" in a else None)
        ob.data.materials.append(mats[o["material"]])
        if o.get("camera_only"):
            ob.visible_diffuse = ob.visible_glossy = ob.visible_transmission = False
            ob.visible_volume_scatter = ob.visible_shadow = False
        if o.get("camera") is False:
            ob.visible_camera = False
        if o.get("shadow") is False:
            ob.visible_shadow = False
        if o.get("lights") is False:  # seen and reflected, lights nothing
            ob.visible_diffuse = False
    world(S["world"])
    lights()
    camera()


def settings(samples: int, denoise: bool) -> None:
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    cy = sc.cycles
    cy.device = "CPU"
    cy.samples = samples
    cy.use_adaptive_sampling = denoise
    cy.adaptive_threshold = 0.006
    cy.use_denoising = denoise
    if denoise:
        cy.denoiser = "OPENIMAGEDENOISE"
        try:
            cy.denoising_input_passes = "RGB_ALBEDO_NORMAL"
            cy.denoising_prefilter = "ACCURATE"
        except (AttributeError, TypeError):
            pass
    cy.max_bounces, cy.diffuse_bounces, cy.glossy_bounces = 10, 4, 4
    cy.transmission_bounces, cy.transparent_max_bounces = 8, 8
    cy.caustics_reflective = cy.caustics_refractive = False
    cy.blur_glossy = 0.5
    cy.sample_clamp_indirect = 8.0
    sc.render.threads_mode = "AUTO"
    c = S["camera"]
    sc.render.resolution_x, sc.render.resolution_y = c["w"], c["h"]
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = False
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    st = sc.render.image_settings
    st.file_format = "OPEN_EXR"
    st.color_depth = "32"
    st.exr_codec = "ZIP"


def shoot(exr: Path) -> np.ndarray:
    """Renders the camera's view to exr; its linear RGB (rows top down)."""
    import OpenEXR

    sc = bpy.context.scene
    sc.render.filepath = str(exr)
    bpy.ops.render.render(write_still=True)
    with OpenEXR.File(str(exr), separate_channels=True) as f:
        ch = f.channels()
        pick = {c: next(n for n in ch if n.split(".")[-1] == c) for c in "RGB"}
        return np.stack([np.asarray(ch[pick[c]].pixels, np.float32) for c in "RGB"], -1)


def render() -> None:
    sc = bpy.context.scene
    settings(S["samples"], True)
    beauty = shoot(OUT.with_name(OUT.stem + "_beauty.exr"))
    # where each pixel's centre lands: every surface as its own position,
    # one sample, a narrow filter, no lens blur
    m, nt, out = new_material("Where")
    geo = node(nt, "ShaderNodeNewGeometry")
    em = node(nt, "ShaderNodeEmission")
    nt.links.new(geo.outputs["Position"], em.inputs["Color"])
    nt.links.new(em.outputs[0], out.inputs["Surface"])
    sc.view_layers[0].material_override = m
    sc.world = None
    sc.camera.data.dof.use_dof = False
    settings(1, False)
    sc.cycles.max_bounces = 0
    sc.render.filter_size = 0.01
    pos = shoot(OUT.with_name(OUT.stem + "_where.exr"))
    hit = np.abs(pos).sum(-1) > 1e-6
    posg = np.where(hit[..., None], b2g(pos), np.inf).astype(np.float32)
    np.savez(OUT, beauty=beauty, position=posg)
    print("wrote", OUT, beauty.shape)


if __name__ == "__main__":
    build()
    render()

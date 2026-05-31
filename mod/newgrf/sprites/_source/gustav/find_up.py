#!/usr/bin/env python3
"""
Sweep candidate orientation rotations and render strict TOP-DOWN
(camera looking straight -Z) for each. Whichever rotation makes the
gun appear as a CLEAN ELONGATED RECTANGLE (the carriage roof) is the
correct one -- because true top-down of an upright gun shows just its
roof outline.

Output: inspect/find_up_<label>.png
"""
import math, os, bpy
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
GLB = os.path.join(HERE, "schwerer_gustav.glb")
OUT = os.path.join(HERE, "inspect"); os.makedirs(OUT, exist_ok=True)

CANDIDATES = [
    ("identity",  Matrix.Identity(4)),
    ("Xplus90",   Matrix.Rotation(math.radians( 90), 4, 'X')),
    ("Xminus90",  Matrix.Rotation(math.radians(-90), 4, 'X')),
    ("Yplus90",   Matrix.Rotation(math.radians( 90), 4, 'Y')),
    ("Yminus90",  Matrix.Rotation(math.radians(-90), 4, 'Y')),
    ("X180",      Matrix.Rotation(math.radians(180), 4, 'X')),
]

for label, R in CANDIDATES:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=GLB)
    for o in [x for x in bpy.context.scene.objects if x.parent is None]:
        o.matrix_local = R @ o.matrix_local
    bpy.context.view_layer.update()

    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    mn = Vector(( 1e30,)*3); mx = Vector((-1e30,)*3)
    for o in meshes:
        for c in o.bound_box:
            w = o.matrix_world @ Vector(c)
            for i in range(3): mn[i] = min(mn[i], w[i]); mx[i] = max(mx[i], w[i])
    ctr = (mn + mx) * 0.5; sz = mx - mn

    # flat shading
    for o in meshes:
        m = bpy.data.materials.new("flat"); m.use_nodes = True
        b = m.node_tree.nodes.get("Principled BSDF")
        b.inputs["Base Color"].default_value = (0.85, 0.85, 0.85, 1)
        b.inputs["Roughness"].default_value = 0.5
        o.data.materials.clear(); o.data.materials.append(m)

    # Camera looking straight DOWN (-Z)
    cd = bpy.data.cameras.new("cam"); cd.type = "ORTHO"
    cd.ortho_scale = max(sz.x, sz.y) * 1.15
    cd.clip_start = 0.1; cd.clip_end = max(sz)*10 + 1000
    cam = bpy.data.objects.new("cam", cd); bpy.context.scene.collection.objects.link(cam)
    cam.location = (ctr.x, ctr.y, ctr.z + max(sz)*3 + 500)
    cam.rotation_euler = (0, 0, 0)  # default camera looks -Z
    bpy.context.scene.camera = cam

    # Soft fill light
    w = bpy.data.worlds.new("w"); bpy.context.scene.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (1,1,1,1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 1.5
    ld = bpy.data.lights.new("L","SUN"); ld.energy = 2.0
    lo = bpy.data.objects.new("L",ld); bpy.context.scene.collection.objects.link(lo)
    lo.rotation_euler = (math.radians(40), math.radians(20), 0)

    sc = bpy.context.scene
    sc.render.engine = "CYCLES"; sc.cycles.samples = 8; sc.cycles.device = "CPU"
    sc.render.resolution_x = 900; sc.render.resolution_y = 900
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "Standard"
    sc.render.filepath = os.path.join(OUT, f"find_up_{label}.png")
    print(f"[find_up] {label}: bbox size=({sz.x:.0f},{sz.y:.0f},{sz.z:.0f})  -> {sc.render.filepath}")
    bpy.ops.render.render(write_still=True)
print("[find_up] done")

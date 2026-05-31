#!/usr/bin/env python3
"""
Render the mesh from a SIDE-PROFILE camera angle under 6 candidate
orientation rotations. User picks which one shows a proper railway-gun
side view (breech rising above carriage, barrel horizontal forward).

Camera: looking along -Y at the centre, ortho. Z up on screen, X right.
"""
import math, os, bpy
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
GLB = os.path.join(HERE, "schwerer_gustav.glb")
OUT = os.path.join(HERE, "inspect"); os.makedirs(OUT, exist_ok=True)

CANDIDATES = [
    ("A_noop_Yup",       Matrix.Identity(4)),
    ("B_Xplus90",        Matrix.Rotation(math.radians( 90), 4, 'X')),
    ("C_Xminus90",       Matrix.Rotation(math.radians(-90), 4, 'X')),
    ("D_X180_upsidedown",Matrix.Rotation(math.radians(180), 4, 'X')),
]

for label, R in CANDIDATES:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=GLB)
    for o in [x for x in bpy.context.scene.objects if x.parent is None]:
        o.matrix_local = R @ o.matrix_local
    bpy.context.view_layer.update()

    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    mn = Vector((1e30,)*3); mx = Vector((-1e30,)*3)
    for o in meshes:
        for c in o.bound_box:
            w = o.matrix_world @ Vector(c)
            for i in range(3): mn[i] = min(mn[i], w[i]); mx[i] = max(mx[i], w[i])
    ctr = (mn + mx) * 0.5; sz = mx - mn

    # Flat grey material
    m = bpy.data.materials.new("g"); m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (0.78, 0.78, 0.80, 1)
    b.inputs["Roughness"].default_value = 0.55
    for o in meshes:
        o.data.materials.clear(); o.data.materials.append(m)

    # ORTHO side camera: look along -Y (camera at +Y, looking toward -Y).
    # Screen-up = world +Z, screen-right = world +X.
    cd = bpy.data.cameras.new("c"); cd.type = "ORTHO"
    cd.ortho_scale = max(sz.x, sz.z) * 1.15
    cd.clip_start = 0.1; cd.clip_end = max(sz)*10 + 1000
    cam = bpy.data.objects.new("c", cd); bpy.context.scene.collection.objects.link(cam)
    cam.location = (ctr.x, ctr.y + max(sz)*3 + 500, ctr.z)
    d = (ctr - Vector(cam.location)).normalized()
    cam.rotation_euler = d.to_track_quat('-Z','Y').to_euler()
    bpy.context.scene.camera = cam

    # Light
    sun_d = bpy.data.lights.new("s","SUN"); sun_d.energy = 5.0
    sun = bpy.data.objects.new("s", sun_d); bpy.context.scene.collection.objects.link(sun)
    sun.rotation_euler = (math.radians(45), math.radians(30), 0)
    # ambient
    sun2_d = bpy.data.lights.new("s2","SUN"); sun2_d.energy = 2.0
    sun2 = bpy.data.objects.new("s2", sun2_d); bpy.context.scene.collection.objects.link(sun2)
    sun2.rotation_euler = (math.radians(-30), math.radians(120), 0)
    w = bpy.data.worlds.new("w"); bpy.context.scene.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.40,0.42,0.45,1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.8

    sc = bpy.context.scene
    sc.render.engine = "CYCLES"; sc.cycles.samples = 16; sc.cycles.device = "CPU"
    sc.render.resolution_x = 1400; sc.render.resolution_y = 600  # wider for long gun
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "Standard"
    sc.render.filepath = os.path.join(OUT, f"find_side_{label}.png")
    print(f"[fs] {label}: bbox=({sz.x:.0f},{sz.y:.0f},{sz.z:.0f}) -> {sc.render.filepath}")
    bpy.ops.render.render(write_still=True)
print("[fs] done")

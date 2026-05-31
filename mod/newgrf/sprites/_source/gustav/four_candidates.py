#!/usr/bin/env python3
"""
Render the trimmed_v2 mesh at 4 candidate X-axis rotations from
production camera. Side-by-side composite for direct visual pick.
"""
import math, os, bpy
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
GLB  = os.path.join(HERE, "schwerer_gustav_trimmed_v2.glb")
OUT  = os.path.join(HERE, "inspect"); os.makedirs(OUT, exist_ok=True)

CANDIDATES = [
    ("A_Identity",  Matrix.Identity(4)),
    ("B_Xplus90",   Matrix.Rotation(math.radians( 90), 4, 'X')),
    ("C_Xminus90",  Matrix.Rotation(math.radians(-90), 4, 'X')),
    ("D_X180",      Matrix.Rotation(math.radians(180), 4, 'X')),
]

CAM_AZ, CAM_EL = 45.0, 30.0

for label, R in CANDIDATES:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=GLB)
    for o in [x for x in bpy.context.scene.objects if x.parent is None]:
        o.matrix_local = R @ o.matrix_local
    bpy.context.view_layer.update()

    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    mn = Vector((1e30,)*3); mx = Vector((-1e30,)*3)
    for o in meshes:
        for v in o.data.vertices:
            w = o.matrix_world @ v.co
            for i in range(3): mn[i]=min(mn[i],w[i]); mx[i]=max(mx[i],w[i])
    ctr = (mn + mx)*0.5; sz = mx - mn

    # Plain grey
    m = bpy.data.materials.new("g"); m.use_nodes=True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (0.78, 0.78, 0.80, 1)
    for o in meshes: o.data.materials.clear(); o.data.materials.append(m)

    # Production camera
    cd = bpy.data.cameras.new("c"); cd.type="ORTHO"
    cd.ortho_scale = max(sz)*1.25
    cd.clip_start = 0.1; cd.clip_end = max(sz)*10 + 1000
    cam = bpy.data.objects.new("c", cd); bpy.context.scene.collection.objects.link(cam)
    az = math.radians(CAM_AZ); el = math.radians(CAM_EL)
    cam_dir = Vector((math.cos(el)*math.sin(az), -math.cos(el)*math.cos(az), math.sin(el)))
    cam.location = ctr + cam_dir * (max(sz)*5 + 500)
    look = (ctr - cam.location).normalized()
    cam.rotation_euler = look.to_track_quat('-Z','Y').to_euler()
    bpy.context.scene.camera = cam

    # Sun
    sd = bpy.data.lights.new("s","SUN"); sd.energy = 4
    sun = bpy.data.objects.new("s", sd); bpy.context.scene.collection.objects.link(sun)
    sun.rotation_euler = (math.radians(50), math.radians(30), 0)
    w = bpy.data.worlds.new("w"); bpy.context.scene.world=w; w.use_nodes=True
    w.node_tree.nodes["Background"].inputs[0].default_value=(0.18,0.18,0.20,1)
    w.node_tree.nodes["Background"].inputs[1].default_value=0.5

    sc = bpy.context.scene
    sc.render.engine="CYCLES"; sc.cycles.samples=24; sc.cycles.device="CPU"
    sc.render.resolution_x=800; sc.render.resolution_y=800
    sc.render.image_settings.file_format="PNG"
    sc.view_settings.view_transform="Standard"
    sc.render.filepath = os.path.join(OUT, f"four_{label}.png")
    print(f"[four] {label}: bbox size=({sz.x:.0f},{sz.y:.0f},{sz.z:.0f})")
    bpy.ops.render.render(write_still=True)
print("[four] done")

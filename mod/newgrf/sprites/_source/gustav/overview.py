#!/usr/bin/env python3
"""
Quick orthographic overviews of the Gustav mesh AS-IS (no loose-parts
separation -- that operator hangs on fused meshes). Renders three
shots with the mesh's local axes drawn as coloured arrows, plus a
world coordinate grid, so we can answer:
  - which source axis is "up"?
  - which axis is the barrel?
  - where (in mesh coords) do the unwanted parts (rails, figure,
    trailing wagons) sit so we can crop them by bounding box?

Output: mod/newgrf/sprites/_source/gustav/inspect/
  overview_topZ.png    (looking down -Z, sees X-Y plane)
  overview_frontY.png  (looking along +Y, sees X-Z plane)
  overview_sideX.png   (looking along -X, sees Y-Z plane)
"""
import math, os
import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
GLB = os.path.join(HERE, "schwerer_gustav_trimmed.glb")
OUT = os.path.join(HERE, "inspect"); os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)

# Source authored Y-up; prepend +90deg X to ROOT matrix_local so old +Y -> new +Z.
# (rotation_euler is ignored because glTF transforms are stored as quaternions.)
from mathutils import Matrix
# +Y_src is anatomical up, muzzle at -X_src. R = Rz(180) @ Rx(90) brings
# up to +Z_world and muzzle to +X_world (so the gun "faces" +X).
_orient = Matrix.Rotation(math.radians(45), 4, 'Z')  # 45deg yaw about arrow (world Z)
for o in [x for x in bpy.context.scene.objects if x.parent is None]:
    o.matrix_local = _orient @ o.matrix_local
bpy.context.view_layer.update()
meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
# World bbox
mn = Vector(( 1e30,)*3); mx = Vector((-1e30,)*3)
for o in meshes:
    for c in o.bound_box:
        w = o.matrix_world @ Vector(c)
        for i in range(3): mn[i] = min(mn[i], w[i]); mx[i] = max(mx[i], w[i])
ctr = (mn + mx) * 0.5
sz  = mx - mn
print(f"[overview] bbox min={tuple(round(v,1) for v in mn)} "
      f"max={tuple(round(v,1) for v in mx)} size={tuple(round(v,1) for v in sz)}")

# Lit basic material so the mesh isn't black
for o in meshes:
    m = bpy.data.materials.new("flat"); m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    if b:
        b.inputs["Base Color"].default_value = (0.75, 0.75, 0.8, 1)
        b.inputs["Roughness"].default_value = 0.6
    o.data.materials.clear(); o.data.materials.append(m)

# RGB axis arrows at world origin (the mesh's own coord origin), each
# 1.2x the mesh bbox so they read clearly: X=red, Y=green, Z=blue.
def add_axis(name, vec, rgb):
    bpy.ops.mesh.primitive_cylinder_add(radius=max(sz)*0.012,
                                        depth=max(sz)*1.2,
                                        location=(0,0,0))
    o = bpy.context.active_object
    o.name = name
    o.location = Vector(vec) * (max(sz)*0.6)
    # align Z axis of cyl with vec
    z = Vector((0,0,1)); v = Vector(vec).normalized()
    if (z-v).length > 1e-6:
        ax = z.cross(v); ang = z.angle(v)
        o.rotation_mode = "AXIS_ANGLE"
        o.rotation_axis_angle = (ang, ax.x, ax.y, ax.z)
    m = bpy.data.materials.new(f"mat_{name}"); m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Emission Color"].default_value = (*rgb, 1)
    b.inputs["Emission Strength"].default_value = 2.0
    o.data.materials.append(m)

add_axis("axisX", (1,0,0), (1.0, 0.15, 0.15))
add_axis("axisY", (0,1,0), (0.15, 1.0, 0.15))
add_axis("axisZ", (0,0,1), (0.20, 0.25, 1.0))

def add_cam(name, loc, look_at):
    cd = bpy.data.cameras.new(name); cd.type = "ORTHO"
    cd.ortho_scale = max(sz) * 1.4
    cd.clip_start = 0.1; cd.clip_end = max(sz)*10 + 1000
    co = bpy.data.objects.new(name, cd); bpy.context.scene.collection.objects.link(co)
    co.location = loc
    d = (Vector(look_at) - Vector(loc)).normalized()
    co.rotation_euler = d.to_track_quat('-Z','Y').to_euler()
    return co

dist = max(sz) * 3 + 500
cam_topZ    = add_cam("topZ",    (ctr.x, ctr.y, ctr.z + dist), ctr)   # look -Z
cam_frontY  = add_cam("frontY",  (ctr.x, ctr.y - dist, ctr.z), ctr)   # look +Y
cam_sideX   = add_cam("sideX",   (ctr.x + dist, ctr.y, ctr.z), ctr)   # look -X

# Three-point soft lighting
for loc, en in [( (dist,-dist,dist), 3), ((-dist,-dist,dist*0.6), 1.5), ((0,dist,dist*0.4), 1.0)]:
    ld = bpy.data.lights.new("L","SUN"); ld.energy = en * 0.4  # was blowing highlights
    lo = bpy.data.objects.new("L",ld); bpy.context.scene.collection.objects.link(lo)
    d = (-Vector(loc)).normalized(); lo.rotation_euler = d.to_track_quat('-Z','Y').to_euler()

w = bpy.data.worlds.new("w"); bpy.context.scene.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.18,0.18,0.20,1)
w.node_tree.nodes["Background"].inputs[1].default_value = 0.25  # dimmer; prior was blowing out the mesh

sc = bpy.context.scene
sc.render.engine = "CYCLES"; sc.cycles.samples = 16; sc.cycles.device = "CPU"
sc.render.resolution_x = 1200; sc.render.resolution_y = 1200
sc.render.image_settings.file_format = "PNG"
sc.view_settings.view_transform = "Standard"

for name, cam in [("topZ", cam_topZ), ("frontY", cam_frontY), ("sideX", cam_sideX)]:
    sc.camera = cam
    sc.render.filepath = os.path.join(OUT, f"overview_{name}.png")
    print(f"[overview] render {sc.render.filepath}")
    bpy.ops.render.render(write_still=True)
print("[overview] done")

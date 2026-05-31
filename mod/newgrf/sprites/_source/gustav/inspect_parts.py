#!/usr/bin/env python3
"""
Headless Blender inspection of the imported Gustav mesh:
  1. Import the glb.
  2. Separate by loose parts (mesh has 1 material but may be many
     disconnected vertex islands -- rails, figure, wagons, gun, etc.).
  3. Print each part's vertex count + world-space bbox.
  4. Render two overview shots (top-down and front-on, orthographic)
     with each part tinted a distinct flat colour, so we can SEE the
     decomposition and pick which parts to keep.

Run:
    /Applications/Blender.app/Contents/MacOS/Blender --background \
        --python mod/newgrf/sprites/_source/gustav/inspect_parts.py
"""
import math, os, colorsys
import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
GLB = os.path.join(HERE, "schwerer_gustav.glb")
OUT = os.path.join(HERE, "inspect")
os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)

# Select all meshes and split by loose parts
meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
for o in meshes:
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.separate(type="LOOSE")
bpy.ops.object.mode_set(mode="OBJECT")

parts = [o for o in bpy.context.scene.objects if o.type == "MESH"]
print(f"[inspect] mesh split into {len(parts)} loose parts")

def wbbox(o):
    mn = Vector((1e30,)*3); mx = Vector((-1e30,)*3)
    for c in o.bound_box:
        w = o.matrix_world @ Vector(c)
        for i in range(3):
            mn[i] = min(mn[i], w[i]); mx[i] = max(mx[i], w[i])
    return mn, mx

# Sort biggest-first (by vertex count) and label
parts.sort(key=lambda o: -len(o.data.vertices))
labelled = []
for i, o in enumerate(parts):
    mn, mx = wbbox(o)
    sz = mx - mn
    vc = len(o.data.vertices)
    o.name = f"part_{i:03d}"
    labelled.append((i, o, vc, mn, mx, sz))
    print(f"  part_{i:03d}: verts={vc:6d}  "
          f"min=({mn.x:7.1f},{mn.y:7.1f},{mn.z:7.1f})  "
          f"size=({sz.x:6.1f},{sz.y:6.1f},{sz.z:6.1f})")

# Assign each part a distinct flat material so the overviews are readable.
n = len(parts)
for i, o, *_ in labelled:
    h = (i * 0.61803398875) % 1.0          # golden-ratio hue spread
    r, g, b = colorsys.hsv_to_rgb(h, 0.85, 0.95)
    m = bpy.data.materials.new(f"mat_{i:03d}")
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (r, g, b, 1)
        bsdf.inputs["Roughness"].default_value = 0.7
    o.data.materials.clear()
    o.data.materials.append(m)

# Scene-wide bbox
amn = Vector(( 1e30,)*3); amx = Vector((-1e30,)*3)
for *_, mn, mx, _ in labelled:
    for i in range(3): amn[i] = min(amn[i], mn[i]); amx[i] = max(amx[i], mx[i])
ctr = (amn + amx) * 0.5
sz = amx - amn
print(f"[inspect] scene bbox size {tuple(round(v,1) for v in sz)}  centre {tuple(round(v,1) for v in ctr)}")

# Camera + render
def add_cam(name, loc, look_at):
    cd = bpy.data.cameras.new(name); cd.type = "ORTHO"
    cd.ortho_scale = max(sz) * 1.15
    cd.clip_start = 0.1; cd.clip_end = max(sz) * 10 + 1000
    co = bpy.data.objects.new(name, cd); bpy.context.scene.collection.objects.link(co)
    co.location = loc
    d = (Vector(look_at) - Vector(loc)).normalized()
    co.rotation_euler = d.to_track_quat('-Z','Y').to_euler()
    return co

dist = max(sz) * 3 + 500
cam_top = add_cam("cam_top", (ctr.x, ctr.y, ctr.z + dist), ctr)         # looking straight DOWN (-Z)
cam_front = add_cam("cam_front", (ctr.x, ctr.y - dist, ctr.z), ctr)      # looking along +Y
cam_side  = add_cam("cam_side",  (ctr.x + dist, ctr.y, ctr.z), ctr)      # looking along -X

# Soft world light
w = bpy.data.worlds.new("w"); bpy.context.scene.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (1,1,1,1)
w.node_tree.nodes["Background"].inputs[1].default_value = 1.0

sc = bpy.context.scene
sc.render.engine = "CYCLES"; sc.cycles.samples = 16; sc.cycles.device = "CPU"
sc.render.resolution_x = 1400; sc.render.resolution_y = 1400
sc.render.film_transparent = False
sc.render.image_settings.file_format = "PNG"
sc.view_settings.view_transform = "Standard"

for name, cam in [("top", cam_top), ("front", cam_front), ("side", cam_side)]:
    sc.camera = cam
    sc.render.filepath = os.path.join(OUT, f"overview_{name}.png")
    print(f"[inspect] render {sc.render.filepath}")
    bpy.ops.render.render(write_still=True)

# Dump CSV for later filter scripting
with open(os.path.join(OUT, "parts.csv"), "w") as f:
    f.write("idx,verts,min_x,min_y,min_z,size_x,size_y,size_z\n")
    for i, _o, vc, mn, mx, sz_ in labelled:
        f.write(f"{i},{vc},{mn.x:.2f},{mn.y:.2f},{mn.z:.2f},"
                f"{sz_.x:.2f},{sz_.y:.2f},{sz_.z:.2f}\n")
print("[inspect] done")

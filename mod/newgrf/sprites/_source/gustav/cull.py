#!/usr/bin/env python3
"""
Cull geometry from the orientation-fixed Gustav mesh by spatial bbox,
then render fresh overview + heatmap + debug-az045 views so we can
judge what survived.

Tune the CULL_* parameters at the top, re-run, re-judge. Iterate.

Cull rule:
  KEEP face iff every vertex (in WORLD space, post Rx(90) rotation):
    CULL_X_MIN <= v.x <= CULL_X_MAX
    CULL_Y_MIN <= v.y <= CULL_Y_MAX   (set very wide initially)
    CULL_Z_MIN <= v.z <= CULL_Z_MAX
  Bmesh-based, NOT the hanging mesh.separate operator.
"""
import math, os, bpy, bmesh
from mathutils import Vector, Matrix

# ── PARAMETERS — tune these ──────────────────────────────────────
CULL_X_MIN, CULL_X_MAX = -50.0, 140.0    # tighter: drops left wagons + right trailing wagons
CULL_Y_MIN, CULL_Y_MAX = -100.0, 100.0   # width; full range (post-rot Y is -54..0)
CULL_Z_MIN, CULL_Z_MAX = 8.0, 200.0      # height; drops rail bed + sleepers below z=8

# ── Paths ────────────────────────────────────────────────────────
HERE = os.path.dirname(os.path.abspath(__file__))
GLB  = os.path.join(HERE, "schwerer_gustav.glb")
OUT  = os.path.join(HERE, "inspect"); os.makedirs(OUT, exist_ok=True)

# ── Import + orient ──────────────────────────────────────────────
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)
_orient = Matrix.Identity(4)
for o in [x for x in bpy.context.scene.objects if x.parent is None]:
    o.matrix_local = _orient @ o.matrix_local
bpy.context.view_layer.update()

meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]

# ── Cull ─────────────────────────────────────────────────────────
def in_keep(v_world):
    return (CULL_X_MIN <= v_world.x <= CULL_X_MAX and
            CULL_Y_MIN <= v_world.y <= CULL_Y_MAX and
            CULL_Z_MIN <= v_world.z <= CULL_Z_MAX)

total_before = total_after = 0
for o in meshes:
    bm = bmesh.new(); bm.from_mesh(o.data)
    mw = o.matrix_world
    n_before = len(bm.verts)
    # Mark vertices to delete (those whose WORLD position is outside keep)
    to_del = [v for v in bm.verts if not in_keep(mw @ v.co)]
    bmesh.ops.delete(bm, geom=to_del, context='VERTS')  # also removes touching faces/edges
    n_after = len(bm.verts)
    bm.to_mesh(o.data); bm.free()
    total_before += n_before; total_after += n_after
    print(f"[cull] {o.name}: verts {n_before} -> {n_after}  ({100*n_after/max(1,n_before):.1f}% kept)")

print(f"[cull] total verts {total_before} -> {total_after}  "
      f"({100*total_after/max(1,total_before):.1f}% kept)")
print(f"[cull] bounds kept: X[{CULL_X_MIN},{CULL_X_MAX}]  "
      f"Y[{CULL_Y_MIN},{CULL_Y_MAX}]  Z[{CULL_Z_MIN},{CULL_Z_MAX}]")

# ── Plain grey material for visibility ───────────────────────────
mat = bpy.data.materials.new("grey"); mat.use_nodes = True
b = mat.node_tree.nodes.get("Principled BSDF")
b.inputs["Base Color"].default_value = (0.75,0.75,0.78,1)
b.inputs["Roughness"].default_value = 0.55
for o in meshes:
    o.data.materials.clear(); o.data.materials.append(mat)

# ── Recompute bbox AFTER cull ────────────────────────────────────
mn = Vector(( 1e30,)*3); mx = Vector((-1e30,)*3)
n_corners = 0
for o in meshes:
    for v in o.data.vertices:
        w = o.matrix_world @ v.co
        for i in range(3): mn[i] = min(mn[i], w[i]); mx[i] = max(mx[i], w[i])
        n_corners += 1
ctr = (mn + mx) * 0.5; sz = mx - mn
print(f"[cull] post-cull world bbox  min={tuple(round(v,1) for v in mn)} "
      f"max={tuple(round(v,1) for v in mx)} size={tuple(round(v,1) for v in sz)}")

# ── Render: overview frontY (side profile, with axes) + production az=045 ─
def render(name, cam_loc, ortho_scale, with_axes=False, dimetric_az=None):
    # Camera
    cd = bpy.data.cameras.new(name); cd.type = "ORTHO"
    cd.ortho_scale = ortho_scale
    cd.clip_start = 0.1; cd.clip_end = max(sz)*10 + 1000
    cam = bpy.data.objects.new(name, cd); bpy.context.scene.collection.objects.link(cam)
    cam.location = cam_loc
    d = (ctr - Vector(cam_loc)).normalized()
    cam.rotation_euler = d.to_track_quat('-Z','Y').to_euler()
    bpy.context.scene.camera = cam

    # Sun
    sun_d = bpy.data.lights.new("sun","SUN"); sun_d.energy = 3.0
    sun = bpy.data.objects.new("sun", sun_d); bpy.context.scene.collection.objects.link(sun)
    sun.rotation_euler = (math.radians(50), math.radians(30), 0)

    sc = bpy.context.scene
    sc.render.engine = "CYCLES"; sc.cycles.samples = 24; sc.cycles.device = "CPU"
    sc.render.resolution_x = 1200; sc.render.resolution_y = 1200
    sc.render.film_transparent = False
    sc.view_settings.view_transform = "Standard"
    w = bpy.data.worlds.new("w"); bpy.context.scene.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.18,0.18,0.20,1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.4
    sc.render.filepath = os.path.join(OUT, f"cull_{name}.png")
    print(f"[cull] render {sc.render.filepath}")
    bpy.ops.render.render(write_still=True)

    # Cleanup so next render starts fresh
    bpy.data.objects.remove(cam, do_unlink=True)
    bpy.data.objects.remove(sun, do_unlink=True)

dist = max(sz)*3 + 500
render("frontY", (ctr.x, ctr.y - dist, ctr.z), max(sz)*1.15)
render("topZ",   (ctr.x, ctr.y, ctr.z + dist), max(sz)*1.15)

# Production-camera (yaw45/elev30 dimetric) at model az=45 = the "broadside" E frame
CAM_AZ, CAM_EL = 45.0, 30.0
az = math.radians(CAM_AZ); el = math.radians(CAM_EL)
cam_dir = Vector((math.cos(el)*math.sin(az), -math.cos(el)*math.cos(az), math.sin(el)))
# Rotate model by 45deg about Z first (matches production az=45 frame)
pivot = bpy.data.objects.new("pivot", None); bpy.context.scene.collection.objects.link(pivot)
pivot.location = ctr
for o in meshes:
    o.parent = pivot; o.matrix_parent_inverse = pivot.matrix_world.inverted()
pivot.rotation_euler = (0, 0, math.radians(45))
bpy.context.view_layer.update()
render("dimetric_az045", ctr + cam_dir * (max(sz)*5 + 500), max(sz)*1.25)
print("[cull] done")

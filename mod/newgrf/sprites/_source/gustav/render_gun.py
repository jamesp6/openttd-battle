#!/usr/bin/env python3
"""
Blender headless render of the Schwerer Gustav mesh into 8 directional
sprites at OpenTTD's exact 2:1 dimetric projection.

Source mesh: "Schwerer Gustav railway gun" by Milo Schnack, CC-BY
    https://sketchfab.com/3d-models/schwerer-gustav-railway-gun-26f996707da64e09802469dc6fa46b90
Attribution must ship in the GRF credits (see _source/README.md).

Run (Mac):
    /Applications/Blender.app/Contents/MacOS/Blender --background \
        --python mod/newgrf/sprites/_source/gustav/render_gun.py

Outputs: mod/newgrf/sprites/_source/gustav/render/gun_<az>.png  (RGBA, az in degrees)
where az is the model yaw; 8 frames at 0,45,...,315.

Projection note: orthographic camera, 45 deg yaw, 30 deg elevation.
A flat ground tile then projects 2:1 (width:height) -- the exact
OpenTTD/TTD dimetric (sin(elev)=0.5 => elev=30 deg). The SUN is fixed
in world space; the MODEL rotates for each of the 8 directions, so a
turning vehicle shows a consistent light direction (TTD convention).
"""
import math
import os
import bpy
from mathutils import Vector, Euler

HERE = os.path.dirname(os.path.abspath(__file__))
GLB = os.path.join(HERE, "schwerer_gustav_trimmed.glb")  # user-trimmed, no diagnostic arrow
OUT = os.path.join(HERE, "render")
os.makedirs(OUT, exist_ok=True)

# ── Render settings ──────────────────────────────────────────────
RES = 1024            # square canvas; autocrop/scale happens in the quantise step
SAMPLES = 48          # Cycles CPU samples; mesh is simple, this is plenty
CAM_AZ = 45.0         # camera yaw (deg) -- fixed
CAM_EL = 30.0         # camera elevation (deg) -- the OpenTTD 2:1 angle
SUN_AZ = 60.0         # world light azimuth (deg), fixed across all frames
SUN_EL = 50.0         # world light elevation (deg)

# ── Clean default scene ──────────────────────────────────────────
bpy.ops.wm.read_factory_settings(use_empty=True)

# ── Import mesh ──────────────────────────────────────────────────
bpy.ops.import_scene.gltf(filepath=GLB)
mesh_objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
if not mesh_objs:
    raise RuntimeError("no mesh imported from glb")

# Cull disabled: trimmed source mesh already excludes rails / figure /
# trailing wagons. Keep wide bounds to act as a sanity wide net only.
CULL_X_MIN, CULL_X_MAX = -1e9, 1e9
CULL_Y_MIN, CULL_Y_MAX = -1e9, 1e9
CULL_Z_MIN, CULL_Z_MAX = -1e9, 1e9

# Source-model orientation fix: the mesh was authored Y-up (anatomical
# "up" = +Y), but glTF/Blender treat Z as world-up. Without correction
# the renders come out as top-down (gun lying flat). Prepend a +90 deg
# X-rotation to each ROOT imported node so old +Y -> new +Z.
#
# Notes:
#  - Must compose via matrix_local, not rotation_euler: glTF imports
#    store transforms as quaternions, so rotation_euler is ignored.
#  - Must hit the ROOT (parent=None); rotating leaf meshes rotates in
#    the parent empty's local frame, leaving world orientation unchanged.
from mathutils import Matrix
# Source mesh is glTF Y-up with the muzzle along +X (confirmed via the
# user-supplied side-view screenshot). Rotate +90deg about X so that
# anatomical-up (+Y_src) lands on world +Z, leaving the muzzle on +X:
#   +Y_src -> +Z_world (up)
#   +X_src -> +X_world (muzzle forward; OpenTTD will pick direction
#                       slots from there when the model is yawed)
#   +Z_src -> -Y_world (width across rails)
_orient = Matrix.Rotation(math.radians(90), 4, 'X')  # try Rx(+90) — user called "Progress, arrow aligned with gustav" earlier
for o in [x for x in bpy.context.scene.objects if x.parent is None]:
    o.matrix_local = _orient @ o.matrix_local
bpy.context.view_layer.update()

# Apply the cull (uses bmesh — the bpy operator hangs on this fused mesh).
import bmesh
def _in_keep(v):
    return (CULL_X_MIN <= v.x <= CULL_X_MAX and
            CULL_Y_MIN <= v.y <= CULL_Y_MAX and
            CULL_Z_MIN <= v.z <= CULL_Z_MAX)
for o in mesh_objs:
    bm = bmesh.new(); bm.from_mesh(o.data); mw = o.matrix_world
    n0 = len(bm.verts)
    to_del = [v for v in bm.verts if not _in_keep(mw @ v.co)]
    bmesh.ops.delete(bm, geom=to_del, context='VERTS')
    bm.to_mesh(o.data); bm.free()
    print(f"[render] cull {o.name}: {n0} -> {len(o.data.vertices)} verts")

# Parent everything under one Empty pivot at the model's base centre so we
# can rotate the whole model cleanly for each direction.
def world_bbox(objs):
    mn = Vector(( 1e30,)*3); mx = Vector((-1e30,)*3)
    for o in objs:
        for corner in o.bound_box:
            w = o.matrix_world @ Vector(corner)
            for i in range(3):
                mn[i] = min(mn[i], w[i]); mx[i] = max(mx[i], w[i])
    return mn, mx

mn, mx = world_bbox(mesh_objs)
center = (mn + mx) * 0.5
center.z = mn.z  # pivot at ground level so the gun rotates on its base
size = (mx - mn)
print(f"[render] world bbox min={tuple(round(v,1) for v in mn)} "
      f"max={tuple(round(v,1) for v in mx)} size={tuple(round(v,1) for v in size)}")

pivot = bpy.data.objects.new("pivot", None)
bpy.context.scene.collection.objects.link(pivot)
pivot.location = center
for o in mesh_objs:
    o.parent = pivot
    o.matrix_parent_inverse = pivot.matrix_world.inverted()

# ── Override material: dark steel grey so the final palette-quantised
#    sprite reads darker (sprite was washing out white-grey before).
_dark = bpy.data.materials.new("dark_steel"); _dark.use_nodes = True
_b = _dark.node_tree.nodes.get("Principled BSDF")
_b.inputs["Base Color"].default_value = (0.20, 0.20, 0.22, 1.0)   # was effectively ~0.75 from mesh default
_b.inputs["Roughness"].default_value = 0.65
_b.inputs["Metallic"].default_value = 0.4
for _o in mesh_objs:
    _o.data.materials.clear(); _o.data.materials.append(_dark)

# ── Camera (orthographic, fixed) ─────────────────────────────────
cam_data = bpy.data.cameras.new("cam")
cam_data.type = "ORTHO"
# fit ortho scale to the model's largest screen extent, with margin.
# longest dimension dominates the screen-x; pad generously for the
# oversize barrel and for height projection.
cam_data.ortho_scale = max(size.x, size.y, size.z) * 1.25
cam_data.clip_start = 0.1
cam_data.clip_end = max(size) * 10 + 1000
cam = bpy.data.objects.new("cam", cam_data)
bpy.context.scene.collection.objects.link(cam)

az = math.radians(CAM_AZ); el = math.radians(CAM_EL)
dist = max(size) * 5 + 500
cam_dir = Vector((math.cos(el)*math.sin(az), -math.cos(el)*math.cos(az), math.sin(el)))
cam.location = center + cam_dir * dist
# point camera at center: track -Z to (center - cam.location), up = Z
look = (center - cam.location).normalized()
cam.rotation_euler = look.to_track_quat('-Z', 'Y').to_euler()
bpy.context.scene.camera = cam

# ── Sun (fixed in world) ─────────────────────────────────────────
sun_data = bpy.data.lights.new("sun", type="SUN")
sun_data.energy = 2.5   # was 4; lowered to keep dark material from blowing out
sun = bpy.data.objects.new("sun", sun_data)
bpy.context.scene.collection.objects.link(sun)
saz = math.radians(SUN_AZ); sel = math.radians(SUN_EL)
sun_dir = Vector((math.cos(sel)*math.sin(saz), -math.cos(sel)*math.cos(saz), math.sin(sel)))
sun.rotation_euler = (-sun_dir).to_track_quat('-Z', 'Y').to_euler()
# soft ambient so shadow sides aren't pure black
world = bpy.data.worlds.new("w"); bpy.context.scene.world = world
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.15, 0.16, 0.18, 1.0)
world.node_tree.nodes["Background"].inputs[1].default_value = 0.3

# ── Engine / output ──────────────────────────────────────────────
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.samples = SAMPLES
scene.cycles.device = "CPU"
scene.render.resolution_x = RES
scene.render.resolution_y = RES
scene.render.film_transparent = True
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
scene.view_settings.view_transform = "Standard"  # predictable colours for palette quantise

# ── Render 8 directions (rotate model, sun+cam fixed) ────────────
for i in range(8):
    deg = i * 45
    pivot.rotation_euler = Euler((0, 0, math.radians(deg)), "XYZ")
    bpy.context.view_layer.update()
    scene.render.filepath = os.path.join(OUT, f"gun_{deg:03d}.png")
    print(f"[render] frame az={deg:03d} -> {scene.render.filepath}")
    bpy.ops.render.render(write_still=True)

print("[render] done")

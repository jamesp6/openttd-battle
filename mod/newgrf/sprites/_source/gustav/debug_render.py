#!/usr/bin/env python3
"""
Render ONE frame using the EXACT same camera setup as render_gun.py
(orthographic, yaw=45deg, elev=30deg), but with the source axes drawn
in. If the blue Z axis points up on screen, the model is upright and
the 'on its side' look is purely the squat real-world proportions
being flattened by the dimetric projection.

Output: inspect/debug_az045_axes.png
"""
import math, os, bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
GLB = os.path.join(HERE, "schwerer_gustav_trimmed_v2.glb")
OUT = os.path.join(HERE, "inspect"); os.makedirs(OUT, exist_ok=True)

CAM_AZ, CAM_EL = 45.0, 30.0
SUN_AZ, SUN_EL = 60.0, 50.0

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)
# Orientation fix — same as render_gun.py / overview.py.
from mathutils import Matrix
_orient = Matrix.Rotation(math.radians(-90), 4, 'X')  # test: opposite direction from previous
for o in [x for x in bpy.context.scene.objects if x.parent is None]:
    o.matrix_local = _orient @ o.matrix_local
bpy.context.view_layer.update()
meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]

mn = Vector(( 1e30,)*3); mx = Vector((-1e30,)*3)
for o in meshes:
    for c in o.bound_box:
        w = o.matrix_world @ Vector(c)
        for i in range(3): mn[i] = min(mn[i], w[i]); mx[i] = max(mx[i], w[i])
ctr = (mn + mx) * 0.5; ctr.z = mn.z; sz = mx - mn

pivot = bpy.data.objects.new("pivot", None)
bpy.context.scene.collection.objects.link(pivot); pivot.location = ctr
for o in meshes:
    o.parent = pivot; o.matrix_parent_inverse = pivot.matrix_world.inverted()

# Source-axis arrows (rendered in world frame, NOT under pivot, so they
# stay fixed when the pivot is rotated). Anchor at pivot location.
def add_axis(name, vec, rgb):
    L = max(sz) * 0.75
    bpy.ops.mesh.primitive_cylinder_add(radius=max(sz)*0.012, depth=L)
    o = bpy.context.active_object; o.name = name
    o.location = ctr + Vector(vec) * (L*0.5)
    z = Vector((0,0,1)); v = Vector(vec).normalized()
    if (z-v).length > 1e-6:
        ax = z.cross(v); ang = z.angle(v)
        o.rotation_mode = "AXIS_ANGLE"; o.rotation_axis_angle = (ang, ax.x, ax.y, ax.z)
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Emission Color"].default_value = (*rgb, 1)
    b.inputs["Emission Strength"].default_value = 3.0
    o.data.materials.append(m)

add_axis("axisX", (1,0,0), (1.0, 0.15, 0.15))   # red
add_axis("axisY", (0,1,0), (0.15, 1.0, 0.15))   # green
add_axis("axisZ", (0,0,1), (0.20, 0.25, 1.0))   # blue

cam_data = bpy.data.cameras.new("cam"); cam_data.type = "ORTHO"
cam_data.ortho_scale = max(sz) * 1.25
cam_data.clip_start = 0.1; cam_data.clip_end = max(sz)*10 + 1000
cam = bpy.data.objects.new("cam", cam_data); bpy.context.scene.collection.objects.link(cam)
az = math.radians(CAM_AZ); el = math.radians(CAM_EL)
cam_dir = Vector((math.cos(el)*math.sin(az), -math.cos(el)*math.cos(az), math.sin(el)))
cam.location = ctr + cam_dir * (max(sz)*5 + 500)
look = (ctr - cam.location).normalized()
cam.rotation_euler = look.to_track_quat('-Z','Y').to_euler()
bpy.context.scene.camera = cam

sun_data = bpy.data.lights.new("sun","SUN"); sun_data.energy = 4.0
sun = bpy.data.objects.new("sun", sun_data); bpy.context.scene.collection.objects.link(sun)
saz = math.radians(SUN_AZ); sel = math.radians(SUN_EL)
sun_dir = Vector((math.cos(sel)*math.sin(saz), -math.cos(sel)*math.cos(saz), math.sin(sel)))
sun.rotation_euler = (-sun_dir).to_track_quat('-Z','Y').to_euler()
w = bpy.data.worlds.new("w"); bpy.context.scene.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.35, 0.37, 0.4, 1.0)
w.node_tree.nodes["Background"].inputs[1].default_value = 0.6

sc = bpy.context.scene
sc.render.engine = "CYCLES"; sc.cycles.samples = 32; sc.cycles.device = "CPU"
sc.render.resolution_x = 1024; sc.render.resolution_y = 1024
sc.render.film_transparent = False
sc.view_settings.view_transform = "Standard"
pivot.rotation_euler = (0,0,math.radians(0))   # az=0: raw orientation, no production rotation
sc.render.filepath = os.path.join(OUT, "debug_az045_axes.png")
bpy.ops.render.render(write_still=True)
print("[debug] wrote", sc.render.filepath)

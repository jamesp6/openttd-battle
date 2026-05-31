#!/usr/bin/env python3
"""
Render the orientation-fixed mesh with a Z-height colour ramp (blue =
low / near ground, red = high / roof). Three views: top, front, side.
Tells us where rails sit (lowest Z) vs gun body (mid Z) vs barrel (high
Z), so the next pass can cull by Z-threshold and/or X-range.

Output: inspect/heatmap_<view>.png
"""
import math, os, bpy
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
GLB = os.path.join(HERE, "schwerer_gustav.glb")
OUT = os.path.join(HERE, "inspect"); os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)
# Same orientation fix as render_gun.py
_orient = Matrix.Identity(4)
for o in [x for x in bpy.context.scene.objects if x.parent is None]:
    o.matrix_local = _orient @ o.matrix_local
bpy.context.view_layer.update()

meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
mn = Vector((1e30,)*3); mx = Vector((-1e30,)*3)
for o in meshes:
    for c in o.bound_box:
        w = o.matrix_world @ Vector(c)
        for i in range(3): mn[i] = min(mn[i], w[i]); mx[i] = max(mx[i], w[i])
ctr = (mn + mx) * 0.5; sz = mx - mn
print(f"[heatmap] bbox min={tuple(round(v,1) for v in mn)} "
      f"max={tuple(round(v,1) for v in mx)} size={tuple(round(v,1) for v in sz)}")

# Emission shader keyed off world-Z via ColorRamp: blue at z=mn.z, red at z=mx.z
mat = bpy.data.materials.new("heatZ"); mat.use_nodes = True
nt = mat.node_tree
for n in list(nt.nodes): nt.nodes.remove(n)
geom = nt.nodes.new("ShaderNodeNewGeometry")
sep  = nt.nodes.new("ShaderNodeSeparateXYZ")
mapr = nt.nodes.new("ShaderNodeMapRange")
ramp = nt.nodes.new("ShaderNodeValToRGB")
emit = nt.nodes.new("ShaderNodeEmission")
out  = nt.nodes.new("ShaderNodeOutputMaterial")
nt.links.new(geom.outputs["Position"], sep.inputs["Vector"])
nt.links.new(sep.outputs["Z"], mapr.inputs["Value"])
mapr.inputs["From Min"].default_value = mn.z
mapr.inputs["From Max"].default_value = mx.z
mapr.inputs["To Min"].default_value = 0.0
mapr.inputs["To Max"].default_value = 1.0
nt.links.new(mapr.outputs["Result"], ramp.inputs["Fac"])
# Replace default 2-stop ramp with 5-stop spectrum
cr = ramp.color_ramp
while len(cr.elements) > 1: cr.elements.remove(cr.elements[-1])
cr.elements[0].position = 0.0; cr.elements[0].color = (0.0, 0.1, 1.0, 1)        # deep blue (rails)
for pos, rgb in [(0.25,(0,1,1,1)), (0.5,(0,1,0,1)), (0.75,(1,1,0,1)), (1.0,(1,0,0,1))]:
    e = cr.elements.new(pos); e.color = rgb
nt.links.new(ramp.outputs["Color"], emit.inputs["Color"])
nt.links.new(emit.outputs["Emission"], out.inputs["Surface"])
for o in meshes:
    o.data.materials.clear(); o.data.materials.append(mat)

def add_cam(name, loc):
    cd = bpy.data.cameras.new(name); cd.type = "ORTHO"
    cd.ortho_scale = max(sz) * 1.1
    cd.clip_start = 0.1; cd.clip_end = max(sz)*10 + 1000
    co = bpy.data.objects.new(name, cd); bpy.context.scene.collection.objects.link(co)
    co.location = loc
    d = (ctr - Vector(loc)).normalized()
    co.rotation_euler = d.to_track_quat('-Z','Y').to_euler()
    return co
dist = max(sz)*3 + 500
cams = {"topZ":  (ctr.x, ctr.y, ctr.z + dist),
        "frontY":(ctr.x, ctr.y - dist, ctr.z),
        "sideX": (ctr.x + dist, ctr.y, ctr.z)}

w = bpy.data.worlds.new("w"); bpy.context.scene.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0,0,0,1)
w.node_tree.nodes["Background"].inputs[1].default_value = 0.0

sc = bpy.context.scene
sc.render.engine = "CYCLES"; sc.cycles.samples = 8; sc.cycles.device = "CPU"
sc.render.resolution_x = 1200; sc.render.resolution_y = 1200
sc.render.image_settings.file_format = "PNG"
sc.view_settings.view_transform = "Standard"

for name, loc in cams.items():
    sc.camera = add_cam(name, loc)
    sc.render.filepath = os.path.join(OUT, f"heatmap_{name}.png")
    print(f"[heatmap] render {sc.render.filepath}")
    bpy.ops.render.render(write_still=True)
print("[heatmap] done")

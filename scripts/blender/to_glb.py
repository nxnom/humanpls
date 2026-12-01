# humanpls: convert an .fbx or .blend file to .glb for the 3D viewer.
# blender -b [file.blend] --python to_glb.py -- SRC OUT
import bpy, sys, os
argv = sys.argv[sys.argv.index("--") + 1:]
src, out = argv[0], argv[1]
ext = os.path.splitext(src)[1].lower()
if ext == ".fbx":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=src, automatic_bone_orientation=True)
elif ext != ".blend":
    print("humanpls: unsupported file", src); sys.exit(2)

objs = list(bpy.context.scene.objects)
arms = [o for o in objs if o.type == "ARMATURE"]
shapes = set()
for a in arms:
    for pb in a.pose.bones:
        if pb.custom_shape: shapes.add(pb.custom_shape.name)

def skinned(o):
    if o.type != "MESH" or o.name in shapes: return False
    if any(m.type == "ARMATURE" and m.object in arms for m in o.modifiers): return True
    return o.parent in arms and o.parent_type in ("ARMATURE", "BONE") and len(o.vertex_groups) > 0

keep = arms + [o for o in objs if skinned(o)]
if not [o for o in keep if o.type == "MESH"]:
    # no skinned mesh: a static model. Keep the visible meshes that are not bone shapes.
    keep = arms + [o for o in objs if o.type == "MESH" and o.name not in shapes and o.visible_get()]
    if not keep: keep = [o for o in objs if o.type == "MESH" and o.name not in shapes]

for o in objs:
    try: o.select_set(False)
    except RuntimeError: pass
for o in keep:
    o.hide_set(False); o.hide_viewport = False; o.hide_select = False
    try: o.select_set(True)
    except RuntimeError: pass
if keep: bpy.context.view_layer.objects.active = keep[0]

try: bpy.ops.file.pack_all()
except Exception as e: print("humanpls: pack textures:", e)

args = dict(filepath=out, export_format="GLB", use_selection=True, export_animations=True,
            export_animation_mode="ACTIONS", export_skins=True, export_image_format="AUTO", export_yup=True)
while True:
    try:
        bpy.ops.export_scene.gltf(**args); break
    except TypeError as e:
        # an older Blender does not know one of the arguments: drop it and try again
        bad = [k for k in list(args) if k in str(e) and k not in ("filepath", "export_format")]
        if not bad: raise
        for k in bad: args.pop(k)
print("humanpls: wrote", out, "objects:", ", ".join(o.name for o in keep))

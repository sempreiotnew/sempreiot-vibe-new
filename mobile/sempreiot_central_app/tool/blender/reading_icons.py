# Renders the reading-status icons of a unit's card (reading_status_icon.dart):
# a 3D thermometer and a 3D drop, one PNG per status, into assets/icons/.
#   /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup \
#       --python tool/blender/reading_icons.py -- assets/icons 96
# Colours and fill levels mirror readingLevelColor / readingFillOf: change both.
import bpy, sys, math
from mathutils import Vector

argv = sys.argv[sys.argv.index('--') + 1:]
OUT = argv[0]
SIZE = int(argv[1]) if len(argv) > 1 else 192

def hexc(h):
    h = h.lstrip('#')
    r, g, b = (int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
    lin = lambda c: c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return (lin(r), lin(g), lin(b), 1)

COLORS = {
    'temp_ok': '#52B788', 'temp_high': '#F97316', 'temp_low': '#FACC15',
    'hum_ok': '#60A5FA', 'hum_high': '#F97316', 'hum_low': '#FACC15',
    'temp_alarm': '#EF4444',
}
FILL = {'ok': 0.5, 'high': 1.0, 'low': 0.15, 'alarm': 1.0}

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    for eng in ('BLENDER_EEVEE_NEXT', 'BLENDER_EEVEE'):
        try:
            sc.render.engine = eng
            break
        except TypeError:
            pass
    sc.render.film_transparent = True
    sc.render.resolution_x = sc.render.resolution_y = SIZE
    sc.render.image_settings.file_format = 'PNG'
    sc.render.image_settings.color_mode = 'RGBA'
    sc.view_settings.view_transform = 'Standard'
    w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True
    w.node_tree.nodes['Background'].inputs[0].default_value = (1, 1, 1, 1)
    w.node_tree.nodes['Background'].inputs[1].default_value = 1.0
    cam = bpy.data.cameras.new('c'); cam.type = 'ORTHO'; cam.ortho_scale = 2.95
    co = bpy.data.objects.new('c', cam); sc.collection.objects.link(co); sc.camera = co
    co.location = Vector((1.3, -6, 0.9))
    d = Vector((0, 0, -0.05)) - co.location
    co.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
    for name, loc, energy, size in (('key', (-3, -4, 5), 500, 6), ('fill', (4, -3, 1), 120, 6)):
        l = bpy.data.lights.new(name, 'AREA'); l.energy = energy; l.size = size
        lo = bpy.data.objects.new(name, l); sc.collection.objects.link(lo); lo.location = loc
        lo.rotation_euler = (Vector((0, 0, 0)) - lo.location).to_track_quat('-Z', 'Y').to_euler()
    return sc

def mat(name, color, rough=0.25, spec=0.6):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = color
    b.inputs['Roughness'].default_value = rough
    return m

def level_mat(name, full, empty, z_lo, z_hi, fill):
    """Coloured up to `fill` of the way from z_lo to z_hi (object Z), pale above."""
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree; b = nt.nodes['Principled BSDF']
    b.inputs['Roughness'].default_value = 0.42
    tc = nt.nodes.new('ShaderNodeTexCoord'); sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    gt = nt.nodes.new('ShaderNodeMath'); gt.operation = 'GREATER_THAN'
    gt.inputs[1].default_value = z_lo + (z_hi - z_lo) * fill
    mix = nt.nodes.new('ShaderNodeMixRGB')
    mix.inputs[1].default_value = full; mix.inputs[2].default_value = empty
    nt.links.new(tc.outputs['Object'], sep.inputs[0])
    nt.links.new(sep.outputs['Z'], gt.inputs[0])
    nt.links.new(gt.outputs[0], mix.inputs[0])
    nt.links.new(mix.outputs[0], b.inputs['Base Color'])
    return m

def smooth(o):
    for p in o.data.polygons: p.use_smooth = True
    mod = o.modifiers.new('s', 'SUBSURF'); mod.levels = 2; mod.render_levels = 2

def lathe(name, profile, steps=48):
    """Solid of revolution of (radius, z) points around Z."""
    verts, faces = [], []
    n = len(profile)
    for i in range(steps):
        a = 2 * math.pi * i / steps
        for r, z in profile:
            verts.append((r * math.cos(a), r * math.sin(a), z))
    for i in range(steps):
        j = (i + 1) % steps
        for k in range(n - 1):
            faces.append((i * n + k, j * n + k, j * n + k + 1, i * n + k + 1))
    me = bpy.data.meshes.new(name); me.from_pydata(verts, [], faces); me.update()
    o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o)
    for p in me.polygons: p.use_smooth = True
    return o

def pale(c, k=0.5):
    # towards white in display space, so the empty part keeps its hue and
    # still reads on a white card
    enc = lambda v: 12.92 * v if v <= 0.0031308 else 1.055 * v ** (1 / 2.4) - 0.055
    dec = lambda v: v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return tuple(dec(enc(c[i]) + (1 - enc(c[i])) * k) for i in range(3)) + (1,)

def fix_normals(o):
    import bmesh
    bm = bmesh.new(); bm.from_mesh(o.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(o.data); bm.free()
    for p in o.data.polygons: p.use_smooth = True

def thermometer(color, fill):
    # one glossy body: a tube with a round top, into a bulb. The bulb is
    # always the colour; the tube is the colour up to the level.
    r_t, r_b = 0.27, 0.56
    top, neck, bz = 1.02, -0.30, -0.72
    prof = [(0.0, top + r_t)]
    prof += [(r_t * math.sin(a), top + r_t * math.cos(a)) for a in [math.pi * k / 16 for k in range(1, 9)]]
    prof += [(r_t, neck)]
    a0 = math.asin(r_t / r_b)
    prof += [(r_b * math.sin(a), bz + r_b * math.cos(a)) for a in [a0 + (math.pi - a0) * k / 20 for k in range(0, 20)]]
    prof += [(0.0, bz - r_b)]
    o = lathe('thermo', prof); fix_normals(o)
    o.data.materials.append(level_mat('thermo', color, pale(color), neck, top + r_t, fill))

def drop(color, fill):
    # a teardrop: a point above, round below (piriform)
    R, H = 1.42, 1.3
    prof = []
    for k in range(0, 49):
        t = math.pi * k / 48
        prof.append((max(0.0, R * math.sin(t) * math.sin(t / 2) ** 1.7), H * math.cos(t)))
    o = lathe('drop', prof); fix_normals(o)
    o.data.materials.append(level_mat('drop', color, pale(color), -H, H * 0.75, fill))

for name, hx in COLORS.items():
    kind, level = name.split('_')
    reset()
    (thermometer if kind == 'temp' else drop)(hexc(hx), FILL[level])
    bpy.context.scene.render.filepath = f'{OUT}/reading_{name}.png'
    bpy.ops.render.render(write_still=True)

"""Builds the table and the study around it, and writes room.glb.
Usage: blender -b --factory-startup -P room.py -- <folder with the textures> <room.glb>
One unit is about 4 cm. The felt lies at height 0; you sit at -y looking to +y."""
import bpy, bmesh, math, random, sys, pathlib
tex, target = map(pathlib.Path, sys.argv[sys.argv.index("--") + 1:][:2])
random.seed(11)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

def material(name, color=(1, 1, 1), picture=None, rough=.7, metal=0, glow=None, power=1):
    m = bpy.data.materials.new(name); m.use_nodes = True
    n, l = m.node_tree.nodes, m.node_tree.links
    b = n["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1); b.inputs["Roughness"].default_value = rough; b.inputs["Metallic"].default_value = metal
    if glow: b.inputs["Emission Color"].default_value = (*glow, 1); b.inputs["Emission Strength"].default_value = power
    if picture:
        t = n.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(str(tex / f"{picture}.png")); l.new(t.outputs[0], b.inputs["Base Color"])
        if (tex / f"{picture}_n.png").exists():
            t = n.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(str(tex / f"{picture}_n.png")); t.image.colorspace_settings.name = "Non-Color"
            k = n.new("ShaderNodeNormalMap"); l.new(t.outputs[0], k.inputs["Color"]); l.new(k.outputs[0], b.inputs["Normal"])
    return m
WOOD, PLANKS, STONE = material("wood", picture="wood", rough=.42), material("planks", picture="planks", rough=.6), material("stone", picture="stone", rough=.9)
FELT, RUG = material("felt", picture="felt", rough=.95), material("rug", picture="rug", rough=1)
BRASS, IRON = material("brass", (.72, .48, .18), rough=.28, metal=1), material("iron", (.03, .03, .035), rough=.5, metal=.8)
LEATHER, WAX = material("leather", (.20, .035, .03), rough=.45), material("wax", (.85, .78, .62), rough=.6, glow=(1, .75, .4), power=.35)
FLAME, NIGHT = material("flame", glow=(1, .52, .14), power=9), material("night", picture="night", rough=1)
for n in NIGHT.node_tree.nodes: # the night shines by itself
    if n.type == "TEX_IMAGE":
        NIGHT.node_tree.links.new(n.outputs[0], NIGHT.node_tree.nodes["Principled BSDF"].inputs["Emission Color"]); NIGHT.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = 1.5
PAINTING, CURTAIN, LEAF, CLAY = material("painting", picture="painting", rough=.55), material("curtain", (.22, .03, .05), rough=.9), material("leaf", (.05, .16, .06), rough=.6), material("clay", (.33, .14, .07), rough=.8)
EMBER, SOOT, LOG = material("ember", (.2, .03, .01), glow=(1, .22, .03), power=4), material("soot", (.02, .018, .018), rough=1), material("log", (.10, .05, .03), rough=1)
BOOKS = [material(f"book{i}", c, rough=.6) for i, c in enumerate(((.28, .05, .05), (.05, .13, .22), (.06, .17, .10), (.24, .15, .05), (.13, .07, .19), (.33, .27, .19), (.07, .07, .09)))]

def add(name, bm, mats, tile=40, bevel=0, keep_uv=False):
    mesh = bpy.data.meshes.new(name); bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel: bmesh.ops.bevel(bm, geom=[e for e in bm.edges if e.is_manifold and e.calc_face_angle(0) > .5], offset=bevel, segments=2, affect="EDGES", profile=.7)
    uv = bm.loops.layers.uv.verify()
    if not keep_uv:
        for f in bm.faces:
            n = f.normal; a = max(range(3), key=lambda i: abs(n[i]))
            for lo in f.loops:
                p = lo.vert.co
                u = (p.y, p.z) if a == 0 else (p.x, p.z) if a == 1 else (p.x, p.y)
                lo[uv].uv = (u[0] / tile, u[1] / tile)
    for f in bm.faces: f.smooth = bool(bevel) or f.smooth
    bm.to_mesh(mesh); bm.free()
    for m in mats if isinstance(mats, (list, tuple)) else [mats]: mesh.materials.append(m)
    if bevel: mesh.set_sharp_from_angle(angle=.7)
    o = bpy.data.objects.new(name, mesh); scene.collection.objects.link(o)
    return o

def cube(bm, at, size, mat=0, turn=0, lean=0):
    from mathutils import Matrix, Vector
    m = Matrix.Translation(Vector(at)) @ Matrix.Rotation(turn, 4, "Z") @ Matrix.Rotation(lean, 4, "Y") @ Matrix.Diagonal((*size, 1))
    for f in {f for v in bmesh.ops.create_cube(bm, size=1, matrix=m)["verts"] for f in v.link_faces}: f.material_index = mat

def lathe(bm, at, profile, steps=20, mat=0):
    """Turned wood or metal: profile is (radius, height)."""
    rows = [[bm.verts.new((at[0] + r * math.cos(a), at[1] + r * math.sin(a), at[2] + z)) for a in (i * 2 * math.pi / steps for i in range(steps))] for r, z in profile]
    for a, b in zip(rows, rows[1:]):
        for i in range(steps):
            f = bm.faces.new((a[i], a[(i + 1) % steps], b[(i + 1) % steps], b[i])); f.smooth = True; f.material_index = mat
    for row in (rows[0], rows[-1]): bm.faces.new(row).material_index = mat

def outline(w, h, r, steps=10):
    out = []
    for cx, cy, a0 in ((w - r, h - r, 0), (-w + r, h - r, 90), (-w + r, -h + r, 180), (w - r, -h + r, 270)):
        out += [(cx + r * math.cos(math.radians(a0 + 90 * i / steps)), cy + r * math.sin(math.radians(a0 + 90 * i / steps))) for i in range(steps + 1)]
    return out

# ---- The table: half its cloth is 16.9 x 8.2, the same as TX and TZ in table.gd ----
TX, TZ = 16.9, 8.2
bm = bmesh.new(); uv = bm.loops.layers.uv.verify()
f = bm.faces.new([bm.verts.new((x, y, 0)) for x, y in outline(TX, TZ, 1.6)])
for lo in f.loops: lo[uv].uv = (lo.vert.co.x / 7, lo.vert.co.y / 7)
add("Felt", bm, FELT, keep_uv=True)
def band(name, steps, mat, tile=16):
    bm = bmesh.new(); rows = [[bm.verts.new((x, y, z)) for x, y in outline(TX + o, TZ + o, 1.6 + o)] for o, z in steps]
    for a, b in zip(rows, rows[1:]):
        for i in range(len(a)): bm.faces.new((a[i], a[(i + 1) % len(a)], b[(i + 1) % len(a)], b[i])).smooth = True
    return add(name, bm, mat, tile)
band("Trim", [(-.05, 0), (-.05, .12), (.0, .2), (.12, .2), (.16, .1)], BRASS)
band("Rim", [(.13, .1), (.2, .3), (.5, .48), (1.3, .5), (1.75, .36), (1.95, .05), (1.95, -.7), (1.7, -1.0), (1.4, -1.1), (1.2, -2.6), (.8, -2.7), (-3, -2.7)], WOOD)
bm = bmesh.new()
for x in (-13.5, 13.5):
    for y in (-5.6, 5.6): lathe(bm, (x, y, -19), [(1.1, 0), (1.3, .6), (.75, 1.4), (.6, 3), (.95, 8), (1.25, 11), (.7, 12.4), (1.35, 13.2), (1.35, 16.6)])
add("Legs", bm, WOOD, 12)

# ---- Chairs of the three others: high backs with leather ----
for i, (x, y, turn) in enumerate(((-26.5, 0, math.pi / 2), (0, 17.8, 0), (26.5, 0, -math.pi / 2))):
    bm = bmesh.new()
    cube(bm, (0, 0, -8.2), (11, 10.5, 1.2)); cube(bm, (0, 0, -7.1), (10, 9.6, 1.4), 1)
    for sx in (-5, 5):
        cube(bm, (sx, 5, -6.9), (1.1, 1.1, 24)); cube(bm, (sx, -4.6, -13.5), (1.1, 1.1, 11)); cube(bm, (sx, 0, -2), (1.3, 9.5, .9)); cube(bm, (sx, -4.3, -5), (.9, .9, 5.5))
    cube(bm, (0, 5.1, -.1), (9, .8, 9.6)); cube(bm, (0, 4.5, -.3), (8, .9, 7.8), 1); cube(bm, (0, 5, 5.6), (11.6, 1.5, 1.6))
    o = add(f"Chair{i}", bm, [WOOD, LEATHER], 14, .16); o.location, o.rotation_euler = (x, y, 0), (0, 0, turn)

# ---- The room: x -72..72, y -62..58, floor -19, ceiling 58 ----
F, C = -19, 58
bm = bmesh.new(); cube(bm, (0, -2, F - 1), (146, 124, 2)); add("Floor", bm, PLANKS, 26)
bm = bmesh.new(); cube(bm, (0, 0, F + .12), (92, 62, .24))
uv = bm.loops.layers.uv.verify()
for f in bm.faces:
    for lo in f.loops: lo[uv].uv = (lo.vert.co.x / 92 + .5, lo.vert.co.y / 62 + .5)
add("Rug", bm, RUG, keep_uv=True)
bm = bmesh.new(); cube(bm, (0, -2, C + 1), (146, 124, 2)); add("Ceiling", bm, PLANKS, 30)
bm = bmesh.new()
for x, w in ((-43.5, 59), (43.5, 59)): cube(bm, (x, 60, 19.5), (w, 4, 79))
cube(bm, (0, 60, 32), (28, 4, 54)); cube(bm, (0, -64, 19.5), (146, 4, 79)); cube(bm, (74, -2, 19.5), (4, 124, 79))
cube(bm, (-74, -43, 19.5), (4, 42, 79)); cube(bm, (-74, 40, 19.5), (4, 40, 79)); cube(bm, (-74, -1, -9), (4, 42, 22)); cube(bm, (-74, -1, 50), (4, 42, 18))
add("Walls", bm, STONE, 34)
bm = bmesh.new()
for y in (-44, -16, 12, 40): cube(bm, (0, y, C - 2.4), (144, 4.4, 4.8))
for x in (-40, 40): cube(bm, (x, -2, C - 5.6), (4, 122, 3.4))
for x0, x1, y in ((-72, -15, 57.6), (15, 72, 57.6)): cube(bm, ((x0 + x1) / 2, y, F + 8), (x1 - x0, .9, 16)); cube(bm, ((x0 + x1) / 2, y - .4, F + 16.5), (x1 - x0, 1.9, 1.2))
cube(bm, (71.5, -2, F + 8), (.9, 122, 16)); cube(bm, (71, -2, F + 16.5), (1.9, 122, 1.2)); cube(bm, (-71.5, -2, F + 8), (.9, 122, 16)); cube(bm, (-71, -2, F + 16.5), (1.9, 122, 1.2))
add("Beams", bm, WOOD, 20, .2)
# Window on the left, with the night behind it.
bm = bmesh.new(); uv = bm.loops.layers.uv.verify()
f = bm.faces.new([bm.verts.new((-76.5, y, z)) for y, z in ((-23, -1), (21, -1), (21, 43), (-23, 43))])
for lo in f.loops: lo[uv].uv = ((lo.vert.co.y + 23) / 44, (lo.vert.co.z + 1) / 44)
add("Night", bm, NIGHT, keep_uv=True)
bm = bmesh.new()
for y in (-22, -8, 6, 20): cube(bm, (-73.4, y, 21), (1.5, 1.2, 41))
for z in (2, 15, 28, 41): cube(bm, (-73.4, -1, z), (1.5, 43, 1.1))
cube(bm, (-71, -1, 1.6), (5, 46, 1.2)); add("Window", bm, WOOD, 14, .12)
# Fireplace.
bm = bmesh.new()
for x in (-15.6, 15.6): cube(bm, (x, 54.5, -7), (6, 9, 24)); cube(bm, (x, 54, 5.6), (7.4, 10.6, 1.8))
cube(bm, (0, 54.5, 9), (37, 9, 5)); cube(bm, (0, 58.5, 34), (30, 5, 48)); cube(bm, (0, 53, F + .6), (40, 14, 1.2)); add("Hearth", bm, STONE, 26, .35)
bm = bmesh.new(); cube(bm, (0, 53.2, 12.6), (43, 12.6, 2.2)); add("Mantel", bm, WOOD, 18, .3)
bm = bmesh.new(); cube(bm, (0, 61.6, -6), (27, .6, 27)); add("Soot", bm, SOOT)
bm = bmesh.new()
for x, y, z, t, w in ((-1, 55.5, F + 3, .1, 17), (1.5, 58, F + 3.1, -.12, 16), (0, 56.6, F + 5.6, .3, 14)): cube(bm, (x, y, z), (w, 2.5, 2.4), 0, t)
add("Logs", bm, LOG, 8, .5)
bm = bmesh.new()
for i in range(46): cube(bm, (random.uniform(-9, 9), random.uniform(54, 59.5), F + 1.6 + random.random() * .7), [random.uniform(.6, 1.9)] * 3, 0, random.random() * 3, random.random())
add("Embers", bm, EMBER)
# Bookcases, filled.
def bookcase(name, at, turn, width, shelves=5, tall=50):
    bm = bmesh.new()
    for x in (-width / 2, width / 2): cube(bm, (x, 0, tall / 2), (1.3, 8, tall))
    cube(bm, (0, 3.7, tall / 2), (width, .6, tall)); step = (tall - 2) / shelves
    for i in range(shelves + 1): cube(bm, (0, 0, 1 + i * step), (width, 7.8, 1))
    cube(bm, (0, -.3, tall + .5), (width + 2.6, 9.2, 1.6))
    o = add(name, bm, WOOD, 16, .1); o.location, o.rotation_euler = (*at, F), (0, 0, turn)
    bm = bmesh.new()
    for i in range(shelves):
        x = -width / 2 + 1.1
        while x < width / 2 - 2.6:
            w, h = random.uniform(.8, 1.9), random.uniform(.58, .86) * step
            if random.random() < .06: x += random.uniform(1.5, 4); continue
            lean = .16 if random.random() < .07 else 0
            cube(bm, (x + w / 2, random.uniform(-.7, .1) + .6, 1.5 + i * step + h / 2), (w, random.uniform(4.4, 5.6), h), random.randrange(len(BOOKS)), 0, lean); x += w + .06 + lean * h
    o = add(name + "Books", bm, BOOKS, 8, .09); o.location, o.rotation_euler = (*at, F), (0, 0, turn)
bookcase("CaseA", (-45, 53.6), 0, 44); bookcase("CaseB", (45, 53.6), 0, 44); bookcase("CaseC", (67.6, 16), -math.pi / 2, 50)
# Curtains beside the window: soft folds.
bm = bmesh.new()
for y0, y1 in ((-31, -19), (17, 29)):
    rows = []
    for z in (F + .5, 0, 20, 44.5):
        pinch = 1 - .28 * math.exp(-((z - 6) / 13) ** 2); c = y0 if y0 < 0 else y1
        rows.append([bm.verts.new((-69.6 + .75 * math.sin(i * 1.25) * (1 if z < 44 else .6), c + (y0 + (y1 - y0) * i / 40 - c) * pinch, z)) for i in range(41)])
    for a, b in zip(rows, rows[1:]):
        for i in range(40): bm.faces.new((a[i], a[i + 1], b[i + 1], b[i])).smooth = True
bmesh.ops.solidify(bm, geom=list(bm.faces), thickness=.3)
add("Curtains", bm, CURTAIN, 12)
# The picture over the fireplace, in a brass frame.
bm = bmesh.new(); uv = bm.loops.layers.uv.verify()
f = bm.faces.new([bm.verts.new((x, 55.6, z)) for x, z in ((-11, 20.5), (11, 20.5), (11, 35.9), (-11, 35.9))])
for lo in f.loops: lo[uv].uv = ((lo.vert.co.x + 11) / 22, (lo.vert.co.z - 20.5) / 15.4)
f.normal_update()
if f.normal.y > 0: f.normal_flip()
mesh = bpy.data.meshes.new("Painting"); bm.to_mesh(mesh); bm.free(); mesh.materials.append(PAINTING); scene.collection.objects.link(bpy.data.objects.new("Painting", mesh))
bm = bmesh.new()
for x in (-11.6, 11.6): cube(bm, (x, 55.3, 28.2), (1.5, 1.2, 18.2))
for z in (19.8, 36.6): cube(bm, (0, 55.3, z), (24.7, 1.2, 1.5))
add("Frame", bm, BRASS, 8, .3)
# A tall clock on the right, a big plant on the left, books somebody left lying about.
bm = bmesh.new()
cube(bm, (68.5, -26, F + 3), (7, 9, 6)); cube(bm, (69, -26, F + 17), (5.4, 6.4, 24)); cube(bm, (68.5, -26, F + 34), (7, 9, 11)); cube(bm, (68.5, -26, F + 40.3), (8, 10.4, 1.6))
add("Clock", bm, WOOD, 12, .25)
bm = bmesh.new()
for i in range(12):
    a = i * math.pi / 6; cube(bm, (64.86, -26 + 3 * math.sin(a), F + 34 + 3 * math.cos(a)), (.14, .28, .9 if i % 3 else 1.4), 0, 0, 0)
cube(bm, (64.8, -26.6, F + 34.6), (.14, .3, 2.2)); cube(bm, (64.8, -25.2, F + 34.2), (.14, 2.6, .24))
lathe(bm, (66.1, -26, F + 9.5), [(.12, 0), (1.5, .05), (1.7, .5), (1.5, .9), (.14, 1), (.14, 13)], 20)
add("ClockFace", bm, BRASS)
bm = bmesh.new(); lathe(bm, (-61, 40, F), [(3, 0), (3.9, 3), (4.4, 7), (4.8, 7.2), (4.8, 8.2), (4, 8.2), (3.8, 7)], 24); add("Pot", bm, CLAY)
bm = bmesh.new()
for i in range(26): # long leaves that bend over
    a, l, up = i * 2.4, random.uniform(10, 17), random.uniform(14, 24)
    last = None
    for k in range(8):
        t = k / 7; d = l * t ** 1.4; z = F + 7 + up * math.sin(t * 1.9) / .95; w = 1.5 * math.sin(math.pi * min(1, t * .9 + .1)) + .05
        p = [bm.verts.new((-61 + d * math.cos(a) - s_ * w * math.sin(a), 40 + d * math.sin(a) + s_ * w * math.cos(a), z - abs(s_) * .3)) for s_ in (-1, 0, 1)]
        if last:
            for j in (0, 1): bm.faces.new((last[j], last[j + 1], p[j + 1], p[j])).smooth = True
        last = p
o = add("Plant", bm, LEAF); LEAF.use_backface_culling = False
bm = bmesh.new()
for x, y, n in ((-38, 44, 6), (33, 43.5, 4), (57, -8, 7)):
    z = F
    for i in range(n):
        h_ = random.uniform(1, 1.7); cube(bm, (x + random.uniform(-.5, .5), y + random.uniform(-.5, .5), z + h_ / 2), (random.uniform(5, 6.4), random.uniform(7, 8.4), h_), random.randrange(len(BOOKS)), random.uniform(-.4, .4)); z += h_
add("Stacks", bm, BOOKS, 8, .12)
# Candles: a wheel above the table, some on the mantel and on the wall.
wheel, wax, fire = bmesh.new(), bmesh.new(), bmesh.new()
def candle(x, y, z, h=2.4, r=.42):
    lathe(wax, (x, y, z), [(r, 0), (r * 1.04, h * .5), (r * .94, h)], 10); lathe(fire, (x, y, z + h + .12), [(.02, 0), (.2, .25), (.17, .5), (.02, 1.15)], 8)
R, Z = 15, 46
for i in range(24):
    a, b = i * math.pi / 12, (i + .5) * math.pi / 12
    cube(wheel, (R * math.cos(b), 2 + R * math.sin(b), Z), (.9, 3.5, 1), 0, b)
for i in range(8):
    a = i * math.pi / 4; x, y = R * math.cos(a), 2 + R * math.sin(a)
    lathe(wheel, (x, y, Z + .5), [(.3, 0), (.9, .3), (1, .6)], 12); candle(x, y, Z + 1.1)
for a in (0, math.pi / 2): cube(wheel, (0, 2, Z), (2 * R, .6, .6), 0, a)
lathe(wheel, (0, 2, Z), [(.25, 0), (.25, C - Z - 4)], 8)
for x in (-17.6, -15.2, 14.4, 17.6): candle(x, 52, 13.7, random.uniform(2.4, 5), .6)
for x in (-20.5, 20.5): cube(wheel, (x, 56.6, 20), (1, 1.6, 3)); lathe(wheel, (x, 54.6, 20.4), [(.3, 0), (1, .4), (1.1, .8)], 12); candle(x, 54.6, 21.2, 3, .5)
add("Wheel", wheel, IRON, 10); add("Wax", wax, WAX); add("Flames", fire, FLAME)
# A few things on the mantel: a globe and an hourglass of brass.
bm = bmesh.new()
lathe(bm, (5, 52, 13.7), [(1.6, 0), (1.5, .4), (.3, .8), (.3, 1.6)] + [(2.1 * math.sin(a * math.pi / 12) + .02, 3.7 - 2.1 * math.cos(a * math.pi / 12)) for a in range(13)], 22)
lathe(bm, (-6, 52, 13.7), [(1.5, 0), (1.5, .4), (1.1, .5), (.95, 1.6), (.2, 2.6), (.95, 3.6), (1.1, 4.7), (1.5, 4.8), (1.5, 5.2)], 20)
add("Brass", bm, BRASS)

bpy.ops.export_scene.gltf(filepath=str(target), export_format="GLB", export_image_format="JPEG", export_jpeg_quality=88, export_yup=True, export_apply=True, export_tangents=False)
print("room written:", sum(len(o.data.polygons) for o in bpy.data.objects), "faces,", target.stat().st_size >> 10, "KB")

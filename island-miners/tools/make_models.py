"""Models the truck, the buildings and the ore in Blender and bakes their textures.

Needs Python 3.13 with `pip install bpy pillow` (Blender as a module).
Run:  python tools/make_models.py [truck|ore|buildings] [share of the texture size]

In Blender the truck and the gun look along +Y with Z up; in Godot that becomes -Z and Y.
"""
import math
import pathlib
import random
import sys

import bpy  # must come first: it brings the modules below
import bmesh
from mathutils import Matrix, Vector, noise
from PIL import Image

# Height over which mud splashes up, and how wide worn edges are.
SURROUNDINGS = {"mud": (0.7, 2.1), "edge": 0.035}
OUT = pathlib.Path(__file__).resolve().parent.parent / "models"

# name: colour (linear), roughness, metal, share of the paint that takes the
# competitor's colour, how easily it wears and gets dirty
MATERIALS = {
    "paint": ((0.86, 0.86, 0.86), 0.42, 0.0, 1.0, 1.0),
    "white": ((0.72, 0.70, 0.64), 0.45, 0.0, 0.0, 1.0),
    "hull": ((0.055, 0.06, 0.065), 0.65, 0.0, 0.0, 0.8),
    "steel": ((0.30, 0.31, 0.32), 0.42, 0.85, 0.0, 0.7),
    "dark": ((0.035, 0.037, 0.04), 0.6, 0.2, 0.0, 0.4),
    "rubber": ((0.022, 0.021, 0.020), 0.92, 0.0, 0.0, 0.0),
    "glass": ((0.012, 0.022, 0.028), 0.05, 0.0, 0.0, 0.0),
    "lamp": ((0.95, 0.90, 0.75), 0.12, 0.0, 0.0, 0.0),
    "red": ((0.45, 0.02, 0.015), 0.2, 0.0, 0.0, 0.0),
    "brass": ((0.62, 0.40, 0.12), 0.3, 1.0, 0.0, 0.4),
    "wood": ((0.23, 0.13, 0.065), 0.8, 0.0, 0.0, 0.6),
    "concrete": ((0.33, 0.315, 0.285), 0.9, 0.0, 0.0, 0.35),
    "plaster": ((0.55, 0.50, 0.41), 0.88, 0.0, 0.0, 0.5),
    "sheet": ((0.42, 0.44, 0.44), 0.5, 0.45, 0.0, 0.8),
    "brick": ((0.27, 0.085, 0.045), 0.9, 0.0, 0.0, 0.5),
    "sandbag": ((0.36, 0.27, 0.15), 0.95, 0.0, 0.0, 0.0),
    "gold": ((0.95, 0.60, 0.14), 0.3, 0.35, 0.0, 0.0),
    "ore": ((0.13, 0.115, 0.105), 0.85, 0.0, 0.0, 0.0),
}


# --- Modelling ---------------------------------------------------------------

def finish(bm, material, bevel=0.0, segments=2):
    """Turns a bmesh into an object with one material and rounded edges."""
    mesh = bpy.data.meshes.new(material)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    # Blender sometimes turns a whole shape inside out.
    if bm.calc_volume(signed=True) < 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(bpy.data.materials[material])
    ob = bpy.data.objects.new(material, mesh)
    bpy.context.scene.collection.objects.link(ob)
    if bevel:
        mod = ob.modifiers.new("bevel", "BEVEL")
        mod.width = bevel
        mod.segments = segments
        mod.limit_method = "ANGLE"
        mod.angle_limit = math.radians(35)
    return ob


def place(at, turn=(0, 0, 0)):
    rotation = Matrix.Rotation(turn[2], 4, "Z") @ Matrix.Rotation(turn[1], 4, "Y") @ Matrix.Rotation(turn[0], 4, "X")
    return Matrix.Translation(at) @ rotation


def box(material, size, at, turn=(0, 0, 0), bevel=0.02, segments=1, taper=None):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        if taper and v.co.z > 0:
            v.co.x *= taper[0]
            v.co.y *= taper[1]
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    bm.transform(place(at, turn))
    return finish(bm, material, bevel, segments)


def rod(material, radius, length, at, turn=(0, 0, 0), sides=12, bevel=0.0, top=None):
    """A cylinder along Z before turning."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=radius, radius2=radius if top is None else top, depth=length)
    bm.transform(place(at, turn))
    return finish(bm, material, bevel, 1)


def tube(material, points, radius, sides=6):
    """A bent pipe through the points."""
    bm = bmesh.new()
    points = [Vector(p) for p in points]
    rings = []
    for i, p in enumerate(points):
        ahead = (points[min(i + 1, len(points) - 1)] - points[max(i - 1, 0)]).normalized()
        side = ahead.cross(Vector((0, 0, 1)) if abs(ahead.z) < 0.9 else Vector((1, 0, 0))).normalized()
        up = side.cross(ahead)
        rings.append([bm.verts.new(p + (side * math.cos(a) + up * math.sin(a)) * radius) for a in (math.tau * k / sides for k in range(sides))])
    for a, b in zip(rings, rings[1:]):
        for k in range(sides):
            bm.faces.new((a[k], a[(k + 1) % sides], b[(k + 1) % sides], b[k]))
    bm.faces.new(rings[0])
    bm.faces.new(rings[-1])
    return finish(bm, material)


def loft(material, sections, bevel=0.03, segments=2):
    """A hull through cross-sections: (y, [(x, z), ...]) for the right side."""
    bm = bmesh.new()
    rings = []
    for y, half in sections:
        outline = [(x, z) for x, z in half] + [(-x, z) for x, z in reversed(half)]
        rings.append([bm.verts.new((x, y, z)) for x, z in outline])
    n = len(rings[0])
    for a, b in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    bm.faces.new(rings[0])
    bm.faces.new(rings[-1])
    return finish(bm, material, bevel, segments)


def lathe(material, profile, sides, at=(0, 0, 0), bevel=0.0):
    """Turns (radius, x) points around the X axis. The profile is closed."""
    bm = bmesh.new()
    rings = [[bm.verts.new((x, math.cos(math.tau * k / sides) * r, math.sin(math.tau * k / sides) * r)) for k in range(sides)] for r, x in profile]
    for a, b in zip(rings, rings[1:] + rings[:1]):
        for k in range(sides):
            bm.faces.new((a[k], a[(k + 1) % sides], b[(k + 1) % sides], b[k]))
    bm.transform(Matrix.Translation(at))
    return finish(bm, material, bevel, 1)


def join(objects, name, angle=38):
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objects:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.convert(target="MESH")
    bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = ob.data.name = name
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(angle))
    return ob


def truck_body():
    p = []
    # A boat's hull between the wheels, with a raked bow.
    p.append(loft("hull", [
        (-2.42, [(0.55, 0.92), (0.86, 1.12), (0.86, 1.36)]),
        (-1.95, [(0.62, 0.56), (0.90, 0.80), (0.90, 1.36)]),
        (1.25, [(0.62, 0.52), (0.90, 0.76), (0.90, 1.36)]),
        (1.95, [(0.50, 0.70), (0.82, 0.98), (0.90, 1.36)]),
        (2.55, [(0.26, 1.02), (0.52, 1.20), (0.74, 1.40)]),
    ]))
    # The wide part above the wheels carries the paint.
    p.append(loft("paint", [
        (-2.50, [(1.12, 1.32), (1.32, 1.42), (1.32, 1.78)]),
        (-2.30, [(1.16, 1.26), (1.38, 1.36), (1.38, 1.80)]),
        (1.35, [(1.16, 1.26), (1.38, 1.36), (1.38, 1.80)]),
        (2.05, [(0.98, 1.28), (1.22, 1.40), (1.26, 1.84)]),
        (2.55, [(0.62, 1.34), (0.86, 1.46), (0.95, 1.90)]),
        (2.80, [(0.30, 1.44), (0.46, 1.56), (0.55, 1.93)]),
    ], 0.045, 2))
    # White stripe that doubles as a rubbing strake.
    for s in (-1, 1):
        p.append(tube("white", [(s * 1.34, -2.46, 1.60), (s * 1.40, -2.25, 1.60), (s * 1.40, 1.35, 1.60), (s * 1.27, 2.05, 1.64), (s * 0.94, 2.55, 1.70), (s * 0.54, 2.81, 1.76)], 0.055))
        # Mudguard edges over the wheels.
        for y in (1.2, -0.5, -2.0):
            p.append(tube("dark", [(s * 1.36, y + math.cos(a) * 0.72, 0.78 + math.sin(a) * 0.62) for a in (0.75, 1.15, 1.57, 1.99, 2.39)], 0.035, 5))
        # Handrail along the deck.
        p.append(tube("steel", [(s * 1.28, 1.20, 1.78), (s * 1.28, 1.16, 1.98), (s * 1.28, 0.30, 1.98), (s * 1.28, 0.26, 1.78)], 0.022, 5))
    # Foredeck, hatch and splash board.
    p.append(box("paint", (1.35, 0.62, 0.10), (0, 1.72, 1.88), (-0.06, 0, 0), 0.03))
    p.append(box("steel", (0.62, 0.40, 0.04), (0, 1.74, 1.945), (-0.06, 0, 0), 0.012))
    for x in (-0.22, 0.22):
        p.append(rod("steel", 0.03, 0.05, (x, 1.60, 1.97), sides=6))
    p.append(box("white", (1.50, 0.05, 0.26), (0, 2.22, 2.02), (0.55, 0, 0), 0.015))
    # Bumper, tow hooks and winch.
    p.append(rod("dark", 0.075, 1.30, (0, 2.80, 1.38), (0, math.pi / 2, 0), 8))
    for s in (-1, 1):
        p.append(rod("rubber", 0.115, 0.13, (s * 0.60, 2.80, 1.38), (0, math.pi / 2, 0), 10, 0.02))
        p.append(tube("steel", [(s * 0.30, 2.80, 1.46), (s * 0.30, 2.93, 1.44), (s * 0.30, 2.94, 1.34), (s * 0.30, 2.85, 1.31)], 0.026, 5))
    # Cabin: sloped front, windows set in dark rubber.
    p.append(loft("paint", [
        (-0.42, [(1.00, 1.76), (1.00, 2.20), (0.92, 2.78)]),
        (0.72, [(1.00, 1.76), (1.00, 2.20), (0.92, 2.78)]),
        (1.14, [(0.98, 1.76), (0.98, 2.16), (0.97, 2.20)]),
    ], 0.04, 2))
    p.append(box("white", (1.98, 1.36, 0.09), (0, 0.17, 2.82), bevel=0.035, segments=2))
    lean = math.atan2(0.42, 0.58)
    for s in (-1, 1):
        p.append(box("dark", (0.86, 0.05, 0.62), (s * 0.455, 0.945, 2.49), (lean, 0, 0), 0.02))
        p.append(box("glass", (0.76, 0.05, 0.52), (s * 0.455, 0.962, 2.50), (lean, 0, 0), 0.015))
        p.append(tube("dark", [(s * 0.18, 1.20, 2.23), (s * 0.40, 1.07, 2.44), (s * 0.62, 0.96, 2.58)], 0.012, 4))
        tilt = s * -math.atan2(0.08, 0.58)
        p.append(box("dark", (0.05, 0.86, 0.50), (s * 0.965, 0.14, 2.46), (0, tilt, 0), 0.02))
        p.append(box("glass", (0.05, 0.76, 0.40), (s * 0.982, 0.14, 2.46), (0, tilt, 0), 0.015))
        # Door seams, handle, mirror, lamp and vent.
        p.append(box("dark", (0.02, 0.02, 0.44), (s * 1.001, 0.60, 1.99), bevel=0))
        p.append(box("dark", (0.02, 0.02, 0.44), (s * 1.001, -0.32, 1.99), bevel=0))
        p.append(box("steel", (0.04, 0.16, 0.04), (s * 1.02, -0.18, 2.08), bevel=0.01))
        p.append(tube("dark", [(s * 0.98, 0.80, 2.30), (s * 1.20, 0.88, 2.36), (s * 1.20, 0.88, 2.44)], 0.018, 5))
        p.append(box("dark", (0.20, 0.05, 0.30), (s * 1.22, 0.88, 2.56), bevel=0.02))
        p.append(rod("dark", 0.17, 0.16, (s * 0.80, 2.36, 1.99), (-math.pi / 2, 0, 0), 12, 0.02))
        p.append(rod("lamp", 0.135, 0.05, (s * 0.80, 2.45, 1.99), (-math.pi / 2, 0, 0), 12, 0.015))
        p.append(tube("steel", [(s * 0.80 - 0.19, 2.40, 1.99), (s * 0.80 - 0.13, 2.53, 1.99), (s * 0.80 + 0.13, 2.53, 1.99), (s * 0.80 + 0.19, 2.40, 1.99)], 0.016, 5))
        p.append(box("red", (0.20, 0.05, 0.10), (s * 1.08, -2.52, 1.62), bevel=0.015))
    p.append(box("glass", (1.30, 0.04, 0.36), (0, -0.43, 2.44), (-0.05, 0, 0), 0.015))
    # Roof: light bar, hatch, horn, aerial.
    p.append(rod("dark", 0.035, 1.50, (0, 0.72, 2.95), (0, math.pi / 2, 0), 6))
    for x in (-0.6, -0.2, 0.2, 0.6):
        p.append(rod("dark", 0.095, 0.12, (x, 0.75, 2.98), (-math.pi / 2, 0, 0), 10, 0.015))
        p.append(rod("lamp", 0.075, 0.03, (x, 0.82, 2.98), (-math.pi / 2, 0, 0), 10))
    p.append(rod("white", 0.30, 0.08, (0.35, -0.05, 2.89), sides=14, bevel=0.02))
    p.append(rod("dark", 0.010, 1.10, (-0.80, -0.38, 3.35), (0.10, 0, 0), 4))
    # Exhaust stack with a bent pipe and heat shield.
    p.append(tube("steel", [(0.86, -0.62, 1.78), (0.86, -0.62, 2.95), (0.86, -0.66, 3.08), (0.86, -0.78, 3.16)], 0.07, 8))
    p.append(rod("dark", 0.105, 0.70, (0.86, -0.62, 2.28), sides=10, bevel=0.015))
    # Open cargo bed with ribs. Godot puts the ore in it.
    p.append(box("dark", (1.80, 1.46, 0.06), (0, -1.52, 1.83), bevel=0))
    for s in (-1, 1):
        p.append(box("paint", (0.07, 1.56, 0.50), (s * 0.93, -1.52, 2.03), bevel=0.02))
        for y in (-2.12, -1.72, -1.32, -0.92):
            p.append(box("paint", (0.06, 0.08, 0.44), (s * 0.985, y, 2.02), bevel=0.015))
    p.append(box("paint", (1.86, 0.07, 0.56), (0, -0.77, 2.06), bevel=0.02))
    p.append(box("paint", (1.86, 0.07, 0.44), (0, -2.27, 2.00), bevel=0.02))
    for s in (-1, 1):
        p.append(box("steel", (0.05, 0.05, 0.40), (s * 0.70, -2.32, 2.00), bevel=0.01))
    # Jerrycans on one side, a plank and a spare wheel's worth of rope on the other.
    for i, y in enumerate((-0.98, -1.26)):
        p.append(box("red" if i == 0 else "hull", (0.17, 0.24, 0.36), (1.18, y, 1.99), bevel=0.035))
        p.append(tube("dark", [(1.18, y - 0.07, 2.16), (1.18, y - 0.05, 2.21), (1.18, y + 0.05, 2.21), (1.18, y + 0.07, 2.16)], 0.014, 4))
    p.append(box("wood", (0.20, 1.50, 0.05), (-1.16, -1.45, 1.83), bevel=0.01))
    p.append(lathe("wood", [(0.21, -0.05), (0.26, 0.0), (0.21, 0.05), (0.16, 0.0)], 12, (-1.03, -1.10, 2.10)))
    # Lifebuoy at the stern.
    ring = lathe("red", [(0.17, -0.055), (0.235, 0.0), (0.17, 0.055), (0.115, 0.0)], 16)
    ring.data.transform(place((0.55, -2.38, 2.02), (0, 0, math.pi / 2)))
    p.append(ring)
    # Rudder and the propeller's shaft.
    p.append(rod("steel", 0.045, 0.62, (0, -2.40, 0.80), (math.pi / 2, 0, 0), 8))
    for s in (-1, 1):
        p.append(box("steel", (0.03, 0.26, 0.52), (s * 0.40, -2.62, 0.84), bevel=0.01))
        p.append(rod("steel", 0.022, 0.55, (s * 0.40, -2.60, 1.25), sides=6))
    return join(p, "Body")


def truck_wheel():
    p = [lathe("rubber", [(0.33, -0.17), (0.47, -0.225), (0.555, -0.19), (0.575, 0.0), (0.555, 0.19), (0.47, 0.225), (0.33, 0.17)], 22)]
    # Chunky chevrons for sand and mud.
    n = 15
    for k in range(n):
        for s in (-1, 1):
            lug = box("rubber", (0.215, 0.085, 0.07), (s * 0.105, 0, 0.572), (0, s * 0.10, s * 0.45), 0.0)
            lug.data.transform(Matrix.Rotation(math.tau * (k + (0.25 if s > 0 else -0.25)) / n, 4, "X"))
            p.append(lug)
    # The dished rim, the same on both sides.
    p.append(lathe("white", [(0.345, -0.18), (0.345, 0.18), (0.30, 0.17), (0.26, 0.07), (0.10, 0.10), (0.10, -0.10), (0.26, -0.07), (0.30, -0.17)], 18))
    for s in (-1, 1):
        p.append(rod("dark", 0.095, 0.09, (s * 0.135, 0, 0), (0, math.pi / 2, 0), 10, 0.015))
        for k in range(6):
            a = math.tau * k / 6
            p.append(rod("steel", 0.022, 0.05, (s * 0.105, math.cos(a) * 0.17, math.sin(a) * 0.17), (0, math.pi / 2, 0), 5))
    return join(p, "Wheel")


def truck_propeller():
    p = [rod("brass", 0.085, 0.22, (0, 0, 0), (math.pi / 2, 0, 0), 10, 0.02, 0.05)]
    for k in range(4):
        bm = bmesh.new()
        rows = []
        for i in range(5):
            t = i / 4
            width = 0.05 + 0.13 * math.sin(math.pi * (0.15 + 0.75 * t))
            pitch = 0.95 - 0.45 * t
            r = 0.05 + 0.40 * t
            rows.append([bm.verts.new((s * width * math.cos(pitch), s * width * math.sin(pitch) + d, r)) for s, d in ((-1, 0), (1, 0), (1, 0.02), (-1, 0.02))])
        for a, b in zip(rows, rows[1:]):
            for j in range(4):
                bm.faces.new((a[j], a[(j + 1) % 4], b[(j + 1) % 4], b[j]))
        bm.faces.new(rows[-1])
        blade = finish(bm, "brass")
        blade.data.transform(Matrix.Rotation(math.tau * k / 4, 4, "Y"))
        p.append(blade)
    return join(p, "Propeller")


def ore_chunk(rng, radius, tall, at, lean, detail):
    """A broken block: a ball cut off by random flat planes."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=detail, radius=1.0)
    cuts = []
    for _ in range(11):
        n = Vector((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0, 1))).normalized()
        cuts.append((n, rng.uniform(0.42, 0.78)))
    off = Vector((rng.random(), rng.random(), rng.random())) * 50
    stretch = Vector((rng.uniform(0.8, 1.1), rng.uniform(0.8, 1.1), tall))
    for v in bm.verts:
        for n, d in cuts:
            over = v.co.dot(n) - d
            if over > 0:
                v.co -= n * over
        v.co += v.co.normalized() * noise.noise(v.co * 2.6 + off) * 0.035
        v.co = Vector((v.co.x * stretch.x, v.co.y * stretch.y, v.co.z * stretch.z)) * radius
    bm.transform(place(at, (lean[0], lean[1], rng.uniform(-0.5, 0.5))))
    return finish(bm, "ore")


def ore_cluster(name, detailed):
    rng = random.Random(4)
    # Slabs that stick out of the ground at an angle, with rubble around them.
    blocks = [
        (0.62, 1.75, (0.0, 0.0, 0.50), (0.22, 0.30)), (0.46, 1.8, (0.55, 0.22, 0.34), (-0.15, 0.62)),
        (0.44, 1.5, (-0.50, 0.24, 0.26), (-0.35, -0.55)), (0.40, 1.25, (0.10, -0.58, 0.16), (0.75, 0.1)),
        (0.17, 0.8, (-0.82, -0.40, 0.06), (0.3, 0.2)), (0.13, 0.8, (0.98, -0.36, 0.05), (0.1, 0.5)), (0.12, 0.7, (-0.35, -0.95, 0.04), (0.6, 0.0))]
    p = [ore_chunk(rng, r, tall, at, lean, 3 if i < 1 else 2 if i < 4 else 1) for i, (r, tall, at, lean) in enumerate(blocks)]
    ob = join(p, name, 20)
    if not detailed:
        mod = ob.modifiers.new("simple", "DECIMATE")
        mod.ratio = 0.16
        bpy.ops.object.convert(target="MESH")
    return ob


def between(material, a, b, radius, sides=8, top=None, bevel=0.0):
    """A round bar from a to b."""
    a, b = Vector(a), Vector(b)
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=radius, radius2=radius if top is None else top, depth=(b - a).length)
    bm.transform(Matrix.Translation((a + b) / 2) @ (b - a).to_track_quat("Z", "Y").to_matrix().to_4x4())
    return finish(bm, material, bevel, 1)


def beam(material, a, b, width, depth=None):
    """A square beam from a to b."""
    a, b = Vector(a), Vector(b)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * width, v.co.y * (depth or width), v.co.z * (b - a).length))
    bm.transform(Matrix.Translation((a + b) / 2) @ (b - a).to_track_quat("Z", "Y").to_matrix().to_4x4())
    return finish(bm, material)


def ribbed(material, a, b, c, d, pitch=0.22, depth=0.045):
    """Corrugated iron. The ribs run from the edge a-b to the edge d-c."""
    a, b, c, d = (Vector(p) for p in (a, b, c, d))
    out = (b - a).cross(d - a).normalized()
    n = max(round((b - a).length / pitch), 1) * 2
    bm = bmesh.new()
    rows = []
    for i in range(n + 1):
        t = i / n
        up = out * (depth if i % 2 else 0.0)
        low, high = a.lerp(b, t), d.lerp(c, t)
        rows.append([bm.verts.new(p) for p in (low + up, high + up, high - out * 0.03, low - out * 0.03)])
    for p, q in zip(rows, rows[1:]):
        for k in range(4):
            bm.faces.new((p[k], p[(k + 1) % 4], q[(k + 1) % 4], q[k]))
    bm.faces.new(rows[0])
    bm.faces.new(rows[-1])
    return finish(bm, material)


def gable(material, wall, x, y, half, length, eave, rise, over=0.25):
    """A pitched roof with its ridge along Y, and the walls under its ends."""
    p = []
    slope = rise / half
    y0, y1 = y - length / 2 - over, y + length / 2 + over
    for s in (-1, 1):
        low = (x + s * (half + over), eave - slope * over + 0.06)
        ends = [(low[0], y0, low[1]), (low[0], y1, low[1]), (x, y1, eave + rise + 0.06), (x, y0, eave + rise + 0.06)]
        if s < 0:
            ends = [ends[1], ends[0], ends[3], ends[2]]
        p.append(ribbed(material, *ends))
    p.append(beam("steel", (x, y0, eave + rise + 0.10), (x, y1, eave + rise + 0.10), 0.22, 0.08))
    bm = bmesh.new()
    fronts = [[bm.verts.new((x + dx, yy, z)) for dx, z in ((-half, eave), (half, eave), (0, eave + rise))] for yy in (y - length / 2, y + length / 2)]
    for f in fronts:
        bm.faces.new(f)
    for k in range(3):
        bm.faces.new((fronts[0][k], fronts[0][(k + 1) % 3], fronts[1][(k + 1) % 3], fronts[1][k]))
    p.append(finish(bm, wall))
    return p


def foundation():
    """Reaches deep below the ground, so it also looks right on a slope."""
    bm = bmesh.new()
    rings = [[bm.verts.new((math.sin(math.tau * (k + 0.5) / 8) * r, math.cos(math.tau * (k + 0.5) / 8) * r, z)) for k in range(8)]
        for r, z in ((3.22, -2.7), (3.14, -0.02), (3.22, 0.0), (3.18, 0.30))]
    for a, b in zip(rings, rings[1:]):
        for k in range(8):
            bm.faces.new((a[k], a[(k + 1) % 8], b[(k + 1) % 8], b[k]))
    bm.faces.new(rings[-1])
    return finish(bm, "concrete")


def window(x, y, z, width, height, facing):
    """Facing: 0 = -Y, 1 = +X, 2 = +Y, 3 = -X."""
    turn = (0, 0, facing * math.pi / 2)
    out = Matrix.Rotation(turn[2], 3, "Z") @ Vector((0, -1, 0))
    at = Vector((x, y, z))
    p = [box("dark", (width + 0.14, 0.08, height + 0.14), at, turn, 0.0), box("glass", (width, 0.05, height), at + out * 0.03, turn, 0.0)]
    p.append(box("dark", (0.04, 0.04, height), at + out * 0.05, turn, 0.0))
    p.append(box("concrete", (width + 0.26, 0.16, 0.07), at + out * 0.05 - Vector((0, 0, height / 2 + 0.10)), turn, 0.0))
    return p


def ladder(x, y, z0, z1, facing=0):
    side = Matrix.Rotation(facing * math.pi / 2, 3, "Z") @ Vector((1, 0, 0))
    at = Vector((x, y, 0))
    p = [beam("steel", at + side * s * 0.17 + Vector((0, 0, z0)), at + side * s * 0.17 + Vector((0, 0, z1)), 0.04) for s in (-1, 1)]
    for i in range(int((z1 - z0) / 0.32)):
        z = Vector((0, 0, z0 + 0.2 + i * 0.32))
        p.append(beam("steel", at - side * 0.17 + z, at + side * 0.17 + z, 0.03))
    return p


def barrel(material, x, y, z=0.30):
    p = [rod(material, 0.25, 0.72, (x, y, z + 0.36), sides=12, bevel=0.015)]
    for h in (0.24, 0.48):
        p.append(rod(material, 0.268, 0.035, (x, y, z + h), sides=12))
    return p


def mine():
    p = [foundation()]
    # Timber head-frame over the shaft.
    mid = -1.1
    def leg(sx, sy, z):
        t = (z - 0.3) / 5.1
        return Vector((mid + sx * (1.12 - 0.52 * t), sy * (1.12 - 0.52 * t), z))
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.append(beam("wood", leg(sx, sy, 0.2), leg(sx, sy, 5.45), 0.24))
            p.append(box("concrete", (0.46, 0.46, 0.22), leg(sx, sy, 0.38), bevel=0.03))
    corners = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
    for a, b in zip(corners, corners[1:] + corners[:1]):
        for z in (2.1, 3.8):
            p.append(beam("wood", leg(*a, z), leg(*b, z), 0.17))
        for low, high in ((2.1, 3.8), (3.8, 5.3)):
            p.append(beam("wood", leg(*a, low), leg(*b, high), 0.10))
            p.append(beam("wood", leg(*b, low), leg(*a, high), 0.10))
        for z in (2.1, 3.8):
            p.append(box("steel", (0.30, 0.30, 0.20), leg(*a, z), bevel=0.01))
    # Back stays lean against the pull of the cable.
    for s in (-1, 1):
        p.append(beam("wood", (0.95, s * 1.05, 0.2), (-0.62, s * 0.52, 5.4), 0.22))
        p.append(box("concrete", (0.44, 0.44, 0.22), (0.92, s * 1.04, 0.38), bevel=0.03))
        p.append(beam("wood", (0.10, s * 0.76, 3.05), leg(1, s, 3.05), 0.13))
    # Deck with a railing in the competitor's colour.
    for i in range(8):
        p.append(box("wood", (0.235, 1.9, 0.09), (mid - 0.72 + i * 0.25, 0, 5.50), bevel=0.0))
    for s in (-1, 1):
        p.append(box("paint", (2.1, 0.09, 0.34), (mid + 0.16, s * 0.97, 5.48), bevel=0.015))
        for x in (-1.0, -0.05, 0.98):
            p.append(beam("steel", (mid + x + 0.1, s * 0.97, 5.6), (mid + x + 0.1, s * 0.97, 6.25), 0.05))
        p.append(between("paint", (mid - 0.92, s * 0.97, 6.25), (mid + 1.10, s * 0.97, 6.25), 0.035, 6))
        # Bearings of the winding wheel.
        for x in (-0.62, 0.02):
            p.append(beam("steel", (x, s * 0.30, 5.5), (-0.30, s * 0.30, 6.55), 0.10))
        p.append(rod("dark", 0.13, 0.16, (-0.30, s * 0.30, 6.55), (math.pi / 2, 0, 0), 10))
    p.append(box("paint", (0.09, 1.95, 0.34), (mid - 0.88, 0, 5.48), bevel=0.015))
    # Cables: down the shaft and to the winch.
    p.append(between("dark", (-1.17, 0, 0.3), (-1.17, 0, 6.5), 0.025, 4))
    p.append(between("dark", (0.35, 0, 7.10), (1.72, 0.1, 2.75), 0.025, 4))
    # The shaft, with the cage just below the edge.
    p.append(box("dark", (1.34, 1.34, 0.05), (mid, 0, 0.33), bevel=0))
    for s in (-1, 1):
        p.append(box("wood", (1.7, 0.18, 0.22), (mid, s * 0.74, 0.40), bevel=0.02))
        p.append(box("wood", (0.18, 1.32, 0.22), (mid + s * 0.76, 0, 0.40), bevel=0.02))
    p.append(box("steel", (0.8, 0.8, 0.9), (mid, 0, 0.72), bevel=0.02))
    p.append(box("dark", (0.6, 0.84, 0.66), (mid, 0, 0.72), bevel=0))
    # Winch house.
    p.append(box("plaster", (1.40, 2.20, 1.75), (1.65, 0.45, 1.15), bevel=0.02))
    p.append(box("concrete", (1.50, 2.30, 0.30), (1.65, 0.45, 0.42), bevel=0.02))
    p += gable("paint", "plaster", 1.65, 0.45, 0.70, 2.20, 2.02, 0.62, 0.20)
    p.append(box("dark", (0.50, 0.55, 0.42), (1.66, 0.10, 2.78), bevel=0.02))
    p.append(box("wood", (0.66, 0.07, 1.22), (1.45, -0.67, 1.05), bevel=0.01))
    p.append(box("steel", (0.05, 0.05, 0.14), (1.68, -0.72, 1.05), bevel=0))
    p += window(2.36, 0.10, 1.40, 0.55, 0.50, 1) + window(2.36, 0.95, 1.40, 0.55, 0.50, 1) + window(0.94, 0.80, 1.45, 0.6, 0.45, 3)
    # A loaded cart on its rails.
    for s in (-1, 1):
        p.append(box("steel", (0.06, 2.05, 0.09), (mid + s * 0.33, -1.86, 0.42), bevel=0))
        for y in (-2.32, -1.78):
            p.append(rod("steel", 0.15, 0.07, (mid + s * 0.33, y, 0.60), (0, math.pi / 2, 0), 10))
    for i in range(6):
        p.append(box("wood", (0.95, 0.15, 0.07), (mid, -2.75 + i * 0.36, 0.34), bevel=0))
    p.append(box("dark", (0.50, 0.90, 0.10), (mid, -2.05, 0.68), bevel=0))
    p.append(box("steel", (0.62, 0.86, 0.50), (mid, -2.05, 0.98), bevel=0.02, taper=(1.32, 1.18)))
    rng = random.Random(3)
    for x, y, r in ((-0.18, 0.20, 0.27), (0.16, -0.05, 0.30), (-0.12, -0.25, 0.25), (0.15, 0.28, 0.22)):
        p.append(ore_chunk(rng, r, 1.0, (mid + x, -2.05 + y, 1.24), (rng.random(), rng.random()), 2))
    p += barrel("hull", 1.95, -1.15) + barrel("red", 2.38, -0.95)
    return join(p, "Mine")


def mine_wheel():
    """Turns around the Y axis."""
    p = [lathe("steel", [(0.72, -0.07), (0.88, -0.10), (0.80, 0.0), (0.88, 0.10), (0.72, 0.07)], 24), rod("dark", 0.13, 0.50, (0, 0, 0), (0, math.pi / 2, 0), 10)]
    for k in range(6):
        a = math.tau * k / 6
        for s in (-1, 1):
            p.append(beam("paint", (s * 0.10, 0, 0), (s * 0.03, math.cos(a) * 0.76, math.sin(a) * 0.76), 0.07))
    ob = join(p, "MineWheel")
    ob.data.transform(Matrix.Rotation(math.pi / 2, 4, "Z"))
    return ob


def refinery():
    p = [foundation()]
    # Hall with a clerestory and a painted roof.
    p.append(box("concrete", (3.70, 2.50, 0.40), (0, -0.70, 0.48), bevel=0.02))
    for a, b in (((-1.80, -1.90), (1.80, -1.90)), ((1.80, -1.90), (1.80, 0.50)), ((1.80, 0.50), (-1.80, 0.50)), ((-1.80, 0.50), (-1.80, -1.90))):
        p.append(ribbed("sheet", (*a, 0.6), (*b, 0.6), (*b, 2.62), (*a, 2.62)))
        p.append(box("steel", (0.12, 0.12, 2.2), (*a, 1.6), bevel=0))
    p.append(box("paint", (3.94, 2.74, 0.26), (0, -0.70, 2.74), bevel=0.03))
    p.append(box("dark", (3.70, 2.50, 0.04), (0, -0.70, 2.88), bevel=0))
    p.append(box("glass", (2.30, 0.90, 0.36), (-0.35, -0.85, 3.06), bevel=0))
    for x in (-1.45, -0.72, 0.02, 0.75):
        p.append(box("steel", (0.07, 0.96, 0.40), (x, -0.85, 3.06), bevel=0))
    p.append(box("paint", (2.50, 1.10, 0.10), (-0.35, -0.85, 3.29), bevel=0.02))
    p.append(rod("steel", 0.26, 0.40, (1.35, -1.30, 3.05), sides=12, bevel=0.02))
    p.append(rod("dark", 0.33, 0.07, (1.35, -1.30, 3.32), sides=12))
    p.append(rod("steel", 0.20, 0.34, (1.35, -0.45, 3.05), sides=12))
    p.append(rod("dark", 0.27, 0.07, (1.35, -0.45, 3.28), sides=12))
    # Front: gate, windows and lamp.
    p.append(box("steel", (1.24, 0.10, 1.52), (0.95, -1.95, 1.05), bevel=0))
    p.append(ribbed("dark", (0.40, -2.0, 0.32), (1.50, -2.0, 0.32), (1.50, -2.0, 1.74), (0.40, -2.0, 1.74), 0.18, 0.03))
    for x in (-1.25, -0.30):
        p += window(x, -1.95, 1.75, 0.62, 0.62, 0)
    p += window(-1.85, -0.70, 1.75, 1.0, 0.62, 3)
    p.append(box("lamp", (0.24, 0.12, 0.10), (0.95, -2.05, 2.02), bevel=0))
    # Two flues with bands in the competitor's colour, a ladder and a ring.
    for x, y, top in ((-1.20, 1.30, 6.20), (0.10, 1.50, 5.00)):
        p.append(rod("concrete", 0.62, 0.50, (x, y, 0.50), sides=16, bevel=0.03))
        p.append(rod("brick", 0.52, 1.30, (x, y, 1.35), sides=16, top=0.49))
        p.append(rod("steel", 0.46, top - 2.0, (x, y, 1.0 + top / 2), sides=16, top=0.36))
        for z in (2.0, 3.4):
            p.append(rod("dark", 0.50 - (z - 2) * 0.02, 0.08, (x, y, z), sides=16))
        p.append(rod("paint", 0.415, 0.66, (x, y, top - 0.52), sides=16, top=0.395))
        p.append(rod("dark", 0.43, 0.14, (x, y, top + 0.02), sides=16))
        p.append(rod("hull", 0.32, 0.03, (x, y, top + 0.09), sides=16))
    p += ladder(-1.72, 1.30, 0.3, 5.3, 1)
    p.append(rod("steel", 0.78, 0.05, (-1.20, 1.30, 4.55), sides=16))
    p.append(lathe_z("steel", 0.76, 0.025, 5.05, (-1.20, 1.30), 16))
    for k in range(8):
        a = math.tau * k / 8
        at = (-1.20 + math.cos(a) * 0.76, 1.30 + math.sin(a) * 0.76)
        p.append(beam("steel", (*at, 4.55), (*at, 5.05), 0.03))
    # Tank for the melt, with a domed lid, a ladder and pipework.
    p.append(rod("concrete", 0.98, 0.24, (1.62, 1.20, 0.38), sides=20, bevel=0.02))
    p.append(rod("white", 0.88, 2.10, (1.62, 1.20, 1.52), sides=20))
    p.append(rod("white", 0.88, 0.26, (1.62, 1.20, 2.70), sides=20, top=0.30))
    p.append(rod("steel", 0.16, 0.22, (1.62, 1.20, 2.92), sides=10))
    for z in (0.62, 1.30):
        p.append(rod("steel", 0.90, 0.06, (1.62, 1.20, z), sides=20))
    p.append(rod("paint", 0.893, 0.42, (1.62, 1.20, 2.12), sides=20))
    p += ladder(1.62, 2.12, 0.4, 2.75, 0)
    p.append(tube("brass", [(1.62, 1.20, 3.0), (1.62, 1.20, 3.40), (1.55, 1.20, 3.52), (0.98, 1.36, 3.52), (0.30, 1.48, 3.52)], 0.085, 8))
    p.append(tube("brass", [(0.95, 0.50, 1.50), (0.95, 0.72, 1.50), (1.02, 0.85, 1.50), (1.20, 1.0, 1.50)], 0.085, 8))
    p.append(tube("steel", [(0.10, 1.50, 1.70), (-0.55, 1.42, 1.70), (-1.20, 1.30, 1.70)], 0.15, 10))
    p.append(tube("steel", [(-1.20, 0.45, 2.20), (-1.20, 0.85, 2.20), (-1.20, 1.30, 2.45)], 0.17, 10))
    # Gold bars, ready to ship.
    p.append(box("wood", (0.90, 0.62, 0.12), (-0.75, -2.35, 0.37), bevel=0))
    for z, n in ((0.48, 4), (0.61, 3), (0.74, 2)):
        for i in range(n):
            p.append(box("gold", (0.17, 0.46, 0.12), (-0.75 + (i - (n - 1) / 2) * 0.20, -2.35, z), taper=(0.7, 0.88), bevel=0.0))
    p += barrel("hull", 2.35, -0.55) + barrel("paint", 2.30, -1.12)
    return join(p, "Refinery")


def lathe_z(material, radius, thick, z, at, sides):
    """A thin ring lying flat."""
    return tube(material, [(at[0] + math.cos(math.tau * k / sides) * radius, at[1] + math.sin(math.tau * k / sides) * radius, z) for k in range(sides + 1)], thick, 5)


def workshop():
    p = [foundation()]
    x0, x1, y0, y1 = -2.05, 1.75, -1.65, 1.65
    mid = (x0 + x1) / 2
    p.append(box("concrete", (x1 - x0 + 0.1, y1 - y0 + 0.1, 0.34), (mid, 0, 0.45), bevel=0.02))
    # Iron walls between steel posts; the front leaves room for the gate.
    p.append(ribbed("sheet", (x1, y0, 0.6), (x1, y1, 0.6), (x1, y1, 2.7), (x1, y0, 2.7)))
    p.append(ribbed("sheet", (x1, y1, 0.6), (x0, y1, 0.6), (x0, y1, 2.7), (x1, y1, 2.7)))
    p.append(ribbed("sheet", (x0, y1, 0.6), (x0, y0, 0.6), (x0, y0, 2.7), (x0, y1, 2.7)))
    for a, b in ((x0, mid - 1.15), (mid + 1.15, x1)):
        p.append(ribbed("sheet", (a, y0, 0.6), (b, y0, 0.6), (b, y0, 2.7), (a, y0, 2.7)))
    for x in (x0, mid - 1.15, mid + 1.15, x1):
        p.append(box("steel", (0.14, 0.14, 2.5), (x, y0, 1.5), bevel=0))
    for x in (x0, x1):
        p.append(box("steel", (0.14, 0.14, 2.5), (x, y1, 1.5), bevel=0))
    p += gable("paint", "sheet", mid, 0, (x1 - x0) / 2, y1 - y0, 2.7, 1.15, 0.28)
    # Roller gate, half open, with a dark workshop behind it.
    p.append(box("hull", (2.2, 1.6, 0.03), (mid, y0 + 0.75, 0.64), bevel=0))
    p.append(box("hull", (2.2, 0.03, 2.1), (mid, y0 + 1.5, 1.65), bevel=0))
    p.append(ribbed("steel", (mid - 1.1, y0 + 0.03, 1.55), (mid - 1.1, y0 + 0.03, 2.55), (mid + 1.1, y0 + 0.03, 2.55), (mid + 1.1, y0 + 0.03, 1.55), 0.16, 0.03))
    p.append(rod("steel", 0.17, 2.4, (mid, y0 - 0.06, 2.62), (0, math.pi / 2, 0), 10))
    p.append(box("dark", (2.3, 0.10, 0.10), (mid, y0, 1.52), bevel=0))
    # Inside: a bench and a wheel to repair.
    p.append(box("wood", (0.95, 0.5, 0.07), (mid + 0.5, y0 + 1.15, 1.25), bevel=0))
    p.append(box("red", (0.85, 0.42, 0.55), (mid + 0.5, y0 + 1.15, 0.92), bevel=0.02))
    # A cog on the gable as a sign.
    p.append(rod("white", 0.36, 0.10, (mid, y0 - 0.05, 3.22), (math.pi / 2, 0, 0), 18))
    for k in range(9):
        a = math.tau * k / 9
        p.append(box("white", (0.13, 0.10, 0.15), (mid + math.sin(a) * 0.40, y0 - 0.05, 3.22 + math.cos(a) * 0.40), (0, a, 0), 0))
    p.append(rod("dark", 0.15, 0.13, (mid, y0 - 0.06, 3.22), (math.pi / 2, 0, 0), 12))
    p += window(x1 + 0.06, -0.75, 1.75, 0.85, 0.65, 1) + window(x1 + 0.06, 0.55, 1.75, 0.85, 0.65, 1)
    p += window(x0 - 0.06, -0.75, 1.75, 0.85, 0.65, 3) + window(x0 - 0.06, 0.55, 1.75, 0.85, 0.65, 3)
    for x, y in ((mid - 0.95, 0.75), (mid + 0.95, -0.5)):
        p.append(rod("steel", 0.17, 0.5, (x, y, 3.45), sides=10))
        p.append(rod("dark", 0.27, 0.14, (x, y, 3.78), sides=10, top=0.05))
    # Lattice crane with a hook over the yard.
    cx, cy, w = 2.30, 1.10, 0.16
    p.append(box("concrete", (0.62, 0.62, 0.36), (cx, cy, 0.46), bevel=0.03))
    posts = [(cx - w, cy - w), (cx + w, cy - w), (cx + w, cy + w), (cx - w, cy + w)]
    for a, b in zip(posts, posts[1:] + posts[:1]):
        p.append(beam("steel", (*a, 0.6), (*a, 5.45), 0.06))
        for i in range(8):
            z = 0.7 + i * 0.58
            p.append(beam("steel", (*(a if i % 2 else b), z), (*(b if i % 2 else a), z + 0.58), 0.035))
    p.append(box("paint", (0.52, 0.52, 0.26), (cx, cy, 5.52), bevel=0.02))
    p.append(beam("steel", (cx, cy, 5.6), (cx, cy, 6.35), 0.10))
    for s in (-1, 1):
        p.append(beam("steel", (cx + 0.55, cy + s * 0.13, 5.72), (cx - 3.0, cy + s * 0.13, 5.72), 0.06))
    p.append(beam("steel", (cx + 0.55, cy, 5.98), (cx - 2.9, cy, 5.98), 0.06))
    for i in range(9):
        x = cx + 0.45 - i * 0.38
        for s in (-1, 1):
            p.append(beam("steel", (x, cy + s * 0.13, 5.72), (x - 0.19, cy, 5.98), 0.03))
            p.append(beam("steel", (x - 0.19, cy, 5.98), (x - 0.38, cy + s * 0.13, 5.72), 0.03))
    p.append(between("dark", (cx, cy, 6.33), (cx - 2.5, cy, 6.0), 0.018, 4))
    p.append(box("concrete", (0.42, 0.42, 0.46), (cx + 0.45, cy, 5.55), bevel=0.02))
    p.append(box("dark", (0.30, 0.34, 0.12), (cx - 2.3, cy, 5.64), bevel=0))
    p.append(between("dark", (cx - 2.3, cy, 5.6), (cx - 2.3, cy, 4.75), 0.018, 4))
    p.append(box("paint", (0.16, 0.12, 0.24), (cx - 2.3, cy, 4.68), bevel=0.01))
    p.append(tube("steel", [(cx - 2.3, cy, 4.58), (cx - 2.3, cy, 4.48), (cx - 2.21, cy, 4.38), (cx - 2.30, cy, 4.31), (cx - 2.39, cy, 4.38)], 0.03, 5))
    # Yard: tyres, barrels and crates.
    for i in range(3):
        tyre = lathe("rubber", [(0.20, -0.10), (0.36, -0.12), (0.40, 0.0), (0.36, 0.12), (0.20, 0.10)], 16)
        tyre.data.transform(place((-1.60 + 0.03 * (i % 2), -2.22, 0.42 + i * 0.235), (0, math.pi / 2, 0)))
        p.append(tyre)
    p += barrel("paint", 2.22, -0.55) + barrel("hull", 2.36, -0.02)
    p.append(box("wood", (0.62, 0.52, 0.50), (1.35, -2.18, 0.55), (0, 0, 0.2), 0.015))
    p.append(box("wood", (0.42, 0.40, 0.36), (1.32, -2.16, 0.98), (0, 0, -0.25), 0.015))
    return join(p, "Workshop")


def artillery():
    p = [foundation()]
    p.append(rod("concrete", 1.75, 0.70, (0, 0, 0.62), sides=24, bevel=0.05))
    p.append(rod("steel", 1.52, 0.44, (0, 0, 1.12), sides=24, bevel=0.03, top=1.46))
    for k in range(16):
        a = math.tau * k / 16
        p.append(rod("dark", 0.045, 0.06, (math.cos(a) * 1.62, math.sin(a) * 1.62, 0.99), sides=6))
    # Sandbags all around, with a gap at the back for the crew.
    rng = random.Random(8)
    for row, (radius, count) in enumerate(((2.62, 22), (2.58, 22), (2.52, 21))):
        for k in range(count):
            a = math.tau * (k + 0.5 * (row % 2)) / count - math.pi / 2
            if abs(math.remainder(a + math.pi / 2, math.tau)) < 0.34 - row * 0.02:
                continue
            bag = box("sandbag", (0.42 + rng.uniform(-0.03, 0.03), 0.76, 0.27), (math.cos(a) * radius, math.sin(a) * radius, 0.43 + row * 0.235), (rng.uniform(-0.05, 0.05), rng.uniform(-0.08, 0.08), a + rng.uniform(-0.09, 0.09)), 0.09, 2)
            p.append(bag)
    # Steps, ammunition and a radio mast.
    for i in range(2):
        p.append(box("concrete", (0.90, 0.32, 0.22 + 0.22 * i), (0, -2.22 + i * 0.32, 0.40 + 0.11 * i), bevel=0.02))
    for x, turn in ((-1.05, 0.5), (1.08, -0.45)):
        p.append(box("hull", (0.62, 0.36, 0.34), (x, -1.80, 0.47), (0, 0, turn), 0.015))
        p.append(box("paint", (0.64, 0.10, 0.35), (x, -1.80, 0.47), (0, 0, turn), 0))
    for i in range(4):
        x, y = -1.75 + 0.17 * (i % 2), -1.15 + 0.17 * (i // 2)
        p.append(rod("brass", 0.075, 0.44, (x, y, 0.52), sides=10))
        p.append(rod("dark", 0.075, 0.26, (x, y, 0.87), sides=10, top=0.012))
    p.append(rod("dark", 0.03, 3.2, (1.85, -1.10, 1.9), sides=6, top=0.012))
    p.append(box("paint", (0.60, 0.02, 0.36), (1.54, -1.10, 3.20), bevel=0))
    return join(p, "Artillery")


def turret():
    """Turns on the artillery's base; the gun points along +Y."""
    p = [rod("dark", 1.36, 0.12, (0, 0, 0.0), sides=24), rod("steel", 1.26, 0.14, (0, 0, 0.12), sides=24, bevel=0.03)]
    # Armoured housing, open at the back.
    p.append(loft("paint", [
        (-1.00, [(0.92, 0.18), (1.02, 0.70), (0.80, 1.42)]),
        (0.55, [(1.00, 0.18), (1.12, 0.70), (0.86, 1.52)]),
        (1.12, [(0.86, 0.18), (0.94, 0.62), (0.70, 1.02)]),
    ], 0.05, 2))
    p.append(box("dark", (1.30, 0.05, 0.86), (0, -1.02, 0.76), bevel=0))
    p.append(box("steel", (1.10, 0.10, 0.10), (0, -1.06, 1.28), bevel=0.02))
    for s in (-1, 1):
        for y in (-0.7, -0.2, 0.3):
            p.append(rod("steel", 0.035, 0.05, (s * 1.08, y, 0.70), (0, math.pi / 2, 0), 6))
        p.append(tube("steel", [(s * 0.98, -0.75, 1.02), (s * 1.12, -0.72, 1.05), (s * 1.14, 0.20, 1.10), (s * 1.02, 0.25, 1.06)], 0.025, 5))
        p.append(box("steel", (0.12, 0.70, 0.62), (s * 0.40, 0.72, 1.42), (0.2, 0, 0), 0.03))
        p.append(rod("dark", 0.16, 0.12, (s * 0.48, 0.70, 1.52), (0, math.pi / 2, 0), 12))
    p.append(rod("white", 0.24, 0.10, (-0.52, -0.45, 1.50), sides=14, bevel=0.02))
    p.append(box("dark", (0.22, 0.20, 0.18), (0.55, -0.10, 1.58), bevel=0.02))
    p.append(box("glass", (0.16, 0.03, 0.09), (0.55, 0.01, 1.60), bevel=0))
    # The gun at 40 degrees, with recoil cylinders and a muzzle brake.
    start, aim = Vector((0, 0.62, 1.22)), Vector((0, math.cos(math.radians(40)), math.sin(math.radians(40))))
    up = Vector((0, -aim.z, aim.y))
    def on(d, h=0.0, x=0.0):
        return start + aim * d + up * h + Vector((x, 0, 0))
    p.append(beam("steel", on(-0.55), on(0.75), 0.56, 0.60))
    p.append(between("steel", on(0.7), on(1.7), 0.27, 16, 0.24))
    p.append(between("dark", on(1.6), on(3.75), 0.185, 16, 0.155))
    p.append(between("paint", on(2.55), on(2.85), 0.195, 16, 0.19))
    p.append(between("steel", on(3.60), on(4.12), 0.24, 14, 0.22, 0.02))
    p.append(between("hull", on(4.10), on(4.135), 0.13, 12))
    for d in (3.74, 3.93):
        p.append(beam("hull", on(d, 0, -0.25), on(d, 0, 0.25), 0.09, 0.20))
    for s in (-1, 1):
        p.append(between("steel", on(0.2, 0.36, s * 0.13), on(1.75, 0.34, s * 0.13), 0.085, 10))
        p.append(between("brass", on(1.7, 0.34, s * 0.13), on(2.05, 0.33, s * 0.13), 0.05, 8))
    p.append(between("steel", on(1.98, -0.02), on(2.10, -0.02), 0.27, 14))
    p.append(beam("steel", on(2.04, 0.0), on(2.04, 0.42), 0.36, 0.10))
    return join(p, "Turret")


# --- Baking ------------------------------------------------------------------

def nodes_for(name, what):
    """Rebuilds a material so that it shows one aspect as plain light."""
    color, rough, metal, paint, wear = MATERIALS[name]
    mat = bpy.data.materials[name]
    mat.use_nodes = True
    tree = mat.node_tree
    tree.nodes.clear()
    new, link = tree.nodes.new, tree.links.new

    def math_node(op, a, b=0.0, clamp=False):
        n = new("ShaderNodeMath")
        n.operation = op
        n.use_clamp = clamp
        for i, x in enumerate((a, b)):
            if isinstance(x, (int, float)):
                n.inputs[i].default_value = x
            else:
                link(x, n.inputs[i])
        return n.outputs[0]

    def noise_node(scale, detail=6.0):
        n = new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        link(place_node.outputs["Object"], n.inputs["Vector"])
        return n.outputs[0]

    def ramp(x, low, high):
        return math_node("DIVIDE", math_node("SUBTRACT", x, low), high - low, True)

    def mix(a, b, t):
        n = new("ShaderNodeMix")
        n.data_type = "RGBA"
        link(t, n.inputs["Factor"]) if not isinstance(t, (int, float)) else setattr(n.inputs["Factor"], "default_value", t)
        for x, slot in ((a, 6), (b, 7)):
            if isinstance(x, tuple):
                n.inputs[slot].default_value = (*x, 1)
            else:
                link(x, n.inputs[slot])
        return n.outputs[2]

    def grey(x):
        n = new("ShaderNodeCombineColor")
        for i in range(3):
            link(x, n.inputs[i])
        return n.outputs[0]

    place_node = new("ShaderNodeTexCoord")
    geometry = new("ShaderNodeNewGeometry")
    out = new("ShaderNodeOutputMaterial")
    bevel = new("ShaderNodeBevel")
    bevel.samples = 8
    bevel.inputs["Radius"].default_value = SURROUNDINGS["edge"]
    dot = new("ShaderNodeVectorMath")
    dot.operation = "DOT_PRODUCT"
    link(bevel.outputs[0], dot.inputs[0])
    link(geometry.outputs["Normal"], dot.inputs[1])
    edge = ramp(math_node("SUBTRACT", 1.0, dot.outputs["Value"]), 0.02, 0.16)
    grime = noise_node(2.2)
    fine = noise_node(17.0)

    if what == "normal":
        soft = new("ShaderNodeBevel")
        soft.samples = 8
        soft.inputs["Radius"].default_value = 0.018
        bump = new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = 0.45 if name == "ore" else 0.12
        bump.inputs["Distance"].default_value = 0.05
        link(noise_node(7.0 if name == "ore" else 30.0), bump.inputs["Height"])
        link(soft.outputs[0], bump.inputs["Normal"])
        shader = new("ShaderNodeBsdfDiffuse")
        link(bump.outputs[0], shader.inputs["Normal"])
        link(shader.outputs[0], out.inputs[0])
        return mat

    split = new("ShaderNodeSeparateXYZ")
    link(place_node.outputs["Object"], split.inputs[0])
    if name == "ore":
        # Gold runs through the rock in thin sheets, next to rusty quartz.
        warp = new("ShaderNodeTexNoise")
        warp.inputs["Scale"].default_value = 1.35
        warp.inputs["Detail"].default_value = 5.0
        link(place_node.outputs["Object"], warp.inputs["Vector"])
        sheet = math_node("ABSOLUTE", math_node("SUBTRACT", warp.outputs[0], 0.5))
        gold = math_node("MULTIPLY", math_node("SUBTRACT", 1.0, ramp(sheet, 0.009, 0.019)), ramp(noise_node(3.4), 0.38, 0.46))
        flecks = ramp(noise_node(21.0, 2.0), 0.70, 0.74)
        gold = math_node("MAXIMUM", gold, flecks)
        halo = math_node("SUBTRACT", 1.0, ramp(sheet, 0.015, 0.05))
        stone = mix(mix((0.075, 0.072, 0.072), (0.27, 0.26, 0.25), ramp(grime, 0.3, 0.7)), (0.26, 0.15, 0.08), math_node("MULTIPLY", halo, 0.5))
        result = {
            "albedo": lambda: mix(stone, mix((0.95, 0.56, 0.10), (1.0, 0.72, 0.24), fine), gold),
            "mask": lambda: grey(gold),
            "rough": lambda: grey(math_node("SUBTRACT", 0.88, math_node("MULTIPLY", gold, 0.56))),
            "metal": lambda: grey(gold),
        }[what]()
    else:
        worn = math_node("MULTIPLY", math_node("MULTIPLY", edge, ramp(fine, 0.42, 0.56)), wear)
        # Dust and mud splash up from the wheels.
        low = math_node("SUBTRACT", 1.0, ramp(split.outputs[2], *SURROUNDINGS["mud"]))
        dirt = math_node("MULTIPLY", ramp(math_node("ADD", grime, math_node("MULTIPLY", low, 0.32)), 0.55, 0.85), 0.62)
        if name in ("glass", "lamp"):
            dirt = math_node("MULTIPLY", dirt, 0.25)
        if name == "rubber":
            dirt = math_node("MULTIPLY", ramp(grime, 0.35, 0.75), 0.42)
        shade = mix(tuple(c * 0.80 for c in color), tuple(min(c * 1.10, 1) for c in color), ramp(grime, 0.3, 0.7))
        clean = math_node("MULTIPLY", math_node("SUBTRACT", 1.0, worn), math_node("SUBTRACT", 1.0, dirt))
        result = {
            "albedo": lambda: mix(mix(shade, (0.30, 0.27, 0.24), worn), (0.27, 0.20, 0.125), dirt),
            "mask": lambda: grey(math_node("MULTIPLY", clean, paint)),
            "rough": lambda: grey(math_node("ADD", math_node("MULTIPLY", clean, rough + 0.0), math_node("MULTIPLY", math_node("SUBTRACT", 1.0, clean), 0.85))),
            "metal": lambda: grey(math_node("MAXIMUM", math_node("MULTIPLY", clean, metal), math_node("MULTIPLY", worn, 0.6))),
        }[what]()
    light = new("ShaderNodeEmission")
    link(result, light.inputs[0])
    link(light.outputs[0], out.inputs[0])
    return mat


def unwrap(objects):
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objects:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.003)
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.average_islands_scale()
    bpy.ops.uv.pack_islands(margin=0.004)
    bpy.ops.object.mode_set(mode="OBJECT")


def bake(objects, prefix, size):
    passes = {}
    for what in ("albedo", "mask", "rough", "metal", "normal", "ao"):
        image = bpy.data.images.new(f"{prefix}_{what}", size, size, float_buffer=False)
        image.colorspace_settings.name = "sRGB" if what == "albedo" else "Non-Color"
        for name in MATERIALS:
            mat = nodes_for(name, "normal" if what == "ao" else what)
            target = mat.node_tree.nodes.new("ShaderNodeTexImage")
            target.image = image
            mat.node_tree.nodes.active = target
        bpy.context.scene.cycles.samples = 64 if what == "ao" else 12
        for i, ob in enumerate(objects):
            for other in objects:
                other.hide_render = other != ob
            bpy.ops.object.select_all(action="DESELECT")
            ob.select_set(True)
            bpy.context.view_layer.objects.active = ob
            kind = {"normal": "NORMAL", "ao": "AO"}.get(what, "EMIT")
            bpy.ops.object.bake(type=kind, margin=6, use_clear=i == 0)
        path = OUT / f"_{prefix}_{what}.png"
        image.filepath_raw = str(path)
        image.file_format = "PNG"
        image.save()
        passes[what] = Image.open(path).convert("RGB")
        passes[what].load()
        path.unlink()
    for ob in objects:
        ob.hide_render = False
    albedo = passes["albedo"].copy()
    albedo.putalpha(passes["mask"].getchannel(0))
    albedo.save(OUT / f"{prefix}_albedo.png", optimize=True)
    Image.merge("RGB", [passes[k].getchannel(0) for k in ("ao", "rough", "metal")]).save(OUT / f"{prefix}_orm.png", optimize=True)
    passes["normal"].save(OUT / f"{prefix}_normal.png", optimize=True)


def export(objects, name):
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objects:
        ob.data.materials.clear()
        ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT / f"{name}.glb"), use_selection=True, export_materials="NONE", export_yup=True, export_animations=False)


def main():
    OUT.mkdir(exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.world = bpy.data.worlds.new("world")
    for name in MATERIALS:
        bpy.data.materials.new(name)

    only = sys.argv[1] if len(sys.argv) > 1 else ""
    share = float(sys.argv[2]) if len(sys.argv) > 2 else 1.0
    if only in ("", "truck"):
        truck = [truck_body(), truck_wheel(), truck_propeller()]
        unwrap(truck)
        report(truck)
        bake(truck, "truck", int(1024 * share))
        export(truck, "truck")
        for ob in truck:
            bpy.data.objects.remove(ob)
    if only in ("", "buildings"):
        SURROUNDINGS.update(mud=(0.25, 1.5), edge=0.05)
        buildings = [mine(), mine_wheel(), refinery(), workshop(), artillery(), turret()]
        # At their real height, so that they get the right amount of mud.
        moving = {buildings[1]: 6.55, buildings[5]: 1.40}
        for ob, height in moving.items():
            ob.data.transform(Matrix.Translation((0, 0, height)))
        unwrap(buildings)
        report(buildings)
        bake(buildings, "buildings", int(2048 * share))
        for ob, height in moving.items():
            ob.data.transform(Matrix.Translation((0, 0, -height)))
        export(buildings, "buildings")
        for ob in buildings:
            bpy.data.objects.remove(ob)
    if only in ("", "ore"):
        ore = ore_cluster("Ore", True)
        unwrap([ore])
        bake([ore], "ore", int(512 * share))
        ore.hide_render = True
        far = ore_cluster("OreFar", False)
        unwrap([far])
        bake([far], "ore_far", int(128 * share))
        report([ore, far])
        export([ore, far], "ore")


def report(objects):
    for ob in objects:
        ob.data.calc_loop_triangles()
        print("triangles", ob.name, len(ob.data.loop_triangles), "size", [round(x, 2) for x in ob.dimensions])


main()

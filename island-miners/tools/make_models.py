"""Models the truck and the ore in Blender and bakes their textures.

Needs Python 3.13 with `pip install bpy pillow` (Blender as a module).
Run:  python tools/make_models.py [truck|ore]

In Blender the truck looks along +Y with Z up; in Godot that becomes -Z and Y.
"""
import math
import pathlib
import random
import sys

import bpy  # must come first: it brings the modules below
import bmesh
from mathutils import Matrix, Vector, noise
from PIL import Image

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
    "ore": ((0.13, 0.115, 0.105), 0.85, 0.0, 0.0, 0.0),
}


# --- Modelling ---------------------------------------------------------------

def finish(bm, material, bevel=0.0, segments=2):
    """Turns a bmesh into an object with one material and rounded edges."""
    mesh = bpy.data.meshes.new(material)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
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
    bevel.inputs["Radius"].default_value = 0.035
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
        low = math_node("SUBTRACT", 1.0, ramp(split.outputs[2], 0.7, 2.1))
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
    if only != "ore":
        truck = [truck_body(), truck_wheel(), truck_propeller()]
        unwrap(truck)
        report(truck)
        bake(truck, "truck", 1024)
        export(truck, "truck")
        for ob in truck:
            bpy.data.objects.remove(ob)
    if only != "truck":
        ore = ore_cluster("Ore", True)
        unwrap([ore])
        bake([ore], "ore", 512)
        ore.hide_render = True
        far = ore_cluster("OreFar", False)
        unwrap([far])
        bake([far], "ore_far", 128)
        report([ore, far])
        export([ore, far], "ore")


def report(objects):
    for ob in objects:
        ob.data.calc_loop_triangles()
        print("triangles", ob.name, len(ob.data.loop_triangles), "size", [round(x, 2) for x in ob.dimensions])


main()

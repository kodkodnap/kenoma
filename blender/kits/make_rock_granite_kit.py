"""Genera 4 afloramientos de granito alpino (LOD0/LOD1) para MultiMesh en Kenoma.

Ejecutar: blender -b -P blender/kits/make_rock_granite_kit.py
"""
import math
import random
from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "godot" / "assets" / "models" / "kit"
BOTTOM = -0.30
SNOW_NORMAL_Z = 0.58


def material(name, hex_rgb, roughness):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = tuple(
        int(hex_rgb[i:i + 2], 16) / 255.0 for i in (0, 2, 4)
    ) + (1.0,)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = 0.0
    return mat


class Geo:
    def __init__(self):
        self.verts = []
        self.faces = []  # (indices, material_index)

    def face(self, indices, mat=0):
        self.faces.append((tuple(indices), mat))

    def quad(self, a, b, c, d, mat=0):
        self.face((a, b, c), mat)
        self.face((a, c, d), mat)


def add_stack(geo, seed, sides, layers, rx, ry, top, cx=0.0, cy=0.0):
    """Apila lajas: pared vertical + repisa horizontal por estrato."""
    rng = random.Random(seed)
    phase = rng.random() * math.tau
    rings = []
    heights = [BOTTOM + (top - BOTTOM) * (i + 1) / layers for i in range(layers)]
    for layer in range(layers):
        # Escala decreciente y desplazamiento pequeño: la huella superior siempre
        # cabe en la inferior, así las repisas no se autointersecan.
        scale = 1.0 - 0.16 * layer
        jitter = [0.90 + 0.10 * rng.random() for _ in range(sides)]
        off_x = (rng.random() - 0.5) * 0.08 * rx * (1 if layer else 0)
        off_y = (rng.random() - 0.5) * 0.08 * ry * (1 if layer else 0)
        rings.append([
            (cx + off_x + math.cos(phase + math.tau * j / sides) * rx * jitter[j] * scale,
             cy + off_y + math.sin(phase + math.tau * j / sides) * ry * jitter[j] * scale)
            for j in range(sides)
        ])

    low = len(geo.verts)
    geo.verts.extend((x, y, BOTTOM) for x, y in rings[0])
    center = len(geo.verts)
    geo.verts.append((sum(x for x, _ in rings[0]) / sides,
                      sum(y for _, y in rings[0]) / sides, BOTTOM))
    for j in range(sides):
        geo.face((center, low + (j + 1) % sides, low + j))

    for i in range(layers):
        base = len(geo.verts)
        z_base = BOTTOM if i == 0 else heights[i - 1]
        geo.verts.extend((x, y, z_base) for x, y in rings[i])
        upper = len(geo.verts)
        geo.verts.extend((x, y, heights[i]) for x, y in rings[i])
        for j in range(sides):
            k = (j + 1) % sides
            geo.quad(base + j, base + k, upper + k, upper + j)
        if i < layers - 1:
            inner = len(geo.verts)
            geo.verts.extend((x, y, heights[i]) for x, y in rings[i + 1])
            for j in range(sides):
                k = (j + 1) % sides
                geo.quad(upper + j, upper + k, inner + k, inner + j, 1)

    center = len(geo.verts)
    geo.verts.append((sum(x for x, _ in rings[-1]) / sides,
                      sum(y for _, y in rings[-1]) / sides, heights[-1]))
    for j in range(sides):
        geo.face((center, upper + j, upper + (j + 1) % sides), 1)


def fit(geo, width, height, depth):
    """Centra en X/Y y deja la base enterrada a -0.30 m en Y (glTF)."""
    xs, ys, zs = zip(*geo.verts)
    sx = width / (max(xs) - min(xs))
    sy = depth / (max(ys) - min(ys))
    sz = height / (max(zs) - min(zs))
    cx, cy, z0 = (max(xs) + min(xs)) / 2, (max(ys) + min(ys)) / 2, min(zs)
    geo.verts = [((x - cx) * sx, (y - cy) * sy, (z - z0) * sz + BOTTOM)
                 for x, y, z in geo.verts]


def make_object(name, geo, mats):
    mesh = bpy.data.meshes.new(name + "_mesh")
    mesh.from_pydata(geo.verts, [], [f for f, _ in geo.faces])
    mesh.update()
    for mat in mats:
        mesh.materials.append(mat)
    for poly, (_, mat_index) in zip(mesh.polygons, geo.faces):
        poly.use_smooth = False
        poly.material_index = 1 if poly.normal.z > SNOW_NORMAL_Z else mat_index
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def clear_scene():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)


def export_variant(base, size, lods, mats):
    clear_scene()
    for suffix, stones in lods:
        geo = Geo()
        for params in stones:
            add_stack(geo, **params)
        fit(geo, *size)
        obj = make_object("%s_%s" % (base, suffix), geo, mats)
        print("  %s: %d tris" % (obj.name, len(geo.faces)))
    target = OUT / (base + ".glb")
    bpy.ops.export_scene.gltf(filepath=str(target), export_format="GLB",
                              use_selection=False, export_yup=True)
    print("EXPORTED", target)


def main():
    granite = material("Mat_Granite_Alpine", "2E353F", 0.90)
    snow = material("Mat_Snow_Cap", "8EA3BE", 0.84)
    mats = (granite, snow)

    export_variant("rock_outcrop_slab_v1", (3.2, 1.8, 2.6), [
        ("LOD0", [dict(seed=11, sides=8, layers=4, rx=1.8, ry=1.6, top=1.5)]),
        ("LOD1", [dict(seed=12, sides=5, layers=3, rx=1.8, ry=1.6, top=1.5)]),
    ], mats)

    export_variant("rock_outcrop_crag_v2", (2.4, 2.8, 2.2), [
        ("LOD0", [dict(seed=21, sides=8, layers=5, rx=1.2, ry=1.1, top=2.5)]),
        ("LOD1", [dict(seed=22, sides=5, layers=3, rx=1.2, ry=1.1, top=2.5)]),
    ], mats)

    cluster_lod0 = [
        dict(seed=31, sides=7, layers=2, rx=1.0, ry=0.9, top=0.8),
        dict(seed=32, sides=7, layers=2, rx=0.6, ry=0.55, top=0.6, cx=1.2, cy=0.5),
        dict(seed=33, sides=7, layers=2, rx=0.5, ry=0.5, top=0.45, cx=-0.9, cy=-0.8),
    ]
    cluster_lod1 = [
        dict(seed=34, sides=5, layers=1, rx=1.0, ry=0.9, top=0.8),
        dict(seed=35, sides=5, layers=1, rx=0.6, ry=0.55, top=0.6, cx=1.2, cy=0.5),
        dict(seed=36, sides=5, layers=1, rx=0.5, ry=0.5, top=0.45, cx=-0.9, cy=-0.8),
    ]
    export_variant("rock_boulder_cluster_v3", (2.2, 1.1, 1.9), [
        ("LOD0", cluster_lod0),
        ("LOD1", cluster_lod1),
    ], mats)

    export_variant("rock_scree_low_v4", (1.6, 0.6, 1.4), [
        ("LOD0", [dict(seed=41, sides=8, layers=3, rx=1.6, ry=1.4, top=0.3)]),
        ("LOD1", [dict(seed=42, sides=5, layers=2, rx=1.6, ry=1.4, top=0.3)]),
    ], mats)


if __name__ == "__main__":
    main()

"""Genera 4 balizas retro-80 de Kenoma como GLB de una sola malla.

Uso:
  C:/Program Files/Blender Foundation/Blender 5.2/blender.exe -b -P blender/kits/make_terrain_markers_kit.py

1 unidad = 1 metro. En Blender Z es arriba; el suelo es z=0 y el fuste
enterrado llega a z=-0.35. glTF exporta con +Y up, así que y=0 en Godot.
"""

import math
import os

import bpy

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(ROOT, "godot", "assets", "models", "kit")

bpy.ops.wm.read_factory_settings(use_empty=True)


def rgb(hex_color):
    return tuple(int(hex_color[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


def make_material(name, hex_color, roughness, metallic=0.0,
                  emission_hex=None, emission_strength=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")

    def socket(*names):
        for candidate in names:
            if candidate in bsdf.inputs:
                return bsdf.inputs[candidate]
        raise RuntimeError("Principled no tiene: " + " / ".join(names))

    socket("Base Color").default_value = (*rgb(hex_color), 1.0)
    socket("Roughness").default_value = roughness
    socket("Metallic").default_value = metallic
    if emission_hex is not None:
        socket("Emission Color", "Emission").default_value = (*rgb(emission_hex), 1.0)
        socket("Emission Strength").default_value = emission_strength
    return mat


MAT_CONCRETE = make_material("Mat_Concrete_80s", "565C64", 0.90)
MAT_STEEL = make_material("Mat_Dark_Steel", "23282E", 0.58, 0.75)
MAT_WOOD = make_material("Mat_Wood_Pole", "3B2D23", 0.88)
MAT_BEACON = make_material("Mat_Beacon_Red", "E04646", 0.45,
                           emission_hex="E04646", emission_strength=0.25)
MAT_LAMP = make_material("Mat_Lamp_Amber", "FFB454", 0.35,
                         emission_hex="FFB454", emission_strength=0.8)
MAT_HAZARD = make_material("Mat_Hazard_Amber", "D98A2B", 0.62, 0.1)


def rotate(point, pivot, rx=0.0, ry=0.0):
    x, y, z = (point[i] - pivot[i] for i in range(3))
    if rx:
        c, s = math.cos(rx), math.sin(rx)
        y, z = y * c - z * s, y * s + z * c
    if ry:
        c, s = math.cos(ry), math.sin(ry)
        x, z = x * c + z * s, -x * s + z * c
    return (x + pivot[0], y + pivot[1], z + pivot[2])


class Builder:
    """Acumula vértices y triángulos ya indexados por material."""

    def __init__(self):
        self.verts = []
        self.tris = []  # (i0, i1, i2, material_index)
        self.mats = []

    def _mat_index(self, mat):
        if mat not in self.mats:
            self.mats.append(mat)
        return self.mats.index(mat)

    def poly(self, points, mat):
        base = len(self.verts)
        self.verts.extend(points)
        idx = self._mat_index(mat)
        for i in range(1, len(points) - 1):
            self.tris.append((base, base + i, base + i + 1, idx))

    def box(self, center, size, mat, rx=0.0, ry=0.0):
        cx, cy, cz = center
        hx, hy, hz = (s / 2.0 for s in size)
        local = [
            (cx - hx, cy - hy, cz - hz), (cx + hx, cy - hy, cz - hz),
            (cx + hx, cy + hy, cz - hz), (cx - hx, cy + hy, cz - hz),
            (cx - hx, cy - hy, cz + hz), (cx + hx, cy - hy, cz + hz),
            (cx + hx, cy + hy, cz + hz), (cx - hx, cy + hy, cz + hz),
        ]
        pts = [rotate(p, center, rx, ry) for p in local]
        for face in ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4),
                     (2, 3, 7, 6), (3, 0, 4, 7), (1, 2, 6, 5)):
            self.poly([pts[i] for i in face], mat)

    def square_frustum(self, z0, half0, z1, half1, mat):
        """Pilar de base cuadrada, sin transformaciones que aplicar."""
        def ring(z, h):
            return [(-h, -h, z), (h, -h, z), (h, h, z), (-h, h, z)]
        bottom, top = ring(z0, half0), ring(z1, half1)
        pts = bottom + top
        for face in ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4),
                     (2, 3, 7, 6), (3, 0, 4, 7), (1, 2, 6, 5)):
            self.poly([pts[i] for i in face], mat)

    def cylinder(self, z0, z1, r0, r1, mat, n=6, cx=0.0, cy=0.0, rx=0.0):
        pivot = (cx, cy, (z0 + z1) / 2.0)
        angle = 2.0 * math.pi / n
        bottom = [rotate((cx + r0 * math.cos(i * angle),
                          cy + r0 * math.sin(i * angle), z0), pivot, rx)
                  for i in range(n)]
        top = [rotate((cx + r1 * math.cos(i * angle),
                       cy + r1 * math.sin(i * angle), z1), pivot, rx)
               for i in range(n)]
        for i in range(n):
            j = (i + 1) % n
            self.poly([bottom[i], bottom[j], top[j], top[i]], mat)
        for i in range(1, n - 1):  # abanico del anillo: n-2 tris por tapa
            self.poly([bottom[0], bottom[i + 1], bottom[i]], mat)
            if r1 > 0.0:
                self.poly([top[0], top[i], top[i + 1]], mat)


def export_asset(builder, filename):
    mesh = bpy.data.meshes.new(filename)
    for mat in builder.mats:
        mesh.materials.append(mat)
    mesh.from_pydata(builder.verts, [], [t[:3] for t in builder.tris])
    mesh.update()
    for poly, tri in zip(mesh.polygons, builder.tris):
        poly.material_index = tri[3]

    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    obj = bpy.data.objects.new(filename, mesh)
    bpy.context.collection.objects.link(obj)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj

    kwargs = dict(
        filepath=os.path.join(OUT_DIR, filename + ".glb"),
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_cameras=False,
        export_lights=False,
        export_materials="EXPORT",
        export_normals=True,
        export_texcoords=False,
        export_tangents=False,
        export_extras=False,
        export_animations=False,
        export_skins=False,
        export_morph=False,
    )
    props = bpy.ops.export_scene.gltf.get_rna_type().properties.keys()
    bpy.ops.export_scene.gltf(**{k: v for k, v in kwargs.items() if k in props})
    print("[kit] %-28s %3d tris  %d materiales" %
          (filename, len(builder.tris), len(builder.mats)))


def trail_marker_pole():
    b = Builder()
    b.box((0, 0, 0.825), (0.18, 0.18, 2.35), MAT_STEEL)       # fuste enterrado
    b.box((0, 0, 1.80), (0.185, 0.185, 0.30), MAT_BEACON)     # banda alta
    b.box((0, 0, 1.25), (0.185, 0.185, 0.14), MAT_BEACON)     # banda baja
    b.box((0, 0, 2.025), (0.18, 0.18, 0.05), MAT_STEEL)       # remate
    return b  # 48 tris


def road_lamp_pole():
    b = Builder()
    b.cylinder(-0.35, 7.10, 0.17, 0.11, MAT_WOOD, n=8)        # poste cónico
    b.box((0, 0, 7.175), (0.24, 0.24, 0.15), MAT_STEEL)       # sombrerete
    b.box((0, 0, 6.90), (1.80, 0.13, 0.14), MAT_STEEL)        # cruceta
    for side in (-1, 1):
        b.box((side * 0.44, 0, 6.60), (0.08, 0.08, 0.62),
              MAT_STEEL, ry=side * math.radians(46))           # arriostre
        for z in (7.01, 7.11):                                 # aisladores
            b.cylinder(z, z + 0.08, 0.09, 0.07, MAT_STEEL, n=6,
                       cx=side * 0.62)
    b.box((0.70, 0, 6.62), (0.09, 0.09, 0.42), MAT_STEEL)     # soporte foco
    b.cylinder(6.05, 6.40, 0.20, 0.11, MAT_STEEL, n=8,
               cx=0.70, cy=0.16, rx=math.radians(32))         # campana
    b.box((0.70, 0.29, 6.08), (0.24, 0.02, 0.24), MAT_LAMP,
          rx=math.radians(32))                                # vidrio ámbar
    b.box((0.70, 0.12, 6.42), (0.06, 0.06, 0.18), MAT_STEEL)  # cuello
    b.box((0, 0, -0.01), (0.38, 0.38, 0.08), MAT_STEEL)       # collar base
    return b  # 232 tris


def survey_cairn_pylon():
    b = Builder()
    b.square_frustum(-0.35, 0.55, 1.35, 0.43, MAT_CONCRETE)   # pilar hormigón
    b.box((0, 0, 0.04), (1.12, 1.12, 0.08), MAT_STEEL)        # brida
    b.box((0, 0, 1.38), (0.88, 0.88, 0.06), MAT_STEEL)        # chapa superior
    b.box((0, -0.455, 0.85), (0.30, 0.02, 0.24), MAT_STEEL)   # placa
    b.cylinder(1.41, 1.92, 0.045, 0.045, MAT_STEEL, n=6)      # mástil
    b.box((0, 0, 1.79), (0.42, 0.02, 0.16), MAT_STEEL)        # veleta
    b.box((0, 0, 1.79), (0.02, 0.42, 0.16), MAT_STEEL)
    b.cylinder(1.92, 1.98, 0.12, 0.12, MAT_STEEL, n=6)        # plato antena
    b.cylinder(1.98, 2.10, 0.018, 0.018, MAT_STEEL, n=6)      # látigo
    return b  # 132 tris


def hazard_barrier_snow():
    b = Builder()
    for side in (-1, 1):
        b.box((side * 1.35, 0, -0.10), (0.42, 0.58, 0.50), MAT_CONCRETE)
        for front in (-1, 1):
            b.box((side * 0.98, front * 0.20, 0.475), (0.08, 0.08, 1.65),
                  MAT_STEEL, rx=front * math.radians(4))       # caballete
    b.box((0, 0, 0.30), (3.20, 0.10, 0.14), MAT_STEEL)        # rail inferior
    b.box((0, 0, 1.24), (3.20, 0.10, 0.14), MAT_STEEL)        # rail superior
    b.box((0, -0.06, 0.78), (3.10, 0.04, 0.62), MAT_HAZARD)   # franja ámbar
    for x in (-1.20, -0.40, 0.40, 1.20):                      # marcas gastadas
        b.box((x, -0.09, 0.78), (0.16, 0.02, 0.58), MAT_STEEL)
    b.box((0, 0.02, 0.62), (2.90, 0.06, 0.08), MAT_STEEL)     # travesaño
    return b  # 168 tris


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    for name, build in (
        ("trail_marker_pole_v1", trail_marker_pole),
        ("road_lamp_pole_v1", road_lamp_pole),
        ("survey_cairn_pylon_v1", survey_cairn_pylon),
        ("hazard_barrier_snow_v1", hazard_barrier_snow),
    ):
        export_asset(build(), name)


if __name__ == "__main__":
    main()

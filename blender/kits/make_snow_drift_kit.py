"""Genera 4 props de nieve esculpida por el viento (Kenoma).

Blender 5.2 headless:
  blender.exe -b -P blender/kits/make_snow_drift_kit.py

Cada GLB contiene dos mallas hermanas bajo la raiz: <nombre>_LOD0 y <nombre>_LOD1.
Escala 1 u = 1 m; origen en la base (z=0 en Blender); faldon perimetral a z=-0.20.
"""

import math
import os

import bpy

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(SCRIPT_DIR))
OUT_DIR = os.path.join(REPO, "godot", "assets", "models", "kit")
BOTTOM = -0.20


def srgb_to_linear(component):
    return component / 12.92 if component <= 0.04045 else ((component + 0.055) / 1.055) ** 2.4


def hex_linear(value):
    rgb = [int(value[i:i + 2], 16) / 255.0 for i in (1, 3, 5)]
    return tuple(srgb_to_linear(c) for c in rgb)


def clear_scene():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for collection in (bpy.data.meshes, bpy.data.materials):
        for block in list(collection):
            if block.users == 0:
                collection.remove(block)


def make_material(name, color, roughness):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    bsdf = next(node for node in material.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*hex_linear(color), 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = 0.0
    material.diffuse_color = (*hex_linear(color), 1.0)
    return material


def make_object(name, vertices, faces, face_materials, materials, flat_faces=()):
    mesh = bpy.data.meshes.new(name + "_mesh")
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    flat = set(flat_faces)
    for polygon in mesh.polygons:
        polygon.use_smooth = polygon.index not in flat
    # Solo las aristas de los cortes de madera quedan marcadas; la nieve es lisa.
    sharp_keys = set()
    for index in flat:
        sharp_keys.update(tuple(sorted(mesh.polygons[index].edge_keys[k]))
                          for k in range(len(mesh.polygons[index].edge_keys)))
    for edge in mesh.edges:
        edge.use_edge_sharp = tuple(sorted(edge.vertices)) in sharp_keys
    for material in materials:
        mesh.materials.append(material)
    for polygon in mesh.polygons:
        polygon.material_index = face_materials[polygon.index]
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def envelope(t, power=1.2):
    return max(0.0, 1.0 - (2.0 * t - 1.0) ** 2) ** power


def drift_geometry(nx, ny, length, depth, peak, height_fn):
    """Rejilla superior + faldon perimetral sumergido; devuelve (v, f, materiales)."""
    vertices = []
    for j in range(ny):
        v = j / (ny - 1)
        for i in range(nx):
            u = i / (nx - 1)
            vertices.append(((u - 0.5) * length, (v - 0.5) * depth,
                             max(0.0, peak * height_fn(u, v))))
    top_max = max(vertex[2] for vertex in vertices)
    if top_max > 1e-8:
        factor = peak / top_max
        vertices = [(x, y, z * factor) for x, y, z in vertices]

    faces = []
    for j in range(ny - 1):
        for i in range(nx - 1):
            a = j * nx + i
            b = a + 1
            c = a + nx + 1
            d = a + nx
            faces.extend(((a, b, c), (a, c, d)))

    perimeter = []
    perimeter.extend(i for i in range(nx))
    perimeter.extend(j * nx + nx - 1 for j in range(1, ny))
    perimeter.extend((ny - 1) * nx + i for i in range(nx - 2, -1, -1))
    perimeter.extend(j * nx for j in range(ny - 2, 0, -1))
    bottom_start = len(vertices)
    for index in perimeter:
        x, y, _ = vertices[index]
        vertices.append((x, y, BOTTOM))
    count = len(perimeter)
    for k in range(count):
        k2 = (k + 1) % count
        top_a, top_b = perimeter[k], perimeter[k2]
        low_a, low_b = bottom_start + k, bottom_start + k2
        faces.extend(((top_a, low_b, top_b), (top_a, low_a, low_b)))
    return vertices, faces, [0] * len(faces)


def tongue_height(u, v):
    """Lengua asimetrica: cresta ancha a barlovento y punta estrecha a sotavento."""
    center = 0.5 + 0.16 * u
    half = 0.5 - 0.27 * u
    cross = (v - center) / half
    cross_shape = max(0.0, 1.0 - cross * cross) ** 1.25
    return max(0.0, 1.0 - u * u) ** 0.85 * cross_shape


def bank_height(u, v):
    """Banco contra muro: ladera larga por delante, cresta corta junto al muro."""
    crest = 0.82
    if v <= crest:
        cross = (v / crest) ** 1.8
    else:
        cross = max(0.0, 1.0 - (v - crest) / (1.0 - crest)) ** 0.65
    ripple = 1.0 + 0.05 * math.sin(2.0 * math.pi * u * 1.5 + 0.6) \
        + 0.025 * math.sin(2.0 * math.pi * u * 3.1)
    return envelope(u, 0.55) * cross * ripple


def berm_height(u, v):
    """Cordon de borde de pista: cresta sinuosa y extremos de altura constante."""
    center = 0.5 + 0.085 * math.sin(2.0 * math.pi * u * 1.2 + 0.5)
    cross = (v - center) / 0.415
    cross_shape = max(0.0, 1.0 - cross * cross) ** 1.3
    return (0.78 + 0.22 * envelope(u, 0.6)) * cross_shape


def apron_height(u, v):
    return (0.65 + 0.35 * envelope(u, 0.5)) * envelope(v, 0.8)


def deadfall_geometry(sides, snow_samples, snow_stations):
    """Tocon partido: mantillo de nieve (mat 0) sobre tronco (mat 1) y falda al suelo."""
    vertices, faces, face_materials = drift_geometry(6 if sides == 8 else 4,
                                                    3 if sides == 8 else 2,
                                                    4.2, 1.1, 0.10, apron_height)
    radius = 0.23
    center_z = 0.24

    def wood_point(x, k):
        angle = 2.0 * math.pi * (k + 0.5) / sides
        return (x, radius * math.sin(angle), center_z + radius * math.cos(angle))

    start = len(vertices)
    for x in (-2.1, 2.1):
        for k in range(sides):
            px, py, pz = wood_point(x, k)
            # El extremo derecho se astilla para leer como corte partido.
            vertices.append((px + (0.055 * math.sin(3.0 * k) if x > 0 else 0.0), py, pz))
    flat_faces = []
    for k in range(sides):
        k2 = (k + 1) % sides
        faces.extend(((start + k, start + sides + k, start + sides + k2),
                      (start + k, start + sides + k2, start + k2)))
        face_materials.extend((1, 1))
    for base, center_x, reverse in ((start, -2.09, False), (start + sides, 2.05, True)):
        center_index = len(vertices)
        vertices.append((center_x, 0.0, center_z))
        for k in range(1, sides - 1):
            face = (center_index, base + k + 1, base + k) if reverse \
                else (center_index, base + k, base + k + 1)
            flat_faces.append(len(faces))
            faces.append(face)
            face_materials.append(1)

    snow_start = len(vertices)
    angles = [(-1.15 + 2.3 * k / (snow_samples - 1)) for k in range(snow_samples)] \
        if snow_samples > 1 else [0.0]
    xs = [-2.02, -0.7, 0.7, 2.02] if snow_stations == 4 else [-2.02, 2.02]
    for x in xs:
        taper = 1.0 if abs(x) < 1.0 else 0.72
        for angle in angles:
            snow_radius = radius + taper * (0.035 + 0.045 * math.cos(angle))
            vertices.append((x, snow_radius * math.sin(angle),
                             center_z + snow_radius * math.cos(angle)))
    for station in range(len(xs) - 1):
        for k in range(snow_samples - 1):
            a = snow_start + station * snow_samples + k
            b = a + 1
            c = a + snow_samples + 1
            d = a + snow_samples
            faces.extend(((a, d, c), (a, c, b)))
            face_materials.extend((0, 0))
    return vertices, faces, face_materials, flat_faces


def export_pair(name, lod0, lod1, materials):
    assert len(lod0[1]) <= 140, (name, "LOD0", len(lod0[1]))
    assert len(lod1[1]) <= 48, (name, "LOD1", len(lod1[1]))
    objects = []
    for suffix, geometry in (("LOD0", lod0), ("LOD1", lod1)):
        vertices, faces, face_materials = geometry[:3]
        flat = geometry[3] if len(geometry) > 3 else ()
        objects.append(make_object(f"{name}_{suffix}", vertices, faces,
                                   face_materials, materials, flat))
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    target = os.path.join(OUT_DIR, name + ".glb")
    bpy.ops.export_scene.gltf(filepath=target, export_format="GLB", use_selection=True,
                              export_apply=True, export_yup=True, export_normals=True)
    print(f"{name}: LOD0 {len(lod0[1])} tris, LOD1 {len(lod1[1])} tris -> {target}")


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    specs = (
        ("snow_drift_tongue_v1", tongue_height, 4.5, 2.4, 0.65),
        ("snow_drift_bank_v2", bank_height, 6.0, 3.2, 1.15),
        ("snow_berm_road_v3", berm_height, 5.0, 1.6, 0.35),
    )
    for name, height_fn, length, depth, peak in specs:
        clear_scene()
        snow_material = make_material("Mat_Snow_Drift", "#8EA3BE", 0.84)
        lod0 = drift_geometry(8, 6, length, depth, peak, height_fn)
        lod1 = drift_geometry(5, 3, length, depth, peak, height_fn)
        export_pair(name, lod0, lod1, [snow_material])

    clear_scene()
    snow_material = make_material("Mat_Snow_Drift", "#8EA3BE", 0.84)
    wood_material = make_material("Mat_Deadwood", "#382B22", 0.88)
    export_pair("pine_deadfall_snow_v1", deadfall_geometry(8, 5, 4),
                deadfall_geometry(6, 3, 2), [snow_material, wood_material])


if __name__ == "__main__":
    main()

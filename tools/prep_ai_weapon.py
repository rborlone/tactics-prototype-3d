"""Prepara un arma generada con IA (GLB de TRELLIS) para el juego.

Uso:
    blender --background --python tools/prep_ai_weapon.py -- <entrada.glb> <salida.glb> <largo_m> <grip_frac> [<carpeta_preview>]

Entrada: un arma vista de costado con el cañón hacia la DERECHA de la imagen (así se piden las
imágenes de referencia). TRELLIS la entrega con el cañón hacia +X de Blender y la parte superior en +Z.
Salida: cañón hacia +Y (= -Z en Godot, el "frente" del juego), escalada a <largo_m> metros de largo,
con el origen en el punto de agarre (a <grip_frac> del largo contando desde la culata, y a
GRIP_Z_FRAC de la altura) y un Empty "Muzzle" en la boca del cañón (láser, fogonazo y proyectiles).
Avisa si la forma no coincide con la orientación esperada (el extremo del cañón debe ser el más fino).
"""
import math
import sys

import bpy
from mathutils import Matrix, Vector

ARGS = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = ARGS[0], ARGS[1]
LENGTH = float(ARGS[2])
GRIP_FRAC = float(ARGS[3])
PREVIEW_DIR = ARGS[4] if len(ARGS) > 4 else None
GRIP_Z_FRAC = 0.40  # altura del agarre sobre la base del arma (la empuñadura cuelga por debajo)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=SRC)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if not meshes:
        raise RuntimeError("el GLB no contiene mallas")
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.parent = None
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    for e in [o for o in bpy.context.scene.objects if o.type == "EMPTY"]:
        bpy.data.objects.remove(e)
    me = obj.data
    me.transform(obj.matrix_world)
    obj.matrix_world = Matrix.Identity(4)
    me.transform(Matrix.Rotation(math.radians(90), 4, "Z"))  # cañón: +X -> +Y

    ys = [v.co.y for v in me.vertices]
    ymin, ymax = min(ys), max(ys)
    s = LENGTH / (ymax - ymin)
    me.transform(Matrix.Scale(s, 4))
    verts = [v.co.copy() for v in me.vertices]
    ymin, ymax = min(v.y for v in verts), max(v.y for v in verts)
    zmin, zmax = min(v.z for v in verts), max(v.z for v in verts)
    xmin, xmax = min(v.x for v in verts), max(v.x for v in verts)
    length = ymax - ymin

    # Comprobación de orientación: el extremo del cañón debe ser más fino que la culata
    def extent(lo, hi):
        sel = [v for v in verts if lo <= v.y <= hi]
        return (max(v.z for v in sel) - min(v.z for v in sel)) if sel else 0.0
    front, rear = extent(ymax - 0.12 * length, ymax), extent(ymin, ymin + 0.12 * length)
    print("ALTO en el extremo del cañón: %.3f m | en la culata: %.3f m" % (front, rear))
    if front > rear * 1.15:
        print("AVISO: el extremo 'cañón' es más grueso que la culata; la orientación puede estar invertida")

    # Origen en el punto de agarre
    origin = Vector(((xmin + xmax) / 2.0, ymin + GRIP_FRAC * length, zmin + GRIP_Z_FRAC * (zmax - zmin)))
    me.transform(Matrix.Translation(-origin))
    # Boca del cañón: centro de los vértices de la punta
    tip = [v - origin for v in verts if v.y >= ymax - 0.03 * length]
    cz = sorted(v.z for v in tip)[len(tip) // 2]
    cx = sorted(v.x for v in tip)[len(tip) // 2]
    muzzle = bpy.data.objects.new("Muzzle", None)
    muzzle.empty_display_size = 0.04
    muzzle.location = (cx, ymax - origin.y, cz)
    bpy.context.scene.collection.objects.link(muzzle)
    obj.name = "Weapon"
    for p in me.polygons:
        p.use_smooth = True
    print("DIMENSIONES: ancho %.3f  largo %.3f  alto %.3f | boca en %s" % (
        xmax - xmin, length, zmax - zmin, tuple(round(c, 3) for c in muzzle.location)))
    bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True)
    print("OK GLB:", OUT)

    if PREVIEW_DIR:
        import os
        os.makedirs(PREVIEW_DIR, exist_ok=True)
        sc = bpy.context.scene
        sc.render.engine = "BLENDER_WORKBENCH"
        sc.render.resolution_x, sc.render.resolution_y = 800, 400
        sc.display.shading.light = "STUDIO"
        sc.display.shading.color_type = "TEXTURE"
        w = bpy.data.worlds.new("w")
        w.color = (0.6, 0.62, 0.65)
        sc.world = w
        cam_data = bpy.data.cameras.new("c")
        cam = bpy.data.objects.new("c", cam_data)
        sc.collection.objects.link(cam)
        sc.camera = cam
        mid = Vector((0, ymin - origin.y + length / 2, (zmax - zmin) / 2 - GRIP_Z_FRAC * (zmax - zmin)))
        cam.location = mid + Vector((length * 1.7, 0.0, 0.0))     # de costado (mirando hacia -X)
        cam.rotation_euler = (mid - cam.location).to_track_quat("-Z", "Y").to_euler()
        cam_data.lens = 60
        sc.render.filepath = os.path.join(PREVIEW_DIR, os.path.basename(OUT).replace(".glb", ".png"))
        bpy.ops.render.render(write_still=True)


main()

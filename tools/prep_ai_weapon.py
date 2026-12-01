"""Prepara un arma generada con IA (GLB de TRELLIS) para el juego.

Uso:
    blender --background --python tools/prep_ai_weapon.py -- <entrada.glb> <salida.glb> <largo_m> <grip_frac> [<carpeta_preview>]

Entrada: un arma vista de costado con el cañón hacia la DERECHA de la imagen (así se piden las
imágenes de referencia). TRELLIS la entrega con la parte superior en +Z, pero el cañón puede quedar a lo largo
de X o de Y, hacia cualquiera de los dos lados: la orientación se detecta sola (el extremo del cañón es
el más fino) y el arma se gira para dejar el cañón hacia +Y.
Si TRELLIS alucina una segunda copia del arma girada 90° (modelo "en cruz", se nota porque el ancho es casi
igual que el largo), no hay arreglo limpio: hay que regenerar con otra semilla o con otra imagen.
Salida: cañón hacia +Y (= -Z en Godot, el "frente" del juego), escalada a <largo_m> metros de largo,
con el origen en el punto de agarre (a <grip_frac> del largo contando desde la culata, y a
GRIP_Z_FRAC de la altura) y un Empty "Muzzle" en la boca del cañón (láser, fogonazo y proyectiles).
Avisa si la forma no coincide con la orientación esperada (el extremo del cañón debe ser el más fino).
"""
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

ARGS = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = ARGS[0], ARGS[1]
LENGTH = float(ARGS[2])
GRIP_FRAC = float(ARGS[3])
PREVIEW_DIR = ARGS[4] if len(ARGS) > 4 and ARGS[4] != "-" else None
GRIP_Z_FRAC = 0.40  # altura del agarre sobre la base del arma (la empuñadura cuelga por debajo)


MAX_TRIS = int(os.environ.get("ARMA_TRIS", 12000))  # en el juego el arma se ve chica: no se nota
SMOOTH_ANGLE = float(os.environ.get("ARMA_SUAVIZADO", 60))  # grados; 180 = todo suave
MAX_TEXTURE = 1024


def lighten(obj):
    """TRELLIS.2 entrega ~200.000 triángulos y texturas de 2048, horneadas para esa malla. Reducir la malla
    a secas estira la textura (manchas), así que se reduce una copia, se le despliega un UV nuevo y se
    hornea en ella el color de la original (Cycles, "selected to active"). Devuelve el objeto liviano."""
    tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    if tris <= MAX_TRIS:
        return obj
    high = obj
    low = high.copy()
    low.data = high.data.copy()
    bpy.context.scene.collection.objects.link(low)
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = low
    low.select_set(True)
    mod = low.modifiers.new("Reducir", "DECIMATE")
    mod.ratio = MAX_TRIS / tris
    bpy.ops.object.modifier_apply(modifier=mod.name)
    if low.data.has_custom_normals:
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(SMOOTH_ANGLE))
    # UV nuevo para la malla liviana
    while low.data.uv_layers:
        low.data.uv_layers.remove(low.data.uv_layers[0])
    low.data.uv_layers.new(name="UV")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.01)
    bpy.ops.object.mode_set(mode="OBJECT")
    # Material nuevo con la imagen donde se hornea el color
    img = bpy.data.images.new("Horneado", MAX_TEXTURE, MAX_TEXTURE)
    mat = bpy.data.materials.new("ArmaIA")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Metallic"].default_value = 0.35
    bsdf.inputs["Roughness"].default_value = 0.55
    low.data.materials.clear()
    low.data.materials.append(mat)
    nt.nodes.active = tex
    # Horneado del color de la malla original sobre la liviana
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 1
    sc.render.bake.use_selected_to_active = True
    sc.render.bake.use_pass_direct = False
    sc.render.bake.use_pass_indirect = False
    sc.render.bake.use_pass_color = True
    size = max(high.dimensions)
    sc.render.bake.cage_extrusion = size * 0.03
    sc.render.bake.max_ray_distance = 0.0  # sin límite: un rayo que no llega deja negro (manchas)
    sc.render.bake.margin = 4
    bpy.ops.object.select_all(action="DESELECT")
    high.select_set(True)
    low.select_set(True)
    bpy.context.view_layer.objects.active = low
    bpy.ops.object.bake(type="DIFFUSE")
    img.pack()
    bpy.data.objects.remove(high, do_unlink=True)
    for im in [i for i in bpy.data.images if i != img]:
        bpy.data.images.remove(im)
    print("LIGERO: %d -> %d triángulos; color horneado en %dx%d" % (
        tris, sum(len(p.vertices) - 2 for p in low.data.polygons), MAX_TEXTURE, MAX_TEXTURE))
    return low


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
    obj = lighten(obj)
    me = obj.data
    # Orientación automática: el cañón va por el eje horizontal más largo y su extremo es el más fino.
    co = [v.co.copy() for v in me.vertices]
    ext_x = max(c.x for c in co) - min(c.x for c in co)
    ext_y = max(c.y for c in co) - min(c.y for c in co)
    use_x = ext_x > ext_y
    key = (lambda c: c.x) if use_x else (lambda c: c.y)
    lo, hi = min(key(c) for c in co), max(key(c) for c in co)
    span = hi - lo

    def height_at(a, b):
        sel = [c.z for c in co if a <= key(c) <= b]
        return (max(sel) - min(sel)) if sel else 0.0
    h_lo, h_hi = height_at(lo, lo + 0.12 * span), height_at(hi - 0.12 * span, hi)
    front_is_hi = h_hi <= h_lo  # el cañón (más fino) queda en el extremo alto
    if use_x:
        angle = 90 if front_is_hi else -90
    else:
        angle = 0 if front_is_hi else 180
    print("ORIENTACIÓN: eje %s, cañón en el extremo %s (alto %.3f vs %.3f) -> giro %d°" % (
        "X" if use_x else "Y", "alto" if front_is_hi else "bajo", h_hi, h_lo, angle))
    if angle:
        me.transform(Matrix.Rotation(math.radians(angle), 4, "Z"))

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

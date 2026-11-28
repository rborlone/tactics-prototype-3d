"""Genera los assets 3D low-poly del juego con Blender (modo script).

Uso:
    blender --background --python tools/make_assets.py -- <carpeta_salida> [<carpeta_preview>]

Produce en <carpeta_salida>:
    soldier_<clase>.glb   soldado con esqueleto y animaciones idle / run / shoot / die
    cover_full.glb        cobertura alta (muro)
    cover_half.glb        cobertura baja (cajas)
Si se indica <carpeta_preview>, también renderiza imágenes de revisión.

Convenciones: el personaje mira hacia +Y en Blender (= -Z en glTF/Godot, que es el
"frente" que usa el juego). La base del modelo está en z = 0 y centrada en x, y.
"""
import math
import sys

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT_DIR = ARGS[0] if ARGS else "."
PREVIEW_DIR = ARGS[1] if len(ARGS) > 1 else None

# Color de armadura por clase (igual que CLS en main.gd)
CLASS_COLORS = {
    "soldado": (0.25, 0.60, 1.00),
    "francotirador": (0.30, 0.85, 0.45),
    "pesado": (0.95, 0.55, 0.20),
    "explorador": (0.30, 0.90, 0.90),
    "apoyo": (0.85, 0.45, 0.95),
}
FPS = 30
ENEMY_BASE = (0.72, 0.07, 0.07)
ENEMY_VISOR = (1.0, 0.15, 0.10)


def enemy_armor(cls):
    c = CLASS_COLORS[cls]
    return tuple(ENEMY_BASE[i] * 0.92 + c[i] * 0.08 for i in range(3))


# ---------------------------------------------------------------- utilidades

def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = FPS


def make_material(name, color, rough=0.7, metal=0.0, emit=None):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    if emit is not None:
        bsdf.inputs["Emission Color"].default_value = (*emit, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 2.0
    mat.diffuse_color = (*color, 1.0)  # para la vista previa (Workbench)
    return mat


def new_part(name, bm, mat, group=None):
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(mat)
    if group:
        vg = obj.vertex_groups.new(name=group)
        vg.add(list(range(len(mesh.vertices))), 1.0, "REPLACE")
    return obj


def box(name, center, size, mat, group=None, taper=None, bevel=0.0, yaw=0.0):
    """Caja centrada en 'center'. taper = (sx, sy) escala la cara superior; bevel = ancho del
    bisel de las aristas (da aspecto de placa de armadura); yaw = giro en grados sobre Z."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if taper:
        for v in bm.verts:
            if v.co.z > 0:
                v.co.x *= taper[0]
                v.co.y *= taper[1]
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, offset_type="OFFSET",
                        segments=1, profile=0.5, affect="EDGES", clamp_overlap=True)
    if yaw:
        bmesh.ops.rotate(bm, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(yaw), 3, "Z"),
                         verts=bm.verts)
    bmesh.ops.translate(bm, vec=Vector(center), verts=bm.verts)
    return new_part(name, bm, mat, group)


def sphere(name, center, radius, mat, group=None, squash=(1, 1, 1)):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=2, radius=radius)
    bmesh.ops.scale(bm, vec=Vector(squash), verts=bm.verts)
    bmesh.ops.translate(bm, vec=Vector(center), verts=bm.verts)
    return new_part(name, bm, mat, group)


def cylinder_y(name, center, radius, length, mat, group=None, segments=8):
    """Cilindro orientado a lo largo del eje Y."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segments, radius1=radius,
                          radius2=radius, depth=length)
    bmesh.ops.rotate(bm, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(90), 3, "X"),
                     verts=bm.verts)
    bmesh.ops.translate(bm, vec=Vector(center), verts=bm.verts)
    return new_part(name, bm, mat, group)


def cylinder_z(name, center, radius, length, mat, group=None, segments=6):
    """Cilindro vertical (eje Z)."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segments, radius1=radius,
                          radius2=radius, depth=length)
    bmesh.ops.translate(bm, vec=Vector(center), verts=bm.verts)
    return new_part(name, bm, mat, group)


def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    result = bpy.context.view_layer.objects.active
    result.name = name
    return result


# ---------------------------------------------------------------- soldado

BONES = {
    # nombre: (padre, cabeza, cola)
    "root": (None, (0, 0, 0.0), (0, 0, 0.2)),
    "hips": ("root", (0, 0, 0.62), (0, 0, 0.74)),
    "spine": ("hips", (0, 0, 0.74), (0, 0, 1.02)),
    "head": ("spine", (0, 0, 1.10), (0, 0, 1.36)),
    "gun": ("spine", (0, 0.20, 0.90), (0, 0.60, 0.90)),
    "arm_up.L": ("spine", (0.30, 0.0, 1.04), (0.30, 0.04, 0.80)),
    "arm_lo.L": ("arm_up.L", (0.30, 0.04, 0.80), (0.09, 0.30, 0.87)),
    "arm_up.R": ("spine", (-0.30, 0.0, 1.04), (-0.30, 0.04, 0.80)),
    "arm_lo.R": ("arm_up.R", (-0.30, 0.04, 0.80), (-0.09, 0.40, 0.87)),
    "leg_up.L": ("hips", (0.11, 0, 0.62), (0.11, 0, 0.34)),
    "leg_lo.L": ("leg_up.L", (0.11, 0, 0.34), (0.11, 0, 0.07)),
    "leg_up.R": ("hips", (-0.11, 0, 0.62), (-0.11, 0, 0.34)),
    "leg_lo.R": ("leg_up.R", (-0.11, 0, 0.34), (-0.11, 0, 0.07)),
}


def build_armature():
    data = bpy.data.armatures.new("RigData")
    rig = bpy.data.objects.new("Rig", data)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    for name, (parent, head, tail) in BONES.items():
        b = data.edit_bones.new(name)
        b.head = head
        b.tail = tail
        if parent:
            b.parent = data.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig


def build_soldier_mesh(armor_rgb, cls="soldado", enemy=False, visor_rgb=(0.2, 0.9, 1.0)):
    """Marine espacial: volumen y rodilleras (Gears), hombreras con ribete, tabardo y rejilla en la
    boca (Warhammer 40K), visor ancho luminoso, mochila con propulsores y núcleo en el pecho
    (StarCraft). El enemigo es la versión corrompida: negro y rojo, con cuernos y púas."""
    armor = make_material("Armor", armor_rgb, rough=0.5, metal=0.35)
    trim_rgb = (0.10, 0.10, 0.12) if enemy else (0.92, 0.78, 0.30)  # dorado aliado, negro enemigo
    trim = make_material("Trim", trim_rgb, rough=0.35, metal=0.85)
    under = make_material("Under", tuple(c * 0.32 for c in armor_rgb), rough=0.9)
    cloth = make_material("Cloth", tuple(c * 0.55 for c in armor_rgb), rough=0.95)
    dark = make_material("Dark", (0.09, 0.09, 0.11), rough=0.7, metal=0.3)
    glow = make_material("Glow", (0.05, 0.05, 0.08), rough=0.2, emit=visor_rgb)
    white = make_material("White", (0.92, 0.92, 0.95), rough=0.6)
    red = make_material("Red", (0.85, 0.12, 0.12), rough=0.6)
    olive = make_material("Olive", (0.30, 0.38, 0.22), rough=0.85)
    B = 0.012
    parts = []

    def P(*args, **kw):
        parts.append(box(*args, **kw))

    # --- Cadera: pelvis, bragueta, tabardo colgante y bolsas
    P("pelvis", (0, 0, 0.67), (0.38, 0.24, 0.14), dark, "hips", bevel=B)
    P("codpiece", (0, 0.13, 0.62), (0.14, 0.05, 0.13), armor, "hips", bevel=B)
    P("tabard", (0, 0.145, 0.50), (0.20, 0.03, 0.30), cloth, "hips")
    P("tabard_trim", (0, 0.155, 0.355), (0.20, 0.035, 0.03), trim, "hips")
    for x in (0.21, -0.21):
        P("pouch", (x, 0.02, 0.66), (0.08, 0.10, 0.10), under, "hips", bevel=0.008)
    # --- Torso: abdomen segmentado, pecho de barril, placa frontal y núcleo luminoso
    P("abdomen", (0, 0, 0.80), (0.34, 0.22, 0.14), under, "spine")
    P("chest", (0, 0, 0.97), (0.46, 0.28, 0.26), armor, "spine", taper=(1.10, 1.0), bevel=B)
    P("chestplate", (0, 0.155, 0.99), (0.36, 0.06, 0.20), armor, "spine", bevel=B)
    P("sternum", (0, 0.175, 0.90), (0.18, 0.04, 0.06), trim, "spine", bevel=0.006)
    P("core", (0, 0.19, 1.03), (0.07, 0.015, 0.07), glow, "spine")
    P("gorget", (0, 0, 1.12), (0.24, 0.22, 0.07), dark, "spine", bevel=0.01)
    # --- Mochila con propulsores y depósitos
    P("pack", (0, -0.23, 0.95), (0.30, 0.16, 0.34), dark, "spine", bevel=B)
    for x in (0.09, -0.09):
        parts.append(cylinder_z("exhaust", (x, -0.25, 1.17), 0.035, 0.14, dark, "spine", segments=8))
        P("vent", (x, -0.25, 1.245), (0.05, 0.05, 0.02), glow, "spine")
    for x in (0.18, -0.18):
        parts.append(cylinder_z("tank", (x, -0.22, 0.88), 0.045, 0.24, dark, "spine", segments=8))
    # --- Hombreras enormes de dos placas con ribete
    for s in (1, -1):
        x = 0.30 * s
        P("pauld_low", (x, 0, 1.05), (0.20, 0.27, 0.07), armor, "spine", bevel=B)
        P("pauld_up", (x, 0, 1.115), (0.18, 0.23, 0.06), armor, "spine", taper=(0.8, 0.85), bevel=B)
        P("pauld_trim", (x, 0, 1.083), (0.205, 0.275, 0.014), trim, "spine")
        P("badge", (x + 0.105 * s, 0, 1.07), (0.012, 0.12, 0.09), trim, "spine")
    # --- Casco: cúpula, visor ancho, ceja, rejilla en la boca y auriculares
    parts.append(sphere("helmet", (0, 0, 1.26), 0.145, armor, "head", squash=(1.0, 1.05, 0.95)))
    P("visor", (0, 0.125, 1.265), (0.22, 0.07, 0.055), glow, "head", bevel=0.006)
    P("brow", (0, 0.115, 1.315), (0.25, 0.09, 0.035), armor, "head", bevel=0.008)
    P("jaw", (0, 0.105, 1.18), (0.14, 0.10, 0.07), dark, "head", bevel=0.01)
    for x in (-0.03, 0.0, 0.03):
        P("grille", (x, 0.158, 1.18), (0.012, 0.012, 0.05), trim, "head")
    for x in (0.15, -0.15):
        P("ear", (x, 0, 1.24), (0.045, 0.09, 0.11), dark, "head", bevel=0.008)
    # --- Brazos: bíceps, codos, antebrazos inclinados hacia el arma y guantes
    for s, x, tail, yaw, ln in (("L", 0.30, (0.09, 0.30, 0.87), 39.0, 0.34), ("R", -0.30, (-0.09, 0.40, 0.87), -30.0, 0.42)):
        mid = ((x + tail[0]) / 2.0, (0.04 + tail[1]) / 2.0, 0.835)
        P("bicep" + s, (x, 0.02, 0.93), (0.13, 0.13, 0.18), armor, "arm_up." + s, bevel=0.01)
        P("sleeve" + s, (x, 0.03, 0.84), (0.10, 0.10, 0.08), under, "arm_up." + s)
        P("elbow" + s, (x, 0.04, 0.79), (0.11, 0.11, 0.08), trim, "arm_lo." + s, bevel=0.008)
        P("fore" + s, mid, (0.10, ln, 0.10), armor, "arm_lo." + s, bevel=0.008, yaw=yaw)
        P("glove" + s, tail, (0.10, 0.10, 0.10), dark, "arm_lo." + s, bevel=0.01)
    # --- Piernas: muslos, protector frontal, rodilleras grandes (Gears), grebas y botas
    for s, x in (("L", 0.11), ("R", -0.11)):
        P("thigh" + s, (x, 0, 0.48), (0.17, 0.19, 0.28), under, "leg_up." + s, bevel=0.01)
        P("thighguard" + s, (x, 0.04, 0.53), (0.15, 0.10, 0.20), armor, "leg_up." + s, bevel=B)
        P("knee" + s, (x, 0.11, 0.35), (0.15, 0.09, 0.12), armor, "leg_up." + s, bevel=B)
        P("shin" + s, (x, 0.0, 0.20), (0.14, 0.17, 0.26), armor, "leg_lo." + s, taper=(1.1, 1.1), bevel=B)
        P("boot" + s, (x, 0.04, 0.045), (0.17, 0.28, 0.09), dark, "leg_lo." + s, bevel=0.01)
        P("toe" + s, (x, 0.18, 0.045), (0.15, 0.05, 0.075), armor, "leg_lo." + s, bevel=0.008)
    # --- Detalles por clase
    if cls == "soldado":
        P("crest", (0, 0, 1.405), (0.035, 0.21, 0.04), trim, "head")
        for y in (0.07, 0.15):
            parts.append(sphere("grenade", (0.21, y, 0.60), 0.04, olive, "hips"))
    elif cls == "pesado":
        P("heavyplate", (0, 0.18, 0.88), (0.40, 0.05, 0.14), trim, "spine", bevel=0.008)
        for s in (1, -1):
            P("pauld_big", (0.31 * s, 0, 1.165), (0.21, 0.26, 0.05), armor, "spine", bevel=B)
        P("helmplate", (0, 0.06, 1.385), (0.20, 0.18, 0.04), armor, "head", bevel=0.01)
        for s in (1, -1):
            P("kneeguard", (0.11 * s, 0.14, 0.35), (0.16, 0.04, 0.14), trim, "leg_up." + ("L" if s > 0 else "R"), bevel=0.006)
    elif cls == "francotirador":
        parts.append(cylinder_y("scope_eye", (0.085, 0.165, 1.27), 0.028, 0.06, glow, "head"))
        P("hood", (0, -0.09, 1.28), (0.28, 0.14, 0.17), cloth, "head")
        P("cloak", (0, -0.33, 0.80), (0.34, 0.03, 0.42), cloth, "spine")
    elif cls == "explorador":
        parts.append(cylinder_z("antenna", (-0.10, -0.27, 1.32), 0.012, 0.42, dark, "spine"))
        parts.append(sphere("antenna_tip", (-0.10, -0.27, 1.54), 0.03, glow, "spine"))
        P("goggles", (0, 0.135, 1.30), (0.26, 0.05, 0.05), trim, "head")
    elif cls == "apoyo":
        P("cross_bg", (0, -0.312, 0.95), (0.20, 0.012, 0.20), white, "spine")
        P("cross_h", (0, -0.319, 0.95), (0.14, 0.012, 0.045), red, "spine")
        P("cross_v", (0, -0.319, 0.95), (0.045, 0.012, 0.14), red, "spine")
        P("helm_stripe", (0, 0, 1.405), (0.05, 0.22, 0.02), white, "head")
        P("chest_cross_h", (0.16, 0.19, 0.90), (0.08, 0.012, 0.025), red, "spine")
        P("chest_cross_v", (0.16, 0.19, 0.90), (0.025, 0.012, 0.08), red, "spine")
    if enemy:
        for s in (1, -1):
            P("horn", (0.11 * s, 0.02, 1.43), (0.05, 0.05, 0.17), dark, "head", taper=(0.25, 0.25))
            P("spike", (0.34 * s, 0, 1.20), (0.06, 0.06, 0.20), dark, "spine", taper=(0.2, 0.2))
        P("crest", (0, 0, 1.40), (0.04, 0.24, 0.08), dark, "head")
    return join(parts, "Soldier")


def calibrate_forward_sign(rig, bone):
    """+1 si una rotación X positiva mueve la cola del hueso hacia delante (+Y)."""
    pb = rig.pose.bones[bone]
    pb.rotation_mode = "XYZ"
    pb.rotation_euler = (0, 0, 0)
    bpy.context.view_layer.update()
    y0 = (rig.matrix_world @ pb.tail).y
    pb.rotation_euler = (0.3, 0, 0)
    bpy.context.view_layer.update()
    y1 = (rig.matrix_world @ pb.tail).y
    pb.rotation_euler = (0, 0, 0)
    bpy.context.view_layer.update()
    return 1.0 if y1 > y0 else -1.0


def build_animations(rig):
    for pb in rig.pose.bones:
        pb.rotation_mode = "XYZ"
    sign = {name: calibrate_forward_sign(rig, name) for name in BONES}
    rig.animation_data_create()

    def new_action(name):
        for pb in rig.pose.bones:
            pb.rotation_euler = (0, 0, 0)
            pb.location = (0, 0, 0)
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        rig.animation_data.action = act
        return act

    def fwd(bone, frame, deg, twist=0.0, roll=0.0):
        """Gira 'deg' grados hacia delante (negativo = hacia atrás)."""
        pb = rig.pose.bones[bone]
        pb.rotation_euler = Euler((math.radians(deg) * sign[bone], math.radians(twist), math.radians(roll)), "XYZ")
        pb.keyframe_insert("rotation_euler", frame=frame)

    def move(bone, frame, loc):
        pb = rig.pose.bones[bone]
        pb.location = loc
        pb.keyframe_insert("location", frame=frame)

    # --- idle: respiración suave (60 frames, en bucle)
    new_action("idle")
    for f, k in ((1, 0.0), (30, 1.0), (60, 0.0)):
        fwd("spine", f, 1.5 * k)
        fwd("head", f, -1.0 * k)
        fwd("arm_up.L", f, 2.0 * k)
        fwd("arm_up.R", f, 2.0 * k)
        fwd("gun", f, 1.0 * k)
        for b in ("hips", "root", "leg_up.L", "leg_up.R", "leg_lo.L", "leg_lo.R", "arm_lo.L", "arm_lo.R"):
            fwd(b, f, 0)

    # --- run: ciclo de carrera (24 frames, en bucle)
    new_action("run")
    for f, ph in ((1, 0.0), (7, 0.25), (13, 0.5), (19, 0.75), (25, 1.0)):
        a = math.sin(ph * 2 * math.pi)
        c = math.cos(ph * 2 * math.pi)
        fwd("leg_up.L", f, 38 * a)
        fwd("leg_up.R", f, -38 * a)
        fwd("leg_lo.L", f, -10 - 45 * max(0.0, c) if a < 0.1 else -8 * (1 + c))
        fwd("leg_lo.R", f, -10 - 45 * max(0.0, -c) if -a < 0.1 else -8 * (1 - c))
        fwd("spine", f, 10 + 2 * abs(c))
        fwd("hips", f, 0, twist=0, roll=4 * a)
        fwd("head", f, -6)
        fwd("arm_up.L", f, -10 * a + 5)
        fwd("arm_up.R", f, 10 * a + 5)
        fwd("gun", f, 3 * c)
        fwd("arm_lo.L", f, 0)
        fwd("arm_lo.R", f, 0)
        fwd("root", f, 0)
        move("root", f, (0, 0.03 * abs(c), 0))  # el eje local Y del hueso raíz es el vertical

    # --- shoot: retroceso de la escopeta (15 frames)
    new_action("shoot")
    for f, (rec, lean, head) in {1: (0, 0, 0), 3: (-14, -6, 3), 7: (-6, -3, 1), 12: (0, 0, 0), 15: (0, 0, 0)}.items():
        fwd("gun", f, rec)
        fwd("spine", f, lean)
        fwd("head", f, head)
        fwd("arm_up.L", f, rec * 0.6)
        fwd("arm_up.R", f, rec * 0.6)
        for b in ("hips", "root", "leg_up.L", "leg_up.R", "leg_lo.L", "leg_lo.R", "arm_lo.L", "arm_lo.R"):
            fwd(b, f, 0)

    # --- die: cae hacia atrás (30 frames, se queda en el suelo)
    new_action("die")
    for f, (fall, drop, arms, legs, gunv) in {1: (0, 0, 0, 0, 0), 8: (-25, 0.0, -25, 8, 10),
                                              18: (-70, -0.04, -60, 12, 55),
                                              30: (-88, -0.10, -80, 5, 85)}.items():
        fwd("root", f, fall)
        move("root", f, (0, drop, 0))
        fwd("spine", f, fall * 0.1)
        fwd("head", f, fall * 0.1)
        fwd("arm_up.L", f, arms)
        fwd("arm_up.R", f, arms * 0.8)
        fwd("gun", f, gunv)
        fwd("leg_up.L", f, legs)
        fwd("leg_up.R", f, -legs)
        fwd("leg_lo.L", f, 0)
        fwd("leg_lo.R", f, 0)
        fwd("hips", f, 0)
        fwd("arm_lo.L", f, 0)
        fwd("arm_lo.R", f, 0)

    # Reposo para el estado inicial del archivo
    rig.animation_data.action = bpy.data.actions["idle"]


def build_soldier(armor_rgb, with_anims=True, cls="soldado", enemy=False, visor_rgb=(0.2, 0.9, 1.0), weapon=None):
    mesh = build_soldier_mesh(armor_rgb, cls, enemy, visor_rgb)
    rig = build_armature()
    mesh.parent = rig
    mod = mesh.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    # Punto de montaje del arma, hijo del hueso "gun": sigue su retroceso. Su transformación
    # inversa se calcula para que en reposo quede exactamente en MOUNT_POS.
    mount = bpy.data.objects.new("WeaponMount", None)
    mount.empty_display_size = 0.05
    bpy.context.scene.collection.objects.link(mount)
    mount.parent = rig
    mount.parent_type = "BONE"
    mount.parent_bone = "gun"
    mount.matrix_parent_inverse = Matrix.Identity(4)
    bpy.context.view_layer.update()
    mount.matrix_parent_inverse = mount.matrix_world.inverted() @ Matrix.Translation(MOUNT_POS)
    bpy.context.view_layer.update()
    if weapon:  # solo para las vistas previas; el .glb del soldado va sin arma
        wobj, wmuz = build_weapon(weapon, MOUNT_POS)
        for o in (wobj, wmuz):
            o.parent = mount
            o.matrix_parent_inverse = mount.matrix_world.inverted()
    if with_anims:
        bpy.context.view_layer.objects.active = rig
        build_animations(rig)
    return rig


# ---------------------------------------------------------------- armas

MOUNT_POS = (0.0, 0.20, 0.90)  # punto de agarre en la pose de reposo (hueso "gun")
WEAPON_ORDER = ["Lancer", "Escopeta", "Longshot", "Hammerburst", "Pistola"]


def build_weapon(name, origin=(0.0, 0.0, 0.0)):
    """Arma estática con su origen en el punto de agarre; apunta hacia +Y.

    Incluye un Empty "Muzzle" en la boca del cañón (para láser y proyectiles).
    """
    ox, oy, oz = origin

    def wbox(name, pos, size, mat):
        return box(name, pos, (size[0] * 1.35, size[1], size[2] * 1.35), mat, bevel=0.006)

    def wcyl(name, pos, r, length, mat):
        return cylinder_y(name, pos, r * 1.35, length, mat)

    def at(c):
        return (ox + c[0], oy + c[1], oz + c[2])

    metal = make_material("Metal", (0.30, 0.30, 0.34), rough=0.4, metal=0.8)
    dark = make_material("Dark", (0.10, 0.10, 0.12), rough=0.7)
    wood = make_material("Wood", (0.35, 0.22, 0.12), rough=0.9)
    accent = make_material("Accent", (0.85, 0.65, 0.10), rough=0.5, metal=0.4)
    lens = make_material("Lens", (0.05, 0.05, 0.08), rough=0.2, emit=(0.2, 0.9, 1.0))
    if name == "Lancer":  # fusil de asalto con bayoneta
        parts = [
            wbox("stock", at((0, 0.02, -0.01)), (0.06, 0.18, 0.10), dark),
            wbox("body", at((0, 0.20, 0.0)), (0.07, 0.30, 0.11), metal),
            wbox("mag", at((0, 0.17, -0.10)), (0.05, 0.06, 0.12), dark),
            wbox("guard", at((0, 0.42, 0.0)), (0.06, 0.16, 0.08), dark),
            wcyl("barrel", at((0, 0.58, 0.01)), 0.02, 0.22, metal),
            wbox("bayonet", at((0, 0.72, -0.03)), (0.03, 0.14, 0.05), accent),
        ]
        muzzle = (0, 0.69, 0.01)
    elif name == "Escopeta":  # escopeta de dos cañones
        parts = [
            wbox("stock", at((0, 0.02, -0.01)), (0.06, 0.14, 0.10), wood),
            wbox("receiver", at((0, 0.14, 0.0)), (0.08, 0.16, 0.11), metal),
            wcyl("barrel_l", at((0.024, 0.34, 0.015)), 0.024, 0.36, dark),
            wcyl("barrel_r", at((-0.024, 0.34, 0.015)), 0.024, 0.36, dark),
            wbox("pump", at((0, 0.30, -0.035)), (0.09, 0.10, 0.05), wood),
        ]
        muzzle = (0, 0.52, 0.015)
    elif name == "Longshot":  # rifle de francotirador con mira
        parts = [
            wbox("stock", at((0, 0.0, -0.01)), (0.06, 0.24, 0.11), wood),
            wbox("body", at((0, 0.22, 0.0)), (0.06, 0.22, 0.09), metal),
            wcyl("barrel", at((0, 0.68, 0.01)), 0.02, 0.72, metal),
            wbox("scope", at((0, 0.26, 0.085)), (0.05, 0.22, 0.05), dark),
            wbox("lens", at((0, 0.375, 0.085)), (0.052, 0.02, 0.052), lens),
            wbox("bipod", at((0, 0.60, -0.04)), (0.05, 0.03, 0.06), dark),
        ]
        muzzle = (0, 1.04, 0.01)
    elif name == "Hammerburst":  # fusil de precisión con riel y freno
        parts = [
            wbox("stock", at((0, 0.02, -0.01)), (0.06, 0.18, 0.10), dark),
            wbox("body", at((0, 0.21, 0.0)), (0.07, 0.26, 0.10), metal),
            wbox("rail", at((0, 0.22, 0.075)), (0.03, 0.24, 0.04), dark),
            wbox("mag", at((0, 0.24, -0.10)), (0.05, 0.07, 0.13), dark),
            wcyl("barrel", at((0, 0.52, 0.01)), 0.022, 0.36, metal),
            wbox("brake", at((0, 0.73, 0.01)), (0.045, 0.06, 0.045), dark),
        ]
        muzzle = (0, 0.76, 0.01)
    elif name == "Pistola":  # pistola pesada de una mano
        parts = [
            wbox("grip", at((0, -0.02, -0.09)), (0.05, 0.07, 0.17), dark),
            wbox("frame", at((0, 0.08, -0.01)), (0.05, 0.18, 0.05), metal),
            wbox("slide", at((0, 0.12, 0.035)), (0.05, 0.27, 0.06), metal),
            wcyl("barrel", at((0, 0.30, 0.04)), 0.014, 0.10, dark),
            wbox("guard", at((0, 0.07, -0.05)), (0.03, 0.08, 0.02), dark),
        ]
        muzzle = (0, 0.35, 0.04)
    else:
        raise ValueError("arma desconocida: " + name)
    obj = join(parts, "Weapon")
    marker = bpy.data.objects.new("Muzzle", None)
    marker.empty_display_size = 0.04
    marker.location = at(muzzle)
    bpy.context.scene.collection.objects.link(marker)
    return obj, marker


# ---------------------------------------------------------------- coberturas

def build_cover_full(offset=(0, 0, 0)):
    concrete = make_material("Concrete", (0.46, 0.47, 0.52), rough=0.9)
    panel = make_material("Panel", (0.34, 0.35, 0.40), rough=0.8)
    stripe = make_material("Stripe", (0.95, 0.75, 0.10), rough=0.7)
    dark = make_material("DarkMetal", (0.12, 0.12, 0.14), rough=0.6, metal=0.5)
    ox, oy, oz = offset
    parts = [
        box("base", (ox, oy, oz + 0.10), (0.90, 0.90, 0.20), panel),
        box("wall", (ox, oy, oz + 0.95), (0.84, 0.84, 1.50), concrete),
        box("cap", (ox, oy, oz + 1.76), (0.90, 0.90, 0.08), panel),
    ]
    for dz in (0.55, 1.05, 1.45):  # paneles hundidos en los cuatro lados
        parts.append(box("band_x", (ox, oy, oz + dz), (0.88, 0.86, 0.10), panel))
        parts.append(box("band_y", (ox, oy, oz + dz), (0.86, 0.88, 0.10), panel))
    parts.append(box("stripe_a", (ox, oy, oz + 0.25), (0.89, 0.85, 0.06), stripe))
    parts.append(box("stripe_b", (ox, oy, oz + 0.25), (0.85, 0.89, 0.06), stripe))
    return join(parts, "CoverFull")


def build_cover_half(offset=(0, 0, 0)):
    crate = make_material("Crate", (0.55, 0.40, 0.25), rough=0.9)
    band = make_material("CrateBand", (0.20, 0.20, 0.23), rough=0.5, metal=0.6)
    olive = make_material("Olive", (0.30, 0.38, 0.22), rough=0.85)
    ox, oy, oz = offset
    parts = [
        box("crate_a", (ox - 0.14, oy - 0.12, oz + 0.35), (0.56, 0.58, 0.70), crate),
        box("crate_b", (ox + 0.22, oy + 0.20, oz + 0.22), (0.44, 0.44, 0.44), olive),
        box("crate_c", (ox + 0.10, oy - 0.26, oz + 0.14), (0.32, 0.30, 0.28), crate),
        box("band_a1", (ox - 0.14, oy - 0.12, oz + 0.12), (0.58, 0.60, 0.07), band),
        box("band_a2", (ox - 0.14, oy - 0.12, oz + 0.58), (0.58, 0.60, 0.07), band),
        box("band_b", (ox + 0.22, oy + 0.20, oz + 0.30), (0.46, 0.46, 0.06), band),
        box("sandbag", (ox + 0.22, oy + 0.20, oz + 0.50), (0.46, 0.46, 0.10), olive, taper=(0.9, 0.9)),
    ]
    return join(parts, "CoverHalf")


# ---------------------------------------------------------------- exportar / vista previa

def export_glb(path, selected_only=False):
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_animations=True,
                              export_animation_mode="ACTIONS", use_selection=selected_only,
                              export_yup=True)


def setup_preview(width=900, height=700):
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x = width
    scene.render.resolution_y = height
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "MATERIAL"
    scene.display.shading.show_cavity = True
    world = bpy.data.worlds.new("w")
    world.color = (0.13, 0.14, 0.17)
    scene.world = world


def render_to(path, cam_loc, target, lens=60):
    scene = bpy.context.scene
    cam_data = bpy.data.cameras.new("cam")
    cam_data.lens = lens
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam.location = cam_loc
    direction = Vector(target) - Vector(cam_loc)
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam)


def main():
    import os
    os.makedirs(OUT_DIR, exist_ok=True)

    # 1) Un soldado por clase (misma malla, distinto color de armadura)
    for cls, rgb in CLASS_COLORS.items():
        reset_scene()
        build_soldier(rgb, cls=cls)
        export_glb(os.path.join(OUT_DIR, "soldier_%s.glb" % cls))
        print("OK soldier_%s.glb" % cls)
        reset_scene()
        build_soldier(enemy_armor(cls), cls=cls, enemy=True, visor_rgb=ENEMY_VISOR)
        export_glb(os.path.join(OUT_DIR, "enemy_%s.glb" % cls))
        print("OK enemy_%s.glb" % cls)

    # 2) Armas (modelos aparte, se montan en la mano del soldado)
    for w in WEAPON_ORDER:
        reset_scene()
        build_weapon(w)
        export_glb(os.path.join(OUT_DIR, "weapon_%s.glb" % w.lower()))
        print("OK weapon_%s.glb" % w.lower())

    # 3) Coberturas
    reset_scene()
    build_cover_full()
    export_glb(os.path.join(OUT_DIR, "cover_full.glb"))
    reset_scene()
    build_cover_half()
    export_glb(os.path.join(OUT_DIR, "cover_half.glb"))
    print("OK coberturas")

    # 4) Imágenes de revisión
    if PREVIEW_DIR:
        os.makedirs(PREVIEW_DIR, exist_ok=True)
        poses = [("idle", 15), ("run", 4), ("run", 10), ("shoot", 3), ("die", 18), ("die", 30)]
        for action, frame in poses:
            reset_scene()
            rig = build_soldier(CLASS_COLORS["soldado"], weapon="Escopeta")
            rig.animation_data.action = bpy.data.actions[action]
            bpy.context.scene.frame_set(frame)
            setup_preview(500, 600)
            render_to(os.path.join(PREVIEW_DIR, "pose_%s_%02d.png" % (action, frame)),
                      (2.3, 2.0, 1.2), (0, 0.1, 0.65), lens=50)
        reset_scene()
        foes = []
        for i, (cls, rgb) in enumerate(CLASS_COLORS.items()):
            wp = WEAPON_ORDER[i % len(WEAPON_ORDER)]
            ally = build_soldier(rgb, with_anims=False, cls=cls, weapon=wp)
            ally.location = (i * 0.9 - 1.8, 0.0, 0.0)
            foe = build_soldier(enemy_armor(cls), with_anims=False, cls=cls, enemy=True, visor_rgb=ENEMY_VISOR, weapon=wp)
            foe.location = (i * 0.9 - 1.8, 1.6, 0.0)
            foe.rotation_euler = (0, 0, math.pi)
            foes.append(foe)
        setup_preview(1500, 760)
        render_to(os.path.join(PREVIEW_DIR, "clases.png"), (0.0, -6.2, 3.6), (0, 0.8, 0.6), lens=42)
        # Vista frontal de los aliados (cámara delante, mirando hacia -Y)
        for foe in foes:
            foe.hide_render = True
            for child in foe.children:
                child.hide_render = True
        render_to(os.path.join(PREVIEW_DIR, "clases_frente.png"), (0.0, 5.2, 1.8), (0, 0.0, 0.65), lens=40)
        # Las cuatro armas, vistas de costado
        reset_scene()
        for i, w in enumerate(WEAPON_ORDER):
            s = build_soldier(list(CLASS_COLORS.values())[i], with_anims=False, cls=list(CLASS_COLORS)[i], weapon=w)
            s.location = (i * 1.25 - 1.9, 0.0, 0.0)
        setup_preview(1400, 640)
        render_to(os.path.join(PREVIEW_DIR, "armas.png"), (-0.0, 4.6, 1.6), (0, 0.5, 0.9), lens=40)
        # Cada arma de costado (cámara a +X, mirando hacia -X)
        for w in WEAPON_ORDER:
            reset_scene()
            build_soldier(CLASS_COLORS["soldado"], with_anims=False, weapon=w)
            setup_preview(520, 520)
            render_to(os.path.join(PREVIEW_DIR, "arma_%s.png" % w.lower()), (4.2, 0.45, 1.05), (0, 0.45, 0.9), lens=62)
        reset_scene()
        build_soldier(CLASS_COLORS["soldado"], with_anims=False, weapon="Escopeta")
        build_cover_full((-1.4, 0.0, 0.0))
        build_cover_half((1.4, 0.0, 0.0))
        setup_preview(1100, 600)
        render_to(os.path.join(PREVIEW_DIR, "escena.png"), (0.0, -4.4, 2.6), (0, 0.0, 0.7), lens=42)
        print("OK previews")


main()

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
ENEMY_BASE = (0.90, 0.20, 0.20)
ENEMY_VISOR = (1.0, 0.15, 0.10)


def enemy_armor(cls):
    c = CLASS_COLORS[cls]
    return tuple(ENEMY_BASE[i] * 0.82 + c[i] * 0.18 for i in range(3))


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


def box(name, center, size, mat, group=None, taper=None):
    """Caja centrada en 'center'. 'taper' = (sx, sy) escala la cara superior."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if taper:
        for v in bm.verts:
            if v.co.z > 0:
                v.co.x *= taper[0]
                v.co.y *= taper[1]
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
    "arm_up.L": ("spine", (0.19, 0.0, 1.02), (0.19, 0.04, 0.80)),
    "arm_lo.L": ("arm_up.L", (0.19, 0.04, 0.80), (0.12, 0.28, 0.88)),
    "arm_up.R": ("spine", (-0.19, 0.0, 1.02), (-0.19, 0.04, 0.80)),
    "arm_lo.R": ("arm_up.R", (-0.19, 0.04, 0.80), (-0.10, 0.34, 0.88)),
    "leg_up.L": ("hips", (0.09, 0, 0.62), (0.09, 0, 0.34)),
    "leg_lo.L": ("leg_up.L", (0.09, 0, 0.34), (0.09, 0, 0.07)),
    "leg_up.R": ("hips", (-0.09, 0, 0.62), (-0.09, 0, 0.34)),
    "leg_lo.R": ("leg_up.R", (-0.09, 0, 0.34), (-0.09, 0, 0.07)),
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
    armor = make_material("Armor", armor_rgb, rough=0.55, metal=0.2)
    dark = make_material("Dark", (0.10, 0.10, 0.12), rough=0.8)
    cloth = make_material("Cloth", tuple(c * 0.45 for c in armor_rgb), rough=0.9)
    visor = make_material("Visor", (0.05, 0.05, 0.08), rough=0.2, emit=visor_rgb)
    wood = make_material("Wood", (0.35, 0.22, 0.12), rough=0.9)
    metal = make_material("Metal", (0.30, 0.30, 0.34), rough=0.4, metal=0.8)

    parts = []
    # Pelvis y torso
    parts.append(box("pelvis", (0, 0, 0.67), (0.30, 0.19, 0.13), dark, "hips"))
    parts.append(box("torso", (0, 0, 0.88), (0.34, 0.20, 0.30), cloth, "spine", taper=(1.12, 1.0)))
    parts.append(box("chest", (0, 0.03, 0.95), (0.36, 0.20, 0.18), armor, "spine"))
    parts.append(box("belt", (0, 0, 0.74), (0.31, 0.20, 0.05), dark, "spine"))
    parts.append(box("pack", (0, -0.16, 0.93), (0.24, 0.12, 0.26), dark, "spine"))
    for s, x in (("L", 0.22), ("R", -0.22)):
        parts.append(box("pad" + s, (x, 0, 1.03), (0.14, 0.18, 0.08), armor, "spine"))
    # Cabeza (casco + visor)
    parts.append(sphere("helmet", (0, 0, 1.23), 0.125, armor, "head", squash=(1.0, 1.05, 0.95)))
    parts.append(box("visor", (0, 0.095, 1.22), (0.17, 0.06, 0.05), visor, "head"))
    parts.append(box("neck", (0, 0, 1.11), (0.09, 0.09, 0.06), dark, "head"))
    # Brazos
    for s, x, lo in (("L", 0.19, 0.155), ("R", -0.19, 0.17)):
        parts.append(box("arm_up" + s, (x, 0.02, 0.91), (0.09, 0.09, 0.24), armor, "arm_up." + s))
        parts.append(box("arm_lo" + s, (x * 0.7, lo, 0.84), (0.08, 0.20, 0.08), cloth, "arm_lo." + s))
        parts.append(box("glove" + s, (x * 0.55, lo + 0.12, 0.865), (0.075, 0.08, 0.075), dark, "arm_lo." + s))
    # Piernas
    for s, x in (("L", 0.09), ("R", -0.09)):
        parts.append(box("thigh" + s, (x, 0, 0.48), (0.12, 0.14, 0.28), cloth, "leg_up." + s))
        parts.append(box("knee" + s, (x, 0.05, 0.34), (0.11, 0.06, 0.08), armor, "leg_up." + s))
        parts.append(box("shin" + s, (x, 0, 0.20), (0.10, 0.12, 0.26), armor, "leg_lo." + s, taper=(1.15, 1.1)))
        parts.append(box("boot" + s, (x, 0.03, 0.04), (0.12, 0.22, 0.08), dark, "leg_lo." + s))
    # Escopeta (hueso "gun", retrocede al disparar)
    parts.append(box("stock", (0, 0.23, 0.89), (0.06, 0.20, 0.10), wood, "gun"))
    parts.append(box("receiver", (0, 0.38, 0.90), (0.07, 0.16, 0.10), metal, "gun"))
    parts.append(box("pump", (0, 0.52, 0.875), (0.085, 0.12, 0.06), wood, "gun"))
    parts.append(cylinder_y("barrel", (0, 0.66, 0.91), 0.028, 0.34, metal, "gun"))
    parts.append(cylinder_y("muzzle", (0, 0.84, 0.91), 0.034, 0.04, dark, "gun"))
    white = make_material("White", (0.92, 0.92, 0.95), rough=0.6)
    red = make_material("Red", (0.85, 0.12, 0.12), rough=0.6)
    olive = make_material("Olive", (0.30, 0.38, 0.22), rough=0.85)
    if cls == "soldado":
        parts.append(sphere("grenade_a", (0.17, 0.05, 0.71), 0.04, olive, "spine"))
        parts.append(sphere("grenade_b", (0.17, -0.03, 0.71), 0.04, olive, "spine"))
    elif cls == "pesado":
        for s, x in (("L", 0.25), ("R", -0.25)):
            parts.append(box("bigpad" + s, (x, 0, 1.06), (0.20, 0.26, 0.12), armor, "spine"))
        parts.append(box("plate", (0, 0.08, 0.90), (0.42, 0.08, 0.30), armor, "spine"))
        parts.append(box("helmplate", (0, 0.07, 1.32), (0.18, 0.14, 0.05), armor, "head"))
    elif cls == "francotirador":
        parts.append(box("scope", (0, 0.40, 0.985), (0.045, 0.16, 0.045), dark, "gun"))
        parts.append(box("scopelens", (0, 0.485, 0.985), (0.05, 0.02, 0.05), visor, "gun"))
        parts.append(box("hood", (0, -0.07, 1.25), (0.23, 0.12, 0.13), cloth, "head"))
    elif cls == "explorador":
        parts.append(cylinder_z("antenna", (-0.08, -0.20, 1.18), 0.012, 0.42, dark, "spine"))
        parts.append(sphere("antenna_tip", (-0.08, -0.20, 1.40), 0.03, visor, "spine"))
        parts.append(box("goggles", (0, 0.10, 1.24), (0.21, 0.04, 0.07), visor, "head"))
    elif cls == "apoyo":
        parts.append(box("cross_bg", (0, -0.228, 0.93), (0.19, 0.012, 0.19), white, "spine"))
        parts.append(box("cross_h", (0, -0.235, 0.93), (0.13, 0.012, 0.04), red, "spine"))
        parts.append(box("cross_v", (0, -0.235, 0.93), (0.04, 0.012, 0.13), red, "spine"))
    if enemy:
        parts.append(box("crest", (0, 0.0, 1.37), (0.04, 0.22, 0.10), dark, "head"))
        for s, x in (("L", 0.27), ("R", -0.27)):
            parts.append(box("spike" + s, (x, 0, 1.12), (0.04, 0.04, 0.13), dark, "spine", taper=(0.3, 0.3)))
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


def build_soldier(armor_rgb, with_anims=True, cls="soldado", enemy=False, visor_rgb=(0.2, 0.9, 1.0)):
    mesh = build_soldier_mesh(armor_rgb, cls, enemy, visor_rgb)
    rig = build_armature()
    mesh.parent = rig
    mod = mesh.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    # Marcador de la boca del arma, para láser y proyectiles
    muzzle = bpy.data.objects.new("Muzzle", None)
    muzzle.empty_display_size = 0.05
    muzzle.location = (0, 0.88, 0.91)
    bpy.context.scene.collection.objects.link(muzzle)
    muzzle.parent = rig
    if with_anims:
        bpy.context.view_layer.objects.active = rig
        build_animations(rig)
    return rig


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

    # 2) Coberturas
    reset_scene()
    build_cover_full()
    export_glb(os.path.join(OUT_DIR, "cover_full.glb"))
    reset_scene()
    build_cover_half()
    export_glb(os.path.join(OUT_DIR, "cover_half.glb"))
    print("OK coberturas")

    # 3) Imágenes de revisión
    if PREVIEW_DIR:
        os.makedirs(PREVIEW_DIR, exist_ok=True)
        poses = [("idle", 15), ("run", 4), ("run", 10), ("shoot", 3), ("die", 18), ("die", 30)]
        for action, frame in poses:
            reset_scene()
            rig = build_soldier(CLASS_COLORS["soldado"])
            rig.animation_data.action = bpy.data.actions[action]
            bpy.context.scene.frame_set(frame)
            setup_preview(500, 600)
            render_to(os.path.join(PREVIEW_DIR, "pose_%s_%02d.png" % (action, frame)),
                      (2.3, 2.0, 1.2), (0, 0.1, 0.65), lens=50)
        reset_scene()
        foes = []
        for i, (cls, rgb) in enumerate(CLASS_COLORS.items()):
            ally = build_soldier(rgb, with_anims=False, cls=cls)
            ally.location = (i * 0.9 - 1.8, 0.0, 0.0)
            foe = build_soldier(enemy_armor(cls), with_anims=False, cls=cls, enemy=True, visor_rgb=ENEMY_VISOR)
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
        reset_scene()
        build_soldier(CLASS_COLORS["soldado"], with_anims=False)
        build_cover_full((-1.4, 0.0, 0.0))
        build_cover_half((1.4, 0.0, 0.0))
        setup_preview(1100, 600)
        render_to(os.path.join(PREVIEW_DIR, "escena.png"), (0.0, -4.4, 2.6), (0, 0.0, 0.7), lens=42)
        print("OK previews")


main()

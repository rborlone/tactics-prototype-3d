"""Prepara un soldado generado con IA (GLB de TRELLIS) para el juego.

Uso:
    blender --background --python tools/rig_ai_soldier.py -- <entrada.glb> <salida.glb> <carpeta_preview|-> [hue sat val [enemigo]]

Pasos: orienta el modelo (frente hacia +Y en Blender = -Z en Godot), lo escala a 1.4 m con los pies
en el suelo, le ajusta el esqueleto de 13 huesos del juego (mismos nombres que make_assets.py),
calcula los pesos, genera las animaciones idle / run / shoot / die con una pose base que lleva los
brazos hacia delante (el modelo viene con los brazos colgando) y exporta un GLB con un punto de
montaje de arma (WeaponMount) en el hueso "gun".
Variantes: hue (0..1, 0.5 = sin cambio), sat y val (1 = sin cambio) desplazan el color de la textura;
"enemigo" = 1 añade cuernos y púas oscuras al modelo.
"""
import math
import sys

import bpy
from mathutils import Euler, Matrix, Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SRC, OUT_GLB = ARGS[0], ARGS[1]
PREVIEW_DIR = ARGS[2] if len(ARGS) > 2 and ARGS[2] != "-" else None
COLOR = tuple(float(v) for v in ARGS[3:6]) if len(ARGS) >= 6 else None  # (hue, sat, val)
ENEMY = len(ARGS) > 6 and ARGS[6] == "1"

H = 1.4  # altura final del soldado (m)
FPS = 30


def J(x, y, z):
    """Punto en fracciones de la altura (x lateral, y hacia delante, z hacia arriba)."""
    return (x * H, y * H, z * H)


# Proporciones medidas sobre el modelo de TRELLIS (pose A, brazos colgando a los lados)
BONES = {
    "root": (None, J(0, 0, 0.0), J(0, 0, 0.14)),
    "hips": ("root", J(0, 0, 0.46), J(0, 0, 0.53)),
    "spine": ("hips", J(0, 0, 0.53), J(0, 0, 0.74)),
    "head": ("spine", J(0, 0, 0.84), J(0, 0, 0.99)),
    "gun": ("spine", J(0, 0.16, 0.64), J(0, 0.45, 0.64)),
    "arm_up.L": ("spine", J(0.200, 0, 0.79), J(0.215, 0, 0.59)),
    "arm_lo.L": ("arm_up.L", J(0.215, 0, 0.59), J(0.215, 0, 0.44)),
    "arm_up.R": ("spine", J(-0.200, 0, 0.79), J(-0.215, 0, 0.59)),
    "arm_lo.R": ("arm_up.R", J(-0.215, 0, 0.59), J(-0.215, 0, 0.44)),
    "leg_up.L": ("hips", J(0.095, 0, 0.46), J(0.095, 0, 0.29)),
    "leg_lo.L": ("leg_up.L", J(0.095, 0, 0.29), J(0.10, 0, 0.055)),
    "leg_up.R": ("hips", J(-0.095, 0, 0.46), J(-0.095, 0, 0.29)),
    "leg_lo.R": ("leg_up.R", J(-0.095, 0, 0.29), J(-0.10, 0, 0.055)),
}
MOUNT_POS = J(0, 0.16, 0.64)  # punto de agarre del arma (igual que los modelos de armas)

# Pose base de los brazos (grados): llevan el arma delante del pecho. fwd = hacia delante,
# add = hacia el centro del cuerpo. Se suma a todas las animaciones.
BASE_FWD = {"arm_up.L": 52, "arm_up.R": 58, "arm_lo.L": 62, "arm_lo.R": 70}
BASE_ADD = {"arm_up.L": 30, "arm_up.R": 30, "arm_lo.L": 22, "arm_lo.R": 18}


# ---------------------------------------------------------------- malla

def import_and_normalize():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = FPS
    bpy.ops.import_scene.gltf(filepath=SRC)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if not meshes:
        raise RuntimeError("el GLB no contiene mallas")
    obj = meshes[0]
    mw = obj.matrix_world.copy()
    obj.parent = None
    for o in [o for o in bpy.context.scene.objects if o.type == "EMPTY"]:
        bpy.data.objects.remove(o)
    me = obj.data
    me.transform(mw)                              # hornea el transform actual en la malla
    obj.matrix_world = Matrix.Identity(4)
    me.transform(Matrix.Rotation(math.pi, 4, "Z"))  # el modelo mira hacia -Y: se gira hacia +Y
    zs = [v.co.z for v in me.vertices]
    s = H / (max(zs) - min(zs))
    me.transform(Matrix.Scale(s, 4))
    xs = [v.co.x for v in me.vertices]
    ys = [v.co.y for v in me.vertices]
    zs = [v.co.z for v in me.vertices]
    me.transform(Matrix.Translation((-(max(xs) + min(xs)) / 2, -(max(ys) + min(ys)) / 2, -min(zs))))
    obj.name = "Soldier"
    for p in me.polygons:
        p.use_smooth = True
    return obj


def _rgb_to_hsv(rgb):
    import numpy as np
    r, g, b = rgb[:, 0], rgb[:, 1], rgb[:, 2]
    mx = rgb.max(axis=1)
    mn = rgb.min(axis=1)
    d = mx - mn
    dd = np.maximum(d, 1e-8)
    h = np.zeros_like(mx)
    h = np.where(mx == r, ((g - b) / dd) % 6.0, h)
    h = np.where(mx == g, (b - r) / dd + 2.0, h)
    h = np.where(mx == b, (r - g) / dd + 4.0, h)
    h = np.where(d < 1e-8, 0.0, h / 6.0)
    s = np.where(mx > 1e-8, d / np.maximum(mx, 1e-8), 0.0)
    return np.stack([h, s, mx], axis=1)


def _hsv_to_rgb(hsv):
    import numpy as np
    h, s, v = hsv[:, 0] % 1.0, np.clip(hsv[:, 1], 0, 1), np.clip(hsv[:, 2], 0, 1)
    i = np.floor(h * 6.0).astype(int) % 6
    f = h * 6.0 - np.floor(h * 6.0)
    p_, q, t_ = v * (1 - s), v * (1 - f * s), v * (1 - (1 - f) * s)
    r = np.choose(i, [v, q, p_, p_, t_, v])
    g = np.choose(i, [t_, v, v, q, p_, p_])
    b = np.choose(i, [p_, p_, t_, v, v, q])
    return np.stack([r, g, b], axis=1)


def shift_colors(obj, hue, sat, val):
    """Cambia el tono, la saturación y el brillo de la textura (variantes de clase y de bando).

    Se hornea en los píxeles: el exportador glTF ignora los nodos de color del material.
    hue 0.5 = sin cambio; el valor suma (hue - 0.5) al tono.
    """
    import numpy as np
    done = set()
    for slot in obj.material_slots:
        m = slot.material
        if not m or not m.use_nodes:
            continue
        for node in m.node_tree.nodes:
            if node.type != "TEX_IMAGE" or node.image is None or node.image.name in done:
                continue
            img = node.image
            w, h = img.size
            px = np.empty(w * h * 4, dtype=np.float32)
            img.pixels.foreach_get(px)
            px = px.reshape(-1, 4)
            hsv = _rgb_to_hsv(px[:, :3])
            hsv[:, 0] = (hsv[:, 0] + (hue - 0.5)) % 1.0
            hsv[:, 1] = hsv[:, 1] * sat
            hsv[:, 2] = hsv[:, 2] * val
            px[:, :3] = _hsv_to_rgb(hsv)
            new = bpy.data.images.new(img.name + "_var", w, h, alpha=False)
            new.colorspace_settings.name = img.colorspace_settings.name
            new.pixels.foreach_set(px.ravel())
            new.pack()
            node.image = new
            done.add(img.name)


def add_enemy_parts(obj):
    """Cuernos en el casco y púas en los hombros, rígidos a los huesos head y spine."""
    import bmesh
    mat = bpy.data.materials.new("EnemyDark")
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.04, 0.03, 0.03, 1)
    mat.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.5
    parts = []

    def cone(center, tilt_x, tilt_y, radius, depth, group):
        bm = bmesh.new()
        bmesh.ops.create_cone(bm, cap_ends=True, segments=6, radius1=radius, radius2=0.0, depth=depth)
        bmesh.ops.rotate(bm, cent=(0, 0, 0), matrix=Euler((math.radians(tilt_x), math.radians(tilt_y), 0)).to_matrix(),
                         verts=bm.verts)
        bmesh.ops.translate(bm, vec=Vector(center), verts=bm.verts)
        me = bpy.data.meshes.new("part")
        bm.to_mesh(me)
        bm.free()
        o = bpy.data.objects.new("part", me)
        bpy.context.scene.collection.objects.link(o)
        o.data.materials.append(mat)
        o.vertex_groups.new(name=group).add(list(range(len(me.vertices))), 1.0, "REPLACE")
        parts.append(o)

    for s in (1, -1):
        cone((0.085 * s, 0.0, 1.43), 0, 22 * s, 0.028, 0.16, "head")        # cuernos
        cone((0.335 * s, 0.0, 1.20), 0, 18 * s, 0.032, 0.20, "spine")       # púas de los hombros
    bpy.ops.object.select_all(action="DESELECT")
    for o in parts + [obj]:
        o.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.join()


# ---------------------------------------------------------------- esqueleto y pesos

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
    for nm in ("root", "gun"):          # sin influencia sobre la malla
        data.bones[nm].use_deform = False
    return rig


def sstep(a, b, x):
    """Suavizado entre a y b (si a > b, la transición es decreciente)."""
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


def zone_weights(p):
    """Pesos por zonas del cuerpo. p = posición en metros; las zonas están medidas sobre el modelo."""
    x, y, z = p.x / H, p.y / H, p.z / H
    ax = abs(x)
    left = sstep(-0.03, 0.03, x)  # 0 = lado derecho (-x), 1 = lado izquierdo (+x)
    rem = 1.0
    w = {}

    def give(bone, amount):
        if amount > 1e-4:
            w[bone] = w.get(bone, 0.0) + amount

    # Tabardo delantero: cuelga de la cadera y no debe partirse con las piernas
    if ax < 0.06 and y > 0.02 and 0.28 < z < 0.50:
        return {"hips": 1.0}
    # Cabeza (no cuenta el borde exterior de las hombreras)
    head = sstep(0.84, 0.89, z) * (1.0 - sstep(0.13, 0.17, ax))
    give("head", head)
    rem -= head
    # Brazos: franja lateral bajo el hombro (las hombreras siguen al torso)
    arm = sstep(0.145, 0.175, ax) * (1.0 - sstep(0.77, 0.80, z)) * sstep(0.36, 0.40, z) * rem
    low = sstep(0.62, 0.56, z)  # 1 en el antebrazo y la mano, 0 en el brazo
    for side, k in (("L", left), ("R", 1.0 - left)):
        give("arm_up." + side, arm * k * (1.0 - low))
        give("arm_lo." + side, arm * k * low)
    rem -= arm
    # Piernas
    leg = (1.0 - sstep(0.46, 0.52, z)) * rem
    low = sstep(0.32, 0.26, z)  # 1 en la pantorrilla y el pie
    for side, k in (("L", left), ("R", 1.0 - left)):
        give("leg_up." + side, leg * k * (1.0 - low))
        give("leg_lo." + side, leg * k * low)
    rem -= leg
    # Cadera y torso
    hips = rem * sstep(0.60, 0.50, z)
    give("hips", hips)
    give("spine", rem - hips)
    return w


def skin(obj, rig):
    """Pesos rígidos por zonas (más robustos que los automáticos con mallas de IA)."""
    obj.parent = rig
    mod = obj.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    groups = {}
    for b in rig.data.bones:
        if b.use_deform:
            groups[b.name] = obj.vertex_groups.new(name=b.name)
    for v in obj.data.vertices:
        w = zone_weights(v.co)
        tot = sum(w.values())
        for bone, val in w.items():
            groups[bone].add([v.index], val / tot, "REPLACE")
    print("PESOS por zonas asignados a", len(obj.data.vertices), "vértices")


# Punto de agarre del arma y destino de cada muñeca (m). +X es el lado derecho del soldado, que
# mira hacia +Y: la mano de ese lado (hueso .L) sujeta atrás, junto al gatillo; la otra, adelante.
GRIP = (0.0, 0.34, 1.00)
WRIST_TARGET = {"L": (0.06, GRIP[1] - 0.04, GRIP[2] - 0.02), "R": (-0.07, GRIP[1] + 0.12, GRIP[2])}


def solve_arm(rig, side, sg):
    """Busca los ángulos de brazo y codo que llevan la muñeca hasta su destino (descenso por coordenadas)."""
    up, lo = "arm_up." + side, "arm_lo." + side
    target = Vector(WRIST_TARGET[side])
    params = [BASE_FWD[up], BASE_ADD[up], BASE_FWD[lo], BASE_ADD[lo]]
    limits = [(0, 110), (0, 85), (0, 130), (0, 60)]

    def evaluate(q):
        rig.pose.bones[up].rotation_euler = (math.radians(q[0]) * sg[up][0], 0, math.radians(q[1]) * sg[up][1])
        rig.pose.bones[lo].rotation_euler = (math.radians(q[2]) * sg[lo][0], 0, math.radians(q[3]) * sg[lo][1])
        bpy.context.view_layer.update()
        return ((rig.matrix_world @ rig.pose.bones[lo].tail) - target).length

    best = evaluate(params)
    for step in (16, 8, 4, 2, 1):
        improved = True
        while improved:
            improved = False
            for i in range(4):
                for d in (-step, step):
                    q = list(params)
                    q[i] += d
                    if not (limits[i][0] <= q[i] <= limits[i][1]):
                        continue
                    e = evaluate(q)
                    if e < best - 1e-5:
                        best, params, improved = e, q, True
    evaluate(params)
    BASE_FWD[up], BASE_ADD[up], BASE_FWD[lo], BASE_ADD[lo] = params
    print("BRAZO %s: ángulos %s, error de la muñeca %.3f m" % (side, params, best))
    return best


def fit_gun_bone(rig):
    """Calcula la pose base de los brazos para sostener el arma y coloca el hueso del arma entre las manos."""
    arms = ("arm_up.L", "arm_lo.L", "arm_up.R", "arm_lo.R")
    for pb in rig.pose.bones:
        pb.rotation_mode = "XYZ"
    sg = {n: calibrate(rig, n) for n in arms}
    for side in ("L", "R"):
        solve_arm(rig, side, sg)
    for n in arms:
        rig.pose.bones[n].rotation_euler = (0, 0, 0)
    bpy.context.view_layer.update()
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    gb = rig.data.edit_bones["gun"]
    gb.head = GRIP
    gb.tail = (0.0, GRIP[1] + 0.30, GRIP[2])
    bpy.ops.object.mode_set(mode="OBJECT")
    return GRIP


# ---------------------------------------------------------------- animaciones

def calibrate(rig, bone):
    """Signos para que +fwd mueva la cola del hueso hacia delante (+Y) y +add hacia el centro."""
    pb = rig.pose.bones[bone]
    pb.rotation_mode = "XYZ"

    def tail():
        bpy.context.view_layer.update()
        return rig.matrix_world @ pb.tail

    pb.rotation_euler = (0, 0, 0)
    t0 = tail()
    pb.rotation_euler = (0.3, 0, 0)
    t1 = tail()
    fwd = 1.0 if t1.y > t0.y else -1.0
    pb.rotation_euler = (0, 0, 0.3)
    t2 = tail()
    add = 1.0 if abs(t2.x) < abs(t0.x) - 1e-6 else -1.0
    pb.rotation_euler = (0, 0, 0)
    bpy.context.view_layer.update()
    return fwd, add


def build_animations(rig):
    for pb in rig.pose.bones:
        pb.rotation_mode = "XYZ"
    sg = {name: calibrate(rig, name) for name in BONES}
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
        deg += BASE_FWD.get(bone, 0)
        add = BASE_ADD.get(bone, 0)
        pb = rig.pose.bones[bone]
        pb.rotation_euler = Euler((math.radians(deg) * sg[bone][0], math.radians(twist),
                                   math.radians(roll) + math.radians(add) * sg[bone][1]), "XYZ")
        pb.keyframe_insert("rotation_euler", frame=frame)

    def move(bone, frame, loc):
        pb = rig.pose.bones[bone]
        pb.location = loc
        pb.keyframe_insert("location", frame=frame)

    still = ("hips", "root", "leg_up.L", "leg_up.R", "leg_lo.L", "leg_lo.R", "arm_lo.L", "arm_lo.R")

    new_action("idle")
    for f, k in ((1, 0.0), (30, 1.0), (60, 0.0)):
        fwd("spine", f, 1.5 * k)
        fwd("head", f, -1.0 * k)
        fwd("arm_up.L", f, 2.0 * k)
        fwd("arm_up.R", f, 2.0 * k)
        fwd("gun", f, 1.0 * k)
        for b in still:
            fwd(b, f, 0)

    new_action("run")
    for f, ph in ((1, 0.0), (7, 0.25), (13, 0.5), (19, 0.75), (25, 1.0)):
        a = math.sin(ph * 2 * math.pi)
        c = math.cos(ph * 2 * math.pi)
        fwd("leg_up.L", f, 38 * a)
        fwd("leg_up.R", f, -38 * a)
        fwd("leg_lo.L", f, -10 - 45 * max(0.0, c) if a < 0.1 else -8 * (1 + c))
        fwd("leg_lo.R", f, -10 - 45 * max(0.0, -c) if -a < 0.1 else -8 * (1 - c))
        fwd("spine", f, 10 + 2 * abs(c))
        fwd("hips", f, 0, roll=4 * a)
        fwd("head", f, -6)
        fwd("arm_up.L", f, -6 * a)
        fwd("arm_up.R", f, 6 * a)
        fwd("gun", f, 3 * c)
        fwd("arm_lo.L", f, 0)
        fwd("arm_lo.R", f, 0)
        fwd("root", f, 0)
        move("root", f, (0, 0.03 * abs(c), 0))

    new_action("shoot")
    for f, (rec, lean, head) in {1: (0, 0, 0), 3: (-14, -6, 3), 7: (-6, -3, 1), 12: (0, 0, 0), 15: (0, 0, 0)}.items():
        fwd("gun", f, rec)
        fwd("spine", f, lean)
        fwd("head", f, head)
        fwd("arm_up.L", f, rec * 0.6)
        fwd("arm_up.R", f, rec * 0.6)
        for b in still:
            fwd(b, f, 0)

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

    rig.animation_data.action = bpy.data.actions["idle"]


def add_mount(rig, pos):
    """Punto de montaje del arma, hijo del hueso "gun"; en reposo queda exactamente en MOUNT_POS."""
    mount = bpy.data.objects.new("WeaponMount", None)
    mount.empty_display_size = 0.05
    bpy.context.scene.collection.objects.link(mount)
    mount.parent = rig
    mount.parent_type = "BONE"
    mount.parent_bone = "gun"
    mount.matrix_parent_inverse = Matrix.Identity(4)
    bpy.context.view_layer.update()
    mount.matrix_parent_inverse = mount.matrix_world.inverted() @ Matrix.Translation(pos)
    bpy.context.view_layer.update()
    return mount


# ---------------------------------------------------------------- exportar / vista previa

def export_glb(path):
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_animations=True,
                              export_animation_mode="ACTIONS", export_yup=True)


def render_previews(rig, mount):
    import os
    os.makedirs(PREVIEW_DIR, exist_ok=True)
    # Arma de referencia (solo para la vista previa): caja larga en el punto de montaje
    bpy.ops.mesh.primitive_cube_add(size=1.0)
    gun = bpy.context.active_object
    gun.scale = (0.07, 0.62, 0.10)
    gun.location = (0, 0.31, 0)
    gun.parent = mount
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.render.resolution_x, sc.render.resolution_y = 520, 640
    sc.display.shading.light = "STUDIO"
    sc.display.shading.color_type = "TEXTURE"
    w = bpy.data.worlds.new("w")
    w.color = (0.55, 0.57, 0.6)
    sc.world = w
    cam_data = bpy.data.cameras.new("c")
    cam_data.lens = 50
    cam = bpy.data.objects.new("c", cam_data)
    sc.collection.objects.link(cam)
    sc.camera = cam
    for action, frame, azim in (("idle", 15, 35), ("idle", 15, 90), ("run", 4, 50), ("run", 10, 50),
                                ("shoot", 3, 50), ("die", 18, 50), ("die", 30, 50)):
        rig.animation_data.action = bpy.data.actions[action]
        sc.frame_set(frame)
        a = math.radians(azim)
        tgt = Vector((0, 0.1, 0.65))
        cam.location = tgt + Vector((math.sin(a) * 3.2, math.cos(a) * 3.2, 0.5))
        cam.rotation_euler = (tgt - cam.location).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(PREVIEW_DIR, "rig_%s_%02d_%d.png" % (action, frame, azim))
        bpy.ops.render.render(write_still=True)


def main():
    obj = import_and_normalize()
    if COLOR:
        shift_colors(obj, *COLOR)
    rig = build_armature()
    mount_pos = fit_gun_bone(rig)
    skin(obj, rig)
    if ENEMY:
        add_enemy_parts(obj)
    mount = add_mount(rig, mount_pos)
    build_animations(rig)
    export_glb(OUT_GLB)
    print("OK GLB:", OUT_GLB)
    if PREVIEW_DIR:
        render_previews(rig, mount)
        print("OK previews")


main()

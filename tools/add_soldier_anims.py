"""Añade animaciones extra a un soldado ya rigeado con rig_ai_soldier.py (GLB del juego).

Uso:
    blender --background --python tools/add_soldier_anims.py -- <entrada.glb> <salida.glb> [carpeta_preview]

Reimporta el GLB (malla, esqueleto de 13 huesos, WeaponMount y las animaciones idle/run/shoot/die
que ya trae), le suma las animaciones nuevas y lo vuelve a exportar. Es idempotente: si el GLB ya
tiene alguna de las nuevas, se reemplaza.

Animaciones nuevas (30 fps):
    idle         postura de combate de pie (reemplaza la del rig)
    run          carrera con fase de vuelo, ciclo de 16 fotogramas (reemplaza la del rig)
    shoot        disparo desde la postura de combate (reemplaza la del rig)
    slide        barrida hacia la cobertura; termina agachado
    hit          sacudida al recibir un disparo (de pie)
    crouch_hit   igual, pero agachado en cobertura
    crouch       agachado tras la cobertura (bucle)
    cover_shoot  se asoma desde la cobertura, dispara y vuelve a agacharse
    throw        lanzamiento de granada
    watch        postura de Vigilancia: arma lista y cabeza barriendo el frente (bucle)
    idle_hurt    herido: encorvado y con la respiración agitada (bucle)
    die_fwd      cae hacia delante (de rodillas y de bruces): para disparos por la espalda
    die_side     cae de costado
    (die ya existía: cae hacia atrás)
"""
import math
import os
import sys

import bpy
from mathutils import Euler, Matrix, Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SRC, OUT_GLB = ARGS[0], ARGS[1]
PREVIEW_DIR = ARGS[2] if len(ARGS) > 2 else None

# Pose base de los brazos (llevan el arma delante del pecho). rig_ai_soldier.py la resuelve por
# soldado para que las manos lleguen al arma, así que se lee del GLB (fotograma 1 de "idle") en vez
# de usar valores fijos: {hueso: (x, z) en radianes, Euler XYZ local}.
ARM_BONES = ("arm_up.L", "arm_lo.L", "arm_up.R", "arm_lo.R")
BASE_EULER = {}
BONES = ["root", "hips", "spine", "head", "gun", "arm_up.L", "arm_lo.L", "arm_up.R", "arm_lo.R",
         "leg_up.L", "leg_lo.L", "leg_up.R", "leg_lo.R"]
NEW_ACTIONS = ["idle", "run", "shoot", "slide", "hit", "crouch_hit", "crouch", "cover_shoot", "throw", "watch",
               "idle_hurt", "die_fwd", "die_side"]


def load():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 30  # igual que rig_ai_soldier.py: así idle/run/... conservan su duración
    bpy.ops.import_scene.gltf(filepath=SRC)
    for o in list(bpy.data.objects):
        if o.type == "MESH" and o.name.startswith("Icosphere"):  # forma auxiliar del importador
            bpy.data.objects.remove(o, do_unlink=True)
    rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    for a in bpy.data.actions:
        a.use_fake_user = True
    read_base_pose(rig)
    for name in NEW_ACTIONS:  # idempotente
        if name in bpy.data.actions:
            bpy.data.actions.remove(bpy.data.actions[name])
    return rig


def read_base_pose(rig):
    """Lee la pose base de los brazos del fotograma 1 de "idle" (sin respiración, k = 0)."""
    if rig.animation_data is None or "idle" not in bpy.data.actions:
        raise SystemExit("el GLB no trae la animación idle de rig_ai_soldier.py")
    rig.animation_data.action = bpy.data.actions["idle"]
    bpy.context.scene.frame_set(1)
    for name in ARM_BONES:
        pb = rig.pose.bones[name]
        q = pb.rotation_quaternion if pb.rotation_mode == "QUATERNION" else pb.rotation_euler.to_quaternion()
        e = q.to_euler("XYZ")
        BASE_EULER[name] = (e.x, e.z)
    print("pose base de brazos (grados):",
          {n: tuple(round(math.degrees(v), 1) for v in xz) for n, xz in BASE_EULER.items()})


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


def build(rig):
    for pb in rig.pose.bones:
        pb.rotation_mode = "XYZ"
    sg = {name: calibrate(rig, name) for name in BONES}
    for pb in rig.pose.bones:  # igual que las animaciones importadas: cuaterniones
        pb.rotation_mode = "QUATERNION"
    if rig.animation_data is None:
        rig.animation_data_create()

    def new_action(name):
        for pb in rig.pose.bones:
            pb.rotation_quaternion = (1, 0, 0, 0)
            pb.location = (0, 0, 0)
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        rig.animation_data.action = act
        return act

    def rot(bone, frame, deg, twist=0.0, roll=0.0):
        """deg = adelante (+) / atrás (-) respecto de la pose base (brazos sosteniendo el arma)."""
        bx, bz = BASE_EULER.get(bone, (0.0, 0.0))
        pb = rig.pose.bones[bone]
        e = Euler((bx + math.radians(deg) * sg[bone][0], math.radians(twist), bz + math.radians(roll)), "XYZ")
        pb.rotation_quaternion = e.to_quaternion()
        pb.keyframe_insert("rotation_quaternion", frame=frame)

    def loc(bone, frame, v):
        pb = rig.pose.bones[bone]
        pb.location = v
        pb.keyframe_insert("location", frame=frame)

    def key(frame, r=None, drop=0.0, back=0.0, side=0.0, root_drop=0.0, root_back=0.0):
        """Fija una pose completa. r = {hueso: grados | (grados, giro, ladeo)}; los huesos que no se
        nombran quedan en reposo. drop baja la cadera, back la echa atrás (en m)."""
        r = r or {}
        for b in BONES:
            v = r.get(b, 0.0)
            if isinstance(v, (int, float)):
                v = (v, 0.0, 0.0)
            rot(b, frame, v[0], v[1] if len(v) > 1 else 0.0, v[2] if len(v) > 2 else 0.0)
        loc("hips", frame, (side, -drop, back))   # y local = arriba, z local = atrás
        loc("root", frame, (0.0, -root_drop, root_back))

    # Agachado: muslos adelante y pantorrillas atrás (los pies quedan bajo el cuerpo).
    def crouch_pose(k=0.0, lean=22.0):
        return {"leg_up.L": 78, "leg_up.R": 84, "leg_lo.L": -135, "leg_lo.R": -142,
                "spine": lean + 1.5 * k, "head": -(lean - 2) - 1.0 * k,
                "arm_up.L": 2 * k, "arm_up.R": 2 * k, "gun": 1.0 * k}

    CROUCH_DROP = 0.30
    # Medio incorporado (para asomarse a disparar).
    PEEK = {"leg_up.L": 44, "leg_up.R": 48, "leg_lo.L": -78, "leg_lo.R": -84, "spine": 9, "head": -9}
    PEEK_DROP = 0.12

    # ---- idle: postura de combate (bucle) ----
    # Pie izquierdo adelantado y rodillas flexionadas; los ángulos de las piernas están calculados
    # para que ambos pies sigan en el suelo con la cadera STANCE_DROP más abajo. El torso se inclina
    # hacia delante y el arma (que cuelga de la columna) queda baja, en "listo para disparar".
    STANCE_DROP = 0.045
    # Tirador diestro: el torso gira para adelantar el hombro izquierdo (la mano de apoyo llega al
    # guardamanos) y el arma se gira al revés para seguir apuntando al frente.
    TWIST = float(os.environ.get("TORSO_GIRO", 16))
    GUN_YAW = -TWIST  # medido: con el giro opuesto el cañón queda derecho al frente
    LEG_SPREAD = 7.0  # grados de apertura lateral de cada pierna

    def stance(k=0.0, lean=12.0):
        return {"leg_up.L": (32, 0, -LEG_SPREAD), "leg_lo.L": -45, "leg_up.R": (-8, 0, LEG_SPREAD),
                "leg_lo.R": -22, "spine": (lean + 1.5 * k, TWIST, 0), "head": (-(lean - 2) - 1.0 * k, -TWIST * 0.6, 0),
                "gun": (0, 0, GUN_YAW), "arm_up.L": 1.5 * k, "arm_up.R": 1.5 * k}

    new_action("idle")
    for f, k in ((1, 0.0), (30, 1.0), (60, 0.0)):
        key(f, stance(k), drop=STANCE_DROP + 0.004 * k)

    # ---- run: carrera (bucle de 16 fotogramas = 0,53 s, dos zancadas) ----
    # Con el juego a 0,2 s por casilla (1 m), cada zancada cubre ~1,3 m: los pies acompañan al suelo.
    # th = fase de la pierna izquierda; la derecha va media vuelta detrás.
    def leg(th):
        thigh = 6 + 42 * math.sin(th)
        # La rodilla se dobla mucho mientras la pierna pasa hacia delante (balanceo) y poco al apoyar.
        swing = max(0.0, math.cos(th))
        knee = -18 - 95 * swing ** 1.4
        return thigh, knee

    new_action("run")
    for j in range(9):
        th = 2 * math.pi * j / 8
        tl, kl = leg(th)
        tr, kr = leg(th + math.pi)
        bounce = math.cos(2 * th - math.pi)  # 1 = apoyo (más bajo), -1 = vuelo (más alto)
        key(1 + 2 * j, {"leg_up.L": tl, "leg_lo.L": kl, "leg_up.R": tr, "leg_lo.R": kr,
                        "hips": (0, -7 * math.sin(th), 0),
                        "spine": (17 + 2 * bounce, TWIST * 0.6 + 9 * math.sin(th), 0),
                        "gun": (0, 0, GUN_YAW * 0.6 - 9 * math.sin(th)),
                        "head": (-13 - 2 * bounce, -2 * math.sin(th), 0),
                        "arm_up.L": 2.5 * bounce, "arm_up.R": 2.5 * bounce},
            drop=0.055 + 0.03 * bounce)

    # ---- shoot: desde la postura de combate, alza el arma, retrocede y vuelve ----
    # Mismos fotogramas que el original (el fogonazo sale a los 0,08 s).
    new_action("shoot")
    aim = stance(lean=4.0)
    key(1, stance(), drop=STANCE_DROP)
    key(3, dict(aim, gun=(-14, 0, GUN_YAW), spine=(-2, TWIST, 0), head=(5, -TWIST * 0.6, 0),
                **{"arm_up.L": -8, "arm_up.R": -8}),
        drop=STANCE_DROP, back=0.02)
    key(7, dict(aim, gun=(-6, 0, GUN_YAW), spine=(1, TWIST, 0), **{"arm_up.L": -4, "arm_up.R": -4}),
        drop=STANCE_DROP)
    key(12, aim, drop=STANCE_DROP)
    key(15, stance(), drop=STANCE_DROP)

    # ---- hit: sacudida de pie ----
    new_action("hit")
    key(1)
    key(3, {"spine": -17, "head": -24, "arm_up.L": -14, "arm_up.R": -10, "gun": 6, "leg_up.L": 9,
            "leg_up.R": -5, "leg_lo.L": -6}, drop=0.02, back=0.05)
    key(7, {"spine": -8, "head": -10, "arm_up.L": -5, "arm_up.R": -4, "leg_up.L": 5, "leg_lo.L": -4},
        drop=0.015, back=0.025)
    key(13, {"spine": 2, "head": 1})
    key(16)

    # ---- crouch_hit: sacudida agachado ----
    new_action("crouch_hit")
    c0 = crouch_pose()
    key(1, c0, drop=CROUCH_DROP)
    c1 = dict(c0, spine=2, head=-26, **{"arm_up.L": -12, "arm_up.R": -8})
    key(3, c1, drop=CROUCH_DROP - 0.02, back=0.06)
    c2 = dict(c0, spine=10, head=-12)
    key(8, c2, drop=CROUCH_DROP - 0.01, back=0.02)
    key(14, c0, drop=CROUCH_DROP)

    # ---- crouch: bucle ----
    new_action("crouch")
    for f, k in ((1, 0.0), (30, 1.0), (60, 0.0)):
        key(f, crouch_pose(k), drop=CROUCH_DROP)

    # ---- slide: barrida hacia la cobertura (termina en la pose de crouch) ----
    # Pierna izquierda estirada adelante y la derecha doblada bajo el cuerpo con la rodilla casi en
    # el suelo; torso echado atrás y la cabeza mirando al frente. Dura 16 fotogramas (0,53 s).
    SLIDE = {"leg_up.L": 72, "leg_lo.L": -12, "leg_up.R": 12, "leg_lo.R": -118, "spine": -8, "head": 10,
             "arm_up.L": 4, "arm_up.R": 4}
    new_action("slide")
    key(1, {"spine": 14, "head": -8, "leg_up.L": 28, "leg_lo.L": -24, "leg_up.R": -22, "leg_lo.R": -40},
        drop=0.03)
    key(4, SLIDE, drop=0.30)
    key(11, dict(SLIDE, spine=-4, head=6), drop=0.32)
    key(16, crouch_pose(), drop=CROUCH_DROP)

    # ---- cover_shoot: se asoma, dispara y se agacha ----
    new_action("cover_shoot")
    key(1, crouch_pose(), drop=CROUCH_DROP)
    key(6, PEEK, drop=PEEK_DROP)
    kick = dict(PEEK, gun=-14, spine=3, head=-4, **{"arm_up.L": -8, "arm_up.R": -8})
    key(9, kick, drop=PEEK_DROP, back=0.02)
    key(13, dict(PEEK, gun=-4, spine=6), drop=PEEK_DROP)
    key(20, PEEK, drop=PEEK_DROP)
    key(28, crouch_pose(), drop=CROUCH_DROP)

    # ---- throw: lanzamiento de granada con el brazo derecho ----
    new_action("throw")
    key(1)
    key(7, {"spine": -14, "head": 4, "arm_up.R": (-150, 0, 0), "arm_lo.R": -42, "arm_up.L": 22,
            "arm_lo.L": -8, "leg_up.L": 14, "leg_up.R": -10, "leg_lo.L": -8}, drop=0.02)
    key(11, {"spine": 17, "head": -10, "arm_up.R": (46, 0, 0), "arm_lo.R": -30, "arm_up.L": 6,
             "leg_up.L": 22, "leg_up.R": -12, "leg_lo.L": -14}, drop=0.04)
    key(16, {"spine": 12, "head": -6, "arm_up.R": 22, "arm_lo.R": -12, "leg_up.L": 12, "leg_lo.L": -8},
        drop=0.025)
    key(24)

    # ---- watch: vigilancia (bucle de 90 fotogramas, cabeza barriendo el frente) ----
    new_action("watch")
    watch_base = {"leg_up.L": 20, "leg_up.R": -10, "leg_lo.L": -26, "leg_lo.R": -14, "spine": 7,
                  "head": -6, "gun": 4, "arm_up.L": 5, "arm_up.R": 5}
    for f, yaw in ((1, 0.0), (23, -26.0), (45, 0.0), (68, 26.0), (90, 0.0)):
        r = dict(watch_base)
        r["head"] = (-6, yaw, 0)
        r["spine"] = (7, yaw * 0.3, 0)
        key(f, r, drop=0.05)

    # ---- idle_hurt: herido (bucle) ----
    new_action("idle_hurt")
    for f, k in ((1, 0.0), (18, 1.0), (36, 0.0)):
        key(f, {"spine": 15 + 2.5 * k, "head": -9 - 1.5 * k, "leg_up.L": 12, "leg_up.R": 7,
                "leg_lo.L": -16, "leg_lo.R": -10, "arm_up.L": -4 + 3 * k, "arm_up.R": -2 + 3 * k,
                "gun": -2 * k}, drop=0.05 + 0.006 * k)

    # ---- die_fwd: tambalea, cae de rodillas y de bruces ----
    new_action("die_fwd")
    key(1)
    key(8, {"spine": 12, "head": -8, "arm_up.L": -22, "arm_up.R": -22, "leg_up.L": 38, "leg_up.R": 30,
            "leg_lo.L": -76, "leg_lo.R": -64, "gun": 6}, drop=0.14)
    key(16, {"spine": 22, "head": -10, "arm_up.L": -40, "arm_up.R": -34, "leg_up.L": 6, "leg_up.R": 4,
             "leg_lo.L": -96, "leg_lo.R": -92, "gun": 20}, drop=0.31)
    key(26, {"root": 62, "spine": 12, "head": -8, "arm_up.L": 40, "arm_up.R": 30, "leg_up.L": 4,
             "leg_up.R": 4, "leg_lo.L": -96, "leg_lo.R": -92, "gun": 45}, drop=0.20, root_drop=0.03)
    key(36, {"root": 88, "spine": 4, "head": -4, "arm_up.L": 70, "arm_up.R": 60, "leg_up.L": 4,
             "leg_up.R": 4, "leg_lo.L": -20, "leg_lo.R": -14, "gun": 80}, drop=0.0, root_drop=0.10)

    # ---- die_side: gira y cae de costado ----
    new_action("die_side")
    key(1)
    key(6, {"spine": (-10, 0, 8), "head": -14, "arm_up.L": -30, "arm_up.R": 18, "leg_up.L": 12,
            "leg_up.R": -8, "gun": 14}, drop=0.04)
    key(14, {"root": (0, 0, 40), "spine": (-6, 0, 6), "head": -10, "arm_up.L": -50, "arm_up.R": 40,
             "leg_up.L": 30, "leg_up.R": 4, "leg_lo.L": -50, "gun": 40}, drop=0.12)
    key(24, {"root": (-8, 0, 86), "spine": (4, 0, 0), "head": -6, "arm_up.L": -70, "arm_up.R": 60,
             "leg_up.L": 42, "leg_up.R": 14, "leg_lo.L": -70, "leg_lo.R": -22, "gun": 70},
        drop=0.02, root_drop=0.10)
    key(30, {"root": (-8, 0, 88), "spine": (4, 0, 0), "arm_up.L": -74, "arm_up.R": 62, "leg_up.L": 44,
             "leg_up.R": 12, "leg_lo.L": -72, "leg_lo.R": -22, "gun": 74}, drop=0.02, root_drop=0.10)

    for pb in rig.pose.bones:
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.location = (0, 0, 0)
    rig.animation_data.action = bpy.data.actions["idle"]


def render_previews(rig):
    import mathutils
    os.makedirs(PREVIEW_DIR, exist_ok=True)
    mount = bpy.data.objects.get("WeaponMount")
    bpy.ops.mesh.primitive_cube_add(size=1.0)
    gun = bpy.context.active_object
    gun.scale = (0.07, 0.62, 0.10)
    gun.location = (0, 0.31, 0)
    gun.parent = mount
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.render.resolution_x, sc.render.resolution_y = 360, 440
    sc.display.shading.light = "STUDIO"
    sc.display.shading.color_type = "TEXTURE"
    w = bpy.data.worlds.new("w")
    w.color = (0.55, 0.57, 0.6)
    sc.world = w
    cam_data = bpy.data.cameras.new("c")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 3.0
    cam = bpy.data.objects.new("c", cam_data)
    bpy.ops.mesh.primitive_plane_add(size=6.0, location=(0, 0, 0))  # suelo de referencia
    sc.collection.objects.link(cam)
    sc.camera = cam
    shots = [("idle", 1), ("run", 1), ("run", 5), ("shoot", 3), ("slide", 4), ("slide", 11), ("crouch", 15), ("cover_shoot", 9), ("hit", 3), ("crouch_hit", 3), ("throw", 7), ("throw", 11),
             ("watch", 23), ("idle_hurt", 18), ("die_fwd", 8), ("die_fwd", 16), ("die_fwd", 26), ("die_fwd", 36),
             ("die_side", 14), ("die_side", 30)]
    for action, frame in shots:
        rig.animation_data.action = bpy.data.actions[action]
        sc.frame_set(frame)
        a = math.radians(90)  # de costado
        tgt = Vector((0, 0.1, 0.7))
        cam.location = tgt + Vector((math.sin(a) * 5, math.cos(a) * 5, 0.0))
        cam.rotation_euler = (tgt - cam.location).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(PREVIEW_DIR, "anim_%s_%02d.png" % (action, frame))
        bpy.ops.render.render(write_still=True)
    gun.parent = None
    bpy.data.objects.remove(gun, do_unlink=True)
    rig.animation_data.action = bpy.data.actions["idle"]


def main():
    rig = load()
    build(rig)
    if PREVIEW_DIR:
        render_previews(rig)
    bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", export_animations=True,
                              export_animation_mode="ACTIONS", export_yup=True)
    print("OK GLB:", OUT_GLB, sorted(a.name for a in bpy.data.actions))


main()

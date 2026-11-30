"""Añade animaciones extra a un soldado ya rigeado con rig_ai_soldier.py (GLB del juego).

Uso:
    blender --background --python tools/add_soldier_anims.py -- <entrada.glb> <salida.glb> [carpeta_preview]

Reimporta el GLB (malla, esqueleto de 13 huesos, WeaponMount y las animaciones idle/run/shoot/die
que ya trae), le suma las animaciones nuevas y lo vuelve a exportar. Es idempotente: si el GLB ya
tiene alguna de las nuevas, se reemplaza.

Animaciones nuevas (30 fps):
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

# Pose base de los brazos (igual que rig_ai_soldier.py): llevan el arma delante del pecho.
BASE_FWD = {"arm_up.L": 52, "arm_up.R": 58, "arm_lo.L": 62, "arm_lo.R": 70}
BASE_ADD = {"arm_up.L": 30, "arm_up.R": 30, "arm_lo.L": 22, "arm_lo.R": 18}
BONES = ["root", "hips", "spine", "head", "gun", "arm_up.L", "arm_lo.L", "arm_up.R", "arm_lo.R",
         "leg_up.L", "leg_lo.L", "leg_up.R", "leg_lo.R"]
NEW_ACTIONS = ["hit", "crouch_hit", "crouch", "cover_shoot", "throw", "watch", "idle_hurt",
               "die_fwd", "die_side"]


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
    for name in NEW_ACTIONS:  # idempotente
        if name in bpy.data.actions:
            bpy.data.actions.remove(bpy.data.actions[name])
    return rig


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

    def rot(bone, frame, deg, twist=0.0, roll=0.0, absolute=False):
        """deg = adelante (+) / atrás (-) respecto del reposo; absolute=True ignora la pose base."""
        base = 0.0 if absolute else BASE_FWD.get(bone, 0)
        add = BASE_ADD.get(bone, 0)
        pb = rig.pose.bones[bone]
        e = Euler(((math.radians(deg + base)) * sg[bone][0], math.radians(twist),
                   math.radians(roll) + math.radians(add) * sg[bone][1]), "XYZ")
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
    shots = [("crouch", 15), ("cover_shoot", 9), ("hit", 3), ("crouch_hit", 3), ("throw", 7), ("throw", 11),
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

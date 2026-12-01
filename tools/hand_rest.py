"""Mide dónde está el centro de cada mano de la malla de un soldado rigeado (para HAND_REST en main.gd).

Uso:
    blender --background --python tools/hand_rest.py -- assets/models/ai_soldier_soldado.glb

El esqueleto se ajustó al modelo de IA a ojo y la mano de la malla no queda sobre la línea del antebrazo.
El IK de brazos (arm_ik.gd) necesita el centro real de la mano: aquí se toma como el centroide del 15 % de
vértices del antebrazo (peso > 0,6) más alejados del codo, y se imprime en el espacio del esqueleto de Godot.
"""
import sys

import bpy
from mathutils import Vector

SRC = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
mesh = next(o for o in bpy.data.objects if o.type == "MESH" and any(m.type == "ARMATURE" for m in o.modifiers))
for side in ("R", "L"):
    b = rig.data.bones["arm_lo." + side]
    head = rig.matrix_world @ b.head_local
    axis = ((rig.matrix_world @ b.tail_local) - head).normalized()
    gi = mesh.vertex_groups["arm_lo." + side].index
    pts = [mesh.matrix_world @ v.co for v in mesh.data.vertices
           if next((g.weight for g in v.groups if g.group == gi), 0.0) > 0.6]
    pts.sort(key=lambda p: (p - head).dot(axis))
    far = pts[int(len(pts) * 0.85):]
    c = sum(far, Vector()) / len(far)
    # Blender (Z arriba, +Y frente) -> Godot (Y arriba, -Z frente)
    print('"%s": Vector3(%.4f, %.4f, %.4f)' % (side, c.x, c.z, -c.y))

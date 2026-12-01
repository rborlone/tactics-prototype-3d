extends SkeletonModifier3D
## Cinemática inversa de dos huesos (brazo y antebrazo) que lleva el CENTRO REAL DE LA MANO a un punto
## del arma, no el extremo del hueso.
##
## Por qué no TwoBoneIK3D: el esqueleto se le ajustó a un modelo generado con IA y la mano de la malla
## no queda sobre la línea del antebrazo (está ~15 cm al costado). TwoBoneIK3D lleva a la meta un punto
## sobre el hueso, así que el arma se veía flotando al lado de la mano. Aquí el efector es la mano
## misma, expresada en el espacio del antebrazo.
##
## Se aplica después de la animación en cada cuadro; `influence` (de SkeletonModifier3D) lo mezcla con
## la animación para soltar el arma con suavidad.

class Arm:
	var up: int
	var lo: int
	var hand: Vector3  # centro de la mano en el espacio local del antebrazo
	var target: Node3D
	var pole: Node3D

var arms: Array[Arm] = []


## `hand_rest` es el centro de la mano en el espacio del esqueleto, con el modelo en reposo.
func add_arm(sk: Skeleton3D, up_name: String, lo_name: String, hand_rest: Vector3, target: Node3D,
		pole: Node3D) -> void:
	var a := Arm.new()
	a.up = sk.find_bone(up_name)
	a.lo = sk.find_bone(lo_name)
	a.hand = sk.get_bone_global_rest(a.lo).affine_inverse() * hand_rest
	a.target = target
	a.pole = pole
	arms.append(a)


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	var to_skel := sk.global_transform.affine_inverse()
	for a in arms:
		if not is_instance_valid(a.target):
			continue
		var up_g := sk.get_bone_global_pose(a.up)
		var lo_g := sk.get_bone_global_pose(a.lo)
		var s := up_g.origin            # hombro
		var e := lo_g.origin            # codo
		var h := lo_g * a.hand          # mano
		var t := to_skel * a.target.global_position
		var la := s.distance_to(e)
		var lb := e.distance_to(h)
		var to_t := t - s
		if to_t.length() < 0.001 or la < 0.001 or lb < 0.001:
			continue
		var d := clampf(to_t.length(), absf(la - lb) + 0.002, la + lb - 0.002)
		var dir := to_t.normalized()
		# Plano del codo: hacia el polo (abajo y afuera); si no hay polo, el codo actual.
		var ref := (to_skel * a.pole.global_position) if is_instance_valid(a.pole) else e
		var perp := (ref - s) - dir * (ref - s).dot(dir)
		if perp.length() < 0.0001:
			perp = (e - s) - dir * (e - s).dot(dir)
		perp = perp.normalized()
		var cos_a := clampf((la * la + d * d - lb * lb) / (2.0 * la * d), -1.0, 1.0)
		var e2 := s + dir * (la * cos_a) + perp * (la * sqrt(1.0 - cos_a * cos_a))
		# Brazo: gira sobre el hombro para llevar el codo a e2.
		var r1 := _arc((e - s).normalized(), (e2 - s).normalized())
		sk.set_bone_global_pose(a.up, Transform3D(r1 * up_g.basis, s))
		# Antebrazo: tras el giro del brazo, gira sobre el codo para llevar la mano a la meta.
		var lo_b := r1 * lo_g.basis
		var h2 := e2 + lo_b * a.hand
		var goal := s + dir * d
		var r2 := _arc((h2 - e2).normalized(), (goal - e2).normalized())
		sk.set_bone_global_pose(a.lo, Transform3D(r2 * lo_b, e2))


## Giro mínimo que lleva el vector unitario `from` a `to`.
func _arc(from: Vector3, to: Vector3) -> Basis:
	var c := from.dot(to)
	if c > 0.99999:
		return Basis.IDENTITY
	if c < -0.99999:  # opuestos: cualquier eje perpendicular sirve
		var axis := from.cross(Vector3.UP)
		if axis.length() < 0.001:
			axis = from.cross(Vector3.RIGHT)
		return Basis(axis.normalized(), PI)
	return Basis(from.cross(to).normalized(), acos(c))

extends Node3D
## Endpoints are real bodies on every peer, but only the host creates constraints.
var a: RigidBody3D
var b: RigidBody3D
var kind: String
var length_limit: float
var segments: Array[MeshInstance3D] = []

func configure(first: RigidBody3D, second: RigidBody3D, tool: String, length: float, simulate: bool):
	a = first
	b = second
	kind = tool
	length_limit = length
	set_physics_process(simulate and kind == "rope")
	set_process(kind == "rope")
	if kind == "weld":
		if simulate:
			var joint := Generic6DOFJoint3D.new()
			joint.position = to_local(a.global_position.lerp(b.global_position, 0.5))
			add_child(joint)
			joint.node_a = joint.get_path_to(a)
			joint.node_b = joint.get_path_to(b)
		return
	var strand := CylinderMesh.new()
	strand.top_radius = 0.027
	strand.bottom_radius = 0.027
	strand.height = 1
	strand.radial_segments = 6
	strand.rings = 0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("f4bf64")
	strand.material = mat
	for i in 8:
		var part := MeshInstance3D.new()
		part.mesh = strand
		add_child(part)
		segments.append(part)

func _physics_process(delta: float):
	var offset := b.global_position - a.global_position
	var n := offset.normalized()
	var separation_speed := (b.linear_velocity - a.linear_velocity).dot(n)
	# No compression force. Predict one tick ahead and remove only excess
	# radial speed; contact and tangential movement remain with the solver.
	var excess := separation_speed + (offset.length() - length_limit) / delta
	if excess <= 0: return
	var impulse := n * excess / (1.0/a.mass + 1.0/b.mass)
	a.apply_central_impulse(impulse)
	b.apply_central_impulse(-impulse)

func _process(_delta):
	var start := a.global_position
	var end := b.global_position
	var sag := minf(0.32, sqrt(maxf(0, length_limit**2 - start.distance_squared_to(end))) * 0.5)
	var prev := start
	for i in segments.size():
		var t := float(i+1)/segments.size()
		var next := start.lerp(end,t) + Vector3.DOWN * (4*t*(1-t)*sag)
		var axis := next-prev
		if axis.length_squared() > 0.000001:
			segments[i].global_transform = Transform3D(Basis(Quaternion(Vector3.UP, axis.normalized())) * Basis.from_scale(Vector3(1,axis.length(),1)), prev.lerp(next,0.5))
		prev = next

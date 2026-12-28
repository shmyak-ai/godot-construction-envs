extends RefCounted
## Creates the physics bodies that the games build with.

## A box of `size` meters that is seen and collides, centered on its position.
static func make(size: Vector3, color: Color) -> RigidBody3D:
	var body := RigidBody3D.new()

	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	body.add_child(mi)

	var shape := BoxShape3D.new()
	shape.size = size
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	return body

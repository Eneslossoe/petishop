@tool
class_name InstancedMesh
extends MultiMeshInstance3D
## A MultiMesh whose instance transforms are kept in the scene as plain data and
## uploaded when the node enters the tree. (A MultiMesh filled by a headless build
## script keeps no transforms: they live in the rendering server, which is a dummy
## without a GPU, so tools/godot/build_city.gd stores them here instead.)

@export var mesh: Mesh
## 12 floats per instance, MultiMesh buffer layout: the 3x4 matrix row by row
## (basis.x.x, basis.y.x, basis.z.x, origin.x, basis.x.y, ...).
@export var rows := PackedFloat32Array()


func _ready() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = rows.size() / 12
	if mm.instance_count > 0:
		mm.buffer = rows
	multimesh = mm


static func pack(xfs: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(xfs.size() * 12)
	var i := 0
	for x: Transform3D in xfs:
		var b := x.basis
		var o := x.origin
		for v in [b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z]:
			out[i] = v
			i += 1
	return out

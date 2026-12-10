@tool
extends EditorScenePostImportPlugin
## Blender exports material slots named "M_<name>". Every such slot is replaced
## by the shared library material res://assets/materials/<name>.tres so that
## textures are stored once and look development happens in one place.

const LIBRARY := "res://assets/materials/%s.tres"


func _post_process(scene: Node) -> void:
	_remap(scene)


func _remap(node: Node) -> void:
	if node is ImporterMeshInstance3D:
		var mesh: ImporterMesh = node.mesh
		if mesh:
			for i in mesh.get_surface_count():
				var mat := mesh.get_surface_material(i)
				var lib := _library_for(mat)
				if lib:
					mesh.set_surface_material(i, lib)
	for child in node.get_children():
		_remap(child)


func _library_for(mat: Material) -> Material:
	if mat == null:
		return null
	var n := mat.resource_name
	if not n.begins_with("M_"):
		return null
	var path := LIBRARY % n.substr(2).to_lower()
	if ResourceLoader.exists(path):
		return load(path)
	push_warning("Material library entry missing: %s" % path)
	return null

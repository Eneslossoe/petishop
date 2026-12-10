@tool
extends EditorScenePostImport
## Per-file import script (set in each generated .glb's .import params by
## tools/gen_model_imports.py). Replaces Blender material slots "M_<name>" with
## the shared library material res://assets/materials/<name>.tres.

const LIBRARY := "res://assets/materials/%s.tres"


func _post_import(scene: Node) -> Object:
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mi.mesh
		if mesh == null:
			continue
		for i in mesh.get_surface_count():
			var mat := mesh.surface_get_material(i)
			if mat == null or not mat.resource_name.begins_with("M_"):
				continue
			var path := LIBRARY % mat.resource_name.substr(2).to_lower()
			if ResourceLoader.exists(path):
				mesh.surface_set_material(i, load(path))
			else:
				push_warning("Material library entry missing: " + path)
	return scene

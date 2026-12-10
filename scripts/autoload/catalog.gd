extends Node
## Product catalogue: data/products.json + packaging meshes + per-SKU materials.
## Meshes come from assets/models/products/<mesh>.glb (Blender, tools/blender/build_products.py),
## label atlases from assets/products/labels/<id>.png (tools/products/gen_labels.py).

const DATA := "res://data/products.json"
const MESH_DIR := "res://assets/models/products/%s.glb"
const LABEL := "res://assets/products/labels/%s.png"
const ORM := "res://assets/products/orm/%s.png"
const MESH_LAYOUT := {
	"bag_large": "bag", "bag_medium": "bag", "bag_litter": "bag", "pouch_standup": "bag",
	"can": "can", "can_small": "can", "box_carton": "box", "box_cage": "box", "canister": "canister", "bottle": "bottle",
	"ball": "ball", "rope_toy": "rope", "card_leash": "card", "card_collar": "card", "bowl": "bowl",
}
## How many layers may be stacked on a shelf (0 = cannot stack).
const STACK := {"can": 3, "can_small": 4, "box_carton": 2, "box_cage": 2, "canister": 2, "bowl": 6}
## Bags can lie flat on deep, low shelves / pallets.
const CAN_LIE := ["bag_large", "bag_medium", "bag_litter"]
## Delivery box (outer carton) per packaging type: size in metres.
const BOX_SIZE := {
	"bag_large": Vector3(0.62, 0.42, 0.40), "bag_medium": Vector3(0.56, 0.34, 0.44), "bag_litter": Vector3(0.64, 0.34, 0.44),
	"pouch_standup": Vector3(0.36, 0.27, 0.32), "can": Vector3(0.40, 0.25, 0.28), "can_small": Vector3(0.36, 0.14, 0.32),
	"box_carton": Vector3(0.45, 0.30, 0.34), "canister": Vector3(0.36, 0.25, 0.32), "bottle": Vector3(0.30, 0.24, 0.24),
	"ball": Vector3(0.36, 0.22, 0.30), "rope_toy": Vector3(0.42, 0.22, 0.30), "card_leash": Vector3(0.40, 0.33, 0.20),
	"card_collar": Vector3(0.40, 0.27, 0.20), "bowl": Vector3(0.28, 0.30, 0.28),
}

const FURNITURE_DATA := "res://data/furniture.json"
const ANIMAL_DATA := "res://data/animals.json"
## Live animals are sold as products "an_<species>" (scanned at the till in a carrier).
const ANIMAL_PREFIX := "an_"

var categories: Dictionary = {}
var products: Dictionary = {}      # id -> Dictionary
var furniture: Dictionary = {}     # id -> Dictionary (data/furniture.json)
var furniture_order: Array[String] = []
var furniture_categories: Array = []
var order: Array[String] = []      # catalogue order (supplier products; animals excluded)
var animals: Dictionary = {}       # species id -> Dictionary (data/animals.json)
var animal_order: Array[String] = []
var animal_groups: Dictionary = {}
var _meshes: Dictionary = {}       # mesh type -> Mesh
var _materials: Dictionary = {}    # sku -> Material
var _plastic_normal: Texture2D


func _ready() -> void:
	var f := FileAccess.open(DATA, FileAccess.READ)
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	categories = data.get("categories", {})
	for p: Dictionary in data.get("products", []):
		products[p.id] = p
		order.append(p.id)
	var ff := FileAccess.open(FURNITURE_DATA, FileAccess.READ)
	if ff:
		var fd: Dictionary = JSON.parse_string(ff.get_as_text())
		furniture_categories = fd.get("categories", [])
		for it: Dictionary in fd.get("items", []):
			furniture[it.id] = it
			furniture_order.append(it.id)
	_load_animals()
	if ResourceLoader.exists("res://assets/textures/generated/label_plastic/label_plastic_nor_gl.png"):
		_plastic_normal = load("res://assets/textures/generated/label_plastic/label_plastic_nor_gl.png")


func _load_animals() -> void:
	var fa := FileAccess.open(ANIMAL_DATA, FileAccess.READ)
	if fa == null:
		return
	var ad: Dictionary = JSON.parse_string(fa.get_as_text())
	animal_groups = ad.get("groups", {})
	for sp: Dictionary in ad.get("species", []):
		var model_id: String = sp.get("model", sp.id)
		if not ResourceLoader.exists("res://assets/characters/animals/%s.glb" % model_id):
			continue
		animals[sp.id] = sp
		animal_order.append(sp.id)
		products[ANIMAL_PREFIX + sp.id] = {
			"id": ANIMAL_PREFIX + sp.id, "en": sp.en, "tr": sp.tr, "category": "live_animals",
			"price": sp.price, "cost": sp.cost, "mesh": "pet_carrier", "display": "habitat",
			"per_box": 1, "animal": sp.id,
		}


func animal(id: String) -> Dictionary:
	return animals.get(id, {})


func animal_species() -> Array:
	var out := []
	for id in animal_order:
		out.append(animals[id])
	return out


func is_animal(sku: String) -> bool:
	return sku.begins_with(ANIMAL_PREFIX) and products.has(sku)


func animal_group_name(group: String) -> String:
	var g: Dictionary = animal_groups.get(group, {})
	return g.get(Settings.language if Settings else "en", group)


func furniture_def(id: String) -> Dictionary:
	return furniture.get(id, {})


func furniture_name(id: String) -> String:
	return tr("FURN_" + id.to_upper())


func furniture_desc(id: String) -> String:
	return tr("FURN_" + id.to_upper() + "_DESC")


func get_product(id: String) -> Dictionary:
	return products.get(id, {})


func display_name(id: String) -> String:
	var p := get_product(id)
	if p.is_empty():
		return id
	return p.get(Settings.language if Settings else "en", p.get("en", id))


func category_name(cat: String) -> String:
	var c: Dictionary = categories.get(cat, {})
	return c.get(Settings.language if Settings else "en", cat)


func is_peg(id: String) -> bool:
	return get_product(id).get("display", "") == "peg"


func mesh_type(id: String) -> String:
	return get_product(id).get("mesh", "")


func get_mesh(id: String) -> Mesh:
	var t := mesh_type(id)
	if t.is_empty():
		return null
	if not _meshes.has(t):
		var scene: PackedScene = load(MESH_DIR % t)
		var inst := scene.instantiate()
		var mi: MeshInstance3D = inst if inst is MeshInstance3D else inst.find_children("*", "MeshInstance3D", true, false)[0]
		_meshes[t] = mi.mesh
		inst.free()
	return _meshes[t]


func get_material(id: String) -> Material:
	if is_animal(id):
		return null        # the carrier keeps its own materials
	if _materials.has(id):
		return _materials[id]
	var t := mesh_type(id)
	var m := ORMMaterial3D.new()
	m.resource_name = id
	m.albedo_texture = load(LABEL % id)
	m.orm_texture = load(ORM % MESH_LAYOUT.get(t, "bag"))
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	match MESH_LAYOUT.get(t, ""):
		"bag":
			# printed laminate film: crisp specular plus a faint crinkle
			if _plastic_normal:
				m.normal_enabled = true
				m.normal_texture = _plastic_normal
				m.normal_scale = 0.35
			m.clearcoat_enabled = true
			m.clearcoat = 0.25
			m.clearcoat_roughness = 0.35
		"can", "bowl":
			m.metallic_specular = 0.6
		"box":
			m.metallic_specular = 0.35
	_materials[id] = m
	return m


## Front face of the label atlas as a small texture for UI lists.
func thumbnail(id: String) -> Texture2D:
	if is_animal(id):
		var p := "res://assets/ui/animals/%s.png" % id.substr(ANIMAL_PREFIX.length())
		return load(p) if ResourceLoader.exists(p) else null
	var tex: Texture2D = load(LABEL % id)
	var region := {
		"bag": Rect2(0, 0, 512, 1024), "card": Rect2(0, 0, 512, 1024), "can": Rect2(0, 256, 512, 768),
		"canister": Rect2(0, 205, 512, 819), "bottle": Rect2(0, 307, 512, 717), "box": Rect2(0, 0, 512, 717),
	}.get(MESH_LAYOUT.get(mesh_type(id), ""), Rect2(0, 0, 1024, 1024))
	var at := AtlasTexture.new()
	at.atlas = tex
	at.region = region
	return at


func get_aabb(id: String) -> AABB:
	var mesh := get_mesh(id)
	return mesh.get_aabb() if mesh else AABB(Vector3.ZERO, Vector3.ONE * 0.1)


func stack_layers(id: String) -> int:
	return STACK.get(mesh_type(id), 1)


func can_lie_flat(id: String) -> bool:
	return mesh_type(id) in CAN_LIE


func box_size(id: String) -> Vector3:
	return BOX_SIZE.get(mesh_type(id), Vector3(0.4, 0.3, 0.3))


func market_price(id: String) -> float:
	return float(get_product(id).get("price", 1.0))


func unit_cost(id: String) -> float:
	return float(get_product(id).get("cost", 1.0))


func per_box(id: String) -> int:
	return int(get_product(id).get("per_box", 1))


func box_cost(id: String) -> float:
	return unit_cost(id) * per_box(id)


## Customer demand weight per category (scaled by reputation/time in Game).
func demand_weight(id: String) -> float:
	var cat: String = get_product(id).get("category", "")
	return {"dog_food": 1.4, "cat_food": 1.4, "treats": 1.1, "litter": 0.9, "aquatics": 0.7,
		"birds_small": 0.6, "care": 0.6, "toys": 0.9, "accessories": 0.6, "live_animals": 0.5,
		"reptiles": 0.4, "habitats": 0.3}.get(cat, 0.6)

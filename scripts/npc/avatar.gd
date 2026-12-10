class_name Avatar
extends Node3D
## Visual + animation layer for an NPC. Loads a rigged character from
## res://assets/characters/<kind>/*.glb and maps logical animation names onto the
## clips the character ships with (MakeHuman "game_engine" / Mixamo / custom names).
## Gameplay code only ever calls play(logical_name).

const ROOT := "res://assets/characters/%s"
const ALIASES := {
	"idle": ["idle", "Idle", "idle_01", "Breathing Idle", "standing_idle"],
	"walk": ["walk", "Walk", "walking", "Walking", "walk_01"],
	"walk_slow": ["walk_slow", "browse_walk", "walk", "Walking"],
	"reach_mid": ["reach_mid", "pick_up_mid", "reach", "Reaching", "pick_up"],
	"reach_low": ["reach_low", "pick_up_low", "crouch_pick", "Picking Up", "pick_up"],
	"reach_high": ["reach_high", "pick_up_high", "reach", "Reaching"],
	"give": ["give", "hand_over", "Giving", "talk"],
	"talk": ["talk", "Talking", "idle"],
	"look": ["look_around", "Looking Around", "idle"],
	"angry": ["angry", "Annoyed", "Angry", "idle"],
	# quadrupeds
	"run": ["run", "Run", "gallop", "trot"],
	"sit": ["sit", "Sit", "sit_idle"],
	"sleep": ["sleep", "Sleep", "lie_sleep"],
	"eat": ["eat", "Eat", "eating"],
	"play": ["play", "Play", "play_bow"],
}

var anim: AnimationPlayer
var model: Node3D
var _current := ""


## Paths of every character available for a kind ("humans", "dogs", "cats"...).
static func list(kind: String) -> PackedStringArray:
	var out := PackedStringArray()
	var dir := DirAccess.open(ROOT % kind)
	if dir == null:
		return out
	for f in dir.get_files():
		var name := f.trim_suffix(".import").trim_suffix(".remap")
		if name.ends_with(".glb") or name.ends_with(".tscn") or name.ends_with(".scn"):
			var p := (ROOT % kind) + "/" + name
			if not out.has(p):
				out.append(p)
	return out


static func available(kind: String) -> bool:
	return not list(kind).is_empty()


func setup(path: String) -> bool:
	if path == "" or not ResourceLoader.exists(path):
		return false
	var scene: PackedScene = load(path)
	if scene == null:
		return false
	model = scene.instantiate() as Node3D
	add_child(model)
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if not players.is_empty():
		anim = players[0]
	return true


func resolve(logical: String) -> String:
	if anim == null:
		return ""
	for n in ALIASES.get(logical, [logical]):
		if anim.has_animation(n):
			return n
	return ""


func play(logical: String, blend := 0.25, speed := 1.0) -> float:
	var n := resolve(logical)
	if n == "":
		return 0.0
	if n != _current or not anim.is_playing():
		anim.play(n, blend, speed)
		_current = n
	else:
		anim.speed_scale = speed
	return anim.get_animation(n).length / maxf(speed, 0.01)


func set_loop_speed(speed: float) -> void:
	if anim:
		anim.speed_scale = speed

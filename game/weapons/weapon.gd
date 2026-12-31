class_name Weapon
extends Node3D
## A weapon in someone's hands: the model, its moving parts and how it is held.
## Barrel along +X, sights along +Y. Grips are given in the weapon's own space.

const ORDER := ["fists", "bat", "pistol", "rifle"]
const SPECS := {
	"fists": {"name": "Fists", "damage": 16.0, "reach": 1.35, "two_handed": false},
	"bat": {"name": "Baseball bat", "damage": 42.0, "reach": 1.75, "two_handed": false, "curl": 1.35, "index": 1.3,
		"r_wrist": Vector3(-.01, .085, .03), "r_point": Vector3(.22, -1, 0), "r_palm": Vector3(0, 0, -1)},
	"pistol": {"name": "Service pistol", "damage": 34.0, "range": 90.0, "rate": .20, "mag": 15, "reload": 1.7, "ammo": "ammo_pistol", "spread": .011, "kick": 1.0, "blade": 0.0, "two_handed": false, "zoom": .82, "curl": 1.25, "index": .55,
		"muzzle": Vector3(.18, .062, 0), "eject": Vector3(.03, .07, .012), "hip": Vector3(.12, -.15, -.44), "sight": Vector3(0, -.092, -.42),
		"r_wrist": Vector3(-.105, .012, .022), "r_point": Vector3(.94, -.34, -.06), "r_palm": Vector3(0, 0, -1),
		"l_wrist": Vector3(-.085, -.035, -.055), "l_point": Vector3(.86, -.25, .44), "l_palm": Vector3(.3, 0, 1)},
	"rifle": {"name": "Bolt-action rifle", "damage": 120.0, "range": 320.0, "rate": 1.15, "mag": 5, "reload": 2.6, "ammo": "ammo_rifle", "spread": .004, "kick": 1.7, "blade": -.62, "two_handed": true, "zoom": .45, "curl": 1.15, "index": .5,
		"muzzle": Vector3(.60, .047, 0), "eject": Vector3(-.22, .06, .02), "hip": Vector3(.15, -.19, -.56), "sight": Vector3(.014, -.098, -.50),
		"r_wrist": Vector3(-.435, .005, .026), "r_point": Vector3(.86, -.50, -.08), "r_palm": Vector3(0, 0, -1),
		"l_wrist": Vector3(-.045, -.050, -.045), "l_point": Vector3(.78, .12, .60), "l_palm": Vector3(0, 1, .25)},
}
const PARTS := {
	"pistol": ["pistol_a", "slide_a", "hammer_a", "trigger_a", "magazine_loaded"],
	"rifle": ["scope", "wrap", "", "bolt_a", "trigger"],
}
static var _scenes := {}
var id := ""
var spec: Dictionary
var _slide: Node3D
var _hammer: Node3D
var _mag: Node3D
var _slide_rest := Vector3.ZERO
var _t := 1.0

func _init(what: String) -> void:
	id = what
	spec = SPECS[what]
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var path: String = {"bat": "baseball_bat", "pistol": "service_pistol", "rifle": "bolt_action_rifle_7_62"}[what]
	if not _scenes.has(what): _scenes[what] = load("res://assets/models/%s/%s.gltf" % [path, path])
	var root: Node3D = _scenes[what].instantiate()
	add_child(root)
	if PARTS.has(what):
		# The source files lay spare parts out beside the gun; keep one of each.
		var keep: Array = PARTS[what].map(func(n: String) -> String: return path if n == "" else path + "_" + n)
		for c in root.get_children(): if not String(c.name) in keep: c.free()
	if what == "bat":
		root.transform = Transform3D(Basis(Vector3.UP, -PI * .5) * (root.get_child(0) as Node3D).basis.inverse(), Vector3.ZERO)
		root.position.x = .17
	if what == "pistol":
		_slide = root.get_node(path + "_slide_a")
		_hammer = root.get_node(path + "_hammer_a")
		_mag = root.get_node(path + "_magazine_loaded")
		_mag.transform = Transform3D(Basis(Vector3.BACK, -.0), Vector3(-.016, .0, 0))
	if what == "rifle": _slide = root.get_node(path + "_bolt_a")
	if _slide: _slide_rest = _slide.position
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false): mi.visibility_range_end = 70.0

## The slide snaps back and returns; quicker than the eye, but the eye notices.
func cycle() -> void: _t = 0.0

func open_bolt(k: float) -> void: _slide.position = _slide_rest + Vector3(-.085 * k, 0, 0)
func show_magazine(on: bool) -> void: _mag.visible = on

func _process(dt: float) -> void:
	if _t >= 1.0 or _hammer == null: return
	_t = minf(1.0, _t + dt / .13)
	var k := smoothstep(0.0, .25, _t) * (1.0 - smoothstep(.45, 1.0, _t))
	_slide.position = _slide_rest + Vector3(-.036 * k, 0, 0)
	_hammer.rotation.z = .7 * k

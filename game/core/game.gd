extends Node
## The player's profile and session. Saved locally, and mirrored to the online
## profile service when signed in.

signal cash_changed(amount: int, delta: int)
signal toast(title: String, body: String, kind: String)
signal profile_changed
signal achievement(id: String)

var SAVE := "user://test_profile_%d.json" % OS.get_process_id() if "--test-profile" in OS.get_cmdline_user_args() else "user://profile.json"
const ACHIEVEMENTS := {
	"first_steps": ["Off the Coach", "Finish your first mission", 100], "explorer": ["Local Knowledge", "Discover 8 landmarks", 400],
	"cartographer": ["Every Corner", "Discover every landmark", 1500], "owner": ["Keys in Hand", "Buy a vehicle", 200],
	"night_owl": ["Night Owl", "Be awake at 3 in the morning", 150], "speed": ["Flat Out", "Reach 200 km/h", 250],
	"regular": ["Regular", "Buy something in five different shops", 200], "storyteller": ["The Long Way Home", "Finish the story", 2000],
}
var indoors := false
var ui_open := 0
var player: Node3D = null
var hud: Node = null
var p := {}
var _dirty := false
var _save_t := 0.0

func _ready() -> void:
	load_profile()

static func fresh() -> Dictionary:
	return {"version": 1, "name": "Newcomer", "character": "marcus", "outfit": "Original", "outfits": ["Original"], "cash": 850, "xp": 0,
		"inventory": {"water": 1}, "vehicles": [], "missions": {}, "active": "", "stage": 0, "found": [], "achievements": [], "shops": [],
		"weapon": "fists", "weapons": ["bat", "pistol", "rifle"], "mags": {"pistol": 15.0, "rifle": 5.0}, "issued": false,
		"pos": [0.0, 0.0, 0.0], "hour": 9.0, "health": 100.0, "stats": {"walked": 0.0, "driven": 0.0, "missions": 0, "earned": 0}}

func load_profile() -> void:
	p = fresh()
	if FileAccess.file_exists(SAVE) and not is_server():
		merge(JSON.parse_string(FileAccess.get_file_as_string(SAVE)))
	arm()

## New arrivals, and saves from before 0.2.1, get a first supply of ammunition.
func arm() -> void:
	if p.issued: return
	p.issued = true
	for a: Array in [["ammo_pistol", 90], ["ammo_rifle", 25]]: p.inventory[a[0]] = int(p.inventory.get(a[0], 0)) + a[1]

func merge(d: Variant) -> void:
	if d is Dictionary:
		for k: String in p: if d.has(k) and (typeof(d[k]) == typeof(p[k]) or (d[k] is float and p[k] is int)): p[k] = d[k] if not p[k] is int else int(d[k])
	arm()
	profile_changed.emit()

func has_save() -> bool:
	return FileAccess.file_exists(SAVE)

func save() -> void:
	if is_server(): return
	if player and player.is_inside_tree():
		var q: Vector3 = player.global_position
		p.pos = [q.x, q.y, q.z]
	p.hour = World.hour
	var f := FileAccess.open(SAVE + ".tmp", FileAccess.WRITE)
	if f == null: return
	f.store_string(JSON.stringify(p))
	f.close()
	DirAccess.rename_absolute(SAVE + ".tmp", SAVE)
	Net.push_profile(p)
	_dirty = false

func _process(dt: float) -> void:
	_save_t += dt
	if player and _save_t > 45.0 or _dirty and _save_t > 4.0:
		_save_t = 0.0
		save()
	if player and World.hour > 3.0 and World.hour < 3.2: unlock("night_owl")

func is_server() -> bool: return "--server" in OS.get_cmdline_user_args()
func is_client() -> bool: return Net.online()

func level() -> int: return 1 + int(sqrt(float(p.xp) / 120.0))
func level_progress() -> float:
	var l := level() - 1
	return (float(p.xp) - l * l * 120.0) / ((2 * l + 1) * 120.0)

func pay(n: int) -> bool:
	if p.cash < n:
		toast.emit("Not enough money", "You need $%d more." % (n - p.cash), "warn")
		return false
	earn(-n)
	return true

func earn(n: int) -> void:
	p.cash += n
	if n > 0: p.stats.earned += n
	cash_changed.emit(p.cash, n)
	Sfx.ui("cash")
	_dirty = true

func add_xp(n: int) -> void:
	var before := level()
	p.xp += n
	if level() > before: toast.emit("Level %d" % level(), "Your reputation in the city is growing.", "good")
	_dirty = true
	profile_changed.emit()

func give(item: String, n := 1) -> void:
	p.inventory[item] = int(p.inventory.get(item, 0)) + n
	if p.inventory[item] <= 0: p.inventory.erase(item)
	_dirty = true
	profile_changed.emit()

func count(item: String) -> int: return int(p.inventory.get(item, 0))

func unlock(id: String) -> void:
	if id in p.achievements: return
	p.achievements.append(id)
	var a: Array = ACHIEVEMENTS[id]
	toast.emit(a[0], a[1], "award")
	Sfx.ui("success")
	add_xp(a[2])
	achievement.emit(id)

func note_shop(title: String) -> void:
	if not title in p.shops: p.shops.append(title)
	if p.shops.size() >= 5: unlock("regular")

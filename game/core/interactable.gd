class_name Interactable
extends Node3D
## Anything the player can use with the interact key.
var prompt := "Use"
var radius := 1.9
var action := Callable()
var enabled := true
var facing := true

static func make(parent: Node3D, at: Vector3, text: String, cb: Callable, r := 1.9) -> Interactable:
	var i := Interactable.new()
	i.position = at
	i.prompt = text
	i.action = cb
	i.radius = r
	parent.add_child(i)
	return i

func _ready() -> void:
	add_to_group("interact")

extends Area3D
## One piece of scrap. It lies where the host put it, in every game.

## What a piece can be. Each name is a scene in the folder scrap.
const KINDS: Array[String] = ["gear", "bolt", "radio", "toaster", "bottle"]

var kind := 0 ## Which of the KINDS this piece is. The host picks it when the piece spawns.
var spot := Transform3D.IDENTITY ## Where it lies on the floor, and how it is turned.

func _ready() -> void:
	var model := load("res://scrap/%s.tscn" % KINDS[kind]) as PackedScene
	add_child(model.instantiate())
	transform = spot

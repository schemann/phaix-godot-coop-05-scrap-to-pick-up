extends Area3D
## One piece of scrap. It lies on the floor or in the hand of one player, never both.

const Player := preload("player.gd")
## What a piece can be. Each name is a scene in the folder scrap.
const KINDS: Array[String] = ["gear", "bolt", "radio", "toaster", "bottle"]

var kind := 0 ## Which of the KINDS this piece is. The host picks it when the piece spawns.
var spot := Transform3D.IDENTITY ## Where it lies on the floor, and how it is turned.
var holder := 0 ## The peer id of the player who holds it. 0: it lies on the floor.

@onready var shape: CollisionShape3D = $CollisionShape3D

func _ready() -> void:
	var model := load("res://scrap/%s.tscn" % KINDS[kind]) as PackedScene
	add_child(model.instantiate())

## Every game draws the piece from what it knows about it: on its spot,
## or in the hand of the player who holds it.
func _process(_delta: float) -> void:
	shape.disabled = holder != 0 # a piece in a hand is out of the ray's way
	if holder == 0:
		transform = spot
		show()
		return
	var carrier := get_node_or_null("../../Players/%d" % holder) as Player
	visible = carrier != null
	if visible:
		global_transform = carrier.hand().global_transform

func title() -> String:
	return KINDS[kind]

extends CanvasLayer
## What the player of this game looks at, and what is in its hand.

const Player := preload("player.gd")
const Scrap := preload("scrap.gd")

var looked_at: Scrap = null ## The piece in the middle of our view, or null.

@onready var player := get_parent() as Player
@onready var ray: RayCast3D = $"../Head/Camera3D/Ray"
@onready var scrap: Node3D = $"../../../Scrap" ## The node in main.tscn with every piece in it.
@onready var prompt: Label = $Prompt

func _ready() -> void:
	# Every body has this node in every game. Only our own body looks around and reads our keys.
	visible = player.is_mine()
	ray.enabled = player.is_mine()
	set_physics_process(player.is_mine())

func _physics_process(_delta: float) -> void:
	looked_at = ray.get_collider() as Scrap
	if carried() != null:
		looked_at = null # one hand, one piece
	if Input.is_action_just_pressed("interact") and looked_at != null:
		take.rpc(looked_at.name)
	prompt.text = "" if looked_at == null else "E  take the %s" % looked_at.title()

## The piece in this player's hand, or null. We keep no list: every piece knows who holds it.
func carried() -> Scrap:
	for piece: Scrap in scrap.get_children():
		if piece.holder == player.player_id:
			return piece
	return null

## Runs in every game, our own first. Each game looks at its own copy of the piece.
@rpc("any_peer", "call_local", "reliable")
func take(piece_name: String) -> void:
	var piece := scrap.get_node(piece_name) as Scrap
	if piece.holder == 0:
		piece.holder = player.player_id

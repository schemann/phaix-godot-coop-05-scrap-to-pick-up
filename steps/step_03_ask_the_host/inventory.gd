extends CanvasLayer
## What a player looks at and holds. The player's own game asks, the host answers.

const Player := preload("player.gd")
const Scrap := preload("scrap.gd")
## Metres from the player's feet to the piece. The ray is shorter: on a bad connection
## the body on the host is still a few steps behind.
const REACH := 4.0

var looked_at: Scrap = null ## The piece in the middle of our view, or null.
var asked: Scrap = null ## The piece we asked the host for, until the answer is here.
var message := "" ## What we read after the host said no ...
var message_time := 0.0 ## ... and for how many more seconds.

@onready var player := get_parent() as Player
@onready var ray: RayCast3D = $"../Head/Camera3D/Ray"
@onready var scrap: Node3D = $"../../../Scrap" ## The node in main.tscn with every piece in it.
@onready var prompt: Label = $Prompt

func _ready() -> void:
	# Every body has this node in every game. Only our own body looks around and reads our keys.
	visible = player.is_mine()
	ray.enabled = player.is_mine()
	set_physics_process(player.is_mine())

func _physics_process(delta: float) -> void:
	looked_at = ray.get_collider() as Scrap
	if carried() != null:
		looked_at = null # one hand, one piece
	if Input.is_action_just_pressed("interact") and looked_at != null and asked == null:
		asked = looked_at
		message_time = 0.0
		ask_to_take.rpc_id(1, asked.name)
	if Input.is_action_just_pressed("drop"):
		ask_to_drop.rpc_id(1)
	message_time -= delta
	prompt.text = prompt_text()

## The piece in this player's hand, or null. We keep no list: every piece knows who holds it.
func carried() -> Scrap:
	for piece: Scrap in scrap.get_children():
		if piece.holder == player.player_id:
			return piece
	return null

## True on the host, for a message from the player this body belongs to.
func is_from_our_player() -> bool:
	return multiplayer.is_server() and multiplayer.get_remote_sender_id() == player.player_id

## The player's game asks, the host decides. The first message to arrive gets the piece,
## and every message gets an answer.
@rpc("any_peer", "call_local", "reliable")
func ask_to_take(piece_name: String) -> void:
	var piece := scrap.get_node_or_null(piece_name) as Scrap
	if piece == null or not is_from_our_player():
		return
	var near := player.position.distance_to(piece.spot.origin) < REACH
	if piece.holder == 0 and near and carried() == null:
		piece.holder = player.player_id
	answer.rpc_id(player.player_id, piece.holder)

## The host's answer, in the game that asked: `holder` is the player who has the piece now,
## or 0 when it still lies on the floor.
@rpc("authority", "call_local", "reliable")
func answer(holder: int) -> void:
	asked = null
	if holder == player.player_id:
		return
	var other := player.get_node_or_null("../%d" % holder) as Player
	message = "Out of reach" if other == null else "%s was faster" % other.tag_text
	message_time = 3.0

@rpc("any_peer", "call_local", "reliable")
func ask_to_drop() -> void:
	if is_from_our_player() and carried() != null:
		put_down(carried())

## On the host: the piece lies on the floor again.
func put_down(piece: Scrap) -> void:
	piece.spot.origin = free_spot()
	piece.holder = 0

## A place on the floor around the player where no other piece lies. The body itself could
## step there, so it is never inside a wall.
func free_spot() -> Vector3:
	for distance: float in [0.4, 0.8, 1.2]:
		for i: int in 6:
			var yaw := player.rotation.y + i * TAU / 6.0
			var step := Vector3.FORWARD.rotated(Vector3.UP, yaw) * distance
			if not player.test_move(player.transform, step) and is_free(player.position + step):
				return player.position + step
	return player.position

func is_free(place: Vector3) -> bool:
	return not scrap.get_children().any(func(piece: Scrap) -> bool:
			return piece.holder == 0 and piece.spot.origin.distance_to(place) < 0.38)

func prompt_text() -> String:
	if message_time > 0.0:
		return message
	if asked != null:
		return "Taking the %s ..." % asked.title()
	if looked_at == null:
		return ""
	return "E  take the %s" % looked_at.title()

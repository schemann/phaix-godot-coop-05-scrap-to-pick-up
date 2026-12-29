extends SceneTree
## The tests of Co-op 05: godot --headless --path . -s res://tests/run_tests.gd [-- --only=part_of_a_test_name]
##
## Every test starts its peers in this one process. Each peer is the main scene of a step in a SubViewport of its own (its own World3D)
## with a SceneMultiplayer of its own (SceneTree.set_multiplayer on the peer's path), and the peers talk over ENet on localhost, as separate
## windows do; a client with the box "Bad connection" ticked talks through its own lag (lag.gd). The keys are one Input for the whole process:
## one press of the take key reaches every player's game in the same physics tick, which is the moment this tutorial is about.
##
## Everything runs at 60 frames a second of the wall clock (Engine.max_fps), one physics tick a frame as in a game, and every number the video
## says is logged as a MEASURED line (series rule 36). Waits are in seconds of the wall clock: ENet and the lag run on it.

const STEPS := ["step_00_start", "step_01_scrap_on_the_floor", "step_02_everyone_takes_it", "step_03_ask_the_host", "step_04_four_slots",
	"step_05_players_come_and_go"]
const STEP_1 := "step_01_scrap_on_the_floor"
const STEP_2 := "step_02_everyone_takes_it"
const STEP_3 := "step_03_ask_the_host"
const STEP_4 := "step_04_four_slots"
const STEP_5 := "step_05_players_come_and_go"
const WAIT_SECONDS := 25.0 ## How long a test waits for the network before it fails: on the bad connection a join takes up to ten seconds when its first packets are lost.
const ROOMS := 12
const PER_ROOM := 2
## The biggest side of every kind in metres, as docs/plan.md lists it ("Sizes").
const SIZES := { "gear": 0.36, "bolt": 0.26, "radio": 0.378, "toaster": 0.282, "bottle": 0.311 }
const ACTIONS := ["move_forward", "move_back", "move_left", "move_right", "interact", "drop", "next_slot", "previous_slot"]

var failures := 0
var _peers: Array[Dictionary] = [] ## {viewport, main, path}
var _log := ErrorLog.new() ## Every error and warning the engine prints while a test runs.


## The engine's errors and warnings, kept in a list: a test that passes while the engine prints an error did not pass.
class ErrorLog extends Logger:
	var _mutex := Mutex.new()
	var _lines: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		_mutex.lock()
		_lines.append("%s: %s (%s, %s:%d)" % ["warning" if error_type == ERROR_TYPE_WARNING else "error", rationale if not rationale.is_empty() else code, function, file.get_file(), line])
		_mutex.unlock()

	## The lines since the last call.
	func taken() -> Array[String]:
		_mutex.lock()
		var out := _lines.duplicate()
		_lines.clear()
		_mutex.unlock()
		return out


func _initialize() -> void:
	OS.add_logger(_log)
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 60
	var only := ""
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--only="):
			only = argument.trim_prefix("--only=")
	var tests: Array[Callable] = [
		test_every_step_loads,
		test_step_1_every_kind_has_its_size_and_stands_on_the_floor,
		test_step_1_the_host_scatters_the_same_scrap_in_every_game,
		test_step_2_one_player_takes_a_piece,
		test_step_2_two_players_press_at_once_and_both_have_it,
		test_step_2_six_players_press_at_once_and_all_have_it,
		test_step_3_two_players_press_at_once_and_one_has_it,
		test_step_3_two_players_on_bad_connections_press_at_once,
		test_step_3_six_players_press_at_once_and_one_has_it,
		test_step_3_who_gets_it_when_all_press_at_once,
		test_step_3_the_wait_for_the_answer,
		test_step_3_the_host_refuses,
		test_step_3_drop_and_pick_up_again,
		test_step_4_four_slots_and_the_swap,
		test_step_4_take_and_drop_before_the_answer,
		test_step_4_two_players_swap_for_one_piece,
		test_step_4_the_others_see_the_slot_in_the_hand,
		test_step_4_a_leaver_takes_the_scrap_along,
		test_step_5_six_players_take_drop_and_swap_at_random,
		test_step_5_a_leaver_leaves_the_scrap,
		test_step_5_a_leaver_in_a_corner,
		test_step_5_a_leaver_in_the_moment_of_the_request,
		test_step_5_a_dead_connection,
		test_step_5_a_late_joiner_sees_what_everybody_sees,
		test_step_5_a_full_game_and_a_place_that_is_free_again,
		test_step_5_the_host_leaves_and_a_new_game_starts,
	]
	var ran := 0
	for test: Callable in tests:
		if not only.is_empty() and not String(test.get_method()).contains(only):
			continue
		ran += 1
		await test.call()
		engine_is_quiet(String(test.get_method()))
	print("TESTS %s: %d failures in %d tests" % ["PASS" if failures == 0 and ran > 0 else "FAIL", failures, ran])
	quit(1 if failures > 0 or ran == 0 else 0)


## Called at the end of a test: the engine printed no error and no warning while it ran.
func engine_is_quiet(test: String) -> void:
	var lines := _log.taken()
	check(lines.is_empty(), "%s: the engine printed no error and no warning%s" % [test, "" if lines.is_empty() else " (%d: %s)" % [lines.size(), lines[0]]])


func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		failures += 1
		printerr("  FAIL ", what)


# ---------------------------------------------------------------- peers in one process

func start_peers(step: String, count: int) -> Array[Dictionary]:
	var scene: PackedScene = load("res://steps/%s/main.tscn" % step)
	for i: int in count:
		var viewport := SubViewport.new()
		viewport.name = "Peer%d" % (i + 1)
		viewport.own_world_3d = true
		viewport.size = Vector2i(320, 180)
		root.add_child(viewport)
		var main := scene.instantiate()
		var path := NodePath("%s/%s" % [viewport.get_path(), main.name])
		set_multiplayer(SceneMultiplayer.new(), path)
		viewport.add_child(main)
		_peers.append({viewport = viewport, main = main, path = path})
	await process_frame
	return _peers.duplicate()


## Leaves the network and frees the scene of every peer in the same frame, clients first, so no body runs a tick without its peer.
func stop_peers() -> void:
	_peers.reverse()
	for peer: Dictionary in _peers:
		var main: Node = peer.main
		main.multiplayer.multiplayer_peer = null
		(peer.viewport as Node).free()
		set_multiplayer(null, peer.path)
	_peers.clear()
	for action: String in ACTIONS:
		Input.action_release(action)
	await process_frame


## A closed window: the game's peer goes and its scene is freed in the same frame, as the end of a process does.
func close_window(peer: Dictionary) -> void:
	(peer.main as Node).multiplayer.multiplayer_peer = null
	(peer.viewport as Node).free()
	set_multiplayer(null, peer.path)
	_peers.erase(peer)
	await process_frame


func wait_for(done: Callable, seconds := WAIT_SECONDS) -> bool:
	var started := Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < seconds * 1000.0:
		if done.call():
			return true
		await process_frame
	return bool(done.call())


## Waits the given seconds of the wall clock, frame by frame.
func pause(seconds: float) -> void:
	await wait_for(func() -> bool: return false, seconds)


func frames(count: int) -> void:
	for i: int in count:
		await physics_frame


func main_of(peer: Dictionary) -> Node:
	return peer.main as Node


func lobby_of(peer: Dictionary) -> Dictionary:
	return main_of(peer).get("lobby") as Dictionary


func names_of(peer: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for entry: Dictionary in lobby_of(peer).values():
		out.append(String(entry.name))
	return out


func status_of(peer: Dictionary) -> String:
	return (main_of(peer).get("status") as Label).text


func set_name_of(peer: Dictionary, text: String) -> void:
	(main_of(peer).get("player_name") as LineEdit).text = text


func body(peer: Dictionary, id: int) -> CharacterBody3D:
	return main_of(peer).get_node_or_null("Players/%d" % id) as CharacterBody3D


func bodies(peer: Dictionary) -> Array[String]:
	var names: Array[String] = []
	for child: Node in main_of(peer).get_node("Players").get_children():
		if not child.is_queued_for_deletion():
			names.append(String(child.name))
	names.sort()
	return names


func peer_id(peer: Dictionary) -> int:
	return main_of(peer).multiplayer.get_unique_id()


func press(peer: Dictionary, button_path: String) -> void:
	((main_of(peer).get_node(button_path)) as Button).pressed.emit()


## The host takes the first peer, the others join one after the other, each with the name given, as people press the buttons; the peers listed in
## `bad` tick the box "Bad connection" first. Waits until every peer in the lobby holds the same list.
func fill_lobby(peers: Array[Dictionary], names: Array[String], bad: Array[int] = []) -> bool:
	set_name_of(peers[0], names[0])
	main_of(peers[0]).call("host")
	for i: int in range(1, names.size()):
		set_name_of(peers[i], names[i])
		var box := main_of(peers[i]).get_node_or_null("UI/Menu/Box/BadConnection") as CheckBox
		if box != null:
			box.button_pressed = i in bad
		main_of(peers[i]).call("join")
		if not await wait_for(func() -> bool: return lobby_of(peers[0]).size() == i + 1):
			return false
	return await wait_for(func() -> bool:
		for i: int in names.size():
			if lobby_of(peers[i]).size() != names.size():
				return false
		return true)


## Lobby, every flag up, Start: waits until every game holds a body for every player.
func start_the_run(peers: Array[Dictionary], names: Array[String], bad: Array[int] = []) -> bool:
	if not await fill_lobby(peers, names, bad):
		return false
	for i: int in range(1, names.size()):
		press(peers[i], "UI/Lobby/Box/Ready")
	var start := main_of(peers[0]).get("start_button") as Button
	if not await wait_for(func() -> bool: return not start.disabled):
		return false
	press(peers[0], "UI/Lobby/Box/Start")
	return await wait_for(func() -> bool:
		for i: int in names.size():
			if bodies(peers[i]).size() != names.size():
				return false
		return true)



# ---------------------------------------------------------------- the facility and the bodies

func facility_of(peer: Dictionary) -> Node3D:
	return main_of(peer).get("facility") as Node3D


func layout_of(peer: Dictionary) -> RefCounted:
	return facility_of(peer).get("layout") as RefCounted


func doors_of(peer: Dictionary) -> Array:
	return facility_of(peer).get("doors") as Array


func door_state(peer: Dictionary, index: int) -> int:
	return int((doors_of(peer)[index] as Node).get("opened_from"))


func hinge_angle(peer: Dictionary, index: int) -> float:
	return ((doors_of(peer)[index] as Node).get_node("Hinge") as Node3D).rotation.y


## The first door that has the start room (cell 0, 0) on one of its two sides.
func door_of_the_start_room(peer: Dictionary) -> int:
	var connections: Array = layout_of(peer).get("doors")
	for index: int in connections.size():
		if connections[index][0] == Vector2i.ZERO or connections[index][1] == Vector2i.ZERO:
			return index
	return -1


## A point on the floor `distance` metres in front of the door, on its +Z side (side 1) or on its -Z side (side -1).
func in_front_of(peer: Dictionary, index: int, side: int, distance: float) -> Vector3:
	var door := doors_of(peer)[index] as Node3D
	return door.global_position + door.global_basis.z * side * distance


## Every body is put at the spot in every game, facing `yaw`: on the host, which moves it from step 3 on, and in every copy.
func place(peers: Array[Dictionary], id: int, spot: Vector3, yaw: float) -> void:
	for peer: Dictionary in peers:
		var each := body(peer, id)
		each.global_position = spot
		each.rotation.y = yaw
		each.velocity = Vector3.ZERO
		if each.get("snapshots") != null:
			(each.get("snapshots") as Array).clear()


# ---------------------------------------------------------------- the scrap

func pieces(peer: Dictionary) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for child: Node in main_of(peer).get_node("Scrap").get_children():
		if not child.is_queued_for_deletion():
			out.append(child as Node3D)
	return out


func piece(peer: Dictionary, name: String) -> Node3D:
	return main_of(peer).get_node_or_null("Scrap/" + name) as Node3D


func holder(peer: Dictionary, name: String) -> int:
	return int(piece(peer, name).get("holder"))


func inventory(peer: Dictionary, id: int) -> Node:
	return body(peer, id).get_node("Inventory")


func own_inventory(peer: Dictionary) -> Node:
	return inventory(peer, peer_id(peer))


func prompt(peer: Dictionary) -> String:
	return (own_inventory(peer).get_node("Prompt") as Label).text


## The players who hold the piece in their own game: what each of them sees in the hand.
func owners(peers: Array[Dictionary], name: String) -> Array[int]:
	var out: Array[int] = []
	for peer: Dictionary in peers:
		if holder(peer, name) == peer_id(peer):
			out.append(peer_id(peer))
	return out


## What one game knows about every piece, as one text: two games agree when the texts are equal.
func known(peer: Dictionary) -> String:
	var lines := PackedStringArray()
	for each: Node3D in pieces(peer):
		var on_the_floor := int(each.get("holder")) == 0
		var spot := each.get("spot") as Transform3D
		lines.append("%s %d %s" % [each.name, int(each.get("kind")), "floor %.3v" % spot.origin if on_the_floor
				else "holder %d slot %d" % [int(each.get("holder")), int(each.get("slot")) if each.get("slot") != null else 0]])
	lines.sort()
	return "\n".join(lines)


func all_agree(peers: Array[Dictionary]) -> bool:
	for peer: Dictionary in peers:
		if known(peer) != known(peers[0]):
			return false
	return true


## Every piece is there once in every game, and no two pieces share a slot of one player.
func nothing_twice_nothing_lost(peers: Array[Dictionary], count := ROOMS * PER_ROOM) -> bool:
	for peer: Dictionary in peers:
		if pieces(peer).size() != count:
			return false
		var taken := {}
		for each: Node3D in pieces(peer):
			var id := int(each.get("holder"))
			if id == 0:
				continue
			var key := "%d/%d" % [id, int(each.get("slot")) if each.get("slot") != null else 0]
			if taken.has(key) or body(peer, id) == null:
				return false
			taken[key] = true
	return true


## The piece lies at the spot in every game.
func put_piece(peers: Array[Dictionary], name: String, spot: Vector3) -> void:
	for peer: Dictionary in peers:
		piece(peer, name).set("holder", 0)
		piece(peer, name).set("spot", Transform3D(Basis.IDENTITY, spot))


## The player stands `distance` metres from the spot, in the direction `angle`, and looks at it.
func stand_and_look(peers: Array[Dictionary], peer: Dictionary, spot: Vector3, angle: float, distance := 1.4) -> void:
	var id := peer_id(peer)
	place(peers, id, spot + Vector3(sin(angle), 0.0, cos(angle)) * distance, angle)
	(body(peer, id).get_node("Head") as Node3D).rotation.x = -atan2(1.4, distance)


## Every player looks at the piece in its own game.
func all_look_at(players: Array[Dictionary], name: String) -> bool:
	return players.all(func(peer: Dictionary) -> bool:
		var seen := own_inventory(peer).get("looked_at") as Node
		return seen != null and seen.name == name)


## A key, pressed and let go again: every game reads it in the same physics tick. With `who`, only that player's game reads it.
func tap(action: String, who: Array[Dictionary] = []) -> void:
	var off: Array[Node] = []
	for peer: Dictionary in _peers:
		if not who.is_empty() and not who.any(func(one: Dictionary) -> bool: return one.main == peer.main):
			for id: String in bodies(peer):
				if id.to_int() == peer_id(peer):
					off.append(own_inventory(peer))
	for each: Node in off:
		each.set_physics_process(false)
	Input.action_press(action)
	await frames(2)
	Input.action_release(action)
	await frames(1)
	for each: Node in off:
		if is_instance_valid(each):
			each.set_physics_process(true)


## Mia hosts, the others join and the run starts. Everyone stands around the middle of the first room and looks at the piece Scrap0 there.
func circle(step: String, names: Array[String], bad: Array[int] = []) -> Array[Dictionary]:
	var peers := await start_peers(step, names.size())
	check(await start_the_run(peers, names, bad), "%s: %d players are in the run%s" % [step, names.size(),
			", %d on the bad connection" % bad.size() if not bad.is_empty() else ""])
	check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return pieces(peer).size() == ROOMS * PER_ROOM)),
			"every game has the %d pieces" % (ROOMS * PER_ROOM))
	await gather(peers)
	return peers


## Everyone stands around the piece in the middle of the first room, and every other piece of that room is out of the way.
func gather(peers: Array[Dictionary], name := "Scrap0") -> void:
	put_piece(peers, name, Vector3.ZERO)
	for i: int in peers.size():
		stand_and_look(peers, peers[i], Vector3.ZERO, i * TAU / peers.size())
	await pause(0.7) # until no answer of the host from before is on its way: it would move the own body back
	check(await wait_for(func() -> bool: return all_look_at(peers, name)), "everyone looks at %s" % name)


## True when the sound of the piece ("TakeSound" or "DropSound") plays in every one of the games within a second and a half.
func heard(peers: Array[Dictionary], name: String, sound: String) -> bool:
	var silent := peers.duplicate()
	return await wait_for(func() -> bool:
		for peer: Dictionary in silent.duplicate():
			if (piece(peer, name).get_node(sound) as AudioStreamPlayer3D).playing:
				silent.erase(peer)
		return silent.is_empty(), 1.5)


func any_sound(peer: Dictionary) -> bool:
	return pieces(peer).any(func(each: Node3D) -> bool:
		return (each.get_node("TakeSound") as AudioStreamPlayer3D).playing or (each.get_node("DropSound") as AudioStreamPlayer3D).playing)


func name_of(peer: Dictionary) -> String:
	return String(body(peer, peer_id(peer)).get("tag_text"))


# ---------------------------------------------------------------- the tests

func test_every_step_loads() -> void:
	print("every step's main scene runs")
	for step: String in STEPS:
		var peers := await start_peers(step, 1)
		await frames(10)
		check(is_instance_valid(peers[0].main), "%s: main.tscn runs" % step)
		await stop_peers()


func bounds(node: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for each: Node in node.find_children("*", "MeshInstance3D", true, false):
		var mesh := each as MeshInstance3D
		var box := mesh.global_transform * mesh.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out


func test_step_1_every_kind_has_its_size_and_stands_on_the_floor() -> void:
	print("step 1: the five kinds of scrap at their size")
	for name: String in SIZES:
		var model := (load("res://scrap/%s.tscn" % name) as PackedScene).instantiate() as Node3D
		root.add_child(model)
		var box := bounds(model)
		print("MEASURED %s: %.3f x %.3f x %.3f m, its lowest point at %.4f m" % [name, box.size.x, box.size.y, box.size.z, box.position.y])
		check(absf(box.position.y) < 0.002, "%s stands on the floor" % name)
		check(absf(maxf(box.size.x, maxf(box.size.y, box.size.z)) - float(SIZES[name])) < 0.005, "%s has the size of docs/plan.md" % name)
		check(absf(box.get_center().x) < 0.01 and absf(box.get_center().z) < 0.01, "%s is centred on its spot" % name)
		model.free()


func test_step_1_the_host_scatters_the_same_scrap_in_every_game() -> void:
	print("step 1: the host scatters the scrap, every game shows it at the same places")
	seed(7)
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var layouts: Array[String] = []
	for turn: int in 2:
		var peers := await start_peers(STEP_1, 3)
		check(await start_the_run(peers, names, [2]), "Mia hosts, Jonas joins, Lea joins on the bad connection")
		check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return pieces(peer).size() == ROOMS * PER_ROOM)),
				"every game has %d pieces" % (ROOMS * PER_ROOM))
		check(all_agree_on_the_floor(peers), "the same kinds at the same places, turned the same way, in all three games")
		layouts.append(floor_plan(peers[0]))
		var per_room := {}
		var gap := 0.0
		for each: Node3D in pieces(peers[2]):
			var cell := Vector2i(roundi(each.position.x / 10.0), roundi(each.position.z / 10.0))
			per_room[cell] = int(per_room.get(cell, 0)) + 1
			gap = maxf(gap, absf(bounds(each).position.y))
		check(per_room.size() == ROOMS and per_room.values().all(func(count: int) -> bool: return count == PER_ROOM), "every room has two pieces")
		print("MEASURED the biggest gap between a piece and the floor: %.4f m" % gap)
		check(gap < 0.01, "every piece lies on the floor")
		await stop_peers()
	check(layouts[0] != layouts[1], "the next run has its scrap at other places")


func floor_plan(peer: Dictionary) -> String:
	var lines := PackedStringArray()
	for each: Node3D in pieces(peer):
		lines.append("%s %d %.3v %.3f" % [each.name, int(each.get("kind")), each.global_position, each.global_rotation.y])
	return "\n".join(lines)


func all_agree_on_the_floor(peers: Array[Dictionary]) -> bool:
	return peers.all(func(peer: Dictionary) -> bool: return floor_plan(peer) == floor_plan(peers[0]))


func test_step_2_one_player_takes_a_piece() -> void:
	print("step 2: one player takes a piece, nobody else presses")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await circle(STEP_2, names)
	var jonas := peer_id(peers[1])
	check(prompt(peers[1]).begins_with("E  take the "), "Jonas reads what the key does (%s)" % prompt(peers[1]))
	await tap("interact", [peers[1]])
	check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return holder(peer, "Scrap0") == jonas)), "Jonas has it in every game")
	await frames(3)
	var in_the_view := piece(peers[1], "Scrap0").global_position
	var view_hand := (body(peers[1], jonas).get("view_hand") as Node3D).global_position
	var figure_hand := (body(peers[0], jonas).get("body_hand") as Node3D).global_position
	check(in_the_view.distance_to(view_hand) < 0.02, "Jonas sees it in front of his camera")
	check(piece(peers[0], "Scrap0").global_position.distance_to(figure_hand) < 0.05, "Mia sees it in the right hand of Jonas's figure")
	check(prompt(peers[0]) == "", "Mia no longer looks at a piece")
	await stop_peers()


func test_step_2_two_players_press_at_once_and_both_have_it() -> void:
	print("step 2: Jonas and Lea press in the same tick, every game takes the piece for its own player")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await circle(STEP_2, names)
	await tap("interact", [peers[1], peers[2]])
	await pause(1.0)
	var have_it := owners(peers, "Scrap0")
	print("MEASURED step 2, two players press in one tick: %d of them have the piece in the hand; in Mia's game (the host) it belongs to %s" % [have_it.size(),
			"Jonas" if holder(peers[0], "Scrap0") == peer_id(peers[1]) else "Lea"])
	check(have_it.size() == 2, "the duplicate: one piece is in two hands, for good")
	await stop_peers()


func test_step_2_six_players_press_at_once_and_all_have_it() -> void:
	print("step 2: six players press in the same tick")
	var names: Array[String] = ["Mia", "Jonas", "Lea", "Ben", "Ida", "Tom"]
	var peers := await circle(STEP_2, names, [4, 5])
	await tap("interact")
	await pause(1.5)
	var have_it := owners(peers, "Scrap0")
	print("MEASURED step 2, six players press in one tick: %d of them have the piece in the hand" % have_it.size())
	check(have_it.size() == 6, "one piece is in six hands")
	await stop_peers()


## All the given players press in one tick. Exactly one of them gets the piece, every game says the same, and the others read who was faster.
func one_gets_it(peers: Array[Dictionary], players: Array[Dictionary], what: String) -> int:
	await tap("interact", players)
	var settled := await wait_for(func() -> bool: return players.all(func(peer: Dictionary) -> bool:
		return holder(peer, "Scrap0") != 0 and own_inventory(peer).get("asked") == null))
	check(settled, "%s: every player has an answer" % what)
	var winner := holder(peers[0], "Scrap0")
	check(peers.all(func(peer: Dictionary) -> bool: return holder(peer, "Scrap0") == winner), "%s: every game names the same player" % what)
	check(owners(peers, "Scrap0").size() == 1, "%s: one piece, one hand" % what)
	var faster := "%s was faster" % String(body(peers[0], winner).get("tag_text"))
	var told := await wait_for(func() -> bool: return players.all(func(peer: Dictionary) -> bool:
		return peer_id(peer) == winner or String(own_inventory(peer).get("message")) == faster))
	check(told, "%s: everyone else reads \"%s\"" % [what, faster])
	check(nothing_twice_nothing_lost(peers), "%s: nothing is there twice, nothing is lost" % what)
	return winner


func test_step_3_two_players_press_at_once_and_one_has_it() -> void:
	print("step 3: Jonas and Lea press in the same tick, both ask the host")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await circle(STEP_3, names)
	await one_gets_it(peers, [peers[1], peers[2]], "two players")
	await stop_peers()


func test_step_3_two_players_on_bad_connections_press_at_once() -> void:
	print("step 3: the same with both on the bad connection")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await circle(STEP_3, names, [1, 2])
	await one_gets_it(peers, [peers[1], peers[2]], "two bad connections")
	await stop_peers()


func test_step_3_six_players_press_at_once_and_one_has_it() -> void:
	print("step 3: six players press in the same tick, two of them on the bad connection")
	var names: Array[String] = ["Mia", "Jonas", "Lea", "Ben", "Ida", "Tom"]
	var peers := await circle(STEP_3, names, [4, 5])
	await one_gets_it(peers, peers, "six players")
	await stop_peers()


func test_step_3_who_gets_it_when_all_press_at_once() -> void:
	print("step 3: who gets it: the first request that reaches the host")
	const ROUNDS := 10
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await circle(STEP_3, names, [2])
	for group: Array in [[0, 1, 2], [1, 2]]:
		var players: Array[Dictionary] = []
		for i: int in group:
			players.append(peers[i])
		var won := { "Mia": 0, "Jonas": 0, "Lea": 0 }
		for turn: int in ROUNDS:
			await gather(peers)
			won[name_of_id(peers, await one_gets_it(peers, players, "round %d" % (turn + 1)))] += 1
			await pause(0.6)
		print("MEASURED step 3, %s press in one tick, %d rounds: Mia (host) gets it %d times, Jonas (good connection) %d times, Lea (bad connection) %d times" % [
				"all three" if group.size() == 3 else "Jonas and Lea", ROUNDS, won.Mia, won.Jonas, won.Lea])
		check((won.Mia if group.size() == 3 else won.Jonas) == ROUNDS, "the shorter way to the host wins every round")
	await stop_peers()


func name_of_id(peers: Array[Dictionary], id: int) -> String:
	return String(body(peers[0], id).get("tag_text"))


func test_step_3_the_wait_for_the_answer() -> void:
	print("step 3: how long a player waits for the host's answer, and what the player reads meanwhile")
	const ROUNDS := 8
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await circle(STEP_3, names, [2])
	for who: int in 3:
		var waits: Array[float] = []
		var reads := ""
		for turn: int in ROUNDS:
			await gather(peers)
			var peer := peers[who]
			var started := Time.get_ticks_usec()
			Input.action_press("interact")
			for i: int in 3:
				if i != who:
					own_inventory(peers[i]).set_physics_process(false)
			await frames(2)
			Input.action_release("interact")
			if who > 0 and holder(peer, "Scrap0") == 0:
				reads = prompt(peer)
			check(await wait_for(func() -> bool: return holder(peer, "Scrap0") == peer_id(peer)), "%s has it" % names[who])
			waits.append((Time.get_ticks_usec() - started) / 1000.0)
			for i: int in 3:
				own_inventory(peers[i]).set_physics_process(true)
		var total := 0.0
		for each: float in waits:
			total += each
		print("MEASURED step 3, from the key to the piece in the own hand, %s: %.0f ms on average, %.0f to %.0f ms in %d rounds; meanwhile the player reads \"%s\"" % [
				["Mia (host)", "Jonas (good connection)", "Lea (bad connection)"][who], total / ROUNDS, waits.min(), waits.max(), ROUNDS, reads])
		if who == 2:
			check(reads.begins_with("Taking the "), "Lea reads at once that the game heard her")
			check(total / ROUNDS > 300.0, "on the bad connection the answer takes a while")
	await stop_peers()


func test_step_3_the_host_refuses() -> void:
	print("step 3: what the host refuses: out of reach, a piece in a hand, a request in another player's name, a second piece")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await circle(STEP_3, names, [2])
	var jonas := peer_id(peers[1])
	var lea := peer_id(peers[2])
	# Out of reach: Lea's game asks for a piece five metres away, as a changed game could.
	put_piece(peers, "Scrap0", Vector3.ZERO)
	place(peers, lea, Vector3(0.0, 0.0, 4.5), 0.0)
	await pause(0.5)
	inventory(peers[2], lea).rpc_id(1, "ask_to_take", "Scrap0")
	check(await wait_for(func() -> bool: return prompt(peers[2]) == "Out of reach"), "Lea reads \"Out of reach\"")
	check(not peers.any(any_sound), "a refusal plays no sound")
	check(peers.all(func(peer: Dictionary) -> bool: return holder(peer, "Scrap0") == 0), "the piece stays on the floor in every game")
	check(await wait_for(func() -> bool: return prompt(peers[2]) == "", 4.5), "the message goes away by itself")
	# In another player's name: Jonas's game asks through Lea's body.
	place(peers, lea, Vector3(0.0, 0.0, 1.4), 0.0)
	await pause(0.5)
	inventory(peers[1], lea).rpc_id(1, "ask_to_take", "Scrap0")
	await pause(0.5)
	check(holder(peers[0], "Scrap0") == 0, "a request for another player's body does nothing")
	# Jonas takes it. Lea's request for the same piece comes too late, and a drop in Jonas's name does nothing.
	inventory(peers[1], jonas).rpc_id(1, "ask_to_take", "Scrap0")
	check(await wait_for(func() -> bool: return holder(peers[2], "Scrap0") == jonas), "Jonas has it in Lea's game too")
	inventory(peers[2], lea).rpc_id(1, "ask_to_take", "Scrap0")
	check(await wait_for(func() -> bool: return prompt(peers[2]) == "Jonas was faster"), "Lea reads \"Jonas was faster\"")
	inventory(peers[2], jonas).rpc_id(1, "ask_to_drop")
	await pause(0.8)
	check(holder(peers[0], "Scrap0") == jonas, "Lea's game cannot drop what Jonas holds")
	# One hand, one piece.
	put_piece(peers, "Scrap1", Vector3.ZERO)
	await pause(0.3)
	check(own_inventory(peers[1]).get("looked_at") == null and prompt(peers[1]) == "", "with a piece in the hand Jonas's game offers no second one")
	inventory(peers[1], jonas).rpc_id(1, "ask_to_take", "Scrap1")
	await pause(0.5)
	check(holder(peers[0], "Scrap1") == 0, "and the host gives him none")
	inventory(peers[1], jonas).rpc_id(1, "ask_to_take", "NoSuchPiece")
	await pause(0.3)
	check(nothing_twice_nothing_lost(peers), "nothing is there twice, nothing is lost")
	await stop_peers()


func test_step_3_drop_and_pick_up_again() -> void:
	print("step 3: Lea takes a piece, walks away, drops it, and Jonas picks it up there")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await circle(STEP_3, names, [2])
	var jonas := peer_id(peers[1])
	var lea := peer_id(peers[2])
	await tap("interact", [peers[2]])
	check(await heard(peers, "Scrap0", "TakeSound"), "every game plays the sound of the take")
	check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return holder(peer, "Scrap0") == lea)), "Lea has it in every game")
	place(peers, lea, Vector3(-2.0, 0.0, 2.0), 1.0)
	await pause(0.6)
	await tap("drop", [peers[2]])
	check(await heard(peers, "Scrap0", "DropSound"), "every game plays the sound of the drop")
	check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return holder(peer, "Scrap0") == 0)), "it is on the floor in every game")
	check(all_agree(peers), "at the same spot in every game")
	await frames(2)
	var there := piece(peers[1], "Scrap0").global_position
	check(there.distance_to(Vector3(-2.0, 0.0, 2.0)) < 0.45 and absf(bounds(piece(peers[1], "Scrap0")).position.y) < 0.01, "at Lea's feet, on the floor (%.3v)" % there)
	place(peers, lea, Vector3(3.0, 0.0, -2.0), 0.0)
	stand_and_look(peers, peers[1], there, 2.0)
	check(await wait_for(func() -> bool: return all_look_at([peers[1]], "Scrap0")), "Jonas looks at it")
	await tap("interact", [peers[1]])
	check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return holder(peer, "Scrap0") == jonas)), "now Jonas has it in every game")
	check(owners(peers, "Scrap0") == [jonas], "and nobody else")
	await stop_peers()


## The player's game asks the host for each piece in turn, as if the player looked at it and pressed the key. The pieces lie at the player's feet.
func take_all(peers: Array[Dictionary], who: Dictionary, names: Array[String]) -> void:
	var id := peer_id(who)
	for name: String in names:
		put_piece(peers, name, body(peers[0], id).global_position)
		inventory(who, id).rpc_id(1, "ask_to_take", name, int(body(who, id).get("held_slot")))
		await wait_for(func() -> bool: return holder(who, name) == id)
		await frames(2)


func slots_of(peer: Dictionary, id: int) -> Array[String]:
	var out: Array[String] = []
	for slot: int in 4:
		var each: Variant = inventory(peer, id).call("piece_in", slot)
		out.append(String((each as Node).name) if each != null else "")
	return out


func test_step_4_four_slots_and_the_swap() -> void:
	print("step 4: Lea fills four slots, the fifth piece is a swap")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await circle(STEP_4, names, [2])
	var lea := peer_id(peers[2])
	var own := body(peers[2], lea)
	for i: int in 4:
		await gather(peers, "Scrap%d" % i)
		check(prompt(peers[2]).begins_with("E  take the "), "the prompt offers piece %d" % (i + 1))
		await tap("interact", [peers[2]])
		check(await wait_for(func() -> bool: return holder(peers[2], "Scrap%d" % i) == lea), "Lea has piece %d" % (i + 1))
		await frames(2)
		check(int(own.get("held_slot")) == i, "it is the one in her hand, slot %d" % (i + 1))
	check(await wait_for(func() -> bool: return all_agree(peers)), "every game knows the same four")
	check(slots_of(peers[0], lea) == ["Scrap0", "Scrap1", "Scrap2", "Scrap3"], "one piece in every slot, in order")
	# The mouse wheel: from slot 4 to slot 1, and to slot 2.
	await wheel(MOUSE_BUTTON_WHEEL_DOWN)
	check(int(own.get("held_slot")) == 0, "one notch of the wheel goes from slot 4 to slot 1")
	await wheel(MOUSE_BUTTON_WHEEL_DOWN)
	await wheel(MOUSE_BUTTON_WHEEL_UP)
	await wheel(MOUSE_BUTTON_WHEEL_DOWN)
	check(int(own.get("held_slot")) == 1, "and back and forth to slot 2")
	await gather(peers, "Scrap4")
	var title_old := String(piece(peers[2], "Scrap1").call("title"))
	var title_new := String(piece(peers[2], "Scrap4").call("title"))
	check(prompt(peers[2]) == "Slots full: E swaps the %s for the %s" % [title_old, title_new], "the prompt says what the key does now (%s)" % prompt(peers[2]))
	await tap("interact", [peers[2]])
	check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return holder(peer, "Scrap4") == lea and holder(peer, "Scrap1") == 0)), "the swap, in every game")
	check(all_agree(peers) and slots_of(peers[1], lea) == ["Scrap0", "Scrap4", "Scrap2", "Scrap3"], "the new piece is in the slot of the old one")
	check(((piece(peers[1], "Scrap1").get("spot")) as Transform3D).origin.length() < 0.01, "the old piece lies where the new one lay")
	check(nothing_twice_nothing_lost(peers), "nothing is there twice, nothing is lost")
	var box := own_inventory(peers[2]).get_node("Slots").get_child(1)
	await frames(2)
	check((box.get_node("Rows/Title") as Label).text == title_new and (box.get_node("Rows/Icon") as TextureRect).texture != null, "the bar shows the new piece in slot 2")
	# Drop from slot 2, take it again: it goes back into the empty slot.
	await tap("drop", [peers[2]])
	check(await wait_for(func() -> bool: return holder(peers[2], "Scrap4") == 0), "Lea drops the piece in her hand")
	check(slots_of(peers[2], lea) == ["Scrap0", "", "Scrap2", "Scrap3"], "the other three stay")
	await frames(3)
	check((box.get_node("Rows/Title") as Label).text == "" and (box.get_node("Rows/Icon") as TextureRect).texture == null, "the bar shows slot 2 empty")
	await wheel(MOUSE_BUTTON_WHEEL_DOWN)
	await pause(0.5)
	await take_all(peers, peers[2], ["Scrap5"])
	check(slots_of(peers[2], lea) == ["Scrap0", "Scrap5", "Scrap2", "Scrap3"], "with slot 3 in the hand, the next piece goes to the empty slot 2")
	await frames(2)
	check(int(own.get("held_slot")) == 1, "and slot 2 is in the hand")
	await tap("drop", [peers[1]])
	await pause(0.3)
	check(nothing_twice_nothing_lost(peers), "a drop with an empty hand does nothing")
	await stop_peers()


## One notch of the mouse wheel, as the window sends it: pressed and let go in one frame.
func wheel(button: MouseButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.pressed = pressed
		Input.parse_input_event(event)
	await frames(3)


func test_step_4_take_and_drop_before_the_answer() -> void:
	print("step 4: Lea presses take and, before the answer is there, drop: the host does both in one frame")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await circle(STEP_4, names)
	var own := own_inventory(peers[2])
	own.set("asked", piece(peers[2], "Scrap0"))
	own.rpc_id(1, "ask_to_take", "Scrap0", 0)
	own.rpc_id(1, "ask_to_drop", 0)
	await pause(0.5)
	check(holder(peers[0], "Scrap0") == 0 and all_agree(peers), "the piece is on the floor in every game")
	check(own.get("asked") == null, "Lea's game does not wait for an answer any more")
	await gather(peers)
	await tap("interact", [peers[2]])
	check(await wait_for(func() -> bool: return holder(peers[0], "Scrap0") == peer_id(peers[2])), "and she can take the next piece")
	await stop_peers()


func test_step_4_two_players_swap_for_one_piece() -> void:
	print("step 4: Jonas and Lea both have four full slots and press for the same fifth piece in the same tick")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	for bad: Array[int] in [[] as Array[int], [1, 2] as Array[int]]:
		var peers := await circle(STEP_4, names, bad)
		await take_all(peers, peers[1], ["Scrap1", "Scrap2", "Scrap3", "Scrap4"])
		await take_all(peers, peers[2], ["Scrap5", "Scrap6", "Scrap7", "Scrap8"])
		check(await wait_for(func() -> bool: return all_agree(peers)), "every game knows the same")
		await gather(peers)
		await pause(0.4)
		var winner := await one_gets_it(peers, [peers[1], peers[2]], "two swaps%s" % (", bad connections" if not bad.is_empty() else ""))
		check(await wait_for(func() -> bool: return all_agree(peers)), "every game knows the same after the swap")
		check(not "" in slots_of(peers[0], winner), "the winner still has four pieces")
		var other := peer_id(peers[2]) if winner == peer_id(peers[1]) else peer_id(peers[1])
		check(not "" in slots_of(peers[0], other) and holder(peers[0], "Scrap0") == winner, "the other one still has the old four")
		await stop_peers()


func test_step_4_the_others_see_the_slot_in_the_hand() -> void:
	print("step 4: the others see the piece of the slot Lea holds, and no other")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await circle(STEP_4, names, [2])
	var lea := peer_id(peers[2])
	await take_all(peers, peers[2], ["Scrap1", "Scrap2"])
	for slot: int in 3:
		body(peers[2], lea).set("held_slot", slot)
		var started := Time.get_ticks_msec()
		var expected: Array[String] = []
		if slot < 2:
			expected.append("Scrap%d" % (slot + 1))
		check(await wait_for(func() -> bool: return shown_of(peers[1], lea) == expected and shown_of(peers[0], lea) == expected), "slot %d: Mia and Jonas see %s in Lea's hand" % [
				slot + 1, "nothing" if expected.is_empty() else expected[0]])
		if slot > 0:
			print("MEASURED step 4, Lea (bad connection) changes to slot %d: Mia and Jonas see it %d ms later" % [slot + 1, Time.get_ticks_msec() - started])
		if slot < 2:
			var hand := (body(peers[1], lea).get("body_hand") as Node3D).global_position
			await frames(2)
			check(piece(peers[1], expected[0]).global_position.distance_to(hand) < 0.05, "in the right hand of the figure")
			var size := piece(peers[1], expected[0]).global_basis.get_scale()
			check(size.distance_to(Vector3.ONE) < 0.02, "at its own size (scale %.2v)" % size)
	await stop_peers()


## The pieces of player `id` that the game of `peer` draws.
func shown_of(peer: Dictionary, id: int) -> Array[String]:
	var out: Array[String] = []
	for each: Node3D in pieces(peer):
		if int(each.get("holder")) == id and each.visible:
			out.append(String(each.name))
	return out


func test_step_4_a_leaver_takes_the_scrap_along() -> void:
	print("step 4: the problem step 5 solves: Lea leaves with two pieces, and they are gone for everybody")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await circle(STEP_4, names)
	var lea := peer_id(peers[2])
	await take_all(peers, peers[2], ["Scrap0", "Scrap1"])
	check(await wait_for(func() -> bool: return all_agree(peers)), "every game knows that Lea has two pieces")
	await close_window(peers[2])
	peers.remove_at(2)
	check(await wait_for(func() -> bool: return bodies(peers[0]).size() == 2 and bodies(peers[1]).size() == 2), "Lea's body is gone")
	await pause(0.5)
	check(peers.all(func(peer: Dictionary) -> bool: return holder(peer, "Scrap0") == lea and not piece(peer, "Scrap0").visible), "her pieces are invisible in every game, and nobody can take them")
	await stop_peers()


func test_step_5_six_players_take_drop_and_swap_at_random() -> void:
	print("step 5: six players take, drop, swap and change slots at random for 25 seconds, two of them on the bad connection")
	seed(11)
	var names: Array[String] = ["Mia", "Jonas", "Lea", "Ben", "Ida", "Tom"]
	var peers := await circle(STEP_5, names, [4, 5])
	# Eight pieces and six players in a circle of two metres: everyone always wants what somebody else wants.
	var wanted: Array[String] = []
	for i: int in 8:
		wanted.append("Scrap%d" % i)
		put_piece(peers, wanted[i], Vector3(cos(i * TAU / 8.0), 0.0, sin(i * TAU / 8.0)))
	var asked := 0
	var dropped := 0
	var most_at_once := 0
	var broken := 0
	var started := Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < 25000:
		var name: String = wanted.pick_random()
		var at_once := 0
		for peer: Dictionary in peers:
			var id := peer_id(peer)
			var own := body(peer, id)
			match randi_range(0, 5):
				0, 1, 2: # half of the players ask for the same piece in the same frame
					own_inventory(peer).rpc_id(1, "ask_to_take", name, int(own.get("held_slot")))
					asked += 1
					at_once += 1
				3:
					own_inventory(peer).rpc_id(1, "ask_to_drop", int(own.get("held_slot")))
					dropped += 1
				4:
					own.set("held_slot", randi_range(0, 3))
		most_at_once = maxi(most_at_once, at_once)
		await frames(randi_range(1, 6))
		if not nothing_twice_nothing_lost([peers[0]]):
			broken += 1
	print("MEASURED step 5, six players for 25 s: %d requests to take, up to %d for one piece in the same frame, and %d requests to drop" % [asked, most_at_once, dropped])
	check(broken == 0, "on the host no piece was ever there twice or lost")
	check(await wait_for(func() -> bool: return all_agree(peers)), "at the end every game knows the same about all %d pieces" % (ROOMS * PER_ROOM))
	check(nothing_twice_nothing_lost(peers), "nothing is there twice, nothing is lost, in every game")
	await stop_peers()


## No two of the pieces on the floor overlap, and none of the given ones is inside a wall or a door of the host's game.
func lie_free(peer: Dictionary, names: Array[String]) -> bool:
	var space := body(peer, 1).get_world_3d().direct_space_state
	for name: String in names:
		var each := piece(peer, name)
		var box := bounds(each)
		if absf(box.position.y) > 0.01:
			return false
		var shape := BoxShape3D.new()
		shape.size = box.size - Vector3(0.01, 0.03, 0.01)
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = shape
		query.transform = Transform3D(Basis.IDENTITY, box.get_center() + Vector3.UP * 0.02)
		query.collision_mask = 1
		if not space.intersect_shape(query).is_empty():
			print("     %s is inside %s" % [name, space.intersect_shape(query)[0].collider])
			return false
		for other: String in names:
			if other != name and each.global_position.distance_to(piece(peer, other).global_position) < 0.38:
				print("     %s and %s lie %.2f m apart" % [name, other, each.global_position.distance_to(piece(peer, other).global_position)])
				return false
	return true


func test_step_5_a_leaver_leaves_the_scrap() -> void:
	print("step 5: Lea holds four pieces and closes her window")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	for bad: Array[int] in [[] as Array[int], [2] as Array[int]]:
		var peers := await circle(STEP_5, names, bad)
		var hers: Array[String] = ["Scrap0", "Scrap1", "Scrap2", "Scrap3"]
		await take_all(peers, peers[2], hers)
		check(await wait_for(func() -> bool: return all_agree(peers)), "every game knows that Lea has four pieces")
		var spot := body(peers[0], peer_id(peers[2])).global_position
		await close_window(peers[2])
		peers.remove_at(2)
		var started := Time.get_ticks_msec()
		check(await wait_for(func() -> bool: return bodies(peers[0]).size() == 2 and bodies(peers[1]).size() == 2, 60.0), "Lea's body is gone in both games")
		print("MEASURED step 5, Lea closes her window%s: her body is gone after %.1f s" % ["" if bad.is_empty() else " on the bad connection (the goodbye is lost)", (Time.get_ticks_msec() - started) / 1000.0])
		check(await wait_for(func() -> bool: return hers.all(func(name: String) -> bool: return holder(peers[0], name) == 0 and holder(peers[1], name) == 0)), "her four pieces are on the floor in both games")
		await frames(3)
		check(all_agree(peers) and nothing_twice_nothing_lost(peers), "at the same spots, none twice, none lost")
		check(hers.all(func(name: String) -> bool: return piece(peers[1], name).visible and piece(peers[1], name).global_position.distance_to(spot) < 1.3), "where Lea stood")
		check(lie_free(peers[0], hers), "side by side, none in a wall")
		stand_and_look(peers, peers[1], piece(peers[1], "Scrap2").global_position, 0.5)
		check(await wait_for(func() -> bool: return all_look_at([peers[1]], "Scrap2")), "Jonas looks at one of them")
		await tap("interact", [peers[1]])
		check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return holder(peer, "Scrap2") == peer_id(peers[1]))), "and takes it")
		await stop_peers()


func test_step_5_a_leaver_in_a_corner() -> void:
	print("step 5: Lea stands in a corner of a room with four pieces and leaves")
	for yaw: float in [0.0, 0.4, 0.8]:
		var names: Array[String] = ["Mia", "Lea"]
		var peers := await circle(STEP_5, names)
		var lea := peer_id(peers[1])
		var hers: Array[String] = ["Scrap0", "Scrap1", "Scrap2", "Scrap3"]
		await take_all(peers, peers[1], hers)
		# Into the corner: the body walks against both walls on the host.
		var on_the_host := body(peers[0], lea)
		on_the_host.global_position = Vector3(3.5, 0.0, 3.5)
		await frames(2)
		for i: int in 40:
			on_the_host.move_and_collide(Vector3(0.1, 0.0, 0.0))
			on_the_host.move_and_collide(Vector3(0.0, 0.0, 0.1))
		var corner := on_the_host.global_position
		place(peers, lea, corner, yaw)
		await pause(0.3)
		await close_window(peers[1])
		peers.remove_at(1)
		check(await wait_for(func() -> bool: return bodies(peers[0]).size() == 1), "Lea's body is gone")
		await frames(3)
		print("MEASURED step 5, Lea in the corner at %.2v, turned %.1f: her pieces lie at %s" % [corner, yaw, ", ".join(hers.map(func(name: String) -> String:
			return "%.2v" % piece(peers[0], name).global_position))])
		check(lie_free(peers[0], hers), "the four pieces lie side by side, none in a wall")
		await stop_peers()


func test_step_5_a_leaver_in_the_moment_of_the_request() -> void:
	print("step 5: Lea asks for a piece and closes her window in the same frame")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await circle(STEP_5, names)
	inventory(peers[2], peer_id(peers[2])).rpc_id(1, "ask_to_take", "Scrap0", 0)
	await close_window(peers[2])
	peers.remove_at(2)
	check(await wait_for(func() -> bool: return bodies(peers[0]).size() == 2 and bodies(peers[1]).size() == 2), "Lea's body is gone")
	await pause(0.5)
	check(holder(peers[0], "Scrap0") == 0 and all_agree(peers) and nothing_twice_nothing_lost(peers), "the piece is on the floor in both games")
	await stop_peers()


func test_step_5_a_dead_connection() -> void:
	print("step 5: Lea's connection dies without a goodbye while she holds two pieces")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await circle(STEP_5, names, [2])
	var hers: Array[String] = ["Scrap0", "Scrap1"]
	await take_all(peers, peers[2], hers)
	check(await wait_for(func() -> bool: return all_agree(peers)), "every game knows that Lea has two pieces")
	(main_of(peers[2]).get("lag") as Node).set("loss", 1.0)
	var started := Time.get_ticks_msec()
	check(await wait_for(func() -> bool: return bodies(peers[0]).size() == 2 and bodies(peers[1]).size() == 2, 60.0), "the host notices that Lea is gone")
	print("MEASURED step 5, a connection that dies without a goodbye: the host notices after %.1f s" % ((Time.get_ticks_msec() - started) / 1000.0))
	check(await wait_for(func() -> bool: return hers.all(func(name: String) -> bool: return holder(peers[0], name) == 0 and holder(peers[1], name) == 0)), "then her pieces are on the floor in both games")
	await wait_for(func() -> bool: return main_of(peers[2]).get("state") == 0, 60.0)
	check(status_of(peers[2]) == "The host left the game." and pieces(peers[2]).is_empty(), "Lea's own game is back in the menu, with no scrap left")
	await stop_peers()


func test_step_5_a_late_joiner_sees_what_everybody_sees() -> void:
	print("step 5: Mia and Jonas play, then Lea joins in the middle of the run")
	for bad: bool in [false, true]:
		var peers := await start_peers(STEP_5, 3)
		var two: Array[Dictionary] = [peers[0], peers[1]]
		var names: Array[String] = ["Mia", "Jonas"]
		check(await start_the_run(two, names), "Mia and Jonas are in the run")
		await wait_for(func() -> bool: return pieces(peers[1]).size() == ROOMS * PER_ROOM)
		var jonas := peer_id(peers[1])
		place(two, jonas, Vector3(1.0, 0.0, 1.0), 0.0)
		await take_all(two, peers[1], ["Scrap3", "Scrap4"])
		put_piece(two, "Scrap5", Vector3(-1.5, 0.0, 0.5))
		# Mia stands in front of a door and holds it open.
		var index := door_of_the_start_room(peers[0])
		place(two, 1, in_front_of(peers[0], index, 1, 0.8), 0.0)
		check(await wait_for(func() -> bool: return door_state(peers[0], index) != 0 and door_state(peers[1], index) != 0), "one door stands open")
		set_name_of(peers[2], "Lea")
		(main_of(peers[2]).get_node("UI/Menu/Box/BadConnection") as CheckBox).button_pressed = bad
		main_of(peers[2]).call("join")
		var started := Time.get_ticks_msec()
		check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return bodies(peer).size() == 3)), "Lea has a body in every game%s" % (", on the bad connection" if bad else ""))
		print("MEASURED step 5, a late joiner%s: from the Join button to the own body %d ms" % [" on the bad connection" if bad else "", Time.get_ticks_msec() - started])
		var lea := peer_id(peers[2])
		check(await wait_for(func() -> bool: return pieces(peers[2]).size() == ROOMS * PER_ROOM), "Lea's game has every piece")
		check(not any_sound(peers[2]), "and plays no sound for the pieces that were in a hand before she came")
		check(await wait_for(func() -> bool: return all_agree(peers)), "all three games know the same about every piece")
		check(holder(peers[2], "Scrap3") == jonas and holder(peers[2], "Scrap4") == jonas, "Lea's game knows what Jonas holds")
		var only_the_second: Array[String] = ["Scrap4"]
		check(await wait_for(func() -> bool: return shown_of(peers[2], jonas) == only_the_second), "and sees the piece in his hand, not the one in his other slot")
		check((facility_of(peers[2]).get("layout_seed")) == facility_of(peers[0]).get("layout_seed") and doors_of(peers[2]).size() == doors_of(peers[0]).size(), "the same facility")
		check(await wait_for(func() -> bool: return door_state(peers[2], index) == door_state(peers[0], index)), "the open door is open for her")
		check(await wait_for(func() -> bool: return absf(hinge_angle(peers[2], index) - hinge_angle(peers[0], index)) < 0.05), "and swung as far")
		check(int(body(peers[2], lea).get("look")) == 2 and int(body(peers[0], lea).get("look")) == 2, "she wears the third skin")
		check(String(body(peers[1], lea).get("tag_text")) == "Lea", "Jonas reads her name")
		check(not (main_of(peers[2]).get("menu") as Control).visible, "the menu is gone")
		stand_and_look(peers, peers[2], Vector3(-1.5, 0.0, 0.5), -1.2)
		await pause(0.7)
		check(await wait_for(func() -> bool: return all_look_at([peers[2]], "Scrap5")), "Lea looks at a piece")
		await tap("interact", [peers[2]])
		check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return holder(peer, "Scrap5") == lea)), "and takes it, in every game")
		await stop_peers()


func test_step_5_a_full_game_and_a_place_that_is_free_again() -> void:
	print("step 5: a seventh player is turned away, and gets in when somebody has left")
	var names: Array[String] = ["Mia", "Jonas", "Lea", "Ben", "Ida", "Tom"]
	var peers := await start_peers(STEP_5, 7)
	var six: Array[Dictionary] = peers.slice(0, 6)
	check(await start_the_run(six, names), "six players are in the run")
	set_name_of(peers[6], "Kim")
	main_of(peers[6]).call("join")
	check(await wait_for(func() -> bool: return status_of(peers[6]).begins_with("The game is full")), "Kim reads why she cannot join (%s)" % status_of(peers[6]))
	await frames(5)
	check(pieces(peers[6]).is_empty() and bodies(peers[6]).is_empty(), "nothing of the game stays in her window")
	var look := int(body(peers[0], peer_id(peers[2])).get("look"))
	await close_window(peers[2])
	peers.remove_at(2)
	check(await wait_for(func() -> bool: return bodies(peers[0]).size() == 5), "Lea leaves")
	main_of(peers[5]).call("join")
	check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return bodies(peer).size() == 6)), "now Kim is in the run")
	var looks: Array[int] = []
	for each: String in bodies(peers[0]):
		looks.append(int(body(peers[0], each.to_int()).get("look")))
	looks.sort()
	check(looks == ([0, 1, 2, 3, 4, 5] as Array[int]) and int(body(peers[0], peer_id(peers[5])).get("look")) == look, "she takes the place Lea left, and no place is used twice")
	check(await wait_for(func() -> bool: return all_agree(peers)), "every game knows the same about every piece")
	await stop_peers()


func test_step_5_the_host_leaves_and_a_new_game_starts() -> void:
	print("step 5: the host closes the window, the others are back in the menu and start a new game")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await circle(STEP_5, names)
	await take_all(peers, peers[1], ["Scrap0"])
	check(await wait_for(func() -> bool: return all_agree(peers)), "Jonas holds a piece in every game")
	await close_window(peers[0])
	peers.remove_at(0)
	check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return status_of(peer) == "The host left the game.")), "Jonas and Lea read that the host left")
	await frames(5)
	check(peers.all(func(peer: Dictionary) -> bool: return pieces(peer).is_empty() and bodies(peer).is_empty()), "both windows are empty: no body, no scrap")
	var other: Array[String] = ["Jonas", "Lea"]
	check(await start_the_run(peers, other), "Jonas hosts the next game, Lea joins")
	check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return pieces(peer).size() == ROOMS * PER_ROOM)) and all_agree(peers), "with new scrap, the same in both games")
	check(nothing_twice_nothing_lost(peers), "none of the old pieces is left")
	await stop_peers()

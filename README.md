# Scrap to Pick Up

Project files for tutorial 05 of the Godot Co-op series by Phaix on YouTube (https://www.youtube.com/@Phaix).

Multiplayer item pickup and inventory in Godot 4: the host spawns scrap in every room, a player's game asks the host to take a piece, the host answers, every player has four slots, and players can leave and join in the middle of a run.

![Screenshot](screenshot.png)

## Steps

Every step of the video is its own folder in `steps/`, the exact state at the end of that
part. Open the project in Godot 4.8, then open `steps/<step>/main.tscn` and press F6 to run
that step. The project's main scene is the final step.

| Folder | Part of the video |
|---|---|
| `steps/step_00_start` | Starting point (the final state of the previous tutorial) |
| `steps/step_01_scrap_on_the_floor` | Step 1 - Scrap on the floor |
| `steps/step_02_everyone_takes_it` | Step 2 - Everyone takes it |
| `steps/step_03_ask_the_host` | Step 3 - Ask the host |
| `steps/step_04_four_slots` | Step 4 - Four slots |
| `steps/step_05_players_come_and_go` | Step 5 - Players come and go |

## Controls

- To play with several windows: Debug, Customize Run Instances, Enable Multiple Instances, set the count (2 to 7), OK, then press F5.
- Type a name, then press Host in one window and Join in the others. The address field holds the host's IP address, and 127.0.0.1 is this computer.
- Tick Bad connection before Join, and that client plays through a lag: every packet waits at least 0.15 s each way, and one in 20 is lost. The numbers are exported in lag.gd.
- In the lobby, a joined game presses Ready. Start is in the host's window only. From step 5 on, a player can also join while a run is on.
- E takes the piece of scrap you look at, G drops the piece in the hand, and the mouse wheel changes the slot (from step 4 on). On a gamepad: X, B and the two shoulder buttons.
- W A S D or the arrow keys walk, and so does the left stick of a gamepad.
- Click into the window to capture the mouse, then the mouse or the right stick looks around. Esc frees the mouse.
- The scrap comes in `step_01_scrap_on_the_floor`, the pickup where every game decides in `step_02_everyone_takes_it`, the host's answer and the drop in `step_03_ask_the_host`, the slots in `step_04_four_slots`, and leaving and joining in `step_05_players_come_and_go`.

## Tests

```sh
godot --headless --path . -s res://tests/run_tests.gd
```

## Support

Support the channel: https://ko-fi.com/phaix or https://github.com/sponsors/schemann

## License

Code and scenes: MIT (see LICENSE).
The scrap: Furniture Kit (https://kenney.nl/assets/furniture-kit), Factory Kit (https://kenney.nl/assets/factory-kit), Car Kit (https://kenney.nl/assets/car-kit) and Food Kit (https://kenney.nl/assets/food-kit) by Kenney (www.kenney.nl), CC0, see the License.txt in each folder of scrap/. The body of the toaster is painted red here (one material colour in toaster.glb). The pictures in scrap/icons/ are renders of these models.
The sounds: RPG Audio by Kenney (www.kenney.nl, https://kenney.nl/assets/rpg-audio), CC0, see scrap/sounds/License.txt.
The figure and its skins: Animated Characters Protagonists 1.2 by Kenney (www.kenney.nl, https://kenney.nl/assets/animated-characters-protagonists), CC0, see character/License.txt.

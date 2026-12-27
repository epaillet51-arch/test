# Island Miners

A 3D game for Android made with Godot 4.7 (GDScript, Mobile renderer). Drive an
amphibious truck between islands, claim them and mine their ore, against 0 to 5
AI opponents.

## How it plays

- Pick the number of AI opponents on the start screen. More opponents means a
  bigger map. Every match has a new, randomly generated one.
- Each island has an ore level from 1 to 5. The number is on the minimap, and
  richer islands have more yellow crystals.
- The first building on an island claims it. Only its owner can build there.
- Prices go up with each building of the same type you own.
- When every island is claimed, the competitor with the most islands wins (ore
  mined breaks a tie). You can keep building afterwards.

| Building | First price | Effect |
| --- | --- | --- |
| Mine | 50 | 0.5 ore per second × the island's ore level |
| Refinery | 160 | +50% output for all mines on that island, one per island |
| Workshop | 200 | +12% truck speed, one per island, up to +60% in total |

## Controls

| | Touch | Keyboard |
| --- | --- | --- |
| Drive | Drag on the left half of the screen | WASD or arrows |
| Look around | Drag on the right half | Drag with the mouse |
| Build | Buttons at the bottom right | 1, 2, 3 |
| Pause | II button or Android back | Esc |

The ring in front of the truck shows where a building goes. It is green when a
mine can be built there.

## Run and build

1. Install Godot 4.7 or newer (the standard version, or the Godot editor app for
   Android).
2. Import `project.godot` from this folder and press Play.
3. For an APK, set up
   [Android export](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_android.html),
   then use Project > Export > Android, or:
   `mkdir -p build && godot --headless --export-debug Android build/island-miners.apk`

Tests: `godot --headless --import`, then
`godot --headless --script tests/run_tests.gd`

## Where things are

- `scripts/building_types.gd`: prices and effects. Start here to add a building.
- `scripts/building_model.gd`: what each building looks like.
- `scripts/game.gd`: match rules and economy.
- `scripts/world.gd`, `scripts/island.gd`: map generation.
- `scripts/vehicle.gd`, `scripts/ai_controller.gd`: the truck and the AI drivers.
- `scripts/hud.gd`, `scripts/start_screen.gd`: interface and touch input.

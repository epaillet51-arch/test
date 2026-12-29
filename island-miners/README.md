# Island Miners

A 3D game for Android made with Godot 4.7 (GDScript, Mobile renderer). Drive an
amphibious truck between islands, claim them and mine their ore, against 0 to 5
AI opponents, or against friends on the same Wi-Fi network.

## How it plays

- Pick the number of AI opponents on the start screen. More opponents means a
  bigger map. Every match has a new, randomly generated one.
- Each island has an ore level from 1 to 5. The number is on the minimap, and
  richer islands have more yellow crystals.
- The first building on an island claims it. Only its owner can build there.
- Prices go up with each building of the same type you own.
- Artillery fires by itself, every 5 seconds: at rival guns first, then at the
  nearest rival building. Four hits destroy a building. It takes no building
  room, so a full island can still get guns.
- Islands are neighbours when no other island and not the volcano lies between them. The minimap
  draws lines to the neighbours of the island you are at and of your gun islands.
- An island that loses all its buildings is neutral again, and anyone can claim it.
- The volcano in the middle throws fireballs at random moments. Each one destroys
  a random building, whoever owns it. Set its activity (off, low, medium or high)
  under Settings; in a LAN game the creator sets it in the lobby.
- Islands come in five kinds: hills, flat sand, a mountain ridge, a cliff coast and
  an atoll with a lagoon. Everybody starts on a hilly one.
- Choose Low under Settings > Graphics if the game doesn't run smoothly.
- Without a mine or the ore to buy one, you get 2 ore per second until you can.
- **You win by owning every island at the same time.** You can keep building
  afterwards.
- You are out if you have no island left while a rival owns more than a third of
  them. You can stay to watch.

| Building | First price | Effect |
| --- | --- | --- |
| Mine | 50 | 0.5 ore per second × the island's ore level |
| Refinery | 160 | +50% output for all mines on that island, one per island |
| Workshop | 200 | +12% truck speed, one per island, up to +60% in total |
| Artillery | 220 | Shells rival buildings on neighbouring islands, up to three per island |

## Playing together (LAN)

1. Everyone connects to the same Wi-Fi network, or to one phone's hotspot.
2. One player chooses **Create LAN game** and sets the number of players (2 to 6).
3. The others choose **Join LAN game** and tap the game in the list. If it isn't
   listed, type the address shown on the creator's screen.
4. The creator taps **Start game**. AIs fill the spots that are still open.

The creator's phone runs the match, so keep the game open on it: when the creator
leaves, the match ends for everyone. When someone else leaves, an AI takes over.
Nobody can join after the start. All devices need the same game version.

If phones can't find or reach each other, the network probably blocks traffic
between its devices, as guest and public Wi-Fi often does. A hotspot solves that.
The game uses UDP ports 24640 (match) and 24641 (finding games).

## Controls

| | Touch | Keyboard |
| --- | --- | --- |
| Drive | Drag on the left half of the screen | WASD or arrows |
| Look around | Drag on the right half | Drag with the mouse |
| Build | Buttons at the bottom right | 1, 2, 3, 4 |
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

To publish an APK on GitHub: **Actions > Release APK > Run workflow**. It tests,
builds and creates a release for the version in `project.godot`. For updates that
install over the previous one, store the signing key, base64-encoded, in the
repository secret `ANDROID_DEBUG_KEYSTORE_BASE64`.

Tests, after `godot --headless --import`:

- `godot --headless --script tests/run_tests.gd` checks rules, maps and AI.
- `tests/run_lan_test.sh` plays a LAN match between four game processes.

## Where things are

- `scripts/building_types.gd`: prices and effects. Start here to add a building.
- `scripts/building_model.gd`: what each building looks like.
- `scripts/game.gd`: match rules and economy.
- `scripts/world.gd`, `scripts/island.gd`, `scripts/volcano.gd`: map generation.
- `scripts/vehicle.gd`, `scripts/ai_controller.gd`: the truck and the AI drivers.
- `scripts/lan_session.gd`, `scripts/lobby_screen.gd`: LAN multiplayer.
- `scripts/sound.gd`: plays the sounds, which `tools/make_sounds.py` generates.
- `shaders/ground.gdshaderinc`: blends sand, grass, soil and rock on the terrain.
  `tools/make_textures.py` generates the textures (needs numpy and Pillow).
- `scripts/foliage.gd`: builds the palms, trees and bushes. `scripts/grass.gd`: the
  grass around the truck (high graphics only). `scripts/birds.gd`: the gulls.
- `tools/make_models.py`: models the truck, the buildings and the ore in Blender and bakes their
  textures into `models/` (needs Python 3.13 with `pip install bpy pillow`).
- `scripts/wear.gd`: bare ground, paths and craters. `scripts/tracks.gd`: tyre marks.
- `shaders/water.gdshader`: the sea with its breakers. `shaders/clouds.gdshader`:
  the sky's clouds.
- `scripts/hud.gd`, `scripts/start_screen.gd`: interface and touch input.

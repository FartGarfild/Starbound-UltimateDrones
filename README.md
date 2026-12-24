# Ultimate Drones — Starbound

[Українською](README.uk.md)

Autonomous drones for Starbound, built for **Frackin Universe**: they mine ore, fight monsters, haul and sort items, and build for you.

| | What it does |
|---|---|
| **Mining stations I–IV** | Drones find ore around the station, drill it and store it. Works with modded ores. Optional filter: mine only the ores you pick. |
| **Combat stations I–IV** | Attack hostile monsters only, hold fire when friendlies are in the way, collect loot and pixels. |
| **Backpacks I–IV** (mining, combat, combo) | Drones follow you and put loot straight into your inventory. Breathing, 20/40/60/60 % resistances, debuff immunities at tier IV (including Arcana). 1/2/3/4 augment slots. |
| **Cockroach Builder Backpacks I–IV** | Mark two corners with the Builder's Tool and pick a shape: solid, frame or room. Foreground and background can be built separately. |
| **Logistics stations I–IV** | Cargo drones haul items from Source Markers, even far away on the same world. Sorters deliver to chests with Destination Markers. |
| **Storage Terminal** | One searchable list of everything in the station network. |
| **Crafting Terminal** | The same, plus crafting from the network with any number of crafting stations at once, including multi-step crafts. Needs the recipe list (below). |
| **Drone Remote** | Speed, radius, drill time, drones per tier, hiding drones, modules, construction. |

Drones without work hide in their station. Backpack drones hide when you stand still for a while; the cockroaches sit down and drink tequila.

All balance values are in [`UltimateDrones/smartdrones.config`](UltimateDrones/smartdrones.config), with comments.

## Installation

Copy the `UltimateDrones` folder to `Starbound/mods/`. Tier I blueprints are available right away; picking up an item unlocks the next tier. A separate Ukrainian build (`UltimateDrones-<version>-uk.zip`) is available; install only one of the two.

## Recipe list for the Crafting Terminal

The game does not give mods a full recipe list, so a script builds it once. It needs only Python 3 (already on Steam Deck):

```
cd ~/.local/share/Steam/steamapps/common/Starbound/mods/UltimateDrones
python3 make_recipe_index.py
```

It reads the game assets, the `mods` folder and Workshop mods, and creates a small mod, `mods/UltimateDrones_Recipes`. Run it again after installing or removing mods, then restart the game. If the game is elsewhere, use `--starbound GAME_FOLDER` and `--workshop WORKSHOP_FOLDER`. Everything else in the mod works without this step.

## Tests and release

```bash
pip install lupa pillow
python3 tests/run_tests.py      # runs the mod's real Lua scripts against a simulated Starbound API
python3 tools/build.py          # -> dist/ (English and Ukrainian zips)
```

## License

[GNU GPL v3](LICENSE). Author: MrGabenDima (Nexus Mods).

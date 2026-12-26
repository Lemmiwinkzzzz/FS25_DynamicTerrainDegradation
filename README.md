<img src="art/icon.png" alt="Dynamic Terrain Degradation" width="112" align="right">

# Dynamic Terrain Degradation

**Farming Simulator 25 · PC** · By Lemmiwinkzzzz

[Latest release](https://github.com/Lemmiwinkzzzz/FS25_DynamicTerrainDegradation/releases/latest/download/FS25_DynamicTerrainDegradation.zip) · [Releases](https://github.com/Lemmiwinkzzzz/FS25_DynamicTerrainDegradation/releases) · [Development build](./FS25_DynamicTerrainDegradation.zip?raw=true) · [Player guide](GUIDE.md)

<!-- mod-description:start -->

Dynamic Terrain Degradation (DTD) adds terrain wear to Farming Simulator 25. Outside fields, vehicles driven by players and AI workers can turn grass into dirt paths. Unused paths recover over time.

## Features

- **Terrain wear** — Each pass over the same ground adds wear. Vegetation starts to disappear under the tires on the fourth pass. On dry grass, for example, two dirt tracks form on the 10th pass. They join on the 15th pass and widen on the 20th. Paths form sooner on softer or wetter ground. DTD uses the map’s dirt and mud textures where available.

- **Recovery** — A path stays unchanged for one full month without traffic. It then narrows in stages. The original ground texture returns and vegetation grows back. Snow pauses recovery across the map, even on plowed roads.

- **Fleeting Tracks** — DTD enables standard FS25 tire marks for AI vehicles and their equipment. It saves recent marks from players and AI. The normal FS25 track limit still applies.

- **Wear Tracks** — When a path starts to form, DTD saves a separate set of player and AI tire marks. These marks stay with the path even after FS25 replaces the Fleeting Tracks. Recovery removes the oldest marks first.

- **Fields** — Traffic leaves field textures unchanged. With crop destruction enabled, players can damage crops and planted grass on the fourth pass over the same spot. AI vehicles and care tires do not contribute to this damage.

- **Saves and multiplayer** — The host saves terrain wear, recovery progress and both types of tracks with the farm. Players receive this data when they join.

DTD requires no configuration.

<!-- mod-description:end -->

## Installation

1. Back up your save. Changes to the ground and vegetation can remain after you remove DTD.
2. Download the [latest release ZIP](https://github.com/Lemmiwinkzzzz/FS25_DynamicTerrainDegradation/releases/latest/download/FS25_DynamicTerrainDegradation.zip). Put the ZIP in `Documents\My Games\FarmingSimulator2025\mods` without extracting it.
3. For multiplayer, install the same ZIP on the host and each player's PC.
4. Enable **Dynamic Terrain Degradation** when you load the farm.

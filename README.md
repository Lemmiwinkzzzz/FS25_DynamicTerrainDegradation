<img src="art/icon.png" alt="Dynamic Terrain Degradation" width="112" align="right">

# Dynamic Terrain Degradation

**Farming Simulator 25 · PC** · By Lemmiwinkzzzz

[Latest release](https://github.com/Lemmiwinkzzzz/FS25_DynamicTerrainDegradation/releases/latest/download/FS25_DynamicTerrainDegradation.zip) · [Releases](https://github.com/Lemmiwinkzzzz/FS25_DynamicTerrainDegradation/releases) · [Development build](./FS25_DynamicTerrainDegradation.zip?raw=true) · [Player guide](GUIDE.md)

<!-- mod-description:start -->

Dynamic Terrain Degradation (DTD) adds terrain wear to Farming Simulator 25. Repeated passes by players and AI workers remove vegetation and form dirt paths outside fields. Unused paths recover over time.

## Features

- **Vegetation** — The fourth pass removes wild grass and other supported plants under the tires. Further passes gradually clear the center and edges of the path.
- **Path width** — Light wear exposes dirt under the tires. Medium wear fills the gap between them. Heavy wear widens both sides of the path.
- **Soil texture** — DTD prefers dirt under the wheels, then the last suitable soil the vehicle crossed within 50 m. Otherwise, it uses the map’s default dirt.
- **Ground softness** — Softer ground wears faster and shows deeper tire marks.
- **Wet ground** — Wetness increases wear and makes tire marks darker and deeper. Traffic can form mud if the map has a suitable texture.
- **Fleeting Tracks** — DTD enables standard FS25 tire marks for AI vehicles and implements. It saves recent marks from players and AI. The normal FS25 track limit still applies.
- **Wear Tracks** — At light wear, DTD saves player and AI tire marks separately from Fleeting Tracks. These marks stay with the path and do not count toward the FS25 limit. Recovery removes the oldest marks first.
- **Recovery** — Wear stays unchanged for one full month without traffic. Paths then narrow in stages. DTD restores the original ground texture before plants return under the tires.
- **Snow cover** — Snow pauses recovery across the map, even on plowed roads. Recovery resumes after the thaw.
- **Fields** — With crop destruction enabled, player vehicles can damage crops and planted grass on the fourth pass. AI wheels and care tires do not count toward this damage. Field textures stay unchanged.
- **Saves and multiplayer** — The host saves terrain wear, recovery progress and both types of tracks with the farm. Players receive this data when they join.

DTD requires no configuration.

<!-- mod-description:end -->

## Installation

1. Back up your save. Changes to the ground and vegetation can remain after you remove DTD.
2. Download the [latest release ZIP](https://github.com/Lemmiwinkzzzz/FS25_DynamicTerrainDegradation/releases/latest/download/FS25_DynamicTerrainDegradation.zip). Put the ZIP in `Documents\My Games\FarmingSimulator2025\mods` without extracting it.
3. For multiplayer, install the same ZIP on the host and each player's PC.
4. Enable **Dynamic Terrain Degradation** when you load the farm.

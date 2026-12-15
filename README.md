# Quest Flowchart (for Questie)

An unofficial companion addon for **Questie** that renders visual, branching quest-chain flowcharts directly from `QuestieDB`, styled to complement Questie's *My Journey* UI.

*(Not affiliated with or endorsed by the Questie team.)*

## Features

- **Visual Branching Flowcharts**: Automatically builds quest-chain trees per zone from `QuestieDB` (`preQuestSingle` / `preQuestGroup`), showing splits, merges, and follow-up chains with orthogonal connector lines.
- **Live Quest Status**: Color-coded quest cards for **Completed** (green), **Active / In Quest Log** (gold), **Open / Available** (blue), and **Locked** (gray), showing both Quest Level (`Lv X`) and Minimum Required Level (`Req Y`).
- **Chain Progress & Status Indicators**: Left sidebar lists every chain in the zone with status markers (`!` Open, `?` In Log, checkmark Done, `-` Locked), `done/total` counts, and hover breakdowns.
- **Continent & Zone Grouping**: Uses Questie's continent/category structure (*Eastern Kingdoms*, *Kalimdor*, *Zephras Isle*, *Dungeons*, *Battlegrounds*, *Class*, *Professions*, *Events*) and auto-selects your current continent and zone on open.
- **Search & Filters**: Real-time chain/quest search box, **Hide Done** toggle, and **My Faction** toggle.
- **Waypoints**: Hover any quest card for prerequisites and starter details (NPC, world object, or item drop source); click to drop a native map waypoint (`C_Map.SetUserWaypoint`).
- **Questie Integration**: Adds a **Flowchart** button inside Questie's *My Journey* window (which swaps cleanly with a **My Journey** button back).
- **Resizable & Scrollable**: Drag the bottom-right corner to resize (saved in `QuestieFlowchartDB`), with vertical and horizontal scrollbars (`Shift + MouseWheel` scrolls horizontally).

## Requirements

- **Questie**
- **QuestieDB**

## Usage

- Click the **Flowchart** button in Questie's **My Journey** window, or
- Type `/qflow` or `/questieflowchart` in chat.

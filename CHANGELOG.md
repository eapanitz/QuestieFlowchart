# Changelog

## v1.1.0
- Integrated into Questie's new Journey window as a right-side tab (`Quest Flowchart`) instead of a separate popup window.
- Adopted Questie's new Journey UI layout and styling (44px header bar, `Options_HorizontalDivider`, `JourneyPanes` two-pane containers with draggable splitter, and `Options_List_Active`/`Hover` row highlights).
- Defaulted the left **Quest Chains** panel to 30% width (still adjustable via the center divider).
- Updated `/qflow` and `/questieflowchart` to open the Journey window directly on the Flowchart tab.

## v1.0.0
- Initial release.
- Automatic quest-chain DAG layout with orthogonal connector lines and color-coded quest status (`Completed`, `Active`, `Open`, `Locked`).
- Continent/category & zone dropdowns synced with Questie's *My Journey* data, with automatic detection of the player's current continent and zone.
- Left-panel chain list with `!` / `?` / Done / Locked indicators, hover breakdown tooltips, and real-time search box.
- Quest level (`Lv X`) and minimum required level (`Req Y`) displayed on cards.
- NPC, world object, and item-drop quest starter detection with click-to-waypoint support.
- Resizable window with saved dimensions, horizontal/vertical scrollbars, and `My Journey` ↔ `Flowchart` window toggle.

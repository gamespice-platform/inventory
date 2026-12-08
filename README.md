[![Inventory - GameSpice addon](https://raw.githubusercontent.com/gamespice-platform/inventory/main/docs/banner.png)](https://moddingcommunity.com/a/40-gs-inventory)

An inventory that a server can check: grids, stacks, weight, equipment slots and bags inside bags. Every change is an operation the server can accept or refuse one at a time.

A [GameSpice](https://gamespice.net) addon, MIT licensed, built with Claude Code, with a headless suite in `examples/inventory_selftest.tscn`. It is used for real: the games in [Zee's Games](https://zeesgames.com) are built on the GameSpice addons and run on live servers.

## Install

Copy `addons/gs_inventory/` and [GameSpice Core](https://github.com/gamespice-platform/core)'s `addons/gs_core/` into your project and enable gs-inventory in **Project > Project Settings > Plugins**. gs-core is the only dependency. gs-loadout and gs-ui are optional and are reached by name at runtime.

## Use

```gdscript
inv.apply(GSInvOp.move(&"backpack", uid, &"belt", Vector2i(0, 0)))
```

A client sends an op and the server answers yes or no. Sending state instead would make the server guess what the player did by comparing two documents, and "the rifle moved" looks the same as "the rifle vanished and an identical one appeared". Ops also give you undo, refusing one move out of ten without the other nine snapping back, and prediction.

### Prediction on a client

A manager with `authoritative = false` remembers the ops it applied but has not heard back about.

```gdscript
inv.confirm(op_dict)                 # the server said yes
var lost := inv.rollback(op_dict)    # the server said no: undo that op, and only that op
inv.apply_authoritative(server_op)   # a change the server made: a purchase, a reward
```

- `rollback` rewinds to before that op and re-applies the later ones. Any that no longer fit are dropped and reported through `dropped`.
- `apply_authoritative` puts the server's own change underneath the pending predictions. It is never sent back and never rate limited.
- A move keeps its uid, so a client can chain a second op onto the first.
- `validate(op)` asks everything `apply` will, including room. A shop can ask before it charges.
- `unlimited_actors` exempts actors (such as the one the server grants purchases as) from `ops_per_second`.

## Settings and behaviour

| Topic | Behaviour |
| --- | --- |
| Occupancy | Derived from the entries each time (`cells_of()`, `occupied_cells()`), never stored, so it cannot disagree with the item list. |
| Moving inside a container | `fits(..., ignore_uid)` ignores the item itself, so a one-cell shift works without remove-then-place. |
| Nesting | `max_depth` (default 3, 0 = unlimited) limits bags in bags. `can_nest()` walks up from the destination, so cycles are refused before they exist. |
| Stacks | A pickup tops up existing stacks first. A partial merge moves what fits and leaves the rest. |
| Rotation | Tried at every cell, not after a full failed pass. |
| Sorting | Ties break on the id, because Godot's `sort_custom` is not stable. |
| Filtering and sorting | Done by the client. The server owns the contents. |

`GSInvPanel` is a code-built grid using Godot's own drag and drop. Its `_can_drop_data` calls `manager.validate(op)`, so the screen never accepts a move the server will refuse.

## With Loadout

`GSInvLoadoutLink` connects the two without either needing the other. `fill_from_loadout` pours a player's `GSLoadout` into a container at match start, and `publish_to_loadout` clears the slots whose items did not survive. Nothing is automatic, because whether a round's inventory is kept is a game design choice. GameSpice Loadout holds what a player owns and brought in; GameSpice Inventory holds what is in the bag right now.

## Test

```bash
godot --headless --path . --import
godot --headless --path . res://examples/inventory_selftest.tscn
```

## Used by

### Zee's Games

Zee's Games is a collection of games I made on GameSpice, for demonstration and for fun. They show what the platform can do, and they run on live servers you can join. Anybody can create games on GameSpice, and each addon is its own repository and can be used separately from the games and from the rest of GameSpice.

These games include it:

- [Playlot](https://zeesgames.com/playlot) - the player's backpack and equipment, kept in `playlot_inventory.gd`

The whole collection is at [zeesgames.com](https://zeesgames.com).

## Licence

MIT. See [LICENSE](LICENSE).

## Status: work in progress

GameSpice is large and still a big work in progress, in active development. A lot of it works, but it is not ready for general use yet. APIs, addon versions and layouts can change, so expect rough edges and breaking changes. No dates are promised.

It is also a very large codebase: 94 public repositories in this organisation, many addons and many games built on them, and about 3,500 lines of code in this repo. That size is a big part of why things take time to finish and polish.

- Works today: An inventory that a server can check: grids, stacks, weight, equipment slots and bags inside bags.
- Tested: headless suite `inventory_selftest.tscn`.
- In use: games in Zee's Games run it on live servers.
- Not ready: the API is still moving; the latest tag is `v0.1.9` and any tag can still bring breaking changes.
- Problems and plans: [issue tracker](https://github.com/gamespice-platform/inventory/issues).

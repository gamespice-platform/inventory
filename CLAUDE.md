# GameSpice Inventory

An inventory as a document a server validates, mutated only by ops it can refuse one at a time: grids and slot lists, stacks, weight, nesting, client prediction with rollback, and a drag-and-drop panel with no art.

Read the family [CLAUDE.md](../../CLAUDE.md) first; this file is only what is specific to inventories.

**The distributable is `addons/gs_inventory/`.** It requires [GameSpice Core](../gs-core) and [GameSpice Sim](../gs-sim): the ops, rewinds, saves and grid queries run in its Rust `inventory_runtime`, and there is no script fallback. gs-loadout is linked only so the self-test can run `GSInvLoadoutLink` against the real document; the addon never names it.

```bash
ln -s ../../gs-core/addons/gs_core addons/gs_core
ln -s ../../gs-sim/addons/gs_sim addons/gs_sim   # with its library installed
ln -s ../../gs-loadout/addons/gs_loadout addons/gs_loadout   # the self-test only
```

## Read before

| Read | Before |
| --- | --- |
| [docs/design.md](docs/design.md) | anything: why not GameSpice Loadout, ops, snapshots, prediction, identity, what is never stored, nesting, the panel, what is not here |
| [docs/history.md](docs/history.md) | the bugs a real wire found, and the suite's own false alarms |

## Layout

| Path | What |
| --- | --- |
| `core/gs_inv_item.gd` | `GSInvItem`: what a thing is. A document with a translation key, not a name |
| `core/gs_inv_catalogue.gd` | `GSInvCatalogue`: items and container shapes. Validates with no icons and no meshes |
| `core/gs_inv_container.gd` | `GSInvContainer`: a grid or a list of slots (only the geometry differs) |
| `core/gs_inv_doc.gd` | `GSInvDoc`: several containers, the parent links, the depth bound and the cycle test |
| `core/gs_inv_op.gd` | `GSInvOp`: one mutation. The wire format, the undo record and the refusal unit |
| `core/gs_inv_query.gd` | `GSInvQuery`: filtering and sorting, locally |
| `core/gs_inv_loadout_link.gd` | `GSInvLoadoutLink`: the only file that knows GameSpice Loadout exists |
| `runtime/gs_inv_manager.gd` | `GSInvManager`: validates, applies, snapshots, predicts, rolls back, lands a server's op underneath the predictions |
| `runtime/gs_inv_panel.gd` | `GSInvPanel`: a grid with native drag-and-drop; asks `validate` before a cell lights up |
| `examples/inventory_selftest.tscn` | the suite; the GameSpice Loadout section needs GameSpice Loadout linked |

Paths under `core/` and `runtime/` are in `addons/gs_inventory/`.

## Running and testing

The family's two steps ([family CLAUDE.md](../../CLAUDE.md#validating-anything)), then `timeout 180 godot --headless --path . res://examples/inventory_selftest.tscn`. The checks that matter are the refusals (a move that does not fit, a bag inside itself, a split that is really a move, a weight cap, a rollback that does not duplicate): each is a real exploit in some shipped game, and none is visible in a screenshot.

## Rules that bite

- Every mutation is a `GSInvOp`; never "set the inventory to this". A predicting client keeps its ops in `_pending`. [design](docs/design.md#every-mutation-is-an-op)
- Rollback restores a snapshot, never an inverse; history is capped at `KEPT` (64, `history.rs`), and a rewind past it WARNs and needs the server's whole document. [design](docs/design.md#rollback-restores-a-snapshot-not-an-inverse)
- `rollback(A)` re-applies what came after A; what no longer applies comes back through `dropped`. Rewinds use `reapply` (gs-sim `inventory_runtime/history.rs`), never `apply`. [design](docs/design.md#rollback-restores-a-snapshot-not-an-inverse)
- A server's op on a predicting manager goes through `apply_authoritative`, never `apply` (which sends it back up). [design](docs/design.md#a-servers-op-lands-underneath-the-predictions)
- Search history by identity (`position` in `history.rs`), never by content; a MOVE keeps its uid. [design](docs/design.md#identity-survives-the-wire)
- Occupancy is computed, never stored; a container's shape comes from the catalogue on `adopt`, never from the save. [design](docs/design.md#two-derived-things-that-must-never-be-stored)
- `validate` (`ops.rs`) must ask what the add in `perform.rs` will do; a full bag is `CODE_QUOTA`. [design](docs/design.md#validation-asks-what-applying-will-do)
- Moving within a container passes `ignore_uid`; never remove-then-place. [design](docs/design.md#ignore_uid-is-not-an-optimisation)
- `can_nest()` runs before every move, walking up; `remove_subtree` (`perform.rs`) collects before erasing. [design](docs/design.md#nesting-bounded-and-cycles-refused-before-they-exist)
- `actor` comes from the receiver, never the wire; `to_dictionary()` leaves it out. The rate limit is per actor, with `unlimited_actors` for the server's own. [design](docs/design.md#smaller-decisions)
- Items carry a `name_key` and an icon path, never a name or a `Texture2D`. Sorts break ties on the id. [design](docs/design.md#smaller-decisions)
- `GSInvPanel._can_drop_data` asks `manager.validate(op)`; never give the panel its own idea of what fits. [design](docs/design.md#the-panel)
- `GSInvLoadoutLink` takes one player's `GSLoadout` (from `active_for`), not the manager, and only removes. [design](docs/design.md#the-link-takes-one-players-dotloadout-not-the-dotloadoutmanager)

Deliberately not here: a themed panel, crafting, equipment stats, a transport. [design](docs/design.md#deliberately-not-here)

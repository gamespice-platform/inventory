class_name GSInvContainer
extends RefCounted

## One place things go: a grid of cells, or a list of slots.
##
## Both shapes in one class rather than two, because everything that is interesting —
## weight, capacity, stacking, what a slot accepts, the placement test — is the same for
## both, and only the geometry differs. Two classes would be two copies of the
## interesting half.
##
## [b]The occupancy map is derived, never stored.[/b] Two representations of one fact is
## the bug this family has shipped most often in its own shape: GameSpice Props used one list
## for ownership and undo, so trimming the undo depth removed props from their owner's
## account, and a player could hold any number of props for free. A grid whose cell map
## and whose item list can disagree is the same bug with a nicer interface.

enum Shape { GRID, SLOTS }

## What is in it. uid -> [code]{item, count, cell, rotated, state}[/code].
##
## Keyed by a per-entry uid rather than by a position, because a move is then a change of
## one field instead of a delete and an insert — which matters when a server is refusing
## one move out of a batch.
var entries: Dictionary = {}

var id: StringName = &""
var shape: Shape = Shape.GRID
var width: int = 1
var height: int = 1
var slots: int = 1

## Kilograms, or whatever the game counts. Zero is no limit.
var weight_cap: float = 0.0

## Tags this container accepts. Empty accepts anything.
var accepts: Array[StringName] = []

var _next_uid: int = 1


static func from_definition(p_id: StringName, d: Dictionary) -> GSInvContainer:
	return GSSimInventory.define(p_id, d)


func capacity() -> int:
	return slots if shape == Shape.SLOTS else width * height


# --- Occupancy --------------------------------------------------------------

## The cells an entry covers. Derived from the entry, never stored beside it.
func cells_of(entry: Dictionary, catalogue: GSInvCatalogue) -> Array[Vector2i]:
	return GSSimInventory.cells_of(self, entry, catalogue)


## Every occupied cell, derived from the entries.
func occupied_cells(catalogue: GSInvCatalogue, ignore_uid: int = 0) -> Dictionary:
	return GSSimInventory.occupied_cells(self, catalogue, ignore_uid)


## The first place [param item] fits, trying rotation when it is allowed.
##
## Row-major, left to right, top to bottom, and rotation tried second at each cell rather
## than after a whole failed pass. Both are deliberate: it is what a player expects
## ("it went to the first empty space"), and it is deterministic, which means a server and
## a client that both auto-place agree without exchanging anything.
func first_fit(item: GSInvItem, catalogue: GSInvCatalogue) -> Dictionary:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	return GSSimInventory.first_fit(self, item, catalogue)


# --- Weight -----------------------------------------------------------------

## Total weight, including everything nested inside.
##
## Recursive on purpose and bounded by the schema's depth, because the alternative — a
## bag whose weight does not count what is in it — is the exploit every game with nested
## containers has shipped at least once.
func total_weight(catalogue: GSInvCatalogue, doc: Object = null) -> float:
	return GSSimInventory.total_weight(self, catalogue, doc)


# --- Entries ----------------------------------------------------------------

func entry_at(cell: Vector2i, catalogue: GSInvCatalogue) -> int:
	return GSSimInventory.entry_at(self, cell, catalogue)


func count_of(item_id: StringName) -> int:
	return GSSimInventory.count_in_bag(self, item_id)


func is_empty() -> bool:
	return entries.is_empty()


func describe_lines(catalogue: GSInvCatalogue) -> PackedStringArray:
	var out := PackedStringArray()
	var where := "%dx%d" % [width, height] if shape == Shape.GRID else "%d slots" % slots
	out.append("%s (%s) %d entries, %.2f kg%s" % [
		id,
		where,
		entries.size(),
		total_weight(catalogue),
		" of %.2f" % weight_cap if weight_cap > 0.0 else "",
	])
	for uid in entries.keys():
		var e: Dictionary = entries[uid]
		var cell: Vector2i = e.get("cell", Vector2i.ZERO)
		out.append("  #%-4d %-20s x%-4d @%d,%d%s" % [
			uid,
			str(e.get("item", "")),
			int(e.get("count", 1)),
			cell.x,
			cell.y,
			" rotated" if bool(e.get("rotated", false)) else "",
		])
	return out

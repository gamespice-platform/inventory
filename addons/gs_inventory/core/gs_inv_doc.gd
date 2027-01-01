class_name GSInvDoc
extends RefCounted

## A whole inventory: several containers, some of them inside items in the others.
##
## [b]Nesting is bounded and cycles are refused, and both are load-bearing.[/b] A bag put
## inside itself is an infinite loop in every traversal — weight, save, draw, search — and
## the symptom is a hang rather than a wrong number. A bag inside a bag inside a bag with
## no limit is a save file whose size is a player's patience, and a server that has to walk
## it on every validation.
##
## [method can_nest] answers both questions in one pass, and it is called before the move
## rather than after: a cycle that has been created cannot be detected by anything that has
## to traverse the structure to look for it.

# No log channel: a value object. can_nest() and adopt() return a GSResult, and
# GSInvManager -- which knows the player and the op -- logs the refusal at DEBUG.

## container id -> [GSInvContainer].
var containers: Dictionary = {}

## The container id a child container hangs off, and which entry holds it.
## child id -> [code]{parent: StringName, uid: int}[/code].
var parents: Dictionary = {}

## How deep a container may be. Depth 0 is the root. Default 3, 0 = unlimited (cycles are still refused).
var max_depth: int = 3

var _next_child := 1


func add_container(c: GSInvContainer) -> void:
	containers[c.id] = c


func get_container(id: StringName) -> GSInvContainer:
	return containers.get(id)


func has_container(id: StringName) -> bool:
	return containers.has(id)


func depth_of(id: StringName) -> int:
	return GSSimInventory.depth_of(self, id)


## Whether [param child] may be put inside [param into]. The cycle and depth test.
##
## Called before the move. A cycle that has already been created cannot be found by
## anything that traverses the structure looking for one — that traversal is the hang.
func can_nest(child: StringName, into: StringName) -> GSResult:
	return GSSimInventory.can_nest(self, child, into)


## The weight of a container and everything under it.
func weight_of(id: StringName) -> float:
	return GSSimInventory.weight_of(self, id)


## Set by the manager so [method weight_of] can be called recursively from a container.
var _catalogue: GSInvCatalogue = null


## Every container, root first, then the ones inside it.
func ordered_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in containers.keys():
		if not parents.has(id):
			out.append(id)
	var i := 0
	while i < out.size():
		var here: StringName = out[i]
		for id in containers.keys():
			if parents.has(id) and StringName(str(parents[id].get("parent", ""))) == here:
				if not out.has(id):
					out.append(id)
		i += 1
	return out


## How many of [param item_id] the whole document holds.
func count_of(item_id: StringName) -> int:
	return GSSimInventory.count_in_doc(self, item_id)


func to_dictionary() -> Dictionary:
	return GSSimInventory.save_doc(self)


func adopt(d: Dictionary, catalogue: GSInvCatalogue) -> GSResult:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	return GSSimInventory.load_doc(self, d, catalogue)


func describe_lines(catalogue: GSInvCatalogue) -> PackedStringArray:
	var out := PackedStringArray()
	out.append("inventory: %d containers, depth limit %s" % [containers.size(), str(max_depth) if max_depth > 0 else "none"])
	for id in ordered_ids():
		var prefix := "  " + "  ".repeat(depth_of(id))
		for line in (containers[id] as GSInvContainer).describe_lines(catalogue):
			out.append(prefix + line)
	return out

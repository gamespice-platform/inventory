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


## Creates a container for an item that is one, and records who holds it.
func open_container(
	parent_id: StringName, uid: int, definition: Dictionary, catalogue: GSInvCatalogue
) -> GSResult:
	var depth := depth_of(parent_id) + 1
	if max_depth > 0 and depth > max_depth:
		return GSResult.fail(
			GSError.CODE_FORBIDDEN,
			"a container %d deep, and %d is the limit" % [depth, max_depth],
			"unbounded nesting is a save file whose size is the player's patience"
		)
	var child_id := StringName("%s#%d" % [parent_id, _next_child])
	_next_child += 1
	var c := GSInvContainer.from_definition(child_id, definition)
	add_container(c)
	parents[child_id] = {"parent": parent_id, "uid": uid}
	var entry: Dictionary = (containers[parent_id] as GSInvContainer).entries.get(uid, {})
	entry["child"] = String(child_id)
	if catalogue != null:
		pass
	return GSResult.success(child_id)


func depth_of(id: StringName) -> int:
	var depth := 0
	var at := id
	while parents.has(at) and depth <= parents.size():
		at = _parent_of(at)
		depth += 1
	return depth


func _parent_of(id: StringName) -> StringName:
	if not parents.has(id):
		return &""
	return parents[id]["parent"]


## Whether [param id] is [param holder], or is somewhere inside it.
func is_within(id: StringName, holder: StringName) -> bool:
	var at := id
	var steps := 0
	while at != holder and parents.has(at) and steps <= parents.size():
		at = _parent_of(at)
		steps += 1
	return at == holder


## How many levels of container are inside [param id]. 0 for a bag with no bags in it.
func height_of(id: StringName) -> int:
	var deepest := 0
	for other: StringName in parents:
		var at := other
		var up := 0
		while at != id and parents.has(at) and up <= parents.size():
			at = _parent_of(at)
			up += 1
		if at == id:
			deepest = maxi(deepest, up)
	return deepest


## The first container that [param added] more weight in [param into] would overload, walking
## up through every bag holding it, or [code]&""[/code]. [param from] is where the weight is
## now: a bag that already holds it does not gain any.
func overloaded_by(added: float, into: StringName, from: StringName = &"") -> StringName:
	var at := into
	var steps := 0
	while containers.has(at) and not is_within(from, at) and steps <= parents.size():
		if not (containers[at] as GSInvContainer).within_weight(added, _catalogue, self):
			return at
		at = _parent_of(at)
		steps += 1
	return &""


## Whether [param child] may be put inside [param into]. The cycle and depth test.
##
## Called before the move. A cycle that has already been created cannot be found by
## anything that traverses the structure looking for one — that traversal is the hang.
func can_nest(child: StringName, into: StringName) -> GSResult:
	if child == into:
		return GSResult.fail(
			GSError.CODE_FORBIDDEN, "a container cannot be put inside itself"
		)
	# Walk up from the destination. If the child is anywhere above it, putting the child
	# in would close the loop.
	var at := into
	var guard := 0
	while parents.has(at) and guard <= parents.size():
		if at == child:
			return GSResult.fail(
				GSError.CODE_FORBIDDEN,
				"'%s' is already inside '%s'" % [into, child],
				"putting it in would make a loop, and every traversal of a loop is a hang"
			)
		at = _parent_of(at)
		guard += 1
	# The bags inside the moved one go down with it.
	var deepest := depth_of(into) + 1 + (height_of(child) if max_depth > 0 else 0)
	if max_depth > 0 and deepest > max_depth:
		return GSResult.fail(
			GSError.CODE_FORBIDDEN, "that would be %d containers deep" % deepest
		)
	return GSResult.success(null)


## The weight of a container and everything under it.
func weight_of(id: StringName) -> float:
	var c: GSInvContainer = containers.get(id)
	return 0.0 if c == null else c.total_weight(_catalogue, self)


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
	var n := 0
	for id in containers.keys():
		n += (containers[id] as GSInvContainer).count_of(item_id)
	return n


func to_dictionary() -> Dictionary:
	var out := {}
	for id in containers.keys():
		out[String(id)] = (containers[id] as GSInvContainer).to_dictionary()
	var parent_map := {}
	for id in parents.keys():
		parent_map[String(id)] = {
			"parent": str(parents[id].get("parent", "")),
			"uid": int(parents[id].get("uid", 0)),
		}
	return {
		"containers": out,
		"parents": parent_map,
		"max_depth": max_depth,
		"next_child": _next_child,
	}


func adopt(d: Dictionary, catalogue: GSInvCatalogue) -> GSResult:
	if int(d.get("max_depth", 3)) < 0:
		return GSResult.fail(
			GSError.CODE_INVALID, "max_depth %d is negative" % int(d.get("max_depth", 3)),
			"use 0 for unlimited"
		)
	containers.clear()
	parents.clear()
	_catalogue = catalogue
	max_depth = int(d.get("max_depth", 3))
	_next_child = int(d.get("next_child", 1))

	var raw: Dictionary = d.get("containers", {})
	var links: Dictionary = d.get("parents", {})
	for key in raw.keys():
		var cd: Dictionary = raw[key]
		var c := GSInvContainer.new()
		c.id = StringName(str(key))
		c.shape = (
			GSInvContainer.Shape.SLOTS
			if str(cd.get("shape", "grid")) == "slots"
			else GSInvContainer.Shape.GRID
		)
		# The shape's numbers come back from the catalogue rather than from the document.
		# A stored width is a stored copy of a declaration, and the two go out of step the
		# first time somebody makes a backpack bigger -- with every old save silently
		# keeping the old size and nothing saying so.
		var def := _load_definition(StringName(str(key)), d, catalogue)
		if not def.is_empty():
			var fresh := GSInvContainer.from_definition(StringName(str(key)), def)
			c.width = fresh.width
			c.height = fresh.height
			c.slots = fresh.slots
			c.weight_cap = fresh.weight_cap
			c.accepts = fresh.accepts
			c.shape = fresh.shape
		c.adopt(cd)
		containers[c.id] = c

	for key in links.keys():
		parents[StringName(str(key))] = {
			"parent": StringName(str(links[key].get("parent", ""))),
			"uid": int(links[key].get("uid", 0)),
		}
	return GSResult.success(null)


## The declaration a saved container came from. A nested one is `<parent>#<n>`, which names
## the bag it is IN: its own size is that of the item holding it, found through the parent.
func _load_definition(id: StringName, d: Dictionary, catalogue: GSInvCatalogue) -> Dictionary:  # perf-lint: allow untyped_array save JSON
	var link: Dictionary = d.get("parents", {}).get(String(id), {})  # perf-lint: allow untyped_array save JSON
	var holder: Dictionary = d.get("containers", {}).get(str(link.get("parent", "")), {})  # perf-lint: allow untyped_array save JSON
	var uid := str(int(link.get("uid", 0)))
	var entry: Dictionary = holder.get("entries", {}).get(uid, {})  # perf-lint: allow untyped_array save JSON
	var item := catalogue.find(StringName(str(entry.get("item", ""))))
	if item != null and item.kind == GSInvItem.Kind.CONTAINER:
		return catalogue.container(item.container_id)
	return catalogue.container(_definition_id_of(id))


func _definition_id_of(id: StringName) -> StringName:
	var s := String(id)
	var cut := s.find("#")
	return StringName(s if cut < 0 else s.substr(0, cut))


func describe_lines(catalogue: GSInvCatalogue) -> PackedStringArray:
	var out := PackedStringArray()
	out.append("inventory: %d containers, depth limit %s" % [containers.size(), str(max_depth) if max_depth > 0 else "none"])
	for id in ordered_ids():
		var prefix := "  " + "  ".repeat(depth_of(id))
		for line in (containers[id] as GSInvContainer).describe_lines(catalogue):
			out.append(prefix + line)
	return out

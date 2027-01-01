class_name GSInvManager
extends Node

## The node a game holds. Ops in, a yes or a no out.
##
## [codeblock]
## var inv := GSInvManager.new()
## inv.catalogue = my_catalogue
## add_child(inv)
## inv.setup([&"backpack", &"belt"])
##
## inv.apply(GSInvOp.add(&"rifle_ammo", 60, &"backpack"))
## inv.apply(GSInvOp.move(&"backpack", uid, &"belt", Vector2i(0, 0)))
## [/codeblock]
##
## [b]It is server-authoritative by construction, because there is nothing else it could
## be.[/b] `authoritative` decides whether an op is applied or merely predicted, and a
## client that predicts keeps the op so it can be rolled back. The server never receives
## state — only ops — because a diff between two documents cannot tell "this rifle moved"
## from "this rifle was destroyed and an identical one appeared", and one of those is a
## duplication exploit.

const SERVICE := &"gs_inventory"
const CHANNEL := "inventory"

## An op was applied. The only signal a view needs.
signal applied(op: GSInvOp, res: GSResult)

## An op was refused, with the reason.
signal refused(op: GSInvOp, res: GSResult)

## The whole document was replaced — loaded, or corrected by a server.
signal reloaded()

## A predicted op no longer applies after a correction — a rollback of something before it,
## or an authoritative op landing underneath it — and has been taken out of the pending list.
##
## The server will refuse it too, since it is being decided against the same state. A client
## that keeps its own record of what is in flight must stop expecting a yes for it, and must
## not roll it back when the no arrives: it is no longer applied, and a rollback of an op that
## is not there restores the wrong snapshot.
signal dropped(op: GSInvOp, res: GSResult)

@export var catalogue: GSInvCatalogue = null

## Whether this instance decides, or predicts and waits.
##
## A client sets it false, applies locally, sends the op, and rolls back on a refusal.
## [b]A client that applies an op and does NOT keep it cannot roll back[/b], which is the
## shape of the reconciliation bug this family has hit three times — the correction is
## measured against a state that has already been corrected.
@export var authoritative: bool = true

## How deep containers may nest. Default 3, 0 = unlimited; negative is refused when the inventory is set up.
@export_range(0, 16, 1, "or_greater") var max_depth: int = 3

## The most ops one actor may apply per second. Zero is unlimited.
##
## An inventory is the cheapest denial of service a client has: a move is a validation, a
## weight sum and a redraw, and a client can send them as fast as it likes.
@export_range(0, 1000, 1) var ops_per_second: int = 30

## Actors [member ops_per_second] never applies to. Empty by default, so every actor is limited.
##
## [b]For the authority's own changes.[/b] A server applying a purchase, a reward or an admin's
## give as its own actor otherwise spends a bucket meant for what a CLIENT sends — thirty
## things given in one tick and the thirty-first is "too many inventory operations" (measured
## in game-playlot). A separate actor alone only moves that cap onto the server. The limit is
## about who can flood, and the server cannot flood itself.
@export var unlimited_actors: Array[StringName] = []

@export var register_as_service: bool = true

## Where an op goes when this instance is not the authority.
## [code](op: Dictionary) -> void[/code]
var send_fn: Callable = Callable()

## Asked before any op is applied. [code](op, doc) -> bool[/code]. Optional.
##
## The game's own rule — a quest item that cannot be dropped, a container that is locked
## while a fight is on. Separate from the schema because it is about the situation rather
## than about the shape.
var may_apply: Callable = Callable()

var doc: GSInvDoc = null

var _limiter: GSRateLimiter = null
var _history: Array[Dictionary] = []
var _pending: Array[GSInvOp] = []


func setup(root_containers: Array = []) -> GSResult:
	if catalogue == null:
		return GSResult.fail(GSError.CODE_INVALID, "an inventory with no catalogue")
	var res := catalogue.validate()
	if not res.ok:
		return res.wrap("inventory catalogue")

	if max_depth < 0:
		return GSResult.fail(GSError.CODE_INVALID, "max_depth %d is negative" % max_depth, "use 0 for unlimited")
	doc = GSInvDoc.new()
	doc.max_depth = max_depth
	doc._catalogue = catalogue

	for id in root_containers:
		var key := StringName(str(id))
		var def := catalogue.container(key)
		if def.is_empty():
			return GSResult.fail(
				GSError.CODE_INVALID, "container '%s' is not declared" % key
			)
		doc.add_container(GSInvContainer.from_definition(key, def))

	if ops_per_second > 0:
		_limiter = GSRateLimiter.new(float(ops_per_second), float(ops_per_second))

	if register_as_service:
		GSRegistry.register(SERVICE, self)

	GSLog.info(
		CHANNEL,
		"inventory ready",
		{
			"containers": doc.containers.size(),
			"items": catalogue.items.size(),
			"authoritative": authoritative,
			"rate": ops_per_second,
		}
	)
	return GSResult.success(null)


func _exit_tree() -> void:
	if register_as_service:
		GSRegistry.unregister_instance(SERVICE, self)


# --- Applying ---------------------------------------------------------------

## Validates and applies an op. The only way anything changes.
func apply(op: GSInvOp, actor: StringName = &"local") -> GSResult:
	return GSSimInventory.apply(self, op, actor)


## Applies an op the authority has already decided, without sending it anywhere.
##
## [b]What a predicting client does with a change the SERVER made[/b] — a purchase, a reward,
## an admin's give. [method apply] cannot be used for it: on a predicting manager it keeps the
## op as the client's own and calls [member send_fn], so the server's ADD would go straight
## back up as the client's ADD and be refused.
##
## [b]It lands underneath the predictions, not on top of them.[/b] Acks come back in order, so
## anything this client has predicted and not heard about is something the server has not yet
## processed — the server applied THIS op first. So the document is rewound to before the
## oldest pending op, everything the server has already decided is re-applied in the order it
## arrived, then this op, then the pending ops in the order they were predicted. That matters
## for an ADD most: it is placed by first-fit, and first-fit on the client's predicted layout
## is not where the server put it. A pending op that no longer applies is taken out and
## reported through [signal dropped].
##
## Never rate-limited and never put to [member may_apply]: the authority has already decided,
## and a copy that refuses the authority's decision is a copy that is now wrong. It is still
## validated, because the document must stay a document; a refusal here means this copy has
## diverged from the server's, and the answer is the server's whole document.
##
## On an authoritative manager it is [method apply] without the limit or the veto — for the
## authority's own changes, where the caller is the one deciding.
func apply_authoritative(op: GSInvOp, actor: StringName = &"server") -> GSResult:
	return GSSimInventory.apply_authoritative(self, op, actor)


## Checks an op without applying it. What a view greys a slot out with.
func validate(op: GSInvOp) -> GSResult:
	return GSSimInventory.validate(self, op)


# --- Prediction -------------------------------------------------------------

## A server refused an op this client already applied. Roll it back — and only it.
##
## Returns the dictionaries of the later ops that no longer apply without it, which have also
## been taken out of the pending list and reported through [signal dropped]. Empty when
## everything after it still applies, which is the usual case.
##
## [b]Only that op.[/b] It used to restore the snapshot from before the op and cut the history
## there, which undid every op predicted AFTER it too while leaving them in the pending list:
## a move the server was about to accept vanished from the client's bag and nothing put it
## back. Now the document is rewound and everything after it is re-applied without it — what
## the server has already decided first, in the order it arrived, then the pending ops in the
## order they were predicted, which is the order the server will see them in.
##
## The whole document, from the snapshot taken before the op. Not an inverse: an op that was
## refused after a partial application is exactly the case an inverse cannot describe, and
## inventing one is how a rollback becomes a duplication.
##
## Matched against the OLDEST pending op with the same dictionary, because answers arrive in
## order. On a predicting manager an op that is not pending is left alone: it was confirmed,
## or it was already dropped, and a content match in the history would find an identical op
## the server ACCEPTED and undo that instead. On an authoritative manager, which has no
## pending list, the newest match in the history is undone — what this has always done there.
func rollback(op_dict: Dictionary) -> Array[Dictionary]:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	return GSSimInventory.rollback(self, op_dict)


func confirm(op_dict: Dictionary) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	GSSimInventory.confirm(self, op_dict)


func pending_count() -> int:
	return _pending.size()


# --- Saving -----------------------------------------------------------------

func to_dictionary() -> Dictionary:
	return doc.to_dictionary()


func adopt(d: Dictionary) -> GSResult:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	return GSSimInventory.adopt(self, d)


func describe() -> Dictionary:
	return {
		"containers": doc.containers.size() if doc != null else 0,
		"authoritative": authoritative,
		"pending": _pending.size(),
	}


func describe_lines() -> PackedStringArray:
	var out := PackedStringArray()
	out.append("gs-inventory %s" % ("authoritative" if authoritative else "predicting"))
	if not _pending.is_empty():
		out.append("  %d ops awaiting an answer" % _pending.size())
	if doc != null:
		out.append_array(doc.describe_lines(catalogue))
	return out

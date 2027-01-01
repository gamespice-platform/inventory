extends RefCounted

## GameSpice Inventory's API level. The rule for bumping it is on [GSAddonApi].
##
## LEVEL rises for anything new a game could call; OLDEST rises to LEVEL when a callable
## is removed or changes meaning.

# 1: everything before this file existed.
# 2: Gone with the move into GameSpice Sim (needs 1129): GSInvContainer.fits, within_weight, add_entry, add_entry_keeping,
#    remove_entry, to_dictionary, adopt and room_for_add, GSInvDoc.open_container, is_within, height_of and
#    overloaded_by, GSInvItem.fits_slot_tag.
const LEVEL := 2
const OLDEST := 2

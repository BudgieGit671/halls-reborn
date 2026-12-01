extends Marker2D
# Attach to markers under ContainerSlots that need special rules.

# Nodes deleted when a container spawns on this marker (e.g. a painting's marker).
# Paths are relative to THIS marker.
@export var replaces: Array[NodePath] = []

# This marker is ignored in rooms before this number.
@export var min_room: int = 0
enum Allowed { BOTH, CLOSET_ONLY, CONTAINER_ONLY }
@export var allowed: Allowed = Allowed.BOTH

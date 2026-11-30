class_name PromptUtil

# Moves a prompt Sprite2D into the shared PromptLayer, keeping its world position
static func lift(prompt: Node2D, host: Node2D) -> void:
	var layer = host.get_tree().get_first_node_in_group("prompt_layer")
	if layer == null or prompt.get_parent() == layer:
		return
	var xf: Transform2D = prompt.get_global_transform()
	prompt.get_parent().remove_child(prompt)
	layer.add_child(prompt)
	prompt.position = xf.origin
	prompt.scale = xf.get_scale()
	prompt.rotation = xf.get_rotation()
	host.tree_exiting.connect(prompt.queue_free)

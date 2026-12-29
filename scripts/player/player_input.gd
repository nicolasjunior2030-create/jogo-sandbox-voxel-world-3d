class_name PlayerInput
extends RefCounted
## Unified input state, filled by keyboard/mouse/gamepad handlers and by the
## on-screen mobile controls.

var move := Vector2.ZERO        # x = strafe right, y = forward
var look := Vector2.ZERO        # accumulated look delta (degrees) for this frame
var jump := false
var sneak := false
var sprint := false
var attack := false             # held
var attack_pressed := false     # edge
var use := false                # held
var use_pressed := false        # edge
var fly_up := false
var fly_down := false
var fly_toggle_request := false


func consume_edges() -> void:
	attack_pressed = false
	use_pressed = false
	fly_toggle_request = false
	look = Vector2.ZERO

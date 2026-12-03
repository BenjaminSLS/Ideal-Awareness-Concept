class_name PlayerInput
extends RefCounted
## WASD -> vehicle inputs. W/S = throttle/brake-reverse, A/D = steer left/right.

func update(v: Vehicle, _dt: float) -> void:
	v.axis = float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))
	v.steer_input = float(Input.is_physical_key_pressed(KEY_A)) - float(Input.is_physical_key_pressed(KEY_D))

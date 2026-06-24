package main

import "core:math"
import "core:math/linalg"
import rl "vendor:raylib"

Camera_Mode :: enum {
	Free,
	Top_Down,
	Orbit,
}

Camera_Controller :: struct {
	cam:             rl.Camera3D,
	tracked_entity:  Entity, // NO_PARENT => not tracking anyting
	tracking_offset: [3]f32,
	mode:            Camera_Mode,

	// orbit mode state
	orbit_azimuth:   f32,
	orbit_elevation: f32,
	orbit_distance:  f32,
	orbit_target:    [3]f32,
}

ORBIT_ELEVATION_MIN :: f32(0.05) // just above the horizon
ORBIT_ELEVATION_MAX :: f32(1.55) // just below straight up
ORBIT_DISTANCE_MIN :: f32(2.0)
ORBIT_DISTANCE_MAX :: f32(500.0)
ORBIT_SENSITIVITY :: f32(0.006)
ORBIT_SCROLL_SPEED :: f32(0.08)

camera_controller_make :: proc() -> Camera_Controller {
	return {
		cam = {
			position = {0, 20, 20},
			target = {0, 0, 0},
			up = {0, 1, 0},
			fovy = 45,
			projection = .PERSPECTIVE,
		},
		tracked_entity = NO_PARENT,
	}
}

camera_set_mode :: proc(cc: ^Camera_Controller, mode: Camera_Mode, w: ^World) {
	cc.mode = mode
	switch cc.mode {
	case .Free:
		cc.cam.up = {0, 1, 0}
		cc.cam.position = {0, 20, 20}
		cc.cam.target = {0, 0, 0}
	case .Top_Down:
		cc.cam.up = {0, 0, -1} // north = -Z in top down
		cc.cam.position = {0, 100, 0}
		cc.cam.target = {0, 0, 0}
	case .Orbit:
		offset := cc.cam.position - cc.orbit_target
		cc.orbit_distance = linalg.length(offset)
		cc.orbit_elevation = math.asin(offset.y / cc.orbit_distance)
		cc.orbit_azimuth = math.atan2(offset.x, offset.z)
		cc.orbit_distance = clamp(cc.orbit_distance, ORBIT_DISTANCE_MIN, ORBIT_DISTANCE_MAX)
	}
}

camera_track :: proc(cc: ^Camera_Controller, w: ^World, e: Entity) {
	cc.tracked_entity = e
	cc.orbit_target = world_get_position(w, e)

	offset := cc.cam.position - cc.orbit_target
	dist := linalg.length(offset)
	if dist < ORBIT_DISTANCE_MIN do dist = ORBIT_DISTANCE_MIN

	cc.orbit_distance = dist
	cc.orbit_elevation = math.asin(clamp(offset.y / dist, f32(-1), f32(1)))
	cc.orbit_azimuth = math.atan2(offset.x, offset.z)

	camera_set_mode(cc, .Orbit, w)
}

camera_clear_tracking :: proc(cc: ^Camera_Controller) {
	cc.tracked_entity = NO_PARENT
	camera_set_mode(cc, .Free, nil)
}

camera_focus :: proc(cc: ^Camera_Controller, w: ^World, e: Entity) {
	target := world_get_position(w, e)
	look_dir := linalg.normalize(cc.cam.position - cc.cam.target)

	render, ok := w.renders[e].?
	distance := f32(4.0)
	if ok do distance = render.radius * 60

	cc.cam.target = target
	cc.cam.position = target + look_dir * distance
}

camera_update :: proc(cc: ^Camera_Controller, w: ^World) {
	switch cc.mode {
	case .Free:
		return // handled by raylib
	case .Top_Down:
		return // nothing to do
	case .Orbit:
		// track entity if we have one
		if cc.tracked_entity != NO_PARENT {
			target := world_get_position(w, cc.tracked_entity)
			cc.orbit_target = linalg.lerp(cc.orbit_target, target, f32(0.1))
		}

		// right mouse drag to rotate
		if rl.IsMouseButtonDown(.RIGHT) {
			delta := rl.GetMouseDelta()
			cc.orbit_azimuth -= delta.x * ORBIT_SENSITIVITY
			cc.orbit_elevation += delta.y * ORBIT_SENSITIVITY
			cc.orbit_elevation = clamp(
				cc.orbit_elevation,
				ORBIT_ELEVATION_MIN,
				ORBIT_ELEVATION_MAX,
			)
		}

		// scroll to zoom
		scroll := rl.GetMouseWheelMove()
		if scroll != 0 {
			cc.orbit_distance *= 1.0 - scroll * ORBIT_SCROLL_SPEED
			cc.orbit_distance = clamp(cc.orbit_distance, ORBIT_DISTANCE_MIN, ORBIT_DISTANCE_MAX)
		}

		// reconstruct camera position from spherical coordinates
		cos_el := math.cos(cc.orbit_elevation)
		offset := [3]f32 {
			cc.orbit_distance * cos_el * math.sin(cc.orbit_azimuth),
			cc.orbit_distance * math.sin(cc.orbit_elevation),
			cc.orbit_distance * cos_el * math.cos(cc.orbit_azimuth),
		}

		cc.cam.position = cc.orbit_target + offset
		cc.cam.target = cc.orbit_target
		cc.cam.up = {0, 1, 0}
	}
}

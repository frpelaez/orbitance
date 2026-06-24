package main

import rl "vendor:raylib"

input_camera :: proc(cc: ^Camera_Controller, w: ^World, e: ^Editor) {
	if e.active_field != .None do return

	switch cc.mode {
	case .Free:
		if !e.show_hierarchy {
			if !rl.IsCursorHidden() do rl.DisableCursor()
			rl.UpdateCamera(&cc.cam, .FREE)
		} else {
			if rl.IsCursorHidden() do rl.EnableCursor()
		}
	case .Top_Down:
		if rl.IsCursorHidden() do rl.EnableCursor()
	case .Orbit:
		if rl.IsCursorHidden() do rl.EnableCursor()
	}

	// focus
	if e.selected != NO_PARENT && rl.IsKeyPressed(.F) do camera_focus(cc, w, e.selected)

	// track and orbit
	if e.selected != NO_PARENT && rl.IsKeyPressed(.T) {
		if cc.tracked_entity == e.selected {
			camera_clear_tracking(cc)
		} else {
			camera_track(cc, w, e.selected)
		}
	}
}

input_editor :: proc(e: ^Editor, w: ^World) {
	if e.creating_entity do return
	if e.active_field == .Parent do return

	if rl.IsKeyPressed(.E) {
		e.show_hierarchy = !e.show_hierarchy

		if !e.show_hierarchy {
			e.prev_selected = e.selected
			e.selected = NO_PARENT
		} else {
			e.selected = e.prev_selected
		}
	}

	// time controls
	if rl.IsKeyPressed(.P) {
		if w.time_scale != 0 {
			e.prev_ts = w.time_scale
			w.time_scale = 0
		} else {
			w.time_scale = e.prev_ts if e.prev_ts != 0 else 1
		}
	}
}

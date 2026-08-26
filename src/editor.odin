package main

import "core:c"
import "core:fmt"
import "core:math/linalg"
import "core:mem"
import "core:strconv"
import "core:strings"
import rl "vendor:raylib"

Edit_Field :: enum {
	None,
	// name
	Name,
	// render
	Radius,
	// orbit
	Semi_Major_Axis,
	Inclination,
	Eccentricity,
	Raan,
	Arg_Of_Perigee,
	Mean_Anomaly,
	Mean_Motion,
	// parent
	Parent,
}

Editor :: struct {
	selected:           Entity,
	prev_selected:      Entity,
	show_hierarchy:     bool,
	prev_ts:            f32,

	// editing state
	active_field:       Edit_Field,
	edit_buffer:        [64]byte,
	edit_len:           int,
	edit_invalid:       bool,

	// double-click tracking
	last_clicked_field: Edit_Field,
	last_click_time:    f64,

	// entity creation
	creating_entity:    bool,
	create_buffer:      [64]u8,
	create_len:         int,
	hierarchy_end_y:    i32,
}

DOUBLE_CLICK_MARGIN :: 0.35 // seconds

editor_make :: proc() -> Editor {
	return {selected = NO_PARENT, show_hierarchy = false}
}

editor_update :: proc(e: ^Editor, w: ^World) {
	editor_update_text_input(e, w)

	mouse := rl.GetMousePosition()
	clicked := rl.IsMouseButtonPressed(.LEFT)

	if e.creating_entity {
		if rl.IsKeyPressed(.ENTER) {
			editor_confirm_create(e, w)
		}
		if rl.IsKeyPressed(.ESCAPE) {
			e.creating_entity = false
			e.create_len = 0
		}
		return
	}

	if !clicked do return

	panel_width :: i32(250)

	empty_zone := rl.Rectangle {
		0,
		f32(e.hierarchy_end_y),
		f32(panel_width),
		f32(rl.GetScreenHeight()) - f32(e.hierarchy_end_y),
	}

	if rl.CheckCollisionPointRec(mouse, empty_zone) && e.show_hierarchy {
		now := rl.GetTime()
		if (now - e.last_click_time) < DOUBLE_CLICK_MARGIN && e.last_clicked_field == .None {
			e.creating_entity = true
			e.edit_invalid = false

			default := "New Entity"
			e.create_len = len(default)
			mem.copy(&e.create_buffer[0], raw_data(default), e.create_len)
		}
		e.last_click_time = now
		e.last_clicked_field = .None
		return
	}

	y := i32(10)
	for i in 0 ..< int(w.next_entity) {
		entity := Entity(i)
		if !w.alive[entity] do continue

		t, ok := w.transforms[entity].?
		if !ok do continue
		if t.parent != NO_PARENT do continue // skip non-roots

		editor_check_selection(e, w, entity, 0, &y, mouse)
	}
}

editor_confirm_create :: proc(e: ^Editor, w: ^World) {
	name := string(e.create_buffer[:e.create_len])
	if len(name) == 0 do name = "New Entity"

	entity := world_create_entity(w)

	world_add_component(w, entity, Name_Component{name = strings.clone(name)})
	world_add_component(
		w,
		entity,
		Transform_Component {
			local_position = {0, 0, 0},
			local_rotation = linalg.QUATERNIONF32_IDENTITY,
			parent = NO_PARENT,
		},
	)

	e.selected = entity
	e.creating_entity = false
	e.create_len = 0
}

editor_check_selection :: proc(
	e: ^Editor,
	w: ^World,
	entity: Entity,
	indent: int,
	y: ^i32,
	mouse: rl.Vector2,
) {
	x := i32(10 + indent * 20)
	row := rl.Rectangle{f32(x), f32(y^), 220, 22}

	if rl.CheckCollisionPointRec(mouse, row) {
		e.selected = NO_PARENT if e.selected == entity else entity
	}

	y^ += 25

	// Recurse into children
	for i in 0 ..< int(w.next_entity) {
		child := Entity(i)
		if !w.alive[child] do continue

		t, ok := w.transforms[child].?
		if !ok do continue
		if t.parent != entity do continue

		editor_check_selection(e, w, child, indent + 1, y, mouse)
	}
}

editor_draw_hierarchy :: proc(e: ^Editor, w: ^World) {
	panel_width :: i32(250)

	rl.DrawRectangle(0, 0, panel_width, rl.GetScreenHeight(), rl.Fade(rl.DARKGRAY, 0.5))

	y := i32(10)
	for i in 0 ..< int(w.next_entity) {
		entity := Entity(i)
		if !w.alive[entity] do continue

		t, ok := w.transforms[entity].?
		if !ok do continue
		if t.parent != NO_PARENT do continue

		editor_draw_body_entry(e, w, entity, 0, &y)
	}

	e.hierarchy_end_y = y

	// draw creation input or hint
	if e.creating_entity {
		box := rl.Rectangle{4, f32(e.hierarchy_end_y) + 6, 242, 26}
		rl.DrawRectangleRec(box, rl.Fade(rl.DARKBLUE, 0.8))
		rl.DrawRectangleLinesEx(box, 1, rl.BLUE)

		buf_str := strings.clone_to_cstring(
			string(e.create_buffer[:e.create_len]),
			context.temp_allocator,
		)
		rl.DrawText(buf_str, 10, e.hierarchy_end_y + 10, 18, rl.WHITE)

		if int(rl.GetTime() * 2) % 2 == 0 {
			cursor_x := i32(10) + rl.MeasureText(buf_str, 18)
			rl.DrawText("|", cursor_x, e.hierarchy_end_y + 10, 18, rl.WHITE)
		}

		t: cstring = "[ENTER] confirm  [ESC] cancel"
		tw := rl.MeasureText(t, 12)
		rl.DrawText(
			t,
			(panel_width - tw) / 2,
			e.hierarchy_end_y + 36,
			12,
			rl.Fade(rl.RAYWHITE, 0.4),
		)
	} else if e.show_hierarchy {
		t: cstring = "double-click to add entity"
		tw := rl.MeasureText(t, 12)
		rl.DrawText(
			t,
			(panel_width - tw) / 2,
			e.hierarchy_end_y + 10,
			12,
			rl.Fade(rl.RAYWHITE, 0.2),
		)
	}
}

editor_draw_body_entry :: proc(e: ^Editor, w: ^World, entity: Entity, indent: int, y: ^i32) {
	x := i32(10 + indent * 20)
	row := rl.Rectangle{f32(x), f32(y^), f32(240 - x), 20}

	if e.selected == entity {
		rl.DrawRectangleRec(row, rl.Fade(rl.GRAY, 0.25))
	}

	// Draw name if available
	name, name_ok := w.names[entity].?
	label := name.name if name_ok else "???"
	rl.DrawText(strings.clone_to_cstring(label), x, y^, 20, rl.WHITE)

	y^ += 25

	for i in 0 ..< int(w.next_entity) {
		child := Entity(i)
		if !w.alive[child] do continue

		t, ok := w.transforms[child].?
		if !ok do continue
		if t.parent != entity do continue

		editor_draw_body_entry(e, w, child, indent + 1, y)
	}
}

editor_draw_inspector :: proc(e: ^Editor, w: ^World) {
	if e.selected == NO_PARENT do return

	panel_width :: i32(250)
	padding :: i32(10)
	line_h :: i32(22)

	mouse := rl.GetMousePosition()

	screen_width := rl.GetScreenWidth()
	panel_height := rl.GetScreenHeight()
	x := screen_width - panel_width
	y := i32(40)

	rl.DrawRectangle(x, y, panel_width, panel_height, rl.Fade(rl.DARKGRAY, 0.5))

	cursor := y + padding

	draw_label :: proc(text: cstring, px, py: i32, color: rl.Color) {
		rl.DrawText(text, px, py, 20, color)
	}

	fmt_label :: proc(format: string, args: ..any) -> cstring {
		s := fmt.aprintf(format, ..args, allocator = context.temp_allocator)
		return strings.unsafe_string_to_cstring(s)
	}

	// identity
	draw_label("Selected Body", x + padding, cursor, rl.YELLOW); cursor += line_h + 4

	if name, ok := w.names[e.selected].?; ok {
		editor_draw_field(
			e,
			w,
			.Name,
			"Name",
			strings.clone_to_cstring(name.name),
			x + padding,
			cursor,
			panel_width - padding * 2,
		); cursor += line_h
	}

	cursor += 10
	rl.DrawLine(x + 5, cursor, x + panel_width - 5, cursor, rl.DARKGRAY); cursor += 8

	// transform
	draw_label("Transform", x + padding, cursor, rl.YELLOW); cursor += line_h + 4

	world_pos := world_get_position(w, e.selected)

	draw_label(
		fmt_label("World  X: {:.2f}", world_pos.x),
		x + padding,
		cursor,
		rl.RAYWHITE,
	); cursor += line_h
	draw_label(
		fmt_label("         Y: {:.2f}", world_pos.y),
		x + padding,
		cursor,
		rl.RAYWHITE,
	); cursor += line_h
	draw_label(
		fmt_label("         Z: {:.2f}", world_pos.z),
		x + padding,
		cursor,
		rl.RAYWHITE,
	); cursor += line_h

	if t, ok := w.transforms[e.selected].?; ok {
		cursor += 6
		draw_label(
			fmt_label("Local  X: {:.2f}", t.local_position.x),
			x + padding,
			cursor,
			rl.RAYWHITE,
		); cursor += line_h
		draw_label(
			fmt_label("         Y: {:.2f}", t.local_position.y),
			x + padding,
			cursor,
			rl.RAYWHITE,
		); cursor += line_h
		draw_label(
			fmt_label("         Z: {:.2f}", t.local_position.z),
			x + padding,
			cursor,
			rl.RAYWHITE,
		); cursor += line_h
	}
	cursor += 10
	rl.DrawLine(x + 5, cursor, x + panel_width - 5, cursor, rl.DARKGRAY); cursor += 8

	// render
	draw_label("Render", x + padding, cursor, rl.YELLOW); cursor += line_h + 4

	if render, ok := w.renders[e.selected].?; ok {
		editor_draw_field(
			e,
			w,
			.Radius,
			"Radius",
			fmt_label("{:.2f}", render.radius),
			x + padding,
			cursor,
			panel_width - padding * 2,
		)
		cursor += line_h
	} else {
		if editor_draw_add_button(
			"+ Add Render",
			x + padding,
			cursor,
			panel_width - padding * 2,
			mouse,
		) {
			world_add_component(w, e.selected, default_render_component())
		}
		cursor += 30
	}

	// orbit
	cursor += 10
	rl.DrawLine(x + 5, cursor, x + panel_width - 5, cursor, rl.DARKGRAY); cursor += 8
	draw_label("Orbit", x + padding, cursor, rl.YELLOW); cursor += line_h + 4

	if orbit, ok := w.orbits[e.selected].?; ok {
		editor_draw_field(
			e,
			w,
			.Semi_Major_Axis,
			"SMA",
			fmt_label("{:.3f}", orbit.semi_major_axis),
			x + padding,
			cursor,
			panel_width - padding * 2,
		); cursor += line_h
		editor_draw_field(
			e,
			w,
			.Eccentricity,
			"Ecc",
			fmt_label("{:.4f}", orbit.eccentricity),
			x + padding,
			cursor,
			panel_width - padding * 2,
		); cursor += line_h
		editor_draw_field(
			e,
			w,
			.Inclination,
			"Inc",
			fmt_label("{:.3f}", orbit.inclination),
			x + padding,
			cursor,
			panel_width - padding * 2,
		); cursor += line_h
		editor_draw_field(
			e,
			w,
			.Raan,
			"RAAN",
			fmt_label("{:.3f}", orbit.raan),
			x + padding,
			cursor,
			panel_width - padding * 2,
		); cursor += line_h
		editor_draw_field(
			e,
			w,
			.Arg_Of_Perigee,
			"ArgPer",
			fmt_label("{:.3f}", orbit.arg_of_perigee),
			x + padding,
			cursor,
			panel_width - padding * 2,
		); cursor += line_h
		editor_draw_field(
			e,
			w,
			.Mean_Anomaly,
			"M0",
			fmt_label("{:.3f}", orbit.mean_anomaly),
			x + padding,
			cursor,
			panel_width - padding * 2,
		); cursor += line_h
		editor_draw_field(
			e,
			w,
			.Mean_Motion,
			"n",
			fmt_label("{:.4f}", orbit.mean_motion),
			x + padding,
			cursor,
			panel_width - padding * 2,
		); cursor += line_h

		cursor += 4
		rl.DrawLine(
			x + 5,
			cursor,
			x + panel_width - 5,
			cursor,
			rl.Fade(rl.DARKGRAY, 0.6),
		); cursor += 8
		draw_label(
			fmt_label("Theta:   {:.3f}", orbit.theta),
			x + padding,
			cursor,
			rl.Fade(rl.RAYWHITE, 0.5),
		)
		cursor += line_h
	} else {
		if editor_draw_add_button(
			"+ Add Orbit",
			x + padding,
			cursor,
			panel_width - padding * 2,
			mouse,
		) {
			world_add_component(w, e.selected, default_orbit_component())
		}
		cursor += 30
	}

	// trail
	cursor += 10
	rl.DrawLine(x + 5, cursor, x + panel_width - 5, cursor, rl.DARKGRAY); cursor += 8
	draw_label("Trail", x + padding, cursor, rl.YELLOW); cursor += line_h + 4

	if _, ok := w.trails[e.selected].?; ok {
		draw_label("Active", x + padding, cursor, rl.Fade(rl.GREEN, 0.8)); cursor += line_h

		// remove trail button
		if editor_draw_add_button(
			"- Remove Trail",
			x + padding,
			cursor,
			panel_width - padding * 2,
			mouse,
		) {
			w.trails[e.selected] = nil
		}
		cursor += 30
	} else {
		if editor_draw_add_button(
			"+ Add Trail",
			x + padding,
			cursor,
			panel_width - padding * 2,
			mouse,
		) {
			world_add_component(w, e.selected, Trail_Component{})
		}
		cursor += 30
	}
	cursor += 10
	rl.DrawLine(x + 5, cursor, x + panel_width - 5, cursor, rl.DARKGRAY); cursor += 8

	// parent / children
	draw_label("Parent", x + padding, cursor, rl.YELLOW); cursor += line_h + 4

	if t, ok := w.transforms[e.selected].?; ok {
		parent_name: cstring = "-"
		if t.parent != NO_PARENT {
			if pn, pok := w.names[t.parent].?; pok {
				parent_name = strings.clone_to_cstring(pn.name, context.temp_allocator)
			}
		}

		// field takes most of the width, Clear button on the right
		field_width := panel_width - padding * 2 - 60
		clear_x := x + padding + field_width + 4
		clear_w :: i32(52)

		editor_draw_field(e, w, .Parent, "Entity", parent_name, x + padding, cursor, field_width)

		// clear button only when there is a parent
		if t.parent != NO_PARENT {
			if editor_draw_add_button("Clear", clear_x, cursor, clear_w, mouse) {
				if pt, pok := &w.transforms[e.selected].?; pok {
					pt.parent = NO_PARENT
				}
			}
		}
		cursor += line_h + 4

		// show hint
		if e.active_field == .Parent {
			draw_label("type exact entity name", x + padding, cursor, rl.Fade(rl.YELLOW, 0.5))
			cursor += line_h
		}
	}; cursor += line_h + 10
	rl.DrawLine(x + 5, cursor, x + panel_width - 5, cursor, rl.DARKGRAY); cursor += 8

	draw_label("Children", x + padding, cursor, rl.YELLOW); cursor += line_h + 4

	child_count := 0
	for i in 0 ..< int(w.next_entity) {
		child := Entity(i)
		if !w.alive[child] do continue
		t, ok := w.transforms[child].?
		if !ok || t.parent != e.selected do continue

		if name, name_ok := w.names[child].?; name_ok {
			draw_label(strings.clone_to_cstring(name.name), x + padding, cursor, rl.RAYWHITE)
			cursor += line_h
		}
		child_count += 1
	}

	if child_count == 0 {
		draw_label("<none>", x + padding, cursor, rl.RAYWHITE)
	}
}

editor_draw_field :: proc(
	e: ^Editor,
	w: ^World,
	field: Edit_Field,
	label: cstring,
	value: cstring,
	x, y: i32,
	width: i32,
) {
	is_active := e.active_field == field
	is_selected := e.last_clicked_field == field
	mouse := rl.GetMousePosition()
	clicked := rl.IsMouseButtonPressed(.LEFT)

	row := rl.Rectangle{f32(x), f32(y), f32(width), 22}

	// background: active, hovered, or plain
	if is_active {
		bg := rl.RED if e.edit_invalid else rl.Fade(rl.DARKBLUE, 0.7)
		rl.DrawRectangleRec(row, bg)
	} else if rl.CheckCollisionPointRec(mouse, row) {
		rl.DrawRectangleRec(row, rl.Fade(rl.WHITE, 0.08))
	}

	// label (left)
	rl.DrawText(label, x + 4, y + 2, 18, rl.Fade(rl.RAYWHITE, 0.55))

	// value or edit buffer
	val_x := x + 90
	if is_active {
		// draw buffer with cursor
		buf_str := strings.clone_to_cstring(
			string(e.edit_buffer[:e.edit_len]),
			context.temp_allocator,
		)
		col := rl.RED if e.edit_invalid else rl.WHITE
		rl.DrawText(buf_str, val_x, y + 2, 18, col)

		// blinking cursor
		if int(rl.GetTime() * 2) % 2 == 0 {
			cursor_x := val_x + rl.MeasureText(buf_str, 18)
			rl.DrawText("|", cursor_x, y + 2, 18, rl.WHITE)
		}
	} else {
		rl.DrawText(value, val_x, y + 2, 18, rl.RAYWHITE)
	}

	// click handling
	if rl.CheckCollisionPointRec(mouse, row) && clicked && !is_active {
		now := rl.GetTime()
		if e.last_clicked_field == field && (now - e.last_click_time) < DOUBLE_CLICK_MARGIN {
			// double click —> enter edit mode
			e.active_field = field
			e.edit_invalid = false
			// pre-fill buffer with current value
			s := string(rl.TextFormat("%s", value))
			e.edit_len = min(len(s), len(e.edit_buffer) - 1)
			mem.copy(&e.edit_buffer[0], raw_data(s), e.edit_len)
		} else {
			// single click —> just track for potential double click
			e.last_clicked_field = field
			e.last_click_time = now
		}
	}

	// click outside active field confirms
	if is_active && clicked && !rl.CheckCollisionPointRec(mouse, row) {
		editor_confirm_edit(e, w) // we'll pass w through — see note below
	}
}

editor_draw_selection :: proc(e: ^Editor, w: ^World) {
	if e.selected == NO_PARENT do return

	pos := world_get_position(w, e.selected)

	radius := f32(1.0)
	if r, ok := w.renders[e.selected].?; ok do radius = r.radius

	y := rl.YELLOW
	rl.DrawSphereWires(pos, radius * 1.2, 8, 8, {y.r, y.g, y.b, 60})

	length :: f32(2)
	rot := world_get_rotation(w, e.selected)

	forward := linalg.quaternion_mul_vector3(rot, [3]f32{0, 0, 1})
	right := linalg.quaternion_mul_vector3(rot, [3]f32{1, 0, 0})
	up := linalg.quaternion_mul_vector3(rot, [3]f32{0, 1, 0})

	rl.DrawLine3D(pos, pos + right * length, rl.RED)
	rl.DrawLine3D(pos, pos + up * length, rl.GREEN)
	rl.DrawLine3D(pos, pos + forward * length, rl.BLUE)
}

editor_draw_ui :: proc(e: ^Editor, w: ^World, cc: ^Camera_Controller) {
	draw_timescale_hud(e, w, cc)
	if !e.show_hierarchy do return
	editor_draw_hierarchy(e, w)
	editor_draw_inspector(e, w)
}

draw_timescale_hud :: proc(e: ^Editor, w: ^World, cc: ^Camera_Controller) {
	screen_width := rl.GetScreenWidth()
	mouse := rl.GetMousePosition()
	clicked := rl.IsMouseButtonPressed(.LEFT)

	panel_w :: i32(400)
	panel_h :: i32(44)
	panel_x := (screen_width - panel_w) / 2
	panel_y :: i32(10)
	padding :: i32(10)

	rl.DrawRectangle(panel_x, panel_y, panel_w, panel_h, rl.Fade(rl.BLACK, 0.6))
	rl.DrawRectangleLines(panel_x, panel_y, panel_w, panel_h, rl.Fade(rl.WHITE, 0.15))

	// camera mode switch
	cam_btn_w :: i32(60)
	cam_btn_h :: 44
	cam_btn_x := panel_x - 70
	cam_btn_y := panel_y

	cam_rect := rl.Rectangle{f32(cam_btn_x), f32(cam_btn_y), f32(cam_btn_w), f32(cam_btn_h)}
	cam_hovered := rl.CheckCollisionPointRec(mouse, cam_rect)
	cam_label: cstring
	switch cc.mode {
	case .Free:
		cam_label = "TOP"
	case .Top_Down:
		cam_label = "ORBIT"
	case .Orbit:
		cam_label = "FREE"
	}
	cam_bg := rl.Fade(rl.WHITE, 0.05) if cam_hovered else rl.Fade(rl.WHITE, 0.025)

	rl.DrawRectangleRec(cam_rect, cam_bg)
	rl.DrawRectangleLinesEx(cam_rect, 1, rl.Fade(rl.WHITE, 0.2))
	clw := rl.MeasureText(cam_label, 18)
	rl.DrawText(cam_label, cam_btn_x + (cam_btn_w - clw) / 2, cam_btn_y + 14, 18, rl.RAYWHITE)

	if cam_hovered && clicked {
		new_mode := Camera_Mode((int(cc.mode) + 1) % 3)
		camera_set_mode(cc, new_mode, w)
	}

	// status indicator
	is_paused := w.time_scale == 0
	status_text: cstring = "| | PAUSED" if is_paused else "|> RUNNING"
	status_col := rl.WHITE

	rl.DrawText(status_text, panel_x + padding, panel_y + 12, 20, status_col)

	// speed label
	buf: [32]byte
	speed_str: cstring
	if is_paused {
		speed_str = strings.unsafe_string_to_cstring(
			fmt.bprintf(buf[:], "  (x%.0f)", e.prev_ts if e.prev_ts != 0 else 1),
		)
	} else if w.time_scale >= 1 {
		speed_str = strings.unsafe_string_to_cstring(fmt.bprintf(buf[:], "  x%.0f", w.time_scale))
	} else {
		speed_str = strings.unsafe_string_to_cstring(
			fmt.bprintf(buf[:], "  x1/%.0f", 1.0 / w.time_scale),
		)
	}
	rl.DrawText(speed_str, panel_x + padding + 120, panel_y + 12, 20, rl.Fade(rl.RAYWHITE, 0.6))

	// buttons
	btn_w :: i32(40)
	btn_h :: i32(28)
	btn_y := panel_y + (panel_h - btn_h) / 2
	btn_gap :: i32(6)

	// four buttons: SLOW, FAST, PAUSE, RESET
	Button :: struct {
		label: cstring,
		x:     i32,
	}

	right_edge := panel_x + panel_w - padding
	buttons := [4]Button {
		{"R", right_edge - btn_w},
		{"| |", right_edge - btn_w * 2 - btn_gap},
		{">>", right_edge - btn_w * 3 - btn_gap * 2},
		{"<<", right_edge - btn_w * 4 - btn_gap * 3},
	}

	for btn in buttons {
		rect := rl.Rectangle{f32(btn.x), f32(btn_y), f32(btn_w), f32(btn_h)}

		hovered := rl.CheckCollisionPointRec(mouse, rect)
		bg := rl.Fade(rl.WHITE, 0.15) if hovered else rl.Fade(rl.WHITE, 0.07)

		rl.DrawRectangleRec(rect, bg)
		rl.DrawRectangleLinesEx(rect, 1, rl.Fade(rl.WHITE, 0.2))

		lw := rl.MeasureText(btn.label, 18)
		rl.DrawText(btn.label, btn.x + (btn_w - lw) / 2, btn_y + 6, 18, rl.RAYWHITE)

		if hovered && clicked {
			switch btn.label {
			case "<<":
				if w.time_scale != 0 {
					w.time_scale = max(w.time_scale / 2, 0.0625)
				}
			case ">>":
				if w.time_scale != 0 {
					w.time_scale = min(w.time_scale * 2, 64)
				}
			case "| |":
				if w.time_scale != 0 {
					e.prev_ts = w.time_scale
					w.time_scale = 0
				} else {
					w.time_scale = e.prev_ts if e.prev_ts != 0 else 1
				}
			case "R":
				w.time_scale = 1
			}
		}
	}
}

editor_update_text_input :: proc(e: ^Editor, w: ^World) {
	// handle entity creation
	if e.creating_entity {
		for {
			c := rl.GetCharPressed()
			if c == 0 do break
			if e.create_len < len(e.create_buffer) - 1 {
				e.create_buffer[e.create_len] = u8(c)
				e.create_len += 1
			}
		}
		if rl.IsKeyPressed(.BACKSPACE) && e.create_len > 0 {
			e.create_len -= 1
		}
		return
	}

	// handle editing
	if e.active_field == .None do return

	// characters
	for {
		c := rl.GetCharPressed()
		if c == 0 do break
		if e.edit_len < len(e.edit_buffer) - 1 {
			e.edit_buffer[e.edit_len] = u8(c)
			e.edit_len += 1
		}
	}

	// backspace to delete
	if rl.IsKeyPressed(.BACKSPACE) && e.edit_len > 0 {
		e.edit_len -= 1
		e.edit_invalid = false
	}

	// enter to confirm
	if rl.IsKeyPressed(.ENTER) {
		editor_confirm_edit(e, w)
	}

	// escape to cancel
	if rl.IsKeyPressed(.ESCAPE) {
		e.active_field = .None
		e.edit_len = 0
		e.edit_invalid = false
	}
}

editor_confirm_edit :: proc(e: ^Editor, w: ^World) {
	if e.selected == NO_PARENT do return
	s := string(e.edit_buffer[:e.edit_len])

	switch e.active_field {
	case .Name:
		if n, ok := &w.names[e.selected].?; ok {
			n.name = strings.clone(s)
		}
		editor_clear_edit(e)
	case .Parent:
		found := NO_PARENT
		for i in 0 ..< w.next_entity {
			candidate := Entity(i)
			if !w.alive[candidate] do continue
			if candidate == e.selected do continue
			if n, ok := w.names[candidate].?; ok && n.name == s {
				found = candidate
				break
			}
		}

		if found == NO_PARENT {
			e.edit_invalid = true
			return
		}

		if entity_is_descendent_of(w, found, e.selected) {
			e.edit_invalid = true
			return
		}

		if t, ok := &w.transforms[e.selected].?; ok {
			t.parent = found
		}
		editor_clear_edit(e)
	case .Radius:
		if r, ok := &w.renders[e.selected].?; ok {
			val, parse_ok := strconv.parse_f32(s)
			r.radius = val
		}
	case .Semi_Major_Axis:
		if o, ok := &w.orbits[e.selected].?; ok {
			val, parse_ok := strconv.parse_f32(s)
			o.semi_major_axis = val
		}
	case .Eccentricity:
		if o, ok := &w.orbits[e.selected].?; ok {
			val, parse_ok := strconv.parse_f32(s)
			o.eccentricity = val
		}
	case .Inclination:
		if o, ok := &w.orbits[e.selected].?; ok {
			val, parse_ok := strconv.parse_f32(s)
			o.inclination = val
		}
	case .Raan:
		if o, ok := &w.orbits[e.selected].?; ok {
			val, parse_ok := strconv.parse_f32(s)
			o.raan = val
		}
	case .Arg_Of_Perigee:
		if o, ok := &w.orbits[e.selected].?; ok {
			val, parse_ok := strconv.parse_f32(s)
			o.arg_of_perigee = val
		}
	case .Mean_Anomaly:
		if o, ok := &w.orbits[e.selected].?; ok {
			val, parse_ok := strconv.parse_f32(s)
			o.mean_anomaly = val
		}
	case .Mean_Motion:
		if o, ok := &w.orbits[e.selected].?; ok {
			val, parse_ok := strconv.parse_f32(s)
			o.mean_motion = val
		}
	case .None:
	}

	editor_clear_edit(e)
}

editor_clear_edit :: proc(e: ^Editor) {
	e.active_field = .None
	e.edit_len = 0
	e.edit_invalid = false
	e.last_clicked_field = .None
}

editor_draw_add_button :: proc(label: cstring, x, y, width: i32, mouse: rl.Vector2) -> bool {
	btn := rl.Rectangle{f32(x), f32(y), f32(width), 26}
	hovered := rl.CheckCollisionPointRec(mouse, btn)

	bg := rl.Fade(rl.LIGHTGRAY, 0.6) if hovered else rl.Fade(rl.LIGHTGRAY, 0.3)
	rl.DrawRectangleRec(btn, bg)
	rl.DrawRectangleLinesEx(btn, 1, rl.Fade(rl.WHITE, 0.5))

	lw := rl.MeasureText(label, 18)
	rl.DrawText(label, x + (width - lw) / 2, y + 4, 18, rl.RAYWHITE)

	return hovered && rl.IsMouseButtonPressed(.LEFT)
}

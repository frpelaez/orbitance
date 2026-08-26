package main

import "core:math"
import "core:math/linalg"
import rl "vendor:raylib"

orbit_system :: proc(w: ^World, dt: f32) {
	for i in 0 ..< w.next_entity {
		e := Entity(i)

		if !w.alive[e] do continue

		orbit, orbit_ok := &w.orbits[e].?
		transform, transform_ok := &w.transforms[e].?
		if !orbit_ok || !transform_ok do continue

		prev_pos := world_get_position(w, e)

		orbit.mean_anomaly += orbit.mean_motion * dt
		orbit.mean_anomaly = math.mod(orbit.mean_anomaly, math.PI * 2.0)

		E := solve_kepler(orbit.mean_anomaly, orbit.eccentricity)
		theta := eccentric_to_true_anomaly(E, orbit.eccentricity)
		orbit.theta = theta

		perifocal := orbital_to_perifocal(orbit.semi_major_axis, orbit.eccentricity, theta)
		world_pos := perifocal_to_world(
			perifocal,
			orbit.inclination,
			orbit.raan,
			orbit.arg_of_perigee,
		)

		transform.local_position = world_pos

		curr_pos := world_get_position(w, e)
		vel := curr_pos - prev_pos
		if linalg.length(vel) > 0.0001 {
			transform.local_rotation = look_at_rotation(w, e, vel)
		}
	}
}

render_system :: proc(w: ^World, assets: ^Asset_Store) {
	for i in 0 ..< w.next_entity {
		e := Entity(i)

		if !w.alive[e] do continue

		render, render_ok := w.renders[e].?
		if !render_ok do continue

		pos := world_get_position(w, e)
		col := transmute(rl.Color)render.color

		switch render.render_mode {
		case .Sphere:
			rl.DrawSphere(pos, render.radius, cast(rl.Color)render.color)
		case .Model:
			if !assets.satellite_loaded do continue

			rot := world_get_rotation(w, e)
			// Convert quaternion to axis-angle for DrawModelEx
			axis, angle := quaternion_to_axis_angle(rot)

			rl.DrawModelEx(
				assets.satellite_model,
				pos,
				axis,
				angle,
				{render.model_scale, render.model_scale, render.model_scale},
				col,
			)
		}

	}
}

trail_system :: proc(w: ^World, dt: f32) {
	for i in 0 ..< w.next_entity {
		e := Entity(i)
		if !w.alive[e] do continue

		trail, trail_ok := &w.trails[e].?
		if !trail_ok do continue

		trail.t_acc += dt
		if trail.t_acc < TRAIL_INTERVAL do continue
		trail.t_acc = 0

		pos := world_get_position(w, e)
		trail.points[trail.head] = pos
		trail.head = (trail.head + 1) % TRAIL_LENGTH
		trail.count = min(trail.count + 1, TRAIL_LENGTH)
	}
}

trail_draw_system :: proc(w: ^World) {
	for i in 0 ..< w.next_entity {
		e := Entity(i)
		if !w.alive[e] do continue

		if _, has_orbit := w.orbits[e].?; !has_orbit do continue

		trail, trail_ok := w.trails[e].?
		if !trail_ok || trail.count < 2 do continue

		color := rl.WHITE
		if render, ok := w.renders[e].?; ok {
			c := cast(rl.Color)render.color
			color = rl.Color {
				cast(u8)(int(c.r) * 2 / 3),
				cast(u8)(int(c.g) * 2 / 3),
				cast(u8)(int(c.b) * 2 / 3),
				180,
			}
		}

		// ring buffer walk: head is next write slot -> most recent point is head - count (mod TRAIL_LENGTH)
		for j in 1 ..< trail.count {
			a := (trail.head - trail.count + j - 1 + TRAIL_LENGTH) % TRAIL_LENGTH
			b := (trail.head - trail.count + j + TRAIL_LENGTH) % TRAIL_LENGTH
			rl.DrawLine3D(trail.points[a], trail.points[b], color)
		}
	}
}

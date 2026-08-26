package main

import "core:math/linalg"

Entity :: distinct u32

NO_PARENT :: Entity(0xFFFFFFFF) // sentinel. Entity 0 will be the Sun

MAX_ENTITIES :: 128

MAX_HIERARCHY_DEPTH :: 16

World :: struct {
	// entities
	next_entity: Entity,
	alive:       [MAX_ENTITIES]bool,

	// arrays for the components
	transforms:  [MAX_ENTITIES]Maybe(Transform_Component),
	orbits:      [MAX_ENTITIES]Maybe(Orbit_Component),
	renders:     [MAX_ENTITIES]Maybe(Render_Component),
	names:       [MAX_ENTITIES]Maybe(Name_Component),
	trails:      [MAX_ENTITIES]Maybe(Trail_Component),

	// time control
	time_scale:  f32,
}

world_init :: proc(w: ^World) {
	w.time_scale = 1.0

	for i in 0 ..< w.next_entity {
		e := Entity(i)
		if !w.alive[e] do continue

		orbit, orbit_ok := w.orbits[e].?
		if !orbit_ok do continue

		transform, transform_ok := &w.transforms[e].?
		if !transform_ok do continue

		transform.local_rotation = linalg.QUATERNIONF32_IDENTITY

		E := solve_kepler(orbit.mean_anomaly, orbit.eccentricity)
		theta := eccentric_to_true_anomaly(E, orbit.eccentricity)
		perifocal := orbital_to_perifocal(orbit.semi_major_axis, orbit.eccentricity, theta)
		world_pos := perifocal_to_world(
			perifocal,
			orbit.inclination,
			orbit.raan,
			orbit.arg_of_perigee,
		)

		transform.local_position = world_pos
	}
}

world_create_entity :: proc(w: ^World) -> Entity {
	id := w.next_entity
	w.next_entity += 1
	w.alive[id] = true
	return id
}

world_destroy_entity :: proc(w: ^World, e: Entity) {
	w.alive[e] = false
	w.transforms[e] = nil
	w.orbits[e] = nil
	w.renders[e] = nil
	w.names[e] = nil
}

world_add_transform :: proc(w: ^World, e: Entity, t: Transform_Component) {
	w.transforms[e] = t
}

world_get_transform :: proc(w: ^World, e: Entity) -> ^Transform_Component {
	if t, ok := &w.transforms[e].?; ok {
		return t
	}
	return nil
}

world_get_rotation :: proc(w: ^World, e: Entity) -> linalg.Quaternionf32 {
	chain: [MAX_HIERARCHY_DEPTH]Entity
	depth := 0

	current := e
	for current != NO_PARENT {
		t, ok := w.transforms[current].?
		if !ok do break
		chain[depth] = current
		depth += 1
		current = t.parent
	}

	rot := linalg.QUATERNIONF32_IDENTITY
	for i := depth - 1; i >= 0; i -= 1 {
		t := w.transforms[chain[i]].? or_else {}
		rot = linalg.quaternion_mul_quaternion(rot, t.local_rotation)
	}

	return rot
}

world_get_position :: proc(w: ^World, e: Entity) -> [3]f32 {
	t, ok := w.transforms[e].?
	if !ok do return {}

	if t.parent == NO_PARENT {
		return t.local_position
	}

	parent_pos := world_get_position(w, t.parent)
	parent_rot := world_get_rotation(w, t.parent)

	rotated := linalg.quaternion_mul_vector3(parent_rot, t.local_position)

	return parent_pos + rotated
}

world_add_name :: proc(w: ^World, e: Entity, n: Name_Component) {
	w.names[e] = n
}

world_add_render :: proc(w: ^World, e: Entity, r: Render_Component) {
	w.renders[e] = r
}

world_add_orbit :: proc(w: ^World, e: Entity, o: Orbit_Component) {
	w.orbits[e] = o
}

world_add_trail :: proc(w: ^World, e: Entity, t: Trail_Component) {
	w.trails[e] = t
}

world_add_component :: proc {
	world_add_transform,
	world_add_render,
	world_add_orbit,
	world_add_name,
	world_add_trail,
}

world_update :: proc(w: ^World, dt: f32) {
	scaled_dt := dt * w.time_scale
	orbit_system(w, scaled_dt)
	trail_system(w, scaled_dt)
}

world_draw :: proc(w: ^World, assets: ^Asset_Store) {
	render_system(w, assets)
}

entity_is_descendent_of :: proc(w: ^World, candidate: Entity, target: Entity) -> bool {
	current := candidate
	for i in 0 ..< MAX_ENTITIES {
		t, ok := w.transforms[current].?
		if !ok do continue
		if t.parent == NO_PARENT do return false
		if t.parent == target do return true
		current = t.parent
	}
	return false
}

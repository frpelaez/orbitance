package main

import "core:encoding/json"
import "core:fmt"
import "core:math/linalg"
import "core:os"
import "core:strings"

Body_Data :: struct {
	name:            string `json:"name"`,
	radius:          f32 `json:"radius"`,
	color:           [4]u8 `json:"color"`,
	position:        [3]f32 `json:"position"`,
	parent:          string `json:"parent"`,

	// orbit fields are optional
	semi_major_axis: f32 `json:"semi_major_axis,omitempty"`,
	eccentricity:    f32 `json:"eccentricity,omitempty"`,
	inclination:     f32 `json:"inclination,omitempty"`,
	raan:            f32 `json:"raan,omitempty"`,
	arg_of_perigee:  f32 `json:"arg_of_perigee,omitempty"`,
	mean_anomaly:    f32 `json:"mean_anomaly,omitempty"`,
	mean_motion:     f32 `json:"mean_motion,omitempty"`,
}

Scene_Data :: struct {
	bodies: []Body_Data `json:"bodies"`,
}

scene_save :: proc(w: ^World, path: string) -> bool {
	scene_data := Scene_Data {
		bodies = make([]Body_Data, int(w.next_entity), context.temp_allocator),
	}

	count := 0
	for i in 0 ..< w.next_entity {
		e := Entity(i)
		if !w.alive[e] do continue

		name, name_ok := w.names[e].?
		transform, transform_ok := w.transforms[e].?
		render, render_ok := w.renders[e].?
		orbit, orbit_ok := w.orbits[e].?

		if !name_ok || !transform_ok do continue

		parent_name := ""
		if transform.parent != NO_PARENT {
			if pname, ok := w.names[transform.parent].?; ok {
				parent_name = pname.name
			}
		}

		bd := Body_Data {
			name     = name.name,
			position = transform.local_position,
			parent   = parent_name,
			radius   = render.radius if render_ok else 1.0,
			color    = render.color if render_ok else {255, 255, 255, 255},
		}

		if orbit_ok {
			bd.semi_major_axis = orbit.semi_major_axis
			bd.eccentricity = orbit.eccentricity
			bd.inclination = orbit.inclination
			bd.raan = orbit.raan
			bd.arg_of_perigee = orbit.arg_of_perigee
			bd.mean_anomaly = orbit.mean_anomaly
			bd.mean_motion = orbit.mean_motion
		}

		scene_data.bodies[count] = bd
		count += 1
	}

	scene_data.bodies = scene_data.bodies[:count]

	bytes, err := json.marshal(scene_data, {pretty = true}, context.temp_allocator)
	if err != nil do return false

	return os.write_entire_file(path, bytes) != nil
}

scene_load :: proc(w: ^World, path: string) -> bool {
	bytes, read_err := os.read_entire_file(path, context.temp_allocator)
	if read_err != nil do return false

	scene_data := Scene_Data{}
	if err := json.unmarshal(bytes, &scene_data, allocator = context.temp_allocator); err != nil {
		fmt.eprintfln("serde: json parse error: {}", err)
		return false
	}

	name_to_entity := make(map[string]Entity, 16, context.temp_allocator)

	for bd in scene_data.bodies {
		e := world_create_entity(w)

		world_add_component(w, e, Name_Component{name = strings.clone(bd.name)})

		world_add_component(
			w,
			e,
			Transform_Component {
				local_position = bd.position,
				local_rotation = linalg.QUATERNIONF32_IDENTITY,
				parent = NO_PARENT,
			},
		)

		world_add_component(w, e, Render_Component{radius = bd.radius, color = bd.color})

		// only add orbit + trail if mean_motion is set
		if bd.mean_motion != 0 {
			world_add_component(
				w,
				e,
				Orbit_Component {
					semi_major_axis = bd.semi_major_axis,
					eccentricity = bd.eccentricity,
					inclination = bd.inclination,
					raan = bd.raan,
					arg_of_perigee = bd.arg_of_perigee,
					mean_anomaly = bd.mean_anomaly,
					mean_motion = bd.mean_motion,
				},
			)
			world_add_component(w, e, Trail_Component{})
		}

		name_to_entity[bd.name] = e
	}

	// wire parents
	for bd in scene_data.bodies {
		if bd.parent == "" do continue

		child_entity, child_ok := name_to_entity[bd.name]
		parent_entity, parent_ok := name_to_entity[bd.parent]

		if !child_ok || !parent_ok {
			fmt.eprintfln("serde: could not resolve parent '{}' for '{}'", bd.parent, bd.name)
			continue
		}

		if t, ok := &w.transforms[child_entity].?; ok {
			t.parent = parent_entity
		}
	}

	return true
}

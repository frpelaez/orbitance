package main

import "core:math/linalg"

Transform_Component :: struct {
	local_position: [3]f32,
	local_rotation: linalg.Quaternionf32,
	parent:         Entity,
}

Orbit_Component :: struct {
	// shape
	semi_major_axis: f32,
	eccentricity:    f32,

	// orientation
	inclination:     f32,
	raan:            f32, // Omega
	arg_of_perigee:  f32, // omega

	// position along orbit
	mean_anomaly:    f32, // M0, start position at epoch
	mean_motion:     f32, // n [rad/s]

	// state
	theta:           f32, // current true anomaly
	t_acc:           f32, // for trail sampling
}

Render_Mode :: enum {
	Sphere,
	Model,
}

Render_Component :: struct {
	radius:      f32,
	color:       [4]u8,
	render_mode: Render_Mode,
	model_scale: f32,
}

Name_Component :: struct {
	name: string,
}

TRAIL_LENGTH :: 512
TRAIL_INTERVAL :: 0.05

Trail_Component :: struct {
	points: [TRAIL_LENGTH][3]f32,
	head:   int,
	count:  int,
	t_acc:  f32, // time since last sample
}

default_render_component :: proc() -> Render_Component {
	return Render_Component{radius = 1.0, color = {200, 200, 200, 255}}
}

default_orbit_component :: proc() -> Orbit_Component {
	return Orbit_Component {
		semi_major_axis = 10.0,
		eccentricity = 0.0,
		inclination = 0.0,
		raan = 0.0,
		arg_of_perigee = 0.0,
		mean_anomaly = 0.0,
		mean_motion = 0.5,
	}
}

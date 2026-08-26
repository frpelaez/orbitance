package main

import "core:math"
import "core:math/linalg"

// solve Kepler's equation M = E - e*sin(E) for E via Newton-Raphson
solve_kepler :: proc(M: f32, e: f32) -> f32 {
	E := M
	for _ in 0 ..< 10 {
		E = E - (E - e * math.sin(E) - M) / (1.0 - e * math.cos(E))
	}
	return E
}

// eccentric anomaly -> true anomaly
eccentric_to_true_anomaly :: proc(E: f32, e: f32) -> f32 {
	return(
		2.0 *
		math.atan2(
			math.sqrt(1.0 + e) * math.sin(E / 2.0),
			math.sqrt(1.0 - e) * math.cos(E / 2.0),
		) \
	)
}

// true anomaly + orbital elements -> position in orbital plane
orbital_to_perifocal :: proc(a, e, theta: f32) -> [3]f32 {
	r := a * (1.0 - e * e) / (1.0 + e * math.cos(theta))
	return {r * math.cos(theta), r * math.sin(theta), 0}
}

// rotate from perifocal frame to world frame using the three angles
perifocal_to_world :: proc(pos: [3]f32, inclination, raan, arg_of_perigee: f32) -> [3]f32 {
	cos_O := math.cos(raan)
	sin_O := math.sin(raan)
	cos_i := math.cos(inclination)
	sin_i := math.sin(inclination)
	cos_w := math.cos(arg_of_perigee)
	sin_w := math.sin(arg_of_perigee)

	// full rotation matrix: Rz(-raan) * Rx(-i) * Rz(-arg_of_perigee)
	// applied to perifocal pos (only x and y are nonzero from orbital_to_perifocal)
	x := pos.x
	y := pos.y

	// perifocal -> ECI (Z up)
	eci_x :=
		(cos_O * cos_w - sin_O * sin_w * cos_i) * x + (-cos_O * sin_w - sin_O * cos_w * cos_i) * y
	eci_y :=
		(sin_O * cos_w + cos_O * sin_w * cos_i) * x + (-sin_O * sin_w + cos_O * cos_w * cos_i) * y
	eci_z := (sin_w * sin_i) * x + (cos_w * sin_i) * y

	// ECI (Z up) -> engine frame (Y up): remap Z->Y, Y->-Z
	return {eci_x, eci_z, -eci_y}
}

look_at_rotation :: proc(w: ^World, e: Entity, vel: [3]f32) -> linalg.Quaternionf32 {
	world_up := [3]f32{0, 1, 0}

	forward := linalg.normalize(vel)

	if math.abs(linalg.dot(forward, world_up)) > 0.999 {
		world_up = {1, 0, 0}
	}

	right := linalg.normalize(linalg.cross(world_up, forward))
	up := linalg.cross(forward, right)

	// column major
	m := linalg.Matrix4f32 {
		right.x,
		up.x,
		forward.x,
		0,
		right.y,
		up.y,
		forward.y,
		0,
		right.z,
		up.z,
		forward.z,
		0,
		0,
		0,
		0,
		1,
	}
	world_rot := linalg.quaternion_from_matrix4(m)

	t, ok := w.transforms[e].?
	if ok && t.parent != NO_PARENT {
		parent_rot := world_get_rotation(w, t.parent)
		return linalg.quaternion_mul_quaternion(linalg.quaternion_inverse(parent_rot), world_rot)
	}

	return world_rot
}

quaternion_to_axis_angle :: proc(q: linalg.Quaternionf32) -> (axis: [3]f32, angle: f32) {
    // Normalize just in case
    q := linalg.quaternion_normalize(q)
    angle = 2.0 * math.acos(clamp(q.w, f32(-1), f32(1)))
    s := math.sqrt(max(0, 1.0 - q.w * q.w))
    if s < 0.0001 {
        // Angle is near zero — axis doesn't matter
        return {0, 1, 0}, 0
    }
    axis = {q.x / s, q.y / s, q.z / s}
    return axis, math.to_degrees(angle)
}

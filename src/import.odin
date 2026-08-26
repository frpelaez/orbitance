package main

import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:os"

EARTH_RADIUS_KM :: f64(6371.0)
EARTH_RADIUS_ENGINE :: f32(1.45)

// conversion factors
KM_TO_ENGINE :: f32(EARTH_RADIUS_ENGINE / f32(EARTH_RADIUS_KM))
ENGINE_TO_KM :: f32(f32(EARTH_RADIUS_KM) / EARTH_RADIUS_ENGINE)

// galileo gravitational constant [m^3/s^2]
MU_GTRF :: f64(3.986004418e14)

// earth angular velocity [rad/s]
OMEGA_E :: f64(7.2921151467e-5)

km_to_engine :: proc(km: f64) -> f32 {
	return f32(km) * KM_TO_ENGINE
}

engine_to_km :: proc(u: f32) -> f64 {
	return f64(u) * f64(ENGINE_TO_KM)
}

mean_motion_from_sma :: proc(a_km: f64) -> f64 {
	a_m := a_km * 1000.0
	return math.sqrt(MU_GTRF / (a_m * a_m * a_m))
}

Satellite_Record :: struct {
	sv_id:      string `json:"sv_id"`,
	msg_type:   string `json:"msg_type"`,
	epoch:      string `json:"epoch"`,
	sqrt_a:     f64 `json:"sqrt_a"`,
	e:          f64 `json:"e"`,
	m0:         f64 `json:"m0"`,
	delta_n:    f64 `json:"delta_n"`,
	i0:         f64 `json:"i0"`,
	idot:       f64 `json:"idot"`,
	omega0:     f64 `json:"omega0"`,
	omega_dot:  f64 `json:"omega_dot"`,
	omega:      f64 `json:"omega"`,
	crs:        f64 `json:"crs"`,
	crc:        f64 `json:"crc"`,
	cus:        f64 `json:"cus"`,
	cuc:        f64 `json:"cuc"`,
	cis:        f64 `json:"cis"`,
	cic:        f64 `json:"cic"`,
	toe:        f64 `json:"toe"`,
	sisa:       f64 `json:"sisa"`,
	sv_health:  f64 `json:"sv_health"`,
	bgd_e5a_e1: f64 `json:"bgd_e5a_e1"`,
	bgd_e5b_e1: f64 `json:"bgd_e5b_e1"`,
}

Constellation_Export :: struct {
	generated_at: string `json:"generated_at"`,
	source:       string `json:"source"`,
	scale_note:   string `json:"scale_note"`,
	satellites:   []Satellite_Record `json:"satellites"`,
}

// ECI is Z up, Engine is Y up
eci_to_engine :: proc(eci: [3]f64) -> [3]f32 {
	return {f32(eci[0]) * KM_TO_ENGINE, f32(eci[2]) * KM_TO_ENGINE, -f32(eci[1]) * KM_TO_ENGINE}
}

// populate world from constellation JSON
constellation_load :: proc(w: ^World, path: string) -> (count: int, ok: bool) {
	bytes, read_err := os.read_entire_file(path, context.temp_allocator)
	if read_err != nil {
		fmt.eprintfln("constellation_load: could not read {}:", path, read_err)
		return 0, false
	}

	export := Constellation_Export{}
	if err := json.unmarshal(bytes, &export, allocator = context.temp_allocator); err != nil {
		fmt.eprintfln("constellation_load: json error: {}", err)
		return 0, false
	}

	fmt.printfln(
		"Loading constellation: {} ({} satellites)",
		export.source,
		len(export.satellites),
	)

	for sat in export.satellites {
		// skip unhealthy satellites
		if sat.sv_health != 0 {
			fmt.printfln("  [SKIP] {} — health flag {}", sat.sv_id, sat.sv_health)
			continue
		}

		e := world_create_entity(w)

		world_add_component(w, e, Name_Component{name = fmt.aprintf("E%s", sat.sv_id)})
		p := Entity(1) if w.next_entity > 1 else NO_PARENT
		world_add_component(
			w,
			e,
			Transform_Component {
				local_position = {0, 0, 0},
				local_rotation = linalg.QUATERNIONF32_IDENTITY,
				parent = p,
			},
		)

		world_add_component(
			w,
			e,
			Render_Component {
				radius = 0.12,
				color = {200, 200, 220, 255},
				render_mode = .Model,
				model_scale = 0.0002,
			},
		)

		// derive semi-major axis and mean motion from broadcast values
		a_m := sat.sqrt_a * sat.sqrt_a
		a_km := a_m / 1000.0
		a_engine := km_to_engine(a_km)

		// mean motion: broadcast n0 + delta_n correction [rad/s]
		n0 := math.sqrt_f64(MU_GTRF / (a_m * a_m * a_m))
		n := n0 + sat.delta_n

		world_add_component(
			w,
			e,
			Orbit_Component {
				semi_major_axis = a_engine,
				eccentricity = f32(sat.e),
				inclination = f32(sat.i0),
				raan = f32(sat.omega0),
				arg_of_perigee = f32(sat.omega),
				mean_anomaly = f32(sat.m0),
				mean_motion = f32(n) * 800.0,
			},
		)

		world_add_component(w, e, Trail_Component{})

		count += 1
		fmt.printfln(
			"  [OK] {} | a={:.1f}km | i={:.2f}deg | r={:2f}deg | n={:.6f}rad/s",
			sat.sv_id,
			a_km,
			math.to_degrees(f64(sat.i0)),
			math.to_degrees(f64(sat.omega0)),
			n,
		)
	}

	fmt.printfln("Constellation loaded: {}/{} satellites", count, len(export.satellites))
	return count, true
}

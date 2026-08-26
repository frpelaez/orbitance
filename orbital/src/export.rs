use crate::rinex::GalileoEphemeris;
use serde::Serialize;

/// Bridge format — what gets written to JSON for Odin to consume
/// Units: km for distances, radians for angles, seconds for time
/// Coordinate frame: ECI (Z up, X toward vernal equinox at J2000)
#[derive(Debug, Serialize)]
pub struct ConstellationRecord {
    // Identity
    pub sv_id: String,
    pub msg_type: String, // "INAV" or "FNAV" for GAL

    // Epoch (ISO 8601 UTC string — unambiguous across time systems)
    pub epoch: String,

    // Orbital elements — direct from broadcast, no derivation
    pub sqrt_a: f64,    // sqrt(m) — Odin derives a and mean_motion from this
    pub e: f64,         // eccentricity
    pub m0: f64,        // mean anomaly at epoch [rad]
    pub delta_n: f64,   // mean motion correction [rad/s]
    pub i0: f64,        // inclination [rad]
    pub idot: f64,      // rate of inclination [rad/s]
    pub omega0: f64,    // RAAN at epoch [rad]
    pub omega_dot: f64, // rate of RAAN [rad/s]
    pub omega: f64,     // argument of perigee [rad]

    // Correction terms — kept for Phase 6 full propagation
    pub crs: f64,
    pub crc: f64,
    pub cus: f64,
    pub cuc: f64,
    pub cis: f64,
    pub cic: f64,
    pub toe: f64, // time of ephemeris [s of Galileo week]

    // Health and accuracy
    pub sisa: f64,
    pub sv_health: f64,
    pub bgd_e5a_e1: f64,
    pub bgd_e5b_e1: f64,
}

impl From<&GalileoEphemeris> for ConstellationRecord {
    fn from(e: &GalileoEphemeris) -> Self {
        ConstellationRecord {
            sv_id: e.sv_id.clone(),
            msg_type: e.msg_type.clone(),
            epoch: e.epoch.to_rfc3339(),
            sqrt_a: e.sqrt_a,
            e: e.e,
            m0: e.m0,
            delta_n: e.delta_n,
            i0: e.i0,
            idot: e.idot,
            omega0: e.omega0,
            omega_dot: e.omega_dot,
            omega: e.omega,
            crs: e.crs,
            crc: e.crc,
            cus: e.cus,
            cuc: e.cuc,
            cis: e.cis,
            cic: e.cic,
            toe: e.toe,
            sisa: e.sisa,
            sv_health: e.sv_health,
            bgd_e5a_e1: e.bgd_e5a_e1,
            bgd_e5b_e1: e.bgd_e5b_e1,
        }
    }
}

#[derive(Debug, Serialize)]
pub struct ConstellationExport {
    pub generated_at: String,
    pub source: String,
    pub scale_note: String,
    pub satellites: Vec<ConstellationRecord>,
}

pub fn latest_per_sv(ephemerides: impl Iterator<Item = GalileoEphemeris>) -> Vec<GalileoEphemeris> {
    let mut map: std::collections::HashMap<String, GalileoEphemeris> = Default::default();
    for e in ephemerides {
        map.entry(e.sv_id.clone())
            .and_modify(|existing| {
                if e.epoch > existing.epoch {
                    *existing = e.clone();
                }
            })
            .or_insert(e);
    }
    let mut result: Vec<_> = map.into_values().collect();
    result.sort_by(|a, b| a.sv_id.cmp(&b.sv_id));
    result
}

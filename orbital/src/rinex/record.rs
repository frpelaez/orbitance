use chrono::{DateTime, TimeZone, Utc};

use crate::kepler::{anomalies::mean_to_eccentric, elements::KeplerianElements};

#[derive(Debug)]
pub enum ParseLineError {
    UnexpectedEndOf,
    BadEpoch(String),
    BadData { line: String, field: String },
}

impl std::fmt::Display for ParseLineError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ParseLineError::UnexpectedEndOf => write!(f, "Unexpected end of EPH block"),
            ParseLineError::BadEpoch(s) => write!(f, "Bad epoch line: {}", s),
            ParseLineError::BadData { line, field } => {
                write!(f, "Bad data in line '{}', field '{}'", line, field)
            }
        }
    }
}

impl std::error::Error for ParseLineError {}

/// Parses a string into an f64, returning None if parsing fails.
fn parse_f64(s: &str) -> Option<f64> {
    s.trim().parse().ok()
}

/// Extracts a field from a line given a range of column indices, and attempts to parse it as an f64.
fn field(line: &str, cols: std::ops::Range<usize>) -> Option<f64> {
    line.get(cols).and_then(|s| {
        let t = s.trim();
        if t.is_empty() { None } else { parse_f64(t) }
    })
}

/// Extracts a required field from a line, returning an error if the field is missing or cannot be parsed.
fn req_field(
    line: &str,
    cols: std::ops::Range<usize>,
    field_name: &str,
) -> Result<f64, ParseLineError> {
    field(line, cols).ok_or_else(|| ParseLineError::BadData {
        line: line.to_string(),
        field: field_name.to_string(),
    })
}

/// Parses the epoch line common to GPS, Galileo and GLONASS in RINEX 4:
///   " Gxx yyyy mm dd hh mm ss af0 af1 af2"
///   cols: sv=1..4, year=4..8, month=9..11, day=12..14,
///         hour=15..17, min=18..20, sec=21..23,
///         af0=23..42, af1=42..61, af2=61..80
fn parse_epoch_line(line: &str) -> Result<(String, DateTime<Utc>, f64, f64, f64), ParseLineError> {
    let err = || ParseLineError::BadEpoch(line.to_string());

    let sv = line
        .get(1..4)
        .map(|s| s.trim().to_string())
        .unwrap_or_default();
    let year: i32 = line
        .get(4..8)
        .and_then(|s| s.trim().parse().ok())
        .ok_or_else(err)?;
    let month: u32 = line
        .get(9..11)
        .and_then(|s| s.trim().parse().ok())
        .ok_or_else(err)?;
    let day: u32 = line
        .get(12..14)
        .and_then(|s| s.trim().parse().ok())
        .ok_or_else(err)?;
    let hour: u32 = line
        .get(15..17)
        .and_then(|s| s.trim().parse().ok())
        .ok_or_else(err)?;
    let min: u32 = line
        .get(18..20)
        .and_then(|s| s.trim().parse().ok())
        .ok_or_else(err)?;
    let sec: u32 = line
        .get(21..23)
        .and_then(|s| s.trim().parse().ok())
        .unwrap_or(0);

    let epoch = Utc
        .with_ymd_and_hms(year, month, day, hour, min, sec)
        .single()
        .ok_or_else(err)?;

    let af0 = field(line, 23..42).unwrap_or(0.0);
    let af1 = field(line, 42..61).unwrap_or(0.0);
    let af2 = field(line, 61..80).unwrap_or(0.0);

    Ok((sv, epoch, af0, af1, af2))
}

#[derive(Debug)]
pub enum RinexRecord {
    GpsEph(GpsEphemeris),
    GalEph(GalileoEphemeris),
    /// Unimplemented records
    Skipped {
        record_type: String,
        sv: String,
        msg_type: String,
        lines: usize,
    },
}

impl RinexRecord {
    pub fn parse(lines: &[&str]) -> Result<(Self, usize), ParseLineError> {
        let mark = lines.first().ok_or(ParseLineError::UnexpectedEndOf)?;

        let parts: Vec<&str> = mark.split_whitespace().collect();

        if parts.len() < 4 {
            return Err(ParseLineError::UnexpectedEndOf);
        }

        let record_type = parts[1];
        let sv = parts[2];
        let msg_type = parts[3];
        let body = &lines[1..];

        match (record_type, msg_type) {
            ("EPH", "LNAV") => {
                let (eph, n) = GpsEphemeris::parse(sv, body)?;
                Ok((RinexRecord::GpsEph(eph), n + 1))
            }
            ("EPH", "INAV") | ("EPH", "FNAV") => {
                let (eph, n) = GalileoEphemeris::parse(sv, msg_type, body)?;
                Ok((RinexRecord::GalEph(eph), n + 1))
            }
            _ => {
                let n = body.iter().take_while(|l| !l.starts_with('>')).count();
                Ok((
                    RinexRecord::Skipped {
                        record_type: record_type.to_string(),
                        sv: sv.to_string(),
                        msg_type: msg_type.to_string(),
                        lines: n,
                    },
                    n + 1,
                ))
            }
        }
    }
}

pub trait ToKeplerian {
    fn to_keplerian(&self, t: DateTime<Utc>) -> KeplerianElements;
}

pub fn broadcast_to_keplerian(
    sqrt_a: f64,
    e: f64,
    m0: f64,
    delta_n: f64,
    omega: f64,
    omega0: f64,
    omega_dot: f64,
    i0: f64,
    idot: f64,
    crs: f64,
    crc: f64,
    cus: f64,
    cuc: f64,
    cis: f64,
    cic: f64,
    toe: f64,
    // Instant of evaluation
    dt: f64,
    // System gravitational constant (GPS/Galileo use WGS-84)
    mu: f64,
    // Earth's angular velocity (WGS-84)
    omega_e: f64,
    epoch_utc: DateTime<Utc>,
) -> KeplerianElements {
    let a = sqrt_a * sqrt_a; // [m]
    let n = (mu / a.powi(3)).sqrt() + delta_n; // [rad/s]
    let m = m0 + n * dt; // [rad]
    let nu = mean_to_eccentric(m, e); // [rad]
    let u_bare = nu + omega; // ω + ν
    let sin2u = (2.0 * u_bare).sin();
    let cos2u = (2.0 * u_bare).cos();
    let delta_u = cus * sin2u + cuc * cos2u;
    let delta_r = crs * sin2u + crc * cos2u;
    let delta_i = cis * sin2u + cic * cos2u;

    let u = u_bare + delta_u;

    let ecc_anom = 2.0
        * f64::atan2(
            (1.0 - e).sqrt() * (nu / 2.0).sin(),
            (1.0 + e).sqrt() * (nu / 2.0).cos(),
        );
    let _r = a * (1.0 - e * ecc_anom.cos()) + delta_r; // [m] — available if needed

    let i = i0 + delta_i + idot * dt;

    let omega_upper = omega0 + (omega_dot - omega_e) * dt - omega_e * toe;

    let omega_lower = u - nu;

    KeplerianElements {
        a: a / 1000.0,
        e,
        i,
        omega_lower,
        omega_upper,
        nu,
        epoch: epoch_utc,
    }
}

#[derive(Debug, Clone)]
pub struct GpsEphemeris {
    pub sv_id: String,

    // Epoch line
    pub epoch: DateTime<Utc>,
    pub sv_clock_bias: f64,       // a_f0 [s]
    pub sv_clock_drift: f64,      // a_f1 [s/s]
    pub sv_clock_drift_rate: f64, // a_f2 [s/s^2]

    // Broadcast orbit 1
    pub iode: f64,    // Issue of Data Ephemeris
    pub crs: f64,     // [m]
    pub delta_n: f64, // [rad/s]
    pub m0: f64,      // [rad]

    // Broadcast orbit 2
    pub cuc: f64,    // [rad]
    pub e: f64,      // [eccentricity is non-dimensional]
    pub cus: f64,    // [rad]
    pub sqrt_a: f64, // [sqrt(m)]

    // Broadcast orbit 3
    pub toe: f64,    // [s of GPS week]
    pub cic: f64,    // [rad]
    pub omega0: f64, // [rad]
    pub cis: f64,    // [rad]

    // Broadcast orbit 4
    pub i0: f64,        // [rad]
    pub crc: f64,       // [m]
    pub omega: f64,     // [rad]
    pub omega_dot: f64, // [rad/s]

    // Broadcast orbit 5
    pub idot: f64,
    pub codes_l2: f64,
    pub gps_week: f64,
    pub l2p_flag: f64,

    // Broadcast orbit 6
    pub sv_accuracy: f64, // [m]
    pub sv_health: f64,
    pub tgd: f64, // [s]
    pub iodc: f64,

    // Broadcast orbit 7
    pub transmission_time: f64,
    pub fit_interval: f64,
}

impl GpsEphemeris {
    /// Parses the 8 lines in the block (after '>')
    pub fn parse(sv_from_marker: &str, lines: &[&str]) -> Result<(Self, usize), ParseLineError> {
        if lines.len() < 8 {
            return Err(ParseLineError::UnexpectedEndOf);
        }

        let (sv_id, epoch, af0, af1, af2) = parse_epoch_line(lines[0])?;
        let sv_id = if sv_id.is_empty() {
            sv_from_marker.to_string()
        } else {
            sv_id
        };

        // BO1
        let iode = req_field(lines[1], 4..23, "iode")?;
        let crs = req_field(lines[1], 23..42, "crs")?;
        let delta_n = req_field(lines[1], 42..61, "delta_n")?;
        let m0 = req_field(lines[1], 61..80, "m0")?;

        // BO2
        let cuc = req_field(lines[2], 4..23, "cuc")?;
        let e = req_field(lines[2], 23..42, "e")?;
        let cus = req_field(lines[2], 42..61, "cus")?;
        let sqrt_a = req_field(lines[2], 61..80, "sqrt_a")?;

        // BO3
        let toe = req_field(lines[3], 4..23, "toe")?;
        let cic = req_field(lines[3], 23..42, "cic")?;
        let omega0 = req_field(lines[3], 42..61, "omega0")?;
        let cis = req_field(lines[3], 61..80, "cis")?;

        // BO4
        let i0 = req_field(lines[4], 4..23, "i0")?;
        let crc = req_field(lines[4], 23..42, "crc")?;
        let omega = req_field(lines[4], 42..61, "omega")?;
        let omega_dot = req_field(lines[4], 61..80, "omega_dot")?;

        // BO5
        let idot = req_field(lines[5], 4..23, "idot")?;
        let codes_l2 = req_field(lines[5], 23..42, "codes_l2")?;
        let gps_week = req_field(lines[5], 42..61, "gps_week")?;
        let l2p_flag = field(lines[5], 61..80).unwrap_or(0.0);

        // BO6
        let sv_accuracy = req_field(lines[6], 4..23, "sv_accuracy")?;
        let sv_health = req_field(lines[6], 23..42, "sv_health")?;
        let tgd = req_field(lines[6], 42..61, "tgd")?;
        let iodc = req_field(lines[6], 61..80, "iodc")?;

        // BO7 — second field (fit_interval) might not appear
        let transmission_time = req_field(lines[7], 4..23, "transmission_time")?;
        let fit_interval = field(lines[7], 23..42).unwrap_or(0.0);

        Ok((
            GpsEphemeris {
                sv_id,
                epoch,
                sv_clock_bias: af0,
                sv_clock_drift: af1,
                sv_clock_drift_rate: af2,
                iode,
                crs,
                delta_n,
                m0,
                cuc,
                e,
                cus,
                sqrt_a,
                toe,
                cic,
                omega0,
                cis,
                i0,
                crc,
                omega,
                omega_dot,
                idot,
                codes_l2,
                gps_week,
                l2p_flag,
                sv_accuracy,
                sv_health,
                tgd,
                iodc,
                transmission_time,
                fit_interval,
            },
            8,
        ))
    }
}

impl ToKeplerian for GpsEphemeris {
    fn to_keplerian(&self, t: DateTime<Utc>) -> KeplerianElements {
        const MU_WGS84: f64 = 3.986005e14; // m^3/s^2
        const OMEGA_E: f64 = 7.2921151467e-5; // rad/s

        let dt = (t - self.epoch).num_seconds() as f64;

        broadcast_to_keplerian(
            self.sqrt_a,
            self.e,
            self.m0,
            self.delta_n,
            self.omega,
            self.omega0,
            self.omega_dot,
            self.i0,
            self.idot,
            self.crs,
            self.crc,
            self.cus,
            self.cuc,
            self.cis,
            self.cic,
            self.toe,
            dt,
            MU_WGS84,
            OMEGA_E,
            t,
        )
    }
}

#[derive(Debug, Clone)]
pub struct GalileoEphemeris {
    pub sv_id: String,
    pub msg_type: String, // "INAV" o "FNAV"

    // Epoch line
    pub epoch: DateTime<Utc>,
    pub sv_clock_bias: f64,       // af0 [s]
    pub sv_clock_drift: f64,      // af1 [s/s]
    pub sv_clock_drift_rate: f64, // af2 [s/s²]

    // BO1
    pub iod_nav: f64, // Issue of Data (nav)
    pub crs: f64,     // [m]
    pub delta_n: f64, // [rad/s]
    pub m0: f64,      // [rad]

    // BO2
    pub cuc: f64,
    pub e: f64,
    pub cus: f64,
    pub sqrt_a: f64, // [sqrt(m)]

    // BO3
    pub toe: f64, // [s of Galileo week]
    pub cic: f64,
    pub omega0: f64, // [rad]
    pub cis: f64,

    // BO4
    pub i0: f64,
    pub crc: f64,
    pub omega: f64, // [rad]
    pub omega_dot: f64,

    // BO5
    pub idot: f64,
    pub data_src: f64, // Data source (bitfield)
    pub gal_week: f64,

    // BO6
    pub sisa: f64,       // Signal-In-Space Accuracy [m]
    pub sv_health: f64,  // Health flags (E5b/E1B/E1C)
    pub bgd_e5a_e1: f64, // Broadcast group delay E5a/E1 [s]
    pub bgd_e5b_e1: f64, // Broadcast group delay E5b/E1 [s]

    // BO7
    pub transmission_time: f64, // [s of GST week]
}

impl GalileoEphemeris {
    /// Parses the 8 lines in the block (after '>')
    pub fn parse(
        sv_from_marker: &str,
        msg_type: &str,
        lines: &[&str],
    ) -> Result<(Self, usize), ParseLineError> {
        if lines.len() < 8 {
            return Err(ParseLineError::UnexpectedEndOf);
        }

        let (sv_id, epoch, af0, af1, af2) = parse_epoch_line(lines[0])?;
        let sv_id = if sv_id.is_empty() {
            sv_from_marker.to_string()
        } else {
            sv_id
        };

        // BO1
        let iod_nav = req_field(lines[1], 4..23, "iod_nav")?;
        let crs = req_field(lines[1], 23..42, "crs")?;
        let delta_n = req_field(lines[1], 42..61, "delta_n")?;
        let m0 = req_field(lines[1], 61..80, "m0")?;

        // BO2
        let cuc = req_field(lines[2], 4..23, "cuc")?;
        let e = req_field(lines[2], 23..42, "e")?;
        let cus = req_field(lines[2], 42..61, "cus")?;
        let sqrt_a = req_field(lines[2], 61..80, "sqrt_a")?;

        // BO3
        let toe = req_field(lines[3], 4..23, "toe")?;
        let cic = req_field(lines[3], 23..42, "cic")?;
        let omega0 = req_field(lines[3], 42..61, "omega0")?;
        let cis = req_field(lines[3], 61..80, "cis")?;

        // BO4
        let i0 = req_field(lines[4], 4..23, "i0")?;
        let crc = req_field(lines[4], 23..42, "crc")?;
        let omega = req_field(lines[4], 42..61, "omega")?;
        let omega_dot = req_field(lines[4], 61..80, "omega_dot")?;

        // BO5 — spare in position 61..80 might be empty
        let idot = req_field(lines[5], 4..23, "idot")?;
        let data_src = req_field(lines[5], 23..42, "data_src")?;
        let gal_week = req_field(lines[5], 42..61, "gal_week")?;
        // let _spare = req_field(lines[5], 61..80, "spare")?;

        // BO6
        let sisa = req_field(lines[6], 4..23, "sisa")?;
        let sv_health = req_field(lines[6], 23..42, "sv_health")?;
        let bgd_e5a_e1 = req_field(lines[6], 42..61, "bgd_e5a_e1")?;
        let bgd_e5b_e1 = field(lines[6], 61..80).unwrap_or(0.0); // only INAV

        // BO7 — only transmission_time; rest are spares
        let transmission_time = req_field(lines[7], 4..23, "transmission_time")?;

        Ok((
            GalileoEphemeris {
                sv_id,
                msg_type: msg_type.to_string(),
                epoch,
                sv_clock_bias: af0,
                sv_clock_drift: af1,
                sv_clock_drift_rate: af2,
                iod_nav,
                crs,
                delta_n,
                m0,
                cuc,
                e,
                cus,
                sqrt_a,
                toe,
                cic,
                omega0,
                cis,
                i0,
                crc,
                omega,
                omega_dot,
                idot,
                data_src,
                gal_week,
                sisa,
                sv_health,
                bgd_e5a_e1,
                bgd_e5b_e1,
                transmission_time,
            },
            8,
        ))
    }
}

impl ToKeplerian for GalileoEphemeris {
    fn to_keplerian(&self, t: DateTime<Utc>) -> KeplerianElements {
        // Galileo uses GPS constants
        const MU_GTRF: f64 = 3.986004418e14; // m^3/s^2  (Galileo OS-SIS-ICD §2.1.3)
        const OMEGA_E: f64 = 7.2921151467e-5; // rad/s

        let dt = (t - self.epoch).num_seconds() as f64;

        broadcast_to_keplerian(
            self.sqrt_a,
            self.e,
            self.m0,
            self.delta_n,
            self.omega,
            self.omega0,
            self.omega_dot,
            self.i0,
            self.idot,
            self.crs,
            self.crc,
            self.cus,
            self.cuc,
            self.cis,
            self.cic,
            self.toe,
            dt,
            MU_GTRF,
            OMEGA_E,
            t,
        )
    }
}

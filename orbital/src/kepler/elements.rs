use crate::constants::MU;

type Epoch = chrono::DateTime<chrono::Utc>;

/// Keplerian elements
/// Distances in kilometers, angles in radians, time in UTC
pub struct KeplerianElements {
    pub a: f64,           // Semi-major axis
    pub e: f64,           // Eccentricity
    pub i: f64,           // Inclination
    pub omega_lower: f64, // Argument of periapsis
    pub omega_upper: f64, // Longitude of ascending node
    pub nu: f64,          // True anomaly
    pub epoch: Epoch,     // Epoch of the elements
}

impl KeplerianElements {
    pub fn to_eci(&self) -> (glam::DVec3, glam::DVec3) {
        let p = self.a * (1.0 - self.e * self.e);
        let r_mag = p / (1.0 + self.e * self.nu.cos());
        let h = (MU * p).sqrt();

        let r_perifocal = glam::DVec3::new(r_mag * self.nu.cos(), r_mag * self.nu.sin(), 0.0);

        let v_perifocal = glam::DVec3::new(
            -(MU / h) * self.nu.sin(),
            (MU / h) * (self.e + self.nu.cos()),
            0.0,
        );

        let cos_omega_upper = self.omega_upper.cos();
        let sin_omega_upper = self.omega_upper.sin();
        let cos_omega_lower = self.omega_lower.cos();
        let sin_omega_lower = self.omega_lower.sin();
        let cos_i = self.i.cos();
        let sin_i = self.i.sin();

        let rot_matrix = glam::DMat3::from_cols_array(&[
            cos_omega_upper * cos_omega_lower - sin_omega_upper * sin_omega_lower * cos_i,
            cos_omega_upper * sin_omega_lower + sin_omega_upper * cos_omega_lower * cos_i,
            sin_omega_upper * sin_i,
            -sin_omega_upper * cos_omega_lower - cos_omega_upper * sin_omega_lower * cos_i,
            -sin_omega_upper * sin_omega_lower + cos_omega_upper * cos_omega_lower * cos_i,
            cos_omega_upper * sin_i,
            sin_omega_lower * sin_i,
            -cos_omega_lower * sin_i,
            cos_i,
        ]);

        let r_eci = rot_matrix * r_perifocal;
        let v_eci = rot_matrix * v_perifocal;

        (r_eci, v_eci)
    }
}

pub fn eccentric_to_true(e_anomaly: f64, eccentricity: f64) -> f64 {
    let sin_nu = (1.0 - eccentricity * eccentricity).sqrt() * e_anomaly.sin()
        / (1.0 - eccentricity * e_anomaly.cos());
    let cos_nu = e_anomaly.cos() - eccentricity / (1.0 - eccentricity * e_anomaly.cos());
    sin_nu.atan2(cos_nu)
}

pub fn true_to_eccentric(true_anomaly: f64, eccentricity: f64) -> f64 {
    let sin_e = (1.0 - eccentricity * eccentricity).sqrt() * true_anomaly.sin()
        / (1.0 + eccentricity * true_anomaly.cos());
    let cos_e = (true_anomaly.cos() + eccentricity) / (1.0 + eccentricity * true_anomaly.cos());
    sin_e.atan2(cos_e)
}

pub fn eccentric_to_mean(e_anomaly: f64, eccentricity: f64) -> f64 {
    e_anomaly - eccentricity * e_anomaly.sin()
}

/// Assumes mean anomaly in radians and normalized to [0, 2 pi)
pub fn mean_to_eccentric(mean_anomaly: f64, eccentricity: f64) -> f64 {
    let tolerance = 1e-8;
    let max_iterations = 1000;

    let mut e_n = if eccentricity < 0.8 {
        mean_anomaly
    } else {
        std::f64::consts::PI
    };

    for _ in 0..max_iterations {
        let f = e_n - eccentricity * e_n.sin() - mean_anomaly;
        let f_prime = 1.0 - eccentricity * e_n.cos();
        let delta = f / f_prime;
        e_n -= delta;

        if delta.abs() < tolerance {
            break;
        }
    }

    e_n
}

#[allow(unused_imports)]
mod tests {
    use crate::anomalies::*;

    #[test]
    fn test_eccentric_to_true() {
        let e_anomaly = 1.0;
        let eccentricity = 0.5;
        let true_anomaly = eccentric_to_true(e_anomaly, eccentricity);
        assert!(true_anomaly > 0.0);
    }

    #[test]
    fn test_true_to_eccentric() {
        let true_anomaly = 1.0;
        let eccentricity = 0.5;
        let e_anomaly = true_to_eccentric(true_anomaly, eccentricity);
        assert!(e_anomaly > 0.0);
    }

    #[test]
    fn test_eccentric_to_mean() {
        let e_anomaly = 1.0;
        let eccentricity = 0.5;
        let mean_anomaly = eccentric_to_mean(e_anomaly, eccentricity);
        assert!(mean_anomaly > 0.0);
    }

    #[test]
    fn test_mean_to_eccentric() {
        let mean_anomaly = 1.0;
        let eccentricity = 0.5;
        let e_anomaly = mean_to_eccentric(mean_anomaly, eccentricity);
        assert!(e_anomaly > 0.0);
    }
}

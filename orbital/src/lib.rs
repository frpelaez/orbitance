pub mod anomalies;
pub mod export;
pub mod kepler;
pub mod rinex;

pub use rinex::parser::RinexFile;

const MU: f64 = 398600.4418;

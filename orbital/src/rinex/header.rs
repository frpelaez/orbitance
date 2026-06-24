/// Metadata extracted from header RINEX 4
#[derive(Debug, Default)]
pub struct RinexHeader {
    pub version: f64,
    pub leap_seconds: Option<i32>,
    pub program: Option<String>,
    pub run_by: Option<String>,
    pub doi: Option<String>,
    pub merged_count: Option<u32>,
}

impl RinexHeader {
    /// Parses all header lines (until "END OF HEADER")
    /// Returns the header and the number of consumed lines
    pub fn parse(lines: &[&str]) -> (Self, usize) {
        let mut h = RinexHeader::default();
        let mut consumed = 0;

        for (i, line) in lines.iter().enumerate() {
            consumed = i + 1;
            let label = line.get(60..).unwrap_or("").trim();

            match label {
                "RINEX VERSION / TYPE" => {
                    h.version = line
                        .get(0..9)
                        .and_then(|s| s.trim().parse().ok())
                        .unwrap_or(0.0);
                }
                "PGM / RUN BY / DATE" => {
                    h.program = line.get(0..20).map(|s| s.trim().to_string());
                    h.run_by = line.get(20..40).map(|s| s.trim().to_string());
                }
                "LEAP SECONDS" => {
                    h.leap_seconds = line.get(0..6).and_then(|s| s.trim().parse().ok());
                }
                "MERGED FILE" => {
                    h.merged_count = line.get(0..6).and_then(|s| s.trim().parse().ok());
                }
                "DOI" => {
                    h.doi = line.get(0..60).map(|s| s.trim().to_string());
                }
                "END OF HEADER" => break,
                _ => {}
            }
        }

        (h, consumed)
    }
}

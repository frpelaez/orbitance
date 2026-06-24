use crate::rinex::{
    header::RinexHeader,
    record::{GalileoEphemeris, GpsEphemeris, ParseLineError, RinexRecord},
};
use std::{path::Path, str::FromStr, string::ParseError};

/// Complete result of parsing RINEX 4 Navigation
pub struct RinexFile {
    pub header: RinexHeader,
    pub records: Vec<RinexRecord>,
    pub errors: Vec<(usize, ParseLineError)>,
}

impl RinexFile {
    /// Reads and parses rinex file from disk
    pub fn from_path<P: AsRef<Path>>(path: P) -> Result<Self, std::io::Error> {
        let content = std::fs::read_to_string(path)?;
        Self::from_str(&content).map_err(|e| {
            std::io::Error::new(
                std::io::ErrorKind::InvalidInput,
                format!("Unable to parse input file {e}"),
            )
        })
    }

    /// Returns only the GPS ephemeris correctly parsed
    pub fn gps_ephemerides(&self) -> impl Iterator<Item = &GpsEphemeris> {
        self.records.iter().filter_map(|r| {
            if let RinexRecord::GpsEph(e) = r {
                Some(e)
            } else {
                None
            }
        })
    }

    /// Returns only the Galileo ephemeris correctly parsed
    pub fn galileo_ephemerides(&self) -> impl Iterator<Item = &GalileoEphemeris> {
        self.records.iter().filter_map(|r| {
            if let RinexRecord::GalEph(e) = r {
                Some(e)
            } else {
                None
            }
        })
    }

    pub fn print_summary(&self) {
        let mut gps = 0;
        let mut gal = 0;
        let mut skipped = 0;

        for r in &self.records {
            match r {
                RinexRecord::GpsEph(_) => gps += 1,
                RinexRecord::GalEph(_) => gal += 1,
                RinexRecord::Skipped { lines, .. } => skipped += lines,
            }
        }

        println!(
            "-- RINEX {:.2} Navigation ---------------------",
            self.header.version
        );
        if let Some(ls) = self.header.leap_seconds {
            println!("  Leap seconds  {ls}");
        }
        println!("  GPS  LNAV     {gps} registers");
        println!("  Galileo INAV  {gal} registers");
        println!("  Skipped lines {skipped}");
        if !self.errors.is_empty() {
            println!("  Errors        {}", self.errors.len());
        }
        println!("----------------------------------------------");
    }
}

impl FromStr for RinexFile {
    type Err = ParseError;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        let lines: Vec<&str> = s.lines().collect();
        let mut pos = 0;

        let (header, consumed) = RinexHeader::parse(&lines);
        pos += consumed;

        let mut records = Vec::new();
        let mut errors = Vec::new();

        while pos < lines.len() {
            if !lines[pos].starts_with('>') {
                pos += 1;
                continue;
            }

            let block_start = pos;
            match RinexRecord::parse(&lines[pos..]) {
                Ok((record, consumed)) => {
                    records.push(record);
                    pos += consumed;
                }
                Err(e) => {
                    errors.push((block_start, e));
                    pos += 1;
                    while pos < lines.len() && !lines[pos].starts_with('>') {
                        pos += 1;
                    }
                }
            }
        }

        Ok(RinexFile {
            header,
            records,
            errors,
        })
    }
}

pub fn load_rinex_filebase<P: AsRef<Path>>(
    input_dir: P,
) -> Result<(Vec<RinexFile>, Vec<std::io::Error>), std::io::Error> {
    let mut rinex_files = Vec::new();
    let mut read_errors = Vec::new();

    for dir_entry in std::fs::read_dir(input_dir)? {
        let entry = dir_entry?;
        let path = entry.path();

        if path.is_file() {
            match RinexFile::from_path(path) {
                Ok(rnx) => {
                    rinex_files.push(rnx);
                }
                Err(e) => {
                    read_errors.push(e);
                }
            }
        } else if path.is_dir() {
            match load_rinex_filebase(path) {
                Ok((files, errors)) => {
                    rinex_files.extend(files);
                    read_errors.extend(errors);
                }
                Err(e) => {
                    return Err(e);
                }
            }
        }
    }

    Ok((rinex_files, read_errors))
}

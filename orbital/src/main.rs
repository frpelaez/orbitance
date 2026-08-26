use chrono::Utc;
use orbital::{
    RinexFile,
    export::{ConstellationExport, ConstellationRecord, latest_per_sv},
    rinex::record::ToKeplerian,
};
use std::path::PathBuf;

fn main() {
    let args: Vec<String> = std::env::args().collect();

    let input_path = match args.get(1) {
        Some(p) => p.clone(),
        None => {
            eprintln!("Usage: orbital <input.rnx> [output.json]");
            std::process::exit(1);
        }
    };

    let output_path = match args.get(2) {
        Some(p) => PathBuf::from(p),
        None => {
            let mut p = PathBuf::from(&input_path);
            p.set_extension("json");
            p
        }
    };

    // parse input
    println!("Parsing {input_path}...");
    let file = match RinexFile::from_path(&input_path) {
        Ok(f) => f,
        Err(e) => {
            eprintln!("Error reading {input_path}: {e}");
            std::process::exit(1);
        }
    };

    file.print_summary();

    // get only the latest record per SV
    let galileo_all: Vec<_> = file.galileo_ephemerides().cloned().collect();
    let galileo_deduped = latest_per_sv(galileo_all.into_iter());

    println!(
        "\n-- Galileo constellation ({} SVs) ------------",
        galileo_deduped.len()
    );

    let now = Utc::now();
    let mut records = Vec::new();

    for eph in &galileo_deduped {
        let kep = eph.to_keplerian(now);
        let (r, _) = kep.to_eci();

        println!(
            "  [{}] E{} | a={:.1} km | e={:.6} | i={:.2}deg | r=[{:.0},{:.0},{:.0}] km",
            eph.epoch,
            eph.sv_id,
            kep.a,
            kep.e,
            kep.i.to_degrees(),
            r.x,
            r.y,
            r.z,
        );

        records.push(ConstellationRecord::from(eph));
    }

    if !file.errors.is_empty() {
        println!(
            "\n-- Parsing errors ({}) ----------------------",
            file.errors.len()
        );
        for (line_no, err) in file.errors.iter().take(10) {
            println!("  line {line_no}: {err}");
        }
    }

    // export to JSON
    let export = ConstellationExport {
        generated_at: now.to_rfc3339(),
        source: input_path.clone(),
        scale_note:
            "distances in km, angles in radians, frame is ECI Z-up X-toward-vernal-equinox J2000"
                .to_string(),
        satellites: records,
    };

    let json = match serde_json::to_string_pretty(&export) {
        Ok(j) => j,
        Err(e) => {
            eprintln!("JSON serialization error: {e}");
            std::process::exit(1);
        }
    };

    match std::fs::write(&output_path, &json) {
        Ok(_) => println!(
            "\nExported {} satellites to {}",
            galileo_deduped.len(),
            output_path.display()
        ),
        Err(e) => {
            eprintln!("Error writing {}: {e}", output_path.display());
            std::process::exit(1);
        }
    }
}

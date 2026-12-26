use std::fs::File;
use std::io::copy;
use std::process::ExitCode;

fn main() -> ExitCode {
    let Some(path) = std::env::args().nth(1) else {
        eprintln!("usage: verify-zip-rs <module.zip>");
        return ExitCode::from(2);
    };
    let file = match File::open(&path) {
        Ok(f) => f,
        Err(e) => {
            eprintln!("open {path}: {e}");
            return ExitCode::from(1);
        }
    };
    let mut archive = match zip::ZipArchive::new(file) {
        Ok(a) => a,
        Err(e) => {
            eprintln!("read zip archive: {e}");
            return ExitCode::from(1);
        }
    };
    let len = archive.len();
    for i in 0..len {
        let mut entry = match archive.by_index(i) {
            Ok(e) => e,
            Err(e) => {
                eprintln!("entry {i}: {e}");
                return ExitCode::from(1);
            }
        };
        // zip crate v9: name() returns Result<Cow<str>, ZipError>.
        let name = entry
            .name()
            .map(|n| n.into_owned())
            .unwrap_or_else(|_| format!("<entry {i}>"));
        let mut sink = std::io::sink();
        if let Err(e) = copy(&mut entry, &mut sink) {
            eprintln!("decompress {name}: {e}");
            return ExitCode::from(1);
        }
    }
    println!("rust zip extraction OK: {len} entries");
    ExitCode::SUCCESS
}

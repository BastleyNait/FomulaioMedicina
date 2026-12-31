// Uso: tinyasr-cli <modelo.tzf> <silero_vad.onnx> <tinypar.tpar|-> <audio.f32> <salida.txt> [idioma] [beam] [hilos]
// audio.f32: PCM float32 little-endian, mono, 16 kHz (ffmpeg -f f32le -ac 1 -ar 16000)
use std::io::Write;
fn main() {
    let a: Vec<String> = std::env::args().collect();
    if a.len() < 6 { eprintln!("uso: tinyasr-cli modelo.tzf vad.onnx tinypar.tpar|- audio.f32 salida.txt [es] [beam] [hilos]"); std::process::exit(2) }
    let lang = a.get(6).map(|s| s.as_str()).unwrap_or("es");
    let beam: usize = a.get(7).and_then(|s| s.parse().ok()).unwrap_or(tinyasr::DEFAULT_BEAM);
    let threads: usize = a.get(8).and_then(|s| s.parse().ok())
        .unwrap_or_else(|| std::thread::available_parallelism().map(|n| n.get()).unwrap_or(4));
    let mut m = tinyasr::Models::load_file(&a[1], &a[2]).unwrap_or_else(|e| { eprintln!("error modelo: {e}"); std::process::exit(1) });
    if a[3] != "-" { m.set_para_file(Some(std::path::Path::new(&a[3]))).unwrap_or_else(|e| { eprintln!("error tinypar: {e}"); std::process::exit(1) }); }
    m.set_threads(threads);
    let raw = std::fs::read(&a[4]).expect("no se pudo leer el audio");
    let pcm: Vec<f32> = raw.chunks_exact(4).map(|b| f32::from_le_bytes([b[0], b[1], b[2], b[3]])).collect();
    let total = pcm.len() as f32 / 16000.0;
    let t0 = std::time::Instant::now();
    let mut t = tinyasr::Transcription::new(&m, lang, beam).unwrap_or_else(|e| { eprintln!("error idioma: {e}"); std::process::exit(1) });
    t.push(&pcm);
    t.finish();
    let mut text = String::new();
    while let Some(piece) = t.next() {
        for w in piece {
            let needs_space = !(w.join || text.is_empty() || text.ends_with('\n') || w.text.starts_with('\n'));
            if needs_space { text.push(' '); }
            text.push_str(&w.text);
        }
        eprint!("\rprogreso: {:.0}%   ", (t.position() / total.max(0.001) * 100.0).min(100.0));
    }
    let mut f = std::fs::File::create(&a[5]).expect("no se pudo crear el txt");
    f.write_all(text.trim().as_bytes()).unwrap();
    f.write_all(b"\n").unwrap();
    eprintln!("\rlisto en {:.1} s (audio {:.1} min, beam {beam}, {threads} hilos)", t0.elapsed().as_secs_f32(), total / 60.0);
}

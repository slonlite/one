//! tinyasr-cli <model.tzf> <silero_vad.onnx> <lang> <16k mono s16 wav> <out.json>
//! The output has the same shape as `whisper-cli -oj`, so YouTolmach reads both alike.
use std::{env, fs, process::ExitCode};
use tinyasr::{Files, Models, Transcription, Word};

fn read_wav(path: &str) -> Result<Vec<f32>, String> {
    let b = fs::read(path).map_err(|e| format!("{path}: {e}"))?;
    if b.len() < 12 || &b[..4] != b"RIFF" || &b[8..12] != b"WAVE" {
        return Err("not a WAV file".into());
    }
    let mut p = 12;
    let mut format_ok = false;
    while p + 8 <= b.len() {
        let size = u32::from_le_bytes(b[p + 4..p + 8].try_into().unwrap()) as usize;
        let data = &b[p + 8..b.len().min(p + 8 + size)];
        match &b[p..p + 4] {
            b"fmt " if data.len() >= 16 => {
                let u16at = |i: usize| u16::from_le_bytes([data[i], data[i + 1]]);
                let rate = u32::from_le_bytes(data[4..8].try_into().unwrap());
                format_ok = u16at(0) == 1 && u16at(2) == 1 && rate == 16000 && u16at(14) == 16;
            }
            b"data" if format_ok => {
                return Ok(data.chunks_exact(2).map(|s| i16::from_le_bytes([s[0], s[1]]) as f32 / 32768.0).collect());
            }
            _ => {}
        }
        p += 8 + size + (size & 1);
    }
    Err("expected 16 kHz mono 16-bit PCM WAV".into())
}

fn escape(s: &str) -> String {
    s.chars()
        .map(|c| match c {
            '"' => "\\\"".to_string(),
            '\\' => "\\\\".to_string(),
            c if (c as u32) < 32 => " ".to_string(),
            c => c.to_string(),
        })
        .collect()
}

/// One segment per sentence, so that the dubbing follows the original timing closely.
fn add(words: &[Word], out: &mut Vec<String>) {
    let mut text = String::new();
    let mut start = 0.0;
    for (i, w) in words.iter().enumerate() {
        if text.is_empty() {
            start = w.start;
        } else if !w.join {
            text.push(' ');
        }
        text.push_str(w.text.trim_start_matches('\n'));
        if i + 1 == words.len() || w.text.ends_with(['.', '?', '!']) {
            if !text.trim().is_empty() {
                out.push(format!(
                    "{{\"offsets\":{{\"from\":{},\"to\":{}}},\"text\":\"{}\"}}",
                    (start * 1000.0) as u64, (w.end * 1000.0) as u64, escape(text.trim())
                ));
            }
            text.clear();
        }
    }
}

fn run() -> Result<(), String> {
    // args_os + into_string: a non-UTF-8 argument is an error message, not a panic
    let a: Vec<String> = env::args_os().skip(1)
        .map(|s| s.into_string().map_err(|_| "argument is not valid Unicode".to_string()))
        .collect::<Result<_, _>>()?;
    let [model, vad, lang, wav, out] = a.as_slice() else {
        return Err("usage: tinyasr-cli <model.tzf> <silero_vad.onnx> <lang> <wav> <out.json>".into());
    };
    let read = |p: &str| fs::read(p).map_err(|e| format!("{p}: {e}"));
    let (asr, vad) = (read(model)?, read(vad)?);
    let mut models = Models::load(Files { asr: &asr, vad: &vad })?;
    models.set_threads(std::thread::available_parallelism().map_or(2, |n| n.get().min(4)));
    let pcm = read_wav(wav)?;
    let mut t = Transcription::new(&models, lang, tinyasr::DEFAULT_BEAM)?;
    let mut segments = Vec::new();
    for (i, chunk) in pcm.chunks(16000 * 10).enumerate() {
        t.push(chunk);
        for words in t.by_ref() {
            add(&words, &mut segments);
        }
        eprintln!("progress = {}%", (100 * (i * 16000 * 10 + chunk.len())) / pcm.len().max(1));
    }
    t.finish();
    for words in t {
        add(&words, &mut segments);
    }
    fs::write(out, format!("{{\"transcription\":[{}]}}", segments.join(","))).map_err(|e| format!("{out}: {e}"))
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("tinyasr-cli: {e}");
            ExitCode::FAILURE
        }
    }
}

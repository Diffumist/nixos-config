use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process;
use std::thread;

use tinyasr::{DEFAULT_BEAM, Models, SAMPLE_RATE, Transcription, lid};

struct Config {
    model_dir: PathBuf,
    lang: String,
    threads: usize,
    audio_path: PathBuf,
}

fn usage() -> ! {
    eprintln!(
        "usage: tinyasr [--model-dir DIR] [--lang auto|zh-Hans|en] [--threads N] <audio.wav>"
    );
    process::exit(2);
}

fn parse_args() -> Config {
    let default_dir = env::var("TINYASR_MODEL_DIR")
        .ok()
        .or_else(|| option_env!("TINYASR_MODEL_DIR").map(str::to_owned))
        .unwrap_or_else(|| ".".to_owned());
    let default_threads = thread::available_parallelism()
        .map(|n| n.get().min(4))
        .unwrap_or(1);

    let mut model_dir = PathBuf::from(default_dir);
    let mut lang = "auto".to_owned();
    let mut threads = default_threads;
    let mut audio_path = None;

    let mut args = env::args().skip(1);
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--model-dir" => model_dir = PathBuf::from(args.next().unwrap_or_else(|| usage())),
            "--lang" => lang = args.next().unwrap_or_else(|| usage()),
            "--threads" => {
                let raw = args.next().unwrap_or_else(|| usage());
                threads = raw.parse::<usize>().unwrap_or_else(|_| usage()).max(1);
            }
            "-h" | "--help" => usage(),
            _ if audio_path.is_none() => audio_path = Some(PathBuf::from(arg)),
            _ => usage(),
        }
    }

    let Some(audio_path) = audio_path else {
        usage();
    };

    Config {
        model_dir,
        lang,
        threads,
        audio_path,
    }
}

fn read_u16_le(bytes: &[u8], off: usize) -> Option<u16> {
    Some(u16::from_le_bytes(bytes.get(off..off + 2)?.try_into().ok()?))
}

fn read_u32_le(bytes: &[u8], off: usize) -> Option<u32> {
    Some(u32::from_le_bytes(bytes.get(off..off + 4)?.try_into().ok()?))
}

fn read_wav_16k(path: &Path) -> Result<Vec<f32>, String> {
    let raw = fs::read(path).map_err(|e| format!("read {}: {e}", path.display()))?;
    if raw.len() < 12 || &raw[0..4] != b"RIFF" || &raw[8..12] != b"WAVE" {
        return Err("not a RIFF/WAVE file".to_owned());
    }

    let mut audio_format = 0u16;
    let mut channels = 0u16;
    let mut sample_rate = 0u32;
    let mut bits_per_sample = 0u16;
    let mut data: Option<&[u8]> = None;

    let mut pos = 12usize;
    while pos + 8 <= raw.len() {
        let id = &raw[pos..pos + 4];
        let size = read_u32_le(&raw, pos + 4).unwrap_or(0) as usize;
        pos += 8;
        let end = pos.saturating_add(size).min(raw.len());
        let chunk = &raw[pos..end];
        if id == b"fmt " && chunk.len() >= 16 {
            audio_format = read_u16_le(chunk, 0).unwrap_or(0);
            channels = read_u16_le(chunk, 2).unwrap_or(0);
            sample_rate = read_u32_le(chunk, 4).unwrap_or(0);
            bits_per_sample = read_u16_le(chunk, 14).unwrap_or(0);
        } else if id == b"data" {
            data = Some(chunk);
        }
        pos = end + (size & 1);
    }

    if audio_format != 1 || bits_per_sample != 16 || channels == 0 || sample_rate == 0 {
        return Err(format!(
            "unsupported WAV format (fmt={audio_format}, ch={channels}, sr={sample_rate}, bits={bits_per_sample})"
        ));
    }
    let data = data.ok_or_else(|| "WAV missing data chunk".to_owned())?;
    let frame_bytes = (channels as usize) * 2;
    let frames = data.len() / frame_bytes;
    let mut mono = Vec::with_capacity(frames);
    let scale = 1.0f32 / (32768.0 * f32::from(channels));
    for frame in data.chunks_exact(frame_bytes) {
        let mut sum = 0.0f32;
        for ch in frame.chunks_exact(2) {
            sum += f32::from(i16::from_le_bytes([ch[0], ch[1]]));
        }
        mono.push(sum * scale);
    }

    if sample_rate == SAMPLE_RATE || mono.is_empty() {
        return Ok(mono);
    }

    let out_len = ((mono.len() as u64) * u64::from(SAMPLE_RATE) / u64::from(sample_rate)) as usize;
    let ratio = (sample_rate as f64) / f64::from(SAMPLE_RATE);
    let mut out = Vec::with_capacity(out_len);
    for i in 0..out_len {
        let src = (i as f64) * ratio;
        let idx = src as usize;
        let frac = (src - (idx as f64)) as f32;
        let a = mono[idx.min(mono.len() - 1)];
        let b = mono[(idx + 1).min(mono.len() - 1)];
        out.push(a + (b - a) * frac);
    }
    Ok(out)
}

fn detect_lang(model_dir: &Path, vad_bytes: &[u8], audio: &[f32], threads: usize) -> Result<Option<String>, String> {
    let lid_path = model_dir.join("tinylid.bin");
    let mut detector = lid::Model::from_file(&lid_path).map_err(|e| format!("{}: {e}", lid_path.display()))?;
    detector.set_vad(vad_bytes).map_err(|e| format!("tinylid vad: {e}"))?;
    detector.set_threads(threads);
    Ok(detector.detect(audio, &["zh-Hans", "en"]).map(|(lang, _)| lang))
}

fn model_filename(lang: &str) -> Result<&'static str, String> {
    if lang.eq_ignore_ascii_case("zh") || lang.to_ascii_lowercase().starts_with("zh-") {
        Ok("zh.tzf")
    } else if lang.eq_ignore_ascii_case("en") || lang.to_ascii_lowercase().starts_with("en-") {
        Ok("en-ru-uk.tzf")
    } else {
        Err(format!("unsupported language: {lang}"))
    }
}

fn run(cfg: &Config) -> Result<String, String> {
    let audio = read_wav_16k(&cfg.audio_path)?;
    if audio.is_empty() {
        return Ok(String::new());
    }

    let vad_path = cfg.model_dir.join("silero_vad.onnx");
    let vad_bytes = fs::read(&vad_path).map_err(|e| format!("read {}: {e}", vad_path.display()))?;

    let lang = if cfg.lang == "auto" {
        match detect_lang(&cfg.model_dir, &vad_bytes, &audio, cfg.threads)? {
            Some(l) => l,
            None => return Ok(String::new()),
        }
    } else {
        cfg.lang.clone()
    };

    let asr_path = cfg.model_dir.join(model_filename(&lang)?);
    let mut models = Models::load_file(&asr_path, &vad_path)
        .map_err(|e| format!("load {}: {e}", asr_path.display()))?;
    models.set_threads(cfg.threads);

    let mut tr = Transcription::new(&models, &lang, DEFAULT_BEAM)?;
    tr.push(&audio);
    tr.finish();

    let mut out = String::new();
    for piece in tr {
        for word in piece {
            if !word.join && !out.is_empty() && !out.ends_with([' ', '\n']) {
                out.push(' ');
            }
            out.push_str(&word.text);
        }
    }
    Ok(out.trim().to_owned())
}

fn main() {
    let cfg = parse_args();
    match run(&cfg) {
        Ok(text) => {
            if !text.is_empty() {
                println!("{text}");
            }
        }
        Err(e) => {
            eprintln!("tinyasr: {e}");
            process::exit(1);
        }
    }
}

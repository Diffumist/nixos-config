use std::env;
use std::fs;
use std::io::{self, BufRead, BufWriter, Write};
use std::path::{Path, PathBuf};
use std::process;

use chibi_core::memory;
use mili_web::Mili;

const SAMPLE_RATE: u32 = 24_000;
const INTER_SENTENCE_SILENCE_SAMPLES: usize = (SAMPLE_RATE as usize) * 120 / 1000;

struct Config {
    model_dir: PathBuf,
    voice: String,
    use_yomi: bool,
    speed_scale: f32,
    user_dict_zh: Option<PathBuf>,
    user_dict_en: Option<PathBuf>,
    stdin_mode: bool,
    text: Option<String>,
    out_path: Option<PathBuf>,
}

fn usage() -> ! {
    eprintln!(
        "usage:\n  mili-tts [--model-dir DIR] [--voice NAME] [--no-yomi] [--speed SCALE] [--user-dict-zh FILE] [--user-dict-en FILE] <text> <out.sln24|out.wav>\n  mili-tts [--model-dir DIR] [--voice NAME] [--no-yomi] [--speed SCALE] [--user-dict-zh FILE] [--user-dict-en FILE] --stdin"
    );
    process::exit(2);
}

fn parse_args() -> Config {
    let default_dir = env::var("MILI_TTS_MODEL_DIR")
        .ok()
        .or_else(|| option_env!("MILI_TTS_MODEL_DIR").map(str::to_owned))
        .unwrap_or_else(|| ".".to_owned());

    let mut cfg = Config {
        model_dir: PathBuf::from(default_dir),
        voice: "luchuan".to_owned(),
        use_yomi: true,
        speed_scale: 1.0,
        user_dict_zh: None,
        user_dict_en: None,
        stdin_mode: false,
        text: None,
        out_path: None,
    };

    let mut args = env::args().skip(1);
    let mut positional = Vec::new();
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--model-dir" => cfg.model_dir = PathBuf::from(args.next().unwrap_or_else(|| usage())),
            "--voice" => cfg.voice = args.next().unwrap_or_else(|| usage()),
            "--no-yomi" => cfg.use_yomi = false,
            "--speed" => {
                let raw = args.next().unwrap_or_else(|| usage());
                cfg.speed_scale = raw.parse::<f32>().unwrap_or_else(|_| usage());
            }
            "--user-dict-zh" => {
                cfg.user_dict_zh = Some(PathBuf::from(args.next().unwrap_or_else(|| usage())));
            }
            "--user-dict-en" => {
                cfg.user_dict_en = Some(PathBuf::from(args.next().unwrap_or_else(|| usage())));
            }
            "--stdin" => cfg.stdin_mode = true,
            "-h" | "--help" => usage(),
            _ => positional.push(arg),
        }
    }

    if cfg.stdin_mode {
        if !positional.is_empty() {
            usage();
        }
    } else if positional.len() == 2 {
        cfg.text = Some(positional.remove(0));
        cfg.out_path = Some(PathBuf::from(positional.remove(0)));
    } else {
        usage();
    }

    cfg
}

fn load_engine(cfg: &Config) -> Result<(Mili, usize), String> {
    let mut mili = Mili::default();

    if cfg.use_yomi {
        let yomi_path = cfg.model_dir.join("yomi.gguf");
        let yomi_bytes =
            fs::read(&yomi_path).map_err(|e| format!("read {}: {e}", yomi_path.display()))?;
        mili.load_yomi_bytes(&yomi_bytes)?;
    }

    if let Some(path) = &cfg.user_dict_zh {
        let dict =
            fs::read_to_string(path).map_err(|e| format!("read {}: {e}", path.display()))?;
        mili.set_user_dict_zh_str(&dict)?;
    }

    if let Some(path) = &cfg.user_dict_en {
        let dict =
            fs::read_to_string(path).map_err(|e| format!("read {}: {e}", path.display()))?;
        mili.set_user_dict_en_str(&dict)?;
    }

    let trunk_path = cfg.model_dir.join("trunk.gguf");
    let trunk_raw =
        fs::read(&trunk_path).map_err(|e| format!("read {}: {e}", trunk_path.display()))?;
    mili.load_trunk_static(memory::leak_aligned(&trunk_raw))?;

    let adapter_path = cfg.model_dir.join(format!("{}.film.gguf", cfg.voice));
    let adapter_raw =
        fs::read(&adapter_path).map_err(|e| format!("read {}: {e}", adapter_path.display()))?;
    let adapter = mili.load_adapter_static(memory::leak_aligned(&adapter_raw))?;

    Ok((mili, adapter))
}

fn synth_text(mili: &Mili, adapter: usize, speed_scale: f32, text: &str) -> Result<Vec<i16>, String> {
    let sentences = mili.read_bilingual(text);
    if sentences.is_empty() {
        return Err("no pronounceable text".to_owned());
    }

    let mut pcm = Vec::new();
    for (idx, sent) in sentences.iter().enumerate() {
        if idx > 0 {
            pcm.resize(pcm.len() + INTER_SENTENCE_SILENCE_SAMPLES, 0);
        }
        let speed = sent.default_speed * speed_scale;
        let speech = mili.synthesize_with_adapter(&sent.symbols, &sent.tones, adapter, speed, 0.0, 0)?;
        let samples = speech.audio();
        pcm.reserve(samples.len());
        for s in samples {
            let clamped = s.clamp(-1.0, 1.0);
            pcm.push((clamped * 32767.0).round() as i16);
        }
    }
    Ok(pcm)
}

fn write_audio(path: &Path, pcm: &[i16]) -> io::Result<()> {
    let file = fs::File::create(path)?;
    let mut out = BufWriter::new(file);
    let is_wav = path
        .extension()
        .and_then(|e| e.to_str())
        .is_some_and(|e| e.eq_ignore_ascii_case("wav"));

    if is_wav {
        let data_bytes = (pcm.len() * 2) as u32;
        out.write_all(b"RIFF")?;
        out.write_all(&(36 + data_bytes).to_le_bytes())?;
        out.write_all(b"WAVEfmt ")?;
        out.write_all(&16u32.to_le_bytes())?;
        out.write_all(&1u16.to_le_bytes())?; // PCM
        out.write_all(&1u16.to_le_bytes())?; // mono
        out.write_all(&SAMPLE_RATE.to_le_bytes())?;
        out.write_all(&(SAMPLE_RATE * 2).to_le_bytes())?;
        out.write_all(&2u16.to_le_bytes())?;
        out.write_all(&16u16.to_le_bytes())?;
        out.write_all(b"data")?;
        out.write_all(&data_bytes.to_le_bytes())?;
    }

    for &sample in pcm {
        out.write_all(&sample.to_le_bytes())?;
    }
    out.flush()
}

fn run_one(mili: &Mili, adapter: usize, speed_scale: f32, text: &str, out_path: &Path) -> Result<usize, String> {
    let pcm = synth_text(mili, adapter, speed_scale, text)?;
    write_audio(out_path, &pcm).map_err(|e| format!("write {}: {e}", out_path.display()))?;
    Ok(pcm.len())
}

fn main() {
    let cfg = parse_args();
    let (mili, adapter) = match load_engine(&cfg) {
        Ok(v) => v,
        Err(e) => {
            eprintln!("mili-tts: {e}");
            process::exit(1);
        }
    };

    if !cfg.stdin_mode {
        let text = cfg.text.as_deref().unwrap();
        let out_path = cfg.out_path.as_deref().unwrap();
        if let Err(e) = run_one(&mili, adapter, cfg.speed_scale, text, out_path) {
            eprintln!("mili-tts: {e}");
            process::exit(1);
        }
        return;
    }

    let mut stdout = io::stdout().lock();
    if writeln!(stdout, "READY").is_err() || stdout.flush().is_err() {
        return;
    }

    let stdin = io::stdin().lock();
    for line in stdin.lines() {
        let Ok(line) = line else { break };
        let line = line.trim_end_matches(['\r', '\n']);
        if line.is_empty() {
            continue;
        }
        let Some((out_str, text)) = line.split_once('\t') else {
            let _ = writeln!(stdout, "ERR expected <path>\\t<text>");
            let _ = stdout.flush();
            continue;
        };
        match run_one(&mili, adapter, cfg.speed_scale, text, Path::new(out_str)) {
            Ok(samples) => {
                let _ = writeln!(stdout, "OK {samples}");
            }
            Err(e) => {
                let _ = writeln!(stdout, "ERR {e}");
            }
        }
        let _ = stdout.flush();
    }
}

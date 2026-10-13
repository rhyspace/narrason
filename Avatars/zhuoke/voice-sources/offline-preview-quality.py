from pathlib import Path
import subprocess, json, hashlib, datetime, re
import numpy as np
import torch, whisper

EXPECTED = "复杂的知识可以讲得清楚，也可以讲得有趣。保持事实准确，把关键关系解释明白，让每一段讲述都自然、从容。"
OUT = Path("voices/2026-10-02/verification")
FILES = [OUT / f"{person}-qwen-audio-3.0-tts-{engine}-preview.mp3" for person in ["luozhenyu", "zhuoke"] for engine in ["flash", "plus"]]
assert all(f.is_file() for f in FILES), "All four preview files must exist before this offline check."

def normalize(text):
    return re.sub(r"[^\u4e00-\u9fffA-Za-z0-9]", "", text).lower()

def levenshtein(a, b):
    row = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        nxt = [i]
        for j, cb in enumerate(b, 1):
            nxt.append(min(nxt[-1] + 1, row[j] + 1, row[j-1] + (ca != cb)))
        row = nxt
    return row[-1]

torch.set_num_threads(4)
model_path = "/Users/caoyunyu/.cache/whisper/small.pt"
model = whisper.load_model(model_path, device="cpu")
results = []
for fn in FILES:
    probe = json.loads(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration:stream=codec_name,sample_rate,channels,bit_rate", "-of", "json", str(fn)], capture_output=True, text=True, check=True).stdout)
    # Decode the entire file, rather than validating just the header or a short preview.
    decode = subprocess.run(["ffmpeg", "-v", "error", "-i", str(fn), "-f", "f32le", "-ac", "1", "-ar", "16000", "-"], capture_output=True)
    if decode.returncode != 0:
        raise RuntimeError(f"Decode failed for {fn.name}: {decode.stderr.decode(errors='replace')[:800]}")
    x = np.frombuffer(decode.stdout, dtype=np.float32).copy()
    assert len(x) > 0 and np.isfinite(x).all(), f"Empty or nonfinite audio: {fn.name}"
    absx = np.abs(x)
    frames = x[:len(x)//1600*1600].reshape(-1, 1600)
    rms100ms = np.sqrt(np.mean(frames.astype(np.float64)**2, axis=1))
    run = best = 0
    for quiet in rms100ms < 0.01:
        run = run + 1 if quiet else 0
        best = max(best, run)
    transcript = model.transcribe(x, language="zh", fp16=False, verbose=False, temperature=0.0)
    observed = transcript["text"].strip()
    distance = levenshtein(normalize(EXPECTED), normalize(observed))
    source = probe["streams"][0]
    result = {
        "file": fn.name,
        "sha256": hashlib.sha256(fn.read_bytes()).hexdigest(),
        "bytes": fn.stat().st_size,
        "codec": source.get("codec_name"),
        "sample_rate": int(source.get("sample_rate", 0)),
        "channels": source.get("channels"),
        "duration_seconds": round(float(probe["format"]["duration"]), 3),
        "full_decode_ok": True,
        "decoded_duration_seconds": round(len(x)/16000, 3),
        "decoded_rms_dbfs": round(float(20*np.log10(max(np.sqrt(np.mean(x.astype(np.float64)**2)), 1e-12))), 2),
        "decoded_peak_dbfs": round(float(20*np.log10(max(absx.max(), 1e-12))), 2),
        "decoded_samples_abs_ge_0_999": int((absx >= .999).sum()),
        "decoded_samples_abs_gt_1": int((absx > 1).sum()),
        "max_quiet_gap_below_minus40db_seconds": round(best*.1, 2),
        "asr_transcript": observed,
        "normalized_expected_characters": len(normalize(EXPECTED)),
        "asr_edit_distance": distance,
        "asr_character_error_rate": round(distance/len(normalize(EXPECTED)), 4),
        "asr_exact_normalized_match": normalize(EXPECTED) == normalize(observed),
        "check_type": "Offline decode, signal metrics and ASR; no auditory listening or perceptual identity comparison."
    }
    results.append(result)
    print(json.dumps(result, ensure_ascii=False), flush=True)

report = {
    "checked_at": datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))).isoformat(),
    "expected_text": EXPECTED,
    "local_asr_model": model_path,
    "asr_device": "cpu",
    "no_cloud_asr_uploads": True,
    "all_four_full_decodes_ok": all(r["full_decode_ok"] for r in results),
    "preview_results": results,
    "limits": "ASR verifies textual intelligibility approximately and signal metrics detect technical defects. This check cannot establish speaker resemblance or subjective naturalness; no claim of ear listening."
}
(OUT / "preview-audio-quality.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
print("Saved", OUT / "preview-audio-quality.json", flush=True)

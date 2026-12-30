"""
로컬 mlx-whisper-server(/v1/audio/transcriptions)에 오디오 파일을 전송해
타임스탬프가 포함된 텍스트(.txt)와 원본 JSON(.json) 전사본을 저장하는 유틸리티.
"""

from __future__ import annotations

import json
import subprocess
import sys
import time
from pathlib import Path


def format_timestamp(seconds: float) -> str:
    """초 단위 시간을 HH:MM:SS 또는 MM:SS 형식으로 변환한다."""
    total_sec = int(max(0.0, seconds))
    hours, rem = divmod(total_sec, 3600)
    minutes, secs = divmod(rem, 60)
    if hours > 0:
        return f"{hours:02d}:{minutes:02d}:{secs:02d}"
    return f"{minutes:02d}:{secs:02d}"


def transcribe_audio(
    audio_path: Path,
    output_dir: Path,
    output_stem: str | None = None,
    server_url: str = "http://127.0.0.1:8000/v1/audio/transcriptions",
    language: str = "ko",
) -> tuple[Path, Path]:
    """로컬 STT 서버로 오디오를 재전사하고 .json 및 .txt 결과 파일 경로를 반환한다."""
    if not audio_path.exists():
        raise FileNotFoundError(f"Audio file not found: {audio_path}")

    output_dir.mkdir(parents=True, exist_ok=True)
    stem = output_stem or f"{audio_path.parent.name}_{audio_path.stem}"
    json_out = output_dir / f"{stem}.json"
    txt_out = output_dir / f"{stem}.txt"

    start = time.time()
    proc = subprocess.run(
        [
            "curl",
            "-sS",
            "--max-time",
            "600",
            "-X",
            "POST",
            server_url,
            "-F",
            f"file=@{audio_path}",
            "-F",
            "model=whisper-large-v3-turbo",
            "-F",
            f"language={language}",
            "-F",
            "response_format=verbose_json",
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    elapsed = time.time() - start

    data = json.loads(proc.stdout)
    json_out.write_text(
        json.dumps(data, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )

    segments = data.get("segments") or []
    lines: list[str] = []
    if segments:
        for seg in segments:
            ts_start = format_timestamp(float(seg.get("start", 0.0)))
            ts_end = format_timestamp(float(seg.get("end", 0.0)))
            text = (seg.get("text") or "").strip()
            if text:
                lines.append(f"[{ts_start} - {ts_end}] {text}")
    else:
        lines.append((data.get("text") or "").strip())

    txt_out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"Done in {elapsed:.2f}s | segments={len(segments)} | chars={len(data.get('text', ''))}")
    print(f"TXT : {txt_out}")
    print(f"JSON: {json_out}")
    return txt_out, json_out


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("Usage: python3 transcribe_file.py <audio_path> [output_stem]")
        sys.exit(1)

    src = Path(sys.argv[1]).expanduser().resolve()
    stem_arg = sys.argv[2] if len(sys.argv) >= 3 else None
    out_dir = Path("/Users/redforest/Documents/Ollama/transcripts")
    transcribe_audio(src, out_dir, output_stem=stem_arg)

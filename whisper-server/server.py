"""
Apple Silicon(MLX) 기반 OpenAI 호환 로컬 STT(음성 인식) 서버.

주요 기능:
- Cicada 등 OpenAI 호환 음성 인식 클라이언트와 `/v1/audio/transcriptions` 엔드포인트로 연동
- 기본 모델로 `mlx-community/whisper-large-v3-turbo-q4` 사용 (Metal GPU 가속)
- 인프라/DevOps 한국어·영어 혼용 회의에 최적화된 기본 initial_prompt 지원
- 동시 요청 시 Metal GPU 경합을 막기 위한 스레드 락 적용
"""

from __future__ import annotations

import logging
import math
import os
import tempfile
import threading
import time
from pathlib import Path
from typing import Any

# 오프라인 모드 및 텔레메트리 비활성화 (huggingface_hub / mlx_whisper 임포트 전 설정)
os.environ.setdefault("HF_HUB_OFFLINE", "1")
os.environ.setdefault("HF_HUB_DISABLE_TELEMETRY", "1")

import mlx_whisper
import numpy as np
from fastapi import FastAPI, File, Form, HTTPException, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, PlainTextResponse
from huggingface_hub import snapshot_download
from mlx_whisper.audio import load_audio

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
)
logger = logging.getLogger("mlx-whisper-server")

# 기본 MLX Whisper 모델 (환경변수로 교체 가능)
DEFAULT_MODEL_REPO = os.getenv(
    "WHISPER_MODEL_REPO",
    "mlx-community/whisper-large-v3-turbo-q4",
)

# 기본 언어 설정 (빈 문자열이면 Whisper 자동 언어 감지)
DEFAULT_LANGUAGE = os.getenv("WHISPER_LANGUAGE", "ko")

# 한영 혼용 IT/인프라 회의에서 자주 깨지는 용어를 미리 힌트로 제공
DEFAULT_INITIAL_PROMPT = os.getenv(
    "WHISPER_INITIAL_PROMPT",
    (
        "한국어와 영어 기술 용어가 섞인 IT 인프라 및 DevOps 회의입니다. "
        "Kubernetes, Docker, Nginx, Helm, ArgoCD, Prometheus, Grafana, "
        "AWS, EKS, EC2, RDS, VPC, Linux, Ollama, API, PR, 배포, 스테이징, 프로덕션."
    ),
)

# MLX 추론 직렬화용 락 (Metal 동시 커맨드 버퍼 충돌 방지)
_inference_lock = threading.Lock()

# 로컬 스냅샷 경로 인메모리 캐시 (매 요청마다 HF 허브 조회 방지)
_local_model_cache: dict[str, str] = {}
_model_cache_lock = threading.Lock()

# 무음 판별 및 환각(hallucination) 세그먼트 필터링 임계값
SILENCE_RMS_THRESHOLD = 1e-3
SILENCE_PEAK_THRESHOLD = 5e-3
MAX_NO_SPEECH_PROB = 0.6
MAX_COMPRESSION_RATIO = 2.4

# 클라이언트가 OpenAI 표준 모델명(whisper-1 등)을 보내도 로컬 MLX 모델로 매핑
MODEL_ALIAS_MAP: dict[str, str] = {
    "whisper-1": DEFAULT_MODEL_REPO,
    "whisper-large-v3-turbo-q4": "mlx-community/whisper-large-v3-turbo-q4",
    "mlx-community/whisper-large-v3-turbo-q4": "mlx-community/whisper-large-v3-turbo-q4",
    "whisper-large-v3-turbo": "mlx-community/whisper-large-v3-turbo",
    "mlx-community/whisper-large-v3-turbo": "mlx-community/whisper-large-v3-turbo",
    DEFAULT_MODEL_REPO: DEFAULT_MODEL_REPO,
}

app = FastAPI(
    title="MLX Whisper Local STT Server",
    description="OpenAI-compatible /v1/audio/transcriptions server for Apple Silicon",
    version="0.1.0",
)

# 로컬 앱/웹뷰(Cicada 등)에서의 CORS 요청 허용
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


def resolve_model_repo(requested_model: str | None) -> str:
    """클라이언트가 전달한 모델명을 실제 로컬 MLX HuggingFace 리포지토리 ID로 변환한다."""
    if not requested_model:
        return DEFAULT_MODEL_REPO
    return MODEL_ALIAS_MAP.get(requested_model.strip(), DEFAULT_MODEL_REPO)


def resolve_local_model_path(repo_id: str) -> str:
    """HuggingFace 리포지토리 ID를 로컬 캐시 스냅샷 디렉토리 경로로 해석하고 캐싱한다."""
    if os.path.isdir(repo_id):
        return repo_id
    with _model_cache_lock:
        cached = _local_model_cache.get(repo_id)
        if cached and os.path.isdir(cached):
            return cached
        local_path = snapshot_download(repo_id, local_files_only=True)
        _local_model_cache[repo_id] = local_path
        return local_path


def is_silent_audio(audio: np.ndarray) -> bool:
    """디코딩된 float32 오디오 파형의 RMS 에너지와 최대 진폭으로 무음 여부를 판별한다."""
    if audio.size == 0:
        return True
    rms = float(np.sqrt(np.mean(np.square(audio, dtype=np.float64))))
    peak = float(np.max(np.abs(audio)))
    return rms < SILENCE_RMS_THRESHOLD or peak < SILENCE_PEAK_THRESHOLD


def _finite_float(value: Any, default: float = 0.0) -> float:
    """임의의 값을 유한한 Python float로 변환한다. NaN/Inf/변환 불가 시 default를 반환한다."""
    try:
        num = float(value)
    except (TypeError, ValueError):
        return default
    return num if math.isfinite(num) else default


def sanitize_json_value(value: Any) -> Any:
    """NaN/Inf 부동소수점과 numpy 스칼라를 JSON 직렬화 가능한 Python 값으로 재귀 정규화한다."""
    if isinstance(value, bool):
        return value
    if isinstance(value, (float, np.floating)):
        num = float(value)
        return num if math.isfinite(num) else None
    if isinstance(value, np.integer):
        return int(value)
    if isinstance(value, np.ndarray):
        return [sanitize_json_value(item) for item in value.tolist()]
    if isinstance(value, dict):
        return {str(k): sanitize_json_value(v) for k, v in value.items()}
    if isinstance(value, (list, tuple)):
        return [sanitize_json_value(item) for item in value]
    return value


def filter_hallucinated_segments(segments: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """무음 확률이나 압축률이 높은 환각·반복 루프 세그먼트를 제거하고 JSON 안전 값으로 정규화한다."""
    filtered: list[dict[str, Any]] = []
    for seg in segments:
        if not isinstance(seg, dict):
            continue
        no_speech_prob = _finite_float(seg.get("no_speech_prob"), 0.0)
        compression_ratio = _finite_float(seg.get("compression_ratio"), 0.0)
        if no_speech_prob <= MAX_NO_SPEECH_PROB and compression_ratio <= MAX_COMPRESSION_RATIO:
            sanitized = sanitize_json_value(seg)
            sanitized["start"] = _finite_float(seg.get("start"), 0.0)
            sanitized["end"] = _finite_float(seg.get("end"), 0.0)
            filtered.append(sanitized)
    return filtered


def format_transcription_response(
    response_format: str,
    text: str,
    language: str,
    segments: list[dict[str, Any]],
) -> Any:
    """요청된 OpenAI 호환 response_format에 맞춰 응답 객체를 생성한다."""
    fmt = response_format.lower().strip()
    if fmt == "text":
        return PlainTextResponse(content=text)

    if fmt == "verbose_json":
        payload = sanitize_json_value(
            {
                "task": "transcribe",
                "language": language,
                "text": text,
                "segments": segments,
            }
        )
        return JSONResponse(content=payload)

    return JSONResponse(content=sanitize_json_value({"text": text}))


@app.get("/health")
def health_check() -> dict[str, str]:
    """서버 상태 및 기본 모델 정보를 반환하는 헬스체크 엔드포인트."""
    return {
        "status": "ok",
        "model": DEFAULT_MODEL_REPO,
        "default_language": DEFAULT_LANGUAGE or "auto",
    }


@app.get("/v1/models")
def list_models() -> dict[str, Any]:
    """OpenAI 호환 클라이언트 연결 검증용 모델 목록 엔드포인트."""
    now = int(time.time())
    model_ids = [
        "whisper-large-v3-turbo-q4",
        "whisper-large-v3-turbo",
        "whisper-1",
    ]
    return {
        "object": "list",
        "data": [
            {
                "id": model_id,
                "object": "model",
                "created": now,
                "owned_by": "mlx-local",
            }
            for model_id in model_ids
        ],
    }


@app.post("/v1/audio/transcriptions")
async def create_transcription(
    file: UploadFile = File(...),
    model: str = Form("whisper-large-v3-turbo-q4"),
    language: str | None = Form(None),
    prompt: str | None = Form(None),
    response_format: str = Form("json"),
    temperature: float = Form(0.0),
) -> Any:
    """
    OpenAI `/v1/audio/transcriptions` 호환 음성 인식 엔드포인트.

    업로드된 오디오 파일을 임시 경로에 저장한 뒤 MLX Whisper로 추론하고,
    요청된 포맷(`json`, `verbose_json`, `text`)으로 결과를 반환한다.
    """
    suffix = Path(file.filename or "audio.wav").suffix or ".wav"
    tmp_path: str | None = None

    try:
        audio_bytes = await file.read()
        if not audio_bytes:
            raise HTTPException(status_code=400, detail="Empty audio file.")

        with tempfile.NamedTemporaryFile(delete=False, suffix=suffix) as tmp_file:
            tmp_file.write(audio_bytes)
            tmp_path = tmp_file.name

        target_repo = resolve_model_repo(model)
        effective_lang = (language or DEFAULT_LANGUAGE or "").strip() or None
        effective_prompt = (prompt or DEFAULT_INITIAL_PROMPT or "").strip() or None

        audio = load_audio(tmp_path)
        if is_silent_audio(audio):
            logger.info(
                "Skipped silent audio %s (%d bytes) -> 0 chars",
                file.filename,
                len(audio_bytes),
            )
            return format_transcription_response(
                response_format=response_format,
                text="",
                language=effective_lang or "ko",
                segments=[],
            )

        local_model_path = resolve_local_model_path(target_repo)

        transcribe_kwargs: dict[str, Any] = {
            "path_or_hf_repo": local_model_path,
            "temperature": temperature,
            "condition_on_previous_text": False,  # 반복 환각(hallucination loop) 방지
        }
        if effective_lang:
            transcribe_kwargs["language"] = effective_lang
        if effective_prompt:
            transcribe_kwargs["initial_prompt"] = effective_prompt

        start = time.time()
        with _inference_lock:
            result = mlx_whisper.transcribe(audio, **transcribe_kwargs)
        elapsed = time.time() - start

        raw_segments = result.get("segments")
        if isinstance(raw_segments, list):
            segments = filter_hallucinated_segments(raw_segments)
            text = " ".join(
                seg_text
                for seg in segments
                if (seg_text := (seg.get("text") or "").strip())
            ).strip()
        else:
            segments = []
            text = (result.get("text") or "").strip()

        logger.info(
            "Transcribed %s (%d bytes) in %.2fs -> %d chars",
            file.filename,
            len(audio_bytes),
            elapsed,
            len(text),
        )

        return format_transcription_response(
            response_format=response_format,
            text=text,
            language=result.get("language", effective_lang or "ko"),
            segments=segments,
        )

    except HTTPException:
        raise
    except Exception as exc:
        logger.exception("Transcription failed")
        raise HTTPException(status_code=500, detail=f"Transcription failed: {exc}") from exc
    finally:
        if tmp_path and os.path.exists(tmp_path):
            try:
                os.unlink(tmp_path)
            except OSError:
                pass

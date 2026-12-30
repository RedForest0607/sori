# Sori 로컬 실행 및 운영 가이드

**Sori**는 `wquguru/cicada`를 기반으로 **외부 네트워크 통신을 전면 차단(Loopback-only)**하고, Apple Silicon 로컬 환경에서 **MLX Whisper STT (`whisper-large-v3-turbo`) + Core ML WeSpeaker 화자 분리 + Ollama LLM 회의록 생성**을 수행하는 개인 전용 macOS 앱입니다.

---

## 1. 사전 요구 사항

* **하드웨어 / OS**: Apple Silicon Mac (M1 이상, 권장 메모리 16GB~32GB), macOS 14.4 이상
* **개발/런타임 도구**:
  * Xcode (Swift 6.0+ 툴체인)
  * Homebrew, `uv`, `ffmpeg`
  * Ollama (회의록 생성 시 필요)

```bash
# 필수 도구 설치 여부 확인
xcode-select -p
which uv ffmpeg ollama
```

---

## 2. 최초 환경 세팅 (1회)

### 2.1 MLX Whisper 로컬 STT 서버 가상환경 구성

```bash
cd /Users/redforest/Documents/Ollama/sori

# 독립 가상환경(.venv)에 mlx-whisper, FastAPI, Uvicorn 설치
uv sync --directory whisper-server
```

> **오프라인 모드 주의**: `whisper-server`는 외부 통신 차단을 위해 `HF_HUB_OFFLINE=1`이 기본 활성화되어 있습니다. 새 머신에서 최초 1회만 모델 가중치를 로컬 캐시(`~/.cache/huggingface/hub/`)에 받아두어야 합니다.

```bash
# 최초 1회 모델 캐시 다운로드 (이미 캐시되어 있다면 생략)
HF_HUB_OFFLINE=0 uv run --directory whisper-server python -c \
  "from huggingface_hub import snapshot_download; print(snapshot_download('mlx-community/whisper-large-v3-turbo'))"
```

### 2.2 Ollama 회의록 커스텀 모델 준비 (선택 — 회의록 생성 시)

```bash
# 베이스 모델 다운로드 (미설치 시)
ollama pull exaone3.5:7.8b
ollama pull qwen3:14b

# 회의록 전용 커스텀 모델 빌드 (num_ctx 16384, temperature 0.2, /no_think 적용)
ollama create cicada-exaone -f /Users/redforest/Documents/Ollama/modelfile/cicada-exaone/Modelfile
ollama create cicada-qwen -f /Users/redforest/Documents/Ollama/modelfile/cicada-qwen/Modelfile

# 등록 확인
ollama list
```

---

## 3. 빌드 및 앱 설치·실행

### 3.1 릴리즈 빌드 (`build/Sori.app`)

```bash
cd /Users/redforest/Documents/Ollama/sori

# RELEASE=1 지정 시 com.redforest.sori / Sori.app (DEV 배너 없는 정식 아이콘)으로 빌드
RELEASE=1 ./scripts/build.sh
```

### 3.2 `/Applications` 설치 및 실행

```bash
# 기존 설치본 교체 후 실행
rm -rf /Applications/Sori.app
cp -R build/Sori.app /Applications/Sori.app
open /Applications/Sori.app
```

> **최초 실행 시 macOS 권한 허용**: 시스템 설정 → 개인정보 보호 및 보안에서 **시스템 오디오 녹음**, **마이크**, **음성 인식** 권한을 허용해 주세요. 권한 변경 후에는 앱을 완전히 종료(`⌘Q`)했다가 다시 실행해야 반영됩니다.

---

## 4. 앱 내 핵심 기능 사용법

### 4.1 음성 인식(ASR) 엔진 선택 — 별도 서버 실행 불필요

1. `Sori` 메뉴바 또는 메인 창 → **설정 (`⌘,`)** → **AI 서비스** 이동
2. **음성 인식 (ASR)** 드롭다운에서 선택:
   * **`MLX Whisper (whisper-large-v3-turbo)`** *(권장)*: `Sori.app/Contents/Resources/whisper-server/`에 내장된 로컬 STT 서버를 `LocalWhisperManager`가 `127.0.0.1:8000`에 자동 기동합니다(`--offline` + `HF_HUB_OFFLINE=1`). 가상환경은 `~/Library/Application Support/Sori/whisper-venv`에 자동 구성되며, 앱 종료 시 자식 프로세스도 함께 정리됩니다.
   * **`Apple Speech (온디바이스)`**: 초저지연 기본 온디바이스 인식(전환 시 관리 중인 Whisper 서버 자동 종료).

### 4.2 실시간 회의 전사

* 메뉴바의 **Sori 웨이브폼 아이콘** 클릭 → **듣기 시작**으로 Zoom, Google Meet, Teams, 브라우저 재생 음성을 봇 없이 로컬 캡처·전사합니다.
* 화자 분리(`WeSpeaker` Core ML)가 자동으로 화자를 구분하며, 화자 이름 등록 시 다음 회의에서도 목소리를 기억합니다.

### 4.3 음성 파일 업로드 전사

기존 녹음 파일(`.m4a`, `.mp3`, `.wav`, `.mp4` 등)을 로컬 `MLX Whisper` + `WeSpeaker`로 바로 전사할 수 있습니다.

* **방법 1**: 메인 창 좌측 사이드바의 **`음성 파일 업로드`** 버튼 클릭
* **방법 2**: 단축키 **`⌘O`** 또는 메뉴바 **`파일 가져오기…`**
* **방법 3**: 메인 창에 오디오/영상 파일 **드래그 앤 드롭**

### 4.4 이미 전사된 내용 다시 전사하기 (재전사)

* 세션 상단 바 또는 좌측 세션 목록 우클릭 → **`다시 전사하기` (`重新转写`)** → 언어 선택(한국어 회의는 `한국어` 권장).
* 기존 전사본은 세션 폴더(`~/Library/Application Support/LiveSubs/Sessions/<세션ID>/session.before-retranscribe-*.json`)에 자동 백업된 뒤 새 전사본으로 교체됩니다.

### 4.5 틀린 부분 고치기 (전사 줄 & 회의록 편집)

* **전사 줄 수정**: 틀린 문장 위에 마우스를 올리고 **`改这句…`** 클릭(또는 단어 더블클릭) → 한 줄만 수정하거나 세션 전체 동일 오타를 일괄 치환할 수 있으며 실행 취소(Undo)를 지원합니다.
* **회의록 인라인 수정**: 생성된 회의록의 요약, 결정 사항, 할 일 항목을 클릭해 바로 텍스트를 수정할 수 있습니다.

### 4.6 회의록 생성 (Ollama 연동)

1. Ollama 앱 또는 `ollama serve`가 로컬(`127.0.0.1:11434`)에서 실행 중인지 확인합니다.
2. `Sori` 설정 → **AI 서비스**의 기본값(`http://127.0.0.1:11434/v1`, 모델 `cicada-qwen` 또는 `cicada-exaone`)을 확인합니다.
   * 빠른 요약·자연스러운 한국어 문체: `cicada-exaone`
   * 세부 기술 항목·구조화 중심: `cicada-qwen`
3. 회의 종료 후 또는 파일 전사 완료 후 세션에서 **`회의록 생성` / `다시 정리`**를 클릭합니다.

---

## 5. 테스트 및 검증

```bash
cd /Users/redforest/Documents/Ollama/sori

# 1. AGENTS.md 규격 + 전체 Swift 유닛 테스트 (376 tests / 55 suites)
./scripts/test.sh

# 2. 격리 포트(18000) E2E 검증 하네스 (라이브 포트 8000에 영향 없음)
export SORI_VERIFY_RUN_ID="manual-$(date +%Y%m%d-%H%M%S)"
export SORI_VERIFY_PORT=18000
export SORI_VERIFY_STATE_DIR="/tmp/sori-verify-state-${SORI_VERIFY_RUN_ID}"
export SORI_VERIFY_EVIDENCE_DIR="/tmp/sori-verify-evidence-${SORI_VERIFY_RUN_ID}"

.agents/skills/verify-sori/scripts/verify-sori-ctl.sh launch
.agents/skills/verify-sori/scripts/verify-sori-ctl.sh doctor
.agents/skills/verify-sori/scripts/verify-sori-ctl.sh audit-loopback loopback-security
.agents/skills/verify-sori/scripts/verify-sori-ctl.sh verify-bundle sori-app-build-and-launch
.agents/skills/verify-sori/scripts/verify-sori-ctl.sh cleanup
```

---

## 6. 트러블슈팅

| 증상 | 확인 및 해결 방법 |
| :--- | :--- |
| `MLX Whisper` 서버 시작 실패 | `uv sync --directory whisper-server` 실행 여부와 `~/.cache/huggingface/hub/` 모델 캐시 확인. 수동 테스트: `curl -s http://127.0.0.1:8000/health` |
| 포트 `8000` 충돌 | 기존 프로세스 확인: `lsof -i :8000`. 불필요한 프로세스 종료 후 Sori에서 다시 선택 |
| 회의록 생성 시 연결 실패 | 로컬 Ollama 실행 여부 확인: `curl -s http://127.0.0.1:11434/v1/models` |
| 시스템 오디오가 잡히지 않음 | 시스템 설정에서 `Sori`의 오디오 캡처 권한 재확인 후 `⌘Q`로 완전 종료 후 재실행 |
| 특정 사내/인프라 영문 용어가 한글 음차로 깨짐 | `whisper-server/server.py`의 `DEFAULT_INITIAL_PROMPT`에 해당 영문 용어(예: `AWS`, `ArgoCD`)를 추가 후 Sori 재시작 |

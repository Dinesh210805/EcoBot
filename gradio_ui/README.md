---
title: EcoBot
emoji: ♻️
colorFrom: green
colorTo: blue
sdk: gradio
sdk_version: 5.9.1
app_file: app.py
pinned: false
---

# EcoBot — Gradio Frontend

A thin Gradio client over the EcoBot FastAPI backend. Covers all input
modalities: **text/chat**, **image** (2-step confirm), **voice** (2-step
confirm), **batch**, and **facility lookup**.

This is the *fastest-to-ship* frontend for EcoBot. It contains no business
logic — every action calls the backend REST API documented in
[`docs/API.md`](../docs/API.md).

## Configuration

| Env var | Default | Purpose |
|---|---|---|
| `BACKEND_URL` | `http://localhost:8000/api/v1` | Base URL of the deployed EcoBot API (must include `/api/v1`) |
| `REQUEST_TIMEOUT` | `120` | Per-request timeout (seconds) — keep high; LLM calls are slow |
| `PORT` | `7860` | Local server port |

## Run locally

```bash
cd gradio_ui
pip install -r requirements.txt

# Point at your locally running backend (uvicorn backend.main:app --port 8000)
export BACKEND_URL=http://localhost:8000/api/v1   # PowerShell: $env:BACKEND_URL="..."
python app.py
# open http://localhost:7860
```

## Deploy on Hugging Face Spaces (recommended — free)

1. Create a new **Gradio** Space.
2. Push the contents of this `gradio_ui/` folder to the Space repo
   (`app.py`, `requirements.txt`, `README.md`).
3. In the Space **Settings → Variables and secrets**, add a secret:
   - `BACKEND_URL` = your deployed backend's `/api/v1` URL.
4. The Space builds and runs automatically.

> The backend itself cannot run on a plain Gradio Space (it needs
> SQLite/ChromaDB and Groq/Gemini keys). Host the backend on Railway, Render,
> or a **Docker** HF Space, then point `BACKEND_URL` at it. With
> `CLASSIFIER_MODE=groq` the backend needs no Ollama.

> If the Space build complains about `sdk_version`, bump it to the latest
> Gradio version shown in the build log and redeploy.

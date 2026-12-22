# Mise AI Video Recipe Extractor Backend

Lightweight Python **FastAPI** server powered by **`yt-dlp`** and **Gemini 3.5 Flash-Lite Structured Output** (`x-goog-api-key` header).

## One-Click Start (Windows)
Double-click `start_backend.bat` in the project root. On first launch it automatically creates `backend/.venv`, installs dependencies from `requirements.txt`, prints your laptop's local Wi-Fi IP for phone testing, and launches the server on port `8000`.

## Manual Start
```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
uvicorn main:app --host 0.0.0.0 --port 8000 --reload
```

## Endpoints
- `GET /health` — Server status & `yt-dlp` version check.
- `POST /extract-video` — Accepts `{ "url": "<TikTok/YouTube/Reels URL>", "api_key": "<Gemini key>" }` and returns `{ "recipe": { ... }, "metadata": { ... } }` matching the Flutter app's `Recipe.fromJson` schema.

## Phone Testing over Local Wi-Fi
1. Run `start_backend.bat` on your laptop and note the `Phone Wi-Fi URL` printed in the terminal (e.g., `http://192.168.1.42:8000`).
2. Open the Mise AI app on your phone → **Settings** → **Video Extractor Backend URL** → enter `http://192.168.1.42:8000` and tap **Test Connection**.

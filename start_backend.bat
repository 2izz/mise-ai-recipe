@echo off
setlocal EnableDelayedExpansion
title Mise AI - Video Extractor Backend (FastAPI + yt-dlp + Gemini)

cd /d "%~dp0backend"

echo.
echo  =========================================================
echo    Mise AI Video Recipe Extractor Backend
echo    FastAPI + yt-dlp + Gemini 3.5 Flash-Lite
echo  =========================================================
echo.

if not exist ".venv\Scripts\python.exe" (
    set "PY_CMD="
    py -c "import sys" >nul 2>&1
    if not errorlevel 1 (
        set "PY_CMD=py"
    ) else (
        python -c "import sys" >nul 2>&1
        if not errorlevel 1 (
            set "PY_CMD=python"
        )
    )

    if "!PY_CMD!"=="" (
        echo ERROR: Python 3.10+ was not found. Install Python from https://www.python.org/downloads/
        pause
        exit /b 1
    )

    echo [1/3] Creating Python virtual environment in backend\.venv using !PY_CMD! ...
    !PY_CMD! -m venv .venv
    if errorlevel 1 (
        echo ERROR: Could not create virtual environment.
        pause
        exit /b 1
    )

    echo [2/3] Installing FastAPI, uvicorn, yt-dlp, and httpx ...
    ".venv\Scripts\python.exe" -m pip install --upgrade pip
    ".venv\Scripts\python.exe" -m pip install -r requirements.txt
    if errorlevel 1 (
        echo ERROR: Dependency installation failed. Check your internet connection and try again.
        pause
        exit /b 1
    )
) else (
    echo [1/2] Using existing virtual environment in backend\.venv
)

echo.
echo  Local URL (Chrome / Desktop):  http://localhost:8000
for /f "tokens=2 delims=:" %%a in ('ipconfig ^| findstr /C:"IPv4 Address"') do (
    set "IP=%%a"
    set "IP=!IP: =!"
    echo  Phone Wi-Fi URL (Settings):    http://!IP!:8000
)
echo  Health Check:                  http://localhost:8000/health
echo  API Docs:                      http://localhost:8000/docs
echo.
echo  Press Ctrl+C to stop the server.
echo.

".venv\Scripts\python.exe" -m uvicorn main:app --host 0.0.0.0 --port 8000 --reload
pause

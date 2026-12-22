@echo off
setlocal
title Mise AI - FastAPI Video Extractor Backend (Port 8000)

cd /d "%~dp0"

if not exist ".venv\Scripts\activate.bat" (
    echo Creating Python virtual environment in .venv ...
    py -m venv .venv 2>nul || python -m venv .venv
    call ".venv\Scripts\activate.bat"
    python -m pip install -r requirements.txt
) else (
    call ".venv\Scripts\activate.bat"
)

echo.
echo Starting Mise AI FastAPI backend on http://0.0.0.0:8000 ...
echo Docs: http://localhost:8000/docs
echo.
python -m uvicorn main:app --host 0.0.0.0 --port 8000

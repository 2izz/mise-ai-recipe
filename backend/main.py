"""FastAPI video recipe extractor backend for Mise AI (yt-dlp + Gemini API)."""

from __future__ import annotations

import asyncio
import logging
import os
from typing import Any

import yt_dlp
from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

from extractor import extract_video_data
from gemini_client import extract_recipe_with_gemini

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger("mise_ai.backend")

app = FastAPI(
    title="Mise AI Video Recipe Extractor",
    version="1.0.0",
    description="Extracts metadata, subtitles, and audio from TikTok, YouTube, and Instagram Reels via yt-dlp and structures recipes with Gemini API.",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=[
        "https://mise-kitchen-ci6.pages.dev",
        "*",
    ],
    allow_origin_regex=r"https://.*\.mise-kitchen-ci6\.pages\.dev",
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)


class ExtractVideoRequest(BaseModel):
    url: str = Field(..., min_length=8, description="Public video link (TikTok, YouTube, Instagram Reels)")
    api_key: str = Field(default="", description="Google AI Studio Gemini API key (optional if GEMINI_API_KEY env var is set)")


class ExtractVideoMetadata(BaseModel):
    platform: str
    durationSeconds: int
    hasSubtitles: bool
    hasAudio: bool
    warnings: list[str] = Field(default_factory=list)
    extractorNote: str


class ExtractVideoResponse(BaseModel):
    recipe: dict[str, Any]
    metadata: ExtractVideoMetadata


@app.get("/health")
async def health() -> dict[str, Any]:
    return {
        "status": "ok",
        "service": "mise-ai-video-extractor",
        "yt_dlp_version": getattr(yt_dlp.version, "__version__", "installed"),
        "has_server_gemini_key": bool(os.getenv("GEMINI_API_KEY", "").strip()),
    }


@app.post("/extract-video", response_model=ExtractVideoResponse)
async def extract_video(payload: ExtractVideoRequest) -> ExtractVideoResponse:
    url = payload.url.strip()
    if not (url.startswith("http://") or url.startswith("https://")):
        raise HTTPException(
            status_code=400,
            detail="Please provide a valid http(s) video URL.",
        )

    api_key = payload.api_key.strip() or os.getenv("GEMINI_API_KEY", "").strip()
    if not api_key:
        raise HTTPException(
            status_code=400,
            detail="Gemini API key is required. Add your key in the app Settings tab or set GEMINI_API_KEY on the backend.",
        )

    # Run yt-dlp extraction off the async event loop
    try:
        video_data = await asyncio.to_thread(extract_video_data, url, True)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    except Exception as exc:  # noqa: BLE001
        logger.exception("Unexpected yt-dlp error")
        raise HTTPException(
            status_code=502,
            detail=f"Video extraction failed: {exc}",
        ) from exc

    # Call Gemini Structured Output API using x-goog-api-key header
    try:
        recipe_json = await extract_recipe_with_gemini(video_data, api_key)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:  # noqa: BLE001
        logger.exception("Gemini extraction error")
        raise HTTPException(
            status_code=502,
            detail=f"Gemini recipe extraction failed: {exc}",
        ) from exc

    sources_used = []
    if video_data.audio_bytes:
        sources_used.append("audio")
    if video_data.timestamped_subtitles:
        sources_used.append("subtitles")
    if video_data.description:
        sources_used.append("caption")
    source_summary = " + ".join(sources_used) if sources_used else "video metadata"

    return ExtractVideoResponse(
        recipe=recipe_json,
        metadata=ExtractVideoMetadata(
            platform=video_data.platform,
            durationSeconds=video_data.duration_seconds,
            hasSubtitles=bool(video_data.timestamped_subtitles),
            hasAudio=bool(video_data.audio_bytes),
            warnings=video_data.warnings,
            extractorNote=f"Extracted via yt-dlp ({source_summary}) & Gemini 3.5 Flash-Lite!",
        ),
    )

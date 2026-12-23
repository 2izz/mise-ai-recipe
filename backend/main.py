"""FastAPI video recipe extractor & HTTP Range streaming backend for Mise AI."""

from __future__ import annotations

import asyncio
import logging
import mimetypes
import os
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import yt_dlp
from fastapi import FastAPI, File, Form, HTTPException, Query, Request, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, Response, StreamingResponse
from pydantic import BaseModel, Field

from extractor import (
    ALLOWED_VIDEO_EXTENSIONS,
    LOCAL_UPLOAD_SCHEME,
    MAX_UPLOAD_VIDEO_BYTES,
    ExtractedVideoData,
    VideoBlockedError,
    download_video_to_cache,
    encode_jpeg_data_url,
    extract_video_data,
    extract_video_frame_jpeg,
    get_cached_video_path,
    probe_video_duration_seconds,
    save_uploaded_video_to_cache,
)
from gemini_client import extract_recipe_with_gemini
from push_service import push_service

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger("mise_ai.backend")

app = FastAPI(
    title="Mise AI Video Recipe Extractor",
    version="1.2.0",
    description=(
        "Extracts video metadata, captions, and cached MP4 streams via yt-dlp, "
        "matches step timestamps visually with Gemini Flash, and serves HTTP Range "
        "streams at GET /video-stream for Safari & Chrome looping clips."
    ),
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
    expose_headers=["Accept-Ranges", "Content-Range", "Content-Length", "Content-Type"],
)


class ExtractVideoRequest(BaseModel):
    url: str = Field(..., min_length=8, description="Public video link (TikTok, YouTube, Instagram Reels)")
    api_key: str = Field(default="", description="Google AI Studio Gemini API key (optional if GEMINI_API_KEY env var is set)")


class ExtractVideoMetadata(BaseModel):
    platform: str
    durationSeconds: int
    hasSubtitles: bool
    hasDescription: bool
    hasVideoStream: bool = False
    cacheId: str | None = None
    heroThumbnailSeconds: float | None = None
    modelUsed: str
    warnings: list[str] = Field(default_factory=list)
    extractorNote: str


class ExtractVideoResponse(BaseModel):
    recipe: dict[str, Any]
    metadata: ExtractVideoMetadata


class PushSubscribeRequest(BaseModel):
    subscription: dict[str, Any] | None = None
    endpoint: str | None = None
    expirationTime: Any = None
    keys: dict[str, Any] | None = None


class ScheduleTimerRequest(BaseModel):
    timerId: str = Field(..., min_length=1)
    label: str = Field(default="Cooking Timer")
    endTimestampMs: int = Field(..., gt=0)
    subscription: dict[str, Any] | None = None


class TestPushRequest(BaseModel):
    subscription: dict[str, Any] | None = None
    label: str = Field(default="Test Kitchen Timer")


@app.get("/health")
async def health() -> dict[str, Any]:
    return {
        "status": "ok",
        "service": "mise-ai-video-extractor",
        "yt_dlp_version": getattr(yt_dlp.version, "__version__", "installed"),
        "has_server_gemini_key": bool(os.getenv("GEMINI_API_KEY", "").strip()),
    }


def _iter_file_range(path: Path, start: int, end: int, chunk_size: int = 262144) -> Iterator[bytes]:
    with path.open("rb") as f:
        f.seek(start)
        remaining = (end - start) + 1
        while remaining > 0:
            chunk = f.read(min(chunk_size, remaining))
            if not chunk:
                break
            remaining -= len(chunk)
            yield chunk


def _parse_range_header(range_header: str, file_size: int) -> tuple[int, int] | None:
    """Parses HTTP Range header like 'bytes=0-1023' or 'bytes=500-'."""
    if not range_header or not range_header.lower().startswith("bytes="):
        return None
    spec = range_header[6:].split(",")[0].strip()
    if "-" not in spec:
        return None
    start_s, end_s = spec.split("-", 1)
    try:
        if start_s == "":
            # Suffix range: bytes=-500
            suffix = int(end_s)
            start = max(0, file_size - suffix)
            end = file_size - 1
        else:
            start = int(start_s)
            end = int(end_s) if end_s else file_size - 1
    except ValueError:
        return None
    if start < 0 or start >= file_size or end < start:
        return None
    return start, min(end, file_size - 1)


def _is_supported_video_locator(locator: str) -> bool:
    clean = locator.strip()
    return (
        clean.startswith("http://")
        or clean.startswith("https://")
        or clean.startswith(LOCAL_UPLOAD_SCHEME)
        or clean.startswith("upload_")
    )


@app.get("/video-stream")
async def video_stream(
    request: Request,
    url: str = Query(..., min_length=6, description="Source video URL or mise-upload://<cache_id> to stream"),
) -> StreamingResponse:
    """Streams a cached MP4/MOV with full HTTP 206 Range support for Safari <video> seeking & looping."""
    clean_url = url.strip()
    if not _is_supported_video_locator(clean_url):
        raise HTTPException(status_code=400, detail="Invalid video URL.")

    video_path = get_cached_video_path(clean_url)
    if video_path is None:
        if clean_url.startswith(LOCAL_UPLOAD_SCHEME) or clean_url.startswith("upload_"):
            raise HTTPException(
                status_code=404,
                detail="Uploaded video is no longer in server cache.",
            )
        try:
            video_path = await asyncio.to_thread(download_video_to_cache, clean_url)
        except VideoBlockedError as exc:
            raise HTTPException(status_code=422, detail=str(exc)) from exc
        except Exception as exc:  # noqa: BLE001
            raise HTTPException(status_code=502, detail=f"Video stream unavailable: {exc}") from exc

    file_size = video_path.stat().st_size
    if file_size <= 0:
        raise HTTPException(status_code=404, detail="Cached video file is empty.")

    content_type = mimetypes.guess_type(str(video_path))[0] or "video/mp4"
    range_header = request.headers.get("range") or request.headers.get("Range")

    base_headers = {
        "Accept-Ranges": "bytes",
        "Cache-Control": "public, max-age=3600",
        "Access-Control-Allow-Origin": "*",
    }

    if range_header:
        parsed = _parse_range_header(range_header, file_size)
        if parsed is None:
            raise HTTPException(
                status_code=416,
                detail="Requested Range Not Satisfiable",
                headers={"Content-Range": f"bytes */{file_size}"},
            )
        start, end = parsed
        content_length = (end - start) + 1
        headers = {
            **base_headers,
            "Content-Range": f"bytes {start}-{end}/{file_size}",
            "Content-Length": str(content_length),
        }
        return StreamingResponse(
            _iter_file_range(video_path, start, end),
            status_code=206,
            media_type=content_type,
            headers=headers,
        )

    headers = {
        **base_headers,
        "Content-Length": str(file_size),
    }
    return StreamingResponse(
        _iter_file_range(video_path, 0, file_size - 1),
        status_code=200,
        media_type=content_type,
        headers=headers,
    )


@app.get("/video-frame")
async def video_frame(
    url: str = Query(..., min_length=6, description="Source video URL or mise-upload://<cache_id>"),
    t: float = Query(0.0, ge=0.0, description="Timestamp in seconds to capture"),
    format: str = Query("jpeg", description="'jpeg' (raw image/jpeg) or 'data_url' (JSON base64 data URL)"),
) -> Response:
    """Extracts a crisp JPEG frame at timestamp `t` seconds from the cached video."""
    clean_url = url.strip()
    if not _is_supported_video_locator(clean_url):
        raise HTTPException(status_code=400, detail="Invalid video URL.")

    video_path = get_cached_video_path(clean_url)
    if video_path is None:
        if clean_url.startswith(LOCAL_UPLOAD_SCHEME) or clean_url.startswith("upload_"):
            raise HTTPException(
                status_code=404,
                detail="Uploaded video is no longer in server cache.",
            )
        try:
            video_path = await asyncio.to_thread(download_video_to_cache, clean_url)
        except VideoBlockedError as exc:
            raise HTTPException(status_code=422, detail=str(exc)) from exc
        except Exception as exc:  # noqa: BLE001
            raise HTTPException(status_code=502, detail=f"Video unavailable for frame capture: {exc}") from exc

    try:
        jpeg_bytes = await asyncio.to_thread(extract_video_frame_jpeg, video_path, t)
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=500, detail=f"Frame extraction failed: {exc}") from exc

    if format.lower() in ("data_url", "dataurl", "json", "base64"):
        return JSONResponse(
            content={
                "dataUrl": encode_jpeg_data_url(jpeg_bytes),
                "timestampSeconds": round(t, 2),
                "bytes": len(jpeg_bytes),
            },
            headers={
                "Cache-Control": "public, max-age=3600",
                "Access-Control-Allow-Origin": "*",
            },
        )

    return Response(
        content=jpeg_bytes,
        media_type="image/jpeg",
        headers={
            "Cache-Control": "public, max-age=3600",
            "Access-Control-Allow-Origin": "*",
            "Content-Length": str(len(jpeg_bytes)),
        },
    )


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

    try:
        video_data = await asyncio.to_thread(extract_video_data, url, True)
    except VideoBlockedError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    except Exception as exc:  # noqa: BLE001
        logger.exception("Unexpected yt-dlp error")
        raise HTTPException(
            status_code=422,
            detail=(
                "Could not read this video link from the server. "
                "Please copy the video caption/description and paste it into Text Import instead. "
                f"({exc})"
            ),
        ) from exc

    if not video_data.has_usable_text() and video_data.video_file_path is None:
        raise HTTPException(
            status_code=422,
            detail=(
                "No readable video caption, description, or subtitles were found for this link. "
                "Please paste the recipe text or caption into the Text Import tab instead."
            ),
        )

    try:
        recipe_json, model_used = await extract_recipe_with_gemini(video_data, api_key)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:  # noqa: BLE001
        logger.exception("Gemini extraction error")
        raise HTTPException(
            status_code=502,
            detail=f"Gemini recipe extraction failed: {exc}",
        ) from exc

    sources_used = []
    if video_data.video_file_path is not None:
        sources_used.append("visual video")
    if video_data.timestamped_subtitles:
        sources_used.append("subtitles")
    if video_data.description:
        sources_used.append("description")
    if not sources_used:
        sources_used.append("metadata")
    source_summary = " + ".join(sources_used)

    return ExtractVideoResponse(
        recipe=recipe_json,
        metadata=ExtractVideoMetadata(
            platform=video_data.platform,
            durationSeconds=video_data.duration_seconds,
            hasSubtitles=bool(video_data.timestamped_subtitles),
            hasDescription=bool(video_data.description),
            hasVideoStream=video_data.video_file_path is not None,
            heroThumbnailSeconds=recipe_json.get("heroThumbnailSeconds"),
            modelUsed=model_used,
            warnings=video_data.warnings,
            extractorNote=f"Extracted via yt-dlp ({source_summary}) & {model_used}!",
        ),
    )


@app.post("/extract-video-file", response_model=ExtractVideoResponse)
async def extract_video_file(
    file: UploadFile = File(..., description="Uploaded .mp4 / .mov cooking video (up to 50 MB)"),
    api_key: str = Form(default="", description="Google AI Studio Gemini API key"),
) -> ExtractVideoResponse:
    """Accepts a direct `.mp4`/`.mov` video upload (up to 50 MB), caches it under a
    local cache ID for `/video-stream` & `/video-frame`, extracts 2-second frames +
    audio/visual cues via Gemini Flash, and returns the full structured recipe.
    """
    effective_key = api_key.strip() or os.getenv("GEMINI_API_KEY", "").strip()
    if not effective_key:
        raise HTTPException(
            status_code=400,
            detail="Gemini API key is required. Add your key in Settings or set GEMINI_API_KEY on the backend.",
        )

    filename = (file.filename or "uploaded_reel.mp4").strip()
    ext = Path(filename).suffix.lower()
    content_type = (file.content_type or "").lower()
    if (
        ext not in ALLOWED_VIDEO_EXTENSIONS
        and not content_type.startswith("video/")
        and content_type not in ("application/octet-stream", "")
    ):
        raise HTTPException(
            status_code=400,
            detail="Unsupported file format. Please upload an .mp4 or .mov video file.",
        )

    chunks: list[bytes] = []
    total_bytes = 0
    while True:
        chunk = await file.read(1024 * 1024)
        if not chunk:
            break
        total_bytes += len(chunk)
        if total_bytes > MAX_UPLOAD_VIDEO_BYTES:
            raise HTTPException(
                status_code=413,
                detail="Video file exceeds the 50 MB limit. Please trim the clip and try again.",
            )
        chunks.append(chunk)

    raw_bytes = b"".join(chunks)
    if not raw_bytes:
        raise HTTPException(status_code=400, detail="Uploaded video file is empty.")

    try:
        cache_id, saved_path = await asyncio.to_thread(
            save_uploaded_video_to_cache,
            raw_bytes,
            filename,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    duration_seconds = await asyncio.to_thread(probe_video_duration_seconds, saved_path)
    source_locator = f"{LOCAL_UPLOAD_SCHEME}{cache_id}"

    video_data = ExtractedVideoData(
        url=source_locator,
        platform="webVideo",
        title="",
        creator="Uploaded Video",
        description="",
        duration_seconds=duration_seconds,
        video_file_path=saved_path,
    )

    try:
        recipe_json, model_used = await extract_recipe_with_gemini(
            video_data,
            effective_key,
            include_timestamped_frames=True,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:  # noqa: BLE001
        logger.exception("Gemini video file extraction error")
        raise HTTPException(
            status_code=502,
            detail=f"Gemini recipe extraction failed: {exc}",
        ) from exc

    return ExtractVideoResponse(
        recipe=recipe_json,
        metadata=ExtractVideoMetadata(
            platform="webVideo",
            durationSeconds=duration_seconds,
            hasSubtitles=False,
            hasDescription=False,
            hasVideoStream=True,
            cacheId=cache_id,
            heroThumbnailSeconds=recipe_json.get("heroThumbnailSeconds"),
            modelUsed=model_used,
            warnings=video_data.warnings,
            extractorNote=f"Extracted from uploaded video frames & audio via {model_used}!",
        ),
    )


# --- Web Push & Background Timer Notification Endpoints ---


@app.get("/push/vapid-public-key")
async def get_vapid_public_key() -> dict[str, str]:
    """Returns the persistent VAPID public key for browser PushManager.subscribe."""
    return {"publicKey": push_service.public_key}


@app.post("/push/subscribe")
async def push_subscribe(payload: PushSubscribeRequest) -> dict[str, Any]:
    """Saves a browser PushSubscription JSON object."""
    sub_obj = payload.subscription
    if sub_obj is None and payload.endpoint and payload.keys:
        sub_obj = {
            "endpoint": payload.endpoint,
            "expirationTime": payload.expirationTime,
            "keys": payload.keys,
        }
    if not sub_obj:
        raise HTTPException(status_code=400, detail="Missing PushSubscription payload.")
    try:
        saved = push_service.save_subscription(sub_obj)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    return {
        "status": "subscribed",
        "endpoint": saved["endpoint"],
        "subscriptionCount": push_service.subscription_count,
    }


@app.post("/timers/schedule")
async def schedule_timer_push(payload: ScheduleTimerRequest) -> dict[str, Any]:
    """Schedules a background asyncio task that sends a Web Push when the timer finishes."""
    try:
        delay_seconds = push_service.schedule_timer(
            timer_id=payload.timerId,
            label=payload.label,
            end_timestamp_ms=payload.endTimestampMs,
            subscription=payload.subscription,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    return {
        "status": "scheduled",
        "timerId": payload.timerId,
        "delaySeconds": delay_seconds,
    }


@app.delete("/timers/{timer_id}")
async def cancel_timer_push(timer_id: str) -> dict[str, Any]:
    """Cancels a pending background timer Web Push notification."""
    canceled = push_service.cancel_timer(timer_id)
    return {
        "status": "canceled" if canceled else "not_found",
        "timerId": timer_id,
    }


@app.post("/push/test")
async def send_test_push(payload: TestPushRequest | None = None) -> dict[str, Any]:
    """Sends an immediate test Web Push notification to verify iOS / desktop delivery."""
    req = payload or TestPushRequest()
    sub = req.subscription
    if sub is not None:
        try:
            sub = push_service.save_subscription(sub)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
    else:
        sub = push_service.get_latest_subscription()

    if sub is None:
        raise HTTPException(
            status_code=400,
            detail="No push subscription found. Tap 'Enable Background Timer Alerts' first.",
        )

    try:
        await push_service.send_notification(
            sub,
            title="Mise Timer Done!",
            body=f"{req.label} is ready! Background kitchen alerts are working.",
            tag="mise-timer-test",
            url="/",
        )
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=502, detail=str(exc)) from exc

    return {"status": "sent"}

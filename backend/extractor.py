"""Video metadata, subtitle/caption, and audio extractor powered by yt-dlp.

Supports public TikTok, YouTube Shorts/Videos, Instagram Reels, and other
yt-dlp supported video links without requiring login or ffmpeg.
"""

from __future__ import annotations

import logging
import mimetypes
import re
import tempfile
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

import yt_dlp

logger = logging.getLogger("mise_ai.extractor")

# Cap audio download size so Gemini uploads stay fast and lightweight.
MAX_AUDIO_BYTES = 20 * 1024 * 1024


@dataclass
class ExtractedVideoData:
    url: str
    platform: str  # tiktok | youtube | instagram | webVideo
    title: str = ""
    creator: str = ""
    description: str = ""
    thumbnail_url: str | None = None
    duration_seconds: int = 0
    chapters: list[dict[str, Any]] = field(default_factory=list)
    timestamped_subtitles: str = ""
    audio_bytes: bytes | None = None
    audio_mime_type: str | None = None
    warnings: list[str] = field(default_factory=list)


def detect_platform(url: str) -> str:
    lower = url.lower()
    if "tiktok.com" in lower or "vm.tiktok" in lower:
        return "tiktok"
    if "youtube.com" in lower or "youtu.be" in lower:
        return "youtube"
    if "instagram.com" in lower or "instagr.am" in lower:
        return "instagram"
    return "webVideo"


def format_mmss(seconds: float | int) -> str:
    sec = max(0, int(round(seconds)))
    return f"{sec // 60}:{sec % 60:02d}"


def _parse_vtt_timestamp(ts: str) -> int:
    """Converts '00:01:12.340' or '01:12.340' into whole seconds."""
    cleaned = ts.strip().replace(",", ".")
    parts = cleaned.split(":")
    try:
        if len(parts) == 3:
            return int(float(parts[0]) * 3600 + float(parts[1]) * 60 + float(parts[2]))
        if len(parts) == 2:
            return int(float(parts[0]) * 60 + float(parts[1]))
    except ValueError:
        return 0
    return 0


def parse_subtitles_to_timestamped_lines(raw_subtitle_text: str) -> str:
    """Parses WebVTT or SRT subtitle files into deduplicated timestamped lines.

    Example output:
      [0:03-0:08] Pat one pound of chicken thighs completely dry
      [0:09-0:15] Coat every piece in half a cup of cornstarch
    """
    lines = raw_subtitle_text.replace("\r\n", "\n").split("\n")
    time_re = re.compile(
        r"(\d{1,2}:)?\d{2}:\d{2}[.,]\d{3}\s*-->\s*(\d{1,2}:)?\d{2}:\d{2}[.,]\d{3}"
    )
    tag_re = re.compile(r"<[^>]+>")

    cues: list[tuple[int, int, str]] = []
    i = 0
    while i < len(lines):
        line = lines[i].strip()
        if "-->" in line and time_re.search(line):
            parts = line.split("-->")
            start_s = _parse_vtt_timestamp(parts[0].strip().split()[0])
            end_s = _parse_vtt_timestamp(parts[1].strip().split()[0])
            i += 1
            text_parts: list[str] = []
            while i < len(lines) and lines[i].strip():
                cleaned = tag_re.sub("", lines[i]).strip()
                cleaned = re.sub(r"\s+", " ", cleaned)
                if cleaned:
                    text_parts.append(cleaned)
                i += 1
            joined = " ".join(text_parts).strip()
            if joined:
                # Deduplicate overlapping auto-caption rolling lines
                if cues and cues[-1][2].lower() == joined.lower():
                    prev_start, _, prev_text = cues[-1]
                    cues[-1] = (prev_start, max(cues[-1][1], end_s), prev_text)
                else:
                    cues.append((start_s, end_s, joined))
        else:
            i += 1

    formatted = [
        f"[{format_mmss(start)}-{format_mmss(end)}] {text}"
        for start, end, text in cues
    ]
    # Keep prompt compact for very long videos
    return "\n".join(formatted[:220])


def _guess_audio_mime(path: Path) -> str:
    ext = path.suffix.lower()
    mapping = {
        ".m4a": "audio/mp4",
        ".mp3": "audio/mpeg",
        ".wav": "audio/wav",
        ".ogg": "audio/ogg",
        ".opus": "audio/ogg",
        ".webm": "audio/webm",
        ".aac": "audio/aac",
        ".mp4": "video/mp4",
    }
    if ext in mapping:
        return mapping[ext]
    guessed, _ = mimetypes.guess_type(str(path))
    return guessed or "audio/mp4"


def _pick_best_thumbnail(info: dict[str, Any]) -> str | None:
    thumb = info.get("thumbnail")
    if isinstance(thumb, str) and thumb.startswith("http"):
        return thumb
    thumbnails = info.get("thumbnails") or []
    for item in reversed(thumbnails):
        url = item.get("url") if isinstance(item, dict) else None
        if isinstance(url, str) and url.startswith("http"):
            return url
    return None


def _pick_creator(info: dict[str, Any], platform: str) -> str:
    for key in ("uploader_id", "creator", "uploader", "channel"):
        val = info.get(key)
        if isinstance(val, str) and val.strip():
            clean = val.strip()
            if platform in ("tiktok", "instagram") and not clean.startswith("@"):
                return f"@{clean}"
            return clean
    return {
        "tiktok": "@tiktok.kitchen",
        "youtube": "YouTube Chef",
        "instagram": "@reels.cook",
    }.get(platform, "Video Creator")


def extract_video_data(url: str, download_audio: bool = True) -> ExtractedVideoData:
    """Fetches video metadata, subtitles/auto-captions, and audio via yt-dlp.

    Uses a temporary workspace that is automatically cleaned up after reading
    subtitles and audio bytes into memory.
    """
    clean_url = url.strip()
    platform = detect_platform(clean_url)
    result = ExtractedVideoData(url=clean_url, platform=platform)

    with tempfile.TemporaryDirectory(prefix="mise_ytdlp_") as tmp_dir:
        tmp_path = Path(tmp_dir)

        # Step 1: Extract metadata + download subtitles (no login, no ffmpeg needed)
        meta_opts: dict[str, Any] = {
            "quiet": True,
            "no_warnings": True,
            "skip_download": True,
            "noplaylist": True,
            "writesubtitles": True,
            "writeautomaticsub": True,
            "subtitleslangs": ["en", "en-US", "en-GB", "en-orig"],
            "subtitlesformat": "vtt/srt/best",
            "outtmpl": str(tmp_path / "media.%(ext)s"),
            "socket_timeout": 15,
            "retries": 2,
        }

        try:
            with yt_dlp.YoutubeDL(meta_opts) as ydl:
                info = ydl.extract_info(clean_url, download=True)
        except yt_dlp.utils.DownloadError as exc:
            raise ValueError(
                f"Could not access this video URL via yt-dlp. Make sure the link is public. ({exc})"
            ) from exc

        if not isinstance(info, dict):
            raise ValueError("yt-dlp did not return video metadata for this URL.")

        result.title = str(info.get("title") or info.get("fulltitle") or "").strip()
        result.creator = _pick_creator(info, platform)
        result.description = str(info.get("description") or "").strip()
        result.thumbnail_url = _pick_best_thumbnail(info)
        result.duration_seconds = int(info.get("duration") or 0)

        raw_chapters = info.get("chapters") or []
        if isinstance(raw_chapters, list):
            for ch in raw_chapters[:25]:
                if isinstance(ch, dict):
                    result.chapters.append(
                        {
                            "title": str(ch.get("title") or ""),
                            "start_time": int(ch.get("start_time") or 0),
                            "end_time": int(ch.get("end_time") or 0),
                        }
                    )

        # Read any downloaded subtitle files (.vtt / .srt)
        sub_files = sorted(
            list(tmp_path.glob("*.vtt")) + list(tmp_path.glob("*.srt")),
            key=lambda p: p.stat().st_size,
            reverse=True,
        )
        if sub_files:
            try:
                raw_sub = sub_files[0].read_text(encoding="utf-8", errors="ignore")
                result.timestamped_subtitles = parse_subtitles_to_timestamped_lines(raw_sub)
            except OSError as exc:
                result.warnings.append(f"Subtitle read skipped: {exc}")

        # Step 2: Download lightweight audio track (or compact mp4 when audio isn't split)
        # No FFmpeg postprocessing required — Gemini accepts m4a/webm/mp3/mp4 natively!
        if download_audio:
            audio_opts: dict[str, Any] = {
                "quiet": True,
                "no_warnings": True,
                "noplaylist": True,
                "format": (
                    "bestaudio[ext=m4a][filesize<18M]/"
                    "bestaudio[ext=mp3][filesize<18M]/"
                    "bestaudio[ext=webm][filesize<18M]/"
                    "bestaudio[filesize<18M]/"
                    "worst[ext=mp4][filesize<18M]/"
                    "bestaudio/best[filesize<20M]/best"
                ),
                "max_filesize": MAX_AUDIO_BYTES,
                "outtmpl": str(tmp_path / "audio.%(ext)s"),
                "socket_timeout": 20,
                "retries": 2,
            }
            try:
                with yt_dlp.YoutubeDL(audio_opts) as ydl:
                    ydl.download([clean_url])

                media_candidates = [
                    p
                    for p in tmp_path.glob("audio.*")
                    if p.suffix.lower() not in (".vtt", ".srt", ".json", ".part", ".ytdl")
                ]
                if media_candidates:
                    chosen = media_candidates[0]
                    size = chosen.stat().st_size
                    if 0 < size <= MAX_AUDIO_BYTES:
                        result.audio_bytes = chosen.read_bytes()
                        result.audio_mime_type = _guess_audio_mime(chosen)
                    else:
                        result.warnings.append(
                            "Audio track exceeded 20 MB limit; relying on description & subtitles."
                        )
            except Exception as exc:  # noqa: BLE001
                logger.warning("Audio download failed, continuing with metadata/subtitles: %s", exc)
                result.warnings.append(f"Audio download unavailable ({exc}); used metadata/captions.")

    return result

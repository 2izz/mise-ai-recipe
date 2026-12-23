"""Hardened video metadata & subtitle/caption extractor powered by yt-dlp.

Extracts title, full description/caption, uploader, thumbnail, chapters, and
any available subtitles/captions WITHOUT downloading heavy video/audio files.
Clearly detects cloud-IP blocks or empty text and raises VideoBlockedError so
the API returns HTTP 422 and never sends blank text to Gemini.
"""

from __future__ import annotations

import logging
import re
from dataclasses import dataclass, field
from typing import Any

import httpx
import yt_dlp

logger = logging.getLogger("mise_ai.extractor")

GENERIC_TITLES = {
    "",
    "tiktok",
    "instagram",
    "youtube",
    "video",
    "reel",
    "reels",
    "shorts",
    "untitled",
    "post",
    "watch",
}

BLOCK_ERROR_PATTERNS = (
    "sign in",
    "login",
    "log in",
    "cookies",
    "403",
    "429",
    "forbidden",
    "blocked",
    "captcha",
    "rate-limit",
    "rate limit",
    "unable to extract",
    "empty media response",
    "not available",
    "private",
    "confirm you're not a bot",
    "confirm you\u2019re not a bot",
)


class VideoBlockedError(ValueError):
    """Raised when a platform blocks server access or yields zero usable text."""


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
    tags: list[str] = field(default_factory=list)
    timestamped_subtitles: str = ""
    warnings: list[str] = field(default_factory=list)

    def combined_text(self) -> str:
        """Combines all non-empty metadata, captions, chapters, and subtitles."""
        sections: list[str] = []
        if self.title and self.title.strip().lower() not in GENERIC_TITLES:
            sections.append(f"Title: {self.title.strip()}")
        if self.creator:
            sections.append(f"Creator: {self.creator.strip()}")
        if self.description.strip():
            sections.append(f"Description / Caption:\n{self.description.strip()[:4500]}")
        if self.chapters:
            chapter_lines = [
                f"- [{format_mmss(ch['start_time'])}-{format_mmss(ch['end_time'])}] {ch['title']}"
                for ch in self.chapters
                if ch.get("title")
            ]
            if chapter_lines:
                sections.append("Chapters:\n" + "\n".join(chapter_lines))
        if self.tags:
            sections.append("Tags: " + ", ".join(self.tags[:15]))
        if self.timestamped_subtitles.strip():
            sections.append(f"Subtitles / Captions:\n{self.timestamped_subtitles.strip()}")
        return "\n\n".join(sections).strip()

    def has_usable_text(self) -> bool:
        """Returns True only if we extracted meaningful text for Gemini to parse."""
        has_subs = len(self.timestamped_subtitles.strip()) >= 15
        has_desc = len(self.description.strip()) >= 15
        clean_title = self.title.strip()
        has_real_title = (
            len(clean_title) >= 6
            and clean_title.lower() not in GENERIC_TITLES
            and not clean_title.lower().startswith("video by ")
        )
        return has_subs or has_desc or has_real_title


def detect_platform(url: str) -> str:
    lower = url.lower()
    if "tiktok.com" in lower or "vm.tiktok" in lower:
        return "tiktok"
    if "youtube.com" in lower or "youtu.be" in lower:
        return "youtube"
    if "instagram.com" in lower or "instagr.am" in lower:
        return "instagram"
    return "webVideo"


def platform_display_name(platform: str) -> str:
    return {
        "tiktok": "TikTok",
        "youtube": "YouTube",
        "instagram": "Instagram",
        "webVideo": "This video platform",
    }.get(platform, "This video platform")


def format_mmss(seconds: float | int) -> str:
    sec = max(0, int(round(seconds)))
    return f"{sec // 60}:{sec % 60:02d}"


def _parse_vtt_timestamp(ts: str) -> int:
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
    """Parses WebVTT or SRT subtitle files into deduplicated timestamped lines."""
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
    return "\n".join(formatted[:240])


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


def _pick_single_subtitle_url(info: dict[str, Any]) -> str | None:
    """Picks at most ONE best English VTT/SRT subtitle URL (avoids wildcard 429 storms)."""
    preferred_langs = ("en", "en-US", "en-GB", "en-orig")
    for source_key in ("subtitles", "automatic_captions"):
        tracks = info.get(source_key)
        if not isinstance(tracks, dict):
            continue
        for lang in preferred_langs:
            formats = tracks.get(lang)
            if not isinstance(formats, list):
                continue
            for wanted_ext in ("vtt", "srt"):
                for fmt in formats:
                    if isinstance(fmt, dict) and fmt.get("ext") == wanted_ext and fmt.get("url"):
                        return str(fmt["url"])
    return None


def extract_video_data(url: str) -> ExtractedVideoData:
    """Fetches lightweight video metadata & up to ONE English caption track via yt-dlp.

    Never downloads heavy video/audio streams, and never aborts if subtitle
    fetching is rate-limited when title/description metadata is already present.
    Raises VideoBlockedError (mapped to HTTP 422) if the platform blocks access
    or returns zero usable text.
    """
    clean_url = url.strip()
    platform = detect_platform(clean_url)
    plat_name = platform_display_name(platform)
    result = ExtractedVideoData(url=clean_url, platform=platform)

    # Step 1: Metadata-only extraction (download=False, fast & resilient)
    meta_opts: dict[str, Any] = {
        "quiet": True,
        "no_warnings": True,
        "skip_download": True,
        "noplaylist": True,
        "socket_timeout": 15,
        "retries": 2,
        "ignoreerrors": False,
    }

    try:
        with yt_dlp.YoutubeDL(meta_opts) as ydl:
            info = ydl.extract_info(clean_url, download=False)
    except yt_dlp.utils.DownloadError as exc:
        err_lower = str(exc).lower()
        if any(pat in err_lower for pat in BLOCK_ERROR_PATTERNS):
            raise VideoBlockedError(
                f"{plat_name} blocked server access from the cloud IP (or requires login). "
                "Please copy the video caption/description and paste it into the Text Import tab instead."
            ) from exc
        raise VideoBlockedError(
            f"Could not extract video details from {plat_name}. "
            "Please copy the video caption/description and paste it into the Text Import tab instead. "
            f"(Details: {str(exc)[:180]})"
        ) from exc

    if not isinstance(info, dict):
        raise VideoBlockedError(
            f"{plat_name} blocked server access or returned empty metadata. "
            "Please copy the video caption/description and paste it into the Text Import tab instead."
        )

    result.title = str(info.get("title") or info.get("fulltitle") or "").strip()
    result.creator = _pick_creator(info, platform)
    result.description = str(info.get("description") or "").strip()
    result.thumbnail_url = _pick_best_thumbnail(info)
    result.duration_seconds = int(info.get("duration") or 0)

    raw_tags = info.get("tags") or []
    if isinstance(raw_tags, list):
        result.tags = [str(t).strip() for t in raw_tags if str(t).strip()][:15]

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

    # Step 2: Best-effort fetch of ONE single English subtitle file (non-fatal on 429)
    sub_url = _pick_single_subtitle_url(info)
    if sub_url:
        try:
            resp = httpx.get(sub_url, timeout=10.0, follow_redirects=True)
            if resp.status_code == 200 and resp.text.strip():
                result.timestamped_subtitles = parse_subtitles_to_timestamped_lines(resp.text)
            else:
                result.warnings.append(
                    f"Subtitle fetch returned HTTP {resp.status_code}; using title and description."
                )
        except Exception as exc:  # noqa: BLE001
            result.warnings.append(f"Subtitle fetch skipped ({type(exc).__name__}); using title and description.")
    else:
        result.warnings.append("No subtitle track available; using title and description.")

    if not result.has_usable_text():
        raise VideoBlockedError(
            f"{plat_name} blocked server access or returned zero readable caption/subtitle text. "
            "Please copy the video caption or ingredients and paste them into the Text Import tab instead."
        )

    return result

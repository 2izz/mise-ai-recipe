"""Hardened video metadata, subtitle, Instagram embed/cookie fallback, and cached
MP4/MOV extractor powered by yt-dlp + httpx + ffmpeg.

- Resolves Instagram `/share/` redirect links to canonical `/reel/<shortcode>/`
  or `/p/<shortcode>/` URLs before calling yt-dlp.
- Passes optional `INSTAGRAM_COOKIES` Netscape cookie file to yt-dlp for
  Instagram URLs.
- Falls back to `https://www.instagram.com/reel/<shortcode>/embed/captioned/`
  when yt-dlp is blocked by Instagram's cloud IP login wall, extracting direct
  MP4 URLs and captions so Gemini still receives real video frames & timestamps.
- Supports direct uploaded `.mp4`/`.mov` files (up to 50 MB) cached under a
  local `mise-upload://<cache_id>` URI so `/video-stream` and `/video-frame`
  work identically to URL imports.
- Extracts timestamped JPEG frames every 2 seconds via ffmpeg for visual recipe
  extraction even when ingredients appear only inside video frames.
"""

from __future__ import annotations

import base64
import hashlib
import html
import json
import logging
import os
import re
import shutil
import subprocess
import tempfile
import uuid
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, unquote, urlparse

import httpx
import yt_dlp

logger = logging.getLogger("mise_ai.extractor")

VIDEO_CACHE_DIR = Path(tempfile.gettempdir()) / "mise_ai_video_cache"
MAX_VIDEO_BYTES = 26 * 1024 * 1024  # 26 MB per downloaded social video
MAX_UPLOAD_VIDEO_BYTES = 50 * 1024 * 1024  # 50 MB per direct user upload
MAX_CACHE_FILES = 16
MAX_CACHE_TOTAL_BYTES = 240 * 1024 * 1024

LOCAL_UPLOAD_SCHEME = "mise-upload://"
ALLOWED_VIDEO_EXTENSIONS = (".mp4", ".mov", ".m4v", ".webm")

MOBILE_SAFARI_UA = (
    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_6 like Mac OS X) "
    "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Mobile/15E148 Safari/604.1"
)
DESKTOP_BROWSER_UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
    "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)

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
    video_file_path: Path | None = None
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
        """Returns True if we extracted meaningful text for Gemini to parse."""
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


def extract_instagram_shortcode(url: str) -> tuple[str, str] | None:
    """Extracts `(kind, shortcode)` from an Instagram reel/post URL (including login `?next=` redirects)."""
    candidates = [url.strip()]
    parsed = urlparse(url.strip())
    qs = parse_qs(parsed.query)
    for key in ("next", "u", "url"):
        for val in qs.get(key, []):
            decoded = unquote(val)
            if decoded:
                candidates.append(decoded)

    pattern = re.compile(r"/(reel|reels|p|tv)/([A-Za-z0-9_-]{5,})", re.IGNORECASE)
    for candidate in candidates:
        m = pattern.search(candidate)
        if m:
            raw_kind = m.group(1).lower()
            shortcode = m.group(2)
            kind = "reel" if raw_kind in ("reel", "reels") else "p"
            return kind, shortcode
    return None


def resolve_instagram_share_url(
    url: str,
    http_client: httpx.Client | None = None,
) -> str:
    """Resolves `instagram.com/share/...` redirects to canonical `/reel/<shortcode>/` or `/p/<shortcode>/`."""
    clean = url.strip()
    if detect_platform(clean) != "instagram":
        return clean

    # Already has a direct shortcode (not a /share/ redirect)
    if "/share/" not in clean.lower():
        direct = extract_instagram_shortcode(clean)
        if direct:
            kind, shortcode = direct
            return f"https://www.instagram.com/{kind}/{shortcode}/"
        return clean

    headers = {
        "User-Agent": MOBILE_SAFARI_UA,
        "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
        "Accept-Language": "en-US,en;q=0.9",
    }

    owns_client = http_client is None
    client = http_client or httpx.Client(follow_redirects=True, timeout=12.0)
    try:
        resp = client.get(clean, headers=headers, follow_redirects=True)
        final_url = str(resp.url)

        found = extract_instagram_shortcode(final_url)
        if found:
            kind, shortcode = found
            return f"https://www.instagram.com/{kind}/{shortcode}/"

        # Check redirect history in case final URL dropped the shortcode
        for hist in reversed(resp.history):
            loc = hist.headers.get("location") or str(hist.url)
            found = extract_instagram_shortcode(loc)
            if found:
                kind, shortcode = found
                return f"https://www.instagram.com/{kind}/{shortcode}/"

        # Inspect HTML meta/canonical links if Instagram served an interstitial page
        body = resp.text or ""
        for pat in (
            r'<link[^>]+rel=["\']canonical["\'][^>]+href=["\']([^"\']+)["\']',
            r'<meta[^>]+property=["\']og:url["\'][^>]+content=["\']([^"\']+)["\']',
            r'https://www\.instagram\.com/(?:reel|reels|p)/[A-Za-z0-9_-]{5,}/?',
        ):
            m = re.search(pat, body, re.IGNORECASE)
            if m:
                candidate = m.group(1) if m.lastindex else m.group(0)
                found = extract_instagram_shortcode(html.unescape(candidate))
                if found:
                    kind, shortcode = found
                    return f"https://www.instagram.com/{kind}/{shortcode}/"

        if final_url.startswith("http") and "/accounts/login" not in final_url.lower():
            return final_url
    except Exception as exc:  # noqa: BLE001
        logger.warning("Failed to resolve Instagram share redirect for %s: %s", clean, exc)
    finally:
        if owns_client:
            client.close()

    return clean


def get_instagram_cookiefile_path(cache_dir: Path | None = None) -> Path | None:
    """Writes `INSTAGRAM_COOKIES` env var (Netscape format) to a temp cookies.txt for yt-dlp."""
    raw = os.environ.get("INSTAGRAM_COOKIES", "").strip()
    if not raw:
        return None

    # Support single-line env vars where newlines were escaped as literal `\n`
    if "\n" not in raw and "\\n" in raw:
        raw = raw.replace("\\n", "\n")

    if not raw.startswith("# Netscape HTTP Cookie File"):
        raw = "# Netscape HTTP Cookie File\n" + raw
    if not raw.endswith("\n"):
        raw += "\n"

    target_dir = cache_dir or VIDEO_CACHE_DIR
    target_dir.mkdir(parents=True, exist_ok=True)
    cookie_path = target_dir / "instagram_cookies.txt"
    try:
        cookie_path.write_text(raw, encoding="utf-8")
        return cookie_path
    except OSError as exc:
        logger.warning("Could not write temporary Instagram cookies file: %s", exc)
        return None


def _decode_json_string_literal(raw_inner: str) -> str:
    """Safely decodes a JSON-escaped string body (handling \\uXXXX and \\/)."""
    try:
        decoded = json.loads(f'"{raw_inner}"')
        if isinstance(decoded, str):
            return html.unescape(decoded)
    except Exception:  # noqa: BLE001
        pass
    return html.unescape(raw_inner.replace("\\/", "/").replace("\\u0026", "&"))


def _strip_html_tags(raw_html: str) -> str:
    no_scripts = re.sub(r"<(script|style)[^>]*>.*?</\1>", " ", raw_html, flags=re.IGNORECASE | re.DOTALL)
    with_breaks = re.sub(r"<br\s*/?>", "\n", no_scripts, flags=re.IGNORECASE)
    stripped = re.sub(r"<[^>]+>", " ", with_breaks)
    unescaped = html.unescape(stripped)
    lines = [re.sub(r"\s+", " ", line).strip() for line in unescaped.splitlines()]
    return "\n".join(line for line in lines if line).strip()


def parse_instagram_embed_html(html_text: str) -> dict[str, Any]:
    """Parses direct `.mp4` `video_url`, caption, creator, and thumbnail from Instagram embed HTML."""
    video_url: str | None = None
    caption = ""
    creator = ""
    thumbnail_url: str | None = None

    # 1. Direct MP4 video URL (embedded JSON or HTML5 video tag)
    video_patterns = (
        r'"video_url"\s*:\s*"((?:[^"\\]|\\.)+)"',
        r'<video[^>]+src=["\']([^"\']+)["\']',
        r'<source[^>]+src=["\']([^"\']+)["\']',
        r'(https?:(?:\\/|/){2}[^\s"\'<>\\]+\.mp4[^\s"\'<>\\]*)',
    )
    for pat in video_patterns:
        m = re.search(pat, html_text, re.IGNORECASE)
        if m:
            candidate = _decode_json_string_literal(m.group(1)).strip()
            if candidate.startswith("http"):
                video_url = candidate
                break

    # 2. Caption text (embedded JSON first, then Caption DOM container, then og:description)
    json_caption_patterns = (
        r'"edge_media_to_caption"\s*:\s*\{\s*"edges"\s*:\s*\[\s*\{\s*"node"\s*:\s*\{\s*"text"\s*:\s*"((?:[^"\\]|\\.)*)"',
        r'"caption"\s*:\s*\{[^{}]*"text"\s*:\s*"((?:[^"\\]|\\.)*)"',
    )
    for pat in json_caption_patterns:
        m = re.search(pat, html_text, re.DOTALL)
        if m:
            decoded = _decode_json_string_literal(m.group(1)).strip()
            if decoded:
                caption = decoded
                break

    if not caption:
        cap_div = re.search(
            r'<div[^>]*class=["\'][^"\']*\bCaption\b[^"\']*["\'][^>]*>(.*?)</div>',
            html_text,
            re.IGNORECASE | re.DOTALL,
        )
        if cap_div:
            raw_inner = cap_div.group(1)
            # Remove embedded username header & comment prompt inside embed Caption div
            raw_inner = re.sub(
                r'<a[^>]*class=["\'][^"\']*CaptionUsername[^"\']*["\'][^>]*>.*?</a>',
                "",
                raw_inner,
                flags=re.IGNORECASE | re.DOTALL,
            )
            raw_inner = re.sub(
                r'<div[^>]*class=["\'][^"\']*CaptionComments[^"\']*["\'][^>]*>.*?</div>',
                "",
                raw_inner,
                flags=re.IGNORECASE | re.DOTALL,
            )
            cleaned = _strip_html_tags(raw_inner)
            if cleaned:
                caption = cleaned

    if not caption:
        og_desc = re.search(
            r'<meta[^>]+property=["\']og:description["\'][^>]+content=["\']([^"\']+)["\']',
            html_text,
            re.IGNORECASE,
        )
        if og_desc:
            caption = html.unescape(og_desc.group(1)).strip()

    # 3. Creator handle
    creator_patterns = (
        r'"owner"\s*:\s*\{[^{}]*"username"\s*:\s*"([A-Za-z0-9._]+)"',
        r'class=["\'][^"\']*UsernameText[^"\']*["\'][^>]*>([^<]+)<',
        r'class=["\'][^"\']*CaptionUsername[^"\']*["\'][^>]*>([^<]+)<',
    )
    for pat in creator_patterns:
        m = re.search(pat, html_text, re.IGNORECASE)
        if m:
            raw_user = html.unescape(m.group(1)).strip().lstrip("@")
            if raw_user:
                creator = f"@{raw_user}"
                break

    # 4. Thumbnail URL
    thumb_patterns = (
        r'"display_url"\s*:\s*"((?:[^"\\]|\\.)+)"',
        r'<img[^>]*class=["\'][^"\']*EmbeddedMediaImage[^"\']*["\'][^>]+src=["\']([^"\']+)["\']',
        r'<meta[^>]+property=["\']og:image["\'][^>]+content=["\']([^"\']+)["\']',
    )
    for pat in thumb_patterns:
        m = re.search(pat, html_text, re.IGNORECASE)
        if m:
            candidate = _decode_json_string_literal(m.group(1)).strip()
            if candidate.startswith("http"):
                thumbnail_url = candidate
                break

    title = ""
    if caption:
        first_line = caption.splitlines()[0].strip()
        if first_line:
            title = first_line[:90]

    return {
        "video_url": video_url,
        "caption": caption,
        "creator": creator,
        "thumbnail_url": thumbnail_url,
        "title": title,
    }


def _download_direct_mp4_to_cache(
    mp4_url: str,
    cache_key: str,
    cache_dir: Path,
    http_client: httpx.Client,
    *,
    referer: str = "https://www.instagram.com/",
) -> Path | None:
    """Streams a direct `.mp4` URL into the temp cache directory."""
    cache_dir.mkdir(parents=True, exist_ok=True)
    target = cache_dir / f"{cache_key}.mp4"
    tmp_target = cache_dir / f"{cache_key}.mp4.part"

    headers = {
        "User-Agent": DESKTOP_BROWSER_UA,
        "Accept": "*/*",
        "Referer": referer,
    }
    total = 0
    try:
        with http_client.stream("GET", mp4_url, headers=headers, follow_redirects=True, timeout=30.0) as resp:
            if resp.status_code != 200:
                return None
            with tmp_target.open("wb") as fh:
                for chunk in resp.iter_bytes(chunk_size=131072):
                    if not chunk:
                        continue
                    total += len(chunk)
                    if total > MAX_VIDEO_BYTES:
                        tmp_target.unlink(missing_ok=True)
                        return None
                    fh.write(chunk)
        if total < 256:
            tmp_target.unlink(missing_ok=True)
            return None
        tmp_target.replace(target)
        _prune_video_cache(cache_dir)
        return target
    except Exception as exc:  # noqa: BLE001
        logger.warning("Direct Instagram MP4 download failed: %s", exc)
        tmp_target.unlink(missing_ok=True)
        return None


def extract_instagram_embed_fallback(
    url: str,
    *,
    cache_dir: Path | None = None,
    http_client: httpx.Client | None = None,
    download_video: bool = True,
) -> ExtractedVideoData | None:
    """Fallback parser fetching `instagram.com/reel/<shortcode>/embed/captioned/`."""
    found = extract_instagram_shortcode(url)
    if not found:
        return None

    kind, shortcode = found
    canonical_url = f"https://www.instagram.com/{kind}/{shortcode}/"
    embed_urls = [
        f"https://www.instagram.com/reel/{shortcode}/embed/captioned/",
    ]
    if kind != "reel":
        embed_urls.insert(0, f"https://www.instagram.com/{kind}/{shortcode}/embed/captioned/")
    else:
        embed_urls.append(f"https://www.instagram.com/p/{shortcode}/embed/captioned/")

    headers = {
        "User-Agent": DESKTOP_BROWSER_UA,
        "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8",
        "Accept-Language": "en-US,en;q=0.9",
        "Referer": "https://www.instagram.com/",
        "Sec-Fetch-Dest": "iframe",
        "Sec-Fetch-Mode": "navigate",
        "Sec-Fetch-Site": "same-origin",
    }

    owns_client = http_client is None
    client = http_client or httpx.Client(follow_redirects=True, timeout=15.0)
    target_dir = cache_dir or VIDEO_CACHE_DIR

    try:
        parsed_best: dict[str, Any] | None = None
        for embed_url in embed_urls:
            try:
                resp = client.get(embed_url, headers=headers, follow_redirects=True)
                if resp.status_code != 200 or not resp.text:
                    continue
                parsed = parse_instagram_embed_html(resp.text)
                if parsed.get("video_url") or parsed.get("caption"):
                    parsed_best = parsed
                    if parsed.get("video_url"):
                        break
            except Exception as exc:  # noqa: BLE001
                logger.warning("Instagram embed fetch failed (%s): %s", embed_url, exc)

        if not parsed_best:
            return None

        result = ExtractedVideoData(
            url=canonical_url,
            platform="instagram",
            title=str(parsed_best.get("title") or "").strip(),
            creator=str(parsed_best.get("creator") or "@reels.cook").strip(),
            description=str(parsed_best.get("caption") or "").strip(),
            thumbnail_url=parsed_best.get("thumbnail_url"),
            warnings=["Fetched via Instagram embed fallback."],
        )

        mp4_url = parsed_best.get("video_url")
        if download_video and isinstance(mp4_url, str) and mp4_url.startswith("http"):
            cache_key = _cache_key_for_url(canonical_url)
            cached = _download_direct_mp4_to_cache(mp4_url, cache_key, target_dir, client)
            if cached is not None:
                result.video_file_path = cached
                result.duration_seconds = probe_video_duration_seconds(cached)

        if result.video_file_path is not None or result.has_usable_text():
            return result
        return None
    finally:
        if owns_client:
            client.close()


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


def _cache_key_for_url(url: str) -> str:
    return hashlib.sha256(url.strip().encode("utf-8")).hexdigest()[:24]


def _extract_local_upload_id(url_or_id: str) -> str | None:
    raw = url_or_id.strip()
    if raw.startswith(LOCAL_UPLOAD_SCHEME):
        candidate = raw[len(LOCAL_UPLOAD_SCHEME) :].strip().strip("/")
    elif raw.startswith("upload_"):
        candidate = raw
    else:
        return None
    if re.fullmatch(r"[A-Za-z0-9_-]{4,64}", candidate):
        return candidate
    return None


def _prune_video_cache(cache_dir: Path) -> None:
    """Evicts oldest cached video files if the cache exceeds size or file count limits."""
    if not cache_dir.exists():
        return
    files = sorted(
        [p for p in cache_dir.iterdir() if p.is_file() and p.suffix.lower() in ALLOWED_VIDEO_EXTENSIONS],
        key=lambda p: p.stat().st_mtime,
    )
    total_size = sum(p.stat().st_size for p in files)
    while files and (len(files) > MAX_CACHE_FILES or total_size > MAX_CACHE_TOTAL_BYTES):
        oldest = files.pop(0)
        try:
            total_size -= oldest.stat().st_size
            oldest.unlink(missing_ok=True)
        except OSError:
            pass


def save_uploaded_video_to_cache(
    data: bytes,
    filename: str = "upload.mp4",
    cache_dir: Path | None = None,
) -> tuple[str, Path]:
    """Saves an uploaded `.mp4`/`.mov` file (up to 50 MB) into the temp cache with a local ID."""
    if not data:
        raise ValueError("Uploaded video file is empty.")
    if len(data) > MAX_UPLOAD_VIDEO_BYTES:
        raise ValueError("Video exceeds the 50 MB upload limit.")

    ext = Path(filename or "upload.mp4").suffix.lower()
    if ext not in ALLOWED_VIDEO_EXTENSIONS:
        ext = ".mp4"

    target_dir = cache_dir or VIDEO_CACHE_DIR
    target_dir.mkdir(parents=True, exist_ok=True)

    cache_id = f"upload_{uuid.uuid4().hex[:16]}"
    target_path = target_dir / f"{cache_id}{ext}"
    target_path.write_bytes(data)
    _prune_video_cache(target_dir)
    return cache_id, target_path


def get_cached_video_path(url_or_id: str, cache_dir: Path | None = None) -> Path | None:
    """Returns existing cached video path for a URL or `mise-upload://<cache_id>` if present."""
    target_dir = cache_dir or VIDEO_CACHE_DIR

    upload_id = _extract_local_upload_id(url_or_id)
    if upload_id is not None:
        for ext in ALLOWED_VIDEO_EXTENSIONS:
            candidate = target_dir / f"{upload_id}{ext}"
            if candidate.is_file() and candidate.stat().st_size > 0:
                return candidate
        return None

    key = _cache_key_for_url(url_or_id)
    for ext in ALLOWED_VIDEO_EXTENSIONS:
        candidate = target_dir / f"{key}{ext}"
        if candidate.is_file() and candidate.stat().st_size > 0:
            return candidate
    return None


def download_video_to_cache(url: str, cache_dir: Path | None = None) -> Path:
    """Downloads a compact Safari-compatible MP4 for [url] into the temp cache."""
    raw_url = url.strip()
    target_dir = cache_dir or VIDEO_CACHE_DIR
    target_dir.mkdir(parents=True, exist_ok=True)

    existing = get_cached_video_path(raw_url, target_dir)
    if existing is not None:
        return existing

    if _extract_local_upload_id(raw_url) is not None:
        raise VideoBlockedError("Uploaded video is no longer in server cache. Please re-upload the video.")

    clean_url = resolve_instagram_share_url(raw_url)
    existing = get_cached_video_path(clean_url, target_dir)
    if existing is not None:
        return existing

    platform = detect_platform(clean_url)
    key = _cache_key_for_url(clean_url)
    out_template = str(target_dir / f"{key}.%(ext)s")

    # Prefer single-file progressive H.264 MP4 (works natively in Safari iOS without ffmpeg)
    dl_opts: dict[str, Any] = {
        "quiet": True,
        "no_warnings": True,
        "noplaylist": True,
        "format": (
            "best[ext=mp4][vcodec^=avc1][acodec!=none][filesize<25M]/"
            "best[ext=mp4][acodec!=none][filesize<25M]/"
            "best[ext=mp4][filesize<25M]/"
            "worst[ext=mp4][acodec!=none]/"
            "best[ext=mp4]/best[filesize<26M]/best"
        ),
        "max_filesize": MAX_VIDEO_BYTES,
        "outtmpl": out_template,
        "socket_timeout": 20,
        "retries": 2,
    }

    if platform == "instagram":
        cookie_path = get_instagram_cookiefile_path(target_dir)
        if cookie_path is not None:
            dl_opts["cookiefile"] = str(cookie_path)

    try:
        with yt_dlp.YoutubeDL(dl_opts) as ydl:
            ydl.download([clean_url])
    except yt_dlp.utils.DownloadError as exc:
        if platform == "instagram":
            embed_data = extract_instagram_embed_fallback(
                clean_url,
                cache_dir=target_dir,
                download_video=True,
            )
            if embed_data is not None and embed_data.video_file_path is not None:
                return embed_data.video_file_path

        plat_name = platform_display_name(platform)
        raise VideoBlockedError(
            f"{plat_name} could not be downloaded for streaming ({str(exc)[:160]})."
        ) from exc

    downloaded = get_cached_video_path(clean_url, target_dir)
    if downloaded is None:
        if platform == "instagram":
            embed_data = extract_instagram_embed_fallback(
                clean_url,
                cache_dir=target_dir,
                download_video=True,
            )
            if embed_data is not None and embed_data.video_file_path is not None:
                return embed_data.video_file_path
        raise VideoBlockedError("Video download exceeded size limit or produced no playable MP4.")

    _prune_video_cache(target_dir)
    return downloaded


def extract_video_data(url: str, download_video: bool = True) -> ExtractedVideoData:
    """Fetches video metadata, up to ONE English caption track, and cached short MP4.

    - For Instagram `/share/...` links, resolves HTTP redirects to canonical
      `/reel/<shortcode>/` or `/p/<shortcode>/` before calling yt-dlp.
    - Passes optional `INSTAGRAM_COOKIES` Netscape cookiefile to yt-dlp.
    - If yt-dlp is blocked on Instagram, falls back to the captioned embed
      endpoint to capture direct `.mp4` video + caption.
    - Raises VideoBlockedError (HTTP 422) if the platform blocks access and
      yields zero usable text AND no cached video.
    """
    raw_url = url.strip()
    clean_url = resolve_instagram_share_url(raw_url)
    platform = detect_platform(clean_url)
    plat_name = platform_display_name(platform)
    result = ExtractedVideoData(url=clean_url, platform=platform)

    # Step 1: Metadata-only extraction (download=False)
    meta_opts: dict[str, Any] = {
        "quiet": True,
        "no_warnings": True,
        "skip_download": True,
        "noplaylist": True,
        "socket_timeout": 15,
        "retries": 2,
        "ignoreerrors": False,
    }
    if platform == "instagram":
        cookie_path = get_instagram_cookiefile_path()
        if cookie_path is not None:
            meta_opts["cookiefile"] = str(cookie_path)

    info: Any = None
    ytdlp_error: Exception | None = None
    try:
        with yt_dlp.YoutubeDL(meta_opts) as ydl:
            info = ydl.extract_info(clean_url, download=False)
    except yt_dlp.utils.DownloadError as exc:
        ytdlp_error = exc

    # Instagram cloud-IP fallback: try /embed/captioned/ before giving up
    if (ytdlp_error is not None or not isinstance(info, dict)) and platform == "instagram":
        embed_data = extract_instagram_embed_fallback(
            clean_url,
            download_video=download_video,
        )
        if embed_data is not None and (embed_data.video_file_path is not None or embed_data.has_usable_text()):
            return embed_data

    if ytdlp_error is not None:
        err_lower = str(ytdlp_error).lower()
        if any(pat in err_lower for pat in BLOCK_ERROR_PATTERNS):
            if platform == "instagram":
                raise VideoBlockedError(
                    "Instagram blocked server access from the cloud IP (login wall). "
                    "Switch to the Upload Video tab to pick a screen recording or saved Reel, "
                    "or paste the caption into Paste Text."
                ) from ytdlp_error
            raise VideoBlockedError(
                f"{plat_name} blocked server access from the cloud IP (or requires login). "
                "Please copy the video caption/description and paste it into the Text Import tab instead."
            ) from ytdlp_error
        raise VideoBlockedError(
            f"Could not extract video details from {plat_name}. "
            "Please copy the video caption/description and paste it into the Text Import tab instead. "
            f"(Details: {str(ytdlp_error)[:180]})"
        ) from ytdlp_error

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
            result.warnings.append(
                f"Subtitle fetch skipped ({type(exc).__name__}); using title and description."
            )
    else:
        result.warnings.append("No subtitle track available; using title and description.")

    # Step 3: Download compact short video into temp cache for visual matching & streaming
    # Only auto-download videos under 6 minutes so long YouTube videos stay fast on free tier
    if download_video and (result.duration_seconds == 0 or result.duration_seconds <= 360):
        try:
            result.video_file_path = download_video_to_cache(clean_url)
            if result.duration_seconds == 0 and result.video_file_path is not None:
                result.duration_seconds = probe_video_duration_seconds(result.video_file_path)
        except Exception as exc:  # noqa: BLE001
            logger.info("Short video cache download skipped: %s", exc)
            result.warnings.append(f"Video stream cache skipped ({str(exc)[:100]}).")

    if not result.has_usable_text() and result.video_file_path is None:
        if platform == "instagram":
            raise VideoBlockedError(
                "Instagram blocked server access or returned zero readable text. "
                "Try the Upload Video tab with a saved Reel / screen recording, or paste the caption into Paste Text."
            )
        raise VideoBlockedError(
            f"{plat_name} blocked server access or returned zero readable caption/subtitle text. "
            "Please copy the video caption or ingredients and paste them into the Text Import tab instead."
        )

    return result


def resolve_ffmpeg_exe() -> str | None:
    """Returns a usable ffmpeg executable (system PATH or bundled imageio-ffmpeg)."""
    sys_ffmpeg = shutil.which("ffmpeg")
    if sys_ffmpeg:
        return sys_ffmpeg
    try:
        import imageio_ffmpeg  # type: ignore[import-untyped]

        exe = imageio_ffmpeg.get_ffmpeg_exe()
        if exe and Path(exe).exists():
            return str(exe)
    except Exception as exc:  # noqa: BLE001
        logger.warning("imageio-ffmpeg lookup failed: %s", exc)
    return None


def probe_video_duration_seconds(video_path: Path) -> int:
    """Probes video duration in whole seconds via ffmpeg stderr output."""
    if not video_path.exists():
        return 0
    ffmpeg_exe = resolve_ffmpeg_exe()
    if not ffmpeg_exe:
        return 0
    try:
        proc = subprocess.run(
            [ffmpeg_exe, "-hide_banner", "-i", str(video_path)],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=10,
            check=False,
        )
        stderr_text = proc.stderr.decode("utf-8", errors="ignore")
        m = re.search(r"Duration:\s*(\d{2}):(\d{2}):(\d{2}(?:\.\d+)?)", stderr_text)
        if m:
            hrs = int(m.group(1))
            mins = int(m.group(2))
            secs = float(m.group(3))
            return max(1, int(round(hrs * 3600 + mins * 60 + secs)))
    except Exception as exc:  # noqa: BLE001
        logger.warning("Duration probe failed for %s: %s", video_path, exc)
    return 0


def encode_jpeg_data_url(jpeg_bytes: bytes) -> str:
    """Encodes raw JPEG bytes as an inline base64 data URL."""
    b64 = base64.b64encode(jpeg_bytes).decode("ascii")
    return f"data:image/jpeg;base64,{b64}"


def extract_video_frame_jpeg(
    video_path: Path,
    timestamp_seconds: float,
    max_width: int = 840,
) -> bytes:
    """Extracts a crisp single JPEG frame from a cached video at `timestamp_seconds`."""
    if not video_path.exists() or video_path.stat().st_size == 0:
        raise FileNotFoundError(f"Cached video not found: {video_path}")

    ffmpeg_exe = resolve_ffmpeg_exe()
    if not ffmpeg_exe:
        raise RuntimeError(
            "ffmpeg is not installed on the backend (install imageio-ffmpeg or system ffmpeg)."
        )

    target = max(0.0, float(timestamp_seconds))
    candidates = [target]
    if target > 1.5:
        candidates.append(max(0.0, target - 1.5))
    if target > 0.0:
        candidates.append(0.0)

    last_err = ""
    for ts in candidates:
        cmd = [
            ffmpeg_exe,
            "-hide_banner",
            "-loglevel",
            "error",
            "-ss",
            f"{ts:.3f}",
            "-i",
            str(video_path),
            "-frames:v",
            "1",
            "-vf",
            f"scale='min({max_width},iw)':-2",
            "-q:v",
            "3",
            "-f",
            "image2pipe",
            "-vcodec",
            "mjpeg",
            "pipe:1",
        ]
        proc = subprocess.run(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=20,
            check=False,
        )
        if proc.returncode == 0 and len(proc.stdout) > 256 and proc.stdout[:2] == b"\xff\xd8":
            return proc.stdout
        last_err = proc.stderr.decode("utf-8", errors="ignore").strip()[:220]

    raise RuntimeError(f"Could not extract frame at {target:.2f}s ({last_err or 'empty output'})")


def extract_timestamped_frames_jpeg(
    video_path: Path,
    *,
    interval_seconds: float = 2.0,
    max_frames: int = 28,
    max_width: int = 512,
) -> list[tuple[int, bytes]]:
    """Extracts timestamped JPEG frames every ~2 seconds for visual OCR & timestamp alignment.

    Returns a list of `(timestamp_seconds, jpeg_bytes)` pairs. Automatically
    widens the interval for videos longer than `interval_seconds * max_frames`
    so the entire video stays within `max_frames`.
    """
    if not video_path.exists() or video_path.stat().st_size == 0:
        return []

    ffmpeg_exe = resolve_ffmpeg_exe()
    if not ffmpeg_exe:
        return []

    duration = probe_video_duration_seconds(video_path)
    step = max(1.0, float(interval_seconds))
    if duration > 0 and duration / step > max_frames:
        step = max(step, duration / float(max_frames))

    fps_expr = f"1/{step:.3f}"
    frames: list[tuple[int, bytes]] = []

    with tempfile.TemporaryDirectory(prefix="mise_frames_") as tmp_dir:
        out_pattern = str(Path(tmp_dir) / "frame_%04d.jpg")
        cmd = [
            ffmpeg_exe,
            "-hide_banner",
            "-loglevel",
            "error",
            "-i",
            str(video_path),
            "-vf",
            f"fps={fps_expr},scale='min({max_width},iw)':-2",
            "-frames:v",
            str(max_frames),
            "-q:v",
            "5",
            out_pattern,
        ]
        try:
            proc = subprocess.run(
                cmd,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                timeout=35,
                check=False,
            )
            if proc.returncode != 0:
                return []
        except Exception as exc:  # noqa: BLE001
            logger.warning("Timestamped frame extraction failed: %s", exc)
            return []

        jpg_files = sorted(Path(tmp_dir).glob("frame_*.jpg"))
        for idx, jpg_path in enumerate(jpg_files):
            try:
                raw = jpg_path.read_bytes()
                if len(raw) > 256 and raw[:2] == b"\xff\xd8":
                    ts_sec = int(round(idx * step))
                    frames.append((ts_sec, raw))
            except OSError:
                continue

    return frames

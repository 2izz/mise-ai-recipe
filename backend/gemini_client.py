"""Resilient Gemini API client with model auto-discovery, visual timestamp matching,
automatic fallback retries, range-aware timer detection, and detailed portioning rules.
"""

from __future__ import annotations

import asyncio
import base64
import hashlib
import json
import logging
import re
import time
from typing import Any

import httpx

from extractor import (
    ExtractedVideoData,
    encode_jpeg_data_url,
    extract_timestamped_frames_jpeg,
    extract_video_frame_jpeg,
    format_mmss,
)

logger = logging.getLogger("mise_ai.gemini")

GEMINI_API_BASE = "https://generativelanguage.googleapis.com/v1beta"
GEMINI_UPLOAD_URL = "https://generativelanguage.googleapis.com/upload/v1beta/files"
INLINE_VIDEO_LIMIT_BYTES = 10 * 1024 * 1024

DEFAULT_FLASH_FALLBACKS: list[str] = [
    "gemini-3.5-flash-lite",
    "gemini-2.5-flash-lite",
    "gemini-2.5-flash",
    "gemini-2.0-flash",
    "gemini-flash-latest",
]

EXCLUDED_MODEL_SUBSTRINGS = (
    "image",
    "audio",
    "tts",
    "live",
    "embedding",
    "aqa",
    "robotics",
    "computer-use",
    "banana",
    "veo",
    "imagen",
)

_MODEL_CACHE: dict[str, tuple[float, list[str]]] = {}
_MODEL_CACHE_TTL_SECONDS = 600.0

RECIPE_JSON_PROMPT_CONTRACT = """Return ONLY a valid JSON object (no markdown fences, no commentary) matching this exact structure:
{
  "title": "Descriptive Dish Name",
  "subtitle": "Appetizing one-sentence summary",
  "coverEmoji": "🍪",
  "heroThumbnailSeconds": 48,
  "prepMinutes": 15,
  "cookMinutes": 12,
  "difficulty": "easy",
  "servings": 6,
  "servingUnit": "cookies",
  "categories": ["Baking", "Desserts"],
  "personalNotes": "Makes 5-6 large bakery-style cookies (~630g total dough, ~105g per cookie ball).",
  "ingredients": [
    {
      "name": "Chocolate chips",
      "quantity": 1,
      "unit": "cup",
      "grams": 170,
      "aisle": "Baking",
      "prepNote": "semi-sweet or dark",
      "substitutions": [
        { "name": "Chopped dark chocolate bar", "ratio": "1:1", "note": "Melts into gooey puddles." }
      ]
    }
  ],
  "steps": [
    {
      "stepNumber": 1,
      "title": "Scoop & Portion Cookie Dough",
      "instruction": "Makes 5–6 large cookies (~630g total dough). Scoop and weigh into ~105g per cookie ball and chill for 30 minutes - 1 hour.",
      "chefTip": "Weighing each ball guarantees even baking.",
      "timestampStartSeconds": 24,
      "timestampEndSeconds": 39,
      "timestampCaption": "Scooping and shaping ~105g dough balls",
      "visualCue": "Tall, craggy mounds spaced 2 inches apart",
      "timerSeconds": 1800,
      "timers": [
        { "label": "Chill Dough", "durationSeconds": 1800, "triggerCue": "30 minutes - 1 hour" }
      ]
    },
    {
      "stepNumber": 2,
      "title": "Bake Until Golden Edges",
      "instruction": "Bake at 185°C (365°F) for 10-12 minutes until rims are deep golden and centers look softly set.",
      "chefTip": "Pull slightly early; cookies finish setting on the hot tray.",
      "timestampStartSeconds": 40,
      "timestampEndSeconds": 54,
      "timestampCaption": "Baking at 185°C (365°F) until golden",
      "visualCue": "Set caramelized edges with slightly glossy centers",
      "timerSeconds": 660,
      "timers": [
        { "label": "Bake Cookies", "durationSeconds": 660, "triggerCue": "10-12 minutes" }
      ]
    }
  ]
}

Strict Culinary & Formatting Rules:
1. `title`, `ingredients` (at least 1 item), and `steps` (at least 1 item) MUST be non-empty.
2. `difficulty` must be one of: "easy", "medium", or "hard".
3. Normalize ingredient typos and awkward phrasing (for example, if a caption says "chocolate chip cookies" in the ingredient list when it means "chocolate chips", write "Chocolate chips"; expand "ap flour" to "All-purpose flour", "choc chips" to "Chocolate chips").
4. Every ingredient MUST include numeric `quantity`, `unit`, accurate `grams` equivalent, and `aisle` (Produce, Meat & Seafood, Dairy, Baking, Pantry, International, or Spices).
5. Wrap inline ingredient amounts inside step `instruction` using: `{{amt:<number>|<unit>|<grams>|<short ingredient label>}}`.
6. **Detailed Portioning & Gram Weights:** For any shaping, scooping, rolling, or portioning step (cookies, meatballs, dough balls, muffins, patties, etc.), ALWAYS state:
   - Exact yield (e.g., `Makes 5–6 large cookies`),
   - Total dough/mixture weight in grams (sum of all ingredient grams), AND
   - Exact gram weight per piece/ball (e.g., `~105g per cookie ball`).
7. **Dual Oven & Cooking Temperatures:** Format EVERY oven, air-fryer, or frying temperature in BOTH Celsius and Fahrenheit, e.g., `185°C (365°F)` or `175°C (350°F)`.
8. **Timers on EVERY Timed Step:** Whenever a step mentions ANY duration (baking, resting, chilling, marinating, simmering, searing, boiling, frying, whipping), ALWAYS populate BOTH `timerSeconds` (integer seconds) AND `timers`:
   - For same-unit ranges like `10-12 minutes`, use the midpoint (`11 min` -> `660` sec).
   - For mixed-unit ranges like `30 minutes - 1 hour`, use the safe lower bound (`30 min` -> `1800` sec).
9. **Visual Timestamp Matching:** When a video is attached, WATCH the video frames carefully and align each step's `timestampStartSeconds` and `timestampEndSeconds` to the EXACT on-screen moment that specific action happens (e.g., creaming butter & sugar vs. folding dry ingredients vs. scooping vs. baking). Never guess evenly spaced timestamps if the video shows the actual timing!
10. **Finished-Dish Hero Thumbnail (`heroThumbnailSeconds`):** Return `heroThumbnailSeconds` (a number in seconds, typically between 75% and 95% of the video duration) pointing to the clearest, sharpest, best-lit shot of the **finished dish**—avoiding blurry `0:00` intro frames, raw ingredients, or talking-head intros.
"""


def _rank_flash_model(model_id: str) -> tuple[int, str]:
    preferred_order = [
        "gemini-3.5-flash-lite",
        "gemini-3.5-flash",
        "gemini-3.0-flash-lite",
        "gemini-3.0-flash",
        "gemini-2.5-flash-lite",
        "gemini-2.5-flash",
        "gemini-2.0-flash-lite",
        "gemini-2.0-flash",
        "gemini-flash-lite-latest",
        "gemini-flash-latest",
    ]
    lower = model_id.lower()
    if lower in preferred_order:
        return (preferred_order.index(lower), lower)
    if "flash-lite" in lower:
        return (50, lower)
    if "preview" not in lower and "exp" not in lower:
        return (60, lower)
    return (80, lower)


async def discover_flash_models(
    api_key: str,
    http_client: httpx.AsyncClient,
    force_refresh: bool = False,
) -> list[str]:
    """Queries GET /v1beta/models to build a verified fallback list of flash models."""
    key_hash = hashlib.sha256(api_key.encode("utf-8")).hexdigest()[:16]
    cached = _MODEL_CACHE.get(key_hash)
    now = time.monotonic()
    if not force_refresh and cached and (now - cached[0]) < _MODEL_CACHE_TTL_SECONDS:
        return list(cached[1])

    discovered: list[str] = []
    try:
        resp = await http_client.get(
            f"{GEMINI_API_BASE}/models",
            params={"key": api_key, "pageSize": 100},
            timeout=15.0,
        )
        if resp.status_code == 200:
            payload = resp.json()
            for item in payload.get("models") or []:
                if not isinstance(item, dict):
                    continue
                methods = item.get("supportedGenerationMethods") or []
                if "generateContent" not in methods:
                    continue
                raw_name = str(item.get("name") or "")
                model_id = raw_name.removeprefix("models/").strip()
                lower = model_id.lower()
                if "flash" not in lower:
                    continue
                if any(bad in lower for bad in EXCLUDED_MODEL_SUBSTRINGS):
                    continue
                if model_id and model_id not in discovered:
                    discovered.append(model_id)
    except Exception as exc:  # noqa: BLE001
        logger.warning("Model discovery failed, using default fallback list: %s", exc)

    if discovered:
        discovered.sort(key=_rank_flash_model)
        ordered = discovered[:6]
    else:
        ordered = list(DEFAULT_FLASH_FALLBACKS)

    _MODEL_CACHE[key_hash] = (now, ordered)
    return list(ordered)


def clear_model_cache() -> None:
    _MODEL_CACHE.clear()


def _unit_to_seconds(unit: str) -> int:
    u = unit.lower().strip()
    if u.startswith("h"):
        return 3600
    if u.startswith("m"):
        return 60
    return 1


def _infer_timer_label(text: str, match_start: int) -> str:
    snippet = text[max(0, match_start - 40) : match_start].lower()
    for kw, label in (
        ("bake", "Bake"),
        ("simmer", "Simmer"),
        ("rest", "Rest"),
        ("cool", "Cool"),
        ("chill", "Chill"),
        ("fridge", "Chill"),
        ("freeze", "Freeze"),
        ("fry", "Fry"),
        ("crisp", "Crisp"),
        ("sear", "Sear"),
        ("boil", "Boil"),
        ("roast", "Roast"),
        ("marinat", "Marinate"),
        ("whip", "Whip"),
        ("cream", "Cream"),
        ("saut", "Sauté"),
    ):
        if kw in snippet:
            return label
    return "Step Timer"


def detect_timers_in_text(text: str, id_prefix: str) -> list[dict[str, Any]]:
    """Detects single durations, hyphenated ranges (10-12 minutes -> 660s), and
    mixed-unit ranges (30 minutes - 1 hour -> 1800s) in step prose.
    """
    unit_pat = r"(?:hours?|hrs?|hr|minutes?|mins?|min|seconds?|secs?|sec)"
    # Matches:
    # 1) Mixed-unit range: "30 minutes - 1 hour", "45 mins to 1 hr"
    # 2) Same-unit range:  "10-12 minutes", "10–12 min", "3 to 5 minutes"
    # 3) Single duration:  "15 minutes", "45 seconds", "1.5 hours"
    pattern = re.compile(
        rf"(\d+(?:\.\d+)?)\s*({unit_pat})\s*(?:[-–—]|to)\s*(\d+(?:\.\d+)?)\s*({unit_pat})\b"
        rf"|(\d+(?:\.\d+)?)\s*(?:[-–—]|to)\s*(\d+(?:\.\d+)?)\s*({unit_pat})\b"
        rf"|(\d+(?:\.\d+)?)\s*({unit_pat})\b",
        re.IGNORECASE,
    )

    timers: list[dict[str, Any]] = []
    seen_seconds: set[int] = set()
    idx = 0
    for m in pattern.finditer(text):
        seconds = 0
        if m.group(1) and m.group(2):
            # Mixed-unit range (e.g. "30 minutes - 1 hour" -> 1800s safe lower bound)
            seconds = round(float(m.group(1)) * _unit_to_seconds(m.group(2)))
        elif m.group(5) and m.group(6) and m.group(7):
            # Same-unit range (e.g. "10-12 minutes" -> 11 min = 660s)
            lo = float(m.group(5))
            hi = float(m.group(6))
            avg = (lo + hi) / 2.0
            seconds = round(avg * _unit_to_seconds(m.group(7)))
        elif m.group(8) and m.group(9):
            seconds = round(float(m.group(8)) * _unit_to_seconds(m.group(9)))

        if seconds < 10 or seconds in seen_seconds:
            continue
        seen_seconds.add(seconds)
        timers.append(
            {
                "id": f"{id_prefix}_t{idx}",
                "label": _infer_timer_label(text, m.start()),
                "durationSeconds": seconds,
                "triggerCue": f'Detected "{m.group(0).strip()}"',
            }
        )
        idx += 1

    return timers


def build_video_extraction_prompt(
    video: ExtractedVideoData,
    has_visual_video: bool,
    has_timestamped_frames: bool = False,
) -> str:
    duration_hint = (
        f"{video.duration_seconds} seconds ({format_mmss(video.duration_seconds)})"
        if video.duration_seconds > 0
        else "unknown"
    )
    combined = video.combined_text() or "(No text caption provided — extract all ingredients, measurements, temperatures, and steps directly from the video frames, on-screen text overlays, and audio!)"
    if has_visual_video or has_timestamped_frames:
        visual_note = (
            "IMPORTANT: Real visual media from the cooking video is attached"
            + (" (including 2-second timestamped frames AND video/audio)" if (has_visual_video and has_timestamped_frames) else "")
            + "! Carefully READ ALL on-screen text overlays, ingredient cards, measurements, and listen to audio narration "
            "even if the text caption is missing or sparse. Match each step's `timestampStartSeconds` and `timestampEndSeconds` "
            "to the EXACT seconds that cooking action appears on screen (e.g., creaming butter/sugar vs. folding chocolate chips "
            "vs. scooping dough vs. baking), AND set `heroThumbnailSeconds` to the exact second (typically 75%–95% through the video) "
            "with the sharpest, best-lit shot of the finished dish."
        )
    else:
        visual_note = (
            "Align each step's `timestampStartSeconds` and `timestampEndSeconds` to the subtitle cues and video duration, "
            "and estimate `heroThumbnailSeconds` near the finished-dish reveal (75%–95% of video duration)."
        )
    return f"""You are an expert culinary AI assistant extracting an exact, cookable structured recipe from a social media cooking video.

Video Platform: {video.platform}
Video URL: {video.url}
Total Video Duration: {duration_hint}
{visual_note}

Extracted Video Metadata, Caption & Subtitles:
\"\"\"
{combined}
\"\"\"

{RECIPE_JSON_PROMPT_CONTRACT}"""


def build_text_extraction_prompt(raw_text: str) -> str:
    return f"""You are an expert culinary AI assistant converting messy raw recipe text into a crisp, structured recipe.

Raw Recipe Text:
\"\"\"
{raw_text.strip()[:8000]}
\"\"\"

{RECIPE_JSON_PROMPT_CONTRACT}"""


def _strip_json_code_fences(text: str) -> str:
    cleaned = text.strip()
    if cleaned.startswith("```"):
        lines = cleaned.splitlines()
        if lines and lines[0].strip().startswith("```"):
            lines = lines[1:]
        if lines and lines[-1].strip() == "```":
            lines = lines[:-1]
        cleaned = "\n".join(lines).strip()
    if cleaned and not cleaned.startswith("{"):
        start = cleaned.find("{")
        end = cleaned.rfind("}")
        if start != -1 and end > start:
            cleaned = cleaned[start : end + 1].strip()
    return cleaned


def _extract_and_validate_recipe_json(
    envelope: dict[str, Any],
    raw_body: str,
    model_id: str,
) -> dict[str, Any]:
    """Parses non-thought JSON parts and validates non-empty title, ingredients, steps."""
    candidates = envelope.get("candidates") or []
    first = candidates[0] if candidates and isinstance(candidates[0], dict) else {}
    finish_reason = first.get("finishReason") or "UNKNOWN"
    block_reason = (envelope.get("promptFeedback") or {}).get("blockReason")
    snippet = raw_body.strip().replace("\n", " ")[:320]

    def diag(msg: str) -> str:
        bits = [f"model={model_id}", f"finishReason={finish_reason}"]
        if block_reason:
            bits.append(f"blockReason={block_reason}")
        if snippet:
            bits.append(f"body={snippet}")
        return f"{msg} [{' | '.join(bits)}]"

    if not candidates or not isinstance(candidates[0], dict):
        raise RuntimeError(diag("Gemini API returned no recipe candidates."))

    res_parts = (first.get("content") or {}).get("parts") or []
    raw_json_text = ""
    for part in res_parts:
        if not isinstance(part, dict):
            continue
        if part.get("thought") is True:
            continue
        text_val = part.get("text")
        if isinstance(text_val, str) and text_val.strip():
            cleaned = _strip_json_code_fences(text_val)
            if cleaned:
                raw_json_text = cleaned
                break

    if not raw_json_text:
        raise RuntimeError(diag("Gemini API returned an empty recipe payload."))

    try:
        parsed = json.loads(raw_json_text)
    except json.JSONDecodeError as exc:
        raise RuntimeError(diag(f"Gemini API returned invalid JSON ({exc}).")) from exc

    if not isinstance(parsed, dict):
        raise RuntimeError(diag("Gemini API returned a non-object JSON payload."))

    title = str(parsed.get("title") or "").strip()
    ingredients = parsed.get("ingredients")
    steps = parsed.get("steps")
    if (
        not title
        or not isinstance(ingredients, list)
        or len(ingredients) == 0
        or not isinstance(steps, list)
        or len(steps) == 0
    ):
        raise RuntimeError(
            diag("Gemini API returned incomplete recipe JSON (missing title, ingredients, or steps).")
        )

    return parsed


def _palette_for_categories(categories: list[str]) -> list[int]:
    joined = " ".join(categories).lower()
    if "baking" in joined or "dessert" in joined or "sweet" in joined:
        return [0xFF9C6644, 0xFF4A2511]
    if "seafood" in joined or "fish" in joined or "salad" in joined:
        return [0xFF2B6E5C, 0xFF143A32]
    if "chicken" in joined or "asian" in joined or "spicy" in joined:
        return [0xFFD94A27, 0xFF6E1D13]
    if "pasta" in joined or "italian" in joined:
        return [0xFFD64531, 0xFF7B241C]
    return [0xFFFF6B6B, 0xFFB83B3B]


def normalize_to_flutter_recipe(
    gemini_data: dict[str, Any],
    video: ExtractedVideoData | None = None,
) -> dict[str, Any]:
    """Transforms Gemini's validated JSON into the exact Flutter Recipe.fromJson map."""
    now_ms = int(time.time() * 1000)
    recipe_id = f"rec_{now_ms}"
    categories = [
        str(c).strip()
        for c in (gemini_data.get("categories") or ["Quick Meals"])
        if str(c).strip()
    ] or ["Imported"]

    ingredients: list[dict[str, Any]] = []
    for idx, raw_ing in enumerate(gemini_data.get("ingredients") or []):
        if not isinstance(raw_ing, dict):
            continue
        subs = []
        for s in raw_ing.get("substitutions") or []:
            if isinstance(s, dict) and s.get("name"):
                subs.append(
                    {
                        "name": str(s.get("name", "")).strip(),
                        "ratio": str(s.get("ratio", "1:1")).strip(),
                        "note": str(s.get("note", "")).strip(),
                    }
                )
        qty_raw = raw_ing.get("quantity", 1)
        grams_raw = raw_ing.get("grams")
        try:
            qty_val = float(qty_raw)
        except (TypeError, ValueError):
            qty_val = 1.0
        try:
            grams_val = float(grams_raw) if grams_raw is not None else None
            if grams_val is not None and grams_val <= 0:
                grams_val = None
        except (TypeError, ValueError):
            grams_val = None

        ingredients.append(
            {
                "id": f"{recipe_id}_ing_{idx}",
                "name": str(raw_ing.get("name", "Ingredient")).strip(),
                "quantity": qty_val,
                "unit": str(raw_ing.get("unit", "")).strip(),
                "grams": grams_val,
                "aisle": str(raw_ing.get("aisle", "Pantry")).strip() or "Pantry",
                "prepNote": str(raw_ing.get("prepNote", "")).strip() or None,
                "substitutions": subs,
                "activeSubstitution": None,
            }
        )

    max_duration = video.duration_seconds if (video and video.duration_seconds > 0) else None
    steps: list[dict[str, Any]] = []
    for idx, raw_step in enumerate(gemini_data.get("steps") or []):
        if not isinstance(raw_step, dict):
            continue

        step_title = str(raw_step.get("title", f"Step {idx + 1}")).strip()
        instruction = str(raw_step.get("instruction", "")).strip()

        timestamp_obj: dict[str, Any] | None = None
        if video is not None:
            start_s = int(raw_step.get("timestampStartSeconds") or 0)
            end_s = int(raw_step.get("timestampEndSeconds") or (start_s + 10))
            start_s = max(0, start_s)
            if max_duration is not None:
                start_s = min(start_s, max(0, max_duration - 2))
                end_s = min(max(start_s + 2, end_s), max_duration)
            elif end_s <= start_s:
                end_s = start_s + 10
            timestamp_obj = {
                "startSeconds": start_s,
                "endSeconds": end_s,
                "caption": str(
                    raw_step.get("timestampCaption")
                    or step_title
                    or f"Step {idx + 1} clip"
                ).strip(),
                "visualCue": str(
                    raw_step.get("visualCue") or "Watch texture and color cues."
                ).strip(),
            }

        timers: list[dict[str, Any]] = []
        for t_idx, raw_t in enumerate(raw_step.get("timers") or []):
            if not isinstance(raw_t, dict):
                continue
            try:
                dur = int(raw_t.get("durationSeconds") or 0)
            except (TypeError, ValueError):
                dur = 0
            if dur >= 10:
                timers.append(
                    {
                        "id": f"{recipe_id}_s{idx}_t{t_idx}",
                        "label": str(raw_t.get("label", "Step Timer")).strip() or "Step Timer",
                        "durationSeconds": dur,
                        "triggerCue": str(raw_t.get("triggerCue", "Auto-detected")).strip(),
                    }
                )

        # Also honor top-level `timerSeconds` field if provided without `timers` array
        if not timers and raw_step.get("timerSeconds") is not None:
            try:
                ts_val = int(raw_step["timerSeconds"])
            except (TypeError, ValueError):
                ts_val = 0
            if ts_val >= 10:
                timers.append(
                    {
                        "id": f"{recipe_id}_s{idx}_t0",
                        "label": step_title or "Step Timer",
                        "durationSeconds": ts_val,
                        "triggerCue": "AI timer",
                    }
                )

        # Regex fallback so NO timed step ever lacks a timer pill
        if not timers:
            timers = detect_timers_in_text(f"{step_title}. {instruction}", f"{recipe_id}_s{idx}")

        steps.append(
            {
                "id": f"{recipe_id}_step_{idx + 1}",
                "stepNumber": idx + 1,
                "title": step_title,
                "instruction": instruction,
                "timestamp": timestamp_obj,
                "timerSeconds": timers[0]["durationSeconds"] if timers else None,
                "timers": timers,
                "chefTip": str(raw_step.get("chefTip", "")).strip() or None,
            }
        )

    difficulty_raw = str(gemini_data.get("difficulty") or "easy").lower().strip()
    if difficulty_raw not in ("easy", "medium", "hard"):
        difficulty_raw = "easy"

    # Compute heroThumbnailSeconds (best finished-dish frame, avoiding blurry 0:00 intros)
    hero_thumb_sec: float | None = None
    raw_hero = gemini_data.get("heroThumbnailSeconds")
    if isinstance(raw_hero, (int, float)) and raw_hero >= 0:
        hero_thumb_sec = float(raw_hero)
    elif isinstance(raw_hero, str):
        try:
            parsed_hero = float(raw_hero.strip())
            if parsed_hero >= 0:
                hero_thumb_sec = parsed_hero
        except ValueError:
            pass

    if max_duration is not None and max_duration > 0:
        if hero_thumb_sec is None or (max_duration >= 6 and hero_thumb_sec < 1.0):
            hero_thumb_sec = round(max_duration * 0.85, 1)
        else:
            hero_thumb_sec = round(min(max(0.0, hero_thumb_sec), max(0.0, max_duration - 0.5)), 2)

    cover_image_url: str | None = video.thumbnail_url if video else None
    if (
        video is not None
        and video.video_file_path is not None
        and video.video_file_path.exists()
    ):
        frame_ts = hero_thumb_sec if hero_thumb_sec is not None else 2.0
        try:
            jpeg_bytes = extract_video_frame_jpeg(
                video.video_file_path,
                frame_ts,
                max_width=720,
            )
            cover_image_url = encode_jpeg_data_url(jpeg_bytes)
        except Exception as exc:  # noqa: BLE001
            logger.warning("Auto hero-frame extraction failed at %.2fs: %s", frame_ts, exc)

    return {
        "id": recipe_id,
        "title": str(gemini_data.get("title") or (video.title if video else "Imported Recipe")).strip(),
        "subtitle": str(
            gemini_data.get("subtitle")
            or (f"Extracted from {video.creator} via yt-dlp & Gemini AI." if video else "Structured with Gemini AI.")
        ).strip(),
        "coverImageUrl": cover_image_url,
        "imageUrl": cover_image_url,
        "heroThumbnailSeconds": hero_thumb_sec,
        "accentGradientColors": _palette_for_categories(categories),
        "coverEmoji": str(gemini_data.get("coverEmoji") or "🍳").strip(),
        "sourceType": video.platform if video else "textPaste",
        "sourceUrl": video.url if video else None,
        "sourceCreator": video.creator if video else None,
        "prepMinutes": max(1, int(gemini_data.get("prepMinutes") or 10)),
        "cookMinutes": max(1, int(gemini_data.get("cookMinutes") or 15)),
        "difficulty": difficulty_raw,
        "servings": max(1, int(gemini_data.get("servings") or 2)),
        "servingUnit": str(gemini_data.get("servingUnit") or "servings").strip(),
        "categories": categories,
        "ingredients": ingredients,
        "steps": steps,
        "personalNotes": str(gemini_data.get("personalNotes") or "").strip(),
        "rating": None,
        "cookLogs": [],
        "createdAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "isFavorite": False,
    }


async def _upload_video_to_gemini_files(
    client: httpx.AsyncClient,
    api_key: str,
    video_bytes: bytes,
    mime_type: str = "video/mp4",
) -> tuple[str, str]:
    """Uploads a 10–26 MB video via Gemini Files API and waits until ACTIVE."""
    headers = {
        "x-goog-api-key": api_key,
        "X-Goog-Upload-Protocol": "multipart",
    }
    metadata = {"file": {"display_name": "mise_recipe_video.mp4"}}
    files = {
        "metadata": (None, json.dumps(metadata), "application/json; charset=UTF-8"),
        "file": ("video.mp4", video_bytes, mime_type),
    }
    resp = await client.post(GEMINI_UPLOAD_URL, headers=headers, files=files, timeout=90.0)
    resp.raise_for_status()
    payload = resp.json()
    file_obj = payload.get("file") or payload
    file_uri = str(file_obj["uri"])
    file_name = str(file_obj.get("name", ""))

    # Poll until Gemini finishes processing video frames (up to ~24s)
    if file_name and str(file_obj.get("state", "")).upper() == "PROCESSING":
        for _ in range(12):
            await asyncio.sleep(2.0)
            poll = await client.get(
                f"{GEMINI_API_BASE}/{file_name}",
                headers={"x-goog-api-key": api_key},
                timeout=15.0,
            )
            if poll.status_code == 200:
                state = str(poll.json().get("state", "")).upper()
                if state == "ACTIVE":
                    break
                if state == "FAILED":
                    raise RuntimeError("Gemini Files API failed to process video.")

    return file_uri, file_name


def _guess_video_mime_type(path_str: str) -> str:
    lower = path_str.lower()
    if lower.endswith(".mov"):
        return "video/quicktime"
    if lower.endswith(".webm"):
        return "video/webm"
    return "video/mp4"


def _build_timestamped_frame_parts(frames: list[tuple[int, bytes]]) -> list[dict[str, Any]]:
    parts: list[dict[str, Any]] = []
    for ts_sec, jpeg_bytes in frames:
        parts.append({"text": f"[Video Frame at {format_mmss(ts_sec)} ({ts_sec}s)]"})
        parts.append(
            {
                "inline_data": {
                    "mime_type": "image/jpeg",
                    "data": base64.b64encode(jpeg_bytes).decode("ascii"),
                }
            }
        )
    return parts


async def _generate_recipe_json_with_fallbacks(
    prompt: str,
    api_key: str,
    http_client: httpx.AsyncClient,
    *,
    video_media_part: dict[str, Any] | None = None,
    frame_media_parts: list[dict[str, Any]] | None = None,
    allow_text_only_fallback: bool = True,
    retry_delay_seconds: float = 2.0,
    max_retries_per_model: int = 2,
) -> tuple[dict[str, Any], str]:
    """Discovers active flash models and tries each with 2-retry backoff on 503/429/timeout."""
    clean_key = api_key.strip()
    if not clean_key:
        raise ValueError("Missing Gemini API key.")

    models = await discover_flash_models(clean_key, http_client)
    errors: list[str] = []
    has_frames = bool(frame_media_parts)

    def make_body(include_video: bool, include_frames: bool) -> dict[str, Any]:
        parts: list[dict[str, Any]] = []
        if include_video and video_media_part is not None:
            parts.append(video_media_part)
        if include_frames and frame_media_parts:
            parts.extend(frame_media_parts)
        parts.append({"text": prompt})
        return {
            "contents": [{"role": "user", "parts": parts}],
            "generationConfig": {
                "temperature": 0.2,
                "maxOutputTokens": 4096,
                "responseMimeType": "application/json",
            },
        }

    headers = {
        "Content-Type": "application/json",
        "x-goog-api-key": clean_key,
    }

    for model_id in models:
        url = f"{GEMINI_API_BASE}/models/{model_id}:generateContent"
        include_video = video_media_part is not None
        include_frames = has_frames

        for attempt in range(max_retries_per_model + 1):
            has_any_media = include_video or include_frames
            try:
                response = await http_client.post(
                    url,
                    headers=headers,
                    json=make_body(include_video, include_frames),
                    timeout=110.0 if has_any_media else 60.0,
                )
            except (httpx.TimeoutException, httpx.NetworkError) as exc:
                errors.append(f"{model_id} attempt {attempt + 1}: {type(exc).__name__}")
                if attempt < max_retries_per_model:
                    if retry_delay_seconds > 0:
                        await asyncio.sleep(retry_delay_seconds)
                    continue
                break

            status = response.status_code
            if status in (401, 403):
                raise RuntimeError(
                    f"Gemini API key rejected (HTTP {status}): {response.text[:250]}"
                )

            if status in (503, 429):
                errors.append(f"{model_id} HTTP {status} (attempt {attempt + 1})")
                if attempt < max_retries_per_model:
                    if retry_delay_seconds > 0:
                        await asyncio.sleep(retry_delay_seconds)
                    continue
                break

            # If a model rejects the video payload with HTTP 400, gracefully degrade:
            # video+frames -> frames-only -> text-only (if usable text exists)
            if status == 400 and include_video:
                include_video = False
                if include_frames:
                    errors.append(f"{model_id} video HTTP 400, retrying with 2s frames")
                    continue
                if allow_text_only_fallback:
                    errors.append(f"{model_id} video HTTP 400, retrying text-only")
                    continue

            if status == 400 and include_frames and allow_text_only_fallback:
                errors.append(f"{model_id} frames HTTP 400, retrying text-only")
                include_frames = False
                continue

            if status in (404, 400) or status != 200:
                errors.append(f"{model_id} HTTP {status}: {response.text[:160]}")
                break

            try:
                envelope = response.json()
                parsed = _extract_and_validate_recipe_json(envelope, response.text, model_id)
                return parsed, model_id
            except RuntimeError as exc:
                errors.append(str(exc))
                break

    raise RuntimeError(
        "All Gemini flash models failed to return a valid recipe. "
        + " ; ".join(errors[-4:])
    )


async def extract_recipe_with_gemini(
    video: ExtractedVideoData,
    api_key: str,
    http_client: httpx.AsyncClient | None = None,
    *,
    retry_delay_seconds: float = 2.0,
    include_timestamped_frames: bool = False,
) -> tuple[dict[str, Any], str]:
    """Extracts a structured recipe using video + 2s timestamped frames (when cached) + captions/metadata."""
    if not video.has_usable_text() and video.video_file_path is None:
        raise ValueError("No readable video caption, description, or video file to send to Gemini.")

    owns_client = http_client is None
    client = http_client or httpx.AsyncClient(timeout=110.0)
    uploaded_file_name = ""
    media_part: dict[str, Any] | None = None
    frame_parts: list[dict[str, Any]] = []

    try:
        # Attach cached video (inline <=10MB or Gemini Files API <=50MB) for audio + motion
        if video.video_file_path is not None and video.video_file_path.is_file():
            mime_type = _guess_video_mime_type(str(video.video_file_path))
            try:
                video_bytes = video.video_file_path.read_bytes()
                if 0 < len(video_bytes) <= INLINE_VIDEO_LIMIT_BYTES:
                    media_part = {
                        "inline_data": {
                            "mime_type": mime_type,
                            "data": base64.b64encode(video_bytes).decode("ascii"),
                        }
                    }
                elif len(video_bytes) > INLINE_VIDEO_LIMIT_BYTES:
                    file_uri, uploaded_file_name = await _upload_video_to_gemini_files(
                        client, api_key.strip(), video_bytes, mime_type
                    )
                    media_part = {
                        "file_data": {
                            "mime_type": mime_type,
                            "file_uri": file_uri,
                        }
                    }
            except Exception as exc:  # noqa: BLE001
                logger.warning("Video attachment skipped, trying 2s frame extraction: %s", exc)
                media_part = None

            # Extract 2-second timestamped frames when requested (direct uploads),
            # when caption text is sparse/empty (Instagram Reels with on-screen ingredients),
            # or as a resilient fallback when full video upload failed.
            should_extract_frames = (
                include_timestamped_frames
                or media_part is None
                or not video.has_usable_text()
                or video.platform == "instagram"
            )
            if should_extract_frames:
                frames = await asyncio.to_thread(
                    extract_timestamped_frames_jpeg,
                    video.video_file_path,
                    interval_seconds=2.0,
                    max_frames=28,
                    max_width=512,
                )
                if frames:
                    frame_parts = _build_timestamped_frame_parts(frames)

        parsed, model_used = await _generate_recipe_json_with_fallbacks(
            build_video_extraction_prompt(
                video,
                has_visual_video=media_part is not None,
                has_timestamped_frames=bool(frame_parts),
            ),
            api_key,
            client,
            video_media_part=media_part,
            frame_media_parts=frame_parts or None,
            allow_text_only_fallback=video.has_usable_text(),
            retry_delay_seconds=retry_delay_seconds,
        )
        return normalize_to_flutter_recipe(parsed, video), model_used
    finally:
        if uploaded_file_name:
            try:
                await client.delete(
                    f"{GEMINI_API_BASE}/{uploaded_file_name}",
                    headers={"x-goog-api-key": api_key.strip()},
                    timeout=10.0,
                )
            except Exception:  # noqa: BLE001
                pass
        if owns_client:
            await client.aclose()


async def extract_recipe_from_text_with_gemini(
    raw_text: str,
    api_key: str,
    http_client: httpx.AsyncClient | None = None,
    *,
    retry_delay_seconds: float = 2.0,
) -> tuple[dict[str, Any], str]:
    """Extracts a structured recipe from raw text using the same fallback pipeline."""
    if not raw_text.strip():
        raise ValueError("Recipe text is empty.")

    owns_client = http_client is None
    client = http_client or httpx.AsyncClient(timeout=60.0)
    try:
        parsed, model_used = await _generate_recipe_json_with_fallbacks(
            build_text_extraction_prompt(raw_text),
            api_key,
            client,
            retry_delay_seconds=retry_delay_seconds,
        )
        return normalize_to_flutter_recipe(parsed, video=None), model_used
    finally:
        if owns_client:
            await client.aclose()

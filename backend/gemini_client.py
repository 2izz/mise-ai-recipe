"""Resilient Gemini API client with model auto-discovery & automatic fallback retries.

- Discovers active `flash` models supporting `generateContent` via
  `GET /v1beta/models` (starting with `gemini-3.5-flash-lite` and falling back
  across other active `flash` models).
- Retries up to 2 times (2-second backoff) on HTTP 503, 429, or timeouts before
  switching to the next fallback model.
- Uses clean JSON-mode payloads (`responseMimeType: "application/json"`,
  `maxOutputTokens: 4096`, NO `thinkingConfig`, NO strict `responseSchema`).
- Parses multi-part responses safely by skipping `thought: true` parts,
  stripping ```json fences, and validating non-empty `title`, `ingredients`,
  and `steps`.
"""

from __future__ import annotations

import asyncio
import hashlib
import json
import logging
import time
from typing import Any

import httpx

from extractor import ExtractedVideoData, format_mmss

logger = logging.getLogger("mise_ai.gemini")

GEMINI_API_BASE = "https://generativelanguage.googleapis.com/v1beta"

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

# Short-lived in-memory cache of discovered flash models per API key hash
_MODEL_CACHE: dict[str, tuple[float, list[str]]] = {}
_MODEL_CACHE_TTL_SECONDS = 600.0

RECIPE_JSON_PROMPT_CONTRACT = """Return ONLY a valid JSON object (no markdown fences, no commentary) matching this exact structure:
{
  "title": "Descriptive Dish Name",
  "subtitle": "Appetizing one-sentence summary",
  "coverEmoji": "🍳",
  "prepMinutes": 10,
  "cookMinutes": 15,
  "difficulty": "easy",
  "servings": 2,
  "servingUnit": "servings",
  "categories": ["Quick Meals", "Chicken"],
  "personalNotes": "Helpful serving or storage note",
  "ingredients": [
    {
      "name": "Boneless chicken thighs",
      "quantity": 1,
      "unit": "lb",
      "grams": 454,
      "aisle": "Meat & Seafood",
      "prepNote": "cut into bite-sized pieces",
      "substitutions": [
        { "name": "Chicken breast", "ratio": "1:1", "note": "Cook 1 minute less." }
      ]
    }
  ],
  "steps": [
    {
      "stepNumber": 1,
      "title": "Short Step Headline",
      "instruction": "Cook {{amt:1|lb|454|chicken thighs}} for 6 minutes until golden.",
      "chefTip": "Optional pro tip",
      "timestampStartSeconds": 0,
      "timestampEndSeconds": 15,
      "timestampCaption": "Short clip label",
      "visualCue": "Look for golden crisp edges",
      "timers": [
        { "label": "Cook Chicken", "durationSeconds": 360, "triggerCue": "6 minutes" }
      ]
    }
  ]
}

Strict requirements:
- `title`, `ingredients` (at least 1 item), and `steps` (at least 1 item) MUST be non-empty.
- `difficulty` must be one of: "easy", "medium", or "hard".
- Every ingredient must include numeric `quantity`, `unit`, accurate `grams` equivalent, and `aisle` (Produce, Meat & Seafood, Dairy, Baking, Pantry, International, or Spices).
- Wrap inline ingredient amounts inside step `instruction` using: `{{amt:<number>|<unit>|<grams>|<short ingredient label>}}`.
- Detect any waiting, resting, chilling, marinating, simmering, searing, boiling, frying, or baking durations in steps and emit entries in `timers` (seconds).
"""


def _rank_flash_model(model_id: str) -> tuple[int, str]:
    """Ranks preferred flash models starting with gemini-3.5-flash-lite."""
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
        # Ensure gemini-3.5-flash-lite is always tried first if present or configured
        ordered = discovered[:6]
    else:
        ordered = list(DEFAULT_FLASH_FALLBACKS)

    _MODEL_CACHE[key_hash] = (now, ordered)
    return list(ordered)


def clear_model_cache() -> None:
    _MODEL_CACHE.clear()


def build_video_extraction_prompt(video: ExtractedVideoData) -> str:
    duration_hint = (
        f"{video.duration_seconds} seconds ({format_mmss(video.duration_seconds)})"
        if video.duration_seconds > 0
        else "unknown"
    )
    combined = video.combined_text()
    return f"""You are an expert culinary AI assistant extracting an exact, cookable structured recipe from a social media cooking video.

Video Platform: {video.platform}
Video URL: {video.url}
Total Video Duration: {duration_hint}

Extracted Video Metadata, Caption & Subtitles:
\"\"\"
{combined}
\"\"\"

Map each step to realistic sequential `timestampStartSeconds` and `timestampEndSeconds` matching the subtitles/duration (keeping all timestamps within video duration when known, with end > start).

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
    # If text has leading/trailing prose around a JSON object, isolate the outermost object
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
                    or raw_step.get("title")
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

        steps.append(
            {
                "id": f"{recipe_id}_step_{idx + 1}",
                "stepNumber": idx + 1,
                "title": str(raw_step.get("title", f"Step {idx + 1}")).strip(),
                "instruction": str(raw_step.get("instruction", "")).strip(),
                "timestamp": timestamp_obj,
                "timers": timers,
                "chefTip": str(raw_step.get("chefTip", "")).strip() or None,
            }
        )

    difficulty_raw = str(gemini_data.get("difficulty") or "easy").lower().strip()
    if difficulty_raw not in ("easy", "medium", "hard"):
        difficulty_raw = "easy"

    return {
        "id": recipe_id,
        "title": str(gemini_data.get("title") or (video.title if video else "Imported Recipe")).strip(),
        "subtitle": str(
            gemini_data.get("subtitle")
            or (f"Extracted from {video.creator} via yt-dlp & Gemini AI." if video else "Structured with Gemini AI.")
        ).strip(),
        "coverImageUrl": video.thumbnail_url if video else None,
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


async def _generate_recipe_json_with_fallbacks(
    prompt: str,
    api_key: str,
    http_client: httpx.AsyncClient,
    *,
    retry_delay_seconds: float = 2.0,
    max_retries_per_model: int = 2,
) -> tuple[dict[str, Any], str]:
    """Discovers active flash models and tries each with 2-retry backoff on 503/429/timeout."""
    clean_key = api_key.strip()
    if not clean_key:
        raise ValueError("Missing Gemini API key.")

    models = await discover_flash_models(clean_key, http_client)
    errors: list[str] = []

    body = {
        "contents": [{"role": "user", "parts": [{"text": prompt}]}],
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
        for attempt in range(max_retries_per_model + 1):
            try:
                response = await http_client.post(
                    url,
                    headers=headers,
                    json=body,
                    timeout=60.0,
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

            if status in (404, 400):
                errors.append(f"{model_id} HTTP {status}: {response.text[:160]}")
                break  # Switch immediately to next fallback model

            if status != 200:
                errors.append(f"{model_id} HTTP {status}: {response.text[:160]}")
                break

            try:
                envelope = response.json()
                parsed = _extract_and_validate_recipe_json(envelope, response.text, model_id)
                return parsed, model_id
            except RuntimeError as exc:
                errors.append(str(exc))
                break  # Try next fallback model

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
) -> tuple[dict[str, Any], str]:
    """Extracts a structured recipe from yt-dlp video metadata & captions."""
    if not video.has_usable_text():
        raise ValueError("No readable video caption, description, or subtitles to send to Gemini.")

    owns_client = http_client is None
    client = http_client or httpx.AsyncClient(timeout=60.0)
    try:
        parsed, model_used = await _generate_recipe_json_with_fallbacks(
            build_video_extraction_prompt(video),
            api_key,
            client,
            retry_delay_seconds=retry_delay_seconds,
        )
        return normalize_to_flutter_recipe(parsed, video), model_used
    finally:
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

"""Gemini API Structured Output client using the x-goog-api-key header.

Sends video metadata, description/caption, timestamped subtitle cues, and
optional audio/video media to Gemini 3.5 Flash-Lite to produce the exact Recipe JSON
schema consumed by the Flutter app.
"""

from __future__ import annotations

import base64
import json
import time
from typing import Any

import httpx

from extractor import ExtractedVideoData, format_mmss

GEMINI_GENERATE_URL = (
    "https://generativelanguage.googleapis.com/v1beta/models/"
    "gemini-3.5-flash-lite:generateContent"
)
GEMINI_UPLOAD_URL = (
    "https://generativelanguage.googleapis.com/upload/v1beta/files"
)
INLINE_MEDIA_LIMIT_BYTES = 12 * 1024 * 1024


def build_gemini_response_schema() -> dict[str, Any]:
    """Structured JSON schema enforcing every field needed by Flutter Recipe.fromJson."""
    return {
        "type": "OBJECT",
        "properties": {
            "title": {"type": "STRING"},
            "subtitle": {"type": "STRING"},
            "coverEmoji": {"type": "STRING"},
            "prepMinutes": {"type": "INTEGER"},
            "cookMinutes": {"type": "INTEGER"},
            "difficulty": {
                "type": "STRING",
                "enum": ["easy", "medium", "hard"],
            },
            "servings": {"type": "INTEGER"},
            "servingUnit": {"type": "STRING"},
            "categories": {
                "type": "ARRAY",
                "items": {"type": "STRING"},
            },
            "personalNotes": {"type": "STRING"},
            "ingredients": {
                "type": "ARRAY",
                "items": {
                    "type": "OBJECT",
                    "properties": {
                        "name": {"type": "STRING"},
                        "quantity": {"type": "NUMBER"},
                        "unit": {"type": "STRING"},
                        "grams": {"type": "NUMBER"},
                        "aisle": {"type": "STRING"},
                        "prepNote": {"type": "STRING"},
                        "substitutions": {
                            "type": "ARRAY",
                            "items": {
                                "type": "OBJECT",
                                "properties": {
                                    "name": {"type": "STRING"},
                                    "ratio": {"type": "STRING"},
                                    "note": {"type": "STRING"},
                                },
                                "required": ["name", "ratio", "note"],
                            },
                        },
                    },
                    "required": ["name", "quantity", "unit", "grams", "aisle"],
                },
            },
            "steps": {
                "type": "ARRAY",
                "items": {
                    "type": "OBJECT",
                    "properties": {
                        "stepNumber": {"type": "INTEGER"},
                        "title": {"type": "STRING"},
                        "instruction": {"type": "STRING"},
                        "chefTip": {"type": "STRING"},
                        "timestampStartSeconds": {"type": "INTEGER"},
                        "timestampEndSeconds": {"type": "INTEGER"},
                        "timestampCaption": {"type": "STRING"},
                        "visualCue": {"type": "STRING"},
                        "timers": {
                            "type": "ARRAY",
                            "items": {
                                "type": "OBJECT",
                                "properties": {
                                    "label": {"type": "STRING"},
                                    "durationSeconds": {"type": "INTEGER"},
                                    "triggerCue": {"type": "STRING"},
                                },
                                "required": ["label", "durationSeconds"],
                            },
                        },
                    },
                    "required": [
                        "stepNumber",
                        "title",
                        "instruction",
                        "timestampStartSeconds",
                        "timestampEndSeconds",
                    ],
                },
            },
        },
        "required": [
            "title",
            "subtitle",
            "prepMinutes",
            "cookMinutes",
            "difficulty",
            "servings",
            "categories",
            "ingredients",
            "steps",
        ],
    }


def build_extraction_prompt(video: ExtractedVideoData) -> str:
    chapters_text = ""
    if video.chapters:
        chapter_lines = [
            f"- [{format_mmss(ch['start_time'])}-{format_mmss(ch['end_time'])}] {ch['title']}"
            for ch in video.chapters
        ]
        chapters_text = "\nVideo Chapters:\n" + "\n".join(chapter_lines)

    subtitles_section = (
        video.timestamped_subtitles
        if video.timestamped_subtitles
        else "(No subtitle track available — listen carefully to the attached audio track and read the description.)"
    )

    description_section = (
        video.description[:3500]
        if video.description
        else "(No description provided.)"
    )

    duration_hint = (
        f"{video.duration_seconds} seconds ({format_mmss(video.duration_seconds)})"
        if video.duration_seconds > 0
        else "unknown"
    )

    return f"""You are an expert culinary AI assistant extracting an exact, cookable structured recipe from a social media cooking video.

Video Platform: {video.platform}
Video URL: {video.url}
Video Title: {video.title or '(derive from audio/description)'}
Creator: {video.creator}
Total Video Duration: {duration_hint}
{chapters_text}

Video Description / Caption:
\"\"\"
{description_section}
\"\"\"

Timestamped Subtitles / Transcript:
\"\"\"
{subtitles_section}
\"\"\"

Extraction Rules (follow strictly):
1. Combine spoken audio, subtitles, and description/caption to capture EVERY exact ingredient, measurement, and cooking technique mentioned.
2. Provide accurate numeric `quantity`, standard `unit` (cup, tbsp, tsp, lb, oz, g, cloves, eggs, etc.), and accurate culinary weight equivalent in `grams` for EVERY ingredient.
3. Assign grocery `aisle` from: Produce, Meat & Seafood, Dairy, Baking, Pantry, International, Spices.
4. Include 1-2 practical `substitutions` for key ingredients where helpful.
5. Auto-tag 2-4 concise `categories` (e.g., Quick Meals, Chicken, Baking, Desserts, Asian, Pasta, Seafood, High-Protein, Vegetarian, One-Pan).
6. Numbered `steps`:
   - Inside EVERY step's `instruction`, wrap exact ingredient quantities using this EXACT inline token format so the mobile app can bold, scale (0.5x/1x/2x), and convert cups to grams dynamically:
     `{{{{amt:<number>|<unit>|<grams>|<short ingredient name>}}}}`
     Example: `Whisk {{{{amt:2|tbsp|36|gochujang}}}} and {{{{amt:3|tbsp|63|honey}}}} until glossy.`
   - Map each step to accurate sequential `timestampStartSeconds` and `timestampEndSeconds` matching the audio/subtitles (keep all timestamps >= 0 and <= total video duration when known, with end > start).
   - Provide a concise `timestampCaption` and practical `visualCue` (what texture/color/doneness to look for).
   - Whenever a step includes waiting, resting, chilling, marinating, simmering, searing, boiling, frying, or baking durations, add an entry to `timers` with `label`, `durationSeconds`, and `triggerCue`.
"""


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
    video: ExtractedVideoData,
) -> dict[str, Any]:
    """Transforms Gemini's structured JSON output into the exact Flutter Recipe.fromJson map."""
    now_ms = int(time.time() * 1000)
    recipe_id = f"rec_{now_ms}"
    categories = [
        str(c).strip()
        for c in (gemini_data.get("categories") or ["Quick Meals"])
        if str(c).strip()
    ] or ["Imported"]

    # Normalize ingredients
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
        ingredients.append(
            {
                "id": f"{recipe_id}_ing_{idx}",
                "name": str(raw_ing.get("name", "Ingredient")).strip(),
                "quantity": float(qty_raw) if isinstance(qty_raw, (int, float)) else 1.0,
                "unit": str(raw_ing.get("unit", "")).strip(),
                "grams": float(grams_raw) if isinstance(grams_raw, (int, float)) and grams_raw > 0 else None,
                "aisle": str(raw_ing.get("aisle", "Pantry")).strip() or "Pantry",
                "prepNote": str(raw_ing.get("prepNote", "")).strip() or None,
                "substitutions": subs,
                "activeSubstitution": None,
            }
        )

    # Normalize steps, video timestamp clips, and timers
    max_duration = video.duration_seconds if video.duration_seconds > 0 else None
    steps: list[dict[str, Any]] = []
    for idx, raw_step in enumerate(gemini_data.get("steps") or []):
        if not isinstance(raw_step, dict):
            continue
        start_s = int(raw_step.get("timestampStartSeconds") or 0)
        end_s = int(raw_step.get("timestampEndSeconds") or (start_s + 10))
        start_s = max(0, start_s)
        if max_duration is not None:
            start_s = min(start_s, max(0, max_duration - 2))
            end_s = min(max(start_s + 2, end_s), max_duration)
        elif end_s <= start_s:
            end_s = start_s + 10

        timers: list[dict[str, Any]] = []
        for t_idx, raw_t in enumerate(raw_step.get("timers") or []):
            if not isinstance(raw_t, dict):
                continue
            dur = int(raw_t.get("durationSeconds") or 0)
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
                "timestamp": {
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
                },
                "timers": timers,
                "chefTip": str(raw_step.get("chefTip", "")).strip() or None,
            }
        )

    return {
        "id": recipe_id,
        "title": str(gemini_data.get("title") or video.title or "Imported Video Recipe").strip(),
        "subtitle": str(
            gemini_data.get("subtitle")
            or f"Extracted from {video.creator} via yt-dlp & Gemini AI."
        ).strip(),
        "coverImageUrl": video.thumbnail_url,
        "accentGradientColors": _palette_for_categories(categories),
        "coverEmoji": str(gemini_data.get("coverEmoji") or "🍳").strip(),
        "sourceType": video.platform,
        "sourceUrl": video.url,
        "sourceCreator": video.creator,
        "prepMinutes": max(1, int(gemini_data.get("prepMinutes") or 10)),
        "cookMinutes": max(1, int(gemini_data.get("cookMinutes") or 15)),
        "difficulty": str(gemini_data.get("difficulty") or "easy").lower(),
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


async def _upload_media_to_gemini_files(
    client: httpx.AsyncClient,
    api_key: str,
    media_bytes: bytes,
    mime_type: str,
) -> tuple[str, str]:
    """Uploads larger audio/video tracks via Gemini Files API using x-goog-api-key."""
    headers = {
        "x-goog-api-key": api_key,
        "X-Goog-Upload-Protocol": "multipart",
    }
    metadata = {"file": {"display_name": "mise_recipe_audio"}}
    files = {
        "metadata": (None, json.dumps(metadata), "application/json; charset=UTF-8"),
        "file": ("audio", media_bytes, mime_type),
    }
    resp = await client.post(GEMINI_UPLOAD_URL, headers=headers, files=files, timeout=60.0)
    resp.raise_for_status()
    payload = resp.json()
    file_obj = payload.get("file") or payload
    return str(file_obj["uri"]), str(file_obj.get("name", ""))


def _strip_json_code_fences(text: str) -> str:
    cleaned = text.strip()
    if cleaned.startswith("```"):
        lines = cleaned.splitlines()
        if lines and lines[0].startswith("```"):
            lines = lines[1:]
        if lines and lines[-1].strip() == "```":
            lines = lines[:-1]
        cleaned = "\n".join(lines).strip()
    return cleaned


def _format_empty_payload_diagnostic(
    envelope: dict[str, Any],
    raw_body: str,
    video: ExtractedVideoData,
    reason: str,
) -> str:
    candidates = envelope.get("candidates") or []
    first = candidates[0] if candidates and isinstance(candidates[0], dict) else {}
    finish_reason = first.get("finishReason") or "UNKNOWN"
    prompt_feedback = envelope.get("promptFeedback") or {}
    block_reason = prompt_feedback.get("blockReason")

    details = [f"finishReason={finish_reason}"]
    if block_reason:
        details.append(f"blockReason={block_reason}")

    ytdlp_bits = [
        f"audio={'yes' if video.audio_bytes else 'no'}",
        f"subtitles={'yes' if video.timestamped_subtitles else 'no'}",
    ]
    if video.warnings:
        ytdlp_bits.append(f"warnings={'; '.join(video.warnings[:2])}")
    details.append(f"yt-dlp({', '.join(ytdlp_bits)})")

    snippet = raw_body.strip().replace("\n", " ")[:400]
    if snippet:
        details.append(f"body={snippet}")

    return f"{reason} [{' | '.join(details)}]"


def _extract_non_thought_json_text(
    envelope: dict[str, Any],
    raw_body: str,
    video: ExtractedVideoData,
) -> str:
    """Extracts concatenated non-thought text parts from candidates[0].content.parts."""
    candidates = envelope.get("candidates") or []
    if not candidates or not isinstance(candidates[0], dict):
        raise RuntimeError(
            _format_empty_payload_diagnostic(
                envelope,
                raw_body,
                video,
                "Gemini API returned no recipe candidates.",
            )
        )

    res_parts = (candidates[0].get("content") or {}).get("parts") or []
    non_thought_chunks: list[str] = []
    for part in res_parts:
        if not isinstance(part, dict):
            continue
        if part.get("thought") is True:
            continue
        text_val = part.get("text")
        if isinstance(text_val, str) and text_val.strip():
            non_thought_chunks.append(text_val)

    raw_json_text = _strip_json_code_fences("".join(non_thought_chunks))
    if not raw_json_text:
        raise RuntimeError(
            _format_empty_payload_diagnostic(
                envelope,
                raw_body,
                video,
                "Gemini API returned an empty recipe payload.",
            )
        )
    return raw_json_text


async def extract_recipe_with_gemini(
    video: ExtractedVideoData,
    api_key: str,
    http_client: httpx.AsyncClient | None = None,
) -> dict[str, Any]:
    """Calls Gemini 3.5 Flash-Lite Structured Output using x-goog-api-key header."""
    clean_key = api_key.strip()
    if not clean_key:
        raise ValueError("Missing Gemini API key.")

    owns_client = http_client is None
    client = http_client or httpx.AsyncClient(timeout=90.0)
    uploaded_file_name = ""

    try:
        parts: list[dict[str, Any]] = [
            {"text": build_extraction_prompt(video)},
        ]

        # Attach downloaded audio/video track so Gemini can hear spoken instructions
        if video.audio_bytes and video.audio_mime_type:
            if len(video.audio_bytes) <= INLINE_MEDIA_LIMIT_BYTES:
                b64 = base64.b64encode(video.audio_bytes).decode("ascii")
                parts.append(
                    {
                        "inline_data": {
                            "mime_type": video.audio_mime_type,
                            "data": b64,
                        }
                    }
                )
            else:
                file_uri, uploaded_file_name = await _upload_media_to_gemini_files(
                    client, clean_key, video.audio_bytes, video.audio_mime_type
                )
                parts.append(
                    {
                        "file_data": {
                            "mime_type": video.audio_mime_type,
                            "file_uri": file_uri,
                        }
                    }
                )

        def build_body(include_thinking_config: bool) -> dict[str, Any]:
            gen_config: dict[str, Any] = {
                "temperature": 0.2,
                "maxOutputTokens": 8192,
                "responseMimeType": "application/json",
                "responseSchema": build_gemini_response_schema(),
            }
            if include_thinking_config:
                gen_config["thinkingConfig"] = {"thinkingBudget": 0}
            return {
                "contents": [{"role": "user", "parts": parts}],
                "generationConfig": gen_config,
            }

        req_headers = {
            "Content-Type": "application/json",
            "x-goog-api-key": clean_key,
        }

        response = await client.post(
            GEMINI_GENERATE_URL,
            headers=req_headers,
            json=build_body(include_thinking_config=True),
            timeout=90.0,
        )

        # Graceful fallback if a model/endpoint rejects thinkingConfig
        if response.status_code == 400 and (
            "thinkingconfig" in response.text.lower()
            or "thinkingbudget" in response.text.lower()
        ):
            response = await client.post(
                GEMINI_GENERATE_URL,
                headers=req_headers,
                json=build_body(include_thinking_config=False),
                timeout=90.0,
            )

        if response.status_code != 200:
            detail = response.text[:400]
            raise RuntimeError(
                f"Gemini API returned HTTP {response.status_code}: {detail}"
            )

        envelope = response.json()
        raw_json_text = _extract_non_thought_json_text(envelope, response.text, video)

        try:
            parsed = json.loads(raw_json_text)
        except json.JSONDecodeError as exc:
            raise RuntimeError(
                _format_empty_payload_diagnostic(
                    envelope,
                    response.text,
                    video,
                    f"Gemini API returned invalid JSON ({exc}).",
                )
            ) from exc

        return normalize_to_flutter_recipe(parsed, video)
    finally:
        # Clean up uploaded Gemini file if Files API was used
        if uploaded_file_name:
            try:
                await client.delete(
                    f"https://generativelanguage.googleapis.com/v1beta/{uploaded_file_name}",
                    headers={"x-goog-api-key": clean_key},
                    timeout=10.0,
                )
            except Exception:  # noqa: BLE001
                pass
        if owns_client:
            await client.aclose()

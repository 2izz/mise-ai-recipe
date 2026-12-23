r"""Live end-to-end verification script for Gemini model discovery, text extraction,
and real YouTube recipe link extraction via yt-dlp + Gemini API.

Usage:
  set GEMINI_API_KEY=...
  backend\.venv\Scripts\python.exe backend\verify_live.py
"""

from __future__ import annotations

import asyncio
import os
import sys

import httpx

from extractor import extract_video_data
from gemini_client import (
    discover_flash_models,
    extract_recipe_from_text_with_gemini,
    extract_recipe_with_gemini,
)

SAMPLE_TEXT = """
15-Minute Garlic Butter Shrimp Pasta (serves 2)
Ingredients:
- 8 oz linguine
- 1 lb large shrimp, peeled
- 3 tbsp unsalted butter
- 4 cloves garlic, minced
- 1/2 cup grated parmesan
- 2 tbsp lemon juice
Steps:
1. Boil linguine for 9 minutes until al dente.
2. Sear shrimp in butter with minced garlic for 3 minutes until pink.
3. Toss pasta with shrimp, parmesan, and lemon juice.
"""

# Public YouTube cooking recipe video with rich description/captions (Babish / popular recipe)
DEFAULT_YOUTUBE_URL = "https://www.youtube.com/watch?v=bJUiWdM__Qw"


async def main() -> int:
    api_key = os.getenv("GEMINI_API_KEY", "").strip()
    if not api_key:
        print("ERROR: GEMINI_API_KEY environment variable is not set.", file=sys.stderr)
        return 2

    yt_url = os.getenv("TEST_YOUTUBE_URL", DEFAULT_YOUTUBE_URL).strip()

    async with httpx.AsyncClient(timeout=60.0) as client:
        models = await discover_flash_models(api_key, client, force_refresh=True)
        print(f"[1/3] Discovered active flash models ({len(models)}): {models}")

        print("[2/3] Testing live Gemini extraction on sample recipe text...")
        text_recipe, text_model = await extract_recipe_from_text_with_gemini(
            SAMPLE_TEXT, api_key, http_client=client
        )
        print(
            f"  PASS (HTTP 200 via {text_model}): "
            f"title={text_recipe['title']!r}, "
            f"ingredients={len(text_recipe['ingredients'])}, "
            f"steps={len(text_recipe['steps'])}"
        )

        print(f"[3/3] Testing live yt-dlp + Gemini extraction on YouTube URL: {yt_url}")
        video_data = await asyncio.to_thread(extract_video_data, yt_url)
        print(
            f"  yt-dlp extracted: title={video_data.title!r}, "
            f"desc_len={len(video_data.description)}, "
            f"subs_len={len(video_data.timestamped_subtitles)}"
        )
        yt_recipe, yt_model = await extract_recipe_with_gemini(
            video_data, api_key, http_client=client
        )
        print(
            f"  PASS (HTTP 200 via {yt_model}): "
            f"title={yt_recipe['title']!r}, "
            f"ingredients={len(yt_recipe['ingredients'])}, "
            f"steps={len(yt_recipe['steps'])}"
        )

    print("ALL LIVE CHECKS PASSED!")
    return 0


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))

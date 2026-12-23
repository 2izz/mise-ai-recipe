"""Unit and API tests for the Mise AI FastAPI yt-dlp + Gemini backend."""

from __future__ import annotations

import json
from typing import Any
from unittest.mock import patch

import httpx
import pytest
from fastapi.testclient import TestClient

import main as backend_main
from extractor import (
    ExtractedVideoData,
    VideoBlockedError,
    detect_platform,
    parse_subtitles_to_timestamped_lines,
)
from gemini_client import (
    clear_model_cache,
    extract_recipe_from_text_with_gemini,
    extract_recipe_with_gemini,
)


@pytest.fixture(autouse=True)
def _reset_cache() -> None:
    clear_model_cache()


def test_detect_platform_and_vtt_subtitle_parser() -> None:
    assert detect_platform("https://www.tiktok.com/@chef/video/12345") == "tiktok"
    assert detect_platform("https://youtube.com/shorts/abc123") == "youtube"
    assert detect_platform("https://www.instagram.com/reel/XYZ/") == "instagram"

    sample_vtt = """WEBVTT

00:00:02.000 --> 00:00:06.500
<c>Melt 2 tablespoons of butter</c>

00:00:06.500 --> 00:00:11.000
Melt 2 tablespoons of butter

00:00:11.200 --> 00:00:18.000
Simmer garlic and cream for 3 minutes
"""
    parsed = parse_subtitles_to_timestamped_lines(sample_vtt)
    lines = parsed.splitlines()
    assert len(lines) == 2
    assert lines[0] == "[0:02-0:11] Melt 2 tablespoons of butter"
    assert lines[1] == "[0:11-0:18] Simmer garlic and cream for 3 minutes"


def test_health_endpoint() -> None:
    client = TestClient(backend_main.app)
    res = client.get("/health")
    assert res.status_code == 200
    body = res.json()
    assert body["status"] == "ok"
    assert body["service"] == "mise-ai-video-extractor"
    assert "yt_dlp_version" in body


def test_extract_video_validation_and_blocked_422(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.delenv("GEMINI_API_KEY", raising=False)
    client = TestClient(backend_main.app)

    bad_url = client.post("/extract-video", json={"url": "not-a-valid-url", "api_key": "abc"})
    assert bad_url.status_code == 400

    missing_key = client.post(
        "/extract-video",
        json={"url": "https://www.tiktok.com/@chef/video/999", "api_key": ""},
    )
    assert missing_key.status_code == 400
    assert "Gemini API key" in missing_key.json()["detail"]

    # Cloud-IP block must return 422 and advise Text Import (never send blank text to Gemini)
    with patch.object(
        backend_main,
        "extract_video_data",
        side_effect=VideoBlockedError(
            "TikTok blocked server access from the cloud IP. Please paste into Text Import."
        ),
    ):
        blocked = client.post(
            "/extract-video",
            json={"url": "https://www.tiktok.com/@chef/video/999", "api_key": "KEY"},
        )
    assert blocked.status_code == 422
    assert "Text Import" in blocked.json()["detail"]


@pytest.mark.anyio
async def test_auto_discovery_retries_503_and_falls_back_to_next_flash_model() -> None:
    called_urls: list[str] = []
    captured_gen_configs: list[dict[str, Any]] = []

    sample_recipe = {
        "title": "5-Minute Garlic Chili Udon",
        "subtitle": "Chewy udon tossed in sizzling garlic chili oil.",
        "coverEmoji": "🍜",
        "prepMinutes": 4,
        "cookMinutes": 6,
        "difficulty": "easy",
        "servings": 2,
        "servingUnit": "bowls",
        "categories": ["Quick Meals", "Asian"],
        "ingredients": [
            {"name": "Fresh udon noodles", "quantity": 2, "unit": "packs", "grams": 400, "aisle": "International"}
        ],
        "steps": [
            {
                "stepNumber": 1,
                "title": "Boil Udon",
                "instruction": "Boil {{amt:2|packs|400|fresh udon}} for 2 minutes.",
                "timestampStartSeconds": 2,
                "timestampEndSeconds": 18,
                "timers": [{"label": "Boil Udon", "durationSeconds": 120}],
            }
        ],
    }

    def handler(request: httpx.Request) -> httpx.Response:
        url_str = str(request.url)
        called_urls.append(url_str)

        if "/v1beta/models?" in url_str or url_str.endswith("/v1beta/models"):
            return httpx.Response(
                200,
                json={
                    "models": [
                        {
                            "name": "models/gemini-3.5-flash-lite",
                            "supportedGenerationMethods": ["generateContent"],
                        },
                        {
                            "name": "models/gemini-2.5-flash",
                            "supportedGenerationMethods": ["generateContent"],
                        },
                        {
                            "name": "models/gemini-2.5-flash-image",
                            "supportedGenerationMethods": ["generateContent"],
                        },
                    ]
                },
            )

        body = json.loads(request.content.decode("utf-8"))
        captured_gen_configs.append(body["generationConfig"])

        # First model fails with 503 UNAVAILABLE on all 3 attempts (initial + 2 retries)
        if "gemini-3.5-flash-lite:generateContent" in url_str:
            return httpx.Response(503, json={"error": {"message": "Model overloaded"}})

        # Fallback model succeeds with a thought part + fenced JSON
        if "gemini-2.5-flash:generateContent" in url_str:
            assert request.headers.get("x-goog-api-key") == "TEST_KEY"
            return httpx.Response(
                200,
                json={
                    "candidates": [
                        {
                            "finishReason": "STOP",
                            "content": {
                                "parts": [
                                    {"thought": True, "text": "Thinking about udon..."},
                                    {"text": f"```json\n{json.dumps(sample_recipe)}\n```"},
                                ]
                            },
                        }
                    ]
                },
            )

        return httpx.Response(404, text="not found")

    transport = httpx.MockTransport(handler)
    async with httpx.AsyncClient(transport=transport) as mock_http:
        video = ExtractedVideoData(
            url="https://www.youtube.com/watch?v=demo123",
            platform="youtube",
            title="Garlic Chili Udon",
            creator="Chef Demo",
            description="Quick 5 minute garlic chili udon with 2 packs udon noodles",
            thumbnail_url="https://example.com/udon.jpg",
            duration_seconds=45,
            timestamped_subtitles="[0:02-0:18] Boil udon for 2 minutes",
        )
        recipe, model_used = await extract_recipe_with_gemini(
            video,
            api_key="TEST_KEY",
            http_client=mock_http,
            retry_delay_seconds=0,
        )

    # 3 attempts on gemini-3.5-flash-lite (initial + 2 retries), then fallback to gemini-2.5-flash
    lite_calls = [u for u in called_urls if "gemini-3.5-flash-lite:generateContent" in u]
    assert len(lite_calls) == 3
    assert model_used == "gemini-2.5-flash"
    assert recipe["title"] == "5-Minute Garlic Chili Udon"
    assert recipe["ingredients"][0]["grams"] == 400.0

    # Verify clean generationConfig (NO thinkingConfig, NO responseSchema)
    for cfg in captured_gen_configs:
        assert cfg["maxOutputTokens"] == 4096
        assert cfg["responseMimeType"] == "application/json"
        assert "thinkingConfig" not in cfg
        assert "responseSchema" not in cfg


@pytest.mark.anyio
async def test_rejects_incomplete_or_empty_payload_with_diagnostics() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        if "/v1beta/models?" in str(request.url):
            return httpx.Response(
                200,
                json={
                    "models": [
                        {
                            "name": "models/gemini-3.5-flash-lite",
                            "supportedGenerationMethods": ["generateContent"],
                        }
                    ]
                },
            )
        return httpx.Response(
            200,
            json={
                "candidates": [
                    {
                        "finishReason": "MAX_TOKENS",
                        "content": {"parts": [{"thought": True, "text": "only thoughts"}]},
                    }
                ]
            },
        )

    transport = httpx.MockTransport(handler)
    async with httpx.AsyncClient(transport=transport) as mock_http:
        with pytest.raises(RuntimeError) as exc_info:
            await extract_recipe_from_text_with_gemini(
                "Pasta with butter and garlic",
                api_key="TEST_KEY",
                http_client=mock_http,
                retry_delay_seconds=0,
            )

    msg = str(exc_info.value)
    assert "empty recipe payload" in msg
    assert "finishReason=MAX_TOKENS" in msg


def test_extract_video_endpoint_end_to_end() -> None:
    fake_video = ExtractedVideoData(
        url="https://www.youtube.com/shorts/demo123",
        platform="youtube",
        title="Crispy Smash Potatoes",
        creator="Chef Demo",
        description="Crispy potatoes in 20 mins with olive oil and rosemary",
        thumbnail_url="https://example.com/potato.jpg",
        duration_seconds=55,
        timestamped_subtitles="[0:00-0:15] Boil baby potatoes",
    )
    fake_recipe = {
        "id": "rec_test_1",
        "title": "Crispy Smash Potatoes",
        "subtitle": "Golden smashed baby potatoes",
        "coverImageUrl": "https://example.com/potato.jpg",
        "accentGradientColors": [0xFFFF6B6B, 0xFFB83B3B],
        "coverEmoji": "🥔",
        "sourceType": "youtube",
        "sourceUrl": "https://www.youtube.com/shorts/demo123",
        "sourceCreator": "Chef Demo",
        "prepMinutes": 10,
        "cookMinutes": 20,
        "difficulty": "easy",
        "servings": 4,
        "servingUnit": "servings",
        "categories": ["Quick Meals", "Vegetarian"],
        "ingredients": [],
        "steps": [],
        "personalNotes": "",
        "rating": None,
        "cookLogs": [],
        "createdAt": "2026-12-22T00:00:00Z",
        "isFavorite": False,
    }

    with (
        patch.object(backend_main, "extract_video_data", return_value=fake_video),
        patch.object(
            backend_main,
            "extract_recipe_with_gemini",
            return_value=(fake_recipe, "gemini-2.5-flash"),
        ),
    ):
        client = TestClient(backend_main.app)
        res = client.post(
            "/extract-video",
            json={
                "url": "https://www.youtube.com/shorts/demo123",
                "api_key": "MY_TEST_KEY",
            },
        )

    assert res.status_code == 200
    body = res.json()
    assert body["recipe"]["title"] == "Crispy Smash Potatoes"
    assert body["metadata"]["platform"] == "youtube"
    assert body["metadata"]["modelUsed"] == "gemini-2.5-flash"
    assert body["metadata"]["hasSubtitles"] is True
    assert body["metadata"]["hasDescription"] is True

"""Unit and API tests for the Mise AI FastAPI yt-dlp + Gemini backend."""

from __future__ import annotations

import json
from typing import Any
from unittest.mock import patch

import httpx
import pytest
from fastapi.testclient import TestClient

import main as backend_main
from extractor import ExtractedVideoData, detect_platform, parse_subtitles_to_timestamped_lines
from gemini_client import extract_recipe_with_gemini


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


def test_extract_video_validation_errors(monkeypatch: pytest.MonkeyPatch) -> None:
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


@pytest.mark.anyio
async def test_gemini_client_uses_x_goog_api_key_and_attaches_audio() -> None:
    captured_headers: dict[str, str] = {}
    captured_body: dict[str, Any] = {}

    sample_gemini_recipe = {
        "title": "5-Minute Garlic Chili Udon",
        "subtitle": "Chewy udon tossed in sizzling garlic chili oil.",
        "coverEmoji": "🍜",
        "prepMinutes": 4,
        "cookMinutes": 6,
        "difficulty": "easy",
        "servings": 2,
        "servingUnit": "bowls",
        "categories": ["Quick Meals", "Asian", "Noodles"],
        "ingredients": [
            {
                "name": "Fresh udon noodles",
                "quantity": 2,
                "unit": "packs",
                "grams": 400,
                "aisle": "International",
                "substitutions": [
                    {"name": "Ramen noodles", "ratio": "1:1", "note": "Boil 2 min less."}
                ],
            }
        ],
        "steps": [
            {
                "stepNumber": 1,
                "title": "Blanch Udon Noodles",
                "instruction": "Boil {{amt:2|packs|400|fresh udon noodles}} for 2 minutes.",
                "timestampStartSeconds": 2,
                "timestampEndSeconds": 18,
                "timestampCaption": "Loosening udon in boiling water",
                "visualCue": "Strands separate cleanly without breaking.",
                "timers": [
                    {"label": "Boil Udon", "durationSeconds": 120, "triggerCue": "2 minutes"}
                ],
            }
        ],
    }

    def handler(request: httpx.Request) -> httpx.Response:
        captured_headers.update(dict(request.headers))
        captured_body.update(json.loads(request.content.decode("utf-8")))
        return httpx.Response(
            200,
            json={
                "candidates": [
                    {
                        "content": {
                            "parts": [{"text": json.dumps(sample_gemini_recipe)}]
                        }
                    }
                ]
            },
        )

    transport = httpx.MockTransport(handler)
    async with httpx.AsyncClient(transport=transport) as mock_http:
        video = ExtractedVideoData(
            url="https://www.tiktok.com/@chef/video/123456",
            platform="tiktok",
            title="Garlic Chili Udon",
            creator="@chef",
            description="Quick udon recipe!",
            thumbnail_url="https://example.com/udon.jpg",
            duration_seconds=45,
            timestamped_subtitles="[0:02-0:18] Boil udon for 2 minutes",
            audio_bytes=b"FAKE_M4A_AUDIO_BYTES",
            audio_mime_type="audio/mp4",
        )
        recipe = await extract_recipe_with_gemini(
            video,
            api_key="TEST_SECRET_KEY",
            http_client=mock_http,
        )

    # Assert exact x-goog-api-key header (and not in query string)
    assert captured_headers.get("x-goog-api-key") == "TEST_SECRET_KEY"
    # Assert audio inline_data was included alongside text prompt
    parts = captured_body["contents"][0]["parts"]
    assert len(parts) == 2
    assert parts[1]["inline_data"]["mime_type"] == "audio/mp4"

    # Assert Flutter Recipe.fromJson schema compliance
    assert recipe["title"] == "5-Minute Garlic Chili Udon"
    assert recipe["coverImageUrl"] == "https://example.com/udon.jpg"
    assert recipe["sourceType"] == "tiktok"
    assert recipe["ingredients"][0]["grams"] == 400.0
    assert recipe["steps"][0]["timestamp"]["startSeconds"] == 2
    assert recipe["steps"][0]["timestamp"]["endSeconds"] == 18
    assert recipe["steps"][0]["timers"][0]["durationSeconds"] == 120


def test_extract_video_endpoint_end_to_end() -> None:
    fake_video = ExtractedVideoData(
        url="https://www.youtube.com/shorts/demo123",
        platform="youtube",
        title="Crispy Smash Potatoes",
        creator="Chef Demo",
        description="Crispy potatoes in 20 mins",
        thumbnail_url="https://example.com/potato.jpg",
        duration_seconds=55,
        timestamped_subtitles="[0:00-0:15] Boil baby potatoes",
        audio_bytes=b"AUDIO",
        audio_mime_type="audio/mp4",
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
        patch.object(backend_main, "extract_recipe_with_gemini", return_value=fake_recipe),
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
    assert body["metadata"]["hasAudio"] is True
    assert body["metadata"]["hasSubtitles"] is True


@pytest.mark.anyio
async def test_gemini_client_skips_thought_parts_and_uses_valid_config() -> None:
    captured_body: dict[str, Any] = {}
    sample_recipe = {
        "title": "Matcha Pancake Stack",
        "subtitle": "Fluffy café soufflé pancakes.",
        "coverEmoji": "🥞",
        "prepMinutes": 10,
        "cookMinutes": 10,
        "difficulty": "medium",
        "servings": 2,
        "servingUnit": "stacks",
        "categories": ["Baking", "Desserts"],
        "ingredients": [
            {"name": "Cake flour", "quantity": 0.5, "unit": "cup", "grams": 60, "aisle": "Baking"}
        ],
        "steps": [
            {
                "stepNumber": 1,
                "title": "Fold Batter",
                "instruction": "Fold {{amt:0.5|cup|60|cake flour}} gently.",
                "timestampStartSeconds": 0,
                "timestampEndSeconds": 12,
                "timers": [],
            }
        ],
    }

    def handler(request: httpx.Request) -> httpx.Response:
        captured_body.update(json.loads(request.content.decode("utf-8")))
        return httpx.Response(
            200,
            json={
                "candidates": [
                    {
                        "finishReason": "STOP",
                        "content": {
                            "parts": [
                                {"thought": True, "text": "Let me analyze the video recipe carefully..."},
                                {"text": json.dumps(sample_recipe)},
                            ]
                        },
                    }
                ]
            },
        )

    transport = httpx.MockTransport(handler)
    async with httpx.AsyncClient(transport=transport) as mock_http:
        video = ExtractedVideoData(
            url="https://www.tiktok.com/@cafe/video/777",
            platform="tiktok",
            title="Matcha Pancakes",
            creator="@cafe",
        )
        recipe = await extract_recipe_with_gemini(video, api_key="KEY", http_client=mock_http)

    gen_cfg = captured_body["generationConfig"]
    assert gen_cfg["maxOutputTokens"] == 4096
    assert "thinkingConfig" not in gen_cfg
    assert recipe["title"] == "Matcha Pancake Stack"

    # Verify responseSchema strictly uses standard Gemini-supported keys only
    allowed_keys = {"type", "properties", "required", "items", "description"}

    def assert_valid_schema(node: dict[str, Any]) -> None:
        assert set(node.keys()).issubset(allowed_keys), f"Unexpected schema keys: {set(node.keys()) - allowed_keys}"
        if "properties" in node:
            for child in node["properties"].values():
                assert_valid_schema(child)
        if "items" in node:
            assert_valid_schema(node["items"])

    assert_valid_schema(gen_cfg["responseSchema"])


@pytest.mark.anyio
async def test_gemini_client_empty_payload_includes_finish_reason_and_ytdlp_context() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={
                "candidates": [
                    {
                        "finishReason": "MAX_TOKENS",
                        "content": {
                            "parts": [
                                {"thought": True, "text": "Thinking ran out of tokens..."},
                            ]
                        },
                    }
                ]
            },
        )

    transport = httpx.MockTransport(handler)
    async with httpx.AsyncClient(transport=transport) as mock_http:
        video = ExtractedVideoData(
            url="https://www.instagram.com/reel/ABC/",
            platform="instagram",
            warnings=["Audio download unavailable"],
        )
        with pytest.raises(RuntimeError) as exc_info:
            await extract_recipe_with_gemini(video, api_key="KEY", http_client=mock_http)

    msg = str(exc_info.value)
    assert "empty recipe payload" in msg
    assert "finishReason=MAX_TOKENS" in msg
    assert "Audio download unavailable" in msg

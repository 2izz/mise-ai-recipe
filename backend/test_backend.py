"""Unit and API tests for the Mise AI FastAPI yt-dlp + Gemini backend."""

from __future__ import annotations

import asyncio
import json
import subprocess
import time
from pathlib import Path
from typing import Any
from unittest.mock import patch

import httpx
import pytest
from fastapi.testclient import TestClient

import main as backend_main
from extractor import (
    LOCAL_UPLOAD_SCHEME,
    ExtractedVideoData,
    VideoBlockedError,
    detect_platform,
    extract_instagram_embed_fallback,
    extract_timestamped_frames_jpeg,
    extract_video_frame_jpeg,
    get_instagram_cookiefile_path,
    parse_instagram_embed_html,
    parse_subtitles_to_timestamped_lines,
    resolve_ffmpeg_exe,
    resolve_instagram_share_url,
)
from gemini_client import (
    clear_model_cache,
    detect_timers_in_text,
    extract_recipe_from_text_with_gemini,
    extract_recipe_with_gemini,
)
from push_service import PushNotificationService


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


def test_detect_timers_in_text_handles_ranges_and_single_durations() -> None:
    # Hyphenated minute range -> midpoint (10-12 min -> 11 min = 660s)
    bake = detect_timers_in_text("Bake at 185°C (365°F) for 10-12 minutes until golden.", "s1")
    assert len(bake) == 1
    assert bake[0]["durationSeconds"] == 660
    assert bake[0]["label"] == "Bake"

    # Mixed-unit range -> minimum (30 minutes - 1 hour -> 1800s)
    chill = detect_timers_in_text("Chill dough in fridge for 30 minutes - 1 hour before baking.", "s2")
    assert len(chill) == 1
    assert chill[0]["durationSeconds"] == 1800
    assert chill[0]["label"] == "Chill"

    # Single duration
    simmer = detect_timers_in_text("Simmer gently for 4 minutes.", "s3")
    assert len(simmer) == 1
    assert simmer[0]["durationSeconds"] == 240


def test_video_stream_endpoint_supports_http_range_206_and_200(tmp_path: Path) -> None:
    fake_mp4 = tmp_path / "cached_clip.mp4"
    payload = b"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    fake_mp4.write_bytes(payload)

    with patch.object(backend_main, "get_cached_video_path", return_value=fake_mp4):
        client = TestClient(backend_main.app)

        # Full 200 OK
        full = client.get("/video-stream", params={"url": "https://www.tiktok.com/@chef/video/1"})
        assert full.status_code == 200
        assert full.content == payload
        assert full.headers.get("accept-ranges") == "bytes"

        # Partial 206 Range request (required for iOS Safari <video> seeking)
        partial = client.get(
            "/video-stream",
            params={"url": "https://www.tiktok.com/@chef/video/1"},
            headers={"Range": "bytes=0-9"},
        )
        assert partial.status_code == 206
        assert partial.content == b"0123456789"
        assert partial.headers.get("content-range") == f"bytes 0-9/{len(payload)}"
        assert partial.headers.get("content-length") == "10"

        # Out-of-bounds range -> 416
        bad_range = client.get(
            "/video-stream",
            params={"url": "https://www.tiktok.com/@chef/video/1"},
            headers={"Range": "bytes=999-1200"},
        )
        assert bad_range.status_code == 416


@pytest.mark.anyio
async def test_gemini_attaches_inline_mp4_for_visual_timestamp_matching(tmp_path: Path) -> None:
    fake_mp4 = tmp_path / "short.mp4"
    fake_mp4.write_bytes(b"\x00\x00\x00\x18ftypmp42" + b"A" * 256)

    captured_parts: list[dict[str, Any]] = []
    sample_recipe = {
        "title": "Brown Butter Cookies",
        "subtitle": "Gooey bakery-style cookies",
        "coverEmoji": "🍪",
        "prepMinutes": 15,
        "cookMinutes": 12,
        "difficulty": "easy",
        "servings": 6,
        "servingUnit": "cookies",
        "categories": ["Baking", "Desserts"],
        "ingredients": [
            {"name": "Chocolate chips", "quantity": 1, "unit": "cup", "grams": 170, "aisle": "Baking"}
        ],
        "steps": [
            {
                "stepNumber": 1,
                "title": "Bake Cookies",
                "instruction": "Bake at 185°C (365°F) for 10-12 minutes until golden edges form.",
                "timestampStartSeconds": 24,
                "timestampEndSeconds": 35,
            }
        ],
    }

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
        body = json.loads(request.content.decode("utf-8"))
        captured_parts.extend(body["contents"][0]["parts"])
        return httpx.Response(
            200,
            json={
                "candidates": [
                    {
                        "finishReason": "STOP",
                        "content": {"parts": [{"text": json.dumps(sample_recipe)}]},
                    }
                ]
            },
        )

    transport = httpx.MockTransport(handler)
    async with httpx.AsyncClient(transport=transport) as mock_http:
        video = ExtractedVideoData(
            url="https://www.tiktok.com/@baker/video/777",
            platform="tiktok",
            title="Brown Butter Cookies",
            creator="@baker",
            description="Bake at 185C for 10-12 minutes. Makes 6 large cookies.",
            thumbnail_url="https://example.com/cookies.jpg",
            duration_seconds=42,
            video_file_path=fake_mp4,
        )
        recipe, model_used = await extract_recipe_with_gemini(
            video,
            api_key="TEST_KEY",
            http_client=mock_http,
            retry_delay_seconds=0,
        )

    assert model_used == "gemini-3.5-flash-lite"
    assert any(
        p.get("inline_data", {}).get("mime_type") == "video/mp4"
        for p in captured_parts
    )
    # Fallback regex auto-populated 660s timer for "10-12 minutes" even when Gemini omitted timers
    assert recipe["steps"][0]["timers"][0]["durationSeconds"] == 660
    assert recipe["steps"][0]["timerSeconds"] == 660


def _create_tiny_test_mp4(target: Path) -> Path:
    ffmpeg_exe = resolve_ffmpeg_exe()
    assert ffmpeg_exe is not None, "imageio-ffmpeg must provide a usable ffmpeg binary"
    proc = subprocess.run(
        [
            ffmpeg_exe,
            "-y",
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "color=c=orange:s=320x180:d=3",
            "-pix_fmt",
            "yuv420p",
            str(target),
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=True,
    )
    assert proc.returncode == 0
    return target


def test_video_frame_endpoint_extracts_real_jpeg_and_data_url(tmp_path: Path) -> None:
    real_mp4 = _create_tiny_test_mp4(tmp_path / "dish.mp4")

    # Direct extractor check
    jpeg = extract_video_frame_jpeg(real_mp4, 2.2)
    assert jpeg[:2] == b"\xff\xd8"
    assert len(jpeg) > 500

    with patch.object(backend_main, "get_cached_video_path", return_value=real_mp4):
        client = TestClient(backend_main.app)

        # Raw image/jpeg response
        res_jpeg = client.get(
            "/video-frame",
            params={"url": "https://www.tiktok.com/@chef/video/42", "t": 2.4},
        )
        assert res_jpeg.status_code == 200
        assert res_jpeg.headers["content-type"].startswith("image/jpeg")
        assert res_jpeg.content[:2] == b"\xff\xd8"

        # JSON base64 data_url response
        res_json = client.get(
            "/video-frame",
            params={
                "url": "https://www.tiktok.com/@chef/video/42",
                "t": 2.4,
                "format": "data_url",
            },
        )
        assert res_json.status_code == 200
        payload = res_json.json()
        assert payload["dataUrl"].startswith("data:image/jpeg;base64,")
        assert payload["timestampSeconds"] == 2.4
        assert payload["bytes"] > 500


@pytest.mark.anyio
async def test_auto_hero_thumbnail_extracts_finished_dish_frame_over_platform_url(
    tmp_path: Path,
) -> None:
    real_mp4 = _create_tiny_test_mp4(tmp_path / "finished_cookies.mp4")
    sample_recipe = {
        "title": "Bakery Cookies",
        "subtitle": "Golden finished cookies",
        "coverEmoji": "🍪",
        "heroThumbnailSeconds": 2.5,
        "prepMinutes": 10,
        "cookMinutes": 11,
        "difficulty": "easy",
        "servings": 6,
        "servingUnit": "cookies",
        "categories": ["Baking"],
        "ingredients": [
            {"name": "Butter", "quantity": 1, "unit": "cup", "grams": 227, "aisle": "Dairy"}
        ],
        "steps": [
            {
                "stepNumber": 1,
                "title": "Bake",
                "instruction": "Bake at 185°C (365°F) for 10-12 minutes.",
                "timestampStartSeconds": 1,
                "timestampEndSeconds": 3,
            }
        ],
    }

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
                        "finishReason": "STOP",
                        "content": {"parts": [{"text": json.dumps(sample_recipe)}]},
                    }
                ]
            },
        )

    transport = httpx.MockTransport(handler)
    async with httpx.AsyncClient(transport=transport) as mock_http:
        video = ExtractedVideoData(
            url="https://www.tiktok.com/@baker/video/999",
            platform="tiktok",
            title="Bakery Cookies",
            creator="@baker",
            description="Bake at 185C for 10-12 min",
            thumbnail_url="https://example.com/blurry_0_00_intro.jpg",
            duration_seconds=3,
            video_file_path=real_mp4,
        )
        recipe, _ = await extract_recipe_with_gemini(
            video,
            api_key="TEST_KEY",
            http_client=mock_http,
            retry_delay_seconds=0,
        )

    assert recipe["heroThumbnailSeconds"] == 2.5
    assert recipe["coverImageUrl"].startswith("data:image/jpeg;base64,")
    assert recipe["imageUrl"] == recipe["coverImageUrl"]
    assert "blurry_0_00_intro" not in recipe["coverImageUrl"]


def test_vapid_persistence_and_push_api_endpoints(tmp_path: Path) -> None:
    # VAPID keypair auto-generates and persists across service restarts
    svc1 = PushNotificationService(state_dir=tmp_path)
    svc2 = PushNotificationService(state_dir=tmp_path)
    assert len(svc1.public_key) >= 80
    assert svc1.public_key == svc2.public_key

    sample_sub = {
        "endpoint": "https://web.push.apple.com/test-endpoint-123",
        "keys": {
            "p256dh": "BEl62iUYgUivxIkv69yViEuiBIa-Ib9-SkvMeAtA3LFgDzkrxZJjSgSnfckjBJuBkr3qBUYIHBQFLXYp5Nksh8U",
            "auth": "tBHItJI5svbpez7KI4CCXg",
        },
    }

    sent_payloads: list[dict[str, Any]] = []

    def fake_send_sync(subscription: dict[str, Any], payload: dict[str, Any]) -> None:
        sent_payloads.append({"subscription": subscription, "payload": payload})

    with (
        patch.object(backend_main, "push_service", svc1),
        patch.object(svc1, "_send_push_sync", side_effect=fake_send_sync),
        TestClient(backend_main.app) as client,
    ):
        key_res = client.get("/push/vapid-public-key")
        assert key_res.status_code == 200
        assert key_res.json()["publicKey"] == svc1.public_key

        sub_res = client.post("/push/subscribe", json={"subscription": sample_sub})
        assert sub_res.status_code == 200
        assert sub_res.json()["status"] == "subscribed"

        test_res = client.post("/push/test", json={"label": "Bake Cookies"})
        assert test_res.status_code == 200
        assert len(sent_payloads) == 1
        assert sent_payloads[0]["payload"]["title"] == "Mise Timer Done!"
        assert "Bake Cookies is ready!" in sent_payloads[0]["payload"]["body"]

        # Schedule & cancel a future timer
        future_ms = int(time.time() * 1000) + 60_000
        sched_res = client.post(
            "/timers/schedule",
            json={
                "timerId": "bake_1",
                "label": "Bake Cookies",
                "endTimestampMs": future_ms,
                "subscription": sample_sub,
            },
        )
        assert sched_res.status_code == 200
        assert sched_res.json()["status"] == "scheduled"

        cancel_res = client.delete("/timers/bake_1")
        assert cancel_res.status_code == 200
        assert cancel_res.json()["status"] == "canceled"


@pytest.mark.anyio
async def test_scheduled_timer_fires_background_web_push(tmp_path: Path) -> None:
    svc = PushNotificationService(state_dir=tmp_path)
    delivered: list[dict[str, Any]] = []

    def fake_send_sync(subscription: dict[str, Any], payload: dict[str, Any]) -> None:
        delivered.append(payload)

    sample_sub = {
        "endpoint": "https://web.push.apple.com/test-timer-fire",
        "keys": {"p256dh": "abc123", "auth": "xyz789"},
    }

    with patch.object(svc, "_send_push_sync", side_effect=fake_send_sync):
        svc.schedule_timer(
            timer_id="quick_1",
            label="Brown Butter",
            end_timestamp_ms=int(time.time() * 1000) + 80,
            subscription=sample_sub,
        )
        await asyncio.sleep(0.25)

    assert len(delivered) == 1
    assert delivered[0]["title"] == "Mise Timer Done!"
    assert delivered[0]["body"] == "Brown Butter is ready!"


def test_resolve_instagram_share_url_and_cookies_env(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        url = str(request.url)
        if "/share/reel/ABC" in url:
            assert "Mobile" in request.headers.get("user-agent", "")
            return httpx.Response(
                302,
                headers={"Location": "https://www.instagram.com/reel/C8xYz9AbCdE/?igsh=123"},
            )
        if "/share/loginwall" in url:
            return httpx.Response(
                302,
                headers={
                    "Location": "https://www.instagram.com/accounts/login/?next=%2Fp%2FD9kLmNoPqR%2F"
                },
            )
        return httpx.Response(200, text="<html></html>")

    transport = httpx.MockTransport(handler)
    with httpx.Client(transport=transport, follow_redirects=True) as client:
        resolved = resolve_instagram_share_url(
            "https://www.instagram.com/share/reel/ABC",
            http_client=client,
        )
        assert resolved == "https://www.instagram.com/reel/C8xYz9AbCdE/"

        resolved_login = resolve_instagram_share_url(
            "https://www.instagram.com/share/loginwall",
            http_client=client,
        )
        assert resolved_login == "https://www.instagram.com/p/D9kLmNoPqR/"

    # INSTAGRAM_COOKIES env var -> temporary Netscape cookies.txt
    monkeypatch.setenv(
        "INSTAGRAM_COOKIES",
        ".instagram.com\tTRUE\t/\tTRUE\t1893456000\tsessionid\tTEST_SESSION",
    )
    cookie_path = get_instagram_cookiefile_path(cache_dir=tmp_path)
    assert cookie_path is not None
    assert cookie_path.is_file()
    cookie_text = cookie_path.read_text(encoding="utf-8")
    assert cookie_text.startswith("# Netscape HTTP Cookie File")
    assert "sessionid\tTEST_SESSION" in cookie_text


def test_instagram_embed_fallback_extracts_mp4_and_caption(tmp_path: Path) -> None:
    real_mp4 = _create_tiny_test_mp4(tmp_path / "reel_source.mp4")
    mp4_bytes = real_mp4.read_bytes()

    embed_html = r"""
    <html>
      <body>
        <span class="UsernameText">bakesbyclaire</span>
        <div class="Caption">
          <a class="CaptionUsername">bakesbyclaire</a>
          Matcha White Chocolate Cookies — 180g flour, 115g butter, bake 10-12 min!
        </div>
        <script>
          window.__data = {
            "video_url": "https:\/\/scontent.cdninstagram.com\/v\/cookies_reel.mp4?oh=123\u0026oe=456",
            "display_url": "https:\/\/scontent.cdninstagram.com\/v\/thumb.jpg"
          };
        </script>
      </body>
    </html>
    """

    parsed = parse_instagram_embed_html(embed_html)
    assert parsed["video_url"] == "https://scontent.cdninstagram.com/v/cookies_reel.mp4?oh=123&oe=456"
    assert "Matcha White Chocolate Cookies" in parsed["caption"]
    assert parsed["creator"] == "@bakesbyclaire"
    assert parsed["thumbnail_url"] == "https://scontent.cdninstagram.com/v/thumb.jpg"

    def handler(request: httpx.Request) -> httpx.Response:
        url = str(request.url)
        if "/embed/captioned/" in url:
            return httpx.Response(200, text=embed_html)
        if "cookies_reel.mp4" in url:
            return httpx.Response(200, content=mp4_bytes, headers={"content-type": "video/mp4"})
        return httpx.Response(404)

    transport = httpx.MockTransport(handler)
    cache_dir = tmp_path / "cache"
    with httpx.Client(transport=transport, follow_redirects=True) as client:
        extracted = extract_instagram_embed_fallback(
            "https://www.instagram.com/reel/C8xYz9AbCdE/",
            cache_dir=cache_dir,
            http_client=client,
            download_video=True,
        )

    assert extracted is not None
    assert extracted.platform == "instagram"
    assert extracted.creator == "@bakesbyclaire"
    assert extracted.video_file_path is not None
    assert extracted.video_file_path.is_file()
    assert extracted.video_file_path.stat().st_size == len(mp4_bytes)
    assert extracted.duration_seconds >= 2


def test_extract_video_file_upload_and_streaming_frames(tmp_path: Path) -> None:
    real_mp4 = _create_tiny_test_mp4(tmp_path / "screen_recording.mp4")
    mp4_bytes = real_mp4.read_bytes()

    # Verify 2-second timestamped frame extraction works on real MP4
    frames = extract_timestamped_frames_jpeg(real_mp4, interval_seconds=2.0)
    assert len(frames) >= 1
    assert frames[0][0] == 0
    assert frames[0][1][:2] == b"\xff\xd8"

    async def fake_gemini(
        video: ExtractedVideoData,
        api_key: str,
        *,
        include_timestamped_frames: bool = False,
    ) -> tuple[dict[str, Any], str]:
        assert include_timestamped_frames is True
        assert video.video_file_path is not None
        assert video.url.startswith(LOCAL_UPLOAD_SCHEME)
        return (
            {
                "id": "rec_upload_1",
                "title": "Uploaded Reel Cookies",
                "subtitle": "Extracted directly from screen recording",
                "coverImageUrl": "data:image/jpeg;base64,/9j/4AAQ",
                "accentGradientColors": [0xFF9C6644, 0xFF4A2511],
                "coverEmoji": "🍪",
                "sourceType": "webVideo",
                "sourceUrl": video.url,
                "sourceCreator": "Uploaded Video",
                "prepMinutes": 10,
                "cookMinutes": 11,
                "difficulty": "easy",
                "servings": 6,
                "servingUnit": "cookies",
                "categories": ["Baking"],
                "ingredients": [
                    {
                        "id": "ing_1",
                        "name": "All-purpose flour",
                        "quantity": 1.5,
                        "unit": "cups",
                        "grams": 180,
                        "aisle": "Baking",
                        "substitutions": [],
                    }
                ],
                "steps": [
                    {
                        "id": "step_1",
                        "stepNumber": 1,
                        "title": "Bake",
                        "instruction": "Bake at 185°C (365°F) for 10-12 minutes.",
                        "timestamp": {
                            "startSeconds": 0,
                            "endSeconds": 3,
                            "caption": "Baking cookies",
                            "visualCue": "Golden edges",
                        },
                        "timerSeconds": 660,
                        "timers": [
                            {"id": "t0", "label": "Bake", "durationSeconds": 660}
                        ],
                    }
                ],
                "personalNotes": "",
                "rating": None,
                "cookLogs": [],
                "createdAt": "2026-12-23T00:00:00Z",
                "isFavorite": False,
            },
            "gemini-3.5-flash-lite",
        )

    with patch.object(backend_main, "extract_recipe_with_gemini", side_effect=fake_gemini):
        client = TestClient(backend_main.app)
        res = client.post(
            "/extract-video-file",
            files={"file": ("reel_bake.mp4", mp4_bytes, "video/mp4")},
            data={"api_key": "TEST_KEY"},
        )

        assert res.status_code == 200
        body = res.json()
        assert body["recipe"]["title"] == "Uploaded Reel Cookies"
        cache_id = body["metadata"]["cacheId"]
        assert cache_id and cache_id.startswith("upload_")
        source_url = body["recipe"]["sourceUrl"]
        assert source_url == f"{LOCAL_UPLOAD_SCHEME}{cache_id}"

        # /video-stream works identically with HTTP 206 Range for uploaded cache ID
        stream_res = client.get(
            "/video-stream",
            params={"url": source_url},
            headers={"Range": "bytes=0-15"},
        )
        assert stream_res.status_code == 206
        assert len(stream_res.content) == 16

        # /video-frame works identically for uploaded cache ID
        frame_res = client.get(
            "/video-frame",
            params={"url": source_url, "t": 1.0, "format": "data_url"},
        )
        assert frame_res.status_code == 200
        assert frame_res.json()["dataUrl"].startswith("data:image/jpeg;base64,")

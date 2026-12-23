"""Web Push (VAPID) notification & background timer scheduling service for Mise AI.

- Auto-generates and persists a VAPID EC P-256 keypair on disk (or reads
  `VAPID_PUBLIC_KEY` and `VAPID_PRIVATE_KEY` env vars if provided).
- Stores browser PushSubscription objects and schedules background asyncio tasks
  that wake iOS Home Screen PWAs / desktop browsers when a cooking timer finishes.
"""

from __future__ import annotations

import asyncio
import base64
import json
import logging
import os
import tempfile
import time
from pathlib import Path
from typing import Any

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec
from pywebpush import WebPushException, webpush

logger = logging.getLogger("mise_ai.push")

DEFAULT_PUSH_STATE_DIR = Path(
    os.getenv("MISE_PUSH_DATA_DIR", str(Path(tempfile.gettempdir()) / "mise_ai_push_state"))
)


def _b64url_encode(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _generate_vapid_keypair() -> dict[str, str]:
    """Generates an EC P-256 VAPID keypair (uncompressed URL-safe base64 pubkey + PEM privkey)."""
    private_key = ec.generate_private_key(ec.SECP256R1())
    public_bytes = private_key.public_key().public_bytes(
        encoding=serialization.Encoding.X962,
        format=serialization.PublicFormat.UncompressedPoint,
    )
    private_pem = private_key.private_bytes(
        encoding=serialization.Encoding.PEM,
        format=serialization.PrivateFormat.PKCS8,
        encryption_algorithm=serialization.NoEncryption(),
    ).decode("ascii")
    return {
        "publicKey": _b64url_encode(public_bytes),
        "privateKey": private_pem,
        "subject": os.getenv("VAPID_SUBJECT", "mailto:mise-ai@example.com").strip()
        or "mailto:mise-ai@example.com",
    }


class PushNotificationService:
    def __init__(self, state_dir: Path | None = None) -> None:
        self.state_dir = state_dir or DEFAULT_PUSH_STATE_DIR
        self.state_dir.mkdir(parents=True, exist_ok=True)
        self.keys_path = self.state_dir / "vapid_keys.json"
        self.subs_path = self.state_dir / "subscriptions.json"

        self._vapid = self._load_or_create_vapid_keys()
        self._subscriptions: dict[str, dict[str, Any]] = self._load_subscriptions()
        self._scheduled_tasks: dict[str, asyncio.Task[None]] = {}
        self._scheduled_meta: dict[str, dict[str, Any]] = {}

    def _load_or_create_vapid_keys(self) -> dict[str, str]:
        env_pub = os.getenv("VAPID_PUBLIC_KEY", "").strip()
        env_priv = os.getenv("VAPID_PRIVATE_KEY", "").strip()
        env_sub = os.getenv("VAPID_SUBJECT", "mailto:mise-ai@example.com").strip()
        if env_pub and env_priv:
            # Allow newline-escaped PEM strings in environment variables
            normalized_priv = env_priv.replace("\\n", "\n")
            return {
                "publicKey": env_pub,
                "privateKey": normalized_priv,
                "subject": env_sub or "mailto:mise-ai@example.com",
            }

        if self.keys_path.exists():
            try:
                loaded = json.loads(self.keys_path.read_text(encoding="utf-8"))
                if loaded.get("publicKey") and loaded.get("privateKey"):
                    return {
                        "publicKey": str(loaded["publicKey"]),
                        "privateKey": str(loaded["privateKey"]),
                        "subject": str(loaded.get("subject") or "mailto:mise-ai@example.com"),
                    }
            except Exception as exc:  # noqa: BLE001
                logger.warning("Failed to read persisted VAPID keys, regenerating: %s", exc)

        generated = _generate_vapid_keypair()
        try:
            self.keys_path.write_text(json.dumps(generated, indent=2), encoding="utf-8")
        except Exception as exc:  # noqa: BLE001
            logger.warning("Could not persist VAPID keys to %s: %s", self.keys_path, exc)
        return generated

    def _load_subscriptions(self) -> dict[str, dict[str, Any]]:
        if not self.subs_path.exists():
            return {}
        try:
            raw = json.loads(self.subs_path.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                return {
                    str(k): v
                    for k, v in raw.items()
                    if isinstance(v, dict) and v.get("endpoint")
                }
        except Exception as exc:  # noqa: BLE001
            logger.warning("Failed to load saved push subscriptions: %s", exc)
        return {}

    def _persist_subscriptions(self) -> None:
        try:
            self.subs_path.write_text(
                json.dumps(self._subscriptions, indent=2),
                encoding="utf-8",
            )
        except Exception as exc:  # noqa: BLE001
            logger.warning("Failed to persist push subscriptions: %s", exc)

    @property
    def public_key(self) -> str:
        return self._vapid["publicKey"]

    @property
    def subscription_count(self) -> int:
        return len(self._subscriptions)

    @property
    def active_timer_ids(self) -> list[str]:
        return list(self._scheduled_tasks.keys())

    def save_subscription(self, subscription: dict[str, Any]) -> dict[str, Any]:
        endpoint = str(subscription.get("endpoint") or "").strip()
        keys = subscription.get("keys")
        if not endpoint or not isinstance(keys, dict) or not keys.get("p256dh") or not keys.get("auth"):
            raise ValueError("Invalid PushSubscription: 'endpoint', 'keys.p256dh', and 'keys.auth' are required.")

        clean_sub = {
            "endpoint": endpoint,
            "expirationTime": subscription.get("expirationTime"),
            "keys": {
                "p256dh": str(keys["p256dh"]).strip(),
                "auth": str(keys["auth"]).strip(),
            },
        }
        self._subscriptions[endpoint] = clean_sub
        self._persist_subscriptions()
        return clean_sub

    def get_latest_subscription(self) -> dict[str, Any] | None:
        if not self._subscriptions:
            return None
        # Return most recently inserted subscription
        return list(self._subscriptions.values())[-1]

    def _send_push_sync(self, subscription: dict[str, Any], payload: dict[str, Any]) -> None:
        webpush(
            subscription_info=subscription,
            data=json.dumps(payload),
            vapid_private_key=self._vapid["privateKey"],
            vapid_claims={"sub": self._vapid["subject"]},
            ttl=120,
        )

    async def send_notification(
        self,
        subscription: dict[str, Any],
        *,
        title: str,
        body: str,
        tag: str = "mise-timer",
        url: str = "/",
    ) -> None:
        payload = {
            "title": title,
            "body": body,
            "tag": tag,
            "url": url,
            "vibrate": [300, 100, 300, 100, 300],
            "requireInteraction": True,
        }
        try:
            await asyncio.to_thread(self._send_push_sync, subscription, payload)
        except WebPushException as exc:
            status = getattr(getattr(exc, "response", None), "status_code", None)
            endpoint = str(subscription.get("endpoint") or "")
            if status in (404, 410) and endpoint in self._subscriptions:
                self._subscriptions.pop(endpoint, None)
                self._persist_subscriptions()
            raise RuntimeError(f"Web Push delivery failed (HTTP {status or 'unknown'}): {exc}") from exc

    def schedule_timer(
        self,
        *,
        timer_id: str,
        label: str,
        end_timestamp_ms: int,
        subscription: dict[str, Any] | None = None,
    ) -> float:
        """Schedules an asyncio background task to fire a Web Push at `end_timestamp_ms`."""
        clean_id = timer_id.strip()
        if not clean_id:
            raise ValueError("timerId is required.")

        target_sub: dict[str, Any] | None = None
        if subscription:
            target_sub = self.save_subscription(subscription)
        else:
            target_sub = self.get_latest_subscription()

        if target_sub is None:
            raise ValueError("No PushSubscription registered. Enable Background Timer Alerts first.")

        # Cancel any prior scheduled task for the same timerId (e.g., after +1m or resume)
        self.cancel_timer(clean_id)

        now_ms = int(time.time() * 1000)
        delay_seconds = max(0.0, (int(end_timestamp_ms) - now_ms) / 1000.0)
        clean_label = label.strip() or "Cooking Timer"

        async def _runner() -> None:
            try:
                if delay_seconds > 0:
                    await asyncio.sleep(delay_seconds)
                await self.send_notification(
                    target_sub,
                    title="Mise Timer Done!",
                    body=f"{clean_label} is ready!",
                    tag=f"mise-timer-{clean_id}",
                    url="/",
                )
                logger.info("Sent background timer push for %s (%s)", clean_id, clean_label)
            except asyncio.CancelledError:
                logger.info("Canceled scheduled timer push for %s", clean_id)
                raise
            except Exception as exc:  # noqa: BLE001
                logger.warning("Scheduled timer push failed for %s: %s", clean_id, exc)
            finally:
                self._scheduled_tasks.pop(clean_id, None)
                self._scheduled_meta.pop(clean_id, None)

        task = asyncio.create_task(_runner(), name=f"mise-timer-{clean_id}")
        self._scheduled_tasks[clean_id] = task
        self._scheduled_meta[clean_id] = {
            "timerId": clean_id,
            "label": clean_label,
            "endTimestampMs": int(end_timestamp_ms),
        }
        return round(delay_seconds, 2)

    def cancel_timer(self, timer_id: str) -> bool:
        clean_id = timer_id.strip()
        task = self._scheduled_tasks.pop(clean_id, None)
        self._scheduled_meta.pop(clean_id, None)
        if task is not None and not task.done():
            task.cancel()
            return True
        return False


push_service = PushNotificationService()

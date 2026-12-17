from __future__ import annotations

import asyncio
from datetime import datetime, timedelta, timezone
import json
import logging
import secrets
from typing import Any
import uuid

from fastapi import WebSocket
import jwt
import psycopg

from app.config import settings
import app.db as db_mod

logger = logging.getLogger("gorevakis.realtime")
_NOTIFY_CHANNEL = "gorevakis_realtime"


class RealtimeHub:
    def __init__(self) -> None:
        self._worker_id = uuid.uuid4().hex
        self._rooms: dict[str, set[WebSocket]] = {}
        self._user_sockets: dict[str, set[WebSocket]] = {}
        self._ws_meta: dict[WebSocket, tuple[str, str, int]] = {}
        self._used_jtis: dict[str, float] = {}
        self._lock = asyncio.Lock()
        self._stop_event: asyncio.Event | None = None
        self._listener_task: asyncio.Task[None] | None = None

    async def start_listener(self) -> None:
        if self._listener_task is not None and not self._listener_task.done():
            return
        self._stop_event = asyncio.Event()
        self._listener_task = asyncio.create_task(self._listen_loop(self._stop_event))

    async def stop_listener(self) -> None:
        if self._stop_event is not None:
            self._stop_event.set()
        if self._listener_task is not None:
            self._listener_task.cancel()
            try:
                await self._listener_task
            except asyncio.CancelledError:
                pass
            self._listener_task = None
        self._stop_event = None

    async def _listen_loop(self, stop_event: asyncio.Event) -> None:
        while not stop_event.is_set():
            conn: psycopg.AsyncConnection | None = None
            try:
                conn = await psycopg.AsyncConnection.connect(settings.database_url, autocommit=True)
                await conn.execute(f"LISTEN {_NOTIFY_CHANNEL}")
                async for notify in conn.notifies():
                    if stop_event.is_set():
                        break
                    await self._handle_notify(notify.payload)
            except asyncio.CancelledError:
                raise
            except Exception as exc:
                logger.warning("Realtime LISTEN bağlantısı yenileniyor: %s", exc)
                try:
                    await asyncio.wait_for(stop_event.wait(), timeout=2.0)
                except asyncio.TimeoutError:
                    pass
            finally:
                if conn is not None:
                    try:
                        await conn.close()
                    except Exception:
                        pass

    async def _handle_notify(self, raw_payload: str) -> None:
        try:
            data = json.loads(raw_payload)
        except Exception:
            return
        if not isinstance(data, dict) or data.get("_origin") == self._worker_id:
            return

        cmd = data.get("_cmd")
        if cmd == "broadcast":
            project_id = data.get("project_id")
            payload = data.get("payload")
            if isinstance(project_id, str) and isinstance(payload, dict):
                await self._broadcast_local(project_id, payload)
        elif cmd == "disconnect_user":
            user_id = data.get("user_id")
            code = int(data.get("code", 4001))
            if isinstance(user_id, str):
                await self._disconnect_user_local(user_id, code=code)
        elif cmd == "consume_jti":
            jti = data.get("jti")
            exp = float(data.get("exp", 0.0))
            if isinstance(jti, str):
                async with self._lock:
                    self._cleanup_used_jtis_unlocked()
                    self._used_jtis[jti] = exp

    async def _publish_notify(self, message: dict[str, Any]) -> None:
        if db_mod.pool is None:
            return
        try:
            body = json.dumps({**message, "_origin": self._worker_id}, ensure_ascii=False)
            async with db_mod.get_conn() as conn:
                await conn.execute(f"SELECT pg_notify(%s, %s)", (_NOTIFY_CHANNEL, body))
        except Exception as exc:
            logger.warning("Realtime NOTIFY gönderilemedi: %s", exc)

    def _cleanup_used_jtis_unlocked(self) -> None:
        now_ts = datetime.now(timezone.utc).timestamp()
        expired = [k for k, exp_ts in self._used_jtis.items() if exp_ts < now_ts]
        for k in expired:
            self._used_jtis.pop(k, None)

    async def issue_ticket(
        self,
        user_id: str,
        user_role: str,
        oturum_versiyonu: int = 1,
        ttl_seconds: int = 30,
    ) -> str:
        now = datetime.now(timezone.utc)
        payload = {
            "purpose": "ws_ticket",
            "sub": str(user_id),
            "rol": str(user_role),
            "ver": int(oturum_versiyonu),
            "jti": secrets.token_urlsafe(16),
            "iat": int(now.timestamp()),
            "exp": int((now + timedelta(seconds=ttl_seconds)).timestamp()),
        }
        return jwt.encode(payload, settings.jwt_secret, algorithm=settings.jwt_algorithm)

    async def consume_ticket(self, ticket: str) -> dict[str, Any] | None:
        try:
            payload = jwt.decode(
                ticket,
                settings.jwt_secret,
                algorithms=[settings.jwt_algorithm],
            )
        except Exception:
            return None

        if payload.get("purpose") != "ws_ticket":
            return None
        sub = payload.get("sub")
        rol = payload.get("rol")
        jti = payload.get("jti")
        exp = float(payload.get("exp", 0.0))
        if not sub or not rol or not jti:
            return None

        async with self._lock:
            self._cleanup_used_jtis_unlocked()
            if jti in self._used_jtis:
                return None
            self._used_jtis[jti] = exp

        await self._publish_notify({"_cmd": "consume_jti", "jti": jti, "exp": exp})
        return {
            "user_id": str(sub),
            "user_role": str(rol),
            "ver": int(payload.get("ver", -1)),
        }

    async def connect(
        self,
        project_id: str,
        ws: WebSocket,
        *,
        user_id: str | None = None,
        oturum_versiyonu: int = 1,
    ) -> None:
        async with self._lock:
            self._rooms.setdefault(project_id, set()).add(ws)
            if user_id is not None:
                self._user_sockets.setdefault(user_id, set()).add(ws)
                self._ws_meta[ws] = (project_id, user_id, oturum_versiyonu)

    async def disconnect(self, project_id: str, ws: WebSocket) -> None:
        async with self._lock:
            room = self._rooms.get(project_id)
            if room:
                room.discard(ws)
                if not room:
                    self._rooms.pop(project_id, None)
            meta = self._ws_meta.pop(ws, None)
            if meta is not None:
                _, uid, _ = meta
                usocks = self._user_sockets.get(uid)
                if usocks:
                    usocks.discard(ws)
                    if not usocks:
                        self._user_sockets.pop(uid, None)

    async def _disconnect_user_local(self, user_id: str, code: int = 4001) -> None:
        async with self._lock:
            sockets = list(self._user_sockets.pop(user_id, set()))
            for ws in sockets:
                meta = self._ws_meta.pop(ws, None)
                if meta is not None:
                    pid, _, _ = meta
                    room = self._rooms.get(pid)
                    if room:
                        room.discard(ws)
                        if not room:
                            self._rooms.pop(pid, None)

        for ws in sockets:
            try:
                await ws.close(code=code)
            except Exception:
                pass

    async def disconnect_user(self, user_id: str, code: int = 4001) -> None:
        await self._disconnect_user_local(str(user_id), code=code)
        await self._publish_notify(
            {"_cmd": "disconnect_user", "user_id": str(user_id), "code": code}
        )

    async def _broadcast_local(self, project_id: str, payload: dict[str, Any]) -> None:
        async with self._lock:
            targets = list(self._rooms.get(project_id, set()))
        if not targets:
            return
        dead: list[WebSocket] = []

        async def _send_one(ws: WebSocket) -> None:
            try:
                await ws.send_json(payload)
            except Exception:
                dead.append(ws)

        await asyncio.gather(*(_send_one(ws) for ws in targets), return_exceptions=True)
        for ws in dead:
            await self.disconnect(project_id, ws)

    async def broadcast(self, project_id: str, event: dict[str, Any]) -> None:
        payload = {
            **event,
            "project_id": project_id,
            "server_ts": datetime.now(timezone.utc).isoformat(),
        }
        await self._broadcast_local(project_id, payload)
        await self._publish_notify(
            {"_cmd": "broadcast", "project_id": project_id, "payload": payload}
        )


hub = RealtimeHub()

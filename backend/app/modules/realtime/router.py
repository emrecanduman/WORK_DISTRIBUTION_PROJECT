from __future__ import annotations

import asyncio
from datetime import datetime, timedelta, timezone
from fastapi import APIRouter, Depends, WebSocket, WebSocketDisconnect

from app.config import settings
from app.db import get_conn, get_rls_conn
from app.deps import CurrentUser, authenticate_token, get_current_user
from app.errors import AppError
from app.modules.realtime.hub import hub

router = APIRouter(tags=["realtime"])


async def _verify_ws_session(user_id: str, expected_ver: int) -> tuple[bool, int, str | None]:
    """Oturumun aktif, surumunun gecerli ve idle suresinin dolmamis oldugunu dogrular (son_aktiviteyi guncellemez)."""
    async with get_conn() as conn:
        cur = await conn.execute(
            "SELECT * FROM fn_auth_get_session_user(%s::uuid)",
            (user_id,),
        )
        row = await cur.fetchone()
        if not row:
            return False, 4001, None
        if not row["aktif_mi"]:
            return False, 4003, None
        if int(row["oturum_versiyonu"]) != int(expected_ver):
            return False, 4001, None
        last_act: datetime | None = row["son_aktivite_tarihi"]
        if last_act is not None:
            now = datetime.now(timezone.utc)
            if last_act.tzinfo is None:
                last_act = last_act.replace(tzinfo=timezone.utc)
            if now - last_act > timedelta(minutes=settings.session_idle_timeout_minutes):
                return False, 4001, None
        return True, 0, row["rol"]


@router.post("/ws/ticket")
async def create_ws_ticket(user: CurrentUser = Depends(get_current_user)) -> dict:
    ticket = await hub.issue_ticket(user.id, user.rol, user.oturum_versiyonu, ttl_seconds=30)
    return {"ticket": ticket, "expires_in": 30}


@router.websocket("/ws/projects/{project_id}")
async def project_ws(websocket: WebSocket, project_id: str) -> None:
    await websocket.accept()
    user_id: str | None = None
    user_role: str | None = None
    expected_ver: int = -1

    ticket = websocket.query_params.get("ticket")
    if ticket:
        info = await hub.consume_ticket(ticket)
        if not info:
            await websocket.close(code=4001)
            return
        user_id = info["user_id"]
        expected_ver = int(info.get("ver", -1))
        ok, close_code, current_role = await _verify_ws_session(user_id, expected_ver)
        if not ok or current_role is None:
            await websocket.close(code=close_code)
            return
        user_role = current_role
    else:
        # JWT URL query string'de tasinmaz; ilk mesaj {"type": "auth", "token": "..."} beklenir
        try:
            first_msg = await asyncio.wait_for(websocket.receive_json(), timeout=10.0)
        except Exception:
            await websocket.close(code=4001)
            return
        if not isinstance(first_msg, dict) or first_msg.get("type") != "auth" or not first_msg.get("token"):
            await websocket.close(code=4001)
            return
        try:
            user = await authenticate_token(str(first_msg["token"]))
            user_id = user.id
            user_role = user.rol
            expected_ver = user.oturum_versiyonu
        except AppError as exc:
            await websocket.close(code=4003 if exc.status_code == 403 else 4001)
            return

    # Proje var mi ve kullanici aktif mi kontrolu (RLS uzerinden)
    try:
        async with get_rls_conn(user_id, user_role) as conn:
            cur = await conn.execute("SELECT id FROM proje WHERE id = %s::uuid", (project_id,))
            if not await cur.fetchone():
                await websocket.close(code=4004)
                return
    except Exception:
        await websocket.close(code=4004)
        return

    await hub.connect(project_id, websocket, user_id=user_id, oturum_versiyonu=expected_ver)
    try:
        await websocket.send_json({"type": "connected", "project_id": project_id})
        while True:
            try:
                msg = await asyncio.wait_for(websocket.receive_text(), timeout=60.0)
            except asyncio.TimeoutError:
                ok, close_code, _ = await _verify_ws_session(user_id, expected_ver)
                if not ok:
                    await websocket.close(code=close_code)
                    break
                continue

            ok, close_code, _ = await _verify_ws_session(user_id, expected_ver)
            if not ok:
                await websocket.close(code=close_code)
                break
            if msg == "ping":
                await websocket.send_text("pong")
    except WebSocketDisconnect:
        pass
    finally:
        await hub.disconnect(project_id, websocket)

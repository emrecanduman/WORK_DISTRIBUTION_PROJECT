from __future__ import annotations

import asyncio
from contextlib import asynccontextmanager
import logging

from fastapi import FastAPI
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
import psycopg

from app.db import close_pool, get_conn, init_pool
from app.errors import (
    AppError,
    app_error_handler,
    pg_error_handler,
    unhandled_error_handler,
    validation_error_handler,
)
from app.modules.auth.router import router as auth_router
from app.modules.cards.router import router as cards_router
from app.modules.mailer.service import send_due_reminder_email
from app.modules.notes.router import router as notes_router
from app.modules.notifications.router import router as notifications_router
from app.modules.profile.router import router as profile_router
from app.modules.projects.router import router as projects_router
from app.modules.realtime.hub import hub
from app.modules.realtime.router import router as realtime_router
from app.modules.search.router import router as search_router
from app.modules.team.router import router as team_router

logger = logging.getLogger("gorevakis.main")


async def _due_reminder_loop(stop_event: asyncio.Event) -> None:
    while not stop_event.is_set():
        try:
            emails_to_send: list[tuple[str, str, str, str]] = []
            async with get_conn() as conn:
                cur = await conn.execute("SELECT * FROM fn_system_due_soon_cards()")
                due_rows = await cur.fetchall()
                for r in due_rows:
                    msg = f"Teslim süresine 24 saatten az kaldı: {r['kart_baslik']}"
                    await conn.execute(
                        "SELECT fn_system_insert_due_notification(%s::uuid, %s::uuid, %s)",
                        (str(r["kullanici_id"]), str(r["kart_id"]), msg),
                    )
                    emails_to_send.append(
                        (
                            r["kullanici_eposta"],
                            r["kullanici_ad"],
                            r["kart_baslik"],
                            r["son_tarih"].isoformat(),
                        )
                    )

            for to_email, user_name, card_title, due_iso in emails_to_send:
                sent = await send_due_reminder_email(to_email, user_name, card_title, due_iso)
                if not sent:
                    logger.warning(
                        "Teslim hatırlatma e-postası gönderilemedi: to=%s card=%s",
                        to_email,
                        card_title,
                    )
        except Exception as exc:
            logger.exception("Teslim hatırlatma döngüsü hatası: %s", exc)

        try:
            await asyncio.wait_for(stop_event.wait(), timeout=300.0)
        except asyncio.TimeoutError:
            pass


@asynccontextmanager
async def lifespan(_app: FastAPI):
    await init_pool()
    await hub.start_listener()
    stop_event = asyncio.Event()
    reminder_task = asyncio.create_task(_due_reminder_loop(stop_event))
    try:
        yield
    finally:
        stop_event.set()
        reminder_task.cancel()
        try:
            await reminder_task
        except asyncio.CancelledError:
            pass
        await hub.stop_listener()
        await close_pool()


app = FastAPI(
    title="GörevAkış API",
    version="1.0.0",
    description="AhsaTech Kurum İçi Proje ve Görev Yönetimi Sistemi — Modüler Monolit API",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=[
        "http://127.0.0.1:8080",
        "http://localhost:8080",
        "http://127.0.0.1:8000",
        "http://localhost:8000",
    ],
    allow_origin_regex=r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$",
    allow_credentials=True,
    allow_methods=["GET", "POST", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type", "Accept"],
)

app.add_exception_handler(AppError, app_error_handler)
app.add_exception_handler(RequestValidationError, validation_error_handler)
app.add_exception_handler(psycopg.Error, pg_error_handler)
app.add_exception_handler(Exception, unhandled_error_handler)

API_PREFIX = "/api/v1"
app.include_router(auth_router, prefix=API_PREFIX)
app.include_router(profile_router, prefix=API_PREFIX)
app.include_router(team_router, prefix=API_PREFIX)
app.include_router(projects_router, prefix=API_PREFIX)
app.include_router(notes_router, prefix=API_PREFIX)
app.include_router(cards_router, prefix=API_PREFIX)
app.include_router(notifications_router, prefix=API_PREFIX)
app.include_router(search_router, prefix=API_PREFIX)
app.include_router(realtime_router, prefix=API_PREFIX)

import logging
import uuid
from datetime import datetime, timedelta, timezone
from urllib.parse import quote

import pytest
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from app.core.security import create_access_token
from app.db.session import SessionLocal
from app.models.session import Session
from app.models.user import User
from main import app


def _create_identity(
    *,
    verified: bool = True,
    active: bool = True,
    revoked: bool = False,
    expires_at: datetime | None = None,
) -> tuple[str, str]:
    user_id = str(uuid.uuid4())
    session_id = str(uuid.uuid4())
    now = datetime.now(timezone.utc)
    user = User(
        id=user_id,
        name="WebSocket Auth Test User",
        email=f"{user_id}@example.test",
        phone=f"+1555{uuid.uuid4().int % 10**10:010d}",
        password_hash="unused-by-websocket-auth-test",
        is_verified=verified,
        is_active=active,
        created_at=now,
    )
    session = Session(
        id=session_id,
        user_id=user_id,
        refresh_token_hash=uuid.uuid4().hex,
        expires_at=expires_at or now + timedelta(days=1),
        is_revoked=revoked,
        created_at=now,
    )
    with SessionLocal() as db:
        db.add_all([user, session])
        db.commit()
    return user_id, session_id


def _delete_identity(user_id: str, session_id: str) -> None:
    with SessionLocal() as db:
        db.query(Session).filter(Session.id == session_id).delete()
        db.query(User).filter(User.id == user_id).delete()
        db.commit()


def _assert_rejected(url: str) -> None:
    with (
        TestClient(app) as client,
        pytest.raises(WebSocketDisconnect),
        client.websocket_connect(url),
    ):
        pytest.fail("Expected handshake rejection before acceptance")


def test_websocket_rejects_missing_token_with_safe_diagnostic(caplog):
    with caplog.at_level(logging.WARNING, logger="app.api.v1.endpoints.ws"):
        _assert_rejected("/api/v1/ws")

    assert "reason=missing_token" in caplog.text
    assert "token=" not in caplog.text


@pytest.mark.parametrize(
    ("token", "expected_reason"),
    [
        ("not-a-jwt", "invalid_jwt"),
        (
            lambda user_id, session_id: create_access_token(
                user_id, session_id, expires_delta=timedelta(seconds=-1)
            ),
            "expired_jwt",
        ),
    ],
)
def test_websocket_rejects_invalid_or_expired_jwt(token, expected_reason, caplog):
    user_id = str(uuid.uuid4())
    session_id = str(uuid.uuid4())
    jwt_token = token(user_id, session_id) if callable(token) else token

    with caplog.at_level(logging.WARNING, logger="app.api.v1.endpoints.ws"):
        _assert_rejected(f"/api/v1/ws?token={quote(jwt_token, safe='')}")

    assert f"reason={expected_reason}" in caplog.text
    assert jwt_token not in caplog.text


def test_websocket_rejects_missing_session_with_safe_diagnostic(caplog):
    user_id = str(uuid.uuid4())
    session_id = str(uuid.uuid4())
    token = create_access_token(user_id, session_id)

    with caplog.at_level(logging.WARNING, logger="app.api.v1.endpoints.ws"):
        _assert_rejected(f"/api/v1/ws?token={quote(token, safe='')}")

    assert "reason=session_not_found" in caplog.text
    assert token not in caplog.text


@pytest.mark.parametrize(
    ("identity_options", "expected_reason"),
    [
        ({"revoked": True}, "session_revoked"),
        (
            {"expires_at": datetime.now(timezone.utc) - timedelta(minutes=1)},
            "session_expired",
        ),
        ({"verified": False}, "user_unverified"),
        ({"active": False}, "user_inactive"),
    ],
)
def test_websocket_rejects_ineligible_sessions(
    identity_options, expected_reason, caplog
):
    user_id, session_id = _create_identity(**identity_options)
    token = create_access_token(user_id, session_id)
    try:
        with caplog.at_level(logging.WARNING, logger="app.api.v1.endpoints.ws"):
            _assert_rejected(f"/api/v1/ws?token={quote(token, safe='')}")

        assert f"reason={expected_reason}" in caplog.text
        assert token not in caplog.text
    finally:
        _delete_identity(user_id, session_id)


def test_websocket_accepts_valid_user_session_and_answers_ping():
    user_id, session_id = _create_identity()
    token = create_access_token(user_id, session_id)
    try:
        with (
            TestClient(app) as client,
            client.websocket_connect(
                f"/api/v1/ws?token={quote(token, safe='')}"
            ) as websocket,
        ):
            websocket.send_json({"type": "ping", "payload": {}})
            assert websocket.receive_json() == {"type": "pong", "payload": {}}
    finally:
        _delete_identity(user_id, session_id)

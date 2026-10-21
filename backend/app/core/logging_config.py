"""Centralized logging configuration for PulseChat backend."""

from __future__ import annotations

import logging
import sys
import traceback
from logging.handlers import RotatingFileHandler
from pathlib import Path

from app.core.config import settings

BACKEND_DIR = Path(__file__).resolve().parents[2]
ROOT_DIR = BACKEND_DIR.parent
LOG_DIR = ROOT_DIR / "logs"
LOG_FILE = LOG_DIR / "backend.log"
ERROR_LOG_FILE = LOG_DIR / "error.log"
FRONTEND_LOG_FILE = LOG_DIR / "frontend.log"


def _ensure_log_dir() -> None:
    LOG_DIR.mkdir(parents=True, exist_ok=True)


def configure_logging() -> None:
    """Configure rotating file + console logging for the backend."""
    _ensure_log_dir()

    formatter = logging.Formatter(
        "%(asctime)s | %(levelname)-8s | %(name)s | %(message)s",
        datefmt="%Y-%m-%d %H:%M:%S",
    )

    root_logger = logging.getLogger()
    root_logger.setLevel(logging.INFO)

    # Avoid duplicate handlers when called more than once.
    for handler in list(root_logger.handlers):
        root_logger.removeHandler(handler)

    file_handler = RotatingFileHandler(
        LOG_FILE,
        maxBytes=5 * 1024 * 1024,
        backupCount=5,
        encoding="utf-8",
    )
    file_handler.setFormatter(formatter)
    file_handler.setLevel(logging.INFO)

    error_handler = RotatingFileHandler(
        ERROR_LOG_FILE,
        maxBytes=5 * 1024 * 1024,
        backupCount=5,
        encoding="utf-8",
    )
    error_handler.setFormatter(formatter)
    error_handler.setLevel(logging.ERROR)

    console_handler = logging.StreamHandler(sys.stdout)
    console_handler.setFormatter(formatter)
    console_handler.setLevel(logging.INFO)

    root_logger.addHandler(file_handler)
    root_logger.addHandler(error_handler)
    root_logger.addHandler(console_handler)

    # Keep noisy third-party loggers manageable.
    logging.getLogger("sqlalchemy.engine").setLevel(logging.WARNING)
    logging.getLogger("uvicorn.access").setLevel(logging.INFO)

    # Capture unhandled exceptions into the same log file.
    def _excepthook(exc_type, exc_value, exc_traceback):
        if issubclass(exc_type, KeyboardInterrupt):
            sys.__excepthook__(exc_type, exc_value, exc_traceback)
            return
        logging.getLogger("pulsechat.unhandled").error(
            "Unhandled exception:\n%s",
            "".join(traceback.format_exception(exc_type, exc_value, exc_traceback)),
        )

    sys.excepthook = _excepthook

    logging.getLogger(__name__).info(
        "Logging configured (environment=%s, log_file=%s)",
        settings.ENVIRONMENT,
        LOG_FILE,
    )


def append_frontend_log(message: str) -> None:
    """Append a frontend-originated message to frontend and error logs."""
    _ensure_log_dir()
    normalized = message if message.endswith("\n") else message + "\n"
    with FRONTEND_LOG_FILE.open("a", encoding="utf-8") as handle:
        handle.write(normalized)
    with ERROR_LOG_FILE.open("a", encoding="utf-8") as handle:
        handle.write(normalized)

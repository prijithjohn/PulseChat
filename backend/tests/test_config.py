from pathlib import Path

from app.core.config import BACKEND_DIR, Settings


def test_settings_env_file_is_anchored_to_backend_directory():
    env_file = Path(Settings.model_config["env_file"])

    assert env_file.is_absolute()
    assert env_file == BACKEND_DIR / ".env"

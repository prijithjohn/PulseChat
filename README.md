# PulseChat

PulseChat is a Flutter + FastAPI messaging, voice, and video calling application.

## Run everything with one command

From the repository root:

```bat
run_dev.bat
```

or directly:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run_dev.ps1
```

This applies database migrations, starts the backend on `http://127.0.0.1:8000`, waits for
`/health`, and starts the Flutter web client.

## Logs

Runtime output and errors are captured automatically in the `logs/` directory:

- `logs/backend.log` - backend stdout
- `logs/backend-error.log` - backend stderr and unhandled exceptions
- `logs/frontend.log` - Flutter client stdout
- `logs/frontend-error.log` - Flutter client stderr
- `logs/backend.log` rotates automatically through `app/core/logging_config.py`

The backend also writes structured application logs and unhandled exceptions to `logs/backend.log`.
Client-side errors reported through `/api/v1/logs/frontend` are stored in `logs/frontend.log`.

## Directory Structure

* **R&D Report**: Belongs in `docs/requirements/`
* **Stitch Files**: UI/UX design references belong in `docs/design/stitch/`
* **Master Specification**: The main technical/product specification belongs in `docs/specifications/master-spec/`
* **Antigravity Prompts**: Master and phase-specific prompts belong in `docs/prompts/`
* **Architecture & Phase Documentation**: Architecture diagrams go in `docs/architecture/` and phase reports go in `docs/phases/`
* **Frontend**: The Flutter application will eventually be created in `frontend/`
* **Backend**: The FastAPI application will eventually be created in `backend/`

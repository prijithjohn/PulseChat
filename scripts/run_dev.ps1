<#
.SYNOPSIS
    Starts PulseChat backend and frontend with one command.

.DESCRIPTION
    Starts the FastAPI backend (applying migrations first), waits for /health,
    then starts the Flutter client. All stdout/stderr is written to logs/ so errors
    are captured automatically.
#>
param(
    [string]$Device = "chrome",
    [int]$BackendPort = 8000,
    [int]$FrontendPort = 3000,
    [switch]$SkipMigrations
)

$ErrorActionPreference = "Stop"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$BackendDir = Join-Path $Root "backend"
$FrontendDir = Join-Path $Root "frontend"
$LogsDir = Join-Path $Root "logs"
$Python = Join-Path $BackendDir "venv\Scripts\python.exe"

New-Item -ItemType Directory -Force -Path $LogsDir | Out-Null

$backendLog = Join-Path $LogsDir "backend.log"
$backendErrLog = Join-Path $LogsDir "backend-error.log"
$frontendLog = Join-Path $LogsDir "frontend.log"
$frontendErrLog = Join-Path $LogsDir "frontend-error.log"
$migrationLog = Join-Path $LogsDir "migrations.log"

if (-not (Test-Path $Python)) {
    throw "Backend virtual environment not found at $Python. Create it first."
}

$backendProcess = $null
$frontendProcess = $null

try {
    if (-not $SkipMigrations) {
        Write-Host "Applying database migrations..."
        Write-Host "Applying database migrations in $BackendDir ..."
        Push-Location $BackendDir
        try {
            Write-Host "PWD=$(Get-Location)"
            & $Python -m alembic -c (Join-Path $BackendDir "alembic.ini") upgrade head 2>&1 | Tee-Object -FilePath $migrationLog
            if ($LASTEXITCODE -ne 0) {
                throw "Database migration failed. See $migrationLog"
            }
        } finally {
            Pop-Location
        }
    }

    Write-Host "Starting backend on http://127.0.0.1:$BackendPort ..."
    $backendProcess = Start-Process -FilePath $Python -ArgumentList @(
        "-m", "uvicorn", "main:app",
        "--host", "127.0.0.1",
        "--port", "$BackendPort",
        "--reload"
    ) -WorkingDirectory $BackendDir `
        -RedirectStandardOutput $backendLog `
        -RedirectStandardError $backendErrLog `
        -PassThru

    $healthy = $false
    for ($attempt = 0; $attempt -lt 60; $attempt++) {
        Start-Sleep -Seconds 1
        try {
            $response = Invoke-WebRequest -Uri "http://127.0.0.1:$BackendPort/health" -UseBasicParsing -TimeoutSec 2
            if ($response.StatusCode -eq 200) {
                $healthy = $true
                break
            }
        } catch {
            # Backend is still starting.
        }
    }

    if (-not $healthy) {
        throw "Backend did not become healthy. See $backendLog and $backendErrLog"
    }

    Write-Host "Backend is healthy."
    Write-Host "Starting Flutter client on device '$Device'..."

    $flutterArgs = @("run", "-d", $Device)
    if ($Device -in @("chrome", "edge", "web-server")) {
        $flutterArgs += @("--web-port", "$FrontendPort")
    }
    $flutterArgs += @("--dart-define", "API_BASE_URL=http://127.0.0.1:$BackendPort")

    $frontendProcess = Start-Process -FilePath "flutter" -ArgumentList $flutterArgs `
        -WorkingDirectory $FrontendDir `
        -RedirectStandardOutput $frontendLog `
        -RedirectStandardError $frontendErrLog `
        -PassThru

    Write-Host "Frontend started. Press Ctrl+C to stop both processes."
    Write-Host "Logs: $LogsDir"

    Wait-Process -Id $frontendProcess.Id
} finally {
    if ($frontendProcess -and -not $frontendProcess.HasExited) {
        Stop-Process -Id $frontendProcess.Id -Force -ErrorAction SilentlyContinue
    }
    if ($backendProcess -and -not $backendProcess.HasExited) {
        Stop-Process -Id $backendProcess.Id -Force -ErrorAction SilentlyContinue
    }
}

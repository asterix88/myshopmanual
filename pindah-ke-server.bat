@echo off
rem Once: moves the manual build from this PC to the server (GitHub Actions).
rem Run update.bat for every unit first. After this, upload manuals on the
rem Kelola manual page; update.bat is no longer used for manuals.
setlocal
cd /d "%~dp0"

if not exist r2-keys.bat (
  echo File r2-keys.bat belum ada.
  pause
  exit /b 1
)
call r2-keys.bat

python -m pip install --disable-pip-version-check -q -r tools\requirements.txt boto3
python tools\migrate_to_server.py source dist
pause

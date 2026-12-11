@echo off
rem Upload only the Daily Inspection schedule (jadwal.xlsx next to this file),
rem the units inspected per day. No manuals are built.
setlocal
cd /d "%~dp0"

if not exist r2-keys.bat (
  echo File r2-keys.bat belum ada.
  pause
  exit /b 1
)
call r2-keys.bat
if not exist jadwal.xlsx (
  echo File jadwal.xlsx belum ada. Salin jadwal-contoh.xlsx menjadi jadwal.xlsx lalu isi.
  pause
  exit /b 1
)
python -m pip install --disable-pip-version-check -q -r tools\requirements.txt
python tools\upload_jadwal.py jadwal.xlsx
if errorlevel 1 (
  echo.
  echo Gagal. Baca pesan di atas.
  pause
  exit /b 1
)
echo.
echo Selesai.
pause

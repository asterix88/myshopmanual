@echo off
rem Merge folders of SIS documents (from sis-download.bat) into one PDF each,
rem to upload on the Kelola manual page. Drag the folders onto this file,
rem or run it and type a folder path. Results: hasil-gabung\<UNIT>\
setlocal
cd /d "%~dp0"

python -m pip install --disable-pip-version-check -q -r tools\requirements.txt

if not "%~1"=="" goto dropped
set /p FOLDER=Folder dokumen SIS: 
python tools\gabung_cat.py "%FOLDER%"
goto done

:dropped
python tools\gabung_cat.py %*

:done
pause

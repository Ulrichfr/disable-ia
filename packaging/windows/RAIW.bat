@echo off
setlocal
set "RAIW_SUPPORT=%LOCALAPPDATA%\RAIW"
set "HF_HOME=%LOCALAPPDATA%\RAIW\huggingface"
set "HUGGINGFACE_HUB_CACHE=%LOCALAPPDATA%\RAIW\huggingface\hub"
set "XDG_CACHE_HOME=%LOCALAPPDATA%\RAIW\cache"
set "PYTHON=%LOCALAPPDATA%\RAIW\venv\Scripts\python.exe"
if not exist "%PYTHON%" (
  echo Lancez d'abord installer.bat
  pause
  exit /b 1
)
start "RAIW" "%PYTHON%" "%~dp0web\server.py" --host 127.0.0.1 --port 8765
timeout /t 2 /nobreak >nul
start "" "http://127.0.0.1:8765/"

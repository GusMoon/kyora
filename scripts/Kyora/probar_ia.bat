@echo off
rem Abre la ventana para platicar con la asistente local (Ollama tiene que estar abierto; no usa internet).
rem Uso: probar_ia.bat            Los documentos se guardan en %USERPROFILE%\Documentos Kyora
cd /d "%~dp0..\..\Family\Kyora"
".venv\Scripts\python.exe" -m kyora.ai %*
set RESULTADO=%errorlevel%
if not "%RESULTADO%"=="0" (
  echo.
  echo La asistente no termino bien. Lee el mensaje de arriba.
  pause
)
exit /b %RESULTADO%

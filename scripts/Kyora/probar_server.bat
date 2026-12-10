@echo off
rem Comprueba el Server desde la PC: inicia sesion en tu Supabase (datos de Server\supabase\.env), y enseña los ultimos
rem archivos. Con --send sube ademas un archivo de prueba pequeño que se ve en el movil (se queda hasta que lo borres).
rem Uso: probar_server.bat            (solo comprueba)       probar_server.bat --send     (comprueba y sube la prueba)
cd /d "%~dp0..\..\Platform\Desktop"
".venv\Scripts\python.exe" -m kyora.chat.check %*
set RESULTADO=%errorlevel%
if not "%RESULTADO%"=="0" (
  echo.
  echo La comprobacion no termino bien. Lee el mensaje de arriba.
  pause
)
exit /b %RESULTADO%

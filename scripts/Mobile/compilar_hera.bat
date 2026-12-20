@echo off
rem Compila HERA (la app para la familia y los amigos) y deja el APK en Platform\Mobile\HeraMobile.apk.
rem Usa el mismo env.json que Kyora (ver preparar_movil.bat). Flutter, Java y el SDK de Android los busca entorno_movil.bat.
setlocal
set "APK=HeraMobile.apk"
call "%~dp0entorno_movil.bat"
cd /d "%~dp0..\..\Platform\Mobile"
if not exist "env.json" (
  echo [0/3] Falta Platform\Mobile\env.json: ejecutando preparar_movil.bat...
  call "%~dp0preparar_movil.bat"
  if errorlevel 1 exit /b 1
  cd /d "%~dp0..\..\Platform\Mobile"
)
echo [1/3] Analizando el codigo...
call flutter analyze
if errorlevel 1 goto :error
echo [2/3] Compilando %APK% (release, flavor hera)...
call flutter build apk --release --flavor hera -t lib/HERA/main.dart --dart-define-from-file=env.json
if errorlevel 1 goto :error
echo [3/3] Copiando el APK...
copy /y "build\app\outputs\flutter-apk\app-hera-release.apk" "%APK%" >nul
if errorlevel 1 goto :error
echo.
echo Listo: %CD%\%APK%
echo Pasaselo a tu familia; en el telefono hay que permitir "instalar apps desconocidas".
if not defined MOBILE_NO_EXPLORER explorer /select,"%CD%\%APK%"
exit /b 0

:error
echo.
echo La compilacion fallo. Revisa los mensajes de arriba.
if not defined MOBILE_NO_EXPLORER pause
exit /b 1

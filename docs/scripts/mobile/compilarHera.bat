@echo off
rem Compila HERA (la app para la familia y los amigos) y deja el APK en platform\mobile\heraMobile.apk.
rem Usa el mismo env.json que Kyora (ver prepararMovil.bat). Flutter, Java y el SDK de Android los busca entornoMovil.bat.
setlocal
set "APK=heraMobile.apk"
call "%~dp0entornoMovil.bat"
cd /d "%~dp0..\..\..\platform\mobile"
if not exist "env.json" (
  echo [0/3] Falta platform\mobile\env.json: ejecutando prepararMovil.bat...
  call "%~dp0prepararMovil.bat"
  if errorlevel 1 exit /b 1
  cd /d "%~dp0..\..\..\platform\mobile"
)
echo [1/3] Analizando el codigo...
call flutter analyze
if errorlevel 1 goto :error
echo [2/3] Compilando %APK% (release, flavor hera)...
call flutter build apk --release --flavor hera -t lib/hera/main.dart --dart-define-from-file=env.json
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

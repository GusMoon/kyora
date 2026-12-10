@echo off
rem Ayudante de los scripts del movil (no hace falta ejecutarlo a mano): si Flutter, Java 17 y el SDK de Android estan en
rem %LOCALAPPDATA%\kyora-tools, los usa sin tocar el PATH ni las variables de Windows. Sin "setlocal": lo que pone lo ve quien lo llama.
set "KYORA_TOOLS=%LOCALAPPDATA%\kyora-tools"
where flutter >nul 2>&1
if errorlevel 1 for /d %%D in ("%KYORA_TOOLS%\v*") do if exist "%%D\flutter\bin\flutter.bat" call set "PATH=%%D\flutter\bin;%%PATH%%"
if exist "%KYORA_TOOLS%\jdk-17\bin\java.exe" set "JAVA_HOME=%KYORA_TOOLS%\jdk-17"
if exist "%KYORA_TOOLS%\android-sdk\platform-tools" set "ANDROID_HOME=%KYORA_TOOLS%\android-sdk"
exit /b 0

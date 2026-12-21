@echo off
rem Compila la app del movil, kyoraMobile.apk, y la deja en platform\mobile\ (es lo mismo que compilarAdmin.bat).
call "%~dp0compilarAdmin.bat"
exit /b %errorlevel%

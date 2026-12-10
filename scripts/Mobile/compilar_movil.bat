@echo off
rem Compila la app del movil, KyoraMobile.apk, y la deja en Platform\Mobile\ (es lo mismo que compilar_admin.bat).
call "%~dp0compilar_admin.bat"
exit /b %errorlevel%

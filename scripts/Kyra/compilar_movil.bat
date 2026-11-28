@echo off
rem Compila la app del movil, KyraAdmin.apk, y la deja en Platform\Kyra\ (es lo mismo que compilar_admin.bat).
call "%~dp0compilar_admin.bat"
exit /b %errorlevel%

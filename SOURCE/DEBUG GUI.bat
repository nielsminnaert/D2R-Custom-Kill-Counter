@echo off
cd /d "%~dp0"
set COREHOST_TRACE=1
set COREHOST_TRACEFILE=%~dp0CKC-host.log
set DOTNET_HOST_TRACE=1
set DOTNET_HOST_TRACEFILE=%~dp0CKC-host.log
start "" /wait "%~dp0CKC Generator.exe"
echo Exit code: %errorlevel%
pause

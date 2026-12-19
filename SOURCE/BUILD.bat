@echo off
setlocal
cd /d "%~dp0"
dotnet publish Native\CKC.csproj -c Release -r win-x64 --self-contained false -p:PublishSingleFile=false -o "%~dp0publish" > build-gui.log 2>&1
if errorlevel 1 (type build-gui.log & pause & exit /b 1)
copy /y "publish\*" "%~dp0" >nul
if errorlevel 1 (echo Copy failed. Close the app and retry. & pause & exit /b 1)
call "BUILD DLL.bat" /nopause
if errorlevel 1 (pause & exit /b 1)
echo GUI and v1.0 plugin DLL build complete.
pause

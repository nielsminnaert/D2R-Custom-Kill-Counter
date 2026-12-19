@echo off
cd /d "%~dp0"
set "PATH=C:\msys64\ucrt64\bin;%PATH%"
if exist d2rl-custom-killhud.dll del d2rl-custom-killhud.dll
windres -Iinclude -i manifest.rc -o manifest.o -O coff
if errorlevel 1 goto fail
g++ -std=c++20 -O2 -shared -static -static-libgcc -static-libstdc++ -DNOMINMAX -Iinclude plugin.cpp manifest.o -o d2rl-custom-killhud.dll -luser32 -lshell32
if errorlevel 1 goto fail
objdump -p d2rl-custom-killhud.dll | findstr /C:"0x0003e9" >nul
if errorlevel 1 goto fail
objdump -p d2rl-custom-killhud.dll | findstr /I /C:"DLL Name: libwinpthread" /C:"DLL Name: libgcc" /C:"DLL Name: libstdc++" >nul
if not errorlevel 1 goto fail
echo BUILD OK - ABI manifest present; MinGW runtimes static
if /I not "%~1"=="/nopause" pause
exit /b 0
:fail
echo BUILD FAILED
if exist d2rl-custom-killhud.dll del d2rl-custom-killhud.dll
if /I not "%~1"=="/nopause" pause
exit /b 1

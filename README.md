# Custom Kill Counter v1.0

Source code for the Diablo II: Resurrected modding tool and D2RLoader plugin, supplied for manual review of the Nexus Mods release.

## Build on Windows x64

Install the .NET 10 SDK and Desktop Runtime, Windows PowerShell 5.1, and MSYS2 UCRT64 GCC and binutils (the supplied script expects `C:\msys64\ucrt64\bin`).

From the repository root, run these commands in Command Prompt:

```bat
call "SOURCE\BUILD.bat"
copy /Y "SOURCE\publish\*" "."
copy /Y "SOURCE\d2rl-custom-killhud.dll" "."
```

The build script publishes the C# Windows Forms generator and compiles the C++20 plugin using the bundled SDK headers and resource manifest. Alternatively, run `SOURCE\BUILD DLL.bat` to build only the plugin. The generator project is `SOURCE/Native/CKC.csproj`; its entry point is in `Program.cs`. Plugin source is `SOURCE/plugin.cpp`. Runtime generation logic is in `Sync.ps1`.

## Running

Run `CKC Generator.exe` from the repository root after building. Keep the included JSON templates, scripts and SPRITES directory alongside it. Supply your own extracted D2R mod data and compatible D2RLoader installation. See `DOCUMENTATION/README.txt` for usage and original release requirements. Use offline characters only and back up your data and saves.

## Review scope

Source files and build scripts are retained from the supplied v1.0 release archive. Compiled outputs, logs, local configuration and bundled vanilla game data are omitted. The original SDK license is retained in `DOCUMENTATION/SDK-LICENSE.txt`. This source package has not been independently rebuilt or verified to reproduce the released binaries byte-for-byte.

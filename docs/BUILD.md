# Build HertzDrive Analyzer

Requirements: Windows 11 x64, Visual Studio with Desktop development with C++, Windows SDK, CMake 3.24+.

PowerShell:
```powershell
cmake -S . -B build -A x64
cmake --build build --config Release
.\build\Release\hertzdrive-analyzer.exe --json report.json
```

With a single-configuration generator the executable may be directly under build.

The analyzer opens PhysicalDrive devices with zero desired access and shared read/write access. It queries storage descriptors and disk length only. Some controllers, RAID layers, USB bridges or permissions may hide properties. Unknown values remain unknown.

The initial source must be compiled and validated in the target Windows/SDK environment before being treated as a release.

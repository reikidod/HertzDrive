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


## Automated benchmark runner

The runner requires Windows PowerShell 5.1 or PowerShell 7, DiskSpd x64, and permission to read the selected volume. Quick mode is read-only and uses an existing test file. Full mode writes to a separate file under `HertzDriveTest`; it requires `-AllowWrites`, 12 GB free space, and an explicit non-system drive letter.

Validate the output parser without touching a disk:

```powershell
.\scripts\Invoke-HertzDriveBenchmark.ps1 -SelfTest
```

Reports are grouped by drive label and timestamp. A failed run still preserves the raw output and partial JSON/CSV results.

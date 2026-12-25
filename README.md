# HertzDrive

HertzDrive is an experimental Windows 11 x64 storage performance engineering project for SATA and NVMe SSDs.

## Current components

### Storage Analyzer

A read-only inventory tool. It enumerates Windows physical disks and queries documented storage descriptors. It does not modify disk settings, issue writes, send vendor commands, install a storage filter, or replace StorAHCI/StorNVMe.

### Benchmark Runner

A PowerShell runner around Microsoft's DiskSpd. It executes repeatable file-based tests and saves raw output plus JSON, CSV and HTML reports under Reports/.

Quick mode is read-only and requires an existing test file of at least 8 GiB:

    .\scripts\Invoke-HertzDriveBenchmark.ps1 -Mode Quick -DriveLetter D -DiskSpdPath "D:\HertzDrive-main\DiskSpd\amd64\diskspd.exe" -TestFile "D:\HertzDriveTest\baseline.dat"

Full mode performs sequential and random read/write tests. It writes to a dedicated test file, requires at least 12 GB free and an explicit -AllowWrites acknowledgement. Review docs/BENCHMARK_RUNNER.md before the first write-enabled run.

### KMDF kernel control prototype

The repository now contains the first KMDF non-PnP control-driver source and project under driver/ and src/driver/. It exposes a restricted read-only IOCTL protocol to the user-mode hertzdrive-client. Build instructions and safety limits are in docs/DRIVER_DEVELOPMENT.md.

Important: source code is not a compiled driver binary. HertzDrive.sys must be built with a matching Windows SDK and WDK. This control prototype does not accelerate SSD I/O, attach to disk stacks, or replace the inbox storage drivers.

## Architecture direction

The long-term direction is Kernel First, with each kernel component developed and validated in isolation. A Storport miniport is deferred until a specific controller, requirement, and measurable benefit justify it. The analyzer remains user-mode so hardware discovery and baseline collection can be validated without putting the boot storage path at risk.

## Safety rules

- Never infer the physical protocol solely from a Windows-reported SCSI bus label.
- Never replace or disable the active storage driver as an early optimization.
- No physical-disk writes, firmware changes, undocumented commands, or vendor-specific passthrough in the first kernel prototype.
- Kernel experiments require a disposable VM, snapshot, kernel debugger, and recovery plan.
- Performance claims require repeatable before/after measurements and data-integrity checks.

## Build

The analyzer and client target Windows 11 x64 with MSVC/C++20 and CMake. The KMDF driver is built separately with the Windows Driver Kit; see docs/DRIVER_DEVELOPMENT.md.

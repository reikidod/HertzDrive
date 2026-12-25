# HertzDrive

HertzDrive is an experimental Windows 11 x64 storage performance engineering project for SATA and NVMe SSDs.

## Phase 1 — Storage Analyzer

The first milestone is a read-only inventory tool. It enumerates Windows physical disks and queries documented storage descriptors. It does not modify disk settings, issue writes, send vendor commands, install a storage filter, or replace StorAHCI/StorNVMe.

### Automated benchmark runner

HertzDrive includes a PowerShell runner around Microsoft's DiskSpd. It executes repeatable file-based tests and saves raw output plus JSON, CSV and HTML reports under `Reports/`.

Quick mode is read-only and requires an existing test file of at least 8 GiB:

```powershell
.\scripts\Invoke-HertzDriveBenchmark.ps1 -Mode Quick -DriveLetter D -DiskSpdPath "D:\HertzDrive-main\DiskSpd\amd64\diskspd.exe" -TestFile "D:\HertzDriveTest\baseline.dat"
```

Full mode performs sequential and random read/write tests. It writes to a dedicated test file, requires at least 12 GB free and an explicit `-AllowWrites` acknowledgement:

```powershell
.\scripts\Invoke-HertzDriveBenchmark.ps1 -Mode Full -DriveLetter D -DiskSpdPath "D:\HertzDrive-main\DiskSpd\amd64\diskspd.exe" -AllowWrites
```

The runner refuses the Windows/boot/system volume, supports fixed local volumes only, uses file targets (never raw PhysicalDrive), runs one test at a time, and stores each DiskSpd console output separately. Full mode is intentionally manual; it is not scheduled or started at Windows logon. Review [the benchmark guide](docs/BENCHMARK_RUNNER.md) before the first write-enabled run.

## Architecture decision

The long-term direction is **Kernel First**, with a dedicated KMDF/WDM component developed and validated in isolation. A Storport miniport is deferred until a specific controller, requirement, and measurable benefit justify it. The initial analyzer remains user-mode so hardware discovery and baseline collection can be validated without putting the boot storage path at risk.

### Planned milestones

1. **Storage Analyzer:** read-only disk, bus, device and adapter inventory; JSON report.
2. **Performance Engine:** ETW/WPR telemetry for I/O latency, throughput, queueing and CPU overhead.
3. **Kernel prototype:** isolated KMDF component and carefully scoped service IPC, tested in a disposable VM.
4. **SATA/NVMe profiles:** documented capability discovery and protocol-aware reporting.
5. **Optimization policies:** reversible, capability-gated settings only after repeatable baselines.
6. **Storport research:** evaluate a miniport only if technically justified.

## Safety rules

- Never infer the physical protocol solely from a Windows-reported SCSI bus label. Windows storage layers expose common abstractions for multiple transports.
- Never replace or disable the active storage driver as an early optimization.
- No physical-disk writes, firmware changes, undocumented commands, or vendor-specific passthrough in Phase 1.
- Kernel experiments require a disposable VM, snapshot, kernel debugger, and recovery plan.
- Performance claims require repeatable before/after measurements and data-integrity checks.

## Build

The Phase 1 analyzer targets Windows 11 x64 and uses MSVC/C++20, Win32 storage IOCTLs and CMake. See `docs/BUILD.md` once the implementation files are added.

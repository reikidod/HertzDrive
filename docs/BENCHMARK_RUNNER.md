# HertzDrive Benchmark Runner

The runner automates DiskSpd file-based measurements and stores a separate report directory for every run.

## Requirements

- Windows 10/11 with PowerShell 5.1 or PowerShell 7.
- DiskSpd x64 executable.
- A fixed local data volume. The Windows, boot and system volumes are rejected.
- Quick mode: an existing test file of at least 8 GiB.
- Full mode: at least 12 GB free and explicit write acknowledgement.

## Quick mode (read-only)

Quick runs sequential read and random 4K read at QD1, QD4 and QD8. It does not create, resize or write the test file.

    .\scripts\Invoke-HertzDriveBenchmark.ps1 -Mode Quick -DriveLetter D -DiskSpdPath "D:\HertzDrive-main\DiskSpd\amd64\diskspd.exe" -TestFile "D:\HertzDriveTest\baseline.dat"

## Full mode (writes data)

Full mode runs sequential write/read, random read QD1/QD4/QD8 and random write QD1. It creates/uses D:\HertzDriveTest\benchmark.dat by default. The sequential write test uses an 8 GiB target file; the workload itself can write more than 8 GiB over 30 seconds. This is a benchmark, not a low-write health check.

Review the selected drive and target path before running:

    .\scripts\Invoke-HertzDriveBenchmark.ps1 -Mode Full -DriveLetter D -DiskSpdPath "D:\HertzDrive-main\DiskSpd\amd64\diskspd.exe" -AllowWrites

Do not run while games, downloads, updates or other disk-heavy tasks are active. Run only one benchmark at a time. Full mode is manual and is never scheduled automatically.

## Reports

Each run creates a timestamped folder under Reports/<drive>_<label>/:

- report.json: machine-readable run metadata and parsed measurements.
- summary.csv: spreadsheet-friendly test results.
- summary.html: compact human-readable summary.
- benchmark.log: start, progress, completion and error events.
- raw/*.txt: original DiskSpd output for every completed test.

A failed run preserves completed test outputs and a partial report. The parser self-test can be run without touching a disk:

    .\scripts\Invoke-HertzDriveBenchmark.ps1 -SelfTest

## Interpretation

The runner records file-I/O results from the complete Windows storage path. It does not isolate the SATA controller, StorAHCI, SSD firmware or NAND latency. Compare runs only when drive, power mode, test file, background load and test parameters are comparable. A single maximum-latency outlier is not, by itself, proof of a fault.

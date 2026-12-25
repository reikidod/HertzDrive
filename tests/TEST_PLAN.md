# Phase 1 test plan

## Build
- Build x64 Debug and Release with MSVC.
- Enable /W4 and /permissive-; review warnings.
- Run static analysis.
- Validate descriptor size and offset handling.

## Analyzer runtime (Windows 11 test VM)
- SATA SSD attached through AHCI.
- NVMe SSD.
- USB-attached SATA/NVMe enclosure.
- RAID or virtual disk where available.
- Missing/unsupported descriptors.
- JSON parses using PowerShell ConvertFrom-Json.
- Confirm no write-capable handles or write IOCTLs are used.

## Kernel
No kernel driver is installed in this milestone. When introduced, build and test in a disposable VM with a snapshot and kernel debugger. Do not configure boot-start and do not attach to disk stacks.

## Performance
Phase 1 makes no performance claims. Phase 2 establishes repeatable DiskSpd/WPR baselines.

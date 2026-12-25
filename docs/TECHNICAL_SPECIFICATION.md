# HertzDrive Technical Specification — v0.1

## Goal
Build a Windows 11 x64 storage performance engineering platform for SATA and NVMe SSDs. Strategic direction: Kernel First. Storport miniport development is deferred.

## Phase 1: Storage Analyzer
Deliver a read-only inventory utility to establish hardware and driver baselines before kernel components or optimizations are introduced.

Requirements:
- Enumerate accessible Windows physical disks.
- Query documented Storage Device and Storage Adapter descriptors.
- Record model, vendor, firmware revision, capacity, Windows-reported bus type and selected adapter limits.
- Classify SATA, NVMe, USB, RAID, SCSI, SAS, virtual and unknown bus values without guessing.
- Emit valid UTF-8 JSON.
- Record query failures explicitly.
- Open physical disks with zero desired access; issue only read-only property/capacity queries.

Out of scope:
- Replacing/disabling StorAHCI, StorNVMe, Storport or disk class drivers.
- Disk filter, boot-start driver, Storport miniport or direct controller register access.
- Physical-media writes, vendor-specific commands, firmware updates, cache/power changes or TRIM issuance.
- Performance claims before repeatable Phase 2 measurements.

## Architecture
1. Analyzer: Win32, DeviceIoControl and documented storage IOCTLs.
2. Kernel foundation: isolated KMDF component, not attached to disk stacks.
3. Service: policy and telemetry broker, introduced after analyzer validation.
4. Performance engine: ETW/WPR measurement of latency, throughput, queueing and CPU overhead.
5. Optimization engine: reversible, capability-gated policy after reproducible baselines.

## Data model
Each disk record includes physical device index, model/vendor/revision when exposed, Windows-reported bus type, capacity, removable flag, adapter transfer limits/alignment and per-query status. Serial numbers are omitted from default reports.

## Safety
- Phase 1 is read-only.
- Validate descriptor lengths and offsets before dereferencing.
- Bound physical-disk enumeration.
- A SCSI bus descriptor is not proof of physical SCSI transport.
- Never expose arbitrary IOCTL passthrough.
- Kernel experiments require a disposable VM, snapshot, kernel debugger and recovery plan.
- Production distribution must follow Microsoft's current driver-signing requirements.

## Performance methodology
Compare identical hardware, firmware, free-space, temperature, power and background workload conditions. Record benchmark version, block size, queue depth, read/write mix and duration. Report median and p95/p99 latency, IOPS, throughput, CPU utilization and error counts. Reject candidates with integrity errors, instability, tail-latency regressions or unexplained CPU overhead.

## Acceptance criteria
- Enumerates accessible physical disks without writes.
- Reports Windows-provided bus descriptors accurately.
- JSON parses as UTF-8.
- Missing properties are represented as unavailable/error.
- Builds cleanly with supported MSVC and Windows SDK.
- No system storage driver is changed.

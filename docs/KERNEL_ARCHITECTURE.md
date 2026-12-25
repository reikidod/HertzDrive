# Kernel architecture decision

## Approved direction: Kernel First, miniport later

Kernel development is the long-term core of HertzDrive, but "Kernel First" does not mean replacing the Windows storage stack before we have a validated implementation.

### Phase 1 boundary
The analyzer is user mode and read-only. This is intentional: it discovers the actual Windows device topology and driver path before any kernel code is allowed to interact with it.

### First kernel component
The first kernel deliverable should be a KMDF control device with a narrow, versioned IOCTL contract for health/capability reporting. It must not attach to disk device stacks, forward arbitrary storage IOCTLs, issue media commands, or become boot-start in the prototype stage.

### Why not a disk filter immediately?
A storage filter adds risk to every I/O request and can prevent the OS from booting if it mishandles requests, power transitions, cancellation, PnP or surprise removal. There is no measured benefit yet that justifies putting it in the critical storage path.

### Why defer Storport miniport?
A miniport is controller-specific engineering, not a generic SATA/NVMe replacement. It requires a defined controller target, protocol conformance, hardware/VM test strategy, crash-dump and boot-path considerations, and a measurable reason to replace the inbox driver.

### Required gates before kernel installation
1. Analyzer builds and its inventory is validated on real SATA and NVMe devices.
2. Kernel IOCTL contract is threat-modelled and versioned.
3. Driver passes static analysis and Driver Verifier in a disposable VM.
4. PnP, power, cancellation, unload and error paths are tested.
5. Package is test-signed for isolated development and has a documented rollback path.
6. No host boot disk is used as the first test target.

No driver is ready for production distribution until signing, compatibility and recovery requirements are met.

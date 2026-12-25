# Safety policy

HertzDrive Phase 1 is inventory-only.

Never:
- replace or disable the active storage driver;
- install a boot-start filter or miniport on the host;
- write physical disk sectors;
- send undocumented/vendor-specific commands;
- change firmware, cache, power or queue settings without separate review;
- test kernel code on the daily-use Windows installation.

Kernel experiments require a disposable VM, snapshot, kernel debugging and documented recovery. Test signing is for controlled development, not public production distribution.

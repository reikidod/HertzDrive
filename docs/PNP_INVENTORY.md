# PnP storage inventory

The analyzer now supplements storage descriptors with the Windows Plug and Play device identity.

## Collected fields

For each enumerated physical disk, the report attempts to associate the disk interface with its physical-disk number using `IOCTL_STORAGE_GET_DEVICE_NUMBER`. It then records:

- PnP device instance ID and device description;
- disk devnode's service name (`SPDRP_SERVICE`) and driver registry key (`SPDRP_DRIVER`);
- manufacturer and enumerator;
- up to eight parent devnode instance IDs.

The disk's `driver_service` is the service registered for that disk devnode. It is commonly the disk class driver (for example, `disk`), not necessarily the controller miniport. Parent instance IDs help trace the PnP ancestry but are not, by themselves, a complete list of loaded drivers or filter attachments.

## Important limits

This inventory is evidence about the Windows PnP view, not a claim that HertzDrive has identified every driver in the live I/O path. A full storage-stack audit still needs to inspect device-stack attachments and upper/lower filter registrations, and correlate controller devnodes with their services. Windows may expose transport abstractions that do not match the physical connector or protocol.

No driver is changed, unloaded, installed, or attached. The analyzer opens disk interfaces with zero desired access and uses read-only queries.

## Run locally

From an elevated or ordinary PowerShell terminal, depending on device access:

```powershell
.\hertzdrive-analyzer.exe --json .\hertzdrive-report.json
Get-Content .\hertzdrive-report.json -Raw | ConvertFrom-Json
```

Share the generated JSON report for analysis. Review it before sharing if you do not want to disclose hardware model or PnP instance identifiers.

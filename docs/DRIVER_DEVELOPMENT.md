# HertzDrive KMDF control driver — first prototype

## Scope

This milestone adds a real kernel-mode KMDF software driver project. It creates a named control device at \Device\HertzDrive and a DOS symbolic link at \\.\HertzDrive. The device is not enumerated as a disk and is not attached to any disk, SATA, AHCI, NVMe, or Storport device stack.

The first protocol exposes only two read-only requests:

- IOCTL_HERTZDRIVE_GET_VERSION
- IOCTL_HERTZDRIVE_GET_CAPABILITIES

The device object security descriptor grants access only to Local System and built-in Administrators. Requests with input payloads are rejected. Unknown IOCTLs are rejected. No physical-disk handles, raw I/O, vendor commands, registry tuning, or storage-stack interception are implemented.

This is a control-channel proof of concept, not an SSD performance driver and not a Storport miniport.

## Build requirements

- Windows 11 x64 development host.
- Visual Studio with Desktop development with C++.
- Matching Windows SDK and Windows Driver Kit (WDK).
- KMDF build support in MSBuild.

Microsoft requires the Windows SDK and WDK build numbers to match. For VS 2022, use the supported WDK 26100 line; for VS 2026, use the current WDK 28000 line. See the official [WDK download guidance](https://learn.microsoft.com/en-us/windows-hardware/drivers/download-the-wdk) and [WDK WinGet installation](https://learn.microsoft.com/en-us/windows-hardware/drivers/install-the-wdk-using-winget).

Build from a Visual Studio Developer PowerShell:

    msbuild .\driver\HertzDrive.vcxproj /m /p:Configuration=Release /p:Platform=x64

Expected output:

    .\bin\x64\Release\HertzDrive.sys

The driver project uses test signing. A successful build does not mean the driver is production-signed or safe to install on the host OS.

## User-mode client

The CMake project also builds hertzdrive-client. It can be built without loading the driver:

    cmake -S . -B build -A x64
    cmake --build build --config Release

After the driver is installed and running in a disposable test VM, run:

    .\build\Release\hertzdrive-client.exe --version
    .\build\Release\hertzdrive-client.exe --capabilities

The client only opens the named control device and sends the two documented read-only IOCTLs.

## Installation and testing

Do not install this prototype on the primary Windows installation. First use a disposable Hyper-V/VMware/VirtualBox VM with a snapshot and a recovery path. Enable test-signing only inside that VM, install the package using an elevated terminal, and inspect Code Integrity / System event logs if loading fails.

The INF is a development package for the non-PnP service. Review the generated catalog and package contents before installation. Do not use the INF to replace or modify storahci, stornvme, or any disk device driver.

## Next engineering gates

1. Build the .sys with the matching WDK and preserve the build log.
2. Run static driver analysis / Code Analysis where supported.
3. Validate load, IOCTL responses, unload, and repeated load/unload in a disposable VM.
4. Add a signed release pipeline only after the package passes those gates.
5. Design any future storage-stack integration as a separate driver project with a separate threat model and test matrix.

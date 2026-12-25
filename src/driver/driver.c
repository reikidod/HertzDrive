#include <ntddk.h>
#include <wdf.h>
#include <wdmsec.h>
#include "hertzdrive/protocol.h"

#define HERTZDRIVE_NT_DEVICE_NAME L"\\Device\\HertzDrive"
#define HERTZDRIVE_DOS_DEVICE_NAME L"\\DosDevices\\HertzDrive"
#define HERTZDRIVE_DEVICE_SDDL L"D:P(A;;GA;;;SY)(A;;GA;;;BA)"

static WDFDEVICE g_ControlDevice = WDF_NO_HANDLE;

DRIVER_INITIALIZE DriverEntry;
EVT_WDF_DRIVER_UNLOAD HertzDriveEvtDriverUnload;
EVT_WDF_IO_QUEUE_IO_DEVICE_CONTROL HertzDriveEvtIoDeviceControl;

static NTSTATUS
HertzDriveCreateControlDevice(
    _In_ WDFDRIVER Driver
)
{
    NTSTATUS status;
    PWDFDEVICE_INIT deviceInit = NULL;
    WDFDEVICE device = WDF_NO_HANDLE;
    WDF_OBJECT_ATTRIBUTES deviceAttributes;
    WDF_IO_QUEUE_CONFIG queueConfig;
    UNICODE_STRING deviceName;
    UNICODE_STRING symbolicLink;

    DECLARE_CONST_UNICODE_STRING(sddl, HERTZDRIVE_DEVICE_SDDL);
    DECLARE_CONST_UNICODE_STRING(ntName, HERTZDRIVE_NT_DEVICE_NAME);
    DECLARE_CONST_UNICODE_STRING(dosName, HERTZDRIVE_DOS_DEVICE_NAME);

    deviceInit = WdfControlDeviceInitAllocate(Driver, &sddl);
    if (deviceInit == NULL) {
        return STATUS_INSUFFICIENT_RESOURCES;
    }

    deviceName = ntName;
    status = WdfDeviceInitAssignName(deviceInit, &deviceName);
    if (!NT_SUCCESS(status)) {
        WdfDeviceInitFree(deviceInit);
        return status;
    }

    WdfDeviceInitSetCharacteristics(deviceInit, FILE_DEVICE_SECURE_OPEN, FALSE);
    WdfDeviceInitSetIoType(deviceInit, WdfDeviceIoBuffered);

    WDF_OBJECT_ATTRIBUTES_INIT(&deviceAttributes);
    status = WdfDeviceCreate(&deviceInit, &deviceAttributes, &device);
    if (!NT_SUCCESS(status)) {
        if (deviceInit != NULL) {
            WdfDeviceInitFree(deviceInit);
        }
        return status;
    }

    WDF_IO_QUEUE_CONFIG_INIT_DEFAULT_QUEUE(
        &queueConfig,
        WdfIoQueueDispatchSequential
    );
    queueConfig.EvtIoDeviceControl = HertzDriveEvtIoDeviceControl;

    status = WdfIoQueueCreate(
        device,
        &queueConfig,
        WDF_NO_OBJECT_ATTRIBUTES,
        WDF_NO_HANDLE
    );
    if (!NT_SUCCESS(status)) {
        WdfObjectDelete(device);
        return status;
    }

    symbolicLink = dosName;
    status = WdfDeviceCreateSymbolicLink(device, &symbolicLink);
    if (!NT_SUCCESS(status)) {
        WdfObjectDelete(device);
        return status;
    }

    g_ControlDevice = device;
    WdfControlFinishInitializing(device);
    return STATUS_SUCCESS;
}

VOID
HertzDriveEvtIoDeviceControl(
    _In_ WDFQUEUE Queue,
    _In_ WDFREQUEST Request,
    _In_ size_t OutputBufferLength,
    _In_ size_t InputBufferLength,
    _In_ ULONG IoControlCode
)
{
    UNREFERENCED_PARAMETER(Queue);

    NTSTATUS status;
    PVOID outputBuffer = NULL;
    size_t actualOutputLength = 0;

    if (InputBufferLength != 0) {
        WdfRequestComplete(Request, STATUS_INVALID_PARAMETER);
        return;
    }

    switch (IoControlCode) {
    case IOCTL_HERTZDRIVE_GET_VERSION:
    {
        PHERTZDRIVE_VERSION_INFO info = NULL;

        if (OutputBufferLength < sizeof(HERTZDRIVE_VERSION_INFO)) {
            WdfRequestCompleteWithInformation(
                Request,
                STATUS_BUFFER_TOO_SMALL,
                sizeof(HERTZDRIVE_VERSION_INFO)
            );
            return;
        }

        status = WdfRequestRetrieveOutputBuffer(
            Request,
            sizeof(HERTZDRIVE_VERSION_INFO),
            &outputBuffer,
            &actualOutputLength
        );
        if (!NT_SUCCESS(status)) {
            WdfRequestComplete(Request, status);
            return;
        }

        info = (PHERTZDRIVE_VERSION_INFO)outputBuffer;
        RtlZeroMemory(info, sizeof(*info));
        info->Size = sizeof(*info);
        info->ProtocolVersion = HERTZDRIVE_PROTOCOL_VERSION;
        info->Major = HERTZDRIVE_DRIVER_VERSION_MAJOR;
        info->Minor = HERTZDRIVE_DRIVER_VERSION_MINOR;
        info->Build = HERTZDRIVE_DRIVER_VERSION_BUILD;

        WdfRequestCompleteWithInformation(Request, STATUS_SUCCESS, sizeof(*info));
        return;
    }

    case IOCTL_HERTZDRIVE_GET_CAPABILITIES:
    {
        PHERTZDRIVE_CAPABILITIES caps = NULL;

        if (OutputBufferLength < sizeof(HERTZDRIVE_CAPABILITIES)) {
            WdfRequestCompleteWithInformation(
                Request,
                STATUS_BUFFER_TOO_SMALL,
                sizeof(HERTZDRIVE_CAPABILITIES)
            );
            return;
        }

        status = WdfRequestRetrieveOutputBuffer(
            Request,
            sizeof(HERTZDRIVE_CAPABILITIES),
            &outputBuffer,
            &actualOutputLength
        );
        if (!NT_SUCCESS(status)) {
            WdfRequestComplete(Request, status);
            return;
        }

        caps = (PHERTZDRIVE_CAPABILITIES)outputBuffer;
        RtlZeroMemory(caps, sizeof(*caps));
        caps->Size = sizeof(*caps);
        caps->ProtocolVersion = HERTZDRIVE_PROTOCOL_VERSION;
        caps->Flags =
            HERTZDRIVE_CAPABILITY_CONTROL_CHANNEL |
            HERTZDRIVE_CAPABILITY_READ_ONLY;

        WdfRequestCompleteWithInformation(Request, STATUS_SUCCESS, sizeof(*caps));
        return;
    }

    default:
        WdfRequestComplete(Request, STATUS_INVALID_DEVICE_REQUEST);
        return;
    }
}

VOID
HertzDriveEvtDriverUnload(
    _In_ WDFDRIVER Driver
)
{
    UNREFERENCED_PARAMETER(Driver);

    if (g_ControlDevice != WDF_NO_HANDLE) {
        WdfObjectDelete(g_ControlDevice);
        g_ControlDevice = WDF_NO_HANDLE;
    }
}

NTSTATUS
DriverEntry(
    _In_ PDRIVER_OBJECT DriverObject,
    _In_ PUNICODE_STRING RegistryPath
)
{
    NTSTATUS status;
    WDF_DRIVER_CONFIG config;
    WDFDRIVER driver = WDF_NO_HANDLE;

    WDF_DRIVER_CONFIG_INIT(&config, WDF_NO_EVENT_CALLBACK);
    config.DriverInitFlags = WdfDriverInitNonPnpDriver;
    config.EvtDriverUnload = HertzDriveEvtDriverUnload;

    status = WdfDriverCreate(
        DriverObject,
        RegistryPath,
        WDF_NO_OBJECT_ATTRIBUTES,
        &config,
        &driver
    );
    if (!NT_SUCCESS(status)) {
        return status;
    }

    return HertzDriveCreateControlDevice(driver);
}

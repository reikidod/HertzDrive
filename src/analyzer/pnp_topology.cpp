#include "pnp_topology.h"
#include "storage_inventory.h"

#include <Windows.h>
#include <cfgmgr32.h>
#include <setupapi.h>
#include <winioctl.h>
#include <ntddstor.h>
#include <vector>
#include <string>

#pragma comment(lib, "setupapi.lib")
#pragma comment(lib, "cfgmgr32.lib")

namespace {
constexpr GUID kDiskInterfaceGuid{ 0x53f56307, 0xb6bf, 0x11d0, { 0x94, 0xf2, 0x00, 0xa0, 0xc9, 0x1e, 0xfb, 0x8b } };

std::wstring ReadDeviceProperty(HDEVINFO set, SP_DEVINFO_DATA& device, DWORD property) {
    DWORD type = 0;
    DWORD required = 0;
    SetupDiGetDeviceRegistryPropertyW(set, &device, property, &type, nullptr, 0, &required);
    if (GetLastError() != ERROR_INSUFFICIENT_BUFFER || required == 0) return {};
    std::vector<BYTE> buffer(required + sizeof(wchar_t), 0);
    if (!SetupDiGetDeviceRegistryPropertyW(set, &device, property, &type,
            buffer.data(), static_cast<DWORD>(buffer.size()), nullptr)) return {};
    if (type == REG_MULTI_SZ) {
        const auto* value = reinterpret_cast<const wchar_t*>(buffer.data());
        return value[0] ? std::wstring(value) : std::wstring{};
    }
    if (type != REG_SZ && type != REG_EXPAND_SZ) return {};
    return reinterpret_cast<const wchar_t*>(buffer.data());
}

std::wstring GetInstanceId(DEVINST node) {
    ULONG length = 0;
    if (CM_Get_Device_ID_Size(&length, node, 0) != CR_SUCCESS || length == 0) return {};
    std::vector<wchar_t> buffer(static_cast<size_t>(length) + 1, L'\0');
    if (CM_Get_Device_IDW(node, buffer.data(), static_cast<ULONG>(buffer.size()), 0) != CR_SUCCESS) return {};
    return buffer.data();
}

void CollectAncestors(DEVINST node, std::vector<std::wstring>& result) {
    DEVINST current = node;
    for (unsigned int depth = 0; depth < 8; ++depth) {
        DEVINST parent = 0;
        if (CM_Get_Parent(&parent, current, 0) != CR_SUCCESS) break;
        auto id = GetInstanceId(parent);
        if (id.empty()) break;
        result.push_back(std::move(id));
        current = parent;
    }
}
}

void EnrichDiskPnpTopology(std::vector<DiskInfo>& disks) {
    const HDEVINFO set = SetupDiGetClassDevsW(&kDiskInterfaceGuid, nullptr, nullptr,
                                               DIGCF_PRESENT | DIGCF_DEVICEINTERFACE);
    if (set == INVALID_HANDLE_VALUE) return;

    for (DWORD member = 0;; ++member) {
        SP_DEVICE_INTERFACE_DATA interfaceData{};
        interfaceData.cbSize = sizeof(interfaceData);
        if (!SetupDiEnumDeviceInterfaces(set, nullptr, &kDiskInterfaceGuid, member, &interfaceData)) {
            if (GetLastError() == ERROR_NO_MORE_ITEMS) break;
            continue;
        }

        DWORD required = 0;
        SetupDiGetDeviceInterfaceDetailW(set, &interfaceData, nullptr, 0, &required, nullptr);
        if (GetLastError() != ERROR_INSUFFICIENT_BUFFER || required < sizeof(SP_DEVICE_INTERFACE_DETAIL_DATA_W)) continue;

        std::vector<BYTE> detailBuffer(required, 0);
        auto* detail = reinterpret_cast<SP_DEVICE_INTERFACE_DETAIL_DATA_W*>(detailBuffer.data());
        detail->cbSize = sizeof(SP_DEVICE_INTERFACE_DETAIL_DATA_W);
        SP_DEVINFO_DATA device{};
        device.cbSize = sizeof(device);
        if (!SetupDiGetDeviceInterfaceDetailW(set, &interfaceData, detail, required, nullptr, &device)) continue;

        HANDLE handle = CreateFileW(detail->DevicePath, 0, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                    nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (handle == INVALID_HANDLE_VALUE) continue;

        STORAGE_DEVICE_NUMBER number{};
        DWORD bytes = 0;
        const BOOL queried = DeviceIoControl(handle, IOCTL_STORAGE_GET_DEVICE_NUMBER,
            nullptr, 0, &number, sizeof(number), &bytes, nullptr);
        CloseHandle(handle);
        if (!queried || bytes < sizeof(number) || number.DeviceType != FILE_DEVICE_DISK) continue;

        for (auto& disk : disks) {
            if (disk.deviceIndex != number.DeviceNumber) continue;
            disk.pnpAvailable = true;
            disk.deviceInstanceId = GetInstanceId(device.DevInst);
            disk.deviceDescription = ReadDeviceProperty(set, device, SPDRP_DEVICEDESC);
            disk.driverService = ReadDeviceProperty(set, device, SPDRP_SERVICE);
            disk.driverKey = ReadDeviceProperty(set, device, SPDRP_DRIVER);
            disk.manufacturer = ReadDeviceProperty(set, device, SPDRP_MFG);
            disk.enumerator = ReadDeviceProperty(set, device, SPDRP_ENUMERATOR_NAME);
            CollectAncestors(device.DevInst, disk.parentInstanceIds);
            break;
        }
    }

    SetupDiDestroyDeviceInfoList(set);
}

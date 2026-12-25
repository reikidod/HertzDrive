#include <Windows.h>

#include <iomanip>
#include <iostream>
#include <string_view>

#include "hertzdrive/protocol.h"

namespace {
constexpr wchar_t kDevicePath[] = L"\\\\.\\HertzDrive";

bool ReadIoctl(HANDLE device, DWORD code, void* output, DWORD outputSize)
{
    DWORD bytesReturned = 0;
    return DeviceIoControl(
        device,
        code,
        nullptr,
        0,
        output,
        outputSize,
        &bytesReturned,
        nullptr
    ) != FALSE;
}

void PrintUsage()
{
    std::wcout << L"HertzDrive client 0.1\n"
                  L"Usage: hertzdrive-client.exe [--version|--capabilities]\n";
}
}

int wmain(int argc, wchar_t** argv)
{
    const std::wstring_view command = argc > 1 ? argv[1] : L"--version";
    if (command != L"--version" && command != L"--capabilities") {
        PrintUsage();
        return 2;
    }

    HANDLE device = CreateFileW(
        kDevicePath,
        GENERIC_READ,
        FILE_SHARE_READ | FILE_SHARE_WRITE,
        nullptr,
        OPEN_EXISTING,
        FILE_ATTRIBUTE_NORMAL,
        nullptr
    );

    if (device == INVALID_HANDLE_VALUE) {
        const DWORD error = GetLastError();
        std::wcerr << L"Cannot open HertzDrive control device. Win32 error: "
                   << error << L"\n";
        std::wcerr << L"Is the test driver installed and running?\n";
        return 1;
    }

    int result = 0;
    if (command == L"--version") {
        HERTZDRIVE_VERSION_INFO info{};
        if (!ReadIoctl(device, IOCTL_HERTZDRIVE_GET_VERSION, &info, sizeof(info))) {
            std::wcerr << L"GET_VERSION failed. Win32 error: " << GetLastError() << L"\n";
            result = 1;
        } else {
            std::wcout << L"HertzDrive kernel driver "
                       << info.Major << L"." << info.Minor << L"." << info.Build
                       << L" (protocol " << info.ProtocolVersion << L")\n";
        }
    } else {
        HERTZDRIVE_CAPABILITIES caps{};
        if (!ReadIoctl(device, IOCTL_HERTZDRIVE_GET_CAPABILITIES, &caps, sizeof(caps))) {
            std::wcerr << L"GET_CAPABILITIES failed. Win32 error: "
                       << GetLastError() << L"\n";
            result = 1;
        } else {
            std::wcout << L"Protocol: " << caps.ProtocolVersion << L"\n"
                       << L"Flags: 0x" << std::hex << std::uppercase
                       << std::setw(8) << std::setfill(L'0') << caps.Flags << L"\n"
                       << L"Control channel: "
                       << ((caps.Flags & HERTZDRIVE_CAPABILITY_CONTROL_CHANNEL) ? L"yes" : L"no")
                       << L"\nRead-only protocol: "
                       << ((caps.Flags & HERTZDRIVE_CAPABILITY_READ_ONLY) ? L"yes" : L"no")
                       << L"\n";
        }
    }

    CloseHandle(device);
    return result;
}

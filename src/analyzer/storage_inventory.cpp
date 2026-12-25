#include "storage_inventory.h"
#include <Windows.h>
#include <winioctl.h>
#include <ntdddisk.h>
#include <ntddstor.h>
#include <vector>
#include <utility>

namespace {
constexpr unsigned int kMaxPhysicalDisks = 128;
constexpr DWORD kQueryBufferSize = 64 * 1024;

std::wstring BusTypeName(STORAGE_BUS_TYPE bus) {
 switch (bus) {
 case BusTypeScsi: return L"SCSI (Windows-reported)";
 case BusTypeAtapi: return L"ATAPI";
 case BusTypeAta: return L"ATA";
 case BusType1394: return L"IEEE-1394";
 case BusTypeSsa: return L"SSA";
 case BusTypeFibre: return L"Fibre Channel";
 case BusTypeUsb: return L"USB";
 case BusTypeRAID: return L"RAID";
 case BusTypeiScsi: return L"iSCSI";
 case BusTypeSas: return L"SAS";
 case BusTypeSata: return L"SATA";
 case BusTypeSd: return L"SD";
 case BusTypeMmc: return L"MMC";
 case BusTypeVirtual: return L"Virtual";
 case BusTypeFileBackedVirtual: return L"File-backed virtual";
 case BusTypeSpaces: return L"Storage Spaces";
 case BusTypeNvme: return L"NVMe";
 default: return L"Unknown";
 }
}

std::wstring AnsiToWide(const char* text, size_t length) {
 if (!text || length == 0) return {};
 const int needed = MultiByteToWideChar(CP_ACP, 0, text, static_cast<int>(length), nullptr, 0);
 if (needed <= 0) return {};
 std::wstring out(static_cast<size_t>(needed), L'\\0');
 MultiByteToWideChar(CP_ACP, 0, text, static_cast<int>(length), out.data(), needed);
 return out;
}

std::wstring ReadDescriptorString(const STORAGE_DEVICE_DESCRIPTOR* desc, DWORD returned, DWORD offset) {
 if (!desc || offset == 0 || offset >= returned) return {};
 const auto* start = reinterpret_cast<const char*>(desc) + offset;
 const size_t remaining = static_cast<size_t>(returned - offset);
 size_t length = 0;
 while (length < remaining && start[length] != '\\0') ++length;
 if (length == remaining) return {};
 return AnsiToWide(start, length);
}

bool QueryProperty(HANDLE handle, STORAGE_PROPERTY_ID property, std::vector<BYTE>& buffer, DWORD& returned, DWORD& error) {
 STORAGE_PROPERTY_QUERY query{};
 query.PropertyId = property;
 query.QueryType = PropertyStandardQuery;
 buffer.assign(kQueryBufferSize, 0);
 returned = 0;
 if (!DeviceIoControl(handle, IOCTL_STORAGE_QUERY_PROPERTY, &query, sizeof(query),
                      buffer.data(), static_cast<DWORD>(buffer.size()), &returned, nullptr)) {
  error = GetLastError(); buffer.clear(); return false;
 }
 if (returned < sizeof(STORAGE_DESCRIPTOR_HEADER)) {
  error = ERROR_INVALID_DATA; buffer.clear(); return false;
 }
 const auto* header = reinterpret_cast<const STORAGE_DESCRIPTOR_HEADER*>(buffer.data());
 if (header->Size < sizeof(STORAGE_DESCRIPTOR_HEADER) || header->Size > returned) {
  error = ERROR_INVALID_DATA; buffer.clear(); return false;
 }
 buffer.resize(header->Size);
 returned = header->Size;
 error = ERROR_SUCCESS;
 return true;
}
}

std::vector<DiskInfo> EnumeratePhysicalDisks() {
 std::vector<DiskInfo> disks;
 for (unsigned int index = 0; index < kMaxPhysicalDisks; ++index) {
  const std::wstring path = L"\\\\.\\PhysicalDrive" + std::to_wstring(index);
  HANDLE handle = CreateFileW(path.c_str(), 0, FILE_SHARE_READ | FILE_SHARE_WRITE,
                              nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (handle == INVALID_HANDLE_VALUE) continue;

  DiskInfo info{};
  info.deviceIndex = index;

  std::vector<BYTE> deviceBuffer;
  DWORD deviceReturned = 0, deviceError = ERROR_SUCCESS;
  if (QueryProperty(handle, StorageDeviceProperty, deviceBuffer, deviceReturned, deviceError)) {
   const auto* desc = reinterpret_cast<const STORAGE_DEVICE_DESCRIPTOR*>(deviceBuffer.data());
   if (desc->Version >= sizeof(STORAGE_DEVICE_DESCRIPTOR) &&
       desc->Size >= sizeof(STORAGE_DEVICE_DESCRIPTOR) && desc->Size <= deviceReturned) {
    info.deviceDescriptorAvailable = true;
    info.vendor = ReadDescriptorString(desc, deviceReturned, desc->VendorIdOffset);
    info.model = ReadDescriptorString(desc, deviceReturned, desc->ProductIdOffset);
    info.revision = ReadDescriptorString(desc, deviceReturned, desc->ProductRevisionOffset);
    info.busType = BusTypeName(desc->BusType);
    info.removable = desc->RemovableMedia != FALSE;
   } else info.deviceQueryError = ERROR_INVALID_DATA;
  } else info.deviceQueryError = deviceError;

  std::vector<BYTE> adapterBuffer;
  DWORD adapterReturned = 0, adapterError = ERROR_SUCCESS;
  if (QueryProperty(handle, StorageAdapterProperty, adapterBuffer, adapterReturned, adapterError)) {
   const auto* desc = reinterpret_cast<const STORAGE_ADAPTER_DESCRIPTOR*>(adapterBuffer.data());
   if (desc->Version >= sizeof(STORAGE_ADAPTER_DESCRIPTOR) &&
       desc->Size >= sizeof(STORAGE_ADAPTER_DESCRIPTOR) && desc->Size <= adapterReturned) {
    info.adapterDescriptorAvailable = true;
    info.maxTransferLength = desc->MaximumTransferLength;
    info.maxPhysicalPages = desc->MaximumPhysicalPages;
    info.alignmentMask = desc->AlignmentMask;
   } else info.adapterQueryError = ERROR_INVALID_DATA;
  } else info.adapterQueryError = adapterError;

  GET_LENGTH_INFORMATION lengthInfo{};
  DWORD bytesReturned = 0;
  if (DeviceIoControl(handle, IOCTL_DISK_GET_LENGTH_INFO, nullptr, 0,
                      &lengthInfo, sizeof(lengthInfo), &bytesReturned, nullptr) &&
      bytesReturned >= sizeof(lengthInfo) && lengthInfo.Length.QuadPart >= 0) {
   info.sizeBytes = static_cast<std::uint64_t>(lengthInfo.Length.QuadPart);
  } else info.capacityQueryError = GetLastError();

  CloseHandle(handle);
  disks.push_back(std::move(info));
 }
 return disks;
}

std::wstring JsonEscape(const std::wstring& value) {
 std::wstring out;
 for (wchar_t ch : value) {
  switch (ch) {
  case L'\\': out += L"\\\\"; break;
  case L'"': out += L"\\\""; break;
  case L'\n': out += L"\\n"; break;
  case L'\r': out += L"\\r"; break;
  case L'\t': out += L"\\t"; break;
  default: if (ch < 0x20) out += L' '; else out += ch;
  }
 }
 return out;
}

std::string ToUtf8(const std::wstring& value) {
 if (value.empty()) return {};
 const int size = WideCharToMultiByte(CP_UTF8, 0, value.data(), static_cast<int>(value.size()), nullptr, 0, nullptr, nullptr);
 if (size <= 0) return {};
 std::string result(static_cast<size_t>(size), '\\0');
 WideCharToMultiByte(CP_UTF8, 0, value.data(), static_cast<int>(value.size()), result.data(), size, nullptr, nullptr);
 return result;
}

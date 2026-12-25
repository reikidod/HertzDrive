#pragma once
#include <cstdint>
#include <string>
#include <vector>
struct DiskInfo {
 unsigned int deviceIndex{};
 std::wstring model, vendor, revision, busType;
 std::uint64_t sizeBytes{};
 bool removable{}, deviceDescriptorAvailable{}, adapterDescriptorAvailable{};
 unsigned int maxTransferLength{}, maxPhysicalPages{}, alignmentMask{};
 unsigned long deviceQueryError{}, adapterQueryError{}, capacityQueryError{};
 bool pnpAvailable{};
 std::wstring deviceInstanceId, deviceDescription, driverService, driverKey, manufacturer, enumerator;
 std::vector<std::wstring> parentInstanceIds;
};
std::vector<DiskInfo> EnumeratePhysicalDisks();
std::wstring JsonEscape(const std::wstring& value);
std::string ToUtf8(const std::wstring& value);

#include "storage_inventory.h"
#include "pnp_topology.h"
#include <Windows.h>
#include <fstream>
#include <iostream>
#include <string>
#include <vector>

namespace {
void PrintUsage() {
 std::wcout << L"HertzDrive Analyzer 0.1.0\nUsage: hertzdrive-analyzer.exe [--json <path>]\n";
}
std::wstring MakeJson(const std::vector<DiskInfo>& disks) {
 std::wstring json = L"{\n  \"product\": \"HertzDrive\",\n  \"version\": \"0.1.0\",\n  \"mode\": \"read-only\",\n  \"disks\": [";
 for (size_t i = 0; i < disks.size(); ++i) {
  const auto& d = disks[i];
  json += L"\n    {\n";
  json += L"      \"index\": " + std::to_wstring(d.deviceIndex) + L",\n";
  json += L"      \"model\": \"" + JsonEscape(d.model) + L"\",\n";
  json += L"      \"vendor\": \"" + JsonEscape(d.vendor) + L"\",\n";
  json += L"      \"revision\": \"" + JsonEscape(d.revision) + L"\",\n";
  json += L"      \"bus\": \"" + JsonEscape(d.busType) + L"\",\n";
  json += L"      \"size_bytes\": " + std::to_wstring(d.sizeBytes) + L",\n";
  json += L"      \"removable\": " + std::wstring(d.removable ? L"true" : L"false") + L",\n";
  json += L"      \"device_descriptor_available\": " + std::wstring(d.deviceDescriptorAvailable ? L"true" : L"false") + L",\n";
  json += L"      \"adapter_descriptor_available\": " + std::wstring(d.adapterDescriptorAvailable ? L"true" : L"false") + L",\n";
  json += L"      \"max_transfer_length\": " + std::to_wstring(d.maxTransferLength) + L",\n";
  json += L"      \"max_physical_pages\": " + std::to_wstring(d.maxPhysicalPages) + L",\n";
  json += L"      \"alignment_mask\": " + std::to_wstring(d.alignmentMask) + L",\n";
  json += L"      \"device_query_error\": " + std::to_wstring(d.deviceQueryError) + L",\n";
  json += L"      \"adapter_query_error\": " + std::to_wstring(d.adapterQueryError) + L",\n";
  json += L"      \"capacity_query_error\": " + std::to_wstring(d.capacityQueryError) + L",\n";
  json += L"      \"pnp_available\": " + std::wstring(d.pnpAvailable ? L"true" : L"false") + L",\n";
  json += L"      \"device_instance_id\": \"" + JsonEscape(d.deviceInstanceId) + L"\",\n";
  json += L"      \"device_description\": \"" + JsonEscape(d.deviceDescription) + L"\",\n";
  json += L"      \"driver_service\": \"" + JsonEscape(d.driverService) + L"\",\n";
  json += L"      \"driver_key\": \"" + JsonEscape(d.driverKey) + L"\",\n";
  json += L"      \"manufacturer\": \"" + JsonEscape(d.manufacturer) + L"\",\n";
  json += L"      \"enumerator\": \"" + JsonEscape(d.enumerator) + L"\",\n";
  json += L"      \"parent_instance_ids\": [";
  for (size_t p = 0; p < d.parentInstanceIds.size(); ++p) {
   if (p) json += L", ";
   json += L"\"" + JsonEscape(d.parentInstanceIds[p]) + L"\"";
  }
  json += L"]\n";
  json += L"    }";
  if (i + 1 < disks.size()) json += L",";
 }
 json += L"\n  ]\n}\n";
 return json;
}
}
int wmain(int argc, wchar_t** argv) {
 std::wstring outputPath;
 for (int i = 1; i < argc; ++i) {
  const std::wstring arg = argv[i];
  if (arg == L"--help" || arg == L"-h") { PrintUsage(); return 0; }
  if (arg == L"--json" && i + 1 < argc) { outputPath = argv[++i]; continue; }
  PrintUsage(); return 2;
 }
 auto disks = EnumeratePhysicalDisks();
 EnrichDiskPnpTopology(disks);
 const auto json = MakeJson(disks);
 if (outputPath.empty()) std::wcout << json;
 else {
  const auto utf8 = ToUtf8(json);
  std::ofstream file(outputPath, std::ios::binary);
  if (!file) { std::wcerr << L"Cannot open output file: " << outputPath << L"\n"; return 3; }
  file.write(utf8.data(), static_cast<std::streamsize>(utf8.size()));
  if (!file.good()) { std::wcerr << L"Failed writing JSON report.\n"; return 4; }
  std::wcout << L"Report saved: " << outputPath << L"\n";
 }
 return disks.empty() ? 1 : 0;
}

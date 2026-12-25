#pragma once
#include <string>
#include <vector>

struct DiskInfo;

void EnrichDiskPnpTopology(std::vector<DiskInfo>& disks);

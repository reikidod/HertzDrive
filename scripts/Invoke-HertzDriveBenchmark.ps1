[CmdletBinding()]
param(
    [ValidateSet('Quick','Full')][string]$Mode = 'Quick',
    [ValidatePattern('^[A-Za-z]$')][string]$DriveLetter,
    [string]$DiskSpdPath,
    [string]$TestFile,
    [string]$ReportsRoot = (Join-Path $PSScriptRoot '..\Reports'),
    [switch]$AllowWrites,
    [switch]$SelfTest
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function ConvertFrom-DiskSpdOutput {
 param([string[]]$Lines)
 $totalLine=$Lines|Where-Object{$_ -match '^\s*total:\s+\d+'}|Select-Object -Last 1
 if(-not $totalLine -or $totalLine -notmatch '^\s*total:\s+(\d+)\s*\|\s*(\d+)\s*\|\s*([\d.]+)\s*\|\s*([\d.]+)\s*\|\s*([\d.]+)'){throw 'DiskSpd output did not contain a recognizable Total IO row.'}
 $r=[ordered]@{Bytes=[int64]$Matches[1];Iops=[double]$Matches[4];MiBPerSec=[double]$Matches[3];AverageLatencyMs=[double]$Matches[5];P50Ms=$null;P95Ms=$null;P99Ms=$null;P999Ms=$null;MaxLatencyMs=$null}
 foreach($line in $Lines){if($line -match '^\s*(50th|95th|99th|3-nines|max)\s*\|\s*N/A\s*\|\s*([\d.]+)'){$v=[double]$Matches[2];switch($Matches[1]){'50th'{$r.P50Ms=$v}'95th'{$r.P95Ms=$v}'99th'{$r.P99Ms=$v}'3-nines'{$r.P999Ms=$v}'max'{$r.MaxLatencyMs=$v}}}}
 [pscustomobject]$r
}
if($SelfTest){
 $fixture=@('total:        2649628672 |       646882 |      84.23 |   21562.71 |    0.046 |     0.423','    50th |        N/A |      0.040 |      0.040','    95th |        N/A |      0.075 |      0.075','    99th |        N/A |      0.080 |      0.080','3-nines |        N/A |      0.167 |      0.167','    max |        N/A |    246.835 |    246.835')
 $p=ConvertFrom-DiskSpdOutput $fixture
 if($p.Iops -ne 21562.71 -or $p.P99Ms -ne 0.080 -or $p.Bytes -ne 2649628672){throw 'Parser self-test failed.'}
 Write-Host 'Parser self-test passed.';exit 0
}
if([string]::IsNullOrWhiteSpace($DriveLetter)){throw 'DriveLetter is required.'}
if([string]::IsNullOrWhiteSpace($DiskSpdPath)){throw 'DiskSpdPath is required.'}
if(!(Test-Path -LiteralPath $DiskSpdPath -PathType Leaf)){throw "DiskSpd executable not found: $DiskSpdPath"}
$DiskSpdPath=(Resolve-Path -LiteralPath $DiskSpdPath).Path
$letter=$DriveLetter.ToUpperInvariant()
$volume=Get-Volume -DriveLetter $letter -ErrorAction Stop
$partition=Get-Partition -DriveLetter $letter -ErrorAction Stop
$osLetter=(Get-CimInstance Win32_OperatingSystem).SystemDrive.TrimEnd(':').ToUpperInvariant()
if($letter -eq $osLetter -or $partition.IsBoot -or $partition.IsSystem){throw "Refusing to benchmark the Windows/boot/system volume ($($letter):)."}
if($volume.DriveType -notin @('Fixed',3)){throw 'Only fixed local volumes are supported.'}
if($Mode -eq 'Full' -and !$AllowWrites){throw 'Full mode writes to the selected SSD. Re-run with -AllowWrites after reviewing the safety warning.'}
if([string]::IsNullOrWhiteSpace($TestFile)){$TestFile=Join-Path (Join-Path "$($letter):\" 'HertzDriveTest') 'benchmark.dat'}
$testDir=Split-Path -Parent $TestFile
$root=[IO.Path]::GetPathRoot([IO.Path]::GetFullPath($TestFile))
if($root.Substring(0,1).ToUpperInvariant() -ne $letter){throw 'TestFile must be located on the selected drive.'}
if(!(Test-Path -LiteralPath $testDir)){New-Item -ItemType Directory -Path $testDir -Force|Out-Null}
if($Mode -eq 'Quick' -and !(Test-Path -LiteralPath $TestFile -PathType Leaf)){throw "Quick mode is read-only and requires an existing test file: $TestFile. Run Full mode once to create it."}
if($Mode -eq 'Full' -and $volume.SizeRemaining -lt 12GB){throw "Full mode requires at least 12 GB free; available: $([math]::Round($volume.SizeRemaining/1GB,2)) GB."}
if($Mode -eq 'Quick' -and (Get-Item -LiteralPath $TestFile).Length -lt 8GB){throw 'Quick mode requires a test file of at least 8 GiB.'}
$stamp=Get-Date -Format 'yyyy-MM-dd_HHmmss'
$runDir=Join-Path (Join-Path $ReportsRoot "$($letter)_$(($volume.FileSystemLabel -replace '[^A-Za-z0-9_-]','_'))") $stamp
$rawDir=Join-Path $runDir 'raw';New-Item -ItemType Directory -Path $rawDir -Force|Out-Null
$logPath=Join-Path $runDir 'benchmark.log'
$results=[System.Collections.Generic.List[object]]::new();$started=Get-Date;$overallStatus='running'
function Write-RunLog([string]$Message){$line="[$(Get-Date -Format o)] $Message";Add-Content -LiteralPath $logPath -Value $line -Encoding utf8;Write-Host $line}
try{
 Write-RunLog "HertzDrive benchmark started. Mode=$Mode Drive=$($letter): TestFile=$TestFile"
 Write-RunLog "DiskSpd=$DiskSpdPath"
 Write-RunLog 'File-based I/O only; raw PhysicalDrive access is not used.'
 $tests=if($Mode -eq 'Quick'){
  @(@{Name='sequential_read';Args=@('-b128K','-s','-w0','-t1','-o1')},@{Name='random_read_qd1';Args=@('-b4K','-r','-w0','-t1','-o1')},@{Name='random_read_qd4';Args=@('-b4K','-r','-w0','-t1','-o4')},@{Name='random_read_qd8';Args=@('-b4K','-r','-w0','-t1','-o8')})
 }else{
  @(@{Name='sequential_write';Args=@('-c8G','-b128K','-s','-w100','-t1','-o1')},@{Name='sequential_read';Args=@('-b128K','-s','-w0','-t1','-o1')},@{Name='random_read_qd1';Args=@('-b4K','-r','-w0','-t1','-o1')},@{Name='random_read_qd4';Args=@('-b4K','-r','-w0','-t1','-o4')},@{Name='random_read_qd8';Args=@('-b4K','-r','-w0','-t1','-o8')},@{Name='random_write_qd1';Args=@('-b4K','-r','-w100','-t1','-o1')})
 }
 $i=0
 foreach($test in $tests){
  $i++;Write-RunLog "[$i/$($tests.Count)] Starting $($test.Name)"
  $rawPath=Join-Path $rawDir "$($test.Name).txt"
  $arguments=@($test.Args)+@('-W5','-d30','-L','-Su',$TestFile)
  $output=@(& $DiskSpdPath @arguments 2>&1|ForEach-Object{"$_"})
  $exitCode=$LASTEXITCODE
  $output|Set-Content -LiteralPath $rawPath -Encoding utf8
  if($exitCode -ne 0){throw "DiskSpd failed for $($test.Name), exit code $exitCode. See $rawPath"}
  $p=ConvertFrom-DiskSpdOutput $output
  $results.Add([pscustomobject]@{Name=$test.Name;Status='completed';Bytes=$p.Bytes;Iops=$p.Iops;MiBPerSec=$p.MiBPerSec;AverageLatencyMs=$p.AverageLatencyMs;P50Ms=$p.P50Ms;P95Ms=$p.P95Ms;P99Ms=$p.P99Ms;P999Ms=$p.P999Ms;MaxLatencyMs=$p.MaxLatencyMs;RawFile="raw/$($test.Name).txt"})
  Write-RunLog ("Completed {0}: {1:N2} MiB/s, {2:N2} IOPS, avg {3:N3} ms" -f $test.Name,$p.MiBPerSec,$p.Iops,$p.AverageLatencyMs)
 }
 $overallStatus='completed'
}catch{$overallStatus='failed';Write-RunLog "ERROR: $($_.Exception.Message)";throw}
finally{
 $finished=Get-Date
 $report=[ordered]@{Product='HertzDrive';SchemaVersion=1;Mode=$Mode;Status=$overallStatus;StartedAt=$started.ToString('o');FinishedAt=$finished.ToString('o');DurationSeconds=[math]::Round(($finished-$started).TotalSeconds,2);DriveLetter=$letter;VolumeLabel=$volume.FileSystemLabel;FileSystem=$volume.FileSystem;TestFile=$TestFile;DiskSpdPath=$DiskSpdPath;Safety=@{FileBasedOnly=$true;RawPhysicalDriveAccess=$false;WritesEnabled=($Mode -eq 'Full')};Tests=@($results)}
 $report|ConvertTo-Json -Depth 8|Set-Content -LiteralPath (Join-Path $runDir 'report.json') -Encoding utf8
 if($results.Count -gt 0){
  $results|Export-Csv -LiteralPath (Join-Path $runDir 'summary.csv') -NoTypeInformation -Encoding utf8
  $rows=($results|ForEach-Object{"<tr><td>$($_.Name)</td><td>$($_.MiBPerSec)</td><td>$($_.Iops)</td><td>$($_.AverageLatencyMs)</td><td>$($_.P99Ms)</td><td>$($_.MaxLatencyMs)</td></tr>"}) -join [Environment]::NewLine
  $html="<!doctype html><html><head><meta charset='utf-8'><title>HertzDrive report</title><style>body{font:15px Segoe UI,sans-serif;max-width:1100px;margin:40px auto;padding:0 20px;background:#101722;color:#e8eef7}table{width:100%;border-collapse:collapse}td,th{padding:10px;border-bottom:1px solid #344256;text-align:left}th{color:#8fc9ff}</style></head><body><h1>HertzDrive benchmark</h1><p>Drive $($letter): - Mode $Mode - Status $overallStatus</p><table><thead><tr><th>Test</th><th>MiB/s</th><th>IOPS</th><th>Avg ms</th><th>p99 ms</th><th>Max ms</th></tr></thead><tbody>$rows</tbody></table><p>Raw DiskSpd output is stored in the raw folder.</p></body></html>"
  Set-Content -LiteralPath (Join-Path $runDir 'summary.html') -Value $html -Encoding utf8
 }
 Write-Host "Report directory: $runDir";Write-Host "Final status: $overallStatus"
}
)][string]$DriveLetter,
 [Parameter(Mandatory=$true)][string]$DiskSpdPath,
 [string]$TestFile,[string]$ReportsRoot=(Join-Path $PSScriptRoot '..\Reports'),
 [switch]$AllowWrites,[switch]$SelfTest
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function ConvertFrom-DiskSpdOutput {
 param([string[]]$Lines)
 $totalLine=$Lines|Where-Object{$_ -match '^\s*total:\s+\d+'}|Select-Object -Last 1
 if(-not $totalLine -or $totalLine -notmatch '^\s*total:\s+(\d+)\s*\|\s*(\d+)\s*\|\s*([\d.]+)\s*\|\s*([\d.]+)\s*\|\s*([\d.]+)'){throw 'DiskSpd output did not contain a recognizable Total IO row.'}
 $r=[ordered]@{Bytes=[int64]$Matches[1];Iops=[double]$Matches[4];MiBPerSec=[double]$Matches[3];AverageLatencyMs=[double]$Matches[5];P50Ms=$null;P95Ms=$null;P99Ms=$null;P999Ms=$null;MaxLatencyMs=$null}
 foreach($line in $Lines){if($line -match '^\s*(50th|95th|99th|3-nines|max)\s*\|\s*N/A\s*\|\s*([\d.]+)'){$v=[double]$Matches[2];switch($Matches[1]){'50th'{$r.P50Ms=$v}'95th'{$r.P95Ms=$v}'99th'{$r.P99Ms=$v}'3-nines'{$r.P999Ms=$v}'max'{$r.MaxLatencyMs=$v}}}}
 [pscustomobject]$r
}
if($SelfTest){
 $fixture=@('total:        2649628672 |       646882 |      84.23 |   21562.71 |    0.046 |     0.423','    50th |        N/A |      0.040 |      0.040','    95th |        N/A |      0.075 |      0.075','    99th |        N/A |      0.080 |      0.080','3-nines |        N/A |      0.167 |      0.167','    max |        N/A |    246.835 |    246.835')
 $p=ConvertFrom-DiskSpdOutput $fixture
 if($p.Iops -ne 21562.71 -or $p.P99Ms -ne 0.080 -or $p.Bytes -ne 2649628672){throw 'Parser self-test failed.'}
 Write-Host 'Parser self-test passed.';exit 0
}
if(!(Test-Path -LiteralPath $DiskSpdPath -PathType Leaf)){throw "DiskSpd executable not found: $DiskSpdPath"}
$DiskSpdPath=(Resolve-Path -LiteralPath $DiskSpdPath).Path
$letter=$DriveLetter.ToUpperInvariant()
$volume=Get-Volume -DriveLetter $letter -ErrorAction Stop
$partition=Get-Partition -DriveLetter $letter -ErrorAction Stop
$osLetter=(Get-CimInstance Win32_OperatingSystem).SystemDrive.TrimEnd(':').ToUpperInvariant()
if($letter -eq $osLetter -or $partition.IsBoot -or $partition.IsSystem){throw "Refusing to benchmark the Windows/boot/system volume ($($letter):)."}
if($volume.DriveType -notin @('Fixed',3)){throw 'Only fixed local volumes are supported.'}
if($Mode -eq 'Full' -and !$AllowWrites){throw 'Full mode writes to the selected SSD. Re-run with -AllowWrites after reviewing the safety warning.'}
if([string]::IsNullOrWhiteSpace($TestFile)){$TestFile=Join-Path (Join-Path "$($letter):\" 'HertzDriveTest') 'benchmark.dat'}
$testDir=Split-Path -Parent $TestFile
$root=[IO.Path]::GetPathRoot([IO.Path]::GetFullPath($TestFile))
if($root.Substring(0,1).ToUpperInvariant() -ne $letter){throw 'TestFile must be located on the selected drive.'}
if(!(Test-Path -LiteralPath $testDir)){New-Item -ItemType Directory -Path $testDir -Force|Out-Null}
if($Mode -eq 'Quick' -and !(Test-Path -LiteralPath $TestFile -PathType Leaf)){throw "Quick mode is read-only and requires an existing test file: $TestFile. Run Full mode once to create it."}
if($Mode -eq 'Full' -and $volume.SizeRemaining -lt 12GB){throw "Full mode requires at least 12 GB free; available: $([math]::Round($volume.SizeRemaining/1GB,2)) GB."}
if($Mode -eq 'Quick' -and (Get-Item -LiteralPath $TestFile).Length -lt 8GB){throw 'Quick mode requires a test file of at least 8 GiB.'}
$stamp=Get-Date -Format 'yyyy-MM-dd_HHmmss'
$runDir=Join-Path (Join-Path $ReportsRoot "$($letter)_$(($volume.FileSystemLabel -replace '[^A-Za-z0-9_-]','_'))") $stamp
$rawDir=Join-Path $runDir 'raw';New-Item -ItemType Directory -Path $rawDir -Force|Out-Null
$logPath=Join-Path $runDir 'benchmark.log'
$results=[System.Collections.Generic.List[object]]::new();$started=Get-Date;$overallStatus='running'
function Write-RunLog([string]$Message){$line="[$(Get-Date -Format o)] $Message";Add-Content -LiteralPath $logPath -Value $line -Encoding utf8;Write-Host $line}
try{
 Write-RunLog "HertzDrive benchmark started. Mode=$Mode Drive=$($letter): TestFile=$TestFile"
 Write-RunLog "DiskSpd=$DiskSpdPath"
 Write-RunLog 'File-based I/O only; raw PhysicalDrive access is not used.'
 $tests=if($Mode -eq 'Quick'){
  @(@{Name='sequential_read';Args=@('-b128K','-s','-w0','-t1','-o1')},@{Name='random_read_qd1';Args=@('-b4K','-r','-w0','-t1','-o1')},@{Name='random_read_qd4';Args=@('-b4K','-r','-w0','-t1','-o4')},@{Name='random_read_qd8';Args=@('-b4K','-r','-w0','-t1','-o8')})
 }else{
  @(@{Name='sequential_write';Args=@('-c8G','-b128K','-s','-w100','-t1','-o1')},@{Name='sequential_read';Args=@('-b128K','-s','-w0','-t1','-o1')},@{Name='random_read_qd1';Args=@('-b4K','-r','-w0','-t1','-o1')},@{Name='random_read_qd4';Args=@('-b4K','-r','-w0','-t1','-o4')},@{Name='random_read_qd8';Args=@('-b4K','-r','-w0','-t1','-o8')},@{Name='random_write_qd1';Args=@('-b4K','-r','-w100','-t1','-o1')})
 }
 $i=0
 foreach($test in $tests){
  $i++;Write-RunLog "[$i/$($tests.Count)] Starting $($test.Name)"
  $rawPath=Join-Path $rawDir "$($test.Name).txt"
  $arguments=@($test.Args)+@('-W5','-d30','-L','-Su',$TestFile)
  $output=@(& $DiskSpdPath @arguments 2>&1|ForEach-Object{"$_"})
  $exitCode=$LASTEXITCODE
  $output|Set-Content -LiteralPath $rawPath -Encoding utf8
  if($exitCode -ne 0){throw "DiskSpd failed for $($test.Name), exit code $exitCode. See $rawPath"}
  $p=ConvertFrom-DiskSpdOutput $output
  $results.Add([pscustomobject]@{Name=$test.Name;Status='completed';Bytes=$p.Bytes;Iops=$p.Iops;MiBPerSec=$p.MiBPerSec;AverageLatencyMs=$p.AverageLatencyMs;P50Ms=$p.P50Ms;P95Ms=$p.P95Ms;P99Ms=$p.P99Ms;P999Ms=$p.P999Ms;MaxLatencyMs=$p.MaxLatencyMs;RawFile="raw/$($test.Name).txt"})
  Write-RunLog ("Completed {0}: {1:N2} MiB/s, {2:N2} IOPS, avg {3:N3} ms" -f $test.Name,$p.MiBPerSec,$p.Iops,$p.AverageLatencyMs)
 }
 $overallStatus='completed'
}catch{$overallStatus='failed';Write-RunLog "ERROR: $($_.Exception.Message)";throw}
finally{
 $finished=Get-Date
 $report=[ordered]@{Product='HertzDrive';SchemaVersion=1;Mode=$Mode;Status=$overallStatus;StartedAt=$started.ToString('o');FinishedAt=$finished.ToString('o');DurationSeconds=[math]::Round(($finished-$started).TotalSeconds,2);DriveLetter=$letter;VolumeLabel=$volume.FileSystemLabel;FileSystem=$volume.FileSystem;TestFile=$TestFile;DiskSpdPath=$DiskSpdPath;Safety=@{FileBasedOnly=$true;RawPhysicalDriveAccess=$false;WritesEnabled=($Mode -eq 'Full')};Tests=@($results)}
 $report|ConvertTo-Json -Depth 8|Set-Content -LiteralPath (Join-Path $runDir 'report.json') -Encoding utf8
 if($results.Count -gt 0){
  $results|Export-Csv -LiteralPath (Join-Path $runDir 'summary.csv') -NoTypeInformation -Encoding utf8
  $rows=($results|ForEach-Object{"<tr><td>$($_.Name)</td><td>$($_.MiBPerSec)</td><td>$($_.Iops)</td><td>$($_.AverageLatencyMs)</td><td>$($_.P99Ms)</td><td>$($_.MaxLatencyMs)</td></tr>"}) -join [Environment]::NewLine
  $html="<!doctype html><html><head><meta charset='utf-8'><title>HertzDrive report</title><style>body{font:15px Segoe UI,sans-serif;max-width:1100px;margin:40px auto;padding:0 20px;background:#101722;color:#e8eef7}table{width:100%;border-collapse:collapse}td,th{padding:10px;border-bottom:1px solid #344256;text-align:left}th{color:#8fc9ff}</style></head><body><h1>HertzDrive benchmark</h1><p>Drive $($letter): - Mode $Mode - Status $overallStatus</p><table><thead><tr><th>Test</th><th>MiB/s</th><th>IOPS</th><th>Avg ms</th><th>p99 ms</th><th>Max ms</th></tr></thead><tbody>$rows</tbody></table><p>Raw DiskSpd output is stored in the raw folder.</p></body></html>"
  Set-Content -LiteralPath (Join-Path $runDir 'summary.html') -Value $html -Encoding utf8
 }
 Write-Host "Report directory: $runDir";Write-Host "Final status: $overallStatus"
}
)][string]$DriveLetter,
 [string]$DiskSpdPath,
 [string]$TestFile,[string]$ReportsRoot=(Join-Path $PSScriptRoot '..\Reports'),
 [switch]$AllowWrites,[switch]$SelfTest
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function ConvertFrom-DiskSpdOutput {
 param([string[]]$Lines)
 $totalLine=$Lines|Where-Object{$_ -match '^\s*total:\s+\d+'}|Select-Object -Last 1
 if(-not $totalLine -or $totalLine -notmatch '^\s*total:\s+(\d+)\s*\|\s*(\d+)\s*\|\s*([\d.]+)\s*\|\s*([\d.]+)\s*\|\s*([\d.]+)'){throw 'DiskSpd output did not contain a recognizable Total IO row.'}
 $r=[ordered]@{Bytes=[int64]$Matches[1];Iops=[double]$Matches[4];MiBPerSec=[double]$Matches[3];AverageLatencyMs=[double]$Matches[5];P50Ms=$null;P95Ms=$null;P99Ms=$null;P999Ms=$null;MaxLatencyMs=$null}
 foreach($line in $Lines){if($line -match '^\s*(50th|95th|99th|3-nines|max)\s*\|\s*N/A\s*\|\s*([\d.]+)'){$v=[double]$Matches[2];switch($Matches[1]){'50th'{$r.P50Ms=$v}'95th'{$r.P95Ms=$v}'99th'{$r.P99Ms=$v}'3-nines'{$r.P999Ms=$v}'max'{$r.MaxLatencyMs=$v}}}}
 [pscustomobject]$r
}
if($SelfTest){
 $fixture=@('total:        2649628672 |       646882 |      84.23 |   21562.71 |    0.046 |     0.423','    50th |        N/A |      0.040 |      0.040','    95th |        N/A |      0.075 |      0.075','    99th |        N/A |      0.080 |      0.080','3-nines |        N/A |      0.167 |      0.167','    max |        N/A |    246.835 |    246.835')
 $p=ConvertFrom-DiskSpdOutput $fixture
 if($p.Iops -ne 21562.71 -or $p.P99Ms -ne 0.080 -or $p.Bytes -ne 2649628672){throw 'Parser self-test failed.'}
 Write-Host 'Parser self-test passed.';exit 0
}
if([string]::IsNullOrWhiteSpace($DriveLetter)){throw 'DriveLetter is required.'}
if([string]::IsNullOrWhiteSpace($DiskSpdPath)){throw 'DiskSpdPath is required.'}
if(!(Test-Path -LiteralPath $DiskSpdPath -PathType Leaf)){throw "DiskSpd executable not found: $DiskSpdPath"}
$DiskSpdPath=(Resolve-Path -LiteralPath $DiskSpdPath).Path
$letter=$DriveLetter.ToUpperInvariant()
$volume=Get-Volume -DriveLetter $letter -ErrorAction Stop
$partition=Get-Partition -DriveLetter $letter -ErrorAction Stop
$osLetter=(Get-CimInstance Win32_OperatingSystem).SystemDrive.TrimEnd(':').ToUpperInvariant()
if($letter -eq $osLetter -or $partition.IsBoot -or $partition.IsSystem){throw "Refusing to benchmark the Windows/boot/system volume ($($letter):)."}
if($volume.DriveType -notin @('Fixed',3)){throw 'Only fixed local volumes are supported.'}
if($Mode -eq 'Full' -and !$AllowWrites){throw 'Full mode writes to the selected SSD. Re-run with -AllowWrites after reviewing the safety warning.'}
if([string]::IsNullOrWhiteSpace($TestFile)){$TestFile=Join-Path (Join-Path "$($letter):\" 'HertzDriveTest') 'benchmark.dat'}
$testDir=Split-Path -Parent $TestFile
$root=[IO.Path]::GetPathRoot([IO.Path]::GetFullPath($TestFile))
if($root.Substring(0,1).ToUpperInvariant() -ne $letter){throw 'TestFile must be located on the selected drive.'}
if(!(Test-Path -LiteralPath $testDir)){New-Item -ItemType Directory -Path $testDir -Force|Out-Null}
if($Mode -eq 'Quick' -and !(Test-Path -LiteralPath $TestFile -PathType Leaf)){throw "Quick mode is read-only and requires an existing test file: $TestFile. Run Full mode once to create it."}
if($Mode -eq 'Full' -and $volume.SizeRemaining -lt 12GB){throw "Full mode requires at least 12 GB free; available: $([math]::Round($volume.SizeRemaining/1GB,2)) GB."}
if($Mode -eq 'Quick' -and (Get-Item -LiteralPath $TestFile).Length -lt 8GB){throw 'Quick mode requires a test file of at least 8 GiB.'}
$stamp=Get-Date -Format 'yyyy-MM-dd_HHmmss'
$runDir=Join-Path (Join-Path $ReportsRoot "$($letter)_$(($volume.FileSystemLabel -replace '[^A-Za-z0-9_-]','_'))") $stamp
$rawDir=Join-Path $runDir 'raw';New-Item -ItemType Directory -Path $rawDir -Force|Out-Null
$logPath=Join-Path $runDir 'benchmark.log'
$results=[System.Collections.Generic.List[object]]::new();$started=Get-Date;$overallStatus='running'
function Write-RunLog([string]$Message){$line="[$(Get-Date -Format o)] $Message";Add-Content -LiteralPath $logPath -Value $line -Encoding utf8;Write-Host $line}
try{
 Write-RunLog "HertzDrive benchmark started. Mode=$Mode Drive=$($letter): TestFile=$TestFile"
 Write-RunLog "DiskSpd=$DiskSpdPath"
 Write-RunLog 'File-based I/O only; raw PhysicalDrive access is not used.'
 $tests=if($Mode -eq 'Quick'){
  @(@{Name='sequential_read';Args=@('-b128K','-s','-w0','-t1','-o1')},@{Name='random_read_qd1';Args=@('-b4K','-r','-w0','-t1','-o1')},@{Name='random_read_qd4';Args=@('-b4K','-r','-w0','-t1','-o4')},@{Name='random_read_qd8';Args=@('-b4K','-r','-w0','-t1','-o8')})
 }else{
  @(@{Name='sequential_write';Args=@('-c8G','-b128K','-s','-w100','-t1','-o1')},@{Name='sequential_read';Args=@('-b128K','-s','-w0','-t1','-o1')},@{Name='random_read_qd1';Args=@('-b4K','-r','-w0','-t1','-o1')},@{Name='random_read_qd4';Args=@('-b4K','-r','-w0','-t1','-o4')},@{Name='random_read_qd8';Args=@('-b4K','-r','-w0','-t1','-o8')},@{Name='random_write_qd1';Args=@('-b4K','-r','-w100','-t1','-o1')})
 }
 $i=0
 foreach($test in $tests){
  $i++;Write-RunLog "[$i/$($tests.Count)] Starting $($test.Name)"
  $rawPath=Join-Path $rawDir "$($test.Name).txt"
  $arguments=@($test.Args)+@('-W5','-d30','-L','-Su',$TestFile)
  $output=@(& $DiskSpdPath @arguments 2>&1|ForEach-Object{"$_"})
  $exitCode=$LASTEXITCODE
  $output|Set-Content -LiteralPath $rawPath -Encoding utf8
  if($exitCode -ne 0){throw "DiskSpd failed for $($test.Name), exit code $exitCode. See $rawPath"}
  $p=ConvertFrom-DiskSpdOutput $output
  $results.Add([pscustomobject]@{Name=$test.Name;Status='completed';Bytes=$p.Bytes;Iops=$p.Iops;MiBPerSec=$p.MiBPerSec;AverageLatencyMs=$p.AverageLatencyMs;P50Ms=$p.P50Ms;P95Ms=$p.P95Ms;P99Ms=$p.P99Ms;P999Ms=$p.P999Ms;MaxLatencyMs=$p.MaxLatencyMs;RawFile="raw/$($test.Name).txt"})
  Write-RunLog ("Completed {0}: {1:N2} MiB/s, {2:N2} IOPS, avg {3:N3} ms" -f $test.Name,$p.MiBPerSec,$p.Iops,$p.AverageLatencyMs)
 }
 $overallStatus='completed'
}catch{$overallStatus='failed';Write-RunLog "ERROR: $($_.Exception.Message)";throw}
finally{
 $finished=Get-Date
 $report=[ordered]@{Product='HertzDrive';SchemaVersion=1;Mode=$Mode;Status=$overallStatus;StartedAt=$started.ToString('o');FinishedAt=$finished.ToString('o');DurationSeconds=[math]::Round(($finished-$started).TotalSeconds,2);DriveLetter=$letter;VolumeLabel=$volume.FileSystemLabel;FileSystem=$volume.FileSystem;TestFile=$TestFile;DiskSpdPath=$DiskSpdPath;Safety=@{FileBasedOnly=$true;RawPhysicalDriveAccess=$false;WritesEnabled=($Mode -eq 'Full')};Tests=@($results)}
 $report|ConvertTo-Json -Depth 8|Set-Content -LiteralPath (Join-Path $runDir 'report.json') -Encoding utf8
 if($results.Count -gt 0){
  $results|Export-Csv -LiteralPath (Join-Path $runDir 'summary.csv') -NoTypeInformation -Encoding utf8
  $rows=($results|ForEach-Object{"<tr><td>$($_.Name)</td><td>$($_.MiBPerSec)</td><td>$($_.Iops)</td><td>$($_.AverageLatencyMs)</td><td>$($_.P99Ms)</td><td>$($_.MaxLatencyMs)</td></tr>"}) -join [Environment]::NewLine
  $html="<!doctype html><html><head><meta charset='utf-8'><title>HertzDrive report</title><style>body{font:15px Segoe UI,sans-serif;max-width:1100px;margin:40px auto;padding:0 20px;background:#101722;color:#e8eef7}table{width:100%;border-collapse:collapse}td,th{padding:10px;border-bottom:1px solid #344256;text-align:left}th{color:#8fc9ff}</style></head><body><h1>HertzDrive benchmark</h1><p>Drive $($letter): - Mode $Mode - Status $overallStatus</p><table><thead><tr><th>Test</th><th>MiB/s</th><th>IOPS</th><th>Avg ms</th><th>p99 ms</th><th>Max ms</th></tr></thead><tbody>$rows</tbody></table><p>Raw DiskSpd output is stored in the raw folder.</p></body></html>"
  Set-Content -LiteralPath (Join-Path $runDir 'summary.html') -Value $html -Encoding utf8
 }
 Write-Host "Report directory: $runDir";Write-Host "Final status: $overallStatus"
}
)][string]$DriveLetter,
 [Parameter(Mandatory=$true)][string]$DiskSpdPath,
 [string]$TestFile,[string]$ReportsRoot=(Join-Path $PSScriptRoot '..\Reports'),
 [switch]$AllowWrites,[switch]$SelfTest
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function ConvertFrom-DiskSpdOutput {
 param([string[]]$Lines)
 $totalLine=$Lines|Where-Object{$_ -match '^\s*total:\s+\d+'}|Select-Object -Last 1
 if(-not $totalLine -or $totalLine -notmatch '^\s*total:\s+(\d+)\s*\|\s*(\d+)\s*\|\s*([\d.]+)\s*\|\s*([\d.]+)\s*\|\s*([\d.]+)'){throw 'DiskSpd output did not contain a recognizable Total IO row.'}
 $r=[ordered]@{Bytes=[int64]$Matches[1];Iops=[double]$Matches[4];MiBPerSec=[double]$Matches[3];AverageLatencyMs=[double]$Matches[5];P50Ms=$null;P95Ms=$null;P99Ms=$null;P999Ms=$null;MaxLatencyMs=$null}
 foreach($line in $Lines){if($line -match '^\s*(50th|95th|99th|3-nines|max)\s*\|\s*N/A\s*\|\s*([\d.]+)'){$v=[double]$Matches[2];switch($Matches[1]){'50th'{$r.P50Ms=$v}'95th'{$r.P95Ms=$v}'99th'{$r.P99Ms=$v}'3-nines'{$r.P999Ms=$v}'max'{$r.MaxLatencyMs=$v}}}}
 [pscustomobject]$r
}
if($SelfTest){
 $fixture=@('total:        2649628672 |       646882 |      84.23 |   21562.71 |    0.046 |     0.423','    50th |        N/A |      0.040 |      0.040','    95th |        N/A |      0.075 |      0.075','    99th |        N/A |      0.080 |      0.080','3-nines |        N/A |      0.167 |      0.167','    max |        N/A |    246.835 |    246.835')
 $p=ConvertFrom-DiskSpdOutput $fixture
 if($p.Iops -ne 21562.71 -or $p.P99Ms -ne 0.080 -or $p.Bytes -ne 2649628672){throw 'Parser self-test failed.'}
 Write-Host 'Parser self-test passed.';exit 0
}
if(!(Test-Path -LiteralPath $DiskSpdPath -PathType Leaf)){throw "DiskSpd executable not found: $DiskSpdPath"}
$DiskSpdPath=(Resolve-Path -LiteralPath $DiskSpdPath).Path
$letter=$DriveLetter.ToUpperInvariant()
$volume=Get-Volume -DriveLetter $letter -ErrorAction Stop
$partition=Get-Partition -DriveLetter $letter -ErrorAction Stop
$osLetter=(Get-CimInstance Win32_OperatingSystem).SystemDrive.TrimEnd(':').ToUpperInvariant()
if($letter -eq $osLetter -or $partition.IsBoot -or $partition.IsSystem){throw "Refusing to benchmark the Windows/boot/system volume ($($letter):)."}
if($volume.DriveType -notin @('Fixed',3)){throw 'Only fixed local volumes are supported.'}
if($Mode -eq 'Full' -and !$AllowWrites){throw 'Full mode writes to the selected SSD. Re-run with -AllowWrites after reviewing the safety warning.'}
if([string]::IsNullOrWhiteSpace($TestFile)){$TestFile=Join-Path (Join-Path "$($letter):\" 'HertzDriveTest') 'benchmark.dat'}
$testDir=Split-Path -Parent $TestFile
$root=[IO.Path]::GetPathRoot([IO.Path]::GetFullPath($TestFile))
if($root.Substring(0,1).ToUpperInvariant() -ne $letter){throw 'TestFile must be located on the selected drive.'}
if(!(Test-Path -LiteralPath $testDir)){New-Item -ItemType Directory -Path $testDir -Force|Out-Null}
if($Mode -eq 'Quick' -and !(Test-Path -LiteralPath $TestFile -PathType Leaf)){throw "Quick mode is read-only and requires an existing test file: $TestFile. Run Full mode once to create it."}
if($Mode -eq 'Full' -and $volume.SizeRemaining -lt 12GB){throw "Full mode requires at least 12 GB free; available: $([math]::Round($volume.SizeRemaining/1GB,2)) GB."}
if($Mode -eq 'Quick' -and (Get-Item -LiteralPath $TestFile).Length -lt 8GB){throw 'Quick mode requires a test file of at least 8 GiB.'}
$stamp=Get-Date -Format 'yyyy-MM-dd_HHmmss'
$runDir=Join-Path (Join-Path $ReportsRoot "$($letter)_$(($volume.FileSystemLabel -replace '[^A-Za-z0-9_-]','_'))") $stamp
$rawDir=Join-Path $runDir 'raw';New-Item -ItemType Directory -Path $rawDir -Force|Out-Null
$logPath=Join-Path $runDir 'benchmark.log'
$results=[System.Collections.Generic.List[object]]::new();$started=Get-Date;$overallStatus='running'
function Write-RunLog([string]$Message){$line="[$(Get-Date -Format o)] $Message";Add-Content -LiteralPath $logPath -Value $line -Encoding utf8;Write-Host $line}
try{
 Write-RunLog "HertzDrive benchmark started. Mode=$Mode Drive=$($letter): TestFile=$TestFile"
 Write-RunLog "DiskSpd=$DiskSpdPath"
 Write-RunLog 'File-based I/O only; raw PhysicalDrive access is not used.'
 $tests=if($Mode -eq 'Quick'){
  @(@{Name='sequential_read';Args=@('-b128K','-s','-w0','-t1','-o1')},@{Name='random_read_qd1';Args=@('-b4K','-r','-w0','-t1','-o1')},@{Name='random_read_qd4';Args=@('-b4K','-r','-w0','-t1','-o4')},@{Name='random_read_qd8';Args=@('-b4K','-r','-w0','-t1','-o8')})
 }else{
  @(@{Name='sequential_write';Args=@('-c8G','-b128K','-s','-w100','-t1','-o1')},@{Name='sequential_read';Args=@('-b128K','-s','-w0','-t1','-o1')},@{Name='random_read_qd1';Args=@('-b4K','-r','-w0','-t1','-o1')},@{Name='random_read_qd4';Args=@('-b4K','-r','-w0','-t1','-o4')},@{Name='random_read_qd8';Args=@('-b4K','-r','-w0','-t1','-o8')},@{Name='random_write_qd1';Args=@('-b4K','-r','-w100','-t1','-o1')})
 }
 $i=0
 foreach($test in $tests){
  $i++;Write-RunLog "[$i/$($tests.Count)] Starting $($test.Name)"
  $rawPath=Join-Path $rawDir "$($test.Name).txt"
  $arguments=@($test.Args)+@('-W5','-d30','-L','-Su',$TestFile)
  $output=@(& $DiskSpdPath @arguments 2>&1|ForEach-Object{"$_"})
  $exitCode=$LASTEXITCODE
  $output|Set-Content -LiteralPath $rawPath -Encoding utf8
  if($exitCode -ne 0){throw "DiskSpd failed for $($test.Name), exit code $exitCode. See $rawPath"}
  $p=ConvertFrom-DiskSpdOutput $output
  $results.Add([pscustomobject]@{Name=$test.Name;Status='completed';Bytes=$p.Bytes;Iops=$p.Iops;MiBPerSec=$p.MiBPerSec;AverageLatencyMs=$p.AverageLatencyMs;P50Ms=$p.P50Ms;P95Ms=$p.P95Ms;P99Ms=$p.P99Ms;P999Ms=$p.P999Ms;MaxLatencyMs=$p.MaxLatencyMs;RawFile="raw/$($test.Name).txt"})
  Write-RunLog ("Completed {0}: {1:N2} MiB/s, {2:N2} IOPS, avg {3:N3} ms" -f $test.Name,$p.MiBPerSec,$p.Iops,$p.AverageLatencyMs)
 }
 $overallStatus='completed'
}catch{$overallStatus='failed';Write-RunLog "ERROR: $($_.Exception.Message)";throw}
finally{
 $finished=Get-Date
 $report=[ordered]@{Product='HertzDrive';SchemaVersion=1;Mode=$Mode;Status=$overallStatus;StartedAt=$started.ToString('o');FinishedAt=$finished.ToString('o');DurationSeconds=[math]::Round(($finished-$started).TotalSeconds,2);DriveLetter=$letter;VolumeLabel=$volume.FileSystemLabel;FileSystem=$volume.FileSystem;TestFile=$TestFile;DiskSpdPath=$DiskSpdPath;Safety=@{FileBasedOnly=$true;RawPhysicalDriveAccess=$false;WritesEnabled=($Mode -eq 'Full')};Tests=@($results)}
 $report|ConvertTo-Json -Depth 8|Set-Content -LiteralPath (Join-Path $runDir 'report.json') -Encoding utf8
 if($results.Count -gt 0){
  $results|Export-Csv -LiteralPath (Join-Path $runDir 'summary.csv') -NoTypeInformation -Encoding utf8
  $rows=($results|ForEach-Object{"<tr><td>$($_.Name)</td><td>$($_.MiBPerSec)</td><td>$($_.Iops)</td><td>$($_.AverageLatencyMs)</td><td>$($_.P99Ms)</td><td>$($_.MaxLatencyMs)</td></tr>"}) -join [Environment]::NewLine
  $html="<!doctype html><html><head><meta charset='utf-8'><title>HertzDrive report</title><style>body{font:15px Segoe UI,sans-serif;max-width:1100px;margin:40px auto;padding:0 20px;background:#101722;color:#e8eef7}table{width:100%;border-collapse:collapse}td,th{padding:10px;border-bottom:1px solid #344256;text-align:left}th{color:#8fc9ff}</style></head><body><h1>HertzDrive benchmark</h1><p>Drive $($letter): - Mode $Mode - Status $overallStatus</p><table><thead><tr><th>Test</th><th>MiB/s</th><th>IOPS</th><th>Avg ms</th><th>p99 ms</th><th>Max ms</th></tr></thead><tbody>$rows</tbody></table><p>Raw DiskSpd output is stored in the raw folder.</p></body></html>"
  Set-Content -LiteralPath (Join-Path $runDir 'summary.html') -Value $html -Encoding utf8
 }
 Write-Host "Report directory: $runDir";Write-Host "Final status: $overallStatus"
}

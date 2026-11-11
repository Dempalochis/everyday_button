function Read-PerformanceData {
    param([string]$ClassName, [string]$Filter)

    $parameters = @{ ClassName = $ClassName; OperationTimeoutSec = 5; ErrorAction = 'Stop' }
    if ($Filter) { $parameters.Filter = $Filter }
    Get-CimInstance @parameters
}

function Get-GpuLoads {
    param([object[]]$Samples)

    $engines = @{}
    foreach ($sample in $Samples) {
        if ($sample.Name -notmatch 'luid_(0x[0-9a-f]+_0x[0-9a-f]+)_phys_(\d+)_eng_(\d+)_') { continue }
        $key = "$($Matches[1])/$($Matches[2])/$($Matches[3])"
        $engines[$key] += [double]$sample.UtilizationPercentage
    }
    $adapters = @{}
    foreach ($key in $engines.Keys) {
        $adapter = $key.Substring(0, $key.LastIndexOf('/'))
        $adapters[$adapter] = [math]::Max($adapters[$adapter], [math]::Min(100, $engines[$key]))
    }
    $index = 0
    foreach ($adapter in ($adapters.Keys | Sort-Object)) {
        [pscustomobject]@{
            Name    = "GPU $index"
            Adapter = $adapter
            Percent = [math]::Round($adapters[$adapter], 1)
        }
        $index++
    }
}

function Get-SystemSnapshot {
    $queries = [ordered]@{
        CPU       = @{ ClassName = 'Win32_PerfFormattedData_PerfOS_Processor'; Filter = "Name='_Total'" }
        RAM       = @{ ClassName = 'Win32_OperatingSystem' }
        GPU       = @{ ClassName = 'Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine' }
        Disk      = @{ ClassName = 'Win32_PerfFormattedData_PerfDisk_PhysicalDisk'; Filter = "Name='_Total'" }
        Storage   = @{ ClassName = 'Win32_LogicalDisk'; Filter = 'DriveType=3' }
        Processes = @{ ClassName = 'Win32_PerfFormattedData_PerfProc_Process' }
    }
    $data = @{}
    $errors = [Collections.Generic.List[string]]::new()
    foreach ($name in $queries.Keys) {
        try {
            $parameters = $queries[$name]
            $data[$name] = @(Read-PerformanceData @parameters)
            if ($data[$name].Count -eq 0) { $errors.Add("${name}: No data exposed by Windows or the driver.") }
        } catch {
            $data[$name] = @()
            $errors.Add("${name}: $($_.Exception.Message)")
        }
    }

    $cpu = $null
    $ram = $null
    $disk = $null
    if ($data.CPU.Count) {
        $cpu = [math]::Round([double]$data.CPU[0].PercentProcessorTime, 1)
    }
    if ($data.RAM.Count) {
        $total = [double]$data.RAM[0].TotalVisibleMemorySize
        $used = $total - [double]$data.RAM[0].FreePhysicalMemory
        if ($total -gt 0) {
            $ram = [pscustomobject]@{
                UsedGB  = [math]::Round($used / 1MB, 1)
                TotalGB = [math]::Round($total / 1MB, 1)
                Percent = [math]::Round(100 * $used / $total, 1)
            }
        }
    }
    if ($data.Disk.Count) {
        $disk = [pscustomobject]@{
            ActivePercent = [math]::Round([math]::Max(0, [math]::Min(100, 100 - [double]$data.Disk[0].PercentIdleTime)), 1)
            ReadMBps      = [math]::Round([double]$data.Disk[0].DiskReadBytesPersec / 1MB, 1)
            WriteMBps     = [math]::Round([double]$data.Disk[0].DiskWriteBytesPersec / 1MB, 1)
        }
    }
    $gpus = @(Get-GpuLoads -Samples $data.GPU)
    if ($data.GPU.Count -gt 0 -and $gpus.Count -eq 0) {
        $errors.Add('GPU: The driver counter names were not recognized.')
    }
    $drives = @(
        foreach ($drive in $data.Storage) {
            if ([double]$drive.Size -le 0) { continue }
            [pscustomobject]@{
                Name        = $drive.DeviceID
                FreeGB      = [math]::Round([double]$drive.FreeSpace / 1GB, 1)
                TotalGB     = [math]::Round([double]$drive.Size / 1GB, 1)
                UsedPercent = [math]::Round(100 * (1 - [double]$drive.FreeSpace / [double]$drive.Size), 1)
            }
        }
    )
    $processes = @(
        foreach ($process in $data.Processes) {
            if ([int]$process.IDProcess -le 0 -or $process.Name -eq '_Total') { continue }
            [pscustomobject]@{
                Name       = $process.Name -replace '#\d+$', ''
                Id         = [int]$process.IDProcess
                CpuPercent = [math]::Round([math]::Min(100, [double]$process.PercentProcessorTime / [Environment]::ProcessorCount), 1)
                PrivateMB  = [math]::Round([double]$process.WorkingSetPrivate / 1MB, 1)
            }
        }
    )
    return [pscustomobject]@{
        Timestamp = Get-Date
        Cpu       = $cpu
        Ram       = $ram
        Gpus      = $gpus
        Disk      = $disk
        Drives    = $drives
        Processes = @($processes | Sort-Object CpuPercent -Descending)
        Errors    = $errors.ToArray()
    }
}

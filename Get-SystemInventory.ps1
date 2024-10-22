<#
.SYNOPSIS
    Collects system inventory information and outputs it in various formats.

.DESCRIPTION
    Get-SystemInventory.ps1 gathers detailed system information including OS details,
    CPU, RAM, disk drives, network adapters, and installed software. Output can be
    displayed on the console, exported as HTML, or saved as JSON.

.PARAMETER OutputFormat
    Output format: Console, HTML, or JSON. Default is Console.

.PARAMETER OutputPath
    File path for HTML or JSON output. Required when OutputFormat is HTML or JSON.

.PARAMETER Help
    Display help information.

.EXAMPLE
    .\Get-SystemInventory.ps1
    Displays system inventory on the console.

.EXAMPLE
    .\Get-SystemInventory.ps1 -OutputFormat HTML -OutputPath C:\Reports\inventory.html
    Generates an HTML report.

.EXAMPLE
    .\Get-SystemInventory.ps1 -OutputFormat JSON -OutputPath C:\Reports\inventory.json
    Exports inventory data as JSON.
#>

[CmdletBinding()]
param(
    [ValidateSet("Console", "HTML", "JSON")]
    [string]$OutputFormat = "Console",

    [string]$OutputPath = "",

    [switch]$Help
)

# ─── Help ────────────────────────────────────────────────────────────────────────
if ($Help) {
    @"
Get-SystemInventory.ps1 - System Inventory Collection Tool

USAGE:
    .\Get-SystemInventory.ps1 [-OutputFormat Console|HTML|JSON] [-OutputPath <path>] [-Help]

PARAMETERS:
    -OutputFormat   Output format: Console (default), HTML, or JSON
    -OutputPath     File path for HTML/JSON output
    -Help           Show this help message

EXAMPLES:
    .\Get-SystemInventory.ps1
    .\Get-SystemInventory.ps1 -OutputFormat HTML -OutputPath report.html
    .\Get-SystemInventory.ps1 -OutputFormat JSON -OutputPath inventory.json
"@
    exit 0
}

# ─── Validate parameters ────────────────────────────────────────────────────────
if ($OutputFormat -ne "Console" -and [string]::IsNullOrWhiteSpace($OutputPath)) {
    Write-Error "OutputPath is required when OutputFormat is '$OutputFormat'."
    exit 1
}

# ─── Data collection functions ───────────────────────────────────────────────────

function Get-OSInfo {
    <#
    .SYNOPSIS
        Collects operating system information.
    #>
    try {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
            return [PSCustomObject]@{
                Name         = $os.Caption
                Version      = $os.Version
                Build        = $os.BuildNumber
                Architecture = $os.OSArchitecture
                InstallDate  = $os.InstallDate
                LastBoot     = $os.LastBootUpTime
                Hostname     = $env:COMPUTERNAME
                Domain       = (Get-CimInstance Win32_ComputerSystem).Domain
            }
        }
        else {
            # Linux/macOS
            $hostname = hostname
            $uname = uname -a
            $osRelease = if (Test-Path "/etc/os-release") {
                Get-Content "/etc/os-release" | ConvertFrom-StringData -ErrorAction SilentlyContinue
            } else { @{} }

            return [PSCustomObject]@{
                Name         = if ($osRelease.PRETTY_NAME) { $osRelease.PRETTY_NAME.Trim('"') } else { uname -s }
                Version      = uname -r
                Build        = "N/A"
                Architecture = uname -m
                InstallDate  = "N/A"
                LastBoot     = if (Get-Command uptime -ErrorAction SilentlyContinue) { (uptime) } else { "N/A" }
                Hostname     = $hostname
                Domain       = if (Get-Command dnsdomainname -ErrorAction SilentlyContinue) { dnsdomainname } else { "N/A" }
            }
        }
    }
    catch {
        Write-Warning "Failed to collect OS info: $_"
        return $null
    }
}

function Get-CPUInfo {
    <#
    .SYNOPSIS
        Collects CPU information.
    #>
    try {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            $cpus = Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop
            return $cpus | ForEach-Object {
                [PSCustomObject]@{
                    Name         = $_.Name.Trim()
                    Cores        = $_.NumberOfCores
                    LogicalProcs = $_.NumberOfLogicalProcessors
                    MaxClockMHz  = $_.MaxClockSpeed
                    Status       = $_.Status
                }
            }
        }
        else {
            # Linux/macOS
            $cpuName = if ($IsMacOS) {
                sysctl -n machdep.cpu.brand_string 2>/dev/null
            } else {
                (Get-Content /proc/cpuinfo | Select-String "model name" | Select-Object -First 1).ToString().Split(":")[1].Trim()
            }
            $cores = if ($IsMacOS) {
                [int](sysctl -n hw.physicalcpu 2>/dev/null)
            } else {
                [int](Get-Content /proc/cpuinfo | Select-String "^processor" | Measure-Object).Count
            }
            $logicalProcs = if ($IsMacOS) {
                [int](sysctl -n hw.logicalcpu 2>/dev/null)
            } else {
                $cores
            }

            return [PSCustomObject]@{
                Name         = $cpuName
                Cores        = $cores
                LogicalProcs = $logicalProcs
                MaxClockMHz  = "N/A"
                Status       = "OK"
            }
        }
    }
    catch {
        Write-Warning "Failed to collect CPU info: $_"
        return $null
    }
}

function Get-MemoryInfo {
    <#
    .SYNOPSIS
        Collects memory/RAM information.
    #>
    try {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
            $totalGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
            $freeGB = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
            $usedGB = [math]::Round($totalGB - $freeGB, 2)
            $usedPct = [math]::Round(($usedGB / $totalGB) * 100, 1)

            return [PSCustomObject]@{
                TotalGB  = $totalGB
                UsedGB   = $usedGB
                FreeGB   = $freeGB
                UsedPct  = $usedPct
            }
        }
        else {
            if ($IsMacOS) {
                $totalBytes = [long](sysctl -n hw.memsize 2>/dev/null)
                $totalGB = [math]::Round($totalBytes / 1GB, 2)
                # Approximate used from vm_stat
                $vmstat = vm_stat 2>/dev/null
                $pageSize = [int](sysctl -n hw.pagesize 2>/dev/null)
                $active = [long](($vmstat | Select-String "Pages active" | ForEach-Object { $_ -replace '[^0-9]', '' }))
                $wired = [long](($vmstat | Select-String "Pages wired" | ForEach-Object { $_ -replace '[^0-9]', '' }))
                $usedGB = [math]::Round(($active + $wired) * $pageSize / 1GB, 2)
            } else {
                $meminfo = Get-Content /proc/meminfo
                $totalKB = [long](($meminfo | Select-String "MemTotal" | ForEach-Object { $_ -replace '[^0-9]', '' }))
                $availKB = [long](($meminfo | Select-String "MemAvailable" | ForEach-Object { $_ -replace '[^0-9]', '' }))
                $totalGB = [math]::Round($totalKB / 1MB, 2)
                $usedGB = [math]::Round(($totalKB - $availKB) / 1MB, 2)
            }
            $freeGB = [math]::Round($totalGB - $usedGB, 2)
            $usedPct = if ($totalGB -gt 0) { [math]::Round(($usedGB / $totalGB) * 100, 1) } else { 0 }

            return [PSCustomObject]@{
                TotalGB  = $totalGB
                UsedGB   = $usedGB
                FreeGB   = $freeGB
                UsedPct  = $usedPct
            }
        }
    }
    catch {
        Write-Warning "Failed to collect memory info: $_"
        return $null
    }
}

function Get-DiskInfo {
    <#
    .SYNOPSIS
        Collects disk drive information.
    #>
    try {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            $disks = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DriveType=3" -ErrorAction Stop
            return $disks | ForEach-Object {
                [PSCustomObject]@{
                    Drive   = $_.DeviceID
                    Label   = $_.VolumeName
                    TotalGB = [math]::Round($_.Size / 1GB, 2)
                    FreeGB  = [math]::Round($_.FreeSpace / 1GB, 2)
                    UsedGB  = [math]::Round(($_.Size - $_.FreeSpace) / 1GB, 2)
                    UsedPct = [math]::Round((($_.Size - $_.FreeSpace) / $_.Size) * 100, 1)
                }
            }
        }
        else {
            $dfOutput = df -h 2>/dev/null | Select-Object -Skip 1
            return $dfOutput | ForEach-Object {
                $parts = $_ -split '\s+'
                if ($parts.Count -ge 6 -and $parts[4] -match '\d+%') {
                    [PSCustomObject]@{
                        Drive   = $parts[0]
                        Label   = $parts[5]
                        TotalGB = $parts[1]
                        FreeGB  = $parts[3]
                        UsedGB  = $parts[2]
                        UsedPct = [int]($parts[4] -replace '%', '')
                    }
                }
            }
        }
    }
    catch {
        Write-Warning "Failed to collect disk info: $_"
        return $null
    }
}

function Get-NetworkInfo {
    <#
    .SYNOPSIS
        Collects network adapter information.
    #>
    try {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            $adapters = Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration -Filter "IPEnabled=TRUE" -ErrorAction Stop
            return $adapters | ForEach-Object {
                [PSCustomObject]@{
                    Name       = $_.Description
                    IPAddress  = ($_.IPAddress -join ", ")
                    Subnet     = ($_.IPSubnet -join ", ")
                    Gateway    = ($_.DefaultIPGateway -join ", ")
                    DNS        = ($_.DNSServerSearchOrder -join ", ")
                    MACAddress = $_.MACAddress
                }
            }
        }
        else {
            # Cross-platform: use hostname/ifconfig
            if ($IsMacOS) {
                $interfaces = ifconfig 2>/dev/null
                $results = @()
                $currentIf = ""
                foreach ($line in ($interfaces -split "`n")) {
                    if ($line -match '^(\w+):') {
                        $currentIf = $Matches[1]
                    }
                    if ($line -match 'inet (\d+\.\d+\.\d+\.\d+)') {
                        $ip = $Matches[1]
                        $mac = ""
                        if ($interfaces -match "$currentIf.*ether\s+([0-9a-f:]+)") {
                            $mac = $Matches[1]
                        }
                        $results += [PSCustomObject]@{
                            Name       = $currentIf
                            IPAddress  = $ip
                            Subnet     = "N/A"
                            Gateway    = "N/A"
                            DNS        = "N/A"
                            MACAddress = $mac
                        }
                    }
                }
                return $results
            } else {
                $ipOutput = ip -o addr show 2>/dev/null
                return ($ipOutput | ForEach-Object {
                    if ($_ -match '^\d+:\s+(\S+)\s+inet\s+(\S+)') {
                        [PSCustomObject]@{
                            Name       = $Matches[1]
                            IPAddress  = $Matches[2]
                            Subnet     = "N/A"
                            Gateway    = "N/A"
                            DNS        = "N/A"
                            MACAddress = "N/A"
                        }
                    }
                })
            }
        }
    }
    catch {
        Write-Warning "Failed to collect network info: $_"
        return $null
    }
}

function Get-InstalledSoftware {
    <#
    .SYNOPSIS
        Gets top 20 installed applications by estimated size.
    #>
    try {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            $software = Get-CimInstance -ClassName Win32_Product -ErrorAction SilentlyContinue |
                Where-Object { $_.Name } |
                Sort-Object { if ($_.InstallSize) { [int]$_.InstallSize } else { 0 } } -Descending |
                Select-Object -First 20

            if (-not $software) {
                # Fallback: registry
                $regPaths = @(
                    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
                    "HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
                )
                $software = $regPaths | ForEach-Object {
                    Get-ItemProperty $_ -ErrorAction SilentlyContinue
                } | Where-Object { $_.DisplayName } |
                Sort-Object { if ($_.EstimatedSize) { [int]$_.EstimatedSize } else { 0 } } -Descending |
                Select-Object -First 20
            }

            return $software | ForEach-Object {
                $size = if ($_.EstimatedSize) { "$([math]::Round($_.EstimatedSize / 1024, 2)) MB" }
                         elseif ($_.InstallSize) { "$([math]::Round([int]$_.InstallSize / 1024, 2)) MB" }
                         else { "N/A" }
                [PSCustomObject]@{
                    Name    = if ($_.DisplayName) { $_.DisplayName } else { $_.Name }
                    Version = if ($_.DisplayVersion) { $_.DisplayVersion } else { $_.Version }
                    Size    = $size
                }
            }
        }
        else {
            # macOS/Linux
            if ($IsMacOS) {
                $apps = Get-ChildItem "/Applications" -Directory -ErrorAction SilentlyContinue |
                    Select-Object -First 20
                return $apps | ForEach-Object {
                    [PSCustomObject]@{
                        Name    = $_.Name -replace '\.app$', ''
                        Version = "N/A"
                        Size    = "N/A"
                    }
                }
            } else {
                # Linux: try dpkg or rpm
                if (Get-Command dpkg-query -ErrorAction SilentlyContinue) {
                    $output = dpkg-query -W -f='${Package}\t${Version}\t${Installed-Size}\n' 2>/dev/null |
                        Sort-Object { [int]($_ -split '\t')[2] } -Descending -ErrorAction SilentlyContinue |
                        Select-Object -First 20
                    return $output | ForEach-Object {
                        $parts = $_ -split '\t'
                        [PSCustomObject]@{
                            Name    = $parts[0]
                            Version = $parts[1]
                            Size    = "$([math]::Round([int]$parts[2] / 1024, 2)) MB"
                        }
                    }
                } else {
                    return @([PSCustomObject]@{ Name = "Package manager not detected"; Version = "N/A"; Size = "N/A" })
                }
            }
        }
    }
    catch {
        Write-Warning "Failed to collect software info: $_"
        return $null
    }
}

# ─── Collect all data ────────────────────────────────────────────────────────────
Write-Host "Collecting system inventory..." -ForegroundColor Cyan

$inventory = [PSCustomObject]@{
    Timestamp        = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    OperatingSystem  = Get-OSInfo
    CPU              = Get-CPUInfo
    Memory           = Get-MemoryInfo
    Disks            = @(Get-DiskInfo)
    NetworkAdapters  = @(Get-NetworkInfo)
    InstalledSoftware = @(Get-InstalledSoftware)
}

# ─── Output: Console ─────────────────────────────────────────────────────────────
if ($OutputFormat -eq "Console") {
    Write-Host ""
    Write-Host "===== SYSTEM INVENTORY =====" -ForegroundColor Green
    Write-Host "Generated: $($inventory.Timestamp)" -ForegroundColor Gray
    Write-Host ""

    Write-Host "--- Operating System ---" -ForegroundColor Yellow
    $inventory.OperatingSystem | Format-List | Out-String | Write-Host

    Write-Host "--- CPU ---" -ForegroundColor Yellow
    $inventory.CPU | Format-Table -AutoSize | Out-String | Write-Host

    Write-Host "--- Memory ---" -ForegroundColor Yellow
    $inventory.Memory | Format-List | Out-String | Write-Host

    Write-Host "--- Disks ---" -ForegroundColor Yellow
    $inventory.Disks | Format-Table -AutoSize | Out-String | Write-Host

    Write-Host "--- Network Adapters ---" -ForegroundColor Yellow
    $inventory.NetworkAdapters | Format-Table -AutoSize | Out-String | Write-Host

    Write-Host "--- Installed Software (Top 20) ---" -ForegroundColor Yellow
    $inventory.InstalledSoftware | Format-Table -AutoSize | Out-String | Write-Host

    Write-Host "===== END OF INVENTORY =====" -ForegroundColor Green
}

# ─── Output: JSON ─────────────────────────────────────────────────────────────────
elseif ($OutputFormat -eq "JSON") {
    try {
        $jsonOutput = $inventory | ConvertTo-Json -Depth 5
        $jsonOutput | Out-File -FilePath $OutputPath -Encoding utf8 -Force
        Write-Host "JSON report saved to: $OutputPath" -ForegroundColor Green
    }
    catch {
        Write-Error "Failed to write JSON output: $_"
        exit 1
    }
}

# ─── Output: HTML ─────────────────────────────────────────────────────────────────
elseif ($OutputFormat -eq "HTML") {
    try {
        $htmlContent = @"
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>System Inventory Report</title>
    <style>
        body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; margin: 20px; background: #f5f5f5; color: #333; }
        .container { max-width: 1200px; margin: 0 auto; background: white; padding: 30px; border-radius: 8px; box-shadow: 0 2px 4px rgba(0,0,0,0.1); }
        h1 { color: #2c3e50; border-bottom: 3px solid #3498db; padding-bottom: 10px; }
        h2 { color: #2980b9; margin-top: 30px; }
        table { border-collapse: collapse; width: 100%; margin: 10px 0 20px 0; }
        th { background: #3498db; color: white; padding: 10px 12px; text-align: left; }
        td { padding: 8px 12px; border-bottom: 1px solid #ddd; }
        tr:nth-child(even) { background: #f9f9f9; }
        tr:hover { background: #e8f4fd; }
        .info-grid { display: grid; grid-template-columns: 200px 1fr; gap: 5px 20px; margin: 10px 0; }
        .info-label { font-weight: bold; color: #555; }
        .timestamp { color: #888; font-size: 0.9em; }
    </style>
</head>
<body>
<div class="container">
    <h1>System Inventory Report</h1>
    <p class="timestamp">Generated: $($inventory.Timestamp)</p>

    <h2>Operating System</h2>
    <div class="info-grid">
        <span class="info-label">Name:</span><span>$($inventory.OperatingSystem.Name)</span>
        <span class="info-label">Version:</span><span>$($inventory.OperatingSystem.Version)</span>
        <span class="info-label">Architecture:</span><span>$($inventory.OperatingSystem.Architecture)</span>
        <span class="info-label">Hostname:</span><span>$($inventory.OperatingSystem.Hostname)</span>
        <span class="info-label">Last Boot:</span><span>$($inventory.OperatingSystem.LastBoot)</span>
    </div>

    <h2>CPU</h2>
    <table>
        <tr><th>Name</th><th>Cores</th><th>Logical Processors</th><th>Status</th></tr>
$(($inventory.CPU | ForEach-Object { "        <tr><td>$($_.Name)</td><td>$($_.Cores)</td><td>$($_.LogicalProcs)</td><td>$($_.Status)</td></tr>" }) -join "`n")
    </table>

    <h2>Memory</h2>
    <div class="info-grid">
        <span class="info-label">Total:</span><span>$($inventory.Memory.TotalGB) GB</span>
        <span class="info-label">Used:</span><span>$($inventory.Memory.UsedGB) GB ($($inventory.Memory.UsedPct)%)</span>
        <span class="info-label">Free:</span><span>$($inventory.Memory.FreeGB) GB</span>
    </div>

    <h2>Disks</h2>
    <table>
        <tr><th>Drive</th><th>Label</th><th>Total</th><th>Used</th><th>Free</th><th>Used %</th></tr>
$(($inventory.Disks | ForEach-Object { "        <tr><td>$($_.Drive)</td><td>$($_.Label)</td><td>$($_.TotalGB)</td><td>$($_.UsedGB)</td><td>$($_.FreeGB)</td><td>$($_.UsedPct)%</td></tr>" }) -join "`n")
    </table>

    <h2>Network Adapters</h2>
    <table>
        <tr><th>Name</th><th>IP Address</th><th>MAC Address</th></tr>
$(($inventory.NetworkAdapters | ForEach-Object { "        <tr><td>$($_.Name)</td><td>$($_.IPAddress)</td><td>$($_.MACAddress)</td></tr>" }) -join "`n")
    </table>

    <h2>Installed Software (Top 20)</h2>
    <table>
        <tr><th>Name</th><th>Version</th><th>Size</th></tr>
$(($inventory.InstalledSoftware | ForEach-Object { "        <tr><td>$($_.Name)</td><td>$($_.Version)</td><td>$($_.Size)</td></tr>" }) -join "`n")
    </table>
</div>
</body>
</html>
"@
        $htmlContent | Out-File -FilePath $OutputPath -Encoding utf8 -Force
        Write-Host "HTML report saved to: $OutputPath" -ForegroundColor Green
    }
    catch {
        Write-Error "Failed to write HTML output: $_"
        exit 1
    }
}

Write-Host "Inventory collection complete." -ForegroundColor Green

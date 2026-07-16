# System Inventory

A PowerShell script that collects comprehensive system inventory information and outputs it as a console table, HTML report, or JSON file.

## Features

- **OS Information**: Name, version, build, architecture, hostname, last boot time
- **CPU Details**: Processor name, core count, logical processors, status
- **Memory**: Total, used, free RAM with usage percentage
- **Disk Drives**: All logical drives with space utilization
- **Network Adapters**: Active adapters with IP, subnet, gateway, DNS, MAC
- **Installed Software**: Top 20 applications sorted by size
- Multiple output formats: Console, HTML, JSON
- Cross-platform support (Windows, macOS, Linux via PowerShell Core)

## Requirements

- PowerShell 5.1+ (Windows) or PowerShell 7+ (cross-platform)
- Administrator/elevated permissions recommended for full data collection

## Usage

```powershell
# Display on console (default)
.\Get-SystemInventory.ps1

# Generate HTML report
.\Get-SystemInventory.ps1 -OutputFormat HTML -OutputPath .\report.html

# Export as JSON
.\Get-SystemInventory.ps1 -OutputFormat JSON -OutputPath .\inventory.json

# Show help
.\Get-SystemInventory.ps1 -Help
```

### Parameters

| Parameter | Description |
|-----------|-------------|
| `-OutputFormat` | `Console` (default), `HTML`, or `JSON` |
| `-OutputPath` | File path for HTML/JSON output |
| `-Help` | Show help information |

## Sample Console Output

```
===== SYSTEM INVENTORY =====
Generated: 2026-04-18 10:00:00

--- Operating System ---
Name         : Windows 11 Pro
Version      : 10.0.22631
Architecture : 64-bit
Hostname     : WORKSTATION-01

--- CPU ---
Name                          Cores  LogicalProcs  Status
----                          -----  -----------   ------
AMD Ryzen 9 5900X             12     24            OK

--- Memory ---
TotalGB : 32.00
UsedGB  : 18.45
FreeGB  : 13.55
UsedPct : 57.7

--- Disks ---
Drive  Label   TotalGB  FreeGB  UsedGB  UsedPct
-----  -----   -------  ------  ------  -------
C:     System  476.94   120.30  356.64  74.8
D:     Data    931.51   680.20  251.31  27.0
```



<sub><sup>Originally developed and tested locally during learning. Later organized and pushed to GitHub for portfolio visibility.</sup></sub>

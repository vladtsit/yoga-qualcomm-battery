[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('Check', 'Open', 'Set', 'Status')]
    [string] $Mode = 'Check',

    [ValidateSet(80, 100)]
    [int] $Limit = 80,

    [switch] $Status
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if ($Status -and $PSBoundParameters.ContainsKey('Mode') -and $Mode -ne 'Status') {
    throw 'Use -Status on its own or select -Mode Status.'
}

if ($Status -or $Mode -eq 'Status') {
    if ($PSBoundParameters.ContainsKey('Limit')) {
        throw '-Limit is not used in status mode. No charge-limit command was sent.'
    }

    # These Windows APIs only read system battery telemetry. No driver handle,
    # model restriction, elevation, or charge-limit command is used here.
    if (-not ('Yoga83ED.BatteryTelemetry' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace Yoga83ED {
    public static class BatteryTelemetry {
        [StructLayout(LayoutKind.Sequential)]
        public struct SystemPowerStatus {
            public byte ACLineStatus;
            public byte BatteryFlag;
            public byte BatteryLifePercent;
            public byte SystemStatusFlag;
            public uint BatteryLifeTime;
            public uint BatteryFullLifeTime;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct SystemBatteryState {
            public byte AcOnLine;
            public byte BatteryPresent;
            public byte Charging;
            public byte Discharging;
            private byte Spare1, Spare2, Spare3, Tag;
            public uint MaxCapacity;
            public uint RemainingCapacity;
            public int Rate;
            public uint EstimatedTime;
            private uint DefaultAlert1, DefaultAlert2;
        }

        [DllImport("kernel32.dll", ExactSpelling=true, SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetSystemPowerStatus(out SystemPowerStatus status);

        [DllImport("powrprof.dll", ExactSpelling=true)]
        private static extern uint CallNtPowerInformation(
            int level, IntPtr input, uint inputSize, out SystemBatteryState output, uint outputSize);

        public static SystemPowerStatus ReadPowerStatus() {
            SystemPowerStatus status;
            if (!GetSystemPowerStatus(out status)) {
                throw new Win32Exception(Marshal.GetLastWin32Error());
            }
            return status;
        }

        public static SystemBatteryState ReadBatteryState() {
            SystemBatteryState state;
            const int SystemBatteryStateLevel = 5;
            uint result = CallNtPowerInformation(SystemBatteryStateLevel, IntPtr.Zero, 0,
                out state, (uint)Marshal.SizeOf(typeof(SystemBatteryState)));
            if (result != 0) {
                throw new InvalidOperationException(
                    "Windows could not read battery telemetry (NTSTATUS 0x" + result.ToString("X8") + ").");
            }
            return state;
        }
    }
}
'@
    }

    $power = [Yoga83ED.BatteryTelemetry]::ReadPowerStatus()
    $battery = [Yoga83ED.BatteryTelemetry]::ReadBatteryState()
    $onAc = switch ($power.ACLineStatus) {
        0 { $false }
        1 { $true }
        default { $battery.AcOnLine -ne 0 }
    }
    $present = $battery.BatteryPresent -ne 0
    $charging = $battery.Charging -ne 0
    $discharging = $battery.Discharging -ne 0
    $state = if (-not $present) {
        'Not present'
    } elseif ($charging -and $discharging) {
        'Charging and discharging'
    } elseif ($charging) {
        'Charging'
    } elseif ($discharging) {
        'Discharging'
    } else {
        'Idle'
    }

    $percent = if ($present -and $power.BatteryLifePercent -le 100) {
        [int] $power.BatteryLifePercent
    }
    $batteryWatts = if ($present -and $battery.Rate -ne [int]::MinValue) {
        $battery.Rate / 1000.0
    }
    $remainingWh = if ($present -and $battery.RemainingCapacity -ne [uint32]::MaxValue) {
        $battery.RemainingCapacity / 1000.0
    }
    $runtime = if ($present -and $discharging -and -not $onAc -and
        $battery.EstimatedTime -ne [uint32]::MaxValue -and $battery.EstimatedTime -gt 0) {
        [TimeSpan]::FromSeconds($battery.EstimatedTime)
    }

    [pscustomobject] @{
        AdapterConnected = $onAc
        BatteryState = $state
        ChargePercent = $percent
        BatteryPowerW = $batteryWatts
        RemainingEnergyWh = $remainingWh
        EstimatedRuntime = $runtime
    }
    return
}

# Prototype for Yoga Slim 7x type 83ED, NHCN62WW and one analyzed PMIC driver.
# Check reads only hardware and driver metadata. Open gets and closes a handle.
# Only Set sends a battery command, after the model and driver checks.

$bios = Get-ItemProperty -LiteralPath 'HKLM:\HARDWARE\DESCRIPTION\System\BIOS'
if ($bios.SystemManufacturer -notmatch '^LENOVO$' -or
    $bios.SystemProductName -notmatch '^83ED' -or $bios.BIOSVersion -ne 'NHCN62WW') {
    throw 'This prototype is limited to Lenovo 83ED with BIOS NHCN62WW.'
}

$service = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\qcpmicglink'
$expectedImage = '\SystemRoot\System32\DriverStore\FileRepository\qcpmicglink8380.inf_arm64_201a62abd5050d1f\qcpmicglink8380.sys'
if ($service.ImagePath -ne $expectedImage) {
    throw 'The installed PMIC GLINK driver path does not match the analyzed package.'
}
$driver = Join-Path $env:SystemRoot $expectedImage.Substring('\SystemRoot\'.Length)
$expectedHash = '7C7FAE2426BD1C55DC62223BE321456BF8B5AFF7DB175B9645A0E69CCD8F748B'
if ((Get-FileHash -LiteralPath $driver -Algorithm SHA256).Hash -ne $expectedHash) {
    throw 'The installed PMIC GLINK driver differs from the analyzed binary. No request was sent.'
}

$isAdmin = ([Security.Principal.WindowsPrincipal]::new(
    [Security.Principal.WindowsIdentity]::GetCurrent()
)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if ($Mode -eq 'Check') {
    [pscustomobject] @{
        Model = $bios.SystemVersion
        BIOS = $bios.BIOSVersion
        DriverMatches = $true
        Elevated = $isAdmin
        DeviceRequestSent = $false
    }
    return
}

if ($Mode -eq 'Set' -and -not $PSCmdlet.ShouldProcess('Lenovo 83ED', "Set battery charge limit to $Limit%")) {
    return
}
if (-not $isAdmin) {
    throw 'Open PowerShell as administrator for Open or Set. Check does not require elevation.'
}

if (-not ('Yoga83ED.PmicChargeLimit' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace Yoga83ED {
    public static class PmicChargeLimit {
        private const string Device = @"\\.\Global\QCOMBATTMGR";
        private const uint SetChargeLimit = 0x80092044U;

        [DllImport("kernel32.dll", EntryPoint="CreateFileW", ExactSpelling=true,
            CharSet=CharSet.Unicode, SetLastError=true)]
        private static extern SafeFileHandle CreateFile(
            string path, uint access, uint share, IntPtr security, uint disposition,
            uint flags, IntPtr template);

        [DllImport("kernel32.dll", ExactSpelling=true, SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool DeviceIoControl(
            SafeFileHandle file, uint code, IntPtr input, uint inputSize,
            IntPtr output, uint outputSize, out uint bytesReturned, IntPtr overlapped);

        private static SafeFileHandle Open() {
            SafeFileHandle handle = CreateFile(Device, 0xC0000000U, 3U, IntPtr.Zero,
                3U, 0U, IntPtr.Zero);
            if (!handle.IsInvalid) return handle;
            int error = Marshal.GetLastWin32Error();
            handle.Dispose();
            throw new Win32Exception(error, "Unable to open the Qualcomm battery manager (Win32 " + error + ").");
        }

        public static void CheckHandle() {
            using (SafeFileHandle handle = Open()) { }
        }

        public static void Set(int target) {
            if (target != 80 && target != 100) throw new ArgumentOutOfRangeException("target");

            using (SafeFileHandle handle = Open()) {
                IntPtr input = Marshal.AllocHGlobal(12);
                try {
                    Marshal.WriteInt32(input, 0, 1);      // enabled
                    Marshal.WriteInt32(input, 4, target); // charge ceiling, percent
                    Marshal.WriteInt32(input, 8, 5);      // restart delta, percentage points
                    uint unused;
                    if (!DeviceIoControl(handle, SetChargeLimit, input, 12U,
                            IntPtr.Zero, 0U, out unused, IntPtr.Zero)) {
                        int error = Marshal.GetLastWin32Error();
                        throw new Win32Exception(error, "The charge-limit request failed (Win32 " + error + ").");
                    }
                } finally {
                    Marshal.FreeHGlobal(input);
                }
            }
        }
    }
}
'@
}

if ($Mode -eq 'Open') {
    [Yoga83ED.PmicChargeLimit]::CheckHandle()
    Write-Output 'Qualcomm battery manager opened and closed. No charge-limit command was sent.'
    return
}

[Yoga83ED.PmicChargeLimit]::Set($Limit)
Write-Output "Driver completed the request for $Limit% (restart below the ceiling by 5 percentage points)."
Write-Output 'This is not a hardware readback. Verify the setting by observing where charging stops.'

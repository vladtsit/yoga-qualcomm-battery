[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'Yoga83ED-ChargeLimit.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
    $scriptPath, [ref] $tokens, [ref] $parseErrors
)
if ($parseErrors.Count -ne 0) {
    throw ($parseErrors | Out-String)
}

# Compile both interop declarations without invoking any native function.
$sourceBlocks = $ast.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.StringConstantExpressionAst] -and
        $node.Value -match '^using System;' -and $node.Value -match 'namespace Yoga83ED'
}, $true)
if ($sourceBlocks.Count -ne 2) {
    throw 'Expected two interop source blocks.'
}
foreach ($block in $sourceBlocks) {
    $className = if ($block.Value -match 'class BatteryTelemetry') {
        'Yoga83ED.BatteryTelemetry'
    } elseif ($block.Value -match 'class PmicChargeLimit') {
        'Yoga83ED.PmicChargeLimit'
    } else {
        throw 'Unexpected interop class.'
    }
    if (-not ($className -as [type])) {
        Add-Type -TypeDefinition $block.Value -ErrorAction Stop
    }
}

if ([Runtime.InteropServices.Marshal]::SizeOf([type] [Yoga83ED.BatteryTelemetry+SystemBatteryState]) -ne 32) {
    throw 'SYSTEM_BATTERY_STATE layout must be 32 bytes.'
}
if ([Runtime.InteropServices.Marshal]::SizeOf([type] [Yoga83ED.BatteryTelemetry+SystemPowerStatus]) -ne 12) {
    throw 'SYSTEM_POWER_STATUS layout must be 12 bytes.'
}

try {
    & $scriptPath -Status -Mode Set -Limit 80 -WhatIf
    throw 'An invocation combining status and set was not rejected.'
} catch {
    if ($_.Exception.Message -notlike 'Use -Status on its own*') {
        throw
    }
}

try {
    & $scriptPath -Status -Limit 100
    throw 'An invocation combining status and limit was not rejected.'
} catch {
    if ($_.Exception.Message -notlike '-Limit is not used in status mode*') {
        throw
    }
}

try {
    & $scriptPath -Mode Set -Limit 79 -WhatIf
    throw 'An unsupported limit was not rejected.'
} catch [System.Management.Automation.ParameterBindingException] {
    # Expected. Argument validation runs before the script can open a device.
}

'All non-writing checks passed.'

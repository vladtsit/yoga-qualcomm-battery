# Yoga Qualcomm Battery

A PowerShell utility that switches the hardware charging ceiling between **80% and 100%** on a supported Lenovo Yoga Slim 7x. It also shows battery status using standard Windows APIs.

The script uses the installed Qualcomm driver. It does not install a driver, require a reboot, or change Secure Boot settings.

## Standalone UI

An independent [Yoga Qualcomm Battery UI](https://github.com/vladtsit/yoga-qualcomm-battery-ui) provides a fixed standalone Windows app with **40/60/80/100** charge options and 5-point hysteresis. The [v0.2.6 prerelease](https://github.com/vladtsit/yoga-qualcomm-battery-ui/releases/tag/v0.2.6) is the latest UI release. The UI is optional; this PowerShell utility does not require it.

This script repository remains the **80/100-only** source utility baseline. The newer UI repository supports **40/60/80/100**. The 40% and 60% options are experimental and physically unverified; the 80% and 100% settings are the source-utility baseline.

> **Usage warnings**
>
> - Review the source before running it. Elevation is needed only for `Open` and `Set` operations where the Windows device handle requires it; `Check` and `Status` do not require administrator rights.
> - The exact compatibility gate is intentional: Lenovo Yoga Slim 7x 14Q8X9, machine type 83ED, BIOS NHCN62WW, and the exact checked Qualcomm driver are required for charge control. Do not bypass it.
> - The script has no readback of the programmed threshold. Success only means the driver request completed; observe actual charging behavior and the battery level.
> - Firmware and charging behavior can be risky: stop use and disconnect or shut down if unexpected charging behavior occurs.
> - No support is provided for modified hardware, other Lenovo or Qualcomm configurations, or different BIOS/driver combinations.
> - The standalone UI is unsigned, so Windows SmartScreen may show a warning.

## Compatibility

| Feature | Requirements |
| --- | --- |
| Set the charge ceiling | Lenovo Yoga Slim 7x 14Q8X9, machine type **83ED**, BIOS **NHCN62WW**, and the checked ARM64 build of Qualcomm's `qcpmicglink8380.sys` from driver package `1.0.4458.2600` |
| Read battery status | Windows PowerShell 5.1 or PowerShell 7 on Windows. The status mode does not require the Lenovo model or the Qualcomm driver. Some readings may be unavailable on other machines. |

The driver file must match the SHA-256 digest in the script. If Windows Update changes the driver or BIOS, the script deliberately refuses to open the charge-control device or send a command. Do not remove the checks to make it run on another configuration.

## Usage

Download [Yoga83ED-ChargeLimit.ps1](Yoga83ED-ChargeLimit.ps1), review the source, then open PowerShell in its directory. No PowerShell modules are required.

### Read battery status

No administrator rights are needed.

```powershell
.\Yoga83ED-ChargeLimit.ps1 -Status
```

This shows AC connection, charging state, charge percentage, battery power, remaining energy, and estimated battery runtime when available. Positive battery power means charging and negative power means discharging. Zero means no net battery power was reported. It is not a measurement of AC adapter input or wall power. A blank reading is unavailable, not zero.

### Check compatibility

No administrator rights are needed. Running the script with no arguments does the same check.

```powershell
.\Yoga83ED-ChargeLimit.ps1 -Mode Check
```

### Set the charge ceiling

Open PowerShell as administrator. Each setting command sends one request and exits.

```powershell
# Optional. Open and close the driver handle without setting a limit.
.\Yoga83ED-ChargeLimit.ps1 -Mode Open

# Stop charging at 80%.
.\Yoga83ED-ChargeLimit.ps1 -Mode Set -Limit 80

# Or allow charging up to 100%.
.\Yoga83ED-ChargeLimit.ps1 -Mode Set -Limit 100
```

To preview a `Set` operation without opening the driver or sending a request, add `-WhatIf`. The compatibility check still runs.

Both presets request a **five-percentage-point restart gap**. The intended thresholds are approximately **75%/80%** and **95%/100%**, respectively. Selecting 100% raises the ceiling and does not disable charge control. Setting 80% with the battery already above 80% does not actively drain it.

### Verify the result

If charging has stopped at 80%, select 100% with the adapter connected and watch the battery level. It may take a few minutes to move. A rise above 80% verifies the switch more directly than the success message. Select 80% again when you want the lower ceiling.

The script does not read the programmed threshold back. Its success message means the driver completed the request. The status display reports battery telemetry, not the current firmware setting.

## How it works

- **Charge control** checks the Lenovo model, BIOS, Qualcomm service image path, and driver SHA-256. The script opens the battery manager exposed by the installed `qcpmicglink` driver and sends a single fixed-size request through `DeviceIoControl`. The request supplies an enable flag, target state of charge, and restart gap. Qualcomm firmware applies the threshold. Neither a background service nor a polling loop is needed.
- **Status** uses `GetSystemPowerStatus` and `CallNtPowerInformation(SystemBatteryState)`. It never opens the charge-control device. This is separate from changing the firmware setting.
- **Readback** is not implemented. Qualcomm's [upstream Linux discussion](https://lkml.iu.edu/2506.1/00515.html) describes firmware-side persistence and the lack of threshold readback over PMIC GLINK on this platform. The [Linux battery driver](https://github.com/torvalds/linux/blob/master/drivers/power/supply/qcom_battmgr.c) documents the equivalent firmware request.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| The exact driver or BIOS does not match | Run `-Mode Check` and note the mismatch. Battery status is still available through `-Status`. |
| Access is denied in `Open` or `Set` | Use an elevated PowerShell window. Do not change the device ACL. |
| The command completed but the percentage has not moved | Check that the adapter is connected, allow time for charging, and verify with `-Status` or the Windows battery indicator. |
| PowerShell blocks the script | Review the downloaded source and follow your Windows or organization execution policy. The script does not need a global execution-policy change. |

## Development

Run the non-writing checks on Windows:

```powershell
.\tests\Test-ChargeLimit.ps1
```

The checks parse the PowerShell script, compile its native declarations, verify the expected Windows structure sizes, and test that conflicting or unsupported invocations are rejected. They do not open the Qualcomm driver or send a charge request. Firmware behavior was verified separately on an 83ED. See [Contributing](CONTRIBUTING.md) and [Security](SECURITY.md).

This is an independent utility and is not affiliated with Lenovo, Qualcomm, or Microsoft.

## License

This project is licensed under the [MIT License](LICENSE). The software is provided without warranty and with limited liability, as described in the MIT License.

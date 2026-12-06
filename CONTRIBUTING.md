# Contributing

- Run `.\tests\Test-ChargeLimit.ps1` in Windows PowerShell 5.1 and PowerShell 7 before opening a change.
- Keep `-Status` independent of charge-control access and elevation. Keep any write behind an explicit `Set` request.
- For compatibility changes, identify the exact machine type, BIOS version, driver package version, and driver SHA-256. Do not remove compatibility checks or assume support from a similarly named laptop.
- When reporting hardware behavior, distinguish what the command returned from what the battery actually did. Do not include serial numbers, full device instance IDs, or unrelated diagnostic logs.

See [SECURITY.md](SECURITY.md) for security reports.

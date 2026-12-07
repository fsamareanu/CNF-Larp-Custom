#Requires -Version 5.1
# Compatibility entry point; canonical updater lives under migration.
& (Join-Path $PSScriptRoot 'migration\Update-Larp-Custom-DLSS-RR.ps1') @args

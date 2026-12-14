param([Parameter(Mandatory = $true)][ValidateSet("check", "unlock")][string]$Action)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Runtime.WindowsRuntime | Out-Null

$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
  $_.Name -eq "AsTask" -and
  $_.GetParameters().Count -eq 1 -and
  $_.GetParameters()[0].ParameterType.Name -eq "IAsyncOperation``1"
})[0]

function Await-WinRt($operation, $resultType) {
  $asTask = $asTaskGeneric.MakeGenericMethod($resultType)
  $task = $asTask.Invoke($null, @($operation))
  $task.Wait(-1) | Out-Null
  return $task.Result
}

[Windows.Security.Credentials.UI.UserConsentVerifier, Windows.Security.Credentials.UI, ContentType = WindowsRuntime] | Out-Null
[Windows.Security.Credentials.UI.UserConsentVerifierAvailability, Windows.Security.Credentials.UI, ContentType = WindowsRuntime] | Out-Null
[Windows.Security.Credentials.UI.UserConsentVerificationResult, Windows.Security.Credentials.UI, ContentType = WindowsRuntime] | Out-Null

$availability = Await-WinRt (
  [Windows.Security.Credentials.UI.UserConsentVerifier]::CheckAvailabilityAsync()
) ([Windows.Security.Credentials.UI.UserConsentVerifierAvailability])

if ($Action -eq "check") {
  if ([string]$availability -eq "Available") { "available" } else { "unavailable" }
  exit 0
}

if ([string]$availability -ne "Available") {
  "unavailable"
  exit 0
}

$result = Await-WinRt (
  [Windows.Security.Credentials.UI.UserConsentVerifier]::RequestVerificationAsync("Unlock LuckyGain")
) ([Windows.Security.Credentials.UI.UserConsentVerificationResult])

switch ([string]$result) {
  "Verified" { "verified" }
  "Canceled" { "canceled" }
  default { "failed" }
}

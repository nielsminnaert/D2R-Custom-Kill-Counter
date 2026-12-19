$ErrorActionPreference = 'Stop'
$log = Join-Path $PSScriptRoot 'GUI-debug.log'
try {
    Set-Content -LiteralPath $log -Value ('Starting CKC GUI: ' + (Get-Date))
    $scriptPath = Join-Path $PSScriptRoot 'GUI.ps1'
    $tokens = $null; $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath,[ref]$tokens,[ref]$errors)
    if ($errors.Count -gt 0) { throw (($errors | ForEach-Object { $_.ToString() }) -join "`r`n") }
    Add-Content -LiteralPath $log -Value 'Syntax check passed.'
    do { $global:CKCRestartGUI=$false; & $scriptPath } while ($global:CKCRestartGUI)
    Add-Content -LiteralPath $log -Value 'GUI script returned.'
    exit 0
} catch {
    $detail = ($_ | Out-String) + "`r`n" + $_.ScriptStackTrace
    Add-Content -LiteralPath $log -Value $detail
    try { Add-Type -AssemblyName System.Windows.Forms; [void][System.Windows.Forms.MessageBox]::Show($detail,'CKC Generator startup error') } catch {}
    Write-Host $detail
    exit 1
}

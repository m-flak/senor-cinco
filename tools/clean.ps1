<#
.SYNOPSIS
    Removes the installed sr5 mod from the game folder.

.DESCRIPTION
    Deletes only what this mod installs:
      - archive\pc\mod\sr5.archive and sr5.archive.xl
      - r6\scripts\sr5
      - r6\storages\sr5\settings.json and turf_config.json

    Kept unless asked for:
      - r6\storages\sr5\turf_state_*.json   (save progress!)  -> -Saves
      - r6\logs\mods\sr5__*.log                               -> -Logs

    Ignores WolvenKit's install_log.xml on purpose: it lists the game's shared
    redscript log, and only knows about the latest install, so it misses
    files from earlier ones.

.EXAMPLE
    pwsh -File tools\clean.ps1 -WhatIf
    pwsh -File tools\clean.ps1
    pwsh -File tools\clean.ps1 -Saves -Logs
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$GameDir = "T:\SteamLibrary\steamapps\common\Cyberpunk 2077",
    # Also delete turf_state_*.json. Saves made with the mod lose their turf progress.
    [switch]$Saves,
    # Also delete this mod's RedLogger logs.
    [switch]$Logs
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath (Join-Path $GameDir "bin\x64\Cyberpunk2077.exe") -PathType Leaf)) {
    throw "'$GameDir' isn't a Cyberpunk 2077 folder. Check -GameDir."
}
if (Get-Process Cyberpunk2077 -ErrorAction Ignore) {
    throw "Cyberpunk 2077 is running. Close it first."
}

$storage = Join-Path $GameDir "r6\storages\sr5"
$targets = @(
    Join-Path $GameDir "archive\pc\mod\sr5.archive"
    Join-Path $GameDir "archive\pc\mod\sr5.archive.xl"
    Join-Path $GameDir "r6\scripts\sr5"
    Join-Path $storage "settings.json"
    Join-Path $storage "turf_config.json"
)

$states = @(Get-ChildItem -Path (Join-Path $storage "turf_state_*.json") -File -ErrorAction Ignore)
if ($Saves) { $targets += $states.FullName }
if ($Logs) {
    $targets += @(Get-ChildItem -Path (Join-Path $GameDir "r6\logs\mods\sr5__*.log") -File -ErrorAction Ignore).FullName
}

$removed = 0
foreach ($t in $targets) {
    if (-not $t -or -not (Test-Path -LiteralPath $t)) { continue }
    $rel = [IO.Path]::GetRelativePath($GameDir, $t)
    if ($PSCmdlet.ShouldProcess($rel, "Delete")) {
        Remove-Item -LiteralPath $t -Recurse -Force -Confirm:$false
        Write-Host "deleted  $rel"
        $removed++
    }
}

# drop the storage folder too, but only once it's empty
if ((Test-Path -LiteralPath $storage) -and -not (Get-ChildItem -LiteralPath $storage -Force)) {
    if ($PSCmdlet.ShouldProcess("r6\storages\sr5", "Delete empty folder")) {
        Remove-Item -LiteralPath $storage -Confirm:$false
    }
}

if ($states.Count -gt 0 -and -not $Saves) {
    Write-Host "kept     $($states.Count) turf_state file(s); use -Saves to delete them" -ForegroundColor Yellow
}
if (-not $WhatIfPreference) {
    Write-Host "Done, removed $removed item(s)." -ForegroundColor Green
}

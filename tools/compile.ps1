<#
.SYNOPSIS
    Compile-checks the sr5 redscript sources against the installed game + mods,
    without touching the game install.

.DESCRIPTION
    Builds a throwaway r6 tree (default: %TEMP%\sr5-scc) containing:
      - a copy of the game's pristine r6\cache\final.redscripts
      - every .reds under the game's r6\scripts (installed mods)
      - every .reds shipped by RED4ext plugins (red4ext\plugins\*), picking the
        scripts\game\<version> folder that matches the installed game
      - this project's source\resources\r6\scripts\sr5
    then runs the game's own redscript compiler (engine\tools\scc.exe) on it and
    prints only the ERROR / WARN diagnostics.

    Exit code is the compiler's: 0 = compiled, non-zero = failed.

.EXAMPLE
    pwsh -File tools\compile.ps1
    pwsh -File tools\compile.ps1 -ShowAll
    pwsh -File tools\compile.ps1 -GameDir "D:\Games\Cyberpunk 2077"
#>
param(
    [string]$GameDir = "T:\SteamLibrary\steamapps\common\Cyberpunk 2077",
    [string]$BuildDir = (Join-Path $env:TEMP "sr5-scc"),
    # Print the full compiler output instead of just diagnostics.
    [switch]$ShowAll
)

$ErrorActionPreference = "Stop"

$projectScripts = Join-Path $PSScriptRoot "..\source\resources\r6\scripts" | Resolve-Path
$scc            = Join-Path $GameDir "engine\tools\scc.exe"
$bundle         = Join-Path $GameDir "r6\cache\final.redscripts"
$gameScripts    = Join-Path $GameDir "r6\scripts"
$pluginsDir     = Join-Path $GameDir "red4ext\plugins"

foreach ($p in @($scc, $bundle, $gameScripts)) {
    if (-not (Test-Path $p)) {
        Write-Error "Missing '$p'. Check -GameDir, or verify game files in Steam if the cache is gone."
    }
}

$cacheOut   = Join-Path $BuildDir "r6\cache"
$scriptsOut = Join-Path $BuildDir "r6\scripts"
$pluginsOut = Join-Path $scriptsOut "_red4ext"

# --- fresh build tree -------------------------------------------------------
if (Test-Path $BuildDir) { Remove-Item -Recurse -Force $BuildDir }
New-Item -ItemType Directory -Force $cacheOut, $pluginsOut | Out-Null

Copy-Item $bundle $cacheOut

# installed mods, then this project's sources on top
robocopy $gameScripts    $scriptsOut *.reds /S /NFL /NDL /NJH /NJS /NP | Out-Null
robocopy $projectScripts $scriptsOut *.reds /S /NFL /NDL /NJH /NJS /NP | Out-Null

# --- RED4ext plugin scripts -------------------------------------------------
# Game version as a comparable number: "2.5" -> 250, "2.31" -> 231
$exe = Join-Path $GameDir "bin\x64\Cyberpunk2077.exe"
$gameVer = 0
if (Test-Path $exe) {
    $v = (Get-Item $exe).VersionInfo.ProductVersion -split '\.'
    $gameVer = [int]$v[0] * 100 + [int](($v[1] + "0").Substring(0, 2))
}

if (Test-Path $pluginsDir) {
    $all = Get-ChildItem $pluginsDir -Recurse -Filter *.reds
    $versioned = $all | Where-Object { $_.FullName -match '\\scripts\\game\\(\d+)_(\d+)\\' }
    $plain     = $all | Where-Object { $_.FullName -notmatch '\\scripts\\game\\' }

    $pick = @($plain)

    # per plugin, keep only the highest game\<ver> folder not newer than the game
    $versioned | Group-Object { ($_.FullName -split '\\scripts\\game\\')[0] } | ForEach-Object {
        $byVer = $_.Group | Group-Object {
            $m = [regex]::Match($_.FullName, '\\scripts\\game\\(\d+)_(\d+)\\')
            [int]$m.Groups[1].Value * 100 + [int]$m.Groups[2].Value
        } | Sort-Object { [int]$_.Name } -Descending
        $best = $byVer | Where-Object { $gameVer -eq 0 -or [int]$_.Name -le $gameVer } | Select-Object -First 1
        if ($best) { $pick += $best.Group }
    }

    foreach ($f in $pick) {
        $flat = $f.FullName.Substring($pluginsDir.Length + 1).Replace('\', '_')
        Copy-Item $f.FullName (Join-Path $pluginsOut $flat)
    }
}

# --- compile ----------------------------------------------------------------
$out  = & $scc -compile $scriptsOut 2>&1 | Out-String -Width 400
$code = $LASTEXITCODE

if ($ShowAll) {
    $out
} else {
    $keep = $false
    foreach ($l in ($out -split "`r?`n")) {
        if ($l -match '^\[(ERROR|WARN)') { $keep = $true }
        elseif ($l -match '^\[INFO')     { $keep = $false }
        if ($keep) { $l.Replace("$scriptsOut\", "") }
    }
}

if ($code -eq 0) {
    Write-Host "OK - compiled cleanly" -ForegroundColor Green
} else {
    Write-Host "FAILED (scc exit $code)" -ForegroundColor Red
}
exit $code

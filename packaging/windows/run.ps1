# Runs tosdnw_boot.exe once on Windows and keeps what it printed and wrote. Started on the console by top-recomp's win_console.ps1 (the game opens a window,
# so it needs a desktop) from scripts/windows-run.sh. Folder layout (made by that script):
#   bin\tosdnw_boot.exe   game\<name>\ (an extracted Wii game: sys, files)   game\nand\   in\<script files>   out\<run>\ (made here)
#
#   powershell -ExecutionPolicy Bypass -File run.ps1 -Run NAME -Game wii-us -Seconds 125 [-Options 'A=1;B=2'] [-InputScript FILE] [-Shots N]
#
#   -Run NAME         the folder out\NAME receives game.log, exit-code.txt, done.txt, audio.wav (GCRECOMP_DUMP_AUDIO) and shots\ (TOSDNW_SCREENSHOT_DIR)
#   -Game NAME        the folder of the extracted game in game\ (its nand\ is the sibling game\nand)
#   -Seconds N        the harness stops the game after N seconds (the first argument after the game folder)
#   -Options          environment variables for the game
#   -InputScript FILE a scripted-input file in in\ (gcrecomp docs/INPUT_SCRIPT.md): TOS_SCRIPT=@FILE
#   -Shots N          keep at most N screenshots (TOSDNW_MAX_SHOTS); none when 0
#
# done.txt is written last: the caller waits for it. The game is ended when it has not stopped 120 s after its own time limit.
param([Parameter(Mandatory)][string]$Run, [string]$Game = 'wii-us', [int]$Seconds = 60, [string]$Options = '', [string]$InputScript = '', [int]$Shots = 0)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
$out = Join-Path $PSScriptRoot "out\$Run"
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $out
New-Item -ItemType Directory -Force -Path $out, "$out\shots" | Out-Null

$env:GCRECOMP_DUMP_AUDIO = Join-Path $out 'audio.wav'
if ($Shots -gt 0) { $env:TOSDNW_SCREENSHOT_DIR = Join-Path $out 'shots'; $env:TOSDNW_MAX_SHOTS = "$Shots" }
if ($InputScript -ne '') {
  $env:TOS_SCRIPT = '@' + (Join-Path $PSScriptRoot "in\$InputScript")
  $env:SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT = '0xffff/0xffff'  # a scripted run must not get the machine's pads too
}
foreach ($o in ($Options -split ';' | Where-Object { $_ -match '^\s*\w+=' })) { $k, $v = $o.Split('=', 2); [Environment]::SetEnvironmentVariable($k.Trim(), $v.Trim(), 'Process') }

$os = Get-CimInstance Win32_OperatingSystem
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
@("date: $(Get-Date -Format o)", "run: $Run", "game: $Game", "seconds: $Seconds", "options: $Options", "script: $InputScript",
  "os: $($os.Caption) $($os.Version)", "cpu: $($cpu.Name) ($($cpu.NumberOfLogicalProcessors) threads)",
  (Get-CimInstance Win32_VideoController | ForEach-Object { "gpu: $($_.Name) driver $($_.DriverVersion)" }),
  "sha256 tosdnw_boot.exe: $((Get-FileHash bin\tosdnw_boot.exe -Algorithm SHA256).Hash.ToLower())") | Set-Content -Encoding utf8 "$out\machine.txt"

$p = Start-Process -FilePath (Join-Path $PSScriptRoot 'bin\tosdnw_boot.exe') -ArgumentList "game\$Game", "$Seconds" `
  -WorkingDirectory $PSScriptRoot -RedirectStandardOutput "$out\game.log" -RedirectStandardError "$out\game.err.log" -PassThru
$null = $p.Handle   # keeps the handle: without it ExitCode is empty once the process is gone
$started = Get-Date
$p.WaitForExit(($Seconds + 120) * 1000) | Out-Null
if (-not $p.HasExited) {
  "not stopped $([int]((Get-Date) - $started).TotalSeconds) s after the start: ended" | Set-Content -Encoding ascii "$out\hang.txt"
  Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
  $p.WaitForExit(5000) | Out-Null
}
"$($p.ExitCode)" | Set-Content -Encoding ascii "$out\exit-code.txt"
Get-Date -Format o | Set-Content -Encoding ascii "$out\done.txt"

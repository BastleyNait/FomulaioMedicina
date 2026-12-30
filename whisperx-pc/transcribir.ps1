# Uso: powershell -ExecutionPolicy Bypass -File transcribir.ps1 "C:\ruta\audio.mp3" [modelo]
param([Parameter(Mandatory=$true)][string]$Audio, [string]$Modelo = "large-v3")
$venv = "$HOME\whisperx-env"

# --- Buscar FFmpeg (winget no siempre actualiza el PATH) ---
$env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User") + ";" + $env:Path
if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
  $buscar = @("$env:LOCALAPPDATA\Microsoft\WinGet\Packages", "$env:LOCALAPPDATA\Microsoft\WinGet\Links", "C:\ffmpeg", "$env:ProgramFiles\ffmpeg", "C:\ProgramData\chocolatey\bin")
  $ff = $buscar | Where-Object { Test-Path $_ } | ForEach-Object { Get-ChildItem $_ -Recurse -Filter ffmpeg.exe -ErrorAction SilentlyContinue } | Select-Object -First 1
  if ($ff) { $env:Path = $ff.DirectoryName + ";" + $env:Path; Write-Host "FFmpeg encontrado en $($ff.DirectoryName)" -ForegroundColor Green }
  else {
    Write-Host "No se encontro FFmpeg. Instalalo con:  winget install -e --id Gyan.FFmpeg" -ForegroundColor Red
    Write-Host "Luego cierra y abre PowerShell y vuelve a ejecutar este script." -ForegroundColor Red
    exit 1
  }
}
$gpu = & "$venv\Scripts\python.exe" -c "import torch; print(torch.cuda.is_available())"
if ($gpu -eq "True") { $dev="cuda"; $ct="float16"; $bs=16 } else { $dev="cpu"; $ct="int8"; $bs=8 }
$out = Join-Path (Split-Path -Parent (Resolve-Path $Audio)) ([IO.Path]::GetFileNameWithoutExtension($Audio) + "_transcripcion")
New-Item -ItemType Directory -Force -Path $out | Out-Null
Write-Host "Transcribiendo con $Modelo en $dev ..." -ForegroundColor Cyan
& "$venv\Scripts\whisperx.exe" $Audio --model $Modelo --language es --device $dev --compute_type $ct --batch_size $bs `
  --align_model jonatasgrosman/wav2vec2-large-xlsr-53-spanish --output_dir $out --output_format all
if ($LASTEXITCODE -ne 0) { Write-Host "Fallo la transcripcion (ver error arriba)." -ForegroundColor Red; exit 1 }
Write-Host "Listo: $out" -ForegroundColor Green

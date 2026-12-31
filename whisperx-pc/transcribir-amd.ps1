# Transcripcion con GPU AMD (Vulkan) usando whisper.cpp + modelo large-v3 (precision completa FP16)
# Uso: powershell -ExecutionPolicy Bypass -File transcribir-amd.ps1 "C:\ruta\audio.m4a"
#      powershell -ExecutionPolicy Bypass -File transcribir-amd.ps1 -SoloInstalar
param([string]$Audio, [switch]$SoloInstalar)
if (-not $Audio -and -not $SoloInstalar) { throw "Indica el audio: transcribir-amd.ps1 C:\ruta\audio.m4a" }
$ErrorActionPreference = "Stop"
$base   = "$HOME\whisper-amd"
$modelo = "$base\ggml-large-v3.bin"
New-Item -ItemType Directory -Force -Path $base | Out-Null

function Refrescar-Path {
  $env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User") + ";" + $env:Path
  $vk = [Environment]::GetEnvironmentVariable("VULKAN_SDK","Machine"); if ($vk) { $env:VULKAN_SDK = $vk }
}
Refrescar-Path

# ---------- 1. FFmpeg ----------
if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
  $ff = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet" -Recurse -Filter ffmpeg.exe -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $ff) {
    Write-Host "Instalando FFmpeg..." -ForegroundColor Cyan
    winget install -e --id Gyan.FFmpeg --accept-source-agreements --accept-package-agreements
    Refrescar-Path
    $ff = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet" -Recurse -Filter ffmpeg.exe -ErrorAction SilentlyContinue | Select-Object -First 1
  }
  if ($ff) { $env:Path = $ff.DirectoryName + ";" + $env:Path }
}
if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) { throw "No se encontro FFmpeg." }

# ---------- 2. whisper.cpp con Vulkan ----------
$cli = Get-ChildItem $base -Recurse -Filter whisper-cli.exe -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $cli) {
  # 2a. Intentar binario oficial precompilado con Vulkan
  Write-Host "Buscando binario de whisper.cpp con Vulkan..." -ForegroundColor Cyan
  try {
    $rel = Invoke-RestMethod "https://api.github.com/repos/ggml-org/whisper.cpp/releases/latest" -Headers @{ "User-Agent" = "ps" }
    $asset = $rel.assets | Where-Object { $_.name -match "vulkan" -and $_.name -match "x64" -and $_.name -match "\.zip$" } | Select-Object -First 1
  } catch { $asset = $null }
  if ($asset) {
    Write-Host "Descargando $($asset.name)..." -ForegroundColor Cyan
    Invoke-WebRequest $asset.browser_download_url -OutFile "$base\wcpp.zip"
    Expand-Archive "$base\wcpp.zip" -DestinationPath "$base\bin" -Force
  } else {
    # 2b. Compilar desde el codigo fuente (solo la primera vez, ~15-30 min)
    Write-Host "No hay binario Vulkan oficial: se compilara whisper.cpp (solo la primera vez)." -ForegroundColor Yellow
    winget install -e --id Git.Git --accept-source-agreements --accept-package-agreements
    winget install -e --id Kitware.CMake --accept-source-agreements --accept-package-agreements
    winget install -e --id KhronosGroup.VulkanSDK --accept-source-agreements --accept-package-agreements
    winget install -e --id Microsoft.VisualStudio.2022.BuildTools --accept-source-agreements --accept-package-agreements `
      --override "--wait --quiet --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
    Refrescar-Path
    if (-not $env:VULKAN_SDK) { $sdk = Get-ChildItem "C:\VulkanSDK" -Directory | Sort-Object Name -Descending | Select-Object -First 1; if ($sdk) { $env:VULKAN_SDK = $sdk.FullName } }
    if (-not (Test-Path "$base\src")) { git clone --depth 1 https://github.com/ggml-org/whisper.cpp.git "$base\src" }
    Push-Location "$base\src"
    cmake -B build -DGGML_VULKAN=1
    cmake --build build -j --config Release
    Pop-Location
  }
  $cli = Get-ChildItem $base -Recurse -Filter whisper-cli.exe -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $cli) { throw "No se pudo obtener whisper-cli.exe (ver errores arriba)." }
}
Write-Host "whisper-cli: $($cli.FullName)" -ForegroundColor Green

# ---------- 3. Modelo large-v3 (FP16, maxima precision, ~3 GB) ----------
if (-not (Test-Path $modelo)) {
  Write-Host "Descargando modelo large-v3 (~3 GB)..." -ForegroundColor Cyan
  $ProgressPreference = "SilentlyContinue"
  Invoke-WebRequest "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3.bin" -OutFile $modelo
  $ProgressPreference = "Continue"
}

if ($SoloInstalar) { Write-Host "whisper.cpp listo." -ForegroundColor Green; return }

# ---------- 4. Convertir audio a WAV 16 kHz mono ----------
$audioAbs = (Resolve-Path $Audio).Path
$nombre = [IO.Path]::GetFileNameWithoutExtension($audioAbs)
$out = Join-Path (Split-Path -Parent $audioAbs) ($nombre + "_transcripcion")
New-Item -ItemType Directory -Force -Path $out | Out-Null
$wav = Join-Path $out "$nombre.wav"
Write-Host "Convirtiendo audio a WAV..." -ForegroundColor Cyan
ffmpeg -y -loglevel error -i $audioAbs -ar 16000 -ac 1 -c:a pcm_s16le $wav
if ($LASTEXITCODE -ne 0) { throw "FFmpeg no pudo convertir el audio." }

# ---------- 5. Transcribir en la GPU ----------
Write-Host "Transcribiendo con large-v3 en la GPU (busca 'ggml_vulkan: Found ... AMD Radeon' abajo)..." -ForegroundColor Cyan
# Solo .txt, sin tiempos; el texto no se muestra en consola (solo el progreso)
# -mc 0: no reutiliza el texto anterior como contexto (evita que Whisper entre en bucles repitiendo frases)
& $cli.FullName -m $modelo -f $wav -l es -bs 5 -bo 5 -mc 0 -pp -nt `
  -otxt -of (Join-Path $out $nombre) | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Fallo la transcripcion (ver error arriba)." }
Remove-Item $wav
Write-Host "Listo: $(Join-Path $out "$nombre.txt")" -ForegroundColor Green

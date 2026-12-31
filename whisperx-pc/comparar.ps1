# Compara tinyasr (CPU) contra Whisper large-v3 (whisper.cpp, GPU AMD por Vulkan) en todos los audios de una carpeta.
# Uso: powershell -ExecutionPolicy Bypass -File comparar.ps1 "C:\Users\usuario\Downloads\visitas camayo"
# Resultado: <carpeta>\comparacion\<audio>_tinyasr.txt, <audio>_whisper.txt y resumen.txt (tiempos)
param([Parameter(Mandatory=$true)][string]$Carpeta)
$ErrorActionPreference = "Stop"
# Ejecuta un programa externo sin que PowerShell 5 trate su salida de progreso (stderr) como error
function Ejecutar([string]$exe, [string[]]$argumentos) {
  $prev = $ErrorActionPreference; $ErrorActionPreference = "Continue"
  & $exe @argumentos 2>&1 | Out-Null
  $code = $LASTEXITCODE; $ErrorActionPreference = $prev; return $code
}
$ProgressPreference = "SilentlyContinue"

# ---------- 1. Whisper (whisper.cpp + Vulkan): reutiliza la instalacion de transcribir-amd.ps1 ----------
& "$PSScriptRoot\transcribir-amd.ps1" -SoloInstalar
$wbase  = "$HOME\whisper-amd"
$wcli   = (Get-ChildItem $wbase -Recurse -Filter whisper-cli.exe | Select-Object -First 1).FullName
$wmodel = "$wbase\ggml-large-v3.bin"
$env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User") + ";" + $env:Path
if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
  $ff = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet" -Recurse -Filter ffmpeg.exe -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($ff) { $env:Path = $ff.DirectoryName + ";" + $env:Path } else { throw "No se encontro FFmpeg." }
}

# ---------- 2. tinyasr: ejecutable (incluido en el repo) y modelos ----------
$tcli  = "$PSScriptRoot\bin\tinyasr-cli.exe"
if (-not (Test-Path $tcli)) { throw "Falta $tcli (haz git pull)." }
$tbase = "$HOME\tinyasr-models"
New-Item -ItemType Directory -Force -Path $tbase | Out-Null
$commit = "388ffb2eb7d3ba39d9c6b39272f2d6a47b1dc454"   # misma version con la que se compilo tinyasr-cli.exe
foreach ($f in @("en-es-it-pt.tzf", "silero_vad.onnx", "tinypar.tpar")) {
  $dst = "$tbase\$f"
  if (-not (Test-Path $dst)) {
    Write-Host "Descargando modelo tinyasr $f ..." -ForegroundColor Cyan
    Invoke-WebRequest "https://github.com/dkaraush/tinyasr/raw/$commit/models/$f.gz" -OutFile "$dst.gz"
    $in = [IO.File]::OpenRead("$dst.gz"); $out = [IO.File]::Create($dst)
    $gz = New-Object IO.Compression.GZipStream($in, [IO.Compression.CompressionMode]::Decompress)
    $gz.CopyTo($out); $gz.Close(); $out.Close(); $in.Close(); Remove-Item "$dst.gz"
  }
}

# ---------- 3. Recorrer los audios ----------
$exts = @(".m4a",".mp3",".wav",".ogg",".opus",".aac",".flac",".wma",".mp4",".amr",".3gp",".webm")
$audios = Get-ChildItem -LiteralPath $Carpeta -File | Where-Object { $exts -contains $_.Extension.ToLower() }
if (-not $audios) { throw "No hay audios en $Carpeta" }
$res = Join-Path $Carpeta "comparacion"
New-Item -ItemType Directory -Force -Path $res | Out-Null
$tmp = Join-Path $env:TEMP "comparar_asr"; New-Item -ItemType Directory -Force -Path $tmp | Out-Null
$resumen = @("audio`tduracion_min`ttinyasr_seg`twhisper_seg")
$i = 0
foreach ($a in $audios) {
  $i++; $n = $a.BaseName
  Write-Host "`n[$i/$($audios.Count)] $($a.Name)" -ForegroundColor Cyan
  $wav = "$tmp\a.wav"; $f32 = "$tmp\a.f32"
  ffmpeg -y -loglevel error -i $a.FullName -ar 16000 -ac 1 -c:a pcm_s16le $wav
  if ($LASTEXITCODE -ne 0) { Write-Host "  no se pudo leer el audio, se salta" -ForegroundColor Red; continue }
  ffmpeg -y -loglevel error -i $wav -f f32le -ar 16000 -ac 1 $f32
  $dur = (Get-Item $wav).Length / 32000 / 60

  Write-Host "  tinyasr..." -ForegroundColor Yellow
  $t = Measure-Command { $null = Ejecutar $tcli @("$tbase\en-es-it-pt.tzf", "$tbase\silero_vad.onnx", "$tbase\tinypar.tpar", $f32, (Join-Path $res "${n}_tinyasr.txt"), "es") }
  Write-Host ("  tinyasr: {0:N0} s" -f $t.TotalSeconds)

  Write-Host "  whisper large-v3 (GPU)..." -ForegroundColor Yellow
  $w = Measure-Command { $null = Ejecutar $wcli @("-m", $wmodel, "-f", $wav, "-l", "es", "-bs", "5", "-bo", "5", "-mc", "0", "-nt", "-otxt", "-of", (Join-Path $res "${n}_whisper")) }
  Write-Host ("  whisper: {0:N0} s" -f $w.TotalSeconds)

  $resumen += ("{0}`t{1:N1}`t{2:N0}`t{3:N0}" -f $a.Name, $dur, $t.TotalSeconds, $w.TotalSeconds)
}
Remove-Item -Recurse -Force $tmp
$resumen | Set-Content -Encoding UTF8 (Join-Path $res "resumen.txt")
Write-Host "`nListo. Resultados en: $res" -ForegroundColor Green

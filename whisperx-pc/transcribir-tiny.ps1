# Transcribe con tinyasr (sin Whisper) todos los audios de una carpeta, o un solo audio.
# Uso: powershell -ExecutionPolicy Bypass -File transcribir-tiny.ps1 "C:\Users\usuario\Downloads\visitas camayo"
# Resultado: <carpeta>\transcripciones\<audio>.txt
param([Parameter(Mandatory=$true)][string]$Ruta)
$ErrorActionPreference = "Stop"
# Ejecuta un programa externo sin que PowerShell 5 trate su salida de progreso (stderr) como error
function Ejecutar([string]$exe, [string[]]$argumentos) {
  $prev = $ErrorActionPreference; $ErrorActionPreference = "Continue"
  & $exe @argumentos 2>&1 | Out-Null
  $code = $LASTEXITCODE; $ErrorActionPreference = $prev; return $code
}
$ProgressPreference = "SilentlyContinue"

# ---------- FFmpeg ----------
$env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User") + ";" + $env:Path
if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
  $ff = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet" -Recurse -Filter ffmpeg.exe -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $ff) {
    Write-Host "Instalando FFmpeg..." -ForegroundColor Cyan
    winget install -e --id Gyan.FFmpeg --accept-source-agreements --accept-package-agreements
    $ff = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet" -Recurse -Filter ffmpeg.exe -ErrorAction SilentlyContinue | Select-Object -First 1
  }
  if ($ff) { $env:Path = $ff.DirectoryName + ";" + $env:Path } else { throw "No se encontro FFmpeg." }
}

# ---------- tinyasr: ejecutable y modelos ----------
$tcli = "$PSScriptRoot\bin\tinyasr-cli.exe"
if (-not (Test-Path $tcli)) { throw "Falta $tcli (haz git pull)." }
$tbase = "$HOME\tinyasr-models"
New-Item -ItemType Directory -Force -Path $tbase | Out-Null
$commit = "388ffb2eb7d3ba39d9c6b39272f2d6a47b1dc454"
foreach ($f in @("en-es-it-pt.tzf", "silero_vad.onnx", "tinypar.tpar")) {
  $dst = "$tbase\$f"
  if (-not (Test-Path $dst)) {
    Write-Host "Descargando modelo $f ..." -ForegroundColor Cyan
    Invoke-WebRequest "https://github.com/dkaraush/tinyasr/raw/$commit/models/$f.gz" -OutFile "$dst.gz"
    $in = [IO.File]::OpenRead("$dst.gz"); $out = [IO.File]::Create($dst)
    $gz = New-Object IO.Compression.GZipStream($in, [IO.Compression.CompressionMode]::Decompress)
    $gz.CopyTo($out); $gz.Close(); $out.Close(); $in.Close(); Remove-Item "$dst.gz"
  }
}

# ---------- Audios ----------
$exts = @(".m4a",".mp3",".wav",".ogg",".opus",".aac",".flac",".wma",".mp4",".amr",".3gp",".webm")
$item = Get-Item -LiteralPath $Ruta
if ($item.PSIsContainer) {
  $audios = Get-ChildItem -LiteralPath $item.FullName -File | Where-Object { $exts -contains $_.Extension.ToLower() }
  $res = Join-Path $item.FullName "transcripciones"
} else { $audios = @($item); $res = Join-Path $item.DirectoryName "transcripciones" }
if (-not $audios) { throw "No hay audios en $Ruta" }
New-Item -ItemType Directory -Force -Path $res | Out-Null
$f32 = Join-Path $env:TEMP "tinyasr_audio.f32"

$i = 0
foreach ($a in $audios) {
  $i++
  Write-Host "[$i/$($audios.Count)] $($a.Name) ... " -NoNewline
  ffmpeg -y -loglevel error -i $a.FullName -f f32le -ar 16000 -ac 1 $f32
  if ($LASTEXITCODE -ne 0) { Write-Host "no se pudo leer, se salta" -ForegroundColor Red; continue }
  $txt = Join-Path $res ($a.BaseName + ".txt")
  $t = Measure-Command { $script:rc = Ejecutar $tcli @("$tbase\en-es-it-pt.tzf", "$tbase\silero_vad.onnx", "$tbase\tinypar.tpar", $f32, $txt, "es") }
  if ($script:rc -ne 0) { Write-Host "fallo (codigo $($script:rc))" -ForegroundColor Red; continue }
  Write-Host ("ok ({0:N0} s)" -f $t.TotalSeconds) -ForegroundColor Green
}
Remove-Item -Force $f32 -ErrorAction SilentlyContinue
Write-Host "`nListo. Transcripciones en: $res" -ForegroundColor Green

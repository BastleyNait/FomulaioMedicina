# Uso: powershell -ExecutionPolicy Bypass -File transcribir.ps1 "C:\ruta\audio.mp3" [modelo]
param([Parameter(Mandatory=$true)][string]$Audio, [string]$Modelo = "large-v3")
$venv = "$HOME\whisperx-env"
$gpu = & "$venv\Scripts\python.exe" -c "import torch; print(torch.cuda.is_available())"
if ($gpu -eq "True") { $dev="cuda"; $ct="float16"; $bs=16 } else { $dev="cpu"; $ct="int8"; $bs=8 }
$out = Join-Path (Split-Path -Parent (Resolve-Path $Audio)) ([IO.Path]::GetFileNameWithoutExtension($Audio) + "_transcripcion")
New-Item -ItemType Directory -Force -Path $out | Out-Null
Write-Host "Transcribiendo con $Modelo en $dev ..." -ForegroundColor Cyan
& "$venv\Scripts\whisperx.exe" $Audio --model $Modelo --language es --device $dev --compute_type $ct --batch_size $bs `
  --align_model jonatasgrosman/wav2vec2-large-xlsr-53-spanish --output_dir $out --output_format all
Write-Host "Listo: $out" -ForegroundColor Green

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$ghdl = 'C:\msys64\ucrt64\bin\ghdl.exe'
$env:PATH = 'C:\msys64\ucrt64\bin;C:\msys64\usr\bin;' + $env:PATH
$work = Join-Path $root 'build\cp1610'

if (-not (Test-Path -LiteralPath $ghdl)) {
  throw "GHDL no encontrado: $ghdl"
}

New-Item -ItemType Directory -Path $work -Force | Out-Null

& $ghdl -a --std=08 --workdir=$work (Join-Path $root 'src\intv\intv_pkg.vhd')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $ghdl -a --std=08 --workdir=$work (Join-Path $root 'src\intv\cp1610_core.vhd')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $ghdl -a --std=08 --workdir=$work (Join-Path $root 'sim\tb_cp1610_core.vhd')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $ghdl -a --std=08 --workdir=$work (Join-Path $root 'sim\tb_cp1610_fault.vhd')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $ghdl -e --std=08 --workdir=$work tb_cp1610_core
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $ghdl -r --std=08 --workdir=$work tb_cp1610_core --assert-level=error
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $ghdl -e --std=08 --workdir=$work tb_cp1610_fault
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $ghdl -r --std=08 --workdir=$work tb_cp1610_fault --assert-level=error
exit $LASTEXITCODE

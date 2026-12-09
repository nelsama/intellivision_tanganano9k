# Reads the board's UART report (115200 8N1) for a few seconds.
#   powershell -File tools/uart.ps1 -Port COM3 -Seconds 5
# Fields are explained in docs/prueba_en_placa.md.
param([string]$Port = "COM3", [int]$Seconds = 5)
$p = New-Object System.IO.Ports.SerialPort $Port, 115200
$p.ReadBufferSize = 1048576
$p.Open()
Start-Sleep $Seconds
$p.ReadExisting()
$p.Close()

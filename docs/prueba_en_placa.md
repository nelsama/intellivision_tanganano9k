# Prueba en la Tang Nano 9K

Carga un juego desde la flash SPI de la placa (todavía no hay menú de SD).

## 1. Bitstream

Si cambiaste algo en `src/`, recompílalo. En Gowin IDE abre `INTV_TN9K.gprj` y
pulsa Run All, o por línea de comandos:

```
C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe fit/tn9k_pnr.tcl
```

Cárgalo en la SRAM del FPGA (volátil; hay que repetirlo al quitar la
alimentación). Con el programador de Gowin, como en el core de PC Engine:

```
cd C:\Gowin\Gowin_V1.9.12.03_x64\Programmer\bin
programmer_cli.exe --device GW1NR-9C --operation_index 2 --fsFile D:/Proyectos/Intellivision_TN9k/impl/pnr/intv_tn9k.fs
```

(openFPGALoader no abre el USB de la placa mientras el cable use el
controlador de Gowin.)

## 2. Juego (flash SPI externa)

Genera la imagen (BIOS de `bios/` + un cartucho de tu carpeta de ROMs):

```
bash sim/miasmark.sh flash "Astrosmash (USA, Europe).int"
```

Grábala en la flash externa con el programador de Gowin (la operación
`exFlash ... in bscan`; tarda unos 3,5 minutos):

```
programmer_cli.exe --device GW1NR-9C --operation_index 13 --spiaddr 0x000000 --fsFile D:/Proyectos/Intellivision_TN9k/build/flash/Astrosmash__USA__Europe_.bin
```

Las operaciones 9, 31 y 32 (`--mcuFile`) fallan con "spi flash not found"
aunque la detección (`--operation_index 51`) ve la P25Q32. Después carga el
bitstream otra vez (paso 1): la imagen se copia al arrancar.

Con la interfaz gráfica: *External Flash Mode*, *exFlash C Bin Erase, Program*,
dirección `0x000000`.

La imagen contiene BIOS y juego: no la subas ni la compartas.

## 3. LEDs

| LED | Encendido significa |
|---|---|
| 0 | PLL enganchado |
| 1 | la flash SPI respondió |
| 2 | la imagen es válida |
| 3 | la máquina está corriendo |
| 4 | latido (parpadea) |
| 5 | hay un control pulsado |

Si 0 está encendido y 3 no: 1 apagado = la flash no responde; 1 encendido y 2
apagado = no hay imagen (repite el paso 2).

## 3b. Informe por UART

Cada ~0,4 s sale una línea por el puerto serie USB de la placa (115200 8N1; la
lees con `powershell -File tools/uart.ps1 -Port COM3 -Seconds 5` o cualquier
terminal):

    INTV ST=7F MS=9 FW=20000 CK=1A2B FB=0004 A=5012 D=02B7 VF=3C HF=3B CR=A1

| Campo | Significado |
|---|---|
| ST | bits: 0 PLL, 1 la flash respondió, 2 imagen válida, 3 BIOS copiada, 4 máquina fuera de reset, 5 STIC activo, 6 control pulsado. Normal: `3F` |
| MS | estado del cargador: 0 espera, 1-3 comando a la flash, 4-5 copia, 6 **imagen mala**, 7-8 copia de la BIOS, 9 corriendo, A leyendo cartucho |
| FW | palabras copiadas de la flash. Al terminar: `20000` |
| CK | suma de 16 bits de lo copiado (debe coincidir con la imagen) |
| FB | primera palabra copiada. Con la BIOS original: `0004` |
| A / D | última dirección y dato de la CPU. En un juego cambian sin parar |
| VF | cuadros del STIC, avanzan ~60 por segundo |
| HF | cuadros del HDMI, también ~60 por segundo |
| CR | lecturas del cartucho (se desborda; debe cambiar) |

Qué indica cada caso:

- ST sin el bit 1 (`FW=00000`): la flash no responde.
- `MS=6`: la flash respondió pero la imagen no es válida.
- `VF` quieto con ST=`3F`: el STIC no corre. `VF` avanza pero `HF` no: falla el HDMI.
- `HF` avanza y la pantalla sigue negra: el monitor no acepta la señal.

## 4. Controles

| Entrada | Intellivision |
|---|---|
| Cruceta (pines 30, 33, 34, 40) | disco (8 direcciones) |
| I (pin 35) | botón lateral superior |
| II (pin 29) | botón lateral inferior izquierdo |
| S2 | tecla 1 del teclado numérico |
| Botón de consola, pin 85 | tecla Enter |
| Botón de consola, pin 86, o S1 | reinicio |

Los pines son los de tu core de PC Engine. Los dos mandos del Intellivision
reciben lo mismo.

Terminal serie por el USB de la placa, 115200 8N1: `0`-`9` teclado, Enter,
Retroceso = Clear, espacio = botón superior, `z` / `x` = inferior izquierdo /
derecho, `w a s d` o flechas = disco. Cada carácter mantiene la tecla 0,1 s.

## 5. Qué esperar

Pantalla de título de la BIOS con música; al pulsar una tecla empieza el juego.
En Astrosmash: Enter o un número y luego la cruceta.

## Limitaciones

- Un juego por grabación.
- Sin cambio de bancos ni RAM en el cartucho (el script avisa si el juego lo
  necesita).
- Sin Intellivoice ni ECS.
- HDMI 720x480p y audio por HDMI aún sin probar en hardware.

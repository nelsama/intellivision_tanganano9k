# Prueba en la Tang Nano 9K

El programa de la placa (BIOS + menú) está dentro del bitstream: no hace falta grabar nada
en la flash externa. Los juegos se leen de una tarjeta SD.

## 1. Bitstream

Pasos de compilación y programación: ver el `README.md` (secciones "Compilar y programar").
Resumen:

```
python3 -I tools/make_rom_hex.py --ref ../ref/openFPGA-Intellivision --bios bios --menu menu/menu.asm
gw_sh.exe tools/build.tcl
programmer_cli.exe --device GW1NR-9C --operation_index 2 --fsFile <ruta>/impl/pnr/intv_tn9k.fs
```

El programa carga en la SRAM de la FPGA (volátil: hay que repetirlo al quitar la
alimentación). `openFPGALoader` no abre el USB de la placa mientras el cable use el
controlador de Gowin.

El bitstream contiene la BIOS: no lo subas ni lo compartas.

## 2. Qué debes ver

1. Un menú con los archivos de la SD. Si no hay tarjeta o no se monta, muestra el
   error y reintenta cada 3 s.
2. Abre una carpeta o arranca un juego con un botón lateral o Enter. El botón de consola
   (pin 86) vuelve al menú.

## 3. LEDs (encendido = nivel bajo)

| LED | Encendido significa |
|---|---|
| 0 | PLL enganchado |
| 2 | modo menú |
| 3 | la máquina está corriendo |
| 4 | latido (parpadea) |
| 5 | hay un control pulsado |

Si el LED 0 está encendido y la pantalla en negro, mira la consola UART y la tarjeta.

## 4. Consola UART

Puerto serie USB de la placa, 115200 8N1. Al arrancar escribe una ayuda con las teclas;
escribe `?` para repetirla. Lo que escribes se muestra. La tecla `c` elige a qué mando
llegan las teclas (ambos / izquierdo / derecho) y lo escribe en pantalla. Detalle de todas
las teclas en el `README.md`.

Si el terminal no deja abrir el puerto, otro programa lo tiene abierto.

## 5. Problemas conocidos

- Un juego no responde a Enter y pide un jugador por mando: usa `c` (ver README, ejemplo
  de Auto Racing).
- Pantalla en negro tras cargar: cargaste un bitstream distinto; vuelve a cargar el último
  compilado.
- Los archivos que no son múltiplos de 512 bytes arrancan con el mapa por defecto.

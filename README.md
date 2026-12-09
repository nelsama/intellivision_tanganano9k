# Intellivision para la Tang Nano 9K

Núcleo FPGA de la consola Mattel **Intellivision** para la placa **Sipeed Tang Nano 9K**
(Gowin GW1NR-LV9QN88PC6/I5). Video HDMI 720x480p con audio, un menú que lee las
ROMs de una tarjeta SD (FAT32) y mando por pines (estilo PC Engine) o por teclado
en el puerto serie USB.

El núcleo de la consola (CPU CP1610, STIC, PSG, temporización) viene del proyecto
openFPGA-Intellivision de Miasmark (licencia MIT); este
repositorio lo adapta a la Tang Nano 9K y añade el menú, la SD, la consola UART y el
video HDMI. Mira `THIRD_PARTY_NOTICES.md`.

> **La BIOS y las ROMs no se distribuyen.** `bios/` y la carpeta de ROMs están fuera
> del repositorio (`.gitignore`). El bitstream que sale de compilar **contiene la BIOS
> de Intellivision**: es privado, no lo publiques ni lo compartas.

## Qué hace

- Arranca directamente en un menú propio (programa del CP1610 en la BSRAM, sin flash
  externa). Muestra las carpetas y los archivos `.int` / `.bin` de la tarjeta, 10 por
  pantalla, con nombres largos (LFN).
- Al elegir un juego lo lee entero de la SD, calcula su CRC-32, busca el mapa de memoria
  correcto en la tabla de Miasmark, lo copia a la PSRAM y reinicia la máquina dentro del
  juego. El botón de consola vuelve al menú.
- Paginar un directorio con cientos de archivos es rápido: el menú recuerda cuántos
  elementos tiene cada sector y salta directamente a la página pedida.

## Hardware

| | |
|---|---|
| Placa | Sipeed Tang Nano 9K (HDMI, PSRAM 64 Mbit, LEDs, 2 botones) |
| Tarjeta SD | módulo SPI en los pines 36 (SCK), 37 (MOSI), 38 (CS), 39 (MISO) |
| Mando | direcciones y botones I / II en los pines 30, 33, 34, 40, 35, 29 (mismo cableado que el proyecto de PC Engine) |
| Botones extra | pin 85 = Enter, pin 86 = volver al menú |
| Botones de la placa | S1 (`reset_n`) reinicia lo que corre; S2 = tecla 1 del teclado |
| UART | USB de la placa, 115200 8N1 (pines 17 TX, 18 RX) |

Todos los pines están en `src/tn9k/intv_tn9k.cst`.

Uso de recursos: lógica 7200/8640 (84 %), BSRAM 24/26, cumple temporización
(sistema 44,2 MHz con 43,2 pedidos, memoria 124 MHz con 86,4, pixel 47 MHz con 27).

## Cómo usarlo

### Menú

| Mando | Teclado UART | Acción |
|---|---|---|
| Disco arriba/abajo | `w` / `s` o flechas | mueve el cursor |
| Disco izquierda/derecha | `a` / `d` o flechas | página anterior / siguiente |
| Botón lateral I o II, Enter | espacio, `z`, `x`, Enter | abre la carpeta o arranca el juego |
| Botón de consola (pin 86) | — | vuelve al menú desde un juego |

### Terminal UART

Abre el puerto de la placa a 115200 8N1 (por ejemplo `COM3`). Al arrancar escribe una
ayuda; escribe `?` para repetirla (el texto de inicio se manda una sola vez, así que si
abres el terminal después te lo pierdes). Lo que escribes se muestra (eco).

| Tecla | Efecto |
|---|---|
| `0`–`9` | teclado numérico del mando |
| Enter, Del / Backspace | Enter, Clear del mando |
| espacio, `z`, `x` | botones laterales |
| `w a s d` o flechas | disco |
| `c` | elige qué mando recibe las teclas: **ambos**, solo izquierdo, solo derecho (lo escribe en pantalla) |
| `?` | repite la ayuda |

Solo un terminal puede tener el puerto abierto: ciérralo antes de programar o de abrirlo
desde otro programa.

Algunos juegos piden un jugador por mando. Con las teclas en ambos mandos (el modo por
defecto) el juego ve dos jugadores pulsando lo mismo. Ejemplo, **Auto Racing**: curso `1` +
Enter, luego `c` hasta que un solo mando esté activo y elige coche con `1`; pulsa Enter
para empezar (Enter llega siempre a los dos mandos, aunque haya uno solo activo). Al volver
al menú se restablece `AMBOS`.

## Compilar y programar

Requisitos: Gowin EDA 1.9.12.03 (con su `gw_sh.exe`),
Python 3, MSYS2 con Verilator para las pruebas, y estos directorios **al lado** de este
repositorio (el proyecto Gowin los referencia con rutas relativas):

```
../ref/openFPGA-Intellivision   (Miasmark, MIT: CPU CP1610, STIC, tablas de juegos)
../fpga-6502-16k                (HDMI y controlador de PSRAM, ver THIRD_PARTY_NOTICES.md)
```

1. Pon tus archivos `exec.bin` y `grom.bin` (BIOS de Intellivision) en `bios/`.
2. Genera las ROMs en BSRAM y `src/tn9k/rom_cfg.vh`:
   ```
   python3 -I tools/make_rom_hex.py --ref ../ref/openFPGA-Intellivision --bios bios --menu menu/menu.asm
   ```
   Ensambla el menú con el ensamblador `as1610` de Miasmark.
3. Compila el proyecto (en una consola, desde la raíz del repositorio):
   ```
   gw_sh.exe tools/build.tcl      # abre INTV_TN9K.gprj y hace Run All
   ```
   (o abre `INTV_TN9K.gprj` en Gowin IDE y pulsa *Run All*). Sale `impl/pnr/intv_tn9k.fs`.
4. Cárgalo en la SRAM de la FPGA (volátil, ~5 s):
   ```
   programmer_cli.exe --device GW1NR-9C --operation_index 2 --fsFile <ruta>/impl/pnr/intv_tn9k.fs
   ```
   `programmer_cli.exe` está en `Gowin\Programmer\bin`.
5. Pon las ROMs `.int` / `.bin` en una tarjeta FAT32 (MBR o sin particiones) y reinicia.

Ver `docs/prueba_en_placa.md` para las comprobaciones en placa (LEDs, UART).

## Estructura

| Carpeta | Contenido |
|---|---|
| `src/tn9k/` | lo propio de la Tang Nano: top, memoria, ROMs en BSRAM, SD, pad, consola UART, HDMI, pines (`.cst`) y relojes (`.sdc`) |
| `src/miasmark/` | módulos del núcleo de Miasmark adaptados |
| `src/intv/` | primer CP1610 en VHDL (prototipo, hoy no se usa) |
| `menu/` | `menu.asm` (menú en ensamblador CP1610), `sdprobe.asm` (diagnóstico de la SD) |
| `tools/` | generadores: ROMs en hex, tablas del menú, imágenes FAT32 de prueba |
| `sim/` | bancos de prueba (Verilator) y modelos en Python del menú y la SD |
| `fit/` | scripts de síntesis auxiliares por bloque |
| `docs/` | `menu_y_cargador.md` (registros de la SD y cómo se lanza un juego), `prueba_en_placa.md`, `plan.md` (historia y decisiones), `architecture.md` (contrato inicial, histórico) |

## Pruebas

Todo se lanza con `bash sim/miasmark.sh <subcomando>` (necesita MSYS2 y la referencia de
Miasmark al lado):

| Subcomando | Qué prueba |
|---|---|
| `loader` | ROMs, modos menú/juego, registros SD, tablas, DMA, lanzar, reiniciar, mando y teclas UART |
| `sd` | el controlador SD con un modelo de tarjeta |
| `report` | la consola UART (ayuda, eco, aviso de mando) |
| `menu menu/menu.asm --image img` | el menú sobre el modelo de la CPU con una imagen de tarjeta |
| `bash sim/menu_check.sh "Juego.int"` | arranca un juego desde una imagen y compara lo copiado con el mapeador |

## Límites conocidos

- RAM de cartucho: solo la de 8 bits y de una sola página (la usan 4 de 188 ROMs de prueba:
  Triple Challenge, USCF Chess, Land Battle y Game Factory). La de 16 bits no está soportada,
  pero ningún juego de la tabla de Miasmark la usa.
- Cartuchos con cambio de banco no están soportados (de las 188 ROMs de prueba, 1 lo usa).
- Quedan 2 de 26 bloques de BSRAM y el reloj del sistema tiene poco margen (44,2 MHz con
  43,2 pedidos), así que cualquier ampliación puede romper la temporización.
- El sonido no se ha verificado de oído.

## Licencia y créditos

Los archivos propios son MIT (ver `LICENSE`). Las partes de terceros y sus licencias están en
`THIRD_PARTY_NOTICES.md`.

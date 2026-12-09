> **Nota.** Plan y bitácora de decisiones; el estado actual (menú SD, BIOS en el bitstream, consola UART) está en el `README.md`.

# Plan de desarrollo: Intellivision para Tang Nano 9K

## Objetivo

Crear en este repositorio un core FPGA de Intellivision para la Sipeed Tang Nano 9K
(GW1NR-LV9QN88PC6/I5), con arranque de cartuchos desde SD y video por HDMI. El
alcance inicial es un MVP verificable; las extensiones se incorporan después de
demostrar que caben en el FPGA y pasan las pruebas.

## Alcance del MVP

- CPU CP1610 y mapa de memoria necesario para ejecutar juegos de cartucho estándar.
- BIOS `exec.bin` y caracteres `grom.bin`, cargados desde archivos locales de la SD.
- Video STIC para los modos gráficos y objetos móviles requeridos por el conjunto
  inicial de pruebas.
- Audio PSG básico y controles mapeados a las entradas disponibles en la placa.
- Menú/lector FAT32 para seleccionar cartuchos desde SD.
- Salida HDMI 720x480p basada en la infraestructura TMDS de la placa.
- Simulación automatizada de bloques y bitstream reproducible.

ECS, Intellivoice, JLP, formatos de cartucho avanzados y compatibilidad total quedan
fuera del MVP. Se evaluarán como extensiones separadas.

## Hitos y criterios de aceptación

### Hito 0 — Entorno, licencias y arquitectura

- Confirmar versiones y rutas de GHDL, Gowin EDA y utilidades de construcción.
- Revisar licencias de cada módulo candidato de los proyectos de referencia antes
  de copiarlo o derivarlo; mantener avisos y atribución exigidos.
- Definir contratos de reloj, reset, bus de memoria, interrupciones, píxeles y audio.
- Mantener las BIOS en `bios/`, excluidas por `.gitignore`; no incluirlas en commits.
- **Salida:** árbol del proyecto, guía de compilación y decisión documentada de
  reutilización/escritura por módulo.

### Hito 1 — CPU CP1610 y bus

- Implementar o integrar el CP1610 con decodificación de direcciones y acceso a
  RAM/ROM.
- Crear pruebas dirigidas de instrucciones, flags, saltos, interrupciones y ciclos
  de bus con vectores propios o de uso permitido.
- **Aceptación:** pruebas deterministas sin errores y ejecución reproducible de un
  programa de prueba sin depender de un cartucho comercial.

### Hito 2 — Memoria, BIOS y cartucho

- Implementar RAM del sistema, acceso a EXEC/GROM y formato inicial de cartucho.
- Definir una imagen de prueba propia y cargarla desde un modelo de SD en simulación.
- Medir uso de BSRAM/CLS y latencia de memoria; escoger BSRAM/PSRAM y cachés según
  resultados, no por suposición.
- **Aceptación:** el programa de prueba inicia desde el mapa de memoria esperado y
  el modelo de carga detecta errores de lectura/formato.

### Hito 3 — STIC y video

- Implementar temporización y modos gráficos por etapas; comenzar por tarjetas/
  fondo y añadir objetos móviles, prioridades e interrupciones.
- Probar escenas deterministas y generar capturas de referencia desde simulación.
- **Aceptación:** resolución y temporización estables; escenas de prueba coinciden
  con los resultados esperados y no hay errores de acceso a memoria.

### Hito 4 — Audio y controles

- Implementar el PSG y su interfaz de registros.
- Mapear mandos a las entradas disponibles y documentar las limitaciones del keypad
  original.
- **Aceptación:** pruebas de registros/tonos reproducibles y lectura estable de
  controles en simulación.

### Hito 5 — SD, menú y carga de cartuchos

- Adaptar el lector FAT32 de la referencia solo si la licencia permite su uso;
  mantener separada la interfaz de almacenamiento de la lógica del core.
- Añadir listado, selección, carga y errores visibles para BIOS/cartuchos.
- **Aceptación:** pruebas de FAT en host y simulación de lectura de archivos con
  tamaños, sectores y errores representativos.

### Hito 6 — Integración Tang Nano 9K y HDMI

- Integrar relojes, reset, PSRAM/SD, core, controles, scaler y transmisor TMDS.
- Mantener pruebas de receptor HDMI en simulación y añadir restricciones de timing.
- **Puerta de recursos:** no avanzar a compatibilidad amplia si síntesis/PNR no
  caben o incumplen timing; simplificar buffers/modos o revisar arquitectura.
- **Aceptación:** bitstream generado sin errores, timing cerrado y señal HDMI
  validada en monitor físico.

### Hito 7 — Regresión y entrega

- Ejecutar la suite completa, documentar configuración de tarjeta SD y uso de BIOS
  aportadas por el usuario, y registrar compatibilidad comprobada.
- **Aceptación:** build limpio reproducible, pruebas pasando y limitaciones
  conocidas declaradas.

## Riesgos y decisiones de control

- **Recursos:** la compilación de referencia PC Engine reporta 24/26 BSRAM y cerca
  de 79 % de CLS. El core Intellivision no puede asumirse viable hasta sintetizar
  sus bloques iniciales; el uso de PSRAM puede ser necesario.
- **Licencias:** la referencia contiene módulos con procedencias distintas. Revisar
  cada licencia antes de reutilizar código; si no está clara, reimplementar la
  interfaz/comportamiento sin copiar el código.
- **Compatibilidad:** STIC, interrupciones y variantes de cartuchos son el principal
  esfuerzo de fidelidad. La compatibilidad se ampliará usando pruebas observables.
- **Validación física:** la simulación no sustituye la programación de la placa,
  prueba de SD ni comprobación de HDMI/audio en hardware.
- **Herramientas observadas al iniciar:** GHDL 6.0.0 está en
  `C:\msys64\ucrt64\bin\ghdl.exe`, Gowin EDA 1.9.12.03 en
  `C:\Gowin\Gowin_V1.9.12.03_x64\IDE\bin\gw_sh.exe`, y Bash/G++ en MSYS2. No están
  en el `PATH` inicial. Para ejecutar GHDL desde PowerShell hay que anteponer
  `C:\msys64\ucrt64\bin` y `C:\msys64\usr\bin` al `PATH` para que también encuentre
  `cc`. Python, Icarus Verilog, Verilator y Yosys no se encontraron.
- **Licencia de referencia Intellivision revisada inicialmente:** el repositorio
  `MiSTer-devel/Intv_MiSTer` no muestra un archivo de licencia en su raíz y los
  módulos CP1610/STIC revisados no declaran una licencia en sus cabeceras. No se
  copiarán ni derivarán esos módulos sin autorización/licencia clara; sus interfaces
  y comentarios técnicos podrán orientar una implementación independiente.

## Decisión de reutilización (2026-12-06)

- **Base elegida:** [Miasmark/openFPGA-Intellivision](https://github.com/Miasmark/openFPGA-Intellivision),
  core de Analogue Pocket escrito desde cero en SystemVerilog, licencia **MIT** para su
  propio código (CPU, STIC, PSG, bus, cartuchos). Referencia clonada fuera del repo en
  `../ref/openFPGA-Intellivision`, commit `52c2f0f` (2026-11-22).
- **No se usan** sus archivos de terceros: framework APF de Analogue, PLL de Intel
  (licencias propias, además son específicos del Pocket). La paleta tomada de MAME
  (BSD-3-Clause) exige reproducir su aviso.
- Al copiar o derivar archivos: conservar cabeceras y añadir su `LICENSE` y avisos en
  `THIRD_PARTY_NOTICES.md` de este repo y en cada release.
- Intv_MiSTer y sus forks siguen descartados (módulos CPU/STIC/PSG sin licencia).
- `src/intv/cp1610_core.vhd` (propio) queda en pausa como alternativa.

### Sonda de recursos en GW1NR-9C

`fit/cp1610_fit.tcl` sintetiza su `cp1610.sv` con el puerto de save state atado
(`gw_sh fit/cp1610_fit.tcl`). GowinSynthesis 1.9.12.03 lo acepta (sysv2017) sin
advertencias: **1.313 LUT, 67 ALU, 201 registros** (~16 % de 8.640). Valores de
síntesis, no de PnR.

`fit/machine_fit.tcl` sintetiza `intv_machine` con ECS, Intellivoice, JLP, cinta,
TutorVision y save states atados a 0; GowinSynthesis los poda solo. Requiere
`-looplimit 10000` (el `initial` de `intv_ram` recorre 2.048 palabras).

| Módulo | LUT | ALU | Registros | Otros |
|---|---|---|---|---|
| cp1610 | 1.413 | 67 | 199 | |
| intv_stic | 2.124 | 259 | 621 | 1 BSRAM, 16 SSRAM, 1 MULT |
| intv_psg | 461 | 138 | 289 | 1 MULT |
| intv_bus | 170 | | 54 | 1 MULT |
| RAMs scratch/sys/GRAM | | | | 3 BSRAM |
| **Total** | **4.183** | **464** | **1.163** | 4/26 BSRAM, 3/20 MULT |

≈4.650 de 8.640 celdas lógicas (54 %), 18 % de registros. No incluye EXEC
(4K×10, ~3 BSRAM) ni GROM (1 BSRAM), cartucho/cargador, PSRAM, HDMI ni SD.
Margen restante ~4.000 celdas: el cargador debe ser simple (sin `intv_cfgparse`/
`intv_luiparse` en el MVP) y la lectura de FAT/menú debe medirse pronto; es el
principal candidato a no caber.

**Memoria con PSRAM (64 Mbit integrada en el GW1NR-9):** cartucho y EXEC van a
PSRAM (solo los lee la CPU; un ciclo de bus son 1,12 µs, la latencia sobra), lo que
libera ~3 BSRAM. GROM, GRAM, scratchpad y RAM del sistema quedan en BSRAM porque el
STIC las lee en cada fila con temporización fija. Buffers de SD/FAT y lista del
menú también pueden ir a PSRAM. La memoria deja de ser restricción; el límite son
las celdas lógicas, e incluye el controlador de PSRAM.

**Controlador de PSRAM elegido:** `psram_burst.vhd` de `../fpga-6502-16k/src/psram/`,
validado en esta placa (81–86 MHz, ráfagas 1–64 palabras, latencia fija para
escrituras). Deriva del PsramController de zf3 (github.com/zf3/psram-tang-nano-9k,
**Apache-2.0**): conservar su cabecera, incluir `LICENSE-APACHE-2.0.txt` y anotar
cambios. No traer `psram_ram.vhd`/`bank_unit.vhd` (ciclo del 6502; el repo 6502 es
GPL-3). Sonda `fit/psram_fit.tcl`: **110 LUT, 14 ALU, 114 registros** por die.
Se conecta al puerto `cart_req/cart_ack` de Miasmark con un adaptador; requiere un
reloj de memoria y el mismo +90° (ver `6502_board_v2_1.sdc`), con cruce de dominio
hacia `clk_sys` si no comparten reloj.

**HDMI y SD desde `../fpga-6502-16k` (código propio del usuario, generado por un
agente):** reutilizables `src/hdmi/hdmi_tx.vhd`, `hdmi_phy.vhd` y `src/spi_master.vhd`
(SPI propio). `src/hdmi/tmds_encoder_2.vhd` es de Furkan Cayci
(github.com/fcayci/vhdl-hdmi-out, **MIT**): añadir su aviso. `clk_27x5.vhd` es un
PLL generado por Gowin (regenerar). No usar `src/spi_master/` (IP cifrada de Gowin).

### Primera integración y PnR (2026-12-06)

`fit/tn9k_pnr.tcl` (síntesis + PnR + bitstream) sobre `src/tn9k/intv_tn9k_top.sv`:
máquina Miasmark + EXEC/GROM en BSRAM (copiadas de PSRAM al arrancar) + cartucho en
PSRAM + framebuffer 168×210 + HDMI 480p con audio. Relojes: rPLL 27→86,4 MHz
(PSRAM) y /2 = 43,2 MHz (`clk_sys`, +0,57 % sobre NTSC); HDMI por su propio rPLL.

- Ocupación: 5.926/8.640 lógica (69 %), CLS 82 %, 18/26 BSRAM, 0 DSP en la máquina.
- **Timing cerrado:** `clk_sys` 44,6 MHz (objetivo 43,2), PSRAM 110 MHz, píxel OK;
  sin slack negativo en setup ni hold.
- Copias modificadas en `src/miasmark/` (MIT, cada cambio anotado en la cabecera):
  - `intv_ram.sv`: write-through (la DPB del GW1NR-9 no admite read-before-write).
  - `intv_timing.sv`: `FREEZE=0` → `live = run`, enables registrados.
  - `intv_bus.sv`: `din` registrado; `slot` sin DSP y registrado.
  - `intv_psg.sv`: producto de salida con sumas (sin DSP).
  - `intv_stic.sv`: lecturas de la unidad de MOB registradas; barrido de
    colisiones de 4 ciclos por máscara (antes 2) con contador `g_cl`; prueba de
    pares en 2 etapas; `gm` forzado a flip-flops; `slot`/`rp` sin DSP, `slot`
    registrado.
- `intv_tn9k.sdc`: multiciclos entre registros que solo cambian en flancos con
  `sub_end`, cada uno con su justificación en comentarios. Gowin no acepta BSRAM ni
  DSP en restricciones (por eso se registraron/quitaron).
- El barrido de colisiones termina ~10 líneas tras `win_end` en vez de ~7 (sus
  bits solo se vuelcan en `frame_end`).

### Verificación en simulación (2026-12-07)

`bash sim/miasmark.sh <prueba>` corre los bancos de Miasmark sobre copias en
`build/` (nunca sobre el checkout de referencia). Requiere la regla de permiso
`Bash(bash sim/miasmark.sh:*)`. El script se relanza dentro de MSYS2 porque los
programas de MSYS2 no heredan el entorno de Git Bash.

| Prueba | RTL | Resultado |
|---|---|---|
| `cpu` (`tb_cpu --all`) | original | pass: tests/sweep/fuzz con y sin save points, 24/24 fallos plantados detectados |
| `system` (`tb_system`) | original | pass: nocart, systest, sticbus, sticmob, psgtest, cartram, cartpaged |
| `system-port` | copias de `src/miasmark/` (FREEZE=1) | **pass** en las mismas 7 imágenes, incluidas las corridas con save state: bus, imágenes píxel a píxel, copias de fila y bits de colisión idénticos al modelo |
| `freeze-eq` (propio, `sim/tb_timing_freeze_eq.sv`) | `intv_timing` FREEZE=0 vs 1, `run`=1 | **pass**: 2.868.568 ciclos, 0 diferencias, con resets a mitad de cuadro |
| `system-port` con cartuchos comerciales (`INTV_LIBRARY`) | copias | **pass**: astrosmash, astro_nobusrq, nfl_auto, wcf_auto, atlantis_auto, bodyslam_auto (estos cuatro con autochequeo ECS) |
| `system-port --play` | copias | **pass**, RTL = modelo cuadro a cuadro con teclas: astrosmash 1200 cuadros, b17bomber 1300, golf 760 (3 h 26 min en total; lado MAME no ejecutado) |

`system-port-nofreeze` (FREEZE=0 dentro de `tb_system`) falla por diseño: el banco
congela la máquina (`run`=0) durante la carga y confía en que `intv_timing` la
realinee con el barrido al reanudar; con FREEZE=0 eso no existe. La placa no
congela nunca (`run`=1; la carga mantiene el reset y `intv_bus` retiene al CPU
hasta el último slot del cuadro), por eso la equivalencia de FREEZE se probó con
`freeze-eq`.

Pendiente: `tb_timing` y la prueba en placa. Los cartuchos son del usuario
(`INTV_ROMS`), se empaquetan en `build/intv_library` y nunca se suben.

**Cargador propuesto:** en el proyecto 6502 el FAT32 lo resuelve el software, no el
hardware. Aquí, el CP1610 arrancará una ROM de menú propia (ensamblador CP1610) que
lee FAT32 por registros SPI, lista juegos con el STIC, copia el elegido a PSRAM y
reinicia hacia la EXEC. En hardware solo se añaden el SPI y unos registros.

### Cargador provisional desde flash SPI y controles (2026-12-09)

`intv_tn9k_mem` copia al encender la imagen de `tools/make_flash.py` (EXEC, GROM,
un cartucho y su mapa de páginas de 2K) de la flash SPI a la PSRAM;
`intv_tn9k_pad` junta el mando (pines del core PC Engine) y el terminal UART.
Banco `bash sim/miasmark.sh loader`: **pass**. PnR con `place_option 1`: lógica
6421/8640 (75 %), BSRAM 18/26; sys 43,5 MHz, mem 88,5 MHz, sin violaciones (la
opción por defecto fallaba mem por 0,03 ns). Uso: `docs/prueba_en_placa.md`.
**Prueba en la placa (2026-12-09): funciona.** Astrosmash arranca, se ve por HDMI
y se juega con el mando. El informe por UART (`intv_tn9k_report`) mostró imagen
correcta (CK/FB), STIC y HDMI a 60 cuadros por segundo y la CPU ejecutando.
Sin comprobar aún: audio (confirmar a oído), otros juegos, juegos con cambio de
bancos o RAM en el cartucho.
Pendiente: el menú de SD (el botón del pin 86 volverá a él).

### Simulación

Verilator 5.050, Python 3.14 y Perl instalados en MSYS2 (`C:\msys64\ucrt64\bin`).
Sus tests usan Verilator con su modelo Python (`sim/tb/run_tb_cpu.sh --all`);
ejecutarlos sobre el checkout descargado requiere autorización explícita.

## Estado

- Repositorio Git inicializado.
- BIOS locales presentes en `bios/` y excluidas por `.gitignore`.
- Hito 0: herramientas localizadas, auditoría inicial de licencia registrada y
  contrato preliminar del bus escrito en `docs/architecture.md`.
- Hito 1 iniciado: `src/intv/cp1610_core.vhd` ya ejecuta un subconjunto de
  instrucciones de registro y expone fault para las no implementadas.
- Las pruebas de instrucciones y fault pasan con GHDL; `ghdl --synth` también
  sintetiza el bloque CP1610.
- No es todavía un core que arranque el BIOS: faltan instrucciones con operandos,
  saltos, acceso de datos, atención de interrupciones y el resto de periféricos.

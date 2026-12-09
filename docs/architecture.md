> **Histórico.** Este documento recoge el diseño inicial; el estado actual está en el `README.md`.

# Contrato inicial de arquitectura

## Bus síncrono del core

El CP1610 y los bloques de memoria/periféricos se conectarán mediante una
transacción de palabra:

- `valid`: el maestro presenta una solicitud.
- `write`: `1` para escritura y `0` para lectura.
- `addr`: dirección de 16 bits en el espacio del CP1610.
- `wdata`: palabra de escritura de 16 bits.
- `ready`: el esclavo acepta/termina la solicitud en el flanco activo.
- `rdata`: palabra leída, válida cuando `ready = 1` para una lectura.

El maestro mantiene `valid`, `write`, `addr` y `wdata` estables hasta que observa
`ready = 1`. Solo se permite una solicitud pendiente por maestro. Los periféricos
de 8 bits adaptarán sus registros a la palabra y dirección recibidas en lugar de
crear un segundo bus de CPU.

`src/intv/intv_pkg.vhd` contiene los tipos compartidos y los valores inactivos del
bus. El contrato evita exponer las fases físicas multiplexadas del CP1610 al resto
del sistema; el núcleo de CPU será responsable de convertir sus ciclos en estas
transacciones.

## Estado inicial de la CPU

`src/intv/cp1610_core.vhd` arranca R7 en `1000` y obtiene instrucciones con
transacciones de lectura del bus. El primer bloque implementa HLT, EIS/DIS,
CLRC/SETC, INCR/DECR/COMR/NEGR/ADCR, GSWD/RSWD, NOP, TSTR/MOVR y las operaciones
de registro ADDR/SUBR/CMPR/ANDR/XORR.

Las instrucciones no implementadas activan `fault` y conservan la palabra en
`fault_opcode`; no se ejecutan como NOP. Todavía faltan operandos de memoria,
inmediatos, saltos, escrituras de CPU e interrupciones. EIS/DIS guardan el estado
de habilitación para la integración posterior, pero aún no hay despacho de IRQ.

## Mapa inicial de direcciones

Este mapa se toma como hipótesis de integración para el primer prototipo. Debe
confirmarse con documentación técnica del sistema y pruebas antes de considerarlo
definitivo; los cartuchos pueden añadir decodificación o bancos.

| Rango | Bloque inicial |
|---|---|
| `0000–003F` | Registros STIC |
| `0100–01EF` | Scratchpad |
| `01F0–01FF` | Registros de sonido |
| `0200–035F` | RAM del sistema |
| `1000–1FFF` | EXEC ROM (`exec.bin`, 4K palabras) |
| `3000–37FF` | GROM (`grom.bin`, 2K bytes) |
| `3800–39FF` | GRAM |
| `5000–6FFF`, `8000–FFFF` | Ventanas iniciales de cartucho |

## Decisiones pendientes

- Ciclo/reset exacto del CP1610 y origen del PC tras reset.
- Codificación de cartucho, orden de bytes/palabras y bancos admitidos por el MVP.
- Temporización de la CPU respecto al STIC y arbitraje de bus durante el display.
- Qué registros de 8 bits leen/escriben la parte alta o baja de la palabra.
- Frecuencias de pixel y sincronización final del modo HDMI.

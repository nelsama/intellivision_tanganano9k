# Menú y cargador de juegos

Cómo llega un juego de la tarjeta SD a la máquina. El menú (`menu/menu.asm`) es un programa
del CP1610 que corre desde la BSRAM en "modo menú"; el hardware que usa está en
`src/tn9k/intv_tn9k_sd.sv` (SD y DMA) y `src/tn9k/intv_tn9k_mem.sv` (mapa de memoria).

## Dos modos

| | Modo menú | Modo juego |
|---|---|---|
| EXEC | el programa del menú (`$1000`) | la BIOS de Intellivision |
| `$4000–$400F` | registros de la SD | no hay nada |
| `$5000–$57FF` | tablas de CRC y mapas (BSRAM) | páginas del juego |
| `$6000–$6FFF` | buffer de sector (PSRAM `$026000`) | páginas del juego |
| Páginas del juego | — | PSRAM `$010000 + dirección`, según el mapa cargado |

`launch` reinicia la máquina en modo juego con el mapa elegido; el botón de consola
(`menu_btn`) vuelve al modo menú; `reload` (S1) reinicia el modo actual.

## Registros de la SD (CPU `$4000 + n`)

| n | Nombre | Función |
|---|---|---|
| 0 | SPI_DATA | w: envía un byte; r: último byte recibido |
| 1 | SPI_CTRL | bit 0 CS activo, bit 1 reloj lento (inicio); r bit 15 ocupado |
| 2, 3 | DMA_LO/HI | dirección de palabra en la PSRAM donde se escribe el bloque |
| 4 | DMA_CMD | transmite un bloque de 512 bytes como 256 palabras; bit 0 = "no sumar al CRC" |
| 5, 6 | MAP_LO/HI | mapa de páginas del juego (bit n: CPU `$n800` es ROM) |
| 7 | LAUNCH | arranca el juego con ese mapa |
| 8 | DEBUG | registro libre (el menú guarda aquí el estado de la tarjeta) |
| 9, 10 | CRC_LO/HI | CRC-32 de lo transmitido desde CRC_CLR |
| 11 | CRC_CLR | reinicia el CRC y levanta el límite de bytes |
| 12, 13 | LIM_LO/HI | el CRC solo toma esta cantidad de bytes más (el tamaño del archivo) |
| 14 | RAM_CFG | RAM de cartucho: bit 15 activa, bits 10:8 desplazamiento, bits 4:0 página |

SCK = reloj/8 (rápido) o reloj/128 (inicio de la tarjeta). La secuencia de inicio sigue la del
menú del proyecto de PC Engine: 80 pulsos con CS apagado, `CMD0` (hasta 50 veces), `CMD8`,
bucle de `ACMD41`, `CMD58`.

## Lanzar un juego

1. **Primera pasada:** el menú lee el archivo entero, sector a sector, y el hardware suma su
   CRC-32. Antes pone `LIM` = tamaño del archivo, para que el relleno del último sector no
   cuente (los archivos cuyo tamaño no es múltiplo de 512 bytes también se reconocen).
2. **Consulta:** con el CRC busca en la tabla de Miasmark (`$5000`, 4 palabras por entrada:
   CRC alto, CRC bajo, `layout << 8 | flags`, tamaño en unidades de 256 palabras). El tamaño
   debe coincidir con el del archivo (0 = cualquiera). Si no está, usa el mapa 1 (por defecto).
3. **Mapa:** `$5400` guarda 32 mapas de 32 palabras (una por página de 2K palabras de CPU):
   `tipo << 14 | página de imagen`; tipo 1 = ROM, 3 = RAM de 8 bits.
4. **Segunda pasada:** para cada página ROM del mapa, copia sus sectores a la PSRAM
   (`$010000 + página × 2048`), sin sumarlos al CRC (`DMA_CMD` bit 0). Va poniendo el mapa en
   MAP_LO/HI.
5. **RAM:** si el mapa tiene una página de tipo 3, escribe RAM_CFG con la página y el tamaño
   (`celdas = 2048 >> desplazamiento`).
6. **LAUNCH.**

## RAM de cartucho

`intv_tn9k_mem` tiene una RAM de 2048 × 8 bits en BSRAM para **una** página del mapa. Lee con
los 8 bits bajos (los altos a 0, como la RAM de 8 bits del mapeador de Miasmark) y repite
cada `celdas` posiciones. La usan 4 de las 188 ROMs de prueba (Triple Challenge, USCF Chess,
Land Battle y Game Factory).

No está soportado: la RAM de 16 bits (el mapa 32 de Miasmark no tiene ninguno que la use, así
que no hay juego conocido que la necesite) ni el cambio de banco (1 de las 188 ROMs).

## Pruebas

| Comando | Cubre |
|---|---|
| `bash sim/miasmark.sh sd` | SPI, bloque, CRC, bloque sin CRC, límite de bytes, RAM_CFG |
| `bash sim/miasmark.sh loader` | modos menú/juego, tablas, DMA, lanzar, RAM de cartucho, mando y UART |
| `bash sim/menu_check.sh "juego.int"` | el menú real sobre el modelo del CP1610 y una imagen de tarjeta; compara lo copiado con el mapeador de Miasmark |

Con las 188 ROMs de prueba, `menu_check.sh` da 0 diferencias en todas.

# Terceros

Este repositorio **no** incluye la BIOS ni las ROMs de Intellivision. Lo que sigue es lo
que se usa de otros proyectos.

| Origen | Qué se usa | Licencia |
|---|---|---|
| openFPGA-Intellivision (Miasmark y colaboradores) | CPU CP1610, STIC, PSG, temporización, tablas de CRC y mapas de cartuchos, texto del menú (`hwlib.asm`); adaptaciones en `src/miasmark/` | MIT |
| fpga-6502-16k, `psram_burst.vhd` | controlador de la PSRAM de la Tang Nano 9K | Apache-2.0 |
| fpga-6502-16k, HDMI (`hdmi_tx`, `hdmi_phy`, `clk_27x5`) | salida HDMI | ver el repositorio de origen |
| `tmds_encoder_2.vhd` (Furkan Cayci) | codificador TMDS | MIT |
| NEC-PCENGINE_tangnano9k, c64-Tangnano9k (mismo autor) | cableado del mando, secuencia de inicio de la SD, lectura del puerto UART | proyectos propios |

Las partes de Apache-2.0 y MIT están sujetas a los textos de sus licencias y a conservar los
avisos de copyright: copia los textos completos junto a los archivos que se redistribuyan.

La BIOS de Intellivision (`exec.bin`, `grom.bin`) y las ROMs son propiedad de sus
titulares. El bitstream que se compila con la BIOS incluida es de uso privado.

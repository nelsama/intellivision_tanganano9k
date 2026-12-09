# Terceros

Este repositorio **no** incluye la BIOS ni las ROMs de Intellivision, ni copia los archivos
de los proyectos hermanos de la tabla: el proyecto Gowin los referencia por ruta relativa
(`../ref/openFPGA-Intellivision`, `../fpga-6502-16k`). Quien los obtenga debe respetar la
licencia de cada uno.

| Origen | Qué se usa | Licencia |
|---|---|---|
| openFPGA-Intellivision (Miasmark y colaboradores) | CPU CP1610, STIC, PSG, temporización, tablas de CRC y mapas de cartuchos, texto del menú (`hwlib.asm`); adaptaciones en `src/miasmark/` | MIT (según su `THIRD_PARTY_NOTICES.md`) |
| `fpga-6502-16k/src/psram/psram_burst.vhd` | controlador de la PSRAM de la Tang Nano 9K; basado en psram-tang-nano-9k de Feng Zhou | Apache-2.0 (texto en `fpga-6502-16k/src/psram/LICENSE-APACHE-2.0.txt`) |
| `fpga-6502-16k/src/hdmi/hdmi_tx.vhd`, `hdmi_phy.vhd` | salida HDMI | obra del mismo autor que este repositorio; el `LICENSE` de ese repositorio contiene un texto marcador de GPL v3 incompleto: **la licencia de estos archivos no está aclarada** |
| `fpga-6502-16k/src/hdmi/clk_27x5.vhd` | PLL generado con Gowin IP | cabecera `Copyright (C) 2014-2023 Gowin Semiconductor Corporation` |
| `fpga-6502-16k/src/hdmi/tmds_encoder_2.vhd` | codificador TMDS 8b/10b, autor Furkan Cayci, 2018 | **el archivo no declara licencia** (solo "author: Furkan Cayci, 2018"); no se ha podido confirmar |
| NEC-PCENGINE_tangnano9k, c64-Tangnano9k (mismo autor) | cableado del mando, secuencia de inicio de la SD, lectura del puerto UART | proyectos propios |

Antes de **redistribuir** el proyecto junto con esos archivos (por ejemplo, incluirlos en el
repositorio o en un paquete), hay que aclarar la licencia de `hdmi_tx`, `hdmi_phy` y
`tmds_encoder_2`.

La BIOS de Intellivision (`exec.bin`, `grom.bin`) y las ROMs son propiedad de sus
titulares. El bitstream que se compila con la BIOS incluida es de uso privado.

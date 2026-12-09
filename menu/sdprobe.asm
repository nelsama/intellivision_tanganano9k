; sdprobe.asm: the first menu program, to bring the SD card up. It takes the place
; of the EXEC (CPU $1000, from intv_tn9k_mem's menu EXEC) and uses the SD registers
; at CPU $4000 (intv_tn9k_sd): initialises the card as ../libs/sdcard-spi-6502-cc65
; does, reads sector 0 into the sector buffer ($6000, PSRAM $026000), and shows what
; it found on the screen and in the debug register (MD in the UART report):
;   MD = type << 8 | status: $01xx SD, $02xx SDHC; status $AA = sector 0 ends with
;   $55AA, $EE = it does not, $1n = init failed at step n.
; The text routines (clrscr, puts, puthex) are those of hwlib.asm of
; openFPGA-Intellivision (MIT, Miasmark and contributors).
; Assembled with ROMW 10 (as1610: tools/as1610.py of the same project).
; SPDX-License-Identifier: MIT

        ROMW    10
STACK   EQU     $02F1
BACKTAB EQU     $0200
WHITE   EQU     7
GREEN   EQU     5
RED     EQU     2
YELLOW  EQU     6

SD_DATA EQU     $4000
SD_CTRL EQU     $4001
SD_DMAL EQU     $4002
SD_DMAH EQU     $4003
SD_DMAC EQU     $4004
SD_DBG  EQU     $4008
SD_CRCL EQU     $4009
SD_CRCH EQU     $400A
SD_CRCC EQU     $400B
BUF     EQU     $6000           ; the sector buffer, as the CPU sees it

; variables (System RAM, 16-bit)
V_ARGH  EQU     $0310
V_ARGL  EQU     $0311
V_CRC   EQU     $0312
V_CMD   EQU     $0313
V_TYPE  EQU     $0314           ; 1 SD (byte addressing), 2 SDHC
V_CNT   EQU     $0315
V_ERR   EQU     $0316

        ORG     $1000
        B       main            ; $1000: reset vector
        NOP
        NOP

; $1004: the frame interrupt. The STIC's registers and the display enable are open
; only in the VBlank window, so everything is set here, every frame.
; The CPU does not save its flags on an interrupt, and one can come between a TSTR
; and its branch: the flags are saved with GSWD and put back with RSWD.
isr:    PSHR    R0
        GSWD    R0
        PSHR    R0
        MVO     R0, $0020       ; display enable
        CLRR    R0
        MVO     R0, $0028       ; colour stack: black
        MVO     R0, $0029
        MVO     R0, $002A
        MVO     R0, $002B
        MVO     R0, $002C       ; border: black
        MVI     $0021, R0       ; reading it selects Color Stack mode
        PULR    R0
        RSWD    R0
        PULR    R0
        PULR    R7

main:   MVII    #STACK, R6
        JSR     R5, clrscr
        EIS

        MVII    #BACKTAB, R4
        MVII    #s_title, R1
        MVII    #WHITE, R3
        JSR     R5, puts

        JSR     R5, sdinit      ; R0 = 0 or the failing step
        MVO     R0, V_ERR
        TSTR    R0
        BEQ     m_ok
        ; init failed: show the step and stop
        MVII    #BACKTAB+20, R4
        MVII    #s_fail, R1
        MVII    #RED, R3
        JSR     R5, puts
        MVI     V_ERR, R0
        JSR     R5, puthex
        MVI     V_ERR, R0
        ADDI    #$10, R0
        MVO     R0, V_ERR
        B       m_dbg

m_ok:   MVII    #BACKTAB+20, R4
        MVII    #s_type, R1
        MVII    #GREEN, R3
        JSR     R5, puts
        MVI     V_TYPE, R0
        JSR     R5, puthex

        ; sector 0
        CLRR    R0
        MVO     R0, V_ARGH
        MVO     R0, V_ARGL
        JSR     R5, sdread      ; R0 = 0 or the failing step
        TSTR    R0
        BEQ     m_rd
        MVO     R0, V_ERR
        MVII    #BACKTAB+40, R4
        MVII    #s_rerr, R1
        MVII    #RED, R3
        JSR     R5, puts
        MVI     V_ERR, R0
        JSR     R5, puthex
        MVI     V_ERR, R0
        ADDI    #$20, R0
        MVO     R0, V_ERR
        B       m_dbg

m_rd:   MVII    #BACKTAB+40, R4
        MVII    #s_first, R1
        MVII    #WHITE, R3
        JSR     R5, puts
        MVII    #BUF, R1
        MVI@    R1, R0
        JSR     R5, puthex

        MVII    #BACKTAB+60, R4
        MVII    #s_sig, R1
        MVII    #WHITE, R3
        JSR     R5, puts
        MVII    #BUF+255, R1
        MVI@    R1, R0
        MVO     R0, V_CNT
        JSR     R5, puthex

        MVII    #BACKTAB+80, R4
        MVII    #s_crc, R1
        MVII    #WHITE, R3
        JSR     R5, puts
        MVII    #SD_CRCH, R1
        MVI@    R1, R0
        JSR     R5, puthex
        MVII    #SD_CRCL, R1
        MVI@    R1, R0
        JSR     R5, puthex

        MVI     V_CNT, R0
        CMPI    #$55AA, R0
        BNEQ    m_bad
        MVII    #$AA, R0
        MVO     R0, V_ERR
        MVII    #BACKTAB+100, R4
        MVII    #s_good, R1
        MVII    #GREEN, R3
        JSR     R5, puts
        B       m_dbg
m_bad:  MVII    #$EE, R0
        MVO     R0, V_ERR
        MVII    #BACKTAB+100, R4
        MVII    #s_nosig, R1
        MVII    #YELLOW, R3
        JSR     R5, puts

m_dbg:  MVI     V_TYPE, R0      ; MD = type << 8 | status
        SWAP    R0
        ADD     V_ERR, R0
        MVII    #SD_DBG, R1
        MVO@    R0, R1
m_end:  B       m_end

; ------------------------------------------------------------------ SD card
; spix: send R0, return the byte received in R0. Uses R1, R2.
spix:   MVII    #SD_DATA, R1
        MVO@    R0, R1
        MVII    #SD_CTRL, R1
sx_w:   MVI@    R1, R2
        TSTR    R2
        BMI     sx_w            ; bit 15: busy
        MVII    #SD_DATA, R1
        MVI@    R1, R0
        JR      R5

; csoff / cson: the card's CS pin (slow clock kept); csoff also clocks 8 bits out
csoff:  PSHR    R5
        MVII    #2, R0
        MVII    #SD_CTRL, R1
        MVO@    R0, R1
        MVII    #$FF, R0
        JSR     R5, spix
        PULR    R7
cson:   MVII    #3, R0
        MVII    #SD_CTRL, R1
        MVO@    R0, R1
        JR      R5

; sdcmd: command byte R0 ($40 + n), argument V_ARGH:V_ARGL, CRC byte V_CRC. Returns
; the R1 response in R0 ($FF: none). Uses R1-R3.
sdcmd:  PSHR    R5
        MVO     R0, V_CMD
        MVII    #$FF, R0
        JSR     R5, spix
        MVI     V_CMD, R0
        JSR     R5, spix
        MVI     V_ARGH, R0
        SWAP    R0
        ANDI    #$FF, R0
        JSR     R5, spix
        MVI     V_ARGH, R0
        ANDI    #$FF, R0
        JSR     R5, spix
        MVI     V_ARGL, R0
        SWAP    R0
        ANDI    #$FF, R0
        JSR     R5, spix
        MVI     V_ARGL, R0
        ANDI    #$FF, R0
        JSR     R5, spix
        MVI     V_CRC, R0
        JSR     R5, spix
        MVII    #10, R3
sc_w:   MVII    #$FF, R0
        JSR     R5, spix
        CMPI    #$FF, R0
        BNEQ    sc_x
        DECR    R3
        BNEQ    sc_w
sc_x:   PULR    R7

; sdinit: the card to SPI mode and ready. Returns R0 = 0 (V_TYPE set) or the step that
; failed: 1 CMD0, 2 ACMD41 never ready.
sdinit: PSHR    R5
        MVII    #2, R0          ; slow clock, CS off
        MVII    #SD_CTRL, R1
        MVO@    R0, R1
        MVII    #10, R3         ; 80 clocks
si_p:   MVII    #$FF, R0
        PSHR    R3
        JSR     R5, spix
        PULR    R3
        DECR    R3
        BNEQ    si_p
        MVII    #50, R0         ; CMD0 up to 50 times, like the PC Engine menu
        MVO     R0, V_CNT
si_0:   JSR     R5, cson
        CLRR    R0              ; CMD0
        MVO     R0, V_ARGH
        MVO     R0, V_ARGL
        MVII    #$95, R0
        MVO     R0, V_CRC
        MVII    #$40, R0
        JSR     R5, sdcmd
        MOVR    R0, R2
        PSHR    R2
        JSR     R5, csoff
        PULR    R2
        CMPI    #1, R2
        BEQ     si_c8
        MVI     V_CNT, R0
        DECR    R0
        MVO     R0, V_CNT
        BNEQ    si_0
        MVII    #1, R0
        PULR    R7
si_c8:  JSR     R5, cson        ; CMD8: SDv2 answers 1 and 4 more bytes
        CLRR    R0
        MVO     R0, V_ARGH
        MVII    #$01AA, R0
        MVO     R0, V_ARGL
        MVII    #$87, R0
        MVO     R0, V_CRC
        MVII    #$48, R0
        JSR     R5, sdcmd
        MVII    #1, R2          ; type 1
        CMPI    #1, R0
        BNEQ    si_t
        MVII    #4, R3
si_r4:  MVII    #$FF, R0
        PSHR    R3
        JSR     R5, spix
        PULR    R3
        DECR    R3
        BNEQ    si_r4
        MVII    #2, R2          ; type 2
si_t:   MVO     R2, V_TYPE
        JSR     R5, csoff
        MVII    #1000, R0       ; ACMD41 until the card is ready
        MVO     R0, V_CNT
si_a:   JSR     R5, cson
        CLRR    R0              ; CMD55
        MVO     R0, V_ARGH
        MVO     R0, V_ARGL
        MVII    #$65, R0
        MVO     R0, V_CRC
        MVII    #$77, R0
        JSR     R5, sdcmd
        CLRR    R0              ; ACMD41, HCS set for a v2 card
        MVO     R0, V_ARGL
        MVI     V_TYPE, R0
        CMPI    #2, R0
        BNEQ    si_h
        MVII    #$4000, R0
si_h:   MVO     R0, V_ARGH
        MVII    #$FF, R0
        MVO     R0, V_CRC
        MVII    #$69, R0
        JSR     R5, sdcmd
        MOVR    R0, R2
        PSHR    R2
        JSR     R5, csoff
        PULR    R2
        TSTR    R2
        BEQ     si_rdy
        MVI     V_CNT, R0
        DECR    R0
        MVO     R0, V_CNT
        BNEQ    si_a
        MVII    #2, R0
        PULR    R7
si_rdy: MVI     V_TYPE, R0      ; CMD58: CCS tells SDHC (block addressing) from SDSC
        CMPI    #2, R0
        BNEQ    si_ok
        JSR     R5, cson
        CLRR    R0
        MVO     R0, V_ARGH
        MVO     R0, V_ARGL
        MVII    #$FF, R0
        MVO     R0, V_CRC
        MVII    #$7A, R0
        JSR     R5, sdcmd
        TSTR    R0
        BNEQ    si_o
        MVII    #$FF, R0
        JSR     R5, spix        ; OCR byte 0
        ANDI    #$40, R0
        BNEQ    si_k            ; CCS set: SDHC
        MVII    #1, R0
        MVO     R0, V_TYPE
si_k:   MVII    #3, R3
si_r3:  MVII    #$FF, R0
        PSHR    R3
        JSR     R5, spix
        PULR    R3
        DECR    R3
        BNEQ    si_r3
si_o:   JSR     R5, csoff
si_ok:  CLRR    R0              ; fast clock from here on, CS off
        MVII    #SD_CTRL, R1
        MVO@    R0, R1
        CLRR    R0
        PULR    R7

; sdread: sector V_ARGH:V_ARGL into the buffer (BUF). Returns R0 = 0, or the step that
; failed: 1 CMD17, 2 no data token. Leaves the block's CRC-32 in SD_CRCL/H.
sdread: PSHR    R5
        MVI     V_TYPE, R0
        CMPI    #2, R0
        BEQ     sr_go
        MVII    #9, R3          ; SDSC: byte address = sector << 9
sr_s:   MVI     V_ARGL, R0
        SLLC    R0, 1
        MVO     R0, V_ARGL
        MVI     V_ARGH, R0
        RLC     R0, 1
        MVO     R0, V_ARGH
        DECR    R3
        BNEQ    sr_s
sr_go:  MVII    #1, R0          ; fast clock, CS on
        MVII    #SD_CTRL, R1
        MVO@    R0, R1
        MVII    #$FF, R0
        MVO     R0, V_CRC
        MVII    #$51, R0        ; CMD17
        JSR     R5, sdcmd
        TSTR    R0
        BEQ     sr_t
        JSR     R5, csoff
        MVII    #1, R0
        PULR    R7
sr_t:   MVII    #5000, R0       ; the data token
        MVO     R0, V_CNT
sr_w:   MVII    #$FF, R0
        JSR     R5, spix
        CMPI    #$FE, R0
        BEQ     sr_d
        MVI     V_CNT, R0
        DECR    R0
        MVO     R0, V_CNT
        BNEQ    sr_w
        JSR     R5, csoff
        MVII    #2, R0
        PULR    R7
sr_d:   MVII    #BUF, R0        ; the block to PSRAM $026000
        MVII    #SD_DMAL, R1
        MVO@    R0, R1
        MVII    #2, R0
        MVII    #SD_DMAH, R1
        MVO@    R0, R1
        CLRR    R0
        MVII    #SD_CRCC, R1
        MVO@    R0, R1
        MVII    #SD_DMAC, R1
        MVO@    R0, R1
        MVII    #SD_CTRL, R1
sr_b:   MVI@    R1, R2
        TSTR    R2
        BMI     sr_b            ; the block streams in
        JSR     R5, csoff
        CLRR    R0
        PULR    R7

; ------------------------------------------------------------------ text
; clrscr: BACKTAB all blank (card 0, colour 0). Uses R0, R1, R4.
clrscr: MVII    #BACKTAB, R4
        MVII    #240, R1
        CLRR    R0
cs_lp:  MVO@    R0, R4
        DECR    R1
        BNEQ    cs_lp
        JR      R5

; puts: the 0-ended STRING at R1 to BACKTAB at R4 (R4 advances), colour R3. Uses R0, R1.
puts:   PSHR    R5
        MOVR    R1, R5
ps_lp:  MVI@    R5, R0
        TSTR    R0
        BEQ     ps_end
        SUBI    #32, R0
        SLL     R0, 2
        SLL     R0, 1
        ADDR    R3, R0
        MVO@    R0, R4
        B       ps_lp
ps_end: MOVR    R5, R1
        PULR    R7

; puthex: R0 as 4 hex digits at R4 (R4 advances), colour R3. Uses R1, R2; R0 is kept.
puthex: PSHR    R5
        PSHR    R0
        MVII    #4, R2
ph_lp:  MOVR    R0, R1
        SWAP    R1
        SLR     R1, 2
        SLR     R1, 2
        ANDI    #$F, R1
        ADDI    #hexcard, R1
        MOVR    R1, R5
        MVI@    R5, R1
        ADDR    R3, R1
        MVO@    R1, R4
        SLL     R0, 2
        SLL     R0, 2
        DECR    R2
        BNEQ    ph_lp
        PULR    R0
        PULR    R7
hexcard:
        DECLE   ('0'-32)*8, ('1'-32)*8, ('2'-32)*8, ('3'-32)*8
        DECLE   ('4'-32)*8, ('5'-32)*8, ('6'-32)*8, ('7'-32)*8
        DECLE   ('8'-32)*8, ('9'-32)*8, ('A'-32)*8, ('B'-32)*8
        DECLE   ('C'-32)*8, ('D'-32)*8, ('E'-32)*8, ('F'-32)*8

s_title: STRING "SD PROBE"
        DECLE   0
s_fail: STRING  "INIT FAIL "
        DECLE   0
s_type: STRING  "TYPE "
        DECLE   0
s_rerr: STRING  "READ FAIL "
        DECLE   0
s_first: STRING "WORD0 "
        DECLE   0
s_sig:  STRING  "WORD255 "
        DECLE   0
s_crc:  STRING  "CRC32 "
        DECLE   0
s_good: STRING  "SIGNATURE OK"
        DECLE   0
s_nosig: STRING "NO 55AA SIGNATURE"
        DECLE   0

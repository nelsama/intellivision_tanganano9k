; menu.asm: the SD card menu. It takes the place of the EXEC in menu mode (CPU $1000,
; from intv_tn9k_mem's menu EXEC), reads a FAT32 card (MBR or bare volume, long file
; names) through the SD registers at CPU $4000 (intv_tn9k_sd), lists the folders and
; the .INT / .BIN files of a folder 10 at a time, and starts the one chosen:
;   up / down      move the cursor          left / right   a page up / down
;   I, II, Enter   open a folder / start a game
; Starting a game: the file is streamed once to get its CRC-32 (the SD block streamer
; adds it up), the CRC is looked up in Miasmark's cart_crc table (CPU $5000, 4 words per
; entry) to get a layout (cart_layouts, CPU $5400, 32 words per layout: for each 2K-word
; CPU page, ROM@image page); then every ROM page of the layout is streamed into the
; PSRAM at $010000 + CPU address, the page map goes to MAP_LO/HI and LAUNCH makes the
; board reboot into the game. An unknown CRC takes layout 1, the default map.
; The text routines are those of hwlib.asm of openFPGA-Intellivision (MIT, Miasmark and
; contributors); the SD card sequence follows the PC Engine menu of the same author's
; other project. Assembled with ROMW 10.
; SPDX-License-Identifier: MIT

        ROMW    10
STACK   EQU     $02F1
BACKTAB EQU     $0200
WHITE   EQU     7
GREEN   EQU     5
RED     EQU     2
YELLOW  EQU     6
TAN     EQU     3

SD_DATA EQU     $4000
SD_CTRL EQU     $4001
SD_DMAL EQU     $4002
SD_DMAH EQU     $4003
SD_DMAC EQU     $4004
SD_MAPL EQU     $4005
SD_MAPH EQU     $4006
SD_LAUN EQU     $4007
SD_DBG  EQU     $4008
SD_CRCL EQU     $4009
SD_CRCH EQU     $400A
SD_CRCC EQU     $400B
SD_LIML EQU     $400C           ; the CRC takes only this many bytes (the file's size)
SD_LIMH EQU     $400D
SD_RAMC EQU     $400E           ; the game's cartridge RAM: on << 15, shift << 8, page
BUF     EQU     $6000           ; the sector buffer, as the CPU sees it (PSRAM $026000)
CRCTAB  EQU     $5000
LAYTAB  EQU     $5400
NAMEBUF EQU     $0100           ; 8-bit scratch: a file name, 0-ended (27 bytes)

M_COUNT EQU     0
M_DRAW  EQU     1
M_FIND  EQU     2

; variables (System RAM, 16-bit; pairs are high word first)
V_ARGH  EQU     $0310
V_ARGL  EQU     $0311
V_CRC   EQU     $0312
V_CMD   EQU     $0313
V_TYPE  EQU     $0314           ; 1 SD (byte addressing), 2 SDHC
V_CNT   EQU     $0315
V_ERR   EQU     $0316
V_DL    EQU     $0317           ; where sdread streams the block: PSRAM V_DH:V_DL
V_DH    EQU     $0318
V_NOCLR EQU     $0319           ; <> 0: sdread keeps adding to the CRC
V_PRTH  EQU     $031A           ; partition start
V_PRTL  EQU     $031B
V_FATH  EQU     $031C           ; first FAT sector
V_FATL  EQU     $031D
V_DATH  EQU     $031E           ; first data sector (cluster 2)
V_DATL  EQU     $031F
V_ROOTH EQU     $0320           ; root directory cluster
V_ROOTL EQU     $0321
V_SPC   EQU     $0322           ; sectors per cluster
V_SPCL  EQU     $0323           ; its log2
V_DIRH  EQU     $0324           ; the directory shown
V_DIRL  EQU     $0325
V_CLH   EQU     $0326           ; the cluster being walked
V_CLL   EQU     $0327
V_SEC   EQU     $0328           ; sector within it
V_ND    EQU     $0329           ; folders in the directory
V_NT    EQU     $032A           ; folders + files
V_TOP   EQU     $032B           ; first item on the page
V_SEL   EQU     $032C           ; the cursor's item
V_N     EQU     $032D           ; items passed by the scan
V_MODE  EQU     $032E
V_PASS  EQU     $032F           ; 0 folders, 1 files
V_FLAGS EQU     $0330           ; 1 LFN piece 1 seen, 2 piece 2 seen, 4 end of dir, 8 stop
V_ECNT  EQU     $0331
V_EP    EQU     $0332           ; next entry (word address in BUF)
V_ENT   EQU     $0333           ; the entry being looked at
V_SCH   EQU     $0334           ; the item found: first cluster, size, attributes
V_SCL   EQU     $0335
V_SZH   EQU     $0336
V_SZL   EQU     $0337
V_SATT  EQU     $0338
V_PREV  EQU     $0339
V_FRM   EQU     $033A           ; frames, counted by the interrupt
V_LAST  EQU     $033B
V_RPT   EQU     $033C
V_FN    EQU     $033D           ; fileread: sector of the file wanted
V_FCI   EQU     $033E           ; cluster index and cluster of the last one read
V_FCH   EQU     $033F
V_FCL   EQU     $0340
V_FOK   EQU     $0341
V_FDL   EQU     $0342           ; fileread's destination
V_FDH   EQU     $0343
V_CI    EQU     $0344
V_NSEC  EQU     $0345           ; sectors in the file
V_MAPL  EQU     $0346
V_MAPH  EQU     $0347
V_LAY   EQU     $0348
V_P     EQU     $0349
V_K     EQU     $034A
V_OFF   EQU     $034B
V_T     EQU     $034C
V_T2    EQU     $034D
V_FMD   EQU     $034E           ; fileread's CRC mode
V_PB    EQU     $034F           ; launch: the image page's first sector
V_SI    EQU     $0350           ; scan: ordinal of the directory sector being walked
V_SK    EQU     $0351           ; scan: sectors skipped using the table
V_NS    EQU     $0352           ; scan: V_N at the start of the sector
V_CK    EQU     $0353           ; sectors of the file pass already in CKTAB
V_LF    EQU     $0354           ; sectors up to the last one holding a folder
V_RSI   EQU     $0355           ; the furthest cluster start reached: its sector ordinal
V_RCH   EQU     $0356           ; and its cluster (a place to start walking from)
V_RCL   EQU     $0357
CKTAB   EQU     $0120           ; 8-bit scratch: items counted in each directory sector
CKMAX   EQU     200             ; (file pass; lets a page start where the last scan was)

        ORG     $1000
        B       main            ; $1000: reset vector
        NOP
        NOP

; $1004: the frame interrupt. The STIC's registers and the display enable are open
; only in the VBlank window, so everything is set here, every frame; V_FRM counts
; them. The flags are saved with GSWD and put back with RSWD.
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
        MVI     V_FRM, R0
        INCR    R0
        MVO     R0, V_FRM
        PULR    R0
        RSWD    R0
        PULR    R0
        PULR    R7

main:   MVII    #STACK, R6
        JSR     R5, clrscr
        CLRR    R0
        MVO     R0, V_FRM
        MVO     R0, V_LAST
        MVO     R0, V_PREV
        MVO     R0, V_NOCLR
        MVO     R0, NAMEBUF+26  ; the name buffer's end stays 0
        EIS
        ; card up
m_card: JSR     R5, clrscr
        MVII    #BACKTAB, R4
        MVII    #s_title, R1
        MVII    #WHITE, R3
        JSR     R5, puts
        MVII    #BACKTAB+40, R4
        MVII    #s_wait, R1
        MVII    #YELLOW, R3
        JSR     R5, puts
        JSR     R5, sdinit
        MVO     R0, V_ERR
        TSTR    R0
        BNEQ    m_nocard
        JSR     R5, mount
        MVO     R0, V_ERR
        TSTR    R0
        BEQ     m_mount
m_nocard:
        JSR     R5, clrscr
        MVII    #BACKTAB, R4
        MVII    #s_title, R1
        MVII    #WHITE, R3
        JSR     R5, puts
        MVII    #BACKTAB+40, R4
        MVII    #s_nocard, R1
        MVII    #RED, R3
        JSR     R5, puts
        MVI     V_ERR, R0
        JSR     R5, puthex
        MVI     V_ERR, R0
        MVII    #SD_DBG, R1
        MVO@    R0, R1
        MVII    #180, R2        ; try again in 3 s
m_ret:  MVI     V_FRM, R0
m_rw:   MVI     V_FRM, R1
        CMPR    R0, R1
        BEQ     m_rw
        DECR    R2
        BNEQ    m_ret
        J       m_card

        ; the card is up: the root folder
m_mount:
        MVI     V_ROOTH, R0
        MVO     R0, V_DIRH
        MVI     V_ROOTL, R0
        MVO     R0, V_DIRL
        MVI     V_TYPE, R0
        SWAP    R0
        ADDI    #$AA, R0
        MVII    #SD_DBG, R1
        MVO@    R0, R1          ; MD = type << 8 | $AA: the card and its FAT32 are good
m_dir:  CLRR    R0
        MVO     R0, V_CK
        MVO     R0, V_LF
        MVO     R0, V_TOP
        MVO     R0, V_SEL
        MVII    #M_COUNT, R0
        MVO     R0, V_MODE
        JSR     R5, scan
        CLRR    R0              ; the cluster to walk from: the folder's first again
        MVO     R0, V_RSI
        MVI     V_DIRH, R1
        MVO     R1, V_RCH
        MVI     V_DIRL, R1
        MVO     R1, V_RCL
        JSR     R5, redraw

; ------------------------------------------------------------------ the loop
loop:   MVI     V_FRM, R0
        MVI     V_LAST, R1
        CMPR    R1, R0
        BEQ     loop
        MVO     R0, V_LAST
        JSR     R5, getkey
        TSTR    R0
        BNEQ    lp_k
        MVO     R0, V_PREV
        B       loop
lp_k:   MOVR    R0, R2
        MVI     V_PREV, R1
        CMPR    R1, R0
        BNEQ    lp_new
        CMPI    #5, R2          ; held: a cursor key repeats, select does not
        BGE     loop
        MVI     V_RPT, R0
        DECR    R0
        MVO     R0, V_RPT
        TSTR    R0
        BNEQ    loop
        MVII    #3, R0
        MVO     R0, V_RPT
        B       lp_act
lp_new: MVO     R2, V_PREV
        MVII    #15, R0
        MVO     R0, V_RPT
lp_act: MVI     V_TOP, R0
        MVO     R0, V_T2        ; the page before the key
        MVI     V_PREV, R2
        CMPI    #1, R2
        BEQ     k_up
        CMPI    #2, R2
        BEQ     k_down
        CMPI    #3, R2
        BEQ     k_left
        CMPI    #4, R2
        BEQ     k_right
        J       k_sel

k_up:   MVI     V_SEL, R0
        TSTR    R0
        BEQ     loop
        DECR    R0
        MVO     R0, V_SEL
        B       k_fix
k_down: MVI     V_SEL, R0
        INCR    R0
        MVI     V_NT, R1
        CMPR    R1, R0
        BGE     loop
        MVO     R0, V_SEL
        B       k_fix
k_left: MVI     V_SEL, R0
        SUBI    #10, R0
        BGE     k_l2
        CLRR    R0
k_l2:   MVO     R0, V_SEL
        B       k_fix
k_right: MVI    V_SEL, R0
        ADDI    #10, R0
        MVI     V_NT, R1
        DECR    R1              ; the last item
        BMI     loop            ; (empty folder)
        CMPR    R1, R0
        BLE     k_r2
        MOVR    R1, R0
k_r2:   MVO     R0, V_SEL
k_fix:  MVI     V_SEL, R0       ; the cursor must be on the page
        MVI     V_TOP, R1
        CMPR    R1, R0
        BGE     kf_a
        MVO     R0, V_TOP
        B       kf_d
kf_a:   MOVR    R1, R2
        ADDI    #10, R2
        CMPR    R2, R0
        BLT     kf_c
        SUBI    #9, R0
        MVO     R0, V_TOP
kf_d:   JSR     R5, redraw
        B       loop
kf_c:   JSR     R5, drawcur
        JSR     R5, drawstat
        B       loop

; start the item: a folder is opened, a file is loaded and started
k_sel:  MVI     V_NT, R0
        TSTR    R0
        BEQ     loop
        MVII    #M_FIND, R0
        MVO     R0, V_MODE
        JSR     R5, scan
        MVI     V_SATT, R0
        ANDI    #$10, R0
        BEQ     k_file
        MVI     V_SCH, R0       ; a folder; cluster 0 is the root
        MVI     V_SCL, R1
        MOVR    R0, R2
        ADDR    R1, R2
        BNEQ    k_d2
        MVI     V_ROOTH, R0
        MVI     V_ROOTL, R1
k_d2:   MVO     R0, V_DIRH
        MVO     R1, V_DIRL
        J       m_dir
k_file: JSR     R5, launch      ; only returns when it fails
        MVO     R0, V_ERR
        MVII    #BACKTAB+220, R4
        MVII    #s_lerr, R1
        MVII    #RED, R3
        JSR     R5, puts
        MVI     V_ERR, R0
        JSR     R5, puthex
        J       loop

; getkey: R0 = 0 none, 1 up, 2 down, 3 left, 4 right, 5 select (hand controller $01FE)
getkey: MVI     $01FE, R0
        COMR    R0
        ANDI    #$FF, R0
        BEQ     gk_n
        MOVR    R0, R1
        ANDI    #$E0, R1
        BNEQ    gk_s
        CMPI    #$04, R0        ; the disc: N NE NW are up, S SE SW down
        BEQ     gk_u
        CMPI    #$16, R0
        BEQ     gk_u
        CMPI    #$1C, R0
        BEQ     gk_u
        CMPI    #$01, R0
        BEQ     gk_d
        CMPI    #$13, R0
        BEQ     gk_d
        CMPI    #$19, R0
        BEQ     gk_d
        CMPI    #$08, R0
        BEQ     gk_l
        CMPI    #$02, R0
        BEQ     gk_r
gk_n:   CLRR    R0
        JR      R5
gk_u:   MVII    #1, R0
        JR      R5
gk_d:   MVII    #2, R0
        JR      R5
gk_l:   MVII    #3, R0
        JR      R5
gk_r:   MVII    #4, R0
        JR      R5
gk_s:   CMPI    #$A0, R0        ; the side buttons and Enter select
        BEQ     gk_e
        CMPI    #$60, R0
        BEQ     gk_e
        CMPI    #$C0, R0
        BEQ     gk_e
        CMPI    #$28, R0
        BNEQ    gk_n
gk_e:   MVII    #5, R0
        JR      R5

; ------------------------------------------------------------------ the screen
; redraw: the list (10 rows from V_TOP), the cursor and the status line
redraw: PSHR    R5
        MVII    #BACKTAB+20, R4
        MVII    #200, R1
        CLRR    R0
rd_c:   MVO@    R0, R4
        DECR    R1
        BNEQ    rd_c
        MVII    #BACKTAB, R4
        MVII    #s_title, R1
        MVII    #WHITE, R3
        JSR     R5, puts
        MVII    #M_DRAW, R0
        MVO     R0, V_MODE
        JSR     R5, scan
        JSR     R5, drawcur
        JSR     R5, drawstat
        PULR    R7

; drawcur: '>' at the selected row's first column, blank at the others
drawcur: PSHR   R5
        MVII    #BACKTAB+20, R4
        MVI     V_SEL, R3
        MVI     V_TOP, R0
        SUBR    R0, R3          ; the cursor's row
        CLRR    R2
dc_l:   CMPR    R3, R2
        BEQ     dc_s
        CLRR    R0
        B       dc_w
dc_s:   MVII    #('>'-32)*8+WHITE, R0
dc_w:   MVO@    R0, R4
        ADDI    #19, R4
        INCR    R2
        CMPI    #10, R2
        BNEQ    dc_l
        PULR    R7

; drawstat: "nnn/nnn" (item / items) and the hint, in the last row
drawstat: PSHR  R5
        MVII    #BACKTAB+220, R4
        MVII    #20, R1
        CLRR    R0
ds_c:   MVO@    R0, R4
        DECR    R1
        BNEQ    ds_c
        MVII    #BACKTAB+220, R4
        MVII    #TAN, R3
        MVI     V_NT, R0
        TSTR    R0
        BEQ     ds_e
        MVI     V_SEL, R0
        INCR    R0
        JSR     R5, putdec
        MVII    #('/'-32)*8+TAN, R0
        MVO@    R0, R4
        MVI     V_NT, R0
        JSR     R5, putdec
        MVII    #BACKTAB+229, R4
        MVII    #s_hint, R1
        JSR     R5, puts
        PULR    R7
ds_e:   MVII    #s_empty, R1
        JSR     R5, puts
        PULR    R7

; putdec: R0 (0-999) as 3 digits at R4, colour R3
putdec: PSHR    R5
        MOVR    R0, R1
        MVII    #100, R2
        JSR     R5, pd_dig
        MVII    #10, R2
        JSR     R5, pd_dig
        MVII    #1, R2
        JSR     R5, pd_dig
        PULR    R7
pd_dig: CLRR    R0
pd_l:   CMPR    R2, R1
        BLT     pd_w
        SUBR    R2, R1
        INCR    R0
        B       pd_l
pd_w:   ADDI    #'0'-32, R0
        SLL     R0, 2
        SLL     R0, 1
        ADDR    R3, R0
        MVO@    R0, R4
        JR      R5

; ------------------------------------------------------------------ the directory
; scan: walks the current folder, folders first (pass 0) then files (pass 1), V_N
; counting the items. M_COUNT: V_ND and V_NT are set. M_DRAW: items V_TOP to V_TOP+9
; are drawn. M_FIND: the item V_SEL is left in V_SCH:V_SCL, V_SZH:V_SZL, V_SATT.
scan:   PSHR    R5
        CLRR    R0
        MVO     R0, V_N
        MVO     R0, V_PASS
        MVO     R0, V_FLAGS
        MVI     V_MODE, R1
        TSTR    R1
        BEQ     sc_p
        MVI     V_TOP, R0       ; no folder is wanted past the folders: start with the files
        CMPI    #M_DRAW, R1
        BEQ     sc_t
        MVI     V_SEL, R0
sc_t:   MVI     V_ND, R1
        CMPR    R1, R0
        BLT     sc_p
        MVO     R1, V_N
        MVII    #1, R0
        MVO     R0, V_PASS
sc_p:   MVI     V_FLAGS, R0
        ANDI    #3, R0          ; (the end and stop flags are clear)
        MVO     R0, V_FLAGS
        MVI     V_DIRH, R0
        MVO     R0, V_CLH
        MVI     V_DIRL, R0
        MVO     R0, V_CLL
        CLRR    R0
        MVO     R0, V_SI
        MVO     R0, V_SEC
        MVI     V_PASS, R0      ; the file pass of a page or a find: skip the sectors
        TSTR    R0              ; whose items all come before the wanted one
        BEQ     sc_cl
        MVI     V_MODE, R0
        TSTR    R0
        BEQ     sc_cl
        MVI     V_TOP, R2
        CMPI    #M_DRAW, R0
        BEQ     sk_t
        MVI     V_SEL, R2
sk_t:   MVI     V_N, R3         ; (V_N = the folders)
sk_l:   MVI     V_SI, R1
        MVI     V_CK, R0
        CMPR    R0, R1
        BGE     sk_d            ; past what the table knows
        ADDI    #CKTAB, R1
        MVI@    R1, R0
        ANDI    #$FF, R0
        ADDR    R3, R0
        CMPR    R2, R0
        BGE     sk_d            ; the wanted item is not past this sector
        MOVR    R0, R3
        MVI     V_SI, R1
        INCR    R1
        MVO     R1, V_SI
        B       sk_l
sk_d:   MVI     V_SI, R1
        MVO     R1, V_SK
        MVO     R3, V_N
        MVI     V_RSI, R0
        CMPR    R0, R1
        BLT     sk_z            ; (R1 = the sectors to skip)
        MVO     R0, V_SI        ; start from the furthest cluster reached
        MVI     V_RCH, R0
        MVO     R0, V_CLH
        MVI     V_RCL, R0
        MVO     R0, V_CLL
        B       sk_w
sk_z:   CLRR    R0
        MVO     R0, V_SI
sk_w:   MVI     V_SI, R0        ; walk the cluster chain to that sector
        MVI     V_SK, R1
        CMPR    R1, R0
        BGE     sc_se
        INCR    R0
        MVO     R0, V_SI
        MVI     V_SEC, R0
        INCR    R0
        MVO     R0, V_SEC
        MVI     V_SPC, R1
        CMPR    R1, R0
        BNEQ    sk_w
        JSR     R5, fatnext
        TSTR    R0
        BNEQ    sc_x
        CLRR    R0
        MVO     R0, V_SEC
        JSR     R5, rcsave
        B       sk_w
sc_cl:  CLRR    R0
        MVO     R0, V_SEC
        JSR     R5, rcsave
sc_se:  MVI     V_N, R0
        MVO     R0, V_NS
        JSR     R5, cl2lba
        JSR     R5, rdbuf
        TSTR    R0
        BNEQ    sc_x
        MVII    #BUF, R0
        MVO     R0, V_EP
        MVII    #16, R0
        MVO     R0, V_ECNT
sc_en:  JSR     R5, entry
        MVI     V_FLAGS, R0
        ANDI    #12, R0         ; end of the folder, or stop
        BNEQ    sc_pe
        MVI     V_ECNT, R0
        DECR    R0
        MVO     R0, V_ECNT
        TSTR    R0
        BNEQ    sc_en
        MVI     V_PASS, R0      ; the sector is done
        TSTR    R0
        BNEQ    sd_f
        MVI     V_MODE, R0      ; folders: no more sectors with any past the last one
        TSTR    R0
        BEQ     sd_n
        MVI     V_SI, R0
        INCR    R0
        MVI     V_LF, R1
        CMPR    R1, R0
        BGE     sc_pe
        B       sd_n
sd_f:   MVI     V_SI, R1        ; files: remember how many items it held
        MVI     V_CK, R0
        CMPR    R0, R1
        BNEQ    sd_n            ; (known already)
        CMPI    #CKMAX, R1
        BGE     sd_n
        MVI     V_N, R0
        MVI     V_NS, R2
        SUBR    R2, R0
        ADDI    #CKTAB, R1
        MVO@    R0, R1
        MVI     V_CK, R0
        INCR    R0
        MVO     R0, V_CK
sd_n:   MVI     V_SI, R0
        INCR    R0
        MVO     R0, V_SI
        MVI     V_SEC, R0       ; next sector, then next cluster
        INCR    R0
        MVO     R0, V_SEC
        MVI     V_SPC, R1
        CMPR    R1, R0
        BNEQ    sc_se
        JSR     R5, fatnext
        TSTR    R0
        BEQ     sc_cl
sc_pe:  MVI     V_PASS, R0      ; the pass is over
        TSTR    R0
        BNEQ    sc_f
        MVI     V_MODE, R1      ; after the folders: how many
        TSTR    R1
        BNEQ    sc_n1
        MVI     V_N, R1
        MVO     R1, V_ND
sc_n1:  MVI     V_FLAGS, R0
        ANDI    #8, R0
        BNEQ    sc_x
        MVII    #1, R0
        MVO     R0, V_PASS
        MVI     V_FLAGS, R0
        ANDI    #3, R0
        MVO     R0, V_FLAGS
        B       sc_p
sc_f:   MVI     V_MODE, R1
        TSTR    R1
        BNEQ    sc_x
        MVI     V_N, R1
        MVO     R1, V_NT
sc_x:   PULR    R7

; rcsave: a cluster of the directory starts at sector V_SI: keep it if it is the furthest
rcsave: MVI     V_SI, R0
        MVI     V_RSI, R1
        CMPR    R1, R0
        BLE     rc_x
        MVO     R0, V_RSI
        MVI     V_CLH, R0
        MVO     R0, V_RCH
        MVI     V_CLL, R0
        MVO     R0, V_RCL
rc_x:   JR      R5

; entry: the directory entry at V_EP (16 words of BUF); V_EP moves to the next one
entry:  PSHR    R5
        MVI     V_EP, R1
        MVO     R1, V_ENT
        MOVR    R1, R0
        ADDI    #16, R0
        MVO     R0, V_EP
        MVI@    R1, R0          ; word 0: the first two name bytes
        SWAP    R0
        ANDI    #$FF, R0
        BEQ     en_end          ; 0: no more entries
        CMPI    #$E5, R0
        BEQ     en_fin          ; deleted
        MOVR    R1, R3
        ADDI    #5, R3
        MVI@    R3, R0          ; word 5: the attributes are its low byte
        ANDI    #$FF, R0
        MVO     R0, V_SATT
        CMPI    #$0F, R0
        BEQ     en_lfn          ; a long name piece
        ANDI    #$0E, R0        ; hidden, system, volume label
        BNEQ    en_fin
        MVI     V_SATT, R0
        ANDI    #$10, R0
        BEQ     en_f
        MVI     V_PASS, R2      ; a folder: pass 0 only, and not "."
        TSTR    R2
        BNEQ    en_fin
        MVI@    R1, R0
        CMPI    #$2E20, R0
        BEQ     en_fin
        B       en_ok
en_f:   MVI     V_PASS, R2      ; a file: pass 1 only, and .INT or .BIN
        TSTR    R2
        BEQ     en_fin
        MOVR    R1, R3
        ADDI    #4, R3
        MVI@    R3, R0          ; the extension: word 4 and the high byte of word 5
        INCR    R3
        MVI@    R3, R2
        SWAP    R2
        ANDI    #$FF, R2
        CMPI    #$494E, R0      ; "IN" "T"
        BNEQ    en_b
        CMPI    #$54, R2
        BEQ     en_ok
        B       en_fin
en_b:   CMPI    #$4249, R0      ; "BI" "N"
        BNEQ    en_fin
        CMPI    #$4E, R2
        BNEQ    en_fin
en_ok:  MVI     V_MODE, R0
        TSTR    R0
        BNEQ    en_o2
        MVI     V_PASS, R0      ; counting the folders: where the last one is
        TSTR    R0
        BNEQ    en_inc
        MVI     V_SI, R0
        INCR    R0
        MVO     R0, V_LF
        B       en_inc
en_o2:  MVI     V_MODE, R0
        CMPI    #M_DRAW, R0
        BEQ     en_draw
        MVI     V_N, R0         ; M_FIND
        MVI     V_SEL, R1
        CMPR    R1, R0
        BNEQ    en_inc
        JSR     R5, capture
        B       en_stop
en_zz:  MVI     V_MODE, R0
        TSTR    R0
        BEQ     en_inc
        CMPI    #M_DRAW, R0
        BEQ     en_draw
        MVI     V_N, R0         ; M_FIND
        MVI     V_SEL, R1
        CMPR    R1, R0
        BNEQ    en_inc
        JSR     R5, capture
        B       en_stop
en_draw: MVI    V_N, R0
        MVI     V_TOP, R1
        CMPR    R1, R0
        BLT     en_inc          ; before the page
        SUBR    R1, R0
        MVO     R0, V_T         ; the row
        JSR     R5, mkname
        JSR     R5, drawrow
        MVI     V_T, R0
        CMPI    #9, R0
        BNEQ    en_inc
        MVI     V_N, R0         ; the page is full
        INCR    R0
        MVO     R0, V_N
        B       en_stop
en_inc: MVI     V_N, R0
        INCR    R0
        MVO     R0, V_N
en_fin: MVI     V_FLAGS, R0     ; a real entry ends its long name
        ANDI    #$FC, R0
        MVO     R0, V_FLAGS
        PULR    R7
en_end: MVI     V_FLAGS, R0
        ANDI    #$FB, R0
        XORI    #4, R0
        MVO     R0, V_FLAGS
        PULR    R7
en_stop: MVI    V_FLAGS, R0
        ANDI    #$F7, R0
        XORI    #8, R0
        MVO     R0, V_FLAGS
        PULR    R7
en_lfn: JSR     R5, lfn
        PULR    R7

; capture: the entry V_ENT's cluster, size and attributes
capture: PSHR   R5
        MVI     V_ENT, R1
        MOVR    R1, R3
        ADDI    #10, R3
        MVI@    R3, R0          ; cluster high: bytes 20-21
        SWAP    R0
        MVO     R0, V_SCH
        MOVR    R1, R3
        ADDI    #13, R3
        MVI@    R3, R0          ; cluster low: bytes 26-27
        SWAP    R0
        MVO     R0, V_SCL
        ADDI    #14, R1
        MVI@    R1, R0          ; size: bytes 28-31
        SWAP    R0
        MVO     R0, V_SZL
        INCR    R1
        MVI@    R1, R0
        SWAP    R0
        MVO     R0, V_SZH
        PULR    R7

; lfn: a long name piece. Piece 1 holds characters 0-12 and piece 2 characters 13-25
; (pieces come last first); only the low byte of each UCS-2 character is kept.
lfn:    PSHR    R5
        MVI     V_ENT, R1
        MVI@    R1, R0
        SWAP    R0
        ANDI    #$3F, R0
        MVO     R0, V_T
        CMPI    #1, R0
        BEQ     lf_1
        CMPI    #2, R0
        BNEQ    lf_x
        MVII    #NAMEBUF+13, R4
        B       lf_go
lf_1:   MVII    #NAMEBUF, R4
lf_go:  MVII    #lfn_tab, R5
lf_l:   MVI@    R5, R0
        CMPI    #$3FF, R0
        BEQ     lf_end
        MOVR    R0, R2
        ANDI    #$FF, R0
        ADDR    R1, R0
        MOVR    R0, R3
        MVI@    R3, R0          ; the word with the character
        ANDI    #$100, R2
        BEQ     lf_lo
        SWAP    R0
lf_lo:  ANDI    #$FF, R0
        BEQ     lf_t
        CMPI    #$FF, R0
        BEQ     lf_t
        MVO@    R0, R4
        B       lf_l
lf_t:   CLRR    R0              ; the name ends here
        MVO@    R0, R4
lf_end: MVI     V_T, R0
        CMPI    #1, R0
        BNEQ    lf_s2
        MVI     V_FLAGS, R0
        ANDI    #2, R0
        BNEQ    lf_h1           ; piece 2 came first: the name goes on
        CLRR    R0
        MVO     R0, NAMEBUF+13
lf_h1:  MVI     V_FLAGS, R0
        ANDI    #$FE, R0
        XORI    #1, R0
        MVO     R0, V_FLAGS
        PULR    R7
lf_s2:  MVI     V_FLAGS, R0
        ANDI    #$FD, R0
        XORI    #2, R0
        MVO     R0, V_FLAGS
lf_x:   PULR    R7
lfn_tab: DECLE  0, 1, 2, 3, 4
        DECLE   $107, $108, $109, $10A, $10B, $10C
        DECLE   $10E, $10F
        DECLE   $3FF

; mkname: the name of the entry V_ENT in NAMEBUF (a long name is already there)
mkname: PSHR    R5
        MVI     V_FLAGS, R0
        ANDI    #1, R0
        BNEQ    mk_x
        MVI     V_ENT, R1
        MVII    #NAMEBUF, R4
        MVII    #4, R2
m8_l:   MVI@    R1, R0          ; the 8 name bytes
        MOVR    R0, R3
        SWAP    R0
        ANDI    #$FF, R0
        MVO@    R0, R4
        MOVR    R3, R0
        ANDI    #$FF, R0
        MVO@    R0, R4
        INCR    R1
        DECR    R2
        BNEQ    m8_l
        MVII    #NAMEBUF+7, R3  ; trim the spaces
m8_t:   MVI@    R3, R0
        CMPI    #32, R0
        BNEQ    m8_e
        DECR    R3
        B       m8_t
m8_e:   MOVR    R3, R4
        INCR    R4
        MVI@    R1, R0          ; word 4: extension bytes 0 and 1
        MOVR    R0, R3
        SWAP    R0
        ANDI    #$FF, R0
        CMPI    #32, R0
        BEQ     m8_x
        MVII    #'.', R2
        MVO@    R2, R4
        MVO@    R0, R4
        MOVR    R3, R0
        ANDI    #$FF, R0
        CMPI    #32, R0
        BEQ     m8_x
        MVO@    R0, R4
        INCR    R1
        MVI@    R1, R0          ; word 5: extension byte 2
        SWAP    R0
        ANDI    #$FF, R0
        CMPI    #32, R0
        BEQ     m8_x
        MVO@    R0, R4
m8_x:   CLRR    R0
        MVO@    R0, R4
mk_x:   PULR    R7

; drawrow: NAMEBUF in row V_T of the list (columns 1-19), yellow for a folder
drawrow: PSHR   R5
        MVI     V_T, R0
        SLL     R0, 2
        MOVR    R0, R1
        SLL     R0, 2
        ADDR    R1, R0
        ADDI    #BACKTAB+21, R0
        MOVR    R0, R4
        MVI     V_SATT, R0
        ANDI    #$10, R0
        BEQ     dr_f
        MVII    #YELLOW, R3
        B       dr_c
dr_f:   MVII    #WHITE, R3
dr_c:   MVII    #NAMEBUF, R5
        MVII    #19, R2
dr_l:   MVI@    R5, R0
        TSTR    R0
        BEQ     dr_pad
        CMPI    #97, R0         ; lower case to upper case; the font has no more
        BLT     dr_k
        CMPI    #122, R0
        BGT     dr_k
        SUBI    #32, R0
dr_k:   CMPI    #32, R0
        BLT     dr_q
        CMPI    #95, R0
        BLE     dr_w
dr_q:   MVII    #63, R0         ; '?'
dr_w:   SUBI    #32, R0
        SLL     R0, 2
        SLL     R0, 1
        ADDR    R3, R0
        MVO@    R0, R4
        DECR    R2
        BNEQ    dr_l
        PULR    R7
dr_pad: CLRR    R0
        MVO@    R0, R4
        DECR    R2
        BNEQ    dr_pad
        PULR    R7

; ------------------------------------------------------------------ FAT32
; addw: the pair at R1 (high word, low word) += R0. Uses R0-R3.
addw:   INCR    R1
        ADD@    R1, R0
        MVO@    R0, R1
        MVII    #0, R3
        BNC     aw_n
        MVII    #1, R3
aw_n:   DECR    R1
        MVI@    R1, R0
        ADDR    R3, R0
        MVO@    R0, R1
        JR      R5

; add32: the pair at R1 += the pair at R2. Uses R0-R3.
add32:  PSHR    R5
        PSHR    R2
        INCR    R2
        MVI@    R2, R0
        JSR     R5, addw
        PULR    R2
        MVI@    R2, R0
        ADD@    R1, R0
        MVO@    R0, R1
        PULR    R7

; cl2lba: V_ARGH:V_ARGL = V_DAT + (V_CL - 2) * sectors per cluster + V_SEC
cl2lba: PSHR    R5
        MVI     V_CLH, R0
        MVO     R0, V_ARGH
        MVI     V_CLL, R0
        ADDI    #$FFFE, R0      ; - 2: carry unless it borrows
        MVO     R0, V_ARGL
        BC      cb_ok
        MVI     V_ARGH, R0
        DECR    R0
        MVO     R0, V_ARGH
cb_ok:  MVI     V_SPCL, R3
cb_sh:  TSTR    R3
        BEQ     cb_d
        MVI     V_ARGL, R0
        SLLC    R0, 1
        MVO     R0, V_ARGL
        MVI     V_ARGH, R0
        RLC     R0, 1
        MVO     R0, V_ARGH
        DECR    R3
        B       cb_sh
cb_d:   MVII    #V_ARGH, R1
        MVII    #V_DATH, R2
        JSR     R5, add32
        MVI     V_SEC, R0
        MVII    #V_ARGH, R1
        JSR     R5, addw
        PULR    R7

; fatnext: V_CL = the cluster after V_CL. R0 = 0, or 1 at the end of the chain.
fatnext: PSHR   R5
        MVI     V_CLH, R0
        MVO     R0, V_ARGH
        MVI     V_CLL, R0
        MVO     R0, V_ARGL
        MVII    #7, R3          ; the FAT sector: V_FAT + cluster / 128
fn_s:   MVI     V_ARGH, R0
        CLRC
        RRC     R0, 1
        MVO     R0, V_ARGH
        MVI     V_ARGL, R0
        RRC     R0, 1
        MVO     R0, V_ARGL
        DECR    R3
        BNEQ    fn_s
        MVII    #V_ARGH, R1
        MVII    #V_FATH, R2
        JSR     R5, add32
        JSR     R5, rdbuf
        TSTR    R0
        BNEQ    fn_e
        MVI     V_CLL, R0       ; the entry: two words at 2 * (cluster mod 128)
        ANDI    #$7F, R0
        SLL     R0, 1
        ADDI    #BUF, R0
        MOVR    R0, R1
        MVI@    R1, R0
        SWAP    R0
        MVO     R0, V_CLL
        INCR    R1
        MVI@    R1, R0
        SWAP    R0
        ANDI    #$0FFF, R0
        MVO     R0, V_CLH
        CMPI    #$0FFF, R0
        BNEQ    fn_ok
        MVI     V_CLL, R0
        ADDI    #8, R0          ; $0FFFFFF8 and up: end of chain
        BC      fn_e
fn_ok:  CLRR    R0
        PULR    R7
fn_e:   MVII    #1, R0
        PULR    R7

; mount: partition, boot sector, FAT32 parameters. R0 = 0, or 1 read error, 2 no
; $55AA, 3 not FAT32 with 512-byte sectors.
mount:  PSHR    R5
        CLRR    R0
        MVO     R0, V_ARGH
        MVO     R0, V_ARGL
        JSR     R5, rdbuf
        TSTR    R0
        BNEQ    mt_e1
        MVII    #BUF+255, R1
        MVI@    R1, R0
        CMPI    #$55AA, R0
        BNEQ    mt_e2
        MVII    #BUF, R1
        MVI@    R1, R0
        SWAP    R0
        ANDI    #$FF, R0
        CMPI    #$EB, R0        ; a jump: sector 0 is the boot sector itself
        BEQ     mt_b0
        CMPI    #$E9, R0
        BEQ     mt_b0
        MVII    #BUF+225, R1    ; the MBR: first partition, type byte 450
        MVI@    R1, R0
        SWAP    R0
        ANDI    #$FF, R0
        CMPI    #$0B, R0
        BEQ     mt_p
        CMPI    #$0C, R0
        BNEQ    mt_e3
mt_p:   MVII    #BUF+227, R1    ; its first sector: bytes 454-457
        MVI@    R1, R0
        SWAP    R0
        MVO     R0, V_PRTL
        INCR    R1
        MVI@    R1, R0
        SWAP    R0
        MVO     R0, V_PRTH
        B       mt_bp
mt_b0:  CLRR    R0
        MVO     R0, V_PRTH
        MVO     R0, V_PRTL
mt_bp:  MVI     V_PRTH, R0
        MVO     R0, V_ARGH
        MVI     V_PRTL, R0
        MVO     R0, V_ARGL
        JSR     R5, rdbuf
        TSTR    R0
        BNEQ    mt_e1
        MVII    #BUF+5, R1
        MVI@    R1, R0          ; bytes 10-11: the bytes per sector's low byte is the second
        ANDI    #$FF, R0
        BNEQ    mt_e3
        INCR    R1
        MVI@    R1, R0          ; word 6: bytes 12 (high byte of the size) and 13 (sectors per cluster)
        MOVR    R0, R2
        SWAP    R0
        ANDI    #$FF, R0
        CMPI    #2, R0
        BNEQ    mt_e3
        MOVR    R2, R0
        ANDI    #$FF, R0
        BEQ     mt_e3
        MVO     R0, V_SPC
        CLRR    R3
mt_lg:  CMPI    #1, R0
        BEQ     mt_ld
        SLR     R0, 1
        INCR    R3
        B       mt_lg
mt_ld:  MVO     R3, V_SPCL
        MVII    #BUF+11, R1     ; bytes 22-23 (FAT16 size) must be 0
        MVI@    R1, R0
        TSTR    R0
        BNEQ    mt_e3
        MVII    #BUF+18, R1     ; the FAT's size: bytes 36-39
        MVI@    R1, R0
        SWAP    R0
        MVO     R0, V_CLL
        INCR    R1
        MVI@    R1, R0
        SWAP    R0
        MVO     R0, V_CLH
        MVII    #BUF+22, R1     ; the root's cluster: bytes 44-47
        MVI@    R1, R0
        SWAP    R0
        MVO     R0, V_ROOTL
        INCR    R1
        MVI@    R1, R0
        SWAP    R0
        MVO     R0, V_ROOTH
        MVII    #BUF+8, R1      ; byte 16: the number of FATs
        MVI@    R1, R0
        SWAP    R0
        ANDI    #$FF, R0
        MVO     R0, V_T
        MVI     V_PRTH, R0      ; FAT = partition + reserved sectors (bytes 14-15)
        MVO     R0, V_FATH
        MVI     V_PRTL, R0
        MVO     R0, V_FATL
        MVII    #BUF+7, R1
        MVI@    R1, R0
        SWAP    R0
        MVII    #V_FATH, R1
        JSR     R5, addw
        MVI     V_FATH, R0      ; data = FAT + FATs * FAT size
        MVO     R0, V_DATH
        MVI     V_FATL, R0
        MVO     R0, V_DATL
mt_f:   MVI     V_T, R0
        TSTR    R0
        BEQ     mt_ok
        DECR    R0
        MVO     R0, V_T
        MVII    #V_DATH, R1
        MVII    #V_CLH, R2
        JSR     R5, add32
        B       mt_f
mt_ok:  CLRR    R0
        PULR    R7
mt_e1:  MVII    #1, R0
        PULR    R7
mt_e2:  MVII    #2, R0
        PULR    R7
mt_e3:  MVII    #3, R0
        PULR    R7

; ------------------------------------------------------------------ starting a game
; launch: the file found by M_FIND (V_SCH:V_SCL, V_SZH:V_SZL) is loaded and started.
; Returns only on a failure: R0 = 10 + read error, 20 empty file, 30 no page loaded.
launch: PSHR    R5
        MVI     V_SZL, R0       ; sectors = ceil(size / 512)
        MVI     V_SZH, R1
        MOVR    R0, R2
        ANDI    #$1FF, R2
        MVO     R2, V_T2        ; <> 0: a partial last sector
        SLR     R0, 2           ; >> 9
        SLR     R0, 2
        SLR     R0, 2
        SLR     R0, 2
        SLR     R0, 1
        MOVR    R1, R2
        SLL     R2, 2           ; the high word << 7
        SLL     R2, 2
        SLL     R2, 2
        SLL     R2, 1
        ADDR    R2, R0
        MVI     V_T2, R2
        TSTR    R2
        BEQ     la_n
        INCR    R0
la_n:   MVO     R0, V_NSEC
        TSTR    R0
        BNEQ    la_ne
        MVII    #20, R0
        PULR    R7
la_ne:  CLRR    R0
        MVO     R0, V_FOK
        MVO     R0, V_FN
        MVII    #1, R0          ; pass 1 adds every block to the CRC
        MVO     R0, V_FMD
        CLRR    R0
        MVII    #SD_CRCC, R1
        MVO@    R0, R1
        MVI     V_SZL, R0       ; ... of the file's bytes only, not the rest of its last sector
        MVII    #SD_LIML, R1
        MVO@    R0, R1
        MVI     V_SZH, R0
        MVII    #SD_LIMH, R1
        MVO@    R0, R1
        CLRR    R0              ; no cartridge RAM unless the layout has one
        MVII    #SD_RAMC, R1
        MVO@    R0, R1
        ; pass 1: the CRC of the whole file
la_c:   MVI     V_FN, R0
        MVI     V_NSEC, R1
        CMPR    R1, R0
        BGE     la_cd
        MVII    #BUF, R0
        MVO     R0, V_FDL
        MVII    #2, R0
        MVO     R0, V_FDH
        JSR     R5, fileread
        TSTR    R0
        BNEQ    la_err
        MVI     V_FN, R0
        INCR    R0
        MVO     R0, V_FN
        B       la_c
la_cd:  MVII    #1, R0          ; layout 1, the default map, unless the CRC is found
        MVO     R0, V_LAY
        MVII    #SD_CRCH, R1
        MVI@    R1, R0
        MVO     R0, V_T
        MVII    #SD_CRCL, R1
        MVI@    R1, R0
        MVO     R0, V_K
        MVII    #CRCTAB, R4
        MVII    #256, R2
la_s:   MVI@    R4, R0          ; entry: crc high, crc low, layout << 8 | flags, size
        MVO     R0, V_P
        MVI@    R4, R0
        MVO     R0, V_CI
        MVI@    R4, R0
        MVO     R0, V_OFF
        MVI@    R4, R0
        MVO     R0, V_CNT
        MVI     V_OFF, R0
        SWAP    R0
        ANDI    #$FF, R0
        BEQ     la_lay          ; layout 0: the end of the table
        MVI     V_P, R0
        MVI     V_T, R1
        CMPR    R1, R0
        BNEQ    la_nx
        MVI     V_CI, R0
        MVI     V_K, R1
        CMPR    R1, R0
        BNEQ    la_nx
        MVI     V_CNT, R0       ; the size in 256-word units must agree (0: any)
        ANDI    #$7FFF, R0
        BEQ     la_h
        MVI     V_NSEC, R1
        CMPR    R1, R0
        BNEQ    la_lay
la_h:   MVI     V_OFF, R0
        SWAP    R0
        ANDI    #$FF, R0
        MVO     R0, V_LAY
        B       la_lay
la_nx:  DECR    R2
        BNEQ    la_s
la_lay: MVI     V_LAY, R0
        CMPI    #32, R0         ; only 32 layouts are in the table
        BLT     la_l2
        MVII    #1, R0
        MVO     R0, V_LAY
la_l2:  SLL     R0, 2           ; its 32 page entries
        SLL     R0, 2
        SLL     R0, 1
        ADDI    #LAYTAB, R0
        MVO     R0, V_OFF
        CLRR    R0
        MVO     R0, V_MAPL
        MVO     R0, V_MAPH
        MVO     R0, V_P
        MVO     R0, V_T         ; pages loaded
        MVII    #2, R0          ; the pages' sectors are not added to the CRC any more
        MVO     R0, V_FMD
la_pg:  MVI     V_OFF, R0
        MVI     V_P, R1
        ADDR    R1, R0
        MOVR    R0, R1
        MVI@    R1, R0          ; the page's entry: kind << 14 | ... | image page
        MOVR    R0, R2
        ANDI    #$C000, R2
        CMPI    #$4000, R2
        BEQ     la_rom
        CMPI    #$C000, R2
        BNEQ    la_np           ; nothing here
        MOVR    R0, R3          ; 8-bit RAM: cells = 2048 >> bits 8:6 of the entry
        SLR     R3, 2
        SLR     R3, 2
        SLR     R3, 2
        ANDI    #7, R3
        SWAP    R3              ; << 8
        MVI     V_P, R1
        ADDR    R1, R3
        ADDI    #$8000, R3
        MVII    #SD_RAMC, R1
        MVO@    R3, R1
        B       la_np
la_rom: ANDI    #$1FF, R0
        SLL     R0, 2           ; the image page's first sector: page * 8
        SLL     R0, 1
        MVO     R0, V_PB
        MVI     V_NSEC, R1
        CMPR    R1, R0
        BGE     la_np           ; past the end of the file
        JSR     R5, setbit
        CLRR    R0
        MVO     R0, V_K
la_k:   MVI     V_PB, R0
        MVI     V_K, R1
        ADDR    R1, R0
        MVO     R0, V_FN
        MVI     V_NSEC, R1
        CMPR    R1, R0
        BGE     la_np
        MVI     V_P, R0         ; PSRAM $010000 + page * 2048 + k * 256
        SLL     R0, 2
        SLL     R0, 2
        SLL     R0, 2
        SLL     R0, 2
        SLL     R0, 2
        SLL     R0, 1
        MVI     V_K, R1
        SWAP    R1
        ADDR    R1, R0
        MVO     R0, V_FDL
        MVII    #1, R0
        MVO     R0, V_FDH
        JSR     R5, fileread
        TSTR    R0
        BNEQ    la_err
        MVI     V_T, R0
        INCR    R0
        MVO     R0, V_T
        MVI     V_K, R0
        INCR    R0
        MVO     R0, V_K
        CMPI    #8, R0
        BNEQ    la_k
la_np:  MVI     V_P, R0
        INCR    R0
        MVO     R0, V_P
        CMPI    #32, R0
        BNEQ    la_pg
        MVI     V_T, R0
        TSTR    R0
        BEQ     la_no
        MVII    #SD_MAPL, R1    ; the cartridge map, and go
        MVI     V_MAPL, R0
        MVO@    R0, R1
        MVII    #SD_MAPH, R1
        MVI     V_MAPH, R0
        MVO@    R0, R1
        CLRR    R0
        MVII    #SD_LAUN, R1
        MVO@    R0, R1
la_h2:  B       la_h2           ; the board reboots into the game
la_no:  MVII    #30, R0
        PULR    R7
la_err: ADDI    #10, R0
        PULR    R7

; setbit: bit V_P of the cartridge map V_MAPH:V_MAPL. Uses R0-R2.
setbit: MVI     V_P, R1
        MVII    #1, R0
        CMPI    #16, R1
        BGE     sb_h
sb_l:   TSTR    R1
        BEQ     sb_s
        SLL     R0, 1
        DECR    R1
        B       sb_l
sb_s:   MVI     V_MAPL, R2
        XORR    R0, R2
        MVO     R2, V_MAPL
        JR      R5
sb_h:   SUBI    #16, R1
sb_k:   TSTR    R1
        BEQ     sb_t
        SLL     R0, 1
        DECR    R1
        B       sb_k
sb_t:   MVI     V_MAPH, R2
        XORR    R0, R2
        MVO     R2, V_MAPH
        JR      R5

; fileread: sector V_FN of the file (first cluster V_SCH:V_SCL) to PSRAM V_FDH:V_FDL.
; V_FMD is the CRC mode (0 clear and add, 1 add, 2 not added). R0 = 0 or an error.
fileread: PSHR  R5
        MVI     V_FN, R0
        MVI     V_SPCL, R3
fr_s:   TSTR    R3
        BEQ     fr_d
        SLR     R0, 1
        DECR    R3
        B       fr_s
fr_d:   MVO     R0, V_CI        ; the cluster's index in the chain
        MVI     V_FOK, R1
        TSTR    R1
        BEQ     fr_r
        MVI     V_FCI, R1       ; the last one read is known: go on from it if it is not past
        CMPR    R1, R0
        BGE     fr_w
fr_r:   CLRR    R0
        MVO     R0, V_FCI
        MVII    #1, R0
        MVO     R0, V_FOK
        MVI     V_SCH, R0
        MVO     R0, V_FCH
        MVI     V_SCL, R0
        MVO     R0, V_FCL
fr_w:   MVI     V_CI, R0
        MVI     V_FCI, R1
        CMPR    R1, R0
        BEQ     fr_g
        MVI     V_FCH, R0
        MVO     R0, V_CLH
        MVI     V_FCL, R0
        MVO     R0, V_CLL
        JSR     R5, fatnext
        TSTR    R0
        BNEQ    fr_e
        MVI     V_CLH, R0
        MVO     R0, V_FCH
        MVI     V_CLL, R0
        MVO     R0, V_FCL
        MVI     V_FCI, R0
        INCR    R0
        MVO     R0, V_FCI
        B       fr_w
fr_g:   MVI     V_FCH, R0
        MVO     R0, V_CLH
        MVI     V_FCL, R0
        MVO     R0, V_CLL
        MVI     V_SPC, R0       ; the sector within the cluster
        DECR    R0
        MVI     V_FN, R1
        ANDR    R1, R0
        MVO     R0, V_SEC
        JSR     R5, cl2lba
        MVI     V_FDL, R0
        MVO     R0, V_DL
        MVI     V_FDH, R0
        MVO     R0, V_DH
        MVI     V_FMD, R0
        MVO     R0, V_NOCLR
        JSR     R5, sdread
        PULR    R7
fr_e:   MVII    #5, R0
        PULR    R7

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
        BNEQ    sd_x
        DECR    R3
        BNEQ    sc_w
sd_x:   PULR    R7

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

; rdbuf: sector V_ARGH:V_ARGL to the sector buffer, not added to the CRC.
rdbuf:  MVII    #BUF, R0
        MVO     R0, V_DL
        MVII    #2, R0
        MVO     R0, V_DH
        MVII    #2, R0
        MVO     R0, V_NOCLR
        ; falls into sdread

; sdread: sector V_ARGH:V_ARGL to PSRAM V_DH:V_DL. V_NOCLR: 0 the CRC is cleared and
; the block added, 1 added, 2 not added. Returns R0 = 0, or the step that failed:
; 1 CMD17, 2 no data token.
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
sr_d:   MVI     V_DL, R0        ; the block to PSRAM
        MVII    #SD_DMAL, R1
        MVO@    R0, R1
        MVI     V_DH, R0
        MVII    #SD_DMAH, R1
        MVO@    R0, R1
        MVI     V_NOCLR, R0
        TSTR    R0
        BNEQ    sr_nc
        MVII    #SD_CRCC, R1
        MVO@    R0, R1
sr_nc:  MVI     V_NOCLR, R0
        ANDI    #2, R0
        SLR     R0, 1           ; the DMA command: bit 0 = leave the CRC alone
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

s_title: STRING "INTELLIVISION SD"
        DECLE   0
s_wait: STRING  "READING THE CARD..."
        DECLE   0
s_nocard: STRING "NO CARD OR NOT FAT32 "
        DECLE   0
s_lerr: STRING  "LOAD ERROR "
        DECLE   0
s_hint: STRING  "I=OPEN"
        DECLE   0
s_empty: STRING "NO FOLDERS OR GAMES"
        DECLE   0

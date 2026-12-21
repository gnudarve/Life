; ================================================================
;
; Conway's Game of Life for the Exidy Sorcerer - ROM PAC version
;
; MIT License
;
; Copyright (c) 2026 Buck McGibbony
;
; Permission is hereby granted, free of charge, to any person obtaining a copy
; of this software and associated documentation files (the "Software"), to deal
; in the Software without restriction, including without limitation the rights
; to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
; copies of the Software, and to permit persons to whom the Software is
; furnished to do so, subject to the following conditions:
;
; The above copyright notice and this permission notice shall be included in all
; copies or substantial portions of the Software.
;
; THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
; IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
; FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
; AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
; LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
; OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
; SOFTWARE.
;
; ================================================================

        .format  "BIN"
        .setting "OutputSaveIndividualSegments", true


; Monitor Entry Points
MONITOR_QUICKCK     .equ $E015
MONITOR_KEYBRD      .equ $E018
MONITOR_VIDEO       .equ $E01B
MONITOR_SENDLINE    .equ $E1BA
MONITOR_CRLF        .equ $E205
MONITOR_HEXOUT_DE   .equ $E1E8
MONITOR_HEXOUT_A    .equ $E1ED
MONITOR_SENDBLANKS  .equ $E2D2
MONITOR_WARM        .equ $E003

;Top of Sorcerer screen RAM 
SCREEN_BASE         .equ $F080

;Sorcerer's screen is 64x30 but I want a 1 row margin at top and bottom
WIDTH               .equ 64             ; Horizontal wrapping is done with just add/subtract, no border
HEIGHT              .equ 30 - 2         ; We have a top and bottom margin so subtract 2

GENSBEFORERNDRESET  .equ 1333           ;Num gens before we start random reset check, must be less than 65536
RNDRESETTHRESH      .equ 1              ;Threshold for 0-255 random number to trigger reset

; Board memory layout (column-sum version)
;   Each board row lives in its own 256-byte RAM page, so the rows above and
;   below a cell are just H-1 and H+1 with the same L.  Both boards share the
;   same pages: one uses L=$00..$3F, the other L=$80..$BF ("halves").
;   Page BOARD_PAGE is a ghost copy of the last row and the page after the last
;   row is a ghost copy of row 0, refreshed once per generation, so the
;   vertical wrap needs no special-case code.  The horizontal wrap is handled
;   once per row.
;   Uses RAM $1000-$2DFF (30 pages).
BOARD_PAGE          .equ $10
ROW0_PAGE           .equ BOARD_PAGE + 1
GHOST_BOT_PAGE      .equ BOARD_PAGE + HEIGHT + 1
LIVE_CHAR           .equ 132
DEAD_CHAR           .equ 32
CELLS_PER_PASS      .equ (WIDTH - 1) / 3    ; inner loop does 3 cells per pass; WIDTH-1 must divide by 3

        .segment "CODE"
        .org $C000

ColdStart:
                LD      HL, LFSRSeedInit    ; default seed: ROM -> RAM
                LD      DE, LFSRSeed
                LD      BC, SEED_LEN
                LDIR
                
                CALL    CLEAR_SCREEN
                CALL    SplashText
                CALL    SeedEntry

WarmStart:
                CALL    CLEAR_SCREEN
                CALL    InitBoard

                LD      HL, 0               ; Clear Generation counter
                LD      (nGeneration), HL

mainLoop:
                CALL    MONITOR_QUICKCK     ; Check For Break Char
                JR      Z, mainLoop_cont    ;  no key
                CP      $1B                 ;  RUN/STOP?
                JP      Z, WarmStart
                CP      $03                 ;  CTRL-C?
                JP      Z, exit_program

mainLoop_cont:
                CALL    evolve              ; next generation, drawn as it is computed; HL = generation

                ;Random restart processing, if gens < GENSBEFORERNDRESET no random
                LD      DE, GENSBEFORERNDRESET
                OR      A                   ; clear carry
                SBC     HL, DE              ; compare HL vs DE
                JP      C, mainLoop         ; HL < GENSBEFORERNDRESET -> no reset check
                CALL    RandLFSR            ; Random (but rare) reset
                CP      RNDRESETTHRESH
                JP      C, WarmStart
                JP      mainLoop

exit_program:
                CALL    $E1A2               ; IY = monitor workarea
                JP      MONITOR_WARM

;***** Routines *****

; ================================================================
; InitBoard - seed board with random cells and draw them on screen
;             each cell has 25% chance of being alive
initBoard:
                XOR     A                   ; generation 0 lives in half $00
                LD      (srcHalf), A
                EXX
                LD      HL, (LFSRSeed)      ; DE'HL' = generator state for the whole fill
                LD      DE, (LFSRSeed+2)
                EXX
                LD      H, ROW0_PAGE
                LD      DE, SCREEN_BASE + WIDTH ; skip the top margin row
                LD      C, HEIGHT
initBoardRow:
                LD      L, 0
                LD      B, WIDTH
initBoardCell:
                EXX                         ; RandLFSR inlined: 155 T per cell instead of 477
                ; x ^= x << 8                       (DEHL = state, D = high byte)
                LD      A, D
                XOR     E
                LD      D, A
                LD      A, E
                XOR     H
                LD      E, A
                LD      A, H
                XOR     L
                LD      H, A
                ; x ^= x >> 9
                LD      A, E
                RRA
                LD      A, H
                RRA
                XOR     L
                LD      L, A
                LD      A, D
                RRA
                LD      A, E
                RRA
                XOR     H
                LD      H, A
                LD      A, D                ; carry is 0 here (cleared by XOR)
                RRA
                XOR     E
                LD      E, A
                ; x ^= x << 23
                LD      A, L
                RRCA
                AND     $80
                XOR     E
                LD      E, A
                LD      A, H
                RRA
                LD      A, L
                RRA
                XOR     D
                LD      D, A                ; A = D = random byte
                EXX
                CP      256 / 4             ; 25% chance cell is alive
                JR      NC, cellDead
                LD      (HL), 1             ; cell alive
                LD      A, LIVE_CHAR
                JR      cellPut
cellDead:
                LD      (HL), 0             ; cell dead
                LD      A, DEAD_CHAR
cellPut:
                LD      (DE), A             ; draw it
                INC     DE                  ; next screen cell
                INC     L                   ; next board cell
                DJNZ    initBoardCell       ; Complete the row
                INC     H                   ; next row page
                DEC     C
                JR      NZ, initBoardRow    ; Complete the board
                EXX
                LD      (LFSRSeed), HL      ; keep the advanced state, so each restart
                LD      (LFSRSeed+2), DE    ;  gets a new board
                EXX
                RET

; ================================================================
; evolve - compute the next generation with running column sums,
;          writing the new board AND the screen in the same pass.
;
; For each cell the 3x3 total (including the cell itself) is
;   colsum(x-1) + colsum(x) + colsum(x+1),  colsum = up + here + down.
; Each column sum is computed once and used by three cells, so a cell costs
; 3 memory reads instead of 8 indexed reads.  The last three column sums are
; kept in C, D and E; the loop is unrolled 3 times so the newest sum simply
; overwrites the oldest register and no register shuffling is needed.
;
; Rule with total T (self included):  T=3 -> alive, T=4 -> unchanged,
; anything else -> dead.  T<3 (the common case) is the fall-through path.
;
; Main registers: H = row page, L = source column + 1, B = loop count,
;                 C/D/E = column sums
; Alternate set (EXX): HL' = dest cell, DE' = screen address,
;                      B' = 0, C' = DEAD_CHAR
;
; Returns HL = new generation number.  Uses all registers including the
; alternate set; IX and IY are not touched.
; ================================================================

evolve:
                ;--- refresh the ghost rows of the source half
                LD      A, (srcHalf)
                LD      L, A
                LD      E, A
                LD      H, BOARD_PAGE + HEIGHT  ; last row ...
                LD      D, BOARD_PAGE           ; ... to the ghost row above row 0
                LD      BC, WIDTH
                LDIR
                LD      L, A
                LD      E, A
                LD      H, ROW0_PAGE            ; row 0 ...
                LD      D, GHOST_BOT_PAGE       ; ... to the ghost row below the last row
                LD      BC, WIDTH
                LDIR

                ;--- alternate set: destination board and screen pointers
                XOR     $80                     ; A = destination half
                EXX
                LD      H, ROW0_PAGE
                LD      L, A
                LD      DE, SCREEN_BASE + WIDTH ; skip the top margin row
                LD      BC, DEAD_CHAR           ; B' = 0, C' = DEAD_CHAR
                EXX

                LD      H, ROW0_PAGE
                XOR     $80                     ; back to source half
                LD      L, A

evolveRow:
                ;--- preload column sums for x-1 (wraps to column 63) and x = 0
                LD      A, L
                OR      WIDTH - 1               ; column 63 of this half
                LD      L, A
                LD      A, (HL)                 ; here
                DEC     H
                ADD     A, (HL)                 ; up
                INC     H
                INC     H
                ADD     A, (HL)                 ; down
                DEC     H
                LD      D, A                    ; D = colsum(-1)

                LD      A, L
                AND     $80                     ; column 0
                LD      L, A
                LD      A, (HL)
                DEC     H
                ADD     A, (HL)
                INC     H
                INC     H
                ADD     A, (HL)
                DEC     H
                LD      E, A                    ; E = colsum(0)

                INC     L                       ; first read is column 1
                LD      B, CELLS_PER_PASS       ; 21 passes x 3 cells = columns 0..62

;--- cell copy A: new column sum -> C
cellA:
                LD      A, (HL)
                DEC     H
                ADD     A, (HL)
                INC     H
                INC     H
                ADD     A, (HL)
                DEC     H
                LD      C, A
                ADD     A, D
                ADD     A, E                    ; A = 3x3 total
                CP      3
                JP      NC, cellA_ge3
cellA_dead:
                EXX
                LD      (HL), B                 ; B' = 0
                LD      A, C                    ; C' = DEAD_CHAR
cellA_put:
                LD      (DE), A                 ; screen
                INC     L                       ; next dest cell
                INC     E                       ; next screen cell (never carries mid-row)
                EXX
                INC     L                       ; next source column

;--- cell copy B: new column sum -> D
cellB:
                LD      A, (HL)
                DEC     H
                ADD     A, (HL)
                INC     H
                INC     H
                ADD     A, (HL)
                DEC     H
                LD      D, A
                ADD     A, C
                ADD     A, E
                CP      3
                JP      NC, cellB_ge3
cellB_dead:
                EXX
                LD      (HL), B
                LD      A, C
cellB_put:
                LD      (DE), A
                INC     L
                INC     E
                EXX
                INC     L

;--- cell copy C: new column sum -> E
cellC:
                LD      A, (HL)
                DEC     H
                ADD     A, (HL)
                INC     H
                INC     H
                ADD     A, (HL)
                DEC     H
                LD      E, A
                ADD     A, C
                ADD     A, D
                CP      3
                JP      NC, cellC_ge3
cellC_dead:
                EXX
                LD      (HL), B
                LD      A, C
cellC_put:
                LD      (DE), A
                INC     L
                INC     E
                EXX
                INC     L

                DJNZ    cellA

;--- last cell of the row (column 63): its right neighbor is column 0
                LD      A, L
                AND     $80
                LD      L, A                    ; column 0
                LD      A, (HL)
                DEC     H
                ADD     A, (HL)
                INC     H
                INC     H
                ADD     A, (HL)
                DEC     H
                ADD     A, D                    ; D = colsum(62), E = colsum(63)
                ADD     A, E
                CP      3
                JP      NC, cellT_ge3
cellT_dead:
                EXX
                LD      (HL), B
                LD      A, C
cellT_put:
                LD      (DE), A
                INC     DE                      ; may carry into D at end of row
                LD      A, L
                AND     $80
                LD      L, A                    ; dest back to column 0 ...
                INC     H                       ; ... of the next row
                EXX

                INC     H                       ; next source row
                LD      A, H
                CP      ROW0_PAGE + HEIGHT
                JP      NZ, evolveRow           ; (evolveRow accepts any L in the half)

                ;--- swap boards and count the generation
                LD      A, (srcHalf)
                XOR     $80
                LD      (srcHalf), A
                LD      HL, (nGeneration)
                INC     HL
                LD      (nGeneration), HL
                RET

;--- slow paths (total >= 3), kept out of line so the common dead path falls through
cellA_ge3:
                JR      Z, cellA_live           ; total 3: alive
                CP      4
                JP      NZ, cellA_dead          ; total 5..9: dead
                DEC     L                       ; total 4: keep own state
                LD      A, (HL)
                INC     L
                OR      A
                JP      Z, cellA_dead
cellA_live:
                EXX
                LD      (HL), 1
                LD      A, LIVE_CHAR
                JP      cellA_put

cellB_ge3:
                JR      Z, cellB_live
                CP      4
                JP      NZ, cellB_dead
                DEC     L
                LD      A, (HL)
                INC     L
                OR      A
                JP      Z, cellB_dead
cellB_live:
                EXX
                LD      (HL), 1
                LD      A, LIVE_CHAR
                JP      cellB_put

cellC_ge3:
                JR      Z, cellC_live
                CP      4
                JP      NZ, cellC_dead
                DEC     L
                LD      A, (HL)
                INC     L
                OR      A
                JP      Z, cellC_dead
cellC_live:
                EXX
                LD      (HL), 1
                LD      A, LIVE_CHAR
                JP      cellC_put

cellT_ge3:
                JR      Z, cellT_live
                CP      4
                JP      NZ, cellT_dead
                LD      A, L                    ; self is column 63
                OR      WIDTH - 1
                LD      L, A
                LD      A, (HL)
                OR      A
                JP      Z, cellT_dead
cellT_live:
                EXX
                LD      (HL), 1
                LD      A, LIVE_CHAR
                JP      cellT_put


; printBoard - draw the current source board (used once after a new board)
printBoard:
                LD      DE, SCREEN_BASE + WIDTH ; skip the top margin row
                LD      H, ROW0_PAGE
                LD      C, HEIGHT
printRow:
                LD      A, (srcHalf)
                LD      L, A
                LD      B, WIDTH
printCell:
                LD      A, (HL)
                OR      A
                LD      A, DEAD_CHAR            ; LD does not change flags
                JR      Z, printPut
                LD      A, LIVE_CHAR
printPut:
                LD      (DE), A
                INC     DE
                INC     L
                DJNZ    printCell
                INC     H
                DEC     C
                JR      NZ, printRow
                RET

CLEAR_SCREEN:
                LD      HL, SCREEN_BASE
                LD      DE, SCREEN_BASE + 1
                LD      BC, (64 * 30) - 1
                LD      (HL), ' '
                LDIR
                RET
          
                
; RandLFSR - 32-bit xorshift (shifts 8,9,23), period 2^32-1
;
; LFSRSeed needs 4 bytes and must not be all zero (SeedEntry guarantees that).
; Returns A = random byte.  Preserves BC, DE, HL.  Flags trashed.
; 288 T-states including the CALL (the old 64-bit LFSR took 477); core is 147 T.
; initBoard has its own inlined copy of the core that keeps the state in DE'HL'.
;
RandLFSR:
                PUSH    HL                  ; 11
                PUSH    DE                  ; 11
                LD      HL, (LFSRSeed)      ; 16
                LD      DE, (LFSRSeed+2)    ; 20
                ; x ^= x << 8                       (DEHL = state, D = high byte)
                LD      A, D
                XOR     E
                LD      D, A
                LD      A, E
                XOR     H
                LD      E, A
                LD      A, H
                XOR     L
                LD      H, A
                ; x ^= x >> 9
                LD      A, E
                RRA
                LD      A, H
                RRA
                XOR     L
                LD      L, A
                LD      A, D
                RRA
                LD      A, E
                RRA
                XOR     H
                LD      H, A
                LD      A, D                ; carry is 0 here (cleared by XOR)
                RRA
                XOR     E
                LD      E, A
                ; x ^= x << 23
                LD      A, L
                RRCA
                AND     $80
                XOR     E
                LD      E, A
                LD      A, H
                RRA
                LD      A, L
                RRA
                XOR     D
                LD      D, A                ; A = D = random byte
                LD      (LFSRSeed), HL      ; 16
                LD      (LFSRSeed+2), DE    ; 20
                POP     DE                  ; 10
                POP     HL                  ; 10
                RET                         ; 10

; ================================================================
; SeedEntry - let the user pick the LFSR seed by "stopping the clock"
;
; Screen is blanked.  The 4 seed bytes are shown as "XX XX XX XX"
; centered on the screen.  Every byte at or after the cursor spins (increments)
; as fast as the loop can go.  A "VV" cursor blinks 2x per second above the
; current byte.  SPACE freezes that byte and moves the cursor right.  After
; the 4th byte is frozen the result is copied to LFSRSeed and we return.
;
; Auto-start: if no key is pressed for AUTOSTART_SECS, the bytes stop where
; they are and the simulation starts, so an unattended machine always ends
; up running Life.  Any key press restarts the countdown.
;
; Uses: AF, BC, DE, HL.  IX/IY are not touched (the monitor sees its own IY).
; ================================================================

; SeedEntry consts
SEED_LEN        .equ 4
SEED_TXTLEN     .equ SEED_LEN * 3 - 1                   ; "XX " x 4 minus last space = 11
SEED_COL        .equ (WIDTH - SEED_TXTLEN) / 2          ; = 26
SEED_ROW        .equ 15                                 ; rows 14/15 are the middle of 0..29
SEED_HEXADDR    .equ SCREEN_BASE + SEED_ROW * WIDTH + SEED_COL
SEED_CURADDR    .equ SEED_HEXADDR - WIDTH               ; cursor row is just above
CURSOR_CHAR     .equ $56
BLINK_LOOPS     .equ 120    ; loop passes per cursor toggle (4 toggles/s = 2 blinks/s), tune it
KEY_DEBOUNCE    .equ 5      ; key-free passes required before RUN/STOP is accepted again
DIGIT_DELAY     .equ 25     ; 1..255, x16 T-states of pause after each hex character
SEED_BYTE_T     .equ 1062   ; T-states seedByte takes per byte with DIGIT_DELAY = 25 (hand count)
SEED_PAD        .equ (8 - SEED_LEN) * SEED_BYTE_T / 26  ; seedPad loops: makes a pass as long as the old 8-byte pass
AUTOSTART_SECS  .equ 30     ; seconds without a key press before the simulation starts by itself
AUTOSTART_LOOPS .equ BLINK_LOOPS * 2 * AUTOSTART_SECS  ; seedLoop passes (2 blink toggles/s); must stay below 65536

SeedEntry:
                ; Work on a copy that starts from the current seed
                LD      HL, LFSRSeed
                LD      DE, seedWork
                LD      BC, SEED_LEN
                LDIR

                XOR     A
                LD      (seedIdx), A        ; cursor on byte 0
                LD      (keyHeld), A        ; no key held yet
                LD      HL, BLINK_LOOPS
                LD      (blinkCount), HL
                LD      HL, AUTOSTART_LOOPS ; start the auto-start countdown
                LD      (idleCount), HL
                LD      A, CURSOR_CHAR
                LD      (cursorChar), A
                CALL    drawCursor

seedLoop:
                ;--- Spin and display all SEED_LEN bytes.
                ;    Locked bytes are redrawn but not incremented, so every pass takes
                ;    (nearly) the same time and the blink rate stays constant.
                LD      HL, seedWork
                LD      DE, SEED_HEXADDR
                LD      A, (seedIdx)
                LD      C, A                ; C = first byte that is still spinning
                LD      B, 0                ; B = byte index
seedByte:
                LD      A, B
                CP      C
                JR      C, seedLocked       ; index < cursor: frozen
                INC     (HL)                ; spin
seedLocked:
                LD      A, (HL)
                CALL    putHex              ; 2 chars at (DE), DE += 2
                INC     DE                  ; skip separator space
                INC     HL
                INC     B
                LD      A, B
                CP      SEED_LEN
                JR      NZ, seedByte

                ;--- Pad the pass to the length it had with 8 seed bytes, so that
                ;    BLINK_LOOPS, KEY_DEBOUNCE and AUTOSTART_SECS keep their tuning.
                LD      BC, SEED_PAD + 1    ; 10
seedPad:        DEC     BC                  ; 6
                LD      A, B                ; 4
                OR      C                   ; 4
                JR      NZ, seedPad         ; 12  (26 T per loop)

                ;--- Cursor blink
                LD      HL, (blinkCount)
                DEC     HL
                LD      A, H
                OR      L
                JR      NZ, seedNoBlink
                LD      A, (cursorChar)     ; toggle 'V' <-> ' '
                CP      ' '
                LD      A, CURSOR_CHAR
                JR      Z, seedSetCur
                LD      A, ' '
seedSetCur:     LD      (cursorChar), A
                CALL    drawCursor
                LD      HL, BLINK_LOOPS
seedNoBlink:
                LD      (blinkCount), HL

                ;--- Auto-start countdown (reset by any key below)
                LD      HL, (idleCount)
                DEC     HL
                LD      (idleCount), HL
                LD      A, H
                OR      L
                JP      Z, seedDone         ; nobody at the keyboard: start with the bytes as they are

                ;--- Keyboard, with debounce/hold detection
                ;    keyHeld > 0 means a key was seen recently; RUN/STOP only counts
                ;    once the keyboard has been quiet for KEY_DEBOUNCE passes.
                ;    Works whether QUICKCK reports a held key once or repeatedly.
                CALL    MONITOR_QUICKCK
                JR      Z, seedNoKey        ; no key: count down the hold timer
                LD      B, A                ; save key
                LD      HL, AUTOSTART_LOOPS ; someone is here: restart the auto-start countdown
                LD      (idleCount), HL
                LD      A, (keyHeld)
                OR      A
                LD      A, KEY_DEBOUNCE
                LD      (keyHeld), A        ; any key (re)arms the hold
                JR      NZ, seedLoop        ; still held / bouncing: ignore
                LD      A, B
                CP      $1B                 ; RUN/STOP?
                JR      NZ, seedLoop        ; only RUN/STOP does anything
                JR      seedAdvance

seedNoKey:
                LD      A, (keyHeld)
                OR      A
                JR      Z, seedLoop
                DEC     A
                LD      (keyHeld), A
                JR      seedLoop

seedAdvance:
                LD      A, ' '              ; erase cursor at old position
                LD      (cursorChar), A
                CALL    drawCursor

                LD      A, (seedIdx)
                INC     A
                LD      (seedIdx), A
                CP      SEED_LEN
                JR      Z, seedDone

                LD      A, CURSOR_CHAR      ; show new cursor right away
                LD      (cursorChar), A
                CALL    drawCursor
                LD      HL, BLINK_LOOPS     ; restart blink phase
                LD      (blinkCount), HL
                JP      seedLoop

seedDone:
                ; An all-zero xorshift state never changes (RandLFSR would return 0
                ; forever, making every cell alive).  Keep the old seed in that case.
                LD      HL, seedWork
                LD      B, SEED_LEN
                XOR     A
seedZeroChk:    OR      (HL)
                INC     HL
                DJNZ    seedZeroChk
                JR      Z, seedExit

                LD      HL, seedWork        ; write the new seed back
                LD      DE, LFSRSeed
                LD      BC, SEED_LEN
                LDIR
seedExit:
                CALL    CLEAR_SCREEN
                RET


; drawCursor - write (cursorChar) twice above byte (seedIdx)
drawCursor:
                LD      A, (seedIdx)
                LD      E, A
                ADD     A, A
                ADD     A, E                ; A = idx * 3
                LD      E, A
                LD      D, 0
                LD      HL, SEED_CURADDR
                ADD     HL, DE
                LD      A, (cursorChar)
                LD      (HL), A
                INC     HL
                LD      (HL), A
                RET


; putHex - write A as two ASCII hex digits at (DE), DE += 2
;          preserves BC, HL
putHex:
                PUSH    AF
                RRCA
                RRCA
                RRCA
                RRCA
                CALL    putNibble           ; high nibble
                POP     AF                  ; fall through for low nibble
putNibble:
                AND     $0F
                ADD     A, $90
                DAA
                ADC     A, $40
                DAA
                LD      (DE), A

                LD      A, DIGIT_DELAY      ; pause after each character write
putNibDelay:    DEC     A                   ; 16 T per count
                JR      NZ, putNibDelay

                INC     DE
                RET

; ================================================================
; SplashText - print the title/instruction screen
;
; Does not clear the screen; call CLEAR_SCREEN first.
; Uses: AF, B, DE, HL
; ================================================================

SplashText:
                LD      HL, splashData
splashLine:
                LD      A, (HL)             ; row number, or $FF = end
                CP      $FF
                RET     Z
                INC     HL

                LD      D, A                ; DE = row * 256 ...
                LD      E, 0
                SRL     D                   ; ... / 4 = row * 64
                RR      E
                SRL     D
                RR      E

                PUSH    HL                  ; measure string length into B
                LD      B, 0
splashLen:      LD      A, (HL)
                OR      A
                JR      Z, splashLenDone
                INC     B
                INC     HL
                JR      splashLen
splashLenDone:  POP     HL

                LD      A, WIDTH            ; column = (64 - len) / 2
                SUB     B
                SRL     A
                ADD     A, E                ; DE += column
                LD      E, A
                LD      A, D
                ADC     A, 0
                LD      D, A

                PUSH    HL                  ; DE += SCREEN_BASE
                LD      HL, SCREEN_BASE
                ADD     HL, DE
                EX      DE, HL
                POP     HL

splashCopy:     LD      A, (HL)             ; copy text to screen
                INC     HL
                OR      A
                JR      Z, splashLine       ; HL now points at next row byte
                LD      (DE), A
                INC     DE
                JR      splashCopy


; ---------------------------------------------------------------------------
; ---- constants

LFSRSeedInit:
                .byte   $2B,$C3,$84,$C2
                
; SplashData - splash screen content

; Each line in splashData is:  row byte, then the text, then a 0 terminator.
; The row is 0-based (0..29).  Each line is centered horizontally at run time.
; The table ends with a row byte of $FF.
; Lines must be 64 characters or less.

splashData:
                .byte   3
                .text   "Conway's Game Of Life"
                .byte   0
                .byte   5
                .text   "Written By Buck McGibbony"
                .byte   0
                .byte   7
                .text   "Additional coding by Claude AI"
                .byte   0
                .byte   10
                .text   "Please enter the LFSR seed,"
                .byte   0
                .byte   12
                .text   "to advance to next digit press RUN/STOP"
                .byte   0
                .byte   18
                .text   "Simulation will start after the 4th byte is set"
                .byte   0
                .byte   19
                .text   "(or by itself after 30 seconds)"
                .byte   0
                .byte   22
                .text   "To restart the simulation press RUN/STOP"
                .byte   0
                .byte   24
                .text   "Press CTRL-C to exit"
                .byte   0
                .byte   $FF                 ; end of table


; Entry vectors at the top of the cartridge
        .segment "VECTORS"
        .org $D800
vectorTop:       .byte       0        

        .org $DFFA
                JP      WarmStart           ; WARM start
                JP      ColdStart           ; COLD start
                
; ---------------------------------------------------------------------------

        .segment "DATA"
        .org $0100


; SeedEntry vars
; ---------------------------------------------------------------------------
LFSRSeed:           .storage    SEED_LEN
seedWork:           .storage    SEED_LEN
seedIdx:            .byte       0
cursorChar:         .byte       0
blinkCount:         .word       0
keyHeld:            .byte       0
idleCount:          .word       0           ; auto-start countdown, in seedLoop passes

; Main program vars
; ---------------------------------------------------------------------------
savedIY             .word       0
nGeneration         .word       0
srcHalf             .byte       0           ; $00 or $80: which half holds the current board
; (the boards themselves live in pages BOARD_PAGE.. , see the layout notes above)

.end

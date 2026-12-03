; ================================================================
;
; Conway's Game of Life for the Exidy Sorcerer 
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


        .segment "CODE"
;       .org $0100
;ROMPAC Code
        .org $C000

Start:
;                PUSH    IY                  ;Preserve IY for Sorcerfer Monitor integrity (it crashes on exit if we don't)


                LD      HL, LFSRSeedInit    ; default seed: ROM -> RAM
                LD      DE, LFSRSeed
                LD      BC, 8
                LDIR
                
                CALL    CLEAR_SCREEN
                CALL    SplashText
                CALL    SeedEntry
                CALL    CLEAR_SCREEN

initBoard:
                LD      HL, board1
                LD      B, HEIGHT
initBoardRow:
                PUSH    BC                  ; Save height for later
                LD      B, WIDTH
initBoardCell:
                CALL    RandLFSR
                CP      256 / 4             ; 25% chance cell is alive
                LD      (HL), 0
                JP      NC, cellDead
                LD      (HL), 1             ; cell alive
cellDead:       INC     HL
                DJNZ    initBoardCell       ; Complete the row
                POP     BC                  ; Retrieve row counter
                DJNZ    initBoardRow        ; Complete the board

                LD      HL, 0               ; Clear Generation counter
                LD      (nGeneration), HL


mainLoop:
                LD      HL, board1          ; Print board1
                CALL    printBoard

                CALL    MONITOR_QUICKCK     ; Check For Break Char
                JR	Z, mainLoop_cont1   ;  no key
                CP      $1B                 ;  RUN/STOP?
                JR      Z, initBoard
                CP      $03                 ; CTRL-C?
                JR      Z, exit_program                   

mainLoop_cont1:
                LD      IX, board1          ; Board 1 is the old board  
                LD      HL, board2          ; Board 2 is the new board
                CALL    evolve              ; evolve into board 2

                ;Random restart processing, if gens < GENSBEFORERNDRESET no random
                LD      DE, GENSBEFORERNDRESET  ;HL has current gen after evolve
                OR      A                   ; clear carry
                SBC     HL, DE              ; compare HL vs DE
                JP      C, mainLoop_cont1a  ; HL < GENSBEFORERNDRESET → jump
                CALL    RandLFSR            ; Random (but rare) reset
                CP      RNDRESETTHRESH
                JP      C, initBoard
mainLoop_cont1a:
                LD      HL, board2          ;Print board2
                CALL    printBoard

                CALL    MONITOR_QUICKCK     ; Check For Break Char
		JR	Z, mainLoop_cont2   ;  no key
                CP      $1B                 ;  RUN/STOP?
                JR      Z, initBoard
                CP      $03                 ;  CTRL-C?
                JR      Z, exit_program

mainLoop_cont2:
                LD      IX, board2          ; Board 2 is the old board
                LD      HL, board1          ; Board 1 is the new board
                CALL    evolve              ; evolve into board 1

                ;Random restart processing, if gens < GENSBEFORERNDRESET no random
                LD      DE, GENSBEFORERNDRESET  ;HL has current gen after evolve
                OR      A                   ; clear carry
                SBC     HL, DE              ; compare HL vs DE
                JP      C, mainLoop_cont2a  ; HL < GENSBEFORERNDRESET → jump
                CALL    RandLFSR            ; Random (but rare) reset
                CP      RNDRESETTHRESH
                JP      C, initBoard

mainLoop_cont2a:
                JP      mainLoop

;exit_program:
;                POP    IY                   ; Pop IY for Monitor integrity
;                RET
;ROMPAC Code
exit_program:
                CALL    $E1A2               ; IY = monitor workarea
                JP      MONITOR_WARM

;***** Routines *****


;Evolve
; IX = src board
; HL = dest board

evolve:
;-------------------------------------------------------------------------------
; Special first row uses calcCell_Top,calcCell_Top_Left,calcCell_Top_Right

                ; Store a copy of first row location to be used later when we eval the bottom row
                PUSH    IX 

                ; Let IY = bottom row
                PUSH    IX
                POP     IY
                LD      DE, WIDTH * (HEIGHT - 1)   ; get us to bottom row
                ADD     IY, DE

                CALL    calcCell_Top_Left      ;Calculate a left column cell (does l/r reflection)
                INC     HL
                INC     IX
                INC     IY

                LD      B, WIDTH - 2           ;Inner part only
evolveCell_Top:
                CALL    calcCell_Top           ;Calculate an inner cell
                INC     HL
                INC     IX
                INC     IY
                DJNZ    evolveCell_Top         ;Complete inner cells

                CALL    calcCell_Top_Right     ;Calculate a right column cell (does r/l reflection)
                INC     HL
                INC     IX
                ;INC     IY

;-------------------------------------------------------------------------------
; Normal rows

                LD      B,  HEIGHT - 2         ; remove top and botom rows since we roll those out above and below
evolveRow:
                PUSH    BC                     ;Save current height for later   

                CALL    calcCell_Left          ;Calculate a left column cell (does l/r reflection)
                INC     HL
                INC     IX

                LD      B, WIDTH - 2           ;Inner part only
evolveCell:
                CALL    calcCell               ;Calculate an inner cell
                INC     HL
                INC     IX
                DJNZ    evolveCell             ;Complete inner cells

                CALL    calcCell_Right         ;Calculate a right column cell (does r/l reflection)
                INC     HL
                INC     IX

                POP     BC                     ;Retrieve height
                DJNZ    evolveRow              ;Complete the board

;-------------------------------------------------------------------------------
; Special last row

                ; Let IY = top row
                POP     IY      ; we pushed that at the beginning of the routine

                CALL    calcCell_Bottom_Left   ;Calculate a left column cell (does l/r reflection)
                INC     HL
                INC     IX
                INC     IY

                LD      B, WIDTH - 2           ;Inner part only
evolveCell_Bottom:
                CALL    calcCell_Bottom        ;Calculate an inner cell
                INC     HL
                INC     IX
                INC     IY
                DJNZ    evolveCell_Bottom      ;Complete inner cells

                CALL    calcCell_Bottom_Right  ;Calculate a right column cell (does r/l reflection)

                ;Increment generation
                LD      HL, (nGeneration)      
                INC     HL
                LD      (nGeneration), HL

                RET


; Board
; R 2 3  IY
; R x 5
; R 7 8
calcCell_Top_Left:
                XOR     A
                ADD     A, (IY + (WIDTH - 1))           ;Pos 1
                ADD     A, (IY + 0)                     ;Pos 2
                ADD     A, (IY + 1)                     ;Pos 3
                ADD     A, (IX + (WIDTH - 1))           ;Pos 4
                ADD     A, (IX + 1)                     ;Pos 5
                ADD     A, (IX + (WIDTH + WIDTH - 1))   ;Pos 6
                ADD     A, (IX +  WIDTH)                ;Pos 7
                ADD     A, (IX + (WIDTH + 1 ))          ;Pos 8
                JP      evalCell

; Board
; 1 2 L  IY
; 4 x L
; 6 7 L
calcCell_Top_Right:
                XOR     A
                ADD     A, (IY - 1)                     ;Pos 1
                ADD     A, (IY + 0)                     ;Pos 2
                ADD     A, (IY - (WIDTH - 1))           ;Pos 3
                ADD     A, (IX - 1)                     ;Pos 4
                ADD     A, (IX - (WIDTH - 1))           ;Pos 5
                ADD     A, (IX + (WIDTH - 1))           ;Pos 6
                ADD     A, (IX +  WIDTH)                ;Pos 7
                ADD     A, (IX + 1)                     ;Pos 8
                JP      evalCell

; Board
; 1 2 3  IY
; 4 x 5
; 6 7 8  
calcCell_Top:       
                XOR     A
                ADD     A, (IY - 1)                     ;Pos 1
                ADD     A, (IY + 0)                     ;Pos 2
                ADD     A, (IY + 1)                     ;Pos 3
                ADD     A, (IX - 1)                     ;Pos 4
                ADD     A, (IX + 1)                     ;Pos 5
                ADD     A, (IX + (WIDTH - 1))           ;Pos 6
                ADD     A, (IX +  WIDTH)                ;Pos 7
                ADD     A, (IX + (WIDTH + 1))           ;Pos 8
                JP      evalCell

;-------------------------------------------------------------------------------

; Board
; R 2 3
; R x 5
; R 7 8  IY  
calcCell_Bottom_Left:
                XOR     A
                ADD     A, (IX - 1)                     ;Pos 1
                ADD     A, (IX -  WIDTH)                ;Pos 2
                ADD     A, (IX - (WIDTH - 1))           ;Pos 3
                ADD     A, (IX + (WIDTH - 1))           ;Pos 4
                ADD     A, (IX + 1)                     ;Pos 5
                ADD     A, (IY + (WIDTH - 1))           ;Pos 6
                ADD     A, (IY + 0)                     ;Pos 7
                ADD     A, (IY + 1)                     ;Pos 8
                JP      evalCell

; Board
; 1 2 L
; 4 x L
; 6 7 L  IY
calcCell_Bottom_Right:
                XOR     A
                ADD     A, (IX - (WIDTH + 1))           ;Pos 1
                ADD     A, (IX -  WIDTH)                ;Pos 2
                ADD     A, (IX - (WIDTH + WIDTH - 1))   ;Pos 3
                ADD     A, (IX - 1)                     ;Pos 4
                ADD     A, (IX - (WIDTH - 1))           ;Pos 5
                ADD     A, (IY - 1)                     ;Pos 6
                ADD     A, (IY + 0)                     ;Pos 7
                ADD     A, (IY - (WIDTH - 1))           ;Pos 8
                JP      evalCell

; Board
; 1 2 3
; 4 x 5
; 6 7 8  IY
calcCell_Bottom:       
                XOR     A
                ADD     A, (IX - (WIDTH + 1))           ;Pos 1
                ADD     A, (IX -  WIDTH)                ;Pos 2
                ADD     A, (IX - (WIDTH - 1))           ;Pos 3
                ADD     A, (IX - 1)                     ;Pos 4
                ADD     A, (IX + 1)                     ;Pos 5
                ADD     A, (IY - 1)                     ;Pos 6
                ADD     A, (IY + 0)                     ;Pos 7
                ADD     A, (IY + 1)                     ;Pos 8
                JP      evalCell

;-------------------------------------------------------------------------------

; Board
; R 2 3
; R x 5
; R 7 8
calcCell_Left:
                XOR     A
                ADD     A, (IX - 1)                     ;Pos 1
                ADD     A, (IX -  WIDTH)                ;Pos 2
                ADD     A, (IX - (WIDTH - 1))           ;Pos 3
                ADD     A, (IX + (WIDTH - 1))           ;Pos 4
                ADD     A, (IX + 1)                     ;Pos 5
                ADD     A, (IX + (WIDTH + WIDTH - 1))   ;Pos 6
                ADD     A, (IX + WIDTH)                 ;Pos 7
                ADD     A, (IX + (WIDTH + 1 ))          ;Pos 8
                JP      evalCell

; Board
; 1 2 L
; 4 x L
; 6 7 L
calcCell_Right:
                XOR     A
                ADD     A, (IX - (WIDTH + 1))           ;Pos 1
                ADD     A, (IX -  WIDTH)                ;Pos 2
                ADD     A, (IX - (WIDTH + WIDTH - 1))   ;Pos 3
                ADD     A, (IX - 1)                     ;Pos 4
                ADD     A, (IX - (WIDTH - 1))           ;Pos 5
                ADD     A, (IX + (WIDTH - 1))           ;Pos 6
                ADD     A, (IX +  WIDTH)                ;Pos 7
                ADD     A, (IX + 1)                     ;Pos 8
                JP      evalCell

; Board
; 1 2 3   
; 4 x 5
; 6 7 8
calcCell:       
                XOR     A
                ADD     A, (IX - (WIDTH + 1))           ;Pos 1
                ADD     A, (IX -  WIDTH)                ;Pos 2
                ADD     A, (IX - (WIDTH - 1))           ;Pos 3
                ADD     A, (IX - 1)                     ;Pos 4
                ADD     A, (IX + 1)                     ;Pos 5
                ADD     A, (IX + (WIDTH - 1))           ;Pos 6
                ADD     A, (IX +  WIDTH)                ;Pos 7
                ADD     A, (IX + (WIDTH + 1))           ;Pos 8


evalCell:
                CP      3                       
                JR      Z, birth                ; Exactly 3, then birth or survival if already occupied
                JR      NC, death               ; More than 3, death by overpopulation
                CP      2
                JR      Z, maintain             ; Copies from the last generation
                                                ; Anything else, (0 or 1) dies from loneliness
death:
                LD      (HL), 0
                RET
maintain:
                LD      A, (IX + 0)             ; Self
                LD      (HL), A
                RET
birth:
                LD      (HL), 1
                RET


; printBoard
;
;  HL=board
;
printBoard:
                ;Set screen origin skipping first row, we have upper and lower margins
                LD      DE, SCREEN_BASE + WIDTH 
                LD      B, HEIGHT           ;Board height
printRow:
                PUSH    BC                  ;Save height for later   
                LD      B, WIDTH
printCell:
                LD      A, (HL)
                AND     A                   ;Test for 0
                JR      Z, printDead
printAlive:                
                LD      A, 132              ;Live cell char
                JP      printCont     
printDead:     
                LD      A, ' '              ;Dead cell char
printCont:
                LD      (DE), A             ;Write to screen

                INC     DE                  ;Next screen addr
                INC     HL                  ;Next cell
                DJNZ    printCell           ;Complete the row

                POP     BC                  ;Retrieve height
                DJNZ    printRow            ;Complete the board

                RET

CLEAR_SCREEN:
                LD      HL, SCREEN_BASE
                LD      DE, SCREEN_BASE + 1
                LD      BC, (64 * 30) - 1
                LD      (HL), ' '
                LDIR
                RET
          
                
; RandLFSR
;
; LFSRSeed  needs 8 bytes
;
RandLFSR:
                PUSH    HL
                ;PUSH    DE
                PUSH    BC

                ld hl,LFSRSeed+4
                ld e,(hl)
                inc hl
                ld d,(hl)
                inc hl
                ld c,(hl)
                inc hl
                ld a,(hl)
                ld b,a
                rl e 
                rl d
                rl c 
                rla
                rl e 
                rl d
                rl c 
                rla
                rl e 
                rl d
                rl c 
                rla
                ld h,a
                rl e 
                rl d
                rl c 
                rla
                xor b
                rl e 
                rl d
                xor h
                xor c
                xor d
                ld hl,LFSRSeed+6
                ld de,LFSRSeed+7
                ld bc,7
                lddr
                ld (de),a

                POP     BC
                ;POP     DE
                POP     HL
                ret

; ================================================================
; SeedEntry - let the user pick the LFSR seed by "stopping the clock"
;
; Screen is blanked.  The 8 seed bytes are shown as "XX XX XX XX XX XX XX XX"
; centered on the screen.  Every byte at or after the cursor spins (increments)
; as fast as the loop can go.  A "VV" cursor blinks 2x per second above the
; current byte.  SPACE freezes that byte and moves the cursor right.  After
; the 8th byte is frozen the result is copied to LFSRSeed and we return.
;
; Uses: AF, BC, DE, HL.  IX/IY are not touched (the monitor sees its own IY).
; ================================================================

; SeedEntry consts
SEED_LEN        .equ 8
SEED_TXTLEN     .equ SEED_LEN * 3 - 1                   ; "XX " x 8 minus last space = 23
SEED_COL        .equ (WIDTH - SEED_TXTLEN) / 2          ; = 20
SEED_ROW        .equ 15                                 ; rows 14/15 are the middle of 0..29
SEED_HEXADDR    .equ SCREEN_BASE + SEED_ROW * WIDTH + SEED_COL
SEED_CURADDR    .equ SEED_HEXADDR - WIDTH               ; cursor row is just above
CURSOR_CHAR     .equ $56
BLINK_LOOPS     .equ 190    ; loop passes per cursor toggle (4 toggles/s = 2 blinks/s), tune it
KEY_DEBOUNCE    .equ 20     ; key-free passes required before SPACE is accepted again
DIGIT_DELAY     .equ 25             ; 1..255, x16 T-states of pause after each hex character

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
                LD      A, CURSOR_CHAR
                LD      (cursorChar), A
                CALL    drawCursor

seedLoop:
                ;--- Spin and display all 8 bytes.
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

                ;--- Keyboard, with debounce/hold detection
                ;    keyHeld > 0 means a key was seen recently; RUN/STOP only counts
                ;    once the keyboard has been quiet for KEY_DEBOUNCE passes.
                ;    Works whether QUICKCK reports a held key once or repeatedly.
                CALL    MONITOR_QUICKCK
                JR      Z, seedNoKey        ; no key: count down the hold timer
                LD      B, A                ; save key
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
                ; An all-zero LFSR state never changes (RandLFSR would return 0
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
                .byte   $2B,$C3,$84,$C2,$8D,$5D,$B1,$85
                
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
                .text   "Simulation will start after the 8th digit is set"
                .byte   0
                .byte   22
                .text   "To restart the simulation press RUN/STOP"
                .byte   0
                .byte   24
                .text   "Press CTRL-C to exit"
                .byte   0
                .byte   $FF                 ; end of table

;codeEnd:

;ROMPAC Code
; Entry vectors at the top of the cartridge
        .segment "VECTORS"
        .org $D800
vectorTop       .byte       0        
        .org $DFFA
                JP      Start           ; WARM start
                JP      Start           ; COLD start
                
; ---------------------------------------------------------------------------

        .segment "DATA"
;        .org codeEnd
;ROMPAC Code
       .org $0100


; SeedEntry vars
; ---------------------------------------------------------------------------
LFSRSeed:           .storage    SEED_LEN
seedWork:           .storage    SEED_LEN
seedIdx:            .byte       0
cursorChar:         .byte       0
blinkCount:         .word       0
keyHeld:            .byte       0

; Main program vars
; ---------------------------------------------------------------------------
savedIY             .word       0
nGeneration         .word       0
board1:             .storage    WIDTH * HEIGHT
board2:             .storage    WIDTH * HEIGHT

.end

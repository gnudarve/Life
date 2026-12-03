; ================================================================
; VSYNC probe for the Exidy Sorcerer - standalone test program
;
; Samples port $FE bit 5 in a tight loop for 32768 polls (~0.92 s) and shows:
;
;      EDGE LOW  HIGH
;      xxxx xxxx xxxx
;
;   EDGE = number of times bit 5 changed state during the window
;   LOW  = longest unbroken run of polls with bit 5 = 0
;   HIGH = longest unbroken run of polls with bit 5 = 1
;
; One poll = 59 T-states = ~28 us at 2.106 MHz (~2.3 polls per scan line).
; Repeats forever so you can watch it settle.  CTRL-C exits to the monitor.
; ================================================================
 
        .format  "PRG"
        .setting "OutputSaveIndividualSegments", false
 
SCREEN_BASE         .equ $F080
PROBE_OUT           .equ SCREEN_BASE + 15 * 64 + 25
VSYNC_PORT          .equ $FE
VSYNC_MASK          .equ $20
MONITOR_QUICKCK     .equ $E015
 

        .segment "CODE"
        .org $0100
 
                PUSH    IY
                CALL    CLEAR_SCREEN
 
                LD      HL, probeLabel      ; heading line
                LD      DE, PROBE_OUT - 128
probeLbl:       LD      A, (HL)
                OR      A
                JR      Z, probeRun
                LD      (DE), A
                INC     HL
                INC     DE
                JR      probeLbl
 
probeRun:
                LD      HL, 0
                LD      (edgeCount), HL
                LD      (maxLow), HL
                LD      (maxHigh), HL
 
                IN      A, (VSYNC_PORT)
                AND     VSYNC_MASK
                LD      C, A                ; C = current state (0 or $20)
                LD      DE, 1               ; DE = length of current run
                LD      HL, $8000           ; HL = polls remaining
 
probeLoop:                                  ; 59 T per poll when no edge
                IN      A, (VSYNC_PORT)     ; 11
                AND     VSYNC_MASK          ;  7
                CP      C                   ;  4
                JR      NZ, probeEdge       ;  7
                INC     DE                  ;  6
probeNext:
                DEC     HL                  ;  6
                LD      A, H                ;  4
                OR      L                   ;  4
                JP      NZ, probeLoop       ; 10
 
                CALL    updMax              ; count the run in progress too
 
                LD      DE, PROBE_OUT       ; show results
                LD      HL, (edgeCount)
                CALL    putWord
                INC     DE
                LD      HL, (maxLow)
                CALL    putWord
                INC     DE
                LD      HL, (maxHigh)
                CALL    putWord
 
                CALL    MONITOR_QUICKCK
                JR      Z, probeRun
                CP      $03                 ; CTRL-C?
                JR      NZ, probeRun
                POP     IY
                RET
 
probeEdge:                                  ; A = new state
                LD      B, A
                CALL    updMax              ; record the run that just ended
                PUSH    HL
                LD      HL, (edgeCount)
                INC     HL
                LD      (edgeCount), HL
                POP     HL
                LD      C, B
                LD      DE, 1
                JP      probeNext
 
 
; updMax - if DE > max for state C, store it.  Preserves HL, BC.
updMax:
                PUSH    HL
                LD      HL, maxLow
                LD      A, C
                OR      A
                JR      Z, updM1
                LD      HL, maxHigh
updM1:          LD      A, (HL)             ; stored - DE, carry if DE bigger
                SUB     E
                INC     HL
                LD      A, (HL)
                SBC     A, D
                JR      NC, updM2
                LD      (HL), D
                DEC     HL
                LD      (HL), E
updM2:          POP     HL
                RET
 
 
; putWord - HL as 4 hex digits at (DE), DE += 4
putWord:
                LD      A, H
                CALL    putHex
                LD      A, L
                ; fall through
 
; putHex - A as 2 hex digits at (DE), DE += 2.  Preserves BC, HL.
putHex:
                PUSH    AF
                RRCA
                RRCA
                RRCA
                RRCA
                CALL    putNibble
                POP     AF
putNibble:
                AND     $0F
                ADD     A, $90
                DAA
                ADC     A, $40
                DAA
                LD      (DE), A
                INC     DE
                RET
 
 
CLEAR_SCREEN:
                LD      HL, SCREEN_BASE
                LD      DE, SCREEN_BASE + 1
                LD      BC, (64 * 30) - 1
                LD      (HL), ' '
                LDIR
                RET
 
 codeEnd: 

        .segment "DATA"
        .org codeEnd

edgeCount:          .word       0
maxLow:             .word       0
maxHigh:            .word       0
probeLabel:         .text       "EDGE LOW  HIGH"
                    .byte       0
 
.end

; =============================================================================
; BASIC MCS 8080 - GATES / ALLEN / DAVIDOFF (1975)
; COMMON FILE (Originally COMMON / SEARCH MC8080)
;
; Recoded strictly as printed from Original-Microsoft-Source-Code.pdf
; (F4 BASIC: 10-SEP-75, F4 MATHPK: 27-AUG-75) into pure modern Intel 8080 assembly.
; Target exclusively: Intel 8080 / MITS Altair 8800 8K BASIC Version 3.0.
; =============================================================================

; -----------------------------------------------------------------------------
; Build Configuration Switches (Original Altair 8800 8K Target)
; -----------------------------------------------------------------------------
LENGTH  EQU     1               ; 8K ALTAIR BASIC VERSION 3.0

        IFNDEF REALIO
REALIO  EQU     1               ; 0 = PDP-10 SIMULATOR, 1 = ON ALTAIR MACHINE
        ENDIF

        IFNDEF CASSW
CASSW   EQU     0               ; CASSETTE SWITCH (CSAVE, CLOAD)
        ENDIF

        IFNDEF PURE
PURE    EQU     0               ; ON FOR PURE (ROM) CODE
        ENDIF

        IFNDEF LPTSW
LPTSW   EQU     0               ; LINE PRINTER SWITCH (LPRINT, LLIST, LPOS)
        ENDIF

        IFNDEF DSKFUN
DSKFUN  EQU     0               ; ON TO READ/WRITE ALTAIR DISK (DSKOS, DSKI$)
        ENDIF

        IFNDEF CONSSW
CONSSW  EQU     0               ; CONSOLE SWITCH (CONSOLE COMMAND)
        ENDIF

CLMWID  EQU     14              ; MAKE COMMA COLUMNS FOURTEEN CHARACTERS
RAMBOT  EQU     2000H           ; BOTTOM LOCATION OF RAM FOR PURE SWITCH (^O20000)

        IFNDEF CONTRW
CONTRW  EQU     1               ; ALLOW ^O (OUTPUT SUPPRESS)
        ENDIF

; Simulator defaults (IFE REALIO)
        IF REALIO EQ 0
LPTSW   SET     0
CASSW   SET     0
CONSSW  SET     0
DSKFUN  SET     0
CONTRW  SET     0
        ENDIF

; -----------------------------------------------------------------------------
; Original RST & Register Helper Macros (Pages 1-2, lines 42-66)
; -----------------------------------------------------------------------------
SYNCHK  MACRO   A
        RST     1
        DB      A
        ENDM

CHRGET  MACRO
        RST     2
        ENDM

OUTCHR  MACRO
        RST     3
        ENDM

COMPAR  MACRO
        RST     4
        ENDM

FSIGN   MACRO
        RST     5
        ENDM

PUSHM   MACRO
        RST     6
        ENDM

PUSHFM  MACRO
        RST     6
        RST     6
        ENDM

ACRLF   MACRO
        DB      0DH, 0AH        ; ^O15 (CR), ^O12 (LF)
        ENDM

PUSHR   MACRO
        PUSH    D
        PUSH    B
        ENDM

POPR    MACRO
        POP     B
        POP     D
        ENDM

; MOVRI(B, C, D, E): Loads 4-byte MBF float into registers B, C, D, E
; Original MACRO-10:
;   XWD ^O1000,^O001 / EXP C / EXP B   -> LXI B, (B << 8) | C
;   XWD ^O1000,^O021 / EXP E / EXP D   -> LXI D, (D << 8) | E
MOVRI   MACRO   VB, VC, VD, VE
        DB      01H, VC, VB     ; LXI B, (VB << 8) | VC
        DB      11H, VE, VD     ; LXI D, (VD << 8) | VE
        ENDM

; =============================================================================
; End of COMMON FILE
; =============================================================================

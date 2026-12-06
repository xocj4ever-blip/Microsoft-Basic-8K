; =============================================================================
; MICROSOFT ALTAIR 8K BASIC VERSION 3.0 (1975) - INTEL 8080
; BY BILL GATES, PAUL ALLEN, AND MONTE DAVIDOFF
;
; Pure modern Intel 8080 assembly master source file.
; Recoded strictly verbatim from Original-Microsoft-Source-Code.pdf
; (F4 BASIC: 10-SEP-75, F4 MATHPK: 27-AUG-75) via direct visual reading (no OCR, no other
; software or runtime dependencies).
;
; ORIGINAL TARGET EXCLUSIVELY:
;   CPU    : Intel 8080 (MCS-80)
;   System : MITS Altair 8800 (88-SIO / 88-2SIO / 88-PIO, Cassette, LPT, Disk)
;   Build  : 8K Altair BASIC Version 3.0 (100% complete)
;
; MEMORY LAYOUT (Original Altair 8800 / LINK-10 segment order):
;   0000H .. end of F4 BASIC : RST vectors, dispatch tables, RAM variables, interpreter
;   end of F4 BASIC .. INITSA: Floating-point math package (F4 MATHPK)
;   INITSA .. TSTACK         : System initialization (overwritten by BASIC program text)
; =============================================================================

; Optional Altair hardware switches (set before including common.inc or via -D):
;REALIO  EQU     1               ; 1=Altair 8800 hardware, 0=PDP-10 simulator
;CASSW   EQU     0               ; 1=Include CLOAD/CSAVE
;PURE    EQU     0               ; 1=Pure ROM/RAM split
;LPTSW   EQU     0               ; 1=Include LPRINT/LLIST/LPOS
;DSKFUN  EQU     0               ; 1=Include DSKOS/DSKI$
;CONSSW  EQU     0               ; 1=Include CONSOLE
;CONTRW  EQU     1               ; 1=Enable ^O output suppression

        INCLUDE 'common.inc'
        INCLUDE 'basic_f4.asm'
        INCLUDE 'mathpk_f4.asm'

        END     START

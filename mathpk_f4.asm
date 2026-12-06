; =============================================================================
; MATHPK FOR BASIC MCS 8080 - GATES / ALLEN / DAVIDOFF
; FLOATING POINT MATH PACKAGE & SYSTEM INITIALIZATION
;
; Recoded strictly as printed from Original-Microsoft-Source-Code.pdf
; (F4.MAC, 23-AUG-75 / 27-AUG-75) in pure modern Intel 8080 assembly.
;
; NOTE ON RADIX:
;   The original F4.MAC used RADIX 8 throughout the math package (lines 83-4216)
;   and switched back to RADIX 10 for System Initialization (lines 4218-4827).
;   All constants below have been converted from octal to exact hexadecimal
;   (with original octal values documented in comments for auditability).
;
; FLOATING POINT FORMAT (4-byte Single Precision MBF):
;   Byte 0 (FACLO+0): Bits 17-24 of mantissa (LO)
;   Byte 1 (FACLO+1): Bits 9-16 of mantissa (MO)
;   Byte 2 (FACLO+2 / FAC-1): Sign in bit 7, bits 2-8 of mantissa in bits 6-0 (HO)
;                             (Bit 1 of mantissa is always an implicit 1)
;   Byte 3 (FAC):     Exponent in excess 128 (080H / octal 200).
;                     Exponent = 0 means the number is zero.
;   Value = (-1)^sign * (0.5 .. <1.0) * 2^(exponent - 128)
; =============================================================================

; =============================================================================
; FLOATING POINT ADDITION AND SUBTRACTION (Pages 102-105, lines 177-578)
; =============================================================================
FADDH:  LXI     H,FHALF         ; ENTRY TO ADD 1/2
FADDS:  CALL    MOVRM           ; GET ARGUMENT INTO THE REGISTERS
        JMP     FADD            ; DO THE ADDITION

; SUBTRACTION: FAC := ARG - FAC
FSUBS:  CALL    MOVRM           ; ENTRY IF POINTER TO ARG IS IN (HL)
        DB      21H             ; "LXI H," AROUND NEXT 2 BYTES (POPR)
FSUBT:  POPR                    ; ENTRY IF ARGUMENT IS ON THE STACK
FSUB:   CALL    NEG             ; NEGATE SECOND ARGUMENT
                                ; FALL INTO FADD

; ADDITION: FAC := ARG + FAC (ALTERS A,B,C,D,E,H,L)
        DB      21H             ; "LXI H," AROUND NEXT 2 BYTES (POPR)
FADDT:  POPR                    ; ENTRY IF ARGUMENT IS ON THE STACK
FADD:   MOV     A,B             ; CHECK IF FIRST ARGUMENT IS ZERO
        ORA     A               ; GET EXPONENT
        RZ                      ; IT IS, RESULT IS NUMBER IN FAC
        LDA     FAC             ; GET EXPONENT
        ORA     A               ; SEE IF THE NUMBER IS ZERO
        JZ      MOVFR           ; IT IS, ANSWER IS IN REGISTERS
        SUB     B               ; CHECK RELATIVE SIZES
        JNC     FADD1           ; IS FAC SMALLER?
        CMA                     ; YES, NEGATE SHIFT COUNT
        INR     A
        XCHG                    ; SWITCH FAC AND REGISTERS, SAVE (DE)
        CALL    PUSHF           ; PUT FAC ON STACK
        XCHG                    ; GET (DE) BACK WHERE IT BELONGS
        CALL    MOVFR           ; PUT REGISTERS IN THE FAC
        POPR                    ; GET THE OLD FAC IN THE REGISTERS
FADD1:
        CPI     19H             ; ARE WE WITHIN 24 BITS? (octal 31 = 25)
        RNC                     ; NO, ALL DONE
        PUSH    PSW
        CALL    UNPACK          ; UNPACK THE NUMBERS
        MOV     M,A             ; SAVE SUBTRACTION FLAG
        POP     PSW             ; GET SHIFT COUNT BACK
        CALL    SHIFTR          ; SHIFT REGISTERS RIGHT THE RIGHT AMOUNT
        ORA     M               ; GET SUBTRACTION FLAG
        LXI     H,FACLO         ; SET POINTER TO LO'S
        JP      FADD3           ; SUBTRACT IF THE SIGNS WERE DIFFERENT
        CALL    FADDA           ; ADD THE NUMBERS
        JNC     ROUND           ; ROUND RESULT IF THERE WAS NO OVERFLOW
        INX     H               ; THERE WAS OVERFLOW (MOST IT CAN OVERFLOW IS ONE BIT)
        INR     M               ; INCREMENT EXPONENT
        JZ      OVERR           ; CHECK FOR OVERFLOW
        MVI     L,1
        CALL    SHRADD          ; SHIFT RESULT RIGHT ONE, SHIFT CARRY IN
        JMP     ROUND           ; ROUND RESULT AND WE ARE DONE

; SUBTRACT C,D,E,B FROM ((HL)+0,1,2),0
FADD3:  XRA     A               ; SUBTRACT NUMBERS, NEGATE UNDERFLOW BYTE
        SUB     B
        MOV     B,A
        MOV     A,M             ; SUBTRACT LOW ORDERS
        SBB     E
        MOV     E,A
        INX     H               ; UPDATE POINTER TO NEXT BYTE
        MOV     A,M             ; SUBTRACT MIDDLE ORDERS
        SBB     D
        MOV     D,A
        INX     H               ; UPDATE POINTER TO HIGH ORDERS
        MOV     A,M             ; SUBTRACT HIGH ORDERS
        SBB     C
        MOV     C,A
FADFLT: CC      NEGR            ; ENTRY FROM FLOATR, INT: NEGATE NUMBER IF NEGATIVE
                                ; FALL INTO NORMALIZE

; NORMALIZE C,D,E,B (ALTERS A,B,C,D,E,H,L)
NORMAL:
        MOV     L,B             ; PUT LOWEST 2 BYTES IN (HL)
        MOV     H,E
        XRA     A               ; ZERO SHIFT COUNT
NORM1:  MOV     B,A             ; SAVE SHIFT COUNT
        MOV     A,C             ; DO WE HAVE 1 BYTE OF ZEROS
        ORA     A
        JNZ     NORM3           ; NO, SHIFT ONE PLACE AT A TIME
; THIS LOOP SPEEDS THINGS UP BY SHIFTING 8 PLACES AT ONE TIME
        MOV     C,D             ; YES, SHIFT OVER 1 BYTE
        MOV     D,H
        MOV     H,L
        MOV     L,A             ; SHIFT IN 8 ZEROS FOR THE LOW ORDER
        MOV     A,B             ; UPDATE SHIFT COUNT
        SUI     08H             ; (octal 10)
        CPI     0E0H            ; DID WE SHIFT IN 4 BYTES OF ZEROS? (octal 340)
        JNZ     NORM1           ; NO, TRY TO SHIFT OVER 8 MORE
                                ; YES, NUMBER WAS ZERO, FALL INTO ZERO

; ZERO FAC (ALTERS A ONLY, EXITS WITH A=0)
ZERO:   XRA     A               ; ZERO A
ZERO0:  STA     FAC             ; ZERO THE FAC'S EXPONENT, ENTRY IF A=0
        RET                     ; ALL DONE

NORM2:  DCR     B               ; DECREMENT SHIFT COUNT
        DAD     H               ; ROTATE (HL) LEFT ONE, SHIFT IN A ZERO
        MOV     A,D             ; ROTATE NEXT HIGHER ORDER LEFT ONE
        RAL
        MOV     D,A
        MOV     A,C             ; ROTATE HIGH ORDER LEFT ONE
        ADC     A               ; SET CONDITION CODES
        MOV     C,A
NORM3:  JP      NORM2           ; WE HAVE MORE NORMALIZATION TO DO
        MOV     A,B             ; ALL NORMALIZED, GET SHIFT COUNT
        MOV     E,H             ; PUT LO'S BACK IN E,B
        MOV     B,L
        ORA     A               ; CHECK IF WE DID NO SHIFTING
        JZ      ROUND
        LXI     H,FAC           ; LOOK AT FAC'S EXPONENT
        ADD     M               ; UPDATE EXPONENT
        MOV     M,A
        JNC     ZERO            ; CHECK FOR UNDERFLOW
        RZ                      ; NUMBER IS ZERO, ALL DONE
                                ; FALL INTO ROUND AND WE ARE DONE

; ROUND RESULT IN C,D,E,B AND PUT NUMBER IN THE FAC (ALTERS A,B,C,D,E,H,L)
ROUND:  MOV     A,B             ; SEE IF WE SHOULD ROUND UP
ROUNDB: LXI     H,FAC           ; ENTRY FROM FDIV, GET POINTER TO EXPONENT
        ORA     A
        CM      ROUNDA          ; DO IT IF NECESSARY
        MOV     B,M             ; PUT EXPONENT IN B
        INX     H               ; POINT TO SIGN
        MOV     A,M             ; GET SIGN
        ANI     80H             ; GET RID OF UNWANTED BITS (octal 200)
        XRA     C               ; PACK SIGN AND HO
        MOV     C,A             ; SAVE IT IN C
        JMP     MOVFR           ; SAVE NUMBER IN FAC


; SUBROUTINE FOR ROUND: ADD ONE TO C,D,E
ROUNDA: INR     E               ; ADD ONE TO THE LOW ORDER, ENTRY FROM QINT
        RNZ                     ; ALL DONE IF IT IS NOT ZERO
        INR     D               ; ADD ONE TO NEXT HIGHER ORDER
        RNZ                     ; ALL DONE IF NO OVERFLOW
        INR     C               ; ADD ONE TO THE HIGHEST ORDER
        RNZ                     ; RETURN IF NO OVERFLOW
        MVI     C,80H           ; THE NUMBER OVERFLOWED, SET NEW HIGH ORDER (octal 200)
        INR     M               ; UPDATE EXPONENT
        RNZ                     ; RETURN IF IT DID NOT OVERFLOW
                                ; IT DID, FALL INTO OVERR

; OVERFLOW ERROR
OVERR:  MVI     E,ERROV         ; SET OVERFLOW ERROR CODE
        JMP     ERROR           ; GO TO IT!!

; ADD (HL)+2,1,0 TO C,D,E (USED BY FADD, FOUT)
FADDA:  MOV     A,M             ; GET LOWEST ORDER
        ADD     E               ; ADD IN OTHER LOWEST ORDER
        MOV     E,A             ; SAVE IT
        INX     H               ; UPDATE POINTER TO NEXT BYTE
        MOV     A,M             ; ADD MIDDLE ORDERS
        ADC     D
        MOV     D,A
        INX     H               ; UPDATE POINTER TO HIGH ORDER
        MOV     A,M             ; ADD HIGH ORDERS
        ADC     C
        MOV     C,A
        RET                     ; ALL DONE

; NEGATE NUMBER IN C,D,E,B (USED BY FADD, QINT)
NEGR:   LXI     H,FAC+1         ; NEGATE FAC
        MOV     A,M             ; GET SIGN
        CMA                     ; COMPLEMENT IT
        MOV     M,A             ; SAVE IT AGAIN
        XRA     A               ; ZERO A
        MOV     L,A             ; SAVE ZERO IN L
        SUB     B               ; NEGATE LOWEST ORDER
        MOV     B,A             ; SAVE IT
        MOV     A,L             ; GET A ZERO
        SBB     E               ; NEGATE NEXT HIGHEST ORDER
        MOV     E,A             ; SAVE IT
        MOV     A,L             ; GET A ZERO
        SBB     D               ; NEGATE NEXT HIGHEST ORDER
        MOV     D,A             ; SAVE IT
        MOV     A,L             ; GET ZERO BACK
        SBB     C               ; NEGATE HIGHEST ORDER
        MOV     C,A             ; SAVE IT
        RET                     ; ALL DONE

; SHIFT C,D,E RIGHT (A = SHIFT COUNT, ALTERS A,B,C,D,E,L)
SHIFTR: MVI     B,0             ; ZERO OVERFLOW BYTE
SHFTR1: SUI     08H             ; CAN WE SHIFT IT 8 RIGHT? (octal 10)
        JC      SHFTR2          ; NO, SHIFT IT ONE PLACE AT A TIME
; THIS LOOP SPEEDS THINGS UP BY SHIFTING 8 PLACES AT ONE TIME
        MOV     B,E             ; SHIFT NUMBER 1 BYTE RIGHT
        MOV     E,D
        MOV     D,C
        MVI     C,0             ; PUT 0 IN HO
        JMP     SHFTR1          ; TRY TO SHIFT 8 RIGHT AGAIN
SHFTR2: ADI     09H             ; CORRECT SHIFT COUNT (octal 11)
        MOV     L,A             ; SAVE SHIFT COUNT
SHFTR3: XRA     A               ; CLEAR CARRY
        DCR     L               ; ARE WE DONE SHIFTING?
        RZ                      ; RETURN IF WE ARE
        MOV     A,C             ; GET HO
SHRADD: RAR                     ; ENTRY FROM FADD, SHIFT IT RIGHT
        MOV     C,A             ; SAVE IT
        MOV     A,D             ; SHIFT NEXT BYTE RIGHT
        RAR
        MOV     D,A
        MOV     A,E             ; SHIFT LOW ORDER RIGHT
        RAR
        MOV     E,A
        MOV     A,B             ; SHIFT OVERFLOW BYTE RIGHT
        RAR
        MOV     B,A
        JMP     SHFTR3          ; SEE IF WE ARE DONE


; =============================================================================
; NATURAL LOG FUNCTION (Page 106, lines 579-666)
; LN(F*2^N) = (N + LOG2(F)) * LN(2)
; =============================================================================
; CONSTANTS USED BY LOG (Original octal values in comments)
FONE:   DB      00H, 00H, 00H, 81H      ; 1.0          (000, 000, 000, 201)
LOGCN2: DB      3                       ; DEGREE + 1
        DB      0AAH, 56H, 19H, 80H     ; 0.598978650  (252, 126, 031, 200)
        DB      0F1H, 22H, 76H, 80H     ; 0.961470632  (361, 042, 166, 200)
        DB      45H, 0AAH, 38H, 82H     ; 2.88539129   (105, 252, 070, 202)
                                        ; NOTE: REFERENCE HAS 100 NOT 105 IN LOW ORDER BYTE

LOG:    FSIGN                   ; CHECK FOR A NEGATIVE OR ZERO ARGUMENT
        JPE     FCERR           ; FAC .LE. 0, BLOW HIM OUT OF THE WATER
                                ; FSIGN ONLY RETURNS 0, 1 OR 377 IN A
                                ; PARITY WILL BE EVEN IF A HAS 0 OR 377
        LXI     H,FAC           ; GET POINTER TO EXPONENT
        MOV     A,M             ; GET EXPONENT IN A
        MOVRI   80H, 35H, 04H, 0F3H     ; GET SQR(.5) (octal 200,065,004,363)
        SUB     B               ; REMOVE EXCESS 200 (80H)
        PUSH    PSW             ; SAVE EXPONENT FOR LATER
        MOV     M,B             ; SET EXP TO 200, RESULT IS NOW IN (.5,1)
        PUSHR                   ; SAVE SQR(.5)
        CALL    FADD            ; CALCULATE (F-SQR(.5))/(F+SQR(.5))
        POPR                    ; GET SQR(.5) BACK
        INR     B               ; GET SQR(2)
        CALL    FDIV            ; WHERE F = NUMBER LEFT IN FAC
        LXI     H,FONE          ; THE CALCULATION IS EQUIVALENT TO THE ABOVE,
        CALL    FSUBS           ; BUT DONE IN A DIFFERENT ORDER
        LXI     H,LOGCN2        ; EVALUATE APPROXIMATION POLYNOMIAL
        CALL    POLYX
        MOVRI   80H, 80H, 00H, 00H      ; GET -1/2 (octal 200,200,000,000)
        CALL    FADD            ; ADD IN LAST CONSTANT
        POP     PSW             ; RETRIEVE ORIGINAL EXPONENT
        CALL    FINLOG          ; ADD IT TO ORIGINAL NUMBER
MULLN2: MOVRI   80H, 31H, 72H, 18H      ; GET LN(2) (octal 200,061,162,030)
        JMP     FMULT           ; MULTIPLY BY LN(2)

; =============================================================================
; FLOATING MULTIPLICATION AND DIVISION (Pages 107-110, lines 667-1049)
; =============================================================================
; MULTIPLICATION: FAC := ARG * FAC (ALTERS A,B,C,D,E,H,L)
        DB      21H             ; "LXI H," AROUND NEXT 2 BYTES (POPR)
FMULTT: POPR                    ; ENTRY IF ARGUMENT IS ON THE STACK
FMULT:  FSIGN                   ; CHECK IF FAC IS ZERO
        RZ                      ; IF IT IS, RESULT IS ZERO
        MVI     L,0             ; ADD THE TWO EXPONENTS, L IS A FLAG
        CALL    MULDIV          ; FIX UP THE EXPONENTS
; SAVE THE NUMBER IN THE REGISTERS SO WE CAN ADD IT FAST
        MOV     A,C             ; GET HO
        STA     FMULTA+1        ; STORE HO OF REGISTERS
        XCHG                    ; STORE THE TWO LO'S OF THE REGISTERS
        SHLD    FMULTB+1
        LXI     B,0             ; ZERO THE PRODUCT REGISTERS
        MOV     D,B
        MOV     E,B
        LXI     H,NORMAL        ; PUT ADDRESS OF NORMAL, HERE WE FINISH UP,
        PUSH    H               ; ON THE STACK
        LXI     H,FMULT2        ; PUT FMULT2 ON THE STACK TWICE, SO AFTER WE MULTIPLY
        PUSH    H               ; BY THE LO BYTE, WE WILL MULTIPLY BY THE MO AND HO
        PUSH    H
        LXI     H,FACLO         ; GET ADDRESS OF LO OF FAC
FMULT2: MOV     A,M             ; GET BYTE TO MULTIPLY BY
        INX     H               ; MOVE POINTER TO NEXT BYTE
        ORA     A               ; ARE WE MULTIPLYING BY ZERO?
        JZ      FMULT3
        PUSH    H               ; SAVE POINTER
        XCHG                    ; GET LO'S IN (HL)
        MVI     E,08H           ; SET UP A COUNT (octal 10)
; PRODUCT FORMED IN C,D,E,B (C,H,L,B IN 8K FOR DAD)
FMULT4: RAR                     ; ROTATE BYTE RIGHT
        MOV     D,A             ; SAVE IT
        MOV     A,C             ; GET HO
        JNC     FMULT5          ; DON'T ADD IN NUMBER IF BIT WAS ZERO
        PUSH    D               ; SAVE COUNTERS
FMULTB: LXI     D,0             ; GET LO'S OF NUMBER TO ADD, THIS IS SET ABOVE
        DAD     D               ; ADD THEM IN
        POP     D               ; GET COUNTERS BACK
FMULTA: ACI     0               ; ADD IN HO, THIS IS SET ABOVE
FMULT5: RAR                     ; ROTATE RESULT RIGHT ONE
        MOV     C,A
        MOV     A,H             ; ROTATE NEXT BYTE
        RAR
        MOV     H,A
        MOV     A,L             ; ROTATE NEXT LOWER ORDER
        RAR
        MOV     L,A
        MOV     A,B             ; ROTATE LO
        RAR
        MOV     B,A
        DCR     E               ; ARE WE DONE?
        MOV     A,D             ; GET NUMBER WE ARE MULTIPLYING BY
        JNZ     FMULT4          ; MULTIPLY AGAIN IF WE ARE NOT DONE
        XCHG                    ; GET LO'S IN (HL)
POPHRT: POP     H               ; GET POINTER TO NUMBER TO MULTIPLY BY
        RET                     ; ALL DONE

FMULT3: MOV     B,E             ; MULTIPLY BY ZERO: SHIFT EVERYTHING 8 RIGHT
        MOV     E,D
        MOV     D,C
        MOV     C,A             ; SHIFT IN 8 ZEROS ON THE LEFT
        RET                     ; ALL DONE

; DIVIDE FAC BY 10 (ALTERS A,B,C,D,E,H,L)
DIV10:  CALL    PUSHF           ; SAVE NUMBER
        MOVRI   84H, 20H, 00H, 00H      ; LOAD CONSTANT '10' INTO REGISTERS (octal 204,040,000,000)
        CALL    MOVFR           ; MOVE THE CONSTANT TO THE FAC
FDIVT:  POPR                    ; GET NUMBER BACK IN REGISTERS
                                ; FALL INTO DIVIDE AND WE ARE DONE

; DIVISION: FAC := ARG / FAC (ALTERS A,B,C,D,E,H,L)
FDIV:   FSIGN                   ; CHECK FOR DIVISION BY ZERO
        JZ      DVOERR          ; HE IS TRYING TO GET AWAY WITH IT
        MVI     L,0FFH          ; SUBTRACT THE TWO EXPONENTS, L IS A FLAG (octal 377)
        CALL    MULDIV          ; FIX UP THE EXPONENTS AND THINGS
        INR     M               ; ADD 2 TO EXPONENT TO CORRECT SCALING
        INR     M
; SAVE FAC IN MEMORY SO WE CAN SUBTRACT IT FROM NUMBER IN REGISTERS QUICKLY
        DCX     H               ; POINT TO MO/HO
        MOV     A,M             ; GET HO
        STA     FDIVA+1         ; SAVE IT
        DCX     H               ; SAVE MIDDLE ORDER
        MOV     A,M
        STA     FDIVB+1         ; PUT IT WHERE NOTHING WILL HURT IT
        DCX     H               ; SAVE LO
        MOV     A,M
        STA     FDIVC+1
        MOV     B,C             ; GET NUMBER IN B,H,L
        XCHG
        XRA     A               ; ZERO C,D,E AND HIGHEST ORDER
        MOV     C,A
        MOV     D,A
        MOV     E,A
        STA     FDIVG+1
FDIV1:  PUSH    H               ; SAVE LO'S OF NUMBER
        PUSH    B               ; SAVE HO OF NUMBER
        MOV     A,L             ; SUBTRACT NUMBER THAT WAS IN FAC
FDIVC:  SUI     0               ; SUBTRACT LO
        MOV     L,A             ; SAVE IT
        MOV     A,H             ; SUBTRACT MIDDLE ORDER
FDIVB:  SBI     0
        MOV     H,A
        MOV     A,B             ; SUBTRACT HO
FDIVA:  SBI     0
        MOV     B,A
FDIVG:  MVI     A,0             ; GET HIGHEST ORDER
        SBI     0               ; SUBTRACT THE CARRY FROM IT
        CMC                     ; SET CARRY TO CORRESPOND TO NEXT QUOTIENT BIT
        JNC     FDIV2           ; GET OLD NUMBER BACK IF WE SUBTRACTED TOO MUCH
        STA     FDIVG+1         ; UPDATE HIGHEST ORDER
        POP     PSW             ; THE SUBTRACTION WAS GOOD, GET PREVIOUS NUMBER OFF STACK
        POP     PSW             ; NEXT BIT IN QUOTIENT IS A ONE
        STC
        DB      0D2H            ; "JNC" AROUND NEXT 2 BYTES (XWD 1000,322)
FDIV2:  POP     B               ; WE SUBTRACTED TOO MUCH
        POP     H               ; GET OLD NUMBER BACK
        MOV     A,C             ; ARE WE DONE?
        INR     A               ; SET SIGN FLAG WITHOUT AFFECTING CARRY
        DCR     A
        RAR                     ; PUT CARRY IN MSB
        JM      ROUNDB          ; WE ARE DONE
        RAL                     ; WE AREN'T, GET OLD CARRY BACK
        MOV     A,E             ; ROTATE EVERYTHING LEFT ONE
        RAL                     ; ROTATE NEXT BIT OF QUOTIENT IN
        MOV     E,A
        MOV     A,D
        RAL
        MOV     D,A
        MOV     A,C
        RAL
        MOV     C,A
        DAD     H               ; ROTATE A ZERO INTO RIGHT END OF NUMBER
        MOV     A,B             ; THE HO BYTE, FINALLY!
        RAL
        MOV     B,A
        LDA     FDIVG+1         ; ROTATE THE HIGHEST ORDER
        RAL
        STA     FDIVG+1
        MOV     A,C             ; ADD ONE TO EXPONENT IF THE FIRST SUBTRACTION DID NOT WORK
        ORA     D
        ORA     E
        JNZ     FDIV1           ; THIS ISN'T THE CASE
        PUSH    H               ; SAVE PART OF NUMBER
        LXI     H,FAC           ; GET POINTER TO FAC
        DCR     M               ; DECREMENT EXPONENT
        POP     H               ; GET NUMBER BACK
        JNZ     FDIV1           ; DIVIDE MORE IF NO OVERFLOW OCCURED
        JMP     OVERR           ; OVERFLOW!!

; CHECK SPECIAL CASES AND ADD EXPONENTS FOR FMULT, FDIV (ALTERS A,B,H,L)
MULDIV: MOV     A,B             ; IS NUMBER IN REGISTERS ZERO?
        ORA     A
        JZ      MULOV2          ; IT IS, ZERO FAC AND WE ARE DONE
        MOV     A,L             ; GET ADD OR SUBTRACT FLAG
        LXI     H,FAC           ; GET POINTER TO EXPONENT
        XRA     M               ; GET EXPONENT
        ADD     B               ; ADD IN REGISTER EXPONENT
        MOV     B,A             ; SAVE IT
        RAR                     ; CHECK FOR OVERFLOW
        XRA     B               ; OVERFLOW IF SIGN IS THE SAME AS CARRY
        MOV     A,B             ; GET SUM
        JP      MULOV1          ; WE HAVE OVERFLOW!!
        ADI     80H             ; PUT EXPONENT IN EXCESS 200 (octal 200)
        MOV     M,A             ; SAVE IT IN THE FAC
        JZ      POPHRT          ; WE HAVE UNDERFLOW!! RETURN.
        CALL    UNPACK          ; UNPACK THE ARGUMENTS
        MOV     M,A             ; SAVE THE NEW SIGN
        DCX     H               ; POINT TO EXPONENT
        RET                     ; ALL DONE

MLOVEX: FSIGN                   ; ENTRY FROM EXP, PICK UNDERFLOW IF NEGATIVE, OVERFLOW IF POS
        CMA
        POP     H               ; DON'T SCREW UP STACK
MULOV1: ORA     A               ; IS ERROR OVERFLOW OR UNDERFLOW?
MULOV2: POP     H               ; GET OLD RETURN ADDRESS OFF STACK
        JP      ZERO            ; UNDERFLOW
        JMP     OVERR           ; OVERFLOW

; MULTIPLY FAC BY 10 (ALTERS A,B,C,D,E,H,L)
MUL10:  CALL    MOVRF           ; GET NUMBER IN REGISTERS
        MOV     A,B             ; GET EXPONENT
        ORA     A               ; RESULT IS ZERO IF ARG IS ZERO
        RZ                      ; IT IS
        ADI     2               ; MULTIPLY BY 4 BY ADDING 2 TO EXPONENT
        JC      OVERR           ; OVERFLOW!!
        MOV     B,A             ; RESTORE EXPONENT
        CALL    FADD            ; ADD IN ORIGINAL NUMBER TO GET 5 TIMES IT
        LXI     H,FAC           ; ADD 1 TO EXPONENT TO MULTIPLY NUMBER BY 2 TO GET 10 TIMES
        INR     M
        RNZ                     ; ALL DONE IF NO OVERFLOW
        JMP     OVERR           ; OVERFLOW!!

; =============================================================================
; SIGN, SGN, FLOAT, NEG AND ABS (Pages 111-112, lines 1050-1164)
; =============================================================================
; SIGNC: PART OF FSIGN RST (PUT SIGN OF FAC IN A, ALTERS A ONLY)
SIGNC:  LDA     FAC-1           ; GET SIGN OF FAC, IT IS NON-ZERO
        DB      0FEH            ; "CPI" AROUND NEXT BYTE (XWD 1000,376)
FCOMPS: CMA                     ; ENTRY FROM FCOMP, COMPLEMENT SIGN
ICOMPS: RAL                     ; ENTRY FROM ICOMP, PUT SIGN BIT IN CARRY
SIGNS:  SBB     A               ; A=0 IF CARRY WAS 0, A=377 IF CARRY WAS 1
        RNZ                     ; RETURN IF NUMBER WAS NEGATIVE
INRART: INR     A               ; PUT ONE IN A IF NUMBER WAS POSITIVE
        RET                     ; ALL DONE

; SGN FUNCTION (LENGTH != 2)
SGN:    FSIGN                   ; GET SIGN OF FAC IN A, FALL INTO FLOAT

; FLOAT THE SIGNED INTEGER IN A (ALTERS A,B,C,D,E,H,L)
FLOAT:  MVI     B,88H           ; SET EXPONENT CORRECTLY (octal 210 = 128 + 8)
        LXI     D,0             ; ZERO D,E
                                ; FALL INTO FLOATR

; FLOAT THE SIGNED NUMBER IN B,A,D,E (ALTERS A,B,C,D,E,H,L)
FLOATR: LXI     H,FAC           ; GET POINTER TO FAC
        MOV     C,A             ; PUT HO IN C
        MOV     M,B             ; PUT EXPONENT IN THE FAC
        MVI     B,0             ; ZERO OVERFLOW BYTE
        INX     H               ; POINT TO SIGN
        MVI     M,80H           ; ASSUME A POSITIVE NUMBER (octal 200)
        RAL                     ; PUT SIGN IN CARRY
        JMP     FADFLT          ; GO AND FLOAT THE NUMBER

; ABSOLUTE VALUE OF FAC (ALTERS A,H,L)
ABS:
        FSIGN                   ; GET THE SIGN OF FAC
        RP                      ; ALL DONE IF IT IS POSITIVE
                                ; FALL INTO NEG

; NEGATE NUMBER IN THE FAC (ALTERS A,H,L; NUMBER MUST BE PACKED)
NEG:    LXI     H,FAC-1         ; GET POINTER TO SIGN
        MOV     A,M             ; GET SIGN
        XRI     80H             ; COMPLEMENT SIGN BIT (octal 200)
        MOV     M,A             ; SAVE IT
        RET                     ; ALL DONE


; =============================================================================
; FLOATING POINT MOVEMENT ROUTINES (Pages 112-113, lines 1165-1324)
; =============================================================================
; PUT FAC ON STACK (ALTERS D,E)
PUSHF:  XCHG                    ; SAVE (HL)
        LHLD    FACLO           ; GET LO'S
        XTHL                    ; SWITCH LO'S AND RET ADDR
        PUSH    H               ; PUT RET ADDR BACK ON STACK
        LHLD    FAC-1           ; GET HO'S
        XTHL                    ; SWITCH HO'S AND RET ADDR
        PUSH    H               ; PUT RET ADDR BACK ON STACK
        XCHG                    ; GET OLD (HL) BACK
        RET                     ; ALL DONE

; MOVE NUMBER FROM MEMORY ((HL)) TO FAC (AT EXIT NUMBER IN B,C,D,E; (HL)=(HL)+4)
MOVFM:  CALL    MOVRM           ; GET NUMBER IN REGISTERS
                                ; FALL INTO MOVFR AND PUT IT IN FAC

; MOVE REGISTERS (B,C,D,E) TO FAC (ALTERS D,E)
MOVFR:  XCHG                    ; GET LO'S IN (HL)
        SHLD    FACLO           ; PUT THEM WHERE THEY BELONG
        MOV     H,B             ; GET HO'S IN (HL)
        MOV     L,C
        SHLD    FAC-1           ; PUT HO'S WHERE THEY BELONG
        XCHG                    ; GET OLD (HL) BACK
        RET                     ; ALL DONE

; MOVE FAC TO REGISTERS (B,C,D,E)
MOVRF:  LXI     H,FACLO         ; GET POINTER TO FAC
                                ; FALL INTO MOVRM

; GET NUMBER IN REGISTERS (B,C,D,E) FROM MEMORY ((HL))
MOVRM:  MOV     E,M             ; GET LO
        INX     H               ; POINT TO MO
        MOV     D,M             ; GET MO
        INX     H               ; POINT TO HO
        MOV     C,M             ; GET HO
        INX     H               ; POINT TO EXPONENT
        MOV     B,M             ; GET EXPONENT
INXHRT: INX     H               ; SET POINTER TO BEGINNING OF NEXT NUMBER
        RET                     ; ALL DONE

; MOVE NUMBER FROM FAC TO MEMORY ((HL))
MOVMF:  LXI     D,FACLO         ; GET POINTER TO FAC
                                ; FALL INTO MOVE

; MOVE NUMBER FROM (DE) TO (HL) (EXITS WITH (DE)=(DE)+4, (HL)=(HL)+4)
MOVE:   MVI     B,4             ; SET COUNTER
MOVE1:  LDAX    D               ; GET WORD, ENTRY FROM VMOVMF
        MOV     M,A             ; PUT IT WHERE IT BELONGS
        INX     D               ; INCREMENT POINTERS TO NEXT WORD
        INX     H
        DCR     B               ; SEE IF DONE
        JNZ     MOVE1
        RET

; UNPACK THE FAC AND THE REGISTERS
; RESTORES HIDDEN BIT 7 IN BOTH AND PUTS COMPLEMENT OF FAC SIGN IN FAC+1
UNPACK: LXI     H,FAC-1         ; POINT TO HO AND SIGN
        MOV     A,M             ; GET HO AND SIGN
        PUSH    PSW             ; SAVE SIGN
        ORI     80H             ; RESTORE THE HIDDEN ONE (octal 200)
        MOV     M,A             ; SAVE HO
        POP     PSW             ; GET SIGN
        XRA     M               ; GET COMPLEMENT OF SIGN IN MSB
        INX     H               ; POINT TO TEMPORARY SIGN BYTE
        INX     H
        MOV     M,A             ; SAVE COMPLEMENT OF SIGN
        MOV     A,C             ; GET HO AND SIGN OF THE REGISTERS
        PUSH    PSW             ; SAVE SIGN
        ORI     80H             ; RESTORE THE HIDDEN ONE (octal 200)
        MOV     C,A             ; SAVE THE HO
        POP     PSW             ; GET THE SIGN BACK
        XRA     M               ; COMPARE SIGN OF FAC AND SIGN OF REGISTERS
        RET                     ; ALL DONE


; =============================================================================
; COMPARE TWO NUMBERS (Pages 114-115, lines 1325-1432)
;   A =  1  IF ARG < FAC
;   A =  0  IF ARG = FAC
;   A = -1 (0FFH) IF ARG > FAC
; =============================================================================
FCOMP:  MOV     A,B             ; CHECK IF ARG IS ZERO
        ORA     A
        JZ      SIGN
        LXI     H,FCOMPS        ; THE JUMP TO FCOMPS WHEN WE ARE DONE
        PUSH    H               ; PUT THE ADDRESS ON THE STACK
        FSIGN                   ; CHECK IF FAC IS ZERO
        MOV     A,C             ; IF IT IS, RESULT IS MINUS THE SIGN OF ARG
        RZ                      ; IT IS
        LXI     H,FAC-1         ; POINT TO SIGN OF FAC
        XRA     M               ; SEE IF THE SIGNS ARE THE SAME
        MOV     A,C             ; IF THEY ARE DIFFERENT, RESULT IS SIGN OF ARG
        RM                      ; THEY ARE DIFFERENT
        CALL    FCOMP2          ; CHECK THE REST OF THE NUMBER
FCOMPD: RAR                     ; NUMBERS ARE DIFFERENT, CHANGE SIGN IF
        XRA     C               ; BOTH NUMBERS ARE NEGATIVE
        RET                     ; GO SET UP A

FCOMP2: INX     H               ; POINT TO EXPONENT
        MOV     A,B             ; GET EXPONENT OF ARG
        CMP     M               ; COMPARE THE TWO
        RNZ                     ; NUMBERS ARE DIFFERENT
        DCX     H               ; POINT TO HO
        MOV     A,C             ; GET HO OF ARG
        CMP     M               ; COMPARE WITH HO OF FAC
        RNZ                     ; THEY ARE DIFFERENT
        DCX     H               ; POINT TO MO
        MOV     A,D             ; GET MO OF ARG
        CMP     M               ; COMPARE WITH MO OF FAC
        RNZ                     ; THE NUMBERS ARE DIFFERENT
        DCX     H               ; POINT TO LO OF FAC
        MOV     A,E             ; GET LO OF ARG
        SUB     M               ; SUBTRACT LO OF FAC
        RNZ                     ; NUMBERS ARE DIFFERENT
        POP     H               ; NUMBERS ARE THE SAME, DON'T SCREW UP STACK
        POP     H
        RET                     ; ALL DONE


; =============================================================================
; CONVERSION ROUTINES: INTEGER, SINGLE AND DOUBLE PRECISION (LENGTH == 2)
; (Page 116, lines 1433-1523)
; =============================================================================

; =============================================================================
; GREATEST INTEGER FUNCTION (Pages 117-118, lines 1524-1686)
; =============================================================================
; QUICK GREATEST INTEGER FUNCTION: LEAVES INT(FAC) IN C,D,E (SIGNED)
; ASSUMES FAC .LT. 2^23 = 8388608, EXPONENT OF FAC IS IN A
QINT:   MOV     B,A             ; ZERO B,C,D,E IN CASE THE NUMBER IS ZERO
        MOV     C,A
        MOV     D,A
        MOV     E,A
        ORA     A               ; SET CONDITION CODES
        RZ                      ; IT IS ZERO, WE ARE DONE
        PUSH    H               ; SAVE (HL)
        CALL    MOVRF           ; GET NUMBER IN THE REGISTERS
        CALL    UNPACK          ; UNPACK THE NUMBER
        XRA     M               ; GET SIGN OF NUMBER
        MOV     H,A             ; DON'T LOSE IT
        CM      QINTA           ; SUBTRACT 1 FROM LO IF NUMBER IS NEGATIVE
        MVI     A,98H           ; SEE HOW MANY WE HAVE TO SHIFT TO CHANGE (octal 230 = 128+24)
        SUB     B               ; NUMBER TO AN INTEGER
        CALL    SHIFTR          ; SHIFT NUMBER TO GET RID OF FRACTIONAL BITS
        MOV     A,H             ; GET SIGN
        RAL                     ; PUT SIGN IN CARRY SO IT WILL NOT BE CHANGED
        CC      ROUNDA          ; IF NUMBER WAS NEGATIVE, ADD ONE
        MVI     B,0             ; FORGET THE BITS WE SHIFTED OUT
        CC      NEGR            ; NEGATE NUMBER IF IT WAS NEGATIVE BECAUSE WE WANT SIGNED MANTISSA
        POP     H               ; GET OLD (HL) BACK
        RET                     ; ALL DONE

QINTA:  DCX     D               ; SUBTRACT ONE FROM C,D,E
        MOV     A,D             ; WE HAVE TO SUBTRACT ONE FROM C IF D AND E ARE BOTH ALL ONES
        ANA     E
        INR     A               ; SEE IF BOTH WERE -1
        RNZ                     ; THEY WERE NOT, WE ARE DONE
        DCR     C               ; THEY WERE, SUBTRACT ONE FROM C
        RET                     ; ALL DONE

; GREATEST INTEGER FUNCTION (INT)
INT:    LXI     H,FAC           ; GET EXPONENT
        MOV     A,M
        CPI     98H             ; SEE IF NUMBER HAS ANY FRACTIONAL BITS? (octal 230)
        LDA     FACLO           ; THE ONLY GUY WHO NEEDS THIS DOESN'T CARE ABOUT THE SIGN
        RNC                     ; IT DOES NOT
        MOV     A,M             ; GET EXPONENT BACK
        CALL    QINT            ; IT DOES, SHIFT THEM OUT
        MVI     M,98H           ; CHANGE EXPONENT SO IT WILL BE CORRECT AFTER NORMALIZATION
        MOV     A,E             ; GET LO
        PUSH    PSW             ; SAVE IT
        MOV     A,C             ; NEGATE NUMBER IF IT IS NEGATIVE
        RAL                     ; PUT SIGN IN CARRY
        CALL    FADFLT          ; REFLOAT NUMBER
POPPRT: POP     PSW             ; GET LO BACK
        RET                     ; ALL DONE


; =============================================================================
; INTEGER ARITHMETIC ROUTINES (Pages 119-121, lines 1687-1937)
; =============================================================================
; TWO BYTE UNSIGNED INTEGER MULTIPLY: (HL) := (BC) * (DE)
; (A, D, E, H, L ARE CHANGED)
UMULT:  LXI     H,0             ; ZERO PRODUCT REGISTERS
        MOV     A,B             ; CHECK IF (BC) IS ZERO
        ORA     C               ; IF SO, JUST RETURN, (HL) IS ALREADY ZERO
        RZ                      ; THIS IS DONE FOR SPEED
        MVI     A,10H           ; SET UP A COUNT (octal 20 = 16)
UMULT1: DAD     H               ; ROTATE (HL) LEFT ONE
        JC      BSERR           ; CHECK FOR OVERFLOW, IF SO BAD SUBSCRIPT ERROR
        XCHG                    ; ROTATE (DE) LEFT ONE
        DAD     H
        XCHG
        JNC     UMULT2          ; ADD IN (BC) IF HO WAS 1
        DAD     B
        JC      BSERR           ; CHECK FOR OVERFLOW
UMULT2: DCR     A               ; SEE IF DONE
        JNZ     UMULT1
        RET                     ; ALL DONE

; =============================================================================
; FLOATING POINT INPUT ROUTINE (Pages 125-129, lines 2312-2698)
; (HL) POINTS TO FIRST CHARACTER (ALSO IN A). RESULT LEFT IN FAC.
; =============================================================================
FIN:
; IF WE ARE CALLED BY VAL, THE SIGNS MAY NOT BE CRUNCHED
        CPI     '-'             ; SEE IF NUMBER IS NEGATIVE
        PUSH    PSW             ; SAVE SIGN
        JZ      FIN1            ; IGNORE MINUS SIGN
        CPI     '+'             ; IGNORE A LEADING SIGN
        JZ      FIN1
        DCX     H               ; SET CHARACTER POINTER BACK ONE
FIN1:
        CALL    ZERO            ; CLEAR FAC
        MOV     B,A             ; CLEAR FLAGS: B=DECIMAL PLACE COUNT
        MOV     D,A             ; D=SIGN OF EXPONENT
        MOV     E,A             ; E=EXPONENT
        CMA
        MOV     C,A             ; C="." FLAG (0FFH = NO DECIMAL POINT SEEN)
FINC:   CHRGET                  ; GET THE NEXT DIGIT, DECIMAL POINT OR "E"
        JC      FINDIG          ; DO WE HAVE A DIGIT?
        CPI     '.'             ; TEST FOR DECIMAL POINT
        JZ      FINDP
        CPI     'E'             ; CHECK FOR BEGINNING OF EXPONENT
        JNZ     FINE            ; "NONE OF THE ABOVE" SO END OF NUMBER
        CHRGET                  ; CHECK FOR SIGN OF EXPONENT
        PUSH    H               ; SAVE TEXT POINTER
        LXI     H,FINEC         ; PUT FINEC ON STACK SO WE CAN JUMP TO IT IN LESS BYTES
        XTHL
        DCR     D               ; SET SIGN OF EXPONENT FLAG
        CPI     MINUTK          ; NEGATIVE EXPONENT?
        RZ
        CPI     '-'
        RZ
        INR     D               ; NO, RESET FLAG
        CPI     '+'
        RZ
        CPI     PLUSTK          ; IGNORE "+"
        RZ
        POP     PSW             ; GET FINEC OFF STACK
        DCX     H               ; CHECK IF LAST CHARACTER WAS A DIGIT
FINEC:  CHRGET                  ; GET NEXT CHARACTER
        JC      FINEDG          ; IS IT A DIGIT?
        INR     D               ; NO, EXPONENT ALL IN
        JNZ     FINE            ; SET ITS SIGN
        XRA     A
        SUB     E
        MOV     E,A
FINDP:  INR     C               ; MAKE SURE C IS NOT 377 (DECIMAL POINT!! SET FLAG)
        JZ      FINC            ; CONTINUE SCANNING CHARACTERS
                                ; WE DON'T WANT TWO SO END OF NUMBER
FINE:   PUSH    H               ; SAVE POINTER FOR LATER
        MOV     A,E             ; EXPONENT = EXPONENT - # OF DECIMAL PLACES
        SUB     B
FINE2:  CP      FINMUL          ; MULTIPLY BY TEN IF EXPONENT IS POSITIVE
        JP      FINE3           ; DIVIDE BY TEN IF EXPONENT IS NEGATIVE
        PUSH    PSW             ; SAVE EXPONENT
        CALL    DIV10           ; DIVIDE NUMBER BY TEN
        POP     PSW             ; GET EXPONENT
        INR     A               ; INCREMENT IT
FINE3:  JNZ     FINE2           ; DO AGAIN IF WE ARE NOT DONE
        POP     D               ; GET CHARACTER POINTER
        POP     PSW             ; GET SIGN
        CZ      NEG             ; NEGATE IF NECESSARY
        XCHG                    ; GET CHARACTER POINTER IN (HL)
        RET                     ; ALL DONE


; THIS SUBROUTINE MULTIPLIES BY TEN ONCE (RETURNS IF EXPONENT IS ZERO)
FINMUL: RZ
FINMLT: PUSH    PSW             ; SAVE EXPONENT, ENTRY FROM FOUT
        CALL    MUL10           ; MULTIPLY BY TEN
        POP     PSW             ; GET EXPONENT
DCRART: DCR     A               ; DECREMENT IT
        RET                     ; ALL DONE


; PACK THE NEXT DIGIT OF THE NUMBER INTO THE FAC
FINDIG:
        PUSH    D               ; DIGITS: SAVE EXPONENT INFORMATION
        MOV     D,A             ; PROTECT DIGIT FROM BELOW
        MOV     A,B             ; INCREMENT DECIMAL PLACE COUNT IF PAST DECIMAL POINT
        ADC     C
        MOV     B,A
        PUSH    B               ; SAVE NECESSARY DATA
        PUSH    H
        PUSH    D               ; SAVE DIGIT
        CALL    MUL10           ; MULTIPLY OLD NUMBER BY 10
        POP     PSW             ; GET NEXT DIGIT
        SUI     '0'             ; SUBTRACT OFF ASCII CODE
        CALL    FINLOG          ; ADD IN NEXT DIGIT
        POP     H               ; RECALL DATA
        POP     B
        POP     D
        JMP     FINC            ; GET NEXT CHARACTER


; SUBROUTINE FOR FIN, LOG
FINLOG: CALL    PUSHF           ; SAVE FAC ON STACK
        CALL    FLOAT           ; CONVERT A TO A FLOATING POINT NUMBER
        JMP     FADDT           ; ADD IT IN

; PACK THE NEXT DIGIT OF THE EXPONENT (NOTE: EXPONENT OVERFLOW IS NOT CHECKED)
FINEDG: MOV     A,E             ; MULTIPLY EXPONENT BY 10
        RLC                     ; FIRST BY 4
        RLC
        ADD     E               ; ADD 1 TO MAKE 5
        RLC                     ; NOW DOUBLE TO GET 10
        ADD     M               ; ADD IT IN
        SUI     '0'             ; SUBTRACT OFF ASCII CODE
        MOV     E,A             ; STORE EXPONENT
        JMP     FINEC           ; CONTINUE

; =============================================================================
; FLOATING POINT OUTPUT ROUTINE (Pages 129-137, lines 2699-3552)
; =============================================================================
INPRT:  PUSH    H               ; SAVE LINE NUMBER
        LXI     H,INTXT         ; PRINT " IN " MESSAGE
        CALL    STROUT
        POP     H               ; FALL INTO LINPRT

; PRINT THE 2 BYTE NUMBER IN H,L (ALTERS ALL REGISTERS)
LINPRT:
        XCHG                    ; SET UP REGISTERS FOR FLOATR
        XRA     A
        MVI     B,98H           ; (octal 230 = 128+24)
        CALL    FLOATR          ; CONVERT TO FLOATING POINT
        LXI     H,STROUI        ; PRINT STRING ADDRESS ON STACK SO WE WILL RETURN TO IT
        PUSH    H               ; AND DO AN "INX H" TO GET RID OF LEADING SPACE
                                ; FALL INTO FOUT

; FLOATING OUTPUT OF FAC (LENGTH != 2) (Pages 129-132, lines 2742-2994)
FOUT:   LXI     H,FBUFFR        ; GET BEGINNING OF CHARACTER BUFFER
        PUSH    H               ; SAVE IT FOR WHEN WE RETURN
        FSIGN                   ; GET SIGN OF NUMBER
        MVI     M,' '           ; PRINT SPACE IF POSITIVE
        JP      FOUT1
        MVI     M,'-'           ; PRINT A MINUS SIGN IF NEGATIVE
FOUT1:  INX     H               ; INCREMENT POINTER TO NEXT CHARACTER POSITION
        MVI     M,'0'           ; PUT A ZERO IN BUFFER IN CASE NUMBER=0
        JZ      FOUT19          ; DO IT IF THE NUMBER IS ZERO
        PUSH    H               ; SAVE BUFFER POINTER
        CM      NEG             ; NEGATE NUMBER IF NEGATIVE
        XRA     A               ; PUT TEN'S EXPONENT COUNT ON STACK
        PUSH    PSW
        CALL    FOUTCB          ; SEE IF NUMBER IS TOO BIG OR TOO SMALL
FOUT3:  MOVRI   91H, 43H, 4FH, 0F8H     ; IS NUMBER .LE. 99999.9499? (octal 221,103,117,370)
        CALL    FCOMP           ; FCOMP RETURNS 377, 0 OR 1 IN A, SO PARITY ODD IFF 1
        JPO     FOUT5           ; NO, NUMBER IS IN RANGE
        POP     PSW
        CALL    FINMLT          ; YES, MULTIPLY BY TEN TO GET IT IN RANGE
        PUSH    PSW
        JMP     FOUT3           ; SEE IF NUMBER IS NOW IN RANGE
FOUT9:  CALL    DIV10           ; NO, DIVIDE NUMBER BY TEN, IT IS TOO BIG
        POP     PSW
        INR     A               ; ADD ONE TO EXPONENT
        PUSH    PSW
        CALL    FOUTCB          ; IS NUMBER .LE. 999999.499?
FOUT5:  CALL    FADDH           ; ROUND NUMBER TO NEAREST INTEGER
        INR     A               ; MAKE A NON-ZERO (SINCE POSITIVE & NON-ZERO, HO MSB=0)
        CALL    QINT            ; GET INTEGER PART IN C,D,E
        CALL    MOVFR           ; SAVE NUMBER IN FAC
        LXI     B,0206H         ; B=2 (DECIMAL POINT COUNT FOR E), C=6 (DIGIT COUNT) (octal 2*400+6)
        POP     PSW             ; GET EXPONENT
        ADD     C               ; SHOULD NUMBER BE PRINTED IN E NOTATION?
        JM      FOUT6           ; YES, IT IS .LT. .1
        CPI     7
        JNC     FOUT6           ; YES, IT IS .GT. 999999
        INR     A
        MOV     B,A             ; B = DECIMAL POINT COUNT
        MVI     A,1             ; SET FIXED POINT FLAG, EXPONENT IS ZERO
FOUT6:  DCR     A               ; E NOTATION: ADD 5 TO ORIGINAL EXPONENT
        POP     H               ; GET BUFFER POINTER FROM STACK
        PUSH    PSW             ; SAVE EXPONENT FOR LATER
        LXI     D,FOUTBL        ; STORE LOC OF LARGEST POWER OF TEN
FOUT8:  DCR     B               ; SEE IF IT IS TIME TO PRINT A DECIMAL POINT
        MVI     M,'.'           ; PUT A DECIMAL POINT IN THE BUFFER
        CZ      INXHRT          ; INCREMENT THE BUFFER POINTER IF IT IS TIME
        PUSH    B               ; SAVE FLAGS
        PUSH    H               ; SAVE CHARACTER POINTER
        PUSH    D               ; SAVE POWER OF TEN POINTER
        CALL    MOVRF           ; GET NUMBER IN C,D,E
        POP     H               ; GET POWER OF TEN POINTER
        MVI     B,'0'-1         ; B = NEXT DIGIT TO BE PRINTED
FOUT10: INR     B               ; ADD ONE TO DIGIT
        MOV     A,E             ; SUBTRACT LO
        SUB     M
        MOV     E,A
        INX     H               ; POINT TO NEXT BYTE OF POWER OF TEN
        MOV     A,D             ; SUBTRACT MO
        SBB     M
        MOV     D,A
        INX     H
        MOV     A,C             ; SUBTRACT HO
        SBB     M
        MOV     C,A
        DCX     H               ; POINT TO BEGINNING OF POWER OF TEN
        DCX     H
        JNC     FOUT10          ; SUBTRACT AGAIN IF RESULT WAS POSITIVE
        CALL    FADDA           ; IT WASN'T, ADD POWER OF TEN BACK IN
        INX     H               ; INCREMENT POINTER TO NEXT POWER OF TEN
        CALL    MOVFR           ; SAVE C,D,E IN FAC
        XCHG                    ; GET POWER OF TEN POINTER IN (DE)
        POP     H               ; GET BUFFER POINTER
        MOV     M,B             ; PUT CHARACTER IN BUFFER
        INX     H               ; INCREMENT BUFFER POINTER
        POP     B               ; GET COUNTERS OFF STACK
        DCR     C               ; WAS THAT THE LAST DIGIT?
        JNZ     FOUT8           ; DO MORE IF NOT
        DCR     B               ; SEE IF DECIMAL POINT GOES AFTER LAST DIGIT
        JZ      FOUT12          ; IT DOES, WE HAVE NO ZEROS TO SUPPRESS
FOUT11: DCX     H               ; GO BACK TO LAST CHARACTER
        MOV     A,M             ; GET IT
        CPI     '0'             ; IGNORE TRAILING ZEROS
        JZ      FOUT11
        CPI     '.'             ; IGNORE DECIMAL POINT BEFORE TRAILING ZEROS
        CNZ     INXHRT          ; IF NO DP, MOVE POINTER TO NEXT POSITION
FOUT12: POP     PSW             ; GET DECIMAL EXPONENT
        JZ      FOUT17          ; RETURN IF NUMBER WAS IN FIXED POINT FORMAT
        MVI     M,'E'           ; PUT AN "E" IN THE BUFFER
        INX     H               ; PUT SIGN OF EXPONENT IN BUFFER
        MVI     M,'+'           ; A PLUS IF POSITIVE
        JP      FOUT14
        MVI     M,'-'           ; A MINUS IF NEGATIVE
        CMA                     ; NEGATE EXPONENT
        INR     A
FOUT14: MVI     B,'0'-1         ; INITIALIZE TEN'S DIGIT COUNT
FOUT15: INR     B               ; INCREMENT DIGIT
        SUI     10              ; SUBTRACT TEN (octal 12)
        JNC     FOUT15          ; DO IT AGAIN IF RESULT WAS POSITIVE
        ADI     '0'+10          ; ADD BACK IN TEN AND CONVERT TO ASCII (octal "0"+12)
        INX     H
        MOV     M,B             ; PUT TEN'S DIGIT OF EXPONENT IN BUFFER
FOUT19: INX     H               ; WHEN WE JUMP TO HERE, A IS ZERO
        MOV     M,A             ; PUT ONE'S DIGIT IN BUFFER
        INX     H               ; INCREMENT POINTER
FOUT17: MOV     M,C             ; PUT ZERO AT END OF BUFFER
        POP     H               ; EXIT WITH (HL) POINTING TO STRING
        RET                     ; ALL DONE

; SEE IF FAC .LE. 999999.499
FOUTCB: MOVRI   94H, 74H, 23H, 0F7H     ; COMPARE NUMBER WITH CONSTANT (octal 224,164,043,367)
        CALL    FCOMP
        POP     H               ; GET RETURN ADDRESS OFF STACK
        JPO     FOUT9           ; NUMBER TOO BIG, DIVIDE BY TEN
        PCHL                    ; NUMBER OK, RETURN

; CONSTANTS FOR FOUT
FHALF:  DB      00H, 00H, 00H, 80H      ; 1/2 (octal 000,000,000,200) (ALSO USED BY SQR,SIN,COS)
; POWER OF TEN TABLE (24-bit little-endian unsigned)
FOUTBL: DB      0A0H, 86H, 01H          ; 100000 (octal 240,206,001)
        DB      10H, 27H, 00H           ; 10000  (octal 020,047,000)
        DB      0E8H, 03H, 00H          ; 1000   (octal 350,003,000)
        DB      64H, 00H, 00H           ; 100    (octal 144,000,000)
        DB      0AH, 00H, 00H           ; 10     (octal 012,000,000)
        DB      01H, 00H, 00H           ; 1      (octal 001,000,000)


; =============================================================================
; EXPONENTIATION AND THE SQUARE ROOT FUNCTION (Pages 138-139, lines 3553-3692)
; =============================================================================
; SUBROUTINE FOR FPWR, ATN
PSHNEG: LXI     H,NEG           ; GET THE ADDRESS OF NEG
        XTHL                    ; SWITCH RET ADDR AND ADDR OF NEG
        PCHL                    ; RETURN, THE ADDRESS OF NEG IS ON THE STACK

; SQUARE ROOT FUNCTION (8K): SQR(X) = X^.5
SQR:    CALL    PUSHF           ; SAVE ARG
        LXI     H,FHALF         ; GET 1/2
        CALL    MOVFM           ; SQR(X) = X^.5
FPWRT:  POPR                    ; GET ARG IN REGISTERS, ENTRY TO FPWR IF ARG ON STACK
                                ; FALL INTO FPWR

; EXPONENTIATION --- X^Y
; X^0 = 1, 0^0 = 1, 0^Y = 0
FPWR:   FSIGN                   ; SEE IF Y IS ZERO
        JZ      EXP             ; IT IS, RESULT IS ONE (EXP(0) = 1)
        MOV     A,B             ; SEE IF X IS ZERO
        ORA     A
        JZ      ZERO0           ; IT IS, RESULT IS ZERO
        PUSHR                   ; SAVE X ON STACK
        MOV     A,C             ; CHECK THE SIGN OF X
        ORI     7FH             ; TURN THE ZERO FLAG OFF (octal 177)
        CALL    MOVRF           ; GET Y IN THE REGISTERS
        JP      FPWR1           ; NO PROBLEMS IF X IS POSITIVE
        PUSH    B               ; SAVE Y
        CALL    INT             ; SEE IF Y IS AN INTEGER
        POPR                    ; GET Y BACK
        PUSH    PSW             ; SAVE LO OF INT FOR EVEN AND ODD INFORMATION
        CALL    FCOMP           ; SEE IF WE HAVE AN INTEGER
        POP     H               ; GET EVEN-ODD INFORMATION
        MOV     A,H             ; PUT EVEN-ODD FLAG IN CARRY
        RAR
FPWR1:  POP     H               ; GET X BACK IN FAC
        SHLD    FAC-1           ; STORE HO'S
        POP     H               ; GET LO'S OFF STACK
        SHLD    FACLO           ; STORE THEM IN FAC
        CC      PSHNEG          ; NEGATE NUMBER AT END IF Y WAS ODD
        CZ      NEG             ; NEGATE THE NEGATIVE NUMBER (X)
FPWR2:  PUSHR                   ; SAVE Y AGAIN
        CALL    LOG             ; COMPUTE EXP(Y*LOG(X))
        POPR                    ; IF X WAS NEGATIVE AND Y NOT AN INTEGER THEN
        CALL    FMULT           ; LOG WILL BLOW HIM OUT OF THE WATER
                                ; FALL INTO EXP

; =============================================================================
; EXPONENTIAL FUNCTION (Pages 139-140, lines 3693-3803)
; EXP(X) = 2^(X*LOG2(E)) = 2^INT(Y) * P(LN(2)*(INT(Y)+1-Y))
; =============================================================================
EXP:    CALL    PUSHF           ; SAVE ARGUMENT
        MOVRI   81H, 38H, 0AAH, 3BH     ; GET LOG2(E) (octal 201,070,252,073)
        CALL    FMULT           ; INT(ARG/LN(2)) = INT(ARG*LOG2(E))
        LDA     FAC             ; CARRY=0 IF FAC IS TOO BIG
        CPI     88H             ; I.E. IF ABS(FAC) .GE. 128 (octal 210)
        JNC     MLOVEX          ; IT IS TOO BIG
        CALL    INT             ; IS ARGUMENT TOO BIG?
        ADI     80H             ; CHECK FOR OVERFLOW (octal 200)
        ADI     2
        JC      MLOVEX          ; WE HAVE OVERFLOW!!
        PUSH    PSW             ; SAVE SCALE FACTOR
        LXI     H,FONE          ; ADD ONE TO THE NUMBER
        CALL    FADDS
        CALL    MULLN2          ; MULTIPLY BY LN(2)
        POP     PSW             ; GET SCALE FACTOR OFF STACK
        POPR                    ; GET ARGUMENT
        PUSH    PSW             ; PUT SCALE FACTOR BACK ON STACK
        CALL    FSUB            ; SUBTRACT ORIGINAL ARG
        CALL    NEG
        LXI     H,EXPCON        ; EVALUATE THE APPROXIMATION POLYNOMIAL
        CALL    POLY
        LXI     D,0             ; MULTIPLY BY 2^(B-1) INSTEAD OF JUST
        POP     B               ; ADDING IT TO THE EXPONENT SO FMULT
        MOV     C,D             ; WILL CHECK FOR EXPONENT OVERFLOW
        JMP     FMULT

; CONSTANTS FOR EXP (Original octal values in comments)
EXPCON: DB      08H                     ; DEGREE (octal 10)
        DB      40H, 2EH, 94H, 74H      ; -.0001413161 (100,056,224,164)
        DB      70H, 4FH, 2EH, 77H      ;  .001329882  (160,117,056,167)
        DB      6EH, 02H, 88H, 7AH      ; -.00830136   (156,002,210,172)
        DB      0E6H, 0A0H, 2AH, 7CH    ;  .04165735   (346,240,052,174)
        DB      50H, 0AAH, 0AAH, 7EH    ; -.1666653    (120,252,252,176)
        DB      0FFH, 0FFH, 7FH, 7FH    ;  .4999999    (377,377,177,177)
        DB      00H, 00H, 80H, 81H      ; -1.0         (000,000,200,201)
        DB      00H, 00H, 00H, 81H      ;  1.0         (000,000,000,201)

; =============================================================================
; POLYNOMIAL EVALUATOR (Page 141, lines 3804-3870)
; =============================================================================
; EVALUATE P(X^2)*X (POINTER TO DEGREE+1 IN (HL), CONSTANTS IN REVERSE ORDER)
POLYX:  CALL    PUSHF           ; SAVE X
        LXI     D,FMULTT        ; PUT ADDRESS OF FMULTT ON STACK SO WHEN WE
        PUSH    D               ; RETURN WE WILL MULTIPLY BY X
        PUSH    H               ; SAVE CONSTANT POINTER
        CALL    MOVRF           ; SQUARE X
        CALL    FMULT
        POP     H               ; GET CONSTANT POINTER, FALL INTO POLY

; EVALUATE P(X) = C0 + C1*X + C2*X^2 + ... + C(N)*X^N
POLY:   CALL    PUSHF           ; SAVE X
        MOV     A,M             ; GET DEGREE
        INX     H               ; INCREMENT POINTER TO FIRST CONSTANT
        CALL    MOVFM           ; MOVE FIRST CONSTANT TO FAC
        DB      06H             ; "MVI B," OVER NEXT BYTE (XWD 1000,006)
POLY1:  POP     PSW             ; GET DEGREE
        POPR                    ; GET X
        DCR     A               ; ARE WE DONE?
        RZ                      ; YES, RETURN
        PUSHR                   ; NO, SAVE X
        PUSH    PSW             ; SAVE DEGREE
        PUSH    H               ; SAVE CONSTANT POINTER
        CALL    FMULT           ; EVALUATE THE POLY, MULTIPLY BY X
        POP     H               ; GET LOCATION OF CONSTANTS
        CALL    MOVRM           ; GET CONSTANT
        PUSH    H               ; STORE LOCATION OF CONSTANTS
        CALL    FADD            ; ADD IN CONSTANT
        POP     H               ; MOVE CONSTANT POINTER TO NEXT CONSTANT
        JMP     POLY1           ; SEE IF DONE

; =============================================================================
; PSEUDO-RANDOM NUMBER GENERATOR (Pages 141-142, lines 3871-3953)
;   ARG = 0  : RETURN LAST RANDOM NUMBER
;   ARG < 0  : START NEW SEQUENCE USING ARGUMENT
;   ARG > 0  : COMPUTE NEXT RANDOM NUMBER IN SEQUENCE
; =============================================================================
RND:
        FSIGN                   ; GET SIGN OF ARG
        JM      RND1            ; START NEW SEQUENCE IF NEGATIVE
        LXI     H,RNDX          ; GET LAST NUMBER GENERATED
        CALL    MOVFM
        RZ                      ; RETURN LAST NUMBER GENERATED IF ZERO
        CALL    MOVRM
        CALL    FMULT
        MOVRI   68H, 28H, 0B1H, 46H     ; ADD IN CONSTANT OF ORDER 2^(-24) (octal 150,050,261,106)
        CALL    FADD
RND1:   CALL    MOVRF           ; SWITCH HO AND LO BYTES
        MOV     A,E             ; GET LO
        MOV     E,C             ; PUT HO IN LO BYTE
        MOV     C,A             ; PUT LO IN HO BYTE
        MVI     M,80H           ; MAKE RESULT POSITIVE (octal 200)
        DCX     H               ; GET POINTER TO EXPONENT
        MOV     B,M             ; PUT EXPONENT IN OVERFLOW POSITION
        MVI     M,80H           ; SET EXP SO RESULT WILL BE BETWEEN 0 AND 1 (octal 200)
        CALL    NORMAL          ; NORMALIZE THE RESULT
        LXI     H,RNDX          ; SAVE RANDOM NUMBER GENERATED FOR NEXT TIME
        JMP     MOVMF

; CONSTANTS AND STORAGE FOR RND (Original octal values in comments)
RNDX:   DB      52H, 0C7H, 4FH, 80H     ; LAST RANDOM NUMBER GENERATED (122,307,117,200)
        DB      7AH, 44H, 35H, 98H      ; RANDOM NUMBER OF ORDER 2^24  (172,104,065,230)

; =============================================================================
; SINE, COSINE AND TANGENT FUNCTIONS (Pages 142-144, lines 3954-4135)
; =============================================================================
; COSINE FUNCTION: COS(X) = SIN(X + PI/2)
COS:    LXI     H,PI2           ; ADD PI/2 TO FAC
        CALL    FADDS           ; FALL INTO SIN

; SINE FUNCTION
SIN:    CALL    PUSHF           ; DIVIDE FAC BY 2*PI
        MOVRI   83H, 49H, 0FH, 0DBH     ; 2*PI (octal 203,111,017,333)
        CALL    MOVFR           ; AFTER DIVIDING BY 2*PI, RESULT IS BETWEEN 0 AND 1
        POPR
        CALL    FDIV
        CALL    PUSHF           ; DISREGARD INTEGER PART SINCE SIN IS PERIODIC WITH 2*PI
        CALL    INT
        POPR
        CALL    FSUB
        LXI     H,FR4           ; SEE WHAT QUADRANT WE ARE IN
        CALL    FSUBS
        FSIGN
        STC                     ; SET QUADRANT I FLAG
        JP      SIN1            ; FIRST QUADRANT, GET BACK ORIGINAL X
        CALL    FADDH           ; ADD 1/2
        FSIGN
        ORA     A               ; CLEAR CARRY
SIN1:   PUSH    PSW             ; SAVE QUADRANT FLAG
        CP      NEG             ; NEGATE IF IN QUADRANTS I, II OR III
        LXI     H,FR4           ; ADD 1/4, IN QUADRANTS II, III
        CALL    FADDS
        POP     PSW             ; GET QUADRANT FLAG
        CNC     NEG             ; NEGATE IF IN QUADRANTS II, III OR IV
        LXI     H,SINCON        ; CALCULATE THE SIN BY EVALUATING APPROX POLYNOMIAL
        JMP     POLYX

; CONSTANTS FOR SIN, COS (Original octal values in comments)
PI2:    DB      0DBH, 0FH, 49H, 81H     ; PI/2 (333,017,111,201)
FR4:    DB      00H, 00H, 00H, 7FH      ; 1/4  (000,000,000,177)
SINCON:
        DB      5                       ; DEGREE
        DB      0BAH, 0D7H, 1EH, 86H    ;  39.71067 (272,327,036,206)
        DB      64H, 26H, 99H, 87H      ; -76.57498 (144,046,231,207)
        DB      5EH, 34H, 23H, 87H      ;  81.60223 (136,064,043,207)
        DB      0E0H, 5DH, 0A5H, 86H    ; -41.34168 (340,135,245,206)
        DB      0DAH, 0FH, 49H, 83H     ;   6.283185 (332,017,111,203)

; TANGENT FUNCTION: TAN(X) = SIN(X) / COS(X)
TAN:    CALL    PUSHF           ; SAVE ARG
        CALL    SIN             ; TAN(X) = SIN(X)/COS(X)
        POP     B               ; GET X OFF STACK
        POP     H
        CALL    PUSHF           ; PUSHF SMASHES (DE)
        XCHG                    ; GET LO'S WHERE THEY BELONG
        CALL    MOVFR
        CALL    COS
        JMP     FDIVT

; =============================================================================
; ARCTANGENT FUNCTION (Pages 144-145, lines 4136-4216)
; =============================================================================
ATN:    FSIGN                   ; SEE IF ARG IS NEGATIVE
        CM      PSHNEG          ; IF ARG IS NEGATIVE, USE ARCTAN(X) = -ARCTAN(-X)
        CM      NEG
        LDA     FAC             ; SEE IF FAC .GT. 1
        CPI     81H             ; (octal 201)
        JC      ATN2
        LXI     B,8100H         ; GET THE CONSTANT 1 (octal 201*400)
        MOV     D,C
        MOV     E,C
        CALL    FDIV            ; COMPUTE RECIPROCAL: ARCTAN(X) = PI/2 - ARCTAN(1/X)
        LXI     H,FSUBS         ; PUT FSUBS ON THE STACK SO WE WILL RETURN TO IT
        PUSH    H               ; AND SUBTRACT THE RESULT FROM PI/2
ATN2:   LXI     H,ATNCON        ; EVALUATE APPROXIMATION POLYNOMIAL
        CALL    POLYX
        LXI     H,PI2           ; GET POINTER TO PI/2 IN CASE WE HAVE TO SUBTRACT FROM PI/2
        RET

; CONSTANTS FOR ATN (Original octal values in comments)
ATNCON: DB      09H                     ; DEGREE (octal 11)
        DB      4AH, 0D7H, 3BH, 78H     ;  .002866226 (112,327,073,170)
        DB      02H, 6EH, 84H, 7BH      ; -.01616574  (002,156,204,173)
        DB      0FEH, 0C1H, 2FH, 7CH    ;  .04290961  (376,301,057,174)
        DB      74H, 31H, 9AH, 7DH      ; -.07528964  (164,061,232,175)
        DB      84H, 3DH, 5AH, 7DH      ;  .1065626   (204,075,132,175)
        DB      0C8H, 7FH, 91H, 7EH     ; -.142089    (310,177,221,176)
        DB      0E4H, 0BBH, 4CH, 7EH    ;  .1999355   (344,273,114,176)
        DB      6CH, 0AAH, 0AAH, 7FH    ; -.3333315   (154,252,252,177)
        DB      00H, 00H, 00H, 81H      ;  1.0        (000,000,000,201)

; =============================================================================
; SYSTEM INITIALIZATION CODE (Pages 145-151, lines 4217-4827)
; (RADIX 10 in original F4.MAC; loaded at the end of BASIC, overwritten by program)
; =============================================================================
INITSA: DS      10
INITAT: LXI     H,AUTTXT
        CALL    STROUT
INIT:
        IF REALIO NE 0
        IN      1               ; IGNORE GARBAGE CHARACTER IN INTERFACE
        IN      0FFH            ; SEE WHAT KIND OF I/O HE IS (ALTAIR SENSE SWITCHES)
        ANI     40H             ; IS HE FUNNY TTY (88-2SIO / REV 0)? (^O100)
        JZ      NOTSIO
        LXI     H,0CA20H        ; FUNIO = JZ (0CAH) + MASK 20H (^O40)
        SHLD    CNLCA2+2
        MVI     H,0C8H          ; RZ (^O310)
        SHLD    CNLCA3+2
        MVI     H,0C4H          ; SUBSTITUTE "CNZ" (^O304)
        SHLD    CNLCA4+2
        LXI     H,0CA02H        ; FUNIO = JZ (0CAH) + MASK 02H
        SHLD    CNLCA1+2
NOTSIO: IN      0FFH            ; SENSE SWITCHES
        ANI     20H             ; IS HE 88-PIO? (^O40)
        JZ      NOTPIO
        LXI     H,0CA02H        ; FUNIO = JZ (0CAH) + MASK 02H
        SHLD    CNLCA2+2
        MVI     H,0C8H          ; RZ (^O310)
        SHLD    CNLCA3+2
        MVI     H,0C4H          ; CNZ (^O304)
        SHLD    CNLCA4+2
        LXI     H,0CA01H        ; FUNIO = JZ (0CAH) + MASK 01H
        SHLD    CNLCA1+2
NOTPIO:
        ENDIF
        LXI     H,65535         ; IN CASE OF ERROR MESSAGE
        SHLD    CURLIN
        LXI     H,TSTACK        ; SET UP TEMP STACK
        SPHL
        SHLD    STKTOP
        IF CONTRW NE 0
        XRA     A
        STA     CNTWFL
        ENDIF
        CALL    CRDO            ; TYPE A CR
        LXI     H,TEMPST
        SHLD    TEMPPT
        IF REALIO NE 0
        LXI     H,MEMORY        ; ASK HOW MUCH MEMORY AVAILABLE
        CALL    STROUT          ; CALL THE STRING PRINTER
        CALL    QINLIN          ; GET A LINE OF INPUT
        CHRGET                  ; GET A CHAR
        CPI     'A'             ; EASTER EGG: AUTHOR CREDIT
        JZ      INITAT
        ORA     A
        JNZ     USEDE9          ; NON ZERO, DON'T USE DEFAULT
        LXI     H,LASTWR
LOOPMM: INX     H
        MVI     A,37H           ; (original RADIX 10: MVI A,311 -> low 8 bits 067 octal = 37H)
        MOV     M,A
        CMP     M
        JNZ     USEDEF
        DCR     A
        MOV     M,A
        CMP     M
        JZ      LOOPMM
        JMP     USEDEF
USEDE9: LXI     H,BUF
        CALL    LINGET          ; GET DECIMAL AMOUNT OF MEMORY IN (D,E)
        ORA     A
        JNZ     SNERR           ; MAKE SURE HE HAS A TERMINATOR
        XCHG
        DCX     H
USEDEF: DCX     H
        ELSE
        LXI     H,16190         ; SIMULATOR DEFAULT MEMORY SIZE
        ENDIF
        PUSH    H               ; ALSO SAVE FOR LATER
TTYW:   LXI     H,TTYWID
        CALL    STROUT
        CALL    QINLIN
        CHRGET
        ORA     A
        JZ      DFLENT
        LXI     H,BUF
        CALL    LINGET
        MOV     A,D
        ORA     A
        JNZ     TTYW
        MOV     A,E
        CPI     16
        JC      TTYW
        STA     LINPT1
        STA     LINPT2
        STA     LINPT3
MORCPS: SUI     14
        JNC     MORCPS
        ADI     28
        CMA
        INR     A
        ADD     E
        STA     LINPT4
DFLENT:
        LXI     D,0FFCDH        ; SET UP DEFAULT STRING SPACE (65536 - 50 - 1)
        POP     H
        SHLD    MEMSIZ          ; SAVE IN REAL MEMORY SIZE
        SHLD    FRETOP          ; STRINGS START FROM HERE DOWN
        DAD     D               ; CALC STKTOP BY SUBTRACTING 50 FROM MEMSIZ
        JNC     OMERR           ; MUST BE POSITIVE
        DCX     H               ; ONE LOWER IS STKTOP
        PUSH    H               ; SAVE IT ON STACK

; FUNCTION DELETION ROUTINE FOR 8K MACHINE
ASKAGN: LXI     H,FNS           ; ASK IF WANTS SIN, COS, ATN
        CALL    STROUT          ; THE STRING
        CALL    QINLIN
        CHRGET
        CPI     'Y'
        LXI     D,INITSA        ; ASSUME NOT DELETE ANY FNS
        JZ      HAVFNS          ; YUP.
        CPI     'A'
        JZ      OKCHAR
        CPI     'N'
        JNZ     ASKAGN
OKCHAR: LXI     H,ILLFUN        ; MAKE SURE BOMBS IF TRIES TO CALL THEM
        LXI     D,ATN
        SHLD    ATNFIX
        CPI     'A'             ; DELETE ATN BUT NOT SIN, COS?
        JZ      HAVFNS          ; TEST
        SHLD    COSFIX
        SHLD    TANFIX
        SHLD    SINFIX
        LXI     D,COS

HAVFNS: XCHG                    ; PUT BOTTOM OF MEMORY IN (H,L)
        MVI     M,0             ; TEXT ALWAYS PRECEDED BY ZERO, STORE IT
        INX     H               ; INCREMENT POINTER
        SHLD    TXTTAB          ; SAVE BOTTOM OF MEMORY
        XTHL
        LXI     D,TSTACK
        COMPAR
        JC      OMERR
        POP     D
        SPHL
        SHLD    STKTOP
        XCHG
        CALL    REASON
        MOV     A,E             ; SUBTRACT VARTAB FROM STKTOP
        SUB     L               ; LOW PART
        MOV     L,A
        MOV     A,D
        SBB     H               ; HIGH PART
        MOV     H,A             ; LEAVE IN (H,L)
        LXI     B,65520         ; -16
        DAD     B
        CALL    CRDO            ; TYPE CRLF
        CALL    LINPRT          ; PRINT # OF BYTES FREE
        LXI     H,WORDS         ; TYPE THE HEADING
        CALL    STROUT          ; "ALTAIR BASIC VERSION..."
        LXI     H,STROUT
        SHLD    REPINI+1
        CALL    SCRTCH          ; NOW SET UP EVERYTHING ELSE
        IF LPTSW NE 0
        MVI     A,4             ; CLEAR THE LPT
        OUT     2
        XRA     A
        STA     PRTFLG
        STA     LPTPOS
        ENDIF
        IF CONSSW EQ 0
        LXI     H,READY
        ELSE
        LXI     H,CONSDO
        ENDIF
        SHLD    START+2         ; PATCH JMP INIT -> JMP READY (OR JMP CONSDO)
        PCHL

FNS:    DB      'WANT SIN-COS-TAN-AT','N'+80H, 0

AUTTXT: ACRLF
        DB      0AH             ; ^O12
        DB      'WRITTEN BY BILL GATES & PAUL ALLEN & MONTE DAVIDOFF','.'+80H
        ACRLF
        DB      0

TTYWID: DB      'TERMINAL WIDT','H'+80H, 0

WORDS:  DB      ' BYTES FRE','E'+80H
        ACRLF
        ACRLF
        DB      'ALTAIR BASIC VERSION 3.','0'+80H
        ACRLF
        DB      '[EIGHT-K VERSION',']'+80H
        ACRLF
        DB      0

MEMORY: DB      'MEMORY SIZ','E'+80H, 0

LASTWR:                         ; LAST WORD OF SYSTEM CODE + 1
        DS      50              ; SPACE FOR TEMP STACK
TSTACK:

        IF REALIO EQ 0
        DS      10000           ; SIMULATOR RAM SPACE (8K)
        ENDIF

; =============================================================================
; END OF F4 (MATHPK & SYSTEM INITIALIZATION)
; =============================================================================

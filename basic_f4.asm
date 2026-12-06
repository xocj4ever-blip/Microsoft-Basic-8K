; =============================================================================
; BASIC MCS 8080 - GATES / ALLEN / DAVIDOFF
; VERSION 3.0 -- MORE FEATURES TO GO
; COPYRIGHT 1975 BY BILL GATES AND PAUL ALLEN
;
; ORIGINALLY WRITTEN ON THE PDP-10 FROM FEBRUARY 9 TO APRIL 9
; BILL GATES WROTE THE RUNTIME STUFF.
; PAUL ALLEN WROTE THE NON-RUNTIME STUFF.
; MONTE DAVIDOFF WROTE THE MATH PACKAGE.
;
; Recoded strictly as printed from Original-Microsoft-Source-Code.pdf
; (F4.MAC, 6-SEP-75 / 10-SEP-75) in pure modern Intel 8080 assembly.
; =============================================================================

; -----------------------------------------------------------------------------
; Configuration Constants (Page 2, lines 109-132)
; -----------------------------------------------------------------------------
NUMLEV  EQU     17+LENGTH*2     ; NUMBER OF STACK LEVELS RESERVED
                                ; BY AN EXPLICIT CALL TO GETSTK
LPTLEN  EQU     72              ; WIDTH OF LINE-PRINTER
LINLEN  EQU     72              ; TELETYPE LINE LENGTH
BUFLEN  EQU     72              ; INPUT BUFFER SIZE

STRSIZ  EQU     4               ; 8K STRING DESCRIPTOR SIZE
NUMTMP  EQU     3               ; NUMBER OF STRING TEMPORARIES

CR      EQU     13              ; CARRIAGE RETURN
CONTW   EQU     15              ; CHARACTER TO SUPPRESS OUTPUT (^O)
ODONE   EQU     128             ; BIT FOR OUTPUT DONE
IDONE   EQU     1               ; BIT FOR INPUT DONE
TTOCHN  EQU     1               ; TELETYPE OUTPUT CHANNEL
TTICHN  EQU     1               ; TELETYPE INPUT CHANNEL

        IF REALIO NE 0
LISTEN  EQU     1               ; ON MEANS LISTEN FOR ^C
        ELSE
LISTEN  EQU     0
        ENDIF

FUNCTS  EQU     1               ; ON MEANS USER FUNCTIONS ALLOWED

; =============================================================================
; RST ROUTINES (Pages 9-10, lines 730-894)
; =============================================================================
        ORG     0000H
START:  DI                      ; DISABLE INTERRUPTS
        JMP     INIT            ; INIT IS THE INITIALIZE ROUTINE
                                ; IT SETS UP CERTAIN LOCATIONS, DELETES
                                ; FUNCTIONS IF DESIRED, AND CHANGES THIS
                                ; TO JMP READY

        DW      DEINT           ; STORE HERE THE ROUTINE TO TURN THE FAC
                                ; INTO A TWO-BYTE SIGNED INTEGER
        DW      GIVABF          ; STORE HERE THE ADDRESS OF THE ROUTINE TO
                                ; CONVERT (A,B) TO A FLOATING POINT NUMBER
                                ; IN THE FAC

; -----------------------------------------------------------------------------
; RST 1 - SYNCHK (0008H)
; LOOKS AT THE CURRENT CHARACTER TO MAKE SURE IT IS A SPECIFIC THING
; (CONTAINED IN THE LOCATION AFTER THE CALL). IF NOT IT CALLS SNERR,
; OTHERWISE IT GOBBLES THE NEXT CHARACTER AND RETURNS (FALLING INTO CHRGET).
; -----------------------------------------------------------------------------
        ORG     0008H
        MOV     A,M             ; GET THE CURRENT CHARACTER
        XTHL                    ; GET CALL ADDRESS INTO (H,L), PUT TEXT PTR ON STACK
        CMP     M               ; SEE IF (A)=CURRENT CHARACTER IS THE RIGHT THING
        INX     H               ; FIX RETURN ADDRESS
        XTHL                    ; PUT RETURN ADDRESS BACK AND RESTORE TEXT POINTER
        JNZ     SNERR           ; IF THE CHARACTER WASN'T RIGHT CALL SYNTAX ERROR
                                ; OTHERWISE FALL THROUGH AND GET ANOTHER CHARACTER

; -----------------------------------------------------------------------------
; RST 2 - CHRGET (0010H)
; USING (H,L) AS THE CURRENT TEXT POINTER FETCHES A NEW CHARACTER INTO (A)
; AFTER INCREMENTING (H,L) AND SETS CONDITION CODES:
;   C = NUMERIC ('0' THROUGH '9')
;   Z = ':' OR END-OF-LINE (A = 0)
; -----------------------------------------------------------------------------
        ORG     0010H
        INX     H               ; UPDATE THE TEXT POINTER
        MOV     A,M             ; GET NEW CHARACTER
        CPI     ':'             ; MAKE ":" HAVE ZERO ON AND CARRY OFF
                                ; ALL ALPHABETICS & RESERVED WORDS GET ZERO & CARRY OFF
        RNC                     ; .GT. ":" GO BACK
        JMP     CHRCON          ; NO ROOM FOR WHOLE ROUTINE

; -----------------------------------------------------------------------------
; RST 3 - OUTDO (0018H)
; OUTPUTS THE CHARACTER IN (A) USING PRTFLG (LPT OR TTY), CNTWFL, TTYPOS, ETC.
; NO REGISTERS OR CONDITION CODES ARE CHANGED.
; -----------------------------------------------------------------------------
        ORG     0018H
OUTDO:  PUSH    PSW
        IF CONTRW NE 0
        LDA     CNTWFL          ; GET SUPPRESS FLAG
        ORA     A               ; SEE IF IT IS SET
        ENDIF
        JMP     OUTCON

; -----------------------------------------------------------------------------
; RST 4 - COMPAR (0020H)
; COMPARES (H,L) WITH (D,E) UNSIGNED.
;   (H,L) < (D,E)  => CARRY SET
;   (H,L) = (D,E)  => ZERO SET
; (A) IS THE ONLY REGISTER USED.
; -----------------------------------------------------------------------------
        ORG     0020H
        MOV     A,H
        SUB     D
        RNZ
        MOV     A,L
        SUB     E
        RET

NULCNT: DB      1               ; STORE HERE THE NUMBER OF NULLS TO PRINT AFTER CRLF
TTYPOS: DS      1               ; STORE TERMINAL POSITION HERE

; -----------------------------------------------------------------------------
; RST 5 - FSIGN / SIGN (0028H)
; RETURNS A=-1 (0FFH) IF FAC<0, A=0 IF FAC=0, A=1 IF FAC>0.
; -----------------------------------------------------------------------------
        ORG     0028H
SIGN:   LDA     FAC
        ORA     A
        JNZ     SIGNC
        RET

; -----------------------------------------------------------------------------
; RST 6 - PUSHM (0030H)
; EFFECT IS: MOV C,M / INX H / MOV B,M / INX H / PUSH B
; -----------------------------------------------------------------------------
        ORG     0030H
        XTHL                    ; SWITCH (H,L) AND RETURN ADDRESS
        SHLD    PUSHMA+1        ; FIXUP JUMP TO PLACE TO GO
        POP     H               ; REGAIN (H,L)
        JMP     PUSHM2          ; IN 8K ALLOW USER TO HAVE RST 7

; -----------------------------------------------------------------------------
; RST 7 - USER INTERRUPT VECTOR (0038H)
; -----------------------------------------------------------------------------
        ORG     0038H
        RET                     ; INITIALLY NO INTERRUPT ROUTINE
        NOP
        NOP

PUSHM2: MOV     C,M             ; GRAB FROM MEMORY
        INX     H
        MOV     B,M
        INX     H
        PUSH    B               ; PUSH (B,C) ONTO THE STACK
                                ; SINCE IT CONTAINS (M)
PUSHMA: JMP     PUSHMA          ; RETURN ADDRESS STORED HERE

; =============================================================================
; DISPATCH TABLES, RESERVED WORDS, ERROR TEXT... ALL CONSTANT
; (Pages 11-17, lines 895-1570)
; =============================================================================

; -----------------------------------------------------------------------------
; Function Dispatch Table (Page 11, lines 897-953)
; -----------------------------------------------------------------------------
FUNDSP: DW      SGN
        DW      INT
        DW      ABS
USRLOC: DW      ILLFUN          ; INITIALLY NO USER ROUTINE
        DW      FRE
        DW      FNINP
        IF LPTSW NE 0
        DW      LPOS
        ENDIF
        DW      POS
SQRFIX: DW      SQR
RNDFIX: DW      RND
        DW      LOG
        DW      EXP
COSFIX: DW      COS
SINFIX: DW      SIN
TANFIX: DW      TAN
ATNFIX: DW      ATN
        DW      PEEK
        IF DSKFUN NE 0
        DW      DSKIS
        ENDIF
        DW      LEN
        DW      STRS
        DW      VAL
        DW      ASC
        DW      CHRS
        DW      LEFTS
        DW      RIGHTS
        DW      MIDS

; -----------------------------------------------------------------------------
; Operator Table (Page 11, lines 955-975)
; Contains precedence followed by routine address (address omitted in LENGTH=2).
; -----------------------------------------------------------------------------
OPTAB:  DB      121             ; '+'
        DW      FADDT
        DB      121             ; '-'
        DW      FSUBT
        DB      123             ; '*'
        DW      FMULTT
        DB      123             ; '/'
        DW      FDIVT
        DB      127             ; '^'
        DW      FPWRT
        DB      80              ; 'AND'
        DW      AND
        DB      70              ; 'OR'
        DW      OR

; -----------------------------------------------------------------------------
; Reserved Word List (Pages 11-12, lines 976-1056)
; Tokens for reserved words always have MSB (80H) set.
; Each reserved word string has MSB (80H) set on its last character (DC).
; -----------------------------------------------------------------------------
Q       SET     128-1

RESLST:
Q       SET     Q+1
        DB      'EN','D'+80H
ENDTK   EQU     Q               ; 0200 (80H)

Q       SET     Q+1
        DB      'FO','R'+80H
FORTK   EQU     Q               ; 0201 (81H)

Q       SET     Q+1
        DB      'NEX','T'+80H

Q       SET     Q+1
        DB      'DAT','A'+80H
DATATK  EQU     Q               ; 0203 (83H)

Q       SET     Q+1
        DB      'INPU','T'+80H

Q       SET     Q+1
        DB      'DI','M'+80H

Q       SET     Q+1
        DB      'REA','D'+80H

Q       SET     Q+1
        DB      'LE','T'+80H

Q       SET     Q+1
        DB      'GOT','O'+80H
GOTOTK  EQU     Q               ; 0210 (88H)

Q       SET     Q+1
        DB      'RU','N'+80H

Q       SET     Q+1
        DB      'I','F'+80H
IFTK    EQU     Q               ; 0212 (8AH)

Q       SET     Q+1
        DB      'RESTOR','E'+80H

Q       SET     Q+1
        DB      'GOSU','B'+80H
GOSUTK  EQU     Q               ; 0214 (8CH)

Q       SET     Q+1
        DB      'RETUR','N'+80H

Q       SET     Q+1
        DB      'RE','M'+80H
REMTK   EQU     Q               ; 0216 (8EH)

Q       SET     Q+1
        DB      'STO','P'+80H


Q       SET     Q+1
        DB      'OU','T'+80H

Q       SET     Q+1
        DB      'O','N'+80H

Q       SET     Q+1
        DB      'NUL','L'+80H

Q       SET     Q+1
        DB      'WAI','T'+80H

        IF DSKFUN NE 0
Q       SET     Q+1
        DB      'DSKO','S'+80H
        ENDIF

        IF LPTSW NE 0
Q       SET     Q+1
        DB      'LPRIN','T'+80H
        ENDIF

Q       SET     Q+1
        DB      'POK','E'+80H

Q       SET     Q+1
        DB      'PRIN','T'+80H
PRINTK  EQU     Q

        IF REALIO EQ 0
Q       SET     Q+1
        DB      'DD','T'+80H
        ENDIF

Q       SET     Q+1
        DB      'DE','F'+80H

Q       SET     Q+1
        DB      'CON','T'+80H

Q       SET     Q+1
        DB      'LIS','T'+80H

        IF LPTSW NE 0
Q       SET     Q+1
        DB      'LLIS','T'+80H
        ENDIF


Q       SET     Q+1
        DB      'CLEA','R'+80H

        IF CASSW NE 0
Q       SET     Q+1
        DB      'CLOA','D'+80H
Q       SET     Q+1
        DB      'CSAV','E'+80H
        ENDIF

        IF CONSSW NE 0
Q       SET     Q+1
        DB      'CONSOL','E'+80H
        ENDIF

Q       SET     Q+1
        DB      'NE','W'+80H
SCRATK  EQU     Q
; END OF COMMAND LIST

        DB      'T','A','B','('+80H
Q       SET     Q+1
TABTK   EQU     Q

Q       SET     Q+1
        DB      'T','O'+80H
TOTK    EQU     Q

        DB      'S','P','C','('+80H
Q       SET     Q+1
SPCTK   EQU     Q

Q       SET     Q+1
        DB      'F','N'+80H
FNTK    EQU     Q


Q       SET     Q+1
        DB      'THE','N'+80H
THENTK  EQU     Q

Q       SET     Q+1
        DB      'NO','T'+80H
NOTTK   EQU     Q

Q       SET     Q+1
        DB      'STE','P'+80H
STEPTK  EQU     Q

Q       SET     Q+1
        DB      '+'+80H
PLUSTK  EQU     Q

Q       SET     Q+1
        DB      '-'+80H
MINUTK  EQU     Q

Q       SET     Q+1
        DB      '*'+80H

Q       SET     Q+1
        DB      '/'+80H

Q       SET     Q+1
        DB      '^'+80H

Q       SET     Q+1
        DB      'AN','D'+80H
Q       SET     Q+1
        DB      'O','R'+80H

LSTOPK  EQU     Q+1-PLUSTK      ; CRUNCH # OF HIGHEST OP + 1 - PLUSTK

        DB      '>'+80H         ; 190 - A GREATER THAN SIGN
Q       SET     Q+1
GREATK  EQU     Q

Q       SET     Q+1
        DB      '='+80H
EQULTK  EQU     Q

        DB      '<'+80H         ; 188 - A LESS THAN SIGN
Q       SET     Q+1
LESSTK  EQU     Q

; NOTE DANGER OF ONE RESERVED WORD BEING A PART OF ANOTHER
; IE . . IF 2 GREATER THAN F OR T=5 THEN...
; WILL NOT WORK!!! SINCE "FOR" WILL BE CRUNCHED!!
; IN ANY CASE MAKE SURE THE SMALLER WORD APPEARS SECOND IN THE RESERVED
; WORD TABLE ("INP" AND "INPUT")
; ANOTHER EXAMPLE: IF T OR Q THEN ... "TO" IS CRUNCHED

Q       SET     Q+1
        DB      'SG','N'+80H
ONEFUN  EQU     Q

Q       SET     Q+1
        DB      'IN','T'+80H

Q       SET     Q+1
        DB      'AB','S'+80H

Q       SET     Q+1
        DB      'US','R'+80H

Q       SET     Q+1
        DB      'FR','E'+80H
Q       SET     Q+1
        DB      'IN','P'+80H

        IF LPTSW NE 0
Q       SET     Q+1
        DB      'LPO','S'+80H
        ENDIF

Q       SET     Q+1
        DB      'PO','S'+80H

Q       SET     Q+1
        DB      'SQ','R'+80H
SQRTK   EQU     Q

Q       SET     Q+1
        DB      'RN','D'+80H

Q       SET     Q+1
        DB      'LO','G'+80H
Q       SET     Q+1
        DB      'EX','P'+80H
Q       SET     Q+1
        DB      'CO','S'+80H

Q       SET     Q+1
        DB      'SI','N'+80H

Q       SET     Q+1
        DB      'TA','N'+80H
Q       SET     Q+1
        DB      'AT','N'+80H
ATNTK   EQU     Q

Q       SET     Q+1
        DB      'PEE','K'+80H

        IF DSKFUN NE 0
Q       SET     Q+1
        DB      'DSKI','$'+80H
        ENDIF

Q       SET     Q+1
        DB      'LE','N'+80H
Q       SET     Q+1
        DB      'STR','$'+80H
Q       SET     Q+1
        DB      'VA','L'+80H
Q       SET     Q+1
        DB      'AS','C'+80H
Q       SET     Q+1
        DB      'CHR','$'+80H

LASNUM  EQU     Q               ; NUMBER OF LAST FUNCTION THAT TAKES ONE ARG

Q       SET     Q+1
        DB      'LEFT','$'+80H
Q       SET     Q+1
        DB      'RIGHT','$'+80H
Q       SET     Q+1
        DB      'MID','$'+80H

        DB      0               ; MARKS END OF RESERVED WORD LIST

; -----------------------------------------------------------------------------
; Statement Dispatch Table (Pages 12-13, lines 1058-1131)
; -----------------------------------------------------------------------------
STMDSP: DW      END
        DW      FOR
        DW      NEXT
        DW      DATA
        DW      INPUT
        DW      DIM
        DW      READ
        DW      LET
        DW      GOTO
        DW      RUN
        DW      IF
        DW      RESTOR
        DW      GOSUB
        DW      RETURN
        DW      REM
        DW      STOP
        DW      FNOUT
        DW      ONGOTO
        DW      NULL
        DW      FNWAIT
        IF DSKFUN NE 0
        DW      DSKOS
        ENDIF
        IF LPTSW NE 0
        DW      LPRINT
        ENDIF
        DW      POKE
        DW      PRINT
        IF REALIO EQ 0
        DW      DDT
        ENDIF
        DW      DEF
        DW      CONT
        DW      LIST
        IF LPTSW NE 0
        DW      LLIST
        ENDIF
        DW      CLEAR
        IF CASSW NE 0
        DW      CLOAD
        DW      CSAVE
        ENDIF
        IF CONSSW NE 0
        DW      CONSUL
        ENDIF
        DW      SCRATH

; -----------------------------------------------------------------------------
; Extended (LENGTH=2) Type Coercion and Operator Dispatch Tables
; (Page 13, lines 1133-1174)
; -----------------------------------------------------------------------------

; -----------------------------------------------------------------------------
; Error Message Table and Error Codes (Pages 13-17, lines 1175-1570)
;   LENGTH != 2 : 2-character error codes (ERRNF=0, ERRSN=2, ...)
;   LENGTH == 2 : Null-terminated full strings (ERRNF=1, ERRSN=2, ...)
; -----------------------------------------------------------------------------
ERRTAB:
; LENGTH != 2: 2-character error codes
ERRQ    SET     -2

ERRQ    SET     ERRQ+2
        DB      'N','F'+80H
ERRNF   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'S','N'+80H
ERRSN   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'R','G'+80H
ERRRG   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'O','D'+80H
ERROD   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'F','C'+80H
ERRFC   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'O','V'+80H
ERROV   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'O','M'+80H
ERROM   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'U','S'+80H
ERRUS   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'B','S'+80H
ERRBS   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'D','D'+80H
ERRDD   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      '/','0'+80H
ERRDV0  EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'I','D'+80H
ERRID   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'T','M'+80H
ERRTM   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'O','S'+80H
ERRSO   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'L','S'+80H
ERRLS   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'S','T'+80H
ERRST   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'C','N'+80H
ERRCN   EQU     ERRQ

ERRQ    SET     ERRQ+2
        DB      'U','F'+80H
ERRUF   EQU     ERRQ


; =============================================================================
; LOW SEGMENT -- RAM -- IE THIS STUFF IS NOT CONSTANT
; (Pages 17-18, lines 1571-1692)
; =============================================================================
BUFMIN: DB      44              ; A COMMA (PRELOAD ON ROM)
                                ; USED BY INPUT STATEMENT SINCE THE DATA
                                ; POINTER ALWAYS STARTS ON A COMMA OR TERMINATOR
BUF:    DS      BUFLEN          ; TYPE IN STORED HERE
                                ; DIRECT STATEMENTS EXECUTE OUT OF HERE.
                                ; REMEMBER INPUT SMASHES BUF. MUST BE AT A
                                ; LOWER ADDRESS THAN DSCTMP OR ASSIGNMENT OF
                                ; STRING VALUES IN DIRECT STATEMENTS WON'T COPY
                                ; INTO STRING SPACE -- WHICH IT MUST

        IF LPTSW NE 0
LPTPOS: DS      1               ; POSITION OF LPT PRINT HEAD
PRTFLG: DS      1               ; WHETHER OUTPUT GOES TO LPT (NON-ZERO = LPT)
        ENDIF

        IF CONTRW NE 0
CNTWFL: DS      1               ; SUPPRESS OUTPUT FLAG
        ENDIF

DIMFLG: DS      1               ; IN GETTING A POINTER TO A VARIABLE IT IS
                                ; IMPORTANT TO REMEMBER WHETHER IT IS BEING
                                ; DONE FOR "DIM" OR NOT. DIMFLG AND VALTYP
                                ; MUST BE CONSECUTIVE LOCATIONS

VALTYP: DS      1               ; THE TYPE INDICATOR (8K: 0=NUM, 1=STR)

OPRTYP: DS      1               ; USED TO STORE OPERATOR NUMBER IN THE
                                ; EXTENDED MOMENTARILY BEFORE OPERATOR APPLICATION
DORES:  DS      1               ; WHETHER CAN OR CAN'T CRUNCH RES'D WORDS
                                ; TURNED ON IN THE 8K WHEN "DATA" BEING
                                ; SCANNED BY CRUNCH SO UNQUOTED STRINGS WON'T BE CRUNCHED

MEMSIZ: DS      2               ; HIGHEST LOCATION IN MEMORY
TEMPPT: DS      2               ; POINTER AT FIRST FREE TEMP DESCRIPTOR (INIT TO TEMPST)
TEMPST: DS      STRSIZ*NUMTMP   ; STORAGE FOR NUMTMP TEMP DESCRIPTORS
DSCTMP: DS      STRSIZ          ; STRING FUNCTIONS BUILD ANSWER DESCRIPTOR HERE
FRETOP: DS      2               ; TOP OF STRING FREE SPACE

TEMP3:  DS      2               ; USED TO HOLD VARB # OF HIGH LOC FOUND IN GARBAGE
                                ; COLLECTION, MOMENTARILY BY FRMEVL, FOUT, ARRAY HANDLING

DATLIN: DS      2               ; DATA LINE # -- REMEMBER FOR ERRORS
SUBFLG: DS      1               ; FLAG WHETHER SUBSCRIPTED VARIABLE ALLOWED
                                ; "FOR" AND USER-DEFINED FUNCTION POINTER FETCHING
                                ; TURN THIS ON BEFORE CALLING PTRGET SO ARRAYS
                                ; WON'T BE DETECTED. STKINI AND PTRGET CLEAR IT.

FLGINP: DS      1               ; FLAGS WHETHER WE ARE DOING INPUT OR A READ
TEMP:   DS      2               ; A TEMPORARY FOR STATEMENT CODE
                                ; NEWSTT SAVES (H,L) HERE FOR INPUT AND ^C
                                ; "LET" SAVES NUMERIC VARIABLE POINTERS HERE FOR "FOR"
                                ; "NEXT" SAVES ITS TEXT POINTER HERE
TEMP2:  DS      2               ; FORMULA EVALUATOR TEMP, MUST BE PRESERVED BY OPERATORS
                                ; USED IN EXTENDED BY FOUT, ARRAY VARIABLE HANDLING
CURLIN: DS      2               ; CURRENT LINE # (SET TO 65535 WHEN DIRECT STATEMENTS EXECUTE)

OLDLIN: DS      2               ; OLD LINE NUMBER
OLDTXT: DS      2               ; OLD TEXT POINTER, POINTS AT STATEMENT TO BE EXECUTED NEXT

STKTOP: DS      2               ; TOP LOCATION TO USE FOR THE STACK
TXTTAB: DS      2               ; POINTER TO BEGINNING OF TEXT (SETUP BY INIT)
VARTAB: DS      2               ; POINTER TO START OF SIMPLE VARIABLE SPACE
ARYTAB: DS      2               ; POINTER TO BEGINNING OF ARRAY TABLE
STREND: DS      2               ; END OF STORAGE IN USE
DATPTR: DS      2               ; POINTER TO DATA, INITIALIZED TO POINT AT ZERO IN FRONT OF TXTTAB


; THE FLOATING ACCUMULATOR
FACLO:  DS      3               ; LOW ORDER, MIDDLE ORDER, HIGH ORDER OF MANTISSA
FAC:    DS      2               ; EXPONENT, TEMPORARY COMPLEMENT OF SIGN IN MSB
FBUFFR: DS      13              ; BUFFER FOR FOUT

; =============================================================================
; TEXT CONSTANTS FOR PRINT OUT (Page 19, lines 1693-1729)
; MUST BE STORED ABOVE DSCTMP OR ELSE STRLIT WILL COPY THEM BEFORE STRPRT
; =============================================================================
ERR:    DB      ' ERRO','R'+80H, 0
INTXT:  DB      ' IN',' '+80H, 0
REDDY:  ACRLF
        DB      'O','K'+80H
        ACRLF
        DB      0
BRKTXT: ACRLF
        DB      'BREA','K'+80H, 0

; =============================================================================
; GENERAL STORAGE MANAGEMENT ROUTINES (Pages 19-20, lines 1730-1865)
; =============================================================================

; -----------------------------------------------------------------------------
; FNDFOR: FIND A FOR ENTRY ON THE STACK WITH THE VARIABLE POINTER IN (D,E)
; -----------------------------------------------------------------------------
FNDFOR: LXI     H,4             ; IGNORING EVERYONE'S "NEWSTT" AND RETURN ADDR OF THIS SUBROUTINE
        DAD     SP              ; SET (H,L)=SP+4
LOOPER: MOV     A,M             ; SEE WHAT TYPE OF THING IS ON THE STACK
        INX     H
        CPI     FORTK           ; IS THIS STACK ENTRY A FOR?
        RNZ                     ; NO SO OK
        MOV     C,M             ; DO EQUIVALENT OF PUSHM / XTHL (PUSH B / XTHL IS SLOWER)
        INX     H
        MOV     B,M
        INX     H
        PUSH    H               ; PUT H ON
        MOV     L,C
        MOV     H,B
        MOV     A,D             ; FOR THE "NEXT" STATEMENT WITHOUT AN ARGUMENT
        ORA     E               ; WE MATCH ON ANYTHING
        XCHG                    ; MAKE SURE WE RETURN (D,E) POINTING TO THE VARIABLE
        JZ      POPGOF
        XCHG
        COMPAR
POPGOF: LXI     B,13            ; TO WIPE OUT A FOR ENTRY
        POP     H
        RZ                      ; IF FOR MATCHES GOOD
        DAD     B
        JMP     LOOPER          ; TRY THE NEXT ONE

; -----------------------------------------------------------------------------
; BLTU / BLTUC: BLOCK TRANSFER ROUTINE (MAKES SPACE BY MOVING FORWARD)
;   (H,L) = DESTINATION OF HIGH ADDRESS
;   (D,E) = LOW ADDRESS TO BE TRANSFERRED
;   (B,C) = HIGH ADDRESS TO BE TRANSFERRED
; ON EXIT (H,L)=(D,E)=LOW, (B,C)=LOCATION LOW WAS MOVED INTO
; -----------------------------------------------------------------------------
BLTU:   CALL    REASON          ; CHECK DESTINATION TO MAKE SURE STACK WON'T BE OVERRUN
BLTUC:  PUSH    B               ; EXCHANGE (B,C) AND (H,L)
        XTHL
        POP     B
BLTLOP: COMPAR                  ; SEE IF WE ARE DONE
        MOV     A,M             ; GET THE WORD TO TRANSFER
        STAX    B               ; TRANSFER IT
        RZ
        DCX     B
        DCX     H               ; BACKUP FOR NEXT GUY
        JMP     BLTLOP

; -----------------------------------------------------------------------------
; GETSTK: MAKE SURE A CERTAIN NUMBER OF 2-BYTE STACK ENTRIES ARE AVAILABLE
;   CALL GETSTK
;   DB   N   (NUMBER OF 2-BYTE ENTRIES NECESSARY)
; -----------------------------------------------------------------------------
GETSTK: XTHL
        MOV     C,M             ; GET ARGUMENT INTO (C)
        INX     H
        XTHL                    ; PUT BACK RETURN ADDRESS
        PUSH    H               ; SAVE (H,L)
        LHLD    STREND
        MVI     B,0
        DAD     B
        DAD     B               ; SEE IF WE CAN HAVE THIS MANY
        CALL    REASON
        POP     H               ; RESTORE (H,L)
        RET

; -----------------------------------------------------------------------------
; REASON: EXAMINES (H,L) TO MAKE SURE AT LEAST NUMLEV LOCATIONS REMAIN
; BETWEEN IT AND THE TOP OF THE STACK.
; -----------------------------------------------------------------------------
REASON: PUSH    D               ; SAVE (D,E)
        XCHG                    ; PUT (H,L) IN (D,E)
        LXI     H,0-2*NUMLEV    ; SETUP OFFSET OF GUARANTEED LOCATIONS (65536-2*NUMLEV)
        DAD     SP              ; (H,L)=STACK POINTER + OFFSET
        COMPAR                  ; SEE IF THIS IS .GT. ENTERING (H,L)
        XCHG                    ; RESTORE (H,L) FROM (D,E)
        POP     D               ; GET (D,E) BACK
        RNC                     ; WAS OK?
OMERR:  MVI     E,ERROM         ; "OUT OF MEMORY"
        JMP     ERROR

; =============================================================================
; ERROR HANDLER, READY, COMPACTIFICATION, NEW, CLEAR, MAIN
; (Pages 21-28, lines 1866-2654)
; =============================================================================
DATSNE: LHLD    DATLIN          ; GET DATA LINE
        SHLD    CURLIN          ; MAKE IT CURRENT LINE
SNERR:  MVI     E,ERRSN         ; "SYNTAX ERROR"
        DB      01H             ; "LXI B," OVER THE NEXT 2
DVOERR: MVI     E,ERRDV0        ; "DIVISION BY ZERO"
        DB      01H             ; SKIP NEXT TWO
NFERR:  MVI     E,ERRNF         ; "NEXT WITHOUT FOR" ERROR
ERROR:  CALL    STKINI          ; RESET THE STACK AND FLAGS
        IF CONTRW NE 0
        XRA     A
        STA     CNTWFL          ; FORCE OUTPUT
        ENDIF
        CALL    CRDO            ; CRLF
        LXI     H,ERRTAB        ; GET START OF ERROR TABLE
        MOV     D,A             ; GET ZERO INTO D
        MVI     A,'?'           ; START OF ERROR MESSAGE
        OUTCHR                  ; TYPE IT
        DAD     D               ; ADD IN ERROR CODE
        MOV     A,M             ; GET FIRST ERROR CHARACTER
        OUTCHR                  ; TYPE IT
        CHRGET                  ; GET 2ND CHARACTER OF ERROR CODE
        OUTCHR                  ; TYPE IT
        LXI     H,ERR           ; GET POINTER TO " ERROR"
ERRFIN: CALL    STROUT          ; TYPE IT
        LHLD    CURLIN          ; CURRENT LINE #
        MOV     A,H             ; SEE IF IN DIRECT MODE
        ANA     L
        INR     A               ; ZERO SAYS DIRECT MODE
        CNZ     INPRT           ; PRINT LINE NUMBER IN (H,L)
READY:
        IF LPTSW NE 0
        CALL    FINLPT          ; PRINT ANY LEFT OVERS
        ENDIF
        IF CONTRW NE 0
        XRA     A
        STA     CNTWFL          ; FORCE OUTPUT
        ENDIF
        LXI     H,65535         ; SETUP CURLIN FOR DIRECT MODE
        SHLD    CURLIN
        LXI     H,REDDY         ; "OK" CRLF
REPINI: CALL    INIT            ; PRINT IT, REPLACED BY CALL STROUT
                                ; BY THE INIT CODE. THIS IS HERE SO AFTER
                                ; ERRORS DURING INIT, INIT IS RESTARTED
MAIN:   CALL    INLIN           ; GET A LINE FROM TTY
        CHRGET                  ; GET THE FIRST
        INR     A               ; SEE IF 0 SAVING THE CARRY FLAG
        DCR     A
        JZ      MAIN            ; IF SO, A BLANK LINE WAS INPUT
        PUSH    PSW             ; SAVE STATUS INDICATOR FOR 1ST CHARACTER
        CALL    LINGET          ; READ IN A LINE #
        PUSH    D               ; SAVE LINE #
        CALL    CRUNCH          ; CRUNCH THE LINE DOWN
        MOV     B,A             ; A=0 AFTER CRUNCH, (B,C)=CHAR COUNT FOR NODEL
        POP     D               ; RESTORE LINE #
        POP     PSW             ; WAS THERE A LINE #?
        JNC     GONE            ; IF NOT IT'S A DIRECT STATEMENT
        PUSH    D
        PUSH    B               ; SAVE LINE # AND CHARACTER COUNT
        CHRGET                  ; REMEMBER IF THIS LINE IS BLANK SO WE DON'T INSERT IT
        PUSH    PSW
        CALL    FNDLIN          ; GET A POINTER TO THE LINE
        PUSH    B               ; SAVE THE POINTER
        JNC     NODEL           ; NO MATCH SO DON'T DELETE
        XCHG                    ; (D,E) NOW HAS THE POINTER TO THE LINE BEYOND THIS ONE
        LHLD    VARTAB          ; COMPACTIFYING TO VARTAB
MLOOP:  LDAX    D
        STAX    B               ; SHOVING DOWN TO ELIMINATE A LINE
        INX     B
        INX     D
        COMPAR
        JNZ     MLOOP           ; DONE COMPACTIFYING?
        MOV     H,B
        MOV     L,C
        SHLD    VARTAB          ; NEW VARTAB
NODEL:  POP     B               ; POP POINTER AT PLACE TO INSERT
        POP     PSW             ; SEE IF THIS LINE HAD ANYTHING ON IT
        JZ      FINI            ; IF NOT DON'T INSERT
        LHLD    VARTAB          ; CURRENT END
        XTHL                    ; (H,L)=CHARACTER COUNT, VARTAB ONTO THE STACK
        POP     B               ; (B,C)=OLD VARTAB
        DAD     B
        PUSH    H               ; SAVE NEW VARTAB
        CALL    BLTU
        POP     H               ; POP OFF VARTAB
        SHLD    VARTAB          ; UPDATE VARTAB
        XCHG
        MOV     M,H             ; FOOL CHEAD WITH NON-ZERO LINK SO IT DOESN'T THINK
        INX     H               ; THIS LINK IS THE END OF THE PROGRAM
        INX     H
        POP     D               ; GET LINE # OFF STACK
        MOV     M,E
        INX     H               ; PUT DOWN LINE #
        MOV     M,D
        INX     H
        LXI     D,BUF           ; MOVE LINE FROM BUF TO PROGRAM AREA
MLOOPR: LDAX    D               ; NOW TRANSFERRING LINE IN FROM BUF
        MOV     M,A
        INX     H
        INX     D
        ORA     A               ; ZERO MARKS THE END
        JNZ     MLOOPR
FINI:   CALL    RUNC            ; DO CLEAR & SET UP STACK
                                ; ALSO SETS (H,L) TO (TXTTAB)-1
        INX     H

; CHEAD GOES THROUGH PROGRAM STORAGE AND FIXES UP ALL THE LINKS,
; THE END OF EACH LINE IS FOUND BY SEARCHING FOR THE ZERO AT THE END.
; THE DOUBLE ZERO LINK IS USED TO DETECT THE END OF THE PROGRAM
CHEAD:  MOV     D,H             ; (D,E)=(H,L)
        MOV     E,L
        MOV     A,M             ; SEE IF END OF CHAIN
        INX     H               ; BUMP POINTER
        ORA     M               ; 2ND BYTE
        JZ      MAIN            ; DONE
        INX     H               ; FIX H TO START OF TEXT
        INX     H
        INX     H
        XRA     A               ; SEARCHING FOR A ZERO IN MEMORY
CZLOOP: CMP     M               ; TO MARK THE END OF THIS LINE
        INX     H               ; BUMP POINTER
        JNZ     CZLOOP          ; END OF LINE
        XCHG                    ; SWITCH TEMP
        MOV     M,E             ; DO FIRST BYTE OF FIXUP
        INX     H               ; ADVANCE POINTER
        MOV     M,D             ; 2ND BYTE OF FIXUP
        XCHG                    ; AND BACK AGAIN
        JMP     CHEAD           ; KEEP CHAINING TIL DONE

; -----------------------------------------------------------------------------
; FNDLIN: SEARCHES THE PROGRAM TEXT FOR LINE # IN (D,E). (D,E) IS PRESERVED.
; THREE POSSIBLE RETURNS:
;   1) Z=1, C=0: LINE NOT FOUND, NO LINE GREATER. (B,C) -> DOUBLE ZERO AT END
;   2) Z=1, C=1: FOUND. (B,C) -> LINK FIELD OF LINE, (H,L) -> LINK OF NEXT LINE
;   3) Z=0, C=0: NOT FOUND. (B,C) -> FIRST LINE GREATER, (H,L) -> NEXT LINE
; -----------------------------------------------------------------------------
FNDLIN: LHLD    TXTTAB          ; GET POINTER TO START OF TEXT
LOOP:   MOV     B,H             ; IF EXITING BECAUSE OF END OF PROGRAM,
        MOV     C,L             ; SET (B,C) TO POINT TO DOUBLE ZEROES
        MOV     A,M             ; GET WORD POINTER TO NEXT LINE
        INX     H
        ORA     M               ; GET 2ND BYTE
        DCX     H               ; GO BACK
        RZ                      ; IF ZERO THEN DONE
        PUSH    B
        PUSHM                   ; PUSH LINK
        PUSHM                   ; PUSH BINARY LINE #
        POP     H               ; POP HERE
        COMPAR                  ; COMPARE (D,E) TO (H,L)
        POP     H               ; GET LINK
        POP     B               ; GET POINTER TO THIS LINE IN (B,C)
        CMC                     ; TURN CARRY ON
        RZ                      ; EQUAL RETURN
        CMC                     ; MAKE CARRY ZERO
        RNC                     ; NO MATCH RETURN (GREATER)
        JMP     LOOP            ; KEEP LOOPING

; -----------------------------------------------------------------------------
; SCRATH ("NEW"), RUNC, CLEARC, STKINI, QINLIN
; -----------------------------------------------------------------------------
SCRATH: RNZ                     ; MAKE SURE THERE IS A TERMINATOR
SCRTCH: LHLD    TXTTAB
        XRA     A
        MOV     M,A             ; SAVE AT END OFF TEXT
        INX     H               ; BUMP POINTER
        MOV     M,A             ; SAVE ZERO
        INX     H               ; BUMP POINTER
        SHLD    VARTAB          ; NEW START OF VARIABLE SPACE
RUNC:   LHLD    TXTTAB          ; POINT AT THE START OF TEXT
        DCX     H

; CLEARC INITIALIZES VARIABLE AND ARRAY SPACE, FALLS INTO STKINI
CLEARC: SHLD    TEMP            ; SAVE (H,L) IN TEMP
        LHLD    MEMSIZ
        SHLD    FRETOP          ; FREE UP STRING SPACE
        CALL    RESTOR          ; RESTORE DATA
        LHLD    VARTAB          ; GET START OF VARIABLE SPACE
        SHLD    ARYTAB          ; SAVE IN START OF ARRAY SPACE
        SHLD    STREND          ; AND END OF VARIABLE STORAGE

; STKINI RESETS THE STACK POINTER ELIMINATING GOSUB & FOR CONTEXT
STKINI: POP     B               ; GET RETURN ADDRESS HERE
        LHLD    STKTOP          ; (H,L) POINTER TO END OF MEMORY
        SPHL                    ; INITIALIZE STACK
        LXI     H,TEMPST        ; INITIALIZE STRING TEMPORARIES
        SHLD    TEMPPT
        LXI     H,0             ; PUT ZERO (NON NEXT, FOR, GOSUB TOKEN)
        PUSH    H               ; ON STACK
        SHLD    OLDTXT          ; MAKE CONTINUING ILLEGAL
        IF LPTSW NE 0
        CALL    FINLPT
        ENDIF
        LHLD    TEMP            ; GET SAVED (H,L)
        IF CONTRW EQ 0
        XRA     A
        ENDIF
        STA     SUBFLG          ; ALLOW SUBSCRIPTS
        PUSH    B               ; PUT RETURN ADDRESS BACK ON
        RET                     ; GO BACK

QINLIN: MVI     A,'?'           ; GET A QMARK
        OUTCHR                  ; TYPE IT
        MVI     A,' '           ; SPACE
        OUTCHR                  ; TYPE IT TOO
        JMP     INLIN           ; NO CRUNCHING IN THIS CASE

; -----------------------------------------------------------------------------
; CRUNCH: TRANSLATES ALL RESERVED WORDS IN BUF INTO SINGLE BYTES WITH MSB ON
; (Pages 24-26, lines 2289-2457)
; -----------------------------------------------------------------------------
CRUNCH:
        XRA     A
        STA     DORES           ; ALLOW CRUNCHING
        MVI     C,5             ; COUNT OF CHARS AT LEAST 5
        LXI     D,BUF           ; SETUP DESTINATION POINTER
KLOOP:  MOV     A,M             ; GET CHARACTER FROM BUF
        CPI     ' '             ; IS IT A SPACE WE WANT TO SAVE
        JZ      STUFFH          ; YES, STUFF IN DESTINATION LINE
        MOV     B,A             ; GET A CHARACTER FROM THE LINE
        CPI     34              ; QUOTE SIGN?
        JZ      STRNG           ; YES, GO TO SPECIAL STRING HANDLING
        ORA     A               ; END OF LINE?
        JZ      CRDONE          ; YES, DONE CRUNCHING
        LDA     DORES           ; IN DATA STATEMENT AND NO CRUNCH?
        ORA     A
        MOV     B,A             ; INITIALIZE RESERVED WORD COUNT
        MOV     A,M             ; GET THE CHARACTER AGAIN
        JNZ     STUFFH          ; IF NO CRUNCHING JUST STORE THE CHARACTER
        CPI     '?'             ; A QMARK?
        MVI     A,PRINTK
        JZ      STUFFH          ; THEN USE A "PRINT" TOKEN
        MOV     A,M
        CPI     '0'             ; SKIP NUMERICS SINCE CRUNCHING IS SLOW
        JC      MUSTCR
        CPI     60              ; ":" ALSO PUT IN QUICKLY
        JC      STUFFH
MUSTCR: PUSH    D               ; SAVE STORE POINTER
        LXI     D,RESLST-1      ; INIT TO RESERVED WORD LIST
        PUSH    H               ; SAVE IN BUF POINTER
        DB      3EH             ; "MVI A," AROUND CHRGET
NXTRES: CHRGET                  ; GET CHAR FROM LINE
        INX     D               ; BUMP DEPOSIT POINTER
RESER:  LDAX    D               ; GET A BYTE FROM RESERVED WORD LIST
        ANI     127             ; GET RID OF SIGN BIT
        JZ      TABEND          ; END OF RESERVED WORD TABLE
        CMP     M               ; TWO CHARS THE SAME?
        JNZ     NTMIS           ; NO, DIFFERENT
        LDAX    D               ; GET RESERVED WORD BYTE
        ORA     A               ; SET CONDITION CODES
        JP      NXTRES          ; IF SIGN SET, RESERVED WORD FOUND
FOUND:  POP     PSW             ; TAKE OFF GARBAGE ORIG POINTER
        MOV     A,B             ; GET RESERVED WORD #
        ORI     128             ; SET MSB TO FLAG AS RESERVED WORD
        DB      0F2H            ; "JP" AROUND THE POP H AND MOV A,M
TABEND: POP     H               ; GET BACK ORIG POINTER
        MOV     A,M             ; GET BACK ORIG CHAR
        POP     D               ; GET STUFF POINTER BACK
STUFFH: INX     H               ; ENTRY TO BUMP (H,L)
        STAX    D               ; SAVE CHARACTER IN CRUNCHED LINE
        INX     D               ; BUMP SAVE POINTER
        INR     C               ; BUMP CRUNCHED CHARACTER COUNT
        SUI     ':'             ; SEE IF IT IS A COLON
        JZ      COLIS           ; IF SO ALLOW CRUNCHING AGAIN
        CPI     DATATK-':'      ; SEE IF IT IS A DATA TOKEN
        JNZ     NODATT
COLIS:  STA     DORES           ; SETUP FLAG
NODATT: SUI     REMTK-':'       ; WAS IT A REM STATEMENT
        JNZ     KLOOP           ; KEEP LOOPING
        MOV     B,A             ; REM DOESN'T STOP ON '"', ONLY ON A ZERO
STR1:   MOV     A,M             ; GET A CHAR
        ORA     A               ; SET CONDITION CODES
        JZ      CRDONE          ; IF END OF LINE THEN DONE
        CMP     B               ; END OF GOBBLE
        JZ      STUFFH          ; IF YES, DONE WITH STRING
STRNG:  INX     H               ; INCREMENT TEXT POINTER
        STAX    D               ; STORE IT AWAY
        INR     C               ; BUMP COUNT
        INX     D               ; AND POINTER
        JMP     STR1            ; KEEP LOOPING

NTMIS:  POP     H               ; RESTORE TEXT STRING
        PUSH    H               ; AND SAVE IT BACK
        INR     B               ; INCREMENT RESERVED WORD #
        XCHG                    ; RESLST POINTER INTO (H,L)
NTMIS1: ORA     M               ; TEST BITS IN RESERVED WORD LIST
        INX     H               ; SKIP MORE
        JP      NTMIS1
        XCHG                    ; RESLST POINTER INTO (D,E), TEXT POINTER INTO (H,L)
        JMP     RESER           ; DONE, MOVE TO NEXT RESERVED WORD

CRDONE: LXI     H,BUFMIN        ; LEAVE WITH (H,L) POINTER TO START OF LINE
        STAX    D               ; NEED THREE 0'S ON THE END
        INX     D               ; ONE FOR END-OF-LINE
        STAX    D               ; AND 2 FOR A ZERO LINK
        INX     D               ; SINCE IF THIS IS A DIRECT STATEMENT
        STAX    D               ; IT MUST LOOK LIKE THE END OF A PROGRAM
        RET                     ; END OF CRUNCHING

; -----------------------------------------------------------------------------
; INLIN: LINE INPUT ROUTINE (Pages 26-27, lines 2458-2538)
; READS CHARACTERS INTO BUF USING '_' AS DELETE CHAR AND '@' AS LINE DELETE.
; -----------------------------------------------------------------------------
LINLIN: DCR     B               ; BACK ARROW SO DECREMENT COUNT
        DCX     H               ; BACK UP POINTER
        IF REALIO NE 0
        OUTCHR
        ENDIF
        JNZ     INLINC          ; NOT TOO MANY SO CONTINUE
INLINN:
        IF REALIO NE 0
        OUTCHR                  ; PRINT THE @, OR A SECOND _ IF THERE WERE TOO MANY
        ENDIF
        CALL    CRDO            ; TYPE A CRLF
INLIN:  LXI     H,BUF
        MVI     B,1             ; CHARACTER COUNT
INLINC: CALL    INCHR           ; GET A CHARACTER
        CPI     7               ; IS IT BOB ALBRECHT RINGING THE BELL
        JZ      GOODCH          ; FOR SCHOOL KIDS?
        CPI     13              ; IS IT A CARRIAGE RETURN?
        JZ      FININL          ; IF SO FINISH UP
        CPI     32              ; CHECK FOR FUNNY CHARACTERS
        JC      INLINC
        CPI     125             ; BIG ONES BAD TOO
        JNC     INLINC
        CPI     '@'             ; LINE DELETE?
        JZ      INLINN
        CPI     '_'             ; CHARACTER DELETE?
        JZ      LINLIN
GOODCH: MOV     C,A
        MOV     A,B
        CPI     BUFLEN
        MVI     A,7             ; GET A BELL IN CASE LINE TOO LONG
        JNC     OUTBEL          ; LINE TOO LONG, RING BELL
        MOV     A,C
        MOV     M,C             ; STORE THIS CHARACTER
        INX     H
        INR     B
OUTBEL:
        IF REALIO NE 0
        OUTCHR
        ENDIF
        JMP     INLINC

; -----------------------------------------------------------------------------
; OUTCON, LPT OUTPUT, TTYCHR, INCHR (Pages 27-28, lines 2539-2654)
; -----------------------------------------------------------------------------
OUTCON:
        IF CONTRW NE 0
        JNZ     PPSWRT          ; NO, DO OUTPUT
        ENDIF
        IF REALIO NE 0          ; MITS I/O
        IF LPTSW NE 0
        LDA     PRTFLG          ; SEE IF WE WANT TO TALK TO LPT
        ORA     A               ; TEST BITS
        JZ      TTYCHR          ; IF ZERO THEN NOT
        POP     PSW             ; GET CHARACTER WE WANT TO PRINT
        PUSH    PSW
        CPI     13              ; IS IT CARRIAGE RETURN?
        CZ      PRINTW          ; FORCE OUT A LINE
        JC      PPSWRT          ; IF FUNNY CONTROL CHARACTER (LF) DO NOTHING
        LDA     LPTPOS          ; WHERE ARE WE?
        CPI     LPTLEN          ; AT THE END?
        CNC     PRINTW          ; YES, START OVER
        INR     A
        STA     LPTPOS
LPTWAT: IN      2
        ANI     2
        JZ      LPTWAT
        POP     PSW
        OUT     3               ; SEND OUT CHAR
        RET                     ; RETURN
PATLPT: DS      20
FINLPT: XRA     A               ; RESET PRINT FLAG SO OUTPUT GOES TO THE TERMINAL
        STA     PRTFLG
        LDA     LPTPOS          ; SEE IF ANY LEFTOVERS MUST BE FORCED OUT
        ORA     A
        RZ
PRINTW: IN      2               ; MAKE SURE LAST PRINT FINISHED BY TESTING DONE BIT
        ANI     2
        JZ      PRINTW
; SEE IF BUFFER MUST BE EMPTIED
        LDA     LPTPOS
        ORA     A               ; CHARACTERS IN THE BUFFER?
        JZ      PRINTX          ; IF SO DON'T CLEAR THE BUFFER
        MVI     A,4             ; OTHERWISE BUFFER MUST BE EMPTIED
        OUT     2               ; CLEAR THE BUFFER
                                ; TO PRINT A BLANK LINE
PRINTX: MVI     A,1             ; TELL LPT TO PRINT
        OUT     2               ; STATUS REG
        DCR     A               ; (A)=0
        STA     LPTPOS          ; RESET LINE PRINT POSITION
        RET
        ENDIF
        ENDIF
TTYCHR:
        POP     PSW             ; GET THE CHARACTER
        PUSH    PSW             ; AND SAVE IT AGAIN
        CPI     32              ; IS THIS A MEANINGFUL CHARACTER?
        JC      TRYOUT          ; IF IT'S A NON-PRINTING CHARACTER DON'T INCLUDE IT IN TTYPOS
        LDA     TTYPOS          ; SEE IF PRINT HEAD IS AT THE END OF THE LINE
        CPI     LINLEN          ; MODIFIED BY "TERMINAL WIDTH?" QUESTION IN INIT
LINPT1  EQU     $-1
        CZ      CRDO            ; TYPE CRLF AND SET TTYPOS AND (A)=0 IF SO
        INR     A               ; INCREMENT TTYPOS SINCE WE'RE GOING TO PRINT A CHARACTER
        STA     TTYPOS          ; STORE NEW PRINT HEAD POSITION
TRYOUT:
        IF REALIO NE 0
NOPRIN: IN      0               ; GET STATUS
CNLCA1  EQU     $-1             ; CONSOLE COMMAND CHANGE LOC
        ANI     ODONE           ; OK TO SEND CHAR
        JNZ     NOPRIN          ; KEEP LOOPING
        POP     PSW             ; GET CHARACTER BACK
        OUT     TTOCHN          ; SEND OUT THE CHAR
CNLCB1  EQU     $-1             ; CONSOLE COMMAND CHANGE LOC
        RET                     ; RETURN FROM OUTCHR
        ELSE
; SIMULATOR OUTCHR
        POP     PSW
        RET
        ENDIF

INCHR:
        IF REALIO NE 0
TRYIN:  IN      0               ; GET STATUS
CNLCA2  EQU     $-1             ; CONSOLE COMMAND CHANGE LOC
        ANI     IDONE           ; TEST BIT
        JNZ     TRYIN           ; GO BACK & DO IT AGAIN
        IN      TTICHN          ; GET A CHAR
CNLCB2  EQU     $-1             ; CONSOLE COMMAND CHANGE LOC
        ANI     127             ; GET RID OF PARITY BIT
        IF CONTRW NE 0
        CPI     CONTW           ; IS IT SUPPRESS OUTPUT?
        RNZ
        LDA     CNTWFL
        CMA                     ; COMPLEMENT ITS STATE
        STA     CNTWFL          ; SAVE BACK
        ENDIF
        RET
        ELSE
; SIMULATOR INCHR
        RET
        ENDIF

; =============================================================================
; THE "LIST" COMMAND (8K) (Pages 28-29, lines 2655-2710)
; =============================================================================
        IF LPTSW NE 0
LLIST:  MVI     A,1             ; GET NON ZERO VALUE
        STA     PRTFLG          ; SAVE IN I/O FLAG
        ENDIF
LIST:   CALL    LINGET          ; GET LINE NUMBER INTO (D,E)
        RNZ                     ; MUST BE A TERMINATOR OR ERROR
        POP     B               ; GET RID OF NEWSTT RETURN ADDR
        CALL    FNDLIN          ; FIND LINE GREATER THAN OR EQUAL TO (D,E)
        PUSH    B               ; SAVE START POINTER
LIST4:  POP     H               ; GET POINTER TO LINE
        PUSHM                   ; PUSH LINK
        POP     B               ; GET NEXT LINE
        MOV     A,B             ; SEE IF END OF CHAIN
        ORA     C
        JZ      READY
        IF LISTEN NE 0
        CALL    ISCNTC          ; CHECK FOR CONTROL-C
        ENDIF
        PUSH    B               ; PUT BACK ON
        CALL    CRDO            ; DO CRLF TO START OUT
        PUSHM                   ; PUSH LINE #
        XTHL                    ; GET LINE # INTO (H,L) AND WE WANT (H,L) ON THE STACK
        CALL    LINPRT          ; PRINT AS INT WITHOUT LEADING SPACE
        MVI     A,' '
PRIT4:  POP     H               ; RESTORE POINTER TO START OF TEXT
PLOOP:  OUTCHR                  ; ALWAYS A SPACE AFTER THE LINE #
        MOV     A,M             ; GET A CHARACTER FROM LINE
        ORA     A               ; IS IT A RESERVED WORD
        INX     H               ; INCREMENT POINTER INTO TEXT
        JZ      LIST4           ; ZERO, END OF LINE
        JP      PLOOP           ; REGULAR CHAR, JUST PRINT IT
        SUI     127             ; GET RID OF SIGN BIT AND ADD ONE
        MOV     C,A             ; GET RESERVED WORD # IN C
        PUSH    H               ; SAVE CURRENT POSIT
        LXI     D,RESLST        ; GET RESLST POINTER
RESRCH: PUSH    D               ; SAVE
RESCR1: LDAX    D               ; GET CHARACTER FROM RESLST
        INX     D               ; BUMP RESLST POINTER
        ORA     A               ; TEST BITS
        JP      RESCR1          ; NOT AT END OF RESERVED WORD YET
        DCR     C               ; DECREMENT CHAR
        POP     H               ; POP START POINTER HERE
        JNZ     RESRCH          ; NOT AT END OF RESLST YET
; HERE WHEN FOUND RIGHT RESERVED WORD
PRIT3:  MOV     A,M             ; GET A CHARACTER FROM RESERVED WORD
        ORA     A               ; SET CONDITION CODES
        JM      PRIT4
        OUTCHR
        INX     H               ; BUMP RESLST POINTER
        JMP     PRIT3           ; PRINT THE REST

; =============================================================================
; "FOR" STATEMENT (Pages 29-30, lines 2711-2845)
; A FOR ENTRY ON THE STACK HAS THE FOLLOWING FORMAT (TOTAL 16 BYTES):
;   LOW ADDRESS:
;     TOKEN (FORTK IN HIGH BYTE) 1 BYTE
;     A POINTER TO THE LOOP VARIABLE 2 BYTES
;     A BYTE REFLECTING THE SIGN OF THE INCREMENT 1 BYTE
;     THE STEP 4 BYTES
;     THE UPPER VALUE 4 BYTES
;     THE LINE # OF THE "FOR" STATEMENT 2 BYTES
;     A TEXT POINTER INTO THE "FOR" STATEMENT 2 BYTES
;   HIGH ADDRESS
; =============================================================================
FOR:
        MVI     A,100
        STA     SUBFLG          ; DON'T RECOGNIZE SUBSCRIPTED VARIABLES
        CALL    LET             ; READ THE VARIABLE AND ASSIGN IT THE CORRECT INITIAL VALUE
                                ; AND STORE A POINTER TO THE VARIABLE IN (TEMP)
        XTHL                    ; SAVE TEXT PTR ON THE STACK
        CALL    FNDFOR          ; MUST HAVE VARIABLE POINTER IN (D,E)
        POP     D               ; (D,E)=TEXT POINTER
        JNZ     NOTOL           ; IF NO MATCHING ENTRY, DON'T ELIMINATE ANYTHING
        DAD     B               ; IN THE CASE OF "FOR" WE ELIMINATE THE MATCHING ENTRY
                                ; AS WELL AS EVERYTHING AFTER IT
        SPHL                    ; DO THE ELIMINATION
NOTOL:  XCHG                    ; (H,L)=TEXT POINTER
        CALL    GETSTK
        DB      8               ; MAKE SURE 16 BYTES ARE AVAILABLE OFF OF THE STACK
        PUSH    H               ; REALLY SAVE THE TEXT POINTER
        CALL    DATA            ; GET AN (H,L) THAT POINTS JUST BEYOND THE TERMINATOR
        XTHL                    ; PUT (H,L) POINTER TO TERMINATOR ON THE STACK
                                ; AND RESTORE (H,L) AS TEXT POINTER
        PUSH    H               ; PUSH THE TEXT POINTER ONTO THE STACK
        LHLD    CURLIN          ; (H,L) GET THE CURRENT LINE #
        XTHL                    ; NOW THE CURRENT LINE # IS ON THE STACK AND (H,L) IS TEXT PTR
        CALL    CHKNUM
        SYNCHK  TOTK            ; "TO" IS NECESSARY
        CALL    FRMNUM          ; READ FINAL VALUE
        CALL    MOVRF           ; GET THE STUFF
        PUSH    B               ; OPPOSITE OF PUSHR
        PUSH    D               ; SAVE THE SIGN OF THE INCREMENT
        LXI     B,8100H         ; $CODE+^O201*256
        MOV     D,C
        MOV     E,D             ; GET 1.0 IN THE REGISTERS
        MOV     A,M             ; GET TERMINATING CHARACTER
        CPI     STEPTK          ; DO WE HAVE "STEP" ?
        MVI     A,1             ; SETUP DEFAULT SIGN
        JNZ     ONEON           ; PUSH SOME CONSTANTS ON IF NOT
        CHRGET
        CALL    FRMNUM          ; READ THE STEP
        PUSH    H
        CALL    MOVRF           ; SET UP THE REGISTERS
        POP     H
        FSIGN                   ; GET THE SIGN OF THE INCREMENT
ONEON:  PUSH    B               ; PUT VALUE ON BACKWARDS
        PUSH    D               ; OPPOSITE OF PUSHR
IFORDN: PUSH    PSW             ; SAVE THE SIGN OF THE INCREMENT
        INX     SP              ; A ONE BYTE ENTRY ONLY
        PUSH    H
        LHLD    TEMP            ; GET THE POINTER TO THE VARIABLE BACK
        XTHL                    ; PUT THE POINTER TO THE VARIABLE ONTO THE STACK
                                ; AND RESTORE THE TEXT POINTER
NXTCON: MVI     B,FORTK         ; PUT A "FOR" TOKEN ONTO THE STACK
        PUSH    B
        INX     SP              ; THE "TOKEN" ONLY TAKES ONE BYTE OF STACK SPACE
                                ; FALLS INTO NEWSTT

; =============================================================================
; NEW STATEMENT FETCHER (Pages 31-32, lines 2846-2981)
; =============================================================================
NEWSTT:
        IF LISTEN NE 0
        IN      0               ; CHECK FOR A CHARACTER WITHOUT DOING A "CALL" FOR SPEED
CNLCA4  EQU     $-1
        ANI     IDONE           ; CHARACTER THERE?
        CZ      CNTCCN          ; SEE IF IT'S CONTROL-C
        ENDIF
        SHLD    TEMP            ; USED BY CONTINUE AND INPUT AND CLEAR
                                ; TO REMEMBER HOW TO RESTART THIS STATEMENT
        IF LPTSW NE 0
        XRA     A               ; FORCE PRINT TO GO TO TTY AFTER LPRINT
        STA     PRTFLG
        ENDIF
        MOV     A,M             ; GET CURRENT CHARACTER WHICH TERMINATED LAST STATEMENT
        CPI     ':'             ; IS IT A COLON?
        JZ      GONE
        ORA     A
        JNZ     SNERR           ; MUST BE A ZERO
        INX     H
        MOV     A,M             ; CHECK POINTER TO SEE IF IT IS ZERO (END OF PROGRAM)
        INX     H
        ORA     M               ; OR IN HIGH PART
        JZ      ENDCON          ; RAN OFF THE END -- OK
        INX     H
        MOV     E,M
        INX     H
        MOV     D,M             ; GET LINE # IN (D,E)
        XCHG                    ; (H,L)=LINE #
        SHLD    CURLIN          ; SETUP CURLIN WITH THE CURRENT LINE #
        XCHG                    ; RESTORE THE TEXT POINTER
GONE:   CHRGET                  ; GET THE STATEMENT TYPE
        LXI     D,NEWSTT        ; PUSH ON A RETURN ADDRESS OF NEWSTT
        PUSH    D
GONE3:  RZ                      ; IF A TERMINATOR TRY AGAIN ("IF" COMES HERE)
GONE2:  SUI     ENDTK           ; "ON ... GOTO" AND "ON ... GOSUB" COME HERE
        JC      LET             ; MUST BE A LET
NUMCMD  EQU     SCRATK-ENDTK+1
        CPI     NUMCMD
        JNC     SNERR           ; SOME RESERVED WORD, BUT NOT A STATEMENT RESERVED WORD
        RLC                     ; MULTIPLY BY 2
        MOV     C,A
        MVI     B,0
        XCHG
        LXI     H,STMDSP        ; STATEMENT DISPATCH TABLE
        DAD     B               ; ADD ON OFFSET
        MOV     C,M             ; PUSH THE ADDRESS TO GO TO ONTO THE STACK
        INX     H
        MOV     B,M             ; PUSHM SAVES BYTES BUT NOT SPEED
        PUSH    B
        XCHG                    ; RESTORE THE TEXT POINTER
CHRGTR: INX     H               ; DUPLICATION OF CHRGET RST FOR SPEED
        MOV     A,M             ; SEE CHRGET RST FOR EXPLANATION
        CPI     ':'
        RNC

; CHRCON IS THE CONTINUATION OF THE CHRGET RST
CHRCON: CPI     ' '             ; MUST SKIP SPACES
        JZ      CHRGTR          ; GET ANOTHER CHARACTER
        CPI     '0'             ; ALL CHARACTERS GREATER THAN '9' HAVE RETURNED, SO SEE IF NUMERIC
        CMC                     ; MAKE NUMERICS HAVE CARRY ON
        INR     A               ; SET ZERO IF (A)=0
        DCR     A
        RET

; =============================================================================
; RESTORE, STOP, END, CONT, NULL, TRON/TROFF, ISLET, INTIDX, LINGET, CLEAR
; (Pages 32-35, lines 2982-3248)
; =============================================================================
RESTOR: XCHG                    ; SAVE (H,L) IN (D,E)
        LHLD    TXTTAB
        DCX     H               ; INITIALIZE DATPTR TO (TXTTAB)-1
RESFIN: SHLD    DATPTR          ; READ FINISHES COME TO RESFIN
        XCHG                    ; GET THE TEXT POINTER BACK
        RET

        IF LISTEN NE 0
ISCNTC: IN      0
CNLCA3  EQU     $-1             ; CONSOLE COMMAND CHANGE LOC
        ANI     IDONE
        RNZ                     ; IF NO CHARACTERS THEN NO ^C
CNTCCN: CALL    INCHR
        CPI     3               ; STOP CHARACTER IS ^C
        ENDIF
STOP:   RNZ                     ; RETURN IF NOT CONTROL-C AND MAKE SURE "STOP" HAS TERMINATOR
        DB      0F6H            ; "ORI" TO SETUP (A) AS A FLAG WHETHER TO TYPE BREAK MESSAGE
END:    RNZ                     ; MAKE SURE "END" STATEMENTS HAVE A TERMINATOR
        SHLD    TEMP            ; SAVE FOR "CONTINUE"
STPEND: POP     B               ; POP OFF NEWSTT ADDRESS
ENDCON: PUSH    PSW             ; SAVE THE MESSAGE FLAG (ZERO MEANS DON'T PRINT "BREAK")
        LHLD    CURLIN          ; SAVE CURLIN
        MOV     A,L
        ANA     H               ; SEE IF IT WAS DIRECT
        INR     A
        JZ      DIRIS           ; IF NOT SET UP FOR CONTINUE
        SHLD    OLDLIN          ; SAVE OLD LINE #
        LHLD    TEMP            ; GET POINTER TO START OF STATEMENT
        SHLD    OLDTXT          ; SAVE IT
DIRIS:
        IF CONTRW NE 0
        XRA     A
        STA     CNTWFL          ; FORCE OUTPUT
        ENDIF
        POP     PSW             ; GET BACK ^C FLAG
        LXI     H,BRKTXT        ; "BREAK"
        JNZ     ERRFIN          ; CALL STROUT AND FALL INTO READY
        JMP     READY           ; TYPE "OK"

        IF REALIO EQ 0
; PDP-10 SIMULATOR DDT ESCAPE (original: POP B / HHRZ 14,JOBDDT## / JRST @(14))
DDT:    POP     B               ; GET RID OF NEWSTT RETURN
        JMP     READY           ; SIMULATOR DDT BREAKPOINT PLACEHOLDER
        ENDIF

CONT:   RNZ                     ; MAKE SURE THERE IS A TERMINATOR
        MVI     E,ERRCN
        LHLD    OLDTXT          ; A STORED TEXT POINTER OF ZERO IS SETUP BY STKINI
                                ; AND INDICATES THERE IS NOTHING TO CONTINUE
        MOV     A,H
        ORA     L
        JZ      ERROR
        XCHG                    ; SAVE (H,L)
        LHLD    OLDLIN
        SHLD    CURLIN          ; SET UP OLD LINE # AS CURRENT LINE #
        XCHG                    ; RESTORE (H,L)
        RET

NULL:   CALL    GETBYT
        RNZ                     ; MAKE SURE THERE IS A TERMINATOR
        INR     A
        CPI     LINLEN          ; MAKE SURE THE NUMBER IS REASONABLE (CRDO WON'T WORK IF NOT)
LINPT2  EQU     $-1             ; TERMINAL WIDTH CHANGE LOCATION
        JNC     FCERR           ; "FUNCTION CALL" ERROR
        STA     NULCNT          ; CHANGE NUMBER OF NULLS
        RET


; TEST FOR A LETTER / CARRY ON = NOT A LETTER, CARRY OFF = A LETTER
ISLET:  MOV     A,M
        CPI     'A'
        RC                      ; IF LESS THAN "A", RETURN EARLY
        CPI     91              ; 91="Z"+1
        CMC
        RET

; INTIDX READS A FORMULA FROM THE CURRENT POSITION AND TURNS IT INTO A
; POSITIVE INTEGER, LEAVING THE RESULT IN (D,E). NEGATIVE ARGUMENTS NOT ALLOWED.
INTIDX: CHRGET
INTID2: CALL    FRMNUM
POSINT: FSIGN
        JM      FCERR           ; IF NEGATIVE BLOW HIM OUT
DEINT:  LDA     FAC             ; SEE IF ARG GREATER THAN 32767
        CPI     144
        JC      QINT
        MOVRI   144,128,0,0     ; REGISTERS = FLOATING -32768
        CALL    FCOMP           ; SEE IF FAC=REGISTERS
        MOV     D,C             ; SETUP D=128 E=0 FOR -32768
        RZ                      ; WAS -32768, (D,E) IS SET UP
ILLFUN:
FCERR:  MVI     E,ERRFC         ; TOO BIG, FUNCTION CALL ERROR
        JMP     ERROR

; LINGET READS A LINE # FROM THE CURRENT TEXT POSITION (0 TO 65529)
; ANSWER RETURNED IN (D,E). (H,L) UPDATED TO TERMINATING CHAR.
LINGET: DCX     H
LINGT2: LXI     D,0             ; ZERO ACCUMULATED LINE #
MORLIN: CHRGET
        RNC                     ; WAS IT A DIGIT
        PUSH    H
        PUSH    PSW
        LXI     H,6552          ; SEE IF THE LINE # IS TOO BIG
        COMPAR
        JC      SNERR           ; YES, SYNTAX ERROR
        MOV     H,D             ; SAVE (D,E)
        MOV     L,E
        DAD     D
        DAD     H
        DAD     D
        DAD     H               ; PUTTING (D,E)*10 INTO (H,L)
        POP     PSW
        SUI     '0'
        MOV     E,A
        MVI     D,0
        DAD     D               ; ADD THE NEW DIGIT
        XCHG
        POP     H               ; GET BACK TEXT POINTER
        JMP     MORLIN

CLEAR:  JZ      CLEARC          ; IF NO FORMULA JUST CLEAR
        CALL    INTID2          ; GET AN INTEGER INTO (D,E)
        DCX     H
        CHRGET                  ; SEE IF IT'S THE END
        RNZ                     ; SHOULD FINISH THERE
        PUSH    H               ; SAVE TXTPTR
        LHLD    MEMSIZ          ; GET HIGHEST ADDRESS
        MOV     A,L             ; SUBTRACT (H,L)-(D,E) INTO (D,E)
        SUB     E
        MOV     E,A
        MOV     A,H
        SBB     D
        MOV     D,A
        JC      SNERR           ; WANTED MORE THAN TOTAL!
        LHLD    VARTAB          ; TOP LOCATION IN USE
        LXI     B,40            ; LEAVE BREATHING ROOM
        DAD     B
        COMPAR                  ; ROOM?
        JNC     OMERR           ; NO, DON'T EVEN CLEAR
        XCHG                    ; NEW STACK LOCATION (H,L)
        SHLD    STKTOP          ; SET UP NEW STACK LOCATION
        POP     H               ; REGAIN THE TEXT POINTER
        JMP     CLEARC          ; GO CLEAR

; =============================================================================
; RUN, GOTO, GOSUB, RETURN, DATA, REM, ELSE (Pages 35-37, lines 3249-3449)
; =============================================================================
RUN:    JZ      RUNC            ; NO LINE # ARGUMENT: CLEAN UP & RETURN TO NEWSTT
        CALL    CLEARC          ; CLEAN UP -- RESET THE STACK, DATPTR, VARIABLES...
        LXI     B,NEWSTT
        JMP     RUNC2           ; PUT "NEWSTT" ON AND FALL INTO "GOTO"

; A GOSUB ENTRY ON THE STACK HAS THE FOLLOWING FORMAT (5 BYTES):
;   TOKEN EQUAL TO GOSUTK (1 BYTE)
;   THE LINE # OF THE GOSUB STATEMENT (2 BYTES)
;   A POINTER INTO THE TEXT OF THE GOSUB (2 BYTES)
GOSUB:  CALL    GETSTK
        DB      3               ; MAKE SURE THERE IS ROOM
        POP     B               ; POP OFF RETURN ADDRESS OF "NEWSTT"
        PUSH    H               ; REALLY PUSH THE TEXT POINTER
        PUSH    H               ; SAVE TEXT POINTER
        LHLD    CURLIN          ; GET THE CURRENT LINE #
        XTHL                    ; PUT CURLIN ON THE STACK AND (H,L)=TEXT PTR
        MVI     D,GOSUTK        ; LEAVE A GOSUB TOKEN ON THE STACK
        PUSH    D
        INX     SP              ; THE GOSUB TOKEN TAKES ONLY ONE BYTE
RUNC2:  PUSH    B               ; RESTORE RETURN ADDRESS OF "NEWSTT"

GOTO:   CALL    LINGET          ; PICK UP THE LINE # AND PUT IT IN (D,E)
        CALL    REM             ; SKIP TO THE END OF THIS LINE
        PUSH    H               ; SAVE THE POINTER
        LHLD    CURLIN          ; GET THE CURRENT LINE #
        COMPAR                  ; COMPARE (D,E) WITH CURLIN TO SEE WHETHER TO
                                ; SEARCH FORWARD FROM HERE OR FROM START OF TXTTAB
        POP     H               ; (H,L)=CURRENT POINTER
        INX     H               ; POINT AT THE LINK BEYOND IT
        CC      LOOP            ; SEARCH FROM THIS POINT
        CNC     FNDLIN          ; SEARCH FROM THE BEGINNING
        MOV     H,B
        MOV     L,C
        DCX     H
        RC                      ; IF A MATCH WE ARE DONE
USERR:  MVI     E,ERRUS
        JMP     ERROR           ; NO MATCH -> GIVE A "US" ERROR

RETURN: RNZ                     ; BLOW HIM UP IF THERE ISN'T A TERMINATOR
        MVI     D,255           ; MAKE SURE THIS VARIABLE POINTER IN (D,E) NEVER MATCHES
        CALL    FNDFOR          ; GO PAST ALL THE "FOR" ENTRIES
        SPHL                    ; UPDATE THE STACK
        CPI     GOSUTK
        MVI     E,ERRRG         ; ERROR ERRRG IS "RETURN WITHOUT GOSUB"
        JNZ     ERROR
        POP     H               ; GET LINE # "GOSUB" WAS FROM
        SHLD    CURLIN          ; PUT IT INTO CURLIN
        LXI     H,NEWSTT
        XTHL                    ; PUT RETURN ADDRESS OF "NEWSTT" BACK ONTO THE STACK,
                                ; GET TEXT POINTER FROM "GOSUB", SKIP OVER LINE # ARGUMENT
DATA:   DB      01H, ':'        ; "LXI B," TO PICK UP ':' INTO C AND SKIP MVI C,0
; NOTE: REM MUST PRESERVE (D,E) BECAUSE OF "GOTO" AND ERROR
REM:    MVI     C,0             ; THE ONLY TERMINATOR IS 0 (0EH, 00H -> NOP FROM DATA)
        MVI     B,0             ; INSIDE QUOTES THE ONLY TERMINATOR IS ZERO
EXCHQT: MOV     A,C             ; WHEN A QUOTE IS SEEN THE SECOND TERMINATOR IS TRADED
        MOV     C,B
        MOV     B,A
REMER:  MOV     A,M             ; GET THE CHARACTER
        ORA     A               ; ZERO IS ALWAYS A TERMINATOR
        RZ
        CMP     B               ; TEST FOR THE OTHER TERMINATOR
        RZ
        INX     H
        CPI     34              ; IS IT A QUOTE?
        JZ      EXCHQT          ; IF SO TIME TO TRADE
        JMP     REMER

; =============================================================================
; "LET" STATEMENT (Pages 37-38, lines 3450-3580)
; =============================================================================
LET:    CALL    PTRGET          ; GET THE POINTER TO THE VARIABLE NAMED IN TEXT
                                ; AND PUT IT ON THE STACK
        SYNCHK  EQULTK          ; CHECK FOR "="
REDINP:
        LDA     VALTYP
        PUSH    PSW
        PUSH    D
        CALL    FRMEVL          ; GET THE VALUE OF THE FORMULA INTO FAC
        XTHL                    ; (H,L)=POINTER TO VARIABLE, TEXT POINTER ON TOP OF STACK
        SHLD    TEMP            ; SAVE VARIABLE POINTER FOR "FOR"
        POP     D               ; GET TEXT POINTER OFF
        POP     PSW             ; GET THE VALTYP OF THE VARIABLE INTO (A)
        PUSH    D               ; RESAVE THE TEXT POINTER
        RAR                     ; CARRY SET FOR STRING, OFF FOR NUMERIC
        CALL    CHKVAL          ; MAKE SURE VALTYP MATCHES CARRY
        JZ      COPNUM          ; IF A NUMBER COPY
INPCOM: PUSH    H               ; SAVE POINTER AT VARIABLE
        LHLD    FACLO           ; GET POINTER TO THE DESCRIPTOR OF THE RESULT
        PUSH    H               ; SAVE THE POINTER AT THE DESCRIPTOR
        INX     H
        INX     H
        PUSHM
        POP     D
        LHLD    STKTOP          ; SEE IF IT POINTS INTO STRING SPACE
        COMPAR
        POP     D               ; GET BACK THE POINTER AT THE DESCRIPTOR
        JNC     DNTCPY          ; DON'T COPY LITERALS
        LHLD    VARTAB          ; NOW SEE IF IT'S A VARIABLE BY SEEING IF DESCRIPTOR
        COMPAR                  ; IS BEYOND (VARTAB), IF SO COPY
        MOV     E,L
        MOV     D,H
        CC      STRCPY
DNTCPY: LDAX    D               ; GET THE LENGTH AND SAVE IT
        PUSH    PSW             ; SINCE WE ARE GOING TO SET IT TO 0 SO FRETMP DOESN'T
        XRA     A               ; UPDATE FRETOP (ELIMINATING NULL STRING IN FRETMP IS HARMLESS)
        STAX    D               ; PUT 0 IN THE LENGTH FIELD
        CALL    FRETMP          ; FREE IT UP
        POP     PSW             ; GET LENGTH BACK
        MOV     M,A             ; REPLACE IT (FRETMP RETURNS (D,E) IN (H,L))
        XCHG                    ; PUT THE DESCRIPTOR POINTER BACK IN (D,E)
        POP     H               ; GET THE PLACE OF THE NEW VARIABLE
        CALL    MOVE            ; COPY THE DESCRIPTOR
        POP     H               ; GET THE TEXT POINTER BACK
        RET
COPNUM:
        PUSH    H               ; SAVE THE VARIABLE POINTER FOR "FOR"
        CALL    MOVMF           ; TRANSFER THE VALUE
        POP     D               ; "FOR" WANTS VARIABLE POINTER IN (D,E) FOR FNDFOR
        POP     H               ; GET THE TEXT POINTER
        RET

; =============================================================================
; ON GOTO / ON GOSUB CODE (Page 39, lines 3581-3614)
; =============================================================================
ONGOTO: CALL    GETBYT          ; GET VALUE INTO (E)
        MOV     A,M             ; GET THE TERMINATOR BACK
        MOV     B,A             ; SAVE THIS CHARACTER FOR LATER
        CPI     GOSUTK          ; AN "ON ... GOSUB" PERHAPS?
        JZ      ISGOSU          ; YES, SOME FEATURE USE
        SYNCHK  GOTOTK          ; OTHERWISE MUST BE "GOTO"
        DCX     H               ; BACK UP CHARACTER POINTER
ISGOSU: MOV     C,E             ; PUT COUNT INTO (C)
LOOPON: DCR     C               ; SEE IF ENOUGH SKIPS
        MOV     A,B             ; PUT DISPATCH CHARACTER IN PLACE
        JZ      GONE2           ; IF DONE, GO OFF
        CALL    LINGT2          ; SKIP OVER A LINE #
        CPI     44              ; A COMMA
        RNZ                     ; IF A COMMA DOESN'T DELIMIT THE END OF THE LAST LINE #, END
        JMP     LOOPON          ; CONTINUE GOBBLING LINE #S

; =============================================================================
; IF ... THEN ... ELSE CODE (Pages 39-40, lines 3615-3739)
; =============================================================================
IF:     CALL    FRMEVL          ; EVALUATE A FORMULA
        MOV     A,M             ; GET TERMINATING CHARACTER OF FORMULA
        CPI     GOTOTK          ; ALLOW "GOTO" AS WELL
        JZ      OKGOTO
        SYNCHK  THENTK          ; MUST HAVE A THEN
        DCX     H
OKGOTO:
        FSIGN                   ; 0=FALSE ALL OTHERS=TRUE
        JZ      REM             ; IF TEST FAILED -- JUST SKIP REST OF THE LINE
DOCOND: CHRGET                  ; PICK UP THE FIRST LINE # CHARACTER
        JC      GOTO            ; LINE NUMBER MEANS "GOTO"
        JMP     GONE3           ; INTERPRET NEW STATEMENT


; =============================================================================
; PRINT CODE (Pages 41-43, lines 3740-3988)
; =============================================================================
        IF LPTSW NE 0
LPRINT: MVI     A,1             ; SAY NON ZERO
        STA     PRTFLG          ; SAVE AWAY
        ENDIF
NEWCHR: DCX     H
MORPR:  CHRGET                  ; GET ANOTHER CHARACTER
PRINT:  JZ      CRDO            ; IF WE SEE A TERMINATOR GO TYPE A CRLF
PRINTC: RZ                      ; HERE AFTER SEEING TAB(X) OR , OR ;
                                ; IN WHICH CASE A TERMINATOR DOES NOT MEAN TYPE A CRLF
        CPI     TABTK           ; THE TAB FUNCTION?
        JZ      TABER
        CPI     SPCTK           ; THE SPC FUNCTION?
        JZ      TABER
        PUSH    H               ; SAVE THE TEXT POINTER
        CPI     44              ; IS IT A COMMA?
        JZ      COMPRT
        CPI     59              ; IS IT A ';'
        JZ      NOTABR
        POP     B               ; GET RID OF OLD TEXT POINTER
        CALL    FRMEVL          ; BACK UP ONE CHARACTER AND READ THAT ONE AGAIN
        DCX     H               ; BACKUP FROM TERMINATOR
        PUSH    H               ; SAVE TEXT POINTER
        LDA     VALTYP
        ORA     A
        JNZ     STRDON          ; WAS IT A STRING FORMULA?
        CALL    FOUT            ; MAKE A NUMBER INTO A STRING
        CALL    STRLIT          ; MAKE IT A STRING
        LHLD    FACLO           ; GET THE POINTER
        IF LPTSW NE 0
        LDA     PRTFLG          ; LPT OR TTY?
        ORA     A
        JZ      ISTTY
        LDA     LPTPOS
        ADD     M               ; WILL THIS NUMBER OVERLAP?
        CPI     LPTLEN
        JMP     LINCHK
        ENDIF
ISTTY:  LDA     TTYPOS          ; SEE WHERE WE ARE
        ADD     M               ; ADD THIS LENGTH
        CPI     LINLEN          ; SEE IF GREATER THAN THE LINE LENGTH
LINPT3  EQU     $-1
LINCHK: CNC     CRDO            ; IF SO CRLF
        CALL    STRPRT          ; PRINT THE NUMBER
        MVI     A,' '           ; ALWAYS END WITH A SPACE
        OUTCHR
        XRA     A
STRDON: CNZ     STRPRT          ; JUST PRINT STRINGS
        POP     H
        JMP     MORPR           ; PRINT SOME MORE

FININL: MVI     M,0             ; PUT A ZERO AT THE END OF BUF
        LXI     H,BUFMIN        ; SETUP POINTER
CRDO:
        IF LPTSW NE 0
        LDA     PRTFLG
        ORA     A
        JNZ     PRINTW
        ENDIF
        MVI     A,13
        STA     TTYPOS          ; MAKE TTYPOS LESS THAN LINE LENGTH SO CRDO WON'T BE CALLED AGAIN
        OUTCHR
        MVI     A,10
        OUTCHR
CRFIN:  LDA     NULCNT          ; GET NUMBER OF NULLS
PRTNUL: DCR     A
        STA     TTYPOS          ; EVENTUALLY SETUP TTYPOS=0
        RZ                      ; ALL NULLS DONE (A)=0 (SOME ROUTINES DEPEND ON CRDO & CRFIN
                                ; RETURNING (A)=0 AND Z TRUE)
        PUSH    PSW             ; SAVE THE COUNT
        XRA     A               ; (A)= A NULL
        OUTCHR                  ; SEND IT OUT
        POP     PSW             ; RESTORE THE COUNT
        JMP     PRTNUL          ; LOOP PRINTING NULLS


COMPRT:
        IF LPTSW NE 0
        LDA     PRTFLG          ; OUTPUT TO THE LINE PRINTER?
        ORA     A               ; NON-ZERO MEANS YES
        JZ      ISCTTY          ; NO, DO TELETYPE COMMA
        LDA     LPTPOS          ; GET LINE PRINTER POSITION
NLPPOS  EQU     ((LPTLEN/CLMWID)-1)*CLMWID
        CPI     NLPPOS          ; POSITION BEYOND WHICH NO MORE COMMA FIELDS
        JMP     CHKCOM          ; USE TELETYPE CHECK
ISCTTY:
        ENDIF
        LDA     TTYPOS          ; GET TELETYPE POSITION
NUTPOS  EQU     ((LINLEN/CLMWID)-1)*CLMWID
        CPI     NUTPOS          ; POSITION BEYOND WHICH NO MORE COMMA FIELDS
LINPT4  EQU     $-1             ; FIXED UP BY "TERMINAL WIDTH" QUESTION
CHKCOM: CNC     CRDO            ; TYPE CRLF
        JNC     NOTABR          ; AND QUIT IF BEYOND THE LAST COMMA FIELD
MORCOM: SUI     CLMWID          ; GET (A) MODULUS CLMWID
        JNC     MORCOM
        CMA                     ; WE WANT TO FILL THE PRINT POSITION OUT TO AN EVEN CLMWID
        JMP     ASPA2           ; GO PRINT (A)+1 SPACES

TABER:
        PUSH    PSW             ; REMEMBER IF (A)=SPCTK OR TABTK
        CALL    GTBYTC          ; GET VALUE INTO (E)
        SYNCHK  ')'
        DCX     H
        POP     PSW             ; GET BACK SPCTK OR TABTK
        CPI     SPCTK           ; WAS IT SPCTK?
        PUSH    H               ; SAVE THE TEXT POINTER
        MOV     A,E             ; FOR "SPC" PUT THE FORMULA VALUE IN (A)
        JZ      ASPAC
        IF LPTSW NE 0
        LDA     PRTFLG          ; LINE PRINTER OR TTY?
        ORA     A               ; NON-ZERO MEANS LPT
        JZ      TTYIST
        LDA     LPTPOS          ; GET LINE PRINTER POSITION
        JMP     DOSIZT
TTYIST:
        ENDIF
        LDA     TTYPOS
DOSIZT: CMA                     ; PRINT (E)-(A) SPACES
        ADD     E
        JNC     NOTABR          ; IF NEGATIVE, DON'T PRINT ANY SPACES
ASPA2:  INR     A
ASPAC:  MOV     B,A             ; (B)=NUMBER OF SPACES TO PRINT
        MVI     A,' '           ; (A)=SPACE
REPOUT: OUTCHR                  ; PRINT (A)
        DCR     B               ; DECREMENT THE COUNT
        JNZ     REPOUT
NOTABR: POP     H               ; PICK UP TEXT POINTER
        CHRGET                  ; AND THE NEXT CHARACTER
        JMP     PRINTC          ; AND SINCE WE JUST PRINTED SPACES, DON'T CALL CRDO IF EOL

; =============================================================================
; INPUT AND READ CODE (Pages 43-46, lines 3989-4340)
; =============================================================================
TRYAGN: DB      '?REDO FROM STAR','T'+80H
        ACRLF
        DB      0
; WHEN DATA TYPED IN OR IN "DATA" STATEMENTS IS IMPROPERLY FORMATTED:
; FOR "INPUT" WE START AGAIN; FOR "DATA" GIVE SYNTAX ERROR AT DATA LINE.
TRMNOK: LDA     FLGINP          ; WAS IT READ OR INPUT?
        ORA     A               ; ZERO=INPUT
        JNZ     DATSNE          ; GIVE ERROR AT DATA LINE
        POP     B               ; GET RID OF THE POINTER INTO THE VARIABLE LIST
        LXI     H,TRYAGN
        CALL    STROUT          ; PRINT "?REDO FROM START"
        LHLD    TEMP            ; START ALL OVER BY GOING BACK
        RET                     ; TO NEWSTT POINTING AT THE START OF THE "INPUT" STATEMENT

INPUT:
        CPI     34              ; IS IT A QUOTE?
        IF CONTRW NE 0
        MVI     A,0             ; BE TALKATIVE
        STA     CNTWFL          ; FORCE OUTPUT
        ENDIF
        JNZ     NOTQTI          ; IF NOT NO MESSAGE
        CALL    STRLTI          ; MAKE THE MESSAGE A STRING
        SYNCHK  59              ; MUST END WITH SEMI-COLON
        PUSH    H               ; REMEMBER WHERE IT ENDED
        CALL    STRPRT          ; PRINT IT OUT
        POP     H
NOTQTI: PUSH    H
        CALL    ERRDIR          ; USE COMMON ROUTINE SINCE DEF IS ALSO ILLEGAL DIRECT
GETAGN: CALL    QINLIN          ; TYPE '?' AND INPUT A LINE OF TEXT
        INX     H               ; IF NO INPUT WE QUIT
        MOV     A,M
        ORA     A
        DCX     H
        POP     B               ; TAKE OFF SINCE MAYBE LEAVING
        JZ      STPEND          ; IF EMPTY LEAVE
        PUSH    B               ; PUT BACK SINCE DIDN'T LEAVE
        JMP     INPCON

READ:   PUSH    H               ; SAVE THE TEXT POINTER
        LHLD    DATPTR          ; GET LAST DATA LOCATION
        DB      0F6H            ; "ORI" TO SET (A) NON-ZERO
INPCON: XRA     A               ; SET FLAG THAT THIS IS AN INPUT
        STA     FLGINP          ; STORE THE FLAG
        XTHL                    ; (H,L)=VARIABLE LIST POINTER, DATA POINTER ON STACK
        DB      01H             ; "LXI B," OVER THIS CHECK
LOPDT2: SYNCHK  44              ; MAKE SURE THERE IS A ','
        CALL    PTRGET          ; READ THE VARIABLE LIST AND GET POINTER IN (D,E)
        XTHL                    ; PUT VARIABLE LIST POINTER ON STACK, TAKE DATA LIST PTR OFF
        PUSH    D               ; SAVE THE POINTER TO THE VARIABLE WE ARE ABOUT TO SET
        MOV     A,M             ; DATA LIST POINTER ALWAYS POINTS AT A TERMINATOR
        CPI     44              ; A COMMA SO A VALUE MUST FOLLOW
        JZ      DATBK
        LDA     FLGINP          ; SEE WHAT TYPE OF STATEMENT THIS WAS
        ORA     A
        JNZ     DATLOP
        MVI     A,'?'           ; DOUBLE PROMPT WHEN WE NEED MORE INPUT
        OUTCHR
        CALL    QINLIN          ; GET A WHOLE LINE AFTER TYPING "??"
DATBK:
        LDA     VALTYP          ; SEE IF IT'S NUMERIC OR STRING
        ORA     A
        JZ      NUMINS          ; INPUT A NUMBER IF NUMERIC
        CHRGET
        MOV     D,A             ; ASSUME QUOTED STRING
        MOV     B,A             ; SETUP TERMINATORS
        CPI     34              ; QUOTE?
        JZ      NOWGET          ; TERMINATORS OK
        MVI     D,':'           ; UNQUOTED STRING TERMINATORS ARE COLON AND COMMA
        MVI     B,44
        DCX     H               ; BACKUP SINCE START CHARACTER MUST BE INCLUDED
NOWGET: CALL    STRLT2          ; MAKE A STRING DESCRIPTOR FOR THE VALUE AND COPY IF NEEDED
        XCHG                    ; (D,E)=TEXT POINTER
        LXI     H,STRDN2        ; RETURN LOC
        XTHL                    ; (H,L)=PLACE TO STORE VARIABLE VALUE
        PUSH    D               ; TEXT POINTER GOES ON
        JMP     INPCOM          ; DO ASSIGNMENT
NUMINS: CHRGET
        CALL    FIN
        XTHL                    ; (H,L) GET POINTER AT VARIABLE
        CALL    MOVMF           ; DO THE ASSIGNMENT
        POP     H               ; GET BACK THE TEXT POINTER
STRDN2:
        DCX     H
        CHRGET
        JZ      TRMOK
        CPI     44
        JNZ     TRMNOK          ; ENDED PROPERLY?
TRMOK:  XTHL                    ; LOOK AT TERMINATOR
        DCX     H
        CHRGET                  ; AND SET UP CONDITION CODES
        JNZ     LOPDT2          ; NOT ENDING, CHECK FOR COMMA AND GET ANOTHER VARIABLE
        POP     D               ; POP OFF THE POINTER INTO DATA
        LDA     FLGINP          ; FETCH THE STATEMENT TYPE FLAG
        ORA     A
        XCHG
        JNZ     RESFIN          ; UPDATE DATPTR
        ORA     M               ; COULD HAVE ENDED WITH COMMA OR COLON, SHOULD BE A ZERO
        LXI     H,EXIGNT        ; TEXT FOR "EXTRA"
        PUSH    D               ; SAVE THE TEXT POINTER
        CNZ     STROUT          ; IF HASN'T REAL END SAY SOMETHING
        POP     H               ; GET BACK THE TEXT POINTER
        RET
EXIGNT: DB      '?EXTRA IGNORE','D'+80H
        ACRLF
        DB      0

; SUBROUTINE TO FIND DATA
DATLOP: CALL    DATA
DATFND:
        ORA     A
        JNZ     NOWLIN
        INX     H
        PUSHM                   ; SAVE POINTER TO THE NEXT STATEMENT
        MOV     A,C             ; SEE IF WE ARE AT THE END
        ORA     B
        MVI     E,ERROD         ; NO DATA IS ERROR ERROD
        JZ      ERROR           ; IF SO COMPLAIN
        POP     B
        MOV     E,M             ; GET DATA LINE #
        INX     H
        MOV     D,M
        XCHG
        SHLD    DATLIN
        XCHG                    ; RESTORE TEXT POINTER
NOWLIN: CHRGET                  ; GET THE STATEMENT TYPE
        CPI     DATATK          ; IS IT "DATA"?
        JNZ     DATLOP          ; NOT DATA SO LOOK SOME MORE
        JMP     DATBK           ; CONTINUE READING

; =============================================================================
; NEXT CODE (Pages 47-48, lines 4341-4467)
; =============================================================================
NEXT:
        LXI     D,0             ; FOR THE "NEXT" STATEMENT WITHOUT ANY ARGS
NEXTC:
        CNZ     PTRGET          ; GET A POINTER TO THE LOOP VARIABLE INTO (D,E)
        SHLD    TEMP            ; PUT THE TEXT POINTER IN A TEMP LOCATION IN CASE LOOP ENDS
        CALL    FNDFOR          ; TRY TO FIND A FOR ENTRY ON THE STACK MATCHING THIS ONE
        JNZ     NFERR           ; "NEXT WITHOUT FOR"
        SPHL                    ; SETUP STACK POINTER BY CHOPPING AT THIS POINT
        PUSH    D               ; PUT THE VARIABLE PTR BACK ON
        MOV     A,M             ; STEP ONTO THE STACK
        INX     H
        PUSH    PSW
        PUSH    D               ; PUT THE POINTER TO THE LOOP VARIABLE ONTO THE STACK
        CALL    MOVFM           ; STEP VALUE INTO THE FAC
        XTHL                    ; PUT THE POINTER INTO THE FOR ENTRY ONTO THE STACK
        PUSH    H               ; PUT THE POINTER TO THE LOOP VARIABLE BACK ONTO THE STACK
        CALL    FADDS           ; ADD THE STEP AND LOOP VARIABLE
        POP     H               ; POP OFF THE POINTER TO THE LOOP VARIABLE
        CALL    MOVMF           ; MOV FAC INTO LOOP VARIABLE
        POP     H               ; GET THE ENTRY POINTER
        CALL    MOVRM           ; GET THE FINAL INTO THE REGISTERS
        PUSH    H               ; SAVE THE ENTRY POINTER
        CALL    FCOMP           ; COMPARE THE NUMBERS
        POP     H               ; STILL POINTING TO THE FINAL VALUE
        POP     B               ; GET THE SIGN OF THE INCREMENT
        SUB     B               ; SUBTRACT INCREMENT SIGN FROM (CURRENT VALUE - FINAL VALUE)
        CALL    MOVRM           ; GET LINE # OF "FOR" INTO (D,E), TEXT POINTER INTO (B,C)
        JZ      LOOPDN          ; IF SIGN(FINAL-CURRENT)=SIGN(STEP)=0 THEN LOOP IS FINISHED
        XCHG
        SHLD    CURLIN          ; STORE THE LINE #
        MOV     L,C             ; SETUP THE TEXT POINTER
        MOV     H,B
        JMP     NXTCON

LOOPDN: SPHL                    ; ELIMINATE THE FOR ENTRY SINCE (H,L) MOVED ALL THE WAY DOWN
        LHLD    TEMP            ; RESTORE THE TEXT POINTER
        MOV     A,M             ; IS THERE A COMMA AT THE END
        CPI     44              ; IF SO LOOK AT ANOTHER VARIABLE NAME TO "NEXT"
        JNZ     NEWSTT
        CHRGET                  ; READ FIRST CHARACTER
        CALL    NEXTC           ; DO NEXT, BUT DON'T ALLOW BLANK VARIABLE NAME
                                ; (D,E)=STK PTR AND WILL NEVER MATCH ANY VARPTR
                                ; USE CALL TO PUT DUMMY "NEWSTT" ENTRY ON

; =============================================================================
; FORMULA EVALUATION CODE (Pages 49-58, lines 4470-5495)
; =============================================================================
; THESE ROUTINES CHECK FOR A CERTAIN VALTYP ((A) IS NOT PRESERVED)
FRMNUM: CALL    FRMEVL          ; EVALUATE A FORMULA
CHKNUM: DB      0F6H            ; TURN CARRY OFF WITH "ORI" (0F6H, 37H -> ORI 37H)
CHKSTR: STC                     ; SET CARRY
CHKVAL: LDA     VALTYP          ; 0 MEANS NUMERIC, 1 MEANS STRING
        ADC     A               ; RESULT SHOULD BE 0 OR 3; BAD RESULTS ARE 2 AND 1
        RPE                     ; RETURN IF CORRECT RESULT
TMERR:  MVI     E,ERRTM         ; "TYPE MISMATCH ERROR"
        JMP     ERROR

; THE FORMULA EVALUATOR STARTS WITH (H,L) POINTING TO THE FIRST CHARACTER
; AT THE END (H,L) POINTS TO THE TERMINATOR, RESULT IS LEFT IN FAC.
FRMEVL: DCX     H               ; BACK UP CHARACTER POINTER
FRMCHK: MVI     D,0             ; INITIAL DUMMY PRECEDENCE IS 0
LPOPER: PUSH    D               ; SAVE PRECEDENCE
        CALL    GETSTK
        DB      1               ; MAKE SURE THERE IS ROOM FOR RECURSIVE CALLS
        CALL    EVAL            ; EVALUATE SOMETHING
        SHLD    TEMP2           ; SAVE TEXT POINTER
RETAOP: LHLD    TEMP2           ; RESTORE TEXT PTR
TSTOP:  POP     B               ; POP OFF THE PRECEDENCE OF OLDOP
        MOV     A,B             ; LOOK AT PRECEDENCE
        CPI     120             ; IF IT'S SOME ARITHMETIC TYPE THING WE SHOULDN'T SEE STRINGS
        CNC     CHKNUM          ; TYPE MISMATCH ERROR IF NOT NUMERIC
NOTSTV: MOV     A,M             ; GET NEXT CHARACTER
        MVI     D,0             ; ASSUME NO RELATION OPS
LOPREL: SUI     GREATK          ; IS THIS ONE RELATION?
        JC      ENDREL          ; RELATIONS ALL THROUGH
NMREL   EQU     LESSTK-GREATK+1
        CPI     NMREL           ; IS IT REALLY RELATIONAL?
        JNC     ENDREL          ; NO JUST BIG
        CPI     1               ; SET UP BITS BY MAPPING 0 TO 1, 1 TO 2, 2 TO 4
        RAL
        XRA     D               ; BRING IN THE OLD BITS
        CMP     D               ; MAKE SURE RESULT IS BIGGER
        MOV     D,A             ; SAVE THE MASK
        JC      SNERR           ; DON'T ALLOW TWO OF THE SAME
        SHLD    TEMP3           ; SAVE CHARACTER POINTER
        CHRGET                  ; GET THE NEXT CANDIDATE
        JMP     LOPREL
ENDREL: MOV     A,D             ; GET THE MASK
        ORA     A               ; WERE THERE ANY?
        JNZ     FINREL          ; IF SO, HANDLE AS SPECIAL OP
        MOV     A,M             ; GET THE CHARACTER AGAIN
        SHLD    TEMP3           ; SAVE UPDATED CHARACTER POINTER
        SUI     PLUSTK          ; AN OPERATOR?
        RC                      ; RETURN IF NOT (OPERATOR APPLICATION OR ACTUAL RETURN)
        CPI     LSTOPK          ; HIGHER THAN THE LAST OP?
        RNC
        MOV     E,A             ; MUST MULTIPLY BY 3 SINCE OPTAB ENTRIES ARE 3 LONG
        LDA     VALTYP          ; SEE IF LEFT PART IS STRING
        DCR     A
        ORA     E               ; SET CONDITION CODES
        MOV     A,E             ; REFETCH OP VALUE
        JZ      CAT             ; MUST BE CAT
        RLC                     ; A = ORIGINAL A*2
        ADD     E               ; ADD IN ORIGINAL A
        MOV     E,A             ; CREATE TWO BYTE VALUE
        LXI     H,OPTAB         ; CREATE INDEX INTO OPTAB
        DAD     D               ; ADD IN CALCULATED OFFSET
        MOV     A,B             ; (A) GETS OLD PRECEDENCE
        MOV     D,M             ; REMEMBER NEW PRECEDENCE
        CMP     D               ; SEE IF .LT.
        RNC                     ; MUST APPLY OLD OP IF HAS GREATER OR = PRECEDENCE
        INX     H               ; NOW POINTING AT ROUTINE ADDRESS
        CALL    CHKNUM          ; SINCE THE ONLY STRING OPERATOR IS PLUS AND RELATIONALS
DOPREC: PUSH    B               ; SAVE OLD PRECEDENCE
        LXI     B,RETAOP        ; OPERATOR RETURN ADDRESS
        PUSH    B               ; FIRST PART OF "TEMP" ENTRY
        MOV     B,E             ; SAVE SECOND BYTE OF PRECEDENCE (FOR RELATIONAL OPERATORS)
        MOV     C,D
        CALL    PUSHF
        MOV     E,B             ; GET SECOND BYTE OF PRECEDENCE AGAIN
        MOV     D,C             ; (D) GETS PRECEDENCE
        PUSHM                   ; PUT ROUTINE ADDRESS ON THE STACK
        LHLD    TEMP3
        JMP     LPOPER          ; PUT ON PRECEDENCE AND LOOK AT A NEW OPERATOR

; -----------------------------------------------------------------------------
; EVAL: READ A LEXEME (Pages 53-55, lines 4993-5244)
; -----------------------------------------------------------------------------
EVAL:
        XRA     A
        STA     VALTYP          ; ASSUME THE VALUE WILL BE NUMERIC
        CHRGET
        JC      FIN             ; IF NUMERIC, INTERPRET CONSTANT
        CALL    ISLET           ; VARIABLE NAME?
        JNC     ISVAR           ; AN ALPHABETIC CHARACTER MEANS YES
        CPI     PLUSTK          ; IGNORE "+"
        JZ      EVAL
        CPI     '.'             ; "." AS LEADING CHARACTER OF A CONSTANT?
        JZ      FIN
        CPI     MINUTK          ; NEGATION?
        JZ      DOMIN
        CPI     34              ; STRING CONSTANT?
        JZ      STRLTI          ; IF SO BUILD A DESCRIPTOR IN A TEMPORARY
        CPI     NOTTK           ; CHECK FOR "NOT" OPERATOR
        JZ      NOTER
        CPI     FNTK            ; USER-DEFINED FUNCTION?
        JZ      FNDDEF
        SUI     ONEFUN          ; IS IT A FUNCTION NAME?
        JNC     ISFUN           ; FUNCTIONS ARE THE HIGHEST NUMBERED CHARACTERS ALLOWED
PARCHK: SYNCHK  '('             ; ONLY POSSIBILITY LEFT IS A FORMULA IN PARENTHESES
        CALL    FRMEVL          ; RECURSIVELY EVALUATE THE FORMULA
        SYNCHK  ')'
        RET

DOMIN:
        MVI     D,125           ; A PRECEDENCE BELOW ^ BUT ABOVE ALL ELSE
        CALL    LPOPER
        LHLD    TEMP2           ; GET TEXT POINTER
        PUSH    H
        CALL    NEG             ; NEGATE THE FAC
LABBCK:
        CALL    CHKNUM          ; FUNCTIONS THAT DON'T RETURN STRING VALUES COME BACK HERE
        POP     H
        RET

ISVAR:  CALL    PTRGET          ; GET A POINTER TO THE VARIABLE IN (D,E)
        PUSH    H               ; SAVE THE TEXT POINTER
        XCHG                    ; PUT THE POINTER TO THE VARIABLE VALUE INTO (H,L)
        SHLD    FACLO           ; IN CASE OF STRING STORE POINTER TO DESCRIPTOR IN FACLO
        LDA     VALTYP
        ORA     A
        CZ      MOVFM           ; IF NOT STRING, ACTUALLY TRANSFER VALUE INTO FAC
        POP     H               ; RESTORE THE TEXT POINTER
        RET

ISFUN:  MVI     B,0
        RLC                     ; MULTIPLY BY 2
        MOV     C,A
        PUSH    B               ; SAVE THE FUNCTION # ON THE STACK
        CHRGET
        MOV     A,C             ; LOOK AT FUNCTION #
NUMGFN  EQU     2*LASNUM-2*ONEFUN+1
        CPI     NUMGFN          ; IS IT PAST LASNUM?
        JC      OKNORM          ; NO, MUST BE NORMAL FUNCTION
; "FUNNY" FUNCTIONS (LEFT$, RIGHT$, MID$): FIRST ARG STRING, SECOND 0..255
        SYNCHK  '('             ; FIRST ARGUMENT ALWAYS STRING -- SECOND INTEGER
        CALL    FRMEVL          ; EAT OPEN PAREN AND FIRST ARG
        SYNCHK  44              ; TWO ARGS SO COMMA MUST DELIMIT
        CALL    CHKSTR          ; MAKE SURE THE FIRST ONE WAS STRING
        XCHG                    ; (D,E)=TXTPTR
        LHLD    FACLO           ; GET PTR AT STRING DESCRIPTOR
        XTHL                    ; GET FUNCTION #, SAVE THE STRING PTR
        PUSH    H               ; PUT THE FUNCTION # ON
        XCHG                    ; (H,L)=TXTPTR
        CALL    GETBYT          ; (E)=VALUE OF FORMULA
        XCHG                    ; TEXT POINTER INTO (D,E), (H,L)=INT VALUE OF SECOND ARG
        XTHL                    ; SAVE INT VALUE OF SECOND ARG, (H,L)=FUNCTION NUMBER
        JMP     FINGO           ; DISPATCH TO FUNCTION
OKNORM: CALL    PARCHK          ; MAKE SURE IT'S THERE, READ FORMULA INSIDE AND ')'
        XTHL                    ; (H,L)=FUNCTION # AND SAVE TEXT POINTER
        LXI     D,LABBCK        ; RETURN ADDRESS
        PUSH    D               ; MAKE THEM REALLY COME BACK
FINGO:  LXI     B,FUNDSP        ; FUNCTION DISPATCH TABLE
        DAD     B               ; ADD ON THE OFFSET
        MOV     C,M             ; FASTER THAN PUSHM
        INX     H
        MOV     H,M
        MOV     L,C
        PCHL                    ; GO PERFORM THE FUNCTION

; -----------------------------------------------------------------------------
; GETYPE (LENGTH=2) (Page 56, lines 5227-5244)
; CONDITION CODE TRUE SET:
;   SIGN: INT=2, ZERO: STR=3, ODD PARITY: SNG=4, NO CARRY: DBL=8
; -----------------------------------------------------------------------------

; -----------------------------------------------------------------------------
; OR, AND, FINREL, DOREL, STRCMP, DOCMP, NOTER, DANDOR (Pages 56-58, lines 5246-5495)
; -----------------------------------------------------------------------------
OR:     DB      0F6H            ; "ORI", FLAG AS "OR" AND USE COMMON "AND" CODE
AND:    XRA     A               ; FLAG AS "AND"
ANDCON: PUSH    PSW
        CALL    CHKNUM
        CALL    DEINT           ; GET (D,E)=INT VALUE AND CHECK SIZE
        POP     PSW
        XCHG                    ; (H,L)=INT VALUE
        POP     B               ; GET HIGH ORDER OFF
        XTHL                    ; PUT INT VALUE ON, GET LOW OF SECOND ARG OFF
        XCHG                    ; (D,E)=LOW OF SECOND ARG
        CALL    MOVFR
        PUSH    PSW
        CALL    DEINT           ; GET (D,E)=INT VALUE OF FIRST ARG AND CHECK SIZE
        POP     B               ; GET FLAG
        MOV     A,C             ; (A)=LOW OF SECOND ARG
        LXI     H,GIVACF        ; SETUP JUMP ADDRESS
        JNZ     ORFIN           ; IT WAS "OR" SO FINISH UP
        ANA     E               ; AND TWO LOW ORDERS
        MOV     C,A             ; SAVE ANSWER IN (C)
        MOV     A,B             ; (A)=HIGH ORDER SECOND ARG
        ANA     D               ; (A)=HIGH ORDER OF ANSWER
        PCHL                    ; FLOAT (A,C) AS ANSWER
ORFIN:  ORA     E               ; OR TWO LOW ORDERS
        MOV     C,A             ; SAVE ANSWER LOW ORDER IN (C)
        MOV     A,B             ; (A)=HIGH ORDER SECOND ARG
        ORA     D               ; (A)=HIGH ORDER OF ANSWER
        PCHL                    ; FLOAT (A,C) AS ANSWER

FINREL: LXI     H,PTDORL        ; POINTER TO RELATIONAL OPERATOR ADDRESS
        LDA     VALTYP          ; STORE VALUE TYPE AS LOW ORDER BIT OF (E)
        RAR
        MOV     A,D             ; GET RELATIONAL MEMORIES IN (A)
        RAL                     ; MOVE CARRY BIT IN
        MOV     E,A             ; KEEP THIS BYTE IN (E)
        MVI     D,100           ; PRECEDENCE OF ALL RELATIONAL OPERATORS IS 100
        MOV     A,B             ; (A)=PRECEDENCE OF OLD OPERATOR
        CMP     D               ; SEE WHETHER TO APPLY OLD OPERATOR
        RNC                     ; IF OLD OPERATOR HAS EQUAL OR GREATER PRECEDENCE APPLY IT
        JMP     DOPREC          ; SEE IF TIME TO APPLY AND PUT THIS ONE ON THE STACK

PTDORL: DW      DOREL           ; ADDRESS OF RELATIONAL OPERATOR APPLICATION ROUTINE

DOREL:  MOV     A,C             ; GET MEMORIES INTO (A)
        ORA     A
        RAR                     ; CARRY=WHETHER WAS STRING OR NOT
        POPR                    ; POP OFF LEFT RESULT
        PUSH    PSW             ; SAVE WHICH OPERATOR IT WAS
        CALL    CHKVAL          ; SEE IF VALTYP MATCHES (CARRY AND ZERO IN NUMERIC CASE)
        LXI     H,DOCMP         ; COME BACK TO COMPARE
        PUSH    H
        JZ      FCOMP           ; DO NUMERIC COMPARE
        XRA     A
        STA     VALTYP          ; SET VALUE TYPE AS NUMERIC

; STRCMP: COMPARES TWO STRINGS (Pages 57, lines 5325-5394)
; A=0 IF EQUAL, A=377 (-1) IF B,C,D,E > FACLO, A=1 IF B,C,D,E < FACLO
STRCMP: PUSH    D               ; SAVE DESC. POINTER TO FIRST STR
        CALL    FREFAC          ; FREE FACLO STR
        POP     D               ; RESTORE 1ST DESC. POINTER
        PUSHM                   ; SAVE LENGTH
        PUSHM                   ; AND POINTER
        CALL    FRETMP          ; FREES 1ST DESC. POINTER
        CALL    MOVRM           ; (B,C) POINT AT FIRST CHAR, (E) HAS LENGTH
        POP     H               ; GET 2ND CHARACTER POINTER IN H
        XTHL                    ; GET 2ND CHARACTER COUNTER IN L
        MOV     D,L             ; SAVE IN D
CSLOOP: MOV     A,E             ; BOTH STRINGS ENDED
        ORA     D               ; TEST BY OR'ING THE LENGTHS TOGETHER
        RZ                      ; IF SO, RETURN WITH A ZERO
        MOV     A,D             ; GET FACLO STRING LENGTH
        ORA     A               ; IF IT ENDED, OTHER MUST NOT HAVE
        CMA                     ; MAKE -1
        RZ                      ; TEST
        XRA     A               ; D MUST NOT HAVE BEEN ZERO, TEST CASE OF B,C,D,E ENDING FIRST
        CMP     E
        INR     A               ; RETURN WITH A=1
        RNC                     ; TEST THE CONDITION
; HERE WHEN NEITHER STRING ENDED
        DCR     D               ; DECREMENT BOTH CHARACTER COUNTS
        DCR     E
        LDAX    B               ; GET CHARACTER FROM B,C,D,E STRING
        CMP     M               ; COMPARE WITH FACLO STRING
        INX     H               ; BUMP POINTERS (INX DOESN'T CLOBBER CC'S)
        INX     B
        JZ      CSLOOP          ; IF BOTH THE SAME, MUST BE MORE TO STRINGS
        CMC                     ; HERE WHEN STRINGS DIFFER
        JMP     SIGNS           ; SET (A) ACCORDING TO CARRY

DOCMP:  INR     A               ; SETUP BITS (LESS=4, EQUAL=2, GREATER=1)
        RAL
        POP     B               ; WHAT DID HE WANT?
        ANA     B               ; ANY BITS MATCH?
        ADI     255             ; MAP 0 TO 0 AND ALL OTHERS TO 377 (-1)
        SBB     A
        JMP     FLOAT           ; MAKE FAC=(A) SIGNED

NOTER:  MVI     D,90            ; "NOT" HAS PRECEDENCE 90
        CALL    LPOPER          ; GO PERFORM
        CALL    CHKNUM          ; MAKE SURE IT'S INT
        CALL    DEINT           ; GET VALUE IN (D,E)
        MOV     A,E
        CMA                     ; COMPLEMENT
        MOV     C,A             ; (C) LOW ORDER OF ANSWER
        MOV     A,D
        CMA                     ; COMPLEMENT HIGH ORDER TOO
        CALL    GIVACF          ; FLOAT (A,C) AS RESULT
        POP     B               ; TAKE RETURN ADDRESS OF FRMEVL OFF
        JMP     RETAOP          ; AND RETURN TO THE RIGHT PLACE

; =============================================================================
; DIMENSION & VARIABLE SEARCHING (Pages 59-65, lines 5496-6206)
; =============================================================================
DIMCON: DCX     H               ; SEE IF COMMA ENDED THIS VARIABLE
        CHRGET
        RZ                      ; IF TERMINATOR, GOOD BYE
        SYNCHK  44              ; MUST BE COMMA
DIM:    LXI     B,DIMCON        ; PLACE TO COME BACK TO
        PUSH    B
        DB      0F6H            ; "ORI" NON ZERO THING (SETS DIMFLG NONZERO)
PTRGET: XRA     A               ; MAKE (A)=0
        STA     DIMFLG          ; FLAG IT AS SUCH
        MOV     B,M             ; GET FIRST CHARACTER IN (B)
PTRGT2: CALL    ISLET           ; CHECK FOR LETTER
        JC      SNERR           ; MUST HAVE A LETTER
        XRA     A
        MOV     C,A             ; ASSUME NO SECOND CHARACTER
        STA     VALTYP          ; DEFAULT IS ZERO (NUMERIC)
        CHRGET                  ; GET THE FOLLOWING CHARACTER
        JC      ISSEC           ; CARRY SET BY CHRGET IF CHARACTER IS NUMERIC
        CALL    ISLET           ; SET CARRY IF NOT ALPHABETIC
        JC      NOSEC           ; ALLOW ALPHABETICS
ISSEC:  MOV     C,A             ; IT IS A NUMBER/LETTER -- SAVE IN C
EATEM:  CHRGET                  ; LOOK AT NEXT CHARACTER
        JC      EATEM           ; SKIP NUMERICS
        CALL    ISLET
        JNC     EATEM           ; SKIP ALPHABETICS
NOSEC:
        SUI     '$'             ; IS IT A STRING?
        JNZ     NOTSTR          ; IF NOT VALTYP ALREADY=0
        INR     A               ; MAKE (A)=1
        STA     VALTYP          ; FLAG THIS AS A STRING
        RRC                     ; MAKE (A)=128
        ADD     C               ; MAKE (A)=SECOND CHARACTER WITH STRING BIT ON
        MOV     C,A             ; BACK INTO (C)
        CHRGET                  ; GET CHARACTER AFTER "$"
NOTSTR:
        LDA     SUBFLG          ; GET FLAG WHETHER TO ALLOW ARRAYS
        ADD     M               ; ADD ONTO CHARACTER (IF SUBFLG SET NEVER WILL MATCH)
        CPI     '('             ; ARRAY PERHAPS
        JZ      ISARY           ; IT IS!
        XRA     A               ; ALLOW PARENS AGAIN
        STA     SUBFLG          ; SAVE IN FLAG LOCATION
        PUSH    H               ; SAVE THE TEXT POINTER
        LHLD    ARYTAB          ; PLACE TO STOP SEARCHING
        XCHG
        LHLD    VARTAB          ; GET THE PLACE TO START
LOPFND: COMPAR                  ; SEE IF WE ARE THERE
        JZ      NOTFNS          ; COULDN'T FIND THIS VARIABLE SO MAKE ROOM FOR IT
        MOV     A,C
        SUB     M               ; IS THIS VARIABLE THE ONE?
        INX     H
        JNZ     NOTIT           ; NOPE
        MOV     A,B
        SUB     M               ; TRY SECOND CHARACTER MATCHING
NOTIT:  INX     H
        JZ      FINPTR          ; THAT WAS IT!
        INX     H               ; SKIP OVER THAT ONE -- NOT IT
        INX     H
        INX     H
        INX     H
        JMP     LOPFND          ; TRY AGAIN
NOTFNS: PUSH    B               ; REMEMBER WHAT THIS VARIABLE LOOKS LIKE
        LXI     B,6             ; THE AMOUNT TO SHOVE EVERYTHING UP BY
        LHLD    STREND          ; THE CURRENT END OF STORAGE
        PUSH    H               ; SAVE THIS #
        DAD     B               ; ADD ON THE AMOUNT OF SPACE EXTRA NOW BEING USED
        POP     B               ; POP OFF HIGH ADDRESS TO MOVE
        PUSH    H               ; SAVE NEW CANDIDATE FOR STREND
        CALL    BLTU            ; BLOCK TRANSFER AND MAKE SURE WE ARE NOT OVERFLOWING STACK
        POP     H               ; (H,L)=NEW STREND
        SHLD    STREND          ; STORE SINCE WAS OK
        MOV     H,B             ; GET BACK (H,L) POINTING AT THE END OF THE NEW VARIABLE
        MOV     L,C
        SHLD    ARYTAB          ; UPDATE THE ARRAY TABLE POINTER
ZEROER: DCX     H               ; (H,L) IS RETURNED POINTING TO THE END OF THE VARIABLE SO WE
        MVI     M,0             ; ZERO BACKWARDS TO (D,E) WHICH POINTS TO START OF VARIABLE
        COMPAR
        JNZ     ZEROER
        POP     D               ; PUT DESCRIPTION OF THIS VARIABLE INTO MEMORY
        MOV     M,E
        INX     H
        MOV     M,D
        INX     H
FINPTR: XCHG                    ; VARIABLE POINTER INTO (D,E)
        POP     H               ; RESTORE THE TEXT POINTER
        RET

; =============================================================================
; MULTIPLE DIMENSION CODE (MULDIM != 0, 8K) (Pages 62-65, lines 5860-6206)
; =============================================================================
ISARY:  PUSH    H               ; SAVE DIMFLG AND VALTYP FOR RECURSION
        LHLD    DIMFLG
        XTHL                    ; TEXT POINTER BACK INTO (H,L)
        MVI     D,0             ; SET # DIMENSIONS = 0
INDLOP: PUSH    D               ; SAVE NUMBER OF DIMENSIONS
        PUSH    B               ; SAVE LOOKS
        CALL    INTIDX          ; EVALUATE INDICE INTO (D,E)
        POP     B               ; POP OFF THE LOOKS
        POP     PSW             ; (A) = NUMBER OF DIMENSIONS SO FAR
        XCHG                    ; (D,E)=TEXT POINTER, (H,L)=INDICE
        XTHL                    ; PUT THE INDICE ON THE STACK, (H,L)=VALTYP & DIMFLG
        PUSH    H               ; RESAVE VALTYP AND DIMFLG
        XCHG                    ; (H,L)=TEXT POINTER
        INR     A               ; INCREMENT # OF DIMENSIONS
        MOV     D,A             ; (D)=NUMBER OF DIMENSIONS
        MOV     A,M             ; GET TERMINATING CHARACTER
        CPI     44              ; A COMMA SO MORE INDICES FOLLOW?
        JZ      INDLOP          ; IF SO, READ MORE
        SYNCHK  ')'             ; MAKE SURE IT ENDED PROPERLY
        SHLD    TEMP2           ; SAVE THE TEXT POINTER
        POP     H               ; (H,L) = VALTYP & DIMFLG
        SHLD    DIMFLG          ; SAVE VALTYP AND DIMFLG
        PUSH    D               ; SAVE NUMBER OF DIMENSIONS
; AT THIS POINT (B,C)=LOOKS, TEXT POINTER IS IN TEMP2, INDICES ON STACK FOLLOWED BY # DIMS
        LHLD    ARYTAB          ; (H,L)=PLACE TO START THE SEARCH
        DB      3EH             ; "MVI A," AROUND THE NEXT BYTE (DAD D)
LOPFDA: DAD     D               ; SKIP OVER THIS ARRAY SINCE IT'S NOT THE ONE
        XCHG                    ; (D,E)=CURRENT SEARCH POINT
        LHLD    STREND          ; GET THE PLACE TO STOP INTO (H,L)
        XCHG                    ; (H,L)=SEARCH POINT
        COMPAR                  ; STOPPING TIME?
        JZ      NOTFDD          ; YES, COULDN'T FIND THIS ARRAY
        MOV     A,M             ; GET FIRST CHARACTER
        CMP     C               ; SEE IF IT MATCHES
        INX     H
        JNZ     NMARY1          ; NOT THIS ONE
        MOV     A,M             ; GET SECOND CHARACTER
        CMP     B               ; ANOTHER MATCH?
NMARY1: INX     H               ; POINT TO SIZE ENTRY
        MOV     E,M             ; (D,E)=LENGTH OF THE ARRAY BEING LOOKED AT
        INX     H
        MOV     D,M
        INX     H
        JNZ     LOPFDA          ; IF NO MATCH, SKIP THIS ONE AND TRY AGAIN
        LDA     DIMFLG          ; SEE IF CALLED BY "DIM"
        ORA     A
        MVI     E,ERRDD         ; "DOUBLY DIMENSIONED" ERROR
        JNZ     ERROR
; WE HAVE LOCATED THE VARIABLE WE WERE LOOKING FOR
        POP     PSW             ; (A)=NUMBER OF DIMENSIONS
        CMP     M               ; MAKE SURE THE NUMBER GIVEN NOW AND WHEN ARRAY SET UP ARE SAME
        JZ      GETDEF          ; JUMP OFF AND READ THE INDICES...
BSERR:  MVI     E,ERRBS         ; "SUBSCRIPT OUT OF RANGE"
        JMP     ERROR

; HERE WHEN VARIABLE IS NOT FOUND IN THE ARRAY TABLE -- BUILDING AN ENTRY
NOTFDD:
        LXI     D,4             ; INITIALIZE TALLY TO FOUR
        MOV     M,C             ; PUT DOWN THE DESCRIPTOR
        INX     H
        MOV     M,B
        INX     H
        POP     PSW             ; (A)=NUMBER OF DIMENSIONS
        STA     TEMP6           ; SETUP GETSTK CALL
        CALL    GETSTK          ; GET SPACE FOR DIMENSION ENTRIES
TEMP6:  PCHL                    ; PLACE TO STORE NUMBER OF DIMENSIONS FOR GETSTK & LATER RECALL
                                ; !!!IMPURE!!! PCHL TO CONFUSE DISASSEMBLY
        SHLD    TEMP3           ; SAVE THE LOCATION TO PUT THE SIZE IN
        INX     H               ; SKIP OVER THE SIZE LOCATIONS
        INX     H
        MOV     B,C             ; (B)=NUMBER OF DIMENSIONS (GETSTK RETURNS ITS ARG IN (C))
        MOV     M,B             ; STORE THE NUMBER OF DIMENSIONS
        INX     H
LOPPTA: LDA     DIMFLG          ; CALLED BY DIMENSION?
        ORA     A
        MOV     A,B             ; (A)=NUMBER OF DIMENSIONS
        LXI     B,11            ; ASSUME IT'S NOT "DIM"
        JZ      NOTDIM          ; DEFAULT DIMENSIONS TO TEN (0..10 = 11)
        POP     B               ; POP OFF AN INDICE INTO (B,C)
        INX     B               ; ADD ONE TO IT FOR THE ZERO ENTRY
NOTDIM: MOV     M,C             ; PUT THE MAXIMUM DOWN
        INX     H
        MOV     M,B
        INX     H
        PUSH    PSW             ; SAVE THE NUMBER OF DIMENSIONS
        PUSH    H               ; SAVE THE POINTER INTO THE NEW ENTRY
        CALL    UMULT           ; MULTIPLY (B,C)=NEWMAX BY CURTOL=(D,E)
        XCHG                    ; (D,E)=NEW CURTOL
        POP     H               ; GET THE POINTER INTO THE ENTRY BACK
        POP     B               ; GET THE NUMBER OF DIMENSIONS BACK
        DCR     B               ; DECREMENT THE NUMBER OF DIMENSIONS LEFT
        JNZ     LOPPTA          ; HANDLE THE OTHER INDICES
        MOV     B,D             ; (B,C)=SIZE
        MOV     C,E
        XCHG                    ; (D,E)=START OF VALUES
        DAD     D               ; (H,L)=END OF VALUES
        JC      BSERR           ; OUT OF MEMORY POINTER BEING GENERATED?
        CALL    REASON          ; SEE IF THERE IS ROOM FOR THE VALUES
        SHLD    STREND          ; UPDATE THE END OF STORAGE
ZERITA: DCX     H               ; ZERO THE NEW ARRAY
        MVI     M,0
        COMPAR                  ; BACK AT THE BEGINNING?
        JNZ     ZERITA          ; NO, ZERO MORE
        INX     B               ; ADD ONE TO THE SIZE TO INCLUDE THE BYTE FOR # DIMENSIONS
        MOV     H,A             ; (H)=ZERO
        LDA     DIMFLG          ; ARE WE DIMENSIONING?
        ORA     A
        LDA     TEMP6           ; GET THE NUMBER OF DIMENSIONS
        MOV     L,A             ; (L)=NUMBER OF DIMENSIONS
        DAD     H               ; (H,L)=NUMBER OF DIMENSIONS TIMES TWO
        DAD     B               ; ADD ON THE SIZE TO GET THE TOTAL NUMBER OF BYTES USED
        XCHG                    ; (D,E)=TOTAL SIZE
        LHLD    TEMP3           ; PLACE TO STORE SIZE
        MOV     M,E             ; PUT DOWN THE SIZE
        INX     H
        MOV     M,D
        INX     H
        JNZ     FINNOW          ; AT THIS POINT (H,L) POINTS BEYOND SIZE TO # DIMENSIONS

GETDEF: INX     H               ; POINT PAST THE NUMBER OF DIMENSIONS
        LXI     B,0             ; CURTOL=ZERO
        DB      16H             ; "MVI D," AROUND THE NEXT BYTE (POP H)
INLPNM: POP     H               ; (H,L) = POINTER INTO VARIABLE ENTRY
        MOV     E,M             ; (D,E)=MAXIMUM FOR THE CURRENT INDICE
        INX     H
        MOV     D,M
        INX     H
        XTHL                    ; (H,L)=CURRENT INDICE, POINTER INTO VARIABLE GOES ON STACK
        PUSH    PSW             ; SAVE THE NUMBER OF DIMENSIONS
        COMPAR                  ; SEE IF THE CURRENT INDICE IS TOO BIG
        JNC     BSERR           ; IF SO "BAD SUBSCRIPT" ERROR
        PUSH    H               ; SAVE THE CURRENT INDICE
        CALL    UMULT           ; CURTOL = CURTOL * CURRENT MAXIMUM
        POP     D               ; INDICE INTO (D,E)
        DAD     D               ; ADD THE INDICE TO CURTOL
        POP     PSW             ; GET THE NUMBER OF DIMENSIONS IN (A)
        DCR     A               ; SEE IF ALL THE INDICES HAVE BEEN PROCESSED
        MOV     B,H             ; (B,C)=CURTOL IN CASE WE LOOP BACK
        MOV     C,L
        JNZ     INLPNM          ; PROCESS THE REST OF THE INDICES
        DAD     H               ; MULTIPLY CURTOL BY FOUR
        DAD     H
        POP     B               ; POP OFF THE ADDRESS OF WHERE THE VALUES BEGIN
        DAD     B               ; ADD IT ONTO CURTOL TO GET THE PLACE THE VALUE IS STORED
        XCHG                    ; RETURN THE POINTER IN (D,E)
FINNOW: LHLD    TEMP2           ; REGET THE TEXT POINTER
        DCX     H               ; REREAD THE TERMINATING CHARACTER
        CHRGET
        RET

; =============================================================================
; FRE FUNCTION AND INTEGER TO FLOATING ROUTINES (Page 66, lines 6207-6287)
; =============================================================================
FRE:    LHLD    STREND          ; GET END OF VARIABLE AND TEXT SPACE
        XCHG                    ; PUT IT IN (D,E) FOR SUBTRACTION
        LXI     H,0             ; ZERO (H,L)
        DAD     SP              ; PUT THE STACK POINTER IN (H,L)
        LDA     VALTYP          ; WAS THE ARGUMENT A STRING?
        ORA     A
        JZ      GIVDBL          ; NO, GIVE FREE VARIABLE SPACE
        CALL    FREFAC          ; FREE UP ARGUMENT AND SETUP TO GIVE FREE STRING SPACE
        CALL    GARBA2          ; DO GARBAGE COLLECTION
        LHLD    STKTOP          ; BOTTOM OF FREE AREA
        XCHG
        LHLD    FRETOP          ; TOP OF FREE AREA

; THIS ROUTINE SUBTRACTS (D,E) FROM (H,L) AND FLOATS THE RESULT LEAVING IT IN FAC
GIVDBL: MOV     A,L             ; DO THE SUBTRACTION
        SUB     E
        MOV     C,A
        MOV     A,H
        SBB     D
GIVACF: MOV     B,C
GIVABF: MOV     D,B
        MVI     E,0             ; GET ZERO IN LOW
        LXI     H,VALTYP        ; FLAG VALUE TYPE AS NUMERIC
        MOV     M,E
        MVI     B,144           ; SETUP TO FLOAT (B,C)
        JMP     FLOATR

        IF LPTSW NE 0
LPOS:   LDA     LPTPOS
        JMP     SNGFLT
        ENDIF
POS:    LDA     TTYPOS          ; GET TELETYPE POSITION
SNGFLT: MOV     B,A             ; RETURN FLOATING 1 BYTE UNSIGNED FROM A (0-255)
        XRA     A
        JMP     GIVABF

; =============================================================================
; SIMPLE-USER-DEFINED-FUNCTION CODE (Pages 67-68, lines 6288-6451)
; =============================================================================
DEF:    CALL    GETFNM          ; GET A POINTER TO THE FUNCTION VARIABLE
        LXI     B,DATA          ; EVENTUALLY RETURN TO "DATA" AND SKIP THE FORMULA
        PUSH    B
        PUSH    D               ; SAVE A POINTER TO IT
        CALL    ERRDIR          ; DEF IS "ILLEGAL DIRECT"
        SYNCHK  '('             ; MUST HAVE "("
        CALL    PTRGET          ; GET POINTER TO ARGUMENT
        CALL    CHKNUM          ; STRINGS ILLEGAL
        SYNCHK  ')'             ; MUST CLOSE IT WITH ")"
        SYNCHK  EQULTK          ; MUST HAVE EQUAL
        MOV     B,H
        MOV     C,L
        XTHL                    ; PUT THE TXTPTR ON THE STACK, (H,L)=PTR TO FUNCTION VARIABLE
                                ; (B,C)=TXTPTR
        JMP     DEFFIN          ; PUT DOWN THE TEXT POINTER AND ARGUMENT POINTER IN MEMORY

FNDDEF: CALL    GETFNM          ; GET A POINTER TO THE FUNCTION DEFINITION IN (D,E)
        PUSH    D               ; SAVE THE POINTER
        CALL    PARCHK          ; EVALUATE THE VALUE TO BE PASSED
        CALL    CHKNUM          ; ARG CANNOT BE STRING
        XTHL                    ; (H,L)=POINTER TO FUNCTION DEF, TEXT POINTER ON STACK
        PUSHM                   ; PUSH THE POINTER AT THE FORMULA ONTO THE STACK
        POP     D               ; (D,E)=PTR TO FORMULA
        PUSHM                   ; PUT A POINTER TO THE ARGUMENT ON THE STACK
        POP     H               ; (H,L)=POINTER TO ARG
        PUSHM                   ; SAVE ARG'S OLD VALUE ON THE STACK
        PUSHM
        DCX     H
        DCX     H
        DCX     H
        DCX     H               ; POINT TO FRONT OF ARG AGAIN
        PUSH    H               ; SAVE IT
        COMPAR                  ; SHOULDN'T BE EQUAL UNLESS FUNCTION WAS NEVER DEFINED
        PUSH    D               ; SAVE FORMULA TEXT POINTER
        MVI     E,ERRUF         ; NOW (D,E) FREE SO CHECK IF (ZERO) SET
        JZ      ERROR
        CALL    MOVMF           ; PUT CURRENT FAC INTO OUR ARG VARIABLE
        POP     H               ; POP OFF FORMULA TXTPTR
        CALL    FRMNUM          ; EVALUATE IT AND MUST BE NUMERIC
        DCX     H
        CHRGET
        JNZ     SNERR           ; IF NOT TERMINATED
        POP     H               ; POP OFF POINTER AT ARG VARIABLE
        POP     D
        POP     B               ; POP OFF OLD VALUE

DEFFIN: MOV     M,C
        INX     H
        MOV     M,B
PUTDEI: INX     H
        MOV     M,E
        INX     H
        MOV     M,D
        POP     H               ; POP OFF OLD TXTPTR
        RET                     ; VALUE IS IN FAC -- ALL DONE

; SUBROUTINE TO SEE IF WE ARE IN DIRECT MODE AND COMPLAIN IF SO
ERRDIR: PUSH    H               ; SAVE THEIR (H,L)
        LHLD    CURLIN          ; SEE WHAT THE CURRENT LINE IS
        INX     H               ; DIRECT IS 65535 SO NOW 0
        MOV     A,H
        ORA     L               ; IS IT ZERO NOW?
        POP     H
        RNZ                     ; RETURN IF NOT
        MVI     E,ERRID         ; "ILLEGAL DIRECT" ERROR
        JMP     ERROR

; SUBROUTINE TO GET A POINTER TO A FUNCTION NAME
GETFNM: SYNCHK  FNTK            ; MUST START WITH "FN"
        MVI     A,128           ; DON'T ALLOW AN ARRAY
        STA     SUBFLG          ; DON'T RECOGNIZE THE "(" AS START OF ARRAY REFERENCE
        ORA     M               ; PUT FUNCTION BIT ON
        MOV     B,A             ; GET FIRST CHARACTER INTO (B)
        CALL    PTRGT2          ; REALLY GET THE POINTER
        JMP     CHKNUM          ; MAKE SURE IT'S NOT A STRING NAME

; =============================================================================
; STRING FUNCTIONS (Pages 69-76, lines 6452-7231)
; =============================================================================
; THE STR$ FUNCTION TAKES A NUMBER AND GIVES A STRING WITH THE CHARACTERS OF FOUT
STRS:
        CALL    CHKNUM          ; MAKE SURE THE ARGUMENT IS A NUMERIC
        CALL    FOUT            ; DO ITS OUTPUT
        CALL    STRLIT          ; SCAN IT AND TURN IT INTO A STRING
        CALL    FREFAC          ; FREE UP THE TEMP
        LXI     B,FINBCK
        PUSH    B               ; SET UP ANSWER IN NEW TEMP

; STRCPY CREATES A COPY OF THE STRING WHOSE DESCRIPTOR IS POINTED TO BY (H,L)
; ON RETURN (D,E) POINTS TO DSCTMP
STRCPY: MOV     A,M             ; GET LENGTH
        INX     H               ; MOVE UP TO THE POINTER
        INX     H
        PUSH    H               ; GET POINTER TO POINTER OF ARG
        CALL    GETSPA          ; GET THE SPACE
        POP     H               ; FIND OUT WHERE STRING TO COPY REALLY IS IN (B,C)
        PUSHM
        POP     B
        CALL    STRAD2          ; SETUP DSCTMP
        PUSH    H               ; SAVE POINTER TO DSCTMP
        MOV     L,A             ; GET CHARACTER COUNT INTO (L)
        CALL    MOVSTR          ; MOVE THE CHARS IN
        POP     D               ; RESTORE POINTER TO DSCTMP
        RET

STRINI: CALL    GETSPA          ; GET SOME STRING SPACE ((A) CHARS)
STRAD2: LXI     H,DSCTMP        ; GET DESC. TEMP
STRAD1: PUSH    H               ; SAVE DESC. POINTER
        MOV     M,A             ; SAVE CHARACTER COUNT
        INX     H               ; MOVE TO ADDRESS FIELD
        JMP     PUTDEI          ; USE COMMON CODE TO STORE (D,E)=POINTER TO FREE SPACE
                                ; AND RESTORE (H,L) AS THE DESCRIPTOR POINTER

; STRLT2 TAKES THE STRING LITERAL WHOSE FIRST CHARACTER IS POINTED TO BY (H,L)+1
; AND BUILDS A DESCRIPTOR FOR IT IN DSCTMP, THEN TRANSFERS TO A TEMP VIA PUTNEW.
STRLIT: DCX     H
STRLTI: MVI     B,34            ; ASSUME STR ENDS ON QUOTE
STRLT3: MOV     D,B
STRLT2: PUSH    H               ; SAVE POINTER TO START OF LITERAL
        MVI     C,255           ; INITIALIZE CHARACTER COUNT
STRGET: INX     H
        MOV     A,M             ; GET CHAR
        INR     C               ; BUMP CHARACTER COUNT
        ORA     A               ; IF 0, (END OF LINE) DONE
        JZ      STRFIN          ; TEST
        CMP     D
        JZ      STRFIN
        CMP     B               ; CLOSING QUOTE
        JNZ     STRGET          ; NO, GO BACK FOR MORE
STRFIN: CPI     34              ; IF QUOTE TERMINATES THE STRING
        CZ      CHRGTR          ; SKIP OVER THE QUOTE
        XTHL
        INX     H
        XCHG                    ; GET POINTER TO TEMP
        MOV     A,C             ; GET CHARACTER COUNT IN A
        CALL    STRAD2          ; SAVE STR INFO
        COMPAR                  ; COMPARE DESC. POINTER & STR POINTER TO SEE IF STR IN BUF
        CNC     STRCPY          ; IF IN BUF, MUST COPY IT. OTHERWISE STR IN PROGRAM.

; PUTNEW: TRANSFER RESULT DESCRIPTOR IN DSCTMP TO A NEW STRING TEMP AND POINT FACLO AT IT
PUTNEW: LXI     D,DSCTMP        ; (D,E) POINT AT RESULT DESCRIPTOR
        LHLD    TEMPPT          ; (H,L)=POINTER TO FIRST FREE TEMP
        SHLD    FACLO           ; POINTER AT WHERE RESULT DESCRIPTOR WILL BE
        MVI     A,1             ; FLAG RESULT AS STRING
        STA     VALTYP          ; STORE IN "VALUE-TYPE" LOCATION
        CALL    MOVE            ; TRANSFER THE DESCRIPTOR
        COMPAR                  ; IF TEMPPT POINTS AT DSCTMP THERE ARE NO FREE TEMPS
        MVI     E,ERRST         ; "STRING TEMPORARY" ERROR
        JZ      ERROR           ; GO TELL HIM
        SHLD    TEMPPT          ; SAVE NEW TEMPORARY POINTER
        POP     H               ; GET THE TEXT POINTER
        MOV     A,M             ; GET CURRENT CHARACTER INTO (A)
        RET

; PRINT THE STRING POINTED TO BY (H,L) WHICH ENDS WITH A ZERO
STROUI: INX     H               ; POINT AT NEXT CHARACTER
STROUT: CALL    STRLIT          ; GET A STRING LITERAL

; PRINT THE STRING WHOSE DESCRIPTOR IS POINTED TO BY FACLO
STRPRT: CALL    FREFAC          ; RETURN TEMP POINTER BY FACLO
        CALL    MOVRM           ; GET LENGTH IN (E) AND POINTER TO CHARACTERS IN (B,C)
        INR     E
STRPR2: DCR     E
        RZ                      ; ALL DONE
        LDAX    B               ; GET CHARACTER TO PRINT
        OUTCHR
        CPI     CR
        CZ      CRFIN
        INX     B               ; POINT TO THE NEXT CHARACTER
        JMP     STRPR2          ; AND PRINT IT...

; GETSPA: GET SPACE FOR CHARACTER STRING (MAY FORCE GARBAGE COLLECTION)
;   (A) = # OF CHARS (BYTES)
;   RETURNS POINTER IN (D,E), OTHERWISE "OUT OF STRING SPACE" ERROR
GETSPA: ORA     A               ; MUST BE NON ZERO, SIGNAL NO GARBAG YET
        DB      0EH             ; "MVI C," AROUND THE NEXT (POP PSW)
TRYGI2: POP     PSW             ; IN CASE COLLECTED WHAT WAS LENGTH?
        PUSH    PSW             ; SAVE IT BACK
        LHLD    STKTOP          ; GET BOTTOM OF STRING SPACE
        XCHG                    ; IN (D,E)
        LHLD    FRETOP          ; GET TOP OF FREE SPACE IN (H,L)
        CMA                     ; -# OF CHARS
        MOV     C,A             ; IN (B,C)
        MVI     B,255
        DAD     B               ; SUBTRACT FROM TOP OF FREE
        INX     H
        COMPAR                  ; COMPARE THE TWO
        JC      GARBAG          ; NOT ENOUGH ROOM FOR STRING, OFFAL TIME
        SHLD    FRETOP          ; SAVE NEW BOTTOM OF MEMORY
        INX     H               ; MOVE BACK TO POINT TO STRING
        XCHG                    ; RETURN WITH POINTER IN (D,E)
PPSWRT: POP     PSW             ; GET CHARACTER COUNT
        RET                     ; RETURN FROM GETSPA

GARBAG: POP     PSW             ; HAVE WE COLLECTED BEFORE?
        MVI     E,ERRSO         ; GET READY FOR OUT OF STRING SPACE ERROR
        JZ      ERROR           ; GO TELL USER HE LOST
        CMP     A               ; SET ZERO FLAG TO SAY WE'VE GARBAGED
        PUSH    PSW             ; SAVE FLAG BACK ON STACK
        LXI     B,TRYGI2        ; PLACE FOR GARBAG TO RETURN TO
        PUSH    B               ; SAVE ON STACK
GARBA2: LHLD    MEMSIZ          ; START FROM TOP DOWN
        IF REALIO EQ 0
        MVI     A,7             ; RING THE BELL ON GARBAGE COLLECTION
        OUTCHR
        ENDIF
FNDVAR: SHLD    FRETOP          ; LIKE SO
        LXI     H,0             ; GET DOUBLE ZERO
        PUSH    H               ; SAY DIDN'T SEE VARS THIS PASS
        LHLD    STKTOP          ; FORCE DVARS TO IGNORE STRINGS IN PROGRAM TEXT
        PUSH    H               ; FORCE FIND HIGH ADDRESS
        LXI     H,TEMPST        ; GET START OF STRING TEMPS
TVAR:   XCHG                    ; SAVE IN (D,E)
        LHLD    TEMPPT          ; SEE IF DONE
        XCHG                    ; FLIP
        COMPAR                  ; TEST
        LXI     B,TVAR          ; FORCE JUMP TO TVAR
        JNZ     DVAR2           ; DO TEMP VAR GARBAGE COLLECT
SVARS:  LHLD    VARTAB          ; GET START OF SIMPLE VARIABLES
SVAR:   XCHG                    ; GET IN (D,E)
        LHLD    ARYTAB          ; GET END OF SIMPS
        XCHG                    ; FLIP
        COMPAR                  ; SEE IF AT END OF SIMPS
        JZ      ARYVAR          ; IF YES, DO ARRAY TYPE STRINGS
        MOV     A,M             ; GET 2ND CHARACTER OF VARIABLE
        INX     H               ; BUMP POINTER TWICE
        INX     H
        ORA     A               ; SET CC'S
        CALL    DVARS           ; CALL THE VARIABLE GARB ROUT
        JMP     SVAR            ; GET NEXT ONE

ARYVA2: POP     B               ; GET RID OF STACK GARBAGE
ARYVAR: XCHG                    ; SAVE ARYVAR IN (D,E)
        LHLD    STREND          ; GET END OF ARRAYS
        XCHG                    ; FLIP BACK
        COMPAR                  ; SEE IF DONE WITH ARRAYS
        JZ      GRBPAS          ; YES, SEE IF DONE COLLECTING
        CALL    MOVRM           ; GET LENGTH OF ARRAY IN (B,C)
        MOV     A,E             ; GET 2ND CHAR OF VAR NAME IN A
        PUSH    H               ; SAVE POINTER TO DIMS
        DAD     B               ; ADD TO CURRENT POINTER POSITION
        ORA     A               ; SEE IF STRING VAR
        JP      ARYVA2          ; NO, KEEP ON TRUCKIN
        SHLD    TEMP3           ; SAVE END OF ARRAY
        POP     H               ; GET BACK CURRENT POSITION
        MOV     C,M             ; PICK UP NUMBER OF DIMS
        MVI     B,0             ; MAKE DOUBLE WITH HIGH ZERO
        DAD     B               ; GO PAST DIMS BY ADDING ON TWICE #DIMS (2 BYTE GUYS)
        DAD     B               ; ONE MORE TO ACCOUNT FOR #DIMS
        INX     H
ARYSTR: XCHG                    ; SAVE CURRENT POSIT IN (D,E)
        LHLD    TEMP3           ; GET END OF ARRAY
        XCHG                    ; FIX (H,L) BACK TO CURRENT
        COMPAR                  ; SEE IF AT END OF ARRAY
        JZ      ARYVAR          ; END OF ARRAY, TRY NEXT ARRAY
        LXI     B,ARYSTR        ; ADDR OF WHERE TO RETURN TO
DVAR2:  PUSH    B               ; GOES ON STACK
DVAR:   ORI     128             ; FORCE DVAR TO CALL GRBVAR
DVARS:  PUSHM                   ; SAVE LENGTH
        PUSHM                   ; SKIP NEXT TWO BYTES
        POP     D               ; GET POINTER INTO D,E
        POP     B               ; POP OF STRING LENGTH
        RP                      ; IF WASN'T A STR, RETURN
        MOV     A,C             ; GET LENGTH OF STRING
        ORA     A               ; SET CONDITION CODES
        RZ                      ; NULL STRING, RETURN
        MOV     B,H             ; MOVE (H,L) TO (B,C)
        MOV     C,L
        LHLD    FRETOP          ; GET POINTER TO TOP OF STRING FREE SPACE
        COMPAR                  ; IS THIS STRING'S POINTER .LT. FRETOP
        MOV     H,B             ; MOVE (B,C) BACK TO (H,L)
        MOV     L,C
        RC                      ; IF NOT, NO NEED TO MESS WITH IT FURTHER
        POP     H               ; GET RETURN ADDRESS OFF STACK
        XTHL                    ; GET MAX SEEN SO FAR & SAVE RETURN ADDRESS
        COMPAR                  ; LET'S SEE
        XTHL                    ; SAVE MAX SEEN & GET RETURN ADDRESS OFF STACK
        PUSH    H               ; SAVE RETURN ADDRESS BACK
        MOV     H,B             ; MOVE (B,C) BACK TO (H,L)
        MOV     L,C
        RNC                     ; IF NOT, LET'S LOOK AT NEXT VAR
        POP     B               ; POP RETURN ADDR OFF STACK
        POP     PSW             ; POP OFF MAX SEEN
        POP     PSW             ; AND VARIABLE POINTER
        PUSH    H               ; PUSH NEW VARIABLE POINTER
        PUSH    D               ; AND NEW MAX POINTER
        PUSH    B               ; SAVE RETURN ADDRESS BACK
        RET                     ; AND RETURN

; HERE WHEN MADE ONE COMPLETE PASS THRU STRING VARS
GRBPAS: POP     D               ; POP OFF MAX POINTER
        POP     H               ; AND GET VARIABLE POINTER
        MOV     A,L             ; GET LOW IN
        ORA     H               ; SEE IF ZERO POINTER
        RZ                      ; IF END OF COLLECTION, MAYBE RETURN TO GETSPA
        DCX     H               ; CURRENTLY JUST PAST THE DESCRIPTOR
        MOV     B,M             ; (B)=HIGH BYTE OF DATA POINTER
        DCX     H
        MOV     C,M             ; (B,C)=POINTER AT STRING DATA
        PUSH    H               ; SAVE THIS LOCATION SO POINTER CAN BE UPDATED AFTER MOVE
        DCX     H
        DCX     H
        MOV     L,M             ; (L)=STRING LENGTH
        MVI     H,0             ; (H,L) GET CHARACTER COUNT
        DAD     B               ; (H,L)=POINTER BEYOND STRING
        MOV     D,B
        MOV     E,C             ; (D,E)=ORIGINAL POINTER
        DCX     H               ; DON'T MOVE ONE BEYOND STRING
        MOV     B,H             ; GET TOP OF STRING IN (B,C)
        MOV     C,L
        LHLD    FRETOP          ; GET TOP OF FREE SPACE
        CALL    BLTUC           ; MOVE STRING
        POP     H               ; GET BACK POINTER TO DESC.
        MOV     M,C             ; SAVE FIXED ADDR
        INX     H               ; MOVE POINTER
        MOV     M,B             ; HIGH PART
        MOV     L,C
        MOV     H,B             ; (H,L)=NEW POINTER
        DCX     H               ; FIX UP FRETOP
        JMP     FNDVAR          ; AND TRY TO FIND HIGH AGAIN

; CAT: CONCATENATES TWO STRINGS (FACLO CONTAINS FIRST, (H,L) POINTS BEYOND '+')
CAT:    PUSH    B               ; PUT OLD PRECEDENCE BACK ON
        PUSH    H               ; SAVE TEXT POINTER
        LHLD    FACLO           ; GET POINTER TO STRING DESC.
        XTHL                    ; SAVE ON STACK & GET TEXT POINTER BACK
        CALL    EVAL            ; EVALUATE REST OF FORMULA
        XTHL                    ; SAVE TEXT POINTER, GET BACK DESC.
        CALL    CHKSTR
        MOV     A,M
        PUSH    H               ; SAVE DESC. POINTER
        LHLD    FACLO           ; GET POINTER TO 2ND DESC.
        PUSH    H               ; SAVE IT
        ADD     M               ; ADD TWO LENGTHS TOGETHER
        MVI     E,ERRLS         ; SEE IF RESULT .LT. 256
        JC      ERROR           ; ERROR "LONG STRING"
        CALL    STRINI          ; GET INITIAL STRING
        POP     D               ; GET 2ND DESC.
        CALL    FRETMP
        XTHL                    ; SAVE POINTER TO IT
        CALL    FRETM2          ; FREE UP 1ST TEMP
        PUSH    H               ; SAVE DESC. POINTER (FIRST)
        LHLD    DSCTMP+2        ; GET POINTER TO FIRST (verbatim as printed in Sep 10 listing)
        XCHG                    ; IN (D,E)
        CALL    MOVINS          ; MOVE IN THE FIRST STRING
        CALL    MOVINS          ; AND THE SECOND
        LXI     H,TSTOP         ; CAT REENTERS FORMULA EVALUATION AT TSTOP
        XTHL
        PUSH    H               ; TEXT POINTER OFF FIRST, THEN RETURN ADDRESS OF TSTOP
        JMP     PUTNEW

MOVINS: POP     H               ; GET RETURN ADDR
        XTHL                    ; PUT BACK, BUT GET DESC.
        PUSHM                   ; GET LENGTH ON STACK
        PUSHM                   ; AND POINTER
        POP     B               ; TEXT POINTER HERE
        POP     H               ; CHARACTER COUNT HERE
MOVSTR: INR     L
MOVLP:  DCR     L               ; SET CC'S
        RZ                      ; 0, NO BYTE TO MOVE
        LDAX    B               ; GET CHAR
        STAX    D               ; SAVE IT
        INX     B               ; MOVE POINTERS
        INX     D
        JMP     MOVLP           ; KEEP DOING IT

; FRETMP / FREFAC / FRESTR: FREE STRING TEMPORARY IF AT TOP OF TEMP STACK
FRESTR: CALL    CHKSTR          ; MAKE SURE IT'S A STRING
FREFAC: LHLD    FACLO
FRETM2: XCHG                    ; FREE UP THE TEMP IN THE FACLO
FRETMP: LHLD    TEMPPT          ; GET TEMP POINTER
        DCX     H               ; LOOK AT WHAT IS IN THE LAST TEMP
        MOV     B,M             ; (B,C)=POINTER AT STRING
        DCX     H
        MOV     C,M
        DCX     H               ; DECREMENT TEMPPT BY STRSIZ
        DCX     H
        COMPAR                  ; SEE IF (D,E) POINT AT THE LAST
        XCHG                    ; RETURN WITH (H,L) POINTING AT CURRENT DESCRIPTOR
        RNZ                     ; RETURN NOW IF NOW FREEING DONE
        SHLD    TEMPPT          ; UPDATE THE TEMP POINTER SINCE IT'S BEEN DECREMENTED
        PUSH    D               ; SAVE (D,E) TO RETURN IN (H,L)
        MOV     D,B             ; (D,E)=POINTER AT STRING
        MOV     E,C
        DCX     D               ; SUBTRACT ONE
        MOV     C,M             ; (C)=LENGTH OF THE STRING FREED UP
        LHLD    FRETOP          ; SEE IF IT'S THE FIRST ONE IN STRING SPACE
        COMPAR
        JNZ     NOTLST          ; NO SO DON'T ADD
        MOV     B,A             ; MAKE (B)=0
        DAD     B               ; ADD
        SHLD    FRETOP          ; AND UPDATE FRETOP
NOTLST: POP     H               ; GET POINTER AT CURRENT DESCRIPTOR
        RET

; LEN AND ASC FUNCTIONS (Pages 74-75, lines 7060-7096)
LEN:    LXI     B,SNGFLT        ; CALL SNGFLT WHEN DONE
        PUSH    B               ; LIKE SO
LEN1:   CALL    FRESTR          ; FREE UP TEMP POINTED TO BY FACLO
        XRA     A               ; FORCE NUMERIC FLAG
        MOV     D,A             ; SET HIGH OF (D,E) TO ZERO FOR VAL
        STA     VALTYP
        MOV     A,M
        ORA     A               ; SET CONDITION CODES ON LENGTH
        RET

ASC:    CALL    LEN1            ; SET UP ORIGINAL STR
        JZ      FCERR           ; NULL STR, BAD ARG
        INX     H               ; BUMP POINTER
        INX     H               ; BUMP POINTER
        PUSHM                   ; GET ADDRESS
        POP     H               ; GET ADDR IN (H,L)
        MOV     A,M             ; GET FIRST CHAR
        JMP     SNGFLT          ; SNGFLT IT

; CHR$ FUNCTION (Page 75, lines 7097-7116)
CHRS:   MVI     A,1             ; ONE CHARACTER STR
        CALL    STRINI          ; GET STRING IN DSCTMP
        CALL    CONINT          ; GET INTEGER IN RANGE
        LHLD    DSCTMP+2        ; GET ADDR OF STR (verbatim as printed in Sep 10 listing)
        MOV     M,E             ; SAVE ASCII BYTE
FINBCK: POP     B               ; RETURN TO HIGHER LEVEL & SKIP THE CHKNUM CALL
        JMP     PUTNEW          ; GO CALL PUTNEW

; LEFT$, RIGHT$, MID$ FUNCTIONS (Pages 75-76, lines 7117-7231)
LEFTS:  CALL    PREAM           ; TEST THE PARAMETERS
        XRA     A               ; LEFT NEVER CHANGES STRING POINTER
LEFT3:  XTHL                    ; SAVE TEXT POINTER
        MOV     C,A             ; OFFSET NOW IN (C)
LEFT2:  PUSH    H               ; SAVE DESC. FOR FRETMP
        MOV     A,M             ; GET STRING LENGTH
        CMP     B               ; ENTIRE STRING WANTED?
        JC      ALLSTR          ; IF #CHARS ASKED FOR .GE. LENGTH, YES
        MOV     A,B             ; GET TRUNCATED LENGTH OF STRING
        DB      11H             ; SKIP OVER MVI USING "LXI D,"
ALLSTR: MVI     C,0             ; MAKE OFFSET ZERO
        PUSH    B               ; SAVE OFFSET ON STACK
        CALL    GETSPA          ; GET SPACE FOR NEW STRING
        POP     B               ; GET BACK OFFSET
        POP     H               ; GET BACK DESC. POINTER
        PUSH    H               ; BUT KEEP ON STACK
        INX     H               ; MOVE TO STRING POINTER FIELD
        INX     H
        MOV     B,M             ; GET POINTER LOW
        INX     H
        MOV     H,M             ; POINTER HIGH
        MOV     L,B             ; GET LOW IN L
        MVI     B,0             ; GET READY TO ADD OFFSET TO POINTER
        DAD     B               ; ADD IT
        MOV     B,H             ; GET OFFSET POINTER IN (B,C)
        MOV     C,L
        CALL    STRAD2          ; SAVE INFO IN DSCTMP
        MOV     L,A             ; GET # OF CHARS TO MOVE IN L
        CALL    MOVSTR          ; MOVE THEM IN
        POP     D               ; GET BACK DESC. POINTER
        CALL    FRETMP          ; FREE IT UP
        JMP     PUTNEW          ; PUT TEMP IN TEMP LIST

RIGHTS: CALL    PREAM           ; CHECK ARG
        POP     D               ; GET DESC. POINTER
        PUSH    D               ; LEAVE ON FOR LEFT
        LDAX    D               ; GET PRESENT LEN OF STR
        SUB     B               ; SUBTRACT 2ND PARM
        JMP     LEFT3           ; CONTINUE WITH LEFT CODE

MIDS:   XCHG                    ; PUT THE TEXT POINTER IN (H,L)
        MOV     A,M             ; GET THE FIRST CHARACTER
        CALL    PREAM2          ; GET OFFSET OFF STACK AND MAKE SURE DOES NOT = 0
        PUSH    B               ; PUT OFFSET ON TO THE STACK
        MVI     E,255           ; IF TWO ARG GUY, TRUNCATE
        CPI     ')'
        JZ      MID2            ; (E) SAYS USE ALL CHARS
        SYNCHK  44              ; COMMA? MUST DELINEATE 3RD ARG
        CALL    GETBYT          ; GET ARGUMENT IN (E)
MID2:   SYNCHK  ')'             ; MUST BE FOLLOWED BY )
        POP     PSW             ; GET OFFSET BACK IN A
        XTHL                    ; SAVE TEXT POINTER, GET DESC.
        LXI     B,LEFT2         ; WHERE TO RETURN TO
        PUSH    B               ; GOES ON STACK
        DCR     A               ; SUB ONE FROM OFFSET
        CMP     M               ; POINTER PAST END OF STR?
        MVI     B,0             ; ASSUME NULL LENGTH STR
        RNC                     ; YES, JUST USE NULL STR
        MOV     C,A             ; SAVE OFFSET OF CHARACTER POINTER
        MOV     A,M             ; GET PRESENT LEN OF STR
        SUB     C               ; SUBTRACT INDEX (2ND ARG)
        CMP     E               ; IS IT TRUNCATION
        MOV     B,A             ; GET CALCED LENGTH IN B
        RC                      ; IF NOT USE PARTIAL STR
        MOV     B,E             ; USE TRUNCATED LENGTH
        RET                     ; RETURN TO LEFT2

; =============================================================================
; ALTAIR I/O FUNCTIONS: INP, OUT, WAIT (Pages 76-77, lines 7232-7291)
; =============================================================================
FNINP:  CALL    CONINT          ; GET INTEGER CHANNEL #
        STA     INPWRD+1        ; GEN INP INSTR
INPWRD: IN      0               ; THE INP INSTR
        JMP     SNGFLT          ; SNGFLT RESULT

FNOUT:  CALL    SETIO           ; GET READY
OUTWRD: OUT     0               ; DO IT
        RET                     ; AND THAT'S ALL

; WAIT CHANNEL#,MASK,MASK2
FNWAIT: CALL    SETIO           ; SET UP FOR WAIT
        PUSH    PSW             ; SAVE THE MASK
        MVI     E,0             ; DEFAULT MASK2 TO ZERO
        DCX     H
        CHRGET                  ; SEE IF THE STATEMENT ENDED
        JZ      NOTTHR          ; IF NO THIRD ARGUMENT SKIP THIS
        SYNCHK  44              ; MAKE SURE THERE IS A ","
        CALL    GETBYT
NOTTHR: POP     B               ; REGET THE "AND" MASK
STAINP: IN      0               ; THE INPUT INSTR
        XRA     E               ; XOR WITH MASK2
        ANA     B               ; AND WITH MASK
        JZ      STAINP          ; LOOP UNTIL RESULT IS NON-ZERO
        RET

; =============================================================================
; PREAM, SETIO, GETBYT, CONINT, VAL (Pages 76-77, lines 7292-7395)
; =============================================================================
; USED BY RIGHTS AND LEFTS FOR PARAMETER CHECKING AND SETUP
PREAM:  XCHG                    ; PUT THE TEXT POINTER IN (H,L)
        SYNCHK  ')'             ; PARAM LIST SHOULD END
; USED BY MIDS FOR PARAMETER CHECKING AND SETUP
PREAM2: POP     B               ; GET RETURN ADDR OFF STACK
        POP     D               ; GET LENGTH OF ARG OFF STACK
        PUSH    B               ; SAVE RETURN ADDR BACK ON
        MOV     B,E             ; SAVE INIT LENGTH
        INR     B
        DCR     B               ; SEE IF EQUAL TO ZERO
        JZ      FCERR           ; IT MUST NOT BE 0
        RET

SETIO:  CALL    GETBYT          ; GET INTEGER CHANNEL NUMBER IN (A)
        STA     STAINP+1        ; SETUP "WAIT"
        STA     OUTWRD+1        ; SETUP "OUT"
        SYNCHK  44              ; MAKE SURE THERE IS A COMMA
        DB      06H             ; "MVI B," AROUND THE CHRGET

GTBYTC: CHRGET
GETBYT: CALL    FRMNUM          ; READ FORMULA INTO THE FAC
CONINT: CALL    POSINT          ; CONVERT THE FAC TO A SINGLE BYTE INTEGER
        MOV     A,D             ; SHOULD BE .LT. 256
        ORA     A               ; SET CC'S
        JNZ     FCERR           ; WASN'T ERROR
        DCX     H               ; ACTUALLY FUNCTIONS CAN GET HERE WITH BAD (H,L)
        CHRGET                  ; SET CONDITION CODES ON TERMINATOR
        MOV     A,E             ; RETURN THE RESULT IN (A) AND (E)
        RET

; THE VAL FUNCTION TAKES A STRING AND TURNS IT INTO A NUMBER BY CALLING FIN
VAL:    CALL    LEN1            ; DO SETUP, SET RESULT=REAL
        JZ      ZERO            ; RETURN ZERO IF NULL
        MOV     E,A             ; GET LENGTH OF STR
        INX     H
        INX     H               ; KLUDGE: PUT ZERO AT END OF STRING SO FIN STOPS
        PUSHM
        MOV     H,B
        MOV     L,C
        DAD     D
        MOV     B,M             ; SAVE CHARACTER BEYOND STRING
        MOV     M,D             ; STORE 0 TERMINATOR
        XTHL
        PUSH    B               ; SAVE MODIFIED CHARACTER
        MOV     A,M             ; GET FIRST CHARACTER OF ARGUMENT
        CALL    FIN             ; TURN IT INTO A NUMBER IN THE FAC
        POP     B               ; GET THE MODIFIED CHARACTER BACK
        POP     H               ; GET THE POINTER TO THE MODIFIED CHARACTER
        MOV     M,B             ; RESTORE THE CHARACTER
        RET

; =============================================================================
; DISK CODE (DSKFUN != 0) (Page 80, lines 7558-7653)
; =============================================================================
        IF DSKFUN NE 0
; DSKOS STRING,SECTOR WRITES THE STRING (UP TO 132 DECIMAL CHARS) ON THE SECTOR
; DSKI$(SECTOR) RETURNS THE 133 BYTE STRING STORED ON SECTOR
DSKOS:  CALL    FRMEVL          ; EVALUATE FORMULA
        SYNCHK  44              ; FOLLOWED BY COMMA
        PUSH    H               ; SAVE TEXT POINTER
        CALL    FRESTR          ; FREE UP THE FACLO
        XTHL                    ; (H,L)=TXTPTR SAVE POINTER AT STRING DESC ON STACK
        CALL    GETBYT          ; EVALUATE 2ND ARG (SECTOR) IN (E)
        XTHL                    ; SAVE EXT POINTER, GET DESC.
        PUSHM                   ; (C)=LENGTH (H,L)=POINTER
        PUSHM
        POP     H               ; (H,L) GET STRING POINTER
        POP     B
        MOV     B,A             ; SECTOR NUMBER INTO (B)
        MVI     A,137
        SUB     C
        JC      FCERR           ; STRING TOO LONG
        INR     A
        MOV     E,A             ; NUMBER OF ZEROS+1
        MVI     D,64            ; SETUP A MASK
        INR     C
        MVI     A,4             ; LOAD THE HEAD
        OUT     9               ; TO DISK STATUS
SECLP:  IN      9               ; GET SECTOR STATUS (^O11)
        RAR                     ; TEST FOR START OF SECTOR
        JNC     SECLP           ; KEEP WAITING
        ANI     63              ; START OF SECTOR, RIGHT ONE?
        CMP     B               ; COMPARE TO FIND OUT
        JNZ     SECLP           ; IF NOT
        MVI     A,128           ; WRITE ENABLE DISK
        OUT     9
        MVI     B,255           ; ALL ONE'S ALWAYS WRITTEN FIRST
WRITOK: IN      8               ; GET STATUS
        ANA     D               ; WRITE OK?
        JZ      WRITOK          ; NO, KEEP LOOPING
        MOV     A,B             ; GET CHARACTER TO WRITE
        OUT     10              ; SEND IT OUT
        DCR     C               ; TEST FOR NULL
        JZ      ZKLOP
NOTYTD: IN      8               ; POLL
        ANA     D               ; MASK TEST
        JZ      NOTYTD          ; WAITING
        MOV     A,M             ; GET CHARACTER
        OUT     10
        DCR     C               ; DECREMENT CHARACTER COUNT
        INX     H
        JNZ     NOTYTD
ZKLOP:  IN      8
        ANA     D
        JZ      ZKLOP
        OUT     10              ; PUT OUT A ZERO
        DCR     E
        JNZ     ZKLOP
TRUFIN: MVI     A,8             ; UNLOAD THE HEAD
        OUT     9
        POP     H
        RET                     ; DONE

DSKIS:  MVI     A,137           ; A LOT OF CHARACTERS ARE COMING
        CALL    STRINI          ; MAKE ROOM!
        CALL    CONINT          ; WHERE ARE THEY? SECTOR NOW IN (E)
        LHLD    DSCTMP+2        ; PLACE TO STORE THEM
        MVI     A,4             ; LOAD THE HEAD
        OUT     9
SECLP2: IN      9               ; GET SECTOR INFO
        ORA     A               ; SEE IF BEGINNING OF SECTOR (READ)
        JP      SECLP2          ; IF NOT, KEEP WAITING
        RAR                     ; FIX UP SECTOR #
        ANI     63              ; GET SECTOR #
        CMP     E               ; IS IT THE ONE WE WANTED
        JNZ     SECLP2          ; TRY TO FIND IT
        MVI     C,137           ; GET # OF CHARS TO READ
READOK: IN      8               ; GET DISK STATUS
        ORA     A               ; READY TO READ BYTE
        JP      READOK
        IN      10              ; READ THE STUFF
        MOV     M,A             ; SAVE IN STR
        INX     H               ; BUMP DEST POINTER
        DCR     C               ; LESS CHARS
        JNZ     READOK
        MVI     A,8             ; UNLOAD HEAD
        OUT     9
        JMP     FINBCK          ; USE CHRS TO FINISH UP
PATCH:  DS      20
        ENDIF

; =============================================================================
; CLOAD, CSAVE, CONSOLE (Pages 81-82, lines 7654-7761)
; =============================================================================
        IF CONSSW NE 0
CONSDO: XRA     A               ; FORCE A CHANNEL ZERO CONSOLE ON RESTART AT ZERO
        CALL    CONS2
        JMP     READY           ; TYPE "OK" AND ACCEPT INPUT
CONSUL: CALL    GETBYT          ; FETCH AN INTEGER INTO (A)
        RNZ                     ; CHECK FOR A TERMINATOR
CONS2:
        IF REALIO NE 0
        STA     CNLCA1          ; CHANGE ALL THE FLAG INPUT CHANNEL REFERENCES
        STA     CNLCA2
        STA     CNLCA3
        STA     CNLCA4
        INR     A               ; (A)=DATA INPUT CHANNEL
        STA     CNLCB1          ; CHANGE ALL THE DATA INPUT CHANNEL REFERENCES
        STA     CNLCB2
        RET
        ENDIF
        ENDIF

        IF CASSW NE 0
; CASIN READS A CHARACTER FROM THE CASSETTE INTO (A)
CASIN:  IN      6               ; ROUTINE TO READ A CHARACTER FROM CASSETTE INTO (A)
        ANI     IDONE
        JNZ     CASIN
        IN      7               ; READ THE DATA
        RET

; CASOUT OUTPUTS THE CHARACTER IN (A) TO THE CASSETTE
TWOCSO: CALL    CASOUT          ; DOUBLE OUT OF (A)
CASOUT: PUSH    PSW             ; ROUTINE TO WRITE A CHARACTER IN (A) ONTO CASSETTE
CASLK:  IN      6
        ANI     ODONE
        JNZ     CASLK           ; WAIT TILL CASSETTE IS READY
        POP     PSW             ; GET THE CHARACTER BACK
        OUT     7               ; OUTPUT THE CHARACTER
        RET

; CSAVE: HEADER IS THREE 211'S FOLLOWED BY 1-CHAR FILENAME, END IS THREE ZEROS
CSAVE:  PUSH    H
        MVI     A,211
        CALL    CASOUT          ; PUT OUT THE START BYTES
        CALL    TWOCSO          ; TWO MORE TIMES
        MOV     A,M             ; GET FILENAME
        CALL    CASOUT          ; STORE AFTER 211'S
        LHLD    TXTTAB          ; START OF PROGRAM
        XCHG
        LHLD    VARTAB          ; END OF PROGRAM
LOPCSO: LDAX    D               ; GET A BYTE FROM THE PROGRAM
        INX     D
        CALL    CASOUT          ; SEND IT OUT TO THE CASSETTE
        COMPAR                  ; AT THE END?
        JNZ     LOPCSO          ; IF NOT, OUTPUT MORE
        CALL    TWOCSO          ; TWO MORE 0'S TO MARK THE END
        POP     H               ; REGET THE TEXT POINTER
        CHRGET                  ; GO PAST THE FILE NAME
        RET

; CLOAD: CLEARS CORE AND READS A PROGRAM FROM CASSETTE
CLOAD:  STA     FACLO           ; SAVE THE FILENAME
        CALL    SCRTCH          ; RESET EVERYTHING
LOPCLK: MVI     B,3             ; NUMBER OF START CHARACTERS
LOPCL2: CALL    CASIN           ; GET A CHARACTER
        CPI     211             ; START CHARACTER?
        JNZ     LOPCLK          ; NO, RESET COUNT AND LOOK SOME MORE
        DCR     B               ; DECREMENT THE COUNT
        JNZ     LOPCL2          ; SEEN THREE YET?
        LXI     H,FACLO         ; LOOK AT THE FILENAME
        CALL    CASIN           ; READ THIS FILENAME
        CMP     M               ; MATCH?
        JNZ     LOPCLK          ; IF NOT, START COMPLETELY OVER
        LHLD    TXTTAB          ; PLACE TO STORE THE PROGRAM
DOCKS:  MVI     B,4             ; NUMBER OF ZEROS TO GET BEFORE STOPPING
DOCSMR: CALL    CASIN           ; GET A CHARACTER
        MOV     M,A             ; STORE IT
        CALL    REASON          ; MAKE SURE THERE IS ROOM
        MOV     A,M             ; REGET THE CHARACTER
        ORA     A               ; A ZERO?
        INX     H
        JNZ     DOCKS           ; RESET # OF ZEROS SEEN
        DCR     B               ; DECREMENT NUMBER OF ZEROS
        JNZ     DOCSMR          ; SEEN FOUR?
        SHLD    VARTAB          ; SETUP END OF PROGRAM
        LXI     H,REDDY         ; TYPE "OK" PREMATURELY
        CALL    STROUT
        JMP     FINI            ; FIX UP THE LINKS AND GO BACK TO MAIN
        ENDIF

; =============================================================================
; PEEK AND POKE (Page 82, lines 7762-7801)
; =============================================================================
PEEK:   CALL    POSINT          ; GET THE VALUE OF FACLO INTO (D,E)
        LDAX    D               ; READ THE VALUE
        JMP     SNGFLT          ; AND FLOAT IT

POKE:   CALL    INTID2          ; READ LOCATION TO POKE
        PUSH    D               ; SAVE THE LOCATION
        SYNCHK  44              ; CHECK FOR A COMMA
        CALL    GETBYT
        POP     D               ; GET THE ADDRESS BACK
        STAX    D               ; STORE IT AWAY
        RET                     ; SCANNED EVERYTHING

; =============================================================================
; END OF F4 (BASIC MCS 8080)
; =============================================================================

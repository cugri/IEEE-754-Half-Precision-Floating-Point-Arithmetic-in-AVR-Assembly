.include "m328pdef.inc"

// ADDRESS ASSIGN
.equ OP_A_L = 0x0200  .equ OP_A_H = 0x0201
.equ OP_B_L = 0x0202  .equ OP_B_H = 0x0203
.equ SUM_L  = 0x0204  .equ SUM_H = 0x0205
.equ DIF_L  = 0x0206  .equ DIF_H = 0x0207

.cseg
.org 0
    rjmp RESET
// RESET LOOP
RESET:
    ldi  r16,high(RAMEND)   out SPH,r16
    ldi  r16,low (RAMEND)   out SPL,r16
    clr  r1

    // ASSIGN NUMBERS FROM HERE
    ldi  r16,0x01  sts OP_A_L,r16    // A LOW BIT
    ldi  r16,0x7E  sts OP_A_H,r16    // A HIGH BIT
    ldi  r16,0x00  sts OP_B_L,r16   // B LOW BIT
    ldi  r16,0x3C  sts OP_B_H,r16  // B HIGH BIT

    // ? = A + B
    lds  r24,OP_A_L  lds r25,OP_A_H
    lds  r22,OP_B_L  lds r23,OP_B_H
    rcall BIT16ADD
    sts  SUM_L,r24   sts  SUM_H,r25

    // ? = A - B
    lds  r24,OP_A_L  lds  r25,OP_A_H
    lds  r22,OP_B_L  lds  r23,OP_B_H
    ldi  r20,0x80    eor  r23,r20      // FLIPPING THE SIGN (exclusive or(eor))
    rcall BIT16ADD
    sts  DIF_L,r24   sts  DIF_H,r25
STALL: rjmp STALL

//  BIT16ADD  ?  r24:r25  +  r22:r23  ?  r24:r25
BIT16ADD:
    // ADDITION
    push r2  push r3  push r4  push r5
    push r6  push r7  push r8  push r9
    push r10 push r11 push r12 push r13
    push r14 push r15 push r16 push r17
    push r26 push r27 push r28 push r29

    clr  r28                 //bit0=guard  bit1=sticky
    clr  r29                 //bit0:A_Inf 1:A_NaN 2:B_Inf 3:B_NaN

// Unpacking A
    mov  r20,r25             // signA
    andi r20,0x80
    mov  r18,r25             // expA (5 bits)
    andi r18,0x7C            lsr r18 lsr r18
    mov  r17,r25             // fracA[9:8]
    andi r17,0x03
    mov  r16,r24             // fracA[7:0]

    cpi  r18,31              brne unpckA_fnsh
    tst  r17                 brne nan_check_A
    tst  r16                 brne nan_check_A
    ori  r29,1               rjmp unpckA_dn   // A = ±?
nan_check_A: ori  r29,2
unpckA_dn:
unpckA_fnsh:
    tst  r18                 breq unpckA_subs
    ori  r17,0x04            // restore hidden 1
unpckA_subs:
    tst  r18                 brne unpckA_good
    tst  r17                 brne unpckA_set1
    tst  r16                 breq unpckA_good
unpckA_set1: ldi  r18,1          // sub-normal ? exp = 1
unpckA_good:

// IN[ACKING B
    mov  r21,r23             andi r21,0x80
    mov  r19,r23             andi r19,0x7C  lsr r19 lsr r19
    mov  r27,r23             andi r27,0x03
    mov  r14,r22
    cpi  r19,31              brne unpckB_fnsh
    tst  r27                 brne nan_check_B
    tst  r14                 brne nan_check_B
    ori  r29,4               rjmp unpckB_dn   ; B = ±?
nan_check_B: ori  r29,8
unpckB_dn:
unpckB_fnsh:
    tst  r19                 breq unpckB_subs
    ori  r27,0x04
unpckB_subs:
    tst  r19                 brne unpckB_good
    tst  r27                 brne unpckB_set1
    tst  r14                 breq unpckB_good
unpckB_set1: ldi  r19,1
unpckB_good:

//Checking for special values NAN ,infinte, finite
    sbrc r29,1               rjmp nan_case_reset   // A NaN
    sbrc r29,3               rjmp nan_case_reset   // B NaN
    sbrs r29,0               rjmp infinity_check_B
    sbrs r29,2               rjmp infinity_reset_A // only A?
    mov  r30,r20             eor  r30,r21   // both ?
    sbrs r30,7               rjmp infinity_reset_A // same sign
nan_case_reset:
    ldi  r24,0x01            ldi  r25,0x7E  // quiet NaN
    rjmp RET_SP
infinity_check_B:
    sbrs r29,2               rjmp FINITE
infinity_reset_B:
    ldi  r24,0x00            ldi  r25,0x7C
    or   r25,r21             rjmp RET_SP
infinity_reset_A:
    ldi  r24,0x00            ldi  r25,0x7C
    or   r25,r20
RET_SP:
    pop  r29 pop r28 pop r27 pop r26
    pop  r17 pop r16 pop r15 pop r14
    pop  r13 pop r12 pop r11 pop r10
    pop  r9  pop r8  pop r7  pop r6
    pop  r5  pop r4  pop r3  pop r2
    ret

//FINITE PATH
FINITE:
fnt_pth:
    tst  r18 brne chkB
    tst  r17 brne chkB
    tst  r16 brne chkB
    movw r24,r22                     // result = B
    rjmp PACKING
chkB:
    tst  r19 brne Aligning
    tst  r27 brne Aligning
    tst  r14 brne Aligning
    mov  r24,r16  mov  r25,r17       //result = A
    rjmp PACKING

// ALLIGNING EXP
Aligning:
    cp   r18,r19        breq AXeq
    brlo AX_B_gt

AX_A_gt:
    mov  r30,r18        sub  r30,r19
    cpi  r30,11         brlo shiftA
    rjmp PACKING_DONE   // big gap ? A dominates
shiftA:
    bst  r14,0
    sbrc r28,0          ori  r28,0x02
    bld  r28,0
    lsr  r14            ror  r27
    dec  r30            brne shiftA
    mov  r26,r18        rjmp ProcessSign

AX_B_gt:
    mov  r30,r19        sub  r30,r18
    cpi  r30,11         brlo shiftB
    mov  r24,r22        mov  r25,r23
    rjmp PACKING_DONE
shiftB:
    bst  r16,0
    sbrc r28,0          ori  r28,0x02
    bld  r28,0
    lsr  r16            ror  r17
    dec  r30            brne shiftB
    mov  r26,r19
AXeq: mov  r26,r18

// PROCESIGN THE SIGN
ProcessSign:
    eor  r22,r22        mov  r22,r20   eor  r22,r21
    sbrs r22,7          rjmp Addition_PATH   // same sign ? add

// SUBSTRACTION PATH
SUBTRACTION_path:
    cp   r17,r27        brlo B_big
    brne A_big
    cp   r16,r14        brlo B_big
A_big:
    mov  r11,r20        sub  r16,r14   sbc  r17,r27
    rjmp NORMALISE
B_big:
    mov  r11,r21        sub  r14,r16   sbc  r27,r17
    mov  r16,r14        mov  r17,r27

//NORMALISING THE VALUE
NORMALISE:
    tst  r17            brne have1
    tst  r16            brne have1
    rjmp ZERO_RES
have1:
    sbrc r17,2          rjmp ROUNDING
    tst  r26            breq ROUNDING
renorm_loop:
    dec  r26
    breq ROUNDING                         // PATCH #1
    bst  r16,7
    sbrc r28,0          ori  r28,0x02
    bld  r28,0
    lsl  r16            rol  r17
    sbrc r17,2          rjmp ROUNDING
    rjmp renorm_loop

// ADDDITION PATJ
Addition_PATH:
    mov  r11,r20
    add  r16,r14
    adc  r17,r27
    sbrc r17,3          rjmp OVERFLW_loop
    rjmp ROUNDING

//OVERFLOW HANDLING
OVERFLW_loop:
    bst  r16,0
    sbrc r28,0          ori  r28,0x02
    bld  r28,0
    lsr  r17            ror  r16
    inc  r26
    cpi  r26,31         breq INFIFY
    rjmp ROUNDING
INFIFY:
    clr  r17            clr  r16       clr  r28
    rjmp PACKING

// ROUNBDING TO NEAREST EVEN
ROUNDING:
    sbrs r28,0          rjmp PACKING
    sbrs r28,1
    sbrc r16,0          rjmp INC_R
    sbrc r28,1
INC_R:
    inc  r16            brne PACKING
    inc  r17
    sbrc r17,3          rjmp ROUND_OVF
    rjmp PACKING
ROUND_OVF:
    inc  r26
    clr  r17            clr  r16       clr  r28
    rjmp PACKING

// PACKING STUFF
PACKING:
    
    cpi  r26,31         breq pack_keep
    sbrs r17,2          clr  r26
pack_keep:
    mov  r25,r17        andi r25,0x03
    mov  r24,r16
    mov  r14,r26        lsl  r14  lsl  r14
    or   r25,r14
    or   r25,r11

PACKING_DONE:
    pop  r29 pop  r28 pop  r27 pop  r26
    pop  r17 pop  r16 pop  r15 pop  r14
    pop  r13 pop  r12 pop  r11 pop  r10
    pop  r9  pop  r8  pop  r7  pop  r6
    pop  r5  pop  r4  pop  r3  pop  r2
    ret

ZERO_RES:
    clr  r24  clr  r25
    rjmp PACKING_DONE

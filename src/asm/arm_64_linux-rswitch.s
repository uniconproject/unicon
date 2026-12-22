#
# Context switch for ARM64/Linux (aarch64).  (Position-independent code.)
# Jafar Al-Gharaibeh, Nov 2016.
#
#
        .file       "rswitch.s"
        .section    .rodata
        .ERR:       .string     "new_context() returned in coswitch"
        .text
        .globl     coswitch
        .type      coswitch, %function

coswitch:
        # coswitch(old_cstate, new_cstate, first)
        #
        #     x0     old_cstate
        #     x1     new_cstate
        #     x2     first (equals 0 if first activation)
        #
        #     AArch64: sp is not x31 (xzr); use sp directly
        #     AArch32: sp=r13, lr=r14, pc=r15
        #
        # args : r0-r7
        # r8 indirect location, c++?
        # Must save   : r30, r31
        # x18 is the platform register (Android's shadow call stack
        # pointer): it is neither saved nor loaded.
        # Don't touch : r?
        # Good measure: r19-28
        # Scratch     : r9-r15
        # Others      : ?
        #
        # Old stack pointer -> old_cstate[0]
        # Old link register -> old_cstate[1]
        mov     x9,  sp
        str     x9,  [x0]
        mov     x9,  x30
        str     x9,  [x0, #8]
        # frame pointer
        str     x29, [x0, #16]

        str     x19, [x0, #32]
        str     x20, [x0, #40]
        str     x21, [x0, #48]
        str     x22, [x0, #56]
        str     x23, [x0, #64]
        str     x24, [x0, #72]
        str     x25, [x0, #80]
        str     x26, [x0, #88]
        str     x27, [x0, #96]
        str     x28, [x0, #104]

        # d8-d15: the low halves of v8-v15 are callee-saved
        str     d8,  [x0, #112]
        str     d9,  [x0, #120]
        str     d10, [x0, #128]
        str     d11, [x0, #136]
        str     d12, [x0, #144]
        str     d13, [x0, #152]
        str     d14, [x0, #160]
        str     d15, [x0, #168]

        # Otherwise load the new state
        # new_cstate[0] -> new stack pointer
        # new_cstate[1] -> new link register
        ldr     x9,  [x1]
        mov     sp,  x9
        ldr     x9,  [x1, #8]
        mov     x30,  x9
        # frame pointer
        ldr     x29, [x1, #16]

        ldr     x19, [x1, #32]
        ldr     x20, [x1, #40]
        ldr     x21, [x1, #48]
        ldr     x22, [x1, #56]
        ldr     x23, [x1, #64]
        ldr     x24, [x1, #72]
        ldr     x25, [x1, #80]
        ldr     x26, [x1, #88]
        ldr     x27, [x1, #96]
        ldr     x28, [x1, #104]

        # d8-d15: the low halves of v8-v15 are callee-saved
        ldr     d8,  [x1, #112]
        ldr     d9,  [x1, #120]
        ldr     d10, [x1, #128]
        ldr     d11, [x1, #136]
        ldr     d12, [x1, #144]
        ldr     d13, [x1, #152]
        ldr     d14, [x1, #160]
        ldr     d15, [x1, #168]


        # first==0 -> first activation -> new_context
        cmp     x2, #0
        beq     .L1

        ret

.L1:
        # Executed only once, first==0
        #
        # Call new_context((int) 0, (ptr) 0)
        # set the arguments x0 and x1 to zeros
        mov     x0, #0
        mov     x1, #0
        bl      new_context
        # we should never get here, if we do call syserr(...)
        adrp    x0, .ERR
        add     x0, x0, :lo12:.ERR
        bl      syserr

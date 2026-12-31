/*
 * Opcode definitions used in icode.
 */

/*
 * Operators. These must be in the same order as in odefs.h.  Not very nice,
 *  but it'll have to do until we think of another way to do this.  (It's
 *  always been thus.)
 */
#define Op_Asgn           1
#define Op_Bang           2
#define Op_Cat            3
#define Op_Compl          4
#define Op_Diff           5
#define Op_Div            6
#define Op_Eqv            7
#define Op_Inter          8
#define Op_Lconcat        9
#define Op_Lexeq         10
#define Op_Lexge         11
#define Op_Lexgt         12
#define Op_Lexle         13
#define Op_Lexlt         14
#define Op_Lexne         15
#define Op_Minus         16
#define Op_Mod           17
#define Op_Mult          18
#define Op_Neg           19
#define Op_Neqv          20
#define Op_Nonnull       21
#define Op_Null          22
#define Op_Number        23
#define Op_Numeq         24
#define Op_Numge         25
#define Op_Numgt         26
#define Op_Numle         27
#define Op_Numlt         28
#define Op_Numne         29
#define Op_Plus          30
#define Op_Power         31
#define Op_Random        32
#define Op_Rasgn         33
#define Op_Rcv           34
#define Op_RcvBk         35
#define Op_Refresh       36
#define Op_Rswap         37
#define Op_Sect          38
#define Op_Snd           39
#define Op_SndBk         40
#define Op_Size          41
#define Op_Subsc         42
#define Op_Swap          43
#define Op_Tabmat        44
#define Op_Toby          45
#define Op_Unions        46
#define Op_Value         47
/*
 * Other instructions.
 */
#define Op_Bscan         117
#define Op_Ccase         118
#define Op_Chfail        119
#define Op_Coact         120
#define Op_Cofail        48
#define Op_Coret         49
#define Op_Create        50
#define Op_Cset          51
#define Op_Dup           52
#define Op_Efail         53
#define Op_EInit         116
#define Op_Eret          54
#define Op_Escan         55
#define Op_Esusp         56
#define Op_Field         57
#define Op_Goto          58
#define Op_Init          59
#define Op_Int           60
#define Op_Invoke        61
#define Op_Keywd         62
#define Op_Limit         63
#define Op_Line          64
#define Op_Llist         65
#define Op_Lsusp         66
#define Op_Mark          67
#define Op_Pfail         68
#define Op_Pnull         69
#define Op_Pop           70
#define Op_Pret          71
#define Op_Psusp         72
#define Op_Push1         73
#define Op_Pushn1        74
#define Op_Real          75
#define Op_Sdup          76
#define Op_Str           77
#define Op_Unmark        78
#define Op_Var           80
#define Op_Arg           81
#define Op_Static        82
#define Op_Local         83
#define Op_Global        84
#define Op_Mark0         85
#define Op_Quit          86
#define Op_Tally         88
#define Op_Apply         89


/*
 * "Absolute" address operations.  These codes are inserted in the
 * icode at run-time by the interpreter to overwrite operations
 * that initially compute a location relative to locations not known until
 * the icode file is loaded.
 */
#define Op_Acset         90
#define Op_Areal         91
#define Op_Astr          92
#define Op_Aglobal       93
#define Op_Astatic       94
#define Op_Agoto         95
#define Op_Amark         96


#define Op_Noop          98


#define Op_Colm         108             /* column number */

/*
 * Declarations and such -- used by the linker but not the run-time system.
 */

#define Op_Proc         101
#define Op_Declend      102
#define Op_End          103
#define Op_Link         104
#define Op_Version      105
#define Op_Con          106
#define Op_Filen        107

/*
 * Global symbol table declarations.
 */
#define Op_Record       105
#define Op_Impl         106
#define Op_Error        107
#define Op_Trace        108
#define Op_Lab          109
#define Op_Invocable    110

/*
 * Extra instructions added for calling Icon from C (used by Posix functions)
 */
#ifdef PosixFns
#define Op_Copyd        111
#define Op_Trapret      112
#define Op_Trapfail     113
#endif                                  /* PosixFns */

#define Op_Synt         114             /* syntax code used by the linker */
#define Op_Uid          115             /* Universal Identifier for .u files */
/* Op_EInit is 116 for now. */

/*
 * e1.e2 where the value is not invoked: a method of an object is the
 *  value, with no object planted for a call (Op_Field).
 */
#define Op_Vfield       121

/*
 * Adaptive operations.  The interpreter writes one of these over an
 *  operation, at run time, when it has seen what the operation works on.
 *  Each operation in adaptive_ops[] (interp.r) has four opcodes: _G, for
 *  any operands, and up to three for operands of one kind (Op_Pnull has two
 *  entries).  They are never in an icode file, and OrdinaryOp() gives the
 *  operation one stands for.
 *
 *  _I  two integers               _V  a simple variable := a value
 *  _R  two reals                  _E  an element or a field := a value
 *  _D  operands to dereference    _F  a function with a fixed number of
 *  _S  two strings                    parameters
 *                                 _P  a procedure with a fixed number
 *
 *  Op_Asgn_VU and the forms of Op_Pnull but _G are joined instructions: each
 *  does the work of its own operation and of the one after it in the icode,
 *  which it steps over.  Op_Asgn_VU is Op_Asgn_V and Op_Unmark, and
 *  Op_Pnull_Local pushes the null and then what Op_Local pushes.
 */
#define Op_Adaptive     124             /* the first; a multiple of 4 */
#define Op_Plus_G        124
#define Op_Plus_I        125
#define Op_Plus_R        126
#define Op_Plus_D        127
#define Op_Minus_G       128
#define Op_Minus_I       129
#define Op_Minus_R       130
#define Op_Minus_D       131
#define Op_Mult_G        132
#define Op_Mult_I        133
#define Op_Mult_R        134
#define Op_Mult_D        135
#define Op_Div_G         136
#define Op_Div_I         137
#define Op_Div_R         138
#define Op_Div_D         139
#define Op_Mod_G         140
#define Op_Mod_I         141
#define Op_Mod_R         Op_Mod_G       /* no form for two reals */
#define Op_Mod_D         143
#define Op_Numeq_G       144
#define Op_Numeq_I       145
#define Op_Numeq_R       146
#define Op_Numeq_D       147
#define Op_Numne_G       148
#define Op_Numne_I       149
#define Op_Numne_R       150
#define Op_Numne_D       151
#define Op_Numlt_G       152
#define Op_Numlt_I       153
#define Op_Numlt_R       154
#define Op_Numlt_D       155
#define Op_Numle_G       156
#define Op_Numle_I       157
#define Op_Numle_R       158
#define Op_Numle_D       159
#define Op_Numgt_G       160
#define Op_Numgt_I       161
#define Op_Numgt_R       162
#define Op_Numgt_D       163
#define Op_Numge_G       164
#define Op_Numge_I       165
#define Op_Numge_R       166
#define Op_Numge_D       167
#define Op_Asgn_G        168
#define Op_Asgn_V        169
#define Op_Asgn_E        170
#define Op_Asgn_VU       171
#define Op_Lexeq_G       172
#define Op_Lexeq_S       173
#define Op_Invoke_G      176
#define Op_Invoke_F      177
#define Op_Invoke_P      178
#define Op_Pnull_G       180             /* two entries in adaptive_ops[] */
#define Op_Pnull_Local   181
#define Op_Pnull_Arg     182
#define Op_Pnull_Aglobal 183
#define Op_Pnull_Pnull   184

#define Op_LastAdaptive Op_Pnull_Pnull
#define OrdinaryOp(op) ((op) < Op_Adaptive || (op) > Op_LastAdaptive ? (op) : \
                        adaptive_ops[((op) - Op_Adaptive) >> 2])
extern int adaptive_ops[];

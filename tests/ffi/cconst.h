/* Constants only, with no .c file beside it, for cinclude.icn. */
#ifndef CCONST_H
#define CCONST_H
#define CCONST_OCTAL 017
#define CCONST_BITS 0b101
#define CCONST_BIG 4000000000UL
#define CCONST_TAB '\t'
#define CCONST_LETTER 'A'
#define CCONST_MINE 1
#define CCONST_EMPTY
#define CCONST_LATER 1
#define CCONST_LATER 2
#define CCONST_GONE 3
#undef CCONST_GONE
#undef CCONST_MINE
#define end 4
typedef enum { CCONST_A = -1, CCONST_B, CCONST_C = 1 << 3, CCONST_D } cconst_t;
#endif

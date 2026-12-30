/*
 *  Configuration parameters that depend on computer architecture.
 *  Some depend on values defined in config.h, which is always
 *  included before this file.
 */

#ifndef CStateSize
   /*
    * The largest users are the x86-64 Windows coswitch, which also saves
    *  xmm6-xmm15, and the RISC-V one, which also saves fs0-fs11; the
    *  ARM ones save d8-d15.
    */
   #define CStateSize 30                /* size of C state for co-expressions */
#endif                                  /* CStateSize */

/*
 * The following definitions depend on the sizes of ints and pointers.
 */

/*
 * Most of the present implementations use 64-bit "words".  Note that
 *  WordBits is the number of bits in an Icon integer, not necessarily
 *  the number of bits in an int (given by IntBits).  For example,
 *  in MS-DOS an Icon integer is a long, not an int.
 *
 *  MaxStrLen must not be so large as to overlap flags.
 */

/*
 * 64-bit words.
 */

#if WordBits == 64

   #ifndef MinLong
      #define MinLong  ((word)0x8000000000000000) /* smallest long int */
   #endif

   #ifndef MaxLong
      #define MaxLong  ((word)0x7fffffffffffffff) /* largest long integer */
   #endif

   #ifdef UniconUnicode
      #define MaxStrLen ((word)ByteLenMask)  /* the byte length bits */
   #else                                /* UniconUnicode */
      #define MaxStrLen 037777777777777777777L  /* maximum string length */
   #endif                               /* UniconUnicode */

   #ifndef MaxNegInt
      #define MaxNegInt "-9223372036854775808"
   #endif

   #ifndef F_Nqual
      #define F_Nqual 0x8000000000000000        /* set if NOT string qualifier*/
   #endif                               /* F_Nqual */

   #ifndef F_Var
      #define F_Var     0x4000000000000000      /* set if variable */
   #endif                               /* F_Var */

   #ifndef F_Ptr
      #define F_Ptr     0x1000000000000000      /* set if value field is ptr */
   #endif                               /* F_Ptr */

   #ifndef F_Typecode
      #define F_Typecode  0x2000000000000000    /* set if dword incls typecode*/
   #endif                               /* F_Typecode */

#endif                                  /* WordBits == 64 */

/*
 * F_UniQual -- UTF-8-tagged string qualifier. Defined as the real bit when
 * UniconUnicode is on. Call sites that walk UTF-8 or set the tag are
 * wrapped in #ifdef UniconUnicode; IsUniQual is 0 when the feature is
 * off so a missed wrap still compiles.
 *
 * Qualifier dword layout with the feature on, 64-bit words:
 *   bits 0 to UqLenBits-1    byte length (ByteLenMask)
 *   bits UqLenBits to 58     cached codepoint count (CpCountMask);
 *                            0 = not cached
 *   bit 59                   F_UniQual
 *   bits 60 to 63            0
 * Bits 60 to 63 are the flags of other descriptors (F_Ptr, F_Typecode,
 * F_Var, F_Nqual). They stay 0 in every string, so Var() tests one bit,
 * and bit 59 is 0 in every other value, so IsUniQual() does too.
 * UqLenBits is 32 by default: strings up to 4 GiB and counts up to
 * 2^27-1. A larger UqLenBits allows longer strings and leaves fewer
 * bits for the count; at 59 there is no count field, and every count
 * is walked. Byte length has no fallback, so it gets the bits it is
 * given; a count that does not fit is not stored and is walked.
 *
 * 32-bit words: bits 0-29 byte length (MaxStrLen stays 2^27-1), bit 30
 * F_UniQual, and no count field. Bit 30 is F_Var when F_Nqual is set, so
 * there Var() tests both.
 *
 * CpCountMax is capacity, CpCountSentinel means uncached -- do not
 * conflate them.
 */
#ifdef UniconUnicode
   #if WordBits == 64
      #ifndef UqLenBits
         #define UqLenBits 32
      #endif                            /* UqLenBits */
      #if UqLenBits < 32 || UqLenBits > 59
         #error "UqLenBits must be from 32 to 59"
      #endif                            /* UqLenBits */
      #define F_UniQual     ((uword)1 << 59)
      #define ByteLenMask   (((uword)1 << UqLenBits) - 1)
      #if UqLenBits < 59
         #define CpCountShift UqLenBits
         #define CpCountMax   (((uword)1 << (59 - UqLenBits)) - 1)
         #define CpCountMask  (CpCountMax << CpCountShift)
      #endif                            /* UqLenBits < 59 */
   #else                                /* WordBits == 64 */
      #define F_UniQual     ((uword)1 << 30)
      #define ByteLenMask   (((uword)1 << 30) - 1)
   #endif                               /* WordBits == 64 */
#else                                   /* UniconUnicode */
   #define F_UniQual 0
   #define ByteLenMask   (~F_UniQual)
#endif                                  /* UniconUnicode */

#ifndef CpCountMask                     /* no count field */
   #define CpCountMask   0
   #define CpCountShift  0
   #define CpCountMax    0
#endif                                  /* CpCountMask */
#define CpCountSentinel 0               /* uncached (tagged => >=1 cp) */

/*
 * 32-bit words.
 */

#if WordBits == 32

   #define MaxLong  ((long int)017777777777L)   /* largest long integer */
   #define MinLong  ((long int)020000000000L)   /* smallest long integer */

   #define MaxNegInt "-2147483648"

   #define MaxStrLen 0777777777         /* maximum string length */

   #define F_Nqual      0x80000000      /* set if NOT string qualifier */
   #define F_Var        0x40000000      /* set if variable */
   #define F_Ptr        0x10000000      /* set if value field is pointer */
   #define F_Typecode   0x20000000      /* set if dword includes type code */

#endif                                  /* WordBits == 32 */

/*
 * Values that depend on the number of bits in an int (not necessarily
 * the same as the number of bits in a word).
 */

#if IntBits == 64
   #define LogIntBits   6                       /* log of IntBits */
   #define MaxUnsigned 01777777777777777777777L /* largest unsigned integer */
   #define MaxInt       0777777777777777777777L /* largest int */
   /*
    * Cset initialization and access macros.
    */
   #define fwd(w0, w1, w2, w3) \
    (((w0)&0xffff) | (((unsigned)(w1)&0xffff)<<16) | \
    (((unsigned)(w2)&0xffff)<<32) | (((unsigned)(w3)&0xffff)<<48))
   #define cset_display(w0,w1,w2,w3,w4,w5,w6,w7,w8,w9,wa,wb,wc,wd,we,wf) \
    {fwd(w0,w1,w2,w3),fwd(w4,w5,w6,w7),fwd(w8,w9,wa,wb),fwd(wc,wd,we,wf)}
   #define Cset32(b,c) (*CsetPtr(b,c)>>(32*CsetOff((b)>>5)))  /* 32b of cset */
#endif                                  /* IntBits == 64 */

#if IntBits == 32
   #define LogIntBits   5               /* log of IntBits */
   #define MaxUnsigned  037777777777    /* largest unsigned integer */
   #define MaxInt       017777777777    /* largest int */
   /*
    * Cset initialization and access macros.
    */
   #define twd(w0,w1)   (((w0)&0xffff) | (((unsigned)w1)<<16))
   #define cset_display(w0,w1,w2,w3,w4,w5,w6,w7,w8,w9,wa,wb,wc,wd,we,wf) \
      {twd(w0,w1),twd(w2,w3),twd(w4,w5),twd(w6,w7), \
       twd(w8,w9),twd(wa,wb),twd(wc,wd),twd(we,wf)}
   #define Cset32(b,c) (*CsetPtr(b,c))  /* 32 bits of cset */
#endif                                  /* IntBits == 32 */

#if IntBits == 16
   #define LogIntBits   4                       /* log of IntBits */
   #define MaxUnsigned ((unsigned int)0177777)  /* largest unsigned integer */
   #define MaxInt       077777                  /* largest int */

   #ifndef MaxListSlots
      #define MaxListSlots 8000         /* largest list-element block */
   #endif                               /* MaxListSlots */

   /*
    * Cset initialization and access macros.
    */
   #define cset_display(w0,w1,w2,w3,w4,w5,w6,w7,w8,w9,wa,wb,wc,wd,we,wf) \
      {w0,w1,w2,w3,w4,w5,w6,w7,w8,w9,wa,wb,wc,wd,we,wf}
   #define Cset32(b,c) (((unsigned long)(unsigned int)(*CsetPtr((b)+16,c))<<16) | \
      ((unsigned long)(unsigned int)(*CsetPtr(b,c))))  /* 32 bits of cset */
#endif                                  /* IntBits == 16 */

/*
 * Header words of a static cset block, ahead of cset_display(). With
 * UniconUnicode the block has a variable size (it can carry codepoint
 * ranges), so the header also holds the block size, and the tag.
 */
#ifdef UniconUnicode
   #define CsetHdr(n)   T_Cset, CsetBlkSize(0), (n), 0
#else                                   /* UniconUnicode */
   #define CsetHdr(n)   T_Cset, (n)
#endif                                  /* UniconUnicode */

#ifndef LogHuge
   #define LogHuge 309                  /* maximum base-10 exp+1 of real */
#endif                                  /* LogHuge */

#ifndef Big
   #define Big 9007199254740992.        /* larger than 2^53 lose precision */
#endif                                  /* Big */

#ifndef Precision
   #define Precision 16                 /* digits in string from real */
#endif                                  /* Precision */

/*
 * Parameters that configure tables and sets:
 *
 *  HSlots      Initial number of hash buckets; must be a power of 2.
 *  LogHSlots   Log to the base 2 of HSlots.
 *
 *  HSegs       Maximum number of hash bin segments; the maximum number of
 *              hash bins is HSlots * 2 ^ (HSegs - 1).
 *
 *              If Hsegs is increased above 12, the arrays log2h[] and segsize[]
 *              in the runtime system will need modification.
 *
 *  MaxHLoad    Maximum loading factor; more hash bins are allocated when
 *              the average bin exceeds this many entries.
 *
 *  MinHLoad    Minimum loading factor; if a newly created table (e.g. via
 *              copy()) is more lightly loaded than this, bins are combined.
 *
 *  Because splitting doubles the number of hash bins, and combining halves it,
 *  MaxHLoad should be at least twice MinHLoad.
 */

#ifndef HSlots
      #define HSlots     16
      #define LogHSlots  4
#endif                                  /* HSlots */

#if ((1 << LogHSlots) != HSlots)
   Deliberate Syntax Error -- HSlots and LogHSlots are inconsistent
#endif                                  /* HSlots / LogHSlots consistency */

#ifndef HSegs
      #define HSegs      18
#endif                                  /* HSegs */

#ifndef MinHLoad
   #define MinHLoad  1
#endif                                  /* MinHLoad */

#ifndef MaxHLoad
   #define MaxHLoad  5
#endif                                  /* MaxHLoad */

/*
 * The number of bits in each base-B digit; the type DIGIT (unsigned int)
 *  in rt.h must be large enough to hold this many bits.
 *  It must be at least 2 and at most WordBits / 2.
 */
#define NB           (WordBits / 2)

/*
 * The number of decimal digits at which the image lf a large integer
 * goes from exact to approximate (to avoid possible long delays in
 * conversion from large integer to string because of its quadratic
 * complexity).
 */
#define MaxDigits       30

/*
 * Memory sizing.
 */

/*
 * # of co-expressions to allocate before garbage collecting (to cleanup co-expressions)
 * Possibly should be based on physical memory size.
 */
#ifndef AlcMax
   #define AlcMax 250
#endif                                  /* AlcMax */

/*
 * Maximum sized block that can be allocated (via malloc() or such).
 */
#ifndef MaxBlock
   #if IntBits == 16
      #define MaxBlock 65000            /* leaves room for malloc header */
   #else                                /* IntBits == 16 */
      #define MaxBlock MaxUnsigned
   #endif                               /* IntBits == 16 */
#endif                                  /* MaxBlock */

/*
 * What follows is default memory sizing. Implementations with special
 *  requirements may specify these values in define.h.
 */

#ifndef MaxStrSpace
   #if IntBits == 16
      #define MaxStrSpace 65000         /* size of the string space in bytes */
   #else                                /* IntBits == 16 */
      #define MaxStrSpace 500000        /* size of the string space in bytes */
   #endif                               /* IntBits == 16 */
#endif                                  /* MaxStrSpace */

#ifndef MaxAbrSize
   #if IntBits == 16
      #define MaxAbrSize 65000          /* size of the block region in bytes */
   #else                                /* IntBits == 16 */
      #define MaxAbrSize 500000         /* size of the block region in bytes */
   #endif                               /* IntBits == 16 */
#endif                                  /* MaxAbrSize */

#ifndef MaxDefaultRegion
   #define MaxDefaultRegion 64000000    /* most a default region starts at */
#endif                                  /* MaxDefaultRegion */

#ifndef MStackSize
      #define MStackSize 50000          /* size of the main stack in words */
#endif                                  /* MStackSize */

#ifndef StackSize
   #define StackSize    2000            /* words in co-expression stack */
#endif                                  /* StackSize */

#ifndef QualLstSize
   #define QualLstSize  5000            /* size of qualifier pointer region */
#endif                                  /* QualLstSize */

#ifndef ActStkBlkEnts
   #ifdef CoExpr
      #define ActStkBlkEnts   25        /* number of entries in an astkblk */
   #else                                /* CoExpr */
      #define ActStkBlkEnts    1        /* number of entries in an astkblk */
   #endif                               /* CoExpr */
#endif                                  /* ActStkBlkEnts */

#ifndef RegionCushion
   #define RegionCushion 35             /* % memory cushion to avoid thrashing*/
#endif                                  /* RegionCushion */

#ifndef RegionGrowth
   #define RegionGrowth 200             /* % region growth when full */
#endif                                  /* RegionGrowth */

#ifndef RegionStart
   #define RegionStart 4000000          /* least room after a collection */
#endif                                  /* RegionStart */

#ifndef RegionLive
   #define RegionLive 1600              /* % of the live data, room after one */
#endif                                  /* RegionLive */

#ifndef RegionMore
   #define RegionMore 40000000          /* most room beyond half the live data */
#endif                                  /* RegionMore */

/*
 * Minimum regions sizes (presently not used).
 */
#ifndef MinStatSize
   #ifdef CoExpr
      #define MinStatSize       10240   /* size of the static region in bytes*/
   #else                                /* CoExpr */
      #define MinStatSize        1024   /* size of static region in bytes */
   #endif                               /* CoExpr */
#endif                                  /* MinStatSize */

#ifndef MinStrSpace
   #define MinStrSpace           5000   /* size of the string space in bytes */
#endif                                  /* MinStrSpace */

#ifndef MinAbrSize
   #define MinAbrSize            5000   /* size of the block region in bytes */
#endif                                  /* MinAbrSize */

#ifndef MinMStackSize
   #define MinMStackSize         2000   /* size of the main stack in words */
#endif                                  /* MinMStackSize */

#ifndef MinStackSize
   #define MinStackSize          1000   /* words in co-expression stack */
#endif                                  /* MinStackSize */

#ifndef MinQualLstSize
   #define MinQualLstSize         500   /* size of qualifier pointer region */
#endif                                  /* MinQualLstSize */

#ifndef GranSize
   #define GranSize                64   /* storage allocation granule size */
#endif                                  /* GranSize */

#ifndef Sqlinc
   #define Sqlinc 128*sizeof(dptr *)    /* qualifier pointer list increment */
#endif                                  /* Sqlinc */

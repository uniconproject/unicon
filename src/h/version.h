/*
 * version.h -- version identification
 */

#undef DVersion
#undef Version
#undef UVersion
#undef IVersion

/* Include build information for files that need version details */

#include "../h/revision.h"

/*
 *  Icon version number and date.
 *  These are the only two entries that change any more.
 */

#ifdef UNICON_VERSION
   #define VersionNumber UNICON_VERSION
#else
   #define VersionNumber "13.2"
#endif
#ifdef UNICON_VERSION_DATE
   #define VersionDate UNICON_VERSION_DATE
#else
   #define VersionDate "October 15, 2020"
#endif

/*
 * Version number to insure format of data base matches version of iconc
 *  and rtt.
 */

#define DVersion "12.1.00"

#if COMPILER

   /*
    * &version
    */
   #define Version  "Unicon Version " VersionNumber " (iconc).  " VersionDate

#else                                   /* COMPILER */

   /*
    *  &version
    */
   #define Version  "Unicon Version " VersionNumber ".  " VersionDate

   /*
    * Version numbers to be sure ucode is compatible with the linker
    * and icode is compatible with the run-time system.
    */

   /*
    * Ucode U12.1.01 adds the vfield instruction.  The linker also takes
    * U12.1.00 ucode, which has none.
    */
   #define UVersion "U12.1.01"
   #define UPrevVersion "U12.1.00"

       #ifdef FieldTableCompression

          #if IntBits == 16
             #define IVerSizes "FT/16/16"
          #endif                                /* IntBits == 16 */

          #if IntBits == 32
#if WordBits==64
             #define IVerSizes "FT/32/64"
#else
             #define IVerSizes "FT/32/32"
#endif
          #endif                                /* IntBits == 32 */

          #if IntBits == 64
             #define IVerSizes "FT/64/64"
          #endif                                /* IntBits == 64 */

       #else                            /* FieldTableCompression */

          #if IntBits == 16
             #define IVerSizes "/16/32"
          #endif                                /* IntBits == 16 */

          #if IntBits == 32
#if WordBits==64
             #define IVerSizes "/32/64"
#else
             #define IVerSizes "/32/32"
#endif
          #endif                                /* IntBits == 32 */

          #if IntBits == 64
             #define IVerSizes "/64/64"
          #endif                                /* IntBits == 64 */

       #endif                           /* FieldTableCompression */

       /*
        * Icode version 32 adds Op_Vfield.  Version 31 pads a word operand
        * after its opcode, where version 30 padded before the opcode.  The
        * interpreter runs all three.
        */
       #ifdef UniconUnicode
          /*
           * Tagged string lengths and the cset block layout differ, so
           * Unicode icode has a version number of its own and no previous
           * one.  It changes with the bits of a string's length word too.
           */
          #define IVersion "I12.U.33u" IVerSizes
          #define IPrevVersion IVersion
          #define IPrevVersion2 IVersion
       #else                            /* UniconUnicode */
          #define IVersion "I12.U.32" IVerSizes
          #define IPrevVersion "I12.U.31" IVerSizes
          #define IPrevVersion2 "I12.U.30" IVerSizes
       #endif                           /* UniconUnicode */

#endif                                  /* COMPILER */

/*
 * Version number for event monitoring.
 */
#define Eversion "12.0.00"

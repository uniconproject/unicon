/*
 * File: fmisc.r
 * Contents:
 *  args, char, collect, copy, display, function, iand, icom, image, ior,
 *  ishift, ixor, [keyword], [load], ord, name, runerr, seq, sort, sortf,
 *  type, variable
 */
#if !COMPILER
#include "../h/opdefs.h"
#endif                                  /* !COMPILER */

"args(x,i) - produce number of arguments for procedure x."

function{0,1} args(x,i)

   if is:proc(x) then {
      abstract { return integer }
      inline { return C_integer BlkD(x,Proc)->nparam; }
      }
   else if !is:coexpr(x) then
      runerr(106, x)
   else if is:null(i) then {
      abstract { return integer }
      inline {
#ifdef MultiProgram
         return C_integer BlkD(x,Coexpr)->program->tstate->Xnargs;
#else
         fail;
#endif                                  /* MultiProgram */
         }
      }
   else if !cnv:integer(i) then
      runerr(103, i)
   else {
      abstract { return any_value }
      inline {
#ifdef MultiProgram
         int c_i = IntVal(i);
         if ((c_i <= 0) || (c_i > BlkD(x,Coexpr)->program->tstate->Xnargs)) fail;
         return BlkD(x,Coexpr)->program->tstate->Xargp[IntVal(i)];
#else
         fail;
#endif                                  /* MultiProgram */
         }
      }
end

#if !COMPILER
#ifdef ExternalFunctions

/*
 * callout - call a C library routine (or any C routine that doesn't call Icon)
 *   with an argument count and a list of descriptors.  This routine
 *   doesn't build a procedure frame to prepare for calling Icon back.
 */
function{1} callout(x[nargs])
   body {
      dptr retval;
      int signal;

      /*
       * Little cheat here.  Although this is a var-arg procedure, we need
       *  at least one argument to get started: pretend there is a null on
       *  the stack.  NOTE:  Actually, at present, varargs functions always
       *  have at least one argument, so this doesn't plug the hole.
       */
      if (nargs < 1)
         runerr(103, nulldesc);

      /*
       * Call the 'C routine caller' with a pointer to an array of descriptors.
       *  Note that these are being left on the stack. We are passing
       *  the name of the routine as part of the convention of calling
       *  routines with an argc/argv technique.
       */
      signal = -1;                      /* presume successful completiong */
      retval = extcall(x, nargs, &signal);
      if (signal >= 0) {
         if (retval == NULL)
            runerr(signal);
         else
            runerr(signal, *retval);
         }
      if (retval != NULL) {
         return *retval;
         }
      else
         fail;
      }
end

#endif                                  /* ExternalFunctions */
#endif                                  /* !COMPILER */


"char(i) - produce a string consisting of character i."

function{1} char(i)

   if !cnv:C_integer(i) then
      runerr(101,i)
   abstract {
      return string
      }
   body {
      if (i < 0 || i > 255) {
         irunerr(205, i);
         errorfail;
         }
      return string(1, (char *)&allchars[FromAscii(i) & 0xFF]);
      }
end


#ifdef UniconUnicode
"uchar(i) - produce a UTF-8 encoded string for Unicode codepoint i. The"
" Unicode-aware alternative to char(), which stays byte-oriented (0-255)"
" for compatibility with existing programs."

function{1} uchar(i)

   if !cnv:C_integer(i) then
      runerr(101,i)
   abstract {
      return string
      }
   body {
      unsigned char uq_buf[4];
      int uq_w;

      if (i < 0 || i > 0x10FFFF) {
         irunerr(205, i);
         errorfail;
         }
      /* surrogate codepoints (D800-DFFF) are not valid standalone
         Unicode scalar values -- reserved for UTF-16 encoding, never
         appear in well-formed UTF-8 */
      if (i >= 0xD800 && i <= 0xDFFF) {
         irunerr(205, i);
         errorfail;
         }

      if (i <= 0x7F) {
         uq_buf[0] = (unsigned char)i;
         uq_w = 1;
         }
      else if (i <= 0x7FF) {
         uq_buf[0] = 0xC0 | (i >> 6);
         uq_buf[1] = 0x80 | (i & 0x3F);
         uq_w = 2;
         }
      else if (i <= 0xFFFF) {
         uq_buf[0] = 0xE0 | (i >> 12);
         uq_buf[1] = 0x80 | ((i >> 6) & 0x3F);
         uq_buf[2] = 0x80 | (i & 0x3F);
         uq_w = 3;
         }
      else {
         uq_buf[0] = 0xF0 | (i >> 18);
         uq_buf[1] = 0x80 | ((i >> 12) & 0x3F);
         uq_buf[2] = 0x80 | ((i >> 6) & 0x3F);
         uq_buf[3] = 0x80 | (i & 0x3F);
         uq_w = 4;
         }

      {
      tended struct descrip uq_result;
      char *uq_sptr;
      Protect(uq_sptr = alcstr((char *)uq_buf, uq_w), runerr(0));
      MakeStr(uq_sptr, uq_w, &uq_result);
      if (uq_w > 1) {
         /* genuinely multi-byte by construction -- tag it, and the
            codepoint count is trivially 1, no scan needed */
         SetUniQual(uq_result);
         SetCpCount(uq_result, 1);
         }
      return uq_result;
      }
      }
end
#endif                                  /* UniconUnicode */


"collect(i1,i2) - call garbage collector to ensure i2 bytes in region i1."
" no longer works."

function{1} collect(region, bytes)

   if !def:C_integer(region, (C_integer)0) then
      runerr(101, region)
   if !def:C_integer(bytes, (C_integer)0) then
      runerr(101, bytes)

   abstract {
      return null
      }
   body {
      CURTSTATE();
      if (bytes < 0) {
         irunerr(205, bytes);
         errorfail;
         }
      switch (region) {
         case 0:
            DO_COLLECT(0);
            break;
         case Static:
            DO_COLLECT(Static);                  /* i2 ignored if i1==Static */
            break;
         case Strings:
            if (DiffPtrs(strend,strfree) >= bytes){
               DO_COLLECT(Strings);             /* force unneeded collection */
               }
            else if (!reserve(Strings, bytes))  /* collect & reserve bytes */
               fail;
            break;
         case Blocks:
            if (DiffPtrs(blkend,blkfree) >= bytes){
               DO_COLLECT(Blocks);              /* force unneeded collection */
               }
            else if (!reserve(Blocks, bytes))   /* collect & reserve bytes */
               fail;
            break;
         default:
            irunerr(205, region);
            errorfail;
         }
      return nulldesc;
      }
end


"copy(x) - make a copy of object x."

function{1} copy(x)
   abstract {
      return type(x)
      }
   type_case x of {
      null:
      string:
      cset:
      integer:
      real:
      file:
      proc:
      coexpr:
#ifdef PatternType
      pattern:
#endif                                  /* PatternType */
         inline {
            /*
             * Copy the null value, integers, long integers, reals, files,
             *  csets, procedures, and such by copying the descriptor.
             *  Note that for integers, this results in the assignment
             *  of a value, for the other types, a pointer is directed to
             *  a data block.
             */
            return x;
            }

      list:
         inline {
            /*
             * Pass the buck to cplist to copy a list.
             */
#ifdef Arrays
         if (BlkD(x,List)->listtail!=NULL){
#endif                                  /* Arrays */
            if (cplist(&x, &result, (word)1, BlkD(x,List)->size + 1) == RunError)
               runerr(0);
#ifdef Arrays
               }
         else if ( BlkType(BlkD(x,List)->listhead)==T_Realarray){
            if (cprealarray(&x, &result, (word)1, BlkD(x,List)->size + 1) == RunError)
               runerr(0);
            }
         else /*if ( BlkType(BlkD(x,List)->listhead)==T_Intarray)*/{
            if (cpintarray(&x, &result, (word)1, BlkD(x,List)->size + 1) == RunError)
               runerr(0);
            }
#endif                                  /* Arrays */
            return result;
            }
      table: {
         body {
            if (cptable(&x, &result, BlkD(x,Table)->size) == RunError) {
               runerr(0);
               }
            return result;
            }
         }

      set: {
         body {
            /*
             * Pass the buck to cpset to copy a set.
             */
            if (cpset(&x, &result, BlkD(x,Set)->size) == RunError)
               runerr(0);
            return result;
            }
         }

      record: {
         body {
            /*
             * Note, these pointers don't need to be tended, because they are
             *  not used until after allocation is complete.
             */
            struct b_record *new_rec;
            tended struct b_record *old_rec;
            dptr d1, d2;
            int i;

            /*
             * Allocate space for the new record and copy the old
             *  one into it.
             */
            old_rec = BlkD(x, Record);
            i = Blk(old_rec->recdesc,Proc)->nfields;

            /* #%#% param changed ? */
            Protect(new_rec = alcrecd(i,old_rec->recdesc), runerr(0));
            d1 = new_rec->fields;
            d2 = old_rec->fields;
            while (i--)
               *d1++ = *d2++;
            Desc_EVValD(new_rec, E_Rcreate, D_Record);
            return record(new_rec);
            }
         }

      default: body {
#if Never
         if (Type(x) == T_External) {
            word n;
            tended union block *op, *bp;

            /*
             * Duplicate the block.  Recover number of data words in block,
             * then allocate new block and copy the data.
             */
            op = BlkLoc(x);
            n = (op->externl.blksize - (sizeof(struct b_external) -
                 sizeof(word))) / sizeof(word);
            Protect(bp = (union block *)alcextrnl(n), runerr(0));
            while (n--)
               bp->externl.exdata[n] = op->externl.exdata[n];
            result.dword = D_External;
            BlkLoc(result) = bp;
            return result;
            }
         else
#endif                                  /* Never */
            runerr(123,x);
         }
         }
end


"display(i,f) - display local variables of i most recent"
" procedure activations, plus global variables."
" Output to file f (default &errout)."

#ifdef MultiProgram
function{1} display(i,f,c)
   declare {
      struct b_coexpr *ce = NULL;
      struct progstate *savedprog;
#ifdef Concurrent
       /* rtt doesn't like CURTSTATE() in declare clause */
       struct threadstate *curtstate = TSTATE_GET();
       struct b_coexpr *curtstate_ce = curtstate->c;
#endif                                  /* Concurrent */
      }
#else                                   /* MultiProgram */
function{1} display(i,f)
#endif                                  /* MultiProgram */

   if !def:C_integer(i,(C_integer)k_level) then
      runerr(101, i)

   if is:null(f) then
       inline {
          f.dword = D_File;
          BlkLoc(f) = (union block *)&k_errout;
          }
   else if !is:file(f) then
      runerr(105, f)

#ifdef MultiProgram
   if !is:null(c) then inline {
      if (!is:coexpr(c)) runerr(118,c);
      else if (BlkLoc(c) != BlkLoc(k_current))
         ce = (struct b_coexpr *)BlkLoc(c);
      }
#endif                                          /* MultiProgram */

   abstract {
      return null
      }

   body {
      FILE *std_f;
      int r;
#if ConcurrentCOMPILER
      CURTSTATE_AND_CE();
#endif                                     /* ConcurrentCOMPILER */
      if (!debug_info)
         runerr(402);

      /*
       * Produce error if file cannot be written.
       */
      if ((BlkD(f,File)->status & Fs_Write) == 0)
         runerr(213, f);

      std_f = BlkD(f,File)->fd.fp;

      /*
       * Produce error if i is negative; constrain i to be <= &level.
       */
      if (i < 0) {
         irunerr(205, i);
         errorfail;
         }
      else if (i > k_level)
         i = k_level;

#ifdef Concurrent
      if (IS_TS_THREAD(BlkD(k_current,Coexpr)->status))
         fprintf(std_f,"thread_%ld(%ld)\n\n",
            (long)BlkD(k_current,Coexpr)->id,
            (long)BlkD(k_current,Coexpr)->size);
      else
#endif                                  /* Concurrent */
         fprintf(std_f,"co-expression_%ld(%ld)\n\n",
            (long)BlkD(k_current,Coexpr)->id,
            (long)BlkD(k_current,Coexpr)->size);

      fflush(std_f);
#ifdef MultiProgram
      if (ce) {
         savedprog = curpstate;
         if ((ce->es_pfp == NULL) || (ce->es_argp == NULL)) fail;
         ENTERPSTATE(ce->program);
         r = xdisp(ce->es_pfp, ce->es_argp, (int)i, std_f);
         ENTERPSTATE(savedprog);
       }
      else
#endif                                          /* MultiProgram */
         r = xdisp(pfp, glbl_argp, (int)i, std_f);
      if (r == Failed)
         runerr(305);
      return nulldesc;
      }
end


"errorclear() - clear error condition."

function{1} errorclear()
   abstract {
      return null
      }
   body {
      CURTSTATE();
      k_errornumber = 0;
      k_errortext = emptystr;
      k_errorvalue = nulldesc;
      have_errval = 0;
      return nulldesc;
      }
end

#if !COMPILER

"function() - generate the names of the functions."

function{*} function()
   abstract {
      return string
      }
   body {
      register int i;
      CURTSTATVAR();

      for (i = 0; i<pnsize; i++) {
         suspend string(strlen(pntab[i].pstrep), pntab[i].pstrep);
         }
      fail;
      }
end
#endif                                  /* !COMPILER */


/*
 * the bitwise operators are identical enough to be expansions
 *  of a macro.
 */

#begdef  bitop(func_name, c_op, operation)
#func_name "(i,j) - produce bitwise " operation " of i and j."
function{1} func_name(i,j)
   /*
    * i and j must be integers
    */
   if !cnv:integer(i) then
      runerr(101,i)
   if !cnv:integer(j) then
      runerr(101,j)

   abstract {
      return integer
      }
   inline {
#ifdef LargeInts
      if ((Type(i)==T_Lrgint) || (Type(j)==T_Lrgint)) {
         big_ ## c_op(i,j);
         }
      else
#endif                                  /* LargeInts */
      return C_integer IntVal(i) c_op IntVal(j);
      }
end
#enddef

#define bitand &
#define bitor  |
#define bitxor ^
#begdef big_bitand(x,y)
{
   if (bigand(&x, &y, &result) == RunError)  /* alcbignum failed */
      runerr(0);
   return result;
}
#enddef
#begdef big_bitor(x,y)
{
   if (bigor(&x, &y, &result) == RunError)  /* alcbignum failed */
      runerr(0);
   return result;
}
#enddef
#begdef big_bitxor(x,y)
{
   if (bigxor(&x, &y, &result) == RunError)  /* alcbignum failed */
      runerr(0);
   return result;
}
#enddef

bitop(iand, bitand, "AND")          /* iand(i,j) bitwise "and" of i and j */
bitop(ior,  bitor, "inclusive OR")  /* ior(i,j) bitwise "or" of i and j */
bitop(ixor, bitxor, "exclusive OR") /* ixor(i,j) bitwise "xor" of i and j */


"icom(i) - produce bitwise complement (one's complement) of i."

function{1} icom(i)
   /*
    * i must be an integer
    */
   if !cnv:integer(i) then
      runerr(101, i)

   abstract {
      return integer
      }
   inline {
#ifdef LargeInts
      if (Type(i) == T_Lrgint) {
         struct descrip td;

         td.dword = D_Integer;
         IntVal(td) = -1;
         if (bigsub(&td, &i, &result) == RunError)  /* alcbignum failed */
            runerr(0);
         return result;
         }
      else
#endif                                  /* LargeInts */
      return C_integer ~IntVal(i);
      }
end


#ifdef PatternType

"pindex_image(x,i) - produce the image of pattern x with its element number i in braces; -1 marks none."
function{1} pindex_image(x, i)
   if ! cnv:C_integer(i) then
      runerr(101, i);

   abstract {
      return string
      }
   body {

   tended union block * bp;
   register union block * ep;

   if(! cnv_pattern(&x, &x))
      runerr(127, x);

   bp = BlkLoc(x);
   ep = Blk(bp, Pattern)->pe;

   if (pattern_image(ep, -1, &result, 0, i, -1) == RunError)
      runerr(166, x);
   return result;
   }
end

#endif                                  /* PatternType */

"image(x) - return string image of object x."
/*
 *  All the interesting work happens in getimage()
 */
function{1} image(x)
   abstract {
      return string
      }
   body {
#ifdef EventMon
      type_case x of {
          tvmonitored:{
             if (getimage(VarLoc(BlkD(x,Tvmonitored)->tv),&result) == RunError)
                runerr(0);
             }
          default:{
             if (getimage(&x,&result) == RunError)
                runerr(0);
             }
      }
#else
      if (getimage(&x,&result) == RunError)
         runerr(0);
#endif
      return result;
      }
end


"ishift(i,j) - produce i shifted j bit positions (left if j<0, right if j>0)."

function{1} ishift(i,j)

   if !cnv:integer(i) then
      runerr(101, i)
   if !cnv:integer(j) then
      runerr(101, j)

   abstract {
      return integer
      }
   body {
      uword ci;                  /* shift in 0s, even if negative */
      C_integer cj;
#ifdef LargeInts
      if (Type(j) == T_Lrgint)
         runerr(101,j);
      cj = IntVal(j);
      ci = (uword)IntVal(i);
      /*
       * Without large integers, bits shifted out of a C integer are lost,
       *  as they are in a runtime built without LargeInts.
       */
      if (Type(i) == T_Lrgint || (LrgIntsOn && (cj >= WordBits
      || (ci!=0 && cj>0 && (ci >= (1uL<<(WordBits-cj-1))))))) {
         if (bigshift(&i, &j, &result) == RunError)  /* alcbignum failed */
            runerr(0);
         return result;
         }
#else                                   /* LargeInts */
      ci = (uword)IntVal(i);
      cj = IntVal(j);
#endif                                  /* LargeInts */
      /*
       * Check for a shift of WordSize or greater; handle specially because
       *  this is beyond C's defined behavior.  Otherwise shift as requested.
       */
      if (cj >= WordBits)
         return C_integer 0;
      if (cj <= -WordBits)
         return C_integer ((IntVal(i) >= 0) ? 0 : -1);
      if (cj >= 0)
         return C_integer ci << cj;
      if (IntVal(i) >= 0)
         return C_integer ci >> -cj;
      /*else*/
         return C_integer ~(~ci >> -cj);        /* sign extending shift */
      }
end


"ord(s) - produce integer ordinal (value) of single character."

function{1} ord(s)
   if !cnv:tmp_string(s) then
      runerr(103, s)
   abstract {
      return integer
      }
   body {
      if (StrLen(s) != 1)
         runerr(205, s);
      return C_integer ToAscii(*StrLoc(s) & 0xFF);
      }
end


#ifdef UniconUnicode
"uord(s) - produce the Unicode codepoint of the single UTF-8 character"
" in s. The Unicode-aware alternative to ord(), which stays byte-oriented"
" for compatibility with existing programs. Malformed UTF-8 is an error,"
" where scanning treats each such byte as one character."

function{1} uord(s)
   if !cnv:tmp_string(s) then
      runerr(103, s)
   abstract {
      return integer
      }
   body {
      unsigned char *uq_bytes;
      word uq_blen, uq_w, uq_cp, uq_k;
      unsigned char uq_b0;

      uq_blen = StrLen(s);
      if (uq_blen == 0 || uq_blen > 4)
         runerr(205, s);

      uq_bytes = (unsigned char *)StrLoc(s);
      uq_b0 = uq_bytes[0];

      if ((uq_b0 & 0x80) == 0)      { uq_w = 1; uq_cp = uq_b0; }
      else if ((uq_b0 & 0xE0) == 0xC0) { uq_w = 2; uq_cp = uq_b0 & 0x1F; }
      else if ((uq_b0 & 0xF0) == 0xE0) { uq_w = 3; uq_cp = uq_b0 & 0x0F; }
      else if ((uq_b0 & 0xF8) == 0xF0) { uq_w = 4; uq_cp = uq_b0 & 0x07; }
      else
         runerr(205, s);   /* not a valid UTF-8 lead byte */

      if (uq_blen != uq_w)
         runerr(205, s);   /* s must be exactly one codepoint's worth,
                               no more, no less -- strict per design */

      for (uq_k = 1; uq_k < uq_w; uq_k++) {
         if ((uq_bytes[uq_k] & 0xC0) != 0x80)
            runerr(205, s);   /* malformed continuation byte */
         uq_cp = (uq_cp << 6) | (uq_bytes[uq_k] & 0x3F);
         }

      /* reject overlong encodings and surrogate codepoints -- not
         well-formed UTF-8 even though the byte pattern superficially
         parses */
      if ((uq_w == 2 && uq_cp < 0x80) ||
          (uq_w == 3 && uq_cp < 0x800) ||
          (uq_w == 4 && uq_cp < 0x10000) ||
          (uq_cp >= 0xD800 && uq_cp <= 0xDFFF) ||
          uq_cp > 0x10FFFF)
         runerr(205, s);

      return C_integer uq_cp;
      }
end
#endif                                  /* UniconUnicode */


"name(v) - return the name of a variable."

#ifdef MultiProgram
function{1} name(underef v, c)
   declare {
      struct progstate *prog, *savedprog;
      }
#else                                           /* MultiProgram */
function{1} name(underef v)
#endif                                          /* MultiProgram */
   /*
    * v must be a variable
    */
   if !is:variable(v) then
      runerr(111, v);

   abstract {
      return string
      }

   body {
      C_integer i;
#if COMPILER
      if (!debug_info)
         runerr(402);
#endif

#ifdef MultiProgram
      savedprog = curpstate;
      if (is:null(c)) {
         prog = curpstate;
         }
      else if (is:coexpr(c)) {
         prog = BlkD(c,Coexpr)->program;
         }
      else {
         runerr(118,c);
         }

      ENTERPSTATE(prog);
#endif                                          /* MultiProgram */
      i = get_name(&v, &result);                /* return val ? #%#% */

#ifdef MultiProgram
      ENTERPSTATE(savedprog);
#endif                                          /* MultiProgram */

      if (i == RunError)
         runerr(0);
      return result;
      }
end


"runerr(i,x) - produce runtime error i with value x."

function{} runerr(i,x[n])

   if !cnv:C_integer(i) then
      runerr(101,i)
   body {
      if (i <= 0) {
         irunerr(205,i);
         errorfail;
         }
      /*
       * A reason to make runerr() a vararg function is so that the offending
       * value may be a null value where it was not wanted.
       */
      if (n == 0)
         runerr((int)i);
      else
         runerr((int)i, x[0]);
      }
end

"seq(i, j) - generate i, i+j, i+2*j, ... ."

function{1,*} seq(from, by)

   if !def:C_integer(from, 1) then
      runerr(101, from)
   if !def:C_integer(by, 1) then
      runerr(101, by)
   abstract {
      return integer
      }
   body {
      word seq_lb = 0, seq_ub = 0;
      CURTSTATE_AND_CE();

      /*
       * Produce error if by is 0, i.e., an infinite sequence of from's.
       */
      if (by > 0) {
         seq_lb = MinLong + by;
         seq_ub = MaxLong;
         }
      else if (by < 0) {
         seq_lb = MinLong;
         seq_ub = MaxLong + by;
         }
      else if (by == 0) {
         irunerr(211, by);
         errorfail;
         }

      /*
       * Suspend sequence, stopping when largest or smallest integer
       *  is reached.
       */
      /*
       * Test before adding, rather than adding and looking for the sum
       *  to have wrapped around: signed overflow is undefined in C.
       */
      for (;;) {
         suspend C_integer from;
         if (by > 0 ? from > seq_ub - by : from < seq_lb - by)
            break;
         from += by;
         }

#if !COMPILER
      {
      /*
       * Suspending wipes out some things needed by the trace back code to
       *  render the offending expression. Restore them.
       */
      lastop = Op_Invoke;
      xnargs = 2;
      xargp = r_args;
      r_args[0].dword = D_Proc;
      r_args[0].vword.bptr = (union block *)&Bseq;
      }
#endif                                  /* COMPILER */

      runerr(203);
      }
end

"serial(x) - return serial number of structure."

function {0,1} serial(x)
   abstract {
      return integer
      }

   type_case x of {
      list:   inline {
         return C_integer BlkD(x,List)->id;
         }
      set:   inline {
         return C_integer BlkD(x,Set)->id;
         }
      table:   inline {
         return C_integer BlkD(x,Table)->id;
         }
      record:   inline {
         return C_integer BlkD(x,Record)->id;
         }
      coexpr:   inline {
         return C_integer BlkD(x,Coexpr)->id;
         }
      null: inline {
#if !ConcurrentCOMPILER
         CURTSTATE();
#endif                                     /* ConcurrentCOMPILER */
         return C_integer BlkD(k_current,Coexpr)->id;
         }
#ifdef Graphics
      file:   inline {
         if (BlkD(x,File)->status & Fs_Window) {
            wsp ws = BlkD(x,File)->fd.wb->window;
            return C_integer ws->serial;
            }
         else {
            fail;
            }
         }
#endif                                  /* Graphics */
      default:
         inline { fail; }
      }
end

"sort(x,i) - sort structure x by method i (for tables)"

function{1} sort(t, i)
   type_case t of {
      list: {
         abstract {
            return type(t)
            }
         body {
            register word size;

            /*
             * Sort the list by copying it into a new list and then using
             *  qsort to sort the descriptors.  (That was easy!)
             */
            size = BlkD(t,List)->size;
            if (cplist(&t, &result, (word)1, size + 1) == RunError)
               runerr(0);
            qsort((char *)Blk(BlkD(result,List)->listhead,Lelem)->lslots,
               (int)size, sizeof(struct descrip),(QSortFncCast) anycmp);

            Desc_EVValD(BlkLoc(result), E_Lcreate, D_List);
            return result;
            }
         }

      record: {
         abstract {
            return new list(store[type(t).all_fields])
            }
         body {
            register dptr d1;
            register word size;
            tended struct b_list *lp;
            union block *bp;
            register int i;
            /*
             * Create a list the size of the record, copy each element into
             * the list, and then sort the list using qsort as in list
             * sorting and return the sorted list.
             */
            size = Blk(BlkD(t,Record)->recdesc,Proc)->nfields;

            Protect(lp = alclist_raw(size, size), runerr(0));

            bp = BlkLoc(t);  /* need not be tended if not set until now */

            if (size > 0) {  /* only need to sort non-empty records */
               d1 = Blk(lp->listhead,Lelem)->lslots;
               for (i = 0; i < size; i++)
                  *d1++ = Blk(bp,Record)->fields[i];
               qsort((char *)Blk(lp->listhead,Lelem)->lslots,(int)size,
                     sizeof(struct descrip),(QSortFncCast)anycmp);
               }

            Desc_EVValD(lp, E_Lcreate, D_List);
            return list(lp);
            }
         }

      set: {
         abstract {
            return new list(store[type(t).set_elem])
            }
         body {
            register word size;
            tended struct descrip d;
            cnv_list(&t, &d); /* can't fail, already know t is a set */

            size = BlkD(t,Set)->size;
            if (size > 1)  /* only need to sort non-trivial sets */
               qsort((char *)Blk(BlkD(d,List)->listhead,Lelem)->lslots,
                     (int)size,sizeof(struct descrip),(QSortFncCast)anycmp);

            return d;
            }
         }

      table: {
         abstract {
            return new list(new list(store[type(t).tbl_key ++
               type(t).tbl_val]) ++ store[type(t).tbl_key ++ type(t).tbl_val])
            }
         if !def:C_integer(i, 1) then
            runerr(101, i)
         body {
            register dptr d1;
            register word size;
            register int j, k, n;
            tended struct b_table *bp;
            tended struct b_list *lp, *tp;
            tended union block *ep;
            tended struct b_slots *seg;

            switch ((int)i) {

            /*
             * Cases 1 and 2 are as in early versions of Icon
             */
               case 1:
               case 2:
                      {
               /*
                * The list resulting from the sort will have as many elements
                *  as the table has, so get that value and also make a valid
                *  list block size out of it.
                */
               size = BlkD(t,Table)->size;

               /*
                * Make sure, now, that there's enough room for all the
                *  allocations we're going to need.
                */
               if (!reserve(Blocks, (word)(sizeof(struct b_list)
                  + sizeof(struct b_lelem) + (size - 1) * sizeof(struct descrip)
                  + size * sizeof(struct b_list)
                  + size * (sizeof(struct b_lelem) + sizeof(struct descrip)))))
                  runerr(0);
               /*
                * Point bp at the table header block of the table to be sorted
                *  and point lp at a newly allocated list
                *  that will hold the the result of sorting the table.
                *
                * alclist_raw normally cannot be used if more allocations
                * may occur before the list is initialized. The reason it is
                * OK here is because of the reserve().
                */
               bp = (struct b_table *)BlkLoc(t);
               Protect(lp = alclist_raw(size, size), runerr(0));

               /*
                * If the table is empty, there is no need to sort anything.
                */
               if (size <= 0)
                  break;
               /*
                * Traverse the element chain for each table bucket.  For each
                *  element, allocate a two-element list and put the table
                *  entry value in the first element and the assigned value in
                *  the second element.  The two-element list is assigned to
                *  the descriptor that d1 points at.  When this is done, the
                *  list of two-element lists is complete, but unsorted.
                */

               n = 0;                           /* list index */
               for (j = 0; j < HSegs && (seg = bp->hdir[j]) != NULL; j++)
                  for (k = segsize[j] - 1; k >= 0; k--)
                     for (ep= seg->hslots[k];
                          BlkType(ep) == T_Telem;
                          ep = Blk(ep,Telem)->clink){
                        Protect(tp = alclist_raw(2, 2), runerr(0));
                        Blk(tp->listhead,Lelem)->lslots[0]=Blk(ep,Telem)->tref;
                        Blk(tp->listhead,Lelem)->lslots[1]=Blk(ep,Telem)->tval;
                        d1 = &Blk(lp->listhead,Lelem)->lslots[n++];
                        d1->dword = D_List;
                        BlkLoc(*d1) = (union block *)tp;
                        }
               /*
                * Sort the resulting two-element list using the sorting
                *  function determined by i.
                */
               if (i == 1)
                  qsort((char *)Blk(lp->listhead,Lelem)->lslots, (int)size,
                        sizeof(struct descrip), (QSortFncCast)trefcmp);
               else
                  qsort((char *)Blk(lp->listhead,Lelem)->lslots, (int)size,
                        sizeof(struct descrip), (QSortFncCast)tvalcmp);
               break;           /* from cases 1 and 2 */
               }
            /*
             * Cases 3 and 4 were introduced in Version 5.10.
             */
               case 3 :
               case 4 :
                       {
            /*
             * The list resulting from the sort will have twice as many
             *  elements as the table has, so get that value and also make
             *  a valid list block size out of it.
             */
            size = BlkD(t,Table)->size * 2;

            /*
             * Point bp at the table header block of the table to be sorted
             *  and point lp at a newly allocated list
             *  that will hold the the result of sorting the table.
             */
            bp = (struct b_table *)BlkLoc(t);
            Protect(lp = alclist_raw(size, size), runerr(0));

            /*
             * If the table is empty there's no need to sort anything.
             */
            if (size <= 0)
               break;

            /*
             * Point d1 at the start of the list elements in the new list
             * element block in preparation for use as an index into the list.
             */
            d1 = Blk(lp->listhead,Lelem)->lslots;
            /*
             * Traverse the element chain for each table bucket.  For each
             *  table element copy the the entry descriptor and the value
             *  descriptor into adjacent descriptors in the lslots array
             *  in the list element block.
             *  When this is done we now need to sort this list.
             */

            for (j = 0; j < HSegs && (seg = bp->hdir[j]) != NULL; j++)
               for (k = segsize[j] - 1; k >= 0; k--)
                  for (ep = seg->hslots[k];
                       BlkType(ep) == T_Telem;
                       ep = Blk(ep,Telem)->clink) {
                     *d1++ = Blk(ep,Telem)->tref;
                     *d1++ = Blk(ep,Telem)->tval;
                     }
            /*
             * Sort the resulting two-element list using the
             *  sorting function determined by i.
             */
            if (i == 3)
               qsort((char *)Blk(lp->listhead,Lelem)->lslots, (int)size / 2,
                     (2 * sizeof(struct descrip)),(QSortFncCast)trcmp3);
            else
               qsort((char *)Blk(lp->listhead,Lelem)->lslots, (int)size / 2,
                     (2 * sizeof(struct descrip)),(QSortFncCast)tvcmp4);
            break; /* from case 3 or 4 */
               }

            default: {
               irunerr(205, i);
               errorfail;
               }

            } /* end of switch statement */

            /*
             * Make result point at the sorted list.
             */

            Desc_EVValD(lp, E_Lcreate, D_List);
            return list(lp);
            }
         }

      default:
         runerr(115, t);                /* structure expected */
      }
end

/*
 * trefcmp(d1,d2) - compare two-element lists on first field.
 */

int trefcmp(dptr d1,dptr d2)
   {

#ifdef DeBug
   if (d1->dword != D_List || d2->dword != D_List)
      syserr("trefcmp: internal consistency check fails.");
#endif                                  /* DeBug */

   return (anycmp(&(Blk(BlkD(*d1,List)->listhead,Lelem)->lslots[0]),
                  &(Blk(BlkD(*d2,List)->listhead,Lelem)->lslots[0])));
   }

/*
 * tvalcmp(d1,d2) - compare two-element lists on second field.
 */

int tvalcmp(dptr d1,dptr d2)
   {

#ifdef DeBug
   if (d1->dword != D_List || d2->dword != D_List)
      syserr("tvalcmp: internal consistency check fails.");
#endif                                  /* DeBug */

   return (anycmp(&(Blk(BlkD(*d1,List)->listhead,Lelem)->lslots[1]),
      &(Blk(BlkD(*d2,List)->listhead,Lelem)->lslots[1])));
   }

/*
 * The following two routines are used to compare descriptor pairs in the
 *  experimental table sort.
 *
 * trcmp3(dp1,dp2)
 */

int trcmp3(struct dpair *dp1, struct dpair *dp2)
{
   return (anycmp(&((*dp1).dr),&((*dp2).dr)));
}
/*
 * tvcmp4(dp1,dp2)
 */

int tvcmp4(struct dpair *dp1, struct dpair *dp2)
   {
   return (anycmp(&((*dp1).dv),&((*dp2).dv)));
   }


"sortf(x,i) - sort list or set x on field i of each member"

function{1} sortf(t, i)
   type_case t of {
      list: {
         abstract {
            return type(t)
            }
         if !def:C_integer(i, 1) then
            runerr (101, i)
         body {
            register word size;
            extern word sort_field;

            if (i == 0) {
               irunerr(205, i);
               errorfail;
               }
            /*
             * Sort the list by copying it into a new list and then using
             *  qsort to sort the descriptors.  (That was easy!)
             */
            size = BlkD(t,List)->size;
            if (cplist(&t, &result, (word)1, size + 1) == RunError)
               runerr(0);
            sort_field = i;
            qsort((char *)Blk(BlkD(result,List)->listhead,Lelem)->lslots,
               (int)size, sizeof(struct descrip),(QSortFncCast) nthcmp);

            Desc_EVValD(BlkLoc(result), E_Lcreate, D_List);
            return result;
            }
         }

      record: {
         abstract {
            return new list(any_value)
            }
         if !def:C_integer(i, 1) then
            runerr(101, i)
         body {
            register dptr d1;
            register word size;
            tended struct b_list *lp;
            union block *bp;
            register int j;
            extern word sort_field;

            if (i == 0) {
               irunerr(205, i);
               errorfail;
               }
            /*
             * Create a list the size of the record, copy each element into
             * the list, and then sort the list using qsort as in list
             * sorting and return the sorted list.
             */
            size = Blk(BlkD(t,Record)->recdesc,Proc)->nfields;

            Protect(lp = alclist_raw(size, size), runerr(0));

            bp = BlkLoc(t);  /* need not be tended if not set until now */

            if (size > 0) {  /* only need to sort non-empty records */
               d1 = Blk(lp->listhead,Lelem)->lslots;
               for (j = 0; j < size; j++)
                  *d1++ = Blk(bp,Record)->fields[j];
               sort_field = i;
               qsort((char *)Blk(lp->listhead,Lelem)->lslots,(int)size,
                  sizeof(struct descrip),(QSortFncCast)nthcmp);
               }

            Desc_EVValD(lp, E_Lcreate, D_List);
            return list(lp);
            }
         }

      set: {
         abstract {
            return new list(store[type(t).set_elem])
            }
         if !def:C_integer(i, 1) then
            runerr (101, i)
         body {
            register dptr d1;
            register word size;
            register int j, k;
            tended struct b_list *lp;
            union block *ep, *bp;
            register struct b_slots *seg;
            extern word sort_field;

            if (i == 0) {
               irunerr(205, i);
               errorfail;
               }
            /*
             * Create a list the size of the set, copy each element into
             * the list, and then sort the list using qsort as in list
             * sorting and return the sorted list.
             */
            size = BlkD(t,Set)->size;

            Protect(lp = alclist_raw(size, size), runerr(0));

            bp = BlkLoc(t);  /* need not be tended if not set until now */

            if (size > 0) {  /* only need to sort non-empty sets */
               d1 = Blk(lp->listhead,Lelem)->lslots;
               for (j = 0; j < HSegs && (seg = BlkPH(bp,Table,hdir)[j]) != NULL; j++)
                  for (k = segsize[j] - 1; k >= 0; k--)
                     for (ep=seg->hslots[k];ep!=NULL;ep=BlkPE(ep,Telem,clink))
                        *d1++ = BlkPE(ep,Selem,setmem);
               sort_field = i;
               qsort((char *)Blk(lp->listhead,Lelem)->lslots,(int)size,
                     sizeof(struct descrip),(QSortFncCast)nthcmp);
               }

            Desc_EVValD(lp, E_Lcreate, D_List);
            return list(lp);
            }
         }

      default:
         runerr(125, t);        /* list, record, or set expected */
      }
end

/*
 * nthcmp(d1,d2) - compare two descriptors on their nth fields.
 */
word sort_field;                /* field number, set by sort function */
#ifdef DescriptorDouble
#define NthReal word                    /* not used: reals are in line */
#else                                   /* DescriptorDouble */
#define NthReal struct b_real
#endif                                  /* DescriptorDouble */
static dptr nth (dptr d, dptr tmp, NthReal *rb);

#ifdef Arrays
/*
 * arr_nthint(d, isu, v) - the nth element of an array of a C integer
 *  type, in *v (unsigned if *isu); fails for anything else.
 */
static int arr_nthint(dptr d, int *isu, union uffi_value *v)
   {
   struct b_list *lp;
   struct uffi_type t;
   word i;

   if (d->dword != D_List)
      return 0;
   lp = (struct b_list *)BlkLoc(*d);
   if (lp->listtail != NULL)
      return 0;
   i = cvpos((long)sort_field, (long)lp->size);
   if (i == CvtFail || i > lp->size)
      return 0;
   arr_type(lp->listhead, &t);
   if (t.isreal)
      return 0;
   ffi_getelem(&t, ArrData(lp->listhead), i-1, v);
   *isu = t.isunsigned;
   return 1;
   }
#endif                                  /* Arrays */

int nthcmp(dptr d1, dptr d2)
   {
   int t1, t2, rv;
   dptr e1, e2;
   struct descrip tmp1, tmp2;   /* an array's element, made in place */
   NthReal rb1, rb2;

   t1 = Type(*d1);
   t2 = Type(*d2);
#ifdef Arrays
   if (t1 == T_List && t2 == T_List) {
      /*
       * Two integer arrays: their elements compare exactly, also those
       *  too big for a word, which nth() gives as reals.
       */
      int u1, u2, n1, n2;
      union uffi_value v1, v2;
      if (arr_nthint(d1, &u1, &v1) && arr_nthint(d2, &u2, &v2)) {
         n1 = !u1 && v1.i < 0;
         n2 = !u2 && v2.i < 0;
         if (n1 != n2)
            return n1 ? -1 : 1;
         if (n1)
            rv = (v1.i > v2.i) - (v1.i < v2.i);
         else {
            unsigned long long a = u1 ? v1.u : (unsigned long long)v1.i;
            unsigned long long b = u2 ? v2.u : (unsigned long long)v2.i;
            rv = (a > b) - (a < b);
            }
         if (rv != 0)
            return rv;
         return anycmp(d1, d2);
         }
      }
#endif                                  /* Arrays */
   if (t1 == t2 && (t1 == T_Record || t1 == T_List)) {
      e1 = nth(d1, &tmp1, &rb1);  /* get nth field, or NULL if none such */
      e2 = nth(d2, &tmp2, &rb2);
      if (e1 == NULL) {
         if (e2 != NULL)
            return -1;          /* no-nth-field is < any nth field */
         }
      else if (e2 == NULL)
         return 1;              /* any nth field is > no-nth-field */
      else {
         /*
          *  Both had an nth field.  If they're unequal, that decides.
          */
         rv = anycmp(e1, e2);
         if (rv != 0)
            return rv;
         }
      }
   /*
    * Comparison of nth fields was either impossible or indecisive.
    *  Settle it by comparing the descriptors directly.
    */
   return anycmp(d1, d2);
   }

/*
 * nth(d) - return the nth field of d, if any.  (sort_field is "n".)
 *  An array's element is made in *tmp (a real's block in *rb), so that
 *  no allocation happens while qsort() holds the list's slots.
 */
static dptr nth(dptr d, dptr tmp, NthReal *rb)
   {
   union block *bp;
   struct b_list *lp;
   word i, j;
   dptr rv;

   rv = NULL;
   if (d->dword == D_Record) {
      /*
       * Find the nth field of a record.
       */
      bp = BlkLoc(*d);
      i =cvpos((long)sort_field,(long)(Blk(Blk(bp,Record)->recdesc,Proc)->nfields));
      if (i != CvtFail && i <= Blk(Blk(bp,Record)->recdesc,Proc)->nfields)
         rv = &Blk(bp,Record)->fields[i-1];
      }
   else if (d->dword == D_List) {
      /*
       * Find the nth element of a list.
       */
      lp = (struct b_list *)BlkLoc(*d);
      i = cvpos ((long)sort_field, (long)lp->size);
      if (i != CvtFail && i <= lp->size) {
#ifdef Arrays
         if (lp->listtail == NULL) {
            /*
             * An array: its elements are numbers, not descriptors.  An
             *  integer too big for a word is compared as a real, since a
             *  large integer would need an allocation.
             */
            struct uffi_type t;
            union uffi_value v;

            bp = lp->listhead;
            arr_type(bp, &t);
            ffi_getelem(&t, ArrData(bp), i-1, &v);
            if (!t.isreal && (t.isunsigned ? v.u <= (unsigned long long)MaxLong :
                              (v.i >= MinLong && v.i <= MaxLong)))
               MakeInt((word)v.i, tmp);
            else {
               double r = t.isreal ? v.r :
                  t.isunsigned ? (double)v.u : (double)v.i;
#ifdef DescriptorDouble
               tmp->vword.realval = r;
#else                                   /* DescriptorDouble */
               rb->title = T_Real;
               rb->realval = r;
               BlkLoc(*tmp) = (union block *)rb;
#endif                                  /* DescriptorDouble */
               tmp->dword = D_Real;
               }
            return tmp;
            }
#endif                                  /* Arrays */
         /*
          * Locate the correct list-element block.
          */
         bp = lp->listhead;
         j = 1;
         while (i >= j + Blk(bp,Lelem)->nused) {
            j += Blk(bp,Lelem)->nused;
            bp = Blk(bp,Lelem)->listnext;
            }
         /*
          * Locate the desired element.
          */
         i += Blk(bp,Lelem)->first - j;
         if (i >= Blk(bp,Lelem)->nslots)
            i -= Blk(bp,Lelem)->nslots;
         rv = &Blk(bp,Lelem)->lslots[i];
         }
      }
   return rv;
   }


"type(x) - return type of x as a string."

function{1} type(x)
   abstract {
      return string
      }
   type_case x of {
      string:   inline { return C_string "string";    }
      null:     inline { return C_string "null";      }
      integer:  inline { return C_string "integer";   }
      real:     inline { return C_string "real";      }
      cset:     inline { return C_string "cset";      }
      file:
         inline {
#ifdef Graphics
            if (BlkD(x,File)->status & Fs_Window)
               return C_string "window";
#endif                                  /* Graphics */
            return C_string "file";
            }
      proc:     inline { return C_string "procedure"; }
      list:     inline { return C_string "list";      }
      table:    inline { return C_string "table";     }
      set:      inline { return C_string "set";       }
      record:   inline { return Blk(BlkD(x,Record)->recdesc,Proc)->recname; }
      coexpr:   inline {
#ifdef Concurrent
                   if (IS_TS_THREAD(BlkD(x, Coexpr)->status))
                      return C_string "thread";
#endif                                  /* Concurrent */
                   return C_string "co-expression";
                   }
#ifdef PatternType
      pattern:     inline { return C_string "pattern"; }
#endif                                  /* PatternType */

#ifdef EventMon
      tvmonitored:
         body {
             if (is:string(*(VarLoc(BlkD(x,Tvmonitored)->tv))))
                return C_string "foreign-local-string";
             else switch(Type(*(VarLoc(BlkD(x,Tvmonitored)->tv)))) {
                case T_Null:   { return C_string "foreign-local-null";     }
                case T_Integer:{ return C_string "foreign-local-integer";  }
                case T_Real:   { return C_string "foreign-local-real";     }
                case T_Cset:   { return C_string "foreign-local-cset";     }
                case T_File:   { return C_string "foreign-local-file";     }
                case T_Proc:   { return C_string "foreign-local-procedure";}
                case T_List:   { return C_string "foreign-local-list";     }
                case T_Table:  { return C_string "foreign-local-table";    }
                case T_Set:    { return C_string "foreign-local-set";      }
                case T_Record: { return C_string "foreign-local-record";   }
                case T_Coexpr: { return C_string "foreign-local-co-expression";}
                default:       { return C_string "foreign-local-??";       }
                }
             /*
              * won't get here; this silences a bogus rtt warning, but some
              * C compilers may be smart enough to notice and complain.
              */
             fail;
             }
#endif                                  /* EventMon */
      default:
         inline {
            if (!Qual(x) && (Type(x)==T_External)) {
               return C_string "external";
               }
            else
               runerr(123,x);
            }
      }
end


"variable(s) - find the variable with name s and return a"
" variable descriptor which points to its value."

#if COMPILER
/*
 * The compiler has one program, but it can still look i levels up and
 *  in another co-expression: variable("self", , 1) in a constructor's
 *  initially is how a class hands back an existing object.
 */
function{0,1} variable(s,c,i)

   if !cnv:C_string(s) then
      runerr(103, s)
   if !def:C_integer(i,0) then
      runerr(101,i)

   abstract {
      return variable
      }

   body {
      int rv;
      int other = 0;
      struct p_frame *save_pfp, *fp;
      dptr save_argp, ap;
      CURTSTATE_AND_CE();

      if (i < 0) {
         irunerr(205, i);
         errorfail;
         }
      if (is:null(c) || BlkLoc(c) == BlkLoc(k_current)) {
         fp = pfp;
         ap = glbl_argp;
         }
      else if (!is:coexpr(c)) {
         runerr(118, c);
         }
      else {
         fp = BlkD(c,Coexpr)->es_pfp;
         ap = BlkD(c,Coexpr)->es_argp;
         other = 1;
         }

      /*
       * A frame keeps its caller's frame and argument pointers.
       */
      while (i--) {
         if (fp == NULL)
            fail;
         ap = fp->old_argp;
         fp = fp->old_pfp;
         }
      if (fp == NULL)
         fail;

      save_pfp = pfp;
      save_argp = glbl_argp;
      pfp = fp;
      glbl_argp = ap;
      rv = getvar(s, &result);
      pfp = save_pfp;
      glbl_argp = save_argp;

      if (rv == Failed)
         fail;
      if (other && (rv == LocalName || rv == StaticName))
         Deref(result);
      return result;
      }
end

#else                                   /* COMPILER */
#ifdef MultiProgram
function{0,1} variable(s,c,i,trap_local)
#else                                   /* MultiProgram */
function{0,1} variable(s)
#endif                                  /* MultiProgram */

   if !cnv:C_string(s) then
      runerr(103, s)

#ifdef MultiProgram
   if !def:C_integer(i,0) then
      runerr(101,i)
   if !def:C_integer(trap_local,0) then
      runerr(101,trap_local)
#endif                                  /* MultiProgram */

   abstract {
      return variable
      }

   body {
      register int rv;
#ifdef MultiProgram
      struct progstate *prog, *savedprog=NULL;
      struct pf_marker *tmp_pfp;
      dptr tmp_argp;
#endif                                  /* MultiProgram */
      CURTSTATE_AND_CE();

#ifdef MultiProgram
      /*
       * Produce error if i is negative
       */
      if (i < 0) {
         irunerr(205, i);
         errorfail;
         }

      tmp_pfp = pfp;
      tmp_argp = glbl_argp;
      if (is:null(c)) c = k_current;
      else if (!is:coexpr(c)){
         runerr(118, c);
         }
      else if (BlkLoc(c) != BlkLoc(k_current)) {
         /*
          * Save global variables needed by getvar() and temporarily set them
          * to the "context" where getvar() will work.
          */
         savedprog = curpstate;
         prog = BlkD(c,Coexpr)->program;
         pfp = BlkD(c,Coexpr)->es_pfp;
         glbl_argp = BlkD(c,Coexpr)->es_argp;
         ENTERPSTATE(prog);
         }

      while (i--) {
         if (pfp == NULL) {
            pfp = tmp_pfp;
            glbl_argp = tmp_argp;
            if (savedprog)
               ENTERPSTATE(savedprog);
            fail;
            }
         pfp = pfp->pf_pfp;
         }
      if (pfp)
         glbl_argp = &((dptr)pfp)[-(pfp->pf_nargs) - 1];
      else glbl_argp = NULL;
#endif                                          /* MultiProgram */

      rv = getvar(s, &result);

#ifdef MultiProgram
      if (savedprog)
         ENTERPSTATE(savedprog);
      pfp = tmp_pfp;
      glbl_argp = tmp_argp;

      if ((rv == LocalName) || (rv == StaticName)) {

#ifdef MonitoredTrappedVar
            if (trap_local) {
               result.dword = D_Tvmonitored;
               VarLoc(result) =
                  (dptr) alctvmonitored(&result, BlkD(c,Coexpr)->actv_count);
               }
            else
#endif                                         /* MonitoredTrappedVar */
               if (BlkLoc(c) != BlkLoc(k_current)) {
                  Deref(result);
                  }
            }
#endif                                          /* MultiProgram */

      if (rv != Failed)
         return result;
      else
         fail;
      }
end
#endif                                  /* COMPILER */


"fieldnames(r) - generate the fieldnames of record r"

function{*} fieldnames(r)
   abstract {
      return string
      }
   if !is:record(r) then runerr(107,r)
   body {
      int i, sz = Blk(BlkD(r,Record)->recdesc,Proc)->nfields;
      CURTSTATVAR();
      for(i=0;i<sz;i++)
         suspend Blk(BlkD(r,Record)->recdesc,Proc)->lnames[i];
      fail;
      }
end

"cofail(CE) - transmit a co-expression failure to CE"

function{0,1} cofail(CE)
   abstract {
      return any_value
      }
   if is:null(CE) then
      body {
#ifdef CoExpr
         struct b_coexpr *ce;
         CURTSTATE();
         ce = topact(BlkD(k_current,Coexpr));
         if (ce != NULL) {
            CE.dword = D_Coexpr;
            BlkLoc(CE) = (union block *)ce;
            }
         else runerr(118,CE);
#else                                   /* CoExpr */
        runerr(118, CE);
#endif                                  /* CoExpr */
         }
   else if !is:coexpr(CE) then
      runerr(118,CE)
   body {
#ifdef CoExpr
      struct b_coexpr *ncp = BlkD(CE, Coexpr);
      if (co_chng(ncp, NULL, &result, A_Cofail, 1) == A_Cofail) fail;
      return result;
#else                                   /* CoExpr */
      runerr(118, CE);
#endif                                  /* CoExpr */
      }
end


#ifdef MultiProgram

"localnames(ce,i) - produce the names of local variables"
" in the procedure activation i levels up in ce"
function{*} localnames(ce,i)
   declare {
      tended struct descrip d;
      }
   abstract {
      return string
      }
   if is:null(ce) then inline {
      d = k_current;
      BlkD(k_current, Coexpr)->es_pfp = pfp; /* sync w/ current value */
      }
   else if is:proc(ce) then inline {
      int j, np;
      struct b_proc *cproc = BlkD(ce, Proc);
      np = abs((int)cproc->nparam);
      for(j = 0; j < cproc->ndynam; j++) {
         result = cproc->lnames[j + np];
         suspend result;
         }
      fail;
      }
   else if is:coexpr(ce) then inline {
      d = ce;
      BlkD(k_current, Coexpr)->es_pfp = pfp; /* sync w/ current value */
      }
   else runerr(118, ce)
   if !def:C_integer(i,0) then
      runerr(101,i)
   body {
#if !COMPILER
      int j, np;
      dptr arg;
      struct b_proc *cproc;
      struct pf_marker *thePfp = BlkD(d,Coexpr)->es_pfp;

      if (thePfp == NULL) fail;

      /*
       * Produce error if i is negative
       */
      if (i < 0) {
         irunerr(205, i);
         errorfail;
         }

      while (i--) {
         thePfp = thePfp->pf_pfp;
         if (thePfp == NULL) fail;
         }

      arg = &((dptr)thePfp)[-(thePfp->pf_nargs) - 1];
      cproc = BlkD(arg[0], Proc);
      np = abs((int)cproc->nparam);
      for(j = 0; j < cproc->ndynam; j++) {
         result = cproc->lnames[j + np];
         suspend result;
         }
#endif                                  /* !COMPILER */
      fail;
      }
end



"staticnames(ce,i) - produce the names of static variables"
" in the current procedure activation in ce"

function{*} staticnames(ce,i)
   declare {
      tended struct descrip d;
      struct b_proc *cproc;
      }
   abstract {
      return string
      }
   if is:null(ce) then inline {
      d = k_current;
      BlkD(k_current, Coexpr)->es_pfp = pfp; /* sync w/ current value */
      }
   else if is:proc(ce) then inline {
      int j, absnparam, ndynam;
      cproc = BlkD(ce, Proc);
   we_have_proc:
      ndynam = cproc->ndynam;
      if(ndynam < 0) { /* C function */
         runerr(118,ce);
         }
      absnparam = abs((int)cproc->nparam);
      for(j = 0; j < cproc->nstatic; j++) {
         result = cproc->lnames[j + absnparam + ndynam];
         suspend result;
         }
      fail;
      }
   else if is:coexpr(ce) then inline {
      d = ce;
      BlkD(k_current, Coexpr)->es_pfp = pfp; /* sync w/ current value */
      }
   else runerr(118,ce)
   if !def:C_integer(i,0) then
      runerr(101,i)
   body {
#if !COMPILER
      dptr arg;
      struct pf_marker *thePfp = BlkD(d,Coexpr)->es_pfp;
      if (thePfp == NULL) fail;

      /*
       * Produce error if i is negative
       */
      if (i < 0) {
         irunerr(205, i);
         errorfail;
         }

      while (i--) {
         thePfp = thePfp->pf_pfp;
         if (thePfp == NULL) fail;
         }

      arg = &((dptr)thePfp)[-(thePfp->pf_nargs) - 1];
      cproc = BlkD(arg[0], Proc);
      goto we_have_proc;
#endif                                  /* !COMPILER */
      fail;
      }
end

"paramnames(ce,i) - produce the names of the parameters"
" in the current procedure activation in ce"

function{1,*} paramnames(ce,i)
   declare {
      tended struct descrip d;
      }
   abstract {
      return string
      }
   if is:null(ce) then inline {
      d = k_main;
      BlkD(k_main, Coexpr)->es_pfp = pfp; /* sync w/ current value */
      }
   else if is:proc(ce) then inline {
      int j, np;
      struct b_proc *cproc = BlkD(ce, Proc);
      /*
       * Built-ins (ndynam == -1) store only the procedure name.
       *  Record constructors (ndynam < -1) do have names in lnames.
       */
      if (cproc->ndynam == -1)
         fail;
      np = abs((int)cproc->nparam);
      for(j = 0; j < np; j++) {
         result = cproc->lnames[j];
         suspend result;
         }
      fail;
      }
   else if is:coexpr(ce) then inline {
      d = ce;
      BlkD(k_main, Coexpr)->es_pfp = pfp; /* sync w/ current value */
      }
   else runerr(118,ce)
   if !def:C_integer(i,0) then
      runerr(101,i)
   body {
#if !COMPILER
      int j, np;
      dptr arg;
      struct b_proc *cproc;
      struct pf_marker *thePfp = BlkD(d,Coexpr)->es_pfp;

      if (thePfp == NULL) fail;

      /*
       * Produce error if i is negative
       */
      if (i < 0) {
         irunerr(205, i);
         errorfail;
         }

      while (i--) {
         thePfp = thePfp->pf_pfp;
         if (thePfp == NULL) fail;
         }

      arg = &((dptr)thePfp)[-(thePfp->pf_nargs) - 1];
      cproc = BlkD(arg[0], Proc);
      if (cproc->ndynam == -1)   /* built-in: no parameter names */
         fail;
      np = abs((int)cproc->nparam);
      for(j = 0; j < np; j++) {
         result = cproc->lnames[j];
         suspend result;
         }
#endif                                  /* !COMPILER */
      fail;
      }
end


"load(s,arglist,input,output,error,blocksize,stringsize,stacksize) - load"
" a program corresponding to string s as a co-expression."

function{1} load(s,arglist,infile,outfile,errfile,
                 blocksize, stringsize, stacksize)
   declare {
      tended char *loadstring;
      C_integer _bs_, _ss_, _stk_;
      }
   if !cnv:C_string(s,loadstring) then
      runerr(103,s)
   if !def:C_integer(blocksize,abrsize,_bs_) then
      runerr(101,blocksize)
   if !def:C_integer(stringsize,ssize,_ss_) then
      runerr(101,stringsize)
   if !def:C_integer(stacksize,mstksize,_stk_) then
      runerr(101,stacksize)
   abstract {
      return coexpr
      }
   body {
      word *stack_tmp;
      struct progstate *pstate;
      register struct b_coexpr *sblkp;
      struct ef_marker *newefp;
      register word *savedsp;
      struct b_proc;

      /*
       * Fragments of pseudo-icode to get loaded programs started,
       * and to handle termination.
       */
      static word pstart[7];
      static word *lterm = NULL;

      inst tipc;

      /*
       * arglist must be a list
       */
      if (!is:null(arglist) && !is:list(arglist))
         runerr(108,arglist);

      /*
       * input, output, and error must be files
       */
      if (!is:null(infile) && !is:file(infile))
         runerr(105,infile);
      if (!is:null(outfile) && !is:file(outfile))
         runerr(105,outfile);
      if (!is:null(errfile) && !is:file(errfile))
         runerr(105,errfile);

      /*
       * As with the regions of a thread, a size that is too small is
       *  raised to the least one.
       */
      if (_stk_ < (word)(MinMStackSize * WordSize))
         _stk_ = MinMStackSize * WordSize;

      /*
       * The icode is read through buffers that all threads share.
       */
      MUTEX_LOCKID_CONTROLLED(MTX_LOAD);

      if (lterm == NULL) {
         tipc.opnd = pstart;
         *tipc.op++ = Op_Noop;          /* aligns Invokes operand */
         *tipc.op++ = Op_Invoke;
         *tipc.opnd++ = 1;
         *tipc.op++ = Op_Coret;
         *tipc.op++ = Op_Efail;

         lterm = (word *)(tipc.op);

         *tipc.op++ = Op_Cofail;
         *tipc.op++ = Op_Agoto;
         *tipc.opnd = (word)lterm;
         }

      /*
       * There must be no collection once the new program refers to any
       *  value, as it is not on stklist until it is complete.  Make room
       *  for the list of arguments that is made below.
       */
      if (!reserve(Blocks, (word)(sizeof(struct b_list) +
                                  sizeof(struct b_lelem) +
                                  MinListSlots * sizeof(struct descrip)))) {
         MUTEX_UNLOCKID(MTX_LOAD);
         runerr(0);
         }

      stack_tmp = (word *)(sblkp = loadicode(loadstring, _bs_, _ss_, _stk_));
      if(!stack_tmp) {
         MUTEX_UNLOCKID(MTX_LOAD);
         fail;
         }

      /*
       * loadicode() may have moved the files and the name.
       */
      pstate = sblkp->program;
      MakeStr(loadstring, strlen(loadstring), &pstate->Kywd_prog);
      pstate->K_input = is:null(infile) ? curpstate->K_input :
         BlkLoc(infile)->File;
      pstate->K_output = is:null(outfile) ? curpstate->K_output :
         BlkLoc(outfile)->File;
      pstate->K_errout = is:null(errfile) ? curpstate->K_errout :
         BlkLoc(errfile)->File;
      pstate->parent = curpstate;
      pstate->parentdesc = k_main;

      newprogram(pstate);

      savedsp = sp;
      sp = stack_tmp + Wsizeof(struct b_coexpr)  + Wsizeof(struct progstate)
         + pstate->hsize/WordSize;
      if (pstate->hsize % WordSize) sp++;

#ifdef UpStack
      sblkp->cstate[0] =
         ((word)((char *)sblkp + (_stk_ - (sizeof(*sblkp)+sizeof(struct progstate)+
            pstate->hsize))/2)
            &~((word)WordSize*StackAlign-1));
#else                                   /* UpStack */
      sblkp->cstate[0] =
        ((word)((char *)sblkp + _stk_ - WordSize + sizeof(struct progstate) +
           pstate->hsize)
           &~((word)WordSize*StackAlign-1));
#endif                                  /* UpStack */

      sblkp->es_argp = NULL;
      sblkp->es_gfp = NULL;
      pstate->Mainhead->freshblk = nulldesc;/* &main has no refresh block. */
                                        /*  This really is a bug. */

      /*
       * Set up expression frame marker to contain execution of the
       *  main procedure.  If failure occurs in this context, control
       *  is transferred to lterm, the address of an ...
       */
      newefp = (struct ef_marker *)(sp+1);
#if IntBits != WordBits
      newefp->ef_failure.op = (int *)lterm;
#else                                   /* IntBits != WordBits */
      newefp->ef_failure.op = lterm;
#endif                                  /* IntBits != WordBits */

      newefp->ef_gfp = 0;
      newefp->ef_efp = 0;
      newefp->ef_ilevel = ilevel/*1*/;
      sp += Wsizeof(*newefp) - 1;
      sblkp->es_efp = newefp;

      /*
       * The first global variable holds the value of "main".  If it
       *  is not of type procedure, this is noted as run-time error 117.
       *  Otherwise, this value is pushed on the stack.
       */
      if (pstate->Globals[0].dword != D_Proc)
         fatalerr(117, NULL);

      PushDesc(pstate->Globals[0]);

      /*
       * Create a list from arguments using Ollist and push a descriptor
       * onto new stack.  Then create procedure frame on new stack.  Push
       * two new null descriptors, and set sblkp->es_sp when all finished.
       */
      if (!is:null(arglist)) {
         PushDesc(arglist);
         pstate->tstate->Glbl_argp = (dptr)(sp - 1);
         }
      else {
         PushNull;
         pstate->tstate->Glbl_argp = (dptr)(sp - 1);
         {
         dptr tmpargp = (dptr) (sp - 1);
         Ollist(0, tmpargp);
         sp = (word *)tmpargp + 1;
         }
         }
      sblkp->es_sp = (word *)sp;
      sblkp->es_ipc.opnd = pstart;

      /*
       * It is complete, so the collector can have it.
       */
      MUTEX_LOCKID(MTX_STKLIST);
      sblkp->nextstk = stklist;
      stklist = sblkp;
      MUTEX_UNLOCKID(MTX_STKLIST);
      MUTEX_UNLOCKID(MTX_LOAD);

      result.dword = D_Coexpr;
      BlkLoc(result) = (union block *)sblkp;
      sp = savedsp;
      return result;
      }
end


"parent(ce) - given a ce, return &main for that ce's parent"

function{1} parent(ce)
   if is:null(ce) then inline {
#if !ConcurrentCOMPILER
      CURTSTATE();
#endif                                     /* ConcurrentCOMPILER */
      ce = k_current;
      }
   else if !is:coexpr(ce) then runerr(118,ce)
   abstract {
      return coexpr
      }
   body {
      if (BlkD(ce,Coexpr)->program->parent == NULL) fail;

      result.dword = D_Coexpr;
      BlkLoc(result) =
        (union block *)(BlkD(ce,Coexpr)->program->parent->Mainhead);
      return result;
      }
end

#ifdef MultiProgram

"eventmask(ce,cs) - given a ce, get or set that program's event mask"

function{1} eventmask(ce,cs,vmask)
   if !is:coexpr(ce) then runerr(118,ce)
   if is:null(cs) && is:null(vmask) then {
      abstract {
         return cset++null
         }
      inline {
         return BlkD(ce,Coexpr)->program->eventmask;
         }
      }
   else if !cnv:cset(cs) then runerr(104,cs)
   else {
      abstract {
         return cset
         }
      body {
         struct progstate *p = BlkD(ce,Coexpr)->program;
         if (BlkLoc(cs) != BlkLoc(p->eventmask)) {
            p->eventmask = cs;
            assign_event_functions(p, cs);
            }

         if (!is:null(vmask)) {
            if (!is:table(vmask)) runerr(124,vmask);
            BlkD(ce,Coexpr)->program->valuemask = vmask;
            }
         return cs;
         }
      }
end
#endif                                  /* MultiProgram */



"globalnames(ce) - produce the names of identifiers global to ce"

function{*} globalnames(ce)
#ifdef MultiProgram
   declare {
      struct progstate *ps;
      }
#endif                                  /* MultiProgram */
   abstract {
      return string
      }
#ifdef MultiProgram
   if is:null(ce) then inline { ps = curpstate; }
   else if is:coexpr(ce) then
      inline { ps = BlkD(ce,Coexpr)->program; }
   else runerr(118,ce)
#else                                   /* MultiProgram */
   if not (is:null(ce) || is:coexpr(ce)) runerr(118, ce)
#endif                                  /* MultiProgram */
   body {
      struct descrip *dp;
      CURTSTATVAR();
#ifdef MultiProgram
      for (dp = ps->Gnames; dp != ps->Egnames; dp++) {
#else                                   /* MultiProgram */
      for (dp = gnames; dp != egnames; dp++) {
#endif                                  /* MultiProgram */
         suspend *dp;
         }
      fail;
      }
end


/*
 * A procedure p may now be used as an alternative to co-expression
 * for second argument. Only works for "line" and "file", to report
 * that procedure's source location.
 */

"keyword(kname,ce,i) - produce a keyword in ce's thread"
function{*} keyword(keyname,ce,i)
   declare {
      tended struct descrip d;
      tended char *kyname;
      }
   abstract {
      return any_value
      }
   if !cnv:C_string(keyname,kyname) then runerr(103,keyname)
   if is:null(ce) then inline {
      d = k_current;
      }
   else if is:coexpr(ce) then
      inline { d = ce; }
   else if is:proc(ce) then inline {
      struct progstate *ptmp;
      struct b_proc *proc = BlkD(ce,Proc);
      word *w;
      if (proc->ndynam < 0) fail; /* no keyword() on built-in funcs */
      w = (word *)proc->entryp.icode;

      /* set prog to ce's program. */
      /* try &eventsource if available, then &current, then search */
      if (!is:null(curpstate->eventsource) &&
          (ptmp = BlkD(curpstate->eventsource,Coexpr)->program) &&
          InRange(ptmp->Code, w, ptmp->Ecode)) {
             d = curpstate->eventsource;
             }
      else if (InRange(curpstate->Code, w, curpstate->Ecode)) {
             d = k_current;
             }
      else { /* search for program in which (procedure) ce is located */
         struct progstate *p;
         d = nulldesc;
         for (p = &rootpstate; p != NULL; p = p->next) {
            if (InRange(p->Code, w, p->Ecode)) {
               d.dword = D_Coexpr;
               d.vword.bptr = (union block *)p->Mainhead;
               break;
               }
            }
         if (is:null(d)) runerr(118, ce);
         }
      }
   else runerr(118, ce)
   inline {
   BlkD(k_current, Coexpr)->es_pfp = pfp; /* sync w/ current value */
   BlkLoc(k_current)->Coexpr.es_ipc = ipc;
   }
   if !def:C_integer(i,0) then
      runerr(101,i)
   body {
      struct progstate *p = BlkD(d,Coexpr)->program;
      char *kname = kyname;
#if 0
      int k;

/*
 * Unfinished: change keyword()'s gigantic chain of if (strcmp())... into
 * a switch statement that uses the stringint mechanism. Status: about
 * ready to go, need #define's for keyword int's in switch statement?
 */
static stringint siKeywords[] = {
   {0, 67},
#define KDef(p,n) {Lit(p), n},
#include "../icont/keyword.h"
#include "../h/kdefs.h"
   };
#endif

#ifdef Concurrent
      struct threadstate *tstate;
      if (BlkD(d,Coexpr)->tstate)
         tstate = BlkD(d,Coexpr)->tstate;
      else
         tstate = p->tstate;

#else                                   /* Concurrent */
      struct threadstate *tstate = p->tstate;
#endif                                  /* Concurrent */

      if (kname[0] == '&') kname++;

#if 0
      k = si_s2i(siKeywords, kname);

      /* It will be plug-and-chug to move to this implementation. */
      switch(k) {
      case K_ALLOCATED:
         fprintf(stderr, "keyword called on &allocated\n");
         fflush(stderr);
         break;
      /* ... */
      case K_LINE:
         fprintf(stderr, "keyword called on &line\n");
         fflush(stderr);
         break;
      /* ... */
      default:
         fprintf(stderr, "keyword called on ??\n");
         fflush(stderr);
         }
#endif

      if (strcmp(kname,"allocated") == 0) {
#ifdef Concurrent
        int tot, strtot, blktot;
#if ConcurrentCOMPILER
        int mtxstr = mutexid_stringtotal;
        int mtxblk = mutexid_blocktotal;
#else                                    /* ConcurrentCOMPILER */
        int mtxstr = p->mutexid_stringtotal;
        int mtxblk = p->mutexid_blocktotal;
#endif                                    /* ConcurrentCOMPILER */

        MUTEX_LOCKID(mtxstr);
        MUTEX_LOCKID(mtxblk);
        strtot = p->stringtotal;
        blktot = p->blocktotal;
        tot =  stattotal + strtot + blktot;
        MUTEX_UNLOCKID(mtxblk);
        MUTEX_UNLOCKID(mtxstr);
        suspend C_integer tot;
        suspend C_integer stattotal;
        suspend C_integer strtot;
        return C_integer blktot;
#else                   /* Concurrent */
        suspend C_integer stattotal + p->stringtotal + p->blocktotal;
        suspend C_integer stattotal;
        suspend C_integer p->stringtotal;
        return  C_integer p->blocktotal;
#endif                  /* Concurrent */
      }
      else if (strcmp(kname,"tallocated") == 0) {
#ifdef Concurrent
         /*
          * Preliminary version just reports space used in current regions.
          */
         suspend C_integer (tstate->Curstring->free - tstate->Curstring->base) +
            (tstate->Curblock->free - tstate->Curblock->base);
         suspend C_integer (tstate->Curstring->free - tstate->Curstring->base);
         suspend C_integer (tstate->Curblock->free - tstate->Curblock->base);
#endif                                  /* Concurrent */
         fail;
         }
      else if (strcmp(kname,"collections") == 0) {
         suspend C_integer p->colltot;
         suspend C_integer p->collstat;
         suspend C_integer p->collstr;
         return  C_integer p->collblk;
         }
      else if (strcmp(kname,"column") == 0) {
         struct progstate *savedp = curpstate;
         int col;
         ENTERPSTATE(p);
         col = findcol(BlkD(d,Coexpr)->es_ipc.opnd);
         if (col == 0){ /* fixing returned column zero */
            col = findcol(BlkD(d,Coexpr)->es_oldipc.opnd);
            }
         ENTERPSTATE(savedp);
         return C_integer col;
         }
      else if (strcmp(kname,"current") == 0) {
         return tstate->K_current;
         }
      else if (strcmp(kname,"error") == 0) {
         return kywdint(&(p->Kywd_err));
         }
      else if (strcmp(kname,"errornumber") == 0) {
         return C_integer tstate->K_errornumber;
         }
      else if (strcmp(kname,"errortext") == 0) {
         return tstate->K_errortext;
         }
      else if (strcmp(kname,"errorvalue") == 0) {
         return tstate->K_errorvalue;
         }
#ifdef PatternType
      else if (strcmp(kname,"patindex") == 0) {
         return C_integer tstate->K_patindex;
         }
#endif                                  /* PatternType */
      else if (strcmp(kname,"errout") == 0) {
         return file(&(p->K_errout));
         }
      else if (strcmp(kname,"eventcode") == 0) {
         return kywdevent(&(p->eventcode));
         }
      else if (strcmp(kname,"eventcount") == 0) {
         return kywdevent(&(p->eventcount));
         }
      else if (strcmp(kname,"eventsource") == 0) {
         return kywdevent(&(p->eventsource));
         }
      else if (strcmp(kname,"eventvalue") == 0) {
         return kywdevent(&(p->eventval));
         }
      else if (strcmp(kname,"file") == 0) {
         struct progstate *savedp = curpstate;
         struct descrip s;
         word * ipc_opnd;
         char *fname;
         if (is:proc(ce)) {
            struct b_proc *proc = BlkD(ce,Proc);
            StrLoc(s) = findfile_p((word *)proc->entryp.icode, p);
            if (!strcmp(StrLoc(s), "?")) {
               fail;
               }
            else {
               SetStrLen(s, strlen(StrLoc(s)));
               return s;
               }
            }
         else /* remaining cases are keyword("file",ce,...) */
         if (i > 0){
            ipc_opnd = findoldipc(BlkD(d,Coexpr),i);
            ENTERPSTATE(p);
            fname = findfile(ipc_opnd);
            MakeStr(fname, strlen(fname), &s);
            }
         else{
            ENTERPSTATE(p);
            fname = findfile(BlkD(d,Coexpr)->es_ipc.opnd);
            MakeStr(fname, strlen(fname), &s);
            }
         ENTERPSTATE(savedp);
         if (!strcmp(StrLoc(s),"?")) fail;
         return s;
         }
      else if (strcmp(kname,"input") == 0) {
         return file(&(p->K_input));
         }
      else if (strcmp(kname,"level") == 0) {
         return C_integer tstate->K_level;
         }
      else if (strcmp(kname,"line") == 0) {
         struct progstate *savedp = curpstate;
         int ln;
         word * ipc_opnd;
         if (is:proc(ce)) {
            struct b_proc *proc = BlkD(ce,Proc);
            int i;
            i = findline_p((word *)proc->entryp.icode, p);
            if (i == 0) {
               fail;
               }
            else {
               return C_integer i;
               }
            }
         else /* remaining cases are keyword("line",ce,...) */
         if (i > 0){
            ipc_opnd = findoldipc(BlkD(d,Coexpr),i);
            ENTERPSTATE(p);
            ln = findline(ipc_opnd);
            }
         else{
            ENTERPSTATE(p);
            ln = findline(BlkD(d,Coexpr)->es_ipc.opnd);
            if (ln == 0){ /* fixing returned line zero */
               ln = findline(BlkD(d,Coexpr)->es_oldipc.opnd);
               }
            }
         ENTERPSTATE(savedp);
         return C_integer ln;
         }
      else if (strcmp(kname,"syntax") == 0) {
         struct progstate *savedp = curpstate;
         int syn;
         ENTERPSTATE(p);
         syn = findsyntax(BlkD(d,Coexpr)->es_ipc.opnd);
         ENTERPSTATE(savedp);
         return C_integer syn;
         }
      else if (strcmp(kname,"main") == 0) {
         return p->K_main;
         }
      else if (strcmp(kname,"output") == 0) {
         return file(&(p->K_output));
         }
      else if (strcmp(kname,"pos") == 0) {
         return kywdpos(&(tstate->Kywd_pos));
         }
      else if (strcmp(kname,"progname") == 0) {
         return kywdstr(&(p->Kywd_prog));
         }
      else if (strcmp(kname,"random") == 0) {
         return kywdint(&(tstate->Kywd_ran));
         }
      else if (strcmp(kname,"regions") == 0) {
         word allRegions = 0;
         struct region *rp;

         suspend C_integer 0;
         for (rp = p->stringregion; rp; rp = rp->next)
            allRegions += rp->size;
         for (rp = p->stringregion->prev; rp; rp = rp->prev)
            allRegions += rp->size;
         suspend C_integer allRegions;

         allRegions = 0;
         for (rp = p->blockregion; rp; rp = rp->next)
            allRegions += rp->size;
         for (rp = p->blockregion->prev; rp; rp = rp->prev)
            allRegions += rp->size;
         return C_integer allRegions;
         }
      else if (strcmp(kname,"source") == 0) {
#ifdef CoExpr
         return coexpr(topact(
                           BlkD(tstate->K_current,Coexpr)));
#else                                   /* CoExpr */
        fail;
#endif                                  /* CoExpr */
/*
         if (BlkLoc(d)->coexpr.es_actstk)
            return coexpr(topact((struct b_coexpr *)BlkLoc(d)));
         else return BlkLoc(d)->coexpr.program->parent->K_main;
*/
         }
      else if (strcmp(kname,"storage") == 0) {
         word allRegions = 0;
         struct region *rp;
         suspend C_integer 0;
         for (rp = p->stringregion; rp; rp = rp->next)
            allRegions += DiffPtrs(rp->free,rp->base);
         for (rp = p->stringregion->prev; rp; rp = rp->prev)
            allRegions += DiffPtrs(rp->free,rp->base);
         suspend C_integer allRegions;

         allRegions = 0;
         for (rp = p->blockregion; rp; rp = rp->next)
            allRegions += DiffPtrs(rp->free,rp->base);
         for (rp = p->blockregion->prev; rp; rp = rp->prev)
            allRegions += DiffPtrs(rp->free,rp->base);
         return C_integer allRegions;
         }
      else if (strcmp(kname,"subject") == 0) {
         return kywdsubj(&(tstate->ksub));
         }
      else if (strcmp(kname,"time") == 0) {
         /*
          * &time in this program = total time - time spent in other programs
          */
         if (p != curpstate)
            return C_integer p->Kywd_time_out - p->Kywd_time_elsewhere;
         else
            return C_integer millisec() - p->Kywd_time_elsewhere;
         }
      else if (strcmp(kname,"trace") == 0) {
         return kywdint(&(p->Kywd_trc));
         }
#ifdef Graphics
      else if (strcmp(kname,"window") == 0) {
         return kywdwin(&(p->Kywd_xwin[XKey_Window]));
         }
      else if (strcmp(kname,"col") == 0) {
         return kywdint(&(p->AmperCol));
         }
      else if (strcmp(kname,"row") == 0) {
         return kywdint(&(p->AmperRow));
         }
      else if (strcmp(kname,"x") == 0) {
         return kywdint(&(p->AmperX));
         }
      else if (strcmp(kname,"y") == 0) {
         return kywdint(&(p->AmperY));
         }
      else if (strcmp(kname,"interval") == 0) {
         return kywdint(&(p->AmperInterval));
         }
      else if (strcmp(kname,"control") == 0) {
         if (p->Xmod_Control)
            return nulldesc;
         else
             fail;
         }
      else if (strcmp(kname,"shift") == 0) {
         if (p->Xmod_Shift)
            return nulldesc;
         else
             fail;
         }
      else if (strcmp(kname,"meta") == 0) {
         if (p->Xmod_Meta)
            return nulldesc;
         else
             fail;
         }
#endif                                  /* Graphics */
      runerr(205, keyname);
      }
end

"structure(x) -- generate all structures allocated in program x"
function {*} structure(x)

   if !is:coexpr(x) then
       runerr(118, x)

   abstract {
      return list ++ set ++ table ++ record
      }

   body {
      tended char *bp;
      char *free;
      tended struct descrip descr;
      word type;
      struct region *theregion, *rp;

#ifdef MultiProgram
      theregion = BlkD(x,Coexpr)->program->blockregion;
#else
      theregion = curblock;
#endif
      for(rp = theregion; rp; rp = rp->next) {
         bp = rp->base;
         free = rp->free;
         while (bp < free) {
            type = BlkType(bp);
            switch (type) {
            case T_List:
            case T_Set:
            case T_Table:
            case T_Record: {
               BlkLoc(descr) = (union block *)bp;
               descr.dword = type | F_Ptr | D_Typecode;
               suspend descr;
               }
               }
            bp += BlkSize(bp);
            }
         }
      for(rp = theregion->prev; rp; rp = rp->prev) {
         bp = rp->base;
         free = rp->free;
         while (bp < free) {
            type = BlkType(bp);
            switch (type) {
            case T_List:
            case T_Set:
            case T_Table:
            case T_Record: {
               BlkLoc(descr) = (union block *)bp;
               descr.dword = type | F_Ptr | D_Typecode;
               suspend descr;
               }
               }
            bp += BlkSize(bp);
            }
         }
      fail;
      }
end


#endif                                  /* MultiProgram */

#if COMPILER
/*
 * frame_proc - the procedure of the activation i levels up in co-expression
 *  ce (the current one if ce is NULL), or NULL if there is none.  Compiled
 *  frames name their procedure only in a program compiled with -fd.
 */
struct b_proc *frame_proc(dptr ce, word i)
   {
   struct p_frame *fp;
   CURTSTATE_AND_CE();

   if (!debug_info)
      return NULL;
   if (ce == NULL || BlkLoc(*ce) == BlkLoc(k_current))
      fp = pfp;
   else
      fp = BlkD(*ce,Coexpr)->es_pfp;
   while (fp != NULL && i-- > 0)
      fp = fp->old_pfp;
   if (fp == NULL)
      return NULL;
   return PFDebug(*fp)->proc;
   }

"globalnames(ce) - produce the names of identifiers global to ce"

function{*} globalnames(ce)
   if !is:null(ce) then
      if !is:coexpr(ce) then runerr(118, ce)
   abstract {
      return string
      }
   body {
      int j;

      /*
       * The globals display() shows come first; the rest are there
       *  only for string invocation.
       */
      for (j = 0; j < n_dispglobals; j++)
         suspend gnames[j];
      fail;
      }
end

"localnames(ce,i) - produce the names of local variables"
" in the procedure activation i levels up in ce"

function{*} localnames(ce,i)
   if is:proc(ce) then {
      abstract {
         return string
         }
      inline {
         int j, np;
         struct b_proc *cproc = BlkD(ce, Proc);
         np = abs((int)cproc->nparam);
         for (j = 0; j < cproc->ndynam; j++)
            suspend cproc->lnames[j + np];
         fail;
         }
      }
   else {
      if !is:null(ce) then
         if !is:coexpr(ce) then runerr(118, ce)
      if !def:C_integer(i,0) then
         runerr(101, i)
      abstract {
         return string
         }
      body {
         int j, np;
         struct b_proc *cproc;

         if (i < 0) {
            irunerr(205, i);
            errorfail;
            }
         if ((cproc = frame_proc(is:null(ce) ? NULL : &ce, i)) == NULL)
            fail;
         np = abs((int)cproc->nparam);
         for (j = 0; j < cproc->ndynam; j++)
            suspend cproc->lnames[j + np];
         fail;
         }
      }
end

"staticnames(ce,i) - produce the names of static variables"
" in the procedure activation i levels up in ce"

function{*} staticnames(ce,i)
   if is:proc(ce) then {
      abstract {
         return string
         }
      inline {
         int j, np;
         struct b_proc *cproc = BlkD(ce, Proc);
         if (cproc->ndynam < 0)   /* C function */
            runerr(118, ce);
         np = abs((int)cproc->nparam);
         for (j = 0; j < cproc->nstatic; j++)
            suspend cproc->lnames[j + np + cproc->ndynam];
         fail;
         }
      }
   else {
      if !is:null(ce) then
         if !is:coexpr(ce) then runerr(118, ce)
      if !def:C_integer(i,0) then
         runerr(101, i)
      abstract {
         return string
         }
      body {
         int j, np;
         struct b_proc *cproc;

         if (i < 0) {
            irunerr(205, i);
            errorfail;
            }
         if ((cproc = frame_proc(is:null(ce) ? NULL : &ce, i)) == NULL)
            fail;
         np = abs((int)cproc->nparam);
         for (j = 0; j < cproc->nstatic; j++)
            suspend cproc->lnames[j + np + cproc->ndynam];
         fail;
         }
      }
end

"paramnames(ce,i) - produce the names of the parameters"
" in the procedure activation i levels up in ce"

function{*} paramnames(ce,i)
   if is:proc(ce) then {
      abstract {
         return string
         }
      inline {
         int j, np;
         struct b_proc *cproc = BlkD(ce, Proc);
         /*
          * Built-ins (ndynam == -1) store only the procedure name.
          *  Record constructors (ndynam < -1) do have names in lnames.
          */
         if (cproc->ndynam == -1)
            fail;
         np = abs((int)cproc->nparam);
         for (j = 0; j < np; j++)
            suspend cproc->lnames[j];
         fail;
         }
      }
   else {
      if !is:null(ce) then
         if !is:coexpr(ce) then runerr(118, ce)
      if !def:C_integer(i,0) then
         runerr(101, i)
      abstract {
         return string
         }
      body {
         int j, np;
         struct b_proc *cproc;

         if (i < 0) {
            irunerr(205, i);
            errorfail;
            }
         if ((cproc = frame_proc(is:null(ce) ? NULL : &ce, i)) == NULL)
            fail;
         if (cproc->ndynam == -1)   /* built-in: no parameter names */
            fail;
         np = abs((int)cproc->nparam);
         for (j = 0; j < np; j++)
            suspend cproc->lnames[j];
         fail;
         }
      }
end
#endif                                  /* COMPILER */

#if ConcurrentCOMPILER
"keyword(kname,ce,i) - produce a keyword of ce's thread (compiler subset)"
function{*} keyword(keyname,ce,i)
   declare {
      tended char *kyname;
      }
   abstract {
      return any_value
      }
   if !cnv:C_string(keyname,kyname) then runerr(103,keyname)
   if !is:null(ce) then
      if !is:coexpr(ce) then runerr(118, ce)
   if !def:C_integer(i,0) then
      runerr(101,i)
   body {
      struct threadstate *tstate;
      char *kname = kyname;
      CURTSTATE();

      tstate = curtstate;
      if (!is:null(ce) && BlkD(ce,Coexpr)->tstate)
         tstate = BlkD(ce,Coexpr)->tstate;
      if (kname[0] == '&') kname++;

      if (strcmp(kname,"tallocated") == 0) {
         /*
          * The space used in the thread's current regions, as the
          *  interpreter reports it.
          */
         suspend C_integer (tstate->Curstring->free - tstate->Curstring->base) +
            (tstate->Curblock->free - tstate->Curblock->base);
         suspend C_integer (tstate->Curstring->free - tstate->Curstring->base);
         suspend C_integer (tstate->Curblock->free - tstate->Curblock->base);
         fail;
         }
      else if (strcmp(kname,"current") == 0) {
         if (is:null(ce))
            return k_current;
         return ce;
         }
      runerr(205, keyname);
      }
end
#endif                                  /* ConcurrentCOMPILER */

#ifdef Concurrent

/*
 * These symbols should match those in uni/lib/threadh.icn
 */

#define OFF             0
#define ON              1

#define INBOX           1000
#define OUTBOX          1001
#define INBOX_SIZE      1002
#define OUTBOX_SIZE     1003
#define INBOX_LIMIT     1004
#define OUTBOX_LIMIT    1005
#define INBOX_CV_FULL   1006
#define INBOX_CV_EMPTY  1007
#define OUTBOX_CV_FULL  1008
#define OUTBOX_CV_EMPTY 1009

#define CHANNEL_SIZE    1010
#define CHANNEL_LIMIT   1011

#define MUTEX           1050
#define CV              1051
#define CV_FULL         1052
#define CV_EMPTY        1053


#define GETCVMUTEXID(x,y){ \
   if (x>-2 || -x-1>ncondvars) { irunerr(180, x); errorfail; } \
   y = condvarsmtxs[-x-2];}

#define GETMUTEXID(x,y) { \
   if (x<0) GETCVMUTEXID(x,y) \
   else y = x-1; \
   if (y<NUM_STATIC_MUTEXES || y>=nmutexes) { irunerr(180, x); errorfail; }}


word get_mutex( pthread_mutexattr_t *mattr){
word n;
   MUTEX_LOCKID_CONTROLLED(MTX_MUTEXES);
   if(nmutexes==maxmutexes){
      word c = maxmutexes >> MutexChunkBits;

      /*
       * Add a chunk; the ones in use stay where they are.  Suspending the
       * threads and realloc'ing one array does not cover a thread that
       * has counted out and is still evaluating MUTEXID(id); realloc
       * would free the array under it.
       */
      if (c == MutexChunks)
         syserr("get_mutex(): too many mutexes!");
      mutexes[c] = malloc(MutexChunkSize * sizeof(pthread_mutex_t *));
      if (mutexes[c] == NULL)
         syserr("get_mutex(): out of memory for mutexes!");
      maxmutexes += MutexChunkSize;
      }
   MUTEX_INITID(nmutexes, mattr);
   n = nmutexes++;
   MUTEX_UNLOCKID(MTX_MUTEXES);
   return n;
}

 /*
  *   create a new cv, reuse the mutex mtx if it is supplied (non-negative)
  */
word get_cv(word mtx){
   word n;
   MUTEX_LOCKID_CONTROLLED(MTX_CONDVARS);
   if(ncondvars==maxcondvars){
      SUSPEND_THREADS();
      maxcondvars = maxcondvars * 2;
      condvars=realloc(condvars, maxcondvars * sizeof(pthread_cond_t *));
      condvarsmtxs=realloc(condvarsmtxs, maxcondvars * WordSize);
      if (condvars==NULL || condvarsmtxs==NULL)
             syserr("get_cv(): out of memory for condition variables!");
      RESUME_THREADS();
      }

   condvars[ncondvars] = malloc(sizeof(pthread_cond_t));
   if (condvars[ncondvars] == NULL)
      syserr("get_cv(): out of memory for condition variables!");
   CV_INIT(condvars[ncondvars], "get_cv()");
   if(mtx<0)
      condvarsmtxs[ncondvars]=get_mutex(&rmtx_attr);
   else
      condvarsmtxs[ncondvars]=mtx;

   n = ncondvars++;
   MUTEX_UNLOCKID(MTX_CONDVARS);
   return n;
}

"condvar(mtx) - create and initialize a condition variable. Reuse the mutex mtx if it is supplied"

function{1} condvar(x)
   if is:list(x) then{
      abstract { return list }
      inline{
         tended struct b_list *hp = BlkD(x, List);
         TURN_ON_CONCURRENT();
         CV_INITBLK(hp);
         return x;
         }
      }
   else if def:C_integer(x,-1) then{
      abstract { return integer }
      inline {
                TURN_ON_CONCURRENT();
                if (x>0)
                 return C_integer -2 - get_cv(x-1);
               else
                 return C_integer -2 - get_cv(x);
             }
      }
   else runerr(180,x)

end

"signal(x, y) - signal the condition variable x y times. Default y is 1, y=0 means broadcast"

function{0,1} signal(x, y)
   declare { C_integer Y=0;}
   if is:coexpr(x) then {
      abstract { return coexpr }
      body {
         /*
          * Transmit whatever is needed to wake it up.
          */
#ifdef PthreadCoswitch
         /*
          * Only a running thread can be woken.  A finished thread keeps
          * its semaphore until it is collected, and x holds it, so a
          * thread that exits after this test is posted to harmlessly.
          */
         if (BlkD(x, Coexpr)->alive <= 0 || BlkD(x, Coexpr)->semp == NULL)
            fail;

         sem_post(BlkD(x, Coexpr)->semp);

         return x;
#else
         fail;
#endif                                  /* PthreadCoswitch */
         }
      }
   else {
   if !cnv:C_integer(x) then
      runerr(181, x)
   if is:null(y) then
      inline { Y = 1; }
   else if !cnv:C_integer(y, Y) then
      runerr(101, y)
   abstract { return integer }
   body {
      int rv;
      word i, x1 = -x-2;
       if (x1<0 || x1>=ncondvars) {
         irunerr(181, x);
         errorfail;
         }
      if (Y == 0) {
         if ((rv=pthread_cond_broadcast(condvars[x1])) != 0) {
            }
         }
      else
      for (i=0; i < Y; i++)
      if ((rv=pthread_cond_signal(condvars[x1])) != 0){
         char cvwf[64];
         sprintf(cvwf, "condition variable wait failure %d\n", rv);
         syserr(cvwf);
         exit(-1);
         }
      return C_integer 1;
      }
   }
end


"mutex(x, y) - create and initialize a mutex. To be extended later to allow for naming mutexes."

function{1} mutex(x, y)
   type_case x of {
     null:{
       abstract { return integer }
       inline {
         if (!is:null(y))
            runerr(180, x);
         TURN_ON_CONCURRENT();
         return C_integer get_mutex(&rmtx_attr)+1;
         }
        }
     set:
     table:
     record:
     list:{
        abstract { return type(x) }
        type_case y of {
           null:{
              inline {
                 if ((BlkMask(x))->shared)
                    runerr(184, x);
                 TURN_ON_CONCURRENT();
                 MUTEX_INITBLK(BlkMask(x));
                 return x;
                 }
              }
           integer: {
              if !cnv:C_integer(y) then runerr(180, y);
              inline {
                 word y1;
                 TURN_ON_CONCURRENT();
                 GETMUTEXID(y, y1);

                 if ((BlkMask(x))->shared)
                    runerr(184, x);

                 MUTEX_INITBLKID(BlkMask(x), y1);
                 return x;
                 }
              }
           file:{
              inline {
                 if ((BlkMask(x))->shared)
                    runerr(184, x);
                 TURN_ON_CONCURRENT();
                 MUTEX_INITBLKID(BlkMask(x), BlkD(y, File)->mutexid);
                 return x;
                 }
              }
           set:
           table:
           record:
           list:{
              inline {
                 struct b_mask *bp = BlkMask(y);
                 TURN_ON_CONCURRENT();
                 if (!bp->shared)
                    MUTEX_INITBLK(bp);

                 if ((BlkMask(x))->shared)
                    runerr(184, x);

                 MUTEX_INITBLKID(BlkMask(x), bp->mutexid);
                 return x;
                 }
              }
           default:
               runerr(122, x)
           }
         }
     default:
         runerr(122, x)
     }
end

/*
 * Android's C library blocks in pthread_cond_wait() when the calling thread
 * does not hold the mutex, where other C libraries return an error.  There
 * each thread keeps the ids of the mutexes it took with lock() and
 * trylock(), one entry per acquisition, so that wait() can report the
 * misuse as error 186.  Elsewhere these functions do nothing.
 */
#host #ifdef __ANDROID__
#define HeldSmall 16
static __thread word held_small[HeldSmall];
static __thread word *held_mtx;
static __thread int nheld_mtx, maxheld_mtx;
#host #endif                            /* __ANDROID__ */

void mutex_taken(word mtx)
{
#host #ifdef __ANDROID__
   if (!is_concurrent)
      return;
   if (held_mtx == NULL) {
      held_mtx = held_small;
      maxheld_mtx = HeldSmall;
      }
   if (nheld_mtx == maxheld_mtx) {
      word *p = malloc(2 * maxheld_mtx * sizeof(word));
      if (p == NULL)
         syserr("lock(): out of memory");
      memcpy(p, held_mtx, nheld_mtx * sizeof(word));
      if (held_mtx != held_small)
         free(held_mtx);
      held_mtx = p;
      maxheld_mtx *= 2;
      }
   held_mtx[nheld_mtx++] = mtx;
#host #endif                            /* __ANDROID__ */
}

void mutex_released(word mtx)
{
#host #ifdef __ANDROID__
   int i;
   for (i = nheld_mtx - 1; i >= 0; i--)
      if (held_mtx[i] == mtx) {
         held_mtx[i] = held_mtx[--nheld_mtx];
         break;
         }
   if (nheld_mtx == 0 && held_mtx != NULL && held_mtx != held_small) {
      free(held_mtx);
      held_mtx = held_small;
      maxheld_mtx = HeldSmall;
      }
#host #endif                            /* __ANDROID__ */
}

int mutex_held(word mtx)
{
#host #ifdef __ANDROID__
   int i;
   for (i = 0; i < nheld_mtx; i++)
      if (held_mtx[i] == mtx)
         return 1;
   return 0;
#host #else                             /* __ANDROID__ */
   return 1;
#host #endif                            /* __ANDROID__ */
}

"lock(x) - lock mutex x"

function{1} lock(x)
   abstract { return type(x) }
   if cnv:C_integer(x) then{
   body {
      word x1;
      GETMUTEXID(x, x1);

      /*
       * The following code was modified to avoid extra locking to accomodate GC
       * There might be better ways to do this.
       */

      MUTEX_LOCKID_CONTROLLED(x1);
      mutex_taken(x1);
      return C_integer x;
      }
   }
   else type_case x of {
      set:
      table:
      record:
      list:{
         inline {
            struct b_mask *bp = BlkMask(x);
            if (bp->shared){
               /* a collection may move the block while this thread waits */
               word mtx = bp->mutexid;
               MUTEX_LOCKID_CONTROLLED(mtx);
               mutex_taken(mtx);
               return x;
               }
            runerr(180, x);
            }
         }
      file:{
         inline {
            /*
             * File mutexes exist before any thread does.  Lock for real
             * even then: otherwise this is a no-op, and an unlock() after
             * the first thread starts would release a mutex never taken.
             */
            TURN_ON_CONCURRENT();
            MUTEX_LOCKID_CONTROLLED(BlkD(x, File)->mutexid);
            mutex_taken(BlkD(x, File)->mutexid);
            return x;
            }
         }
     default:
         runerr(180, x)
     }
end

"trylock(x) - try locking mutex x"

function{0,1} trylock(x)
   abstract { return type(x) }
   if cnv:C_integer(x) then{
      body {
         int rv;
         word x1;
         GETMUTEXID(x, x1);
         MUTEX_TRYLOCKID(x1, rv);
         if (rv == 0) {
            mutex_taken(x1);
            return C_integer x;
            }
         fail;
         }
      }
   else type_case x of {
      set:
      table:
      record:
      list:{
         body {
         struct b_mask *bp = BlkMask(x);
            if (bp->shared){
               int rv = 0;
               MUTEX_TRYLOCKBLK(bp, rv, "trylock(structure) function");
               if (rv == 0) {
                  mutex_taken(bp->mutexid);
                  return x;
                  }
               fail;
               }
            runerr(180, x);
            }
        }
      file:{
         inline {
            int rv;
            TURN_ON_CONCURRENT();       /* see lock() */
            MUTEX_TRYLOCKID(BlkD(x, File)->mutexid, rv);
            if (rv == 0) {
               mutex_taken(BlkD(x, File)->mutexid);
               return x;
               }
            fail;
            }
         }
     default:
         runerr(180, x)
     }
end

/*
 * Unlock mutex id mtx for unlock().  Returns 0 or the pthread error, so
 * that releasing a mutex this thread does not hold (EPERM) can be a
 * run-time error rather than a system error.
 */
int unlock_mutexid(word mtx)
{
   int rv;
   if (!is_concurrent)
      return 0;
   rv = pthread_mutex_unlock(MUTEXID(mtx));
   if (rv == 0)
      mutex_released(mtx);
   return rv;
}

#begdef UnlockOrFail(mtx, errexpr)
   {
   int rv = unlock_mutexid(mtx);
   if (rv == EPERM) {
      errexpr;
      errorfail;
      }
   else if (rv != 0)
      handle_thread_error(rv, FUNC_MUTEX_UNLOCK, "unlock()");
   }
#enddef

"unlock(x) - unlock mutex x"

function{1} unlock(x)
   abstract { return type(x) }
   if cnv:C_integer(x) then{
   body {
      word x1;
      GETMUTEXID(x, x1);

      UnlockOrFail(x1, irunerr(186, x));
      return C_integer x;
      }
   }
   else type_case x of {
      set:
      table:
      record:
      list:{
         body {
            struct b_mask *bp = BlkMask(x);
            if (bp->shared){
               UnlockOrFail(bp->mutexid, runerr(186, x));
               return x;
               }
            runerr(180, x);
            }
         }
      file:{
         inline {
            UnlockOrFail(BlkD(x, File)->mutexid, runerr(186, x));
            return x;
            }
         }
     default:
         runerr(180, x)
     }
end

#if ConcurrentCOMPILER
/*
 * Fake out a possible fail, to trick iconc.
 */
int improbable = 0;
#endif                                   /* ConcurrentCOMPILER */

"spawn(x,blocksize,stringsize, stacksize) - evaluate co-expression"
" or procedure x concurrently"
function{0,1} spawn(x, blocksize, stringsize, stacksize, soft)
   declare {
      C_integer _bs_, _ss_, _stks_, isoft;
      }
   if !def:C_integer(blocksize,0,_bs_) then
      runerr(101,blocksize)
   if !def:C_integer(stringsize,0,_ss_) then
      runerr(101,stringsize)
   if !def:C_integer(stacksize,0,_stks_) then
      runerr(101,stacksize)
   if !def:C_integer(soft,0,isoft) then
      runerr(101,soft)
   if is:coexpr(x) then {
      abstract { return coexpr }
      body {
         struct b_coexpr *cp = BlkD(x, Coexpr);
         int i;

#if !ConcurrentCOMPILER
         if (!is:null(curpstate->eventmask)) {
            fprintf(stderr,
                    "monitoring of concurrent programs is not yet supported.");
            runerr(183, x);
            }
#endif                                   /* ConcurrentCOMPILER */
         before_threads();
         TURN_ON_CONCURRENT();
#if ConcurrentCOMPILER || defined(SoftThreads)
         CURTSTATE();
#endif                                   /* ConcurrentCOMPILER */

         if (IS_TS_THREAD(cp->status)) return x;

         /*
          * A thread talks through its queues; make them before it runs.
          */
         if (!CE_QUEUES(cp))
            runerr(307, x);

#ifdef SoftThreads
       if (isoft) {
          if (IS_TS_SOFTTHREAD(cp->status)) return x;
          if (curtstate->sthrd_size+1>=SOFT_THREADS_SIZE) /* for now */
             syserr("now space for soft threads");
          curtstate->sthrds[curtstate->sthrd_size++] = cp;
          SET_FLAG(cp->status, Ts_SoftThread);
          SET_FLAG(cp->status, Ts_Thread);
          cp->parent = curtstate->c;
          curtstate->c->sthrd_tick /= 10;
         /*
          *  Set the parent of the new thread.
          */
/*        if (cp->es_actstk == NULL)
             Protect(cp->es_actstk = alcactiv(),runerr(0,x));

          if (pushact(cp, (struct b_coexpr *)BlkLoc(k_current)) == RunError)
             runerr(0,x);
*/
          return x;
          }
#endif                                  /* SoftThreads */

#ifdef PthreadCoswitch
         if (cp->alive == 1) {
            /*
             * The co-expression has already been Activated!
             * spawning an active co-expression is not yet supported
             */
             runerr(185, x);
            }
#endif                                  /* PthreadCoswitch */

         if (!_bs_)
            _bs_ = rootblock.size/10 ;
         else if (_bs_ < MinAbrSize)
            _bs_ = MinAbrSize;

         if (!_ss_)
            _ss_ = rootstring.size/10;
         else if (_ss_ < MinStrSpace)
            _ss_ = MinStrSpace;

         cp->ini_blksize = _bs_;
         cp->ini_ssize = _ss_;

         /*
          * Loop until I aquire the mutex.
          */
         do {
            MUTEX_TRYLOCKID(MTX_THREADCONTROL, i);
            if (i==EBUSY) {
               /*
                * Check to see if another thread has already requested a GC.
                * OR: another thread is in a critical region and locked
                * MTX_THREADCONTROL.
                */
               if (ATOMIC_LOAD(thread_call)) {
                  /* I'm part of the GC party now! Sleeping!!*/
                  thread_control(TC_ANSWERCALL);
                  }
               else
                  idelay(1);
               }
         } while (i);

         if (cp->alive == 0) {
            /*
             * Activate thread x for the first time.  No explicit stack
             * uses the co-expression size, not the pthread default:
             * that default is 8MB on Linux and stays mapped until the
             * thread is joined.
             */
            size_t thread_stack = (size_t)_stks_;
            if (!thread_stack)
               thread_stack = ((size_t)stksize + 0xFFFF) & ~(size_t)0xFFFF;
            rng_handoff(cp);            /* the thread starts on our engine */
            CREATE_CE_THREAD(cp, thread_stack, "spawn()");
            }

         /*
          * Turn on Thread, Async... flags
          */
         SET_FLAG(cp->status, Ts_Thread);
         SET_FLAG(cp->status, Ts_Async);

         /*
          * assign the correct "call" level to the new thread.
          */
         /* cp->tstate->K_level = k_level+1;*/

         /*
          * Activate co-expression x, having changed it to Asynchronous.
          *  but firt Set the activator/parent of the new thread.
          */
          if (cp->es_actstk == NULL)
             Protect(cp->es_actstk = alcactiv(),runerr(0,x));

          if (pushact(cp, (struct b_coexpr *)BlkLoc(k_current)) == RunError)
             runerr(0,x);

         /*
          * wake the new thread up.
          */
         sem_post(cp->semp);

         /*
          * Increment the counter of the Async running threads.
          */
         INC_LOCKID(NARthreads, MTX_NARTHREADS);
         MUTEX_UNLOCKID(MTX_THREADCONTROL);

#if ConcurrentCOMPILER
         if (improbable) fail;
#endif                                  /* ConcurrentCOMPILER*/
         return x;
         }
      }
   else if is:proc(x) then {
     abstract { return coexpr }
     body {
        tended struct descrip d;
        d = nulldesc;
        TURN_ON_CONCURRENT();
        /*
         * Create a thread, similar to creating a (pthreads-based)
         * co-expression, except with the Cs_Concurrent flag on.
         * Build the icode to call Invoke on procedure x.
         */
        return d;
        }
     }
  else { runerr(106,x)
     }
end

#else                                   /* Concurrent */

MissingFuncV(mutex)
MissingFuncV(lock)
MissingFuncV(trylock)
MissingFuncV(unlock)
MissingFuncV(condvar)
MissingFuncV(spawn)
MissingFuncV(signal)
#endif                                  /* Concurrent */

/*
 * Attrib() is available with Concurrent (thread/channel attrs) and/or
 * PosixFns (socket attrs).  Socket support must not depend on Concurrent;
 * no-concurrency builds still need Attrib(f, "ttl=...") etc.
 */
#if defined(Concurrent) || defined(PosixFns)

#ifdef Concurrent
/*
 * Set the size limit of the message queue or channel *lp under its mutex,
 * and wake any senders blocked on the old limit so they test the new one.
 * *lp is re-read after locking: the list may move while the lock waits.
 */
word set_queue_limit(dptr lp, word n)
{
   struct b_list *hp = BlkD(*lp, List);

   MUTEX_LOCKBLK_CONTROLLED(hp, "Attrib(): queue limit");
   hp = BlkD(*lp, List);
   hp->max = n;
   if (hp->full)
      pthread_cond_broadcast(condvars[hp->cvfull]);
   MUTEX_UNLOCKBLK(hp, "Attrib(): queue limit");
   return n;
}
#endif                                  /* Concurrent */

#ifdef PosixFns
#ifdef UniconUnicode
/*
 * Attrib(f, "unicode=yes") and "unicode=no": tag what later reads of
 * the open file f return, as open() mode "i" does, or stop tagging.
 * The kinds of file that refuse "i" refuse it here too.  Returns 0,
 * or the error number for f.
 */
#define IsUnicodeAttr(p, n) ((n) == 7 && strncmp((p), "unicode", 7) == 0)

int attrib_yesno(char *v, word vlen)
{
   if (vlen == 3 && strncmp(v, "yes", 3) == 0)
      return 1;
   if (vlen == 2 && strncmp(v, "no", 2) == 0)
      return 0;
   return -1;
}

int attrib_unicode(dptr f, int on)
{
   word status = BlkD(*f, File)->status;
   FILE *fp = BlkD(*f, File)->fd.fp;
   int std_stream = (fp == stdin || fp == stdout || fp == stderr);

   if (status == 0)
      return 174;
   if (status & (Fs_Window3D
#ifdef Dbm
                 | Fs_Dbm
#endif                                  /* Dbm */
#ifdef ISQL
                 | Fs_ODBC
#endif                                  /* ISQL */
#ifdef HAVE_VOICE
                 | Fs_Voice
#endif                                  /* HAVE_VOICE */
#ifdef PseudoPty
                 | Fs_Pty
#endif                                  /* PseudoPty */
                ))
      return 174;
   if ((status & Fs_Window) && !std_stream)
      return 174;
   /*
    * The file block may move while the thread waits for the lock, so
    * read it again under the lock.
    */
#ifdef Concurrent
   MUTEX_LOCKID_CONTROLLED(BlkD(*f, File)->mutexid);
#endif                                  /* Concurrent */
   if (on)
      BlkD(*f, File)->status |= Fs_Unicode;
   else
      BlkD(*f, File)->status &= ~Fs_Unicode;
#ifdef Concurrent
   MUTEX_UNLOCKID(BlkD(*f, File)->mutexid);
#endif                                  /* Concurrent */
   return 0;
}
#endif                                  /* UniconUnicode */

/*
 * The descriptor of socket file *f for an Attrib() query, read again
 * under the file's lock, since another thread or the program between
 * generated answers may close the file.  Returns -1 once it is closed.
 */
int attrib_sock_fd(dptr f, int *status)
{
   *status = BlkD(*f,File)->status;
   if ((*status & Fs_Socket) == 0)
      return -1;
#if HAVE_LIBSSL
   if (*status & Fs_Encrypt) {
      if (BlkD(*f,File)->fd.ssl == NULL)
         return -1;
      return SSL_get_fd(BlkD(*f,File)->fd.ssl);
      }
#endif                                  /* HAVE_LIBSSL */
   return BlkD(*f,File)->fd.fd;
}
#endif                                  /* PosixFns */

"Attrib(argv[]) - read/write attributes (threads, sockets, ttys, ...)"

function{*} Attrib(argv[argc])
   abstract {
      return string++integer
      }
   body {

      /*
       * Attrib() dispatches on the type of its first argument:
       *   - file + "tty=…": local tty/console raw/sane mode
       *   - file + "binary=…": untranslated (binary) or text mode
       *   - file + "unicode=…": tagged reads as with open() "i", or not
       *   - socket file: WAttrib-style "name" / "name=value" strings
       *   - co-expression / list / integer codes: thread/channel attrs
       */

#ifdef Concurrent
      struct b_coexpr *ccp;
      struct b_list *hp;
      word base=0, q, n;
#endif                                  /* Concurrent */

      if (argc == 0) runerr(130, nulldesc);

#if HAVE_LIBSSL
      /*
       * Cryptographic handles (UTR 27): Attrib(h, "name") / Attrib(h, "name=value")
       * during the idle window.  Handles are never accepted as attribute
       * values here (open() only).
       */
      if (is:file(argv[0]) && (BlkD(argv[0],File)->status & Fs_Crypto)) {
         struct CryptoFile *cryptof = BlkD(argv[0],File)->fd.cf;
         word i;

         if (cryptof == NULL)
            runerr(174, argv[0]);
         if (argc < 2)
            runerr(130, nulldesc);

         for (i = 1; i < argc; i++) {
            tended struct descrip sbuf;
            char nbuf[64];
            word eq, vlen;
            char *v;
            int rc;

            if (is:null(argv[i])) continue;
            if (is:file(argv[i]))
               runerr(103, argv[i]);    /* handles not valid in Attrib */
            if (!cnv:string(argv[i], sbuf))
               runerr(109, argv[i]);

            for (eq = 0; eq < StrLen(sbuf); eq++)
               if (StrLoc(sbuf)[eq] == '=') break;

            if (eq >= StrLen(sbuf)) {
               /* Query form moved to h["name"]; Attrib() is setters only. */
               continue;
               }

            if (eq >= (word)sizeof(nbuf))
               runerr(1302, argv[i]);
            memcpy(nbuf, StrLoc(sbuf), eq);
            nbuf[eq] = '\0';
            v = StrLoc(sbuf) + eq + 1;
            vlen = StrLen(sbuf) - eq - 1;

#ifdef UniconUnicode
            /* a handle is not a text file: it has no tagged reads */
            if (IsUnicodeAttr(nbuf, eq))
               runerr(174, argv[0]);
#endif                                  /* UniconUnicode */

            if (cryptof->op == CRYPTO_OP_MATERIAL &&
                (strcmp(nbuf, "key") == 0 || strcmp(nbuf, "cert") == 0)) {
               char pathbuf[MaxPath];
               if (vlen >= MaxPath) { set_errortext(1317); fail; }
               memcpy(pathbuf, v, vlen);
               pathbuf[vlen] = '\0';
               if ((rc = crypto_merge(cryptof, nbuf, pathbuf)) != 0) {
                  set_errortext(rc);
                  fail;
                  }
               continue;
               }

            /*
             * An op=rand handle's attributes other than seed=, entropy=
             *  and reseed= are fixed at open().
             */
            if (cryptof->op == CRYPTO_OP_RAND && strcasecmp(nbuf, "seed") != 0 &&
                strcasecmp(nbuf, "entropy") != 0 &&
                strcasecmp(nbuf, "reseed") != 0) {
               set_errortext(1316);
               fail;
               }
            if ((rc = crypto_setattr(cryptof, nbuf, v, vlen)) != 0) {
               set_errortext(rc);
               fail;
               }
            }

         /*
          * Every setting was applied; produce each assigned value, as
          * Attrib() does for sockets, files and windows.
          */
         for (i = 1; i < argc; i++) {
            tended struct descrip sbuf, ans;
            word eq;

            if (is:null(argv[i]) || !cnv:string(argv[i], sbuf))
               continue;
            for (eq = 0; eq < StrLen(sbuf); eq++)
               if (StrLoc(sbuf)[eq] == '=') break;
            if (eq >= StrLen(sbuf))
               continue;
            MakeStr(StrLoc(sbuf) + eq + 1, StrLen(sbuf) - eq - 1, &ans);
            suspend ans;
            }
         fail;
         }
#endif                                  /* HAVE_LIBSSL */

#if HAVE_LIBSSH
      /*
       * SSH: Attrib(c, "cols=N", "rows=N") resizes a channel's PTY and
       * produces the new values; Attrib(c, "name") produces c["name"].
       */
      if (is:file(argv[0]) && (BlkD(argv[0],File)->status & Fs_SSH)) {
         tended struct descrip sbuf, ans;
         struct SSHfile *sshf;
         C_integer cols = -1, rows = -1, v;
         word i, nlen;
         int rc;
         char *p, *eq, val[16];
#ifdef Concurrent
         word mtx = BlkD(argv[0],File)->mutexid;
#endif                                  /* Concurrent */

         if (argc < 2)
            runerr(130, nulldesc);
         for (i = 1; i < argc; i++) {
            if (!cnv:tmp_string(argv[i], sbuf))
               runerr(109, argv[i]);
            p = StrLoc(sbuf);
            eq = memchr(p, '=', StrLen(sbuf));
            if (eq == NULL)
               continue;
            nlen = StrLen(sbuf) - (eq - p) - 1;
#ifdef UniconUnicode
            /* SSH files do not take open() mode "i" */
            if (IsUnicodeAttr(p, eq - p))
               runerr(174, argv[0]);
#endif                                  /* UniconUnicode */
            if (eq - p != 4 ||
                (strncasecmp(p, "cols", 4) != 0 &&
                 strncasecmp(p, "rows", 4) != 0) ||
                nlen >= sizeof(val))
               runerr(1331, argv[i]);
            memcpy(val, eq + 1, nlen);
            val[nlen] = '\0';
            if (!ssh_pty_dim(val, &v))
               runerr(1331, argv[i]);
            if (tolower((unsigned char)*p) == 'c')
               cols = v;
            else
               rows = v;
            }

         /*
          * Another thread may close the file and free its SSHfile, so
          * look it up and resize it under the file's lock.
          */
#ifdef Concurrent
         MUTEX_LOCKID_CONTROLLED(mtx);
#endif                                  /* Concurrent */
         sshf = BlkD(argv[0],File)->fd.sshf;
         if (!(BlkD(argv[0],File)->status & Fs_SSH) || sshf == NULL ||
             sshf->closed)
            rc = 174;
         else if (cols < 0 && rows < 0)
            rc = 0;
         else if (sshf->chan == NULL || sshf->pty_cols == 0)
            rc = 1334;                  /* no PTY to resize */
         else {
            if (cols < 0)
               cols = sshf->pty_cols;
            if (rows < 0)
               rows = sshf->pty_rows;
            rc = 0;
            if (cols != sshf->pty_cols || rows != sshf->pty_rows) {
               DEC_NARTHREADS;
               rc = ssh_channel_change_pty_size(sshf->chan, (int)cols,
                                                (int)rows);
               INC_NARTHREADS_CONTROLLED;
               if (rc == SSH_OK) {
                  sshf->pty_cols = cols;
                  sshf->pty_rows = rows;
                  rc = 0;
                  }
               else {
                  set_ssh_errortext(sshf->sess, 1334);
                  rc = -1;
                  }
               }
            }
#ifdef Concurrent
         MUTEX_UNLOCKID(mtx);
#endif                                  /* Concurrent */
         if (rc == 174)
            runerr(174, argv[0]);
         if (rc == 1334) {
            for (i = 1; i < argc; i++)
               if (cnv:tmp_string(argv[i], sbuf) &&
                   memchr(StrLoc(sbuf), '=', StrLen(sbuf)) != NULL)
                  break;
            runerr(1334, argv[i]);
            }
         if (rc == -1)
            fail;
         for (i = 1; i < argc; i++) {
            char nbuf[32];
            if (!cnv:tmp_string(argv[i], sbuf))
               runerr(109, argv[i]);
            p = StrLoc(sbuf);
            eq = memchr(p, '=', StrLen(sbuf));
            nlen = (eq != NULL) ? eq - p : StrLen(sbuf);
            if (nlen >= sizeof(nbuf))
               runerr(1331, argv[i]);
            memcpy(nbuf, p, nlen);
            nbuf[nlen] = '\0';
            /*
             * The generator may resume after close(argv[0]), which frees
             * the SSHfile: look it up again on every answer.
             */
#ifdef Concurrent
            MUTEX_LOCKID_CONTROLLED(mtx);
#endif                                  /* Concurrent */
            sshf = BlkD(argv[0],File)->fd.sshf;
            if (!(BlkD(argv[0],File)->status & Fs_SSH) || sshf == NULL ||
                sshf->closed)
               rc = FILEPEEK_GONE;
            else
               rc = ssh_peek(sshf, nbuf, &ans);
#ifdef Concurrent
            MUTEX_UNLOCKID(mtx);
#endif                                  /* Concurrent */
            if (rc == FILEPEEK_GONE)
               fail;
            if (rc == FILEPEEK_ERR)
               runerr(1331, argv[i]);
            if (rc == FILEPEEK_OK)
               suspend ans;
            }
         fail;
         }
#endif                                  /* HAVE_LIBSSH */

#ifdef PosixFns
      /*
       * TTY mode on a file (&input, etc.): Attrib(f, "tty=raw") /
       * Attrib(f, "tty=sane").  Binary mode on an open file:
       * Attrib(f, "binary=yes") / Attrib(f, "binary=no"), the same as
       * opening it with or without "u"; this is how a program gets
       * &input and &output untranslated, as the runtime opens them.
       * With Unicode, Attrib(f, "unicode=yes") / "unicode=no" turns
       * tagged reads on or off, the same as opening f with or without
       * "i"; a socket takes it below.
       * A file that is not a socket or a handle has no other attribute;
       * any other is error 1309 with the attribute, here or in the loop.
       */
      if (is:file(argv[0]) &&
          !(BlkD(argv[0], File)->status & (Fs_Socket
#if HAVE_LIBSSH
                                          | Fs_SSH
#endif                                  /* HAVE_LIBSSH */
#if HAVE_LIBSSL
                                          | Fs_Crypto
#endif                                  /* HAVE_LIBSSL */
                                          ))) {
         tended struct descrip sbuf, ans;
         word i;
         int fd, status, raw, rv, std_stream;
         char *p, *end, *eq;
         long nlen;

         if (argc >= 2 && !is:null(argv[1]) &&
             cnv:tmp_string(argv[1], sbuf)) {
            p = StrLoc(sbuf);
            end = p + StrLen(sbuf);
            for (eq = p; eq < end; eq++)
               if (*eq == '=') break;
            nlen = (eq < end) ? (eq - p) : StrLen(sbuf);
            if ((nlen == 3 && strncmp(p, "tty", 3) == 0) ||
#ifdef UniconUnicode
                IsUnicodeAttr(p, nlen) ||
#endif                                  /* UniconUnicode */
                (nlen == 6 && strncmp(p, "binary", 6) == 0)) {
#ifdef UniconUnicode
               int needfd;
#endif                                  /* UniconUnicode */
               status = BlkD(argv[0], File)->status;
               if (!(status & Fs_Read) && !(status & Fs_Write))
                  runerr(174, argv[0]);
#ifdef UniconUnicode
               /*
                * unicode= changes only the file's status, so a file
                * with no descriptor (a compressed file, a messaging
                * connection) takes it when it is the only attribute.
                */
               needfd = 0;
               for (i = 1; i < argc && !needfd; i++) {
                  if (is:null(argv[i]))
                     continue;
                  if (!cnv:tmp_string(argv[i], sbuf))
                     needfd = 1;
                  else {
                     p = StrLoc(sbuf);
                     end = p + StrLen(sbuf);
                     for (eq = p; eq < end; eq++)
                        if (*eq == '=') break;
                     if (!IsUnicodeAttr(p, eq - p) || eq >= end)
                        needfd = 1;
                     }
                  }
               if (!needfd) {
                  for (i = 1; i < argc; i++) {
                     int on;
                     if (is:null(argv[i]))
                        continue;
                     cnv:tmp_string(argv[i], sbuf);
                     p = StrLoc(sbuf);
                     end = p + StrLen(sbuf);
                     for (eq = p; eq < end; eq++)
                        if (*eq == '=') break;
                     if ((on = attrib_yesno(eq + 1, end - (eq + 1))) < 0)
                        runerr(205, argv[i]);
                     MakeStr(eq + 1, end - (eq + 1), &ans);
                     Protect(StrLoc(ans) = alcstr(StrLoc(ans), StrLen(ans)),
                             runerr(0));
                     if (attrib_unicode(&argv[0], on) != 0)
                        runerr(174, argv[0]);
                     suspend ans;
                     }
                  fail;
                  }
#endif                                  /* UniconUnicode */
               /*
                * A console's &input, &output or &errout is a FILE even when
                * it is tagged Fs_Window.  For the kinds of file below fd
                * holds neither a FILE nor anything get_fd() can find a
                * descriptor in, and neither tty= nor binary= means anything.
                */
               std_stream = (BlkD(argv[0], File)->fd.fp == stdin ||
                             BlkD(argv[0], File)->fd.fp == stdout ||
                             BlkD(argv[0], File)->fd.fp == stderr);
               if (!std_stream && (status & (Fs_Window3D
#ifdef ISQL
                                             | Fs_ODBC
#endif                                  /* ISQL */
#ifdef Messaging
                                             | Fs_Messaging
#endif                                  /* Messaging */
#if HAVE_LIBZ
                                             | Fs_Compress
#endif                                  /* HAVE_LIBZ */
#ifdef HAVE_VOICE
                                             | Fs_Voice
#endif                                  /* HAVE_VOICE */
                                             )))
                  runerr(174, argv[0]);
               /*
                * Console &input may be tagged Fs_Window while fd.fp is
                * still stdin; get_fd() then returns -1 on MS Windows.
                */
#ifdef Graphics
               if ((status & Fs_Window) &&
                   (BlkD(argv[0], File)->fd.fp == stdin ||
                    BlkD(argv[0], File)->fd.fp == stdout ||
                    BlkD(argv[0], File)->fd.fp == stderr))
#if NT
                  fd = _fileno(BlkD(argv[0], File)->fd.fp);
#else                                   /* NT */
                  fd = fileno(BlkD(argv[0], File)->fd.fp);
#endif                                  /* NT */
               else
#endif                                  /* Graphics */
                  fd = get_fd(argv[0], 0);
               if (fd < 0)
                  runerr(174, argv[0]);

               for (i = 1; i < argc; i++) {
                  if (is:null(argv[i]))
                     continue;
                  if (!cnv:tmp_string(argv[i], sbuf))
                     runerr(109, argv[i]);
                  p = StrLoc(sbuf);
                  end = p + StrLen(sbuf);
                  for (eq = p; eq < end; eq++)
                     if (*eq == '=') break;
                  nlen = (eq < end) ? (eq - p) : StrLen(sbuf);
                  if (eq >= end)
                     runerr(1309, argv[i]); /* query not supported */

#ifdef UniconUnicode
                  if (IsUnicodeAttr(p, nlen)) {
                     int on = attrib_yesno(eq + 1, end - (eq + 1));
                     if (on < 0)
                        runerr(205, argv[i]);
                     MakeStr(eq + 1, end - (eq + 1), &ans);
                     Protect(StrLoc(ans) = alcstr(StrLoc(ans), StrLen(ans)),
                             runerr(0));
                     if (attrib_unicode(&argv[0], on) != 0)
                        runerr(174, argv[0]);
                     suspend ans;
                     continue;
                     }
#endif                                  /* UniconUnicode */
                  if (nlen == 6 && strncmp(p, "binary", 6) == 0) {
                     long vlen = end - (eq + 1);
                     int bin;
                     FILE *fp = BlkD(argv[0], File)->fd.fp;
                     /*
                      * Only a file read and written through a FILE has a
                      * mode to change.  A pty or a window has a descriptor,
                      * for tty=, but fd holds a ptstruct or a window.
                      */
                     if (!std_stream && (status & (Fs_Window | Fs_Window3D
#ifdef PseudoPty
                                                   | Fs_Pty
#endif                                  /* PseudoPty */
                                                   )))
                        runerr(174, argv[0]);
                     if (vlen == 3 && strncmp(eq + 1, "yes", 3) == 0)
                        bin = 1;
                     else if (vlen == 2 && strncmp(eq + 1, "no", 2) == 0)
                        bin = 0;
                     else
                        runerr(205, argv[i]);
                     /*
                      * What is buffered was translated, or not, as the
                      * file was; write it out in that mode.
                      */
                     if (BlkD(argv[0], File)->status & Fs_Write)
                        fflush(fp);
#if NT
                     if (_setmode(fd, bin ? _O_BINARY : _O_TEXT) == -1) {
                        set_syserrortext(errno);
                        fail;
                        }
                     if (!(BlkD(argv[0], File)->status &
                           (Fs_Write | Fs_Pipe)))
                        nt_read_binary(fp);
                     BlkD(argv[0], File)->status &= ~Fs_Reading;
#endif                                  /* NT */
                     if (bin)
                        BlkD(argv[0], File)->status |= Fs_Untrans;
                     else
                        BlkD(argv[0], File)->status &= ~Fs_Untrans;
                     MakeStr(eq + 1, vlen, &ans);
                     Protect(StrLoc(ans) = alcstr(StrLoc(ans), StrLen(ans)),
                             runerr(0));
                     suspend ans;
                     continue;
                     }
                  if (nlen != 3 || strncmp(p, "tty", 3) != 0)
                     runerr(1309, argv[i]);

                  {
                  long vlen = end - (eq + 1);
                  if (vlen == 3 && strncmp(eq + 1, "raw", 3) == 0)
                     raw = 1;
                  else if ((vlen == 4 && strncmp(eq + 1, "sane", 4) == 0) ||
                           (vlen == 6 && strncmp(eq + 1, "cooked", 6) == 0))
                     raw = 0;
                  else
                     runerr(205, argv[i]);
                  }

#if NT
                  rv = win_console_set_raw(fd, raw);
#elif UNIX
                  rv = unix_tty_set_raw(fd, raw);
#else                                   /* NT / UNIX */
                  runerr(121, argv[0]);
                  rv = -1;
#endif                                  /* NT / UNIX */
                  if (rv != 0)
                     fail;
                  MakeStr(eq + 1, end - (eq + 1), &ans);
                  Protect(StrLoc(ans) = alcstr(StrLoc(ans), StrLen(ans)),
                          runerr(0));
                  suspend ans;
                  }
               fail;
               }
            /* a closed file has no attributes; an open one has no others */
            if (BlkD(argv[0],File)->status == 0)
               runerr(174, argv[0]);
            runerr(1309, argv[1]);
            }
         if (argc < 2)
            runerr(130, nulldesc);
         runerr(103, argv[1]);
         }

      /*
       * Socket attributes: Attrib(f, "ttl=4") sets, Attrib(f, "ttl")
       * gets.  Same names as open() trailing attributes; join/leave add or
       * drop multicast memberships after open.
       */
      if (is:file(argv[0]) && (BlkD(argv[0],File)->status & Fs_Socket)) {
         tended struct descrip sbuf, ans, curf;
         struct descrip setv[64];
         word setix[64];
         char abuf[256];
         word i, j, nset;
         int s, status;
         char *p, *end, *eq;
#ifdef UniconUnicode
         int uq_on;
#endif                                  /* UniconUnicode */

         if (argc < 2)
            runerr(130, nulldesc);

         /*
          * Pass 1: apply all "name=value" assignments for each socket
          * together via apply_sock_attrs(), same as open().  Applying
          * them one sattrib() at a time broke iface+join (a failed
          * iface=lo0 still let join= succeed with INADDR_ANY) and
          * lost same-call iface→join ordering.
          */
         curf = argv[0];
         for (i = 1; i < argc; ) {
            if (is:null(argv[i]))
               runerr(109, argv[i]);
            if (is:file(argv[i])) {
               if (!(BlkD(argv[i],File)->status & Fs_Socket))
                  runerr(174, argv[i]);
               curf = argv[i];
               i++;
               continue;
               }
            nset = 0;
#ifdef UniconUnicode
            uq_on = -1;
#endif                                  /* UniconUnicode */
            for (j = i; j < argc && !is:file(argv[j]); j++) {
               if (is:null(argv[j]))
                  runerr(109, argv[j]);
               if (!cnv:tmp_string(argv[j], sbuf))
                  runerr(109, argv[j]);
               p = StrLoc(sbuf);
               end = p + StrLen(sbuf);
               for (eq = p; eq < end; eq++)
                  if (*eq == '=') break;
               if (eq < end) {
#ifdef UniconUnicode
                  /* unicode= is applied after the socket's other attributes */
                  if (IsUnicodeAttr(p, eq - p)) {
                     uq_on = attrib_yesno(eq + 1, end - (eq + 1));
                     if (uq_on < 0)
                        runerr(205, argv[j]);
                     continue;
                     }
#endif                                  /* UniconUnicode */
                  if (nset >= 64)
                     runerr(1310, argv[j]);
                  setix[nset++] = j;
                  }
               }
            if (nset > 0) {
               /*
                * Copy the assignments out of the heap: setv is not
                * tended, and a collection while waiting for the lock
                * or converting an attribute would move heap strings.
                */
               char *copy, *cp;
               word k, total = 0;
               int ok;
               CURTSTATE();
               for (k = 0; k < nset; k++) {
                  if (!cnv:tmp_string(argv[setix[k]], sbuf))
                     runerr(109, argv[setix[k]]);
                  total += StrLen(sbuf) + 1;
                  }
               if ((copy = malloc(total)) == NULL)
                  runerr(305);
               for (cp = copy, k = 0; k < nset; k++) {
                  cnv:tmp_string(argv[setix[k]], sbuf);
                  memcpy(cp, StrLoc(sbuf), StrLen(sbuf));
                  cp[StrLen(sbuf)] = '\0';
                  StrLoc(setv[k]) = cp;
                  SetStrLen(setv[k], StrLen(sbuf));
                  cp += StrLen(sbuf) + 1;
                  }
#ifdef Concurrent
               MUTEX_LOCKID_CONTROLLED(BlkD(curf,File)->mutexid);
#endif                                  /* Concurrent */
               k_errornumber = 0;
               ok = (s = attrib_sock_fd(&curf, &status)) >= 0 &&
                    apply_sock_attrs(s, 1, setv, nset, NULL, NULL, 0) &&
                    apply_sock_attrs(s, 0, setv, nset, NULL, NULL, 0);
#ifdef Concurrent
               MUTEX_UNLOCKID(BlkD(curf,File)->mutexid);
#endif                                  /* Concurrent */
               free(copy);
               if (!ok) {
                  if (k_errornumber == 1310)
                     runerr(1310, argv[setix[0]]);
                  fail;
                  }
               }
#ifdef UniconUnicode
            if (uq_on >= 0 && attrib_unicode(&curf, uq_on) != 0)
               runerr(174, curf);
#endif                                  /* UniconUnicode */
            i = j;
            }

         /* Pass 2: produce values (queries and assigned set values) */
         /* descriptors are read under each file's lock below */
         curf = argv[0];
         for (i = 1; i < argc; i++) {
            if (is:null(argv[i]))
               continue;
            if (is:file(argv[i])) {
               if (!(BlkD(argv[i],File)->status & Fs_Socket))
                  runerr(174, argv[i]);
               curf = argv[i];
               continue;
               }
            if (!cnv:tmp_string(argv[i], sbuf))
               runerr(109, argv[i]);

            p = StrLoc(sbuf);
            end = p + StrLen(sbuf);
            for (eq = p; eq < end; eq++)
               if (*eq == '=') break;

            /* Attrib(f, "ttl") produces what f["ttl"] does */
            if (eq >= end) {
               char nbuf[32];
               int prc;
               if (StrLen(sbuf) >= (word)sizeof(nbuf))
                  runerr(1310, argv[i]);
               memcpy(nbuf, p, StrLen(sbuf));
               nbuf[StrLen(sbuf)] = '\0';
               if (strcasecmp(nbuf, "kind") == 0) {
                  if (BlkD(curf,File)->status == 0)
                     runerr(174, curf);
#if HAVE_LIBSSL
                  if (BlkD(curf,File)->status & Fs_Encrypt)
                     suspend C_string "tls";
                  else
#endif                                  /* HAVE_LIBSSL */
                     suspend C_string "socket";
                  continue;
                  }
#ifdef Concurrent
               MUTEX_LOCKID_CONTROLLED(BlkD(curf,File)->mutexid);
#endif                                  /* Concurrent */
               if ((s = attrib_sock_fd(&curf, &status)) < 0) {
#ifdef Concurrent
                  MUTEX_UNLOCKID(BlkD(curf,File)->mutexid);
#endif                                  /* Concurrent */
                  fail;
                  }
#if HAVE_LIBSSL
               if ((status & Fs_Encrypt) && tls_peek_is_field(nbuf))
                  prc = tls_peek(BlkD(curf,File), nbuf, &ans);
               else
#endif                                  /* HAVE_LIBSSL */
                  prc = sock_peek(s, nbuf, &ans);
#ifdef Concurrent
               MUTEX_UNLOCKID(BlkD(curf,File)->mutexid);
#endif                                  /* Concurrent */
               if (prc == FILEPEEK_ERR) {
#if HAVE_LIBSSL
                  if (status & Fs_Encrypt)
                     runerr(1326, argv[i]);
#endif                                  /* HAVE_LIBSSL */
                  runerr(1310, argv[i]);
                  }
               if (prc == FILEPEEK_OK)
                  suspend ans;
               continue;
               }

#ifdef UniconUnicode
            /* unicode= was applied in pass 1; produce its value */
            if (IsUnicodeAttr(p, eq - p)) {
               MakeStr(eq + 1, end - (eq + 1), &ans);
               Protect(StrLoc(ans) = alcstr(StrLoc(ans), StrLen(ans)),
                       runerr(0));
               suspend ans;
               continue;
               }
#endif                                  /* UniconUnicode */
            {
            long nlen = (eq < end) ? (eq - p) : StrLen(sbuf);
            int arc;
#ifdef Concurrent
            MUTEX_LOCKID_CONTROLLED(BlkD(curf,File)->mutexid);
#endif                                  /* Concurrent */
            /* a collection while waiting for the lock may move the string */
            p = StrLoc(sbuf);
            eq = p + nlen;
            end = p + StrLen(sbuf);
            if ((s = attrib_sock_fd(&curf, &status)) < 0) {
#ifdef Concurrent
               MUTEX_UNLOCKID(BlkD(curf,File)->mutexid);
#endif                                  /* Concurrent */
               fail;
               }
            arc = sattrib(s, p, nlen, &ans, abuf);
#ifdef Concurrent
            MUTEX_UNLOCKID(BlkD(curf,File)->mutexid);
#endif                                  /* Concurrent */
            switch (arc) {
            case Failed:
               /*
                * join/leave/source are set-only; after a successful
                * assignment, produce the assigned value.
                */
               if (nlen < StrLen(sbuf)) {
                  MakeStr(StrLoc(sbuf) + nlen + 1, StrLen(sbuf) - nlen - 1, &ans);
                  Protect(StrLoc(ans) = alcstr(StrLoc(ans), StrLen(ans)),
                          runerr(0));
                  suspend ans;
                  }
               continue;
            case RunError:
               runerr(1310, argv[i]);
            }
            if (is:string(ans)) {
               Protect(StrLoc(ans) = alcstr(StrLoc(ans), StrLen(ans)),
                       runerr(0));
               }
            suspend ans;
            }
            }
         fail;
         }
#endif                                  /* PosixFns */

#ifdef Concurrent
      if (is:coexpr(argv[0])) {
         if (argc == 1) runerr(130, nulldesc);
         ccp = BlkD(argv[0], Coexpr);
         base = 1;
         }
      else if (is:list(argv[0])) {
         if (argc == 1) runerr(130, nulldesc);
         base = 1;
         hp = BlkD(argv[0], List);
         if (!cnv:C_integer(argv[base], q)) runerr(101, argv[base]);
         if (argc-base==1){
            switch (q) {
               case CHANNEL_SIZE:
                  return C_integer hp->size;
                  break;
               case CHANNEL_LIMIT:
                  return C_integer hp->max;
                  break;
               default: runerr(101, argv[base]);
               }
            }

         if ((argc-base) != 2) runerr(130, nulldesc);
         if (!cnv:C_integer(argv[base+1], n)) runerr(101, argv[base+1]);

         switch (q) {
            case CHANNEL_LIMIT:
               return C_integer set_queue_limit(&argv[0], n);
               break;
            default: runerr(101, argv[base]);
            }

         fail;

         } /* if is list*/
      else {
         CURTSTATE();
         ccp = BlkD(k_current, Coexpr);
         base = 0;
         }

      if (!CE_QUEUES(ccp))
         runerr(307);

      if (argc-base==1){ /* for now, it is a query, and the only form suported */
         if (!cnv:C_integer(argv[base], q)) runerr(101, argv[base]);
         switch (q) {
            case INBOX_SIZE:
               return C_integer BlkD(ccp->inbox, List)->size;
               break;
            case OUTBOX_SIZE:
               return C_integer BlkD(ccp->outbox, List)->size;
               break;
            case INBOX_LIMIT:
               return C_integer BlkD(ccp->inbox, List)->max;
               break;
            case OUTBOX_LIMIT:
               return C_integer BlkD(ccp->outbox, List)->max;
               break;
            default: runerr(101, argv[base]);
            }
         }

      /* must have pairs of attribute and their values to continue */
      if ((argc-base)%2 != 0) runerr(130, nulldesc);

      /*
       * Set every pair and produce the last value set.  The sizes count
       * the values in a queue and are read-only.
       */
      for (; base < argc; base+=2){
         if (!cnv:C_integer(argv[base], q)) runerr(101, argv[base]);
         if (!cnv:C_integer(argv[base+1], n)) runerr(101, argv[base+1]);
         switch (q) {
            case INBOX_LIMIT:
               set_queue_limit(&ccp->inbox, n);
               break;
            case OUTBOX_LIMIT:
               set_queue_limit(&ccp->outbox, n);
               break;
            default: runerr(101, argv[base]);
            }
         }

      return C_integer n;
#else                                   /* Concurrent */
      runerr(121, argv[0]);
#endif                                  /* Concurrent */
      } /* body*/
end

#else                                   /* Concurrent || PosixFns */
MissingFuncV(Attrib)
#endif                                  /* Concurrent || PosixFns */

#ifdef HAVE_LIBCL

#define CL_DEVICE_TYPE_ALL                          0xFFFFFFFF
#define CL_DEVICE_TYPE                              0x1000
#define CL_DEVICE_VENDOR_ID                         0x1001
#define CL_DEVICE_MAX_COMPUTE_UNITS                 0x1002
#define CL_DEVICE_NAME                              0x102B
#define CL_DEVICE_VERSION                           0x102F
#define CL_DEVICE_VENDOR                            0x102C
#define CL_DRIVER_VERSION                           0x102D


"opencl(argv[]) - get devices info and their attributes"

function{1} opencl(argv[argc])
   abstract {
      return integer
      }
   body {
/*
 * Code borrowed from:
 * http://dhruba.name/2012/08/14/opencl-cookbook-listing-all-devices-and-their-critical-attributes
 */
    int i, j;
    char* value;
    size_t valueSize;
    cl_uint platformCount;
    cl_platform_id* platforms;
    cl_uint deviceCount;
    cl_device_id* devices;
    cl_uint maxComputeUnits;

    printf("hi\n");
    /* get all platforms */

    clGetPlatformIDs(0, NULL, &platformCount);
    platforms = (cl_platform_id*) malloc(sizeof(cl_platform_id) * platformCount);
    clGetPlatformIDs(platformCount, platforms, NULL);

   printf("platfom count=%d\n", platformCount);

    for (i = 0; i < platformCount; i++) {
      /* get all devices */
        clGetDeviceIDs(platforms[i], CL_DEVICE_TYPE_ALL, 0, NULL, &deviceCount);
        devices = (cl_device_id*) malloc(sizeof(cl_device_id) * deviceCount);
        clGetDeviceIDs(platforms[i], CL_DEVICE_TYPE_ALL, deviceCount, devices, NULL);

        /* for each device print critical attributes */
        for (j = 0; j < deviceCount; j++) {

            /* print device name */
            clGetDeviceInfo(devices[j], CL_DEVICE_NAME, 0, NULL, &valueSize);
            value = (char*) malloc(valueSize);
            clGetDeviceInfo(devices[j], CL_DEVICE_NAME, valueSize, value, NULL);
            printf("%d. Device: %s\n", j+1, value);
            free(value);

            /* print hardware device version */
            clGetDeviceInfo(devices[j], CL_DEVICE_VERSION, 0, NULL, &valueSize);
            value = (char*) malloc(valueSize);
            clGetDeviceInfo(devices[j], CL_DEVICE_VERSION, valueSize, value, NULL);
            printf(" %d.%d Hardware version: %s\n", j+1, 1, value);
            free(value);

            /* print software driver version */
            clGetDeviceInfo(devices[j], CL_DRIVER_VERSION, 0, NULL, &valueSize);
            value = (char*) malloc(valueSize);
            clGetDeviceInfo(devices[j], CL_DRIVER_VERSION, valueSize, value, NULL);
            printf(" %d.%d Software version: %s\n", j+1, 2, value);
            free(value);

            /* print c version supported by compiler for device */
/*            clGetDeviceInfo(devices[j], CL_DEVICE_OPENCL_C_VERSION, 0, NULL, &valueSize);
            value = (char*) malloc(valueSize);
            clGetDeviceInfo(devices[j], CL_DEVICE_OPENCL_C_VERSION, valueSize, value, NULL);
            printf(" %d.%d OpenCL C version: %s\n", j+1, 3, value);
            free(value);
*/
            /* print parallel compute units */
            clGetDeviceInfo(devices[j], CL_DEVICE_MAX_COMPUTE_UNITS,
                    sizeof(maxComputeUnits), &maxComputeUnits, NULL);
            printf(" %d.%d Parallel compute units: %d\n", j+1, 4, maxComputeUnits);
        }

        free(devices);
    }

    free(platforms);

    printf("end\n");
    return C_integer 1;
} /* body*/
end

#endif                                  /* HAVE_LIBCL */

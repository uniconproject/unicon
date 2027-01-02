/*
 * File: rmisc.r
 *  Contents: eq, getkeyword, getvar, hash, outimage,
 *  qtos, pushact, popact, topact, [dumpact],
 *  findline, findipc, findfile, doimage, getimage
 *  findsyntax, hitsyntax
 *  printable, retderef, sig_rsm, cmd_line, varargs.
 *
 *  Integer overflow checking.
 */

/*
 * Prototypes.
 */
static void     listimage       (FILE *f,struct b_list *lp, int noimage);
static void     printimage      (FILE *f,int c,int q);
static char *   csname          (dptr dp);
#ifdef UniconUnicode
struct cs_iter { struct b_cset *b; unsigned int c; word r; int inv; };
static int      cs_next         (struct cs_iter *it, unsigned int *cp);
#endif                                  /* UniconUnicode */
#ifdef PatternType
static int construct_funcimage(union block *pe, int aicode, int bpcode, dptr result, int index);
#endif                                  /* PatternType */
static word     file_fname_nulen(char *s, word len);
#ifdef PosixFns
static int      file_image_sockfd(struct b_file *fl);
#endif                                  /* PosixFns */
int        find_cindex(union block *l, union block *r);

#ifdef UniconUnicode
/*
 * uq_toolong - stop on a string length that does not fit the byte
 *  length bits of a descriptor.
 */
uword uq_toolong(uword n)
   {
   fatalerr(306, NULL);
   return n;
   }

/*
 * uq_known_cps - the cached codepoint count of d, if it has one.
 */
static int uq_known_cps(struct descrip *d, word *out)
   {
   /*
    * An untagged string is not always ASCII: char() bytes and reads
    * without "i" can hold UTF-8, which the joined, tagged result then
    * counts by codepoint. So only a cached count on a tagged side is
    * known; an untagged side counts as unknown and is walked if short.
    */
   if (IsUniQual(*d) && CpCount(*d) != CpCountSentinel) {
      *out = CpCount(*d);
      return 1;
      }
   return 0;
   }

/*
 * uq_concat_tag - tag result, the join of x and y of which one at least is
 *  tagged, and store its codepoint count when it can be known cheaply.
 */
void uq_concat_tag(struct descrip *x, struct descrip *y,
                   struct descrip *result)
   {
   word xcnt = 0, ycnt = 0;
   int xok, yok;
   SetUniQual(*result);
   /*
    * If y starts with a continuation byte, it may complete a sequence
    * cut short at the end of x, so the two counts do not add up.
    * Leave the result uncounted; the next use walks it.
    */
   if (StrLen(*x) > 0 && StrLen(*y) > 0 &&
       (*(unsigned char *)StrLoc(*y) & 0xC0) == 0x80)
      return;
   xok = uq_known_cps(x, &xcnt);
   yok = uq_known_cps(y, &ycnt);
   if (!xok && StrLen(*x) <= UqConcatScanMax) {
      uq_scan((unsigned char *)StrLoc(*x), StrLen(*x), &xcnt);
      xok = 1;
      }
   if (!yok && StrLen(*y) <= UqConcatScanMax) {
      uq_scan((unsigned char *)StrLoc(*y), StrLen(*y), &ycnt);
      yok = 1;
      }
   if (xok && yok && (uword)(xcnt + ycnt) <= CpCountMax)
      SetCpCount(*result, xcnt + ycnt);
   }
#endif                                  /* UniconUnicode */


/*
 * Socket fname is stored with a trailing NUL so sock_name() can treat
 * it as a C string.  Drop that extra byte (and any other trailing NULs)
 * so image() does not print "\\x00".
 */
static word file_fname_nulen(char *s, word len)
{
   if (s == NULL)
      return 0;
   while (len > 0 && s[len - 1] == '\0')
      len--;
   return len;
}

#ifdef PosixFns
/*
 * Real socket descriptor for image().  TLS stores SSL * in the fd union;
 * using that pointer as an int fd makes getpeername() fail and image()
 * come out as file().
 */
static int file_image_sockfd(struct b_file *fl)
{
   if (fl == NULL || fl->status == 0)
      return -1;
#if HAVE_LIBSSH
   if (fl->status & Fs_SSH)
      return -1;
#endif                                  /* HAVE_LIBSSH */
#if HAVE_LIBSSL
   if ((fl->status & Fs_Encrypt) && (fl->status & Fs_Socket)) {
      if (fl->fd.ssl == NULL)
         return -1;
      return SSL_get_fd(fl->fd.ssl);
      }
#endif                                  /* HAVE_LIBSSL */
   if (fl->status & Fs_Socket)
      return fl->fd.fd;
   return -1;
}
#endif                                  /* PosixFns */

/*
 * eq - compare two Icon strings for equality
 */
int eq(dptr d1, dptr d2)
{
        char *s1, *s2;
        int i;

        if (StrLen(*d1) != StrLen(*d2))
           return 0;
        s1 = StrLoc(*d1);
        s2 = StrLoc(*d2);
        for (i = 0; i < StrLen(*d1); i++)
           if (*s1++ != *s2++)
              return 0;
        return 1;
}

#ifdef PatternType
/*
 * getkeyword() - return a descriptor with current value of non-variable
 * keywords not found in getvar(). So far just the cset constants.
 * Need to add the rest of the keywords.
 * The code to use getkeyword() is different from code to use getvar because
 *    getvar() returns a variable descriptor, but getkeyword() just returns
 *    the value in a descriptor. No dereference will be needed.
 */

int getkeyword(char *s, dptr vp)
{
   if (*s++ == '&') {
      switch(*s++) {
      case 'a':
         if (!strcmp(s, "scii")) {
            vp->dword = D_Cset; vp->vword.bptr = (union block *)&k_ascii;
            return Succeeded;
            }
         break;
      case 'c':
         if (!strcmp(s, "set")) {
            vp->dword = D_Cset; vp->vword.bptr = (union block *)&k_cset;
            return Succeeded;
            }
         break;
      case 'd':
         if (!strcmp(s, "igits")) {
            vp->dword = D_Cset; vp->vword.bptr = (union block *)&k_digits;
            return Succeeded;
            }
         break;
      case 'l':
         if (!strcmp(s, "etters")) {
            vp->dword = D_Cset; vp->vword.bptr = (union block *)&k_letters;
            return Succeeded;
            }
         else if (!strcmp(s, "case")) {
            vp->dword = D_Cset; vp->vword.bptr = (union block *)&k_lcase;
            return Succeeded;
            }
         break;
      case 'u':
         if (!strcmp(s, "case")) {
            vp->dword = D_Cset; vp->vword.bptr = (union block *)&k_ucase;
            return Succeeded;
            }
         break;
         }
      }
   return Failed;
   }
#endif                                  /* PatternType */

/*
 * Get variable descriptor from name.  Returns the (integer-encoded) scope
 *  of the variable (Succeeded for keywords), or Failed if the variable
 *  does not exist.
 */
int getvar(char *s, dptr vp)
   {
   register dptr dp;
   register dptr np;
   register int i;
   struct b_proc *bp;
#if COMPILER
   struct descrip sdp;
#else                                   /* COMPILER */
   struct pf_marker *fp;
#endif
   CURTSTATE_AND_CE();

#if COMPILER
   if (!debug_info)
      fatalerr(402,NULL);

   MakeStr(s, strlen(s), &sdp);
#else                                   /* COMPILER */
   fp = pfp;
#endif                                  /* COMPILER */

   /*
    * Is it a keyword that's a variable?
    */
   if (*s == '&') {

      if (strcmp(s,"&error") == 0) {    /* must put basic one first */
         vp->dword = D_Kywdint;
         VarLoc(*vp) = &kywd_err;
         return Succeeded;
         }
#ifdef PosixFns
      else if (strcmp(s,"&errno") == 0) {
         vp->dword = D_Kywdint;
         VarLoc(*vp) = &amperErrno;
         return Succeeded;
         }
#endif                                  /* PosixFns */
      else if (strcmp(s,"&pos") == 0) {
         vp->dword = D_Kywdpos;
         VarLoc(*vp) = &kywd_pos;
         return Succeeded;
         }
      else if (strcmp(s,"&progname") == 0) {
         vp->dword = D_Kywdstr;
         VarLoc(*vp) = &kywd_prog;
         return Succeeded;
         }
      else if (strcmp(s,"&random") == 0) {
         vp->dword = D_Kywdint;
         VarLoc(*vp) = &kywd_ran;
         return Succeeded;
         }
      else if (strcmp(s,"&subject") == 0) {
         vp->dword = D_Kywdsubj;
         VarLoc(*vp) = &k_subject;
         return Succeeded;
         }
      else if (strcmp(s,"&trace") == 0) {
         vp->dword = D_Kywdint;
         VarLoc(*vp) = &kywd_trc;
         return Succeeded;
         }

#ifdef FncTrace
      else if (strcmp(s,"&ftrace") == 0) {
         vp->dword = D_Kywdint;
         VarLoc(*vp) = &kywd_ftrc;
         return Succeeded;
         }
#endif                                  /* FncTrace */

      else if (strcmp(s,"&dump") == 0) {
         vp->dword = D_Kywdint;
         VarLoc(*vp) = &kywd_dmp;
         return Succeeded;
         }
#ifdef Graphics
      else if (strcmp(s,"&window") == 0) {
         vp->dword = D_Kywdwin;
         VarLoc(*vp) = &(kywd_xwin[XKey_Window]);
         return Succeeded;
         }
#endif                                  /* Graphics */

#ifdef MultiProgram
      else if (strcmp(s,"&eventvalue") == 0) {
         vp->dword = D_Var;
         VarLoc(*vp) = (dptr)&(curpstate->eventval);
         return Succeeded;
         }
      else if (strcmp(s,"&eventsource") == 0) {
         vp->dword = D_Var;
         VarLoc(*vp) = (dptr)&(curpstate->eventsource);
         return Succeeded;
         }
      else if (strcmp(s,"&eventcode") == 0) {
         vp->dword = D_Var;
         VarLoc(*vp) = (dptr)&(curpstate->eventcode);
         return Succeeded;
         }
#endif                                  /* MultiProgram */

      else return Failed;
      }

   /*
    * Look for the variable the name with the local identifiers,
    *  parameters, and static names in each Icon procedure frame on the
    *  stack. If not found among the locals, check the global variables.
    *  If a variable with name is found, variable() returns a variable
    *  descriptor that points to the corresponding value descriptor.
    *  If no such variable exits, it fails.
    */

#if !COMPILER
   /*
    *  If no procedure has been called (as can happen with icon_call(),
    *  don't try to find local identifier.
    */
   if (pfp == NULL)
      goto glbvars;
#endif                                  /* !COMPILER */

   dp = glbl_argp;
#if COMPILER
   bp = PFDebug(*pfp)->proc;  /* get address of procedure block */
#else                                   /* COMPILER */
   bp = &(BlkLoc(*dp)->Proc);           /* get address of procedure block */

   if (bp->title != T_Proc) {
      if (value_tmp.dword == D_Proc) {
         bp = (struct b_proc *)BlkLoc(value_tmp);
         }
      }
#endif                                  /* COMPILER */

   np = bp->lnames;             /* Check the formal parameter names. */

   for (i = abs((int)bp->nparam); i > 0; i--) {
#if COMPILER
      if (eq(&sdp, np) == 1) {
#else                                   /* COMPILER */
      dp++;

      if (strcmp(s,StrLoc(*np)) == 0) {
#endif                                  /* COMPILER */
         vp->dword = D_Var;
         VarLoc(*vp) = (dptr)dp;
         return ParamName;
         }
      np++;
#if COMPILER
      dp++;
#endif                                  /* COMPILER */
      }

#if COMPILER
   dp = &pfp->t.d[0];
#else                                   /* COMPILER */
   dp = &fp->pf_locals[0];
#endif                                  /* COMPILER */

   for (i = (int)bp->ndynam; i > 0; i--) { /* Check the local dynamic names. */
#if COMPILER
         if (eq(&sdp, np)) {
#else                                   /* COMPILER */
         if (strcmp(s,StrLoc(*np)) == 0) {
#endif                                  /* COMPILER */
            vp->dword = D_Var;
            VarLoc(*vp) = (dptr)dp;
            return LocalName;
            }
         np++;
         dp++;
         }

   dp = &statics[bp->fstatic]; /* Check the local static names. */
   for (i = (int)bp->nstatic; i > 0; i--) {
#if COMPILER
         if (eq(&sdp, np)) {
#else                                   /* COMPILER */
         if (strcmp(s,StrLoc(*np)) == 0) {
#endif                                  /* COMPILER */
            vp->dword = D_Var;
            VarLoc(*vp) = (dptr)dp;
            return StaticName;
            }
         np++;
         dp++;
         }

#if COMPILER
   for (i = 0; i < n_globals; ++i) {
      if (eq(&sdp, &gnames[i])) {
         vp->dword = D_Var;
         VarLoc(*vp) = (dptr)&globals[i];
         return GlobalName;
         }
      }
#else                                   /* COMPILER */
glbvars:
   dp = globals;        /* Check the global variable names. */
   np = gnames;
   while (dp < eglobals) {
      if (strcmp(s,StrLoc(*np)) == 0) {
         vp->dword    =  D_Var;
         VarLoc(*vp) =  (dptr)(dp);
         return GlobalName;
         }
      np++;
      dp++;
      }
#endif                                  /* COMPILER */
   return Failed;
   }

/*
 * hash - compute hash value of arbitrary object for table and set accessing.
 */

uword hash(dptr dp)
   {
   register char *s;
   register uword i;
   register word j, n;
   register unsigned int *bitarr;
   double r;

   if (Qual(*dp)) {
   hashstring:
      /*
       * Compute the hash value for the string based on a scaled sum
       *  of its first and last several characters, plus its length.
       *  Loops are unrolled.
       */
      i = 0;
      s = StrLoc(*dp);
      n = StrLen(*dp);

      switch(n){
      case 20:  i ^= (i << 7)^(*s++)^(i >> 3);
      case 19:  i ^= ~(i << 11)^(*s++)^(i >> 5);
      case 18:  i ^= (i << 7)^(*s++)^(i >> 3);
      case 17:  i ^= ~(i << 11)^(*s++)^(i >> 5);
      case 16:  i ^= (i << 7)^(*s++)^(i >> 3);
      case 15:  i ^= ~(i << 11)^(*s++)^(i >> 5);
      case 14:  i ^= (i << 7)^(*s++)^(i >> 3);
      case 13:  i ^= ~(i << 11)^(*s++)^(i >> 5);
      case 12:  i ^= (i << 7)^(*s++)^(i >> 3);
      case 11:  i ^= ~(i << 11)^(*s++)^(i >> 5);
      case 10:  i ^= (i << 7)^(*s++)^(i >> 3);
      case 9:   i ^= ~(i << 11)^(*s++)^(i >> 5);
      case 8:   i ^= (i << 7)^(*s++)^(i >> 3);
      case 7:   i ^= ~(i << 11)^(*s++)^(i >> 5);
      case 6:   i ^= (i << 7)^(*s++)^(i >> 3);
      case 5:   i ^= ~(i << 11)^(*s++)^(i >> 5);
      case 4:   i ^= (i << 7)^(*s++)^(i >> 3);
      case 3:   i ^= ~(i << 11)^(*s++)^(i >> 5);
      case 2:   i ^= (i << 7)^(*s++)^(i >> 3);
      case 1:   i ^= ~(i << 11)^(*s++)^(i >> 5);
      case 0:   break;
      default:

         i ^= (i << 7)^(*s++)^(i >> 3);
         i ^= ~(i << 11)^(*s++)^(i >> 5);
         i ^= (i << 7)^(*s++)^(i >> 3);
         i ^= ~(i << 11)^(*s++)^(i >> 5);
         i ^= (i << 7)^(*s++)^(i >> 3);
         i ^= ~(i << 11)^(*s++)^(i >> 5);
         i ^= (i << 7)^(*s++)^(i >> 3);
         i ^= ~(i << 11)^(*s++)^(i >> 5);
         i ^= (i << 7)^(*s++)^(i >> 3);
         i ^= ~(i << 11)^(*s++)^(i >> 5);

         s += n - 20;

         i ^= (i << 7)^(*s++)^(i >> 3);
         i ^= ~(i << 11)^(*s++)^(i >> 5);
         i ^= (i << 7)^(*s++)^(i >> 3);
         i ^= ~(i << 11)^(*s++)^(i >> 5);
         i ^= (i << 7)^(*s++)^(i >> 3);
         i ^= ~(i << 11)^(*s++)^(i >> 5);
         i ^= (i << 7)^(*s++)^(i >> 3);
         i ^= ~(i << 11)^(*s++)^(i >> 5);
         i ^= (i << 7)^(*s++)^(i >> 3);
         i ^= ~(i << 11)^(*s++)^(i >> 5);
         }
      i += n;
      }

   else {

      switch (Type(*dp)) {
         /*
          * The hash value of an integer is itself times eight times the golden
          *  ratio.  We do this calculation in fixed point.  We don't just use
          *  the integer itself, for that would give bad results with sets
          *  having entries that are multiples of a power of two.
          */
         case T_Integer:
            i = (13255 * (uword)IntVal(*dp)) >> 10;
            break;

#ifdef LargeInts
         /*
          * The hash value of a bignum is based on its length and its
          *  most and least significant digits.
          */
         case T_Lrgint:
            {
            struct b_bignum *b = BlkD(*dp, Lrgint);

            i = ((b->lsd - b->msd) << 16) ^
                (b->digits[b->msd] << 8) ^ b->digits[b->lsd];
            }
            break;
#endif                                  /* LargeInts */

         /*
          * The hash value of a real number is itself times a constant,
          *  converted to an unsigned integer.  The intent is to scramble
          *  the bits well, in the case of integral values, and to scale up
          *  fractional values so they don't all land in the same bin.
          *  The constant below is 32749 / 29, the quotient of two primes,
          *  and was observed to work well in empirical testing.
          */
         case T_Real:
            GetReal(dp,r);
            i = r * 1129.27586206896558;
            break;

         /*
          * The hash value of a cset is based on a convoluted combination
          *  of all its bits.
          */
         case T_Cset:
            i = 0;
            bitarr = BlkD(*dp,Cset)->bits + CsetSize - 1;
            for (j = 0; j < CsetSize; j++) {
               i += *bitarr--;
               i *= 37;                 /* better distribution */
               }
            i %= 1048583;               /* scramble the bits */
            break;

         /*
          * The hash value of a list, set, table, or record is its id,
          *   hashed like an integer.
          */
         case T_List:
            i = (13255 * BlkD(*dp,List)->id) >> 10;
            break;

         case T_Set:
            i = (13255 * BlkD(*dp,Set)->id) >> 10;
            break;

         case T_Table:
            i = (13255 * BlkD(*dp,Table)->id) >> 10;
            break;

         case T_Record:
            i = (13255 * BlkD(*dp,Record)->id) >> 10;
            break;

         case T_Proc:
            dp = &(BlkD(*dp,Proc)->pname);
            goto hashstring;

         default:
            /*
             * For other types, use the type code as the hash
             *  value.
             */
            i = Type(*dp);
            break;
         }
      }

   return i;
   }


#define StringLimit     16              /* limit on length of imaged string */
#define ListLimit        6              /* limit on list items in image */

/*
 * outimage - print image of *dp on file f.  If noimage is nonzero,
 *  fields of records will not be imaged.
 */

 void outimage(FILE *f, dptr dp, int noimage)
   {
   register word i, j;
   register char *s;
   register union block *bp;
   char *type, *csn;
   FILE *fd;
   struct descrip q;
   double rresult;
   tended struct descrip tdp;

   type_case *dp of {
      string: {
         /*
          * *dp is a string qualifier.  Print StringLimit characters of it
          *  using printimage and denote the presence of additional characters
          *  by terminating the string with "...".
          */
         i = StrLen(*dp);
         s = StrLoc(*dp);
         j = Min(i, StringLimit);
#ifdef UniconUnicode
         /* those of a tagged string can be longer than a byte */
         if (IsUniQual(*dp)) {
            int k;
            for (j = k = 0; k < StringLimit && j < i; k++)
               j += uq_char_width((unsigned char *)s + j, i - j);
            }
#endif                                  /* UniconUnicode */
         i -= j;
         putc('"', f);
         while (j-- > 0)
            printimage(f, *s++, '"');
         if (i > 0)
            fprintf(f, "...");
         putc('"', f);
         }

      null:
         fprintf(f, "&null");

      integer:

#ifdef LargeInts
         if (Type(*dp) == T_Lrgint)
            bigprint(f, dp);
         else
#endif                                  /* LargeInts */
#ifdef LongLongWord
            fprintf(f, "%lld", (word)IntVal(*dp));
#else                                   /* LongLongWord */
            fprintf(f, "%ld", (long)IntVal(*dp));
#endif                                  /* LongLongWord */

      real: {
         char s[30];
         struct descrip rd;

         GetReal(dp,rresult);
         rtos(rresult, &rd, s);
         fprintf(f, "%s", StrLoc(rd));
         }

      cset: {
         /*
          * Check for a predefined cset; use keyword name if found.
          */
         if ((csn = csname(dp)) != NULL) {
            fprintf(f, "%s", csn);
            return;
            }
         /*
          * Use printimage to print each character in the cset.  Follow
          *  with "..." if the cset contains more than StringLimit
          *  characters.
          */
         j = StringLimit;
#ifdef UniconUnicode
         /*
          * A tagged cset lists its members as UTF-8, escaped byte by
          *  byte like a tagged string.
          */
         if (BlkD(*dp,Cset)->tag & Cs_Uni) {
            unsigned int cp;
            char ub[4];
            int k, nb;
            struct cs_iter it = {BlkD(*dp,Cset), 0, -1, 0};
            /*
             * Past half the codepoint space, show it as the complement
             *  of its non-members, which evaluates back to the same set.
             */
            if (cssize(dp) > (CsMaxCp + 1) / 2) {
               it.inv = 1;
               fprintf(f, "~unicode(");
               }
            putc('\'', f);
            while (cs_next(&it, &cp)) {
               if (j-- <= 0) {
                  fprintf(f, "...");
                  break;
                  }
               nb = uq_encode(cp, ub);
               for (k = 0; k < nb; k++)
                  printimage(f, (unsigned char)ub[k], '\'');
               }
            putc('\'', f);
            if (it.inv)
               putc(')', f);
            return;
            }
#endif                                  /* UniconUnicode */
         putc('\'', f);
         for (i = 0; i < 256; i++) {
            if (Testb(i, *dp)) {
               if (j-- <= 0) {
                  fprintf(f, "...");
                  break;
                  }
               printimage(f, (int)i, '\'');
               }
            }
         putc('\'', f);
         }

      file: {
         /*
          * Check for distinguished files by looking at the address of
          *  of the object to image.  If one is found, print its name.
          */
         if ((fd = BlkD(*dp,File)->fd.fp) == stdin)
            fprintf(f, "&input");
         else if (fd == stdout)
            fprintf(f, "&output");
         else if (fd == stderr)
            fprintf(f, "&errout");
         else {
            /*
             * The file isn't a special one, just print "file(name)".
             */
            i = file_fname_nulen(StrLoc(BlkLoc(*dp)->File.fname),
                                 StrLen(BlkD(*dp,File)->fname));
            s = StrLoc(BlkLoc(*dp)->File.fname);
#ifdef PosixFns
            if (BlkLoc(*dp)->File.status & Fs_Socket) {
               fprintf(f, "inet(");
               }
            else
            if (BlkLoc(*dp)->File.status & Fs_Directory) {
               fprintf(f, "directory(");
               }
            else
#endif
#ifdef Dbm
            if(BlkLoc(*dp)->File.status & Fs_Dbm) {
               fprintf(f, "dbmfile(");
               }
            else
#endif
#ifdef Graphics
            if (BlkLoc(*dp)->File.status & Fs_Window) {
               if ((BlkLoc(*dp)->File.status != Fs_Window) && /* window open?*/
                  (s = BlkLoc(*dp)->File.fd.wb->window->windowlabel)) {
                  i = strlen(s);
                  fprintf(f, "window_%d:%d(",
                       BlkLoc(*dp)->File.fd.wb->window->serial,
                       BlkLoc(*dp)->File.fd.wb->context->serial
                       );
                  }
               else {
                  i = 0;
                  fprintf(f, "window_-1:-1(");
                 }
               }
            else
#endif                                  /* Graphics */
#ifdef Messaging
            if (BlkD(*dp,File)->status & Fs_Messaging) {
               struct MFile *mf = BlkLoc(*dp)->File.fd.mf;
               fprintf(f, "message(");
               if (mf && mf->resp && mf->resp->msg != NULL) {
                  fprintf(f, "[%d:%s]", mf->resp->sc, mf->resp->msg);
                  }
               }
            else
#endif                                  /* Messaging */
               fprintf(f, "file(");
            while (i-- > 0)
               printimage(f, *s++, '\0');
            putc(')', f);
            }
         }

      proc: {
         /*
          * Produce one of:
          *  "procedure name"
          *  "function name"
          *  "record constructor name"
          *  "class constructor name"
          *
          * Note that the number of dynamic locals is used to determine
          *  what type of "procedure" is at hand.
          */
         i = StrLen(BlkD(*dp,Proc)->pname);
         s = StrLoc(BlkLoc(*dp)->Proc.pname);
         switch ((int)BlkLoc(*dp)->Proc.ndynam) {
            default:  type = "procedure"; break;
            case -1:  type = "function"; break;
            case -2:  type = "record constructor"; break;
            case -3:  type = "class constructor"; break;
            }
         fprintf(f, "%s ", type);
         while (i-- > 0)
            printimage(f, *s++, '\0');
         }

      list: {
         /*
          * listimage does the work for lists.
          */
         listimage(f, BlkD(*dp, List), noimage);
         }

      table: {
         /*
          * Print "table_m(n)" where n is the size of the table.
          */
         fprintf(f, "table_%ld(%ld)", (long)BlkD(*dp,Table)->id,
            (long)BlkLoc(*dp)->Table.size);
         }

      set: {
        /*
         * print "set_m(n)" where n is the cardinality of the set
         */
        fprintf(f,"set_%ld(%ld)",(long)BlkD(*dp,Set)->id,
           (long)BlkLoc(*dp)->Set.size);
        }

      record: {
         int is_obj = 0;
         /*
          * If noimage is nonzero, print "record(n)" where n is the
          *  number of fields in the record.  If noimage is zero, print
          *  the image of each field instead of the number of fields.
          */
         bp = BlkLoc(*dp);
         i = StrLen(Blk(Blk(bp,Record)->recdesc,Proc)->recname);
         s = StrLoc(bp->Record.recdesc->Proc.recname);
         j = Blk(Blk(bp,Record)->recdesc,Proc)->nfields;

#if COMPILER
         /*
          * The compiler marks no object; its instance record is named
          *  for the class and "__state", and has no __s or __m field.
          */
         if (i > 7 && strncmp(s + i - 7, "__state", 7) == 0) {
            char *__stateloc;
            is_obj = 1;
#else                                   /* COMPILER */
         if((j>0) && (bp == (Blk(bp,Record)->fields[0]).vword.bptr) &&
            !strcmp(StrLoc(Blk(Blk(bp,Record)->recdesc,Proc)->lnames[0]),
                    "__s")) {
            char *__stateloc;
            is_obj = 2;
#endif                                  /* COMPILER */
            if ((__stateloc = strstr(s, "__state")) != NULL) {
               while (s != __stateloc) {
                  printimage(f, *s++, '\0'); i--; }
               s += 7; i -= 7;
               }
            while (i-- > 0)
               printimage(f, *s++, '\0');
            }
         else {
            fprintf(f, "record ");
         while (i-- > 0)
            printimage(f, *s++, '\0');
            }
         fprintf(f, "_%ld", (long)Blk(bp,Record)->id);

         if (f != stderr) {
            if (j <= 0)
               fprintf(f, "()");
            else if (noimage > 0)
               fprintf(f, "(%ld)", (long)j);
            else {
               putc('(', f);
               /* skip an interpreted object's __s and __m fields */
               i = is_obj == 2 ? 2 : 0;
               /* if we have any fields at all... */
               if (i < j) {
                  for (;;) {
                     outimage(f, &Blk(bp,Record)->fields[i], noimage + 1);
                     if (++i >= j)
                        break;
                     putc(',', f);
                     }
                  }
               putc(')', f);
               }
            }
         }

      coexpr: {
         struct b_coexpr *cp = BlkD(*dp, Coexpr);
#ifdef Concurrent
         if (IS_TS_THREAD(cp->status))
            fprintf(f, "thread_%ld(%ld)", (long) cp->id, (long) cp->size);
         else
#endif                                  /* Concurrent */
            fprintf(f, "co-expression_%ld(%ld)", (long) cp->id, (long) cp->size);
         }

      tvsubs: {
         /*
          * Produce "v[i+:j] = value" where v is the image of the variable
          *  containing the substring, i is starting position of the substring
          *  j is the length, and value is the string v[i+:j].  If the length
          *  (j) is one, just produce "v[i] = value".
          */
         bp = BlkLoc(*dp);
         dp = VarLoc(Blk(bp,Tvsubs)->ssvar);
         if (is:kywdsubj(bp->Tvsubs.ssvar)) {
            fprintf(f, "&subject");
            fflush(f);
            }
         else {
            dp = (dptr)((word *)dp + Offset(Blk(bp,Tvsubs)->ssvar));
            outimage(f, dp, noimage);
            }

         if (bp->Tvsubs.sslen == 1)

#if EBCDIC != 1
            fprintf(f, "[%ld]", (long)Blk(bp,Tvsubs)->sspos);
#else                                   /* EBCDIC != 1 */

            fprintf(f, "$<%ld$>", (long)Blk(bp,Tvsubs)->sspos);
#endif                                  /* EBCDIC != 1 */

         else

#if EBCDIC != 1
            fprintf(f, "[%ld+:%ld]", (long)Blk(bp,Tvsubs)->sspos,

#else                                   /* EBCDIC != 1 */
            fprintf(f, "$<%ld+:%ld$>", (long)Blk(bp,Tvsubs)->sspos,
#endif                                  /* EBCDIC != 1 */

               (long)Blk(bp,Tvsubs)->sslen);

         if (Qual(*dp)) {
            if (Blk(bp,Tvsubs)->sspos + Blk(bp,Tvsubs)->sslen - 1 >StrLen(*dp))
               return;
            MakeStr(StrLoc(*dp) + bp->Tvsubs.sspos - 1, bp->Tvsubs.sslen, &q);
            fprintf(f, " = ");
            outimage(f, &q, noimage);
            }
        }

      tvtbl: {
         /*
          * produce "t[s]" where t is the image of the table containing
          *  the element and s is the image of the subscript.
          */
         bp = BlkLoc(*dp);
#ifdef Dbm
         if (BlkType(bp) == T_File)
            tdp.dword = D_File;
         else
#endif                                  /* Dbm */
            tdp.dword = D_Table;
         BlkLoc(tdp) = Blk(bp,Tvtbl)->clink;
         outimage(f, &tdp, noimage);

#if EBCDIC != 1
         putc('[', f);
#else                                   /* EBCDIC != 1 */
         putc('$', f);
         putc('<', f);
#endif                                  /* EBCDIC != 1 */

         outimage(f, &(bp->Tvtbl.tref), noimage);

#if EBCDIC != 1
         putc(']', f);
#else                                   /* EBCDIC != 1 */
         putc('$', f);
         putc('>', f);
#endif                                  /* EBCDIC != 1 */
         }

      kywdint: {
         if (VarLoc(*dp) == &kywd_ran)
            fprintf(f, "&random = ");
         else if (VarLoc(*dp) == &kywd_trc)
            fprintf(f, "&trace = ");

#ifdef FncTrace
         else if (VarLoc(*dp) == &kywd_ftrc)
            fprintf(f, "&ftrace = ");
#endif                                  /* FncTrace */

         else if (VarLoc(*dp) == &kywd_dmp)
            fprintf(f, "&dump = ");
         else if (VarLoc(*dp) == &kywd_err)
            fprintf(f, "&error = ");
         outimage(f, VarLoc(*dp), noimage);
         }

      kywdevent: {
#ifdef MultiProgram
         if (VarLoc(*dp) == &curpstate->eventsource)
            fprintf(f, "&eventsource = ");
         else if (VarLoc(*dp) == &curpstate->eventcode)
            fprintf(f, "&eventcode = ");
         else if (VarLoc(*dp) == &curpstate->eventval)
            fprintf(f, "&eventval = ");
#endif                                  /* MultiProgram */
         outimage(f, VarLoc(*dp), noimage);
         }

      kywdstr: {
         outimage(f, VarLoc(*dp), noimage);
         }

      kywdpos: {
         fprintf(f, "&pos = ");
         outimage(f, VarLoc(*dp), noimage);
         }

      kywdsubj: {
         fprintf(f, "&subject = ");
         outimage(f, VarLoc(*dp), noimage);
         }
      kywdwin: {
         fprintf(f, "&window = ");
         outimage(f, VarLoc(*dp), noimage);
         }

      default: {
         if (is:variable(*dp)) {
            /*
             * *d is a variable.  Print "variable =", dereference it, and
             *  call outimage to handle the value.
             */
            fprintf(f, "(variable = "); fflush(f);

            /* weird special cases for arrays, which are the only "variable"
             * descriptors that do not point at a variable descriptor.
             */
            if (Offset(*dp) &&
                (((struct b_intarray *)VarLoc(*dp))->title == T_Intarray ||
                 ((struct b_realarray *)VarLoc(*dp))->title == T_Realarray)) {
               struct descrip v;
               deref(dp, &v);
               outimage(f, &v, noimage);
               }
            else {
               dp = (dptr)((word *)VarLoc(*dp) + Offset(*dp));
               outimage(f, dp, noimage);
               }
            putc(')', f);
            }
         else if (Type(*dp) == T_External)
            fprintf(f, "external(%ld)",(long int)(BlkD(*dp,External)->blksize));
         else if (Type(*dp) <= MaxType)
            fprintf(f, "%s", blkname[Type(*dp)]);
         else
            syserr("outimage: unknown type");
         }
      }
   }

/*
 * printimage - print character c on file f using escape conventions
 *  if c is unprintable, '\', or equal to q.
 */

static void printimage(FILE *f, int c, int q)
   {
   if (printable(c)) {
      /*
       * c is printable, but special case ", ', and \.
       */
      switch (c) {
         case '"':
            if (c != q) goto deflt;
            fprintf(f, "\\\"");
            return;
         case '\'':
            if (c != q) goto deflt;
            fprintf(f, "\\'");
            return;
         case '\\':
            fprintf(f, "\\\\");
            return;
         default:
         deflt:
            putc(c, f);
            return;
         }
      }

   /*
    * c is some sort of unprintable character.  If it one of the common
    *  ones, produce a special representation for it, otherwise, produce
    *  its hex value.
    */
   switch (c) {
      case '\b':                        /* backspace */
         fprintf(f, "\\b");
         return;

#if !EBCDIC
      case '\177':                      /* delete */
#else                                   /* !EBCDIC */
      case '\x07':
#endif                                  /* !EBCDIC */

         fprintf(f, "\\d");
         return;
#if !EBCDIC
      case '\33':                       /* escape */
#else                                   /* !EBCDIC */
      case '\x27':
#endif                                  /* !EBCDIC */
         fprintf(f, "\\e");
         return;
      case '\f':                        /* form feed */
         fprintf(f, "\\f");
         return;
      case LineFeed:                    /* new line */
         fprintf(f, "\\n");
         return;

#if EBCDIC == 1
      case '\x25':                      /* EBCDIC line feed */
         fprintf(f, "\\l");
         return;
#endif                                  /* EBCDIC == 1 */

      case CarriageReturn:              /* carriage return */
         fprintf(f, "\\r");
         return;
      case '\t':                        /* horizontal tab */
         fprintf(f, "\\t");
         return;
      case '\13':                       /* vertical tab */
         fprintf(f, "\\v");
         return;
      default:                          /* hex escape sequence */
         fprintf(f, "\\x%02x", ToAscii(c & 0xff));
         return;
      }
   }

/*
 * listimage - print an image of a list.
 */

 static void listimage(FILE *f, struct b_list *lp, int noimage)
   {
   register word i, j;
   word size, count;

   size = lp->size;

   if (noimage > 0 && size > 0) {
      /*
       * Just give indication of size if the list isn't empty.
       */
      fprintf(f, "list_%ld(%ld)", (long)lp->id, (long)size);
      return;
      }

   /*
    * Print [e1,...,en] on f.  If more than ListLimit elements are in the
    *  list, produce the first ListLimit/2 elements, an ellipsis, and the
    *  last ListLimit elements.
    */

#if EBCDIC != 1
   fprintf(f, "list_%ld = [", (long)lp->id);
#else                                   /* EBCDIC != 1 */
   fprintf(f, "list_%ld = $<", (long)lp->id);
#endif                          /* EBCDIC != 1 */

   if (lp->listtail!=NULL){
      register struct b_lelem *bp = (struct b_lelem *) lp->listhead;
      count = 1;
      i = 0;
      if (size > 0) {
         for (;;) {
            if (++i > bp->nused) {
               i = 1;
               bp = (struct b_lelem *) bp->listnext;
               }
            if (count <= ListLimit/2 || count > size - ListLimit/2) {
               j = bp->first + i - 1;
               if (j >= bp->nslots)
                  j -= bp->nslots;
               outimage(f, &bp->lslots[j], noimage+1);
               if (count >= size)
                  break;
               putc(',', f);
               }
            else if (count == ListLimit/2 + 1)
               fprintf(f, "...,");
            count++;
            }
         }
      }
#ifdef Arrays
   else if (ArrKind(lp->listhead) != 0) {
      tended struct descrip d;
      tended struct b_list *tlp = lp;

      for (i=0;i<size;i++) {
         if (i < ListLimit/2 || i >= size - ListLimit/2) {
            if (arr_get(tlp->listhead, i, &d))
               d = nulldesc;
            outimage(f, &d, noimage+1);
            if (i < size-1)
               putc(',', f);
            }
         else if (i == ListLimit/2){
            fprintf(f, "...,");
            i=size-ListLimit/2-1;
            }
         }
      }
   else if (BlkType(lp->listhead) ==T_Realarray){
      tended struct descrip d;
#ifndef DescriptorDouble
      tended struct b_real *rblk = alcreal(0.0);
#endif                                  /* DescriptorDouble */
      /* probably need to worry about the following pointer*/
      register struct b_realarray *ap = (struct b_realarray *) lp->listhead;

#ifdef DescriptorDouble
      d.vword.realval = 0.0;
#else                                   /* DescriptorDouble */
      d.vword.bptr = (union block *) rblk;
#endif                                  /* DescriptorDouble */
      d.dword = D_Real;

      for (i=0;i<size;i++) {
         if (i < ListLimit/2 || i >= size - ListLimit/2) {
#ifdef DescriptorDouble
            d.vword.realval = ap->a[i];
#else                                   /* DescriptorDouble */
            rblk->realval = ap->a[i];
#endif                                  /* DescriptorDouble */
            outimage(f, &d , noimage+1);
            if (i < size-1)
               putc(',', f);
            }
         else if (i == ListLimit/2){
            fprintf(f, "...,");
            i=size-ListLimit/2-1;
            }
         } /* for*/
      }
   else if (BlkType(lp->listhead) ==T_Intarray){
      register struct b_intarray *ap = (struct b_intarray *) lp->listhead;

      for (i=0;i<size;i++) {
         if (i < ListLimit/2 || i >= size - ListLimit/2) {
            fprintf(f, "%ld" , (long int) (ap->a[i]));
            if (i < size-1)
               putc(',', f);
            }
         else if (i == ListLimit/2){
            fprintf(f, "...,");
            i=size-ListLimit/2-1;
            }
         } /* for */
      }
#endif                                          /* Arrays */

#if EBCDIC != 1
   putc(']', f);
#else                                   /* EBCDIC != 1 */
   putc('$', f);
   putc('>', f);
#endif                                  /* EBCDIC != 1 */

   }

/*
 * qsearch(key,base,nel,width,compar) - binary search
 *
 *  A binary search routine with arguments similar to qsort(3).
 *  Returns a pointer to the item matching "key", or NULL if none.
 *  Based on Bentley, CACM 28,7 (July, 1985), p. 676.
 */

 char * qsearch (char * key, char * base, int nel, int width,
                 int (*compar)(char *, char *))
{
    int l, u, m, r;
    char * a;

    l = 0;
    u = nel - 1;
    while (l <= u) {
        m = (l + u) / 2;
        a = (char *) ((char *) base + width * m);
        r = compar (a, key);
        if (r < 0)
            l = m + 1;
        else if (r > 0)
            u = m - 1;
        else
            return a;
    }
    return 0;
}

#if !COMPILER
/*
 * qtos - convert a qualified string named by *dp to a C-style string.
 *  Put the C-style string in sbuf if it will fit, otherwise put it
 *  in the string region.
 */

 int qtos(dptr dp, char *sbuf)
   {
   register word slen;
   register char *c, *s;
   CURTSTATE();

   c = StrLoc(*dp);
   slen = StrLen(*dp);
   SetStrLen(*dp, slen + 1);
   if (slen >= MaxCvtLen) {
      Protect(reserve(Strings, slen+1), return RunError);
      c = StrLoc(*dp);
      if (c + slen != strfree) {
         Protect(s = alcstr(c, slen), return RunError);
         }
      else
         s = c;
      StrLoc(*dp) = s;
      Protect(alcstr("",(word)1), return RunError);
      }
   else {
      StrLoc(*dp) = sbuf;
      for ( ; slen > 0; slen--)
         *sbuf++ = *c++;
      *sbuf = '\0';
      }
   return Succeeded;
   }
#endif                                  /* !COMPILER */

#if defined(CoExpr) && defined(MultiProgram)
/*
 * parentce - the co-expression that program ps, which load() made, goes
 *  back to: the thread of its parent that runs it, or else the parent's
 *  &main.
 */
struct b_coexpr *parentce(struct progstate *ps)
{
#ifdef Concurrent
   CURTSTATE();
   struct b_coexpr *ce = curtstate->Threadblk;

   if (ce != NULL && ce->program == ps->parent)
      return ce;
#endif                                  /* Concurrent */
   return ps->parent->Mainhead;
}
#endif                                  /* CoExpr && MultiProgram */

#ifdef CoExpr
/*
 * pushact - push actvtr on the activator stack of ce
 */
int pushact(struct b_coexpr *ce, struct b_coexpr *actvtr)
{
   struct astkblk *abp = ce->es_actstk, *nabp;
   struct actrec *arp;

#ifdef MultiProgram
   if (ce->program != actvtr->program) return Succeeded;
#endif                                  /* MultiProgram */
   /*
    * If the last activator is the same as this one, just increment
    *  its count.
    */
   if (abp->nactivators > 0) {
      arp = &abp->arec[abp->nactivators - 1];
      if (arp->activator == actvtr) {
         arp->acount++;
         return Succeeded;
         }
      }
   /*
    * This activator is different from the last one.  Push this activator
    *  on the stack, possibly adding another block.
    */
   if (abp->nactivators + 1 > ActStkBlkEnts) {
      Protect(nabp = alcactiv(), fatalerr(0,NULL));
      nabp->astk_nxt = abp;
      abp = nabp;
      }
   abp->nactivators++;
   arp = &abp->arec[abp->nactivators - 1];
   arp->acount = 1;
   arp->activator = actvtr;
   ce->es_actstk = abp;

   return Succeeded;
}
#endif                                  /* CoExpr */

/*
 * popact - pop the most recent activator from the activator stack of ce
 *  and return it.
 */
struct b_coexpr *popact(struct b_coexpr *ce)
{

#ifdef CoExpr

   struct astkblk *abp = ce->es_actstk, *oabp;
   struct actrec *arp;
   struct b_coexpr *actvtr;

#ifdef MultiProgram
   /*
    * If we are trying to pop a different program, we probably shouldn't.
   if (curpstate != ce->program) {
      syserr("multiprogram disaster in popact\n");
      }
    */
#endif

   /*
    * If the current stack block is empty, pop it, unless this would leave
    * the activation stack empty and a return to a parent program in progress.
    * In that case, setting the actstk to NULL would be counterproductive.
    */
   if ((abp->nactivators == 0)
#if COMPILER
	&& 1 /* XXX prevents warning on (()) with clang */
#else
        && (abp->astk_nxt
#ifdef MultiProgram
        || !(curpstate->parent)
#endif                                  /* MultiProgram */
        )
#endif                                  /* COMPILER */
      ) {
      oabp = abp;
      ce->es_actstk = abp = abp->astk_nxt;
      free((pointer)oabp);
      }

   if (abp == NULL || abp->nactivators == 0) {
#ifdef MultiProgram
      if (curpstate->parent) {
         return parentce(curpstate);
         }
      else
#endif                                  /* MultiProgram */
      {

#ifdef Concurrent
       /*
        * if this is a thread it should exist
        * coclean calls pthread_exit() in this case.
        */
        if (IS_TS_THREAD(ce->status)){
        #ifdef CoClean
           coclean(ce);
        #endif                          /* CoClean */
           }
#endif                                  /* Concurrent */
         syserr("empty activator stack\n");
      }
   }

   /*
    * Find the activation record for the most recent co-expression.
    *  Decrement the activation count and if it is zero, pop that
    *  activation record and decrement the count of activators.
    */

   arp = &abp->arec[abp->nactivators - 1];
   actvtr = arp->activator;

/*
 *    FIXME: check if this is OK for a thread
 */
      if (--arp->acount == 0)
         abp->nactivators--;
      ce->es_actstk = abp;

   return actvtr;

#else                                   /* CoExpr */
    syserr("popact() called, but co-expressions not implemented");
#endif                                  /* CoExpr */

}

#ifdef CoExpr
/*
 * topact - return the most recent activator of ce.
 */
struct b_coexpr *topact(struct b_coexpr *ce)
{
   struct astkblk *abp = ce->es_actstk;
   CURTSTATE();

#ifdef MultiProgram
   if (ce->program == curtstate->c->program){
#endif                                  /* MultiProgram */
      if (abp != NULL && abp->nactivators == 0)
         abp = abp->astk_nxt;
      if (abp == NULL) {
         /*
          * No co-expression of its own program has activated ce, or all
          * that did have been returned to.  That is the main co-expression
          * of a loaded program: mt_activate() counts no activator for it,
          * and it returns to its parent, as popact() has it.
          */
#ifdef MultiProgram
         if (ce->program->parent != NULL)
            return parentce(ce->program);
#endif                                  /* MultiProgram */
         return ce;
         }
      return abp->arec[abp->nactivators-1].activator;
#ifdef MultiProgram
       }
    else
       return abp->arec[0].activator;
#endif                                  /* MultiProgram */
}

#ifdef DeBugIconx
/*
 * dumpact - dump an activator stack
 */
void dumpact(ce)
struct b_coexpr *ce;
{
   struct astkblk *abp = ce->es_actstk;
   struct actrec *arp;
   int i;

   if (abp)
      fprintf(stderr, "Ce %ld ", (long)ce->id);
   while (abp) {
      fprintf(stderr, "--- Activation stack block (%x) --- nact = %d\n",
         abp, abp->nactivators);
      for (i = abp->nactivators; i >= 1; i--) {
         arp = &abp->arec[i-1];
         /*for (j = 1; j <= arp->acount; j++)*/
#ifdef Concurrent
         if (IS_TS_THREAD(arp->activator->status))
            fprintf(stderr, "thread_%ld(%d)\n", (long)(arp->activator->id),
            arp->acount);
         else
#endif                                  /* Concurrent */
            fprintf(stderr, "co-expression_%ld(%d)\n", (long)(arp->activator->id),
            arp->acount);
         }
      abp = abp->astk_nxt;
      }
}
#endif                                  /* DeBugIconx */
#endif                                  /* CoExpr */

#if !COMPILER

/*
 * findline - find the source line number associated with the ipc
 */
 int findline(word *ipc_in)
{
  return findloc(ipc_in) & 65535;
}
 int findcol(word *ipc_in)
{
  return findloc(ipc_in) >> 21; /*16 changed to 21  */
}

 int findsyntax(word *ipc_in)
{
  return ((findloc(ipc_in) >> 16) & 31);
}

int findloc(word *ipc_in)
{
   uword ipc_offset;
   uword size;
   struct ipc_line *base;

   static int two = 2;  /* some compilers generate bad code for division
                           by a constant that is a power of two ... */

   if (!InRange(code,ipc_in,endcode))
      return 0;
   ipc_offset = DiffPtrs((char *)ipc_in,(char *)code);
   base = ilines;
   size = DiffPtrs((char *)elines,(char *)ilines) / sizeof(struct ipc_line);
   while (size > 1) {
      if (ipc_offset >= base[size / two].ipc_saved) {
         base = &base[size / two];
         size -= size / two;
         }
      else
         size = size / two;
      }
   /*
    * return the line component of the location (column is top 11 bits)
    */
   return (int)(base->line);
}

#ifdef MultiProgram
/*
 * A "loc" (for location) is a generalization of a line; the line number
 * table is now a table of loc's. At present these are ints containing
 * bits for <line,column,syntaxcode>.
 */

int findloc_p(word *ipc_in, struct progstate *prog)
{
   uword ipc_offset;
   uword size;
   struct ipc_line *base;

   if (!InRange(prog->Code,ipc_in,prog->Ecode))
      return 0;
   ipc_offset = DiffPtrs((char *)ipc_in,(char *)prog->Code);
   base = prog->Ilines;
   size = DiffPtrs((char *)prog->Elines,(char *)prog->Ilines) / sizeof(struct ipc_line);
   while (size > 1) {
      if (ipc_offset >= base[size / 2].ipc_saved) {
         base = &base[size / 2];
         size -= size / 2;
         }
      else
         size = size / 2;
      }
   /*
    * return the line component of the location (column is top 11 bits)
    */
   return (int)(base->line);
}
int findline_p(word *ipc_in, struct progstate *p)
{
  return findloc_p(ipc_in, p) & 65535;
}
#endif                                  /* MultiProgram */

/*
 * findipc - find the first ipc associated with a source-code line number.
 */
int findipc(int line)
{
   uword size;
   struct ipc_line *base;

   static int two = 2;  /* some compilers generate bad code for division
                           by a constant that is a power of two ... */

   base = ilines;
   size = DiffPtrs((char *)elines,(char *)ilines) / sizeof(struct ipc_line);
   while (size > 1) {
      if (line >= base[size / two].line) {
         base = &base[size / two];
         size -= size / two;
         }
      else
         size = size / two;
      }
   return base->ipc_saved;
}


/*
 * findoldipc - find the first ipc associated with a procedure frame level.
 */
 word* findoldipc(struct b_coexpr *ce, int level)
{
   struct pf_marker *fp;
#ifdef MultiProgram
   int i;
#endif                                  /* MultiProgram */
   CURTSTATE_AND_CE();

#ifdef MultiProgram
   if (BlkLoc(ce->program->tstate->K_current) != BlkLoc(k_current))
      fp = ce->es_pfp;
   else
      fp = pfp;

   i = ce->program->tstate->K_level;
   if (i<level)
      return (word*)0;
#endif                                  /* MultiProgram */

   if (level <= 0)
      return (word*)0;

   /*
    * A frame holds the ipc at which its caller called: that of level n
    * is in frame n - 1, counted from the newest.
    */
   while (fp != NULL && --level > 0)
      fp = fp->pf_pfp;

   if (fp == NULL)
      return (word*)0;
   else
      return fp->pf_ipc.opnd;
}

/*
 * hitsyntax - finds if the ipc that has an entry on the line table.
 * returns a syntax_code > 0 if it founds, otherwise it returns a zero.
 */
 int hitsyntax(word *ipc_in)
{

   int synt=0;
   uword ipc_offset;
   uword size;
   struct ipc_line *base;

   static int two = 2;  /* some compilers generate bad code for division
                           by a constant that is a power of two ... */

   if (!InRange(code,ipc_in,endcode))
      return 0;
   ipc_offset = DiffPtrs((char *)ipc_in,(char *)code);
   base = ilines;
   size = DiffPtrs((char *)elines,(char *)ilines) / sizeof(struct ipc_line);
   while (size > 1) {
      if (ipc_offset >= base[size / two].ipc_saved) {
         base = &base[size / two];
         size -= size / two;
         }
      else
         size = size / two;
      }

   if (ipc_offset == base->ipc_saved)
       synt = ((int)base->line >> 16) & 31;
   return synt;
}

/*
 * findfile - find source file name associated with the ipc
 */
char *findfile(word *ipc_in)
{
   uword ipc_offset;
   struct ipc_fname *p;

   if (!InRange(code,ipc_in,endcode))
      return "?";
   ipc_offset = DiffPtrs((char *)ipc_in,(char *)code);
   for (p = efilenms - 1; p >= filenms; p--)
      if (ipc_offset >= p->ipc_saved)
         return strcons + p->fname;
   fprintf(stderr,"bad ipc/file name table\n");
   fflush(stderr);
   c_exit(EXIT_FAILURE);
   /*NOTREACHED*/
   return 0;  /* avoid compiler warning */
}

#ifdef MultiProgram
/*
 * findfile_p - find source file name associated with the ipc, in program prog
 * rather than in curpstate.
 */
char *findfile_p(word *ipc_in, struct progstate *prog)
{
   uword ipc_offset;
   struct ipc_fname *p;

   if (!InRange(prog->Code,ipc_in,prog->Ecode))
      return "?";
   ipc_offset = DiffPtrs((char *)ipc_in,(char *)prog->Code);
   for (p = prog->Efilenms - 1; p >= prog->Filenms; p--)
      if (ipc_offset >= p->ipc_saved)
         return prog->Strcons + p->fname;
   fprintf(stderr,"bad ipc/file name table\n");
   fflush(stderr);
   c_exit(EXIT_FAILURE);
   /*NOTREACHED*/
   return 0;  /* avoid compiler warning */
}
#endif                                  /* MultiProgram */
#endif                                  /* !COMPILER */

/*
 * doimage(c,q) - allocate character c in string space, with escape
 *  conventions if c is unprintable, '\', or equal to q.
 *  Returns number of characters allocated.
 */

int doimage(int c, int q)
   {
   char cbuf[5];                        /* not static: threads share statics */

   if (printable(c)) {

      /*
       * c is printable, but special case ", ', and \.
       */
      switch (c) {
         case '"':
            if (c != q) goto deflt;
            Protect(alcstr("\\\"", (word)(2)), return RunError);
            return 2;
         case '\'':
            if (c != q) goto deflt;
            Protect(alcstr("\\'", (word)(2)), return RunError);
            return 2;
         case '\\':
            Protect(alcstr("\\\\", (word)(2)), return RunError);
            return 2;
         default:
         deflt:
            cbuf[0] = c;
            Protect(alcstr(cbuf, (word)(1)), return RunError);
            return 1;
         }
      }

   /*
    * c is some sort of unprintable character.  If it is one of the common
    *  ones, produce a special representation for it, otherwise, produce
    *  its hex value.
    */
   switch (c) {
      case '\b':                        /*         backspace    */
         Protect(alcstr("\\b", (word)(2)), return RunError);
         return 2;

#if !EBCDIC
      case '\177':                      /*      delete    */
#else                                   /* !EBCDIC */
      case '\x07':                      /*      delete    */
#endif                                  /* !EBCDIC */

         Protect(alcstr("\\d", (word)(2)), return RunError);
         return 2;

#if !EBCDIC
      case '\33':                       /*          escape       */
#else                                   /* !EBCDIC */
      case '\x27':                      /*          escape       */
#endif                                  /* !EBCDIC */

         Protect(alcstr("\\e", (word)(2)), return RunError);
         return 2;
      case '\f':                        /*         form feed    */
         Protect(alcstr("\\f", (word)(2)), return RunError);
         return 2;

#if EBCDIC == 1
      case '\x25':                      /* EBCDIC line feed */
         Protect(alcstr("\\l", (word)(2)), return RunError);
         return 2;
#endif                                  /* EBCDIC */

      case LineFeed:                    /*         new line     */
         Protect(alcstr("\\n", (word)(2)), return RunError);
         return 2;
      case CarriageReturn:              /*         return       */
         Protect(alcstr("\\r", (word)(2)), return RunError);
         return 2;
      case '\t':                        /*         horizontal tab     */
         Protect(alcstr("\\t", (word)(2)), return RunError);
         return 2;
      case '\13':                       /*          vertical tab     */
         Protect(alcstr("\\v", (word)(2)), return RunError);
         return 2;
      default:                          /*        hex escape sequence  */
         sprintf(cbuf, "\\x%02x", ToAscii(c & 0xff));
         Protect(alcstr(cbuf, (word)(4)), return RunError);
         return 4;
      }
   }

#ifdef PatternType

/*
 * Construct a pattern image of pe.  Returns Succeeded or RunError.
 * peCount helps to know whether there is a previous thing on which
 * to concatenate. pe_index aids UDB in identifying current indices.
 * stop_index is the index at which an alternate halts its recursion (to
 * prevent duplication). prev_index stores the index of the last Arbno_S
 * so we know where to halt the image recursion (avoids infinite loops)
 */
int pattern_image(union block *pe, int prev_index, dptr result,
                  int peCount, int pe_index, int stop_index)
   {
   tended union block * ep = pe;
   tended union block * r;
   tended struct descrip image;
   tended struct descrip right;
   tended struct descrip left;
   tended struct descrip arg;
   int index_image = 0;
   if (ep != NULL) {

       if(Blk(ep, Pelem)->index == pe_index)
          index_image = 1;

       switch (Blk(ep,Pelem)->pcode) {
          case PC_Alt: {
             int common_index = -1;
             arg = Blk(ep,Pelem)->parameter;
             r = (union block *)(BlkLoc(arg));

             /* Find the common index of the two sides (if there is something
              * that follow the left hand alternation)
              */

             if(Blk(ep, Pelem)->pthen != NULL)
                common_index = find_cindex(Blk(ep, Pelem)->pthen, r);

             /* Traverse through the two sides until you get to the most
              * recent common indexed element (if it exists)
              */

             if ((pattern_image(Blk(ep,Pelem)->pthen, prev_index, &left,
                                peCount, pe_index, common_index)) == RunError)
                return RunError;

             if ((pattern_image(r, prev_index, &right, peCount, pe_index,
                                common_index)) == RunError)
                return RunError;

             if(construct_image(&left, bi_pat(PI_ALT), &right, result)
                                == RunError)
                return RunError;

             construct_image(bi_pat(PI_FPAREN), result,
                             bi_pat(PI_BPAREN), result);

             /* if the most recent common element existed traverse to that
              * on the left so we can include it in our print
              */

             if(common_index != -1){
                while(Blk(Blk(ep, Pelem)->pthen, Pelem)->index != common_index)
                   ep = Blk(ep,Pelem)->pthen;
                }

             break;
             }
          case PC_Any_MF   :
          case PC_Break_MF :
          case PC_NotAny_MF:
          case PC_NSpan_MF :
          case PC_Span_MF  :
          case PC_Len_NMF  :
          case PC_Pos_NMF  :
          case PC_RPos_NMF :
          case PC_Tab_NMF  :
          case PC_RTab_NMF : {
             if ((construct_funcimage(ep, PT_MF, Blk(ep, Pelem)->pcode,
                            result, index_image)) == RunError) return RunError;
             peCount++;
             break;
             }
          case PC_Any_VF   :
          case PC_Break_VF :
          case PC_NotAny_VF:
          case PC_NSpan_VF :
          case PC_Span_VF  :
          case PC_Len_NF   :
          case PC_Pos_NF   :
          case PC_RPos_NF  :
          case PC_Tab_NF   :
          case PC_RTab_NF  : {
             if ((construct_funcimage(ep, PT_VF, Blk(ep, Pelem)->pcode,
                            result, index_image)) == RunError) return RunError;
             peCount++;
             break;
             }
          case PC_Any_VP   :
          case PC_Break_VP :
          case PC_NotAny_VP:
          case PC_NSpan_VP :
          case PC_Span_VP  :
          case PC_Len_NP   :
          case PC_Pos_NP   :
          case PC_RPos_NP  :
          case PC_Tab_NP   :
          case PC_RTab_NP  : {
             if ((construct_funcimage(ep, PT_VP, Blk(ep, Pelem)->pcode,
                            result, index_image)) == RunError) return RunError;
             peCount++;
             break;
             }
          case PC_Any_CS   :
          case PC_Break_CS :
          case PC_NotAny_CS:
          case PC_NSpan_CS :
          case PC_Span_CS  :
          case PC_Len_Nat  :
          case PC_Pos_Nat  :
          case PC_RPos_Nat :
          case PC_Tab_Nat  :
          case PC_RTab_Nat : {
             if ((construct_funcimage(ep, PT_EVAL, Blk(ep, Pelem)->pcode,
                            result, index_image)) == RunError) return RunError;
             peCount++;
             break;
             }
          case PC_BreakX_VF:
          case PC_BreakX_VP:
          case PC_BreakX_MF:
          case PC_BreakX_CS: {
             int image_case;

             if (Blk(ep, Pelem)->pcode == PC_BreakX_VF)
                image_case = PT_VF;
             else if(Blk(ep, Pelem)->pcode == PC_BreakX_VP)
                image_case = PT_VP;
             else if(Blk(ep, Pelem)->pcode == PC_BreakX_MF)
                image_case = PT_MF;
             else /* if(Blk(ep, Pelem)->pcode == PC_BreakX_CS)  <-- must always be true */
                image_case = PT_EVAL;

             if (construct_funcimage(ep, image_case, Blk(ep, Pelem)->pcode,
                             result, index_image) == RunError) return RunError;
             peCount++;
             ep = Blk(ep,Pelem)->pthen;
             if(Blk(ep, Pelem)->index + 1 == pe_index)
                construct_image(bi_pat(PI_FBRACE), result,
                                bi_pat(PI_BBRACE), result);
             break;
             }
          case PC_Arbno_S: {
             union block *arb;
             int last_index = Blk(ep, Pelem)->index;

             if (Blk(ep, Pelem)->index == prev_index) {
                *result = *bi_pat(PI_EMPTY);
                return Succeeded;
                }
             arb = (union block *) BlkLoc(Blk(ep,Pelem)->parameter);
             if (pattern_image((union block *)arb, last_index, result, 0, pe_index,
                               stop_index) == RunError) return RunError;
             if (construct_image(bi_pat(PF_Arbno), result, bi_pat(PI_BPAREN),
                                 result) == RunError) return RunError;
             if (index_image == 1)
                if (construct_image(bi_pat(PI_FBRACE), result, bi_pat(PI_BBRACE)
                                    ,result) == RunError) return RunError;
             peCount++;
             break;
             }
          case PC_Arbno_X: {
             union block *arb;
             struct b_pelem *arbParam;
             arbParam = (struct b_pelem *)BlkLoc(Blk(ep,Pelem)->parameter);
             if (arbParam->pcode == PC_R_Enter) {
                arb = arbParam->pthen;
                if (pattern_image(arb, prev_index, result, 0, pe_index, stop_index)
                    == RunError) return RunError;
                if (construct_image(bi_pat(PF_Arbno), result,
                                bi_pat(PI_BPAREN), result) == RunError)
                   return RunError;
                if (index_image == 1)
                   if (construct_image(bi_pat(PI_FBRACE), result,
                                       bi_pat(PI_BBRACE), result) == RunError)
                                       return RunError;
                }
             else {
                syserr("PC_Arbno_X whose param is not a PC_R_Enter");
                }
             peCount++;
             break;
             }
          case PC_String_VF:
          case PC_Pred_Func: {
             int pcode = Blk(ep, Pelem)->pcode;
             arg = Blk(ep,Pelem)->parameter;
             if ((arg_image(arg, pcode, PT_VF, result)) == RunError) {
                return RunError;
                }
             if (index_image == 1)
                if (construct_image(bi_pat(PI_FBRACE), result, bi_pat(PI_BBRACE),
                                    result) == RunError) return RunError;
             peCount++;
             break;
             }
          case PC_String_MF:
          case PC_Pred_MF: {
             int pcode = Blk(ep, Pelem)->pcode;
             arg = Blk(ep,Pelem)->parameter;
             if ((arg_image(arg, pcode, PT_MF, result)) == RunError)
                return RunError;
             if (index_image == 1)
                if (construct_image(bi_pat(PI_FBRACE), result, bi_pat(PI_BBRACE)                                     ,result) == RunError) return RunError;
             peCount++;
             break;
             }
          case PC_Arb_X: {
             struct b_pelem * arbY;
             AsgnCStr(*result, "Arb()");
             arbY = BlkD(Blk(ep, Pelem)->parameter, Pelem);
             if(arbY->index == pe_index) index_image = 1;
             if (index_image == 1)
                if (construct_image(bi_pat(PI_FBRACE), result, bi_pat(PI_BBRACE)
                                    ,result) == RunError) return RunError;
             peCount++;
             break;
             }
          case PC_Assign_Imm:
          case PC_Assign_OnM: {
             /*
              * consider Resolved patterns. do we need to check
              * if parameter is a string, or a variable?
              */
             tended struct descrip op;

             if (index_image == 1){
                if(Blk(ep, Pelem)->pcode == PC_Assign_OnM)
                   AsgnCStr(op, ") [-> ");
                else
                   AsgnCStr(op, ") [=> ");

                if ((construct_image(bi_pat(PI_EMPTY), &op,
                           &(Blk(ep,Pelem)->parameter), result)) ==  RunError)
                           return RunError;
                if ((construct_image(result, bi_pat(PI_BBRACE),
                                     bi_pat(PI_EMPTY), result)) ==  RunError)
                           return RunError;
                }
             else{

                if(Blk(ep, Pelem)->pcode == PC_Assign_OnM)
                   AsgnCStr(op, ") -> ");
                else
                   AsgnCStr(op, ") => ");

                if ((construct_image(&op, &(Blk(ep,Pelem)->parameter),
                                     bi_pat(PI_EMPTY), result)) ==
                    RunError) return RunError;
                   }
             peCount++;
             break;
             }
          case PC_Setcur: {
             AsgnCStr(image, " .> ");
             if ((construct_image(bi_pat(PI_EMPTY), &image,
                                     &(Blk(ep,Pelem)->parameter), result)) ==
                 RunError) return RunError;
             if (index_image == 1)
                if (construct_image(bi_pat(PI_FBRACE), result, bi_pat(PI_BBRACE)
                                    ,result) == RunError) return RunError;
             peCount++;
             break;
             }
          case PC_Bal    :
          case PC_Abort  :
          case PC_Fail   :
          case PC_Fence  :
          case PC_Rest   :
          case PC_Succeed: {
             if(Blk(ep, Pelem)->pcode == PC_Succeed)
                AsgnCStr(*result, "Succeed()");
             else if(Blk(ep, Pelem)->pcode == PC_Rest)
                AsgnCStr(*result, "Rem()");
             else if(Blk(ep, Pelem)->pcode == PC_Fence)
                AsgnCStr(*result, "Fence()");
             else if(Blk(ep, Pelem)->pcode == PC_Fail)
                AsgnCStr(*result, "Fail()");
             else if(Blk(ep, Pelem)->pcode == PC_Abort)
                AsgnCStr(*result, "Abort()");
             else if(Blk(ep, Pelem)->pcode == PC_Bal)
                AsgnCStr(*result, "Bal()");

             if (index_image == 1)
                if (construct_image(bi_pat(PI_FBRACE), result, bi_pat(PI_BBRACE)
                                    ,result) == RunError) return RunError;
             peCount++;
             break;
             }
          case PC_Rpat: {
             arg = Blk(ep,Pelem)->parameter;
             if ((arg_image(arg, -1, PT_VP, result)) == RunError)
                return RunError;
             if (index_image == 1)
                if (construct_image(bi_pat(PI_FBRACE), result, bi_pat(PI_BBRACE)
                                    ,result) == RunError) return RunError;
             peCount++;
             break;
             }
          case PC_String: {
             arg = Blk(ep,Pelem)->parameter;
             if ((construct_image(bi_pat(PI_QUOTE), &arg,
                                     bi_pat(PI_QUOTE), result)) == RunError)
                                        return RunError;
             if (index_image == 1)
                if (construct_image(bi_pat(PI_FBRACE), result, bi_pat(PI_BBRACE)
                                    ,result) == RunError) return RunError;
             peCount++;
             break;
             }
          case PC_BreakX_X: {
             *result = *bi_pat(PI_EMPTY);
             break;
             }
          case PC_R_Enter: {
             *result = *bi_pat(PI_FPAREN);
             break;
             }
          case PC_EOP: {
            *result = emptystr;
            break;
          }
          default: {
            char buf[128];
            if (Blk(ep,Pelem)->title != T_Pelem)
              sprintf(buf, "pattern_image: bad pattern element, title %" LINTFRMT "d\n",
                      Blk(ep,Pelem)->title);
            else
              sprintf(buf, "pattern_image: bad pattern element code %" LINTFRMT "d\n",
                      Blk(ep,Pelem)->pcode);
            syserr(buf);
            }
         }
      }
   else {
      *result = *bi_pat(PI_EMPTY);
      return RunError;
      }

    /* This serves to add the implied concatenation. This checks
     * for ->, =>, .>, PC_EOP, Arbno_S's, Arbno_Y's because all of those
     * don't have implied concatenation here. Also peCount checks to see
     * if we are at the beginning of the pattern and if we are then it
     * also ignores the implied concatenation.
     */

   if ((ep = Blk(ep,Pelem)->pthen) != NULL) {

      if(Blk(ep, Pelem)->pcode == PC_Arbno_Y  ||
         Blk(ep, Pelem)->pcode == PC_EOP      ||
         Blk(ep, Pelem)->index == prev_index  ||
         Blk(ep, Pelem)->index == stop_index)
          return Succeeded;

      if ((Blk(ep,Pelem)->pcode != PC_Assign_Imm &&
           Blk(ep,Pelem)->pcode != PC_Assign_OnM &&
           Blk(ep,Pelem)->pcode != PC_Setcur) ||
           ((Blk(ep,Pelem)->pcode == PC_R_Enter) && peCount != 0)) {
          if ((StrLen(*result)>0) ||
              ((Blk(ep,Pelem)->pcode == PC_R_Enter) && peCount != 0)){
             if ((pattern_image(ep, prev_index, &image, peCount, pe_index,
                  stop_index)) == RunError) return RunError;
             if(strcmp(StrLoc(*result), "(") != 0)
                return construct_image(result, bi_pat(PI_CONCAT), &image, result);
             else
                return construct_image(result, bi_pat(PI_EMPTY), &image, result);
             }
          else return pattern_image(ep,prev_index,result,peCount,pe_index,
                                    stop_index);
          }
       else {
          if ((pattern_image(ep, prev_index, &image, peCount, pe_index,
               stop_index)) == RunError) return RunError;
          return construct_image(bi_pat(PI_EMPTY), result, &image, result);
          }
       }
   return Succeeded;
   }


/* Construct image for Pattern Function Parameters */

int arg_image(struct descrip arg, int pcode,  int type, dptr result)
   {
   tended struct descrip param = arg;

   if(!is:list(param)) {
      if(type == PT_EVAL) {   /*Parameter is a string, cset, int */
         type_case param of { /* or unevaluated variable */
            string: {
               return construct_image(bi_pat(PI_QUOTE), &param,
                                      bi_pat(PI_QUOTE), result);
               }
            cset: {
               getimage(&param, result);
               return construct_image(bi_pat(PI_EMPTY), result,
                       bi_pat(PI_EMPTY), result);
               }
            integer: {
               getimage(&param, result);
               return Succeeded;
               }
            default: {
               syserr("unexpected type in a PT_EVAL");
            }
            }
         }
      else {
         return construct_image(bi_pat(PI_BQUOTE), &param,  /*uneval var */
                                 bi_pat(PI_BQUOTE), result);
         }
      }
   else {
      struct b_list *l = (struct b_list *) BlkLoc(param);
      tended struct b_lelem *le = (struct b_lelem *) l->listhead;
      int leCurrent = 1;

      if(!is:string(le->lslots[le->first]))
         get_name(&le->lslots[le->first], result);
      else
         AsgnCStr(*result, StrLoc(le->lslots[le->first]));

      switch(type) {
      case PT_VP: { /*Parameter image is unevaluated class member */
         do {
            if (construct_image(result, bi_pat(PI_PERIOD),
                                &(le->lslots[leCurrent]), result) ==
                RunError) return RunError;
            leCurrent++;
            }
         while (leCurrent != le->nslots);
         return construct_image(bi_pat(PI_BQUOTE), result,
                                bi_pat(PI_BQUOTE), result);
         }
       case PT_MF: { /*Parameter image is unevaluated method function */
         if (construct_image(result, bi_pat(PI_PERIOD),
                             &(le->lslots[leCurrent]), result) == RunError)
            return RunError;
         leCurrent++;
         break;
         }
       case PT_VF: {
           /* Parameter image is unevaluated variable function */
         break;
         }
       default: {
         syserr("unknown pcode in arg_image()");
         break;
         }
         }

         /* There are no parameters for this function/method */

       if((type != PT_MF && (le->nslots == 1)) ||
         ((type == PT_MF) && (le->nslots == 2))) {

          if (construct_image(result, bi_pat(PI_FPAREN),
                      bi_pat(PI_BPAREN), result) == RunError)
             return RunError;

          /* if double back quote */

          if (pcode == PC_String_VF || pcode == PC_String_MF)
             construct_image(bi_pat(PI_BQUOTE), result,
                             bi_pat(PI_BQUOTE), result);

          return construct_image(bi_pat(PI_BQUOTE), result,
                                 bi_pat(PI_BQUOTE), result);
          }

        /* Attach front paren and first argument */
        /* If string then we are working with resolved copy */

       if (cnv:string(le->lslots[leCurrent], arg))
          AsgnCStr(arg, StrLoc(le->lslots[leCurrent]));
       else if (is:variable(le->lslots[leCurrent]))
          get_name(&le->lslots[leCurrent], &arg);
       else return RunError;

       if (construct_image(result, bi_pat(PI_FPAREN), &arg, result) ==
              RunError) return RunError;

       /*if (!is:string(le->lslots[leCurrent])) {
          get_name(&le->lslots[leCurrent], &arg);
          if (construct_image(result, bi_pat(PI_FPAREN), &arg, result) ==
              RunError)
             return RunError;
          }
       else {
          if (construct_image(result, bi_pat(PI_FPAREN),
                              &(le->lslots[leCurrent]), result) == RunError)
             return RunError;
          }*/

          /* attach rest of parameters for uneval method/function */

       leCurrent++;
       if (((type != PT_MF) && (le->nslots != 2)) ||
           ((type == PT_MF) && (le->nslots != 3))) {
          do {
             if(is:string(le->lslots[leCurrent]))
                AsgnCStr(arg, StrLoc(le->lslots[leCurrent]));
             else if(is:variable(le->lslots[leCurrent]))
                get_name(&le->lslots[leCurrent], &arg);
             if((construct_image(result, bi_pat(PI_COMMA), &arg,
                            result)) == RunError) return RunError;
             /*else {
                if (construct_image(result, bi_pat(PI_COMMA),
                                &(le->lslots[leCurrent]), result) == RunError)
                return RunError;
                }*/
             leCurrent++;
             }
          while (leCurrent != le->nslots);
          }
       if (construct_image(bi_pat(PI_EMPTY), result,
                               bi_pat(PI_BPAREN), result) == RunError)
          return RunError;

       /* if double back quote */

       if (pcode == PC_String_VF || pcode == PC_String_MF)
          construct_image(bi_pat(PI_BQUOTE), result,
                          bi_pat(PI_BQUOTE), result);

       if (construct_image(bi_pat(PI_BQUOTE), result,
                           bi_pat(PI_BQUOTE), result) == RunError)
          return RunError;

       return Succeeded;
       }
   }

/*
 * bi_pat() - returns a pointer to a string descriptor pattern image for
 * built-in pattern functions and operators. This subsumes get_patimage()
 * and patimg_fns[].
 */
dptr bi_pat(int what)
   {
   static struct descrip patimag[NUM_PATIMGS];
   if (!StrLen(patimag[0])) {
      MUTEX_LOCKID(MTX_PATIMG_FUNCARR);
      if (!StrLen(patimag[0])) {
         AsgnCStr(patimag[PF_Any], "Any(");
         AsgnCStr(patimag[PF_Break], "Break(");
         AsgnCStr(patimag[PF_BreakX], "Breakx(");
         AsgnCStr(patimag[PF_NotAny], "NotAny(");
         AsgnCStr(patimag[PF_NSpan], "NSpan(");
         AsgnCStr(patimag[PF_Span], "Span(");
         AsgnCStr(patimag[PF_Len], "Len(");
         AsgnCStr(patimag[PF_Pos], "Pos(");
         AsgnCStr(patimag[PF_RPos], "Rpos(");
         AsgnCStr(patimag[PF_Tab], "Tab(");
         AsgnCStr(patimag[PF_RTab], "Rtab(");
         AsgnCStr(patimag[PF_Arbno], "Arbno(");
         AsgnCStr(patimag[PI_EMPTY], "");
         AsgnCStr(patimag[PI_FPAREN], "(");
         AsgnCStr(patimag[PI_BPAREN], ")");
         AsgnCStr(patimag[PI_FBRACE], "[");
         AsgnCStr(patimag[PI_BBRACE], "]");
         AsgnCStr(patimag[PI_BQUOTE], "`");
         AsgnCStr(patimag[PI_QUOTE], "\"");
         AsgnCStr(patimag[PI_SQUOTE], "'");
         AsgnCStr(patimag[PI_COMMA], ", ");
         AsgnCStr(patimag[PI_PERIOD], ".");
         AsgnCStr(patimag[PI_CONCAT], " || ");
         AsgnCStr(patimag[PI_ALT], " .| ");
         AsgnCStr(patimag[PI_ONM], " -> ");
         AsgnCStr(patimag[PI_IMM], " => ");
         AsgnCStr(patimag[PI_SETCUR], " .> ");
         }
      MUTEX_UNLOCKID(MTX_PATIMG_FUNCARR);
      }

   if ((what < 0) || (what > NUM_PATIMGS)) {
      syserr(" illegal patimg argument");
      return NULL;
      }
   return patimag + what;
   }

/*
 * Construct a concatenation of three strings. Return Succeeded if OK.
 * Arguments MUST point at tended or static string data.
 * Result may refer to the same location as one of the parameters,
 */
int construct_image(dptr l, dptr s, dptr r, dptr result)
   {
   int i, slen = StrLen(*l) + StrLen(*s) + StrLen(*r);
   char *str, *p;
   Protect (reserve(Strings, slen), return RunError);
   p = str = alcstr(NULL, slen);
   for(i=0;i<StrLen(*l);i++) *p++ = StrLoc(*l)[i];
   for(i=0;i<StrLen(*s);i++) *p++ = StrLoc(*s)[i];
   for(i=0;i<StrLen(*r);i++) *p++ = StrLoc(*r)[i];
   MakeStr(str, slen, result);
   return Succeeded;
   }

/*
 * Construct an image for a known built-in pattern function.
 */
static int construct_funcimage(union block *pe, int aicode,
                                int bpcode, dptr result, int index)
{
   if (arg_image(Blk(pe,Pelem)->parameter, -1, aicode, result) != Succeeded)
      return RunError;

   switch (bpcode) {
      case PC_Any_MF:
      case PC_Any_VF:
      case PC_Any_VP:
      case PC_Any_CS: {
         bpcode = PF_Any;
         break;
         }
      case PC_Break_MF:
      case PC_Break_VF:
      case PC_Break_VP:
      case PC_Break_CS:  {
         bpcode = PF_Break;
         break;
         }
      case PC_NotAny_MF:
      case PC_NotAny_VF:
      case PC_NotAny_VP:
      case PC_NotAny_CS: {
         bpcode = PF_NotAny;
         break;
         }
      case PC_BreakX_MF:
      case PC_BreakX_VF:
      case PC_BreakX_VP:
      case PC_BreakX_CS: {
         bpcode = PF_BreakX;
         break;
         }
      case PC_Span_MF:
      case PC_Span_VF:
      case PC_Span_VP:
      case PC_Span_CS: {
         bpcode = PF_Span;
         break;
         }
      case PC_NSpan_MF:
      case PC_NSpan_VF:
      case PC_NSpan_VP:
      case PC_NSpan_CS:  {
         bpcode = PF_NSpan;
         break;
         }
      case PC_Len_NF:
      case PC_Len_NP:
      case PC_Len_NMF:
      case PC_Len_Nat:  {
         bpcode = PF_Len;
         break;
         }
      case PC_Pos_NF:
      case PC_Pos_NP:
      case PC_Pos_NMF:
      case PC_Pos_Nat: {
         bpcode = PF_Pos;
         break;
         }
      case PC_RPos_NF:
      case PC_RPos_NP:
      case PC_RPos_NMF:
      case PC_RPos_Nat:  {
         bpcode = PF_RPos;
         break;
         }
      case PC_Tab_NF:
      case PC_Tab_NP:
      case PC_Tab_NMF:
      case PC_Tab_Nat: {
         bpcode = PF_Tab;
         break;
         }
      case PC_RTab_NF:
      case PC_RTab_NP:
      case PC_RTab_NMF:
      case PC_RTab_Nat: {
         bpcode = PF_RTab;
         break;
         }
      default: {
         return RunError;
         }
      }

   if (construct_image(bi_pat(bpcode), result, bi_pat(PI_BPAREN),
                   result) == RunError) return RunError;
   if (index == 1)
      return construct_image(bi_pat(PI_FBRACE), result, bi_pat(PI_BBRACE),
                             result);
   else
      return Succeeded;
}

/* Alternations need to find the most recent index that is common
 * to determine where to cut off the image. The function below fills
 * an array with 1's if the index exists in the right pattern. If
 * the same index exists in the left side then that is the first
 * most common element
 */


int find_cindex(union block *l, union block *r)
{
   int pat_size = -1;
   int * pat_array;
   int i;
   union block * tmp;

   tmp = r;
   while(tmp != NULL){
      if(pat_size < Blk(tmp, Pelem)->index)
         pat_size = Blk(tmp, Pelem)->index;
      tmp = Blk(tmp, Pelem)->pthen;
      }

   tmp = l;
   while(tmp != NULL){
      if(pat_size < Blk(tmp, Pelem)->index)
         pat_size = Blk(tmp, Pelem)->index;
      tmp = Blk(tmp, Pelem)->pthen;
      }

   pat_array = (int *) malloc((pat_size + 1) * sizeof(int));

   for(i = 0; i < pat_size + 1; i++)
      pat_array[i] = 0;

   while(1){
      pat_array[Blk(r, Pelem)->index] = 1;
      if((r = Blk(r,Pelem)->pthen) == NULL)
         break;
      }

   while(1){
      if(pat_array[Blk(l, Pelem)->index] == 1){
         free(pat_array);
         return Blk(l, Pelem)->index;
         }
      if(Blk(l, Pelem)->pthen)
         l = Blk(l, Pelem)->pthen;
      else break;
      }

   free(pat_array);
   return -1;
}

#endif                                  /* PatternType */


/*
 * getimage(dp1,dp2) - return string image of object dp1 in dp2.
 */

int getimage(dptr dp1, dptr dp2)
   {
   register word len, outlen, rnlen;
   int i;
   tended char *s;
   tended struct descrip source = *dp1;    /* the source may move during gc */
   register union block *bp;
   char *type, *t, *csn;
   char sbuf[MaxCvtLen];
   FILE *fd;

   type_case source of {
      string: {
         /*
          * Form the image by putting a quote in the string space, calling
          *  doimage with each character in the string, and then putting
          *  a quote at then end. Note that doimage directly "writes"
          * (allocates) into the string region.  (Hence the indentation.)
          *  This technique is used several times in this routine.
          */
         s = StrLoc(source);
         len = StrLen(source);
         Protect (reserve(Strings, (len << 2) + 2), return RunError);
         Protect(t = alcstr("\"", (word)(1)), return RunError);
         MakeStr(t, 1, dp2);

         while (len-- > 0)
            SetStrLen(*dp2, StrLen(*dp2) + (doimage(*s++, '"')));
         Protect(alcstr("\"", (word)(1)), return RunError);
         SetStrLen(*dp2, StrLen(*dp2) + 1);
         }

      null: {
         MakeStr("&null", 5, dp2);
         }

      integer: {
#ifdef LargeInts
         if (Type(source) == T_Lrgint) {
            word slen;
            word dlen;
            struct b_bignum *blk = BlkD(source, Lrgint);

            slen = blk->lsd - blk->msd;
            dlen = slen * NB * 0.3010299956639812       /* 1 / log2(10) */
               + log((double)blk->digits[blk->msd]) * 0.4342944819032518 + 0.5;
                                                        /* 1 / ln(10) */
            if (dlen >= MaxDigits) {
               sprintf(sbuf,"integer(~10^%ld)",(long)dlen);
               len = strlen(sbuf);
               Protect(StrLoc(*dp2) = alcstr(sbuf,len), return RunError);


               SetStrLen(*dp2, len);
               }
            else bigtos(&source,dp2);
            }
         else
            cnv: string(source, *dp2);
#else                                   /* LargeInts */
         cnv:string(source, *dp2);
#endif                                  /* LargeInts */
         }

      real: {
         cnv:string(source, *dp2);
         }

      cset: {
         /*
          * Check for the value of a predefined cset; use keyword name if found.
          */
         if ((csn = csname(dp1)) != NULL) {
            MakeStr(csn, strlen(csn), dp2);
            return Succeeded;
            }
         /*
          * Otherwise, describe it in terms of the character membership.
          */

#ifdef UniconUnicode
         /*
          * A tagged cset lists its members as UTF-8, each byte imaged
          *  as in a tagged string (at most 4 image bytes per byte).
          */
         if (BlkD(source,Cset)->tag & Cs_Uni) {
            unsigned int cp;
            char ub[4];
            int k, nb;
            word need = 2, pre = 0;
            int inv = 0;
            struct cs_iter it = {BlkD(source,Cset), 0, -1, 0};
            /*
             * Past half the codepoint space, image it as the complement
             *  of its non-members, which evaluates back to the same set.
             */
            if (cssize(&source) > (CsMaxCp + 1) / 2) {
               inv = it.inv = 1;
               pre = 9;                         /* ~unicode( */
               need += pre + 1;
               }
            while (cs_next(&it, &cp))
               need += 4 * UqEncLen(cp);
            Protect (reserve(Strings, need), return RunError);
            if (inv) {
               Protect(t = alcstr("~unicode('", (word)(pre + 1)),
                       return RunError);
               }
            else
               Protect(t = alcstr("'", (word)(1)), return RunError);
            MakeStr(t, pre + 1, dp2);
            /* nothing below collects, so the block stays put */
            it.b = BlkD(source,Cset); it.c = 0; it.r = -1; it.inv = inv;
            while (cs_next(&it, &cp)) {
               nb = uq_encode(cp, ub);
               for (k = 0; k < nb; k++)
                  SetStrLen(*dp2, StrLen(*dp2) +
                            doimage((unsigned char)ub[k], '\''));
               }
            if (inv) {
               Protect(alcstr("')", (word)(2)), return RunError);
               SetStrLen(*dp2, StrLen(*dp2) + 2);
               }
            else {
               Protect(alcstr("'", (word)(1)), return RunError);
               SetStrLen(*dp2, StrLen(*dp2) + 1);
               }
            return Succeeded;
            }
#endif                                  /* UniconUnicode */
         i = BlkD(source,Cset)->size;
         if (i < 0)
            i = cssize(&source);
         i = (i << 2) + 2;
         if (i > 730) i = 730;
         Protect (reserve(Strings, i), return RunError);

         Protect(t = alcstr("'", (word)(1)), return RunError);
         MakeStr(t, 1, dp2);
         for (i = 0; i < 256; ++i)
            if (Testb(i, source))
               SetStrLen(*dp2, StrLen(*dp2) + (doimage((char)i, '\'')));
         Protect(alcstr("'", (word)(1)), return RunError);
         SetStrLen(*dp2, StrLen(*dp2) + 1);
         }

      file: {
         /*
          * Check for distinguished files by looking at the address of
          *  of the object to image.  If one is found, make a string
          *  naming it and return.
          */
         if ((fd = BlkD(source,File)->fd.fp) == stdin) {
            MakeStr("&input", 6, dp2);
            }
         else if (fd == stdout) {
            MakeStr("&output", 7, dp2);
            }
         else if (fd == stderr) {
            MakeStr("&errout", 7, dp2);
            }
         else {
            /*
             * The file is not a standard one; form a string of the form
             *  file(nm) where nm is the argument originally given to open.
             */
             char namebuf[100];         /* scratch space */
#ifdef Graphics
            if (BlkD(source,File)->status & Fs_Window) {
               if ((BlkLoc(source)->File.status != Fs_Window) &&
                  (s = BlkLoc(source)->File.fd.wb->window->windowlabel)){
                  len = strlen(s);
                  Protect (reserve(Strings, (len << 2) + 16), return RunError);
                  sprintf(sbuf, "window_%d:%d(",
                       BlkLoc(source)->File.fd.wb->window->serial,
                       BlkLoc(source)->File.fd.wb->context->serial
                       );
                  }
                else {
                  len = 0;
                  Protect (reserve(Strings, (len << 2) + 16), return RunError);
                  sprintf(sbuf, "window_-1:-1(");
                  }
               Protect(t = alcstr(sbuf, (word)(strlen(sbuf))), return RunError);
               MakeStr(t, strlen(sbuf), dp2);
               }
            else {
#endif                                  /* Graphics */
#ifdef PosixFns
               if ((BlkD(source,File)->status & Fs_Socket)
#if HAVE_LIBSSH
                   /* fd.fd is not a socket descriptor for SSH files */
                   && !(BlkD(source,File)->status & Fs_SSH)
#endif                                  /* HAVE_LIBSSH */
                   ) {
                   int sfd = file_image_sockfd(BlkD(source,File));
                   len = 0;
                   if (sfd >= 0)
                      len = sock_name(sfd,
                                    StrLoc(BlkLoc(source)->File.fname),
                                    namebuf, sizeof(namebuf));
                   if (len > 0)
                      s = namebuf;
                   else {
                      s = StrLoc(BlkD(source,File)->fname);
                      len = file_fname_nulen(s, StrLen(BlkD(source,File)->fname));
                      }
               }
               else {
#endif                                  /* PosixFns */
               s = StrLoc(BlkD(source,File)->fname);
               len = file_fname_nulen(s, StrLen(BlkD(source,File)->fname));
#ifdef PosixFns
               }
#endif                                  /* PosixFns */
               Protect (reserve(Strings, (len << 2) + 12), return RunError);
               Protect(t = alcstr("file(", (word)(5)), return RunError);
               MakeStr(t, 5, dp2);
#ifdef Graphics
             }
#endif                                  /* Graphics */
            while (len-- > 0)
               SetStrLen(*dp2, StrLen(*dp2) + (doimage(*s++, '\0')));
            Protect(alcstr(")", (word)(1)), return RunError);
            SetStrLen(*dp2, StrLen(*dp2) + 1);
            }
         }

      proc: {
         /*
          * Produce one of:
          *  "procedure name"
          *  "function name"
          *  "record constructor name"
          *  "class constructor name"
          *
          * Note that the number of dynamic locals is used to determine
          *  what type of "procedure" is at hand.
          */
         len = StrLen(BlkD(source,Proc)->pname);
         s = StrLoc(BlkLoc(source)->Proc.pname);
         Protect (reserve(Strings, len + 22), return RunError);
         switch ((int)BlkLoc(source)->Proc.ndynam) {
            default:  type = "procedure "; outlen = 10; break;
            case -1:  type = "function "; outlen = 9; break;
            case -2:  type = "record constructor "; outlen = 19; break;
            case -3:  type = "class constructor "; outlen = 18; break;
            }
         Protect(t = alcstr(type, outlen), return RunError);
         StrLoc(*dp2) = t;
         Protect(alcstr(s, len), return RunError);
         SetStrLen(*dp2, len + outlen);
         }

      list: {
         /*
          * Produce:
          *  "list_m(n)"
          * where n is the current size of the list.
          */
         bp = BlkLoc(*dp1);
         sprintf(sbuf, "list_%ld(%ld)", (long)Blk(bp,List)->id,
                 (long)Blk(bp,List)->size);
         len = strlen(sbuf);
         Protect(t = alcstr(sbuf, len), return RunError);
         MakeStr(t, len, dp2);
         }

      table: {
         /*
          * Produce:
          *  "table_m(n)"
          * where n is the size of the table.
          */
         bp = BlkLoc(*dp1);
         sprintf(sbuf, "table_%ld(%ld)", (long)Blk(bp,Table)->id,
            (long)Blk(bp,Table)->size);
         len = strlen(sbuf);
         Protect(t = alcstr(sbuf, len), return RunError);
         MakeStr(t, len, dp2);
         }

      set: {
         /*
          * Produce "set_m(n)" where n is size of the set.
          */
         bp = BlkLoc(*dp1);
         sprintf(sbuf, "set_%ld(%ld)", (long)Blk(bp,Set)->id,
                 (long)Blk(bp,Set)->size);
         len = strlen(sbuf);
         Protect(t = alcstr(sbuf,len), return RunError);
         MakeStr(t, len, dp2);
         }

      record: {
         long size;
         /*
          * o.A, o seen as its superclass A, is a record of the type
          *  stubrec; its image is that of o.
          */
         if (BlkD(source,Record)->recdesc == (union block *)stubrec) {
            tended struct descrip obj;
            obj = BlkD(source,Record)->fields[0];
            return getimage(&obj, dp2);
            }
         /*
          * Produce:
          *  "record name_m(n)" -- under construction
          * where n is the number of fields.
          */
         bp = BlkLoc(*dp1);
         size = (long)bp->Record.recdesc->Proc.nfields;
         rnlen = StrLen(Blk(Blk(bp,Record)->recdesc,Proc)->recname);
         sprintf(sbuf, "_%ld(%ld)", (long)bp->Record.id, size);
         len = strlen(sbuf);
         Protect (reserve(Strings, 7 + len + rnlen), return RunError);
         bp = BlkLoc(*dp1);             /* refresh pointer */
         /*
          * If we have an object, its size is -2 for __s and __m fields.
          * Also, drop the tedious "__state" portion of its recname.
          */
#if COMPILER
         /*
          * The compiler marks no object; its instance record is named
          *  for the class and "__state", and has no __s or __m field.
          */
         if (rnlen > 7 && strncmp(StrLoc(Blk(Blk(bp,Record)->recdesc,
               Proc)->recname) + rnlen - 7, "__state", 7) == 0) {
            char *los;                  /* location of "__state" in recname */
#else                                   /* COMPILER */
         if (Blk(Blk(bp,Record)->recdesc, Proc)->ndynam == -3) {
            char *los;                  /* location of "__state" in recname */
            size -= 2;
#endif                                  /* COMPILER */
            sprintf(sbuf, "_%ld(%ld)", (long)bp->Record.id, size);
            len= strlen(sbuf);
            los= strstr(StrLoc(Blk(bp,Record)->recdesc->Proc.recname),"__state");
            if (los == NULL)
               syserr("no __state in object's classname");
            rnlen = los - StrLoc(Blk(bp,Record)->recdesc->Proc.recname);
            Protect(t = alcstr("object ", (word)(7)), return RunError);
            }
         else {
            Protect(t = alcstr("record ", (word)(7)), return RunError);
            }
         MakeStr(t, 7, dp2);
         Protect(alcstr(StrLoc(Blk(bp,Record)->recdesc->Proc.recname),rnlen),
                    return RunError);
         SetStrLen(*dp2, StrLen(*dp2) + (rnlen));
         Protect(alcstr(sbuf, len), return RunError);
         SetStrLen(*dp2, StrLen(*dp2) + (len));
         }

      coexpr: {
         /*
          * Produce:
          *  "co-expression_m (n)"
          *  where m is the number of the co-expressions and n is the
          *  number of results that have been produced.
          */
         word numchar;

         sprintf(sbuf, "_%ld(%ld)", (long)BlkD(source,Coexpr)->id,
            (long)BlkLoc(source)->Coexpr.size);
         len = strlen(sbuf);
#ifdef Concurrent
         if (IS_TS_THREAD(BlkLoc(source)->Coexpr.status)){
            numchar = 6;
            Protect (reserve(Strings, len + numchar), return RunError);
            Protect(t = alcstr("thread", numchar), return RunError);
            }
         else
#endif                                  /* Concurrent */
            {
            numchar = 13;
            Protect (reserve(Strings, len + numchar), return RunError);
            Protect(t = alcstr("co-expression", numchar), return RunError);
            }

         StrLoc(*dp2) = t;
         Protect(alcstr(sbuf, len), return RunError);
         SetStrLen(*dp2, numchar + len);
         }

      tvmonitored:{
         /*
          * foreign monitored tapped variable
          */
         Protect(t = alcstr("Trapped_monitored", (word)(17)), return RunError);
         MakeStr(t, 17, dp2);
         }

#ifdef PatternType
      pattern: {
         /*
          * Produce:
          *  "pattern_m(n)"
          * where n is the current size of the pattern.
          */
         register union block *ep;
         tended struct descrip pimage;
         bp = BlkLoc(*dp1);
         ep = Blk(bp,Pattern)->pe;

         if (pattern_image(ep, -1, &pimage, 0, -1, -1) == RunError)
            ReturnErrVal(166, *dp1, RunError);
         t = alcstr(NULL, StrLen(pimage) + 29);
         sprintf(t, "pattern_%ld(%ld) = ", (long)(Blk(bp,Pattern)->id),
                        (long)(Blk(ep,Pelem)->index));
         len = strlen(t);
         { int i;
          for(i=0;i<StrLen(pimage);i++) t[len+i] = StrLoc(pimage)[i];
         }
         len += StrLen(pimage);
         MakeStr(t, len, dp2);
         }
#endif                                  /* PatternType */

      default:
#ifdef Arrays
         if (Type(*dp1) == T_Intarray) {
            sprintf(sbuf, "intarray(?)");
            len = strlen(sbuf);
            Protect(t = alcstr(sbuf, len), return RunError);
            MakeStr(t, len, dp2);
            }
         else
#endif                                  /* Arrays */
        if (Type(*dp1) == T_External) {
           /*
            * For now, just produce "external(n)".
            */
           sprintf(sbuf, "external(%ld)",(long)BlkD(*dp1,External)->blksize);
           len = strlen(sbuf);
           Protect(t = alcstr(sbuf, len), return RunError);
           MakeStr(t, len, dp2);
           }
         else {
            ReturnErrVal(123, source, RunError);
            }
      }
   return Succeeded;
   }

/*
 * csname(dp) -- return the name of a predefined cset matching dp.
 */
static char *csname(dptr dp)
   {
   register int n;

#ifdef UniconUnicode
   if (BlkD(*dp,Cset)->tag & Cs_Uni)
      return NULL;
#endif                                  /* UniconUnicode */
   n = BlkD(*dp,Cset)->size;
   if (n < 0)
      n = cssize(dp);

#if EBCDIC != 1
   /*
    * Check for a cset we recognize using a hardwired decision tree.
    *  In ASCII, each of &lcase/&ucase/&digits are complete within 32 bits.
    */
   if (n == 52) {
      if ((Cset32('a',*dp) & Cset32('A',*dp)) == (0377777777l << CsetOff('a')))
         return ("&letters");
      }
   else if (n < 52) {
      if (n == 26) {
         if (Cset32('a',*dp) == (0377777777l << CsetOff('a')))
            return ("&lcase");
         else if (Cset32('A',*dp) == (0377777777l << CsetOff('A')))
            return ("&ucase");
         }
      else if (n == 10 && *CsetPtr('0',*dp) == (01777 << CsetOff('0')))
         return ("&digits");
      }
   else /* n > 52 */ {
      if (n == 256)
         return "&cset";
      else if (n == 128 && ~0 ==
         (Cset32(0,*dp) & Cset32(32,*dp) & Cset32(64,*dp) & Cset32(96,*dp)))
            return "&ascii";
      }
   return NULL;
#else                                           /* EBCDIC != 1 */
   /*
    * Check for a cset we recognize using a hardwired decision tree.
    *  In EBCDIC, the neither &lcase nor &ucase is contiguous.
    *  #%#% THIS CODE HAS NOT YET BEEN TESTED.
    */
   if (n == 52) {
      if ((Cset32(0x80,*dp) & Cset32(0xC0,*dp)) == 0x03FE03FE
         && Cset32(0xA0,*dp) & Cset32(0xE0,*dp)) == 0x03FC)
            return ("&letters");
      }
   else if (n < 52) {
      if (n == 26) {
         if (Cset32(0x80,*dp) == 0x03FE03FE && Cset32(0xA0,*dp) == 0x03FC)
            return ("&lcase");
         else if (Cset32(0xC0,*dp) == 0x03FE03FE && Cset32(0xE0,*dp) == 0x03FC)
            return ("&ucase");
         }
      else if (n == 10 && *CsetPtr('0',*dp) == (01777 << CsetOff('0')))
 return ("&digits");
      }
   else /* n > 52 */ {
      if (n == 256)
         return "&cset";
      else if (n == 128) {
         int i;
         for (i = 0; i < CsetSize; i++)
            if (k_ascii.bits[i] != BlkLoc(*dp)->Cset.bits[i])
               break;
         if (i >= CsetSize) return "&ascii";
         }
      }
   return NULL;
#endif                                          /* EBCDIC != 1 */
   }

/*
 * cssize(dp) - calculate cset size, store it, and return it
 */
int cssize(dptr dp)
{
   register int i, n;
   register unsigned int w, *wp;
   register struct b_cset *cs;

   cs = BlkD(*dp,Cset);
   wp = (unsigned int *)cs->bits;
   n = 0;
   for (i = CsetSize; --i >= 0; )
      for (w = *wp++; w != 0; w >>= 1)
         n += (w & 1);
#ifdef UniconUnicode
   /* only a tagged cset presents its codepoints above 255 */
   if (cs->tag & Cs_Uni)
      for (i = 0; i < CsRanges(cs); i++)
         n += cs->range[i].to - cs->range[i].from + 1;
#endif                                  /* UniconUnicode */
   cs->size = n;
   return n;
}

/*
 * printable(c) -- is c a "printable" character?
 */

int printable(int c)
   {

/*
 * The following code is operating-system dependent [@rmisc.01].
 *  Determine if a character is "printable".
 */

#if PORT
   return isprint(c);
Deliberate Syntax Error
#endif                                  /* PORT */

#if MSDOS || UNIX || VMS
   return (isascii(c) && isprint(c));
#endif                                  /* MSDOS ... */

#if MVS || VM
   return isprint(c);
#endif                                  /* MVS || VM */

/*
 * End of operating-system specific code.
 */
   }

/*
 * add, sub, mul, neg with overflow check
 * all return 1 if ok, 0 if would overflow
 */

word add(word a, word b, int *over_flowp)
{
   if ((a ^ b) >= 0 && (a >= 0 ? b > MaxLong - a : b < MinLong - a)) {
      *over_flowp = 1;
      return 0;
      }
   else {
     *over_flowp = 0;
     return a + b;
     }
}

word sub(word a, word b, int *over_flowp)
{
   if ((a ^ b) < 0 && (a >= 0 ? b < a - MaxLong : b > a - MinLong)) {
      *over_flowp = 1;
      return 0;
      }
   else {
      *over_flowp = 0;
      return a - b;
      }
}

word mul(word a, word b, int *over_flowp)
{
   if (b != 0) {
      if ((a ^ b) >= 0) {
         if (a >= 0 ? a > MaxLong / b : a < MaxLong / b) {
            *over_flowp = 1;
            return 0;
            }
         }
      else if (b != -1 && (a >= 0 ? a > MinLong / b : a < MinLong / b)) {
         *over_flowp = 1;
         return 0;
         }
      }

   *over_flowp = 0;
   return a * b;
}

/* MinLong / -1 overflows; need div3 too */

word mod3(word a, word b, int *over_flowp)
{
   word retval;

   switch ( b )
   {
      case 0:
         *over_flowp = 1; /* Not really an overflow, but definitely an error */
         return 0;

      case MinLong:
         /* Handle this separately, since -MinLong can overflow */
         retval = ( a > MinLong ) ? a : 0;
         break;

      default:
         /* First, we make b positive */
         if ( b < 0 ) b = -b;

         /* Make sure retval should have the same sign as 'a' */
         retval = a % b;
         if ( ( a < 0 ) && ( retval > 0 ) )
            retval -= b;
         break;
      }

   *over_flowp = 0;
   return retval;
}

word div3(word a, word b, int *over_flowp)
{
   if ( ( b == 0 ) ||   /* Not really an overflow, but definitely an error */
        ( b == -1 && a == MinLong ) ) {
      *over_flowp = 1;
      return 0;
      }

   *over_flowp = 0;
   return ( a - mod3 ( a, b, over_flowp) ) / b;
}

/* MinLong / -1 overflows; need div3 too */

word neg(word a, int *over_flowp)
{
   if (a == MinLong) {
      *over_flowp = 1;
      return 0;
      }
   *over_flowp = 0;
   return -a;
}

#if COMPILER
/*
 * sig_rsm - standard success continuation that just signals resumption.
 */

int sig_rsm()
   {
   return A_Resume;
   }

/*
 * cmd_line - convert command line arguments into a list of strings.
 */
void cmd_line(int argc, char **argv, dptr rslt)
   {
   tended struct b_list *hp;
   register word i;
   register struct b_lelem *bp;  /* need not be tended */

   /*
    * Skip the program name.
    */
   --argc;
   ++argv;

   /*
    * Allocate the list and a list block.
    */
   Protect(hp = alclist_raw(argc, argc), fatalerr(0,NULL));
   bp = Blk(hp->listhead,Lelem);

   /*
    * Copy the arguments into the list
    */
   for (i = 0; i < argc; ++i) {
      MakeStr(argv[i], strlen(argv[i]), &bp->lslots[i]);
      }

   rslt->dword = D_List;
   rslt->vword.bptr = (union block *) hp;
   }

/*
 * varargs - construct list for use in procedures with variable length
 *  argument list.
 */
void varargs(dptr argp, int nargs, dptr rslt)
   {
   tended struct b_list *hp;
   tended struct b_lelem *bp; /* deref() can alloc, needs to be tended. */
   tended struct descrip v;
   register word i;

   /*
    * Allocate the list and a list block.
    */
   Protect(hp = alclist(nargs, nargs), fatalerr(0,NULL));
   bp = Blk(hp->listhead, Lelem);

   /*
    * Copy the arguments into the list.  A collection can move bp while
    *  deref() waits for a shared table's lock, so deref into v.
    */
   for (i = 0; i < nargs; i++) {
      deref(&argp[i], &v);
      bp->lslots[i] = v;
      }

   rslt->dword = D_List;
   rslt->vword.bptr = (union block *) hp;
   }
#endif                                  /* COMPILER */

/*
 * retderef - Dereference local variables and substrings of local
 *  string-valued variables. This is used for return, suspend, and
 *  transmitting values across co-expression context switches.
 */
void retderef(dptr valp, word *low, word *high)
   {
   struct b_tvsubs *tvb;
   word *loc;

   if (((*valp).dword & F_Typecode) && (Type(*valp) == T_Tvsubs)) {
      tvb = BlkD(*valp, Tvsubs);
      loc = (word *)VarLoc(tvb->ssvar);
      }
   else
      loc = (word *)VarLoc(*valp) + Offset(*valp);
   if (InRange(low, loc, high))
      deref(valp, valp);
   }

#if MSDOS
#ifndef NTGCC
int strcasecmp(char *s1, char *s2)
{
   while (*s1 && *s2) {
      if (tolower(*s1) != tolower(*s2))
         return tolower(*s1) - tolower(*s2);
      s1++; s2++;
      }
   return tolower(*s1) - tolower(*s2);
}

int strncasecmp(char *s1, char *s2, int n)
{
   int i, j;
   for(i=0;i<n;i++) {
      j = tolower(s1[i]) - tolower(s2[i]);
      if (j) return j;
      if (s1[i] == '\0') return 0; /* terminate if both at end-of-string */
      }
   return 0;
}
#endif                                  /* NTGCC */
#endif                                  /* MSDOS */

/*
 * Random numbers for ?x, including large-integer ?x.
 *
 * Every random operation draws through rng_real() and rng_index().
 * With no engine installed they use the built-in linear congruential
 * generator, whose state is &random.  &random := r installs an op=rand
 * handle r as the current thread's engine (rng_assign() below); see
 * UTR 32.  Both return 0 or a run-time error number.
 */

/*
 * rng_step - advance the built-in linear congruential generator and
 *  return its new state.  The arithmetic is unsigned so that a wide
 *  value assigned to &random cannot overflow; the low 31 bits, and so
 *  every sequence, are the same as with the signed form.
 */
static word rng_step(void)
{
   CURTSTATE();

   k_random = (word)(((uword)RandA * (uword)k_random + (uword)RandC)
                     & 0x7FFFFFFFUL);
   return k_random;
}

#if HAVE_LIBSSL
/*
 * rng_engine_words - the installed engine's next n words, drawn
 *  together.  An engine whose whole state is one integer keeps &random
 *  equal to that state.
 */
static int rng_engine_words(uword *wp, int n)
{
   struct CryptoFile *cf;
   word st;
   int rc;
   CURTSTATE();

   if ((rc = crypto_rand_engine(&rng_engine, &cf)) != 0)
      return rc;
   if ((rc = crypto_rand_words(cf, wp, n)) != 0)
      return rc;
   if (crypto_rand_state(cf, &st))
      k_random = st;
   return 0;
}

/*
 * rng_engine_real - the installed engine's own real in [0,1): 0, -1 if
 *  it makes reals from words, or an error number.
 */
static int rng_engine_real(double *dp)
{
   struct CryptoFile *cf;
   word st;
   int rc;
   CURTSTATE();

   if ((rc = crypto_rand_engine(&rng_engine, &cf)) != 0)
      return rc;
   if ((rc = crypto_rand_real(cf, dp)) != 0)
      return rc;
   if (crypto_rand_state(cf, &st))
      k_random = st;
   return 0;
}
#endif                                  /* HAVE_LIBSSL */

/*
 * rng_real - a real in [0,1).
 */
int rng_real(double *dp)
{
   CURTSTATE();

   if (is:null(rng_engine)) {
      *dp = RanScale * rng_step();
      return 0;
      }
#if HAVE_LIBSSL
   {
   int rc;

   if ((rc = rng_engine_real(dp)) >= 0)  /* the engine's own reals */
      return rc;
#if WordBits == 64
   {
   uword w;
   if ((rc = rng_engine_words(&w, 1)) != 0)
      return rc;
   *dp = (double)(w >> 11) * (1.0 / 9007199254740992.0);    /* 53 bits */
   }
#else                                   /* WordBits == 64 */
   {
   uword w[2];                          /* 27 + 26 bits from two words */
   if ((rc = rng_engine_words(w, 2)) != 0)
      return rc;
   *dp = ((double)(w[0] >> 5) * 67108864.0 + (double)(w[1] >> 6)) *
         (1.0 / 9007199254740992.0);
   }
#endif                                  /* WordBits == 64 */
   return 0;
   }
#else                                   /* HAVE_LIBSSL */
   return 1316;
#endif                                  /* HAVE_LIBSSL */
}

/*
 * rng_index - an integer in [0,n), n > 0.  The built-in generator
 *  scales a real, so existing seeded programs replay unchanged, and so
 *  does an engine with its own reals.  Any other engine rejects the
 *  lowest 2^w mod n words, so every value is equally likely for any n.
 */
int rng_index(word n, word *ip)
{
   CURTSTATE();

   if (is:null(rng_engine)) {
      double rval = RanScale * rng_step();
      rval *= n;
      *ip = (word)rval;
      return 0;
      }
#if HAVE_LIBSSL
   {
   uword un = (uword)n, w, threshold;
   double r;
   int rc;

   /*
    * An engine with its own reals scales one, as the built-in
    *  generator does.
    */
   if ((rc = rng_engine_real(&r)) >= 0) {
      if (rc != 0)
         return rc;
      *ip = (word)(r * n);
      if (*ip >= n)
         *ip = n - 1;
      return 0;
      }

   /*
    * Reject the lowest (2^WordBits mod n) words so w mod n is uniform. The
    *  threshold is below n, so it is computed only for such a word.
    */
   do {
      if ((rc = rng_engine_words(&w, 1)) != 0)
         return rc;
      } while (w < un && w < (threshold = (0 - un) % un));
   *ip = (word)(w % un);
   return 0;
   }
#else                                   /* HAVE_LIBSSL */
   return 1316;
#endif                                  /* HAVE_LIBSSL */
}

/*
 * rng_assign - assignment of y to the current thread's &random.
 *  Returns RngAsgnInt when y is to be stored as the built-in generator's
 *  state (the historical behavior), RngAsgnDone when it was handled
 *  here, or a run-time error number: 1319 if the engine cannot be
 *  seeded.
 *
 *    &null      uninstall the engine; the built-in generator resumes
 *    a handle   install it as the engine
 *    otherwise  seed the engine if one is installed: a string as its
 *               bytes, anything else as an integer
 */
int rng_assign(struct descrip y)
{
   CURTSTATE();

   if (is:null(y)) {
      if (!is:null(rng_engine)) {
         k_random = rng_lcg;
         rng_engine = nulldesc;
         }
      return RngAsgnDone;
      }

   if (is:file(y)) {
#if HAVE_LIBSSL
      struct CryptoFile *cf;
      word st;
      int rc;

      if ((rc = crypto_rand_engine(&y, &cf)) != 0)
         return rc;
      if (is:null(rng_engine))
         rng_lcg = k_random;            /* park the built-in generator */
      rng_engine = y;
      k_random = crypto_rand_state(cf, &st) ? st : rng_lcg;
      return RngAsgnDone;
#else                                   /* HAVE_LIBSSL */
      return 101;                       /* no op=rand handles: not an integer */
#endif                                  /* HAVE_LIBSSL */
      }

   if (is:null(rng_engine))
      return RngAsgnInt;

#if HAVE_LIBSSL
   {
   struct CryptoFile *cf;
   C_integer i = 0;
   word st;
   int rc;

   if ((rc = crypto_rand_engine(&rng_engine, &cf)) != 0)
      return rc;
   if (is:string(y))
      rc = crypto_rand_seed_str(cf, StrLoc(y), StrLen(y));
   else {
      if (!cnv_c_int(&y, &i))
         return 101;
      rc = crypto_rand_seed_int(cf, i);
      }
   if (rc != 0)
      return 1319;                      /* the engine cannot be seeded */
   if (crypto_rand_state(cf, &st))      /* only seedable engines get here */
      k_random = st;
   return RngAsgnDone;
   }
#else                                   /* HAVE_LIBSSL */
   return RngAsgnInt;
#endif                                  /* HAVE_LIBSSL */
}

#ifdef Concurrent
/*
 * rng_handoff, rng_inherit - a new thread starts on its creator's
 *  engine.  spawn() calls rng_handoff() in the creator, before the
 *  thread exists, to leave the engine in the thread's block; the new
 *  thread calls rng_inherit() once its state is set up.  The thread's
 *  own fresh seed is parked for the built-in generator.  A closed
 *  engine is installed all the same, so the thread's first draw
 *  reports it.
 */
void rng_handoff(struct b_coexpr *cp)
{
   CURTSTATE();

   cp->rngeng = rng_engine;
}

void rng_inherit(struct threadstate *ts, struct b_coexpr *cp)
{
   if (is:null(cp->rngeng))
      return;
   ts->Rng_lcg = IntVal(ts->Kywd_ran);
   ts->Rng_engine = cp->rngeng;
#if HAVE_LIBSSL
   {
   struct CryptoFile *cf;
   word st;

   if (crypto_rand_engine(&cp->rngeng, &cf) == 0 &&
       crypto_rand_state(cf, &st))
      IntVal(ts->Kywd_ran) = st;
   }
#endif                                  /* HAVE_LIBSSL */
   cp->rngeng = nulldesc;
}
#endif                                  /* Concurrent */

/*
 * rng_kywd_asgn - the &random part of assigning y to the integer
 *  keyword *x.  Returns RngAsgnInt if *x is not &random or y is to be
 *  stored as the built-in generator's state, otherwise as rng_assign(),
 *  except that an error caused by the installed engine (closed, or
 *  cannot be seeded) is reported here, naming the engine, and
 *  RngAsgnErr returned.  Out of line, so that
 *  assignment itself needs no thread state.
 */
int rng_kywd_asgn(dptr x, struct descrip y)
{
   int rc;
   CURTSTATE();

   if (VarLoc(*x) != &kywd_ran)
      return RngAsgnInt;
   rc = rng_assign(y);
   if ((rc == 1316 && y.dword != D_File) || rc == 1319) {
      err_msg(rc, &rng_engine);
      return RngAsgnErr;
      }
   return rc;
}

/*
 * rng_save, rng_undo - let x <- y and x <-> y on &random put back
 *  exactly what they changed: which engine is installed, the parked
 *  built-in state and &random.  rng_save() returns 1 and saves them if
 *  *x is &random, else 0.  rng_undo() restores them.  An engine that is
 *  installed both before and after gets its old state back, as the
 *  built-in generator does, even if other threads drew from it in
 *  between; one that was replaced is left as it is.
 */
int rng_save(dptr x, dptr eng, word *lcg, word *kr)
{
   CURTSTATE();

   if (x->dword != D_Kywdint || VarLoc(*x) != &kywd_ran)
      return 0;
   *eng = rng_engine;
   *lcg = rng_lcg;
   *kr = k_random;
#if HAVE_LIBSSL
   {
   /*
    * Another thread may have drawn from a shared engine since this
    *  thread last did, so take the state from the engine itself.
    */
   struct CryptoFile *cf;
   word st;

   if (!is:null(rng_engine) && crypto_rand_engine(&rng_engine, &cf) == 0 &&
       crypto_rand_state(cf, &st))
      *kr = st;
   }
#endif                                  /* HAVE_LIBSSL */
   return 1;
}

void rng_undo(dptr eng, word lcg, word kr)
{
   CURTSTATE();

#if HAVE_LIBSSL
   {
   struct CryptoFile *cf;
   word st;

   if (!is:null(*eng) && crypto_rand_engine(eng, &cf) == 0) {
      if (!crypto_rand_state(cf, &st))
         ;                              /* no integer state to restore */
      else if (!is:null(rng_engine) && BlkLoc(rng_engine) == BlkLoc(*eng))
         crypto_rand_seed_int(cf, kr);
      else
         kr = st;
      }
   }
#endif                                  /* HAVE_LIBSSL */
   rng_engine = *eng;
   rng_lcg = lcg;
   k_random = kr;
}

/*
 * rng_swap_kywd - for x :=: y and x <-> y, which assign y := x second:
 *  if *y is &random, assign dx to it now, before x changes, so that an
 *  error leaves both operands as they were.  x := y, the first
 *  assignment, fails when *x is &pos and dy is not a position in
 *  &subject; then nothing is assigned.  Returns 0 if *y is not &random,
 *  1 once the assignment is made, RngSwapFail if x := y would fail, and
 *  -1 after reporting an error.
 */
int rng_swap_kywd(dptr x, struct descrip dy, dptr y, struct descrip dx)
{
   C_integer i;
   int rc;
   CURTSTATE();

   if (y->dword != D_Kywdint || VarLoc(*y) != &kywd_ran)
      return 0;
   if (x->dword == D_Kywdpos) {
      if (!cnv_c_int(&dy, &i)) {
         err_msg(101, &dy);
         return -1;
         }
      /* &subject is the descriptor after &pos, as in assignment */
#if defined(MultiProgram) || ConcurrentCOMPILER
      if (cvpos((long)i, UqSubjLen(*(VarLoc(*x)+1))) == CvtFail)
#else                                   /* MultiProgram || ConcurrentCOMPILER */
      if (cvpos((long)i, UqSubjLen(k_subject)) == CvtFail)
#endif                                  /* MultiProgram || ConcurrentCOMPILER */
         return RngSwapFail;
      }
   rc = rng_kywd_asgn(y, dx);
   if (rc == RngAsgnErr)
      return -1;
   if (rc > 0) {
      err_msg(rc, &dx);
      return -1;
      }
   if (rc == RngAsgnInt) {
      if (!cnv_c_int(&dx, &i)) {
         err_msg(101, &dx);
         return -1;
         }
      IntVal(*VarLoc(*y)) = i;
      }
   return 1;
}

/*
 * rng_peek - x[y] where *x may be &random.  &random["engine"] is the
 *  installed engine, and any other name gives the same field of that
 *  engine, as engine[y] does.  Every name fails while the built-in
 *  generator is in use.  Returns RngPeekNot if *x is not &random or y
 *  is not a string, else 0 with the value in *rv, -1 to fail, or an
 *  error number with the offending value in *rv.
 */
int rng_peek(dptr x, dptr y, dptr rv)
{
   tended struct descrip name;

   if (x->dword != D_Kywdint || VarLoc(*x) != &kywd_ran)
      return RngPeekNot;
   if (!cnv:string(*y, name))
      return RngPeekNot;
   if (is:null(rng_engine))
      return -1;
   if (StrLen(name) == 6 && strncasecmp(StrLoc(name), "engine", 6) == 0) {
      *rv = rng_engine;
      return 0;
      }
#if HAVE_LIBSSL
   {
   tended struct descrip eng;
   struct CryptoFile *cf;
   char buf[64];
   int rc, closed;
#ifdef Concurrent
   word mtx;
#endif                                  /* Concurrent */

   eng = rng_engine;
   if (StrLen(name) >= sizeof(buf) ||
       memchr(StrLoc(name), '\0', StrLen(name)) != NULL) {
      *rv = *y;
      return 1302;
      }
   memcpy(buf, StrLoc(name), StrLen(name));
   buf[StrLen(name)] = '\0';
#ifdef Concurrent
   mtx = BlkD(eng, File)->mutexid;
   MUTEX_LOCKID_CONTROLLED(mtx);
#endif                                  /* Concurrent */
   closed = crypto_rand_engine(&eng, &cf) != 0;
   rc = closed ? FILEPEEK_FAIL : crypto_peek(cf, buf, rv);
#ifdef Concurrent
   MUTEX_UNLOCKID(mtx);
#endif                                  /* Concurrent */
   if (closed) {
      *rv = eng;
      return 1316;
      }
   if (rc == FILEPEEK_ERR) {
      *rv = *y;
      return 1302;
      }
   return rc == FILEPEEK_OK ? 0 : -1;
   }
#else                                   /* HAVE_LIBSSL */
   return -1;
#endif                                  /* HAVE_LIBSSL */
}

#ifdef UniconUnicode
/*
 * Codepoint csets. A cset block holds a bitmap for 0-255 and a sorted
 * list of disjoint, non-adjacent ranges for codepoints above 255.
 * Cs_Uni in tag means the members are presented as codepoints (as
 * UTF-8 when converted to a string); without it the cset is presented
 * as bytes and only its bitmap shows.
 */

/*
 * cs_hi_member - is codepoint cp (>= 256) in one of b's ranges?
 */
int cs_hi_member(struct b_cset *b, unsigned int cp)
   {
   word lo = 0, hi = CsRanges(b) - 1, mid;

   while (lo <= hi) {
      mid = (lo + hi) / 2;
      if (cp < b->range[mid].from)
         hi = mid - 1;
      else if (cp > b->range[mid].to)
         lo = mid + 1;
      else
         return 1;
      }
   return 0;
   }

/*
 * cs_test_wide - is the w-byte character at p (w > 1) in b? Its
 *  codepoint is tested in the bitmap below 256 and in the ranges
 *  above. A malformed sequence (overlong, a surrogate, or above
 *  U+10FFFF) stands for its bytes, as in cs_from_str: its lead byte is
 *  tested in the bitmap.
 */
int cs_test_wide(const unsigned char *p, int w, struct b_cset *b)
   {
   unsigned int cp = uq_decode(p, w);

   if (!UqWellFormed(cp, w))
      cp = p[0];

   if (cp < 256)
      return (b->bits[cp >> LogIntBits] >> (cp & BitOffMask)) & 1u;
   if (cp > CsMaxCp)
      return 0;
   return cs_hi_member(b, cp);
   }

static int cs_bitcount(struct b_cset *b)
   {
   int i, n = 0;
   unsigned int w;

   for (i = 0; i < CsetSize; i++)
      for (w = b->bits[i]; w != 0; w >>= 1)
         n += (w & 1);
   return n;
   }

static int cs_cpcmp(const void *a, const void *b)
   {
   unsigned int x = *(const unsigned int *)a, y = *(const unsigned int *)b;
   return (x > y) - (x < y);
   }

/*
 * cs_from_str - make d the cset of the characters of the tagged string
 *  s. A malformed byte is a member by its byte value, and so is each
 *  byte of a malformed sequence (overlong, a surrogate, or above
 *  U+10FFFF), as icont reads cset literals. As for a cset
 *  literal, the result is tagged Cs_Uni only if s holds a well-formed
 *  multi-byte sequence; stray high bytes alone (event codes such as
 *  "\243") give a byte cset.
 *  If cbuf is not NULL and the result needs at most one range, it is
 *  built in cbuf; otherwise it is allocated. Returns 0 if out of memory.
 */
int cs_from_str(dptr s, struct b_cset *cbuf, dptr d)
   {
   unsigned int bits[CsetSize], stk[64], *cps = stk, *grown, cp;
   word ncps = 0, cap = 64, nr, i, j, pos = 0, size;
   word blen = StrLen(*s);
   unsigned char *p = (unsigned char *)StrLoc(*s);
   struct b_cset *b;
   int w, multi = 0;

   for (i = 0; i < CsetSize; i++)
      bits[i] = 0;

   /*
    * Walk s before allocating anything, so it cannot move.
    */
   while (pos < blen) {
      w = uq_char_width(p + pos, blen - pos);
      cp = (w == 1) ? p[pos] : uq_decode(p + pos, w);
      if (w > 1 && !UqWellFormed(cp, w)) {
         w = 1;
         cp = p[pos];
         }
      if (w > 1)
         multi = 1;
      pos += w;
      if (cp < 256)
         bits[cp >> LogIntBits] |= 1u << (cp & BitOffMask);
      else if (cp <= CsMaxCp) {
         if (ncps == cap) {
            cap *= 2;
            if (cps == stk) {
               grown = malloc(cap * sizeof(unsigned int));
               if (grown != NULL)
                  memcpy(grown, stk, ncps * sizeof(unsigned int));
               }
            else
               grown = realloc(cps, cap * sizeof(unsigned int));
            if (grown == NULL) {
               if (cps != stk) free(cps);
               return 0;
               }
            cps = grown;
            }
         cps[ncps++] = cp;
         }
      }

   /*
    * Sort, then count the ranges that equal and adjacent codepoints
    *  merge into; fill them in once the block exists.
    */
   qsort(cps, ncps, sizeof(unsigned int), cs_cpcmp);
   nr = 0;
   for (i = 0; i < ncps; i++)
      if (i == 0 || cps[i] > cps[i - 1] + 1)
         nr++;

   if (cbuf != NULL && nr <= 1) {
      b = cbuf;
      b->title = T_Cset;
      b->blksize = CsetBlkSize(nr);
      }
   else {
      b = alccset_n(nr);
      if (b == NULL) {
         if (cps != stk) free(cps);
         return 0;
         }
      }
   for (i = 0; i < CsetSize; i++)
      b->bits[i] = bits[i];
   size = cs_bitcount(b);
   j = -1;
   for (i = 0; i < ncps; i++) {
      if (i == 0 || cps[i] > cps[i - 1] + 1) {
         j++;
         b->range[j].from = cps[i];
         }
      b->range[j].to = cps[i];
      }
   for (i = 0; i < nr; i++)
      size += b->range[i].to - b->range[i].from + 1;
   b->tag = multi ? Cs_Uni : 0;
   b->size = size;
   if (cps != stk)
      free(cps);

   d->dword = D_Cset;
   BlkLoc(*d) = (union block *)b;
   return 1;
   }

/*
 * UTF-8 bytes needed for the codepoints from..to.
 */
static word cs_rangebytes(unsigned int from, unsigned int to)
   {
   static const unsigned int lim[] = { 0x7F, 0x7FF, 0xFFFF, 0x10FFFF };
   word n = 0;
   unsigned int lo = from, hi;
   int k;

   for (k = 0; k < 4 && lo <= to; k++) {
      if (lo > lim[k])
         continue;
      hi = to < lim[k] ? to : lim[k];
      n += (word)(hi - lo + 1) * (k + 1);
      lo = hi + 1;
      }
   return n;
   }

/*
 * cs_tostr - convert the tagged cset *c to a string of its members in
 *  ascending order, as UTF-8. It is built in sbuf if sbuf is not NULL
 *  and it fits in MaxCvtLen bytes; otherwise it is allocated in the
 *  string region, and then *c must be tended. The result is tagged if
 *  it has a member above 127, with its count. Returns 0 if out of
 *  memory.
 */
int cs_tostr(dptr c, char *sbuf, dptr d)
   {
   struct b_cset *b = BlkD(*c,Cset);
   word len = 0, n = 0, i;
   unsigned int cp;
   int high = 0;
   char *q, *q0;

   for (cp = 0; cp < 256; cp++)
      if (Testb(cp, *c)) {
         len += UqEncLen(cp);
         n++;
         if (cp >= 0x80) high = 1;
         }
   for (i = 0; i < CsRanges(b); i++) {
      len += cs_rangebytes(b->range[i].from, b->range[i].to);
      n += b->range[i].to - b->range[i].from + 1;
      high = 1;
      }

   if (sbuf != NULL && len <= MaxCvtLen)
      q0 = sbuf;
   else if ((q0 = alcstr(NULL, len)) == NULL)
      return 0;
   b = BlkD(*c,Cset);           /* may have moved */
   q = q0;
   for (cp = 0; cp < 256; cp++)
      if (Testb(cp, *c))
         q += uq_encode(cp, q);
   for (i = 0; i < CsRanges(b); i++)
      for (cp = b->range[i].from; ; cp++) {
         q += uq_encode(cp, q);
         if (cp == b->range[i].to)
            break;
         }

   MakeStr(q0, len, d);
   if (high) {
      SetUniQual(*d);
      if ((uword)n <= CpCountMax)
         SetCpCount(*d, n);
      }
   return 1;
   }

/*
 * cs_nth - set *cp to member k (0-based, ascending) of the tagged cset
 *  b. Fails (returns 0) if b has no member k.
 */
int cs_nth(struct b_cset *b, word k, unsigned int *cp)
   {
   unsigned int c;
   word i, len;

   for (c = 0; c < 256; c++)
      if ((b->bits[c >> LogIntBits] >> (c & BitOffMask)) & 1u) {
         if (k-- == 0) {
            *cp = c;
            return 1;
            }
         }
   for (i = 0; i < CsRanges(b); i++) {
      len = b->range[i].to - b->range[i].from + 1;
      if (k < len) {
         *cp = b->range[i].from + (unsigned int)k;
         return 1;
         }
      k -= len;
      }
   return 0;
   }

/*
 * cs_next - next member, in ascending order, of the cset being walked
 *  by it (start with c = 0, r = -1). Returns 0 after the last one.
 *  With inv set, walk the non-members from 0 to CsMaxCp instead.
 */
static int cs_next(struct cs_iter *it, unsigned int *cp)
   {
   struct b_cset *b = it->b;

   if (it->inv) {
      if (it->r < 0) {
         for (; it->c < 256; it->c++)
            if (!((b->bits[it->c >> LogIntBits] >> (it->c & BitOffMask)) & 1u)) {
               *cp = it->c++;
               return 1;
               }
         it->r = 0;
         }
      /* ranges are non-adjacent, so c only ever meets one at its start */
      while (it->c <= CsMaxCp) {
         if (it->r < CsRanges(b) && it->c == b->range[it->r].from) {
            it->c = b->range[it->r].to + 1;
            it->r++;
            continue;
            }
         *cp = it->c++;
         return 1;
         }
      return 0;
      }

   if (it->r < 0) {
      for (; it->c < 256; it->c++)
         if ((b->bits[it->c >> LogIntBits] >> (it->c & BitOffMask)) & 1u) {
            *cp = it->c++;
            return 1;
            }
      it->r = 0;
      if (CsRanges(b) == 0)
         return 0;
      it->c = b->range[0].from;
      }
   if (it->r >= CsRanges(b))
      return 0;
   *cp = it->c;
   if (it->c == b->range[it->r].to) {
      if (++it->r < CsRanges(b))
         it->c = b->range[it->r].from;
      }
   else
      it->c++;
   return 1;
   }

/*
 * cs_unicode - make d a copy of the cset *c tagged Cs_Uni, or *c itself
 *  if it is tagged already. *c must be tended. Returns 0 if out of
 *  memory.
 */
int cs_unicode(dptr c, dptr d)
   {
   struct b_cset *b, *nb;
   word i, nr;

   b = BlkD(*c,Cset);
   if (b->tag & Cs_Uni) {
      *d = *c;
      return 1;
      }
   nr = CsRanges(b);
   if ((nb = alccset_n(nr)) == NULL)
      return 0;
   b = BlkD(*c,Cset);
   for (i = 0; i < CsetSize; i++)
      nb->bits[i] = b->bits[i];
   for (i = 0; i < nr; i++)
      nb->range[i] = b->range[i];
   nb->tag = Cs_Uni;
   nb->size = -1;
   d->dword = D_Cset;
   BlkLoc(*d) = (union block *)nb;
   return 1;
   }

/*
 * cs_bytes - make d a copy of the cset *c without the Cs_Uni tag, or *c
 *  itself if it is untagged. The members stay the same, and an untagged
 *  cset holds only 0-255, so c must have no member above 255. *c must
 *  be tended. Returns 1 on success, 0 if out of memory, and -1 if c has
 *  a member above 255.
 */
int cs_bytes(dptr c, dptr d)
   {
   struct b_cset *b, *nb;
   word i;

   b = BlkD(*c,Cset);
   if (!(b->tag & Cs_Uni)) {
      *d = *c;
      return 1;
      }
   if (CsRanges(b) > 0)
      return -1;
   if ((nb = alccset_n(0)) == NULL)
      return 0;
   b = BlkD(*c,Cset);
   for (i = 0; i < CsetSize; i++)
      nb->bits[i] = b->bits[i];
   nb->tag = 0;
   nb->size = -1;
   d->dword = D_Cset;
   BlkLoc(*d) = (union block *)nb;
   return 1;
   }

/*
 * cs_equal - do b1 and b2 have the same members? The tag is ignored.
 */
int cs_equal(struct b_cset *b1, struct b_cset *b2)
   {
   word i;

   if (b1 == b2)
      return 1;
   for (i = 0; i < CsetSize; i++)
      if (b1->bits[i] != b2->bits[i])
         return 0;
   if (CsRanges(b1) != CsRanges(b2))
      return 0;
   for (i = 0; i < CsRanges(b1); i++)
      if (b1->range[i].from != b2->range[i].from ||
          b1->range[i].to != b2->range[i].to)
         return 0;
   return 1;
   }

/*
 * cs_cmp - order two csets as their ascending member sequences compare,
 *  which is the order of their converted strings. Returns Less, Equal
 *  or Greater, as csetcmp does.
 */
int cs_cmp(struct b_cset *b1, struct b_cset *b2)
   {
   word i, n;
   unsigned int c;

   if (b1 == b2)
      return Equal;

   /*
    * First member of 0-255 that is in one cset and not the other: the
    *  cset holding it is less if the other has any later member,
    *  otherwise the other is a prefix of it and so is less.
    */
   for (c = 0; c < 256; c++) {
      int m1 = (b1->bits[c >> LogIntBits] >> (c & BitOffMask)) & 1u;
      int m2 = (b2->bits[c >> LogIntBits] >> (c & BitOffMask)) & 1u;
      if (m1 != m2) {
         struct b_cset *other = m1 ? b2 : b1;
         unsigned int c2;
         int later = CsRanges(other) > 0;
         for (c2 = c + 1; !later && c2 < 256; c2++)
            if ((other->bits[c2 >> LogIntBits] >> (c2 & BitOffMask)) & 1u)
               later = 1;
         if (m1)
            return later ? Less : Greater;
         else
            return later ? Greater : Less;
         }
      }

   /*
    * Same bitmap: compare the range lists the same way.
    */
   n = CsRanges(b1) < CsRanges(b2) ? CsRanges(b1) : CsRanges(b2);
   for (i = 0; i < n; i++) {
      struct b_csrange *r1 = &b1->range[i], *r2 = &b2->range[i];
      if (r1->from != r2->from)
         /* the lower start is a member the other lacks; it has later
            members of its own, so the lower start is less */
         return r1->from < r2->from ? Less : Greater;
      if (r1->to != r2->to) {
         /* the shorter range ends first; the longer one's next member
            is compared with what follows the shorter one */
         if (r1->to < r2->to)
            return (i + 1 < CsRanges(b1)) ? Greater : Less;
         else
            return (i + 1 < CsRanges(b2)) ? Less : Greater;
         }
      }
   if (CsRanges(b1) == CsRanges(b2))
      return Equal;
   return CsRanges(b1) < CsRanges(b2) ? Less : Greater;
   }

/*
 * cs_merge - combine the sorted, disjoint, non-adjacent range lists a
 *  and b by op ('+' union, '*' intersection, '-' a without b) into out,
 *  and return the number of ranges. With out NULL, only count them.
 *  The result is sorted, disjoint and non-adjacent too.
 */
static word cs_merge(int op, struct b_csrange *a, word na,
                     struct b_csrange *b, word nb, struct b_csrange *out)
   {
   word i = 0, j = 0, n = 0;
   int ina = 0, inb = 0, in, was = 0;
   unsigned int ea, eb, at, start = 0;

   for (;;) {
      /* next boundary in each list: a start, or one past an end */
      ea = (i < na) ? (ina ? a[i].to + 1 : a[i].from) : CsMaxCp + 2;
      eb = (j < nb) ? (inb ? b[j].to + 1 : b[j].from) : CsMaxCp + 2;
      if (ea > CsMaxCp + 1 && eb > CsMaxCp + 1)
         break;
      at = ea < eb ? ea : eb;
      if (ea == at) {
         if (ina) i++;
         ina = !ina;
         }
      if (eb == at) {
         if (inb) j++;
         inb = !inb;
         }
      switch (op) {
         case '+': in = ina || inb; break;
         case '*': in = ina && inb; break;
         default:  in = ina && !inb; break;
         }
      if (in && !was)
         start = at;
      else if (!in && was) {
         if (out != NULL) {
            out[n].from = start;
            out[n].to = at - 1;
            }
         n++;
         }
      was = in;
      }
   return n;
   }

#define CsFewRanges 64

/*
 * cs_setop - make d the cset x op y, op being '+' (++), '*' (**) or
 *  '-' (--), for csets that have ranges or a tag. The result is tagged
 *  if either operand is. x and y must be tended. Returns 0 if out of
 *  memory.
 */
int cs_setop(dptr x, dptr y, int op, dptr d)
   {
   struct b_cset *bx = BlkD(*x,Cset), *by = BlkD(*y,Cset), *b;
   struct b_csrange few[CsFewRanges];
   word nr, i;
   int isfew = CsRanges(bx) + CsRanges(by) <= CsFewRanges;

   /*
    * The block needs the number of ranges, at most the sum of the two.
    *  Few ranges are merged into few while counting, and copied.
    */
   nr = cs_merge(op, bx->range, CsRanges(bx), by->range, CsRanges(by),
                 isfew ? few : NULL);
   if ((b = alccset_n(nr)) == NULL)
      return 0;
   bx = BlkD(*x,Cset);          /* may have moved */
   by = BlkD(*y,Cset);
   for (i = 0; i < CsetSize; i++)
      switch (op) {
         case '+': b->bits[i] = bx->bits[i] | by->bits[i]; break;
         case '*': b->bits[i] = bx->bits[i] & by->bits[i]; break;
         default:  b->bits[i] = bx->bits[i] & ~by->bits[i]; break;
         }
   if (isfew)
      memcpy(b->range, few, nr * sizeof(struct b_csrange));
   else
      cs_merge(op, bx->range, CsRanges(bx), by->range, CsRanges(by), b->range);
   b->tag = (bx->tag | by->tag) & Cs_Uni;
   d->dword = D_Cset;
   BlkLoc(*d) = (union block *)b;
   return 1;
   }

/*
 * cs_compl - make d the complement of the cset x, which has ranges or a
 *  tag: every codepoint from 0 to CsMaxCp that x lacks. The tag is kept.
 *  x must be tended. Returns 0 if out of memory.
 */
int cs_compl(dptr x, dptr d)
   {
   struct b_csrange all;
   struct b_cset *bx = BlkD(*x,Cset), *b;
   word nr, i;

   all.from = 256;
   all.to = CsMaxCp;
   nr = cs_merge('-', &all, 1, bx->range, CsRanges(bx), NULL);
   if ((b = alccset_n(nr)) == NULL)
      return 0;
   bx = BlkD(*x,Cset);          /* may have moved */
   for (i = 0; i < CsetSize; i++)
      b->bits[i] = ~bx->bits[i];
   cs_merge('-', &all, 1, bx->range, CsRanges(bx), b->range);
   b->tag = bx->tag & Cs_Uni;
   d->dword = D_Cset;
   BlkLoc(*d) = (union block *)b;
   return 1;
   }
#endif                                  /* UniconUnicode */

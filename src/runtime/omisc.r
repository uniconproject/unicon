/*
 * File: omisc.r
 *  Contents: refresh, size, tabmat, toby, to, llist
 */

"^x - create a refreshed copy of a co-expression."
#ifdef CoExpr
/*
 * ^x - return an entry block for co-expression x from the refresh block.
 */
operator{1} ^ refresh(x)
   if !is:coexpr(x) then
       runerr(118, x)
   abstract {
      return coexpr
      }

   body {
      register struct b_coexpr *sblkp;

      /*
       * Get a new co-expression stack and initialize.
       */
#ifdef MultiProgram
      Protect(sblkp = alccoexp(0, 0), runerr(0));
#else                                   /* MultiProgram */
      Protect(sblkp = alccoexp(), runerr(0));
#endif                                  /* MultiProgram */

      sblkp->freshblk = BlkD(x,Coexpr)->freshblk;
      if (ChkNull(sblkp->freshblk))     /* &main cannot be refreshed */
         runerr(215, x);

      /*
       * Use refresh block to finish initializing the new co-expression.
       */
      co_init(sblkp);

#if COMPILER
      sblkp->fnc = BlkLoc(x)->Coexpr.fnc;
      if (line_info) {
         if (debug_info)
            PFDebug(sblkp->pf)->proc = PFDebug(BlkLoc(x)->Coexpr.pf)->proc;
         PFDebug(sblkp->pf)->old_fname =
            PFDebug(BlkLoc(x)->Coexpr.pf)->old_fname;
         PFDebug(sblkp->pf)->old_line =
            PFDebug(BlkLoc(x)->Coexpr.pf)->old_line;
         }
#endif                                  /* COMPILER */

      return coexpr(sblkp);
      }
#else                                   /* CoExpr */
operator{} ^ refresh(x)
      runerr(401)
#endif                                  /* CoExpr */

end


"*x - return size of string or object x."

operator{1} * size(x)
   abstract {
      return integer
      }
   type_case x of {
      string: inline {
#ifdef UniconUnicode
         /*
          * A tagged qualifier's size means codepoints, not bytes.
          * Cached CpCount is O(1); otherwise walk with uq_scan.
          */
         if (IsUniQual(x)) {
            word uq_cnt = CpCount(x);
            if (uq_cnt != CpCountSentinel)
               return C_integer uq_cnt;
            {
            word uq_ncps;
            uq_scan((unsigned char *)StrLoc(x), StrLen(x), &uq_ncps);
            return C_integer uq_ncps;
            }
            }
#endif                                  /* UniconUnicode */
         return C_integer StrLen(x);
         }
      list: inline {
         return C_integer BlkD(x,List)->size;
         }
      table: inline {
         return C_integer BlkD(x,Table)->size;
         }
      set: inline {
         return C_integer BlkD(x,Set)->size;
         }
      cset: inline {
         register word i;

         i = BlkD(x,Cset)->size;
         if (i < 0)
            i = cssize(&x);
         return C_integer i;
         }
      coexpr: inline {
#ifdef Concurrent
         struct b_coexpr *cp = BlkD(x, Coexpr);
         if (IS_TS_THREAD(cp->status)) {
            if (!CE_QUEUES(cp))
               runerr(307);
            return C_integer  BlkD(cp->outbox, List)->size;
            }
#endif                                  /* Concurrent */
         return C_integer BlkD(x,Coexpr)->size;
         }
      record: inline {
         C_integer siz;
         union block *bp, *rd;
         bp = BlkLoc(x);
         rd = Blk(bp,Record)->recdesc;
         siz = Blk(BlkD(x,Record)->recdesc,Proc)->nfields;
         /*
          * if the record is an object, subtract 2 from the size
          */
         if (Blk(rd,Proc)->ndynam == -3)
            siz -= 2;
         return C_integer siz;
         }
      file: inline {
         int status = BlkD(x,File)->status;
#ifdef Dbm
         if ((status & Fs_Dbm) == Fs_Dbm) {
            int count = 0;
            DBM *db = BlkLoc(x)->File.fd.dbm;
            datum key = dbm_firstkey(db);
            while (key.dptr != NULL) {
               count++;
               key = dbm_nextkey(db);
               }
            return C_integer count;
            }
#endif                                  /* Dbm */
#ifdef ISQL
         if ((status & Fs_ODBC) == Fs_ODBC) { /* ODBC file */
            struct ISQLFile *fp;
            int rc;

            SQLLEN numrows;                     /* was SQLINTEGER */
#ifdef Concurrent
            MUTEX_LOCKID_CONTROLLED(BlkD(x,File)->mutexid);
            /* another thread may have closed x while we waited */
            if (!(BlkD(x,File)->status & Fs_ODBC)) {
               MUTEX_UNLOCKID(BlkD(x,File)->mutexid);
               runerr(1100, x);
               }
#endif                                  /* Concurrent */
            fp = BlkLoc(x)->File.fd.sqlf;
            rc = SQLRowCount(fp->hstmt, &numrows);
#ifdef Concurrent
            MUTEX_UNLOCKID(BlkD(x,File)->mutexid);
#endif                                  /* Concurrent */
            if (rc != SQL_SUCCESS) {
              //TODO: handle failure
            }
            return C_integer(numrows);
            }
#endif                                  /* ISQL */
#ifdef Messaging
         if ((status & Fs_Messaging) &&
             strcmp(BlkD(x,File)->fd.mf->tp->uri.scheme, "pop") == 0) {
            /* The messages not yet read or deleted. */
            struct Mpoplist *head, *p;
            C_integer count = 0;
            head = (struct Mpoplist *)BlkD(x,File)->fd.mf->data;
            if (head != NULL)
               for (p = head->next; p != head; p = p->next)
                  count++;
            return C_integer count;
            }
#endif                                  /* Messaging */
         runerr(1100, x); /* not ODBC file */
         }
      default: {
         /*
          * Try to convert it to a string.
          */
         if !cnv:tmp_string(x) then
            runerr(112, x);     /* no notion of size */
         inline {
            return C_integer StrLen(x);
            }
         }
      }
end


#ifdef UniconUnicode
"unicode(s) - treat s as Unicode text: tag the descriptor and cache a"
" codepoint count if the UTF-8 bytes are non-ASCII. Same bytes, new view."
" Pure ASCII is left untagged. Already tagged: fill in a missing count."
" For a cset, return a cset with the same members tagged as codepoints."

function{1} unicode(s)

   if is:cset(s) then {
      abstract {
         return cset
         }
      body {
         tended struct descrip result;
         if (!cs_unicode(&s, &result))
            runerr(0);
         return result;
         }
      }
   else {
   if !cnv:string(s) then
      runerr(103, s)

   abstract {
      return string
      }

   body {
      /*
       * s may be the caller's own variable in a compiled program:
       *  the tag goes on a copy.
       */
      struct descrip r;
      word uq_ncps;

      r = s;
      if (IsUniQual(r)) {
         if (CpCount(r) == CpCountSentinel) {
            uq_scan((unsigned char *)StrLoc(r), StrLen(r), &uq_ncps);
            if ((uword)uq_ncps <= CpCountMax)
               SetCpCount(r, uq_ncps);
            }
         }
      else if (uq_scan((unsigned char *)StrLoc(r), StrLen(r), &uq_ncps)) {
         SetUniQual(r);
         if ((uword)uq_ncps <= CpCountMax)
            SetCpCount(r, uq_ncps);
         }
      return r;
      }
   }
end
#endif                                  /* UniconUnicode */


"bytes(s) - the byte view of s: the same bytes with the Unicode tag"
" cleared, so * and [] count bytes. The inverse of unicode(s)."
" For a cset, return the same members untagged (none may be above 255)."
" A value that is neither is converted to a string first. In a build"
" without Unicode, a string is already bytes and is the result."

function{1} bytes(s)

   if is:cset(s) then {
      abstract {
         return cset
         }
      body {
#ifdef UniconUnicode
         tended struct descrip result;
         switch (cs_bytes(&s, &result)) {
            case 0: runerr(0);
            case -1: runerr(205, s);
            }
         return result;
#else                                   /* UniconUnicode */
         return s;
#endif                                  /* UniconUnicode */
         }
      }
   else {
   if !cnv:string(s) then
      runerr(103, s)

   abstract {
      return string
      }

   body {
#ifdef UniconUnicode
      /*
       * s may be the caller's own variable in a compiled program:
       *  the tag is cleared on a copy, by a full-dword write.
       */
      struct descrip r;

      r = s;
      SetStrLen(r, StrLen(r));
      return r;
#else                                   /* UniconUnicode */
      return s;
#endif                                  /* UniconUnicode */
      }
   }
end


"=x - tab(match(x)).  Reverses effects if resumed."

operator{*} = tabmat(x)
   /*
    * x must be (convertible to) a string, or a pattern.
    */
#ifdef PatternType
   if is:pattern(x) then {
      abstract {
         return string
         }
      body {
         word oldpos;
         int start;
         int stop;
         struct b_pattern *pattern = NULL;

         tended struct b_pelem *phead = NULL;

         char * pattern_subject;
         int subject_len;
#ifdef UniconUnicode
         word uq_from, uq_n;
         struct descrip uq_res;         /* suspended at once, not tended */
#endif                                  /* UniconUnicode */
#if !ConcurrentCOMPILER
         CURTSTATE();
#endif                                  /* ConcurrentCOMPILER */
         /*
          * set cursor position, and subject to match
          */
         oldpos = k_pos;
         phead = (struct b_pelem *)ResolvePattern(BlkD(x, Pattern));
         /*
          * ResolvePattern can allocate, so the collector may have moved
          *  the pattern block and the subject: read both after it.
          */
         pattern = (struct b_pattern *)BlkD(x, Pattern);
         pattern_subject = StrLoc(k_subject);
         subject_len = StrLen(k_subject);

#ifdef UniconUnicode
         /*
          * internal_match moves &pos itself as a byte cursor that stays
          *  on character boundaries. On a tagged &subject, &pos counts
          *  characters: hand it the byte cursor, then count the
          *  characters matched, and take a match only if it ends on a
          *  character boundary, as =s does.
          */
         if (IsUniQual(k_subject)) {
            unsigned char *uq_b = (unsigned char *)pattern_subject;
            uq_from = uq_seek_cp(uq_b, subject_len, k_pos - 1);
            k_pos = uq_from + 1;
            if (internal_match(pattern_subject, subject_len,
                   pattern->stck_size, x, phead, &start, &stop, k_pos, 1)
                && (uq_b = (unsigned char *)StrLoc(k_subject),  /* may move */
                    uq_n = uq_span(uq_b, subject_len, uq_from, stop)) >= 0) {
               k_pos = oldpos + uq_n;
               EVVal(k_pos, E_Spos);
               MakeStr(StrLoc(k_subject) + start, stop - start, &uq_res);
               uq_n = uq_span(uq_b, subject_len, start, stop);
               if (uq_n >= 0 && uq_n < stop - start) {
                  SetUniQual(uq_res);
                  if ((uword)uq_n <= CpCountMax)
                     SetCpCount(uq_res, uq_n);
                  }
               suspend uq_res;
               }
            if (oldpos > UqPosLen(k_subject) + 1)
               runerr(205, kywd_pos);
            k_pos = oldpos;
            EVVal(k_pos, E_Spos);
            fail;
            }
#endif                                  /* UniconUnicode */

         /*
          * runs a pattern match in the Anchored Mode and returns
          * a sub-string if it succeeds.
          */
         if (internal_match(pattern_subject, subject_len, pattern->stck_size,
            x, phead, &start, &stop, k_pos, 1)){
            /*
             * Set new &pos.
             */
            k_pos = stop + 1;
            EVVal(k_pos, E_Spos);
            /*
             * Suspend sub-string that matches pattern.
             */
            suspend string(stop - start, StrLoc(k_subject)+ start);
            }
         /*
          * If =p is resumed, restore &pos to where it was before the
          *  match and fail, as =s does.
          */
         if (oldpos > StrLen(k_subject) + 1)
            runerr(205, kywd_pos);
         else {
            k_pos = oldpos;
            EVVal(k_pos, E_Spos);
            }
         fail;
         }
      }

   else if !cnv:string(x) then {
#else                                   /* PatternType */
   if !cnv:string(x) then {
#endif                                  /* PatternType */
      runerr(103, x)
      }
   else {
      abstract {
         return string
         }
      body {
         register word l;
         register char *s1, *s2;
         C_integer i, j;
         CURTSTATE();

         /*
          * Make a copy of &pos.
          */
         i = k_pos;

#ifdef UniconUnicode
         /*
          * On a tagged &subject, &pos counts characters: compare at the
          * byte offset of &pos, advance &pos by the characters matched,
          * and fail if the match would end inside a character.
          */
         if (IsUniQual(k_subject)) {
            unsigned char *uq_b = (unsigned char *)StrLoc(k_subject);
            word uq_blen = StrLen(k_subject);
            word uq_bpos = uq_seek_pos(&k_subject, i - 1), uq_n;

            if (uq_blen - uq_bpos < StrLen(x))
               fail;
            if (memcmp(StrLoc(x), uq_b + uq_bpos, StrLen(x)) != 0)
               fail;
            uq_n = uq_span(uq_b, uq_blen, uq_bpos, uq_bpos + StrLen(x));
            if (uq_n < 0)
               fail;
            uq_seek_note(&k_subject, i - 1 + uq_n, uq_bpos + StrLen(x));
            k_pos += uq_n;
            EVVal(k_pos, E_Spos);

            suspend x;

            /* &subject may have changed meanwhile, tagged or not */
            if (i > (IsUniQual(k_subject) ? uq_count(&k_subject) :
                     (word)StrLen(k_subject)) + 1)
               runerr(205, kywd_pos);
            else {
               k_pos = i;
               EVVal(k_pos, E_Spos);
               }
            fail;
            }
#endif                                  /* UniconUnicode */

         /*
          * Fail if &subject[&pos:0] is not of sufficient length to contain x.
          */
         j = StrLen(k_subject) - i + 1;
         if (j < StrLen(x))
            fail;

         /*
          * Get pointers to x (s1) and &subject (s2). Compare them on a
          * byte-wise basis and fail if s1 doesn't match s2 for *s1 characters.
          */
         s1 = StrLoc(x);
         s2 = StrLoc(k_subject) + i - 1;
         l = StrLen(x);
         while (l-- > 0) {
            if (*s1++ != *s2++)
               fail;
            }

         /*
          * Increment &pos to tab over the matched string and suspend the
          *  matched string.
          */
         l = StrLen(x);
         k_pos += l;

         EVVal(k_pos, E_Spos);

         suspend x;

         /*
          * tabmat has been resumed, restore &pos and fail. &subject may
          *  have changed meanwhile, and a tagged one counts characters.
          */
         if (i > UqPosLen(k_subject) + 1)
            runerr(205, kywd_pos);
         else {
            k_pos = i;
            EVVal(k_pos, E_Spos);
            }
         fail;
         }
      }
end


"i to j by k - generate successive values."

operator{*} ... toby(from, to, by)

   if cnv:(exact)C_integer(by) && cnv:(exact)C_integer(from) then {
         if !cnv:C_integer(to) then { runerr(101, to) }
         abstract {
            return integer
            }
         inline {
#if !ConcurrentCOMPILER
            CURTSTATVAR();
#endif                                  /* !ConcurrentCOMPILER */
            /*
             * by must not be zero.
             */
            if (by == 0) {
               irunerr(211, by);
               errorfail;
               }
            /*
             * Count up or down (depending on relationship of from and to)
             *  and suspend each value in sequence, failing
             *  when the limit has been exceeded, or when the next value
             *  would not fit in a word.
             */
            if (by > 0)
               for ( ; from <= to; from += by) {
                  suspend C_integer from;
                  if (from > MaxLong - by)
                     break;
                  }
            else
               for ( ; from >= to; from += by) {
                  suspend C_integer from;
                  if (from < MinLong - by)
                     break;
                  }
               fail;
               }
         }
   else if cnv:C_double(from) && cnv:C_double(to) && cnv:C_double(by) then {
            abstract { return real }
            inline {
#if !ConcurrentCOMPILER
               CURTSTATVAR();
#endif                                    /* ConcurrentCOMPILER */
               if (by == 0) {
                  irunerr(211, by);
                  errorfail;
                  }
               if (by > 0)
                  for ( ; from <= to; from += by) {
                     suspend C_double from;
                     }
               else
                  for ( ; from >= to; from += by) {
                     suspend C_double from;
                  }
               fail;
               }
            }
   else if cnv:(exact) integer(by) then { /* step by a large integer */
   arith_case(from,to) of {
   C_integer: {
   abstract { return integer }
   inline { fail; }
      }
   integer: {
   abstract { return integer }
   inline { fail; }
      }
   C_double: {
   abstract { return real }
   inline { fail; }
      }
      }
   }
else runerr(102, by)
end


"i to j - generate successive values."

operator{*} ... to(from, to)

   /*
    * As in i to j by 1: an integer i makes j an integer.
    */
   if cnv:(exact)C_integer(from) then {
      if !cnv:C_integer(to) then { runerr(101, to) }
      abstract {
         return integer
         }
      inline {
         for ( ; from <= to; ++from) {
            suspend C_integer from;
            if (from == to)
               break;
            }
         fail;
         }
      }
   else arith_case (from, to) of {
      C_integer: {
         abstract {
            return integer
            }
         inline {
            for ( ; from <= to; ++from) {
               suspend C_integer from;
               if (from == to)
                  break;
               }
            fail;
            }
         }
      integer : {
         abstract {
            return integer
            }
         inline {
            tended struct descrip d1, d2;
            d1 = onedesc;
            for ( ; bigcmp(&from, &to)<=0; from=d2) {
               suspend from;
               bigadd(&from, &d1, &d2);
               }
            fail;
            }
         }
      C_double: {
         abstract {
            return real
            }
         inline {
            for ( ; from <= to; ++from) {
               suspend C_double from;
               }
            fail;
            }
         }
            }
end


" [x1, x2, ... ] - create an explicitly specified list."

operator{1} [...] llist(elems[n])
   abstract {
      return new list(type(elems))
      }
   body {
      tended struct b_list *hp;
      word nslots;

      nslots = n;
      if (nslots == 0)
         nslots = MinListSlots;

      /*
       * Allocate the list and a list block.
       */
      Protect(hp = alclist_raw(n, nslots), runerr(0));

      /*
       * Assign each argument to a list element.
       */
      memmove(hp->listhead->Lelem.lslots, elems, n * sizeof(struct descrip));

/*  Not quite right -- should be after list() returns in case it fails */
      Desc_EVValD(hp, E_Lcreate, D_List);

      return list(hp);
      }
end

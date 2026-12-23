/*
 * File: oref.r
 *  Contents: bang, random, sect, subsc
 */

#ifdef UniconUnicode
/*
 * uq_tvlen - make the substring variable tv cover n positions of the
 *  string it names as that string is now: n characters if it is
 *  tagged, n bytes if not.  Positions that the string no longer has
 *  count one byte each, so the length reaches past its end as it
 *  does for an untagged string.
 */
void uq_tvlen(dptr tv, word n)
{
   struct b_tvsubs *bp = BlkD(*tv, Tvsubs);
   struct descrip v;
   word from = bp->sspos - 1, b, k;

   deref(&bp->ssvar, &v);
   if (!is:string(v) || from > StrLen(v))
      return;
   if (IsUniQual(v)) {
      for (b = from, k = 0; k < n && b < StrLen(v); k++)
         b += uq_char_width((unsigned char *)StrLoc(v) + b, StrLen(v) - b);
      bp->sslen = b - from + (n - k);
      }
   else
      bp->sslen = n;
}
#endif                                  /* UniconUnicode */

"!x - generate successive values from object x."

operator{*} ! bang(underef x -> dx)
   declare {
      register C_integer i, j;
      tended union block *ep;
      struct hgstate state;
      char ch;
#ifdef UniconUnicode
      tended struct descrip uq_prev;
      word uq_i, uq_n, uq_next, uq_wn;
#endif                                  /* UniconUnicode */
      }

   if is:variable(x) && is:string(dx) then {
      abstract {
         return new tvsubs(type(x))
         }
      inline {
         /*
          * A nonconverted string from a variable is being banged.
          * On a tagged Unicon string each trap is one codepoint (full
          * UTF-8 width), matching s[i]. Untagged strings stay one byte
          * per trap. Re-check the tag after each assignment: replacing
          * a character can tag or untag the result.
          */
#ifdef UniconUnicode
         uq_prev = nulldesc;
         uq_i = -1;
         uq_n = uq_next = 0;
#endif                                  /* UniconUnicode */
         for (i = 1; ; i++) {
#ifdef UniconUnicode
            word n, bpos, w;
            unsigned char *bytes;

            if (IsUniQual(dx)) {
               /*
                * While the variable still holds the string of the step
                * just before (uq_prev, tended, keeps it alive), its
                * count and the byte offset of the next character carry
                * over, so a pass is one walk. Any other value is
                * counted and sought from the start.
                */
               if (uq_i == i - 1 && StrLoc(dx) == StrLoc(uq_prev) &&
                   dx.dword == uq_prev.dword) {
                  n = uq_n;
                  bpos = uq_next;
                  }
               else {
                  if (CpCount(dx) != CpCountSentinel)
                     n = CpCount(dx);
                  else
                     uq_scan((unsigned char *)StrLoc(dx), StrLen(dx), &n);
                  bpos = -1;
                  }
               if (i > n)
                  break;
               bytes = (unsigned char *)StrLoc(dx);
               if (bpos < 0)
                  bpos = uq_seek_cp(bytes, StrLen(dx), i - 1);
               w = uq_char_width(bytes + bpos, StrLen(dx) - bpos);
               uq_prev = dx;
               uq_i = i;
               uq_n = n;
               uq_next = bpos + w;
               uq_wn = n;
               suspend tvsubs(&x, bpos + 1, w);
               }
            else
#endif                                  /* UniconUnicode */
            {
               if (i > StrLen(dx))
                  break;
#ifdef UniconUnicode
               uq_wn = StrLen(dx);
#endif                                  /* UniconUnicode */
               suspend tvsubs(&x, i, (word)1);
               }
#ifdef UniconUnicode
            /*
             * A substring variable keeps its length in positions: an
             *  assignment through the trap can change how many bytes
             *  that is when the string it names is tagged.
             */
            if (is:tvsubs(x))
               uq_tvlen(&x, uq_wn);
#endif                                  /* UniconUnicode */
            deref(&x, &dx);
            if (!is:string(dx))
               runerr(103, dx);
            }
         }
      }
   else type_case dx of {
      integer: {
         abstract {
            return integer
            }
         inline {
            C_integer from=1, to;
            if (!cnv:C_integer(dx, to)) fail;
            if (to < 1) fail;
            for ( ; from <= to; from += 1) {
               suspend C_integer from;
               }
            }
         }
      list: {
         abstract {
            return type(dx).lst_elem
            }
         inline {
#if E_Lsub
            word xi = 0;
#endif                                  /* E_Lsub */

           /* static struct threadstate *curtstate;
            if (!curtstate) curtstate=&roottstate;*/

            EVValD(&dx, E_Lbang);

#ifdef Arrays
            ep = BlkD(dx,List)->listhead;
            if ((BlkType(ep)==T_Realarray || BlkType(ep)==T_Intarray) &&
                ArrKind(ep) != 0) {
               tended union block *ap = ep;
               word asize = BlkD(dx,List)->size;

               /*
                * The variable's offset is the element's index past the
                * header: see ArrFirst().
                */
               for (i=0;i<asize;i++){
#if E_Lsub
                  ++xi;
                  EVVal(xi, E_Lsub);
#endif                                  /* E_Lsub */

                  suspend struct_var((word *)ap + ArrFirst(ap) + i, ap);
                  }
               }
            else if (BlkType(ep)==T_Realarray){
               tended struct b_realarray *ap =  ( struct b_realarray * ) ep;
               word asize = BlkD(dx,List)->size;

               for (i=0;i<asize;i++){
#if E_Lsub
                  ++xi;
                  EVVal(xi, E_Lsub);
#endif                                  /* E_Lsub */

                  suspend struct_var(&ap->a[i], ap);
                  }
               }
            else if ( BlkType(ep)==T_Intarray){
               tended struct b_intarray *ap =  ( struct b_intarray * ) ep;
               word asize = BlkD(dx,List)->size;

               for (i=0;i<asize;i++){
#if E_Lsub
                  ++xi;
                  EVVal(xi, E_Lsub);
#endif                                  /* E_Lsub */

                  suspend struct_var(&ap->a[i], ap);
                  }
               }
            else{
#endif                                  /* Arrays */


            /*
             * x is a list.  Chain through each list element block and for
             * each one, suspend with a variable pointing to each
             * element contained in the block.
             */
               for (ep = BlkD(dx,List)->listhead;
                  BlkType(ep) == T_Lelem;
                  ep = Blk(ep,Lelem)->listnext){
                  for (i = 0; i < Blk(ep,Lelem)->nused; i++) {
                     j = ep->Lelem.first + i;
                     if (j >= ep->Lelem.nslots)
                        j -= ep->Lelem.nslots;

#if E_Lsub
                     ++xi;
                     EVVal(xi, E_Lsub);
#endif                                  /* E_Lsub */

                     suspend struct_var(&ep->Lelem.lslots[j], ep);
                     }
                  }
#ifdef Arrays
               }
#endif                                  /* Arrays */
            }
         }

      file: {
         abstract {
            return string
               }
         body {
            FILE *fd;
            /*
             * A socket is read in pieces of MaxReadStr, other files in
             * smaller ones of MaxCvtLen, to which gzgets() adds a NUL.
             */
            char sbuf[MaxReadStr+1];
            register char *sptr;
            register C_integer slen, rlen;
            word status;
#ifdef Dbm
            datum key;
#endif                                  /* Dbm */
#if ConcurrentCOMPILER && defined(Graphics)
            CURTSTATE();
#endif                                  /* ConcurrentCOMPILER */

            /*
             * x is a file.  Read the next line into the string space
             *  and suspend the newly allocated string.
             */
            status = BlkLoc(dx)->File.status;

#ifdef PosixFns
#if HAVE_LIBSSL
            /*
             * Crypto handles are not line streams; fd.fp is the CryptoFile.
             */
            if (status & Fs_Crypto)
               fail;
#endif                                  /* HAVE_LIBSSL */
#if HAVE_LIBSSH
            /*
             * SSH sessions without a channel are not line streams.
             * Channels carry Fs_Socket and generate input lines below.
             */
            if ((status & Fs_SSH) && !(status & Fs_Socket))
               fail;
#endif                                  /* HAVE_LIBSSH */
#endif                                  /* PosixFns */

            fd = BlkD(dx,File)->fd.fp;

            if ((status & Fs_Read) == 0)
               runerr(212, dx);

            if (status & Fs_Writing) {
               fseek(fd, 0L, SEEK_CUR);
               BlkLoc(dx)->File.status &= ~Fs_Writing;
               }
            BlkLoc(dx)->File.status |= Fs_Reading;
            status = BlkLoc(dx)->File.status;

#ifdef PosixFns
            if (status & Fs_Socket) {
              /*
               * strbase/strfree below are per-thread.  The declaration at
               * the top of this body is only emitted for the graphics build.
               */
#if ConcurrentCOMPILER
              CURTSTATE();
#endif                                  /* ConcurrentCOMPILER */
              for (;;) {
                SetStrLen(result, 0);
                do {
                  if (ReadWaitClosed(dx, 0))
                    fail;
                  DEC_NARTHREADS;
                  if ((slen = sock_getstrg(sbuf, MaxReadStr, &dx)) == -1) {
                    /* EOF is no error; a last line without newline is a line */
                    INC_NARTHREADS_CONTROLLED;
                    if (StrLen(result) > 0)
                      break;
                    fail;
                  }
                  INC_NARTHREADS_CONTROLLED;
                  if (slen == -3) {
                    /* sock_getstrg sets errornumber/text */
                    sock_putback(&dx, StrLoc(result), StrLen(result));
                    fail;
                  }
                  if (slen == 1 && *sbuf == '\n')
                    break;
                  rlen = slen < 0 ? (word)MaxReadStr : slen;

                  Protect(reserve(Strings, rlen), runerr(0));
                  if (StrLen(result) > 0 && !InRange(strbase,StrLoc(result),strfree)) {
                    Protect(reserve(Strings, StrLen(result)+rlen), runerr(0));
                    Protect((StrLoc(result) = alcstr(StrLoc(result),StrLen(result))), runerr(0));
                  }

                  Protect(sptr = alcstr(sbuf,rlen), runerr(0));
                  if (StrLen(result) == 0)
                    StrLoc(result) = sptr;
                  SetStrLen(result, StrLen(result) + (rlen));
                  if (StrLoc(result) [ StrLen(result) - 1 ] == '\n') {
                    SetStrLen(result, StrLen(result) - 1); break;
                  }
                  else { /* no newline to trim; EOF? */
                  }
                }
                while (slen > 0);
                UqMaybeTagRead(result, BlkD(dx,File)->status);  /* "i": as read() */
                suspend result;
              }
            }
#endif                  /* PosixFns */

#ifdef Messaging
            if (status & Fs_Messaging) {
               struct MFile *mf = (struct MFile *)fd;
               if (!MFIN(mf, READING)) {
                  Mstartreading(mf);
                  }
               if (strcmp(mf->tp->uri.scheme, "pop") == 0) {
                  char buf[100];
                  unsigned msgnum;

                  msgnum = 1;
                  for (;;) {
                     snprintf(buf, sizeof(buf), "%u", msgnum);
                     switch (Mpop_retrieve(mf, buf, &result)) {
                        case 1:  break;
                        case 0:  fail;
                        case -2: runerr(0);
                        default: runerr(1212, dx);
                        }

                     suspend result;
                     msgnum++;
                     }
                  }
               }
#endif                                  /* Messaging */

#ifdef Dbm
            if (status & Fs_Dbm) {
               key = dbm_firstkey((DBM *)fd);
               }
#endif                                  /* Dbm */
            for (;;) {
               SetStrLen(result, 0);
               do {

#ifdef Graphics
                  pollctr >>= 1; pollctr++;
                  if (status & Fs_Window) {
                     slen = wgetstrg(sbuf,MaxCvtLen,fd);
                     if (slen == -1)
                        runerr(141);
                     else if (slen < -1)
                        runerr(143);
                     }
                  else
#endif                                  /* Graphics */

#if HAVE_LIBZ
                  if (status & Fs_Compress) {
                      if (gzeof((gzFile)fd)) fail;
                      if (gzgets((gzFile)fd,sbuf,MaxCvtLen+1) == Z_NULL) {
                          /* the end of the file, found by reading */
                          if (gzeof((gzFile)fd)) fail;
                          runerr(214);
                         }
                     slen = strlen(sbuf);
                     if (slen==MaxCvtLen && sbuf[slen-1]!='\n') slen = -2;
                     else if (slen > 0 && sbuf[slen-1] == '\n') {
                        sbuf[slen-1] = '\0';
                        slen--;
                        }
                     }
                  else
#endif                                  /* HAVE_LIBZ */


#ifdef ReadDirectory
#if !NT || defined(NTGCC)
                  if (status & Fs_Directory) {
                     struct dirent *d;
                     char *s, *p=sbuf;
                     DEC_NARTHREADS;
                     d = readdir((DIR *)fd);
                     INC_NARTHREADS_CONTROLLED;
                     if (d == NULL) fail;
                     s = d->d_name;
                     slen = 0;
                     while(*s && slen++ < MaxCvtLen)
                        *p++ = *s++;
                     if (slen == MaxCvtLen)
                        slen = -2;
                  }
                  else
#endif                                  /* !NT */
#endif                                  /* ReadDirectory */

#ifdef Dbm
                  if (status & Fs_Dbm) {
                     DBM *db = (DBM *)fd;
                     datum content;
                     int i;

                     if (key.dptr == NULL)
                        fail;
                     content = dbm_fetch(db, key);
                     if (content.dsize > MaxCvtLen)
                        slen = MaxCvtLen;
                     else
                        slen = content.dsize;
                     for (i = 0; i < slen; i++)
                        sbuf[i] = ((char *)(content.dptr))[i];
                     key = dbm_nextkey(db);
                  }
                  else
#endif                                  /* Dbm */

                  {
                  if (ReadWaitClosed(dx, 0))
                     fail;
                  if ((slen = getstrg(sbuf,MaxCvtLen,&dx)) == -1)
                     fail;
                  }
                  rlen = slen < 0 ? (word)MaxCvtLen : slen;

                  Protect(reserve(Strings, rlen), runerr(0));
#if ConcurrentCOMPILER
                  CURTSTATE();
#endif                                  /* ConcurrentCOMPILER */
                  if (!InRange(strbase,StrLoc(result),strfree)) {
                     Protect(reserve(Strings, StrLen(result)+rlen), runerr(0));
                     Protect((StrLoc(result) = alcstr(StrLoc(result),
                        StrLen(result))), runerr(0));
                     }

                  Protect(sptr = alcstr(sbuf,rlen), runerr(0));
                  if (StrLen(result) == 0)
                     StrLoc(result) = sptr;
                  SetStrLen(result, StrLen(result) + (rlen));
                  } while (slen < 0);
               UqMaybeTagRead(result, BlkD(dx,File)->status);  /* "i": as read() */
               suspend result;
               }
            }
         }

      table: {
         abstract {
            return type(dx).tbl_val ++ new tvtbl(type(dx))
            }
         inline {
            struct b_tvtbl *tp;

            EVValD(&dx, E_Tbang);

            /*
             * x is a table.  Chain down the element list in each bucket
             * and suspend a variable pointing to each element in turn.
             */
            for (ep = hgfirst(BlkLoc(dx), &state); ep != 0;
               ep = hgnext(BlkLoc(dx), &state, ep)) {
                  EVValD(&(Blk(ep,Telem)->tval), E_Tval);

                  Protect(tp = alctvtbl(&dx, &ep->Telem.tref, ep->Telem.hashnum), runerr(0));
                  suspend tvtbl(tp);
                  }
            }
         }

      set: {
         abstract {
            return store[type(dx).set_elem]
            }
         inline {
            EVValD(&dx, E_Sbang);
            /*
             *  This is similar to the method for tables except that a
             *  value is returned instead of a variable.
             */
            for (ep = hgfirst(BlkLoc(dx), &state); ep != 0;
               ep = hgnext(BlkLoc(dx), &state, ep)) {
                  EVValD(&(ep->Selem.setmem), E_Sval);
                  suspend ep->Selem.setmem;
                  }
            }
         }

      record: {
         abstract {
            return type(dx).all_fields
               }
         inline {
            /*
             * x is a record.  Loop through the fields and suspend
             * a variable pointing to each one.  An object's __s and
             * __m fields are left out, as in *x and x[i].
             */

            EVValD(&dx, E_Rbang);

            j = Blk(BlkD(dx,Record)->recdesc,Proc)->nfields;
            i = (Blk(BlkD(dx,Record)->recdesc,Proc)->ndynam == -3) ? 2 : 0;
            for ( ; i < j; i++) {
               EVVal(i+1, E_Rsub);
               suspend struct_var(&BlkLoc(dx)->Record.fields[i],
                  BlkD(dx, Record));
               }
            }
         }

      default:
         if cnv:tmp_string(dx) then {
            abstract {
               return string
               }
            inline {
               /*
                * A (converted or non-variable) string is being banged.
                * Tagged Unicon strings yield one codepoint at a time,
                * the same values as s[i]. Untagged strings stay one
                * byte each.
                */
#ifdef UniconUnicode
               if (IsUniQual(dx)) {
                  unsigned char *bytes = (unsigned char *)StrLoc(dx);
                  word ncps, cp, bpos, w;

                  if (CpCount(dx) != CpCountSentinel)
                     ncps = CpCount(dx);
                  else
                     uq_scan(bytes, StrLen(dx), &ncps);
                  /*
                   * bpos carries over from one character to the next, so
                   * a pass is one walk. It is a byte offset, which stays
                   * valid when a collection moves dx.
                   */
                  bpos = 0;
                  for (cp = 0; cp < ncps; cp++, bpos += w) {
                     /* refetch: a collection during suspend can move dx */
                     bytes = (unsigned char *)StrLoc(dx);
                     w = uq_char_width(bytes + bpos, StrLen(dx) - bpos);
                     if (w == 1) {
                        ch = bytes[bpos];
                        suspend string(1, (char *)&allchars[FromAscii(ch) & 0xFF]);
                        }
                     else {
                        /*
                         * A multi-byte character, tagged with count 1 as
                         *  s[i] gives it. A string operand (Qual(x)) is
                         *  pointed into; a tagged cset converted into a
                         *  temporary buffer is copied out of it first.
                         */
                        struct descrip uq_res;  /* suspended at once */
                        if (Qual(x))
                           MakeStr((char *)(bytes + bpos), w, &uq_res);
                        else {
                           char *uq_s;
                           /* make room first: a collection can move dx */
                           Protect(reserve(Strings, w), runerr(0));
                           bytes = (unsigned char *)StrLoc(dx);
                           Protect(uq_s = alcstr((char *)(bytes + bpos), w),
                                   runerr(0));
                           MakeStr(uq_s, w, &uq_res);
                           }
                        SetUniQual(uq_res);
                        SetCpCount(uq_res, 1);
                        suspend uq_res;
                        }
                     }
                  }
               else {
#endif                                  /* UniconUnicode */
                  for (i = 1; i <= StrLen(dx); i++) {
                     ch = *(StrLoc(dx) + i - 1);
                     suspend string(1, (char *)&allchars[FromAscii(ch) & 0xFF]);
                     }
#ifdef UniconUnicode
                  }
#endif                                  /* UniconUnicode */
               }
            }
         else
            runerr(116, dx);
      }

   inline {
      fail;
      }
end


"?x - produce a randomly selected element of x."

operator{0,1} ? random(underef x -> dx)

#ifndef LargeInts
   declare {
      C_integer v = 0;
      }
#endif                                  /* LargeInts */

   if is:variable(x) && is:string(dx) then {
      abstract {
         return new tvsubs(type(x))
         }
      body {
         C_integer val;
         word ri;
         int rc;

         /*
          * A string from a variable. Produce a one-character substring
          * trapped variable. On a tagged Unicon string the range is
          * codepoints and the trap spans the full UTF-8 character.
          */
#ifdef UniconUnicode
         if (IsUniQual(dx)) {
            word ncps, bpos, w;
            unsigned char *bytes;

            if (CpCount(dx) != CpCountSentinel)
               ncps = CpCount(dx);
            else
               uq_scan((unsigned char *)StrLoc(dx), StrLen(dx), &ncps);
            if (ncps <= 0)
               fail;
            if ((rc = rng_index(ncps, &ri)) != 0)
               runerr(rc);
            bytes = (unsigned char *)StrLoc(dx);
            bpos = uq_seek_cp(bytes, StrLen(dx), ri);
            w = uq_char_width(bytes + bpos, StrLen(dx) - bpos);
            return tvsubs(&x, bpos + 1, w);
            }
#endif                                  /* UniconUnicode */
         if ((val = StrLen(dx)) <= 0)
            fail;
         if ((rc = rng_index(val, &ri)) != 0)
            runerr(rc);
         return tvsubs(&x, ri + 1, (word)1);
         }
      }
   else type_case dx of {
      string: {
         /*
          * x is a string, but it is not a variable. Produce a
          *   random character in it as the result; a substring
          *   trapped variable is not needed.
          */
         abstract {
            return string
            }
         body {
            C_integer val;
            word ri;
            int rc;

#ifdef UniconUnicode
            if (IsUniQual(dx)) {
               word ncps, bpos, w;
               unsigned char *bytes;

               if (CpCount(dx) != CpCountSentinel)
                  ncps = CpCount(dx);
               else
                  uq_scan((unsigned char *)StrLoc(dx), StrLen(dx), &ncps);
               if (ncps <= 0)
                  fail;
               if ((rc = rng_index(ncps, &ri)) != 0)
                  runerr(rc);
               bytes = (unsigned char *)StrLoc(dx);
               bpos = uq_seek_cp(bytes, StrLen(dx), ri);
               w = uq_char_width(bytes + bpos, StrLen(dx) - bpos);
               if (w == 1)
                  return string(1, (char *)&allchars[bytes[bpos] & 0xFF]);
               else {
                  /* a multi-byte character, tagged with count 1 as s[i] */
                  struct descrip uq_res;        /* returned at once */
                  MakeStr(StrLoc(dx) + bpos, w, &uq_res);
                  SetUniQual(uq_res);
                  SetCpCount(uq_res, 1);
                  return uq_res;
                  }
               }
#endif                                  /* UniconUnicode */
            if ((val = StrLen(dx)) <= 0)
               fail;
            if ((rc = rng_index(val, &ri)) != 0)
               runerr(rc);
            return string(1, StrLoc(dx) + ri);
            }
         }

      cset: {
         /*
          * x is a cset.  Convert it to a string, select a random character
          *  of that string and return it. A substring trapped variable is
          *  not needed.
          */
         if !cnv:tmp_string(dx) then
            { /* cannot fail */ }
         abstract {
            return string
            }
         body {
            C_integer val;
            char ch;
            word ri;
            int rc;

            if ((val = StrLen(dx)) <= 0)
               fail;
#ifdef UniconUnicode
            /*
             * A tagged cset converts to a tagged string: pick a
             *  character, not a byte, and copy it out of the temporary.
             */
            if (IsUniQual(dx)) {
               unsigned char *uq_b = (unsigned char *)StrLoc(dx);
               word uq_pos;
               int uq_w;
               char *uq_s, uq_ch[4];
               struct descrip uq_res;   /* returned at once, not tended */
               val = UqPosLen(dx);
               if ((rc = rng_index(val, &ri)) != 0)
                  runerr(rc);
               uq_pos = uq_seek_cp(uq_b, StrLen(dx), ri);
               uq_w = uq_char_width(uq_b + uq_pos, StrLen(dx) - uq_pos);
               if (uq_w == 1)
                  return string(1, (char *)&allchars[uq_b[uq_pos] & 0xFF]);
               memcpy(uq_ch, uq_b + uq_pos, uq_w);
               Protect(uq_s = alcstr(uq_ch, uq_w), runerr(0));
               MakeStr(uq_s, uq_w, &uq_res);
               SetUniQual(uq_res);
               SetCpCount(uq_res, 1);
               return uq_res;
               }
#endif                                  /* UniconUnicode */
            if ((rc = rng_index(val, &ri)) != 0)
               runerr(rc);
            ch = *(StrLoc(dx) + ri);
            return string(1, (char *)&allchars[FromAscii(ch) & 0xFF]);
            }
         }

      list: {
         abstract {
            return type(dx).lst_elem
            }
         /*
          * x is a list.  Set i to a random number in the range [1,*x],
          *  failing if the list is empty.
          */
         body {
            C_integer val;
            register C_integer i, j;
            union block *bp;     /* doesn't need to be tended */
#if ConcurrentCOMPILER
            CURTSTATE();
#endif                                  /* ConcurrentCOMPILER */
            /*
             * Hold a shared list's lock from reading the size to locating
             * the element, or another thread can shrink it in between.
             */
            MUTEX_LOCKBLK_CONTROLLED(BlkD(dx,List), "?x: lock list");
            val = BlkD(dx,List)->size;
            if (val <= 0) {
               MUTEX_UNLOCKBLK(BlkD(dx,List), "?x: unlock list");
               fail;
               }
            {
            word ri;
            int rc;
            if ((rc = rng_index(val, &ri)) != 0) {
               MUTEX_UNLOCKBLK(BlkD(dx,List), "?x: unlock list");
               runerr(rc);
               }
            i = ri + 1;
            }

            EVValD(&dx, E_Lrand);
            EVVal(i, E_Lsub);

            bp = BlkD(dx,List)->listhead;

#ifdef Arrays
            if (BlkD(dx,List)->listtail!=NULL){
#endif                                  /* Arrays */

               j = 1;
               /*
               * Work down chain list of list blocks and find the block that
               *  contains the selected element.
               */
               while (i >= j + Blk(bp,Lelem)->nused) {
                  j += Blk(bp,Lelem)->nused;
                  bp = Blk(bp,Lelem)->listnext;
                  if (BlkType(bp) == T_List)
                     syserr("list reference out of bounds in random");
                  }
               /*
               * Locate the appropriate element and return a variable
               * that points to it.
               */
               i += Blk(bp,Lelem)->first - j;
               if (i >= bp->Lelem.nslots)
                  i -= bp->Lelem.nslots;
               MUTEX_UNLOCKBLK(BlkD(dx,List), "?x: unlock list");
               return struct_var(&(bp->Lelem.lslots[i]), bp);
#ifdef Arrays
               }
            MUTEX_UNLOCKBLK(BlkD(dx,List), "?x: unlock list");
            if (ArrKind(bp) != 0)
               return struct_var((word *)bp + ArrFirst(bp) + i-1, bp);
            else if (BlkType(bp)==T_Realarray)
               return  struct_var(&((struct b_realarray *)(bp))->a[i-1], bp);
            else  /* if (Blk(bp, Intarray)->title==T_Intarray)     assumed to be int array*/
               return  struct_var(&((struct b_intarray *)(bp))->a[i-1], bp);
#endif                                  /* Arrays */

            }
         }

      table: {
         abstract {
            return type(dx).tbl_val ++ new tvtbl(type(dx))
            }
          /*
           * x is a table.  Set n to a random number in the range [1,*x],
           *  failing if the table is empty.
           */
         body {
            C_integer val;
            register C_integer i, j, n;
            union block *ep, *bp;   /* doesn't need to be tended */
            struct b_slots *seg;
            struct b_tvtbl *tp;
#if ConcurrentCOMPILER
            CURTSTATE();
#endif                                  /* ConcurrentCOMPILER */

            bp = BlkLoc(dx);
            val = Blk(bp,Table)->size;
            if (val <= 0)
               fail;
            {
            word ri;
            int rc;
            if ((rc = rng_index(val, &ri)) != 0)
               runerr(rc);
            n = ri + 1;
            }

            EVValD(&dx, E_Trand);
            EVVal(n, E_Tsub);

            /*
             * Walk down the hash chains to find and return the nth element
             *  as a variable.
             */
            for (i=0; i < HSegs && (seg = Blk(bp,Table)->hdir[i])!=NULL;i++)
               for (j = segsize[i] - 1; j >= 0; j--)
                  for (ep = seg->hslots[j];
                       BlkType(ep) == T_Telem;
                       ep = Blk(ep,Telem)->clink)
                     if (--n <= 0) {
                        Protect(tp = alctvtbl(&dx, &(ep->Telem.tref), (ep->Telem.hashnum)), runerr(0));
                        return tvtbl(tp);
                        }
            syserr("table reference out of bounds in random");
            }
         }

      set: {
         abstract {
            return store[type(dx).set_elem]
            }
         /*
          * x is a set.  Set n to a random number in the range [1,*x],
          *  failing if the set is empty.
          */
         body {
            C_integer val;
            register C_integer i, j, n;
            union block *bp, *ep;  /* doesn't need to be tended */
            struct b_slots *seg;
#if ConcurrentCOMPILER
            CURTSTATE();
#endif                                  /* ConcurrentCOMPILER */

            bp = BlkLoc(dx);
            val = Blk(bp,Set)->size;
            if (val <= 0)
               fail;
            {
            word ri;
            int rc;
            if ((rc = rng_index(val, &ri)) != 0)
               runerr(rc);
            n = ri + 1;
            }

            EVValD(&dx, E_Srand);
            /*
             * Walk down the hash chains to find and return the nth element.
             */
            for (i=0; i < HSegs && (seg = Blk(bp,Set)->hdir[i]) != NULL; i++)
               for (j = segsize[i] - 1; j >= 0; j--)
                  for (ep = seg->hslots[j]; ep != NULL; ep = Blk(ep,Selem)->clink)
                     if (--n <= 0) {
                        EVValD(&(ep->Selem.setmem), E_Selem);
                        return Blk(ep,Selem)->setmem;
                        }
            syserr("set reference out of bounds in random");
            }
         }

      record: {
         abstract {
            return type(dx).all_fields
            }
         /*
          * x is a record.  Set val to a random number in the range
          *  [1,*x] (*x is the number of fields), failing if the
          *  record has no fields.
          */
         body {
            C_integer val, i;
            C_integer skip;
            struct b_record *rec;  /* doesn't need to be tended */

            rec = BlkD(dx, Record);
            val = Blk(rec->recdesc,Proc)->nfields;
            skip = (Blk(rec->recdesc,Proc)->ndynam == -3) ? 2 : 0;   /* __s, __m */
            val -= skip;              /* as in *x and x[i] */
            if (val <= 0)
               fail;
            /*
             * Locate the selected element and return a variable
             * that points to it
             */
            {
            word ri;
            int rc;
            if ((rc = rng_index(val, &ri)) != 0)
               runerr(rc);
            i = ri;
            }
            EVValD(&dx, E_Rrand);
            EVVal(i + skip + 1, E_Rsub);
            return struct_var(&rec->fields[i + skip], rec);
            }
         }

      default: {

#ifdef LargeInts
         if !cnv:integer(dx) then
            runerr(113, dx)
#else                                   /* LargeInts */
         if !cnv:C_integer(dx,v) then
            runerr(113, dx)
#endif                                  /* LargeInts */

         abstract {
            return integer ++ real
            }
         body {
#ifdef LargeInts
            C_integer v;
            if (Type(dx) == T_Lrgint) {
               if (bigrand(&dx, &result) == RunError)  /* no memory, or the generator failed */
                  runerr(0);
               return result;
               }

            v = IntVal(dx);
#endif                                  /* LargeInts */

            /*
             * x is an integer, be sure that it's non-negative.
             */
            if (v < 0)
               runerr(205, dx);

            /*
             * val contains the integer value of x. If val is 0, return
             *  a real in the range [0,1), else return an integer in the
             *  range [1,val].
             */
            if (v == 0) {
               double r;
               int rc;
               if ((rc = rng_real(&r)) != 0)
                  runerr(rc);
               return C_double r;
               }
            else {
               word ri;
               int rc;
               if ((rc = rng_index(v, &ri)) != 0)
                  runerr(rc);
               return C_integer ri + 1;
               }
            }
         }
      }
end

"x[i:j] - form a substring or list section of x."

operator{0,1} [:] sect(underef x -> dx, i, j)
   declare {
      int use_trap = 0;
      }

   if is:list(dx) then {
      abstract {
         return type(dx)
         }
      /*
       * If it isn't a C integer, but is a large integer, fail on
       * the out-of-range index.
       */
      if !cnv:C_integer(i) then {
         if cnv : integer(i) then inline { fail; }
         runerr(101, i)
         }
      if !cnv:C_integer(j) then {
         if cnv : integer(j) then inline { fail; }
         runerr(101, j)
         }

      body {
         C_integer t;
         int rv;

         /*
          * Hold a shared list's lock while the bounds are checked and the
          * section is copied.
          */
         MUTEX_LOCKBLK_CONTROLLED(BlkD(dx,List), "x[i:j]: lock list");
         i = cvpos((long)i, (long)BlkD(dx,List)->size);
         j = cvpos((long)j, (long)BlkD(dx,List)->size);
         if (i == CvtFail || j == CvtFail) {
            MUTEX_UNLOCKBLK(BlkD(dx,List), "x[i:j]: unlock list");
            fail;
            }
         if (i > j) {
            t = i;
            i = j;
            j = t;
            }

#ifdef Arrays
         if (BlkD(dx,List)->listtail!=NULL){
#endif                                  /* Arrays */
            rv = cplist(&dx, &result, i, j);
#ifdef Arrays
               }
         else if ( BlkType(BlkD(dx,List)->listhead)==T_Realarray){
            rv = cprealarray(&dx, &result, i, j);
            }
         else /*if ( BlkType(BlkD(dx,List)->listhead)==T_Intarray)*/{
            rv = cpintarray(&dx, &result, i, j);
            }
#endif                                  /* Arrays */
         MUTEX_UNLOCKBLK(BlkD(dx,List), "x[i:j]: unlock list");
         if (rv == RunError)
            runerr(0);
         return result;
         }
      }
   else {

      /*
       * x should be a string. If x is a variable, we must create a
       *  substring trapped variable.
       */
      if is:variable(x) && is:string(dx) then {
         abstract {
            return new tvsubs(type(x))
            }
         inline {
            use_trap = 1;
            }
         }
      else if cnv:string(dx) then
         abstract {
            return string
            }
      else
         runerr(110, dx)

      /*
       * If it isn't a C integer, but is a large integer, fail on
       * the out-of-range index.
       */
      if !cnv:C_integer(i) then {
         if cnv : integer(i) then inline { fail; }
         runerr(101, i)
         }
      if !cnv:C_integer(j) then {
         if cnv : integer(j) then inline { fail; }
         runerr(101, j)
         }

      body {
         C_integer t;
         word uq_total;

         /*
          * Unicode: positions are codepoints, as for move/tab/pos
          * (fscan.r); cvpos() works in either unit. A section is
          * scanned for a multi-byte character rather than inheriting
          * the source's tag, so the pure-ASCII "caf" from "café" is
          * untagged, as subs_asgn (oasgn.r) does.
          */
#ifdef UniconUnicode
         if (IsUniQual(dx)) {
            uq_total = uq_count(&dx);
            }
         else
#endif                                  /* UniconUnicode */
            uq_total = StrLen(dx);

         i = cvpos((long)i, (long)uq_total);
         if (i == CvtFail)
            fail;
         j = cvpos((long)j, (long)uq_total);
         if (j == CvtFail)
            fail;
         if (i > j) {                   /* convert section to substring */
            t = i;
            i = j;
            j = t - j;
            }
         else
            j = j - i;

#ifdef UniconUnicode
         if (IsUniQual(dx)) {
            unsigned char *uq_bytes = (unsigned char *)StrLoc(dx);
            word uq_bstart = uq_seek_pos(&dx, i - 1);
            word uq_bend = uq_seek_pos(&dx, i - 1 + j);
            word uq_blen = uq_bend - uq_bstart;

            if (use_trap) {
               return tvsubs(&x, uq_bstart+1, uq_blen);
               }
            else {
               tended struct descrip uq_result;
               word uq_ncps;
               int uq_tagged = uq_scan(uq_bytes+uq_bstart, uq_blen, &uq_ncps);
               MakeStr((char *)(uq_bytes+uq_bstart), uq_blen, &uq_result);
               if (uq_tagged) {
                  SetUniQual(uq_result);
                  if ((uword)uq_ncps <= CpCountMax)
                     SetCpCount(uq_result, uq_ncps);
                  }
               return uq_result;
               }
            }
         else
#endif                                  /* UniconUnicode */
            {
            if (use_trap) {
               return tvsubs(&x, i, j);
               }
            else
               return string(j, StrLoc(dx)+i-1);
            }
         }
      }
end

"x[y] - access yth character or element of x."

operator{0,1} [] subsc(underef x -> dx,y)
   declare {
      int use_trap = 0;
      }

   type_case dx of {
      file: {
         abstract {
            /*
             * A DBM database element is a table element trapped variable
             *  whose table is the file; the compiler sees a table of strings.
             */
            return string ++ integer ++ list ++
               new tvtbl(new table(string, string, null))
            }

         body {
            int status = BlkD(dx,File)->status;
#ifdef Dbm
            if (status & Fs_Dbm) {
               struct b_tvtbl *tp;

               EVValD(&dx, E_Tref);
               EVValD(&y, E_Tsub);
               Protect(tp = alctvtbl(&dx, &y, 0), runerr(0));
               return tvtbl(tp);
               }
            else
#endif                                  /* Dbm */
#ifdef Messaging
            if (status & Fs_Messaging) {
               tended char *c_y;
               long int msglen;
               struct MFile *mf = BlkD(dx,File)->fd.mf;
               if (!cnv:C_string(y, c_y)) {
                  runerr(103, y);
                  }
               if (mf == NULL) {
                  fail;
                  }
               if ((mf->resp == NULL) && !MFIN(mf, READING)){
                  Mstartreading(mf);
                  }
               if (mf->resp == NULL) {
                  fail;
                  }
               if (strcmp(c_y, "Status-Code") == 0 ||
                   strcmp(c_y, "code") == 0) {
                  return C_integer mf->resp->sc;
                  }
               else if (strcmp(c_y, "Reason-Phrase") == 0 ||
                        strcmp(c_y, "message") == 0) {
                  if (mf->resp->msg != NULL && (msglen = strlen(mf->resp->msg)) > 0) {
                     /*
                      * we could just return string(strlen(mf->resp->msg), mf->resp->msg)
                      * but mf->resp->msg could be gone by the time the result is accessed
                      * if the user called close() so, just allocate a string and return it.
                      */

                     MakeStr(alcstr(mf->resp->msg, msglen), msglen, &result);
                     return result;
                     }
                  else {
                     fail;
                     }
                  }
               else if (c_y[0] >= '0' && c_y[0] <= '9' &&
                        strcmp(mf->tp->uri.scheme, "pop") == 0) {
                  switch (Mpop_retrieve(mf, c_y, &result)) {
                     case 1:  break;
                     case 0:  fail;
                     case -2: runerr(0);
                     default: runerr(1212, dx);
                     }
                  return result;
                  }
               else {
                  char *val = tp_headerfield(mf->resp->header, c_y);
                  char *end;
                  tended char *tmp;
                  if (val == NULL) {
                     fail;
                     }

                  if (((end = strchr(val, '\r')) != NULL) ||
                     ((end = strchr(val, '\n')) != NULL)) {
                     Protect(tmp = alcstr(val, end-val), runerr(0));
                     return string(end-val, tmp);
                     }
                  else {
                     Protect(tmp = alcstr(val, strlen(val)), runerr(0));
                     return string(strlen(val), tmp);
                     }
                  }
               }
            else
#endif                                  /* Messaging */
               {
#ifdef PosixFns
               tended char *c_y;
               int peek_rc;
#ifdef Concurrent
               word peek_mtx = BlkD(dx,File)->mutexid;
#endif                                  /* Concurrent */
               if (!cnv:C_string(y, c_y))
                  runerr(103, y);
               if (status == 0)
                  runerr(174, dx);        /* a closed handle */

               /*
                * f["kind"] names the kind of handle open() made: "socket",
                * "tls", "ssh", "sftp" or "crypto".
                */
               if (strcasecmp(c_y, "kind") == 0) {
                  char *kind = NULL;
                  if (status & Fs_Socket)
                     kind = "socket";
#if HAVE_LIBSSL
                  if ((status & Fs_Socket) && (status & Fs_Encrypt))
                     kind = "tls";
                  if (status & Fs_Crypto)
                     kind = "crypto";
#endif                                  /* HAVE_LIBSSL */
#if HAVE_LIBSSH
                  if (status & Fs_SSH) {
                     struct SSHfile *ksf;
                     int sftp;
#ifdef Concurrent
                     MUTEX_LOCKID_CONTROLLED(peek_mtx);
#endif                                  /* Concurrent */
                     ksf = BlkD(dx,File)->fd.sshf;
                     if ((BlkD(dx,File)->status & Fs_SSH) == 0) {
#ifdef Concurrent
                        MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                        runerr(174, dx);
                        }
                     sftp = (ksf != NULL &&
                             (ksf->sfile != NULL || ksf->sdir != NULL));
#ifdef Concurrent
                     MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                     kind = sftp ? "sftp" : "ssh";
                     }
#endif                                  /* HAVE_LIBSSH */
                  if (kind != NULL)
                     return string(strlen(kind), kind);
                  }

#if HAVE_LIBSSL
               if (status & Fs_Crypto) {
                  struct CryptoFile *cf;
#ifdef Concurrent
                  MUTEX_LOCKID_CONTROLLED(peek_mtx);
#endif                                  /* Concurrent */
                  status = BlkD(dx,File)->status;
                  cf = BlkD(dx,File)->fd.cf;
                  if (cf == NULL || (status & Fs_Crypto) == 0) {
#ifdef Concurrent
                     MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                     runerr(174, dx);
                     }
                  /*
                   * r["engine"] on an engine is r itself, as
                   *  &random["engine"] is the installed engine.
                   */
                  if (cf->op == CRYPTO_OP_RAND &&
                      strcasecmp(c_y, "engine") == 0) {
#ifdef Concurrent
                     MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                     return dx;
                     }
                  peek_rc = crypto_peek(cf, c_y, &result);
#ifdef Concurrent
                  MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                  if (peek_rc == FILEPEEK_ERR)
                     runerr(1302, y);
                  if (peek_rc == FILEPEEK_FAIL)
                     fail;
                  return result;
                  }
#endif                                  /* HAVE_LIBSSL */
#if HAVE_LIBSSH
               if (status & Fs_SSH) {
                  struct SSHfile *sshf;
#ifdef Concurrent
                  MUTEX_LOCKID_CONTROLLED(peek_mtx);
#endif                                  /* Concurrent */
                  status = BlkD(dx,File)->status;
                  sshf = BlkD(dx,File)->fd.sshf;
                  if (sshf == NULL || (status & Fs_SSH) == 0) {
#ifdef Concurrent
                     MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                     runerr(174, dx);
                     }
                  peek_rc = ssh_peek(sshf, c_y, &result);
#ifdef Concurrent
                  MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                  if (peek_rc == FILEPEEK_ERR)
                     runerr(1331, y);
                  if (peek_rc == FILEPEEK_FAIL)
                     fail;
                  return result;
                  }
#endif                                  /* HAVE_LIBSSH */
#if HAVE_LIBSSL
               if ((status & Fs_Encrypt) && (status & Fs_Socket) &&
                   tls_peek_is_field(c_y)) {
                  SSL *ssl;
#ifdef Concurrent
                  MUTEX_LOCKID_CONTROLLED(peek_mtx);
#endif                                  /* Concurrent */
                  status = BlkD(dx,File)->status;
                  ssl = BlkD(dx,File)->fd.ssl;
                  if (ssl == NULL ||
                      ((status & Fs_Encrypt) == 0) ||
                      ((status & Fs_Socket) == 0)) {
#ifdef Concurrent
                     MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                     runerr(174, dx);
                     }
                  peek_rc = tls_peek(BlkD(dx,File), c_y, &result);
#ifdef Concurrent
                  MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                  if (peek_rc == FILEPEEK_ERR)
                     runerr(1326, y);
                  if (peek_rc == FILEPEEK_FAIL)
                     fail;
                  return result;
                  }
#endif                                  /* HAVE_LIBSSL */
               if (status & Fs_Socket) {
                  int s;
#ifdef Concurrent
                  MUTEX_LOCKID_CONTROLLED(peek_mtx);
#endif                                  /* Concurrent */
                  status = BlkD(dx,File)->status;
                  if ((status & Fs_Socket) == 0) {
#ifdef Concurrent
                     MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                     runerr(174, dx);
                     }
#if HAVE_LIBSSL
                  if (status & Fs_Encrypt) {
                     SSL *ssl = BlkD(dx,File)->fd.ssl;
                     if (ssl == NULL) {
#ifdef Concurrent
                        MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                        runerr(174, dx);
                        }
                     s = SSL_get_fd(ssl);
                     }
                  else
#endif                                  /* HAVE_LIBSSL */
                     s = BlkD(dx,File)->fd.fd;
                  peek_rc = sock_peek(s, c_y, &result);
#ifdef Concurrent
                  MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
#if HAVE_LIBSSL
                  if (peek_rc == FILEPEEK_ERR && (status & Fs_Encrypt))
                     runerr(1326, y);
#endif                                  /* HAVE_LIBSSL */
                  if (peek_rc == FILEPEEK_ERR)
                     runerr(1310, y);
                  if (peek_rc == FILEPEEK_FAIL)
                     fail;
                  return result;
                  }
#endif                                  /* PosixFns */
               runerr(114,dx);
               }
            }
         }

      list: {
         abstract {
            return type(dx).lst_elem
            }
         /*
          * Make sure that y is a C integer.
          */
         if !cnv:C_integer(y) then {
            /*
             * If it isn't a C integer, but is a large integer,
             * fail on the out-of-range index.
             */
            if cnv : integer(y) then inline { fail; }
            runerr(101, y)
            }
         body {
            word i, j;
            register union block *bp; /* doesn't need to be tended */
            struct b_list *lp;        /* doesn't need to be tended */

            EVValD(&dx, E_Lref);
            EVVal(y, E_Lsub);

            /*
             * Make sure that subscript y is in range.  Reload lp after
             * locking: the lock may wait through a collection, which can
             * move the list block.
             */
            lp = BlkD(dx, List);
            MUTEX_LOCKBLK_CONTROLLED(lp, "x[y]: lock list");
            lp = BlkD(dx, List);
            i = cvpos((long)y, (long)lp->size);
            if (i == CvtFail || i > lp->size){
               MUTEX_UNLOCKBLK(lp, "x[y]: unlock list");
               fail;
               }
            /*
             * Locate the list-element block containing the
             *  desired element.
             */
            bp = lp->listhead;

#ifdef Arrays
            if (lp->listtail!=NULL){
#endif                                  /* Arrays */
               /*
               * y is in range, so bp can never be null here. if it was, a memory
               * violation would occur in the code that follows, anyhow, so
               * exiting the loop on a NULL bp makes no sense.
               */
               j = 1;
               while (i >= j + Blk(bp,Lelem)->nused) {
                  j += bp->Lelem.nused;
                  bp = bp->Lelem.listnext;
                  }

               /*
               * Locate the desired element and return a pointer to it.
               */
               i += bp->Lelem.first - j;
               if (i >= bp->Lelem.nslots)
                  i -= bp->Lelem.nslots;
               MUTEX_UNLOCKBLK(BlkD(dx,List), "x[y]: unlock list");
               return struct_var(&bp->Lelem.lslots[i], bp);
#ifdef Arrays
            }
            else if (ArrKind(bp) != 0) {
               MUTEX_UNLOCKBLK(BlkD(dx,List), "x[y]: unlock list");
               return struct_var((word *)bp + ArrFirst(bp) + i-1, bp);
               }
            else if (BlkType(bp)==T_Realarray) {
               MUTEX_UNLOCKBLK(BlkD(dx,List), "x[y]: unlock list");
               return  struct_var(&((struct b_realarray *)(bp))->a[i-1], bp);
               }
            else { /* if (BlkType(bp)==T_Intarray)     assumed to be int array*/
               MUTEX_UNLOCKBLK(BlkD(dx,List), "x[y]: unlock list");
               return  struct_var(&((struct b_intarray *)(bp))->a[i-1], bp);
               }
#endif                                  /* Arrays */
            }
         }

      table: {
         abstract {
            store[type(dx).tbl_key] = type(y) /* the key might be added */
            return type(dx).tbl_val ++ new tvtbl(type(dx))
            }
         /*
          * x is a table.  Return a table element trapped variable
          *  representing the result; defer actual lookup until later.
          */
         body {
            uword hn;
            struct b_tvtbl *tp;

            EVValD(&dx, E_Tref);
            EVValD(&y, E_Tsub);

            hn = hash(&y);
            EVVal(hn, E_HashNum);
            Protect(tp = alctvtbl(&dx, &y, hn), runerr(0));
            return tvtbl(tp);
            }
         }

      record: {
         abstract {
            return type(dx).all_fields
            }
         /*
          * x is a record.  Convert y to an integer and be sure that it
          *  it is in range as a field number.
          */
         if !cnv:C_integer(y) then body {
            if (!cnv:tmp_string(y,y))
               runerr(101,y);
            else {
               register union block *bp;  /* doesn't need to be tended */
               register union block *bp2; /* doesn't need to be tended */
               register word i;
               register int len;
               char *loc;
               int nf;
               bp = BlkLoc(dx);
               bp2 = BlkD(dx,Record)->recdesc;
               nf = Blk(bp2,Proc)->nfields;
               loc = StrLoc(y);
               len = StrLen(y);
               for(i=0; i<nf; i++) {
                  if (len == StrLen(Blk(bp2,Proc)->lnames[i]) &&
                      !strncmp(loc, StrLoc(Blk(bp2,Proc)->lnames[i]), len)) {

                     EVValD(&dx, E_Rref);
                     EVVal(i+1, E_Rsub);

                     /*
                      * Found the field, return a pointer to it.
                      */
                     return struct_var(&(Blk(bp,Record)->fields[i]), bp);
                     }
                  }
               fail;
               }
            }
         else
         body {
            word i;
            register union block *bp; /* doesn't need to be tended */
            union block *rd;

            bp = BlkLoc(dx);
            rd = Blk(bp,Record)->recdesc;
            /*
             * check if the record is an object, if yes, add 2 to the subscript
             */

            if (Blk(rd,Proc)->ndynam == -3) {
                  i = cvpos(y, (word)(Blk(rd,Proc)->nfields-2));
                  /*
                   * Test for failure before adjusting: adding 2 to
                   *  CvtFail gives 0, which is not CvtFail any more and
                   *  would index the field before the first.
                   */
                  if (i == CvtFail)
                     fail;
                  i += 2;
                  }
               else {
                  i = cvpos(y, (word)(Blk(rd,Proc)->nfields));
                  }

            if (i == CvtFail || i > Blk(Blk(bp,Record)->recdesc,Proc)->nfields)
               fail;

            EVValD(&dx, E_Rref);
            EVVal(i, E_Rsub);

            /*
             * Locate the appropriate field and return a pointer to it.
             */
            return struct_var(&Blk(bp,Record)->fields[i-1], bp);
            }
         }

      default: {
         /*
          * An integer keyword: &random[s] reads the installed engine
          *  (rng_peek() in rmisc.r); any keyword with an integer index
          *  is subscripted as the string of its value.
          */
         if is:kywdint(x) then {
            abstract {
               return any_value
               }
            body {
               C_integer ci;
               word i;
               int rc;

               if (!cnv:C_integer(y, ci)) {
                  if (cnv:integer(y, result))
                     fail;
                  rc = rng_peek(&x, &y, &result);
                  if (rc == 0)
                     return result;
                  if (rc == -1)
                     fail;
                  if (rc != RngPeekNot)
                     runerr(rc, result);
                  runerr(101, y);
                  }
               if (!cnv:string(dx, result))
                  runerr(114, dx);
               i = cvpos(ci, StrLen(result));
               if (i == CvtFail || i > StrLen(result))
                  fail;
               return string(1, (char *)&allchars[
                  FromAscii(*(StrLoc(result)+i-1)) & 0xFF]);
               }
            }
         else if is:variable(x) && is:string(dx) then {
            abstract {
               return new tvsubs(type(x))
               }
            inline {
               use_trap = 1;
               }
            }
         else if cnv:tmp_string(dx) then
            abstract {
               return string
               }
         else
            runerr(114, dx)

         /*
          * Make sure that y is a C integer.
          */
         if !cnv:C_integer(y) then {
            /*
             * If it isn't a C integer, but is a large integer, fail on
             * the out-of-range index.
             */
            if cnv : integer(y) then inline { fail; }
            runerr(101, y)
            }

         body {
            char ch;
            word i;

#ifdef UniconUnicode
            if (is:string(dx) && IsUniQual(dx)) {
               /*
                * Tagged Unicon string: y is a codepoint index, not a
                * byte index. A string from a variable or a value
                * (use_trap, or x itself a string) is counted and sought
                * through the per-thread position cache (uq_count,
                * uq_seek_pos), so a loop over s[i] walks each character
                * once. A cset converted into a temporary buffer is
                * walked from the start, since its buffer is reused.
                */
               unsigned char *bytes = (unsigned char *)StrLoc(dx);
               word blen = StrLen(dx);
               word ncps, bpos;
               int uq_cache = use_trap || Qual(x);

               if (uq_cache)
                  ncps = uq_count(&dx);
               else if (CpCount(dx) != CpCountSentinel)
                  ncps = CpCount(dx);
               else
                  uq_scan(bytes, blen, &ncps);

               i = cvpos(y, ncps);
               if (i == CvtFail || i > ncps)
                  fail;

               if (uq_cache)
                  bpos = uq_seek_pos(&dx, i - 1);
               else
                  bpos = uq_seek_cp(bytes, blen, i - 1);

               /* a single extracted character is an untagged
                  qualifier */
               if (use_trap)
                  return tvsubs(&x, bpos+1, uq_char_width(bytes+bpos, blen-bpos));
               else {
                  /*
                   * x may have been converted (a tagged cset) into a
                   *  temporary buffer: copy the character out of it.
                   */
                  int w = uq_char_width(bytes+bpos, blen-bpos);
                  char uq_ch[4], *uq_s;
                  tended struct descrip uq_res;
                  if (w == 1)
                     return string(1, (char *)&allchars[bytes[bpos] & 0xFF]);
                  memcpy(uq_ch, bytes+bpos, w);
                  Protect(uq_s = alcstr(uq_ch, w), runerr(0));
                  MakeStr(uq_s, w, &uq_res);
                  SetUniQual(uq_res);
                  SetCpCount(uq_res, 1);
                  return uq_res;
                  }
               }
#endif                                  /* UniconUnicode */

            /*
             * Convert y to a position in x and fail if the position
             *  is out of bounds.
             */
            i = cvpos(y, StrLen(dx));
            if (i == CvtFail || i > StrLen(dx))
               fail;
            if (use_trap) {
               /*
                * x is a string, make a substring trapped variable for the
                * one character substring selected and return it.
                */
               return tvsubs(&x, i, (word)1);
               }
            else {
               /*
                * x was converted to a string, so it cannot be assigned
                * back into. Just return a string containing the selected
                * character.
                */
               ch = *(StrLoc(dx)+i-1);
               return string(1, (char *)&allchars[FromAscii(ch) & 0xFF]);
               }
            }
         }
      }
end

/*
 * File: fstr.r
 *  Contents: center, detab, entab, left, map, repl, reverse, right, trim
 */


/*
 * macro used by center, left, right
 */
#begdef FstrSetup
   /*
    * s1 must be a string.  n must be a non-negative integer and defaults
    *  to 1.  s2 must be a string and defaults to a blank.
    */
   if !cnv:string(s1) then
      runerr(103,s1)
   if !def:C_integer(n,1) then
      runerr(101, n)
   if !def:tmp_string(s2,blank) then
      runerr(103, s2)

   abstract {
      return string
      }
   body {
      register char *s, *st;
      word slen;
      char *sbuf, *s3;

      if (n < 0) {
         irunerr(205,n);
         errorfail;
         }
      /*
       * The padding string is null; make it a blank.
       */
      if (StrLen(s2) == 0)
         s2 = blank;
   /* } must be supplied */
#enddef


#ifdef UniconUnicode
/*
 * Codepoint versions of left, right and center, used when s1 or s2 is
 * tagged. Widths, padding and truncation count characters, and cuts
 * fall only between characters.
 *
 * uq_cyc copies cnt characters of s2 (slen bytes) taken cyclically,
 * starting at character index j; with dst NULL it only counts the
 * bytes needed.
 */
static word uq_cyc(const unsigned char *src, word slen, word j, word cnt,
                   char *dst)
   {
   word bpos = uq_seek_cp(src, slen, j), out = 0;
   while (cnt-- > 0) {
      int w, k;
      if (bpos >= slen)
         bpos = 0;
      w = uq_char_width(src + bpos, slen - bpos);
      if (dst)
         for (k = 0; k < w; k++)
            dst[out + k] = src[bpos + k];
      out += w;
      bpos += w;
      }
   return out;
   }

/*
 * Build n characters: positions [0,a) from s2 aligned at its start,
 * then all of s1, then positions [b,n) from s2 aligned so that
 * position n-1 holds the last character of s2. Returns 1, 0 if out
 * of memory, or -1 if the result would be too long.
 */
int uq_pad(dptr s1, dptr s2, word a, word b, word n, dptr result)
   {
   word n2 = UqPosLen(*s2), bl, br, ridx;
   char *buf;

   ridx = ((b - n) % n2 + n2) % n2;
   bl = uq_cyc((unsigned char *)StrLoc(*s2), StrLen(*s2), 0, a, NULL);
   br = uq_cyc((unsigned char *)StrLoc(*s2), StrLen(*s2), ridx, n - b, NULL);
   if (bl + StrLen(*s1) + br > MaxStrLen)
      return -1;
   buf = alcstr(NULL, bl + StrLen(*s1) + br);
   if (buf == NULL)
      return 0;
   /* alcstr can move s1 and s2; StrLoc is refetched below */
   uq_cyc((unsigned char *)StrLoc(*s2), StrLen(*s2), 0, a, buf);
   memcpy(buf + bl, StrLoc(*s1), StrLen(*s1));
   uq_cyc((unsigned char *)StrLoc(*s2), StrLen(*s2), ridx, n - b,
          buf + bl + StrLen(*s1));
   StrLoc(*result) = buf;
   SetStrLen(*result, bl + StrLen(*s1) + br);
   UqTagIfMulti(*result);
   return 1;
   }

/* Characters [from, from+cnt) of s, as a substring of s. */
void uq_substr(dptr s, word from, word cnt, dptr result)
   {
   unsigned char *b = (unsigned char *)StrLoc(*s);
   word b1 = uq_seek_cp(b, StrLen(*s), from);
   word b2 = b1 + uq_seek_cp(b + b1, StrLen(*s) - b1, cnt);
   StrLoc(*result) = (char *)b + b1;
   SetStrLen(*result, b2 - b1);
   UqTagIfMulti(*result);
   }

#begdef UqFstr(cutfrom, a, b)
   if (IsUniQual(s1) || IsUniQual(s2)) {
      word n1 = UqPosLen(s1);
      if (n <= n1) {
         uq_substr(&s1, cutfrom, n, &result);
         return result;
         }
      switch (uq_pad(&s1, &s2, a, b, n, &result)) {
         case -1:
            irunerr(306, n);
            errorfail;
         case 0:
            runerr(0);
         }
      return result;
      }
#enddef
#endif                                  /* UniconUnicode */


"center(s1,i,s2) - pad s1 on left and right with s2 to length i."

function{1} center(s1,n,s2)
   FstrSetup /* includes body { */
      {
      word hcnt;

#ifdef UniconUnicode
      {
      word c1 = UqPosLen(s1);
      word cstart = n / 2 - c1 / 2 - (~n & c1 & 1);
      UqFstr((c1 - n + 1) >> 1, cstart, cstart + c1)
      }
#endif                                  /* UniconUnicode */

      /*
       * If we are extracting the center of a large string (not padding),
       * just construct a descriptor.
       */
      if (n <= StrLen(s1)) {
         return string(n, StrLoc(s1) + ((StrLen(s1)-n+1)>>1));
         }

      /*
       * Get space for the new string.  Start at the right
       *  of the new string and copy s2 into it from right to left as
       *  many times as will fit in the right half of the new string.
       */
      Protect(sbuf = alcstr(NULL, n), runerr(0));

      slen = StrLen(s2);
      s3 = StrLoc(s2);
      hcnt = n / 2;
      s = sbuf + n;
      while (s > sbuf + hcnt) {
         st = s3 + slen;
         while (st > s3 && s > sbuf + hcnt)
            *--s = *--st;
         }

      /*
       * Start at the left end of the new string and copy s1 into it from
       *  left to right as many time as will fit in the left half of the
       *  new string.
       */
      s = sbuf;
      while (s < sbuf + hcnt) {
         st = s3;
         while (st < s3 + slen && s < sbuf + hcnt)
            *s++ = *st++;
         }

      slen = StrLen(s1);
      if (n < slen) {
         /*
          * s1 is larger than the field to center it in.  The source for the
          *  copy starts at the appropriate point in s1 and the destination
          *  starts at the left end of of the new string.
          */
         s = sbuf;
         st = StrLoc(s1) + slen/2 - hcnt + (~n&slen&1);
         }
      else {
         /*
          * s1 is smaller than the field to center it in.  The source for the
          *  copy starts at the left end of s1 and the destination starts at
          *  the appropriate point in the new string.
          */
         s = sbuf + hcnt - slen/2 - (~n&slen&1);
         st = StrLoc(s1);
         }
      /*
       * Perform the copy, moving min(*s1,n) bytes from st to s.
       */
      if (slen > n)
         slen = n;
      while (slen-- > 0)
         *s++ = *st++;

      /*
       * Return the new string.
       */
      return string(n, sbuf);
      } }
end


"detab(s,i,...) - replace tabs with spaces, with stops at columns indicated."

function{1} detab(s,i[n])

   if !cnv:string(s) then
      runerr(103,s)

   abstract {
      return string
      }

   body {
      tended char *in, *out, *iend;
      C_integer last, interval, col, target, expand, j;
      dptr tablst;
      dptr endlst;
      int is_expanded = 0;
      char c;

      /*
       * Make sure all allocations for result will go in one region
       */
      reserve(Strings, StrLen(s) * 8);

      for (j=0; j<n; j++) {
         if (!cnv:integer(i[j],i[j]))
            runerr(101,i[j]);
         if ((j>0) && IntVal(i[j])<=IntVal(i[j-1]))
            runerr(210, i[j]);

         }
      /*
       * Start out assuming the result will be the same size as the argument.
       */
      Protect(StrLoc(result) = alcstr(NULL, StrLen(s)), runerr(0));
      SetStrLen(result, StrLen(s));

      /*
       * Copy the string, expanding tabs.
       */
      last = 1;
      if (n == 0)
         interval = 8;
      else {
         if (!cnv:integer(i[0], i[0]))
            runerr(101, i[0]);

         if (IntVal(i[0]) <= last)
            runerr(210, i[0]);
          }
      tablst = i;
      endlst = &i[n];
      col = 1;
      iend = StrLoc(s) + StrLen(s);
      for (in = StrLoc(s), out = StrLoc(result); in < iend; )
         switch (c = *out++ = *in++) {
            case '\b':
               col--;
               tablst = i;  /* reset the list of remaining tab stops */
               last = 1;
               break;
            case LineFeed:
            case CarriageReturn:
               col = 1;
               tablst = i;  /* reset the list of remaining tab stops */
               last = 1;
               break;
            case '\t':
               is_expanded = 1;
               out--;
               target = col;
               nxttab(&target, &tablst, endlst, &last, &interval);
               expand = target - col - 1;
               if (expand > 0) {
                  Protect(alcstr(NULL, expand), runerr(0));
                  SetStrLen(result, StrLen(result) + (expand));
                  }
               while (col < target) {
                  *out++ = ' ';
                  col++;
                  }
               break;
            default:
               if (isprint(c))
                  col++;
#ifdef UniconUnicode
               /* a multi-byte character takes one column */
               else if (IsUniQual(s) && (c & 0xC0) == 0xC0 &&
                        uq_char_width((unsigned char *)in - 1,
                                      iend - in + 1) > 1)
                  col++;
#endif                                  /* UniconUnicode */
            }

      /*
       * Return new string if indeed there were tabs; otherwise return original
       *  string to conserve memory.
       */
      if (is_expanded) {
#ifdef UniconUnicode
         /* each tab became spaces: the count grows by the bytes added */
         if (IsUniQual(s)) {
            SetUniQual(result);
            if (CpCount(s) != CpCountSentinel)
               SetCpCount(result, CpCount(s) + StrLen(result) - StrLen(s));
            }
#endif                                  /* UniconUnicode */
         return result;
         }
      else {
         long n = DiffPtrs(StrLoc(result),strfree); /* note deallocation */
         EVStrAlc(n);
         strtotal += n;
         strfree = StrLoc(result);              /* reset the free pointer */
         return s;                              /* return original string */
         }
      }
end



"entab(s,i,...) - replace spaces with tabs, with stops at columns indicated."

function{1} entab(s,i[n])
   if !cnv:string(s) then
      runerr(103,s)

   abstract {
      return string
      }

   body {
      C_integer last, interval, col, target, nt, nt1, j;
      dptr tablst;
      dptr endlst;
      char *in, *out, *iend;
      char c;
      int inserted = 0;
      CURTSTATE();

      for (j=0; j<n; j++) {
         if (!cnv:integer(i[j],i[j]))
            runerr(101,i[j]);

         if ((j>0) && IntVal(i[j])<=IntVal(i[j-1]))
            runerr(210, i[j]);
         }

      /*
       * Get memory for result at end of string space.  We may give some back
       *  if not all needed, or all of it if no tabs can be inserted.
       */
      Protect(StrLoc(result) = alcstr(NULL, StrLen(s)), runerr(0));
      SetStrLen(result, StrLen(s));

      /*
       * Copy the string, looking for runs of spaces.
       */
      last = 1;
      if (n == 0)
         interval = 8;
      else {
         if (!cnv:integer(i[0], i[0]))
            runerr(101, i[0]);
         if (IntVal(i[0]) <= last)
            runerr(210, i[0]);
         }
      tablst = i;
      endlst = &i[n];
      col = 1;
      target = 0;
      iend = StrLoc(s) + StrLen(s);

      for (in = StrLoc(s), out = StrLoc(result); in < iend; )
         switch (c = *out++ = *in++) {
         case '\b':
            col--;
            tablst = i;  /* reset the list of remaining tab stops */
            last = 1;
            break;
         case LineFeed:
         case CarriageReturn:
            col = 1;
            tablst = i;  /* reset the list of remaining tab stops */
            last = 1;
            break;
         case '\t':
            nxttab(&col, &tablst, endlst, &last, &interval);
            break;
         case ' ':
            target = col + 1;
            while (in < iend && *in == ' ')
               target++, in++;
            if (target - col > 1) { /* never tab just 1; already copied space */
               nt = col;
               nxttab(&nt, &tablst, endlst, &last, &interval);
               if (nt == col+1) {
                  nt1 = nt;
                  nxttab(&nt1, &tablst, endlst, &last, &interval);
                  if (nt1 > target) {
                     col++;     /* keep space to avoid 1-col tab then spaces */
                     nt = nt1;
                     }
                  else
                     out--;     /* back up to begin tabbing */
                  }
               else
                  out--;        /* back up to begin tabbing */
               while (nt <= target)  {
                  inserted = 1;
                  *out++ = '\t';        /* put tabs to tab positions */
                  col = nt;
                  nxttab(&nt, &tablst, endlst, &last, &interval);
                  }
               while (col++ < target)
                  *out++ = ' ';         /* complete gap with spaces */
               }
            col = target;
            break;
         default:
            if (isprint(c))
               col++;
#ifdef UniconUnicode
            /* a multi-byte character takes one column */
            else if (IsUniQual(s) && (c & 0xC0) == 0xC0 &&
                     uq_char_width((unsigned char *)in - 1,
                                   iend - in + 1) > 1)
               col++;
#endif                                  /* UniconUnicode */
         }

      /*
       * Return new string if indeed tabs were inserted; otherwise return
       *  original string (and reset strfree) to conserve memory.
       */
      if (inserted) {
         long n;
         SetStrLen(result, DiffPtrs(out,StrLoc(result)));
         n = DiffPtrs(out,strfree);             /* note the deallocation */
         EVStrAlc(n);
         strtotal += n;
         strfree = out;                         /* give back unused space */
#ifdef UniconUnicode
         /* runs of spaces became tabs: the count drops by the bytes saved */
         if (IsUniQual(s)) {
            SetUniQual(result);
            if (CpCount(s) != CpCountSentinel)
               SetCpCount(result, CpCount(s) - (StrLen(s) - StrLen(result)));
            }
#endif                                  /* UniconUnicode */
         return result;                         /* return new string */
         }
      else {
         long n = DiffPtrs(StrLoc(result),strfree); /* note the deallocation */
         EVStrAlc(n);
         strtotal += n;
         strfree = StrLoc(result);              /* reset free pointer */
         return s;                              /* return original string */
         }
      }
end

/*
 * nxttab -- helper routine for entab and detab, returns next tab
 *   beyond col
 */

void nxttab(C_integer *col, dptr *tablst, dptr endlst, C_integer *last, C_integer *interval)
   {
   /*
    * Look for the right tab stop.
    */
   while (*tablst < endlst && *col >= IntVal((*tablst)[0])) {
      ++*tablst;
      if (*tablst == endlst)
         *interval = IntVal((*tablst)[-1]) - *last;
      else {
         *last = IntVal((*tablst)[-1]);
         }
      }
   if (*tablst >= endlst)
      *col = *col + *interval - (*col - *last) % *interval;
   else
      *col = IntVal((*tablst)[0]);
   }


"left(s1,i,s2) - pad s1 on right with s2 to length i."

function{1} left(s1,n,s2)
   FstrSetup  /* includes body { */

#ifdef UniconUnicode
      UqFstr(0, 0, n1)
#endif                                  /* UniconUnicode */

      /*
       * If we are extracting the left part of a large string (not padding),
       * just construct a descriptor.
       */
      if (n <= StrLen(s1)) {
         return string(n, StrLoc(s1));
         }

      /*
       * Get n bytes of string space.  Start at the right end of the new
       *  string and copy s2 into the new string as many times as it fits.
       *  Note that s2 is copied from right to left.
       */
      Protect(sbuf = alcstr(NULL, n), runerr(0));

      slen = StrLen(s2);
      s3 = StrLoc(s2);
      s = sbuf + n;
      while (s > sbuf) {
         st = s3 + slen;
         while (st > s3 && s > sbuf)
            *--s = *--st;
         }

      /*
       * Copy up to n bytes of s1 into the new string, starting at the left end
       */
      s = sbuf;
      slen = StrLen(s1);
      st = StrLoc(s1);
      if (slen > n)
         slen = n;
      while (slen-- > 0)
         *s++ = *st++;

      /*
       * Return the new string.
       */
      return string(n, sbuf);
      }
end


/*
 * What we know about map:
 * In an IPL scan 4/18/2010, of around 350 lexical occurrences of map(),
 * approximately 200 used default s2/s3. Of the remainder, roughly 21-25
 * use &lcase and &ucase explicitly.  A significant percentage of the
 * calls identifiably use a first argument of length 1, e.g. map(move(1)).
 */

#ifdef UniconUnicode
/*
 * map() on tagged strings: s2 and s3 are paired by character, not by
 * byte. The pairs are sorted by key; for a key that appears more than
 * once in s2, the last pair wins, as in the byte version.
 */
struct uq_mapent {
   word key;            /* character of s2 */
   word idx;            /* its index in s2, to keep the last duplicate */
   word off;            /* byte offset of the paired character in s3 */
   int w;               /* its width */
   };

static int uq_mapcmp(const void *a, const void *b)
   {
   const struct uq_mapent *x = a, *y = b;
   if (x->key != y->key)
      return x->key < y->key ? -1 : 1;
   return x->idx < y->idx ? -1 : x->idx > y->idx;
   }

static struct uq_mapent *uq_maplook(struct uq_mapent *t, word n, word key)
   {
   word lo = 0, hi = n - 1;
   while (lo <= hi) {
      word mid = (lo + hi) / 2;
      if (t[mid].key == key)
         return t + mid;
      if (t[mid].key < key)
         lo = mid + 1;
      else
         hi = mid - 1;
      }
   return NULL;
   }

/*
 * Returns 1, 0 if out of memory, -1 if *s2 ~= *s3 in characters, or
 * -2 if the result would be too long.
 */
int uq_map(dptr s1, dptr s2, dptr s3, dptr result)
   {
   unsigned char *b1, *b2, *b3;
   word l1 = StrLen(*s1), l2 = StrLen(*s2), l3 = StrLen(*s3);
   word n2, p2, p3, i, n, rlen, p1;
   struct uq_mapent *t, *e;
   char *buf;

   b2 = (unsigned char *)StrLoc(*s2);
   b3 = (unsigned char *)StrLoc(*s3);
   n2 = uq_walk_count(b2, l2);
   if (n2 != uq_walk_count(b3, l3))
      return -1;

   t = malloc((n2 ? n2 : 1) * sizeof(struct uq_mapent));
   if (t == NULL)
      return 0;
   for (i = p2 = p3 = 0; i < n2; i++) {
      int w2 = uq_char_width(b2 + p2, l2 - p2);
      int w3 = uq_char_width(b3 + p3, l3 - p3);
      t[i].key = uq_char_key(b2 + p2, w2);
      t[i].idx = i;
      t[i].off = p3;
      t[i].w = w3;
      p2 += w2;
      p3 += w3;
      }
   qsort(t, n2, sizeof(struct uq_mapent), uq_mapcmp);
   for (i = n = 0; i < n2; i++) {         /* keep the last duplicate */
      if (n > 0 && t[n-1].key == t[i].key)
         n--;
      t[n++] = t[i];
      }

   b1 = (unsigned char *)StrLoc(*s1);
   for (rlen = p1 = 0; p1 < l1; ) {
      int w1 = uq_char_width(b1 + p1, l1 - p1);
      e = uq_maplook(t, n, uq_char_key(b1 + p1, w1));
      rlen += e ? e->w : w1;
      p1 += w1;
      }
   if (rlen > MaxStrLen) {
      free(t);
      return -2;
      }

   buf = alcstr(NULL, rlen);
   if (buf == NULL) {
      free(t);
      return 0;
      }
   b1 = (unsigned char *)StrLoc(*s1);    /* alcstr can move s1 and s3 */
   b3 = (unsigned char *)StrLoc(*s3);
   for (rlen = p1 = 0; p1 < l1; ) {
      int w1 = uq_char_width(b1 + p1, l1 - p1), k;
      e = uq_maplook(t, n, uq_char_key(b1 + p1, w1));
      if (e)
         for (k = 0; k < e->w; k++)
            buf[rlen++] = b3[e->off + k];
      else
         for (k = 0; k < w1; k++)
            buf[rlen++] = b1[p1 + k];
      p1 += w1;
      }
   free(t);
   StrLoc(*result) = buf;
   SetStrLen(*result, rlen);
   UqTagIfMulti(*result);
   return 1;
   }

/*
 * map(s1, s2, s3) when an argument is tagged: s2 and s3 are converted
 * to strings and, unless both are all ASCII, s1 is mapped by
 * character. Returns 1 with *result set, 2 when the byte table in
 * map() can do it (s2 and s3 all ASCII), -3 or -4 when s2 or s3 is
 * not a string, or what uq_map returns.
 */
int uq_map_tagged(dptr s1, dptr s2, dptr s3, dptr result)
   {
   tended struct descrip u2, u3;

   u2 = *s2;
   u3 = *s3;
   if (!cnv_str(&u2, &u2))
      return -3;
   if (!cnv_str(&u3, &u3))
      return -4;
   if (!IsUniQual(u2) && !IsUniQual(u3) && !uq_has_high(&u2) &&
       !uq_has_high(&u3))
      return 2;
   return uq_map(s1, &u2, &u3, result);
   }

/* Does s hold a byte that is not ASCII? */
int uq_has_high(dptr s)
   {
   word k;
   for (k = 0; k < StrLen(*s); k++)
      if (StrLoc(*s)[k] & 0x80)
         return 1;
   return 0;
   }

/*
 * Each thread remembers the last tagged string it counted or sought in
 *  (uqpos_str): its codepoint count, once known (uqpos_n, -1 before),
 *  and the last codepoint and byte offset found (uqpos_cp, uqpos_b).
 *  The same string means the same address and the same descriptor
 *  word. The collector moves uqpos_str with the string it names, so no
 *  other string can take its place. A string given to uq_count() or
 *  uq_seek_pos() must live in the string region or be a literal, never
 *  in a temporary buffer whose bytes can change. The count of one
 *  section of the string is remembered with it (uq_sec_note).
 */
#define UqPosSame(s) \
   (StrLoc(uqpos_str) == StrLoc(*(s)) && uqpos_str.dword == (s)->dword)

/*
 * uq_count - the number of codepoints in the tagged string s: its
 *  cached count, else the remembered one, else counted and remembered.
 */
word uq_count(dptr s)
   {
   word n;
   CURTSTATE();

   if (CpCount(*s) != CpCountSentinel)
      return CpCount(*s);
   if (UqPosSame(s) && uqpos_n >= 0)
      return uqpos_n;
   uq_scan((unsigned char *)StrLoc(*s), StrLen(*s), &n);
   if (!UqPosSame(s)) {
      uqpos_str = *s;
      uqsec_len = -1;
      uqpos_cp = uqpos_b = 0;
      }
   uqpos_n = n;
   return n;
   }

/*
 * uq_size - the number of codepoints in the tagged string s, as
 *  uq_count(), for *s and ?s. A count made here is remembered apart
 *  (uqlen_str, uqlen_n), so that taking the size of one string does not
 *  lose the position in another. The same rule holds for s.
 */
word uq_size(dptr s)
   {
   word n;
   CURTSTATE();

   if (CpCount(*s) != CpCountSentinel)
      return CpCount(*s);
   if (UqPosSame(s) && uqpos_n >= 0)
      return uqpos_n;
   if (StrLoc(uqlen_str) == StrLoc(*s) && uqlen_str.dword == s->dword)
      return uqlen_n;
   uq_scan((unsigned char *)StrLoc(*s), StrLen(*s), &n);
   uqlen_str = *s;
   uqlen_n = n;
   return n;
   }

/*
 * uq_seek_pos - byte offset where 0-based codepoint index cp begins in
 *  the tagged string s; stops at the end of the string. It walks from
 *  the nearest of the start, the remembered position and, when the
 *  count is known, the end, and remembers where it stopped. Scanning
 *  that moves &pos a little at a time, or a loop over s[i], so walks
 *  each character once.
 */
word uq_seek_pos(dptr s, word cp)
   {
   unsigned char *b = (unsigned char *)StrLoc(*s);
   word blen = StrLen(*s), ncps = -1, at = 0, bpos = 0, k;
   int same;
   CURTSTATE();

   if (cp <= 0)
      return 0;
   same = UqPosSame(s);
   if (CpCount(*s) != CpCountSentinel)
      ncps = CpCount(*s);
   else if (same)
      ncps = uqpos_n;
   if (ncps >= 0 && cp >= ncps)
      return blen;

   if (same && (cp >= uqpos_cp ? cp - uqpos_cp : uqpos_cp - cp) < cp) {
      at = uqpos_cp;
      bpos = uqpos_b;
      }
   if (ncps >= 0 && ncps - cp < (cp >= at ? cp - at : at - cp)) {
      at = ncps;
      bpos = blen;
      }

   /* forward, as uq_seek_cp */
   while (at < cp && bpos < blen) {
      bpos += uq_char_width(b + bpos, blen - bpos);
      at++;
      }

   /*
    * Backward. Every byte that is not 10xxxxxx starts a character, so
    *  the character before bpos starts at the nearest such byte when
    *  its width reaches bpos exactly; otherwise the byte before bpos is
    *  a stray continuation byte, one character on its own.
    */
   while (at > cp && bpos > 0) {
      word p = bpos - 1;
      for (k = 1; k < 4 && p > 0 && (b[p] & 0xC0) == 0x80; k++)
         p--;
      if ((b[p] & 0xC0) == 0x80 || p + uq_char_width(b + p, blen - p) != bpos)
         p = bpos - 1;
      bpos = p;
      at--;
      }

   if (!same) {
      uqpos_str = *s;
      uqsec_len = -1;
      uqpos_n = ncps;
      }
   uqpos_cp = at;
   uqpos_b = bpos;
   return bpos;
   }

/*
 * uq_seek_next - byte offset n characters after position cp (0-based)
 *  of the tagged string s, where start is the byte offset of cp. A few
 *  characters are walked from start; the end of the string is left to
 *  uq_seek_pos(), which knows it without a walk.
 */
#define UqShortStep 8
word uq_seek_next(dptr s, word cp, word n, word start)
   {
   unsigned char *b = (unsigned char *)StrLoc(*s);
   word blen = StrLen(*s), k;

   if (n > UqShortStep)
      return uq_seek_pos(s, cp + n);
   for (k = 0; k < n && start < blen; k++)
      start += uq_char_width(b + start, blen - start);
   if (n > 0 && start < blen)
      uq_seek_note(s, cp + n, start);
   return start;
   }

/*
 * uq_section - make d the n characters of the tagged string s after
 *  position cp (0-based), pointing into s. d is tagged, with its count,
 *  if it holds a multi-byte character.
 */
void uq_section(dptr s, word cp, word n, dptr d)
   {
   word start = uq_seek_pos(s, cp);
   word end = uq_seek_next(s, cp, n, start);

   MakeStr(StrLoc(*s) + start, end - start, d);
   if (end - start > n) {
      SetUniQual(*d);
      if ((uword)n <= CpCountMax)
         SetCpCount(*d, n);
      }
   }

/*
 * uq_seek_note - remember that 0-based codepoint index cp of the
 *  tagged string s begins at byte offset b, for a caller that walked
 *  there itself (many(), for one, before tab() goes there).
 */
void uq_seek_note(dptr s, word cp, word b)
   {
   CURTSTATE();

   if (!UqPosSame(s)) {
      uqpos_str = *s;
      uqsec_len = -1;
      uqpos_n = (CpCount(*s) != CpCountSentinel) ? CpCount(*s) : -1;
      }
   uqpos_cp = cp;
   uqpos_b = b;
   }

/*
 * uq_sec_note - remember that the len bytes at byte offset b of the
 *  tagged string s, the one last sought in, are n characters. A
 *  substring variable keeps bytes only; when its value is taken next,
 *  uq_sec_count() gives the count back without a walk.
 */
void uq_sec_note(dptr s, word b, word len, word n)
   {
   CURTSTATE();

   if (UqPosSame(s)) {
      uqsec_b = b;
      uqsec_len = len;
      uqsec_n = n;
      }
   }

/*
 * uq_sec_count - the number of characters in the len bytes at byte
 *  offset b of the tagged string s: remembered, else walked.
 */
word uq_sec_count(dptr s, word b, word len)
   {
   CURTSTATE();

   if (uqsec_len == len && uqsec_b == b && UqPosSame(s))
      return uqsec_n;
   return uq_walk_count((unsigned char *)StrLoc(*s) + b, len);
   }
#endif                                  /* UniconUnicode */


"map(s1,s2,s3) - map s1, using s2 and s3."

function{1} map(s1,s2,s3)
   /*
    * s1 must be a string; s2 and s3 default to (string conversions of)
    *  &ucase and &lcase, respectively.
    */
   if !cnv:string(s1) then
      runerr(103,s1)
#if COMPILER
   if !def:string(s2, ucase) then
      runerr(103,s2)
   if !def:string(s3, lcase) then
      runerr(103,s3)
#endif                                          /* COMPILER */

   abstract {
      return string
      }
   body {
      register int i;
      register word slen;
      register char *str1, *str2, *str3;
#ifndef Concurrent
      static char maptab[256];
#endif                                  /* Concurrent */
      CURTSTATE();

#if !COMPILER
      /*
       * Defaulting is here, conversion only if cached maptab fails
       */
      if (is:null(s2))
         s2 = ucase;
      /*
       * Short-cut conversions of &lcase and &ucase.
       */
      else {
         struct descrip _k_lcase_, _k_ucase_;
         Klcase(&_k_lcase_);
         Kucase(&_k_ucase_);
         if (s2.dword == D_Cset) {
            if (BlkLoc(s2) == BlkLoc(_k_lcase_)) {
               s2 = lcase;
               }
            else if (BlkLoc(s2) == BlkLoc(_k_ucase_)) {
               s2 = ucase;
               }
            }
         }

      if (is:null(s3))
         s3 = lcase;
      /*
       * Short-cut conversions of &lcase and &ucase.
       */
      else {
         struct descrip _k_lcase_, _k_ucase_;
         Klcase(&_k_lcase_);
         Kucase(&_k_ucase_);
         if (s3.dword == D_Cset) {
            if (BlkLoc(s3) == BlkLoc(_k_lcase_)) {
               s3 = lcase;
               }
            else if (BlkLoc(s3) == BlkLoc(_k_ucase_)) {
               s3 = ucase;
               }
            }
         }
#endif                                  /* !COMPILER */

#ifdef UniconUnicode
      /*
       * A tagged argument goes to uq_map_tagged, which maps by
       * character unless s2 and s3 are all ASCII. Its descriptors
       * live there, so a map() of untagged strings costs no more
       * than before. s2 and s3 may still be csets here; a tagged
       * one converts to a tagged string.
       */
      if (IsUniQual(s1) || IsUniQual(s2) || IsUniQual(s3) ||
          (is:cset(s2) && (BlkD(s2,Cset)->tag & Cs_Uni)) ||
          (is:cset(s3) && (BlkD(s3,Cset)->tag & Cs_Uni))) {
         switch (uq_map_tagged(&s1, &s2, &s3, &result)) {
            case 1:
               return result;
            case -1:
               runerr(208);
            case -2:
               runerr(306);
            case -3:
               runerr(103, s2);
            case -4:
               runerr(103, s3);
            case 0:
               runerr(0);
            }
         }
#endif                                  /* UniconUnicode */

      /*
       * If s2 and s3 are the same as for the last call of map,
       *  the current values in maptab can be used. Otherwise, the
       *  mapping information must be recomputed.
       */
      if (!EqlDesc(maps2,s2) || !EqlDesc(maps3,s3)) {
         maps2 = s2;
         maps3 = s3;

#if !COMPILER
         if (!cnv:string(s2,s2))
            runerr(103,s2);
         if (!cnv:string(s3,s3))
            runerr(103,s3);
#endif                                  /* !COMPILER */
         /*
          * s2 and s3 must be of the same length
          */
         if (StrLen(s2) != StrLen(s3))
            runerr(208);

         /*
          * The array maptab is used to perform the mapping.  First,
          *  maptab[i] is initialized with i for i from 0 to 255.
          *  Then, for each character in s2, the position in maptab
          *  corresponding to the value of the character is assigned
          *  the value of the character in s3 that is in the same
          *  position as the character from s2.
          */
         str2 = StrLoc(s2);
         str3 = StrLoc(s3);
         for (i = 0; i <= 255; i++)
            maptab[i] = i;
         for (slen = 0; slen < StrLen(s2); slen++)
            maptab[str2[slen]&0377] = str3[slen];
         }

      slen = StrLen(s1);

      if (slen == 0) {
         return emptystr;
         }
      else if (slen == 1) {
         char c = maptab[*(StrLoc(s1)) & 0xFF];
         return string(1, (char *)&allchars[FromAscii(c) & 0xFF]);
         }

      /*
       * The result is a string the size of s1; create the result
       *  string, but specify no value for it.
       */
      SetStrLen(result, slen);
      Protect(StrLoc(result) = alcstr(NULL, slen), runerr(0));
      str1 = StrLoc(s1);
      str2 = StrLoc(result);

      /*
       * Run through the string, using values in maptab to do the
       *  mapping.
       */
      while (slen-- > 0)
         *str2++ = maptab[(*str1++)&0377];

#ifdef UniconUnicode
      /* only ASCII bytes changed, to ASCII: characters are unchanged */
      if (IsUniQual(s1)) {
         SetUniQual(result);
         SetCpCount(result, CpCount(s1));
         }
#endif                                  /* UniconUnicode */
      return result;
      }
end


"repl(s,i) - concatenate i copies of string s."

function{1} repl(s,n)

   if !cnv:C_integer(n) then
      runerr(101,n)
   inline {
      if (n < 0) { irunerr(205,n); errorfail; }
      }

   if is:list(s) then {
      abstract { return type(s) }
      body {
         register struct b_list *bp1;
         register struct b_lelem *lp1;
         word i, size1, size2;
#ifdef Arrays
         if (arr_native(&s) == RunError)
            runerr(0);
#endif                                  /* Arrays */
         size1 = BlkD(s,List)->size;
         /* the product must not overflow: the copy below trusts it */
         if (size1 > 0 && n > (MaxLong / (word)sizeof(struct descrip)) / size1)
            runerr(307);
         size2 = size1 * n;
         Protect(bp1 = (struct b_list *)alclist_raw(size2, size2), runerr(0));
         lp1 = (struct b_lelem *) (bp1->listhead);

         for(i=0; i<n; i++) {
            cpslots(&s, lp1->lslots + i*size1, (word)1, size1+1);
            }
         BlkLoc(s) = (union block *)bp1;
         return s;
         }
      }

   else if cnv:string(s) then {

   abstract {
       return string
       }

   body {
      register C_integer cnt;
      register C_integer slen;
      register C_integer size;
      register char * resloc, * sloc, *floc;

      slen = StrLen(s);
      /*
       * Return an empty string if n is 0 or if s is the empty string.
       */
      if ((n == 0) || (slen==0))
         return emptystr;

      /*
       * Make sure the resulting string will not be too long.  Check
       *  before multiplying: a product that overflows can wrap around
       *  to a small size, which the copy below would then overrun.
       */
      if (n > MaxStrLen / slen) {
         irunerr(306,n);
         errorfail;
         }
      size = n * slen;
      if (size > MaxStrLen) {
         irunerr(306,n);
         errorfail;
         }

      /*
       * Make result a descriptor for the replicated string.
       */
      Protect(resloc = alcstr(NULL, size), runerr(0));

      MakeStr(resloc, size, &result);

#ifdef UniconUnicode
      /*
       * Copies keep their characters unless s starts with a
       * continuation byte, which could join a cut-off sequence at the
       * end of the copy before it.
       */
      if (IsUniQual(s)) {
         SetUniQual(result);
         if (CpCount(s) != CpCountSentinel &&
             ((unsigned char)StrLoc(s)[0] & 0xC0) != 0x80)
            SetCpCount(result, CpCount(s) * n);
         }
#endif                                  /* UniconUnicode */

      /*
       * Fill the allocated area with copies of s.
       */
      sloc = StrLoc(s);
      if (slen == 1)
         memset(resloc, *sloc, size);
      else {
         while (--n >= 0) {
            floc = sloc;
            cnt = slen;
            while (--cnt >= 0)
               *resloc++ = *floc++;
            }
         }

      return result;
      }
}
else runerr(103,s)
end


"reverse(s) - reverse string s."

function{1} reverse(x)

   if is:list(x) then {
      abstract {
         return type(x)
         }
      body {
         int i=0, size = BlkD(x,List)->size;
         struct descrip temp;
         dptr dp;
         cplist(&x, &result, 1, size+1);
         dp = Blk(BlkD(result,List)->listhead,Lelem)->lslots;
         while (i<size-1) {
            temp = dp[i]; dp[i] = dp[size-1]; dp[size-1] = temp;
            i++; size--;
            }
         return result;
         }
      }
   else {

   if !cnv:string(x) then
      runerr(103,x)

   abstract {
      return string
      }
   body {
      register char c, *floc, *lloc;
      register word slen;

      /*
       * Unicode: reversing the bytes of "café" (c,a,f,0xC3,0xA9)
       * would give 0xA9,0xC3,f,a,c, which is not UTF-8. A tagged string
       * is reversed by codepoint, each codepoint's bytes kept in their
       * order. The result is built
       * by walking the source forward, one codepoint at a time, and
       * writing each into the result buffer working backward from the
       * end -- so the first codepoint encountered ends up last, and its
       * own bytes are copied as a unit, not reversed themselves.
       */
#ifdef UniconUnicode
      if (IsUniQual(x)) {
         unsigned char *uq_src = (unsigned char *)StrLoc(x);
         word uq_slen = StrLen(x);
         word uq_ncps, uq_spos, uq_dend;
         int uq_bad = 0;

         if (CpCount(x) != CpCountSentinel)
            uq_ncps = CpCount(x);
         else
            uq_scan(uq_src, uq_slen, &uq_ncps);

         Protect(StrLoc(result) = alcstr(NULL, uq_slen), runerr(0));
         uq_src = (unsigned char *)StrLoc(x);   /* alcstr can move x */
         SetStrLen(result, uq_slen);
         SetUniQual(result);

         uq_spos = 0;
         uq_dend = uq_slen;
         while (uq_spos < uq_slen) {
            int uq_w = uq_char_width(uq_src + uq_spos, uq_slen - uq_spos);
            word uq_k;
            uq_dend -= uq_w;
            for (uq_k = 0; uq_k < uq_w; uq_k++)
               StrLoc(result)[uq_dend + uq_k] = uq_src[uq_spos + uq_k];
            uq_spos += uq_w;
            if (uq_w == 1 && uq_src[uq_spos - 1] >= 0x80)
               uq_bad = 1;
            }
         /*
          * Malformed bytes, now in a new order, can join into valid
          * sequences, so the source count no longer holds.
          */
         if (uq_bad)
            uq_scan((unsigned char *)StrLoc(result), uq_slen, &uq_ncps);
         if ((uword)uq_ncps <= CpCountMax)
            SetCpCount(result, uq_ncps);
         return result;
         }
#endif                                  /* UniconUnicode */

      /*
       * Allocate a copy of x.
       */
      slen = StrLen(x);
      Protect(StrLoc(result) = alcstr(StrLoc(x), slen), runerr(0));
      SetStrLen(result, slen);

      /*
       * Point floc at the start of s and lloc at the end of s.  Work floc
       *  and sloc along s in opposite directions, swapping the characters
       *  at floc and lloc.
       */
      floc = StrLoc(result);
      lloc = floc + --slen;
      while (floc < lloc) {
         c = *floc;
         *floc++ = *lloc;
         *lloc-- = c;
         }
      return result;
      }
}
end


"right(s1,i,s2) - pad s1 on left with s2 to length i."

function{1} right(s1,n,s2)
   FstrSetup  /* includes body { */

#ifdef UniconUnicode
      UqFstr(n1 - n, n - n1, n)
#endif                                  /* UniconUnicode */
      /*
       * If we are extracting the right part of a large string (not padding),
       * just construct a descriptor.
       */
      if (n <= StrLen(s1)) {
         return string(n, StrLoc(s1) + StrLen(s1) - n);
         }

      /*
       * Get n bytes of string space.  Start at the left end of the new
       *  string and copy s2 into the new string as many times as it fits.
       */
      Protect(sbuf = alcstr(NULL, n), runerr(0));

      slen = StrLen(s2);
      s3 = StrLoc(s2);
      s = sbuf;
      while (s < sbuf + n) {
         st = s3;
         while (st < s3 + slen && s < sbuf + n)
            *s++ = *st++;
         }

      /*
       * Copy s1 into the new string, starting at the right end and copying
       * s2 from right to left.  If *s1 > n, only copy n bytes.
       */
      s = sbuf + n;
      slen = StrLen(s1);
      st = StrLoc(s1) + slen;
      if (slen > n)
         slen = n;
      while (slen-- > 0)
         *--s = *--st;

      /*
       * Return the new string.
       */
      return string(n, sbuf);
      }
end


"trim(s,c) - trim trailing characters in c from s."

function{1} trim(s,c,ends)

   if !cnv:string(s) then
      runerr(103, s)
   /*
    * c defaults to a cset containing a blank.
    */
   if !def:tmp_cset(c,blankcs) then
      runerr(104, c)

   if !def:C_integer(ends,-1) then
      runerr(101, ends)

   abstract {
      return string
      }

   body {
      char *sloc;
      C_integer slen;

#ifdef UniconUnicode
      /*
       * On a tagged string, walk by character, so trimming never cuts
       * inside one. One forward walk finds where the kept part starts
       * and ends, and whether it holds a multi-byte character.
       */
      if (IsUniQual(s)) {
         unsigned char *b = (unsigned char *)StrLoc(s);
         word blen = StrLen(s), bpos = 0, start = 0, end, ncps = 0, keep = 0;
         int w, multi = 0, kmulti = 0;

         if (ends > -1)
            while (bpos < blen) {
               w = uq_char_width(b + bpos, blen - bpos);
               if (!UqInCset(b + bpos, w, c))
                  break;
               bpos += w;
               }
         start = end = bpos;
         while (bpos < blen) {
            w = uq_char_width(b + bpos, blen - bpos);
            bpos += w;
            ncps++;
            if (w > 1)
               multi = 1;
            if (ends > 0 || !UqInCset(b + bpos - w, w, c)) {
               end = bpos;
               keep = ncps;
               kmulti = multi;   /* in the kept part, not just trimmed */
               }
            }
         StrLoc(result) = (char *)b + start;
         SetStrLen(result, end - start);
         if (kmulti) {     /* ASCII is never tagged */
            SetUniQual(result);
            SetCpCount(result, keep);
            }
         return result;
         }
#endif                                  /* UniconUnicode */

      slen = StrLen(s);
      /*
       * Left trimming: Start at the beginning of s and then advance StrLoc(s)
       * and decrease the slen until a character that is not in c is found.
       */
      if (ends > -1) {
         sloc = StrLoc(s);
         while (slen > 0 && Testb(ToAscii(*sloc), c)) {
            sloc++;
            slen--;
            }
         StrLoc(s) = sloc;
         }
      /*
       * Regular (right) trimming: Start at the end of s and then back up
       * until a character that is not in c is found.
       */
      if (ends < 1) {
         sloc = StrLoc(s) + slen - 1;
         while (sloc >= StrLoc(s) && Testb(ToAscii(*sloc), c)) {
            sloc--;
            slen--;
            }
         }
      /*
       *  Do the actual trimming by creating a descriptor that
       *  points at a substring of s, but with the length reduced.
       */
      return string(slen, StrLoc(s));
      }
end

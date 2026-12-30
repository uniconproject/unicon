/*
 * File: fstranl.r
 * String analysis functions: any,bal,find,many,match,upto
 *
 * str_anal is a macro for performing the standard conversions and
 *  defaulting for string analysis functions. It takes as arguments the
 *  parameters for subject, beginning position, and ending position. It
 *  produces declarations for these 3 names prepended with cnv_. These
 *  variables will contain the converted versions of the arguments.
 */
#begdef str_anal(s, i, j)
   declare {
      C_integer cnv_ ## i;
      C_integer cnv_ ## j;
      }

   abstract {
      return integer
      }

   if is:null(s) then {
      inline {
#if !ConcurrentCOMPILER
         CURTSTATE();
#endif                                     /* ConcurrentCOMPILER */
         s = k_subject;
         }
      if is:null(i) then inline {
#if !ConcurrentCOMPILER
         CURTSTATE();
#endif                                     /* ConcurrentCOMPILER */
         cnv_ ## i = k_pos;
         }
      }
   else {
      if !cnv:string(s) then
         runerr(103,s)
      if is:null(i) then inline {
         cnv_ ## i = 1;
         }
      }

   if !is:null(i) then
      if cnv:C_integer(i,cnv_ ## i) then inline {
         if ((cnv_ ## i = cvpos(cnv_ ## i, StrLen(s))) == CvtFail)
            fail;
         }
      else
         runerr(101,i)


    if is:null(j) then inline {
       cnv_ ## j = StrLen(s) + 1;
       }
    else if cnv:C_integer(j,cnv_ ## j) then inline {
       if ((cnv_ ## j = cvpos(cnv_ ## j, StrLen(s))) == CvtFail)
          fail;
       if (cnv_ ## i > cnv_ ## j) {
          register C_integer tmp;
          tmp = cnv_ ## i;
          cnv_ ## i = cnv_ ## j;
          cnv_ ## j = tmp;
          }
       }
    else
       runerr(101,j)

#enddef


#ifdef UniconUnicode
/*
 * Codepoint bounds for the tagged string *s. str_anal has already set
 * cnv_i to the default (&pos when s defaulted to &subject, otherwise
 * 1) when *i is null; given positions are converted again against the
 * codepoint count. Declares uq_ncps, uq_ii, uq_jj and leaves by Fail,
 * like str_anal, on a position out of range.
 */
#begdef UqBounds(s, i, j, cnv_i, Fail)
   word uq_ncps, uq_ii, uq_jj;
   uq_ncps = uq_count(s);
   if (is:null(*(i))) {
      uq_ii = cnv_i;
      if (uq_ii > uq_ncps + 1)
         Fail;
      }
   else {
      C_integer uq_praw;
      if (!cnv_c_int(i, &uq_praw)) Fail;
      uq_ii = cvpos(uq_praw, uq_ncps);
      if (uq_ii == CvtFail) Fail;
      }
   if (is:null(*(j))) uq_jj = uq_ncps + 1;
   else {
      C_integer uq_praw;
      if (!cnv_c_int(j, &uq_praw)) Fail;
      uq_jj = cvpos(uq_praw, uq_ncps);
      if (uq_jj == CvtFail) Fail;
      }
   if (uq_ii > uq_jj) { word uq_t = uq_ii; uq_ii = uq_jj; uq_jj = uq_t; }
#enddef

/*
 * uq_any, uq_many - any() and many() on the tagged string *s: the new
 *  position, or 0 to fail. *i and *j are the positions as given, cnv_i
 *  the default for a null *i.
 */
UqBodyPart uq_any(dptr c, dptr s, dptr i, dptr j, word cnv_i)
   {
   unsigned char *uq_b;
   word uq_bpos;
   UqBounds(s, i, j, cnv_i, return 0)

   if (uq_ii == uq_jj)
      return 0;
   uq_b = (unsigned char *)StrLoc(*s);
   uq_bpos = uq_seek_pos(s, uq_ii - 1);
   if (!UqInCset(uq_b + uq_bpos,
                 uq_char_width(uq_b + uq_bpos, StrLen(*s) - uq_bpos), *c))
      return 0;
   return uq_ii + 1;
   }

UqBodyPart uq_many(dptr c, dptr s, dptr i, dptr j, word cnv_i)
   {
   unsigned char *uq_bytes = (unsigned char *)StrLoc(*s);
   word uq_blen = StrLen(*s), uq_bpos, start_i;
   UqBounds(s, i, j, cnv_i, return 0)

   start_i = uq_ii;
   uq_bpos = uq_seek_pos(s, uq_ii - 1);
   while (uq_ii < uq_jj) {
      int uq_w = uq_char_width(uq_bytes + uq_bpos, uq_blen - uq_bpos);
      if (!UqInCset(uq_bytes + uq_bpos, uq_w, *c))
         break;
      uq_bpos += uq_w;
      uq_ii++;
      }
   if (uq_ii == start_i)
      return 0;
   uq_seek_note(s, uq_ii - 1, uq_bpos);         /* for the tab() to come */
   return uq_ii;
   }
#endif                                  /* UniconUnicode */


"any(c,s,i1,i2) - produces min(i1,i2)+1 if s[min(i1,i2)] is contained "
"in c and i1 ~= i2, but fails otherwise."

function{0,1} any(c,s,i,j)
   str_anal( s, i, j )
   if !cnv:tmp_cset(c) then
      runerr(104,c)
   body {
#ifdef UniconUnicode
      if (IsUniQual(s)) {
         word uq_pos = uq_any(&c, &s, &i, &j, cnv_i);
         if (uq_pos == 0)
            fail;
         return C_integer uq_pos;
         }
#endif                                  /* UniconUnicode */
      if (cnv_i == cnv_j)
         fail;
      if (!Testb(StrLoc(s)[cnv_i-1], c))
         fail;
      return C_integer cnv_i+1;
      }
end


"bal(c1,c2,c3,s,i1,i2) - generates the sequence of integer positions in s up to"
" a character of c1 in s[i1:i2] that is balanced with respect to characters in"
" c2 and c3, but fails if there is no such position."

function{*} bal(c1,c2,c3,s,i,j)
   str_anal( s, i, j )
#ifdef UniconUnicode
   /*
    * c1 stays null when omitted: on a tagged subject that means every
    *  character, not just the 256 of &cset.
    */
   if is:null(c1) then inline { }
   else if !cnv:tmp_cset(c1) then
      runerr(104,c1)
#else                                   /* UniconUnicode */
   if !def:tmp_cset(c1,k_cset) then
      runerr(104,c1)
#endif                                  /* UniconUnicode */
   if !def:tmp_cset(c2,lparcs) then
      runerr(104,c2)
   if !def:tmp_cset(c3,rparcs) then
      runerr(104,c3)

   body {
      C_integer cnt;
      char c;
      CURTSTATVAR();

#ifdef UniconUnicode
      /*
       * Each character is tested by codepoint (UqInCset). An omitted c1
       * accepts every character.
       */
      if (IsUniQual(s)) {
         unsigned char *uq_b;
         word uq_bpos;
         int uq_w;
         UqBounds(&s, &i, &j, cnv_i, fail)
         uq_bpos = uq_seek_pos(&s, uq_ii - 1);
         cnt = 0;
         while (uq_ii < uq_jj) {
            uq_b = (unsigned char *)StrLoc(s);   /* may move across suspend */
            uq_w = uq_char_width(uq_b + uq_bpos, StrLen(s) - uq_bpos);
            if (cnt == 0 &&
                (is:null(c1) || UqInCset(uq_b + uq_bpos, uq_w, c1))) {
               suspend C_integer uq_ii;
               uq_b = (unsigned char *)StrLoc(s);
               }
            if (UqInCset(uq_b + uq_bpos, uq_w, c2))
               cnt++;
            else if (UqInCset(uq_b + uq_bpos, uq_w, c3))
               cnt--;
            if (cnt < 0)
               fail;
            uq_bpos += uq_w;
            uq_ii++;
            }
         fail;
         }
      if (is:null(c1)) {                /* omitted: &cset */
         c1.dword = D_Cset;
         BlkLoc(c1) = (union block *)&k_cset;
         }
#endif                                  /* UniconUnicode */

      /*
       * Loop through characters in s[i:j].  When a character in c2
       * is found, increment cnt; when a character in c3 is found, decrement
       * cnt.  When cnt is 0 there have been an equal number of occurrences
       * of characters in c2 and c3, i.e., the string to the left of
       * i is balanced.  If the string is balanced and the current character
       * (s[i]) is in c, suspend with i.  Note that if cnt drops below
       *  zero, bal fails.
       */
      cnt = 0;
      while (cnv_i < cnv_j) {
         c = ToAscii(StrLoc(s)[cnv_i-1]);
         if (cnt == 0 && Testb(c, c1)) {
            suspend C_integer cnv_i;
            }
         if (Testb(c, c2))
            cnt++;
         else if (Testb(c, c3))
            cnt--;
         if (cnt < 0)
            fail;
         cnv_i++;
         }
      /*
       * Eventually fail.
       */
      fail;
      }
end


"find(s1,s2,i1,i2) - generates the sequence of positions in s2 at which "
"s1 occurs as a substring in s2[i1:i2], but fails if there is no such position."

function{*} find(s1,s2,i,j)
   str_anal( s2, i, j )
   if !cnv:string(s1) then
      runerr(103,s1)

   body {
      register char *str1, *str2;
      C_integer s1_len, l, term;
      CURTSTATVAR();

      s1_len = StrLen(s1);

      /*
       * Unicode: same reasoning as match() above -- i/j mean
       * codepoints for a tagged s2, the byte comparison itself doesn't
       * need to change (UTF-8 self-synchronization), only the position
       * bookkeeping does. Unlike match(), find() is a generator, so
       * this walks one codepoint at a time across the window, testing
       * s1 at each byte offset a codepoint boundary lands on, and
       * suspending the codepoint index rather than the byte offset.
       */
#ifdef UniconUnicode
      if (IsUniQual(s2)) {
         word uq_bpos, uq_bend;
         unsigned char *uq_bytes, uq_first;
         UqBounds(&s2, &i, &j, cnv_i, fail)

         uq_bytes = (unsigned char *)StrLoc(s2);
         uq_bpos = uq_seek_pos(&s2, uq_ii - 1);
         uq_bend = uq_seek_pos(&s2, uq_jj - 1);

         /*
          * Test each character boundary up to and including j, so an
          * empty s1 is found at j too. A match must also end on a
          * boundary, not inside a multi-byte character. Most positions
          * are ruled out by the first byte of s1 alone.
          */
         uq_first = s1_len > 0 ? *(unsigned char *)StrLoc(s1) : 0;
         for (;;) {
            /* refetch: a collection during suspend can move s2 */
            uq_bytes = (unsigned char *)StrLoc(s2);
            if (uq_bpos + s1_len <= uq_bend &&
                (s1_len == 0 || uq_bytes[uq_bpos] == uq_first) &&
                memcmp(StrLoc(s1), uq_bytes + uq_bpos, s1_len) == 0 &&
                uq_span(uq_bytes, StrLen(s2), uq_bpos,
                        uq_bpos + s1_len) >= 0)
               suspend C_integer uq_ii;
            if (uq_ii >= uq_jj)
               break;
            uq_bytes = (unsigned char *)StrLoc(s2);
            uq_bpos += uq_char_width(uq_bytes + uq_bpos,
                                     StrLen(s2) - uq_bpos);
            uq_ii++;
            }
         fail;
         }
#endif                                  /* UniconUnicode */

      /*
       * Loop through s2[i:j] trying to find s1 at each point, stopping
       * when the remaining portion s2[i:j] is too short to contain s1.
       * Optimize me!
       */
      term = cnv_j - s1_len;
      while (cnv_i <= term) {
         str1 = StrLoc(s1);
         str2 = StrLoc(s2) + cnv_i - 1;
         l    = s1_len;

         /*
          * Compare strings on a byte-wise basis; if the end is reached
          * before inequality is found, suspend with the position of the
          * string.
          */
         do {
            if (l-- <= 0) {
               suspend C_integer cnv_i;
               break;
               }
            } while (*str1++ == *str2++);
         cnv_i++;
         }
      fail;
      }
end


"many(c,s,i1,i2) - produces the position in s after the longest initial "
"sequence of characters in c in s[i1:i2] but fails if there is none."

function{0,1} many(c,s,i,j)
   str_anal( s, i, j )
   if !cnv:tmp_cset(c) then
      runerr(104,c)
   body {
      C_integer start_i = cnv_i;

      /*
       * Unicode: str_anal (above) computed cnv_i/cnv_j using
       * StrLen(s) -- byte semantics. For a tagged s, uq_many()
       * computes codepoint bounds from the original i/j parameters and
       * walks by character, testing each by codepoint (UqInCset):
       * 0-255 in the cset's bitmap, above that in its ranges.
       */
#ifdef UniconUnicode
      if (IsUniQual(s)) {
         word uq_pos = uq_many(&c, &s, &i, &j, cnv_i);
         if (uq_pos == 0)
            fail;
         return C_integer uq_pos;
         }
#endif                                  /* UniconUnicode */

      /*
       * Move i along s[i:j] until a character that is not in c is found
       *  or the end of the string is reached.
       */
      while (cnv_i < cnv_j) {
         if (!Testb(ToAscii(StrLoc(s)[cnv_i-1]), c))
            break;
         cnv_i++;
         }
      /*
       * Fail if no characters in c were found; otherwise
       *  return the position of the first character not in c.
       */
      if (cnv_i == start_i)
         fail;
      return C_integer cnv_i;
      }
end


"match(s1,s2,i1,i2) - produces i1+*s1 if s1==s2[i1+:*s1], but fails otherwise."

function{0,1} match(s1,s2,i,j)
   str_anal( s2, i, j )
   if !cnv:tmp_string(s1) then
      runerr(103,s1)
   body {
      char *str1, *str2;

      /*
       * Unicode: i/j mean codepoints, not bytes, for a tagged s2.
       * str_anal (above) already computed cnv_i/cnv_j using byte-based
       * StrLen(s2) -- discarded here in favor of recomputing from the
       * original i/j the same way many()/sect() do. The byte-level
       * comparison itself is unchanged and doesn't need to become
       * codepoint-aware: UTF-8 is self-synchronizing, so an exact byte
       * match beginning and ending at codepoint boundaries is already
       * a correct codepoint-level match. Only the bounds fed into the
       * comparison, and the position returned, need to mean codepoints.
       */
#ifdef UniconUnicode
      if (IsUniQual(s2)) {
         word uq_bstart, uq_bend, uq_s1cp;
         unsigned char *uq_bytes;
         UqBounds(&s2, &i, &j, cnv_i, fail)

         uq_bytes = (unsigned char *)StrLoc(s2);
         uq_bstart = uq_seek_pos(&s2, uq_ii - 1);
         uq_bend = uq_seek_pos(&s2, uq_jj - 1);

         if (uq_bend - uq_bstart < StrLen(s1))
            fail;
         if (memcmp(StrLoc(s1), uq_bytes + uq_bstart, StrLen(s1)) != 0)
            fail;

         /*
          * Count the characters of s2 the match covers, whether or not
          * s1 is tagged; fail if it ends inside a multi-byte character.
          */
         uq_s1cp = uq_span(uq_bytes, StrLen(s2), uq_bstart,
                           uq_bstart + StrLen(s1));
         if (uq_s1cp < 0)
            fail;
         return C_integer uq_ii + uq_s1cp;
         }
#endif                                  /* UniconUnicode */

      /*
       * Cannot match unless s2[i:j] is as long as s1.
       */
      if (cnv_j - cnv_i < StrLen(s1))
         fail;

      /*
       * Compare s1 with s2[i:j] for *s1 characters; fail if an
       *  inequality is found.
       */
      str1 = StrLoc(s1);
      str2 = StrLoc(s2) + cnv_i - 1;
      for (cnv_j = StrLen(s1); cnv_j > 0; cnv_j--)
         if (*str1++ != *str2++)
            fail;

      /*
       * Return position of end of matched string in s2.
       */
      return C_integer cnv_i + StrLen(s1);
      }
end


"upto(c,s,i1,i2) - generates the sequence of integer positions in s up to a "
"character in c in s[i2:i2], but fails if there is no such position."

function{*} upto(c,s,i,j)
   str_anal( s, i, j )
   if !cnv:tmp_cset(c) then
      runerr(104,c)
   body {
      C_integer tmp;
      CURTSTATVAR();

#ifdef UniconUnicode
      if (IsUniQual(s)) {
         unsigned char *uq_b;
         word uq_bpos;
         int uq_w;
         UqBounds(&s, &i, &j, cnv_i, fail)
         uq_bpos = uq_seek_pos(&s, uq_ii - 1);
         while (uq_ii < uq_jj) {
            uq_b = (unsigned char *)StrLoc(s);   /* may move across suspend */
            uq_w = uq_char_width(uq_b + uq_bpos, StrLen(s) - uq_bpos);
            if (UqInCset(uq_b + uq_bpos, uq_w, c))
               suspend C_integer uq_ii;
            uq_bpos += uq_w;
            uq_ii++;
            }
         fail;
         }
#endif                                  /* UniconUnicode */

      /*
       * Look through s[i:j] and suspend position of each occurrence of
       * of a character in c.
       */
      while (cnv_i < cnv_j) {
         tmp = (C_integer)ToAscii(StrLoc(s)[cnv_i-1]);
         if (Testb(tmp, c)) {
            suspend C_integer cnv_i;
            }
         cnv_i++;
         }
      /*
       * Eventually fail.
       */
      fail;
      }
end

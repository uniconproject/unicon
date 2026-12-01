/*
 * File: fscan.r
 *  Contents: move, pos, tab.
 */

"move(i) - move &pos by i, return substring of &subject spanned."
" Reverses effects if resumed."

function{0,1+} move(i)

   if !def:C_integer(i, 1) then
      runerr(101,i)

   abstract {
      return string
      }

   body {
      register C_integer j;
      C_integer oldpos;
      word uq_total;
      CURTSTATE();

      /*
       * Save old &pos.  Local variable j holds &pos before the move.
       *
       * Unicode: if &subject is tagged, i, j and &pos count
       * codepoints. The position arithmetic does not depend on the
       * unit; only the extraction, which turns a position into a byte
       * pointer, does. uq_total, the subject's length in codepoints
       * (cached count or a scan, as for *s), is the bound.
       */
      oldpos = j = k_pos;

#ifdef UniconUnicode
      if (IsUniQual(k_subject)) {
         if (CpCount(k_subject) != CpCountSentinel)
            uq_total = CpCount(k_subject);
         else
            uq_scan((unsigned char *)StrLoc(k_subject), StrLen(k_subject), &uq_total);
         }
      else
#endif                                  /* UniconUnicode */
         uq_total = StrLen(k_subject);
#ifdef UniconUnicode
      /* a character position past the end would seek outside &subject */
      if (IsUniQual(k_subject) && k_pos > uq_total + 1)
         runerr(205, kywd_pos);
#endif                                  /* UniconUnicode */

      /*
       * If attempted move is past either end of the string, fail.
       */
      /*
       * Compare without adding i to j: the sum can overflow.
       */
      if (i <= -j || i > uq_total + 1 - j)
         fail;

      /*
       * Set new &pos.
       */
      k_pos += i;
      EVVal(k_pos, E_Spos);

      /*
       * Make sure i >= 0.
       */
      if (i < 0) {
         j += i;
         i = -i;
         }

      /*
       * Suspend substring of &subject that was moved over.
       */
#ifdef UniconUnicode
      if (IsUniQual(k_subject)) {
         unsigned char *uq_bytes = (unsigned char *)StrLoc(k_subject);
         word uq_blen = StrLen(k_subject);
         word uq_start = uq_seek_cp(uq_bytes, uq_blen, j - 1);
         word uq_end = uq_start +
            uq_seek_cp(uq_bytes + uq_start, uq_blen - uq_start, i);
         struct descrip uq_res;          /* suspended at once, not tended */
         MakeStr((char *)(uq_bytes + uq_start), uq_end - uq_start, &uq_res);
         /* tagged, with its count, if it holds a multi-byte character */
         if (uq_end - uq_start > i) {
            SetUniQual(uq_res);
            if ((uword)i <= CpCountMax)
               SetCpCount(uq_res, i);
            }
         suspend uq_res;
         }
      else
#endif                                  /* UniconUnicode */
         suspend string(i, StrLoc(k_subject) + j - 1);

      /*
       * If move is resumed, restore the old position and fail.
       * &subject may have changed while suspended, so re-read its length.
       */
#ifdef UniconUnicode
      if (IsUniQual(k_subject)) {
         if (CpCount(k_subject) != CpCountSentinel)
            uq_total = CpCount(k_subject);
         else
            uq_scan((unsigned char *)StrLoc(k_subject), StrLen(k_subject), &uq_total);
         }
      else
#endif                                  /* UniconUnicode */
         uq_total = StrLen(k_subject);
      if (oldpos > uq_total + 1)
         runerr(205, kywd_pos);
      else {
         k_pos = oldpos;
         EVVal(k_pos, E_Spos);
         }

      fail;
      }
end


"pos(i) - test if &pos is at position i in &subject."

function{0,1} pos(i)

   if !cnv:C_integer(i) then
      runerr(101, i)

   abstract {
      return integer
      }
   body {
      word uq_total;
      CURTSTATE();

      /*
       * Unicode: pos() only compares positions, and cvpos() does
       * not depend on the unit. On a tagged subject the bound passed
       * to it is the length in codepoints.
       */
#ifdef UniconUnicode
      if (IsUniQual(k_subject)) {
         if (CpCount(k_subject) != CpCountSentinel)
            uq_total = CpCount(k_subject);
         else
            uq_scan((unsigned char *)StrLoc(k_subject), StrLen(k_subject), &uq_total);
         }
      else
#endif                                  /* UniconUnicode */
         uq_total = StrLen(k_subject);

      /*
       * Fail if &pos is not equivalent to i, return i otherwise.
       */
      if ((i = cvpos(i, uq_total)) != k_pos)
         fail;
      return C_integer i;
      }
end


"tab(i) - set &pos to i, return substring of &subject spanned."
"Reverses effects if resumed."

function{0,1+} tab(i)

   if !def:C_integer(i, 0) then
      runerr(101, i);

   abstract {
      return string
      }

   body {
      C_integer j, t, oldpos;
      word uq_total;
      CURTSTATE();

      /*
       * Unicode: same shape as move() -- uq_total replaces
       * StrLen(k_subject) as the bound everywhere (cvpos() is already
       * unit-agnostic), and only the final substring extraction needs
       * a tagged-aware branch to turn positions into byte pointers.
       */
#ifdef UniconUnicode
      if (IsUniQual(k_subject)) {
         if (CpCount(k_subject) != CpCountSentinel)
            uq_total = CpCount(k_subject);
         else
            uq_scan((unsigned char *)StrLoc(k_subject), StrLen(k_subject), &uq_total);
         }
      else
#endif                                  /* UniconUnicode */
         uq_total = StrLen(k_subject);
#ifdef UniconUnicode
      /* a character position past the end would seek outside &subject */
      if (IsUniQual(k_subject) && k_pos > uq_total + 1)
         runerr(205, kywd_pos);
#endif                                  /* UniconUnicode */

      /*
       * Convert i to an absolute position.
       */
      i = cvpos(i, uq_total);
      if (i == CvtFail)
         fail;

      /*
       * Save old &pos.  Local variable j holds &pos before the tab.
       */
      oldpos = j = k_pos;

      /*
       * Set new &pos.
       */
      k_pos = i;
      EVVal(k_pos, E_Spos);

      /*
       *  Make i the length of the substring &subject[i:j]
       */
      if (j > i) {
         t = j;
         j = i;
         i = t - j;
         }
      else
         i = i - j;

      /*
       * Suspend the portion of &subject that was tabbed over.
       */
#ifdef UniconUnicode
      if (IsUniQual(k_subject)) {
         unsigned char *uq_bytes = (unsigned char *)StrLoc(k_subject);
         word uq_blen = StrLen(k_subject);
         word uq_start = uq_seek_cp(uq_bytes, uq_blen, j - 1);
         word uq_end = uq_start +
            uq_seek_cp(uq_bytes + uq_start, uq_blen - uq_start, i);
         struct descrip uq_res;          /* suspended at once, not tended */
         MakeStr((char *)(uq_bytes + uq_start), uq_end - uq_start, &uq_res);
         /* tagged, with its count, if it holds a multi-byte character */
         if (uq_end - uq_start > i) {
            SetUniQual(uq_res);
            if ((uword)i <= CpCountMax)
               SetCpCount(uq_res, i);
            }
         suspend uq_res;
         }
      else
#endif                                  /* UniconUnicode */
         suspend string(i, StrLoc(k_subject) + j - 1);

      /*
       * If tab is resumed, restore the old position and fail.
       * &subject may have changed while suspended, so re-read its length.
       */
#ifdef UniconUnicode
      if (IsUniQual(k_subject)) {
         if (CpCount(k_subject) != CpCountSentinel)
            uq_total = CpCount(k_subject);
         else
            uq_scan((unsigned char *)StrLoc(k_subject), StrLen(k_subject), &uq_total);
         }
      else
#endif                                  /* UniconUnicode */
         uq_total = StrLen(k_subject);
      if (oldpos > uq_total + 1)
         runerr(205, kywd_pos);
      else {
         k_pos = oldpos;
         EVVal(k_pos, E_Spos);
         }

      fail;
      }
end

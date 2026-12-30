/*
 * File: fscan.r
 *  Contents: move, pos, tab.
 */

#ifdef UniconUnicode
/*
 * uq_move, uq_tab - move(i) and tab(i) on a tagged &subject: set &pos
 *  and make d the string moved over. Return the old &pos, 0 to fail, or
 *  -1 when &pos is past the end of &subject, where it would seek outside
 *  it (error 205).
 */
UqBodyPart uq_move(C_integer i, dptr d)
   {
   C_integer j;
   word uq_total;
   CURTSTATE();

   j = k_pos;
   uq_total = uq_count(&k_subject);
   if (j > uq_total + 1)
      return -1;
   /* compare without adding i to j: the sum can overflow */
   if (i <= -j || i > uq_total + 1 - j)
      return 0;
   k_pos = j + i;
   if (i < 0)
      uq_section(&k_subject, j + i - 1, -i, d);
   else
      uq_section(&k_subject, j - 1, i, d);
   return j;
   }

UqBodyPart uq_tab(C_integer i, dptr d)
   {
   C_integer j;
   word uq_total;
   CURTSTATE();

   j = k_pos;
   uq_total = uq_count(&k_subject);
   if (j > uq_total + 1)
      return -1;
   i = cvpos(i, uq_total);
   if (i == CvtFail)
      return 0;
   k_pos = i;
   if (j > i)
      uq_section(&k_subject, i - 1, j - i, d);
   else
      uq_section(&k_subject, j - 1, i - j, d);
   return j;
   }
#endif                                  /* UniconUnicode */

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
       * Unicode: if &subject is tagged, i and &pos count codepoints,
       * and uq_move() does the move.
       */
#ifdef UniconUnicode
      if (IsUniQual(k_subject)) {
         oldpos = uq_move(i, &result);
         if (oldpos == 0)
            fail;
         if (oldpos < 0)
            runerr(205, kywd_pos);
         EVVal(k_pos, E_Spos);
         suspend result;
         }
      else
#endif                                  /* UniconUnicode */
         {
         /*
          * Save old &pos.  Local variable j holds &pos before the move.
          */
         oldpos = j = k_pos;

         /*
          * If attempted move is past either end of the string, fail.
          * Compare without adding i to j: the sum can overflow.
          */
         if (i <= -j || i > (word)StrLen(k_subject) + 1 - j)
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
         suspend string(i, StrLoc(k_subject) + j - 1);
         }

      /*
       * If move is resumed, restore the old position and fail.
       * &subject may have changed while suspended, so re-read its length.
       */
#ifdef UniconUnicode
      if (IsUniQual(k_subject)) {
         uq_total = uq_count(&k_subject);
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
         uq_total = uq_count(&k_subject);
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
       * Unicode: if &subject is tagged, uq_tab() does the tab, as in
       * move().
       */
#ifdef UniconUnicode
      if (IsUniQual(k_subject)) {
         oldpos = uq_tab(i, &result);
         if (oldpos == 0)
            fail;
         if (oldpos < 0)
            runerr(205, kywd_pos);
         EVVal(k_pos, E_Spos);
         suspend result;
         }
      else
#endif                                  /* UniconUnicode */
         {
         /*
          * Convert i to an absolute position.
          */
         i = cvpos(i, StrLen(k_subject));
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
         suspend string(i, StrLoc(k_subject) + j - 1);
         }

      /*
       * If tab is resumed, restore the old position and fail.
       * &subject may have changed while suspended, so re-read its length.
       */
#ifdef UniconUnicode
      if (IsUniQual(k_subject)) {
         uq_total = uq_count(&k_subject);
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

/*
 * llex.c -- lexical analysis routines.
 */

#include "link.h"
#include "tproto.h"
#include "tglobals.h"
#include "opcode.h"

int nlflag = 0;         /* newline last seen */

#if !EBCDIC
   #define tonum(c)     (isdigit(c) ? (c - '0') : ((c & 037) + 9))
#endif                                  /* !EBCDIC */

#if !EBCDIC
/*
 * getopc - get an opcode from infile, return the opcode number (via
 *  binary search of opcode table), and point id at the name of the opcode.
 */
int getopc(char **id)
   {
   register char *s;
   register struct opentry *p;
   register int test;
   word indx;
   int low, high, cmp;

   /*
    * Skip blank lines and whitespace at the end of a line: they leave
    *  an empty name with the newline seen.
    */
   do {
      indx = getstr();
      if (indx == -1)
         return EOF;
      } while (lsspace[indx] == '\0' && nlflag);
   s = &lsspace[indx];
   low = 0;
   high = NOPCODES;
   do {
      test = (low + high) / 2;
      p = &optable[test];
      if ((cmp = strcmp(p->op_name, s)) < 0)
         low = test + 1;
      else if (cmp > 0)
         high = test;
      else {
         *id = p->op_name;
         return (p->op_code);
         }
      } while (low < high);
   *id = s;
   return 0;
   }
#else                                   /* !EBCDIC */
/*
 * getopc - get an opcode from infile, return the opcode number (via
 * sequential search of opcode table) and point id at the name of the opcode.
 */

int getopc(id)
char **id;
   {
   register char *s;
   register struct opentry *p;
   register int test;
   word indx;

   /*
    * Skip blank lines and whitespace at the end of a line: they leave
    *  an empty name with the newline seen.
    */
   do {
      indx = getstr();
      if (indx == -1)
         return EOF;
      } while (lsspace[indx] == '\0' && nlflag);
   s = &lsspace[indx];
   for(test=0;test < NOPCODES; test++) {
       p = &optable[test];
       if( strcmp(p->op_name, s) == 0) {
           *id = p->op_name;
           return (p->op_code);
       }
   }
   *id = s;
   return 0;
   }
#endif                                  /* !EBCDIC */

/*
 * getid - get an identifier from infile, put it in the identifier
 *  table, and return a index to it.
 */
word getid()
   {
   word indx;

   indx = getstr();
   if (indx == -1)
      return EOF;
   return putident((int)strlen(&lsspace[indx])+1, 1);
   }

/*
 * getstr - get an identifier from infile and return an index to it.
 */
word getstr()
   {
   register int c;
   register word indx;

   indx = lsfree;
   while ((c = getc(infile)) == ' ' || c == '\t' || c == '\r') ;
   if (c == EOF)
      return -1;
   if (c == '\014') {           /* ^L sentinel between .u2 and .u1 portions */
      c = getc(infile);         /* discard following newline */
      if (c == '\r') c = getc(infile); /* optional carriage return */
      return -1;
      }

   /*
    * stop on any non-identifier character (whitespace or comma)
    */
   while (c != ' ' && c != '\t' && c != '\n' && c != '\r' && c != ',' &&
      c != EOF) {

      if (indx >= stsize)
         lsspace = (char *)trealloc(lsspace, NULL, &stsize, 1, 1,
            "string space");
      lsspace[indx++] = c;
      c = getc(infile);
      }
   if (indx >= stsize)
      lsspace = (char *)trealloc(lsspace, NULL, &stsize, 1, 1,
         "string space");
   lsspace[indx] = '\0';
   while (c == '\r') c = getc(infile);
   nlflag = (c == '\n');
   return lsfree;
   }

/*
 * getrest - get the rest of the line from infile, put it in the identifier
 *  table, and return its index in the string space.  Blanks around it are
 *  separators, not part of it.
 */
word getrest()
   {
   register int c;
   register word indx;

   indx = lsfree;

   while ((c = getc(infile)) == ' ' || c == '\t') ;

   /*
    * Code Builder lets carriage returns through on occasion
    */
   for ( ; c != '\n' && c != '\r' && c != EOF; c = getc(infile)) {

      if (indx >= stsize)
         lsspace = (char *)trealloc(lsspace, NULL, &stsize, 1, 1,
            "string space");
      lsspace[indx++] = c;
      }
   while (indx > lsfree && (lsspace[indx-1] == ' ' || lsspace[indx-1] == '\t'))
      indx--;
   if (indx >= stsize)
      lsspace = (char *)trealloc(lsspace, NULL, &stsize, 1, 1,
         "string space");
   lsspace[indx++] = '\0';
   while (c == '\r') c = getc(infile);
   nlflag = (c == '\n');
   return putident((int)(indx - lsfree), 1);
   }

/*
 * getdec - get a decimal integer from infile, and return it.
 */
int getdec()
   {
   register int c, n;
   int sign = 1, rv;

   n = 0;
   while ((c = getc(infile)) == ' ' || c == '\t') ;
   if (c == EOF)
      return 0;
   if (c == '-') {
      sign = -1;
      c = getc(infile);
      }
   while (c >= '0' && c <= '9') {
      /* stop at the largest int rather than overflow */
      if (n > (INT_MAX - (c - '0')) / 10)
         n = INT_MAX;
      else
         n = n * 10 + (c - '0');
      c = getc(infile);
      }
   nlflag = (c == '\n');
   rv = n * sign;
   return rv;                                   /* some compilers ... */
   }

/*
 * getoct - get an octal number from infile, and return it.
 */
int getoct()
   {
   register int c, n;

   n = 0;
   while ((c = getc(infile)) == ' ' || c == '\t') ;
   if (c == EOF)
      return 0;
   while (c >= '0' && c <= '7') {
      n = (n << 3) | (c - '0');
      c = getc(infile);
      }
   nlflag = (c == '\n');
   return n;
   }

/*
 *  Get integer, but if it's too large for a long, put the string via wp
 *   and return -1.
 */
word getint(int j,word *wp)
   {
   register int c;
   int over = 0;
   register word indx;
   word lim;
   double result = 0;
   word lresult = 0;
   double radix;
   long iradix;

   /*
    * j is the length the ucode file gives for the digits that follow.
    * Room is reserved for that many characters, a radix letter and a
    * NUL; characters beyond that are read but not stored.
    */
   if (j < 0 || j > INT_MAX - 3)
      quit("bad integer literal length in ucode");
   j += 2;   /* incase we need to add a '\0' and make it into a string */
   if (lsfree + j >= stsize)
      lsspace = (char *)trealloc(lsspace, NULL, &stsize, 1, j, "string space");
   indx = lsfree;
   lim = lsfree + j - 1;

   while ((c = getc(infile)) >= '0' && c <= '9') {
      if (indx < lim)
         lsspace[indx++] = c;
      result = result * 10 + (c - '0');
      /*
       * The overflow flag used to be set after this addition, so the
       * first digit past MaxLong was a signed overflow.
       */
      if (!over) {
         word dig = c - '0';
         if (lresult > (MaxLong - dig) / 10)
            over = 1;
         else
            lresult = lresult * 10 + dig;
         }
      if (result >= (double)MaxLong) {
         over = 1;                      /* flag overflow */
         result = 0;                    /* reset to avoid fp exception */
         }
      }
   if (c == 'r' || c == 'R') {
      if (indx < lim)
         lsspace[indx++] = c;
      radix = result;
      iradix = (long)result;
      lresult = 0;
      result = 0;
      while ((c = getc(infile)) != 0 && c != EOF) {
         if (indx < lim)
            lsspace[indx++] = c;
         if (isdigit(c) || isalpha(c))
            c = tonum(c);
         else
            break;
         result = result * radix + c;
         if (!over) {
            word rad = (word)iradix;
            /*
             * Same as the decimal loop: decide overflow before the
             * multiply.  A radix of 1 is a real radix, not an error.
             */
            if (rad < 1 || c < 0 ||
                lresult > (MaxLong - (word)c) / rad)
               over = 1;
            else
               lresult = lresult * rad + (word)c;
            }
         if (result >= (double)MaxLong) {
            over = 1;                   /* flag overflow */
            result = 0;                 /* reset to avoid fp exception */
            }
         }
      }
   nlflag = (c == '\n');
   if (!over) {
      return lresult;                   /* integer is small enough */
   }
   else {                               /* integer is too large */
      lsspace[indx++] = '\0';
      *wp = putident((int)(indx - lsfree), 1); /* convert integer to string */
      return -1;                        /* indicate integer is too big */
      }
   }

/*
 * getreal - get an Icon real number from infile, and return it.
 */
double getreal()
   {
   /*
    * The digits are collected in a buffer that grows as needed.  A real
    * literal can have any number of digits, in a ucode file and in the
    * source it came from; a fixed-size buffer here was overrun by one
    * longer than the buffer.
    */
   static char *cbuf = NULL;
   static size_t cap = 0;
   size_t len = 0, ep;
   double n;
   register int c;
   long d, e;
   int esign;

#define RealPut(ch) do { \
   if (len + 1 >= cap) { \
      cap = cap ? cap * 2 : 128; \
      if ((cbuf = (char *)realloc(cbuf, cap)) == NULL) \
         quit("out of memory for real literal"); \
      } \
   cbuf[len++] = (ch); \
   } while (0)

   d = 0;
   while ((c = getc(infile)) == '0')
      ;
   while (c >= '0' && c <= '9') {
      RealPut(c);
      if (d < 1000000)
         d++;
      c = getc(infile);
      }
   if (c == '.') {
      if (len == 0)
         RealPut('0');
      RealPut(c);
      while ((c = getc(infile)) >= '0' && c <= '9')
         RealPut(c);
      }
   ep = len;
   if (c == 'e' || c == 'E') {
      RealPut(c);
      if ((c = getc(infile)) == '+' || c == '-') {
         esign = (c == '-');
         RealPut(c);
         c = getc(infile);
         }
      else
         esign = 0;
      e = 0;
      while (c >= '0' && c <= '9') {
         if (e < 1000000)               /* far past LogHuge already */
            e = e * 10 + c - '0';
         RealPut(c);
         c = getc(infile);
         }
      if (esign) e = -e;
      e += d - 1;
      if (labs(e) >= LogHuge)
         len = ep;
      }
   RealPut('\0');
#undef RealPut
   n = atof(cbuf);
   nlflag = (c == '\n');
   return n;
   }

/*
 * getlab - get a label ("L" followed by a number) from infile,
 *  and return the number.
 */

int getlab()
   {
   register int c;

   while ((c = getc(infile)) != 'L' && c != EOF && c != '\n') ;
   if (c == 'L')
      return getdec();
   nlflag = (c == '\n');
   return 0;
   }

/*
 * getstrlit - get a string literal from infile, as a string
 *  of octal bytes, and return its index into the string table.
 */
word getstrlit(register int l)
   {
   register word indx;

   if (l < 0 || l > INT_MAX - 2)
      quit("bad string literal length in ucode");
   if (lsfree + l >= stsize)
      lsspace = (char *)trealloc(lsspace, NULL, &stsize, 1, l, "string space");
   indx = lsfree;
   /*
    * The caller records l as the literal's length, so fill all l
    * characters even if the line or the file ends before that.
    */
   while (l-- > 0)
      lsspace[indx++] = (nlflag || feof(infile)) ? 0 : getoct();
   if (indx >= stsize)
      lsspace = (char *)trealloc(lsspace, NULL, &stsize, 1, 1,
         "string space");
   lsspace[indx++] = '\0';
   return putident((int)(indx-lsfree), 1);
   }

/*
 * newline - skip to next line.
 */
void newline()
   {
   register int c;

   if (!nlflag) {
      while ((c = getc(infile)) != '\n' && c != EOF) ;
      }
   nlflag = 0;
   }

/*
 * skipblank - skip blank lines, and lines holding only blanks, at the
 *  start of the next line of infile.
 */
void skipblank()
   {
   register int c;

   do {
      while ((c = getc(infile)) == ' ' || c == '\t' || c == '\r') ;
      } while (c == '\n');
   if (c != EOF)
      ungetc(c, infile);
   }

/*
 * Store string syntax code in the string pointed to by synt.
 * Return 0 for success, -1 for failure.
 */
word getsynt(char **synt)
   {
   word indx = getstr();
   if (indx == -1)
      return -1;
   *synt = &lsspace[indx];
   return 0;
   }

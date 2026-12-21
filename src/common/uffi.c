/*
 * uffi.c -- C prototypes and calls through libffi for
 *  loadfunc(lib, name, prototype).
 *
 *  uffi_parse() turns a prototype such as "double cos(double)" into a
 *  uffi_sig, uffi_prep() builds the libffi call data for it, and
 *  uffi_call() calls the function and returns the errno it left.  The
 *  runtime (src/runtime/fload.r)
 *  converts Unicon values to and from the uffi_value that each call
 *  takes and gives back.
 *
 *  The prototype is C text for one function: a result type, an
 *  optional name, and a parameter list of types with optional names.
 *  A prototype may end with "...": the types of the arguments after the
 *  parameters come from their values at each call.
 *  Types are the integer types (char through long long, signed and
 *  unsigned, _Bool, size_t, time_t and the <stdint.h> names), float and
 *  double, char * for strings, T[] or T * for arrays of a numeric T,
 *  and any other pointer, which becomes an external value tagged with
 *  the pointer's type name.  A struct, or a pointer to one, needs its
 *  layout after the prototype ("; struct tm = ..."): it is then a record.
 */

#include "../h/define.h"
#include "../h/config.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <stddef.h>
#include <stdint.h>
#include <errno.h>
#include <time.h>
#ifdef Concurrent
#include <pthread.h>
#endif                                  /* Concurrent */

#ifdef HAVE_LIBFFI
/*
 * Windows builds link statically (configure passes --static), so
 * libffi's data symbols are not imported from a DLL.
 */
#if defined(_WIN32) && !defined(FFI_STATIC_BUILD)
#define FFI_STATIC_BUILD
#endif
#include <ffi.h>
#endif                                  /* HAVE_LIBFFI */

#include "../h/uffi.h"

/*
 * Tokens of a prototype: identifiers, numbers, and the punctuation
 *  * [ ] ( ) , ; = { }   "..." is a token of its own.
 */
#define MAXTOKENS 400
#define TOKLEN 64

struct pstate {
   char tok[MAXTOKENS][TOKLEN];
   int ntok, pos;
   char *err;
   int errlen;
   int fnptr;           /* ptype1 saw a pointer to a function */
   };

static int tokenize(struct pstate *ps, char *s);
static int ptype(struct pstate *ps, struct uffi_type *t, int isresult,
                 char *name);
static int pparams(struct pstate *ps, struct uffi_sig *sig, int iscallback);
static int fail(struct pstate *ps, char *msg, char *arg);

static int fail(struct pstate *ps, char *msg, char *arg)
   {
   if (ps->err && ps->errlen > 0) {
      if (arg)
         snprintf(ps->err, ps->errlen, "%s: %s", msg, arg);
      else
         snprintf(ps->err, ps->errlen, "%s", msg);
      }
   return 0;
   }

static int tokenize(struct pstate *ps, char *s)
   {
   int n;

   ps->ntok = ps->pos = 0;
   while (*s) {
      if (isspace((unsigned char)*s)) {
         s++;
         continue;
         }
      if (ps->ntok >= MAXTOKENS)
         return fail(ps, "prototype too long", NULL);
      if (isalpha((unsigned char)*s) || *s == '_') {
         for (n = 0; isalnum((unsigned char)*s) || *s == '_'; s++)
            if (n < TOKLEN - 1)
               ps->tok[ps->ntok][n++] = *s;
            else
               return fail(ps, "name too long", NULL);
         ps->tok[ps->ntok++][n] = '\0';
         }
      else if (isdigit((unsigned char)*s)) {
         for (n = 0; isalnum((unsigned char)*s); s++)
            if (n < TOKLEN - 1)
               ps->tok[ps->ntok][n++] = *s;
            else
               return fail(ps, "number too long", NULL);
         ps->tok[ps->ntok++][n] = '\0';
         }
      else if (strncmp(s, "...", 3) == 0) {
         strcpy(ps->tok[ps->ntok++], "...");
         s += 3;
         }
      else if (strchr("*[](),;={}", *s)) {
         ps->tok[ps->ntok][0] = *s++;
         ps->tok[ps->ntok++][1] = '\0';
         }
      else {
         char c[2];
         c[0] = *s;
         c[1] = '\0';
         return fail(ps, "unexpected character", c);
         }
      }
   return 1;
   }

#define Peek(ps) ((ps)->pos < (ps)->ntok ? (ps)->tok[(ps)->pos] : "")
#define Is(ps, s) (strcmp(Peek(ps), (s)) == 0)

static int iskeyword(char *s)
   {
   static char *kw[] = {"const", "volatile", "restrict", "signed",
      "unsigned", "short", "long", "int", "char", "float", "double", "void",
      "_Bool", "bool", "struct", "union", "enum", NULL};
   int i;
   for (i = 0; kw[i]; i++)
      if (strcmp(s, kw[i]) == 0)
         return 1;
   return 0;
   }

/*
 * Typedef names that stand for integer types.
 */
static struct {
   char *name;
   int size, isunsigned;
   } inttypes[] = {
   {"int8_t", 1, 0}, {"uint8_t", 1, 1},
   {"int16_t", 2, 0}, {"uint16_t", 2, 1},
   {"int32_t", 4, 0}, {"uint32_t", 4, 1},
   {"int64_t", 8, 0}, {"uint64_t", 8, 1},
   {"size_t", sizeof(size_t), 1}, {"ssize_t", sizeof(size_t), 0},
   {"ptrdiff_t", sizeof(ptrdiff_t), 0},
   {"intptr_t", sizeof(intptr_t), 0}, {"uintptr_t", sizeof(uintptr_t), 1},
   {"intmax_t", sizeof(intmax_t), 0}, {"uintmax_t", sizeof(uintmax_t), 1},
   {"time_t", sizeof(time_t), 0},
   {NULL, 0, 0}};

/*
 * ptype1 -- parse one type, with an optional name after it (copied to
 *  name when name is not NULL) and, for a parameter, an optional [n].
 *  For a parameter that points to a function, "T (*name)(...)" or
 *  "T name(...)", it parses up to the "(" of the function's parameters,
 *  leaves the function's result type T in *t and sets ps->fnptr.
 */
static int ptype1(struct pstate *ps, struct uffi_type *t, int isresult,
                  char *name)
   {
   int nconst = 0, nsigned = 0, nunsigned = 0, nshort = 0, nlong = 0;
   int nint = 0, nchar = 0, nfloat = 0, ndouble = 0, nvoid = 0, nbool = 0;
   int stars = 0, constbase = 0, isarray = 0, i;
   char tname[2 * TOKLEN + 2];  /* typedef, struct or union name */
   int isenum = 0, numeric = 0, size = 0, isunsigned = 0, isreal = 0;
   char *tk;

   memset(t, 0, sizeof(*t));
   tname[0] = '\0';
   if (name)
      name[0] = '\0';

   /*
    * Specifiers and qualifiers.
    */
   for (;;) {
      tk = Peek(ps);
      if (!strcmp(tk, "const")) nconst++;
      else if (!strcmp(tk, "volatile") || !strcmp(tk, "restrict")) ;
      else if (!strcmp(tk, "signed")) nsigned++;
      else if (!strcmp(tk, "unsigned")) nunsigned++;
      else if (!strcmp(tk, "short")) nshort++;
      else if (!strcmp(tk, "long")) nlong++;
      else if (!strcmp(tk, "int")) nint++;
      else if (!strcmp(tk, "char")) nchar++;
      else if (!strcmp(tk, "float")) nfloat++;
      else if (!strcmp(tk, "double")) ndouble++;
      else if (!strcmp(tk, "void")) nvoid++;
      else if (!strcmp(tk, "_Bool") || !strcmp(tk, "bool")) nbool++;
      else if (!strcmp(tk, "struct") || !strcmp(tk, "union") ||
               !strcmp(tk, "enum")) {
         if (tname[0] || isenum)
            return fail(ps, "two type names", tk);
         ps->pos++;
         if (!isalpha((unsigned char)*Peek(ps)) && *Peek(ps) != '_')
            return fail(ps, "name expected after", tk);
         if (!strcmp(tk, "enum"))
            isenum = 1;
         else
            snprintf(tname, sizeof(tname), "%s %s", tk, Peek(ps));
         }
      else if ((isalpha((unsigned char)*tk) || *tk == '_') && !iskeyword(tk)
               && !tname[0] && !isenum && !(nsigned + nunsigned + nshort +
                  nlong + nint + nchar + nfloat + ndouble + nvoid + nbool))
         strcpy(tname, tk);
      else
         break;
      ps->pos++;
      }
   constbase = nconst;

   /*
    * Pointers, then an optional name and [n].
    */
   while (Is(ps, "*") || Is(ps, "const") || Is(ps, "volatile") ||
          Is(ps, "restrict")) {
      if (Is(ps, "*"))
         stars++;
      ps->pos++;
      }
   if (Is(ps, "(") && ps->pos + 1 < ps->ntok &&
       !strcmp(ps->tok[ps->pos + 1], "*")) {
      /*
       * A pointer to a function: "(*name)" and then its parameters.
       */
      if (isresult)
         return fail(ps, "a function cannot return a pointer to a function",
                     NULL);
      ps->pos += 2;
      if (isalpha((unsigned char)*Peek(ps)) || *Peek(ps) == '_') {
         if (iskeyword(Peek(ps)))
            return fail(ps, "unexpected", Peek(ps));
         if (name)
            strcpy(name, Peek(ps));
         ps->pos++;
         }
      if (!Is(ps, ")"))
         return fail(ps, ") expected", *Peek(ps) ? Peek(ps) : NULL);
      ps->pos++;
      if (!Is(ps, "("))
         return fail(ps, "( expected", *Peek(ps) ? Peek(ps) : NULL);
      ps->fnptr = 1;
      }
   else if (isalpha((unsigned char)*Peek(ps)) || *Peek(ps) == '_') {
      if (iskeyword(Peek(ps)))
         return fail(ps, "unexpected", Peek(ps));
      if (name)
         strcpy(name, Peek(ps));
      ps->pos++;
      /* a parameter declared as a function is a pointer to one */
      if (!isresult && Is(ps, "("))
         ps->fnptr = 1;
      }
   if (!ps->fnptr && Is(ps, "[")) {
      if (isresult)
         return fail(ps, "a function cannot return an array", NULL);
      ps->pos++;
      if (isdigit((unsigned char)*Peek(ps)))
         ps->pos++;
      if (!Is(ps, "]"))
         return fail(ps, "] expected", NULL);
      ps->pos++;
      if (Is(ps, "["))
         return fail(ps, "arrays of arrays are not supported", NULL);
      isarray = 1;
      stars++;
      }

   /*
    * Work out the base type.
    */
   if (tname[0] || isenum) {
      if (nsigned + nunsigned + nshort + nlong + nint + nchar + nfloat +
          ndouble + nvoid + nbool)
         return fail(ps, "invalid type", tname[0] ? tname : "enum");
      if (isenum) {
         numeric = 1;
         size = sizeof(int);
         }
      else
         for (i = 0; inttypes[i].name; i++)
            if (!strcmp(tname, inttypes[i].name)) {
               numeric = 1;
               size = inttypes[i].size;
               isunsigned = inttypes[i].isunsigned;
               }
      }
   else if (nvoid) {
      if (nvoid > 1 || nsigned + nunsigned + nshort + nlong + nint + nchar +
          nfloat + ndouble + nbool)
         return fail(ps, "invalid type", "void");
      }
   else if (nfloat || ndouble) {
      if (nfloat + ndouble > 1 || nsigned + nunsigned + nshort + nint +
          nchar + nbool)
         return fail(ps, "invalid floating type", NULL);
      if (nlong)
         return fail(ps, "long double is not supported", NULL);
      numeric = isreal = 1;
      size = nfloat ? sizeof(float) : sizeof(double);
      }
   else if (nbool) {
      if (nbool > 1 || nsigned + nunsigned + nshort + nlong + nint + nchar)
         return fail(ps, "invalid type", "_Bool");
      numeric = isunsigned = 1;
      size = 1;
      }
   else if (nsigned + nunsigned + nshort + nlong + nint + nchar) {
      if (nsigned + nunsigned > 1 || nint > 1 || nchar > 1 || nshort > 1 ||
          nlong > 2 || (nchar && (nshort || nlong || nint)) ||
          (nshort && nlong))
         return fail(ps, "invalid integer type", NULL);
      numeric = 1;
      isunsigned = nunsigned;
      if (nchar) {
         size = 1;
         if (!nsigned && !nunsigned)
            isunsigned = ((char)-1 > 0);  /* plain char is unsigned on ARM */
         /*
          * char * is a string; signed char * and unsigned char * are
          * arrays of bytes.
          */
         if (stars == 1 && !isarray && !nsigned && !nunsigned) {
            t->kind = UF_STRING;
            t->size = sizeof(char *);
            return 1;
            }
         }
      else if (nshort)
         size = sizeof(short);
      else if (nlong == 2)
         size = sizeof(long long);
      else if (nlong == 1)
         size = sizeof(long);
      else
         size = sizeof(int);
      }
   else
      return fail(ps, "type expected", *Peek(ps) ? Peek(ps) : NULL);

   /*
    * Values, arrays and pointers.
    */
   if (stars == 0) {
      if (nvoid) {
         t->kind = UF_VOID;
         return 1;
         }
      if (!numeric) {
         if (!strncmp(tname, "struct ", 7)) {
            /*
             * Passed by value: its layout comes after the prototype.
             */
            t->kind = UF_STRUCT;
            t->tag = strdup(tname);
            if (!t->tag)
               return fail(ps, "out of memory", NULL);
            return 1;
            }
         if (strncmp(tname, "union ", 6))
            return fail(ps, "unknown type", tname);
         return fail(ps, "a union is passed by pointer", tname);
         }
      t->kind = numeric && isreal ? UF_REAL : UF_INT;
      t->size = size;
      t->isunsigned = isunsigned;
      t->isbool = nbool > 0;
      t->isreal = isreal;
      return 1;
      }
   if (stars == 1 && numeric) {
      if (isresult)
         return fail(ps, "a function cannot return an array", NULL);
      t->kind = UF_ARRAY;
      t->size = size;
      t->isunsigned = isunsigned;
      t->isbool = nbool > 0;
      t->isreal = isreal;
      t->isconst = constbase > 0;
      return 1;
      }

   /*
    * An external value, tagged with the pointer's type: void * is
    * "void", stack * is "stack", char ** is "char *".  Qualifiers are
    * not part of the tag.
    */
   {
   char tag[3 * TOKLEN];
   int n;
   if (tname[0])
      snprintf(tag, sizeof(tag), "%s", tname);
   else if (nvoid)
      strcpy(tag, "void");
   else {
      tag[0] = '\0';
      if (nunsigned) strcat(tag, "unsigned ");
      if (nsigned) strcat(tag, "signed ");
      if (nshort) strcat(tag, "short ");
      for (i = 0; i < nlong; i++) strcat(tag, "long ");
      if (nchar) strcat(tag, "char ");
      if (nint) strcat(tag, "int ");
      if (nfloat) strcat(tag, "float ");
      if (ndouble) strcat(tag, "double ");
      if (nbool) strcat(tag, "_Bool ");
      tag[strlen(tag) - 1] = '\0';
      }
   for (i = 1; i < stars; i++) {
      n = strlen(tag);
      if (n + 3 >= (int)sizeof(tag))
         return fail(ps, "type too long", NULL);
      strcat(tag, " *");
      }
   t->kind = UF_POINTER;
   t->size = sizeof(void *);
   t->isconst = constbase > 0;
   t->tag = strdup(tag);
   if (!t->tag)
      return fail(ps, "out of memory", NULL);
   }
   return 1;
   }

/*
 * ptype -- parse one type as ptype1 does.  A pointer to a function gets
 *  a prototype of its own, parsed here from its parameters.
 */
static int ptype(struct pstate *ps, struct uffi_type *t, int isresult,
                 char *name)
   {
   struct uffi_sig *cb;
   int k;

   ps->fnptr = 0;
   if (!ptype1(ps, t, isresult, name))
      return 0;
   if (!ps->fnptr)
      return 1;
   ps->fnptr = 0;
   if (!(cb = calloc(1, sizeof(struct uffi_sig)))) {
      free(t->tag);
      return fail(ps, "out of memory", NULL);
      }
   cb->ret = *t;
   memset(t, 0, sizeof(*t));
   t->kind = UF_FUNC;
   t->size = sizeof(void *);
   t->cb = cb;
   if (!(t->tag = strdup("void")))
      goto bad;
   if (!pparams(ps, cb, 1))
      goto bad;
   if (cb->ret.kind == UF_ARRAY) {
      fail(ps, "a function that C calls back cannot return an array", NULL);
      goto bad;
      }
   for (k = 0; k < cb->nargs; k++)
      if (cb->args[k].kind == UF_FUNC) {
         fail(ps, "a function that C calls back cannot take a function",
              NULL);
         goto bad;
         }
   return 1;

bad:
   uffi_free(cb);
   free(t->tag);
   memset(t, 0, sizeof(*t));
   return 0;
   }

/*
 * pnum -- a number token into *v.
 */
static int pnum(struct pstate *ps, long *v, char *what)
   {
   char *end;
   if (!isdigit((unsigned char)*Peek(ps)))
      return fail(ps, "number expected", what);
   *v = strtol(Peek(ps), &end, 10);
   if (*end || *v < 0 || *v > 0x7fffffff)
      return fail(ps, "invalid number", Peek(ps));
   ps->pos++;
   return 1;
   }

/*
 * pstruct -- parse the layout of a struct after the prototype:
 *
 *    struct tag [as recname] = size align { type name offset size, ... }
 *
 *  A field's type is a number type, char *, a pointer, or char name[]
 *  for a char array that holds a string.
 */
static int pstruct(struct pstate *ps, struct uffi_sig *sig)
   {
   struct uffi_struct *st, *s2;
   struct uffi_field *f;
   char name[TOKLEN], tag[TOKLEN + 8];
   long a;
   int n;

   if (!Is(ps, "struct"))
      return fail(ps, "struct expected after ;", *Peek(ps) ? Peek(ps) : NULL);
   ps->pos++;
   if (!isalpha((unsigned char)*Peek(ps)) && *Peek(ps) != '_')
      return fail(ps, "name expected after", "struct");
   snprintf(tag, sizeof(tag), "struct %s", Peek(ps));
   for (s2 = sig->structs; s2; s2 = s2->next)
      if (!strcmp(s2->tag, tag))
         return fail(ps, "layout given twice", tag);
   st = calloc(1, sizeof(struct uffi_struct));
   if (!st)
      return fail(ps, "out of memory", NULL);
   st->next = sig->structs;
   sig->structs = st;
   st->tag = strdup(tag);
   st->recname = strdup(Peek(ps));
   if (!st->tag || !st->recname)
      return fail(ps, "out of memory", NULL);
   ps->pos++;
   if (Is(ps, "as")) {
      ps->pos++;
      if (!isalpha((unsigned char)*Peek(ps)) && *Peek(ps) != '_')
         return fail(ps, "name expected after", "as");
      free(st->recname);
      if (!(st->recname = strdup(Peek(ps))))
         return fail(ps, "out of memory", NULL);
      ps->pos++;
      }
   if (!Is(ps, "="))
      return fail(ps, "= expected after", tag);
   ps->pos++;
   if (!pnum(ps, &st->size, tag) || !pnum(ps, &st->align, tag))
      return 0;
   if (st->size == 0 || st->align == 0 || (st->align & (st->align - 1)))
      return fail(ps, "invalid size or alignment", tag);
   if (!Is(ps, "{"))
      return fail(ps, "{ expected", tag);
   ps->pos++;
   for (n = 0; !Is(ps, "}"); ) {
      f = realloc(st->fields, (n + 1) * sizeof(struct uffi_field));
      if (!f)
         return fail(ps, "out of memory", NULL);
      st->fields = f;
      f = &st->fields[n];
      memset(f, 0, sizeof(*f));
      st->nfields = ++n;
      if (!ptype(ps, &f->type, 0, name))
         return 0;
      if (!name[0])
         return fail(ps, "field name expected in", tag);
      if (!(f->name = strdup(name)))
         return fail(ps, "out of memory", NULL);
      switch (f->type.kind) {
         case UF_INT: case UF_REAL: case UF_STRING: case UF_POINTER:
            break;
         case UF_ARRAY:
            /* only char name[], which holds a string */
            if (f->type.size == 1 && !f->type.isreal && !f->type.isbool &&
                !strcmp(ps->tok[ps->pos - 1], "]"))
               break;
            /* fall through */
         default:
            return fail(ps, "field type not supported", name);
         }
      if (!pnum(ps, &f->offset, name) || !pnum(ps, &f->size, name))
         return 0;
      a = f->type.kind == UF_ARRAY ? 1 : f->type.size;
      if ((f->type.kind == UF_ARRAY ? f->size < 1 : f->size != a) ||
          f->offset > st->size || f->size > st->size - f->offset)
         return fail(ps, "field does not fit", name);
      if (Is(ps, ","))
         ps->pos++;
      else if (!Is(ps, "}"))
         return fail(ps, ", or } expected after", name);
      }
   ps->pos++;
   return 1;
   }

/*
 * pparams -- parse "(" parameters ")" into sig: none, "void", or a list
 *  that may end with "...", which a function that C calls back cannot.
 */
static int pparams(struct pstate *ps, struct uffi_sig *sig, int iscallback)
   {
   if (!Is(ps, "("))
      return fail(ps, "( expected", *Peek(ps) ? Peek(ps) : NULL);
   ps->pos++;
   if (Is(ps, "void") && ps->pos + 1 < ps->ntok &&
       !strcmp(ps->tok[ps->pos + 1], ")"))
      ps->pos++;
   else if (!Is(ps, ")"))
      for (;;) {
         if (Is(ps, "...")) {
            if (iscallback)
               return fail(ps, "a function that C calls back cannot take ...",
                           NULL);
            if (sig->nargs == 0)
               return fail(ps, "a parameter must come before ...", NULL);
            sig->variadic = 1;
            ps->pos++;
            break;
            }
         if (sig->nargs >= UFFI_MAXARGS)
            return fail(ps, "too many parameters", NULL);
         if (!ptype(ps, &sig->args[sig->nargs], 0, NULL))
            return 0;
         if (sig->args[sig->nargs].kind == UF_VOID)
            return fail(ps, "void parameter", NULL);
         sig->nargs++;
         if (Is(ps, ","))
            ps->pos++;
         else
            break;
         }
   if (!Is(ps, ")"))
      return fail(ps, ") expected", *Peek(ps) ? Peek(ps) : NULL);
   ps->pos++;
   return 1;
   }

/*
 * resolve -- give a struct passed by value, or a pointer to a struct,
 *  its layout, and the types of a pointer to a function theirs.
 */
static int resolve(struct pstate *ps, struct uffi_sig *sig,
                   struct uffi_type *t)
   {
   struct uffi_struct *st;
   int i;

   if (t->kind == UF_FUNC) {
      /* the function's own types use the prototype's layouts */
      if (!resolve(ps, sig, &t->cb->ret))
         return 0;
      for (i = 0; i < t->cb->nargs; i++)
         if (!resolve(ps, sig, &t->cb->args[i]))
            return 0;
      return 1;
      }
   if ((t->kind != UF_STRUCT && t->kind != UF_POINTER) || !t->tag)
      return 1;
   for (st = sig->structs; st; st = st->next)
      if (!strcmp(st->tag, t->tag))
         break;
   if (t->kind == UF_STRUCT) {
      if (!st)
         return fail(ps, "a struct passed by value needs its layout", t->tag);
      t->size = 0;
      }
   else if (st)
      t->kind = UF_SPTR;
   t->st = st;
   return 1;
   }

/*
 * uffi_parse -- parse a prototype into a new uffi_sig, or return NULL
 *  with a message in errbuf.
 */
struct uffi_sig *uffi_parse(char *proto, char *errbuf, int errlen)
   {
   struct pstate *ps;
   struct uffi_sig *sig;
   char name[TOKLEN];

   if (errbuf && errlen > 0)
      errbuf[0] = '\0';
   ps = calloc(1, sizeof(struct pstate));
   sig = calloc(1, sizeof(struct uffi_sig));
   if (!ps || !sig) {
      free(ps);
      free(sig);
      if (errbuf && errlen > 0)
         snprintf(errbuf, errlen, "out of memory");
      return NULL;
      }
   ps->err = errbuf;
   ps->errlen = errlen;

   if (!tokenize(ps, proto))
      goto bad;
   if (!ptype(ps, &sig->ret, 1, name))
      goto bad;
   if (name[0])
      sig->name = strdup(name);
   if (!pparams(ps, sig, 0))
      goto bad;
   /*
    * The layouts of structs that it takes or returns.
    */
   while (Is(ps, ";")) {
      ps->pos++;
      if (ps->pos == ps->ntok)
         break;
      if (!pstruct(ps, sig))
         goto bad;
      }
   if (ps->pos != ps->ntok) {
      fail(ps, sig->structs ? "unexpected text after }" :
           "unexpected text after )", Peek(ps));
      goto bad;
      }
   {
   int i;
   if (!resolve(ps, sig, &sig->ret))
      goto bad;
   for (i = 0; i < sig->nargs; i++)
      if (!resolve(ps, sig, &sig->args[i]))
         goto bad;
   }
   free(ps);
   return sig;

bad:
   free(ps);
   uffi_free(sig);
   return NULL;
   }

/*
 * uffi_elemtype -- parse the C type of an array element, a number type
 *  such as "int16_t" or "unsigned char", into t.  Returns 0, with a
 *  message in errbuf, for anything else.
 */
int uffi_elemtype(char *type, struct uffi_type *t, char *errbuf, int errlen)
   {
   struct pstate *ps;
   char name[TOKLEN];
   int ok;

   memset(t, 0, sizeof(*t));
   if (errbuf && errlen > 0)
      errbuf[0] = '\0';
   ps = calloc(1, sizeof(struct pstate));
   if (!ps) {
      if (errbuf && errlen > 0)
         snprintf(errbuf, errlen, "out of memory");
      return 0;
      }
   ps->err = errbuf;
   ps->errlen = errlen;
   ok = tokenize(ps, type) && ptype(ps, t, 1, name);
   if (ok && (name[0] || ps->pos != ps->ntok))
      ok = fail(ps, "unexpected", name[0] ? name : Peek(ps));
   if (ok && t->kind != UF_INT && t->kind != UF_REAL)
      ok = fail(ps, "not a number type", type);
   free(ps);
   if (!ok) {
      free(t->tag);
      memset(t, 0, sizeof(*t));
      }
   return ok;
   }

/*
 * uffi_varargtype -- parse the C type that a program gives an argument
 *  after "...", such as "long" or "struct gpiod_chip *", into t.  The
 *  value is converted as that type, then uffi_promote() gives it the
 *  type that C passes.  Numbers, strings, arrays and pointers only.
 *  Returns 0, with a message in errbuf, otherwise.
 */
int uffi_varargtype(char *type, struct uffi_type *t, char *errbuf, int errlen)
   {
   struct pstate *ps;
   char name[TOKLEN];
   int ok;

   memset(t, 0, sizeof(*t));
   if (errbuf && errlen > 0)
      errbuf[0] = '\0';
   ps = calloc(1, sizeof(struct pstate));
   if (!ps) {
      if (errbuf && errlen > 0)
         snprintf(errbuf, errlen, "out of memory");
      return 0;
      }
   ps->err = errbuf;
   ps->errlen = errlen;
   ok = tokenize(ps, type) && ptype(ps, t, 0, name);
   if (ok && (name[0] || ps->pos != ps->ntok))
      ok = fail(ps, "unexpected", name[0] ? name : Peek(ps));
   if (ok && t->kind != UF_INT && t->kind != UF_REAL &&
       t->kind != UF_STRING && t->kind != UF_ARRAY && t->kind != UF_POINTER)
      ok = fail(ps, "not a type for an argument after ...", type);
   free(ps);
   if (!ok) {
      free(t->tag);
      uffi_free(t->cb);
      memset(t, 0, sizeof(*t));
      return 0;
      }
   return 1;
   }

/*
 * uffi_promote -- give a converted argument after "..." the type that C
 *  passes it as: a float becomes a double, and an integer narrower than
 *  int, _Bool included, an int.
 */
void uffi_promote(struct uffi_type *t)
   {
   if (t->kind == UF_REAL)
      t->size = sizeof(double);
   else if (t->kind == UF_INT && t->size < (int)sizeof(int)) {
      t->size = sizeof(int);
      t->isunsigned = 0;
      t->isbool = 0;
      }
   }

void uffi_free(struct uffi_sig *sig)
   {
   struct uffi_struct *st;
   int i;
   if (!sig)
      return;
   free(sig->name);
   free(sig->ret.tag);
   for (i = 0; i < sig->nargs; i++) {
      free(sig->args[i].tag);
      uffi_free(sig->args[i].cb);
      }
   while ((st = sig->structs) != NULL) {
      sig->structs = st->next;
      for (i = 0; i < st->nfields; i++) {
         free(st->fields[i].name);
         free(st->fields[i].type.tag);
         uffi_free(st->fields[i].type.cb);
         }
      free(st->fields);
      free(st->tag);
      free(st->recname);
#ifdef HAVE_LIBFFI
      if (st->ffitype) {
         free(((ffi_type *)st->ffitype)->elements);
         free(st->ffitype);
         }
#endif                                  /* HAVE_LIBFFI */
      free(st);
      }
   free(sig->cif);
   free(sig);
   }

#ifdef HAVE_LIBFFI

struct uffi_cif {
   ffi_cif cif;
   ffi_type *atypes[UFFI_MAXARGS];
   };

static ffi_type *ffitype(struct uffi_type *t)
   {
   switch (t->kind) {
      case UF_VOID:
         return &ffi_type_void;
      case UF_REAL:
         return t->size == sizeof(float) ? &ffi_type_float : &ffi_type_double;
      case UF_INT:
         switch (t->size) {
            case 1: return t->isunsigned ? &ffi_type_uint8 : &ffi_type_sint8;
            case 2: return t->isunsigned ? &ffi_type_uint16 : &ffi_type_sint16;
            case 4: return t->isunsigned ? &ffi_type_uint32 : &ffi_type_sint32;
            default: return t->isunsigned ? &ffi_type_uint64 : &ffi_type_sint64;
            }
      case UF_STRUCT:
         return (ffi_type *)t->st->ffitype;
      default:
         return &ffi_type_pointer;
      }
   }

static int fieldcmp(const void *a, const void *b)
   {
   long x = (*(struct uffi_field **)a)->offset;
   long y = (*(struct uffi_field **)b)->offset;
   return x < y ? -1 : x > y;
   }

/*
 * structtype -- the libffi type of a struct passed by value.  Its fields
 *  must be listed, all of them: libffi lays them out the C way, and the
 *  result must be the layout that the C compiler gave.  Returns NULL,
 *  with a message in errbuf, if it is not.
 */
static ffi_type *structtype(struct uffi_struct *st, char *errbuf, int errlen)
   {
   struct uffi_field **sorted;
   ffi_type *ft, **el, *e;
   ffi_cif cif;
   int i, j, n;
   size_t off;

   if (st->ffitype)
      return st->ffitype;
   for (n = i = 0; i < st->nfields; i++)
      n += st->fields[i].type.kind == UF_ARRAY ? st->fields[i].size : 1;
   ft = calloc(1, sizeof(ffi_type));
   el = calloc(n + 1, sizeof(ffi_type *));
   sorted = calloc(st->nfields + 1, sizeof(struct uffi_field *));
   if (!ft || !el || !sorted) {
      free(ft); free(el); free(sorted);
      snprintf(errbuf, errlen, "out of memory");
      return NULL;
      }
   for (i = 0; i < st->nfields; i++)
      sorted[i] = &st->fields[i];
   qsort(sorted, st->nfields, sizeof(sorted[0]), fieldcmp);
   for (n = i = 0; i < st->nfields; i++)
      if (sorted[i]->type.kind == UF_ARRAY)
         for (j = 0; j < sorted[i]->size; j++)
            el[n++] = &ffi_type_sint8;
      else
         el[n++] = ffitype(&sorted[i]->type);
   ft->type = FFI_TYPE_STRUCT;
   ft->elements = el;
   /*
    * libffi works out the size and alignment when it first sees the type.
    */
   if (ffi_prep_cif(&cif, FFI_DEFAULT_ABI, 0, ft, NULL) != FFI_OK)
      goto bad;
   off = 0;
   for (n = i = 0; i < st->nfields; i++) {
      e = el[n];
      off = (off + e->alignment - 1) / e->alignment * e->alignment;
      if (off != (size_t)sorted[i]->offset)
         goto bad;
      if (sorted[i]->type.kind == UF_ARRAY) {
         off += sorted[i]->size;
         n += sorted[i]->size;
         }
      else {
         off += e->size;
         n++;
         }
      }
   if (ft->size != (size_t)st->size || ft->alignment != st->align)
      goto bad;
   free(sorted);
   st->ffitype = ft;
   return ft;

bad:
   free(sorted);
   free(el);
   free(ft);
   snprintf(errbuf, errlen,
            "a struct passed by value must list all its fields: %s", st->tag);
   return NULL;
   }

/*
 * uffi_prep -- build the libffi call data.  Returns 0 on success, or -1
 *  with a message in errbuf.
 */
int uffi_prep(struct uffi_sig *sig, char *errbuf, int errlen)
   {
   struct uffi_cif *c;
   int i;

   if (errbuf && errlen > 0)
      errbuf[0] = '\0';
   for (i = -1; i < sig->nargs; i++) {
      struct uffi_type *t = i < 0 ? &sig->ret : &sig->args[i];
      if (t->kind == UF_STRUCT && !structtype(t->st, errbuf, errlen))
         return -1;
      if (t->kind == UF_FUNC && !t->cb->cif &&
          uffi_prep(t->cb, errbuf, errlen) != 0)
         return -1;
      }
   c = calloc(1, sizeof(struct uffi_cif));
   if (!c)
      return -1;
   for (i = 0; i < sig->nargs; i++)
      c->atypes[i] = ffitype(&sig->args[i]);
   if ((sig->variadic ?
        ffi_prep_cif_var(&c->cif, FFI_DEFAULT_ABI, sig->nargs, sig->nargs,
                         ffitype(&sig->ret), c->atypes) :
        ffi_prep_cif(&c->cif, FFI_DEFAULT_ABI, sig->nargs,
                     ffitype(&sig->ret), c->atypes)) != FFI_OK) {
      free(c);
      return -1;
      }
   sig->cif = c;
   return 0;
   }

/*
 * Storage for one argument or result in its C width.  libffi wants
 * room for an ffi_arg for an integer result narrower than that.
 */
union cval {
   int8_t i8; uint8_t u8; int16_t i16; uint16_t u16;
   int32_t i32; uint32_t u32; int64_t i64; uint64_t u64;
   float f; double d; void *p; ffi_arg a; ffi_sarg sa;
   };

static void tocval(struct uffi_type *t, union uffi_value *v, union cval *c)
   {
   switch (t->kind) {
      case UF_REAL:
         if (t->size == sizeof(float))
            c->f = (float)v->r;
         else
            c->d = v->r;
         break;
      case UF_INT:
         switch (t->size) {
            case 1: if (t->isunsigned) c->u8 = v->u; else c->i8 = v->i; break;
            case 2: if (t->isunsigned) c->u16 = v->u; else c->i16 = v->i; break;
            case 4: if (t->isunsigned) c->u32 = v->u; else c->i32 = v->i; break;
            default: if (t->isunsigned) c->u64 = v->u; else c->i64 = v->i;
            }
         break;
      default:
         c->p = v->p;
      }
   }

/*
 * uffi_call -- call the function with nargs arguments of the given
 *  types: the parameters', then, for a function with "...", those of the
 *  arguments after them.  errno is 0 going in, so *errp is what the
 *  function set, or 0.  Returns -1 if libffi cannot make the call, 0
 *  otherwise.
 */
int uffi_call(struct uffi_sig *sig, int nargs, struct uffi_type *types,
              union uffi_value *result, union uffi_value *args, int *errp)
   {
   union cval cv[UFFI_MAXARGS], rv;
   void *av[UFFI_MAXARGS], *rp = &rv;
   ffi_type *at[UFFI_MAXARGS];
   ffi_cif vcif, *cif = &((struct uffi_cif *)sig->cif)->cif;
   struct uffi_type *t = &sig->ret;
   int i;

   /*
    * A struct result goes where result->p points, a struct argument is
    * read from where its p points.
    */
   if (t->kind == UF_STRUCT)
      rp = result->p;
   else
      memset(result, 0, sizeof(*result));
   for (i = 0; i < nargs; i++)
      if (types[i].kind == UF_STRUCT)
         av[i] = args[i].p;
      else {
         tocval(&types[i], &args[i], &cv[i]);
         av[i] = &cv[i];
         }
   if (sig->variadic && nargs > sig->nargs) {
      /*
       * The arguments after the parameters were promoted by their
       * values (int, long long, double or a pointer), as C expects.
       */
      for (i = 0; i < nargs; i++)
         at[i] = ffitype(&types[i]);
      if (ffi_prep_cif_var(&vcif, FFI_DEFAULT_ABI, sig->nargs, nargs,
                           ffitype(t), at) != FFI_OK)
         return -1;
      cif = &vcif;
      }
   memset(&rv, 0, sizeof(rv));
   errno = 0;
   ffi_call(cif, (void (*)(void))sig->fn, rp, av);
   *errp = errno;

   switch (t->kind) {
      case UF_VOID:
      case UF_STRUCT:
         break;
      case UF_REAL:
         result->r = t->size == sizeof(float) ? rv.f : rv.d;
         break;
      case UF_INT:
         /*
          * libffi widens an integer result no wider than ffi_arg to an
          * ffi_arg, so read it back at that width: on 32-bit systems
          * that includes a 4-byte int or long.
          */
         if (t->size < 8) {
            if (t->isunsigned)
               result->u = (ffi_arg)rv.a;
            else
               result->i = (ffi_sarg)rv.sa;
            /* narrow again: the callee may leave the high bits unset */
            switch (t->size) {
               case 1:
                  if (t->isunsigned)
                     result->u = (uint8_t)result->u;
                  else
                     result->i = (int8_t)result->i;
                  break;
               case 2:
                  if (t->isunsigned)
                     result->u = (uint16_t)result->u;
                  else
                     result->i = (int16_t)result->i;
                  break;
               case 4:
                  if (t->isunsigned)
                     result->u = (uint32_t)result->u;
                  else
                     result->i = (int32_t)result->i;
                  break;
               }
            }
         else if (t->isunsigned)
            result->u = rv.u64;
         else
            result->i = rv.i64;
         if (t->isbool)
            result->u = (result->u != 0);
         break;
      default:
         result->p = rv.p;
      }
   return 0;
   }

/*
 * Closures: C function pointers that call back into Unicon.
 */
struct uffi_closure {
   ffi_closure *cl;
   struct uffi_sig *cb;
   uffi_handler handler;
   void *data;
   };

/*
 * fromc -- the C value of type t at p, widened as for a result.
 */
static void fromc(struct uffi_type *t, void *p, union uffi_value *v)
   {
   memset(v, 0, sizeof(*v));
   switch (t->kind) {
      case UF_REAL:
         v->r = t->size == sizeof(float) ? *(float *)p : *(double *)p;
         break;
      case UF_INT:
         switch (t->size) {
            case 1:
               if (t->isunsigned)
                  v->u = *(uint8_t *)p;
               else
                  v->i = *(int8_t *)p;
               break;
            case 2:
               if (t->isunsigned)
                  v->u = *(uint16_t *)p;
               else
                  v->i = *(int16_t *)p;
               break;
            case 4:
               if (t->isunsigned)
                  v->u = *(uint32_t *)p;
               else
                  v->i = *(int32_t *)p;
               break;
            default:
               if (t->isunsigned)
                  v->u = *(uint64_t *)p;
               else
                  v->i = *(int64_t *)p;
            }
         if (t->isbool)
            v->u = (v->u & 0xff) != 0;
         break;
      case UF_STRUCT:
         v->p = p;                      /* the struct itself */
         break;
      default:
         v->p = *(void **)p;
      }
   }

static void closure_entry(ffi_cif *cif, void *ret, void **args, void *user)
   {
   struct uffi_closure *c = user;
   struct uffi_sig *cb = c->cb;
   struct uffi_type *t = &cb->ret;
   union uffi_value av[UFFI_MAXARGS], rv;
   int i, saved = errno;

   for (i = 0; i < cb->nargs; i++)
      fromc(&cb->args[i], args[i], &av[i]);
   memset(&rv, 0, sizeof(rv));
   if (t->kind == UF_STRUCT) {
      memset(ret, 0, t->st->size);
      rv.p = ret;
      }
   if (c->handler(c->data, cb, &rv, av) != 0) {
      if (t->kind == UF_STRUCT)
         memset(ret, 0, t->st->size);
      memset(&rv, 0, sizeof(rv));
      }
   switch (t->kind) {
      case UF_VOID:
      case UF_STRUCT:
         break;
      case UF_REAL:
         if (t->size == sizeof(float))
            *(float *)ret = (float)rv.r;
         else
            *(double *)ret = rv.r;
         break;
      case UF_INT:
         /*
          * libffi wants an integer result no wider than ffi_arg widened
          * to an ffi_arg (on 32-bit systems, a 4-byte int or long too).
          */
         if (t->size < 8) {
            if (t->isunsigned)
               *(ffi_arg *)ret = (ffi_arg)rv.u;
            else
               *(ffi_sarg *)ret = (ffi_sarg)rv.i;
            }
         else if (t->isunsigned)
            *(uint64_t *)ret = rv.u;
         else
            *(int64_t *)ret = rv.i;
         break;
      default:
         *(void **)ret = rv.p;
      }
   errno = saved;
   }

#ifdef Concurrent
/*
 * libffi sets up its closure allocator on first use and checks that
 * it did so without a lock, so the first allocation is made once,
 * under pthread_once, before any thread makes its own.
 */
static pthread_once_t closure_once = PTHREAD_ONCE_INIT;

static void closure_init(void)
   {
   void *fn;
   ffi_closure *cl = ffi_closure_alloc(sizeof(ffi_closure), &fn);
   if (cl)
      ffi_closure_free(cl);
   }
#endif                                  /* Concurrent */

/*
 * uffi_closure -- a closure for prototype cb, whose C function pointer
 *  goes in *fnp.  Returns NULL if libffi cannot make one.
 */
void *uffi_closure(struct uffi_sig *cb, uffi_handler handler, void *data,
                   void **fnp)
   {
   struct uffi_closure *c;

   *fnp = NULL;
#ifdef Concurrent
   pthread_once(&closure_once, closure_init);
#endif                                  /* Concurrent */
   if (!cb->cif || !(c = calloc(1, sizeof(struct uffi_closure))))
      return NULL;
   c->cb = cb;
   c->handler = handler;
   c->data = data;
   c->cl = ffi_closure_alloc(sizeof(ffi_closure), fnp);
   if (!c->cl || ffi_prep_closure_loc(c->cl,
                                      &((struct uffi_cif *)cb->cif)->cif,
                                      closure_entry, c, *fnp) != FFI_OK) {
      if (c->cl)
         ffi_closure_free(c->cl);
      free(c);
      *fnp = NULL;
      return NULL;
      }
   return c;
   }

void uffi_closure_free(void *closure)
   {
   struct uffi_closure *c = closure;
   if (!c)
      return;
   ffi_closure_free(c->cl);
   free(c);
   }

#else                                   /* HAVE_LIBFFI */

int uffi_prep(struct uffi_sig *sig, char *errbuf, int errlen)
   {
   if (errbuf && errlen > 0)
      errbuf[0] = '\0';
   return -1;
   }

int uffi_call(struct uffi_sig *sig, int nargs, struct uffi_type *types,
              union uffi_value *result, union uffi_value *args, int *errp)
   {
   memset(result, 0, sizeof(*result));
   *errp = 0;
   return -1;
   }

void *uffi_closure(struct uffi_sig *cb, uffi_handler handler, void *data,
                   void **fnp)
   {
   *fnp = NULL;
   return NULL;
   }

void uffi_closure_free(void *closure)
   {
   }

#endif                                  /* HAVE_LIBFFI */

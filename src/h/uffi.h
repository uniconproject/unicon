/*
 * uffi.h -- C prototypes for loadfunc(lib, name, prototype).
 *
 *  src/common/uffi.c parses a C prototype into a uffi_sig and makes
 *  the call through libffi.  The runtime (fload.r) converts Unicon
 *  values to and from the C values that a uffi_sig describes, and
 *  never sees a libffi type, so this header is plain C.
 */

#ifndef UFFI_H
#define UFFI_H 1

#define UFFI_MAXARGS 32

/*
 * Kinds of C type.
 */
#define UF_VOID    0    /* void (results only) */
#define UF_INT     1    /* integer types, _Bool included */
#define UF_REAL    2    /* float, double */
#define UF_STRING  3    /* char *: a NUL-terminated string */
#define UF_ARRAY   4    /* T[] or T * for a numeric T: an array of T */
#define UF_POINTER 5    /* any other pointer: an external value */
#define UF_STRUCT  6    /* a struct with a layout, passed by value */
#define UF_SPTR    7    /* a pointer to a struct with a layout: a record */
#define UF_FUNC    8    /* a pointer to a function: a Unicon procedure */

struct uffi_struct;
struct uffi_sig;

struct uffi_type {
   char kind;           /* UF_* */
   char size;           /* bytes of the value, or of an array element */
   char isunsigned;     /* UF_INT, or an integer array element */
   char isreal;         /* array of float or double */
   char isconst;        /* const array: not copied back */
   char isbool;         /* _Bool: 0 or 1 */
   char *tag;           /* UF_POINTER: the type name, "void" for void * */
   struct uffi_struct *st;  /* UF_STRUCT, UF_SPTR: the layout */
   struct uffi_sig *cb;     /* UF_FUNC: the function's own prototype */
   };

/*
 * The layout of a C struct, from a clause after the prototype such as
 *  "struct point = 16 8 {double x 0 8, double y 8 8}": its size and
 *  alignment, then each field's type, name, offset and size.  A record
 *  named for the struct (or for the name after "as") holds the fields
 *  in Unicon.  A char array field, "char name[] 8 32", holds a string.
 */
struct uffi_field {
   char *name;
   long offset, size;
   struct uffi_type type;       /* UF_INT, UF_REAL, UF_STRING, UF_POINTER,
                                   or UF_ARRAY of char */
   };

struct uffi_struct {
   char *tag;                   /* "struct point" */
   char *recname;               /* "point" */
   long size, align;
   int nfields;
   struct uffi_field *fields;
   void *ffitype;               /* libffi type, for UF_STRUCT */
   void *recdesc;               /* the runtime's record constructor */
   struct uffi_struct *next;
   };

struct uffi_sig {
   void *fn;                            /* the C function */
   char *name;                          /* its name, for messages */
   void *cif;                           /* libffi call data */
   struct uffi_type ret;                /* result type */
   int nargs;                           /* number of parameters */
   int variadic;                        /* ... after the parameters */
   struct uffi_type args[UFFI_MAXARGS]; /* parameter types */
   struct uffi_struct *structs;         /* layouts after the prototype */
   };

/*
 * The external value that holds a C pointer: exdata[0] is UFFI_MAGIC,
 * exdata[1] the pointer and exdata[2] the type name.
 */
#define UFFI_MAGIC 0x46464970L      /* "pIFF" */
#define UFFI_EXWORDS 3

/*
 * A C value on its way to or from a call.  Integers are widened to 64
 * bits (u for unsigned types, i otherwise), float to double.
 */
union uffi_value {
   long long i;
   unsigned long long u;
   double r;
   void *p;
   };

struct uffi_sig *uffi_parse(char *proto, char *errbuf, int errlen);
int uffi_prep(struct uffi_sig *sig, char *errbuf, int errlen);
int uffi_call(struct uffi_sig *sig, int nargs, struct uffi_type *types,
              union uffi_value *result, union uffi_value *args, int *errp);
int uffi_varargtype(char *type, struct uffi_type *t, char *errbuf,
                    int errlen);
void uffi_promote(struct uffi_type *t);
void uffi_free(struct uffi_sig *sig);

/*
 * A closure: a C function pointer that calls handler(data, cb, &result,
 *  args) with the arguments of a call through it, converted as for a
 *  result.  The handler sets *result as for an argument (a struct
 *  result is written where result->p points) and returns 0, or nonzero
 *  for a result of zeros.  errno is kept across the handler.
 */
typedef int (*uffi_handler)(void *data, struct uffi_sig *cb,
                            union uffi_value *result, union uffi_value *args);
void *uffi_closure(struct uffi_sig *cb, uffi_handler handler, void *data,
                   void **fnp);
void uffi_closure_free(void *closure);
int uffi_elemtype(char *type, struct uffi_type *t, char *errbuf,
                  int errlen);

#endif                                  /* UFFI_H */

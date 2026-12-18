/*
 * unicon.h -- C interface to libunicon, the Unicon run-time system as a
 *  shared library.
 *
 * A host program starts the runtime with unicon_init(), loads a Unicon
 * program (icode made by unicon or icont) with unicon_load(), looks up
 * its procedures with unicon_proc(), and calls them with unicon_call().
 * Unicon values reach the host as handles (unicon_value).  A handle
 * keeps its value alive across garbage collections until the host gives
 * it back with unicon_release().
 *
 * Any thread of the host may call the runtime.  A NULL unicon_value
 * stands for &null wherever a value is expected.
 */

#ifndef UNICON_H
#define UNICON_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32) && !defined(UNICON_STATIC)
#ifdef UNICON_BUILDING_LIBRARY
#define UNICON_API __declspec(dllexport)
#else
#define UNICON_API __declspec(dllimport)
#endif
#else
#define UNICON_API
#endif

/*
 * Results of unicon_call() and of unicon_status().
 */
#define UNICON_OK     0         /* the procedure produced a result */
#define UNICON_FAIL   1         /* the procedure failed */
#define UNICON_ERROR  2         /* a run-time error ended the call */
#define UNICON_EXIT   3         /* the program called exit() or stop() */

typedef struct unicon_handle *unicon_value;
typedef struct unicon_progstate *unicon_program;

/*
 * Options for unicon_init().  Zero (or a NULL pointer) gives the defaults.
 */
typedef struct unicon_options {
   int quiet;           /* do not print run-time errors and tracebacks */
   int signals;         /* install the runtime's SIGSEGV and SIGFPE handlers */
   const char *progname;  /* &progname; default "unicon" */
   } unicon_options;

UNICON_API int unicon_init(const unicon_options *opts);
UNICON_API void unicon_close(void);

UNICON_API unicon_program unicon_load(const char *path);
UNICON_API unicon_program unicon_load_memory(const void *icode, size_t size);

/*
 * unicon_proc() finds a procedure of the program, a built-in function
 * or an operator by name, and unicon_global() the value of any global
 * variable; both return NULL when there is none.  A procedure is found
 * only if the program keeps it: declare it invocable or use it.
 * unicon_call() calls an operator with as many operands as it is given
 * arguments, so unicon_proc(p, "-") serves both -x and x - y.  A call's
 * result is a new handle, or NULL when the call fails or ends in an
 * error or exit; result may be NULL when the caller has no use for it.
 */
UNICON_API unicon_value unicon_proc(unicon_program prog, const char *name);
UNICON_API unicon_value unicon_global(unicon_program prog, const char *name);

UNICON_API int unicon_call(unicon_value proc, const unicon_value *args,
                           int nargs, unicon_value *result);

/*
 * Making values.  Each returns NULL, and unicon_status() is
 * UNICON_ERROR, when there is no memory; passed on, that NULL would be
 * &null, so check it.  A string is the bytes given.  Where the runtime has
 * Unicode strings, calling its function unicode() on one gives the same
 * bytes as text, whose characters unicon_size() and unicon_index() count.
 */
UNICON_API unicon_value unicon_null(void);
UNICON_API unicon_value unicon_int(long long i);
UNICON_API unicon_value unicon_real(double r);
UNICON_API unicon_value unicon_string(const char *s);
UNICON_API unicon_value unicon_stringn(const char *s, size_t len);
UNICON_API unicon_value unicon_list(const unicon_value *items, int n);
UNICON_API unicon_value unicon_copy(unicon_value v);

/*
 * Reading values.  unicon_getint() and unicon_getreal() convert as
 * Unicon does ("12" is 12) and return 0 when the value does not
 * convert.  The text from unicon_getstring(), unicon_type() and
 * unicon_image() belongs to the handle and stays valid until the handle
 * is released; its length is in bytes.  unicon_size() is *v, or -1 when
 * v has no size.  unicon_subscript() is v[key] and unicon_index() is
 * v[i]; both return a new handle, or NULL when the subscript fails or
 * is an error.
 */
UNICON_API const char *unicon_type(unicon_value v);
UNICON_API int unicon_isnull(unicon_value v);
UNICON_API int unicon_getint(unicon_value v, long long *i);
UNICON_API int unicon_getreal(unicon_value v, double *r);
UNICON_API const char *unicon_getstring(unicon_value v, size_t *len);
UNICON_API const char *unicon_image(unicon_value v);
UNICON_API long long unicon_size(unicon_value v);
UNICON_API unicon_value unicon_index(unicon_value v, long long i);
UNICON_API unicon_value unicon_subscript(unicon_value v, unicon_value key);

UNICON_API void unicon_release(unicon_value v);

/*
 * The outcome of this thread's last call.  unicon_call(), unicon_load()
 * and unicon_load_memory() always set it; the other functions set it
 * only when they do not succeed, so the outcome of a call can be read
 * after its result has been examined.  After
 * UNICON_ERROR, the error number, text and offending value describe the
 * error; unicon_errorvalue() returns a new handle, or NULL when the
 * error has no offending value.  After UNICON_EXIT, unicon_exitstatus()
 * is the status given to exit() or stop().  unicon_errortext() also
 * describes a failed unicon_load().
 */
UNICON_API int unicon_status(void);
UNICON_API int unicon_errornumber(void);
UNICON_API const char *unicon_errortext(void);
UNICON_API unicon_value unicon_errorvalue(void);
UNICON_API int unicon_exitstatus(void);

#ifdef __cplusplus
}
#endif

#endif                                  /* UNICON_H */

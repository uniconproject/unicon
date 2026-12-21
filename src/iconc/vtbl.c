
#include "../h/gsupport.h"
#include "../h/lexdef.h"
#include "ctrans.h"
#include "cglobals.h"
#include "csym.h"
#include "ccode.h"
#include "ctree.h"
#include "ctoken.h"
#include "cproto.h"
#include "vtbl.h"

struct vtbl {
   struct gentry * g;
   struct vtbl * next;
   };

/*
 * The vtbls are kept in a hash table on their names. A program has one
 *  for each class, and one is looked up for every field reference.
 */
#define VtblHSize 1024
static struct vtbl * vtbl_hash[VtblHSize];

/*
 * name_hash - go on hashing a name with its next n characters.
 */
static
unsigned int
name_hash(unsigned int h, char * s, int n)
{
   while (n-- > 0)
      h = h * 31 + (unsigned char)*s++;
   return h;
}

/*
 * Set once adjust_class_recs() has dropped the methods from instance
 *  records.
 */
int vtbl_recs_adjusted = 0;

extern
int
vtbl_add(char * name)
{
   unsigned int h;
   struct vtbl * vtbl;
   struct gentry * gentry;

   if ((gentry = glookup(name)) == NULL)
      return -1;
   vtbl = alloc(sizeof(struct vtbl));
   vtbl->g = gentry;
   h = name_hash(0, gentry->name, (int)strlen(gentry->name)) % VtblHSize;
   vtbl->next = vtbl_hash[h];
   vtbl_hash[h] = vtbl;
   return 0;
}

extern
struct vtbl *
vtbl_get(struct gentry * gentry)
{
   char * p;
   char * name;
   int len;
   unsigned int h;
   struct vtbl * vtbl;

   name = gentry->name;
   if (strstr(name, "__oprec")) {
      h = name_hash(0, name, (int)strlen(name)) % VtblHSize;
      for (vtbl = vtbl_hash[h]; vtbl; vtbl = vtbl->next) {
         if (strcmp(name, vtbl->g->name) == 0)
            break;
         }
      return vtbl;
      }

   /*
    * The vtbl of a class is named for the class: the part of this name
    *  before "__methods" or "__state", followed by "__oprec".
    */
   if ((p = strstr(name, "__methods")) == NULL &&
      (p = strstr(name, "__state")) == NULL)
      return NULL;
   len = p - name;
   h = name_hash(name_hash(0, name, len), "__oprec", 7) % VtblHSize;
   for (vtbl = vtbl_hash[h]; vtbl; vtbl = vtbl->next) {
      if (strncmp(vtbl->g->name, name, len) == 0 &&
         strcmp(vtbl->g->name + len, "__oprec") == 0)
         break;
      }
   return vtbl;
}

extern
int
vtbl_index_get(struct vtbl * vtbl)
{
   return (vtbl->g) ? vtbl->g->index : -1;
}

extern
int
vtbl_method_lkup(struct vtbl * vtbl, char * method)
{
   char * p;
   struct fentry * f;
   struct par_rec * rp;
   struct par_rec * meth, * state;

   if (vtbl == NULL)
      return -1;
   if ((p = strstr(vtbl->g->name, "__oprec")) == NULL)
      return -1;
   if ((f = flookup(method)) == NULL)
      return -1;
   meth = state = NULL;
   for (rp=f->rlist; rp; rp=rp->next) {
      if (strncmp(rp->rec->name, vtbl->g->name, p - vtbl->g->name) != 0)
         continue;
      if (strcmp(rp->rec->name + (p - vtbl->g->name), "__methods") == 0)
         meth = rp;
      else if (strcmp(rp->rec->name + (p - vtbl->g->name), "__state") == 0)
         state = rp;
      }
   if (meth == NULL)
      return -1;

   /*
    * A field of the same name hides the method; the method's own slot
    *  in the instance record has another name.  The instance record
    *  holds its fields first, then the methods, until
    *  adjust_class_recs() drops the methods.
    */
   if (state != NULL && state->offset < state->rec->nfields -
         (vtbl_recs_adjusted ? 0 : meth->rec->nfields))
      return -1;
   return meth->offset;
}

extern
char *
vtbl_name(struct vtbl * vtbl)
{
   return (vtbl && vtbl->g) ? vtbl->g->name : "vtbl_name: invalid arg.";
}

extern
int
vtbl_name_check(char * name)
{
   /*
    * The name of a vtbl is [a-zA-Z][a-ZA-Z0-9_]*__oprec
    */
   int len;

   if ((len = strlen(name)) < 8)
      return 0;
   return (strcmp("__oprec", (char *)(name + len - 7)) == 0);
}


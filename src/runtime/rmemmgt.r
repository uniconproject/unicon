/*
 * File: rmemmgt.r
 *  Contents: block description arrays, memory initialization,
 *   garbage collection, dump routines
 */

/*
 * Prototypes
 */
static void postqual            (dptr dp);
static void markblock   (dptr dp);
static void markcaches  (struct threadstate *curtstate);
static void markblock1  (dptr dp);
static void markptr             (union block **ptr);
static void markptr1            (union block **ptr);
#if defined(Graphics) && defined(Graphics3D)
static void mark3dattrs (struct u3d_attrs *a);
#endif
static void markcoexpr          (struct b_coexpr *cp);
static int  markother           (struct region *rp, char *block);
static int  markdefer           (int kind, void *p);
static void markdeferred        (void);
static void sweep               (struct b_coexpr *ce);
static void reclaim             (void);
static void cofree              (void);
#ifdef Concurrent
void tlschain_reap(void);
#endif                                  /* Concurrent */
static void scollect            (word extra);
static int  qlcmp               (dptr  *q1,dptr  *q2);
static int  lowbit              (uword w);
static void adjust              (struct region *br);
static void compact             (struct region *br);
static void mvc         (uword n, char *src, char *dest);

#ifdef MultiProgram
static void markprogram (struct progstate *pstate);
static struct progstate *findprogram (char *p);
static void keepprogram (char *p);
static void endprogram (struct progstate *pstate);
#else                                   /* MultiProgram */
#define keepprogram(p)
#endif                                  /* MultiProgram */
#ifdef Concurrent
static void markthreads();
#endif                                  /* Concurrent */
#ifdef UniconLibrary
static void markhandle(dptr dp);
#endif                                  /* UniconLibrary */
#if COMPILER
static void sweep_pfps(struct p_frame *fp);
#else
static void sweep_stk   (struct b_coexpr *ce);
#endif                                  /* COMPILER */

#ifdef VerifyHeap
static void vrfyCrash(const char *fmt, ...);
static void vrfyCheckPhase(int expected);
static void vrfySetPhase(int expected, int new);
static void vrfyStart();
static void vrfyEnd();
static void vrfyRegion(int expected);
#ifdef Arrays
static void vrfy_Intarray(struct b_intarray *b);
static void vrfy_Realarray(struct b_realarray *b);
#endif                                  /* Arrays */
static void vrfy_File(struct b_file *b);
static void vrfy_Cons(struct b_cons *b);
static void vrfy_Record(struct b_record *b);
static void vrfy_List(struct b_list *b);
static void vrfy_Lelem(struct b_lelem *b);
static void vrfy_Set(struct b_set *b);
static void vrfy_Tvtbl(struct b_tvtbl *b);
static void vrfy_Table(struct b_table *b);
static void vrfy_Selem(struct b_selem *b);
static void vrfy_Telem(struct b_telem *b);
static void vrfy_Slots(struct b_slots *b);

static void vrfyGcLayoutTables(void);
#endif                  /* VerifyHeap */

/*
 * Variables
 */

#ifndef MultiProgram
word coll_stat = 0;             /* collections in static region */
word coll_str = 0;              /* collections in string region */
word coll_blk = 0;              /* collections in block region */
word coll_tot = 0;              /* total collections */
#endif                          /* MultiProgram */
static word swept;              /* bytes of stacks gone through by a collection */
#ifdef Concurrent
static AtomicWord gcthreads = 1;        /* threads at the last collection */
#endif                                  /* Concurrent */
static AtomicWord livebytes = 0; /* in all regions after the last collection */
word alcnum = 0;                /* co-expressions allocated since g.c. */
#if (NT || defined(MacOS)) && defined(NativeCoswitch)
struct b_coexpr *stkspare = NULL;       /* stacks freed by the last g.c. */
#endif                                  /* (NT || MacOS) && NativeCoswitch */
word alcmax = AlcMax;           /* co-expressions allowed before a g.c. */
#ifdef Concurrent
unsigned long long coexp_avail = 0;  /* available memory, read since last g.c. */
#endif                          /* Concurrent */

dptr *quallist;                 /* string qualifier list */
dptr *qualfree;                 /* qualifier list free pointer */
dptr *equallist;                /* end of qualifier list */

int qualfail;                   /* flag: qualifier list overflow */

/*
 * A garbage-collection-specific macro. Should it move to rmacros.h anyhow?
 */
#define PostDescrip(d) \
   if (Qual(d)) \
      postqual(&(d)); \
   else if (Pointer(d))\
      markblock(&(d));

/*
 * Set the bit of a live block, in the map of the block region under
 *  collection.
 */
#define LiveBits (WordSize * WordBits)  /* bytes of blocks to a map word */
#begdef SetLive(block)
   {
   uword at_ = (uword)DiffPtrs(block, curblock->base) / WordSize;
   curblock->live[at_ / WordBits] |= (uword)1 << (at_ % WordBits);
   }
#enddef                                 /* SetLive */

/*
 * Allocated block size table (sizes given in bytes).  A size of -1 is used
 *  for types that have no blocks; a size of 0 indicates that the
 *  second word of the block contains the size; a value greater than
 *  0 is used for types with constant sized blocks.
 */

int bsizes[] = {
    -1,                       /* T_Null (0), not block */
    -1,                       /* T_Integer (1), not block */
     0,                       /* T_Lrgint (2), large integer */
#ifdef DescriptorDouble
    -1,
#else                                   /* DescriptorDouble */
     sizeof(struct b_real),   /* T_Real (3), real number */
#endif                                  /* DescriptorDouble */
#ifdef UniconUnicode
     0,                       /* T_Cset (4), cset (variable size) */
#else                                   /* UniconUnicode */
     sizeof(struct b_cset),   /* T_Cset (4), cset */
#endif                                  /* UniconUnicode */
     sizeof(struct b_file),   /* T_File (5), file block */
     0,                       /* T_Proc (6), procedure block */
     0,                       /* T_Record (7), record block */
     sizeof(struct b_list),   /* T_List (8), list header block */
     0,                       /* T_Lelem (9), list element block */
     sizeof(struct b_set),    /* T_Set (10), set header block */
     sizeof(struct b_selem),  /* T_Selem (11), set element block */
     sizeof(struct b_table),  /* T_Table (12), table header block */
     sizeof(struct b_telem),  /* T_Telem (13), table element block */
     sizeof(struct b_tvtbl),  /* T_Tvtbl (14), table element trapped variable */
     0,                       /* T_Slots (15), set/table hash block */
     sizeof(struct b_tvsubs), /* T_Tvsubs (16), substring trapped variable */
     0,                       /* T_Refresh (17), refresh block */
    -1,                       /* T_Coexpr (18), co-expression block */
     0,                       /* T_External (19) external block */
     -1,                      /* T_Kywdint (20), integer keyword variable */
     -1,                      /* T_Kywdpos (21), keyword &pos */
     -1,                      /* T_Kywdsubj (22), keyword &subject */
     -1,                      /* T_Kywdwin (23), keyword &window */
     -1,                      /* T_Kywdstr (24), string keyword variable */
     -1,                      /* T_Kywdevent (25), event keyword variable */
#ifdef PatternType
     sizeof(struct b_pattern),   /* T_Pattern (26), pattern block */
     sizeof(struct b_pelem),     /* T_Pattern (27), pattern element */
#else                                   /* PatternType */
     0,
     0,
#endif                                  /* PatternType */
#ifdef EventMon
     sizeof(struct b_tvmonitored),
#else                                   /* EventMon */
     0,
#endif                                  /* EventMon */
     0,                         /* T_Intarray (29), int array */
     0,                         /* T_Realarray (30), real array */
     sizeof(struct b_cons),     /* T_Cons (31), cons cell */
    };

/*
 * Table of offsets (in bytes) to first descriptor in blocks.  -1 is for
 *  types not allocated, 0 for blocks with no descriptors.
 */
int firstd[] = {
    -1,                                   /* T_Null (0), not block */
    -1,                                   /* T_Integer (1), not block */
     0,                                   /* T_Lrgint (2), large integer */
     0,                                   /* T_Real (3), real number */
     0,                                   /* T_Cset (4), cset */
     offsetof(struct b_file, fname),      /* T_File (5), file block */
     offsetof(struct b_proc, pname),      /* T_Proc (6), procedure block */
     offsetof(struct b_record, fields),   /* T_Record (7), record block */
     0,                                   /* T_List (8), list header block */
     offsetof(struct b_lelem, lslots),    /* T_Lelem (9), list element block */
     0,                                   /* T_Set (10), set header block */
     offsetof(struct b_selem, setmem),    /* T_Selem (11), set element block */
     offsetof(struct b_table, defvalue),  /* T_Table (12), table header block */
     offsetof(struct b_telem, tref),      /* T_Telem (13), table element block */
     offsetof(struct b_tvtbl, tref),      /* T_Tvtbl (14), table element trapped variable */
     0,                                   /* T_Slots (15), set/table hash block */
     offsetof(struct b_tvsubs, ssvar),    /* T_Tvsubs (16), substring trapped variable */
     offsetof(struct b_refresh, elems),   /* T_Refresh (17), refresh block */
    -1,                                   /* T_Coexpr (18), co-expression block */
     0,                                   /* T_External (19), external block */
    -1,                                   /* T_Kywdint (20), integer keyword variable */
    -1,                                   /* T_Kywdpos (21), keyword &pos */
    -1,                                   /* T_Kywdsubj (22), keyword &subject */
    -1,                                   /* T_Kywdwin (23), keyword &window */
    -1,                                   /* T_Kywdstr (24), string keyword variable */
    -1,                                   /* T_Kywdevent (25), event keyword variable */
#ifdef PatternType
     0,                                   /* T_Pattern (26), pattern block */
     offsetof(struct b_pelem, parameter), /* T_Pelem (27), pattern element */
#else
    0,
    0,
#endif                                  /* PatternType */
#ifdef EventMon
     offsetof(struct b_tvmonitored, tv),  /* T_Tvmonitored (28) monitored variable block */
#else
    -1,
#endif                          /* EventMon */
     0,                                   /* T_Intarray (29), integer array */
     0,                                   /* T_Realarray (30), real array */
     0,                                   /* T_Cons (31), cons cell */
    };

/*
 * Table of offsets (in bytes) to first pointer in blocks.  -1 is for
 *  types not allocated, 0 for blocks with no pointers.
 */
int firstp[] = {
    -1,                                   /* T_Null (0), not block */
    -1,                                   /* T_Integer (1), not block */
     0,                                   /* T_Lrgint (2), large integer */
     0,                                   /* T_Real (3), real number */
     0,                                   /* T_Cset (4), cset */
     0,                                   /* T_File (5), file block */
     0,                                   /* T_Proc (6), procedure block */
     offsetof(struct b_record, recdesc),  /* T_Record (7), record block */
     offsetof(struct b_list, listhead),   /* T_List (8), list header block */
     offsetof(struct b_lelem, listprev),  /* T_Lelem (9), list element block */
     offsetof(struct b_set, hdir),        /* T_Set (10), set header block */
     offsetof(struct b_selem, clink),     /* T_Selem (11), set element block */
     offsetof(struct b_table, hdir),      /* T_Table (12), table header block */
     offsetof(struct b_telem, clink),     /* T_Telem (13), table element block */
     offsetof(struct b_tvtbl, clink),     /* T_Tvtbl (14), table element trapped variable */
     offsetof(struct b_slots, hslots),    /* T_Slots (15), set/table hash block */
     0,                                   /* T_Tvsubs (16), substring trapped variable */
     0,                                   /* T_Refresh (17), refresh block */
    -1,                                   /* T_Coexpr (18), co-expression block */
     0,                                   /* T_External (19), external block */
    -1,                                   /* T_Kywdint (20), integer keyword variable */
    -1,                                   /* T_Kywdpos (21), keyword &pos */
    -1,                                   /* T_Kywdsubj (22), keyword &subject */
    -1,                                   /* T_Kywdwin (23), keyword &window */
    -1,                                   /* T_Kywdstr (24), string keyword variable */
    -1,                                   /* T_Kywdevent (25), event keyword variable */
#ifdef PatternType
    offsetof(struct b_pattern, pe),       /* T_Pattern(26) pattern block*/
    offsetof(struct b_pelem, pthen),      /* T_Pelem(27) pattern element block*/
#else
   -1,
   -1,
#endif                                  /* PatternType */
   -1,                                    /* T_Tvmonitored (28) */
    offsetof(struct b_intarray, listp),   /* T_Intarray (29), integer array */
    offsetof(struct b_realarray, listp),  /* T_Realarray (30), real array */
    offsetof(struct b_cons, data),        /* T_Cons (31), cons cell */
    };

/*
 * Table of number of pointers in blocks.  -1 is for types not allocated and
 *  types without pointers, 0 for pointers through the end of the block.
 */
int ptrno[] = {
    -1,                       /* T_Null (0), not block */
    -1,                       /* T_Integer (1), not block */
    -1,                       /* T_Lrgint (2), large integer */
    -1,                       /* T_Real (3), real number */
    -1,                       /* T_Cset (4), cset */
    -1,                       /* T_File (5), file block */
    -1,                       /* T_Proc (6), procedure block */
     1,                       /* T_Record (7), record block */
     2,                       /* T_List (8), list header block */
     2,                       /* T_Lelem (9), list element block */
     HSegs,                   /* T_Set (10), set header block */
     1,                       /* T_Selem (11), set element block */
     HSegs,                   /* T_Table (12), table header block */
     1,                       /* T_Telem (13), table element block */
     1,                       /* T_Tvtbl (14), table element trapped variable */
     0,                       /* T_Slots (15), set/table hash block */
    -1,                       /* T_Tvsubs (16), substring trapped variable */
    -1,                       /* T_Refresh (17), refresh block */
    -1,                       /* T_Coexpr (18), co-expression block */
    -1,                       /* T_External (19), external block */
    -1,                       /* T_Kywdint (20), integer keyword variable */
    -1,                       /* T_Kywdpos (21), keyword &pos */
    -1,                       /* T_Kywdsubj (22), keyword &subject */
    -1,                       /* T_Kywdwin (23), keyword &window */
    -1,                       /* T_Kywdstr (24), string keyword variable */
    -1,                       /* T_Kywdevent (25), event keyword variable */
     1,                       /* T_Pattern (26), pattern block */
     1,                       /* T_Pelem (27), pattern element block */
    -1,                         /* T_Tvmonitored (28) */
     2,                         /* T_Intarray (29), integer array */
     2,                         /* T_Realarray (30), real array */
     2,                         /* T_Cons (31), cons cell */
    };

/*
 * Table of block names used by debugging functions.
 */
char *blkname[] = {
   "illegal object",                    /* T_Null (0), not block */
   "illegal object",                    /* T_Integer (1), not block */
   "large integer",                     /* T_Largint (2) */
   "real number",                       /* T_Real (3) */
   "cset",                              /* T_Cset (4) */
   "file",                              /* T_File (5) */
   "procedure",                         /* T_Proc (6) */
   "record",                            /* T_Record (7) */
   "list",                              /* T_List (8) */
   "list element",                      /* T_Lelem (9) */
   "set",                               /* T_Set (10) */
   "set element",                       /* T_Selem (11) */
   "table",                             /* T_Table (12) */
   "table element",                     /* T_Telem (13) */
   "table element trapped variable",    /* T_Tvtbl (14) */
   "hash block",                        /* T_Slots (15) */
   "substring trapped variable",        /* T_Tvsubs (16) */
   "refresh block",                     /* T_Refresh (17) */
   "co-expression",                     /* T_Coexpr (18) */
   "external block",                    /* T_External (19) */
   "integer keyword variable",          /* T_Kywdint (20) */
   "&pos",                              /* T_Kywdpos (21) */
   "&subject",                          /* T_Kywdsubj (22) */
   "illegal object",                    /* T_Kywdwin (23) */
   "illegal object",                    /* T_Kywdstr (24) */
   "illegal object",                    /* T_Kywdevent (25) */
   "pattern",                           /* T_Pattern (26) */
   "pattern element",                   /* T_Pelem (27) */
   "monitor trapped variable",          /* T_Tvmonitored (28) */
   "integer array",                     /* T_Intarray (29) */
   "real array",                        /* T_Realarray (30) */
   "cons",                              /* T_Cons (31) */
   };

/*
 * Sizes of hash chain segments.
 *  Table size must equal or exceed HSegs.
 */
uword segsize[] = {
   ((uword)HSlots),                     /* segment 0 */
   ((uword)HSlots),                     /* segment 1 */
   ((uword)HSlots) << 1,                /* segment 2 */
   ((uword)HSlots) << 2,                /* segment 3 */
   ((uword)HSlots) << 3,                /* segment 4 */
   ((uword)HSlots) << 4,                /* segment 5 */
   ((uword)HSlots) << 5,                /* segment 6 */
   ((uword)HSlots) << 6,                /* segment 7 */
   ((uword)HSlots) << 7,                /* segment 8 */
   ((uword)HSlots) << 8,                /* segment 9 */
   ((uword)HSlots) << 9,                /* segment 10 */
   ((uword)HSlots) << 10,               /* segment 11 */
   ((uword)HSlots) << 11,               /* segment 12 */
   ((uword)HSlots) << 12,               /* segment 13 */
   ((uword)HSlots) << 13,               /* segment 14 */
   ((uword)HSlots) << 14,               /* segment 15 */
   ((uword)HSlots) << 15,               /* segment 16 */
   ((uword)HSlots) << 16,               /* segment 17 */
   ((uword)HSlots) << 17,               /* segment 18 */
   ((uword)HSlots) << 18,               /* segment 19 */
   };

#ifdef VerifyHeap
/*
 * Validate key GC metadata table entries against actual struct layout.
 * This catches silent drift when block headers change.
 */
static void vrfyGcLayoutTables(void)
{
  if (firstd[T_Refresh] != (int)offsetof(struct b_refresh, elems))
     syserr("firstd[T_Refresh] does not match struct b_refresh layout");

  if (firstd[T_Proc] != (int)offsetof(struct b_proc, pname))
     syserr("firstd[T_Proc] does not match struct b_proc layout");

  if (firstd[T_Record] != (int)offsetof(struct b_record, fields))
     syserr("firstd[T_Record] does not match struct b_record layout");
  if (firstp[T_Record] != (int)offsetof(struct b_record, recdesc))
     syserr("firstp[T_Record] does not match struct b_record layout");
  if (ptrno[T_Record] != 1)
     syserr("ptrno[T_Record] is not 1");
  if (firstd[T_Table] != (int)offsetof(struct b_table, defvalue))
     syserr("firstd[T_Table] does not match struct b_table layout");
  if (firstp[T_Table] != (int)offsetof(struct b_table, hdir))
     syserr("firstp[T_Table] does not match struct b_table layout");
  if (ptrno[T_Table] != HSegs)
     syserr("ptrno[T_Table] is not HSegs");

  if (firstd[T_Lelem] != (int)offsetof(struct b_lelem, lslots))
     syserr("firstd[T_Lelem] does not match struct b_lelem layout");
  if (firstp[T_Lelem] != (int)offsetof(struct b_lelem, listprev))
     syserr("firstp[T_Lelem] does not match struct b_lelem layout");
  if (ptrno[T_Lelem] != 2)
     syserr("ptrno[T_Lelem] is not 2");

  if (firstd[T_Telem] != (int)offsetof(struct b_telem, tref))
     syserr("firstd[T_Telem] does not match struct b_telem layout");
  if (firstp[T_Telem] != (int)offsetof(struct b_telem, clink))
     syserr("firstp[T_Telem] does not match struct b_telem layout");
  if (ptrno[T_Telem] != 1)
     syserr("ptrno[T_Telem] is not 1");

  if (firstd[T_Tvtbl] != (int)offsetof(struct b_tvtbl, tref))
     syserr("firstd[T_Tvtbl] does not match struct b_tvtbl layout");
  if (firstp[T_Tvtbl] != (int)offsetof(struct b_tvtbl, clink))
     syserr("firstp[T_Tvtbl] does not match struct b_tvtbl layout");
  if (ptrno[T_Tvtbl] != 1)
     syserr("ptrno[T_Tvtbl] is not 1");

  if (firstd[T_Tvsubs] != (int)offsetof(struct b_tvsubs, ssvar))
     syserr("firstd[T_Tvsubs] does not match struct b_tvsubs layout");
  if (firstp[T_Tvsubs] != 0)
     syserr("firstp[T_Tvsubs] is not 0");
  if (ptrno[T_Tvsubs] != -1)
     syserr("ptrno[T_Tvsubs] is not -1");
}
#endif                                  /* VerifyHeap */

/*
 * initalloc - initialization routine to allocate memory regions
 */

#if COMPILER
void initalloc()
   {
#ifdef Concurrent
   CURTSTATE();
#endif                                  /* Concurrent */
#else                                   /* COMPILER */
#ifdef MultiProgram
void initalloc(word codesize, struct progstate *p)
#else                                   /* MultiProgram */
void initalloc(word codesize)
#endif                                  /* MultiProgram */
   {
#ifdef MultiProgram
   struct region *ps, *pb;
#endif

   if ((uword)codesize > (unsigned)MaxBlock)
      error(NULL, "icode file too large");
   /*
    * Allocate icode region
    */
#ifdef MultiProgram
   if (codesize)
#endif                                  /* MultiProgram */
   if ((code = (char *)AllocReg(codesize)) == NULL)
      error(NULL,
         "insufficient memory, corrupted icode file, or wrong platform");
#endif                                  /* COMPILER */

#ifdef VerifyHeap
   vrfyGcLayoutTables();
#endif                                  /* VerifyHeap */

   /*
    * Set up allocated memory.  The regions are:
    *   Static memory region (not used)
    *   Allocated string region
    *   Allocate block region
    *   Qualifier list
    */

#ifdef MultiProgram
   ps = p->stringregion;
   ps->free = ps->base = (char *)AllocReg(ps->size);
   if (ps->free == NULL)
      error(NULL, "insufficient memory for string region");
   ps->end = ps->base;
   ps->catfree = ps->catend = NULL;
   ps->kept = 0;
   ps->live = NULL;
   openregion(ps, 0);

   pb = p->blockregion;
   if (!allocblkregion(pb))
      error(NULL, "insufficient memory for block region");
   pb->kept = 0;
   openregion(pb, 0);

   if (p == &rootpstate) {
      if ((quallist = (dptr *)malloc(qualsize)) == NULL)
         error(NULL, "insufficient memory for qualifier list");
      equallist = (dptr *)((char *)quallist + qualsize);
      }
#else                                   /* MultiProgram */
   {
   uword t1, t2;
#if ConcurrentCOMPILER
   CURTSTATE();
#endif                                  /* ConcurrentCOMPILER */
   t1 = ssize;
   t2 = abrsize;
#if ConcurrentCOMPILER
   /*
    * The root thread's regions are rootstring and rootblock (see init()),
    * and the regions of other threads are linked to them on the G chain.
    * A region made here instead would head that chain while the root's
    * own regions stayed off it, so a thread's collection would not see
    * what the root thread holds.
    */
   curstring = curtstring;
   curblock = curtblock;
#else                                   /* ConcurrentCOMPILER */
   curstring = (struct region *)malloc(sizeof(struct region));
   curblock = (struct region *)malloc(sizeof(struct region));
#endif                                  /* ConcurrentCOMPILER */
   curstring->size = t1;
   curblock->size = t2;
   curstring->next = curstring->prev = NULL;
   curstring->Gnext = curstring->Gprev = NULL;
   curblock->next = curblock->prev = NULL;
   curblock->Gnext = curblock->Gprev = NULL;
   if ((strfree = strbase = (char *)AllocReg(ssize)) == NULL)
      error(NULL, "insufficient memory for string region");
   strend = strbase;
   strcatfree = strcatend = NULL;
   curstring->live = NULL;
   curstring->kept = 0;
   openregion(curstring, 0);
   if (!allocblkregion(curblock))
      error(NULL, "insufficient memory for block region");
   curblock->kept = 0;
   openregion(curblock, 0);
   if ((quallist = (dptr *)malloc(qualsize)) == NULL)
      error(NULL, "insufficient memory for qualifier list");
   equallist = (dptr *)((char *)quallist + qualsize);
   }
#endif                                  /* MultiProgram */
   }

/*
 * allocblkregion - get the memory of block region br, which is br->size bytes.
 *  The map that a collection marks its live blocks in follows the region
 *  in the same piece of memory, so a collection never has to ask for any.
 *  None of it is in use until openregion().  Returns 0 if there is no memory.
 */
int allocblkregion(struct region *br)
   {
   uword size = ((uword)br->size + WordSize - 1) / WordSize * WordSize;

   br->base = (char *)AllocReg(size + (size / LiveBits + 1) * WordSize);
   br->free = br->base;
   if (br->base == NULL)
      return 0;
   br->end = br->base;
   br->live = (uword *)(br->base + size);
   return 1;
   }

/*
 * clearlive - clear the map of block region br, and its count of live bytes.
 */
static void clearlive(struct region *br)
   {
   br->kept = 0;
   memset(br->live, 0,
          ((uword)DiffPtrs(br->free, br->base) / LiveBits + 1) * WordSize);
   }

/*
 * heaproom - the bytes to allocate before the next collection.  A collection
 *  takes time for the live data in all regions, so the more of that there is,
 *  the more is allocated between two: many times the live data while that is
 *  small, and half of it and memmore bytes when it is large.
 */
static double heaproom(void)
   {
   double live = ATOMIC_LOAD(livebytes);
   double room = live * (memlive / 100.0);

   if (room > live / 2 + memmore)
      room = live / 2 + memmore;
   return room;
   }

/*
 * regionroom - the part of heaproom() that region rp holds, and not less than
 *  the least room for a region of its kind.
 */
word regionroom(struct region *rp)
   {
   word least = rp->live ? blkroom : strroom;
   double room = heaproom();

   if (room < least)
      room = least;
   return room < rp->size ? (word)room : rp->size;
   }

#ifdef Concurrent
/*
 * threadroom - the size of region of the kind of region rp that a thread
 *  needs, with the live data there is: its share of heaproom(), and not more
 *  than the program's first region.
 */
word threadroom(struct region *rp)
   {
   word most = rp->live ? rootblock.size : rootstring.size;
   double room = heaproom() / ATOMIC_LOAD(gcthreads);

   return room < most ? (word)room : most;
   }
#endif                                  /* Concurrent */

/*
 * openregion - move up the end of region rp, which has nbytes free, so that
 *  it can hold nbytes and then what may be allocated before the next
 *  collection.  The pages past the end are untouched, so they take up no
 *  memory yet.
 */
void openregion(struct region *rp, word nbytes)
   {
   word room = regionroom(rp);

   if (room > RegionFree(rp) - nbytes)
      room = RegionFree(rp) - nbytes;
   if (DiffPtrs(rp->end, rp->free) < nbytes + room)
      rp->end = rp->free + nbytes + room;
   }

/*
 * livein - the live bytes in all regions of the kind of region rp, which was
 *  just collected.  What is allocated in the other string regions counts
 *  whole, as nothing shows how much of it is live.
 */
static word livein(struct region *rp)
   {
   struct region *r;
   word n = rp->kept;

   for (r = rp->Gnext; r; r = r->Gnext)
      n += r->live ? r->kept : DiffPtrs(r->free, r->base);
   for (r = rp->Gprev; r; r = r->Gprev)
      n += r->live ? r->kept : DiffPtrs(r->free, r->base);
   return n;
   }

/*
 * openregions - open all regions of the kind of region rp, so that the room
 *  in each of them is found before another one is added.
 */
static void openregions(struct region *rp)
   {
   struct region *r;

   for (r = rp; r; r = r->Gnext)
      openregion(r, 0);
   for (r = rp->Gprev; r; r = r->Gprev)
      openregion(r, 0);
   }

/*
 * collect - do a garbage collection of currently active regions.
 */

 int collect(int region)
   {
#if defined(HAVE_GETRLIMIT) && defined(HAVE_SETRLIMIT)
   static int setrlimit_firsttime=1, setrlimit_count=0;
   struct rlimit rl;
#endif
   word used;                           /* bytes allocated in the regions */
                                        /*   under collection, before it */
   CURTSTATE_AND_CE();

#ifdef Concurrent
   /* what is this and why? */
   curblock = curtblock;
   curstring = curtstring;
#endif                                  /* Concurrent */
   used = DiffPtrs(blkfree, blkbase) + DiffPtrs(strfree, strbase);
   swept = 0;

#ifdef VerifyHeap
   vrfyStart();
#endif                  /* VerifyHeap */

#if defined(HAVE_GETRLIMIT) && defined(HAVE_SETRLIMIT)
   /*
    * A user can enable an informative message regarding setrlimit()
    * failing by setting a SETRLIMIT_COUNT environment variable.
    */
   if (setrlimit_firsttime) {
      char *s;
      setrlimit_firsttime = 0;
      if ((s=getenv("SETRLIMIT_COUNT"))) {
         setrlimit_count = atoi(s);
         }
      }

   getrlimit(RLIMIT_STACK , &rl);
   /*
    * Grow the C stack, proportional to the block region. Seems crazy large,
    * but garbage collection uses stack proportional heap size.  May want to
    * move this whole #if block so it is only performed when the heap grows.
    */
   if (rl.rlim_cur < curblock->size) {
      rl.rlim_cur = curblock->size;
      if (setrlimit(RLIMIT_STACK , &rl) == -1) {
         if (setrlimit_count != 0) {
            fprintf(stderr,"iconx setrlimit(%lu) failed %d\n",
                    (unsigned long)(rl.rlim_cur),errno);
            fflush(stderr);
            setrlimit_count--;
            }
         }
      }
#endif

/* In concurrent Unicon, the GC thread shouldn't wake up a thread  */
#ifndef Concurrent
#if E_Collect
   if (!noMTevents)
      EVVal((word)region,E_Collect);
#endif                                  /* E_Collect */
#endif                                  /* Concurrent */

   switch (region) {
      case Static:
         coll_stat++;
         break;
      case Strings:
         coll_str++;
         break;
      case Blocks:
         coll_blk++;
         break;
      }
   coll_tot++;

   alcnum = 0;
#ifdef Concurrent
   coexp_avail = 0;
#endif                          /* Concurrent */

   /*
    * Garbage collection cannot be done until initialization is complete.
    */

#if !COMPILER
   if (sp == NULL) {
#ifdef VerifyHeap
     vrfyEnd();
#endif                  /* VerifyHeap */
      return 0;
      }
#endif                                  /* !COMPILER */

   /*
    * Sync the values (used by sweep) in the coexpr block for &current
    *  with the current values.
    *  Note: no need to lock MTX_TLS_CHAIN since only the GCthread is running
    */
#ifdef Concurrent

/*  This is replaced by a better mechanism: point directly to the ce variable
 * and don't host any of these variables in tstate.
 * Ex:
 *    instead of "tend" refering to
 *     tstate->Tend
 *    it will refer directly to
 *          tstate->c->es_tend
 *
 *   The code here will be kept until we are are sure the alternative is a
 *   better option and we don't have surprises.
 *
   { struct threadstate *tstate;
   for (tstate = &roottstate; tstate != NULL; tstate = tstate->next) {
      if (!(tstate->c) || (tstate->c->alive<-1)) continue;
      tstate->c->es_tend = tstate->Tend;
      tstate->c->es_pfp = tstate->Pfp;
      tstate->c->es_gfp = tstate->Gfp;
      tstate->c->es_efp = tstate->Efp;
      tstate->c->es_sp = tstate->Sp;
      }
   }

*
*
*/

#else                                   /* Concurrent */
   {
   struct b_coexpr *cp;
   cp = BlkD(k_current, Coexpr);

   cp->es_tend = tend;
   cp->es_pfp = pfp;

#if !COMPILER
   cp->es_gfp = gfp;
   cp->es_efp = efp;
   cp->es_sp = sp;
#endif                                  /* !COMPILER */
   }
#endif                                  /* Concurrent */

   /*
    * Reset qualifier list.
    */
   qualfree = quallist;
   qualfail = 0;

   /*
    * No block is known to be live yet, in any block region.
    */
   {
   struct region *br;
   clearlive(curblock);
   for (br = curblock->Gnext; br; br = br->Gnext)
      clearlive(br);
   for (br = curblock->Gprev; br; br = br->Gprev)
      clearlive(br);
   }

   /*
    * Mark the stacks for &main and the current co-expression.
    */
#ifdef MultiProgram
   markprogram(&rootpstate);
#else
#if ConcurrentCOMPILER
   markthreads();
#endif                                  /* ConcurrentCOMPILER */
#endif                                  /* MultiProgram */

   markblock(&k_main);
   markblock(&k_current);

#ifdef UniconLibrary
   /*
    * Values a host program holds through the library's handles.
    */
   embed_each_value(markhandle);
#endif                                  /* UniconLibrary */


   /*
    * Mark &subject and the cached s2 and s3 strings for map.
    * &errortext and &errorvalue can hold strings that collect()
    * must keep, as markthread() does when keywords live in a
    * thread state.
    */
#ifndef MultiProgram
#if !ConcurrentCOMPILER
   postqual(&k_subject);
   postqual(&kywd_prog);
   if (!is:null(rng_engine)) {
      PostDescrip(rng_engine);
      }
   if (!is:null(k_errortext)) {
      PostDescrip(k_errortext);
      }
   if (!is:null(k_errorvalue)) {
      PostDescrip(k_errorvalue);
      }
   if (!is:null(t_errorvalue)) {
      PostDescrip(t_errorvalue);
      }
#endif                                  /* ConcurrentCOMPILER */
#endif                                  /* MultiProgram */

   /*
    * Mark what each thread remembers between calls. The thread state of a
    * loaded program is left to markprogram().
    */
#ifdef Concurrent
   {
   struct threadstate *t;
   word n = 0;
   for (t = &roottstate; t != NULL; t = t->next) {
      n++;
#ifdef MultiProgram
      if (findprogram((char *)t) != NULL)
         continue;
#endif                                  /* MultiProgram */
      markcaches(t);
      }
   ATOMIC_STORE(gcthreads, n);
   }
#else                                   /* Concurrent */
   markcaches(NULL);
#endif                                  /* Concurrent */

#ifdef Graphics
   /*
    * Mark file and list values for windows
    */
   {
     wsp ws;
#ifdef Graphics3D
     wcp wc;
#endif                            /* Graphics3D */

     for (ws = wstates; ws ; ws = ws->next) {
         if (is:file(ws->filep))
            markblock(&(ws->filep));
         if (is:list(ws->listp))
            markblock(&(ws->listp));
         if (StrLen(ws->keyrest) > 0)
            postqual(&(ws->keyrest));
#ifdef Graphics3D
         if (is:list(ws->funclist))
            markblock(&(ws->funclist));
         mark3dattrs(&ws->start3d);
         mark3dattrs(&ws->live3d);
#endif                            /* Graphics3D */
         }

#ifdef Graphics3D
     for (wc = wcntxts; wc ; wc = wc->next) {
         mark3dattrs(&wc->a3d);
         }
#endif                            /* Graphics3D */
   }
#endif                                  /* Graphics */

   /*
    * Mark the globals and the statics.
    */

#ifndef MultiProgram
   { register struct descrip *dp;
   for (dp = globals; dp < eglobals; dp++)
      if (Qual(*dp))
         postqual(dp);
      else if (Pointer(*dp))
         markblock(dp);

   for (dp = statics; dp < estatics; dp++)
      if (Qual(*dp))
         postqual(dp);
      else if (Pointer(*dp))
         markblock(dp);
   }

#ifdef Graphics
   if (is:file(kywd_xwin[XKey_Window]))
      markblock(&(kywd_xwin[XKey_Window]));
   if (is:file(lastEventWin))
      markblock(&(lastEventWin));
#endif                                  /* Graphics */
#endif                                  /* MultiProgram */

#if COMPILER
   sweep_pfps(pfp);
#endif                                  /* COMPILER */

#if NT
   markptr((union block **) &LstTmpFiles);
#endif                                  /* NT */

   reclaim();
#ifdef Concurrent
   tlschain_reap();
#endif                                  /* Concurrent */

#ifdef Arrays
   /*
    * Free the array blocks outside the regions that were not marked.
    */
   offheap_sweep();
#endif                                  /* Arrays */

   /*
    * What is live now decides how much may be allocated before the next
    *  collection.  The stacks count too, as each one goes through them.
    */
   curblock->kept = DiffPtrs(blkfree, blkbase);
   curstring->kept = DiffPtrs(strfree, strbase);
   ATOMIC_STORE(livebytes, livein(curblock) + livein(curstring) + swept);
   openregions(curblock);
   openregions(curstring);

   /*
    * When most of it is live, the program is building up data, and another
    *  collection would free little.  Leave it until these regions are full.
    *  A collection of next to nothing does not show that.
    */
   if (used > blkroom / 2 && curblock->kept + curstring->kept > used / 2) {
      curblock->end = curblock->base + curblock->size;
      curstring->end = curstring->base + curstring->size;
      }

#ifndef Concurrent
#if E_Lrgint || E_Real || E_Cset || E_File || E_Record || E_Tvsubs || E_External || E_List || E_Lelem || E_Table || E_Telem || E_Tvtbl || E_Set || E_Selem || E_Slots || E_Coexpr || E_Refresh || E_String
   if (!noMTevents) {
      mmrefresh();
      EVValD(&nulldesc, E_EndCollect);
      }
#endif                                  /* instrument allocation events */
#endif                                  /* Concurrent */

#ifdef VerifyHeap
   vrfyEnd();
#endif                  /* VerifyHeap */

   return 1;
   }

/*
 * markcaches - mark what a thread remembers between calls: the last s2
 *  and s3 of map(), and the last tagged strings sought in and counted.
 *  Without Concurrent these are globals. The name curtstate is the one
 *  that the macros maps2, maps3, uqpos_str and uqlen_str use.
 */
static void markcaches(struct threadstate *curtstate)
{
   PostDescrip(maps2);          /* may not be strings */
   PostDescrip(maps3);
#ifdef UniconUnicode
   PostDescrip(uqpos_str);
   PostDescrip(uqlen_str);
#endif                                  /* UniconUnicode */
}

#if defined(MultiProgram) || ConcurrentCOMPILER
/*
 * use  threadstate in order to sync VM registers
 */
static void markthread(struct threadstate *tcp)
{
   /* sync VM registers here?  Or maybe do ALL of them before any other
    * marking.
    */

#if !ConcurrentCOMPILER
   if(!is:null(tcp->Value_tmp)) {
      PostDescrip(tcp->Value_tmp);
      }
#endif                                  /* ConcurrentCOMPILER */
   if(!is:null(tcp->Kywd_pos)) {
      PostDescrip(tcp->Kywd_pos);
      }
   if(!is:null(tcp->ksub)) {
      PostDescrip(tcp->ksub);
      }
   if(!is:null(tcp->Kywd_ran)) {
      PostDescrip(tcp->Kywd_ran);
      }
   if(!is:null(tcp->Rng_engine)) {
      PostDescrip(tcp->Rng_engine);
      }
   if(!is:null(tcp->K_current)) {
      PostDescrip(tcp->K_current);
      }
   if(!is:null(tcp->K_errortext)) {
      PostDescrip(tcp->K_errortext);
      }
   if(!is:null(tcp->K_errorvalue)) {
      PostDescrip(tcp->K_errorvalue);
      }
   if(!is:null(tcp->T_errorvalue)) {
      PostDescrip(tcp->T_errorvalue);
      }
   /* no need to tend AmperErrno -- it is always an integer */
   if(!is:null(tcp->Eret_tmp)) {
      PostDescrip(tcp->Eret_tmp);
      }
   /* ??? */
}

#if defined(PthreadCoswitch) && !defined(NativeCoswitch)
/*
 * markcotls - mark the keywords that co_chng() copies into the thread
 *  state of a co-expression that is not a thread, so that a collection
 *  keeps them.  Only those: the rest of such a state is not kept up to
 *  date.
 */
static void markcotls(struct threadstate *tcp)
{
   if(!is:null(tcp->ksub)) {
      PostDescrip(tcp->ksub);
      }
   if(!is:null(tcp->Kywd_pos)) {
      PostDescrip(tcp->Kywd_pos);
      }
   if(!is:null(tcp->Kywd_ran)) {
      PostDescrip(tcp->Kywd_ran);
      }
   if(!is:null(tcp->Rng_engine)) {
      PostDescrip(tcp->Rng_engine);
      }
   if(!is:null(tcp->K_errortext)) {
      PostDescrip(tcp->K_errortext);
      }
   if(!is:null(tcp->K_errorvalue)) {
      PostDescrip(tcp->K_errorvalue);
      }
   if(!is:null(tcp->T_errorvalue)) {
      PostDescrip(tcp->T_errorvalue);
      }
}
#endif                                  /* PthreadCoswitch && !NativeCoswitch */

#ifdef Concurrent
/*
 * markchained - mark a thread state on the chain.  One that is part of a
 *  loaded program, which is running as a thread, is marked only with that
 *  program: marking a descriptor twice would move it twice.
 */
static void markchained(struct threadstate *t)
{
#ifdef MultiProgram
   if (findprogram((char *)t) != NULL) {
      keepprogram((char *)t);
      return;
      }
#endif                                  /* MultiProgram */
   markthread(t);
}

/*
 * Mark all the threads, because hey, they are live even if we don't
 * reach them.
 */
static void markthreads()
{
   struct threadstate *t;
   markthread(&roottstate);
   for (t = roottstate.next; t != NULL; t = t->next)
#ifdef NativeCoswitch
      /*
       * Only threads are on the chain.  t->c is the co-expression the
       *  thread runs now, which need not be the thread itself.
       */
      markchained(t);
#else                                   /* NativeCoswitch */
      if (t->c && (IS_TS_THREAD(t->c->status))){
         markchained(t);
         }
#ifdef PthreadCoswitch
      /*
       * A co-expression's own state.  A loaded program's is marked by
       *  markprogram(); marking a descriptor twice would move it twice.
       */
      else if (!(t->c && t->c->isProghead))
         markcotls(t);
#endif                                  /* PthreadCoswitch */
#endif                                  /* NativeCoswitch */
}
#endif                                  /* Concurrent */
#endif                                  /* MultiProgram || ConcurrentCOMPILER */

#ifdef UniconLibrary
/*
 * markhandle - mark a value a host program holds.
 */
static void markhandle(dptr dp)
   {
   PostDescrip(*dp);
   }
#endif                                  /* UniconLibrary */

#ifdef MultiProgram
/*
 * markprogram - traverse pointers out of a program state structure
 */
static void markprogram(struct progstate *pstate)
   {
   struct descrip *dp;

   /* call markthread() on all the threads created from this program.
    * This replaces some of the former programstate marking below
    */
#ifdef Concurrent
   /*
    * The thread chain starts at the root program, so walk it only once.
    * Under pthread co-switching a loaded program's own thread state is
    * on the chain too; markthreads() leaves it to this function.
    */
   if (pstate == &rootpstate)
      markthreads();
   else {
      markthread(pstate->tstate);
      markcaches(pstate->tstate);
      }
#else                                   /* Concurrent */
   markthread(pstate->tstate);
#endif                                  /* Concurrent */

   PostDescrip(pstate->K_main);

   PostDescrip(pstate->parentdesc);
   PostDescrip(pstate->eventmask);
   PostDescrip(pstate->valuemask);
   PostDescrip(pstate->eventcode);
   PostDescrip(pstate->eventval);
   PostDescrip(pstate->eventsource);

#ifdef Graphics3D
   PostDescrip(pstate->AmperPick);
#endif                                  /* Graphics3D */

   /* Kywd_err, &error, always an integer */
   /* Kywd_pos, &pos, always an integer */

   postqual(&(pstate->Kywd_prog));

   /* the files that load() was given, by name */
   postqual(&(pstate->K_input.fname));
   postqual(&(pstate->K_output.fname));
   postqual(&(pstate->K_errout.fname));

   /* Kywd_ran, &random, always an integer */
   /* Kywd_trc, &trace, always an integer */

   /*
    * Mark the globals and the statics.
    */
   for (dp = pstate->Globals; dp < pstate->Eglobals; dp++)
      if (Qual(*dp))
         postqual(dp);
      else if (Pointer(*dp))
         markblock(dp);

   for (dp = pstate->Statics; dp < pstate->Estatics; dp++)
      if (Qual(*dp))
         postqual(dp);
      else if (Pointer(*dp))
         markblock(dp);

   /*
    * no marking for &x, &y, &row, &col, &interval, all integers
    */
#ifdef Graphics
   PostDescrip(pstate->LastEventWin);   /* last Event() win */
   PostDescrip(pstate->Kywd_xwin[XKey_Window]); /* &window */
#endif                                  /* Graphics */

   }
#endif                                  /* MultiProgram */

#ifdef MultiProgram
/*
 * The loaded programs in the order of their addresses, to find the one that
 *  an address is in.  The list that starts at rootpstate has them as well.
 */
static struct progstate **programs;
static word nprograms, maxprograms;

/*
 * programat - the index in programs of the first one after address p.
 */
static word programat(char *p)
   {
   word lo = 0, hi = nprograms, mid;

   while (lo < hi) {
      mid = (lo + hi) / 2;
      if ((uword)programs[mid] > (uword)p)
         hi = mid;
      else
         lo = mid + 1;
      }
   return lo;
   }

/*
 * newprogram - record a program that load() is making.
 */
void newprogram(struct progstate *pstate)
   {
   word i, j;

   if (nprograms == maxprograms) {
      word n = maxprograms ? 2 * maxprograms : 16;
      struct progstate **p = realloc(programs, n * sizeof(*p));
      if (p == NULL)
         fatalerr(305, NULL);
      programs = p;
      maxprograms = n;
      }
   i = programat((char *)pstate);
   for (j = nprograms++; j > i; j--)
      programs[j] = programs[j-1];
   programs[i] = pstate;

   pstate->next = rootpstate.next;
   rootpstate.next = pstate;
   }

/*
 * endprogram - forget a loaded program that is about to be freed.
 */
static void endprogram(struct progstate *pstate)
   {
   struct progstate *ps;
   word i;

   for (i = programat((char *)pstate); i < nprograms; i++)
      programs[i-1] = programs[i];
   nprograms--;

   for (ps = &rootpstate; ps->next != pstate; ps = ps->next)
      ;
   ps->next = pstate->next;
   }

/*
 * findprogram - the loaded program that address p is in, or NULL.
 */
static struct progstate *findprogram(char *p)
   {
   word i;

   if (nprograms == 0 || (i = programat(p)) == 0)
      return NULL;
   if ((uword)p >= (uword)programs[i-1]->Mainhead->es_stackend)
      return NULL;
   return programs[i-1];
   }

/*
 * keepprogram - if p points into a loaded program, mark the program: its
 *  procedures, constants and variables are in one piece of memory with its
 *  &main, and may outlive all references to that co-expression.
 */
static void keepprogram(char *p)
   {
   struct progstate *ps = findprogram(p);

   if (ps != NULL && BlkType(ps->Mainhead) == T_Coexpr)
      markcoexpr(ps->Mainhead);
   }
#endif                                  /* MultiProgram */

/*
 * postqual - mark a string qualifier.  Strings outside the string space
 *  are ignored.
 */

static void postqual(dptr dp)
   {
   char *newqual;
   CURTSTATE();

   if (InRange(strbase,StrLoc(*dp),strfree + 1)) {
      /*
       * The string is in the string space.  Add it to the string qualifier
       *  list, but before adding it, expand the string qualifier list if
       *  necessary.
       */
      if (qualfree >= equallist) {

         /* reallocate a new qualifier list that's twice as large */
         newqual = (char *)realloc((char *)quallist, (msize)(2 * qualsize));
         if (newqual) {
            quallist = (dptr *)newqual;
            qualfree = (dptr *)(newqual + qualsize);
            qualsize *= 2;
            equallist = (dptr *)(newqual + qualsize);
            }
         else {
            qualfail = 1;
            return;
            }

         }
      *qualfree++ = dp;
      }
   else
      keepprogram(StrLoc(*dp));
   }

/*
 * Marking recurses into each block it finds, so a long chain of blocks,
 *  such as a linked list of records or co-expressions that refer to one
 *  another, needs a C stack frame per block.  That overflows the stack:
 *  a thread's small stack quickly, and the main stack for a chain of a
 *  million records.  Below MarkDepth levels, markblock() and markptr()
 *  recurse as before; deeper than that, they put the work on a list,
 *  which the outermost call works through before it returns.  The
 *  collector runs alone, so the list and the depth need no locking.
 *
 *  16, not 64: a thread stack is often 64K, and a ThreadSanitizer or
 *  debug build makes each frame several times larger.  64 such frames
 *  still overflow that stack.  16 leaves room, and a chain of threads
 *  is far longer than 16, so the deferred list is still what marks it.
 */
#define MarkDepth 16

#define MarkDesc   0                    /* markblock(dptr) */
#define MarkPtr    1                    /* markptr(union block **) */
#define MarkCoexpr 2                    /* markcoexpr(struct b_coexpr *) */

static int markdepth;                   /* current markblock/markptr depth */
static struct markitem {
   int kind;
   void *p;
   } *marklist;                         /* deferred marking */
static word marknum, markmax;           /* items in use, items allocated */

/*
 * markdefer - add an item to the deferred list.  Fails if the list
 *  cannot grow, in which case the caller marks the item at once.
 */
static int markdefer(int kind, void *p)
   {
   if (marknum == markmax) {
      word n = markmax ? 2 * markmax : 1024;
      struct markitem *ml;
      ml = realloc(marklist, n * sizeof(struct markitem));
      if (ml == NULL)
         return 0;
      marklist = ml;
      markmax = n;
      }
   marklist[marknum].kind = kind;
   marklist[marknum].p = p;
   marknum++;
   return 1;
   }

/*
 * markdeferred - mark the items on the deferred list, including any that
 *  are added while doing so.  The depth stays above zero meanwhile, so
 *  the calls made here do not start working through the list themselves.
 */
static void markdeferred(void)
   {
   struct markitem mi;

   markdepth++;
   while (marknum > 0) {
      mi = marklist[--marknum];
      switch (mi.kind) {
         case MarkDesc:   markblock((dptr)mi.p); break;
         case MarkPtr:    markptr((union block **)mi.p); break;
         case MarkCoexpr: markcoexpr((struct b_coexpr *)mi.p); break;
         }
      }
   markdepth--;
   }

/*
 * markother - mark a block outside the region under collection, or fail if
 *  it is marked.  A block of another region rp is marked in the map of that
 *  region, so nothing has to go through the blocks there to unmark them.  An
 *  array block outside the regions (rp is NULL) is marked in its type field,
 *  which offheap_sweep() clears.
 */
static int markother(struct region *rp, char *block)
   {
   uword at, bit;

   if (rp == NULL) {
      if ((uword)BlkType(block) > MaxType)
         return 0;
      BlkType(block) |= F_Mark;
      return 1;
      }
   at = (uword)DiffPtrs(block, rp->base) / WordSize;
   bit = (uword)1 << (at % WordBits);
   if (rp->live[at / WordBits] & bit)
      return 0;
   rp->live[at / WordBits] |= bit;
   return 1;
   }

/*
 * markblock - mark each accessible block in the block region and build
 *  back-list of descriptors pointing to that block. (Phase I of garbage
 *  collection.)  dp must stay where it is until marking ends: it is
 *  either a root or a descriptor inside a block or on a stack.
 */
static void markblock(dptr dp)
   {
   if (markdepth >= MarkDepth && markdefer(MarkDesc, dp))
      return;
   markdepth++;
   markblock1(dp);
   if (--markdepth == 0)
      markdeferred();
   }

/*
 * markcoexpr - mark a co-expression known only by its address.
 *  Co-expressions do not take part in back-chaining, so a descriptor
 *  made here for the duration of the call is enough.
 */
static void markcoexpr(struct b_coexpr *cp)
   {
   struct descrip d;

   if (markdepth >= MarkDepth && markdefer(MarkCoexpr, cp))
      return;
   d.dword = D_Coexpr;
   BlkLoc(d) = (union block *)cp;
   markdepth++;
   markblock1(&d);
   if (--markdepth == 0)
      markdeferred();
   }

static void markblock1(dptr dp)
   {
   register dptr dp1;
   register char *block, *endblock;
   word type, fdesc;
   int numptr;
   register union block **ptr, **lastptr;
   CURTSTATE();

   if (Var(*dp)) {
       if (dp->dword & F_Typecode) {
          switch (Type(*dp)) {
             case T_Kywdint:
             case T_Kywdpos:
             case T_Kywdsubj:
                /*
                 * The descriptor points to a keyword, not a block.
                 */
                keepprogram((char *)VarLoc(*dp));
                return;
             }
          }
       else if (Offset(*dp) == 0) {
          /*
           * The descriptor is a simple variable not residing in a block.
           */
          keepprogram((char *)VarLoc(*dp));
          return;
          }
      }

   /*
    * Get the block to which dp points.
    */
   block = (char *)BlkLoc(*dp);

   if (InRange(blkbase,block,blkfree)) {
      type = BlkType(block);
      if ((uword)type <= MaxType) {

         /*
          * The type is valid, which indicates that this block has not
          *  been marked.  Point endblock to the byte past the end
          *  of the block.
          */
         endblock = block + BlkSize(block);
         SetLive(block);
         }

      /*
       * Add dp to the back chain for the block and point the
       *  block (via the type field) to dp.vword.
       */
      BlkLoc(*dp) = (union block *)type;
      BlkType(block) = (uword)&BlkLoc(*dp);

      if ((uword)type <= MaxType) {
         /*
          * The block was not marked; process pointers and descriptors
          *  within the block.
          */
         if ((fdesc = firstp[type]) > 0) {
            /*
             * The block contains pointers; mark each pointer.
             */
            ptr = (union block **)(block + fdesc);
            numptr = ptrno[type];
            if (numptr > 0)
               lastptr = ptr + numptr;
            else
               lastptr = (union block **)endblock;
            for (; ptr < lastptr; ptr++)
               if (*ptr != NULL)
                  markptr(ptr);
            }
         if ((fdesc = firstd[type]) > 0)
            /*
             * The block contains descriptors; mark each descriptor.
             */
            for (dp1 = (dptr)(block + fdesc);
                 (char *)dp1 < endblock; dp1++) {
               if (Qual(*dp1))
                  postqual(dp1);
               else if (Pointer(*dp1))
                  markblock(dp1);
               }
         }
      }

   else if ((unsigned int)BlkType(block) == T_Coexpr) {
      struct b_coexpr *cp;
      struct astkblk *abp;
      int i;

      /*
       * dp points to a co-expression block that has not been
       *  marked.  Point the block to dp.  Sweep the interpreter
       *  stack in the block.  Then mark the block for the
       *  activating co-expression and the refresh block.
       */
      BlkType(block) = (uword)dp;
      sweep((struct b_coexpr *)block);

#ifdef MultiProgram
      if (((struct b_coexpr *)block)+1 ==
         (struct b_coexpr *)((struct b_coexpr *)block)->program){
         /*
          * This coexpr is an &main; traverse its roots
          */
         markprogram(((struct b_coexpr *)block)->program);
         }
      else
         keepprogram((char *)((struct b_coexpr *)block)->program);
#endif                                  /* MultiProgram */

#ifdef CoExpr
      /*
       * Mark the activators of this co-expression.   The activators are
       *  stored as a list of addresses, which markcoexpr() accepts.
       */
      cp = (struct b_coexpr *)block;
      for (abp = cp->es_actstk; abp != NULL; abp = abp->astk_nxt) {
         for (i = 1; i <= abp->nactivators; i++)
            markcoexpr(abp->arec[i-1].activator);
         }
      if(BlkLoc(cp->freshblk) != NULL)
         markblock(&((struct b_coexpr *)block)->freshblk);

#ifdef Concurrent

       if (!is:null(cp->inbox))
         markblock(&(cp->inbox));
       if (!is:null(cp->outbox))
         markblock(&(cp->outbox));
       if (!is:null(cp->cequeue))
         markblock(&(cp->cequeue));
       PostDescrip(cp->rngeng);           /* null until a new thread takes it */
       if (cp->handdata!=NULL)
            markblock((cp->handdata));

#endif                                  /* Concurrent */
#endif                                  /* CoExpr */
      }

   else {
      struct region *rp;

      /*
       * Look for this block in other allocated block regions.
       */
      for (rp = curblock->Gnext; rp; rp = rp->Gnext)
         if (InRange(rp->base,block,rp->free)) break;

      if (rp == NULL)
         for (rp = curblock->Gprev; rp; rp = rp->Gprev)
            if (InRange(rp->base,block,rp->free)) break;

      /*
       * If this block is not in a block region, it is an array block
       *  outside the regions, which markother() marks too, or something
       *  else like a procedure block.
       */
      if (rp == NULL
#ifdef Arrays
          && !offheap_has(block)
#endif                                  /* Arrays */
          ) {
         keepprogram(block);
         return;
         }

      /*
       * Get this block's type field; return if the block is marked,
       *  or mark it.
       */
      type = BlkType(block);
      if (!markother(rp, block))
         return;

      /*
       * this is a newly marked block outside the (collecting) block region;
       * process pointers and descriptors within the block.  Point endblock
       * to the byte past the end of the block.
       */
      endblock = block + BlkSize(block);
      if (rp)
         rp->kept += DiffPtrs(endblock, block);

      if ((fdesc = firstp[type]) > 0) {
         /*
          * The block contains pointers; mark each pointer.
          */
         ptr = (union block **)(block + fdesc);
         numptr = ptrno[type];
         if (numptr > 0)
            lastptr = ptr + numptr;
         else
            lastptr = (union block **)endblock;
         for (; ptr < lastptr; ptr++)
            if (*ptr != NULL)
               markptr(ptr);
         }
      if ((fdesc = firstd[type]) > 0)
         /*
          * The block contains descriptors; mark each descriptor.
          */
         for (dp1 = (dptr)(block + fdesc);
              (char *)dp1 < endblock; dp1++) {
            if (Qual(*dp1))
               postqual(dp1);
            else if (Pointer(*dp1))
               markblock(dp1);
            }
      }
   }

int is_in_a_block_region(char *block)
{
   struct region *rp;
   CURTSTATE();

   if (InRange(blkbase,block,blkfree)) return 1;

   /*
    * Look for this block in other allocated block regions.
    */
   for (rp = curblock->Gnext;rp;rp = rp->Gnext)
     if (InRange(rp->base,block,rp->free)) return 1;

   for (rp = curblock->Gprev;rp;rp = rp->Gprev)
     if (InRange(rp->base,block,rp->free)) return 1;

   return 0;
}

#if defined(Graphics) && defined(Graphics3D)
/*
 * mark3dattrs - mark the blocks that a set of 3D attributes refers to.
 */
static void mark3dattrs(struct u3d_attrs *a)
{
   if (a->normals) markptr((union block **)&a->normals);
   if (a->texcoords) markptr((union block **)&a->texcoords);
   if (a->colors) markptr((union block **)&a->colors);
   if (a->shading) markptr((union block **)&a->shading);
   if (a->fogrec) markptr((union block **)&a->fogrec);
}
#endif                                  /* Graphics && Graphics3D */

/*
 * markptr - just like mark block except the object pointing at the block
 *  is just a block pointer, not a descriptor.
 */

static void markptr(union block **ptr)
   {
   if (markdepth >= MarkDepth && markdefer(MarkPtr, ptr))
      return;
   markdepth++;
   markptr1(ptr);
   if (--markdepth == 0)
      markdeferred();
   }

static void markptr1(union block **ptr)
   {
   register dptr dp;
   register char *block, *endblock;
   word type, fdesc;
   int numptr;
   register union block **ptr1, **lastptr;
   CURTSTATE();

   /*
    * Get the block to which ptr points.
    */
   block = (char *)*ptr;
   if (InRange(blkbase,block,blkfree)) {
      type = BlkType(block);
      if ((uword)type <= MaxType) {
         /*
          * The type is valid, which indicates that this block has not
          *  been marked.  Point endblock to the byte past the end
          *  of the block.
          */
         endblock = block + BlkSize(block);
         SetLive(block);
         }

      /*
       * Add ptr to the back chain for the block and point the
       *  block (via the type field) to ptr.
       */
      *ptr = (union block *)type;
      BlkType(block) = (uword)ptr;

      if ((uword)type <= MaxType) {
         /*
          * The block was not marked; process pointers and descriptors
          *  within the block.
          */
         if ((fdesc = firstp[type]) > 0) {
            /*
             * The block contains pointers; mark each pointer.
             */
            ptr1 = (union block **)(block + fdesc);
            numptr = ptrno[type];
            if (numptr > 0)
               lastptr = ptr1 + numptr;
            else
               lastptr = (union block **)endblock;
            for (; ptr1 < lastptr; ptr1++)
               if (*ptr1 != NULL)
                  markptr(ptr1);
            }
         if ((fdesc = firstd[type]) > 0)
            /*
             * The block contains descriptors; mark each descriptor.
             */
            for (dp = (dptr)(block + fdesc);
                 (char *)dp < endblock; dp++) {
               if (Qual(*dp))
                  postqual(dp);
               else if (Pointer(*dp))
                  markblock(dp);
               }
         }
      }

   else {
      struct region *rp;

      /*
       * Look for this block in other allocated block regions.
       */
      for (rp = curblock->Gnext;rp;rp = rp->Gnext)
         if (InRange(rp->base,block,rp->free)) break;

      if (rp == NULL)
         for (rp = curblock->Gprev;rp;rp = rp->Gprev)
            if (InRange(rp->base,block,rp->free)) break;

      /*
       * If this block is not in a block region, it is an array block
       *  outside the regions, which markother() marks too, or something
       *  else like a procedure block.
       */
      if (rp == NULL
#ifdef Arrays
          && !offheap_has(block)
#endif                                  /* Arrays */
          ) {
         keepprogram(block);
         return;
         }

      /*
       * Get this block's type field; return if the block is marked,
       *  or mark it.
       */
      type = BlkType(block);
      if (!markother(rp, block))
         return;

      /*
       * this is a newly marked block outside the (collecting) block region;
       * process pointers and descriptors within the block.  Point endblock
       * to the byte past the end of the block.
       */
      endblock = block + BlkSize(block);
      if (rp)
         rp->kept += DiffPtrs(endblock, block);

      if ((fdesc = firstp[type]) > 0) {
         /*
          * The block contains pointers; mark each pointer.
          */
         ptr1 = (union block **)(block + fdesc);
         numptr = ptrno[type];
         if (numptr > 0)
            lastptr = ptr1 + numptr;
         else
            lastptr = (union block **)endblock;
         for (; ptr1 < lastptr; ptr1++)
            if (*ptr1 != NULL)
               markptr(ptr1);
         }
      if ((fdesc = firstd[type]) > 0)
         /*
          * The block contains descriptors; mark each descriptor.
          */
         for (dp = (dptr)(block + fdesc);
              (char *)dp < endblock; dp++) {
            if (Qual(*dp))
               postqual(dp);
            else if (Pointer(*dp))
               markblock(dp);
            }
         }
   }

/*
 * sweep - sweep the chain of tended descriptors for a co-expression
 *  marking the descriptors.
 */

static void sweep(struct b_coexpr *ce)
   {
   register struct tend_desc *tp;
   register int i;

   for (tp = ce->es_tend; tp != NULL; tp = tp->previous) {
      swept += sizeof(*tp) + tp->num * sizeof(struct descrip);
      for (i = 0; i < tp->num; ++i) {
         if (Qual(tp->d[i]))
            postqual(&tp->d[i]);
         else if (Pointer(tp->d[i])) {
            if(BlkLoc(tp->d[i]) != NULL)
               markblock(&tp->d[i]);
            }
         }
      }
#if COMPILER
   sweep_pfps(ce->es_pfp);
#else
   sweep_stk(ce);
#endif
   }

#if COMPILER

static void sweep_pfps(struct p_frame *fp)
{
#ifdef PatternType
   while (fp != NULL) {
      if (fp->pattern_cache != NULL)
         markptr((union block **)&(fp->pattern_cache));
      fp = fp->old_pfp;
      }
#endif                                  /* PatternType */
}
#else
/*
 * sweep_stk - sweep the stack, marking all descriptors there.  Method
 *  is to start at a known point, specifically, the frame that the
 *  fp points to, and then trace back along the stack looking for
 *  descriptors and local variables, marking them when they are found.
 *  The sp starts at the first frame, and then is moved down through
 *  the stack.  Procedure, generator, and expression frames are
 *  recognized when the sp is a certain distance from the fp, gfp,
 *  and efp respectively.
 *
 * Sweeping problems can be manifested in a variety of ways due to
 *  the "if it can't be identified it's a descriptor" methodology.
 */

static void sweep_stk(struct b_coexpr *ce)
   {
   register word *s_sp;
   register struct pf_marker *fp;
   register struct gf_marker *s_gfp;
   register struct ef_marker *s_efp;
   word nargs, type = 0, gsize = 0;
   CURTSTATE_AND_CE();

   fp = ce->es_pfp;
   s_gfp = ce->es_gfp;
   if (s_gfp != 0) {
      type = s_gfp->gf_gentype;
      if (type == G_Psusp)
         gsize = Wsizeof(*s_gfp);
      else
         gsize = Wsizeof(struct gf_smallmarker);
      }
   s_efp = ce->es_efp;
   s_sp =  ce->es_sp;
   nargs = 0;                           /* Nargs counter is 0 initially. */

#ifdef MultiProgram
   if (fp == 0) {
      if (is:list(* (dptr) (s_sp - 1))) {
         /*
          * this is the argument list of an un-started task
          */
         if (Pointer(*((dptr)(&s_sp[-1])))) {
            markblock((dptr)&s_sp[-1]);
            }
         }
      }
#endif                                  /* MultiProgram */

   while ((fp != 0) || nargs) {         /* Keep going until current fp is
                                            0 and no arguments are left. */
      if (s_sp == (word *)fp + Vwsizeof(*pfp) - 1) {
                                        /* sp has reached the upper
                                            boundary of a procedure frame,
                                            process the frame. */

#ifdef PatternType
       if ((fp != NULL) && is_in_a_block_region((char *)(fp->pattern_cache))) {
         if (fp->pattern_cache->title == T_Table) {
           markptr((union block **)&(fp->pattern_cache));
         }
       }
#endif

         s_efp = fp->pf_efp;            /* Get saved efp out of frame */
         s_gfp = fp->pf_gfp;            /* Get save gfp */
         if (s_gfp != 0) {
            type = s_gfp->gf_gentype;
            if (type == G_Psusp)
               gsize = Wsizeof(*s_gfp);
            else
               gsize = Wsizeof(struct gf_smallmarker);
            }
         s_sp = (word *)fp - 1;         /* First argument descriptor is
                                            first word above proc frame */
         nargs = fp->pf_nargs;
         fp = fp->pf_pfp;
         }
      else if (s_gfp != NULL && s_sp == (word *)s_gfp + gsize - 1) {
                                        /* The sp has reached the lower end
                                            of a generator frame, process
                                            the frame.*/
         if (type == G_Psusp)
            fp = s_gfp->gf_pfp;
         s_sp = (word *)s_gfp - 1;
         s_efp = s_gfp->gf_efp;
         s_gfp = s_gfp->gf_gfp;
         if (s_gfp != 0) {
            type = s_gfp->gf_gentype;
            if (type == G_Psusp)
               gsize = Wsizeof(*s_gfp);
            else
               gsize = Wsizeof(struct gf_smallmarker);
            }
         nargs = 1;
         }
      else if (s_sp == (word *)s_efp + Wsizeof(*s_efp) - 1) {
                                            /* The sp has reached the upper
                                                end of an expression frame,
                                                process the frame. */
         s_gfp = s_efp->ef_gfp;         /* Restore gfp, */
         if (s_gfp != 0) {
            type = s_gfp->gf_gentype;
            if (type == G_Psusp)
               gsize = Wsizeof(*s_gfp);
            else
               gsize = Wsizeof(struct gf_smallmarker);
            }
         s_efp = s_efp->ef_efp;         /*  and efp from frame. */
         s_sp -= Wsizeof(*s_efp);       /* Move past expression frame marker. */
         }
      else {                            /* Assume the sp is pointing at a
                                            descriptor. */
         if (Qual(*((dptr)(&s_sp[-1]))))
            postqual((dptr)&s_sp[-1]);
         else if (Pointer(*((dptr)(&s_sp[-1])))) {
            markblock((dptr)&s_sp[-1]);
            }
         s_sp -= 2;                     /* Move past descriptor. */
         if (nargs)                     /* Decrement argument count if in an*/
            nargs--;                    /*  argument list. */
         }
      }
   swept += DiffPtrs((char *)ce->es_sp, (char *)s_sp);
   }
#endif                                  /* !COMPILER */

/*
 * reclaim - reclaim space in the allocated memory regions. The marking
 *   phase has already been completed.
 */

static void reclaim()
   {
   CURTSTATE();

   /*
    * Collect available co-expression blocks.
    */
   cofree();

   /*
    * Collect the string space leaving it where it is.
    */
   if (!qualfail)
      scollect((word)0);

   /*
    * Adjust the blocks in the block region in place.
    */
   adjust(curblock);

   /*
    * Compact the block region.
    */
   compact(curblock);
   }

/*
 * cofree - collect co-expression blocks.  This is done after
 *  the marking phase of garbage collection and the stacks that are
 *  reachable have pointers to data blocks, rather than T_Coexpr,
 *  in their type field.
 */

static void cofree()
   {
   register struct b_coexpr **ep, *xep;
   register struct astkblk *abp, *xabp;
   word live = 0;

   /*
    * Reset the type for &main.
    */

#ifdef MultiProgram
   rootpstate.Mainhead->title = T_Coexpr;
#else                           /* MultiProgram */
   BlkLoc(k_main)->Coexpr.title = T_Coexpr;
#endif                          /* MultiProgram */

   /*
    * The co-expression blocks are linked together through their
    *  nextstk fields, with stklist pointing to the head of the list.
    *  The list is traversed and each stack that was not marked
    *  is freed.
    */
#if (NT || defined(MacOS)) && defined(NativeCoswitch)
   /*
    * Give up the spare stacks that nothing took since the last collection.
    */
   while ((xep = stkspare) != NULL) {
      stkspare = xep->nextstk;
      free((pointer)xep);
      }
#endif                                  /* (NT || MacOS) && NativeCoswitch */
   ep = &stklist;
   while (*ep != NULL) {

      if (BlkType(*ep) == T_Coexpr) {

         xep = *ep;
         *ep = (*ep)->nextstk;
         /*
          * Free the astkblks.  There should always be one and it seems that
          *  it's not possible to have more than one, but nonetheless, the
          *  code provides for more than one.
          */
         for (abp = xep->es_actstk; abp; ) {
            xabp = abp;
            abp = abp->astk_nxt;
            if ( xabp->nactivators == 0 )
               free((pointer)xabp);
#if 0
            else
               fprintf(stderr,"Warning: internal gc error: activator list is not empty.\n");
#endif
            } /* for abp */

         #ifdef CoClean
            coclean(xep);
         #endif                         /* CoClean */

#if (NT || defined(MacOS)) && defined(NativeCoswitch)
         /*
          * Windows and macOS take back a freed block of this size, and a
          * new one costs a page fault for every page touched.  Keep the
          * stack for alccoexp(), unless it is the block of a program.
          */
#ifdef MultiProgram
         if (xep + 1 != (struct b_coexpr *)xep->program)
#endif                                  /* MultiProgram */
            {
            xep->nextstk = stkspare;
            stkspare = xep;
            continue;
            }
#endif                                  /* (NT || MacOS) && NativeCoswitch */

#ifdef MultiProgram
         if (xep + 1 == (struct b_coexpr *)xep->program)
            endprogram(xep->program);
#endif                                  /* MultiProgram */

         free((pointer)xep);
         }
      else {
         BlkType(*ep) = T_Coexpr;
         ep = &(*ep)->nextstk;
         live++;
         }
      }

   /*
    * A collection marks every live co-expression, so a program that
    *  keeps many alive would spend its time collecting if one came
    *  every AlcMax creations.  Allow twice the survivors before the
    *  next one, but keep the new stacks to a quarter of the memory
    *  that is available.
    */
   alcmax = AlcMax;
   if (live > AlcMax / 2) {
      unsigned long long avail = memorysize(1);
      word cap = (avail && stksize > 0) ? avail / 4 / stksize : 4 * AlcMax;
      alcmax = 2 * live;
      if (alcmax > cap)
         alcmax = cap;
      if (alcmax < AlcMax)
         alcmax = AlcMax;
      }
   }

/*
 * scollect - collect the string space.  quallist is a list of pointers to
 *  descriptors for all the reachable strings in the string space.  For
 *  ease of description, it is referred to as if it were composed of
 *  descriptors rather than pointers to them.
 */

static void scollect(word extra)
   {
   register char *source, *dest;
   register dptr *qptr;
   char *cend;
   CURTSTATE();

   strcatfree = strcatend = NULL;
   if (qualfree <= quallist) {
      /*
       * There are no accessible strings.  Thus, there are none to
       *  collect and the whole string space is free.
       */
      strfree = strbase;
      return;
      }
   /*
    * Sort the pointers on quallist in ascending order of string
    *  locations.
    */
   qsort((char *)quallist, (int)(DiffPtrs((char *)qualfree,(char *)quallist)) /
     sizeof(dptr *), sizeof(dptr), (QSortFncCast)qlcmp);
   /*
    * The string qualifiers are now ordered by starting location.
    */
   dest = strbase;
   source = cend = StrLoc(**quallist);

   /*
    * Loop through qualifiers for accessible strings.
    */
   for (qptr = quallist; qptr < qualfree; qptr++) {
      if (StrLoc(**qptr) > cend) {

         /*
          * qptr points to a qualifier for a string in the next clump.
          *  The last clump is moved, and source and cend are set for
          *  the next clump.
          */
         while (source < cend)
            *dest++ = *source++;
         source = cend = StrLoc(**qptr);
         }
      if ((StrLoc(**qptr) + StrLen(**qptr)) > cend)
         /*
          * qptr is a qualifier for a string in this clump; extend
          *  the clump.
          */
         cend = StrLoc(**qptr) + StrLen(**qptr);
      /*
       * Relocate the string qualifier.
       */
      StrLoc(**qptr) = StrLoc(**qptr) + DiffPtrs(dest,source) + (uword)extra;
      }

   /*
    * Move the last clump.
    */
   while (source < cend)
      *dest++ = *source++;
   strfree = dest;
   }

/*
 * qlcmp - compare the location fields of two string qualifiers for qsort.
 */

static int qlcmp(dptr *q1, dptr *q2)
   {

#if IntBits == 16
   long l;
   l = (long)(DiffPtrs(StrLoc(**q1),StrLoc(**q2)));
   if (l < 0)
      return -1;
   else if (l > 0)
      return 1;
   else
      return 0;
#else                                   /* IntBits = 16 */
   return (int)(DiffPtrs(StrLoc(**q1),StrLoc(**q2)));
#endif                                  /* IntBits == 16 */

   }

/*
 * lowbit - the number of the lowest bit that is set in w, which is not 0.
 */
static int lowbit(uword w)
   {
#host #ifdef __GNUC__
   return __builtin_ctzll(w);
#host #else
   int n = 0;

   while (!(w & 0xff)) {
      w >>= 8;
      n += 8;
      }
   while (!(w & 1)) {
      w >>= 1;
      n++;
      }
   return n;
#host #endif
   }

/*
 * adjust - adjust pointers into block region br to where compact() will
 *  move the blocks.  (Phase II of garbage collection.)
 */

static void adjust(struct region *br)
   {
   register union block **nxtptr, **tptr;
   register uword bits;
   char *source, *dest = br->base;
   uword i, n = (uword)DiffPtrs(br->free, br->base) / LiveBits + 1;

   /*
    * Loop through the live blocks, in the order of their addresses.  The
    *  map says where each begins, so the others are never looked at.
    */
   for (i = 0; i < n; i++)
      for (bits = br->live[i]; bits != 0; bits &= bits - 1) {
         source = br->base + i * LiveBits + lowbit(bits) * WordSize;

         /*
          * The type field of source is a back pointer.  Traverse the
          *  chain of back pointers, changing each block location from
          *  source to dest.
          */
         nxtptr = (union block **)BlkType(source);
         while ((uword)nxtptr > MaxType) {
            tptr = nxtptr;
            nxtptr = (union block **) *nxtptr;
            *tptr = (union block *)dest;
            }
         BlkType(source) = (uword)nxtptr;
         dest += BlkSize(source);
         }
   }

/*
 * compact - compact good blocks in block region br. (Phase III of garbage
 *  collection.)
 */

static void compact(struct region *br)
   {
   register uword bits;
   register word size;
   char *source, *dest = br->base;
   uword i, n = (uword)DiffPtrs(br->free, br->base) / LiveBits + 1;

   /*
    * Loop through the live blocks as adjust() did.  Each is copied to the
    *  location pointed to by dest and dest is pointed past the end of the
    *  block, which is the location to place the next one.
    */
   for (i = 0; i < n; i++)
      for (bits = br->live[i]; bits != 0; bits &= bits - 1) {
         source = br->base + i * LiveBits + lowbit(bits) * WordSize;
         size = BlkSize(source);
         if (source != dest)
            mvc((uword)size, source, dest);
         dest += size;
         }

   /*
    * dest is the location of the next free block.  Now that compaction
    *  is complete, point the free pointer to that location.
    */
   br->free = dest;
   }

/*
 * mvc - move n bytes from src to dest
 *
 *      The algorithm is to copy the data (using memcpy) in the largest
 * chunks possible, which is the size of area of the source data not in
 * the destination area (ie non-overlapped area).  (Chunks are expected to
 * be fairly large.)
 */

static void mvc(uword n, register char *src, register char *dest)
   {
   register char *srcend, *destend;        /* end of data areas */
   word copy_size;                  /* of size copy_size */
   word left_over;         /* size of last chunk < copy_size */

   if (n == 0)
      return;

   srcend  = src + n;    /* point at byte after src data */
   destend = dest + n;   /* point at byte after dest area */

   if ((destend <= src) || (srcend <= dest))  /* not overlapping */
      memcpy(dest,src,n);

   else {                     /* overlapping data areas */
      if (dest < src) {
         /*
          * The move is from higher memory to lower memory.
          */
         copy_size = DiffPtrs(src,dest);

         /* now loop round copying copy_size chunks of data */

         do {
            memcpy(dest,src,copy_size);
            dest = src;
            src = src + copy_size;
            }
         while (DiffPtrs(srcend,src) > copy_size);

         left_over = DiffPtrs(srcend,src);

         /* copy final fragment of data - if there is one */

         if (left_over > 0)
            memcpy(dest,src,left_over);
         }

      else if (dest > src) {
         /*
          * The move is from lower memory to higher memory.
          */
         copy_size = DiffPtrs(destend,srcend);

         /* now loop round copying copy_size chunks of data */

         do {
            destend = srcend;
            srcend  = srcend - copy_size;
            memcpy(destend,srcend,copy_size);
            }
         while (DiffPtrs(srcend,src) > copy_size);

         left_over = DiffPtrs(srcend,src);

         /* copy intial fragment of data - if there is one */

         if (left_over > 0) memcpy(dest,src,left_over);
         }

      } /* end of overlapping data area code */

   /*
    *  Note that src == dest implies no action
    */
   }

#ifdef DeBugIconx
/*
 * descr - dump a descriptor.  Used only for debugging.
 */

void descr(dptr dp)
   {
   int i;

   fprintf(stderr,"%08lx: ",(long)dp);
   if (Qual(*dp))
      fprintf(stderr,"%15s","qualifier");

   else if (Var(*dp))
      fprintf(stderr,"%15s","variable");
   else {
      i =  Type(*dp);
      switch (i) {
         case T_Null:
            fprintf(stderr,"%15s","null");
            break;
         case T_Integer:
            fprintf(stderr,"%15s","integer");
            break;
         default:
            fprintf(stderr,"%15s",blkname[i]);
         }
      }
   fprintf(stderr," %08lx %08lx\n",(long)dp->dword,(long)IntVal(*dp));
   }

/*
 * blkdump - dump the allocated block region.  Used only for debugging.
 *   NOTE:  Not adapted for multiple regions.
 */

void blkdump()
   {
   register char *blk;
   register word type, size, fdesc;
   register dptr ndesc;

   fprintf(stderr,
      "\nDump of allocated block region.  base:%08lx free:%08lx max:%08lx\n",
         (long)blkbase,(long)blkfree,(long)blkend);
   fprintf(stderr,"  loc     type              size  contents\n");

   for (blk = blkbase; blk < blkfree; blk += BlkSize(blk)) {
      type = BlkType(blk);
      size = BlkSize(blk);
      fprintf(stderr," %08lx   %15s   %4ld\n",(long)blk,blkname[type],
         (long)size);
      if ((fdesc = firstd[type]) > 0)
         for (ndesc = (dptr)(blk + fdesc);
               ndesc < (dptr)(blk + size); ndesc++) {
            fprintf(stderr,"                                 ");
            descr(ndesc);
            }
      fprintf(stderr,"\n");
      }
   fprintf(stderr,"end of block region.\n");
   }
#endif                                  /* DeBugIconx */

/*
 * memorysize() - return physical or available memory, in bytes.
 *
 * memorysize() was originally done for physical memory only (available==0).
 * If available==1 it reports current memory available, instead.
 * It returns 0 if we don't know how to return the requested information
 * on this system.  A 32-bit build reports at most 1 GB available, a
 * quarter of its address space, whatever the machine has available.
 */
#if defined(MacOS) || defined(FreeBSD)
/*
 * sysctlvalue(name) - an integer sysctl of 4 or 8 bytes, or 0.
 */
static unsigned long sysctlvalue(char *name)
{
   unsigned int v4;                     /* 4 bytes on macOS */
   unsigned long v8;                    /* 8 */
   size_t len = sizeof(v8);

   if (sysctlbyname(name, &v8, &len, NULL, 0) != 0)
      return 0;
   if (len == sizeof(v4)) {
      memcpy(&v4, &v8, sizeof(v4));
      return v4;
      }
   return (len == sizeof(v8)) ? v8 : 0;
}
#endif                                  /* MacOS || FreeBSD */

static unsigned long long memoryquery(int available)
{
   FILE *f;
   char buf[80], *p, *fieldname;
   unsigned long long i;

#if UNIX

/*
 * Method #1: call sysctlbyname(). MacOS.
 * Todo: write autoconf rule, change to HAVE_SYSCTLBYNAME.
 * What is available is, as Linux's MemAvailable, the free pages and
 * those the system can take back at once: file cache and purgeable.
 * Without it the defaults that depend on it stay at their minimums;
 * a co-expression's C stack, for one, is then too small for graphics
 * libraries.
 */
#ifdef MacOS
   if (!available)
      return sysctlvalue("hw.memsize");
   else {
      unsigned long pages = sysctlvalue("vm.page_free_count") +
         sysctlvalue("vm.page_pageable_external_count") +
         sysctlvalue("vm.page_purgeable_count");
      return (unsigned long long)pages * sysctlvalue("vm.pagesize");
      }
#endif                                  /* MacOS */

/*
 * Method #2: call sysctlbyname(). FreeBSD, which has no /proc/meminfo.
 * Available memory is the free pages and
 * the inactive ones, which the system can take back at once.
 * configure defines FreeBSD for the other BSDs too, NetBSD among them,
 * which do not have these names, so the C compiler decides, and a value
 * of 0 goes on to the methods below.
 */
#ifdef FreeBSD
#host #if defined(__FreeBSD__) || defined(__DragonFly__)
   {
   unsigned long long n;
   if (!available)
      n = sysctlvalue("hw.physmem");
   else
      n = (unsigned long long)(sysctlvalue("vm.stats.vm.v_free_count") +
           sysctlvalue("vm.stats.vm.v_inactive_count")) *
         sysctlvalue("hw.pagesize");
   if (n > 0)
      return n;
   }
#host #endif
#endif                                  /* FreeBSD */

/*
 * Method #3: read /proc/meminfo. Linux.
 */
   fieldname = (available ? "MemAvailable: " : "MemTotal: ");

   if ((f = fopen("/proc/meminfo", "r")) != NULL) {
      while (fgets(buf, 80, f)) {
         if (!strncmp(fieldname, buf, strlen(fieldname))) {
            p = buf+strlen(fieldname);
            while (isspace(*p)) p++;
            i = strtoull(p, NULL, 10);
            while (isdigit(*p)) p++;
            while (isspace(*p)) p++;
            if (!strncmp(p, "kB",2)) i *= 1024;
            else if (!strncmp(p, "MB", 2)) i *= 1024 * 1024;
            fclose(f);
            return i;
            }
         }
      fclose(f);
      }

/*
 * Method #4: call sysconf(), where the system has these names (the
 * other BSDs, Solaris, Haiku).  The names come from the system headers, so the
 * tests must reach the C compiler.  On Linux _SC_AVPHYS_PAGES counts
 * only free pages, which is why /proc/meminfo comes first.
 */
#host #if defined(_SC_PHYS_PAGES) && defined(_SC_PAGE_SIZE)
   if (!available) {
      long n = sysconf(_SC_PHYS_PAGES), sz = sysconf(_SC_PAGE_SIZE);
      if (n > 0 && sz > 0)
         return (unsigned long long)n * sz;
      }
#host #endif
#host #if defined(_SC_AVPHYS_PAGES) && defined(_SC_PAGE_SIZE)
   if (available) {
      long n = sysconf(_SC_AVPHYS_PAGES), sz = sysconf(_SC_PAGE_SIZE);
      if (n > 0 && sz > 0)
         return (unsigned long long)n * sz;
      }
#host #endif

#endif                                  /* UNIX */

#if NT
   MEMORYSTATUSEX ms;
   ms.dwLength = sizeof(ms);
   GlobalMemoryStatusEx(&ms);
   return (available ? ms.ullAvailPhys : ms.ullTotalPhys);
#endif                                  /* NT */

   /*
    * Out of methods. Could try "top", but don't want to launch
    * external process during initialization.
    */
   return 0;
}



unsigned long long memorysize(int available)
{
   unsigned long long n = memoryquery(available);
#if WordBits == 32
   unsigned long long most = (unsigned long long)1 << 30;
   if (available && n > most)
      n = most;
#endif                                  /* WordBits == 32 */
   return n;
}

unsigned long long physicalmemorysize()
{
return memorysize(0);
}


#ifdef VerifyHeap

/*
 * ---------------------------------------------------------------------
 * Heap verification
 */

#passthru #define ELEMENTS(A) (sizeof((A))/sizeof((A)[0]))
#passthru #define HIGHEST(A)  (ELEMENTS((A))-1)

/*
 * A circular buffer of messages
 */
typedef char vlogmessage[64];
#ifdef VRFY_LOGSIZE
static vlogmessage vlog[VRFY_LOGSIZE];
#else
static vlogmessage vlog[2000];
#endif                                  /* VRFY_LOGSIZE */
static int vlogNext;

/* Insert a (formatted) message into the log buffer with parameters */
void vrfyLog(const char *fmt, ...)
{
  va_list args;
  va_start(args, fmt);
  (void) vsnprintf((char *)&vlog[vlogNext], sizeof(vlogmessage), fmt, args);
  va_end(args);
  if (++vlogNext > HIGHEST(vlog)) {vlogNext = 0;}
}

/* May be called from the debugger to output the log
 * (Using lldb) expr vrfyPrintLog(0)  --- print the entire log
 * (Using gdb)  p vrfyPrintLog(10)    --- print the last 10 messages
 */
void vrfyPrintLog(int nmess)
{
  int m, n;

  if (nmess == 0) { /* Print the lot */
    nmess = ELEMENTS(vlog);
    m = vlogNext;
  } else { /* print the latest */
    if (nmess < 0 ) nmess = -nmess;
    m = vlogNext - nmess;
    if (m < 0) m += ELEMENTS(vlog);
  }

  for (n = 1; n <= nmess; ++n) {
    if (vlog[m][0] != '\0') fprintf(stdout, "[%6d] %s\n", m, vlog[m]);
    if (++m > HIGHEST(vlog)) {m = 0;}
  }
}

/* Use this when continuing is not an option */
static void vrfyCrash(const char *fmt, ...)
{
  va_list args;
  va_start(args, fmt);
  (void) vsnprintf((char *)&vlog[vlogNext], sizeof(vlogmessage), fmt, args);
  va_end(args);
  if (++vlogNext > HIGHEST(vlog)) {vlogNext = 0;}

  /* gcc and clang define __GNUC__ */
#passthru #if defined(__GNUC__)
  do { __builtin_trap(); } while (1);
#passthru #else
  /*
   * put something here that your compiler will accept
   * (surrounded by appropriate #ifdefs) to force a program crash.
   */
  do { __builtin_trap(); } while (1);
#passthru #endif                   /* __GNUC__ */
}

#define PRE_GC  0
#define IN_GC   1
#define POST_GC 2

/* An arbitrary check for an implausible (but non zero) pointer */
#define BAD_PTR(p) ((p) && (10000 > (intptr_t)(p)))

static int vrfyPhase = PRE_GC;
/*
 * Bit significant verification flags. May be set by the debugger
 * or by the environment variable VRFY
 *   Set to -1 to enable all verification checks
 *   Set to -2 to enable all checks but suppress some logging
 *   For other values, (for example) if ( 1 << T_Table) is set, then
 *      tables will be verified; if (1 << T_Set) is clear then
 *      sets will not be verified; and so on.
 */
long vrfy = 0;
long vrfyOpCtrl = 0;            /* As for vrfy but controls "is verified" messages */

long vrfyStarts = 0;
long vrfyEnds = 0;

static void vrfyCheckPhase(int expected)
{
  if (vrfyPhase != expected) {
    vrfyCrash("GC phase is %ld, should be %ld", vrfyPhase, expected);
  }
}

static void vrfySetPhase(int expected, int new)
{
  vrfyCheckPhase(expected);
  vrfyPhase = new;
  /* If no detailed checks are being made don't log the GC phase */
  if (0 != (vrfy << ((8 * sizeof(vrfy)) - MaxType))) vrfyLog("GC Phase = %ld", vrfyPhase);
}

static void vrfyStart()
{
  if (vrfy == 0) return;
  /*
   * Make a log entry showing the Unicon file and line number that caused this GC.
   */
  {
    vlogmessage fl;
#if COMPILER
#else
    CURTSTATE();
#endif                     /* COMPILER */
    /*
     * We have a limited capacity for each message, so make sure it fits by
     * allowing 5 chars for the line number and the remainder for the file name.
     * Using length specifiers would be good, but they aren't in C99 so we'll
     * have to make do with snprintf and literal length specs.
     *
     * 57 + 5 = 62 which leaves room for " " and "\0"
     * The moral of this story is "Don't have file names longer than 57 characters
     * and don't have Unicon source files longer than 99999 lines".
     */
    snprintf(fl, sizeof(vlogmessage), "%.57s %.5d",
#if COMPILER
             file_name, line_num
#else
             findfile(curtstate->c->es_ipc.opnd),
             findline(curtstate->c->es_ipc.opnd)
#endif                     /* COMPILER */
             );

    vrfyLog("%.64s",fl);

   }
  ++vrfyStarts;
  vrfyRegion(PRE_GC);
  vrfySetPhase(PRE_GC, IN_GC);
}

static void vrfyEnd()
{
  if (vrfy == 0) return;
  vrfySetPhase(IN_GC, POST_GC);
  vrfyRegion(POST_GC);
  vrfySetPhase(POST_GC, PRE_GC); /* Set things up for next time around */
  ++vrfyEnds;
}

#if !COMPILER
/* May be called from the debugger to get a listing of where the heaps are */
void vrfyPrintRegions()
{
  CURTSTATE_AND_CE();
  /* Summarise the regions, provided we are not still initialising */
  if (sp != NULL)
    {
      struct region *br = curblock;
      struct region *pbr;

      fprintf(stdout, "Current region (%p): base %p free %p end %p size %ld\n",
              br, br->base, br->free, br->end, br->size);

      pbr = curblock; br = pbr->prev;
      if (br) {
        fprintf(stdout, "prev chain\n");
        while (br) {
          if BAD_PTR(br) {
              fprintf(stdout, "Bad Pointer = %p -> %p\n", pbr, br);
              break;
            }
          fprintf(stdout, "region %p: base %p free %p end %p size %ld\n",
                  br, br->base, br->free, br->end, br->size);
          pbr = br; br = br->prev;
        }
      }

      pbr = curblock; br = pbr->next;
      if (br) {
        fprintf(stdout, "next chain\n");
        while (br) {
          if BAD_PTR(br) {
              fprintf(stdout, "Bad Pointer = %p -> %p\n", pbr, br);
              break;
            }
          fprintf(stdout, "region %p: base %p free %p end %p size %ld\n",
                  br, br->base, br->free, br->end, br->size);
          pbr = br; br = br->next;
        }
      }

#ifdef Concurrent
      pbr = curblock; br = pbr->Tprev;
      if (br) {
        fprintf(stdout, "Tprev chain\n");
        while (br) {
          if BAD_PTR(br) {
              fprintf(stdout, "Bad Pointer = %p -> %p", pbr, br);
              break;
            }
          fprintf(stdout, "region %p: base %p free %p end %p size %ld\n",
                  br, br->base, br->free, br->end, br->size);
          pbr = br; br = br->Tprev;
        }
      }

      pbr = curblock; br = pbr->Tnext;
      if (br) {
        fprintf(stdout, "Tnext chain\n");
        while (br) {
          if BAD_PTR(br) {
              fprintf(stdout, "Bad Pointer = %p -> %p\n", pbr, br);
              break;
            }
          fprintf(stdout, "region %p: base %p free %p end %p size %ld\n",
                  br, br->base, br->free, br->end, br->size);
          pbr = br; br = br->Tnext;
        }
      }


#endif                /* Concurrent */
      pbr = curblock; br = pbr->Gprev;
      if (br) {
        fprintf(stdout, "Gprev chain\n");
        while (br) {
          if BAD_PTR(br) {
              fprintf(stdout, "Bad Pointer = %p -> %p\n", pbr, br);
              break;
            }
          fprintf(stdout, "region %p: base %p free %p end %p size %ld\n",
                  br, br->base, br->free, br->end, br->size);
          pbr = br; br = br->Gprev;
        }
      }

      pbr = curblock; br = pbr->Gnext;
      if (br) {
        fprintf(stdout, "Gnext chain\n");
        while (br) {
          if BAD_PTR(br) {
              fprintf(stdout, "Bad Pointer = %p -> %p\n", pbr, br);
              break;
            }
          fprintf(stdout, "region %p: base %p free %p end %p size %ld\n",
                  br, br->base, br->free, br->end, br->size);
          pbr = br; br = br->Gnext;
        }
      }
    } else {
    fprintf(stdout, "Still initialising\n");
  }
}

/* Pure lazyness -- print file and line number (in the debugger) */
void vrfyFL()
{
  CURTSTATE();
  fprintf(stdout, "File: %s Line: %d\n",
          findfile(curtstate->c->es_ipc.opnd),
          findline(curtstate->c->es_ipc.opnd));
}
#endif                     /* !COMPILER */

static void vrfyRegion(int expected)
{
  vrfyCheckPhase(expected);

  /* It's impractical to check the region during a garbage collection */
  if (vrfyPhase != IN_GC) {
    CURTSTATE_AND_CE();
#if !COMPILER
    /* check the region, provided we are not still initialising */
    if (sp != NULL)
#endif                    /* !COMPILER */
      {
        struct region *br = curblock;

        if ((br->base + br->size) < br->end
            ||(br->free < br->base)
            ||(br->free > br->end)) {
          vrfyCrash("Current region is corrupted");
        }

        /*
         * Check the chains to other regions for plausibility.
         * Minimise the log output if no detailed checks are being made. In that case
         * the log buffer will only contain the Unicon file and line number that caused a GC.
         * If the output of vrfyPrintLog() is captured, a simple Unicon program will display
         * the locations that are most frequently the cause of GC.
         */
        if (br->prev) {
          if (0 != (vrfy << ((8 * sizeof(vrfy)) - MaxType))) vrfyLog("Checking region prev chain");
          while (br->prev) {
            if BAD_PTR(br->prev) {
                vrfyCrash("Bad Pointer = %p -> %p", br, br->prev);
              }
            br = br->prev;
          }
        }

        br = curblock;
        if (br->next) {
          if (0 != (vrfy << ((8 * sizeof(vrfy)) - MaxType))) vrfyLog("Checking region next chain");
          while (br->next) {
            if BAD_PTR(br->next) {
                vrfyCrash("Bad Pointer = %p -> %p", br, br->next);
              }
            br = br->next;
          }
        }
#ifdef Concurrent
        br = curblock;
        if (br->Tprev) {
          if (0 != (vrfy << ((8 * sizeof(vrfy)) - MaxType))) vrfyLog("Checking region Tprev chain");
          while (br->Tprev) {
            if BAD_PTR(br->Tprev) {
                vrfyCrash("Bad Pointer = %p -> %p", br, br->Tprev);
              }
            br = br->Tprev;
          }
        }
        br = curblock;
        if (br->Tnext) {
          if (0 != (vrfy << ((8 * sizeof(vrfy)) - MaxType))) vrfyLog("Checking region Tnext chain");
          while (br->Tnext) {
            if BAD_PTR(br->Tnext) {
                vrfyCrash("Bad Pointer = %p -> %p", br, br->Tnext);
              }
            br = br->Tnext;
          }
        }
#endif                /* Concurrent */
        br = curblock;
        if (br->Gprev) {
          if (0 != (vrfy << ((8 * sizeof(vrfy)) - MaxType))) vrfyLog("Checking region Gprev chain");
          while (br->Gprev) {
            if BAD_PTR(br->Gprev) {
                vrfyCrash("Bad Pointer = %p -> %p", br, br->Gprev);
              }
            br = br->Gprev;
          }
        }
        br = curblock;
        if (br->Gnext) {
          if (0 != (vrfy << ((8 * sizeof(vrfy) - MaxType)))) vrfyLog("Checking region Gnext chain");
          while (br->Gnext) {
            if BAD_PTR(br->Gnext) {
                vrfyCrash("Bad Pointer = %p -> %p", br, br->Gnext);
              }
            br = br->Gnext;
          }
        }
      } /* End of pointer chain checking */

    /*
     * Check all the blocks in the current region
     *
     * If POST_GC all checks are safe, but PRE_GC only the contents of the
     * current heap may be relied on: what might happen is a non-live block
     * might point to (non-live) data in another heap and that space might have
     * already been reused (invalidating its contents). Because the block in
     * _this_ heap isn't live, the GC for the other heap won't have adjusted
     * the pointer in this heap.
     */
    {
      char *blk = curblock->base;

      while (blk < curblock->free) {
        union block *b = (union block *)blk;

        /*
         * If environment var $VRFY = -1 all checks are enabled (and so is this
         * log entry). But it generates a *lot* of entries, sometimes making it
         * difficult to see what has been going on. To suppress this entry,
         * but keep all the checks enabled, set $VRFY to -2
         */
        if (vrfy & 0x01) {
          vrfyLog("Block Addr = %p type = %ld", b, BlkType(b));
        }
        switch(BlkType(b))
          {
          default:
            vrfyCrash("Bad block type at %p", b);

          case T_Null:          /* null value */
            vrfyCrash("Null object? at %p", b);
          case T_Integer:   /* integer */
            vrfyCrash("Integer? at %p", b);
#ifdef LargeInts
          case T_Lrgint: break; /* long integer */
#endif                  /* LargeInts */
          case T_Real: break;   /* real number */
          case T_Cset: break;   /* cset */
          case T_File: {        /* file */
            vrfy_File(&b->File); break;
          }
          case T_Proc:          /* procedure */
            vrfyCrash("Proc? at %p", b);
          case T_Record: {      /* record */
            vrfy_Record(&b->Record); break;
          }
          case T_List: {        /* list header */
            vrfy_List(&b->List); break;
          }
          case T_Lelem: {       /* list element */
            vrfy_Lelem(&b->Lelem); break;
          }
          case T_Set: {          /* set header */
            vrfy_Set(&b->Set); break;
          }
          case T_Selem: {       /* set element */
            vrfy_Selem(&b->Selem); break;
          }
          case T_Table: {        /* table header */
            vrfy_Table(&b->Table); break;
          }
          case T_Telem: {       /* table element */
            vrfy_Telem(&b->Telem); break;
          }
          case T_Tvtbl: {       /* table element trapped variable */
            vrfy_Tvtbl(&b->Tvtbl); break;
          }
          case T_Slots: {       /* set/table hash slots */
            vrfy_Slots(&b->Slots); break;
          }
          case T_Tvsubs: break; /* substring trapped variable */
          case T_Refresh: break; /* refresh block */
          case T_Coexpr:         /* co-expression */
            vrfyCrash("Coexpr? at %p", b);
          case T_External: break; /* external block */
          case T_Kywdint:         /* integer keyword */
            vrfyCrash("Kywdint? at %p", b);
          case T_Kywdpos:      /* keyword &pos */
            vrfyCrash("&pos? at %p", b);
          case T_Kywdsubj:      /* keyword &subject */
            vrfyCrash("&subj? at %p", b);
          case T_Kywdwin:       /* keyword &window */
            vrfyCrash("&window? at %p", b);
          case T_Kywdstr:       /* string keyword */
            vrfyCrash("string keyword? at %p", b);
          case T_Kywdevent:     /* keyword &eventsource, etc. */
            vrfyCrash("&eventsource? at %p", b);
#ifdef PatternType
          case T_Pattern: break; /* pattern header */
          case T_Pelem: break;   /* pattern element */
#endif                  /* PatternType */
          case T_Tvmonitored: break; /* Monitored trapped variable */
#ifdef Arrays
          case T_Intarray: {    /* integer array */
            vrfy_Intarray(&b->Intarray); break;
          }
          case T_Realarray: {   /* real array */
            vrfy_Realarray(&b->Realarray); break;
          }
#endif                  /* Arrays */
          case T_Cons: {              /* generic link list element */
            vrfy_Cons((struct b_cons *)b); break;
          }
          }
        blk += BlkSize(blk);
      }
    }
  }
}

#ifdef Arrays
static void vrfy_Intarray(struct b_intarray *b)
{
  if ((vrfy & (1<<T_Intarray)) == 0) { return;}
  else {
    if (BAD_PTR(b->listp) || BAD_PTR(b->dims)) {
      vrfyCrash("Intarray at %p: bad ptr", b);
    } else if (b->listp == NULL) {
      /* allocating its header, in alclisthdr(), has set off a collection */
      if (vrfyOpCtrl & (1<<T_Intarray)) vrfyLog("Intarray at %p: no header", b);
    } else if (vrfyPhase == POST_GC) {
      if (BlkType(b->listp) != T_List) {
        vrfyCrash("Intarray at %p, bad hdr pointer (%p)",
                  b, b->listp);
      } else {
        struct b_list *hdr = &(b->listp->List);
        word blksize;
        if (&(hdr->listhead->Intarray) != b) {
        vrfyCrash("Intarray at %p: hdr (%p) bad head ptr (%p)",
                  b, b->listp, hdr->listhead);
        }
        blksize = arraybytes(T_Intarray, b->elkind, hdr->size);
        if (b->blksize != blksize) {
          vrfyCrash("Intarray at %p: wrong size (%ld) should be %ld",
                    b, b->blksize, blksize);
        }
      }
      if (vrfyOpCtrl & (1<<T_Intarray)) vrfyLog("Intarray at %p verified", b);
    }
  }
}

static void vrfy_Realarray(struct b_realarray *b)
{
  if ((vrfy & (1<<T_Realarray)) == 0) { return;}
  else {
    if (BAD_PTR(b->listp) || BAD_PTR(b->dims)) {
      vrfyCrash("Realarray at %p: bad ptr", b);
    } else if (b->listp == NULL) {
      /* allocating its header, in alclisthdr(), has set off a collection */
      if (vrfyOpCtrl & (1<<T_Realarray)) vrfyLog("Realarray at %p: no header", b);
    } else if (vrfyPhase == POST_GC) {
      if (BlkType(b->listp) != T_List) {
        vrfyCrash("Realarray at %p, bad hdr pointer (%p)",
                  b, b->listp);
      } else {
        struct b_list *hdr = &(b->listp->List);
        word blksize;
        if (&(hdr->listhead->Realarray) != b) {
          vrfyCrash("Realarray at %p: hdr (%p) bad head ptr (%p)",
                    b, b->listp, hdr->listhead);
        }
        blksize = arraybytes(T_Realarray, b->elkind, hdr->size);
        if (b->blksize != blksize) {
          vrfyCrash("Realarray at %p: wrong size (%ld) should be %ld",
                    b, b->blksize, blksize);
        }
      }
      if (vrfyOpCtrl & (1<<T_Realarray)) vrfyLog("Realarray at %p verified", b);
    }
  }
}
#endif                                  /* Arrays */

static void vrfy_File(struct b_file *b)
{
  if ((vrfy & (1<<T_File)) == 0) { return;}
  else {
    /*
     * It would be nice to check the file pointer, but the possibility
     * of int-based file descriptors makes that a non-runner.
     */

    if (!Qual(b->fname)) {
      vrfyCrash("File at %p: file name must be a Qualifier", b);
    } else { /* Look for "impossible" combinations of file status bits */
      word status = b->status;
      if (((status & (Fs_Create | Fs_Append)) == (Fs_Create | Fs_Append))
          || ((status & (Fs_Write | Fs_Append)) == Fs_Append)
          || ((status & (Fs_Write | Fs_Create)) == Fs_Create)
          || ((status & (Fs_Pipe | Fs_Directory)) == (Fs_Pipe | Fs_Directory))
          || ((status & (Fs_Untrans | Fs_Directory)) == (Fs_Untrans | Fs_Directory))
          || ((status & (Fs_Write | Fs_Directory)) == (Fs_Write | Fs_Directory))
          || ((status & (Fs_Read | Fs_Reading)) == Fs_Reading)
          || ((status & (Fs_Write | Fs_Writing)) == Fs_Writing)
#ifdef PosixFns
          || ((status & (Fs_Buff | Fs_Unbuf)) == (Fs_Buff | Fs_Unbuf))
          || ((status & (Fs_Socket | Fs_Directory)) == (Fs_Socket | Fs_Directory))
          || ((status & (Fs_BPipe | Fs_Directory)) == (Fs_BPipe | Fs_Directory))
#endif                                  /* PosixFns */
          ) {
        vrfyCrash("File at %p: bogus status value (0x%lx)", b, status);
      }
    }
  }
}

static void vrfy_Cons(struct b_cons *b)
{
  if ((vrfy & (1<<T_Cons)) == 0) { return;}
  else {
    if (BAD_PTR(b->data)) vrfyCrash("Cons at %p: bad data ptr", b);
    if (BAD_PTR(b->next)) vrfyCrash("Cons at %p: bad next ptr", b);
  }
}

static void vrfy_Record(struct b_record *b)
{
  if ((vrfy & (1<<T_Record)) == 0) { return;}
  else {
    if ((b->recdesc == NULL) || (BAD_PTR(b->recdesc))) {
      vrfyCrash("Rec at %p: bad record constructor", b);
    } else if (vrfyPhase == POST_GC) {
      /* Record constructors are procedure blocks in disguise */
      struct b_proc *rc = &(b->recdesc->Proc);

      if (!Qual(rc->recname)) {
        vrfyCrash("Rec at %p: constructor (%p) recname must be a Qualifier",
                  b, rc);
      } else {
        word fields = rc->nfields;
        if (fields < 0) {
          vrfyCrash("Rec at %p: constructor (%p) fields (%ld) < 0",
                    b, rc, fields);
        } else {
          if (b->blksize != (sizeof(struct b_record)
                             + (fields - 1) * sizeof(b->fields))) {
            vrfyCrash("Rec at %p: size(%d) inconsistent with nfields (%ld)",
                      b, b->blksize, fields);
          } else {
            word nf = 0;
            while (nf < fields) {
              if (!Qual(rc->lnames[nf])) {
                vrfyCrash("Rec at %p: constructor (%p) field %ld must be a Qualifier",
                          b, rc, nf);
              }
              nf +=1;
            }
          }
        }
      }
      if (vrfyOpCtrl & (1<<T_Record)) vrfyLog("Record at %p (%ld) verified", b, b->id);
    } /* post-GC checks */
  }
}

static void vrfy_List(struct b_list *b)
{
  if ((vrfy & (1<<T_List)) == 0) { return;}
  else {
    if ((b->listhead == NULL) || BAD_PTR(b->listhead)) {
      vrfyCrash("List at %p: Bad head ptr", b);
    } else if (BAD_PTR(b->listtail)) {
      vrfyCrash("List at %p: Bad tail ptr", b);
    } else if (vrfyPhase == POST_GC) {
      if (BlkType(b->listhead) == T_Lelem) {
        if ((b->listtail == NULL) || (BlkType(b->listtail) != T_Lelem)) {
          vrfyCrash("List at %p: tail ptr not list element", b);
        } else {
          struct b_lelem *el = &b->listhead->Lelem;

          if ((el->listprev == NULL) || (&el->listprev->List != b )){
            vrfyCrash("List at %p: 1st elem at %p back ptr not hdr", b, el);
          }
          if (&(el->listnext->List) == b) { /* Only one Lelem */
            if (el->nused != b-> size) {
              vrfyCrash("List at %p, elements (%ld) != size (%ld)",
                        b, el->nused, b->size);
            }
          } else {
            struct b_lelem *nel;
            word elements = 0;

            while (&(el->listnext->List) != b) {
              nel = &el->listnext->Lelem;
              if ((nel == NULL) || BAD_PTR(nel)) {
                vrfyCrash("List at %p, Bad next Lelem ptr at %p", b, el);
              }
              if (&nel->listprev->Lelem != el) {
                vrfyCrash("List at %p, Broken chain at %p <-> %p", b, el, nel);
              }
              if ((elements += el->nused) > b->size) {
                vrfyCrash("List at %p: too many elements (%ld < %ld)",
                          b, b->size, elements);
              }
              el = nel;
            } /* end of lelem chain checking */
            if ((elements += el->nused) != b->size) {
              vrfyCrash("List at %p: elements (%ld) != %ld",
                        b, elements, b->size);
            }
          }
        }
      } else { /* Not a list: Check for array */
        if ((BlkType(b->listhead) != T_Intarray) &&
            (BlkType(b->listhead) != T_Realarray) ) {
          vrfyCrash("List at %p: head ptr not array or list", b);
        } else {
          if (b->listtail != NULL) {
            vrfyCrash("List at %p: array tail ptr should be null", b);
          } else {
            struct b_intarray *el = &b->listhead->Intarray;
            if (&(el->listp->List) != b) {
              vrfyCrash("Array at %p: Bad array back ptr at %p", b, el);
            }
          }
        }
      }
      if (vrfyOpCtrl & (1<<T_List)) vrfyLog("List at %p (%ld) verified", b, b->id);
   } /* Post-GC checks */
  }
}

static void vrfy_Lelem(struct b_lelem *b)
{
  if ((vrfy & (1<<T_Lelem)) == 0) { return;}
  else {
#if 0
    /* nslots can be smaller than MinListSlots (in the limit, can be 0) */
    if (b->nslots < MinListSlots) {
      vrfyCrash("Lelem at %p: bad nslots (%ld < %d)",
                b, b->nslots, MinListSlots);
    }
#endif                  /* 0 */
#ifdef MaxListSlots
    if (b->nslots > MaxListSlots) {
      vrfyCrash("Lelem at %p: bad slots (%ld > %d)",
                b, b->nslots, MaxListSlots);
    }
#endif                                  /* MaxListSlots */
    if (b->nused > b->nslots) {
      vrfyCrash("Lelem at %p: bad used slots (%ld > %ld)",
                b, b->nused, b->nslots);
    }
    if ((b->first < 0) ||
        ((b->nslots > 0) && (b->first >= b->nslots))) {
      vrfyCrash("Lelem at %p: bad first slot (%ld)", b, b->first);
    }
    if (b->blksize != (sizeof(struct b_lelem) - sizeof(b->lslots[0]) +
                       (sizeof(b->lslots[0])*b->nslots))) {
      vrfyCrash("Lelem at %p: bad block size (%ld)", b, b->blksize);
    }
  }
}

static void vrfy_Set(struct b_set *b)
{

  if ((vrfy & (1<<T_Set)) == 0) { return;}
  else {
    int seg;
    CURTSTATE();

    for (seg = 0; seg < ELEMENTS(b->hdir); ++seg) {
      struct b_slots *slots = b->hdir[seg];
      int seg1;

      if (slots != NULL) {
        if (BAD_PTR(slots)) {
          vrfyCrash("Set at %p: bad slots ptr (%ld)", b, seg);
        }
        if ((vrfyPhase == POST_GC) || InRange(blkbase,slots,blkfree)) {
          if (BlkType(slots) != T_Slots) {
            vrfyCrash("Set at %p: hdir[%ld] not slots", b, seg);
          }
        }
        for (seg1 = seg+1; seg1 < ELEMENTS(b->hdir); ++seg1) {
          if (slots == b->hdir[seg1]) {
            vrfyCrash("Set at %p: hdir[%ld] = hdir[%ld]", b, seg, seg1);
          }
        }
      }
    }
  }
}

static void vrfy_Tvtbl(struct b_tvtbl *b)
{
  if ((vrfy & (1<<T_Tvtbl)) == 0) { return; }
  else {
    struct b_table *tbl = &(b->clink->Table);
    if ((tbl == NULL) | BAD_PTR(tbl)) {
      vrfyCrash("Tvtbl at %p: bad link ptr %p", b, tbl);
    }
    if (vrfyPhase == POST_GC) {
      if (BlkType(tbl) != T_Table) {
        vrfyCrash("Tvtbl at %p does not point to a table (%p -> %ld)",
                  b, tbl, BlkType(tbl));
      }
    }
  }
}

static void vrfy_Table(struct b_table *b)
{
  if ((vrfy & (1<<T_Table)) == 0) { return; }
  else {
    int seg;
    CURTSTATE();

    for (seg = 0; seg < ELEMENTS(b->hdir); ++seg) {
      struct b_slots *slots = b->hdir[seg];
      int seg1;

      if (slots != NULL) {
        if (BAD_PTR(slots)) {
          vrfyCrash("Table at %p: bad slots ptr (%ld)", b, seg);
        }
        if ((vrfyPhase == POST_GC) || InRange(blkbase,slots,blkfree)) {
          if (BlkType(slots) != T_Slots) {
            vrfyCrash("Table at %p: hdir[%ld] not slots", b, seg);
          }
        }
        for (seg1 = seg+1; seg1 < ELEMENTS(b->hdir); ++seg1) {
          if (slots == b->hdir[seg1]) {
            vrfyCrash("Table at %p: hdir[%ld] = hdir[%ld]", b, seg, seg1);
          }
        }
      }
    }

    if (vrfyPhase == POST_GC) {
      /* After a GC, this table is potentially live (otherwise it would have
       * been 'collected'), so every hash chain must be terminated by a pointer
       * back to this table header. If not, bad things might happen.
       */
      long members = b->size;
      for (seg = 0; seg < ELEMENTS(b->hdir); ++seg) {
        struct b_slots *slots = b->hdir[seg];
        uword n;

        if (slots != NULL) {
          for (n = 0; n < segsize[seg]; ++n) {
            struct b_telem *te = &slots->hslots[n]->Telem;
            while ((struct b_table *)te != b) {
              if ((te == NULL) || BAD_PTR(te)) {
                vrfyCrash("Table at %p, Bad chain (seg %ld slot %u)",
                          b, seg, n);
              }
              if (BlkType(te) != T_Telem) {
                vrfyCrash("Table at %p, Bad element (seg %ld slot %u)",
                          b, seg, n);
              }
              if (--members < 0) { /* Perhaps a loop in the chain */
                vrfyCrash("Table at %p: hash chain loop? (at [%ld,%u])",
                          b, seg, n);
              }
              te = &te->clink->Telem;
            } /* end of chain for this slot */
          }
        }/* end of slots for this bucket */
      } /* end of hash buckets */
      if (members > 0) {
        vrfyCrash("Table at %p: %ld unaccounted members", b, members);
      }
      if (vrfyOpCtrl & (1<<T_Table)) vrfyLog("Table at %p (%ld) verified", b, b->id);
    }

  }
}

/* Only call this version of vrfy_Table if you *know* the table is live */
void vrfy_Live_Table(struct b_table *b)
{
  if ((vrfy & (1<<T_Table)) == 0) { return; }
  else {
    int seg;
    long members = b->size;

    for (seg = 0; seg < ELEMENTS(b->hdir); ++seg) {
      struct b_slots *slots = b->hdir[seg];
      int seg1;

      if (slots != NULL) {
        if (BAD_PTR(slots)) {
          vrfyCrash("Table at %p: bad slots ptr (%ld)", b, seg);
        }
        if (BlkType(slots) != T_Slots) {
          vrfyCrash("Table at %p: hdir[%ld] not slots", b, seg);
        }
        for (seg1 = seg+1; seg1 < ELEMENTS(b->hdir); ++seg1) {
          if (slots == b->hdir[seg1]) {
            vrfyCrash("Table at %p: hdir[%ld] = hdir[%ld]", b, seg, seg1);
          }
        }
      }
    }

    for (seg = 0; seg < ELEMENTS(b->hdir); ++seg) {
      struct b_slots *slots = b->hdir[seg];
      uword n;

      if (slots != NULL) {
        for (n = 0; n < segsize[seg]; ++n) {
          struct b_telem *te = &slots->hslots[n]->Telem;
          while ((struct b_table *)te != b) {
            if ((te == NULL) || BAD_PTR(te)) {
              vrfyCrash("Table at %p, Bad chain (seg %ld slot %u)",
                        b, seg, n);
            }
            if (BlkType(te) != T_Telem) {
              vrfyCrash("Table at %p, Bad element (seg %ld slot %u)",
                        b, seg, n);
            }
            if (--members < 0) { /* Perhaps a loop in the chain */
              vrfyCrash("Table at %p: hash chain loop? (at [%ld,%u])",
                        b, seg, n);
            }
            te = &te->clink->Telem;
          } /* end of chain for this slot */
        }
      }/* end of slots for this bucket */
    } /* end of hash buckets */
    if (members > 0) {
      vrfyCrash("Table at %p (%ld): %ld unaccounted members", b, b->id, members);
    }
    if (vrfyOpCtrl & (1<<T_Table)) vrfyLog("Table at %p (%ld) verified", b, b->id);
  }


}

static void vrfy_Selem(struct b_selem *b)
{
  if ((vrfy & (1<<T_Selem)) == 0) return;

  if (BAD_PTR(b->clink)) {
    vrfyCrash("Bad Hash chain %p -> %p", b, b->clink);
  }
}

static void vrfy_Telem(struct b_telem *b)
{
  if ((vrfy & (1<<T_Telem)) == 0) return;

  if (BAD_PTR(b->clink)) {
    vrfyCrash("Bad Hash chain %p -> %p", b, b->clink);
  }
}

static void vrfy_Slots(struct b_slots *b)
{
  if ((vrfy & (1<<T_Slots)) == 0) { return;}
  else {
    int nslots = HSlots + (b->blksize - (sizeof(struct b_slots)))/sizeof(b->hslots[0]);
    int slot;
    CURTSTATE();

    for (slot = 0; slot < nslots; ++slot) {
      union block *el = b->hslots[slot];
      int slot1;

      if (el != NULL) {
        if (BAD_PTR(el)) {
          vrfyCrash("Slots at %p: bad element ptr (%ld)", b, slot);
        } else {  /* Check contents if after GC */
          if (vrfyPhase == POST_GC) {
            word bt = BlkType(el);
            if (!((bt==T_Table) || (bt==T_Telem) || (bt==T_Selem))) {
              vrfyCrash("Slots at %p: hslots[%ld] bad element type (0x%lx)", b, slot, bt);
            }

            /* Todo: follow clink chain */
          }
        }

        /* Check for duplicate slots */
        for (slot1 = slot+1; slot1 < nslots; ++slot1) {
          if (el == b->hslots[slot1]) {
            if ((vrfyPhase == POST_GC) || InRange(blkbase,el,blkfree)) {
              if (BlkType(el) != T_Table) {
                vrfyCrash("Bad Slots at %p: hslots[%ld] = hslots[%ld]", b, slot, slot1);
              }
            }
          }
        } /* End of checking for duplicate slots */
      } /* el != NULL */
    }
  }
}

#endif                  /* VerifyHeap */

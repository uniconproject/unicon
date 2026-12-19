#include "../h/gsupport.h"
#include "ctrans.h"
#include "csym.h"
#include "ctree.h"
#include "ctoken.h"
#include "cglobals.h"
#include "ccode.h"
#include "cproto.h"
#include "tv.h"

#define AuraSet(ent,n) ((ent)->aura = (n))
#define IsOnesVect(t) ((t)->ent == anytyp)
#define IsZeroVect(t) ((t)->ent == rttyp || (t)->ent == zerotyp)
#define MemCmp memcmp
#define MemCpy memcpy
#define MemEqu(p,q,n) (memcmp((p),(q),(n))==0)
#define MemSet memset
#define MaxTvBkts (1 << 24)             /* stop growing the table here */
#define BitsPoolBytes (16 << 20)          /* bytes of bit vectors in a pool */
#if (IntBits == VordBits)
#define NumIntsToNumVords(n) (n)
#else
#define NumIntsToNumVords(n) ((n)<<1)
#endif /* IntBits == VordBits */

static int n_tvtbl_bkts = 0;
static int n_tvtbl_ents = 0;   /* number of vectors in the table */
static int n_tvs_per_pool = 0; /*n_tvpool_size*/
static int n_ents_per_pool = 0; /*n_entpool_size*/
static int n_vects_per_pool = 0; /*n_bitspool_size*/
static int n_auras_per_pool = 0; /*n_aurapool_size*/

static int n_vect_bytes = 0;
static int n_rttyp_bits = 0;
static int n_rttyp_vords = 0;
static int n_icntyp_bits = 0;
static int n_icntyp_vords = 0;
static int n_intrtyp_bits = 0;
static int n_intrtyp_vords = 0;

/*
 * buffer for tv_rng_get results
 */
static unsigned int * rng_buf = 0;
/*
 * mask for non-var types in last vord of type vector
 */
static vord val_mask = (vord)0;
/*
 * this stuff is visible outside this module
 * so that we can use it for reporting metrics
 */
int tv_nalcs = 0;
ull tv_mrg_id = 0;          /* the current series of merges, see tv.h */
unsigned hash_mask = 0;
unsigned hash_upper = 0;
unsigned hash_upper_shr = 0;
unsigned hash_shifts = 0;

/*
 * module-wide tvents
 */
static struct tvent * rttyp = 0; /* zeroes if TI is on, else the "any" vector */
static struct tvent * zerotyp = 0; /* always zeroes; work areas start here */
static struct tvent * anytyp = 0;
static struct tvent * tmpent = 0;
static struct tvent ** tvtbl = 0;

/*
 * Setting or clearing one bit of a vector in the table always gives the
 *  same vector, and inference asks for the same few over and over.
 *  bit_memo remembers recent answers: a bit set in ent gives rslt, and
 *  so does a bit cleared, as a set bit is never set and a clear bit is
 *  never cleared.
 */
struct bitmemo {
   struct tvent * ent;
   struct tvent * rslt;
   int bit;
   };
#define BitMemoSize (1 << 16)
#define BitMemo(e,b) \
   (&bit_memo[(((uword)(e) >> 4) ^ ((uword)(b) * 0x9e3779b1U)) & (BitMemoSize - 1)])
static struct bitmemo * bit_memo = 0;

/*
 * A vector remembers the last vector that was merged into it, but the
 *  variables that refer to one vector are merged with many others.
 *  or_memo remembers recent merges for all vectors together.
 */
struct ormemo {
   struct tvent * dst;
   struct tvent * src;
   struct tvent * rslt;
   int nvords;
   int deltas;
   };
#define OrMemoSize (1 << 16)
#define OrMemo(d,s) \
   (&or_memo[((((uword)(d) >> 4) * 0x9e3779b1U) ^ ((uword)(s) >> 4)) & \
      (OrMemoSize - 1)])
static struct ormemo * or_memo = 0;

/*
 * Allocation pools. tv_init() starts new ones, since the size of a
 *  vector depends on the type system it is given.
 */
struct tvpool {
   struct tvpool * prev;      /* the pool that was filled before this one */
   struct tv tvs[1];          /* really n_tvs_per_pool of them */
   };
static struct tvpool * tv_pool = 0;
static struct tvent * ent_pool = 0;
static char * bits_pool = 0;
static int tv_idx, ent_idx, bits_idx;
static int any_alcd = 0;      /* tv_alc_set() has been called */
/*
 * TmpUsed is used by an operation that may set bits in the first n words
 *  of the work area.
 */
#define TmpUsed(n) do { if (tmpent->nv < (n)) tmpent->nv = (n); } while (0)
static struct tvent * free_ents = 0;   /* vectors freed by collect() */
static ull gc_id = 0;         /* the current collection */
static long gc_limit = 0;     /* collect when the table holds this many */
static long gc_min = 0;       /* vectors added before collecting again */
#define GcMinBytes (128L << 20)
/*
 * GcCheck is used where an operation that can add a vector to the table
 *  begins, before it has looked at any vector.
 */
#define GcCheck() do { if (n_tvtbl_ents >= gc_limit) collect(); } while (0)

#if NT && !defined(NTGCC)
/* keyword inline does not work on MSVC */
#define inline
#endif                                  /* NT && !NTGCC */

static inline vord * alcbits(void);
static inline struct tvent * alcent(void);
static inline struct tv * alctv(void);
static void collect(void);
static inline int aura_cmp(struct tvent *, struct tvent *);
static inline int aura_is_empty(struct tvent *);
static inline void aura_sync(struct tvent *);
static inline void tmp_copy(struct tvent *);
static inline struct tvent * tmp_insert(void);
static inline void bit_range(int, int *, int *);
static inline unsigned int hash_bh(ull);
static inline ull hash_th(vord *);
static inline int ints_or(struct tv *, struct tv *, int);
static int ints_or_new(struct tv *, struct tv *, int);
static void grow(void);
static void hash_size(int);
static inline struct tvent * insert(struct tvent *, unsigned int);
static inline int next_pwr_2(int);
static inline void printull(ull);
static inline void printvord(vord);

/*
 * tv_any_bit - true if any of the n bits starting at frst is set.
 */
extern
int
tv_any_bit(struct tv * tv, int frst, int n)
{
   int i, last;
   vord msk;
   vord * bits;

   if (n <= 0)
      return 0;
   bits = tv->ent->bits;
   i = DivVordBits(frst);
   last = DivVordBits(frst + n - 1);
   if (last >= tv->ent->nv)
      last = tv->ent->nv - 1;
   if (i > last)
      return 0;
   msk = ~(vord)0 << ModVordBits(frst);
   for (; i < last; i++) {
      if (bits[i] & msk)
         return 1;
      msk = ~(vord)0;
      }
   if (DivVordBits(frst + n - 1) == last)
      msk &= ~(vord)0 >> (VordBits - 1 - ModVordBits(frst + n - 1));
   return (bits[last] & msk) != 0;
}

/*
 * low_bit - the number of the lowest bit that is set in a word that is
 *  not zero.
 */
static
inline
int
low_bit(vord v)
{
#if defined(__GNUC__) && VordBits == 32
   return __builtin_ctz(v);
#elif VordBits == 32
   static const unsigned char pos[32] = {
      0, 1, 28, 2, 29, 14, 24, 3, 30, 22, 20, 15, 25, 17, 4, 8,
      31, 27, 13, 23, 21, 19, 16, 7, 26, 12, 18, 6, 11, 5, 10, 9
      };

   return pos[(vord)((v & (~v + 1)) * 0x077CB531U) >> 27];
#else                                   /* VordBits == 32 */
   int n;

   for (n = 0; (v & 1) == 0; n++)
      v >>= 1;
   return n;
#endif                                  /* VordBits == 32 */
}

/*
 * tv_next_bit - the number of the first bit that is set among those
 *  from frst up to but not including end, or -1 if there is none.
 */
extern
int
tv_next_bit(struct tv * tv, int frst, int end)
{
   int i, last, bit;
   vord v;
   vord * bits;

   if (frst >= end)
      return -1;
   bits = tv->ent->bits;
   i = DivVordBits(frst);
   last = DivVordBits(end - 1);
   if (last >= tv->ent->nv)
      last = tv->ent->nv - 1;
   if (i > last)
      return -1;
   v = bits[i] & (~(vord)0 << ModVordBits(frst));
   while (v == 0) {
      if (++i > last)
         return -1;
      v = bits[i];
      }
   bit = i * VordBits + low_bit(v);
   return bit < end ? bit : -1;
}

extern
struct tv *
tv_alc(int nbits)
{
   struct tv * rslt;

   tv_nalcs++;
   rslt = alctv();
   rslt->ent = rttyp;
   return rslt;
}

/*
 * tv_alc_run - allocate n vectors next to each other, in order. The
 *  variables of a store are allocated this way: tv_stores_or() and
 *  the like then go over a store without following a pointer for each
 *  variable.
 */
extern
struct tv *
tv_alc_run(int n)
{
   int i;
   struct tv * rslt;
   struct tvpool * pool;

   if (n > n_tvs_per_pool) {
      fprintf(stderr, "Internal compiler error: tv-alc-run: %d > %d.\n",
         n, n_tvs_per_pool);
      exit(-23);
      }
   tv_nalcs += n;
   if (n > tv_idx + 1) {
      /*
       * The rest of this pool is too small. It is left unused, but
       *  collect() looks at every vector of a full pool.
       */
      for (i = tv_idx; i >= 0; i--)
         tv_pool->tvs[i].ent = rttyp;
      pool = alloc(sizeof(struct tvpool) +
         sizeof(struct tv) * (n_tvs_per_pool - 1));
      pool->prev = tv_pool;
      tv_pool = pool;
      tv_idx = n_tvs_per_pool - 1;
      }
   tv_idx -= n;
   rslt = &tv_pool->tvs[tv_idx + 1];
   for (i = 0; i < n; i++)
      rslt[i].ent = rttyp;
   if (tv_idx < 0) {
      tv_idx = n_tvs_per_pool - 1;
      pool = alloc(sizeof(struct tvpool) +
         sizeof(struct tv) * (n_tvs_per_pool - 1));
      pool->prev = tv_pool;
      tv_pool = pool;
      }
   return rslt;
}

extern
struct tv *
tv_alc_set(int nbits)
{
   struct tv * rslt;

   if (any_alcd++ >= 1) {
      /*
       * This routine is intended to be invoked once
       * per tv_init() (at start of type inferencing).
       */
      fprintf(stderr, "Internal compiler error: tv-alc-set: ncalls: %d.\n",
         any_alcd);
      exit(-23);
      }
   tv_nalcs++;
   rslt = alctv();
   rslt->ent = anytyp;
   return rslt;
}

extern
void
tv_bit_clr(struct tv * tv, int bit)
{
   struct bitmemo * bm;
   vord msk;
   unsigned int k;
   unsigned int idx;

   GcCheck();
   idx = DivVordBits(bit);
   msk = (vord)1;
   msk <<= ModVordBits(bit);
   if ((tv->ent->bits[idx] & msk) == 0)
      return;
   bm = BitMemo(tv->ent, bit);
   if (bm->ent == tv->ent && bm->bit == bit) {
      tv->ent = bm->rslt;
      return;
      }
   bm->ent = tv->ent;
   bm->bit = bit;
   tmp_copy(tv->ent);
   k = idx ? idx : 1;
   tmpent->raw_hash -= (ull)(k * tmpent->bits[idx]);
   tmpent->bits[idx] &= ~msk;
   tmpent->raw_hash += (ull)(k * tmpent->bits[idx]);
   tv->ent = tmp_insert();
   bm->rslt = tv->ent;
}

#ifndef tv_bit_get
extern
int
tv_bit_get(struct tv * tv, int bit)
{
   vord v, msk;
   unsigned int idx;

   idx = DivVordBits(bit);
   msk = (vord)1;
   msk <<= ModVordBits(bit);
   v = tv->ent->bits[idx] & msk;
#if (VordBits == 64)
   if (v >= 0x100000000ULL)
      v >>= 32;
   return (v & 0x0ffffffff);
#else
   return v;
#endif /* VordBits == 64 */
}
#endif                                  /* tv_bit_get */

extern
void
tv_bit_set(struct tv * tv, int bit)
{
   struct bitmemo * bm;
   vord msk;
   unsigned int k;
   unsigned int idx;

   GcCheck();
   if (IsOnesVect(tv))
      return;
   idx = DivVordBits(bit);
   msk = (vord)1;
   msk <<= ModVordBits(bit);
   if (tv->ent->bits[idx] & msk)
      return;
   bm = BitMemo(tv->ent, bit);
   if (bm->ent == tv->ent && bm->bit == bit) {
      tv->ent = bm->rslt;
      return;
      }
   bm->ent = tv->ent;
   bm->bit = bit;
   tmp_copy(tv->ent);
   k = idx ? idx : 1;
   tmpent->raw_hash -= (ull)(k * tmpent->bits[idx]);
   tmpent->bits[idx] |= msk;
   tmpent->raw_hash += (ull)(k * tmpent->bits[idx]);
   TmpUsed(idx + 1);
   tv->ent = tmp_insert();
   bm->rslt = tv->ent;
}

extern
void
tv_zero_typ(struct tv * tv)
{
   tv->ent = zerotyp;
}

extern
void
tv_bits_clr(struct tv * tv, int nbits)
{
   int i;
   int nvords;
   struct tvent * ent;

   GcCheck();
   nvords = NumVords(nbits);
   if (nvords >= n_rttyp_vords) {
      tv->ent = rttyp;
      return;
      }
   /*
    * A store is cleared each time it is reused, and its variables hold
    *  the same few vectors. Remember what clearing each one gives.
    */
   ent = tv->ent;
   if (ent->clr_rslt != 0 && ent->clr_nvords == nvords) {
      tv->ent = ent->clr_rslt;
      return;
      }
   if (MemEqu(tv->ent->bits, rttyp->bits, nvords * sizeof(vord))) {
      ent->clr_rslt = ent;
      ent->clr_nvords = nvords;
      return;
      }
   tmp_copy(tv->ent);
   if (nvords > tmpent->nv)
      nvords = tmpent->nv;
   tmpent->raw_hash -= (ull)tmpent->bits[0];
   for (i = 1; i < nvords; i++)
      tmpent->raw_hash -= (ull)(i * tmpent->bits[i]);
   MemSet(tmpent->bits, 0, nvords * sizeof(vord));
   tv->ent = tmp_insert();
   ent->clr_rslt = tv->ent;
   ent->clr_nvords = NumVords(nbits);
}

extern
void
tv_bits_cpy(struct tv * dst, struct tv * src, int nbits)
{
   int i;
   int nvords;

   GcCheck();
   if (dst->ent == src->ent)
      return;
   nvords = NumVords(nbits);
   tmp_copy(dst->ent);
   tmpent->raw_hash -= (ull)tmpent->bits[0];
   for (i=1; i<nvords; i++)
      tmpent->raw_hash -= (ull)(tmpent->bits[i] * i);
   MemCpy(tmpent->bits, src->ent->bits, nvords * sizeof(vord));
   TmpUsed(nvords);
   tmpent->raw_hash += (ull)tmpent->bits[0];
   for (i=1; i<nvords; i++)
      tmpent->raw_hash += (ull)(tmpent->bits[i] * i);
   dst->ent = tmp_insert();
}

extern
void
tv_bits_or(struct tv * dst, struct tv * src, int nbits)
{
   if (dst->ent == src->ent)
      return;
   if (IsZeroVect(src))
      return;
   if (IsZeroVect(dst)) {
      dst->ent = src->ent;
      return;
      }
   ints_or(dst, src, NumVords(nbits));
}

extern
int
tv_bits_or_chk(struct tv * dst, struct tv * src, int nbits)
{
   int deltas;
   int nvords;
   extern long changed;

   if (dst->ent == src->ent)
      return 0;
   if (IsZeroVect(src))
      return 0;
   nvords = NumVords(nbits);
   deltas = ints_or(dst, src, nvords);
   changed += deltas;

   return deltas;
}

extern
int
tv_deref_prep(struct tv * dst, struct tv * src)
{
   int i;
   vord v;
   int deltas;

   GcCheck();
   if (dst->ent == src->ent)
      return 0;
   /*
    * We only concern ourselves with the first n_icntyp_ints in
    * the vectors here in order to correctly mimick the original code.
    */
   if (MemEqu(dst->ent->bits, src->ent->bits, n_icntyp_vords * sizeof(vord)))
      return 0;

   deltas = 0;
   tmp_copy(dst->ent);
   TmpUsed(n_icntyp_vords);

   v = tmpent->bits[0];
   tmpent->bits[0] |= src->ent->bits[0];
   if (v ^ tmpent->bits[0]) {
      tmpent->raw_hash -= (ull)v;
      tmpent->raw_hash += (ull)tmpent->bits[0];
      ++deltas;
      }
   for (i=1; i<n_icntyp_vords-1; i++) {
      if (src->ent->bits[i] == 0)
         continue;
      v = tmpent->bits[i];
      tmpent->bits[i] |= src->ent->bits[i];
      if (v ^ tmpent->bits[i]) {
         tmpent->raw_hash -= (ull)(i * v);
         tmpent->raw_hash += (ull)(i * tmpent->bits[i]);
         ++deltas;
         }
      }
   v = tmpent->bits[i];
   tmpent->bits[i] |= (src->ent->bits[i] & val_mask);
   if (v ^ tmpent->bits[i]) {
      tmpent->raw_hash -= (ull)(i * v);
      tmpent->raw_hash += (ull)(i * tmpent->bits[i]);
      ++deltas;
      }
   if (deltas == 0)
      return deltas;
   dst->ent = tmp_insert();
   return deltas;
}

extern
int
tv_has_type(struct tv * tv, int typcd, int clr)
{
   vord msk;
   int i, found;
   int frstbit, lastbit;
   unsigned int k;
   unsigned int idx;

   bit_range(typcd, &frstbit, &lastbit);
   found = tv_any_bit(tv, frstbit, lastbit - frstbit);
   if (found && clr) {
      /*
       * Clear the bits of the type a word at a time, and look the
       *  result up once.
       */
      GcCheck();
      tmp_copy(tv->ent);
      i = frstbit;
      while (i < lastbit) {
         idx = DivVordBits(i);
         if (idx >= tmpent->nv)
            break;
         msk = ~(vord)0 << ModVordBits(i);
         i = (idx + 1) * VordBits;
         if (i > lastbit)
            msk &= ~(vord)0 >> (i - lastbit);
         k = idx ? idx : 1;
         tmpent->raw_hash -= (ull)(k * tmpent->bits[idx]);
         tmpent->bits[idx] &= ~msk;
         tmpent->raw_hash += (ull)(k * tmpent->bits[idx]);
         }
      tv->ent = tmp_insert();
      }
   return found;
}

extern
void
tv_init(int infer, int nicntyp, int nintrtyp, int nrttyp)
{
   int i;
   unsigned int init;
   extern int verbose;

   n_tvtbl_bkts = next_pwr_2(nrttyp << 3);
   if (n_tvtbl_bkts < 256)
      n_tvtbl_bkts = 256;
   if (verbose > 3)
      fprintf(stderr, "tv-init: nrttyp: %d n-tvtbl-bkts: %d\n",
         nrttyp, n_tvtbl_bkts);
   hash_size(n_tvtbl_bkts);
   if (verbose > 3)
      fprintf(stdout, "tv-init: hash-mask: %08x hash-upper: %08x "
         "hash-shifts: %d hash-upper-shift: %d\n",
         hash_mask, hash_upper, hash_shifts, hash_upper_shr);
   n_tvs_per_pool = n_tvtbl_bkts;
   n_ents_per_pool = n_tvtbl_bkts << 1;

   n_rttyp_bits = nrttyp;
   n_rttyp_vords = NumVords(nrttyp);
   n_icntyp_bits = nicntyp;
   n_icntyp_vords = NumVords(nicntyp);
   n_intrtyp_bits = nintrtyp;
   n_intrtyp_vords = NumVords(nintrtyp);
   n_vect_bytes = n_rttyp_vords * sizeof(vord);

   /*
    * The bit vectors of a pool take n_vect_bytes each, and n_vect_bytes
    *  grows with the program, as does the number of buckets. Keep one
    *  pool of bit vectors to at most BitsPoolBytes.
    */
   n_vects_per_pool = n_ents_per_pool;
   if (n_vects_per_pool > BitsPoolBytes / n_vect_bytes)
      n_vects_per_pool = BitsPoolBytes / n_vect_bytes;
   if (n_vects_per_pool < 1)
      n_vects_per_pool = 1;
   n_auras_per_pool = n_vects_per_pool;

   if (verbose > 3)
      fprintf(stdout, "n-tvs-per-pool: %d n-ents-per-pool: %d n-vects-per-pool:"
         " %d n-auras-per-pool: %d\n", n_tvs_per_pool, n_ents_per_pool,
         n_vects_per_pool, n_auras_per_pool);
   init = infer ? (unsigned int)0 : ~(unsigned int)0;

   if (verbose > 3)
      fprintf(stdout, "n-rttyp-bits: %d n-rttyp-vords: %d\n"
         "n-vect-bytes: %d sizeof-vord: %d\n", n_rttyp_bits, n_rttyp_vords,
         n_vect_bytes, (int)(sizeof(vord)));

   rng_buf = alloc(n_rttyp_bits * sizeof(unsigned int));

   tvtbl = alloc(n_tvtbl_bkts * sizeof(struct tvent *));
   for (i=n_tvtbl_bkts-1; i>=0; i--)
      tvtbl[i] = 0;
   n_tvtbl_ents = 0;

   rttyp = alloc(sizeof(struct tvent));
   rttyp->next = 0;
   rttyp->aura = 0;
   rttyp->mrg_id = 0;
   rttyp->scn_id = 0;
   rttyp->or_src = 0;
   rttyp->clr_rslt = 0;
   rttyp->gc_id = 0;
   rttyp->bits = alloc(n_vect_bytes);
   MemSet(rttyp->bits, init, n_vect_bytes);
   rttyp->nv = infer ? 0 : n_rttyp_vords;
   rttyp->nzw = rttyp->nv;
   rttyp->raw_hash = hash_th(rttyp->bits);
   if (verbose > 3)
      printf("tv-init: nrttyp: %d nints(nrttyp): %d\n", nrttyp, n_rttyp_vords);

   /*
    * rttyp is the default vector from tv_alc. With type inference off that
    * default is "any type" (every bit set), so it cannot also be the empty
    * vector. Work areas are built with tv_bit_set and must start empty;
    * starting from "any" makes every conversion look certain.
    */
   if (infer)
      zerotyp = rttyp;
   else {
      zerotyp = alloc(sizeof(struct tvent));
      zerotyp->next = 0;
      zerotyp->aura = 0;
      zerotyp->mrg_id = 0;
      zerotyp->scn_id = 0;
      zerotyp->or_src = 0;
      zerotyp->clr_rslt = 0;
      zerotyp->gc_id = 0;
      zerotyp->bits = alloc(n_vect_bytes);
      MemSet(zerotyp->bits, 0, n_vect_bytes);
      zerotyp->nv = 0;
      zerotyp->nzw = 0;
      zerotyp->raw_hash = hash_th(zerotyp->bits);
      }

   anytyp = alloc(sizeof(struct tvent));
   anytyp->next = 0;
   anytyp->aura = 0;
   anytyp->mrg_id = 0;
   anytyp->scn_id = 0;
   anytyp->or_src = 0;
   anytyp->clr_rslt = 0;
   anytyp->gc_id = 0;
   anytyp->bits = alloc(n_vect_bytes);
   MemSet(anytyp->bits, ~(unsigned int)0, n_vect_bytes);
   anytyp->nv = n_rttyp_vords;
   anytyp->nzw = n_rttyp_vords;
   anytyp->raw_hash = hash_th(anytyp->bits);

   /*
    * Create first "temporary" tvent
    */
   tmpent = alloc(sizeof(struct tvent));
   tmpent->next = 0;
   tmpent->aura = 0;
   tmpent->mrg_id = 0;
   tmpent->scn_id = 0;
   tmpent->or_src = 0;
   tmpent->clr_rslt = 0;
   tmpent->gc_id = 0;
   tmpent->bits = alloc(n_vect_bytes);
   MemSet(tmpent->bits, 0, n_vect_bytes);
   tmpent->nv = 0;
   tmpent->raw_hash = 0ULL;

   /*
    * Create the val_mask to differentiate between icntyps and intrtyps.
    *  The division between bits for first-class types and variables types
    *  generally occurs in the middle of a word. Set up a mask for extracting
    *  the first-class types from this word.
    */
   val_mask = 0ULL;
   i = n_icntyp_bits - (n_icntyp_vords - 1) * VordBits;
   while (i--)
      val_mask = (val_mask << 1) | 1;
   /*printf("val_mask: "); printull(val_mask); printf("\n");*/
   /*
    * Start the allocation pools.
    */
   tv_idx = n_tvs_per_pool - 1;
   tv_pool = alloc(sizeof(struct tvpool) +
      sizeof(struct tv) * (n_tvs_per_pool - 1));
   tv_pool->prev = 0;
   free_ents = 0;
   gc_min = iconc_test('g') ? 40 : GcMinBytes / n_vect_bytes;
   gc_limit = gc_min;
   ent_idx = n_ents_per_pool - 1;
   ent_pool = alloc(sizeof(struct tvent) * n_ents_per_pool);
   bits_idx = n_vects_per_pool - 1;
   bits_pool = alloc(n_vect_bytes * n_vects_per_pool);
   any_alcd = 0;
   bit_memo = alloc(BitMemoSize * sizeof(struct bitmemo));
   or_memo = alloc(OrMemoSize * sizeof(struct ormemo));
}

extern
int
tv_int_get(struct tv * tv, int intidx)
{
   vord v;
   int vidx;

   vidx = intidx >> 1;
   v = tv->ent->bits[vidx];
#if (VordBits == 64)
   if ((intidx & 1) == 0)
      v >>= 32;
   return (v & 0x0ffffffff);
#else
   return v;
#endif /* VordBits == 64 */
}

extern
void
tv_ints_and(struct tv * dst, struct tv * src, int nints)
{
   int i;
   int nvords;

   GcCheck();
   nvords = NumIntsToNumVords(nints);
   tmp_copy(dst->ent);

   tmpent->raw_hash -= (ull)tmpent->bits[0];
   tmpent->bits[0] &= src->ent->bits[0];
   tmpent->raw_hash += (ull)tmpent->bits[0];
   for (i=1; i<nvords; i++) {
      tmpent->raw_hash -= (ull)(i * tmpent->bits[i]);
      tmpent->bits[i] &= src->ent->bits[i];
      tmpent->raw_hash += (ull)(i * tmpent->bits[i]);
      }
   dst->ent = tmp_insert();
}

extern
void
tv_ints_or(struct tv * dst, struct tv * src, int nints)
{
   if (dst->ent == src->ent)
      return;
   if (IsZeroVect(src))
      return;
   if (IsZeroVect(dst)) {
      dst->ent = src->ent;
      return;
      }
   ints_or(dst, src, NumIntsToNumVords(nints));
}

extern
int
tv_ints_or_chk(struct tv * dst, struct tv * src, int nints)
{
   int deltas;
   int nvords;
   extern long changed;

   if (dst->ent == src->ent)
      return 0;
   if (IsZeroVect(src))
      return 0;
   nvords = NumIntsToNumVords(nints);
   deltas = ints_or(dst, src, nvords);
   changed += deltas;

   return deltas;
}

extern
int
tv_is_empty(struct tv * tv)
{
   /*
    * the types.c is_empty() only uses NumInts(n_intrtyp) to check
    * for emptiness, so that's what we're doing here...
    *
   int i;
   for (i=0; i<intrtyp.nints; i++) {
      if (tv->ent->bits[i])
         return 0;
      }
    */
   /*
   for (i=0; i<n_intrtyp_ints; i++) {
      if (tv->ent->bits[i])
         return 0;
      }
   */
   return aura_is_empty(tv->ent);
}

extern
int
tv_is_dflt_vect(struct tv * tv)
{
   return (tv->ent == rttyp);
}

extern
int
tv_other_type(struct tv * tv, int typcd)
{
   int frstbit, lastbit;
   extern unsigned int n_intrtyp;

   bit_range(typcd, &frstbit, &lastbit);
   if (tv_any_bit(tv, 0, frstbit))
      return 1;
   /*
    * the types.c other_type() only considers
    * the first n_intrtyp bits in this comparison,
    * so that's what we do here...
    */
   return tv_any_bit(tv, lastbit, (int)n_intrtyp - lastbit);
}

/*
 * evaluate tv for bits set in range [bgn..end], returning
 * a buffer containing indices of all bits set, and modifies
 * the numset arg to contain number of set bits found in range.
 *
 * note: this is not reentrant.
 */
extern
unsigned int *
tv_rng_get(struct tv * tv, int bgn, int end, int * numset)
{
   int n;
   vord tgt;
   int bidx, last, bit;

   *numset = 0;
   if (end < bgn) {
      /*printf("tv-rng-get: range [%d .. %d] is invalid\n", bgn, end);*/
      return 0;
      }
   /*
    * Look at a word at a time, and only at the words up to the last one
    *  in use; a range is mostly empty words.
    */
   n = 0;
   bidx = DivVordBits(bgn);
   last = DivVordBits(end);
   if (last >= tv->ent->nv)
      last = tv->ent->nv - 1;
   if (bidx <= last) {
      tgt = tv->ent->bits[bidx] & (~(vord)0 << ModVordBits(bgn));
      for (;;) {
         if (bidx == DivVordBits(end))
            tgt &= ~(vord)0 >> (VordBits - 1 - ModVordBits(end));
         for (bit = bidx * VordBits; tgt != 0; tgt &= tgt - 1)
            rng_buf[n++] = bit + low_bit(tgt);
         if (++bidx > last)
            break;
         tgt = tv->ent->bits[bidx];
         }
      }
   *numset = n;
   return rng_buf;
}

/*
 * tv_rng_or - for each of the n bits starting at sfrst that is set in
 *  src, set the bit as far from dfrst in dst. This turns the types of
 *  structures into the types of their components, which are numbered
 *  alike. The result is looked up once, not for every bit.
 */
extern
void
tv_rng_or(struct tv * dst, int dfrst, struct tv * src, int sfrst, int n)
{
   int idx, last, bit, end, started;
   vord w, msk;
   vord * sbits;
   unsigned int k;
   unsigned int didx;

   GcCheck();
   if (n <= 0 || IsOnesVect(dst))
      return;
   end = sfrst + n;
   sbits = src->ent->bits;
   idx = DivVordBits(sfrst);
   last = DivVordBits(end - 1);
   if (last >= src->ent->nv)
      last = src->ent->nv - 1;
   started = 0;
   for (; idx <= last; idx++) {
      w = sbits[idx];
      if (idx == DivVordBits(sfrst))
         w &= ~(vord)0 << ModVordBits(sfrst);
      if (idx == DivVordBits(end - 1))
         w &= ~(vord)0 >> (VordBits - 1 - ModVordBits(end - 1));
      for (; w != 0; w &= w - 1) {
         bit = dfrst + (idx * VordBits + low_bit(w) - sfrst);
         didx = DivVordBits(bit);
         msk = (vord)1 << ModVordBits(bit);
         if (!started) {
            if (dst->ent->bits[didx] & msk)
               continue;
            tmp_copy(dst->ent);
            started = 1;
            }
         if (tmpent->bits[didx] & msk)
            continue;
         k = didx ? didx : 1;
         tmpent->raw_hash -= (ull)(k * tmpent->bits[didx]);
         tmpent->bits[didx] |= msk;
         tmpent->raw_hash += (ull)(k * tmpent->bits[didx]);
         TmpUsed(didx + 1);
         }
      }
   if (started)
      dst->ent = tmp_insert();
}

extern
void
tv_stats(int bgn, int end)
{
   int i, j, n;
   extern int verbose;
   struct tvent * ent;
   int * bktsz = calloc(n_tvtbl_bkts, sizeof(int));
   if (bktsz==NULL) {
      fprintf(stderr, "tv_stats cannot allocate %d buckets\n", n_tvtbl_bkts);
      return;
      }

   for (i=0; i<n_tvtbl_bkts; i++) {
      for (n=0,ent=tvtbl[i]; ent; ent=ent->next)
         ++n;
      bktsz[i] = n;
      }
   printf("tv-stats:\n");
   for (i=0,n=0; i<n_tvtbl_bkts; i++)
      n += bktsz[i];
   printf("  total-vects: %d\n", n);

   if (bgn < 0)
      goto exit_point;
   if (end < 0)
      end = n_tvtbl_bkts;
   for (i=bgn; i<end; i++) {
      if (bktsz[i] == 0)
         continue;
      printf("bkt %d <%d>:\n", i, bktsz[i]);
      for (ent=tvtbl[i]; ent; ent=ent->next) {
         printf("%d ", ent->aura);
         printull(ent->raw_hash);
         printf(" [ ");
         for (j=0; j<n_rttyp_vords; j++) {
            printvord(ent->bits[j]);
            printf(" ");
            }
         printf("]\n");
         }
      }
exit_point:
   free(bktsz);
   printf("n-tvtbl-bkts: %d\n", n_tvtbl_bkts);
   printf("end tv-stats\n");
}

/*
 * The routines below work on the variables of stores. alloc_stor()
 *  allocates those with tv_alc_run(), so variable i of a store is
 *  types[0] + i.
 */

/*
 * tv_stores_cpy - make the first n variables of one store refer to the
 *  vectors of another.
 */
extern
void
tv_stores_cpy(struct store * dst, struct store * src, int n)
{
   if (n > 0)
      MemCpy(dst->types[0], src->types[0], n * sizeof(struct tv));
}

extern
void
tv_stores_or(struct store * dst, struct store * src, int bgn, int end)
{
   struct tv * d;
   struct tv * s;
   struct tv * last;
   struct tvent * sent;
   struct tvent * rt;
   struct tvent * zero;

   if (bgn > end)
      return;
   rt = rttyp;
   zero = zerotyp;
   d = dst->types[0] + bgn;
   s = src->types[0] + bgn;
   last = src->types[0] + end;
   for (; s <= last; d++, s++) {
      sent = s->ent;
      if (d->ent != sent && sent != rt && sent != zero)
         ints_or(d, s, n_icntyp_vords);
      }
}

/*
 * tv_stores_mrg - merge the variables bgn through end of one store into
 *  another as tv_bits_or() does: an empty variable takes the vector of
 *  the source.
 */
extern
void
tv_stores_mrg(struct store * dst, struct store * src, int bgn, int end)
{
   struct tv * d;
   struct tv * s;
   struct tv * last;
   struct tvent * sent;
   struct tvent * rt;
   struct tvent * zero;

   if (bgn > end)
      return;
   rt = rttyp;
   zero = zerotyp;
   d = dst->types[0] + bgn;
   s = src->types[0] + bgn;
   last = src->types[0] + end;
   for (; s <= last; d++, s++) {
      sent = s->ent;
      if (d->ent == sent || sent == rt || sent == zero)
         continue;
      if (d->ent == rt || d->ent == zero)
         d->ent = sent;
      else
         ints_or(d, s, n_icntyp_vords);
      }
}

/*
 * tv_stores_or_chk - merge the variables bgn through end of one store
 *  into another, counting the changes.
 */
extern
void
tv_stores_or_chk(struct store * dst, struct store * src, int bgn, int end)
{
   struct tv * d;
   struct tv * s;
   struct tv * last;
   struct tvent * sent;
   struct tvent * rt;
   struct tvent * zero;
   long deltas;
   extern long changed;

   if (bgn > end)
      return;
   rt = rttyp;
   zero = zerotyp;
   deltas = 0;
   d = dst->types[0] + bgn;
   s = src->types[0] + bgn;
   last = src->types[0] + end;
   for (; s <= last; d++, s++) {
      sent = s->ent;
      if (d->ent != sent && sent != rt && sent != zero)
         deltas += ints_or(d, s, n_icntyp_vords);
      }
   changed += deltas;
}

/*
 * tv_store_clr - clear the first nbits bits of the first n variables of
 *  a store.
 */
extern
void
tv_store_clr(struct store * store, int n, int nbits)
{
   int nvords;
   struct tv * t;
   struct tv * end;
   struct tvent * ent;
   struct tvent * rt;

   if (n <= 0)
      return;
   nvords = NumVords(nbits);
   rt = rttyp;
   t = store->types[0];
   for (end = t + n; t < end; t++) {
      ent = t->ent;
      if (ent == rt)
         continue;
      if (ent->clr_rslt != 0 && ent->clr_nvords == nvords)
         t->ent = ent->clr_rslt;
      else
         tv_bits_clr(t, nbits);
      }
}

extern
void
tv_type_bits_set(struct tv * tv, int typcd)
{
   int i;
   int frstbit, lastbit;
   vord msk;
   unsigned int k;
   unsigned int idx;
   extern vord val_mask;
   extern unsigned int n_icntyp;

   GcCheck();
   if (typcd == TypEmpty)
      return;
   if (typcd == TypAny) {
      /* copy type bits into tmpent */
      tmp_copy(tv->ent);
      TmpUsed(NumVords(n_icntyp) > 1 ? NumVords(n_icntyp) : 2);

      /* the 0th int in the vect is treated specially */
      tmpent->raw_hash -= (ull)tmpent->bits[0];
      tmpent->bits[0] = ~(vord)0;
      tmpent->raw_hash += (ull)tmpent->bits[0];

      /* set all the bits that are supposed to be set */
      for (i=1; i<NumVords(n_icntyp)-1; i++) {
         tmpent->raw_hash -= (ull)(i * tmpent->bits[i]);
         tmpent->bits[i] = ~(vord)0;
         tmpent->raw_hash += (ull)(i * tmpent->bits[i]);
         }
      tmpent->raw_hash -= (ull)(i * tmpent->bits[i]);
      tmpent->bits[i] |= val_mask;
      tmpent->raw_hash += (ull)(i * tmpent->bits[i]);
      tv->ent = tmp_insert();
      return;
      }
   /*
    * Set the bits of the type a word at a time, and look the result up
    *  once. Setting them one by one would put a vector in the table for
    *  every bit.
    */
   bit_range(typcd, &frstbit, &lastbit);
   if (IsOnesVect(tv))
      return;
   for (i=frstbit; i<lastbit; i++)
      if (!tv_bit_get(tv, i))
         break;
   if (i >= lastbit)
      return;
   tmp_copy(tv->ent);
   TmpUsed(DivVordBits(lastbit - 1) + 1);
   while (i < lastbit) {
      idx = DivVordBits(i);
      msk = ~(vord)0 << ModVordBits(i);
      i = (idx + 1) * VordBits;
      if (i > lastbit)
         msk &= ~(vord)0 >> (i - lastbit);
      k = idx ? idx : 1;
      tmpent->raw_hash -= (ull)(k * tmpent->bits[idx]);
      tmpent->bits[idx] |= msk;
      tmpent->raw_hash += (ull)(k * tmpent->bits[idx]);
      }
   tv->ent = tmp_insert();
}

static
inline
vord *
alcbits(void)
{
   vord * rslt;

   rslt = (vord *)&bits_pool[(size_t)bits_idx * n_vect_bytes];
   if (--bits_idx < 0) {
      bits_idx = n_vects_per_pool - 1;
      bits_pool = alloc(n_vect_bytes * n_vects_per_pool);
      }
   return rslt;
}

/*
 * alcent - get a vector to work in: one that collect() freed, or else a
 *  new one from the pools. Its bits are not initialized.
 */
static
inline
struct tvent *
alcent(void)
{
   struct tvent * rslt;

   if (free_ents != 0) {
      rslt = free_ents;
      free_ents = rslt->next;
      }
   else {
      rslt = &ent_pool[ent_idx];
      if (--ent_idx < 0) {
         ent_idx = n_ents_per_pool - 1;
         ent_pool = alloc(sizeof(struct tvent) * n_ents_per_pool);
         }
      rslt->bits = alcbits();
      MemSet(rslt->bits, 0, n_vect_bytes);
      rslt->nv = 0;
      rslt->gc_id = 0;
      }
   rslt->aura = 0;
   rslt->mrg_id = 0;
   rslt->scn_id = 0;
   rslt->or_src = 0;
   rslt->clr_rslt = 0;
   return rslt;
}

static
inline
struct tv *
alctv(void)
{
   struct tv * rslt;
   struct tvpool * pool;

   rslt = &tv_pool->tvs[tv_idx];
   if (--tv_idx < 0) {
      tv_idx = n_tvs_per_pool - 1;
      pool = alloc(sizeof(struct tvpool) +
         sizeof(struct tv) * (n_tvs_per_pool - 1));
      pool->prev = tv_pool;
      tv_pool = pool;
      }
   return rslt;
}

/*
 * live - true if a vector was found in use by the current collection.
 */
#define live(e) ((e)->gc_id == gc_id)

/*
 * memo_sweep - forget what a vector that stays remembers about vectors
 *  that are freed.
 */
static
inline
void
memo_sweep(struct tvent * e)
{
   if (e->or_src != 0 && !(live(e->or_src) && live(e->or_rslt)))
      e->or_src = 0;
   if (e->clr_rslt != 0 && !live(e->clr_rslt))
      e->clr_rslt = 0;
}

/*
 * collect - free the vectors in the table that nothing refers to. A
 *  variable whose type grows leaves every vector it held on the way in
 *  the table; in a large program these come to several hundred for each
 *  one in use. Every reference to a vector from outside this file is a
 *  struct tv from the tv pools, so the vectors in use are found by
 *  walking the pools.
 */
static
void
collect(void)
{
   int i, n;
   struct tvpool * pool;
   struct tvent * e;
   struct tvent ** link;
   long want;

   ++gc_id;
   n = tv_idx + 1;
   for (pool = tv_pool; pool != 0; pool = pool->prev) {
      for (i = n; i < n_tvs_per_pool; i++)
         pool->tvs[i].ent->gc_id = gc_id;
      n = 0;
      }
   rttyp->gc_id = gc_id;
   zerotyp->gc_id = gc_id;
   anytyp->gc_id = gc_id;

   for (i = 0; i < n_tvtbl_bkts; i++) {
      link = &tvtbl[i];
      while ((e = *link) != 0) {
         if (live(e)) {
            memo_sweep(e);
            link = &e->next;
            }
         else {
            *link = e->next;
            e->next = free_ents;
            free_ents = e;
            n_tvtbl_ents--;
            }
         }
      }
   /*
    * These three vectors are not in the table.
    */
   memo_sweep(rttyp);
   memo_sweep(zerotyp);
   memo_sweep(anytyp);
   MemSet(bit_memo, 0, BitMemoSize * sizeof(struct bitmemo));
   MemSet(or_memo, 0, OrMemoSize * sizeof(struct ormemo));

   /*
    * Collect again when the table has grown by as much as is in use
    *  now, but not before it has grown by GcMinBytes of vectors.  Under
    *  ICONC_TEST=g, collect after every gc_min new vectors.
    */
   want = gc_min;
   if (want < n_tvtbl_ents && !iconc_test('g'))
      want = n_tvtbl_ents;
   gc_limit = n_tvtbl_ents + want;
}

static
inline
int
aura_cmp(struct tvent * e1, struct tvent * e2)
{
   if (e1 == e2)
      return 0;
   if (e1->aura == e2->aura) {
      if (e1->bits[e1->aura] > e2->bits[e2->aura])
         return 1;
      if (e1->bits[e1->aura] < e2->bits[e2->aura])
         return -1;
      return 0;
      }
   else {
      if (e1->aura > e2->aura)
         return 1;
      if (e1->aura < e2->aura)
         return -1;
      return 0;
      }
}

static
inline
int
aura_is_empty(struct tvent * tvent)
{
   if (tvent->aura)
      return 0;
   if (tvent->bits[0])
      return 0;
   return 1;
}

static
inline
void
aura_sync(struct tvent * tvent)
{
   int i;

   for (i=0; i<tvent->nv; i++) {
      if (tvent->bits[i]) {
         tvent->aura = i;
         return;
         }
      }
   tvent->aura = 0;
}

/*
 * tmp_copy - make the work area a copy of a vector. The words of the
 *  work area past its nv are zero already.
 */
static
inline
void
tmp_copy(struct tvent * src)
{
   int n;

   n = src->nv;
   MemCpy(tmpent->bits, src->bits, n * sizeof(vord));
   if (tmpent->nv > n)
      MemSet(tmpent->bits + n, 0, (tmpent->nv - n) * sizeof(vord));
   tmpent->nv = n;
   tmpent->raw_hash = src->raw_hash;
}

/*
 * tmp_insert - look the work area up in the table, adding it if it is a
 *  new vector, and return the vector in the table. An operation that
 *  may have set bits past the nv of the work area has raised nv with
 *  TmpUsed(); here nv is brought down to the last word that is not zero.
 */
static
inline
struct tvent *
tmp_insert(void)
{
   int i, n;
   struct tvent * e;

   while (tmpent->nv > 0 && tmpent->bits[tmpent->nv - 1] == (vord)0)
      tmpent->nv--;
   aura_sync(tmpent);
   e = insert(tmpent, hash_bh(tmpent->raw_hash));
   if (e == tmpent) {
      n = 0;
      for (i = 0; i < e->nv; i++)
         if (e->bits[i] != (vord)0)
            n++;
      e->nzw = n;
      tmpent = alcent();
      }
   return e;
}

static
inline
void
bit_range(int typcd, int * frstbit, int * lastbit)
{
   extern unsigned int n_icntyp;
   extern unsigned int n_intrtyp;
   extern struct typ_info * type_array;

   if (typcd == TypVar) {
      /*
       * All variable types.
       */
      *frstbit = n_icntyp;
      *lastbit = n_intrtyp;
      }
   else {
      *frstbit = type_array[typcd].frst_bit;
      *lastbit = *frstbit + type_array[typcd].num_bits;
      }
}

static
inline
ull
hash_th(vord * bits)
{
   int i;
   ull h;

   h = 0ULL;
   i = n_rttyp_vords - 1;
   while (i > 0) {
      h += (ull)(bits[i] * i);
      i--;
      }
   h += bits[0]; /* mul 0th int by 1 */
   return h;
}

static
inline
unsigned int
hash_bh(ull raw)
{
   int i;
   unsigned int u;

   raw *= 0x20c49ba5e353f7cfULL /* hash_mage */;
   i = hash_shifts;
   u = raw & hash_mask;
   while (i > 0) {
      raw >>= hash_upper_shr;
      u ^= raw;
      i--;
      }
   return (u & hash_mask);
}

#if 0
static
int
is_tgt_vect(struct tvent * ent)
{
   int i;

   if (ent->bits[0] != (vord)3)
      return 0;
   for (i=1; i<n_rttyp_vords; i++) {
      if (ent->bits[i])
         return 0;
      }
   return 1;
}
#endif  /* Not used anywhere*/

/*
 * hash_size - set the hashing parameters for a table of nbkts buckets,
 *  a power of two.
 */
static
void
hash_size(int nbkts)
{
   unsigned int u;

   hash_mask = nbkts - 1;
   hash_upper = ~hash_mask;
   u = hash_upper;
   hash_upper_shr = 0;
   while ((u & 1) == 0) {
      u >>= 1;
      hash_upper_shr++;
      }
   hash_shifts = (VordBits / hash_upper_shr) + 1;
}

/*
 * grow - double the number of buckets. A large program has many more
 *  distinct vectors than the table was sized for, and looking one up
 *  walks its bucket's chain.
 */
static
void
grow(void)
{
   int i, n;
   struct tvent * e;
   struct tvent * nxt;
   struct tvent ** old;

   old = tvtbl;
   n = n_tvtbl_bkts;
   n_tvtbl_bkts <<= 1;
   hash_size(n_tvtbl_bkts);
   tvtbl = alloc(n_tvtbl_bkts * sizeof(struct tvent *));
   for (i = 0; i < n_tvtbl_bkts; i++)
      tvtbl[i] = 0;
   n_tvtbl_ents = 0;
   for (i = 0; i < n; i++)
      for (e = old[i]; e; e = nxt) {
         nxt = e->next;
         insert(e, hash_bh(e->raw_hash));
         }
   free(old);
}

static
inline
struct tvent *
insert(struct tvent * ent, unsigned int bkt)
{
   int cmp;
   struct tvent * e;

   if (n_tvtbl_ents > n_tvtbl_bkts && n_tvtbl_bkts < MaxTvBkts) {
      grow();
      bkt = hash_bh(ent->raw_hash);
      }
   if (tvtbl[bkt] == 0) {
      tvtbl[bkt] = ent;
      ent->next = 0;
      n_tvtbl_ents++;
      return ent;
      }
   e = tvtbl[bkt];
   cmp = aura_cmp(ent, e);
   if (cmp < 0) {
      ent->next = e;
      tvtbl[bkt] = ent;
      n_tvtbl_ents++;
      return ent;
      }
   if (cmp == 0 && ent->raw_hash == e->raw_hash && ent->nv == e->nv &&
       MemEqu(ent->bits, e->bits, ent->nv * sizeof(vord)))
      return e;
   while (e->next) {
      cmp = aura_cmp(ent, e->next);
      if (cmp < 0) {
         ent->next = e->next;
         e->next = ent;
         n_tvtbl_ents++;
         return ent;
         }
      if (cmp == 0 && ent->raw_hash == e->next->raw_hash &&
          ent->nv == e->next->nv &&
          MemEqu(ent->bits, e->next->bits, ent->nv * sizeof(vord)))
         return e->next;
      e = e->next;
      }
   e->next = ent;
   ent->next = 0;
   n_tvtbl_ents++;
   return ent;
}

/*
 * ints_or - merge the first nvords words of src into dst and return the
 *  number of words that changed. The answers that need no new vector
 *  are found here, in line; ints_or_new() does the rest.
 */
static
inline
int
ints_or(struct tv * dst, struct tv * src, int nvords)
{
   struct tvent *dent;
   struct tvent *sent;

   dent = dst->ent;
   sent = src->ent;
   /*
    * A store that is cleared and filled again merges each variable into
    *  an empty vector. If the source has no bits past the words that are
    *  merged, the result is the source itself.
    */
   if (dent->nv == 0 && sent->nv <= nvords) {
      dst->ent = sent;
      return sent->nzw;
      }
   /*
    * A vector in the table never changes, so merging the same two
    *  vectors again gives the same result. Inference merges the same
    *  stores over and over; remember the last merge into each vector.
    */
   if (dent->or_src == sent && dent->or_nvords == nvords) {
      dst->ent = dent->or_rslt;
      return dent->or_deltas;
      }
   return ints_or_new(dst, src, nvords);
}

static
int
ints_or_new(struct tv * dst, struct tv * src, int nvords)
{
   int i;
   vord v;
   vord *sbits, *dbits;
   struct tvent *dent;
   int deltas;
   struct ormemo *om;

   GcCheck();
   dent = dst->ent;
   om = OrMemo(dent, src->ent);
   if (om->dst == dent && om->src == src->ent && om->nvords == nvords) {
      dent->or_src = src->ent;
      dent->or_nvords = nvords;
      dent->or_rslt = om->rslt;
      dent->or_deltas = om->deltas;
      dst->ent = om->rslt;
      return om->deltas;
      }
   om->dst = dent;
   om->src = src->ent;
   om->nvords = nvords;
   om->rslt = dent;
   om->deltas = 0;
   dent->or_src = src->ent;
   dent->or_nvords = nvords;
   dent->or_rslt = dent;
   dent->or_deltas = 0;

   /*
    * Most merges add nothing: every type in src is already in dst.
    *  Find that out before copying dst to the work area.
    */
   sbits = src->ent->bits;
   dbits = dst->ent->bits;
   if (nvords > src->ent->nv)
      nvords = src->ent->nv;
   for (i = 0; i < nvords; i++)
      if (sbits[i] & ~dbits[i])
         break;
   if (i == nvords)
      return 0;
   deltas = 0;
   tmp_copy(dst->ent);
   TmpUsed(nvords);

   if (src->ent->bits[0]) {
      v = tmpent->bits[0];
      tmpent->bits[0] |= src->ent->bits[0];
      if (v ^ tmpent->bits[0]) {
         ++deltas;
         tmpent->raw_hash -= (ull)v;
         tmpent->raw_hash += (ull)tmpent->bits[0];
         }
      }
   for (i=1; i<nvords; i++) {
      if (src->ent->bits[i] == (vord)0)
         continue;
      v = tmpent->bits[i];
      tmpent->bits[i] |= src->ent->bits[i];
      if (v ^ tmpent->bits[i]) {
         ++deltas;
         tmpent->raw_hash -= (ull)(i * v);
         tmpent->raw_hash += (ull)(i * tmpent->bits[i]);
         }
      }
   dst->ent = tmp_insert();
   dent->or_rslt = dst->ent;
   dent->or_deltas = deltas;
   om->rslt = dst->ent;
   om->deltas = deltas;
   return deltas;
}

static
inline
int
next_pwr_2(int n)
{
   n--;
   n |= (n >> 1);
   n |= (n >> 2);
   n |= (n >> 4);
   n |= (n >> 8);
   n |= (n >> 16);
   n++;
   return n;
}

static
inline
void
printull(ull u)
{
   ull msk;
   int c, shr;
   char * ctbl[] = { "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "a",
      "b", "c", "d", "e", "f" };

   shr = 60;
   msk = 0x0f000000000000000ULL;
   while (shr >= 0) {
      c = (u & msk) >> shr;
      printf("%s", ctbl[c]);
      msk >>= 4;
      shr -= 4;
      }
}

static
inline
void
printvord(vord v)
{
#if (VordBits == 64)
   printull(v);
#else
   printf("%x", v);
#endif
}

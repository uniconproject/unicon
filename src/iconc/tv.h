#ifndef TV_H
#define TV_H __DATE__" "__TIME__

#define tv_alloc_typ tv_alc
/*
 * tv_bit_get is called for every bit that type inference tests, far
 *  more often than anything else here, so it is expanded in line.
 */
#define tv_bit_get(t,n) \
   (((t)->ent->bits[DivVordBits(n)] & ((vord)1 << ModVordBits(n))) != 0)
#define tv_bitset tv_bit_get
#define tv_clr_typ tv_bit_clr
#define tv_cpy(d,s) ((d)->ent = (s)->ent)
/*#define tv_int_get(t,n) ((t)->ent->bits[(n)])*/
#define tv_set_typ tv_bit_set
/*
 * tv_mrg_start begins a series of merges into one vector, and tv_mrg_seen
 *  is true for a vector that has been asked about earlier in the series.
 *  Merging it again would add nothing. tv_scn_seen is the same for a
 *  vector that is scanned for its members instead of being merged.
 */
#define tv_mrg_start() (++tv_mrg_id)
#define tv_mrg_seen(t) ((t)->ent->mrg_id == tv_mrg_id ? 1 : \
   ((t)->ent->mrg_id = tv_mrg_id, 0))
#define tv_scn_seen(t) ((t)->ent->scn_id == tv_mrg_id ? 1 : \
   ((t)->ent->scn_id = tv_mrg_id, 0))
#define tv_typcd_bits(i,t) tv_type_bits_set((t),(i))
#define tv_vects_init tv_init

#define TvChkMrgTyp(n,s,d) tv_bits_or_chk((d),(s),(n))
#define TvChkMrgTyp2(n,s,d) tv_ints_or_chk((d),(s),((n)+1))
#define TvClrTyp(n,t) tv_bits_clr((t),(n))
#define TvCpyTyp(n,s,d) tv_bits_cpy((d),(s),(n))
#define TvMrgTyp(n,s,d) tv_bits_or((d),(s),(n))
#define TvMrgTyp2(n,s,d) tv_ints_or((d),(s),((n)+1))

#define ull unsigned long long

struct tvent {
   ull raw_hash;
   ull mrg_id;                  /* last series of merges this was merged in */
   ull scn_id;                  /* last series of merges this was scanned in */
   ull gc_id;                   /* last collection that found this in use */
   unsigned int aura;
   int nv;                      /* words of bits up to the last not zero */
   int nzw;                     /* how many of those words are not zero */
   /* unsigned int * bits; */
   vord * bits;
   struct tvent * next;
   struct tvent * or_src;       /* the vector last merged into this one, */
   struct tvent * or_rslt;      /*  the result of that merge, */
   int or_nvords;               /*  how much of the vectors was merged, */
   int or_deltas;               /*  and how many words of it changed */
   struct tvent * clr_rslt;     /* this vector with its first clr_nvords */
   int clr_nvords;              /*  words cleared, if that was ever asked */
   };

struct tv {
   struct tvent * ent;
   };

extern ull tv_mrg_id;

extern struct tv * tv_alc(int);
extern struct tv * tv_alc_run(int);
extern struct tv * tv_alc_set(int);
extern int tv_any_bit(struct tv *, int, int);
extern void tv_bit_clr(struct tv *, int);
#ifndef tv_bit_get
extern int tv_bit_get(struct tv *, int);
#endif                                  /* tv_bit_get */
extern void tv_bit_set(struct tv *, int);
extern void tv_zero_typ(struct tv *);
extern void tv_bits_clr(struct tv *, int);
extern void tv_bits_cpy(struct tv *, struct tv *, int);
extern void tv_bits_or(struct tv *, struct tv *, int);
extern int tv_bits_or_chk(struct tv *, struct tv *, int);
extern int tv_deref_prep(struct tv *, struct tv *);
extern void tv_dump_vect(struct tv *, int, int);
extern int tv_has_type(struct tv *, int, int);
extern void tv_init(int, int, int, int);
extern int tv_int_get(struct tv *, int);
extern void tv_ints_and(struct tv *, struct tv *, int);
extern void tv_ints_or(struct tv *, struct tv *, int);
extern int tv_ints_or_chk(struct tv *, struct tv *, int);
extern int tv_is_empty(struct tv *);
extern int tv_next_bit(struct tv *, int, int);
extern int tv_other_type(struct tv *, int);
extern unsigned int * tv_rng_get(struct tv *, int, int, int *);
extern void tv_rng_or(struct tv *, int, struct tv *, int, int);
extern void tv_store_clr(struct store *, int, int);
extern void tv_stores_cpy(struct store *, struct store *, int);
extern void tv_stores_mrg(struct store *, struct store *, int, int);
extern void tv_stores_or(struct store *, struct store *, int, int);
extern void tv_stores_or_chk(struct store *, struct store *, int, int);
extern void tv_type_bits_set(struct tv *, int);

#endif /* TV_H */


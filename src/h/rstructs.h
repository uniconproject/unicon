/*
 * Run-time data structures.
 */

/*
 * Structures common to the compiler and interpreter.
 */

/*
 * Run-time error numbers and text.
 */
struct errtab {
   int err_no;                  /* error number */
   char *errmsg;                /* error message */
   };

#ifdef Graphics
/*
 * What is known of a finger, a mouse or a gesture; has says which of the
 * values, as a sum of TI_ constants.
 */
struct touchinfo {
   uword serial;                        /* of &touch: tells events apart */
   int has;
   int finger;                          /* from 1; 0 is a mouse */
   int x, y;
   double pressure;                     /* 0 to 1 */
   double size;                         /* longest diameter, in pixels */
   double angle;                        /* clockwise from up, in degrees */
   int fingers;                         /* of a gesture */
   double dx, dy;
   double scale, turn;                  /* of a pinch; turn as angle */
   double speed;                        /* of a swipe, pixels a second */
   int taps;                            /* of a tap: 2 is a double tap */
   };

#define TI_POINTER      1               /* the event is one of these */
#define TI_FINGER       2
#define TI_PRESSURE     4
#define TI_SIZE         8
#define TI_ANGLE        16
#define TI_FINGERS      32
#define TI_MOVE         64              /* dx and dy, */
#define TI_REALMOVE     128             /*  between pixels */
#define TI_SCALE        256             /* scale and turn */
#define TI_SPEED        512
#define TI_TAKEN        1024            /* a drag that a gesture ended */
#define TI_TAPS         2048
#define TI_MOUSE        4096            /* a finger that stands for a mouse */

#define TOUCH_DOWN      0               /* see touch_event() */
#define TOUCH_MOVE      1
#define TOUCH_UP        2
#define TOUCH_GONE      3
#define TOUCH_TOLD      4
#endif                                  /* Graphics */

/*
 * Descriptor
 */

struct descrip {                /* descriptor */
   word dword;                  /*   type field */
   union {
      word integr;              /*   integer value */
#ifdef DescriptorDouble
      double realval;
#endif                          /*   DescriptorDouble */
      char *sptr;               /*   pointer to character string */
      union block *bptr;        /*   pointer to a block */
      dptr descptr;             /*   pointer to a descriptor */
      } vword;
   };

#ifdef UniconUnicode
/*
 * uq_concat_propagate - tag result, the join of x and y, if either is
 *  tagged. It needs a complete struct descrip, which rmacros.h does not
 *  have yet (rt.h includes rmacros.h first).
 */
void uq_concat_tag(struct descrip *x, struct descrip *y,
                   struct descrip *result);
static inline void uq_concat_propagate(struct descrip *x, struct descrip *y,
                                       struct descrip *result)
   {
   if (IsUniQual(*x) || IsUniQual(*y))
      uq_concat_tag(x, y, result);
   }
#endif                                  /* UniconUnicode */

struct sdescrip {
   word length;                 /*   length of string */
   char *string;                /*   pointer to string */
   };

struct si_ {
  char *s;
  int i;
};
typedef struct si_ stringint;
typedef struct si_ *siptr;

/*
 * structure supporting dynamic record types
 */
struct b_proc_list {
   struct b_proc *this;
   struct b_proc_list *next;
};

#ifdef LargeInts
struct b_bignum {               /* large integer block */
   word title;                  /*   T_Lrgint */
   word blksize;                /*   block size */
   word msd, lsd;               /*   most and least significant digits */
   int sign;                    /*   sign; 0 positive, 1 negative */
   DIGIT digits[1];             /*   digits */
   };
#endif                                  /* LargeInts */

#ifndef DescriptorDouble
struct b_real {                 /* real block */
   word title;                  /*   T_Real */
   double realval;              /*   value */
   };
#endif                                  /* DescriptorDouble */

#ifdef UniconUnicode
struct b_csrange {              /* inclusive codepoint range, >= 256 */
   unsigned int from, to;
   };
#endif                                  /* UniconUnicode */

struct b_cset {                 /* cset block */
   word title;                  /*   T_Cset */
#ifdef UniconUnicode
   word blksize;                /*   size of block (variable) */
   int size;                    /*   size of cset */
   unsigned int tag;            /*   Cs_Uni: members are codepoints */
#else                                   /* UniconUnicode */
   word size;                   /*   size of cset */
#endif                                  /* UniconUnicode */
   unsigned int bits[CsetSize];         /*   array of bits */
#ifdef UniconUnicode
   struct b_csrange range[1];   /*   sorted, disjoint, non-adjacent */
#endif                                  /* UniconUnicode */
   };

#if HAVE_LIBSSH
/*
 * One tagged chunk of SSH channel traffic, kept in true arrival order.
 * The libssh data/exit-status callbacks append chunks as messages are
 * parsed off the wire -- the only way to preserve stdout/stderr
 * ordering, since the plain channel-read API buffers the two streams
 * separately.  Plain reads consume stdout chunks; Attrib(c,"stderr")
 * drains stderr chunks; receive(c) pops whatever is at the head.
 */
#define SSH_CHUNK_STDOUT 0
#define SSH_CHUNK_STDERR 1
#define SSH_CHUNK_EXIT   2

/* what ssh_pump() waits for */
#define SSH_WANT_ANY     0
#define SSH_WANT_STDOUT  1
#define SSH_WANT_EXIT    2
#define SSH_CLOSE_WAIT   5000  /* ms close() waits for an exit status */

struct SSHchunk {
   struct SSHchunk *next;
   int tag;                     /* SSH_CHUNK_* */
   int off;                     /* stdout bytes already consumed by reads */
   int len;
   char data[1];                /* allocated to hold len bytes */
   };

/*
 * Per-file SSH state.  Allocated with malloc (like the Messaging MFile)
 * so pointers to it are stable across garbage collections; freed by the
 * close hook, never by the collector.
 *
 * One file opened as an SSH session owns the ssh_session; channels
 * opened on it share that session and link themselves into the owner's
 * children list so that closing the session can close every channel
 * derived from it.
 */
struct SSHfile {
   ssh_session sess;            /* connection (owned by the session file) */
   ssh_channel chan;            /* NULL unless this is an exec/shell channel */
   sftp_session sftp;           /* the session's sftp subsystem, shared by
                                 * every sftp file/dir; created lazily and
                                 * freed by the owner */
   sftp_file sfile;             /* non-NULL for an open sftp regular file */
   sftp_dir sdir;               /* non-NULL for an open sftp directory */
   struct SSHfile *parent;      /* session owner; NULL if this is the owner */
   struct SSHfile *children;    /* head of channel list (session owner only) */
   struct SSHfile *next;        /* sibling link in the owner's channel list */
   int nl_pending;              /* line reads: a '\n' was seen but not yet consumed */
   struct SSHchunk *qhead;      /* arrival-order event queue */
   struct SSHchunk *qtail;
   word q_stdout;               /* unconsumed stdout bytes in the queue */
   void *cbs;                   /* registered ssh_channel_callbacks */
   int eof_seen;                /* remote sent EOF on the channel */
   int exit_seen;               /* exit_status below is valid */
   int exit_status;
   int closed;                  /* set when cascade-invalidated by close()
                                 * of the owning session; Unicon file still
                                 * holds this SSHfile until its own close */
   word bytesread;              /* stdout/SFTP bytes delivered to Unicon */
   word byteswritten;           /* bytes sent on the channel/SFTP file */
   char *rbuf;                  /* SFTP file: data read ahead, or NULL */
   int rpos, rlen;              /* next byte in rbuf, and bytes held there */
   int pty_cols, pty_rows;      /* this channel's PTY size; 0 without one */
   int shell;                   /* channel runs a login shell, not cmd= */
   };
#endif                                  /* HAVE_LIBSSH */

#if HAVE_LIBSSL
/*
 * Cryptographic handle (UTR 27).  Material handles hold parsed keys and
 * certificates; operation handles accumulate via write() and finalize on
 * read().  Allocated with malloc like SSHfile; freed by close/cryptofile_free.
 */
#define CRYPTO_ROLE_NONE    0
#define CRYPTO_ROLE_PRIVKEY 01
#define CRYPTO_ROLE_PUBKEY  02
#define CRYPTO_ROLE_CERT    04
#define CRYPTO_ROLE_SYMKEY  010

#define CRYPTO_OP_MATERIAL  0
#define CRYPTO_OP_HASH      1
#define CRYPTO_OP_HMAC      2
#define CRYPTO_OP_SIGN      3
#define CRYPTO_OP_VERIFY    4
#define CRYPTO_OP_ENCRYPT   5
#define CRYPTO_OP_DECRYPT   6
#define CRYPTO_OP_RAND      7
#define CRYPTO_RAND_READ    32  /* bytes produced by read() on op=rand */

struct CryptoFile {
   int op;                     /* CRYPTO_OP_* */
   int roles;                  /* CRYPTO_ROLE_* bitmask */

   EVP_PKEY *pkey;
   X509     *cert;
   struct stack_st_X509 *chain;  /* STACK_OF(X509); RTT-safe spelling */
   unsigned char *symkey;
   int symkeylen;

   const EVP_MD     *md;
   const EVP_CIPHER *cipher;
   unsigned char *iv;
   int ivlen;
   unsigned char *sig;
   int siglen;

   EVP_MD_CTX     *mdctx;
   EVP_CIPHER_CTX *cctx;
   EVP_PKEY_CTX   *pkctx;
   int initialized;            /* 0 = idle, safe to reconfigure */

   unsigned char *out;         /* result drained by read() */
   int outlen, outcap;
   int out_off;                /* start of unread bytes in out[] */

   unsigned char *in;          /* decrypt: raw ciphertext until read() */
   int inlen, incap;

   struct b_file *parent;      /* material handle borrowed from, if any */

   /*
    * File-transform mode ("re" / "we"): crypto over an underlying FILE*.
    * Pipe handles leave fp NULL.
    */
   FILE *fp;
   int xform;                  /* 1 = re/we file transform */
   int sealed;                 /* finalize done (hash/encrypt/decrypt) */
   int iv_ready;               /* encrypt: IV written; decrypt: IV consumed */
   unsigned char taghold[16];  /* decrypt AEAD: held-back tag bytes */
   int taghold_len;

   word bytecount;             /* bytes fed via write(); peekable */
   int verified;               /* 0 unknown, 1 pass, -1 fail */
   unsigned char used_iv[16];  /* IV actually used by encrypt/decrypt */
   int used_ivlen;
   int rsrc;                   /* op=rand: source (RAND_SRC_*) */
   AtomicWord rmix;            /* op=rand: splitmix64 state */
   void *revp;                 /* op=rand: EVP_RAND_CTX for EVP sources */
   char rprov[32];             /* op=rand: provider, for r["provider"] */
   void *rcust;                /* op=rand: a custom engine's functions */
   void *rrabbit;              /* op=rand: Rabbit's state */
   struct CryptoFile *rfrom;   /* op=rand: entropy source for reseeds */
   int ronly;                  /* op=rand: rfrom is the only entropy */
   void *rpar;                 /* op=rand: TEST-RAND parent fed by rfrom */
   AtomicWord rhold;           /* op=rand: engines that reseed from this */
   double rrate;               /* op=rand: entropy= per byte, 0 means 1 */
   word rgen, rreq, rmax;      /* op=rand: generates since reseed, limits */
   word rwhen, rint;           /* op=rand: last reseed time, interval */
};
#endif                                  /* HAVE_LIBSSL */

/*
 * This union was pulled out of struct b_file and made non-anonymous
 * in order to eliminate an error in some version of gcc on amd64.
 */
union f {
   FILE *fp;
#ifdef Graphics
   struct _wbinding *wb;
#endif
#ifdef Messaging
   struct MFile *mf;
#endif               /* Messaging */
#ifdef ISQL
   struct ISQLFile *sqlf;
#endif               /* ISQL */
#ifdef Dbm
   DBM *dbm;
#endif               /* Dbm */
#ifdef Audio
   struct AudioFile *af;
#endif               /* Audio */
#ifdef PseudoPty
     struct ptstruct *pt;
#endif                                  /* PseudoPty */
#if HAVE_LIBSSL
    SSL *ssl;
    struct CryptoFile *cf;
#endif                                  /* HAVE_LIBSSL */
#if HAVE_LIBSSH
    struct SSHfile *sshf;
#endif                                  /* HAVE_LIBSSH */
   int fd;        /*   other int-based file descriptor */
   };

struct b_file {                 /* file block */
   word title;                  /*   T_File */
   union f fd;
   word status;                 /*   file status */
#ifdef Concurrent
   word mutexid;
#endif                          /* Concurrent */
#ifdef PosixFns
   uword sock_gen;              /* identity cookie; 0 = closed / untracked */
#endif                          /* PosixFns */
   struct descrip fname;        /*   file name (string qualifier) */
   };

#ifdef ISQL
  struct ISQLFile {             /* SQL file */
    SQLHDBC hdbc;               /* used by open, close, query, fetch */
    SQLHSTMT hstmt;             /* statement handler */
    char *query;                /* SQL query buffer */
    long qsize;                 /* SQL query buffer size */
    char *tablename;
    struct b_proc *proc;        /* current record constructor procedure */
    int refcount;               /* connection: 1 + its open statements */
    struct ISQLFile *conn;      /* statement: its connection, else NULL */
    struct ISQLFile *previous, *next; /* links, so we can find & free these*/
  };

#endif                                  /* ISQL */

#ifdef Messaging
struct MFile {                  /* messaging file abstraction */
   int flags;                   /* request options */
   int state;                   /* our current action */
   Tp_t *tp;                    /* a libtp handle */
   Tpresponse_t *resp;          /* response from the last request */
   void *data;                  /* for storing extra connection data */
   };

struct Mpoplist {
   int msgnum;
   struct Mpoplist *next;
   struct Mpoplist *prev;
   };
#endif                                  /* Messaging */

struct b_lelem {                /* list-element block */
   word title;                  /*   T_Lelem */
   word blksize;                /*   size of block */
   union block *listprev;       /*   previous list-element block */
   union block *listnext;       /*   next list-element block */
   word nslots;                 /*   total number of slots */
   word first;                  /*   index of first used slot */
   word nused;                  /*   number of used slots */
   struct descrip lslots[1];    /*   array of slots */
   };

struct b_list {                 /* list-header block */
   word title;                  /*   T_List */
   word size;                   /*   current list size */
   word id;                     /*   identification number */
#ifdef Concurrent
   word shared;
   word mutexid;
   word max, full, empty ;
   word cvfull, cvempty;
#endif                          /* Concurrent */
   union block *listhead;       /*   pointer to first list-element block */
   union block *listtail;       /*   pointer to last list-element block */
   };

struct b_intarray {
   word title;                  /* T_Intarray */
   word blksize;                /* size of block */
   union block *listp;          /* pointer to the list block */
   union block *dims;           /* dimension sizes, NULL for 1D */
   int elkind;                  /* C element type, 0 for word (ArrKind*) */
   unsigned int stamp;          /* not used */
   word a[1];                   /* true array size == size, above */
   };

struct b_realarray {
   word title;                  /* T_Realarray */
   word blksize;                /* size of block */
   union block *listp;          /* pointer to the list block */
   union block *dims;           /* dimension sizes, NULL for 1D */
   int elkind;                  /* C element type, 0 for double (ArrKind*) */
   unsigned int stamp;          /* 0 once an element is stored: ArrStamp */
   double a[1];                 /* true array size == size, above */
   };

struct b_mask {                 /* mask block, used to access fields across blocks */
   word title;                  /*   T_Table, T_Set, T_List or, T_Record */
   word size;                   /*   size */
   word id;                     /*   identification number */
#ifdef Concurrent
   word shared;
   word mutexid;
#endif                          /* Concurrent */
   };

struct b_proc {                 /* procedure block */
   word title;                  /*   T_Proc */
   word blksize;                /*   size of block */

   #if COMPILER
        union {
           int (*p0)();
           int (*p1d)(dptr);
           int (*p2id)(int, dptr);
           int (*p2dd)(dptr, dptr);
           int (*p3idd)(int, dptr, dptr);
           int (*p4iddc)(int, dptr, dptr, continuation);
         } ccode;
   #else                                /* COMPILER */
      union {                   /*   entry points for */
         uword ioff;            /*     icode as offset */
         pointer icode;         /*     and icode as absolute pointer */
         union {                /*     and C routines */
           int (*p0)();
           int (*p1d)(dptr);
           int (*p2id)(int, dptr);
           int (*p2dd)(dptr, dptr);
           int (*p3idd)(int, dptr, dptr);
           int (*p4iddc)(int, dptr, dptr, continuation);
         } ccode;
      } entryp;
   #endif                               /* COMPILER */

   word nparam;                 /*   number of parameters */
   word ndynam;                 /*   number of dynamic locals */
   word nstatic;                /*   number of static locals */
   word fstatic;                /*   index (in global table) of first static */
   struct descrip pname;        /*   procedure name (string qualifier) */
   struct descrip lnames[1];    /*   list of local names (qualifiers) */
   };

struct b_record {               /* record block */
   word title;                  /*   T_Record */
   word blksize;                /*   size of block */
   word id;                     /*   identification number */
#ifdef Concurrent
   word shared;
   word mutexid;
#endif                          /* Concurrent */
   union block *recdesc;        /*   pointer to record constructor */
   struct descrip fields[1];    /*   fields */
   };

/*
 * Alternate uses for procedure block fields, applied to records.
 */
#define nfields nparam          /* number of fields */
#define recnum nstatic          /* record number */
#define recid fstatic           /* record serial number */
#define recname pname           /* record name */

struct b_selem {                /* set-element block */
   word title;                  /*   T_Selem */
   union block *clink;          /*   hash chain link */
   uword hashnum;               /*   hash number */
   struct descrip setmem;       /*   the element */
   };

/*
 * A set header must be a proper prefix of a table header,
 *  and a set element must be a proper prefix of a table element.
 */
struct b_set {                  /* set-header block */
   word title;                  /*   T_Set */
   word size;                   /*   size of the set */
   word id;                     /*   identification number */
#ifdef Concurrent
   word shared;
   word mutexid;
#endif                          /* Concurrent */
   word mask;                   /*   mask for slot num, equals n slots - 1 */
   struct b_slots *hdir[HSegs]; /*   directory of hash slot segments */
   };

struct b_table {                /* table-header block */
   word title;                  /*   T_Table */
   word size;                   /*   current table size */
   word id;                     /*   identification number */
#ifdef Concurrent
   word shared;
   word mutexid;
#endif                          /* Concurrent */
   word mask;                   /*   mask for slot num, equals n slots - 1 */
   struct b_slots *hdir[HSegs]; /*   directory of hash slot segments */
   struct descrip defvalue;     /*   default table element value */
   };

struct b_slots {                /* set/table hash slots */
   word title;                  /*   T_Slots */
   word blksize;                /*   size of block */
   union block *hslots[HSlots]; /*   array of slots (HSlots * 2^n entries) */
   };

struct b_telem {                /* table-element block */
   word title;                  /*   T_Telem */
   union block *clink;          /*   hash chain link */
   uword hashnum;               /*   for ordering chain */
   struct descrip tref;         /*   entry value */
   struct descrip tval;         /*   assigned value */
   };

struct b_tvsubs {               /* substring trapped variable block */
   word title;                  /*   T_Tvsubs */
   word sslen;                  /*   length of substring */
   word sspos;                  /*   position of substring */
   struct descrip ssvar;        /*   variable that substring is from */
   };

struct b_tvtbl {                /* table element trapped variable block */
   word title;                  /*   T_Tvtbl */
   union block *clink;          /*   pointer to table header block */
   uword hashnum;               /*   hash number */
   struct descrip tref;         /*   entry value */
   };

#ifdef EventMon
struct b_tvmonitored {          /* Monitored variable block */
   word title;                  /*   T_Tvmonitored */
   word cur_actv;               /*   current co-expression activation */
   struct descrip tv;           /*   the variable in the other program */
   };
#endif                          /* EventMon */

struct b_external {             /* external block */
   word title;                  /*   T_External */
   word blksize;                /*   size of block */
   word exdata[1];              /*   words of external data */
   };

struct astkblk {                  /* co-expression activator-stack block */
   int nactivators;               /*   number of valid activator entries in
                                   *    this block */
   struct astkblk *astk_nxt;      /*   next activator block */
   struct actrec {                /*   activator record */
      word acount;                /*     number of calls by this activator */
      struct b_coexpr *activator; /*     the activator itself */
      } arec[ActStkBlkEnts];
   };

#ifdef PatternType
struct b_pattern {            /*Pattern header block*/
    word title;             /*T_Pattern*/
    word id;
    word stck_size;         /* size of stack for pattern history during match*/
    union block * pe;           /*   pattern element */
};

struct b_pelem {                      /* Pattern element block */
    word title;                     /* T_Pelem       */
    word pcode;                     /* Indicates Pattern type*/
    union block * pthen;            /*  Pointer to succeeding pointer element*/
    word index;                     /* posn of pattern elem in pointer chain
                                     * (used in image) */
    word *origin_ipc;               /* where elem was constructed
                                     * (used in debugging) */
    struct descrip parameter;           /*   parameter */
};
#endif                                  /* PatternType */

/*
 * The following "generic link list" structure type is useful for
 * at least the Windows temp file list.
 */
struct b_cons {
   word title;                  /* T_Cons */
   union block *data;
   union block *next;
   };


/*
 * Structure for keeping set/table generator state across a suspension.
 */
struct hgstate {                /* hashed-structure generator state */
   int segnum;                  /* current segment number */
   word slotnum;                /* current slot number */
   word tmask;                  /* structure mask before suspension */
   word sgmask[HSegs];          /* mask in use when the segment was created */
   uword sghash[HSegs];         /* hashnum in process when seg was created */
   };


/*
 * Structure for chaining tended descriptors.
 */
struct tend_desc {
   struct tend_desc *previous;
   int num;
   struct descrip d[1]; /* actual size of array indicated by num */
   };

/*
 * Structure for mapping string names of functions and operators to block
 * addresses.
 */
struct pstrnm {
   char *pstrep;
   struct b_proc *pblock;
   };

struct dpair {
   struct descrip dr;
   struct descrip dv;
   };

/*
 * Allocated memory region structure.  Each program has linked lists of
 * string and block regions.
 */
struct region {
   word  size;                          /* allocated region size in bytes */
   char *base;                          /* start of region */
   char *end;                           /* end of the part in use, which */
                                        /*   openregion() moves up */
   char *free;                          /* free pointer */
   char *catfree, *catend;              /* room kept after the last long || result */
   word kept;                           /* live bytes: of a block region, at */
                                        /*   the last collection; of a string */
                                        /*   region, at the last one when it */
                                        /*   was the current region */
   uword *live;                         /* of a block region: a bit for each */
                                        /*   word, set where a live block begins */
   struct region *prev, *next;          /* forms a linked list of regions */
#ifdef Concurrent
   struct region *Tprev, *Tnext;        /* forms a linked list of public regions. i.e not owned by any thread */
#endif                                  /* Concurrent */
   struct region *Gprev, *Gnext;        /* global (all programs) lists */
   };

#ifdef Double
   /*
    * Data type the same size as a double but without alignment requirements.
    */
   struct size_dbl {
       char s[sizeof(double)];
       };
#endif                                  /* Double */


#if COMPILER

/*
 * Structures for the compiler.
 *
 * If you modify struct p_frame, you have to correspondingly modify
 * the struct PF* structures in src/iconc/codegen.c, which are expected
 * to be compatible extensions. Don't forget initialization code.
 */
   struct p_frame {
      struct p_frame *old_pfp;
      struct descrip *old_argp;
      struct descrip *rslt;
      continuation succ_cont;
#ifdef PatternType
      struct b_table *pattern_cache; /* cache variable refs used in a pattern */
#endif                                  /* PatternType */
      struct tend_desc t;
      };

/*
 * The state of a procedure's initial clause.  The concurrent compiler
 *  runs a clause once: a recursive call skips it, other threads wait
 *  for it, and its owner finishes it when it leaves the frame early.
 */
   struct init_clause {
      int done;                         /* the clause has run */
#if ConcurrentCOMPILER
      struct threadstate *owner;        /* the thread running it */
      struct p_frame *frame;            /* its frame */
#endif                                  /* ConcurrentCOMPILER */
      };
   #endif                               /* COMPILER */

/*
 * when debugging is enabled a debug struct is placed after the tended
 *  descriptors in the procedure frame.
 */
struct debug {
   struct b_proc *proc;
   char *old_fname;
   int old_line;
   };

union numeric {                 /* long integers or real numbers */
   word integer;
   double real;
   #ifdef LargeInts
      struct b_bignum *big;
   #endif                               /* LargeInts */
   };

/*
 * We want to support pthreads eventually even under COMPILER.
 * Towards that end, threadstate defined for both COMPILER and VM,
 * but a lot of fields are VM-only.
 */
struct threadstate {

  /*
   * the threadstate is tied not only to a thread, but also to
   * a coexpression (for now!), since there is a one to one mapping
   * between a co-expressn and it is corresponding thread
   * Note: (c is also equavelent to ctx->c)
   */

  struct b_coexpr *c;

#if ConcurrentCOMPILER
  continuation Coexpr_fnc;     /* function containing co-expression code */
#endif                                  /* ConcurrentCOMPILER */

#ifdef Concurrent
   pthread_t tid;
   int Pollctr;

   /*
    * The block of the thread that this state belongs to, whichever of its
    * co-expressions runs; NULL in the main thread.  Only ever compared.
    */
   struct b_coexpr *Threadblk;

   /* used in fload.r: why the thread is counted out of the run-time
    * system, if it is: RtoutLeave or RtoutCall */
   int Rtout;

   /* used in fmath.r, log() */
   double Lastbase;
   double Divisor;

   /* used in fstr.r, map() */
   struct descrip Maps2;
   struct descrip Maps3;
   char Maptab[256];

#ifdef UniconUnicode
   /* used in fstr.r, uq_seek_pos() */
   struct descrip Uqpos_str;
   struct descrip Uqlen_str;
   word Uqlen_n;
   word Uqpos_n;
   word Uqpos_cp;
   word Uqpos_b;
   word Uqsec_b;
   word Uqsec_len;
   word Uqsec_n;
#endif                                  /* UniconUnicode */

   /* used in rposix.r */

#ifdef PosixFns
   char Savedbuf[BUFSIZ];
   int Nsaved;
#endif                                  /* PosixFns */
#endif                                  /* Concurrent */
   /* signal mask? etc. */

   /*
    * VM-specific per-thread variables.
    */
#if !COMPILER
#ifndef Concurrent
   word Lastop;
#endif                                  /* Concurrent */
   struct descrip Value_tmp;      /* TLS  */
   dptr Xargp;                    /* TLS  */
   word Xnargs;                   /* TLS  */
/* struct ef_marker *Efp;       * Expression frame pointer */
/* struct gf_marker *Gfp;       * Generator frame pointer */
/* struct pf_marker *Pfp;       * procedure frame pointer */
/* inst Ipc;                    * Interpreter program counter */
/* inst Oldipc;                  * the previous ipc, fix returned line zero */
/* word *Sp;            * Stack pointer */
/* int Ilevel;                  * Depth of recursion in interp() */
   word *Stack;                         /* Interpreter stack */
   word *Stackend;                      /* End of interpreter stack */
#endif                                  /* !COMPILER */
   dptr Glbl_argp; /*TLS*/                      /* global argp */

   struct descrip Kywd_pos;         /* TLS */
   struct descrip ksub;             /* TLS */
   struct descrip Kywd_ran;        /*  TLS  */
   struct descrip Rng_engine;      /*  TLS: engine behind ?x, or &null */
   word Rng_lcg;                   /*  TLS: built-in generator's parked state */
#ifdef PatternType
   int  K_patindex;                /* TLS */
#endif                                 /* PatternType */


   dptr Field_argp;                     /* TLS -- see comment in imisc.r */

   struct descrip K_current;      /* TLS  */
   int K_errornumber;             /* TLS  */
   int K_level;                   /* TLS  */
   struct descrip K_errortext;    /* TLS  */
   struct descrip K_errorvalue;   /* TLS  */
   int Have_errval;               /* TLS  */
   int T_errornumber;             /* TLS  */
   int T_have_val;
   struct descrip T_errorvalue;   /* TLS  */

#ifdef PosixFns
   struct descrip AmperErrno;  /* TLS */
#endif                                  /* PosixFns */

#ifdef Messaging
   /*
    * The messaging call that the thread makes now; see Mexcept().
    */
   void *M_exceptbuf;           /* jmp_buf that an exception goes to */
   int M_error;                 /* what stopped the call, or 0 */
   int M_connerrno;             /* errno of a failed connect, or 0 */
   int M_waiting;               /* non-zero while libtp may block */
#endif                                  /* Messaging */

  word Line_num,   /* line number for current execution point */
    Column, Lastline, Lastcol; /*TLS*/

  /*  struct tend_desc *Tend;  * chain of tended descriptors */

  struct descrip Eret_tmp;      /* eret value during unwinding */

#ifdef Concurrent
  struct region *Curstring;    /*  separate regions vs shared      */
  struct region *Curblock;     /*     same above     */
#ifdef DescripAmpAllocated
  struct descrip stringtotal;                   /* cumulative total allocation */
  struct descrip blocktotal;                    /* cumulative total allocation */
#else                                   /* DescripAmpAllocated */
  uword stringtotal;                    /* cumulative total allocation */
  uword blocktotal;                     /* cumulative total allocation */
#endif                                  /* DescripAmpAllocated */

#ifdef SerialBatches
  /* serial-number batches, by counter address; see serial_batch() */
  void *Ser_key[SER_SLOTS];
  word Ser_next[SER_SLOTS], Ser_end[SER_SLOTS];
#endif                                  /* SerialBatches */

#ifdef SoftThreads
  int sthrd_tick;
  int sthrd_size;
  int sthrd_cur;
  struct b_coexpr * sthrds[SOFT_THREADS_SIZE];
  struct b_coexpr * owner; /* the co-expression where the thread spawned */
#endif                                  /* SoftThreads */
#endif                                  /* Concurrent */

#ifdef MultiProgram
  struct progstate *pstate;
#endif


/*
 * Structure for chaining threadstate structs.
 * The first node will be for the main thread, it  will be always the first.
 * New nodes will be added to the end of the chain, setting roottstate->prev
 * to point to the last node will make it easy to add at the end. The chain
 * is circular in one direction, backward, but not forward.
 */
  struct threadstate *prev;
  struct threadstate *next;
  };

#if !COMPILER

/*
 * Structures for the interpreter.
 */

/*
 * Declarations for entries in tables associating icode location with
 *  source program location.
 */
struct ipc_fname {
   word ipc_saved;      /* offset of instruction into code region */
   word fname;          /* offset of file name into string region */
   };

struct ipc_line {
   word ipc_saved;      /* offset of instruction into code region */
   int line;            /* line number */
   };

#ifdef MultiProgram
/*
 * Program state encapsulation.  This consists of the VARIABLE parts of
 * many global structures.
 */
struct progstate {
   long hsize;                          /* size of icode, 0 = C|Python|... */
        /* hsize is a constant defined at load time, MT safe */
   struct progstate *parent;
        /* parent is a constant defined at load time, MT safe */
   struct progstate *next;
        /* next is a link list, seldom used, needs mutex */
   struct descrip parentdesc;           /* implicit "&parent" */
        /* parentdesc is a constant defined at load time, MT safe */
   struct descrip eventmask;            /* implicit "&eventmask" */
        /* eventmask is read-only (to me), MT safe */
   struct descrip eventcount;           /* implicit "&eventcount" */
   struct descrip valuemask;
   struct descrip eventcode;            /* &eventcode */
   struct descrip eventval;             /* &eventval */
   struct descrip eventsource;          /* &eventsource */


   /* Systems don't have more than, oh, about 50 signals, eh?
    * Currently in the system there is 40 of them            */
   struct descrip Handlers[41];
   AtomicInt Trap_pending[41];  /* signal caught, handler not yet run */
   int Trap_running[41];        /* handler running; under MTX_HANDLERS */
   /*int Inited; not used anymore */
   AtomicInt signal;
   /*
    * ATTN_SIGNAL when signal is waiting to be reported, ATTN_INTERP when
    * the running interpreter should switch to interp_1, ATTN_TRAP when a
    * trapped signal's handler is waiting to run.  The loop tests this
    * word once.  thread_call is not part of it.
    */
   AtomicInt attention;
#if !HAVE_PROFIL
   /*
    * The clock of E_Tick, see TickGap in interp.r.  It belongs to the
    * program: the interpreter is entered anew at every suspension.
    */
   word Tick_polls;             /* polls to the next look at the clock */
   word Tick_gap;               /* polls between the last two looks */
   long Tick_time;              /* the clock at the last tick, -1 at first */
#endif                                  /* !HAVE_PROFIL */
   /*
    * trapped variable keywords' values
    */
   struct descrip Kywd_err;          /* Probably mutex. not important now */
   struct descrip Kywd_prog;

   struct descrip Kywd_trc;         /* leave global for now   */
   struct b_coexpr *Mainhead;
   char *Lacks;                 /* see lacks_note(); set at load time */
   char *Code;
   char *Ecode;
   word *Records;
   int *Ftabp;
   #ifdef FieldTableCompression
      short Ftabwidth, Foffwidth;
      unsigned char *Ftabcp, *Focp;
      short *Ftabsp, *Fosp;
      int *Fo;
      char *Bm;
   #endif                               /* FieldTableCompression */
   dptr Fnames, Efnames;
   dptr Globals, Eglobals;
   dptr Gnames, Egnames;
   dptr Statics, Estatics;
   int NGlobals, NStatics;
   char *Strcons;
   struct ipc_fname *Filenms, *Efilenms;
   struct ipc_line *Ilines, *Elines;
  struct ipc_line * Current_line_ptr;  /* not used or what ?*/


   #ifdef Graphics
      struct descrip AmperX, AmperY, AmperRow, AmperCol;/* &x, &y, &row, &col */
      struct descrip AmperInterval;                     /* &interval */
      struct descrip LastEventWin;                      /* last Event() win */
      int LastEvFWidth;
      int LastEvLeading;
      int LastEvAscent;
      uword PrevTimeStamp;                              /* previous timestamp */
      uword Xmod_Control, Xmod_Shift, Xmod_Meta;        /* control,shift,meta */
      struct touchinfo AmperTinfo;                      /* what &touch tells */
      struct descrip AmperTouch;                        /* &touch, once read */
      struct descrip Kywd_xwin[2];                      /* &window + ... */

   #ifdef Graphics3D
      struct descrip AmperPick;                         /* &pick */
   #endif                               /* Graphics3D */
   #endif                               /* Graphics */



   AtomicWord Coexp_ser;                      /* this program's serial numbers */
   AtomicWord List_ser;
   AtomicWord Intern_list_ser;
#ifdef PatternType
   AtomicWord Pat_ser;
#endif                                  /* PatternType */
   AtomicWord Set_ser;
   AtomicWord Table_ser;

   word Kywd_time_elsewhere;            /* ???? TLS vs global  &time spent in other programs */
   word Kywd_time_out;                  /* ????  TLS vs global &time at last program switch out */

#ifdef Concurrent
   word mutexid_stringtotal;
   word mutexid_blocktotal;

   struct region *Public_stringregion;         /*  separate regions vs shared */
   struct region *Public_blockregion;          /*     same above     */
#endif                                  /* Concurrent */

   struct region *stringregion;         /*  separate regions vs shared      */
   struct region *blockregion;          /*     same above     */

  /* in case we have separate heaps, i.e ThreadHeap is defined
   * total here will be only for "dead" threads */
#ifdef DescripAmpAllocated
   struct descrip stringtotal;                  /* cumulative total allocation */
   struct descrip blocktotal;                   /* cumulative total allocation */
#else                                   /* DescripAmpAllocated */
   uword stringtotal;                   /* cumulative total allocation */
   uword blocktotal;                    /* cumulative total allocation */
#endif                                  /* DescripAmpAllocated */

   word colltot;                        /*  m      total number of collections */
   word collstat;                       /*  u      number of static collect requests */
   word collstr;                        /*  t      number of string collect requests */
   word collblk;                        /*  ex     number of block collect requests */

   struct descrip K_main;
   struct b_file K_errout;
   struct b_file K_input;
   struct b_file K_output;


   /* dynamic record types */

  int yyy;

  int Longest_dr;
  struct b_proc_list **Dr_arrays;

   /*
    * Function Instrumentation Fields.
    */
#ifdef Arrays
   int (*Cprealarray)(dptr, dptr, word, word);
   int (*Cpintarray)(dptr, dptr, word, word);
#endif                                  /* Arrays */
   int (*Cplist)(dptr, dptr, word, word);
   int (*Cpset)(dptr, dptr, word);
   int (*Cptable)(dptr, dptr, word);
   void (*EVstralc)(word);
#ifdef TSTATARG
   int (*Interp)(int,dptr, struct threadstate*);
#else                                    /* TSTATARG */
   int (*Interp)(int,dptr);
#endif                                   /* TSTATARG */
   int (*Cnvcset)(dptr,dptr);
   int (*Cnvint)(dptr,dptr);
   int (*Cnvreal)(dptr,dptr);
   int (*Cnvstr)(dptr,dptr);
   int (*Cnvtcset)(struct b_cset *,dptr,dptr);
   int (*Cnvtstr)(char *,dptr,dptr);
   void (*Deref)(dptr,dptr);
   struct b_bignum * (*Alcbignum)(word);
   struct b_cset * (*Alccset)();
#ifdef UniconUnicode
   struct b_cset * (*Alccset_n)(word);
#endif                                  /* UniconUnicode */
   struct b_file * (*Alcfile)(FILE*,int,dptr);
   union block * (*Alchash)(int);
   struct b_slots * (*Alcsegment)(word);
#ifdef PatternType
   struct b_pattern * (*Alcpattern)(word);
   struct b_pelem * (*Alcpelem)(word, word *);
   int (*Cnvpattern)(dptr,dptr);
   int (*Internalmatch)(char*,int,int,struct descrip,
                       struct b_pelem*,int*,int*,int,int);
#endif                                  /* PatternType */
   struct b_list *(*Alclist_raw)(uword,uword);
   struct b_list *(*Alclist)(uword,uword);
   struct b_lelem *(*Alclstb)(uword,uword,uword);
#ifndef DescriptorDouble
   struct b_real *(*Alcreal)(double);
#endif                                  /* DescriptorDouble */
   struct b_record *(*Alcrecd)(int, union block *);
   struct b_refresh *(*Alcrefresh)(word *, int, int);
   struct b_selem *(*Alcselem)(dptr, uword);
   char *(*Alcstr)(char *, word);
   struct b_tvsubs *(*Alcsubs)(word, word, dptr);
   struct b_telem *(*Alctelem)(void);
   struct b_tvtbl *(*Alctvtbl)(dptr, dptr, uword);
   struct b_tvmonitored *(*Alctvmonitored) (dptr);
   void (*Deallocate)(union block *);
   char * (*Reserve)(int, word);

   struct threadstate *tstate, maintstate;

   };
#endif                                  /* MultiProgram */

/*
 * Frame markers
 */
struct ef_marker {              /* expression frame marker */
   inst ef_failure;             /*   failure ipc */
   struct ef_marker *ef_efp;    /*   efp */
   struct gf_marker *ef_gfp;    /*   gfp */
   word ef_ilevel;              /*   ilevel */
   };

struct pf_marker {              /* procedure frame marker */
   word pf_nargs;               /*   number of arguments */
   struct pf_marker *pf_pfp;    /*   saved pfp */
   struct ef_marker *pf_efp;    /*   saved efp */
   struct gf_marker *pf_gfp;    /*   saved gfp */
   dptr pf_argp;                /*   saved argp */
   inst pf_ipc;                 /*   saved ipc */
   word pf_ilevel;              /*   saved ilevel */
   dptr pf_scan;                /*   saved scanning environment */
#ifdef PatternType
    struct b_table *pattern_cache; /* used to cache the variable references used in a pattern*/
#endif                                  /* PatternType */

   struct descrip pf_locals[1]; /*   descriptors for locals */
   };

struct gf_marker {              /* generator frame marker */
   word gf_gentype;             /*   type */
   struct ef_marker *gf_efp;    /*   efp */
   struct gf_marker *gf_gfp;    /*   gfp */
   inst gf_ipc;                 /*   ipc */
   struct pf_marker *gf_pfp;    /*   pfp */
   dptr gf_argp;                /*   argp */
   };

/*
 * Generator frame marker dummy -- used only for sizing "small"
 *  generator frames where procedure information need not be saved.
 *  The first five members here *must* be identical to those for
 *  gf_marker.
 */
struct gf_smallmarker {         /* generator frame marker */
   word gf_gentype;             /*   type */
   struct ef_marker *gf_efp;    /*   efp */
   struct gf_marker *gf_gfp;    /*   gfp */
   inst gf_ipc;                 /*   ipc */
   };

/*
 * b_iproc blocks are used to statically initialize information about
 *  functions.  They are identical to b_proc blocks except for
 *  the pname field which is a sdescrip (simple/string descriptor) instead
 *  of a descrip.  This is done because unions cannot be initialized.
 */

struct b_iproc {                /* procedure block */
   word ip_title;               /*   T_Proc */
   word ip_blksize;             /*   size of block */
   int (*ip_entryp)();          /*   entry point (code) */
   word ip_nparam;              /*   number of parameters */
   word ip_ndynam;              /*   number of dynamic locals */
   word ip_nstatic;             /*   number of static locals */
   word ip_fstatic;             /*   index (in global table) of first static */

   struct sdescrip ip_pname;    /*   procedure name (string qualifier) */
   struct descrip ip_lnames[1]; /*   list of local names (qualifiers) */
   };
#endif                                  /* COMPILER */

struct b_coexpr {               /* co-expression stack block */
   word title;                  /*   T_Coexpr */
   word size;                   /*   number of results produced */
   word id;                     /*   identification number */
   word status;                 /*   status (native/posix, sync/async,  etc) */
#ifdef Concurrent
   word shared;
   word mutexid;
   struct descrip *handdata;     /*   result just handed  to the current ce */
   struct descrip cequeue;       /*   CEs waiting to receive results   */
   struct descrip inbox, outbox; /*   pending send/receive queues */
   struct descrip rngeng;        /*   creator's &random engine, until a new thread takes it */
   word ini_blksize, ini_ssize;  /*   initial blksize and string size to want */

#ifdef SoftThreads
  int sthrd_tick;
  struct b_coexpr * parent;
#endif                                  /* SoftThreads */

#endif                                  /* Concurrent */
#ifdef EventMon
   word actv_count;             /*   number of times activated using EvGet() */
#endif                          /* EventMon */
   struct b_coexpr *nextstk;    /*   pointer to next allocated stack */
   struct tend_desc *es_tend;   /*   current tended pointer */
   dptr es_argp;                /*   current argument pointer */
   dptr tvalloc;                /*   where to place transmitted value */
   struct descrip freshblk;     /*   refresh block pointer */
   struct astkblk *es_actstk;   /*   pointer to activation stack structure */
   int coexp_act;               /*   used to pass signal across activations */
                                /*   back to whomever activates, if they care */
#if COMPILER
   continuation fnc;            /*   function containing co-expression code */
   struct p_frame *es_pfp;      /*   current procedure frame pointer */
   char *file_name;             /*   current file name */
   word line_num;               /*   current line_number */
   char *es_cslimit;            /*   C stack low limit in this block, or NULL */
/* see p_frame pf below */
#else                                   /* COMPILER */
   struct pf_marker *es_pfp;    /*   current pfp */
   struct ef_marker *es_efp;    /*   efp */
   struct gf_marker *es_gfp;    /*   gfp */
   inst es_ipc;                 /*   ipc */
   inst es_oldipc;              /*   oldipc */
   word es_ilevel;              /*   interpreter level */
   word *es_sp;                 /*   sp */
   word *es_stack;              /*   beginning of interpreter stack */
   word *es_stackend;           /*   end of interpreter stack */
   word Lastop;

   #ifdef MultiProgram
      struct progstate *program;
   #endif                               /* MultiProgram */
#endif                                  /* COMPILER */

#ifdef PthreadCoswitch
/* from the Icon pthreads-based co-expression implementation. */
   pthread_t thread;    /* thread ID (thread handle) */
   sem_t sema;          /* synchronization semaphore (if unnamed) */
   sem_t *semp;         /* pointer to semaphore */
   AtomicInt alive;     /* set zero when thread is to die; read by other threads */

   int tmplevel;
   int have_thread;
#ifdef Graphics3D
   void *glbaton[4];    /* an OpenGL context handed to this thread */
#endif                                  /* Graphics3D */
#ifdef Concurrent
   struct threadstate *tstate;
   int isProghead;
#endif                                  /* Concurrent */
#endif                                  /* PthreadCoswitch */

     word cstate[CStateSize];   /*   C state information (registers, etc.) */
#if COMPILER
   struct p_frame pf;           /*   initial procedure frame */
#endif
/* WARNING:   pf ^ _must_ be the LAST item in b_coexpr
 * es_pfp points ^ HERE, so
 * the new pframes will be put _right_ after this!
 * anything you add after pf will be _clobbered_
 * ref: rcoexpr.r: sblkp->es_pfp = &sblkp->pf;
 * ref: rstructs.h, 2001 version
 */
   }; /* b_coexpr */

struct b_refresh {              /* co-expression refresh block */
   word title;                  /*   T_Refresh */
   word blksize;                /*   size of block */
   word nlocals;                /*   number of local variables */
#if COMPILER
   word nargs;                  /*   number of arguments */
   word ntemps;                 /*   number of temporary descriptors */
   word wrk_size;               /*   size of non-descriptor work area */
#else                                   /* COMPILER */
   word *ep;                    /*   entry point */
   struct pf_marker pfmkr;      /*   marker for enclosing procedure */
#endif                                  /* COMPILER */
   struct descrip elems[1];     /*   args and locals (VM: including Arg0) */
   };

union block {                   /* general block */
#ifndef DescriptorDouble
   struct b_real Real;
#endif                                  /* DescriptorDouble */
   struct b_cset Cset;
   struct b_file File;
   struct b_proc Proc;
   struct b_record Record;
   struct b_list List;
   struct b_lelem Lelem;
   struct b_set Set;
   struct b_selem Selem;
   struct b_table Table;
   struct b_telem Telem;
   struct b_tvsubs Tvsubs;
   struct b_tvtbl Tvtbl;
#ifdef EventMon
   struct b_tvmonitored Tvmonitored;
#endif                                  /* EventMon */
   struct b_refresh Refresh;
   struct b_coexpr Coexpr;
   struct b_external External;
   struct b_slots Slots;

#ifdef PatternType
   struct b_pattern Pattern;
   struct b_pelem Pelem;
#endif                                  /* PatternType */
#ifdef LargeInts
   struct b_bignum Lrgint;
#endif                          /* LargeInts */
#ifdef Arrays
   struct b_intarray Intarray;
   struct b_realarray Realarray;
#endif                                  /* Arrays */
   struct b_mask Mask;
   };

#ifdef PseudoPty
struct ptstruct {
#if NT
   HANDLE master_read, master_write;
   HANDLE slave_pid;
#else                                   /* WIN32 */
   int master_fd, slave_fd;             /* master, slave pty file descriptor */
   pid_t slave_pid;                     /* process id of slave  */
#endif                                  /* WIN32 */

   char slave_filename[256];/* pty slave filename associated with master pty */
};
#endif                                  /* PseudoPty */

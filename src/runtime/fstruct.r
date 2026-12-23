/*
 * File: fstruct.r
 *  Contents: delete, get, key, insert, list, member, pop, pull, push, put,
 *  set, table, constructor
 */

"delete(x1, x2) - delete element x2 from set, table, or list x1 if it is there"
" (always succeeds and returns x1)."

function{1} delete(s, x[n])
   abstract {
      return type(s) ** (set ++ table ++ list)
      }

   /*
    * The technique and philosophy here are the same
    *  as used in insert - see comment there.
    */
   type_case s of {
      set:
         body {
            register uword hn;
            register union block **pd;
            int res, argc;
            struct descrip nullkey;
            dptr keys = x;
            int nkeys = n;

            if (nkeys == 0) {           /* no key given: it defaults to &null */
               nullkey = nulldesc;
               keys = &nullkey;
               nkeys = 1;
               }
            MUTEX_LOCKBLK_CONTROLLED(BlkD(s, Set), "delete(): lock set");
            for (argc = 0; argc < nkeys; argc++) {
               hn = hash(keys+argc);
               pd = memb(BlkLoc(s), keys + argc, hn, &res);
               if (res == 1) {
                  /*
                   * The element is there so delete it.
                   */
                  *pd = Blk(*pd, Selem)->clink;
                  BlkD(s, Set)->size--;
                  }
               EVValD(&s, E_Sdelete);
               EVValD(keys+argc, E_Sval);
               }
            MUTEX_UNLOCKBLK(BlkD(s, Set), "delete(): unlock set");
            return s;
            }
      table:
         body {
            register union block **pd;
            register uword hn;
            int res, argc;
            struct descrip nullkey;
            dptr keys = x;
            int nkeys = n;

            if (nkeys == 0) {           /* no key given: it defaults to &null */
               nullkey = nulldesc;
               keys = &nullkey;
               nkeys = 1;
               }
            MUTEX_LOCKBLK_CONTROLLED(BlkD(s, Table), "delete(): lock table");
            for (argc = 0; argc < nkeys; argc++) {
               hn = hash(keys+argc);
               pd = memb(BlkLoc(s), keys+argc, hn, &res);
               if (res == 1) {
                  /*
                   * The element is there so delete it.
                   */
                  *pd = Blk(*pd,Telem)->clink;
                  BlkD(s,Table)->size--;
                  }
               EVValD(&s, E_Tdelete);
               EVValD(keys+argc, E_Tsub);
               }
            MUTEX_UNLOCKBLK(BlkD(s, Table), "delete(): unlock table");
            return s;
            }
      list:
         body {
            tended struct b_list *hp; /* work in progress */
            tended struct descrip d;
            C_integer cnv_x;
            int i, size, argc;

            MUTEX_LOCKBLK_CONTROLLED(BlkD(s, List), "delete(): lock list");
#ifdef Arrays
            /* Convert under the lock, so two threads cannot both convert this list. */
            if (BlkD(s,List)->listtail==NULL)
               if (arraytolist(&s)!=Succeeded) {
                  MUTEX_UNLOCKBLK(BlkD(s, List), "delete(): unlock list");
                  runerr(0);
                  }
#endif                                  /* Arrays*/

            for (argc = 0; argc < n; argc++) {
               if (!cnv:C_integer(x[argc], cnv_x)) runerr(101, x[argc]);
               hp = BlkD(s, List);
               size = hp->size;
               if (cnv_x < 0 )
                  cnv_x = size +  cnv_x + 1;
               for (i = 1; i <= size; i++) {
                  c_get(hp, &d);
                  if (i != cnv_x)
                     c_put(&s, &d);
                  }
               EVValD(&s, E_Ldelete);
               EVVal(cnv_x, E_Lsub);
               }
            MUTEX_UNLOCKBLK(BlkD(s, List), "delete(): unlock list");
            return s;
            }
#if defined(Dbm) || defined(Messaging)
      file:
         body {
            C_integer cnv_x;
            int argc;

#ifdef Dbm
            if (BlkD(s,File)->status & Fs_Dbm) {
               DBM *db;
               datum key;
               db = BlkD(s,File)->fd.dbm;
               for (argc = 0; argc < n; argc++) {
                  key.dsize = StrLen(x[argc]); key.dptr = StrLoc(x[argc]);
                  dbm_delete(db, key);
                  }
               return s;
               }
            else
#endif

#ifdef Messaging
            if ((BlkD(s,File)->status & Fs_Messaging)) {
               struct MFile *mf = BlkD(s,File)->fd.mf;
               if (strcmp(mf->tp->uri.scheme, "pop") != 0) {
                  runerr(1213, s);
                  }
               for (argc=0; argc<n; argc++) {
                  if (!cnv:C_integer(x[argc], cnv_x)) runerr(101, x[argc]);

                  if (Mpop_delete(mf, cnv_x) < 0) {
                     runerr(1212, s);
                     }
                  }
               return s;
               }
            else
#endif                                  /* Messaging */
               runerr(1208, s);

            }
#endif
      default:
         runerr(122, s)
      }
end


/*
 * c_get - convenient C-level access to the get function
 *  returns 0 on failure, otherwise fills in res
 */
int c_get(struct b_list *hp, struct descrip *res)
{
   register word i;
   register struct b_lelem *bp;

   /*
    * Fail if the list is empty.
    */
   if (hp->size <= 0)
      return 0;

   /*
    * Point bp at the first list block.  If the first block has no
    *  elements in use, point bp at the next list block.
    */
   bp = (struct b_lelem *) hp->listhead;
   if (bp->nused <= 0) {
      bp = (struct b_lelem *) bp->listnext;
      hp->listhead = (union block *) bp;
      bp->listprev = (union block *) hp;
      }

   /*
    * Locate first element and assign it to result for return.
    */
   i = bp->first;
   *res = bp->lslots[i];

   /*
    * Set bp->first to new first element, or 0 if the block is now
    *  empty.  Decrement the usage count for the block and the size
    *  of the list.
    */
   if (++i >= bp->nslots)
      i = 0;
   bp->first = i;
   bp->nused--;
   hp->size--;

   return 1;
}

#begdef GetOrPop(get_or_pop)
#get_or_pop "(x) - " #get_or_pop " an element from the left end of list x."
/*
 * get(L) - get an element from end of list L.
 *  Identical to pop(L).
 */
function{0,1} get_or_pop(x,i)
   if !def:C_integer(i, 1L) then
      runerr(101, i)

   type_case x of {
      list: {

         abstract {
            return store[type(x).lst_elem]
            }

         body {
            int j;
            tended struct b_list *hp;
            if (i <= 0)
            fail;

            EVValD(&x, E_Lget);
            MUTEX_LOCKBLK_CONTROLLED(BlkD(x, List), "get() lock list");
#ifdef Arrays
            /* Convert under the lock, so two threads cannot both convert this list. */
            if (BlkD(x, List)->listtail==NULL)
               if (arraytolist(&x)!=Succeeded) {
                  MUTEX_UNLOCKBLK(BlkD(x, List), "get(): unlock list");
                  runerr(0);
                  }
#endif                                  /* Arrays*/
            hp = BlkD(x, List);
            for(j=0;j<i;j++)
               if (!c_get(hp, &result)){
                  MUTEX_UNLOCKBLK(hp, "get(): unlock list");
                  fail;
                  }
            MUTEX_UNLOCKBLK(hp, "get(): unlock list");
            return result;
            }
         }
#ifdef Messaging
      file: {
         abstract {
            return string
            }
         body {
            char buf[100];
            struct MFile* mf;
            struct Mpoplist* mpl;
            unsigned int msgnum;

            if (!(BlkD(x,File)->status & Fs_Messaging)) {
               runerr(1213, x);
               }
            mf = BlkD(x,File)->fd.mf;
            if (strcmp(mf->tp->uri.scheme, "pop") != 0) {
               runerr(1213, x);
               }

            /* Determine the next undeleted message */
            mpl = (struct Mpoplist*)mf->data;
            if (mpl == NULL || mpl->next == mpl) {
               fail;
               }
            msgnum = mpl->next->msgnum;

            snprintf(buf, sizeof(buf), "%u", msgnum);
            switch (Mpop_retrieve(mf, buf, &result)) {
               case 1:  break;
               case 0:  fail;
               case -2: runerr(0);
               default: runerr(1212, x);
               }

            /* Delete the message we just read */
            Mpop_delete(mf, 1);

            return result;
            }
         }
#endif                                  /* Messaging */
      default:
         runerr(108, x)
      }
end
#enddef

GetOrPop(get) /* get(x) - get an element from the left end of list x. */
GetOrPop(pop) /* pop(x) - pop an element from the left end of list x. */


"key(T) - generate successive keys (entry values) from table T."

function{*} key(t)
   type_case t of {
      table: {
         abstract {
            return store[type(t).tbl_key]
         }
         inline {
            tended union block *ep;
            struct hgstate state;

            EVValD(&t, E_Tkey);
            for (ep = hgfirst(BlkLoc(t), &state); ep != 0;
                 ep = hgnext(BlkLoc(t), &state, ep)) {
               EVValD(&(Blk(ep,Telem)->tref), E_Tsub);
               suspend ep->Telem.tref;
            }
            fail;
            }
      }
      list: {
         abstract { return integer }
         inline {
            C_integer i;
            for(i=1; i<=BlkD(t, List)->size; i++) suspend C_integer i;
            fail;
            }
         }
      record: {
         abstract { return string }
         inline {
            C_integer i=0, sz = Blk(BlkD(t,Record)->recdesc,Proc)->nfields;
            if (sz > 0) {
               struct descrip d;
               d = Blk(BlkD(t,Record)->recdesc,Proc)->lnames[0];
               if ((StrLen(d) != 3) || strncmp(StrLoc(d),"__s",3))
                  suspend d;
               if (sz > 1) {
                  d = Blk(BlkD(t,Record)->recdesc,Proc)->lnames[1];
                  if ((StrLen(d) != 3) || strncmp(StrLoc(d),"__m",3))
                  suspend Blk(BlkD(t,Record)->recdesc,Proc)->lnames[1];
                  i = 2;
                  while(i<sz) {
                     suspend Blk(BlkD(t,Record)->recdesc,Proc)->lnames[i];
                     i++;
                     }
                  }
               }
            fail;
            }
         }
#if defined(Dbm) || defined(Messaging) || defined(PosixFns)
      file: {
         abstract {
            return string
         }
         inline {
            word status;
            status = BlkD(t,File)->status;
#ifdef Dbm
            if (status & Fs_Dbm) {
               DBM *db;
               datum key;
               db = BlkD(t,File)->fd.dbm;
               for (key = dbm_firstkey(db); key.dptr != NULL;
                    key = dbm_nextkey(db)) {
                  Protect(StrLoc(result) = alcstr(key.dptr, key.dsize),runerr(0));
                  SetStrLen(result, key.dsize);
                  suspend result;
                  }
               fail;
               }
#endif                                  /* Dbm */
#ifdef Messaging
            if (status & Fs_Messaging) {
                  struct MFile *mf = BlkD(t,File)->fd.mf;
                  tended struct descrip hdr;
                  word off, eol, colon, hlen;
                  int has_msg;
                  char *h;

                  if ((mf->resp == NULL) && !MFIN(mf, READING)){
                     Mstartreading(mf);
                     }

                  if (mf->resp == NULL)
                     fail;

                  /*
                   * Take what is needed from the response before the
                   * first suspend: the file may be closed, and the
                   * response freed, before this generator is resumed.
                   */
                  has_msg = (mf->resp->msg != NULL && strlen(mf->resp->msg) > 0);
                  hdr = emptystr;
                  if (mf->resp->header != NULL) {
                     hlen = strlen(mf->resp->header);
                     Protect(StrLoc(hdr) = alcstr(mf->resp->header, hlen),
                             runerr(0));
                     SetStrLen(hdr, hlen);
                     }

                  Protect(StrLoc(result) = alcstr("Status-Code", 11),runerr(0));
                  SetStrLen(result, 11);
                  suspend result;

                  if (has_msg) {
                     Protect(StrLoc(result) = alcstr("Reason-Phrase", 13),runerr(0));
                     SetStrLen(result, 13);
                     suspend result;
                     }

                  /*
                   * The header comes from the server.  Produce the name
                   * of each line that has one; skip lines with no colon
                   * rather than trusting every line to be well formed.
                   */
                  hlen = StrLen(hdr);
                  for (off = 0; off < hlen; off = eol) {
                     h = StrLoc(hdr);

                     /* Skip to first letter of field name */
                     while (off < hlen && (h[off] == ' ' || h[off] == '\r' ||
                                           h[off] == '\n'))
                        off++;

                     for (eol = off; eol < hlen && h[eol] != '\r' &&
                             h[eol] != '\n'; eol++);
                     for (colon = off; colon < eol && h[colon] != ':'; colon++);

                     if (colon > off && colon < eol) {
                        StrLoc(result) = h + off;
                        SetStrLen(result, colon - off);
                        suspend result;
                        }
                     }
                  fail;
                  }
#endif                                  /* Messaging */
#ifdef PosixFns
            {
               int peek_i, peek_n;
#ifdef Concurrent
               word peek_mtx = BlkD(t,File)->mutexid;
#endif                                  /* Concurrent */
               if (status == 0)
                  runerr(174, t);         /* a closed handle */
#if HAVE_LIBSSL
               if (status & Fs_Crypto) {
                  struct CryptoFile *cf, *cf_id = NULL;
#ifdef Concurrent
                  MUTEX_LOCKID_CONTROLLED(peek_mtx);
#endif                                  /* Concurrent */
                  peek_i = 0;
                  for (;;) {
                     status = BlkD(t,File)->status;
                     cf = BlkD(t,File)->fd.cf;
                     if (cf == NULL || (status & Fs_Crypto) == 0 ||
                         (peek_i != 0 && cf != cf_id)) {
#ifdef Concurrent
                        MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                        if (peek_i == 0)
                           runerr(174, t);
                        fail;
                        }
                     cf_id = cf;
                     peek_n = crypto_peek_key_nth(cf, peek_i, &result);
                     if (peek_n < 0) {
#ifdef Concurrent
                        MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                        runerr(0);
                        }
                     if (peek_n == 0) {
#ifdef Concurrent
                        MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                        fail;
                        }
                     peek_i = peek_n;
#ifdef Concurrent
                     MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                     suspend result;
#ifdef Concurrent
                     MUTEX_LOCKID_CONTROLLED(peek_mtx);
#endif                                  /* Concurrent */
                     }
                  }
#endif                                  /* HAVE_LIBSSL */
#if HAVE_LIBSSH
               if (status & Fs_SSH) {
                  struct SSHfile *sshf, *ssh_id = NULL;
#ifdef Concurrent
                  MUTEX_LOCKID_CONTROLLED(peek_mtx);
#endif                                  /* Concurrent */
                  peek_i = 0;
                  for (;;) {
                     status = BlkD(t,File)->status;
                     sshf = BlkD(t,File)->fd.sshf;
                     if (sshf == NULL || (status & Fs_SSH) == 0 ||
                         (peek_i != 0 && sshf != ssh_id)) {
#ifdef Concurrent
                        MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                        if (peek_i == 0)
                           runerr(174, t);
                        fail;
                        }
                     ssh_id = sshf;
                     peek_n = ssh_peek_key_nth(sshf, peek_i, &result);
                     if (peek_n < 0) {
#ifdef Concurrent
                        MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                        runerr(0);
                        }
                     if (peek_n == 0) {
#ifdef Concurrent
                        MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                        fail;
                        }
                     peek_i = peek_n;
#ifdef Concurrent
                     MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                     suspend result;
#ifdef Concurrent
                     MUTEX_LOCKID_CONTROLLED(peek_mtx);
#endif                                  /* Concurrent */
                     }
                  }
#endif                                  /* HAVE_LIBSSH */
#if HAVE_LIBSSL
               if ((status & Fs_Encrypt) && (status & Fs_Socket)) {
                  SSL *ssl, *ssl_id = NULL;
                  uword peek_gen = 0;
#ifdef Concurrent
                  MUTEX_LOCKID_CONTROLLED(peek_mtx);
#endif                                  /* Concurrent */
                  peek_i = 0;
                  for (;;) {
                     status = BlkD(t,File)->status;
                     ssl = BlkD(t,File)->fd.ssl;
                     if (ssl == NULL ||
                         ((status & Fs_Encrypt) == 0) ||
                         ((status & Fs_Socket) == 0) ||
                         (peek_i != 0 &&
                          (ssl != ssl_id ||
                           BlkD(t,File)->sock_gen != peek_gen))) {
#ifdef Concurrent
                        MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                        if (peek_i == 0)
                           runerr(174, t);
                        fail;
                        }
                     ssl_id = ssl;
                     peek_gen = BlkD(t,File)->sock_gen;
                     peek_n = tls_peek_key_nth(BlkD(t,File), peek_i, &result);
                     if (peek_n < 0) {
#ifdef Concurrent
                        MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                        runerr(0);
                        }
                     if (peek_n == 0) {
#ifdef Concurrent
                        MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                        fail;
                        }
                     peek_i = peek_n;
#ifdef Concurrent
                     MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                     suspend result;
#ifdef Concurrent
                     MUTEX_LOCKID_CONTROLLED(peek_mtx);
#endif                                  /* Concurrent */
                     }
                  }
#endif                                  /* HAVE_LIBSSL */
               if (status & Fs_Socket) {
                  int s, peek_fd = -1;
                  uword peek_gen = 0;
#ifdef Concurrent
                  MUTEX_LOCKID_CONTROLLED(peek_mtx);
#endif                                  /* Concurrent */
                  peek_i = 0;
                  for (;;) {
                     status = BlkD(t,File)->status;
                     if ((status & Fs_Socket) == 0) {
#ifdef Concurrent
                        MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                        if (peek_i == 0)
                           runerr(174, t);
                        fail;
                        }
#if HAVE_LIBSSL
                     if (status & Fs_Encrypt) {
                        SSL *ssl = BlkD(t,File)->fd.ssl;
                        if (ssl == NULL) {
#ifdef Concurrent
                           MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                           if (peek_i == 0)
                              runerr(174, t);
                           fail;
                           }
                        s = SSL_get_fd(ssl);
                        }
                     else
#endif                                  /* HAVE_LIBSSL */
                        s = BlkD(t,File)->fd.fd;
                     /*
                      * peek_i != 0: a closed handle already raised 174
                      * above, so identity mismatch cannot take that path.
                      */
                     if (peek_i != 0 &&
                         (s != peek_fd ||
                          BlkD(t,File)->sock_gen != peek_gen)) {
#ifdef Concurrent
                        MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                        fail;
                        }
                     peek_fd = s;
                     peek_gen = BlkD(t,File)->sock_gen;
                     peek_n = sock_peek_key_nth(s, peek_i, &result);
                     if (peek_n < 0) {
#ifdef Concurrent
                        MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                        runerr(0);
                        }
                     if (peek_n == 0) {
#ifdef Concurrent
                        MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                        fail;
                        }
                     peek_i = peek_n;
#ifdef Concurrent
                     MUTEX_UNLOCKID(peek_mtx);
#endif                                  /* Concurrent */
                     suspend result;
#ifdef Concurrent
                     MUTEX_LOCKID_CONTROLLED(peek_mtx);
#endif                                  /* Concurrent */
                     }
                  }
            }
#endif                                  /* PosixFns */
            runerr(122, t);
            }
         }
#endif                                  /* Dbm || Messaging || PosixFns */
   default: {
      runerr(124, t)
      }
}
end


/*
 * Insert an array of alternating keys and values into a table.
 */
int c_inserttable(union block **pbp, int n, dptr x)
{
   tended struct descrip s;
   union block **pd;
   struct b_telem *te;
   register uword hn;
   int res, argc;

   s.dword = D_Table;
   BlkLoc(s) = *pbp;
   /* n could be odd, the code below makes sure the last value defaults to null in such case */
   for(argc=0; argc<n; argc+=2) {
      hn = hash(x+argc);

      /* get this now because can't tend pd */
      Protect(te = alctelem(), return -1);

      pd = memb(*pbp, x+argc, hn, &res);        /* search table for key */
      if (res == 0) {
         /*
          * The element is not in the table - insert it.
          */
         Blk(*pbp, Table)->size++;
         te->clink = *pd;
         *pd = (union block *)te;
         te->hashnum = hn;
         te->tref = x[argc];
         if (argc + 1 < n)
            te->tval = x[argc+1];
         else /* if n is odd, a null is used as a default value */
            te->tval = nulldesc;
         if (TooCrowded(*pbp))
            hgrow(*pbp);
         }
      else {
         /*
          * We found an existing entry; just change its value.
          */
         deallocate((union block *)te);
         te = (struct b_telem *) *pd;
         if (argc + 1 < n)
            te->tval = x[argc+1];
         else
            te->tval = nulldesc;
         }
      EVValD(&s, E_Tinsert);
      EVValD(x+argc, E_Tsub);
      }
   return 0;
}

"insert(x1, x2, x3) - insert element x2 into set or table x1 if not already there."
" If x1 is a table, the assigned value for element x2 is x3."
" (always succeeds and returns x1)."

function{1} insert(s, x[n])
   type_case s of {

      set: {
         abstract {
            /* with no key, the key is &null */
            store[type(s).set_elem] = type(x) ++ null
            return type(s)
            }

         body {
            tended union block *bp, *bp2;
            register uword hn;
            int res, argc;
            struct descrip nullkey;
            dptr keys = x;
            int nkeys = n;
            struct b_selem *se;
            register union block **pd;

            if (nkeys == 0) {           /* no key given: it defaults to &null */
               nullkey = nulldesc;
               keys = &nullkey;
               nkeys = 1;
               }
            MUTEX_LOCKBLK_CONTROLLED(BlkD(s, Set), "insert(): lock set");

            for(argc=0;argc<nkeys;argc++) {
               bp = BlkLoc(s);
               hn = hash(keys+argc);
               /*
                * If x is a member of set s then res will have the value 1,
                *  and pd will have a pointer to the pointer
                *  that points to that member.
                *  If x is not a member of the set then res will have
                *  the value 0 and pd will point to the pointer
                *  which should point to the member - thus we know where
                *  to link in the new element without having to do any
                *  repetitive looking.
                */

               /* get this now because can't tend pd */
               Protect(se = alcselem(keys+argc, hn), runerr(0));

               pd = memb(bp, keys+argc, hn, &res);
               if (res == 0) {
                  /*
                   * The element is not in the set - insert it.
                   */
                  addmem((struct b_set *)bp, se, pd);
                  if (TooCrowded(bp))
                     hgrow(bp);
                  }
               else
                  deallocate((union block *)se);

               EVValD(&s, E_Sinsert);
               EVValD(keys+argc, E_Sval);
               }
            MUTEX_UNLOCKBLK(BlkD(s, Set), "insert(): unlock set");
            return s;
            }
         }

      list: {
         abstract {
            store[type(s).lst_elem] = type(x)
            return type(s)
            }
         body {
            tended struct b_list *hp; /* work in progress */
            tended struct descrip d;
            C_integer cnv_x;
            word i, j, size, argc;

            MUTEX_LOCKBLK_CONTROLLED(BlkD(s, List), "insert(): lock list");
#ifdef Arrays
            /* Convert under the lock, so two threads cannot both convert this list. */
            if (BlkD(s,List)->listtail==NULL)
               if (arraytolist(&s)!=Succeeded) {
                  MUTEX_UNLOCKBLK(BlkD(s, List), "insert(): unlock list");
                  runerr(0);
                  }
#endif                                  /* Arrays*/

            for(argc=0;argc<n;argc+=2) {
               hp = BlkD(s, List);
               /*
                * Make sure that subscript x is in range.
                */
               if (!cnv:C_integer(x[argc], cnv_x)) {
                  if (cnv:integer(x[argc],x[argc])){
                     MUTEX_UNLOCKBLK(BlkD(s, List), "insert(): unlock list");
                     fail;
                     }
                  runerr(101, x[argc]);
                  }
               size = hp->size;
               i = cvpos((long)cnv_x, size);
               if (i == CvtFail || i > size+1){
                  MUTEX_UNLOCKBLK(BlkD(s, List), "insert(): unlock list");
                  fail;
                  }

               /*
                * Perform i-1 rotations so that the position to be inserted
                * is at the front/back
                */
               for (j = 1; j < i; j++) {
                  c_get(hp, &d);
                  c_put(&s, &d);
                  }

               /*
                * Put the element to insert on the back
                */
               if (argc+1 < n)
                  c_put(&s, x+argc+1);
               else
                  c_put(&s, &nulldesc);

               /*
                * Perform size - (i-1) more rotations to slide everything back
                * where it was originally
                */
               for (j = i; j <= size; j++) {
                  c_get(hp, &d);
                  c_put(&s, &d);
                  }
               }
            MUTEX_UNLOCKBLK(BlkD(s, List), "insert(): unlock list");
            return s;
            }
         }
      table: {
         abstract {
            /* a missing key or value is &null */
            store[type(s).tbl_key] = type(x) ++ null
            store[type(s).tbl_val] = type(x) ++ null
            return type(s)
            }

         body {
            tended union block *bp;
            struct descrip nullkey;
            dptr keys = x;
            int nkeys = n;

            if (nkeys == 0) {           /* no key given: it defaults to &null */
               nullkey = nulldesc;
               keys = &nullkey;
               nkeys = 1;
               }
            MUTEX_LOCKBLK_CONTROLLED(BlkD(s, Table), "insert(): lock table");
            bp = BlkLoc(s);
            if (c_inserttable(&bp, nkeys, keys) == -1) runerr(0);
            MUTEX_UNLOCKBLK(BlkD(s, Table), "insert(): unlock table");
            return s;
            }
         }
#ifdef Dbm
      file: {
         abstract {
             return string
             }
         body {
            DBM *db;
            datum key, content;
            word status;
            int argc, rv;

            for(argc=0; argc<n; argc+=2) {
               if (!cnv:string(x[argc],x[argc])) runerr(103, x[argc]);
               if (argc+1 < n) {
                  if (!cnv:string(x[argc+1],x[argc+1])) runerr(103, x[argc+1]);
                  }
               else runerr(103, nulldesc);
               db = BlkD(s,File)->fd.dbm;
               status = BlkD(s,File)->status;
               if (!(status & Fs_Dbm))
                  runerr(122, s);
               key.dptr = StrLoc(x[argc]);
               key.dsize = StrLen(x[argc]);
               content.dptr = StrLoc(x[argc+1]);
               content.dsize = StrLen(x[argc+1]);
               if ((rv=dbm_store(db, key, content, DBM_REPLACE)) < 0) {
                  fprintf(stderr, "dbm_store returned %d\n", rv);
                  fflush(stderr);
                  fail;
                  }
               }
            return s;
         }
      }
#endif                                  /* Dbm */
      default:
         runerr(122, s);
      }
end

/*
 * Use the same definition for both for now.
 */
#if COMPILER
#define ClsInstSuffix "__state"
#else
#define ClsInstSuffix "__state"
#endif /* COMPILER */

"classname(r) - get name of class for instance r"
function{0,1} classname(r)
   abstract {
      return string
      }
   body {
      char * recnm_bgn;
      char * recnm_end;
      char * first__;
      struct b_record * br;

      if (!is:record(r)) {
         fail;
         }

      br = BlkD(r, Record);
      recnm_bgn = StrLoc(Blk(br->recdesc,Proc)->recname);
      if ((first__ = strstr(recnm_bgn, "__")) == NULL)
         fail;
      recnm_end = strstr(recnm_bgn, ClsInstSuffix);
      if (recnm_end > recnm_bgn) {
         MakeStr(recnm_bgn, recnm_end - recnm_bgn, &result);
         return result;
         }
      else
         fail;
      }
end

"membernames(r) - get list of the member vars for class instance r"
function{0,1} membernames(r)
   if is:string(r) then {
      abstract {
         return new list(string)
         }
      body {
         /* construct the string for the class instance vector in sbuf */
         char sbuf[MaxCvtLen];
         tended struct b_list * p;
         tended struct descrip d;
         tended struct b_proc *pr;
         register struct b_lelem * bp;
         int i, j, n_flds;

         /* a name too long for the buffer cannot be a class's */
         if (StrLen(r) > (word)(sizeof(sbuf) - sizeof("__state")))
            fail;
         for(i=0;i<StrLen(r);i++) sbuf[i] = StrLoc(r)[i];
         strcpy(sbuf+i, "__state");
         /* lookup the record type, given the class instance vector name */
         i = getvar(sbuf, &d);
         if (i == GlobalName) {
            deref(&d, &d);
            if (!is:proc(d)) runerr(131,d);

            pr = BlkD(d, Proc);
            /*
             * only a record (-2) or class (-3) constructor has field
             * names in lnames
             */
            if (pr->ndynam != -2 && pr->ndynam != -3) runerr(131,d);
            n_flds = pr->nfields;
            j = 0;
            if (n_flds > 0 && StrLen(pr->lnames[j]) == 3 &&
                strncmp("__s",StrLoc(pr->lnames[j]),3) == 0) {
               j++; n_flds--;
               }
            if (n_flds > 0 && StrLen(pr->lnames[j]) == 3 &&
                strncmp("__m",StrLoc(pr->lnames[j]),3) == 0) {
               j++; n_flds--;
               }

            Protect(p = alclist_raw(n_flds, n_flds), runerr(0));
            bp = Blk(p->listhead,Lelem);

            for (i=0 ; i < n_flds; i++, j++) {
               bp->lslots[i] = pr->lnames[j];
               }
            return list(p);
            }
         else {
            fail;
            }
         }
      }
   else if !is:record(r) then
      runerr(107, r)
   else {
      abstract {
         return new list(string)
         }
      body {
         register word i, n_flds;
         tended struct b_list * p;
         tended struct b_record * br;
         register struct b_lelem * bp;

         br = BlkD(r, Record);
         n_flds = Blk(br->recdesc,Proc)->nfields;
         Protect(p = alclist_raw(n_flds, n_flds), runerr(0));
         bp = Blk(p->listhead,Lelem);
         for (i=0; i<n_flds; i++)
            bp->lslots[i] = br->recdesc->Proc.lnames[i];
         return list(p);
         }
      }
end

/*
 * class_oprec(s, len) - the methods vector of the class named by the
 *  first len characters of s, or NULL if there is no such class or it has
 *  not been initialized yet.  The vector, <class>__oprec, has a field for
 *  each of the class's own methods, each inherited method, and each
 *  superclass.
 */
struct b_record *class_oprec(char *s, word len)
{
   word i, n_glbls;

   n_glbls = egnames - gnames;
   for (i = 0; i < n_glbls; i++) {
      if (StrLen(gnames[i]) != len + 7)
         continue;
      if (strncmp(StrLoc(gnames[i]), s, len) ||
          strncmp(StrLoc(gnames[i]) + len, "__oprec", 7))
         continue;
      if (globals[i].dword == D_Record)
         return BlkD(globals[i], Record);
      break;
      }
   return NULL;
}

"methodnames(r) - get list of method names for class instance r"
function{1} methodnames(r, cooked_names)
   if !is:record(r) then
      if !is:string(r) then
         runerr(107, r)
   abstract {
      return new list(string)
      }
   body {
      tended struct b_list * p;
      union block * blk;
      register struct b_lelem * bp;
      register word i, k, n_mthds, n_glbls;
      word len;
      tended char *s;
      char * procname;
      tended struct b_record * mv;
      dptr mnames;

      /*
       * Once the class is initialized, its methods vector lists the
       * inherited methods too.  Report each field that holds a procedure;
       * the remaining fields link to the superclasses' vectors.
       */
      if (is:record(r)) {
         s = StrLoc(Blk(BlkD(r, Record)->recdesc, Proc)->recname);
         procname = strstr(s, ClsInstSuffix);
         mv = procname ? class_oprec(s, procname - s) : NULL;
         }
      else {
         if (!cnv:C_string(r, s))
            runerr(103,r);
         mv = class_oprec(s, strlen(s));
         }
      if (mv != NULL) {
         n_mthds = Blk(mv->recdesc, Proc)->nfields;
         for (i = 0, k = 0; i < n_mthds; i++)
            if (mv->fields[i].dword == D_Proc)
               k++;
         Protect(p = alclist_raw(k, k), runerr(0));
         bp = Blk(p->listhead,Lelem);
         mnames = Blk(mv->recdesc, Proc)->lnames;
         for (i = 0, k = 0; i < n_mthds; i++) {
            if (mv->fields[i].dword != D_Proc)
               continue;
            if (cooked_names.vword.integr)
               bp->lslots[k] = mnames[i];
            else
               bp->lslots[k] = Blk(BlkLoc(mv->fields[i]), Proc)->pname;
            k++;
            }
         return list(p);
         }

      if (is:record(r)) {
      char * suffix;
      struct b_record * br;
      tended char * recnm_bgn;
      tended char * recnm_end;

      br = BlkD(r, Record);
      s = StrLoc(Blk(br->recdesc,Proc)->recname);
      recnm_end = strstr(s, ClsInstSuffix);
      len = recnm_end - s + 1;
      n_glbls = egnames - gnames;
      for (i=0,n_mthds=0; i<n_glbls; i++) {
         if (globals[i].dword != D_Proc)
            continue;
         blk = globals[i].vword.bptr;
         procname = StrLoc(Blk(blk,Proc)->pname);
         if (strncmp(procname, s, len))
            continue;
         suffix = StrLoc(Blk(blk,Proc)->pname);
         suffix += (recnm_end - s);
         if (strcmp(suffix, "__state") == 0 || strcmp(suffix, "__methods") ==0)
            continue;
         n_mthds++;
         }
      Protect(p = alclist_raw(n_mthds, n_mthds), runerr(0));
      bp = Blk(p->listhead,Lelem);
      for (i=0,k=0; i<n_glbls && k<n_mthds; i++) {
         if (globals[i].dword != D_Proc)
            continue;
         blk = globals[i].vword.bptr;
         if (strncmp(StrLoc(Blk(blk,Proc)->pname), s, len))
            continue;
         suffix = StrLoc(blk->Proc.pname);
         suffix += (recnm_end - s);
         if (strcmp(suffix, "__state") == 0 || strcmp(suffix, "__methods") ==0)
            continue;
         if (cooked_names.vword.integr) {
            bp->lslots[k].dword = StrLen(blk->Proc.pname) - len;
            bp->lslots[k].vword.sptr = StrLoc(blk->Proc.pname) + len;
            }
         else {
            bp->lslots[k] = blk->Proc.pname;
            }
         k++;
         }
      }
   else {
      if (!cnv:C_string(r, s))
         runerr(103,r);

      len = strlen(s);
      n_glbls = egnames - gnames;
      for (i=0,n_mthds=0; i<n_glbls; i++) {
         if (globals[i].dword != D_Proc)
            continue;
         blk = globals[i].vword.bptr;
         if (StrLen(Blk(blk,Proc)->pname) <= len)
            continue;
         procname = StrLoc(blk->Proc.pname);
         if (strncmp(procname, s, len))
            continue;
         if (procname[len] != '_')
            continue;
         if (strcmp(procname + len, "__state") == 0)
            continue;
         if (strcmp(procname + len, "__methods") == 0)
            continue;
         n_mthds++;
         }
      Protect(p = alclist_raw(n_mthds, n_mthds), runerr(0));
      bp = Blk(p->listhead,Lelem);
      for (i=0,k=0; i<n_glbls && k<n_mthds; i++) {
         if (globals[i].dword != D_Proc)
            continue;
         blk = globals[i].vword.bptr;
         if (StrLen(Blk(blk,Proc)->pname) <= len)
            continue;
         procname = StrLoc(blk->Proc.pname);
         if (strncmp(procname, s, len))
            continue;
         if (procname[len] != '_')
            continue;
         if (strcmp(procname + len, "__state") == 0)
            continue;
         if (strcmp(procname + len, "__methods") == 0)
            continue;
         if (cooked_names.vword.integr) {
            bp->lslots[k].dword = StrLen(blk->Proc.pname) - len - 1;
            bp->lslots[k].vword.sptr = procname + len + 1;
            }
         else {
            bp->lslots[k] = blk->Proc.pname;
            }
         k++;
         }
      }
      return list(p);
      }
end

"methods(r) - get list of methods for class instance r"
function{1} methods(r)
   declare {
      union block * blk;
      tended struct b_list * p;
      register word i, k, n_glbls, n_mthds;
      register struct b_lelem * bp;
      }
   abstract {
      return new list(proc)
      }

   type_case r of {
      record:
         body {
#if !COMPILER
      char * suffix;
#endif /* COMPILER */
      unsigned recnm_len;
      struct b_record * br;
      tended char * recnm_bgn;
      tended char * recnm_end;

      br = BlkD(r, Record);
      recnm_bgn = StrLoc(Blk(br->recdesc, Proc)->recname);
      recnm_end = strstr(recnm_bgn, ClsInstSuffix);
      recnm_len = recnm_end - recnm_bgn + 1;
      n_glbls = egnames - gnames;
      for (i=0,n_mthds=0; i<n_glbls; i++) {
         if (globals[i].dword != D_Proc)
            continue;
         blk = globals[i].vword.bptr;
         if (strncmp(StrLoc(Blk(blk,Proc)->pname), recnm_bgn, recnm_len))
            continue;
#if !COMPILER
      suffix = StrLoc(Blk(blk,Proc)->pname);
      suffix += (recnm_end - recnm_bgn);
      if (strcmp(suffix, "__state") == 0 || strcmp(suffix, "__methods") == 0)
         continue;
#endif /* COMPILER */
         n_mthds++;
         }
      Protect(p = alclist_raw(n_mthds, n_mthds), runerr(0));
      bp = (struct b_lelem *)p->listhead;
      for (i=0,k=0; i<n_glbls && k<n_mthds; i++) {
         if (globals[i].dword != D_Proc)
            continue;
         blk = globals[i].vword.bptr;
         if (strncmp(StrLoc(Blk(blk,Proc)->pname), recnm_bgn, recnm_len))
            continue;
#if !COMPILER
      suffix = StrLoc(blk->Proc.pname);
      suffix += (recnm_end - recnm_bgn);
      if (strcmp(suffix, "__state") == 0 || strcmp(suffix, "__methods") == 0)
         continue;
#endif /* COMPILER */
         bp->lslots[k].dword = D_Proc;
         bp->lslots[k].vword.bptr = blk;
         k++;
         }
      return list(p);
      }
      string:
         body {
      word len;
      char * procname;
      tended char *s;

      if (!cnv:C_string(r, s))
         runerr(103, r);
      len = StrLen(r);
      n_glbls = egnames - gnames;
      for (i=0,n_mthds=0; i<n_glbls; i++) {
         if (globals[i].dword != D_Proc)
            continue;
         blk = globals[i].vword.bptr;
         if (StrLen(Blk(blk,Proc)->pname) <= len)
            continue;
         procname = StrLoc(blk->Proc.pname);
         if (strncmp(procname, s, len))
            continue;
         if (procname[len] != '_')
            continue;
#if !COMPILER
         if (strcmp(procname + len, "__state") == 0)
            continue;
         if (strcmp(procname + len, "__methods") == 0)
            continue;
#endif /* COMPILER */
         n_mthds++;
         }
      Protect(p = alclist_raw(n_mthds, n_mthds), runerr(0));
      bp = Blk(p->listhead,Lelem);
      for (i=0,k=0; i<n_glbls && k<n_mthds; i++) {
         if (globals[i].dword != D_Proc)
            continue;
         blk = globals[i].vword.bptr;
         if (StrLen(Blk(blk,Proc)->pname) <= len)
            continue;
         procname = StrLoc(blk->Proc.pname);
         if (strncmp(procname, s, len))
            continue;
         if (procname[len] != '_')
            continue;
#if !COMPILER
         if (strcmp(procname + len, "__state") == 0)
            continue;
         if (strcmp(procname + len, "__methods") == 0)
            continue;
#endif /* COMPILER */
         bp->lslots[k].dword = D_Proc;
         bp->lslots[k].vword.bptr = blk;
         k++;
         }
      return list(p);
      }
      default: {
         runerr(107, r)
         }
         }
end

"methods_fromstr(s) - get list of methods for class instance r"
function{1} methods_fromstr(s)
   if !cnv:C_string(s) then
      runerr(103,s)
   abstract {
      return new list(proc)
      }
   body {
      word len;
      char * procname;
      union block * blk;
      tended struct b_list * p;
      register struct b_lelem * bp;
      register word i, k, n_glbls, n_mthds;

      len = strlen(s);
      n_glbls = egnames - gnames;
      for (i=0,n_mthds=0; i<n_glbls; i++) {
         if (globals[i].dword != D_Proc)
            continue;
         blk = globals[i].vword.bptr;
         if (StrLen(Blk(blk,Proc)->pname) <= len)
            continue;
         procname = StrLoc(blk->Proc.pname);
         if (strncmp(procname, s, len))
            continue;
         if (procname[len] != '_')
            continue;
#if !COMPILER
         if (strcmp(procname + len, "__state") == 0)
            continue;
         if (strcmp(procname + len, "__methods") == 0)
            continue;
#endif /* COMPILER */
         n_mthds++;
         }
      Protect(p = alclist_raw(n_mthds, n_mthds), runerr(0));
      bp = Blk(p->listhead,Lelem);
      for (i=0,k=0; i<n_glbls && k<n_mthds; i++) {
         if (globals[i].dword != D_Proc)
            continue;
         blk = globals[i].vword.bptr;
         if (StrLen(Blk(blk,Proc)->pname) <= len)
            continue;
         procname = StrLoc(blk->Proc.pname);
         if (strncmp(procname, s, len))
            continue;
         if (procname[len] != '_')
            continue;
#if !COMPILER
         if (strcmp(procname + len, "__state") == 0)
            continue;
         if (strcmp(procname + len, "__methods") == 0)
            continue;
#endif /* COMPILER */
         bp->lslots[k].dword = D_Proc;
         bp->lslots[k].vword.bptr = blk;
         k++;
         }
      return list(p);
      }
end

"oprec(r) - get the operations record for class instance r"
function{0,1} oprec(r)
   abstract {
      return variable
      }
   body {
      tended char * s;
      char * p;
      register word i, len, n_glbls;

      if (is:record(r)) {
         char * recnm_end;
         struct b_record * br;
         br = BlkD(r, Record);
#if COMPILER
         /*
          * A view of an object as its superclass (see __view()) has the
          *  superclass's methods record in its field __m.
          */
         if (br->recdesc == (union block *)stubrec)
            return struct_var(&br->fields[1], br);
#endif                                  /* COMPILER */
         s = StrLoc(Blk(br->recdesc,Proc)->recname);
         recnm_end = strstr(s, ClsInstSuffix);
         if (recnm_end == NULL)
            fail;                       /* not a class instance */
         len = recnm_end - s;
         }
      else {
         if (!cnv:C_string(r, s))
            runerr(103, r);
         len = strlen(s);
         }
      n_glbls = egnames - gnames;
      for (i=0; i<n_glbls; i++) {
         p = StrLoc(gnames[i]);
         if (strncmp(s, p, len))
            continue;
         p += len;
         if (strncmp(p, "__oprec", 7) == 0)
            break;
         }
      if (i < n_glbls) {
         result.dword = D_Var;
         VarLoc(result) = (dptr)&globals[i];
         return result;
         }
      else fail;
      }
end

#if COMPILER
"__view(o, m) - object o seen as the superclass whose methods record is m"
function{1} __view(o, m)
   if !is:record(o) then
      runerr(107, o)
   if !is:record(m) then
      runerr(107, m)
   abstract {
      /*
       * The record's type is only known at run time: it may be any
       *  record, and any record's field may hold o or m.
       */
      store[record.all_fields] = type(o) ++ type(m)
      return record
      }
   body {
      register struct b_record *rp;

      /*
       * o.A for a superclass A: unicon -C writes this call, and the
       *  interpreter makes the same record in Ofield().
       */
      Protect(rp = alcrecd(2, (union block *)stubrec), runerr(0));
      rp->fields[0] = o;
      rp->fields[1] = m;
      return record(rp);
      }
end

"__methods(x) - the methods record of object x, for x.__m and x$m()"
function{1} __methods(x)
   if !is:record(x) then
      runerr(107, x)
   abstract {
      return variable
      }
   body {
      struct b_record *br = BlkD(x, Record);
      char *s = StrLoc(Blk(br->recdesc,Proc)->recname);
      char *e;
      word i, len, n_glbls;

      /*
       * A view of an object as its superclass (see __view()) has the
       *  superclass's methods record in its field __m.
       */
      if (br->recdesc == (union block *)stubrec)
         return struct_var(&br->fields[1], br);
      if ((e = strstr(s, ClsInstSuffix)) == NULL)
         runerr(207, x);
      len = e - s;
      n_glbls = egnames - gnames;
      for (i = 0; i < n_glbls; i++) {
         char *p = StrLoc(gnames[i]);
         if (StrLen(gnames[i]) == len + 7 && strncmp(s, p, len) == 0 &&
               strncmp(p + len, "__oprec", 7) == 0) {
            result.dword = D_Var;
            VarLoc(result) = (dptr)&globals[i];
            return result;
            }
         }
      runerr(207, x);
      }
end
#endif                                  /* COMPILER */

"list(i, x) - create a list of size i, with initial value x."

function{1} list(n, x)
   if is:set(n) then {
      abstract {
         return new list(store[type(n).set_elem])
         }
      body {
         struct descrip d;
         cnv_list(&n, &d); /* can't fail, already know n is a set */
         return d;
         }
      }
#ifdef Arrays
   else if is:list(n) then {
     abstract { return type(n) }
     inline { return listtoarray(&n); }
    }
#endif  /* Arrays */
   else {

   if !def:C_integer(n, 0L) then
     runerr(101, n)

   abstract {
      return new list(type(x))
      }

   body {
      tended struct b_list *hp;
      register word i, size;
      word nslots;
      register struct b_lelem *bp; /* does not need to be tended */

      nslots = size = n;

      /*
       * Ensure that the size is positive and that the
       *  list-element block has at least MinListSlots slots.
       */
      if (size < 0) {
         irunerr(205, n);
         errorfail;
         }
      if (nslots == 0)
         nslots = MinListSlots;
      /*
       * A size whose byte count does not fit in a word cannot be
       *  allocated; the size computations below would wrap around.
       */
      else if ((uword)size > (uword)(MaxLong / sizeof(struct descrip)) - 64)
         runerr(307);
#ifdef Arrays
      else { /* Check to see if making an array is feasible */
        type_case x of {
        integer: {
            word *ip;
            /*
             * Reserve room for the header and the array together: the
             * array block is not reachable until the header points at it,
             * so no collection may run in between.
             */
            if (!reserve(Blocks, (word)(sizeof(struct b_list) +
                  sizeof(struct b_intarray) + (uword)(size - 1) * sizeof(word))))
               runerr(0);
            Protect(hp = alclisthdr(size,(union block *)alcintarray(size)), runerr(0));
            /* initialize all elements to x */
            ip = &((union block *)hp)->List.listhead->Intarray.a[0];
            i = x.vword.integr;
            while (size-- > 0) {*ip++ = i;}

            return list(hp);    /* return the new array of integer values */
          }

        real: {
            double *rp, rval;
            if (!reserve(Blocks, (word)(sizeof(struct b_list) +
                  sizeof(struct b_realarray) + (uword)(size - 1) * sizeof(double))))
               runerr(0);
            Protect(hp = alclisthdr(size,(union block *)alcrealarray(size)), runerr(0));
            /* initialize all elements to x */
            rp = &((union block *)hp)->List.listhead->Realarray.a[0];
#ifdef DescriptorDouble
            rval = x.vword.realval;
#else                     /* DescriptorDouble */
            rval = x.vword.bptr->Real.realval;
#endif                    /* DescriptorDouble */
            while (size-- > 0) {*rp++ = rval;}

            return list(hp);    /* return the new array of real values */
          }

        /* If the type of x is neither integer nor real, drop through */
        default: {}
        } /* type_case x */
      }
#endif  /* Arrays */

      /*
       * Allocate the list-header block and a list-element block.
       *  Note that nslots is the number of slots in the list-element
       *  block while size is the number of elements in the list.
       */
      Protect(hp = alclist_raw(size, nslots), runerr(0));
      bp = (struct b_lelem *)hp->listhead;

      /*
       * Initialize each slot.
       */
      for (i = 0; i < size; i++)
         bp->lslots[i] = x;

      Desc_EVValD(hp, E_Lcreate, D_List);

      /*
       * Return the new list.
       */
      return list(hp);
      }
   }
end


"member(x1, x2) - returns x1 if x2 ... are members of x1 but fails otherwise."
"x1 may be a set, cset, table, list, database file or record."

function{0,1} member(s, x[n])
   type_case s of {
      record: {
         abstract {
            return type(s)
            }
         inline {
           C_integer i=0, sz = Blk(BlkD(s,Record)->recdesc,Proc)->nfields;
           C_integer j, k, ismatched, nmatched=0;
           if (n==0) fail;

           for(i=0; i<n; i++) {
              struct descrip s1;
              if (!cnv:string(x[i], s1)) runerr(103, s1);
              for(j=0;j<sz;j++) {
                 struct descrip s2 =
                    Blk(BlkD(s,Record)->recdesc,Proc)->lnames[j];
                 if (StrLen(s1) != StrLen(s2)) fail;
                 ismatched = 1;
                 for (k=0; k<StrLen(s1); k++)
                    if (StrLoc(s1)[k] != StrLoc(s2)[k]) {
                       ismatched = 0; break;
                       }
                 if (ismatched) { nmatched++; break; }
                 }
            }
         if (nmatched == n) return s;
         fail;
         }
       }
      set: {
         abstract {
            /* with no key, the key is &null */
            return (type(x) ++ null) ** store[type(s).set_elem]
            }
         inline {
            int res, argc;
            struct descrip nullkey;
            dptr keys = x;
            int nkeys = n;
            register uword hn;

            if (nkeys == 0) {           /* no key given: it defaults to &null */
               nullkey = nulldesc;
               keys = &nullkey;
               nkeys = 1;
               }
            MUTEX_LOCKBLK_CONTROLLED(BlkD(s, Set), "member(): lock set");

            for(argc=0; argc<nkeys; argc++) {
               EVValD(&s, E_Smember);
               EVValD(keys+argc, E_Sval);

               hn = hash(keys+argc);
               memb(BlkLoc(s), keys+argc, hn, &res);
               if (res==0) {
                  MUTEX_UNLOCKBLK(BlkD(s, Set), "member(): unlock set");
                  fail;
                  }
               }
            MUTEX_UNLOCKBLK(BlkD(s, Set), "member(): unlock set");
            return keys[nkeys-1];
            }
         }
      table: {
         abstract {
            /* with no key, the key is &null */
            return (type(x) ++ null) ** store[type(s).tbl_key]
            }
         inline {
            int res, argc;
            struct descrip nullkey;
            dptr keys = x;
            int nkeys = n;
            register uword hn;

            if (nkeys == 0) {           /* no key given: it defaults to &null */
               nullkey = nulldesc;
               keys = &nullkey;
               nkeys = 1;
               }
            MUTEX_LOCKBLK_CONTROLLED(BlkD(s, Table), "member(): lock table");

            for(argc=0; argc<nkeys; argc++) {
               EVValD(&s, E_Tmember);
               EVValD(keys+argc, E_Tsub);

               hn = hash(keys+argc);
               memb(BlkLoc(s), keys+argc, hn, &res);
               if (res == 0) {
                  MUTEX_UNLOCKBLK(BlkD(s, Table), "member(): unlock table");
                  fail;
                  }
               }
            MUTEX_UNLOCKBLK(BlkD(s, Table), "member(): unlock table");
            return keys[nkeys-1];
            }
         }
      list: {
         abstract {
            return type(x)
            }
         inline {
            int argc, size;
            C_integer cnv_x;

            if (n == 0)
               fail;
            MUTEX_LOCKBLK_CONTROLLED(BlkD(s, List), "member(): lock list");
            size = BlkD(s,List)->size;
            for(argc=0; argc<n; argc++) {
               if (!(cnv:C_integer(x[argc], cnv_x))) {
                  MUTEX_UNLOCKBLK(BlkD(s, List), "member(): unlock list");
                  fail;
                }
               cnv_x = cvpos(cnv_x, size);
               if ((cnv_x == CvtFail) || (cnv_x > size)) {
                  MUTEX_UNLOCKBLK(BlkD(s, List), "member(): unlock list");
                  fail;
                  }
               }
            MUTEX_UNLOCKBLK(BlkD(s, List), "member(): unlock list");
            return x[n-1];
            }
         }
      cset: {
         abstract {
            return cset
            }
         body {
            int argc, i;
            if (n == 0)
               fail;
            for(argc=0; argc<n; argc++) {
               if (!(cnv:string(x[argc], x[argc]))) fail;
#ifdef UniconUnicode
               /* a tagged string is tested character by character */
               if (IsUniQual(x[argc])) {
                  unsigned char *uq_b = (unsigned char *)StrLoc(x[argc]);
                  word uq_n = StrLen(x[argc]), uq_p = 0;
                  int uq_w;
                  while (uq_p < uq_n) {
                     uq_w = uq_char_width(uq_b + uq_p, uq_n - uq_p);
                     if (!UqInCset(uq_b + uq_p, uq_w, s))
                        fail;
                     uq_p += uq_w;
                     }
                  continue;
                  }
#endif                                  /* UniconUnicode */
               for(i=0; i<StrLen(x[argc]); i++)
                  if (!Testb(StrLoc(x[argc])[i], s)) fail;
               }
            return s;
            }
         }
#ifdef Dbm
      file: {
         abstract {
            return string
         }
         body {
            DBM *db;
            datum key, content;
            word status, argc;

            for(argc=0; argc<n; argc++) {
               if (!cnv:string(x[argc], x[argc]) )
                   runerr(103,x[argc]);

               status = BlkD(s,File)->status;
               if (!(status & Fs_Dbm))
                  runerr(122, s);
               db = BlkD(s,File)->fd.dbm;
               key.dptr = StrLoc(x[argc]);
               key.dsize = StrLen(x[argc]);
               content = dbm_fetch(db, key);
               if (content.dptr == NULL)
                  fail;
               }
            return x[n-1];
         }
      }
#endif                                  /* Dbm */
      default:
         runerr(122, s)
   }
end


"pull(L,n) - pull an element from end of list L."

function{0,1} pull(x,n)
   if !def:C_integer(n, 1L) then
      runerr(101, n)
   /*
    * x must be a list.
    */
   if !is:list(x) then
      runerr(108, x)
   abstract {
      return store[type(x).lst_elem]
      }

   body {
      register word i, j;
      register struct b_list *hp = NULL;
      register struct b_lelem *bp;

      if (n <= 0)
         fail;

      MUTEX_LOCKBLK_CONTROLLED(BlkD(x, List), "pull(): lock list");
#ifdef Arrays
      /* Convert under the lock, so two threads cannot both convert this list. */
      if (BlkD(x,List)->listtail==NULL)
         if (arraytolist(&x)!=Succeeded) {
            MUTEX_UNLOCKBLK(BlkD(x, List), "pull(): unlock list");
            runerr(0);
            }
#endif                                  /* Arrays*/

      for(j=0;j<n;j++) {
         EVValD(&x, E_Lpull);

         /*
          * Point at list header block and fail if the list is empty.
          */
         hp = BlkD(x, List);
         if (hp->size <= 0){
            MUTEX_UNLOCKBLK(hp, "pull(): unlock list");
            fail;
            }

         /*
          * Point bp at the last list element block.  If the last block has no
          *  elements in use, point bp at the previous list element block.
          */
         bp = (struct b_lelem *) hp->listtail;
         if (bp->nused <= 0) {
            bp = (struct b_lelem *) bp->listprev;
            hp->listtail = (union block *) bp;
            bp->listnext = (union block *) hp;
            }

         /*
          * Set i to position of last element and assign the element to
          *  result for return.  Decrement the usage count for the block
          *  and the size of the list.
          */
         i = bp->first + bp->nused - 1;
         if (i >= bp->nslots)
            i -= bp->nslots;
         result = bp->lslots[i];
         bp->nused--;
         hp->size--;
         }
      MUTEX_UNLOCKBLK(hp, "pull(): unlock list");
      return result;
      }
end


/*
 * c_push - C-level, nontending push operation
 */
void c_push(dptr l, dptr val)
{
   register word i = 0;
   register struct b_lelem *bp; /* does not need to be tended */
   static int two = 2;          /* some compilers generate bad code for
                                   division by a constant that's a power of 2*/
   MUTEX_LOCKBLK_CONTROLLED(BlkD(*l, List), "c_push: lock list");
#ifdef Arrays
   /* Convert under the lock, so two threads cannot both convert this list. */
   if (BlkD(*l,List)->listtail==NULL)
      if (arraytolist(l)!=Succeeded) {
         MUTEX_UNLOCKBLK(BlkD(*l, List), "c_push: unlock list");
         return;
         }
#endif                                  /* Arrays*/

   /*
    * Point bp at the first list-element block.
    */

   bp = Blk(BlkD(*l,List)->listhead, Lelem);

   /*
    * If the first list-element block is full, allocate a new
    *  list-element block, make it the first list-element block,
    *  and make it the previous block of the former first list-element
    *  block.
    */
   if (bp->nused >= bp->nslots) {
      /*
       * Set i to the size of block to allocate.
       */
      i = BlkD(*l, List)->size / two;
      if (i < MinListSlots)
         i = MinListSlots;
#ifdef MaxListSlots
      if (i > MaxListSlots)
         i = MaxListSlots;
#endif                                  /* MaxListSlots */

      /*
       * Allocate a new list element block.  If the block can't
       *  be allocated, try smaller blocks.
       */
      while ((bp = alclstb(i, (word)0, (word)0)) == NULL) {
         i /= 4;
         if (i < MinListSlots) fatalerr(0, NULL);
         }

      Blk(BlkD(*l, List)->listhead, Lelem)->listprev = (union block *)bp;
      bp->listprev = BlkLoc(*l);
      bp->listnext = BlkD(*l,List)->listhead;
      BlkLoc(*l)->List.listhead = (union block *) bp;
      }

   /*
    * Set i to position of new first element and assign val to
    *  that element.
    */
   i = bp->first - 1;
   if (i < 0)
      i = bp->nslots - 1;
   bp->lslots[i] = *val;
   /*
    * Adjust value of location of first element, block usage count,
    *  and current list size.
    */
   bp->first = i;
   bp->nused++;
   BlkLoc(*l)->List.size++;
   MUTEX_UNLOCKBLK(BlkD(*l, List), "c_push: unlock list");
   }



"push(L, x1, ..., xN) - push x onto beginning of list L."

function{1} push(x, vals[n])
   /*
    * x must be a list.
    */
   if !is:list(x) then
      runerr(108, x)
   abstract {
      store[type(x).lst_elem] = type(vals)
      return type(x)
      }

   body {
      tended struct b_list *hp;
      dptr dp;
      register word i, val, num;
      register struct b_lelem *bp; /* does not need to be tended */
      static int two = 2;       /* some compilers generate bad code for
                                   division by a constant that's a power of 2*/

      if (n == 0) {
         dp = &nulldesc;
         num = 1;
         }
      else {
         dp = vals;
         num = n;
         }

      MUTEX_LOCKBLK_CONTROLLED(BlkD(x, List), "push(): lock list");
#ifdef Arrays
      /* Convert under the lock, so two threads cannot both convert this list. */
      if (BlkD(x,List)->listtail==NULL)
         if (arraytolist(&x)!=Succeeded) {
            MUTEX_UNLOCKBLK(BlkD(x, List), "push(): unlock list");
            runerr(0);
            }
#endif                                  /* Arrays*/

      for (val = 0; val < num; val++) {
         /*
          * Point hp at the list-header block and bp at the first
          *  list-element block.
          */
         hp = BlkD(x, List);
         bp = Blk(hp->listhead, Lelem);

         /*
          * Initialize i so it's 0 if first list-element.
          */
         i = 0;                 /* block isn't full */

         /*
          * If the first list-element block is full, allocate a new
          *  list-element block, make it the first list-element block,
          *  and make it the previous block of the former first list-element
          *  block.
          */
         if (bp->nused >= bp->nslots) {
            /*
             * Set i to the size of block to allocate.
             */
            i = hp->size / two;
            if (i < MinListSlots)
               i = MinListSlots;
#ifdef MaxListSlots
            if (i > MaxListSlots)
               i = MaxListSlots;
#endif                                  /* MaxListSlots */

            /*
             * Allocate a new list element block.  If the block can't
             *  be allocated, try smaller blocks.
             */
            while ((bp = alclstb(i, (word)0, (word)0)) == NULL) {
               i /= 4;
               if (i < MinListSlots)
                  runerr(0);
               }

            Blk(hp->listhead, Lelem)->listprev = (union block *)bp;
            bp->listprev = (union block *) hp;
            bp->listnext = hp->listhead;
            hp->listhead = (union block *) bp;
            }

         /*
          * Set i to position of new first element and assign val to
          *  that element.
          */
         i = bp->first - 1;
         if (i < 0)
            i = bp->nslots - 1;
         bp->lslots[i] = dp[val];
         /*
          * Adjust value of location of first element, block usage count,
          *  and current list size.
          */
         bp->first = i;
         bp->nused++;
         hp->size++;
         }

      MUTEX_UNLOCKBLK(hp, "push(): unlock list");

      EVValD(&x, E_Lpush);

      /*
       * Return the list.
       */
      return x;
      }
end


/*
 * c_put - C-level, nontending list put function
 */
void c_put(struct descrip *l, struct descrip *val)
{
   register word i = 0;
   register struct b_lelem *bp;  /* does not need to be tended */
   static int two = 2;          /* some compilers generate bad code for
                                   division by a constant that's a power of 2*/

   /*
    * Point bp at the last list-element block.
    */

   bp = Blk(BlkD(*l,List)->listtail, Lelem);

   /*
    * If the last list-element block is full, allocate a new
    *  list-element block, make it the last list-element block,
    *  and make it the next block of the former last list-element
    *  block.
    */
   if (bp->nused >= bp->nslots) {
      /*
       * Set i to the size of block to allocate.
       */
      i = BlkD(*l, List)->size / two;
      if (i < MinListSlots)
         i = MinListSlots;
#ifdef MaxListSlots
      if (i > MaxListSlots)
         i = MaxListSlots;
#endif                                  /* MaxListSlots */

      /*
       * Allocate a new list element block.  If the block
       *  can't be allocated, try smaller blocks.
       */
      while ((bp = alclstb(i, (word)0, (word)0)) == NULL) {
         i /= 4;
         if (i < MinListSlots) fatalerr(0, NULL);
         }

      Blk(BlkD(*l,List)->listtail,Lelem)->listnext = (union block *) bp;
      bp->listprev = BlkD(*l,List)->listtail;
      bp->listnext = BlkLoc(*l);
      BlkD(*l,List)->listtail = (union block *) bp;
      }

   /*
    * Set i to position of new last element and assign val to
    *  that element.
    */
   i = bp->first + bp->nused;
   if (i >= bp->nslots)
      i -= bp->nslots;
   bp->lslots[i] = *val;

   /*
    * Adjust block usage count and current list size.
    */
   bp->nused++;
   BlkD(*l, List)->size++;
}


"put(L, x1, ..., xN) - put elements onto end of list L."

function{1} put(x, vals[n])
   /*
    * x must be a list.
    */
   if !is:list(x) then
      runerr(108, x)
   abstract {
      store[type(x).lst_elem] = type(vals)
      return type(x)
      }

   body {
      tended struct b_list *hp;
      dptr dp;
      register word i, val, num;
      register struct b_lelem *bp;  /* does not need to be tended */
      static int two = 2;       /* some compilers generate bad code for
                                   division by a constant that's a power of 2*/
      if (n == 0) {
         dp = &nulldesc;
         num = 1;
         }
      else {
         dp = vals;
         num = n;
         }

      MUTEX_LOCKBLK_CONTROLLED(BlkD(x,List), "put(): lock list");
#ifdef Arrays
      /* Convert under the lock, so two threads cannot both convert this list. */
      if (BlkD(x,List)->listtail==NULL)
         if (arraytolist(&x)!=Succeeded) {
            MUTEX_UNLOCKBLK(BlkD(x,List), "put(): unlock list");
            runerr(0);
            }
#endif                                  /* Arrays*/

      /*
       * Point hp at the list-header block and bp at the last
       *  list-element block.
       */
      for(val = 0; val < num; val++) {
         hp = BlkD(x, List);
         bp = Blk(hp->listtail, Lelem);

         i = 0;                 /* block isn't full */

         /*
          * If the last list-element block is full, allocate a new
          *  list-element block, make it the last list-element block,
          *  and make it the next block of the former last list-element
          *  block.
          */
         if (bp->nused >= bp->nslots) {
            /*
             * Set i to the size of block to allocate.
             *  Add half the size of the present list, subject to
             *  minimum and maximum and including enough space for
             *  the rest of this call to put() if called with varargs.
             */
            i = hp->size / two;
            if (i < MinListSlots)
               i = MinListSlots;
            if (i < n - val)
               i = n - val;
#ifdef MaxListSlots
            if (i > MaxListSlots)
               i = MaxListSlots;
#endif                                  /* MaxListSlots */
            /*
             * Allocate a new list element block.  If the block can't
             *  be allocated, try smaller blocks.
             */
            while ((bp = alclstb(i, (word)0, (word)0)) == NULL) {
               i /= 4;
               if (i < MinListSlots)
                  runerr(0);
               }

            Blk(hp->listtail, Lelem)->listnext = (union block *) bp;
            bp->listprev = hp->listtail;
            bp->listnext = (union block *) hp;
            hp->listtail = (union block *) bp;
            }

         /*
          * Set i to position of new last element and assign val to
          *  that element.
          */
         i = bp->first + bp->nused;
         if (i >= bp->nslots)
            i -= bp->nslots;
         bp->lslots[i] = dp[val];

         /*
          * Adjust block usage count and current list size.
          */
         bp->nused++;
         hp->size++;

         }

      MUTEX_UNLOCKBLK(hp, "put(): unlock list");

      EVValD(&x, E_Lput);

      /*
       * Return the list.
       */
      return x;
      }
end


/*
 * C language set insert.  pps must point to a tended block pointer.
 * pe can't be tended, so allocate before, and deallocate if unused.
 * returns: 0 = yes it was inserted, -1 = runtime error, 1 = already there.
 */
#begdef C_SETINSERT(ps, pd, res)
{
   register uword hn;
   union block **pe;
   struct b_selem *ne;                  /* does not need to be tended */
   tended struct descrip d;

   d = *pd;
   if ((ne = alcselem(&nulldesc, (uword)0))) {
      pe = memb(ps, &d, hn = hash(&d), &res);
      if (res==0) {
         ne->setmem = d;                        /* add new element */
         ne->hashnum = hn;
         addmem((struct b_set *)ps, ne, pe);
         }
      else deallocate((union block *)ne);
      }
   else res = -1;
   res = 0;
}
#enddef

int c_insertset(union block **pps, dptr pd)
{
   int rv;
   C_SETINSERT(*pps, pd, rv);
   return rv;
}

"set(L) - create a set with members in list L."
"  The members are linked into hash chains which are"
" arranged in increasing order by hash number."

function{1} set(x[n])

   len_case n of {
      0: {
         abstract {
            return new set(empty_type)
            }
         inline {
            register union block * ps;
            ps = hmake(T_Set, (word)0, (word)0);
            if (ps == NULL)
               runerr(0);
            Desc_EVValD(ps, E_Screate, D_Set);
            return set(ps);
            }
         }

      default: {
         abstract {
            /* the arguments, and the elements of those that are lists */
            return new set(type(x) ++ store[type(x).lst_elem])
            }

         body {
            tended union block *pb, *ps;
            tended struct descrip e;
            word i, j;
            int arg, res;

            /*
             * Make a set.
             */
            if (is:list(x[0])) i = BlkD(x[0],List)->size;
            else i = n;
            ps = hmake(T_Set, (word)0, i);
            if (ps == NULL) {
               runerr(0);
               }

            for (arg = 0; arg < n; arg++) {
              if (is:list(x[arg])) {
                pb = BlkLoc(x[arg]);
#ifdef Arrays
                if (Blk(pb,List)->listtail == NULL && pb->List.listhead &&
                    (BlkType(pb->List.listhead) == T_Intarray ||
                     BlkType(pb->List.listhead) == T_Realarray)) {
                   /*
                    * An array: insert each element's value.
                    */
                   for (i = 0; i < Blk(pb,List)->size; i++) {
                      if (arr_get(Blk(pb,List)->listhead, i, &e) ||
                          c_insertset(&ps, &e) == -1)
                         runerr(0);
                      }
                   continue;
                   }
#endif                                  /* Arrays */
                if(!(reserve(Blocks,
                     Blk(pb,List)->size * (2*sizeof(struct b_selem))))){
                   runerr(0);
                   }
                /*
                 * Chain through each list block and for
                 *  each element contained in the block
                 *  insert the element into the set if not there.
                 */
                for (pb = Blk(pb,List)->listhead;
                     pb && (BlkType(pb) == T_Lelem);
                     pb = Blk(pb,Lelem)->listnext) {
                  for (i = 0; i < Blk(pb,Lelem)->nused; i++) {
#ifdef Polling
            if (!pollctr--) {
               pollctr = pollevent();
               if (pollctr == -1) fatalerr(141, NULL);
               }
#endif                                  /* Polling */
                    j = Blk(pb,Lelem)->first + i;
                    if (j >= Blk(pb,Lelem)->nslots)
                      j -= pb->Lelem.nslots;
                    C_SETINSERT(ps, &(pb->Lelem.lslots[j]), res);
                    if (res == -1) {
                       runerr(0);
                       }
                    }
                }
              }
              else {
                if (c_insertset(&ps, & (x[arg])) == -1) {
                   runerr(0);
                   }
              }
            }
            Desc_EVValD(ps, E_Screate, D_Set);
            return set(ps);
            }
         }
      }
end


"table(k, v, ..., x) - create a table with default value x."

function{1} table(x[n])
   abstract {
      /*
       * The keys, values and default all come from x; with an even
       * number of arguments (none included) the default is &null.
       */
      return new table(type(x), type(x), type(x) ++ null)
      }
   inline {
      tended union block *bp;

      bp = hmake(T_Table, (word)0, (word)n);
      if (bp == NULL)
         runerr(0);
      if (n > 1) {
         /*
          * if n is odd then the last value is the table's default value
          * the actual key-value pairs end at n-1 (n-n%2 below)
          */
          if (c_inserttable(&bp, n - n % 2, x) == -1) runerr(0);
         }
      if (n % 2)
         bp->Table.defvalue = x[n-1];
      else bp->Table.defvalue = nulldesc;

      Desc_EVValD(bp, E_Tcreate, D_Table);
      return table(bp);
      }
end


"constructor(label, field, field...) - produce a new record constructor"

function{1} constructor(s, x[n])
   abstract {
      return proc
        }
   if !cnv:string(s) then runerr(103,s)
   inline {
      int i;
      struct b_proc *bp;
      for(i=0;i<n;i++)
         if (!is:string(x[i])) runerr(103, x[i]);
      bp = dynrecord(&s, x, n);
      if (bp == NULL) syserr("out of memory in constructor()");
      return proc(bp);
      }
end

#ifdef Arrays

/*
 * array(dim1,...,dimN,initvalue) allocate an array.
 * array(n,initvalue,ctype) allocate an array whose elements have the
 *  C number type ctype, such as "int16_t" or "float".
 */
function{1} array(x[n])
   abstract {
      return new list(integer++real)
      }
   body {
      tended struct descrip d;
      struct b_intarray *dims = NULL;
      word *a_ip;
      double dv, *a_dp;
      C_integer ci;
      word num = 1;
      int i;
      word k;                          /* fill count; int overflows past 2^31-1 */
      uword bsize;
      int i_or_real = 0;
      word kind = 0;
      int na = n;                      /* arguments, less a C type */
      struct uffi_type et;
      tended char *ename = NULL;

      /*
       * A C element type as a third argument.
       */
      if (na == 3 && is:string(x[2])) {
         if (!cnv:C_string(x[2], ename) || !uffi_elemtype(ename, &et, NULL, 0))
            runerr(205, x[2]);
         kind = et.size | (et.isunsigned ? ArrUnsigned : 0) |
                (et.isreal ? ArrReal : 0) | (et.isbool ? ArrBool : 0);
         na = 2;
         }

      if( na>2 ){
         fprintf(stderr,
           "multi-dimensional array support has not been added yet\n");
         runerr(101, x[2]);
         }

      /*
       * Prepare dimensions.
       * Calculate total # of elements for n-dimensional array.
       */
      for(i=0;i<na-1;i++){
         if (!cnv:C_integer(x[i], ci)) runerr(101, x[i]);
         if (!is:integer(x[i])) MakeInt(ci, &(x[i]));
         }
      for(i=0;i<na-1;i++) num *= IntVal(x[i]);
      if (num < 0 || num > (word)((MaxLong - sizeof(struct b_list) -
                                   sizeof(struct b_realarray)) / sizeof(double)))
         runerr(205, x[0]);

      if (kind != 0) {
         word t = (kind & ArrReal) ? T_Realarray : T_Intarray;
         word es = ArrElSize(kind);
         int status;
         union uffi_value cval;        /* the initial value in C */
         union block *ap;

         /*
          * Convert the initial value first, so it is checked even for an
          * empty array, then copy it into each element.
          */
         if ((status = ffi_elem(&et, (char *)&cval, 0, &x[1])) != 0)
            runerr(status, x[1]);
         if (!reserve(Blocks, (word)sizeof(struct b_list) +
                      offheapreserve((word)arraybytes(t, kind, num))))
            runerr(0);
         Protect(ap = alcarray(t, kind, num, 1), runerr(0));
         for (k = 0; k < num; k++)
            memcpy(ArrData(ap) + k * es, &cval, es);
         d.vword.bptr = (union block *)alclisthdr(num, ap);
         d.dword = D_List;
         return d;
         }

      /*
       * Decide whether we are doing the IntArray or RealArray.
       */
      if (cnv:(exact)C_integer(x[na-1], ci)) {
         i_or_real = 1; /* integer */
         bsize = sizeof(struct b_intarray) + (uword)(num ? num-1 : 0) * sizeof(word);
         if (!is:integer(x[i])) MakeInt(ci, &(x[i]));
         }
      else if (cnv:C_double(x[na-1], dv)) {
         i_or_real = 2; /* real */
         bsize = sizeof(struct b_realarray) + (uword)(num ? num-1 : 0) * sizeof(double);
         }
      else if (is:list(x[na-1])) {
         /* get the first element of x[n-1], use it to set i_or_real */
         if (cplist2realarray(&x[na-1], &d, 0, BlkD(x[na-1],List)->size,
                              CpOffHeap) !=
             Succeeded)
            runerr(102, x[na-1]);
         return d;
         }
      else runerr(102, x[na-1]);

      /*
       * reserve # of bytes for both header and array block
       */
      if (!reserve(Blocks, (word)sizeof(struct b_list) + offheapreserve(bsize)))
         runerr(0);

      {
      union block *ap;
      Protect(ap = alcarray((i_or_real == 1) ? T_Intarray : T_Realarray,
                            0, num, 1), runerr(0));
      d.vword.bptr = (union block *) alclisthdr(num, ap);
      d.dword = D_List;
      }

      if (na>2) {
         dims = alcintarray(na-1);
         for (i=0;i<na-1;i++) dims->a[i] = IntVal(x[i]);
         if (i_or_real == 1)
            d.vword.bptr->List.listhead->Intarray.dims = (union block *)dims;
         else
            d.vword.bptr->List.listhead->Realarray.dims = (union block *)dims;
         }

      if (i_or_real == 1) {
         a_ip = d.vword.bptr->List.listhead->Intarray.a;
         for(k=0; k<num; k++) a_ip[k] = IntVal(x[na-1]);
         }
      else {
         a_dp = d.vword.bptr->List.listhead->Realarray.a;
         for(k=0; k<num; k++) a_dp[k] = dv;
         }

      return d;
      }
end
#else                                   /* Arrays */
MissingFuncV(array)
#endif                                  /* Arrays */

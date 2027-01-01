/*
 * File: fsys.r
 *  Contents: close, chdir, exit, getenv, open, read, reads, remove, rename,
 *  [save], seek, stop, system, where, write, writes, [getch, getche, kbhit]
 */

/*
 * The following code is operating-system dependent [@fsys.01]. Include
 *  system-dependent files and declarations.
 */

#if PORT
   /* nothing to do */
Deliberate Syntax Error
#endif                                  /* PORT */

#if MSDOS || MVS || UNIX || VM || VMS
   /* nothing to do */
#endif                                  /* MSDOS ... */

#ifdef PosixFns
extern int errno;
#endif                                  /* PosixFns */

/*
 * End of operating-system specific code.
 */

/*
 * Fs_NoStream - the kinds of file that hold keyed or tabular data.  They
 *  are subscripted, or queried with sql() and fetch(); their fd is not a
 *  C FILE, and there is no stream of characters in them for read(),
 *  reads(), write() or writes().
 */
#ifdef Dbm
   #define FsNoStream_Dbm Fs_Dbm
#else                                   /* Dbm */
   #define FsNoStream_Dbm 0
#endif                                  /* Dbm */
#ifdef ISQL
   #define FsNoStream_ODBC Fs_ODBC
#else                                   /* ISQL */
   #define FsNoStream_ODBC 0
#endif                                  /* ISQL */
#define Fs_NoStream (FsNoStream_Dbm | FsNoStream_ODBC)


"close(f) - close file f."

function{0,1} close(f)

   if !is:file(f) then
      runerr(105, f)

   abstract {
      return file ++ integer
      }

   body {
#ifdef HAVE_VOICE
      PVSESSION Ptr;
#endif                                  /* HAVE_VOICE */
      FILE *fp = BlkD(f,File)->fd.fp;
      int status = BlkD(f,File)->status;
      CURTSTATE();

      /*
       * An ODBC connection or statement has neither flag; nor has an SSH
       * session without a channel, which still has to be closed below.
       */
#if HAVE_LIBSSH
      if ((status & (Fs_Read|Fs_Write|FsNoStream_ODBC|Fs_SSH)) == 0) return f;
#else
      if ((status & (Fs_Read|Fs_Write|FsNoStream_ODBC)) == 0) return f;
#endif

      /*
       * Close f, using fclose, pclose, closedir, or wclose as appropriate.
       */
#if HAVE_LIBSSL
      if (status & Fs_Crypto) {
         int rc = 0;
#ifdef Concurrent
         MUTEX_LOCKID_CONTROLLED(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
         if (BlkD(f,File)->fd.cf != NULL) {
            rc = crypto_close(BlkD(f,File)->fd.cf);
            BlkLoc(f)->File.fd.cf = NULL;
            }
         BlkLoc(f)->File.status = 0;
#ifdef Concurrent
         MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
         if (rc != 0) { set_errortext(rc); fail; }
         return f;
         }
#endif                                  /* HAVE_LIBSSL */

#ifdef Messaging
      if (status & Fs_Messaging) {
         BlkLoc(f)->File.status = 0;
         return C_integer Mclose(BlkD(f,File)->fd.mf);
         }
#endif                                  /* Messaging */

#ifdef PosixFns
#if HAVE_LIBSSH
      /*
       * SSH session/channel/sftp (with or without Fs_Socket): free the
       * libssh objects.  Cascade-close of a session invalidates children.
       */
      if (status & Fs_SSH) {
         struct SSHfile *sf;
         C_integer xstatus = 0;
#ifdef Concurrent
         MUTEX_LOCKID_CONTROLLED(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
         sf = BlkD(f,File)->fd.sshf;
         /*
          * Like close() of a pipe, close() of a command channel produces
          * its exit status: send EOF and wait for the status, up to
          * SSH_CLOSE_WAIT ms; -1 if it does not come.  A shell does not
          * end on EOF, so close() of a shell channel waits only when the
          * remote side has already ended the channel.
          */
         if (sf != NULL && sf->chan != NULL && !sf->closed) {
            if (!sf->exit_seen && (!sf->shell || sf->eof_seen)) {
               ssh_channel_send_eof(sf->chan);
               DEC_NARTHREADS;
               (void)ssh_pump_timed(sf, SSH_CLOSE_WAIT, SSH_WANT_EXIT);
               INC_NARTHREADS_CONTROLLED;
               }
            xstatus = sf->exit_seen ? sf->exit_status : -1;
            }
         else if (sf != NULL && sf->exit_seen)
            xstatus = sf->exit_status;
         ssh_close_file(sf);
         BlkLoc(f)->File.fd.sshf = NULL;
         BlkLoc(f)->File.status = 0;
         BlkLoc(f)->File.sock_gen = 0;
#ifdef Concurrent
         MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
         return C_integer xstatus;
         }
#endif                                  /* HAVE_LIBSSH */
      /*
       * The saved status picks the branch: another thread may close f
       * meanwhile, and a socket or ODBC file must not fall through to
       * fclose().  Each branch checks again under the lock.
       */
      if (status & Fs_Socket) {
         int s;
#ifdef Concurrent
         MUTEX_LOCKID_CONTROLLED(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
         if ((BlkD(f,File)->status & Fs_Socket) == 0) {
#ifdef Concurrent
            MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
            return C_integer 0;
            }
#if HAVE_LIBSSL
        if (BlkD(f,File)->status & Fs_Encrypt) {
           s = SSL_get_fd(BlkD(f,File)->fd.ssl);
           ossl_shutdown(BlkLoc(f)->File.fd.ssl);
           SSL_CTX_free(SSL_get_SSL_CTX(BlkLoc(f)->File.fd.ssl));
           SSL_free(BlkLoc(f)->File.fd.ssl);
           BlkLoc(f)->File.fd.ssl = NULL;
           }
        else
#endif                                  /* LIBSSL */
         s = BlkLoc(f)->File.fd.fd;
         BlkLoc(f)->File.status = 0;
         BlkLoc(f)->File.sock_gen = 0;
#ifdef Concurrent
         MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
         /* drop any listener-cache entries pointing at this fd */
         if (sock_purge(s))
            sock_close(s);
         return C_integer 0;
         }
#endif                                  /* PosixFns */

#ifdef ReadDirectory
#if !NT || defined(NTGCC)
      if (BlkD(f,File)->status & Fs_Directory) {
         BlkLoc(f)->File.status = 0;
         closedir((DIR *)fp);
         return f;
         }
#endif
#endif                                  /* ReadDirectory */

#if HAVE_LIBZ
      if (BlkD(f,File)->status & Fs_Compress) {
         int rv;
         BlkLoc(f)->File.status = 0;
         rv = gzclose((gzFile) fp);
         if (rv) {
            if (rv == Z_ERRNO) set_syserrortext(errno);
            /* could also be Z_STREAM_ERROR or Z_BUF_ERROR */
            fail;
            }
         return C_integer 0;
         }
#endif                                  /* HAVE_LIBZ */

#ifdef ISQL
      if (status & Fs_ODBC) {
         int rc;
#ifdef Concurrent
         MUTEX_LOCKID_CONTROLLED(BlkD(f,File)->mutexid);
         /* another thread may have closed f while we waited */
         if ((BlkD(f,File)->status & Fs_ODBC) == 0) {
            MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
            return C_integer 0;
            }
#endif                                  /* Concurrent */
         BlkLoc(f)->File.status = 0;
         rc = dbclose(BlkLoc(f)->File.fd.sqlf);
#ifdef Concurrent
         MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
         if (rc) fail; /* sets errornumber/text*/
         return C_integer 0;
         }
#endif                                  /* ISQL */

#ifdef PseudoPty
      if (BlkD(f,File)->status & Fs_Pty) {
         BlkLoc(f)->File.status = 0;
         ptclose(BlkLoc(f)->File.fd.pt);
         return C_integer 0;
         }
#endif                                  /* PseudoPty */

#ifdef Dbm
      if (BlkD(f,File)->status & Fs_Dbm) {
         BlkLoc(f)->File.status = 0;
         dbm_close((DBM *)fp);
         return f;
         }
#endif                                  /* Dbm */


#ifdef Graphics
      /*
       * Close window if windows are supported.
       */

      pollctr >>= 1;
      pollctr++;
      if (BlkD(f,File)->status & Fs_Window) {
         if (release_window(&f)) {      /* not already closed? */
            SETCLOSED((wbp) fp);
            wclose((wbp) fp);
            }
         return f;
         }
      else
#endif                                  /* Graphics */
#ifdef HAVE_VOICE
        if(BlkD(f,File)->status & Fs_Voice) {
        /* PVSESSION Ptr; */
        Ptr = (PVSESSION)BlkLoc(f)->File.fd.fp;
        CloseVoiceSession(Ptr);
        return C_integer 1;
        }
        else
#endif                                  /* HAVE_VOICE */

#if NT
#ifndef NTGCC
// FIXME: the following two lines are no longer needed with recent APIs
//#define pclose _pclose
//#define popen _popen
#endif                                  /* NTGCC */
#endif                                  /* NT */

#if UNIX || VMS || NT
      /*
       * Close pipe if pipes are supported.
       * should we consider treating Fs_BPipe in the same way?!
       */
      if ((BlkD(f,File)->status & Fs_Pipe) /*|| (BlkD(f,File)->status & Fs_BPipe)*/) {
         int rv, err;
         BlkLoc(f)->File.status = 0;
         DEC_NARTHREADS;                /* it waits for the command */
         rv = pclose(fp);
         err = errno;
         INC_NARTHREADS_CONTROLLED;
         if (rv == -1) {
            set_syserrortext(err);
            fail;
            }
         return C_integer((rv >> 8) & 0377);
         }
      else
#endif                                  /* UNIX || ... */
         if (fclose(fp) != 0) {
            set_syserrortext(errno);
            fail;
            }

      BlkLoc(f)->File.status = 0;

      /*
       * Return the closed file.
       */
      return f;
      }
end

#undef exit
#passthru #undef exit

"exit(i) - exit process with status i, which defaults to 0."

function{} exit(status)
   if !def:C_integer(status, EXIT_SUCCESS) then
      runerr(101, status)
   inline {

#ifdef Concurrent
   /*
    * exit if this is a thread.
    * May want to check/fix thread  activator initialization
    * depending on desired join semantics.
    * coclean calls pthread_exit() in case of threads.
    */
   if ( status==10101 ){
#if !ConcurrentCOMPILER
     /* ConcurrentCOMPILER generates curtstates for us, and rtt
      * does not preserve the { } that would allow redundancy.
      */
     CURTSTATE();
#endif                                  /* !ConcurrentCOMPILER */
     #ifdef CoClean
     coclean(BlkD(k_current, Coexpr));
     #endif                             /* CoClean */
      }
#endif                                  /* Concurrent */
      c_exit((int)status);
#if !COMPILER
      fail;                             /* avoid spurious warning message */
#endif                                  /* COMPILER */
      }
end


"getenv(s) - return contents of environment variable s."

function{0,1} getenv(s)

   /*
    * Make a C-style string out of s
    */
   if !cnv:C_string(s) then
      runerr(103,s)
   abstract {
      return string
      }

   inline {
      char *p, *sbuf;
      long l;

      if ( (sbuf = getenv_var(s)) != NULL) {
         l = strlen(sbuf);
         Protect(p = alcstr(sbuf,l),runerr(0));
         free(sbuf);
         return string(l,p);
         }
      else {                            /* fail if not in environment */
         set_syserrortext(errno);
         fail;
         }
      }
end


"getsensor(s) - return the last values of sensor s of a phone or tablet, a list"
" of reals: tilt, acceleration, rotation or battery. With no s, generate the"
" names of the sensors that the device has."

#if defined(Graphics) && defined(SDLGraphics)
function{*} getsensor(s)
#else                                   /* Graphics && SDLGraphics */
function{0} getsensor(s)
#endif                                  /* Graphics && SDLGraphics */

   if is:null(s) then {
      abstract {
         return string
         }
      body {
#if defined(Graphics) && defined(SDLGraphics)
         C_integer i;
         int there;
         const char *name;

         for (i = 0; (name = usdl_sensor_name(i, &there)) != NULL; i++)
            if (there)
               suspend C_string (char *)name;
#endif                                  /* Graphics && SDLGraphics */
         fail;
         }
      }
   else {
      if !cnv:C_string(s) then
         runerr(103, s)
      abstract {
         return new list(real)
         }
      body {
#if defined(Graphics) && defined(SDLGraphics)
         tended struct b_list *lp;
         tended struct descrip d, r;
         double v[USDL_SENSORVALUES];
         int i, n;

         n = usdl_sensor(s, v);
         if (n > 0) {
            Protect(lp = alclist(0, MinListSlots), runerr(0));
            d.dword = D_List;
            BlkLoc(d) = (union block *)lp;
            for (i = 0; i < n; i++) {
               MakeRealAlc(v[i], &r);
               c_put(&d, &r);
               }
            return d;
            }
#endif                                  /* Graphics && SDLGraphics */
         fail;
         }
      }
end


/*
 * open_mode_letters_ok() - for sockets, SSH and crypto handles, check
 *  that every letter of the mode means something for that kind of file.
 *  Ordinary files are not checked here.
 */
int open_mode_letters_ok(char *m, word len, int status, int sftp)
{
   char *allowed;
   word i;
   int c;

#ifdef PosixFns
   if (status & Fs_Socket) {
      /* "nl" listens; TLS starts only on an accepted connection. */
#ifdef UniconUnicode
      allowed = (status & Fs_Listen) ? "nlu46i" : "naure46-i";
#else                                   /* UniconUnicode */
      allowed = (status & Fs_Listen) ? "nlu46" : "naure46-";
#endif                                  /* UniconUnicode */
      }
   else
#endif                                  /* PosixFns */
#if HAVE_LIBSSH
   if (status & Fs_SSH)
      allowed = sftp ? "hsrwab-" : "hc-";
   else
#endif                                  /* HAVE_LIBSSH */
#if HAVE_LIBSSL
   if (status & Fs_Encrypt) {
      /* "e", "er", "eh", "e?": handles; "re", "we", ...: file transforms */
      if (status & (Fs_Read|Fs_Write|Fs_Append|Fs_Create))
         allowed = "erwabct";
      else
         allowed = "erh?";
      }
   else
#endif                                  /* HAVE_LIBSSL */
      return 1;

   for (i = 0; i < len; i++) {
      c = tolower((unsigned char)m[i]);
      if (strchr(allowed, c) == NULL)
         return 0;
      }
   return 1;
}

#if defined(Graphics) || defined(Messaging) || defined(ISQL) || defined(Dbm) || HAVE_LIBSSL || HAVE_LIBSSH || defined(PosixFns)
#define OpenAttrs 1
"open(s1, s2, ...) - open file named s1 with options s2"
" and attributes given in trailing arguments."
function{0,1} open(fname, spec, attr[n])
#else                                           /* Graphics */
"open(fname, spec) - open file fname with specification spec."
function{0,1} open(fname, spec)
#endif                                  /* Graphics */
   declare {
      tended struct descrip filename;
      }

   abstract {
      return file
      }

#if HAVE_LIBSSL || HAVE_LIBSSH
   /*
    * open() with a file as the first argument:
    *   - crypto material handle + mode "e": derive an operation (UTR 27)
    *   - SSH session/channel + "hc"/"hs": open a channel or SFTP on the
    *     same session (no new handshake).  The second argument is a mode
    *     string, as for every other open(); 'c' is cmd/channel and 's' is SFTP.
    */
   if is:file(fname) then {
      body {
#if HAVE_LIBSSH
         tended struct descrip chanfname;
         struct SSHfile *chansshf;
         int chanstatus;
         int want_sftp = 0, want_cmd = 0;
         int isdir = 0;
         word ai, k;
#endif                                  /* HAVE_LIBSSH */
         struct b_file *cfl;

         if (BlkD(fname,File)->status == 0)
            runerr(174, fname);           /* a closed file */

#if HAVE_LIBSSL && defined(PosixFns)
         /*
          * TLS on a connected TCP socket (STARTTLS): open(sock, "e")
          * starts the client side, open(sock, "ea") the server side; "-"
          * skips verification.  The attributes are the TLS ones open()
          * takes, after an optional handshake time limit.  The new file
          * takes over the connection and the plain file is closed.  The
          * plain file stays open if the context cannot be made; a failed
          * handshake closes the connection.
          */
         if ((BlkD(fname,File)->status & Fs_Socket) &&
#if HAVE_LIBSSH
             !(BlkD(fname,File)->status & Fs_SSH) &&
#endif                                  /* HAVE_LIBSSH */
             !(BlkD(fname,File)->status & Fs_Crypto)) {
            tended struct descrip ms, sname;
            SSL_CTX *tctx;
            SSL *tssl;
            int tserver = 0, tverify = 1, have_e = 0, tfd, err, stype, ost;
            unsigned int olen;
            C_integer hs = TLS_HANDSHAKE_LIMIT;
            word k, a;
            struct b_file *tfl;

            if (is:null(spec) || !cnv:tmp_string(spec, ms))
               runerr(103, spec);
            for (k = 0; k < StrLen(ms); k++) {
               switch (StrLoc(ms)[k]) {
                  case 'e': case 'E': have_e = 1; break;
                  case 'a': case 'A': tserver = 1; break;
                  case '-': tverify = 0; break;
                  default: runerr(209, spec);
                  }
               }
            ost = BlkD(fname,File)->status;
            if (!have_e || (ost & (Fs_Encrypt|Fs_Listen)))
               runerr(209, spec);
            if (!(ost & Fs_Read))
               runerr(212, fname);
            tfd = BlkD(fname,File)->fd.fd;
            olen = sizeof(stype);
            if (getsockopt(tfd, SOL_SOCKET, SO_TYPE, (char *)&stype,
                           &olen) < 0 || stype != SOCK_STREAM)
               runerr(209, spec);       /* DTLS needs its own open() */

            for (a = 0; a < n; a++) {
               tended struct descrip as;
               char nbuf[32];
               if (is:null(attr[a]) || is:file(attr[a])) continue;
               if (a == 0 && cnv:C_integer(attr[a], hs)) continue;
               if (!cnv:string(attr[a], as)) runerr(103, attr[a]);
               for (k = 0; k < StrLen(as) && StrLoc(as)[k] != '='; k++)
                  ;
               if (k >= StrLen(as) || k >= (word)sizeof(nbuf)) {
                  set_errortext(1302); fail;
                  }
               memcpy(nbuf, StrLoc(as), k);
               nbuf[k] = '\0';
               if (!is_ssl_attr(nbuf) && strcasecmp(nbuf, "timeout") != 0) {
                  set_errortext_with_val(1302, nbuf); fail;
                  }
               }
            if (open_timeout_attr(attr, n, &hs, 1310) < 0)
               fail;
            /* plain bytes a read() kept would be lost under TLS */
            if (sock_pend_has(tfd)) {
               set_errortext_with_val(1325, "unread plain input");
               fail;
               }

            tctx = create_ssl_context(attr, n,
                                      tserver ? TLS_SERVER : TLS_CLIENT,
                                      tverify);
            if (tctx == NULL)
               fail;                    /* &errortext is set */
            tssl = SSL_new(tctx);
            if (tssl == NULL) {
               set_ssl_context_errortext(0, NULL);
               SSL_CTX_free(tctx);
               fail;
               }
            if (!tserver) {
               char hbuf[256];
               word hl = StrLen(BlkD(fname,File)->fname);
               if (hl >= (word)sizeof(hbuf)) hl = sizeof(hbuf) - 1;
               memcpy(hbuf, StrLoc(BlkD(fname,File)->fname), hl);
               hbuf[hl] = '\0';
               tls_set_servername(tssl, hbuf);
               if (!tls_set_verify_host(tssl, hbuf)) {
                  set_ssl_context_errortext(0, NULL);
                  SSL_free(tssl);
                  SSL_CTX_free(tctx);
                  fail;
                  }
               }

            /* take the connection over from the plain file */
#ifdef Concurrent
            MUTEX_LOCKID_CONTROLLED(BlkD(fname,File)->mutexid);
#endif                                  /* Concurrent */
            if (BlkD(fname,File)->status != ost) {
#ifdef Concurrent
               MUTEX_UNLOCKID(BlkD(fname,File)->mutexid);
#endif                                  /* Concurrent */
               SSL_free(tssl);
               SSL_CTX_free(tctx);
               runerr(212, fname);
               }
            BlkLoc(fname)->File.status = 0;
            BlkLoc(fname)->File.sock_gen = 0;
#ifdef Concurrent
            MUTEX_UNLOCKID(BlkD(fname,File)->mutexid);
#endif                                  /* Concurrent */

            SSL_set_fd(tssl, tfd);
            DEC_NARTHREADS;
            err = ossl_handshake(tssl, tserver,
                                 (hs > 2147483647) ? 2147483647 : (long)hs);
            INC_NARTHREADS_CONTROLLED;
            if (err < 1) {
               if (err == -2)
                  set_errortext(1327);
               else
                  set_ssl_handshake_errortext(tssl, err);
               SSL_free(tssl);
               SSL_CTX_free(tctx);
               if (sock_purge(tfd))
                  sock_close(tfd);
               fail;
               }

            sname = BlkD(fname,File)->fname;
            Protect(tfl = alcfile(0, Fs_Socket|Fs_Read|Fs_Write|Fs_Encrypt|
                                  (ost & Fs_Unbuf) | FsUniOf(ost), &sname), runerr(0));
            tfl->fd.ssl = tssl;
#ifdef Concurrent
            tfl->mutexid = sock_shared_mutex(tfd, tfl->mutexid);
#endif                                  /* Concurrent */
            tfl->sock_gen = sock_file_gen();
            return file(tfl);
            }
#endif                                  /* HAVE_LIBSSL && PosixFns */

#if HAVE_LIBSSL
         /*
          * Crypto: open(material_handle, mode, attrs...).  Mode must
          * contain 'e'; op= selects the operation.
          */
         if (BlkD(fname,File)->status & Fs_Crypto) {
            struct CryptoFile *cf;
            tended struct descrip cfname;
            int crypto_op = CRYPTO_OP_MATERIAL;
            int status = 0;
            int rc = 0;
            word a, k;
            char *p;

            if (is:null(spec) || !cnv:tmp_string(spec, cfname))
               runerr(103, spec);
            p = StrLoc(cfname);
            for (k = 0; k < StrLen(cfname); k++) {
               switch (p[k]) {
                  case 'e': case 'E':
                     status |= Fs_Encrypt | Fs_Crypto;
                     break;
                  case 'r': case 'R':
                     break;
                  case 'h': case 'H':
                     if (status & Fs_Encrypt)
                        crypto_op = CRYPTO_OP_HASH;
                     break;
                  default:
                     runerr(209, spec);
                  }
               }
            if (!(status & Fs_Crypto))
               runerr(209, spec);

            cf = calloc(1, sizeof(struct CryptoFile));
            if (cf == NULL) { set_errortext(1317); fail; }
            cf->op = crypto_op;

            for (a = 0; a < n; a++) {
               tended struct descrip as;
               char nbuf[64];
               word eq, vlen;
               char *v;
               if (is:null(attr[a]) || is:file(attr[a])) continue;
               if (!cnv:string(attr[a], as)) {
                  cryptofile_free(cf); runerr(103, attr[a]);
                  }
               for (eq = 0; eq < StrLen(as); eq++)
                  if (StrLoc(as)[eq] == '=') break;
               if (eq >= StrLen(as) || eq >= (word)sizeof(nbuf)) {
                  cryptofile_free(cf); set_errortext(1302); fail;
                  }
               memcpy(nbuf, StrLoc(as), eq);
               nbuf[eq] = '\0';
               v = StrLoc(as) + eq + 1;
               vlen = StrLen(as) - eq - 1;
               if ((rc = crypto_setattr(cf, nbuf, v, vlen)) != 0) {
                  cryptofile_free(cf); set_errortext(rc); fail;
                  }
               }

            if (cf->op == CRYPTO_OP_MATERIAL) {
               cryptofile_free(cf);
               set_errortext(1316);
               fail;
               }

            if ((rc = crypto_borrow_handle(cf, &fname)) != 0) {
               cryptofile_free(cf); set_errortext(rc); fail;
               }

            for (a = 0; a < n; a++) {
               if (is:null(attr[a]) || !is:file(attr[a])) continue;
               if ((rc = crypto_borrow_handle(cf, &attr[a])) != 0) {
                  cryptofile_free(cf); set_errortext(rc); fail;
                  }
               }
            if ((rc = crypto_check_material(cf)) != 0) {
               cryptofile_free(cf); set_errortext(rc); fail;
               }

            status |= Fs_Read | Fs_Write;
            {
               /* image() names an operation handle by its operation */
               char *hn = crypto_handle_name(cf);
               Protect(StrLoc(cfname) = alcstr(hn, (word)strlen(hn)),
                       { cryptofile_free(cf); runerr(0); });
               SetStrLen(cfname, strlen(hn));
            }
            Protect(cfl = alcfile(NULL, status, &cfname), runerr(0));
            cfl->fd.cf = cf;
            return file(cfl);
            }
#endif                                  /* HAVE_LIBSSL */

#if HAVE_LIBSSH
         if (!(BlkD(fname,File)->status & Fs_SSH))
            runerr(103, fname);
         if (BlkD(fname,File)->fd.sshf == NULL)
            runerr(103, fname);

         /*
          * spec is the mode string ("hc", "hs", "hsw", ...).  Trailing
          * name=value arguments are attributes.  A trailing mode-only
          * token (no '=') may still carry r/w/a/b, e.g. open(s,"hs",
          * "path=...", "w").
          */
         if (!cnv:tmp_string(spec, filename))
            runerr(103, spec);
         chanstatus = Fs_SSH;
         for (k = 0; k < StrLen(filename); k++) {
            switch (StrLoc(filename)[k]) {
               case 'h': case 'H':
                  break;                /* already an SSH file */
               case 'c': case 'C':
                  want_cmd = 1;
                  break;
               case 's': case 'S':
                  want_sftp = 1;
                  break;
               case 'r': case 'R':
                  chanstatus |= Fs_Read;
                  break;
               case 'w': case 'W':
                  chanstatus |= Fs_Write;
                  break;
               case 'a': case 'A':
                  chanstatus |= Fs_Write | Fs_Append;
                  break;
               case 'b': case 'B':
                  chanstatus |= Fs_Read | Fs_Write;
                  break;
               case '-':
                  break;                /* verify flag is session-open only */
               default:
                  runerr(209, spec);
               }
            }
         for (ai = 0; ai < n; ai++) {
            if (is:null(attr[ai]) || !cnv:tmp_string(attr[ai], filename))
               continue;
            for (k = 0; k < StrLen(filename); k++)
               if (StrLoc(filename)[k] == '=')
                  break;
            if (k < StrLen(filename))
               continue;                /* a key=value attribute */
            for (k = 0; k < StrLen(filename); k++) {
               switch (StrLoc(filename)[k]) {
                  case 'r': case 'R': chanstatus |= Fs_Read; break;
                  case 'w': case 'W': chanstatus |= Fs_Write; break;
                  case 'a': case 'A': chanstatus |= Fs_Write|Fs_Append; break;
                  case 'b': case 'B': chanstatus |= Fs_Read|Fs_Write; break;
                  }
               }
            }
         if (want_cmd && want_sftp) {
            set_errortext_with_val(1331, "c");
            fail;
            }
         if (!want_cmd && !want_sftp) {
            set_errortext(1331);
            fail;
            }
         if (!(chanstatus & (Fs_Read|Fs_Write)))
            chanstatus |= Fs_Read;      /* default to reading */

         if (want_sftp) {
#ifdef Concurrent
            MUTEX_LOCKID_CONTROLLED(BlkD(fname,File)->mutexid);
#endif                                  /* Concurrent */
            chansshf = create_sftp_file(BlkD(fname,File)->fd.sshf,
                                        attr, n, chanstatus, &isdir, 0);
#ifdef Concurrent
            MUTEX_UNLOCKID(BlkD(fname,File)->mutexid);
#endif                                  /* Concurrent */
            if (chansshf == NULL)
               fail;                    /* &errortext already set */
            if (isdir)
               chanstatus = Fs_SSH | Fs_Read | Fs_Directory;
            else {
               /*
                * SFTP regular files are plain streams, not sockets:
                * reads()/writes() transfer raw bytes.
                */
               }
            }
         else {
#ifdef Concurrent
            MUTEX_LOCKID_CONTROLLED(BlkD(fname,File)->mutexid);
#endif                                  /* Concurrent */
            chansshf = create_ssh_channel(BlkD(fname,File)->fd.sshf,
                                          attr, n);
#ifdef Concurrent
            MUTEX_UNLOCKID(BlkD(fname,File)->mutexid);
#endif                                  /* Concurrent */
            if (chansshf == NULL)
               fail;                    /* &errortext already set */
            chanstatus = Fs_SSH | Fs_Socket | Fs_Read | Fs_Write;
            }

         chanfname = BlkD(fname,File)->fname;
         Protect(cfl = alcfile(0, chanstatus, &chanfname), runerr(0));
         cfl->fd.sshf = chansshf;
         cfl->sock_gen = 0;
#ifdef Concurrent
         /*
          * Channels on one session share the session's mutex so that
          * the existing I/O locking serializes them; libssh sessions
          * are not safe for uncoordinated concurrent access.
          */
         cfl->mutexid = BlkD(fname,File)->mutexid;
#endif                                  /* Concurrent */
         return file(cfl);
#else                                   /* HAVE_LIBSSH */
         runerr(103, fname);
#endif                                  /* HAVE_LIBSSH */
         }
      }
#endif                                  /* HAVE_LIBSSL || HAVE_LIBSSH */

   /*
    * fopen and popen require a C string, but it looks terrible in
    *  error messages, so convert it to a string here and use a local
    *  variable (fnamestr) to store the C string.
    */
   if !cnv:string(fname) then
      runerr(103, fname)

   /*
    * spec defaults to "r".
    */
   if !def:tmp_string(spec, letr) then
      runerr(103, spec)

   body {
      tended char *fnamestr;
      char home_sbuf[1024];
      register word slen;
      register int i;
      register char *s;
      int status;
      char mode[4];
      extern FILE *fopen(const char *, const char *);
      FILE *f = NULL;
      SOCKET fd;
#ifdef Dbm
      word dbm_ai;
      C_integer dbm_timeout;
      tended struct descrip dbmattr;
#endif                                  /* Dbm */
      tended struct b_file *fl;
#ifdef PosixFns
      struct stat st;
#endif                                  /* PosixFns */

#ifdef Graphics
      int j, err_index = -1;
      tended struct b_list *hp;
#endif                                  /* Graphics */

      int do_verify = 1;
#ifdef Messaging
      int is_shortreq = 0;
#endif                                  /* Messaging */
#if HAVE_LIBSSH
      int ssh_cmd = 0, ssh_sftp = 0;
      int read_default = 0;             /* no access letter in spec */
#endif                                  /* HAVE_LIBSSH */

/*
 * The following code is operating-system dependent [@fsys.02].  Make
 *  declarations as needed for opening files.
 */

#if PORT
Deliberate Syntax Error
#endif                                  /* PORT */

#if MSDOS || MVS || VM
   /* nothing is needed */
#endif                                  /* MSDOS || ... */

#ifdef PosixFns
      int sock_type = SOCK_T_STREAM;    /* TCP / UDP / RAW */
#endif                                  /* PosixFns */
#if defined(PosixFns) || defined(Messaging)
      int is_ipv4 = 0;
      int is_ipv6 = 0;
      int af_fam;
#endif                                  /* PosixFns || Messaging */
#if HAVE_LIBSSL
      int crypto_op = CRYPTO_OP_MATERIAL;
      int crypto_raw = 0;
      int crypto_file_xform = 0;
#endif                                  /* HAVE_LIBSSL */

#if UNIX || VMS || NT
      extern FILE *popen(const char*, const char*);
#endif                                  /* UNIX || VMS || NT */

/*
 * End of operating-system specific code.
 */

      /*
       * reset &errno and &errortext to 0: no error so far.
       */
      set_syserrortext(0);

      /*
       * get a C string for the file name
       */
      if (!cnv:C_string(fname, fnamestr))
         runerr(103,fname);

      status = 0;

      /*
       * Scan spec, setting appropriate bits in status.  Produce a
       *  run-time error if an unknown character is encountered.
       */
      s = StrLoc(spec);
      slen = StrLen(spec);

      for (i = 0; i < slen; i++) {
         switch (*s++) {
            case 'e':
            case 'E':
#if HAVE_LIBSSL
               status |= Fs_Encrypt;
               continue;
#else                                   /* HAVE_LIBSSL */
               set_errortext(1045);
               fail;
#endif                                  /* HAVE_LIBSSL */
            case 'h':
            case 'H':
#if HAVE_LIBSSL
               /* "eh": hash.  Target is an algorithm name. */
               if (status & Fs_Encrypt) {
                  status |= Fs_Crypto;
                  crypto_op = CRYPTO_OP_HASH;
                  continue;
                  }
#endif                                  /* HAVE_LIBSSL */
#if HAVE_LIBSSH
               status |= Fs_SSH;
               continue;
#else                                   /* HAVE_LIBSSH */
               set_errortext(1045);
               fail;
#endif                                  /* HAVE_LIBSSH */
            case '?':
#if HAVE_LIBSSL
               /* "e?": a random engine.  Target is the engine name. */
               if (status & Fs_Encrypt) {
                  status |= Fs_Crypto;
                  crypto_op = CRYPTO_OP_RAND;
                  continue;
                  }
#endif                                  /* HAVE_LIBSSL */
               runerr(209, spec);
            case 'a':
            case 'A':
               status |= Fs_Write|Fs_Append;
               continue;
            case 'b':
            case 'B':
               status |= Fs_Read|Fs_Write;
               continue;
            case 'c':
            case 'C':
#if HAVE_LIBSSH
               /*
                * After 'h', 'c' is SSH cmd/channel (like 'u' after 'n'
                * for UDP).  Without a preceding 'h' it remains
                * create+write.
                */
               if (status & Fs_SSH) {
                  ssh_cmd = 1;
                  continue;
                  }
#endif                                  /* HAVE_LIBSSH */
               status |= Fs_Create|Fs_Write;
               continue;
            case 'r':
            case 'R':
#ifdef PosixFns
               /*
                * After 'n', 'r' means SOCK_RAW (like 'u' for UDP).
                * Otherwise it remains the ordinary read mode bit.
                */
               if (status & Fs_Socket) {
                  sock_type = SOCK_T_RAW;
                  continue;
                  }
#endif                                  /* PosixFns */
#if HAVE_LIBSSL
               /* "er": target is raw key material rather than a path */
               if (status & Fs_Encrypt) {
                  crypto_raw = 1;
                  continue;
                  }
#endif                                  /* HAVE_LIBSSL */
               status |= Fs_Read;
               continue;
            case 'w':
            case 'W':
               status |= Fs_Write;
               continue;
            case '-':
                  do_verify = 0;
                  continue;
            case 's':
            case 'S':
#if HAVE_LIBSSH
               /*
                * After 'h', 's' is SFTP.  After 'm' it remains
                * Messaging short-request.  Otherwise ignored.
                */
               if (status & Fs_SSH) {
                  ssh_sftp = 1;
                  continue;
                  }
#endif                                  /* HAVE_LIBSSH */
#ifdef Messaging
               if (status & Fs_Messaging) {
                  is_shortreq = 1;
                  continue;
                  }
#endif                                  /* Messaging */
               continue;

            case 't':
            case 'T':
               status &= ~Fs_Untrans;
               continue;

#ifdef UniconUnicode
            case 'i':
            case 'I':
               status |= Fs_Unicode;
               continue;
#endif                                  /* UniconUnicode */

            case '6':
#if defined(PosixFns) || defined(Messaging)
              is_ipv6 = 1;
              continue;
#endif                                  /* PosixFns || Messaging */
            case '4':
#if defined(PosixFns) || defined(Messaging)
              is_ipv4 = 1;
              continue;
#endif                                  /* PosixFns || Messaging */

            case 'u':
            case 'U':
#ifdef PosixFns
               sock_type = SOCK_T_DGRAM;
#endif                                  /* PosixFns */
               if ((status & Fs_Socket)==0)
                  status |= Fs_Untrans;
               continue;

#if UNIX || VMS || NT
            case 'p':
            case 'P':
               status |= Fs_Pipe;
               continue;
#endif                                  /* UNIX ... */

            case 'x':
            case 'X':
            case 'g':
            case 'G':
#ifdef Graphics
               status |= Fs_Window | Fs_Read | Fs_Write;
#ifdef XWindows
               XInitThreads();
#endif                                  /* XWindows */
               continue;
#else                                   /* Graphics */
               set_errortext(148);
               fail;
#endif                                  /* Graphics */

            case 'l':
            case 'L':
#ifdef PosixFns
               if (status & Fs_Socket) {
                  status |= Fs_Listen | Fs_Append;
                  continue;
                  }
#endif                                  /* PosixFns */
#ifdef Graphics3D
               if (status & Fs_Window) {
                  status |= Fs_Window3D;
                  continue;
                  }
#else                                   /* Graphics3D */
               set_errortext(1045);
               fail;
#endif                                  /* Graphics3D */


            case 'd':
            case 'D':
#ifdef Dbm
               status |= Fs_Dbm;
               continue;
#else
               set_errortext(1045);
               fail;
#endif                                  /* DBM */

            case 'm':
            case 'M':
#ifdef Messaging
               status |= Fs_Messaging|Fs_Read|Fs_Write;
               continue;
#else
               set_errortext(1045);
               fail;
#endif                                  /* Messaging */

            case 'n':
            case 'N':
#ifdef PosixFns
               status |= Fs_Socket|Fs_Read|Fs_Write|Fs_Unbuf;
               continue;

#else                                   /* PosixFns */
               set_errortext(1045);
               fail;
#endif                                  /* PosixFns */


            case 'o':
            case 'O':
#ifdef ISQL
               status |= Fs_ODBC;
               continue;

#else                                   /* ISQL */
               set_errortext(1045);
               fail;
#endif                                  /* ISQL */
            case 'v':
            case 'V':
#ifdef Messaging
               if (status & Fs_Messaging) {
                  status |= Fs_Verify;
                  continue;
                  }
#endif                                  /* Messaging */
#ifdef HAVE_VOICE
               status |= Fs_Voice;
               continue;
#else                                   /* HAVE_VOICE */
               set_errortext(1045);
               fail;
#endif                                  /* HAVE_VOICE */

            case 'z':
            case 'Z':
               /*
                * 'z' is a known letter even when zlib is not linked, so a
                * combination that is illegal anyway ("nz", "erz") is 209.
                * A mode that would actually compress fails later with 1045
                * when this build has no zlib.
                */
               status |= Fs_Compress;
               continue;

            default:
               runerr(209, spec);
            }
         }

      if (!open_mode_letters_ok(StrLoc(spec), StrLen(spec), status,
#if HAVE_LIBSSH
                                ssh_sftp
#else                                   /* HAVE_LIBSSH */
                                0
#endif                                  /* HAVE_LIBSSH */
                                ))
         runerr(209, spec);

#if !HAVE_LIBZ
      if (status & Fs_Compress) {
         set_errortext(1045);
         fail;
         }
#endif                                  /* !HAVE_LIBZ */

#if HAVE_LIBSSL
      /*
       * Pure crypto modes ("e" / "er" / "eh"): Fs_Encrypt without a
       * socket, SSH session, or ordinary file r/w intent.
       * File transforms ("re" / "we"): Fs_Encrypt with r/w — crypto over
       * the named file (UTR 27).
       */
      if ((status & Fs_Encrypt) && !(status & Fs_Socket)
#if HAVE_LIBSSH
          && !(status & Fs_SSH)
#endif                                  /* HAVE_LIBSSH */
          ) {
         if (status & (Fs_Read|Fs_Write|Fs_Append|Fs_Create)) {
            status |= Fs_Crypto;
            crypto_file_xform = 1;
            }
         else
            status |= Fs_Crypto;
         }
#endif                                  /* HAVE_LIBSSL */

      /*
       * Mode "er" takes raw key bytes rather than a file name, so a
       * zero byte or a leading ~/ in it is part of the key.
       */
#if HAVE_LIBSSL
      if (!(crypto_raw && (status & Fs_Crypto)))
#endif                                  /* HAVE_LIBSSL */
         {
         /* poison NUL resistance. */
         if (strlen(fnamestr) != StrLen(fname)) {
            set_errortext(218);
            fail;
            }

         /*
          * TODO: Preliminary tilde $HOME support. Need to extend to Windows,
          * and flesh out support for tilde-based syntax.  Need to think
          * about whether further is needed for multi-arg fnamestr e.g. mode "p"
          */
         if (fnamestr[0] == '~') {
            /*
             * Expand only if HOME is set and the result fits; otherwise
             * the name is used as given.
             */
            if (fnamestr[1] == '/' &&
                getenv_r("HOME", home_sbuf, sizeof(home_sbuf)-1) == 0) {
               home_sbuf[sizeof(home_sbuf)-1] = '\0';
               if (strlen(home_sbuf) + strlen(fnamestr+1) < sizeof(home_sbuf)) {
                  strcat(home_sbuf, fnamestr+1);
                  /*
                   * The file keeps its name, so the expanded name has to
                   * outlive this call: put it in the string region rather
                   * than leave the file pointing at home_sbuf on the stack.
                   */
                  Protect(fnamestr = alcstr(home_sbuf, strlen(home_sbuf)+1),
                          runerr(0));
                  }
               }
            }
         }

      /*
       * A dbm or SQL database is one kind of file and cannot also be
       * another.  A second kind's letter leaves both kinds' bits in the
       * status of whichever one gets opened, and the other kind's
       * operations then take its fd for something it is not.  Only a
       * second kind is refused; every other letter is left to mean what
       * it has always meant.
       */
      if ((status & Fs_NoStream) && (status & (Fs_Pipe | Fs_Window3D
#ifdef Graphics
                                               | Fs_Window
#endif                                  /* Graphics */
#ifdef PosixFns
                                               | Fs_Socket | Fs_Listen
#if HAVE_LIBSSL
                                               | Fs_Encrypt | Fs_Crypto
#endif                                  /* HAVE_LIBSSL */
#if HAVE_LIBSSH
                                               | Fs_SSH
#endif                                  /* HAVE_LIBSSH */
#endif                                  /* PosixFns */
#ifdef Messaging
                                               | Fs_Messaging
#endif                                  /* Messaging */
#if HAVE_LIBZ
                                               | Fs_Compress
#endif                                  /* HAVE_LIBZ */
#ifdef HAVE_VOICE
                                               | Fs_Voice
#endif                                  /* HAVE_VOICE */
#ifdef PseudoPty
                                               | Fs_Pty
#endif                                  /* PseudoPty */
                                               )))
         runerr(209, spec);
#if defined(Dbm) && defined(ISQL)
      if ((status & Fs_Dbm) && (status & Fs_ODBC))
         runerr(209, spec);
#endif                                  /* Dbm && ISQL */

      /*
       * Construct a mode field for fopen/popen.
       */
      mode[0] = '\0';
      mode[1] = '\0';
      mode[2] = '\0';
      mode[3] = '\0';

#ifdef Dbm
      /* If we're opening a dbm database, the default is set further down to
         "rw" */
      if (!(status & Fs_Dbm))
#endif                                  /* Dbm */
#ifdef ISQL
      /* If we're opening a sql database, modes are not used */
      if (!(status & Fs_ODBC))
#endif                                  /* ISQL */

      if ((status & (Fs_Read|Fs_Write)) == 0) { /* default: read only */
         status |= Fs_Read;
#if HAVE_LIBSSH
         read_default = 1;
#endif                                  /* HAVE_LIBSSH */
         }
      if (status & Fs_Create)
         mode[0] = 'w';
      else if (status & Fs_Append)
         mode[0] = 'a';
      else if (status & Fs_Read)
         mode[0] = 'r';
      else
         mode[0] = 'w';

/*
 * The following code is operating-system dependent [@fsys.05].  Handle open
 *  modes.
 */

#if PORT
      if ((status & (Fs_Read|Fs_Write)) == (Fs_Read|Fs_Write))
         mode[1] = '+';
Deliberate Syntax Error
#endif                                  /* PORT */

#if UNIX || VMS
      if ((status & (Fs_Read|Fs_Write)) == (Fs_Read|Fs_Write))
         mode[1] = '+';
#endif                                  /* UNIX || VMS */

#if MSDOS
      if ((status & (Fs_Read|Fs_Write)) == (Fs_Read|Fs_Write)) {
         mode[1] = '+';
         mode[2] = ((status & Fs_Untrans) != 0) ? 'b' : 't';
         }
      else mode[1] = ((status & Fs_Untrans) != 0) ? 'b' : 't';
#endif                                  /* MSDOS */

#if MVS || VM
      if ((status & (Fs_Read|Fs_Write)) == (Fs_Read|Fs_Write)) {
         mode[1] = '+';
         mode[2] = ((status & Fs_Untrans) != 0) ? 'b' : 0;
         }
      else mode[1] = ((status & Fs_Untrans) != 0) ? 'b' : 0;
#endif                                  /* MVS || VM */

/*
 * End of operating-system specific code.
 */

      /*
       * Open the file with fopen or popen.
       */

#if HAVE_LIBSSL
      if (status & Fs_Crypto) {
         struct CryptoFile *cf = NULL;
         int rc = 0;
         word a;

         if (crypto_file_xform) {
            /*
             * "re" / "we": target is the data file; key via key= or handle.
             */
            char *fmode;
            int want_read = (status & (Fs_Read|Fs_Write|Fs_Append|Fs_Create))
                            == Fs_Read;

            cf = calloc(1, sizeof(struct CryptoFile));
            if (cf == NULL) { set_errortext(1317); fail; }
            cf->op = CRYPTO_OP_MATERIAL;
            cf->xform = 1;

            /* Pass 1: attributes except key= (op= must land first). */
            for (a = 0; a < n; a++) {
               tended struct descrip as;
               char nbuf[64];
               word eq, vlen;
               char *v;
               if (is:null(attr[a]) || is:file(attr[a])) continue;
               if (!cnv:string(attr[a], as)) {
                  cryptofile_free(cf); runerr(103, attr[a]);
                  }
               for (eq = 0; eq < StrLen(as); eq++)
                  if (StrLoc(as)[eq] == '=') break;
               if (eq >= StrLen(as) || eq >= (word)sizeof(nbuf)) {
                  cryptofile_free(cf); set_errortext(1302); fail;
                  }
               memcpy(nbuf, StrLoc(as), eq);
               nbuf[eq] = '\0';
               if (strcasecmp(nbuf, "key") == 0) continue;
               v = StrLoc(as) + eq + 1;
               vlen = StrLen(as) - eq - 1;
               if ((rc = crypto_setattr(cf, nbuf, v, vlen)) != 0) {
                  cryptofile_free(cf); set_errortext(rc); fail;
                  }
               }
            /* Pass 2: key= paths, then handle attributes. */
            for (a = 0; a < n; a++) {
               tended struct descrip as;
               char nbuf[64];
               word eq, vlen;
               char *v;
               if (is:null(attr[a]) || is:file(attr[a])) continue;
               if (!cnv:string(attr[a], as)) continue;
               for (eq = 0; eq < StrLen(as); eq++)
                  if (StrLoc(as)[eq] == '=') break;
               if (eq >= StrLen(as) || eq >= (word)sizeof(nbuf)) continue;
               memcpy(nbuf, StrLoc(as), eq);
               nbuf[eq] = '\0';
               if (strcasecmp(nbuf, "key") != 0) continue;
               v = StrLoc(as) + eq + 1;
               vlen = StrLen(as) - eq - 1;
               if ((rc = crypto_setattr(cf, nbuf, v, vlen)) != 0) {
                  cryptofile_free(cf); set_errortext(rc); fail;
                  }
               }
            for (a = 0; a < n; a++) {
               if (is:null(attr[a]) || !is:file(attr[a])) continue;
               if ((rc = crypto_borrow_handle(cf, &attr[a])) != 0) {
                  cryptofile_free(cf); set_errortext(rc); fail;
                  }
               }

            if (cf->op == CRYPTO_OP_MATERIAL) {
               cryptofile_free(cf); set_errortext(1316); fail;
               }
            if (cf->op == CRYPTO_OP_HASH) {
               if (!want_read) {
                  cryptofile_free(cf); set_errortext(1316); fail;
                  }
               }
            else if (cf->op == CRYPTO_OP_ENCRYPT) {
               if (want_read) {
                  cryptofile_free(cf); set_errortext(1316); fail;
                  }
               }
            else if (cf->op == CRYPTO_OP_DECRYPT) {
               if (!want_read) {
                  cryptofile_free(cf); set_errortext(1316); fail;
                  }
               }
            else {
               cryptofile_free(cf); set_errortext(1316); fail;
               }

            fmode = want_read ? "rb" : "wb";
            cf->fp = fopen(fnamestr, fmode);
            if (cf->fp == NULL) {
               cryptofile_free(cf);
               set_syserrortext(errno);
               fail;
               }

            /* Preserve r/w intent; binary I/O. */
            status |= Fs_Untrans;
            status &= ~(Fs_Read|Fs_Write|Fs_Append|Fs_Create);
            if (want_read)
               status |= Fs_Read;
            else
               status |= Fs_Write;

            MakeStr(fnamestr, strlen(fnamestr), &filename);
            Protect(fl = alcfile(NULL, status, &filename), runerr(0));
            fl->fd.cf = cf;
            return file(fl);
            }

         status |= Fs_Read | Fs_Write;

         if (crypto_op == CRYPTO_OP_HASH) {
            /* "eh": target is the algorithm name */
            tended char *alg;
            cf = calloc(1, sizeof(struct CryptoFile));
            if (cf == NULL) { set_errortext(1317); fail; }
            cf->op = CRYPTO_OP_HASH;
            if (!cnv:C_string(fname, alg)) {
               cryptofile_free(cf); runerr(103, fname);
               }
            cf->md = EVP_get_digestbyname(alg);
            if (cf->md == NULL) {
               cryptofile_free(cf); set_errortext(1311); fail;
               }
            for (a = 0; a < n; a++) {
               tended struct descrip as;
               char nbuf[64];
               word eq, vlen;
               char *v;
               if (is:null(attr[a]) || is:file(attr[a])) continue;
               if (!cnv:string(attr[a], as)) {
                  cryptofile_free(cf); runerr(103, attr[a]);
                  }
               for (eq = 0; eq < StrLen(as); eq++)
                  if (StrLoc(as)[eq] == '=') break;
               if (eq >= StrLen(as) || eq >= (word)sizeof(nbuf)) {
                  cryptofile_free(cf); set_errortext(1302); fail;
                  }
               memcpy(nbuf, StrLoc(as), eq);
               nbuf[eq] = '\0';
               v = StrLoc(as) + eq + 1;
               vlen = StrLen(as) - eq - 1;
               /* the target names the algorithm; alg= would be a second one */
               if (strcasecmp(nbuf, "alg") == 0) {
                  cryptofile_free(cf); set_errortext(1302); fail;
                  }
               if ((rc = crypto_setattr(cf, nbuf, v, vlen)) != 0) {
                  cryptofile_free(cf); set_errortext(rc); fail;
                  }
               }
            }
         else {
            int have_op = (crypto_op == CRYPTO_OP_RAND);   /* "e?" */
            for (a = 0; a < n; a++) {
               tended char *tmps;
               if (is:null(attr[a]) || is:file(attr[a])) continue;
               if (!cnv:C_string(attr[a], tmps)) continue;
               if (strncasecmp(tmps, "op=", 3) == 0) { have_op = 1; break; }
               }

            if (!have_op) {
               /* a material handle takes only keypass= and type= */
               for (a = 0; a < n; a++) {
                  tended char *tmps;
                  char *eqp;
                  if (is:null(attr[a])) continue;
                  if (is:file(attr[a])) {
                     set_errortext(1302); fail;
                     }
                  if (!cnv:C_string(attr[a], tmps)) runerr(103, attr[a]);
                  eqp = strchr(tmps, '=');
                  if (eqp == NULL ||
                      !((eqp - tmps == 7 && strncasecmp(tmps, "keypass", 7) == 0) ||
                        (eqp - tmps == 4 && strncasecmp(tmps, "type", 4) == 0))) {
                     set_errortext(1302); fail;
                     }
                  }
               cf = crypto_open_material(&fname, crypto_raw, attr, n, &rc);
               if (cf == NULL) { set_errortext(rc); fail; }
               }
            else {
               int seeded = 0, rated = 0, srcrole = 0; /* 1 "seed", 2 "reseed" */
               char provbuf[32], *prov = NULL;
               cf = calloc(1, sizeof(struct CryptoFile));
               if (cf == NULL) { set_errortext(1317); fail; }
               cf->op = crypto_op;      /* CRYPTO_OP_RAND for "e?" */

               for (a = 0; a < n; a++) {
                  tended struct descrip as;
                  char nbuf[64];
                  word eq, vlen;
                  char *v;
                  if (is:null(attr[a]) || is:file(attr[a])) continue;
                  if (!cnv:string(attr[a], as)) {
                     cryptofile_free(cf); runerr(103, attr[a]);
                     }
                  /*
                   * "seed" or "reseed" alone says how an op=rand handle
                   *  uses its source handle: as its only entropy, or
                   *  added to the operating system's.
                   */
                  if ((StrLen(as) == 4 && strncasecmp(StrLoc(as), "seed", 4) == 0) ||
                      (StrLen(as) == 6 && strncasecmp(StrLoc(as), "reseed", 6) == 0)) {
                     int role = StrLen(as) == 4 ? 1 : 2;
                     if (srcrole != 0 && srcrole != role) {
                        cryptofile_free(cf); set_errortext(1316); fail;
                        }
                     srcrole = role;
                     continue;
                     }
                  for (eq = 0; eq < StrLen(as); eq++)
                     if (StrLoc(as)[eq] == '=') break;
                  if (eq >= StrLen(as) || eq >= (word)sizeof(nbuf)) {
                     cryptofile_free(cf); set_errortext(1302); fail;
                     }
                  memcpy(nbuf, StrLoc(as), eq);
                  nbuf[eq] = '\0';
                  v = StrLoc(as) + eq + 1;
                  vlen = StrLen(as) - eq - 1;
                  /*
                   * op=rand is set only here, where the target names
                   *  the source; crypto_setattr() refuses it.
                   */
                  if (strcasecmp(nbuf, "op") == 0 && vlen == 4 &&
                      strncmp(v, "rand", 4) == 0) {
                     if (cf->op != CRYPTO_OP_MATERIAL &&
                         crypto_op != CRYPTO_OP_RAND) {
                        cryptofile_free(cf); set_errortext(1316); fail;
                        }
                     cf->op = CRYPTO_OP_RAND;
                     continue;
                     }
                  if (crypto_op == CRYPTO_OP_RAND && strcasecmp(nbuf, "op") == 0) {
                     cryptofile_free(cf); set_errortext(1316); fail;
                     }
                  if (strcasecmp(nbuf, "provider") == 0) {  /* with the source */
                     if (vlen == 0 || vlen >= (word)sizeof(provbuf) ||
                         memchr(v, '\0', vlen) != NULL) {
                        cryptofile_free(cf); set_errortext(1311); fail;
                        }
                     memcpy(provbuf, v, vlen);
                     provbuf[vlen] = '\0';
                     prov = provbuf;
                     continue;
                     }
                  if (strcasecmp(nbuf, "seed") == 0 ||   /* once the source is open */
                      strcasecmp(nbuf, "reseed") == 0) {
                     seeded = 1;
                     continue;
                     }
                  if (strcasecmp(nbuf, "entropy") == 0) {  /* once op=rand is known */
                     rated = 1;
                     continue;
                     }
                  if ((rc = crypto_setattr(cf, nbuf, v, vlen)) != 0) {
                     cryptofile_free(cf); set_errortext(rc); fail;
                     }
                  }
               if (cf->op == CRYPTO_OP_MATERIAL) {
                  cryptofile_free(cf); set_errortext(1316); fail;
                  }

               /*
                * op=rand needs no key material: the target names the
                *  generator ("default", "ctr-drbg", "hash-drbg", ...).
                */
               if ((seeded || rated || prov != NULL) && cf->op != CRYPTO_OP_RAND) {
                  cryptofile_free(cf); set_errortext(1316); fail;
                  }
               if (srcrole != 0 && cf->op != CRYPTO_OP_RAND) {
                  cryptofile_free(cf); set_errortext(1316); fail;
                  }
               if (cf->op == CRYPTO_OP_RAND) {
                  int pass, nsrc = 0;
                  /*
                   * A handle argument is the entropy source of a DRBG:
                   *  held before the DRBG is opened, since a "seed"
                   *  source seeds it from the start.
                   */
                  for (a = 0; a < n; a++) {
                     struct b_file *hf;
                     if (is:null(attr[a]) || !is:file(attr[a])) continue;
                     if (nsrc++ > 0) {          /* one source */
                        cryptofile_free(cf); set_errortext(1316); fail;
                        }
#ifdef Concurrent
                     MUTEX_LOCKID_CONTROLLED(BlkD(attr[a],File)->mutexid);
#endif                                  /* Concurrent */
                     hf = BlkD(attr[a],File);
                     if (!(hf->status & Fs_Crypto) || hf->fd.cf == NULL)
                        rc = 1316;
                     else
                        rc = crypto_rand_hold(cf, hf->fd.cf, srcrole == 1);
#ifdef Concurrent
                     MUTEX_UNLOCKID(hf->mutexid);
#endif                                  /* Concurrent */
                     if (rc != 0) {
                        cryptofile_free(cf); set_errortext(rc); fail;
                        }
                     }
                  if (srcrole != 0 && nsrc == 0) {
                     cryptofile_free(cf); set_errortext(1316); fail;
                     }
                  /*
                   * entropy= before the source opens, since a "seed"
                   *  source feeds the DRBG from the start.
                   */
                  for (a = 0; rated && a < n; a++) {
                     tended struct descrip as;
                     if (is:null(attr[a]) || is:file(attr[a])) continue;
                     if (!cnv:string(attr[a], as)) continue;
                     if (StrLen(as) <= 7 || StrLoc(as)[7] != '=' ||
                         strncasecmp(StrLoc(as), "entropy", 7) != 0)
                        continue;
                     if ((rc = crypto_setattr(cf, "entropy", StrLoc(as) + 8,
                                              StrLen(as) - 8)) != 0) {
                        cryptofile_free(cf); set_errortext(rc); fail;
                        }
                     }
                  if ((rc = crypto_rand_open(cf, fnamestr, prov)) != 0 ||
                      (rc = crypto_rand_start(cf)) != 0) {
                     cryptofile_free(cf);
                     if (rc > 0)                /* else &errortext is set */
                        set_errortext(rc);
                     fail;
                     }
                  /*
                   * seed=, then reseed=.
                   */
                  for (pass = 0; seeded && pass < 2; pass++)
                  for (a = 0; a < n; a++) {
                     tended struct descrip as;
                     char *nm = pass == 0 ? "seed" : "reseed";
                     word plen = (word)strlen(nm);
                     if (is:null(attr[a]) || is:file(attr[a])) continue;
                     if (!cnv:string(attr[a], as)) continue;
                     if (StrLen(as) <= plen || StrLoc(as)[plen] != '=' ||
                         strncasecmp(StrLoc(as), nm, plen) != 0)
                        continue;
                     if ((rc = crypto_setattr(cf, nm, StrLoc(as) + plen + 1,
                                              StrLen(as) - plen - 1)) != 0) {
                        cryptofile_free(cf); set_errortext(rc); fail;
                        }
                     }
                  }
               else {
                  struct CryptoFile *m;
                  m = crypto_open_material(&fname, crypto_raw, attr, n, &rc);
                  if (m == NULL) { cryptofile_free(cf); set_errortext(rc); fail; }
                  rc = crypto_borrow(cf, m);
                  cryptofile_free(m);
                  if (rc != 0) { cryptofile_free(cf); set_errortext(rc); fail; }
                  }

               for (a = 0; cf->op != CRYPTO_OP_RAND && a < n; a++) {
                  if (is:null(attr[a]) || !is:file(attr[a])) continue;
                  if ((rc = crypto_borrow_handle(cf, &attr[a])) != 0) {
                     cryptofile_free(cf); set_errortext(rc); fail;
                     }
                  }
               if ((rc = crypto_check_material(cf)) != 0) {
                  cryptofile_free(cf); set_errortext(rc); fail;
                  }
               }
            }

         /*
          * image() names a handle by its role or operation when the
          * target was raw key bytes or the handle is an operation, so
          * the key never shows; a key file keeps its name.
          */
         if (crypto_raw ||
             (cf->op != CRYPTO_OP_MATERIAL && cf->op != CRYPTO_OP_HASH)) {
            char *hn = crypto_handle_name(cf);
            Protect(StrLoc(filename) = alcstr(hn, (word)strlen(hn)),
                    runerr(0));
            SetStrLen(filename, strlen(hn));
            }
         else {
            MakeStr(fnamestr, strlen(fnamestr), &filename);
            }
         Protect(fl = alcfile(NULL, status, &filename), runerr(0));
         fl->fd.cf = cf;
         return file(fl);
         }
#endif                                  /* HAVE_LIBSSL */

#ifdef Graphics
      if (status & Fs_Window) {
         /*
          * allocate an empty event queue for the window
          */
         Protect(hp = alclist(0, MinListSlots), runerr(0));

         /*
          * loop through attributes, checking validity
          */
         for (j = 0; j < n; j++) {
            if (is:null(attr[j]))
               attr[j] = emptystr;
            if (!is:string(attr[j]))
               runerr(109, attr[j]);
            }
#ifdef Graphics3D
         if (status & Fs_Window3D)
            f = wopengl(fnamestr, hp, attr, n, &err_index);
         else
#endif                                  /* Graphics3D */
            f = wopen(fnamestr, hp, attr, n, &err_index,0);

         if (f == NULL) {
            if (err_index >= 0) runerr(145, attr[err_index]);
            else if (err_index == -1) {
               /* count on wopen() to set &errortext */
               fail;
               }
            else runerr(305);
            }
         } else
#endif                                  /* Graphics */

#ifdef Messaging
            if (status & Fs_Messaging) {
               C_integer timeout = 0, timeout_set = 0;
               if (do_verify != 0)
                  status |= Fs_Verify;
               if (status & ~(Fs_Messaging|Fs_Read|Fs_Write|Fs_Untrans|Fs_Verify
#ifdef UniconUnicode
                              |Fs_Unicode
#endif
                             )) {
                  runerr(209, spec);
                  }
               else {
                  URI *puri;
                  register int a;

                  /* Check attributes (stolen from above) */
                  for (a=0; a<n; a++) {
                     if (is:null(attr[a])) {
                        attr[a] = emptystr;
                        }
                     else if (a==0 && cnv:C_integer(attr[a], timeout)) {
                        M_open_timeout = timeout;
                        timeout_set = 1;
                        }
                     else if (!is:string(attr[a])) {
                        runerr(109, attr[a]);
                        }
#ifdef MDEBUG
                     {
                     char *tmps;
                     if (cnv:C_string(attr[a], tmps)) {
                        fprintf(stderr, "header: %s\n", tmps);
                        fflush(stderr);

                        }
                     }
#endif                                  /* MDEBUG */
                     }

                  if (is_ipv4 && is_ipv6)
                    af_fam = AF_UNSPEC;
                  else if (is_ipv6)
                    af_fam = AF_INET6;
                  else if (is_ipv4)
                    af_fam = AF_INET;
                  else
                    af_fam = AF_UNSPEC;

                  /* Try to parse the filename as a URL and set the protocol family */
                  puri = uri_parse(fnamestr, af_fam);
                  switch (puri->status) {
                     case URI_OK:
                        break;
                     case URI_EMALFORMED:
                        runerr(1201, fname);
                        break;
                     case URI_ENOUSER:
                        runerr(1202, fname);
                        break;
                     case URI_EUNKNOWNSCHEME:
                        runerr(1203, fname);
                        break;
                     case URI_ECHECKERRNO:
                     default:
#ifdef PosixFns
                        if (errno != 0) {
                           set_syserrortext(errno);
                           }
#endif                                  /* PosixFns */
                        runerr(1204, fname);
                     }

                  f = (FILE *)Mopen(puri, &attr[timeout_set], n-timeout_set, is_shortreq, status);
                  if (Merror == 1212) {
                     /* The server refused; &errortext has its reply. */
                     uri_free(puri);
                     fail;
                     }
                  if (Merror > 1200) {
                    uri_free(puri);
                    runerr(Merror, fname);
                  }
                  uri_free(puri);
                  switch (Merror) {
                     case 0:
                        break;
                     case TP_ECONNECT: {
                        set_errortext_errno(1205, Mconnerrno);
                        fail;
                        }
                     case TP_EHOST: {
                        char gai[256];
                        /* &errortext has the resolver's message */
                        snprintf(gai, sizeof(gai), "%.*s",
                                 (int)StrLen(k_errortext), StrLoc(k_errortext));
                        set_errortext_detail(1206, gai);
                        fail;
                        }
                     case TP_EREAD:
                        set_errortext(1216);
                        fail;
                     case TP_ESERVER:
                        /* The server refused; &errortext has its reply. */
                        fail;
                     case TP_ETRUST:
                        set_errortext(1214);
                        fail;
                     case TP_EVERIFY:
                        set_errortext(1215);
                        fail;
                     case TP_EMEM:
                     case TP_EOPEN:
                     default:
                        runerr(1200, fname);
                        break;
                     }
                  }
               }
            else
#endif                                  /* Messaging */

#ifdef ISQL
   if (status & Fs_ODBC) {
      if (n < 2) runerr(103);
      if (!is:string(attr[0])) runerr(103, attr[0]);
      if (!is:string(attr[1])) runerr(103, attr[1]);
      if (n >= 3) {
         if (!is:string(attr[2])) runerr(103, attr[2]);
         f = isql_open(fnamestr, attr, attr+1, attr+2);
         }
      else { /* n == 2, treat as omitting table; user, password required */
         f = isql_open(fnamestr, NULL, attr, attr+1);
         }
      }
   else
#endif                                  /* ISQL */

#ifdef HAVE_VOICE
   if (status & Fs_Voice) {
      /* check arguments, number and type */
      /* attr[0] is a destination */
      if (n > 0) {
         tended char *tmps;

         if (is:null(attr[0]))
            attr[0] = emptystr;

         if (!is:string(attr[0]))
            runerr(109, attr[0]);

         if (cnv:C_string(attr[0], tmps))
            f = (FILE*) CreateVoiceSession(fnamestr,tmps);
         else {
            set_errortext(306);
            fail;
            }
      }
      else
        f = (FILE*) CreateVoiceSession(fnamestr,NULL);
      }
   else
#endif                                  /* HAVE_VOICE */

      /* a bidirectional pipe can mean only one thing: pseudotty */
      if (status == (Fs_Pipe | Fs_Read | Fs_Write)) {
#ifdef PseudoPty
         status = Fs_Pty | Fs_Read | Fs_Write;
         f = (FILE*) ptopen(fnamestr);
#else
         set_errortext(1045);
         fail;
#endif
         }
      else

#if UNIX || VMS || NT
      if (status & Fs_Pipe) {
         tended char *sbuf, *sbuf2, *my_s = NULL;
         int c, fnamestrlen = strlen(fnamestr);
         if ((FsNoUni(status) != (Fs_Read|Fs_Pipe)) &&
             (FsNoUni(status) != (Fs_Write|Fs_Pipe)))
            runerr(209, spec);
         /*
          * fnamestr is a program command line.  Extract its first
          * argument (the command) and expand that with a path search.
          * FIXME: Windows and DOS, etc. should check current dir (.) FIRST.
          */
         Protect(reserve(Strings, (fnamestrlen<<1)+PATH_MAX+2), runerr(0));
         sbuf = alcstr(fnamestr, fnamestrlen+1);
         sbuf[fnamestrlen] = '\0';
         /* what if it was a tab, instead of a space character? */
         if ((my_s = strchr(sbuf, ' ')) != NULL) *my_s = '\0';
         if (!strchr(sbuf,'\\') && !strchr(sbuf, '/')) {
            sbuf2 = alcstr(NULL, PATH_MAX+fnamestrlen+3);
            if (findonpath(sbuf, sbuf2, PATH_MAX) == NULL) {
               set_errortext(1050);
               fail;
               }
            fnamestr = sbuf2;
#if NT
            /*
             * if the path search came up with a space in the command name,
             * double quote the command. Maybe relevant for Macs, etc.
             */
            if (strchr(fnamestr, ' ')) {
               char *q = strdup(fnamestr);
               strcpy(fnamestr, "\"");
               strcat(fnamestr, q);
               strcat(fnamestr, "\"");
               free(q);
               }
#endif                                  /* NT */
            if (my_s) {
               strcat(fnamestr, " ");
               strcat(fnamestr, my_s+1);
               }
            }

         f = popen(fnamestr, mode);
         if (NULL == f) {set_errortext(1052); fail;}
         if (!strcmp(mode,"r")) {
            /* Try to read a byte. If we can't, treat it as "empty pipe" or "bad command" */

            if ((c = getc(f)) == EOF) {
              if (0 == pclose(f)) {set_errortext(1053);} else {set_errortext(1050);}
              fail;
            }
            else
               ungetc(c, f);
            }
         }
      else
#endif                                  /* UNIX || ... */

#ifdef Dbm
      if (status & Fs_Dbm) {
         int mode;
         extern void unicon_dbm_set_open(int lock, int timeout_ms);
         /*
          * A dbm table holds byte strings; "i" does not apply.
          */
         if (FsUniOf(status))
            runerr(209, spec);
         /*
          * "d" alone is read/write.
          */
         if ((status & Fs_Read && status & Fs_Write) || status == Fs_Dbm) {
            mode = O_RDWR|O_CREAT;
            status |= Fs_Read|Fs_Write;
         }
         else if (status & Fs_Write) {
            mode = O_WRONLY|O_CREAT;
         }
         else
           mode = O_RDONLY;

         /*
          * Same timeout rule as sockets: 0 (the default) waits until
          * the lock is free, and a positive count is milliseconds
          * before open() fails. lock=no skips the lock; lock=yes
          * is the default.
          */
         dbm_timeout = 0;
         for (dbm_ai = 0; dbm_ai < n; dbm_ai++) {
            char *p;
            word len;

            if (is:null(attr[dbm_ai]))
               continue;
            if (dbm_ai == 0 && cnv:C_integer(attr[dbm_ai], dbm_timeout)) {
               if (dbm_timeout < 0)
                  dbm_timeout = 0;
               continue;
               }
            if (!cnv:tmp_string(attr[dbm_ai], dbmattr))
               runerr(103, attr[dbm_ai]);
            p = StrLoc(dbmattr);
            len = StrLen(dbmattr);
            if (len > 5 && strncmp(p, "lock=", 5) == 0) {
               p += 5;
               len -= 5;
               if (len == 2 && strncmp(p, "no", 2) == 0)
                  status |= Fs_DbmNolock;
               else if (len == 3 && strncmp(p, "yes", 3) == 0)
                  status &= ~Fs_DbmNolock;
               else {
                  set_errortext(205);
                  fail;
                  }
               }
            else {
               set_errortext(205);
               fail;
               }
            }
         if (dbm_timeout > 2147483647)
            dbm_timeout = 2147483647;
         unicon_dbm_set_open((status & Fs_DbmNolock) ? 0 : 1,
                             (int)dbm_timeout);

         if ((f = (FILE *)dbm_open(fnamestr, mode, 0666)) == NULL) {
            set_errortext(191);
            fail;
            }
         }
      else
#endif                                  /* DBM */

#if HAVE_LIBZ
      if (status & Fs_Compress) {
         /*add new code here*/
         f = (FILE *)gzopen(fnamestr, mode);
         }
      else
#endif                                  /* HAVE_LIBZ */


#ifdef PosixFns
      {
#if HAVE_LIBSSL
        SSL *ssl = NULL;
        SSL_CTX *ctx = NULL;
#endif                                  /* HAVE_LIBSSL */
#if HAVE_LIBSSH
         if (status & Fs_SSH) {
            struct SSHfile *sshf;
            int isdir = 0;
            /*
             * With a channel, Fs_Socket routes stream I/O through the
             * existing socket dispatch points.  channel=no leaves a
             * transport-only session (Fs_SSH alone) for later
             * open(s, "hc"/"hs", ...).  Mode "hs" opens SFTP on the
             * new session in one step (the returned handle owns it).
             */
            if (ssh_cmd && ssh_sftp) {
               set_errortext_with_val(1331, "c");
               fail;
               }
            sshf = create_ssh_session(fnamestr, attr, n, do_verify,
                                      ssh_cmd, ssh_sftp);
            if (sshf == NULL)
               fail;                    /* &errortext already set */
            if (ssh_sftp) {
               struct SSHfile *sftpf;
               word ai, k;
               /*
                * Access can live in spec ("hsw") or in a trailing
                * mode-only token: open(host, "hs", "path=...", "w").
                * A token's access replaces the default read, so "w"
                * alone truncates the file rather than open it for
                * reading and writing.
                */
               word tacc = 0;
               for (ai = 0; ai < n; ai++) {
                  if (is:null(attr[ai]) || !cnv:tmp_string(attr[ai], filename))
                     continue;
                  for (k = 0; k < StrLen(filename); k++)
                     if (StrLoc(filename)[k] == '=')
                        break;
                  if (k < StrLen(filename))
                     continue;
                  for (k = 0; k < StrLen(filename); k++) {
                     switch (StrLoc(filename)[k]) {
                        case 'r': case 'R': tacc |= Fs_Read; break;
                        case 'w': case 'W': tacc |= Fs_Write; break;
                        case 'a': case 'A': tacc |= Fs_Write|Fs_Append; break;
                        case 'b': case 'B': tacc |= Fs_Read|Fs_Write; break;
                        }
                     }
                  }
               if (tacc != 0 && read_default)
                  status &= ~Fs_Read;
               status |= tacc;
               sftpf = create_sftp_file(sshf, attr, n, status, &isdir, 1);
               if (sftpf == NULL) {
                  ssh_close_file(sshf);
                  fail;
                  }
               sshf = sftpf;
               if (isdir)
                  status = Fs_SSH | Fs_Read | Fs_Directory;
               else {
                  status = Fs_SSH | (status & (Fs_Read|Fs_Write|Fs_Append));
                  if (!(status & (Fs_Read|Fs_Write)))
                     status |= Fs_Read;
                  }
               }
            else if (sshf->chan != NULL)
               status |= Fs_Socket | Fs_Read | Fs_Write;
            else
               status = Fs_SSH;  /* no channel: read and write are errors */
            MakeStr(fnamestr, strlen(fnamestr), &filename);
            Protect(fl = alcfile(0, status, &filename), runerr(0));
            fl->fd.sshf = sshf;
            fl->sock_gen = 0;
            return file(fl);
            }
         else
#endif                                  /* HAVE_LIBSSH */
         if (status & Fs_Socket) {
            if (is_ipv4 && is_ipv6)
               af_fam = AF_UNSPEC;
            else if (is_ipv6)
               af_fam = AF_INET6;
            else  if (is_ipv4)
               af_fam = AF_INET;
            else
               af_fam = AF_UNSPEC;

            /* The only allowed values for flags are "n" and "na" */
            if (status & ~(Fs_Read|Fs_Write|Fs_Socket|Fs_Append|Fs_Unbuf|Fs_Listen
#ifdef UniconUnicode
                          |Fs_Unicode
#endif
#if HAVE_LIBSSL
                          |Fs_Encrypt
#endif                                  /* HAVE_LIBSSL */
))
               runerr(209, spec);
#if HAVE_LIBSSL
            if ((status & Fs_Encrypt) && sock_type == SOCK_T_RAW)
               runerr(209, spec);       /* no TLS over raw IP */
            if (!(status & Fs_Encrypt)) {
               /* TLS attributes on a plain socket would do nothing */
               word ai, k;
               char nbuf[32];
               for (ai = 0; ai < n; ai++) {
                  tended struct descrip as;
                  if (is:null(attr[ai]) || !is:string(attr[ai])) continue;
                  as = attr[ai];
                  for (k = 0; k < StrLen(as) && StrLoc(as)[k] != '='; k++)
                     ;
                  if (k >= StrLen(as) || k >= (word)sizeof(nbuf)) continue;
                  memcpy(nbuf, StrLoc(as), k);
                  nbuf[k] = '\0';
                  if (is_ssl_attr(nbuf)) {
                     set_errortext_with_val(1310, nbuf);
                     fail;
                     }
                  }
               }
#endif                                  /* HAVE_LIBSSL */
            if (status & Fs_Append) {
               /*
                * On a server, timeout= limits the TLS or DTLS handshake
                * of an accepted connection; a plain accept and a
                * listener have nothing for it to limit.
                */
               {
               C_integer tmo;
               int tr = open_timeout_attr(attr, n, &tmo, 1310);
               if (tr < 0)
                  fail;
               if (tr > 0 && ((status & Fs_Listen)
#if HAVE_LIBSSL
                              || !(status & Fs_Encrypt)
#endif                                  /* HAVE_LIBSSL */
                              )) {
                  set_errortext_with_val(1310, "timeout");
                  fail;
                  }
#if !HAVE_LIBSSL
               if (tr > 0) {
                  set_errortext_with_val(1310, "timeout");
                  fail;
                  }
#endif                                  /* !HAVE_LIBSSL */
               }
#if HAVE_LIBSSL
               if(status & Fs_Encrypt) {
                  int ssl_type = (sock_type == SOCK_T_DGRAM)
                     ? DTLS_SERVER : TLS_SERVER;
                  ctx = create_ssl_context(attr, n, ssl_type, do_verify);
                  if (ctx == NULL) {
                    // errortext is already set
                    fail;
                  }
               }
#endif                                  /* HAVE_LIBSSL */

               /*
                * "na"/"nl" => bind (and listen/accept per sock_type).
                * sock_listen() counts itself out around its blocking
                * calls; it converts attributes and sets &errortext, so
                * it must be entered with this thread counted in.
                */
               fd = sock_listen(fnamestr, sock_type,
                                (status & Fs_Listen) != 0, af_fam, attr, n);

#if HAVE_LIBSSL
               if(fd > 0 && status & Fs_Encrypt) {
                 int err;
                 C_integer hs_timeout = TLS_HANDSHAKE_LIMIT;
                 ssl = SSL_new(ctx);
                  if (ssl == NULL) {
                    set_ssl_context_errortext(0, NULL);
                    if (sock_purge(fd))      /* fd may be a cached listener */
                       sock_close(fd);
                    SSL_CTX_free(ctx);
                    fail;
                  }
                  /*
                   * The handshake has a time limit, so a client that
                   * connects and stays silent cannot hold open().  A
                   * leading integer sets it; 0 means no limit.
                   */
                  if (n > 0 && !is:null(attr[0]) &&
                      !cnv:C_integer(attr[0], hs_timeout))
                     hs_timeout = TLS_HANDSHAKE_LIMIT;
                  (void)open_timeout_attr(attr, n, &hs_timeout, 1310); /* checked above */
                  if (sock_type == SOCK_T_DGRAM) {
                     DEC_NARTHREADS;
                     err = ssl_dtls_accept(ssl, fd, (hs_timeout > 2147483647)
                                           ? 2147483647 : (long)hs_timeout);
                     INC_NARTHREADS_CONTROLLED;
                     if (err != 1) {
                        if (err == -2)
                           set_errortext(1327);
                        else
                           set_ssl_handshake_errortext(ssl, -1);
                        if (sock_purge(fd))
                           sock_close(fd);
                        SSL_free(ssl);
                        SSL_CTX_free(ctx);
                        fail;
                        }
                     }
                  else {
                  SSL_set_fd(ssl, fd);
                  DEC_NARTHREADS;
                  err = ossl_handshake(ssl, 1, (hs_timeout > 2147483647)
                                       ? 2147483647 : (long)hs_timeout);
                  INC_NARTHREADS_CONTROLLED;

                  /*Check for error in accept.*/
                  if (err == -2) {
                    set_errortext(1327);
                    if (sock_purge(fd))      /* fd may be a cached listener */
                       sock_close(fd);
                    SSL_free(ssl);
                    SSL_CTX_free(ctx);
                    fail;
                  }
                  if (err<1) {
                    set_ssl_handshake_errortext(ssl, err);
                    if (sock_purge(fd))      /* fd may be a cached listener */
                       sock_close(fd);
                    SSL_free(ssl);
                    SSL_CTX_free(ctx);
                    fail;
                  }
                  }

               }
#endif                                  /* HAVE_LIBSSL */
               }
            else {
               C_integer timeout = 0;
#if HAVE_LIBSSL
               /*
                * A client handshake has the same default limit as a
                * server's; a leading integer replaces it.
                */
               C_integer hs_timeout = TLS_HANDSHAKE_LIMIT;
#endif                                  /* HAVE_LIBSSL */
               if (n > 0 && !is:null(attr[0])) {
                  /*
                   * A leading integer is a connection timeout; anything
                   * else is a socket attribute handled in sock_connect().
                   */
                  C_integer lead;
                  if (cnv:C_integer(attr[0], lead)) {
                     timeout = lead;
#if HAVE_LIBSSL
                     hs_timeout = lead;
#endif                                  /* HAVE_LIBSSL */
                     }
               }
               /*
                * timeout= is the named form of the leading integer;
                * given both, timeout= is the one used.
                */
               switch (open_timeout_attr(attr, n, &timeout, 1310)) {
                  case -1: fail;
#if HAVE_LIBSSL
                  case 1: hs_timeout = timeout; break;
#endif                                  /* HAVE_LIBSSL */
                  }
#if HAVE_LIBSSL
               if(status & Fs_Encrypt) {
                  int ssl_type = (sock_type == SOCK_T_DGRAM)
                     ? DTLS_CLIENT : TLS_CLIENT;
                  ctx = create_ssl_context(attr, n, ssl_type, do_verify);
                  if (ctx == NULL) {
                    // errortext is already set
                    fail;
                  }
               }
#endif                                  /* HAVE_LIBSSL */

               /*
                * Connect to a port (or raw destination).  As with
                * sock_listen(), sock_connect() counts itself out only
                * around its blocking calls.
                */
               fd = sock_connect(fnamestr, sock_type, timeout,
                                 af_fam, attr, n);
#if HAVE_LIBSSL
               if(fd > 0 && status & Fs_Encrypt){
                  int err;
                  ssl = SSL_new(ctx);
                  if (ssl == NULL) {
                    set_ssl_context_errortext(0, NULL);
                    sock_close(fd);
                    SSL_CTX_free(ctx);
                    fail;
                  }
                  tls_set_servername(ssl, fnamestr);
                  if (!tls_set_verify_host(ssl, fnamestr)) {
                    set_ssl_context_errortext(0, NULL);
                    sock_close(fd);
                    SSL_free(ssl);
                    SSL_CTX_free(ctx);
                    fail;
                  }
                  if (sock_type == SOCK_T_DGRAM) {
                     DEC_NARTHREADS;
                     err = ssl_dtls_connect(ssl, fd, (hs_timeout > 2147483647)
                                            ? 2147483647 : (long)hs_timeout);
                     INC_NARTHREADS_CONTROLLED;
                     if (err != 1) {
                        if (err == -2)
                           set_errortext(1327);
                        else if (err == -3)
                           set_syserrortext(ECONNREFUSED);
                        else
                           set_ssl_handshake_errortext(ssl, -1);
                        sock_close(fd);
                        SSL_free(ssl);
                        SSL_CTX_free(ctx);
                        fail;
                        }
                     }
                  else {
                  SSL_set_fd(ssl, fd);
                  DEC_NARTHREADS;
                  err = ossl_handshake(ssl, 0, (hs_timeout > 2147483647)
                                       ? 2147483647 : (long)hs_timeout);
                  INC_NARTHREADS_CONTROLLED;

                  /*Check for error in connect.*/
                  if (err == -2) {
                    set_errortext(1327);
                    sock_close(fd);
                    SSL_free(ssl);
                    SSL_CTX_free(ctx);
                    fail;
                  }
                  if (err<1) {
                    set_ssl_handshake_errortext(ssl, err);
                    sock_close(fd);
                    SSL_free(ssl);
                    SSL_CTX_free(ctx);
                    fail;
                  }
                  }
               }
#endif                                  /* HAVE_LIBSSL */


            }
            /*
             * read/reads is not allowed on a listener socket, only select
             * read/reads is not allowed on a UDP socket, only receive
             */
            if (status & Fs_Listen)
               status |= Fs_Socket | Fs_Listen;
            else if (sock_type == SOCK_T_DGRAM) {
               /*
                * Plain UDP is write-oriented (use receive).  Encrypted
                * UDP (DTLS) speaks through SSL_read/SSL_write like TLS.
                */
#if HAVE_LIBSSL
               if (status & Fs_Encrypt)
                  status |= Fs_Socket | Fs_Read | Fs_Write;
               else
#endif                                  /* HAVE_LIBSSL */
                  status |= Fs_Socket | Fs_Write;
               }
            else
               status |= Fs_Socket | Fs_Read | Fs_Write;

            if (!fd) {
               /*
                * When errno is 0 a more specific &errortext was already
                * set (bad socket attribute, getaddrinfo failure); don't
                * overwrite it with strerror(0).
                */
               if (errno != 0)
                  set_syserrortext(errno);
#if HAVE_LIBSSL
               if (ctx != NULL)
                  SSL_CTX_free(ctx);
#endif                                  /* HAVE_LIBSSL */
               fail;
               }

            /*
             * Although filename is a unicon value, it is used by
             * image, which in the case of a socket means sock_name, which
             * assumes it is a C string. Preserve its C string-ness.
             */
            MakeStr(fnamestr, strlen(fnamestr)+1, &filename);
            Protect(fl = alcfile(0, status, &filename), runerr(0));

#if HAVE_LIBSSL
            if (status & Fs_Encrypt) {
               fl->fd.ssl = ssl;
               }
            else
#endif                                  /* HAVE_LIBSSL */
              fl->fd.fd = fd;
#ifdef Concurrent
            /*
             * A second open of the same listener is another File on the
             * same socket.  Share the mutex so FIONBIO stays exclusive.
             */
            fl->mutexid = sock_shared_mutex(fd, fl->mutexid);
#endif                                  /* Concurrent */
#ifdef PosixFns
            /*
             * Remember the listener-cache generation so select()/accept
             * can refuse a descriptor number reused by a later open.
             */
            if (status & Fs_Listen)
               fl->sock_gen = sock_listener_gen(fd);
            else
               fl->sock_gen = sock_file_gen();
#endif                                  /* PosixFns */

            return file(fl);
            }
         else if (stat(fnamestr, &st) < 0) {
            /* stat reported an error; file does not exist */

            /*
             * A name with * or ? opened for reading lists the names that
             * match.  Opened for writing, it is an ordinary name: the
             * listing is not where the data should go.
             */
            if (!(status & Fs_Write) && (strlen(fnamestr) < MaxPath) &&
                (strchr(fnamestr, '*') || strchr(fnamestr, '?'))) {
#if NT
               char tempbuf[MaxPath + 1];
#endif                                  /* NT */
#if UNIX
               /*
                * attempt to open a wildcard: the file reads as the names
                * that match, one per line, and as empty if none do.
                *
                * This used to give the name to the shell in a for loop,
                * so a name holding $(command) or `command` ran it.  The
                * name is now expanded by wordexp(3), which does what the
                * shell did with it (several patterns separated by
                * spaces, ~, $VARIABLE, quoting) except run commands.
                * The names are handed over in an unnamed temporary file.
                * As before, a word is left out if it is the whole name
                * unchanged, which is a pattern that matched nothing.
                */
               unsigned long gi;
               /*
                * #host keeps these tests in the generated C. rtt's own
                * preprocessor runs before posix.h defines NoWordExp, and
                * would otherwise keep only the wordexp() branch.
                */
#host #ifdef NoWordExp
               glob_t gl;
#host #else                             /* NoWordExp */
               wordexp_t we;
#host #endif                            /* NoWordExp */

               if ((f = tmpfile()) == NULL) {
                  set_syserrortext(errno);
                  fail;
                  }
#host #ifdef NoWordExp
               /*
                * No wordexp(3).  Split the name into words the way the
                * shell did, honoring quotes, and expand each word with
                * glob(3).  $ and ` would be command or variable
                * substitution; refuse those rather than return a listing
                * that is not the one the shell would have produced.
                */
               {
               char *spec, *p, *w;
               char **words;
               int nwords, inword, quote, bad, wi;
               size_t slen;
               int gflags;

               slen = strlen(fnamestr);
               spec = (char *)malloc(slen + 1);
               words = (char **)malloc((slen + 1) * sizeof(char *));
               if (spec == NULL || words == NULL) {
                  free(spec);
                  free(words);
                  fclose(f);
                  set_syserrortext(errno);
                  fail;
                  }
               strcpy(spec, fnamestr);
               nwords = 0;
               inword = 0;
               quote = 0;
               bad = 0;
               w = spec;
               for (p = spec; *p != '\0'; p++) {
                  if (quote == '\'') {
                     if (*p == '\'') {
                        quote = 0;
                        continue;
                        }
                     }
                  else {
                     if (*p == '`' || *p == '$') {
                        bad = 1;
                        break;
                        }
                     if (quote == '"') {
                        if (*p == '"') {
                           quote = 0;
                           continue;
                           }
                        }
                     /*
                      * Unquoted, these end a command or redirect it, and
                      * wordexp(3) refuses a name that has one.
                      */
                     else if (strchr("|&;<>(){}\n", *p) != NULL) {
                        bad = 1;
                        break;
                        }
                     else if (*p == '"' || *p == '\'') {
                        quote = *p;
                        if (!inword) {
                           words[nwords++] = w;
                           inword = 1;
                           }
                        continue;
                        }
                     if (quote == 0 && (*p == ' ' || *p == '\t')) {
                        if (inword) {
                           *w++ = '\0';
                           inword = 0;
                           }
                        continue;
                        }
                     }
                  if (!inword) {
                     words[nwords++] = w;
                     inword = 1;
                     }
                  *w++ = *p;
                  }
               if (inword)
                  *w = '\0';
               if (quote)
                  bad = 1;
               if (bad) {
                  free(spec);
                  free(words);
                  fclose(f);
                  set_errortext(218);
                  fail;
                  }
#host #ifdef GLOB_TILDE
               gflags = GLOB_TILDE;
#host #else                             /* GLOB_TILDE */
               gflags = 0;
#host #endif                            /* GLOB_TILDE */
               for (wi = 0; wi < nwords; wi++) {
                  char *word = words[wi];
                  int gr;
                  if (word[0] == '\0')
                     continue;
                  if (strchr(word, '*') == NULL && strchr(word, '?') == NULL) {
                     if (strcmp(word, fnamestr) != 0)
                        fprintf(f, "%s\n", word);
                     continue;
                     }
                  memset(&gl, 0, sizeof(gl));
                  gr = glob(word, gflags, NULL, &gl);
                  if (gr != 0 && gr != GLOB_NOMATCH) {
                     globfree(&gl);
                     free(spec);
                     free(words);
                     fclose(f);
                     set_errortext(218);
                     fail;
                     }
                  if (gr == 0) {
                     for (gi = 0; gi < gl.gl_pathc; gi++)
                        if (strcmp(gl.gl_pathv[gi], fnamestr) != 0)
                           fprintf(f, "%s\n", gl.gl_pathv[gi]);
                     }
                  else if (strcmp(word, fnamestr) != 0)
                     fprintf(f, "%s\n", word);
                  globfree(&gl);
                  }
               free(spec);
               free(words);
               }
#host #else                             /* NoWordExp */
               we.we_wordc = 0;
               we.we_wordv = NULL;
               if (wordexp(fnamestr, &we, WRDE_NOCMD) == 0) {
                  for (gi = 0; gi < we.we_wordc; gi++)
                     if (strcmp(we.we_wordv[gi], fnamestr) != 0)
                        fprintf(f, "%s\n", we.we_wordv[gi]);
                  wordfree(&we);
                  }
#host #endif                            /* NoWordExp */
               if (fflush(f) != 0 || fseek(f, 0, SEEK_SET) != 0) {
                  set_syserrortext(errno);
                  fclose(f);
                  fail;
                  }
#endif                                  /* UNIX */
#if NT
                /*
                 * attempt to open a wildcard, do file completion
                 */
                strcpy(tempbuf, fnamestr);
                if (*tempbuf) {
                   struct b_cons *flnk;
                   FINDDATA_T fd;
                   if (!FINDFIRST(tempbuf, &fd)) {
                      set_errortext(218);
                      fail;
                      }
                   if ((f = mstmpfile()) == NULL) {
                      set_errortext(1051);
                      fail;
                      }
                   do {
                      fprintf(f, "%s\n", FILENAME(&fd));
                      } while (FINDNEXT(&fd));
                   FINDCLOSE(&fd);
                   fflush(f);
                   fseek(f, 0, SEEK_SET);
                   /*
                    * yet another special case: the tmpfile must be linked
                    * in to a list in order to be closed/deleted.
                    */
                   MakeStr(fnamestr, strlen(fnamestr), &filename);
                   Protect(fl = alcfile(f, status, &filename), runerr(0));
                   Protect(flnk = alccons((union block *)fl), runerr(0));
                   flnk->next = (union block *)LstTmpFiles;
                   LstTmpFiles = flnk;
                   return file(fl);
                   }
#endif                                  /* NT */
                /*
                 * Return the resulting file value. Duplicate of code below,
                 * because rtt does not support goto statements.
                 */
                if (f == NULL) {
                   set_syserrortext(errno);
                   fail;
                   }
                MakeStr(fnamestr, strlen(fnamestr), &filename);
                Protect(fl = alcfile(f, status, &filename), runerr(0));
#ifdef Graphics
                /*
                 * link in the Icon file value so this window can find it
                 */
                if (status & Fs_Window) {
                  linkfiletowindow((wbp)f, fl);
                  }
#endif                                  /* Graphics */
                return file(fl);
                }
            else
            if (errno == ENOENT && (status & Fs_Read)) {
               set_syserrortext(errno);
               fail;
               }
            else {
               f = fopen(fnamestr, mode);
               }
         }
         else {
            /*
             * check and see if the file was actually a directory
             */
            if (S_ISDIR(st.st_mode)) {
               if (status & Fs_Write)
                  runerr(173, fname);
               else {
#if !NT || defined(NTGCC)
                  f = (FILE *)opendir(fnamestr);
                  status |= Fs_Directory;
#else                                   /* !NT */
                  char tempbuf[512];
                  strcpy(tempbuf, fnamestr);
                  if (tempbuf[strlen(tempbuf)-1] != '\\')
                     strcat(tempbuf, "\\");
                  strcat(tempbuf, "*.*");
                  if (*tempbuf) {
                     FINDDATA_T fd;
                     if (!FINDFIRST(tempbuf, &fd)) {
                        set_errortext(218);
                        fail;
                        }
                     if ((f = mstmpfile()) == NULL) {
                        set_errortext(1051);
                        fail;
                        }
                     do {
                        fprintf(f, "%s\n", FILENAME(&fd));
                        }
                     while (FINDNEXT(&fd));
                     FINDCLOSE(&fd);
                     fflush(f);
                     fseek(f, 0, SEEK_SET);
                     }
#endif                                  /* NT */
                  }
               }
            else {
               f = fopen(fnamestr, mode);
               }
            }
         }
#else                                   /* PosixFns */
         f = fopen(fnamestr, mode);
#endif                                  /* PosixFns */

      /*
       * Fail if the file cannot be opened.
       */
      if (f == NULL) {
         set_syserrortext(errno);
         fail;
         }

      /*
       * Return the resulting file value.
       */
      MakeStr(fnamestr, strlen(fnamestr), &filename);

      Protect(fl = alcfile(f, status, &filename), runerr(0));

#ifdef Graphics
      /*
       * link in the Icon file value so this window can find it
       */
      if (status & Fs_Window) {
         linkfiletowindow((wbp)f, fl);
         }
#endif                                  /* Graphics */
      return file(fl);
      }
end


"read(f) - read line on file f."
function{0,1} read(f)
   /*
    * Default f to &input.
    */
   if is:null(f) then
      inline {
         f.dword = D_File;
         BlkLoc(f) = (union block *)&k_input;
         }
   else if !is:file(f) then
      runerr(105, f)

   abstract {
      return string
      }

   body {
      register word slen, rlen;
      tended char *sptr;
      int status;
      /* one more than the longest piece read: gzgets() adds a NUL */
      char sbuf[MaxReadStr+1];
      tended struct descrip s;
      FILE *fp;
      k_errornumber = 0;
      IntVal(amperErrno) = 0;

      /*
       * Get a pointer to the file and be sure that it is open for reading.
       */
      fp = BlkD(f,File)->fd.fp;
      status = LOAD_FLAGS(BlkLoc(f)->File.status);
      if ((status & Fs_Read) == 0) {
         if (status & Fs_Pipe) fail;
         runerr(212, f);
         }
      /* a keyed or tabular file has no stream of characters to read */
      if (status & Fs_NoStream)
         runerr(174, f);


#if HAVE_LIBSSL
      if (status & Fs_Crypto) {
         char *buf;
         word len;
         int rc;
         struct CryptoFile *cf = BlkD(f,File)->fd.cf;
         int xform = (cf != NULL && cf->xform);
         /*
          * op=rand: CRYPTO_RAND_READ fresh bytes, straight into the
          *  result, so threads sharing the handle each get their own.
          */
         if (cf != NULL && cf->op == CRYPTO_OP_RAND) {
            Protect(buf = alcstr(NULL, CRYPTO_RAND_READ), runerr(0));
            MakeStr(buf, CRYPTO_RAND_READ, &s);
            if ((rc = crypto_rand_fill(cf, (unsigned char *)StrLoc(s),
                                       CRYPTO_RAND_READ)) != 0) {
               set_errortext(rc); fail;
               }
            return s;
            }
         rc = crypto_read(cf, &buf, &len);
         if (rc != 0) { set_errortext(rc); fail; }
         /*
          * A file transform ends like a file: read() fails at its end.
          * An operation handle delivers its finished result once, even
          * when it is empty; a later read() is error 1316.
          */
         if (len == 0) {
            if (xform)
               fail;
            return emptystr;
            }
         Protect(StrLoc(s) = alcstr(buf, len), runerr(0));
         SetStrLen(s, len);
         return s;
         }
#endif                                  /* HAVE_LIBSSL */

/*
 * Should probably move these cases into getstrg() in rsys.r, where
 * the other cases, such as Fs_Messaging, are handled.
 */

#ifdef PosixFns
#if HAVE_LIBSSH
       if ((status & Fs_SSH) && !(status & Fs_Directory)) {
          /*
           * Channel and SFTP files: line-oriented read via ssh_getstrg.
           * Binary SFTP transfers should use reads().
           */
#ifdef Concurrent
          MUTEX_LOCKID_CONTROLLED(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
          SetStrLen(s, 0);
          do {
             DEC_NARTHREADS;
             if ((slen = sock_getstrg(sbuf, MaxReadStr, &f)) == -1) {
                INC_NARTHREADS_CONTROLLED;
#ifdef Concurrent
                MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
                /* end of file: a last line without a newline is a line */
                if (StrLen(s) > 0) {
                   UqMaybeTagRead(s, status);
                   return s;
                   }
                fail;
                }
             INC_NARTHREADS_CONTROLLED;
             if (slen == -3) {
#ifdef Concurrent
                MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
                set_ssh_errortext(BlkD(f,File)->fd.sshf->sess,
                                  BlkD(f,File)->fd.sshf->sfile ? 1335 : 1334);
                fail;
                }
             if (slen == 1 && *sbuf == '\n')
                break;
             rlen = slen < 0 ? (word)MaxReadStr : slen;

             Protect(reserve(Strings, rlen), runerr(0));
             if (StrLen(s) > 0 && !InRange(strbase,StrLoc(s),strfree)) {
                Protect(reserve(Strings, StrLen(s)+rlen), runerr(0));
                Protect((StrLoc(s) = alcstr(StrLoc(s),StrLen(s))), runerr(0));
                }

             Protect(sptr = alcstr(sbuf,rlen), runerr(0));
             if (StrLen(s) == 0)
                StrLoc(s) = sptr;
             SetStrLen(s, StrLen(s) + (rlen));
             if (StrLoc(s) [ StrLen(s) - 1 ] == '\n') { SetStrLen(s, StrLen(s) - 1); break; }
             }
          while (slen > 0);

#ifdef Concurrent
          MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
         UqMaybeTagRead(s, status);
         return s;
          }
#endif                                  /* HAVE_LIBSSH */
       if (status & Fs_Socket) {
          SetStrLen(s, 0);
          do {
             /* a waiting trap() handler runs first; s is tended */
             if (ReadWaitClosed(f, 0))
                runerr(212, f);
             DEC_NARTHREADS;
             if ((slen = sock_getstrg(sbuf, MaxReadStr, &f)) == -1) {
                /* EOF is no error; a last line without newline is a line */
                INC_NARTHREADS_CONTROLLED;
                if (StrLen(s) > 0) {
                   UqMaybeTagRead(s, status);
                   return s;
                   }
                fail;
                }
             INC_NARTHREADS_CONTROLLED;
             if (slen == -3) {
#if HAVE_LIBSSH
               if (status & Fs_SSH)
                  set_ssh_errortext(BlkD(f,File)->fd.sshf->sess, 1334);
#endif                                  /* HAVE_LIBSSH */
                /* else sock_getstrg already set errornumber/text */
                sock_putback(&f, StrLoc(s), StrLen(s));
                fail;
                }
             if (slen == 1 && *sbuf == '\n')
                break;
             rlen = slen < 0 ? (word)MaxReadStr : slen;

             Protect(reserve(Strings, rlen), runerr(0));
             if (StrLen(s) > 0 && !InRange(strbase,StrLoc(s),strfree)) {
                Protect(reserve(Strings, StrLen(s)+rlen), runerr(0));
                Protect((StrLoc(s) = alcstr(StrLoc(s),StrLen(s))), runerr(0));
                }

             Protect(sptr = alcstr(sbuf,rlen), runerr(0));
             if (StrLen(s) == 0)
                StrLoc(s) = sptr;
             SetStrLen(s, StrLen(s) + (rlen));
             if (StrLoc(s) [ StrLen(s) - 1 ] == '\n') { SetStrLen(s, StrLen(s) - 1); break; }
             else {
                /* no newline to trim; EOF? */
                }
             }
          while (slen > 0);

         UqMaybeTagRead(s, status);
         return s;
          }

      /*
       * well.... switching from unbuffered to buffered actually works so
       * we will allow it except for sockets.
       */
      if ((status & Fs_Unbuf) && (!(status & Fs_Messaging))) {
         if (status & Fs_Socket)
            runerr(1048, f);
         status &= ~Fs_Unbuf;
#ifdef Graphics
         /* windows never turn on buffering */
         if (! (status & Fs_Window))
#endif                                  /* Graphics */
            status |= Fs_Buff;
         BlkLoc(f)->File.status = status;
         }
#endif                                  /* PosixFns */

      /* add more restriction on non-seekable entities. */
      if ((status & Fs_Writing) && !(status & Fs_BPipe)) {
         if (fseek(fp, 0L, SEEK_CUR) != 0) {
            /* errors, e.g. EBADF not-seekable */
            set_syserrortext(errno);
            fail;
            }
         UNSET_FLAG_ATOMIC(BlkLoc(f)->File.status, Fs_Writing);
         }
      SET_FLAG_ATOMIC(BlkLoc(f)->File.status, Fs_Reading);

#ifdef ConsoleWindow
      /*
       * if file is &input, then make sure our console is open and read
       * from it, unless input redirected
       */
      if (fp == stdin
           && !(ConsoleFlags & StdInRedirect)
           ) {
        fp = OpenConsole();
        status = Fs_Window | Fs_Read | Fs_Write;
        }

#endif                                  /* ConsoleWindow */
      /*
       * Use getstrg to read a line from the file, failing if getstrg
       *  encounters end of file. [[ What about -2?]]
       */
      MakeStr("", 0, &s);
      do {

#ifdef Graphics
         pollctr >>= 1;
         pollctr++;
         if (status & Fs_Window) {
            /*
             * On X11 and SDL the waits in it count the thread out, for a
             * collection by another one; twice would be wrong.
             */
#ifdef MSWindows
            DEC_NARTHREADS;
#endif                                  /* MSWindows */
            slen = wgetstrg(sbuf,MaxReadStr,fp);
#ifdef MSWindows
            INC_NARTHREADS_CONTROLLED;
#endif                                  /* MSWindows */
            if (slen == -1)
               runerr(141);
            else if (slen == -2)
               runerr(143);
            else if (slen == -3) /* EOF */
               fail;
            }
         else
#endif                                  /* Graphics */

#ifdef PosixFns
#if !NT || defined(NTGCC)
          if (status & Fs_Directory) {
             struct dirent *d;
             char *s, *p=sbuf;
             IntVal(amperErrno) = 0;
             slen = 0;
#if HAVE_LIBSSH
             if (status & Fs_SSH) {
                slen = ssh_sftp_readdir(BlkD(f,File)->fd.sshf, sbuf, MaxReadStr);
                if (slen < 0)
                   fail;                /* end of dir, or error with text */
                }
             else {
#endif                                  /* HAVE_LIBSSH */
             DEC_NARTHREADS;
             d = readdir((DIR *)fp);
             INC_NARTHREADS_CONTROLLED;
             if (!d) {
                set_syserrortext(errno);
                fail;
             }
             s = d->d_name;
             while(*s && slen++ < MaxReadStr)
                *p++ = *s++;
             if (slen == MaxReadStr)
                slen = -2;
#if HAVE_LIBSSH
             }
#endif                                  /* HAVE_LIBSSH */
          }
          else
#endif
#endif                                  /* PosixFns */


#if HAVE_LIBZ
        /*
         * Read a line from a compressed file
         */
        if (status & Fs_Compress) {
            switch (gz_getline(&f, &s)) {
               case 0:  fail;
               case -1: runerr(0);
               }
            UqMaybeTagRead(s, status);
            return s;
            }

        else
#endif                                  /* HAVE_LIBZ */

#ifdef PseudoPty
           if (status & Fs_Pty) {
/*            struct timeval timeout;
              timeout.tv_sec = 1L;
              timeout.tv_usec = 0L; */
              /* ptgetstr()'s 10 seconds, less what read_wait() took */
              long left = 10000;
              if (ReadWaitClosedFor(f, left))
                 runerr(212, f);
              DEC_NARTHREADS;
              if ((slen = ptgetstrt(sbuf, MaxReadStr, (struct ptstruct *)fp,
                                    (unsigned long)left * 1000, 0)) == -1){
                 INC_NARTHREADS_CONTROLLED;
                 set_errortext(214);
                 fail;
                 }
              INC_NARTHREADS_CONTROLLED;
              }
         else
#endif                                  /* PseudoPty */

         {
         if (ReadWaitClosed(f, 0))
            runerr(212, f);
         if ((slen = getstrg(sbuf, MaxReadStr, &f)) == -1) {
#ifdef PosixFns
            set_syserrortext(errno);
#endif                                  /* PosixFns */
            fail;
            }
         }

         /*
          * Allocate the string read and make s a descriptor for it.
          */
         if ((status & Fs_Messaging) && (slen == -2)) rlen = MaxReadStr-1;
         else
         rlen = slen < 0 ? (word)MaxReadStr : slen;

         Protect(reserve(Strings, rlen), runerr(0));
         /*
          * If extending our read string bumped us into a new heap...
          */
         if (StrLen(s) > 0 && !InRange(strbase,StrLoc(s),strfree)) {
            /*
             * Copy the prefix into the new heap, followed by the new part.
             * Start by reserving enough space for the whole thing.
             */
            Protect(reserve(Strings, StrLen(s)+rlen), runerr(0));
            /*
             * recast this as a single call to alcstr(NULL, StrLen(s)+rlen)
             * followed by two copies.
             */
             { int i, j;
             sptr = alcstr(NULL, StrLen(s)+rlen);
             for(i=0; i<StrLen(s); i++) sptr[i] = StrLoc(s)[i];
             for(j=0; j<rlen; j++) sptr[i+j] = sbuf[j];
             StrLoc(s) = sptr;
             }
            }
         else
            Protect(sptr = alcstr(sbuf,rlen), runerr(0));

         if (StrLen(s) == 0)
            StrLoc(s) = sptr;
         SetStrLen(s, StrLen(s) + (rlen));
         } while (slen < 0);
      UqMaybeTagRead(s, status);
      return s;
      }
end


"reads(f,i) - read i characters on file f."

function{0,1} reads(f,i)
   /*
    * Default f to &input.
    */
   if is:null(f) then
      inline {
         f.dword = D_File;
         BlkLoc(f) = (union block *)&k_input;
         }
   else if !is:file(f) then
      runerr(105, f)

   /*
    * i defaults to 1 (read a single character)
    */
   if !def:C_integer(i,1L) then
      runerr(101, i)

   abstract {
      return string
      }

   body {
      register word slen, rlen;
      register char *sptr;
      char sbuf[MaxReadStr];
      uword bytesread = 0;
      uword Maxread = 0;
      long tally, nbytes;
      int status, fd, kk, plain;
      FILE *fp = NULL;
      tended struct descrip s;

#if defined(NTGCC) && (WordBits==32)
#passthru #if (__GNUC__==4) && (__GNUC_MINOR__>7)
#passthru #define stat _stat64i32
#passthru #endif
#endif                                  /* NTGCC && WordBits==32*/
      struct stat statbuf;

      /*
       * Get a pointer to the file and be sure that it is open for reading.
       */
      status = LOAD_FLAGS(BlkD(f,File)->status);
      if ((status & Fs_Read) == 0)
         runerr(212, f);

      /* a keyed or tabular file has no stream of characters to read */
      if (status & Fs_NoStream)
         runerr(174, f);

#if HAVE_LIBSSL
      if (status & Fs_Crypto) {
         char *buf;
         word len;
         int rc;
         /*
          * op=rand: exactly i secure random bytes; there is no "rest".
          */
         if (BlkD(f,File)->fd.cf != NULL &&
             BlkD(f,File)->fd.cf->op == CRYPTO_OP_RAND) {
            if (i <= 0) {
               irunerr(205, i);
               errorfail;
               }
            Protect(buf = alcstr(NULL, i), runerr(0));
            MakeStr(buf, i, &s);
            if ((rc = crypto_rand_fill(BlkD(f,File)->fd.cf,
                                       (unsigned char *)StrLoc(s), i)) != 0) {
               set_errortext(rc); fail;
               }
            return s;
            }
         /*
          * File-transform decrypt/hash: bounded reads.  Pipe crypto
          * ignores the bound and returns the full finalized result.
          */
         if (BlkD(f,File)->fd.cf != NULL && BlkD(f,File)->fd.cf->xform) {
            rc = crypto_reads(BlkD(f,File)->fd.cf, i, &buf, &len);
            if (rc != 0) { set_errortext(rc); fail; }
            if (len == 0) fail;
            Protect(StrLoc(s) = alcstr(buf, len), runerr(0));
            SetStrLen(s, len);
            return s;
            }
         /*
          * The finished result is delivered once, even when it is empty;
          * a later read() is error 1316.
          */
         rc = crypto_read(BlkD(f,File)->fd.cf, &buf, &len);
         if (rc != 0) { set_errortext(rc); fail; }
         if (len == 0) return emptystr;
         Protect(StrLoc(s) = alcstr(buf, len), runerr(0));
         SetStrLen(s, len);
         return s;
         }
#endif                                  /* HAVE_LIBSSL */

#ifdef Messaging
      if (status & Fs_Messaging) {
         struct MFile *mf = BlkLoc(f)->File.fd.mf;
         /* Casting to unsigned lets us use reads(f, -1) */

         Maxread = (unsigned)i <= MaxReadStr ? i : MaxReadStr;

         MakeStr(NULL, 0, &s);
         if (!MFIN(mf, READING)) {
            Mstartreading(mf);
            }
         nbytes = 0;
         do {
            if (bytesread > 0) {
               if (i>=0 && i - bytesread <= MaxReadStr)
                  Maxread = i - bytesread;
               else
                  Maxread = MaxReadStr;
               }
            Merror = 0;                 /* maybe left by another file */
            slen = tp_read(mf->tp, sbuf, Maxread);

            if (slen <= 0) {
               if (Merror >= 1200) {
                  runerr(Merror, f);
                  }
               if (bytesread == 0)
                  fail;
               else {
                  UqMaybeTagRead(s, status);
                  return s;
                  }
               }
            bytesread += slen;
            rlen = slen < 0 ? (word)MaxReadStr : slen;

            Protect(reserve(Strings, StrLen(s) + rlen), runerr(0));
            if (StrLen(s) > 0 && !InRange(strbase, StrLoc(s), strfree)) {
               Protect((StrLoc(s) =
                        alcstr(StrLoc(s), StrLen(s))), runerr(0));
               }

            Protect(sptr = alcstr(sbuf, rlen), runerr(0));
            if (StrLen(s) == 0)
               StrLoc(s) = sptr;
            SetStrLen(s, StrLen(s) + (rlen));

            } while ((i == -1) || (bytesread < i));

         UqMaybeTagRead(s, status);
         return s;
         }

      else
#endif                                  /* Messaging */

#ifdef PseudoPty
      if (status & Fs_Pty) {
         struct ptstruct *p;
         tended char *s;
         if (ReadWaitClosed(f, 0))
            runerr(212, f);
         p = (struct ptstruct *)BlkLoc(f)->File.fd.fp;
         s = alcstr(NULL, i);
         DEC_NARTHREADS;
         if ((slen = ptlongread(s, i, p)) == -1) {
            INC_NARTHREADS_CONTROLLED;
            set_errortext(214);
            fail;
            }
         INC_NARTHREADS_CONTROLLED;
         {
         /*
          * UqMaybeTagRead needs a descriptor it can mutate. return
          * string(p, n) builds the qualifier at the return site, so
          * there is no value to tag afterwards. MakeStr here points
          * at bytes already in string space -- no extra allocation.
          * The result is tended because it is a qualifier into string
          * space; local char *s shadows the outer descrip s.
          */
         tended struct descrip uq_result;
         MakeStr(s, slen, &uq_result);
         UqMaybeTagRead(uq_result, status);
         return uq_result;
         }
         }
      else
#endif                                  /* PseudoPty */


#ifdef PosixFns
#if HAVE_LIBSSH
         if ((status & Fs_SSH) && BlkD(f,File)->fd.sshf != NULL &&
             BlkD(f,File)->fd.sshf->sfile != NULL) {
            /*
             * SFTP regular file: raw byte transfer, read ahead.
             * Like sockets/messaging, reads(f,-1) loops until EOF.
             */
            int got;
#ifdef Concurrent
            MUTEX_LOCKID_CONTROLLED(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
            /* Casting to unsigned lets us use reads(f, -1) */
            Maxread = (unsigned)i <= MaxReadStr ? i : MaxReadStr;
            MakeStr(NULL, 0, &s);
            do {
               if (bytesread > 0) {
                  if (i >= 0 && i - bytesread <= MaxReadStr)
                     Maxread = i - bytesread;
                  else
                     Maxread = MaxReadStr;
                  }
               {
               /* load the channel before counting out; f's block may move */
               struct SSHfile *sshf = BlkD(f,File)->fd.sshf;
               DEC_NARTHREADS;
               got = ssh_chan_read(sshf, sbuf, Maxread, 1);
               INC_NARTHREADS_CONTROLLED;
               }
               if (got < 0) {
#ifdef Concurrent
                  MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
                  set_ssh_errortext(BlkD(f,File)->fd.sshf->sess, 1335);
                  fail;
                  }
               if (got == 0) {
#ifdef Concurrent
                  MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
                  if (bytesread == 0)
                     fail;              /* EOF with nothing read */
                  else {
                     UqMaybeTagRead(s, status);
                     return s;
                     }
                  }
               bytesread += got;
               rlen = got;
               Protect(reserve(Strings, StrLen(s) + rlen), runerr(0));
               if (StrLen(s) > 0 && !InRange(strbase, StrLoc(s), strfree)) {
                  Protect((StrLoc(s) =
                           alcstr(StrLoc(s), StrLen(s))), runerr(0));
                  }
               Protect(sptr = alcstr(sbuf, rlen), runerr(0));
               if (StrLen(s) == 0)
                  StrLoc(s) = sptr;
               SetStrLen(s, StrLen(s) + (rlen));
               } while ((i == -1) || (bytesread < i));
#ifdef Concurrent
            MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
            UqMaybeTagRead(s, status);
            return s;
            }
#endif                                  /* HAVE_LIBSSH */
         if (status & Fs_Socket) {
#if HAVE_LIBSSH
            /*
             * SSH channel (not SFTP): raw byte stream via u_read.
             * sock_getstrg() is line-oriented and blocks until '\\n', so
             * an interactive prompt like "host$ " would hang forever
             * with the bytes stuck inside ssh_getstrg()'s local buffer.
             * (SFTP regular files are handled above; read() stays
             * line-oriented via ssh_getstrg.)
             */
            if ((status & Fs_SSH) && BlkD(f,File)->fd.sshf != NULL &&
                BlkD(f,File)->fd.sshf->sfile == NULL &&
                BlkD(f,File)->fd.sshf->sdir == NULL) {
               if (i < 0) {
                  /* reads(f, -1): concatenate until EOF */
                  tended struct descrip chunk;
                  MakeStr("", 0, &s);
                  for (;;) {
                     /* u_read() counts out around its blocking reads */
                     if (u_read(&f, MaxReadStr, status, &chunk) == 0) {
                        if (StrLen(s) == 0)
                           fail;
                        UqMaybeTagRead(s, status);
                        return s;
                        }
                     Protect(reserve(Strings, StrLen(s) + StrLen(chunk)),
                             runerr(0));
                     if (StrLen(s) > 0 &&
                         !InRange(strbase, StrLoc(s), strfree)) {
                        Protect((StrLoc(s) =
                                 alcstr(StrLoc(s), StrLen(s))), runerr(0));
                        }
                     if (StrLen(s) == 0)
                        s = chunk;
                     else {
                        Protect(sptr = alcstr(StrLoc(chunk), StrLen(chunk)),
                                runerr(0));
                        SetStrLen(s, StrLen(s) + (StrLen(chunk)));
                        }
                     }
                  }
               if (u_read(&f, i, status, &s) == 0)
                  fail;
               /* reads(f, 0): nonblocking; fail if nothing available */
               if (i == 0 && StrLen(s) == 0)
                  fail;
               UqMaybeTagRead(s, status);
               return s;
               }
#endif                                  /* HAVE_LIBSSH */
            /* reads(f, -1) reads until the peer closes the connection */
            if (i < -1) {
               irunerr(205, i);
               errorfail;
               }
#if HAVE_LIBSSH && defined(Concurrent)
            if (status & Fs_SSH)
               MUTEX_LOCKID_CONTROLLED(BlkD(f,File)->mutexid);
#endif                                  /* HAVE_LIBSSH && Concurrent */
            SetStrLen(s, 0);
            Maxread = (i >= 0 && i <= MaxReadStr) ? i : MaxReadStr;
            do {
               if (bytesread > 0) {
                  if (i >= 0 && i - bytesread <= MaxReadStr)
                     Maxread = i - bytesread;
                  else
                     Maxread = MaxReadStr;
                  }
               /* not for SSH, read under its lock */
               if (ReadWaitClosed(f, 0))
                  runerr(212, f);
               DEC_NARTHREADS;
               if ((slen = sock_getstrg(sbuf, Maxread, &f)) == -1) {
                    /*IntVal(amperErrno) = errno; */
                    INC_NARTHREADS_CONTROLLED;
#if HAVE_LIBSSH && defined(Concurrent)
                    if (status & Fs_SSH)
                       MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* HAVE_LIBSSH && Concurrent */
                    if (bytesread == 0)
                        fail;
                    else {
                        UqMaybeTagRead(s, status);
                        return s;
                        }
                }
                INC_NARTHREADS_CONTROLLED;
                if (slen == -3) {
#if HAVE_LIBSSH
                    if (status & Fs_SSH) {
#ifdef Concurrent
                       MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
                       set_ssh_errortext(BlkD(f,File)->fd.sshf->sess, 1334);
                       }
#endif                                  /* HAVE_LIBSSH */
                    /* else sock_getstrg sets errortext */
                    sock_putback(&f, StrLoc(s), StrLen(s));
                    fail;
                   }

                if (slen > 0)
                    bytesread += slen;
                rlen = slen < 0 ? (word)MaxReadStr : slen;

                Protect(reserve(Strings, StrLen(s) + rlen), runerr(0));
                if (StrLen(s) > 0 && !InRange(strbase, StrLoc(s), strfree)) {
                    Protect(reserve(Strings, StrLen(s) + rlen), runerr(0));
                    Protect((StrLoc(s) =
                        alcstr(StrLoc(s), StrLen(s))), runerr(0));
                    }

                Protect(sptr = alcstr(sbuf, rlen), runerr(0));
                if (StrLen(s) == 0)
                    StrLoc(s) = sptr;
                SetStrLen(s, StrLen(s) + (rlen));
            } while ((i == -1) || (bytesread < i));
#if HAVE_LIBSSH && defined(Concurrent)
            if (status & Fs_SSH)
               MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* HAVE_LIBSSH && Concurrent */
            UqMaybeTagRead(s, status);
            return s;
        }

        /* FIXME: This is a hack to fix things for the release. The solution to be
         * implemented after release: all I/O is low-level, no stdio. This
         * makes the Fs_Buff/Fs_Unbuf go away and select will work --
         * correctly. */
        if (!(status & Fs_Unbuf) &&
            strcmp(StrLoc(BlkD(f,File)->fname), "pipe") != 0) {
            status |= Fs_Buff;
            SET_FLAG_ATOMIC(BlkLoc(f)->File.status, Fs_Buff);
        }
#endif                                  /* PosixFns */

      fp = BlkD(f,File)->fd.fp;
      if (status & Fs_Writing) {
         fseek(fp, 0L, SEEK_CUR);
         UNSET_FLAG_ATOMIC(BlkLoc(f)->File.status, Fs_Writing);
         }
      SET_FLAG_ATOMIC(BlkLoc(f)->File.status, Fs_Reading);

#ifdef ConsoleWindow
      /*
       * if file is &input, then make sure our console is open and read
       * from it, unless input redirected
       */
      if (fp == stdin
          && !(ConsoleFlags & StdInRedirect)
          ) {
        fp = OpenConsole();
        status = Fs_Read | Fs_Write | Fs_Window;
        }
#endif                                  /* ConsoleWindow */

#ifdef ReadDirectory
      /*
       *  If reading a directory, return up to i bytes of next entry.
       */
      if ((status & Fs_Directory) != 0) {
         char *sptr;
         struct dirent *de;
         if (i < 0) {
            irunerr(205, i);
            errorfail;
            }
#if HAVE_LIBSSH
         if (BlkD(f,File)->status & Fs_SSH) {
            char dbuf[MaxReadStr];
            int dlen = ssh_sftp_readdir(BlkD(f,File)->fd.sshf, dbuf, MaxReadStr);
            if (dlen < 0)
               fail;                    /* end of dir, or error with text */
            if (dlen > i)
               dlen = i;
            Protect(sptr = alcstr(dbuf, dlen), runerr(0));
            {
            /* Same as the pty reads() path: tag a named descriptor. */
            tended struct descrip uq_result;
            MakeStr(sptr, dlen, &uq_result);
            UqMaybeTagRead(uq_result, status);
            return uq_result;
            }
            }
#endif                                  /* HAVE_LIBSSH */
         DEC_NARTHREADS;
         de = readdir((DIR*) fp);
         INC_NARTHREADS_CONTROLLED;
         if (de == NULL) {
            set_syserrortext(errno);
            fail;
            }
         nbytes = strlen(de->d_name);
         if (nbytes > i)
            nbytes = i;
         Protect(sptr = alcstr(de->d_name, nbytes), runerr(0));
         {
         /*
          * Directory names are UTF-8 on most filesystems; tag on
          * request like any other text. Same tended-descriptor reason
          * as the pty reads() path: return string() cannot be tagged
          * after the fact.
          */
         tended struct descrip uq_result;
         MakeStr(sptr, nbytes, &uq_result);
         UqMaybeTagRead(uq_result, status);
         return uq_result;
         }
         }
#endif                                  /* ReadDirectory */

      /*
       * For ordinary files and pipes, reads -1 means the whole file.
       * The translation bit, the last operation and the other access
       * bits do not matter here.
       */
      plain = (FsNoUni(status) & ~(Fs_Untrans | Fs_Reading | Fs_Writing |
                          Fs_Pipe | Fs_Write | Fs_Append | Fs_Create)) ==
              (Fs_Read|Fs_Buff);
      if ((i == -1) && plain) {
         if ((fd = fileno(fp)) == -1) { set_syserrortext(errno); fail; }
         if ((kk = fstat(fd, &statbuf)) == -1) { set_syserrortext(errno); fail;}
         if ((statbuf.st_mode & S_IFMT) == S_IFREG && statbuf.st_size > 0)
            i = statbuf.st_size;
         else {
            /*
             * A pipe, a terminal or a file that reports no size, such
             * as one in /proc: read up to the end of the input.
             */
            char *rbuf, *nbuf;
            size_t rcap = 65536, rlen = 0, got;

            if (ReadWaitClosed(f, 0))
               runerr(212, f);
            if ((rbuf = malloc(rcap)) == NULL)
               runerr(0);
            for (;;) {
               DEC_NARTHREADS;
               got = longread(rbuf + rlen, sizeof(char), rcap - rlen, fp);
               INC_NARTHREADS_CONTROLLED;
               if (got == 0)
                  break;
               rlen += got;
               if (rlen == rcap) {
                  if ((nbuf = realloc(rbuf, rcap * 2)) == NULL) {
                     free(rbuf);
                     runerr(0);
                     }
                  rbuf = nbuf;
                  rcap *= 2;
                  }
               }
            if (rlen == 0) {
               free(rbuf);
               fail;
               }
            Protect(sptr = alcstr(rbuf, rlen), { free(rbuf); runerr(0); });
            free(rbuf);
            {
            tended struct descrip uq_result;
            StrLoc(uq_result) = sptr;
            SetStrLen(uq_result, rlen);
            UqMaybeTagRead(uq_result, status);
            return uq_result;
            }
            }
         }
      /*
       * For suspiciously large reads on regular files, cap at file size.
       * A pipe or terminal has no size to cap at.
       */
      else if ((i >= 65535) && plain) {
         if ((fd = fileno(fp)) == -1) { set_syserrortext(errno); fail; }
         if ((kk = fstat(fd, &statbuf)) == -1) { set_syserrortext(errno); fail;}
         if ((statbuf.st_mode & S_IFMT) == S_IFREG && statbuf.st_size > 0 &&
             i > statbuf.st_size)
            i = statbuf.st_size;
         }
      /*
       * Be sure that a positive number of bytes is to be read, or all
       * of a compressed file.
       */
      else if (i <= 0 && !(i == -1 && (status & Fs_Compress))) {
         irunerr(205, i);
         errorfail;
         }

#ifdef PosixFns
      /* Remember, sockets are always unbuffered */
      if ((status & Fs_Unbuf) && !(status & Fs_BPipe)) {
         /*
          * We do one read(2) call here to avoid interactions with stdio.
          * u_read() counts out around the read itself.
          */
         if (ReadWaitClosed(f, 1))
            runerr(212, f);
         if (u_read(&f, i, status, &s) == 0)    /* EOF, or sets errortext */
            fail;
         UqMaybeTagRead(s, status);
         return s;
      }
#endif                                  /* PosixFns */

      /*
       * A waiting trap() handler runs first, before the string is made.
       */
      if (ReadWaitClosed(f, 0))
         runerr(212, f);

#if HAVE_LIBZ
      /*
       * Read characters from a compressed file.  This thread stays counted
       * in, as the bytes go straight into the string region.
       */
      if (status & Fs_Compress) {
#ifdef Concurrent
         MUTEX_LOCKID_CONTROLLED(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
         slen = 0;
         if (i == -1) {
            /*
             * The whole file: how long it is shows only at its end.
             * Damaged data fails.  zlib 1.3.2 returns what comes before
             * the damage, with the error set.
             */
            char *rbuf, *nbuf;
            size_t rcap = 65536;
            int ern;

            rbuf = malloc(rcap);
            while (rbuf != NULL && !gzeof((gzFile)fp)) {
               tally = gzread((gzFile)fp, rbuf + slen,
                              (unsigned)Min(rcap - slen, 1 << 30));
               gzerror((gzFile)fp, &ern);
               if (ern == Z_BUF_ERROR)
                  SET_FLAG_ATOMIC(BlkD(f,File)->status, Fs_CutOff);
               else if (ern < 0)
                  tally = -1;
               if (tally <= 0) {
                  if (tally < 0)
                     slen = -1;
                  break;
                  }
               slen += tally;
               if (slen == rcap) {
                  if ((nbuf = realloc(rbuf, rcap * 2)) == NULL)
                     free(rbuf);
                  rbuf = nbuf;
                  rcap *= 2;
                  }
               }
            StrLoc(s) = (rbuf != NULL) ? alcstr(rbuf, Max(slen, 0)) : NULL;
            free(rbuf);
            }
         else
            StrLoc(s) = alcstr(NULL, i);
         if (i != -1 && StrLoc(s) != NULL && !gzeof((gzFile)fp)) {
            int ern;
            slen = gzread((gzFile) fp, StrLoc(s), i);
            /*
             * An unexpected end can show while there is data left to
             * return, and zlib 1.3.2 forgets it at the next call.
             */
            gzerror((gzFile)fp, &ern);
            if (ern == Z_BUF_ERROR)
               SET_FLAG_ATOMIC(BlkD(f,File)->status, Fs_CutOff);
            }
         if (StrLoc(s) != NULL && slen <= 0) {
            if (gzeof((gzFile)fp))
               set_gzeoferrortext((gzFile)fp,
                              LOAD_FLAGS(BlkD(f,File)->status) & Fs_CutOff);
            else
               set_gzerrortext((gzFile)fp);
            }
#ifdef Concurrent
         MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
         if (StrLoc(s) == NULL)
            runerr(0);
         if (slen <= 0)
            fail;
         SetStrLen(s, slen);
         UqMaybeTagRead(s, status);
         return s;
         }
#endif                                  /* HAVE_LIBZ */

      /*
       * For now, assume we can read the full number of bytes.
       */
      Protect(StrLoc(s) = alcstr(NULL, i), runerr(0));
      SetStrLen(s, 0);

#ifdef Graphics
      pollctr >>= 1;
      pollctr++;
      if (status & Fs_Window) {
         tally = wlongread(StrLoc(s),sizeof(char),i,fp);
         if (tally == -1)
            runerr(141);
         else if (tally == -2)
            runerr(143);
         else if (tally == -3) /* EOF */
            fail;
         }
      else {
#endif                                  /* Graphics */
      DEC_NARTHREADS;
      tally = longread(StrLoc(s),sizeof(char),i,fp);
      INC_NARTHREADS_CONTROLLED;
#ifdef Graphics
      }
#endif                                  /* Graphics */

      if (tally == 0) /* EOF */
         fail;
      SetStrLen(s, tally);
      /*
       * Unicode: tagged only for a file opened with "i" (Fs_Unicode),
       * so reads from other files pay no scan.
       */
      UqMaybeTagRead(s, status);
      /*
       * We may not have used the entire amount of storage we reserved.
       */
      nbytes = DiffPtrs(StrLoc(s) + tally, strfree);
      EVStrAlc(nbytes);
      strtotal += nbytes;
      strfree = StrLoc(s) + tally;
      return s;
      }
end


"remove(s) - remove the file named s."

function{0,1} remove(s, path)

   abstract {
      return null
      }

#if HAVE_LIBSSH
   /*
    * remove(session, path): unlink a remote file over SFTP.  The
    * leading-optional-file-argument idiom (like write(f, ...)); with a
    * plain string first argument this is the ordinary local remove.
    */
   if is:file(s) then {
      body {
         tended char *rpath;
         if (!(BlkD(s,File)->status & Fs_SSH) || BlkD(s,File)->fd.sshf == NULL)
            runerr(103, s);
         if (!cnv:C_string(path, rpath))
            runerr(103, path);
         if (ssh_sftp_unlink(BlkD(s,File)->fd.sshf, rpath) != 0)
            fail;                       /* &errortext already set */
         return nulldesc;
         }
      }
#endif                                  /* HAVE_LIBSSH */

   /*
    * Make a C-style string out of s
    */
   if !cnv:C_string(s) then
      runerr(103,s)

   inline {
#if !ConcurrentCOMPILER
      CURTSTATE();
#endif                                     /* ConcurrentCOMPILER */
      if (remove(s) != 0) {
#ifdef PosixFns
         IntVal(amperErrno) = 0;
#if NT && !defined(MSWIN64)
#define rmdir _rmdir
#endif                                  /* NT */
         if (rmdir(s) == 0) return nulldesc;
#endif                                  /* PosixFns */
         set_syserrortext(errno);
         fail;
         }
      return nulldesc;
      }
end


"rename(s1,s2) - rename the file named s1 to have the name s2."

function{0,1} rename(s1,s2,s3)

   abstract {
      return null
      }

#if HAVE_LIBSSH
   /*
    * rename(session, from, to): rename a remote file over SFTP,
    * via the same leading-optional-session-argument idiom as remove().
    */
   if is:file(s1) then {
      body {
         tended char *rfrom, *rto;
         if (!(BlkD(s1,File)->status & Fs_SSH) || BlkD(s1,File)->fd.sshf == NULL)
            runerr(103, s1);
         if (!cnv:C_string(s2, rfrom))
            runerr(103, s2);
         if (!cnv:C_string(s3, rto))
            runerr(103, s3);
         if (ssh_sftp_rename(BlkD(s1,File)->fd.sshf, rfrom, rto) != 0)
            fail;                       /* &errortext already set */
         return nulldesc;
         }
      }
#endif                                  /* HAVE_LIBSSH */

   /*
    * Make C-style strings out of s1 and s2
    */
   if !cnv:C_string(s1) then
      runerr(103,s1)
   if !cnv:C_string(s2) then
      runerr(103,s2)

   body {
      if (rename(s1,s2) == 0) return nulldesc;
#if NT
      /* try again. Windows is difficult. */
      remove(s2);
      if (rename(s1,s2) == 0) return nulldesc;
#endif                                  /* NT */
      set_syserrortext(errno);
      fail;
      }
end

#ifdef ExecImages

"save(s) - save the run-time system in file s"

function{0,1} save(s)

   if !cnv:C_string(s) then
      runerr(103,s)

   abstract {
      return integer
      }

   body {
      char sbuf[MaxCvtLen];
      int f, fsz;

      dumped = 1;

      /*
       * Open the file for the executable image.
       */
      if ((f = creat(s, 0777)) == -1) {
         set_errortext(1051);
         fail;
         }
      fsz = wrtexec(f);
      /*
       * It happens that most wrtexecs don't check the system call return
       *  codes and thus they'll never return -1.  Nonetheless...
       */
      if (fsz == -1) {
         set_errortext(214);
         fail;
         }
      /*
       * Return the size of the data space.
       */
      return C_integer fsz;
      }
end
#endif                                  /* ExecImages */


"seek(f,i) - seek to offset i in file f."
" [[ What about seek error ? ]] "

function{0,1} seek(f,o)

   /*
    * f must be a file
    */
   if !is:file(f) then
      runerr(105,f)

   /*
    * o must be an integer and defaults to 1.
    */
   if !def:C_integer(o,1L) then
      runerr(0)

   abstract {
      return file
      }

   body {
      FILE *fd;
#ifdef Graphics
      CURTSTATE();
#endif                                  /* Graphics */

      fd = BlkD(f,File)->fd.fp;
      if (BlkLoc(f)->File.status == 0) {
         set_errortext(214);
         fail;
         }

#ifdef ReadDirectory
      if (BlkLoc(f)->File.status & Fs_Directory) {
         set_errortext(174);
         fail;
         }
#endif                                  /* ReadDirectory */

#ifdef Graphics
      pollctr >>= 1;
      pollctr++;
      if (BlkD(f,File)->status & Fs_Window) {
         set_errortext(174);
         fail;
         }
#endif                                  /* Graphics */


#if HAVE_LIBZ
      if (BlkD(f,File)->status & Fs_Compress) {
         if (o<0) {
            set_errortext(214);
            }
         if (gzseek((gzFile)fd, o - 1, SEEK_SET) == -1) {
            if (gzeof((gzFile)fd)) fail;
            set_gzerrortext((gzFile) fd);
            fail;
            }
         else
            return f;
         }
#endif                                 /* HAVE_LIBZ */

#if HAVE_LIBSSH
      /*
       * An SFTP file seeks on the server's file; o <= 0 counts from its
       * end, as for a local file.
       */
      if (BlkD(f,File)->status & Fs_SSH) {
         struct SSHfile *sf;
         uword spos;
         int err = 0;
#ifdef Concurrent
         MUTEX_LOCKID_CONTROLLED(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
         sf = BlkD(f,File)->fd.sshf;
         if (sf == NULL || sf->sfile == NULL || sf->closed)
            err = 174;
         else {
            if (o > 0)
               spos = (uword)(o - 1);
            else {
               sftp_attributes at;
               DEC_NARTHREADS;
               at = sftp_fstat(sf->sfile);
               INC_NARTHREADS_CONTROLLED;
               if (at == NULL)
                  err = 1335;
               else {
                  if ((at->flags & SSH_FILEXFER_ATTR_SIZE) == 0 ||
                      (uword)(-o) > (uword)at->size)
                     err = -1;          /* before the start: just fail */
                  else
                     spos = (uword)at->size - (uword)(-o);
                  sftp_attributes_free(at);
                  }
               }
            if (err == 0) {
               if (ssh_sftp_seek(sf, spos) < 0)
                  err = 1335;
               else
                  sf->nl_pending = 0;
               }
            }
         if (err == 174)
            set_errortext(174);
         else if (err > 0)
            set_ssh_errortext(sf->sess, err);
#ifdef Concurrent
         MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
         if (err != 0)
            fail;
         return f;
         }
#endif                                  /* HAVE_LIBSSH */

#if HAVE_LIBSSL
      /*
       * A random engine moves its stream o bytes forward, or -o back.
       */
      if ((BlkD(f,File)->status & Fs_Crypto) && BlkD(f,File)->fd.cf != NULL &&
          BlkD(f,File)->fd.cf->op == CRYPTO_OP_RAND) {
         int rc;
         if ((rc = crypto_rand_skip(BlkD(f,File)->fd.cf, o)) != 0) {
            set_errortext(rc);
            fail;
            }
         return f;
         }
#endif                                  /* HAVE_LIBSSL */

      /*
       * Only a C FILE can be given to fseek().
       */
      if (!file_is_stdio(BlkD(f,File))) {
         set_errortext(174);
         fail;
         }

      if (o > 0) {
/* fseek returns a non-zero value on error for CSET2, not -1 */
#if CSET2
         if (fseek(fd, o - 1, SEEK_SET)) {
#else
         if (fseek(fd, o - 1, SEEK_SET) == -1) {
#endif                                  /* CSET2 */
            set_syserrortext(errno);
            fail;
         }

         }

      else {

#if CSET2
/* unreliable seeking from the end in CSet/2 on a text stream, so
   we will fixup seek-from-end to seek-from-beginning */
        long size;
        long save_pos;

        /* save the position in case we have to reset it */
        save_pos = ftell(fd);
        /* seek to the end and get the file size */
        fseek(fd, 0, SEEK_END);
        size = ftell(fd);
        /* try to accomplish the fixed-up seek */
        if (fseek(fd, size + o, SEEK_SET)) {
           set_syserrortext(errno);
           fseek(fd, save_pos, SEEK_SET);/* huh? */
           fail;
           }  /* End of if - seek failed, reset position */
#else
         if (fseek(fd, o, SEEK_END) == -1) {
            set_syserrortext(errno);
            fail;
            }
#endif                                  /* CSET2 */

         }
      BlkLoc(f)->File.status &= ~(Fs_Reading | Fs_Writing);
      return f;
      }
end

#ifdef PosixFns

"system() - create a new process, optionally mapping its stdin/stdout/stderr,"
" or open an address."

function{0,1} system(argv, d_stdin, d_stdout, d_stderr, mode)
   if !is:file(d_stdin) then
      if !is:string(d_stdin) then
         if !is:null(d_stdin) then
            runerr(105, d_stdin)
   if !is:file(d_stdout) then
      if !is:string(d_stdout) then
         if !is:null(d_stdout) then
            runerr(105, d_stdout)
   if !is:file(d_stderr) then
      if !is:string(d_stderr) then
         if !is:null(d_stderr) then
            runerr(105, d_stderr)
   if !is:list(argv) then
      if !is:string(argv) then
         runerr(110, argv)
   if !is:string(mode) then
      if !is:integer(mode) then
         if !is:file(mode) then
            if !is:null(mode) then
               runerr(170, mode)
   abstract {
      return null ++ integer
      }
   body {
#if !NT
      int pid;
#endif
      int i, j, n, is_argv_str=0, address=0;
      C_integer i_mode=0;
      tended union block *ep;

      /*
       * We are subverting the RTT type system here w.r.t. garbage
       * collection but we're going to be doing an exec() so ...
       */
      tended char *p;
      tended char *cmdline;
      char **margv=NULL;
#if !NT
      char *shcmd = NULL;
#endif
      IntVal(amperErrno) = 0;
#ifdef SDLGraphics
      wflushall();                      /* show windows before the wait */
#endif                                  /* SDLGraphics */

      /* Decode the mode */
      if (is:integer(mode)) {
         if (!cnv:C_integer(mode, i_mode)) runerr(101, mode);
         }
      else if (is:string(mode)) {
         tended char *s_mode;
         if (!cnv:C_string(mode, s_mode)) runerr(103, mode);
         i_mode = (strcmp(s_mode, "nowait") == 0);
         }

      if (is:list(argv)) {
         margv = (char **)malloc((BlkD(argv,List)->size+3) * sizeof(char *));
         if (margv == NULL) runerr(305);
         n = 0;
         /* Traverse the list */
         for (ep = BlkD(argv,List)->listhead; BlkType(ep) == T_Lelem;
              ep = Blk(ep,Lelem)->listnext) {
            for (i = 0; i < Blk(ep,Lelem)->nused; i++) {
               dptr f;
               j = Blk(ep,Lelem)->first + i;
               if (j >= Blk(ep,Lelem)->nslots)
                  j -= Blk(ep,Lelem)->nslots;
               f = &Blk(ep,Lelem)->lslots[j];

               /* copied: the next conversion may collect garbage */
               if (!cnv:C_string((*f), p)) {
                  margv[n] = NULL;
                  free_margv(margv);
                  runerr(103, *f);
                  }
#if NT
               if ((n == 0) && is_internal(p)) {
                  margv[n++] = strdup("cmd"); /* on Win9x this should be command */
                  margv[n++] = strdup("/C");
                  }
#endif
               if ((margv[n++] = strdup(p)) == NULL) {
                  free_margv(margv);
                  runerr(305);
                  }

               }
            }
         margv[n] = 0;
         }
      else if (is:string(argv)) {
         is_argv_str = 1;
         cnv:C_string(argv, cmdline);
         address = is_address(cmdline);
#if !NT
         if (address)
            margv = address_argv(cmdline);
         else
            shcmd = sh_command(cmdline);
         if (margv == NULL && shcmd == NULL) runerr(305);
#endif
         }

      /*
       * File redirection to/from (string) named files.
       * Open in the parent, fork/exec, close (in the parent).
       */
      if (is:string(d_stdin)) {
         tended char *s_stdin;
         cnv:C_string(d_stdin, s_stdin);
         d_stdin.dword = D_Integer;
         d_stdin.vword.integr = open(s_stdin, O_RDONLY);
         }
      if (is:string(d_stdout) && is:string(d_stderr) &&
          (StrLen(d_stdout) == StrLen(d_stderr)) &&
          !strncmp(StrLoc(d_stdout), StrLoc(d_stderr), StrLen(d_stdout))) {
         /* special case: stderr/stdout to same file */
         tended char *s_stdouterr;
         cnv:C_string(d_stdout, s_stdouterr);
         d_stdout.dword = d_stderr.dword = D_Integer;
         d_stdout.vword.integr =
#if UNIX
            open(s_stdouterr, O_WRONLY|O_CREAT|O_TRUNC, S_IRUSR|S_IWUSR);
#endif
#if NT
            _open(s_stdouterr, O_WRONLY|O_CREAT|O_TRUNC, _S_IWRITE|_S_IREAD);
#endif

         d_stderr.vword.integr = d_stdout.vword.integr;
         }
      else {
      if (is:string(d_stdout)) {
         tended char *s_stdout;
         cnv:C_string(d_stdout, s_stdout);
         d_stdout.dword = D_Integer;
         d_stdout.vword.integr =
#if UNIX
            open(s_stdout, O_WRONLY|O_CREAT|O_TRUNC, S_IRUSR|S_IWUSR);
#endif
#if NT
            _open(s_stdout, O_WRONLY|O_CREAT|O_TRUNC, _S_IWRITE|_S_IREAD);
#endif
         }
      if (is:string(d_stderr)) {
         tended char *s_stderr;
         cnv:C_string(d_stderr, s_stderr);
         d_stderr.dword = D_Integer;
         d_stderr.vword.integr =
#if UNIX
            open(s_stderr, O_WRONLY|O_CREAT|O_TRUNC, S_IRUSR|S_IWUSR);
#endif
#if NT
            _open(s_stderr, O_WRONLY|O_CREAT|O_TRUNC, _S_IWRITE|_S_IREAD);
#endif
         }
      }

#if !NT
      /*
       * We don't use system(3) any more since the program is allowed to
       * re-map the files even for foreground execution
       */
#ifdef HAVE_WORKING_VFORK
      switch (pid = address ? fork() : vfork()) {
#else                                   /* HAVE_WORKING_VFORK */
      switch (pid = fork()) {
#endif                                  /* HAVE_WORKING_VFORK */
      case 0:

         dup_fds(&d_stdin, &d_stdout, &d_stderr);

         if (address)
            run_opener(margv, !i_mode);         /* ends this process */
         if (is_argv_str) {
            execl("/bin/sh", "sh", "-c", shcmd, (char *)0);
            }
         else {
            execvp(margv[0], margv);
            }

          /*
           * Exec failed (shell or target).  Do not call runerr(500) in this child:
           * after vfork() it shares the parent's address space until exec, and running
           * the Icon error path corrupts memory (often run-time error 302).  Do not
           * free(margv) here either — that would free the parent's allocation.
           * Exit 127 matches common shell convention for "command not found".
           */
          _exit(127);
      case -1:
         i = errno;
         free_margv(margv);
         free(shcmd);
         if (is:integer(d_stdin) &&IntVal(d_stdin)>-1) close(IntVal(d_stdin));
         if (is:integer(d_stdout)&&IntVal(d_stdout)>-1) close(IntVal(d_stdout));
         if (is:integer(d_stderr) && (IntVal(d_stderr)>-1) &&
             ((!is:integer(d_stdout))||(IntVal(d_stdout)!=IntVal(d_stderr))))
            close(IntVal(d_stderr));
         set_syserrortext(i);
         fail;
         break;
      default:

#if UNIX && defined(HAVE_WORKING_VFORK)
        if (!address && !is:null(d_stdin) && is:file(d_stdin)){
           if (BlkD(d_stdin,File)->status & Fs_BPipe)
              push_filepid(pid, BlkD(d_stdin,File)->fd.fp, Fs_BPipe);
           }

        if (!address && !is:null(d_stdout) && is:file(d_stdout)){
           if (BlkD(d_stdout,File)->status & Fs_BPipe)
              push_filepid(pid, BlkD(d_stdout,File)->fd.fp, Fs_BPipe);
           }
#endif                          /* UNIX && defined(HAVE_WORKING_VFORK) */

         free_margv(margv);
         free(shcmd);
         if (is:integer(d_stdin) &&IntVal(d_stdin)>-1) close(IntVal(d_stdin));
         if (is:integer(d_stdout)&&IntVal(d_stdout)>-1) close(IntVal(d_stdout));
         if (is:integer(d_stderr) && (IntVal(d_stderr)>-1) &&
             ((!is:integer(d_stdout))||(IntVal(d_stdout)!=IntVal(d_stderr))))
            close(IntVal(d_stderr));
         if (!i_mode || address) {
            int status;
            /* counted out: other threads may collect garbage meanwhile */
            DEC_NARTHREADS;
            while ((j = waitpid(pid, &status, 0)) == -1 && errno == EINTR)
               ;
            i = errno;
            INC_NARTHREADS_CONTROLLED;
            if (j == -1) {              /* its status went elsewhere */
               set_syserrortext(i);
               fail;
               }
            if (WIFEXITED(status))
               return C_integer WEXITSTATUS(status);
            else
               return C_integer status;

            }
         else {
            return C_integer pid;
            }
      }
#else                                   /* NT */
      /* not _flushall(), which discards buffered input */
      fflush(NULL);
      if (address || !is_argv_str || !is:null(d_stdin) || !is:null(d_stdout) ||
          !is:null(d_stderr)) {
         int rv, result;
         word h[3];

         if (address) {
            /* the system opens it, and not a process with these files */
            char *s = strdup(cmdline);
            rv = 0;
            result = 1;
            DEC_NARTHREADS;
            if (s != NULL)
               result = unicon_win32_open(s, !i_mode);
            INC_NARTHREADS_CONTROLLED;
            free(s);
            }
         else {
            h[0] = win_std_handle(&d_stdin);
            h[1] = win_std_handle(&d_stdout);
            h[2] = win_std_handle(&d_stderr);
            rv = unicon_win32_spawn(margv, is_argv_str ? cmdline : NULL, h,
                                    !i_mode, &result);
            }
         i = errno;
         free_margv(margv);
         if (is:integer(d_stdin) && IntVal(d_stdin) > -1)
            close(IntVal(d_stdin));
         if (is:integer(d_stdout) && IntVal(d_stdout) > -1)
            close(IntVal(d_stdout));
         if (is:integer(d_stderr) && IntVal(d_stderr) > -1 &&
             (!is:integer(d_stdout) || IntVal(d_stdout) != IntVal(d_stderr)))
            close(IntVal(d_stderr));
         if (rv == -1) {
            if (i_mode) {
               set_syserrortext(i);
               fail;
               }
            /* the status UNIX has when the exec fails */
            result = 127;
            }
         return C_integer result;
         }
      if (i_mode) {
         int argc;
         char **garbage;
         C_integer h;
         argc = CmdParamToArgv(cmdline, &garbage, 0);
         if (is_internal(garbage[0])) {
            int jj;
            argc += 2;
            garbage = realloc(garbage, (sizeof (char *)) * (argc+1));
            garbage[argc] = NULL;
            for(jj = argc-1; jj >= 2; jj--)
               garbage[jj] = garbage[jj-2];
            garbage[0] = "cmd";
            garbage[1] = "/C";
            }
         h = (C_integer)_spawnvp(_P_NOWAITO, garbage[0], (const char* const*) garbage);
         free(garbage);
         if (h == -1) {
            set_syserrortext(errno);
            fail;
            }
         /* h is a handle: return the process id, as for a list */
         i = (int)GetProcessId((HANDLE)h);
         CloseHandle((HANDLE)h);
         return C_integer i;
         }
      else {
         /* Sigh... old "system". Collect all args into a string. */
         int argc;
         char **garbage, *g2;
         extern char *ArgvToCmdline(char **);
         argc = CmdParamToArgv(cmdline, &garbage, 0);
         if (is_internal(garbage[0])) {
            int jj;
            argc += 2;
            garbage = realloc(garbage, (sizeof (char *)) * (argc+1));
            garbage[argc] = NULL;
            for(jj = argc-1; jj >= 2; jj--)
               garbage[jj] = garbage[jj-2];
            garbage[0] = "cmd";
            garbage[1] = "/C";
            }
         g2 = ArgvToCmdline(garbage);

#if defined(MSWindows) || defined(SDLWindows)
         i = (C_integer)mswinsystem(g2);
#else                                   /* MSWindows || SDLWindows */
         i = (C_integer)system(g2);
#endif                                  /* MSWindows */
         free(garbage);
         free(g2);
         return C_integer i;
         }
#endif                                  /* NT */

      /*NOTREACHED*/
      return nulldesc;
   }
end
#else

"system(s) - execute string s as a system command."

function{1} system(s, o)
   /*
    * Make a C-style string out of s
    */
   if !cnv:C_string(s) then
      runerr(103,s)
   /*
    * o must be an integer and defaults to 1.
    */
   if !def:C_integer(o,1L) then
      runerr(0)

   abstract {
      return integer
      }

   inline {
      /*
       * Pass the C string to the system() function and return
       * the exit code of the command as the result of system().
       * Note, the expression on a "return" may not have side effects,
       * so the exit code must be returned via a variable.
       */
      C_integer i, j;
      char *cmdname;
      char *args[256];
#ifdef SDLGraphics
      wflushall();                      /* show windows before the wait */
#endif                                  /* SDLGraphics */

#ifdef Graphics
      pollctr >>= 1;
      pollctr++;
#endif                                  /* Graphics */

#if NT
      if (o == 0)   { /* nowait, or 0, for second argument */
         cmdname = strtok(s, " ");
         for(j = 0; j<256; j++)
            if ((args[j] = strtok(NULL, " ")) == NULL)
               break;
         args[j] = NULL;
         _flushall();
         i = (C_integer)_spawnvp(_P_NOWAITO, cmdname, args);
      }
      else
         i = mswinsystem(s);
#else                                   /*NT*/
      i = (C_integer)system(s);
#endif                                  /*NT*/

      return C_integer i;
      }
end
#endif                                  /* PosixFns */


"where(f) - return current offset position in file f."

function{0,1} where(f)

   if !is:file(f) then
      runerr(105,f)

   abstract {
      return integer
      }

   body {
      FILE *fd;
      long ftell(FILE *);
      long pos;
#ifdef Graphics
      CURTSTATE();
#endif                                  /* Graphics */

      fd = BlkD(f,File)->fd.fp;

      if (BlkLoc(f)->File.status == 0) {
         set_errortext(212);
         fail;
         }

#ifdef ReadDirectory
      if ((BlkLoc(f)->File.status & Fs_Directory) != 0) {
         set_errortext(174);
         fail;
         }
#endif                                  /* ReadDirectory */

#ifdef Graphics
      pollctr >>= 1;
      pollctr++;
      if (BlkLoc(f)->File.status & Fs_Window) {
         set_errortext(214);
         fail;
         }
#endif                                  /* Graphics */

#if HAVE_LIBSSH
      if (BlkLoc(f)->File.status & Fs_SSH) {
         struct SSHfile *sf;
         C_integer pos = 0;
#ifdef Concurrent
         MUTEX_LOCKID_CONTROLLED(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
         sf = BlkD(f,File)->fd.sshf;
         /* a line read took the newline it has not delivered yet */
         if (sf != NULL && sf->sfile != NULL && !sf->closed)
            pos = (C_integer)ssh_sftp_tell(sf) + 1 - sf->nl_pending;
#ifdef Concurrent
         MUTEX_UNLOCKID(BlkD(f,File)->mutexid);
#endif                                  /* Concurrent */
         if (pos == 0) {
            set_errortext(174);
            fail;
            }
         return C_integer pos;
         }
#endif                                  /* HAVE_LIBSSH */

      /*
       * Only a C FILE has a position ftell() can report.
       */
      if (!file_is_stdio(BlkD(f,File))) {
         set_errortext(174);
         fail;
         }

      pos = ftell(fd) + 1;
      if (pos == 0) {
         set_syserrortext(errno);
         fail;  /* may only be effective on ANSI systems */
      }

      return C_integer pos;
      }
end

/*
 * stop(), write(), and writes() differ in whether they stop the program
 *  and whether they output newlines. The macro GenWrite is used to
 *  produce all three functions.
 */
#define False 0
#define True 1

#begdef DefaultFile(error_out)
   inline {
#if error_out
#ifdef Concurrent
         fblk = &k_errout;
         MUTEX_LOCKID_CONTROLLED(fblk->mutexid);
#endif                                  /* Concurrent */

      if ((k_errout.status & Fs_Write) == 0){
         MUTEX_UNLOCKID(fblk->mutexid);
         runerr(213);
         }
      else {
#ifndef ConsoleWindow
         f.fp = k_errout.fd.fp;
#else                                   /* ConsoleWindow */
         f.fp=(ConsoleFlags & StdErrRedirect) ? k_errout.fd.fp : OpenConsole();
#endif                                  /* ConsoleWindow */
         }
#else                                   /* error_out */
#ifdef Concurrent
         fblk = &k_output;
         MUTEX_LOCKID_CONTROLLED(fblk->mutexid);
#endif                                  /* Concurrent */
      if ((k_output.status & Fs_Write) == 0){
         MUTEX_UNLOCKID(fblk->mutexid);
         runerr(213);
         }
      else {
#ifndef ConsoleWindow
         f.fp = k_output.fd.fp;
#else                                   /* ConsoleWindow */
         f.fp=(ConsoleFlags & StdOutRedirect) ? k_output.fd.fp : OpenConsole();
#endif                                  /* ConsoleWindow */
         }
#endif                                  /* error_out */
      }
#enddef                                 /* DefaultFile */

/*
 * A pipe is flushed with the thread counted out, see file_flush().
 */
#ifdef PosixFns
#define FlushFile(fp, status) file_flush(fp, status)
#else                                   /* PosixFns */
#define FlushFile(fp, status) fflush(fp)
#endif                                  /* PosixFns */

#begdef Finish(retvalue, nl, terminate)
#if nl
   /*
    * Append a newline to the file.
    */
#if HAVE_LIBSSL
   if (!(status & Fs_Crypto)) {
#endif                                  /* HAVE_LIBSSL */
#ifdef Graphics
   pollctr >>= 1;
   pollctr++;
   if (status & Fs_Window)
      wputc('\n', f.wb);
   else
#endif                                  /* Graphics */

#ifdef PseudoPty
                     if (status & Fs_Pty) {
                        if (pt_write(f.pt, "\n", 1) < 0) {
                           MUTEX_UNLOCKID(fblk->mutexid);
#if terminate
                           syserr("pty write failed in stop()");
#else
                           fail;        /* &errortext already set */
#endif
                           }
                        }
                     else
#endif                                  /* PseudoPty */

#if HAVE_LIBZ
   if (status & Fs_Compress) {
      if (gzputc((gzFile)(f.fp),'\n')==-1)
          runerr(214);
      }
   else
#endif                                  /* HAVE_LIBZ */

#ifdef Messaging
      if (status & Fs_Messaging) {
         struct MFile *mf = f.mf;
         if (!MFIN(mf, WRITING)){
            MUTEX_UNLOCKID(fblk->mutexid);
            runerr(213);
            }
         if (Mwrite(mf, "\n", 1) < 0) {
         MUTEX_UNLOCKID(fblk->mutexid);
#if terminate
            syserr("tp_write failed in stop()");
#else
            /* tp_write has failed in write() or writes() */
            set_errortext(214);
            fail;
#endif
            }
         if (Merror != 0) {
            MUTEX_UNLOCKID(fblk->mutexid);
            runerr(Merror);
            }
         }
      else
#endif                                  /* Messaging */
#ifdef PosixFns
#if HAVE_LIBSSH
      if (status & Fs_SSH) {
         if (ssh_file_write(f.sshf, "\n", 1) < 0) {
            MUTEX_UNLOCKID(fblk->mutexid);
#if terminate
            syserr("ssh write failed in stop()");
#else
            fail;                    /* &errortext already set */
#endif
          }
         }
      else
#endif                                  /* HAVE_LIBSSH */
      if (status & Fs_Socket) {
#if HAVE_LIBSSL
         if (status & Fs_Encrypt) {
            int rc = ssl_write(f.ssl, "\n", 1);
            if (rc <= 0) {
               MUTEX_UNLOCKID(fblk->mutexid);
#if terminate
               syserr("ossl_write failed in stop()");
#else
               set_ssl_connection_errortext(f.ssl, rc);
               fail;
#endif
               }
            }
         else
#endif                                  /* HAVE_LIBSSL */
         if (sock_write(f.fd, "\n", 1) < 0){
            MUTEX_UNLOCKID(fblk->mutexid);
#if terminate
            syserr("sock_write failed in stop()");
#else
            set_syserrortext(errno);
            fail;
#endif
          }
         }
      else
      if (status & Fs_Pipe)
         pipe_write(f.fp, "\n", 1);     /* ferror() tells of an error */
      else
#endif                                  /* PosixFns */
         putc('\n', f.fp);

#if HAVE_LIBSSL
      } /* !(status & Fs_Crypto) */
#endif                                  /* HAVE_LIBSSL */
#endif                                  /* nl */

   /*
    * Flush the file.
    */
#ifdef Messaging
   if (!(status & Fs_Messaging)) {
#endif                                  /* Messaging */
#ifdef Graphics
   if (!(status & Fs_Window)) {
#endif                                  /* Graphics */
#ifdef PseudoPty
   if (!(status & Fs_Pty)) {
#endif

#ifdef PosixFns
      if (!(status & (Fs_Socket
#if HAVE_LIBSSH
                      | Fs_SSH
#endif
#if HAVE_LIBSSL
                      | Fs_Crypto
#endif
         ))) {
#endif                                  /* PosixFns */

#if HAVE_LIBZ
      if (status & (Fs_Compress
                    )) {

       /*if (ferror(f)){
            MUTEX_UNLOCKID(fblk->mutexid);
            runerr(214);
            }
         gzflush(f, Z_SYNC_FLUSH);  */
         }
      else{
         if (ferror(f.fp)){
            MUTEX_UNLOCKID(fblk->mutexid);
            runerr(214);
            }
         FlushFile(f.fp, status);
      }
#else                                   /* HAVE_LIBZ */
         if (ferror(f.fp)){
            MUTEX_UNLOCKID(fblk->mutexid);
            runerr(214);
            }
         FlushFile(f.fp, status);

#endif                                  /* HAVE_LIBZ */

#ifdef PosixFns
      }
#endif                                  /* PosixFns */

#ifdef Graphics
      }
#endif                                  /* Graphics */
#ifdef PseudoPty
   }
#endif                                  /* PseudoPty */
#ifdef Messaging
   }
#endif                                  /* Messaging */
            MUTEX_UNLOCKID(fblk->mutexid);
#if terminate
            c_exit(EXIT_FAILURE);
#if !COMPILER
            return retvalue;            /* avoid spurious warning message */
#endif                                  /* except on the COMPILER... */
#else                                   /* terminate */
            return retvalue;
#endif                                  /* terminate */
#enddef                                 /* Finish */

#begdef GenWrite(name, nl, terminate)

#name "(a,b,...) - write arguments"
#if !nl
   " without newline terminator"
#endif                                  /* nl */
#if terminate
   " (starting on error output) and stop"
#endif                                  /* terminate */
"."

#if terminate
function {} name(x[nargs])
#else                                   /* terminate */
function {1} name(x[nargs])
#endif                                  /* terminate */

   declare {
      union f f;
#ifdef Concurrent
      tended struct b_file *fblk = NULL;
#endif                                  /* terminate */
      word status =
#if terminate
#ifndef ConsoleWindow
        k_errout.status;
#else                                   /* ConsoleWindow */
        (ConsoleFlags & StdErrRedirect) ? k_errout.status : Fs_Read | Fs_Write | Fs_Window;
#endif                                  /* ConsoleWindow */
#else                                   /* terminate */
#ifndef ConsoleWindow
        k_output.status;
#else                                   /* ConsoleWindow */
        (ConsoleFlags & StdOutRedirect) ? k_output.status : Fs_Read | Fs_Write | Fs_Window;
#endif                                  /* ConsoleWindow */
#endif                                  /* terminate */

      }

#if terminate
   abstract {
      return empty_type
      }
#endif                                  /* terminate */

   len_case nargs of {
      0: {
#if !terminate
         abstract {
            return null
            }
#endif                                  /* terminate */
         DefaultFile(terminate)
         body {
#if ConcurrentCOMPILER
            CURTSTATE();
#endif                                  /* ConcurrentCOMPILER */
            Finish(nulldesc, nl, terminate)
            }
         }

      default: {
#if !terminate
         abstract {
            return type(x)
            }
#endif                                  /* terminate */
         /*
          * See if we need to start with the default file.
          */
         if !is:file(x[0]) then
            DefaultFile(terminate)

         body {
            tended struct descrip t;
            register word n;

            /*
             * Loop through the arguments.
             */
            for (n = 0; n < nargs; n++) {
               if (is:file(x[n])) {     /* Current argument is a file */

#if nl
                  /*
                   * If this is not the first argument, output a newline to the
                   * current file and flush it.
                   */
                  if (n > 0) {

                     /*
                      * Append a newline to the file and flush it.
                      */
#ifdef Graphics
                     pollctr >>= 1;
                     pollctr++;
                     if (status & Fs_Window) {
                        wputc('\n', f.wb);
                        wflush(f.wb);
                        }
                     else {
#endif                                  /* Graphics */

#ifdef PseudoPty
                     if (status & Fs_Pty) {
                        if (pt_write(f.pt, "\n", 1) < 0) {
#ifdef Concurrent
                           if (fblk)
                           MUTEX_UNLOCKID(fblk->mutexid);
#endif                                  /* Concurrent */
#if terminate
                           syserr("pty write failed in stop()");
#else
                           fail;        /* &errortext already set */
#endif
                           }
                        }
                     else
#endif                                  /* PseudoPty */

#if HAVE_LIBZ
                     if (status & Fs_Compress) {
                        if (gzputc((gzFile)f.fp,'\n')==-1){
#ifdef Concurrent
                           if (fblk)
                           MUTEX_UNLOCKID(fblk->mutexid);
#endif                                  /* Concurrent */
                           runerr(214);
                           }
/*                      gzflush((gzFile)f.fp,4); */
                          }
                     else {
                          }
#endif                                  /* HAVE_LIBZ */


#ifdef Messaging
                        if (status & Fs_Messaging) {
                           struct MFile *mf = f.mf;
                           if (!MFIN(mf, WRITING)) {
#ifdef Concurrent
                              if (fblk)
                              MUTEX_UNLOCKID(fblk->mutexid);
#endif                                  /* Concurrent */
                              runerr(213);
                              }
                           if (Mwrite(mf, "\n", 1) < 0) {
#ifdef Concurrent
                              if (fblk)
                              MUTEX_UNLOCKID(fblk->mutexid);
#endif                                  /* Concurrent */
#if terminate
                              syserr("tp_write failed in stop()");
#else
                              set_errortext(214);
                              fail;
#endif
                              }
                           if (Merror != 0) {
#ifdef Concurrent
                              if (fblk)
                              MUTEX_UNLOCKID(fblk->mutexid);
#endif                                  /* Concurrent */
                              runerr(Merror, x[n]);
                              }
                           }
                        else
#endif                                  /* Messaging */
#ifdef PosixFns
#if HAVE_LIBSSL
                        if (status & Fs_Crypto)
                           ; /* no newline between crypto writes */
                        else
#endif                                  /* HAVE_LIBSSL */
#if HAVE_LIBSSH
                        if (status & Fs_SSH) {
                           if (ssh_file_write(f.sshf, "\n", 1) < 0){
#ifdef Concurrent
                              if (fblk)
                              MUTEX_UNLOCKID(fblk->mutexid);
#endif                                  /* Concurrent */
#if terminate
                              syserr("ssh write failed in stop()");
#else
                              fail;
#endif
                             }
                        }
                        else
#endif                                  /* HAVE_LIBSSH */
                        if (status & Fs_Socket) {
#if HAVE_LIBSSL
                           int rc;
                           if ((status & Fs_Encrypt) &&
                               (rc = ssl_write(f.ssl, "\n", 1)) <= 0) {
#ifdef Concurrent
                              if (fblk)
                              MUTEX_UNLOCKID(fblk->mutexid);
#endif                                  /* Concurrent */
#if terminate
                              syserr("ossl_write failed in stop()");
#else
                              set_ssl_connection_errortext(f.ssl, rc);
                              fail;
#endif
                              }
                           else if (!(status & Fs_Encrypt) &&
                                    sock_write(f.fd, "\n", 1) < 0){
#else                                   /* HAVE_LIBSSL */
                           if (sock_write(f.fd, "\n", 1) < 0){
#endif                                  /* HAVE_LIBSSL */
#ifdef Concurrent
                              if (fblk)
                              MUTEX_UNLOCKID(fblk->mutexid);
#endif                                  /* Concurrent */
#if terminate
                              syserr("sock_write failed in stop()");
#else
                              set_syserrortext(errno);
                              fail;
#endif
                             }
                        }
                        else {
                        if (status & Fs_Pipe)
                           pipe_write(f.fp, "\n", 1);
                        else
#endif                                  /* PosixFns */
                        putc('\n', f.fp);
                        if (ferror(f.fp)){
#ifdef Concurrent
                           if (fblk)
                           MUTEX_UNLOCKID(fblk->mutexid);
#endif                                  /* Concurrent */
                           runerr(214);
                           }
                        FlushFile(f.fp, status);
#ifdef PosixFns
                        }
#endif                                  /* PosixFns */
#ifdef Graphics
                        }
#endif                                  /* Graphics */
#ifdef Concurrent
                     if (fblk)
                        MUTEX_UNLOCKID(fblk->mutexid);
                     fblk = NULL;
#endif                                  /* Concurrent */
                     }
#else                                   /* nl */
#ifdef Concurrent
                  /* writes(): release the file being switched away from */
                  if (fblk)
                     MUTEX_UNLOCKID(fblk->mutexid);
                  fblk = NULL;
#endif                                  /* Concurrent */
#endif                                  /* nl */

                  /*
                   * Switch the current file to the file named by the current
                   * argument providing it is a file.
                   */
                  status = BlkD(x[n],File)->status;
                  if ((status & Fs_Write) == 0){
#ifdef Concurrent
                     if (fblk)
                     MUTEX_UNLOCKID(fblk->mutexid);
#endif                                  /* Concurrent */
                     runerr(213, x[n]);
                     }
                  /* a keyed or tabular file has no stream to write to */
                  if (status & Fs_NoStream) {
#ifdef Concurrent
                     if (fblk)
                     MUTEX_UNLOCKID(fblk->mutexid);
#endif                                  /* Concurrent */
                     runerr(174, x[n]);
                     }
                  f.fp = BlkLoc(x[n])->File.fd.fp;
#ifdef Concurrent
                  fblk = BlkD(x[n], File);
                  MUTEX_LOCKID_CONTROLLED(fblk->mutexid);
#endif                                  /* Concurrent */

#ifdef ConsoleWindow
                  if ((f.fp == stdout && !(ConsoleFlags & StdOutRedirect)) ||
                      (f.fp == stderr && !(ConsoleFlags & StdErrRedirect))) {
                     f.fp = OpenConsole();
                     status = Fs_Read | Fs_Write | Fs_Window;
                     }
#endif                                  /* ConsoleWindow */
                  }
               else {
                  /*
                   * Convert the argument to a string, defaulting to a empty
                   *  string.
                   */
                  if (!def:tmp_string(x[n],emptystr,t)){
                     MUTEX_UNLOCKID(fblk->mutexid);
                     runerr(109, x[n]);
                     }

                  /*
                   * Output the string.
                   */
#ifdef Graphics
                  if (status & Fs_Window)
                     wputstr(f.wb, StrLoc(t), StrLen(t));
                  else
#endif                                  /* Graphics */

#ifdef PseudoPty
                  if (status & Fs_Pty) {
                     if (pt_write(f.pt, StrLoc(t), StrLen(t)) < 0) {
                        MUTEX_UNLOCKID(fblk->mutexid);
#if terminate
                        syserr("pty write failed in stop()");
#else
                        fail;        /* &errortext already set */
#endif
                        }
                     }
                  else
#endif

#if HAVE_LIBZ
                  if (status & Fs_Compress){
                     if (StrLen(t) > 0 &&
                         gzwrite((gzFile)f.fp, StrLoc(t),
                                 (unsigned)StrLen(t)) == 0){
                        MUTEX_UNLOCKID(fblk->mutexid);
                        runerr(214);
                        }
                     }
                  else
#endif                                  /* HAVE_LIBZ */


#ifdef Messaging
                     if (status & Fs_Messaging) {
                        struct MFile *mf = f.mf;
                        Merror = 0;
                        Mwrite(mf, StrLoc(t), StrLen(t));
                        if (Merror > 1200) {
                           MUTEX_UNLOCKID(fblk->mutexid);
                           runerr(Merror);
                           }
                        }
                     else
#endif                                  /* Messaging */

#ifdef PosixFns
#if HAVE_LIBSSL
                     if (status & Fs_Crypto) {
                        int rc = crypto_write(f.cf, StrLoc(t), StrLen(t));
                        if (rc != 0) {
                           MUTEX_UNLOCKID(fblk->mutexid);
#if terminate
                           syserr("crypto write failed in stop()");
#else
                           set_errortext(rc);
                           fail;
#endif
                           }
                        }
                     else
#endif                                  /* HAVE_LIBSSL */
#if HAVE_LIBSSH
                     if (status & Fs_SSH) {
                        if (ssh_file_write(f.sshf, StrLoc(t), StrLen(t)) < 0) {
                           MUTEX_UNLOCKID(fblk->mutexid);
#if terminate
                           syserr("ssh write failed in stop()");
#else
                           fail;        /* &errortext already set */
#endif
                           }
                        }
                     else
#endif                                  /* HAVE_LIBSSH */
                     if (status & Fs_Socket) {
#if HAVE_LIBSSL
                        if(status & Fs_Encrypt) {
                          int rc = StrLen(t) == 0 ? 1 :
                             ssl_write(f.ssl, StrLoc(t), StrLen(t));
                          if (rc <= 0) {
                           MUTEX_UNLOCKID(fblk->mutexid);
#if terminate
                           syserr("ossl_write failed in stop()");
#else
                           set_ssl_connection_errortext(f.ssl, rc);
                           fail;
#endif
                           }
                        }
                        else{
#endif                                  /* HAVE_LIBSSL */
                          if (sock_write(f.fd, StrLoc(t), StrLen(t)) < 0) {
                           MUTEX_UNLOCKID(fblk->mutexid);
#if terminate
                           syserr("sock_write failed in stop()");
#else
                           set_syserrortext(errno);
                           fail;
#endif
                           }
#if HAVE_LIBSSL
                        }
#endif                                  /* HAVE_LIBSSL */
                     }
                     else if (status & Fs_Pipe) {
                        if (pipe_write(f.fp, StrLoc(t), StrLen(t)) < 0) {
                           MUTEX_UNLOCKID(fblk->mutexid);
                           runerr(214, x[n]);
                           }
                        }
                     else {
#endif                                  /* PosixFns */
                     if (putstr(f.fp, &t) == Failed)
                        {
                        MUTEX_UNLOCKID(fblk->mutexid);
                        runerr(214, x[n]);
                        }
#ifdef PosixFns
                        }
#endif
                  }
               }

            Finish(x[n-1], nl, terminate)
            }
         }
      }
end
#enddef                                 /* GenWrite */

GenWrite(stop,   True,  True)  /* stop(s, ...) - write message and stop */
GenWrite(write,  True,  False) /* write(s, ...) - write with new-line */
GenWrite(writes, False, False) /* writes(s, ...) - write with no new-line */

#ifdef KeyboardFncs

"getch() - return a character from console."

function{0,1} getch()
   abstract {
      return string;
      }
   body {
      int i;
#ifndef ConsoleWindow
      i = getch();
#else                                   /* ConsoleWindow */
      struct descrip res;
      if (wgetchne((wbp)OpenConsole(), &res) < 0) fail;
      i = *StrLoc(res);
#endif                                  /* ConsoleWindow */
      if (i<0 || i>255)
         fail;
      return string(1, (char *)&allchars[FromAscii(i) & 0xFF]);
      }
end

"getche() -- return a character from console with echo."

function{0,1} getche()
   abstract {
      return string;
      }
   body {
      int i;
#ifndef ConsoleWindow
      i = getche();
#else                                   /* ConsoleWindow */
      struct descrip res;
      if (wgetche((wbp)OpenConsole(), &res) < 0) fail;
      i = *StrLoc(res);
#endif                                  /* ConsoleWindow */
      if (i<0 || i>255)
         fail;
      return string(1, (char *)&allchars[FromAscii(i) & 0xFF]);
      }
end


"kbhit() -- Check to see if there is a keyboard character waiting to be read."

function{0,1} kbhit()
   abstract {
      return null
      }
   inline {
#ifndef ConsoleWindow
      if (kbhit())
         return nulldesc;
      else fail;
#else                                   /* ConsoleWindow */
     /* make sure we're up-to-date event wise */
     if (ConsoleBinding) {
        pollevent();
        /*
         * perhaps should look in the console's icon event list for a keypress;
         *  either a string or event > 60k; presently, succeed for all events
         */
        if (BlkD(((wbp)ConsoleBinding)->window->listp,List)->size > 0)
           return nulldesc;
        }
     fail;
#endif                                  /* ConsoleWindow */
      }
end
#endif                                  /* KeyboardFncs */

"chdir(s) - change working directory to s."
function{0,1} chdir(s)
   if !cnv:string(s) then
       if !is:null(s) then
          runerr(103, s)
   abstract {
      return string
   }
   body {
#if NT
#ifndef NTGCC
#define chdir nt_chdir
#passthru #include <direct.h>
#endif
#endif

#if PORT
   Deliberate Syntax Error
#endif                                  /* PORT */
#if MVS || VM
      runerr(121);
#endif                                  /* MVS || VM */
#if MSDOS || UNIX || VMS || NT

      char path[PATH_MAX];
      int len;

      if (is:string(s)) {
         tended char *dir;
         cnv:C_string(s, dir);

         /*
          * Preliminary tilde $HOME support. Need to extend to Windows,
          * and flesh out support for tilde-based syntax.
          */
         /*
          * Expand only if HOME is set and the result fits in path.
          */
         if (strlen(dir)>2 && dir[0] == '~' && dir[1] == '/' &&
             getenv_r("HOME", path, sizeof(path)-1) == 0) {
            path[sizeof(path)-1] = '\0';
            if (strlen(path) + strlen(dir+1) < sizeof(path)) {
               strcat(path, dir+1);
               dir = path;
               }
            }

         if (chdir(dir) != 0) {
            set_syserrortext(errno);
            fail;
            }
         }

#ifndef PATH_MAX
#define PATH_MAX 512
#endif                                  /* PATH_MAX */
      if (getcwd(path, PATH_MAX) == NULL) {
         set_syserrortext(errno);
         fail;
         }

      len = strlen(path);
      Protect(StrLoc(result) = alcstr(path, len), runerr(0));
      SetStrLen(result, len);
      return result;

#endif
   }
end

#if NT
#ifdef MSWindows
#ifdef NTGCC
/*
 * gcc has a getenv() but it doesn't work as well as GetEnvironmentVariable.
 * As of Visual Studio 12, cl wants to use a getenv from LIBCMT.lib.
 */
char *getenv(const char *s)
{
static char tmp[1537];
DWORD rv;
rv = GetEnvironmentVariable(s, tmp, 1536);
if (rv > 0) return tmp;
return NULL;
}
#endif                                  /* NTGCC */
#endif                                  /* MSWindows */

#ifndef NTGCC
#undef chdir
int nt_chdir(char *s)
{
    return chdir(s);
}
#endif
#endif                                  /* NT */

"delay(i) - delay for i milliseconds."

function{0,1} delay(n)

   if !cnv:C_integer(n) then
      runerr(101,n)
   abstract {
      return null
      }

   inline {
#ifdef SDLGraphics
      /*
       * Under X11 the server shows what was drawn and keeps windows
       * alive while the program sleeps; the SDL backend shows canvases
       * and handles window events itself, during the delay too.
       */
      if (sdl_delay(n) == Failed)
        fail;
#else                                   /* SDLGraphics */
      if (idelay(n) == Failed)
        fail;
#endif                                  /* SDLGraphics */
#ifdef Graphics
{
#if !ConcurrentCOMPILER
      CURTSTATE();
#endif                                     /* ConcurrentCOMPILER */
      pollctr >>= 1;
      pollctr++;
}
#endif                                  /* Graphics */
      return nulldesc;
      }
end

"flush(f) - flush file f."

function{1} flush(f)
   if !is:file(f) then
      runerr(105, f)
   abstract {
      return type(f)
      }

   body {
      FILE *fp = BlkD(f,File)->fd.fp;
      int status = BlkD(f,File)->status;
#ifdef Graphics
      CURTSTATE();
#endif                                  /* Graphics */
      /*
       * File types for which no flushing is possible, or is a no-op.
       */
      if (((status & (Fs_Read | Fs_Write)) == 0)        /* if already closed */
#ifdef ReadDirectory
          || (status & Fs_Directory)
#endif                                  /* ReadDirectory */
#ifdef PosixFns
          || (status & Fs_Socket)
#endif                                  /* PosixFns */
          )
         return f;

#ifdef Graphics
      pollctr >>= 1;
      pollctr++;

      if (status & Fs_Window)
#ifdef SDLGraphics
         sdl_wflush((wbp)fp);           /* wflush() may skip the present */
#else                                   /* SDLGraphics */
         wflush((wbp)fp);
#endif                                  /* SDLGraphics */
      else
#endif                                  /* Graphics */
      /*
       * Only a C FILE can be given to fflush(); for the other kinds of
       * file there is nothing here to flush.
       */
      if (file_is_stdio(BlkD(f,File)))
         FlushFile(fp, status);

      /*
       * Return the flushed file.
       */
      return f;
      }
end

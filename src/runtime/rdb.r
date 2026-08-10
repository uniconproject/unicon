/*
 * File: rdb.r
 *  Contents: dbclose, isql_open, dbfetch, odbcerror, qalloc
 */

#ifdef ISQL

#define BUFF_SZ      32768      /* 32Kb buffer size for C/S data transfer */
#define MAX_COL_NAME   128      /* max column name length    */

struct ISQLFile *isqlfiles;

#ifdef Concurrent
/* guards ISQLEnv creation and the isqlfiles list */
static pthread_mutex_t isql_mtx = PTHREAD_MUTEX_INITIALIZER;
#define ISQL_LOCK()   pthread_mutex_lock(&isql_mtx)
#define ISQL_UNLOCK() pthread_mutex_unlock(&isql_mtx)
#else                                   /* Concurrent */
#define ISQL_LOCK()
#define ISQL_UNLOCK()
#endif                                  /* Concurrent */

/*
 * Disconnect and free a connection once nothing uses it.  It is
 * unlinked and freed even if the driver reports an error, which is
 * then returned as -1 (the first error is kept).
 */
static int isql_disconnect(struct ISQLFile *fp)
{
    int rc = 0;

    if (SQLFreeStmt(fp->hstmt, SQL_DROP)!=SQL_SUCCESS) {
       odbcerror(fp, FREE_STMT_ERR);
       rc = -1;
       }

    if (SQLDisconnect(fp->hdbc)!=SQL_SUCCESS) {
       if (rc == 0) odbcerror(fp, DISCONNECT_ERR);
       rc = -1;
       }
    else if (SQLFreeConnect(fp->hdbc)!=SQL_SUCCESS) {
       if (rc == 0) odbcerror(fp, FREE_CONNECT_ERR);
       rc = -1;
       }

    if (fp->tablename) {
       free(fp->tablename);  /* release table name     */
       fp->tablename = NULL;
       }

    if (fp->query) {
       free(fp->query);      /* release query buffer   */
       fp->query = NULL;
       }
    fp->qsize = 0;        /* reset query buffer sz  */

    ISQL_LOCK();
    GRFX_UNLINK(fp, isqlfiles);
    ISQL_UNLOCK();
    return rc;
}

/*
 * Close a connection or a statement.  A connection stays connected
 * until its last statement is closed too.  The caller holds the
 * connection's mutex.
 */
int dbclose(struct ISQLFile *fp)
{
    struct ISQLFile *conn = fp->conn;
    int rc = 0;

    if (conn == NULL) {
       if (--fp->refcount > 0)
          return 0;
       return isql_disconnect(fp);
       }

    if (SQLFreeStmt(fp->hstmt, SQL_DROP)!=SQL_SUCCESS) {
       odbcerror(fp, FREE_STMT_ERR);
       rc = -1;
       }
    ISQL_LOCK();
    GRFX_UNLINK(fp, isqlfiles);
    ISQL_UNLOCK();
    if (--conn->refcount == 0 && isql_disconnect(conn) != 0)
       rc = -1;
    return rc;
}

/*
 * Make a statement with its own cursor on connection conn.
 * The caller holds the connection's mutex.
 */
struct ISQLFile *isql_stmt(struct ISQLFile *conn)
{
   struct ISQLFile *fp = NULL;
   CURTSTATE();

   GRFX_ALLOC(fp, ISQLFile);
   fp->hdbc = conn->hdbc;
   fp->hstmt = SQL_NULL_HSTMT;
   if (SQLAllocStmt(conn->hdbc, &(fp->hstmt))!=SQL_SUCCESS) {
      odbcerror(conn, ALLOC_STMT_ERR);
      free(fp);
      return NULL;
      }
   fp->conn = conn;
   conn->refcount++;
   ISQL_LOCK();
   GRFX_LINK(fp, isqlfiles);
   ISQL_UNLOCK();
   return fp;
}

FILE *isql_open(char *db, dptr table, dptr user, dptr password)
{
   struct ISQLFile *fp = NULL;
   CURTSTATE();

   GRFX_ALLOC(fp, ISQLFile);

   /* initialize DB connection and statement handlers */
   fp->hdbc = SQL_NULL_HDBC;
   fp->hstmt = SQL_NULL_HSTMT;

   ISQL_LOCK();
   if (ISQLEnv==NULL) {
      SQLHENV env = SQL_NULL_HENV;
      if (SQLAllocEnv(&env)!=SQL_SUCCESS) {
         ISQL_UNLOCK();
         odbcerror(fp, ALLOC_ENV_ERR);
isql_open_fail:
         free(fp);
         return 0;
         }

#passthru #if (ODBCVER >= 0x0300)
      SQLSetEnvAttr(env, SQL_ATTR_ODBC_VERSION, (SQLPOINTER) SQL_OV_ODBC3,
                    SQL_IS_INTEGER);
#passthru #endif                                        /* ODBCVER >= 0x0300 */
      ISQLEnv = env;
      }
   ISQL_UNLOCK();

   if (SQLAllocConnect(ISQLEnv, &(fp->hdbc))!=SQL_SUCCESS) {
      odbcerror(fp, ALLOC_CONNECT_ERR);
      goto isql_open_fail;
      }

   if (SQLConnect(fp->hdbc,
                  (SQLCHAR *) db, (SQLSMALLINT)strlen(db),
                  (SQLCHAR *) StrLoc(*user), (SQLSMALLINT)StrLen(*user),
                  (SQLCHAR *) StrLoc(*password), (SQLSMALLINT)StrLen(*password)) ==
       SQL_ERROR){
      odbcerror(fp, CONNECT_ERR);
failed_connect:
      SQLFreeConnect(fp->hdbc);
      goto isql_open_fail;
      }

   if (SQLAllocStmt(fp->hdbc, &(fp->hstmt))!=SQL_SUCCESS) {
      odbcerror(fp, ALLOC_STMT_ERR);
      goto failed_connect;
      }

   if (table) { /* allocate space for table name */
      if ((fp->tablename=malloc(StrLen(*table)+1)) == NULL) {
          if (SQLFreeStmt(fp->hstmt, SQL_DROP)!=SQL_SUCCESS) {
             odbcerror(fp, FREE_STMT_ERR);
             }
         goto failed_connect;
         }
      strncpy(fp->tablename, StrLoc(*table), StrLen(*table));
      fp->tablename[StrLen(*table)]='\0';
      }
   else fp->tablename = NULL;

   /* empty query buffer */
   fp->query=NULL;
   fp->qsize=0;
   ISQL_LOCK();
   GRFX_LINK(fp, isqlfiles);
   ISQL_UNLOCK();
   return (FILE *) fp;
   }

/*
 * Did SQLGetData() cut the value short?  rc and ind are what the call
 * returned.  Drivers report it with SQLSTATE 01004.  The indicator may
 * not show it: a driver that converts the text can count it in other
 * units, and one may end a piece early rather than split a multibyte
 * character, so a cut piece's length is measured, not taken from ind.
 */
static int piececut(SQLHSTMT h, SQLRETURN rc, SQLLEN ind)
{
   SQLCHAR state[6], msg[8];
   SQLINTEGER native;
   SQLSMALLINT len, rec;
   SQLRETURN drc;

   if (rc != SQL_SUCCESS_WITH_INFO)
      return 0;
   if (ind == SQL_NO_TOTAL || ind >= BUFF_SZ)
      return 1;
   for (rec = 1; rec <= 32; rec++) {
      drc = SQLGetDiagRec(SQL_HANDLE_STMT, h, rec, state, &native,
                          msg, sizeof(msg), &len);
      if (drc != SQL_SUCCESS && drc != SQL_SUCCESS_WITH_INFO)
         break;
      if (!strcmp((char *)state, "01004"))
         return 1;
      }
   return 0;
}

int dbfetch(struct ISQLFile *fp, dptr pR)
{
   UWORD i, p;
   int rc;
   SWORD numcols, colsize;

   /*
    * SQLINTEGER, SQLLEN, or SDWORD? Depending on ODBC version and doc
    * you read.  SQLLEN tried, and did not magically fix on AMD64.
    */
   SQLLEN colsz;
   SQLULEN typesize;
   char buff[BUFF_SZ*2]; /* data buffer */
   UCHAR colname[MAX_COL_NAME+1];
   SWORD SQLType, scale, nullable;
   struct descrip *fieldname;

   /* record structures */
   tended struct descrip rectypename=emptystr;
   tended struct b_record *r;

   /* num columns in table */
   if (SQLNumResultCols(fp->hstmt, &numcols)!=SQL_SUCCESS) {
      odbcerror(fp, NUM_RESULT_COLS_ERR);
      return Failed;
      }

   Protect(reserve(Blocks, sizeof (struct b_record)+(numcols-1)*sizeof(struct descrip)), return RunError);

   if (fp->proc == NULL) {
      Protect(reserve(Strings, MAX_COL_NAME * numcols), return RunError);
      fieldname = malloc(numcols * sizeof(struct descrip));
      if (fieldname == NULL) {
         t_errornumber = 305;
         t_errorvalue = nulldesc;
         t_have_val = 0;
         return RunError;
         }
      /* record field names */
      for (i=1; i<=numcols; i++) {
         p=i-1;
         rc=SQLDescribeCol(fp->hstmt, i, colname, MAX_COL_NAME, &colsize,
                           &SQLType, &typesize, &scale, &nullable);
         if (rc!=SQL_SUCCESS) {
            odbcerror(fp, DESCRIBE_COL_ERR);
            free(fieldname);
            return Failed;
            }
         if (colsize >= MAX_COL_NAME-1) printf("column name size exceeded\n");
         StrLoc(fieldname[p]) = alcstr((char *) colname, colsize);
         SetStrLen(fieldname[p], colsize);
         }
      /* allocate record */
      fp->proc = dynrecord(&rectypename, fieldname, numcols);
      free(fieldname);
      if (fp->proc==NULL) {
         t_errornumber = 305;
         t_errorvalue = nulldesc;
         t_have_val = 0;
         return RunError;
         }
      }

    r = alcrecd(numcols, (union block *)(fp->proc));
    if (r==NULL) {
       t_errornumber = 307;
       t_errorvalue = nulldesc;
       t_have_val = 0;
       return RunError;
       }
    /*
     * alcrecd() leaves the fields unset, and filling them below can
     * collect, so null them first.
     */
    for (p = 0; p < numcols; p++)
       r->fields[p] = nulldesc;
    pR->dword=D_Record;
    pR->vword.bptr=(union block *) r;

    /* while data to retrieve */

    rc = SQLFetch(fp->hstmt);
    if (rc != SQL_SUCCESS && rc != SQL_SUCCESS_WITH_INFO) {
       odbcerror(fp, FETCH_ERR);
       return Failed;
    }

    for(i=1; i<=numcols; i++) {
      char *data = buff;
      SQLLEN total;

      p = i-1;
      SQLDescribeCol(fp->hstmt, i, colname, MAX_COL_NAME, &colsize,
                     &SQLType, &typesize, &scale, &nullable);

      rc = SQLGetData(fp->hstmt, i, SQL_C_CHAR, buff, BUFF_SZ, &colsz);
      if (rc != SQL_SUCCESS && rc != SQL_SUCCESS_WITH_INFO) {
         odbcerror(fp, FETCH_ERR);
         return Failed;
         }
#if WordBits == 64
      /*
       * On Fedora Core 3 AMD64, SQLGetData seems to be filling
       * in the least-significant 32-bits of colsz.  This workaround
       * might be a bad idea on some platforms.
       */
      colsz = (long)(int) (colsz & 0xFFFFFFFF);
#endif                                  /* WordBits == 64 */

      /* an SQL NULL is &null */
      if (colsz == SQL_NULL_DATA) {
         r->fields[p] = nulldesc;
         continue;
         }

      /*
       * A long value comes in pieces of up to BUFF_SZ-1 bytes, each
       * ending in a NUL; the driver may not know the total
       * (SQL_NO_TOTAL).  SQL_SUCCESS_WITH_INFO can mean other things
       * than a cut piece; piececut() tells.
       */
      if (piececut(fp->hstmt, rc, colsz))
         total = strnlen(buff, BUFF_SZ - 1);
      else {
         total = (colsz >= 0 && colsz < BUFF_SZ) ? colsz :
                 (SQLLEN)strnlen(buff, BUFF_SZ - 1);
         rc = SQL_SUCCESS;
         }
      if (rc == SQL_SUCCESS_WITH_INFO) {
         SQLLEN cap = BUFF_SZ * 2, more;
         if ((data = malloc(cap)) == NULL) {
            t_errornumber = 305;
            t_errorvalue = nulldesc;
            t_have_val = 0;
            return RunError;
            }
         memcpy(data, buff, total);
         do {
            if (cap - total < BUFF_SZ) {
               char *bigger = realloc(data, cap * 2);
               if (bigger == NULL) {
                  free(data);
                  t_errornumber = 305;
                  t_errorvalue = nulldesc;
                  t_have_val = 0;
                  return RunError;
                  }
               data = bigger;
               cap *= 2;
               }
            rc = SQLGetData(fp->hstmt, i, SQL_C_CHAR, data + total,
                            BUFF_SZ, &more);
#if WordBits == 64
            more = (long)(int) (more & 0xFFFFFFFF);
#endif                                  /* WordBits == 64 */
            if (piececut(fp->hstmt, rc, more)) {
               SQLLEN n = strnlen(data + total, BUFF_SZ - 1);
               if (n == 0) {            /* no progress: stop, not loop */
                  rc = SQL_ERROR;
                  break;
                  }
               total += n;
               }
            else if (rc == SQL_SUCCESS || rc == SQL_SUCCESS_WITH_INFO) {
               /*
                * The value was cut before, so the driver's count may be
                * in other units: never take more than the piece holds.
                */
               SQLLEN n = strnlen(data + total, BUFF_SZ - 1);
               if (more >= 0 && more < n)
                  n = more;
               total += n;
               rc = SQL_SUCCESS;
               }
            } while (rc == SQL_SUCCESS_WITH_INFO);
         if (rc != SQL_SUCCESS && rc != SQL_NO_DATA) {
            free(data);
            odbcerror(fp, FETCH_ERR);
            return Failed;
            }
         }
      if (total < 0)
         total = 0;
      data[total] = '\0';

      switch (SQLType) {
        case SQL_BIT:
        case SQL_INTEGER:
        /* SQL_BIGINT (64 bits)*/
        case SQL_SMALLINT:
        case SQL_TINYINT:
          MakeInt(atol(data),&(r->fields[p]));
          break;

        case SQL_DOUBLE:
        case SQL_FLOAT:
        case SQL_REAL:
#ifdef DescriptorDouble
          r->fields[p].vword.realval = atof(data);
#else                                   /* DescriptorDouble */
          BlkLoc(r->fields[p])=(union block *) alcreal(atof(data));
#endif                                  /* DescriptorDouble */
          (r->fields[p]).dword=D_Real;
          break;

        default:
          /*
           * for all other data types, try to convert it to string
           */
          if (total == 0)
             r->fields[p] = emptystr;
          else {
             if (!reserve(Strings, total)) {
                if (data != buff)
                   free(data);
                return RunError;
                }
             StrLoc(r->fields[p]) = alcstr(data, total);
             if (StrLoc(r->fields[p]) == NULL) {
                if (data != buff)
                   free(data);
                t_errornumber = 306;
                t_errorvalue = nulldesc;
                t_have_val = 0;
                return RunError;
                }
             SetStrLen(r->fields[p], total);
             }
          break;
          } /* switch */

      if (data != buff)
         free(data);
      } /* for */
   return Succeeded;
}


void odbcerror(struct ISQLFile *fp, int errornum)
{
   SQLCHAR  SQLState[6];
   char ErrMsg[SQL_MAX_MESSAGE_LENGTH];
   SQLINTEGER NativeErr;
   SWORD  ErrMsgLen;

   char *errmsg[]={
      "file is not ODBC", "cannot release statement",
      "cannot disconnect from database", "cannot release connection",
      "cannot allocate statement", "cannot allocate environment",
      "cannot allocate connection", "cannot connect to database",
      "cannot exec SQL command", "cannot close cursor",
      "cannot get table columns", "cannot get table primary keys",
      "cannot determine number result columns",
      "cannot get columns description", "cannot fetch data",
      "cannot get tables information", "row has no key definition",
      "row has too many keys defined", "row is missing one or more table keys"
      };
   CURTSTATE();

   k_errornumber=errornum;
   if (fp && (SQLError(ISQLEnv, fp->hdbc, fp->hstmt, SQLState, &NativeErr,
                       (SQLCHAR *) ErrMsg, SQL_MAX_MESSAGE_LENGTH-1, &ErrMsgLen) !=
              SQL_NO_DATA_FOUND)) {
      StrLoc(k_errortext) = alcstr(ErrMsg, ErrMsgLen);
      SetStrLen(k_errortext, ErrMsgLen);
      }
   else {
      if (errornum - NOT_ODBC_FILE_ERR < sizeof(errmsg)/sizeof(char *))
         StrLoc(k_errortext)=errmsg[errornum-NOT_ODBC_FILE_ERR];
      else StrLoc(k_errortext) = "unidentified odbc error";
      SetStrLen(k_errortext, strlen(StrLoc(k_errortext)));
      }
}

#else                                   /* ISQL */
/* static char junk ; */
#endif                                  /* ISQL */

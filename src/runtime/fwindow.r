/*
 * File: fwindow.r - Icon graphics interface
 *
 * Contents: Active, Bg, Color, CopyArea, Couple,
 *  DrawArc, DrawCircle, DrawCurve, DrawImage, DrawLine,
 *  DrawSegment, DrawPoint, DrawPolygon, DrawString,
 *  DrawRectangle, EraseArea, Event, Fg, FillArc, FillCircle,
 *  FillRectangle, FillPolygon, Font, FreeColor, GotoRC, GotoXY,
 *  NewColor, Pattern, PaletteChars, PaletteColor, PaletteKey,
 *  Pending, QueryPointer, ReadImage, TextWidth, Uncouple,
 *  WAttrib, WDefault, WFlush, WSync, WriteImage
 *
 * The functions only 3D windows have are in fwindow3d.r.
 */

#ifdef Graphics

"Active() - produce the next active window"

function{0,1} Active()
   abstract {
      return file
      }
   body {
      wsp ws;
      if (!wstates || !(ws = getactivewindow())) fail;
      return ws->filep;
      }
end


"Alert(w,volume) - Alert the user"

function{1} Alert(argv[argc])
   abstract {
      return file
      }
   body {
      wbp w;
      int warg = 0;
      C_integer volume;
      OptWindow(w);

      if (argc == warg) volume = 0;
      else if (!def:C_integer(argv[warg], 0, volume))
        runerr(101, argv[warg]);
      walert(w, volume);
      ReturnWindow;
      }
end

"Bg(w,s) - background color"

function{0,1} Bg(argv[argc])
   abstract {
      return string
      }
   body {
      wbp w;
      char sbuf1[MaxCvtLen];
      int len;
      tended char *tmp;
      int warg = 0;
#ifdef Graphics3D
      int is_texture=0;
      int texhandle;
#endif                                  /* Graphics3D */
      OptTexWindow(w);
#ifdef Graphics3D
      if (is_texture) {
         warg=1;
         (void) texhandle;  /* silence "not used" compiler warning */
         }
#endif                                  /* Graphics3D */

      /*
       * If there is a (non-window) argument we are setting by
       * either a mutable color (negative int) or a string name.
       */
      if (argc - warg > 0) {
         if (is:integer(argv[warg])) {    /* mutable color or packed RGB */
            if (isetbg(w, IntVal(argv[warg])) == Failed) fail;
            }
         else {
            if (!cnv:C_string(argv[warg], tmp))
               runerr(103,argv[warg]);
            if(setbg(w, tmp) == Failed) fail;
            }

         }

      /*
       * In any event, this function returns the current background color.
       */
      getbg(w, sbuf1);
      len = strlen(sbuf1);
      Protect(tmp = alcstr(sbuf1, len), runerr(0));
      return string(len, tmp);
      }
end


"Clip(w, x, y, w, h) - set context clip rectangle"

function{1} Clip(argv[argc])
   abstract {
      return file
      }
   body {
      wbp w;
      int warg = 0, r;
      C_integer x, y, width, height;
      wcp wc;
      OptWindow(w);

      wc = w->context;

      if (argc <= warg) {
         wc->clipx = wc->clipy = 0;
         wc->clipw = wc->cliph = -1;
         unsetclip(w);
         }
      else {
         r = rectargs(w, argc, argv, warg, &x, &y, &width, &height);
         if (r >= 0)
            runerr(101, argv[r]);
         wc->clipx = x;
         wc->clipy = y;
         wc->clipw = width;
         wc->cliph = height;
         setclip(w);
         }

      ReturnWindow;
      }
end


"Clone(w, attribs...) - create a new context bound to w's canvas"

function{1} Clone(argv[argc])
   abstract {
#ifdef Graphics3D
      return file ++ record
#else
      return file
#endif                                  /* Graphics3D */
      }
   body {
      wbp w, w2;
      int warg = 0, n;
      tended struct descrip sbuf, sbuf2;
      char answer[128];
      int child_window=0;
#ifdef Graphics3D
      int is_texture=0;
      int texhandle = 0;
#endif                                  /* Graphics3D */
      tended struct descrip f;
      tended struct b_record *rp;

      OptTexWindow(w);
#if 0 /* Graphics3D */
      if (is_texture){
         int nfields, draw_code;
         static dptr constr;

         if (texhandle >= w->context->display->ntextures) runerr(101, argv[warg]);

         if (!constr && !(constr = rec_structor3d("gl_texture")))
            syserr("failed to create opengl record constructor");
         nfields = (int) BlkD(*constr, Proc)->nfields;

         draw_code = si_s2i(redraw3Dnames, "Texture");
         if (draw_code == -1)
            fail;

         Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
         MakeInt(draw_code, &(rp->fields[1]));

         MakeStr("Texture", 7, &(rp->fields[0]));
         f.dword = D_Record;
         f.vword.bptr = (union block *)rp;

         MakeInt(texhandle, &(rp->fields[2]));
         }
#endif                                  /* Graphics3D */

      for (n=warg; n<argc; n++) {
         if (!is:string(argv[n])) runerr(103, argv[n]);
         }

      Protect(w2 = alc_wbinding(), runerr(0));

      for (n=warg; n<argc; n++) {
         if (StrLen(argv[n])==2 && !strncmp(StrLoc(argv[n]), "gl", 2)){
#ifdef Graphics3D
             child_window = CHILD_WIN3D;
#else                                   /* Graphics3D */
             runerr(150, argv[n]);
#endif                                  /* Graphics3D */
             argv[n] = nulldesc;
             break;
             }
         else
         if (StrLen(argv[n])==2 && !strncmp(StrLoc(argv[n]), "gt", 2)){
#ifdef Graphics3D
             child_window = CHILD_WINTEXTURE;
#else                                   /* Graphics3D */
             runerr(150, argv[n]);
#endif                                  /* Graphics3D */
             argv[n] = nulldesc;
             break;
             }
         }

      if (child_window==0){
         for (n=warg; n<argc; n++) {
            if (StrLen(argv[n])==1 && !strncmp(StrLoc(argv[n]), "g", 1)){
               child_window = CHILD_WIN2D;
               argv[n] = nulldesc;
               break;
                 }
            }
         }

#ifdef Graphics3D
      if (is_texture == TEXTURE_RECORD){
         child_window = CHILD_WINTEXTURE + texhandle;
      }
#endif                                  /* Graphics3D */

      if (!child_window) {
        bind_window(w2, w->window);
        GRFX_INCREF(w2->window);
      }


      if (argc>warg && is:file(argv[warg])) {
         if ((BlkD(argv[warg],File)->status & Fs_Window) == 0)
            runerr(140,argv[warg]);
         if ((BlkLoc(argv[warg])->File.status & (Fs_Read|Fs_Write)) == 0)
            runerr(142,argv[warg]);
         if (ISCLOSED(BlkLoc(argv[warg])->File.fd.wb))
            runerr(142,argv[warg]);
         if (child_window)
            child_window_stuff(w2, w, child_window);
         else
            {
            wcp wc;
            Protect(wc = clone_context((wbp)BlkD(argv[warg],File)->fd.wb),
                    runerr(0));
            bind_context(w2, wc);
            }
         warg++;
         }
      else {
         if (child_window)
            child_window_stuff(w2, w, child_window);
         else
            {
            wcp wc;
            Protect(wc = clone_context(w), runerr(0));
            bind_context(w2, wc);
            }
         }

#ifdef Graphics3D
      if (child_window==CHILD_WIN3D) {
         if(create_display_list(w2, 40000) == Failed)
            fail;
         }
#endif                                  /* Graphics3D */

      for (n = warg; n < argc; n++) {
         if (!is:null(argv[n])) {
            if (!cnv:tmp_string(argv[n], sbuf))  /* sbuf not allocated */
               runerr(109, argv[n]);
            sbuf2 = nulldesc;
            switch (wattrib(w2, StrLoc(argv[n]), StrLen(argv[n]), &sbuf2,
                            answer, sizeof answer)) {
            case Failed: fail;
            case RunError: runerr(0, argv[n]);
               }
            wattrib_drop(StrLoc(argv[n]), StrLen(argv[n]), &sbuf2, answer);
            }
         }
      if (child_window)
               my_wmap(w2);

#ifdef Graphics3D
      /* lights belong to the OpenGL context, which there is only now */
      if (child_window == CHILD_WIN3D)
         for (n = warg; n < argc; n++)
            if (is:string(argv[n]) && StrLen(argv[n]) > 5 &&
                strncmp(StrLoc(argv[n]), "light", 5) == 0) {
               sbuf2 = nulldesc;
               (void) wattrib(w2, StrLoc(argv[n]), StrLen(argv[n]), &sbuf2,
                              answer, sizeof answer);
               }
#endif                                  /* Graphics3D */

      Protect(BlkLoc(result) =
              (union block *)alcfile((FILE *)w2, Fs_Window|Fs_Read|Fs_Write
#ifdef Graphics3D
                                      | (w->context->is_3D?Fs_Window3D:0)
#endif                                  /* Graphics3D */
                                   , &emptystr),runerr(0));
      result.dword = D_File;
      if (child_window)                 /* a window of its own, for Active() */
         linkfiletowindow(w2, (struct b_file *)BlkLoc(result));

#if 0 /* Graphics3D */
      if (is_texture){
         rp->fields[3] = result;
         return f;
         }

#endif                                  /* Graphics3D */

      return result;
      }
end



"Color(argv[]) - return or set color map entries"

function{0,1} Color(argv[argc])
   abstract {
      return file ++ string
      }
   body {
      wbp w;
      int warg = 0;
      int i, len;
      C_integer n;
      char mname[6+MAXCOLORNAME], sname[6+MAXCOLORNAME];
      tended char *tmp;

      OptWindow(w);
      if (argc - warg == 0) runerr(101);

      if (argc - warg == 1) {                   /* if this is a query */
         CnvCInteger(argv[warg], n)
         if (get_mutable_name(w, n, mname, sizeof mname) == Failed)
            fail;
         len = strlen(mname);
         Protect(tmp = alcstr(mname, len), runerr(0));
         return string(len, tmp);
         }

      CheckArgMultiple(2);

      for (i = warg; i < argc; i += 2) {
         CnvCInteger(argv[i], n)
         if (get_mutable_name(w, n, mname, sizeof mname) == Failed)
            fail;

         if (is:integer(argv[i+1])) {           /* copy another mutable  */
            if (IntVal(argv[i+1]) >= 0)
               runerr(205, argv[i+1]);                /* must be negative */
            if (get_mutable_name(w, IntVal(argv[i+1]), sname, sizeof sname) == Failed)
               fail;
            if (set_mutable(w, n, sname) == Failed) fail;
            if (set_mutable_name(w, n, sname) == Failed) fail;
            }

         else {                                 /* specified by name */
            tended char *tmp;
            if (!cnv:C_string(argv[i+1],tmp))
               runerr(103,argv[i+1]);

            if (set_mutable(w, n, tmp) == Failed) fail;
            if (set_mutable_name(w, n, tmp) == Failed) fail;
            }
         }

      ReturnWindow;
      }
end


"ColorValue(w,s) - produce RGB components from string color name"

function{0,1} ColorValue(argv[argc])
   abstract {
      return string
      }
   body {
      wbp w;
      C_integer n;
      int warg = 0, len;
      long r, g, b, a = 65535;
      tended char *s;
      char tmp[32];

      if (is:file(argv[0]) && (BlkD(argv[0],File)->status & Fs_Window)) {
         w = BlkD(argv[0],File)->fd.wb; /* explicit window */
         warg = 1;
         }
      else if (is:file(kywd_xwin[XKey_Window]) &&
            ((BlkD(kywd_xwin[XKey_Window],File)->status &
             (Fs_Window|Fs_Read))==(Fs_Window|Fs_Read))) {
         w = BlkD(kywd_xwin[XKey_Window],File)->fd.wb;  /* &window */
         }
      else {
         w = NULL;                      /* no window (but proceed anyway) */
         }

      if (!(warg < argc))
         runerr(103);

      if (cnv:C_integer(argv[warg], n)) {
         char mname[6+MAXCOLORNAME];
         if (w != NULL && get_mutable_name(w, n, mname, sizeof mname) == Succeeded)
            Protect(s = alcstr(mname, (word)strlen(mname)+1), runerr(306));
         else
            fail;
         }
      else if (!cnv:C_string(argv[warg], s))
         runerr(103,argv[warg]);

      if (parsecolor(w, s, &r, &g, &b, &a) == Succeeded) {
         if (a < 65535)
            sprintf(tmp,"%ld,%ld,%ld,%ld", r, g, b, a);
         else
            sprintf(tmp,"%ld,%ld,%ld", r, g, b);
         len = strlen(tmp);
         Protect(s = alcstr(tmp,len), runerr(306));
         return string(len, s);
         }
      fail;
      }
end


"CopyArea(w,w2,x,y,width,height,x2,y2) - copy area"

function{0,1} CopyArea(argv[argc]) /* w,w2,x,y,width,height,x2,y2 */
   abstract {
      return file
      }
   body {
      int warg = 0, n, r;
      C_integer x, y, width, height, x2, y2, width2, height2;
      wbp w, w2;
#ifdef Graphics3D
      int is_texture=0 /* src */, dest_is_texture=0, base=0;
      int texhandle=0 /* src */, dest_texhandle;
#endif                                  /* Graphics3D */

      OptTexWindow(w);

      /*
       * w is the source window, and w2 is a destination.  There are 4 cases:
       * 1. window to window (handled by copyArea),
       * 2. window to texture (handled by TexCopyArea),
       * 3. texture to window (not handled),
       * 4. texture to texture (not handled).
       */

#ifdef Graphics3D
      if (argc>warg && is:record(argv[warg])) {
        /* set a boolean flag, use a texture */
        dest_is_texture=1;
        /* Get the Window from Texture record */
        w2 = BlkD(BlkD(argv[warg],Record)->fields[3],File)->fd.wb;
        /* Pull out the texture handler */
        dest_texhandle = IntVal(BlkD(argv[warg],Record)->fields[2]);
        /* get the context from the window binding */
        warg++;
      }

      /*
       * This is the: "w2 is a destination texture" case.
       */
      if (dest_is_texture) {
         if (argc-warg<4) /* should have at least 4 int values */
            runerr(146);
         base=warg;
         if (dest_texhandle >= w2->context->display->ntextures) runerr(102,argv[base]);
         if (!cnv:C_integer(argv[base]  , x)) runerr(102, argv[base]);
         if (!cnv:C_integer(argv[base+1], y)) runerr(102, argv[base+1]);
         if (!cnv:C_integer(argv[base+2], width)) runerr(102, argv[base+2]);
         if (!cnv:C_integer(argv[base+3], height)) runerr(102, argv[base+3]);

         if (argc-warg>4){
            if (is:null(argv[base+4])) x2=x;
            else if (!cnv:C_integer(argv[base+4], x2))
                 runerr(102, argv[base+4]);
            }
         else x2 = x;

         if (argc-warg>5){
            if (is:null(argv[base+5])) y2=y;
            else if (!cnv:C_integer(argv[base+5], y2))
                 runerr(102, argv[base+5]);
            }
         else y2 = y;

         if (is_texture) {
            /* texture to texture */
            copyareaTexToTex(w, texhandle, dest_texhandle,
                             x,y,width,height, x2,y2);

            }
         else {
            /* window to texture */
            if (TexCopyArea(w, w2, dest_texhandle, x, y, width, height, x2, y2,
                            width, height)==Failed)
               fail;
         }
         ReturnWindow;
         }
#endif                                  /* Graphics3D */

      /*
       * 2nd window defaults to value of first window
       */
      if (argc>warg && is:file(argv[warg])) {
         if ((BlkD(argv[warg],File)->status & Fs_Window) == 0)
            runerr(140,argv[warg]);
         if ((BlkLoc(argv[warg])->File.status & (Fs_Read|Fs_Write)) == 0)
            runerr(142,argv[warg]);
         w2 = BlkLoc(argv[warg])->File.fd.wb;
         if (ISCLOSED(w2))
            runerr(142,argv[warg]);
         warg++;
         }
      else {
         w2 = w;
         }

      /*
       * x1, y1, width, and height follow standard conventions.
       */
      r = rectargs(w, argc, argv, warg, &x, &y, &width, &height);
      if (r >= 0)
         runerr(101, argv[r]);

      /*
       * get x2 and y2, ignoring width and height.
       */
      n = argc;
      if (n > warg + 6)
         n = warg + 6;
      r = rectargs(w2, n, argv, warg + 4, &x2, &y2, &width2, &height2);
      if (r >= 0)
         runerr(101, argv[r]);

      if (copyArea(w, w2, x, y, width, height, x2, y2) == Failed)
         fail;
      ReturnWindow;
      }
end

/*
 * Bind the canvas associated with w to the context
 *  associated with w2.  If w2 is omitted, create a new context.
 *  Produces a new window variable.
 */
"Couple(w,w2) - couple canvas to context"

function{0,1} Couple(w,w2)
   abstract {

      return file
      }
   body {
      tended struct descrip sbuf, sbuf2;
      wbp wb, wb_new;
      wsp ws;

      /*
       * make the new binding
       */
      Protect(wb_new = alc_wbinding(), runerr(0));

      /*
       * if w is a file, then we bind to an existing window
       */
      if (is:file(w) && (BlkD(w,File)->status & Fs_Window)) {
         wb = BlkLoc(w)->File.fd.wb;
         ws = wb->window;
         bind_window(wb_new, ws);
         if (is:file(w2) && (BlkD(w2,File)->status & Fs_Window)) {
            /*
             * Bind an existing window to an existing context,
             * and up the context's reference count.
             */
            if (rebind(wb_new, BlkLoc(w2)->File.fd.wb) == Failed) fail;
            GRFX_INCREF(wb_new->context);
            }
         else
            runerr(140, w2);

         /* bump up refcount to ws */
         GRFX_INCREF(ws);
         }
      else
         runerr(140, w);

      Protect(BlkLoc(result) =
         (union block *)alcfile((FILE *)wb_new, Fs_Window|Fs_Read|Fs_Write,
                                &emptystr),runerr(0));
      result.dword = D_File;
      return result;
      }
end

/*
 * DrawArc(w, x1, y1, width1, height1, angle11, angle21,...)
 */
"DrawArc(argv[]){1} - draw arc"

function{1} DrawArc(argv[argc])
   abstract {
      return file ++ record
      }
   body {
      wbp w;
      int i, j, r, warg = 0;
      XArc arcs[MAXXOBJS];
      C_integer x, y, width, height;
      double a1, a2;

      OptWindow(w);
#ifdef Graphics3D
      if (w->context->is_3D && w->context->overlay) {
         tended struct descrip f;
         if (overshape(w, argv + warg, argc - warg, "DrawArc", &f) != Succeeded)
            runerr(0);
         if (w->window->buffermode == IMMEDIATE3D)
            showdraw3d(w);
         return f;
         }
#endif                                  /* Graphics3D */
      j = 0;
      for (i = warg; i < argc || i == warg; i += 6) {
         if (j == MAXXOBJS) {
            drawarcs(w, arcs, MAXXOBJS);
            j = 0;
            }
         r = rectargs(w, argc, argv, i, &x, &y, &width, &height);
         if (r >= 0)
            runerr(101, argv[r]);

         arcs[j].x = x;
         arcs[j].y = y;
         ARCWIDTH(arcs[j]) = width;
         ARCHEIGHT(arcs[j]) = height;

         /*
          * Angle 1 processing.  Computes in radians and 64'ths of a degree,
          *  bounds checks, and handles wraparound.
          */
         if (i + 4 >= argc || is:null(argv[i + 4]))
            a1 = 0.0;
         else {
            if (!cnv:C_double(argv[i + 4], a1))
               runerr(102, argv[i + 4]);
            if (a1 >= 0.0)
               a1 = fmod(a1, 2 * Pi);
            else
               a1 = -fmod(-a1, 2 * Pi);
            }
         /*
          * Angle 2 processing
          */
         if (i + 5 >= argc || is:null(argv[i + 5]))
            a2 = 2 * Pi;
         else {
            if (!cnv:C_double(argv[i + 5], a2))
               runerr(102, argv[i + 5]);
            if (fabs(a2) > 3 * Pi)
               runerr(101, argv[i + 5]);
            }
         if (fabs(a2) >= 2 * Pi) {
            a2 = 2 * Pi;
            }
         else {
            if (a2 < 0.0) {
               a1 += a2;
               a2 = fabs(a2);
               }
            }
         if (a1 < 0.0)
            a1 = 2 * Pi - fmod(fabs(a1), 2 * Pi);
         else
            a1 = fmod(a1, 2 * Pi);
         arcs[j].angle1 = ANGLE(a1);
         arcs[j].angle2 = EXTENT(a2);

         j++;
         }

      drawarcs(w, arcs, j);
      ReturnWindow;
      }
end

/*
 * DrawCircle(w, x1, y1, r1, angle11, angle21, ...)
 */
"DrawCircle(argv[]){1} - draw circle"

function{1} DrawCircle(argv[argc])
   abstract {
      return file ++ record
      }
   body {
      wbp w;
      int warg = 0, r;

      OptWindow(w);
#ifdef Graphics3D
      if (w->context->is_3D && w->context->overlay) {
         tended struct descrip f;
         if (overshape(w, argv + warg, argc - warg, "DrawCircle", &f) != Succeeded)
            runerr(0);
         if (w->window->buffermode == IMMEDIATE3D)
            showdraw3d(w);
         return f;
         }
#endif                                  /* Graphics3D */
      r = docircles(w, argc - warg, argv + warg, 0);
      if (r < 0)
         ReturnWindow;
      else if (r >= argc - warg)
         runerr(146);
      else
         runerr(102, argv[warg + r]);
      }
end

/*
 * DrawCurve(w,x1,y1,...xN,yN)
 *  Draw a smooth curve through the given points.
 *  If no window, return the list of computed points.
 */
"DrawCurve(argv[]){1} - draw curve"

function{1} DrawCurve(argv[argc])
   abstract {
      return file ++ record ++ new list(string ++ integer ++ new list(real))
      }
   body {
      wbp w;
      int i, n, closed = 0, warg = 0;
      C_integer dx = 0, dy = 0, x0, y0, xN, yN;
      XPoint *points;

      /* instead of the usual OptWindow(w); allow w/no window arguments */
      if (argc>warg && is:file(argv[warg])) {
         if ((BlkD(argv[warg],File)->status & Fs_Window) == 0)
            runerr(140,argv[warg]);
         if ((BlkD(argv[warg],File)->status & (Fs_Read|Fs_Write)) == 0)
            fail;
         (w) = BlkD(argv[warg],File)->fd.wb;
#ifdef ConsoleWindow
         checkOpenConsole((FILE *)(w), NULL);
#endif                                  /* ConsoleWindow */
         if (ISCLOSED(w))
            fail;
         warg++;
         }
      else {
         if (!(is:file(kywd_xwin[XKey_Window]) &&
              (BlkD(kywd_xwin[XKey_Window],File)->status & Fs_Window)))
            w = NULL;
         else if (!(BlkD(kywd_xwin[XKey_Window],File)->status & (Fs_Read|Fs_Write)))
            fail;
         else {
            (w) = (wbp)BlkD(kywd_xwin[XKey_Window],File)->fd.fp;
            if (ISCLOSED(w))
               fail;
            }
         }
      CheckArgMultiple(2);

      if (w) {
         dx = w->context->dx;
         dy = w->context->dy;
#ifdef Graphics3D
         if (w->context->is_3D && w->context->overlay) {
            tended struct descrip f;
            if (overcurve(w, argv + warg, argc - warg, &f) != Succeeded)
               runerr(0);
            if (w->window->buffermode == IMMEDIATE3D)
               showdraw3d(w);
            return f;
            }
#endif                                  /* Graphics3D */
         }

      Protect(points = (XPoint *)malloc(sizeof(XPoint) * (n+2)), runerr(305));

      if (n > 1) {
         CnvCInteger(argv[warg], x0)
         CnvCInteger(argv[warg + 1], y0)
         CnvCInteger(argv[argc - 2], xN)
         CnvCInteger(argv[argc - 1], yN)
         if ((x0 == xN) && (y0 == yN)) {
            closed = 1;               /* duplicate the next to last point */
            CnvCShort(argv[argc-4], points[0].x);
            CnvCShort(argv[argc-3], points[0].y);
            points[0].x += dx;
            points[0].y += dy;
            }
         else {                       /* duplicate the first point */
            CnvCShort(argv[warg], points[0].x);
            CnvCShort(argv[warg + 1], points[0].y);
            points[0].x += dx;
            points[0].y += dy;
            }
         for (i = 1; i <= n; i++) {
            int base = warg + (i-1) * 2;
            CnvCShort(argv[base], points[i].x);
            CnvCShort(argv[base + 1], points[i].y);
            points[i].x += dx;
            points[i].y += dy;
            }
         if (closed) {                /* duplicate the second point */
            points[i] = points[2];
            }
         else {                       /* duplicate the last point */
            points[i] = points[i-1];
            }

         if (w) {
            if (n == 2) {
               drawlines(w, points+1, 2);
               }
            else {
               drawCurve(w, points, n+2);
               }
            }
         else {  /* make a list to return instead of drawing */
            struct descrip d;

            /*
             * Give an upper bound on number of points in resulting list.
             * Every curve being 90 degree angles seems like a worst case.
             */
            int sum = n;
            for(i=1;i<n+1;i++)
               sum += abs(points[i].x - points[i+1].x) +
                       abs(points[i].y - points[i+1].y);

            /* reserve enough memory so we won't gc during list puts */
            if (!reserve(Blocks, (word)(sizeof(struct b_list) +
                                   sizeof(struct b_lelem) +
                                   (2+sum) * 2 * sizeof(struct descrip))))
               fail;

            /* allocate a list */

            d.dword = D_List;
            BlkLoc(d) = (union block *)alclist(0, (sum+2)*2);

            genCurve((wbp) &d, points, n+2, curveLister);
            free(points);
            return d;
            }
         }
      free(points);
      ReturnWindow;
      }
end


"DrawImage(w,x,y,s) - draw bitmapped figure"

function{0,1} DrawImage(argv[argc])
   abstract {
      return null++integer
      }
   body {
      wbp w;
      int warg = 0;
      int c, i, width, height, row, p;
      C_integer x, y;
      word nchars;
      unsigned char *s, *t, *z;
      struct descrip d;
      struct palentry *e, pal[256];
      OptWindow(w);

      /*
       * X or y can be defaulted but s is required.
       * Validate x/y first so that the error message makes more sense.
       */
      if (argc - warg >= 1 && !def:C_integer(argv[warg], -w->context->dx, x))
         runerr(101, argv[warg]);
      if (argc - warg >= 2 && !def:C_integer(argv[warg + 1], -w->context->dy, y))
         runerr(101, argv[warg + 1]);
      if (argc - warg < 3)
         runerr(103);                   /* missing s */
      if (!cnv:tmp_string(argv[warg+2], d))    /* d is not allocated */
         runerr(103, argv[warg + 2]);

      x += w->context->dx;
      y += w->context->dy;
      /*
       * Extract the Width and skip the following comma.
       */
      s = (unsigned char *)StrLoc(d);
      z = s + StrLen(d);                /* end+1 of string */
      width = 0;
      while (s < z && *s == ' ')        /* skip blanks */
         s++;
      while (s < z && isdigit(*s))      /* scan number */
         width = 10 * width + *s++ - '0';
      while (s < z && *s == ' ')        /* skip blanks */
         s++;
      if (width == 0 || *s++ != ',')    /* skip comma */
         fail;
      while (s < z && *s == ' ')        /* skip blanks */
         s++;
      if (s >= z)                       /* if end of string */
         fail;

      /*
       * Check for a bilevel format.
       */
      if ((c = *s) == '#' || c == '~') {
         s++;
         nchars = 0;
         for (t = s; t < z; t++)
            if (isxdigit(*t))
               nchars++;                        /* count hex digits */
            else if (*t != PCH1 && *t != PCH2)
               fail;                            /* illegal punctuation */
         if (nchars == 0)
            fail;
         row = (width + 3) / 4;                 /* digits per row */
         if (nchars % row != 0)
            fail;
         height = nchars / row;
         if (blimage(w, x, y, width, height, c, s, (word)(z - s)) == RunError)
            runerr(305);
         else
            return nulldesc;
         }

      /*
       * Extract the palette name and skip its comma.
       */
      c = *s++;                                 /* save initial character */
      p = 0;
      while (s < z && isdigit(*s))              /* scan digits */
         p = 10 * p + *s++ - '0';
      while (s < z && *s == ' ')                /* skip blanks */
         s++;
      if (s >= z || p == 0 || *s++ != ',')      /* skip comma */
         fail;
      if (c == 'g' && p >= 2 && p <= 256)       /* validate grayscale number */
         p = -p;
      else if (c != 'c' || p < 1 || p > 6)      /* validate color number */
         fail;

      /*
       * Scan the image to see which colors are needed.  Threads share the
       * palette's table, so mark them in a copy.
       */
      e = palsetup(p);
      if (e == NULL)
         runerr(305);
      memcpy(pal, e, sizeof(pal));
      e = pal;
      for (i = 0; i < 256; i++)
         e[i].used = 0;
      nchars = 0;
      for (t = s; t < z; t++) {
         c = *t;
         e[c].used = 1;
         if (e[c].valid || e[c].transpt)
            nchars++;                   /* valid color, or transparent */
         else if (c != PCH1 && c != PCH2)
            fail;
         }
      if (nchars == 0)
         fail;                                  /* empty image */
      if (nchars % width != 0)
         fail;                                  /* not rectangular */

      /*
       * Call platform-dependent code to draw the image.
       */
      height = nchars / width;
      i = strimage(w, x, y, width, height, e, s, (word)(z - s), 0);
      if (i == 0)
         return nulldesc;
      else if (i < 0)
         runerr(305);
      else
         return C_integer i;
      }
end

/*
 * DrawLine(w,x1,y1,...xN,yN)
 */
"DrawLine(argv[]){1} - draw line"

function{1} DrawLine(argv[argc])
   abstract {
      return file ++ new list(string ++ integer ++ new list(real))
      }
   body {
      wbp w;
      int i, j, n, warg = 0;
      XPoint points[MAXXOBJS];
      int dx, dy;
#ifdef Graphics3D
      C_integer x1, x2, y1, y2;
      int base=0;
      int is_texture = 0;
      int texhandle;
#endif                                  /* Graphics3D */
      OptTexWindow(w);
#ifdef Graphics3D
      if (is_texture) {
         base=warg;
         CheckArgMultiple(2);

         if (argc-warg<4) /* first line should have at least 4 int values */
            runerr(146);

         if (texhandle >= w->context->display->ntextures) runerr(101, argv[base]);

         if (!cnv:C_integer(argv[base]  , x1)) runerr(101, argv[base]);
         if (!cnv:C_integer(argv[base+1], y1)) runerr(101, argv[base+1]);

         for (base+=2; base < argc; base+=2){
             if (!cnv:C_integer(argv[base], x2)) runerr(101, argv[base]);
             if (!cnv:C_integer(argv[base+1], y2)) runerr(101, argv[base+1]);
             TexDrawLine(w, texhandle, x1, y1, x2, y2);
             x1=x2;
             y1=y2;
             }
         ReturnWindow;
         }

      if (w->context->is_3D){
         word num;
         tended struct descrip f;
         tended struct descrip d;

         /* create a list to keep track of function information */
         if (create3Dlisthdr(&f, "DrawLine", 4)!=Succeeded)
           fail;

         /* check if the argument is a list */
         if (is:list(argv[warg]))
            num = BlkD(argv[warg], List)->size;
         else {
            num = argc-warg;
            }

          /* Check the number of coordinates*/
          if (num%DIM3D(w) != 0 || num<DIM3D(w)*2)
            runerr(146);

         if (cplist2realarray(&argv[warg], &d, 0, num, 0)!=Succeeded)
           runerr(305, argv[warg]);
         c_put(&f, &d);

         dlist_put(w, &f);

         /* buffer=on leaves the drawing to Refresh() */
         if (w->window->buffermode == IMMEDIATE3D)
            redraw3D(w);
         return f;
         }
     else
#endif                                  /* Graphics3D */
     {
      CheckArgMultiple(2);

      dx = w->context->dx;
      dy = w->context->dy;

      for(i=0, j=0;i<n;i++, j++) {
         int base = warg + i * 2;
         if (j==MAXXOBJS) {
            drawlines(w, points, MAXXOBJS);
            points[0] = points[MAXXOBJS-1];
               j = 1;
            }
         CnvCShort(argv[base], points[j].x);
         CnvCShort(argv[base + 1], points[j].y);
         points[j].x += dx;
         points[j].y += dy;
         }
      drawlines(w, points, j);
      ReturnWindow;
        }
      }
end

/*
 * DrawPoint(w, x1, y1, ...xN, yN)
 */
"DrawPoint(argv[]){1} - draw point"

function{1} DrawPoint(argv[argc])
   abstract {
      return file ++ new list(string ++ integer ++ new list(real))
      }
   body {
      wbp w;
      int i, j, n, warg = 0;
      XPoint points[MAXXOBJS];
      int dx, dy;
#ifdef Graphics3D
      C_integer x,y;
      int base=0;
      int is_texture=0;
      int texhandle;
#endif                                  /* Graphics3D */

      OptTexWindow(w);
#ifdef Graphics3D
      if (is_texture) {
         base=warg;
         CheckArgMultiple(2);

         if (texhandle >= w->context->display->ntextures) runerr(102, argv[base]);

         for (; base < argc; base+=2){
             if (!cnv:C_integer(argv[base], x)) runerr(101, argv[base]);
             if (!cnv:C_integer(argv[base+1], y)) runerr(101, argv[base+1]);
             TexDrawPoint(w, texhandle, x, y);
             }
         ReturnWindow;
         }

      if (w->context->is_3D) {
         word num;
         tended struct descrip f;
         tended struct descrip d;


         /* create a list to store function information */
         if (create3Dlisthdr(&f, "DrawPoint", 4)!=Succeeded)
           fail;

         /* check if the argument is a list */
         if (is:list(argv[warg]))
            num = BlkD(argv[warg], List)->size;
         else {
            num = argc-warg;
            }

         /* Check the number of coordinates*/
         if (num%DIM3D(w)!=0)
           runerr(146);

         if (cplist2realarray(&argv[warg], &d, 0, num, 0)!=Succeeded)
           runerr(305, argv[warg]);
         c_put(&f, &d);

         dlist_put(w, &f);

         /* buffer=on leaves the drawing to Refresh() */
         if (w->window->buffermode == IMMEDIATE3D)
            redraw3D(w);
         return f;
         }
      else
#endif                                  /* Graphics3D */
     {
     CheckArgMultiple(2);
      dx = w->context->dx;
      dy = w->context->dy;
      for(i=0, j=0; i < n; i++, j++) {
         int base = warg + i * 2;
         if (j == MAXXOBJS) {
            drawpoints(w, points, MAXXOBJS);
            j = 0;
            }
         CnvCShort(argv[base], points[j].x);
         CnvCShort(argv[base + 1], points[j].y);
         points[j].x += dx;
         points[j].y += dy;
       }
      drawpoints(w, points, j);
      ReturnWindow;

        }
     }
end

/*
 * DrawPolygon(w,x1,y1,...xN,yN)
 */
"DrawPolygon(argv[]){1} - draw polygon"

function{1} DrawPolygon(argv[argc])
   abstract {
      return file ++ new list(string ++ integer ++ new list(real))
      }
   body {
      wbp w;
      int i, j, n, base, dx, dy, warg = 0;
      XPoint points[MAXXOBJS];
      OptWindow(w);

#ifdef Graphics3D
      if (w->context->is_3D) {
         word num;
         tended struct descrip f;
         tended struct descrip d;

         /* create a list for function information */
         if (create3Dlisthdr(&f, "DrawPolygon", 4)!=Succeeded)
           fail;

         /* check if the argument is a list */
         if (is:list(argv[warg]))
            num = BlkD(argv[warg], List)->size;
         else {
            num = argc-warg;
            }
          /* Check the number of coordinates*/
          if (num%DIM3D(w)!=0 || num<3*DIM3D(w))
            runerr(146);

         if (cplist2realarray(&argv[warg], &d, 0, num, 0)!=Succeeded)
           runerr(305, argv[warg]);
         c_put(&f, &d);

         dlist_put(w, &f);

         /* buffer=on leaves the drawing to Refresh() */
         if (w->window->buffermode == IMMEDIATE3D)
            redraw3D(w);
         return f;
         }
      else
#endif                                  /* Graphics3D */
     {
      CheckArgMultiple(2);

      dx = w->context->dx;
      dy = w->context->dy;

      /*
       * To make a closed polygon, start with the *last* point.
       */
      CnvCShort(argv[argc - 2], points[0].x);
      CnvCShort(argv[argc - 1], points[0].y);
      points[0].x += dx;
      points[0].y += dy;

      /*
       * Now add all points from beginning to end, including last point again.
       */
      for(i = 0, j = 1; i < n; i++, j++) {
         base = warg + i * 2;
         if (j == MAXXOBJS) {
            drawlines(w, points, MAXXOBJS);
            points[0] = points[MAXXOBJS-1];
            j = 1;
            }
         CnvCShort(argv[base], points[j].x);
         CnvCShort(argv[base + 1], points[j].y);
         points[j].x += dx;
         points[j].y += dy;
         }
      drawlines(w, points, j);
      ReturnWindow;
       }
     }
end


/*
 * DrawRectangle(w, x1, y1, width1, height1, ..., xN, yN, widthN,heightN)
 */
"DrawRectangle(argv[]){1} - draw rectangle"

function{1} DrawRectangle(argv[argc])
   abstract {
      return file ++ record
      }
   body {
      wbp w;
      int i, j, r, warg = 0;
      XRectangle recs[MAXXOBJS];
      C_integer x, y, width, height;
#ifdef Graphics3D
      int n;
      int base=0;
      int is_texture=0;
      int texhandle;
#endif                                  /* Graphics3D */

      OptTexWindow(w);
#ifdef Graphics3D
      if (w->context->is_3D && w->context->overlay) {
         tended struct descrip f;
         if (overshape(w, argv + warg, argc - warg, "DrawRectangle", &f) != Succeeded)
            runerr(0);
         if (w->window->buffermode == IMMEDIATE3D)
            showdraw3d(w);
         return f;
         }
#endif                                  /* Graphics3D */

#ifdef Graphics3D
      if (is_texture) {
         base=warg;
         CheckArgMultiple(4);

         if (texhandle >= w->context->display->ntextures) runerr(101, argv[base]);
         for (; base < argc; base+=4){
             if (!cnv:C_integer(argv[base]  , x)) runerr(101, argv[base]);
             if (!cnv:C_integer(argv[base+1], y)) runerr(101, argv[base+1]);
             if (!cnv:C_integer(argv[base+2], width)) runerr(101, argv[base+2]);
             if (!cnv:C_integer(argv[base+3], height)) runerr(101, argv[base+3]);
             TexDrawRect(w, texhandle, x, y, width, height);
             }
         ReturnWindow;
         }
#endif                                  /* Graphics3D */
      j = 0;

      for (i = warg; i < argc || i == warg; i += 4) {
         r = rectargs(w, argc, argv, i, &x, &y, &width, &height);
         if (r >= 0)
            runerr(101, argv[r]);
         if (j == MAXXOBJS) {
            drawrectangles(w,recs,MAXXOBJS);
            j = 0;
            }
         RECX(recs[j]) = x;
         RECY(recs[j]) = y;
         RECWIDTH(recs[j]) = width;
         RECHEIGHT(recs[j]) = height;
         j++;
         }

      drawrectangles(w, recs, j);
      ReturnWindow;
      }
end

/*
 * DrawSegment(x11,y11,x12,y12,...,xN1,yN1,xN2,yN2)
 */
"DrawSegment(argv[]){1} - draw line segment"

function{1} DrawSegment(argv[argc])
   abstract {
      return file ++ new list(string ++ integer ++ new list(real))
      }
   body {
      wbp w;
      int i, j, n, warg = 0, dx, dy;
      XSegment segs[MAXXOBJS];
#ifdef Graphics3D
      C_integer x1, x2, y1, y2;
      int base=0;
      int is_texture=0;
      int texhandle;
#endif                                  /* Graphics3D */
      OptTexWindow(w);
#ifdef Graphics3D
      if (is_texture) {
         base=warg;
         CheckArgMultiple(4);
         if (texhandle >= w->context->display->ntextures) runerr(101, argv[base]);
         for (; base < argc; base+=4){
             if (!cnv:C_integer(argv[base]  , x1)) runerr(101, argv[base]);
             if (!cnv:C_integer(argv[base+1], y1)) runerr(101, argv[base+1]);
             if (!cnv:C_integer(argv[base+2], x2)) runerr(101, argv[base+2]);
             if (!cnv:C_integer(argv[base+3], y2)) runerr(101, argv[base+3]);
             TexDrawLine(w, texhandle, x1, y1, x2, y2);
             }
         ReturnWindow;
         }

      if (w->context->is_3D) {
         word num;
         tended struct descrip f;
         tended struct descrip d;

         /* create a list for function information */
         if (create3Dlisthdr(&f, "DrawSegment", 4)!=Succeeded)
           fail;

         /* check if the argument is a list */
         if (is:list(argv[warg]))
            num = BlkD(argv[warg], List)->size;
         else {
            num = argc-warg;
            }

          /* Check the number of coordinates*/
          if (num%(2*DIM3D(w)) != 0)
            runerr(146);

         if (cplist2realarray(&argv[warg], &d, 0, num, 0)!=Succeeded)
           runerr(305, argv[warg]);
         c_put(&f, &d);

         dlist_put(w, &f);

         /* buffer=on leaves the drawing to Refresh() */
         if (w->window->buffermode == IMMEDIATE3D)
            redraw3D(w);
         return f;
         }
       else
#endif                                  /* Graphics3D */
     {

      CheckArgMultiple(4);

      dx = w->context->dx;
      dy = w->context->dy;
      for(i=0, j=0; i < n; i++, j++) {
         int base = warg + i * 4;
         if (j == MAXXOBJS) {
            drawsegments(w, segs, MAXXOBJS);
            j = 0;
            }
         CnvCShort(argv[base], segs[j].x1);
         CnvCShort(argv[base + 1], segs[j].y1);
         CnvCShort(argv[base + 2], segs[j].x2);
         CnvCShort(argv[base + 3], segs[j].y2);
         segs[j].x1 += dx;
         segs[j].x2 += dx;
         segs[j].y1 += dy;
         segs[j].y2 += dy;
         }
      drawsegments(w, segs, j);
         }
      ReturnWindow;
      }
end

/*
 * DrawString(w, x1, y1, s1, ..., xN, yN, sN)
 */
"DrawString(argv[]){1} - draw text"

function{1} DrawString(argv[argc])
   abstract {
      return file ++ record
      }
   body {
      wbp w;
      int i, n, len, warg = 0;
      tended char *s;
      tended struct descrip f;
      tended struct b_record *rp;

      OptWindow(w);
#ifdef Graphics3D
      if (w->context->is_3D) {
         int j, nf, draw_code;
         double x, y, z;
         dptr constr = NULL;

         if (w->context->overlay) {
            if (overshape(w, argv + warg, argc - warg, "DrawString", &f)
                != Succeeded)
               runerr(0);
            if (w->window->buffermode == IMMEDIATE3D)
               showdraw3d(w);
            return f;
            }
         if (argc - warg < 3) fail;
         if (argc - warg == 3) runerr(103);

         if (!constr) {
            if (!(constr = rec_structor3d("gl_drawstring3d")))
              syserr("failed to create opengl record constructor");
            }
         nf = (int) ((struct b_proc *)BlkLoc(*constr))->nfields;

         if (!(cnv:C_double(argv[warg], x)))
             runerr(102, argv[warg]);
         if (!(cnv:C_double(argv[warg+1], y)))
             runerr(102, argv[warg+1]);
         if (!(cnv:C_double(argv[warg+2], z)))
            runerr(102, argv[warg+2]);
         if (!(cnv:C_string(argv[warg+3], s)))
            runerr(103, argv[warg+3]);
         if (w->window->buffermode == IMMEDIATE3D)
            drawstrng3d(w, x, y, z, s);

         /* create a record of the graphical object */

         Protect(rp = alcrecd(nf, BlkLoc(*constr)), runerr(0));
         f.dword = D_Record;
         f.vword.bptr = (union block *) rp;
         MakeStr("DrawString3d", 10, &(rp->fields[0]));

         draw_code = si_s2i(redraw3Dnames, "DrawString3d");
         if (draw_code == -1)
            fail;
         MakeInt(draw_code, &(rp->fields[1]));

         for(j = warg; j < warg + 3; j++)
            rp->fields[2 + j - warg] = argv[j];
         MakeStr(s, strlen(s), &(rp->fields[5]));
         dlist_put(w, &f);

         /* buffer=on leaves the drawing to Refresh() */
         if (w->window->buffermode == IMMEDIATE3D)
            showdraw3d(w);
         return f;
         }
      else
#endif                      /* Graphics3D */
        {
      CheckArgMultiple(3);

      for(i=0; i < n; i++) {
         C_integer x, y;
         int base = warg + i * 3;
         CnvCInteger(argv[base], x);
         CnvCInteger(argv[base + 1], y);
         x += w->context->dx;
         y += w->context->dy;
         CnvTmpString(argv[base + 2], argv[base + 2]);
         s = StrLoc(argv[base + 2]);
         len = StrLen(argv[base + 2]);
         drawstrng(w, x, y, s, len);
         }
      ReturnWindow;
      }
      }
end


"EraseArea(w,x,y,width,height) - clear an area of the window"

function{1} EraseArea(argv[argc])
   abstract {
      return file
      }
   body {
      wbp w;
      int warg = 0, i, r;
      C_integer x, y, width, height;
#ifdef Graphics3D
      wcp wc=NULL;
      int n;
      int base=0;
      int is_texture=0;
      int texhandle;
#endif                                  /* Graphics3D */

      OptTexWindow(w);

#ifdef Graphics3D
      wc = w->context;
      if (is_texture) {
         base=warg;
         CheckArgMultiple(4);
         if (texhandle >= wc->display->ntextures) runerr(102, argv[base]);
         for (; base < argc; base+=4){
             if (!cnv:C_integer(argv[base]  , x)) runerr(101, argv[base]);
             if (!cnv:C_integer(argv[base+1], y)) runerr(101, argv[base+1]);
             if (!cnv:C_integer(argv[base+2], width)) runerr(101, argv[base+2]);
             if (!cnv:C_integer(argv[base+3], height)) runerr(101, argv[base+3]);
             TexFillRect(w, texhandle, x, y, width, height, 0);
             }
         ReturnWindow;
         }

      if (wc->is_3D) {
         if(create_display_list(w, 40000) == Failed)
            runerr(0);
         /* what is drawn next, now and in each redraw, starts from here */
         reset_3dattrs(w);
         w->window->start3d = wc->a3d;

#if HAVE_LIBGL
         /* need to free selectionnamelist entries here */
         w->window->selectionnamecount=0;
#endif                                  /* HAVE_LIBGL */
         makecurrent(w);
         erasetocolor(RED(wc->bg), GREEN(wc->bg), BLUE(wc->bg));
         if (w->window->buffermode == IMMEDIATE3D)
            swapbuffers(w, 0);
         ReturnWindow;
         }
#endif                                  /* Graphics3D */

      for (i = warg; i < argc || i == warg; i += 4) {
         r = rectargs(w, argc, argv, i, &x, &y, &width, &height);
         if (r >= 0)
            runerr(101, argv[r]);
         eraseArea(w, x, y, width, height);
         }

      ReturnWindow;
      }
end


"Event(w) - return an event from a window"

function{1} Event(argv[argc])
   abstract {
      return string ++ integer
      }
   body {
      wbp w;
      C_integer i, t;
      tended struct descrip d;
      int warg = 0, closed;
      if (argc>warg && is:file(argv[warg])) {
         d = argv[warg++];
         }
      else {
         d = kywd_xwin[XKey_Window];
         }
      if (is:null(d) || ((BlkD(d,File)->status & Fs_Window) == 0))
         runerr(140,d);
      if ((BlkD(d,File)->status & (Fs_Read|Fs_Write)) == 0)
         runerr(142,d);
      w = BlkLoc(d)->File.fd.wb;
#ifdef ConsoleWindow
      checkOpenConsole((FILE *)w, NULL);
#endif                                  /* ConsoleWindow */
      if (ISCLOSED(w) && BlkD(w->window->listp,List)->size == 0)
         runerr(142,d);
      if (argc - warg < 1)
         t = -1;
      else
         CnvCInteger(argv[warg], t)
#ifdef MSWindows
      if (EVQUEEMPTY(w->window))
         SetFocus(w->window->win);
#endif                                  /* MSWindows */
      d = nulldesc;
      hold_binding(w);          /* another thread may close w meanwhile */
      i = wgetevent(w, &d, t);
      closed = (i == 0 && is:integer(d) && IntVal(d) == WINDOWCLOSED &&
                !(w->window->inputmask & WindowClosureMask));
      if (i != 0)
         free_binding(w);
      if (i == -3) {
         if (t < 0) {
            /* Something's wrong, but what?  */
            runerr(-1);
            }
         fail;
         }
      if (i == 0) {
         tended struct descrip evwin;
         if (is:file(kywd_xwin[XKey_Window]) &&
               w == BlkD(kywd_xwin[XKey_Window],File)->fd.wb)
            evwin = kywd_xwin[XKey_Window];
         else
            evwin = argv[warg-1];
         set_lasteventwin(&evwin);
         /* closed, don't accept more I/O on it */
#ifdef MSWindows
         if (closed)
            BlkLoc(evwin)->File.status &= ~(Fs_Read|Fs_Write);
#else                                   /* MSWindows */
         /* nor will close(), so let go of the window here */
         if (closed && release_window(&evwin))
            free_binding(w);
#endif                                  /* MSWindows */
         free_binding(w);               /* not held any more */
         return d;
         }
      else if (i == -1)
         runerr(141);
      else
         runerr(143);
      }
end


"Fg(w,s) - foreground color"

function{0,1} Fg(argv[argc])
   abstract {
      return string
      }
   body {
      wbp w;
      char sbuf1[MaxCvtLen];
      int len;
      tended char *tmp;
      int warg = 0;
#ifdef Graphics3D
      int is_texture=0;
      int texhandle;
#endif                                  /* Graphics3D */
      OptTexWindow(w);
#ifdef Graphics3D
      if (is_texture) {
         warg=1;
         (void) texhandle;  /* silence "not used" compiler warning */
         }
#endif                                  /* Graphics3D */
      /*
       * If there is a (non-window) argument we are setting by
       *  either a mutable color (negative int) or a string name.
       */
      if (argc - warg > 0) {
          if (is:integer(argv[warg])) {        /* mutable color or packed RGB */
            if (isetfg(w, IntVal(argv[warg])) == Failed) fail;
            }
          else {
            if (!cnv:C_string(argv[warg], tmp))
               runerr(103,argv[warg]);
#ifdef Graphics3D
            if (w->context->is_3D) {
             /* set the material properties */
             if(setmaterials(w, tmp) == Failed) fail;
            }
            else
#endif
             if(setfg(w, tmp) == Failed) fail;
          }

      }

      /*
       * In any case, this function returns the current foreground color.
       */

      getfg(w, sbuf1);

#ifdef Graphics3D
      if (w->context->is_3D)
         getmaterials(w, sbuf1);
#endif
      len = strlen(sbuf1);
      Protect(tmp = alcstr(sbuf1, len), runerr(0));
      return string(len, tmp);
      }
end

/*
 * FillArc(w, x1, y1, width1, height1, angle11, angle21,...)
 */
"FillArc(argv[]){1} - fill arc"

function{1} FillArc(argv[argc])
   abstract {
      return file ++ record
      }
   body {
      wbp w;
      int i, j, r, warg = 0;
      XArc arcs[MAXXOBJS];
      C_integer x, y, width, height;
      double a1, a2;

      OptWindow(w);
#ifdef Graphics3D
      if (w->context->is_3D && w->context->overlay) {
         tended struct descrip f;
         if (overshape(w, argv + warg, argc - warg, "FillArc", &f) != Succeeded)
            runerr(0);
         if (w->window->buffermode == IMMEDIATE3D)
            showdraw3d(w);
         return f;
         }
#endif                                  /* Graphics3D */
      j = 0;
      for (i = warg; i < argc || i == warg; i += 6) {
         if (j == MAXXOBJS) {
            fillarcs(w, arcs, MAXXOBJS);
            j = 0;
            }
         r = rectargs(w, argc, argv, i, &x, &y, &width, &height);
         if (r >= 0)
            runerr(101, argv[r]);

         arcs[j].x = x;
         arcs[j].y = y;
         ARCWIDTH(arcs[j]) = width;
         ARCHEIGHT(arcs[j]) = height;

         if (i + 4 >= argc || is:null(argv[i + 4])) {
            a1 = 0.0;
            }
         else {
            if (!cnv:C_double(argv[i + 4], a1))
               runerr(102, argv[i + 4]);
            if (a1 >= 0.0)
               a1 = fmod(a1, 2 * Pi);
            else
               a1 = -fmod(-a1, 2 * Pi);
            }
         if (i + 5 >= argc || is:null(argv[i + 5]))
            a2 = 2 * Pi;
         else {
            if (!cnv:C_double(argv[i + 5], a2))
               runerr(102, argv[i + 5]);
            if (fabs(a2) > 3 * Pi)
               runerr(101, argv[i + 5]);
            }
         if (fabs(a2) >= 2 * Pi) {
            a2 = 2 * Pi;
            }
         else {
            if (a2 < 0.0) {
               a1 += a2;
               a2 = fabs(a2);
               }
            }
         arcs[j].angle2 = EXTENT(a2);
         if (a1 < 0.0)
            a1 = 2 * Pi - fmod(fabs(a1), 2 * Pi);
         else
           a1 = fmod(a1, 2 * Pi);
         arcs[j].angle1 = ANGLE(a1);

         j++;
         }

      fillarcs(w, arcs, j);
      ReturnWindow;
      }
end

/*
 * FillCircle(w, x1, y1, r1, angle11, angle21, ...)
 */
"FillCircle(argv[]){1} - draw filled circle"

function{1} FillCircle(argv[argc])
   abstract {
      return file ++ record
      }
   body {
      wbp w;
      int warg = 0, r;

      OptWindow(w);
#ifdef Graphics3D
      if (w->context->is_3D && w->context->overlay) {
         tended struct descrip f;
         if (overshape(w, argv + warg, argc - warg, "FillCircle", &f) != Succeeded)
            runerr(0);
         if (w->window->buffermode == IMMEDIATE3D)
            showdraw3d(w);
         return f;
         }
#endif                                  /* Graphics3D */
      r = docircles(w, argc - warg, argv + warg, 1);
      if (r < 0)
         ReturnWindow;
      else if (r >= argc - warg)
         runerr(146);
      else
         runerr(102, argv[warg + r]);
      }
end

/*
 * FillPolygon(w, x1, y1, ...xN, yN)
 */
"FillPolygon(argv[]){1} - fill polygon"

function{1} FillPolygon(argv[argc])
   abstract {
      return file ++ new list(string ++ integer ++ new list(real))
      }
   body {
      wbp w;
      int i, n, warg = 0;
      XPoint *points;
      int dx, dy;
      OptWindow(w);

#ifdef Graphics3D
      if (w->context->is_3D) {
         tended struct descrip f;
         tended struct descrip d;
         tended struct b_realarray *ap;
         int num;

         /* create a list to store function information */
         if (create3Dlisthdr(&f, "FillPolygon", 4)!=Succeeded)
            fail;

         /* check if the argument is a list */
         if (is:list(argv[warg])) {
            num = BlkD(argv[warg], List)->size;
            }
         else {
            num = argc-warg;
            }

         /* Check the number of coordinates*/
         if (num%DIM3D(w) != 0 || num<DIM3D(w)*3)
            runerr(146);

         if (cplist2realarray(&argv[warg], &d, 0, num, 0)!=Succeeded)
            runerr(305, argv[warg]);
         ap = (struct b_realarray *) BlkD(d, List)->listhead;
         c_put(&f, &d);

         /* draw polygons */
         dlist_put(w, &f);

         /*CheckArgMultiple(DIM3D(w));*/
         if (w->window->buffermode) {
            if (!w->context->overlay)
               drawpoly(w, ap->a, num, U3D_POLYGON, DIM3D(w));
            showdraw3d(w);
            }
         return f;
         }
      else
#endif                                  /* Graphics3D */
      {
      CheckArgMultiple(2);

      /*
       * Allocate space for all the points in a contiguous array,
       * because a FillPolygon must be performed in a single call.
       */
      n = argc>>1;
      Protect(points = (XPoint *)malloc(sizeof(XPoint) * n), runerr(305));
      dx = w->context->dx;
      dy = w->context->dy;
      for(i=0; i < n; i++) {
         int base = warg + i * 2;
         CnvCShort(argv[base], points[i].x);
         CnvCShort(argv[base + 1], points[i].y);
         points[i].x += dx;
         points[i].y += dy;
         }
      fillpolygon(w, points, n);
      free(points);
      ReturnWindow;
       }
      }

end

/*
 * FillRectangle(w, x1, y1, width1, height1,...,xN, yN, widthN, heightN)
 */
"FillRectangle(argv[]){1} - draw filled rectangle"

function{1} FillRectangle(argv[argc])
   abstract {
      return file ++ record
      }
   body {
      wbp w;
      int i, j, r, warg = 0;
      XRectangle recs[MAXXOBJS];
      C_integer x, y, width, height;
#ifdef Graphics3D
      int n;
      int base=0;
      int is_texture=0;
      int texhandle;
#endif                                  /* Graphics3D */

      OptTexWindow(w);
#ifdef Graphics3D
      if (w->context->is_3D && w->context->overlay) {
         tended struct descrip f;
         if (overshape(w, argv + warg, argc - warg, "FillRectangle", &f) != Succeeded)
            runerr(0);
         if (w->window->buffermode == IMMEDIATE3D)
            showdraw3d(w);
         return f;
         }
#endif                                  /* Graphics3D */

#ifdef Graphics3D
      if (is_texture) {
         base=warg;
         CheckArgMultiple(4);

         if (texhandle >= w->context->display->ntextures) runerr(101, argv[base]);
         for (; base < argc; base+=4){
             if (!cnv:C_integer(argv[base]  , x)) runerr(101, argv[base]);
             if (!cnv:C_integer(argv[base+1], y)) runerr(101, argv[base+1]);
             if (!cnv:C_integer(argv[base+2], width)) runerr(101, argv[base+2]);
             if (!cnv:C_integer(argv[base+3], height)) runerr(101, argv[base+3]);
             TexFillRect(w, texhandle, x, y, width, height, 1);
             }

         ReturnWindow;
         }
#endif                                  /* Graphics3D */

      j = 0;

      for (i = warg; i < argc || i == warg; i += 4) {
         r = rectargs(w, argc, argv, i, &x, &y, &width, &height);
         if (r >= 0)
            runerr(101, argv[r]);
         if (j == MAXXOBJS) {
            fillrectangles(w,recs,MAXXOBJS);
            j = 0;
            }
         RECX(recs[j]) = x;
         RECY(recs[j]) = y;
         RECWIDTH(recs[j]) = width;
         RECHEIGHT(recs[j]) = height;
         j++;
         }

      fillrectangles(w, recs, j);
      ReturnWindow;
      }
end



"Font(w,s) - get/set font"

function{0,1} Font(argv[argc])
   abstract {
      return string
      }
   body {
      tended char *tmp;
      int len;
      wbp w;
      int warg = 0;
      char buf[MaxCvtLen];

      OptWindow(w);

      if (warg < argc) {
         if (!cnv:C_string(argv[warg],tmp))
            runerr(103,argv[warg]);
         if (setfont(w,&tmp) == Failed) fail;
         }
      getfntnam(w, buf, sizeof buf);
      len = strlen(buf);
      Protect(tmp = alcstr(buf, len), runerr(0));
      return string(len,tmp);
      }
end


"FreeColor(argv[]) - free colors"

function{1} FreeColor(argv[argc])
   abstract {
      return file
      }
   body {
      wbp w;
      int warg = 0;
      int i;
      C_integer n;
      tended char *s;

      OptWindow(w);
      if (argc - warg == 0) runerr(103);

      for (i = warg; i < argc; i++) {
         if (is:integer(argv[i])) {
            CnvCInteger(argv[i], n)
            if (n < 0)
               free_mutable(w, n);
         }
         else {
            if (!cnv:C_string(argv[i], s))
               runerr(103,argv[i]);
            freecolor(w, s);
            }
         }

      ReturnWindow;
      }

end


"GotoRC(w,r,c) - move cursor to a particular text row and column"

function{1} GotoRC(argv[argc])
   abstract {
      return file
      }
   body {
      C_integer r, c;
      wbp w;
      int warg = 0;
      OptWindow(w);

      if (argc - warg < 1)
         r = 1;
      else
         CnvCInteger(argv[warg], r)
      if (argc - warg < 2)
         c = 1;
      else
         CnvCInteger(argv[warg + 1], c)

      gotorc(w,r,c);

      ReturnWindow;
      }
end


"GotoXY(w,x,y) - move cursor to a particular pixel location"

function{1} GotoXY(argv[argc])
   abstract {
      return file
      }
   body {
      wbp w;
      C_integer x, y;
      int warg = 0;
      OptWindow(w);

      if (argc - warg < 1)
         x = 0;
      else
         CnvCInteger(argv[warg], x)
      if (argc - warg < 2)
         y = 0;
      else
         CnvCInteger(argv[warg + 1], y)

      gotoxy(w, x, y);

      ReturnWindow;
      }
end


"KeyPressed(w, k) - succeed if the key k is held down; without k generate"
" the names of the keys that are."

function{*} KeyPressed(argv[argc])
   abstract {
      return string
      }
   body {
      wbp w;
      int warg = 0, i, n;
      int keys[MAXKEYSDOWN];
      tended char *s;
      tended struct descrip k, d;
      OptWindow(w);

      if (argc > warg + 1)
         runerr(146, argv[warg + 1]);
      k = nulldesc;
      if (argc > warg && !is:null(argv[warg])) {
         if (!cnv:string(argv[warg], k))
            runerr(103, argv[warg]);
         if (!key_canonical(&k))
            runerr(205, argv[warg]);
         }
      pollevent();
      n = keys_down(w, keys, MAXKEYSDOWN);
      for (i = 0; i < n; i++) {
         key_name(keys[i], &d);
         if (is:null(k)) {
            suspend d;
            }
         else if (StrLen(d) == StrLen(k) &&
                  !memcmp(StrLoc(d), StrLoc(k), StrLen(k)))
            return d;
         }
      fail;
      }
end


"Lower(w) - lower w to the bottom of the window stack"

function{1} Lower(argv[argc])
   abstract {
      return file
      }
   body {
      wbp w;
      int warg = 0;
      OptWindow(w);
      lowerWindow(w);
      ReturnWindow;
      }
end


"NewColor(w,s) - allocate an entry in the color map"

function{0,1} NewColor(argv[argc])
   abstract {
      return integer
      }
   body {
      wbp w;
      int rv;
      int warg = 0;
      OptWindow(w);

      if (mutable_color(w, argv+warg, argc-warg, &rv) == Failed) fail;
      return C_integer rv;
      }
end



"PaletteChars(w,p) - return the characters forming keys to palette p"

function{0,1} PaletteChars(argv[argc])
   abstract {
      return string
      }
   body {
      int n, warg;
      extern char c1list[], c2list[], c3list[], c4list[];

      if (is:file(argv[0]) && (BlkD(argv[0],File)->status & Fs_Window))
         warg = 1;
      else
         warg = 0;              /* window not required */
      if (argc - warg < 1)
         n = 1;
      else
         n = palnum(&argv[warg]);
      switch (n) {
         case -1:  runerr(103, argv[warg]);             /* not a string */
         case  0:  fail;                                /* unrecognized */
         case  1:  return string(90, c1list);                   /* c1 */
         case  2:  return string(9, c2list);                    /* c2 */
         case  3:  return string(31, c3list);                   /* c3 */
         case  4:  return string(73, c4list);                   /* c4 */
         case  5:  return string(141, (char *)allchars);        /* c5 */
         case  6:  return string(241, (char *)allchars);        /* c6 */
         default:                                       /* gn */
            if (n >= -64)
               return string(-n, c4list);
            else
               return string(-n, (char *)allchars);
         }
      fail; /* NOTREACHED */ /* avoid spurious rtt warning message */
      }
end


"PaletteColor(w,p,s) - return color of key s in palette p"

function{0,1} PaletteColor(argv[argc])
   abstract {
      return string
      }
   body {
      int p, warg, len;
      char tmp[24];
      tended char *s;
      struct palentry *e;
      tended struct descrip d;

      if (is:file(argv[0]) && (BlkD(argv[0],File)->status & Fs_Window))
         warg = 1;
      else
         warg = 0;                      /* window not required */
      if (argc - warg < 2)
         runerr(103);
      p = palnum(&argv[warg]);
      if (p == -1)
         runerr(103, argv[warg]);
      if (p == 0)
         fail;
      if (!cnv:tmp_string(argv[warg + 1], d))
         runerr(103, argv[warg + 1]);
      if (StrLen(d) != 1)
         runerr(205, d);
      e = palsetup(p);
      if (e == NULL)
         runerr(305);
      e += *StrLoc(d) & 0xFF;
      if (!e->valid)
         fail;
      sprintf(tmp, "%ld,%ld,%ld", e->clr.red, e->clr.green, e->clr.blue);
      len = strlen(tmp);
      Protect(s = alcstr(tmp, len), runerr(306));
      return string(len, s);
      }
end


"PaletteKey(w,p,s) - return key of closest color to s in palette p"

function{0,1} PaletteKey(argv[argc])
   abstract {
      return string
      }
   body {
      wbp w;
      int warg = 0, p;
      C_integer n;
      tended char *s;
      char mname[6+MAXCOLORNAME], *spec;
      long r, g, b, a;

      if (is:file(argv[0]) && (BlkD(argv[0],File)->status & Fs_Window)) {
         w = BlkLoc(argv[0])->File.fd.wb;       /* explicit window */
         warg = 1;
         }
      else if (is:file(kywd_xwin[XKey_Window]) &&
            (BlkD(kywd_xwin[XKey_Window],File)->status & Fs_Window))
         w = BlkLoc(kywd_xwin[XKey_Window])->File.fd.wb;        /* &window */
      else
         w = NULL;                      /* no window (but proceed anyway) */

      if (argc - warg < 2)
         runerr(103);
      p = palnum(&argv[warg]);
      if (p == -1)
         runerr(103, argv[warg]);
      if (p == 0)
         fail;

      if (cnv:C_integer(argv[warg + 1], n)) {
         if (w == NULL || get_mutable_name(w, n, mname, sizeof mname) == Failed)
            fail;
         spec = mname;
         }
      else if (!cnv:C_string(argv[warg + 1], s))
         runerr(103, argv[warg + 1]);
      else
         spec = s;

      if (parsecolor(w, spec, &r, &g, &b, &a) == Succeeded)
         return string(1, rgbkey(p, r / 65535.0, g / 65535.0, b / 65535.0));
      else
         fail;
      }
end


"Pattern(w,s) - sets the context fill pattern by string name"

function{1} Pattern(argv[argc])
   abstract {
      return file
      }
   body {
      int warg = 0;
      wbp w;
      OptWindow(w);

      if (argc - warg == 0)
         runerr(103, nulldesc);

      if (! cnv:string(argv[warg], argv[warg]))
         runerr(103, nulldesc);

      switch (SetPattern(w, StrLoc(argv[warg]), StrLen(argv[warg]))) {
         case RunError:
            runerr(0, argv[warg]);
         case Failed:
            fail;
         }

      ReturnWindow;
      }
end


"Pending(w,x[]) - produce a list of events pending on window"

function{0,1} Pending(argv[argc])
   abstract {
      return list
      }
   body {
      wbp w;
      int warg = 0;
      wsp ws;
      int isclosed = 0;

      /* not using OptWindow() macro here since Pending() does no I/O */

      if (argc>warg && is:file(argv[warg])) {
         if ((BlkD(argv[warg],File)->status & Fs_Window) == 0)
            runerr(140,argv[warg]);
         /* a closed window value has no window any more */
         if ((BlkD(argv[warg],File)->status & (Fs_Read|Fs_Write)) == 0)
            fail;

         w = BlkD(argv[warg],File)->fd.wb;
#ifdef ConsoleWindow
         checkOpenConsole((FILE *)w, NULL);
#endif                                  /* ConsoleWindow */
         if (ISCLOSED(w))
            isclosed = 1;
         warg++;
         }
      else {
         if (!(is:file(kywd_xwin[XKey_Window]) &&
              (BlkD(kywd_xwin[XKey_Window],File)->status & Fs_Window)))
            runerr(140,kywd_xwin[XKey_Window]);
         if ((BlkD(kywd_xwin[XKey_Window],File)->status& (Fs_Read|Fs_Write))==0)
            fail;
         w = BlkLoc(kywd_xwin[XKey_Window])->File.fd.wb;
         if (ISCLOSED(w))
            isclosed = 1;
         }

      ws = w->window;
      if (isclosed == 0)
         wsync(w);

      /*
       * put additional arguments to Pending on the pending list in
       * guaranteed consecutive order.
       */
      if (warg < argc)
         evq_put(ws, &argv[warg], argc - warg);

      /*
       * retrieve any events that might be relevant before returning the
       * pending queue.
       */
      switch (pollevent()) {
         case -1: runerr(141);
         case 0: fail;
         }
      return ws->listp;
      }
end



"Pixel(w,x,y,width,height) - produce the contents of some pixels"

function{3} Pixel(argv[argc])
   abstract {
      return integer ++ string
      }
   body {
      struct imgmem imem;
      C_integer x, y, width, height;
      wbp w;
      int warg = 0, slen, r;
      tended struct descrip lastval;
      char strout[50];
      OptWindow(w);

      r = rectargs(w, argc, argv, warg, &x, &y, &width, &height);
      if (r >= 0)
         runerr(101, argv[r]);

      {
      int i, j;
      long rv;
      wsp ws = w->window;

#ifndef max
#define max(x,y) (((x)<(y))?(y):(x))
#define min(x,y) (((x)>(y))?(y):(x))
#endif

      imem.x = max(x,0);
      imem.y = max(y,0);
      imem.width = min(width, (int)ws->width - imem.x);
      imem.height = min(height, (int)ws->height - imem.y);

      if (getpixel_init(w, &imem) == Failed) fail;

      lastval = emptystr;

      for (j=y; j < y + height; j++) {
         for (i=x; i < x + width; i++) {
            getpixel(w, i, j, &rv, strout, &imem);

            slen = strlen(strout);
            if (rv >= 0) {
               if (slen != StrLen(lastval) ||
                     strncmp(strout, StrLoc(lastval), slen)) {
                  Protect((StrLoc(lastval) = alcstr(strout, slen)), runerr(0));
                  SetStrLen(lastval, slen);
                  }
#if COMPILER
               suspend lastval;                /* memory leak on vanquish */
#else                                    /* COMPILER */
               /*
                * suspend, but free up imem if vanquished; RTL workaround.
                * Needs implementing under the compiler iconc.
                */
               {
               int signal;
               r_args[0] = lastval;
#ifdef TSTATARG
               if ((signal = interp(G_Fsusp, r_args, CURTSTATARG)) != A_Resume) {
#else                                                /* TSTATARG */
               if ((signal = interp(G_Fsusp, r_args)) != A_Resume) {
#endif                                                /* TSTATARG */
                  tend = r_tend.previous;
                  getpixel_term(w, &imem);
                  VanquishReturn(signal);
                  }
               }
#endif                                    /* COMPILER */
               }
            else {
#if COMPILER
               suspend C_integer rv;        /* memory leak on vanquish */
#else                                    /* COMPILER */
               int signal;
               /*
                * suspend, but free up imem if vanquished; RTL workaround
                * Needs implementing under the compiler.
                */
               r_args[0].dword = D_Integer;
               r_args[0].vword.integr = rv;
#ifdef TSTATARG
               if ((signal = interp(G_Fsusp, r_args, CURTSTATARG)) != A_Resume) {
#else                                                /* TSTATARG */
               if ((signal = interp(G_Fsusp, r_args)) != A_Resume) {
#endif                                                /* TSTATARG */
                  tend = r_tend.previous;
                  getpixel_term(w, &imem);
                  VanquishReturn(signal);
                  }
#endif                                    /* COMPILER */
               }
            }
         }
      getpixel_term(w, &imem);
      fail;
      }
      }
end


"QueryPointer(w) - produce mouse position"

function{0,2} QueryPointer(w)

   declare {
      XPoint xp;
      }
   abstract {
      return integer
      }
   body {
      CURTSTATVAR();
      pollevent();
      if (is:null(w)) {
         query_rootpointer(&xp);
         }
      else {
         if (!is:file(w) || !(BlkD(w,File)->status & Fs_Window))
            runerr(140, w);
         query_pointer(BlkLoc(w)->File.fd.wb, &xp);
         }
      suspend C_integer xp.x;
      suspend C_integer xp.y;
      fail;
      }
end


"Raise(w) - raise w to the top of the window stack"

function{1} Raise(argv[argc])
   abstract {
      return file
      }
   body {
      wbp w;
      int warg = 0;
      OptWindow(w);
      raiseWindow(w);
      ReturnWindow;
      }
end


"ReadImage(w, s, x, y, p) - load image file"

function{0,1} ReadImage(argv[argc])
   abstract {
      return integer
      }
   body {
      wbp w;
      char filename[MaxFileName + 1];
      tended char *tmp;
      int status, warg = 0;
      C_integer x, y;
      int p, r;
      struct imgdata imd;
#ifdef Graphics3D
      int is_texture=0;
      int texhandle = 0;
#endif                                  /* Graphics3D */
      OptTexWindow(w);

#ifdef Graphics3D
      if (is_texture){
         warg=1;
         imd.format = UCOLOR_RGB;
         imd.is_bottom_up = 0;
         }
      else
#endif                                  /* Graphics3D */
      {
#ifdef MSWindows
         imd.format = UCOLOR_BGR;
#else                                   /* MSWindows */
         imd.format = UCOLOR_RGB;
#endif                                  /* MSWindows */
         imd.is_bottom_up = 0;
      }

      if (argc - warg == 0)
         runerr(103,nulldesc);
      if (!cnv:C_string(argv[warg], tmp))
         runerr(103,argv[warg]);

      /*
       * x and y must be integers; they default to the upper left pixel.
       */
      if (argc - warg < 2)
         x = -w->context->dx;
      else if (!def:C_integer(argv[warg+1], -w->context->dx, x))
         runerr(101, argv[warg+1]);

      if (argc - warg < 3)
         y = -w->context->dy;
      else if (!def:C_integer(argv[warg+2], -w->context->dy, y))
         runerr(101, argv[warg+2]);

      /*
       * p is an optional palette name.
       */
      if (argc - warg < 4 || is:null(argv[warg+3])) p = 0;
      else {
         p = palnum(&argv[warg+3]);
         if (p == -1)
            runerr(103, argv[warg+3]);
         if (p == 0)
            fail;
         }

      x += w->context->dx;
      y += w->context->dy;
      strncpy(filename, tmp, MaxFileName);   /* copy to loc that won't move*/
      filename[MaxFileName] = '\0';


      /*
       * First try to read as one of the supported image file formats.
       * If that doesn't work, try platform-dependent image reading code.
       */
      r = readImage(filename, 0, &imd);
      if (r == Succeeded && p && coerceimg(w, &imd, p) != Succeeded) {
         free((pointer)imd.paltbl);
         free((pointer)imd.data);
         runerr(305);
         }
      if (r == Succeeded) {

#ifdef Graphics3D
         if (is_texture) {
            if (p)                      /* palette colors are linear */
               gldisplaypal(w, imd.paltbl);
            if (texhandle >= w->context->display->ntextures)
               r = RunError;
            else
               r = TexReadImage(w, texhandle, x, y, &imd);
            free((pointer)imd.paltbl);
            free((pointer)imd.data);
            if (r == RunError)
               runerr(102, argv[warg]);
            if (r != Succeeded)
               fail;
            return nulldesc;
            }
#endif                                  /* Graphics3D */

         /*
          * Show a color table from the file as given.  An image coerced
          * to palette p has the palette's (linear) colors instead.
          */
         if (imd.paltbl && p == 0) {
            int ix = x, iy = y;
            if (imgtorgb(w, &ix, &iy, &imd) == Succeeded) {
               x = ix;
               y = iy;
               }
            else
               linearpal(w, imd.paltbl);
            }
         if (imd.width > 0)
            status = strimage(w, x, y, imd.width, imd.height, imd.paltbl,
                           imd.data, (word)imd.width * (word)imd.height, 0);
         else
            status = 0;
         if (status < 0)
            r = RunError;
         free((pointer)imd.paltbl);
         free((pointer)imd.data);
         }
      else if (r == Failed)
         r = readimage(w, filename, x, y, &status);
      if (r == RunError)
         runerr(305);
      if (r == Failed)
         fail;
      if (status == 0)
         return nulldesc;
      else
         return C_integer (word)status;
      }
end



"WSync(w) - synchronize with server"

function{1} WSync(w)
   abstract {
      return file++null
      }
   body {
#if !NT
      wbp _w_;

      if (is:null(w)) {
         _w_ = NULL;
         }
      else if (!is:file(w)) runerr(140,w);
      else {
         if (!(BlkD(w,File)->status & Fs_Window))
            runerr(140,w);
         _w_ = BlkLoc(w)->File.fd.wb;
         }

#ifdef SDLGraphics
      sdl_wsync(_w_);
#else                                   /* SDLGraphics */
      wsync(_w_);
#endif                                  /* SDLGraphics */
#endif
      pollevent();
      return w;
      }
end


"TextWidth(w,s) - compute text pixel width"

function{0,1} TextWidth(argv[argc])
   abstract {
      return integer
      }
   body {
      wbp w;
      int warg=0;
      C_integer i;
      OptWindow(w);

      if (warg == argc) runerr(103,nulldesc);
      else if (!cnv:tmp_string(argv[warg],argv[warg]))
         runerr(103,argv[warg]);

#ifdef Graphics3D
      if (w->context->is_3D && w->context->overlay) {
         double width, ascent, descent;
         tended char *s;
         if (!cnv:C_string(argv[warg], s))
            runerr(103, argv[warg]);
         if (overtext(w, s, &width, &ascent, &descent) != Succeeded)
            fail;
         i = (C_integer)ceil(width);
         return C_integer i;
         }
#endif                                  /* Graphics3D */
      i = TEXTWIDTH(w, StrLoc(argv[warg]), StrLen(argv[warg]));
      return C_integer i;
      }
end


"Touches(w) - generate the fingers that are down in window w, as records."

function{*} Touches(argv[argc])
   abstract {
      return any_value
      }
   body {
      wbp w;
      int warg = 0;
      tended struct descrip l, d;
      OptWindow(w);

      if (argc > warg)
         runerr(146, argv[warg]);
      pollevent();
      if (touch_list(w, &l) != Succeeded)
         runerr(0);
      while (c_get(BlkD(l,List), &d))
         suspend d;
      fail;
      }
end


"Uncouple(w) - uncouple window"

function{1} Uncouple(w)
   abstract {
      return file
      }
   body {
      wbp _w_;
      if (!is:file(w)) runerr(140,w);
      if ((BlkD(w,File)->status & Fs_Window) == 0) runerr(140,w);
      if ((BlkLoc(w)->File.status & (Fs_Read|Fs_Write)) == 0) runerr(142,w);
      _w_ = BlkLoc(w)->File.fd.wb;
      if (release_window(&w))           /* no longer open for read/write */
         free_binding(_w_);
      return w;
      }
end

"WAttrib(argv[]) - read/write window attributes"

function{*} WAttrib(argv[argc])
   abstract {
      return file++string++integer
      }
   body {
      wbp w, wsave;
      word n;
      tended struct descrip sbuf, sbuf2 = nulldesc;
      char answer[4096];
      int  pass, config = 0, warg = 0;
#ifdef Graphics3D
      int is_texture = 0;
      int texhandle = 0;
      int rv, held;
      wbp relit = NULL;         /* its lights changed, redraw it once */
#endif                                  /* Graphics3D */
      OptTexWindow(w);

      wsave = w;
      /*
       * Loop through the arguments.
       */

      for (pass = 1; pass <= 2; pass++) {
         w = wsave;
         if (config && pass == 2) {
            if (do_config(w, config) == Failed) fail;
            }
         for (n = warg; n < argc; n++) {
            if (is:file(argv[n])) {/* Current argument is a file */
               /*
                * Switch the current file to the file named by the
                *  current argument providing it is a file.  argv[n]
                *  is made to be a empty string to avoid a special case.
                */
               if (!(BlkD(argv[n],File)->status & Fs_Window))
                  runerr(140,argv[n]);
               w = BlkLoc(argv[n])->File.fd.wb;
               if (config && pass == 2) {
                  if (do_config(w, config) == Failed) fail;
                  }
               }
            else {      /* Current argument should be a string */
               /*
                * In pass 1, a null argument is an error; failed attribute
                *  assignments are turned into null descriptors for pass 2
                *  and are ignored.
                */
               if (is:null(argv[n])) {
                  if (pass == 2)
                     continue;
                  else runerr(109, argv[n]);
                  }
               /*
                * If its an integer or real, it can't be a valid attribute.
                */
               if (is:integer(argv[n]) || is:real(argv[n]))
                  runerr(145, argv[n]);
               /*
                * Convert the argument to a string
                */
               if (!cnv:tmp_string(argv[n], sbuf)) /* sbuf not allocated */
                  runerr(109, argv[n]);
               /*
                * Read/write the attribute
                */
               if (pass == 1) {

                  char *tmp_s = StrLoc(sbuf);
                  char *tmp_s2 = StrLoc(sbuf) + StrLen(sbuf);
                  for ( ; tmp_s < tmp_s2; tmp_s++)
                     if (*tmp_s == '=') break;
                  if (tmp_s < tmp_s2) {
#ifdef  Graphics3D
                     if (is_texture) {
                        /* For now, no attribute assignments on textures. */
                        if (StrLen(sbuf) > 12 &&
                            !strncmp(StrLoc(sbuf), "windowlabel=", 12)) {
                           fail;
                           }
                        else
                           runerr(0, argv[n]);
                        }
#endif                                  /* Graphics3D */

                     /*
                      * pass 1: perform attribute assignments
                      */


#ifdef Graphics3D
                     /*
                      * A light redraws a window that is not buffered.
                      * Several lights in one call redraw it once, after
                      * the last of them.
                      */
                     held = 0;
                     if (w->context->is_3D &&
                         w->window->buffermode == IMMEDIATE3D &&
                         StrLen(sbuf) > 5 &&
                         !strncmp(StrLoc(sbuf), "light", 5)) {
                        if (relit && relit->window != w->window) {
                           redraw3D(relit);
                           relit = NULL;
                           }
                        held = 1;
                        w->window->buffermode = BUFFERED3D;
                        }
                     rv = wattrib(w, StrLoc(sbuf), StrLen(sbuf),
                                  &sbuf2, answer, sizeof answer);
                     if (held) {
                        w->window->buffermode = IMMEDIATE3D;
                        if (rv == Succeeded) relit = w;
                        }
                     if (rv == RunError && relit) redraw3D(relit);
                     switch (rv) {
#else                                   /* Graphics3D */
                     switch (wattrib(w, StrLoc(sbuf), StrLen(sbuf),
                                     &sbuf2, answer, sizeof answer)) {
#endif                                  /* Graphics3D */
                     case Failed:
                        /*
                         * Mark the attribute so we don't produce a result
                         */
                        argv[n] = nulldesc;
                        continue;
                     case RunError: runerr(0, argv[n]);


                     }
                     if (StrLen(sbuf) > 4) {
                        if (!strncmp(StrLoc(sbuf), "pos=", 4)) config |= 1;
                        if (StrLen(sbuf) > 5) {
                           if (!strncmp(StrLoc(sbuf), "posx=", 5)) config |= 1;
                           if (!strncmp(StrLoc(sbuf), "posy=", 5)) config |= 1;
                           if (!strncmp(StrLoc(sbuf), "rows=", 5)) config |= 2;
                           if (!strncmp(StrLoc(sbuf), "size=", 5)) config |= 2;
                           if (StrLen(sbuf) > 6) {
                              if (!strncmp(StrLoc(sbuf), "width=", 6))
                                 config |= 2;
                              if (!strncmp(StrLoc(sbuf), "lines=", 6))
                                 config |= 2;
                              if (StrLen(sbuf) > 7) {
                                 if (!strncmp(StrLoc(sbuf), "height=", 7))
                                    config |= 2;
                                 if (!strncmp(StrLoc(sbuf), "resize=", 7))
                                    config |= 2;
                                 if (StrLen(sbuf) > 8) {
                                    if (!strncmp(StrLoc(sbuf), "columns=", 8))
                                       config |= 2;
                                    if (StrLen(sbuf) > 9) {
                                       if (!strncmp(StrLoc(sbuf),
                                                    "geometry=", 9))
                                          config |= 3;
                                       }
                                    }
                                 }
                              }
                           }
                        }
                     }
                  }
               /*
                * pass 2: perform attribute queries, suspend result(s)
                */
               else if (pass==2) {
                  char *stmp, *stmp2;
                  /*
                   * Turn assignments into queries.
                   */
                  for( stmp = StrLoc(sbuf),
                      stmp2 = stmp + StrLen(sbuf); stmp < stmp2; stmp++)
                     if (*stmp == '=') break;
                  if (stmp < stmp2)
                     SetStrLen(sbuf, stmp - StrLoc(sbuf));
#ifdef Graphics3D
                  if (is_texture) {

                     wdp wd = w->context->display;
                     /*
                      * So far, textures support only read-only access to a
                      * couple common canvas attributes (width and height).
                      */
                     if(StrLen(sbuf)==5 && StrLoc(sbuf)[0]=='w' &&
                        StrLoc(sbuf)[1]=='i' && StrLoc(sbuf)[2]=='d' &&
                        StrLoc(sbuf)[3]=='t' && StrLoc(sbuf)[4]=='h') {
                        return C_integer wd->stex[texhandle].width;
                        }
                     else if (StrLen(sbuf)==6 &&
                              StrLoc(sbuf)[0]=='h' && StrLoc(sbuf)[1]=='e' &&
                              StrLoc(sbuf)[2]=='i' && StrLoc(sbuf)[3]=='g' &&
                              StrLoc(sbuf)[4]=='h' && StrLoc(sbuf)[5]=='t') {
                        return C_integer wd->stex[texhandle].height;
                        }
                     else

                        {
                        /* the default=fail semantics will be clear enough
                         * to applications on read.
                         */
                        fail;
                        }
                     }
#endif                                  /* Graphics3D */

                  switch (wattrib(w, StrLoc(sbuf), StrLen(sbuf),
                                  &sbuf2, answer, sizeof answer)) {
                  case Failed: continue;
                  case RunError:  runerr(0, argv[n]);
                     }
                  if (is:string(sbuf2)) {
                     char *p=StrLoc(sbuf2);
                     Protect(StrLoc(sbuf2) = alcstr(StrLoc(sbuf2),StrLen(sbuf2)), runerr(0));
                     if (p != answer) free(p);
                     }
                  suspend sbuf2;
                  }
               }
            }
#ifdef Graphics3D
         if (relit) {
            redraw3D(relit);
            relit = NULL;
            }
#endif                                  /* Graphics3D */
         }
      fail;
      }
end


"WDefault(w,program,option) - get a default value from the environment"

function{0,1} WDefault(argv[argc])
   abstract {
      return string
      }
   body {
      wbp w;
      int warg = 0;
      long l;
      tended char *prog, *opt;
      char sbuf1[MaxCvtLen];
      OptWindow(w);

      if (argc-warg < 2)
         runerr(103);
      if (!cnv:C_string(argv[warg],prog))
         runerr(103,argv[warg]);
      if (!cnv:C_string(argv[warg+1],opt))
         runerr(103,argv[warg+1]);

      if (getdefault(w, prog, opt, sbuf1) == Failed) fail;
      l = strlen(sbuf1);
      Protect(prog = alcstr(sbuf1,l),runerr(0));
      return string(l,prog);
      }
end


"WFlush(w) - flush all output to window w"

function{1} WFlush(argv[argc])
   abstract {
      return file
      }
   body {
      wbp w;
      int warg = 0;
      OptWindow(w);
#ifdef SDLGraphics
      sdl_wflush(w);                    /* wflush() may skip the present */
#else                                   /* SDLGraphics */
      wflush(w);
#endif                                  /* SDLGraphics */
      ReturnWindow;
      }
end


"WriteImage(w,filename,x,y,width,height) - write an image to a file"

function{0,1} WriteImage(argv[argc])
   abstract {
      return file
      }
   body {
      wbp w;
      int r;
      C_integer x, y, width, height, warg = 0;
      tended char *s;
      OptWindow(w);

      if (argc - warg == 0)
         runerr(103, nulldesc);
      else if (!cnv:C_string(argv[warg], s))
         runerr(103, argv[warg]);

      r = rectargs(w, argc, argv, warg + 1, &x, &y, &width, &height);
      if (r >= 0)
         runerr(101, argv[r]);

      /*
       * clip image to window, and fail if zero-sized.
       * (the casts to long are necessary to avoid unsigned comparison.)
       */
      if (x < 0) {
         width += x;
         x = 0;
         }
      if (y < 0) {
         height += y;
         y = 0;
         }
      if (x + width > (long) w->window->width)
         width = w->window->width - x;
      if (y + height > (long) w->window->height)
         height = w->window->height - y;
      if (width <= 0 || height <= 0)
         fail;

      /*
       * try platform-dependent code first; it will reject the call
       * if the file name s does not specify a platform-dependent format.
       */
      r = dumpimage(w, s, x, y, width, height);
#if HAVE_LIBJPEG
      if ((r == NoCvt) &&
          (strcmp(s + strlen(s)-4, ".jpg")==0 ||
          (strcmp(s + strlen(s)-4, ".JPG")==0))) {
         r = writeJPEG(w, s, x, y, width, height);
         }
#endif                                  /* HAVE_LIBJPEG */

#if HAVE_LIBPNG
      if ((r == NoCvt) &&
          (strcmp(s + strlen(s)-4, ".png")==0 ||
          (strcmp(s + strlen(s)-4, ".PNG")==0))) {
         r = writePNG(w, s, x, y, width, height);
         }
#endif                                  /* HAVE_LIBPNG */
      if (r == NoCvt)
         r = writeBMP(w, s, x, y, width, height);
      if (r == NoCvt)
         r = writeGIF(w, s, x, y, width, height);
      if (r != Succeeded)
         fail;
      ReturnWindow;
      }
end

#if defined(MSWindows) || defined(SDLWindows)

#if defined(SDLWindows) && !defined(MSWindows)
#passthru #include <shellapi.h>
#endif                                  /* SDLWindows && !MSWindows */

"WinAssociate(ext) - return the application associated with an extension"

function{0,1} WinAssociate(ext)
   if !is:string(ext) then runerr(103, ext)
   abstract {
      return string
      }
   body {
      FILE *f;
      char *s, fname[MAX_PATH], buf[MAX_PATH];
      int l;

      if (getenv_r("TEMP", fname, MAX_PATH-1) != 0) strcpy(fname, ".\\");
      if (fname[strlen(fname)-1] != '\\') strcat(fname, "\\");
      strcat(fname, "t.");
      fname[strlen(fname)+StrLen(ext)] = '\0';
      strncat(fname, StrLoc(ext), StrLen(ext));
      f = fopen(fname, "w");
      fclose(f);
      if ((word)(FindExecutable(fname, NULL, buf)) < 32) {
         unlink(fname);
         fail;
         }
      unlink(fname);
      l = strlen(buf);
      Protect(s = alcstr(buf, l),runerr(0));
      return string(l, s);
      }
end

"WinPlayMedia(w,x[]) - play a multimedia resource"

function{0,1} WinPlayMedia(argv[argc])
   abstract {
      return null
      }
   body {
      wbp w;
      tended char *tmp;
      int warg = 0;
      word n;
      OptWindow(w);

      for (n = warg; n < argc; n++) {
         if (!cnv:C_string(argv[n], tmp))
            runerr(103,argv[warg]);
         if (playmedia(w, tmp) == Failed) fail;
         }
      return nulldesc;
      }
end
#else                                   /* MSWindows || SDLWindows */
MissingFunc1(WinAssociate)
MissingFuncV(WinPlayMedia)
#endif                                  /* MSWindows || SDLWindows */

#ifdef MSWindows

/*
 * Simple Windows-native pushbutton
 */
"WinButton(w, s, x, y, wd, ht) - install a pushbutton with label s on window w"

function{0,1} WinButton(argv[argc])
   abstract {
      return file
      }
   body {
      wbp w;
      wsp ws;
      int i, ii, i2;
      C_integer x, y, width, height, warg = 0;
      tended char *s, *s2;
      tended struct descrip d;
      tended struct b_list *hp;
      OptWindow(w);
      ws = w->window;
      if (warg == argc) fail;
      if (!cnv:C_string(argv[warg], s)) runerr(103, argv[warg]);
      warg++;
      /*
       * look for an existing button with this id.
       */
      for(i = 0; i < ws->nChildren; i++) {
         if (!strcmp(s, ws->child[i].id) && ws->child[i].type==CHILD_BUTTON)
            break;
         }
      /*
       * create a new button if none is found
       */
      if (i == ws->nChildren) {
         SUSPEND_THREADS();
         if (i == ws->nChildren) {
            ws->nChildren++;
            ws->child = realloc(ws->child,
                             ws->nChildren * sizeof(childcontrol));
            makebutton(ws, ws->child + i, s);
            }
         RESUME_THREADS();
         }

      if (warg >= argc) x = 0;
      else if (!def:C_integer(argv[warg], 0, x))
         runerr(101, argv[warg]);
      warg++;
      if (warg >= argc) y = 0;
      else if (!def:C_integer(argv[warg], 0, y))
         runerr(101, argv[warg]);
      warg++;
      /*
       * default width is width of text in system font + 2 chars
       */
      ii = sysTextWidth(w, s, strlen(s)) + 10;
      if (warg >= argc) width = ii;
      else if (!def:C_integer(argv[warg], ii, width))
         runerr(101, argv[warg]);
      warg++;
      /*
       * default height is height of text in system font * 7/4
       */
      i2 = sysFontHeight(w) * 7 / 4;
      if (warg >= argc) height = i2;
      else if (!def:C_integer(argv[warg], i2, height))
         runerr(101, argv[warg]);

      movechild(ws->child + i, x, y, width, height);
      ReturnWindow;
      }
end

"WinScrollBar(w, s, i1, i2, i3, x, y, wd, ht) - install a scrollbar"

function{0,1} WinScrollBar(argv[argc])
   abstract {
      return file
      }
   body {
      wbp w;
      wsp ws;
      C_integer x, y, width, height, warg = 0, i1, i2, i3, i, ii;
      tended char *s, *s2;
      tended struct descrip d;
      tended struct b_list *hp;

      OptWindow(w);
      ws = w->window;
      if (warg == argc) fail;
      if (!cnv:C_string(argv[warg], s)) runerr(103, argv[warg]);
      warg++;
      /*
       * look for an existing scrollbar with this id.
       */
      for(i = 0; i < ws->nChildren; i++) {
         if (!strcmp(s, ws->child[i].id) && ws->child[i].type==CHILD_EDIT)
            break;
         }
      /*
       * i1, the min of the scrollbar range, defaults to 0
       */
      if (warg >= argc) i1 = 0;
      else if (!def:C_integer(argv[warg], 0, i1)) runerr(101, argv[warg]);
      warg++;
      /*
       * i2, the max of the scrollbar range, defaults to 100
       */
      if (warg >= argc) i2 = 100;
      else if (!def:C_integer(argv[warg], 100, i2)) runerr(101, argv[warg]);
      warg++;
      /*
       * create a new scrollbar at end of array if none was found
       */
      if (i == ws->nChildren) {
         SUSPEND_THREADS();
         if (i == ws->nChildren) {
            ws->nChildren++;
            ws->child = realloc(ws->child,
                             ws->nChildren * sizeof(childcontrol));
            makescrollbar(ws, ws->child + i, s, i1, i2);
            }
         RESUME_THREADS();
         }

      /*
       * i3, the interval, defaults to 10
       */
      if (warg >= argc) i3 = 10;
      else if (!def:C_integer(argv[warg], 10, i3))
         runerr(101, argv[warg]);
      warg++;
      /*
       * x defaults to the right edge of the window - system scrollbar width
       */
      ii = ws->width - sysScrollWidth();
      if (warg >= argc) x = ii;
      else if (!def:C_integer(argv[warg], ii, x))
         runerr(101, argv[warg]);
      warg++;
      /*
       * y defaults to 0
       */
      if (warg >= argc) y = 0;
      else if (!def:C_integer(argv[warg], 0, y))
         runerr(101, argv[warg]);
      warg++;
      /*
       * width defaults to system scrollbar width
       */
      ii = sysScrollWidth();
      if (warg >= argc) width = ii;
      else if (!def:C_integer(argv[warg], ii, width))
         runerr(101, argv[warg]);
      warg++;
      /*
       * height defaults to height of the client window
       */
      if (warg >= argc) height = ws->height;
      else if (!def:C_integer(argv[warg], ws->height, height))
         runerr(101, argv[warg]);

      movechild(ws->child + i, x, y, width, height);
      ReturnWindow;
      }
end

/*
 * Simple Windows-native menu bar
 */
"WinMenuBar(w,L1,L2,...) - install a set of top-level menus"

function{0,1} WinMenuBar(argv[argc])
   abstract {
      return file
      }
   body {
      wbp w;
      wsp ws;
      int i, total = 0;
      C_integer warg = 0;
      tended char *s;
      tended struct descrip d;
      OptWindow(w);
      ws = w->window;

      if (warg == argc) fail;
      for (i = warg; i < argc; i++) {
         if (!is:list(argv[i])) runerr(108, argv[i]);
         total += BlkD(argv[i],List)->size;
         }
      /*
       * free up memory for the old menu map
       */
      if (ws->nmMapElems) {
         for (i=0; i<ws->nmMapElems; i++) free(ws->menuMap[i]);
         free(ws->menuMap);
         }
      ws->menuMap = (char **)calloc(total, sizeof(char *));

      if (nativemenubar(w, total, argc, argv, warg, &d) == RunError)
        runerr(103, d);
      ReturnWindow;
      }
end

/*
 * Windows-native editor
 */
"WinEditRegion(w, s, s2, x, y, wd, ht) = install an edit box with label s"

function{0, 2} WinEditRegion(argv[argc])
   abstract {
      return file ++ string
      }
   body {
      wbp w;
      wsp ws;
      tended char *s, *s2;
      C_integer i, x, y, width, height, warg = 0;
      OptWindow(w);
      ws = w->window;
      if (warg == argc) fail;
      if (!cnv:C_string(argv[warg], s))
         runerr(103, argv[warg]);
      warg++;
      /*
       * look for an existing edit region with this id.
       */
      for(i = 0; i < ws->nChildren; i++) {
         if (!strcmp(s, ws->child[i].id) && ws->child[i].type==CHILD_EDIT)
            break;
         }
      /*
       * create a new edit region if none is found
       */
      if (i == ws->nChildren) {
         SUSPEND_THREADS();
         if (i == ws->nChildren) {
            ws->nChildren++;
            ws->child = realloc(ws->child,
                             ws->nChildren * sizeof(childcontrol));
            makeeditregion(w, ws->child + i, s);
            }
         RESUME_THREADS();
         }

      /*
       * Invoked with no value, return the current value of an existing
       * edit region (entire buffer is one gigantic string).
       */
      else if (warg == argc) {
         geteditregion(ws->child + i, &result);
         return result;
         }
      /*
       * Assign a value (s2 string contents) or perform editing command
       */
      if (is:null(argv[warg])) s2 = NULL;
      else if (!cnv:C_string(argv[warg], s2)) runerr(103, argv[warg]);
      warg++;

      if (warg >= argc) x = 0;
      else if (!def:C_integer(argv[warg], 0, x)) runerr(101, argv[warg]);
      warg++;
      if (warg >= argc) y = 0;
      else if (!def:C_integer(argv[warg], 0, y)) runerr(101, argv[warg]);
      warg++;
      if (warg >= argc) width = ws->width - x;
      else if (!def:C_integer(argv[warg], ws->width -x, width))
         runerr(101, argv[warg]);
      warg++;
      if (warg >= argc) height = ws->height - y;
      else if (!def:C_integer(argv[warg], ws->height - y, height))
         runerr(101, argv[warg]);

      if (s2 && !strcmp("!clear", s2)) {
         cleareditregion(ws->child + i);
         s2 = NULL;
         }
      else if (s2 && !strcmp("!copy", s2)) {
         copyeditregion(ws->child + i);
         s2 = NULL;
         }
      else if (s2 && !strcmp("!cut", s2)) {
         cuteditregion(ws->child + i);
         s2 = NULL;
         }
      else if (s2 && !strcmp("!paste", s2)) {
         pasteeditregion(ws->child + i);
         s2 = NULL;
         }
      else if (s2 && !strcmp("!undo", s2)) {
         if (undoeditregion(ws->child + i) == Failed) fail;
         s2 = NULL;
         }
      else if (s2 && !strncmp("!modified=", s2, 10)) {
         setmodifiededitregion(ws->child + i, atoi(s2+10));
         s2 = NULL;
         }
      else if (s2 && !strcmp("!modified", s2)) {
         if (modifiededitregion(ws->child + i) == Failed) fail;
         s2 = NULL;
         }
      else if (s2 && !strncmp("!font=", s2, 6)) {
         if (setchildfont(ws->child + i, s2 + 6) == Succeeded) {
            ReturnWindow;
            }
         else fail;
         }
      else if (s2 && !strcmp("!setsel", s2)) {
         setchildselection(ws, ws->child + i, x, y);
         ReturnWindow;
         }
      else if (s2 && !strcmp("!getsel", s2)) {
         getchildselection(ws, ws->child + i, &x, &y);
         suspend C_integer x + 1;
         if (x != y) suspend C_integer y + 1;
         fail;
         }

      if (s2) {
         seteditregion(ws->child + i, s2);
         }
      movechild(ws->child + i, x, y, width, height);
      setfocusonchild(ws, ws->child + i, width, height);
      ReturnWindow;
      }
end


/*
 * common dialog functions
 */

"WinColorDialog(w,s) - choose a color for a window's context"

function{0,1} WinColorDialog(argv[argc])
   abstract {
      return string
      }
   body {
      wbp w;
      long r, g, b, a, warg = 0;
      tended char *s;
      char buf[64];
      OptWindow(w);

      if (warg < argc) {
         if (is:null(argv[warg])) s = "white";
         else if (!cnv:C_string(argv[warg], s)) runerr(103, argv[warg]);
         }
      else s = "white";
      if (parsecolor(w, s, &r, &g, &b, &a) == Failed) fail;

      if (nativecolordialog(w, r, g, b, buf) == NULL) fail;
      MakeStr(alcstr(buf, strlen(buf)), strlen(buf), &result);
      return result;
      }
end

"WinFontDialog(w,s) - choose a font for a window's context"

function{0,2} WinFontDialog(argv[argc])
   abstract {
      return string
      }
   body {
      wbp w;
      int flags, t, fheight,  warg = 0;
      tended char *s;
      char buf[64];
      char colr[64];
      OptWindow(w);

      if (warg < argc) {
         if (is:null(argv[warg])) s = "fixed";
         else if (!cnv:C_string(argv[warg], s)) runerr(103, argv[warg]);
         }
      else s = "fixed";

      parsefont(s, buf, &flags, &fheight, &t);

      if (nativefontdialog(w, buf, flags, fheight, colr) == Failed) fail;
      MakeStr(alcstr(buf, strlen(buf)), strlen(buf), &result);
      suspend result;
      MakeStr(alcstr(colr, strlen(colr)), strlen(colr), &result);
      return result;
      }
end


"WinOpenDialog(w,s1,s2,i,s3,j,s4) - choose a file to open"

function{0,1} WinOpenDialog(argv[argc])
   abstract {
      return string
      }
   body {
      wbp w;
      int len, slen;
      C_integer i, j, warg = 0;
      char buf3[256], buf4[256], chReplace;
      char *tmpstr;
      tended char *s1, *s2, *s3, *s4;
      OptWindow(w);

      if (warg >= argc || is:null(argv[warg])) {
         s1 = "Open:";
         }
      else if (!cnv:C_string(argv[warg], s1)) {
         runerr(103, argv[warg]);
         }
      warg++;

      if (warg >= argc || is:null(argv[warg])) {
         s2 = "";
         }
      else if (!cnv:C_string(argv[warg], s2)) {
         runerr(103, argv[warg]);
         }
      warg++;

      if (warg >= argc) {
         i = 50;
         }
      else if (!def:C_integer(argv[warg], 50, i)) {
         runerr(101, argv[warg]);
         }
      warg++;

      if (warg >= argc || is:null(argv[warg])) {
         strcpy(buf3,"All Files(*.*)|*.*|");
         s3 = buf3;
         }
      else if (!cnv:C_string(argv[warg], s3)) {
         runerr(103, argv[warg]);
         }
      else {
         strncpy(buf3, s3, 255);
         buf3[255] = '\0';
         s3 = buf3;
         }
      chReplace = s3[strlen(s3)-1];
      slen = strlen(s3);
      for(j=0; j < slen; j++)
         if(s3[j] == chReplace) s3[j] = '\0';
      warg++;

      if (warg >= argc) {
         j = 1;
         }
      else if (!def:C_integer(argv[warg], 1, j)) {
         runerr(101, argv[warg]);
         }
      warg++;

      /* s4 is the directory; defaults to Windows version-specific rules */
      if (warg >= argc || is:null(argv[warg])) {
         s4 = NULL;
         }
      else if (!cnv:C_string(argv[warg], s4)) {
         runerr(103, argv[warg]);
         }
      else {
         strncpy(buf4, s4, 255);
         buf4[255] = '\0';
         s4 = buf4;
         }
      warg++;

      if ((tmpstr = nativefiledialog(w, s1, s2, s3, s4, i, j, 0)) == NULL)
         fail;
      len = strlen(tmpstr);
      MakeStr(tmpstr, len, &result);
      return result;
      }
end


"WinSelectDialog(w, s1, buttons) - select from a set of choices"

function{0,1} WinSelectDialog(argv[argc])
   abstract {
      return string
      }
   body {
      wbp w;
      C_integer i, warg = 0, len = 0;
      tended char *s1;
      char *s2 = NULL, *tmpstr;
      tended struct descrip d;
      tended struct b_list *hp;
      int lsize;
      OptWindow(w);

      /*
       * look for list of text for the message.  concatenate text strings.
       */
      if (warg == argc)
         fail;
      if (!is:list(argv[warg])) runerr(108, argv[warg]);
      hp  = BlkD(argv[warg], List);
      lsize = hp->size;
      for(i=0; i < lsize; i++) {
         c_get(hp, &d);
         if (!cnv:C_string(d, s1)) runerr(103, d);
         len += strlen(s1)+2;
         if (s2) {
            s2 = realloc(s2, len);
            if (!s2) fail;
            strcat(s2, "\r\n");
            strcat(s2, s1);
            }
         else s2 = salloc(s1);
         c_put(&(argv[warg]), &d);
         }
      warg++;

      if (warg >= argc) {
         hp = NULL;
         }
      else {
         if (!is:list(argv[warg])) runerr(108, argv[warg]);
         hp  = BlkD(argv[warg], List);
         lsize = hp->size;
         for(i=0; i < lsize; i++) {
            c_get(hp, &d);
            if (!cnv:C_string(d, s1)) runerr(103, d);
            c_put(&(argv[warg]), &d);
            }
         }
      tmpstr = nativeselectdialog(w, hp, s2);
      if (tmpstr == NULL) fail;
      free(s2);
      len = strlen(tmpstr);
      MakeStr(alcstr(tmpstr, len), len, &result);
      return result;
      }
end

"WinSaveDialog(w,s1,s2,i,s3,j,s4) - choose a file to save"

function{0,1} WinSaveDialog(argv[argc])
   abstract {
      return string
      }
   body {
      wbp w;
      int len;
      C_integer i, j, warg = 0, slen;
      char buf3[256], buf4[256], chReplace;
      tended char *tmpstr;
      tended char *s1, *s2, *s3, *s4;
      OptWindow(w);

      if (warg >= argc || is:null(argv[warg])) {
         s1 = "Save:";
         }
      else if (!cnv:C_string(argv[warg], s1)) {
         runerr(103, argv[warg]);
         }
      warg++;

      if (warg >= argc || is:null(argv[warg])) {
         s2 = "";
         }
      else if (!cnv:C_string(argv[warg], s2)) {
         runerr(103, argv[warg]);
         }
      warg++;

      if (warg >= argc) {
         i = 50;
         }
      else if (!def:C_integer(argv[warg], 50, i)) {
         runerr(101, argv[warg]);
         }
      warg++;

      if (warg >= argc || is:null(argv[warg])) {
         strcpy(buf3,"All Files(*.*)|*.*|");
         s3 = buf3;
         }
      else if (!cnv:C_string(argv[warg], s3)) {
         runerr(103, argv[warg]);
         }
      else {
         strcpy(buf3, s3);
         s3 = buf3;
         }
      chReplace = s3[strlen(s3)-1];
      slen = strlen(s3);
      for(j=0; j < slen; j++)
         if(s3[j] == chReplace) s3[j] = '\0';
      warg++;

      if (warg >= argc) {
         j = 1;
         }
      else if (!def:C_integer(argv[warg], 1, j)) {
         runerr(101, argv[warg]);
         }
      warg++;

      /* s4 is the directory; defaults to Windows version-specific rules */
      if (warg >= argc || is:null(argv[warg])) {
         s4 = NULL;
         }
      else if (!cnv:C_string(argv[warg], s4)) {
         runerr(103, argv[warg]);
         }
      else {
         strncpy(buf4, s4, 255);
         buf4[255] = '\0';
         s4 = buf4;
         }
      warg++;

      if ((tmpstr = nativefiledialog(w, s1, s2, s3, s4, i, j, 1)) == NULL)
         fail;
      len = strlen(tmpstr);
      MakeStr(alcstr(tmpstr, len), len, &result);
      return result;
      }
end
#else                                   /* MSWindows */
MissingFuncV(WinButton)
MissingFuncV(WinScrollBar)
MissingFuncV(WinMenuBar)
MissingFuncV(WinEditRegion)
MissingFuncV(WinColorDialog)
MissingFuncV(WinFontDialog)
MissingFuncV(WinOpenDialog)
MissingFuncV(WinSelectDialog)
MissingFuncV(WinSaveDialog)
#endif                                  /* MSWindows */


#else                                   /* Graphics */
MissingFunc(Active)
MissingFuncV(Alert)
MissingFuncV(Bg)
MissingFuncV(Clip)
MissingFuncV(Clone)
MissingFuncV(Color)
MissingFuncV(ColorValue)
MissingFuncV(CopyArea)
MissingFuncV(Couple)
MissingFuncV(DrawArc)
MissingFuncV(DrawCircle)
MissingFuncV(DrawCurve)
MissingFuncV(DrawImage)
MissingFuncV(DrawLine)
MissingFuncV(DrawPoint)
MissingFuncV(DrawPolygon)
MissingFuncV(DrawRectangle)
MissingFuncV(DrawSegment)
MissingFuncV(DrawString)
MissingFuncV(EraseArea)
MissingFuncV(Event)
MissingFuncV(Fg)
MissingFuncV(FillArc)
MissingFuncV(FillCircle)
MissingFuncV(FillPolygon)
MissingFuncV(FillRectangle)
MissingFuncV(Font)
MissingFuncV(FreeColor)
MissingFuncV(GotoRC)
MissingFuncV(GotoXY)
MissingFuncV(KeyPressed)
MissingFuncV(Lower)
MissingFuncV(NewColor)
MissingFuncV(PaletteChars)
MissingFuncV(PaletteColor)
MissingFuncV(PaletteKey)
MissingFuncV(Pattern)
MissingFuncV(Pending)
MissingFuncV(Pixel)
MissingFunc1(QueryPointer)
MissingFuncV(Raise)
MissingFuncV(ReadImage)
MissingFuncV(TextWidth)
MissingFuncV(Touches)
MissingFunc1(Uncouple)
MissingFuncV(WAttrib)
MissingFuncV(WDefault)
MissingFuncV(WFlush)
MissingFuncV(WriteImage)
MissingFunc1(WSync)
MissingFunc1(WinAssociate)
MissingFuncV(WinPlayMedia)
MissingFuncV(WinButton)
MissingFuncV(WinScrollBar)
MissingFuncV(WinMenuBar)
MissingFuncV(WinEditRegion)
MissingFuncV(WinColorDialog)
MissingFuncV(WinFontDialog)
MissingFuncV(WinOpenDialog)
MissingFuncV(WinSelectDialog)
MissingFuncV(WinSaveDialog)

#endif                                  /* Graphics */

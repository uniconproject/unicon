/*
 * File: fwindow3d.r - Unicon 3D graphics functions
 *
 * Contents: DrawTorus, DrawCube, DrawSphere, DrawCylinder, DrawDisk,
 *  Eye, Rotate, Translate, Scale, PopMatrix, PushMatrix, PushTranslate,
 *  PushRotate, PushScale, IdentityMatrix, MatrixMode, Texture, Texcoord,
 *  Normals, MultMatrix, Refresh, WindowContents, WSection, Shading, Fog,
 *  DrawModel, DrawParticles
 *
 * DrawString and the other functions that draw on 2D and 3D windows
 * alike are in fwindow.r.
 */

#if defined(Graphics) && defined(Graphics3D)

/*
 * DrawTorus(w,x,y,z,radius1,radius2,...)
 *
 */
"DrawTorus(argv[]) - draw a torus"

function{1} DrawTorus(argv[argc])
   abstract{ return record }
   body {
      wbp w;
      wcp wc;
      int n, i, j, warg = 0, nfields, draw_code;
      double r1, r2, x, y, z;
      tended struct descrip f;
      tended struct b_record *rp;
      dptr constr = NULL;
      char bfmode;

      OptWindow(w);
      EnsureWindow3D(w);

      CheckArgMultiple(5);

      wc = w->context;
      bfmode = w->window->buffermode;
      /* tori are not allowed in a 2-dim space */
      if (wc->dim == 2 || wc->overlay)
         runerr(150);

      if (!constr && !(constr = rec_structor3d("gl_torus")))
         syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      for (i = warg; i < argc; i += 5) {

         /* convert parameters and draw torus*/
         if (!cnv:C_double(argv[i], x))    runerr(102, argv[i]);
         if (!cnv:C_double(argv[i+1], y))  runerr(102, argv[i+1]);
         if (!cnv:C_double(argv[i+2], z))  runerr(102, argv[i+2]);
         if (!cnv:C_double(argv[i+3], r1)) runerr(102, argv[i+3]);
         if (!cnv:C_double(argv[i+4], r2)) runerr(102, argv[i+4]);
         if (bfmode)
            u3d_torus(r1, r2, x, y, z,
                    wc->slices, wc->rings,
                   (wc->texmode?wc->autogen:0));
         /* create a record of the graphical object */
         Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
         f.dword = D_Record;
         f.vword.bptr = (union block *)rp;
         MakeStr("DrawTorus", 9, &(rp->fields[0])); /* r.name */

         draw_code = si_s2i(redraw3Dnames, "DrawTorus");
         if (draw_code == -1)
             fail;

         MakeInt(draw_code, &(rp->fields[1]));

         for(j = i; j < i + 5; j++)
            rp->fields[2 + j-i] = argv[j];
         dlist_put(w, &f);
         }

        /* Since we are using double buffers, swap */
      if (bfmode)
         showdraw3d(w);
      return f;
   }
end

/*
 * DrawCube(w,x,y,z,length,...)
 *
 */
"DrawCube(argv[]){1} - draw a cube"

function{1} DrawCube(argv[argc])
   abstract{ return record }
   body {
      wbp w;
      int n, i, j, warg = 0, nfields, draw_code;
      double l, x, y, z;
      tended struct descrip f;
      tended struct b_record *rp;
      dptr constr = NULL;
      char bfmode;

      OptWindow(w);
      EnsureWindow3D(w);
      CheckArgMultiple(4);
      bfmode = w->window->buffermode;

      /* Cubes are not 2-dim objects */
      if (w->context->dim == 2 || w->context->overlay)
         runerr(150);

      if (!constr)
         if (!(constr = rec_structor3d("gl_cube")))
            syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      makecurrent(w);

      for(i = warg; i < argc; i += 4) {

         /* convert parameters and draw a cube */
         if (!cnv:C_double(argv[i], x))   runerr(102, argv[i]);
         if (!cnv:C_double(argv[i+1], y)) runerr(102, argv[i+1]);
         if (!cnv:C_double(argv[i+2], z)) runerr(102, argv[i+2]);
         if (!cnv:C_double(argv[i+3], l)) runerr(102, argv[i+3]);
         if (bfmode)
            u3d_cube(l, x, y, z, (w->context->texmode?w->context->autogen:0));

         /*
          * create a record of the graphical object and its parameters
          */
         Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
         f.dword = D_Record;
         f.vword.bptr = (union block *)rp;
         MakeStr("DrawCube", 8, &(rp->fields[0]));

         draw_code = si_s2i(redraw3Dnames, "DrawCube");
         if (draw_code == -1)
             fail;
         MakeInt(draw_code, &(rp->fields[1]));

         for(j = i; j < i + 4; j++)
            rp->fields[2 + j - i] = argv[j];
         dlist_put(w, &f);
         }

      if (bfmode)
         showdraw3d(w);
      return f;
      }
end


/*
 * DrawSphere(w,x,y,z,radius,...)
 *
 */
"DrawSphere(argv[]){1} - draw a sphere"

function{1} DrawSphere(argv[argc])
   abstract{ return record }
   body {
      wbp w;
      wcp wc;
      int warg = 0, n, i, nfields, draw_code;
      double r, x, y, z;
      tended struct b_record *rp;
      tended struct descrip f;
      dptr constr = NULL;
      char bfmode;

      OptWindow(w);
      EnsureWindow3D(w);
      CheckArgMultiple(4);

      wc = w->context;

      /* sphere cannot be drawn in a 2-dim scene */
      if (wc->dim == 2 || wc->overlay) runerr(150);

      if (!constr)
         if (!(constr = rec_structor3d("gl_sphere")))
            syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      bfmode = w->window->buffermode;
      for(i = warg; i < argc; i += 4) {

         /* convert parameters and draw a sphere */
         if (!cnv:C_double(argv[i], x))    runerr(102, argv[i]);
         if (!cnv:C_double(argv[i+1], y))  runerr(102, argv[i+1]);
         if (!cnv:C_double(argv[i+2], z))  runerr(102, argv[i+2]);
         if (!cnv:C_double(argv[i+3], r))  runerr(102, argv[i+3]);
         if (bfmode)
            u3d_sphere(r, x, y, z, wc->slices, wc->rings, (wc->texmode?wc->autogen:0));

         /* create a record of the graphical object */
         Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
         f.dword = D_Record;
         f.vword.bptr = (union block *)rp;
         MakeStr("DrawSphere", 10, &(rp->fields[0])); /* r.name */

         draw_code = si_s2i(redraw3Dnames, "DrawSphere");
         if (draw_code == -1)
             fail;
         MakeInt(draw_code, &(rp->fields[1]));

         /* put parameter in the list for the function */
         rp->fields[2] = argv[i];
         rp->fields[3] = argv[i+1];
         rp->fields[4] = argv[i+2];
         rp->fields[5] = argv[i+3];
         dlist_put(w, &f);
         }

      if (bfmode)
         showdraw3d(w);
      return f;
      }
end


/*
 * DrawCylinder(w,x,y,z,height,radius1,radius2,...)
 *
 */
"DrawCylinder(argv[]){1} - draw a cylinder"

function{1} DrawCylinder(argv[argc])
   abstract{ return record }
   body {
      wbp w;
      wcp wc;
      int warg = 0, n, i, j, nfields, draw_code;
      double r1, r2, h, x, y, z;
      tended struct descrip f;
      tended struct b_record *rp;
      dptr constr = NULL;
      char bfmode;

      OptWindow(w);
      EnsureWindow3D(w);
      wc = w->context;
      CheckArgMultiple(6);

      /* cylinders cannot be used in a 2-dim scene */
      if (wc->dim == 2 || wc->overlay) runerr(150);

      if (!constr)
         if (!(constr = rec_structor3d("gl_cylinder")))
            syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr,Proc)->nfields;

      bfmode = w->window->buffermode;

      for(i = warg; i < argc; i += 6) {

         /* convert parameters and draw a cylinder */
         if (!cnv:C_double(argv[i], x))    runerr(102, argv[i]);
         if (!cnv:C_double(argv[i+1], y))  runerr(102, argv[i+1]);
         if (!cnv:C_double(argv[i+2], z))  runerr(102, argv[i+2]);
         if (!cnv:C_double(argv[i+3], h))  runerr(102, argv[i+3]);
         if (!cnv:C_double(argv[i+4], r1)) runerr(102, argv[i+4]);
         if (!cnv:C_double(argv[i+5], r2)) runerr(102, argv[i+5]);
         if (bfmode)
            u3d_cylinder(r1, r2, h, x, y, z, wc->slices, wc->rings, (wc->texmode ? wc->autogen : 0));
         /* create a record of the graphical object */
         Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
         f.dword = D_Record;
         f.vword.bptr = (union block *) rp;
         MakeStr("DrawCylinder", 12, &(rp->fields[0])); /* r.name */

         draw_code = si_s2i(redraw3Dnames, "DrawCylinder");
         if (draw_code == -1)
             fail;

         MakeInt(draw_code, &(rp->fields[1]));

           /* put parameters in the list */
         for(j = i; j < i + 6; j++)
            rp->fields[2 + j - i] = argv[j];
         dlist_put(w, &f);
         }
      if (bfmode)
         showdraw3d(w);
      return f;
   }
end


/*
 * DrawDisk(w,x,y,z,radius1,radius2,...)
 *
 */

"DrawDisk(argv[]){1} - draw a disk"

function{1} DrawDisk(argv[argc])
   abstract{ return record }
   body {
      wbp w;
      wcp wc;
      int warg = 0, i, nfields, draw_code;
      double r1, r2, a1, a2, x, y, z;
      tended struct descrip f;
      dptr constr = NULL;
      tended struct b_record *rp;
      char bfmode;

      OptWindow(w);
      EnsureWindow3D(w);
      if (w->context->overlay) runerr(150);
      wc = w->context;
      if (!constr)
         if (!(constr = rec_structor3d("gl_disk")))
            syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      bfmode = w->window->buffermode;

      for (i = warg; i < argc; i += 7) {
         if (argc-warg <= i+3)
            runerr(146);

         /* create a record of the graphical object */
         Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
         f.dword = D_Record;
         f.vword.bptr = (union block *)rp;
         MakeStr("DrawDisk", 8, &(rp->fields[0])); /* r.name */

         draw_code = si_s2i(redraw3Dnames, "DrawDisk");
         if (draw_code == -1)
             fail;
         MakeInt(draw_code, &(rp->fields[1]));

         if (!cnv:C_double(argv[i], x))   runerr(102, argv[i]);
         if (!cnv:C_double(argv[i+1], y)) runerr(102, argv[i+1]);
         if (!cnv:C_double(argv[i+2], z)) runerr(102, argv[i+2]);
         if (!cnv:C_double(argv[i+3], r1)) runerr(102, argv[i+3]);
         if (!cnv:C_double(argv[i+4], r2)) runerr(102, argv[i+4]);
         rp->fields[2] = argv[i];
         rp->fields[3] = argv[i+1];
         rp->fields[4] = argv[i+2];
         rp->fields[5] = argv[i+3];
         rp->fields[6] = argv[i+4];

         if (i+5 >= argc) {
            a1 = 0.0;
            rp->fields[7] = zerodesc;
            }
         else {
            if (!cnv:C_double(argv[i+5],a1)) runerr(102, argv[i+5]);
            rp->fields[7] = argv[i+5];
            }

         if (i+6 >= argc) {
            a2 = 360;
            MakeInt(360, &(rp->fields[8]));
            }
         else {
            if (!cnv:C_double(argv[i+6], a2)) runerr(102, argv[i+6]);
            rp->fields[8] = argv[i+6];
            }
         if (bfmode)
            u3d_disk(r1, r2, a1, a2, x, y, z, wc->slices, wc->rings, (wc->texmode ? wc->autogen : 0));
         dlist_put(w, &f);
        }
      if (bfmode)
         showdraw3d(w);
      return f;
      }
end


/*
 * Eye(w,px,py,pz,dx,dy,dz,ux,uy,yz) - get/set eye attributes
 *
 */

"Eye(argv[]){1} - get/set eye attributes"

function{1} Eye(argv[argc])
    abstract{ return record }
    body {
      wbp w;
      int warg = 0, i=0, len;
      double x;
      char abuf[128];

      OptWindow(w);
      EnsureWindow3D(w);

      while (warg+i < argc && i < 9) {
         if (!is:null(argv[warg+i]))
            if (!cnv:C_double(argv[warg+i], x))
               runerr(102, argv[warg+i]);
         switch (i) {
         case 0: w->window->eyeposx = x; break;
         case 1: w->window->eyeposy = x; break;
         case 2: w->window->eyeposz = x; break;
         case 3: w->window->eyedirx = x; break;
         case 4: w->window->eyediry = x; break;
         case 5: w->window->eyedirz = x; break;
         case 6: w->window->eyeupx = x; break;
         case 7: w->window->eyeupy = x; break;
         case 8: w->window->eyeupz = x; break;
            }
         i++;
         }

      /* with buffer=on, the next Refresh() shows the new view */
      if (warg < argc && w->window->buffermode == IMMEDIATE3D) redraw3D(w);

      sprintf(abuf,"%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f",
              w->window->eyeposx, w->window->eyeposy, w->window->eyeposz, w->window->eyedirx,
              w->window->eyediry, w->window->eyedirz, w->window->eyeupx, w->window->eyeupy, w->window->eyeupz);
      len = strlen(abuf);
      StrLoc(result) = alcstr(abuf, len);
      SetStrLen(result, len);
      return result;
      }
end

/*
 * Rotate(w,angle,x,y,z,...)
 *
 */

"Rotate(argv[]){1} - rotates objects"

function{1} Rotate(argv[argc])
    abstract{ return record }
    body {
      wbp w;
      int warg = 0, n, i, j;
      tended struct descrip f;
      tended struct b_record *rp;

      OptWindow(w);
      EnsureWindow3D(w);
      CheckArgMultiple(4);

      for(i = warg; i < argc-warg; i = i+4) {
         if ((j = rotate(w, argv, i, &f))) {
            if (j == 1) runerr(0);
            else runerr(102, argv[-j-1]);
            }
         }
      return f;
    }
end


/*
 * Translate(w,x,y,z,...)
 *
 */
"Translate(argv[]){1} - translates objects"

function{1} Translate(argv[argc])
   abstract{ return record }
   body {
      wbp w;
      int warg = 0, i, j, n;
      tended struct descrip f;

      OptWindow(w);
      EnsureWindow3D(w);
      CheckArgMultiple(3);

      for(i = warg; i < argc-warg; i = i+3) {
         if ((j = translate(w, argv, i, &f))) {
            if (j == 1) runerr(0);
            else runerr(102, argv[-j-1]);
            }
         }
      return f;
   }
end


/*
 * Scale(w,x,y,z,...)
 *
 */

"Scale(argv[]){1} - scales objects"

function{1} Scale(argv[argc])
   abstract{ return record }
   body {
      wbp w;
      int warg = 0, n, i, j;
      tended struct descrip f = nulldesc;

      OptWindow(w);
      EnsureWindow3D(w);
      CheckArgMultiple(3);

      for(i = warg; i < argc-warg; i = i+3) {
         if ((j=scale(w, argv, i, &f))) {
            if (j == 1) runerr(0);
            else runerr(102, argv[-j-1]);
            }
         }
      return f;
      }
end

/*
 * PopMatrix(w)
 *
 */
"PopMatrix(argv[]){1} - pop the matrix stack"

function{1} PopMatrix(argv[argc])
   abstract{ return record }
   body {
      wbp w;
      C_integer npops;
      int warg = 0, nfields, i, draw_code;
      tended struct descrip f;
      tended struct b_record *rp;
      dptr constr = NULL;

      OptWindow(w);
      EnsureWindow3D(w);

      if (argc == warg) npops = 1;
      else if (!def:C_integer(argv[warg], 1, npops))
         runerr(101, argv[warg]);

      if (!constr)
         if (!(constr = rec_structor3d("gl_popmatrix")))
            syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      makecurrent(w);

      for (i=0; i<npops; i++) {

         /* pop matrix from the matrix stack, if possible */
         if (u3d_popmatrix() == Failed)
            runerr(151);

         /*
          * create a record of the graphical object and its parameters
          */
         Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
         f.dword = D_Record;
         f.vword.bptr = (union block *)rp;
         MakeStr("PopMatrix", 9, &(rp->fields[0]));

         draw_code = si_s2i(redraw3Dnames, "PopMatrix");
         if (draw_code == -1)
             fail;
         MakeInt(draw_code, &(rp->fields[1]));

         dlist_put(w, &f);
         }
      return f;
      }
end


/*
 * PushMatrix(w)
 *
 */

"PushMatrix(argv[]){1} - push a copy of the top matrix onto the matrix stack"

function{1} PushMatrix(argv[argc])
   abstract{ return record }
   body {
      wbp w;
      int warg = 0,  nfields, draw_code;
      tended struct descrip f;
      tended struct b_record *rp;
      dptr constr = NULL;

      OptWindow(w);
      EnsureWindow3D(w);

      if (!constr && !(constr = rec_structor3d("gl_pushmatrix")))
         syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      makecurrent(w);
      /* push a copy of the top matrix, if possible */
      if (u3d_pushmatrix() == Failed)
         runerr(151);

      /*
       * create a record of the graphical object
       */
      Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
      f.dword = D_Record;
      f.vword.bptr = (union block *)rp;
      MakeStr("PushMatrix", 10 ,&(rp->fields[0]));

      draw_code = si_s2i(redraw3Dnames, "PushMatrix");
      if (draw_code == -1)
        fail;
      MakeInt(draw_code, &(rp->fields[1]));

      dlist_put(w, &f);
      return f;
      }
end


"PushTranslate(argv[]){1} - push a copy of the top matrix onto the matrix stack and apply translations"

function{2} PushTranslate(argv[argc])
abstract { return record }
body {
      wbp w;
      int warg = 0, i, j, n;
      tended struct descrip f, f2;

      OptWindow(w);
      EnsureWindow3D(w);
      CheckArgMultiple(3);

      if ((j = pushmatrix_rd(w, &f))) {
         if (j == 151) runerr(j);
         else if (j == -1) runerr(0);
         }

      for(i = warg; i < argc-warg; i = i+3) {
         if ((j = translate(w, argv, i, &f2))) {
            if (j == 1) runerr(0);
            else runerr(102, argv[-j-1]);
            }
         }

      suspend f;
      return f2;
      }
end


"PushRotate(argv[]){1} - push a copy of the top matrix onto the matrix stack and apply rotations"

function{2} PushRotate(argv[argc])
abstract { return record }
body {
      wbp w;
      int warg = 0, i, j, n;
      tended struct descrip f, f2;

      OptWindow(w);
      EnsureWindow3D(w);
      CheckArgMultiple(4);

      if ((j = pushmatrix_rd(w, &f))) {
         if (j == 151) runerr(j);
         else if (j == -1) runerr(0);
         }

      for(i = warg; i < argc-warg; i = i+4) {
         if ((j = rotate(w, argv, i, &f2))) {
            if (j == 1) runerr(0);
            else runerr(102, argv[-j-1]);
            }
         }

      suspend f;
      return f2;
      }
end


"PushScale(argv[]){1} - push a copy of the top matrix onto the matrix stack and apply scales"

function{2} PushScale(argv[argc])
abstract { return record }
body {
      wbp w;
      int warg = 0, i, j, n;
      tended struct descrip f, f2;

      OptWindow(w);
      EnsureWindow3D(w);
      CheckArgMultiple(3);

      if ((j = pushmatrix_rd(w, &f))) {
         if (j == 151) runerr(j);
         else if (j == -1) runerr(0);
         }

      for(i = warg; i < argc-warg; i = i+3) {
         if ((j = scale(w, argv, i, &f2))) {
            if (j == 1) runerr(0);
            else runerr(102, argv[-j-1]);
            }
         }

      suspend f;
      return f2;
      }
end

/*
 * IdentityMatrix(w)
 */
"IdentityMatrix(argv[]){1} - change the top matrix to the identity"

function{1} IdentityMatrix(argv[argc])
   abstract { return record }
   body {
      wbp w;
      int warg = 0, nfields, draw_code;
      tended struct descrip f;
      tended struct b_record *rp;
      dptr constr = NULL;

      OptWindow(w);
      EnsureWindow3D(w);

      if (!constr)
         if (!(constr = rec_structor3d("gl_identity")))
            syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      /*
       * create a record of the graphical object and its parameters
       */
      Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
      f.dword = D_Record;
      f.vword.bptr = (union block *)rp;
      MakeStr("Identity", 8, &(rp->fields[0]));

      draw_code = si_s2i(redraw3Dnames, "Identity");
      if (draw_code == -1)
        fail;
      MakeInt(draw_code, &(rp->fields[1]));

      dlist_put(w, &f);

      /* load identity matrix */
      identitymatrix();
      return f;
   }
end


/*
 * MatrixMode(w, s)
 *
 */
"MatrixMode(argv[]){1} - use the matrix stack specified by s"

function{1} MatrixMode(argv[argc])
   abstract { return record }
   body {
      wbp w;
      int warg = 0, nfields, draw_code;
      tended char* temp;
      tended struct descrip f;
      tended struct b_record *rp;
      dptr constr = NULL;

      OptWindow(w);
      EnsureWindow3D(w);

      if (!constr && !(constr = rec_structor3d("gl_matrixmode")))
         syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      /*
       * create a record of the graphical object and its parameters
       */
      Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
      f.dword = D_Record;
      f.vword.bptr = (union block *)rp;
      MakeStr("MatrixMode", 10, &(rp->fields[0]));

      draw_code = si_s2i(redraw3Dnames, "MatrixMode");
      if (draw_code == -1)
        fail;
      MakeInt(draw_code, &(rp->fields[1]));

      /* convert parameter */
      if (!cnv:C_string(argv[warg],temp)) runerr(103,argv[warg]);

      /* the only "failure" is: the argument was illegal */
      switch (setmatrixmode(temp)) {
      case RunError: runerr(152, argv[warg]); break;
      case Failed: fail;
      }

      /* put parameter in the list */
      rp->fields[2] = argv[warg];
      dlist_put(w, &f);
      return f;
      }
end

/*
 * Texture(x) sets the current texture used in drawing 3D shapes.
 * Texture(R) reuses an existing texture.
 * Texture(s) sets a new texture from string s.
 * Texture(w1,w2) sets a new texture from window w2.
 * Texture(x, i) replace texture #i with what is in x.
 * Texture(x, R) replace R's texture with what is in x.
 * Texture(x, texturehandle) replaces a texture (and also sets
 * it as the current texture).
 * texturehandle is an integer or a (display list texture record).
 */

"Texture([w], x) - apply the texture defined by the string or window x as a texture "

function{1} Texture(argv[argc])
   abstract{ return record }
   body {
      wbp w, w2;
      wcp wc;
      int warg = 0, nfields, draw_code, i, saved_tex;
      tended char* tmp;
      tended struct descrip f;
      tended struct b_record *rp;
      dptr constr = NULL;
      C_integer theTexture=-1;

      OptWindow(w);
      EnsureWindow3D(w);
      wc = w->context;
      if (argc - warg < 1)/* missing texture source */
         runerr(103);

      if (!constr && !(constr = rec_structor3d("gl_texture")))
         syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      /*
       * create a record of the graphical object and its parameters
       *
       * to redraw a texture we must know the texture name assigned by opengl
       * This name is stored in wc->stex[wc->curtexture].texName
       * so we put wc->curtexture in the list.
       */

      draw_code = si_s2i(redraw3Dnames, "Texture");
      if (draw_code == -1)
        fail;
      Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
      MakeInt(draw_code, &(rp->fields[1]));
      if (argc > 0 && is:file(argv[0]))
         rp->fields[3] = argv[0];
      else
         rp->fields[3] = kywd_xwin[XKey_Window];

      MakeStr("Texture", 7, &(rp->fields[0]));
      f.dword = D_Record;
      f.vword.bptr = (union block *)rp;

      saved_tex = wc->curtexture;

      /*
       * Replace an existing texture "name".  In this case, we are setting
       * the current texture (integer handle) and then expecting the later
       * code which is processing argv[warg] to install on our handle.
       * But the later code would normally put in a new texture.
       */
      if (argc - warg > 1) {
         if (is:record(argv[warg+1])) {
            if (!istexture(&argv[warg+1]) ||
                !is:integer(BlkD(argv[warg+1],Record)->fields[2]))
               runerr(103, argv[warg+1]);
            /* Pull out the texture handle */
            theTexture = IntVal(BlkLoc(argv[warg+1])->Record.fields[2]);
            if ((theTexture<0) || (theTexture>=wc->display->ntextures)) fail;
            }
         else {
            if (!cnv:C_integer(argv[warg + 1], theTexture))
               runerr(101, argv[warg+1]);
            if ((theTexture<0) || (theTexture>=wc->display->ntextures)) fail;
            theTexture++; /* should be check, probably no need for ++ */
            }

         wc->curtexture = theTexture;
         }

      /*
       * Set the current texture.  It can either be set to a new texture
       * (via string or window argument) or it be set to an existing
       * texture (via integer code and display list Texture record).
       */

      /* check if the source is a record */
      else if (is:record(argv[warg])) {
         C_integer texhandle;

         if (!istexture(&argv[warg]) ||
             !is:integer(BlkD(argv[warg],Record)->fields[2]) ||
             !is:file(BlkD(argv[warg],Record)->fields[3]))
            runerr(103, argv[warg]);

         rp->fields[3] = BlkLoc(argv[warg])->Record.fields[3];

         /* Pull out the texture handle */
         texhandle = IntVal(BlkLoc(argv[warg])->Record.fields[2]);
         if (texhandle < 0 || texhandle >= wc->display->ntextures)
            fail;
         rp->fields[2] = BlkLoc(argv[warg])->Record.fields[2];
         bindtexture(w, texhandle);
         dlist_put(w, &f);
         return f;
         }

      /*
       * If the source texture is another window's contents...
       */
      if (is:file(argv[warg])) {
         if ((BlkD(argv[warg],File)->status & Fs_Window) == 0)
            runerr(140,argv[warg]);
         if ((BlkLoc(argv[warg])->File.status & (Fs_Read|Fs_Write)) == 0)
            runerr(142,argv[warg]);
         w2 = BlkLoc(argv[warg])->File.fd.wb;
         if (ISCLOSED(w2))
            runerr(142,argv[warg]);

         if (theTexture==-1){
            if (make_enough_texture_space(wc->display)==Failed) fail;
            wc->curtexture = wc->display->ntextures;
            }
         else
            wc->curtexture = theTexture;

         /* convert the window into a texture */
         if (w2->context->is_3D)
            i = texwindow3D(w, w2);
         else
            i = texwindow2D(w, w2);

         if (i==Succeeded) {
            if (wc->curtexture == wc->display->ntextures)
               wc->display->ntextures++;
            MakeInt(wc->curtexture, &(rp->fields[2]));
            dlist_put(w, &f);
            return f;
            }
         else {
            wc->curtexture = saved_tex;
            fail;
            }
         }
      else {
         /*
          * Otherwise it must be a string (probably, a filename).
          */
         if (!cnv:C_string(argv[warg], tmp)) runerr(103, argv[warg]);
         i = settexture(w, tmp, strlen(tmp), &f, theTexture, 1);

         if (i==Succeeded)
            return f;
         else
            fail;
         }
   }
end

/*
 * Texcoord (w, s) or Texture (w, L)
 */

"Texcoord(argv[]){1} - set texture coordinate to those defined by the string s or the list L "

function{1} Texcoord(argv[argc])
   abstract {
      return new list(string ++ integer ++ new list(real))
      }
   body {
      wbp w;
      wcp wc;
      int warg = 0, num;
      tended char* tmp;
      tended struct descrip f, mode;
      tended struct descrip d;
#ifdef Arrays
      tended struct b_realarray *ap;
#endif                                  /* Arrays */

      OptWindow(w);
      EnsureWindow3D(w);
      wc = w->context;
      num=argc-warg;
      if (num < 1) /* missing the texture coordinates */
         runerr(103);

      /* create a list */
      if (create3Dlisthdr(&f, "Texcoord", 8)!=Succeeded)
        fail;

      /* check if the argument is a list */
      if (is:list(argv[warg]))
         num = BlkD(argv[warg], List)->size;
      else {
         num = argc-warg;

         if (num == 1) { /* probably "auto" */
            if (!cnv:C_string(argv[warg], tmp))
               runerr(103, argv[warg]);
            if (!strcmp(tmp, "auto")) {
               wc->autogen = 1;
               wc->numtexcoords = 0;
               mode = onedesc;
               c_put(&f, &mode);
               dlist_put(w, &f);
               return f;
               }
            else fail;
            }
         }

      if (num % 2 != 0)                 /* two for each vertex */
         runerr(154);
      mode = zerodesc;
      c_put(&f, &mode);
      wc->autogen = 0;
      wc->numtexcoords = 0;
      if (cplist2realarray(&argv[warg], &d, 0, num, 0)!=Succeeded)
         runerr(305, argv[warg]);
#ifdef  Arrays
      ap = (struct b_realarray *) BlkD(d, List)->listhead;
      wc->texcoords = ap;
#endif                                  /* Arrays */
      wc->numtexcoords = num;
      c_put(&f, &d);

      dlist_put(w, &f);
      return f;
      }
end

/*
 * Normals (w, s) or Normals (w, L)
 */

"Normal(argv[]){1} - set texture coordinate to those defined by the string s or the list L "

function{1} Normals(argv[argc])
   abstract {
      return new list(string ++ integer ++ new list(real))
      }
   body {
      wbp w;
      wcp wc;
      int warg = 0, num;
      tended struct descrip f;
      tended struct descrip d;
#ifdef Arrays
      tended struct b_realarray *ap;
#endif                                  /* Arrays */

      OptWindow(w);
      EnsureWindow3D(w);
      wc = w->context;
      num=argc-warg;
      if (num < 1) /* missing the normals coordinates */
         runerr(103);

      /* create a list */
      if (create3Dlisthdr(&f, "Normals", 4)!=Succeeded)
        fail;

      /* check if the argument is a list */
      if (is:list(argv[warg]))
        num = BlkD(argv[warg], List)->size;
      else {
        num = argc-warg;
        }

      if (cplist2realarray(&argv[warg], &d, 0, num, 0) != Succeeded)
         runerr(305, argv[warg]);
#ifdef Arrays
      ap = (struct b_realarray *) BlkD(d, List)->listhead;
      wc->normals = ap;
#endif                                  /* Arrays */
      wc->numnormals = num;
      c_put(&f, &d);

      dlist_put(w, &f);
      return f;
      }
end

/*
 * Colors (w, c1, c2, ...) or Colors (w, L)
 */

"Colors(w, c1, c2, ...) - color the vertices of the polygons, lines and points drawn from now on, or give the colors in a list; Colors(w) turns them off"

function{0,1} Colors(argv[argc])
   abstract {
      return new list(string ++ integer ++ new list(real))
      }
   body {
      wbp w;
      int warg = 0;
      tended struct descrip f;

      OptWindow(w);
      EnsureWindow3D(w);
      /* each color is a string; none turns the colors off */
      switch (setcolors(w, argv + warg, argc - warg, &f)) {
         case Failed:   fail;
         case RunError: runerr(0);
         }
      dlist_put(w, &f);
      return f;
      }
end

/*
 * MultMatrix(w, L) - multiply the matrix by the 16 numbers of L.
 * MultMatrix(w, model, bone) - go to the place of a bone of a DrawModel()
 * record, which every redraw finds in the pose that the model has then.
 */

"MultMatrix(argv[]){1} - multiply transformation matrix by the list L "

function{1} MultMatrix(argv[argc])
   abstract {
      return new list(string ++ integer ++ new list(real) ++ any_value)
      }
   body {
      wbp w;
      int warg = 0, num;
      tended struct descrip f;
      tended struct descrip d;
#ifdef Arrays
      tended struct b_realarray *ap;
#endif                                  /* Arrays */

      OptWindow(w);
      EnsureWindow3D(w);
      if (argc-warg < 1) /* missing the matrix elements */
         runerr(103);

      /* create a list */
      if (create3Dlisthdr(&f, "MultMatrix", 4)!=Succeeded)
        fail;

      if (is:record(argv[warg])) {      /* the place of a model's bone */
         double place[16];
         if (argc - warg != 2) runerr(146);
         if (modelplace(&argv[warg], &argv[warg + 1], place) != Succeeded)
            runerr(0);
         c_put(&f, &argv[warg]);
         c_put(&f, &argv[warg + 1]);
         dlist_put(w, &f);
#if HAVE_LIBGL
         u3d_multmatrix(place);
#endif                                  /* HAVE_LIBGL */
         return f;
         }

      /* check if the argument is a list */
      if (is:list(argv[warg]))
        num= BlkD(argv[warg], List)->size;
      else {
        num = argc-warg;
        }

      /*
       * transformation matrix must have 16 values
       */
      if (num != 16 )
        runerr(305);

      if (cplist2realarray(&argv[warg], &d, 0, num, 0) != Succeeded)
        runerr(305, argv[warg]);
#ifdef Arrays
      ap = (struct b_realarray *) BlkD(d, List)->listhead;
#endif                                  /* Arrays */
      c_put(&f, &d);
      dlist_put(w, &f);
#if HAVE_LIBGL
      u3d_multmatrix(ap->a);
#endif                                  /* HAVE_LIBGL */
      return f;
      }
end


/*
 * Refresh(w)
 */

"Refresh(argv[]){1} - redraws the window"

function{1} Refresh(argv[argc])
   abstract{ return file }
   body {
      wbp w;
      int warg = 0;
      OptWindow(w);
      EnsureWindow3D(w);
      if (redraw3D(w) == RunError)
         runerr(0);
      ReturnWindow;

   }
end

/*
 * WindowContents(w)
 *
 */

"WindowContents(argv[]){1} - returns an Icon list of lists, which contains all objects drawn on window"

function{1} WindowContents(argv[argc])
   abstract{ return new list(any_value) }
   body {
      wbp w;
      int warg = 0;
      OptWindow(w);
      EnsureWindow3D(w);
      return w->window->funclist;

   }
end

"WSection(argv[]){1} - mark section"

function{1} WSection(argv[argc])
  abstract{ return file ++ integer}
  body {
      wbp w;
      int warg = 0, nfields, draw_code;
      tended struct descrip f;
      tended struct b_record *rp;
      tended char* tmp;
      dptr constr = NULL, constr2 = NULL;
      /*
       * Section one is the outer most section.
       * every new nested section increment one
       */
      static int section_depth=1;

      OptWindow(w);
      EnsureWindow3D(w);

      if (argc-warg==0) {       /* section ends */
         dlist_section(w, section_length(w));
         section_depth--;
         if (!(w->window->selectionenabled))
            return C_integer 1;   /* selection is off. no record need to be added */

         /*  selection is enabled. add a record to mark the end of the section  */
         if (!constr2 && !(constr2 = rec_structor3d("gl_endmark"))) {
            syserr("failed to create opengl record constructor");
            }
         nfields = (int) ((struct b_proc *)BlkLoc(*constr2))->nfields;

         /* create a record of the graphical object */
         Protect(rp = alcrecd(nfields, BlkLoc(*constr2)), runerr(0));
         f.dword = D_Record;
         f.vword.bptr = (union block *) rp;
         MakeStr("EndMark", 7, &(rp->fields[0]));

         draw_code = si_s2i(redraw3Dnames, "EndMark");
         if (draw_code == -1)
            fail;

         MakeInt(draw_code, &(rp->fields[1]));
         MakeInt(section_depth+1, &(rp->fields[2]));

         c_put(&(w->window->funclist), &f);

         return f;
         }

      if (argc - warg != 1)
         fail;

      if (!constr && !(constr = rec_structor3d("gl_mark"))) {
             syserr("failed to create opengl record constructor");
      }
      nfields = (int) BlkD(*constr, Proc)->nfields;

      if (!cnv:string(argv[warg], argv[warg]))
         runerr(103, argv[warg]);

         /* create a record of the graphical object */

      Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
      f.dword = D_Record;
      f.vword.bptr = (union block *) rp;
      MakeStr("Mark", 4, &(rp->fields[0]));

      draw_code = si_s2i(redraw3Dnames, "Mark");
      if (draw_code == -1)
         fail;
      MakeInt(draw_code, &(rp->fields[1]));

      rp->fields[2] = argv[warg];   /* section_name */
      rp->fields[3] = zerodesc;     /* skip */
      rp->fields[4] = nulldesc;     /* count, once the section is closed */

      MakeInt(section_depth, &(rp->fields[6]));
      section_depth++;

      if (w->window->selectionenabled) {
         /*  integer code for opengl selection */
         MakeInt(w->window->selectionnamecount, &(rp->fields[5]));

         if (w->window->selectionnamecount >= w->window->selectionnamelistsize) {
            SUSPEND_THREADS();
            if (w->window->selectionnamecount >= w->window->selectionnamelistsize) {
               w->window->selectionnamelistsize *=2;
               w->window->selectionnamelist=realloc(w->window->selectionnamelist,
                        w->window->selectionnamelistsize*sizeof(char*));
               if (w->window->selectionnamelist == NULL) fail;
               }
            RESUME_THREADS();
            }

         if (!cnv:C_string(argv[warg], tmp))
            runerr(103, argv[warg]);

         w->window->selectionnamelist[w->window->selectionnamecount] = strdup(tmp);
         w->window->selectionnamecount++;
         }
      else
        rp->fields[5]=zerodesc;

      dlist_put(w, &f);
      return f;
  }
end


/*
 * Shading(w, look, amount, color, params) - draw what follows with a look:
 * "default", "flat" (no lighting), "toon" (lighting in amount bands, 3 if
 * omitted) or "rim" (a glow at the edges of the given color, white if
 * omitted, and strength, 1 if omitted).  Or look is the source, in GLSL, of
 * a shader with vec3 shape(vec3 p), which moves the vertices, vec4
 * surface(vec4 color), which colors what is lit, or both.  Then params is a
 * table with the values of the uniforms it declares, by name; the record's
 * has them all.  The record's fields may be changed, and take effect when
 * the window is next redrawn; one that is not valid then is a run-time
 * error, as a shader that does not compile always is.
 */
"Shading(w, look, amount, color, params) - draw what follows with a look or a shader"

function{0,1} Shading(argv[argc])
   abstract{
      store[type(argv).tbl_key] = string
      store[type(argv).tbl_val] = real ++ integer ++ list ++ null
      return record
      }
   body {
      wbp w;
      int warg = 0, i, nfields, draw_code;
      tended struct b_record *rp;
      tended struct descrip f;
      dptr constr = NULL;

      OptWindow(w);
      EnsureWindow3D(w);

      if (!constr)
         if (!(constr = rec_structor3d("gl_shading")))
            syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
      f.dword = D_Record;
      f.vword.bptr = (union block *)rp;
      MakeStr("Shading", 7, &(rp->fields[0]));
      draw_code = si_s2i(redraw3Dnames, "Shading");
      if (draw_code == -1)
         fail;
      MakeInt(draw_code, &(rp->fields[1]));
      for (i = 0; i < 4; i++)
         rp->fields[2 + i] = (warg + i < argc) ? argv[warg + i] : nulldesc;

      makecurrent(w);
      switch (setlook(w, rp)) {
         case Failed:   fail;
         case RunError: runerr(0);
         }
      if (fillsettings(rp, 0) != Succeeded)
         runerr(0);
      dlist_put(w, &f);
      return f;
      }
end

/*
 * Fog(w, color, near, far) - draw what follows in fog: things fade into
 * color from distance near to distance far from the eye (0 and 100 if
 * omitted).  Fog(w) turns fog off.  The record's fields may be changed,
 * and take effect when the window is next redrawn; one that is not valid
 * then is a run-time error.
 */
"Fog(w, color, near, far) - draw what follows in fog"

function{0,1} Fog(argv[argc])
   abstract{ return record }
   body {
      wbp w;
      int warg = 0, i, nfields, draw_code;
      tended struct b_record *rp;
      tended struct descrip f;
      dptr constr = NULL;

      OptWindow(w);
      EnsureWindow3D(w);

      if (!constr)
         if (!(constr = rec_structor3d("gl_fog")))
            syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
      f.dword = D_Record;
      f.vword.bptr = (union block *)rp;
      MakeStr("Fog", 3, &(rp->fields[0]));
      draw_code = si_s2i(redraw3Dnames, "Fog");
      if (draw_code == -1)
         fail;
      MakeInt(draw_code, &(rp->fields[1]));
      for (i = 0; i < 3; i++)
         rp->fields[2 + i] = (warg + i < argc) ? argv[warg + i] : nulldesc;

      makecurrent(w);
      switch (setfog(w, rp)) {
         case Failed:   fail;
         case RunError: runerr(0);
         }
      dlist_put(w, &f);
      return f;
      }
end

/*
 * DrawModel(w, x, y, z, model, animation) - draw a model at x, y, z in
 * the pose of one of its animations.  The model is the name of a DirectX
 * .x text file or a glTF file (.gltf or .glb), which is read once however
 * many times it is drawn.  The record's animations field is a table of
 * the names of the model's animations and their lengths, in keys, its
 * bones field a table of the names of the bones of its skeleton, and its
 * parts field one of the names of its materials.  A null
 * animation draws the model in the pose it was made in.  The record's
 * other fields (frame, speed, loop, clock, fade, animation2, mix and
 * above) start out null: the
 * animation plays by itself as long as the window is redrawn, and starts
 * again at its end.
 * Fails if the file cannot be read or it has no such animation.  A field
 * that is not valid is a run-time error at the next redraw.
 */
"DrawModel(w, x, y, z, model, animation) - draw an animated model"

function{0,1} DrawModel(argv[argc])
   abstract{ return record }
   body {
      wbp w;
      wcp wc;
      int warg = 0, i, k, n, nfields, draw_code;
      double d, lim[6];
      char *name;
      tended char *s, *key;
      tended struct b_record *rp;
      tended struct descrip f;
      tended struct descrip anims, bones, parts, rate, bounds;
      tended union block *bp;
      tended struct b_telem *te;
      union block **pd;
      uword hn;
      int res;
      dptr constr = NULL;

      OptWindow(w);
      EnsureWindow3D(w);
      wc = w->context;
      if (wc->dim == 2 || wc->overlay) runerr(150);
      if (argc - warg < 4) runerr(146);
      for (i = 0; i < 3; i++)
         if (!cnv:C_double(argv[warg + i], d)) runerr(102, argv[warg + i]);
      if (!cnv:C_string(argv[warg + 3], s)) runerr(103, argv[warg + 3]);
      if (warg + 4 < argc && !is:null(argv[warg + 4]) &&
          !is:string(argv[warg + 4]))
         runerr(103, argv[warg + 4]);

      /*
       * The table of the animations and their lengths, then those of
       * the bones and the parts, whose values are null.
       */
      for (k = 0; k < 3; k++) {
         n = (k == 0) ? modelanimation(s, -1, NULL, NULL) :
             (k == 1) ? modelbone(s, -1, NULL) : modelmat(s, -1, NULL);
         if (n < 0)
            fail;
         bp = hmake(T_Table, (word)0, (word)n);
         if (bp == NULL) runerr(0);
         bp->Table.defvalue = nulldesc;
         if (k == 2) {
            parts.dword = D_Table;
            BlkLoc(parts) = bp;
            }
         else if (k == 1) {
            bones.dword = D_Table;
            BlkLoc(bones) = bp;
            }
         else {
            anims.dword = D_Table;
            BlkLoc(anims) = bp;
            }
         for (i = 0; i < n; i++) {
            /* s may have moved */
            if (!cnv:C_string(argv[warg + 3], s)) runerr(103, argv[warg + 3]);
            name = NULL;
            if (k == 2)
               (void) modelmat(s, i, &name);
            else if (k == 1)
               (void) modelbone(s, i, &name);
            else
               (void) modelanimation(s, i, &name, &d);
            if (name == NULL)
               continue;
            Protect(te = alctelem(), runerr(0));
            te->tval = nulldesc;
            te->tref = emptystr;
            Protect(key = alcstr(name, strlen(name)), runerr(0));
            StrLoc(te->tref) = key;
            SetStrLen(te->tref, strlen(name));
            if (!k) {
               MakeRealAlc(d, &f);
               te->tval = f;
               }
            hn = hash(&te->tref);
            pd = memb(bp, &te->tref, hn, &res);
            if (res == 0) {
               Blk(bp, Table)->size++;
               te->clink = *pd;
               *pd = (union block *)te;
               te->hashnum = hn;
               if (TooCrowded(bp))
                  hgrow(bp);
               }
            }
         }

      if (!cnv:C_string(argv[warg + 3], s)) runerr(103, argv[warg + 3]);
      if (modelrate(s, &d) != Succeeded || modelbounds(s, lim) != Succeeded)
         fail;
      MakeRealAlc(d, &rate);

      Protect(BlkLoc(bounds) = (union block *)alclist(0, 6), runerr(0));
      bounds.dword = D_List;
      for (i = 0; i < 6; i++) {
         MakeRealAlc(lim[i], &f);
         c_put(&bounds, &f);
         }

      if (!constr)
         if (!(constr = rec_structor3d("gl_model")))
            syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
      f.dword = D_Record;
      f.vword.bptr = (union block *)rp;
      MakeStr("DrawModel", 9, &(rp->fields[0]));
      draw_code = si_s2i(redraw3Dnames, "DrawModel");
      if (draw_code == -1)
         fail;
      MakeInt(draw_code, &(rp->fields[1]));
      for (i = 0; i < 5; i++)
         rp->fields[2 + i] = (warg + i < argc) ? argv[warg + i] : nulldesc;
      for (i = 7; i < nfields; i++)
         rp->fields[i] = nulldesc;
      rp->fields[12] = anims;
      rp->fields[13] = bones;
      rp->fields[15] = rate;
      rp->fields[16] = bounds;
      rp->fields[17] = parts;

      /* a bad field fails here rather than at every redraw */
      makecurrent(w);
      if (drawmodel(w, rp) != Succeeded)
         fail;
      dlist_put(w, &f);
      if (w->window->buffermode)
         showdraw3d(w);
      return f;
      }
end

/*
 * BonePlace(model, bone, x, y, z) - where the point x, y, z of a bone of a
 * DrawModel() record is in the scene, as a list of three reals: what is
 * drawn there after MultMatrix(w, model, bone).  They are 0 by default,
 * which is the place of the bone.  It is that of the last redraw, and
 * fails if the model has not been drawn for a while.
 */
"BonePlace(model, bone, x, y, z) - the place of a model's bone in the scene"

function{0,1} BonePlace(model, bone, x, y, z)
   if !def:C_double(x, 0.0) then runerr(102, x)
   if !def:C_double(y, 0.0) then runerr(102, y)
   if !def:C_double(z, 0.0) then runerr(102, z)
   abstract{ return new list(real) }
   body {
      tended struct descrip L, f;
      double p[3];
      int i;

      p[0] = x; p[1] = y; p[2] = z;
      switch (bonepoint(&model, &bone, p)) {
         case Failed:   fail;
         case RunError: runerr(0);
         }
      Protect(BlkLoc(L) = (union block *)alclist(0, 3), runerr(0));
      L.dword = D_List;
      for (i = 0; i < 3; i++) {
         MakeRealAlc(p[i], &f);
         c_put(&L, &f);
         }
      return L;
      }
end

/*
 * DrawSection(w, x, y, z, sec) - draw a copy of the section sec, what
 * WSection(w, name) returned, moved by x, y, z.  It is drawn with the
 * attributes in effect here, but for those that the section itself sets,
 * and follows the section when that changes.  Setting skip to 1 in the
 * section's record hides only the section, and in the record returned
 * here only the copy.
 */
"DrawSection(w, x, y, z, sec) - draw a copy of a section, moved by x, y, z"

function{1} DrawSection(argv[argc])
   abstract{ return record }
   body {
      wbp w;
      int warg = 0, i;
      double d;
      tended struct b_record *rp;
      tended struct descrip f;
      dptr constr = NULL;

      OptWindow(w);
      EnsureWindow3D(w);
      if (argc - warg != 4) runerr(146);
      for (i = 0; i < 3; i++) {
         if (is:null(argv[warg + i]))
            argv[warg + i] = zerodesc;
         if (!cnv:C_double(argv[warg + i], d)) runerr(102, argv[warg + i]);
         }
      if (checksection(w, &argv[warg + 3]) != Succeeded)
         runerr(0);

      if (!constr && !(constr = rec_structor3d("gl_section")))
         syserr("failed to create opengl record constructor");
      Protect(rp = alcrecd(BlkD(*constr, Proc)->nfields, BlkLoc(*constr)),
              runerr(0));
      f.dword = D_Record;
      f.vword.bptr = (union block *)rp;
      MakeStr("DrawSection", 11, &(rp->fields[0]));
      MakeInt(si_s2i(redraw3Dnames, "DrawSection"), &(rp->fields[1]));
      for (i = 0; i < 4; i++)
         rp->fields[2 + i] = argv[warg + i];
      rp->fields[6] = zerodesc;         /* skip */
      dlist_put(w, &f);
      if (w->window->buffermode == IMMEDIATE3D)
         redraw3D(w);
      return f;
      }
end

/*
 * DrawParticles(w, x, y, z, kind) - draw an emitter of particles at x, y,
 * z: "smoke" (the default), "flame", "spark", "dust", "steam", "rain" or
 * "snow".  The renderer moves and fades the particles by
 * their age, so they animate as long as the window is redrawn.  The
 * record's other fields (rate, burst, life, size, speed, spread, area,
 * dx, dy, dz, color and clock) start out null, which gives the kind's
 * defaults, and may be changed at any time.  A field that is not valid
 * is a run-time error at the next redraw.
 */
"DrawParticles(w, x, y, z, kind) - draw an emitter of particles"

function{0,1} DrawParticles(argv[argc])
   abstract{ return record }
   body {
      wbp w;
      wcp wc;
      int warg = 0, i, nfields, draw_code;
      double d;
      tended struct b_record *rp;
      tended struct descrip f;
      dptr constr = NULL;

      OptWindow(w);
      EnsureWindow3D(w);
      wc = w->context;
      if (wc->dim == 2 || wc->overlay) runerr(150);
      if (argc - warg < 3) runerr(146);
      for (i = 0; i < 3; i++)
         if (!cnv:C_double(argv[warg + i], d)) runerr(102, argv[warg + i]);

      if (!constr)
         if (!(constr = rec_structor3d("gl_particles")))
            syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
      f.dword = D_Record;
      f.vword.bptr = (union block *)rp;
      MakeStr("DrawParticles", 13, &(rp->fields[0]));
      draw_code = si_s2i(redraw3Dnames, "DrawParticles");
      if (draw_code == -1)
         fail;
      MakeInt(draw_code, &(rp->fields[1]));
      for (i = 0; i < 4; i++)
         rp->fields[2 + i] = (warg + i < argc) ? argv[warg + i] : nulldesc;
      for (i = 6; i < nfields; i++)
         rp->fields[i] = nulldesc;

      /* a bad field is found here rather than at every redraw */
      makecurrent(w);
      switch (drawparticles(w, rp)) {
         case Failed:   fail;
         case RunError: runerr(0);
         }
      dlist_put(w, &f);
      if (w->window->buffermode)
         showdraw3d(w);
      return f;
      }
end

/*
 * Effect(w, kind, amount, color, params) - add a pass over the whole frame,
 * made after everything else is drawn: "bloom" (amount is its strength),
 * "outline" (its thickness in pixels, in color), "blur" (its radius in
 * pixels), "grade" (the saturation, tinted by color) or "vignette" (its
 * strength, towards color).  Or kind is the source of a shader with vec4
 * screen(vec4 color, vec2 at), which gives the new color of each point, and
 * params is as for Shading().  Null fields give the kind's defaults; with
 * no kind the effects before it in the display list are taken away.  A
 * field that is not valid is a run-time error at the next redraw.
 */
"Effect(w, kind, amount, color, params) - add a pass over the whole frame"

function{0,1} Effect(argv[argc])
   abstract{
      store[type(argv).tbl_key] = string
      store[type(argv).tbl_val] = real ++ integer ++ list ++ null
      return record
      }
   body {
      wbp w;
      int warg = 0, i, nfields, draw_code;
      tended struct b_record *rp;
      tended struct descrip f;
      dptr constr = NULL;

      OptWindow(w);
      EnsureWindow3D(w);

      if (!constr)
         if (!(constr = rec_structor3d("gl_effect")))
            syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
      f.dword = D_Record;
      f.vword.bptr = (union block *)rp;
      MakeStr("Effect", 6, &(rp->fields[0]));
      draw_code = si_s2i(redraw3Dnames, "Effect");
      if (draw_code == -1)
         fail;
      MakeInt(draw_code, &(rp->fields[1]));
      for (i = 0; i < 4; i++)
         rp->fields[2 + i] = (warg + i < argc) ? argv[warg + i] : nulldesc;

      /* a bad field is found here rather than at every redraw */
      makecurrent(w);
      switch (applyeffect(w, rp)) {
         case Failed:   fail;
         case RunError: runerr(0);
         }
      if (fillsettings(rp, 1) != Succeeded)
         runerr(0);
      dlist_put(w, &f);
      /* the whole frame changes, so it is drawn again */
      if (w->window->buffermode) {
         redraw3D(w);
         }
      return f;
      }
end

/*
 * Skybox(w, top, horizon, bottom) - draw a sky behind the scene, in
 * colors that go from top, overhead, through horizon to bottom, below.
 * A null horizon is the top color paled, and a null bottom the horizon.
 * Skybox(w, s) with s the name of an image file, or the record of a
 * Texture(), draws that image all around instead, as a panorama: its
 * width goes once around and its height from straight down to straight
 * up.  The texture field of the record holds the Texture() record, or
 * the handle of the texture made from the file.  Another value there, or a
 * color field that is not valid, is a run-time error at the next redraw.
 */
"Skybox(w, top, horizon, bottom) - draw a sky behind the scene"

function{0,1} Skybox(argv[argc])
   abstract{ return record }
   body {
      wbp w;
      int warg = 0, i, nfields, draw_code;
      tended struct b_record *rp;
      tended struct descrip f;
      dptr constr = NULL;

      OptWindow(w);
      EnsureWindow3D(w);
      if (argc - warg < 1) runerr(103);

      if (!constr)
         if (!(constr = rec_structor3d("gl_skybox")))
            syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
      f.dword = D_Record;
      f.vword.bptr = (union block *)rp;
      MakeStr("Skybox", 6, &(rp->fields[0]));
      draw_code = si_s2i(redraw3Dnames, "Skybox");
      if (draw_code == -1)
         fail;
      MakeInt(draw_code, &(rp->fields[1]));
      for (i = 0; i < 3; i++)
         rp->fields[2 + i] = (warg + i < argc) ? argv[warg + i] : nulldesc;
      rp->fields[5] = nulldesc;

      /* a bad field is found here rather than at every redraw */
      makecurrent(w);
      switch (setskybox(w, rp)) {
         case Failed:   fail;
         case RunError: runerr(0);
         }
      dlist_put(w, &f);
      if (w->window->buffermode)
         showdraw3d(w);
      return f;
      }
end

/*
 * Shadows(w, amount, size, light) - cast shadows from lights.  Where a
 * light is blocked, amount of its light is taken away (default 0.7; 0
 * turns shadows off).  A null size casts shadows from all that is drawn;
 * a size casts them within that distance of the point the eye looks at.
 * light is a light number or a list of up to four; a null light is the
 * first light that is on and casts shadows, a directional light or a
 * spot.  A field that is not valid is a run-time error at the next
 * redraw.
 */
"Shadows(w, amount, size, light) - cast shadows from lights"

function{0,1} Shadows(argv[argc])
   abstract{ return record }
   body {
      wbp w;
      int warg = 0, i, nfields, draw_code;
      tended struct b_record *rp;
      tended struct descrip f;
      dptr constr = NULL;

      OptWindow(w);
      EnsureWindow3D(w);

      if (!constr)
         if (!(constr = rec_structor3d("gl_shadows")))
            syserr("failed to create opengl record constructor");
      nfields = (int) BlkD(*constr, Proc)->nfields;

      Protect(rp = alcrecd(nfields, BlkLoc(*constr)), runerr(0));
      f.dword = D_Record;
      f.vword.bptr = (union block *)rp;
      MakeStr("Shadows", 7, &(rp->fields[0]));
      draw_code = si_s2i(redraw3Dnames, "Shadows");
      if (draw_code == -1)
         fail;
      MakeInt(draw_code, &(rp->fields[1]));
      for (i = 0; i < 3; i++)
         rp->fields[2 + i] = (warg + i < argc) ? argv[warg + i] : nulldesc;

      /* a bad field is found here rather than at every redraw */
      makecurrent(w);
      switch (applyshadows(w, rp)) {
         case Failed:   fail;
         case RunError: runerr(0);
         }
      dlist_put(w, &f);
      /* the whole frame changes, so it is drawn again */
      if (w->window->buffermode) {
         redraw3D(w);
         }
      return f;
      }
end

#else                                   /* Graphics3D */
MissingFuncV(DrawTorus)
MissingFuncV(DrawCube)
MissingFuncV(DrawSphere)
MissingFuncV(DrawCylinder)
MissingFuncV(DrawDisk)
MissingFuncV(Eye)
MissingFuncV(PushMatrix)
MissingFuncV(PushRotate)
MissingFuncV(PushScale)
MissingFuncV(PushTranslate)
MissingFuncV(PopMatrix)
MissingFuncV(IdentityMatrix)
MissingFuncV(MatrixMode)
MissingFunc5(BonePlace)
MissingFuncV(MultMatrix)
MissingFuncV(Normals)
MissingFuncV(Colors)
MissingFuncV(Scale)
MissingFuncV(Rotate)
MissingFuncV(Translate)
MissingFuncV(Texture)
MissingFuncV(Texcoord)
MissingFuncV(Refresh)
MissingFuncV(WindowContents)
MissingFuncV(WSection)
MissingFuncV(Shading)
MissingFuncV(Fog)
MissingFuncV(DrawModel)
MissingFuncV(DrawParticles)
MissingFuncV(DrawSection)
MissingFuncV(Effect)
MissingFuncV(Skybox)
MissingFuncV(Shadows)
#endif                                  /* Graphics3D */

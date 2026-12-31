:title: A Shader-Based Renderer for Unicon 3D Graphics
:author: Jafar Al-Gharaibeh
:trnumber: 30
:date: December 2026
:copyright: 2026, Jafar Al-Gharaibeh
:abstract: Unicon 3D graphics are drawn with the OpenGL 3.3 core
   profile, where everything is drawn by shaders. This report
   describes that renderer, which is built to take other
   graphics backends as well. A frontend keeps
   the matrix stacks, materials and lights, tessellates the
   built-in shapes, lays out 3D text with FreeType, and does
   picking on the CPU. A small backend turns that into vertex
   buffers, textures and a few shader programs. OpenGL 3.3 is the
   floor; macOS gets 4.1. Existing programs run unchanged.
   The report also covers the fovangle attribute, which sets
   the view angle, the new fullscreen attribute, and new
   functions for what only shaders draw: Shading(), which picks
   one of a few built-in looks, Fog(), DrawParticles(), Effect(),
   Skybox() and Shadows(), DrawModel(), which draws animated
   models from DirectX .x and glTF 2.0 files, Colors(), which
   colors vertices, and DrawSection(), which draws copies of a
   section. A program can also give Shading() and Effect()
   shaders of its own, and draw over the scene in the window's
   pixels.
:keywords: Unicon, 3D graphics, OpenGL, core profile, shaders, GLSL,
   FreeType, picking, glTF, SDL, macOS, technical report.
:docclass: report

.. _sec-intro:

1. Introduction
===============

This report describes the shader-based renderer for Unicon 3D
graphics: why it exists, how to use it, how it is built, and how
its pictures differ from those of earlier Unicon releases, which
drew with the fixed-function pipeline of OpenGL 1.x. It
is formatted as a Unicon Technical Report :cite:`Jeffery:UTR15`.
The 3D graphics facilities themselves (``DrawSphere()``,
``Eye()``, ``WSection()``, ``Texture()`` and the rest) are
described in UTR 9 :cite:`Martinez:UTR9` and in *Programming with
Unicon* :cite:`Jeffery:PwU`. Nothing in those documents changes
here: the programs they describe run unchanged.

The frontend is ``src/runtime/r3dfront.ri``, the OpenGL
backend is ``src/runtime/rglcore.ri``, and ``src/runtime/ropengl.ri``
connects them to the 3D functions. The tests are in
``tests/opengl``.

.. _sec-summary:

1.1 Language-level changes
--------------------------

Programs written for earlier releases run unchanged. The
language gains ten functions. Eight of them put a record on
the display list and return it, as the other 3D drawing
functions do; changing a field of the record changes the next
redraw, and a field that is not valid then is a run-time error
at the next ``Refresh()``, as for any display-list record
(:ref:`section 3 <sec-principles>`). ``Colors()`` puts a list
there, as ``Normals()`` does, and ``BonePlace()`` draws nothing.

- ``Shading(W, look, amount, color, params)``, record
  ``gl_shading``: draws what follows in a built-in look,
  ``default``, ``flat``, ``toon`` or ``rim``
  (:ref:`section 7.8 <sec-looks>`), or, when ``look`` is the
  source of a shader, with that shader, whose settings are in
  the table ``params`` (:ref:`section 7.16 <sec-shaders>`).
- ``Fog(W, color, near, far)``, record ``gl_fog``: fades what
  follows into ``color`` with distance; ``Fog(W)`` turns fog
  off (:ref:`section 7.8 <sec-looks>`).
- ``DrawParticles(W, x, y, z, kind)``, record ``gl_particles``:
  an emitter of smoke, flame, spark, dust, steam, rain or snow
  particles (:ref:`section 7.9 <sec-particles>`).
- ``Effect(W, kind, amount, color, params)``, record
  ``gl_effect``: a pass over the finished frame, ``bloom``,
  ``outline``, ``blur``, ``grade`` or ``vignette``
  (:ref:`section 7.10 <sec-effects>`), or a shader
  (:ref:`section 7.16 <sec-shaders>`).
- ``Skybox(W, top, horizon, bottom)`` or ``Skybox(W, s)``,
  record ``gl_skybox``: a gradient sky, or a panorama from an
  image file or texture, behind the scene
  (:ref:`section 7.11 <sec-skybox>`).
- ``Shadows(W, amount, size, light)``, record ``gl_shadows``:
  shadows cast by a light, or by up to four when ``light`` is a
  list of light numbers (:ref:`section 7.12 <sec-shadows>`).
- ``DrawModel(W, x, y, z, model, animation)``, record
  ``gl_model``: an animated model from a DirectX ``.x`` text
  file or a glTF 2.0 file (``.gltf`` or ``.glb``), whose fields
  select the animation and its frame, speed, looping and fades,
  mix a second animation in, move single bones, recolor, texture
  or hide single parts, and say how large the model is
  (:ref:`section 7.13 <sec-models>`).
- ``MultMatrix(W, model, bone)``, new with these arguments, goes to
  the place of a bone of a ``DrawModel()`` record, so that a figure
  carries what is drawn next (:ref:`section 7.13 <sec-models>`).
- ``BonePlace(model, bone, x, y, z)`` returns a list of three
  reals: where a bone of a ``DrawModel()`` record, or the point
  ``x``, ``y``, ``z`` beside it, is in the scene
  (:ref:`section 7.13 <sec-models>`).
- ``Colors(W, c1, c2, ...)`` or ``Colors(W, L)``: colors of
  their own for the vertices of the polygons, lines and points
  drawn from then on, in place of the diffuse color;
  ``Colors(W)`` turns them off
  (:ref:`section 7.15 <sec-colors>`).
- ``DrawSection(W, x, y, z, section)``, record ``gl_section``:
  draws a copy of what a ``WSection()`` holds at another place
  (:ref:`section 7.17 <sec-sections>`).

``DrawString()`` on a 3D window returns its display-list record, as the
other 3D drawing functions do. It joins the letters of scripts such
as Arabic, and draws them from right to left. ``Font()`` takes the
families of the system's fonts and the names of font files there, and
fails when a file does not exist (:ref:`section 7.6 <sec-text>`).

The sound functions have one form in every build
(:ref:`section 7.20 <sec-sound>`):

- ``PlayAudio(W, x, attributes...)`` plays a sound file, or a list
  of samples, and returns the number of the sound. ``W``, a 3D
  window, can be left out. The attributes are ``loop``,
  ``volume``, ``pitch``, ``rate``, and ``at`` and ``reach``, which
  place the sound in the scene. When it fails, ``&errortext`` says
  why.
- ``VAttrib(n, attributes...)`` sets or gets the attributes of the
  sound ``n`` while it plays, and fails once it has ended.
- ``StopAudio(n)`` stops the sound ``n``; ``StopAudio()`` stops all
  that loop.
- ``&features`` has ``"Opus audio"``, and the preprocessor symbol
  ``_OPUS`` is defined, where ``PlayAudio()`` plays Opus files.

These window attributes are new or change:

- ``light0`` to ``light7`` take five more words: ``from x,y,z``
  makes a light come from that direction of the scene wherever
  the eye looks, ``point x,y,z``
  makes a light a point light at that position, ``spot
  dx,dy,dz`` makes a point light a spot aimed that way,
  ``cutoff`` gives a spot's half angle in degrees, and
  ``attenuation c,l,q`` says how a point light weakens with
  distance. Reading a light back gives them when they are set
  (:ref:`section 7.2 <sec-lighting>`).
- ``overlay``, new, is ``on`` or ``off``. With it on, the 2D
  drawing functions draw over the scene, in the pixels of the
  window, and every redraw draws it again
  (:ref:`section 7.18 <sec-overlay>`).
- ``layer``, new, is an integer, 0 by default. What is drawn in
  the overlay, or is see-through, is in front of what is drawn
  in a lower layer (:ref:`section 7.18 <sec-overlay>`).
- ``fovangle`` sets the vertical angle of view in degrees; 0
  restores the default view (:ref:`section 9 <sec-view>`).
- ``resolution``, new, sets with how many pixels the scene of a 3D
  window with ``buffer=on`` is drawn, before it is enlarged to the
  window's size (:ref:`section 9 <sec-view>`).
- ``texfilter``, new, is ``nearest``, the default, or ``linear``,
  and says whether a texture that is drawn larger than its image
  shows its texels as squares or blends them
  (:ref:`section 7.3 <sec-textures>`).
- ``inputmask`` takes one more letter: with ``f`` in it,
  ``Event()`` returns -15 when the window loses the keyboard focus
  and -16 when it gets it.
- ``fullscreen``, new, is ``on`` or ``off`` and makes a 2D or 3D
  window fill the screen (:ref:`section 10 <sec-fullscreen>`).

Textures keep the alpha of PNG files and the transparent pixels
of image strings and GIF files, and draws that are see-through,
by the alpha of their color or of their texture, are drawn after
all others, the farthest first
(:ref:`section 7.14 <sec-seethrough>`).

A 3D window can be drawn in through several bindings, such as
those that ``Clone()`` makes, each with attributes of its own
(:ref:`section 7.19 <sec-clones>`). ``EraseArea()`` of a 3D
window sets back the color and the other attributes that say how
one thing is drawn, at once
(:ref:`section 11 <sec-diffs>`). When a window loses the
keyboard focus, the keys that are down in it are reported as
released. A key that types a letter of any script, such as Arabic
or Greek, is a string of that letter, in UTF-8, with X11 and SDL
graphics; its release is minus the sum of 128 and the number of the
character.

Three run-time errors concern the new functions: 156, "section is
open, or not one of this window", 157, "sections drawn in each
other too deep", and 205 for a shader that does not compile, with
the line and the compiler's message in ``&errortext``.

A 3D window needs an OpenGL 3.3 core profile; where there is
none, ``open()`` fails (:ref:`section 4 <sec-use>`). In the
``graphics3d`` package of ``uni/3d``,
``SkinnedModelObject3D(name, "native")`` draws a skinned model
with ``DrawModel()``, from a ``.x`` file or a glTF file
(:ref:`section 7.13 <sec-models>`). There
are no new keywords and no new syntax.

.. _sec-motivation:

2. Motivation
=============

Every 3D window in Unicon was drawn by the fixed-function
pipeline: ``glBegin()`` and ``glEnd()``, the OpenGL matrix
stacks, ``glLight*()`` and ``glMaterial*()``, GLU quadrics for
spheres, cylinders and disks, texture coordinate generation,
``glRenderMode(GL_SELECT)`` for picking, and FTGL :cite:`FTGL`
for 3D text. All of these belong to OpenGL 2.1 :cite:`GL21`
and earlier. OpenGL 3.x deprecated them, and the core profile
of OpenGL 3.3 :cite:`GL33` does not have them at all.

Unicon draws 3D graphics with modern OpenGL instead, where
everything is drawn by shaders. That has three parts.

**A newer OpenGL.** The renderer is written against the core
profile of OpenGL 3.3. It is the oldest version that has
everything the renderer needs, and the newest that nearly every
current driver offers, so 3.3 is the floor. Newer versions are
used for what they add, on top of the same code, when a driver
has them. On macOS the core profile is the only way past
OpenGL 2.1: Apple offers a legacy 2.1 context or a core
context up to 4.1 :cite:`GL41`, so the same renderer also gives
macOS modern OpenGL.

**Shaders.** Once every primitive is drawn by a shader, the
shader can do more than the fixed-function pipeline could. There
are built-in looks and fog, set from Unicon with
``Shading()`` and ``Fog()`` (:ref:`section 7.8 <sec-looks>`),
with no shader code in the program, particles for smoke,
fire and sparks (:ref:`section 7.9 <sec-particles>`), and
effects over the whole frame, such as bloom and outlines
(:ref:`section 7.10 <sec-effects>`), a sky behind the scene
(:ref:`section 7.11 <sec-skybox>`), and shadows
(:ref:`section 7.12 <sec-shadows>`). Animated models are skinned
by the vertex shader (:ref:`section 7.13 <sec-models>`). Where
these fall short, a program can write shaders of its own
(:ref:`section 7.16 <sec-shaders>`).

**A frontend separate from its backend.** The renderer keeps its
own matrices, lights and meshes, and hands the graphics API only
vertices and a small description of state. The language-level
facilities sit in a frontend; the graphics API sits in a
backend, the same split that 2D graphics already has between
its X11, SDL and Windows code. A second backend, such as one
built on the SDL GPU API (Metal on macOS, Direct3D 12 on
Windows, Vulkan elsewhere), can then be added without touching
the frontend.

One rule holds throughout: **no breaking changes at the language
level.** Programs keep using the same functions,
attributes and display-list records. Images do not have to be
pixel-identical to those of earlier releases. What programs can
observe or rely on must stay: matrix and light semantics,
attribute values, picking results, the display list itself.

.. _sec-principles:

3. Design principles
====================

**The display list is still walked on every redraw.** A 3D
window keeps a Unicon list of records and lists, returned by
``WindowContents()``. Programs hold those entries and change
their fields, then call ``Refresh()``. The renderer cannot see
such changes, because Unicon records and lists have no write
barrier. So it reads every entry on every redraw, and uses
nothing kept from an earlier redraw that a program could have
changed since. A field that is not valid when it is read is a
run-time error, with the number and offending value of the
check that refuses it: 102 for a coordinate that is not a
number, for example. Drawing stops at that entry, and the next
``Refresh()`` raises the error; a redraw that is not asked for
by ``Refresh()``, such as one after ``Eye()`` or a resize,
raises none.

**Cache only what depends on parameters alone.** A mesh is kept
only if it is fully determined by the numbers it was built
from, and it is looked up by those numbers each time. A sphere
of a given number of slices and rings is the same mesh whatever
its center or radius.
A large batch of polygons is kept the same way, looked up by
its coordinates.

**The frontend makes no graphics calls.** Matrix arithmetic,
lighting state, tessellation, polygon triangulation, glyph
outlines and picking are plain C code. The backend has a small
set of entry points: make and free contexts, meshes, models and textures,
set the viewport, clear, draw, draw particles, the sky, effects,
shadows and models, and compile the shaders of programs.

.. _sec-use:

4. Requirements
===============

Every build with 3D graphics draws with this renderer: X11, SDL
and native Windows builds alike. A 3D window needs an OpenGL 3.3
core profile from the driver. ``WAttrib(w, "glversion")`` reports
the OpenGL context the window actually got, and ``glvendor`` and
``glrenderer`` report the driver. With Mesa on Linux, for
example, the version string contains ``(Core Profile)``.

Where the driver has no OpenGL 3.3 core profile, or the OpenGL
functions the backend needs cannot be found, ``open()`` of a 3D
window fails and sets ``&errortext``:

::

   window system error: no OpenGL 3.3 core profile

An SDL build draws with OpenGL ES 3.0 :cite:`GLES30` instead when
the environment variable ``UNICON_GLES`` is ``1`` when the program
starts. The renderer and its shaders are the same, and so is what
is drawn.
``glversion`` then begins with ``OpenGL ES``, and where no such
context can be made, ``open()`` fails with

::

   window system error: no OpenGL ES 3.0

X11 and native Windows builds draw with OpenGL only.

Mesa's software renderer has a core profile, so a machine with no
graphics hardware can still open 3D windows. Indirect rendering
to a remote X display, as with ``ssh -X``, usually offers no core
profile.

3D text needs FreeType :cite:`FreeType`, which the Xft and SDL
text paths already use. In a build without it 3D text draws nothing.

.. _sec-example:

5. An example
=============

The program below opens a 3D window, draws five shapes, and sets
a 60 degree view. The ``+`` and ``-`` keys narrow and widen the
view, ``f`` toggles fullscreen, and ``q`` or Escape quits.

.. code-block:: unicon

   procedure main()
      local w, fov
      w := open("shapes", "gl", "size=480,360", "bg=black") |
         stop("no 3D window: ", &errortext)
      write("OpenGL ", WAttrib(w, "glversion"))
      WAttrib(w, "fovangle=60")

      Fg(w, "red");    DrawCube(w, -0.8, 0.4, -3.0, 0.5)
      Fg(w, "green");  DrawSphere(w, 0.0, 0.4, -3.0, 0.3)
      Fg(w, "blue");   DrawCylinder(w, 0.8, 0.2, -3.0, 0.4, 0.2, 0.2)
      Fg(w, "yellow"); DrawTorus(w, -0.6, -0.5, -3.0, 0.1, 0.3)
      Fg(w, "cyan");   DrawDisk(w, 0.6, -0.5, -3.0, 0.1, 0.3)

      repeat case Event(w) of {
         "+": if (fov := WAttrib(w, "fovangle")) > 10 then
                 WAttrib(w, "fovangle=" || (fov - 10))
         "-": if (fov := WAttrib(w, "fovangle")) < 170 then
                 WAttrib(w, "fovangle=" || (fov + 10))
         "f": WAttrib(w, "fullscreen=" ||
                 (if WAttrib(w, "fullscreen") == "on" then "off"
                  else "on"))
         "q" | "\e": break
         }
      close(w)
   end

Run it as ``./shapes``. The first line of output tells which
context the window got. Setting ``fovangle`` redraws the window,
so the keys need no ``Refresh()``.

.. figure:: utr30/shapes.png

   The example, drawn by Mesa's software renderer.

For the newer features, ``uni/gprogs/gltour.icn`` flies a camera
through a small scene and adds a look, fog, a sky, shadows,
particles and effects one at a time, each with a caption naming
the call that adds it. Build it in ``uni/gprogs`` and run it there
as ``./gltour``; the window's title shows the frame
rate, and at the end it writes the averages that
:ref:`section 12.2 <sec-fps>` lists.

.. _sec-arch:

6. Architecture
===============

6.1 Where the renderer is called
--------------------------------

The 3D functions in ``fwindow.r`` and ``fwindow3d.r`` and the
display-list walker ``traversefunctionlist()`` call the entry
points in ``ropengl.ri`` (``drawpoly()``, ``setlight()``,
``texture()``, ``redraw3D()`` and the others), which parse their
arguments and call the frontend: ``u3d_sphere()``,
``u3d_translate()``, ``u3d_light()`` and the rest.

There is one walker and one set of display-list semantics.
``WSection()`` skipping, ``Fg()`` and the material entries,
``Texture()``, ``Texcoord()``, ``Normals()``, ``MultMatrix()``
and the attribute entries are interpreted by that walker, and
drawing happens in the frontend.

6.2 The frontend
----------------

``r3dfront.ri`` keeps one ``struct u3d_state`` per 3D window,
with the window's OpenGL context. It holds:

- a modelview stack of 32 matrices and a projection stack of 2,
  the depths earlier releases allowed, with
  the current matrix mode;
- the current material (ambient, diffuse, specular and emission
  colors and shininess);
- eight lights, each on or off, with a direction and ambient,
  diffuse and specular colors;
- the texture in use;
- a cache of up to 256 shape meshes;
- a growable vertex buffer where primitives are assembled;
- the fonts used for 3D text, with their glyph caches;
- picking state (:ref:`section 7.7 <sec-picking>`).

A vertex is a position, a normal, a pair of texture coordinates
and a color, all in single precision. Matrices are kept in
double precision, by column as OpenGL keeps them, and converted
to single precision for each draw.

The matrix functions change the *live* matrices, the ones that
``Translate()`` and its relatives change when a program calls
them. ``Refresh()`` saves the live modelview matrix, loads the
eye transform, walks the list, and puts the live matrix back.
``PushMatrix()`` past the depth limit and
``PopMatrix()`` of the last matrix still fail with run-time
error 151.

.. _sec-backend:

6.3 The backend
---------------

``rglcore.ri`` is the OpenGL 3.3 core backend. It needs nothing
newer than OpenGL 1.1 from the system headers. The newer
functions it calls (shaders, programs, uniforms, buffers,
vertex arrays, framebuffers, ``glGenerateMipmap``) are looked up by name when
the first 3D window opens: with ``glXGetProcAddressARB`` on X11,
``SDL_GL_GetProcAddress`` on SDL and ``wglGetProcAddress`` on
Windows. There is no GLEW or other loader library. If any
function is missing, ``open()`` fails
(:ref:`section 4 <sec-use>`).

Every function and every format the backend uses is in OpenGL
ES 3.0 as well, so the same backend draws there
(:ref:`section 4 <sec-use>`). It differs in these places, each
decided when the program runs. The shaders begin with
``#version 300 es`` and make ``highp`` the precision of floats,
ints and samplers, in place of ``#version 330 core``; the rest
of their source is the same. The vertex shader sets the size of
a point, which OpenGL takes from ``glPointSize()``. The depth
of a frame is copied for the outline effect with
``glBlitFramebuffer`` into a framebuffer that holds the depth
texture, where OpenGL uses ``glCopyTexSubImage2D``, and so are
the colors of a frame that has effects. Lines are cut at the
sides of the view before they are drawn. The vertices of each
draw that is not cached go into a small buffer of their own, as
some drivers for phones take long for each write to a large one;
``UNICON_3DSTREAM=one`` or ``apart`` in the environment chooses.
The pixels of a canvas go to and from the GPU in the formats that OpenGL
ES has (:ref:`section 8.2 <sec-sdl>`). And the values that the
declarations of a program's shader give its uniforms are set by
the backend (:ref:`section 7.16 <sec-shaders>`).

Each context gets a shader program for what is lit and
textured, and once they are used one each for particles, the sky
and effects; one stream
buffer for vertices that are drawn once; a few that take turns, a
frame each, for those of the overlay and of see-through polygons,
lines and points, which are copied all together; and the vertex
buffers of its cached meshes. A core profile draws nothing without a
vertex array object, and vertex array objects are never shared
between OpenGL contexts. So each OpenGL context binds one
vertex array object for good, and the vertex layout is given at
each draw.

The stream buffer is 4 MB. Each draw appends to it with
``glBufferSubData``. When it is full it is orphaned with
``glBufferData(..., NULL, GL_STREAM_DRAW)`` and filled from the
start again. A single draw larger than the buffer grows it.

The light uniforms are sent only when a light has changed since
the program last saw them. Every other piece of state (matrices,
material, texture mode) is sent with each draw.

.. _sec-cache:

6.4 What is cached, and why that is safe
----------------------------------------

The built-in shapes are cached as meshes. The key of a cached
mesh is its kind, its slices and rings, and up to four numbers
it was built from:

- A sphere is built with radius 1 and a cube with side 1. The
  center and size go into the model matrix. Every sphere with
  the same slices and rings shares one mesh. The scale is
  uniform, and normals are renormalized in the fragment shader,
  so lighting is not affected.
- A cylinder, a disk and a torus depend on ratios of their
  dimensions, so the key holds the exact radii, height and
  angles. The position still goes into the model matrix.

When the cache is full, the mesh that has gone unused longest
is replaced. A program that changes a cylinder's radius every
frame gets a new tessellation every frame, as it would without
a cache; one that does not change it gets a cache hit.

Points, lines and polygons (``DrawPoint()``, ``DrawLine()``,
``DrawPolygon()``, ``FillPolygon()`` and the rest) are read from
the program's arrays on every redraw. Points, lines and small
batches of polygons are converted to floats and appended to the
stream buffer each time.

A batch of polygons of 64 vertices or more, such as the
triangles of a terrain or of a model, is kept on the GPU once it
has been drawn unchanged in two redraws. Its key is three
word-sized hashes of its coordinates, of the normals, texture
coordinates and colors it is drawn with, and of how they are read (the
``meshmode``, the ``dim`` and the ``normode``). A kept batch
also keeps a copy of those numbers. When a redraw reads a batch
from arrays it was drawn from before, each array that no
element was assigned in since is taken as unchanged: it has a
mark, which every assignment to an element clears. The other
arrays are compared with the copy, once per redraw however many
passes draw them. So are all of them after a garbage collection,
which can move them, and after a call of a C function in the
``loadfunc()`` convention, which can store in them unseen.
Arrays outside the block region are always compared, and in a
program that has started a thread all are. Arrays not drawn before are hashed. A batch whose numbers match is drawn
from its vertex buffer, with no vertex converted, triangulated
or sent. One that does not match is streamed, so a program that
rewrites the vertices of a mesh in place each frame, or swaps in
another array, sees the change at the next ``Refresh()``, and
pays for nothing but the comparison and the hashing. A batch
that nothing was assigned in costs the same whatever its size. Several
arrays with the same numbers, such as copies of one model, share
a batch. A see-through batch
(:ref:`section 7.14 <sec-seethrough>`) is streamed and not kept.
Up to 256 batches are kept.
The one unused longest is replaced first, and a batch that 600
redraws have not drawn is freed. Picking reads the arrays
themselves.

Nothing on the GPU refers to Unicon heap memory. The walker
copies what it needs as it goes.

.. _sec-render:

7. Rendering details
====================

7.1 Matrices and the view
-------------------------

``Translate()``, ``Rotate()``, ``Scale()``, ``MultMatrix()``,
``IdentityMatrix()``, ``PushMatrix()``, ``PopMatrix()`` and
``MatrixMode()`` work on the frontend's stacks with the same
meaning as the OpenGL calls they replace. ``Eye()`` and the
``eye`` attributes build the viewing transform the way
``gluLookAt()`` does. The projection is the frustum described in
:ref:`section 9 <sec-view>`.

.. _sec-lighting:

7.2 Lighting and materials
--------------------------

The default shader computes the OpenGL 1.x lighting equation,
with the defaults Unicon has always used:
an infinite viewer, one-sided lighting, front material
only, and a global ambient light of 0.2. For a unit normal
``n``, a material with ambient, diffuse, specular and emission
colors ``Am``, ``Dm``, ``Sm``, ``Em`` and shininess ``s``, and
each enabled light ``i`` with direction ``Li`` and colors
``Ai``, ``Di``, ``Si``, the color is:

::

   c = Em + 0.2 Am
       + sum over lights i of
           Ai Am + max(n.Li, 0) Di Dm
           + [n.Li > 0] max(n.Hi, 0)^s Si Sm

where ``Hi`` is the unit vector halfway between ``Li`` and the
view direction (0, 0, 1). A shininess of 0 makes the specular
factor 1. The color is clamped to the range 0 to 1, and alpha is
the alpha of the diffuse color.

The equation is evaluated for every fragment, not for every
vertex. The vertex shader passes on the transformed normal and
the fragment shader normalizes it and lights it. Compared with
the per-vertex (Gouraud) shading of the fixed-function
pipeline, this gives smoother highlights on shapes with few
slices and rings.

Lights keep the semantics programs rely on. A light's direction
is transformed by the live modelview matrix at the time
``WAttrib()`` sets it, which does not include the ``Eye()``
transform, and it stays there. Light 0 is white and on by
default; the other seven are black and off. ``WAttrib(w,
"light0")`` and the material attributes read their values back
from the frontend.

A light is directional unless it is made a point light. The
words of a light attribute, separated by semicolons after an
optional ``on`` or ``off``, are:

=========================  ==========================================
word                       what it sets
=========================  ==========================================
``ambient`` *color*        the light's ambient color
``diffuse`` *color*        its diffuse color
``specular`` *color*       its specular color
``position x,y,z``         a directional light, from that direction
``point x,y,z``            a point light, at that position
``spot dx,dy,dz``          a point light shines only around that
                           direction; ``0,0,0`` makes it shine all
                           around again
``cutoff`` *degrees*       the angle between a spot's direction and
                           the edge of its light, more than 0 and up
                           to 90; 30 by default
``attenuation c,l,q``      how a point light weakens with distance;
                           none is negative and they are not all 0;
                           ``1,0,0``, no weakening, by default
=========================  ==========================================

A point and a spot's direction are transformed by the live
modelview matrix as a direction is, the point with the matrix's
translation, and are then in the scene: each redraw places them as
seen from the eye, so they stay where they are when ``Eye()`` moves,
as the shapes do. A directional light stays as seen from the eye.
``position`` makes a light directional again and
leaves its spot, cutoff and attenuation for when it is a point
light once more. A word that is none of these, or a number that
is missing or out of range, makes the assignment fail; the words
before it have taken effect.

For a point light at ``P``, a fragment at ``V`` at distance
``d`` from it gets its light from the direction ``Li = (P - V) / d``,
and the three terms of that light in the equation above are
multiplied by

::

   f = 1 / (c + l d + q d^2)

as in OpenGL 1.x. For a spot with direction ``Ds`` and cutoff
``a``, ``f`` is also multiplied by the smooth step of
``-Li.Ds`` from ``cos a`` to ``cos 0.9a``: the light is whole
within nine tenths of the cutoff and fades out over the last
tenth, where OpenGL 1.x with a spot exponent of 0 cuts it off at
the edge.

::

   WAttrib(W, "light1=on, diffuse white; point 0,3,-6")
   WAttrib(W, "light2=on, diffuse yellow; point 2,4,-8; spot 0,-1,0; " ||
              "cutoff 25; attenuation 1,0.1,0")

Reading a point light back gives ``point`` in place of
``position``, ``spot`` and ``cutoff`` when it has a spot, and
``attenuation`` when that is not ``1,0,0``, all before the
colors.

The program below lights four shiny spheres on a floor with a dim
directional light, an orange point light at the left that weakens
with distance, and a light blue spot above the right.

.. literalinclude:: utr30/lights.icn
   :language: unicon

.. figure:: utr30/lights.png

   A point light, left, and a spot, right, under a dim directional
   light.

**A light of the scene.** The direction that ``position`` gives is
that of the eye: the light turns with the view, like a lamp on
the viewer's shoulder. ``from x,y,z`` gives a direction of the
scene instead, the one the light comes from, so that it stays
where it is when ``Eye()`` moves, as the sun does. It reads back
as ``from``, and ``position``, ``point`` or ``from`` each take the
place of the others. Shadows follow it
(:ref:`section 7.12 <sec-shadows>`).

::

   WAttrib(W, "light0=on, diffuse white; from 1.0,2.0,0.5")

Colors given by ``Fg()`` and the material attributes go through
the window's gamma correction.

.. _sec-textures:

7.3 Textures
------------

``Texture()`` uploads the image as an RGBA texture at its own
size, also when its sides are not powers of two, which earlier
releases scaled down to the next smaller power of two. Textures
repeat, and are minified through mipmaps that are built when the
image is uploaded.

A texture seen from so near that a texel covers several pixels is
drawn as the ``texfilter`` attribute says. ``nearest``, the
default, gives each pixel the nearest texel, so that the texels show
as squares, as in earlier releases; it suits small images drawn by
hand. ``linear`` blends the four texels around each pixel and suits
photographs, faces and ground. Like ``texmode``, the attribute holds
for what is drawn after it:

::

   WAttrib(W, "texfilter=linear")
   Texture(W, "stone.jpg")
   FillPolygon(W, ...)               # smooth from near
   WAttrib(W, "texfilter=nearest")

A texture has the alpha of its image. A PNG file gives the alpha
of its alpha channel or its ``tRNS`` chunk. The transparent
pixels of an image string, and the transparent color of a GIF
file, have the window's background color and alpha 0. Other
image files, and the contents of windows, are opaque. Drawing on
a texture with the 2D functions changes its colors and leaves
its alpha as it was.

The ``texmode`` attribute chooses how the texture combines with
the lit color ``c`` from :ref:`section 7.2 <sec-lighting>`:

.. list-table::
   :header-rows: 1

   * - ``texmode``
     - Result
   * - ``off``
     - ``c``
   * - ``on``
     - the texture color
   * - ``modulate``
     - ``c`` times the texture color
   * - ``blend``
     - ``c`` times (1 minus the texture color)

With a texture, the alpha is that of ``c`` times that of the
texture.

``blend`` matches ``GL_BLEND`` of OpenGL 1.x with the texture
environment color left at black, as earlier releases left it.

A
polygon with no ``Texcoord()`` list gets the coordinates of
``GL_OBJECT_LINEAR`` generation with the default planes: ``s``
is the vertex's ``x`` and ``t`` is its ``y``. With a
``Texcoord()`` list each vertex takes its own pair. Spheres,
cylinders, disks and cubes get coordinates from their
tessellators. A torus gets sphere-map coordinates, computed in
the vertex shader from the reflected view vector, as
``GL_SPHERE_MAP`` did.

The program below repeats a checkered image string across a floor
with texture coordinates, puts a picture drawn with the 2D
functions on a cube and a torus, and colors a striped sphere with
its lit material through ``modulate``.

.. literalinclude:: utr30/textures.icn
   :language: unicon

.. figure:: utr30/textures.png

   Textures from an image string, a 2D window and a striped image
   string. The torus has sphere-map coordinates.

Texture names are kept in the display's table, so a
texture made in one 3D window can be used in another (see
:ref:`section 8 <sec-contexts>`).

7.4 Shapes, polygons and mesh modes
-----------------------------------

The tessellators for spheres, cylinders, disks and tori are the
renderer's own. They use the standard parameterizations
and give ``slices`` and ``rings`` the same meaning as GLU, but
not GLU's exact vertices. The cube is 36 vertices with face
normals.

``meshmode`` selects how the vertices of a polygon connect:
``points``, ``lines``, ``linestrip``, ``lineloop``,
``triangles``, ``trianglefan``, ``trianglestrip``, ``quads``,
``quadstrip`` or ``polygon``. A core profile has no quads and no
polygons. The frontend turns every mode other than points,
lines and plain triangles into separate triangles: quads become
two triangles each, a quad strip becomes pairs of triangles, a
fan or a polygon becomes a fan of triangles from the first
vertex, and a triangle strip keeps its alternating winding.

With ``normode=auto`` (the default), each triangle of a 3D
polygon gets the normal of its own plane. A triangle with no
area takes the normal of the one before it. With ``normode=on``
the ``Normals()`` list supplies a normal per vertex, and
otherwise the normal is (0, 0, 1).

The program below draws the same six vertices with six modes and
outlines in white the triangles that each filled mode makes.

.. literalinclude:: utr30/meshmodes.icn
   :language: unicon

.. figure:: utr30/meshmodes.png

   Six vertices, bottom and top in turn, in six mesh modes.

.. _sec-lines:

7.5 Lines and points
--------------------

Lines and points are drawn with ``GL_LINES``,
``GL_LINE_STRIP``, ``GL_LINE_LOOP`` and ``GL_POINTS`` and are
lit like everything else, as they were before.

A core profile need not draw lines wider than one pixel, and a
forward compatible context, which is what macOS gives, draws
none. So the frontend widens lines itself. With a ``linewidth``
above 1, each segment becomes a rectangle of two triangles that
faces the screen. The segment is clipped to the near plane, and
at each end the two corners are placed half the width apart
from the line, across its direction in the window, at the depth
of that end. A line is therefore as many pixels wide in the
distance as nearby, as OpenGL's wide lines are. The rectangles
carry the normals and texture coordinates of the segment's
ends and are lit, fogged and shadowed like any polygon. Line
strips and loops are widened segment by segment, with square
ends and no joins. The lines of the ``outline`` text style are
widened the same way. In the shadow map, and for picking, a
line stays one pixel wide.

Where a shader has ``shape()``, only the vertex shader knows where
the ends of a line are. There each segment is an instance of a strip
of four corners that has the vertices of both ends as attributes, and
the vertex shader moves the ends, clips the segment and places the
corners in the same way.

The program below draws lines one, three and seven pixels wide,
and a line strip five pixels wide that goes into the distance.

.. literalinclude:: utr30/lines.icn
   :language: unicon

.. figure:: utr30/lines.png

   Wide lines. The strip keeps its width as it goes away.

.. _sec-text:

7.6 3D text
-----------

3D text is drawn with FreeType. A 3D font names one of six
styles:

.. list-table::
   :header-rows: 1

   * - Style
     - How it is drawn
   * - ``polygon``
     - Triangles from the glyph outline, lit, in the scene.
   * - ``outline``
     - The lines of the glyph outline, in the scene.
   * - ``extrude``
     - The polygon with a back face and sides. The depth is 0,
       so it draws as the polygon style.
   * - ``texture``
     - One rectangle per character in the scene, textured with
       the glyph's coverage and lit.
   * - ``pixmap``
     - Anti-aliased glyphs at the font's size in pixels, facing
       the screen at the projected position of the string's
       origin, unlit, in the material's diffuse color.
   * - ``bitmap``
     - As ``pixmap``, but rendered by FreeType in one bit per
       pixel.

Outlines are read in font units. Curves are flattened into 3 to
12 line segments depending on their length. Each filled contour
is joined with the holes inside it into a single ring, which is
then cut into triangles by ear clipping
:cite:`Eberly:EarClipping`.
Glyph images for the texture style are rendered at 48 pixels
per em into 1024 by 1024 single-channel textures, and the
pixmap and bitmap styles get their own pages at the font's
size. Outlines and glyph images are made the first time a
glyph is drawn and kept with the font, which holds the glyph
images of the eight sizes and styles drawn most recently.

Strings are UTF-8. A byte that does not start a well-formed
UTF-8 sequence is taken as a Latin-1 character, so existing
Latin-1 strings still draw. The string's position is multiplied
by 64 before layout.

The font can be one of Unicon's four portable families, which
are drawn from the TrueType fonts that Unicon ships, any other
family that the system has, or the name of a TrueType or
OpenType file:

::

   Font(W, "sans,24")
   Font(W, "DejaVu Sans,24,bold,texture")
   Font(W, "fonts/Amiri-Regular.ttf,24")

``Font()`` fails when there is no such file. A family is found as
it is for 2D text. A character that the font
lacks is drawn from a font of the system that has it, at the same
size, so a string in several scripts needs no change of font.

Letters of Arabic, Hebrew, Devanagari and other scripts that
join, change or stack are chosen and placed by HarfBuzz
:cite:`HarfBuzz`, in builds that have the library. These builds
also order each line by the Unicode Bidirectional Algorithm
:cite:`UAX9`. The string holds its characters in reading order,
and the first letter in it tells the direction of the line. An
Arabic line runs from right to left, and the numbers and the
Latin words in it from left to right. The marks U+200E and
U+200F, which draw nothing, set the direction where the first
letter does not. The characters that embed, override or isolate
a direction have no effect.

The position is always that of the left end of the line.
``TextWidth()`` gives the width of the text as drawn, in the
overlay, and so where to start a line that ends at the right:

::

   s := "مرحبا بكم في Unicon"
   DrawString(hud, WAttrib(hud, "width") - 20 - TextWidth(hud, s), 40, s)

Without HarfBuzz there is one glyph per character, from left to
right. Letters of Latin, Greek, Cyrillic and East Asian scripts
are drawn that way in every build, with the font's kerning.
``&features`` has ``"shaped 3D text"`` in builds with HarfBuzz.

.. literalinclude:: utr30/shaping.icn
   :language: unicon

.. figure:: utr30/shaping.png

   Lines in several scripts, drawn in one font.

``DrawString()`` on a 3D window returns its display-list
record, as the other 3D drawing functions do.

``DrawString(W, x, y, z, s)`` multiplies x, y and z by 64. To start the
text at a point of the scene, divide the point's coordinates by 64, as
the program below does, or move there with ``Translate()`` and draw at
0, 0, 0. The font's size is in the units of the scene, and for
``pixmap`` and ``bitmap`` in pixels.

The program below draws a string in each style.

.. literalinclude:: utr30/text3d.icn
   :language: unicon

.. figure:: utr30/text3d.png

   The five styles drawn. ``extrude`` draws as ``polygon``.

.. _sec-picking:

7.7 Picking
-----------

Picking reports every enabled ``WSection()`` under the pointer,
as OpenGL's ``GL_SELECT`` mode did in earlier releases, with a
viewing volume three pixels wide around the pointer. Selection
mode is not in the core profile, and a color-ID buffer would
only report the front-most object, so the renderer does the same
computation on the CPU.
On a mouse event in a window that uses selection, it walks the
display list with the projection narrowed to the 3 by 3 pixels
around the pointer. Nothing is drawn. Each point, line and
triangle is transformed into clip coordinates and clipped
against the six planes of that volume. If any part of it is
left, that is a hit on the sections that are open, with the
nearest and farthest depths of what is left. When a section
opens or closes, the hit on the current name stack is recorded
as OpenGL recorded it: the number of names, the two depths, and
the names.

The hit records go to ``pickresult()``, the code that turns
selection records into the list of section names for ``&pick``,
nearest first. Shapes are
tessellated for picking without using the mesh cache. 3D text
is picked too: the outline, polygon, extrude and texture styles
by their triangles, and the pixmap and bitmap styles by the
rectangles they cover on the screen.

A model of ``DrawModel()`` is picked by its triangles in the pose
it was last drawn in, which is the one on the screen, posed on
the CPU with the same bone matrices the draw gave the GPU,
``bones`` included. Picking does not move an animation on: a
model whose clock has moved since its last redraw is still
picked where it is shown. A model not drawn yet is picked in the
pose of its ``frame``, or at the start of its animation.

.. _sec-looks:

7.8 Looks and fog
-----------------

Two new functions give programs some of what shaders can do
without writing any shader code; shaders of the program's own are
the subject of :ref:`section 7.16 <sec-shaders>`. Each puts a record on the
display list and returns it, as the other 3D drawing functions
do, so ``WindowContents()``, ``WSection()`` and the mutable
display list apply to them unchanged. What a record sets holds
for everything drawn after it in the list, until the next record
of its kind; every redraw starts with the default look and no
fog.

::

   Shading(W, look, amount, color)    # record gl_shading
   Fog(W, color, near, far)          # record gl_fog

``Shading()`` picks how lit surfaces look. Its record has the
fields ``look``, ``amount`` and ``color``, where a null field
takes its default, and ``params``, for the settings of a shader
(:ref:`section 7.16 <sec-shaders>`).

- ``default`` (or a null look) is the lighting of
  :ref:`section 7.2 <sec-lighting>`.
- ``flat`` leaves lighting out: a surface has its diffuse color
  all over, as for markers, diagrams and user interfaces.
- ``toon`` puts the diffuse light in ``amount`` bands (3 by
  default, at least 2) with no band dark, and makes the
  highlight either on or off, for a cartoon look.
- ``rim`` adds a glow of ``color`` (white by default) where a
  surface turns away from the viewer, ``amount`` times as
  strong (1 by default).

``Fog()`` makes what is drawn fade into ``color`` with distance:
fully visible up to ``near`` (default 0) and gone into the fog
at ``far`` (default 100), linearly in between, measured along
the view direction from the eye. ``Fog(W)``, with no color,
turns fog off for what follows.

Wrong values are treated as those of a window attribute are.
Both functions fail on a color they cannot parse, an ``amount``
below 0 (below 2 for ``toon``), or a ``far`` that is not beyond
``near``. A look that is not known is run-time error 205, a
``look`` or ``color`` that is not a string error 103, an
``amount``, ``near`` or ``far`` that is not a number error 102,
and a ``params`` that is not a table error 124. Colors go through
the window's gamma correction, as ``Fg()`` does. A field of the
record that holds any such value at a redraw is a run-time error
at the next ``Refresh()``: 205 for those that make the call fail,
and the error of the call for the others.

Changing a field of the returned record changes the next redraw,
as it does for the other display-list records. There is no
separate function to set shader values: the record's fields are
them.

::

   s := Shading(W, "rim", 0, "orange")
   DrawSphere(W, 0, 0, -3, 1)
   Fog(W, "gray", 2, 20)
   every DrawCube(W, 0, -1, -4 to -20 by -4, 1)
   ...
   s.amount := 2; Refresh(W)        # the sphere glows

The program below draws a sphere in each look, and behind them a
row of cubes that fade into fog. Like the other examples in
section 7, it writes what it draws to the image file that its
first argument names, if it has one, and otherwise waits for a
key.

.. literalinclude:: utr30/looks.icn
   :language: unicon

.. figure:: utr30/looks.png

   The default, flat, toon and rim looks, from the left, in front of cubes in fog.

The renderer draws all of this in its one shader program; the
look and fog are a few more uniforms.

.. _sec-particles:

7.9 Particles
-------------

Smoke trails, rocket flames, explosions, dust, steam, rain and
snow are drawn as many small soft-edged sprites that move, grow
and fade with age. One function draws an emitter of them, since
every kind has the same fields; a kind is a set of defaults and
a motion:

::

   DrawParticles(W, x, y, z, kind)   # record gl_particles

``kind`` is ``"smoke"`` (the default), ``"flame"``,
``"spark"``, ``"dust"``, ``"steam"``, ``"rain"`` or ``"snow"``.
The record has the fields ``x``, ``y``, ``z`` and ``kind`` from
the call, and ``rate``, ``burst``, ``life``, ``size``,
``speed``, ``spread``, ``area``, ``dx``, ``dy``, ``dz``,
``color`` and ``clock``, which start out null and take the
kind's defaults. The field ``emitter`` is the renderer's own.

=========  ====  ====  =====  =====  ======  ====  ====  ============
kind       rate  life  size   speed  spread  area  goes  color
=========  ====  ====  =====  =====  ======  ====  ====  ============
``smoke``  20    2.5   0.25   0.6    15      0     up    light gray
``flame``  60    0.6   0.2    1.2    12      0     up    orange
``spark``  40    0.9   0.04   3.0    180     0     up    pale yellow
``dust``   30    1.5   0.15   1.0    60      0     up    tan
``steam``  30    1.2   0.12   1.2    10      0     up    white
``rain``   300   1.0   0.015  8.0    2       3     down  pale blue
``snow``   80    6.0   0.04   0.8    10      3     down  white
=========  ====  ====  =====  =====  ======  ====  ====  ============

``rate`` is particles per second, ``life`` their life in
seconds, ``size`` the half width of one, ``speed`` its speed in
units per second, and ``spread`` the angle in degrees of the
cone around the direction (``dx``, ``dy``, ``dz``; the kind's
when all three are null) in which they leave. They start within
``area`` of the emitter, on a disk across the direction: rain
and snow fall from a disk of radius 3 by default, above the
scene. ``burst`` fires that many
at once on the next draw and is then set back to 0. Each
particle varies its own speed, size and life by about a quarter.
Smoke slows down, grows to three times its size, billows and
thins out; a flame shrinks and turns red; sparks fall; dust is
thrown out, slows down and settles; steam swells and is soon
gone; rain falls in streaks along its path; snow drifts down
and sways. Flames and sparks add their light to what is behind
them; the other kinds are blended over it. Particles do not
collide with anything, so rain and snow fall for their ``life``
times their ``speed``.

A program animates particles the way it animates anything else
on the display list: it changes fields of the record and
redraws. Moving the emitter leaves a trail, since particles are
made along the way from its last position at times spread over
the time since its last draw. An emitter whose ``rate`` was 0 at
its last draw leaves none: its particles start where it is now.
Time is real time unless
``clock`` is a number, in which case it is the time in seconds;
setting ``clock`` makes the result repeatable, as the tests do,
or pauses the particles. ``rate`` 0 stops new particles; the
ones already out live out their lives.

::

   trail := DrawParticles(W, x, y, z, "smoke")
   flame := DrawParticles(W, x, y, z, "flame")
   flame.dy := -1                    # out of the back of the rocket
   repeat {
      ...                            # move the rocket
      every (trail | flame).x := x
      Refresh(W)
      }
   boom := DrawParticles(W, x, y, z, "spark")
   boom.rate := 0; boom.burst := 300

An unknown kind is run-time error 205, a kind that is not a
string error 103, and a position that is not a number error 102.
A field that holds such a value at a redraw is the same error at
the next ``Refresh()``. So is a ``color`` that is not a string,
103, or not a color, 205, any other field that is not a number,
102, and, all 205, a negative ``rate``, ``burst``, ``size``,
``speed``, ``area`` or ``clock``, a ``life`` that is not positive
and a ``spread`` outside 0 to 180. Fog applies to particles: smoke
fades into the fog color, and fire fades out.

The first program below is the rocket of the fragment above, made
whole. It flies for three seconds, or as many as its second
argument says, at 30 frames a second with ``clock`` set, so it
draws the same each time. The second program draws every kind
from an emitter of its own.

.. literalinclude:: utr30/rocket.icn
   :language: unicon

.. figure:: utr30/rocket.png

   The rocket after 1.5 seconds, left, and after 2.4, right.

.. literalinclude:: utr30/particle-kinds.icn
   :language: unicon

.. figure:: utr30/particle-kinds.png

   Smoke, flame, spark, dust, steam, rain and snow, from the left, after five seconds.

The frontend keeps only when and where each particle started and
a number to vary it by, and forgets particles that have lived
1.25 lives. An emitter that a redraw passes by is forgotten
after the next. During a redraw, particles are drawn after
everything else, so that what is drawn later in the list shows
through them; they are depth tested but do not write depth. The
backend draws each emitter with one instanced draw of a second,
small shader program, which works out every particle's motion,
size, color and fading from its age.

.. _sec-effects:

7.10 Effects
------------

Some looks belong to the whole frame rather than to one object:
a glow around what is bright, outlines, blur, a color grade, or
corners that fade to dark. Each is a pass over the finished
frame, added to the display list by one function:

::

   Effect(W, kind, amount, color)    # record gl_effect

The record has the fields ``kind``, ``amount`` and ``color``,
where null fields take the kind's defaults, and ``params``, for
the settings of a shader (:ref:`section 7.16 <sec-shaders>`):

============  =======  =======  =====================================
kind          amount   color    what it does
============  =======  =======  =====================================
``bloom``     1        (none)   adds a blurred glow of what is bright
``outline``   1        black    draws lines ``amount`` pixels wide
                                where the depth jumps
``blur``      2        (none)   blurs by ``amount`` pixels
``grade``     1.25     white    sets the saturation to ``amount``
                                and tints the frame by ``color``
``vignette``  0.5      black    darkens the corners towards
                                ``color`` by ``amount``
============  =======  =======  =====================================

Effects apply when a redraw has drawn everything else on the
list, in the order they come in it, wherever they come: an
outline and then a blur blurs the outlines. ``Effect(W)`` with
no kind takes away the effects that come before it in the list,
the way ``Fog(W)`` turns fog off. Changing a field shows at the
next redraw. ``Effect()`` redraws the window itself when it
draws immediately, since the whole frame changes; what is drawn
immediately after it is not part of a pass until the next
redraw. Picking ignores effects.

::

   Effect(W, "bloom")                # glowing engines and lasers
   Effect(W, "outline", 2)           # a cartoon look, with Shading()
   v := Effect(W, "vignette")
   v.color := "dark red"; v.amount := 1     # taking damage

``Effect()`` fails on a negative ``amount`` or a color it cannot
parse. An unknown kind is run-time error 205, a ``kind`` or
``color`` that is not a string error 103, an ``amount`` that is
not a number error 102, and a ``params`` that is not a table error
124. A field that holds any such value at a redraw is a run-time
error at the next ``Refresh()``: 205 for a negative ``amount`` or
an unknown color, and the error of the call for the others.

The program below draws a small scene with the effect that its
second argument names over it, bloom by default. Bloom picks up
what is brightest: the ball lit from within and the pale cube.

.. literalinclude:: utr30/effects.icn
   :language: unicon

.. figure:: utr30/effects.png

   The scene with no effect, and with each kind at its defaults.

**Shading() or Effect().** Both change how a scene looks, at
different stages of drawing it, and each can do what the other
cannot:

- ``Shading()`` works while each surface is lit. At every pixel
  it has the surface's normal and the directions to the lights
  and to the eye, so it can band the light (``toon``), brighten
  the edges that turn away (``rim``) or drop the lighting
  (``flat``). It applies to what follows it in the display list,
  until the next ``Shading()``, so each object can have a look
  of its own. ``Fog()`` works at the same stage and in the same
  way: it fades each surface by its distance from the eye.
- ``Effect()`` works on the finished frame, which holds only
  colors and depths. It knows nothing of surfaces, lights or
  objects, and it applies to the whole frame wherever its record
  is in the list. What it can do needs only colors and depths:
  spread bright light (``bloom``), mark depth edges
  (``outline``), soften (``blur``), or change the color of every
  pixel (``grade``, ``vignette``).

Use ``Shading()`` when a look depends on the shape of a surface
or on its lighting, or belongs to some objects and not others:
a cartoon style, a unit that is selected or under attack picked
out by a rim, markers and labels that should not be shaded. Use
``Effect()`` when a look belongs to the picture as a whole: a
glow around lamps, engines and lasers, a menu shown over a
blurred game, the color of the time of day, a red vignette when
the player is hurt. A look can take both: a cartoon is
``Shading()`` with ``toon`` for its banded light and
``Effect()`` with ``outline`` for its ink lines.

::

   Shading(W, "rim", 1, "orange")    # enemies glow at their edges
   every e := !enemies do DrawSphere(W, e.x, 0.5, e.z, 0.5)
   Shading(W)                        # the rest is lit as usual
   DrawPolygon(W, ground)
   Effect(W, "bloom", 0.5)           # anything bright glows
   hurt := Effect(W, "vignette", 0)  # amount 0: no change yet
   ...
   hurt.amount := 1; hurt.color := "dark red"   # the player is hit

The two also cost differently. A look of ``Shading()`` adds a
few operations to each pixel of the surfaces it covers and
nothing elsewhere. An effect is drawn in passes over every pixel
of the window, one for most kinds, two for ``blur`` and four for
``bloom``, so its cost grows with the size of the window and not
with the scene.

The backend copies the frame into a texture when the redraw is
done, and its depth too if an outline needs it. Each pass is
one triangle that covers the window, drawn by a third small
shader program into another texture, and the last pass into
the frame itself. The frame keeps its depth, so what is drawn
later is still hidden behind what is in front of it. Bloom
keeps the pixels brighter than about 0.6, blurs them across and
then up and down in a copy of a quarter of the width and height,
and adds them back; blur is the same two passes at full size. Outlines turn depths into distances with the projection
of the redraw and mark a pixel whose neighbors are more than
about a tenth nearer or farther; if the depth cannot be copied,
they mark jumps in brightness instead. The textures are kept
with the window and made again when it changes size.

.. _sec-skybox:

7.11 Skybox
-----------

A scene in the open needs a sky behind it, one that turns with
the view but never comes nearer. ``Skybox()`` adds one to the
display list:

::

   Skybox(W, top, horizon, bottom)   # record gl_skybox
   Skybox(W, s)                      # s an image file or Texture()

With colors, the sky goes from ``top``, straight up, through
``horizon`` to ``bottom``, straight down. A null ``horizon`` is
the top color paled, and a null ``bottom`` is the horizon. With
the name of an image file, or the record that ``Texture()``
returned, the image is drawn all around as a panorama: its width
goes once around, and its height from straight down to straight
up, the usual equirectangular layout. The record has the fields
``top``, ``horizon``, ``bottom`` and ``texture``; for a panorama,
``top`` is null and ``texture`` holds the record of ``Texture()``,
or the texture handle made from the image file. Changing a field
shows at the next redraw; a ``texture`` that is neither is a
run-time error then, 101 for a value that is not a texture and
205 for a handle of no texture, which ``Refresh()`` reports.

::

   Skybox(W, "sky blue")                       # a clear day
   Skybox(W, "black", "dark blue", "black")    # space
   Skybox(W, "clouds.jpg")                     # a photographed sky

The sky lies behind everything, wherever the record is in the
list: it covers only the pixels that nothing else has drawn.
Moving the eye does not move it; turning the view turns it.
Fog does not reach it, and picking ignores it. If the list holds
more than one sky, the last one shows. ``Skybox()`` fails on an
image it cannot read or a color it cannot parse. A value that is
neither a string nor the record of ``Texture()``, and
``Skybox(W)`` with no value at all, are run-time error 103. A
color field that holds such a value at a redraw, or a null ``top``
with no ``texture``, is a run-time error at the next
``Refresh()``: 205 for a string that is not a color, and 103 for
the others.

The program below puts a gradient sky behind a small scene, or
the panorama in the image file that its second argument names.
``utr30/pano.png`` is such a panorama, 1024 by 512 pixels: a
range of hills under an evening sky.

.. literalinclude:: utr30/skybox.icn
   :language: unicon

.. figure:: utr30/skybox.png

   The gradient sky, left, and the panorama, right.

The backend draws one triangle that covers the window, with a
fourth small shader program, at the far end of the depth range
and with the depth test passing only where the depth is still
the cleared one. Each pixel turns its place on the screen into
a direction through the projection and the rotation of the
view, and picks its color from that direction: by height for the
colors, or by longitude and latitude in the panorama.

.. _sec-shadows:

7.12 Shadows
------------

Objects that stand on the ground look as if they float until
they cast shadows. ``Shadows()`` turns them on:

::

   Shadows(W, amount, size, light)   # record gl_shadows

Where something lies between a point and a light that casts
shadows, ``amount`` of that light's diffuse and specular light is
taken away there; its ambient light, and the other lights, stay.
The record has the fields ``amount``, ``size`` and ``light``, and
null fields take the defaults:

==========  ===========  ========================================
field       default      what it is
==========  ===========  ========================================
``amount``  0.7          from 0, no shadows, to 1, only the
                         ambient light left
``size``    (all)        shadows are cast within this distance
                         of the point the eye looks at
``light``   (first on)   the light, 0 to 7, that casts them, or a
                         list of up to four of them
==========  ===========  ========================================

Directional lights and spots cast shadows; point lights that are
not spots cast none. With a null ``light``, the first light that
is on and casts shadows does. A light of the list that is off, or
is a point light, casts none, and one given twice counts once.

Shadows apply to the whole scene, wherever the record is in the
list, and the last ``Shadows()`` in the list counts. Everything
drawn with the projection of the redraw casts a shadow and
receives one, 3D text in the scene included; particles, the
sky, and bitmap or pixmap text, which faces the window, do not.
Changing a field shows at the next redraw; ``amount`` 0 turns
shadows off. Picking ignores them.

::

   Shadows(W)                        # from the first light
   Shadows(W, 0.5, 20)               # paler, around the player
   s := Shadows(W, , , 1)            # from light1, the sun
   s.amount := 0                     # night falls

``Shadows()`` fails on an ``amount`` that is not from 0 to 1, a
``size`` that is not positive, a light that is not from 0 to 7,
or a list that is empty or has more than four lights. An
``amount`` or ``size`` that is not a number is run-time error 102,
and a light that is not an integer error 101. A field that holds
any such value at a redraw is a run-time error at the next
``Refresh()``: 205 for those that make the call fail, and the
error of the call for the others.

::

   Shadows(W, , , [0, 2])            # from light0 and light2

The program below lights a small scene from the upper left,
under a sky, and turns shadows on. With ``turn`` as its second
argument, it moves the eye around to the right and makes the
shadows paler by changing a field of the record.

.. literalinclude:: utr30/shadows.icn
   :language: unicon

.. figure:: utr30/shadows.png

   The scene, left, and turned with the amount at 0.4, right.

The program below casts shadows from a dim directional light and
from a white spot above the scene.

.. literalinclude:: utr30/spotshadows.icn
   :language: unicon

.. figure:: utr30/spotshadows.png

   Shadows from a spot, in its pool of light, and from a directional
   light.

For each light that casts shadows, the backend makes a shadow
map, a 2048 by 2048 depth texture. A directional light's
shadows are those of the sun, so its map is made from an
orthographic view along the light; a spot's map is made in
perspective from where the spot is, along its direction, a
little wider than its cone. Before the frame is drawn, the
display list is walked once more for each map, as seen from its
light, drawing only depths into the map; the frame then looks
up, at every pixel and for each of those lights, how much of a
square of 3 by 3 texels around it the light reaches, so that the
edges are soft. The lights' views take in a box around
everything the last redraw drew, kept in scene coordinates so
that moving the eye does not change it, with a little room for
what moves, or around the point the eye looks at if ``size`` is
given; a spot's takes in the part of that box in front of it.
The edges of shadows lie still on what they fall on while
``Eye()`` moves and turns in a scene that stays in place, but
slide a little, by up to a texel, where the eye stays and the
scene is moved past it.
Each light that casts shadows adds a walk of the display list
to every redraw. A large scene, such as a wide
ground, spreads the map thin, so a ``size`` near the action gives
sharper shadows. A redraw is drawn twice when it is the first to
find a ``Shadows()``, when the fields changed, or when it draws
outside what the maps took in; the second time, with maps made
for what the first found.

.. _sec-models:

7.13 Animated models
--------------------

A character that walks, swings a sword or falls is a mesh whose
vertices follow a skeleton of bones, and an animation is a set of
keys that say where each bone is at a time. One function draws
such a model, and the fields of its record say which animation
plays and where it is:

::

   DrawModel(W, x, y, z, model, animation)   # record gl_model

``model`` is the name of a DirectX ``.x`` text file or of a glTF
2.0 file, which is told by its name: a ``.gltf`` file is JSON,
with its buffers and images in files beside it or in ``data:``
URIs, and a ``.glb`` file holds the JSON, a binary buffer and
its images in one. The file is
read the first time it is named and kept for the life of the
program, so drawing a model many times, in one window or in
several, reads it once. ``animation`` is the name of
one of the file's animations; null draws the model in the
pose it was made in. The record has the fields ``x``, ``y``,
``z``, ``model`` and ``animation`` from the call, and:

==============  ===========  ======================================
field           default      what it is
==============  ===========  ======================================
``frame``       (plays)      where the animation is, in keys
``speed``       1            how fast it plays, as a multiple of
                             the pace the file gives
``loop``        (on)         0 plays the animation once and keeps
                             its last pose
``clock``       (real time)  the time in seconds
``fade``        0            seconds a change of animation takes
``animations``               a table of the names of the model's
                             animations and their lengths in keys
``rate``                     how many keys the file plays in a
                             second
``bones``                    a table of the names of the model's
                             bones; a value moves that bone
``parts``                    a table of the names of the model's
                             materials; a value changes how what
                             is made of it looks
``animation2``  (none)       a second animation, played with the
                             first
``mix``         1            how much of the second one, from 0
                             to 1
``above``       (all)        the bone from which on the second one
                             plays
``bounds``                   a list of six numbers: the least
                             ``x``, ``y`` and ``z`` of the model
                             and the greatest
==============  ===========  ======================================

The field ``instance`` is the renderer's own. A ``copy()`` of the record
that is to move by itself needs a null one.

With a null ``frame`` the animation plays by itself as long as
the window is redrawn: every redraw moves it on by the time since
the last one, times ``speed``, times the keys per second that the
file gives (``AnimTicksPerSecond``; 4800, the format's default,
if it gives none). The times of a glTF file, in seconds, are
4800 keys a second. At its end it starts again, or stays there if
``loop`` is 0. A record that is given another ``animation``
starts that one at its beginning. Time is real time unless
``clock`` is a number, as for particles
(:ref:`section 7.9 <sec-particles>`); setting ``clock`` makes
the result repeatable or pauses the animation. A program that
keeps time itself sets ``frame`` instead, to a key from 0 to the
length that ``animations`` gives; the pose is interpolated
between the keys on either side.

::

   guard := DrawModel(W, x, 0, z, "guard.x", "Idle")
   every write(key(guard.animations))  # Idle, Walk, Swing, ...
   guard.animation := "Walk"           # from its first key
   guard.speed := 1.5
   guard.x +:= 0.1                     # and moves
   guard.animation := "Swing"; guard.loop := 0
   guard.frame := 300                  # or pose it at a key

Given a ``fade``, a record that changes ``animation`` moves from
the pose it has to the new animation over that many seconds,
instead of jumping to it. Each bone goes its own way: its
position and scaling along a line and its rotation along the
shorter arc. The new animation plays from its beginning during
the fade, and the pose the fade starts from stays as it was when
the animation was changed. A change in the middle of a fade
starts a new one from the pose shown at that moment. The time of
a fade is that of ``clock``, and ``speed`` does not stretch it.
A null or zero ``fade`` changes the pose at once.

``bones`` holds a key for every named bone of the model's
skeleton, with null values. Assigning a list to one of them
moves that bone on top of the pose its animation gives it, and
null leaves it alone again. A list of four numbers is an angle in
degrees and an axis, the arguments of ``Rotate()``; a list of
sixteen is a matrix as ``MultMatrix()`` takes, which can also
move and scale. Either is applied in the bone's own coordinates
and about its joint, as ``Rotate()`` or ``MultMatrix()`` called
after the bone is placed would be, so the mesh the bone moves and
all the bones below it follow. This is how a program makes a
figure look at something, aim, or lean into a turn while its
animation plays:

::

   guard.fade := 0.3                   # blend over 0.3 seconds
   guard.animation := "Walk"
   every write(key(guard.bones))       # Hips, Spine, Head, ...
   guard.bones["Head"] := [40, 0, 1, 0]      # look aside
   guard.bones["Spine"] := [-10, 1, 0, 0]    # and lean
   guard.bones["Head"] := &null        # as the animation has it

``MultMatrix(W, model, bone)`` goes to the place of a bone, where
``model`` is the record and ``bone`` the name of one of its bones.
What is drawn next has its origin at the bone's joint and turns with
it, but keeps its own size. Every redraw finds the bone in the pose
that the model has then, so the program makes the call only once,
after ``DrawModel()``, and what it draws there goes along with every
animation. A name that the model does not have is run-time error 205,
at the call or at the next redraw:

::

   guard := DrawModel(W, x, 0, z, "guard.x", "Walk")
   PushMatrix(W)
   MultMatrix(W, guard, "RightHand")
   DrawModel(W, 0, 0, 0, "lantern.x")
   PopMatrix(W)

``BonePlace(model, bone, x, y, z)`` tells the program itself where a
bone is: it returns a list of three reals, the place in the scene of
the point ``x``, ``y``, ``z`` measured from the bone as after
``MultMatrix(W, model, bone)``. Without them it is the joint. The
place is in the coordinates that ``Eye()`` uses, after all the
transformations the model was drawn under, and is the one of the last
redraw; ``BonePlace()`` fails if the model has not been drawn. It
serves to find where a fist hits, or to start sparks at the tip of a
sword:

::

   tip := BonePlace(guard, "RightHand", 0, 0.9, 0)
   DrawParticles(W, tip[1], tip[2], tip[3], "spark")

``animation2`` names a second animation that plays with the first.
Without ``above``, the two are blended, and ``mix`` says how much of
the second there is: 0 is only the first and 1 only the second. The
two keep step. Each is always at the same part of its length, which
passes in a time between those that the two take, so that the feet of a
walk and a run meet the ground together, and ``mix`` can follow the
pace of the figure. Animations that are to be mixed this way begin with
the same foot.

With ``above``, the name of a bone, the second animation moves only
that bone and those that hang from it, and plays by itself: it begins
when ``animation2`` is assigned, and ends or begins again as ``loop``
says. A figure waves while it walks this way:

::

   guard.animation := "Walk"
   guard.animation2 := "Run"
   guard.mix := 0.4                    # a slow run

   guard.animation2 := "Wave"
   guard.mix := &null                  # all of the wave
   guard.above := "Spine"              # with arms and head

A ``fade`` holds for a change of ``animation2`` too. ``bones`` is
applied after both animations.

``parts`` holds a key for each material of the model, with null
values. A material without a name is ``"1"`` if it is the first in the
file, ``"2"`` if it is the second, and so on. A value changes how
everything made of that material is drawn, in this record only, and
null draws it as the file says again. ``"hidden"`` leaves the part out:
it is not drawn, casts no shadow and is not picked. Any other string
is a color that takes the place of the material's own, alpha
included. The material's texture is multiplied by it, so a texture in
grays takes any color. A record that ``Texture()`` returned takes the
place of the material's texture:

::

   every write(key(guard.parts))       # Coat, Helmet, Skin, ...
   guard.parts["Coat"] := "dark red"
   guard.parts["Helmet"] := "hidden"
   guard.parts["Skin"] := Texture(W, "face.png")

``bounds`` holds the size of the model in the pose it was made in, in
its own units and from its own origin. A model that is to be two units
high is drawn after a ``Scale()`` by two over its height:

::

   b := guard.bounds
   high := 2.0 / (b[5] - b[2])

A model is placed like any other shape: at ``x``, ``y``, ``z``
under the transformations in effect, so ``Rotate()`` turns it and
``Scale()`` sizes it. It is drawn in the materials of its file,
with their textures, which are looked for under the name the
file gives, then beside the model, then in the current
directory; a part without a material is drawn in the material
and texture in effect. With ``texmode=on`` or
``texmode=blend`` a material's texture is applied that way;
otherwise it is multiplied by the lit material. A material whose
diffuse alpha is less than 1 is see-through
(:ref:`section 7.14 <sec-seethrough>`). A ``.x`` file without
normals gets smooth ones. Models are lit, fogged, picked, given
looks and effects, and cast and receive shadows like everything
else in the scene.

From a glTF file, the nodes of its scene become the frames of
the skeleton, under their names; a node without a name is
``Node`` followed by its index, and of nodes that share a name
the first keeps it and the others get ``_2``, ``_3`` and so on.
The joints of each skin are bones, whose offsets are the skin's
inverse bind matrices. A mesh moves with its node, or with the
joints of its node's skin, each vertex with the four joints
that weigh most in ``JOINTS_0`` and ``WEIGHTS_0`` and, if
present, ``JOINTS_1`` and ``WEIGHTS_1``. Coordinates and
matrices are taken as the file has them, in the same space as
those of a ``.x`` file. Attributes may have any component type,
normalized or not, and may be sparse; indices may have 8, 16 or
32 bits. Triangles, strips and fans are drawn; points and lines
are not. A primitive without normals gets flat ones, the normal
of each triangle, as glTF asks.

Each glTF animation is an animation of the record, under its
name, or ``Anim`` followed by its index if it has none. Its
channels move nodes by translation, rotation and scale; a node
keeps the translation, rotation or scale it has at rest where no
channel gives one. Keys are blended along a line, rotations
along the shorter arc, or with ``STEP`` held until the next key.
A ``CUBICSPLINE`` channel is blended as a ``LINEAR`` one through
the values of its keys; its tangents are not used.

A glTF material is drawn with the base color factor and base
color texture of ``pbrMetallicRoughness`` and with its emissive
factor, as colors of the 8-bit values that glTF's linear ones
show as, with a dim highlight (specular 0.05, shininess 10). The
emissive texture is multiplied by the emissive factor. The normal
texture tilts the surface for the lights at every pixel, by its
``scale``; tangents in the file are not used, since the directions of
the texture on the surface are found from the texture coordinates. The
colors of vertices in ``COLOR_0`` are multiplied by the base color.
The metallic, roughness and occlusion textures are not used. The
textures of a material share one set of texture coordinates, that of
the base color texture, and one that asks for another set is left out.
A texture whose sampler has the ``magFilter`` ``NEAREST`` shows its
texels as squares from near, and any other blends them, whatever
``texfilter`` is. An ``OPAQUE`` material has no
alpha. A ``BLEND`` material is see-through by the alpha of its
factor and of its texture. A ``MASK`` material shows where the
texture's alpha times the factor's is at least ``alphaCutoff``
and nothing elsewhere. Images are PNG or JPEG data: files beside
the model, ``data:`` URIs, or views of a buffer. A primitive
without a material is light gray. Morph targets, cameras, lights
and extensions are not read, and a file whose
``extensionsRequired`` names an extension other than
``KHR_mesh_quantization`` or one of the ``KHR_materials_``
extensions is not read at all.

``DrawModel()`` fails if the file cannot be read as a ``.x``
text file, or, for a name that ends in ``.gltf`` or ``.glb``,
as a glTF 2.0 file, or if the model has no animation of that
name. A position that is not a number is run-time error 102, and
a model or animation that is not a string error 103. Every index,
offset, count and length in a glTF file is
checked against what it refers to, and a file that is not valid
fails. ``frame``,
``speed``, ``clock`` and ``fade`` are not negative. A ``frame``
past the end of an animation that loops counts from its beginning
again. The keys of ``bones`` are names of the model's bones, and
their values null or lists of 4 or 16 numbers. Those of ``parts`` are
names of its materials, and their values null, a color, ``"hidden"``
or a ``Texture()`` record. ``mix`` is from 0 to 1. A field that does
not hold such a value at a redraw is a run-time error at the
next ``Refresh()``. The error is 205 for a model that cannot be
read, an animation, bone or material name, list or color the model
does not take, a ``mix`` above 1,
or a negative number; 102 for a coordinate or a field that is not
a number, 101 for a ``loop`` that is not an integer, 103 for a
name that is not a string, 124
for ``bones`` or ``parts`` that is not a table, and 108 for a value in
``bones`` that is not a list.

The program below draws one model seven times, each record with
its own animation. One plays at half speed, one falls once and
stays down, and one turns its head aside through ``bones``. While
the figures move, the second changes between two animations every
three seconds and blends into each over half a second. For its
picture the program sets ``frame`` to pose each figure at a
chosen point of its animation. The model is the robot of
``uni/3d/models``, which has fourteen animations. The program's
first argument names another model, and its second the image
file.

.. literalinclude:: utr30/models.icn
   :language: unicon

.. figure:: utr30/models.png

   Wave with a ball in the hand, ThumbsUp, Dance with a hat, Punch,
   Jump, Idle with the head turned, and Death.

The next program changes the ``parts`` of the same model and mixes
its animations. A game can people a street with one file this way.

.. literalinclude:: utr30/parts.icn
   :language: unicon

.. figure:: utr30/parts.png

   As the file has it, two in other colors, one without its gray part
   and half way between a walk and a run, and one that waves above a
   walk.

The loader keeps a model as one array of vertices, each with up
to four bones and their weights, triangles grouped by material,
the frames of the skeleton and the keys of each animation set.
Posing gives one matrix for each bone: its keys, or the frame's
own transformation where the animation has none, are interpolated
at the time asked, multiplied down the skeleton, and combined
with the bone's offset matrix. Keys may be matrices or separate
rotations, scalings and translations; rotations are interpolated
as quaternions. A glTF file is read into the same model, and its
keys are kept as glTF gives them: a rotation, a scaling and a
translation, each blended on its own and then put together as
glTF puts a node's transformation together. Its images are kept
as their bytes and decoded, through a private temporary file that
is removed at once, the first time a display needs the texture.
During a fade the matrix a bone has in its
parent is taken apart into a position, a rotation and a scaling,
each is blended with the part of the pose the fade started from,
and the matrix is put together again. The matrices of ``bones``
are then multiplied in before the skeleton is multiplied down,
which is what makes the bones below follow. The renderer keeps
the vertices and triangles of each model on the GPU for as long as the window
lasts. At each draw it sends only the bone matrices, as the rows
of a small floating-point texture, and the default vertex shader
blends them by the weights of every vertex, so an animated model
costs no more to draw than a still one and takes part in the
shadow pass with the same shader. Picking, which is done on the
CPU, applies the matrices of the pose last drawn in C
(:ref:`section 7.7 <sec-picking>`). What a record plays, where it
is, and the pose it had when it was last drawn, from which a fade
starts, are kept with the model's data and not on the display
list.

The ``graphics3d`` package of ``uni/3d`` draws its skinned models
this way in the rendering mode ``"native"``:
``SkinnedModelObject3D(name, "native")`` loads and renders as in
the other modes, and ``calc_animation()`` then sets the
animation and frame of the record instead of moving every vertex
in Unicon. The record is the object's ``native`` field once
the object is rendered, and a program sets its ``fade`` and
``bones`` there. A glTF file, which only ``DrawModel()`` reads,
is loaded in this mode alone; ``load()`` then takes the
object's animation sets from the record's ``animations``. Twelve characters of 54,000 vertices and 506 bones
together take about 100 milliseconds a frame to pose in Unicon
and 5 to 8 to pose and draw this way, with Mesa's software
renderer on one core.

.. _sec-seethrough:

7.14 See-through draws
----------------------

A draw is see-through when the diffuse color of its material has
an alpha less than 1, or when it is textured and its texture has
a pixel whose alpha is less than 1. Such a draw blends with what
is behind it, so what is behind must be drawn first, whatever
order the display list gives.

In a redraw, see-through draws are held back until everything
else in the display list has been drawn, and are then drawn
from the farthest to the nearest, by the eye depth of the middle
of the box around what each draws. Draws at the same depth keep
the order of the list, and those in a lower ``layer`` come before
the others whatever their depth
(:ref:`section 7.18 <sec-overlay>`). They do not write the depth buffer, so
that one never hides another, while the depths of the opaque
draws still hide them. Particles come after them, and effects
after both. A see-through draw is one primitive: a shape, the
polygons or lines of one call, or the triangles of one material
of a model. Its own triangles are drawn in their own order, so a
closed see-through shape may show its far side over its near
side in places. 3D text is drawn where it comes in the list.

::

   Fg(W, "diffuse 0,0,65535,32768")        # half see-through blue
   DrawSphere(W, 0, 0, -4, 1)              # drawn after the cube
   Fg(W, "diffuse red")
   DrawCube(W, 0, 0, -8, 2)

See-through draws are drawn where they come in the list when the
display list is walked for picking or for a shadow map, so they
are picked and cast shadows as opaque ones do. A draw outside a
redraw, in a window with ``buffer=off``, is drawn at once.

In the program below, two see-through spheres stand in front
of a red cube, and a fence is a texture whose gaps are
transparent pixels of an image string.

.. literalinclude:: utr30/seethru.icn
   :language: unicon

.. figure:: utr30/seethru.png

   See-through spheres and a fence with transparent gaps.

.. _sec-colors:

7.15 Colors of vertices
-----------------------

A surface whose color changes across it, such as a terrain colored
by height or a mesh painted from data, needs a color at each
vertex. ``Colors()`` gives them:

::

   Colors(W, c1, c2, ...)            # or Colors(W, L)

Each argument, or each element of the list ``L``, is a Unicon
color string, alpha included. As with ``Normals()``, the colors
go to the vertices of every ``FillPolygon()``, ``DrawPolygon()``,
``DrawLine()``, ``DrawSegment()`` and ``DrawPoint()`` that
follows, the first color to the first vertex, until the next
``Colors()``; shapes such as ``DrawSphere()`` do not use them.
``Colors(W)``, with no colors, or an empty list turns them off.
Like ``Normals()``, ``Colors()`` puts a list on the display list,
which holds the name, its code and a real array of four numbers,
from 0 to 1, for each color; a redraw gives the colors to the
draws that follow them in the list.

A vertex's color takes the place of the material's diffuse
color, alpha included, and is interpolated across the triangles
and lines it is part of. The material's ambient color is multiplied
by it, so that a surface keeps its colors in the shade. Lighting, the
looks of ``Shading()``,
fog, textures and shadows apply as with the diffuse color; with
the ``flat`` look the colors are shown as they are. A color whose
alpha is less than 1 makes the draw see-through
(:ref:`section 7.14 <sec-seethrough>`). A draw with fewer colors
than vertices is not drawn, as one with fewer normals than
``Normals()`` asks for is not.

::

   Colors(W, "red", "green", "blue")
   FillPolygon(W, -1, -1, -4,  1, -1, -4,  0, 1, -4)
   Colors(W)                         # back to the diffuse color

``Colors()`` is a run-time error 103 with an argument or element
that is not a string, and fails on a string that is not a color. A large batch of
polygons with colors is kept on the GPU like any other
(:ref:`section 6.4 <sec-cache>`).

The program below colors a terrain by height. Its triangles are
drawn by one ``FillPolygon()`` with ``meshmode=triangles``, after
one ``Colors()`` with a color for each vertex.

.. literalinclude:: utr30/colors.icn
   :language: unicon

.. figure:: utr30/colors.png

   A terrain colored by height, and lit.

.. _sec-shaders:

7.16 Shaders of the program's own
---------------------------------

Where the built-in looks and effects do not reach, a program can
write the shader. Its source, in GLSL :cite:`GLSL330`, is a
Unicon string given where the name of a look or of an effect
goes:

::

   Shading(W, source, amount, color, params)
   Effect(W, source, amount, color, params)

A string that holds a ``{`` is taken as source. It has one or two
functions that the renderer calls, and whatever else they need:

.. list-table::
   :header-rows: 1

   * - Function
     - For
     - What it does
   * - ``vec3 shape(vec3 p)``
     - ``Shading()``
     - Gives the place of the vertex at ``p``.
   * - ``vec4 surface(vec4 color)``
     - ``Shading()``
     - Gives the color of a point whose color, lit and textured,
       is ``color``.
   * - ``vec4 screen(vec4 color, vec2 at)``
     - ``Effect()``
     - Gives the color of the point ``at`` of the frame, whose
       color is ``color``.

A shader for ``Shading()`` has ``shape()``, ``surface()`` or both.
The rest of the renderer goes on around them: the light and the
texture are on the color that ``surface()`` gets, and fog goes
over what it returns; what ``shape()`` moves is lit by the
normals of the moved surface, which are worked out from
``shape()`` itself, and casts its shadow from where it is. A
function that only one of the two needs is compiled for that one's
stage alone, so one for ``surface()`` can use what GLSL has for
fragments only, such as ``dFdx()``. The
multiple-line strings of Unicon, between ``"""``, hold the source
as it is written.

::

   waves := """
      vec3 shape(vec3 p) {
         p.y += 0.2 * sin(p.x * 3.0 + time);
         return p;
      }
      vec4 surface(vec4 color) {
         return mix(color, vec4(1), smoothstep(0.1, 0.2, scene.y));
      }
      """
   Shading(W, waves)

The functions can read these values:

.. list-table::
   :header-rows: 1

   * - Name
     - Type
     - Value
   * - ``time``
     - float
     - Seconds since the window was opened, or the value of
       ``"time"`` in ``params``.
   * - ``amount``, ``color``
     - float, vec3
     - Those of the record; 1 and white if null.
   * - ``scene``
     - vec3
     - ``shape()``, ``surface()``: the place of the point in the
       scene.
   * - ``texcoord``
     - vec2
     - ``shape()``, ``surface()``: the texture coordinates, those
       of ``Texcoord()`` with ``texmode=off`` too.
   * - ``normal``
     - vec3
     - ``shape()``: the normal, in the coordinates of ``p``.
       ``surface()``: the normal, as seen from the eye.
   * - ``point``
     - vec3
     - ``surface()``: what ``p`` was in ``shape()``.
   * - ``view``
     - vec3
     - ``surface()``: the direction to the eye, as seen from it.
   * - ``scenenormal``
     - vec3
     - ``surface()``: the normal, in the scene.
   * - ``depth``
     - float
     - ``surface()``: the distance to the eye.
   * - ``albedo``
     - vec4
     - ``surface()``: the color of the surface and its texture
       before any light, with its opacity.
   * - ``sun``, ``suncolor``
     - vec3
     - ``surface()``: the direction to the sun, as seen from the
       eye, and its diffuse color. The sun is the first light that
       is on and far away, one with ``from`` or ``position``.
       ``suncolor`` is black when there is none.
   * - ``ambient``
     - vec3
     - ``surface()``: the ambient light at the point: the 0.2 that is
       everywhere (:ref:`section 7.2 <sec-lighting>`) and what the lights add.
   * - ``fogcolor``
     - vec3
     - ``surface()``: the color of the fog, or black without fog.
   * - ``size``
     - vec2
     - ``screen()``: the size of the frame, in pixels of the display. A
       high-density display has two or more of them along each side of a
       pixel of the window.
   * - ``frame(at)``
     - vec4
     - ``screen()``: the color of the frame at another point.

A shader may use one of these names for something of its own: a
``uniform``, a constant, a function or a variable. Its own then hides
the one it is given.

``p`` and ``point`` are in the units that the program draws in.
They are measured from the middle of a shape that is drawn at an
``x``, ``y`` and ``z``, such as a sphere, from the origin of a
model, and from the origin of the coordinates for polygons and
lines. A pattern made from them stays on a sphere that moves, and
one made from ``scene`` runs on from one thing to the next.
``at`` goes from 0,0 in the lower left corner of the frame to 1,1
in the upper right one.

A direction that is told as seen from the eye goes with others of
that kind: ``dot(normal, sun)`` is how much a surface faces the
sun, and ``dot(view, -sun)`` how much the eye looks towards it.
Shadows are on the color that ``surface()`` gets, and not on
``suncolor``. The shader below lets the sun through leaves that
it is behind:

::

   leaves := """
      vec4 surface(vec4 color) {
         float through = max(dot(view, -sun), 0.0);
         return vec4(color.rgb + albedo.rgb * suncolor * through,
                     color.a);
      }
      """

**Settings.** What a shader declares as ``uniform`` can be set
from the program: ``params`` is a table of values by their names.
The field ``params`` of the record holds every setting that the
shader declares, with the value that the declaration gives it, or
zero, where the program gave none. A value that changes there
takes effect at the next ``Refresh()``.

::

   lava := """
      uniform float heat = 0.5;
      uniform vec3 glow = vec3(1, 0.4, 0);
      vec4 surface(vec4 color) {
         return color + vec4(glow, 0) * heat * (0.5 + 0.5 * sin(time));
      }
      """
   hot := Shading(W, lava, , , ["heat": 0.9; "glow": "red"])
   DrawSphere(W, -1, 0, -4, 0.5)
   cool := Shading(W, lava)          # the same shader, settings of its own
   DrawSphere(W, 1, 0, -4, 0.5)
   ...
   cool.params["heat"] := 0.2; Refresh(W)

.. list-table::
   :header-rows: 1

   * - Declared as
     - Value
   * - ``float``
     - A real, or a value convertible to one; error 102 if not.
   * - ``int``
     - An integer, or a value convertible to one; error 101 if
       not.
   * - ``bool``
     - 0 or 1; error 101 otherwise.
   * - ``vec2``, ``vec3``, ``vec4``
     - A list or an array of as many numbers: error 108 for
       another type, 205 for another size. Also a color for
       ``vec3`` and ``vec4``, the latter with its opacity.
   * - ``sampler2D``
     - The record of a ``Texture()``, or a texture handle; error
       101 for another type, 205 for a number that is no
       texture's. It is white until it is set. A shader can have
       eight. ``texture()`` mixes the four pixels around a place, and
       ``texelFetch()`` gives a single one.

``&null`` stands for the value that the shader gives the setting.
Uniforms of other types, and arrays, keep what the shader gives
them: they are not in ``params``, and setting one is error 205, as
is a name that the shader does not declare. One table can be given
to several uses of a shader, which then change together.

**Building shaders up.** A shader is a string: a procedure or a
file can supply it, one ``Shading()`` after another can use it, and
functions that several shaders use can be a string of their own,
put before each with ``||``.

**Errors.** A source that does not compile is run-time error 205,
at the call or at the ``Refresh()`` that finds it. ``&errortext``
has the line within the string and what the compiler says, which
differs from one driver to another:

::

   Run-time error 205
   line 3: 'heet' : undeclared identifier

A function that is declared otherwise than above, and a source
with none of the functions, are reported the same way.

**OpenGL ES.** With OpenGL ES (:ref:`section 4 <sec-use>`) the
same source is compiled as GLSL ES 3.00 :cite:`GLSLES300`, with
``highp`` as the precision of every float, int and sampler. A
shader that is to draw on phones too keeps to what both
languages accept. GLSL ES never turns an int into a float by
itself: a number that is a float has a decimal point
(``1.0 - x``, ``float h = 0.0;``), and an int becomes one with
``float(k)``. Constructors take either, as in
``vec3(1, 0.4, 0)``.

The value that a declaration gives a uniform is not in GLSL ES,
and can be written all the same: there the runtime leaves it out
of what it compiles, works it out, and sets it. It works out
numbers, ``true`` and ``false``, the constructors of ``float``,
``int``, ``uint``, ``bool``, the vectors of those, ``mat2``,
``mat3`` and ``mat4``, arrays of any of them, and ``+``, ``-``,
``*`` and ``/`` between such values, number by number. An int is
given to a ``float`` as its declaration is to the compiler of
OpenGL. ``#if``, ``#ifdef`` and their like choose the value where
they ask for numbers, for ``__VERSION__``, which is 300, and for
``GL_ES``, which only GLSL ES defines, with comparisons, ``!``,
``&&`` and ``||``. Two values whose ``#if`` asks for anything
else, such as a macro of the shader's own, are error 205. So is
a value that only a compiler can work out, such as one
that calls a function, names a constant or a macro, or
multiplies two matrices. Both are errors only with OpenGL ES, and
only if the shader makes use of the uniform:

::

   Run-time error 205
   line 2: OpenGL ES gives uniform x no such value: sin is not a number or a type of numbers

**Limits.** The version of the language is 3.30. The names above,
``main``, and names that begin with ``u_``, ``v_``, ``a_`` or
``gl_`` are the renderer's. Clicks go by the vertices before
``shape()`` moves them. ``surface()`` can ``discard`` a point, or
return an opacity less than 1; what is behind shows through in
order when the material is see-through too
(:ref:`section 7.14 <sec-seethrough>`). Particles, the sky, the
overlay and 3D text of styles ``pixmap`` and ``bitmap`` are drawn
without the shader.

The program below has five shaders: lava, water and a flag that
``shape()`` moves, a robot that dissolves, and hot air over the
frame.

.. literalinclude:: utr30/shaders.icn
   :language: unicon

.. figure:: utr30/shaders.png

   Lava at two heats, water, a flag and a dissolving robot.

A shader is compiled when its source is first met, by a window,
and kept with the window, looked up by the source; the settings
are sent to it when a redraw reads them. The source goes after
that of the renderer, in the vertex shader if it has ``shape()``
and in the fragment shader if it has ``surface()``.

.. _sec-sections:

7.17 Copies of a section
------------------------

A tree, a lamp or a rock is often drawn many times. A section
that ``WSection()`` made can be drawn again at other places:

::

   DrawSection(W, x, y, z, section)      # record gl_section

``section`` is what ``WSection()`` returned when the section was
opened, once it is closed. The copy is drawn as if its entries
stood in the display list here, moved by ``x``, ``y`` and ``z``:
with the matrix and the attributes in effect here, which the
section may change for itself; what it changes ends with it. So
``Rotate()`` and ``Scale()`` before it turn and size the copy, and a
section that sets no color takes the one in effect. Where two
bindings of the window take turns to draw in one section, each has
there the attributes that it had when the section was made.

::

   tree := WSection(W, "tree")
   DrawCylinder(W, 0, 0, 0, 1, 0.1, 0.1)
   DrawSphere(W, 0, 1.4, 0, 0.6)
   WSection(W)
   every i := 1 to 100 do
      DrawSection(W, ?0 * 40 - 20, 0, ?0 * 40 - 20, tree)

A copy holds no entries of its own: a change to the section shows
in every copy at the next redraw. The record has the fields
``x``, ``y``, ``z``, ``section`` and ``skip``; a copy whose
``skip`` is 1 is not drawn. A section that is itself skipped is
still drawn by its copies. A copy is drawn for picking and into
shadow maps as any draw is. When it is clicked, ``&pick`` has the
names of the sections that the copy is in as well as that of the
section.

A section can hold copies of others, 32 deep; one that draws
itself is run-time error 157. A section that is still open, or
that is not in the window's display list when it is drawn, is
error 156, a
value that is not a section error 107, and a position that is
not a number error 102. A copy starts from the matrices in effect
where it is drawn and has matrix stacks of its own, of the full
depth wherever it is drawn. A section that pops a matrix that
was pushed before it began can be drawn where it stands but not
as a copy: the copy is run-time error 151 when it is drawn. The entries of
``Effect()``, ``Skybox()`` and ``Shadows()``, which are for the
whole frame, are passed by in a copy. Particles in a copy are
emitted by each copy.

.. _sec-overlay:

7.18 The overlay and layers
---------------------------

Instruments, scores and menus are drawn over the scene, in pixels.
With ``overlay=on``, the functions that draw in a 2D window do
that in a 3D one:

::

   hud := Clone(W, "overlay=on", "font=sans,16", "fg=white")
   score := DrawString(hud, 20, 30, "Score 0")
   FillRectangle(hud, 20, 40, 100, 8)
   ...
   score.str := "Score " || n; Refresh(W)

Positions are in pixels from the upper left corner of the window,
as in a 2D window. ``DrawPoint()``, ``DrawLine()``,
``DrawSegment()``, ``DrawPolygon()``, ``FillPolygon()``,
``DrawRectangle()``, ``FillRectangle()``, ``DrawCircle()``,
``FillCircle()``, ``DrawArc()``, ``FillArc()``, ``DrawCurve()`` and
``DrawString()`` draw there, take the arguments that they take in
a 2D window, and go on the display list, so that every redraw
draws them again. Those that take a position and a size return a
record, whose fields, such as ``x``, ``y``, ``width`` and
``height``, can be changed; ``DrawString()`` returns one with
``x``, ``y`` and ``str``, and ``DrawCurve()`` one with ``points``.

What is in the overlay is not lit or fogged. It is drawn after
the effects, and nothing in the scene hides it. ``Fg()`` with an
opacity makes it see-through, and with ``texmode=on`` a rectangle
or a polygon shows the texture upright. ``Translate()``,
``Rotate()`` and ``Scale()`` move what is drawn in the overlay, in
pixels, with matrices of its own, and ``PushMatrix()`` and
``PopMatrix()`` go with them. Text is in the font of
the binding, which is set and measured there as in a 2D window:
``TextWidth()``, ``fheight``, ``ascent``, ``descent``, ``leading`` and
``fwidth`` are in pixels. Sections in the overlay can be picked,
before those of the scene. The shapes of the scene, such as
``DrawSphere()``, are run-time error 150 there.

The scene and the overlay are one display list. What changes in the
overlay is changed in the records of its draws, and ``EraseArea()``,
through any binding, empties both.

``overlay`` belongs to the binding, as ``fg`` does, so a clone for
the overlay leaves the rest of the program as it is
(:ref:`section 7.19 <sec-clones>`).

**Layers.** What is drawn in the overlay covers what was drawn
there before it. The attribute ``layer``, an integer that is 0
to begin with, puts things in front of others in another order: a
higher layer is closer to the viewer. Within a layer the order
of drawing holds.

::

   WAttrib(hud, "layer=10")              # a menu, over all else
   WAttrib(hud, "layer=-1")              # a frame behind the rest

In the scene, depth decides what hides what, and ``layer``
only orders what is see-through and particles, whose own order,
the farthest first, goes by their middles: a window pane in
layer 1 is drawn over smoke in layer 0, wherever they are. What
is opaque in the scene is not affected, and neither is 3D text.

The program below draws a wood of copies of one tree, under a sun
that stays where it is when the eye moves, with instruments over
it.

.. literalinclude:: utr30/overlay.icn
   :language: unicon

.. figure:: utr30/overlay.png

   Copies of a section, and instruments in the overlay.

``DrawImage()``, ``ReadImage()``, ``CopyArea()`` and the attributes
``clipx``, ``dx``, ``pattern`` and ``drawop`` are not for the overlay;
a texture shows a picture there.

.. _sec-clones:

7.19 Several bindings of a window
---------------------------------

``Clone()`` makes another binding of a window, with attributes of
its own. A 3D window has one display list, one eye and one set of
lights for all of its bindings. Its color and material, line width,
``dim``, ``slices``, ``rings``, texture, ``texmode``, ``normode``,
``meshmode``, ``Normals()``, ``Colors()``, look, fog, font,
``overlay`` and ``layer`` belong to each binding.

::

   grass := Clone(W, "fg=green", "slices=8")
   rocks := Clone(W, "fg=gray")
   Shading(rocks, "toon")
   DrawSphere(grass, 0, 0, -5, 1)
   DrawSphere(rocks, 2, 0, -5, 1)

What the bindings draw goes on the display list in the order in
which it is drawn. Where another binding goes on, a record with
its attributes, named ``Attribs``, goes on the list first, so that
a redraw draws each thing with the attributes of the binding that
drew it. A program that draws through one binding has no such
records. Look and fog are taken from the records of
``Shading()`` and ``Fog()``, so a change to one of these holds for
all that the binding drew with it.

.. _sec-sound:

7.20 Sound in the scene
-----------------------

``PlayAudio()`` starts a sound and returns its number, with which
``VAttrib()`` changes the sound while it plays and ``StopAudio()``
ends it. A sound with a place is heard from the eye of the window,
louder as the eye comes near and on the side where it is:

::

   fire := PlayAudio(W, "fire.wav", "loop=on", "at=12,0,-30")
   shot := PlayAudio("shot.wav", "volume=0.6")
   ...
   VAttrib(fire, "at=" || x || "," || y || "," || z)
   if VAttrib(shot) then write("it is still playing")
   StopAudio(fire)

.. list-table::
   :header-rows: 1

   * - Attribute
     - Default
     - What it is
   * - ``loop``
     - ``off``
     - ``on`` plays the sound over and over. Any number of
       sounds can loop. Set to ``off``, the sound plays to its
       end.
   * - ``volume``
     - 1
     - From 0 to 1.
   * - ``pitch``
     - 1
     - How many times as fast it plays, from 0.01 to 100; 2 is
       an octave higher.
   * - ``at``
     - ``off``
     - ``x,y,z``, the place of the sound in the coordinates of
       the scene, or ``off`` for none.
   * - ``reach``
     - 8
     - How far from its place it is half as loud.
   * - ``rate``
     - 44100
     - Samples a second of a list; for ``PlayAudio()`` alone.

A placed sound at distance *d* has the volume *v* / (1 + (*d* /
*reach*)\ :sup:`2`), as a lamp whose attenuation is ``1,0,q``. It
is heard as one channel, and its side is that of the eye's right
and left. A redraw moves the ear to where the eye is, so what is
heard goes with what is shown. The window is ``W``, or the
subject window ``&window`` if ``W`` is left out; with neither,
the ear is at 0,0,0 and looks towards negative z.

The sound comes from a WAV file (8 to 32 bits a sample, reals,
A-law, mu-law, and the ADPCM of IMA and of Microsoft), from an
Opus or Ogg Vorbis file, or from a list or array of numbers from
-1 to 1:

::

   beep := list(4410)
   every i := 1 to *beep do beep[i] := 0.3 * sin(i * 0.0627)
   PlayAudio(beep)                   # 440 Hz for a tenth of a second

Opus :cite:`RFC6716` is a free format that keeps speech and music
in small files: speech at 24,000 bits a second takes a sixteenth of
the size of a WAV file with 24,000 samples of 16 bits a second. A
file in the usual form for it :cite:`RFC7845`, with the name
``.opus`` or ``.ogg``, is decoded while it plays, and loops without
a gap. Programs such as ``opusenc`` and ``ffmpeg`` make them:

::

   opusenc --bitrate 24 speech.wav speech.opus

Opus files need libopus when Unicon is built, and Ogg Vorbis files
need libogg and libvorbis. ``$ifdef _OPUS`` tells whether the Unicon that
translates a program plays Opus files. At run time ``PlayAudio()`` fails
without Opus, and ``&errortext`` gives the reason:

::

   if not PlayAudio("speech.opus") then
      write(&errout, &errortext)

::

   cannot play sound: Unicon was built without Opus

A MIDI file plays where the system has a sequencer, macOS and
Windows, one at a time and always looping, with no place and no
pitch; its volume can be set on Windows.

``VAttrib(n, "volume")``, with a name and no value, returns the
value, and ``VAttrib(n)`` returns ``n``; both fail when the sound
has ended. The number of a sound is not given to another one, so
``StopAudio(n)`` never stops a sound that began later.

32 sounds can play together. One more takes the place of the
oldest that does not loop, and ``PlayAudio()`` fails if all of
them do. It also fails for a file that is not there or is no
sound, for a number out of range, and where there is no audio
device or Unicon was built without audio. ``&errornumber`` is then
1054, and ``&errortext`` gives the reason. A value of the wrong
type is error 103, or 102 in a list of samples, and an unknown
attribute or word error 205.

All sounds are mixed by the runtime and given to SDL 3 or
OpenAL as one stream, so that they are the same with both.

.. _sec-contexts:

8. Contexts per window system
=============================

8.1 X11
-------

The GLX framebuffer
configuration of the window's visual is looked up, and contexts are made
with ``glXCreateContextAttribsARB`` :cite:`GLXCreateContext`.
It asks for the newest core profile there is, from 4.6 down to
3.3, since some drivers, NVIDIA's among them, give exactly the
version asked for. A failure is reported as an X error, which is
caught, and a window that cannot have a core context fails to
open.

Texture names come from the display's table and are made with
``glGenTextures()`` in whatever context was current. A core
profile binds only names made in its own share group. So the
core contexts of a display all share with one extra context of
that display, and with its version. That context is never made
current and lives as long as the display. Window contexts are destroyed when their
windows close, and the share group survives them, so a closing
window first deletes its own buffers, meshes and glyph textures,
with its context current. The mesh caches are kept per window.

A window opened with ``canvas=hidden`` has no X window to draw on.
Its frames go to a GLX pixel buffer of the window's size, which
``Pixel()``, ``CopyArea()`` and ``WriteImage()`` read, so a program
can make pictures of 3D scenes without showing anything. When the window is
shown, it keeps its context and what it has drawn.

.. _sec-sdl:

8.2 SDL
-------

SDL builds :cite:`SDL3` draw 3D windows differently.
There is one hidden window with a root context that is never
deleted. Each 3D window has its own context, which shares
objects with the root context and renders into a framebuffer
object the size of the window. An on-screen 3D window is an
OpenGL window, and a finished frame is copied straight to it. It
is read back into the window's canvas only when something needs
the canvas, so ``Pixel()``, ``WriteImage()`` and ``CopyArea()``
see what was drawn. A window with 3D subwindows becomes an OpenGL
window at the first frame of one of them. Its canvas is copied
to the screen, and over it the frame of each 3D subwindow, at
its place. A 3D subwindow with another subwindow over it, a 3D
window that has subwindows, and every window with
``UNICON_GLDIRECT=0`` read each frame back.

The root context is made with
the newest core profile there is, from 4.6 down to 3.3, forward
compatible on macOS, and every window context with the same
version. The context attributes are set again before every
context is made, because SDL's own 2D renderers change them. If
no core profile root context can be made, no 3D window opens.

With OpenGL ES (:ref:`section 4 <sec-use>`) the root context and
the others are OpenGL ES 3.0 contexts, made and shared the same
way. On X11 SDL makes them with EGL, and its 2D renderers are
told to use EGL too, since SDL loads OpenGL one way at a time.
On Windows SDL makes them with WGL, as the functions of
``opengl32.dll`` reach no context that EGL made; where the driver
has no ``WGL_EXT_create_context_es2_profile``, there is no OpenGL
ES. The pixels of a canvas are 32-bit words of blue,
green, red and alpha. OpenGL ES uploads and reads them as they
are where the driver has ``GL_EXT_texture_format_BGRA8888`` (or
Apple's extension of that name) and ``GL_EXT_read_format_bgra``
and the machine is little-endian; otherwise they go as RGBA
bytes, and red and blue change places on the CPU. Pixels that
OpenGL reads three bytes at a time are read four at a time.

Because SDL contexts share buffers, textures and programs, these
outlive the context that made them. The backend deletes them
one by one when a 3D window is closed. Vertex array
objects are not shared, hence one per OpenGL context
(:ref:`section 6.3 <sec-backend>`).

As before, SDL builds open 3D windows only on the main thread.

8.3 macOS
---------

macOS has no core profile older than 3.2. The SDL build asks
for a core profile, forward compatible, and gets 4.1.
The shader source declares ``#version 330 core``
:cite:`GLSL330`, which 4.1 accepts, so one source serves every
platform. On Apple silicon
``WAttrib(w, "glversion")`` then reports a version that begins
``4.1 Metal``.

.. _sec-windows:

8.4 Windows
-----------

Native Windows builds look up ``wglCreateContextAttribsARB`` and
the OpenGL functions newer than 1.1 before the first 3D window
opens. WGL finds them only while a context is current, so a
hidden window is given a context of the old kind for as long as
they are looked up, and is then destroyed. The context of each
3D window is made with ``wglCreateContextAttribsARB``, for the
newest core profile there is, from 4.6 down to 3.3, and shares
its objects with one context that is never current, as on X11.
A window that cannot have a core context fails to open. On
32-bit Windows, OpenGL functions use the ``stdcall`` calling
convention, and the backend's pointers to them are declared so.

.. _sec-view:

9. The view: default frustum and ``fovangle``
=============================================

The near plane of the default viewing volume is at distance 0.25 and the far plane at 50000. At the near plane
the view spans ``x`` from -0.125 to 0.125, whatever the shape of
the window, and its height follows the window's aspect ratio.
That is a horizontal angle of about 53.13 degrees.

``WAttrib(w, "fovangle=60")`` sets the
*vertical* angle of view in degrees, as ``gluPerspective()``
does: the half height at the near plane becomes
``0.25 tan(fovangle/2)`` and the width follows the aspect
ratio. The near and far planes stay where they are. Setting the
attribute redraws the window. It may also be given in ``open()``,
and the window then opens with that view. A value of 0 goes back to the
default view, and so does never setting it. A value below 0, of
180 or more, or that is not a number makes the assignment fail.
``WAttrib(w, "fovangle")`` reports the angle, or 0.

The two kinds of view behave differently when a window is
resized. With the default, the width always spans the same
view, so a taller window shows more above and below. With an
angle, the height always spans the same view, so a wider window
shows more at the sides. In a square window,
``fovangle=53.130102`` gives the default view, since
``tan(53.13/2)`` is 0.5.

``resolution`` draws the scene with fewer pixels than the window has
and enlarges it, which is faster where each pixel takes long to
color: in a large window, on a phone, and with shadows, effects or
shaders of the program's own. A value above 1 is how many pixels the
shorter side gets, and one up to 1 is a part of the width and height.

.. code-block:: unicon

   WAttrib(w, "resolution=720")     # 1280 by 720 in a 16:9 window
   WAttrib(w, "resolution=0.5")     # a quarter of the pixels
   WAttrib(w, "resolution=1")       # every pixel, the default

A window whose shorter side has no more pixels than the value asks
for draws every pixel. The overlay, with its text and menus, always
has all of the window's pixels. ``linewidth`` stays in pixels of the
window, but a line is at least one of the scene's pixels wide. The
attribute may also be given in ``open()``, and
``WAttrib(w, "resolution")`` reports it. It takes effect at the next
``Refresh()`` of a window with ``buffer=on``; with ``buffer=off``
every pixel is drawn. A value that is 0 or less, or that is not a
number, makes the assignment fail.

.. _sec-fullscreen:

10. The ``fullscreen`` attribute
================================

``WAttrib(w, "fullscreen=on")`` makes a window fill the screen,
and ``fullscreen=off`` puts it back. ``WAttrib(w,
"fullscreen")`` reports ``on`` or ``off``. The attribute applies
to 2D and 3D windows alike. Subwindows cannot be fullscreen. It
may be given in ``open()``, in which case the window is made
fullscreen when it is mapped.

- **SDL** asks SDL for fullscreen, then takes the new size.
- **X11** asks the window manager with the
  ``_NET_WM_STATE_FULLSCREEN`` state :cite:`EWMH` when the
  window manager lists it as supported. A window that is not
  resizable has its size limits lifted while it is fullscreen.
  Without such a window manager, the window covers the screen
  itself: it moves to the top-left corner and takes the size of
  the display, and ``fullscreen=off`` restores the old place
  and size.
- **Windows** drops the window frame and covers the monitor the
  window is on; ``off`` puts back the frame, place and size.

A window manager may take a moment to resize the window, and on
a system with several monitors it gives the window one of them.

.. _sec-diffs:

11. Differences programs may notice
===================================

Images are not pixel-identical to those of earlier releases. The
differences below are deliberate: rendering details of the
fixed-function pipeline were not reproduced where they do not
matter to programs.

- **Per-fragment lighting.** Highlights are smoother, most
  visibly on spheres and cylinders with few slices.
- **Tessellation.** Shapes are built by new tessellators with
  the same ``slices`` and ``rings``, so their vertices, and the
  lighting at them, differ slightly from GLU's.
- **Full disks.** Earlier releases drew a full disk
  (``angle2`` of 360 or more) with 15 slices and 5 rings
  whatever was asked, and honored ``slices`` and ``rings`` only
  for partial disks. Both are honored for both.
- **Automatic normals.** Earlier releases computed one normal,
  from the first three vertices, for a whole 3D polygon, and
  only when it had more than nine coordinates; otherwise the
  normal was (0, 0, 1). Every triangle gets the normal of
  its own plane.
- **Textures.** Images that are not powers of two keep their
  full size, and minified textures are filtered through
  mipmaps instead of taking the nearest texel. The alpha of a
  PNG file, and the transparent pixels of an image string or a
  GIF file, make a texture see-through where earlier releases
  drew them opaque, in the background color.
- **See-through draws** come after all others, the farthest
  first (:ref:`section 7.14 <sec-seethrough>`); earlier releases
  drew them in the order of the display list.
- **Wide lines** are rectangles with square ends, as wide as
  ``linewidth`` says on every platform, where OpenGL's own were
  limited to the widths its driver offered
  (:ref:`section 7.5 <sec-lines>`).
- **3D text** is drawn by FreeType, with its own glyph
  rasterization and triangulation, where earlier releases used
  FTGL :cite:`FTGL`. It is available whenever the build has
  FreeType.
- **EraseArea()** starts a display list, and sets back at once
  the attributes that say how one thing is drawn: the material,
  ``dim``, ``linewidth``, the look, fog, ``Colors()`` and the
  source of texture coordinates. Earlier releases did so at the
  next redraw, so what was drawn before it differed from what the
  redraw drew. The attributes that are usually set once stay:
  ``texmode``, the texture, ``slices``, ``rings``, ``meshmode``,
  ``normode``, ``Normals()``, the font, ``overlay`` and ``layer``.
- **A redraw starts from the attributes that the display list
  began with**, not from those that the last redraw ended with.
- **EraseArea()**, **DrawString()**, **DrawLine()**,
  **DrawPoint()**, **DrawPolygon()** and **DrawSegment()** with
  ``buffer=on`` leave it to ``Refresh()`` to show the frame, as the
  other drawing functions do; earlier releases showed it at each of
  these calls. ``DrawString()`` with 3 arguments and no string is
  run-time error 103.
- **IdentityMatrix()** undoes the changes to the current matrix
  since the redraw, or the copy of the section, began.
- **MP3 files** are not played by ``PlayAudio()``, whose formats
  are in :ref:`section 7.20 <sec-sound>`.
- **OpenGL 3.3.** A 3D window needs an OpenGL 3.3 core profile
  (:ref:`section 4 <sec-use>`).

What programs can observe stays the same: the display list,
matrix and light semantics, attribute values, matrix stack
limits, the default view, and the contents of ``&pick``.

.. _sec-testing:

12. Testing and frame rates
===========================

12.1 The test suite
-------------------

``tests/opengl`` runs under X11, on ``$DISPLAY`` or on a private
Xvfb server through ``xvfb-run``. Mesa's software renderer is
enough. SDL builds on Linux run them the same way, through SDL's
X11 video driver, all but ``fullscreen``, which needs a window
manager, then once more with ``UNICON_GLDIRECT=0``, and once more
with ``UNICON_GLES=1``, against the same expected output each
time. A machine that cannot make an OpenGL ES 3.0 context skips
that pass and prints a ``SKIP`` line. The tests that count pixels
run once more with ``UNICON_SCALE=2``, as on a display of twice
the density. With no display they run only ``gl3d``, on SDL's
offscreen driver. SDL builds on macOS run them on the Mac's
display, all but ``fullscreen``.

The tests open 3D windows, subwindows and 2D windows next to
them, and must run cleanly on any 3D build. ``gl3d`` checks 3D
drawing by the pixels it reads back. These tests cover the
renderer:

- ``frames`` draws thirteen scenes, each in a new window:
  shapes, sphere detail, materials, lights, transforms,
  ``Eye()``, ``fovangle``, lines, ``meshmode``, textures,
  automatic texture coordinates, fog and 3D text. It reduces each frame to an 8 by 6 grid of mean colors
  and compares it with ``frames.ref``. Every cell must stay
  within 48 of 255 of the reference, and one cell, where a
  shape's edge falls, within 112. ``FRAMES_RECORD=1`` records
  the reference again after an intended change.

- ``font3d`` draws an ``H`` in each 3D text style and counts
  lit pixels in and around the letter. It checks that bitmap
  and pixmap text face the screen however the scene is turned,
  that UTF-8 and Latin-1 strings draw the same characters, and
  that a character beyond Latin-1 draws. It draws pixmap text
  at more sizes than glyph images are kept for, and the first
  size again.
- ``shaping`` measures and draws lines that run from right to left
  and letters that join, and opens a font by the name of its file.
- ``fov`` measures the height of a cube on the screen. It
  checks the default view, ``fovangle=53.130102`` against the
  default in a square window, 90 degrees, a wide window with
  and without an angle, 90 degrees given in ``open()``, and
  that 180 and a non-number are refused.
- ``fullscreen`` turns ``fullscreen`` on, checks that the window
  grew and a cube is still drawn, turns it off, and checks that
  the old size is back. It also opens a window with
  ``fullscreen=on``.
- ``looks`` reads the row of pixels across a lit sphere. It
  checks that ``flat`` draws one color, that ``toon`` draws a
  few, and that ``rim`` lights the edge, and then fog, changes
  to the fields of the two records, turning fog off, and the
  values that are refused.
- ``particles`` sets the ``clock`` field of its records and
  reads the pixels around an emitter. It checks that smoke is
  gray and goes away once its particles have lived, that a
  flame is yellow to red and points where told, that a burst is
  fired once, that snow and rain fall, and that a sphere in
  front hides particles behind it.
- ``effects`` reads the pixels across a red sphere. It checks
  that blur softens the edge, that an outline darkens it, that
  ``grade`` 0 turns red gray and a later ``Effect(W)`` takes
  that away, that a vignette darkens the corners, that bloom
  spreads light around a white sphere on black, and the values
  that are refused.
- ``skybox`` reads a column of pixels down the window. It
  checks that a gradient goes from its top color to a paler
  horizon, that ``bottom`` colors the lower half, that a sphere
  in front hides the sky, that a sky put after the sphere in
  the list still stays behind it, that a panorama read from an
  image file is red above and blue below, and the values that
  are refused.
- ``shadows`` looks down on a red sphere above a white floor
  and finds the darkest gray in the window. It checks that the
  sphere's shadow darkens the floor, that a smaller ``amount``
  darkens it less, that ``size`` and ``light`` 0 still cast it,
  that light1, which is off, ``amount`` 0 and taking the record
  away cast none, and the values that are refused.
- ``shadowlights`` puts a red sphere in front of a white wall,
  lit by two lights from either side, and counts the pixels
  across the window that shadows darken on each side of the
  sphere. It checks that the first light, one light, and a list
  of two each darken the side they should, that a light given
  twice counts once, that a light that is off casts none, that a
  spot casts a shadow and is the first that can by default, that
  a point light casts none, and the lists that are refused.
- ``colors`` draws a triangle with a red, a green and a blue
  corner and reads the pixels near the corners. It checks that
  each corner has its color and the middle a mix, that redraws
  draw the same, that the colors stay for later draws until
  ``Colors(W)`` turns them off, that they are lit, that alpha makes the triangle see-through,
  that lines and points take them, that a large batch with
  colors is drawn the same at every redraw, that a polygon with
  too few colors is not drawn, and what is refused.
- ``pickmodel`` draws a model of two bones and a sphere, each in
  a section, turns on picking, and clicks in the window with
  ``xdotool``. It checks that a click finds the model's upper
  and lower halves at rest, the sphere, and nothing beside
  them, that the upper half is found where the bent pose puts
  it and not where it was, and that a click after the model's
  clock has moved on finds the pose last drawn. It runs where
  ``xdotool`` is installed, which the Linux CI jobs install.
- ``model`` writes a small ``.x`` model, an arm of two bones
  with two animations, and draws it with ``DrawModel()``. It
  compares a grid of mean colors of several poses, set by
  ``frame``, with ``model.ref``. With ``clock`` set, it then checks against those poses
  that an animation plays at the file's pace and at the
  ``speed`` asked, stops at speed 0, starts again at its end or
  stays there with ``loop`` 0, and starts at its beginning when
  the record is given another animation. Bones are then turned
  and moved through ``bones``: half of the animation's quarter
  turn set on the upper bone gives the pose of its middle key,
  and on top of that key the pose of its last; a matrix on the
  lower bone moves the upper one with it, and one more pose is
  compared with the reference. With ``fade`` set, a change of animation shows the
  old pose at first, the pose half way between the two in the
  middle and the new one at the end, a change in the middle of a
  fade starts from the pose shown, and a zero or null ``fade``
  changes at once. ``xmodel`` draws its
  model once more in the ``"native"`` mode of the ``graphics3d``
  package.
- ``place``, ``parts`` and ``mixing`` check what a program does with
  a model while it is drawn: cubes drawn at the place of a bone, the
  size in ``bounds``, parts that are recolored, hidden or given
  another texture, two animations mixed in step or above a bone, and
  the places that ``BonePlace()`` returns under transformations.
  ``parts`` also draws the colors of vertices, the normal and emissive
  textures of a glTF file, and a texture with each ``texfilter``.
- ``gltf`` writes the arm of ``model`` as a ``.x`` file and as
  three glTF files: a ``.glb`` file, a ``.gltf`` file with its
  buffer and image in files beside it, and one with both in
  ``data:`` URIs. Its glTF animations turn the upper bone with
  a rotation channel, move the arm with a translation channel,
  and move it in one step with a ``STEP`` channel. It checks
  that each glTF file draws the same grids of mean colors as
  the ``.x`` file in poses of each animation, by the clock and
  with a bone turned through ``bones``, that the colors of a
  material and of a texture are drawn, that a ``BLEND``
  material is see-through and a ``MASK`` one hidden below its
  cutoff, that the ``graphics3d`` package draws the ``.glb``
  file in its ``"native"`` mode, and that a short ``.glb``
  file, an index past the end of a list, JSON that is cut off,
  a missing buffer file, a required extension that is not read
  and a list of required extensions that holds a number fail.
- ``stores`` changes a coordinate of a kept batch in every way
  a program can: by assignment, swap, augmented and reversible
  assignment, through a variable from ``!``, after a collection
  and from another thread. It checks that each shows on the next
  redraw.
- ``batch`` draws a floor of 800 triangles under a sphere that
  casts a shadow on it, and reads a grid of pixels. It checks
  that the floor is drawn the same after several redraws, when
  the renderer draws it from the GPU, that
  coordinates changed through ``WindowContents()`` show at the
  next ``Refresh()`` and stay, and that changed normals do too.
- ``lines`` draws lines with ``linewidth`` 1, 2, 5 and 11 and
  counts the pixels across them. It checks that each is exactly
  as wide as asked, that a line is as long as its ends are
  apart, that a line is as wide far away as nearby, and that a
  strip, a line through the near plane and a line of no length
  are drawn. It also checks the width of a line that ``shape()``
  moves, and that lines which ``shape()`` leaves in place look the
  same as with no ``shape()``.
- ``state`` checks what one draw must not leave for the next: a
  textured polygon after a sphere that has no texture, the alpha
  of an ``r,g,b,a`` color with ``rgbmode=24``, and colors given
  to ``open()`` in two windows.
- ``seethru`` draws see-through squares in front of opaque ones
  and reads the pixels between them. It checks that a
  see-through square shows an opaque one behind it that comes
  later in the list, that of two see-through squares the nearer
  is over the farther, that the clear half of a PNG texture and
  the transparent pixel of an image string show what is behind,
  that an opaque texture hides it, and that a see-through sphere
  still casts a shadow.
- ``lights`` lights a white wall in front of the eye and reads
  its brightness in the middle and near the edge. It checks that
  a directional light lights it evenly, that a point light
  lights the middle most, that attenuation dims it, that a spot
  lights only around its direction, more narrowly with a smaller
  cutoff, that ``spot 0,0,0`` and ``position`` undo it, what the
  light reads back as, and the words and values that are refused.

- ``attribs`` checks that a redraw starts from the attributes
  that the display list began with, and which ones
  ``EraseArea()`` sets back.
- ``clones`` draws in one window by turns through several
  clones, in and out of sections that are skipped, and checks
  that each keeps its color, look and font.
- ``layers`` draws see-through squares and smoke in several
  layers, near and far, and reads which one is in front.
- ``overlay`` draws each shape in the overlay and finds the box
  around its pixels and how many there are. It checks changes to
  the records, the matrices, the order of the layers, pictures,
  text and its measures, and what is refused.
- ``sections`` draws copies of a section, in rows and in each
  other, moved, skipped, by clones and in the overlay, and
  checks what is refused.
- ``shaders`` compiles more than a hundred shaders. It checks
  each function and value of
  :ref:`section 7.16 <sec-shaders>`, settings of every type,
  what light, shadows, fog, textures, copies and other effects
  do with a shader, and the error and the line of each mistake.
- ``uniforms`` checks the values that declarations give the
  uniforms of a shader: numbers, vectors, matrices and arrays,
  with arithmetic, in ``Shading()`` and in ``Effect()``, the
  line of an error after them, and with OpenGL ES the error for
  a value that the runtime cannot work out.
- ``wrong`` gives each of the newer functions and attributes a
  wrong value and checks that it is refused and that nothing of
  it stays in the display list.
- ``fewer`` draws with ``resolution`` below 1 and checks that the
  scene has fewer pixels and the overlay all of them.
- ``over2d``, ``mix2d3d``, ``sub3d`` and ``sub2don3d`` draw in 2D
  on a 3D window, read it, and open windows within it.
- ``prims``, ``matrix``, ``contents``, ``text3d``, ``texfile``,
  ``texclone``, ``dyntex``, ``resize`` and ``reopen`` go through
  the functions of earlier releases, one area each, and must run
  without an error.
- ``hidden`` draws in hidden windows, reads their pixels, writes
  them into a file, changes the size of one, and shows it.
- ``edges`` draws corner cases: a matrix left pushed, lights given
  to ``open()`` and to ``Clone()``, long lists of coordinates,
  records that ``Texture()`` and a redraw refuse, and models with
  empty meshes, opposite rotations or numbers that are not finite.

.. _sec-fps:

12.2 Frame rates
----------------

``gltour`` (:ref:`section 5 <sec-example>`) writes the frame rate
it averaged over its 58 seconds, and in each of its stages. These
are from one Linux machine: an AMD Ryzen 9 9950X with an NVIDIA
GeForce RTX 4060 (driver 595.84), Ubuntu 24.04 in an X11 session,
and a 75 Hz screen. The window is 960 by 540.

.. list-table:: Average frames per second over the tour
   :header-rows: 1

   * - Build
     - Vsync on
     - Vsync off
   * - X11
     - 74
     - 4518
   * - SDL
     - 768
     - 764

Vsync off means ``__GL_SYNC_TO_VBLANK=0``. With vsync on, an X11
build waits for the screen at every buffer swap, so it runs at the
screen's rate, using 1.5 seconds of CPU time over the tour.

With vsync off, an X11 build draws about 6600 frames per second
until the shadows come on, about 3300 with shadows, particles and
the outline effect, and about 2400 with bloom, a vignette and
snow.

The SDL row is for frames read back into the window's canvas,
as windows with ``UNICON_GLDIRECT=0`` are drawn
(:ref:`section 8.2 <sec-sdl>`). The read back waits for the GPU
to finish each frame and costs about a millisecond whatever the
scene, and SDL's renderer, which shows the canvas, does not wait
for the screen, so vsync makes no difference there. It draws
about 845 frames per second in the first stages and 665 in the
last. An on-screen 3D window copies its frames straight to the
screen instead, and ``UNICON_VSYNC`` sets whether it waits for
it; that path is not in the table.

.. _sec-future:

13. Future work
===============

The work ahead, in roughly the order it is planned.

**A backend interface.** The backend already has a small set of
entry points (:ref:`section 6.3 <sec-backend>`). The entry
points of ``ropengl.ri`` still follow the shape of OpenGL 1.x
calls, such as light numbers counted from ``GL_LIGHT0``; with
those gone, the backend can become a table of operations chosen
when the first 3D window
opens: buffers, textures, a pipeline, draw, and reading pixels
back. Creating a context stays with each window system (GLX,
WGL, SDL), so the renderer never asks which one it is on.

**Newer OpenGL on the same backend.** 3.3 stays the floor. The
contexts are already the newest version the driver has, so the
OpenGL backend can turn on what that version offers, such as tessellation (4.0), compute
shaders and debug output (4.3), rather than being duplicated
per version.

**Render to texture.** Framebuffer objects would let a program
draw a scene into a texture.

**Extruded text.** Extruded text needs a depth.

**Image comparison.** ``frames`` compares coarse grids. Keeping
a difference image for each scene that strays would make the
differences easier to judge, and would check a new backend
against the OpenGL one.

**Effects.** Shaders allow more than the built-in looks and fog
of :ref:`section 7.8 <sec-looks>` and the effects of
:ref:`section 7.10 <sec-effects>`. More looks and fog modes fit
the same two functions, and more effects, such as depth of
field or ambient occlusion, fit ``Effect()``. Bloom and blur
could work on a frame of half the size, which would be faster
and give a wider glow. Particles
(:ref:`section 7.9 <sec-particles>`) could gain textures and
collisions with the ground; at very large counts,
moving them in a compute shader (OpenGL 4.3) would take the
bookkeeping off the CPU. Shadows
(:ref:`section 7.12 <sec-shadows>`) come from up to four lights
with one map each; cascades of maps would keep them sharp from
near to far, and point lights would need a cube of six maps
each.

**Models.** The vertices and triangles that ``DrawModel()``
(:ref:`section 7.13 <sec-models>`) reads could be given to the program
as lists, for it to change and to draw. Other file formats, such as
``.obj``, need only a loader that fills the same model data, and
animations could come from another file than the mesh. glTF morph
targets would need vertices of their own for each target, blended on
the GPU by weights that the record would set.

**Shaders.** The functions that a shader can hold
(:ref:`section 7.16 <sec-shaders>`) are looked up by name, so
others can be added without a change to programs: one that lights
a surface, or one for the sky or for particles. Arrays and
matrices fit the table of settings. An editor that knows a string
to be a shader, by the comment ``//shader`` that it begins with,
can color it and check it with a tool such as
``glslangValidator``.

**An SDL GPU backend.** The frontend makes no OpenGL calls, so
a second backend can be written against the SDL GPU API, which
uses Metal on macOS, Direct3D 12 on Windows and Vulkan
elsewhere. That one backend reaches all three, so Unicon need
not target Direct3D or Vulkan itself. It would serve SDL builds
the way SDL already serves 2D.

**The shader language.** OpenGL takes GLSL. SDL GPU takes
SPIR-V, Metal's shading language or DXIL, depending on the
driver. The default shader can ship precompiled for each, but the
shaders of programs are GLSL, and need a translator, such as
glslang with SDL_shadercross, for backends that do not take it.

**2D on the same backend.** The OpenGL 2D drawing work could
later sit on this backend instead of keeping its own OpenGL
code.

**Open questions.** Appending to the display list from one
thread while another redraws the window is not protected, and on X11
a 3D window can be drawn in only by the thread that opened it.

References
==========

.. bibliography:: utr30.bib

:title: Building Games with the 3D Graphics Package
:author: Jafar Al-Gharaibeh
:trnumber: 34
:date: December 2026
:copyright: 2026, Jafar Al-Gharaibeh
:organization: Unicon Project
:contact: http://unicon.org
:abstract: The package graphics3d provides classes for scenes of
   objects, models and cameras on top of the 3D functions of
   Unicon, the package game provides what moves them, and the package
   gui3d provides menus over them. This report describes the parts that
   games and other moving scenes are made of: a game loop with the state of
   the keys and of the fingers on a touch screen, objects that move and
   pools of them, a camera that
   follows an object and relates points of the scene to pixels, a
   landscape with a shape and colors of its own that tells how high
   it is, meshes built from many shapes, obstacles, characters
   that walk about by themselves, stories told by scripts, whole
   scenes read from files, and see-through menus.
:keywords: Unicon, 3D graphics, games, game loop, camera, terrain,
   animation, package graphics3d, package game, package gui3d, menus, technical report.
:docclass: report

.. _sec-intro:

1. Introduction
===============

The 3D functions of Unicon draw shapes, models, light, shadows and
effects :cite:`AlGharaibeh:UTR30`. A game needs more than drawing:
time that passes at the same pace on every machine, keys that are
held down, things that move, a view that follows them, and ground to
stand on. Three packages provide these as classes:

- ``graphics3d`` has what a scene is made of: objects, models, meshes,
  a landscape and a camera.
- ``game`` has what makes a scene a game: a game loop, the state of the
  keys, pools, obstacles, characters, stories told by scripts, and whole
  scenes read from files. It uses ``graphics3d`` for the characters and
  the scenes only. The rest of it serves 2D games as well.
- ``gui3d`` has what the user of a scene chooses with: menus over a 3D
  window. It uses neither of the others.

All are written in Unicon and use only public functions, and each of
their parts can be used without the others. The game below has a ship
that turns while the left arrow key is held down:

::

   import graphics3d, game

   class Game : GameLoop(ship)
      method update(dt)
         if keys.down("left") then ship.rotate(0, 90 * dt, 0)
         ship.step(dt)
      end
   initially(w)
      self.GameLoop.initially(w)
      ship := MovingObject3D("ship")
      ship.set_render_func(draw_ship)
      ship.set_locationxyz(0.0, 0.0, -4.0)
      ship.set_velocityxyz(0.0, 0.0, -2.0)
      ship.render()
   end

   procedure main()
      &window := open("Game", "gl", "size=960,540") | stop("no window")
      Game().run()
   end

   procedure draw_ship()
      Fg("light blue")
      DrawCylinder(0, 0, 0, 1.0, 0.4, 0.0)
   end

.. _sec-summary:

1.1 Summary of Changes
----------------------

The packages ``game`` and ``gui3d`` are new. They and ``graphics3d``
have these new classes and procedures. Touch screens and sensors add a
keyword, a letter of an attribute, two read-only attributes and a
function to the language.

.. list-table:: New keyword, attributes and function
   :header-rows: 1

   * - Name
     - What it is
     - Section
   * - ``&finger``
     - The finger that made the last ``&lpress``, ``&ldrag`` or
       ``&lrelease``, from 1; 0 for a mouse and for all other events
     - :ref:`2.2 <sec-touch>`
   * - ``t`` in ``inputmask``
     - Every finger on a touch screen is reported, as a left mouse
       button of its own
     - :ref:`2.2 <sec-touch>`
   * - ``dpi``
     - Read-only: the pixels of the window in an inch, an integer
     - :ref:`2.3 <sec-screen>`
   * - ``safearea``
     - Read-only: the part of the window that is clear of notches,
       rounded corners and system bars, as ``WxH+X+Y``
     - :ref:`2.3 <sec-screen>`
   * - ``getsensor(s)``
     - The last values of the sensor ``s`` of a phone or tablet,
       ``"tilt"``, ``"acceleration"``, ``"rotation"`` or ``"battery"``,
       as a list of reals. Without ``s`` it generates the names of the
       sensors that the device has
     - :ref:`2.4 <sec-sensors>`

.. list-table:: New classes
   :header-rows: 1

   * - Class
     - Package
     - What it is
     - Section
   * - ``GameLoop(w)``
     - ``game``
     - Handles events, moves the scene on and draws it, frame after
       frame
     - :ref:`2 <sec-loop>`
   * - ``Keys()``
     - ``game``
     - Which keys are held down, and which were just pressed
     - :ref:`2.1 <sec-keys>`
   * - ``Touch(w, keys)``
     - ``game``
     - The fingers on a touch screen: controls that hold keys down,
       taps, swipes and a pinch
     - :ref:`2.2 <sec-touch>`
   * - ``TouchStick``
     - ``game``
     - A stick under a thumb, made by ``Touch.stick()``
     - :ref:`2.2 <sec-touch>`
   * - ``TouchButton``
     - ``game``
     - A round button that holds a key, made by ``Touch.button()``
     - :ref:`2.2 <sec-touch>`
   * - ``MovingObject3D(name, shape)``
     - ``graphics3d``
     - An object with a velocity, a spin and a lifetime
     - :ref:`3 <sec-moving>`
   * - ``ObjectPool(maker, n)``
     - ``game``
     - Objects that are used again and again, such as shots
     - :ref:`3.1 <sec-pool>`
   * - ``MeshBuilder(color)``
     - ``graphics3d``
     - Many shapes drawn as one mesh
     - :ref:`6 <sec-mesh>`
   * - ``Obstacles(cell)``
     - ``game``
     - What stands in the way on the ground
     - :ref:`7 <sec-obstacles>`
   * - ``Actor(name, file)``
     - ``game``
     - An animated character that finds its own way
     - :ref:`8 <sec-actor>`
   * - ``Story(w)``
     - ``game``
     - Scripts that tell what happens, what they wait for, and the
       words that they show
     - :ref:`9 <sec-story>`
   * - ``World(w)``
     - ``game``
     - A ``Story`` with a whole scene, which can be read from a file; a
       place in it is a record ``Spot``
     - :ref:`10 <sec-world>`
   * - ``Menu(w)``
     - ``gui3d``
     - A see-through menu over a 3D window, for the keys and the mouse,
       from left to right or from right to left
     - :ref:`11 <sec-menu>`

.. list-table:: New methods of existing classes of graphics3d
   :header-rows: 1

   * - Method
     - What it does
     - Section
   * - ``Camera``: ``follow()``, ``orbit()``, ``zoom()``
     - Look at an object from behind it, from around it, from closer
     - :ref:`4 <sec-camera>`
   * - ``Camera``: ``heading()``
     - The way it looks, for an actor that the player drives
     - :ref:`4 <sec-camera>`
   * - ``Camera``: ``to_screen()``, ``ray()``, ``ground_at()``
     - Relate points of the scene to pixels and back
     - :ref:`4.1 <sec-screen>`
   * - ``Terrain``: ``shape()``, ``paint()``, ``smooth()``
     - Give the land its heights, colors and light
     - :ref:`5 <sec-land>`
   * - ``Terrain``: ``height_at()``, ``normal_at()``
     - How high the land is at a point, and which way is up
     - :ref:`5 <sec-land>`

.. list-table:: New procedures
   :header-rows: 1

   * - Procedure
     - Package
     - What it returns
     - Section
   * - ``noise(x, z, octaves)``
     - ``graphics3d``
     - A smooth random height
     - :ref:`5.1 <sec-noise>`
   * - ``mixcolor(c1, c2, t)``
     - ``graphics3d``
     - A color between two others
     - :ref:`5.1 <sec-noise>`
   * - ``angle_between(a, b)``
     - ``game``
     - How far to turn from one heading to another
     - :ref:`8 <sec-actor>`

:ref:`Section 12 <sec-diffs>` lists what is different in the classes and
procedures that ``graphics3d`` had.

Most sections end with a program and a picture of it, and
:ref:`section 13 <sec-example>` has a complete small game. The programs
are in ``doc/utr/utr34``. Started with the name of a file, each writes
its picture there.

**Conventions.** Distances are in the units of the scene and angles
in degrees. An object that is turned by 0 degrees around the y axis
faces along the z axis, and one turned by ``h`` degrees faces along
``sin(h)``, 0, ``cos(h)``. Times are in seconds.

A subclass shares the fields of its superclass by name. The fields and
methods that the new classes keep for themselves therefore begin with
``actor_``, ``camera_``, ``grid_``, ``keys_``, ``loop_``, ``menu_``,
``mesh_``, ``pool_`` or ``terrain_``, and those of ``Story`` and
``World`` with ``script_``, ``told_``, ``text_``, ``note_``,
``scene_``, ``shape_``, ``land_`` or ``air_``. The other names are for
programs to use.

.. _sec-loop:

2. The Game Loop
================

``GameLoop(w)`` draws the scene in the window ``w``, or in
``&window``, again and again. It makes ``w`` the ``&window``, draws with
``buffer=on``, and adds the releases of keys, the closing of the
window and the changes of the keyboard focus, ``k``, ``c`` and ``f``, to
the ``inputmask``. A program makes a class of
its own from it, which gives the methods it needs, and calls ``run()``:

.. list-table::
   :header-rows: 1

   * - Method to give
     - When it is called
   * - ``update(dt)``
     - Once a frame, to move the scene on by ``dt`` seconds. It is
       not called while the loop is paused.
   * - ``event(e)``
     - With every event of the window, as ``Event()`` returns it.
   * - ``drag(dx, dy, e)``
     - When the mouse moves with a button held down, with the number
       of pixels it moved. A finger that is on no control of a
       ``Touch`` is a mouse here, the one that has been down longest
       if there are several.
   * - ``focus(here)``
     - When the window gets the keyboard, with ``here`` 1, or loses it
       to another window, with ``here`` null. A game can pause then.
   * - ``draw()``
     - To show the frame. Without one of the program's own it calls
       ``Refresh()``, or ``WSync()`` for a 2D window.

``dt`` is real time, so a motion of ``speed * dt`` in every frame has
the same speed on a fast machine and on a slow one. After a delay,
such as a window that was dragged, ``dt`` is no more than ``maxdt``.

.. list-table::
   :header-rows: 1

   * - Field
     - What it is
   * - ``window``
     - The window.
   * - ``keys``
     - The state of the keys (:ref:`section 2.1 <sec-keys>`).
   * - ``paused``
     - ``update()`` is not called while this is not null.
   * - ``time``
     - The seconds that ``update()`` has been given so far.
   * - ``fps``
     - The frames drawn per second, over the last half second.
   * - ``maxfps``
     - No more frames are drawn in a second than this. The default
       is null, for no limit but that of the display.
   * - ``maxdt``
     - The longest step, 0.1 seconds by default.
   * - ``mousex``, ``mousey``
     - Where the mouse was at its last event.
   * - ``touch``
     - The ``Touch`` of the window, if the program made one
       (:ref:`section 2.2 <sec-touch>`).

``run()`` returns when the user closes the window or the program calls
``quit()``. The window is still open then: it goes away when the program
closes it or ends. ``frame()`` does one round of the loop, for a program that
has a loop of its own, and fails when it is time to end.
``fullscreen("on")`` and ``fullscreen("off")`` make the window fill
the screen and go back, and ``fullscreen()`` changes from one to the
other.

A class can also replace ``draw()``, which shows the frame, and
``now()``, the time in seconds that the loop goes by. With a ``now()``
that returns 1/30 more at each call, a program writes the frames of a
film, however long each of them takes to draw.

.. _sec-keys:

2.1 Keys
--------

``Event()`` reports each key as it goes down or up. A game asks
instead whether a key is down at this moment. The field ``keys`` of a
``GameLoop`` answers that:

::

   if keys.down("left", "a") then ...      # held down
   if keys.pressed("space") then ...       # went down since the last frame

Both return the first of the keys they are given for which it is so,
and fail if there is none. A key that repeats while it is held is
pressed once.

A key is named by its character, in lower case for the letters a to
z, or by one of the
names ``up``, ``down``, ``left``, ``right``, ``home``, ``end``,
``pageup``, ``pagedown``, ``insert``, ``delete``, ``f1`` to ``f12``,
``space``, ``enter``, ``escape``, ``tab``, ``backspace``, ``shift``,
``control`` and ``meta``. When the window loses the focus, all keys
come up.

A program without a ``GameLoop`` can create a ``Keys()`` itself. It
passes every event to ``event(e)`` and calls ``clear_pressed()`` at
the end of each frame. Its field ``released`` is the set of the keys that
came up since then, and ``clear()`` lets go of all keys. ``press(k)``
and ``release(k)`` act as if the key ``k`` went down or came up, for a
test or a demonstration that plays by itself. The window needs
the letter ``k`` in its
``inputmask`` attribute to report keys that come up; a ``GameLoop``
sets it.

``way(cam)`` returns the heading that the arrow keys, or ``w``, ``a``,
``s`` and ``d``, ask for as the player sees it through the camera
``cam``, and fails while none is down. It is made for ``drive()`` of an
``Actor`` (:ref:`section 8 <sec-actor>`).

``hold(k)`` holds the key ``k`` down as the keyboard does, and
``let_go(k)`` takes one ``hold(k)`` back. A key is up when the keyboard
has let it go and every hold of it was taken back. A control on the
screen holds its key this way (:ref:`section 2.2 <sec-touch>`), and so
can a program that plays itself.

The program below flies a ship. ``update()`` asks for the keys that are
held down, ``event()`` handles those that count once, and ``drag()``
turns the camera. The text is drawn in the overlay of the window, and
the flame of the engine is a particle emitter
:cite:`AlGharaibeh:UTR30`.

.. literalinclude:: utr34/ship.icn
   :language: unicon

.. figure:: utr34/ship.png
   :alt: A ship with a burning engine over a grid

   The ship after a second and a half of up and left.

.. _sec-touch:

2.2 Touch
---------

On a touch screen a game is played with the thumbs. A window whose
``inputmask`` attribute has the letter ``t`` reports every finger as a
pointer of its own: ``&lpress`` when it goes down, ``&ldrag`` when it
moves and ``&lrelease`` when it lifts, with ``&x`` and ``&y``. The
keyword ``&finger`` tells the fingers apart. A finger has the lowest
number from 1 that is free when it goes down and keeps it until it
lifts; a mouse is finger 0. A touch that the system takes away, as
when a notification is pulled down or the window loses the input focus,
is released at ``&x`` and ``&y`` of -1, and no other event of a finger
is there. Without the ``t`` the first finger is the mouse and the
others are ignored.

``Touch(w, keys)`` is to the fingers what ``Keys`` is to the keyboard.
It sets the ``t``, takes every event, and gives the game controls on
the screen that hold keys of ``keys`` down. The game then asks
``keys.down("f")`` and does not care whether the key or the button is
held. A ``GameLoop`` passes its events to the ``Touch`` in its field
``touch``:

::

   class Game : GameLoop(stick, fire, rocket)
      method update(dt)
         local a
         if keys.down("f") then shoot()            # the key or the button
         if keys.pressed("d") then launch()
         if a := stick.angle() then steer(a, stick.push())
      end
   initially(w)
      self.GameLoop.initially(w)
      touch := Touch(window, keys)
      stick := touch.stick("left", 22, 9)          # ring and knob, in mm
      fire := touch.button("f", 15)                # holds the key f
      rocket := touch.button("d", 11, "tap")       # one press per arrival
      fire.place(22, 20)                           # from the right and bottom
      rocket.place_at(fire, 21, 180)               # 21 mm to its left
      touch.slide(fire, rocket)
   end

Sizes and places are given in millimetres, so that a button is as large
under the thumb on a phone as on a tablet; what the methods return is in
pixels. How many pixels a millimetre has follows from the window's
``dpi`` attribute, unless ``density(d)`` says it. Places are counted
from the edges of the window's ``safearea``, so no control is under a
notch. Both are read again when the window's size changes. Every rule
holds for the mouse as well, which is how a game for fingers is tried
out on a desktop.

.. list-table:: Methods of ``Touch``
   :header-rows: 1

   * - Method
     - What it does
   * - ``stick(side, ring, knob)``
     - Makes a ``TouchStick`` on the ``"left"`` or the ``"right"``, with
       a ring and a knob that many mm across.
   * - ``button(key, size, mode)``
     - Makes a ``TouchButton``, ``size`` mm across, that holds ``key``.
       With the mode ``"hold"``, the default, the key is down while a
       finger is on the button; with ``"tap"`` it is down for the frame
       in which a finger arrives, so that a thumb that rests on the
       button presses it once.
   * - ``slide(from, onto, ...)``
     - A finger that went down on ``from`` also sets off the ``onto``
       buttons that it slides to, and holds ``from`` until it lifts.
   * - ``tap()``
     - ``[x, y]`` of a touch on no control that went down and up within
       300 ms and moved less than 2 mm, since the last frame.
   * - ``swipe()``
     - ``[dx, dy]`` in mm of a touch on no control that moved more
       than 8 mm and lifted within 500 ms, since the last frame.
   * - ``pinch()``
     - While two fingers on no control are down, how far apart they are
       as a ratio of how far they were at first.
   * - ``interrupted()``
     - Succeeds once after the system took touches away. A game pauses
       on it.
   * - ``release_all()``
     - Lets go of every control and forgets every finger. A
       ``GameLoop`` calls it when ``paused`` changes, so that controls
       answer only to touches that begin after a pause.
   * - ``mirror(on)``
     - The left-handed layout: every control is mirrored about the
       vertical centre line of the window.
   * - ``scale(f)``
     - Makes every control ``f`` times its size. A button is never less
       than 9 mm across.
   * - ``mm(x)``, ``density(d)``
     - The pixels in ``x`` mm; ``density(d)`` sets the pixels in a
       millimetre, and with a null ``d`` goes back to those of the
       window.
   * - ``safe()``
     - The part of the window that controls are placed in, its safe
       area, as ``[x, y, width, height]``.
   * - ``draw(w)``
     - Draws the controls as outlines, dim when idle and bright while
       touched, in ``w`` or in the window. Those of a 3D window are in
       its overlay, where they stay and each call moves them; a 2D window
       is drawn on anew.
   * - ``event(e)``, ``frame(dt)``
     - For a program with a loop of its own: it passes every event to
       ``event(e)``, and calls ``frame(dt)`` at the end of each frame,
       before ``clear_pressed()`` of the keys.

A finger belongs to the control that it went down on until it lifts. A
press is given to the button under it, to the nearest one if several
are; else to a stick whose area it is in and that no finger has; else it
is on no control and can be a tap, a swipe or one end of a pinch. Up to
five fingers are followed. A key and a button that hold the same name
do not let go of each other.

A ``TouchStick`` is a floating stick. Its centre is where the finger
lands, and a finger that goes further than the ring drags the ring
along, so that a thumb never runs off it. Shortly after the finger has
left, the stick is back at its resting place.

.. list-table:: Methods of ``TouchStick``
   :header-rows: 1

   * - Method
     - What it does
   * - ``angle()``
     - Where the stick is pushed to, in degrees counter-clockwise from
       the x axis of the window: 0 is right and 90 is up. It fails in
       the dead zone and while no finger has the stick.
   * - ``push()``
     - How far it is pushed, from 0.0 to 1.0 at the ring.
   * - ``active()``, ``shown()``
     - Succeed while a finger has it, and until 0.4 seconds after.
   * - ``place(x, y)``
     - Its resting place, in mm from its side of the safe area and from
       the bottom: 26 and 24 by default.
   * - ``area(x, y, w, h)``
     - Where a finger takes the stick, as fractions of the window from
       its top left corner. By default it is the 45 percent of the width
       on its side, below the top 15 percent.
   * - ``dead(d)``, ``far(d)``
     - Nothing is pushed within ``d`` mm of the centre, 1.5 by default;
       further than ``far``, 6 by default, the stick holds its key.
   * - ``key(name)``
     - The key that it holds while pushed far, such as the one of the
       engine. It holds none by default.

Its fields ``cx``, ``cy`` and ``r`` are the centre and the radius of the
ring in pixels, and ``kx``, ``ky`` and ``kr`` those of the knob, for a
game that draws the stick itself.

.. list-table:: Methods of ``TouchButton``
   :header-rows: 1

   * - Method
     - What it does
   * - ``place(x, y)``
     - Its centre, in mm from the right edge of the safe area and from
       the bottom.
   * - ``place_at(b, d, a)``
     - Its centre is ``d`` mm from that of the button ``b``, in the
       direction ``a`` degrees counter-clockwise from the x axis.
   * - ``pad(d)``
     - It takes a touch up to ``d`` mm outside its circle, 1.5 by
       default.
   * - ``held()``
     - Succeeds while a finger is on it.
   * - ``arrived()``
     - Succeeds if a finger went down on it or slid onto it in this
       frame.
   * - ``enable(flag)``
     - With a null ``flag`` it is not pressed, as during a cool-down,
       until it is enabled again. A touch on it does nothing, unless an
       enabled button is there too.

Its fields ``x``, ``y`` and ``r`` are its centre and radius in pixels.

The program below is the ship of :ref:`section 2.1 <sec-keys>` for two
thumbs. The stick turns it, and the button holds the ``up`` key, which
is its engine on a keyboard too. A tap on the scene pauses it, and so
does a touch that is taken away.

.. literalinclude:: utr34/touch.icn
   :language: unicon

.. figure:: utr34/touch.png
   :alt: A ship over a grid, a stick at the lower left and a button at the lower right

   One finger pushes the stick up and to the right, another holds the
   button.

.. _sec-screen:

2.3 The Screen of a Window
--------------------------

Two attributes of a window say what a program needs to know of the
screen it is on, and ``Touch`` goes by them. They can only be read; to
set one is run-time error 147, as for ``displaywidth``, and error 145
in ``open()``.

``WAttrib(w, "dpi")`` is the number of the window's pixels in an inch,
an integer. It is nominal, the size that the system wants things to
look, not a measure of the glass: 96 times the display's scale with SDL
graphics, the resource ``Xft.dpi`` or else 96 on X11, and the setting of
the display on Windows.

``WAttrib(w, "safearea")`` is the part of the window that is clear of
notches, rounded corners and system bars, as ``WxH+X+Y``, the form of
``geometry``. Where nothing covers a window, as on most desktops, it is
the whole window.

.. _sec-sensors:

2.4 Sensors
-----------

``getsensor(s)`` returns the last values of a sensor as a list of reals.

.. list-table:: Sensors
   :header-rows: 1

   * - Name
     - Values
   * - ``"tilt"``
     - How the device is held, two angles in degrees. The first, from -90
       to 90, is 0 when the left and right side of the screen are at one
       height, and grows as the right side goes down. The second is 0 when
       the device lies on its back, 90 when it stands upright, and beyond
       that when it leans over the user
   * - ``"acceleration"``
     - Meters per second squared along x, y and z. It includes gravity: a
       device that lies on its back has 9.8 along z
   * - ``"rotation"``
     - The speed at which the device turns about x, y and z, in degrees
       per second, positive when counter-clockwise as seen from the
       positive end of the axis
   * - ``"battery"``
     - The charge in percent, then 1.0 if the device is plugged in and
       0.0 if it is not

The axes are those of the screen as the user sees it, x to the right, y up
and z toward the user, and turn with the picture when the system turns it.

::

   if t := getsensor("tilt") then
      ship.turn(t[1] / 30)          # steer by turning the phone

Angles for steering forward and back are best taken from the way the user
holds the device at the start. ``tilt`` follows a change within a tenth of
a second, so that a shake does not count as tilt.

``getsensor()`` generates the names of the sensors that the device has.
``getsensor(s)`` fails if it does not have ``s``, or has no value yet. A
sensor starts at its first use, which waits up to a quarter of a second
for a value; a program asks again in each round of its loop. A value that
is not a string is run-time error 103.

Sensors are read with SDL graphics, where SDL finds them: on Windows and
on phones. Other systems have none, and there the function fails. The
battery is that of a laptop too, and the system is asked for it at most
once in a second.
Location, camera and microphone are not sensors in this sense.

.. _sec-moving:

3. Objects that Move
====================

``MovingObject3D(name, shape)`` is a ``BasicObject3D`` with these
fields:

.. list-table::
   :header-rows: 1

   * - Field
     - What it is
   * - ``velocity``
     - A ``Vector3``, in units per second.
   * - ``spin``
     - A ``Vector3``, in degrees per second around the x, y and z
       axes.
   * - ``life``
     - The seconds it has left; null, the default, for no end.
   * - ``shape``
     - A section made with ``WSection()``, which it draws.

``step(dt)`` moves it on. When its life has run out it is hidden and
``step()`` fails; ``show()`` shows it again, with no end until it is
given another ``life``. ``set_velocityxyz()`` and ``set_spinxyz()`` set
the components of the two vectors.

An object can be drawn by a ``render_func`` or by the
``render_details()`` of a class of the program, as every
``BasicObject3D``. Given a ``shape``, it draws a copy of that section
with ``DrawSection()``. Any number of objects can share a section,
which the program draws once. Setting the field ``skip`` of the
section hides the original and leaves the copies.

.. _sec-pool:

3.1 Pools
---------

Shots, sparks and enemies come and go all the time.
``ObjectPool(maker, n)`` makes ``n`` objects at the start, each with
``maker(i)``, and renders them hidden. They can be of any class with
the methods ``render()``, ``show()``, ``hide()``, ``step(dt)`` and
``is_colliding(o)``, as ``MovingObject3D`` is. A program takes one
when it needs it and gives it back, so the display list stays as it is:

::

   shots := ObjectPool(new_shot, 30)
   ...
   if s := shots.take() then {          # fails when all are in use
      s.life := 2.0
      s.set_location(ship.loc)
      }
   shots.step(dt)                       # moves all that are in use
   every s := shots.collisions(rock) do {
      shots.give(s)
      ...
      }

.. list-table::
   :header-rows: 1

   * - Method
     - What it does
   * - ``take()``
     - Returns an object that was not in use, and shows it. It has the
       place, the velocity and what was left of its ``life`` when it was
       last in use.
   * - ``give(o)``
     - Hides the object and keeps it for the next ``take()``.
   * - ``step(dt)``
     - Calls ``step(dt)`` of each object in use, and takes back those
       for which it fails.
   * - ``active()``
     - Generates the objects in use. They can be given back
       meanwhile.
   * - ``collisions(o)``
     - Generates the objects in use that ``is_colliding(o)`` is true
       of.
   * - ``count()``
     - How many are in use.

A fountain shows both classes at work. Its pool has 150 objects that
share six shapes. Each one is taken, thrown up with a spin, and given
back by ``step()`` when its life of two and a half seconds is over.

.. literalinclude:: utr34/fountain.icn
   :language: unicon

.. figure:: utr34/fountain.png
   :alt: Boxes, balls and cones that fly up and fall down

   The fountain after three seconds.

.. _sec-camera:

4. The Camera
=============

A ``Camera`` keeps the position and the direction of the eye and sets
them with ``Eye()``. ``follow(o, dt, height)`` looks at the object
``o`` from behind. Called in every frame with ``dt``, it goes after the
object smoothly; without ``dt`` it is there at once. It looks at a
point ``height`` units above the place of the object, 1 if omitted.
These fields say from where:

.. list-table::
   :header-rows: 1

   * - Field
     - Default
     - What it is
   * - ``distance``
     - 6
     - How far from the object the eye is.
   * - ``yaw``
     - 0
     - How far around the object from straight behind it.
   * - ``pitch``
     - 15
     - How far above it.
   * - ``ground``
     - null
     - A ``Terrain`` that the eye stays above.
   * - ``obstacles``
     - null
     - The ``Obstacles`` that the eye stays in front of
       (:ref:`section 7 <sec-obstacles>`).
   * - ``free``
     - null
     - If it is not null, the camera does not turn with the object, and
       ``yaw`` is the heading that it looks along.
   * - ``return_after``
     - null
     - A free camera turns back behind an object that moves when
       ``orbit()`` was not called for this many seconds.
   * - ``window``
     - null
     - The window; ``&window`` if null.

``orbit(h, v)`` adds to ``yaw`` and ``pitch``, which stays between -5
and 85, and ``zoom(f)`` multiplies the distance. The method ``drag()``
of a ``GameLoop`` is the place to call ``orbit()``. With ``obstacles``,
the eye comes nearer to the object at once when something is between
the two, so that the player never looks at the back of a wall, and goes
back slowly when the way is free. ``heading()`` returns the heading that
the camera looks along. After ``follow()``,
``rotate()``, ``slide()`` and ``move()`` go on from where the camera is.

The next program looks at one car through four cameras. It draws in a
hidden window and copies each view into the window that it shows.

.. literalinclude:: utr34/views.icn
   :language: unicon

.. figure:: utr34/views.png
   :alt: A car on a road from four sides

   follow() as it is, and after orbit() and zoom().

.. _sec-screen:

4.1 Points and Pixels
---------------------

.. list-table::
   :header-rows: 1

   * - Method
     - What it returns
   * - ``to_screen(x, y, z)``
     - The pixel where the point is seen, as a list of its x and y.
       It fails for a point behind the eye.
   * - ``ray(x, y)``
     - The direction in which the pixel lies from the eye, as a
       ``Vector3`` of length 1.
   * - ``ground_at(x, y, h)``
     - The point at height ``h``, 0 if omitted, that the pixel shows,
       as a ``Vector3``. It fails above the horizon.

With the overlay of a 3D window :cite:`AlGharaibeh:UTR30`,
``to_screen()`` puts a name or a marker where a thing of the scene is
seen:

::

   if p := cam.to_screen(o.loc.x, o.loc.y + 2, o.loc.z) then {
      label.x := p[1]
      label.y := p[2]
      }

Here each thing carries its name, and a click on the ground puts a flag
there.

.. literalinclude:: utr34/labels.icn
   :language: unicon

.. figure:: utr34/labels.png
   :alt: A tower, a tent and a well with their names, and two flags

   Names from to_screen(), and flags from ground_at().

.. _sec-land:

5. The Land
===========

A ``Terrain`` is a grid of ``rows`` by ``cols`` points, 40 by 40 by
default, ``length`` units long in x and ``width`` in z, 300 each by
default. Land made by ``shape()`` has its corner at its location. These
methods give it its look, before ``render()``:

.. list-table::
   :header-rows: 1

   * - Method
     - What it does
   * - ``shape(f)``
     - Makes ``f(x, z)`` the height at each point. ``f`` can also be a
       window or the name of a picture, whose brightness then gives
       the height, from 0 for black to ``height`` for white, which is
       0.25 by default.
   * - ``paint(f)``
     - Makes ``f(x, y, z, slope)`` the color at each point. ``slope``
       is 0 where the land is level and near 1 on a wall. Colors
       blend from point to point.
   * - ``smooth()``
     - Lights the land as a curved surface instead of flat triangles.

``x`` and ``z`` go from 0 to ``length`` and ``width``. ``generate()``
and ``load()`` are other ways to get heights. ``texture_file`` puts a
picture on the land, once for each unit of its length. The whole land is
one entry of the display list, so a large one is drawn fast.

Two methods answer for a point of the scene, with the location and the
scaling of the land taken into account, but not a rotation:

- ``height_at(x, z)`` returns the height of the land. It is that of the
  triangles as they are drawn, so what stands there touches the
  ground. A point beyond the edge has the height of the edge.
- ``normal_at(x, z)`` returns the direction that points straight out of
  the land, as a ``Vector3`` of length 1.

::

   land := Terrain("land")
   land.rows := land.cols := 129
   land.length := land.width := 100.0
   land.shape(hill)
   land.paint(tone)
   land.smooth()
   land.render()
   ...
   ball.loc.y := land.height_at(ball.loc.x, ball.loc.z) + 0.7

An island takes one procedure for its shape and one for its colors.
The color depends on the height and, for the rock, on the slope.

.. literalinclude:: utr34/island.icn
   :language: unicon

.. figure:: utr34/island.png
   :alt: A mountainous island in a blue sea

   An island of 193 by 193 points.

.. _sec-noise:

5.1 Noise and Colors
--------------------

``noise(x, z, octaves)`` returns a number from 0 to 1 that changes
smoothly with ``x`` and ``z`` and is the same every time. It rises and
falls about once from one whole number to the next, so ``x`` and
``z`` are divided by the size of the hills. Each octave after the
first adds hills of half the size and half the height.

``mixcolor(c1, c2, t)`` returns the color that is ``t`` of the way from
``c1`` to ``c2``, for ``t`` from 0 to 1. Colors are given as for
``Fg()``.

A map of the noise shows what the octaves add. The colors below come
from ``mixcolor()``.

.. literalinclude:: utr34/octaves.icn
   :language: unicon

.. figure:: utr34/octaves.png
   :alt: Four gray patterns with more and more detail, and four maps

   The same place with more and more octaves.

.. _sec-mesh:

6. Meshes of Many Shapes
========================

A forest drawn tree by tree has thousands of display list entries.
``MeshBuilder(color)`` puts shapes that stand still together into one:

::

   m := MeshBuilder()
   every !trees do {
      m.color("brown").cone(x, y, z, 1.6, 0.2, 0.15, 6)
      m.color("dark green").cone(x, y + 1.2, z, 2.4, 1.3)
      }
   m.draw()

.. list-table::
   :header-rows: 1

   * - Method
     - What it does
   * - ``color(c)``
     - Sets the color of what follows; white at first.
   * - ``box(x, y, z, dx, dy, dz)``
     - Adds a box with its middle at the point. It is a cube if only
       ``dx`` is given.
   * - ``cone(x, y, z, h, r1, r2, n)``
     - Adds a cone that stands on the point, ``h`` high, with radius
       ``r1`` there and ``r2``, 0 if omitted, at the top. With equal
       radii it is a cylinder. It has ``n`` sides, 12 if omitted.
   * - ``ball(x, y, z, rx, ry, rz, n)``
     - Adds a ball around the point, or an ellipsoid.
   * - ``roof(x, y, z, dx, dy, dz)``
     - Adds a roof with two slopes that stands on the point, ``dx`` long,
       ``dy`` high and ``dz`` wide.
   * - ``add(m, x, y, z, turn, size, colors)``
     - Adds a copy of all that is in the ``MeshBuilder`` ``m``, turned by
       ``turn`` degrees around the y axis and ``size`` times as large.
       ``colors`` is a table of other colors for those of ``m``.
   * - ``quad(...)``, ``triangle(...)``
     - Adds a flat piece with four or three corners, given
       counterclockwise as seen from its front.
   * - ``vertex(x, y, z, nx, ny, nz)``
     - Adds a corner with its normal. Every three make a triangle.
   * - ``draw(w)``
     - Draws the mesh in ``w`` or ``&window``.
   * - ``count()``, ``clear()``
     - The number of triangles; begin again.

All but ``draw()`` and ``count()`` return the ``MeshBuilder``, so that
calls can follow each other in one expression. A mesh drawn inside a
section can be the shape of any number of objects
(:ref:`section 3 <sec-moving>`).

A village can be one mesh. Each procedure adds one kind of thing to
the ``MeshBuilder`` it is given.

.. literalinclude:: utr34/village.icn
   :language: unicon

.. figure:: utr34/village.png
   :alt: Houses around a church, among trees

   The village has 12500 triangles in a single mesh.

.. _sec-obstacles:

7. Obstacles
============

``Obstacles(cell)`` holds circles and boxes on the ground: trees, rocks,
houses, walls.
They are kept by where they are, so a question about one place looks
only at what is near it. ``cell`` is the size of the squares they are
kept in, 8 if omitted; about twice the radius of most obstacles suits
it.

.. list-table::
   :header-rows: 1

   * - Method
     - What it does
   * - ``add(x, z, r, what, top)``
     - Adds an obstacle of radius ``r`` and returns it. ``what`` is any
       value, for the program to know it by, and ``top`` is how high it
       reaches; without it nothing sees over it.
   * - ``add_box(x, z, w, d, turn, what, top)``
     - Adds one with sides, ``w`` by ``d`` units with its middle at
       ``x``, ``z``, turned by ``turn`` degrees around the y axis.
   * - ``discard(o)``
     - Takes away what ``add()`` or ``add_box()`` returned.
   * - ``keep(o)``
     - Puts back what ``discard()`` took away.
   * - ``near(x, z, r)``
     - Generates the obstacles that a circle of radius ``r`` touches,
       with the fields ``x``, ``z``, ``r``, ``what`` and ``top``, and
       for a box ``w`` and ``d``.
   * - ``slide(x, z, r)``
     - Returns where a circle that moves to the point ends up, as a
       list of x and z: there, or beside what is in the way. An object
       moved with it slides along obstacles.
   * - ``sight(x1, y1, z1, x2, y2, z2, thick)``
     - Returns how much of the way from the first point to the second is
       free, from 0.0 to 1.0. An obstacle that has a ``top`` is not in
       the way above it. With ``thick``, only obstacles of at least that
       radius count.

Two objects that move are compared with ``is_colliding()``, which
every ``BasicObject3D`` has.

``Obstacles`` needs no 3D window. This program draws the paths of balls
that move to the right, as seen from above.

.. literalinclude:: utr34/paths.icn
   :language: unicon

.. figure:: utr34/paths.png
   :alt: Lines from left to right that bend around gray circles

   The paths of nine balls between rocks.

.. _sec-actor:

8. Characters
=============

``Actor(name, file)`` is a ``MovingObject3D`` that ``DrawModel()`` draws
from an animated model in a DirectX ``.x`` or glTF 2.0 file. The
program tells it what to do, and ``step(dt)`` does it: the character
turns to where it goes, stays on the ground, keeps out of obstacles,
and is shown standing, walking or running by how fast it is.

.. list-table::
   :header-rows: 1

   * - Method
     - What the character does
   * - ``go_to(x, z, speed)``
     - Goes there and stands. It walks if ``speed`` is omitted.
   * - ``follow(o, d)``
     - Stays within ``d`` units of the object ``o``, 3 if omitted, and
       runs when it is far behind.
   * - ``wander(r)``
     - Walks about within ``r`` units of where it is, and rests in
       between.
   * - ``patrol(points)``
     - Walks from one point of a list to the next, over and over. A
       point is a list of x and z.
   * - ``drive(h, speed)``
     - Goes along the heading ``h``, in degrees, as the player steers
       it, and stands without one. Called in every frame.
   * - ``play(name, seconds)``
     - Plays one of the model's animations once, standing, and then
       goes on with what it did. One that plays already goes on. Fails if
       the model has no such animation.
   * - ``halt()``
     - Stands where it is.
   * - ``arrived()``
     - Succeeds if it stands and has nowhere to go.

.. list-table::
   :header-rows: 1

   * - Field
     - Default
     - What it is
   * - ``ground``
     - null
     - A ``Terrain``, or any object with a method ``height_at(x, z)``.
   * - ``obstacles``
     - null
     - The ``Obstacles`` it goes around.
   * - ``walk_speed``, ``run_speed``
     - 1.5, 5
     - In units per second.
   * - ``turn_speed``
     - 240
     - In degrees per second.
   * - ``facing``
     - 0
     - Degrees to turn a model whose front is not along the z axis.
       ``heading()`` returns the way its front looks, which is also
       what ``follow()`` of a ``Camera`` goes by.
   * - ``radius``
     - 0.4
     - How close it comes to an obstacle.
   * - ``accel``, ``decel``
     - null
     - How much speed it gains and loses in a second, in units per
       second. If null, it is at its full speed at once.
   * - ``max_slope``
     - null
     - The steepest ground that it goes up or down, in degrees.
   * - ``strides``
     - null
     - A table of the speeds, in units per second, that the animations
       for ``"walk"`` and ``"run"`` are made for.
   * - ``contact``
     - 0
     - The part of a stride, from 0 to 1, at which a foot comes down.
       The other one follows half a stride later.
   * - ``moves``
     - a table
     - The animations for ``"idle"``, ``"walk"`` and ``"run"``. The
       default for each is the one with the shortest name that holds
       the word, in upper or lower case. A character without one for
       ``"idle"`` stands still in the pose that it stops in.
   * - ``model``
     - set by ``render()``
     - The record of ``DrawModel()``, for its other fields.

::

   guard := Actor("guard", "guard.glb")
   guard.ground := land
   guard.obstacles := trees
   guard.render()
   guard.patrol([[10, 10], [40, 10], [40, 35]])
   ...
   guard.step(dt)
   if guard.is_colliding(player) then guard.play("Wave")

Five robots share one model in the next program. The loop calls
``step()`` for each, and all but the wave follows from the task that
each was given.

.. literalinclude:: utr34/robots.icn
   :language: unicon

.. figure:: utr34/robots.png
   :alt: Five robots and three crates, one robot waving

   The robot in front waves at the two that pass.

The hero of a game goes where the player steers it. ``drive()`` takes
the heading from ``way()`` of the keys, which turns up, down, left and
right into headings as the camera sees them:

::

   method update(dt)
      hero.drive(keys.way(camera) | &null,
                 if keys.down("shift") then hero.run_speed else &null)
      hero.step(dt)
      camera.follow(hero, dt, 1.5)
   end

``way()`` fails while no key is down, and the hero then stands.

An animation of a walk is made for one speed, and at any other the feet
slide over the ground. With ``strides``, the walk and the run play at
the pace that keeps the feet in place, and between their two speeds the
character is shown between a walk and a run. ``footfall()`` is called
each time a foot comes down; a class made from ``Actor`` replaces it to
play the sound of a step or raise dust:

::

   hero.strides := table("walk", 1.4, "run", 4.5)
   hero.accel := 8
   hero.decel := 12
   hero.max_slope := 40

A goal inside an obstacle is moved to its edge, and one that the
character gets no nearer to for two seconds is given up. There is no
search for a way through a maze: ``patrol()`` with a list of points
leads around larger things.

The animations play by the time that ``step(dt)`` is given, so a
character stands still while the game is paused.

A class made from ``Actor`` can replace ``decide(dt)``, which chooses
where to go next for the task the character has. ``turn_to(x, z, dt)``
turns the character towards a point, as one that stands and looks at
the player does, and returns the degrees that are left:

::

   class Guard : Actor(player)
      method decide(dt)
         if player.loc.distance_to(loc) < 4 then {
            goalx := goalz := &null           # stand
            turn_to(player.loc.x, player.loc.z, dt)
            }
         else self.Actor.decide(dt)
      end
   initially(name, file, p)
      self.Actor.initially(name, file)
      player := p
   end

``goalx`` and ``goalz`` are where the character goes, and ``goalspeed``
how fast. ``speed`` is its speed now, ``playing`` the animation that
``play()`` shows, or the null value, and ``playtime`` the seconds of it
that are left.

``angle_between(a, b)`` returns the turn from heading ``a`` to ``b``,
from -180 to 180 degrees, whichever way is shorter.

.. _sec-story:

9. Stories
==========

``Story(w)`` holds the scripts of a game and the words that they put on
the screen. It needs no land and no ``graphics3d``, so a game in space or
a 2D game uses it alone. ``World`` (:ref:`section 10 <sec-world>`) is a
``Story`` with a scene.

::

   story := Story()
   story.keys := keys           # of the game loop
   story.script(create briefing(story))
   ...
   story.step(dt)               # in update(dt)

A class made from ``Story`` holds the scripts of a game as methods, which
call the methods of this section without a prefix:

::

   class Voyage : Story(fleet)
      method mission()
         say("Control", "Three ships ahead.")
         until fleet.count() = 0 do pause()
         say("Control", "Well done.")
      end
   initially(w)
      self.Story.initially(w)
      script(create mission())
   end

.. _sec-scripts:

9.1 Scripts
-----------

A script is a co-expression that plays along with everything else. It
is written from top to bottom, as a story is told, and lets time go by
where it calls one of the methods that wait. Any number of scripts can
play at once.

.. list-table::
   :header-rows: 1

   * - Method
     - What it does
   * - ``script(c)``
     - Plays the co-expression ``c`` from the next step on, and returns
       it. The script ends when its expression fails or has a result.
   * - ``step(dt)``
     - Lets ``dt`` seconds go by: each script goes on, in the order
       they were started, until it waits again.
   * - ``pause(secs)``
     - In a script: waits for ``secs`` seconds, or for one step if
       ``secs`` is omitted.
   * - ``cancel(c)``
     - Ends the script ``c`` and takes what it says from the screen.
       Without ``c`` it ends all scripts but the one that calls.
   * - ``playing(c)``
     - Succeeds, and returns ``c``, while the script has not ended and
       was not cancelled.

The field ``time`` is the sum of the seconds that ``step()`` was given.
Scripts go on only in ``step()``, so they stand still, with their words
on the screen, while the game is paused. A menu that is shown during the
pause is a second ``Story``, which the game steps itself.

``pause()``, ``wait_for()`` and ``ask()`` can only be called in a script.
Anywhere else they are run-time error 205. A run-time error in a script
ends the program like any other, with the traceback of the script.

.. _sec-waiting:

9.2 What Scripts Wait For
-------------------------

With ``pause()`` in a loop a script waits for anything that can be
tested:

::

   until fleet.count() = 0 do pause()

What happens in an instant, such as a click, a hit or a door that opens,
is told to the scripts:

.. list-table::
   :header-rows: 1

   * - Method
     - What it does
   * - ``notify(what, value)``
     - From any part of the program: tells the scripts that ``what``
       happened. ``what`` is any value, such as a string or an object of
       the game. ``value`` goes along with it.
   * - ``wait_for(what, secs)``
     - In a script: waits until ``what`` is told, and returns its
       value. What was told since the step before is returned at once.
       With ``secs``, it fails if that takes longer.

::

   # the game, when the player clicks on a character
   story.notify("talk", character)

   # a script
   until wait_for("talk") === guard
   say("Guard", "The mill is past the gate.")

Every script that waits for something hears of it in the step after it
was told, whichever part of the program told it and in whatever order
the scripts play. What is told twice before a step is heard once, with
the last value. A script that waits for one thing after the other
hears both when they are told together:

::

   wait_for("door")
   wait_for("key")

A script is given each thing once. In a loop, as in the example above,
``wait_for()`` therefore waits for the next time that the thing is
told.

.. _sec-words:

9.3 Words on the Screen
-----------------------

.. list-table::
   :header-rows: 1

   * - Method
     - What it does
   * - ``say(who, text, secs)``
     - Shows what ``who`` says at the bottom of the window, for ``secs``
       seconds or as long as the text takes to read. ``who`` can be
       omitted.
   * - ``ask(who, text, answer1, ...)``
     - Shows a question and up to nine answers, waits for one of the
       keys ``1``, ``2`` and so on, and returns its number. Without
       answers it waits for the key in ``skip`` and returns 0.
   * - ``note(text, secs)``
     - Shows a line at the top of the window and returns at once. The
       line stays for ``secs`` seconds, or until the next one.
       ``note()`` takes it away.

``say()`` in a script returns when the line has been read. The key in
the field ``skip``, ``"enter"`` by default, ends it early. Called from
any other part of the program, ``say()`` returns at once with a script
that says the line, so lines that the game says one after the other are
shown in that order:

::

   every story.say("Control", "Hold on." | "Help is on the way.")

Scripts that speak at the same time take turns in the order they asked.
``ask()`` and the key in ``skip`` need the state of the keys: the field
``keys`` is set to that of the game loop. A note is for what does not
stop the game, such as the name of a place or what the player is to do
next.

In a 3D window the words are drawn in its overlay, and stay in their
place when the window changes its size. In a 2D window they are drawn
over what is there, white in a black box, and the background of the
window is drawn where they are taken away. A program that draws its 2D
window again in every frame calls ``redraw()`` after that. A game with
a look of its own makes a class from ``Story`` and replaces the first
two of these methods. Scripts, turns and keys work as before.

.. list-table::
   :header-rows: 1

   * - Method
     - What it does
   * - ``show_text(text, who, answers)``
     - Shows the text of ``say()`` or ``ask()``, with the list of
       answers if there is one, or takes it away if ``text`` is null.
   * - ``show_note(text)``
     - Shows the line of ``note()``, or takes it away if ``text`` is
       null.
   * - ``redraw()``
     - Makes the words again that are shown now. A program that erases
       the window with ``EraseArea()``, or draws over the words in a 2D
       window, calls it.

.. _sec-briefing:

9.4 A Story without a Land
--------------------------

The next program has no land. One script tells the pilot what comes,
asks a question, and sends three waves of rocks from a pool
(:ref:`section 3.1 <sec-pool>`). It waits for each wave to pass with
``pause()`` in a loop.

.. literalinclude:: utr34/briefing.icn
   :language: unicon

.. figure:: utr34/briefing.png
   :alt: A ship, rocks ahead of it, a line at the top and one at the bottom

   The first wave: a note at the top, and a line that is said.

.. _sec-world:

10. Scenes
==========

``World(w)`` puts the parts described so far together into a scene:
land with hills, paths and water, light and air, things that stand
on the ground, and characters that walk around them. The scene can be
read from a file. A ``World`` is a ``Story``, so scripts play in it and
all of :ref:`section 9 <sec-story>` holds for it. ``w`` becomes the
``&window``. A scene belongs to the ``&window``: a program with more
windows leaves ``&window`` the one of its ``World`` while the scene is
built and played. The scene is drawn with colors of its own, and the
foreground that the program sets with ``Fg()`` stays as it is.

::

   world := World()
   world.include("camp.yaml") | stop(world.problem)
   ...
   world.step(dt)               # in update(dt)

.. _sec-scenefile:

10.1 Scene Files
----------------

A scene file is a YAML file. Each word at its top level adds one kind of
thing:

.. code-block:: yaml

   include: shapes.yaml
   sky: {top: "#3f78b8", horizon: "#d4e4ee", bottom: "#8a8f80"}
   sun: {from: [0.6, 0.7, -0.4], ambient: "#8c98ac"}
   land: {size: 100, high: 14, hills: 22}
   spots:
     camp: {at: [0, 0], r: 6, label: The Camp}
     lake: {at: [30, 12], r: 4}
   paths:
     - {color: "#a08a62", width: 2, spots: [camp, lake]}
   shapes:
     tree:
       - color: "#5b4030"
       - cone: {at: [0, 0, 0], height: 1.6, bottom: 0.22, top: 0.16, sides: 6}
       - color: "#1f4a24..#4c7a31"    # another green for each tree
       - cone: {at: [0, 1.2, 0], height: 2.4, bottom: 1.3}
   place:
     - {shape: hut, at: [2, 3], turn: 40}
   scatter:
     - {shape: tree, n: 160, small: 0.7, large: 1.3, clear: 4}
   actors:
     guard: {file: robot.x, at: [4, 5], says: Halt!, patrol: [camp, lake]}

A color that begins with ``#`` is written in quotes, because YAML takes
what follows a blank and a ``#`` as a comment. Numbers that belong
together, such as the x and z of a place, are in brackets.

A word that a scene has once, such as ``land``, is followed by its
values. ``spots``, ``shapes`` and ``actors`` have the name of each spot,
shape and actor before its values. The others are lists, with a ``-``
before each entry.

.. list-table::
   :header-rows: 1

   * - Word and values
     - What it adds
   * - ``include``
     - What another scene file, or each file in a list, says. Its name is
       relative to the directory of the file that includes it, or to the
       current one, or has all of its path.
   * - ``seed``
     - Another land, and other places for what is scattered, for each
       whole number. It is 0 by default.
   * - ``sky: {top, horizon, bottom}``
     - The colors of the sky. The name of a picture for ``top``, with
       nothing else, puts that around the scene.
   * - ``sun: {from: [x, y, z], color, ambient}``
     - A light that shines from the direction x, y, z.
   * - ``fog: {color, near, far}``
     - Fog on all of the scene.
   * - ``shadows: {amount, size}``
     - Shadows, as ``Shadows()`` draws them.
   * - ``effects: - {kind, amount, color}``
     - Effects on the whole picture, as of ``Effect()``.
   * - ``land: {size, high, hills, low, top, steep}``
     - A square land around 0, 0, ``size`` units long, with hills up to
       ``high`` units high and about ``hills`` units apart. The other
       values are its colors in the valleys, on the hills and where it
       is steep.
   * - ``water: {y, color}``
     - Water that is ``y`` high, all over the land. A scene has one
       water.
   * - ``spots: name: {at: [x, z], r}``
     - A place with a name. The land is level within ``r`` units of it,
       and nothing is scattered there.
   * - ``paths: - {color, width, spots: [name1, name2, ...]}``
     - A path from one spot to the next, 2 units wide by default.
   * - ``shapes: name:``
     - A shape: the list of its parts, or the file of a model
       (:ref:`section 10.2 <sec-shapes>`).
   * - ``lights: - {at: [x, z], up, color, reach}``
     - A lamp ``up`` units above the ground, 2.5 by default, which is
       half as bright ``reach`` units away, 8 by default. A scene has up
       to seven.
   * - ``place: - {shape, at: [x, z], turn, scale, name, tag, up}``
     - A copy of a shape on the ground at x, z, turned by ``turn``
       degrees, ``scale`` times as large, and ``up`` units above the
       ground. ``name`` is a name for this copy.
   * - ``scatter: - {shape, n, small, large, clear, around, reach}``
     - ``n`` copies of a shape at random places, each ``small`` to
       ``large`` times as large. They keep off spots, paths, water, each
       other and all else that stands there, and ``clear`` units from
       the edge of the land. With ``around``, the name of a spot or a
       thing, they are within ``reach`` units of it, 10 by default.
   * - ``actors: name: {file, at: [x, z], turn, scale, tag}``
     - A character (:ref:`section 8 <sec-actor>`) that stands on the
       land and goes around what is on it.
   * - ``particles: - {kind, at: [x, z], up}``
     - Smoke, a flame or the like, as ``DrawParticles()`` draws it.

The first value of a word can stand alone, as in ``seed: 7``,
``land: 100`` or ``sky: evening.jpg``. The names of pictures and models
are relative to the directory of the scene file, or to the current one.

The words of a file can be in any order. The land is made with all spots
and paths of the file, and what is scattered keeps off everything that
the file places.

Each of these is also a method of ``World``: ``seed()``, ``sky()``,
``sun()``, ``fog()``, ``shadows()``, ``effect()``, ``land()``,
``water()``, ``spot()``, ``path()``, ``shape()``, ``light()``,
``place()``, ``scatter()``, ``actor()`` and ``particles()``. A program
can add to a scene that it has read, or build one without a file. The
parameters are the values in the order of the table, after the name if
there is one, and with x, y and z on their own:

::

   spot("camp", 0, 0, 6)
   path("#a08a62", 2, "camp", "lake")
   place("hut", 2, 3, 40)

``include()`` fails if a file cannot be read or something in it makes no
sense. The field ``problem`` then says where and why, with the line if
the file is not YAML, and with the word and the name or the number of
the entry otherwise:

::

   camp.yaml:12: Expected terminating } for YAML flow mapping
   camp.yaml:14: a color is written in quotes, as "#3f78b8"
   camp.yaml: place 2: no shape "tre"
   camp.yaml: scatter 1: has no "clera"
   camp.yaml: actors: guard: no file "robott.x"

A value that is given twice, a name with nothing after it, and a second
``land`` in a file that is included are such mistakes as well. So are a
land or hills of no size and a light of no reach. What comes before the
mistake may have been carried out. A method that cannot do what it is
told also fails and sets ``problem``. The land is made when the first
thing is put on it. After that ``seed()``, ``land()``, ``path()``, and
``spot()`` with a radius fail when a program calls them. A model file
that exists but holds no model ends the program in ``actor``, as in
``Actor``.

A scene looks the same every time it is read. It has random numbers of
its own, which depend only on ``seed`` and not on ``&random``.

.. _sec-shapes:

10.2 Shapes and Models
----------------------

A shape is made once and copied by ``place`` and ``scatter``. One kind
is a list of parts, each of which is a call of the ``MeshBuilder`` that
``shape()`` returns (:ref:`section 6 <sec-mesh>`):

.. list-table::
   :header-rows: 1

   * - Part
     - What it adds
   * - ``color: c``
     - The color of what follows it. A color written as ``c1..c2`` is a
       different one between the two for each copy, so that no two trees
       of a wood are alike.
   * - ``box: {at: [x, y, z], size: [dx, dy, dz]}``
     - A box with its middle at x, y, z. One number for ``size`` makes a
       cube.
   * - ``cone: {at: [x, y, z], height, bottom, top, sides}``
     - A cone that stands on x, y, z, with the radius ``bottom`` below
       and ``top`` above, 0 by default.
   * - ``ball: {at: [x, y, z], r, sides}``
     - A ball with its middle at x, y, z. Three numbers for ``r`` are its
       radius along x, y and z.
   * - ``roof: {at: [x, y, z], size: [dx, dy, dz]}``
     - A roof of two slopes that stands on x, y, z.

The other kind is a model file of any format that ``DrawModel()``
reads:

.. code-block:: yaml

   shapes:
     barrel: {file: barrel.gltf, solid: 0.4}
   place:
     - {shape: barrel, at: [3, 4]}
   scatter:
     - {shape: barrel, n: 12, around: camp, reach: 9}

``solid`` is the radius of the obstacle that a copy is for the
characters, at a scale of 1. Without it, a built shape is in the way as
far as it reaches below a height of 1, so that one walks under a roof
or the crown of a tree, and a model is not in the way. ``solid=0`` makes
a built shape free to walk through, whose parts are then given as
``parts``:

.. code-block:: yaml

   shapes:
     grass:
       solid: 0
       parts:
         - color: "#4c7a31"
         - cone: {at: [0, 0, 0], height: 0.4, bottom: 0.1, sides: 3}

All copies of built shapes that have no name become one mesh, so a wood
of thousands of trees is drawn as one entry of the display list. A model
is drawn once into a section, and each copy shows that section.

.. _sec-things:

10.3 The Things in a Scene
--------------------------

A copy with a name or a tag is a ``MovingObject3D``, and characters are
``Actor`` objects. These things can be found again:

.. list-table::
   :header-rows: 1

   * - Method
     - What it does
   * - ``named(name)``
     - Returns the thing with the name.
   * - ``tagged(tag)``
     - Generates the things with the tag.
   * - ``near(x, z, r, tag)``
     - Generates the things within ``r`` units of the point, 1 if
       omitted, or only those with the tag.
   * - ``at(where)``
     - Returns a list of the x and z of a place: the name of a spot or
       a thing, a ``Spot``, a thing, or a list of x and z.
   * - ``inside(o, where, r)``
     - Returns the thing ``o`` if it is within ``r`` units of a place,
       given as for ``at()``. ``r`` is the radius of a spot by default,
       and 1 for other places.
   * - ``about(x)``
     - Returns the table of what is known about a thing or a spot,
       given itself or by its name.
   * - ``add(name, o, tag)``
     - Takes an object of the program into the scene and returns it.
   * - ``discard(o)``
     - Takes a thing, given itself or by its name, out of the scene. Its
       drawing stays with the window, hidden, so things that come and go
       all the time, such as shots, belong in an ``ObjectPool``.
   * - ``ground()``
     - Returns the land, a ``Terrain``.
   * - ``draw_still()``
     - Draws the copies without a name that were added since the last
       time. ``include()`` and ``step()`` call it.
   * - ``step(dt)``
     - Moves all things on by ``dt`` seconds, and then goes on with the
       scripts.
   * - ``walk(who, where, fast)``
     - In a script: sends a character, given itself or by its name, to
       a place, given as for ``at()``, at the speed ``fast`` or at its
       walk, and waits until it stands. Fails if it did not get there,
       or if the character is taken out of the scene on its way. As
       with ``go_to()``, what the character did before, such as to
       wander or to patrol, is over.

The fields ``things``, ``spots`` and ``shapes`` are tables by name. A
spot is a record ``Spot(name, x, z, r)``.

In a file, a value of a spot, an actor or an entry of ``place`` that is
not in the table above is a property. ``about()`` returns the
properties, and a program adds what it wants to keep with a thing:

.. code-block:: yaml

   spots:
     mill: {at: [30, 34], r: 6, label: The Old Mill}
   place:
     - {shape: chest, at: [4, 2], holds: [gold, a key]}
   actors:
     guard: {file: robot.x, at: [0, 20], says: Halt!}

::

   say(guard.label, about(guard)["says"])
   note(about("mill")["label"])
   about(chest)["opened"] := time

A copy with properties and no name is a thing whose name is that of its
shape and a number, as in ``chest 1``.

Three properties tell an actor what to do, as the methods of ``Actor``
do: ``wander: r`` within ``r`` units of where it stands,
``patrol: [spot1, spot2, ...]`` from place to place, each the name of a
spot or a thing or an x and z in brackets, and ``follow: name`` behind
another thing. They take effect when all of the file is there.

``add()`` is for objects of the program's own classes. Once they are
drawn with ``render()``, the scene moves and finds them like all others:

::

   guard := Guard("guard", "guard.glb", player)    # a class made from Actor
   guard.ground := ground()
   guard.obstacles := obstacles
   guard.render()
   add("guard", guard, "people")

Whatever stands on the ground is an obstacle for the characters, as high
as its shape, and the field ``obstacles`` holds them for the camera. A
model is taken to be higher than any camera. That of
a thing with a name moves along with it, so a gate that slides aside
opens the way. A thing that is hidden with ``hide()`` is not in the way
from the next step on, until ``show()`` brings it back.

The field ``cells`` is the number of squares along each side of the
land, 160 by default. A program can change it before the land is made.

.. _sec-ownwords:

10.4 Words of a Program
-----------------------

A word that ``World`` does not have is passed to
``other_word(word, value)``, with the value as Unicon's YAML library
gives it: a string, a number, a list or a table. For a list the method
is called with each entry. A class made from ``World`` replaces this
method to give scene files words of its own. A word that it does not
know goes on to the method of ``World``, which fails with ``no word of a
scene``.

::

   class Valley : World(music)
      method other_word(word, value)
         case word of {
            "chests": return chest(value["wood"], value["at"], value["holds"])
            "music":  return music := value
            }
         return self.World.other_word(word, value)
      end
      ...
   end

.. code-block:: yaml

   music: evening.ogg
   chests:
     - {wood: oak, at: [4, 2], holds: gold}

These words are carried out after ``place`` and ``actors``, when the
land and the shapes of the file are there. If the method fails, so does
``include()``, with what the method put into ``problem``.

.. _sec-air:

10.5 Light and Air that Change
------------------------------

``sky()``, ``sun()``, ``fog()``, ``shadows()``, ``effect()`` and
``water()`` change what there is when they are called again, at any
time. ``fog()`` without values takes the fog away, and ``effect()`` all
of the effects. ``sun()`` and
``water()`` keep a color that is not given again, so ``water(y)`` lets
the water rise and ``sun(x, y, z)`` moves the sun. A script that calls
them with values between two states lets evening fall or a storm come
up:

::

   method evening()
      local u
      every u := 0.0 to 1.0 by 0.01 do {
         sun(0.5, 0.8 - 0.6 * u, -0.6, mixcolor("#fff0d0", "#ff9860", u))
         fog(mixcolor("#dce8f0", "#b08878", u), 90, 220 - 60 * u)
         pause(0.5)
         }
   end

``light()`` returns the number of the lamp, from 1 to 7, in the order of
the calls or of the entries in a file. It is the number of a light of the
window, so ``WAttrib("light1=off")`` puts the first lamp out and
``"light1=on"`` lights it again.

.. _sec-next:

10.6 From Scene to Scene
------------------------

``clear()`` empties the window and forgets the scene: the land, the
shapes, the spots, the things, the lamps, the fog and the sky. Scripts,
the time, the keys and the words on the screen stay. A program whose
camera has the land and the obstacles of the scene in its fields
``ground`` and ``obstacles`` sets them again, to ``ground()`` and
``obstacles`` of the new one. One script can therefore lead through all
scenes of a game:

::

   method game()
      local f
      every f := "meadow.yaml" | "mill.yaml" do {
         cancel()                    # the scripts of the scene before
         clear()
         include(f) | stop(problem)
         you := named("you")
         note(about("start")["label"], 4)
         until inside(you, "way out") do pause()
         }
      say(, "The end.")
   end

Another ``World()`` after ``EraseArea()`` begins a new scene as well. It
has no scripts, and the lamps that were lit before stay on.

A script cannot be saved to a file. A game that saves keeps what has
happened in variables of its own, writes those, and starts the script of
the chapter that they name when it is loaded.

.. _sec-watch:

10.7 A Valley
-------------

The next example has a valley with a village and a mill. The scene
file:

.. literalinclude:: utr34/watch.yaml
   :language: yaml

It includes the shapes:

.. literalinclude:: utr34/shapes.yaml
   :language: yaml

The program has three scripts. One tells the story of the guard at the
gate, one shows the name of each place that the player comes to, and one
lets evening fall and lights the lamps.

.. literalinclude:: utr34/watch.icn
   :language: unicon

.. figure:: utr34/watch.png
   :alt: Robots among houses and trees, and a question with two answers

   The guard asks, and the story waits for a key.

.. _sec-menu:

11. Menus
=========

``Menu(w)``, in the package ``gui3d``, is a menu in the overlay of the 3D
window ``w``, or of ``&window``. The scene goes on behind it and shows
through it, blurred. The program adds the rows once, in the order in
which they show, and asks the menu about each event:

::

   menu := Menu(w)
   menu.heading("Show")
   menu.toggle("Clouds", "c", 1)
   menu.choice("Detail", "d", ["low", "medium", "high"], "medium")
   menu.action("Quit", "q")
   ...
   case menu.event(e) of {
      "Clouds": clouds(menu.value("Clouds"))
      "Detail": detail(menu.value("Detail"))
      "Quit":   exit()
      }

.. list-table::
   :header-rows: 1

   * - Method
     - What it does
   * - ``heading(title)``
     - Adds a title over the rows that follow
   * - ``note(title, text)``
     - Adds small text, in as many lines as it needs. Without ``text``
       it is the title.
   * - ``toggle(title, key, value)``
     - Adds something that is on or off. It is on when ``value`` is not
       null.
   * - ``choice(title, key, values, value)``
     - Adds a choice from the list ``values``. It starts with
       ``value``, or with the first of them. Without a list, the program
       sets each value.
   * - ``action(title, key)``
     - Adds something to do. Choosing it hides the menu.
   * - ``disable(title, why)``
     - Shows a row dimmed, with the reason ``why`` in place of its value
       and key. It cannot be chosen until ``enable(title)``.
   * - ``clear()``
     - Takes all the rows away, so that others can be added
   * - ``value(title)``
     - Returns 1 or null for a toggle, the value of a choice, or the text
       of a note
   * - ``set(title, v)``
     - Gives a row another value. It fails when there is no such row or
       ``v`` is not in the list that the choice has.
   * - ``show()``, ``show(x, y)``
     - Opens the menu at a side of the window, or at a point of it, such
       as ``show(&x, &y)`` for the menu of a right click. A menu always
       opens inside the window.
   * - ``hide()``
     - Closes it
   * - ``fits()``
     - Succeeds if the open menu shows all of its rows, and fails if it
       scrolls
   * - ``event(e)``
     - Gives it an event of the window. Returns the title of the row that
       the event chose, or an empty string when the event did something
       else to the menu. Fails when the event is not for the menu.
   * - ``update()``
     - Called once a frame, slides the menu in and out, marks the row
       under the mouse, follows the size of the window and hides the menu
       after ``away`` seconds
   * - ``draw()``
     - Puts the menu on the display list again after ``EraseArea()``

A row is known by its title, so no two rows of a menu have the same one.
The key of a row does the same as choosing it, also while the menu is
closed. It is optional, and named as in ``Keys`` (:ref:`section 2.1
<sec-keys>`): ``"c"``, ``"f11"``, ``"home"``. With the field ``numbered``,
the keys 1 to 9 choose the rows as well, but only while the menu is open.

In an open menu, the up and down arrows go from row to row, the left and
right arrows step through a choice, Enter and the space bar choose the
row, and Escape closes the menu. With the mouse, a click chooses a row,
and on the left half of a choice it steps back. The wheel steps through
the choice under it. When there are more rows than the window has room
for, the wheel or a drag scrolls them. A click outside closes the menu,
and ``event()`` fails for it, so that the scene gets the click.

Some choices have no fixed list, such as a speed that stops at both ends.
The program adds such a choice without ``values`` and gives it each new
value. The field ``way`` is -1 when the last event stepped a choice back,
and otherwise 1:

::

   menu.choice("Speed", "s")
   menu.set("Speed", speed)
   ...
   if menu.event(e) == "Speed" then {
      speed +:= menu.way
      speed >:= 10
      speed <:= 1
      menu.set("Speed", speed)
      }

These fields say how a menu looks and behaves. A program sets them before
it opens the menu:

.. list-table::
   :header-rows: 1

   * - Field
     - Default
     - What it is
   * - ``font``, ``size``
     - ``"sans"``, 13
     - The family and the size of the text. The rows are as high, and the
       menu as wide, as the text needs.
   * - ``side``
     - null
     - Where ``show()`` opens it: ``"left"``, ``"right"`` or
       ``"center"``. Null is the left side, or the right one with
       ``direction`` ``"rtl"``.
   * - ``direction``
     - null
     - ``"rtl"`` lays the menu out from right to left
       (:ref:`section 11.1 <sec-menu-rtl>`). Null, as ``"ltr"``, lays it
       out from left to right.
   * - ``above``, ``below``
     - 0
     - The pixels that ``show()`` leaves free at the top and at the bottom
       of the window, for a title line or a bar of keys
   * - ``apart``
     - null
     - The pixels from one row to the next. The rows move closer when the
       window is low, but no closer than the text needs, as with null.
   * - ``away``
     - null
     - The seconds after which a menu that nobody uses hides. Null leaves
       it open.
   * - ``glass``
     - 1
     - The scene behind it is blurred. Null gives a plain dark pane, which
       costs less to draw.
   * - ``numbered``
     - null
     - The first nine rows that can be chosen have the numbers 1 to 9, and
       those keys choose them
   * - ``on``, ``off``
     - ``"on"``, ``"off"``
     - The words for the state of a toggle
   * - ``fg``, ``accent``, ``dim``
     - white and two blues
     - The colors of the rows, of the headings, and of notes and keys
   * - ``layer``
     - 10
     - The layer of the overlay that it is in

One menu can serve many things. The program fills it for the thing that
was clicked and opens it there:

::

   menu.clear()
   menu.numbered := 1
   menu.heading("Kettle")
   menu.action("Fill it")
   menu.action("Drink")
   if water = 0 then menu.disable("Drink", "it is empty")
   menu.show(&x, &y)

The program below has one menu at the side of the window and another that
the right mouse button opens where it is pressed.

.. literalinclude:: utr34/menus.icn
   :language: unicon

.. figure:: utr34/menus.png
   :alt: A ring and a cube on a green field, with a see-through menu over
         the ring and a small one over the cube

   Both menus open.

.. _sec-menu-rtl:

11.1 Menus from Right to Left
-----------------------------

A menu in a language that is written from right to left, such as Arabic,
Hebrew or Persian, has the field ``direction`` set to ``"rtl"``:

::

   menu := Menu(w)
   menu.direction := "rtl"

The layout is then the mirror image of the other one:

- Headings, titles and the lines of notes start at the right. The values
  stand to the left of the titles, and the keys at the left edge.
- ``show()`` opens the menu at the right side of the window, unless
  ``side`` names another. ``show(x, y)`` opens it to the left of the
  point, where there is room.
- The left arrow key steps a choice on, and the right arrow key steps it
  back. A click on the right half of a choice steps it back.
- The bar of a menu that scrolls is at the left edge.

A text with Hebrew or Arabic letters runs from right to left also when it
begins with a Latin word or a digit, and the Latin words and numbers in it
keep their order. A text in Latin letters only, such as the name of a key,
is written from left to right at its place in the row.

The field takes effect at the next ``show()``, so a program can change its
language while it runs. The layout is the same in every build. For the
letters to join and run from right to left, Unicon has to be built with
HarfBuzz, and ``&features`` then generates ``"shaped 3D text"``.

The program below opens the same menu in both directions. The words of the
second one are a translation of the first.

.. literalinclude:: utr34/directions.icn
   :language: unicon

.. figure:: utr34/directions.png
   :alt: Two menus with the same rows. The one at the left is in English,
         the one at the right is in Arabic and is its mirror image.

   The same menu from left to right and from right to left.

.. _sec-diffs:

12. Differences in Existing Classes
===================================

- ``BasicObject3D.heading()`` returns the degrees that the object is
  turned around the y axis.
- ``Vector3.div(s)`` divides the vector by ``s``.
- ``Vector3.GTOE(v)`` compares all three components.
- ``Vector4(x, y, z, w)`` sets its fields.
- ``deepcopy()`` copies records and objects as well as lists and
  tables.
- ``matrixRotate()`` returns a rotation around any of the three axes.
- ``Matrix4x4`` holds its numbers in a list.
- ``Terrain.render()`` draws the land as one entry of the display list.
- The up direction of a ``Camera`` is the y axis, or the way ahead when it
  looks straight down.
- A ``.x`` file is read with the names of its templates in upper or lower
  case and with texture coordinates that start at the top of the picture.
- The picture of a material can be beside the model or in the
  current directory. ``Material.apply()`` sets the ambient color to the
  diffuse one, and turns textures off for a material that has none.

.. _sec-example:

13. A Small Game
================

The game below rolls a ball over hills and picks up golden ones. It
uses a ``GameLoop``, a ``Terrain`` shaped by ``noise()``, a wood in one
``MeshBuilder``, ``Obstacles``, an ``ObjectPool`` and a ``Camera``.

.. literalinclude:: utr34/hills.icn
   :language: unicon

.. figure:: utr34/hills.png
   :alt: A red ball and golden ones on green hills with trees

   The first frame of the game.

14. Tests
=========

Seven programs of the OpenGL test suite cover the packages. The first
needs no window: it checks vectors, noise, the state of the keys, the
height and the normals of the land under a location and a scaling,
obstacles, the geometry of the camera, the orientation of every
triangle of a mesh, and the motion of objects and characters. The
second runs a game loop with events, and checks land, meshes, moving
objects, a pool and an animated character by the pixels where the
camera says they are. The third plays scripts: their order and their
time, what they wait for and are told, who speaks when, questions,
notes, and a look of its own. The fourth reads scenes from files, right
and wrong ones, with models, lamps and words of the program, changes
the light and the air, and goes from one scene to the next in a script.
The fifth uses menus with keys, clicks and the wheel, and checks where
they open, what they return and when they hide. The sixth steers an
actor around boxes and up slopes, with strides and footfalls, and checks
where a camera stands among obstacles.
they open, what they return and when they hide.
The seventh plays the controls of a touch screen with the mouse and with
up to six fingers whose events it puts on the queue of the window: the
layout at two densities, mirrored and scaled, buttons that hold and
that tap, a finger that slides from one to another, the stick, taps,
swipes, a pinch, a key and a button that hold the same name, touches
that are taken away, a pause, and the outlines in a 2D window and in an
overlay.

References
==========

.. bibliography:: utr34.bib

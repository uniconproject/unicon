:title: Building Games with the 3D Graphics Package
:author: Jafar Al-Gharaibeh
:trnumber: 34
:date: December 2026
:copyright: 2026, Jafar Al-Gharaibeh
:organization: Unicon Project
:contact: http://unicon.org
:abstract: The package graphics3d provides classes for scenes of
   objects, models and cameras on top of the 3D functions of
   Unicon, and the package game provides what moves them. This
   report describes the parts of both that games and other moving
   scenes are made of: a game loop with the state of
   the keys, objects that move and pools of them, a camera that
   follows an object and relates points of the scene to pixels, a
   landscape with a shape and colors of its own that tells how high
   it is, meshes built from many shapes, obstacles, and characters
   that walk about by themselves.
:keywords: Unicon, 3D graphics, games, game loop, camera, terrain,
   animation, package graphics3d, package game, technical report.
:docclass: report

.. _sec-intro:

1. Introduction
===============

The 3D functions of Unicon draw shapes, models, light, shadows and
effects :cite:`AlGharaibeh:UTR30`. A game needs more than drawing:
time that passes at the same pace on every machine, keys that are
held down, things that move, a view that follows them, and ground to
stand on. Two packages provide these as classes:

- ``graphics3d`` has what a scene is made of: objects, models, meshes,
  a landscape and a camera.
- ``game`` has what makes a scene a game: a game loop, the state of the
  keys, pools, obstacles and characters. It uses ``graphics3d`` for the
  characters only. The rest of it serves 2D games as well.

Both are written in Unicon and use only public functions, and each of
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

The language and its built-in functions are unchanged. The package
``game`` is new. It and ``graphics3d`` have these new classes and
procedures:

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

.. list-table:: New methods of existing classes of graphics3d
   :header-rows: 1

   * - Method
     - What it does
     - Section
   * - ``Camera``: ``follow()``, ``orbit()``, ``zoom()``
     - Look at an object from behind it, from around it, from closer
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

:ref:`Section 9 <sec-diffs>` lists what is different in the classes and
procedures that ``graphics3d`` had.

Most sections end with a program and a picture of it, and
:ref:`section 10 <sec-example>` has a complete small game. The programs
are in ``doc/utr/utr34``. Started with the name of a file, each writes
its picture there.

**Conventions.** Distances are in the units of the scene and angles
in degrees. An object that is turned by 0 degrees around the y axis
faces along the z axis, and one turned by ``h`` degrees faces along
``sin(h)``, 0, ``cos(h)``. Times are in seconds.

.. _sec-loop:

2. The Game Loop
================

``GameLoop(w)`` draws the scene in the window ``w``, or in
``&window``, again and again. It makes ``w`` the ``&window``, draws with
``buffer=on``, and adds the releases of keys and the closing of the
window, ``k`` and ``c``, to the ``inputmask``. A program makes a class of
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
       of pixels it moved.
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

A key is named by its character, in lower case, or by one of the
names ``up``, ``down``, ``left``, ``right``, ``home``, ``end``,
``pageup``, ``pagedown``, ``insert``, ``delete``, ``f1`` to ``f12``,
``space``, ``enter``, ``escape``, ``tab``, ``backspace``, ``shift``,
``control`` and ``meta``. When the window loses the focus, all keys
come up.

A program without a ``GameLoop`` can create a ``Keys()`` itself. It
passes every event to ``event(e)`` and calls ``clear_pressed()`` at
the end of each frame. Its field ``released`` is the set of the keys that
came up since then, and ``clear()`` lets go of all keys. The window needs
the letter ``k`` in its
``inputmask`` attribute to report keys that come up; a ``GameLoop``
sets it.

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
       place and the velocity that it had when it was last in use.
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
   * - ``window``
     - null
     - The window; ``&window`` if null.

``orbit(h, v)`` adds to ``yaw`` and ``pitch``, which stays between -5
and 85, and ``zoom(f)`` multiplies the distance. The method ``drag()``
of a ``GameLoop`` is the place to call ``orbit()``. After ``follow()``,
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

``Obstacles(cell)`` holds circles on the ground: trees, rocks, walls.
They are kept by where they are, so a question about one place looks
only at what is near it. ``cell`` is the size of the squares they are
kept in, 8 if omitted; about twice the radius of most obstacles suits
it.

.. list-table::
   :header-rows: 1

   * - Method
     - What it does
   * - ``add(x, z, r, what)``
     - Adds an obstacle of radius ``r`` and returns it. ``what`` is any
       value, for the program to know it by.
   * - ``discard(o)``
     - Takes away what ``add()`` returned.
   * - ``near(x, z, r)``
     - Generates the obstacles that a circle of radius ``r`` touches,
       with the fields ``x``, ``z``, ``r`` and ``what``.
   * - ``slide(x, z, r)``
     - Returns where a circle that moves to the point ends up, as a
       list of x and z: there, or beside what is in the way. An object
       moved with it slides along obstacles.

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
   * - ``play(name, seconds)``
     - Plays one of the model's animations once, standing, and then
       goes on with what it did. Fails if the model has no such
       animation.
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
   * - ``moves``
     - a table
     - The animations for ``"idle"``, ``"walk"`` and ``"run"``. The
       default for each is the one with the shortest name that holds
       the word, in upper or lower case.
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

``angle_between(a, b)`` returns the turn from heading ``a`` to ``b``,
from -180 to 180 degrees, whichever way is shorter.

.. _sec-diffs:

9. Differences in Existing Classes
==================================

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

10. A Small Game
================

The game below rolls a ball over hills and picks up golden ones. It
uses a ``GameLoop``, a ``Terrain`` shaped by ``noise()``, a wood in one
``MeshBuilder``, ``Obstacles``, an ``ObjectPool`` and a ``Camera``.

.. literalinclude:: utr34/hills.icn
   :language: unicon

.. figure:: utr34/hills.png
   :alt: A red ball and golden ones on green hills with trees

   The first frame of the game.

11. Tests
=========

Two programs of the OpenGL test suite cover the packages. The first
needs no window: it checks vectors, noise, the state of the keys, the
height and the normals of the land under a location and a scaling,
obstacles, the geometry of the camera, the orientation of every
triangle of a mesh, and the motion of objects and characters. The
second runs a game loop with events, and checks land, meshes, moving
objects, a pool and an animated character by the pixels where the
camera says they are.

References
==========

.. bibliography:: utr34.bib

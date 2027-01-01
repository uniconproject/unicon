:title: Touch, Screens and Sensors in Unicon
:author: Jafar Al-Gharaibeh
:trnumber: 37
:date: December 2026
:copyright: 2026, Jafar Al-Gharaibeh
:organization: Unicon Project
:contact: http://unicon.org
:abstract: This report describes what Unicon programs can use of touch
   screens, dense screens and the sensors of a device. A window reports each
   finger, and gestures such as a tap or a pinch, as events. The keyword
   &touch is a record of what is known of the finger or the gesture that
   made the last event. The functions Touches() and KeyPressed() generate the
   fingers and the keys that are down at the time of the call. Window
   attributes tell how large an inch is and which part of a window is clear
   of notches and system bars. The function getsensor() reads how a device is
   held and moved, and its battery. The same program runs with a mouse on a
   desktop.
:keywords: Unicon, touch screen, multi-touch, gestures, pen, keyboard, dpi,
   safe area, sensors, technical report.
:docclass: report

.. _sec-intro:

1. Introduction
===============

The graphics facilities of Unicon were designed for a mouse, a keyboard
and a screen of about a hundred pixels to the inch, and for programs that
wait for the next event. Many laptops and tablets have a screen that
several fingers touch at once, several hundred pixels to the inch, and
sensors that tell how the device is held. Games and other programs that
draw continuously need to know what is held down now, and not only what
happened last.

The facilities of this report follow three rules:

- A program without them behaves as before. A touch screen is a mouse to
  it.
- A program that uses them runs on a desktop too, where the mouse is one
  finger and makes the same gestures.
- What a device does not tell is the null value, and never a made-up
  number.

UTR 34 describes the controls for games that the package ``game`` builds
from these facilities :cite:`UTR34`.

.. _sec-summary:

1.1 Summary of Language Changes
-------------------------------

.. list-table:: New keywords and functions
   :header-rows: 1

   * - Name
     - What it is
     - Section
   * - ``&touch``
     - A record of what is known of the finger or the gesture that made
       the last event: ``finger``, ``x``, ``y``, ``pressure``, ``size``,
       ``angle``, ``fingers``, ``dx``, ``dy``, ``scale``, ``turn``,
       ``speed`` and ``taps``. It fails after a key
     - :ref:`2.2 <sec-touch-record>`
   * - ``&tap``, ``&hold``, ``&swipe``, ``&pinch``
     - Integers, the events of the gestures
     - :ref:`2.3 <sec-gestures>`
   * - ``Touches(w)``
     - Generates the fingers that are down in ``w`` now, as records like
       ``&touch``
     - :ref:`2.4 <sec-state>`
   * - ``KeyPressed(w, k)``
     - Succeeds with ``k`` if the key ``k`` is held down now, and fails if
       it is not. Without ``k`` it generates the names of all keys that are
       held
     - :ref:`2.4 <sec-state>`
   * - ``getsensor(s)``
     - The last values of the sensor ``s``, ``"tilt"``,
       ``"acceleration"``, ``"rotation"`` or ``"battery"``, as a list of
       reals. Without ``s`` it generates the names of the sensors that
       the device has
     - :ref:`4 <sec-sensors>`

.. list-table:: New window attributes and letters
   :header-rows: 1

   * - Name
     - What it is
     - Section
   * - ``t`` in ``inputmask``
     - Every finger is reported, as a left mouse button of its own
     - :ref:`2.1 <sec-fingers>`
   * - ``g`` in ``inputmask``
     - Gestures are reported
     - :ref:`2.3 <sec-gestures>`
   * - ``dpi``
     - Read-only: the pixels of the window in an inch, an integer
     - :ref:`3.1 <sec-dpi>`
   * - ``safearea``
     - Read-only: the part of the window that is clear of notches,
       rounded corners and system bars, as ``WxH+X+Y``
     - :ref:`3.2 <sec-safearea>`

There is no new syntax. The record type of ``&touch`` is built in: a
program that declares a record or a procedure ``touch`` of its own is not
affected.

.. _sec-touch:

2. Fingers and Keys
===================

.. _sec-fingers:

2.1 Fingers
-----------

Without any change in a program the first finger on the screen is the
mouse: it presses, drags and releases the left button, and is finger 0 as
a mouse is. The other fingers are ignored.

A window whose ``inputmask`` attribute has the letter ``t`` reports every
finger as a pointer of its own: ``&lpress`` when it goes down, ``&ldrag``
when it moves and ``&lrelease`` when it lifts, with ``&x``, ``&y`` and
``&interval``. ``&touch.finger`` tells the fingers apart. A finger has the
lowest number from 1 that is free when it goes down, and keeps it until it
lifts. A mouse is finger 0, so that a program written for fingers also
works with a mouse. Up to 255 fingers are told apart. A program that draws
a line under each finger is:

::

   WAttrib(w, "inputmask=t")
   at := table()
   repeat case Event(w) of {
      &lpress: at[&touch.finger] := [&x, &y]
      &ldrag: {
         DrawLine ! ([w] ||| at[&touch.finger] ||| [&x, &y])
         at[&touch.finger] := [&x, &y]
         }
      &lrelease: delete(at, &touch.finger)
      }

A finger that rests without moving makes no events. A touch that the
system takes away, as when a notification is pulled down or the window
loses the input focus, is released at ``&x`` and ``&y`` of -1, where no
finger can be, so that no finger is left down. A window and its subwindows
should all have the ``t`` or all lack it.

.. _sec-touch-record:

2.2 What is Known of a Finger
-----------------------------

``&touch`` is a record of the finger, the mouse or the gesture that made
the last event. Its fields are read with a dot, and should not be assigned
to. A program should read them by name, since later versions may add
fields. ``&touch`` fails if the last event was a key or anything else that
no pointer makes.

.. list-table:: Fields of a finger
   :header-rows: 1

   * - Field
     - Value
   * - ``finger``
     - Its number: from 1, or 0 for a mouse
   * - ``x``, ``y``
     - Its place, as ``&x`` and ``&y``
   * - ``pressure``
     - A real from 0.0 to 1.0
   * - ``size``
     - The longest diameter of the contact in pixels of the window, a real
   * - ``angle``
     - Where the finger points, in degrees clockwise from up, a real

A field that the device does not report is null. A program gives a value
of its own for that case, and needs no other test:

::

   WAttrib(w, "linewidth=" || integer(\&touch.size | 10))

What a finger tells depends on the screen and the system. With SDL graphics
``size`` is reported on Windows, where the screen measures it, and
``pressure`` for a pen on every system that has it. The other fields are
null on the desktop systems.

``size`` is a measure of the contact and not of the finger: a light touch is
small, and a flat finger large. Screens are not exact, and a program should
compare a touch with others of the same screen, rather than with a fixed
number. A screen that reports less than two millimetres for a finger does
not measure it, and ``size`` is null then.

A pen counts as a finger. One that is held above the screen without touching
it is a mouse that moves, reported to a window that has an ``m`` in its
``inputmask``.

.. _sec-gestures:

2.3 Gestures
------------

A window whose ``inputmask`` has the letter ``g`` reports gestures, as
events of their own.

.. list-table:: Gestures
   :header-rows: 1

   * - Event
     - What it is
     - Fields of ``&touch``
   * - ``&tap``
     - A touch or a click of at most 0.3 seconds that moves less than
       2 millimetres
     - those of the finger, and ``taps``
   * - ``&hold``
     - A finger or the left button that stays in its place for half a
       second. It is reported while the finger is still down
     - those of the finger
   * - ``&swipe``
     - A stroke of more than 8 millimetres that ends within half a second
     - those of the finger, ``dx``, ``dy`` and ``speed``
   * - ``&pinch``
     - Two or more fingers that move, turn or spread
     - ``fingers``, ``x``, ``y``, ``dx``, ``dy``, ``scale`` and ``turn``

.. list-table:: Fields of a gesture
   :header-rows: 1

   * - Field
     - Value
   * - ``fingers``
     - How many fingers make it. The last ``&pinch`` of a gesture has 0
       and none of the measures below
   * - ``taps``
     - How many taps came one after the other in the same place, each
       within 0.3 seconds: 2 for a double tap
   * - ``dx``, ``dy``
     - The way in pixels, of a swipe from its start, of a pinch since the
       ``&pinch`` before
   * - ``speed``
     - The speed of a swipe as the finger lifts, in pixels a second. It is
       0.0 if the finger stopped first
   * - ``scale``
     - How many times farther apart the fingers are than at the ``&pinch``
       before
   * - ``turn``
     - How far they turned since then, in degrees clockwise

``&x`` and ``&y`` are the place of the gesture, for a pinch the middle of
the fingers. The ``pressure`` of a tap or a swipe is the greatest of the
touch. A double tap is reported as two taps: a program that acts on both
kinds acts on the first at once, and need not wait whether a second one
comes.

A pinch is the move, turn and scale that fits the places of all its
fingers best, so it is the same for two fingers and for five. Fingers that
move at the same time make one ``&pinch`` and not one each. A pinch that a
system reports for a touchpad is one too, with 2 fingers.

Presses, drags and releases are still reported, so the first finger still
drags. A drag that is under way when a hold or a pinch begins ends there,
with an ``&lrelease`` at -1, -1, and the same finger does not both drag
and pinch. With a ``t`` beside the ``g`` every finger is reported to its
end.

.. list-table:: The letters t and g
   :header-rows: 1

   * - ``inputmask``
     - Fingers
     - Gestures
   * - neither
     - the first one, as the mouse
     - none
   * - ``t``
     - every one
     - none
   * - ``g``
     - the first one, until a hold or a pinch begins
     - reported
   * - ``gt``
     - every one, to its end
     - reported

The gestures of the mouse are reported by all graphics systems, those of
fingers by SDL graphics. X11 and native Windows graphics accept the ``t``,
and a touch screen there is a mouse.

The following program shows a map that is moved, scaled and turned.

.. literalinclude:: utr37/map.icn
   :language: unicon

.. _sec-state:

2.4 What is Down Now
--------------------

Events tell what happened, one after the other. A program that draws
continuously asks at every picture what is down at that time. Two functions
answer that, as ``QueryPointer(w)`` does for the place of the mouse. They
take no event off the queue and need no letter in ``inputmask``.

``Touches(w)`` generates a record like ``&touch`` for each finger that is
down in the window, the oldest first, and for the mouse while its left
button is down. It fails if there is none. A circle under every finger is:

::

   repeat {
      EraseArea(w)
      every t := Touches(w) do FillCircle(w, t.x, t.y, 40)
      WSync(w)
      while *Pending(w) > 0 do if Event(w) === "q" then stop()
      delay(15)
      }

``KeyPressed(w, k)`` succeeds with the name of the key ``k`` if that key is
held down, and fails if it is not. Without ``k`` it generates the names of
all the keys that are held. Goal-directed evaluation does the rest:

::

   if KeyPressed(w, "a" | "left") then turn(-1)             # either one
   if KeyPressed(w, "shift") & KeyPressed(w, "w") then run() # both
   every write(KeyPressed(w))                               # all of them

A key has one name on every system: the character that it types without
Shift, or one of the names below. ``k`` may be in upper or lower case.

.. list-table:: Names of keys that type no character
   :header-rows: 1

   * - Group
     - Names
   * - Modifiers
     - ``shift``, ``control``, ``meta``, which is Alt or Command
   * - Arrows
     - ``left``, ``right``, ``up``, ``down``
   * - Editing
     - ``space``, ``enter``, ``tab``, ``escape``, ``backspace``,
       ``delete``, ``insert``, ``home``, ``end``, ``pageup``, ``pagedown``
   * - Function keys
     - ``f1`` to ``f12``

A name that no key has, such as ``"ab"``, is run-time error 205, so that a
misspelled name is found, and a value that is not a string is error 103.

No key is held in a window that does not have the keyboard focus. With SDL
graphics a key that was held when the window lost the focus is held again
once it is pressed again.

A key that is pressed and let go between two calls is not seen, so what has
to happen once for each press, such as a shot, belongs to an event. A key
that a program makes with ``Enqueue()`` is an event and holds nothing down.

.. _sec-screen:

3. The Screen
=============

.. _sec-dpi:

3.1 The Size of an Inch
-----------------------

What a finger is to press must have the size of a finger on every screen.
``WAttrib(w, "dpi")`` is the number of the window's pixels in an inch, an
integer, so that a button of half an inch is ``WAttrib(w, "dpi") / 2``
pixels wide.

The number is nominal: the size at which the system wants things to
appear, and not a measure of the glass. With SDL graphics it is 96 times the
display's scale, with X11 the resource ``Xft.dpi`` or else 96, and with
native Windows graphics the setting of the display.

.. _sec-safearea:

3.2 Notches and System Bars
---------------------------

``WAttrib(w, "safearea")`` is the part of the window that is clear of
notches, rounded corners and system bars, as ``WxH+X+Y``, the form of
``geometry``. Where nothing covers a window, as on most desktops, it is
the whole window.

A program that fills the screen puts what must be seen and touched there:

::

   WAttrib(w, "safearea") ? {
      wide := integer(tab(many(&digits))); move(1)
      high := integer(tab(many(&digits))); move(1)
      left := integer(tab(many(&digits))); move(1)
      top := integer(tab(0))
      }

``dpi`` and ``safearea`` can only be read. To set one is run-time error
147, as for ``displaywidth``, and error 145 in ``open()``.

.. _sec-sensors:

4. Sensors
==========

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
``tilt`` follows a change within a tenth of a second, so that a shake does
not count as tilt. A spirit level is:

::

   if t := getsensor("tilt") then
      FillCircle(w, middle + 4 * t[1], y, r)

``getsensor()`` generates the names of the sensors that the device has.
``getsensor(s)`` fails if it does not have ``s``, or has no value yet. A
sensor starts at its first use, which waits up to a quarter of a second
for a value; a program asks again in each round of its loop. A value that
is not a string is run-time error 103.

Sensors are read with SDL graphics, where SDL finds them, which on a desktop
system is Windows. Other systems have none, and there the function fails.
The battery is that of a laptop too, and the system is asked for it at most
once in a second. Location, camera and microphone are not sensors in this
sense.

.. _sec-compat:

5. Compatibility
================

The letters ``t`` and ``g`` are new values of ``inputmask``, and a window
that has neither gets the events that it always got. The gesture events
are negative integers like those of the mouse, and are queued with two
integers like every event, so a program that reads ``Pending()`` itself
takes them off as it does any other. ``&touch`` then tells of the event
that ``Event()`` returned last.

The compiler ``iconc`` supports all of these facilities, except that
``keyword("touch")`` is run-time error 205 there.

.. _sec-tests:

6. Tests
========

The programs ``touchq``, ``touchsdl`` and ``touchpad`` in
``tests/graphics`` check the events, the fields and the gestures, the last
two with events that they give to SDL. ``keypressed`` and ``keysdown`` check
the names of the keys and which of them are held. ``getsensor`` in
``tests/general`` checks the sensors, and ``screenattr`` the attributes
``dpi`` and ``safearea``.

License
=======

Permission is granted to copy, distribute and/or modify this
document under the terms of the GNU Free Documentation License,
Version 1.2 or any later version published by the Free Software
Foundation; with no Invariant Sections, no Front-Cover Texts, and
no Back-Cover Texts. The license is available at
`https://www.gnu.org/licenses/fdl-1.2.html <https://www.gnu.org/licenses/fdl-1.2.html>`_.

References
==========

.. bibliography:: utr37.bib

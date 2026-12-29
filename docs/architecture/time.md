# Time

`Time` holds the clock of the game, and it keeps two: the game's own and the real one. `Time.deltaSeconds` is the seconds the last frame lasted in the game's time, which is what every component's `update(delta)` and `Time.elapsedSeconds` follow, and `Time.unscaledDeltaSeconds` and `Time.unscaledElapsedSeconds` are the real seconds, for whatever must go on at the speed of the player and not of the game: a pause menu, a fade of the interface, a debug overlay.

`Time.timeScale` is how fast the game's time runs. 1 is real time, 0.5 is slow motion, 2 is twice as fast and 0 freezes every component's update, the fixed steps and so the physics, while the game keeps drawing and reading its input, which is how a pause menu is made: set it to 0, and let the menu read `unscaledDeltaSeconds`. The delta of a frame is first held to a quarter of a second, so a hitch does not become a jump, and then multiplied by the scale.

`Time.fixedDeltaSeconds` does not change with the scale: a scaled game runs more or fewer fixed steps a second of real time, each of the same length, so physics behaves the same and only runs sooner or later. Because at most three steps run in a frame, a scale high enough to owe more than that makes the game run slower than the scale says, which is the same rule that keeps a slow frame from making the next one slower.

The clock is read in whole microseconds through `Clock` (`native/platform/clock.cpp`), and `Time` keeps each elapsed time as whole seconds and microseconds, turning it into the `Float` you read only when it is asked for. A `Float` counting seconds since 1970, which is what `Sys.time()` gives, cannot tell one frame from the next once a platform keeps a `Float` in 32 bits (see Platforms, the DS), and one that counts seconds since the game started loses its millisecond after a few hours, so the engine does not take its time from either.

`Time.elapsedSeconds` is as exact as a `Float` allows when you read it and drifts by nothing however long the game runs; a game that needs a duration to the millisecond over hours should keep its own count of `Time.unscaledDeltaSeconds` in an `Int` of milliseconds, or take two `Clock.micros()` readings and `Clock.difference` between them.

Audio is not scaled: `Sound` and `Music` play on the native mixer in real time.

`Time.hostScale` is a second factor, on top of `timeScale`, that belongs to whoever runs the game and not to the game: the editor's speed control sets it, so a game that sets `timeScale` for its own slow motion does not undo what the person watching it chose.

`Application.isSuspended` is a debugger's pause and not a game's: while it is set the loop still reads events, draws and calls the update it was given, but no component updates and no fixed step runs, and the game's clock stands still while the real one goes on. `Application.stepFrame()` lets one frame through, in which the game's time moves by one fixed step and exactly one fixed step runs. The editor's Pause and Next Frame buttons use them.

## Drawing only when needed

A program whose screen changes only when its user does something, such as a tool or a menu, can set `Application.redrawOnDemand` and leave the screen alone the rest of the time. It is off by default. [`fried.App.run()`](apps.md) turns it on, so `sandbox-app/` draws this way.

Every turn of the loop still reads events, runs the fixed steps and calls the `update` given to `run` and the layers' updates. After them it draws only if one of these holds:

- it is the first frame;
- an input event arrived in this turn;
- a window was resized, gained or lost the focus, or was uncovered, shown or brought back;
- a renderer was created, or `SceneManager` loaded or unloaded a scene;
- `Application.requestRedraw()` was called.

A turn that draws does all of it, clearing included, and a turn that does not leaves the frame on the screen as it is.

Anything else that changes the picture has to say so with `requestRedraw()`. A timer is the usual case, and so is a key, a button or a stick that is held: it sends an event when it goes down and when it comes up, not while it stays there. So are a layer pushed or an autoload added while the game runs, and whatever a scene moves by itself.

A request made in an update is drawn in that same turn. A request made while drawing is drawn in the next one, which is how an animation keeps itself going: its `draw` requests the next frame for as long as it moves.

Draw from `draw`, never from an update. In this mode the screen is cleared after the updates, so what one of them draws straight on a renderer is cleared away before it is ever shown, and what one submits to `DrawQueue` in a turn that draws nothing is dropped.

A turn that draws nothing waits for no vsync, so it sleeps instead, holding the loop to `targetFps` turns a second, or to 60 when `targetFps` is 0. On the web every turn waits for the browser's next animation frame instead.

The 3DS, the Vita and the Switch do not report through SDL that a game has come back from the system's menu or from sleep, so nothing is drawn then until an input event or a request.

The editor's player reads every frame back and ignores the mode.

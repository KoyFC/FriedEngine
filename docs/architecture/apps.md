# Writing an app

An app is a program that is not a game made the editor's way: no scene files and no components, only layers of its own that update, draw and read input. `fried.App.run()` is its whole `main`. [`sandbox-app/`](https://github.com/KoyFC/FriedEngine/tree/main/sandbox-app) is one.

The layout is the one of [any project](../getting-started/using-in-a-game.md), with the engine as a submodule in `engine/`:

```
project.fried
build.hxml
CMakeLists.txt
src/Main.hx
src/Home.hx
assets/
```

## project.fried

```yaml
name: My App
organization: Me
version: "01.00"
type: app
window:
  title: My App
platforms:
  pc: {}
```

`type: app` turns every [module](modules.md) off. The rest is the same as for a game, see [Project file](project-file.md): `platforms` lists what it builds for, and `display`, `vsync`, `defaultTargetFramerate`, `physicsRate` and `input` work as they do there. `assets/icon.png`, when there is one, is the window's icon.

## build.hxml and CMakeLists.txt

```
-cp engine/src
-cp src
-main Main
-cpp build/cpp
-D no-compilation
-dce full
```

```cmake
cmake_minimum_required(VERSION 3.20)
project(MyApp LANGUAGES CXX)

include(${CMAKE_CURRENT_SOURCE_DIR}/engine/cmake/FriedEngine.cmake)

fried_add_game(my_app)
```

```sh
haxe build.hxml
cmake -S . -B build/pc -DCMAKE_BUILD_TYPE=Release
cmake --build build/pc
```

A console takes its toolchain file as for a game, see [Platforms](../platforms/index.md), and the packaging files it needs, such as `sce_sys/` for the Vita.

## Main

```haxe
import fried.App;

class Main {
	static function main():Void {
		App.run(() -> new Home());
	}
}
```

`App.run()` initializes the engine, opens the window and its renderer as `project.fried` describes them, loads the `input` maps, turns [drawing only when needed](time.md#drawing-only-when-needed) on, calls the function and pushes the layer it returns, and runs until the window is closed or `Application.quit()` is called. Then it shuts everything down. The function is called once the renderer exists, so what it makes may use `fried.MainWindow.renderer` from its constructor to load assets.

## A layer

```haxe
import fried.Layer;
import fried.graphics.Color;
import fried.graphics.DrawQueue;
import fried.graphics.Rect;
import fried.input.Input;
import fried.input.MouseButton;

class Home extends Layer {
	var box:Rect = new Rect(20, 20, 100, 60);
	var isOn:Bool = false;

	override function update(delta:Float):Void {
		if (Input.isTouchDown() || Input.isButtonDown(MouseButton.Left)) {
			isOn = !isOn;
		}
	}

	override function draw():Void {
		DrawQueue.submitFillRect(0, box, isOn ? Color.rgb(255, 255, 255) : Color.rgb(96, 96, 96));
	}
}
```

A [layer](layers.md) has `update`, `fixedUpdate`, `draw` and `onEvent`, and `renderer`, the one it was pushed on, which gives the size of the screen. `renderer` is still null in the constructor, so whatever needs it, such as a font sized with `renderer.legibleSize()`, is made the first time it is used.

## When it redraws

`update` runs every turn of the loop, and `draw` only when the screen may have changed: the first frame, an input event, a change to the window, or `Application.requestRedraw()`. A timer, a key that stays held or anything else that moves on its own has to request its frames. [Drawing only when needed](time.md#drawing-only-when-needed) has the whole rule, and `Application.redrawOnDemand = false` in the layer's constructor draws every frame instead.

## The bottom screen

A 3DS or a DS has a second screen, which `App.run()` opens only when given a second function that makes its layer:

```haxe
App.run(() -> new Home(), () -> new Keys());
```

The touch screen of those consoles is the bottom one and reports only to a window on it, so an app that wants touch there gives this function, even if its layer draws little. Where there is one screen the function is not called.

## Turning modules back on

`modules` turns on what the app needs:

```yaml
type: app
modules:
  audio: native
```

With it, `fried.audio.Sound` and `fried.audio.Music` work as in a game. `physics2d` and `physics3d` require `scenes`. `App.run()` loads no scene files and registers no components: a program that wants those is a game, started by `fried.Entry`, see [Starting a game](starting-a-game.md).

## Its own C++

An app, like a game, can build C++ of its own from a `native/` folder, see [A project's own C++](project-native.md).

## What is not available

While their module is off:

- `scenes`: `fried.scene`, `fried.ui` (and so `UIDocument`), `fried.resources`, `fried.graphics3d` and `fried.Bootstrap`.
- `physics2d` and `physics3d`: `fried.physics2d` and `fried.physics3d`.
- `audio`: `fried.audio`. No audio device is opened, SDL_mixer is not linked and audio files are left out of the built assets.

Using one of them is a compile error that says what to set.

Everything else is there: the window and renderers, `DrawQueue`, fonts and textures, `Input` and the input maps, `Assets`, `UserData`, `Time` and `Log`.

# A project's own C++

A project can bring its own C++, such as a library it already has, a third-party one or a worker thread, without changing the engine. [`sandbox-app/native/`](https://github.com/KoyFC/FriedEngine/tree/main/sandbox-app/native) is a small example.

## native.cmake

`fried_add_game()` includes `native/native.cmake` from the project's folder when the file exists, once the game's target is set up. Two variables are set for it:

| Variable | What it is |
|---|---|
| `FRIED_GAME_TARGET` | The game's target, to add sources, include directories and libraries to. |
| `FRIED_PROJECT_DIR` | The project's folder, as an absolute path. |

`native/` is also an include directory of the game's target.

```cmake
add_library(sandbox_counter STATIC "${CMAKE_CURRENT_LIST_DIR}/counter.cpp")
target_compile_features(sandbox_counter PRIVATE cxx_std_20)
target_link_libraries(${FRIED_GAME_TARGET} PRIVATE sandbox_counter)
```

- Write paths with `${CMAKE_CURRENT_LIST_DIR}`, which is `native/`. The file runs in a directory of its own, so a relative path does not start there.
- Use `target_link_libraries` with `PRIVATE`, `PUBLIC` or `INTERFACE` on the game's target, since the engine uses those and CMake does not allow mixing the two forms.
- What the file sets for a whole directory, such as `add_compile_definitions()`, `include_directories()` or `CMAKE_CXX_FLAGS`, applies to the targets it makes and to nothing else. To give something to the game's target, use the `target_*` commands on it.
- The next build picks up the file when it is added, edited or removed, with no configuring by hand.

## The C++ standard

The game's target is built as C++17, because hxcpp does not work as C++20. That covers the generated code, hxcpp, the headers an extern includes and any source added to `FRIED_GAME_TARGET`, even when a library linked to it asks for a later standard.

Code that needs C++20 goes in a library of its own, as above, behind a header that is valid C++17.

## An extern

The header the game includes:

```cpp
#pragma once

int sandbox_counter_next(int count);
```

and its Haxe side:

```haxe
@:include("counter.h")
extern class Counter {
	@:native("sandbox_counter_next")
	static function next(count:Int):Int;
}
```

`Counter.next(count)` is then a plain C++ call. Keep that header small: it is compiled among hxcpp's headers, so the headers of a console or of a large library are better included only by the `.cpp` files.

## Strings and numbers

| Haxe | C++ |
|---|---|
| `Int` | `int` |
| `Bool` | `bool` |
| `cpp.Float32` | `float` |
| `cpp.Float64` | `double` |
| `cpp.ConstCharStar` | `const char *` |

Use `cpp.Float32` or `cpp.Float64` rather than `Float`, which is a `float` in a build with [32-bit floats](build-profiles.md) and a `double` otherwise.

A Haxe `String` can be passed where a `cpp.ConstCharStar` is expected, and arrives as UTF-8. The pointer is only good during the call, so C++ that keeps the text copies it. In the other direction, assigning a `cpp.ConstCharStar` to a `String` copies the text, so what C++ returns has to stay valid until that happens: a literal or a buffer C++ owns, not a local.

## Platforms

`native.cmake` is included on every platform the game builds for, so it picks its sources and libraries with these variables:

| Platform | True |
|---|---|
| Vita | `VITA` |
| Switch | `NINTENDO_SWITCH` |
| 3DS | `NINTENDO_3DS` |
| DS | `NINTENDO_DS` |
| fx-CG50 | `FRIED_CG50` |
| Web | `FRIED_WEB` |
| Android | `FRIED_ANDROID` |
| A computer | none of the above (then `WIN32`, `APPLE` or Linux) |

```cmake
if(NINTENDO_3DS)
    target_sources(rumble PRIVATE "${CMAKE_CURRENT_LIST_DIR}/rumble_3ds.cpp")
else()
    target_sources(rumble PRIVATE "${CMAKE_CURRENT_LIST_DIR}/rumble_none.cpp")
endif()
```

The [editor's player](editor-player.md) is a computer build of the project, so there has to be something for a computer to build even in a project meant for a console.

## A third-party library

Link it to a library of the project's own, so that its headers and its C++ standard stay on that side:

```cmake
include(FetchContent)
FetchContent_Declare(entt URL https://github.com/skypjack/entt/archive/refs/tags/v3.15.0.tar.gz)
FetchContent_MakeAvailable(entt)

add_library(world STATIC "${CMAKE_CURRENT_LIST_DIR}/world.cpp")
target_link_libraries(world PRIVATE EnTT::EnTT)
target_link_libraries(${FRIED_GAME_TARGET} PRIVATE world)
```

For a copy kept in the project, such as `native/vendor/entt/`, replace the three `FetchContent` lines with:

```cmake
add_subdirectory("${CMAKE_CURRENT_LIST_DIR}/vendor/entt" entt)
```

On the fx-CG50 the C++ standard library is linked before the project's libraries, so one that uses it may also have to name it with `target_link_libraries(world PRIVATE stdc++)`.

## Threads

A C++ thread never touches Haxe objects and never calls Haxe: hxcpp's garbage collector does not know about it. It leaves its result behind a mutex or an atomic, `update` picks it up, and when the program [draws only when needed](time.md#drawing-only-when-needed), as an [app](apps.md) does, `update` then calls `Application.requestRedraw()`.

This app counts the primes below two million on a thread, and turns a gray box white when it is done. It has been tried on a computer. The web and the fx-CG50 builds have no threads.

`native/native.cmake`:

```cmake
find_package(Threads REQUIRED)

add_library(primes STATIC "${CMAKE_CURRENT_LIST_DIR}/primes.cpp")
target_link_libraries(primes PRIVATE Threads::Threads)
target_link_libraries(${FRIED_GAME_TARGET} PRIVATE primes)
```

`native/primes.h`:

```cpp
#pragma once

void primes_start(int limit);

// The count once the thread is done, and -1 until then.
int primes_result();
```

`native/primes.cpp`:

```cpp
#include "primes.h"

#include <atomic>
#include <thread>

namespace
{
    std::atomic<int> s_result{-1};
    std::atomic<bool> s_isStopping{false};

    // Joined when the program ends, since destroying a running std::thread aborts it.
    struct Worker
    {
        std::thread thread;

        ~Worker()
        {
            s_isStopping = true;
            if (thread.joinable())
            {
                thread.join();
            }
        }
    };

    Worker s_worker;

    void countPrimes(int limit)
    {
        int count = 0;
        for (int number = 2; number < limit && !s_isStopping; ++number)
        {
            bool isPrime = true;
            for (int divisor = 2; divisor * divisor <= number && isPrime; ++divisor)
            {
                isPrime = number % divisor != 0;
            }
            count += isPrime ? 1 : 0;
        }
        s_result = count;
    }
}

void primes_start(int limit)
{
    if (!s_worker.thread.joinable())
    {
        s_worker.thread = std::thread(countPrimes, limit);
    }
}

int primes_result()
{
    return s_result;
}
```

`src/Primes.hx`:

```haxe
@:include("primes.h")
extern class Primes {
	@:native("primes_start")
	static function start(limit:Int):Void;

	@:native("primes_result")
	static function result():Int;
}
```

`src/Home.hx`, pushed by the `Main` of [Writing an app](apps.md#main):

```haxe
import fried.Application;
import fried.Layer;
import fried.Log;
import fried.graphics.Color;
import fried.graphics.DrawQueue;
import fried.graphics.Rect;

class Home extends Layer {
	var box:Rect = new Rect(20, 20, 100, 60);
	var count:Int = -1;

	public function new() {
		super("Home");
		Primes.start(2000000);
	}

	override function update(delta:Float):Void {
		if (count < 0) {
			count = Primes.result();
			if (count >= 0) {
				Log.info('Primes below two million: $count');
				Application.requestRedraw();
			}
		}
	}

	override function draw():Void {
		DrawQueue.submitFillRect(0, box, count < 0 ? Color.rgb(96, 96, 96) : Color.rgb(255, 255, 255));
	}
}
```

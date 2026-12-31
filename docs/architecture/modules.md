# Modules

A module is a feature that does not work the same on every platform, or that a program can do without: scenes, 2D physics, 3D physics, 3D navigation and audio. Each has backends, and each backend lists the platforms it runs on. `modules.json` at the root of the engine is the manifest.

| Module | Backends | Requires | Packages | Components | Notes |
|---|---|---|---|---|---|
| `scenes` | `native` (default, everywhere), `none` | | `fried.scene`, `fried.ui`, `fried.resources`, `fried.graphics3d` | | |
| `physics2d` | `kinematic` (default, everywhere), `box2d` (pc, vita, switch, 3ds, web, android), `none` | `scenes` | `fried.physics2d` | `Body2D`, `Collider2D` | See [2D physics with Box2D](physics-2d-box2d.md). |
| `physics3d` | `kinematic` (default, everywhere), `jolt` (pc, switch, 3ds, vita, web, android), `none` | `scenes` | `fried.physics3d` | `Body3D`, `Collider3D` | See [3D physics](physics-3d.md). |
| `navigation3d` | `none` (default, everywhere), `recast` (pc, switch, vita, 3ds, web, android) | `physics3d` | `fried.navigation3d` | `NavigationMesh3D`, `NavigationAgent3D` | See [3D navigation](navigation-3d.md). |
| `audio` | `native` (default, everywhere), `none` | | `fried.audio` | | On the fx-CG50 `native` is degraded: sounds play silently and audio files are left out. |

A module has a `default` backend and `backends`, and for a person a `label` and a `description`. It may name the module it `requires`, the Haxe `packages` that are only for it and the `components` that exist only while it is on. A backend has a `label`, and `off` marks `none`.

A backend names the Haxe `classes` that implement it, a `native` part when it has one, and optionally the `components` only it has, `unsupportedFields`, `degraded` text for a platform where it only works as a stub, `dropAssets` for files that are left out there (or, on a `none` backend, everywhere), and `planned`.

Backends of the same module share their components when they can: `physics2d` has `Body2D` and `Collider2D` on every platform, and `unsupportedFields` lists, by component, the settings a backend does not use, which the editor greys. A backend with components of its own would have them left out of the scenes of the platforms that do not use it.

## Choosing

A profile picks a backend with `modules`, and the root `modules` is the default for every profile. A root choice that does not run on a platform, such as `box2d` on the DS, is not an error there: that platform uses the module's default backend. Configuring fails when a profile asks for itself for a backend that does not run on its platform, one that is planned, or a module that does not exist, and says which key to change.

Each platform gets, for each module, the first of: its profile's choice, the root choice, `none` if the project has `type: app`, and the module's default.

The rules are written twice, in `src/fried/Modules.hx` for the Haxe build and in `tools/fried_import/project_profiles.cpp` for CMake. `cd tools/module-cases && haxe test.hxml` runs a case of each through both, and compiles small programs to check what is refused.

## Turning a module off

`none` turns a module off. An app (`type: app`, see [Project file](project-file.md)) starts with every module off and turns on what it needs:

```yaml
type: app
modules:
  audio: native
```

Being on or off is for the whole project, since there is one Haxe build for every platform. So `none` is only valid in the root `modules`, and a profile cannot name a backend for a module that is off. A module whose requirement is off is off too, and naming a backend for it in the root `modules` is an error: an app that wants 2D physics turns `scenes` on and `physics2d` on.

For a module that is off:

- Its `components` are left out of the scenes, with a warning and a count, and out of the Haxe build, even where a scene file names them. The editor's player leaves them out when it plays the game.
- A solid `Tilemap` draws and has no colliders without `physics2d`.
- Nothing native of its backends is linked.
- Without `audio`, `Application.init()` opens no audio device, so SDL_mixer is not linked (SDL's own audio code is part of SDL2 and stays), and `fried_import` leaves the sound and music files out of the built assets.
- Using one of its `packages` in the game's own code is a compile error where it is used, which names the class, the module and what to set. So is using `fried.Bootstrap`, or having `fried.Entry` as the main, without `scenes`.

The game's own code is every class outside `fried` and the Haxe standard library, so a helper library counts too. It is checked from the references those classes make (their fields, superclasses, interfaces and expressions), not from which classes Haxe types: the check runs before dead code elimination, when the engine's own code still names classes the build will drop.

## One Haxe build, many platforms

Haxe generates one `build/cpp` for every platform, so the code cannot differ per platform. The engine therefore uses union and stubs:

- Haxe compiles the components of every backend that any declared platform uses. A backend nobody uses is dropped, and using one of its classes in game code is an error that names the module.
- CMake links the real native part on the platforms that use the backend and a stub on the others, so the binary has no Box2D where it is not used.
- `fried_import` removes the components only a backend has from the scenes of the platforms that do not use it, and warns with a count. It also leaves out the assets a degraded backend or a module that is off cannot use.
- A scene that still holds such a component, when the editor plays it as another platform, skips it with a warning.

## In the editor

The `schema` message carries the manifest, the backend each platform chose and the module and backend of each class. A component that a platform leaves out is shown greyed, with a warning on the object listing the platforms, and a setting its backend does not use is greyed with a tooltip naming the platforms.

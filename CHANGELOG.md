# Changelog

All notable changes to Fried Engine are written here, newest version first.

- Changes go under the topmost `## vX.Y.Z` heading while they are in development. That heading is the version in progress and has no date.
- When a version is published, replace `vX.Y.Z` with its number and add the date (`## v0.3.0 - 2026-12-01`), and start a new `## vX.Y.Z` section above it.
- Each section uses `Added`, `Changed`, `Fixed` and `Removed`, and leaves out the ones it has no entries for.
- The Release workflow copies a version's section into its GitHub release, see [Releasing](https://koyfc.github.io/FriedEngine/development/releasing/).

## vX.Y.Z

### Added
- A `navigation3d` module, off unless a project chooses `recast`: Recast Navigation 1.6.0 with a native API that loads a navigation mesh and finds paths, nearest points and ray hits over it.
- `fried_import` bakes `scenes/<name>.navmesh` for every scene with a `NavigationMesh3D`, from its static 3D colliders, and the editor's player bakes the same when a scene starts.
- `NavigationMesh3D` and `NavigationAgent3D` components, which walk an object round the obstacles of its scene, and `Navigation3D` for paths, nearest points and ray hits. The sandbox has a navigation scene. See [3D navigation](https://koyfc.github.io/FriedEngine/architecture/navigation-3d/).
- Levels made in LDtk, `assets/scenes/**/*.ldtk`, are scenes: the build compiles one from each, with tile layers as `Tilemap`s, chosen IntGrid values as colliders, and entities as instances of scene files with their fields, and a game loads or instances it by its name. The editor's player converts them as they are on disk and lists them to the editor. See [LDtk levels](https://koyfc.github.io/FriedEngine/architecture/ldtk/).
- A `Tilemap` cell can flip its tile: add `Tilemap.FLIP_X`, `FLIP_Y` or both to its number. `Tilemap` also has `spacing` and `margin`, for a tileset with gaps between and around its tiles. See [Tilemaps](https://koyfc.github.io/FriedEngine/architecture/tilemaps/).
- A project can bring its own C++: `fried_add_game()` includes `native/native.cmake` when the project has one. See [A project's own C++](https://koyfc.github.io/FriedEngine/architecture/project-native/).
- `fried.App.run()`, the whole `main` of a program without scenes: the window, a layer of its own, a second one for the bottom screen of a 3DS or DS if it gives one, drawing only when needed, and the shutdown. See [Writing an app](https://koyfc.github.io/FriedEngine/architecture/apps/).
- With the `audio` module off, no audio device is opened, SDL_mixer is not linked and audio files are left out of the built assets.
- `sandbox-app/`, a program with its own `main` and no scenes, for the PC, the 3DS and the DS.
- Modules can be turned off with `none` in `project.fried`'s `modules`, and `type: app` turns them all off until the project asks for them. There is a new `scenes` module, which the physics modules require. A module that is off links nothing, its components are left out of the scenes, and using its classes is a compile error that says what to set. See [Turning a module off](https://koyfc.github.io/FriedEngine/architecture/modules/#turning-a-module-off).
- `Application.redrawOnDemand` and `Application.requestRedraw()`, for a program that draws only when its screen may have changed, as `sandbox-app/` does. See [Drawing only when needed](https://koyfc.github.io/FriedEngine/architecture/time/#drawing-only-when-needed).
- 3D physics: `Body3D` and `Collider3D`, and the `physics3d` module with a `kinematic` backend that runs on every platform and Jolt Physics 5.7 as the `jolt` backend for the PC, Switch, 3DS, Vita, web and Android. `Collider3D` has a `shape` (`Box`, `Sphere`, `Capsule` or `Cylinder`), and `Physics3D` has `raycast` and the overlap queries. See [3D physics](https://koyfc.github.io/FriedEngine/architecture/physics-3d/).
- Box2D 3.1 as the `box2d` backend of the `physics2d` module. It runs the same components as the default physics, so a scene does not change with the backend: `Collider2D` has a `shape` (`Box`, `Circle`, `Capsule` or `Polygon`), `Body2D` has a `bodyType` (`Static`, `Kinematic` or `Dynamic`), and the settings only Box2D uses are greyed in the editor on the platforms that do not use it. The DS and the fx-CG50 keep the default physics, where a dynamic body falls and slides without rotation, bounce or friction. See [2D physics with Box2D](https://koyfc.github.io/FriedEngine/architecture/physics-2d-box2d/).
- Modules (`modules.json`): `physics2d`, `audio` and `physics3d`, each backend naming the platforms it runs on. Components of a backend a platform does not use are left out of its scenes and of the Haxe build.
- Build profiles: `platforms` in `project.fried` is a map with one profile per platform, holding its optimization, packaging keys and `modules`. See [Build profiles](https://koyfc.github.io/FriedEngine/architecture/build-profiles/).

- `Canvas` and `Camera` have a `screen` (`Top` or `Bottom`) for the DS and the 3DS: a canvas on the bottom screen is drawn, laid out and given input there, and a camera set to it draws the world on it. The game opens the bottom screen when a scene needs it, see [Game objects](https://koyfc.github.io/FriedEngine/architecture/game-objects/).

- Meshes show the image of their surfaces on the DS, 3DS and Vita, as they do on the PC and the Switch, and `Texture.averageColor` reports the mean color of an image where a renderer fills a textured triangle with one color.

### Fixed
- Building SDL for the first time runs no more compilers at once than the machine has processors and memory for, or than `CMAKE_BUILD_PARALLEL_LEVEL` says.
- Each face of a `BoxMesh` shows the whole image, where it showed a third by a half of it.
- The Vita build links with Box2D, which its relocations did not allow.
- The sandbox's player went through the posts on Box2D, because its `Body2D` was on a sibling of its collider and not on its object.
- On Box2D, a body under a moved, scaled or turned object, such as an entity of an instanced level or any body of an instanced scene, was put in the wrong place and went through the colliders around it. A collider on a child of a turned body was also turned twice, and one scaled to nothing made its body NaN.
- With the built-in 2D and 3D physics, a body under a scaled or turned object moved its velocity and gravity in that object's units and directions, and stopped short of or inside the solids.
- With the built-in 2D and 3D physics, a body resting on a floor or against a wall could be thrown out of it as it moved along, where rounding had left it a hair inside.
- On Jolt, a body under a turned object flew off, one under a scaled object rested at the wrong height, and a parent the game moved did not carry it. A collider on a child of a turned body was turned twice.

### Changed
- The top two bits of a tilemap cell are its flip, so a tileset has at most 16383 tiles, where it had 65535.
- A program that makes and registers no scene no longer generates the scene, physics, 3D, resource, UI or audio classes: `Application` reaches scenes and sounds only once one exists.
- A game with scenes no longer generates the 2D physics classes until a `Body2D` or a `Collider2D` is in it, nor the mesh drawing until a `MeshRenderer` is. `Scene.activeColliders()` moved to the scene's `SceneBodies2D`: `SceneBodies2D.find(scene)`.
- The sandbox's menu, HUD, controls panel and debug overlay (F3) are `UIDocument`s written in HTML and CSS (`ui/menu.html`, `hud.html`, `hints.html` and `debug.html`) with one flat theme, in place of boxes and labels placed from code.
- A root `modules` choice that a platform cannot run, such as `box2d` on the DS, makes that platform use the module's default instead of failing the build.
- The 2D physics classes are in `fried.physics2d` and have a 2D suffix: `Collider2D`, `Body2D` (was `KinematicBody`), `Physics2D` and `RaycastHit2D`. Scenes name the components `Collider2D` and `Body2D`, and `fried_import migrate-scenes` writes them.
- The editor protocol is 9: `schema` carries the modules and the module and backend of each class, and `bounds3D` carries, in the world, the middle of an object's mesh and the turn and scale of its parent and its own turn and the extent of its mesh in its own axes (`box`), which the editor's 3D gizmos are drawn and dragged from, in place of the axes already projected on the frame.
- The old per-platform layout of `project.fried` still builds with a warning.
- The fx-CG50 audio warning now comes from the `audio` module.

### Fixed
- A project with an empty `assets/` folder, or with none, no longer fails to build after linking.
- The asset import tool is configured once per build tree instead of at every configure, so a reconfigure of a project or of its editor player takes a fraction of a second.
- The editor player of a project that no platform uses Box2D in failed to link; it now links every backend, as the editor plays as any platform.
- The editor player's build no longer warns that the precompiled header is not used.

## v0.2.0 - 2026-11-28

### Changed
- The editor player builds faster: it uses `-O1` (`/O1 /MP` with Visual Studio), a precompiled `hxcpp.h`, lld where it is installed on Linux, and ccache where it is on the `PATH`. A game's build is unchanged. See [Rebuilding faster](https://koyfc.github.io/FriedEngine/getting-started/building/#rebuilding-faster).
- Game objects with components replace the node tree: an object has a transform, a `Transform2D`, `RectTransform` or `Transform3D`, and components such as `SpriteRenderer`, `Camera`, `Canvas`, `Label`, `Collider`, `MeshRenderer` and `Light`, and a game's own classes extend `Component` (`ready()` is `start()` and `destroyed()` is `onDestroy()`). A scene file is version 3 with `objects`, `transform` and `components`, and `PackedScene` is `Prefab`. `fried_import migrate-scenes <project>` rewrites a version 2 project's scenes, keeping the originals in `.fried/v2-backup`. See [Game objects](https://koyfc.github.io/FriedEngine/architecture/game-objects/).
- `visible` is gone: `enabled` on a component hides that component, `active` on an object hides the object and everything under it, and `enabled` on a `Canvas` hides the whole layer.
- The editor protocol is 7: `addObject`, `removeObject`, `moveObject`, `addComponent` and `removeComponent` replace the node messages, `setField` names the component it changes, and `state` lists components.
- The game's own components are found in the `components` package instead of `nodes`, and `-D fried_all_nodes` is `-D fried_all_components`.
- The Haxe code of a DS game and the hxcpp runtime are built with `-Os` (`-DFRIED_DS_SIZE=OFF` to build them as before), 498 KB less code in the sandbox, which is heap for the game: in melonDS the 3D scene has about 742 KB free instead of 260. Its string literals are aligned by `cmake/nds/aligned_strings.h`, since `-Os` stopped GCC doing it.
- A build registers only the component and resource types the scenes of the project name, plus its autoloads and the classes a game registers itself, so the code of `UIDocument`, `Tilemap`, the meshes and the rest is left out of a game that does not use it: a project with a sprite and a camera has a quarter less code on the DS. The editor, `-D fried_text_scenes` and `-D fried_all_components` register every type, as before.
- `nds: {lto: true}` in `project.fried` links a DS game with link time optimization, which the sandbox uses: 125 KB less code, and in melonDS the 3D scene has about 866 KB free. `collider_store.cpp` is left out of it, since GCC 16 stops with an internal error on its `std::sort` otherwise.
- A `Mesh` keeps at most four variants, one for each material that overrides its own, instead of one more for every scene that loads a cached model with an override.
- On the DS a mesh gives back its flat arrays of vertices, texture coordinates and indices once the console has its copy.
- A 3DS build compiles SDL2 and its companions itself on the first configure, as PC does, so it no longer needs `packaging/3ds/` installed; `FRIED_SYSTEM_SDL2=ON` keeps using those packages.

### Fixed
- A `UIDocument` left its font lookups, and the style sheets they held, in a static list for good, about 4 KB for every time a scene with one loaded.
- On the DS the collector no longer finds pointers to the scene that was just unloaded in the stack below the scene change, which kept all of it alive now and then: the sandbox's scene cycle stopped after 37 to 52 changes in melonDS and now goes through 60.
- A 3DS game no longer quits as it starts on an SD card without `sdmc:/3ds/`, such as a fresh one in Azahar: SDL creates only the game's own folder in it, so the user data path could not be resolved.
- The romfs and VPK packaging listed assets by the name of the source, so a scene, which is a `.fscene` once imported, was missing from the DS, 3DS, Switch and Vita packages.

### Added
- YAML for `project.fried`, scenes (`.scene.yaml`) and import settings, in a small subset that is a superset of JSON, so a project in JSON still builds and loads. `fried.io.Yaml` reads it in Haxe, `fried_import` in C++, and errors name the line and column.
- Scenes compiled to a binary `.fscene` by `fried_import`, read without parsing any text. The build refuses a scene the loader would refuse, and the YAML reader is left out of a game; the editor's player and `-D fried_text_scenes` read the text.
- LZ10 compression of compiled scenes, models, HTML and CSS, and of the fonts the DS and the fx-CG50 draw, which `compress: lz` in an import sidecar asks for.
- `optimize`, `lto` and `pc.compressExecutable` in `project.fried`: a build for size, link time optimization and UPX, and a `.gz` and `.br` of the web build. A computer build now drops unused functions at link time and strips its executable.
- Primitive meshes for a `MeshInstance3D`, `BoxMesh`, `SphereMesh`, `CylinderMesh`, `CapsuleMesh`, `PlaneMesh`, `PrismMesh` and `TorusMesh`, which a scene file writes inside the node's `mesh` field with their own numbers, and `StandardMaterial3D`, a color and an image for a surface.
- Textures on meshes where the renderer can paint them: the SDL renderer's GL on PC and the Switch, and triangles bent over the image everywhere SDL draws them, such as the web.
- Models read from `.obj` with `.mtl`, `.gltf` and `.glb` files: the asset import tool converts them to a compact format, a PC game that is being edited converts them as it reads them, and `MeshInstance3D.mesh` can be one. Every node of a file is one mesh with a surface for each material.
- `MeshInstance3D.materialOverride`, which paints every surface of the mesh with one material.
- `fried.resources.Resource`, the base of the data a scene file keeps inside a field, with its own `@:serializable` and the `mesh` and `material` kinds of field.
- The editor player sends the resources a field can hold.
- `Tilemap`, a node that draws a grid of tiles from one picture out of a native cell store, drawing only the tiles the screen shows, with `isSolid` to cover its cells with merged colliders.
- `UIDocument`, a node that shows a screen written in HTML and CSS: a small parser for each, a flex layout, `:hover`, `:active`, `:focus` and `:disabled`, a `StyleSheet` shared by every document that uses it, focus moved with a keyboard or a gamepad, and `@:ui("file.html")` classes compiled against their HTML so an element's id, its `onclick` and its `{{text}}` are typed fields and methods.
- Rounded corners, gradients and shadows in a `UIDocument`, drawn plain on the DS and the fx-CG50.
- `fried.Profile`, section timers that exist only in a build made with `-D fried_profile`, and the game's frame stats carry them to the editor.

### Changed
- A DS build compiles the Haxe code of the game as Thumb, which leaves a fifth of the program to the heap, and `fried_application_free_memory()` and `Application.freeMemoryKb()` count what the heap has left, which the DS also prints when it runs out. A scene change collects and compacts the heap first where it is counted, native code that cannot get memory on the DS collects and tries again before giving up, and a mesh frees its native half when the collector takes it, so the DS no longer runs out of memory after a few changes of scene.
- `MeshInstance` is `MeshInstance3D`, and scene files that name the old type still load. Its `shape` and `color` are a `mesh` and a material: an older file is read as the primitive that comes nearest, and a `Pyramid` becomes a four sided cone that is turned an eighth of a turn about its axis.
- `fillTriangles()` has a sibling, `fillTexturedTriangles()`, and `fried_mesh_create()` takes the texture coordinates and the surfaces of a mesh.

### Removed
- `MeshShape` and `Primitives`, in favor of the primitive meshes.

## v0.1.0 - 2026-11-26

The first release. It is the engine as it stands now, written in Haxe on top of a native C++ core, with SDL2 on PC and native backends on the consoles.

### Platforms
- PC on Linux and Windows (MinGW cross builds and MSVC), the Web, Android (an engine library packaged as an APK), Nintendo Switch, 3DS and DS, PS Vita and Casio fx-CG50, each with its own renderer, input and filesystem.
- The 3DS has two screens and touch; the DS has its bottom screen and touchscreen, display lists and streamed music; the fx-CG50 has a cached frame, fonts and textures through gint.
- Per-platform display, icons, package text (3DS, DS), Vita Live Area, `pic0` boot splash and float precision, all read from `project.fried`, with the platforms a project builds for declared there too.
- Assets are converted for each platform through import sidecars when building.
- The engine is a static library used as a submodule.

### Core
- Application, windows (several, with a limit per platform, position and move event), events, frame pacing, unscaled time, `Time.timeScale` and a suspended game that can step a frame.
- Input: keyboard, mouse, gamepad, touch, a native event queue, accept and cancel buttons per platform and Unity-like input actions declared in `project.fried` and read by name.
- Logging with the call position and to a file, native error capturing, JSON save data and a writable user data path.
- Filesystem with engine and game assets, runtime asset resolution, texture, font and sound caching and a project class built from `project.fried`.
- A debug overlay and `Bootstrap` as the game's entry.

### Scenes and nodes
- A tree of nodes loaded from scene files, with serialization, object references and ids, scenes that instance other scenes, `PackedScene`, a `SceneManager` and autoload scenes or node classes that outlive scene changes.
- 2D nodes: `Sprite`, `Camera`, `Collider`, `KinematicBody`, `Label`, `Button`, `TextureRect`, `CanvasLayer` and controls laid out against their parent with a `RectTransform` (anchors, pivot, offsets and stretch).
- Touch controls: `TouchButton` and `VirtualJoystick`, which hold input actions, with a choice of where a game shows them.
- Layers with deferred management and events.
- 3D: `Node3D`, `Camera3D` with a far plane and `MeshInstance` with built-in shapes and `DirectionalLight`, drawn with OpenGL on PC, OpenGL ES on the Switch and Vita, citro3d on the 3DS, the DS 3D engine and GXM on the Vita, with a software fallback.
- Physics: raycasts, colliders and kinematic bodies moved in a fixed step, with overlaps tested in fixed point and found through a spatial grid.

### Rendering and text
- A renderer and textures with a draw queue by priority, transforms, color, filters and downscaling, and one draw call for a frame's sprites and rectangles.
- Display modes: native, pixel, fixed height and expand, with a logical display scaled by each renderer, optional linear filtering and vsync read from the project.
- Fonts rasterized at the on-screen scale, glyph and text atlases, line packing, breaking text at a maximum width and the Nunito Sans font.
- A software renderer that only redraws what changes.

### Editor support
- Play mode with the game running inside the editor, keys and mouse sent to it, a preview through the game's cameras, running node values and frame pacing.
- Reporting each node's bounds, origin and camera view to the editor, a layout pass before every draw and the project's design size.
- Renderer pixel readback and an editor frame hook.

### Tooling
- Builds with hxcpp (including its `EReg` regexp) and full Haxe dead code elimination, with dependencies cached in a local path.
- A Sandbox that exercises the engine on every platform.
- Documentation site on GitHub Pages with an API reference, platform feature table and project file reference, published with GitHub Actions.
- MIT license.

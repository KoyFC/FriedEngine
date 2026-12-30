# LDtk levels

Levels made in [LDtk](https://ldtk.io/) become scenes when the game is built. The asset import tool (`tools/fried_import`) reads every `.ldtk` file under `assets/scenes/`, in any folder below it, and writes one compiled scene for each level, named as the level's identifier: the level `Cave` is `scenes/Cave.fscene`, wherever the project is, and is a scene like any other [scene file](scene-files.md) (see [Using a level](#using-a-level)). The `.ldtk` files, the `.ldtkl` files of a project that saves its levels separately and the sidecar are not shipped. Copies in a folder named `backups`, which is where LDtk keeps them, are ignored (a project that keeps its backups elsewhere under `assets/scenes/`, with LDtk's custom backup path, has its copies converted and fails on the repeated levels), and a `.ldtk` outside `assets/scenes/` is not converted, which the tool says.

The converter is `native/ldtk/`, which takes text in and gives scenes, warnings and errors out, and reads other files through an interface the caller implements. Every project is converted on every build and a scene is written only when it changes, so a change of the project, a level file, the sidecar, a prefab or the modules of a platform arrives with the next build, and the scene of a level that is gone is removed.

The JSON format versions read are 1.5 and, with a warning, later 1.x ones. A project with several worlds gives the levels of all of them.

## Using a level

A level's name is a scene name. `SceneManager.load("Cave")` loads it, `startScene` and `autoload` in `project.fried` take it, a scene file instances it with `{id: cave, instance: Cave, transform: {x: 320}}`, and code does with `Prefab.load("Cave").instantiate()`. A game with no `startScene` still opens with the first scene file, not with a level.

A level on its own has no camera, so it is drawn with its top left corner at that of the screen, one level pixel to one of the view. A game that wants to frame it, or to put an interface over it, instances it in a scene file with a camera, as the sandbox's `sandbox_ldtk` does:

```yaml
version: 3
name: Sandbox LDtk
camera: camera
objects:
  - id: ldtk-root
    children:
      - id: camera
        transform: {type: Transform2D, x: 64, y: 40}
        components:
          - {type: Camera, zoom: 5}
      - {id: level, instance: Ldtk_Meadow}
```

The objects of a level, its entities among them, belong to the instance (see [Instancing a scene](scene-files.md#instancing-a-scene)): code reaches them from the components they carry, such as an entity's own `start()`, or with the instance's `getById()` and the `iid` LDtk gave each.

The scenes a level needs are found while the game compiles: the macros read the name of every level and whether the sidecar has `solid` layers, so `Tilemap`, `Transform2D` and `Collider2D` are in a game that only its levels use them in (with `physics2d` off, `Collider2D` is left out as from any scene). The types of an entity's prefab are those of its scene file. A level added or renamed can be loaded by its name from the next compilation of the Haxe code.

## What the editor shows

The editor's player reads the project's own `assets/`, so it converts the levels itself, with the same converter as `fried_import`, each time a scene names one. A change of a `.ldtk`, a level file, the sidecar or a prefab is picked up the way a change of a scene or a prefab is: at the next load. Warnings and errors go to the player's log, and a project with errors gives none of its levels. An instance of a level in the open scene is shown as the one object it is.

A level is never written back. Nothing in the player writes a scene or a project file, so what is changed in a level on screen stays in memory; a level is changed in LDtk. A scene file cannot take the name of a level, which the build refuses.

## The scene of a level

A scene has one root object, so a level can also be [instanced](scene-files.md#instancing-a-scene) as a prefab. The root has the level's name and is at the origin, not at the level's place in the world, which a game that lays levels side by side has to set itself. The objects below it are in the order of the layers, the bottom one first.

| In LDtk | In the scene |
|---|---|
| Tiles layer, AutoLayer layer, IntGrid layer with auto tiles | An object with a [`Tilemap`](tilemaps.md), named as the layer |
| Flip bits of a tile (`f`: 1 is X, 2 is Y) | `Tilemap.FLIP_X` and `FLIP_Y` in the cell |
| Tiles stacked in one cell | One more `Tilemap` for each height, `Ground`, `Ground 2`, `Ground 3` |
| Layer offset | The position of the object |
| Tileset spacing and padding | `spacing` and `margin` |
| IntGrid values named in the sidecar | One object with a `Collider2D` for each rectangle that covers them |
| Entity | An instance of the scene file of the same name |
| Entity field | The field of that name in the component of the root named as the entity |

A `Tilemap`'s cells are the size of its tiles, so a layer whose grid is another size is converted too: smaller tiles than the grid leave empty cells between them, and larger ones that overlap go to further tilemaps, one for each link of a chain of them. A row of 16 px tiles on an 8 px grid, each overlapping the one before, takes as many tilemaps as it has tiles, and more than 8 is warned about. Each tile is drawn where LDtk records it; the tile pivot of a layer is not applied to that position.

Tiles that do not sit on the grid, as an auto-layer rule with an offset places them, or that lie outside the level, are kept: they go to a `Tilemap` of their own offset, sized to hold them, drawn in the order LDtk draws them.

### Draw priority

Entities draw at the priority their prefab has, which is 0 unless it says otherwise. The tilemaps of the layers under the topmost Entities layer that has entities get the priorities -1, -2 and so on downward from it, and those above it 1, 2 and so on upward, so what LDtk shows over the entities is drawn over them. A level with no entities has only negative priorities. With several Entities layers, only the topmost one orders the tiles: the entities of a lower layer are not drawn under the tiles between them.

### Hidden layers

A layer that is hidden, or whose opacity is 0, gives no tilemaps and no entities, as in the pictures LDtk exports. Its IntGrid values still give colliders when the sidecar names them, so a collision layer can stay hidden in the editor. Partial opacity of a layer or a tile is not supported, since a `Tilemap` has no tint: it is drawn opaque, with a warning.

## The sidecar

`<file>.ldtk.import`, next to the project, in [YAML](../reference/yaml.md). Both keys are optional.

```yaml
solid:
  Walls: {values: [1, water], collisionLayer: 2}
entities:
  Player: {prefab: hero, component: Hero}
```

`solid` names IntGrid layers. `values` lists what stops things, by number or by the identifier LDtk defines for the value, and `collisionLayer` is that of the colliders, 1 by default. The values of one layer are covered together by the rectangles a greedy pass finds, the way a solid [`Tilemap`](tilemaps.md#solid-tiles) covers its cells.

`entities` changes, for an entity, the scene it instances (`prefab`) and the component its fields go to (`component`), both of which are the entity's identifier otherwise. Names are compared as written, so an entity `Player` and a file `player.scene.yaml` need `{prefab: player}`.

A layer, value or entity that the project does not define is an error that lists the ones it does.

## Entities

An entity instances `scenes/<name>.scene.yaml` or `.scene.json`, a file directly in `assets/scenes/`. **The origin of the prefab's root is put at the top left corner of the entity's box**, whatever the entity's pivot: the position LDtk stores, less the pivot times the size of the instance, plus the offset of the layer. Sprites, colliders and tilemaps start at their object's origin, so a prefab drawn from there covers the box LDtk shows. A resized entity changes where that corner is and nothing else: the size is not given to the prefab.

The root of the prefab has a `Transform2D`, or none, in which case it gets one. A root with a `RectTransform` or a `Transform3D`, or that is itself an instance, cannot be placed.

### Fields

A field goes to the component of the prefab's root whose `type` is the entity's identifier, or the sidecar's `component`. The names are compared exactly. **A field the component does not have is ignored when the scene loads, without a message**, and a value of the wrong type for the field fails there.

| LDtk type | Written as |
|---|---|
| Int, Float, Bool | A number or `true`/`false` |
| String, Multilines, Enum | Text, an enum value by its name |
| Color | `{r, g, b, a}` |
| FilePath | `{root: game, path}`, the form of a `Texture` field. A `String` field does not accept it |

A field with no value is left out, so the prefab's value stays. Arrays, `Point`, `Tile` and `EntityRef` fields are not supported, nor is a field named `type`.

## Tilesets

The path LDtk stores is relative to the project, and must lead to a picture inside `assets/`, which the scene names as `{root: game, path}`. Its [import settings](../reference/import-settings.md) apply as to any picture, and pixel art wants the `nearest` filter (see [Tilemaps](tilemaps.md#the-picture)). The number of tiles in a row is the one `Tilemap` works out from the width LDtk records for the picture, and the tile of each cell comes from where LDtk says it is in the picture, so a width that is not a whole number of tiles does not shift them.

## Limits

- A tileset has at most 16383 tiles.
- A tileset that is LDtk's internal icons has no file and its layers are left out.
- Parallax, the background color and image of a level, level fields and entity sizes are not converted.
- With the `physics2d` module off on a platform, the colliders are left out of its levels, with the notice other scenes get. The objects stay.

## Messages

`fried_import` puts the path of the project before each line. Errors stop the build. A warning repeated for one cause is printed once, naming the first level and layer or entity, followed by how many more there are, and the tiles of one cause are counted together.

Errors:

- A level identifier that cannot be a file name, that two levels share, in one project or two, or that is also a scene file of `assets/scenes/`.
- A project that is not JSON or has no `jsonVersion`, a version that is not 1.5 or later 1.x, or a field the converter needs that is missing.
- A level file that cannot be read.
- A tileset of more than 16383 tiles.
- An invalid sidecar: not a map, an unknown key, layer, value or entity.
- A prefab that cannot be read.

Warnings:

- A version newer than 1.5.
- A layer left out: no tileset, a tileset with no picture or with LDtk's icons, a picture outside `assets/` or missing.
- A layer of large tiles that takes more than 8 tilemaps.
- Tiles left out because they are not a whole tile of the picture, and partial opacity of a layer, of tiles or of a layer of entities.
- An entity left out: no scene file of its name, or a root that cannot be placed.
- Fields left out: the prefab's root has no such component, a type that is not supported, a file outside `assets/`.
- A project outside `assets/scenes/`.

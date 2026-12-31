# 3D navigation

The `navigation3d` [module](modules.md) finds paths over a navigation mesh made from the static 3D colliders of a scene. It is off unless a project chooses `recast`, which needs `physics3d`. It has the native part and the bake; the components `NavigationMesh3D` and `NavigationAgent3D` have no Haxe classes yet.

## Native part

`native/modules/recast/navigation_world.h` loads the bytes of a `.navmesh` file and answers three questions about it: the straight path between two points, the closest point of the mesh and whether a straight walk meets an edge. A path whose target cannot be reached ends as close to it as the mesh allows and is marked partial. A game links only Detour, which does that; `navigation_stub.cpp` stands in on the platforms without the backend.

## Bake

`native/modules/recast/navmesh_bake.h` takes shapes (box, sphere, capsule or cylinder, fitted in a box as Jolt fits them, placed by a 3x4 matrix) and settings, and writes a `.navmesh`: a header with a magic, a format version and a checksum, then one Detour tile with 32 bit polygon references, which 32 and 64 bit machines read alike. The same input gives the same bytes. Recast rasterizes surfaces only, so each shape is filled from its lowest surface to its highest, which keeps floor from appearing inside solids.

One mesh is one tile: at most 4000000 cells and 65534 vertices. A level beyond that is refused; a larger `cellSize` makes it smaller.

## Bake at import time

With `recast` on a platform, `fried_import` writes `scenes/<name>.navmesh` beside the `.fscene` of every scene that holds a `NavigationMesh3D`, its own or one of a scene it instances. Only the first one of a scene counts.

| Field | Default |
|---|---|
| `agentRadius` | 0.4 |
| `agentHeight` | 1.8 |
| `maxClimb` | 0.3 |
| `maxSlope` | 45 |
| `cellSize` | 0.2 |
| `cellHeight` | 0.1 |
| `collisionMask` | 1 |

What is baked is every `Collider3D` that is enabled, is not a trigger, has its `collisionLayer` in `collisionMask` and is under no `Body3D` or a `Static` one, placed as the platform's `physics3d` backend places it: Jolt takes the turn and the shape, and gives nothing to a collider under a body that is not the body's shape; the built-in backend takes axis aligned boxes. LDtk levels add nothing.

Walkable patches under 64 cells once shrunk by agentRadius are dropped, about 2.5 square meters at the defaults, so a very small platform counts as no floor.

The scene is read every time, and the file written when what it is baked from changed. A scene with no floor gets a warning and no file, and a level too large for its cells fails the import. Recast is downloaded and built into the tool only when the project uses it.

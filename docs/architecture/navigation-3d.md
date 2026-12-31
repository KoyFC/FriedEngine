# 3D navigation

The `navigation3d` [module](modules.md) finds paths over a navigation mesh made from the static 3D colliders of a scene. It is off unless a project chooses `recast`, which needs `physics3d`.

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

## In a game

`NavigationMesh3D` goes on any object of the scene it covers, usually the root, with the fields above. A scene has one: the first in the order of the file. When it starts it loads the `.navmesh` named after the scene file that was loaded, so a mesh inside an instanced scene uses the file of the scene that instances it, and an additively loaded scene uses its own. It frees it when it leaves the scene. Without the file it warns once and every query finds nothing. A scene made with `Prefab.instantiate` alone has no file of its own.

`Navigation3D` answers for a scene. Points are arrays of x, y and z, and results are written into the caller's arrays.

```haxe
var path:Array<Float> = [];
var isPartial = Navigation3D.findPath(scene, [x, y, z], [toX, toY, toZ], path);
Navigation3D.nearestPoint(scene, point, out);
var isBlocked = Navigation3D.raycast(scene, from, to, out);
```

`NavigationAgent3D` has a `speed`, a `stoppingDistance`, `setDestination(x, y, z)`, `stop()`, `hasPath` and `isPathPartial`. `hasPath` stays false when there is no path, which includes a destination set before the mesh has loaded: set it from `update` rather than `start`. Points of the path count as reached within 5 cm, horizontally, and the agent stops within `stoppingDistance` plus that of the end.

With a `Body3D` on its object the agent sets the horizontal velocity and leaves the vertical one to physics:

- Use a `Dynamic` body with `fixedRotation` on ramps. A `Kinematic` one has no gravity, so what pushes it up a ramp is never undone.
- A body does not step up. A mesh with a larger `maxClimb` than the body can roll over, a few centimeters for a capsule, sends it against edges such as the side of a ramp, where it stays with `hasPath` true. Lower `maxClimb`.
- The built-in physics backend collides with unturned boxes, so ramps are not ramps there, and `agentRadius` has to cover the corners of the agent's box, 1.42 times its half width.

Without a body it moves the `Transform3D` in the world and keeps the height above the floor it had when the path was found. Agents do not avoid each other.

## Editor's player

It reads no `.navmesh`: a mesh bakes from the colliders of the scene when it starts, by the rules of the import and into the same bytes (`NavigationSources` is the Haxe side of `tools/fried_import/navigation_bake.cpp`, and they change together). It keeps the result while the scene is the same.

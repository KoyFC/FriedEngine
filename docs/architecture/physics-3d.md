# 3D physics

3D physics has one set of components, `Body3D` and `Collider3D`, and a project chooses what runs them for each platform with the `physics3d` [module](modules.md): `kinematic`, the default, which every platform has, or `jolt`, [Jolt Physics](https://github.com/jrouwe/JoltPhysics) 5.7 built from source by `cmake/Jolt.cmake` (downloaded once and checked against a SHA-256) for the platforms that can afford it. A scene does not change with the choice. It is the same arrangement as [2D physics with Box2D](physics-2d-box2d.md).

Units are meters, degrees for the angles the components show, and the engine's axes: y up, z forward.

## Components

`Collider3D` is a box of `sizeX`, `sizeY` and `sizeZ` centered at the object's position plus `centerX`, `centerY` and `centerZ`, with a `shape` inside it: `Box`, `Sphere`, `Capsule` or `Cylinder`. A sphere is as wide as the shortest side of the box, and a capsule and a cylinder stand upright, as tall as `sizeY` and as wide as the shorter of `sizeX` and `sizeZ`. Without a `Body3D` a collider is a static solid, made where it is when it starts: it does not follow its object, so a solid that moves needs a `Kinematic` body.

`Body3D` has a `bodyType` and a velocity in meters a second:

| `bodyType` | What it does |
|---|---|
| `Static` | Does not move, whatever its velocity. |
| `Kinematic` (default) | Moves by its velocity and is stopped by the solids it meets, sliding along them. Gravity does not pull it and it does not turn. |
| `Dynamic` | Gravity pulls it, and it is stopped by what it meets. |

A body has one collider, the one on its object or on its first child. `gravityScale`, `applyForce` and `applyImpulse` work on both backends. A body whose collider is a trigger is never stopped and sees everything its mask names. On the `kinematic` backend velocity and gravity are world amounts whatever turns or scales the parents, as in 2D: under such a parent the body keeps its own place in the world, two boxes into each other only by rounding are touching, and an axis a parent has scaled to nothing keeps the object's value. A collider's box never turns.

## What changes with the backend

| | `kinematic` | `jolt` |
|---|---|---|
| Shapes | Every shape is its box | Box, sphere, capsule and cylinder |
| `Dynamic` | Gravity and sliding contact, no rotation, bounce or friction | Rigid bodies: rotation, restitution, friction, stacking |
| `isBlockedX`, `isBlockedY`, `isBlockedZ` | Set by the last step | Not set |
| `contacts` | What stopped the body, then the triggers it overlaps | What touches it, triggers included |
| Rotation | The object is never turned | The object turns with the body |

`density`, `friction`, `restitution`, `angularVelocityX`, `angularVelocityY`, `angularVelocityZ`, `fixedRotation`, `bullet` and `shape` are only used by Jolt. They are listed in `unsupportedFields` of the kinematic backend in `modules.json`, and the editor shows them greyed on the platforms that do not use them.

A kinematic body is made a dynamic one in Jolt that gravity does not pull and that only moves, since a Jolt kinematic body would go through static colliders.

A body goes to Jolt at its object's world position and rotation and comes back through the position, rotation and scale of its parents, so a parent the game moves or turns carries the bodies under it. Shapes are only made with their collider: a solid with no `Body3D` stays where it was made and a new scale leaves every shape its size. A collider on a child of a body is placed in the body's frame, but the child's own turn relative to the body is not given to the shape. Under a parent scale of 0 on an axis the object keeps its own value there, a solid with no `Body3D` gets no shape, and the shape of a body is 1 mm thick on that axis.

## The step and layers

`physics3d.gravity` in `project.fried` is in meters a second squared, `[0, -9.81, 0]` by default. In each fixed step the scene gives the world what the game changed, steps it once, collects the contacts and writes positions and rotation back to the `Transform3D`. Jolt runs on one thread and without fused multiply-adds, so a step is repeatable.

Layers and masks work as in 2D, but Jolt keeps 16 bits of each: layers above the sixteenth are ignored by it. A static trigger is a kinematic sensor in Jolt, so it also sees bodies that are asleep.

`Physics3D.raycast`, `overlapPoint`, `overlapBox`, `overlapBoxAll` and `overlapCollider` ask whichever world the scene has. A box is given by its center and size. A ray passes through triggers on Jolt, and the kinematic backend finds them.

## Native layer

`native/modules/jolt` is a plain C API over handles, in meters and radians, with a fixed buffer for events. A collider is a body of the world, and `jolt_stub.cpp` has the same functions and does nothing, for the platforms that do not use the module.

## Jolt on the consoles

Jolt looks for the system it is built for in `Jolt/Core/Core.h` and stops with `Unknown platform` on the Switch, the 3DS and the Vita, whose compilers define none of them. It has a hook for that: with `JPH_PLATFORM_BLUE` defined it includes a `Jolt/Core/PlatformBlue.h` that the platform supplies, and `cmake/jolt/Jolt/Core/PlatformBlue.h` is the engine's. The engine steps the physics on one thread, with `JobSystemSingleThreaded`, so the header gives Jolt locks, semaphores and a read-write lock that do nothing, a tick counter from `std::chrono`, and `JobSystemThreadPool.cpp` and `JobSystemWithBarrier.cpp` are left out of the build. The 3DS's and the Vita's compilers make `uint32_t` a `long` and `size_t` an `int`, where Jolt takes them for one type, so the header also adds `min` and `max` for two integers of the same size and signedness. The C libraries of the Switch, the 3DS and the Vita have no `posix_memalign`, which Jolt's aligned allocation calls, so `jolt_world.cpp` defines one with `memalign`, and the Vita's Jolt is not built as position independent code, whose relocations `vita-elf-create` cannot read.

With that the sandbox builds with `physics3d: jolt` for the Switch, the 3DS and the Vita, and the DS and the fx-CG50 use the kinematic backend. None of the three has been run: the Switch's and the Vita's builds link and the 3DS's builds, and what a step costs with a world of a few hundred bodies on a 3DS's 268 MHz and on a Vita is still to be measured, like Box2D's.

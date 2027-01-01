# 3D roadmap

Software 3D in Haxe, drawn with `fillTriangles()`, or meshes drawn by the renderer's own GPU where it has a backend for them. See the [3D page of the architecture](../architecture/3d.md) for how it works. Its [limitations](../architecture/3d.md#limitations) are listed there too.

## Later

- Smooth shading, with normals in a mesh and in the files that have them, then a toon material and shaders of a game, as [designed here](toon-and-shaders.md)
- Point lights, vertex colors
- A material for each surface of a model that an object can replace, and not only all of them
- Parenting a mesh under another mesh, and keeping the nodes of a glTF scene as objects

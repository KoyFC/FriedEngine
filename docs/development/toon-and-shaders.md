# Toon material and shaders

This is a design, and none of it is built. It covers smooth normals, a toon material that works on every platform, the interface behind which the shader compilers sit, and the shaders a game writes itself. How meshes are drawn today is on the [3D page](../architecture/3d.md), and what a material is today is on [Meshes, materials and models](../architecture/meshes.md).

## Goals

- A toon look on every platform that draws meshes, chosen with a material and no shader code.
- No shader compiled on the Vita, so that a player does not need `libshacccg.suprx`.
- A Vita shader compiler that can be replaced without touching the engine or the games.
- Later, shaders written by a game, with a standard material where a platform cannot run them.

The toon look is a material of the engine and not a shader of a game, because the DS and the fx-CG50 have no shaders and can still draw it.

Left out: custom shaders for sprites, post-processing, and compute, geometry and tessellation shaders.

## Smooth normals

Every face is shaded flat today: a mesh has no normals, the importer does not read a model's, and each backend works out one for each triangle. A toon band would then follow the triangles. Smooth normals come first, and are useful without the toon material.

**In a mesh.** `Surface` takes an optional `normals`, three numbers for each vertex. A surface without them is shaded flat.

**In a material.** `StandardMaterial3D` gets `isSmooth`, off by default, so that the scenes that exist look the same after models have normals. The toon material uses the normals whenever there are any.

**In the primitives.** `SphereMesh`, `CapsuleMesh`, `TorusMesh` and the side of `CylinderMesh` have smooth normals. `BoxMesh`, `PrismMesh`, `PlaneMesh` and the caps have the normal of their face.

**In model files.** `FRMS` goes to version 2, where bit 2 of a surface's flags says that `f32` x, y, z normals follow the texture coordinates. The reader refuses any version but its own, and the assets are converted again by the build, so version 1 is not kept. The importer:

- mirrors x, as it does for positions
- turns the normals of a glTF node by the inverse transpose of its transform, and normalizes them
- splits an OBJ vertex that is used with more than one normal
- writes no normals for a file that has none, which leaves it flat

**In the backends.** `fried_mesh_create()` takes the normals, or null. `expandInto()` in `mesh_geometry.h` copies a corner's normal where there is one, and works out the face's where there is not. The vertices of PC, the Switch, Android, the Vita and the 3DS already have room for a normal at each corner, so they do not grow. The DS packs a normal for each face, and would pack one for each corner, which makes its command lists longer. Two triangles become a quad there only if the normals of the corners they share are equal.

The CPU path keeps one color for each triangle, so it stays flat.

## The toon material

`ToonMaterial3D` extends `StandardMaterial3D`, with these fields:

| Field | Default | What it does |
|---|---|---|
| `shadeColor` | a mid gray | Multiplies the albedo where there is no light |
| `bands` | 2 | How many tones there are between shade and light |
| `threshold` | 0.5 | How much light a face needs to leave the shade |
| `softness` | 0 | How wide the change between two tones is |
| `outlineWidth` | 0 | How thick the outline is, in units of the mesh. 0 draws none |
| `outlineColor` | black | |

### One formula

The pixel is the same on every platform:

```text
light = max(-(normal . lightDirection), 0)
pixel = albedoColor * albedoTexture * ramp[light]
```

The ramp is 32 colors, made from `shadeColor`, `bands`, `threshold` and `softness`, that go from the shade to white. It has 32 because that is what the DS's table holds, so every platform changes tone at the same light. It is a multiplication alone because that is what the DS and the 3DS can do.

The ambient light of the scene is not used: `shadeColor` is its counterpart. A scene with no light draws the last color of the ramp, as it leaves the other meshes unlit.

### On a model

A model read from a file gives each surface a `StandardMaterial3D` with its own color and image, and `materialOverride` replaces it whole. A toon override would lose the images of a model, which is the main use of it.

So a material gets `keepsSurfaceAlbedo`. When it is on and the material is an override, its color multiplies the surface's, and its image is used only if it has one. It is off in `StandardMaterial3D`, which keeps what an override does today, and on in `ToonMaterial3D`. One toon material then turns a whole model into toon and keeps its textures.

Making toon a mode of the standard material was the alternative, and would still need an override for each surface. Overrides for each surface are in the [roadmap](3d-roadmap.md), and can be added to this later.

### On each platform

| Platform | Bands | Outline |
|---|---|---|
| PC, Switch, Android | A fragment shader reads the ramp from a texture | Hull |
| Vita | The same, in Cg | Hull |
| 3DS | One of the two ways below | Hull |
| DS | The GPU's toon mode | The GPU's edge marking, if it can share the screen with the 2D |
| Web, fx-CG50, and wherever the CPU draws the triangles | `MeshPass` reads the ramp once for each triangle | None |

**3DS.** The GPU has no fragment shaders, and there are two ways:

- The vertex shader works out the light and hands it over as a texture coordinate into the ramp, and the texture environment multiplies the ramp, the image and the color. It adds little to `mesh_citro.v.pica`, and the light is interpolated between the corners.
- The GPU's fragment lighting works out the light at each pixel and passes it through a lookup table. devkitPro's `graphics/gpu/toon_shading` example does this. The edge of a band is cleaner on a model with few polygons, but the vertex shader has to give a quaternion in place of a normal, and the table holds one number and not a color, so `shadeColor` has to be mixed in by the texture environment.

Both are tried in the 3DS phase, and the first is kept unless the second looks clearly better.

**DS.** In toon mode the red of the lit vertex color is an index into a table of 32 colors, which replaces the vertex color and is then multiplied by the texture. That fits the formula, with these limits:

- There is one table for the frame. Every toon material shares the ramp of the first one drawn, and the engine warns once when another asks for a different one.
- The vertex color only carries the light, so the diffuse color is white and there is no emission. A surface with no image gets its `albedoColor` from a small texture of that color. A surface with an image needs a tinted copy of it, or of its palette.
- Edge marking is one pixel wide, so `outlineWidth` only turns it on, and there are eight colors, chosen by the high bits of the polygon ID. It draws an edge where the ID next to it is different and farther away. Every opaque polygon has the ID 0 today, in 2D and 3D, so toon meshes would take IDs of their own. A sprite in front of a toon mesh would get an edge too, which has to be looked at before it is used.

### The outline

The hull is the mesh drawn a second time, moved out along its normals and with its front faces culled, in one color. It costs as many polygons again.

A mesh with hard edges has several normals at one point, and its hull would open there. So the hull uses normals of its own, averaged over the corners that share a position, which are made only for a mesh that is drawn with an outline.

## How a material reaches a backend

`fried_mesh_create()` takes a color for each triangle and a texture for each surface, and nothing else. The color is part of the vertices, so changing a material makes the mesh's copy again.

A backend would also take, for each surface, a shading mode (flat, smooth or toon) and the values of the material:

```cpp
enum FriedShading
{
    FRIED_SHADING_FLAT,
    FRIED_SHADING_SMOOTH,
    FRIED_SHADING_TOON
};

void fried_mesh_set_material(int meshId, int surface, int shading, const int *ramp, fried_real outlineWidth, int outlineColor);
```

- `ramp` is the 32 ARGB colors, or null where the mode has none, so no backend knows what a band is.
- A run of surfaces is drawn at once if they share the texture and the material, where today they only share the texture.
- `Material.version` goes on meaning that the copy is made again. A second counter, `valuesVersion`, means that only `fried_mesh_set_material()` is called, which is what a change to the ramp or the outline costs. Turning the outline on for the first time makes the copy again, for the hull's normals.
- The draw queue runs at the end of the frame, so a value changed twice in a frame draws with the last one.

A backend that does not know a mode draws it flat, so each platform can get toon at its own time.

## The compiler interface

A shader is compiled while the game is built, and the game receives a finished program and does not know what made it. The tool is `tools/fried_shader`, a program for the computer that builds, as `fried_import` is. Inside it each compiler is an adapter:

```cpp
struct ShaderRequest
{
    std::string m_source;
    std::string m_path;
    ShaderStage m_stage;
    std::string m_entry;
    std::vector<std::string> m_defines;
};

struct ShaderResult
{
    std::vector<uint8_t> m_program;
    std::vector<ShaderParameter> m_parameters;
    std::vector<ShaderMessage> m_messages;
};

class ShaderCompiler
{
public:
    virtual ~ShaderCompiler() = default;
    virtual std::string name() const = 0;
    virtual std::string version() const = 0;
    virtual ShaderLanguage language() const = 0;
    virtual ShaderResult compile(const ShaderRequest &request) = 0;
};
```

- **Names are kept.** `mesh_gxm.cpp` finds attributes and uniforms by name, so a compiler that renames them cannot be used, or its adapter has to map them back.
- **Messages have a file and a line**, and an error stops the build.
- **The cache** is keyed by the source, what it includes, the stage, the entry, the defines, and the name and version of the compiler, so changing the compiler compiles everything again.
- **The choice** is a CMake option, `FRIED_VITA_SHADER_COMPILER`, which is `vcg` by default.
- **The version is pinned** to a commit, and the compiler is built for the computer with the rest of the tools.

### Compilers for the Vita

None of these has been run for this design. What each can do is what its own page says.

| Compiler | Reads | Needs Sony's module | Notes |
|---|---|---|---|
| [`vcg`](https://github.com/Code-Grub/VitaGX) | Cg | No | zlib license, C99. Its page says 279 of 281 shaders of ports compile and behave as their source, and that it is tested on a console |
| [vita-shaderc](https://github.com/nas-t/vita-shaderc) | GLSL, SPIR-V | No | MIT license. Lists a case, a texture behind a branch with a discard, that can hang the GPU |
| [Vita3K-Shacc](https://github.com/shoui520/Vita3K-Shacc) | Cg | Yes, on the computer that builds | GPL 2, so it would be run and not linked. Sony's compiler in an emulator |

`vcg` is the first choice, because the two shaders in `mesh_gxm.cpp` are Cg already and its page lists what they use. It and vita-shaderc were published in December 2026, by one author each. That is the reason for the interface, and for keeping Vita3K-Shacc as the way out.

### Checking a compiler

`tools/shader-cases` holds the shaders of the engine and small ones for what a game's would use: a discard, an array of uniforms, a texture read at a computed coordinate, and one with an error. A compiler passes when they compile, when the parameters have the expected names and types, when the same source gives the same bytes, and when the error names its line. That does not show that the picture is right, which needs a Vita or an emulator.

### The engine's own shaders

Their sources stay written by hand for each GPU: GLSL, Cg and PICA200 assembly. They are few and short, and it means the toon material does not wait for a translator. GLSL is still given to the driver as text, since GL has no program format that works everywhere, and the 3DS goes on using picasso through its CMake function.

Once `vcg` has drawn the meshes correctly on a Vita, the compiler stub and the loading of `libshacccg.suprx` are removed.

## Shaders of a game

This is the last phase, and the least certain. A `.shader` file has the properties, the state of the GPU and the HLSL code. The layout follows Unity's, but it is a format of its own, and a shader made for Unity does not work in it. `.hlsl` files hold code that several shaders include.

```text
Shader "Game/Dissolve"
{
    Properties
    {
        _MainTex ("Image", 2D) = "white"
        _Amount ("Amount", Range(0, 1)) = 0
    }
    Cull Back
    ZWrite On

    HLSLPROGRAM
    #pragma vertex vert
    #pragma fragment frag
    #include "fried.hlsl"
    ENDHLSL
}
```

`ShaderMaterial` names the file and holds the values of its properties. Its `fallback` is another material, a `ToonMaterial3D` for example, and is a white `StandardMaterial3D` if it is not set.

- **The module** is `shaders`, with `standard`, the default everywhere, and `custom`, on PC, Switch, Android and Vita, and on the web when it has a WebGL backend. A root choice already goes back to the default where it does not run.
- **The fallback is not the module's.** The manifest leaves out the components a platform lacks, and a material is a resource. `ShaderMaterial` therefore exists on every platform, and draws its `fallback` where `custom` is not in use.
- **The common level** is GLSL ES 2.0, which is close to shader model 3.
- **The 3DS** uses the fallback. A block that describes its six texture environment stages can be added later. [CitroGX](https://github.com/EstebanPdN/CitroGX) is a good model for one, as it refuses at compile time what the GPU cannot do. It is not a replacement for the renderer: it drives the GPU itself, where the engine uses citro2d and citro3d, and it only presents the top screen.

The plan for the translation is HLSL to SPIR-V with glslang, and then to GLSL with SPIRV-Cross. The Vita would take the HLSL as Cg through `vcg`, with macros in `fried.hlsl` for what the two spell differently, or the SPIR-V through vita-shaderc. Neither has been tried.

## Phases

Each one can be released alone.

| | What | Done when |
|---|---|---|
| 1 | Smooth normals in meshes, primitives, the importer and every backend | A sphere and a glTF model are smooth with `isSmooth` on, and the existing scenes draw the same pixels as before |
| 2 | `ToonMaterial3D` on PC and the CPU path, with the outline | A sandbox scene shows a textured model in toon with one override, and the triangles path shows the same tones face by face |
| 3 | Toon on the 3DS and the DS | The same scene in Azahar and melonDS, and the way to light the 3DS and the DS's edges decided |
| 4 | `fried_shader` with `vcg`, and toon on the Vita | The scene is drawn on a Vita without `libshacccg.suprx` |
| 5 | `ShaderMaterial` and the `shaders` module | One `.shader` is drawn on PC and the Vita, and falls back on the DS |

The Switch and Android use the backend of phase 2, and have to be run to say that they work. Phase 4 does not need phase 3, and can go first. The WebGL backend is a piece of work of its own, and the web draws toon through the CPU path until then.

## Open questions

- **Does `vcg` compile the engine's two shaders, and do they draw the right picture?** It is the first thing to do in phase 4, and can be done at any time before it.
- **The Vita's mesh path** has to be run on a console before its compiler is changed, or a wrong picture could come from either. The [3D page](../architecture/3d.md) says that it has only been compiled.
- **The time a longer command list takes on the DS** with a normal for each corner. The [measurements](ds-3d-measurements.md) are the base to compare with.
- **How the DS tints a texture**, by its palette or by a copy, and the memory that takes.
- **Whether edge marking can be used on the DS** with sprites on the same screen. If not, the DS has no outline.
- **What the editor needs** to show the ramp and the properties of a `.shader`, which has not been looked at.

# Third-party art

Third-party art in `assets/` is **CC0** (public domain: free to use, change and
redistribute, no attribution required), listed here anyway with thanks, **except the 0 A.D.
models in `assets/models/0ad/`, which are CC-BY-SA 3.0** (attribution required; changed
versions must stay CC-BY-SA): see their section below.

## Terrain textures (`assets/textures/terrain/`), from [Poly Haven](https://polyhaven.com) (CC0)

| File | Poly Haven asset |
|---|---|
| `grass.jpg` | [Leafy Grass](https://polyhaven.com/a/leafy_grass) (1K diffuse) |
| `grass2.jpg` | [Grass Ground](https://polyhaven.com/a/grass_ground) (1K diffuse) |
| `meadow.jpg` | [Aerial Grass Rock](https://polyhaven.com/a/aerial_grass_rock) (1K diffuse) |
| `dry.jpg` | [Withered Grass](https://polyhaven.com/a/withered_grass) (1K diffuse) |
| `dirt.jpg` | [Brown Mud Dry](https://polyhaven.com/a/brown_mud_dry) (1K diffuse) |
| `forest.jpg` | [Forest Leaves 02](https://polyhaven.com/a/forest_leaves_02) (1K diffuse) |
| `road_packed.jpg` | [Rocky Trail](https://polyhaven.com/a/rocky_trail) (1K diffuse) |
| `road_stone.jpg` | [Grey Stone Path](https://polyhaven.com/a/grey_stone_path) (1K diffuse) |

## Building models (`assets/models/0ad/`), from [0 A.D.](https://play0ad.com) by Wildfire Games (CC-BY-SA 3.0)

Licensed under [Creative Commons Attribution-ShareAlike 3.0](https://creativecommons.org/licenses/by-sa/3.0/);
the work of the 0 A.D. artists (Wildfire Games and contributors). Changed from the originals:
the meshes below (from `art/meshes/structural/`, without their props) were converted from
COLLADA to glTF by `tools/dae2gltf.py` (files `<mesh>.gltf.json` and `<mesh>.bin`), and their
textures (from `art/textures/skins/structural/`) converted to 512 px JPG without their alpha
(`<texture>.jpg.bin`), by `tools/import_0ad.sh`. These changed files are shared under the same
licence. In the game they are baked into sprites (`scripts/art_import.gd`).

- Meshes: `celt_hut`, `celt_house_a`, `celt_house_b`, `celt_house_c`, `celt_house_d`,
  `gaul_house_a`, `gaul_house_b`, `brit_house_01`, `brit_house_02`, `brit_house_03`,
  `iber_house_1`, `iber_house_2`, `iber_house_3`, `han_house_a`, `hele_house_a`,
  `gaul_blacksmith`, `gaul_workshop`, `brit_workshop`, `gaul_barracks`, `gaul_range`,
  `gaul_farmstead_struct`, `celt_tavern`, `brit_storehouse`, `mace_library_struct`.
- Textures: `celt_struct`, `celt_struct_1`, `brit_struct`, `brit_struct_1`, `iber_struct`,
  `han_struct_02`, `hele_struct`, `hele_struct_b`.

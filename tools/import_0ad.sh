#!/bin/sh
# Bring 0 A.D. building meshes (CC-BY-SA 3.0, credited in assets/CREDITS.md) into
# assets/models/0ad/ as glTF with a JPG texture (512 px), for scripts/art_import.gd: named
# <mesh>.gltf.json, <mesh>.bin and <texture>.jpg.bin, which Godot does not import, so a release
# build ships them as they are (export_presets.cfg include_filter).
#   tools/import_0ad.sh mesh:texture [mesh:texture ...]
# mesh: a file of art/meshes/structural/ without .dae (celt_hut); texture: one of
# art/textures/skins/structural/ with its extension (celt_struct_1.dds), as the building's
# actor (art/actors/structures/<civ>/<name>.xml) names it as baseTex. Props (doors, shields,
# yard clutter) are separate actors and are not brought in.
set -e
cd "$(dirname "$0")/.."
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
SRC=https://raw.githubusercontent.com/0ad/0ad/master/binaries/data/mods/public/art
OUT=assets/models/0ad
TMP=$(mktemp -d)
mkdir -p "$OUT"
for pair in "$@"; do
	mesh=${pair%%:*}
	tex=${pair#*:}
	img="${tex%.*}.jpg.bin"
	curl -sfL -o "$TMP/$mesh.dae" "$SRC/meshes/structural/$mesh.dae"
	if [ ! -f "$OUT/$img" ]; then
		curl -sfL -o "$TMP/$tex" "$SRC/textures/skins/structural/$tex"
		"$GODOT" --headless --script res://tools/texture2img.gd -- "$TMP/$tex" "$TMP/out.jpg" 512 >/dev/null 2>&1
		mv "$TMP/out.jpg" "$OUT/$img"
	fi
	python3 -I tools/dae2gltf.py "$TMP/$mesh.dae" "$OUT/$mesh.gltf.json" "$img"
done
rm -rf "$TMP"

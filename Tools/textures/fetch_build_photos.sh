#!/bin/bash
# The photographs the building materials' photo atlas is made from (Tools/textures/build_atlas.swift, which lays them
# into Content/Base/textures/build-photos.png and build-photos-n.png). Downloads each CC0 source below at 1K
# (ambientCG's 1K-JPG zip, Poly Haven's 1k JPGs), each into a new empty folder of its own under the scratch folder you
# give, checks it's the very file chosen (SHA-256), and writes its colour picture and its DirectX normal map
# (ambientCG's NormalDX, Poly Haven's nor_dx; never the OpenGL one) as <scratch>/sources/<name>.png and <name>-n.png
# with sips. The atlas also takes four of Base/textures' own surfaces (brick, stone-wall, planks-weathered, kerb:
# Tools/textures/fetch_base_textures.sh), so they aren't fetched here. Nothing downloaded is run; only sips and unzip
# read it. Base/textures/CREDITS.md says where each comes from.
#
# Usage: Tools/textures/fetch_build_photos.sh <scratch folder>
set -euo pipefail

if [ $# -ne 1 ]; then
  echo "usage: $0 <scratch folder>" >&2
  exit 64
fi
mkdir -p "$1/sources"
scratch=$(cd "$1" && pwd)
out="$scratch/sources"

# name | source | asset | SHA-256 of the 1K colour JPG | SHA-256 of the 1K DirectX normal JPG
assets=(
  "ashlar        ph  stone_block_wall      00a7acbcc46db2917a4d42640cab860031714ff5ab51a7397b4f70aa6d63ea72 e299bef4781427d5150ead98f6c375cd180efc7fdedc058dd46b3523272f743c"
  "limewash      ph  plaster_grey_04       e78df7d6e762fe767634278e14316564e0d4510031986239458994ec9fc5410d 08520a0b95073968318f8b6889558479699ce379630e5ed401e1a8021827bcfd"
  "weatherboard  acg WoodSiding009         b5388a2a62561bbaff10a13ec874c92e18db94f024b15f8101e7f38a4d174b41 facb6484ada2f37b452369d6f206924cad18737eaf7acb5edc3075d272d01ce4"
  "logs          ph  beam_wall_01          fab43f5027460a750ba82d1abc8e714f1c6eb9b55259bd6385fc233fdb12fd30 ac6eec27b55f4ccfafa7bd6f9ad7feda95c2d85c5080b1393de0bd8d5c2e4651"
  "adobe         ph  patterned_clay_plaster 228a74bbdee4272f86d1d4c9fa79c181600249bccf9fd25e200180c60050a64c 1971d9771f0fe9563527ad8f89706eea03a243169b821b5a51b28935304c230e"
  "render        ph  red_plaster_weathered b49519d865609f137b1796114234183f512d936a51989b74a17a67b47d3bf668 51d8b4485a0c66afe1d04051a37c7e03190e77b6bace09679b59711e32900042"
  "pantile       acg RoofingTiles006       c59a36e38b665b1923cf3b5c7aedf3f179144a376e3f72d5016927952081f334 427cccd16e596cfb50ed54c053b50f3c4047de5238a07e752fbb704847367a09"
  "slate         ph  grey_roof_tiles_02    3f001b2f07b5b1f4f8475187ed8fde2699319b15dfcf72ea4741570679560fe7 603f112cebd43b49f5f7408bfbdd27e83c2b89cf94c88f55fd4c590b4a13a5f6"
  "shingle       acg WoodSiding011         a6a62b84acd1604df9ce823fcf96481584a82060c0953c7842f8edd44d0f53dc cfa1ce1ef4f29d32ef893f846523d25aa1358ff7bb165a1282931c28375e9abd"
  "stone-slab    ph  roof_slates_02        de3d2729ab385c5f7dd7106d3b435c737f6d2c3ea8883cea37de53cec2a34867 d61ea2aa86c2eb76719fd42aa415fce261e9023ecb6b3cfeaa58554bf9277b5f"
  "plain-tile    ph  roof_tiles            1b30c1f0a9d3f761afb1354d95b36990fc670fac5f811889af8cb2ab682c8e66 487d24393b9db2b67349e9922d8d81fef6f1aa17dc85589346705ed5600d5f59"
)

check_sha() { # file expected label
  local got
  got=$(shasum -a 256 "$1" | cut -d' ' -f1)
  echo "  $3 sha256 $got"
  if [ "$2" != "-" ] && [ "$got" != "$2" ]; then
    echo "error: $3 isn't the file chosen (sha256 $got, expected $2): the source has changed" >&2
    exit 1
  fi
}

for row in "${assets[@]}"; do
  read -r name src id color_sha normal_sha <<<"$row"
  echo "$name: $src $id"
  dir=$(mktemp -d "$scratch/$id.XXXXXX")
  case "$src" in
    acg)
      curl -sSfL --max-time 300 "https://ambientcg.com/get?file=${id}_1K-JPG.zip" -o "$dir/$id.zip"
      unzip -p "$dir/$id.zip" "${id}_1K-JPG_Color.jpg" >"$dir/color.jpg"
      unzip -p "$dir/$id.zip" "${id}_1K-JPG_NormalDX.jpg" >"$dir/normal.jpg"
      ;;
    ph)
      base="https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/$id"
      curl -sSfL --max-time 300 "$base/${id}_diff_1k.jpg" -o "$dir/color.jpg"
      curl -sSfL --max-time 300 "$base/${id}_nor_dx_1k.jpg" -o "$dir/normal.jpg"
      ;;
    *)
      echo "error: unknown source $src" >&2
      exit 1
      ;;
  esac
  check_sha "$dir/color.jpg" "$color_sha" colour
  check_sha "$dir/normal.jpg" "$normal_sha" normal
  sips -s format png "$dir/color.jpg" --out "$out/$name.png" >/dev/null
  sips -s format png "$dir/normal.jpg" --out "$out/$name-n.png" >/dev/null
done
ls -la "$out"

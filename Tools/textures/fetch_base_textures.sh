#!/bin/bash
# Bikar's own tiling surfaces: Content/Base/textures/<name>.png (the colour picture) and <name>-n.png (its
# DirectX normal map, green down), 512 px, for its models' materials (base:<name>.png). CREDITS.md beside them says
# where each comes from.
#
# Downloads each CC0 source at 1K (ambientCG's 1K-JPG zip, Poly Haven's 1k JPGs), each into a new empty folder of its
# own under the scratch folder you give, checks it's the very file chosen (SHA-256), and writes its colour picture
# and its DirectX normal map (ambientCG's NormalDX, Poly Haven's nor_dx; never the OpenGL one) as 8-bit sRGB PNGs with
# sips. None needed turning: each already runs the way Bikar's do (wood grain, boards, bark furrows and thatch reeds
# up the picture; brick, stone and roof-tile courses across it). Then draws checker.png (make_checker.py). Nothing
# downloaded is run; only sips and unzip read it.
#
# Usage: Tools/textures/fetch_base_textures.sh <scratch folder>
#   NORMAL_SIZE=256 makes the normal maps 256 px (the default is 512).
#   ONLY="cobbles concrete" makes just those (and not the checker).
set -euo pipefail

if [ $# -ne 1 ]; then
  echo "usage: $0 <scratch folder>" >&2
  exit 64
fi
mkdir -p "$1"
scratch=$(cd "$1" && pwd)
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
out="$repo/Content/Base/textures"
size=512
normal_size="${NORMAL_SIZE:-512}"
mkdir -p "$out"

# name | source | asset | SHA-256 of the 1K colour JPG | SHA-256 of the 1K DirectX normal JPG [| the normal map's px]
assets=(
  "timber           acg Wood092            ce1a9a76fb043038eef3d6cf21d93595db3751a0d037dfbc6811eb76add4722a d57f9fc625b90177ededd1997af715d8cc70b8b39d405032476b8752d2679573"
  "planks-weathered ph  brown_planks_03    8dfae22286fa9bb0ed62ce7326e8bc14c284e567d38fd64b5a453838080ecf19 fe98958fee26ac43756da774faf2f4534152d2cf2f8bf55530dfc18011c5fbb2"
  "stone-wall       ph  stone_wall         390969aead48d9a10ac731a5e0af8761cc4ed89faa02ba775b913930b4398d87 583cf3952f32fb9ae23f9d319911a24ba8d6ba577e3a765ea9b09102a3c6b48c"
  "brick            ph  red_brick_03       9c58254c099b2d211478f50a427fcdde622af24249ff2e94da41fb836f8c857f a94e7704129bca961a18064db62955ed8cc3ea83f851899bd95d942fc6bb43d7"
  "bark             acg Bark014            da297aff93460d294a6a7b2976fbf1029de27127a66ba56a3cf0ef21ac77c493 5f8cdd6e3f30b4c4a6e287330b3875a9dbed11767c2f590c916053a9c5723d48"
  "thatch           ph  thatch_roof_angled ad84b9bf0a826c6e573f4bac09a0b96f33aec673a7e31cdd360667dc355f3599 9326695ccf5858c8a62c151b86c19282a3fb00ad505c086a4902d66d3667bde1"
  "render           acg Plaster006         92790effbe1fc40b6a38f3cf9e14eccbdb196b00a3196c5ea7eebc53629cb5b3 2ded57b6d0f376bb45537c7ad1e20964c61fdd8583647dd0e1b2059aab0844f3"
  "rust-metal       acg Rust009            1fbd905b7256bd4909b4eee8cb0ae230866ad7582da1806bb052ff6de8b11a73 712b859a6b1780a094fd03ce59bafaeb09846ee9f7e9c47a00191d52a2eaa2b2"
  "painted-metal    acg Metal028           940ae03c08d062d44504d117366c475d96c4633675afe888c8543457e9dfc657 8d7b15cec23b0c0bb91078f03f7f8811e13b81f6f90da28378342e451389ef55"
  "gravel           acg Gravel035          33db5c773a9012819087c66d18ce326bad3f4181300c42e58768b060b88421fa 27058da45dccc0b06fa09fbd13cd52c168a11c6a5fb803b0cdb7e02e826fabae"
  "kerb             acg Concrete025        c0b3d0682f83edb6d03369c1010e946d8257703cc0a10d2d72dc2633f63fb80a b4dc0fbc57888d69091b57e67558821bf5dd319c1a0d3eab25b046882d9b6a45"
  "roof-tiles       ph  roof_09            6baaf5dca30d14566791ad6603e3b3dbd69b76990fd8d1314efc35dd2655e818 7fd60426c48fda41af9d211063e1e9154dd24306c57b04282bf0430f79437f51"
)

# The machines' (vehicles, boats, aircraft, race furniture, buildings and the built-in maps' landmarks): cut
# stone in courses, slate, riveted plate, tyre rubber, sailcloth.
assets+=(
  "stone-blocks     ph  medieval_blocks_03  3852b4a60e0f62d2914c895f884df8d58d8d12d788851d814859dae05b7620cf 62e09946c83b56e4b5cf9181e2fb97cd76731b0e0bd189cad96bd2bd65c73a58"
  "slates           ph  grey_roof_tiles_02  3f001b2f07b5b1f4f8475187ed8fde2699319b15dfcf72ea4741570679560fe7 603f112cebd43b49f5f7408bfbdd27e83c2b89cf94c88f55fd4c590b4a13a5f6"
  "metal-plates     acg MetalPlates001      6532fc4e7598c85302611fe5e07c4a2d21ae5f74383d8420f153f2a0c778ed72 80d583d1e044d9dcf0d14456ce4a75b06a01f9bfc0b799c46ae6205caf9da3e3"
  "rubber           acg Rubber004           95f9182e8564db9a8c6510cd0c9e0656beec0e5a0212cc177e2abf8eb03820b9 948cb99a37b15b11bd05f014cc650eefbb30bfcacd61551adf0192c4094505ec"
  "canvas           acg Fabric036           d786e4a1c229f96f781667d062817e14fdbf2ffaba81d38f4fcc04c39a0062d4 6382bab951a604769ce2c9d91d237ab46fffc0ed1d472007e867521bc2475128"
)

# The world's (Bikar's scenes, street furniture and country props: docs/textures.md, "Naming surfaces").
assets+=(
  "cobbles          ph  cobblestone_floor_08      ec131f7a99a1e7f9df25d4725609c55a6dad1df487630685e9a66ecbf41ec33a 8fc9682ab7f4d8f20dd18d358eef96d62ca9e6ab30ee81cba9901794e8b0bcb5"
  "concrete         ph  concrete_wall_008         a203166d280d3cfc6a91bbc9ffdae406eb9555b4a4f658cd92619063eb17c147 b8bd12cc3b79f9ff2d434c91b49c74a8eba633719249bd600fbae6a3cb8ecb5c"
  "corrugated       ph  corrugated_iron_02        7a7b43099d015c1b08ebb175da5965caeae44b86de65a727b3fffa20a7c69a93 91c208a28caf9f4479ec44a83d63839f671952ace85e229db7b00353f9456370"
  "painted-planks   ph  distressed_painted_planks ec8d54700e32d583ec3cd64089de73810de1e177874266fe29e931d33ab5ca1e 11e51b9897de42682e51b90785219c75ca2167827c836c574b352c981ef1d469"
  "stone-mossy      ph  mossy_stone_wall          7240e55cfc662ea403600fc7d5143f72983fbe8098d55fc6ccae75d21421dce4 e897f6bd67078af3e094eca4766fc7663555cff9ab0086d6cbd0dc9221e4b09f"
)

# Variants of the most used surfaces, so a village or a city doesn't show the same timber, boards, brick, stone,
# plaster, roof and paint everywhere, and worn pictures (painted-metal-worn, corrugated-rusty) for the things that are
# meant to look old.
assets+=(
  "painted-metal-worn acg PaintedMetal012   5bbf442ed1e1d9f825ed7794102f37d5a5a6e81c7cefd58c4300770c2b18339a 1a0946949a0cb00f38a8c5d4e49a80807f404ec4512517c2a9a8f31351706b56"
  "corrugated-rusty   ph  worn_corrugated_iron 8980bec97815510c828cb6b3d840c05345eb44212e34c212c39ec54c0abecaa3 950f4b8df09e2257728fec0a3fe22a05663ddc27a060a843e5aea5091260c3df"
  "timber-weathered   ph  rough_wood        abc46d8e3163d911220f4ec3a4043b68d2b0c6d750513f80871211acfefb2a98 f917fe96a4d4fd314b2a1bb335ab49cfadca0185c1f5b5f9c75a0ad487c0b033"
  "planks-dark        ph  weathered_planks  01c9a372cfd7a7bf471b59c2458ed3ccecc93448aebf7ba0cc5b3b5b6ed24349 a6fbf1afbc34d9538e9ec679ac4769fa7d86b40f0c07ec15bd5e544cca707cf7"
  "brick-yellow       ph  yellow_brick      babf44008391330321730aed4334d4d9c9de35af6b2e50c4bac0ffaf384a36df 49200679904829339688ff234208358a91093976549bf5915143a7255707d62d"
  "brick-old          ph  medieval_red_brick 72f9d1c0479ca5872b04e2c52cfb2074fa53f0e524c1a49afa7a033fee571d1d d5263adb282be47142e343d9e2624598c3f492f738296ecfa15dacec965de00d"
  "render-rough       ph  white_plaster_02  a1ebbe091bd1ae93d2abd5de8d69f9003a8d0ee6532bcf9a87c2492c97051f23 cab2dcee73f27885e5abaa05991f8de3279f1e3984d48b6205a83216fe78b552"
  "plaster-old        ph  white_rough_plaster 8de3dbca955bc3c719863015b6542326d76e2004c5d4a1f60928525a2031a71a 5ffc23eae36b79f9a0ff9870131de4083b8043c147aa168b4da25d633937ed69"
  "granite            acg Granite005A       06bfa9114da6cb61f1ea5cc03e8136ae2fc5b8a871663d61556b82f5a6e16487 0243b7fbc241a1bc148e63f87f7caebba9868903e0099ed7fabdbd8a1406dec4"
  "roof-shingles      acg WoodSiding011     a6a62b84acd1604df9ce823fcf96481584a82060c0953c7842f8edd44d0f53dc cfa1ce1ef4f29d32ef893f846523d25aa1358ff7bb165a1282931c28375e9abd"
  "roof-tiles-old     ph  roof_tiles_14     756217e3dfa9ddfd9d880a9f4938abca7fb7dfcf9b7184949894eed33868ae6f 3256d34d12a71af997bea3a459dc3c4ff2ff9c35f07a031080802396435be0b3"
  "stone-coursed      ph  stone_wall_04     613f08ad506e0aba1cda2b78d2f46902902e928537708c5576ce728d26cf0309 9e3ac81c62e6784b9fbca98fb2f3aee20b1d170a0d745c5455f0bbc730cc1b61"
  "stone-rustic       ph  sandstone_blocks_05 d17c322d9e793ab9fc198948a34f2632595560471ff8714f2b0e052bc75c9ee3 f907cfc91f875907542bf0eaad29d23d72023662af02462b085b14c10eeda192"
  "hull-plates        ph  blue_metal_plate  a0162bffce47d4a35613a12af22571b28c18412dc5805cbb69eac343554ef750 578d18a2f105b78b23b858e638588f39576ff1d0c7a27fea6b71e76385dc08ec"
)

# Nature's (trees' bark, rocks, the crowd's clothes), laid in the world's metres ("project": "world"), whose
# atlas draws a copy in 240 px: their normal maps are 256 px (a sixth column, the normal map's size).
assets+=(
  "bark-oak         ph  bark_willow_02     95e1380566834aab220bd8ea9a5287f3bfff46910c18017fcb46ebbbe832024f 80e7983c29ee50e2d1517aff6c6efa87e624056ba393ddc6ed42bc534b9d7208 256"
  "bark-palm        ph  palm_bark          80cbe5ee11af799db082cdb342601a70b81a5f54b98eb587e87dcb5bf5e1f395 de49809203cc576e3dfb41d016e0a3eaa8d3c77d082021d266a73ffb7fc16929 256"
  "rock             acg Rock028            be60af350ee59a7a0cbda2eee4d91ce6b9b4f6a91ad5a0952db53009986c644f b2b627260ff1e429f52f07312060d268a3bf5b5c1fd9eeedaae0bcdc6ea6527e 256"
  "cliff            ph  cliff_side         5c6858541108fc34e5726ecf4d8d942d6301155c489e7341619260f2909570c5 14a4e0295dab099700d7031f4bb444b6328e2a4380b7d54b57e61c4e073dc40b 256"
  "rock-cracked     ph  rock_boulder_cracked e88c9e50109c7f610bc380a00b9bdac5954c392bb02134dedeea3358da57276a e1669e0b7ba70716787d61484ea2f91fa65be29e9c0019ff8a682edaffe271af 256"
  "knit             acg Fabric019          aa6dfd091735228f85545906014ad0755c03e67ce2d53eea8523f620b6d22146 4890754dde855371197da1872da972c30f08c5ea9e61aae128ccb16473751385 256"
  "denim            acg Fabric069          41454a5a275153308fa5550c509f5bd57f6e63993567268ce4a494c9a6570487 f8c7d75e62730397a4867347ab9f382ea8153d0aa408b6105191536a22dc0a73 256"
)

# Ground (the ground's photographs by kind, Base/theme.json's `ground.kinds`, GroundKinds.swift): grasses (lush, dry,
# worn), forest floors (broadleaf litter, needles, moss), earths, the road's shoulder (sandy gravel, a dirt trail),
# sands and snow. Laid flat over the ground a copy every metre or two, so their normal maps are 256 px. Steep ground and
# paving reuse the library's rock, cliff and concrete.
assets+=(
  "ground-grass-lush  acg Grass004         9e1c60da44b34a9738b1256ba827541f097dc583521b1d281e61b5f4b4217bc5 c375ab178faa4df0b0e0b13dabc5594ab8e8e8220a9d40e8815ff8e602ec058c 256"
  "ground-grass-dry   ph  grass_ground     a79cc5ed65af0f80261b39a383b64a8c5272c5144d724deb43dbc29f0e4cd19b 70dccebfcaf144b08a92d352cf4367a68a4c23cdb13c9d59aa4cc8d201227f28 256"
  "ground-grass-worn  acg Ground003        97849943ad98437d84fbb257a5d498134fbe52308ebb3985dab6577514a86037 8cf60e8cad5deff33937708c42d08dad078344ff468720f9142a15f32be9a9b3 256"
  "ground-litter      acg Ground023        458156780810eefc52a945b55f11d02571042fcd077134b59bb330335f68571a ab43cb87adb40bd3ececc0b7df2ca98a816350f6ed1805750a05c930196c90ab 256"
  "ground-needles     ph  forest_leaves_04 a898e6ef0668a40faaf1bcbc6b024f6ef437ec424a10fa47aa6d35d013c9dade 7b9e2c1b9bed120da99de1886b8d2e74a572e2d03e14b1756974d7a097a5c895 256"
  "ground-moss        acg Moss001          cbea8a60833b60f8bdc3073e48ba9d3963efe35dc5cca9c4d47a5a6874c6f898 8fb33321b7e68466349bdad76af83371cef04aa36b1b023f24cd13e800bf7628 256"
  "ground-soil        ph  farm_soil        bfa2850109d1018ecb25342d9f17a5a81e826f7c67edfcaa7c878b60e62cc010 66513ee34b4becc7188facd3429914abf1016735aeb47434cd7fccacd0c47ad6 256"
  "ground-soil-dry    ph  brown_mud_dry    a56281b644de614787340f3db45e28d2f72ec32fc19a442f99002bae0ab11398 d89b668651689682701a481ba7f6ceebb57bade81cddba6cf8d8a163d796957c 256"
  "ground-gravel      ph  sandy_gravel_02  c9d143db07db9a6be2eba285fae961d868520422ee5fa4d38d55da24f9968d51 bdf826e9a6444a65242bb3205fa70c0fd93493c416981c04c1ef60f313bab666 256"
  "ground-dirt        ph  rocky_trail_02   0e4ecfdde26be06d79356e883e69267fe757f24be0f94af932e53a4b583bded1 b17d696911506c75fc3dcd5e33df09816ee92dfa4e7a323b03f6a5808469c256 256"
  "ground-sand        acg Ground080        99c3ed6b80e59253f5755460f527d2a37f1c3d8088be624ad10469f41998f5be a71e842eb1c5c77b2c4cca2bcf47aea362ae27de097257b5dc8b66bb347859f8 256"
  "ground-sand-pebbly ph  coast_sand_03    83f048d3d2931f193e498e7e9e687fba116c227fba827998614003707cd27c38 b2410bd3bdc6ffec208e9ae712e3e75e338aeaf0e008a552a7f55272280646fc 256"
  "ground-snow        acg Snow002          c038848e3574552c0ae93dadc3582dd8d43cb104f72289e2c9d6876ae4b977fe 37449eafd59ae4f66aa68cf54bdfa4a3a65f32becf612067175bbae7d7d77929 256"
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

check_1k() { # file label
  local w h
  w=$(sips -g pixelWidth "$1" | awk '/pixelWidth/ {print $2}')
  h=$(sips -g pixelHeight "$1" | awk '/pixelHeight/ {print $2}')
  if [ "$w" != 1024 ] || [ "$h" != 1024 ]; then
    echo "error: $2 is ${w}x${h}, not 1024x1024" >&2
    exit 1
  fi
}

to_png() { # jpg png px
  sips -s format png -z "$3" "$3" "$1" --out "$2" >/dev/null
  # A grey photograph (ambientCG's Fabric036 and Fabric019) is written in RGB like every other: the GPU reads a one-channel picture
  # as red.
  if [ "$(sips -g space "$2" | awk '/space:/ {print $2}')" = Gray ]; then
    sips -m "/System/Library/ColorSync/Profiles/sRGB Profile.icc" "$2" --out "$2" >/dev/null
  fi
}

for row in "${assets[@]}"; do
  read -r name src id color_sha normal_sha normal_px <<<"$row"
  if [ -n "${ONLY:-}" ] && [[ " $ONLY " != *" $name "* ]]; then continue; fi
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
  check_1k "$dir/color.jpg" "$id colour"
  check_1k "$dir/normal.jpg" "$id normal"
  to_png "$dir/color.jpg" "$out/$name.png" "$size"
  to_png "$dir/normal.jpg" "$out/$name-n.png" "${normal_px:-$normal_size}"
done

[ -z "${ONLY:-}" ] && python3 -I "$here/make_checker.py" "$out/checker.png"
# The paving slabs, and the dirt evened out (it needs both photographs, fetched just now or before).
case "${ONLY:-ground-dirt}" in *ground-dirt*|*concrete*) python3 -I "$here/make_ground.py" "$out" ;; esac
# The road's own (Base/theme.json's `shading.road`): a crack-free piece of a photograph of worn tarmac at 2K, 1.2 m of it,
# made to repeat, and the cracks, drawn.
if [ -z "${ONLY:-}" ] || [[ " $ONLY " == *" road-tarmac "* ]]; then
  echo "road-tarmac: ph asphalt_02"
  dir=$(mktemp -d "$scratch/asphalt_02.XXXXXX")
  for part in "diff 28f5ba8690553f192c0e5e1a5ff40f34765b4b93f4cc7059b1a3e9c795b6c28c" \
              "nor_dx 64dc04b1fc4288e1ceea00202ad581ef6e1715b12fd7a3e30c9d8b325772fa80"; do
    read -r map sha <<<"$part"
    curl -sSfL --max-time 300 "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/2k/asphalt_02/asphalt_02_${map}_2k.jpg" -o "$dir/$map.jpg"
    check_sha "$dir/$map.jpg" "$sha" "$map"
    sips -s format png --cropOffset 164 317 -c 911 911 "$dir/$map.jpg" --out "$dir/$map.png" >/dev/null
    sips -z 560 560 "$dir/$map.png" >/dev/null
  done
  python3 -I "$here/make_road.py" "$dir/diff.png" "$dir/nor_dx.png" "$out"
fi
du -k "$out"

set -euo pipefail
umask 077
export HOMEBREW_NO_AUTO_UPDATE=1

checkout() {
  local project=$1 revision=$2 destination=$3
  git init -q "$destination"
  git -C "$destination" remote add origin "https://github.com/UniXNU/$project.git"
  git -C "$destination" fetch --no-tags --depth=1 origin "$revision"
  git -C "$destination" checkout -q --detach FETCH_HEAD
  test "$(git -C "$destination" rev-parse HEAD)" = "$revision"
  if [[ ${4:-} = recursive ]]; then
    git -C "$destination" submodule update --init --recursive --depth=1 --jobs=4
  fi
}

if [[ $1 = prepare ]]; then
  checkout UniXNU-sheng 57c106525f340cb869d4f6f98501bc7a1fcbc054 device recursive
  checkout UniXNU 484b8a6c688ff05271750ee98a81ebfb4a422453 UniXNU recursive
  checkout NativeMetal 7b8620cbd28a257d87d67d1ce3298dd4ad7f8911 NativeMetal
  checkout uefi-sheng f8cd5789f33614fabee0901fbb512b050efbaa58 uefi-sheng
  test "$(git -C device/drivers/ShengUfs rev-parse HEAD)" = d9cdb02ce0f9a601224612cbbc791dc71c101801
  grep -q 507be685956d29a7e0f256f44547b732618c5375 device/feeds.toml
  python3 prepare.py
  export DEVELOPER_DIR=/Applications/Xcode_26.6.app/Contents/Developer
  if ! test -d "$DEVELOPER_DIR"; then
    export DEVELOPER_DIR="$(ls -d /Applications/Xcode_26.*.app | sort -V | tail -1)/Contents/Developer"
  fi
  test -d "$DEVELOPER_DIR"
  echo "DEVELOPER_DIR=$DEVELOPER_DIR" >> "$GITHUB_ENV"
  xcodebuild -version
  xcrun --sdk iphoneos --show-sdk-version
  brew install age dtc llvm lld cmake mtools ninja bison pkgconf rustup blacktop/tap/ipsw unifdef zstd openssl@3 glslang
  crypto=$(brew --prefix openssl@3)
  clang++ -std=c++17 -O2 -I"$crypto/include" device/drivers/ShengUfs/tests/RootLayout.cpp -L"$crypto/lib" -lcrypto -o layout-test
  ./layout-test
  llvm=$(brew --prefix llvm)
  mkdir -p uefi-toolchain
  for tool in clang llvm-lib llvm-rc llvm-nm llvm-objcopy; do
    ln -s "$llvm/bin/$tool" "uefi-toolchain/$tool"
  done
  ln -s "$(brew --prefix lld)/bin/lld-link" uefi-toolchain/lld-link
  {
    echo "$HOME/.cargo/bin"
    echo "$(brew --prefix bison)/bin"
  } >> "$GITHUB_PATH"
  {
    echo "CLANG_BIN=$PWD/uefi-toolchain/"
    echo "NATIVE_METAL_DIR=$PWD/NativeMetal"
    echo "UNIXNU_NATIVEMETAL_DIR=$PWD/NativeMetal"
  } >> "$GITHUB_ENV"
  channel=stable
  if test -f NativeMetal/rust-toolchain.toml; then
    channel=$(python3 -c 'import tomllib; print(tomllib.load(open("NativeMetal/rust-toolchain.toml","rb"))["toolchain"]["channel"])')
  fi
  rustup toolchain install "$channel" --profile minimal --component rust-src
  rustup default "$channel"
  for tool in clang xcodebuild make git ninja cmake dtc fdtget fdtput aea compression_tool mformat mcopy ipsw unifdef zstd age; do
    command -v "$tool"
  done
  exit 0
fi

test "$1" = package
test -n "${ARTIFACT_RECIPIENT:?}"
work=UniXNU/out/sheng/macos-27.3-26C5035r/sheng_macos
export UNIXNU_DATA_GIB=697
: "${UNIXNU_LAB_USER:?set the local administrator name for the macOS Data seed}"
: "${UNIXNU_LAB_PASSWORD:?set the local administrator password for the macOS Data seed}"
UNIXNU_UNIQUE_CHIP_ID="${UNIXNU_UNIQUE_CHIP_ID:-$(openssl rand -hex 4)}"
echo "::add-mask::$UNIXNU_UNIQUE_CHIP_ID"
echo "::add-mask::$UNIXNU_LAB_PASSWORD"
export UNIXNU_UNIQUE_CHIP_ID UNIXNU_LAB_USER UNIXNU_LAB_PASSWORD
mkdir artifacts
printf 'user=%s\npassword=%s\nplatform=%s\n' "$UNIXNU_LAB_USER" "$UNIXNU_LAB_PASSWORD" "$UNIXNU_UNIQUE_CHIP_ID" | age -r "$ARTIFACT_RECIPIENT" -o artifacts/install.age
if ! (cd device && scripts/package.sh --os macos --page-size 16k --ram 16gb --gpu-backend native --unixnu ../UniXNU --uefi ../uefi-sheng --init-data) >"$RUNNER_TEMP/build.log" 2>&1; then
  age -r "$ARTIFACT_RECIPIENT" -o artifacts/diagnostics.age "$RUNNER_TEMP/build.log"
  exit 1
fi
grep -Fq 'static const char wanted[] = "unixnu";' device/drivers/ShengUfs/RootLayout.h
python3 verify.py "$work"
tar -C "$work" -czf - boot/boot-16gb.img payload/payload.img runtime/data.dbr runtime/inputs.json package.manifest.json | age -r "$ARTIFACT_RECIPIENT" -o artifacts/package.age

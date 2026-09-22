{
  pkgs,
  inputs,
  lib,
  ...
}:
let
  system = pkgs.stdenv.hostPlatform.system;
  zigSources = {
    x86_64-linux = {
      url = "https://github.com/kassane/zig-espressif-bootstrap/releases/download/0.17.0-xtensa-dev/zig-relsafe-x86_64-linux-musl-baseline.tar.xz";
      hash = "sha256-5EaQJ74LDdar6oFfBc/ZZ49Kh+n3KGh1CokZA3G9iPI=";
    };
    aarch64-linux = {
      url = "https://github.com/kassane/zig-espressif-bootstrap/releases/download/0.17.0-xtensa-dev/zig-relsafe-aarch64-linux-musl-baseline.tar.xz";
      hash = "sha256-6mbHxfTfqHcsd2d7ZzIm4nZ4jYnScHjaBAeTZW7tsnQ=";
    };
    aarch64-darwin = {
      url = "https://github.com/kassane/zig-espressif-bootstrap/releases/download/0.17.0-xtensa-dev/zig-relsafe-aarch64-macos-baseline.tar.xz";
      hash = "sha256-NncNcPDankC6Z/2G8f6CjECSm12WN0dkG+nVq8iie3A=";
    };
  };
  esp-idf = inputs.esp-dev.packages.${system}.esp-idf-xtensa.overrideAttrs (old: {
    # Building the immutable IDF checkout creates a synthetic Git
    # commit. Host-wide signing settings must not affect that build.
    installPhase = ''
      export GIT_CONFIG_NOSYSTEM=1
    ''
    + old.installPhase;
  });
  zig-xtensa = pkgs.stdenv.mkDerivation {
    pname = "zig-xtensa";
    version = "0.17.0-xtensa";
    src = pkgs.fetchurl zigSources.${system};

    dontConfigure = true;
    dontBuild = true;
    dontFixup = true;

    installPhase = ''
      runHook preInstall
      mkdir -p "$out/bin" "$out/lib" "$out/doc"
      cp zig "$out/bin/"
      cp -r lib/. "$out/lib/"
      cp -r doc/. "$out/doc/"
      # This Xtensa snapshot has Package.Index.ptr(), while current
      # Zig tooling uses the equivalent optional get() accessor.
      package_index_get=$'        pub fn get(i: @This(), c: *const Configuration) ?*const Package {\n            return i.ptr(c);\n        }\n\n        pub fn depPrefixSlice(i: @This(), c: *const Configuration) [:0]const u8 {'
      substituteInPlace "$out/lib/std/Build/Configuration.zig" \
        --replace-fail \
        '        pub fn depPrefixSlice(i: @This(), c: *const Configuration) [:0]const u8 {' \
        "$package_index_get"
      runHook postInstall
    '';
  };
  lvgl-source = pkgs.fetchzip {
    url = "https://github.com/lvgl/lvgl/archive/refs/tags/v8.4.0.tar.gz";
    hash = "sha256-9IrcWUUsem3so8trM+0odNWpuqVEdtkqXOfJsV9kFFM=";
  };
  zcov-package = pkgs.stdenv.mkDerivation {
    pname = "zcov";
    version = "0.1.0";
    src = inputs.zcov;
    nativeBuildInputs = [
      zig-xtensa
    ]
    ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.autoPatchelfHook ];
    buildInputs = pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.glibc ];

    dontConfigure = true;
    buildPhase = ''
      runHook preBuild
      export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-global-cache"
      zig build -Doptimize=ReleaseSafe --prefix "$out"
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      runHook postInstall
    '';
  };
  corePackages = [
    pkgs.codebook
    esp-idf
    zig-xtensa
    zcov-package
  ];
in
{
  packages = corePackages ++ [
    pkgs.sdl3
    inputs.zls.packages.${system}.zls
  ];

  env = {
    LVGL_SOURCE_DIR = lvgl-source;
    SDL3_INCLUDE_DIR = "${pkgs.sdl3.dev}/include";
    SDL3_LIBRARY_DIR = "${pkgs.sdl3}/lib";
  };

  # Keep orb setup focused on the command-line firmware and test toolchains.
  profiles.setup.module = {
    packages = lib.mkForce corePackages;
    env.SDL3_INCLUDE_DIR = lib.mkForce null;
    env.SDL3_LIBRARY_DIR = lib.mkForce null;
  };

  enterShell = ''
    echo "ESP32-S3 environment: ESP-IDF $(idf.py --version | sed 's/^ESP-IDF //'), Zig $(zig version)"
  '';
}

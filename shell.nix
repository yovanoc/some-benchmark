# Environnement des benchmarks (nix-shell) : nix-shell shell.nix, ou nix-shell --run "make ...".
#
# Chaque toolchain vient de la source officielle de son projet, à la version et à l'empreinte de
# toolchains.json ; ./toolchains.py check signale les nouvelles versions, ./toolchains.py update
# les télécharge, vérifie leur somme officielle, les épingle et prépare cet environnement.
# tenorc n'a pas de téléchargement public : SDK dans /opt/tenor-sdk (binaire générique, il faut
# programs.nix-ld.enable = true dans la configuration NixOS). TENORC=/chemin/tenorc pour un autre.
# Les bibliothèques C (gmp, zstd, json-glib, jansson, json-c, uthash ;
# pcre2 et apr des anciens programmes) et les outils des scripts viennent de nixpkgs.
{ pkgs ? import <nixpkgs> {} }:
let
  pin = (builtins.fromJSON (builtins.readFile ./toolchains.json));
  fetch = t: pkgs.fetchurl { inherit (t) url sha256; };

  # PCRE v1, retiré de nixpkgs (fin de vie) mais requis par std/re de Nim (regexredux),
  # qui le charge à l'exécution ; compilé avec -d:usePcre (algos/regexredux/*/nim/nimflags).
  pcre1 = pkgs.stdenv.mkDerivation {
    pname = "pcre";
    version = "8.45";
    src = pkgs.fetchurl {
      url = "mirror://sourceforge/pcre/pcre/8.45/pcre-8.45.tar.bz2";
      sha256 = "1f7zichy6iimmkfrqdl575sdlm795cyc75szgg1vc2xvsbf6zbjd";
    };
    configureFlags = [ "--enable-unicode-properties" "--enable-jit" "--disable-cpp" ];
  };

  # C et Tenor (--backend=llvm) : binaire officiel LLVM-X-Linux-X64 de la release GitHub
  # (clang, OpenMP, llvm-link), ses bibliothèques reliées à celles de nixpkgs.
  llvm = pkgs.stdenv.mkDerivation {
    pname = "llvm-bin";
    inherit (pin.llvm) version;
    src = fetch pin.llvm;
    nativeBuildInputs = [ pkgs.autoPatchelfHook ];
    buildInputs = with pkgs; [ stdenv.cc.cc.lib zlib zstd libxml2 ncurses libedit python3 ];
    autoPatchelfIgnoreMissingDeps = true;   # outils annexes (lldb, ...) inutiles au bench
    dontConfigure = true; dontBuild = true; dontStrip = true;
    installPhase = "mkdir -p $out && cp -r . $out";
    passthru.isClang = true;
  };
  # clang dans l'enveloppe de nixpkgs : en-têtes et objets de démarrage de la glibc, libstdc++ de GCC.
  clang = pkgs.wrapCCWith { cc = llvm; gccForLibs = pkgs.stdenv.cc.cc; };
  # llvm-link seul dans le PATH (le clang brut du binaire ne doit pas passer devant l'enveloppe).
  llvm-link = pkgs.runCommand "llvm-link-${pin.llvm.version}" { } ''
    mkdir -p $out/bin && ln -s ${llvm}/bin/llvm-link $out/bin/
  '';

  # Rust : paquet officiel de static.rust-lang.org (rustc, rust-std et cargo).
  rust = pkgs.callPackage (pkgs.path + "/pkgs/development/compilers/rust/binary.nix") {
    inherit (pin.rust) version;
    platform = "x86_64-unknown-linux-gnu";
    versionType = "bootstrap";   # le paquet officiel avec cargo
    src = fetch pin.rust;
  };

  # Zig : archive officielle de ziglang.org (binaire statique, sa bibliothèque à côté).
  zig = pkgs.stdenv.mkDerivation {
    pname = "zig";
    inherit (pin.zig) version;
    src = fetch pin.zig;
    dontConfigure = true; dontBuild = true; dontFixup = true;
    installPhase = ''
      mkdir -p $out/bin $out/share/zig && cp -r . $out/share/zig
      ln -s $out/share/zig/zig $out/bin/zig
    '';
  };

  # Nim : binaire officiel nim-X-linux_x64 de nim-lang.org (compilateur, bibliothèque, config).
  nim = pkgs.stdenv.mkDerivation {
    pname = "nim-bin";
    inherit (pin.nim) version;
    src = fetch pin.nim;
    nativeBuildInputs = [ pkgs.autoPatchelfHook ];
    buildInputs = [ pkgs.stdenv.cc.cc.lib ];
    autoPatchelfIgnoreMissingDeps = true;
    dontConfigure = true; dontBuild = true;
    installPhase = ''
      mkdir -p $out/bin $out/share/nim && cp -r . $out/share/nim
      ln -s $out/share/nim/bin/nim $out/bin/nim
    '';
  };

  # Go : archive officielle de go.dev (binaires statiques).
  go = pkgs.stdenv.mkDerivation {
    pname = "go";
    inherit (pin.go) version;
    src = fetch pin.go;
    dontConfigure = true; dontBuild = true; dontFixup = true;
    installPhase = ''
      mkdir -p $out/bin $out/share/go && cp -r . $out/share/go
      ln -s $out/share/go/bin/go $out/share/go/bin/gofmt $out/bin/
    '';
  };

  # Java : build OpenJDK officiel de jdk.java.net, ses bibliothèques reliées à celles de nixpkgs.
  jdk = pkgs.stdenv.mkDerivation {
    pname = "openjdk";
    inherit (pin.jdk) version;
    src = fetch pin.jdk;
    nativeBuildInputs = [ pkgs.autoPatchelfHook ];
    buildInputs = with pkgs; [ stdenv.cc.cc.lib zlib alsa-lib fontconfig freetype
      libx11 libxext libxi libxrender libxtst ];
    autoPatchelfIgnoreMissingDeps = true;
    dontConfigure = true; dontBuild = true; dontStrip = true;
    installPhase = "mkdir -p $out && cp -r . $out";
  };

  # Maven : archive binaire officielle d'Apache.
  maven = pkgs.stdenv.mkDerivation {
    pname = "maven";
    inherit (pin.maven) version;
    src = fetch pin.maven;
    nativeBuildInputs = [ pkgs.makeWrapper ];
    dontConfigure = true; dontBuild = true;
    installPhase = ''
      mkdir -p $out/share/maven $out/bin && cp -r . $out/share/maven
      makeWrapper $out/share/maven/bin/mvn $out/bin/mvn --set-default JAVA_HOME ${jdk}
    '';
  };

  # C# : SDK officiel de builds.dotnet.microsoft.com, dans l'enveloppe .NET de nixpkgs
  # (src de l'enveloppe = le SDK déballé : c'est le SDK qu'on remplace).
  dotnet = let
    wrapped = pkgs.dotnetCorePackages.sdk_11_0_1xx-bin;
    sdk = wrapped.unwrapped.overrideAttrs (old: { inherit (pin.dotnet) version; src = fetch pin.dotnet; });
  in wrapped.overrideAttrs (old: { inherit (pin.dotnet) version; src = sdk; });

  # hyperfine : binaire statique officiel (release GitHub).
  hyperfine = pkgs.stdenv.mkDerivation {
    pname = "hyperfine";
    inherit (pin.hyperfine) version;
    src = fetch pin.hyperfine;
    dontConfigure = true; dontBuild = true;
    installPhase = "mkdir -p $out/bin && cp hyperfine $out/bin/";
  };
in
pkgs.mkShell {
  packages = with pkgs; [
    hyperfine perf nodejs pkg-config
    clang
    llvm-link # utilisé par tenorc --backend=llvm
    rust.cargo rust.rustc m4
    zig nim go jdk maven dotnet
  ];
  buildInputs = with pkgs; [ gmp pcre2 apr zstd json-glib jansson json_c uthash ];
  shellHook = ''
    export JAVA_HOME=${jdk}
    export DOTNET_ROOT=${dotnet}/share/dotnet
    # bibliothèques chargées à l'exécution (dlopen) : zstd par C# et Java, pcre1 par Nim ;
    # NixOS n'a pas de /usr/lib
    export LD_LIBRARY_PATH=${pkgs.lib.makeLibraryPath [ pkgs.zstd pcre1 ]}''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
    export TENORC=''${TENORC:-/opt/tenor-sdk/bin/tenorc}
    # Pas de « hardening » de Nix (stack protector, _FORTIFY_SOURCE, PIE...) : ses wrappers
    # l'ajoutent à clang et gcc (C, Nim, Tenor) mais pas à Rust, Zig ni Go. Les options de
    # compilation restent celles du README, les mêmes pour tous les langages.
    export NIX_HARDENING_ENABLE=
  '';
}

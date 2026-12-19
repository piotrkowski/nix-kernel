{
  description = "CachyOS Linux for AMD Zen 5 with ThinLTO and kernel hardening";

  inputs = {
    cachyos.url = "github:xddxdd/nix-cachyos-kernel/release";
    nixpkgs.follows = "cachyos/nixpkgs";
  };

  outputs = { self, cachyos, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      inherit (pkgs) lib;
      helpers = pkgs.callPackage "${cachyos}/helpers.nix" { };
      base = cachyos.legacyPackages.${system}.linux-cachyos-latest-lto-zen4;
      kernel = base.override {
        pname = "linux-cachyos-zen5";
        postPatch = ''
          substituteInPlace arch/x86/Makefile \
            --replace-fail '-march=znver4' '-march=znver5' \
            --replace-fail '-Ctarget-cpu=znver4' '-Ctarget-cpu=znver5'
        '';
        modDirVersion = "${base.version}-cachyos-zen5";
        structuredExtraConfig = lib.mapAttrs (_: lib.mkForce) (with lib.kernel; {
          LOCALVERSION = freeform "-cachyos-zen5";
          CFI = yes;
          HARDENED_USERCOPY = yes;
          FORTIFY_SOURCE = yes;
          INIT_ON_ALLOC_DEFAULT_ON = yes;
          SLAB_FREELIST_RANDOM = yes;
          SLAB_FREELIST_HARDENED = yes;
          STACKPROTECTOR_STRONG = yes;
          SECURITY_LANDLOCK = yes;
          SECURITY_YAMA = yes;
          SECURITY_LOCKDOWN_LSM = yes;
          SECURITY_DMESG_RESTRICT = yes;
          BPF_UNPRIV_DEFAULT_OFF = yes;
          RANDOMIZE_KSTACK_OFFSET_DEFAULT = yes;
          SECURITY_APPARMOR = yes;
          SECURITY_LOCKDOWN_LSM_EARLY = yes;
          CFI_PERMISSIVE = no;
          DEVMEM = no;
          PROC_KCORE = no;
        });
      };
      packages = helpers.kernelModuleLLVMOverride (pkgs.linuxPackagesFor kernel);
    in {
      packages.${system}.default = kernel;
      legacyPackages.${system}.linuxPackages = packages;
      nixosModules.default = {
        boot.kernelPackages = packages;
      };
      checks.${system} = {
        camera = packages.v4l2loopback;
        policy = pkgs.runCommand "kernel-policy" { } ''
          config=${kernel.configfile}
          for feature in MZEN4 LTO_CLANG_THIN CFI RANDOMIZE_BASE STRICT_KERNEL_RWX \
            HARDENED_USERCOPY FORTIFY_SOURCE INIT_ON_ALLOC_DEFAULT_ON \
            SLAB_FREELIST_RANDOM SLAB_FREELIST_HARDENED STACKPROTECTOR_STRONG \
            SECURITY_LANDLOCK SECURITY_YAMA SECURITY_LOCKDOWN_LSM SECURITY_DMESG_RESTRICT \
            BPF_UNPRIV_DEFAULT_OFF RANDOMIZE_KSTACK_OFFSET_DEFAULT SECURITY_APPARMOR \
            SCHED_CLASS_EXT DEBUG_INFO_BTF MODULE_SIG; do
            grep -Fx "CONFIG_$feature=y" "$config" || { echo "Missing $feature"; exit 1; }
          done
          if grep -E '^CONFIG_(CFI_PERMISSIVE|DEVMEM|PROC_KCORE|X86_NATIVE_CPU)=y' "$config"; then
            exit 1
          fi
          grep -F -- '-march=znver5' ${kernel.src}/arch/x86/Makefile
          grep -F -- '-Ctarget-cpu=znver5' ${kernel.src}/arch/x86/Makefile
          touch "$out"
        '';
        modules = pkgs.runCommand "kernel-modules" { nativeBuildInputs = [ pkgs.kmod ]; } ''
          test -s ${kernel}/bzImage
          release=${kernel.modDirVersion}
          test -d "${kernel}/lib/modules/$release"
          module=$(find ${packages.v4l2loopback}/lib/modules -name 'v4l2loopback.ko*' -print -quit)
          test "$(modinfo -F vermagic "$module" | cut -d' ' -f1)" = "$release"
          touch "$out"
        '';
      };
    };
}

# Experimental small unsigned executable UUID domain derived from native fixtures.
# Compute the UUID from the actual linker buffer and output leaf, never from
# a reference artifact. Keep truthful LC_BUILD_VERSION and all other modes.
{ version ? "22" }:
assert version == "22";
(import ./handmade-modern-header-reservation.nix { inherit version; }).overrideAttrs (old: {
  postPatch = (old.postPatch or "") + ''
    file=MachO/Writer.cpp
    if [ ! -f "$file" ]; then file=lld/MachO/Writer.cpp; fi
    python3 - "$file" <<'PY'
    import sys
    from pathlib import Path
    p=Path(sys.argv[1])
    s=p.read_text()
    def replace(old,new):
        global s
        assert s.count(old)==1,old
        s=s.replace(old,new,1)
    replace('#include "llvm/Support/Path.h"', '#include "llvm/Support/Path.h"\n#include "llvm/Support/SHA256.h"')
    replace('  mutable uint8_t *uuidBuf;', """  // Content-derived UUID using the observed small-file hash convention.
      void writeSmallContentUuid(ArrayRef<uint8_t> digest) const {
        assert(digest.size() >= 16);
        memcpy(uuidBuf, digest.data(), 16);
        uuidBuf[6] = (uuidBuf[6] & 0x0f) | 0x30;
        uuidBuf[8] = (uuidBuf[8] & 0x3f) | 0x80;
      }

      mutable uint8_t *uuidBuf;""")
    replace('  std::vector<ArrayRef<uint8_t>> chunks = split(data, 1024 * 1024);', """  // Restrict to the verified small unsigned x86_64 simulator executable
      // domain. Other output types, platforms and sizes retain upstream UUIDs.
      if (config->outputType == MH_EXECUTE &&
          target->cpuType == CPU_TYPE_X86_64 &&
          config->platform() == PLATFORM_IOSSIMULATOR &&
          !codeSignatureSection && data.size() < 32768) {
        auto inner = SHA256::hash(data);
        SHA256 outer;
        outer.update(StringRef("/"));
        outer.update(sys::path::filename(config->finalOutput));
        outer.update(ArrayRef<uint8_t>(inner));
        auto digest = outer.final();
        uuidCommand->writeSmallContentUuid(ArrayRef<uint8_t>(digest));
        return;
      }
      std::vector<ArrayRef<uint8_t>> chunks = split(data, 1024 * 1024);""")
    p.write_text(s)
    PY
  '';
})

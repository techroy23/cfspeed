"""Repair the pinned V runtime's default Boehm warning callback on Linux.

The bundled C header expects GC_warn_proc(const char *, GC_uintptr_t).
V weekly.2026.50 registers a V callback with uint, not uintptr_t.
Use Boehm's exact callback ABI in C for the default silent handler.
Do not modify upstream repositories, suppress UBSan, or change other callbacks.
Run only against a dedicated checksummed compiler extraction.
"""
import argparse
from pathlib import Path
import subprocess

p = argparse.ArgumentParser(description=__doc__)
p.add_argument("compiler", type=Path)
a = p.parse_args()
compiler = a.compiler.resolve()
version = subprocess.check_output([str(compiler), "version"], text=True).strip()
if "V 0.5.3 c5e0272" not in version:
    raise SystemExit(f"Unsupported compiler: {version}")
root = compiler.parent / "vlib" / "builtin"
v = root / "builtin_nix.c.v"
c = root / "gc_boehm_helpers.c"
binding = root / "builtin_d_gcboehm.c.v"
original = "gc_set_warn_proc(internal_gc_warn_proc_none)"
replacement = "C.v_cfspeed_gc_silence_warn_proc()"
decl = "@[c_extern]\nfn C.v_cfspeed_gc_silence_warn_proc()"
binding_anchor = "fn C.v_gc_get_warn_proc() voidptr"
c_anchor = "void v_gc_set_warn_proc(GC_warn_proc cb) { GC_set_warn_proc(cb); }"
c_replacement = c_anchor + """
/* cfspeed pinned-runtime repair: exact native callback type. */
static void GC_CALLBACK v_cfspeed_gc_silent_warn(const char *msg, GC_uintptr_t arg) {
    (void)msg; (void)arg;
}
void v_cfspeed_gc_silence_warn_proc(void) {
    GC_set_warn_proc(v_cfspeed_gc_silent_warn);
}
"""
vs, cs, bs = v.read_text(), c.read_text(), binding.read_text()
if vs.count(replacement) == 1 and bs.count(decl) == 1 and cs.count(c_replacement) == 1:
    print("Pinned GC warning callback already repaired")
elif (vs.count(original) == 1 and cs.count(c_anchor) == 1 and bs.count(binding_anchor) == 1
      and replacement not in vs and c_replacement not in cs and decl not in bs):
    v.write_text(vs.replace(original, replacement))
    binding.write_text(bs.replace(binding_anchor, decl + "\n\n" + binding_anchor))
    c.write_text(cs.replace(c_anchor, c_replacement))
    print("Repaired pinned V default GC warning callback using exact C ABI")
else:
    raise SystemExit("Unexpected runtime source; refuse to patch")

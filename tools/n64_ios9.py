# Run from the parallel-n64 folder (commit cf95ae02). Adapts the 32-bit ARM recompiler to iOS.
import re
def read(p): return open(p, encoding="latin-1", newline="").read()
def write(p, s): open(p, "w", encoding="latin-1", newline="").write(s)
NAMES = """FCR0 FCR31 PC TLB_refill_exception_new add_link address branch_target breakpoint cc_interrupt check_interrupt clean_blocks cpu_byte cpu_dword cpu_hword cpu_word cycle_count do_interrupt do_invalidate dyna_linker dyna_linker_ds dynarec_local exec_pagefault extra_memory fake_pc fp_exception fp_exception_ds g_cp0_regs gen_interrupt get_addr get_addr_32 get_addr_ht hash_table hi indirect_jump indirect_jump_indexed invalidate_addr_call invalidate_block invc_ptr jump_dirty jump_eret jump_in jump_syscall jump_vaddr last_count lo memory_map mi_exception mini_ht new_dyna_start new_recompile_block next_interrupt out pcaddr pending_exception ram_offset read_nomem_new read_nomemb_new read_nomemd_new read_nomemh_new readmem_dword reg reg_cop1_double reg_cop1_simple restore_candidate rounding_modes stop tlb_LUT_r tlb_exception verify_code verify_code_ds verify_code_vm wb_base_reg write_mi write_mi_new write_mib write_mib_new write_mid write_mid_new write_mih write_mih_new write_nomem_new write_nomemb_new write_nomemd_new write_nomemh_new write_rdram_new write_rdramb_new write_rdramd_new write_rdramh_new invalidate_addr_r0 invalidate_addr_r1 invalidate_addr_r2 invalidate_addr_r3 invalidate_addr_r4 invalidate_addr_r5 invalidate_addr_r6 invalidate_addr_r7 invalidate_addr_r8 invalidate_addr_r9 invalidate_addr_r10 invalidate_addr_r12 jump_vaddr_r0 jump_vaddr_r1 jump_vaddr_r2 jump_vaddr_r3 jump_vaddr_r4 jump_vaddr_r5 jump_vaddr_r6 jump_vaddr_r7 jump_vaddr_r8 jump_vaddr_r9 jump_vaddr_r10 jump_vaddr_r12""".split()

p = "Makefile"
s = read(p)
write(p, s.replace("CPUOPTS += -fipa-pta", "CPUOPTS +="))
print("patched:", p)

D = "mupen64plus-core/src/r4300/new_dynarec/arm/"
p = D + "linkage_arm.S"
s = read(p).replace("\r\n", "\n")
if "__APPLE__" in s:
    print("already done:", p)
else:
    # Linux-only directives
    s = re.sub(r"^[ \t]*\.(eabi_attribute|fpu|file)\b.*\n", "", s, flags=re.M)
    # Apple versions of the symbol macros
    start = s.index("#define GLOBAL_FUNCTION(name)")
    end = s.index("#define END_SECTION")
    macros = "".join("#define %s _%s\n" % (n, n) for n in NAMES) + """
#define GLOBAL_FUNCTION(name) .align 2; .globl name; .private_extern name; name
#define LOCAL_FUNCTION(name) .align 2; name
#define GLOBAL_VARIABLE(name, size_) .globl name; .private_extern name
#define BSS_SECTION .text
#define TEXT_SECTION .text
"""
    s = s[:start] + macros + s[end:]
    # the 36 MB code and state area must not take up space in the file
    s = re.sub(r"^[ \t]*\.align[ \t]+12[ \t]*\n", "", s, flags=re.M)
    s, n = re.subn(r"^extra_memory:[ \t]*\n[ \t]*\.space[ \t]+(\S+)", r".zerofill __DATA,__common,extra_memory,\1,12", s, flags=re.M)
    assert n == 1, "extra_memory not found"
    # the assembler cannot subtract these symbols itself, so work out the numbers
    off = {"extra_memory": -33554432}
    for name, base, add in re.findall(r"^[ \t]*(\w+)[ \t]*=[ \t]*(\w+)[ \t]*\+[ \t]*(\d+)", s, flags=re.M):
        off[name] = off[base] + int(add)
    assert off.get("dynarec_local") == 0, "unexpected data layout"
    s, n = re.subn(r"\b(\w+)((?:\+\d+)?)-dynarec_local\b",
                   lambda m: str(off[m.group(1)] + int(m.group(2) or 0)), s)
    assert n > 50, "offsets not replaced"
    # addresses of C variables go through a pointer in the data section
    external = ["jump_in", "jump_dirty", "tlb_LUT_r", "hash_table", "out"]
    pics = []
    def word(m):
        label, sym, pic = m.groups()
        if sym not in external: return m.group(0)
        pics.append(pic)
        return "%s .word Lptr_%s-(%s+8)" % (label, sym, pic)
    s = re.sub(r"(\.\w+_offset\d*[ \t]*:)[ \t]*\.word[ \t]+(\w+)-\((\.\w+)\+8\)", word, s)
    for pic in pics:
        s, n = re.subn(r"(^%s:[ \t]*\n[ \t]*add[ \t]+(r\d+),[ \t]*pc,[ \t]*\2[^\n]*\n)" % re.escape(pic),
                       r"\1    ldr    \2, [\2]\n", s, flags=re.M)
        assert n == 1, pic
    # r9 may be changed by any function call on iOS, so save it too
    s = s.replace("{r0, r1, r2, r3, r12", "{r0, r1, r2, r3, r9, r12")
    s += "\n.section __DATA,__data\n.align 2\n" + "".join("Lptr_%s: .long %s\n" % (x, x) for x in external)
    write(p, s)
    print("patched:", p, "(%d pointer loads)" % len(pics))

p = D + "assem_arm.c"
s = read(p)
s, n = re.subn(r"0x100f\b", "0x120f", s)
write(p, s)
print("patched:", p, n, "places")

p = "mupen64plus-rsp-cxd4/module.c"
s = read(p)
write(p, s.replace("ret_slot = system(command);", "ret_slot = -1; /* no system() on iOS */"))
print("patched:", p)
p = "mupen64plus-core/src/r4300/new_dynarec/new_dynarec.c"
s = read(p)
if "ios9_clear_cache" not in s:
    nl = "\r\n" if "\r\n" in s else "\n"
    mark = "void __clear_cache_bugfix(char* begin, char *end);"
    assert mark in s, "clear_cache marker not found"
    add = ["#ifdef __MACH__", "#include <libkern/OSCacheControl.h>",
           "/* ios9_clear_cache: Apple's way to flush the instruction cache */",
           "#define __clear_cache(a, b) sys_icache_invalidate((void *)(a), (char *)(b) - (char *)(a))", "#endif"]
    write(p, s.replace(mark, mark + nl + nl.join(add), 1))
print("patched:", p)
# put the recompiler's code area first among the variables, close to the core's functions
write("ios9_order.txt", "_extra_memory\n")
p = "Makefile"
s = read(p)
if "ios9_order" not in s:
    s += "\n# ios9_order\nifneq (,$(findstring ios,$(platform)))\nLDFLAGS += -Wl,-order_file,ios9_order.txt\nendif\n"
    write(p, s)
print("patched:", p)
# ask iOS to allow generated code to run (jailbroken devices)
p = "mupen64plus-core/src/r4300/new_dynarec/new_dynarec.c"
s = read(p)
if "ios9_jit" not in s:
    nl = "\r\n" if "\r\n" in s else "\n"
    head = ["#if defined(__MACH__) && defined(__arm__)", "#include <unistd.h>",
            "extern int ptrace(int request, pid_t pid, char *addr, int data);",
            "extern int csops(pid_t pid, unsigned int ops, void *useraddr, size_t usersize);",
            "static void ios9_jit(void)", "{",
            "  unsigned int flags = 0;",
            "  int r = ptrace(0 /* PT_TRACE_ME */, 0, 0, 0);",
            "  csops(getpid(), 0 /* CS_OPS_STATUS */, &flags, sizeof(flags));",
            '  DebugMessage(M64MSG_INFO, "ios9_jit: ptrace=%d csflags=0x%08x debugged=%d", r, flags, (flags & 0x10000000) != 0);',
            "}", "#endif", "", "void new_dynarec_init(void)"]
    assert s.count("void new_dynarec_init(void)") == 1, "init function not found"
    s = s.replace("void new_dynarec_init(void)", nl.join(head), 1)
    mark = 'DebugMessage(M64MSG_INFO, "Init new dynarec");'
    assert mark in s, "init log line not found"
    s = s.replace(mark, mark + nl + "#if defined(__MACH__) && defined(__arm__)" + nl + "  ios9_jit();" + nl + "#endif", 1)
    write(p, s)
print("patched:", p)
# iOS only lets code run from memory requested with MAP_JIT, which cannot be placed on
# top of extra_memory. So the code area gets its own mapping and BASE_ADDR follows it.
p = D + "assem_arm.h"
s = read(p)
old = "#define BASE_ADDR ((int)(&extra_memory))"
if "ios9_jit" not in s:
    assert old in s, "BASE_ADDR not found"
    nl = "\r\n" if "\r\n" in s else "\n"
    new = ["#ifdef __MACH__ /* ios9_jit */", "extern void *base_addr;",
           "#define BASE_ADDR ((int)base_addr)", "#else", old, "#endif"]
    write(p, s.replace(old, nl.join(new)))
print("patched:", p)

p = "mupen64plus-core/src/r4300/new_dynarec/new_dynarec.c"
s = read(p)
if "ios9_jit_alloc" not in s:
    nl = "\r\n" if "\r\n" in s else "\n"
    func = r'''#if defined(__MACH__) && defined(__arm__) /* ios_jit_region */
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <mach/mach.h>
/* iOS allows one MAP_JIT block per app. Ask once, never unmap it, and note its address
   in the environment so that it is found again after a core is reloaded or swapped. */
#define IOS_JIT_SIZE (32u * 1024 * 1024)
static void *ios_jit_region(void)
{
  const char *saved = getenv("IOS9_JIT_REGION");
  char text[32];
  void *p = NULL;
  if (saved && sscanf(saved, "%p", &p) == 1 && p != NULL) {
    vm_address_t at = (vm_address_t)p;
    vm_size_t len = 0;
    vm_region_basic_info_data_64_t info;
    mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t object = MACH_PORT_NULL;
    if (vm_region_64(mach_task_self(), &at, &len, VM_REGION_BASIC_INFO_64,
                     (vm_region_info_t)&info, &count, &object) == KERN_SUCCESS
        && at <= (vm_address_t)p && (info.protection & VM_PROT_EXECUTE))
      return p;
  }
  p = mmap(NULL, IOS_JIT_SIZE, PROT_READ | PROT_WRITE | PROT_EXEC,
           MAP_PRIVATE | MAP_ANONYMOUS | 0x0800 /* MAP_JIT */, -1, 0);
  if (p == MAP_FAILED)
    return p;
  snprintf(text, sizeof(text), "%p", p);
  setenv("IOS9_JIT_REGION", text, 1);
  return p;
}
#endif
#ifdef __MACH__
#include <errno.h>
static void *ios9_jit_alloc(size_t size)
{
  void *p = size <= IOS_JIT_SIZE ? ios_jit_region() : MAP_FAILED;
  if (p == MAP_FAILED)
    DebugMessage(M64MSG_ERROR, "ios9 dynarec: MAP_JIT refused, errno %d", errno);
  else
    DebugMessage(M64MSG_ERROR, "ios9 dynarec: JIT memory %p", p);
  return p;
}
#endif
'''.replace("\r\n", "\n").replace("\n", nl)
    mark = "void new_dynarec_init(void)"
    assert mark in s, "new_dynarec_init not found"
    s = s.replace(mark, func + nl + mark, 1)
    old = "#elif NEW_DYNAREC == NEW_DYNAREC_ARM"
    start = s.index(mark)
    at = s.index(old, start)
    s = s[:at] + "#elif defined(__MACH__) && NEW_DYNAREC == NEW_DYNAREC_ARM" + nl + \
        "  base_addr = ios9_jit_alloc(1<<TARGET_SIZE_2);" + nl + s[at:]
    write(p, s)
print("patched:", p)
# the code area can now be far from the core: give the block linkers a long-range route too
p = D + "assem_arm.c"
s = read(p)
if "(int)dyna_linker,\n  (int)dyna_linker_ds" not in s.replace("\r", ""):
    import re
    s, n = re.subn(r"(\(int\)neg_d)(\r?\n)\};", r"\1,\2  (int)dyna_linker,\2  (int)dyna_linker_ds\2};", s)
    assert n == 1, "end of jump table not found"
    write(p, s)
print("patched:", p)

# iOS: keep the JIT block when a game is closed
p = "mupen64plus-core/src/r4300/new_dynarec/new_dynarec.c"
s = read(p)
if "ios9_keep" not in s:
    old = "if (munmap (base_addr, 1<<TARGET_SIZE_2) < 0)"
    assert old in s, "munmap not found"
    write(p, s.replace(old, "/* ios9_keep */ if (ios9_keep_jit() && munmap (base_addr, 1<<TARGET_SIZE_2) < 0)", 1)
              .replace("void new_dynarec_cleanup(void)", "#ifdef __MACH__\n#define ios9_keep_jit() 0\n#else\n#define ios9_keep_jit() 1\n#endif\nvoid new_dynarec_cleanup(void)", 1))
print("patched:", p)
# Far code: a target missing from the jump table used to produce a silently broken jump.
# Leave spare room in the table and add targets to it the first time they are needed.
p = D + "assem_arm.c"
s = read(p)
if "ios9_spare" not in s:
    nl = "\r\n" if "\r\n" in s else "\n"
    old = "static u_int jump_table_symbols[] = {"
    assert old in s
    s = s.replace(old, "static u_int jump_table_symbols[384] = { /* ios9_spare */", 1)
    i = s.index("static u_int genjmp(u_int addr)")
    mark = "  assert(offset>=-33554432&&offset<33554432);"
    j = s.index(mark, i)
    add = """  if(offset<-33554432||offset>=33554432) { /* not listed yet: add it */
    int n, max=sizeof(jump_table_symbols)/4;
    for (n=19;n<max&&jump_table_symbols[n];n++) ;
    if(n==max) { DebugMessage(M64MSG_ERROR, "ios9 dynarec: jump table full"); abort(); }
    u_int *entry=(u_int *)(BASE_ADDR+(1<<TARGET_SIZE_2)-JUMP_TABLE_SIZE+n*8);
    jump_table_symbols[n]=addr;
    entry[0]=0xe51ff004; /* ldr pc,[pc,#-4] */
    entry[1]=addr;
    __clear_cache((char *)entry,(char *)(entry+2));
    offset=(int)entry-(int)out-8;
  }
""".replace("\n", nl)
    write(p, s[:j] + add + s[j:])
print("patched:", p)

# Live resolution switching for Glide64, up to the size reserved when the game loads.
def edit(p, old, new, tag, count=1):
    s = read(p)
    if tag in s: return print("already done:", p, tag)
    nl = "\r\n" if "\r\n" in s else "\n"
    old, new = old.replace("\n", nl), new.replace("\n", nl)
    assert s.count(old) >= 1, "not found in %s: %s" % (p, old)
    write(p, s.replace(old, new, count))
    print("patched:", p, tag)

p = "glide2gl/src/Glitch64/glitchmain.c"
s = read(p)
if "ios9_grResize" not in s:
    s += """
void ios9_grResize(int w, int h)
{
   width  = w;
   height = h;
   free(glide64_frameBuffer);
   free(buf);
   glide64_frameBuffer = (uint16_t*)malloc(w * h * sizeof(uint16_t));
   buf = (uint8_t*)malloc(w * h * 4);
   glViewport(0, 0, w, h);
}
"""
    write(p, s)
p = "glide2gl/src/Glide64/glidemain.c"
s = read(p)
if "ios9_glide_resize" not in s:
    s += """
void ios9_grResize(int w, int h);
void ios9_glide_resize(int w, int h)
{
   ios9_grResize(w, h);
   settings.scr_res_x = settings.res_x = w;
   settings.scr_res_y = settings.res_y = h;
   ChangeSize();
   guLoadTextures();
   ClearCache();
}
"""
    write(p, s)

p = "libretro/libretro.c"
# the buffer is the size the game loaded at: a bigger one costs speed
edit(p, "   info->geometry.max_width    = screen_width;\n   info->geometry.max_height   = screen_height;\n",
     "   if (!ios9_max_w) /* ios9_max */\n   {\n      ios9_max_w = screen_width;\n      ios9_max_h = screen_height;\n   }\n"
     "   info->geometry.max_width    = ios9_max_w;\n   info->geometry.max_height   = ios9_max_h;\n", "ios9_max */")
edit(p, "void retro_get_system_av_info(struct retro_system_av_info *info)",
     "static unsigned ios9_max_w, ios9_max_h; /* ios9_vars */\nstatic bool ios9_resize_pending;\nvoid ios9_glide_resize(int w, int h);\n\nvoid retro_get_system_av_info(struct retro_system_av_info *info)", "ios9_vars")
# a new game reserves its size again
edit(p, "   update_variables(true);\n", "   ios9_max_w = 0; /* ios9_reset */\n   update_variables(true);\n", "ios9_reset")
# notice a change of the option while running
edit(p, "      update_variables(false);\n\n      var.key = \"parallel-n64-aspectratiohint\";",
     "      {\n         unsigned old_w = screen_width, old_h = screen_height; /* ios9_change */\n         update_variables(false);\n"
     "         if (screen_width != old_w || screen_height != old_h)\n         {\n"
     "            if (gfx_plugin == GFX_GLIDE64 && screen_width <= ios9_max_w && screen_height <= ios9_max_h)\n               ios9_resize_pending = true;\n"
     "            else /* applies when the game is loaded again */\n            {\n               screen_width  = old_w;\n               screen_height = old_h;\n            }\n         }\n      }\n\n"
     "      var.key = \"parallel-n64-aspectratiohint\";", "ios9_change")
# resize inside the core's own GL state
edit(p, "            glsm_enter();\n#endif\n            break;\n         case GFX_PARALLEL:",
     "            glsm_enter();\n            if (ios9_resize_pending) /* ios9_apply */\n            {\n               struct retro_system_av_info av;\n               ios9_resize_pending = false;\n"
     "               ios9_glide_resize(screen_width, screen_height);\n               retro_get_system_av_info(&av);\n               environ_cb(RETRO_ENVIRONMENT_SET_GEOMETRY, &av.geometry);\n            }\n"
     "#endif\n            break;\n         case GFX_PARALLEL:", "ios9_apply")
edit(p, "\"Resolution (restart); ", "\"Resolution; ", "\"Resolution; ")

# Live resolution switching for Rice and GLN64 as well.
p = "gles2rice/src/Video.cpp"
s = read(p)
if "ios9_rice_resize" not in s:
    s += """
extern "C" void ios9_rice_resize(int w, int h)
{
    windowSetting.uDisplayWidth  = w;
    windowSetting.uDisplayHeight = h;
    if (status.bGameIsRunning && CRender::g_pRender)
    {
        SetVIScales();
        CRender::g_pRender->UpdateClipRectangle();
        CRender::g_pRender->SetViewportRender();
    }
}
"""
    write(p, s)
p = "gles2n64/src/OpenGL.c"
s = read(p)
if "ios9_gln64_resize" not in s:
    s += """
void ios9_gln64_resize(int w, int h)
{
   config.screen.width  = w;
   config.screen.height = h;
   OGL_UpdateScale();
   gSP.changed |= CHANGED_VIEWPORT;
   gDP.changed |= CHANGED_SCISSOR;
}
"""
    write(p, s)
p = "libretro/libretro.c"
edit(p, "void ios9_glide_resize(int w, int h);\n", "void ios9_glide_resize(int w, int h);\nvoid ios9_rice_resize(int w, int h);\nvoid ios9_gln64_resize(int w, int h);\n", "void ios9_rice_resize")
edit(p, "if (gfx_plugin == GFX_GLIDE64 && screen_width", "if ((gfx_plugin == GFX_GLIDE64 || gfx_plugin == GFX_RICE || gfx_plugin == GFX_GLN64) && screen_width", "gfx_plugin == GFX_RICE || gfx_plugin == GFX_GLN64) && screen_width")
edit(p, "               ios9_glide_resize(screen_width, screen_height);\n",
     "               if (gfx_plugin == GFX_RICE) /* ios9_pick */\n                  ios9_rice_resize(screen_width, screen_height);\n"
     "               else if (gfx_plugin == GFX_GLN64)\n                  ios9_gln64_resize(screen_width, screen_height);\n"
     "               else\n                  ios9_glide_resize(screen_width, screen_height);\n", "ios9_pick")


# Live resolution by having the frontend rebuild its buffer at exactly the new size.
import re
# ask the frontend to keep the graphics context across the rebuild
p = "libretro-common/glsm/glsm.c"
s = read(p)
# iOS replaces the context on a rebuild even if asked to keep it, and then does not say so.
# So leave it off: the core is told and reloads its textures and shaders.
print("unchanged:", p)

p = "libretro/libretro.c"
edit(p, "static bool ios9_resize_pending;\n",
     "static bool ios9_resize_pending;\nstatic bool ios9_context_lost; /* ios9_lost */\nint riceRomOpen(void);\nvoid riceRomClosed(void);\n", "ios9_lost */")
edit(p, "static void context_destroy(void)\n{\n", "static void context_destroy(void)\n{\n   ios9_context_lost = true; /* ios9_destroy */\n", "ios9_destroy")
s = read(p)
if "ios9_rebuild_on" not in s:
    nl = "\r\n" if "\r\n" in s else "\n"
    helpers = """static bool ios9_rebuild_on(void)
{
   struct retro_variable v = { "parallel-n64-liveres-rebuild", 0 };
   if (environ_cb(RETRO_ENVIRONMENT_GET_VARIABLE, &v) && v.value)
      return strcmp(v.value, "disabled") != 0;
   return true;
}

static bool ios9_rebuild(void)
{
   struct retro_system_av_info av;
   unsigned keep_w = ios9_max_w, keep_h = ios9_max_h;
   ios9_max_w = screen_width;
   ios9_max_h = screen_height;
   retro_get_system_av_info(&av);
   ios9_context_lost = false;
   if (!environ_cb(RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO, &av))
   {
      ios9_max_w = keep_w;
      ios9_max_h = keep_h;
      return false;
   }
   if (log_cb)
      log_cb(RETRO_LOG_INFO, "ios9 resize: %ux%u, graphics context %s\\n", screen_width, screen_height,
             ios9_context_lost ? "was rebuilt" : "was kept");
   return true;
}

""".replace("\n", nl)
    mark = "unsigned retro_get_region (void)"
    assert mark in s
    s = s.replace(mark, helpers + mark, 1)
    s = s.replace("static bool ios9_context_lost;", "static bool ios9_context_lost;" + nl + "static bool ios9_rebuild_on(void);" + nl + "static bool ios9_rebuild(void);", 1)
    write(p, s)
print("patched:", p, "rebuild helpers")
edit(p, "            if ((gfx_plugin == GFX_GLIDE64",
     "            if ((gfx_plugin == GFX_GLIDE64 || gfx_plugin == GFX_RICE || gfx_plugin == GFX_GLN64) && ios9_rebuild_on()) /* ios9_try */\n"
     "            {\n               if (ios9_rebuild())\n                  ios9_resize_pending = true;\n               else\n               {\n                  screen_width  = old_w;\n                  screen_height = old_h;\n               }\n            }\n"
     "            else if ((gfx_plugin == GFX_GLIDE64", "ios9_try")
# Rice has no restart code of its own: close and reopen it if the context was thrown away
edit(p, "               if (gfx_plugin == GFX_RICE) /* ios9_pick */\n",
     "               if (ios9_context_lost && gfx_plugin == GFX_RICE) /* ios9_rice_again */\n               {\n                  riceRomClosed();\n                  riceRomOpen();\n               }\n               ios9_context_lost = false;\n"
     "               if (gfx_plugin == GFX_RICE) /* ios9_pick */\n", "ios9_rice_again")
edit(p, '      { "parallel-n64-screensize",',
     '      { "parallel-n64-liveres-rebuild",\n         "Live resolution: rebuild video; enabled|disabled" },\n      { "parallel-n64-screensize",', '"parallel-n64-liveres-rebuild",\n         "Live')

# after a lost context, forget the cached graphics state before the plugin restarts
p = "libretro/libretro.c"
edit(p, "            glsm_ctl(GLSM_CTL_STATE_CONTEXT_RESET, NULL);\n",
     "            glsm_ctl(GLSM_CTL_STATE_CONTEXT_RESET, NULL);\n"
     "            if (!first_init && ios9_context_lost) /* ios9_fresh */\n            {\n"
     "               glsm_ctl(GLSM_CTL_STATE_CONTEXT_DESTROY, NULL);\n               glsm_ctl(GLSM_CTL_STATE_SETUP, NULL);\n            }\n", "ios9_fresh")

# Rice remembers some graphics objects and settings for good. Forget them when it restarts.
p = "gles2rice/src/OGLES2FragmentShaders.cpp"
edit(p, "    m_bFragmentProgramIsSupported = true;\n    m_AlphaRef = 0.0f;\n",
     "    m_bFragmentProgramIsSupported = true;\n    vertexProgram = 9999; /* ios9_shader: compile it again */\n    currentProgram = 0;\n    m_AlphaRef = 0.0f;\n", "ios9_shader")
p = "gles2rice/src/OGLRender.cpp"
edit(p, "OGLRender::OGLRender()\n{\n",
     "static bool ios9_new_view = true, ios9_new_filter = true; /* ios9_flags */\n\nOGLRender::OGLRender()\n{\n    ios9_new_view = ios9_new_filter = true;\n", "ios9_flags")
edit(p, "        if( mtex != m_curBoundTex[0] )\n        {\n",
     "        if( ios9_new_filter || mtex != m_curBoundTex[0] ) /* ios9_filter */\n        {\n            ios9_new_filter = false;\n", "ios9_filter")
edit(p, "    if( x!=mx || y!=my || width!=m_width || height!=m_height || mflag!=flag)\n    {\n",
     "    if( ios9_new_view || x!=mx || y!=my || width!=m_width || height!=m_height || mflag!=flag) /* ios9_view */\n    {\n        ios9_new_view = false;\n", "ios9_view")

# Frontends may load a game on one thread and run it on another: note the caller each time.
p = "libretro/libretro.c"
s = read(p)
if "main_thread = co_active(); co_switch(game_thread);" not in s:
    s = s.replace("co_switch(game_thread);", "main_thread = co_active(); co_switch(game_thread);")
    write(p, s)
print("patched:", p, "calling thread")

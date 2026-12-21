// SPDX-License-Identifier: GPL-3.0-or-later
// Boot harness (development tool): loads an extracted Wii game's main.dol into emulated MEM1, prepares the Wii low memory, calls
// the entry point and stops after N seconds with a watchdog report.
//
//   tosdnw_boot <extracted-game-dir> [seconds]
#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <string>
#include <thread>
#include <vector>

#include "gcrecomp/gp/gp.h"
#include "gcrecomp/hw/gc_hw.h"
#include "gcrecomp/hw/hollywood.h"
#include "gcrecomp/ios.h"
#include "gcrecomp/runtime.h"
#include "gcrecomp/threads.h"
#include "recomp_funcs.h"

void register_recompiled_functions(gcrecomp::FuncTable& table);

using namespace gcrecomp;

// The Wii AX microcode is not emulated yet, so nothing would ever call the DSP's init-complete callback that the SDK spins on
// (the flag at r13-0x7170 in this build). Until the AX HLE exists the audio initialisation completes at once, silently.
static void axinit_dsp_task(PPCContext* ctx, Memory* mem) { mem->write32(ctx->r[13] - 0x7170, 1); }

static uint32_t be32(const uint8_t* p) { return (uint32_t(p[0]) << 24) | (uint32_t(p[1]) << 16) | (uint32_t(p[2]) << 8) | p[3]; }

static bool read_file(const std::string& path, std::vector<uint8_t>& out) {
  std::ifstream in(path, std::ios::binary);
  if (!in) return false;
  out.assign(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
  return true;
}

// Copies the DOL's sections into emulated RAM. The BSS range spans sections that hold data, so it is cleared first.
static bool load_dol(const std::vector<uint8_t>& dol, uint32_t& entry) {
  if (dol.size() < 0x100) return false;
  entry = be32(&dol[0xE0]);
  const uint32_t bss_addr = be32(&dol[0xD8]), bss_size = be32(&dol[0xDC]);
  if (bss_size) std::memset(g_mem.translate(bss_addr), 0, bss_size);
  for (int i = 0; i < 18; ++i) {
    const uint32_t off = be32(&dol[4 * i]), addr = be32(&dol[0x48 + 4 * i]), size = be32(&dol[0x90 + 4 * i]);
    if (!size) continue;
    if (off + size > dol.size()) return false;
    std::memcpy(g_mem.translate(addr), &dol[off], size);
  }
  return true;
}

int main(int argc, char** argv) {
  if (argc < 2) {
    std::fprintf(stderr, "usage: %s <extracted-game-dir> [seconds]\n", argv[0]);
    return 2;
  }
  const std::string game = argv[1];
  const int seconds = argc > 2 ? std::atoi(argv[2]) : 20;

  std::vector<uint8_t> boot_bin, dol;
  if (!read_file(game + "/sys/boot.bin", boot_bin) || boot_bin.size() < 0x440 || !read_file(game + "/sys/main.dol", dol)) {
    std::fprintf(stderr, "%s is not an extracted Wii game (sys/boot.bin, sys/main.dol)\n", game.c_str());
    return 1;
  }
  if (!runtime_init(hw::WII_MEM2_SIZE)) return 1;
  GameConfig config;
  std::memcpy(config.game_id, boot_bin.data(), 4);
  std::memcpy(config.company_code, boot_bin.data() + 4, 2);
  config.disc_number = boot_bin[6];
  config.disc_version = boot_bin[7];
  config.console_type = hw::OS_CONSOLE_WII_RETAIL;
  config.mem2_size = hw::WII_MEM2_SIZE;
  config.fst_max_size = be32(&boot_bin[0x42C]);
  config.arena_lo = 0;
  init_low_memory(&g_mem, config);
  set_game_root(game + "/files");
  hollywood::init();
  ios::register_default_devices(game, game + "/../nand");
  ios::install_boot_data(&g_mem);

  uint32_t entry = 0;
  if (!load_dol(dol, entry)) {
    std::fprintf(stderr, "cannot load %s/sys/main.dol\n", game.c_str());
    return 1;
  }
  register_game_hle("__AXInitDSPTask", axinit_dsp_task);
  if (std::getenv("TOSDNW_TRACE")) trace_set_enabled(true);  // code generated with --trace: gcrecomp prints the last calls at the first bad address
  register_recompiled_functions(g_func_table);

  gp::Config gp_config;
  gp_config.screenshot_dir = std::getenv("TOSDNW_SCREENSHOT_DIR");
  if (const char* shots = std::getenv("TOSDNW_MAX_SHOTS")) gp_config.max_screenshots = std::atoi(shots);
  const bool graphics = gp::init(gp_config);
  if (!graphics) std::fprintf(stderr, "[boot] no graphics: running without a window\n");
  g_retrace_hook = [] {
    if (!gp::pump_events()) std::_Exit(0);
  };

  // Test aid: TOSDNW_PRESS="0x100@8,0x800@15" holds pad buttons (GameCube PAD_BUTTON_* bits, mapped to the Wii Remote by the KPAD
  // replacement) for 300 ms at the given seconds after the start.
  struct Press { uint16_t bits; int at_ms; };
  std::vector<Press> presses;
  if (const char* e = std::getenv("TOSDNW_PRESS")) {
    while (*e) {
      char* end = nullptr;
      const unsigned long bits = std::strtoul(e, &end, 0);
      if (*end != '@') break;
      const double sec = std::strtod(end + 1, &end);
      presses.push_back({uint16_t(bits), int(sec * 1000)});
      e = *end == ',' ? end + 1 : end;
      if (*end != ',') break;
    }
  }
  std::atomic<bool> done{false};
  std::thread watchdog([&] {
    uint64_t last_seq = 0;
    for (int t = 0; t < seconds * 10 && !done; ++t) {
      std::this_thread::sleep_for(std::chrono::milliseconds(100));
      {
        uint16_t held = 0;
        for (const Press& p : presses)
          if (t * 100 >= p.at_ms && t * 100 < p.at_ms + 300) held |= p.bits;
        g_pad_inject = held;
      }
      if (t % 50 == 49) {
        uint32_t addr = 0, lr = 0;
        const uint64_t seq = last_dispatch(&addr, &lr);
        std::fprintf(stderr, "[watchdog] %llu dispatches (%s), last entered 0x%08X from 0x%08X\n", (unsigned long long)seq,
                     seq == last_seq ? "stalled" : "moving", addr, lr);
        last_seq = seq;
      }
    }
    if (!done) {
      uint32_t addr = 0, lr = 0;
      last_dispatch(&addr, &lr);
      std::fprintf(stderr, "[watchdog] stopping after %d s; last dispatch 0x%08X from 0x%08X, r1=0x%08X lr=0x%08X\n", seconds, addr, lr,
                   g_ctx.r[1], g_ctx.lr);
      std::fprintf(stderr, "[watchdog] pc-less registers: r3=%08X r4=%08X r5=%08X r13=%08X r29=%08X r30=%08X r31=%08X\n", g_ctx.r[3], g_ctx.r[4], g_ctx.r[5],
                   g_ctx.r[13], g_ctx.r[29], g_ctx.r[30], g_ctx.r[31]);
      sched::dump_threads();
      if (const char* dump = std::getenv("TOSDNW_DUMP")) {  // TOSDNW_DUMP=0xADDR: 0x80 bytes of guest memory
        const uint32_t a = uint32_t(std::strtoul(dump, nullptr, 0));
        for (uint32_t i = 0; i < 0x80; i += 16)
          std::fprintf(stderr, "[dump] %08X: %08X %08X %08X %08X\n", a + i, g_mem.read32(a + i), g_mem.read32(a + i + 4), g_mem.read32(a + i + 8), g_mem.read32(a + i + 12));
      }
      if (const char* save = std::getenv("TOSDNW_SAVE")) {  // TOSDNW_SAVE=0xADDR,0xLEN,FILE: the bytes of guest memory at the end, written to FILE
        char file[512] = {};
        unsigned long a = 0, n = 0;
        if (std::sscanf(save, "%lx,%lx,%511s", &a, &n, file) == 3) {
          std::ofstream out(file, std::ios::binary);
          for (unsigned long i = 0; i < n; ++i) out.put(char(g_mem.read8(uint32_t(a + i))));
        }
      }
      if (const char* find = std::getenv("TOSDNW_FIND")) {  // TOSDNW_FIND=0xWORD[,0xNEXT]: the first 16 places in MEM1, then in MEM2, holding that word
        const uint32_t w = uint32_t(std::strtoul(find, nullptr, 0));
        const char* comma = std::strchr(find, ',');  // an optional second word that follows the first
        const bool two = comma != nullptr;
        const uint32_t w2 = two ? uint32_t(std::strtoul(comma + 1, nullptr, 0)) : 0;
        int found = 0;
        for (uint32_t a = 0x80000000; a < 0x81800000 && found < 16; a += 4)
          if (g_mem.read32(a) == w && (!two || g_mem.read32(a + 4) == w2)) { std::fprintf(stderr, "[find] %08X\n", a); ++found; }
        found = 0;
        for (uint32_t a = 0x90000000; a < 0x94000000 && found < 16; a += 4)
          if (g_mem.read32(a) == w && (!two || g_mem.read32(a + 4) == w2)) { std::fprintf(stderr, "[find] %08X\n", a); ++found; }
      }
      hle_dump(30);
      std::_Exit(3);
    }
  });

  std::fprintf(stderr, "[boot] entering 0x%08X\n", entry);
  g_func_table.call(entry, &g_ctx, &g_mem);
  done = true;
  watchdog.join();
  std::fprintf(stderr, "[boot] entry point returned\n");
  runtime_shutdown();
  return 0;
}

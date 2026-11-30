# G17 -- T17 Data cache
Members:\
Akanksha Singh - 250102007\
Amudalapalli Vishnupriya - 250102012\
Anuva Gupta - 250102017\
Naba Ahmed - 250102061  

## 1. Files

```text
rtl/dcache.v             The data cache (module dcache, parameter ENABLE).
tb/tb_dcache.v           Self-checking testbench for tests T17-1 to T17-8. Prints PASS or FAIL: <n> errors.
tb/stub/dmem.v           Stand-in for G15's dmem, written from the Task 15 description.
tb/stub/bus_checker.v    Stand-in for G14's bus_checker, written from the bus rules of handbook Section 8.2.
include/rv16_defs.vh     The coordinator's shared header, used unchanged.
doc/G17_README.md        README file
doc/waveform_1000.png    Waveform of first 1000ns, matching the post-synthesis timing diagram.
doc/testver.png          Tcl console showing tests run without errors.
doc/or_layout.png        OpenROAD GUI view of routed SKY130HD layout and endpoint setup slack histogram.
doc/or_slack.png         OpenROAD TCL output for design area, utilization, and worst setup/hold slack.
reports/                 Vivado utilization and timing reports.
```

## 2. Ports

Parameter: `ENABLE = 1`. All ports below are implemented.

| Port | Dir | Width | Description |
|---|---|---|---|
| clk, rst | in | 1 | Clock; synchronous active-high reset |
| inv | in | 1 | Invalidate all lines |
| s_req, s_we | in | 1 each | Slave side (from the bus, slave 0): request, write enable |
| s_addr | in | 16 | Slave address |
| s_wdata | in | 16 | Slave write data |
| s_be | in | 2 | Slave byte enables |
| s_rdata | out | 16 | Slave read data |
| s_ready | out | 1 | Transfer completes in this cycle |
| m_req, m_we | out | 1 each | Master side (to dmem): request, write enable |
| m_addr | out | 16 | Master address |
| m_wdata | out | 16 | Master write data |
| m_be | out | 2 | Master byte enables |
| m_rdata | in | 16 | Read data from dmem |
| m_ready | in | 1 | dmem transfer completes in this cycle |
| stat_hit, stat_miss | out | 1 each | One-cycle pulse per read lookup that hits / misses |

## 3. Design

The module is a direct-mapped, write-through, no-write-allocate cache between the bus (slave 0) and dmem. It holds 64 lines of four 16-bit halfwords (512 bytes). A read whose line is present completes in the same cycle with no wait states. A read whose line is absent makes the cache fetch the whole line from dmem, after which the original request completes. Writes always go to dmem.

The 15-bit RAM address is split as follows (bit 15 is 0 for slave 0 and bit 0 selects a byte, so neither is used):

| Bits | Field | Use |
|---|---|---|
| addr[14:9] | tag | which 512-byte block of RAM the line currently holds |
| addr[8:3] | index | which of the 64 lines |
| addr[2:1] | offset | which of the 4 halfwords in the line |

```text
                 read miss: s_req & ~s_we & ~hit
   rst --> [ LOOKUP ] ------------------------------> [  FILL  ] <--+
              ^                                           |  |      | m_ready & fill_cnt != 3
              |   m_ready & fill_cnt == 3                 |  +------+ (store word, fill_cnt + 1)
              +-------------------------------------------+
                  (store last word, write tag, set valid)
```

**Storage.** The data array (256 x 16) and the tag array (64 x 6) are written at the clock edge and read combinationally, and are marked `ram_style = "distributed"` so that synthesis maps them to LUT-RAM. A block-RAM read takes a clock cycle, which would remove the zero-wait hit. The 64 valid bits are separate flip-flops, because LUT-RAM cannot be cleared in one cycle and both `rst` and `inv` must clear every line at once.

**Combinational outputs.** All outputs come from one combinational block that gives every output a default value before the state-dependent cases, so no latch can be inferred. `s_ready` is gated with `s_req`, so it is never high without a request (bus rule 3).

**Fill.** In FILL, `m_req` is held at 1 and `m_addr = {0, tag, index, fill_cnt, 0}`, so the four halfwords are read in order from the start of the line (`0x0100`, `0x0102`, `0x0104`, `0x0106` for a miss at `0x0102`). They are always plain halfword reads (`m_we = 0`, `m_be = 11`). Each dmem read has one wait state, so `fill_cnt` advances only when `m_ready` is 1 and four reads take eight cycles. Together with the cycle in which the miss is detected, the request waits 9 cycles with `s_ready = 0`, as the task sheet states. After the fourth word the tag is written, the valid bit is set and the state returns to LOOKUP, where the pending request now hits.

**Retried lookup and statistics.** `stat_hit` and `stat_miss` come directly from the lookup, so each lasts one cycle. The retried lookup after a fill always hits, and the task sheet says it must not be counted. A one-bit flag, `after_fill`, is high for exactly that one cycle and keeps it out of `stat_hit`.

**Writes.** A write is passed unchanged to dmem (`m_req = s_req`, `m_we = 1`) and `s_ready` follows `m_ready`. If the line is present, the cached halfword is also updated at the completing edge, changing only the bytes selected by `s_be`. A write to a line that is not present leaves the cache unchanged. The data array has a single write port shared by fill writes and write-hit updates, which never occur in the same cycle, so it can be implemented as LUT-RAM.

**rst and inv.** `rst` clears the state machine and all valid bits; `inv` clears all valid bits. `inv` is assigned last in the clocked block, so if it coincides with the last fill word the line ends up invalid.

**ENABLE.** Implemented with `generate`. For `ENABLE = 0` the cache logic is not built and the master port is wired directly to the slave port.

## 4. Verification

`make test  ->  PASS`

| Test ID | What it checks | Result |
|---|---|---|
| T17-1 | Cold miss, then hits on all four offsets: the task-sheet diagram (miss on `0x0102`, then `0x0104` hits immediately). Checks the 9-cycle penalty, the four fill addresses in order, the stat pulses, and byte reads at odd addresses. | PASS (0 errors) |
| T17-2 | Conflict: same index, different tag replaces the line and the old line misses again. Also tags and indexes that differ in one bit, the top tag, and the last RAM address. | PASS (0 errors) |
| T17-3 | Write hit updates cache and RAM (halfword, low byte, high byte). A write miss does not allocate and does not disturb a line already in the cache. | PASS (0 errors) |
| T17-4 | 50 000 random reads and writes (halfword and byte, idle gaps, occasional `inv`) against a flat memory model. Every read is checked for data, hit or miss, and wait cycles; the RAM is compared at the end. | PASS (0 errors) |
| T17-5 | `inv` and `rst` each clear all 64 lines; also `rst` and `inv` in the middle of a fill. | PASS (0 errors) |
| T17-6 | `ENABLE = 0`: `ready` and `rdata` identical to dmem alone in every cycle, over 3 000 random transfers. | PASS (0 errors) |
| T17-7 | `bus_checker` on the slave port (52 000 transfers) and the master port (88 565 transfers) during all tests: `error_count = 0` on both ports. | PASS (0 errors) |
| T17-8 | Hit rate for memcpy and matrix-multiply access patterns. | PASS |

Waveform:\
![](waveform_1000.png)
Test Verification:\
![](doc/testver.png)

Lint (`make lint`): no warnings from `verilator --lint-only -Wall` for `ENABLE = 1` and `ENABLE = 0`. Every read in `tb_dcache.v` is compared against three references: a flat memory model (the data), a small behavioural model of the cache (hit or miss, wait cycles, and the number and order of dmem accesses), and the figures from the task sheet (for example the 9-cycle miss). `tb_dcache_simple.v` is a plain testbench for reading the behaviour by eye; its output lines for the cases above agree with the table.

## 5. Synthesis (Basys 3 / ZCU104, 50 MHz)

| LUT | FF | LUTRAM | BRAM | DSP | worst path (ns) | path description |
|---|---|---|---|---|---|---|
| 236 | 68 | <1% | 0 | 0 | 8.120 | Setup WNS = 11.880 ns |

- **Timing summary (20.0 ns clock period):**\
Setup passes with `WNS = 11.880 ns` and `TNS = 0.000 ns` (`0 / 863` failing endpoints).\
 Pulse width passes with `WPWS = 9.468 ns` (`0 / 155` failing).\
 Post-synthesis hold reports `WHS = -0.794 ns` (`THS = -492.460 ns`, `808 / 863` failing endpoints) prior to place-and-route.
- **Utilization note:** `IO = 111 / 360` (`30.83%`) because I/O buffers were synthesized; the available resource totals (`230,400` LUTs, `460,800` FFs) are from the ZCU104 UltraScale+ board.

## 6. Task-specific items

**Hit rate (T17-8).** Since we didn't have G23's programs, we used synthetic access patterns as a stand-in and G23's programs were reproduced in the testbench and the `stat_hit` / `stat_miss` pulses were counted. 

| Pattern | Reads | Hits | Misses | Hit rate |
|---|---|---|---|---|
| memcpy (256 halfwords, 0x1000 to 0x2000) | 256 | 192 | 64 | 75.0 % |
| matmul (8 x 8; A at 0x1000, B at 0x1100, C at 0x1200) | 1024 | 992 | 32 | 96.8 % |

- memcpy: a straight stream where each 4-halfword line costs one miss followed by three hits (64 misses in 256 reads). The destination writes bypass the cache (no write allocate), so they are not reads and do not disturb the source lines.
- Matrix multiply: A and B each occupy 16 lines and map to different indexes (A: 0 to 15, B: 32 to 47), so both matrices stay resident without conflict while the loops re-read them (16 + 16 = 32 misses in 1024 reads).

**Miss penalty.** A read that misses waits 9 cycles (1 lookup cycle + 4 dmem reads of 2 cycles each) and completes in the 10th. A hit waits 0 cycles.

**ASIC layout (OpenROAD).** Post-route physical implementation was completed using OpenROAD-flow-scripts on the `sky130hd` standard-cell library (`li1` through `met5` routing stack) with post-route parasitic extraction.

| Metric | Value |
|---|---|
| Platform / PDK | SKY130HD (`sky130hd`) |
| Clock period / target frequency | `20.0 ns` (`50 MHz`, clock `clk`) |
| Design area | `198,324 um^2` |
| Core utilization | `40 %` |
| Worst setup slack (`report_worst_slack -max`) | `+9.50 ns` (all constrained endpoints in `10–20 ns` positive slack range) |
| Worst hold slack (`report_worst_slack -min`) | `+0.46 ns` |
| Layout & timing artifacts | `results/sky130hd/dcache/base/6_final.odb` (`6_final.sdc`, `6_final.spef`, `6_final.gds`) |

![](doc/or_layout.png)

![](doc/or_slack.png)
## 7. Known issues

- Verification used stand-in models of dmem (G15) and bus_checker (G14), written from the handbook text because the real modules were not available. The cache has not been run against the real ones.
- The T17-8 hit rates use synthetic access patterns standing in for G23's programs.
- If `inv` arrives in the same cycle as the last word of a fill, the line is left invalid. The task sheet does not define this case and it is not tested.
- The cache assumes the master holds `s_req` and `s_addr` steady until `s_ready` (bus rule 1). A master that dropped the request or changed the address during a fill would corrupt the line being filled.
- The OpenROAD `sky130hd` run completed through post-route parasitic extraction with positive setup (`+9.50 ns`) and hold (`+0.46 ns`) slack, but the GUI timing chart reports `30` unconstrained pins (ports without explicit input/output delay bounds).
- Target FPGA Board Selection: The task specification left the target FPGA board ambiguous, so the Zynq UltraScale+ ZCU104 was selected as the synthesis target for the FPGA wrapper (`fpga_top`).
- FPGA Hold Timing Violation (`WHS = -0.794 ns`): In the ZCU104 post-implementation timing report, hold violations occur across 808 endpoints due to clock skew introduced when deriving/routing the 50 MHz clock in the FPGA wrapper without an explicit global clock buffer (`BUFG_PS` / `BUFGCE`), combined with short register-to-register paths across the distributed cache storage elements. In contrast, the standalone `dcache` module passes post-route timing cleanly in the OpenROAD SKY130HD ASIC flow (`+9.50 ns` setup slack, `+0.46 ns` hold slack) following dedicated Clock Tree Synthesis (CTS).

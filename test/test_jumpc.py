# SPDX-License-Identifier: Apache-2.0
#
# From ver_env/tests/test_jumpc.v: sequencer JUMP / JUMPC in thread 0.

import os

import cocotb
from cocotb.triggers import FallingEdge

from common import (
    CFG,
    CFG_WR_LOCK,
    TIMREG,
    bus_write,
    busy,
    ram_dat,
    reg_addr,
    run,
    start,
)


# Sequencer JUMP / JUMPC (test_jumpc.v). The address trace needs the RTL's
# internal signals, so the test is skipped in the gate level simulation.
OP_NOP, OP_JUMP, OP_JUMPC = 0b000, 0b100, 0b101


def jword(op, jaddr, bsy=1, irq=0, ldtim=0, tctim=0):
    """Micro-code word: opcode, JADDR, BSY, IRQ, LDTIM, the TCTIM input
    flag; the serial outputs off (SDOE, SDIE, SCLKOE, SFRMOE = 1)."""
    return ((op << 29) | (jaddr << 21) | (tctim << 18) | (bsy << 15) | (irq << 14) | (ldtim << 13)
            | (1 << 8) | (1 << 7) | (1 << 6) | (1 << 4))


@cocotb.test(skip=os.environ.get("GATES") == "yes")
async def test_jumpc(dut):
    """test_jumpc.v: JUMPC taken when its condition (the timer pulse) is true
    that clock, falls through when false; JUMP lands on its own JADDR even
    when the word before holds another; the sequencer ends idle at @000."""
    await start(dut)
    for a, w in ram_dat().items():
        await bus_write(dut, True, a, w)
    rc = dut.user_project.ips_inst.g_thread[0].ips_thread.ips_seq.ips_ram_ctrl
    visited = set()
    seen = {}

    async def trace():
        while True:
            await FallingEdge(dut.clk)
            if rc.wr_lock.value == 1:
                a = rc.ram_addr_inc.value.to_unsigned()
                visited.add(a)
                if a == 0xF8:
                    seen["f8"] = rc.ram_rdata.value.to_unsigned()

    # @E0 load the timer; @E1 JUMPC TCTIM -> @E8; @E2 not taken; @E8 taken
    # @F0 NOP holding JADDR 0x55; @F1 JUMP -> @F8; @F8 holds JADDR 0xA5
    prog = {
        0xE0: jword(OP_NOP, 0x00, ldtim=1),
        0xE1: jword(OP_JUMPC, 0xE8, tctim=1),
        0xE2: jword(OP_NOP, 0x00),
        0xE3: jword(OP_JUMP, 0x00, irq=1),
        0xE8: jword(OP_NOP, 0x00),
        0xE9: jword(OP_JUMP, 0x00, irq=1),
        0x55: jword(OP_NOP, 0x00),
        0xF0: jword(OP_NOP, 0x55),
        0xF1: jword(OP_JUMP, 0xF8),
        0xF8: jword(OP_NOP, 0xA5),
        0xF9: jword(OP_JUMP, 0x00, irq=1),
    }
    for a, w in prog.items():
        await bus_write(dut, True, a, w)
    await bus_write(dut, False, reg_addr(0, CFG), CFG_WR_LOCK)  # hand the SRAM to the sequencer
    cocotb.start_soon(trace())

    async def run_routine(addr):
        visited.clear()
        await run(dut, 0, addr)
        for _ in range(50):
            if not await busy(dut, 0):
                return
        assert False, f"routine @{addr:02X} did not finish"

    await bus_write(dut, False, reg_addr(0, TIMREG), 0)  # timer pulses as @E1 runs
    await run_routine(0xE0)
    assert {0xE1, 0xE8} <= visited and 0xE2 not in visited, f"JUMPC taken: visited {sorted(visited)}"

    await bus_write(dut, False, reg_addr(0, TIMREG), 50)  # pulses 50 clocks later
    await run_routine(0xE0)
    assert 0xE2 in visited and 0xE8 not in visited, f"JUMPC not taken: visited {sorted(visited)}"

    await run_routine(0xF0)
    assert 0xF8 in visited, f"JUMP: visited {sorted(visited)}"
    assert seen.get("f8") == prog[0xF8], f"word run at @F8: {seen.get('f8')}, expected 0x{prog[0xF8]:08x}"
    assert rc.ram_addr_inc.value.to_unsigned() == 0, "sequencer should be back at @000"

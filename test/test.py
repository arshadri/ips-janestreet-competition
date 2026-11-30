# SPDX-License-Identifier: Apache-2.0
#
# cocotb tests for the IPS through the A_D programming bus.
#
# Bus timing, same as ver_env/adbus/adbus.v. All signals change just after a
# rising clock edge.
#   Address beat: PROG = 1, RW, REG_SRAM and ALE = 1 for one clock, word
#                 address on uio_in.
#   Write:        the four data bytes, LSB first, one per clock after the
#                 address beat.
#   Read:         two turnaround clocks, then the four bytes, LSB first, on
#                 uio_out (uio_oe = 0xFF), one per clock.
#   Then all signals idle for four clocks.
# Register word address = {thread[2:0], register[4:0]}.

import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge

# ui_in bits
ALE = 1 << 0
RW = 1 << 1  # read = 1
PROG = 1 << 2
REG_SRAM = 1 << 3  # SRAM = 1, register = 0

IDLE = 4  # idle clocks after every bus cycle
RD_TURN = 2  # clocks between the address beat and the read data

NTHR = 3  # threads (NTHR in src/ips.v)

# Register word addresses (src/ips_defs.vh)
CLKGEN_VAL = 0x01
DATAT = 0x08
TIMREG = 0x0A


async def start(dut):
    # 20 ns clock (50 MHz), as CLOCK_PERIOD in src/config.json
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 5)


async def bus_addr(dut, read, sram, addr):
    ctl = PROG | (RW if read else 0) | (REG_SRAM if sram else 0)
    dut.ui_in.value = ctl | ALE
    dut.uio_in.value = addr
    await RisingEdge(dut.clk)
    dut.ui_in.value = ctl
    return ctl


async def bus_end(dut):
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    await ClockCycles(dut.clk, IDLE)


async def bus_write(dut, sram, addr, data):
    await bus_addr(dut, False, sram, addr)
    for b in range(4):
        dut.uio_in.value = (data >> (8 * b)) & 0xFF
        await RisingEdge(dut.clk)
    await bus_end(dut)


async def bus_read(dut, sram, addr):
    await bus_addr(dut, True, sram, addr)
    dut.uio_in.value = 0
    await ClockCycles(dut.clk, RD_TURN)
    data = 0
    for b in range(4):
        await FallingEdge(dut.clk)
        assert dut.uio_oe.value.to_unsigned() == 0xFF, "IPS is not driving the A_D bus"
        data |= dut.uio_out.value.to_unsigned() << (8 * b)
        await RisingEdge(dut.clk)
    await bus_end(dut)
    return data


def reg_addr(thr, reg):
    return (thr << 5) | (reg & 0x1F)


def pattern(thr, reg):
    # Distinct value per thread and register, as in ver_env/tests/test_regs.v
    return (0xA << 28) | (thr << 24) | (reg << 16) | (0x2D << 9) | (thr << 6) | reg


@cocotb.test()
async def test_reset_outputs(dut):
    """After reset the IPS leaves the A_D bus alone and UART TX idles high."""
    await start(dut)
    assert dut.uio_oe.value.to_unsigned() == 0x00
    assert dut.uo_out.value.to_unsigned() & 0x40, "UART TX (uo_out[6]) should idle high"


@cocotb.test()
async def test_registers(dut):
    """Register write/read in every thread; a write reaches only its own thread."""
    await start(dut)
    regs = (CLKGEN_VAL, TIMREG, DATAT)
    for t in range(NTHR):
        for r in regs:
            await bus_write(dut, False, reg_addr(t, r), pattern(t, r))
    for t in range(NTHR):
        for r in regs:
            got = await bus_read(dut, False, reg_addr(t, r))
            exp = pattern(t, r)
            assert got == exp, f"thread {t} reg 0x{r:02x}: read 0x{got:08x}, expected 0x{exp:08x}"


@cocotb.test()
async def test_sram(dut):
    """Micro-code SRAM write/read through the A_D bus (reads come from thread 0)."""
    await start(dut)
    random.seed(1)
    addrs = [0x00, 0x01, 0x55, 0xAA, 0xFE, 0xFF] + random.sample(range(2, 0xFE), 10)
    words = {a: random.getrandbits(32) for a in addrs}
    for a, w in words.items():
        await bus_write(dut, True, a, w)
    for a, w in words.items():
        got = await bus_read(dut, True, a)
        assert got == w, f"SRAM 0x{a:02x}: read 0x{got:08x}, expected 0x{w:08x}"

# SPDX-License-Identifier: Apache-2.0
#
# From ver_env/tests/test_regs.v: routine address register reset values, and
# micro-code SRAM load / write / restore. (Register write/read and thread
# isolation are test_registers in test.py.) Unlike the Verilog harness, the
# SRAM is not preloaded with ram.dat after reset: the test loads it over the
# A_D bus.

import cocotb

from common import (
    NTHR,
    bus_read,
    bus_write,
    ram_dat,
    reg_addr,
    start,
)


# Routine start address registers and their reset values (src/ips_regs.v):
# {1'b0, a[7:0], 2'h0, 1'b0, b[7:0], 3'h0, 1'b0, c[7:0]}
UTRA, URRA, STRA1, STRA2, SRRA1, SRRA2 = range(0x02, 0x08)


def routine_addrs(a, b, c):
    return (a << 23) | (b << 12) | c


ROUTINE_RESET = {
    UTRA: routine_addrs(0x20, 0x10, 0x60),  # OUART, SUART, UART transmit
    URRA: routine_addrs(0x50, 0x40, 0x70),  # OUART, SUART, UART receive
    STRA1: routine_addrs(0x80, 0x38, 0x30),  # I2S, I2C, SPI transmit
    STRA2: routine_addrs(0x00, 0xA0, 0x90),  # -, PROP, OWI transmit
    SRRA1: routine_addrs(0xD0, 0xC0, 0xB0),  # I2S, I2C, SPI receive
    SRRA2: routine_addrs(0x00, 0xF0, 0xE0),  # -, PROP, OWI receive
}


@cocotb.test()
async def test_regs_reset(dut):
    """test_regs.v part 1: reset values of the routine address registers in
    every thread. (Part 2, register write/read and thread isolation, is
    test_registers.)"""
    await start(dut)
    for t in range(NTHR):
        for r, want in ROUTINE_RESET.items():
            got = await bus_read(dut, False, reg_addr(t, r))
            assert got == want, f"thread {t} reg 0x{r:02x} after reset: 0x{got:08x}, expected 0x{want:08x}"


@cocotb.test()
async def test_sram_microcode(dut):
    """test_regs.v parts 3-4: ram.dat loaded over the A_D bus reads back;
    the top 16 words written with other values read back, then restored."""
    await start(dut)
    words = ram_dat()
    for a, w in words.items():
        await bus_write(dut, True, a, w)
    for a in range(16):
        if a in words:
            got = await bus_read(dut, True, a)
            assert got == words[a], f"SRAM 0x{a:02x} after loading ram.dat: 0x{got:08x}, expected 0x{words[a]:08x}"
    top = [255 - i for i in range(16)]
    other = {a: (~words.get(a, 0) ^ (i * 0x01010101)) & 0xFFFFFFFF for i, a in enumerate(top)}
    for a in top:
        await bus_write(dut, True, a, other[a])
    for a in top:
        got = await bus_read(dut, True, a)
        assert got == other[a], f"SRAM 0x{a:02x} write/read: 0x{got:08x}, expected 0x{other[a]:08x}"
    for a in top:
        await bus_write(dut, True, a, words.get(a, 0))
    for a in top:
        got = await bus_read(dut, True, a)
        assert got == words.get(a, 0), f"SRAM 0x{a:02x} restore: 0x{got:08x}, expected 0x{words.get(a, 0):08x}"

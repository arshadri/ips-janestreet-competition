# SPDX-License-Identifier: Apache-2.0
#
# From ver_env/tests/test_spi.v: thread 2 as SPI master against an AT25DF041A
# serial flash model.

import cocotb
from cocotb.triggers import ClockCycles

from common import (
    CFG_CLK_POL,
    CFG_SHFT_POL,
    CLKGEN_VAL,
    MD_SPI_MSTR,
    SPI_HALF_SCK,
    SPI_T_CS,
    TIMREG,
    bus_write,
    reg_addr,
    set_mode,
    spi_xfer,
    start_traffic,
    uo,
)
from models import SpiFlash


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_spi_flash(dut):
    """test_spi.v: thread 2 as SPI master against an AT25DF041A model. Mode 0:
    JEDEC ID, status register at power-up (all sectors protected), Write
    Enable (WEL), Unprotect Sector 0, Read Array. Mode 3: Read Array and JEDEC
    ID. Every transaction: 16 SCK edges per byte, only while CS is low; CS
    high and SCK at CPOL afterwards."""
    thr = 2
    pads = await start_traffic(dut)
    memory = {0x100 + i: b for i, b in enumerate([0xA5, 0x5A, 0xC3, 0x3C, 0x96])}
    flash = pads.attach(SpiFlash(memory))
    await bus_write(dut, False, reg_addr(thr, CLKGEN_VAL), SPI_HALF_SCK)
    await bus_write(dut, False, reg_addr(thr, TIMREG), SPI_T_CS)

    async def xfer(tx, cpol):
        got = await spi_xfer(dut, flash, tx, thr)
        assert uo(dut) & 0x03 == 0x01 | (cpol << 1), "after a transfer: CS high, SCK at CPOL"
        return got

    async def read_status():
        got = await xfer([0x05, None], 0)
        assert got[0] == 0x05, f"status: opcode echo 0x{got[0]:02x}"
        return got[1]

    async def read_array(cpol, addr):
        hdr = [0x03, addr >> 16, (addr >> 8) & 0xFF, addr & 0xFF]
        got = await xfer(hdr + [None] * 4, cpol)
        exp = hdr + [memory[addr + i] for i in range(4)]
        assert got == exp, f"read 0x{addr:06x}: DATAR {[hex(g) for g in got]}, expected {[hex(e) for e in exp]}"

    async def jedec_id(cpol):
        got = await xfer([0x9F, None, None, None, None], cpol)
        assert got == [0x9F] + SpiFlash.JEDEC_ID, f"JEDEC ID: DATAR {[hex(g) for g in got]}"

    await set_mode(dut, thr, MD_SPI_MSTR)
    await ClockCycles(dut.clk, 20)
    assert uo(dut) & 0x03 == 0x01, "mode 0 idle: CS high, SCK low"
    await jedec_id(0)

    status = await read_status()
    assert status == flash.status, f"status 0x{status:02x}, model 0x{flash.status:02x}"
    assert (status >> 2) & 3 == 3, f"status 0x{status:02x}: all sectors should be protected"

    assert await xfer([0x06], 0) == [0x06], "WREN: opcode echo"
    assert (await read_status()) & 0x02, "status: WEL should be set"

    assert await xfer([0x39, 0x00, 0x00, 0x00], 0) == [0x39, 0x00, 0x00, 0x00], "UNPROTECT: echo"
    assert not flash.protected[0], "flash: sector 0 should be unprotected"
    status = await read_status()
    assert (status >> 2) & 3 == 1, f"status 0x{status:02x}: some sectors should be protected"

    await read_array(0, 0x000100)

    await set_mode(dut, thr, MD_SPI_MSTR, CFG_CLK_POL | CFG_SHFT_POL)
    await ClockCycles(dut.clk, 20)
    assert uo(dut) & 0x03 == 0x03, "mode 3 idle: CS high, SCK high"
    await read_array(1, 0x000101)
    await jedec_id(1)

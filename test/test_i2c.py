# SPDX-License-Identifier: Apache-2.0
#
# From ver_env/tests/test_i2c.v: thread 1 as I2C master against a 24LC64
# EEPROM model.

import cocotb
from cocotb.triggers import ClockCycles

from common import (
    CFG_CLK_POL,
    CFG_SHFT_RST,
    CLKGEN_VAL,
    DATAR,
    DATAT,
    DATAT_RS,
    I2C_HALF_SCL,
    I2C_THR,
    I2C_T_SETUP,
    MD_I2C_MSTR,
    STAT_BSY,
    STAT_RXE,
    STAT_TXE,
    TIMREG,
    bus_read,
    bus_write,
    expect_datar,
    i2c_bus_idle,
    i2c_xfer,
    reg_addr,
    run,
    set_mode,
    start_traffic,
    stat,
    wait_for,
)
from models import I2cEeprom


# I2C master per byte (test_i2c.v): the host starts one routine per step and
# keeps off the A_D bus while it runs (SDA is A_D bus bit 1). A routine is
# over once SCL and SDA have been quiet for longer than any wait inside it.
I2C_STOPADDR = 0x38
I2C_RSTADDR = 0xC0
I2C_STARTADDR = 0xC5
I2C_BYTEADDR = 0xC8
I2C_QUIET = 4 * (I2C_HALF_SCL + 1) + 2 * I2C_T_SETUP


@cocotb.test(timeout_time=20, timeout_unit="ms")
async def test_i2c_eeprom(dut):
    """test_i2c.v: thread 1 as I2C master at 400 kHz against a 24LC64 model,
    first with one routine per step (START, byte, repeated START, STOP): a
    3-byte write, a random read (ACK, ACK, NACK), a NACKed chip address; then
    whole transfers with I2C_XFERADDR: write, random read, early stop on a
    NACK with the unsent bytes flushed. Exactly 8 STARTs (2 repeated) and 6
    STOPs appear on the bus."""
    pads = await start_traffic(dut)
    eeprom = pads.attach(I2cEeprom())
    await bus_write(dut, False, reg_addr(I2C_THR, CLKGEN_VAL), I2C_HALF_SCL)
    await bus_write(dut, False, reg_addr(I2C_THR, TIMREG), I2C_T_SETUP)
    cfg = CFG_CLK_POL
    await set_mode(dut, I2C_THR, MD_I2C_MSTR, cfg)
    await ClockCycles(dut.clk, 20)
    assert i2c_bus_idle(dut, pads), "I2C bus should be idle at the start"

    async def routine(addr):
        t0 = pads.clocks
        await run(dut, I2C_THR, addr)
        await wait_for(
            dut, lambda: eeprom.last_change > t0 and pads.clocks - eeprom.last_change > I2C_QUIET,
            20000, f"routine @{addr:02X} to finish",
        )
        s = await stat(dut, I2C_THR)
        assert not s & STAT_BSY, f"routine @{addr:02X} should have finished"
        return s

    async def byte_op(addr, tx):
        """Send / receive one byte; returns DATAR {ACK bit, data}."""
        await bus_write(dut, False, reg_addr(I2C_THR, DATAT), tx)
        s = await routine(addr)
        assert not s & STAT_RXE, f"routine @{addr:02X}: no byte received"
        return (await bus_read(dut, False, reg_addr(I2C_THR, DATAR))) & 0x1FF

    async def wr_byte(addr, data):
        rx = await byte_op(addr, 0x100 | data)
        assert rx == data, f"write 0x{data:02x}: DATAR 0x{rx:03x}, expected ACK (0x{data:03x})"

    async def stop():
        await routine(I2C_STOPADDR)
        assert i2c_bus_idle(dut, pads), "I2C bus should be idle after STOP"

    # 1. Write 0x5A 0xC3 0x7E at 0x0123
    for addr, data in ((I2C_STARTADDR, 0xA0), (I2C_BYTEADDR, 0x01), (I2C_BYTEADDR, 0x23),
                       (I2C_BYTEADDR, 0x5A), (I2C_BYTEADDR, 0xC3), (I2C_BYTEADDR, 0x7E)):
        await wr_byte(addr, data)
    await stop()
    assert [eeprom.memory.get(0x123 + i) for i in range(3)] == [0x5A, 0xC3, 0x7E], "EEPROM after byte writes"

    # 2. Random read: address, repeated START, read with ACK, ACK, NACK
    for addr, data in ((I2C_STARTADDR, 0xA0), (I2C_BYTEADDR, 0x01), (I2C_BYTEADDR, 0x23), (I2C_RSTADDR, 0xA1)):
        await wr_byte(addr, data)
    for tx, want in ((0x0FF, 0x05A), (0x0FF, 0x0C3), (0x1FF, 0x17E)):
        rx = await byte_op(I2C_BYTEADDR, tx)
        assert rx == want, f"random read: DATAR 0x{rx:03x}, expected 0x{want:03x}"
    await stop()

    # 3. Nobody at chip address 1
    rx = await byte_op(I2C_STARTADDR, 0x1A2)
    assert rx & 0x100, "control byte 0xA2 should be NACKed"
    await stop()

    # 5. One-routine write of 0x11 0x22 0x33 at 0x0123
    await i2c_xfer(dut, pads, eeprom, [0x1A0, 0x101, 0x123, 0x111, 0x122, 0x133])
    assert await stat(dut, I2C_THR) & STAT_TXE, "TX FIFO should be empty"
    await expect_datar(dut, I2C_THR, [0x0A0, 0x001, 0x023, 0x011, 0x022, 0x033], 0x1FF, "I2C XFER write")
    assert [eeprom.memory.get(0x123 + i) for i in range(3)] == [0x11, 0x22, 0x33], "EEPROM after XFER write"

    # 6. One-routine random read; DATAT[9] on the read control byte
    await i2c_xfer(dut, pads, eeprom, [0x1A0, 0x101, 0x123, DATAT_RS | 0x1A1, 0x0FF, 0x0FF, 0x1FF])
    await expect_datar(dut, I2C_THR, [0x0A0, 0x001, 0x023, 0x0A1, 0x011, 0x022, 0x133], 0x1FF, "I2C XFER read")

    # 7. NACK: the transfer stops after the control byte; flush the rest
    await i2c_xfer(dut, pads, eeprom, [0x1A2, 0x100, 0x100])
    await expect_datar(dut, I2C_THR, [0x1A2], 0x1FF, "I2C XFER NACK")
    assert not await stat(dut, I2C_THR) & STAT_TXE, "unsent bytes should stay in the TX FIFO"
    await set_mode(dut, I2C_THR, MD_I2C_MSTR, cfg | CFG_SHFT_RST)
    assert await stat(dut, I2C_THR) & STAT_TXE, "CFG[31] should flush the TX FIFO"

    # 8. Only the START / STOP conditions asked for
    assert (eeprom.starts, eeprom.stops) == (8, 6), f"START/STOP conditions: {eeprom.starts}/{eeprom.stops}, expected 8/6"

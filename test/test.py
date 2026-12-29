# SPDX-License-Identifier: Apache-2.0
#
# cocotb tests for the IPS through the A_D programming bus: reset state,
# registers and SRAM, protocol pin routing, and SPI / I2C / UART traffic
# against the pin-level models in models.py. Shared helpers are in common.py;
# the tests translated from ver_env/tests are in test_*.py.

import random

import cocotb
from cocotb.triggers import ClockCycles

from common import (
    CFG_CLK_POL,
    CFG_SHFT_POL,
    CFG_SHFT_RST,
    CLKGEN_VAL,
    DATAT,
    DATAT_RS,
    I2C_HALF_SCL,
    I2C_THR,
    I2C_T_SETUP,
    MD_I2C_MSTR,
    MD_I2C_SLV,
    MD_I2S_MSTR,
    MD_I2S_SLV,
    MD_NONE,
    MD_PCM_MSTR,
    MD_PCM_SLV,
    MD_SPI_MSTR,
    MD_SPI_SLV,
    MD_UART,
    MD_UNUSED,
    MD_USB_HOST,
    MD_USB_TRGT,
    NTHR,
    P_DATA_OUT,
    P_FRAME_HIGH,
    P_FRAME_LOW,
    P_IDLE,
    P_WAIT_LOW,
    SPI_HALF_SCK,
    SPI_THR,
    SPI_T_CS,
    STAT_BSY,
    STAT_TXE,
    TIMREG,
    UART_TXADDR,
    UO_IDLE,
    bus_end,
    bus_read,
    bus_write,
    busy,
    expect_datar,
    i2c_bus_idle,
    i2c_xfer,
    pattern,
    pins,
    reg_addr,
    run,
    set_mode,
    spi_xfer,
    start,
    start_pins,
    start_traffic,
    stat,
    uio_oe,
    uo,
    wait_for,
)
from models import I2cEeprom, SpiFlash, Uart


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


@cocotb.test()
async def test_pins_idle_per_mode(dut):
    """With the engine idle, each mode drives only its own output pins:
    the master clock, chip select and frame outputs at their idle levels."""
    # uo_out per mode: SPI CS_N = uo[0], SPI SCK = uo[1], I2S frame = uo[2],
    # I2C SCL = uo[3], I2S MCLK = uo[4], I2S BCLK = uo[5], UART TX = uo[6]
    expect = {
        MD_NONE: UO_IDLE,
        MD_SPI_MSTR: UO_IDLE | 0x01,  # CS_N high, SCK low (CPOL = 0)
        MD_SPI_SLV: UO_IDLE,
        MD_I2C_MSTR: UO_IDLE | 0x08,  # SCL high
        MD_I2C_SLV: UO_IDLE,
        MD_PCM_MSTR: UO_IDLE | 0x24,  # frame and BCLK high, MCLK low
        MD_PCM_SLV: UO_IDLE,
        MD_I2S_MSTR: UO_IDLE | 0x24,
        MD_I2S_SLV: UO_IDLE,
        MD_UART: UO_IDLE,
        MD_UNUSED: UO_IDLE,
        MD_USB_HOST: UO_IDLE,  # ULPI CS low
        MD_USB_TRGT: UO_IDLE,
    }
    await start_pins(dut)
    for md, exp in expect.items():
        await set_mode(dut, 0, md)
        assert uo(dut) == exp, f"mode {md}: uo_out 0x{uo(dut):02x}, expected 0x{exp:02x}"
        assert uio_oe(dut) == 0x00, f"mode {md}: uio_oe 0x{uio_oe(dut):02x}, expected 0x00"
    # SPI clock polarity: CPOL = 1 idles SCK high
    await set_mode(dut, 0, MD_SPI_MSTR, CFG_CLK_POL)
    assert uo(dut) == UO_IDLE | 0x03, f"SPI CPOL = 1: uo_out 0x{uo(dut):02x}"


@cocotb.test()
async def test_pins_output_enables(dut):
    """The engine's data and frame outputs reach the right uio pin in each
    mode, and mode 10 (formerly Ethernet) drives nothing, in any thread."""
    await start_pins(dut)
    # (mode, program, expected uio_oe, expected uo_out)
    cases = [
        (MD_SPI_MSTR, P_DATA_OUT, 0x01, UO_IDLE),  # SDIO driven, CS_N low
        (MD_SPI_SLV, P_DATA_OUT, 0x01, UO_IDLE),
        (MD_I2S_MSTR, P_DATA_OUT, 0x08, UO_IDLE | 0x24),  # SD out on uio[3]
        (MD_I2S_SLV, P_DATA_OUT, 0x08, UO_IDLE),
        (MD_PCM_MSTR, P_DATA_OUT, 0x08, UO_IDLE | 0x24),
        (MD_I2C_MSTR, P_FRAME_LOW, 0x02, UO_IDLE | 0x08),  # SDA pulled low
        (MD_I2C_SLV, P_FRAME_LOW, 0x02, UO_IDLE),
        (MD_I2C_MSTR, P_FRAME_HIGH, 0x00, UO_IDLE | 0x08),  # SDA released
        (MD_I2S_MSTR, P_FRAME_LOW, 0x00, UO_IDLE | 0x20),  # frame low
        (MD_NONE, P_DATA_OUT, 0x00, UO_IDLE),
        (MD_UNUSED, P_DATA_OUT, 0x00, UO_IDLE),
        (MD_UNUSED, P_FRAME_LOW, 0x00, UO_IDLE),
        (MD_USB_HOST, P_DATA_OUT, 0x00, UO_IDLE),
    ]
    for t in range(NTHR):
        for md, prog, exp_oe, exp_uo in cases:
            await set_mode(dut, t, md)
            await run(dut, t, prog)
            assert uio_oe(dut) == exp_oe, (
                f"thread {t} mode {md} program 0x{prog:02x}: "
                f"uio_oe 0x{uio_oe(dut):02x}, expected 0x{exp_oe:02x}"
            )
            assert uo(dut) == exp_uo, (
                f"thread {t} mode {md} program 0x{prog:02x}: "
                f"uo_out 0x{uo(dut):02x}, expected 0x{exp_uo:02x}"
            )
            if exp_oe == 0x02:
                assert dut.uio_out.value.to_unsigned() & 0x02 == 0, "I2C SDA should be driven low"
        await set_mode(dut, t, MD_NONE)
        await run(dut, t, P_IDLE)


async def check_busy(dut, expect, what):
    for t, exp in enumerate(expect):
        got = await busy(dut, t)
        assert got == exp, f"{what}: thread {t} busy = {got}, expected {exp}"


@cocotb.test()
async def test_pins_input_routing(dut):
    """Each serial input pin reaches only the thread that owns its interface.
    Every thread waits for its serial input to go low; driving one pin low at a
    time must release only the owning thread."""
    await start_pins(dut, gpi=0xF, uio=0xFF)
    await set_mode(dut, 0, MD_SPI_MSTR)
    await set_mode(dut, 1, MD_I2C_MSTR)
    await set_mode(dut, 2, MD_I2S_SLV)
    for t in range(NTHR):
        await run(dut, t, P_WAIT_LOW)
    await check_busy(dut, (1, 1, 1), "all inputs high")

    # Pins no thread listens to in these modes (gpi[0] is UART RX)
    pins["gpi"], pins["uio"] = 0x0, 0x07  # gpi[3:0] and uio[7:3] low
    await bus_end(dut)
    await check_busy(dut, (1, 1, 1), "unused pins low")

    for pin, released in ((1, (1, 0, 1)), (2, (1, 0, 0)), (0, (0, 0, 0))):
        pins["uio"] &= ~(1 << pin)
        await bus_end(dut)
        await check_busy(dut, released, f"uio[{pin}] low")

    # Two threads in SPI: only the lower numbered one gets SDIO. UART RX goes
    # to thread 2, which held the Ethernet MAC before.
    await start_pins(dut, gpi=0xF, uio=0xFF)
    await set_mode(dut, 0, MD_SPI_SLV)
    await set_mode(dut, 1, MD_SPI_MSTR)
    await set_mode(dut, 2, MD_UART)
    for t in range(NTHR):
        await run(dut, t, P_WAIT_LOW)
    await check_busy(dut, (1, 1, 1), "all inputs high")
    pins["uio"] = 0xFE  # SDIO low
    await bus_end(dut)
    await check_busy(dut, (0, 1, 1), "uio[0] low")
    pins["gpi"] = 0xE  # UART RX low
    await bus_end(dut)
    await check_busy(dut, (0, 1, 0), "gpi[0] low")


@cocotb.test()
async def test_pins_ownership(dut):
    """Threads in different modes drive their pins together; for a shared
    mode the lowest numbered thread owns the pins; USB takes all pins."""
    await start_pins(dut, gpi=0xF, uio=0xFF)

    # Both threads SPI master, opposite clock polarity: thread 0's SCK (low)
    # until thread 0 leaves SPI, then thread 1's (high)
    await set_mode(dut, 0, MD_SPI_MSTR)
    await set_mode(dut, 1, MD_SPI_MSTR, CFG_CLK_POL)
    assert uo(dut) == UO_IDLE | 0x01, f"thread 0 owns SPI: uo_out 0x{uo(dut):02x}"
    await set_mode(dut, 0, MD_NONE)
    assert uo(dut) == UO_IDLE | 0x03, f"thread 1 owns SPI: uo_out 0x{uo(dut):02x}"

    # SPI, I2C and I2S in parallel, one per thread
    await set_mode(dut, 0, MD_SPI_MSTR)
    await set_mode(dut, 1, MD_I2C_MSTR)
    await set_mode(dut, 2, MD_I2S_MSTR)
    exp = UO_IDLE | 0x01 | 0x08 | 0x24
    assert uo(dut) == exp, f"SPI + I2C + I2S: uo_out 0x{uo(dut):02x}, expected 0x{exp:02x}"
    await run(dut, 0, P_DATA_OUT)
    await run(dut, 2, P_DATA_OUT)
    assert uio_oe(dut) == 0x09, f"SPI + I2S data out: uio_oe 0x{uio_oe(dut):02x}"

    # USB in thread 2 disconnects SPI and I2C, outputs and inputs
    await set_mode(dut, 2, MD_USB_HOST)
    assert uo(dut) == UO_IDLE, f"USB: uo_out 0x{uo(dut):02x}, expected 0x{UO_IDLE:02x}"
    assert uio_oe(dut) == 0x00, f"USB: uio_oe 0x{uio_oe(dut):02x}, expected 0x00"
    await run(dut, 1, P_WAIT_LOW)
    pins["uio"] = 0xFD  # I2C SDA low
    await bus_end(dut)
    assert await busy(dut, 1) == 1, "I2C input should be disconnected while USB is on"
    await set_mode(dut, 2, MD_NONE)
    assert await busy(dut, 1) == 0, "I2C input should be reconnected when USB is off"


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_spi_traffic(dut):
    """Thread 0 as SPI master against a serial-flash model, in SPI modes 0
    and 3: JEDEC ID and memory reads, 3-wire on uio[0]. DATAR returns every
    byte on the line; SCK has 16 edges per byte, only while CS is low."""
    pads = await start_traffic(dut)
    memory = {0x100 + i: b for i, b in enumerate([0xA5, 0x5A, 0xC3, 0x3C, 0x96])}
    flash = pads.attach(SpiFlash(memory))
    await bus_write(dut, False, reg_addr(SPI_THR, CLKGEN_VAL), SPI_HALF_SCK)
    await bus_write(dut, False, reg_addr(SPI_THR, TIMREG), SPI_T_CS)

    for cpol, cpha, addr in ((0, 0, 0x100), (1, 1, 0x101)):
        mode = f"mode {2 * cpol + cpha}"
        await set_mode(dut, SPI_THR, MD_SPI_MSTR, (CFG_CLK_POL if cpol else 0) | (CFG_SHFT_POL if cpha else 0))
        await ClockCycles(dut.clk, 20)
        assert uo(dut) & 0x03 == 0x01 | (cpol << 1), f"{mode} idle: CS high, SCK = CPOL"

        got = await spi_xfer(dut, flash, [0x9F, None, None, None, None])
        assert flash.transactions[-1] == [0x9F] + SpiFlash.JEDEC_ID, f"{mode}: line {flash.transactions[-1]}"
        assert got == [0x9F] + SpiFlash.JEDEC_ID, f"{mode} JEDEC ID: DATAR {[hex(g) for g in got]}"

        hdr = [0x03, addr >> 16, (addr >> 8) & 0xFF, addr & 0xFF]
        got = await spi_xfer(dut, flash, hdr + [None] * 4)
        exp = hdr + [memory[addr + i] for i in range(4)]
        assert got == exp, f"{mode} read 0x{addr:06x}: DATAR {[hex(g) for g in got]}, expected {[hex(e) for e in exp]}"
        assert uo(dut) & 0x03 == 0x01 | (cpol << 1), f"{mode} after transfer: CS high, SCK = CPOL"


@cocotb.test(timeout_time=10, timeout_unit="ms")
async def test_i2c_traffic(dut):
    """Thread 1 as I2C master against an EEPROM model: a write, a random read
    with a repeated START, and a NACKed address that ends the transfer early.
    SDA is open drain on uio[1]; DATAR returns {ACK bit, byte} per byte."""
    pads = await start_traffic(dut)
    eeprom = pads.attach(I2cEeprom())
    await bus_write(dut, False, reg_addr(I2C_THR, CLKGEN_VAL), I2C_HALF_SCL)
    await bus_write(dut, False, reg_addr(I2C_THR, TIMREG), I2C_T_SETUP)
    cfg = CFG_CLK_POL  # CLKPL waits for SCL rising
    await set_mode(dut, I2C_THR, MD_I2C_MSTR, cfg)
    await ClockCycles(dut.clk, 20)
    assert i2c_bus_idle(dut, pads), "I2C bus should be idle at the start"

    # Write 0x11 0x22 0x33 at 0x0123; every byte ACKed by the EEPROM
    await i2c_xfer(dut, pads, eeprom, [0x1A0, 0x101, 0x123, 0x111, 0x122, 0x133])
    assert [eeprom.memory.get(0x123 + i) for i in range(3)] == [0x11, 0x22, 0x33], "EEPROM contents"
    await expect_datar(dut, I2C_THR, [0x0A0, 0x001, 0x023, 0x011, 0x022, 0x033], 0x1FF, "I2C write")

    # Random read: address, repeated START, read 3 bytes (ACK, ACK, NACK)
    await i2c_xfer(dut, pads, eeprom, [0x1A0, 0x101, 0x123, DATAT_RS | 0x1A1, 0x0FF, 0x0FF, 0x1FF])
    await expect_datar(
        dut, I2C_THR, [0x0A0, 0x001, 0x023, 0x0A1, 0x011, 0x022, 0x133], 0x1FF, "I2C random read"
    )

    # Nobody at 0x51: NACK, STOP, the other bytes stay in the FIFO
    await i2c_xfer(dut, pads, eeprom, [0x1A2, 0x100, 0x100])
    await expect_datar(dut, I2C_THR, [0x1A2], 0x1FF, "I2C NACK")
    assert not await stat(dut, I2C_THR) & STAT_TXE, "unsent bytes should stay in the TX FIFO"
    await set_mode(dut, I2C_THR, MD_I2C_MSTR, cfg | CFG_SHFT_RST)
    assert await stat(dut, I2C_THR) & STAT_TXE, "CFG[31] should flush the TX FIFO"

    assert (eeprom.starts, eeprom.stops) == (4, 3), (
        f"START/STOP conditions: {eeprom.starts}/{eeprom.stops}, expected 4/3"
    )


# ----- UART -----------------------------------------------------------------

UART_THR = 2  # the thread that held the Ethernet MAC before
UART_HALF_BIT = 24  # CLKGEN_VAL: half a bit is 25 clocks
UART_BIT = 2 * (UART_HALF_BIT + 1)  # clocks per bit (1 Mbaud at 50 MHz)
CFG_UART_8N1 = (1 << 4) | (1 << 9) | (3 << 10)  # LSB first, uart_md, 8 bits


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_uart_traffic(dut):
    """Thread 2's UART: transmit on uo[6], the always-on receiver on GPI0
    (ui_in[4]) with a rejected glitch and a framing error, then full duplex."""
    pads = await start_traffic(dut)
    uart = pads.attach(Uart(UART_BIT))
    await bus_write(dut, False, reg_addr(UART_THR, CLKGEN_VAL), UART_HALF_BIT)
    await set_mode(dut, UART_THR, MD_UART, CFG_UART_8N1)

    # Transmit
    await bus_write(dut, False, reg_addr(UART_THR, DATAT), 0x5A)
    await run(dut, UART_THR, UART_TXADDR)
    await wait_for(dut, lambda: uart.received, 12 * UART_BIT, "a byte on UART TX")
    assert uart.received == [(0x5A, 1)], f"UART TX: received {uart.received}, expected [(0x5a, 1)]"
    await ClockCycles(dut.clk, 2 * UART_BIT)
    assert not await stat(dut, UART_THR) & STAT_BSY, "UART TX routine should have finished"
    assert uo(dut) & 0x40, "UART TX should idle high"

    # Receive: a byte, a glitch (an eighth of a bit), two bytes back to back,
    # then a frame whose stop bit is 0
    uart.hold(1, 37)
    uart.send(0xA5, gap=3 * UART_BIT)
    uart.hold(0, UART_BIT // 8)
    uart.hold(1, 3 * UART_BIT)
    uart.send(0x00)
    uart.send(0xFF, gap=2 * UART_BIT)
    uart.send(0x3C, stop=0, gap=2 * UART_BIT)
    await wait_for(dut, lambda: not uart.sending, 60 * UART_BIT, "the UART frames to be sent")
    want = [0x0A5, 0x000, 0x0FF, 0x13C]  # bit 8 = framing error
    await expect_datar(dut, UART_THR, want, 0x1FF, "UART RX")

    # Full duplex: send 0x96 while 0x69 arrives
    await bus_write(dut, False, reg_addr(UART_THR, DATAT), 0x96)
    uart.hold(1, 3 * UART_BIT // 2)
    uart.send(0x69)
    await run(dut, UART_THR, UART_TXADDR)
    await wait_for(dut, lambda: len(uart.received) == 2 and not uart.sending, 15 * UART_BIT, "full duplex")
    await ClockCycles(dut.clk, 2 * UART_BIT)
    assert uart.received[1] == (0x96, 1), f"full duplex TX: {uart.received[1]}"
    await expect_datar(dut, UART_THR, [0x069], 0x1FF, "full duplex RX")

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
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge

from models import I2cEeprom, Pads, SpiFlash, Uart

# ui_in bits
ALE = 1 << 0
RW = 1 << 1  # read = 1
PROG = 1 << 2
REG_SRAM = 1 << 3  # SRAM = 1, register = 0

IDLE = 4  # idle clocks after every bus cycle
RD_TURN = 2  # clocks between the address beat and the read data

NTHR = 3  # threads (NTHR in src/ips.v)

# Register word addresses (src/ips_defs.vh)
CFG = 0x00
CLKGEN_VAL = 0x01
DATAT = 0x08
TIMREG = 0x0A
STAT = 0x0F
IPSE = 0x10

# Levels the protocol input pins (ui_in[7:4] = GPI, uio_in) are held at
# outside bus cycles. The bus helpers restore them after every cycle and keep
# the GPI bits during a cycle, so a test can hold a serial input high or low.
pins = {"gpi": 0x0, "uio": 0x00}


async def start(dut):
    # 20 ns clock (50 MHz), as CLOCK_PERIOD in src/config.json
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())
    dut.ena.value = 1
    pins["gpi"], pins["uio"] = 0x0, 0x00
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 5)


async def bus_addr(dut, read, sram, addr):
    ctl = PROG | (RW if read else 0) | (REG_SRAM if sram else 0) | (pins["gpi"] << 4)
    dut.ui_in.value = ctl | ALE
    dut.uio_in.value = addr
    await RisingEdge(dut.clk)
    dut.ui_in.value = ctl
    return ctl


async def bus_end(dut):
    dut.ui_in.value = pins["gpi"] << 4
    dut.uio_in.value = pins["uio"]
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
        byte = dut.uio_out.value
        assert byte.is_resolvable, f"read of {'SRAM' if sram else 'register'} 0x{addr:02x}: byte {b} is {byte}"
        data |= byte.to_unsigned() << (8 * b)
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


# ---------------------------------------------------------------------------
# Protocol pin routing (src/ips.v mode decode, src/ips_iomux.v pin map)
#
# Each thread's interface mode is CFG[23:19]. Setting CFG[3] (wr_lock) hands
# the micro-code SRAM to the thread's sequencer, and a write to IPSE starts it
# at the address written. The tests load a few one-word programs that hold
# the serial engine's output controls at fixed values, and one that waits for
# the thread's serial input to go low, then read the pins.

# Interface modes (IPS_MD_* in src/ips_defs.vh)
MD_NONE = 0
MD_SPI_MSTR = 1
MD_SPI_SLV = 2
MD_I2C_MSTR = 3
MD_I2C_SLV = 4
MD_PCM_MSTR = 5
MD_PCM_SLV = 6
MD_I2S_MSTR = 7
MD_I2S_SLV = 8
MD_UART = 9
MD_UNUSED = 10  # was ether_md, now connects nothing
MD_USB_HOST = 11
MD_USB_TRGT = 12

CFG_WR_LOCK = 1 << 3
CFG_CLK_POL = 1 << 8

# Micro-code opcodes and level conditions (src/ips_defs.vh)
OP_SAMP = 0b001  # hold the current word
OP_CMPI = 0b011  # wait for the condition, then the next word
LC_RXL = 4  # serial input low


def uword(op, bsy=0, sdoe_n=1, sdie_n=1, sfrm=1, sfrmoe_n=1, lcond=0):
    """Micro-code word: opcode, BSY, PAR_MD = 1, the serial output controls
    (active-low enables) and the level condition. Clock outputs stay off."""
    return (
        (op << 29) | (bsy << 15) | (1 << 9) | (sdoe_n << 8) | (sdie_n << 7)
        | (1 << 6) | (sfrm << 5) | (sfrmoe_n << 4) | lcond
    )


IDLE_WORD = uword(OP_SAMP)  # = IPS_IDLE_WORD, 0x2000_03F0
P_IDLE = 0x00  # the sequencer sits here after reset until started
P_DATA_OUT = 0xE0  # serial data output enabled
P_FRAME_LOW = 0xE1  # frame output enabled, driven low (I2C SDA low)
P_FRAME_HIGH = 0xE2  # frame output enabled, driven high (I2C SDA released)
P_WAIT_LOW = 0xE4  # busy until the serial input is low, then idle
PROGRAMS = {
    P_IDLE: IDLE_WORD,
    P_DATA_OUT: uword(OP_SAMP, sdoe_n=0),
    P_FRAME_LOW: uword(OP_SAMP, sfrm=0, sfrmoe_n=0),
    P_FRAME_HIGH: uword(OP_SAMP, sfrm=1, sfrmoe_n=0),
    P_WAIT_LOW: uword(OP_CMPI, bsy=1, lcond=LC_RXL),
    P_WAIT_LOW + 1: uword(OP_SAMP),
}

# Output pins with every engine idle and only UART TX (uo_out[6]) high
UO_IDLE = 0x40


async def start_pins(dut, gpi=0x0, uio=0x00):
    """Reset, load the routing programs into every thread's SRAM and set the
    levels of the protocol input pins."""
    await start(dut)
    for a, w in PROGRAMS.items():
        await bus_write(dut, True, a, w)
    pins["gpi"], pins["uio"] = gpi, uio
    await bus_end(dut)


async def set_mode(dut, thr, md, cfg=0):
    """Select a thread's interface mode and hand its SRAM to the sequencer."""
    await bus_write(dut, False, reg_addr(thr, CFG), (md << 19) | CFG_WR_LOCK | cfg)


async def run(dut, thr, addr):
    await bus_write(dut, False, reg_addr(thr, IPSE), addr)


async def busy(dut, thr):
    return (await bus_read(dut, False, reg_addr(thr, STAT))) & 1


def uo(dut):
    return dut.uo_out.value.to_unsigned()


def uio_oe(dut):
    return dut.uio_oe.value.to_unsigned()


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


# ---------------------------------------------------------------------------
# Protocol traffic: the micro-code routines in src/ram.dat against pin-level
# device models (test/models.py). The host stays off the A_D bus while a
# routine runs on SPI or I2C, because those data lines are A_D bus bits; it
# waits for the end of the transfer on the pins, then reads STAT and DATAR.

RAM_DAT = Path(__file__).resolve().parent.parent / "src" / "ram.dat"

# Routine start addresses (src/ips_defs.vh)
UART_TXADDR = 0x60
SPI_XFERADDR = 0xB0
I2C_XFERADDR = 0xD0

DATAR = 0x09
CFG_SHFT_POL = 1 << 5  # CPHA for SPI
CFG_SHFT_RST = 1 << 31  # flush the FIFOs
DATAT_RS = 1 << 9  # SPI: read byte; I2C: repeated START before the byte

STAT_BSY = 1 << 0
STAT_TXE = 1 << 2  # TX FIFO empty
STAT_RXE = 1 << 4  # RX FIFO empty


def ram_dat():
    """Micro-code words from src/ram.dat: {address: word}."""
    words = {}
    for line in RAM_DAT.read_text().splitlines():
        line = line.split("//")[0].strip()
        if line.startswith("@"):
            addr, bits = line.split(None, 1)
            words[int(addr[1:], 16)] = int(bits.replace("_", "").replace(" ", ""), 2)
    return words


async def start_traffic(dut):
    """Reset, load ram.dat into every thread's SRAM, hold the inputs idle
    (high) and start the pad model."""
    await start(dut)
    for a, w in ram_dat().items():
        await bus_write(dut, True, a, w)
    pins["gpi"], pins["uio"] = 0xF, 0xFF
    await bus_end(dut)
    pads = Pads(dut, pins)
    cocotb.start_soon(pads.run())
    await ClockCycles(dut.clk, 2)
    return pads


async def wait_for(dut, cond, max_clks, what):
    for _ in range(max_clks):
        if cond():
            return
        await RisingEdge(dut.clk)
    assert cond(), f"timed out after {max_clks} clocks waiting for {what}"


async def stat(dut, thr):
    return await bus_read(dut, False, reg_addr(thr, STAT))


async def expect_datar(dut, thr, want, mask, what):
    got = []
    for _ in want:
        assert not await stat(dut, thr) & STAT_RXE, (
            f"{what}: RX FIFO empty after {len(got)} of {len(want)} bytes {[hex(g) for g in got]}"
        )
        got.append((await bus_read(dut, False, reg_addr(thr, DATAR))) & mask)
    assert got == want, f"{what}: DATAR {[hex(g) for g in got]}, expected {[hex(w) for w in want]}"
    assert await stat(dut, thr) & STAT_RXE, f"{what}: RX FIFO should be empty"


# ----- SPI ------------------------------------------------------------------

SPI_THR = 0
SPI_HALF_SCK = 2  # CLKGEN_VAL: SCK half period of 3 clocks
SPI_T_CS = 3  # TIMREG: CS setup / hold / high time


async def spi_xfer(dut, flash, tx):
    """One SPI transaction: tx is a list of bytes to write, None for a byte
    to read. Returns the bytes DATAR holds afterwards."""
    for b in tx:
        await bus_write(dut, False, reg_addr(SPI_THR, DATAT), DATAT_RS | 0xFF if b is None else b)
    rises = flash.cs_rises
    flash.edges_cs = flash.edges_idle = 0
    await run(dut, SPI_THR, SPI_XFERADDR)
    await wait_for(dut, lambda: flash.cs_rises > rises, 200 * len(tx) + 200, "SPI CS to rise")
    await ClockCycles(dut.clk, 4 * SPI_T_CS + 10)
    s = await stat(dut, SPI_THR)
    assert not s & STAT_BSY, "SPI routine should have finished"
    assert s & STAT_TXE, "SPI TX FIFO should be empty"
    assert flash.edges_cs == 16 * len(tx), f"SCK edges while CS low: {flash.edges_cs}, expected {16 * len(tx)}"
    assert flash.edges_idle == 0, f"SCK edges while CS high: {flash.edges_idle}"
    return [(await bus_read(dut, False, reg_addr(SPI_THR, DATAR))) & 0xFF for _ in tx]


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


# ----- I2C ------------------------------------------------------------------

I2C_THR = 1
I2C_HALF_SCL = 61  # CLKGEN_VAL: SCL half period of 62 clocks (400 kHz)
I2C_T_SETUP = 65  # TIMREG: setup / hold / bus free time


def i2c_bus_idle(dut, pads):
    return (uo(dut) >> 3) & 1 and (pads.line >> I2cEeprom.SDA) & 1


async def i2c_xfer(dut, pads, eeprom, words):
    """One I2C_XFERADDR transaction from the TX FIFO: each word is
    {repeated START (bit 9), ACK slot (bit 8), data}. Waits for the STOP."""
    for w in words:
        await bus_write(dut, False, reg_addr(I2C_THR, DATAT), w)
    stops = eeprom.stops
    await run(dut, I2C_THR, I2C_XFERADDR)
    await wait_for(dut, lambda: eeprom.stops > stops, 1500 * len(words) + 1000, "I2C STOP")
    await ClockCycles(dut.clk, 2 * I2C_T_SETUP + 20)
    assert not await stat(dut, I2C_THR) & STAT_BSY, "I2C routine should have finished"
    assert i2c_bus_idle(dut, pads), "I2C bus should be idle (SCL and SDA high) after STOP"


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

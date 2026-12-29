# SPDX-License-Identifier: Apache-2.0
#
# Shared helpers for the cocotb tests: the A_D programming bus, register and
# SRAM access, the interface modes and micro-code words, and the protocol
# traffic helpers (ram.dat loading, the pad model, SPI / I2C transfers).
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

from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge

from models import I2cEeprom, Pads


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


async def spi_xfer(dut, flash, tx, thr=SPI_THR):
    """One SPI transaction: tx is a list of bytes to write, None for a byte
    to read. Returns the bytes DATAR holds afterwards."""
    for b in tx:
        await bus_write(dut, False, reg_addr(thr, DATAT), DATAT_RS | 0xFF if b is None else b)
    rises = flash.cs_rises
    flash.edges_cs = flash.edges_idle = 0
    await run(dut, thr, SPI_XFERADDR)
    await wait_for(dut, lambda: flash.cs_rises > rises, 200 * len(tx) + 200, "SPI CS to rise")
    await ClockCycles(dut.clk, 4 * SPI_T_CS + 10)
    s = await stat(dut, thr)
    assert not s & STAT_BSY, "SPI routine should have finished"
    assert s & STAT_TXE, "SPI TX FIFO should be empty"
    assert flash.edges_cs == 16 * len(tx), f"SCK edges while CS low: {flash.edges_cs}, expected {16 * len(tx)}"
    assert flash.edges_idle == 0, f"SCK edges while CS high: {flash.edges_idle}"
    return [(await bus_read(dut, False, reg_addr(thr, DATAR))) & 0xFF for _ in tx]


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


# ----- UART -----------------------------------------------------------------

# UART frame format bits in CFG (src/ips_regs.v)
CFG_LSB_FIRST = 1 << 4
CFG_UART_MD = 1 << 9  # uart_md; CFG[11:10] = data bits - 5
CFG_UART_2STOP = 1 << 12
CFG_PAR_EVEN = 1 << 13
CFG_PAR_EN = 1 << 14


# UART at 128 kbaud, thread 0: the IPS runs at 50 MHz / (2 * 195) = 128205
# baud, the line partner at 127551 baud (392 clocks per bit), as uart_device
# in the Verilog harness.
UART128_DIV = 0xC2
UART128_IPS_BIT = 2 * (UART128_DIV + 1)  # 390 clocks
UART128_DEV_BIT = 392

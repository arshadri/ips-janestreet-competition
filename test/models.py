# SPDX-License-Identifier: Apache-2.0
#
# Pin-level models of the devices on the IPS protocol pins, for the cocotb
# tests (test*.py).
#
# Pads.run() is one coroutine that, once per clock (on the falling edge, half
# a clock after the IPS outputs change), reads the IPS outputs, steps every
# attached device model and drives the IPS inputs:
#   uio_in : the level on each uio line. A line is low if the IPS drives it
#            low (uio_oe = 1, uio_out = 0) or a device pulls it low; otherwise
#            it is high (pull-up). This covers push-pull SPI data, where only
#            one side drives at a time, and open-drain I2C SDA.
#   ui_in[4] (GPI0) : UART RX, from the UART model.
# While PROG is high the uio pins are the A_D bus: the bus helpers in common.py
# own uio_in, and the models ignore the uio lines.
#
# The models use only the pins, never internal signals, so they also work on
# the gate-level netlist.

from cocotb.triggers import FallingEdge

PROG = 1 << 2  # ui_in[2]


class Pads:
    def __init__(self, dut, pins):
        self.dut = dut
        self.pins = pins  # common.py idle levels, kept in step for GPI0
        self.devices = []
        self.dev_uio = 0xFF  # lines the devices leave high (1) or pull low (0)
        self.line = 0xFF  # uio line levels in the last step
        self.uart_rx = 1  # level the UART model drives on GPI0
        self.clocks = 0

    def attach(self, device):
        device.pads = self
        self.devices.append(device)
        return device

    def drive_uio(self, bit, level):
        """A device pulls uio[bit] low (level 0) or releases it (level 1)."""
        if level:
            self.dev_uio |= 1 << bit
        else:
            self.dev_uio &= ~(1 << bit)

    def _line(self):
        oe = self.dut.uio_oe.value.to_unsigned()
        out = self.dut.uio_out.value.to_unsigned()
        ips = (out & oe) | (~oe & 0xFF)
        return ips & self.dev_uio

    async def run(self):
        while True:
            await FallingEdge(self.dut.clk)
            self.clocks += 1
            ui = self.dut.ui_in.value.to_unsigned()
            prog = bool(ui & PROG)
            uo = self.dut.uo_out.value.to_unsigned()
            if not prog:  # uio_out is the A_D bus while PROG is high
                self.line = self._line()
            for d in self.devices:
                d.step(uo, self.line, prog)
            if not prog:
                self.line = self._line()
                self.dut.uio_in.value = self.line
            gpi0 = self.uart_rx
            self.pins["gpi"] = (self.pins["gpi"] & ~1) | gpi0
            self.dut.ui_in.value = (ui & ~0x10) | (gpi0 << 4)


class SpiFlash:
    """3-wire SPI slave (one data line, uio[0]) answering a few serial-flash
    commands, SPI modes 0 and 3: data sampled on SCK rising, changed on SCK
    falling. CS_N is uo[0], SCK is uo[1].
      0x9F            JEDEC ID: 4 bytes
      0x03 a2 a1 a0   read memory from address a2:a1:a0
      0x05            read the status register
      0x06            write enable (sets WEL when CS rises)
      0x39 a2 a1 a0   unprotect the sector holding a2:a1:a0 (needs WEL;
                      clears WEL), like the AT25DF041A
    Bytes it receives go to `transactions`, one list per transaction.
    Status register: [3:2] SWP = 11 all sectors protected, 01 some, 00 none;
    [1] WEL; [4] WPP (WP pin high). Power-up value 0x1C."""

    DATA = 0
    JEDEC_ID = [0x1F, 0x04, 0x00, 0x00]
    # AT25DF041A sectors: seven of 64 KB, then 32 KB, 8 KB, 8 KB, 16 KB
    SECTOR_STARTS = [0x00000, 0x10000, 0x20000, 0x30000, 0x40000, 0x50000, 0x60000,
                     0x70000, 0x78000, 0x7A000, 0x7C000]

    def __init__(self, memory):
        self.memory = memory
        self.protected = [True] * len(self.SECTOR_STARTS)
        self.wel = False
        self.transactions = []
        self.cs_rises = 0
        self.edges_cs = 0  # SCK edges while CS is low
        self.edges_idle = 0  # SCK edges while CS is high
        self._cs = 1
        self._sck = None
        self._reply = []

    @property
    def status(self):
        n = sum(self.protected)
        swp = 0b11 if n == len(self.protected) else 0b01 if n else 0b00
        return 0x10 | (swp << 2) | (int(self.wel) << 1)

    def sector(self, addr):
        return max(i for i, s in enumerate(self.SECTOR_STARTS) if s <= (addr & 0x7FFFF))

    def _execute(self, rx):
        """Commands that take effect when CS rises."""
        if rx == [0x06]:
            self.wel = True
        elif len(rx) == 4 and rx[0] == 0x39:
            if self.wel:
                self.protected[self.sector((rx[1] << 16) | (rx[2] << 8) | rx[3])] = False
            self.wel = False

    def _reply_for(self, rx):
        if rx and rx[0] == 0x9F:
            return [None] + self.JEDEC_ID
        if rx and rx[0] == 0x05:
            return [None, self.status]
        if len(rx) >= 4 and rx[0] == 0x03:
            a = (rx[1] << 16) | (rx[2] << 8) | rx[3]
            return [None] * 4 + [self.memory.get(a + i, 0xFF) for i in range(16)]
        return []

    def step(self, uo, line, prog):
        cs = uo & 1
        sck = (uo >> 1) & 1
        if self._sck is not None and sck != self._sck:
            if cs:
                self.edges_idle += 1
            else:
                self.edges_cs += 1
        if self._cs and not cs:  # CS falls: new transaction
            self.transactions.append([])
            self._bits = 0
            self._shift = 0
        elif cs and not self._cs:  # CS rises
            self.cs_rises += 1
            if self.transactions:
                self._execute(self.transactions[-1])
            self.pads.drive_uio(self.DATA, 1)
        if not cs and self._sck is not None and sck != self._sck:
            rx = self.transactions[-1]
            if sck:  # rising: sample
                self._shift = ((self._shift << 1) | ((line >> self.DATA) & 1)) & 0xFF
                self._bits += 1
                if self._bits % 8 == 0:
                    rx.append(self._shift)
            else:  # falling: drive the next bit of a reply byte, if any
                reply = self._reply_for(rx)
                n, k = divmod(self._bits, 8)
                byte = reply[n] if n < len(reply) else None
                self.pads.drive_uio(self.DATA, 1 if byte is None else (byte >> (7 - k)) & 1)
        self._cs, self._sck = cs, sck


class I2cEeprom:
    """I2C slave at 7-bit address 0x50 with a 2-byte memory address, like a
    24LC64: write = address hi, address lo, data...; read continues from the
    current address. SCL is uo[3], SDA is uio[1] (open drain)."""

    SDA = 1
    ADDR = 0x50

    def __init__(self):
        self.memory = {}
        self.starts = 0
        self.stops = 0
        self.last_change = 0
        self._scl = 1
        self._sda = 1
        self._idle()

    def _idle(self):
        self.state = "idle"
        self.bit = 0
        self.shift = 0
        self.out = None
        self._release()

    def _release(self):
        if hasattr(self, "pads"):
            self.pads.drive_uio(self.SDA, 1)

    def _drive(self, level):
        self.pads.drive_uio(self.SDA, level)

    def step(self, uo, line, prog):
        if prog:
            return  # uio is the A_D bus
        scl = (uo >> 3) & 1
        sda = (line >> self.SDA) & 1
        if scl != self._scl or sda != self._sda:
            self.last_change = self.pads.clocks  # Pads clock count of the last SCL/SDA change
        if scl and self._scl and sda != self._sda:
            if not sda:  # START or repeated START
                self.starts += 1
                self._idle()
                self.state = "ctrl"
            else:  # STOP
                self.stops += 1
                self._idle()
        elif scl and not self._scl:  # SCL rising: sample
            if self.bit < 8:
                self.shift = ((self.shift << 1) | sda) & 0xFF
            else:
                self.master_ack = sda
            self.bit += 1
        elif not scl and self._scl and self.state != "idle":  # SCL falling
            self._falling()
        self._scl, self._sda = scl, sda

    def _falling(self):
        if self.bit == 8:  # a byte is complete: ACK it, or release for the master's ACK
            ack = False
            if self.state == "ctrl":
                if self.shift >> 1 == self.ADDR:
                    ack = True
                    self.state = "read_start" if self.shift & 1 else "addr_hi"
                else:
                    self.state = "ignore"
            elif self.state == "addr_hi":
                self.addr = self.shift << 8
                self.state, ack = "addr_lo", True
            elif self.state == "addr_lo":
                self.addr |= self.shift
                self.state, ack = "write", True
            elif self.state == "write":
                self.memory[self.addr] = self.shift
                self.addr = (self.addr + 1) & 0x1FFF
                ack = True
            self._drive(0 if ack else 1)
        elif self.bit == 9:  # ACK slot over
            self.bit = 0
            self.shift = 0
            self._release()
            if self.state == "read_start" or (self.state == "read" and self.master_ack == 0):
                self.state = "read"
                self.out = self.memory.get(self.addr, 0xFF)
                self.addr = (self.addr + 1) & 0x1FFF
                self._drive((self.out >> 7) & 1)
            elif self.state == "read":
                self.state = "ignore"  # master NACK: stop sending
        elif self.state == "read" and self.bit < 8:
            self._drive((self.out >> (7 - self.bit)) & 1)


class Uart:
    """UART line partner, LSB first, `bit_clks` clocks per bit; 8N1 unless
    configure() sets another frame format.
    Receives on uo[6] (IPS TX) into `received` as (byte, first stop bit)
    tuples, with the parity / framing check of each frame in `frames`, and
    sends on GPI0 (IPS RX) whatever is queued with send()."""

    def __init__(self, bit_clks):
        self.received = []
        self.frames = []  # per received frame: dict(data, parity_error, framing_error)
        self._tx_levels = []  # levels to drive on GPI0, one per clock
        self._rx_t = None
        self.configure(bit_clks)

    def configure(self, bit_clks, wl=8, parity=None, stop_bits=1, scale=1.0):
        """Frame format, both directions: wl data bits (5 to 8), parity None,
        "even" or "odd", 1 or 2 stop bits. The receiver runs at bit_clks
        clocks per bit, the sender at bit_clks / scale (scale 1.02 sends 2%
        fast)."""
        self.bit_clks = bit_clks
        self.wl = wl
        self.parity = parity
        self.stop_bits = stop_bits
        self.tx_bit_clks = bit_clks / scale

    def _parity_bit(self, data):
        ones = bin(data).count("1")
        return (ones & 1) if self.parity == "even" else (~ones & 1)

    def send(self, byte, stop=1, gap=0, bad_parity=False):
        """Queue one frame; stop is the level of its stop bits (0 for a
        framing error), bad_parity inverts its parity bit."""
        data = byte & ((1 << self.wl) - 1)
        frame = [0] + [(data >> i) & 1 for i in range(self.wl)]
        if self.parity:
            frame.append(self._parity_bit(data) ^ int(bad_parity))
        frame += [stop] * self.stop_bits
        # Bit k lasts from round(k * tx_bit_clks) to round((k + 1) * tx_bit_clks)
        n = round(len(frame) * self.tx_bit_clks)
        self._tx_levels += [frame[min(int(c / self.tx_bit_clks), len(frame) - 1)] for c in range(n)]
        self._tx_levels += [1] * gap

    def hold(self, level, clks):
        self._tx_levels += [level] * clks

    @property
    def sending(self):
        return bool(self._tx_levels)

    def step(self, uo, line, prog):
        self.pads.uart_rx = self._tx_levels.pop(0) if self._tx_levels else 1
        tx = (uo >> 6) & 1
        if self._rx_t is None:
            if not tx:
                self._rx_t = 0
                self._rx_bits = []
            return
        self._rx_t += 1
        # Sample in the middle of each bit after the start bit
        n, r = divmod(self._rx_t, self.bit_clks)
        if r == self.bit_clks // 2 and n >= 1:
            self._rx_bits.append(tx)
            npar = 1 if self.parity else 0
            if len(self._rx_bits) == self.wl + npar + self.stop_bits:
                bits = self._rx_bits
                byte = sum(b << i for i, b in enumerate(bits[: self.wl]))
                stops = bits[self.wl + npar :]
                self.received.append((byte, stops[0]))
                self.frames.append(
                    {
                        "data": byte,
                        "parity_error": bool(npar) and bits[self.wl] != self._parity_bit(byte),
                        "framing_error": not all(stops),
                    }
                )
                self._rx_t = None

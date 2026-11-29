#!/usr/bin/env python3
"""board_test.py - read / write one Lab 8 register over the UART (1 Mbps, 8N1, RTS/CTS)

usage (PowerShell, from the project folder, after the board is programmed):
  python scripts\\board_test.py COM3 --read 030        read a register (address in hex)
  python scripts\\board_test.py COM3 --write 00C 15    write a register (address and data in hex)

Board test sequence (run one command at a time, expected result after the arrow):
  1  press cpu_resetn                                   -> no stray bytes on the UART
  2  --read 030                                         -> 0x00080001 (SYS_VERSION: lab 8, rev 1)
  3  --read 000                                         -> 0x00140100 (IMG_STATUS: 256 x 256, ready = 1)
  4  --read 00C / --write 00C 15 / --read 00C           -> 0x16, then 0x15 (FIFO_CFG RW)
     --write 00C 16 / --read 00C                        -> back to 0x16 (thresholds 6 / 2)
  5  --read 02C / --write 030 12345678 / --read 02C     -> 0x0, then 0x2 (ro_wr_err)
     --read 030 / --read 02C                            -> 0x00080001 (unchanged), then 0x0 (R0C)
  6  --read 7FF / --read 02C / --read 02C               -> 0x0, then 0x1 (invalid_addr_err), then 0x0
  7  python scripts\\uart2img_lab8.py COM3               -> image.ppm, 65,536 pixels
  8  --read 004 / --read 004                            -> 0x0013FCFF (complete), then 0x0003FCFF
     python scripts\\uart2img_lab8.py COM3               -> a 2nd full image without reset
  9  slow reader (back pressure through RTS/CTS), one line:
     python -c "import sys,serial,time,itertools; sys.path.insert(0,'scripts'); import uart2img_lab8 as u; s=serial.Serial('COM3',1000000,rtscts=True,timeout=5); c=itertools.count(); s.write(u.CLEAR_CMD); s.read(16); s.write(u.START_CMD); r=lambda n:(next(c)%16==0 and time.sleep(0.004), s.read(n))[1]; u.save(u.parse_stream(r)[0])"
 10  --read 018 / 01C / 020 / 024 before and after an image (RX / TX / COLOR / CFG counters)
"""
import sys
import time

BAUD = 1_000_000
MSG_LEN = 16


def read_cmd(addr):
    return b"{R" + f"{addr:03X}".encode() + b"}"


def write_cmd(addr, data):
    # {W A2A1A0 ,V xx DH1 DH0 ,V xx DL1 DL0}  - the first byte of every V field is don't care
    return (b"{W" + f"{addr:03X}".encode()
            + b",V\x00" + ((data >> 16) & 0xFFFF).to_bytes(2, "big")
            + b",V\x00" + (data & 0xFFFF).to_bytes(2, "big") + b"}")


def read_msg(ser):
    """one 16-byte message that starts with '{' and ends with '}', or None on timeout"""
    buf = bytearray()
    while True:
        chunk = ser.read(MSG_LEN - len(buf))
        if not chunk:
            return None
        buf += chunk
        if len(buf) < MSG_LEN:
            continue
        if buf[0] == ord("{") and buf[15] == ord("}"):
            return bytes(buf)
        del buf[0]                          # lost sync: drop one byte


def read_reg(ser, addr):
    ser.write(read_cmd(addr))
    while True:
        m = read_msg(ser)
        if m is None:
            raise TimeoutError(f"no response to {{R{addr:03X}}}")
        if m[6] == ord("C"):                # a pixel message of a running image: skip it
            continue
        return (m[8] << 24) | (m[9] << 16) | (m[13] << 8) | m[14]


def write_reg(ser, addr, data):
    ser.write(write_cmd(addr, data))
    ser.flush()
    time.sleep(0.01)                        # no response to a write


def main():
    if len(sys.argv) < 4 or sys.argv[2] not in ("--read", "--write"):
        sys.exit(__doc__)
    import serial
    ser = serial.Serial(sys.argv[1], BAUD, timeout=2, rtscts=True)
    try:
        addr = int(sys.argv[3], 16)
        if sys.argv[2] == "--read":
            ser.reset_input_buffer()
            print(f"0x{addr:03X} = 0x{read_reg(ser, addr):08X}")
        else:
            data = int(sys.argv[4], 16)
            write_reg(ser, addr, data)
            print(f"wrote 0x{data:08X} to 0x{addr:03X}")
    finally:
        ser.close()


if __name__ == "__main__":
    main()

import sys
from serial import Serial

HEL = bytes.fromhex('2A')
UPL = b'U'
NUL = bytes.fromhex('00')
ACK = bytes.fromhex('10')


def handshake(port):
    port.read_until(expected=UPL)
    done = False
    while not done:
        b = port.read()
        done = b != UPL
    port.write(HEL)

def readAns(port):
    n = 0
    while n == 0:
        ans = port.read()
        n = len(ans)
    return ans

def upload(portName, fileName):
    port = Serial(port=portName, baudrate=115200, timeout=1)
    try:
        port.open()
    except Exception as e:
        print(f"port.open got exception: {e}")
    handshake(port)
    port.write(fileName.encode("ascii"))
    port.write(NUL)
    dt = 1234
    port.write(dt.to_bytes(4, byteorder='little'))
    ans = readAns(port)
    print("name/date answer=",ans)
    assert ans == ACK
    with open(fileName, 'rb') as file:
        buflen = 255
        nchunk = 1
        cksum = 0
        while buflen == 255:
            print("chunk", nchunk)
            buf = file.read(255)
            buflen = len(buf)
            port.write(buflen.to_bytes(1))
            for b in buf:
                cksum = (cksum + int(b)) % 256
            port.write(buf)
            ans = readAns(port)
            print("chunk answer=",ans)
            assert ans == ACK
            ans = readAns(port)
            print("cksum answer=",ans[0])
            assert ans[0] == cksum
            nchunk += 1
        ans = readAns(port)
        print("end answer=",ans)
        assert ans == ACK
    # port.close()

if __name__ == '__main__':
    if len(sys.argv) != 3:
        print("usage: upload.py <port> <binfile>")
        sys.exit(1)
    upload(sys.argv[1], sys.argv[2])

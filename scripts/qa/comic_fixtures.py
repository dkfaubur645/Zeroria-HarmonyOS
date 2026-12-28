"""Generate deterministic color bars with known dimensions, no personal media."""
import io
import struct
import zipfile
import zlib

def png(w,h,c):
    def block(tag,data):
        return struct.pack('>I',len(data))+tag+data+struct.pack('>I',zlib.crc32(tag+data))
    header=struct.pack('>IIBBBBB',w,h,8,2,0,0,0)
    data=bytearray()
    for y in range(h):
        data.extend(bytes([0]))
        line=bytes((c,100+y//32%100,135))*(w-16)
        if y < 8 or y >= h-8: line=bytes([255])*(w-16)*3
        data.extend(b'\xff'*24+line+b'\xff'*24)
    return b'\x89PNG\r\n\x1a\n'+block(b'IHDR',header)+block(b'IDAT',zlib.compress(data))+block(b'IEND',b'')

def generate(raw):
    images=[('pages/10.png',png(122,7201,161)),('pages/1.png',png(120,210,97)),('pages/2.png',png(121,255,65))]
    for name,entries in [('sample.cbz',images),('broken.zip',[('page.png',b'x'*98)]),
                         ('escape.zip',[('../escape.png',images[0][1])])]:
        buf=io.BytesIO()
        with zipfile.ZipFile(buf,'w',zipfile.ZIP_DEFLATED) as z:
            for key,data in entries:z.writestr(key,data)
        (raw/('qa-'+name)).write_bytes(buf.getvalue())
    (raw/'qa-large.png').write_bytes(png(1600,7200,74))
    (raw/'qa-picture.png').write_bytes(images[1][1])

if __name__=='__main__':
    import pathlib,sys
    generate(pathlib.Path(sys.argv[1]))

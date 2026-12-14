"""Run with Python, numpy, eccodes, zlib headers and a C compiler."""
from pathlib import Path
import ctypes as c, gzip, subprocess, tempfile, sys, urllib.request
import numpy as np
import eccodes as e

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as tmp:
    so = tmp + "/mesh.so"
    subprocess.run(["cc","-Wall","-Werror","-O3","-shared","-fPIC",str(root/"HailKit/Mesh.c"),"-lz","-o",so],check=True)
    decode = c.CDLL(so).mesh_decode
    decode.argtypes = [c.c_char_p,c.c_size_t,c.c_int,c.c_void_p,c.c_size_t,c.c_void_p]
    for index,(name,key) in enumerate([("MESH",28),("MESH_Max_60min",30),("MESH_Max_1440min",34)]):
        url = f"https://mrms.ncep.noaa.gov/2D/{name}/MRMS_{name}.latest.grib2.gz"
        data = Path(sys.argv[index+1]).read_bytes() if len(sys.argv)>1 else urllib.request.urlopen(url, timeout=60).read()
        grid = np.empty(24500000, dtype=np.int16)
        stamp = (c.c_int32*6)()
        def read(b,k=key):
            return decode(b,len(b),k,grid.ctypes.data,len(grid),stamp)
        assert not read(data[:-5]) and not read(data,30 if key!=30 else 28)
        raw = gzip.decompress(data)
        corrupt = bytearray(raw)
        corrupt[-30] ^= 1
        assert not read(bytes(corrupt))
        assert read(data)
        handle = e.codes_new_from_message(raw)
        assert list(stamp)==[e.codes_get(handle,k) for k in ["year","month","day","hour","minute","second"]]
        reference = np.rint(e.codes_get_values(handle)*10).astype(np.int16)
        assert np.array_equal(grid,reference)
        indices = c.CDLL(so).mesh_indices
        indices.argtypes = [c.c_void_p,c.c_size_t,c.c_void_p,c.c_size_t]
        indices.restype = c.c_size_t
        n = indices(grid.ctypes.data,len(grid),None,0)
        hits = np.empty(n, dtype=np.int32)
        assert indices(grid.ctypes.data,len(grid),hits.ctypes.data,n) == n
        assert np.array_equal(hits, np.flatnonzero(reference >= 127))
        e.codes_release(handle)
        print(name, list(stamp), "all cells match, peak inches", round(grid.max()/254,2))

#include "Mesh.h"
#include <stdlib.h>
#include <string.h>
#include <zlib.h>

enum { W=7000, H=3500, ROW=2*W, LIMIT=60000000 };
static uint32_t read32(const uint8_t *p) {
    return (uint32_t)p[0]<<24 | p[1]<<16 | p[2]<<8 | p[3];
}
static int paeth(int a,int b,int c) {
    int da=abs(b-c), db=abs(a-c), dc=abs(a+b-2*c);
    return da<=db && da<=dc ? a : db<=dc ? b : c;
}
// Decode only the operational 16-bit grayscale PNG packing, one line at a time.
static int png_grid(const uint8_t *p,size_t n,int16_t *grid) {
    if(n<45 || memcmp(p,"\211PNG\r\n\032\n",8) || read32(p+8)!=13 ||
       memcmp(p+12,"IHDR",4) || read32(p+16)!=W || read32(p+20)!=H ||
       memcmp(p+24,"\020\0\0\0\0",5)) return 0;
    p+=8; n-=8;
    uint8_t *compressed=malloc(n);
    if(!compressed) return 0;
    size_t used=0;
    int end=0,ok=0;
    z_stream stream={0};
    while(n>=12) {
        uint32_t len=read32(p);
        if(len>n-12 || crc32(0,p+4,len+4)!=read32(p+8+len)) goto done;
        if(!memcmp(p+4,"IDAT",4)) {
            memcpy(compressed+used,p+8,len);
            used+=len;
        }
        if(!memcmp(p+4,"IEND",4)) { end=(len==0 && n==12); break; }
        n-=len+12; p+=len+12;
    }
    if(!end || !used || inflateInit(&stream)!=Z_OK) goto done;
    stream.next_in=compressed; stream.avail_in=(uInt)used;
    uint8_t rows[2][ROW+1]={{0}};
    int result=Z_OK;
    for(int y=0;y<H;y++) {
        uint8_t *row=rows[y%2]+1, *above=rows[1-y%2]+1;
        stream.next_out=row-1; stream.avail_out=ROW+1;
        result=inflate(&stream,Z_NO_FLUSH);
        if(stream.avail_out || (result!=Z_OK && result!=Z_STREAM_END) ||
           (result==Z_STREAM_END && y!=H-1) || row[-1]>4) goto finish;
        for(int x=0;x<ROW;x++) {
            int a=x>=2?row[x-2]:0, b=above[x], c=x>=2?above[x-2]:0;
            switch(row[-1]) {
                case 1: row[x]+=a; break;
                case 2: row[x]+=b; break;
                case 3: row[x]+=(a+b)/2; break;
                case 4: row[x]+=paeth(a,b,c); break;
            }
        }
        for(int x=0;x<W;x++) {
            int value=(row[2*x]<<8)+row[2*x+1]-30;
            grid[y*W+x]=value>INT16_MAX?-1:value;
        }
    }
    if(result==Z_OK) {
        uint8_t extra;
        stream.next_out=&extra; stream.avail_out=1;
        result=inflate(&stream,Z_FINISH);
    }
    ok=result==Z_STREAM_END && stream.total_out==(ROW+1)*H && !stream.avail_in;
finish:
    inflateEnd(&stream);
done:
    free(compressed);
    return ok;
}
int mesh_decode(const uint8_t *bytes,size_t count,int product,
                int16_t *grid,size_t capacity,int32_t *utc) {
    if(!bytes || count<16 || count>LIMIT || !grid || capacity<W*H || !utc ||
       (product!=28 && product!=30 && product!=34)) return 0;
    uint8_t *buffer=NULL;
    const uint8_t *p=bytes;
    if(bytes[0]==31 && bytes[1]==139) {
        uLongf size=LIMIT;
        buffer=malloc(size);
        if(!buffer) return 0;
        z_stream z={0};
        z.next_in=(Bytef *)bytes; z.avail_in=(uInt)count;
        z.next_out=buffer; z.avail_out=(uInt)size;
        if(inflateInit2(&z,31)!=Z_OK) { free(buffer); return 0; }
        int result=inflate(&z,Z_FINISH);
        count=z.total_out;
        inflateEnd(&z);
        if(result!=Z_STREAM_END) { free(buffer); return 0; }
        p=buffer;
    }
    // Fail closed on changes to section layout, projection, packing or units.
    int ok=count>=224 && !memcmp(p,"GRIB",4) && p[6]==209 && p[7]==2 &&
        read32(p+8)==0 && read32(p+12)==count && !memcmp(p+count-4,"7777",4) &&
        read32(p+16)==21 && p[20]==1 && read32(p+37)==72 && p[41]==3 &&
        read32(p+43)==W*H && !p[49] && !p[50] && read32(p+67)==W &&
        read32(p+71)==H && read32(p+75)==1 && read32(p+79)==1000000 &&
        read32(p+83)==54995000 && read32(p+87)==230005000 &&
        read32(p+100)==10000 && read32(p+104)==10000 && !p[108] &&
        read32(p+109)==34 && p[113]==4 && p[118]==3 && p[119]==product &&
        read32(p+143)==21 && p[147]==5 && read32(p+148)==W*H &&
        !p[152] && p[153]==41 && read32(p+154)==0xc1f00000 &&
        read32(p+158)==1 && p[162]==16 && read32(p+164)==6 &&
        p[168]==6 && p[169]==255 && read32(p+170)==count-174 && p[174]==7;
    if(ok) {
        utc[0]=p[28]*256+p[29];
        for(int i=1;i<=5;i++) utc[i]=p[29+i];
        ok=png_grid(p+175,count-179,grid);
    }
    free(buffer);
    return ok;
}
size_t mesh_indices(const int16_t *grid,size_t count,int32_t *indices,size_t capacity) {
    size_t found=0;
    for(size_t i=0;i<count;i++) {
        if(grid[i]<127) continue;
        if(found<capacity) indices[found]=(int32_t)i;
        found++;
    }
    return found;
}

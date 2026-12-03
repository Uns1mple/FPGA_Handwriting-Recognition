#pragma once
#include <stdint.h>
#include <stddef.h>
#include <string.h>

static constexpr size_t IMAGE_PAYLOAD_BYTES=2560;
static constexpr size_t IMAGE_PACKET_BYTES=32+IMAGE_PAYLOAD_BYTES;
static inline uint32_t imageCrc32(const uint8_t *data,size_t length) {
    uint32_t crc=0xFFFFFFFFu;
    for (size_t i=0;i<length;i++) {
        crc^=data[i];
        for (unsigned k=0;k<8;k++) crc=(crc&1u) ? (crc>>1)^0xEDB88320u : crc>>1;
    }
    return crc^0xFFFFFFFFu;
}
static inline void imagePut16(uint8_t *p,uint16_t v) {p[0]=uint8_t(v);p[1]=uint8_t(v>>8);}
static inline void imagePut32(uint8_t *p,uint32_t v) {
    for (unsigned i=0;i<4;i++) p[i]=uint8_t(v>>(8*i));
}
static inline uint16_t imageTestPixel(unsigned x,unsigned y,uint32_t frameId) {
    uint16_t pixel;
    if (x==0 || x==319 || y==0 || y==239) return 0xFFFF;
    if (x<=12 && y<=12) return 0xF800;
    if (x>=307 && y<=12) return 0x07E0;
    if (x<=12 && y>=227) return 0x001F;
    if (x>=307 && y>=227) return 0xFFE0;
    if (y==119) return (frameId&1) ? 0xF81F : 0x07FF;
    if (x==159) return 0xFFE0;
    if (y<120) {
        if (x<80) pixel=0xF800;
        else if (x<160) pixel=0x07E0;
        else if (x<240) pixel=0x001F;
        else pixel=0xFFFF;
        if (frameId&1) pixel=uint16_t(~pixel);
        return pixel;
    }
    return (((x>>4)^(y>>4)^frameId)&1) ? 0xFFFF : 0x0000;
}
static inline void fillImagePacket(uint8_t *p,uint32_t frameId,uint16_t chunk) {
    memset(p,0,32);
    p[0]='E';p[1]='I';p[2]='M';p[3]='G';p[4]=1;p[5]=1;p[6]=1;
    p[7]=chunk==0 ? 1 : chunk==59 ? 2 : 0;
    imagePut32(p+8,frameId);imagePut32(p+12,uint32_t(chunk)*IMAGE_PAYLOAD_BYTES);
    imagePut16(p+16,320);imagePut16(p+18,240);imagePut16(p+20,IMAGE_PAYLOAD_BYTES);imagePut16(p+22,chunk);
    for (unsigned i=0;i<IMAGE_PAYLOAD_BYTES/2;i++) {
        unsigned pos=unsigned(chunk)*1280+i;
        uint16_t pixel=imageTestPixel(pos%320,pos/320,frameId);
        p[32+2*i]=uint8_t(pixel>>8);p[33+2*i]=uint8_t(pixel);
    }
    imagePut32(p+24,imageCrc32(p+32,IMAGE_PAYLOAD_BYTES));
    imagePut32(p+28,imageCrc32(p,28));
}

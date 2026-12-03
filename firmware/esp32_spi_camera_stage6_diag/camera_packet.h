#pragma once
#include "image_protocol.h"
static constexpr size_t CAMERA_FRAME_BYTES=320u*240u*2u;
static inline bool cameraFrameGeometryValid(size_t width,size_t height,size_t length) {
    return width==320 && height==240 && length==CAMERA_FRAME_BYTES;
}
static inline bool fillCameraPacket(uint8_t *p,const uint8_t *frame,size_t length,
                                   uint32_t frameId,uint16_t chunk,bool swapBytes) {
    if (!p || !frame || length!=CAMERA_FRAME_BYTES || chunk>=60) return false;
    const size_t offset=size_t(chunk)*IMAGE_PAYLOAD_BYTES;
    memset(p,0,32);
    p[0]='E';p[1]='I';p[2]='M';p[3]='G';p[4]=1;p[5]=2;p[6]=1;
    p[7]=chunk==0 ? 1 : chunk==59 ? 2 : 0;
    imagePut32(p+8,frameId);imagePut32(p+12,uint32_t(offset));
    imagePut16(p+16,320);imagePut16(p+18,240);imagePut16(p+20,IMAGE_PAYLOAD_BYTES);imagePut16(p+22,chunk);
    if (!swapBytes) memcpy(p+32,frame+offset,IMAGE_PAYLOAD_BYTES);
    else for (size_t i=0;i<IMAGE_PAYLOAD_BYTES;i+=2) {
        p[32+i]=frame[offset+i+1];p[33+i]=frame[offset+i];
    }
    imagePut32(p+24,imageCrc32(p+32,IMAGE_PAYLOAD_BYTES));
    imagePut32(p+28,imageCrc32(p,28));
    return true;
}

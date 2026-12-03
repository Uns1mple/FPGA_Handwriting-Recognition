#pragma once
// Default: real scene. Set to1 for the OV2640's internal sensor color bars.
#ifndef CAM_SENSOR_COLORBAR
#define CAM_SENSOR_COLORBAR 0
#endif
// Protocol is RGB565 high byte first. Flip only after a color-bar/known-color check.
#ifndef CAM_RGB565_SWAP_BYTES
#define CAM_RGB565_SWAP_BYTES 0
#endif
#define CAM_XCLK_HZ 20000000
#define CAM_HMIRROR 0
#define CAM_VFLIP 0

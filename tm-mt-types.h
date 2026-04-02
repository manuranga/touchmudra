// tm-mt-types.h: Shared MultitouchSupport type definitions

#ifndef TM_MT_TYPES_H
#define TM_MT_TYPES_H

typedef struct { float x, y; } MTPoint;
typedef struct { MTPoint position, velocity; } MTReadout;

typedef struct {
    int frame;
    double timestamp;
    int identifier;
    int state;
    int fingerID;
    int handID;
    MTReadout normalized;
    float size;
    int zero1;
    float angle;
    float majorAxis;
    float minorAxis;
    MTReadout absoluteVector;
    int zero2[2];
    float density;
} MTTouch;

typedef void *MTDeviceRef;
typedef void (*MTContactCallbackFunction)(MTDeviceRef, MTTouch*, int, double, int);

#endif // TM_MT_TYPES_H

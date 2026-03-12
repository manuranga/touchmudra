// gesture-mt-load.h: MultitouchSupport framework loading and timing
// Shared by gesture-detector.h (live detection) and gesture-capture.m (recording)

#ifndef GESTURE_MT_LOAD_H
#define GESTURE_MT_LOAD_H

#include "gesture-mt-types.h"
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <sys/time.h>
#include <stdio.h>

static double now_seconds(void) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return tv.tv_sec + tv.tv_usec / 1000000.0;
}

static CFArrayRef (*MTDeviceCreateList)(void);
static void (*MTRegisterContactFrameCallback)(MTDeviceRef, MTContactCallbackFunction);
static void (*MTDeviceStart)(MTDeviceRef, int);
static void (*MTDeviceStop)(MTDeviceRef);
static int (*MTDeviceGetDeviceID)(MTDeviceRef, uint64_t *);
static int (*MTDeviceIsBuiltIn)(MTDeviceRef);
static int (*MTDeviceGetSensorSurfaceDimensions)(MTDeviceRef, int*, int*);

static int load_multitouch_framework(void) {
    void *handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY);
    if (!handle) { fprintf(stderr, "Failed to load MultitouchSupport: %s\n", dlerror()); return 0; }
    MTDeviceCreateList = dlsym(handle, "MTDeviceCreateList");
    MTRegisterContactFrameCallback = dlsym(handle, "MTRegisterContactFrameCallback");
    MTDeviceStart = dlsym(handle, "MTDeviceStart");
    MTDeviceStop = dlsym(handle, "MTDeviceStop");
    MTDeviceGetDeviceID = dlsym(handle, "MTDeviceGetDeviceID");
    MTDeviceIsBuiltIn = dlsym(handle, "MTDeviceIsBuiltIn");
    MTDeviceGetSensorSurfaceDimensions = dlsym(handle, "MTDeviceGetSensorSurfaceDimensions");
    return MTDeviceCreateList && MTRegisterContactFrameCallback && MTDeviceStart && MTDeviceStop;
}

#endif // GESTURE_MT_LOAD_H

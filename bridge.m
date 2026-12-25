#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#include <dlfcn.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <pthread.h>
#include <stdatomic.h>

// Wine 11.19 mmdevapi/unixlib.h, x86_64 Unix ABI. Keep all other calls native.
typedef int32_t (*Entry)(void *);
enum { Create=5, Release=6, Start=7, Capture=12, Loopback=15, Count=37 };
Entry __wine_unix_call_funcs[Count], __wine_unix_call_wow64_funcs[Count];
static Entry *original;
typedef struct {
    const uint16_t *name; const char *device;
    char *out; uint32_t length; int32_t result;
} Query;
typedef struct {
    const uint16_t *name; const char *device;
    int32_t flow, share; uint32_t flags;
    int64_t duration, period; const void *format;
    int32_t result; uint32_t *channels; uint64_t *handle;
} CreateArgs;
typedef struct { uint64_t handle; int32_t result; } Stream;
typedef struct {
    uint64_t handle; int32_t result; void **data;
    uint32_t *frames, *flags; uint64_t *position, *timestamp;
} Packet;
_Static_assert(offsetof(CreateArgs,result)==56, "Wine ABI");
static AudioObjectID tap, device;
static char uid[96];
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static _Atomic uint64_t active;
static atomic_uint packets;
static atomic_bool checkSignal;

static void cleanup(void) {
    if (device) AudioHardwareDestroyAggregateDevice(device);
    if (tap) AudioHardwareDestroyProcessTap(tap);
    tap=device=0;
}

static bool prepare(void) {
    if (device) return true;
    @autoreleasepool {
        CATapDescription *desc = [[CATapDescription alloc] initStereoGlobalTapButExcludeProcesses:@[]];
        desc.name=@"Flydigi Loopback";
        desc.UUID=[NSUUID UUID];
        desc.privateTap=YES;
        desc.muteBehavior=CATapUnmuted;
        OSStatus err=AudioHardwareCreateProcessTap(desc,&tap);
        if (!err) {
            NSString *key=[@"local.flydigi.tap." stringByAppendingString:desc.UUID.UUIDString];
            strlcpy(uid,key.UTF8String,sizeof uid);
            NSDictionary *spec=@{
                @kAudioAggregateDeviceNameKey: @"Flydigi Loopback",
                @kAudioAggregateDeviceUIDKey: key,
                @kAudioAggregateDeviceIsPrivateKey: @YES,
                @kAudioAggregateDeviceIsStackedKey: @NO,
                @kAudioAggregateDeviceTapAutoStartKey: @YES,
                @kAudioAggregateDeviceSubDeviceListKey: @[],
                @kAudioAggregateDeviceTapListKey: @[@{
                    @kAudioSubTapUIDKey: desc.UUID.UUIDString,
                    @kAudioSubTapDriftCompensationKey: @YES
                }]
            };
            err=AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)spec,&device);
        }
        fprintf(stderr,"[FD] CoreAudio tap=%u device=%u status=%d\n",tap,device,err);
        if (err || !device) { cleanup(); return false; }
        return true;
    }
}

static int32_t query(void *ptr) {
    Query *q=ptr;
    pthread_mutex_lock(&lock);
    if (!prepare()) q->result=0x80004005;
    else if (!q->out || q->length<=strlen(uid)) {
        q->length=(uint32_t)strlen(uid)+1;
        q->result=0xc0000023; // STATUS_BUFFER_TOO_SMALL; Wine allocates the UID.
    } else {
        strlcpy(q->out,uid,q->length);
        q->result=0;
    }
    pthread_mutex_unlock(&lock);
    return 0;
}

static int32_t create(void *ptr) {
    CreateArgs *a=ptr;
    if (a->flow!=1) return original[Create](ptr);
    // Capture is only the system-audio loopback tap. Never open the microphone.
    if (!(a->flags & 0x20000)) {
        a->result=0x8889000a;
        fprintf(stderr,"[FD] blocked microphone capture\n");
        return 0;
    }
    pthread_mutex_lock(&lock);
    int32_t rc=0;
    if (active || !device || strcmp(a->device,uid)) a->result=0x8889000a;
    else {
        rc=original[Create](ptr);
        if (!rc && !a->result) {
            packets=0;
            checkSignal=true;
            active=*a->handle;
        }
        else cleanup();
    }
    fprintf(stderr,"[FD] capture create=%08x\n",a->result);
    pthread_mutex_unlock(&lock);
    return rc;
}

static int32_t start(void *ptr) {
    Stream *s=ptr;
    int32_t rc=original[Start](ptr);
    if (active && active==s->handle) fprintf(stderr,"[FD] capture start=%08x\n",s->result);
    return rc;
}

static int32_t capture(void *ptr) {
    Packet *p=ptr;
    int32_t rc=original[Capture](ptr);
    if (active && active==p->handle && !rc && !p->result && *p->frames) {
        unsigned n=++packets;
        if (n==1 || n==100) fprintf(stderr,"[FD] WASAPI packets=%u frames=%u\n",n,*p->frames);
        // Check just the first byte per frame's worth of bytes, regardless of PCM width.
        if (checkSignal && !(*p->flags & 2) && *p->data) {
            const uint8_t *bytes=*p->data;
            for (uint32_t i=0;i<*p->frames;i++) {
                if (!bytes[i]) continue;
                checkSignal=false;
                fprintf(stderr,"[FD] nonzero PCM detected\n");
                break;
            }
        }
    }
    return rc;
}

static int32_t releaseStream(void *ptr) {
    Stream *s=ptr;
    int32_t rc=original[Release](ptr);
    if (active && active==s->handle) {
        pthread_mutex_lock(&lock);
        active=0;
        cleanup();
        pthread_mutex_unlock(&lock);
    }
    return rc;
}

static NSInteger (*origAuthStatus)(id, SEL, NSString *);
static NSInteger patchedAuthStatus(id self, SEL _cmd, NSString *mediaType) {
    // Capture only opens our CoreAudio Process Tap (never the microphone).
    // Report audio capture authorized so coreaudio-original.so skips AVCaptureDevice
    // microphone TCC prompts/crashes when the host app lacks NSMicrophoneUsageDescription.
    if (!mediaType || [mediaType isEqualToString:@"soun"]) return 3;
    return origAuthStatus ? origAuthStatus(self, _cmd, mediaType) : 3;
}

__attribute__((constructor)) static void loadBackend(void) {
    void *handle=dlopen("@loader_path/coreaudio-original.so",RTLD_NOW|RTLD_LOCAL);
    if (!handle) { fprintf(stderr,"[FD] %s\n",dlerror()); abort(); }
    Class avCapture = objc_getClass("AVCaptureDevice");
    if (avCapture) {
        // Trigger +initialize so AVFoundation installs its real class method before swizzling.
        ((id (*)(id, SEL))objc_msgSend)((id)avCapture, @selector(class));
        Method authMethod = class_getClassMethod(avCapture, @selector(authorizationStatusForMediaType:));
        if (authMethod) {
            origAuthStatus = (NSInteger (*)(id, SEL, NSString *))method_setImplementation(authMethod, (IMP)patchedAuthStatus);
        }
    }
    original=dlsym(handle,"__wine_unix_call_funcs");
    Entry *wow=dlsym(handle,"__wine_unix_call_wow64_funcs");
    if (!original || !wow || original[Loopback]!=original[1]) abort();
    memcpy(__wine_unix_call_funcs,original,sizeof __wine_unix_call_funcs);
    memcpy(__wine_unix_call_wow64_funcs,wow,sizeof __wine_unix_call_wow64_funcs);
    __wine_unix_call_funcs[Loopback]=query;
    __wine_unix_call_funcs[Create]=create;
    __wine_unix_call_funcs[Start]=start;
    __wine_unix_call_funcs[Capture]=capture;
    __wine_unix_call_funcs[Release]=releaseStream;
    fprintf(stderr,"[FD] loopback backend ready\n");
}

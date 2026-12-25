#import <Foundation/Foundation.h>
#import <IOKit/hid/IOHIDManager.h>
#import <IOKit/IOKitLib.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

// Publishes controller state for the Wine XInput DLL.
// The APEX 6 XUSB interface is left free so OpenJoystickDriver can own it.
// Live buttons are read from the virtual Xbox controller that driver creates.
enum { FlydigiVid = 0x37d7, FlydigiPid = 0x2502, XboxVid = 0x045e };

typedef struct __attribute__((packed)) {
    char magic[4];
    uint32_t seq;
    uint16_t buttons;
    uint8_t lt, rt;
    int16_t lx, ly, rx, ry;
    uint8_t connected;
    uint8_t reserved;
    uint64_t updatedMs;
} State;

static NSString *statePath;
static uint32_t sequence = 1;
static State last;
static int haveLast;
static int padPresent;

static uint64_t nowMs(void) {
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    return (uint64_t)ts.tv_sec * 1000ull + (uint64_t)ts.tv_nsec / 1000000ull;
}

static void writeState(State *s) {
    s->updatedMs = nowMs();
    NSData *data = [NSData dataWithBytes:s length:sizeof(*s)];
    NSString *tmp = [statePath stringByAppendingString:@".tmp"];
    if ([data writeToFile:tmp atomically:NO]) {
        [[NSFileManager defaultManager] removeItemAtPath:statePath error:nil];
        [[NSFileManager defaultManager] moveItemAtPath:tmp toPath:statePath error:nil];
    }
}

static void publish(State *s) {
    int changed = !haveLast || s->buttons != last.buttons || s->lt != last.lt || s->rt != last.rt ||
        s->lx != last.lx || s->ly != last.ly || s->rx != last.rx || s->ry != last.ry ||
        s->connected != last.connected;
    if (changed) sequence++;
    s->seq = sequence;
    last = *s;
    haveLast = 1;
    writeState(s);
}

static int16_t axisFromHid(uint16_t value, int invert) {
    int centered = (int)value - 32768;
    if (invert) centered = -centered;
    if (centered > 32767) centered = 32767;
    if (centered < -32768) centered = -32768;
    return (int16_t)centered;
}

static uint8_t triggerFromHid(uint16_t value) {
    if (value > 1023) value = 1023;
    return (uint8_t)((value * 255u) / 1023u);
}

static void applyHat(uint8_t hat, uint16_t *buttons) {
    switch (hat) {
        case 1: *buttons |= 0x0001; break;
        case 2: *buttons |= 0x0001 | 0x0008; break;
        case 3: *buttons |= 0x0008; break;
        case 4: *buttons |= 0x0002 | 0x0008; break;
        case 5: *buttons |= 0x0002; break;
        case 6: *buttons |= 0x0002 | 0x0004; break;
        case 7: *buttons |= 0x0004; break;
        case 8: *buttons |= 0x0001 | 0x0004; break;
        default: break;
    }
}

static void publishXboxReport(const uint8_t *r, CFIndex n) {
    if (n < 16 || r[0] != 0x01) return;
    uint16_t lx = (uint16_t)(r[1] | (r[2] << 8));
    uint16_t ly = (uint16_t)(r[3] | (r[4] << 8));
    uint16_t rx = (uint16_t)(r[5] | (r[6] << 8));
    uint16_t ry = (uint16_t)(r[7] | (r[8] << 8));
    uint16_t lt = (uint16_t)(r[9] | ((r[10] & 0x03) << 8));
    uint16_t rt = (uint16_t)(r[11] | ((r[12] & 0x03) << 8));
    uint8_t hat = r[13] & 0x0f;
    uint16_t raw = (uint16_t)(r[14] | (r[15] << 8));
    uint16_t buttons = 0;
    if (raw & 0x0001) buttons |= 0x1000; // A
    if (raw & 0x0002) buttons |= 0x2000; // B
    if (raw & 0x0008) buttons |= 0x4000; // X
    if (raw & 0x0010) buttons |= 0x8000; // Y
    if (raw & 0x0040) buttons |= 0x0100; // LB
    if (raw & 0x0080) buttons |= 0x0200; // RB
    if (raw & 0x0400) buttons |= 0x0020; // View
    if (raw & 0x0800) buttons |= 0x0010; // Menu
    if (raw & 0x1000) buttons |= 0x0040; // LS
    if (raw & 0x2000) buttons |= 0x0080; // RS
    if (raw & 0x4000) buttons |= 0x0400; // Guide
    applyHat(hat, &buttons);

    State s;
    memset(&s, 0, sizeof s);
    memcpy(s.magic, "FDXI", 4);
    s.buttons = buttons;
    s.lt = triggerFromHid(lt);
    s.rt = triggerFromHid(rt);
    s.lx = axisFromHid(lx, 0);
    s.ly = axisFromHid(ly, 1);
    s.rx = axisFromHid(rx, 0);
    s.ry = axisFromHid(ry, 1);
    s.connected = 1;
    padPresent = 1;
    publish(&s);
}

static void publishIdleConnected(void) {
    State s;
    memset(&s, 0, sizeof s);
    memcpy(s.magic, "FDXI", 4);
    s.connected = padPresent ? 1 : 0;
    if (haveLast && last.connected == s.connected && padPresent) {
        last.connected = 1;
        writeState(&last);
        return;
    }
    publish(&s);
}

static int flydigiAttached(void) {
    CFMutableDictionaryRef match = IOServiceMatching("IOUSBHostDevice");
    io_iterator_t it = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, match, &it) != KERN_SUCCESS) return 0;
    io_service_t cur;
    int found = 0;
    while ((cur = IOIteratorNext(it))) {
        int vid = 0, pid = 0;
        CFNumberRef v = IORegistryEntryCreateCFProperty(cur, CFSTR("idVendor"), kCFAllocatorDefault, 0);
        CFNumberRef p = IORegistryEntryCreateCFProperty(cur, CFSTR("idProduct"), kCFAllocatorDefault, 0);
        if (v) { CFNumberGetValue(v, kCFNumberIntType, &vid); CFRelease(v); }
        if (p) { CFNumberGetValue(p, kCFNumberIntType, &pid); CFRelease(p); }
        IOObjectRelease(cur);
        if (vid == FlydigiVid && pid == FlydigiPid) { found = 1; break; }
    }
    IOObjectRelease(it);
    return found;
}

static void onReport(void *ctx, IOReturn result, void *sender, IOHIDReportType type, uint32_t reportID, uint8_t *report, CFIndex len) {
    (void)ctx; (void)result; (void)sender; (void)type; (void)reportID;
    publishXboxReport(report, len);
}

static uint8_t reportBuf[8][64];
static int reportSlot;

static void onMatch(void *ctx, IOReturn result, void *sender, IOHIDDeviceRef dev) {
    (void)ctx; (void)result; (void)sender;
    int vid = [(__bridge NSNumber *)IOHIDDeviceGetProperty(dev, CFSTR(kIOHIDVendorIDKey)) intValue];
    int page = [(__bridge NSNumber *)IOHIDDeviceGetProperty(dev, CFSTR(kIOHIDPrimaryUsagePageKey)) intValue];
    int usage = [(__bridge NSNumber *)IOHIDDeviceGetProperty(dev, CFSTR(kIOHIDPrimaryUsageKey)) intValue];
    if (vid != XboxVid || page != 1 || usage != 5) return;
    if (IOHIDDeviceOpen(dev, kIOHIDOptionsTypeNone) != kIOReturnSuccess) return;
    uint8_t *buf = reportBuf[reportSlot++ % 8];
    IOHIDDeviceRegisterInputReportCallback(dev, buf, 64, onReport, NULL);
    IOHIDDeviceScheduleWithRunLoop(dev, CFRunLoopGetMain(), kCFRunLoopDefaultMode);
    fprintf(stderr, "[FD] reading OpenJoystickDriver virtual controller\n");
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: xinput-bridge <state-file>\n");
            return 1;
        }
        statePath = [NSString stringWithUTF8String:argv[1]];
        padPresent = flydigiAttached();
        publishIdleConnected();

        IOHIDManagerRef mgr = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
        IOHIDManagerSetDeviceMatching(mgr, NULL);
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, onMatch, NULL);
        IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), kCFRunLoopDefaultMode);
        IOHIDManagerOpen(mgr, kIOHIDOptionsTypeNone);

        [NSTimer scheduledTimerWithTimeInterval:0.2 repeats:YES block:^(NSTimer *timer) {
            (void)timer;
            padPresent = flydigiAttached() || padPresent;
            if (!flydigiAttached()) padPresent = 0;
            if (haveLast && last.connected && padPresent) writeState(&last);
            else publishIdleConnected();
        }];
        fprintf(stderr, "[FD] xinput bridge waiting for virtual controller, XUSB left free\n");
        [[NSRunLoop mainRunLoop] run];
    }
    return 0;
}

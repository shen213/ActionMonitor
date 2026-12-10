#include "CHardwareBridge.h"
#include <IOKit/hidsystem/IOHIDEventSystemClient.h>
#include <IOKit/hidsystem/IOHIDServiceClient.h>
#include <dlfcn.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

struct AMHIDReader {
    IOHIDEventSystemClientRef client;
    CFMutableArrayRef services, names;
    CFTypeRef (*event)(IOHIDServiceClientRef, int32_t, CFTypeRef, uint32_t);
    double (*field)(CFTypeRef, int32_t);
};

void am_hid_close(AMHIDReader *r) {
    if (!r) return;
    if (r->services) CFRelease(r->services);
    if (r->names) CFRelease(r->names);
    if (r->client) CFRelease(r->client);
    free(r);
}

// Only named CPU cluster sensors. PMU, NAND, battery and generic SoC sensors
// do not identify the temperature of a CPU core.
static bool cpu_product(CFStringRef product) {
    char text[96];
    if (!product || CFGetTypeID(product) != CFStringGetTypeID() ||
        !CFStringGetCString(product, text, sizeof(text), kCFStringEncodingUTF8)) return false;
    const char *prefix = "pACC MTR Temp Sensor";
    size_t length = strlen(prefix);
    if (strncmp(text, prefix, length) && strncmp(text, "eACC MTR Temp Sensor", length)) return false;
    const char *suffix = text + length;
    while (*suffix == ' ') suffix++;
    return *suffix && strspn(suffix, "0123456789") == strlen(suffix);
}

AMHIDReader *am_hid_open(void) {
    AMHIDReader *r = calloc(1, sizeof(*r));
    if (!r) return NULL;
    IOHIDEventSystemClientRef (*create)(CFAllocatorRef) = dlsym(RTLD_DEFAULT, "IOHIDEventSystemClientCreate");
    void (*match)(IOHIDEventSystemClientRef, CFDictionaryRef) = dlsym(RTLD_DEFAULT, "IOHIDEventSystemClientSetMatching");
    r->event = dlsym(RTLD_DEFAULT, "IOHIDServiceClientCopyEvent");
    r->field = dlsym(RTLD_DEFAULT, "IOHIDEventGetFloatValue");
    if (!create || !match || !r->event || !r->field) goto unavailable;
    r->client = create(NULL);
    if (!r->client) goto unavailable;
    int page = 0xff00, usage = 5;
    CFNumberRef pageNumber = CFNumberCreate(NULL, kCFNumberIntType, &page);
    CFNumberRef usageNumber = CFNumberCreate(NULL, kCFNumberIntType, &usage);
    const void *keys[] = {CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage")};
    const void *values[] = {pageNumber, usageNumber};
    CFDictionaryRef filter = CFDictionaryCreate(NULL, keys, values, 2,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    match(r->client, filter);
    CFRelease(filter);
    CFRelease(pageNumber);
    CFRelease(usageNumber);
    CFArrayRef all = IOHIDEventSystemClientCopyServices(r->client);
    if (!all) goto unavailable;
    r->services = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    r->names = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    for (CFIndex i = 0; i < CFArrayGetCount(all); i++) {
        IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(all, i);
        CFTypeRef name = IOHIDServiceClientCopyProperty(service, CFSTR("Product"));
        if (cpu_product(name)) {
            CFArrayAppendValue(r->services, service);
            CFArrayAppendValue(r->names, name);
        }
        if (name) CFRelease(name);
    }
    CFRelease(all);
    if (CFArrayGetCount(r->services)) return r;
unavailable:
    am_hid_close(r);
    return NULL;
}

bool am_hid_hottest(AMHIDReader *r, double *temperature, char *name, size_t capacity) {
    if (!r) return false;
    CFIndex hottest = -1;
    for (CFIndex i = 0; i < CFArrayGetCount(r->services); i++) {
        IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(r->services, i);
        CFTypeRef event = r->event(service, 15, NULL, 0);
        if (!event) continue;
        double value = r->field(event, 15 << 16);
        CFRelease(event);
        if (isfinite(value) && value > 0 && value < 130 && (hottest < 0 || value > *temperature)) {
            hottest = i;
            *temperature = value;
        }
    }
    return hottest >= 0 && CFStringGetCString(CFArrayGetValueAtIndex(r->names, hottest),
        name, capacity, kCFStringEncodingUTF8);
}

#include "CHardwareBridge.h"
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <stdlib.h>

struct AMEnergyReader {
    void *library;
    CFTypeRef subscription;
    CFMutableDictionaryRef channels;
    CFDictionaryRef (*sample)(CFTypeRef, CFDictionaryRef, CFTypeRef);
    CFStringRef (*name)(CFDictionaryRef);
    CFStringRef (*unit)(CFDictionaryRef);
    int64_t (*integer)(CFDictionaryRef, int);
};

void am_energy_close(AMEnergyReader *reader) {
    if (!reader) return;
    if (reader->subscription) CFRelease(reader->subscription);
    if (reader->channels) CFRelease(reader->channels);
    if (reader->library) dlclose(reader->library);
    free(reader);
}

AMEnergyReader *am_energy_open(void) {
    AMEnergyReader *r = calloc(1, sizeof(*r));
    if (!r) return NULL;
    r->library = dlopen("/usr/lib/libIOReport.dylib", RTLD_LOCAL | RTLD_LAZY);
    if (!r->library) goto unavailable;
    CFDictionaryRef (*group)(CFStringRef, CFStringRef, uint64_t, uint64_t, uint64_t) =
        dlsym(r->library, "IOReportCopyChannelsInGroup");
    CFTypeRef (*subscribe)(CFAllocatorRef, CFMutableDictionaryRef, CFMutableDictionaryRef *, uint64_t, CFTypeRef) =
        dlsym(r->library, "IOReportCreateSubscription");
    r->sample = dlsym(r->library, "IOReportCreateSamples");
    r->name = dlsym(r->library, "IOReportChannelGetChannelName");
    r->unit = dlsym(r->library, "IOReportChannelGetUnitLabel");
    r->integer = dlsym(r->library, "IOReportSimpleGetIntegerValue");
    if (!group || !subscribe || !r->sample || !r->name || !r->unit || !r->integer) goto unavailable;
    CFDictionaryRef offered = group(CFSTR("Energy Model"), NULL, 0, 0, 0);
    if (!offered) goto unavailable;
    CFMutableDictionaryRef requested = CFDictionaryCreateMutableCopy(NULL, 0, offered);
    CFRelease(offered);
    if (!requested) goto unavailable;
    r->subscription = subscribe(NULL, requested, &r->channels, 0, NULL);
    CFRelease(requested);
    if (r->subscription && r->channels) return r;
unavailable:
    am_energy_close(r);
    return NULL;
}

bool am_energy_read(AMEnergyReader *r, AMEnergyCounter *cpu, AMEnergyCounter *gpu) {
    *cpu = *gpu = (AMEnergyCounter){.count = -1};
    if (!r) return false;
    CFDictionaryRef sample = r->sample(r->subscription, r->channels, NULL);
    if (!sample) return false;
    CFArrayRef channels = CFDictionaryGetValue(sample, CFSTR("IOReportChannels"));
    if (channels && CFGetTypeID(channels) == CFArrayGetTypeID()) {
        bool seenCPU = false, seenGPU = false;
        for (CFIndex i = 0; i < CFArrayGetCount(channels); i++) {
            CFDictionaryRef item = CFArrayGetValueAtIndex(channels, i);
            if (CFGetTypeID(item) != CFDictionaryGetTypeID()) continue;
            CFStringRef name = r->name(item);
            if (!name) continue;
            AMEnergyCounter *counter;
            bool *seen;
            if (CFEqual(name, CFSTR("CPU Energy"))) { counter = cpu; seen = &seenCPU; }
            else if (CFEqual(name, CFSTR("GPU Energy"))) { counter = gpu; seen = &seenGPU; }
            else continue;
            // Ambiguous aggregate channels must not be added together.
            if (*seen) { counter->count = -1; continue; }
            *seen = true;
            CFStringRef unit = r->unit(item);
            if (unit && CFGetTypeID(unit) == CFStringGetTypeID() &&
                CFStringGetCString(unit, counter->unit, sizeof(counter->unit), kCFStringEncodingUTF8))
                counter->count = r->integer(item, 0);
        }
    }
    CFRelease(sample);
    return cpu->count >= 0 || gpu->count >= 0;
}

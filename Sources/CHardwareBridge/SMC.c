#include "CHardwareBridge.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <math.h>
#include <string.h>

// User-client selector 2 takes this fixed SMCParamStruct layout on both 64-bit ABIs.
typedef struct {
    uint32_t key;
    uint8_t version[6], padding[2], powerLimits[16];
    uint32_t size, type;
    uint8_t attributes, reserved[3], result, status, command, alignment;
    uint32_t index;
    uint8_t bytes[32];
} SMCFrame;
_Static_assert(sizeof(SMCFrame) == 80 && offsetof(SMCFrame, bytes) == 48, "SMC ABI");

uint32_t am_smc_open(void) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!service) return 0;
    io_connect_t connection = 0;
    kern_return_t result = IOServiceOpen(service, mach_task_self(), 0, &connection);
    IOObjectRelease(service);
    return result == KERN_SUCCESS ? connection : 0;
}

void am_smc_close(uint32_t connection) {
    if (connection) IOServiceClose(connection);
}

static bool request(uint32_t connection, SMCFrame *input, SMCFrame *output) {
    size_t size = sizeof(*output);
    return connection && IOConnectCallStructMethod(connection, 2, input, sizeof(*input),
           output, &size) == KERN_SUCCESS && size == sizeof(*output) && !output->result;
}

bool am_smc_lookup(uint32_t connection, const char *name, AMSMCKey *key) {
    if (strlen(name) != 4) return false;
    uint32_t code;
    memcpy(&code, name, 4);
    SMCFrame input = {.key = CFSwapInt32BigToHost(code), .command = 9}, output = {0};
    if (!request(connection, &input, &output)) return false;
    // Only accept numeric formats understood by this reader.
    if (!((output.type == 'flt ' && output.size == 4) ||
          ((output.type == 'sp78' || output.type == 'sp96' || output.type == 'fp88') && output.size == 2))) return false;
    *key = (AMSMCKey){input.key, output.type, output.size};
    return true;
}

bool am_smc_read(uint32_t connection, AMSMCKey key, double *value) {
    SMCFrame input = {.key = key.code, .size = key.size, .command = 5}, output = {0};
    if (!request(connection, &input, &output)) return false;
    if (key.type == 'flt ') {
        float raw;
        memcpy(&raw, output.bytes, sizeof(raw));
        *value = raw;
    } else {
        uint16_t raw = ((uint16_t)output.bytes[0] << 8) | output.bytes[1];
        if (key.type == 'fp88') *value = raw / 256.0;
        else *value = (int16_t)raw / (key.type == 'sp96' ? 64.0 : 256.0);
    }
    return isfinite(*value);
}

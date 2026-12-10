#pragma once
#include <mach/mach.h>

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// All fields used by the memory sampler exist in revision 1.
enum { AM_VM_STATISTICS_WORDS = HOST_VM_INFO64_REV1_COUNT };

// Darwin initializes this process-wide value before application code runs.
static inline vm_size_t am_kernel_page_size(void) { return vm_kernel_page_size; }

typedef struct {
    uint32_t code, type, size;
} AMSMCKey;

uint32_t am_smc_open(void);
void am_smc_close(uint32_t connection);
bool am_smc_lookup(uint32_t connection, const char *name, AMSMCKey *key);
bool am_smc_read(uint32_t connection, AMSMCKey key, double *value);

typedef struct AMEnergyReader AMEnergyReader;
typedef struct {
    int64_t count;       // Negative means unavailable.
    char unit[16];
} AMEnergyCounter;
AMEnergyReader *am_energy_open(void);
bool am_energy_read(AMEnergyReader *reader, AMEnergyCounter *cpu, AMEnergyCounter *gpu);
void am_energy_close(AMEnergyReader *reader);

typedef struct AMHIDReader AMHIDReader;
AMHIDReader *am_hid_open(void);
bool am_hid_hottest(AMHIDReader *reader, double *temperature, char *name, size_t capacity);
void am_hid_close(AMHIDReader *reader);

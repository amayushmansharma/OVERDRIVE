#ifndef OVERDRIVE_NATIVE_BRIDGE_H
#define OVERDRIVE_NATIVE_BRIDGE_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

// ---- System & Hardware Sysctl ----
int od_sysctl_string(const char *name, char *buf, size_t buf_len);
int od_sysctl_uint64(const char *name, uint64_t *out_val);
int od_sysctl_int32(const char *name, int32_t *out_val);

// ---- Mach CPU & Memory ----
typedef struct {
    uint64_t user;
    uint64_t system;
    uint64_t idle;
    uint64_t nice;
} od_cpu_ticks_t;

int od_read_system_cpu_ticks(od_cpu_ticks_t *out_ticks);
int od_read_per_core_cpu_ticks(od_cpu_ticks_t *out_cores, uint32_t max_cores, uint32_t *out_core_count);

typedef struct {
    uint64_t page_size;
    uint64_t free_pages;
    uint64_t active_pages;
    uint64_t inactive_pages;
    uint64_t wired_pages;
    uint64_t compressor_pages;
    uint64_t purgeable_pages;
    uint64_t speculative_pages;
} od_vm_stats_t;

int od_read_vm_stats(od_vm_stats_t *out_vm);

typedef struct {
    uint64_t total_bytes;
    uint64_t used_bytes;
    uint64_t free_bytes;
    bool encrypted;
} od_swap_usage_t;

int od_read_swap_usage(od_swap_usage_t *out_swap);
int od_read_memory_pressure_level(int32_t *out_level);

// ---- Process Accounting (libproc) with Subquery Status & Microsecond Identity ----
typedef enum {
    OD_SUBQUERY_VALID = 0,
    OD_SUBQUERY_PERMISSION_DENIED = 1,
    OD_SUBQUERY_PROCESS_DISAPPEARED = 2,
    OD_SUBQUERY_UNSUPPORTED = 3,
    OD_SUBQUERY_INVALID_RESPONSE = 4
} od_subquery_status_t;

typedef struct {
    int32_t pid;
    int32_t ppid;
    uint64_t start_tvsec;
    uint64_t start_tvusec;
    od_subquery_status_t identity_status;

    uint64_t user_time_ns;
    uint64_t system_time_ns;
    uint64_t phys_footprint_bytes;
    uint64_t interrupt_wakeups;
    od_subquery_status_t rusage_status;
    int32_t rusage_errno;

    uint64_t resident_size_bytes;
    od_subquery_status_t taskinfo_status;
    int32_t taskinfo_errno;
} od_proc_metrics_t;

int od_read_process_metrics(int32_t pid, od_proc_metrics_t *out_metrics);
int od_read_process_path(int32_t pid, char *out_path, size_t max_len);
int od_read_process_bsdinfo(int32_t pid, int32_t *out_ppid, uint64_t *out_start_tvsec, uint64_t *out_start_tvusec, int *out_errno);
int od_list_all_pids(int32_t *out_pids, int32_t max_pids, int32_t *out_count);

// ---- Public Power Source Info (IOKit.ps) ----
typedef struct {
    bool valid;
    bool ac_attached;
    bool has_battery;
    bool is_charging;
    int32_t battery_capacity_pct; // -1 if unavailable
    char power_source_type[32];
} od_power_source_t;

int od_read_power_source_info(od_power_source_t *out_info);

// ---- Optional Experimental IOReport Dynamic Loader (Filtered Subscription) ----
typedef struct od_ioreport_ctx od_ioreport_ctx_t;

typedef struct {
    char name[64];
    char unit[16];
    int64_t raw_delta;
    bool valid;
} od_ioreport_energy_channel_t;

typedef struct {
    bool library_loaded;
    bool symbols_resolved;
    bool subscription_created;
    uint32_t subscribed_channel_count;
    char channel_signature[192];
    char failure_reason[128];
} od_ioreport_status_t;

od_ioreport_ctx_t *od_ioreport_create(od_ioreport_status_t *out_status);
int od_ioreport_sample_energy_delta(
    od_ioreport_ctx_t *ctx,
    od_ioreport_energy_channel_t *out_channels,
    uint32_t max_channels,
    uint32_t *out_count,
    uint64_t *out_dt_ns
);
void od_ioreport_destroy(od_ioreport_ctx_t *ctx);

#ifdef __cplusplus
}
#endif

#endif // OVERDRIVE_NATIVE_BRIDGE_H

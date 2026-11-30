#include "NativeBridge.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/ps/IOPSKeys.h>
#include <IOKit/ps/IOPowerSources.h>
#include <dlfcn.h>
#include <errno.h>
#include <libproc.h>
#include <limits.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <mach/processor_info.h>
#include <stdlib.h>
#include <string.h>
#include <sys/proc_info.h>
#include <sys/resource.h>
#include <sys/sysctl.h>
#include <unistd.h>

// ---- Sysctl Helpers ----

int od_sysctl_string(const char *name, char *buf, size_t buf_len) {
    if (!name || !buf || buf_len == 0) return -1;
    size_t len = buf_len - 1;
    if (sysctlbyname(name, buf, &len, NULL, 0) != 0) {
        return -1;
    }
    buf[len < buf_len ? len : buf_len - 1] = '\0';
    return 0;
}

int od_sysctl_uint64(const char *name, uint64_t *out_val) {
    if (!name || !out_val) return -1;
    uint64_t val = 0;
    size_t len = sizeof(val);
    if (sysctlbyname(name, &val, &len, NULL, 0) != 0 || len != sizeof(val)) {
        return -1;
    }
    *out_val = val;
    return 0;
}

int od_sysctl_int32(const char *name, int32_t *out_val) {
    if (!name || !out_val) return -1;
    int32_t val = 0;
    size_t len = sizeof(val);
    if (sysctlbyname(name, &val, &len, NULL, 0) != 0 || len != sizeof(val)) {
        return -1;
    }
    *out_val = val;
    return 0;
}

// ---- Mach CPU & Memory ----

int od_read_system_cpu_ticks(od_cpu_ticks_t *out_ticks) {
    if (!out_ticks) return -1;
    host_cpu_load_info_data_t cpu_info;
    mach_msg_type_number_t count = HOST_CPU_LOAD_INFO_COUNT;
    kern_return_t kr = host_statistics64(
        mach_host_self(),
        HOST_CPU_LOAD_INFO,
        (host_info64_t)&cpu_info,
        &count
    );
    if (kr != KERN_SUCCESS || count < HOST_CPU_LOAD_INFO_COUNT) {
        return (int)kr;
    }
    out_ticks->user   = (uint64_t)cpu_info.cpu_ticks[CPU_STATE_USER];
    out_ticks->system = (uint64_t)cpu_info.cpu_ticks[CPU_STATE_SYSTEM];
    out_ticks->idle   = (uint64_t)cpu_info.cpu_ticks[CPU_STATE_IDLE];
    out_ticks->nice   = (uint64_t)cpu_info.cpu_ticks[CPU_STATE_NICE];
    return 0;
}

int od_read_per_core_cpu_ticks(od_cpu_ticks_t *out_cores, uint32_t max_cores, uint32_t *out_core_count) {
    if (!out_cores || !out_core_count || max_cores == 0) return -1;
    natural_t num_cpus = 0;
    processor_info_array_t cpu_info = NULL;
    mach_msg_type_number_t num_cpu_info = 0;

    kern_return_t kr = host_processor_info(
        mach_host_self(),
        PROCESSOR_CPU_LOAD_INFO,
        &num_cpus,
        &cpu_info,
        &num_cpu_info
    );
    if (kr != KERN_SUCCESS || cpu_info == NULL) {
        return (int)kr;
    }

    uint32_t result_status = 0;
    uint32_t expected_entries = (uint32_t)num_cpus * (uint32_t)CPU_STATE_MAX;
    if (num_cpu_info < expected_entries || num_cpus == 0 || num_cpus > max_cores) {
        result_status = -2;
    } else {
        for (uint32_t i = 0; i < (uint32_t)num_cpus; i++) {
            uint32_t base = i * (uint32_t)CPU_STATE_MAX;
            out_cores[i].user   = (uint64_t)(uint32_t)cpu_info[base + CPU_STATE_USER];
            out_cores[i].system = (uint64_t)(uint32_t)cpu_info[base + CPU_STATE_SYSTEM];
            out_cores[i].idle   = (uint64_t)(uint32_t)cpu_info[base + CPU_STATE_IDLE];
            out_cores[i].nice   = (uint64_t)(uint32_t)cpu_info[base + CPU_STATE_NICE];
        }
        *out_core_count = (uint32_t)num_cpus;
    }

    vm_size_t dealloc_size = (vm_size_t)num_cpu_info * sizeof(integer_t);
    vm_deallocate(mach_task_self(), (vm_address_t)cpu_info, dealloc_size);
    return (int)result_status;
}

int od_read_vm_stats(od_vm_stats_t *out_vm) {
    if (!out_vm) return -1;
    vm_size_t page_size = 0;
    kern_return_t pkr = host_page_size(mach_host_self(), &page_size);
    if (pkr != KERN_SUCCESS || page_size == 0) {
        return (int)pkr;
    }

    vm_statistics64_data_t vm_stat;
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    kern_return_t kr = host_statistics64(
        mach_host_self(),
        HOST_VM_INFO64,
        (host_info64_t)&vm_stat,
        &count
    );
    if (kr != KERN_SUCCESS || count < HOST_VM_INFO64_COUNT) {
        return (int)kr;
    }

    out_vm->page_size         = (uint64_t)page_size;
    out_vm->free_pages        = (uint64_t)vm_stat.free_count;
    out_vm->active_pages      = (uint64_t)vm_stat.active_count;
    out_vm->inactive_pages    = (uint64_t)vm_stat.inactive_count;
    out_vm->wired_pages       = (uint64_t)vm_stat.wire_count;
    out_vm->compressor_pages  = (uint64_t)vm_stat.compressor_page_count;
    out_vm->purgeable_pages   = (uint64_t)vm_stat.purgeable_count;
    out_vm->speculative_pages = (uint64_t)vm_stat.speculative_count;
    return 0;
}

int od_read_swap_usage(od_swap_usage_t *out_swap) {
    if (!out_swap) return -1;
    struct xsw_usage xsw;
    size_t len = sizeof(xsw);
    if (sysctlbyname("vm.swapusage", &xsw, &len, NULL, 0) != 0 || len != sizeof(xsw)) {
        return -1;
    }
    out_swap->total_bytes = xsw.xsu_total;
    out_swap->used_bytes  = xsw.xsu_used;
    out_swap->free_bytes  = xsw.xsu_avail;
    out_swap->encrypted   = (xsw.xsu_encrypted != 0);
    return 0;
}

int od_read_memory_pressure_level(int32_t *out_level) {
    return od_sysctl_int32("kern.memorystatus_vm_pressure_level", out_level);
}

// ---- libproc ----

static od_subquery_status_t map_errno_to_subquery(int err) {
    if (err == EPERM || err == EACCES) return OD_SUBQUERY_PERMISSION_DENIED;
    if (err == ESRCH) return OD_SUBQUERY_PROCESS_DISAPPEARED;
    if (err == ENOTSUP) return OD_SUBQUERY_UNSUPPORTED;
    return OD_SUBQUERY_INVALID_RESPONSE;
}

int od_read_process_metrics(int32_t pid, od_proc_metrics_t *out_metrics) {
    if (!out_metrics || pid <= 0) return -1;
    memset(out_metrics, 0, sizeof(*out_metrics));
    out_metrics->pid = pid;
    out_metrics->identity_status = OD_SUBQUERY_INVALID_RESPONSE;
    out_metrics->rusage_status = OD_SUBQUERY_INVALID_RESPONSE;
    out_metrics->taskinfo_status = OD_SUBQUERY_INVALID_RESPONSE;

    errno = 0;
    struct proc_bsdinfo bsd;
    int bsd_ret = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, (int)sizeof(bsd));
    if (bsd_ret == (int)sizeof(bsd)) {
        out_metrics->ppid = (int32_t)bsd.pbi_ppid;
        out_metrics->start_tvsec = (uint64_t)bsd.pbi_start_tvsec;
        out_metrics->start_tvusec = (uint64_t)bsd.pbi_start_tvusec;
        out_metrics->identity_status = OD_SUBQUERY_VALID;
    } else {
        int bsd_err = errno;
        out_metrics->identity_status = (bsd_ret == 0 && bsd_err == 0)
            ? OD_SUBQUERY_PROCESS_DISAPPEARED
            : map_errno_to_subquery(bsd_err);
        // Do not short-circuit if identity failed only by EPERM, unless process disappeared
        if (out_metrics->identity_status == OD_SUBQUERY_PROCESS_DISAPPEARED) {
            out_metrics->rusage_status = OD_SUBQUERY_PROCESS_DISAPPEARED;
            out_metrics->taskinfo_status = OD_SUBQUERY_PROCESS_DISAPPEARED;
            return -1;
        }
    }

    errno = 0;
    struct proc_taskinfo ti;
    int ti_ret = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &ti, (int)sizeof(ti));
    if (ti_ret == (int)sizeof(ti)) {
        out_metrics->resident_size_bytes = ti.pti_resident_size;
        out_metrics->taskinfo_status = OD_SUBQUERY_VALID;
    } else {
        int ti_err = errno;
        out_metrics->taskinfo_errno = ti_err;
        out_metrics->taskinfo_status = (ti_ret == 0 && ti_err == 0)
            ? OD_SUBQUERY_PROCESS_DISAPPEARED
            : map_errno_to_subquery(ti_err);
    }

    errno = 0;
    struct rusage_info_v4 ru;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&ru) == 0) {
        static mach_timebase_info_data_t s_tb = {0, 0};
        if (s_tb.denom == 0) {
            mach_timebase_info(&s_tb);
        }
        if (s_tb.denom > 0) {
            __uint128_t u_ns = ((__uint128_t)ru.ri_user_time * s_tb.numer) / s_tb.denom;
            __uint128_t s_ns = ((__uint128_t)ru.ri_system_time * s_tb.numer) / s_tb.denom;
            out_metrics->user_time_ns   = (u_ns > UINT64_MAX) ? UINT64_MAX : (uint64_t)u_ns;
            out_metrics->system_time_ns = (s_ns > UINT64_MAX) ? UINT64_MAX : (uint64_t)s_ns;
        } else {
            out_metrics->user_time_ns   = ru.ri_user_time;
            out_metrics->system_time_ns = ru.ri_system_time;
        }
        out_metrics->phys_footprint_bytes = ru.ri_phys_footprint;
        out_metrics->interrupt_wakeups    = ru.ri_interrupt_wkups;
        out_metrics->rusage_status        = OD_SUBQUERY_VALID;
    } else {
        int ru_err = errno;
        out_metrics->rusage_errno = ru_err;
        out_metrics->rusage_status = map_errno_to_subquery(ru_err);
    }
    return 0;
}

int od_read_process_path(int32_t pid, char *out_path, size_t max_len) {
    if (!out_path || max_len == 0 || pid <= 0) return -1;
    int ret = proc_pidpath(pid, out_path, (uint32_t)max_len);
    if (ret <= 0) {
        out_path[0] = '\0';
        return -1;
    }
    return 0;
}

int od_read_process_bsdinfo(int32_t pid, int32_t *out_ppid, uint64_t *out_start_tvsec, uint64_t *out_start_tvusec, int *out_errno) {
    if (pid <= 0) return -1;
    errno = 0;
    struct proc_bsdinfo bsd;
    int ret = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, (int)sizeof(bsd));
    if (ret != (int)sizeof(bsd)) {
        if (out_errno) *out_errno = errno;
        return -1;
    }
    if (out_ppid) *out_ppid = (int32_t)bsd.pbi_ppid;
    if (out_start_tvsec) *out_start_tvsec = (uint64_t)bsd.pbi_start_tvsec;
    if (out_start_tvusec) *out_start_tvusec = (uint64_t)bsd.pbi_start_tvusec;
    return 0;
}

int od_list_all_pids(int32_t *out_pids, int32_t max_pids, int32_t *out_count) {
    if (!out_pids || !out_count || max_pids <= 0) return -1;
    int bytes = proc_listallpids(out_pids, max_pids * (int)sizeof(int32_t));
    if (bytes <= 0) return -1;
    *out_count = bytes / (int)sizeof(int32_t);
    return 0;
}

// ---- Optional Experimental IOReport Dynamic Loader (Filtered Subscription) ----

typedef CFDictionaryRef (*ior_copy_channels_fn)(CFStringRef, CFStringRef, uint64_t, uint64_t, uint64_t);
typedef void *(*ior_create_sub_fn)(void *, CFDictionaryRef, CFMutableDictionaryRef *, uint64_t, void *);
typedef CFDictionaryRef (*ior_create_samples_fn)(void *, CFMutableDictionaryRef, void *);
typedef CFDictionaryRef (*ior_create_delta_fn)(CFDictionaryRef, CFDictionaryRef, void *);
typedef CFStringRef (*ior_get_str_fn)(CFDictionaryRef);
typedef int64_t (*ior_get_int_fn)(CFDictionaryRef, int32_t);
typedef int32_t (*ior_get_state_cnt_fn)(CFDictionaryRef);

struct od_ioreport_ctx {
    void *dl_handle;
    ior_copy_channels_fn fn_copy_channels;
    ior_create_sub_fn fn_create_sub;
    ior_create_samples_fn fn_create_samples;
    ior_create_delta_fn fn_create_delta;
    ior_get_str_fn fn_get_name;
    ior_get_str_fn fn_get_unit;
    ior_get_int_fn fn_get_int;
    ior_get_state_cnt_fn fn_get_state_cnt;

    void *subscription;
    CFMutableDictionaryRef subbed_channels;
    CFDictionaryRef prev_sample;
    uint64_t prev_uptime_ns;
    CFStringRef k_channels;
};

static uint64_t monotonic_ns_now(void) {
    return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
}

od_ioreport_ctx_t *od_ioreport_create(od_ioreport_status_t *out_status) {
    if (out_status) memset(out_status, 0, sizeof(*out_status));

    void *handle = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW);
    if (!handle) {
        if (out_status) snprintf(out_status->failure_reason, sizeof(out_status->failure_reason), "dlopen libIOReport.dylib failed");
        return NULL;
    }
    if (out_status) out_status->library_loaded = true;

    od_ioreport_ctx_t *ctx = calloc(1, sizeof(od_ioreport_ctx_t));
    if (!ctx) {
        dlclose(handle);
        return NULL;
    }
    ctx->dl_handle = handle;

    ctx->fn_copy_channels  = (ior_copy_channels_fn)dlsym(handle, "IOReportCopyChannelsInGroup");
    ctx->fn_create_sub     = (ior_create_sub_fn)dlsym(handle, "IOReportCreateSubscription");
    ctx->fn_create_samples = (ior_create_samples_fn)dlsym(handle, "IOReportCreateSamples");
    ctx->fn_create_delta   = (ior_create_delta_fn)dlsym(handle, "IOReportCreateSamplesDelta");
    ctx->fn_get_name       = (ior_get_str_fn)dlsym(handle, "IOReportChannelGetChannelName");
    ctx->fn_get_unit       = (ior_get_str_fn)dlsym(handle, "IOReportChannelGetUnitLabel");
    ctx->fn_get_int        = (ior_get_int_fn)dlsym(handle, "IOReportSimpleGetIntegerValue");
    ctx->fn_get_state_cnt  = (ior_get_state_cnt_fn)dlsym(handle, "IOReportStateGetCount");

    if (!ctx->fn_copy_channels || !ctx->fn_create_sub || !ctx->fn_create_samples ||
        !ctx->fn_create_delta || !ctx->fn_get_name || !ctx->fn_get_unit ||
        !ctx->fn_get_int || !ctx->fn_get_state_cnt) {
        if (out_status) snprintf(out_status->failure_reason, sizeof(out_status->failure_reason), "missing required IOReport symbol");
        od_ioreport_destroy(ctx);
        return NULL;
    }
    if (out_status) out_status->symbols_resolved = true;

    CFStringRef grp = CFSTR("Energy Model");
    CFDictionaryRef all_channels = ctx->fn_copy_channels(grp, NULL, 0, 0, 0);
    if (!all_channels) {
        if (out_status) snprintf(out_status->failure_reason, sizeof(out_status->failure_reason), "IOReportCopyChannelsInGroup returned NULL");
        od_ioreport_destroy(ctx);
        return NULL;
    }

    CFStringRef k_ch = CFSTR("IOReportChannels");
    CFArrayRef orig_arr = (CFArrayRef)CFDictionaryGetValue(all_channels, k_ch);
    CFMutableDictionaryRef filtered_dict = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, all_channels);
    CFMutableArrayRef filtered_arr = CFArrayCreateMutable(kCFAllocatorDefault, 4, &kCFTypeArrayCallBacks);

    bool has_cpu_energy = false;
    bool has_gpu_energy = false;
    CFIndex orig_n = orig_arr ? CFArrayGetCount(orig_arr) : 0;

    // First pass: detect if canonical GPU Energy exists
    for (CFIndex i = 0; i < orig_n; i++) {
        CFDictionaryRef item = (CFDictionaryRef)CFArrayGetValueAtIndex(orig_arr, i);
        if (!item || ctx->fn_get_state_cnt(item) > 0) continue;
        CFStringRef cf_name = ctx->fn_get_name(item);
        if (!cf_name) continue;
        char nb[64] = {0};
        if (CFStringGetCString(cf_name, nb, sizeof(nb), kCFStringEncodingUTF8)) {
            if (strcmp(nb, "CPU Energy") == 0) has_cpu_energy = true;
            if (strcmp(nb, "GPU Energy") == 0) has_gpu_energy = true;
        }
    }

    // Second pass: retain ONLY minimal required CPU & GPU channels (no 169-channel overhead)
    char sig_buf[192] = {0};
    size_t sig_pos = 0;
    for (CFIndex i = 0; i < orig_n; i++) {
        CFDictionaryRef item = (CFDictionaryRef)CFArrayGetValueAtIndex(orig_arr, i);
        if (!item || ctx->fn_get_state_cnt(item) > 0) continue;
        CFStringRef cf_name = ctx->fn_get_name(item);
        CFStringRef cf_unit = ctx->fn_get_unit(item);
        if (!cf_name || !cf_unit) continue;
        char nb[64] = {0};
        char ub[16] = {0};
        if (!CFStringGetCString(cf_name, nb, sizeof(nb), kCFStringEncodingUTF8)) continue;
        if (!CFStringGetCString(cf_unit, ub, sizeof(ub), kCFStringEncodingUTF8)) continue;

        bool keep = false;
        if (strcmp(nb, "CPU Energy") == 0) keep = true;
        else if (has_gpu_energy && strcmp(nb, "GPU Energy") == 0) keep = true;
        else if (!has_gpu_energy && strcmp(nb, "GPU") == 0) keep = true;

        if (keep && filtered_arr) {
            CFArrayAppendValue(filtered_arr, item);
            if (sig_pos < sizeof(sig_buf) - 1) {
                int wrote = snprintf(sig_buf + sig_pos, sizeof(sig_buf) - sig_pos,
                                     "%s%s(%s)", sig_pos > 0 ? "," : "", nb, ub);
                if (wrote > 0) sig_pos += (size_t)wrote;
            }
        }
    }

    if (!filtered_dict || !filtered_arr || CFArrayGetCount(filtered_arr) == 0 || !has_cpu_energy) {
        if (filtered_arr) CFRelease(filtered_arr);
        if (filtered_dict) CFRelease(filtered_dict);
        CFRelease(all_channels);
        if (out_status) snprintf(out_status->failure_reason, sizeof(out_status->failure_reason), "Required CPU/GPU energy channels missing in Energy Model");
        od_ioreport_destroy(ctx);
        return NULL;
    }

    CFDictionarySetValue(filtered_dict, k_ch, filtered_arr);
    uint32_t sub_count = (uint32_t)CFArrayGetCount(filtered_arr);

    CFMutableDictionaryRef subbed = NULL;
    void *sub = ctx->fn_create_sub(NULL, filtered_dict, &subbed, 0, NULL);
    CFRelease(filtered_arr);
    CFRelease(filtered_dict);
    CFRelease(all_channels);

    if (!sub || !subbed) {
        if (subbed) CFRelease(subbed);
        if (out_status) snprintf(out_status->failure_reason, sizeof(out_status->failure_reason), "IOReportCreateSubscription failed on filtered channels");
        od_ioreport_destroy(ctx);
        return NULL;
    }

    ctx->subscription = sub;
    ctx->subbed_channels = subbed;
    ctx->k_channels = CFSTR("IOReportChannels");
    ctx->prev_sample = ctx->fn_create_samples(ctx->subscription, ctx->subbed_channels, NULL);
    ctx->prev_uptime_ns = monotonic_ns_now();

    if (!ctx->prev_sample) {
        if (out_status) snprintf(out_status->failure_reason, sizeof(out_status->failure_reason), "initial IOReportCreateSamples failed");
        od_ioreport_destroy(ctx);
        return NULL;
    }

    if (out_status) {
        out_status->subscription_created = true;
        out_status->subscribed_channel_count = sub_count;
        snprintf(out_status->channel_signature, sizeof(out_status->channel_signature), "%s", sig_buf);
    }
    return ctx;
}

int od_ioreport_sample_energy_delta(
    od_ioreport_ctx_t *ctx,
    od_ioreport_energy_channel_t *out_channels,
    uint32_t max_channels,
    uint32_t *out_count,
    uint64_t *out_dt_ns
) {
    if (!ctx || !out_channels || !out_count || !out_dt_ns || max_channels == 0) return -1;
    *out_count = 0;

    CFDictionaryRef curr = ctx->fn_create_samples(ctx->subscription, ctx->subbed_channels, NULL);
    uint64_t curr_ns = monotonic_ns_now();
    if (!curr) return -2;

    if (curr_ns <= ctx->prev_uptime_ns) {
        CFRelease(curr);
        return -3;
    }
    uint64_t dt_ns = curr_ns - ctx->prev_uptime_ns;
    CFDictionaryRef delta = ctx->fn_create_delta(ctx->prev_sample, curr, NULL);
    CFRelease(ctx->prev_sample);
    ctx->prev_sample = curr;
    ctx->prev_uptime_ns = curr_ns;

    if (!delta) return -4;

    CFArrayRef arr = (CFArrayRef)CFDictionaryGetValue(delta, ctx->k_channels);
    CFIndex n = arr ? CFArrayGetCount(arr) : 0;
    uint32_t written = 0;

    for (CFIndex i = 0; i < n && written < max_channels; i++) {
        CFDictionaryRef item = (CFDictionaryRef)CFArrayGetValueAtIndex(arr, i);
        if (!item) continue;
        if (ctx->fn_get_state_cnt(item) > 0) continue;

        CFStringRef cf_name = ctx->fn_get_name(item);
        CFStringRef cf_unit = ctx->fn_get_unit(item);
        if (!cf_name || !cf_unit) continue;

        char name_buf[64] = {0};
        char unit_buf[16] = {0};
        if (!CFStringGetCString(cf_name, name_buf, sizeof(name_buf), kCFStringEncodingUTF8)) continue;
        if (!CFStringGetCString(cf_unit, unit_buf, sizeof(unit_buf), kCFStringEncodingUTF8)) continue;

        int64_t val = ctx->fn_get_int(item, 0);
        od_ioreport_energy_channel_t *dst = &out_channels[written];
        snprintf(dst->name, sizeof(dst->name), "%s", name_buf);
        snprintf(dst->unit, sizeof(dst->unit), "%s", unit_buf);
        dst->raw_delta = val;
        dst->valid = (val != INT64_MIN && val >= 0);
        written++;
    }

    CFRelease(delta);
    *out_count = written;
    *out_dt_ns = dt_ns;
    return 0;
}

void od_ioreport_destroy(od_ioreport_ctx_t *ctx) {
    if (!ctx) return;
    if (ctx->prev_sample) CFRelease(ctx->prev_sample);
    if (ctx->subbed_channels) CFRelease(ctx->subbed_channels);
    if (ctx->subscription) CFRelease((CFTypeRef)ctx->subscription);
    if (ctx->dl_handle) dlclose(ctx->dl_handle);
    free(ctx);
}

// ---- Public Power Source Info (IOKit.ps) ----

int od_read_power_source_info(od_power_source_t *out_info) {
    if (!out_info) return -1;
    memset(out_info, 0, sizeof(*out_info));
    out_info->battery_capacity_pct = -1;

    CFTypeRef blob = IOPSCopyPowerSourcesInfo();
    if (!blob) {
        return -2;
    }

    CFStringRef providing = IOPSGetProvidingPowerSourceType(blob);
    if (providing) {
        CFStringGetCString(providing, out_info->power_source_type, sizeof(out_info->power_source_type), kCFStringEncodingUTF8);
        if (CFEqual(providing, CFSTR(kIOPSACPowerValue))) {
            out_info->ac_attached = true;
        }
    }

    CFArrayRef list = IOPSCopyPowerSourcesList(blob);
    if (list) {
        CFIndex count = CFArrayGetCount(list);
        for (CFIndex i = 0; i < count; i++) {
            CFTypeRef ps = CFArrayGetValueAtIndex(list, i);
            CFDictionaryRef desc = IOPSGetPowerSourceDescription(blob, ps);
            if (!desc) continue;
            CFStringRef typeRef = (CFStringRef)CFDictionaryGetValue(desc, CFSTR(kIOPSTypeKey));
            if (typeRef && CFEqual(typeRef, CFSTR(kIOPSInternalBatteryType))) {
                out_info->has_battery = true;
                CFNumberRef capRef = (CFNumberRef)CFDictionaryGetValue(desc, CFSTR(kIOPSCurrentCapacityKey));
                int32_t cap = -1;
                if (capRef && CFNumberGetValue(capRef, kCFNumberSInt32Type, &cap)) {
                    out_info->battery_capacity_pct = cap;
                }
                CFBooleanRef chgRef = (CFBooleanRef)CFDictionaryGetValue(desc, CFSTR(kIOPSIsChargingKey));
                if (chgRef) {
                    out_info->is_charging = CFBooleanGetValue(chgRef);
                }
                break;
            }
        }
        CFRelease(list);
    }

    CFRelease(blob);
    out_info->valid = true;
    return 0;
}

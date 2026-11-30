import ctypes
import json
import math
import sys
import time
from typing import Dict, Any, List

cf = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
ior = ctypes.CDLL("/usr/lib/libIOReport.dylib")

kCFStringEncodingUTF8 = 0x08000100
INT64_MIN = -(1 << 63)

cf.CFStringCreateWithCString.restype = ctypes.c_void_p
cf.CFStringCreateWithCString.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint32]
cf.CFStringGetCString.restype = ctypes.c_bool
cf.CFStringGetCString.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_long, ctypes.c_uint32]
cf.CFDictionaryGetValue.restype = ctypes.c_void_p
cf.CFDictionaryGetValue.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
cf.CFArrayGetCount.restype = ctypes.c_long
cf.CFArrayGetCount.argtypes = [ctypes.c_void_p]
cf.CFArrayGetValueAtIndex.restype = ctypes.c_void_p
cf.CFArrayGetValueAtIndex.argtypes = [ctypes.c_void_p, ctypes.c_long]
cf.CFRelease.argtypes = [ctypes.c_void_p]

ior.IOReportCopyChannelsInGroup.restype = ctypes.c_void_p
ior.IOReportCopyChannelsInGroup.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_uint64, ctypes.c_uint64, ctypes.c_uint64]
ior.IOReportCreateSubscription.restype = ctypes.c_void_p
ior.IOReportCreateSubscription.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p), ctypes.c_uint64, ctypes.c_void_p]
ior.IOReportCreateSamples.restype = ctypes.c_void_p
ior.IOReportCreateSamples.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
ior.IOReportCreateSamplesDelta.restype = ctypes.c_void_p
ior.IOReportCreateSamplesDelta.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
ior.IOReportChannelGetChannelName.restype = ctypes.c_void_p
ior.IOReportChannelGetChannelName.argtypes = [ctypes.c_void_p]
ior.IOReportChannelGetUnitLabel.restype = ctypes.c_void_p
ior.IOReportChannelGetUnitLabel.argtypes = [ctypes.c_void_p]
ior.IOReportSimpleGetIntegerValue.restype = ctypes.c_int64
ior.IOReportSimpleGetIntegerValue.argtypes = [ctypes.c_void_p, ctypes.c_int32]
ior.IOReportStateGetCount.restype = ctypes.c_int32
ior.IOReportStateGetCount.argtypes = [ctypes.c_void_p]


def cfstr(s: str) -> int:
    return cf.CFStringCreateWithCString(None, s.encode("utf-8"), kCFStringEncodingUTF8)


def pystr(cf_s: int) -> str:
    if not cf_s:
        return ""
    buf = ctypes.create_string_buffer(512)
    if cf.CFStringGetCString(cf_s, buf, 512, kCFStringEncodingUTF8):
        return buf.value.decode("utf-8", errors="replace")
    return ""


UNIT_DIVISORS = {
    "J": 1.0,
    "mJ": 1e3,
    "uJ": 1e6,
    "nJ": 1e9,
}


def sample_energy_intervals(intervals: int = 5, interval_s: float = 1.0) -> Dict[str, Any]:
    g = cfstr("Energy Model")
    kChannels = cfstr("IOReportChannels")
    ch = ior.IOReportCopyChannelsInGroup(g, None, 0, 0, 0)
    if not ch:
        raise RuntimeError("IOReportCopyChannelsInGroup('Energy Model') returned NULL")
    subbed = ctypes.c_void_p()
    sub = ior.IOReportCreateSubscription(None, ch, ctypes.byref(subbed), 0, None)
    cf.CFRelease(ch)
    cf.CFRelease(g)
    if not sub or not subbed.value:
        raise RuntimeError("IOReportCreateSubscription failed")

    results: List[Dict[str, Any]] = []
    s_prev = ior.IOReportCreateSamples(sub, subbed, None)
    t_prev = time.monotonic()
    t_start_wall = time.time()

    for idx in range(intervals):
        time.sleep(interval_s)
        s_curr = ior.IOReportCreateSamples(sub, subbed, None)
        t_curr = time.monotonic()
        dt = t_curr - t_prev
        if dt <= 0:
            cf.CFRelease(s_curr)
            continue

        delta = ior.IOReportCreateSamplesDelta(s_prev, s_curr, None)
        cf.CFRelease(s_prev)
        s_prev = s_curr
        t_prev = t_curr

        if not delta:
            continue

        arr = cf.CFDictionaryGetValue(delta, kChannels)
        n = cf.CFArrayGetCount(arr) if arr else 0
        domains: Dict[str, Any] = {}
        rejected: List[str] = []

        for i in range(n):
            item = cf.CFArrayGetValueAtIndex(arr, i)
            if ior.IOReportStateGetCount(item) > 0:
                continue  # Not a simple energy counter
            cname = pystr(ior.IOReportChannelGetChannelName(item))
            unit = pystr(ior.IOReportChannelGetUnitLabel(item)).strip()
            if cname not in ("CPU Energy", "ECPU", "PCPU", "GPU", "GPU Energy", "DRAM", "ANE", "DISP"):
                continue
            if unit not in UNIT_DIVISORS:
                rejected.append(f"{cname}:unsupported_unit={unit}")
                continue
            raw_val = ior.IOReportSimpleGetIntegerValue(item, 0)
            if raw_val == INT64_MIN or raw_val < 0:
                rejected.append(f"{cname}:invalid_val={raw_val}")
                continue
            watts = float(raw_val) / (UNIT_DIVISORS[unit] * dt)
            if not math.isfinite(watts):
                rejected.append(f"{cname}:non_finite")
                continue
            domains[cname] = {"raw": raw_val, "unit": unit, "watts": round(watts, 6)}

        cf.CFRelease(delta)
        results.append({
            "interval_index": idx,
            "dt_s": round(dt, 6),
            "domains": domains,
            "rejected": rejected,
        })

    cf.CFRelease(s_prev)
    cf.CFRelease(subbed)
    cf.CFRelease(kChannels)
    return {
        "probe_version": "ioreport_v2.py",
        "start_epoch": t_start_wall,
        "end_epoch": time.time(),
        "intervals": results,
    }


if __name__ == "__main__":
    n_iv = int(sys.argv[1]) if len(sys.argv) > 1 else 5
    out = sample_energy_intervals(intervals=n_iv, interval_s=1.0)
    print(json.dumps(out, indent=2))

import ctypes, time

cf = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
ior = ctypes.CDLL("/usr/lib/libIOReport.dylib")

kCFStringEncodingUTF8 = 0x08000100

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
ior.IOReportChannelGetGroup.restype = ctypes.c_void_p
ior.IOReportChannelGetGroup.argtypes = [ctypes.c_void_p]
ior.IOReportChannelGetSubGroup.restype = ctypes.c_void_p
ior.IOReportChannelGetSubGroup.argtypes = [ctypes.c_void_p]
ior.IOReportChannelGetUnitLabel.restype = ctypes.c_void_p
ior.IOReportChannelGetUnitLabel.argtypes = [ctypes.c_void_p]
ior.IOReportSimpleGetIntegerValue.restype = ctypes.c_int64
ior.IOReportSimpleGetIntegerValue.argtypes = [ctypes.c_void_p, ctypes.c_int32]
ior.IOReportStateGetCount.restype = ctypes.c_int32
ior.IOReportStateGetCount.argtypes = [ctypes.c_void_p]
ior.IOReportStateGetNameForIndex.restype = ctypes.c_void_p
ior.IOReportStateGetNameForIndex.argtypes = [ctypes.c_void_p, ctypes.c_int32]
ior.IOReportStateGetResidency.restype = ctypes.c_int64
ior.IOReportStateGetResidency.argtypes = [ctypes.c_void_p, ctypes.c_int32]

def cfstr(s):
    return cf.CFStringCreateWithCString(None, s.encode("utf-8"), kCFStringEncodingUTF8)

def pystr(cf_s):
    if not cf_s:
        return ""
    buf = ctypes.create_string_buffer(512)
    if cf.CFStringGetCString(cf_s, buf, 512, kCFStringEncodingUTF8):
        return buf.value.decode("utf-8", errors="replace")
    return ""

kChannels = cfstr("IOReportChannels")

for grp_name in ["Energy Model", "CPU Stats", "GPU Stats"]:
    g = cfstr(grp_name)
    ch = ior.IOReportCopyChannelsInGroup(g, None, 0, 0, 0)
    subbed = ctypes.c_void_p()
    sub = ior.IOReportCreateSubscription(None, ch, ctypes.byref(subbed), 0, None)
    s1 = ior.IOReportCreateSamples(sub, subbed, None)
    t0 = time.monotonic()
    time.sleep(1.0)
    s2 = ior.IOReportCreateSamples(sub, subbed, None)
    dt = time.monotonic() - t0
    delta = ior.IOReportCreateSamplesDelta(s1, s2, None)
    arr = cf.CFDictionaryGetValue(delta, kChannels)
    n = cf.CFArrayGetCount(arr) if arr else 0
    print(f"=== GROUP: {grp_name} (dt={dt:.4f}s, channels={n}) ===")
    for i in range(n):
        item = cf.CFArrayGetValueAtIndex(arr, i)
        cname = pystr(ior.IOReportChannelGetChannelName(item))
        subg = pystr(ior.IOReportChannelGetSubGroup(item))
        unit = pystr(ior.IOReportChannelGetUnitLabel(item))
        scount = ior.IOReportStateGetCount(item)
        if scount > 0:
            states = []
            for si in range(min(scount, 12)):
                sname = pystr(ior.IOReportStateGetNameForIndex(item, si))
                sres = ior.IOReportStateGetResidency(item, si)
                states.append(f"{sname}={sres}")
            if scount > 12:
                states.append(f"...(+{scount-12})")
            print(f"  [{subg}] {cname} | unit='{unit}' | states({scount}): {', '.join(states)}")
        else:
            val = ior.IOReportSimpleGetIntegerValue(item, 0)
            print(f"  [{subg}] {cname} | unit='{unit}' | simple_val={val}")

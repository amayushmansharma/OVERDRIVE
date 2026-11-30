import ctypes, subprocess

iokit = ctypes.CDLL("/System/Library/Frameworks/IOKit.framework/IOKit")
cf = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
kCFStringEncodingUTF8 = 0x08000100

cf.CFStringCreateWithCString.restype = ctypes.c_void_p
cf.CFStringCreateWithCString.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint32]
cf.CFStringGetCString.restype = ctypes.c_bool
cf.CFStringGetCString.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_long, ctypes.c_uint32]
cf.CFNumberCreate.restype = ctypes.c_void_p
cf.CFNumberCreate.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
cf.CFDictionaryCreateMutable.restype = ctypes.c_void_p
cf.CFDictionaryCreateMutable.argtypes = [ctypes.c_void_p, ctypes.c_long, ctypes.c_void_p, ctypes.c_void_p]
cf.CFDictionarySetValue.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
cf.CFArrayGetCount.restype = ctypes.c_long
cf.CFArrayGetCount.argtypes = [ctypes.c_void_p]
cf.CFArrayGetValueAtIndex.restype = ctypes.c_void_p
cf.CFArrayGetValueAtIndex.argtypes = [ctypes.c_void_p, ctypes.c_long]

iokit.IOHIDEventSystemClientCreate.restype = ctypes.c_void_p
iokit.IOHIDEventSystemClientCreate.argtypes = [ctypes.c_void_p]
iokit.IOHIDEventSystemClientSetMatching.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
iokit.IOHIDEventSystemClientCopyServices.restype = ctypes.c_void_p
iokit.IOHIDEventSystemClientCopyServices.argtypes = [ctypes.c_void_p]
iokit.IOHIDServiceClientCopyProperty.restype = ctypes.c_void_p
iokit.IOHIDServiceClientCopyProperty.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
iokit.IOHIDServiceClientCopyEvent.restype = ctypes.c_void_p
iokit.IOHIDServiceClientCopyEvent.argtypes = [ctypes.c_void_p, ctypes.c_int64, ctypes.c_int32, ctypes.c_int64]
iokit.IOHIDEventGetFloatValue.restype = ctypes.c_double
iokit.IOHIDEventGetFloatValue.argtypes = [ctypes.c_void_p, ctypes.c_uint32]

def cfstr(s):
    return cf.CFStringCreateWithCString(None, s.encode("utf-8"), kCFStringEncodingUTF8)

def pystr(cf_s):
    if not cf_s: return ""
    buf = ctypes.create_string_buffer(256)
    if cf.CFStringGetCString(cf_s, buf, 256, kCFStringEncodingUTF8):
        return buf.value.decode("utf-8", errors="replace")
    return ""

# kIOHIDEventTypeTemperature = 15, field = 15 << 16 = 0xf0000
client = iokit.IOHIDEventSystemClientCreate(None)
matching = cf.CFDictionaryCreateMutable(None, 2, None, None)
page = ctypes.c_int(0xff00)
usage = ctypes.c_int(5)
cf.CFDictionarySetValue(matching, cfstr("PrimaryUsagePage"), cf.CFNumberCreate(None, 3, ctypes.byref(page)))
cf.CFDictionarySetValue(matching, cfstr("PrimaryUsage"), cf.CFNumberCreate(None, 3, ctypes.byref(usage)))
iokit.IOHIDEventSystemClientSetMatching(client, matching)

svcs = iokit.IOHIDEventSystemClientCopyServices(client)
count = cf.CFArrayGetCount(svcs) if svcs else 0
print(f"IOHID_TEMP_SERVICES_COUNT={count}")
kProduct = cfstr("Product")
for i in range(count):
    svc = cf.CFArrayGetValueAtIndex(svcs, i)
    name = pystr(iokit.IOHIDServiceClientCopyProperty(svc, kProduct))
    ev = iokit.IOHIDServiceClientCopyEvent(svc, 15, 0, 0)
    if ev:
        val = iokit.IOHIDEventGetFloatValue(ev, 15 << 16)
        print(f"  SENSOR[{i:02d}] name='{name}' temp_C={val:.2f}")
    else:
        print(f"  SENSOR[{i:02d}] name='{name}' event=NULL")

print("\n=== IORegistry Fan Check ===")
res = subprocess.run(["ioreg", "-r", "-c", "AppleSMC", "-l"], capture_output=True, text=True)
fan_lines = [l for l in res.stdout.splitlines() if "fan" in l.lower() or "f0ac" in l.lower() or "fnum" in l.lower()]
print(f"AppleSMC fan-related lines: {len(fan_lines)}")
for l in fan_lines[:20]:
    print(" ", l.strip())

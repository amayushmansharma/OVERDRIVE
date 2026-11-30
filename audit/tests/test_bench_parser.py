import json, os, sys, tempfile, unittest
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "../probes")))
from cyberpunk_bench_parser import parse_frames_csv, parse_summary_json, BenchmarkParseError

class TestBenchmarkParserSynthetic(unittest.TestCase):
    def write_tmp(self, content: str, suffix=".csv") -> str:
        fd, path = tempfile.mkstemp(suffix=suffix)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(content)
        self.addCleanup(lambda: os.path.exists(path) and os.remove(path))
        return path

    def test_constant_frame_times(self):
        rows = ["Frame index, Frame time (ms)"] + [f"{i}, 20.0" for i in range(100)]
        res = parse_frames_csv(self.write_tmp("\n".join(rows)))
        self.assertEqual(res["frame_count"], 100)
        self.assertAlmostEqual(res["avg_fps"], 50.0, places=6)
        self.assertAlmostEqual(res["median_frame_time_ms"], 20.0, places=6)
        self.assertAlmostEqual(res["stddev_ms"], 0.0, places=6)
        self.assertAlmostEqual(res["one_pct_low_fps_reciprocal_p99"], 50.0, places=6)

    def test_variable_frame_times_and_percentiles(self):
        # 99 frames at 10ms (100 FPS), 1 frame at 100ms (10 FPS)
        rows = ["Frame index, Frame time (ms)"] + [f"{i}, 10.0" for i in range(99)] + ["99, 100.0"]
        res = parse_frames_csv(self.write_tmp("\n".join(rows)))
        self.assertEqual(res["frame_count"], 100)
        # Total time = 990 + 100 = 1090ms = 1.09s -> Avg FPS = 100 / 1.09 = 91.743119
        self.assertAlmostEqual(res["avg_fps"], 100.0 / 1.09, places=4)
        self.assertEqual(res["stutter_count"], 1)

    def test_empty_file(self):
        with self.assertRaises(BenchmarkParseError):
            parse_frames_csv(self.write_tmp(""))

    def test_missing_columns(self):
        with self.assertRaises(BenchmarkParseError):
            parse_frames_csv(self.write_tmp("idx,ms\n0,16.6\n"))

    def test_invalid_numbers(self):
        rows = ["Frame index, Frame time (ms)"] + [f"{i}, 16.6" for i in range(10)] + ["10, abc"]
        with self.assertRaises(BenchmarkParseError):
            parse_frames_csv(self.write_tmp("\n".join(rows)))

    def test_negative_zero_nan_inf(self):
        for bad in ["-5.0", "0.0", "nan", "inf", "-inf"]:
            rows = ["Frame index, Frame time (ms)"] + [f"{i}, 16.6" for i in range(10)] + [f"10, {bad}"]
            with self.assertRaises(BenchmarkParseError, msg=f"Failed to reject {bad}"):
                parse_frames_csv(self.write_tmp("\n".join(rows)))

    def test_truncated_file(self):
        rows = ["Frame index, Frame time (ms)", "0, 16.6", "1"]
        with self.assertRaises(BenchmarkParseError):
            parse_frames_csv(self.write_tmp("\n".join(rows)))

    def test_duplicate_or_out_of_order_index(self):
        for bad_idx in ["9", "5"]:
            rows = ["Frame index, Frame time (ms)"] + [f"{i}, 16.6" for i in range(10)] + [f"{bad_idx}, 16.6"]
            with self.assertRaises(BenchmarkParseError):
                parse_frames_csv(self.write_tmp("\n".join(rows)))

    def test_insufficient_samples(self):
        rows = ["Frame index, Frame time (ms)"] + [f"{i}, 16.6" for i in range(5)]
        with self.assertRaises(BenchmarkParseError):
            parse_frames_csv(self.write_tmp("\n".join(rows)))

    def test_summary_json_errors(self):
        with self.assertRaises(BenchmarkParseError):
            parse_summary_json(self.write_tmp('{"RootType":"unknown","Data":{}}', ".json"))
        with self.assertRaises(BenchmarkParseError):
            parse_summary_json(self.write_tmp('{"RootType":"worldBenchmarkSummary","Data":{"averageFps":50}}', ".json"))
        # Unexpected extra fields should still succeed if required fields are valid
        p = self.write_tmp('{"RootType":"worldBenchmarkSummary","Data":{"averageFps":50,"minFps":30,"maxFps":70,"time":10,"frameNumber":500,"extraField":123}}', ".json")
        self.assertEqual(parse_summary_json(p)["frameNumber"], 500)

if __name__ == "__main__":
    unittest.main(verbosity=2)

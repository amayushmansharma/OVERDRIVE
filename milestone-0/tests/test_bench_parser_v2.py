import json, os, sys, tempfile, unittest
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "../probes")))
from cyberpunk_bench_parser_v2 import (
    parse_frames_csv_v2,
    parse_summary_json_v2,
    analyze_benchmark_dir_v2,
    BenchmarkParseError,
)


class TestBenchmarkParserV2Synthetic(unittest.TestCase):
    def make_dir(self) -> str:
        d = tempfile.mkdtemp(prefix="overdrive_test_")
        self.addCleanup(lambda: [os.remove(os.path.join(d, f)) for f in os.listdir(d)] and os.rmdir(d) if os.path.exists(d) else None)
        return d

    def write_file(self, content: bytes | str, suffix=".csv") -> str:
        fd, path = tempfile.mkstemp(suffix=suffix)
        mode = "wb" if isinstance(content, bytes) else "w"
        with os.fdopen(fd, mode, **({} if isinstance(content, bytes) else {"encoding": "utf-8"})) as f:
            f.write(content)
        self.addCleanup(lambda: os.path.exists(path) and os.remove(path))
        return path

    def valid_summary(self, n=100, avg=50.0, t=2.0, mn=40.0, mx=60.0) -> str:
        return json.dumps({
            "RootType": "worldBenchmarkSummary",
            "Data": {"averageFps": avg, "minFps": mn, "maxFps": mx, "time": t, "frameNumber": n},
        })

    def test_valid_constant_and_stats(self):
        rows = ["Frame index, Frame time (ms)"] + [f"{i}, 20.0" for i in range(100)]
        res = parse_frames_csv_v2(self.write_file("\n".join(rows)), check_stability=False)
        self.assertEqual(res["frame_count"], 100)
        self.assertAlmostEqual(res["total_duration_s"], 2.0, places=6)
        self.assertAlmostEqual(res["avg_fps"], 50.0, places=6)
        self.assertAlmostEqual(res["variance_ms2"], 0.0, places=6)
        self.assertTrue(res["sufficient_for_1pct_low"])
        self.assertFalse(res["sufficient_for_01pct_low"])

    def test_valid_variable_and_slowest_means(self):
        rows = ["Frame index, Frame time (ms)"] + [f"{i}, 10.0" for i in range(99)] + ["99, 100.0"]
        res = parse_frames_csv_v2(self.write_file("\n".join(rows)), check_stability=False)
        self.assertAlmostEqual(res["avg_fps"], 100.0 / 1.09, places=4)
        self.assertAlmostEqual(res["one_pct_low_fps_slowest_1pct_mean"], 10.0, places=4)
        self.assertEqual(res["stutter_count_2x_median"], 1)

    def test_frame_index_continuity_failures(self):
        # Missing index 2
        rows = ["Frame index, Frame time (ms)"] + [f"{i if i < 2 else i+1}, 16.6" for i in range(12)]
        with self.assertRaises(BenchmarkParseError):
            parse_frames_csv_v2(self.write_file("\n".join(rows)), check_stability=False)
        # Wrong starting index (1 instead of 0)
        rows = ["Frame index, Frame time (ms)"] + [f"{i+1}, 16.6" for i in range(12)]
        with self.assertRaises(BenchmarkParseError):
            parse_frames_csv_v2(self.write_file("\n".join(rows)), check_stability=False)
        # Negative, duplicate, decreasing, non-int, huge
        for bad in ["-1", "0", "True", "10000001"]:
            rows = ["Frame index, Frame time (ms)"] + [f"{i}, 16.6" for i in range(10)] + [f"{bad}, 16.6"]
            with self.assertRaises(BenchmarkParseError):
                parse_frames_csv_v2(self.write_file("\n".join(rows)), check_stability=False)

    def test_csv_structure_and_encoding_failures(self):
        # Empty, missing header, missing col, duplicate header, duplicate normalized header, extra field, missing field, bad quote, bad utf8
        for content in [
            "",
            "Frame index, Frame time (ms)\n",
            "idx,ms\n0,16.6\n",
            "Frame index,Frame index,Frame time (ms)\n0,0,16.6\n",
            "Frame index, Frame index ,Frame time (ms)\n0,0,16.6\n",
            "Frame index, Frame time (ms)\n0,16.6,EXTRA\n",
            "Frame index, Frame time (ms)\n0\n",
            'Frame index, Frame time (ms)\n0,"16.6\n',
            b"\xff\xfe\x00\x00",
        ]:
            with self.assertRaises(BenchmarkParseError):
                parse_frames_csv_v2(self.write_file(content), check_stability=False)

    def test_invalid_frame_times(self):
        for bad in ["0", "-5.0", "nan", "inf", "-inf", "", "abc", "True", "1e309"]:
            rows = ["Frame index, Frame time (ms)"] + [f"{i}, 16.6" for i in range(10)] + [f"10, {bad}"]
            with self.assertRaises(BenchmarkParseError):
                parse_frames_csv_v2(self.write_file("\n".join(rows)), check_stability=False)

    def test_invalid_json_summaries(self):
        bad_jsons = [
            "[]",
            '{"RootType":"bad","Data":{}}',
            '{"RootType":"worldBenchmarkSummary","Data":[]}',
            '{"RootType":"worldBenchmarkSummary","Data":{"averageFps":50}}',
            '{"RootType":"worldBenchmarkSummary","Data":{"averageFps":true,"minFps":40,"maxFps":60,"time":2,"frameNumber":100}}',
            '{"RootType":"worldBenchmarkSummary","Data":{"averageFps":50,"minFps":40,"maxFps":60,"time":2,"frameNumber":true}}',
            '{"RootType":"worldBenchmarkSummary","Data":{"averageFps":50,"minFps":40,"maxFps":60,"time":2,"frameNumber":100.5}}',
            '{"RootType":"worldBenchmarkSummary","Data":{"averageFps":50,"minFps":40,"maxFps":60,"time":-2,"frameNumber":100}}',
            '{"RootType":"worldBenchmarkSummary","Data":{"averageFps":50,"minFps":40,"maxFps":60,"time":0,"frameNumber":100}}',
            '{"RootType":"worldBenchmarkSummary","Data":{"averageFps":NaN,"minFps":40,"maxFps":60,"time":2,"frameNumber":100}}',
            '{"RootType":"worldBenchmarkSummary","Data":{"averageFps":Infinity,"minFps":40,"maxFps":60,"time":2,"frameNumber":100}}',
            '{"RootType":"worldBenchmarkSummary","Data":{"averageFps":50,"averageFps":51,"minFps":40,"maxFps":60,"time":2,"frameNumber":100}}',
            '{"RootType":"worldBenchmarkSummary","Data":{"averageFps":70,"minFps":40,"maxFps":60,"time":2,"frameNumber":100}}',
        ]
        for s in bad_jsons:
            with self.assertRaises(BenchmarkParseError):
                parse_summary_json_v2(self.write_file(s, ".json"), check_stability=False)

    def test_completeness_and_cross_validation(self):
        d = self.make_dir()
        rows = ["Frame index, Frame time (ms)"] + [f"{i}, 20.0" for i in range(100)]
        with open(os.path.join(d, "frames.csv"), "w") as f:
            f.write("\n".join(rows))
        # Standalone without summary
        res = analyze_benchmark_dir_v2(d, check_stability=False)
        self.assertEqual(res["completeness_status"], "STANDALONE_UNVERIFIED")
        # Complete matching
        with open(os.path.join(d, "summary.json"), "w") as f:
            f.write(self.valid_summary(n=100, avg=50.0, t=2.0))
        res = analyze_benchmark_dir_v2(d, check_stability=False)
        self.assertEqual(res["completeness_status"], "COMPLETE_VERIFIED")
        # Frame count mismatch
        with open(os.path.join(d, "summary.json"), "w") as f:
            f.write(self.valid_summary(n=101, avg=50.0, t=2.0))
        with self.assertRaises(BenchmarkParseError):
            analyze_benchmark_dir_v2(d, check_stability=False)
        # Duration mismatch
        with open(os.path.join(d, "summary.json"), "w") as f:
            f.write(self.valid_summary(n=100, avg=50.0, t=5.0))
        with self.assertRaises(BenchmarkParseError):
            analyze_benchmark_dir_v2(d, check_stability=False)

    def test_missing_file(self):
        with self.assertRaises(BenchmarkParseError):
            parse_frames_csv_v2("/nonexistent/path/frames.csv", check_stability=False)


if __name__ == "__main__":
    unittest.main(verbosity=2)

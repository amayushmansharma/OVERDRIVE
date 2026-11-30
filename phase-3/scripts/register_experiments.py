#!/usr/bin/env python3
"""
Register OVERDRIVE Phase 3 experiment manifests (E3-01 through E3-06)
and generate phase-3/EXPERIMENT_REGISTRY.json.
Does not execute any experiment, sudo command, or game launch.
"""

import json
import os
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PHASE3_DIR = os.path.dirname(SCRIPT_DIR)
HARNESS_DIR = os.path.join(PHASE3_DIR, "harness")
sys.path.insert(0, HARNESS_DIR)

import overdrive_experiment as ox


def build_manifests() -> list[ox.ExperimentManifest]:
    exp_root = os.path.join(PHASE3_DIR, "experiments")
    common_controls = {
        "host_model": "Mac17,2",
        "chip": "Apple M5 (10 CPU cores, 10 GPU cores, 16 GB Unified Memory)",
        "os_build": "25G332",
        "ac_power_required": True,
        "low_power_mode": False,
        "thermal_gate_start_state": 0,
        "display_target": "Built-in Liquid Retina XDR Display",
        "config_integrity_check": "Pre and post canonical_settings_sha256 must match exactly",
    }

    return [
        ox.ExperimentManifest(
            experiment_id="E3-01",
            title="Active-Load Power Cross-Validation (IOReport vs Reference powermetrics)",
            category="instrumentation_calibration",
            hypothesis="Filtered IOReport (CPU Energy + GPU Energy) agrees with sudo powermetrics cpu_power/gpu_power within <= 5% median / <= 10% worst-case during active 3D Cyberpunk 2077 rendering.",
            null_hypothesis="Filtered IOReport deviates systematically (>10%) or omits dominant active-load SoC/ANE/DRAM power components relative to powermetrics.",
            status="AWAITING_APPROVAL",
            requires_sudo=True,
            requires_user_approval=True,
            approval_scope="Single bounded sudo powermetrics (-i 1000 -n 90 -f plist --samplers cpu_power,gpu_power,thermal) alongside release overdrive telemetry (--experimental-power) during 1 measured Cyberpunk 2077 benchmark run.",
            target_game_id="cyberpunk2077",
            fixed_controls={**common_controls, "sampling_interval_ms": 1000, "ioreport_subscription": "filtered_2ch(CPU Energy(mJ),GPU Energy(nJ))"},
            independent_variable={"name": "telemetry_power_source", "levels": ["sudo powermetrics (reference)", "overdrive IOReport --experimental-power (candidate)"]},
            dependent_variables=[
                "powermetrics.cpu_power_w", "powermetrics.gpu_power_w", "powermetrics.ane_power_w", "powermetrics.combined_power_w",
                "ioreport.cpu_energy_w", "ioreport.gpu_energy_w", "abs_error_w", "rel_error_pct",
                "thermal_pressure", "thermal.state", "bench.avg_fps", "bench.total_duration_s"
            ],
            planned_conditions=[{"label": "active_3d_cross_validation", "duration_s": 90}],
            replicates_per_condition=1,
            cooldown_seconds=120,
            thermal_gate_max_state=0,
            ac_power_required=True,
            artifacts_root=os.path.join(exp_root, "E3-01"),
            notes=["BLOCKS all energy-per-frame claims across E3-02..E3-06 until active-load calibration error is measured and bounded."],
        ),
        ox.ExperimentManifest(
            experiment_id="E3-02",
            title="Telemetry Observer Effect Quantification Under Active 3D Gaming Load",
            category="category_a_equivalent_visual_quality",
            hypothesis="1 Hz OVERDRIVE telemetry (with and without filtered --experimental-power) introduces < 1.0% avg FPS penalty and < 2.0% p99 frame-time penalty on 10-core M5.",
            null_hypothesis="Active OVERDRIVE polling causes statistically detectable (>1% FPS or >2% p99) perturbation during Cyberpunk 2077 rendering.",
            status="REGISTERED",
            requires_sudo=False,
            requires_user_approval=True,
            approval_scope="Blocked interleaved Cyberpunk 2077 benchmark runs (Control vs Default Telemetry vs Experimental-Power Telemetry).",
            target_game_id="cyberpunk2077",
            fixed_controls={**common_controls, "graphics_settings": "Locked identical pre/post UserSettings.json hash"},
            independent_variable={"name": "telemetry_mode", "levels": ["control_no_overdrive", "overdrive_default_1hz", "overdrive_filtered_power_1hz"]},
            dependent_variables=["avg_fps", "median_frame_time_ms", "p95_frame_time_ms", "p99_frame_time_ms", "one_pct_low_fps", "frames_above_2x_median_count", "self.cpu.utilization_one_core", "self.memory.phys_footprint"],
            planned_conditions=[
                {"label": "control_no_overdrive"},
                {"label": "overdrive_default_1hz"},
                {"label": "overdrive_filtered_power_1hz"},
            ],
            replicates_per_condition=4,
            cooldown_seconds=120,
            thermal_gate_max_state=0,
            ac_power_required=True,
            artifacts_root=os.path.join(exp_root, "E3-02"),
            notes=["Uses interleaved ABC / CBA trial ordering to cancel slow thermal drift."],
        ),
        ox.ExperimentManifest(
            experiment_id="E3-03",
            title="Background Contention & Memory Pressure Impact Study (Non-Destructive)",
            category="category_a_equivalent_visual_quality",
            hypothesis="Elevated unified memory pressure / active background workloads degrade Cyberpunk 2077 1% low FPS and >2x median frame-time spikes more severely than mean FPS on 16 GB M5.",
            null_hypothesis="Non-destructive background workload differences produce no measurable shift in Cyberpunk 2077 tail frame times or swap/compressor activity.",
            status="REGISTERED",
            requires_sudo=False,
            requires_user_approval=True,
            approval_scope="Compare clean baseline user session vs controlled browser/workload contention; no daemon killing or kernel tweaking.",
            target_game_id="cyberpunk2077",
            fixed_controls={**common_controls, "graphics_settings": "Locked identical pre/post UserSettings.json hash"},
            independent_variable={"name": "system_background_state", "levels": ["clean_quiet_session", "controlled_memory_cpu_contention"]},
            dependent_variables=["avg_fps", "one_pct_low_fps", "p99_frame_time_ms", "frames_above_2x_median_count", "memory.vm.compressed", "memory.swap.used", "memory.pressure.level"],
            planned_conditions=[
                {"label": "clean_quiet_session"},
                {"label": "controlled_memory_cpu_contention"},
            ],
            replicates_per_condition=4,
            cooldown_seconds=120,
            thermal_gate_max_state=0,
            ac_power_required=True,
            artifacts_root=os.path.join(exp_root, "E3-03"),
            notes=["Evaluates genuine unified memory contention effects vs placebo 'memory cleaner' claims."],
        ),
        ox.ExperimentManifest(
            experiment_id="E3-04",
            title="Configuration Sensitivity Matrix & Quality/Performance Pareto Frontier",
            category="category_c_quality_performance_tradeoff",
            hypothesis="Single-factor changes to upscaler (MetalFX vs FSR2 vs FSR3), Frame Generation, resolution, CrowdDensity, and shadow/volumetric quality produce distinct non-dominated Pareto tradeoffs.",
            null_hypothesis="Default presets dominate or are indistinguishable from targeted single-factor configuration adjustments.",
            status="REGISTERED",
            requires_sudo=False,
            requires_user_approval=True,
            approval_scope="Single-factor controlled Cyberpunk 2077 configuration sweep verified via ConfigurationSnapshot pre/post diffs.",
            target_game_id="cyberpunk2077",
            fixed_controls={**common_controls, "single_factor_isolation": "Only the designated setting group/option may change per arm"},
            independent_variable={"name": "graphics_configuration_arm", "levels": ["baseline_current", "metalfx_vs_fsr2", "fsr3_framegen_off_vs_on", "crowd_density_low_vs_medium", "resolution_step"]},
            dependent_variables=["avg_fps", "median_frame_time_ms", "p99_frame_time_ms", "one_pct_low_fps", "power_if_calibrated_w", "energy_per_frame_if_calibrated_j"],
            planned_conditions=[
                {"label": "arm_baseline_fsr2_fg_on"},
                {"label": "arm_fsr2_fg_off"},
                {"label": "arm_metalfx_auto"},
                {"label": "arm_crowd_low"},
                {"label": "arm_res_step_down"},
            ],
            replicates_per_condition=3,
            cooldown_seconds=120,
            thermal_gate_max_state=0,
            ac_power_required=True,
            artifacts_root=os.path.join(exp_root, "E3-04"),
            notes=["Must clearly separate real rendered frame latency from FSR3 Frame Generation interpolated FPS if game bench reports post-FG vs native."],
        ),
        ox.ExperimentManifest(
            experiment_id="E3-05",
            title="Thermal Soak & Back-to-Back Sustained Stability Characterization",
            category="quality_or_thermal_time_series",
            hypothesis="Continuous back-to-back Cyberpunk 2077 runs trigger thermal state elevation and increase tail latency (p99, >2x median spikes) once SoC heatsink saturates.",
            null_hypothesis="Apple M5 sustains identical frame-time distributions across continuous thermal soak without measurable throttling.",
            status="REGISTERED",
            requires_sudo=False,
            requires_user_approval=True,
            approval_scope="Continuous back-to-back benchmark soak (up to 15-20 min) with live telemetry + thermal monitoring and post-soak cooldown recovery curve.",
            target_game_id="cyberpunk2077",
            fixed_controls={**common_controls, "graphics_settings": "Locked identical across entire soak"},
            independent_variable={"name": "cumulative_load_time_min", "levels": ["cold_t0", "soak_t5", "soak_t10", "soak_t15"]},
            dependent_variables=["avg_fps", "p99_frame_time_ms", "one_pct_low_fps", "thermal.state", "cpu.utilization.system", "power_if_calibrated_w"],
            planned_conditions=[{"label": "continuous_soak_series"}],
            replicates_per_condition=1,
            cooldown_seconds=300,
            thermal_gate_max_state=0,
            ac_power_required=True,
            artifacts_root=os.path.join(exp_root, "E3-05"),
            notes=["Determines empirically required cooldown duration for all multi-arm comparisons."],
        ),
        ox.ExperimentManifest(
            experiment_id="E3-06",
            title="Frame-Rate Cap & VSync Consistency / Efficiency Tradeoff",
            category="category_d_frame_rate_efficiency",
            hypothesis="Capping FPS cleanly (40 FPS / 48 FPS / 60 FPS vs Uncapped) improves frame-time pacing variance (stddev / p99-p50 spread) and reduces active power draw when calibrated.",
            null_hypothesis="FPS capping offers neither pacing improvement nor power reduction compared to uncapped rendering.",
            status="REGISTERED",
            requires_sudo=False,
            requires_user_approval=True,
            approval_scope="Compare uncapped vs 60 FPS vs 48 FPS / 40 FPS cap at locked visual quality.",
            target_game_id="cyberpunk2077",
            fixed_controls={**common_controls, "graphics_settings": "Locked visual settings except MaximumFPS_OnOff / MaximumFPS_Value / VSync"},
            independent_variable={"name": "fps_cap_policy", "levels": ["uncapped_240", "cap_60", "cap_40"]},
            dependent_variables=["avg_fps", "population_stddev_ms", "p99_frame_time_ms", "frames_above_2x_median_count", "power_if_calibrated_w", "energy_per_frame_if_calibrated_j"],
            planned_conditions=[
                {"label": "uncapped_240"},
                {"label": "cap_60"},
                {"label": "cap_40"},
            ],
            replicates_per_condition=3,
            cooldown_seconds=120,
            thermal_gate_max_state=0,
            ac_power_required=True,
            artifacts_root=os.path.join(exp_root, "E3-06"),
            notes=["Requires E3-01 calibration outcome before interpreting power/efficiency ratios."],
        ),
    ]


def main() -> None:
    manifests = build_manifests()
    reg_entries = []
    for m in manifests:
        os.makedirs(m.artifacts_root, exist_ok=True)
        m_path = os.path.join(m.artifacts_root, "manifest.json")
        with open(m_path, "w", encoding="utf-8") as f:
            json.dump(m.to_dict(), f, indent=2)
        reg_entries.append({
            "experiment_id": m.experiment_id,
            "title": m.title,
            "category": m.category,
            "status": m.status,
            "requires_sudo": m.requires_sudo,
            "requires_user_approval": m.requires_user_approval,
            "manifest_path": os.path.relpath(m_path, PHASE3_DIR),
        })

    registry = {
        "phase": "phase-3",
        "overdrive_version": "0.1.0-alpha.1",
        "target_host": "Mac17,2 (Apple M5, 16 GB, macOS 26.7.2 Build 25G332)",
        "experiments": reg_entries,
    }
    reg_path = os.path.join(PHASE3_DIR, "EXPERIMENT_REGISTRY.json")
    with open(reg_path, "w", encoding="utf-8") as f:
        json.dump(registry, f, indent=2)
    print(f"Registered {len(manifests)} experiments to {reg_path}")


if __name__ == "__main__":
    main()

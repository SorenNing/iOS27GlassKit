#!/usr/bin/env python3
"""Fail closed on native assertions, incomplete scenarios or missing PNG evidence."""
import argparse
import json
from pathlib import Path
import sys

DOCK = (
    'zero_sampling_cabackdrop_mounted',
    'outer_drop_shadow_180_and_alpha_scaled',
    'material_has_no_labels_sliders_or_touch_interception',
    'dock_icon_hit_test_preserved',
    'background_alpha_intercepted_without_native_bleed',
    'transient_detach_recovers_without_vanish',
    'hidden_at_bind_never_hides_glass',
    'trait_change_preserves_filter_and_updates_mode',
    'theme_crossfade_never_hides_glass',
    'background_replacement_preserves_glass',
    'theme_guard_preserves_legitimate_hide_and_expiry',
    'theme_guard_hands_off_pending_zero_without_setter',
    'refresh_idempotent',
    'safemode_restores_native_background',
    'backdrop_change_changes_real_gpu_pixels',
)

BACKBOARD = (
    'ipc.geometry_pack_unpack_roundtrip',
    'ipc.corrupted_state_rejected',
    'backboard.gpu.dark_mode_renders',
    'backboard.gpu.padded_destination_centered_viewport',
    'backboard.gpu.pool_stress_12_frames',
    'backboard.gpu.thread_resource_cache_pixel_exact',
    'backboard.gpu.optics029_expected_byte_exact_12_scenes',
    'backboard.gpu.optics029_face_alpha_rim_health',
    'backboard.gpu.optics029_high_frequency_no_blur',
    'backboard.gpu.inner_ring_shadow_verified',
    'backboard.gpu.edge_glow_reduced40_verified',
    'backboard.gpu.top_bottom_black_line_removed_verified',
    'backboard.gpu.original_lateral_edge_restored_verified',
)


def validate(path):
    path = Path(path)
    report = json.loads(path.read_text())
    errors = []
    if report.get('schema') != 1:
        errors.append('wrong report schema')
    if report.get('status') != 'passed' or report.get('failures') != 0:
        errors.append('native suite reports failures')
    env = report.get('environment', {})
    if env.get('hardwareProof') is not False:
        errors.append('native report must not claim hardware proof')
    if env.get('kind') != 'iOS Simulator UIKit application':
        errors.append('wrong execution environment')
    checks = report.get('checks', [])
    ids = [v.get('id') for v in checks]
    present = set(ids)
    if len(present) != len(ids):
        errors.append('duplicate assertion ids')
    errors.extend('failed assertion: ' + str(v.get('id')) for v in checks if v.get('passed') is not True)
    required = {
        'environment.simulator_only',
        'preferences.isolated_test_path',
        'theseus.original_global_defaults',
        'theseus.no_global_style_quality_or_accessibility_side_effects',
        'resource.metal_device_required',
        'resource.theseus.load_original_metallib',
        *BACKBOARD,
    }
    for cls in ('SBDockView', 'SBFloatingDockPlatterView'):
        style = 'theseusClear'
        required.update('dock.' + cls + '.' + style + '.' + v for v in DOCK)
        required.add('screenshot.dock.' + cls + '.' + style)
        required.add('dock.' + cls + '.disable_restores_background')
    for missing in sorted(required - present):
        errors.append('missing required assertion: ' + missing)

    def png(filename):
        target = path.parent / filename
        if Path(filename).name != filename:
            errors.append('unsafe evidence filename: ' + filename)
            return
        if not target.is_file() or target.read_bytes()[:8] != b'\x89PNG\r\n\x1a\n':
            errors.append('missing/invalid PNG: ' + filename)

    for check in checks:
        evidence = check.get('evidence', {})
        if not isinstance(evidence, dict):
            if check.get('id') == 'backboard.gpu.optics029_expected_byte_exact_12_scenes':
                errors.append('invalid 029 independent GPU evidence: ' + check['id'])
            continue
        if check.get('id') == 'backboard.gpu.optics029_expected_byte_exact_12_scenes':
            if not (evidence.get('scenes') == 12 and evidence.get('comparedScenes') == 12 and
                    type(evidence.get('comparedBytes')) is int and evidence['comparedBytes'] > 0 and
                    type(evidence.get('differentBytes')) is int and
                    0 <= evidence['differentBytes'] * 1000 <= evidence['comparedBytes'] and
                    type(evidence.get('maxChannelDelta')) is int and 0 <= evidence['maxChannelDelta'] <= 1 and
                    evidence.get('expectedRenderer') == 'NGReference029(frozen028)' and
                    evidence.get('lightingGain') == 1.6 and evidence.get('edgeGlowGain') == 0.48 and
                    evidence.get('edgeGlowGainFrom030') == 0.8 and
                    evidence.get('shadowGainFrom029') == 0.8 and evidence.get('refractionGain') == 0.75 and
                    evidence.get('darkShadowGain') == 1.44 and
                    evidence.get('originalSideBandRestored') is True and
                    evidence.get('topBottomBlackLineRemoved') is True and
                    evidence.get('backgroundBlur') is False):
                errors.append('invalid 029 independent GPU evidence: ' + check['id'])
        if check.get('id') == 'backboard.gpu.optics029_high_frequency_no_blur':
            if not (evidence.get('cases') == 2 and evidence.get('minimumRequired255') == 80 and
                    isinstance(evidence.get('minimumAdjacentContrast255'), (int, float)) and
                    evidence['minimumAdjacentContrast255'] >= 80):
                errors.append('invalid sharp high-frequency evidence')
        if check.get('id') == 'backboard.gpu.inner_ring_shadow_verified':
            if not (evidence.get('cases') == 12 and evidence.get('ringShadowMultiplier') == 1.44 and
                    evidence.get('ringShadowOpacity') == 0.0864 and
                    type(evidence.get('differentBytesFromNoShadow')) is int and evidence['differentBytesFromNoShadow'] > 0 and
                    type(evidence.get('darkerPixelsFromNoShadow')) is int and evidence['darkerPixelsFromNoShadow'] > 0 and
                    evidence.get('nativeNegative') == 'reference029-noshadow.metallib'):
                errors.append('invalid inner ring-shadow negative-control evidence')
        if check.get('id') == 'backboard.gpu.edge_glow_reduced40_verified':
            if not (evidence.get('cases') == 12 and evidence.get('edgeGlowMultiplier') == 0.48 and
                    evidence.get('edgeGlowFrom030Multiplier') == 0.8 and
                    type(evidence.get('differentBytesFromFullGlow')) is int and evidence['differentBytesFromFullGlow'] > 0 and
                    type(evidence.get('dimmerGlowPixels')) is int and evidence['dimmerGlowPixels'] > 0 and
                    evidence.get('multiLsbBrighterGlowPixels') == 0 and
                    type(evidence.get('significantBrighterGlowPixels')) is int and
                    0 <= evidence['significantBrighterGlowPixels'] <= 64 and
                    isinstance(evidence.get('maxBrighterJump255'), (int, float)) and
                    evidence['maxBrighterJump255'] <= 1.0 and
                    evidence.get('nativeNegative') == 'reference029-fullglow.metallib'):
                errors.append('invalid edge-glow reduction negative-control evidence')
        if check.get('id') == 'backboard.gpu.optics029_face_alpha_rim_health':
            ratio = evidence.get('rimGlowReductionRatio')
            ratio030 = evidence.get('rimGlowReductionFrom030Ratio')
            if not (isinstance(ratio, (int, float)) and 0.47 <= ratio <= 0.57 and
                    isinstance(ratio030, (int, float)) and 0.15 <= ratio030 <= 0.25):
                errors.append('invalid 0.1.32 rim glow reduction ratio')
        if check.get('id') == 'backboard.gpu.top_bottom_black_line_removed_verified':
            if not (evidence.get('curTopBottomDarkPixels') == 0 and
                    type(evidence.get('prev030TopBottomDarkPixels')) is int and evidence['prev030TopBottomDarkPixels'] >= 4 and
                    type(evidence.get('topBottomBrighterVs030')) is int and evidence['topBottomBrighterVs030'] >= 4 and
                    evidence.get('nativeNegative') == 'reference029-prev030.metallib'):
                errors.append('invalid top/bottom black-line removal evidence')
        if check.get('id') == 'backboard.gpu.original_lateral_edge_restored_verified':
            if not (type(evidence.get('leftMaxDrop255')) is int and 12 <= evidence['leftMaxDrop255'] <= 255 and
                    type(evidence.get('rightMaxDrop255')) is int and 12 <= evidence['rightMaxDrop255'] <= 255 and
                    type(evidence.get('differentBytesFromZeroBias')) is int and evidence['differentBytesFromZeroBias'] > 0 and
                    evidence.get('nativeNegative') == 'zero_bias_control'):
                errors.append('invalid original lateral dark-edge restoration evidence')
        if check.get('id', '').startswith('screenshot.'):
            png(evidence.get('file', ''))
        if check.get('id', '').endswith('backdrop_change_changes_real_gpu_pixels'):
            for filename in evidence.get('files', []):
                png(filename)
            before, after = evidence.get('before', {}), evidence.get('after', {})
            if not before.get('checksum') or before.get('checksum') == after.get('checksum'):
                errors.append('unchanged/missing GPU checksum: ' + check['id'])
    return {
        'status': 'failed' if errors else 'passed',
        'assertions': len(checks),
        'errors': errors,
        'hardwareProof': False,
        'report': str(path),
    }


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('report', type=Path)
    args = parser.parse_args()
    try:
        result = validate(args.report)
    except (ValueError, OSError, KeyError, TypeError) as error:
        result = {'status': 'failed', 'errors': [str(error)]}
    print(json.dumps(result, indent=2))
    sys.exit(result['status'] != 'passed')

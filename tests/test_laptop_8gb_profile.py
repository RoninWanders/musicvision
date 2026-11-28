"""Unit and hardware-detection tests for MusicVision 8 GB RTX 5070 + 32 GB RAM profile."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from musicvision.models import HumoTier, ImageModel, ProjectConfig, UpscalerType
from musicvision.utils.gpu import (
    apply_hardware_profile,
    detect_hardware_profile,
    recommend_block_swap,
)


class Laptop8GBProfileTests(unittest.TestCase):
    def test_rtx_5070_8gb_32gb_ram_selects_laptop_profile(self) -> None:
        prof = detect_hardware_profile(vram_gb=8.0, ram_gb=32.0)
        self.assertEqual(prof.name, "laptop_8gb_32gb")
        self.assertEqual(prof.recommended_humo_tier, HumoTier.GGUF_Q4)
        self.assertEqual(prof.recommended_block_swap, 34)
        self.assertEqual(prof.recommended_humo_resolution, "480p")
        self.assertEqual(prof.recommended_image_model, "z-image-turbo")
        self.assertEqual(prof.recommended_ltx_offload, "sequential")
        self.assertEqual((prof.recommended_ltx_width, prof.recommended_ltx_height), (512, 320))
        self.assertEqual(prof.recommended_ltx_frames, 65)
        self.assertEqual(prof.recommended_upscaler, "real_esrgan")

    def test_apply_hardware_profile_does_not_mutate_original_config(self) -> None:
        base = ProjectConfig(name="Test")
        prof = detect_hardware_profile(vram_gb=8.0, ram_gb=32.0)
        tuned = apply_hardware_profile(base, prof)

        self.assertEqual(base.humo.block_swap_count, 0)
        self.assertEqual(tuned.humo.block_swap_count, 34)
        self.assertEqual(tuned.humo.tier, HumoTier.GGUF_Q4)
        self.assertEqual(tuned.image_gen.model, ImageModel.ZIMAGE_TURBO)
        self.assertEqual(tuned.ltx_video.cpu_offload, "sequential")
        self.assertTrue(tuned.ltx_video.vae_tiling)
        self.assertEqual(tuned.upscaler.upscaler_override, UpscalerType.REAL_ESRGAN)

    def test_recommend_block_swap_scales_with_vram(self) -> None:
        self.assertEqual(recommend_block_swap(24.0, 64.0), 0)
        self.assertEqual(recommend_block_swap(16.0, 32.0), 14)
        self.assertEqual(recommend_block_swap(12.0, 32.0), 24)
        self.assertEqual(recommend_block_swap(8.0, 32.0), 34)
        self.assertEqual(recommend_block_swap(8.0, 16.0), 36)

    def test_live_host_gpu_detection_fits_local_laptop(self) -> None:
        prof = detect_hardware_profile()
        self.assertGreater(prof.ram_gb, 15.0)
        if prof.vram_gb > 0:
            self.assertEqual(prof.recommended_ltx_offload, "sequential")
            self.assertGreaterEqual(prof.recommended_block_swap, 24)


if __name__ == "__main__":
    unittest.main()

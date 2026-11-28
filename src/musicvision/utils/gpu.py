"""
Multi-GPU management for MusicVision.

Strategy:
  Primary GPU (highest VRAM) — DiT/UNet for FLUX and HuMo
  Secondary GPU — text encoders, VAE, Whisper, audio separator

GPU assignment is automatic: the GPU with the most VRAM becomes primary.
If VRAM is equal, the higher-end GPU (by name) is preferred.
This module provides device mapping so engine wrappers don't hardcode device indices.
"""

from __future__ import annotations

import logging
import re
import subprocess
from dataclasses import dataclass
from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    import torch

    from musicvision.models import HumoTier

log = logging.getLogger(__name__)


@dataclass
class DeviceMap:
    """Device assignments for the two-GPU split."""

    dit_device: torch.device          # primary: DiT / UNet
    encoder_device: torch.device      # secondary: T5, CLIP, Whisper
    vae_device: torch.device          # secondary: VAE encode/decode
    offload_device: torch.device      # CPU for idle models

    @property
    def primary(self) -> torch.device:
        return self.dit_device

    @property
    def secondary(self) -> torch.device:
        return self.encoder_device


def _gpu_sort_key(index: int) -> tuple:
    """
    Return a sort key for ranking GPUs: (vram_bytes, model_number).

    Higher VRAM wins. If VRAM is equal, the higher GPU model number wins
    (e.g. at equal VRAM a 5080 outranks a 3080 Ti). This ensures the beefiest
    GPU becomes primary regardless of PCIe slot / CUDA index.
    """
    import torch

    props = torch.cuda.get_device_properties(index)
    vram = props.total_memory

    # Extract the leading numeric part of the GPU model name for tiebreaking.
    # E.g. "NVIDIA GeForce RTX 5080" → 5080, "NVIDIA RTX A6000" → 6000
    name = props.name
    numbers = re.findall(r"\d+", name)
    # Use the largest number found (handles names like "RTX 3080 Ti 12GB")
    model_number = max((int(n) for n in numbers), default=0)

    return (vram, model_number)




def detect_devices() -> DeviceMap:
    """
    Auto-detect GPU configuration and return a DeviceMap.

    Rules:
      - Apple Silicon MPS → single MPS device for all components
      - 2+ CUDA GPUs → highest-VRAM GPU = DiT (primary), next = encoders/VAE
      - 1 CUDA GPU   → everything on that GPU, offload to CPU
      - 0 GPUs       → CPU-only (for testing / assembly-only workflows)
    """
    import torch

    # Apple Silicon MPS — single unified memory device
    if torch.backends.mps.is_available():
        mps = torch.device("mps")
        log.info("Apple Silicon MPS detected — single-device mode (all components on MPS)")
        return DeviceMap(
            dit_device=mps,
            encoder_device=mps,
            vae_device=mps,
            offload_device=torch.device("cpu"),
        )

    n_gpus = torch.cuda.device_count()

    if n_gpus >= 2:
        # Rank GPUs: highest VRAM first, tiebreak by model number
        ranked = sorted(range(n_gpus), key=_gpu_sort_key, reverse=True)
        primary_idx = ranked[0]
        secondary_idx = ranked[1]

        primary = torch.device(f"cuda:{primary_idx}")
        secondary = torch.device(f"cuda:{secondary_idx}")
        log.info(
            "Multi-GPU detected: cuda:%d %s [%.1f GB] (DiT) + cuda:%d %s [%.1f GB] (encoders/VAE)",
            primary_idx,
            torch.cuda.get_device_name(primary_idx),
            torch.cuda.get_device_properties(primary_idx).total_memory / 1024**3,
            secondary_idx,
            torch.cuda.get_device_name(secondary_idx),
            torch.cuda.get_device_properties(secondary_idx).total_memory / 1024**3,
        )
        return DeviceMap(
            dit_device=primary,
            encoder_device=secondary,
            vae_device=secondary,
            offload_device=torch.device("cpu"),
        )

    if n_gpus == 1:
        gpu = torch.device("cuda:0")
        log.info("Single GPU detected: %s — all models share device", torch.cuda.get_device_name(0))
        return DeviceMap(
            dit_device=gpu,
            encoder_device=gpu,
            vae_device=gpu,
            offload_device=torch.device("cpu"),
        )

    log.warning("No CUDA GPUs detected — running in CPU-only mode (assembly/config only)")
    cpu = torch.device("cpu")
    return DeviceMap(
        dit_device=cpu,
        encoder_device=cpu,
        vae_device=cpu,
        offload_device=cpu,
    )


def log_vram_usage() -> None:
    """Log current VRAM/RAM usage for available accelerators."""
    import torch

    if torch.backends.mps.is_available():
        allocated = torch.mps.current_allocated_memory() / 1024**3
        try:
            import psutil
            total = psutil.virtual_memory().total / 1024**3
            available = psutil.virtual_memory().available / 1024**3
        except ImportError:
            total = available = float("nan")
        log.info(
            "MPS: %.2f GB allocated by PyTorch, %.1f GB system RAM available (%.1f GB total)",
            allocated, available, total,
        )
        return

    for i in range(torch.cuda.device_count()):
        allocated = torch.cuda.memory_allocated(i) / 1024**3
        reserved = torch.cuda.memory_reserved(i) / 1024**3
        total = torch.cuda.get_device_properties(i).total_memory / 1024**3
        log.info(
            "GPU %d (%s): %.1f GB allocated, %.1f GB reserved, %.1f GB total",
            i, torch.cuda.get_device_name(i), allocated, reserved, total,
        )


def clear_vram() -> None:
    """Aggressively free VRAM/RAM. Call between pipeline stages (FLUX → HuMo swap)."""
    import gc

    import torch

    gc.collect()
    try:
        if torch.cuda.is_available():
            torch.cuda.empty_cache()
            torch.cuda.synchronize()
        elif torch.backends.mps.is_available():
            torch.mps.empty_cache()
    except Exception:
        pass
    log.info("VRAM cleared")


def recommend_tier(device_map: DeviceMap) -> HumoTier:
    """
    Suggest the best HumoTier for the detected hardware.

    Conservative: selects the highest-quality tier that fits comfortably,
    leaving headroom for text encoder, VAE, and Whisper on the secondary device.

    Platform notes:
      - Apple Silicon MPS: preview tier only (initial release; FP8 not supported on MPS)
      - Single GPU ≥48 GB (A100 80GB, H100, H200): qualifies for FP16 tier
      - Dual GPU ≥40 GB primary: FP16 tier (matches the code below; an
        earlier version of this docstring said ≥24 GB — that was never
        what the code did)
      - Current rig (5090 32 GB + 3080 Ti 12 GB): lands on FP8_SCALED
      - NOTE: secondary VRAM is NOT consulted — tiers are keyed off the
        primary only. The encoder set is assumed to fit the secondary via
        sequential load/encode/offload (see HumoEngine.generate).
    """
    import torch

    from musicvision.models import HumoTier

    # MPS: preview tier only (no FP8, limited quantization support)
    if device_map.dit_device.type == "mps":
        log.info("Apple Silicon MPS detected — recommending preview tier")
        return HumoTier.PREVIEW

    try:
        primary_gb = torch.cuda.get_device_properties(device_map.dit_device).total_memory / 1024**3
        n_gpus = torch.cuda.device_count()
    except Exception:
        log.warning("CUDA not available — recommending preview tier (CPU-only not supported)")
        return HumoTier.PREVIEW

    # FP16 needs ~34 GB weights — only viable with FSDP across 2+ GPUs
    # or single high-memory datacenter GPUs (A100 80GB, H100, H200)
    if n_gpus >= 2 and primary_gb >= 40:
        return HumoTier.FP16
    if n_gpus == 1 and primary_gb >= 48:   # A100 80GB / H100 / H200 single-GPU
        return HumoTier.FP16
    # FP8 scaled needs ~18 GB — fits on 20+ GB with headroom for activations
    if primary_gb >= 20:
        return HumoTier.FP8_SCALED
    if primary_gb >= 16:
        return HumoTier.GGUF_Q6
    if primary_gb >= 12:
        return HumoTier.GGUF_Q4
    if primary_gb >= 7.5:
        return HumoTier.GGUF_Q4
    return HumoTier.PREVIEW


@dataclass(frozen=True)
class HardwareProfile:
    """Hardware-tuned defaults for local consumer GPUs (including 8 GB laptops + 32 GB RAM)."""

    name: str
    vram_gb: float
    ram_gb: float
    recommended_humo_tier: HumoTier
    recommended_block_swap: int
    recommended_humo_resolution: str
    recommended_image_model: str
    recommended_ltx_offload: str
    recommended_ltx_width: int
    recommended_ltx_height: int
    recommended_ltx_frames: int
    recommended_upscaler: str


def _detect_system_ram_gb() -> float:
    """Return total system RAM in GiB (falls back to 16.0 if unavailable)."""
    try:
        import psutil

        return psutil.virtual_memory().total / 1024**3
    except ImportError:
        try:
            with open("/proc/meminfo") as f:
                for line in f:
                    if line.startswith("MemTotal:"):
                        kb = int(line.split()[1])
                        return kb / (1024**2)
        except OSError:
            pass
    return 16.0


def _detect_primary_vram_gb() -> float:
    """Return primary CUDA GPU VRAM in GiB, or 0.0 when CUDA is unavailable."""
    try:
        import torch

        if not torch.cuda.is_available() or torch.cuda.device_count() == 0:
            return 0.0
        return max(
            torch.cuda.get_device_properties(i).total_memory / 1024**3
            for i in range(torch.cuda.device_count())
        )
    except Exception:
        return 0.0


def recommend_block_swap(vram_gb: float, ram_gb: float = 32.0) -> int:
    """Recommend HuMo DiT CPU<->GPU block swap count (out of ~40 blocks)."""
    if vram_gb >= 20.0:
        return 0
    if vram_gb >= 16.0:
        return 14
    if vram_gb >= 12.0:
        return 24
    # 8 GB VRAM laptops with >=24 GB DDR5 RAM (e.g. RTX 5070 8GB + 32GB RAM)
    # offload 34 of 40 blocks to system RAM while keeping active compute on GPU.
    if vram_gb >= 7.5 and ram_gb >= 24.0:
        return 34
    return 36


def detect_hardware_profile(
    vram_gb: float | None = None,
    ram_gb: float | None = None,
) -> HardwareProfile:
    """Build a HardwareProfile from detected (or explicitly supplied) VRAM and RAM."""
    from musicvision.models import HumoTier

    resolved_vram = _detect_primary_vram_gb() if vram_gb is None else float(vram_gb)
    resolved_ram = _detect_system_ram_gb() if ram_gb is None else float(ram_gb)

    if resolved_vram >= 20.0:
        return HardwareProfile(
            name="desktop_20gb_plus",
            vram_gb=round(resolved_vram, 1),
            ram_gb=round(resolved_ram, 1),
            recommended_humo_tier=HumoTier.FP8_SCALED,
            recommended_block_swap=0,
            recommended_humo_resolution="544p",
            recommended_image_model="flux-dev",
            recommended_ltx_offload="model",
            recommended_ltx_width=768,
            recommended_ltx_height=512,
            recommended_ltx_frames=121,
            recommended_upscaler="seedvr2",
        )
    if resolved_vram >= 12.0:
        return HardwareProfile(
            name="mid_12gb_16gb",
            vram_gb=round(resolved_vram, 1),
            ram_gb=round(resolved_ram, 1),
            recommended_humo_tier=HumoTier.GGUF_Q6 if resolved_vram >= 16.0 else HumoTier.GGUF_Q4,
            recommended_block_swap=recommend_block_swap(resolved_vram, resolved_ram),
            recommended_humo_resolution="480p",
            recommended_image_model="z-image-turbo",
            recommended_ltx_offload="sequential",
            recommended_ltx_width=640,
            recommended_ltx_height=384,
            recommended_ltx_frames=81,
            recommended_upscaler="real_esrgan",
        )
    if resolved_vram >= 7.5:
        return HardwareProfile(
            name="laptop_8gb_32gb" if resolved_ram >= 24.0 else "laptop_8gb",
            vram_gb=round(resolved_vram, 1),
            ram_gb=round(resolved_ram, 1),
            recommended_humo_tier=HumoTier.GGUF_Q4 if resolved_ram >= 24.0 else HumoTier.PREVIEW,
            recommended_block_swap=recommend_block_swap(resolved_vram, resolved_ram),
            recommended_humo_resolution="384p" if resolved_ram < 24.0 else "480p",
            recommended_image_model="z-image-turbo",
            recommended_ltx_offload="sequential",
            recommended_ltx_width=512,
            recommended_ltx_height=320,
            recommended_ltx_frames=65,
            recommended_upscaler="real_esrgan",
        )
    return HardwareProfile(
        name="cpu_or_low_vram",
        vram_gb=round(resolved_vram, 1),
        ram_gb=round(resolved_ram, 1),
        recommended_humo_tier=HumoTier.PREVIEW,
        recommended_block_swap=36,
        recommended_humo_resolution="384p",
        recommended_image_model="z-image-turbo",
        recommended_ltx_offload="sequential",
        recommended_ltx_width=480,
        recommended_ltx_height=320,
        recommended_ltx_frames=49,
        recommended_upscaler="real_esrgan",
    )


def apply_hardware_profile(project_config: Any, profile: HardwareProfile | None = None) -> Any:
    """Return a copy of ProjectConfig tuned for the target HardwareProfile."""
    from musicvision.models import ImageModel, UpscalerType

    prof = profile or detect_hardware_profile()
    updated = project_config.model_copy(deep=True)
    updated.humo.tier = prof.recommended_humo_tier
    updated.humo.block_swap_count = prof.recommended_block_swap
    updated.humo.resolution = prof.recommended_humo_resolution
    updated.image_gen.model = ImageModel(prof.recommended_image_model)
    updated.ltx_video.cpu_offload = prof.recommended_ltx_offload
    updated.ltx_video.width = prof.recommended_ltx_width
    updated.ltx_video.height = prof.recommended_ltx_height
    updated.ltx_video.num_frames = prof.recommended_ltx_frames
    updated.ltx_video.vae_tiling = True
    updated.upscaler.upscaler_override = UpscalerType(prof.recommended_upscaler)
    return updated


def is_oom_error(exc: BaseException) -> bool:
    """Detect CUDA out-of-memory errors, including from subprocess stderr.

    Works for direct ``torch.cuda.OutOfMemoryError``, as well as
    ``RuntimeError`` and ``subprocess.CalledProcessError`` whose message
    embeds the CUDA OOM string.
    """
    # Direct PyTorch OOM type (also catches subclasses)
    try:
        import torch
        if isinstance(exc, torch.cuda.OutOfMemoryError):
            return True
    except Exception:
        pass

    msg = str(exc).lower()
    return "out of memory" in msg or "outofmemoryerror" in msg


# ---------------------------------------------------------------------------
# Empirical VRAM estimation
# ---------------------------------------------------------------------------

def estimate_vram_gb(
    engine: str,
    image_size: int,
    n_frames: int = 129,
    cpu_offload: bool = True,
) -> float:
    """Empirical peak-VRAM estimate for a given engine configuration.

    Returns 0.0 for unknown engines (caller decides what to do).

    Currently supports:
      - ``"ltx_video"`` — linear interpolation by pixel count
    """
    if engine == "ltx_video":
        # LTX-2: ~20-25GB with sequential offload at 768x512
        pixels = image_size * (image_size * 2 // 3)  # approximate W*H
        ref_pixels = 768 * 512
        base = 22.0 if cpu_offload else 45.0
        estimated = base * (pixels / ref_pixels)
        return round(max(estimated, 0.0), 1)

    return 0.0


def _oom_suggestion(engine_type: str, config: object | None = None) -> str:
    """Human-readable suggestion for resolving an OOM error."""
    if engine_type == "ltx_video":
        parts = [
            "Reduce resolution (e.g. 768x512 → 480x320)",
            "Use FP8 quantization (use_fp8=True)",
            "Enable sequential CPU offload (cpu_offload='sequential')",
        ]
        return ". ".join(parts)

    return "Reduce resolution or enable model offloading"


def vram_info() -> list[dict]:
    """Return VRAM/RAM info for available accelerators as a list of dicts (for CLI/API output)."""
    import torch

    if torch.backends.mps.is_available():
        allocated_gb = torch.mps.current_allocated_memory() / 1024**3
        try:
            import psutil
            vm = psutil.virtual_memory()
            total_gb = vm.total / 1024**3
            free_gb = vm.available / 1024**3
        except ImportError:
            total_gb = free_gb = float("nan")
        return [{
            "index": 0,
            "name": "Apple Silicon MPS (unified memory)",
            "total_gb": round(total_gb, 1),
            "allocated_gb": round(allocated_gb, 2),
            "free_gb": round(free_gb, 1),
            "compute_capability": "mps",
        }]

    result = []
    for i in range(torch.cuda.device_count()):
        props = torch.cuda.get_device_properties(i)
        total_gb = props.total_memory / 1024**3
        allocated_gb = torch.cuda.memory_allocated(i) / 1024**3
        free_gb = total_gb - allocated_gb
        result.append({
            "index": i,
            "name": props.name,
            "total_gb": round(total_gb, 1),
            "allocated_gb": round(allocated_gb, 1),
            "free_gb": round(free_gb, 1),
            "compute_capability": f"{props.major}.{props.minor}",
        })
    return result


# ---------------------------------------------------------------------------
# GPU power limit management
# ---------------------------------------------------------------------------

# Cache the default power limit per GPU index so we can restore it later.
_default_power_limits: dict[int, float] = {}


def _get_default_power_limit(gpu_index: int) -> float | None:
    """Query the default power limit (watts) for a GPU via nvidia-smi.

    Returns None if nvidia-smi is unavailable or the query fails.
    """
    if gpu_index in _default_power_limits:
        return _default_power_limits[gpu_index]
    try:
        result = subprocess.run(
            ["nvidia-smi", "-i", str(gpu_index), "--query-gpu=power.default_limit", "--format=csv,noheader,nounits"],
            capture_output=True, text=True, timeout=5,
        )
        if result.returncode == 0:
            watts = float(result.stdout.strip())
            _default_power_limits[gpu_index] = watts
            return watts
    except (FileNotFoundError, subprocess.TimeoutExpired, ValueError) as exc:
        log.debug("Could not query default power limit for GPU %d: %s", gpu_index, exc)
    return None


def _set_power_limit(gpu_index: int, watts: float) -> bool:
    """Set the power limit (watts) for a GPU via nvidia-smi.

    Tries in order: direct, sudo -n, then Windows host via powershell.exe
    (for WSL environments where the NVIDIA driver runs on the host).
    Returns True on success.
    """
    watts_int = int(watts)

    # Try direct and sudo -n first (native Linux)
    for cmd_prefix in ([], ["sudo", "-n"]):
        try:
            result = subprocess.run(
                [*cmd_prefix, "nvidia-smi", "-i", str(gpu_index), "-pl", str(watts_int)],
                capture_output=True, text=True, timeout=5,
            )
            if result.returncode == 0:
                log.info("GPU %d power limit set to %dW", gpu_index, watts_int)
                return True
        except (FileNotFoundError, subprocess.TimeoutExpired):
            pass

    # WSL: escalate through Windows UAC via powershell.exe -Verb RunAs
    if _is_wsl():
        try:
            result = subprocess.run(
                [
                    "powershell.exe", "-Command",
                    f"Start-Process nvidia-smi -ArgumentList '-i {gpu_index} -pl {watts_int}' -Verb RunAs -Wait",
                ],
                capture_output=True, text=True, timeout=30,
            )
            if result.returncode == 0:
                log.info("GPU %d power limit set to %dW (via Windows UAC)", gpu_index, watts_int)
                return True
        except (FileNotFoundError, subprocess.TimeoutExpired):
            pass

    return False


def _is_wsl() -> bool:
    """Detect if running under WSL."""
    try:
        with open("/proc/version") as f:
            return "microsoft" in f.read().lower()
    except OSError:
        return False


def set_video_power_limit(device_map: DeviceMap, watts: float = 450) -> bool:
    """Lower the primary GPU power limit for video generation.

    Reads and caches the default power limit first so it can be restored later.
    Returns True if the power limit was successfully applied.
    """
    gpu_index = _device_to_index(device_map.dit_device)
    if gpu_index is None:
        return False

    default = _get_default_power_limit(gpu_index)
    if default is None:
        log.warning("Could not read default power limit for GPU %d — skipping power cap", gpu_index)
        return False

    if watts >= default:
        log.debug("Requested power limit %dW >= default %dW — no change needed", int(watts), int(default))
        return True

    if _set_power_limit(gpu_index, watts):
        return True

    log.warning(
        "Could not set GPU %d power limit to %dW. "
        "On native Linux, add to /etc/sudoers: %s ALL=(ALL) NOPASSWD: $(which nvidia-smi). "
        "On WSL, approve the Windows UAC prompt when it appears, or set the power limit "
        "manually from an admin PowerShell: nvidia-smi -i %d -pl %d",
        gpu_index, int(watts), _get_username(), gpu_index, int(watts),
    )
    return False


def restore_power_limit(device_map: DeviceMap) -> bool:
    """Restore the primary GPU to its default power limit.

    Uses the cached default from the most recent ``set_video_power_limit`` call.
    Returns True if successfully restored (or no change was needed).
    """
    gpu_index = _device_to_index(device_map.dit_device)
    if gpu_index is None:
        return False

    default = _default_power_limits.get(gpu_index)
    if default is None:
        return True  # never changed, nothing to restore

    return _set_power_limit(gpu_index, default)


def _device_to_index(device: torch.device) -> int | None:
    """Extract the CUDA index from a torch device, or None if not CUDA."""
    if device.type != "cuda":
        return None
    return device.index if device.index is not None else 0


def _get_username() -> str:
    """Get the current username for sudoers hint."""
    import os
    return os.environ.get("USER", os.environ.get("USERNAME", "your_user"))

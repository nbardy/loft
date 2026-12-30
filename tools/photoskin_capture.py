#!/usr/bin/env python3
"""Loft PhotoSkin++ Stage 1A: Deterministic 9-Camera Capture, Hash-Cached Target Adapter & 2D Similarity Alignment.

Implements Astra #5 §3 ("Capture an instrumented pair at each of nine cameras"):
  1. Deterministic 9-camera manifest using Loft's 85 mm portrait lens
     (24 mm vertical sensor, 1,500 mm pivot, 2048^2 measurement / 1024^2 fast mode),
     matching `stdlib/character/portrait_lens.wgsl` exactly and generalizable to
     any human head or creature (custom pivot, distance, rig, and anchor sets).
  2. Hash-cached Gemini / Nano-Banana target-generation adapter supporting
     pre-generated image directories, CLI hooks, and REST API backends with
     billing-safe atomic reservations and frozen-byte replay.
  3. Robust 4-DOF 2D similarity alignment (translation + uniform scale + roll ONLY;
     NEVER dense warping, shear, or reflection) with strict rejection of >2 px
     anchor residuals, left/right flips, or excessive pose/scale drift.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import itertools
import json
import math
import os
import shlex
import subprocess
import time
import urllib.error
import urllib.request
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Any, Callable, Dict, Iterable, List, Mapping, Optional, Protocol, Sequence, Tuple

import numpy as np
from PIL import Image


# ---------------------------------------------------------------------------
# Loft Portrait Lens & Studio Constants (stdlib/character/portrait_lens.wgsl)
# ---------------------------------------------------------------------------

PLENS_FOCAL_MM: float = 85.0
PLENS_SENSOR_W_MM: float = 36.0
PLENS_SENSOR_H_MM: float = 24.0
PLENS_NEAR_MM: float = 200.0
PLENS_FAR_MM: float = 3000.0
PLENS_SOFTBOX_CORE_FRAC: float = 0.55
PLENS_SOFTBOX_OUTER_W: float = 0.65

DEFAULT_PIVOT_MM: Tuple[float, float, float] = (0.0, 278.0, 68.0)
DEFAULT_LIGHT_ANCHOR_MM: Tuple[float, float, float] = (0.0, 268.0, 66.0)
DEFAULT_DIST_MM: float = 1500.0

# Scene-specific camera & parameter contracts (Astra Blocker 1).
HEAD_HERO_ELEVATION_TO_ANGLE: Dict[float, int] = {
    0.0: 0,
    25.0: 4,
    -25.0: 5,
}
HEAD_HERO_DECLARED_PARAMS = frozenset({
    "age",
    "angle",
    "audit",
    "clay",
    "closeup",
    "expr",
    "grain",
    "rig",
    "style",
    "subject",
    "tier_mode",
    "unsharp",
    "yaw_offset",
})
LURTZ_DIST_MM: float = 1260.0
LURTZ_PITCH_MIN_DEG: float = -18.0
LURTZ_PITCH_MAX_DEG: float = 18.0
LURTZ_LIGHT_ANCHOR_MM: Tuple[float, float, float] = (0.0, 264.0, 60.0)
LURTZ_DECLARED_PARAMS = frozenset({
    "clay",
    "closeup",
    "light_mode",
    "pitch",
    "snarl",
    "yaw",
})

RESOLUTION_MODES: Dict[str, Tuple[int, int]] = {
    "measurement": (2048, 2048),
    "fast": (1024, 1024),
}

MANIFEST_VERSION: int = 1
MANIFEST_TAG: str = "photoskin_capture_v1"

STABLE_HUMAN_ANCHORS: Tuple[str, ...] = (
    "left_medial_canthus",
    "left_lateral_canthus",
    "right_medial_canthus",
    "right_lateral_canthus",
    "left_alar_base",
    "right_alar_base",
    "left_ear_root",
    "right_ear_root",
)

# HTTP status codes that guarantee no billable provider job was created (wizard.mjs).
REFUSAL_HTTP_STATUSES = frozenset({400, 401, 402, 403, 422, 429})


@dataclass(frozen=True)
class ViewSpec:
    """Single view in the deterministic 9-camera PhotoSkin++ rig."""

    view_id: int
    name: str
    yaw_deg: float
    elevation_deg: float
    held_out: bool
    role: str


DEFAULT_NINE_VIEWS: Tuple[ViewSpec, ...] = (
    ViewSpec(0, "front", 0.0, 0.0, False, "Identity anchor and bilateral asymmetry"),
    ViewSpec(1, "shallow_left", 30.0, 0.0, True, "Sealed interpolation test (+30 deg)"),
    ViewSpec(2, "shallow_right", -30.0, 0.0, True, "Sealed interpolation test (-30 deg)"),
    ViewSpec(3, "three_quarter_left", 45.0, 0.0, False, "Orbital shelf, cheek, lip projection (+45 deg)"),
    ViewSpec(4, "three_quarter_right", -45.0, 0.0, False, "Orbital shelf, cheek, lip projection (-45 deg)"),
    ViewSpec(5, "profile_left", 90.0, 0.0, False, "Nasal projection, ears, forehead and jaw (+90 deg)"),
    ViewSpec(6, "profile_right", -90.0, 0.0, False, "Nasal projection, ears, forehead and jaw (-90 deg)"),
    ViewSpec(7, "high", 0.0, 25.0, False, "Temples, brow and scalp coverage (+25 deg)"),
    ViewSpec(8, "low_nostril", 0.0, -25.0, False, "Both nostril rims, columella and lip seal (-25 deg)"),
)


# ---------------------------------------------------------------------------
# Camera & Studio Rig Geometry (Exact match to portrait_lens.wgsl)
# ---------------------------------------------------------------------------

def _unit(v: np.ndarray) -> np.ndarray:
    v64 = np.asarray(v, dtype=np.float64)
    n = np.linalg.norm(v64, axis=-1, keepdims=True)
    return v64 / np.maximum(n, 1e-12)


def plens_direction(yaw_deg: float, elevation_deg: float) -> np.ndarray:
    """Unit direction from pivot toward camera (+X subject left, +Y up, +Z anterior)."""
    yaw = math.radians(float(yaw_deg))
    el = math.radians(float(elevation_deg))
    d = np.array(
        [math.sin(yaw) * math.cos(el), math.sin(el), math.cos(yaw) * math.cos(el)],
        dtype=np.float64,
    )
    return _unit(d)


@dataclass(frozen=True)
class PortraitCamera:
    """Exact Python twin of `PLENS_Camera` in `stdlib/character/portrait_lens.wgsl`."""

    name: str
    view_id: int
    yaw_deg: float
    elevation_deg: float
    held_out: bool
    eye_mm: np.ndarray
    target_mm: np.ndarray
    right: np.ndarray
    up: np.ndarray
    forward: np.ndarray
    focal_mm: float
    sensor_h_mm: float
    tan_half_fov_y: float
    aspect: float
    near_mm: float
    far_mm: float
    width: int
    height: int
    dist_mm: float

    @property
    def pixel_scale_at_1mm(self) -> float:
        return 2.0 * self.tan_half_fov_y / float(self.height)

    @property
    def pivot_pitch_mm_per_px(self) -> float:
        """Metric mm/px at the pivot plane: dist_mm * sensor_h_mm / (focal_mm * height)."""
        return self.dist_mm * self.pixel_scale_at_1mm

    @property
    def fx_px(self) -> float:
        return 0.5 * float(self.width) / (self.aspect * self.tan_half_fov_y)

    @property
    def fy_px(self) -> float:
        return 0.5 * float(self.height) / self.tan_half_fov_y

    @property
    def cx_px(self) -> float:
        return 0.5 * float(self.width)

    @property
    def cy_px(self) -> float:
        return 0.5 * float(self.height)

    def view_matrix(self) -> np.ndarray:
        """4x4 world-to-camera matrix (rows: right, up, forward; camera origin at eye_mm)."""
        R = np.stack([self.right, self.up, self.forward], axis=0)
        t = -(R @ self.eye_mm)
        M = np.eye(4, dtype=np.float64)
        M[:3, :3] = R
        M[:3, 3] = t
        return M

    def proj_matrix(self) -> np.ndarray:
        """4x4 camera-to-clip matrix matching `plens_project_clip` (WebGPU Z in [0, 1])."""
        sx = 1.0 / (self.aspect * self.tan_half_fov_y)
        sy = 1.0 / self.tan_half_fov_y
        a = self.far_mm / (self.far_mm - self.near_mm)
        b = -self.near_mm * self.far_mm / (self.far_mm - self.near_mm)
        return np.array(
            [
                [sx, 0.0, 0.0, 0.0],
                [0.0, sy, 0.0, 0.0],
                [0.0, 0.0, a, b],
                [0.0, 0.0, 1.0, 0.0],
            ],
            dtype=np.float64,
        )

    def intrinsic_matrix(self) -> np.ndarray:
        """3x3 pinhole pixel intrinsic matrix (screen Y runs down)."""
        return np.array(
            [
                [self.fx_px, 0.0, self.cx_px],
                [0.0, -self.fy_px, self.cy_px],
                [0.0, 0.0, 1.0],
            ],
            dtype=np.float64,
        )

    def project(self, pts_mm: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
        """Project world points `(..., 3)` in mm -> `(px_xy (..., 2), depth_mm (...))`.

        Screen origin is top-left; pixel centers are at `(ix + 0.5, iy + 0.5)`.
        """
        pts = np.asarray(pts_mm, dtype=np.float64)
        q = pts - self.eye_mm
        xc = q @ self.right
        yc = q @ self.up
        zc = q @ self.forward
        safe_z = np.where(np.abs(zc) > 1e-9, zc, np.where(zc >= 0.0, 1e-9, -1e-9))
        px = self.cx_px + self.fx_px * (xc / safe_z)
        py = self.cy_px - self.fy_px * (yc / safe_z)
        return np.stack([px, py], axis=-1), zc

    def projection_jacobian(self, pts_mm: np.ndarray) -> np.ndarray:
        """Exact Jacobian `d(px, py) / d(X, Y, Z)` of shape `(..., 2, 3)` in px/mm."""
        pts = np.asarray(pts_mm, dtype=np.float64)
        q = pts - self.eye_mm
        xc = q @ self.right
        yc = q @ self.up
        zc = np.maximum(q @ self.forward, 1e-6)
        inv_z = 1.0 / zc
        inv_z2 = inv_z * inv_z
        dpx = (self.fx_px * inv_z)[..., None] * self.right - (self.fx_px * xc * inv_z2)[..., None] * self.forward
        dpy = -(self.fy_px * inv_z)[..., None] * self.up + (self.fy_px * yc * inv_z2)[..., None] * self.forward
        return np.stack([dpx, dpy], axis=-2)

    def pixel_rays(self, px_xy: np.ndarray) -> np.ndarray:
        """Exact inverse of `project`, matching `plens_pixel_ray` in `portrait_lens.wgsl`."""
        xy = np.asarray(px_xy, dtype=np.float64)
        ndc_x = 2.0 * xy[..., 0] / float(self.width) - 1.0
        ndc_y = 2.0 * xy[..., 1] / float(self.height) - 1.0
        d = (
            self.forward
            + self.tan_half_fov_y
            * (
                (ndc_x * self.aspect)[..., None] * self.right
                - ndc_y[..., None] * self.up
            )
        )
        return _unit(d)

    def resized(self, width: int, height: Optional[int] = None) -> "PortraitCamera":
        """Return the exact same physical camera at another viewport resolution."""
        h = int(width if height is None else height)
        w = int(width)
        return PortraitCamera(
            name=self.name,
            view_id=self.view_id,
            yaw_deg=self.yaw_deg,
            elevation_deg=self.elevation_deg,
            held_out=self.held_out,
            eye_mm=self.eye_mm.copy(),
            target_mm=self.target_mm.copy(),
            right=self.right.copy(),
            up=self.up.copy(),
            forward=self.forward.copy(),
            focal_mm=self.focal_mm,
            sensor_h_mm=self.sensor_h_mm,
            tan_half_fov_y=self.tan_half_fov_y,
            aspect=float(w) / float(h),
            near_mm=self.near_mm,
            far_mm=self.far_mm,
            width=w,
            height=h,
            dist_mm=self.dist_mm,
        )

    def to_dict(self) -> Dict[str, Any]:
        return {
            "view_id": int(self.view_id),
            "name": self.name,
            "yaw_deg": float(self.yaw_deg),
            "elevation_deg": float(self.elevation_deg),
            "held_out": bool(self.held_out),
            "width": int(self.width),
            "height": int(self.height),
            "focal_mm": float(self.focal_mm),
            "sensor_h_mm": float(self.sensor_h_mm),
            "dist_mm": float(self.dist_mm),
            "near_mm": float(self.near_mm),
            "far_mm": float(self.far_mm),
            "tan_half_fov_y": float(self.tan_half_fov_y),
            "aspect": float(self.aspect),
            "pivot_pitch_mm_per_px": float(self.pivot_pitch_mm_per_px),
            "eye_mm": [float(v) for v in self.eye_mm],
            "target_mm": [float(v) for v in self.target_mm],
            "right": [float(v) for v in self.right],
            "up": [float(v) for v in self.up],
            "forward": [float(v) for v in self.forward],
            "view_matrix": self.view_matrix().tolist(),
            "proj_matrix": self.proj_matrix().tolist(),
            "intrinsic_matrix": self.intrinsic_matrix().tolist(),
        }

    @classmethod
    def from_dict(cls, data: Mapping[str, Any]) -> "PortraitCamera":
        return build_portrait_camera(
            name=str(data["name"]),
            view_id=int(data["view_id"]),
            yaw_deg=float(data["yaw_deg"]),
            elevation_deg=float(data["elevation_deg"]),
            held_out=bool(data["held_out"]),
            target_mm=tuple(float(v) for v in data["target_mm"]),
            dist_mm=float(data["dist_mm"]),
            width=int(data["width"]),
            height=int(data["height"]),
            focal_mm=float(data.get("focal_mm", PLENS_FOCAL_MM)),
            sensor_h_mm=float(data.get("sensor_h_mm", PLENS_SENSOR_H_MM)),
            near_mm=float(data.get("near_mm", PLENS_NEAR_MM)),
            far_mm=float(data.get("far_mm", PLENS_FAR_MM)),
        )


def build_portrait_camera(
    name: str,
    view_id: int,
    yaw_deg: float,
    elevation_deg: float,
    held_out: bool = False,
    target_mm: Sequence[float] = DEFAULT_PIVOT_MM,
    dist_mm: float = DEFAULT_DIST_MM,
    width: int = 2048,
    height: int = 2048,
    focal_mm: float = PLENS_FOCAL_MM,
    sensor_h_mm: float = PLENS_SENSOR_H_MM,
    near_mm: float = PLENS_NEAR_MM,
    far_mm: float = PLENS_FAR_MM,
) -> PortraitCamera:
    """Build a `PortraitCamera` identical to `plens_camera_at` in `portrait_lens.wgsl`."""
    w = max(1, int(width))
    h = max(1, int(height))
    focal_clamped = float(min(max(focal_mm, 24.0), 200.0))
    tan_y = 0.5 * float(sensor_h_mm) / focal_clamped
    target = np.asarray(target_mm, dtype=np.float64).reshape(3)
    direction = plens_direction(yaw_deg, elevation_deg)
    forward = -direction
    yaw = math.radians(float(yaw_deg))
    right = _unit(np.array([math.cos(yaw), 0.0, -math.sin(yaw)], dtype=np.float64))
    up = np.cross(right, forward)
    up = _unit(up)
    eye = target - float(dist_mm) * forward
    return PortraitCamera(
        name=name,
        view_id=int(view_id),
        yaw_deg=float(yaw_deg),
        elevation_deg=float(elevation_deg),
        held_out=bool(held_out),
        eye_mm=eye,
        target_mm=target,
        right=right,
        up=up,
        forward=forward,
        focal_mm=focal_clamped,
        sensor_h_mm=float(sensor_h_mm),
        tan_half_fov_y=tan_y,
        aspect=float(w) / float(h),
        near_mm=float(near_mm),
        far_mm=float(far_mm),
        width=w,
        height=h,
        dist_mm=float(dist_mm),
    )


@dataclass(frozen=True)
class SoftboxLight:
    """Calibrated studio softbox matching `PLENS_Softbox` in `portrait_lens.wgsl`."""

    name: str
    az_deg: float
    el_deg: float
    dist_mm: float
    width_mm: float
    height_mm: float
    e_over_pi: float
    tint_rgb: Tuple[float, float, float]
    center_mm: np.ndarray
    direction: np.ndarray  # unit vector from pivot toward light center
    u_half_mm: np.ndarray
    v_half_mm: np.ndarray
    normal: np.ndarray
    radiance: np.ndarray
    flag_mm: float = 0.0

    @property
    def luminance_weight(self) -> float:
        r, g, b = self.tint_rgb
        luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return float(self.e_over_pi * luma)

    def to_dict(self) -> Dict[str, Any]:
        return {
            "name": self.name,
            "az_deg": float(self.az_deg),
            "el_deg": float(self.el_deg),
            "dist_mm": float(self.dist_mm),
            "width_mm": float(self.width_mm),
            "height_mm": float(self.height_mm),
            "e_over_pi": float(self.e_over_pi),
            "tint_rgb": [float(v) for v in self.tint_rgb],
            "center_mm": [float(v) for v in self.center_mm],
            "direction": [float(v) for v in self.direction],
            "u_half_mm": [float(v) for v in self.u_half_mm],
            "v_half_mm": [float(v) for v in self.v_half_mm],
            "normal": [float(v) for v in self.normal],
            "radiance": [float(v) for v in self.radiance],
            "flag_mm": float(self.flag_mm),
        }


@dataclass(frozen=True)
class StudioRig:
    """Three-lamp calibrated studio rig matching `PLENS_StudioRig`."""

    rig_id: int
    name: str
    lights: Tuple[SoftboxLight, SoftboxLight, SoftboxLight]
    ambient_bot: Tuple[float, float, float]
    ambient_top: Tuple[float, float, float]

    @property
    def ambient_bot_luma(self) -> float:
        r, g, b = self.ambient_bot
        return 0.2126 * r + 0.7152 * g + 0.0722 * b

    @property
    def ambient_top_luma(self) -> float:
        r, g, b = self.ambient_top
        return 0.2126 * r + 0.7152 * g + 0.0722 * b

    def to_dict(self) -> Dict[str, Any]:
        return {
            "rig_id": int(self.rig_id),
            "name": self.name,
            "lights": [lt.to_dict() for lt in self.lights],
            "ambient_bot": [float(v) for v in self.ambient_bot],
            "ambient_top": [float(v) for v in self.ambient_top],
        }


def _rect_form_factor(w_mm: float, h_mm: float, d_mm: float) -> float:
    x = 0.5 * w_mm / d_mm
    y = 0.5 * h_mm / d_mm
    ix = 1.0 / math.sqrt(1.0 + x * x)
    iy = 1.0 / math.sqrt(1.0 + y * y)
    return 2.0 * (x * ix * math.atan(y * ix) + y * iy * math.atan(x * iy))


def _nested_form_factor(w_mm: float, h_mm: float, d_mm: float) -> float:
    k = PLENS_SOFTBOX_CORE_FRAC
    core = _rect_form_factor(k * w_mm, k * h_mm, d_mm)
    outer = _rect_form_factor(w_mm, h_mm, d_mm)
    return (1.0 - PLENS_SOFTBOX_OUTER_W) * core + PLENS_SOFTBOX_OUTER_W * outer


def make_softbox(
    name: str,
    head_center_mm: Sequence[float],
    az_deg: float,
    el_deg: float,
    dist_mm: float,
    width_mm: float,
    height_mm: float,
    e_over_pi: float,
    tint_rgb: Tuple[float, float, float],
    roll_rad: float = 0.0,
    flag_mm: float = 0.0,
) -> SoftboxLight:
    c = np.asarray(head_center_mm, dtype=np.float64).reshape(3)
    d = plens_direction(az_deg, el_deg)
    az = math.radians(float(az_deg))
    right = _unit(np.array([math.cos(az), 0.0, -math.sin(az)], dtype=np.float64))
    up = np.cross(d, right)
    cs, sn = math.cos(roll_rad), math.sin(roll_rad)
    u = (cs * right + sn * up) * (0.5 * width_mm)
    v = (cs * up - sn * right) * (0.5 * height_mm)
    flux = _nested_form_factor(width_mm, height_mm, dist_mm)
    rad = np.asarray(tint_rgb, dtype=np.float64) * (math.pi * e_over_pi / max(flux, 1e-8))
    return SoftboxLight(
        name=name,
        az_deg=float(az_deg),
        el_deg=float(el_deg),
        dist_mm=float(dist_mm),
        width_mm=float(width_mm),
        height_mm=float(height_mm),
        e_over_pi=float(e_over_pi),
        tint_rgb=tuple(float(v) for v in tint_rgb),
        center_mm=c + float(dist_mm) * d,
        direction=d,
        u_half_mm=u,
        v_half_mm=v,
        normal=-d,
        radiance=rad,
        flag_mm=float(flag_mm),
    )


def is_lurtz_scene(scene: str) -> bool:
    """Return True when the scene path targets `scenes/lurtz_hero/main.loft`."""
    return "lurtz_hero" in str(scene).replace("\\", "/")


def lurtz_clamp_pitch_deg(pitch_deg: float) -> float:
    """Clamp pitch strictly to Lurtz's declared `[-18, 18]` degree range."""
    return float(min(max(float(pitch_deg), LURTZ_PITCH_MIN_DEG), LURTZ_PITCH_MAX_DEG))


def lurtz_pivot_mm(yaw_deg: float) -> Tuple[float, float, float]:
    """Exact Lurtz yaw-dependent pivot from `scenes/lurtz_hero/common_abi.wgsl`."""
    t = min(max(abs(float(yaw_deg)) / 90.0, 0.0), 1.0)
    turn = t * t * (3.0 - 2.0 * t)
    z_mm = 60.0 + (20.0 - 60.0) * turn
    return (0.0, 264.0, z_mm)


def build_lurtz_camera(
    name: str,
    view_id: int,
    yaw_deg: float,
    pitch_deg: float,
    held_out: bool = False,
    *,
    width: int = 2048,
    height: int = 2048,
    focal_mm: float = PLENS_FOCAL_MM,
    sensor_h_mm: float = PLENS_SENSOR_H_MM,
) -> PortraitCamera:
    """Build a `PortraitCamera` matching `ur_camera` in `scenes/lurtz_hero/common_abi.wgsl`."""
    clamped_pitch = lurtz_clamp_pitch_deg(pitch_deg)
    return build_portrait_camera(
        name=name,
        view_id=view_id,
        yaw_deg=yaw_deg,
        elevation_deg=clamped_pitch,
        held_out=held_out,
        target_mm=lurtz_pivot_mm(yaw_deg),
        dist_mm=LURTZ_DIST_MM,
        width=width,
        height=height,
        focal_mm=focal_mm,
        sensor_h_mm=sensor_h_mm,
    )


def map_head_hero_elevation_to_angle(elevation_deg: float) -> int:
    """Map fixed capture elevation to declared `head_hero_v2` `angle` parameter."""
    key = float(elevation_deg)
    if key not in HEAD_HERO_ELEVATION_TO_ANGLE:
        raise ValueError(
            f"Unsupported head_hero_v2 elevation_deg={elevation_deg}; "
            f"expected one of {sorted(HEAD_HERO_ELEVATION_TO_ANGLE)}"
        )
    return HEAD_HERO_ELEVATION_TO_ANGLE[key]


def build_scene_camera_params(
    scene: str,
    spec: ViewSpec,
    clay_flag: int,
    *,
    rig_id: int = 0,
    subject_index: Optional[int] = None,
    age: Optional[float] = None,
    snarl: float = 0.0,
    light_mode: Optional[int] = None,
    closeup: int = 0,
    extra_loft_params: Optional[Mapping[str, Any]] = None,
) -> Dict[str, Any]:
    """Build strictly declared Loft CLI `--set` parameters for one scene view."""
    if is_lurtz_scene(scene):
        resolved_light = int(rig_id if light_mode is None else light_mode)
        resolved_light = min(max(resolved_light, 0), 2)
        params: Dict[str, Any] = {
            "clay": int(clay_flag),
            "closeup": int(min(max(closeup, 0), 6)),
            "light_mode": resolved_light,
            "pitch": lurtz_clamp_pitch_deg(spec.elevation_deg),
            "snarl": float(min(max(snarl, 0.0), 1.0)),
            "yaw": float(min(max(spec.yaw_deg, -90.0), 90.0)),
        }
        if extra_loft_params:
            params.update(extra_loft_params)
        undeclared = sorted(set(params) - LURTZ_DECLARED_PARAMS)
        if undeclared:
            raise ValueError(f"Undeclared lurtz_hero parameters: {undeclared}")
        return params

    params = {
        "angle": map_head_hero_elevation_to_angle(spec.elevation_deg),
        "audit": 0,
        "clay": int(clay_flag),
        "closeup": int(min(max(closeup, 0), 4)),
        "expr": 0,
        "grain": 0.0,
        "rig": int(rig_id),
        "style": 0,
        "tier_mode": 1,
        "unsharp": 0.0,
        "yaw_offset": float(spec.yaw_deg),
    }
    if subject_index is not None:
        params["subject"] = int(subject_index)
    if age is not None:
        params["age"] = float(age)
    if extra_loft_params:
        params.update(extra_loft_params)
    undeclared = sorted(set(params) - HEAD_HERO_DECLARED_PARAMS)
    if undeclared:
        raise ValueError(f"Undeclared head_hero_v2 parameters: {undeclared}")
    return params


def make_studio_rig(
    head_center_mm: Sequence[float] = DEFAULT_LIGHT_ANCHOR_MM,
    rig_id: int = 0,
    key_roll_rad: float = 0.0,
) -> StudioRig:
    """Build Loft's studio light rig (`0 = HEYKEL`, `1 = Raking`, `2 = Overcast`)."""
    c = tuple(float(v) for v in head_center_mm)
    if rig_id == 1:
        return StudioRig(
            rig_id=1,
            name="raking",
            lights=(
                make_softbox("key", c, -75.0, 22.0, 1300.0, 950.0, 2100.0, 1.08, (1.03, 0.96, 0.88), key_roll_rad, 0.0),
                make_softbox("fill", c, 82.0, 12.0, 1750.0, 3400.0, 2200.0, 0.085, (0.84, 0.96, 1.12), 0.0, 0.0),
                make_softbox("rim", c, 125.0, 28.0, 1350.0, 300.0, 1450.0, 0.20, (1.04, 0.95, 0.86), 0.0, 52.0),
            ),
            ambient_bot=(0.018, 0.018, 0.022),
            ambient_top=(0.036, 0.044, 0.058),
        )
    if rig_id == 2:
        return StudioRig(
            rig_id=2,
            name="overcast",
            lights=(
                make_softbox("key", c, -28.0, 52.0, 1450.0, 2200.0, 2400.0, 0.82, (0.99, 0.99, 1.01), key_roll_rad, 0.0),
                make_softbox("fill", c, 68.0, 30.0, 1650.0, 3800.0, 2600.0, 0.28, (0.94, 0.98, 1.04), 0.0, 0.0),
                make_softbox("rim", c, 140.0, 36.0, 1500.0, 600.0, 1600.0, 0.12, (0.96, 0.99, 1.04), 0.0, 30.0),
            ),
            ambient_bot=(0.065, 0.066, 0.070),
            ambient_top=(0.115, 0.128, 0.148),
        )
    return StudioRig(
        rig_id=0,
        name="heykel",
        lights=(
            make_softbox("key", c, -44.0, 43.0, 1300.0, 1250.0, 2100.0, 1.0, (1.015, 0.988, 0.960), key_roll_rad, 0.0),
            make_softbox("fill", c, 87.0, 15.0, 1700.0, 3600.0, 2400.0, 0.13, (0.920, 0.975, 1.055), 0.0, 0.0),
            make_softbox("rim", c, 129.0, 27.0, 1400.0, 300.0, 1400.0, 0.14, (1.028, 0.982, 0.935), 0.0, 52.0),
        ),
        ambient_bot=(0.032, 0.028, 0.026),
        ambient_top=(0.048, 0.056, 0.068),
    )


# ---------------------------------------------------------------------------
# Deterministic 9-Camera Capture Manifest
# ---------------------------------------------------------------------------

def build_nine_cameras(
    *,
    mode: str = "measurement",
    size: Optional[Tuple[int, int]] = None,
    pivot_mm: Sequence[float] = DEFAULT_PIVOT_MM,
    dist_mm: float = DEFAULT_DIST_MM,
    focal_mm: float = PLENS_FOCAL_MM,
    sensor_h_mm: float = PLENS_SENSOR_H_MM,
    views: Sequence[ViewSpec] = DEFAULT_NINE_VIEWS,
) -> List[PortraitCamera]:
    """Construct the deterministic 9-camera rig for any subject pivot/distance."""
    if size is not None:
        w, h = int(size[0]), int(size[1])
    else:
        if mode not in RESOLUTION_MODES:
            raise ValueError(f"Unknown mode {mode!r}; expected one of {sorted(RESOLUTION_MODES)}")
        w, h = RESOLUTION_MODES[mode]
    return [
        build_portrait_camera(
            name=v.name,
            view_id=v.view_id,
            yaw_deg=v.yaw_deg,
            elevation_deg=v.elevation_deg,
            held_out=v.held_out,
            target_mm=pivot_mm,
            dist_mm=dist_mm,
            width=w,
            height=h,
            focal_mm=focal_mm,
            sensor_h_mm=sensor_h_mm,
        )
        for v in views
    ]


def canonical_json_bytes(obj: Any) -> bytes:
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), allow_nan=False).encode("utf-8")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    return sha256_bytes(Path(path).read_bytes())


def build_capture_manifest(
    hero_id: str,
    *,
    subject_description: str = "neutral subject head",
    species: str = "human",
    mode: str = "measurement",
    size: Optional[Tuple[int, int]] = None,
    pivot_mm: Optional[Sequence[float]] = None,
    light_anchor_mm: Optional[Sequence[float]] = None,
    dist_mm: Optional[float] = None,
    focal_mm: float = PLENS_FOCAL_MM,
    sensor_h_mm: float = PLENS_SENSOR_H_MM,
    rig_id: int = 0,
    scene: str = "scenes/head_hero_v2/main.loft",
    subject_index: Optional[int] = None,
    age: Optional[float] = None,
    snarl: float = 0.0,
    light_mode: Optional[int] = None,
    extra_loft_params: Optional[Mapping[str, Any]] = None,
    views: Sequence[ViewSpec] = DEFAULT_NINE_VIEWS,
) -> Dict[str, Any]:
    """Generate a deterministic 9-camera PhotoSkin++ capture manifest.

    Includes scene-accurate camera intrinsics/extrinsics, Loft 3-lamp studio rig
    metadata (anchored at `(0, 268, 66)` mm for `head_hero_v2`), and 18 paired
    Loft render job descriptors (9 beauty + 9 bald-clay) using strictly declared
    scene parameters.
    """
    lurtz = is_lurtz_scene(scene)
    if size is not None:
        w, h = int(size[0]), int(size[1])
    else:
        if mode not in RESOLUTION_MODES:
            raise ValueError(f"Unknown mode {mode!r}; expected one of {sorted(RESOLUTION_MODES)}")
        w, h = RESOLUTION_MODES[mode]

    if lurtz:
        cameras = [
            build_lurtz_camera(
                name=v.name,
                view_id=v.view_id,
                yaw_deg=v.yaw_deg,
                pitch_deg=v.elevation_deg,
                held_out=v.held_out,
                width=w,
                height=h,
                focal_mm=focal_mm,
                sensor_h_mm=sensor_h_mm,
            )
            for v in views
        ]
        resolved_pivot = lurtz_pivot_mm(0.0) if pivot_mm is None else tuple(float(v) for v in pivot_mm)
        resolved_dist = LURTZ_DIST_MM if dist_mm is None else float(dist_mm)
        resolved_light_anchor = (
            LURTZ_LIGHT_ANCHOR_MM
            if light_anchor_mm is None
            else tuple(float(v) for v in light_anchor_mm)
        )
    else:
        resolved_pivot = DEFAULT_PIVOT_MM if pivot_mm is None else tuple(float(v) for v in pivot_mm)
        resolved_dist = DEFAULT_DIST_MM if dist_mm is None else float(dist_mm)
        if light_anchor_mm is not None:
            resolved_light_anchor = tuple(float(v) for v in light_anchor_mm)
        elif resolved_pivot == DEFAULT_PIVOT_MM:
            resolved_light_anchor = DEFAULT_LIGHT_ANCHOR_MM
        else:
            resolved_light_anchor = resolved_pivot
        cameras = build_nine_cameras(
            mode=mode,
            size=(w, h),
            pivot_mm=resolved_pivot,
            dist_mm=resolved_dist,
            focal_mm=focal_mm,
            sensor_h_mm=sensor_h_mm,
            views=views,
        )

    rig = make_studio_rig(head_center_mm=resolved_light_anchor, rig_id=rig_id)
    w, h = cameras[0].width, cameras[0].height

    jobs: List[Dict[str, Any]] = []
    view_entries: List[Dict[str, Any]] = []
    seen_tuples: Dict[str, set] = {"beauty": set(), "clay": set()}
    for spec, cam in zip(views, cameras):
        cam_dict = cam.to_dict()
        cam_dict["role"] = spec.role
        if lurtz and abs(cam.elevation_deg - spec.elevation_deg) > 1e-9:
            cam_dict["requested_elevation_deg"] = float(spec.elevation_deg)
            cam_dict["pitch_clamped"] = True
        beauty_out = f"loft_beauty/{hero_id}_{spec.name}.png"
        clay_out = f"loft_clay/{hero_id}_{spec.name}.png"
        target_beauty_out = f"targets_beauty/{hero_id}_{spec.name}.png"
        target_clay_out = f"targets_clay/{hero_id}_{spec.name}.png"
        cam_dict["files"] = {
            "loft_beauty": beauty_out,
            "loft_clay": clay_out,
            "target_beauty": target_beauty_out,
            "target_clay": target_clay_out,
        }
        view_entries.append(cam_dict)

        for pass_kind, clay_flag, out_rel in (
            ("beauty", 0, beauty_out),
            ("clay", 1, clay_out),
        ):
            params = build_scene_camera_params(
                scene,
                spec,
                clay_flag,
                rig_id=rig_id,
                subject_index=subject_index,
                age=age,
                snarl=snarl,
                light_mode=light_mode,
                extra_loft_params=extra_loft_params,
            )
            param_tuple = tuple((k, params[k]) for k in sorted(params))
            if param_tuple in seen_tuples[pass_kind]:
                raise ValueError(
                    f"Duplicate declared camera parameters for {scene} ({pass_kind}): {param_tuple}"
                )
            seen_tuples[pass_kind].add(param_tuple)
            jobs.append(
                {
                    "id": f"{hero_id}_{spec.name}_{pass_kind}",
                    "kind": "photoskin_capture",
                    "pass": pass_kind,
                    "view_id": spec.view_id,
                    "view_name": spec.name,
                    "held_out": spec.held_out,
                    "out": out_rel,
                    "set": [f"{k}={params[k]}" for k in sorted(params)],
                }
            )

    manifest: Dict[str, Any] = {
        "tag": MANIFEST_TAG,
        "version": MANIFEST_VERSION,
        "hero_id": hero_id,
        "species": species,
        "subject_description": subject_description,
        "mode": mode if size is None else f"custom_{w}x{h}",
        "resolution": [w, h],
        "lens": {
            "focal_mm": float(focal_mm),
            "sensor_w_mm": float(PLENS_SENSOR_W_MM),
            "sensor_h_mm": float(sensor_h_mm),
            "pivot_mm": [float(v) for v in resolved_pivot],
            "light_anchor_mm": [float(v) for v in resolved_light_anchor],
            "dist_mm": float(resolved_dist),
            "near_mm": float(PLENS_NEAR_MM),
            "far_mm": float(PLENS_FAR_MM),
            "pivot_pitch_mm_per_px": float(cameras[0].pivot_pitch_mm_per_px),
        },
        "studio_rig": rig.to_dict(),
        "defaults": {
            "scene": scene,
            "size": f"{w}x{h}",
            "variant": "det-only",
            "precision": "f32",
            "samples": 1,
            "time": 0,
            "repeatability": True,
        },
        "counts": {
            "views": len(cameras),
            "training_views": sum(1 for c in cameras if not c.held_out),
            "held_out_views": sum(1 for c in cameras if c.held_out),
            "loft_frames": len(jobs),
            "target_images": 2 * len(cameras),
        },
        "training_view_names": [c.name for c in cameras if not c.held_out],
        "held_out_view_names": [c.name for c in cameras if c.held_out],
        "views": view_entries,
        "jobs": jobs,
    }
    manifest["manifest_sha256"] = sha256_bytes(canonical_json_bytes(manifest))
    return manifest


def save_capture_manifest(manifest: Mapping[str, Any], path: Path) -> Path:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(manifest, indent=2, allow_nan=False) + "\n", encoding="utf-8")
    return path


def load_capture_manifest(path: Path) -> Dict[str, Any]:
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    if data.get("tag") != MANIFEST_TAG:
        raise ValueError(f"Unexpected capture manifest tag: {data.get('tag')!r}")
    return data


# ---------------------------------------------------------------------------
# Hash-Cached Gemini / Nano-Banana Target-Generation Adapter
# ---------------------------------------------------------------------------

class TargetAdapterError(RuntimeError):
    """Base error for target generation and cache safety."""


class PendingBillingError(TargetAdapterError):
    """Raised when a previously submitted billable request has not been reconciled."""


class RefusedGenerationError(TargetAdapterError):
    """Raised when a provider explicitly refuses a request before billing."""


@dataclass(frozen=True)
class TargetGenerationRequest:
    """Canonical specification for one generated target image."""

    stage: str  # "beauty_target" or "clay_target"
    view_name: str
    reference_paths: Tuple[Path, ...]
    prompt: str
    model_revision: str = "gemini-nano-banana-3"
    aspect_ratio: str = "1:1"
    image_size: str = "2K"
    seed: Optional[int] = None
    extra_settings: Mapping[str, Any] = field(default_factory=dict)

    def cache_payload(self) -> Dict[str, Any]:
        ref_hashes = []
        for p in self.reference_paths:
            path = Path(p)
            if not path.is_file():
                raise FileNotFoundError(f"Missing reference image: {path}")
            ref_hashes.append(sha256_file(path))
        return {
            "schema": "photoskin_target_cache_v1",
            "stage": self.stage,
            "view_name": self.view_name,
            "model_revision": self.model_revision,
            "prompt": self.prompt,
            "aspect_ratio": self.aspect_ratio,
            "image_size": self.image_size,
            "seed": self.seed,
            "extra_settings": dict(self.extra_settings),
            "reference_sha256s": ref_hashes,
        }

    def cache_key(self) -> str:
        return sha256_bytes(canonical_json_bytes(self.cache_payload()))


@dataclass(frozen=True)
class TargetReceipt:
    """Frozen provenance receipt for a generated or replayed target image."""

    cache_key: str
    stage: str
    view_name: str
    image_path: Path
    output_sha256: str
    cache_hit: bool
    backend_name: str
    model_revision: str
    reference_sha256s: Tuple[str, ...]
    prompt_sha256: str

    def to_dict(self) -> Dict[str, Any]:
        return {
            "cache_key": self.cache_key,
            "stage": self.stage,
            "view_name": self.view_name,
            "image_path": str(self.image_path),
            "output_sha256": self.output_sha256,
            "cache_hit": bool(self.cache_hit),
            "backend_name": self.backend_name,
            "model_revision": self.model_revision,
            "reference_sha256s": list(self.reference_sha256s),
            "prompt_sha256": self.prompt_sha256,
        }


class TargetGenerationBackend(Protocol):
    """Pluggable image-generation backend protocol."""

    name: str

    def generate(self, request: TargetGenerationRequest) -> bytes:
        """Return valid encoded image bytes (PNG/JPEG/WebP)."""


def _validate_image_bytes(raw: bytes) -> None:
    if len(raw) < 12:
        raise TargetAdapterError("Generated image payload is empty or truncated.")
    is_png = raw[:8] == b"\x89PNG\r\n\x1a\n"
    is_jpeg = raw[:3] == b"\xff\xd8\xff"
    is_webp = raw[:4] == b"RIFF" and raw[8:12] == b"WEBP"
    if not (is_png or is_jpeg or is_webp):
        raise TargetAdapterError("Generated payload is not a valid PNG, JPEG, or WebP image.")


class PreGeneratedDirBackend:
    """Backend reading pre-generated beauty + bald-clay targets from a local directory."""

    name = "pregenerated_dir"

    def __init__(
        self,
        target_dir: Path,
        *,
        explicit_map: Optional[Mapping[Tuple[str, str], Path]] = None,
    ) -> None:
        self.target_dir = Path(target_dir)
        self.explicit_map = dict(explicit_map) if explicit_map else {}

    def _resolve(self, stage: str, view_name: str) -> Path:
        if (stage, view_name) in self.explicit_map:
            return Path(self.explicit_map[(stage, view_name)])
        suffix_candidates = (
            ("photo", "beauty", "target_photo", "target_beauty")
            if stage == "beauty_target"
            else ("clay", "bald_clay", "target_clay")
        )
        exts = (".png", ".webp", ".jpg", ".jpeg")
        candidates: List[Path] = []
        for sfx in suffix_candidates:
            for ext in exts:
                candidates.append(self.target_dir / f"{view_name}_{sfx}{ext}")
                candidates.append(self.target_dir / sfx / f"{view_name}{ext}")
                candidates.append(self.target_dir / f"{sfx}_{view_name}{ext}")
        for path in candidates:
            if path.is_file():
                return path
        raise RefusedGenerationError(
            f"No pre-generated image found for ({stage}, {view_name}) in {self.target_dir}"
        )

    def generate(self, request: TargetGenerationRequest) -> bytes:
        path = self._resolve(request.stage, request.view_name)
        raw = path.read_bytes()
        _validate_image_bytes(raw)
        return raw


class CliHookBackend:
    """Backend invoking an external CLI command to generate targets.

    The command template may reference `{stage}`, `{view_name}`, `{prompt}`,
    `{prompt_file}`, `{out_path}`, `{aspect_ratio}`, `{image_size}`,
    `{model_revision}`, and `{refs}` (space-joined shell-quoted reference paths).
    """

    name = "cli_hook"

    def __init__(self, command_template: str, *, timeout_s: float = 180.0) -> None:
        self.command_template = str(command_template)
        self.timeout_s = float(timeout_s)

    def generate(self, request: TargetGenerationRequest) -> bytes:
        import tempfile

        with tempfile.TemporaryDirectory(prefix="photoskin_cli_") as tmp:
            tmp_dir = Path(tmp)
            prompt_file = tmp_dir / "prompt.txt"
            out_path = tmp_dir / "output.png"
            prompt_file.write_text(request.prompt, encoding="utf-8")
            refs_joined = " ".join(shlex.quote(str(p)) for p in request.reference_paths)
            cmd = self.command_template.format(
                stage=shlex.quote(request.stage),
                view_name=shlex.quote(request.view_name),
                prompt=shlex.quote(request.prompt),
                prompt_file=shlex.quote(str(prompt_file)),
                out_path=shlex.quote(str(out_path)),
                aspect_ratio=shlex.quote(request.aspect_ratio),
                image_size=shlex.quote(request.image_size),
                model_revision=shlex.quote(request.model_revision),
                refs=refs_joined,
            )
            proc = subprocess.run(
                cmd,
                shell=True,
                capture_output=True,
                text=True,
                timeout=self.timeout_s,
                check=False,
            )
            if proc.returncode != 0:
                raise TargetAdapterError(
                    f"CLI hook failed (exit {proc.returncode}): {proc.stderr.strip()[:300]}"
                )
            if not out_path.is_file():
                raise TargetAdapterError(f"CLI hook succeeded but did not write {out_path}")
            raw = out_path.read_bytes()
            _validate_image_bytes(raw)
            return raw


class GeminiNanoBananaBackend:
    """REST API adapter matching `out/ref_study/humanoit/services/wizard.mjs:92-142`."""

    name = "gemini_nano_banana"

    def __init__(
        self,
        api_key: Optional[str] = None,
        *,
        endpoint_template: str = (
            "https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
        ),
        timeout_s: float = 120.0,
        opener: Optional[Callable[[urllib.request.Request, float], Tuple[int, bytes]]] = None,
    ) -> None:
        self.api_key = api_key if api_key is not None else os.environ.get("GEMINI_API_KEY", "")
        self.endpoint_template = endpoint_template
        self.timeout_s = float(timeout_s)
        self._opener = opener

    def generate(self, request: TargetGenerationRequest) -> bytes:
        if not self.api_key:
            raise RefusedGenerationError("Missing GEMINI_API_KEY for GeminiNanoBananaBackend.")
        if not (1 <= len(request.reference_paths) <= 14):
            raise RefusedGenerationError("Gemini Nano-Banana accepts between 1 and 14 references.")
        parts: List[Dict[str, Any]] = []
        for ref in request.reference_paths:
            raw = Path(ref).read_bytes()
            _validate_image_bytes(raw)
            mime = (
                "image/png"
                if raw[:8] == b"\x89PNG\r\n\x1a\n"
                else "image/jpeg"
                if raw[:3] == b"\xff\xd8\xff"
                else "image/webp"
            )
            parts.append(
                {"inlineData": {"mimeType": mime, "data": base64.b64encode(raw).decode("ascii")}}
            )
        parts.append({"text": request.prompt})
        gen_cfg: Dict[str, Any] = {
            "responseModalities": ["TEXT", "IMAGE"],
            "imageConfig": {
                "aspectRatio": request.aspect_ratio,
                "imageSize": request.image_size,
            },
        }
        if request.seed is not None:
            gen_cfg["seed"] = int(request.seed)
        payload = json.dumps(
            {"contents": [{"role": "user", "parts": parts}], "generationConfig": gen_cfg}
        ).encode("utf-8")
        url = self.endpoint_template.format(model=request.model_revision)
        req = urllib.request.Request(
            url,
            data=payload,
            method="POST",
            headers={"Content-Type": "application/json", "x-goog-api-key": self.api_key},
        )
        try:
            if self._opener is not None:
                status, body = self._opener(req, self.timeout_s)
            else:
                with urllib.request.urlopen(req, timeout=self.timeout_s) as resp:
                    status = int(resp.status)
                    body = resp.read()
        except urllib.error.HTTPError as exc:
            if exc.code in REFUSAL_HTTP_STATUSES:
                raise RefusedGenerationError(f"Gemini refused request (HTTP {exc.code}).") from exc
            raise TargetAdapterError(
                f"Gemini request failed (HTTP {exc.code}); reconcile before retry."
            ) from exc
        except Exception as exc:
            raise TargetAdapterError(
                "No usable reply from Gemini; reconcile previous job before retry."
            ) from exc

        if status in REFUSAL_HTTP_STATUSES:
            raise RefusedGenerationError(f"Gemini refused request (HTTP {status}).")
        if status < 200 or status >= 300:
            raise TargetAdapterError(f"Gemini returned HTTP {status}; reconcile before retry.")

        data = json.loads(body.decode("utf-8"))
        candidates = data.get("candidates") or []
        parts_out = (candidates[0].get("content") or {}).get("parts") or [] if candidates else []
        for part in parts_out:
            if part.get("thought"):
                continue
            inline = part.get("inlineData")
            if inline and isinstance(inline.get("data"), str):
                raw_out = base64.b64decode(inline["data"])
                _validate_image_bytes(raw_out)
                return raw_out
        raise TargetAdapterError("Gemini returned no image part; reconcile before retry.")


class HashCachedTargetAdapter:
    """Deterministic hash-cached target generator with billing-safe reservations."""

    def __init__(self, cache_dir: Path, backend: TargetGenerationBackend) -> None:
        self.cache_dir = Path(cache_dir)
        self.backend = backend

    def _paths(self, key: str) -> Tuple[Path, Path, Path]:
        return (
            self.cache_dir / f"{key}.img",
            self.cache_dir / f"{key}.receipt.json",
            self.cache_dir / f"{key}.pending.json",
        )

    def clear_pending(self, cache_key: str) -> bool:
        """Explicitly reconcile and clear a pending reservation after checking provider billing."""
        _, _, pending_path = self._paths(cache_key)
        if pending_path.exists():
            pending_path.unlink()
            return True
        return False

    def fetch_or_generate(self, request: TargetGenerationRequest) -> TargetReceipt:
        payload = request.cache_payload()
        key = sha256_bytes(canonical_json_bytes(payload))
        img_path, receipt_path, pending_path = self._paths(key)
        self.cache_dir.mkdir(parents=True, exist_ok=True)

        # 1. Exact cached replay with integrity verification.
        if img_path.is_file() and receipt_path.is_file():
            saved = json.loads(receipt_path.read_text(encoding="utf-8"))
            raw = img_path.read_bytes()
            actual_sha = sha256_bytes(raw)
            if actual_sha != saved.get("output_sha256"):
                raise TargetAdapterError(
                    f"Cached target integrity failure for {key}: expected {saved.get('output_sha256')}, got {actual_sha}"
                )
            return TargetReceipt(
                cache_key=key,
                stage=request.stage,
                view_name=request.view_name,
                image_path=img_path,
                output_sha256=actual_sha,
                cache_hit=True,
                backend_name=str(saved.get("backend_name", self.backend.name)),
                model_revision=request.model_revision,
                reference_sha256s=tuple(payload["reference_sha256s"]),
                prompt_sha256=sha256_bytes(request.prompt.encode("utf-8")),
            )

        # 2. Exclusive billing reservation before calling the backend (wizard.mjs once()).
        reservation = {
            "cache_key": key,
            "stage": request.stage,
            "view_name": request.view_name,
            "backend": self.backend.name,
            "created_unix_s": time.time(),
        }
        try:
            fd = os.open(str(pending_path), os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as fh:
                json.dump(reservation, fh, indent=2)
        except FileExistsError as exc:
            raise PendingBillingError(
                f"Target request {key} ({request.stage}/{request.view_name}) is already pending; "
                "reconcile billing state and call clear_pending(cache_key) before retrying."
            ) from exc

        try:
            raw = self.backend.generate(request)
            _validate_image_bytes(raw)
        except RefusedGenerationError:
            # Guaranteed unbilled refusal -> safe to remove reservation.
            pending_path.unlink(missing_ok=True)
            raise
        except Exception:
            # Uncertain billing outcome -> KEEP pending_path until reconciled.
            raise

        out_sha = sha256_bytes(raw)
        tmp_img = img_path.with_suffix(".img.tmp")
        tmp_rec = receipt_path.with_suffix(".receipt.tmp")
        tmp_img.write_bytes(raw)
        os.replace(tmp_img, img_path)

        receipt = TargetReceipt(
            cache_key=key,
            stage=request.stage,
            view_name=request.view_name,
            image_path=img_path,
            output_sha256=out_sha,
            cache_hit=False,
            backend_name=self.backend.name,
            model_revision=request.model_revision,
            reference_sha256s=tuple(payload["reference_sha256s"]),
            prompt_sha256=sha256_bytes(request.prompt.encode("utf-8")),
        )
        tmp_rec.write_text(json.dumps(receipt.to_dict(), indent=2) + "\n", encoding="utf-8")
        os.replace(tmp_rec, receipt_path)
        pending_path.unlink(missing_ok=True)
        return receipt


def build_beauty_prompt(
    subject_description: str,
    view_name: str,
    is_front: bool,
    *,
    species: str = "human",
) -> str:
    """Astra #5 §3 step 4 prompt establishing Front first, then identity-locked other views."""
    if is_front:
        return (
            f"Redraw this front-facing 85mm studio portrait of the {subject_description} ({species}) "
            "as a real unretouched photograph. Preserve the exact camera angle, framing, silhouette, "
            "pose, neutral expression, bilateral asymmetry, dark studio background, and three-lamp "
            "studio lighting from the reference render without airbrushing or beautifying."
        )
    return (
        f"Redraw the {view_name} 85mm studio portrait of the exact same {subject_description} ({species}) "
        "as a real unretouched photograph. Give Image 1 (the current-angle renderer frame) strict "
        "priority for exact camera angle, silhouette, pose, framing, background, and three-lamp studio "
        "lighting. Give Image 2 (the approved front portrait) strict priority for identity, age, skin "
        "features, and permanent anatomical details without retouching."
    )


def build_clay_prompt(
    subject_description: str,
    view_name: str,
    *,
    species: str = "human",
) -> str:
    """Astra #5 §3 step 4 paired edit turning a view's photo + Loft clay into bald neutral gray clay."""
    return (
        f"Convert the {view_name} portrait of this {subject_description} ({species}) into matte neutral "
        "gray bald clay using Image 1 (the approved target photo) for exact anatomy and Image 2 "
        "(the matching renderer clay frame) for exact camera framing, matte gray clay shading, and "
        "three-lamp studio light. Remove all hair, eyebrows, lashes, beard, skin pigment, makeup, eye "
        "reflections, and fine color texture while strictly preserving eyelids, open nostril rims, "
        "ear cartilage folds, lips, volumetric scars, teeth, tusks, horns, and surface silhouette."
    )


@dataclass
class CapturedViewPair:
    """Paired Loft renders + generated targets + provenance receipts for one camera."""

    view_name: str
    held_out: bool
    loft_beauty_path: Path
    loft_clay_path: Path
    beauty_receipt: TargetReceipt
    clay_receipt: TargetReceipt

    def to_dict(self) -> Dict[str, Any]:
        return {
            "view_name": self.view_name,
            "held_out": bool(self.held_out),
            "loft_beauty_path": str(self.loft_beauty_path),
            "loft_clay_path": str(self.loft_clay_path),
            "beauty_receipt": self.beauty_receipt.to_dict(),
            "clay_receipt": self.clay_receipt.to_dict(),
        }


def capture_paired_targets(
    manifest: Mapping[str, Any],
    render_root: Path,
    adapter: HashCachedTargetAdapter,
    *,
    model_revision: str = "gemini-nano-banana-3",
    image_size: str = "2K",
    seed: Optional[int] = None,
) -> List[CapturedViewPair]:
    """Run Astra #5 §3 step 4: Front identity first, then all 8 views, each paired with bald clay."""
    render_root = Path(render_root)
    subject_desc = str(manifest.get("subject_description", "neutral subject head"))
    species = str(manifest.get("species", "human"))
    views = list(manifest["views"])
    front_views = [v for v in views if v["name"] == "front"]
    other_views = [v for v in views if v["name"] != "front"]
    ordered = front_views + other_views

    front_target_path: Optional[Path] = None
    pairs: Dict[str, CapturedViewPair] = {}
    for v in ordered:
        vname = str(v["name"])
        loft_beauty = render_root / v["files"]["loft_beauty"]
        loft_clay = render_root / v["files"]["loft_clay"]
        is_front = vname == "front"
        beauty_refs = (loft_beauty,) if (is_front or front_target_path is None) else (loft_beauty, front_target_path)
        beauty_req = TargetGenerationRequest(
            stage="beauty_target",
            view_name=vname,
            reference_paths=beauty_refs,
            prompt=build_beauty_prompt(subject_desc, vname, is_front, species=species),
            model_revision=model_revision,
            aspect_ratio="1:1",
            image_size=image_size,
            seed=seed,
        )
        beauty_receipt = adapter.fetch_or_generate(beauty_req)
        if is_front:
            front_target_path = beauty_receipt.image_path

        clay_req = TargetGenerationRequest(
            stage="clay_target",
            view_name=vname,
            reference_paths=(beauty_receipt.image_path, loft_clay),
            prompt=build_clay_prompt(subject_desc, vname, species=species),
            model_revision=model_revision,
            aspect_ratio="1:1",
            image_size=image_size,
            seed=seed,
        )
        clay_receipt = adapter.fetch_or_generate(clay_req)
        pairs[vname] = CapturedViewPair(
            view_name=vname,
            held_out=bool(v["held_out"]),
            loft_beauty_path=loft_beauty,
            loft_clay_path=loft_clay,
            beauty_receipt=beauty_receipt,
            clay_receipt=clay_receipt,
        )

    return [pairs[str(v["name"])] for v in views]


# ---------------------------------------------------------------------------
# Robust 2D Similarity Alignment (Translation + Uniform Scale + Roll ONLY)
# ---------------------------------------------------------------------------

@dataclass(frozen=True)
class Similarity2D:
    """Strict 4-DOF proper 2D similarity: `p_ref = scale * R(roll_rad) @ p_target + t`."""

    scale: float
    roll_rad: float
    tx: float
    ty: float

    @property
    def roll_deg(self) -> float:
        return math.degrees(self.roll_rad)

    def rotation_matrix(self) -> np.ndarray:
        c, s = math.cos(self.roll_rad), math.sin(self.roll_rad)
        return np.array([[c, -s], [s, c]], dtype=np.float64)

    def linear_matrix(self) -> np.ndarray:
        return self.scale * self.rotation_matrix()

    def to_matrix_2x3(self) -> np.ndarray:
        M = np.zeros((2, 3), dtype=np.float64)
        M[:, :2] = self.linear_matrix()
        M[:, 2] = [self.tx, self.ty]
        return M

    def apply(self, pts_xy: np.ndarray) -> np.ndarray:
        pts = np.asarray(pts_xy, dtype=np.float64)
        A = self.linear_matrix()
        return pts @ A.T + np.array([self.tx, self.ty], dtype=np.float64)

    def inverse(self) -> "Similarity2D":
        if self.scale <= 1e-12:
            raise ValueError("Cannot invert degenerate similarity transform.")
        inv_s = 1.0 / self.scale
        inv_roll = -self.roll_rad
        c, s = math.cos(inv_roll), math.sin(inv_roll)
        R_inv = np.array([[c, -s], [s, c]], dtype=np.float64)
        t_inv = -inv_s * (R_inv @ np.array([self.tx, self.ty], dtype=np.float64))
        return Similarity2D(scale=inv_s, roll_rad=inv_roll, tx=float(t_inv[0]), ty=float(t_inv[1]))

    def warp_image(
        self,
        image: np.ndarray,
        output_shape: Optional[Tuple[int, int]] = None,
        *,
        order: int = 1,
        cval: float = 0.0,
    ) -> np.ndarray:
        """Apply ONLY this 4-DOF similarity transform to an image (H, W[, C]).

        Uses pixel-center convention matching `PortraitCamera.project`.
        """
        from scipy.ndimage import affine_transform

        arr = np.asarray(image)
        out_h, out_w = (arr.shape[0], arr.shape[1]) if output_shape is None else (int(output_shape[0]), int(output_shape[1]))
        inv = self.inverse()
        # Pixel center (x + 0.5, y + 0.5) in output -> (x_src + 0.5, y_src + 0.5) in input.
        # In (row=y, col=x) coordinates:
        # [x_src, y_src]^T = A_inv [x_out + 0.5, y_out + 0.5]^T + t_inv - [0.5, 0.5]^T
        A_inv = inv.linear_matrix()
        t_inv = np.array([inv.tx, inv.ty], dtype=np.float64)
        # Reorder to (y, x)
        P = np.array([[0.0, 1.0], [1.0, 0.0]], dtype=np.float64)
        M_yx = P @ A_inv @ P
        half = np.array([0.5, 0.5], dtype=np.float64)
        offset_xy = A_inv @ half + t_inv - half
        offset_yx = np.array([offset_xy[1], offset_xy[0]], dtype=np.float64)

        if arr.ndim == 2:
            return affine_transform(
                arr.astype(np.float64),
                M_yx,
                offset=offset_yx,
                output_shape=(out_h, out_w),
                order=order,
                mode="constant",
                cval=cval,
            ).astype(arr.dtype if np.issubdtype(arr.dtype, np.floating) else np.float32)

        channels = [
            affine_transform(
                arr[..., ch].astype(np.float64),
                M_yx,
                offset=offset_yx,
                output_shape=(out_h, out_w),
                order=order,
                mode="constant",
                cval=cval,
            )
            for ch in range(arr.shape[2])
        ]
        out = np.stack(channels, axis=-1)
        if np.issubdtype(arr.dtype, np.integer):
            info = np.iinfo(arr.dtype)
            return np.clip(np.rint(out), info.min, info.max).astype(arr.dtype)
        return out.astype(arr.dtype)

    def to_dict(self) -> Dict[str, float]:
        return {
            "scale": float(self.scale),
            "roll_rad": float(self.roll_rad),
            "roll_deg": float(self.roll_deg),
            "tx": float(self.tx),
            "ty": float(self.ty),
        }


@dataclass(frozen=True)
class AlignmentConfig:
    """Strict rejection thresholds for 2D similarity registration (Astra #5 §3 step 5)."""

    max_median_px: float = 1.0
    max_p95_px: float = 2.0
    max_anchor_px: Optional[float] = None
    max_scale_dev: float = 0.12
    max_roll_deg: float = 12.0
    max_shift_frac: float = 0.12
    min_anchors: int = 3
    huber_delta_px: float = 1.5
    irls_iters: int = 12
    min_chirality_area_px2: float = 16.0


@dataclass
class AlignmentReport:
    """Full audit record for one view's 2D similarity registration."""

    accepted: bool
    transform: Optional[Similarity2D]
    rejection_reasons: List[str]
    median_residual_px: float
    p95_residual_px: float
    max_residual_px: float
    proper_rms_px: float
    reflected_rms_px: float
    chirality_flip_detected: bool
    flipped_triple_fraction: float
    per_anchor_residual_px: Dict[str, float]
    used_anchors: List[str]
    excluded_anchors: List[str]

    def to_dict(self) -> Dict[str, Any]:
        return {
            "accepted": bool(self.accepted),
            "transform": None if self.transform is None else self.transform.to_dict(),
            "rejection_reasons": list(self.rejection_reasons),
            "median_residual_px": float(self.median_residual_px),
            "p95_residual_px": float(self.p95_residual_px),
            "max_residual_px": float(self.max_residual_px),
            "proper_rms_px": float(self.proper_rms_px),
            "reflected_rms_px": float(self.reflected_rms_px),
            "chirality_flip_detected": bool(self.chirality_flip_detected),
            "flipped_triple_fraction": float(self.flipped_triple_fraction),
            "per_anchor_residual_px": {k: float(v) for k, v in self.per_anchor_residual_px.items()},
            "used_anchors": list(self.used_anchors),
            "excluded_anchors": list(self.excluded_anchors),
        }


def _weighted_similarity_2d(
    src: np.ndarray,
    dst: np.ndarray,
    weights: np.ndarray,
    *,
    allow_reflection: bool = False,
) -> Tuple[np.ndarray, np.ndarray, float, float]:
    """Closed-form weighted Umeyama 2D similarity minimizing sum w_i ||A src_i + t - dst_i||^2."""
    w = np.asarray(weights, dtype=np.float64)
    w_sum = float(np.sum(w))
    if w_sum <= 1e-12:
        raise ValueError("Total anchor weight must be positive.")
    wn = w / w_sum
    mu_s = np.sum(wn[:, None] * src, axis=0)
    mu_d = np.sum(wn[:, None] * dst, axis=0)
    xs = src - mu_s
    xd = dst - mu_d
    var_s = float(np.sum(wn * np.sum(xs * xs, axis=1)))
    if var_s <= 1e-12:
        raise ValueError("Degenerate source anchor configuration (zero variance).")
    cov = (xd * wn[:, None]).T @ xs  # 2x2
    U, S, Vt = np.linalg.svd(cov)
    d_sign = np.linalg.det(U @ Vt)
    D = np.eye(2, dtype=np.float64)
    if allow_reflection:
        # Force improper (reflection, det = -1) when allow_reflection=True.
        if d_sign > 0.0:
            D[1, 1] = -1.0
    else:
        # Force proper rotation (det = +1).
        if d_sign < 0.0:
            D[1, 1] = -1.0
    R = U @ D @ Vt
    scale = float(np.trace(np.diag(S) @ D) / var_s)
    scale = max(scale, 1e-9)
    A = scale * R
    t = mu_d - A @ mu_s
    roll_rad = math.atan2(R[1, 0], R[0, 0]) if not allow_reflection else 0.0
    return A, t, scale, roll_rad


def _chirality_flip_fraction(
    src: np.ndarray,
    dst: np.ndarray,
    min_area_px2: float,
) -> Tuple[float, int]:
    """Fraction of well-conditioned anchor triples whose 2D signed orientation reverses."""
    n = len(src)
    if n < 3:
        return 0.0, 0
    flipped = 0
    total = 0
    for i, j, k in itertools.combinations(range(n), 3):
        a_src = (src[j, 0] - src[i, 0]) * (src[k, 1] - src[i, 1]) - (src[j, 1] - src[i, 1]) * (src[k, 0] - src[i, 0])
        a_dst = (dst[j, 0] - dst[i, 0]) * (dst[k, 1] - dst[i, 1]) - (dst[j, 1] - dst[i, 1]) * (dst[k, 0] - dst[i, 0])
        if abs(a_src) < min_area_px2 or abs(a_dst) < min_area_px2:
            continue
        total += 1
        if a_src * a_dst < 0.0:
            flipped += 1
    if total == 0:
        return 0.0, 0
    return float(flipped) / float(total), total


def fit_similarity_2d(
    target_anchors: Mapping[str, Sequence[float]],
    ref_anchors: Mapping[str, Sequence[float]],
    *,
    exclude_anchors: Iterable[str] = (),
    anchor_weights: Optional[Mapping[str, float]] = None,
    config: Optional[AlignmentConfig] = None,
    image_size: Optional[Tuple[int, int]] = None,
) -> AlignmentReport:
    """Fit a robust 4-DOF 2D similarity mapping `target_anchors -> ref_anchors`.

    Strictly enforces:
      - Proper 2D similarity ONLY (uniform scale + roll + translation; NEVER dense warp).
      - Exclusion of any feature currently being scored (`exclude_anchors`).
      - Rejection of left/right flips (chirality inversion or reflection advantage).
      - Rejection of >2 px p95 (or >1 px median) anchor residuals.
    """
    cfg = AlignmentConfig() if config is None else config
    excluded_set = set(exclude_anchors)
    shared = sorted(k for k in target_anchors.keys() if k in ref_anchors)
    used_names = [k for k in shared if k not in excluded_set]
    excluded_names = [k for k in shared if k in excluded_set]

    if len(used_names) < cfg.min_anchors:
        return AlignmentReport(
            accepted=False,
            transform=None,
            rejection_reasons=[f"insufficient_anchors:{len(used_names)}<{cfg.min_anchors}"],
            median_residual_px=float("inf"),
            p95_residual_px=float("inf"),
            max_residual_px=float("inf"),
            proper_rms_px=float("inf"),
            reflected_rms_px=float("inf"),
            chirality_flip_detected=False,
            flipped_triple_fraction=0.0,
            per_anchor_residual_px={},
            used_anchors=used_names,
            excluded_anchors=excluded_names,
        )

    src = np.array([[float(target_anchors[k][0]), float(target_anchors[k][1])] for k in used_names], dtype=np.float64)
    dst = np.array([[float(ref_anchors[k][0]), float(ref_anchors[k][1])] for k in used_names], dtype=np.float64)
    if not (np.all(np.isfinite(src)) and np.all(np.isfinite(dst))):
        return AlignmentReport(
            accepted=False,
            transform=None,
            rejection_reasons=["non_finite_anchors"],
            median_residual_px=float("inf"),
            p95_residual_px=float("inf"),
            max_residual_px=float("inf"),
            proper_rms_px=float("inf"),
            reflected_rms_px=float("inf"),
            chirality_flip_detected=False,
            flipped_triple_fraction=0.0,
            per_anchor_residual_px={},
            used_anchors=used_names,
            excluded_anchors=excluded_names,
        )

    base_w = np.array(
        [1.0 if anchor_weights is None else max(0.0, float(anchor_weights.get(k, 1.0))) for k in used_names],
        dtype=np.float64,
    )

    # 1. Chirality / left-right flip detection before accepting any proper fit.
    flip_frac, n_triples = _chirality_flip_fraction(src, dst, cfg.min_chirality_area_px2)

    try:
        # Robust Huber IRLS for proper 2D similarity (det = +1).
        w = base_w.copy()
        A_prop, t_prop, scale, roll_rad = _weighted_similarity_2d(src, dst, w, allow_reflection=False)
        for _ in range(cfg.irls_iters):
            pred = src @ A_prop.T + t_prop
            err = np.linalg.norm(pred - dst, axis=1)
            huber = np.where(err <= cfg.huber_delta_px, 1.0, cfg.huber_delta_px / np.maximum(err, 1e-12))
            w = base_w * huber
            A_prop, t_prop, scale, roll_rad = _weighted_similarity_2d(src, dst, w, allow_reflection=False)

        # Compare against improper reflection fit (det = -1) to catch mirror flips.
        A_ref, t_ref, _, _ = _weighted_similarity_2d(src, dst, base_w, allow_reflection=True)
    except ValueError as exc:
        return AlignmentReport(
            accepted=False,
            transform=None,
            rejection_reasons=[f"degenerate_anchors:{exc}"],
            median_residual_px=float("inf"),
            p95_residual_px=float("inf"),
            max_residual_px=float("inf"),
            proper_rms_px=float("inf"),
            reflected_rms_px=float("inf"),
            chirality_flip_detected=False,
            flipped_triple_fraction=flip_frac,
            per_anchor_residual_px={},
            used_anchors=used_names,
            excluded_anchors=excluded_names,
        )

    transform = Similarity2D(scale=scale, roll_rad=roll_rad, tx=float(t_prop[0]), ty=float(t_prop[1]))
    res_prop = np.linalg.norm(transform.apply(src) - dst, axis=1)
    res_ref = np.linalg.norm((src @ A_ref.T + t_ref) - dst, axis=1)

    proper_rms = float(np.sqrt(np.mean(res_prop * res_prop)))
    reflected_rms = float(np.sqrt(np.mean(res_ref * res_ref)))
    median_px = float(np.median(res_prop))
    p95_px = float(np.percentile(res_prop, 95.0))
    max_px = float(np.max(res_prop))

    # Left/right flip if majority of non-degenerate triples invert orientation OR
    # a reflection achieves dramatically better fit when proper fit fails.
    chirality_flip = (n_triples > 0 and flip_frac > 0.5) or (
        proper_rms > cfg.max_p95_px and reflected_rms < 0.5 * proper_rms
    )

    reasons: List[str] = []
    if chirality_flip:
        reasons.append("left_right_flip")
    if p95_px > cfg.max_p95_px:
        reasons.append(f"anchor_p95_exceeded:{p95_px:.3f}>{cfg.max_p95_px:.3f}")
    if median_px > cfg.max_median_px:
        reasons.append(f"anchor_median_exceeded:{median_px:.3f}>{cfg.max_median_px:.3f}")
    if cfg.max_anchor_px is not None and max_px > cfg.max_anchor_px:
        reasons.append(f"anchor_max_exceeded:{max_px:.3f}>{cfg.max_anchor_px:.3f}")
    if abs(scale - 1.0) > cfg.max_scale_dev:
        reasons.append(f"scale_drift:{scale:.4f}")
    if abs(transform.roll_deg) > cfg.max_roll_deg:
        reasons.append(f"roll_drift:{transform.roll_deg:.3f}deg")
    if image_size is not None:
        diag = math.hypot(float(image_size[0]), float(image_size[1]))
        # Measure translation at the image center (independent of rotation pivot at origin).
        center = np.array([[0.5 * image_size[0], 0.5 * image_size[1]]], dtype=np.float64)
        shift_px = float(np.linalg.norm(transform.apply(center)[0] - center[0]))
        if shift_px > cfg.max_shift_frac * diag:
            reasons.append(f"shift_drift:{shift_px:.2f}px")

    per_anchor = {k: float(v) for k, v in zip(used_names, res_prop)}
    # Also report residuals on excluded anchors (for diagnostic transparency only; never fitted).
    for k in excluded_names:
        pt_t = np.array([[float(target_anchors[k][0]), float(target_anchors[k][1])]], dtype=np.float64)
        pt_r = np.array([float(ref_anchors[k][0]), float(ref_anchors[k][1])], dtype=np.float64)
        per_anchor[k] = float(np.linalg.norm(transform.apply(pt_t)[0] - pt_r))

    return AlignmentReport(
        accepted=(len(reasons) == 0),
        transform=transform,
        rejection_reasons=reasons,
        median_residual_px=median_px,
        p95_residual_px=p95_px,
        max_residual_px=max_px,
        proper_rms_px=proper_rms,
        reflected_rms_px=reflected_rms,
        chirality_flip_detected=chirality_flip,
        flipped_triple_fraction=flip_frac,
        per_anchor_residual_px=per_anchor,
        used_anchors=used_names,
        excluded_anchors=excluded_names,
    )


def validate_paired_alignment(
    beauty_report: AlignmentReport,
    clay_report: AlignmentReport,
    reference_anchors: Mapping[str, Sequence[float]],
    *,
    max_paired_disagreement_px: float = 2.0,
) -> Tuple[bool, List[str]]:
    """Verify beauty target and bald-clay target agree rigidly (Astra #5 §3 step 5)."""
    reasons: List[str] = []
    if not beauty_report.accepted:
        reasons.extend([f"beauty:{r}" for r in beauty_report.rejection_reasons])
    if not clay_report.accepted:
        reasons.extend([f"clay:{r}" for r in clay_report.rejection_reasons])
    if beauty_report.transform is None or clay_report.transform is None:
        return False, reasons

    pts = np.array([[float(v[0]), float(v[1])] for v in reference_anchors.values()], dtype=np.float64)
    if len(pts) > 0:
        b_inv = beauty_report.transform.inverse().apply(pts)
        c_inv = clay_report.transform.inverse().apply(pts)
        # Map clay anchors back through clay->ref and check relative drift against beauty->ref.
        drift = np.linalg.norm(beauty_report.transform.apply(c_inv) - pts, axis=1)
        p95_drift = float(np.percentile(drift, 95.0))
        if p95_drift > max_paired_disagreement_px:
            reasons.append(f"paired_beauty_clay_drift:{p95_drift:.3f}>{max_paired_disagreement_px:.3f}")
    return len(reasons) == 0, reasons


# ---------------------------------------------------------------------------
# Multi-View 3D Semantic Anchor Triangulation & Uncertainty Gate (Astra #5 §3A)
# ---------------------------------------------------------------------------

@dataclass(frozen=True)
class TriangulatedAnchor:
    """3D triangulated semantic anchor with parallax & propagated uncertainty checks."""

    verified: bool
    position_mm: Optional[np.ndarray]
    max_ray_separation_deg: float
    num_observations: int
    reprojection_rms_px: float
    uncertainty_upper_mm: float
    reason: str


def triangulate_anchor_3d(
    observations_px: Mapping[str, Sequence[float]],
    cameras: Mapping[str, PortraitCamera],
    *,
    pixel_sigma_px: float = 0.75,
    min_ray_separation_deg: float = 15.0,
    min_views: int = 2,
    max_uncertainty_mm: float = 0.5,
) -> TriangulatedAnchor:
    """Triangulate a 3D anchor from >=2 calibrated views with >=15 deg parallax.

    Returns `verified=False` if ray separation or view count is insufficient (Astra #5 §3A:
    "Insufficient support is unverified. A 2D match cannot certify hidden depth.").
    """
    usable = [v for v in sorted(observations_px.keys()) if v in cameras]
    if len(usable) < min_views:
        return TriangulatedAnchor(
            verified=False,
            position_mm=None,
            max_ray_separation_deg=0.0,
            num_observations=len(usable),
            reprojection_rms_px=float("inf"),
            uncertainty_upper_mm=float("inf"),
            reason=f"insufficient_views:{len(usable)}<{min_views}",
        )

    origins = []
    dirs = []
    for v in usable:
        cam = cameras[v]
        pt = np.asarray(observations_px[v], dtype=np.float64).reshape(1, 2)
        origins.append(cam.eye_mm)
        dirs.append(cam.pixel_rays(pt)[0])
    origins_arr = np.stack(origins, axis=0)
    dirs_arr = np.stack(dirs, axis=0)

    # Check maximum pairwise ray separation angle.
    max_sep = 0.0
    for i, j in itertools.combinations(range(len(usable)), 2):
        cos_a = float(np.clip(np.dot(dirs_arr[i], dirs_arr[j]), -1.0, 1.0))
        sep = math.degrees(math.acos(cos_a))
        if sep > max_sep:
            max_sep = sep

    if max_sep < min_ray_separation_deg:
        return TriangulatedAnchor(
            verified=False,
            position_mm=None,
            max_ray_separation_deg=max_sep,
            num_observations=len(usable),
            reprojection_rms_px=float("inf"),
            uncertainty_upper_mm=float("inf"),
            reason=f"insufficient_parallax:{max_sep:.2f}<{min_ray_separation_deg:.2f}",
        )

    # Linear ray-intersection initialization: minimize sum ||(I - d d^T)(X - o)||^2.
    A = np.zeros((3, 3), dtype=np.float64)
    b = np.zeros(3, dtype=np.float64)
    I3 = np.eye(3, dtype=np.float64)
    for o, d in zip(origins_arr, dirs_arr):
        P = I3 - np.outer(d, d)
        A += P
        b += P @ o
    if np.linalg.cond(A) > 1e10:
        return TriangulatedAnchor(
            verified=False,
            position_mm=None,
            max_ray_separation_deg=max_sep,
            num_observations=len(usable),
            reprojection_rms_px=float("inf"),
            uncertainty_upper_mm=float("inf"),
            reason="singular_triangulation",
        )
    X = np.linalg.solve(A, b)

    # 5 Gauss-Newton refinements in exact pixel reprojection space + covariance propagation.
    J_rows = []
    for _ in range(5):
        J_rows = []
        r_rows = []
        for v in usable:
            cam = cameras[v]
            pred, _ = cam.project(X[None, :])
            obs = np.asarray(observations_px[v], dtype=np.float64)
            J_rows.append(cam.projection_jacobian(X[None, :])[0])
            r_rows.append(pred[0] - obs)
        J = np.vstack(J_rows)
        r = np.concatenate(r_rows)
        H = J.T @ J + 1e-12 * I3
        dx = -np.linalg.solve(H, J.T @ r)
        X = X + dx
        if float(np.linalg.norm(dx)) < 1e-8:
            break

    J = np.vstack([cameras[v].projection_jacobian(X[None, :])[0] for v in usable])
    r = np.concatenate(
        [cameras[v].project(X[None, :])[0][0] - np.asarray(observations_px[v], dtype=np.float64) for v in usable]
    )
    reproj_rms = float(np.sqrt(np.mean(r * r)))
    # Propagated 3D covariance from pixel noise sigma: Cov(X) = sigma^2 * (J^T J)^-1.
    cov_x = (pixel_sigma_px * pixel_sigma_px) * np.linalg.inv(J.T @ J + 1e-12 * I3)
    eigvals = np.linalg.eigvalsh(cov_x)
    # Conservative 95% (2-sigma) worst-axis uncertainty bound in mm.
    unc_mm = float(2.0 * math.sqrt(max(float(np.max(eigvals)), 0.0)))
    ok = unc_mm <= max_uncertainty_mm
    return TriangulatedAnchor(
        verified=ok,
        position_mm=X,
        max_ray_separation_deg=max_sep,
        num_observations=len(usable),
        reprojection_rms_px=reproj_rms,
        uncertainty_upper_mm=unc_mm,
        reason="ok" if ok else f"uncertainty_exceeded:{unc_mm:.4f}>{max_uncertainty_mm:.4f}",
    )


# ---------------------------------------------------------------------------
# CLI Entrypoint
# ---------------------------------------------------------------------------

def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Loft PhotoSkin++ 9-camera capture manifest & registration tool.")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_man = sub.add_parser("manifest", help="Generate a deterministic 9-camera capture manifest JSON.")
    p_man.add_argument("--hero-id", required=True)
    p_man.add_argument("--description", default="neutral subject head")
    p_man.add_argument("--species", default="human")
    p_man.add_argument("--mode", choices=sorted(RESOLUTION_MODES), default="measurement")
    p_man.add_argument("--pivot-mm", type=float, nargs=3, default=None)
    p_man.add_argument("--light-anchor-mm", type=float, nargs=3, default=None)
    p_man.add_argument("--dist-mm", type=float, default=None)
    p_man.add_argument("--scene", default="scenes/head_hero_v2/main.loft")
    p_man.add_argument("--rig-id", type=int, default=0)
    p_man.add_argument("--out", type=Path, required=True)

    p_align = sub.add_parser("align", help="Run strict 2D similarity alignment from JSON anchor maps.")
    p_align.add_argument("--target-anchors", type=Path, required=True)
    p_align.add_argument("--ref-anchors", type=Path, required=True)
    p_align.add_argument("--exclude", nargs="*", default=[])
    p_align.add_argument("--max-p95-px", type=float, default=2.0)
    p_align.add_argument("--max-median-px", type=float, default=1.0)

    args = parser.parse_args(argv)
    if args.cmd == "manifest":
        manifest = build_capture_manifest(
            args.hero_id,
            subject_description=args.description,
            species=args.species,
            mode=args.mode,
            pivot_mm=args.pivot_mm,
            light_anchor_mm=args.light_anchor_mm,
            dist_mm=args.dist_mm,
            scene=args.scene,
            rig_id=args.rig_id,
        )
        save_capture_manifest(manifest, args.out)
        print(json.dumps({"out": str(args.out), "manifest_sha256": manifest["manifest_sha256"], "counts": manifest["counts"]}, indent=2))
        return 0

    if args.cmd == "align":
        tgt = json.loads(args.target_anchors.read_text(encoding="utf-8"))
        ref = json.loads(args.ref_anchors.read_text(encoding="utf-8"))
        rep = fit_similarity_2d(
            tgt,
            ref,
            exclude_anchors=args.exclude,
            config=AlignmentConfig(max_median_px=args.max_median_px, max_p95_px=args.max_p95_px),
        )
        print(json.dumps(rep.to_dict(), indent=2))
        return 0 if rep.accepted else 2

    return 1


if __name__ == "__main__":
    raise SystemExit(main())

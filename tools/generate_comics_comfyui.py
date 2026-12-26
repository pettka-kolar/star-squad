#!/usr/bin/env python3
"""
Reusable Local ComfyUI 4-Panel Comic Strip Generator & Compositor for Project Star Squad.

Generates 4 distinct sequential widescreen panels (Setup -> Action -> Climax -> Reaction)
per comic via local ComfyUI (/api/* endpoints) and stitches them into a razor-sharp
1344x768 2x2 comic page PNG with #101928 ink borders and #DCE9F5 comic gutters.

Also maintains assets/comics/comic_manifest.json with exact panel pixel rects so Godot 4
(ChallengeComicModal) can progressively reveal Panel 1 -> 2 -> 3 -> 4 via AtlasTexture.

Dependencies: Python stdlib + Pillow (PIL).
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
import mimetypes
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path
from typing import Any

try:
    from PIL import Image, ImageDraw
except ImportError as exc:  # pragma: no cover
    print(f"[ERROR] Pillow is required ({exc}). Install via: pip install pillow")
    raise SystemExit(1)

ROOT_DIR = Path(__file__).resolve().parent.parent
COMFY_DIR = ROOT_DIR / "tools" / "comfyui"
PROMPTS_PATH = ROOT_DIR / "data" / "comic_prompts.json"
CHALLENGES_PATH = ROOT_DIR / "data" / "challenges.json"
COMICS_DIR = ROOT_DIR / "assets" / "comics"
MANIFEST_PATH = COMICS_DIR / "comic_manifest.json"
DEFAULT_COMFY_URL = os.environ.get("COMFYUI_URL", "http://127.0.0.1:8188")

if str(COMFY_DIR) not in sys.path:
    sys.path.insert(0, str(COMFY_DIR))

from lifecycle import OnDemandComfyUI, load_lifecycle_settings  # noqa: E402

# 2x2 Comic Page Geometry (1344 x 768 exact)
PAGE_W = 1344
PAGE_H = 768
MARGIN = 16
GUTTER = 16
PANEL_W = (PAGE_W - 2 * MARGIN - GUTTER) // 2  # 648
PANEL_H = (PAGE_H - 2 * MARGIN - GUTTER) // 2  # 360
BORDER_PX = 8
GUTTER_COLOR = (220, 233, 245)  # #DCE9F5 pale cyan-cream comic paper
INK_COLOR = (16, 25, 40)        # #101928 dark-navy comic ink

PANEL_RECTS: list[list[int]] = [
    [MARGIN, MARGIN, PANEL_W, PANEL_H],
    [MARGIN + PANEL_W + GUTTER, MARGIN, PANEL_W, PANEL_H],
    [MARGIN, MARGIN + PANEL_H + GUTTER, PANEL_W, PANEL_H],
    [MARGIN + PANEL_W + GUTTER, MARGIN + PANEL_H + GUTTER, PANEL_W, PANEL_H],
]

GEN_W = 768
GEN_H = 448

MATRIX_STYLE_SUFFIX = (
    "vibrant Saturday-morning 90s sci-fi cartoon comic illustration, "
    "bold dark ink outlines, crisp cel-shading, glossy highlights, "
    "expressive kid-friendly cartoon style, single full-bleed widescreen action frame"
)


# ------------------------------------------------------------------------------
# ComfyUI HTTP Client (/api/* endpoints)
# ------------------------------------------------------------------------------

class ComfyComicClient:
    def __init__(self, base_url: str, timeout: int = 180) -> None:
        self.base_url = base_url.rstrip("/")
        self.timeout = timeout
        self.client_id = f"starsquad-comics-{uuid.uuid4().hex[:8]}"

    def _get_json(self, path: str) -> Any:
        req = urllib.request.Request(f"{self.base_url}{path}", method="GET")
        with urllib.request.urlopen(req, timeout=self.timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))

    def _post_json(self, path: str, payload: dict[str, Any]) -> Any:
        body = json.dumps(payload).encode("utf-8")
        req = urllib.request.Request(
            f"{self.base_url}{path}",
            data=body,
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=self.timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))

    def _has_node(self, node_name: str) -> bool:
        try:
            info = self._get_json(f"/api/object_info/{urllib.parse.quote(node_name)}")
            return isinstance(info, dict) and node_name in info
        except Exception:
            return False

    def probe(self) -> dict[str, Any]:
        stats = self._get_json("/api/system_stats")
        ckpt_info = self._get_json("/api/object_info/CheckpointLoaderSimple")
        ckpts: list[str] = []
        try:
            ckpts = list(ckpt_info["CheckpointLoaderSimple"]["input"]["required"]["ckpt_name"][0])
        except Exception:
            ckpts = []
        has_ipa = self._has_node("IPAdapterUnifiedLoader") and self._has_node("IPAdapterAdvanced")
        has_lora = self._has_node("LoraLoader")
        return {
            "version": stats.get("system", {}).get("comfyui_version", "unknown"),
            "devices": stats.get("devices", []),
            "checkpoints": ckpts,
            "has_ipadapter": has_ipa,
            "has_lora": has_lora,
        }

    def upload_image(self, local_path: Path) -> str:
        boundary = f"----StarSquad{uuid.uuid4().hex}"
        mime = mimetypes.guess_type(local_path.name)[0] or "image/png"
        data = local_path.read_bytes()
        parts = [
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="image"; filename="{local_path.name}"\r\n'
            f"Content-Type: {mime}\r\n\r\n".encode("utf-8"),
            data,
            f"\r\n--{boundary}\r\n"
            'Content-Disposition: form-data; name="overwrite"\r\n\r\ntrue\r\n'
            f"--{boundary}--\r\n".encode("utf-8"),
        ]
        body = b"".join(parts)
        req = urllib.request.Request(
            f"{self.base_url}/api/upload/image",
            data=body,
            headers={"Content-Type": f"multipart/form-data; boundary={boundary}"},
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=self.timeout) as resp:
            result = json.loads(resp.read().decode("utf-8"))
        return str(result.get("name", local_path.name))

    def queue_and_fetch(self, workflow: dict[str, Any]) -> bytes:
        res = self._post_json("/api/prompt", {"prompt": workflow, "client_id": self.client_id})
        prompt_id = str(res["prompt_id"])
        deadline = time.monotonic() + self.timeout
        while time.monotonic() < deadline:
            hist = self._get_json(f"/api/history/{prompt_id}")
            if prompt_id in hist:
                entry = hist[prompt_id]
                status = entry.get("status", {})
                if status.get("status_str") == "error":
                    raise RuntimeError(f"ComfyUI execution error: {status.get('messages', [])}")
                outputs = entry.get("outputs", {})
                for node_out in outputs.values():
                    images = node_out.get("images", [])
                    if images:
                        img_meta = images[0]
                        qs = urllib.parse.urlencode({
                            "filename": img_meta["filename"],
                            "subfolder": img_meta.get("subfolder", ""),
                            "type": img_meta.get("type", "output"),
                        })
                        with urllib.request.urlopen(f"{self.base_url}/api/view?{qs}", timeout=self.timeout) as img_resp:
                            return img_resp.read()
                raise RuntimeError("ComfyUI finished without returning an image.")
            time.sleep(0.5)
        raise TimeoutError(f"Timed out waiting for ComfyUI prompt {prompt_id}")


# ------------------------------------------------------------------------------
# Workflow Builders
# ------------------------------------------------------------------------------

def pick_checkpoint(checkpoints: list[str], requested: str | None) -> str:
    if requested:
        return requested
    if not checkpoints:
        raise RuntimeError("No SDXL checkpoints found in ComfyUI.")
    for pref in ("DreamShaperXL_Turbo", "XL", "xl"):
        for c in checkpoints:
            if pref in c:
                return c
    return checkpoints[0]


def is_turbo_checkpoint(ckpt_name: str) -> bool:
    low = ckpt_name.lower()
    return ("turbo" in low) or ("lightning" in low) or ("lcm" in low)


def build_panel_workflow(
    checkpoint: str,
    positive: str,
    negative: str,
    seed: int,
    filename_prefix: str,
    use_ipadapter: bool,
    style_ref_name: str,
    ipadapter_weight: float = 0.42,
    custom_template: dict[str, Any] | None = None,
) -> dict[str, Any]:
    if custom_template is not None:
        raw = json.dumps(custom_template)
        tokens = {
            "__CHECKPOINT__": checkpoint,
            "__POSITIVE__": positive,
            "__NEGATIVE__": negative,
            "__WIDTH__": str(GEN_W),
            "__HEIGHT__": str(GEN_H),
            "__SEED__": str(int(seed)),
            "__STYLE_REF__": style_ref_name,
            "__PREFIX__": filename_prefix,
        }
        wf = json.loads(raw)
        def _sub(o: Any) -> Any:
            if isinstance(o, dict):
                return {k: _sub(v) for k, v in o.items()}
            if isinstance(o, list):
                return [_sub(v) for v in o]
            if isinstance(o, str):
                if o == "__WIDTH__":
                    return GEN_W
                if o == "__HEIGHT__":
                    return GEN_H
                if o == "__SEED__":
                    return int(seed)
                return tokens.get(o, o)
            return o
        return _sub(wf)

    turbo = is_turbo_checkpoint(checkpoint)
    steps = 8 if turbo else 24
    cfg = 2.0 if turbo else 6.0
    sampler = "dpmpp_sde" if turbo else "dpmpp_2m"

    wf: dict[str, Any] = {
        "4": {
            "class_type": "CheckpointLoaderSimple",
            "inputs": {"ckpt_name": checkpoint},
        },
        "5": {
            "class_type": "EmptyLatentImage",
            "inputs": {"width": GEN_W, "height": GEN_H, "batch_size": 1},
        },
        "6": {
            "class_type": "CLIPTextEncode",
            "inputs": {"text": positive, "clip": ["4", 1]},
        },
        "7": {
            "class_type": "CLIPTextEncode",
            "inputs": {"text": negative, "clip": ["4", 1]},
        },
        "8": {
            "class_type": "VAEDecode",
            "inputs": {"samples": ["3", 0], "vae": ["4", 2]},
        },
        "9": {
            "class_type": "SaveImage",
            "inputs": {"filename_prefix": filename_prefix, "images": ["8", 0]},
        },
    }

    model_ref: list[Any] = ["4", 0]
    if use_ipadapter:
        wf["10"] = {
            "class_type": "LoadImage",
            "inputs": {"image": style_ref_name, "upload": "image"},
        }
        wf["11"] = {
            "class_type": "IPAdapterUnifiedLoader",
            "inputs": {"model": ["4", 0], "preset": "PLUS (high strength)"},
        }
        wf["12"] = {
            "class_type": "IPAdapterAdvanced",
            "inputs": {
                "model": ["11", 0],
                "ipadapter": ["11", 1],
                "image": ["10", 0],
                "weight": float(ipadapter_weight),
                "weight_type": "style transfer",
                "combine_embeds": "concat",
                "start_at": 0.0,
                "end_at": 1.0,
                "embeds_scaling": "V only",
            },
        }
        model_ref = ["12", 0]

    wf["3"] = {
        "class_type": "KSampler",
        "inputs": {
            "seed": int(seed),
            "steps": steps,
            "cfg": cfg,
            "sampler_name": sampler,
            "scheduler": "karras",
            "denoise": 1.0,
            "model": model_ref,
            "positive": ["6", 0],
            "negative": ["7", 0],
            "latent_image": ["5", 0],
        },
    }
    return wf


# ------------------------------------------------------------------------------
# 2x2 Comic Page Compositor
# ------------------------------------------------------------------------------

def _crop_and_fit(img: Image.Image, target_w: int, target_h: int) -> Image.Image:
    rgb = img.convert("RGB")
    src_w, src_h = rgb.size
    target_ratio = target_w / target_h
    src_ratio = src_w / src_h
    if src_ratio > target_ratio:
        new_w = int(round(src_h * target_ratio))
        left = max(0, (src_w - new_w) // 2)
        rgb = rgb.crop((left, 0, left + new_w, src_h))
    elif src_ratio < target_ratio:
        new_h = int(round(src_w / target_ratio))
        top = max(0, (src_h - new_h) // 2)
        rgb = rgb.crop((0, top, src_w, top + new_h))
    return rgb.resize((target_w, target_h), Image.Resampling.LANCZOS)


def stitch_four_panel_page(panel_bytes: list[bytes]) -> Image.Image:
    assert len(panel_bytes) == 4, f"Expected 4 panels, got {len(panel_bytes)}"
    page = Image.new("RGB", (PAGE_W, PAGE_H), GUTTER_COLOR)
    draw = ImageDraw.Draw(page)
    for idx, raw in enumerate(panel_bytes):
        x, y, w, h = PANEL_RECTS[idx]
        p_img = _crop_and_fit(Image.open(io.BytesIO(raw)), w, h)
        page.paste(p_img, (x, y))
        # Crisp #101928 comic border drawn cleanly inside panel perimeter
        for b in range(BORDER_PX):
            draw.rectangle([x + b, y + b, x + w - 1 - b, y + h - 1 - b], outline=INK_COLOR)
    return page


# ------------------------------------------------------------------------------
# Catalog & Manifest Management
# ------------------------------------------------------------------------------

def _sha256_job(style_prefix: str, negative: str, continuity: str, panels: list[str]) -> str:
    payload = json.dumps(
        {
            "style_prefix": style_prefix,
            "negative": negative,
            "continuity": continuity,
            "panels": panels,
        },
        sort_keys=True,
    ).encode("utf-8")
    return hashlib.sha256(payload).hexdigest()


def _build_override_jobs(challenges_doc: dict[str, Any]) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    for idx, ch in enumerate(challenges_doc.get("challenges", [])):
        cid = str(ch["id"])
        name = str(ch.get("name", cid))
        desc = str(ch.get("description", ""))
        base_seed = 9000 + idx * 20
        out.append({
            "id": f"{cid}_success",
            "output": f"assets/comics/overrides/{cid}_success.png",
            "base_seed": base_seed,
            "continuity": f"Star Squad hero overcoming {name}: {desc}",
            "panels": [
                f"wide setup shot: hero confronts {name} in vibrant sci-fi setting",
                f"dynamic action shot: hero unleashes clever tactical move against {name}",
                f"climax shot: bright golden-cyan flash disables {name} cleanly with cartoon sparks",
                f"cheerful victory reaction shot: smiling hero strikes confident triumphant pose",
            ],
        })
        out.append({
            "id": f"{cid}_fail",
            "output": f"assets/comics/overrides/{cid}_fail.png",
            "base_seed": base_seed + 10,
            "continuity": f"Star Squad hero stumbling briefly against {name}: {desc}",
            "panels": [
                f"wide setup shot: determined hero rushes toward {name}",
                f"surprise twist shot: {name} bursts with bright pink comic sparks deflecting the attempt",
                f"impact shot: goofy cartoon knockback pushes startled hero backward with dust puffs",
                f"recovery reaction shot: hero regains balance determinedly ready to try again",
            ],
        })
    return out


SKILL_STYLES: tuple[str, ...] = ("combat", "sniper", "agile", "tech", "diplomacy")

TAG_TO_STYLE: dict[str, str] = {
    "parley": "diplomacy",
    "diplomacy": "diplomacy",
    "decode": "diplomacy",
    "snipe": "sniper",
    "precision": "sniper",
    "breach": "combat",
    "blitz": "combat",
    "heavy": "combat",
    "explosive": "combat",
    "cryo": "combat",
    "combat": "combat",
    "hack": "tech",
    "emp": "tech",
    "sabotage": "tech",
    "tactical": "tech",
    "disrupt": "tech",
    "agile": "agile",
    "bypass": "agile",
    "recon": "agile",
}

ATTR_TO_STYLE: dict[str, str] = {
    "charm": "diplomacy",
    "aim": "sniper",
    "brawn": "combat",
    "tech": "tech",
    "tactics": "tech",
    "reflex": "agile",
}


def get_priority_skill_styles_for_challenge(ch: dict[str, Any]) -> list[str]:
    out: list[str] = []
    for tag in ch.get("prominent_tags", []):
        st = TAG_TO_STYLE.get(str(tag).lower())
        if st and st not in out:
            out.append(st)
    for app in ch.get("approaches", []):
        for tag in app.get("great_match_tags", []):
            st = TAG_TO_STYLE.get(str(tag).lower())
            if st and st not in out:
                out.append(st)
        for attr in app.get("accepted_attributes", []):
            st = ATTR_TO_STYLE.get(str(attr).lower())
            if st and st not in out:
                out.append(st)
    if not out:
        out.append("combat")
    return out


def compose_fallback_matrix_job(
    prompts_doc: dict[str, Any],
    ch: dict[str, Any],
    skill_style: str,
    outcome: str,
) -> dict[str, Any]:
    cid = str(ch["id"])
    c_vis = (prompts_doc.get("challenge_visuals", {}) or {}).get(cid, {})
    s_vis = (prompts_doc.get("skill_action_visuals", {}) or {}).get(skill_style, {})
    subj = str(c_vis.get("subject", ch.get("name", cid)))
    wp = str(c_vis.get("weak_point", "glowing weak point"))
    env = str(c_vis.get("environment", "bright sci-fi corridor"))
    hero = str(s_vis.get("hero", "Star Squad hero"))
    gear = str(s_vis.get("gear", "sci-fi gadget"))
    svfx = str(s_vis.get("success_vfx", "bright golden-cyan sparkles"))
    fvfx = str(s_vis.get("fail_vfx", "goofy cartoon sparks"))

    ch_idx = abs(hash(cid)) % 900
    st_idx = SKILL_STYLES.index(skill_style) if skill_style in SKILL_STYLES else 0
    base_seed = 22000 + ch_idx * 100 + st_idx * 20 + (0 if outcome == "success" else 10)
    continuity = f"{hero} using {gear} facing {subj} in {env}"
    if outcome == "success":
        panels = [
            f"wide setup shot in {env}: {hero} eyes {subj} focusing on {wp}",
            f"creative off-beat action shot: {hero} unexpectedly uses {gear} against {subj}, dynamic speed lines",
            f"climax shot: {svfx} dazzles {subj} around {wp} disabling the threat cleanly",
            f"cheerful reaction shot: {hero} laughs triumphantly striking a confident pose in {env}",
        ]
    else:
        panels = [
            f"wide setup shot in {env}: {hero} tries an awkward improvised move with {gear} against {subj}",
            f"comedy mismatch shot: {subj} shrugs off {gear} with a goofy alien reaction",
            f"climax impact shot: {fvfx} sends startled {hero} skidding backward across {env}",
            f"recovery reaction shot: {hero} shakes off dust smiling stubbornly, eyeing {wp} for another try",
        ]
    return {
        "id": f"{cid}__{skill_style}_{outcome}",
        "challenge_id": cid,
        "skill_style": skill_style,
        "outcome": outcome,
        "output": f"assets/comics/challenges/{cid}/{skill_style}_{outcome}.png",
        "base_seed": base_seed,
        "continuity": continuity,
        "panels": panels,
    }


def _build_matrix_jobs(
    prompts_doc: dict[str, Any],
    challenges_doc: dict[str, Any],
    tier: str,
) -> list[dict[str, Any]]:
    matrix = prompts_doc.get("challenge_matrix", {}) or {}
    c_visuals = prompts_doc.get("challenge_visuals", {}) or {}
    s_visuals = prompts_doc.get("skill_action_visuals", {}) or {}
    out: list[dict[str, Any]] = []
    for idx, ch in enumerate(challenges_doc.get("challenges", [])):
        cid = str(ch["id"])
        entry = matrix.get(cid, {}) or {}
        c_vis = c_visuals.get(cid, {}) or {}
        subj = str(c_vis.get("subject", ch.get("name", cid)))
        env = str(c_vis.get("environment", "bright sci-fi setting"))
        wp = str(c_vis.get("weak_point", "exposed weak point"))

        # 1. Challenge-specific Situation comic
        sit = entry.get("situation", {}) or {}
        sit_panels = list(sit.get("panels", []))
        if len(sit_panels) == 4:
            out.append({
                "id": f"{cid}__situation",
                "challenge_id": cid,
                "skill_style": "situation",
                "outcome": "situation",
                "output": f"assets/comics/challenges/{cid}/situation.png",
                "base_seed": int(sit.get("base_seed", 8400 + idx * 10)),
                "continuity": f"{subj} in {env}, highlighting {wp}",
                "panels": sit_panels,
            })

        # 2. Result comics per skill style x (success, fail)
        target_styles = (
            list(SKILL_STYLES)
            if tier == "all"
            else get_priority_skill_styles_for_challenge(ch)
        )
        results = entry.get("results", {}) or {}
        for style in target_styles:
            pair = results.get(style, {}) or {}
            s_vis = s_visuals.get(style, {}) or {}
            hero = str(s_vis.get("hero", "Star Squad hero"))
            gear = str(s_vis.get("gear", "sci-fi gear"))
            for outcome in ("success", "fail"):
                spec = pair.get(outcome, {}) if isinstance(pair, dict) else {}
                panels = list(spec.get("panels", [])) if isinstance(spec, dict) else []
                if len(panels) == 4:
                    out.append({
                        "id": f"{cid}__{style}_{outcome}",
                        "challenge_id": cid,
                        "skill_style": style,
                        "outcome": outcome,
                        "output": f"assets/comics/challenges/{cid}/{style}_{outcome}.png",
                        "base_seed": int(spec.get("base_seed", 12000 + idx * 100)),
                        "continuity": f"{hero} with {gear} facing {subj} in {env}",
                        "panels": panels,
                    })
                elif tier == "all":
                    out.append(compose_fallback_matrix_job(prompts_doc, ch, style, outcome))
    return out


def _build_interception_jobs(prompts_doc: dict[str, Any]) -> list[dict[str, Any]]:
    matrix = prompts_doc.get("interception_matrix", {}) or {}
    u_visuals = prompts_doc.get("ufo_visuals", {}) or {}
    p_visuals = prompts_doc.get("pilot_action_visuals", {}) or {}
    out: list[dict[str, Any]] = []
    for ufo_type, entry in matrix.items():
        u_vis = u_visuals.get(ufo_type, {}) or {}
        hull = str(u_vis.get("hull", ufo_type))
        sky = str(u_vis.get("sky", "bright sunlit clouds"))
        wp = str(u_vis.get("weak_point", "exposed engine vent"))

        sit = (entry or {}).get("situation", {}) or {}
        sit_panels = list(sit.get("panels", []))
        if len(sit_panels) == 4:
            out.append({
                "id": f"ufo_{ufo_type}__situation",
                "ufo_type": ufo_type,
                "skill_style": "situation",
                "outcome": "situation",
                "output": f"assets/comics/ufos/{ufo_type}/situation.png",
                "base_seed": int(sit.get("base_seed", 30000)),
                "continuity": f"{hull} in {sky}, highlighting {wp}",
                "panels": sit_panels,
            })

        results = (entry or {}).get("results", {}) or {}
        for style, st_map in results.items():
            p_vis = p_visuals.get(style, {}) or {}
            jet = str(p_vis.get("jet", "Earth interceptor jet"))
            for outcome in ("crash", "destroy", "fail"):
                spec = (st_map or {}).get(outcome, {}) or {}
                panels = list(spec.get("panels", []))
                if len(panels) == 4:
                    out.append({
                        "id": f"ufo_{ufo_type}__{style}_{outcome}",
                        "ufo_type": ufo_type,
                        "skill_style": style,
                        "outcome": outcome,
                        "output": f"assets/comics/ufos/{ufo_type}/{style}_{outcome}.png",
                        "base_seed": int(spec.get("base_seed", 30020)),
                        "continuity": f"{jet} fighting {hull} in {sky}",
                        "panels": panels,
                    })
    return out


def _parse_csv_flags(values: list[str] | None) -> set[str] | None:
    if not values:
        return None
    out: set[str] = set()
    for val in values:
        for part in str(val).split(","):
            s = part.strip()
            if s:
                out.add(s)
    return out or None


def collect_jobs(
    prompts_doc: dict[str, Any],
    challenges_doc: dict[str, Any],
    scope: str,
    tier: str,
    include_overrides: bool,
    only_ids: set[str] | None,
    challenge_filter: set[str] | None = None,
    style_filter: set[str] | None = None,
    outcome_filter: set[str] | None = None,
    ufo_filter: set[str] | None = None,
) -> list[dict[str, Any]]:
    jobs: list[dict[str, Any]] = []
    if scope in ("core", "all"):
        jobs.extend(prompts_doc.get("core", []))
    if scope in ("situations", "all"):
        jobs.extend(prompts_doc.get("situations", []))
    if scope in ("matrix", "all"):
        jobs.extend(_build_matrix_jobs(prompts_doc, challenges_doc, tier))
    if scope in ("interceptions", "all"):
        jobs.extend(_build_interception_jobs(prompts_doc))
    if scope == "overrides" or include_overrides:
        jobs.extend(_build_override_jobs(challenges_doc))

    if challenge_filter:
        jobs = [
            j for j in jobs
            if str(j.get("challenge_id", j.get("id", ""))) in challenge_filter
        ]
    if ufo_filter:
        jobs = [
            j for j in jobs
            if str(j.get("ufo_type", "")) in ufo_filter
        ]
    if style_filter:
        jobs = [
            j for j in jobs
            if str(j.get("skill_style", "")) in style_filter
            or (outcome_filter and "situation" in outcome_filter and str(j.get("outcome", "")) == "situation")
        ]
    if outcome_filter:
        jobs = [
            j for j in jobs
            if str(j.get("outcome", "")) in outcome_filter
        ]
    if only_ids:
        jobs = [j for j in jobs if str(j.get("id", "")) in only_ids]
    return jobs


def print_status_report(prompts_doc: dict[str, Any], challenges_doc: dict[str, Any], manifest: dict[str, Any]) -> None:
    entries = manifest.get("entries", {}) or {}
    ch_list = challenges_doc.get("challenges", []) or []

    def _count(jobs_list: list[dict[str, Any]]) -> tuple[int, int]:
        done = 0
        for j in jobs_list:
            rel = str(j["output"]).replace("\\", "/")
            if (ROOT_DIR / rel).is_file() and f"res://{rel}" in entries:
                done += 1
        return done, len(jobs_list)

    core_d, core_t = _count(list(prompts_doc.get("core", [])))
    sit_legacy_d, sit_legacy_t = _count(list(prompts_doc.get("situations", [])))

    prio_jobs = _build_matrix_jobs(prompts_doc, challenges_doc, "priority")
    all_jobs = _build_matrix_jobs(prompts_doc, challenges_doc, "all")
    prio_sit = [j for j in prio_jobs if j.get("outcome") == "situation"]
    prio_res = [j for j in prio_jobs if j.get("outcome") in ("success", "fail")]
    all_res = [j for j in all_jobs if j.get("outcome") in ("success", "fail")]

    ps_d, ps_t = _count(prio_sit)
    pr_d, pr_t = _count(prio_res)
    ar_d, ar_t = _count(all_res)

    print("=== Star Squad 4-Panel Comic Matrix Status ===")
    print(f"Challenges defined            : {len(ch_list)}")
    print(f"Core archetype fallback strips: {core_d:3d} / {core_t:3d}")
    print(f"Legacy situation strips       : {sit_legacy_d:3d} / {sit_legacy_t:3d}")
    print(f"Per-challenge situations      : {ps_d:3d} / {ps_t:3d}")
    print(f"Priority matrix (result pairs): {pr_d:3d} / {pr_t:3d}  (total w/ sit: {ps_d + pr_d:3d} / {ps_t + pr_t:3d})")
    print(f"Full matrix (all 5 styles)    : {ar_d:3d} / {ar_t:3d}  (total w/ sit: {ps_d + ar_d:3d} / {ps_t + ar_t:3d})")

    ufo_jobs = _build_interception_jobs(prompts_doc)
    ufo_sit = [j for j in ufo_jobs if j.get("outcome") == "situation"]
    ufo_res = [j for j in ufo_jobs if j.get("outcome") in ("crash", "destroy", "fail")]
    us_d, us_t = _count(ufo_sit)
    ur_d, ur_t = _count(ufo_res)
    print(f"\nUFO Interception Matrix Status:")
    print(f"UFO types defined             : {len(prompts_doc.get('interception_matrix', {}) or {})}")
    print(f"UFO situations                : {us_d:3d} / {us_t:3d}")
    print(f"UFO interception results      : {ur_d:3d} / {ur_t:3d}  (total w/ sit: {us_d + ur_d:3d} / {us_t + ur_t:3d})")
    print("\nGenerated per-challenge matrix coverage:")
    for ch in ch_list:
        cid = str(ch["id"])
        c_prio = [j for j in prio_jobs if j.get("challenge_id") == cid]
        c_done, c_tot = _count(c_prio)
        if c_done > 0:
            print(f"  - {cid:28s}: {c_done:2d} / {c_tot:2d} priority comics")


def load_manifest() -> dict[str, Any]:
    if not MANIFEST_PATH.is_file():
        return {"schema_version": 1, "layout": "four_panel_2x2", "page_size": [PAGE_W, PAGE_H], "entries": {}}
    try:
        data = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
        if isinstance(data, dict) and isinstance(data.get("entries"), dict):
            return data
    except Exception:
        pass
    return {"schema_version": 1, "layout": "four_panel_2x2", "page_size": [PAGE_W, PAGE_H], "entries": {}}


def save_manifest(manifest: dict[str, Any]) -> None:
    MANIFEST_PATH.parent.mkdir(parents=True, exist_ok=True)
    tmp = MANIFEST_PATH.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    tmp.replace(MANIFEST_PATH)


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate stitched 4-panel (2x2) comics via local ComfyUI.")
    parser.add_argument("--comfy-url", default=DEFAULT_COMFY_URL, help="ComfyUI base URL (default: http://127.0.0.1:8188)")
    parser.add_argument("--workflow", default=None, help="Optional custom ComfyUI API workflow JSON override")
    parser.add_argument("--checkpoint", default=None, help="Override SDXL checkpoint filename")
    parser.add_argument("--ipadapter-weight", type=float, default=0.36, help="IP-Adapter style transfer weight")
    parser.add_argument("--scope", choices=("core", "situations", "matrix", "interceptions", "overrides", "all"), default="matrix")
    parser.add_argument("--tier", choices=("priority", "all"), default="priority", help="Matrix tier: priority approaches or exhaustive all 5 skill styles")
    parser.add_argument("--challenge", action="append", default=None, help="Filter to specific challenge ID(s) (repeatable or comma-separated)")
    parser.add_argument("--ufo", action="append", default=None, help="Filter to specific UFO type(s) (repeatable or comma-separated)")
    parser.add_argument("--skill-style", action="append", default=None, help="Filter to skill style(s): combat,sniper,agile,tech,diplomacy,gunnery,evasion,systems")
    parser.add_argument("--outcome", action="append", default=None, help="Filter to outcome(s): success,fail,crash,destroy,situation")
    parser.add_argument("--limit", type=int, default=None, help="Stop cleanly after generating N new 4-panel comics")
    parser.add_argument("--status", action="store_true", help="Print comic matrix coverage summary without contacting ComfyUI")
    parser.add_argument("--include-overrides", action="store_true", help="Also include per-challenge override strips")
    parser.add_argument("--only", default=None, help="Comma-separated comic IDs to generate")
    parser.add_argument("--seed", type=int, default=None, help="Override base seed for selected job(s)")
    parser.add_argument("--force", action="store_true", help="Regenerate even if output + prompt hash match manifest")
    parser.add_argument("--dry-run", action="store_true", help="Validate catalog & print jobs without contacting ComfyUI")
    parser.add_argument("--no-autostart", action="store_true", help="Do not auto-start ComfyUI; require an already-running server")
    parser.add_argument("--keep-alive", action="store_true", help="Leave an auto-started ComfyUI server running after exit")
    parser.add_argument("--comfy-main", default=None, help="Override path to ComfyUI/main.py")
    args = parser.parse_args()

    prompts_doc = json.loads(PROMPTS_PATH.read_text(encoding="utf-8"))
    challenges_doc = json.loads(CHALLENGES_PATH.read_text(encoding="utf-8"))
    if args.status:
        print_status_report(prompts_doc, challenges_doc, load_manifest())
        return 0

    style_prefix = str(prompts_doc["style_prefix"]).strip()
    negative_prompt = str(prompts_doc["negative_prompt"]).strip()
    style_ref_rel = str(prompts_doc.get("style_reference", "docs/art_style_reference.png"))
    style_ref_path = ROOT_DIR / style_ref_rel

    only_ids = {s.strip() for s in args.only.split(",") if s.strip()} if args.only else None
    challenge_filter = _parse_csv_flags(args.challenge)
    ufo_filter = _parse_csv_flags(args.ufo)
    style_filter = _parse_csv_flags(args.skill_style)
    outcome_filter = _parse_csv_flags(args.outcome)
    jobs = collect_jobs(
        prompts_doc,
        challenges_doc,
        args.scope,
        args.tier,
        args.include_overrides,
        only_ids,
        challenge_filter,
        style_filter,
        outcome_filter,
        ufo_filter,
    )

    # Validate coverage against challenges.json
    ch_ids = {str(c["id"]) for c in challenges_doc.get("challenges", [])}
    sit_ids = {str(j["id"]) for j in prompts_doc.get("situations", [])}
    missing_ch = sorted(ch_ids - sit_ids)
    if missing_ch:
        print(f"[ERROR] Missing situation storyboards in comic_prompts.json for challenges: {missing_ch}")
        return 1

    print(f"=== Star Squad 4-Panel Comic Generator (scope={args.scope}, tier={args.tier}, jobs={len(jobs)}) ===")
    print(f"Page geometry: {PAGE_W}x{PAGE_H} RGB (4 panels @ {PANEL_W}x{PANEL_H}, border={BORDER_PX}px, gutter={GUTTER}px)")

    if args.dry_run:
        for i, job in enumerate(jobs, start=1):
            panels = job.get("panels", [])
            if len(panels) != 4:
                print(f"  [FAIL] {job['id']}: expected 4 panels, got {len(panels)}")
                return 1
            print(f"  [{i:2d}/{len(jobs):2d}] {job['id']:32s} -> {job['output']} (seed={job.get('base_seed')})")
        print(f"\nDRY-RUN PASS: {len(jobs)} 4-panel storyboards verified against {len(ch_ids)} challenges.")
        return 0

    custom_wf: dict[str, Any] | None = None
    if args.workflow:
        custom_wf = json.loads(Path(args.workflow).read_text(encoding="utf-8"))

    manifest = load_manifest()
    entries = manifest.setdefault("entries", {})
    skipped = 0
    pending_items: list[tuple[int, dict[str, Any], str, str, Path, str, list[str], int, bool, str]] = []

    for idx, job in enumerate(jobs, start=1):
        jid = str(job["id"])
        rel_out = str(job["output"]).replace("\\", "/")
        res_key = f"res://{rel_out}"
        dst_path = ROOT_DIR / rel_out
        continuity = str(job.get("continuity", "")).strip()
        panels = [str(p).strip() for p in job.get("panels", [])]
        if len(panels) != 4:
            print(f"[ERROR] {jid} must define exactly 4 panels.")
            return 1

        base_seed = int(args.seed if args.seed is not None else job.get("base_seed", 8000 + idx * 10))
        is_matrix_job = ("challenge_id" in job) or ("ufo_type" in job)
        active_style = MATRIX_STYLE_SUFFIX if is_matrix_job else style_prefix
        prompt_hash = _sha256_job(active_style, negative_prompt, continuity, panels)
        prev = entries.get(res_key, {})
        if (
            not args.force
            and dst_path.is_file()
            and prev.get("prompt_sha256") == prompt_hash
            and prev.get("layout") == "four_panel_2x2"
        ):
            print(f"  [{idx}/{len(jobs)}] [SKIP] {jid} ({rel_out} up to date)")
            skipped += 1
            continue
        pending_items.append((idx, job, jid, rel_out, dst_path, continuity, panels, base_seed, is_matrix_job, prompt_hash))

    if args.limit is not None:
        pending_items = pending_items[: max(0, args.limit)]

    if not pending_items:
        print(
            f"\nComic pipeline complete: ran=0, skipped={skipped}, "
            f"manifest={MANIFEST_PATH.relative_to(ROOT_DIR)} (ComfyUI not started)"
        )
        return 0

    lc_cfg = load_lifecycle_settings()
    client = ComfyComicClient(args.comfy_url)
    ran = 0

    with OnDemandComfyUI(
        server_url=args.comfy_url,
        comfy_main_py=args.comfy_main,
        config_main_py=lc_cfg["comfy_main_py"],
        launch_args=lc_cfg["launch_args"],
        startup_timeout_secs=lc_cfg["startup_timeout_secs"],
        auto_start=not args.no_autostart,
        keep_alive=args.keep_alive,
    ):
        caps = client.probe()
        ckpt = pick_checkpoint(caps["checkpoints"], args.checkpoint)
        use_ipa = bool(caps["has_ipadapter"]) and style_ref_path.is_file() and (custom_wf is None)
        style_ref_name = style_ref_path.name
        if use_ipa:
            style_ref_name = client.upload_image(style_ref_path)

        print(f"ComfyUI      : v{caps['version']} @ {args.comfy_url}")
        print(f"Checkpoint   : {ckpt} (turbo={is_turbo_checkpoint(ckpt)})")
        print(f"Style Ref    : {style_ref_rel if use_ipa else 'NONE (vanilla SDXL)'}")

        for idx, job, jid, rel_out, dst_path, continuity, panels, base_seed, is_matrix_job, prompt_hash in pending_items:
            res_key = f"res://{rel_out}"
            t0 = time.monotonic()
            panel_bytes: list[bytes] = []
            for p_idx, beat in enumerate(panels):
                print(f"  [{idx}/{len(jobs)}] Generating {jid} (panel {p_idx + 1}/4)...", flush=True)
                if is_matrix_job:
                    pos = ", ".join(x for x in (beat, MATRIX_STYLE_SUFFIX, continuity) if x)
                else:
                    pos = ", ".join(x for x in (style_prefix, continuity, beat, "single full-bleed widescreen comic action frame") if x)
                wf = build_panel_workflow(
                    checkpoint=ckpt,
                    positive=pos,
                    negative=negative_prompt,
                    seed=base_seed + p_idx,
                    filename_prefix=f"ss_comic_{jid}_p{p_idx + 1}",
                    use_ipadapter=use_ipa,
                    style_ref_name=style_ref_name,
                    ipadapter_weight=args.ipadapter_weight,
                    custom_template=custom_wf,
                )
                panel_bytes.append(client.queue_and_fetch(wf))

            page = stitch_four_panel_page(panel_bytes)
            dst_path.parent.mkdir(parents=True, exist_ok=True)
            page.save(dst_path, format="PNG", optimize=True)
            elapsed = time.monotonic() - t0
            entry_meta: dict[str, Any] = {
                "id": jid,
                "layout": "four_panel_2x2",
                "page_size": [PAGE_W, PAGE_H],
                "panel_rects": PANEL_RECTS,
                "prompt_sha256": prompt_hash,
                "model": ckpt,
                "seed": base_seed,
            }
            for opt_k in ("challenge_id", "ufo_type", "skill_style", "outcome"):
                if opt_k in job:
                    entry_meta[opt_k] = str(job[opt_k])
            entries[res_key] = entry_meta
            save_manifest(manifest)
            print(f"  [{idx}/{len(jobs)}] [OK] {rel_out} ({PAGE_W}x{PAGE_H} RGB, {dst_path.stat().st_size:,} B, {elapsed:.1f}s)")
            ran += 1

    print(f"\nComic pipeline complete: ran={ran}, skipped={skipped}, manifest={MANIFEST_PATH.relative_to(ROOT_DIR)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

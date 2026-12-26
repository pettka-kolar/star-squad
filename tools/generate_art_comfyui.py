#!/usr/bin/env python3
"""
Local ComfyUI SDXL art generation pipeline for Project Star Squad.

Designed for NVIDIA RTX 2070 SUPER (8 GB VRAM) and existing AssetLibrary contracts:
  - sprite_transparent / icon_skill : 512x512 RGBA PNG (transparent bg, ~10% padding)
  - comic_panel                     : 320x320 RGB opaque PNG (strictly <= 320x320)
  - hex_tile_opaque / seamless      : 512x512 RGB opaque full-bleed top-down PNG

Workflow auto-selection:
  - cutout : SDXL + IP-Adapter style transfer + InspyrenetRembg GPU alpha cutout
  - style  : SDXL + IP-Adapter style transfer from docs/art_style_reference.png
  - base   : Vanilla built-in ComfyUI SDXL nodes + Pillow post-processing fallback

Dependencies: Python stdlib + Pillow (PIL). Optional: Python `rembg` if installed.
"""
from __future__ import annotations

import argparse
import collections
import io
import json
import mimetypes
import random
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path
from typing import Any

from PIL import Image, ImageDraw, ImageFilter

ROOT_DIR = Path(__file__).resolve().parent.parent
COMFY_DIR = ROOT_DIR / "tools" / "comfyui"
DEFAULT_CONFIG_PATH = COMFY_DIR / "config.json"
WORKFLOW_DIR = COMFY_DIR / "workflows"

if str(COMFY_DIR) not in sys.path:
    sys.path.insert(0, str(COMFY_DIR))

from lifecycle import OnDemandComfyUI, load_lifecycle_settings  # noqa: E402

WORKFLOW_FILES: dict[str, str] = {
    "base": "sdxl_base.json",
    "style": "sdxl_style_locked.json",
    "cutout": "sdxl_sprite_cutout.json",
}


# ------------------------------------------------------------------------------
# Config & Prompt Compilation
# ------------------------------------------------------------------------------

def load_config(config_path: Path = DEFAULT_CONFIG_PATH) -> dict[str, Any]:
    return json.loads(config_path.read_text(encoding="utf-8"))


def build_prompt_pair(
    subject_prompt: str,
    profile_cfg: dict[str, Any],
    config: dict[str, Any],
    extra_negative: str = "",
) -> tuple[str, str]:
    parts = [
        str(config.get("style_prefix", "")).strip(),
        subject_prompt.strip(),
        str(profile_cfg.get("prompt_suffix", "")).strip(),
    ]
    positive = ", ".join(p for p in parts if p)
    neg_parts = [str(config.get("negative_prompt", "")).strip(), extra_negative.strip()]
    negative = ", ".join(p for p in neg_parts if p)
    return positive, negative


def _replace_placeholders(obj: Any, tokens: dict[str, Any]) -> Any:
    if isinstance(obj, dict):
        return {k: _replace_placeholders(v, tokens) for k, v in obj.items()}
    if isinstance(obj, list):
        return [_replace_placeholders(v, tokens) for v in obj]
    if isinstance(obj, str) and obj in tokens:
        return tokens[obj]
    return obj


def _inject_lora(workflow: dict[str, Any], lora_name: str, lora_strength: float) -> dict[str, Any]:
    """Dynamically splice a LoraLoader node directly after CheckpointLoaderSimple ('4')."""
    if not lora_name or "4" not in workflow:
        return workflow
    lora_id = "99"
    out = json.loads(json.dumps(workflow))
    for node_id, node in out.items():
        if node_id == lora_id or not isinstance(node, dict):
            continue
        inputs = node.get("inputs", {})
        for inp_key, inp_val in list(inputs.items()):
            if isinstance(inp_val, list) and len(inp_val) == 2 and inp_val[0] == "4" and inp_val[1] in (0, 1):
                inputs[inp_key] = [lora_id, inp_val[1]]
    out[lora_id] = {
        "class_type": "LoraLoader",
        "inputs": {
            "model": ["4", 0],
            "clip": ["4", 1],
            "lora_name": lora_name,
            "strength_model": float(lora_strength),
            "strength_clip": float(lora_strength),
        },
    }
    return out


def compile_workflow(
    workflow_key: str,
    config: dict[str, Any],
    profile_name: str,
    subject_prompt: str,
    output_stem: str,
    seed: int,
    checkpoint: str | None = None,
    style_ref_name: str = "art_style_reference.png",
    lora: str | None = None,
    lora_strength: float | None = None,
    extra_negative: str = "",
) -> tuple[dict[str, Any], str, str]:
    profiles = config["profiles"]
    if profile_name not in profiles:
        raise ValueError(f"Unknown profile '{profile_name}'. Valid: {sorted(profiles)}")
    if workflow_key not in WORKFLOW_FILES:
        raise ValueError(f"Unknown workflow '{workflow_key}'. Valid: {sorted(WORKFLOW_FILES)}")

    profile_cfg = profiles[profile_name]
    positive, negative = build_prompt_pair(subject_prompt, profile_cfg, config, extra_negative)

    wf_path = WORKFLOW_DIR / WORKFLOW_FILES[workflow_key]
    raw_wf = json.loads(wf_path.read_text(encoding="utf-8"))

    tokens: dict[str, Any] = {
        "__CHECKPOINT__": checkpoint or str(config["checkpoint"]),
        "__POSITIVE__": positive,
        "__NEGATIVE__": negative,
        "__WIDTH__": int(config.get("gen_width", 1024)),
        "__HEIGHT__": int(config.get("gen_height", 1024)),
        "__SEED__": int(seed),
        "__STEPS__": int(config.get("steps", 24)),
        "__CFG__": float(config.get("cfg", 6.5)),
        "__SAMPLER__": str(config.get("sampler_name", "dpmpp_2m")),
        "__SCHEDULER__": str(config.get("scheduler", "karras")),
        "__FILENAME_PREFIX__": f"star_squad/{output_stem}",
        "__STYLE_REF_IMAGE__": style_ref_name,
        "__IPADAPTER_PRESET__": str(config.get("ipadapter_preset", "PLUS (high strength)")),
        "__IPADAPTER_WEIGHT__": float(config.get("ipadapter_weight", 0.65)),
        "__IPADAPTER_WEIGHT_TYPE__": str(config.get("ipadapter_weight_type", "style transfer")),
    }
    compiled = _replace_placeholders(raw_wf, tokens)

    use_lora = lora if lora is not None else str(config.get("lora", ""))
    use_strength = lora_strength if lora_strength is not None else float(config.get("lora_strength", 0.75))
    if use_lora:
        compiled = _inject_lora(compiled, use_lora, use_strength)

    return compiled, positive, negative


# ------------------------------------------------------------------------------
# Post-Processing (Exact Star Squad AssetLibrary Contracts)
# ------------------------------------------------------------------------------

def _has_real_transparency(img: Image.Image) -> bool:
    if img.mode != "RGBA":
        return False
    alpha = img.getchannel("A")
    lo, hi = alpha.getextrema()
    return lo < 240 and hi > 20


def _strip_bg_floodfill(img: Image.Image, tolerance: int = 34) -> Image.Image:
    """
    Zero-dependency edge-connected flood-fill background stripper.
    Samples the 4 corner pixels and strips only border-connected matching pixels
    so interior white armor highlights stay completely intact.
    """
    rgba = img.convert("RGBA")
    w, h = rgba.size
    pixels = rgba.load()

    corners = [
        pixels[0, 0][:3],
        pixels[w - 1, 0][:3],
        pixels[0, h - 1][:3],
        pixels[w - 1, h - 1][:3],
    ]
    bg_r = sum(c[0] for c in corners) // 4
    bg_g = sum(c[1] for c in corners) // 4
    bg_b = sum(c[2] for c in corners) // 4
    tol_sq = tolerance * tolerance * 3

    visited = bytearray(w * h)
    q: collections.deque[tuple[int, int]] = collections.deque()

    def push(x: int, y: int) -> None:
        idx = y * w + x
        if visited[idx]:
            return
        r, g, b, _ = pixels[x, y]
        dr, dg, db = r - bg_r, g - bg_g, b - bg_b
        if dr * dr + dg * dg + db * db <= tol_sq:
            visited[idx] = 1
            q.append((x, y))

    for x in range(w):
        push(x, 0)
        push(x, h - 1)
    for y in range(h):
        push(0, y)
        push(w - 1, y)

    while q:
        x, y = q.popleft()
        pixels[x, y] = (pixels[x, y][0], pixels[x, y][1], pixels[x, y][2], 0)
        if x > 0:
            push(x - 1, y)
        if x + 1 < w:
            push(x + 1, y)
        if y > 0:
            push(x, y - 1)
        if y + 1 < h:
            push(x, y + 1)

    # Light alpha feather to soften 1px outline transition without washing out ink lines
    alpha = rgba.getchannel("A").filter(ImageFilter.GaussianBlur(radius=0.6))
    rgba.putalpha(alpha)
    return rgba


def _strip_bg_rembg(img: Image.Image) -> Image.Image:
    import rembg  # type: ignore

    return rembg.remove(img.convert("RGBA"))


def _center_crop_square(img: Image.Image) -> Image.Image:
    w, h = img.size
    side = min(w, h)
    left = (w - side) // 2
    top = (h - side) // 2
    return img.crop((left, top, left + side, top + side))


def postprocess_image(
    raw_bytes: bytes,
    profile_cfg: dict[str, Any],
    dst_path: Path,
    bg_removal: str = "auto",
) -> tuple[int, int, str]:
    target_size = int(profile_cfg["target_size"])
    color_mode = str(profile_cfg["color_mode"]).upper()
    padding_ratio = float(profile_cfg.get("padding_ratio", 0.0))

    dst_path.parent.mkdir(parents=True, exist_ok=True)
    with Image.open(io.BytesIO(raw_bytes)) as src:
        if color_mode == "RGB":
            out = _center_crop_square(src.convert("RGB")).resize(
                (target_size, target_size), Image.Resampling.LANCZOS
            )
            out.save(dst_path, format="PNG", optimize=True)
            return out.size[0], out.size[1], "RGB"

        # RGBA transparent sprite / icon path
        if _has_real_transparency(src):
            rgba = src.convert("RGBA")
        elif bg_removal == "none":
            rgba = src.convert("RGBA")
        elif bg_removal == "rembg":
            rgba = _strip_bg_rembg(src)
        elif bg_removal == "floodfill":
            rgba = _strip_bg_floodfill(src)
        else:
            try:
                rgba = _strip_bg_rembg(src)
            except ImportError:
                rgba = _strip_bg_floodfill(src)

        bbox = rgba.getchannel("A").getbbox()
        if bbox is not None:
            rgba = rgba.crop(bbox)

        inner = max(16, int(round(target_size * (1.0 - 2.0 * padding_ratio))))
        w, h = rgba.size
        scale = min(inner / max(1, w), inner / max(1, h))
        new_w = max(1, int(round(w * scale)))
        new_h = max(1, int(round(h * scale)))
        resized = rgba.resize((new_w, new_h), Image.Resampling.LANCZOS)

        canvas = Image.new("RGBA", (target_size, target_size), (0, 0, 0, 0))
        paste_x = (target_size - new_w) // 2
        paste_y = (target_size - new_h) // 2
        canvas.alpha_composite(resized, dest=(paste_x, paste_y))
        canvas.save(dst_path, format="PNG", optimize=True)
        return canvas.size[0], canvas.size[1], "RGBA"


# ------------------------------------------------------------------------------
# ComfyUI HTTP API Client (stdlib urllib only)
# ------------------------------------------------------------------------------

class ComfyClient:
    def __init__(self, server_url: str, timeout_secs: int = 180) -> None:
        self.server_url = server_url.rstrip("/")
        self.timeout_secs = timeout_secs
        self.client_id = str(uuid.uuid4())

    def _get_json(self, route: str, timeout: int = 15) -> dict[str, Any]:
        req = urllib.request.Request(f"{self.server_url}{route}", method="GET")
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))

    def check_capabilities(self) -> dict[str, Any]:
        stats = self._get_json("/api/system_stats", timeout=10)
        def _probe(node_name: str) -> dict[str, Any]:
            try:
                return self._get_json(f"/api/object_info/{node_name}", timeout=10)
            except Exception:
                return {}

        ckpt_info = _probe("CheckpointLoaderSimple")
        lora_info = _probe("LoraLoader")
        ckpts: list[str] = []
        loras: list[str] = []
        if "CheckpointLoaderSimple" in ckpt_info:
            raw = ckpt_info["CheckpointLoaderSimple"].get("input", {}).get("required", {}).get("ckpt_name", [[]])
            if raw and isinstance(raw[0], list):
                ckpts = [str(c) for c in raw[0]]
        if "LoraLoader" in lora_info:
            raw = lora_info["LoraLoader"].get("input", {}).get("required", {}).get("lora_name", [[]])
            if raw and isinstance(raw[0], list):
                loras = [str(l) for l in raw[0]]

        devices = stats.get("devices", [])
        return {
            "devices": devices,
            "checkpoints": ckpts,
            "loras": loras,
            "has_ipadapter": ("IPAdapterUnifiedLoader" in _probe("IPAdapterUnifiedLoader"))
                and ("IPAdapterAdvanced" in _probe("IPAdapterAdvanced")),
            "has_inspyrenet": ("InspyrenetRembg" in _probe("InspyrenetRembg"))
                and ("JoinImageWithAlpha" in _probe("JoinImageWithAlpha")),
            "has_rmbg": "RMBG" in _probe("RMBG"),
            "has_seamless": "SeamlessTile" in _probe("SeamlessTile"),
        }

    def upload_image(self, local_path: Path) -> str:
        boundary = f"----StarSquad{uuid.uuid4().hex}"
        ctype = mimetypes.guess_type(local_path.name)[0] or "image/png"
        file_bytes = local_path.read_bytes()
        body = (
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="image"; filename="{local_path.name}"\r\n'
            f"Content-Type: {ctype}\r\n\r\n"
        ).encode("utf-8") + file_bytes + (
            f"\r\n--{boundary}\r\n"
            f'Content-Disposition: form-data; name="overwrite"\r\n\r\ntrue\r\n'
            f"--{boundary}--\r\n"
        ).encode("utf-8")

        req = urllib.request.Request(
            f"{self.server_url}/api/upload/image",
            data=body,
            headers={"Content-Type": f"multipart/form-data; boundary={boundary}"},
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=30) as resp:
            res = json.loads(resp.read().decode("utf-8"))
        return str(res.get("name", local_path.name))

    def queue_and_download(self, workflow: dict[str, Any]) -> bytes:
        payload = json.dumps({"prompt": workflow, "client_id": self.client_id}).encode("utf-8")
        req = urllib.request.Request(
            f"{self.server_url}/api/prompt",
            data=payload,
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=30) as resp:
            queued = json.loads(resp.read().decode("utf-8"))
        prompt_id = str(queued.get("prompt_id", ""))
        if not prompt_id:
            raise RuntimeError(f"ComfyUI did not return prompt_id: {queued}")

        deadline = time.monotonic() + self.timeout_secs
        while time.monotonic() < deadline:
            hist = self._get_json(f"/api/history/{prompt_id}", timeout=15)
            if prompt_id in hist:
                entry = hist[prompt_id]
                status = entry.get("status", {})
                if status.get("status_str") == "error":
                    raise RuntimeError(f"ComfyUI execution error: {status}")
                outputs = entry.get("outputs", {})
                for node_out in outputs.values():
                    imgs = node_out.get("images", [])
                    if imgs:
                        first = imgs[0]
                        qs = urllib.parse.urlencode({
                            "filename": first["filename"],
                            "subfolder": first.get("subfolder", ""),
                            "type": first.get("type", "output"),
                        })
                        with urllib.request.urlopen(f"{self.server_url}/api/view?{qs}", timeout=30) as img_resp:
                            return img_resp.read()
                raise RuntimeError(f"ComfyUI finished without output images: {entry}")
            time.sleep(1.5)
        raise TimeoutError(f"Timed out waiting for ComfyUI prompt {prompt_id} ({self.timeout_secs}s)")


def pick_workflow(requested: str, profile_cfg: dict[str, Any], caps: dict[str, Any] | None) -> str:
    if requested != "auto":
        return requested
    pref = str(profile_cfg.get("preferred_workflow", "base"))
    if caps is None:
        return pref
    if pref == "cutout" and caps.get("has_ipadapter") and caps.get("has_inspyrenet"):
        return "cutout"
    if pref in ("cutout", "style") and caps.get("has_ipadapter"):
        return "style"
    return "base"


# ------------------------------------------------------------------------------
# Offline Self-Test
# ------------------------------------------------------------------------------

def run_self_test() -> int:
    print("=== ComfyUI Pipeline Self-Test (Offline) ===")
    cfg = load_config()
    errors: list[str] = []

    for wf_key, fname in WORKFLOW_FILES.items():
        wf_path = WORKFLOW_DIR / fname
        if not wf_path.is_file():
            errors.append(f"Missing workflow template: {wf_path}")
            continue
        raw = json.loads(wf_path.read_text(encoding="utf-8"))
        if "3" not in raw or "4" not in raw or "9" not in raw:
            errors.append(f"Workflow {fname} missing core nodes (3/4/9)")

    for profile_name in cfg["profiles"]:
        wf_key = str(cfg["profiles"][profile_name]["preferred_workflow"])
        compiled, pos, neg = compile_workflow(
            wf_key,
            cfg,
            profile_name,
            "test sci-fi gadget",
            f"test_{profile_name}",
            12345,
            lora="test_style.safetensors",
            lora_strength=0.7,
        )
        blob = json.dumps(compiled)
        if "__" in blob:
            errors.append(f"Unreplaced placeholder left in {profile_name} ({wf_key})")
        if "99" not in compiled:
            errors.append(f"LoRA injection node 99 missing in {profile_name}")
        if not pos or not neg:
            errors.append(f"Empty prompt generated for {profile_name}")

    # Test Pillow post-processing contracts using synthetic studio image
    with tempfile.TemporaryDirectory() as td:
        tmp = Path(td)
        synth = Image.new("RGB", (1024, 1024), (255, 255, 255))
        draw = ImageDraw.Draw(synth)
        draw.ellipse((240, 200, 784, 824), fill=(230, 57, 70), outline=(16, 25, 40), width=22)
        draw.ellipse((420, 360, 604, 520), fill=(255, 255, 255))  # Interior white highlight must survive!
        buf = io.BytesIO()
        synth.save(buf, format="PNG")
        raw_png = buf.getvalue()

        # sprite_transparent -> 512x512 RGBA, transparent corner, intact interior white, ~10% padding
        sp_path = tmp / "sprite.png"
        w, h, mode = postprocess_image(raw_png, cfg["profiles"]["sprite_transparent"], sp_path, bg_removal="floodfill")
        if (w, h, mode) != (512, 512, "RGBA"):
            errors.append(f"sprite_transparent contract failed: {(w, h, mode)}")
        with Image.open(sp_path) as out_sp:
            if out_sp.getpixel((0, 0))[3] != 0:
                errors.append("sprite_transparent top-left corner is not transparent")
            if out_sp.getpixel((256, 220))[3] < 240:
                errors.append("sprite_transparent interior white highlight was wrongly stripped")

        # comic_panel -> 320x320 RGB opaque
        cm_path = tmp / "comic.png"
        w, h, mode = postprocess_image(raw_png, cfg["profiles"]["comic_panel"], cm_path)
        if (w, h, mode) != (320, 320, "RGB"):
            errors.append(f"comic_panel contract failed: {(w, h, mode)}")

        # hex_tile_seamless -> 512x512 RGB opaque
        hx_path = tmp / "hex.png"
        w, h, mode = postprocess_image(raw_png, cfg["profiles"]["hex_tile_seamless"], hx_path)
        if (w, h, mode) != (512, 512, "RGB"):
            errors.append(f"hex_tile_seamless contract failed: {(w, h, mode)}")

    if errors:
        for e in errors:
            print(f"  [FAIL] {e}")
        return 1

    # Validate on-demand lifecycle config resolution & --no-autostart guard offline
    lc_cfg = load_lifecycle_settings(DEFAULT_CONFIG_PATH)
    mgr = OnDemandComfyUI(
        server_url="http://127.0.0.1:59999",
        config_main_py=lc_cfg["comfy_main_py"],
        launch_args=lc_cfg["launch_args"],
        startup_timeout_secs=lc_cfg["startup_timeout_secs"],
        auto_start=False,
    )
    if not str(mgr.comfy_main_py):
        errors.append("OnDemandComfyUI resolved an empty comfy_main_py path")
    else:
        try:
            with mgr:
                errors.append("OnDemandComfyUI should fail when server is offline and auto_start=False")
        except RuntimeError:
            pass

    if errors:
        for e in errors:
            print(f"  [FAIL] {e}")
        return 1
    print("PASS: All 3 workflows, 5 profiles, LoRA injection, on-demand lifecycle, and RGBA/RGB post-processing contracts verified.")
    return 0


# ------------------------------------------------------------------------------
# CLI Entrypoint
# ------------------------------------------------------------------------------

def main() -> int:
    parser = argparse.ArgumentParser(description="Project Star Squad local ComfyUI SDXL art pipeline.")
    parser.add_argument("--config", default=str(DEFAULT_CONFIG_PATH), help="Path to comfyui config.json")
    parser.add_argument("--server", default=None, help="Override ComfyUI server URL (default: http://127.0.0.1:8188)")
    parser.add_argument("--checkpoint", default=None, help="Override SDXL checkpoint filename")
    parser.add_argument("--lora", default=None, help="Optional LoRA filename to splice into workflow")
    parser.add_argument("--lora-strength", type=float, default=None, help="Optional LoRA weight")
    parser.add_argument(
        "--workflow",
        choices=("auto", "base", "style", "cutout"),
        default="auto",
        help="Workflow template mode (default: auto)",
    )
    parser.add_argument(
        "--bg-removal",
        choices=("auto", "rembg", "floodfill", "none"),
        default="auto",
        help="Fallback alpha stripper when ComfyUI output has no alpha channel (default: auto)",
    )
    parser.add_argument("--check", action="store_true", help="Inspect running ComfyUI server, GPU, checkpoints & nodes")
    parser.add_argument("--dry-run", action="store_true", help="Compile prompts & workflows without contacting ComfyUI")
    parser.add_argument("--self-test", action="store_true", help="Run offline validation of workflows & post-processing")
    parser.add_argument("--batch", default=None, help="Path to art_jobs.json batch manifest")
    parser.add_argument("--only", default=None, help="Comma-separated job IDs to run from --batch")
    parser.add_argument("--profile", default=None, help="Single-job profile name")
    parser.add_argument("--prompt", default=None, help="Single-job subject prompt")
    parser.add_argument("--negative", default="", help="Extra negative prompt terms")
    parser.add_argument("--output", default=None, help="Single-job output path relative to repo root")
    parser.add_argument("--seed", type=int, default=None, help="Deterministic seed (random if omitted)")
    parser.add_argument("--force", action="store_true", help="Overwrite existing output PNGs")
    parser.add_argument("--no-autostart", action="store_true", help="Do not auto-start ComfyUI; require an already-running server")
    parser.add_argument("--keep-alive", action="store_true", help="Leave an auto-started ComfyUI server running after exit")
    parser.add_argument("--comfy-main", default=None, help="Override path to ComfyUI/main.py")
    args = parser.parse_args()

    if args.self_test:
        return run_self_test()

    cfg = load_config(Path(args.config))
    lc_cfg = load_lifecycle_settings(Path(args.config))
    server_url = args.server or str(cfg["server_url"])
    client = ComfyClient(server_url, int(cfg.get("request_timeout_secs", 180)))

    def _make_lifecycle() -> OnDemandComfyUI:
        return OnDemandComfyUI(
            server_url=server_url,
            comfy_main_py=args.comfy_main,
            config_main_py=lc_cfg["comfy_main_py"],
            launch_args=lc_cfg["launch_args"],
            startup_timeout_secs=lc_cfg["startup_timeout_secs"],
            auto_start=not args.no_autostart,
            keep_alive=args.keep_alive,
        )

    if args.check:
        try:
            with _make_lifecycle():
                caps = client.check_capabilities()
        except Exception as exc:
            print(f"[ERROR] Cannot reach ComfyUI at {server_url}: {exc}")
            return 1
        print(f"=== ComfyUI Ready: {server_url} ===")
        for dev in caps["devices"]:
            vram_gb = float(dev.get("vram_total", 0)) / (1024.0 ** 3)
            print(f"GPU        : {dev.get('name', 'unknown')} ({vram_gb:.1f} GB VRAM)")
        print(f"Checkpoints: {len(caps['checkpoints'])} -> {caps['checkpoints'][:8]}")
        print(f"LoRAs      : {len(caps['loras'])} -> {caps['loras'][:8]}")
        print(f"IP-Adapter : {'YES' if caps['has_ipadapter'] else 'NO (will fall back to base workflow)'}")
        print(f"Inspyrenet : {'YES' if caps['has_inspyrenet'] else 'NO (will fall back to Pillow/rembg cutout)'}")
        print(f"RMBG node  : {'YES' if caps['has_rmbg'] else 'NO'}")
        print(f"Seamless   : {'YES' if caps['has_seamless'] else 'NO'}")
        return 0

    # Assemble job list
    jobs: list[dict[str, Any]] = []
    if args.batch:
        manifest = json.loads(Path(args.batch).read_text(encoding="utf-8"))
        jobs = list(manifest.get("jobs", []))
        if args.only:
            allow = {s.strip() for s in args.only.split(",") if s.strip()}
            jobs = [j for j in jobs if str(j.get("id", "")) in allow]
    elif args.profile and args.prompt and args.output:
        jobs = [{
            "id": Path(args.output).stem,
            "profile": args.profile,
            "prompt": args.prompt,
            "negative": args.negative,
            "output": args.output,
            "seed": args.seed,
        }]
    else:
        parser.print_help()
        return 1

    if not jobs:
        print("[WARN] No matching jobs to run.")
        return 0

    # Pre-filter existing files before starting ComfyUI on demand
    pending_jobs: list[dict[str, Any]] = []
    skipped = 0
    for job in jobs:
        jid = str(job.get("id", "unnamed"))
        dst_path = Path(str(job["output"]))
        if not dst_path.is_absolute():
            dst_path = ROOT_DIR / dst_path
        display_out = dst_path.relative_to(ROOT_DIR) if dst_path.is_relative_to(ROOT_DIR) else dst_path
        if dst_path.exists() and not args.force and not args.dry_run:
            print(f"  [SKIP] {jid}: {display_out} already exists (use --force)")
            skipped += 1
            continue
        pending_jobs.append(job)

    if not args.dry_run and not pending_jobs:
        print(f"ComfyUI pipeline complete: ran=0, skipped={skipped} (ComfyUI not started)")
        return 0

    def _run_jobs(caps: dict[str, Any] | None, style_ref_name: str) -> int:
        ran = 0
        for job in pending_jobs:
            jid = str(job.get("id", "unnamed"))
            profile_name = str(job["profile"])
            profile_cfg = cfg["profiles"][profile_name]
            dst_path = Path(str(job["output"]))
            if not dst_path.is_absolute():
                dst_path = ROOT_DIR / dst_path
            display_out = dst_path.relative_to(ROOT_DIR) if dst_path.is_relative_to(ROOT_DIR) else dst_path

            seed = int(job["seed"]) if job.get("seed") is not None else random.randint(1, 2_147_483_647)
            wf_key = pick_workflow(str(job.get("workflow", args.workflow)), profile_cfg, caps)
            compiled, pos, neg = compile_workflow(
                workflow_key=wf_key,
                config=cfg,
                profile_name=profile_name,
                subject_prompt=str(job["prompt"]),
                output_stem=jid,
                seed=seed,
                checkpoint=job.get("checkpoint") or args.checkpoint,
                style_ref_name=style_ref_name,
                lora=job.get("lora") or args.lora,
                lora_strength=job.get("lora_strength", args.lora_strength),
                extra_negative=str(job.get("negative", "")),
            )

            if args.dry_run:
                print(
                    f"  [DRY-RUN] {jid} | profile={profile_name} "
                    f"({profile_cfg['target_size']}x{profile_cfg['target_size']} {profile_cfg['color_mode']}) "
                    f"| workflow={wf_key} | seed={seed} | out={job['output']}"
                )
                print(f"            POS: {pos[:140]}{'...' if len(pos) > 140 else ''}")
                print(f"            NEG: {neg[:100]}{'...' if len(neg) > 100 else ''}")
                ran += 1
                continue

            t0 = time.monotonic()
            print(f"  [GEN] {jid} ({profile_name}, workflow={wf_key}, seed={seed}) ...")
            raw_png = client.queue_and_download(compiled)
            w, h, mode = postprocess_image(raw_png, profile_cfg, dst_path, bg_removal=args.bg_removal)
            elapsed = time.monotonic() - t0
            print(f"  [OK]  {display_out} ({w}x{h} {mode}, {dst_path.stat().st_size:,} B, {elapsed:.1f}s)")
            ran += 1
        return ran

    style_ref_name = Path(str(cfg["style_reference"])).name
    if args.dry_run:
        ran = _run_jobs(None, style_ref_name)
    else:
        try:
            with _make_lifecycle():
                caps = client.check_capabilities()
                ref_path = ROOT_DIR / str(cfg["style_reference"])
                if caps.get("has_ipadapter") and ref_path.is_file():
                    style_ref_name = client.upload_image(ref_path)
                    print(f"[REF] Uploaded style reference: {ref_path.name} -> input/{style_ref_name}")
                ran = _run_jobs(caps, style_ref_name)
        except Exception as exc:
            print(f"[ERROR] Cannot reach ComfyUI at {server_url}: {exc}")
            print("Tip: run with --dry-run offline, or verify comfy_main_py / --comfy-main.")
            return 1

    print(f"ComfyUI pipeline complete: ran={ran}, skipped={skipped}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

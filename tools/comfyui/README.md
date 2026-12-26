# Local ComfyUI Art Pipeline (Project Star Squad)

Tailored for your **NVIDIA GeForce RTX 2070 SUPER (8 GB VRAM)** and existing Godot `AssetLibrary` contracts.

## 1. On-Demand Lifecycle (Auto-Start & Auto-Shutdown)

**Why SDXL?** On 8 GB VRAM, **SDXL (1024×1024 fp16)** runs comfortably in ~6–12 seconds per image, produces crisp Saturday-morning 2D comic outlines, and supports native **IP-Adapter Plus** style locking to `docs/art_style_reference.png`.

Both `tools/generate_art_comfyui.py` and `tools/generate_comics_comfyui.py` now manage ComfyUI **automatically on demand** via `tools/comfyui/lifecycle.py`:
- **No always-on background server needed.** If no pending images need generation (or during `--status`, `--dry-run`, or `--self-test`), ComfyUI is **not** started.
- When generation or `--check` runs and port `8188` is closed, the script spawns ComfyUI locally, logs to `.qa_logs/comfyui_ondemand.log`, runs the batch, and **terminates ComfyUI cleanly** on exit (including on errors or `Ctrl+C`).
- If you already started ComfyUI yourself, the scripts reuse it without stopping your session.

### Lifecycle Flags & Configuration

| Flag / Setting | Purpose |
|---|---|
| `comfy_main_py` (`tools/comfyui/config.json`) | Default path to `ComfyUI/main.py` (`C:/Users/admin/Documents/comfy/ComfyUI/main.py`). |
| `launch_args` (`tools/comfyui/config.json`) | Extra flags passed when auto-starting (default `["--fp16-vae"]`). |
| `startup_timeout_secs` (`tools/comfyui/config.json`) | Max seconds to wait for `/system_stats` (default `120`). |
| `COMFYUI_MAIN_PY` env var or `--comfy-main <path>` | Override the `ComfyUI/main.py` path per run. |
| `--keep-alive` | Leave an auto-started ComfyUI server running after the script exits (useful when iterating on prompts). |
| `--no-autostart` | Disable auto-start and require an already-running ComfyUI server (e.g., remote host). |

### Models & Optional Custom Nodes Checklist

| Component | Recommended Choice | Install Path / Source |
|---|---|---|
| **Base Checkpoint** *(pick 1)* | **DreamShaper XL v2.1 Turbo** *(fast 6–8 steps, CFG 2.0)* or **Animagine XL 3.1** / **Western Cartoon XL** *(steps 24, CFG 6.5)* | `ComfyUI/models/checkpoints/` |
| **Style Locking** *(recommended)* | `ComfyUI_IPAdapter_plus` + `ip-adapter-plus_sdxl_vit-h.safetensors` | Install via ComfyUI Manager |
| **GPU Alpha Cutout** *(recommended)* | `ComfyUI-Inspyrenet-Rembg` | Install via ComfyUI Manager |
| **Seamless Hex Tiling** *(optional)* | `ComfyUI-Seamless-Tiling` | Install via ComfyUI Manager |

> **Zero-node fallback works out of the box:** If you haven't installed IP-Adapter or Inspyrenet yet, `--workflow auto` automatically falls back to `sdxl_base.json` + Pillow edge-connected background stripping (keeping interior white armor highlights intact).

## 2. Asset Profiles (Matches `scripts/ui/asset_library.gd`)

| Profile | Output Spec | Padding | Target Asset Folders |
|---|---|---|---|
| `sprite_transparent` | `512×512` RGBA PNG | 10% | `assets/portraits/`, `assets/aliens/`, `assets/geoscape/`, `assets/icons/resources/` |
| `icon_skill` | `512×512` RGBA PNG | 10% | `assets/icons/skills/`, `assets/icons/gear/` |
| `comic_panel` | `320×320` RGB PNG | 0% | `assets/comics/challenges/`, `assets/comics/ufos/` *(strict `<= 320px` QA rule)* |
| `hex_tile_opaque` | `512×512` RGB PNG | 0% | `assets/tiles/hex/*.png` |
| `hex_tile_seamless` | `512×512` RGB PNG | 0% | `assets/tiles/hex/ground_seamless.png`, `fog_seamless.png` |

## 3. Quickstart Commands

```powershell
# 1. Offline pipeline self-test (no ComfyUI required)
python tools/generate_art_comfyui.py --self-test

# 2. Check live ComfyUI connection, GPU VRAM, checkpoints & custom nodes
python tools/generate_art_comfyui.py --check

# 3. Preview compiled prompts & workflow selection offline
python tools/generate_art_comfyui.py --batch tools/comfyui/art_jobs.example.json --dry-run

# 4. Generate a single custom gear icon (override checkpoint if needed)
python tools/generate_art_comfyui.py `
  --profile icon_skill `
  --prompt "chunky futuristic cyan EMP grenade with glowing rings" `
  --output assets/icons/gear/emp_grenade_mk2.png `
  --checkpoint your_sdxl_model.safetensors

# 5. Generate a single 320x320 comic panel
python tools/generate_art_comfyui.py `
  --profile comic_panel `
  --prompt "goofy green alien botanist watering a glowing magenta space fern" `
  --output assets/comics/challenges/curious_alien_botanist.png `
  --force

# 6. Run a full batch manifest (copy art_jobs.example.json -> art_jobs.json first)
python tools/generate_art_comfyui.py --batch tools/comfyui/art_jobs.json
python tools/generate_art_comfyui.py --batch tools/comfyui/art_jobs.json --only gear_breacher_scattergun --force

# 7. After generating art, re-import into Godot and verify all QA gates
python tools/run_tests.py
```

### Turbo Checkpoint Preset (`config.json`)
If using **DreamShaper XL Turbo**, set these in `tools/comfyui/config.json`:
```json
"steps": 8,
"cfg": 2.0,
"sampler_name": "dpmpp_sde",
"scheduler": "karras"
```

## 4. Style Bible Guardrails (Built Into `config.json`)
- **Outlines:** Bold dark-navy comic ink (`#101928`)
- **Palette:** Assault `#E63946` (visor `#FFB703`), Sniper `#3A86FF`, Tech `#00D4FF`, Envoy `#9B5DE5` (`#FFD166`), Alien Green `#7AE582`, Star-Crystal `#E040FB`, Slate `#2B3A4E`
- **No baked-in text:** Never prompt text, labels, speech bubbles, or UI borders — all captions and bursts are localized dynamically in Godot (`Loc`).

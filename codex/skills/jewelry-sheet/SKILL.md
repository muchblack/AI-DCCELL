---
name: jewelry-sheet
description: >-
  Generate jewelry design sheets and manufacturing technical reference sheets
  with the built-in image generation tool. Three modes: convert an uploaded
  jewelry photo into a manufacturing sheet, design a piece around an uploaded
  gemstone photo, or design a piece from text-only design elements. Use for
  飾品設計, 珠寶設計圖, 金工製作圖, 蠟雕參考圖, 寶石設計, jewelry design,
  jewelry technical sheet.
metadata:
  short-description: Jewelry design and manufacturing sheets
---

# Jewelry Sheet

Turn a jewelry request into one landscape image via the built-in image
generation tool, using a fixed prompt template per mode.

## 1. Pick the mode

| Input | Mode | Template |
|---|---|---|
| Photo of an existing jewelry piece | techsheet | [references/techsheet.md](references/techsheet.md) |
| Photo of a loose gemstone | gem | [references/gem-design.md](references/gem-design.md) |
| No image, only design elements | element | [references/element-design.md](references/element-design.md) |

Inspect any provided image with `view_image` first. If it is unclear whether
the photo shows a finished piece or a loose stone, ask the user. Never switch
mode silently.

## 2. Fill the brief

Read the chosen template and replace every `{...}` with the user's request.
Keep the template text otherwise unchanged.

- gem mode: the stone's real size (mm) is required for a fitting setting.
  If the user gave none, ask once; if they still do not know, proceed with
  the photo-based estimate labeled ESTIMATED and say so in the report.
- Blank optional fields: use the template's stated default.
- Labels stay in English even when the user writes in Chinese.
- Add `Landscape orientation.` to the prompt; the tool has no size option.

## 3. Generate

- One generation call per request. No retries unless the user asks.
- techsheet / gem modes: pass the uploaded image as the reference image.
- Output dir: `<folder of the uploaded image>/output/` (techsheet / gem), or
  `<cwd>/output/` (element). Create it with `mkdir -p` if missing.
- Copy the result from `~/.codex/generated_images/...` into the output dir
  as `jewelry-<mode>-<YYYYMMDD-HHMM>.png`. Also save the exact submitted
  prompt next to it as the same name with `.prompt.md`.

## 4. Self-check the image

Inspect the output with `view_image` and report each item as OK / ISSUE:

1. Mode fidelity: techsheet keeps category and design; gem keeps the stone's
   shape, cut and color; element shows every requested element.
2. View consistency: bail, clasp, settings and silhouette match across the
   render and every view.
3. Dimension arrows: each arrow spans what its label claims (e.g. does H
   include the bail?).
4. Labels: ESTIMATED / PROPOSED present where required; text legible, no
   garbled words.

Report issues only. Do not regenerate automatically.

## 5. Report

Reply in the user's language: output path, prompt path, mode, self-check
results, and a reminder that all dimensions on the image are design
references and must be verified before fabrication.

## Chaining

A sheet from gem or element mode can be fed back as the uploaded photo for
techsheet mode to get a manufacturing sheet. Offer this when the user is
happy with a design.

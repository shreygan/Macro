#!/usr/bin/env python3
"""Checks every Evals/meals/<id>/meal.json. Run: python3 Macro/Debug/Evals.bundle/validate.py"""

import json
import struct
import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).parent / "meals"
KINDS = {"restaurant", "packaged", "homemade", "drink", "notFood"}
BASES = {"label", "restaurant", "weighed", "recipe", "estimate"}
MACROS = ["calories", "protein", "carbs", "fat", "fiber"]
PHOTO_TYPES = {".jpg", ".jpeg", ".heic", ".png"}
MAX_PHOTO_MB = 5


GPS_IFD_TAG = 0x8825
STRIP_HINT = "strip it with: swift Tools/Evals/strip-gps.swift <photo>"


def tiff_has_gps(data, start):
    order = data[start:start + 2]
    if order not in (b"II", b"MM"):
        return False
    endian = "<" if order == b"II" else ">"
    try:
        ifd = start + struct.unpack(endian + "I", data[start + 4:start + 8])[0]
        count = struct.unpack(endian + "H", data[ifd:ifd + 2])[0]
        for index in range(count):
            entry = ifd + 2 + index * 12
            if struct.unpack(endian + "H", data[entry:entry + 2])[0] == GPS_IFD_TAG:
                return True
    except struct.error:
        return False
    return False


def has_gps(photo):
    data = photo.read_bytes()
    if b"GPSLatitude" in data or b"GPSLongitude" in data:
        return True
    position = data.find(b"Exif\x00\x00")
    while position != -1:
        if tiff_has_gps(data, position + 6):
            return True
        position = data.find(b"Exif\x00\x00", position + 1)
    chunk = data.find(b"eXIf")
    return chunk != -1 and tiff_has_gps(data, chunk + 4)


def number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and value >= 0


def check_macros(label, values, errors, warnings):
    for key in MACROS[:4]:
        if not number(values.get(key)):
            errors.append(f"{label}: '{key}' missing or negative")
    if "fiber" in values and not number(values["fiber"]):
        errors.append(f"{label}: 'fiber' must be a number ≥ 0")
    if all(number(values.get(k)) for k in MACROS[:4]):
        computed = 4 * values["protein"] + 4 * values["carbs"] + 9 * values["fat"]
        calories = values["calories"]
        if calories > 50 and abs(computed - calories) / calories > 0.2:
            warnings.append(
                f"{label}: {calories:g} kcal but 4/4/9 gives {computed:g} (alcohol or a typo?)"
            )


def check_drink_fields(label, item, kind, errors, warnings):
    if "drink" in item and not isinstance(item["drink"], bool):
        errors.append(f"{label}: 'drink' must be true or false")
    is_drink = item.get("drink", kind == "drink")
    for key, limit in (("caffeineMg", 1000), ("abv", 100)):
        if key not in item:
            continue
        value = item[key]
        if not number(value) or value > limit:
            errors.append(f"{label}: '{key}' must be a number from 0 to {limit}")
            continue
        if not is_drink:
            warnings.append(f"{label}: '{key}' on an item that isn't a drink (set \"drink\": true?)")
    valid = lambda key, limit: number(item.get(key)) and item[key] <= limit
    if valid("caffeineMg", 1000) and item["caffeineMg"] > 600:
        warnings.append(f"{label}: {item['caffeineMg']:g} mg caffeine is very high (typo?)")
    if valid("abv", 100) and item["abv"] > 70:
        warnings.append(f"{label}: {item['abv']:g}% ABV is very high (typo?)")
    if item.get("drink") is True and kind != "drink" and "grams" not in item:
        warnings.append(f"{label}: drink without 'grams' (ml), so its amount can't be scored")
    if is_drink and valid("abv", 100) and number(item.get("grams")) and number(item.get("calories")):
        alcohol_kcal = item["grams"] * item["abv"] / 100 * 0.789 * 7
        if alcohol_kcal > 20 and item["calories"] < alcohol_kcal * 0.9:
            warnings.append(
                f"{label}: {item['calories']:g} kcal is less than the alcohol alone "
                f"(~{alcohol_kcal:.0f} kcal at {item['abv']:g}% in {item['grams']:g} ml)"
            )


def validate(folder):
    errors, warnings = [], []
    path = folder / "meal.json"
    if not path.exists():
        return [f"no meal.json"], warnings
    try:
        meal = json.loads(path.read_text())
    except json.JSONDecodeError as error:
        return [f"invalid JSON: {error}"], warnings

    if meal.get("id") != folder.name:
        errors.append(f"id '{meal.get('id')}' doesn't match folder name '{folder.name}'")
    if not meal.get("name"):
        errors.append("name is empty")
    kind = meal.get("kind")
    if kind not in KINDS:
        errors.append(f"kind must be one of {sorted(KINDS)}")

    photos = meal.get("photos") or []
    if not 1 <= len(photos) <= 5:
        errors.append("needs 1–5 photos")
    for name in photos:
        photo = folder / name
        if not photo.exists():
            errors.append(f"photo '{name}' not found")
        elif photo.suffix.lower() not in PHOTO_TYPES:
            errors.append(f"photo '{name}' isn't jpg/heic/png")
        elif photo.stat().st_size > MAX_PHOTO_MB * 1_000_000:
            warnings.append(f"photo '{name}' is over {MAX_PHOTO_MB} MB")
    prompt_photos = [
        name for prompt in meal.get("prompts") or [] for name in prompt.get("photos") or []
    ]
    for name in sorted(set(prompt_photos) - set(photos)):
        if not (folder / name).exists():
            errors.append(f"prompt photo '{name}' not found")
    extra = {
        p.name for p in folder.iterdir()
        if p.suffix.lower() in PHOTO_TYPES and p.name not in photos and p.name not in prompt_photos
    }
    for name in sorted(extra):
        warnings.append(f"photo '{name}' is in the folder but not listed")
    for photo in sorted(p for p in folder.iterdir() if p.suffix.lower() in PHOTO_TYPES):
        if has_gps(photo):
            errors.append(f"photo '{photo.name}' has GPS location data; {STRIP_HINT}")

    captured = (meal.get("context") or {}).get("capturedAt")
    if captured:
        try:
            if datetime.fromisoformat(captured).tzinfo is None:
                errors.append("capturedAt needs a time zone offset, e.g. -07:00")
        except ValueError:
            errors.append(f"capturedAt '{captured}' isn't ISO 8601")

    truth = meal.get("truth")
    if kind == "notFood":
        if truth:
            warnings.append("notFood meals don't need truth")
    elif not truth:
        errors.append("truth is required")
    else:
        if truth.get("basis") not in BASES:
            errors.append(f"truth.basis must be one of {sorted(BASES)}")
        items = truth.get("items") or []
        total = truth.get("total")
        if not items and not total:
            errors.append("truth needs items, total, or both")
        for index, item in enumerate(items):
            label = f"item {index + 1} ({item.get('name') or 'unnamed'})"
            if not item.get("name"):
                errors.append(f"{label}: name is empty")
            check_macros(label, item, errors, warnings)
            check_drink_fields(label, item, kind, errors, warnings)
        if total:
            check_macros("total", total, errors, warnings)
        if items and total:
            for key in MACROS:
                summed = sum(item.get(key, 0) for item in items)
                expected = total.get(key, 0)
                if abs(summed - expected) > max(1, 0.02 * expected):
                    errors.append(f"items sum to {summed:g} {key} but total says {expected:g}")

    prompts = meal.get("prompts") or []
    if not 1 <= len(prompts) <= 8:
        errors.append("needs 1–8 prompts")
    seen = set()
    for prompt in prompts:
        prompt_id = prompt.get("id")
        if not prompt_id:
            errors.append("a prompt has no id")
        elif prompt_id in seen:
            errors.append(f"prompt id '{prompt_id}' is repeated")
        seen.add(prompt_id)
        if not isinstance(prompt.get("text"), str):
            errors.append(f"prompt '{prompt_id}': text must be a string (\"\" for photo only)")
        for index, item in enumerate(prompt.get("addedItems") or []):
            label = f"prompt '{prompt_id}' added item {index + 1} ({item.get('name') or 'unnamed'})"
            if not item.get("name"):
                errors.append(f"{label}: name is empty")
            check_macros(label, item, errors, warnings)
            check_drink_fields(label, item, kind, errors, warnings)
        if "photos" in prompt and not 1 <= len(prompt["photos"] or []) <= 5:
            errors.append(f"prompt '{prompt_id}': photos needs 1–5 names")
        if prompt.get("addedItems") and kind == "notFood":
            errors.append(f"prompt '{prompt_id}': notFood meals can't add items")
        portion = prompt.get("portion", 1)
        if not number(portion) or portion == 0:
            errors.append(f"prompt '{prompt_id}': portion must be > 0")
        if prompt.get("useContext") is False and not meal.get("context"):
            warnings.append(f"prompt '{prompt_id}': useContext false but the meal has no context")
    texts = [p.get("text") for p in prompts]
    if len(texts) != len(set(map(str, texts))) and not any("useContext" in p or "photos" in p for p in prompts):
        warnings.append("two prompts have the same text")

    return errors, warnings


def main():
    folders = sorted(p for p in ROOT.iterdir() if p.is_dir() and not p.name.startswith("_"))
    if not folders:
        print("No meals yet. Copy meals/_template to meals/<id>/ to start.")
        return 0
    failed = 0
    prompt_count = 0
    for folder in folders:
        errors, warnings = validate(folder)
        try:
            prompt_count += len(json.loads((folder / "meal.json").read_text()).get("prompts", []))
        except Exception:
            pass
        status = "✗" if errors else ("!" if warnings else "✓")
        print(f"{status} {folder.name}")
        for message in errors:
            print(f"    error: {message}")
        for message in warnings:
            print(f"    warning: {message}")
        failed += bool(errors)
    print(f"\n{len(folders)} meals, {prompt_count} prompts, {failed} with errors")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())

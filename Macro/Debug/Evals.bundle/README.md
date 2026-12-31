# AI estimation evals

Real meals with known nutrition, used to tune the estimation prompt (see `Plans/notes/ai-estimation.md`, Phase 2). The `.bundle` name makes Xcode copy this folder into Debug builds as one item; Release builds exclude it (`EXCLUDED_SOURCE_FILE_NAMES`), so it never ships. Run the evals from Settings → Debug → AI Evals.

## Adding a meal
1. Copy `meals/_template/` to `meals/<id>/` (kebab-case, e.g. `trader-joes-orange-chicken`).
2. Add 1–5 photos to the folder, named in the order you'd attach them (`1.jpg`, `2.jpg` …). Meal and label folders are gitignored because the repo is public; only the templates are committed. Strip their GPS location anyway: `swift Tools/Evals/strip-gps.swift Macro/Debug/Evals.bundle/meals/<id>/*`. It doesn't re-encode, so pixels stay identical; location context for a prompt belongs in `meal.json`.
3. Fill in `meal.json` (the `$schema` line gives autocomplete and checks in VS Code / Xcode-adjacent editors).
4. Run `python3 Macro/Debug/Evals.bundle/validate.py` from the repo root. It fails on any photo that still has GPS data.
5. Rebuild the app so the new meal is in the bundle, then tap ••• → Reload Meals on the eval screen if it was already open.

## Fields
- **name**: what it really is, for reading results. Never sent to the model.
- **kind**: `restaurant`, `packaged`, `homemade`, `drink`, or `notFood` (a non-food photo; the model should say so, no truth needed).
- **tags**: free labels to slice results by (`multi-item`, `sauce`, `low-light`, `partly-eaten` …).
- **context**: what the app would know: `locationName` (as the app shows it) and `capturedAt` (ISO 8601 with offset). Leave out what the app wouldn't have.
- **truth**: the real values for everything in the photos.
  - `basis`: `label`, `restaurant` (chain's published nutrition), `weighed` (weighed + database values), `recipe`, or `estimate` (your own guess, weakest; keep these few).
  - `items`: per-item breakdown with optional `grams` (ml for drinks). Needed to score how the model splits a meal and sizes portions.
  - Drink fields on items (all optional):
    - `drink`: `true` / `false`. Defaults to `true` for items in a `kind: drink` meal and `false` otherwise. Set it on a drink inside a mixed meal (the soda next to a burger), and `false` to mark a liquid food as a negative case (soup).
    - `grams` on a drink is the **liquid drunk in ml, not the cup size**: visible ice is left out (a 650 ml fountain cup with ice ≈ 455 ml), a sealed can or bottle is its printed size. The drink amount score uses it, so a drink without `grams` isn't scored.
    - `caffeineMg`: caffeine in the whole portion, only for caffeinated drinks. `abv`: alcohol by volume in percent, only for alcoholic drinks. Drink meals without them score as 0 (so a made-up caffeine value counts as an error).
    - Calories on alcoholic drinks include the alcohol (≈ ml × ABV% × 0.789 × 7 kcal), so they won't match 4/4/9; the validator's 4/4/9 warning is expected there.
  - `total`: optional when items are given; if both are given they must agree.
- **prompts** (1–8): each is a separate run, on the meal's `photos` unless it lists its own.
  - `text`: exactly what you'd type. `""` = photos only.
  - `useContext: false`: run without location/time, to measure what context adds.
  - `portion`: truth multiplier when the text says only part was eaten (`0.5` for "had half").
  - `addedItems`: extra truth items for this prompt only, when the text adds food the photos don't show ("also a spoon of ghee"). Added before `portion` is applied.
  - `photos`: this prompt's photos instead of the meal's, e.g. `["1.jpeg", "2.png"]` to add a label photo that only this prompt gets (the other prompts stay comparable with earlier runs).

## What makes a good set
- ~20 meals to start, roughly a third each restaurant / packaged / homemade, plus a drink or two and one `notFood`.
- Drinks: cover fill levels (the same glass at two levels), ice, sealed cans and bottles, cocktails, caffeine and alcohol, a drink inside a meal, and liquid foods that aren't drinks (soup, cereal with milk).
- Vary the prompts the way real typing varies: nothing, two words, a full description, a correction ("no cheese", "half").
- Some hard ones on purpose: sauces and oils, mixed dishes, a partly eaten plate, bad lighting, two photos from different angles.
- Photos straight from the camera are fine; the framework scales them. Check location metadata before committing if that matters to you (the eval uses `context`, not the photo's GPS).

## Labels (Scan Nutrition Label, Phase 6)
`labels/<id>/` holds one product's nutrition label: photos + `label.json` (template in `labels/_template`). Truth is what Add Food should end up with after a scan, not what the model returns.
- **kind**: `food` or `drink`. **format**: `us`, `canada` or `eu` (EU-style carbs exclude fibre).
- **truth.serving**: the serving as the app should fill it: `amount` (fractions as 2-decimal numbers, 2/3 → 0.67), `unit` + `plural`, `weight` + `weightUnit` (`g`, or `ml` for drinks; `null` when the label doesn't print it).
- **truth.calories / protein / carbs / fat / fiber**: per serving; `carbs` = total incl. fibre (EU: printed carbohydrate + fibre). `null` = not on the label, must come back blank.
- **truth.caffeine / abv**: only when printed. **conversions**: app-side conversions that must happen (`fiberAddedToCarbs`, `kjToKcal`, `per100g`).
- **cases**: each is one scan of the listed `photos`; a case's `truth` overrides only the fields it lists (e.g. a photo that shows only half the label).
- Photos: full resolution, straight from the camera (HEIC is fine). Strip GPS as for meals.

## Getting results
- Every run is saved on the phone in the app's `Documents/EvalRuns/`. With the iPhone connected, run `Tools/Evals/pull-eval-runs.sh` to copy them into `Ω Extra/Eval Runs/`.
- Or tap the share button on the Saved Run row to AirDrop the file.

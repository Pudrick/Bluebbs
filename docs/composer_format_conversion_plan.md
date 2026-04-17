# Composer Format Conversion Plan

## Background

The current composer pipeline in BlueFish stores editor content as Quill delta and exports it to HTMLV3 before submit.

Relevant existing code:

- `lib/viewModels/rich_text_composer_controller.dart`
- `lib/services/composer/html_export_service.dart`
- `lib/services/composer/pre_send_delta_post_processor.dart`
- `lib/services/composer/jsonV3_convert.ts`
- `playground/post_format_example.json`

The TypeScript file is useful as a rule reference, but it depends on Tiptap and the Node/JS runtime, so it is not suitable as the Flutter runtime implementation.

## Goal

Implement composer-side format conversion in pure Dart so the app can export:

1. `htmlV3`
2. `jsonV3`
3. request `content`
4. serialized `format`

## Proposed Direction

Use a staged conversion pipeline:

1. `Quill delta -> raw html`
2. `raw html -> normalized intermediate Dart model`
3. `normalized intermediate model -> htmlV3 / jsonV3 / content / format`

Reasons:

- The project already has a stable `delta -> raw html` exporter.
- The sample format is defined around HTMLV3, JSONV3, and request `content`.
- This keeps Flutter runtime independent from Node/Tiptap.
- `htmlV3`, `jsonV3`, and `content` can be generated from the same normalized structure, which reduces drift.

## Progress Status

### Completed

- Added a normalized intermediate rich text document model:
  - `lib/models/composer/composer_normalized_rich_text_document.dart`
- Refactored `HtmlExportService` so HTML export now goes through:
  - `delta -> raw html -> normalized intermediate document -> html`
- Exposed the normalized intermediate document in:
  - `lib/viewModels/rich_text_composer_controller.dart`
- Added tests that cover:
  - normalized document construction from delta output
  - raw html normalization into the shared intermediate document
  - regression coverage for existing HTML export behavior
- Added a pure Dart JSONV3 exporter:
  - `lib/services/composer/json_v3_export_service.dart`
- Added a pure Dart content exporter:
  - `lib/services/composer/content_export_service.dart`
- Exposed JSONV3 preview/export in:
  - `lib/viewModels/rich_text_composer_controller.dart`
  - `playground/composer_html_preview.dart`
- Exposed content preview/export in:
  - `lib/viewModels/rich_text_composer_controller.dart`
  - `playground/composer_html_preview.dart`
- Added JSONV3 tests that cover:
  - sample-like HTMLV3 -> JSONV3 conversion
  - text marks and textStyle export
  - hard break export
  - custom `details` node export
- Added content export tests that cover:
  - sample-like normalized document -> content HTML conversion
  - background color / bold / hard break rendering
  - `details` render HTML export

### Not Started Yet

- final `format` serialization
- submit payload integration beyond `bodyHtml`

## Phased Delivery

### Phase 1: jsonV3 export

Focus only on converting the normalized intermediate document into `jsonV3`.

Deliverables:

- Add a pure Dart service for `normalized intermediate document -> jsonV3`
- Add a JSONV3 result model if needed
- Expose JSONV3 preview/export in the composer preview playground
- Add fixture-driven tests using `playground/post_format_example.json`
- Add focused unit tests for the supported nodes

Initial node scope:

- `p`
- `h1`
- `h2`
- `ol`
- `ul`
- `li`
- `hr`
- inline bold / italic / underline / strike
- `span` color style
- paragraph text alignment
- normal link
- card link
- empty paragraph

Notes:

- Image handling is still explicitly deferred for now.
- Current JSONV3 export skips image TODO/comment nodes until image JSONV3 mapping is defined.
- Custom BlueFish embeds should keep following the existing export path until the HTMLV3 shape is fully defined.

### Phase 2: request content export

Build the request-facing `content` field from the same normalized intermediate structure.

Current status:

- Implemented as `lib/services/composer/content_export_service.dart`
- Preview wired into the composer playground
- Current content output follows the sample-style render HTML dialect for:
  - paragraph / heading / list / divider
  - text align wrappers
  - text marks and color styling
  - normal link and card link
  - empty paragraph
  - `details`
- Image content export is still intentionally deferred

Notes:

- `content` is not the same as `jsonV3`.
- Based on the sample data, `content` is render-oriented HTML, while `format.jsonV3` is structural editor data.

### Phase 3: format serialization and submit integration

Add a submit model that contains:

- `htmlV3`
- `jsonV3`
- `content`
- `format`
- `imgList`
- `videoInfo`

Then integrate it into the submit path instead of only storing `bodyHtml`.

## Current HTMLV3 Export Status

`lib/services/composer/html_export_service.dart` does more than plain delta-to-HTML conversion.

It currently includes:

- Quill delta normalization for custom block embeds
- custom embed rendering for details and image placeholder blocks
- HTML normalization with `package:html`
- list marker normalization: `ol/ul -> data-hupu-node`
- divider normalization: `hr -> data-hupu-node`
- anchor normalization:
  - decode encoded href
  - decide `link` vs `cardLink`
  - force `_blank`
  - backfill `title`
- normalized intermediate document construction for later reuse

So the existing HTMLV3 module is not just a raw converter wrapper. It already contains BlueFish-specific post-processing rules.

## Known HTMLV3 Gaps

The current HTMLV3 export is usable, but it is not yet fully canonical relative to the sample and the expected downstream needs.

Known gaps:

- paragraph alignment is not yet normalized into a canonical HTMLV3 form
  - current output still depends on the raw converter behavior
  - the sample expects paragraph-level `style="text-align: ..."`
- card-link structure is not yet canonicalized
  - current delta export usually keeps card links inside a paragraph
  - the sample shows a top-level `cardLink` anchor node
- empty paragraph output is not yet normalized
  - current export may still preserve `<p><br></p>`
  - the sample `format.htmlV3` uses `<p></p>`
- inline mark and style wrapping is not yet canonicalized
  - semantically equivalent output may still differ in tag nesting
  - this matters for later JSONV3/content conversion stability
- no dedicated normalization exists yet for font-size / indent / direction / class-based formatting from the raw converter
- HTMLV3 coverage is currently strongest for:
  - basic text
  - headings
  - lists
  - divider
  - link / cardLink metadata normalization
  - details embed and image placeholder export
- HTMLV3 coverage is still uncertain or intentionally deferred for:
  - canonical image node serialization beyond the current placeholder path
  - full backend-compatible normalization for custom BlueFish embeds
  - deterministic canonical output for all semantically equivalent raw HTML shapes

## Rule Notes

- Default font color and background color should not be emitted when the content uses the default values.
- If the sample explicitly emits default color values but the product requirement says to omit them, the product requirement wins.

## Suggested File Layout

- `docs/composer_format_conversion_plan.md`
- `lib/models/composer/composer_normalized_rich_text_document.dart`
- `lib/services/composer/html_v3_json_v3_export_service.dart`
- `lib/models/composer/composer_submit_formats.dart`
- `test/services/composer/html_v3_json_v3_export_service_test.dart`

## Open Questions For Later Phases

- Whether image nodes should be represented directly in Phase 1 JSONV3
- Whether details/image placeholder custom embeds should map to standard JSONV3 nodes or app-specific extensions
- Whether `content` should reuse HTMLV3 directly or apply another render-oriented normalization layer
- How `imgList` keys should be generated so they match backend expectations

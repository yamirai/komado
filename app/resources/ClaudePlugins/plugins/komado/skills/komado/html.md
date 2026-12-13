# One-page HTML for a komado question

Read this before you attach HTML to a question card. The person deciding reads the card in the
komado app; the HTML sits next to it and shows what words alone do not: pictures of the options
side by side. Attach HTML only when a picture helps; a choice that a line of text settles needs none.

## The two pages

| Card field | Template | Example | Shows |
| --- | --- | --- | --- |
| `explainer` | `templates/explainer.html` | `examples/explainer.html` | The whole question: what to decide, where things stand, every option as a picture with the recommended one marked and its reason, and the comparison |
| `options[].html` | `templates/sample.html` | `examples/sample-a.html`, `examples/sample-b.html` | One option as it would look: a mock of the screen, text or structure, with what it changes marked |

Make the explainer first. Add samples when each option needs a closer look; make one per option,
all from the same template. The examples show the amount of text and the level of detail to aim
for; take their form, not their subject.

## How komado shows them

- In a column beside the card, 320 to 440 pixels wide; tabs switch between the explainer and the
  samples. The page must fit that width without scrolling sideways.
- In light or dark appearance, following the Mac. The templates' colors follow it; keep them.
- Possibly with the network off, by the reader's setting. The page must not load anything from
  outside: no web fonts, scripts, stylesheets or images by URL.
- The page cannot move to another page or submit a form. Links open in the browser only after the
  reader confirms; anchors within the page work.
- At most 2 MB per file.
- The answer is sent from the card, never from the page.

## How to write it

- **Say first what you need decided.** The box at the top states the one decision as a question,
  how to answer ("Choose one of A to C") and that the answer is sent from the card in komado. The
  reader must know what is asked before reading anything else.
- **Start from the premises.** Before the options, explain where things stand in two to four plain
  sentences: what is being built, what happened, and why this has to be decided now. Then show
  the current state as a picture and list the few facts and constraints the decision rests on.
  Assume the reader does not know the work in progress.
- **Show it rather than tell it.** Outside the premises, give every section a diagram: a wireframe
  for a layout, before and after for a change, a flow for steps, bars for numbers, and inline SVG
  for anything else. Use the same kind of picture for every option, so they can be compared at a
  glance.
- **Keep the words few.** Apart from the premises, write short sentences of one line and bullets of
  a few words, at most three bullets in a block. Use plain words and explain a term the reader
  may not know in a few words. Do not repeat what the card already says; evidence stays in the
  card's `evidence` unless it is a picture.
- **Match the card.** Use the card's language (also in `<html lang>`), its option IDs and labels,
  and mark as recommended only the option the card recommends, with the card's `recommendReason`
  as its one-line reason under that option.
- **Keep to the three roles of color.** Gray for structure; blue (`.rec`, `.badge`, the decision
  box) only for what the reader is asked and the recommended option; amber (`.changed`) only for
  what an option changes; red (`.bad`) only for a weak point. Do not add other colors.
- **Compare in one table.** Put the options as columns and the criteria as rows, two to five
  criteria that matter to this decision, with a mark (◎ ○ △ ×) and a few words in each cell, a small
  bar for a number, the recommended column tinted and starred, and a line that says what the marks
  mean.
- **Mark what changes.** In pictures, mark the part an option changes with `.changed`; in samples,
  every option keeps the same mock size and layout so only the changed parts differ.
- **Do not rely on color alone.** Pair colors with a symbol or a word (◎ ○ △ ×, "Recommended").

## How to build the file

- Copy a template, keep its `<style>` and its order of sections, replace every bracketed text and
  delete the parts you do not use. Add styles only inside that `<style>`.
- Draw diagrams with the template's parts or inline `<svg>` with a `viewBox`, colored through the
  template's variables (`var(--accent)`, `var(--change)`, `currentColor`) so they work in both
  appearances.
- **Embed every image in the file as a `data:` URI.** komado uploads the HTML file alone, so an
  image given by a relative path, a local path or a URL is a broken image for the reader. Write it
  as `<img src="data:image/png;base64,…" alt="…">` (PNG, JPEG or WebP), making the base64 text
  with `base64 -i <image>`; the same goes for an image in CSS. Base64 makes an image a third
  larger, so shrink or crop a screenshot to what matters and keep the file under 2 MB.
- Use no JavaScript and no forms.
- Write the file inside the session's working directory, in a directory git ignores (check with
  `git check-ignore -q <directory>`), since komado reads files only inside the working directory.
  If there is none, ask the engineer where to put it.
- Never put secrets or personal data in the page. Use made-up sample data.

## Before sending

- [ ] The decision box comes first: one decision, how to answer, and that the answer is sent from the card.
- [ ] The premises explain in two to four sentences why this is being decided, before any option.
- [ ] Every option has the same kind of picture; samples share one layout.
- [ ] Outside the premises, no block has more than three bullets or a paragraph of more than two lines.
- [ ] Option IDs, labels, the recommendation and `<html lang>` match the card.
- [ ] Only gray, blue for the ask and the recommendation, amber for changes and red for weak points.
- [ ] No bracketed placeholder from the template is left.
- [ ] Every image is a `data:` URI; nothing loads by `http`, `//`, a relative path or `@import`; there is no `<script>`; the file is under 2 MB.
- [ ] Give the file in the card as `{"path": "<file>"}`.

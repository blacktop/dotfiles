// Dynamic-workflow template for reviewing ratatui TUI codebases.
// Treat as a template: tune `DIMENSIONS`, severity threshold, and prompts
// to the codebase before running. Invoke via the Workflow tool with
// args: { path: "src/" } (defaults to "src/").
//
// Pattern: fan-out one reviewer per TUI dimension, then one verifier per
// dimension that tries to refute its findings as soon as the review completes
// (pipeline, no barrier). A finding without a verdict is returned as unverified, and a
// dimension whose review failed is named, so neither reads as a clean result.

export const meta = {
  name: 'ratatui-tui-review',
  description: 'Review ratatui TUI code across 5 dimensions, adversarially verify findings',
  whenToUse: 'After substantial ratatui changes or before shipping a TUI release',
  phases: [
    { title: 'Review', detail: 'one reviewer per TUI dimension' },
    { title: 'Verify', detail: 'one verifier per dimension tries to refute its findings' },
  ],
}

const target = (args && args.path) || 'src/'

const FINDINGS = {
  type: 'object',
  required: ['findings'],
  properties: {
    findings: {
      type: 'array',
      items: {
        type: 'object',
        required: ['file', 'line', 'title', 'detail', 'severity'],
        properties: {
          file: { type: 'string' },
          line: { type: 'number' },
          title: { type: 'string' },
          detail: { type: 'string' },
          severity: { type: 'string', enum: ['critical', 'major', 'minor'] },
        },
      },
    },
  },
}

const VERDICTS = {
  type: 'object',
  required: ['verdicts'],
  properties: {
    verdicts: {
      type: 'array',
      items: {
        type: 'object',
        required: ['index', 'isReal', 'reason'],
        properties: {
          index: { type: 'integer' },
          isReal: { type: 'boolean' },
          reason: { type: 'string' },
        },
      },
    },
  },
}

const DIMENSIONS = [
  {
    key: 'architecture',
    prompt: `TEA (Elm Architecture) compliance: single App/Model owning all state,
all mutations routed through update() via a Message/Action enum, view/render
functions take &self and perform no mutation or business logic, no rendering
from update. Flag state scattered across globals or rendered widgets.`,
  },
  {
    key: 'terminal-safety',
    prompt: `Terminal restoration and panics: uses ratatui::run() or init()/restore()
(which install a terminal-restoring panic hook) rather than hand-rolled raw-mode
setup without a hook; color_eyre::install() runs BEFORE terminal init; no
unwrap()/expect()/panic! outside tests; raw mode restored on every exit path
including errors propagated with ?.`,
  },
  {
    key: 'styling',
    prompt: `Styling rules: Stylize trait helpers (.bold(), .cyan(), .dim()) over
verbose Style::default().fg(...) chains; no hardcoded Color::White/Color::Black
(breaks light/dark terminals); consistent palette usage; text wrapped before
rendering into constrained areas.`,
  },
  {
    key: 'events',
    prompt: `Event handling: async apps use crossterm EventStream + tokio::select!
(never blocking event::read() inside async); sync apps poll with timeout when
animating; animations (e.g. tui-shimmer) driven by a tick event with phase
stored in the model, not wall-clock reads inside render; key handling covers
both press and repeat where it matters; quit always reachable.`,
  },
  {
    key: 'rendering-perf',
    prompt: `Render performance: no heavy allocation or I/O inside the draw closure;
layout-cache feature not accidentally disabled via default-features = false;
image protocols queried once at startup (Picker::from_query_stdio) with
StatefulImage reuse, never re-encoding per frame; widgets rebuilt cheaply or
cached when expensive.`,
  },
]

phase('Review')
const results = await pipeline(
  DIMENSIONS,
  (d) =>
    agent(
      `Review the ratatui TUI code under ${target} for ${d.key} issues.
${d.prompt}
Read the relevant source files. Report only concrete issues with exact
file:line locations — no speculation about code you did not read.`,
      { label: `review:${d.key}`, phase: 'Review', schema: FINDINGS },
    ),
  async (review, d) => {
    if (!review) return null
    if (!review.findings.length) return []
    const listed = review.findings
      .map((f, i) => `${i}. "${f.title}" at ${f.file}:${f.line} — ${f.detail}`)
      .join('\n')
    const result = await agent(
      `Adversarially verify these ${d.key} findings in a ratatui codebase.
${listed}
For each one, read the file and try to REFUTE it: is the code actually fine,
is the pattern intentional, or does the issue not exist at that location?
Return one verdict per finding, with its number as index. Default to
isReal=false if you cannot confirm it from the code.`,
      { label: `verify:${d.key}`, phase: 'Verify', schema: VERDICTS },
    ).catch(() => null)
    const verdicts = new Map((result ? result.verdicts : []).map((v) => [v.index, v]))
    return review.findings.map((f, i) => ({
      ...f,
      dimension: d.key,
      verdict: verdicts.get(i) || null,
    }))
  },
)

const failedDimensions = DIMENSIONS.filter((_, i) => !results[i]).map((d) => d.key)
const findings = results.flat().filter(Boolean)
const confirmed = findings.filter((f) => f.verdict && f.verdict.isReal)
const unverified = findings.filter((f) => !f.verdict)
const refuted = findings.length - confirmed.length - unverified.length
log(`${confirmed.length} confirmed, ${refuted} refuted, ${unverified.length} unverified`)
if (failedDimensions.length) log(`Not reviewed: ${failedDimensions.join(', ')}`)

return {
  target,
  confirmed,
  unverified,
  failedDimensions,
  summary: {
    critical: confirmed.filter((f) => f.severity === 'critical').length,
    major: confirmed.filter((f) => f.severity === 'major').length,
    minor: confirmed.filter((f) => f.severity === 'minor').length,
  },
}

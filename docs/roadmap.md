# Product Roadmap

This document records intended product milestones. A planned item describes
project direction, not a compatibility promise, until its public API and tests
are complete.

## Version 0.1 - Linux Developer Preview

Status: `Released 2026-07-28`

Version 0.1 establishes the primitive native UI foundation: style resolution,
layout, text, paint commands, SDL3 rendering, hit testing, input, focus,
reference controls, retained scrolling, accessibility semantics, test tooling,
and the language-neutral C ABI.

## Version 0.2 - Native Navigation

Status: `Released 2026-08-01`

The primary Version 0.2 feature is a state-driven navigation layer for native
applications. CBSS already lets applications change state and render a
different component tree. Version 0.2 turns that capability into a small,
consistent navigation surface without importing browser-only routing behavior.

Released capabilities:

- A semantic `Link` primitive with pointer, keyboard, focus-visible, and
  accessibility behavior.
- A navigator with `push`, `replace`, `back`, and `forward` operations.
- A typed destination model that does not require URL strings for ordinary
  in-process screens.
- Navigation-stack state that can be injected into components and replaced by
  an application-owned implementation.
- Focus transfer and restoration when the active screen changes.
- Dirty-domain integration so navigation updates only affected UI instead of
  rebuilding unrelated state by default.
- Optional transition hooks that request continuous frames only while a
  transition is active.
- Platform adapters for external URLs and application deep links.
- Headless navigation tests plus optional SDL3 integration coverage.

### ARC Ownership And Widget Lifecycle

Version 0.2 must also close the ownership gap between the documented ARC
model and the reference-control implementation. ARC remains CBSS's strict
release-verification baseline. ORC compatibility is tested as a safety net,
but cycle collection must not be used to hide an ownership cycle in the
runtime.

This work is a Version 0.2 release gate:

- Remove owning `UiRoot` back-references from public and internal component
  handles. Handles use `NodeId`, component state, or explicitly non-owning
  `{.cursor.}` access whose lifetime is bounded by the owning `UiRoot`.
- Ensure event-registry closures cannot form
  `UiRoot -> EventRegistry -> closure -> component handle -> UiRoot` cycles.
  Internal handlers capture only the state and stable identifiers they need,
  and receive root-scoped services from dispatch-time context.
- Audit every reference control and widget, including buttons, checkboxes,
  switches, dialogs, details, forms, labels, list boxes, command menus, radio
  sets, select boxes, sliders, tabs, text inputs, and textareas.
- Keep SDL windows, renderers, textures, font systems, native bridge contexts,
  and future GPU resources behind explicit `close`/`destroy` ownership. A
  cycle collector is not a substitute for native-resource lifecycle APIs.
- Document that a component handle is valid only while its owning `UiRoot`
  and node generation remain valid. The C ABI continues to expose opaque
  handles with explicit create/destroy contracts instead of Nim references.

The existing Valgrind checks exercise shared and static C ABI consumers. They
do not by themselves prove that Nim component graphs are cycle-free. Version
0.2 therefore adds a separate ARC widget-lifecycle executable that:

- builds with `--mm:arc -d:release -d:useMalloc` so allocations are visible to
  Valgrind;
- repeatedly creates, mounts, interacts with, closes, rebuilds, and destroys
  `UiRoot` instances containing every reference control and widget;
- exercises registered closures, popup closers, focus changes, clipboard
  callbacks, text composition, and component replacement before destruction;
- runs with full leak reporting and treats definite and indirect leaks,
  invalid reads/writes, double frees, and use-after-free reports as failures;
  and
- runs in CI alongside, but separately from, the C ABI Valgrind consumers and
  the normal discovered ARC test suite.

The lifecycle test must first reproduce the pre-fix ownership cycle and then
pass after the strong back-references are removed. A clean C ABI Valgrind run
alone is not sufficient evidence for this Version 0.2 gate.

**Implementation status (2026-08-01):** Component and node handle root
back-references now use non-owning ARC cursors. The lifecycle probe reproduced
both the general component-handler cycle and a separate direct root capture in
the default context menu before the fixes. Its expanded 16-root workload now
finishes with 23,793 allocations, 23,793 frees, zero bytes in use, and zero
Valgrind errors. Dedicated widget-lifecycle and C ABI Valgrind tasks run as
separate CI steps. Explicit destruction of backend and future GPU resources
remains an ongoing requirement as those resource types are added.

The navigation layer owns UI behavior and history mechanics. Applications still
own route authorization, data loading, persistence, and other business logic.
Screen constructors and destination payloads should remain normal Nim values so
GUI libraries can build higher-level routing conventions without modifying the
CBSS core.

The initial API should remain small and declarative:

```nim
navigator.push(settingsScreen)
navigator.replace(loginScreen)
navigator.back()
```

**Navigation implementation status (2026-08-01):** The typed destination and
history core, stable entry identities, default `push`/`replace`/`back`/`forward`
stack, additive change listeners, dirty-domain metadata, `ViewContext`
injection, replaceable application-owned drivers, and the semantic Link
primitive are implemented with headless tests. Link includes pointer, Enter,
focus, disabled, accessible role, and AT-SPI activation behavior. Focus capture
and restoration are implemented per stable history entry with active-screen
validation and fallback transfer. Retained screen hosting now switches disjoint
prebuilt screen roots without changing NodeIds or growing node/style storage
during repeated history traversal. Inactive screens are excluded from layout,
paint, hit testing, direct events, focus traversal, and accessibility through
`display: none` plus inherited inert state. Generation-checked subtree disposal,
screen unregister/replacement, stale-handle rejection, and bounded node/style
slot reuse are implemented. Transition hooks, platform URL/deep-link adapters,
and optional SDL3 navigation coverage are now implemented. Transition hooks
request deadlines only while active and settle outgoing roots before disposal
or replacement. External URLs use an injected, scheme-restricted platform
adapter. Application deep links validate and decode into typed destinations;
one-shot command-line launch input and a reusable pending-link source contract
cover Linux launch flows and future OS lifecycle bridges. A real-window Wayland
scenario exercises Link activation, transition frames, and deep-link routing.
The Version 0.2 release matrix passed the complete ARC suite, shared and static
C ABI consumers, separate widget and C ABI Valgrind checks, all example link
profiles, both Rust bridges, release benchmarks, real-window Wayland smoke and
large-paste scenarios, and the navigation E2E scenario. The navigation and full
SDL3 demos were also reviewed interactively before release.

### Non-Goals

- SEO, server-side routing, or browser URL compatibility.
- A DOM, browser history clone, or dependency on a WebView.
- Application-specific authorization or data-fetching policy.
- Rebuilding the complete UI tree for every navigation action.
- Forcing one router convention on GUI libraries built above CBSS.

## Version 0.3 - Visual Foundation And Color

Status: `Released in 0.3.0`

Version 0.3 establishes the public visual-surface foundation that independent
libraries can build on. CBSS owns the host contract, placement, composition,
input routing, frame scheduling, and core color model. Charting and other
application-domain libraries remain separate OSS packages. SDL-native visual
asset surfaces that must share CBSS texture, renderer, input, and frame
lifecycles are optional modules shipped within CBSS; they do not make CBSS a
gameplay framework.

Version 0.4 release capabilities:

- Add a type-oriented Nim component authoring layer that remains ordinary Nim
  and preserves LSP completion, navigation, rename, and static checking. Public
  examples use `CBSSComponent` subtypes, `render(self)`,
  `ui.mount(Component(...))`, and `ui.box(self, ownedStyle = ...)`; they do not
  depend on an uppercase proc convention, an untyped component macro, an
  implicit `result` variable, or command-call syntax without parentheses.
- Make component Style DI automatic at the component-root boundary. The caller
  supplies the inherited `style` field, the component supplies `ownedStyle`,
  and CBSS applies the documented component-owned conflict precedence without
  requiring authors to write `injected + owned` expressions in every render
  proc.
- Provide an imported `ui` authoring facade backed by a checked, nested render
  context rather than a process-global `UiRoot`. `ui.mount()` establishes and
  restores the active root synchronously, supports nested components and
  separate roots, retains mounted component instances under ARC, and reports
  use outside a render scope as an authoring error.
- Keep `render(self)` as retained initial construction, not virtual-DOM-style
  replay. Later state changes update stable nodes and dirty domains. Mount and
  subtree disposal own deterministic component retention and unmount hooks so
  a discarded `ui.mount(...)` return value cannot prematurely free component
  state.
- Make the color subsystem semantically compatible with the supported CSS
  Color 4 surface described below, including hexadecimal, named, RGB, HSL,
  HWB, Lab/LCH, Oklab/Oklch, alpha, interpolation, gamut handling,
  `currentColor`, and typed color-mix behavior where relevant. CBSS as a whole
  remains CSS-inspired rather than a complete CSS implementation.
- Evaluate Pixie as an optional CPU raster and image-effects backend for
  paths, masks, gradients, shadows, blur, blending, SVG rasterization, and
  image processing. Pixie remains behind CBSS color, paint, cache, and C ABI
  contracts and must not redefine their semantics.
- Publish a versioned `CanvasHost` / `RenderSurface` lifecycle contract for
  independent Nim modules: mount, update, resize, input, frame request,
  visibility, device-loss, unmount, and deterministic cleanup. A Nim module
  may privately adapt a foreign library over its C ABI, but the published CBSS
  extension remains a normal Nim package.
- Provide the first standard 2D Canvas host on the SDL3 renderer path, with
  local coordinates, clipping, opacity, stacking, pointer blocking, and
  retained static content consistent with an ordinary CBSS Box.
- Add a time-driven animation clock and declarative keyframe/transition
  primitives for properties CBSS can interpolate and paint deterministically.
  Continuous frames are requested only while a visual surface or animation is
  active; idle UI remains event-driven.
- Establish the single transform, paint, and hit-test coordinate contract
  needed by Canvas and animation. This does not require all future visual
  effects to ship in Version 0.3.
- Make cross-platform compatibility a required CI signal. Linux x86_64,
  Windows x86_64, and macOS arm64 must compile and run the portable ARC suite,
  compile the public API and non-window examples, build the shared and static
  C ABI libraries, and test both native Rust bridges. Linux keeps the separate
  bundled-SDL3, Wayland, and Valgrind lanes. Passing portable CI does not by
  itself promote Windows or macOS to runtime-supported status; real-window,
  input, IME, DPI, and accessibility validation remain explicit platform
  gates.

Independent modules may use the resulting contract to provide capabilities
such as `cbss_charts`. CBSS itself may provide opt-in visual-asset modules for
sprites, tile maps, and Tiled-output integration because they share its SDL
renderer, texture cache, input routing, coordinate conversion, and frame
scheduler. CBSS does not bundle image assets or make a chart/widget catalogue
part of its core release.

Implementation progress:

- Implemented in Version 0.3: typed `CBSSComponent` authoring with ordinary
  Nim `render(self)` procedures, checked nested `ui` contexts, automatic Style
  DI with component-owned conflict precedence, root event properties, ARC
  retention, deterministic lifecycle hooks, and transactional rollback.

- Implemented on the Version 0.3 development line: authored color-space
  values, conversion to the current SDR sRGB paint boundary, explicit gamut
  policy, late `currentColor` resolution, and premultiplied-alpha
  interpolation. The existing 16-byte resolved `Color` remains unchanged.
- Implemented on the Version 0.3 development line: structured serialized color
  parsing with byte-offset diagnostics for hexadecimal and named colors,
  modern and legacy RGB/HSL, HWB, Lab/LCH, Oklab/Oklch, predefined
  `color()` spaces, angle units, alpha, and missing components. Parsing is a
  typed input boundary and does not add a CSS cascade or custom properties.
- Implemented on the Version 0.3 development line: typed and parsed authored
  colors resolve through solid color properties, structured borders and
  shadows, and scrollbar color pairs. Foreground color resolves first so
  `currentColor` is independent of declaration order. Computed and paint data
  retain the existing compact resolved `Color` representation. Direct `decl`
  overloads accept both resolved `Color` and authored `ColorValue` without an
  extra `colorValue(...)` wrapper.
- Implemented on the Version 0.3 development line: a portable test profile and
  required Linux, Windows, and macOS CI lanes for the platform-neutral core,
  C ABI build, and native Rust bridges. Linux-specific SDL3 runtime checks
  remain separate and continue to be release-blocking.
- Implemented on the Version 0.3 development line: typed and serialized
  `color-mix()` with CSS percentage defaulting and normalization, explicit
  sRGB, linear-sRGB, and Oklab interpolation, premultiplied alpha, late
  `currentColor`, strict diagnostics, and direct solid/border/shadow style
  integration. Additional interpolation spaces, hue methods, and nested mixes
  remain explicit follow-up work.
- Implemented on the Version 0.3 development line: CSS missing-component
  interpolation for the currently supported rectangular interpolation spaces,
  including analogous cross-space components, remaining-component sets, and
  alpha carry-forward before premultiplication.
- Implemented on the Version 0.3 development line: explicit sRGB,
  linear-sRGB, and Oklab interpolation for linear gradients through one shared
  premultiplied-alpha sampler used by SDL3 and PPM. The selected space is part
  of computed style, paint commands, and SDL3 baked-texture cache identity.
- Implemented on the Version 0.3 development line: additive C ABI 1.1 opaque
  authored-color handles and constructors for typed spaces, `currentColor`,
  CSS color parsing, and `color-mix()`. The stable 16-byte resolved color ABI
  remains unchanged.
- Implemented on the Version 0.3 development line: mixed resolved and authored
  gradient stops, including wide-gamut values, `currentColor`, and color mixes.
  Stops retain authored intent in declarations and resolve to the existing
  compact paint representation during style computation. The C ABI copies
  opaque authored-color stop handles rather than borrowing them.
- Implemented on the Version 0.3 development line: pinned Chrome 150 fixtures
  for serialized colors, color mixes, alpha composition, wide-gamut Canvas
  conversion, and actual CSS swatches. Portable tests enforce the captured
  RGBA8 boundary without requiring a browser in product builds. A Chrome 150
  Rec.2020 transfer-function difference from current CSS Color 4 is recorded
  explicitly rather than hidden behind a broad tolerance.
- The planned Version 0.3 color units are implemented. Additional
  interpolation spaces, polar hue methods, serialized gradient syntax,
  wide-gamut/HDR output surfaces, and newer browser comparison lanes remain
  follow-up capabilities rather than release blockers for the SDR sRGB path.
- Implemented on the Version 0.3 development line: versioned RenderSurface
  registration and lifecycle, placement, local input conversion, explicit
  frame requests, visibility, device-loss/recovery, deterministic teardown,
  and idle-aware scheduling.
- Implemented on the Version 0.3 development line: a first retained `Canvas2D`
  surface for rectangles, rounded rectangles, linear gradients, strokes,
  text, images, and nested clips. Canvas content uses the Box content area;
  CBSS retains ownership of padding, borders, opacity, clipping, stacking, and
  event routing. Canvas commands enter the existing paint stream, so SDL3 and
  headless rendering do not acquire separate style semantics.
- Implemented on the Version 0.3 development line: a deterministic animation
  clock with delays, finite and infinite iterations, direction, fill,
  pause/resume, reduced-motion policy, CSS timing functions, typed float and
  color keyframes, dirty-domain integration, and no idle frame loop.
- Implemented on the Version 0.3 development line: one presentation-coordinate
  helper for ancestor scroll translation, overflow clipping, inherited
  opacity, paint, hit testing, and RenderSurface placement. Dedicated tests
  assert that these consumers agree.
- Implemented on the Version 0.3 development line: the versioned RenderSurface
  contract is exposed through the C ABI, including Box attachment, placement,
  local input, explicit frame requests, pixel-scale resize, visibility,
  device loss/recovery, and deterministic unmount. Shared and static C
  consumers exercise the complete lifecycle.
- Implemented on the Version 0.3 development line: an interactive Canvas and
  wide-gamut color demo exercises retained drawing, local pointer input,
  explicit 60 Hz frame requests, event-driven idle waiting, clipping, and
  Oklab-interpolated gradients through the bundled SDL3 path.
- Implemented on the Version 0.3 development line: retained open and closed
  paths with adaptive quadratic/cubic curves, configurable butt/round/square
  caps, miter/round/bevel joins, Canvas-local placement, opacity, clipping,
  and shared SDL3/headless rendering.
- Implemented on the Version 0.3 development line: resolved 2D
  `transform`, `translate`, `rotate`, `scale`, transform origin, and transform
  box now share one affine coordinate contract across paint, exact hit tests,
  transformed clips, and RenderSurface-local input. SDL3 composites bounded
  offscreen scopes with reusable high-DPI textures; the PPM reference backend
  inverse-samples transformed gradients and clips. Pixel tests cover normal,
  layered, nested, and rounded-clip composition.
- Implemented on the Version 0.3 development line: retained Canvas `save`,
  `restore`, `transform`, `translate`, `rotate`, and `scale`. Transform and clip
  scopes restore in strict LIFO order, local matrices are placed at the Canvas
  Box origin, malformed scopes are contained, and SDL pixel tests exercise the
  same bounded affine composition path as styled Box transforms.
- Pixie evaluation result: do not make Pixie a core dependency or expose its
  types. A future optional adapter remains appropriate for cached paths,
  masks, SVG, blur, and image effects after the canonical path/mask paint
  vocabulary and cache ownership are stable. SDL3 remains sufficient for the
  mandatory Version 0.3 Canvas path.
- Implemented on the Version 0.3 development line: bounded Canvas offscreen
  layers with explicit opacity and portable source-over, copy, and additive
  composition. Scopes balance in strict LIFO order with transforms and clips;
  SDL3 reuses compact high-DPI textures and the PPM reference backend verifies
  alpha composition pixel by pixel. The append-only C ABI exposes layer paint
  kinds and composition metadata.
- Implemented on the Version 0.3 development line: the C ABI RenderSurface
  Canvas adapter accepts retained transforms, clips, layers, rectangles,
  gradients, paths, text, and images in local coordinates. One explicit commit
  publishes the complete display-list update without style resolution or
  layout, including safe mount-callback reentrancy and revision synchronization.
- Version 0.3 release gates cover SDL3 and headless rendering, performance,
  ARC and C ABI memory checks, portable CI, and real-window Wayland scenarios.
  Three-dimensional transforms, filters, shared GPU targets, CPU pixel-buffer
  surfaces, and full CSS blend/isolation semantics remain later work.

## Version 0.4 - Units, Component Flow, And Open Event Contracts

Status: `Released 2026-08-11`

Version 0.4 completes the typed unit model across supported properties, makes
conditionally materialized components behave like ordinary flow children, and
turns events into a stable connection contract for independently developed Nim
UI libraries. The unit goal is not merely to parse more values: every supported
unit/property pair must have a defined resolution context, a computed-value
result, diagnostics, and tests. The component-flow goal is to let application
code mount a component at its intended location without exposing coordinates,
layout placeholders, or conditional-rendering machinery. The event goal is to
keep intrinsic UI behavior, application callbacks, and library observers
separate without making one component language or widget implementation the
only integration surface.

The Version 0.4 release boundary includes the implemented unit-resolution
contexts, conditional component flow, open event contract, Blob/FormData/stream
data boundary, typed closed-value authoring, and declarative transitions and
keyframes documented in this section. Advanced CPU raster effects, GPU Canvas,
Motion Scene, media capabilities, complete 3D transforms, and additional
property-specific motion values remain later roadmap work and are not Version
0.4 release gates.

Planned capabilities:

- Complete percentage resolution for layout, paint, and text properties where
  the relevant containing block, box, or font context exists.
- Complete font-relative units such as `em`, `rem`, and the supported
  font-metric-relative forms, with a diagnostic when the necessary font
  context is unavailable.
- Add viewport-relative units only with an explicit window/viewport reference
  and deterministic resize invalidation.
- Finish property-level numeric shorthand while preserving explicit unit
  constructors and the low-level explicit `decl(...)` path.
- Specify intrinsic and automatic sizing interactions instead of accepting a
  unit syntactically without an executable layout meaning.
- Add cross-property unit-resolution tests, resize tests, and diagnostics for
  unsupported combinations.
- Complete the open event contract described below, including explicit event
  outcomes, correct target identity, deterministic default actions, removable
  subscriptions, typed library signals, ARC-safe dispatch services, and the
  same observable semantics through Nim and the C ABI.

### Viewport-Relative Units

Status: `Implemented on the Version 0.4 development line`

The typed `vw`, `vh`, `vmin`, and `vmax` constructors resolve against an
explicit viewport supplied by the host. Window resize invalidation recomputes
their pixel values deterministically; resolving them without a viewport emits
a diagnostic instead of silently producing a zero or stale value.

The shared resolver is connected to supported dimensions and constraints,
spacing, flex gaps and basis, positioning, transforms, borders and radii,
outlines and shadows, background sizing and positioning, columns, text
metrics and decoration lengths, vector coordinates, and overflow clip margins.
The C ABI appends matching unit tags without changing the ordinals of existing
tags. Percentages remain a separate unit-resolution task because they require
property-specific containing-block or box references rather than the viewport.

### Percentage Box Spacing

Status: `Implemented on the Version 0.4 development line`

`padding`, `margin`, their physical sides, and their current logical aliases
accept typed percentage values. As in CSS horizontal writing mode, percentages
on every side resolve against the containing block's inline width; vertical
padding and margins therefore do not use the containing height. Negative
padding is clamped to zero, while negative margins retain their sign.

Percentage intent remains typed through style resolution and inheritance, then
is resolved during layout when the containing width is known. The resulting
used padding is stored with the layout box and shared by paint clipping,
scrollbar geometry, hit testing, transforms, and embedded render surfaces.
Pixel-only spacing keeps the allocation-free hot path. During intrinsic
measurement, unresolved percentages contribute zero so they do not create a
cyclic content-size dependency.

### Transparent Conditional Component Flow

Status: `Implemented on the Version 0.4 development line`

A component library must be able to occupy a declarative position between
ordinary siblings even when its content becomes available asynchronously. The
application-facing form remains an ordinary mount:

```nim
ui.mount(A())
ui.mount(RemotePanel(source))
ui.mount(C())
```

`RemotePanel` may initially produce no visible content and later materialize B
at the same sibling position. Application code must not need to declare a
slot, select a target by class or ID, calculate coordinates, or manually write
a conditional rendering branch for this lifecycle.

Required behavior:

- `ui.mount(component)` records a stable insertion position internally. The
  public component API does not expose that anchor as required authoring
  syntax.
- An empty or unavailable component contributes no width, height, intrinsic
  size, margin, flex item, or `gap`. It is also absent from paint, hit testing,
  focus order, input dispatch, and the exposed accessibility tree.
- When content becomes available, it enters normal Box/Flex flow at the
  original mount position. Its measured size reserves space and moves later
  siblings without overlap or application-authored coordinates.
- Clearing or hiding the content collapses that space and restores the sibling
  flow. Repeated materialize/clear cycles preserve order and deterministic
  component lifecycle behavior.
- The mounted component or library owns its asynchronous/loading state. The
  application consumes it as a normal component and is not required to know
  that conditional materialization occurs internally.
- Materialization invalidates only the affected style, layout, paint, hit-test,
  focus, and accessibility domains. It must not replay unrelated components or
  rebuild the whole UI tree.
- Existing `display: none` exclusion semantics remain valid, including the
  absence of phantom Flex gaps. A lower-level insertion/slot mechanism may
  exist internally or as an advanced API, but it is not the primary user
  contract.

Release tests cover row and column flow, Flex gaps, intrinsic and constrained
sizes, repeated asynchronous show/hide cycles, sibling order, focus transfer,
event isolation, accessibility exposure, subtree disposal, and bounded dirty
work on large trees.

The retained implementation uses the component root itself as the stable flow
position. `setMaterialized(false)` maps that root to an internal collapsed
state rather than disposing it or replaying `render`. The collapsed subtree is
excluded consistently from computed layout, intrinsic measurement, Flex gap
accounting, paint, hit testing, focus, event dispatch, and accessibility
export. A state change queues style/layout/paint/hit invalidation together with
the nearest containing flow root, allowing hosts with retained frame data to
use subtree style resolution and relayout. Async workers must hand results back
to the UI thread before mutating a component or its `UiRoot`.

### Open Event Contract And Library Isolation

Status: `Implemented on the Version 0.4 development line`

Implemented on this line: independent `EventOutcome` flags; stable `target`,
`currentTarget`, and phase data; precondition/user-observer/default ordering;
propagation-bounded default actions; replaceable public slots; removable,
subtree-owned subscriptions; typed library `Signal[T]`; dispatch-scoped,
non-owning focus, pointer-capture, invalidation, and frame actions;
allocation-free alias iteration; indexed dispatch with a large
unrelated-listener performance gate; one runtime `EventDefinition` table for
producer, payload, alias, propagation, and ABI metadata; and C ABI `0x0001000C`
parity using the same event registry, including additive C subscriptions and
explicit removal. ARC/ORC tests cover stale action capabilities, dispatch-time
removal, repeated listener churn, and subtree disposal. Shared/static C
consumers and Valgrind coverage exercise the foreign-language boundary. A
dedicated 500-root ARC lifecycle gate also covers temporary root captures that
are broken by dispatch-time unsubscription; Valgrind reports no retained
allocations. Public event names now live in that definition source as well.
One development-only generator emits the committed EventRegistry, NodeHandle,
CBSSComponent, and C event-kind surfaces, while CI rejects stale output. All
first-party handlers use explicit outcomes. The Boolean converter remains only
as a documented pre-0.4 source-compatibility bridge; Boolean-returning query and
convenience APIs report only success or handled state and do not encode the
three independent dispatch effects. A strict compile gate disables that bridge
while checking the runtime, public module, examples, and lifecycle probe so new
first-party handlers cannot silently reintroduce ambiguous Boolean outcomes.

CBSS must provide the event equivalent of its shared style and layout model: an
independently maintained component, chart, control, or design-system package
must be able to participate without modifying CBSS core, depending on another
library's internal widget implementation, or taking ownership of the
application's business logic. The ordinary component syntax remains concise:

```nim
saveButton.onClick = onSave
```

Assignment remains replacement-oriented for the component's public event slot.
The runtime contract underneath that syntax must distinguish preconditions,
application handling, default UI behavior, propagation, and observers.

Required behavior:

- Dispatch has three explicit stages: CBSS preconditions such as `disabled` and
  `inert`; the public user handler and permitted observers; then the control's
  intrinsic default action such as toggle, selection, expansion, or keyboard
  activation. A default action runs only when it has not been prevented.
- A typed result replaces the overloaded Boolean convention. At minimum it
  distinguishes `handled`, `stopPropagation`, and `preventDefault`; consuming
  one synthesized event must not accidentally suppress unrelated later events.
- Every dispatched event preserves the original hit or focus `target` and
  exposes a separate `currentTarget` while traversing ancestors. Event phase,
  local-coordinate validity, bubbling, and cancelability are explicit metadata.
- Non-bubbling kinds, including enter/leave and other kinds defined as local,
  remain on their intended target. Bubbling and capture behavior are properties
  of the event definition, not incidental consequences of walking every parent.
- Standard JavaScript/TypeScript-style slots remain the primary names for
  standard UI events. Data-rich library output that is not a standard event
  uses a typed Nim signal or callback contract rather than adding an untyped
  string or forcing every library-specific payload into `InputEvent`.
- Public assignment provides one replaceable handler slot. Deliberately
  additive observation returns an `EventSubscription` with explicit removal,
  an owning component or node, and automatic detachment during subtree disposal.
  A library can therefore add and remove behavior without accumulating stale
  callbacks on a stable node.
- Event handlers receive dispatch-scoped, non-owning UI actions for operations
  such as focus requests, pointer capture, invalidation, and frame requests.
  The documented safe path must not require a closure to retain `UiRoot`, and
  ARC tests must detect `UiRoot -> EventRegistry -> closure -> UiRoot` cycles.
- One declarative event-definition table owns event kind, producer class,
  payload shape, aliases, bubbling, cancelability, public setters, and C ABI
  mapping. An event with no producer is either omitted from the supported
  surface or explicitly identified as manually emitted/component-provided.
- Event aliases and traversal use allocation-free iteration on pointer, pen,
  touch, wheel, and keyboard hot paths. Nim and C ABI registries use indexed
  lookup rather than scanning every binding for each ancestor.
- The Nim and C APIs expose equivalent `target`, `currentTarget`, outcome, and
  propagation semantics. A language adapter must not observe a materially
  different event model from a native Nim component.

CBSS owns focus, disabled behavior, activation mechanics, selection, expansion,
and other reusable UI behavior. The callback owns what an activation means to
the application, including persistence, backend calls, navigation policy, and
other business logic. A component may package its own handler internally, but a
parent is not required to receive and forward an event bundle merely to place
that component.

This is an architectural difference from a QML-style integration model, not a
claim that QML lacks signals or extension mechanisms. CBSS deliberately avoids
making its UI declaration syntax the sole object, event, and library ABI.
Independent packages compose through ordinary Nim types and one stable CBSS
runtime contract; style ownership, event ownership, and business logic remain
separable.

Version 0.4 release tests must cover user/default ordering, prevention without
unintended propagation changes, original and current targets, local and
non-bubbling events, nested component isolation, handler replacement, additive
subscription removal, disposal during dispatch, late callbacks, ARC/ORC
lifecycle behavior, C ABI parity, and bounded work with large listener sets.
Tests that currently encode internal-before-user ordering or universal bubbling
must be corrected as part of this work rather than preserved as compatibility.

### UI Data Interchange: Blob, Form Data, And Streams

Status: `Implemented on the Version 0.4 development line; optional adapters remain`

Implemented on this line: immutable in-memory `Blob` snapshots with advisory
MIME metadata, bounded reads, slices, and explicit materialization limits;
ordered immutable `FormData` with repeated names and Blob-backed values;
TextInput, TextArea, Select, Checkbox, and Radio registration through
`form.register(name, control)`; collection diagnostics for disposed or
value-less fields; and C ABI `0x0001000C` Blob handles with retain/release,
bounded reads, and a 64 MiB eager-allocation ceiling. ARC/ORC value and form
tests plus shared/static C consumers and Valgrind cover this slice.

The typed `FileInput` is now implemented as a style-neutral control. It exposes
single/multiple and advisory accept metadata to an application-owned picker,
accepts only host-authorized immutable Blob values, emits standard input/change
events, and contributes ordered Blob entries to immutable FormData snapshots.
It never opens an arbitrary path or exposes a platform file handle.

Submit events on the Nim component surface now carry the already-collected,
immutable FormData snapshot. The common input event stays compact by allocating
its managed payload sidecar only for submit events; an intentionally empty form
remains distinguishable from a synthetic submit event with no snapshot.

C ABI `0x0001000D` now provides a bounded FormData builder plus immutable,
atomically retained snapshots. It preserves order and repeated names, shares
Blob handles by reference, uses caller-owned buffers for string queries, and
releases unfinished builder resources deterministically.

C ABI `0x0001000E` adds payload-aware EventView handlers and
`cbss_context_emit_submit` without changing the existing event struct or
callback signature. Submit payloads preserve ordered text and Blob entries,
empty snapshots remain distinguishable from payload-free synthetic events,
and callbacks may retain a snapshot beyond dispatch through explicit
retain/release ownership.

C ABI `0x00010010` and the Nim API add host-authorized fixed-size Blob
providers with lazy bounded reads, per-Blob read serialization, success-only
context ownership transfer, and exactly-once provider release. This supplies
the reusable source boundary for files, mappings, decoders, and foreign buffers
without giving CBSS path-opening authority.

The bounded stream boundary is now implemented as two transport-neutral
layers. `StreamBridge[T]` is the UI-thread state machine and provides
deterministic open/data/progress/end/error/cancel/close ordering, item and
declared-weight backpressure, progress coalescing, exact terminal delivery,
cancellation that drops queued work, late-offer rejection, partial draining,
and ARC/ORC stress tests. `StreamMailbox[T]` is the bounded worker-to-UI
ownership-transfer layer.
It moves managed values through shared channel storage, uses atomically retained
producer handles, preserves a backpressured value without copying, coalesces
host-loop wake requests, invalidates escaped producers during automatic or
explicit disposal, and has real threaded ARC/ORC transfer tests. UI trees,
components, and `StreamBridge` remain UI-thread-owned rather than becoming
lock-based shared objects.

The Blob-specialized C ABI transport is implemented in ABI `0x0001000F` with
opaque UI and producer handles, bounded item/byte pressure, coalesced wake
callbacks, ordered pump/drain, explicit Blob ownership transfer, and real
pthread consumers for shared and static ARC/ORC builds. Foreign workers use an
explicit runtime attach/detach boundary.

Remaining: optional transport-specific adapters. The Blob, FormData, and
bounded-stream ownership contracts required by those adapters are implemented.

CBSS will define transport-neutral data contracts for UI operations that need
binary values, form snapshots, or progressively produced data. These contracts
belong at the UI boundary because images, clipboard content, file drops, file
inputs, progress indicators, and media surfaces need consistent ownership and
lifecycle behavior. CBSS does not become an HTTP client, multipart encoder,
filesystem policy layer, or media decoder by defining them.

#### Blob

A `Blob` represents an immutable binary resource with optional advisory MIME
metadata. Its source may be owned in-memory bytes, a host-authorized file
reference, a mapped resource, or a provider exposed through an adapter. A Blob
must preserve the following rules:

- Managed in-memory bytes use ARC ownership and may be shared without exposing
  mutable `seq[byte]` storage. Mutation requires producing a new Blob or a new
  immutable snapshot.
- Native files, mappings, provider handles, and foreign buffers have explicit
  close/release behavior. Destruction is deterministic and idempotent; an
  external resource is never kept alive solely by an accidental closure cycle.
- A file reference is not an authority grant. Opening it remains subject to the
  host application's sandbox, permission, path, size, and lifetime policy.
- MIME type is optional metadata supplied by the producer. Consumers must not
  trust it for security decisions without validating the content and permitted
  operation.
- Size is known when possible and bounded before eager allocation. Consumers
  may reject oversized data before materializing it in memory.
- The C ABI exposes opaque Blob handles with explicit retain/release and bounded
  read operations; Nim-managed pointers and backend-specific objects never
  cross the ABI.

Images, clipboard payloads, dropped files, form file values, and future media
sources should reuse this contract rather than inventing unrelated byte owners.

#### Form Data

CBSS form controls may produce a stable, ordered `FormData` snapshot containing
text values and Blob-backed file values. Collection is a UI responsibility;
serialization and transport are not. The existing typed controls remain the
input surface instead of being replaced by one stringly typed HTML-style
`input(type = ...)` constructor.

- `TextInput`, `TextArea`, `Select`, `Checkbox`, and `Radio` gain a common
  form-field contract and optional submission `name`. A typed `FileInput`
  provides one or more Blob values without exposing a platform file handle as
  ordinary application data.
- A `Form` registers descendant fields during declarative construction and can
  produce a snapshot through an API such as `form.collectData()`. A submit
  event may carry that already-collected snapshot so the handler does not need
  to walk the UI tree.
- Collection preserves field order and repeated names. It uses form/control
  ownership and explicit field names, not CSS selectors or required test IDs.
- Disabled or otherwise unsuccessful controls follow the documented CBSS form
  rules. Collection diagnostics identify unsupported control values instead of
  silently dropping them.
- A snapshot does not retain live references to mutable controls. Subsequent UI
  edits do not alter data already handed to application logic.
- Application logic may consume the snapshot directly. `joubako` may adapt it
  to JSON, NIF, multipart data, or another supported request representation.
- Multipart boundaries, content encoding, HTTP requests, authentication,
  retries, and backend policy remain outside CBSS and belong to `joubako` or
  the backend application. The `joubako` adapter remains optional and does not
  become a CBSS dependency.

This division allows `onSubmit` and other UI events to hand application logic a
complete value snapshot while keeping network and business behavior replaceable.

#### Streams

CBSS will define a consumer-side stream bridge for progressively delivered
immutable chunks and typed status updates. Producers may perform file reads,
downloads, backend event delivery, image decoding, or audio/video preparation,
but they do not mutate the UI tree from a worker thread.

The bridge contract includes:

- explicit open, data, progress, end-of-stream, error, cancellation, and close
  states with exactly-once terminal behavior;
- bounded queues and backpressure so a producer cannot grow UI memory without
  limit when rendering or decoding is slower than input;
- immutable chunks or ownership-transferred buffers across thread boundaries;
- marshaling onto the owning UI thread before changing component state,
  invalidation domains, textures, or render surfaces;
- coalesced progress and latest-result-wins updates where intermediate states
  have no semantic value, while ordered data streams preserve chunk order;
- cancellation and component-disposal integration so an unmounted consumer
  cannot receive late callbacks; and
- deterministic fake producers for unit, integration, and E2E tests.

CBSS owns attachment to components, lifecycle cancellation, UI-thread delivery,
and the resulting invalidation. It does not own sockets, HTTP semantics, retry
policy, general-purpose worker pools, codecs, or storage. `joubako` supplies
network-facing producers and FormData request encoding. Media and image
features may build adapters on this bridge while retaining their own resource
and scheduling policies.

The implemented stream boundary establishes both the bounded UI-side state
machine and an explicit worker-to-UI ownership-transfer mailbox. The mailbox
uses a coalesced host wake callback instead of requesting continuous frames;
the UI drains it and performs invalidation only when transferred events change
observable state. `ComponentStreamBinding[T]` now connects that pump to selected
dirty domains and is retained through the general component-owned resource
lifecycle. Subtree disposal closes the mailbox, drains retained payloads, and
rejects escaped producer handles exactly once under ARC and ORC. The C ABI
transport now exposes the same state machines for immutable Blob chunks without
exporting managed Nim storage.
The SDL3 adapter now posts a coalesced, integer-token-only user event from the
worker callback. A real worker test proves that an SDL event loop blocked in
`SDL_WaitEventTimeout` wakes, routes only the matching binding, preserves stream
order, marks only configured dirty domains, and returns to an empty event queue.
Threaded race gates additionally cover simultaneous bounded producers,
competing finish/fail/cancel offers, disposal during active production, and
wake-callback replacement while the old raw context is still executing.

## Authoring Value Model And Ergonomics

Status: `Version 0.4 authoring scope implemented; later effects remain planned`

CBSS should keep its typed, CSS-inspired value model while making common
authoring forms concise. This work is separate from CSS compatibility: a value
is exposed only when CBSS can resolve it for the relevant property, or when it
is explicitly documented as interchange metadata with a diagnostic boundary.

### Units

Lengths must remain unit-bearing values in the underlying value model. A bare
number cannot in general distinguish pixels from font-relative, percentage,
viewport-relative, or intrinsic-sizing intent. CBSS will therefore retain
explicit constructors such as `px(16)`, `percent(50)`, `em(1.25)`, and
`rem(1)` as the canonical and fully portable representation.

The authoring API may add property-specific shorthand where the property
grammar makes a pixel length unambiguous. This is a convenience overload, not
a change to the stored value model or a global rule that every number is a
pixel. For example, a high-level API may support:

```nim
width(320)              # shorthand for width(px(320))
width(percent(100))     # explicitly percentage-based
padding(12)             # shorthand for padding(px(12))
fontSize(14.5)          # shorthand for fontSize(px(14.5))
lineHeight(1.4)         # unitless line-height multiplier
lineHeight(px(24))      # explicitly length-based line height
opacity(0.8)            # unitless opacity
flexGrow(1)             # unitless flex factor
zIndex(10)              # integer stacking order
```

The low-level generic declaration path, including `decl(...)`, must remain
explicit for dimensional values. It lacks enough property-specific type context
to infer that an arbitrary number means pixels safely. This preserves a clear
escape hatch for generated styles, extension properties, and contributors who
need exact value intent.

Zero-length shorthand may be accepted where a property expects a length, but
it must resolve to an explicit zero length internally. It must not establish a
broader rule that all unitless values are lengths.

CBSS will follow CSS-like property semantics for unitless values only where
they are meaningful for that property. It must not reinterpret a number across
property categories: `1` may be an opacity, flex factor, font-weight,
line-height multiplier, z-index, or pixel length depending on the typed
property API. Ambiguous generic input must be rejected or require an explicit
constructor.

Planned work:

- Add typed property-level overloads for common dimensional properties where
  bare integers and floats have an unambiguous `px` meaning. The initial set
  should cover dimensions, offsets, margin, padding, gaps, border widths,
  border radii, and font size, subject to each property's final value grammar.
- Keep explicit-unit overloads alongside shorthand overloads for every
  supported dimension property. Shorthand must never make `percent`, `em`,
  `rem`, viewport units, or future units inaccessible.
- Define and test the unitless grammar per property. At minimum this includes
  opacity, flex factors, order, z-index, font weight, and both multiplier and
  length forms of line height where CBSS supports them.
- Reject a bare numeric shorthand for properties whose grammar is genuinely
  ambiguous, including multi-domain properties that accept a number, length,
  percentage, keyword, or other distinct value forms without a safe default.
- Document shorthand expansion in generated property documentation and API
  references so users can tell whether `12` means `px(12)`, a unitless number,
  or is invalid for a particular property.
- Complete property-specific resolution for the currently represented units,
  including percentage and font-relative values where their layout or font
  context exists.
- Add viewport-relative and font-metric-relative units only with defined
  resolution contexts and test coverage.
- Preserve the specified unit until the appropriate layout or text-resolution
  phase; renderer boundaries receive resolved floating-point coordinates.
- Reject or diagnose a unit/property combination that CBSS cannot resolve.
  Constructing a value must not silently produce a no-op.

The initial typed declaration API is implemented for dimensions and
constraints, positioned offsets, margin and padding, Flex gaps and basis,
border widths and radii, and font size. Bare numeric values in those APIs are
stored as explicit pixel lengths; every API also accepts an explicit
`StyleValue`, preserving `%`, `em`, `rem`, viewport, and intrinsic units.
Property-specific unitless overloads cover line-height multipliers, opacity,
Flex grow/shrink factors, font weight, order, and z-index. Integer-only APIs
for order and z-index reject fractional shorthand at compile time. The generic
`decl(...)` path remains unchanged and never infers units.

The Version 0.4 development line also implements `lh`, `rlh`, `ex`, `ch`,
`rex`, and `rch`. Resolution is
ordered as font size, line height, then dependent properties. In `font-*` and
`line-height` declarations these units use the parent metrics to avoid a
cycle; other properties use the current element and root computed line
heights. Standalone resolution without those contexts emits a diagnostic.
Font-glyph units use a versioned, injectable text-engine metrics contract.
The cosmic-text adapter reports the selected font's x-height and the shaped
advance of the `0` glyph, with results cached by resolved font configuration.
When no metrics provider is installed, or a provider cannot return a valid
metric, CBSS applies the CSS Values fallback of `0.5em`. This keeps the core
independent from cosmic-text while preserving deterministic headless and C ABI
behavior.

The design-source viewport-condition conveniences are named
`minViewportWidth(...)` and `maxViewportWidth(...)`. This keeps their return
type and purpose explicit while reserving `minWidth(...)` and `maxWidth(...)`
for style declarations in the umbrella authoring API.

### Colors

`Color` is distinct from a general `StyleValue`: styles may represent a solid
color, a color pair, gradient stops, border colors, shadow colors, and other
typed visual values. That distinction remains part of the runtime model.

The target is semantic compatibility with the supported CSS Color 4 authoring
surface, while retaining a typed Nim API rather than requiring CSS text for
ordinary Nim code. A serialized CSS color parser is provided for design
tokens, generated assets, external styles, and web-to-native migration. A
syntax is not considered supported merely because CBSS can store its source
text: it must have a specified conversion, interpolation, paint result, and
diagnostic behavior.

Capability plan and progress:

- Keep explicit `rgb(...)` and `rgba(...)` constructors for numeric color
  values and alpha.
- Parse hexadecimal forms, named colors, `transparent`, `currentColor`, modern
  and legacy RGB/HSL, HWB, Lab/LCH, Oklab/Oklch, and predefined `color()`
  spaces with strict diagnostics. This parser foundation is implemented in
  Version 0.3; consuming properties must still define their resolution
  contexts.
- Keep the implemented predefined `color(...)` spaces and typed/serialized
  `color-mix(...)` behavior where it is meaningful for CBSS declarations.
- Keep the implemented declaration overloads where `Color` or `ColorValue`
  unambiguously means a solid style color, so ordinary declarations do not
  require a `colorValue(...)` wrapper.
- Define interpolation-space behavior for gradients, transitions, and animated
  colors instead of relying on backend-specific blending.
- Treat device-dependent, wide-gamut, and system-color behavior as explicit
  capability work. Unsupported output profiles must diagnose or use a
  documented conversion; they must not silently render unpredictably.

#### Local CSS Color Parity

Color compatibility is intended to remove duplicate web and native color work
for designers. The same supported color value should be reusable by a web
design and a CBSS application without creating a separate native palette.

The conformance target is local rather than cross-device physical identity:

> On the same OS session, display, and output color space, a supported CBSS
> color value should produce a colorimetrically or perceptually equivalent
> result to the same value rendered by a reference browser.

This target does not promise that unrelated displays, ICC profiles, ambient
conditions, HDR modes, or hardware gamuts look identical. It does require CBSS
to preserve the specified color space and channels until the output conversion
stage, apply defined interpolation and gamut mapping, and avoid accidental
double color management.

Validation should include:

- normative conversion and parsing vectors derived from the CSS Color
  specification;
- comparative swatch, alpha-composition, and gradient rendering against a
  pinned reference browser on the same machine;
- exact channel checks where integer sRGB output permits them and documented
  Oklab/Delta-E tolerances where rasterization or conversion introduces
  rounding;
- SDR sRGB as the required baseline, followed by capability-gated wide-gamut
  and HDR output; and
- platform coverage that records the browser engine, compositor, output color
  space, ICC profile availability, and renderer backend used by each run.

Rendering backends receive resolved paint colors. The canonical CBSS CPU
rasterizer, SDL3 presentation, the optional bgfx GPU Canvas, or another future
adapter may implement final output, but none may assign a different meaning to
a public CBSS color value.

### Canonical CPU Raster And Effects Backend

Status: `Planned completion`

CBSS owns the CPU-side vector raster and baked-effects baseline. Its scope
includes paths, coverage anti-aliasing, masks, gradients, shadows, blur, blend
modes, image transforms, and other operations needed by ordinary UI and
Canvas. SDL3 presents the retained output; repeated SDL line primitives are
not the quality contract.

- CBSS parses and resolves supported CSS Color values before raster use.
- Backend-internal color, image, path, tile, and allocation types do not enter
  the public Nim component contract or the C ABI.
- Static geometry, raster tiles, and uploaded textures are cached and rebuilt
  only when relevant source, Style, size, scale, or color context changes.
- Optional GPU acceleration consumes the same Path2D and Paint IR instead of
  introducing another authored vector model.

Effect execution policy must be selectable without changing the authored
visual value. Provisional policy concepts are:

- `auto`: CBSS chooses from invalidation state and active animation.
- `on-change`: regenerate only when source data, style, size, scale, or output
  color context changes.
- `every-frame`: explicitly allow continuous regeneration for an active
  effect.
- `manual`: retain output until the application explicitly invalidates it.

The exact public names remain subject to API design. The behavior must also
support application-level quality, memory-budget, and dynamic-effect limits.
Disallowed or unavailable effects produce a diagnostic rather than silently
changing appearance.

Deployment profiles should make capability and footprint intentional:

- an embedded profile for SDL3-capable Linux SBCs and comparable devices,
  with bounded caches and optional effects;
- a standard profile for ordinary native applications; and
- a full visual profile with CPU effects and later GPU capabilities.

Microcontroller, RTOS, and bare-metal support is not an initial requirement.
The embedded target begins with SDL3-capable Linux systems. Release builds on
amd64 and arm64 measure binary size, startup time, idle and active RSS,
first-generation cost, cached frame cost, and temporary-buffer peaks at
embedded-relevant resolutions.

#### C ABI Boundary

The existing 16-byte `CbssColor` remains the stable resolved RGBA interchange
value and must not be enlarged in place. Extended CSS Color 4 input should use
new versioned constructors or opaque CBSS-owned color-value handles, with
corresponding style setters. Existing RGBA callers remain source- and
binary-compatible.

Rasterizer handles and tile objects never cross `include/cbss.h`. Backend
selection, effect policy, and capability queries are represented by CBSS-owned
enums, options, opaque handles, and status codes. Static or shared CBSS
artifacts may contain the selected implementation internally, but foreign
callers depend only on the versioned CBSS ABI.

### Keywords And Closed Value Sets

Status: `Implemented on the Version 0.4 development line`

`keyword(...)` remains the extensible lower-level representation for
property-specific values that are not yet closed or may expand over time. It
should not be the preferred surface for common, closed sets such as flex
direction, alignment, overflow, or cursor kinds.

Implemented contract:

- Typed helpers backed by existing CBSS enums are the preferred authoring API
  for closed value sets.
- The documented lower-level keyword path remains available for extension and
  explicitly supported metadata use cases.
- Property consumers validate authored keywords and report unsupported values
  instead of accepting and ignoring them.

The initial typed surface accepts existing CBSS enums for display, Flex
direction and wrapping, alignment, positioning, box sizing, overflow, pointer
events, cursor, selection, resize, font style, and text alignment. These
helpers serialize to the same validated property operations as the lower-level
keyword path, so they add LSP completion and compile-time type checking without
creating a second runtime representation.

The Version 0.4 surface extends that contract across the existing enum-backed
text, image, background, blending, color-adjustment, touch, reading-flow,
scrollbar, overscroll, transform-metadata, transition-metadata, and
animation-metadata value sets. Motion helpers make existing metadata authoring
type-safe; they do not imply that the later declarative motion runtime is
complete. Grammars that combine keywords with dimensions or other payloads
continue to use their property-specific structured values rather than forcing
an enum-only API.

## GPU Canvas Capability

Status: `Version 0.7.0 GPU foundation released on 2026-09-19. Current devel
implements optional 2D GPU Canvas, batched Motion Scene, GPU filter chains,
and opt-in SDL layer composition and Style filters on Linux EGL/OpenGL.
Broader production qualification and further scene features remain open.`

CBSS supports optional GPU-backed drawing inside the standard Canvas
element. This is a capability for game scenes, charts, visualizations, image
processing, and other custom drawing workloads; it is not a second renderer
for normal CBSS buttons, text, or style properties. Normal UI retains one
canonical visual contract.

**Current GPU scope**

| Area | Implemented | Remaining |
| --- | --- | --- |
| Canvas in ordinary UI | Bounded asynchronous readback, optional same-host direct presentation, opt-in zero-copy SDL EGL/OpenGL layer composition on Linux, and hybrid fallback. Mixed drawing uses SDL's output-pixel clip and skips GPU handoff for fully clipped draws. | Mixed-layer coverage beyond the tested Linux X11/EGL/OpenGL configuration |
| Filters | Ordered GPU filter chains for Canvas, Motion Scene, and explicit raster or GPU inputs. Style subtrees support RGB matrices, bounded Gaussian blur, and packaged fragment shaders with typed parameters, up to four additional textures, owned float animations, bounded effect outsets, and CPU fallback on Linux EGL/OpenGL. SDL reuses eligible source textures across uniform-only frames. | Broader hardware qualification |
| Motion Scene | Batched 2D shapes including rings, sectors and simple concave polygons, images and atlas sprites, transform and visibility tracks, and direct and filtered display | General paths and text as scene objects and further scene composition capabilities |
| SDL3 drawing | Output-pixel coverage for solid backgrounds, borders and outlines, and Canvas path fills and strokes. Rounded affine layers, texture sampling, gradient repeats, solid fills, borders, and paths have pixel regression coverage at unit, uneven fractional, and doubled scales. | Wider desktop GPU and driver coverage |
| Qualification | Linux X11/Mesa OpenGL pixel CI under ARC and ORC covers direct presentation, resize, bounded multi-producer load, Canvas readback cancellation and reuse after deferred close, and mixed SDL layers with Motion Scene and independent compute. On AMD RadeonSI OpenGL, two producers passed 256 cycles per buffering mode, cancellation, teardown and restart with 150 MiB and 200 MiB of RenderTarget allocations under ARC and ORC. AMD Renoir also covers Canvas teardown with retained targets, deferred shutdown of a shared filter output, hybrid recovery after a marked loss, mixed SDL/bgfx layers, and SDL3 drawing. Mock and bgfx NOOP tests cover device-loss recovery behavior. | More GPU/driver combinations, recovery from driver-reported device loss, and cancellation and teardown near device-wide GPU-memory limits |

See the [GPU surface test matrix](gpu-surface-test-matrix.md) for the tested
combinations and the remaining production qualification cases.

SDL3 renderer reset notifications now trigger redraw of retained targets and,
for a device reset, recreation of cached sampled textures. The software and
OpenGL regressions inject both notifications and check the rebuilt UI pixels.

The related ordinary-UI shader goal keeps that canonical contract: CBSS
performs CPU-owned Style resolution, layout, text shaping, and normal paint
first, then lets a typed GPU Style effect paint under, over, mask, or filter a
bounded retained element/layer texture. It does not require a GPU-specific
Button or a second interpretation of Flex, text, events, or accessibility.
Static CPU content remains baked while an animated shader overlay runs, so
shader-only frames do not repeat layout, shaping, or unrelated paint work.

The first portable composition path is explicit and asynchronous:

```text
GPU RenderTarget -> typed blit -> CPU-only readback Texture
                 -> async completion -> RasterSurface -> normal CBSS Canvas
```

The implemented host bounds copy work, readback bytes, and pending requests;
retains destination storage until completion; and rejects unsupported adapters
before submission. `GpuCanvasSurface` adds a bounded multi-frame readback ring,
non-blocking backpressure, ordered latest-frame publication, and explicit
format/alpha normalization before exposing the result as a normal
`RasterSurface`. It preflights the combined copy and readback budgets before
starting either operation. `GpuDisplaySurface` now negotiates a direct same-device
Texture/RenderTarget path and this deterministic fallback without changing the
upper Canvas contract. A backend may advertise the direct path only when its
paint compositor shares the producer's device and ordered queue.

Applications can also cap the persistent resource bytes charged across all
namespaces on one host.

The standard optional GPU adapter is bgfx, with explicit resource, swapchain,
shader, synchronization, resize, device-loss, and presentation ownership.
SDL3 continues to own windows, native handles, input, event integration, and
the canonical CPU presentation path. The independent low-level bgfx Nim C99
binding is [bgfxim](https://github.com/puffball1567/bgfxim). It is distributed
separately, remains useful without CBSS, and enters an application only when
its GPU profile is selected. The binding, typed resource adapter, SDL compositor
hook, callback-scoped bgfx Texture/RenderTarget resolution, and explicit
qualified capability profile are available. Typed compositor preflight now
checks both renderer target constraints and source provider, resource kind,
format, alpha mode, and dimensions before backend submission. Host Surface
negotiation applies the same alpha-mode and dimension constraints before
resource retention, preserving readback fallback. The bgfx constructor
requires exact source-kind, format, alpha-mode, and dimension coverage of the
qualified profile. The standard same-host compositor, restricted
cross-namespace presentation binding, RenderTarget color-attachment resolution,
rectangular clip/UV crop, bounded nested rounded-mask composition, typed
same-host offscreen `RenderTarget` composition, and portable shader source
contract are implemented. An opt-in hybrid direct/readback display path now
paints SDL texture-backed layers with completed raster pixels when direct
offscreen composition is unsupported. The opt-in Linux EGL/OpenGL compositor
draws into SDL-owned layers through shared textures and GPU fences. Linux Mesa
CI and an AMD Renoir run cover this mixed-layer path. Broader GPU pixel
qualification remains open. A later wgpu-native adapter
may implement the same CBSS-owned contract, but it is no longer the standard
provider or a release prerequisite.

Direct Surface capability queries retain typed limitation reasons for every
negotiation axis. `GpuDisplaySurface` can therefore preserve deterministic
readback fallback while tooling reports the exact rejected direct capability,
without parsing backend-specific strings.

Typed Vertex, Fragment, and Compute graphs now compile through an explicitly
imported build-only wrapper around the official bgfx `shaderc`. Compute graphs
include bounded work-group sizes, invocation builtins, integer/vector values,
and typed storage-buffer load/store operations. The runtime consumes a
bounded deterministic package containing only selected target variants, and
does not link or launch the compiler. The package validates version, stage,
target uniqueness, source identity, typed Uniform and storage binding layouts,
payload size,
checksums, and trailing data. Compute dispatch matches that retained layout
against the actual storage resource stages, formats, and access directions
before backend work.
See [GPU Shader Authoring And Packaging](gpu-shaders.md).

A same-host GPU RGB matrix pass now applies the immutable Canvas layer filter
coefficients to sampled Texture or RenderTarget pixels and writes premultiplied
RGBA8 output. This gives GPU-owned surfaces a bounded filter stage before
direct display or asynchronous readback. An independent 4×5 GPU channel matrix
can also transform RGBA together, including alpha derived from sampled color,
in direct and chained passes. A bounded radius 0–16 separable Gaussian blur
adds the first GPU spatial filter with an explicit sampled
scratch target and premultiplied output. A same-host drop-shadow pass reuses
that configurable blur,
offsets and tints its alpha, and composites the original source above it.
Bounded radius 0–8 GPU morphology adds component-wise dilation and erosion
over premultiplied RGBA, directly or in ordered filter chains.
A bounded 3×3 GPU convolution pass adds authored image kernels for sharpening
and edge effects, with optional alpha convolution and ordered chaining.
An alpha-mask pass multiplies a GPU-owned surface by another sampled surface's
coverage while preserving premultiplied output. Direct and chained masks can
invert coverage or blend its strength without rewriting the sampled image.
They can derive coverage from sampled RGB luminance, with explicit straight,
premultiplied, or opaque mask-alpha handling.
Masks of different dimensions can be positioned, clipped, and scaled in the
destination while keeping transparent coverage outside their bounds.
Placed masks and foregrounds can now select nearest or linear GPU sampling
through their materials, including when used in ordered filter chains.
They can also crop source-pixel rectangles before placement, with linear
sampling clamped inside each crop for texture-atlas use.
An independent-alpha source-over pass now composites two sampled GPU surfaces
into a premultiplied RenderTarget. Its filter-chain stage places an external
foreground over the current GPU-owned result. Normal, multiply, screen,
overlay, darken, lighten, color dodge, color burn, hard light, soft light,
difference, and exclusion complete the twelve separable blend modes for
GPU-owned surfaces. Hue, saturation, color, and luminosity add the four
non-separable modes. All sixteen use source-over alpha and premultiplied output.
Plus-lighter also adds clamped premultiplied color and alpha for GPU-owned
surface cross-fades, in direct composition and filter chains.
Direct composition and the filter-chain composite stage can scale foreground
opacity without rewriting the sampled surface. They can also position, clip,
and scale a foreground of different dimensions over a same-size backdrop.
An ordered GPU filter chain now combines up to eight RGB or RGBA matrix,
opacity, blur,
shadow, morphology, convolution, alpha-mask, source-over, and RG displacement stages over three reusable
scratch targets, carrying
premultiplied alpha into each stage and producing a display-ready RenderTarget.
The chain, direct blur, direct shadow, and direct morphology now preflight their complete work and
view budgets before the first pass. An owned
raster-filter display adapter now bridges published CPU
`RasterSurface` revisions through partial GPU uploads, the filter chain, and
the existing direct/readback display surface with bounded output buffering.
The adapter checks combined upload, filter, and readback work before starting
a changed frame, leaving the revision available for retry when the frame
budget or readback ring is full.
GPU-owned sampled images can also feed the chain before negotiated direct,
readback, or hybrid UI display with combined budget and backpressure checks.
A retained GPU-input filter display now owns reusable scratch and output
targets, so repeated GPU image revisions can reach the same UI paths without
caller-managed output rings.
Same-size source replacement keeps its display and Style registrations while
forcing one full upload of the new image before returning to dirty updates.
Filter-chain replacement keeps those registrations and reprocesses the current
raster without a redundant texture upload.
Explicit refresh requests do the same when an external GPU input such as a mask
changes while the raster revision stays fixed.
The filtered raster can also serve as a Style-owned Custom Paint underlay,
overlay, or alpha mask without an extra UI node. Underlays and overlays use
direct/readback/hybrid presentation; masks use completed raster pixels in a
readback or hybrid path. Collection invalidates only material consumers.
Ordinary Style subtrees use a shared SDL offscreen target for RGB matrix,
Gaussian blur, and packaged fragment filters on Linux EGL/OpenGL.

Bounded static/dynamic instanced draws now carry 1–5 packed vec4 values per
instance through the host and bgfx adapter, with typed vertex-shader inputs,
subrange validation, and up to 65,536 instances per draw. Motion Scene rectangle
batches upload changed snapshot records and a reusable material owns their
shader, pipeline, and quad resources. A revision-driven GPU Canvas attachment
submits changed scenes, clears empty scenes, and publishes completed readbacks
to ordinary UI paint. Typed Motion Timeline samples now share the UI frame
scheduler with GPU readback polling, and paint invalidation waits for completed
pixels.

Motion Scene snapshots can also flow through an ordered GPU filter chain into
a retained direct, readback, or hybrid UI display. The adapter reuses its source,
scratch, and output targets and retries changed revisions after backpressure.

CBSS will not claim exclusive ownership of the machine's GPU. A separate
backend process may own an independent compute device and return bounded Blob,
Stream, or immutable snapshot results. An in-process backend using the selected
GPU API may register compute work through a host-owned submission capability,
with one present owner and explicit queue, resource, fence, memory-budget,
device-loss, and shutdown rules. Different GPU APIs use bounded CPU staging by
default; platform-specific external-memory sharing is optional and never an
implicit requirement.

The GPU profile requires one selected provider and one presentation owner per
window. A versioned `GpuHost` supports either CBSS-owned resources or a
compatible application-owned host borrowed under explicit lifetime rules;
ownership is never inferred. Independent Nim GPU packages retain cross-frame
resources through budgeted owner-specific namespaces and submit work through
the shared frame scheduler. The mixed-layer fixture combines CBSS Motion
rendering and independent compute in one process and verifies that the scene
survives compute namespace teardown. Linux Mesa CI and AMD Renoir cover that
fixture. Recovery from an actual device loss and sustained GPU-memory
pressure remain production qualification work.

The complete staged plan, including GPU Canvas composition, visualization APIs,
application compute coexistence, game UI, external engine integration, and
WGSL-backed Custom Styles, is maintained in
[render-surface-roadmap.md](render-surface-roadmap.md). The Custom Style target
ends at declaratively attaching packaged shader paint to a CPU-defined CBSS
element and composing it through the existing Style, layout, clip, state, and
invalidation model. Shader-derived event geometry is a separate exploratory
track, not a default cost or a Version 0.4 release gate; ordinary elements and
Custom Styles retain their logical Box/transform hit path.

The GPU plan is paired with optional Little CMS color management. CMYK and ICC
source data remain canonical; monitor RGB is a derived soft-proof cache and is
not reused as print source data. OS-specific release artifacts include only
their selected bgfx renderers, while Little CMS and image codecs remain
compile-time capabilities. See
[Native Rendering And Color Capability Stack](native-rendering-stack.md).

## Motion, Transform, And Native Visual Surfaces

Status: `Version 0.4 scope implemented; later visual surfaces remain planned`

CBSS should support the CSS-inspired motion and geometric vocabulary needed by
modern application UI without adopting a browser or a virtual-DOM redraw
model. A change that animates paint-only state must not force unrelated nodes
to resolve style or relayout on every frame.

### Transforms And Transitions

Current and planned work:

- Implemented: `translate`, `scale`, `rotate`, transform origin, and 2D
  composition order use a single layout, paint, hit-test, clip, and
  RenderSurface coordinate contract. Canvas uses the same affine paint scopes.
- Complete the 2D vocabulary with typed skew and matrix operations while
  preserving the same inverse hit-test and transformed-clip contract.
- Add perspective, perspective origin, `transform-style: preserve-3d`, and
  `backface-visibility` only as a coherent 3D scene/composition contract;
  storing these values as transform metadata is not runtime completion.
- Implemented first runtime slice: declarative `transition-property`, duration,
  signed delay, timing function, reversal, cancellation, and reduced-motion
  behavior drive `opacity`, `color`, and `background-color`. Sampling is
  proportional to active tracks and does not require style resolution or
  layout on animation frames. Property, duration, delay, timing, and behavior
  lists cycle by index; unknown property positions are retained and the last
  matching property entry wins. Typed 2D `transform`, `translate`, `scale`, and
  `rotate` now interpolate through the shared affine paint/hit contract without
  relayout; additional typed values remain.
- Implemented: named typed keyframes bind through list-valued `animation-name`,
  duration, signed delay, timing function, iteration count, direction, fill
  mode, play state, and composition. Lists cycle by animation index, missing
  definitions retain their positions, and multiple tracks on one node progress
  independently. `opacity`, `color`, and `background-color` sample through the
  shared animation clock without per-frame style resolution or layout.
  Typed 2D transform values share the same paint/hit interpolation path.
  Animation and transition start, iteration, end, and cancellation lifecycle
  events use the normal typed dispatch contract. Additive composition and
  further value types remain later work.
- Implemented: frames are scheduled only while timed work, caret blink,
  scrolling motion, or Canvas requests one; idle UI remains event-driven.
- Implemented foundation: the animation clock accepts reduced-motion policy;
  platform preference adapters remain planned.

The current host and test contract is documented in
[declarative-motion.md](declarative-motion.md).

### Language-Neutral Declarative Motion ABI

Status: `Core authoring and execution contract implemented after Version 0.4`

The C ABI can construct styles, set generic animation and transition
declarations, register named keyframes, receive motion lifecycle events, and
drive the same retained transition/keyframe runtimes used by Nim. Foreign hosts
do not depend on private Nim layouts or backend objects.

ABI revision `0x00010012` exposes the Version 0.4 declarative-motion runtime
through the following additive public surface:

- an opaque keyframe-definition builder with create, destroy, clear, and
  ordered-step operations;
- copied step declarations so a caller may destroy or reuse the source
  `CbssStyle` immediately after adding a step;
- context-scoped registration, replacement, lookup, and removal of named
  keyframes, with deterministic behavior when an active definition is
  replaced or removed;
- transition and animation reconciliation through time-aware compute and
  recompute operations after style changes;
- one monotonic-time advance operation shared by transitions and keyframes;
- active-work, dirty-domain, sample-count, and next-deadline queries so an
  event loop can block while idle and repaint only when presentation changed;
- explicit reduced-motion policy and later platform-preference adapters;
- normal C ABI event dispatch for animation and transition start, iteration,
  end, and cancellation, using the lifecycle event vocabulary already exposed;
  and
- bounded status/error reporting for invalid offsets, missing names,
  unsupported values, invalid time, and ownership violations. No Nim exception
  crosses the ABI.

The function names and ownership contracts are now public in `include/cbss.h`.
Opaque owning handles use explicit destruction, step insertion and registration
copy their input, and no backend object, Nim reference, sequence, closure, or
exception crosses the boundary. Motion sampling is proportional to active
tracks and does not resolve styles or run layout. The current C context still
rebuilds its renderer-neutral paint/hit snapshot after changed samples; command
span patching remains a later performance optimization.

Shared and static C consumers now exercise ARC and ORC, deterministic time,
transition and keyframe sampling, reduced motion, deadline/idle state,
lifecycle payloads, copied ownership, cancellation, and invalid input. Existing
Valgrind and supported sanitizer lanes cover the same implementation. Remaining
qualification work is a small SDL3 C example that demonstrates blocking while
idle, broader multiple-animation/reversal cases, and targeted paint-command
span patching. Foreign-language wrappers remain thin packages built on this
contract and do not duplicate the motion engine.

### CSS-Like Motion Scene

Status: `CPU snapshots and typed timelines implemented; shape and image GPU
instance upload, UI Canvas, direct and filtered display, and timeline
scheduling implemented`

The opt-in CPU reference now stores bounded immutable rectangle, ellipse, ring,
sector, annular sector, line, triangle, simple polygon, and image batches inside
one Canvas, with stable
IDs, affine/opacity/z-order properties, viewport clipping, inverse-transform
picking, deterministic replacement, and cancellable
latest-request tokens. UI publication dirties only the Canvas's paint; a static
scene requests no continuous frames. Typed numeric tracks reuse AnimationClock
and FrameScheduler for easing, delay, finite repeats, pause/resume, and reduced
motion. The GPU path keeps image textures across revisions, supports atlas
regions, per-object color tint, color, sector-angle, and local transform tracks,
and timed sprite and visibility frames. It submits mixed shapes and images in
paint order. See [CPU Motion Scene](motion-scene.md) for the current API and
remaining primitive and backend work.

CBSS will provide a retained Motion Scene inside Canvas for motion graphics,
generative design, high-density charts, particles, sprites, and other visuals
whose animated object count should not become an equal number of ordinary UI
layout nodes. This is more than accepting a completed frame from an external
renderer: CBSS owns how visual objects are drawn, composed, clipped, layered,
hit-tested, scheduled, and presented inside the resolved Canvas box.

Application code and independent Nim libraries may own simulation, media
decoding, physics, effect calculations, procedural data, and business logic.
They publish typed object data or immutable scene snapshots. CBSS consumes
those results through its Motion Scene and executes the visible composition.

The intended authoring model combines CSS-inspired visual properties with
typed native extensions:

- shared properties such as transform, opacity, clip, mask, blend mode,
  filter, z-order, animation, and keyframes;
- stable visual-object identities for selection, pointer hit testing,
  dragging, handles, context menus, and inspection;
- native motion capabilities such as shaders, uniforms, particles, sprites,
  cameras, render layers, and compute workloads without pretending that they
  are standard CSS properties; and
- ordinary CBSS Boxes, text, controls, and overlays composed around and above
  the Motion Scene without a second window or WebView.

Dependency order is deliberate:

1. Complete declarative transition and declaration-bound keyframe behavior for
   ordinary UI. This establishes one clock, interpolation registry, reversal
   behavior, reduced-motion policy, and dirty-domain contract.
2. Add a deterministic CPU Motion Scene reference path. It must support
   batched object storage, stable IDs, snapshot replacement, cancellation, and
   headless tests without requiring a GPU.
3. Add the optional bgfx execution path using instancing, buffers, render
   passes, compute passes, and offscreen Canvas composition where appropriate.
4. Keep additional GPU providers behind the same Motion Scene and GPU Canvas
   contract rather than making them release prerequisites.
5. Add higher-level generative-design and motion-graphics libraries as normal
   Nim packages rather than hard-coding an After Effects, chart, or game
   product into CBSS core.

These constraints apply to the implemented CPU and bgfx Motion Scene paths.

- UI transitions and Motion Scene tracks use one monotonic time model and
  compatible typed interpolation rules.
- GPU handles and backend-specific shader objects do not enter `Node`,
  `ComputedStyle`, or the public ordinary-UI paint contract.
- A Canvas remains one layout participant even when its Motion Scene contains
  many thousands of visual objects.
- Worker-produced data crosses into the UI as bounded immutable snapshots or
  buffers; application code does not manage a thread per object.
- Preview updates may use latest-result-wins replacement, while deterministic
  export and test paths preserve requested frame order.
- Continuous frames are requested only while motion or rendering work is
  active; a static Motion Scene returns to event-driven idle behavior.

GPU, Little CMS color management, media, codec, and shader packages remain
opt-in imports. They are not re-exported by the standard umbrella module and
are not linked or deployed for applications that do not select them. A
CPU/SDL 2D profile remains a supported build target for 64-bit Raspberry
Pi-class Linux systems. GPU capability is detected explicitly and has a
deterministic CPU fallback or a clear diagnostic; installing CBSS source does
not imply shipping every native backend in the application artifact.

Compile-time capability profiles enforce this boundary rather than relying
only on linker dead-code elimination. A selected profile controls Nim imports,
native bridge builds, linker inputs, staged runtime libraries, shaders, codecs,
and generated assets. Unselected capabilities must be absent from the final
dependency closure. The configuration tool may generate a project-local
`cbss_app` entry module so application code retains one stable import while the
generated module imports and re-exports only the selected capabilities.

The supported profile families are:

- `standard`: ordinary UI, text, SDL 2D, CPU Canvas, events, accessibility
  semantics, transitions, the canonical CPU vector renderer, and the default
  controls;
- `motion-cpu`: `standard` plus the deterministic CPU Motion Scene;
- `gpu-bgfx`: Motion Scene and GPU Canvas through bgfx, including only the
  target's selected renderer backends;
- `color-managed`: `standard` plus Little CMS and ICC/CMYK soft proofing;
- separate opt-ins for media and image codecs, with PNG as the first standard
  lossless image capability and WebP remaining optional; and
- `full`: a convenience development/distribution profile that selects every
  capability supported on the target without changing their public contracts.

CI records stripped release artifact size and native dependency closure for
representative `standard` and `full` builds. A feature may not silently enter
`standard`, and unexpected artifact growth is treated as a release regression.
Runtime memory budgets remain separate because textures, decoded frames, font
caches, and scene buffers can dominate executable size on small systems.

This track extends the browser CSS-plus-Canvas/GPU authoring model instead of
reproducing JavaScript's main-thread limitations. Its product value depends
on hiding scheduling, batching, synchronization, and backend details behind a
Web-like import-and-mount experience for Nim authors.

The corresponding complex-game design treats CBSS as the frontend and
presentation owner rather than the gameplay engine. Fixed-step Nim simulation,
ECS, physics, AI, persistence, and networking publish bounded immutable scene
snapshots; a data-oriented Visual Scene batches tiles, sprites, particles,
chart-like marks, and other repeated objects without creating one CBSS Node per
item. CBSS composes that CPU/GPU-rendered scene with its HUD, controls, dialogs,
accessibility UI, and one final presentation owner. The detailed 2D target,
thread/snapshot boundary, interaction model, batching rules, and separate 3D
integration boundary are specified in
[render-surface-roadmap.md](render-surface-roadmap.md#complex-game-frontend-architecture).

### Optional Physics In Version 0.9

Version 0.9.0 includes [optional physics adapters](physics.md).
Box2D is the standard 2D choice and Jolt via joltnim is the standard 3D
choice. Each has its own import. Applications can use the shared clock and
pose types with a different engine, or omit physics entirely.

Available in 0.9.0

- Bounded fixed steps, per-tick controls, UI deadlines, pose snapshots,
  contact start and end events, and 2D Canvas placement.
- [Display interpolation](physics.md#interpolate-poses-for-display) for
  2D poses and 3D quaternion poses using the fixed-step clock's remainder.
- Boxes, circles, convex 2D polygons, spheres and vertical capsules.
- Mass, density, friction, restitution, linear and angular velocity, forces,
  acceleration, impulses, torque and closest-hit segment queries.
- [Collision layers and area queries](physics.md#collision-layers-and-area-queries)
  with independent filtering for ray, box, circle and sphere queries.
- [Distance joints and springs](physics.md#distance-joints-and-springs)
  with centre or world-space attachments and live frequency and damping
  changes in both engines.
- [Debug drawing](physics.md#debug-drawing) captures bounded wireframes for
  Canvas, Box2D contact normals and optional Jolt velocity lines.

The native test target is Linux x86-64 with both ARC and ORC. Gameplay,
engine-specific simulation features and 3D rendering
remain with the application and its libraries. Additional native profiles
require separate verification.

### Sprites And Tile Maps

Sprite animation and tile-map drawing are opt-in CBSS visual-asset surfaces,
not gameplay modules or general-purpose application widgets. They use the same
SDL renderer, texture cache, input routing, coordinate conversion, and frame
scheduler as Canvas, which avoids requiring a second lifecycle and
resource-management layer in an external package. Applications still supply
their own sprites, textures, map files, and application data. CBSS does not
bundle Tiled itself: its visual-surface module reads the needed subset of a
Tiled-exported JSON map, operates on that map data, and draws it through the
shared SDL/Canvas path.

Available in 0.9.0

- [Duration-based sprite playback](motion-scene.md#duration-based-sprite-playback)
  uses retained Motion Scene atlas regions. Clips support per-frame durations,
  finite or continuous playback, pause, resume, cancellation and sampled frame
  events. The player requests the next frame boundary and skips repainting
  repeated regions. Clips can also supply tracks for a shared timeline.
- [Tiled JSON maps](tiled-maps.md) support finite orthogonal tile layers and
  embedded atlas definitions. Canvas clips the map, culls offscreen cells,
  handles all eight flip combinations and schedules visible tile animations.
  The garden demo supports keyboard and [gamepad](gamepads.md) input for
  zoom, scrolling and visibility.
  The same viewport converts Canvas positions to cells for each layer.
- [Cached tile layers](tiled-maps.md#cache-layers) reuse visible raster surfaces
  and publish changes for animated cells and atlas edits. The retained CPU
  and SDL3 renderers use those regions to limit repainting. Pixel-aligned
  views retain overlapping rows and columns when scrolling across tile
  boundaries. Wrapped draws reuse the same texture when the grid fits.
- The [garden inspector](tiled-maps.md#inspect-a-map-in-a-form) supports
  pointer selection, arrow navigation and focus traversal between the map
  and form controls. The selection overlay follows the visible grid.

Remaining work:

- Evaluate TMX/XML and additional map orientations after the orthogonal JSON
  path is stable.
- Examples for animated application decoration, data-dense tiled views and
  game HUDs.

The user-facing API should remain declarative where possible. CSS-inspired
styles describe how a surface is placed and composed; typed Nim data and
callbacks describe sprite frames, tile data, and application-specific behavior.
CBSS owns image-sequence and map-layer presentation; movement, collision,
simulation, save state, and map semantics remain application responsibilities.

## Camera And Audio Media Capability

Status: `In progress`

CBSS should make camera previews, media visualization, and sound usable in the
same native application without treating them as browser-only features. Media
behavior remains an explicit typed API; CSS-inspired declarations describe the
layout and visual composition of the associated surfaces, not device access or
business policy.

### Camera And Video Input

The [camera and video preview](camera-preview.md) accepts timestamped RGBA
frames on a normal Canvas. The optional SDL3 provider enumerates cameras and
formats and starts a selected device only after an explicit request. It
reports permission and disconnection state. Same-size frames reuse the
raster and invalidate the mounted view for paint.

Tests cover a custom provider, empty enumeration, padded SDL rows, resizing
and independent Canvas invalidation. Physical camera and platform permission
checks remain open. Applications own recording, upload and retention.

### Audio

[Optional audio](audio.md) uses a pinned miniaudio 0.11.26 backend.
The mixer supports offline rendering, device playback, effects and music
groups, PCM and file sources, streaming, volume, pan, spatial positions,
pause, looping and scheduling on an absolute sample-frame clock. Explicit
capture delivers mono samples through a bounded ring and counts overruns.
All device management stays on the application thread.

Tests cover offline sample values, streaming, a silent playback device,
interruption and resume, and capture overflow. Physical device loss and
platform permission prompts still need native verification.

Audio is not a CSS property system. Styles can control the visual presentation
of an audio player, waveform, meter, or media control; typed APIs control what
is played, captured, mixed, or recorded.

## Pen, Touch, And Expressive Input

Status: `In progress`

CBSS should support pen input as more than mouse emulation. A stylus can still
participate in ordinary pointer interaction, while Canvas, drawing controls,
and applications that need it can receive the richer pen data without losing
the common event model.

Planned work:

- Implemented on the Version 0.3 development line: one typed pointer metadata
  contract shared by mouse, touch, and pen; source timestamps;
  stable-in-process device identity;
  optional pressure, tangential pressure, x/y tilt, rotation, distance, and
  slider axes; contact, buttons, eraser, and proximity state; SDL3 event
  conversion; Canvas/RenderSurface-local routing; C ABI transport; and
  deterministic injected-event tests. Axis availability is explicit and no
  unsupported value is fabricated.

- A typed `PenEvent` carrying stable-in-session device identity, local and
  window coordinates, contact state, buttons, eraser-tip state, and timestamp.
- Normalized pressure, tangential pressure, x/y tilt, barrel rotation,
  distance/proximity, and slider data when the operating system and device
  provide each axis.
- Down, up, motion, axis, button, proximity-in, and proximity-out handling,
  with pointer capture and Canvas-local coordinate conversion that agree with
  mouse and touch behavior.
- High-rate motion coalescing and stroke interpolation that preserve drawing
  quality without triggering a layout or full UI repaint for every sample.
- Declarative drawing surfaces where CSS-inspired styles control box placement,
  clipping, compositing, opacity, transform, and stacking; typed brush and
  application data control pressure-to-width, opacity, texture, and eraser
  behavior.
- Capability reporting and graceful fallback to ordinary pointer input. Not
  every OS, driver, or pen reports every axis, so unavailable data must be
  distinguishable from a meaningful zero value.
- Native device tests where contributors have compatible hardware, alongside
  deterministic injected-event tests for routing, pressure curves, and stroke
  generation.

## Versions 0.5 And 0.6 - Parallel Foundation Tracks

Status: `Version 0.5 released on 2026-08-18; Version 0.6 released on 2026-08-28`

Version 0.5 and Version 0.6 are separate release scopes developed in the same
foundation wave. Version 0.5 owns the first-party frontend runtime and general
Cue orchestration. Version 0.6 owns high-level authoring convergence,
cross-language Craft Drivers, layout, scrolling, virtualization,
accessibility transport, ownership, and the performance work required for
data-dense production applications. Work may proceed concurrently where the
contracts are independent, and Version 0.6 provides integrated production
validation of the Version 0.5 authoring APIs.

The implementation remains divided into small feature branches and pull
requests merged into `devel`. Parallel development does not justify a single
long-running branch or a cross-subsystem patch. Each version retains its own
release gate, while shared integration scenarios run continuously against
`devel`.

### Ownership Contract And Release Verification

Status: `Released in Version 0.6`

CBSS will guarantee its own ARC ownership and native-resource lifecycle when an
application uses the documented safe public API and follows its explicit
lifecycle rules. This guarantee covers references and resources owned by CBSS;
it does not claim to validate arbitrary user-created reference graphs, global
state, raw pointers, or foreign libraries.

ARC is the required release-verification baseline. ORC remains a supported
compatibility option, but cycle collection must not hide a cycle created by the
CBSS runtime, an official control, or a documented example. Static analysis can
reject known unsafe ownership shapes, but it cannot prove the absence of every
runtime leak. The release gate therefore combines static contract checks with
generated lifecycle probes.

The static verifier should:

- detect strong `UiRoot` back-references in handles or state captured by event,
  animation, render-surface, and scheduler callbacks;
- distinguish owning references from explicitly non-owning `{.cursor.}` handles
  and report a reference whose lifetime is not bounded by an owner;
- require native resources and foreign-provider handles to declare deterministic,
  idempotent `close`/`destroy` behavior and reject unsafe implicit copying of
  unique owners;
- validate C ABI create/retain/release/destroy contracts against the exported
  ownership manifest; and
- inspect CBSS core, official controls, generated bindings, and documented
  examples under the same rules.

The dynamic verifier should generate or accept lifecycle scenarios that mount,
interact with, replace, unmount, cancel, close, and destroy components under
`--mm:arc`. CI executes those probes with Valgrind and supported sanitizers,
including late callbacks, cancellation races, Blob/provider release, stream
shutdown, and C ABI consumers. A static pass is not reported as proof of leak
freedom without the matching runtime lifecycle pass.

The Version 0.4 motion gate runs declarative transition and keyframe lifecycle
tests under AddressSanitizer with both ARC and ORC on Linux, Windows, and macOS.
All three runners use LLVM Clang instrumentation. The Windows runner obtains
the native SDK/linker environment from Visual Studio but explicitly places the
standalone LLVM installation first in `PATH`, so the sanitizer compiler and
runtime remain the LLVM implementation. AddressSanitizer owns out-of-bounds,
use-after-free, and double-free detection. UndefinedBehaviorSanitizer runs
numeric, Flex, transform, transition, and keyframe paths on Linux and macOS.
LeakSanitizer checks retained widget, event, transition, keyframe, validation,
form, and text-input lifecycles on Linux through ASan's integrated LSan
detector. Some LLVM releases crash while standalone LSan scans nontrivial Nim
ownership graphs, so CI uses the integrated detector for both ARC and ORC.
ThreadSanitizer runs the concurrent worker-to-UI stream mailbox on Linux and
macOS. Windows uses the portable suite and ASan instead of requiring sanitizer
combinations whose runtime cannot be reliably linked with the CI toolchain.
Every sanitizer lane exercises ARC and ORC.

Nim 2.2.10's `Channel.close` destroys its internal mutex while the standard
library still holds it. The TSan task narrowly suppresses that teardown symbol;
mailbox send, receive, disposal, wake, and ownership races remain fatal. CBSS
also serializes `Channel.tryRecv` with producers because that Nim version reads
channel state before acquiring the channel's internal lock.

The Linux Valgrind lane remains the deterministic lifecycle and C ABI leak gate
because Valgrind is not treated as a supported portable Windows or current
macOS CI runtime. The `detect_leaks` ASan option is set only on Linux; neither
that option nor standalone LSan is passed to macOS or Windows.
Linux ASan test executables are linked as non-PIE to avoid address-space-layout
collisions between PIE randomization and the sanitizer shadow mapping. This is
a test-only linker policy and does not change release artifact hardening. The
Linux TSan lane uses the same test-only non-PIE policy for its shadow-memory
mapping and disables ASLR for the instrumented test process only.

This verification is development-only. Ownership tracing, generated probes,
sanitizer hooks, and verifier implementation code are not imported, linked, or
packaged into normal application artifacts. CBSS release branches and official
examples use the strict gate in CI. An optional checker may help advanced API
and adapter authors, but correctness of arbitrary application memory management
is outside the CBSS guarantee.

### Frontend Runtime And General Cue Orchestration

Status: `Released in Version 0.5`

CBSS will include an opt-in first-party Nim frontend runtime that joins retained
component state, typed Stores and Actions, selected subscriptions, owned
effects, asynchronous Commands, and Cue-based temporal orchestration. The goal
is the productive data flow familiar to JavaScript and TypeScript frontend
engineers, not API compatibility with React Hooks or Redux.

The primary authoring surface uses familiar names such as `createStore`,
`dispatch`, `select`, `subscribe`, `watch`, `effect`, `command`, and `cue` while
remaining ordinary typed Nim with parentheses and full LSP support. It does not
introduce Hook call-order rules, dependency arrays, virtual-DOM replay, or
whole-component-tree updates.

This authoring direction is fixed for implementation: retained fields for
local state; typed `createStore` / `dispatch`; focused `select` and owned
`watch`; explicit source-driven `effect`; typed `command`; standard event
properties; and readable Cue graph composition. Exact generic and result types
may be refined for safety, but the implementation must preserve ordinary Nim
syntax, LSP support, bounded updates, and the concise flow documented in
[Frontend Runtime Design](frontend-runtime.md).

Cue is the behavior-side graph that starts from one typed occurrence and then
advances serial and parallel branches automatically. `A -> B -> C` requires
only A to be externally triggered; `A -> (B + C + D) -> E` starts the middle
branches on one logical Cue tick and joins them according to an explicit
all/any/race policy before E. Relative start and end triggers, deadlines,
failure policy, cancellation propagation, and repeated-start policy are part
of the graph rather than application-maintained completion flags.

The first occurrence may be a standard UI Event, an existing `Signal[T]`, a
monotonic clock or media-timeline marker, component lifecycle, Store change,
Command completion, audio-analysis marker such as a kick or beat, game or
simulation event, or an adapter supplied by an independent Nim library. Cue
does not make these sources new `InputEvent` kinds and does not perform media
analysis. Continuous amplitude, spectrum, sensor, and frame data remain
bounded Streams or parameter sources; typed threshold, beat, marker, and
section occurrences trigger Cue sessions.

The optional [media and game adapters](cue-occurrences.md) deliver
timestamped markers, meter crossings, contact events and sprite entries
through the existing typed Signal trigger. Core tests use a virtual clock.

This boundary keeps CBSS useful beyond conventional controls: animation and
video editing, music-synchronized promotion video, generative design, motion
graphics, game UI, and later GPU scenes can share one deterministic trigger,
parallel orchestration, clock, ownership, and cancellation model. Cue remains
separate from Style resolution: transitions and keyframes own interpolation,
while Cue owns ordering, fan-out, joins, deadlines, completion, and
cancellation.

Cue exposes the substrate only: typed graphs, scoped ownership, clocks,
pause/resume, deadlines, completion, and cancellation. Application policies
such as game pause, cut-scene progression, or autosave timing are not CBSS
features and remain ordinary application logic.

The runtime is opt-in and must compile out when unused. State publication,
Selector evaluation, component patches, dirty-domain updates, asynchronous
delivery, and Cue deadlines remain bounded to affected work. Detailed API,
ownership, cancellation, scheduling, and test requirements are in
[Frontend Runtime Design](frontend-runtime.md).

Implementation order reuses the current code rather than recreating it:

1. Add retained `State[T]`, component-owned `watch`, exact invalidation, and
   `batch` over the existing Signal, ownership, and dirty-domain primitives.
2. Extend the existing `StateRuntime` with committed transactions and selected
   Store subscriptions.
3. Add owned Effects and Command adapters over the implemented StreamMailbox,
   StreamBridge, and UI-thread wake path. **Implemented.**
4. Implement the Cue graph core with serial edges, parallel fan-out, joins,
   deadlines, scoped cancellation, independent clocks, and virtual-clock
   tests. **Implemented.**
5. Connect Cue to the existing runtime contracts. Signal, retained State,
   Store commit, StoreSelector, Command, transition, keyframe, Canvas, and
   component lifecycle adapters are **implemented**.
6. Add traces, ARC/ORC and performance gates, and event/time/Signal-triggered
   orchestration demos before considering a foreign-language ABI.
   **Implemented**, including an opt-in bounded trace, release-build exclusion
   gate, standalone SDL3 demo, and virtual-clock headless contract test.

### Retained Reactive Form Validation

Status: `Released in Version 0.5`

Version 0.5 adds reusable typed rule declarations for native forms. The API
should feel familiar to engineers who have used JavaScript and TypeScript
validation libraries while remaining ordinary Nim with full LSP support. CBSS
owns efficient rule execution, retained control validity, reporting policy,
form coordination, focus, Style state, and accessibility semantics.
Applications continue to own rule selection, error wording, business policy,
transport, and authoritative backend validation.

The normal authoring flow is intentionally direct:

```nim
let emailRules =
  validationRules[string]()
    .required("Email is required")
    .maxLength(254, "Email is too long")
    .email("Enter a valid email address")

let emailInput = ui.textInput(
  emailAddress,
  validation = emailRules,
  reportOn = ValidationReport.onBlur
)
```

Rules are prepared once, can be imported or injected, and remain independently
testable through `emailRules.validate(value)`. Attached controls keep validity
current as values change while error reporting remains configurable as
`onInput`, `onBlur`, or `onSubmit`. Invalid intermediate values remain editable
rather than being rejected at the key-event boundary.

The Version 0.5 built-in validator set contains these 40 synchronous
operations:

- **Presence and strings:** `required`, `optional`, `minLength`, `maxLength`,
  `exactLength`, `notBlank`, `matches`, `contains`, `startsWith`, and
  `endsWith`.
- **Formats:** `email`, `url`, `uuid`, `ipAddress`, `date`, `time`, and
  `dateTime`. The `matches` string validator provides explicit regular-
  expression validation.
- **Numbers:** `min`, `max`, `range`, `integer`, `positive`, `negative`,
  `finite`, and `multipleOf`.
- **Comparison and selection:** `equalTo`, `notEqualTo`, `oneOf`, `notOneOf`,
  `sameAs`, and `differentFrom`.
- **Collections and multiple selection:** `minItems`, `maxItems`, `exactItems`,
  and `uniqueItems`.
- **Files:** `maxFileSize`, `allowedMimeTypes`, `allowedExtensions`, and
  `maxFiles`.
- **Extension point:** `custom`.

The implementation is subject to the following performance and behavior
constraints:

- Chaining builds typed descriptors or a bounded tagged representation once,
  not a heap-allocated sequence of capturing closures per input event. Built-in
  validators do not capture component or `UiRoot` ownership.
- Synchronous validation borrows its input where possible, performs no string
  copy on the success path, and stops at the first failure by default. Explicit
  all-error collection is opt-in and may allocate only when recording failures.
- `matches` accepts a compiled regular-expression value so input events do not
  compile the same expression repeatedly. Pattern syntax errors are reported at
  construction or compilation time where the selected Nim regex backend permits
  it, never once per keystroke.
- `optional` short-circuits validators that do not apply to an absent value;
  `required` and `notBlank` remain distinct so an empty string and a
  whitespace-only string have explicit behavior.
- Cross-field comparisons declare an explicit peer dependency. A peer change
  revalidates only registered dependants, with bounded cycle protection; it does
  not subscribe every field to the entire form.
- File validators inspect immutable Blob/file metadata and bounded counts. They
  do not synchronously read file contents, infer MIME types from untrusted bytes,
  or perform transport work on the UI thread.
- `custom` accepts an ordinary typed Nim procedure. Capturing closures remain an
  explicit opt-in cost rather than the built-in path.
- Network-backed and application-state checks are Commands, not hidden
  validators. Username availability and similar checks may use Joubako after
  synchronous local validation succeeds; Command ownership handles
  cancellation and stale-result rejection.
- Validation and normalization remain separate. Operations such as trimming,
  case conversion, Unicode normalization, coercion, parsing, and default-value
  insertion must not silently mutate a value while a validation chain is being
  evaluated.

The first release is field- and form-focused rather than a clone of a
TypeScript schema library. Later opt-in modules may add more string formats and
runtime schemas for nested arrays, objects, tuples, records, enums, literals,
unions, discriminated unions, intersections, defaults, preprocessing,
transforms, pipelines, and recursive data. Nim already represents many of these
statically, so they should be added only where runtime input validation provides
clear value. The eventual validation surface may contain roughly 70 to 80
focused operations without placing unused format or schema modules in a normal
CBSS application binary.

`form.checkValidity()` checks without forcing visible reports;
`form.reportValidity()` exposes failures and focuses the first invalid control;
and `form.submit()` validates before collecting one immutable FormData snapshot
and dispatching application code. The full behavior, ownership, performance,
and test contract is in [Form Validation Design](form-validation.md).

Implementation coverage includes all 40 operations, six retained control
families, invalid Style and AT-SPI state, form-level validation-first submit,
first-invalid focus, explicit cross-field dependency updates, ARC/ORC tests,
and a release benchmark for typed and precompiled-regex rule paths.

### High-Level Authoring And Cross-Language Craft Drivers

Status: `Released in Version 0.6`

The C ABI is a stable engine protocol, not the intended application-authoring
experience. Version 0.6 adds a canonical high-level contract above it so a host
language can use CBSS without exposing Nim memory management, raw opaque
handles, explicit parent wiring, discarded construction results, dirty-domain
plumbing, or callback trampolines in ordinary application code.

The shared contract covers:

- scoped application and `UiRoot` lifetime, nested Box/Text/Image/Canvas and
  reference-control construction, component mount/unmount, and deterministic
  resource disposal;
- typed Style values, Craft Style loading, public Style Slots, Craft Pack
  capability checks, atomic replacement, and diagnostics;
- standard event properties, removable observers, focus, navigation, retained
  State/Store updates, validation, Commands, and Cue entry points;
- language-neutral status, error, callback-lifetime, cancellation,
  thread-confinement, string, Blob, FormData, and ownership rules; and
- bounded invalidation so a high-level Driver cannot regress retained updates
  into whole-tree replay.

Drivers use the idioms of their host language rather than transliterating Nim
syntax. Rust may use ownership guards and `Drop`; C++ may use RAII and scoped
builders. Those surfaces must still produce the same component nesting, Style
precedence, event order, lifecycle, diagnostics, and dirty-domain effects.

The contract is described by versioned machine-readable API and capability
metadata. Generated low-level bindings and shared conformance fixtures prevent
each Driver from becoming a handwritten reinterpretation of CBSS. ABI version
negotiation and capability queries must fail before partial construction when
a Craft requires unsupported behavior.

Version 0.6 requires the canonical Nim facade plus maintained Rust and C++
reference Drivers. Their integration suites construct and interact with the
same reference applications, load the same Craft Style fixtures, compare
resolved semantics and event traces, and exercise normal, error, cancellation,
and teardown paths under the available memory tools. Adding another
C-interoperable host must not require changes to layout, paint, event, or Style
semantics in the CBSS core.

Current implementation status: the machine-readable capability contract and
runtime negotiation API are complete. The C++14 and Rust reference Drivers
cover deterministic ownership, typed Style values, scoped Box/Text/Image
construction, layout queries, structured failures, replacement event handlers,
owned additive subscriptions, callback-boundary failure containment, synthetic
event fixtures, ARC/ORC linking, and lifecycle checks. Event kinds are generated
from the canonical registry rather than duplicated by a Driver. The Version 1
Craft Style JSON exchange format now has a strict bounded parser, typed
`StyleSheet` compilation, stable diagnostics, canonical normalization, a
machine-readable schema, and shared positive/negative fixtures. Public Style
Slots and atomic retained replacement are implemented for Nim components:
component-owned invariants retain precedence, failed candidates leave the old
Style active, mounted identity and interaction state survive replacement, and
only matching Slot subtrees are invalidated. ABI `0x00010018` now exposes the
same Slot, Craft Style, Craft Pack, active-item, and structured-diagnostic
contracts. The C++14 and Rust Drivers load and replace both formats through
high-level APIs, and their reference suites verify Slot scoping,
component-owned precedence, atomic failure, diagnostics, and Pack lifecycle.
The same ABI now provides atomic subtree removal with generation-safe Node ID
invalidation and deterministic cleanup of interaction, events, Style, motion,
scroll, Craft Slots, and Render Surfaces. The C++ and Rust Drivers expose that
lifecycle directly, release their callback holders only after native teardown,
and make detached subscription tokens immediately observable. Both reference
Drivers now provide atomic `CraftComponent` construction, automatic component
root Style Slots, component-scoped child Slot declarations, explicit unmount,
and retained Text/Image/group/attribute/state mutation. Their shared behavior
fixtures verify stable Node identity and handlers across updates, rollback on
C++ exceptions and Rust `Err`/panic, and complete unmount. Both Drivers now
provide typed retained Stores with reducer dispatch, nested committed
transactions, selected equality, deterministic subscriptions, queued
reentrancy, and failure recovery. Component-owned selected watches and weak
retained-mutation handles now connect changed projections to existing nodes and
detach at component teardown. Typed navigation is now implemented in both
reference Drivers: application-defined destinations, stable stack-entry
identities, push/replace/back/forward history, branch truncation, revisions,
dirty-domain metadata, pluggable navigation drivers, deterministic listeners,
failure recovery, and RAII/`Drop` teardown match the canonical Nim contract.
Retained screen hosting and semantic typed Link activation now also match the
canonical contract in both Drivers: disjoint screen roots remain mounted,
inactive roots are inert and `display: none`, stable history entries restore
their own focus, and click/Enter activation preserves user-handler ordering,
disabled behavior, prevent-default, and accessible link semantics. ABI
`0x00010018` adds inherited inert-state and subtree-first-focusable primitives
so Drivers do not duplicate engine focus ordering. ABI `0x00010019` and both
reference Drivers now provide the typed Validation core: all 40 synchronous
rules, retained reporting policy, live peer references, custom checks, and one
canonical bounded regex/string-format implementation. Both Drivers now also
provide typed Commands with matching policy, worker-to-UI delivery,
cancellation, backpressure, ticket observation, and disposal semantics. Both
Drivers now also expose typed Cue graphs with iterative serial progression,
delayed parallel branches, all/any/race joins, restart/ignore/queue/parallel
start policies, monotonic logical clocks, pause/resume and rate control,
cancellation, late-completion rejection, and component-owned teardown.
Screen-transition hooks now also match across Nim, C++14, and Rust: the legacy
sync remains immediate, the time-aware path keeps old and new retained roots
visible with input restricted to the incoming screen, and the host exposes a
monotonic next-frame deadline for event-wait integration. Start, advance,
completion, cancellation, navigation reentry, and screen-disposal ordering are
covered by Driver fixtures. Retained
`ValidationControl[T]` attachment and heterogeneous `ValidationForm`
check/report coordination are now implemented in both reference Drivers.
High-level Blob ownership, immutable ordered FormData construction,
payload-bearing handlers/subscriptions, and validation-first submit delivery
are now implemented in both reference Drivers. Typed field registration,
automatic retained-value collection, disabled-field exclusion, and collected
submit delivery now also match in C++14 and Rust. The first integrated
cross-Driver reference application now compares a versioned C++14/Rust trace
covering Craft Style layout, event order and invalidation, FormData submit,
Store transactions, Navigation, Command and Cue cancellation, late-completion
containment, diagnostics, and subtree teardown against one checked-in
expectation. The same C++14 and Rust applications now render their shared Craft
Style through one test-only deterministic PPM backend. Both outputs must match
each other and a checked-in baseline byte for byte; the fixture covers layout,
rounded background, border, shadow, and `oklab` linear-gradient paint without
introducing platform-font variance. The PPM entry point is excluded from normal
C ABI artifacts. Cross-Driver trace and reference-image conformance are now
complete for the Version 0.6 Driver contract.

This scope does not require one source syntax across languages, runtime loading
of arbitrary foreign binaries, or pixel identity across different font and
platform backends. It does require equivalent supported behavior and an
authoring layer that is materially higher-level than calling C functions
directly. The complete naming and distribution boundary is in
[Craft Ecosystem](craft.md).

### Production Layout, Scrolling, Virtualization, And Accessibility

Status: `Released in Version 0.6`

The existing percentage, automatic, intrinsic, min/max, Flex, retained-scroll,
semantic-tree, focus, and AT-SPI adapter foundations are not restarted. Version
0.6 closes their remaining executable and platform gaps:

- complete the remaining percentage, `auto`, intrinsic, min/max, `box-sizing`,
  multi-line Flex, `align-content`, writing-axis, text-overflow, and background
  geometry consumers needed by production layouts;
- keep scrolling as a paint/hit coordinate transform rather than a reason to
  resolve Style or recompute layout, coalesce wheel and drag input once per
  frame, and preserve stable scrollbar, popup, clipping, and hit behavior;
- define a typed viewport/data-virtualization contract with stable item keys,
  visible-range requests, estimated extents, measured correction, overscan,
  focus retention, accessibility range semantics, and bounded node reuse;
- keep virtualization opt-in at the list/grid component boundary rather than
  silently changing the semantics of every ordinary Box tree;
- connect the platform-neutral semantic tree and AT-SPI model adapter to the
  Linux D-Bus transport, including roles, names, values, states, actions,
  focus, selection, expansion, and deterministic object lifetime;
- preserve external future UIA and NSAccessibility adapters behind the same
  semantic contract without claiming untested platform support; and
- prove that local changes are `O(dirty)`, scrolling and virtualized range
  changes do not rebuild unrelated UI, and an idle application returns to the
  event wait.

The integrated reference scenario is a data-dense list/grid foundation rather
than a bundled styled Data Grid widget. It must exercise large logical data,
virtualized materialization, keyboard and pointer interaction, scrolling,
focus, semantic range exposure, Store updates, asynchronous Commands, and Cue
feedback without retaining one node per logical row.

The first virtualization unit is implemented. `VirtualExtentIndex` prepares
sparse measured corrections once, and `planVirtualRange` computes visible and
overscan ranges from a logical item count without re-sorting them during
scroll. It supports scroll anchoring, enforces a hard materialization cap, and
emits only bounded item geometry plus leading/trailing spacer extents. Its
storage and planning work do not grow linearly with the logical row count.
`VirtualNodePool` now reconciles that bounded geometry by application-provided
stable keys. Retained keys preserve Node ID and component lifecycle; only
entering/leaving keys mount or unmount, reverse scrolling and reordered data
restore direct-child order, and partial factory failures roll back newly added
roots. Dedicated-host validation prevents the pool from disposing unrelated
UI, while release benchmarks prove retained node capacity and reconcile cost do
not scale with logical row count.

Stable-key focus retention is now available through `VirtualFocusMemory`. It
captures a focused descendant before its item root is disposed, restores it
when the same logical key is rematerialized, preserves focus-visible state, and
uses the global interaction focus serial to avoid stealing focus after another
operation. Explicit node codes survive internal component reordering; the
automatic relative path keeps the feature usable without requiring IDs or test
codes on every control.

Accessibility range exposure is now connected to the same bounded pool.
Materialized item roots receive one-based positions and the full logical set
size, retained keys update those values after data reordering, and the neutral
semantic tree plus AT-SPI snapshot/diff preserve them. Invalid values fail
without mutating prior semantics. No placeholder semantic nodes are allocated
for offscreen items, and collection/item roles remain explicit component-owned
meaning rather than a guess made by virtualization. This completes the
virtualization-specific Version 0.6 semantic stack; broader production layout
work remains a separate task in this section.

The opt-in Linux AT-SPI D-Bus transport is now implemented behind
`-d:cbssLinuxAtspi`. It registers stable snapshot objects and the Application,
Accessible, Action, and Component interfaces, embeds the application root in
the AT-SPI registry, and dispatches focus and activation through existing UI
mechanisms. Invalid snapshots are rejected before publication, all external
paths and actions are checked against the current snapshot, and teardown is
idempotent. An external `gdbus` client verifies the live protocol under ARC and
ORC in an isolated session, with the same lifecycle covered by Valgrind. Text,
EditableText, and Value remain deliberately unadvertised until their full
operation surfaces exist; real assistive-technology validation remains distinct
from protocol integration.

Executable `box-sizing` is also complete. Quantitative dimensions, min/max
constraints, and flex-basis now distinguish CSS-default `content-box` from
`border-box`; padding and visible borders are counted once, while child
percentage sizing, intrinsic layout, aspect ratios, scroll gutters, clipping,
and positioned descendants share the derived content geometry. Application
and component-library resets remain explicit Style injection rather than an
engine-wide compatibility default.

Multi-line Flex layout is complete for the accepted v0.6 value surface.
`flex-wrap` and `flex-flow` collect row or column lines, `wrap-reverse` mirrors
their cross-axis placement, and `align-content` supports start/end/center,
space-between/around/evenly, and stretch. Grow and shrink are resolved per line
with min/max freeze and redistribution. Independent main/cross gaps, ordering,
absolute/display-none exclusion, max-size-constrained auto dimensions, and
scroll overflow metrics are covered by the same layout result.

The remaining physical main-axis values are also executable. `row-reverse` and
`column-reverse` place each order-modified line from main-end while retaining
the same node, paint/hit, focus, and accessibility order. They compose with
wrapping, cross-axis reversal, gaps, margins, justification, intrinsic sizing,
and typed property authoring.

Horizontal first-baseline alignment is executable for row and row-reverse
containers. Text ascent/descent and line-height leading, synthesized image and
box baselines, nested row propagation, per-line wrapping, margins, and
`align-self` overrides share the normal layout result used by paint and hit
testing. Column baseline currently falls back to cross-start; vertical baseline
sets remain coupled to the future writing-mode contract.

### CSS Property Runtime Completion

Status: `The accepted Version 0.6 subset is released; remaining matrix work`
`continues in dependency order`

The canonical property target remains in
[css-property-support.md](css-property-support.md), and every targeted property
has a provisional rank in
[css-property-implementation-order.md](css-property-implementation-order.md).
Those ranks are planning input rather than a fixed execution order. Packages
required by the Version 0.6 production scenarios are release gates; lower-value
independent properties may move to a later release when they do not affect the
layout, scrolling, virtualization, accessibility, or frontend-runtime
contracts.

A property is not complete merely because the registry accepts its name or
ComputedStyle preserves its value. Promotion to `Runtime` requires a consumer
in layout, paint, text, hit testing, input, accessibility, or another visible
runtime subsystem, together with focused behavior and boundary tests.

Before publishing a new completion percentage, audit every current `Computed`
entry against the implementation. The 2026-08-26 audit promoted executable
`aspect-ratio`, `letter-spacing`, `font-size-adjust`, `order`, and textarea
`resize` behavior. Its identified Cosmic Text gap for `word-spacing` is now
closed across shaping, wrapping, rasterization, caret/hit geometry, and
retained text controls. The matrix,
implementation order, default registry, and generated summary remain
machine-checked, while semantic promotion requires code-and-test review.

Candidate work packages:

- **Remaining Flex and axis fidelity.** Build on executable `box-sizing`,
  multi-line Flex, horizontal first-baseline alignment, and selective
  descendant re-arrangement after grow, shrink, basis, or stretch changes;
  complete logical/writing-axis behavior. Preserve stable intrinsic sizing,
  percentage resolution, scrolling overflow, and dirty-subtree behavior across
  all four main-axis directions.
- **Background geometry and composition.** The first executable slice now
  connects `background-position`, `background-position-x`,
  `background-position-y`, `background-size`, `background-repeat`,
  `background-clip`, and `background-origin` to one shared geometry contract
  consumed by SDL3 and the deterministic headless rasterizer. It covers one
  linear-gradient layer, contextual lengths and percentages, the three box
  areas, and repeat/no-repeat/repeat-x/repeat-y without emitting one paint
  command per tile. Two-value and multi-layer syntax, raster-image intrinsic
  sizing, `space`/`round`, attachment, and blend behavior remain later slices.
  Those additions must preserve bounded work, idle scheduling, and identical
  authored semantics across CPU and optional `bgfxim` GPU backends.
- **Everyday text behavior.** Build on executable `text-transform`, whose
  locale-neutral Unicode case mapping now shares source/display byte mapping
  across measurement, caret geometry, hit testing, selection, input, and paint.
  UTF-8-safe normal word wrapping, `overflow-wrap`, legacy `word-wrap`,
  `word-break: break-all`, no-wrap, and preformatted soft-wrap suppression now
  share measurement, caret, hit, layout, and Cosmic Text behavior. Finish
  soft-wrapped multi-line overflow behavior on top of executable single-line
  `text-overflow: ellipsis`. Executable positive and negative `text-indent`
  now shares first-line shaping, wrapping, caret/hit geometry, ellipsis, and
  paint behavior across the reference and Cosmic Text engines. Executable
  `text-align` now aligns each explicit and soft-wrapped line across shaping,
  bitmap paint, caret geometry, hit testing, SDL3 debug rendering, and shaping
  caches; it composes with first-line indentation. Until writing direction is
  implemented, `start` and `end` intentionally use horizontal-LTR semantics.
  Keep `text-align-last` computed-only until the shared text contract exposes
  final visual lines and lines preceding forced breaks. Next add percentage
  indentation and advanced `text-wrap`
  balance/pretty/stable behavior, locale-aware `word-break: keep-all`, browser-
  useful whitespace collapsing, hyphenation, and a future explicit locale
  contract for language-specific casing. Letter and word spacing are connected
  across both text backends, retained text controls, caret/hit geometry,
  selection, wrapping, and rasterization.
- **Writing direction and logical geometry.** Replace the current
  horizontal-LTR physical aliases with explicit `direction`, `unicode-bidi`,
  and `writing-mode` behavior before claiming general logical-property
  compatibility. Layout, text shaping, focus traversal, scrolling, and hit
  geometry must agree on the resulting axes.
- **Visual effects and advanced text.** Connect `filter`, `backdrop-filter`,
  masks, blend/isolation behavior, and the remaining decoration and typography
  properties only through shared paint/text contracts with deterministic
  headless references. The canonical CPU implementation and optional GPU
  acceleration must not assign different authored semantics or make the
  standard profile depend on a GPU.

Every selected work package includes negative and unsupported-value
diagnostics, cross-backend reference tests where pixels are affected, and
performance tests proving that a local property change does not resolve or
relayout unrelated subtrees. `No plan` properties remain outside these
candidates unless a later design decision explicitly moves them into the
target.

### Parallel Version 0.5 And 0.6 Delivery Order

1. Freeze release baselines for authoring, Driver semantics, layout, scrolling,
   focus, accessibility, ownership, idle scheduling, and dirty-work complexity.
2. Freeze the high-level API/capability schema and implement the Rust and C++
   reference Craft Drivers over the versioned C ABI.
3. Implement `State[T]`, owned `watch`, `batch`, selected Store transactions,
   Effects, and Commands over the existing runtime primitives.
4. Complete the production layout consumers and their intrinsic, percentage,
   min/max, Flex, text, and writing-axis tests.
5. Complete transform-only scrolling and the typed virtualization stack. Range
   planning, stable-key bounded node reuse, component lifecycle reconciliation,
   focus retention, logical accessibility range exposure, and their large-data
   behavior and performance gates are implemented.
6. Connect the semantic tree to the Linux AT-SPI D-Bus transport and run
   headless adapter plus real-session integration coverage.
7. Implement Cue triggers, serial and parallel graphs, joins, clocks,
   cancellation, and integration with Store, Signal, Command, transition,
   keyframes, Canvas, and component lifecycle.
8. Rewrite first-party application demos through the canonical nested
   component API so `parent = some(...)` and `discard` remain low-level escape
   hatches rather than the advertised application workflow.
9. Run the integrated large-data application scenario and Driver conformance
   applications under ARC and ORC, sanitizers, Valgrind, Wayland E2E,
   accessibility inspection, and release performance budgets before the
   Version 0.6 release branch is created.

## Craft Ecosystem And Portable Style Distribution

Status: `Driver, Style, and Pack foundations released in Version 0.6;`
`CLI and ecosystem expansion follow`

`Craft` is the public umbrella term for reusable components, styles, design
systems, and UI libraries built on Clay Board Style System. CBSS is the board
and shared foundation; independent engineers distribute the work crafted on
that foundation.

The ecosystem vocabulary is:

- **Craft Component:** a retained reusable component with explicit public
  style slots and component-owned behavior;
- **Craft Style:** an external, portable presentation definition that can be
  replaced without replacing application behavior;
- **Craft Pack:** a versioned distribution of components, styles, assets, and
  compatibility metadata; and
- **Craft Driver:** a host-language adapter that loads and applies Craft data
  while preserving one CBSS semantic contract.

The delivery sequence is:

1. In Version 0.6, freeze the vocabulary, public style-slot contract,
   precedence rules, and versioned capability identifiers.
2. In Version 0.6, add atomic Craft Style replacement that preserves mounted
   nodes, state, events, focus, and accessibility identity while invalidating
   only affected dirty domains.
3. In Version 0.6, define a deterministic language-neutral Craft Style
   representation with parser diagnostics, validation, and compiled-cache
   behavior. It remains CSS-inspired rather than CSS-compatible and cannot
   embed arbitrary business callbacks.
4. In Version 0.6, define the Craft Pack manifest foundation for components,
   Style assets, fonts, images, optional visual capabilities, integrity
   metadata, and CBSS compatibility.
5. In Version 0.6, expose Craft Style loading through the versioned C ABI and
   high-level Craft Drivers without creating separate layout, paint, or event
   semantics for each host language.
6. After the core contract is proven, update CLI templates and documentation
   from generic plugin terminology to the Craft model, then prove that
   independently authored packs can be installed, replaced, tested, and
   removed without vendoring another CBSS runtime.
7. Starting in Version 0.6, add cross-driver fixtures showing that one Craft
   Style produces equivalent resolved values, dirty-domain behavior,
   diagnostics, and reference images from multiple supported host languages.

The canonical Craft Component implementation and examples remain normal Nim
packages. Other supported hosts distribute components as normal packages for
their language and author them through a conforming Craft Driver. Craft Style
is the portable language-neutral presentation layer shared by those packages.
This distinction avoids inventing a dynamic foreign-plugin ABI while still
allowing one visual definition and one runtime contract to be reused across
languages. The complete terminology and boundary design is in
[Craft Ecosystem](craft.md).

## Version 0.7+ - Visual And Native Capability Sequence

Version 0.7.0 shipped the [visual rendering foundation](#version-07-visual-rendering-release-scope).
Version 0.8.0 expanded GPU rendering, Canvas and Motion Scene support as
described in the [release notes](../CHANGELOG.md#080---2026-12-14).
Version 0.9.0 brings games and multimedia into native forms. The
[release](../CHANGELOG.md#090---2026-12-18) includes sprite playback,
[Tiled panels](tiled-maps.md), [Box2D and Jolt](physics.md) with joints,
interpolated poses and debug drawing, [gamepad navigation and Canvas
input](gamepads.md), [camera previews](camera-preview.md),
[audio mixing and capture](audio.md) and [media and game Cue
triggers](cue-occurrences.md). Automated checks cover CBSS input routing,
frame handling and audio processing with virtual devices, simulated frames
and silent audio. Device-specific compatibility requires separate testing.

The following numbers are provisional planning targets.

- **Version 0.10** covers touch and expressive input, gesture arbitration,
  tablet workflows and integration with application controls.
- **Version 1.0** targets API and ABI stability, cross-language coverage,
  ecosystem hardening and production readiness.

### Optional 3D Authoring Foundation

The 3D rendering module remains a separate proposal beyond the 0.9 scope.

CBSS should become a UI and visual foundation on which applications can build
3D modeling tools and game engines. Beyond accepting an external renderer's
texture, an optional first-party 3D module should make code-authored 3D scenes
practical without requiring each application to recreate the same viewport
machinery. The initial scope should include perspective and orthographic
cameras, camera transforms and viewport controls, scene transforms, basic mesh
and procedural-geometry authoring, materials and lights, frame submission, and
coordinate conversion and picking for tools. It should reuse the existing
Canvas/RenderSurface placement, input routing, clipping, frame scheduling, and
bgfx host contracts. The camera here is a 3D viewpoint, separate from the
[camera/video input](camera-preview.md) introduced for Version 0.9.

This is an opt-in foundation, not a mandatory 3D engine. Applications or
specialized libraries still own modeling workflows, asset pipelines, physics,
gameplay, and engine policy. Existing engines can continue to provide their
own 3D renderer through the same composition boundary; using the first-party
3D module must not be required to use CBSS as their UI layer.

The module must be imported explicitly and must not be re-exported or imported
transitively by the standard CBSS entry point. Its bgfx bindings, native
libraries, shaders, assets, and runtime initialization must be absent from a
normal 2D/UI build that does not select it. Release gates include comparing
2D-only and 3D-enabled build dependencies and binary contents, plus viewport,
input, resize, device-loss, resource-lifetime, and idle-frame tests. The exact
release number and API shape remain open until the existing GPU composition
contract is proven in applications.

### Version 0.7 Visual Rendering Release Scope

Status: `The GPU host, drawing-engine compute, Custom Paint, retained vector,
RasterSurface, direct/fallback display-surface, and typed shader-authoring
baseline shipped in Version 0.7.0 on 2026-09-19.`

Version 0.7 combines the CPU and GPU expression tracks. The original visual
scope is listed below. [GPU Canvas Capability](#gpu-canvas-capability) tracks
implemented GPU features and remaining production qualification.

- complete CSS-inspired color authoring and defined interpolation behavior for
  gradients, transitions, Canvas, ICC-managed source colors, and GPU materials;
- advanced CPU Canvas paths, text, images, cached layers, masks, filters, blend
  behavior, and deterministic headless references;
- complete CBSS-owned CPU vector rasterization with fill rules, stroke
  outlines, subpixel coverage, clipping, masks, and retained dirty tiles;
- a retained `RasterSurface` that creates an explicitly sized RGBA8 image,
  accepts bounds-checked rectangular updates with an explicit source stride,
  merges dirty regions per published revision, and composites the current
  revision inside an ordinary Canvas or Box-owned content region;
- one raster-surface composition contract across SDL3 and the deterministic
  headless backend, including clipping, opacity, transforms, stacking, DPI,
  resize, visibility, input coordinates, color-space and alpha declarations,
  deterministic teardown, and cache invalidation without relayout;
- backend uploads that update only changed raster regions when supported,
  bounded full-upload fallback otherwise, and tests proving that a small
  update does not rebuild unrelated UI or copy an unbounded historical queue;
- an optional bgfx GPU Canvas backend for textures, buffers, render targets,
  graphics pipelines, compute pipelines, offscreen rendering, and composition
  inside a normal Canvas-owned layout region;
- backend-neutral Custom Style stages for bounded `underlay`, `overlay`,
  `mask`, and `filter` painting over CPU-resolved Box geometry and retained
  content, with provider-specific shader languages kept behind the adapter;
- optional Little CMS integration that preserves CMYK and ICC source data,
  provides display soft proofing and separation inspection, and never treats
  monitor RGB as print source data;
- a deterministic CPU Motion Scene reference path followed by batched GPU
  execution for shapes, text, images, particles, sprites, chart marks, and
  generative objects without one Box node per visual object;
- the independently distributed [bgfxim](https://github.com/puffball1567/bgfxim)
  low-level bgfx Nim C99 binding and one compatible selected bgfx runtime
  configuration per process;
- explicit owned and borrowed `GpuHost` modes, one Surface/Present owner, and
  documented bgfx renderer context, platform-data, presentation, resize,
  frame, shutdown, and device-loss lifecycles;
- budgeted persistent resource namespaces for independent Nim visualization or
  compute libraries, with frame-scoped submission capabilities and no raw
  swapchain ownership escape;
- compatible external 3D texture, render-target, or GPU-pass composition with
  explicit synchronization, color-space, alpha, resize, input, and lifetime
  rules, without absorbing meshes, materials, lights, cameras, scene graphs,
  skeletal animation, physics, or 3D asset pipelines into CBSS;
- compile-time profiles that keep GPU source, native libraries, shaders, and
  assets out of the standard CPU/SDL 2D build when unused;
- deterministic mock and CPU-reference tests plus a real Linux GPU integration
  fixture combining CBSS Motion rendering and independent compute work under
  one presentation owner; and
- device-loss, cancellation, teardown order, version mismatch, GPU-memory
  budget, idle-frame, and CPU fallback verification.

The first part of this scope is implemented: `GpuHost` now provides versioned
owned/borrowed attachment, ordered frame tokens, resize and device-loss state,
generation-checked resource namespaces with bounded accounting, and mapped
Texture, Buffer, owned RenderTarget, precompiled Shader, typed Uniform and
Sampler resources, and dependency-safe Graphics/Compute Pipeline resources. The
optional `cbssGpuBgfx` adapter consumes `bgfxim` for the bgfx lifecycle while
remaining absent from standard builds. Bounded graphics and compute submission
now validates retained resources, pass bounds, work budgets, and a reserved
backend view range without exposing backend handles. Batched draws initialize
their shared view once per pass before issuing draw commands. Ordered compute
batches validate every command plus their aggregate view and work budgets
before the first dispatch, allowing multi-stage simulation graphs to fail
before partial submission on host-contract errors. Typed Vec4/Mat3/
Mat4 Uniforms, wrap/filter Samplers, sampled textures, and compute storage
images are resolved through the same namespace and generation checks before
backend submission. Checked texture-region copies and bounded asynchronous
readback now establish the portable GPU-to-`RasterSurface` transfer boundary.
Compatible typed storage buffers can now copy complete or element-aligned byte
ranges on the ordered GPU queue, and shader-written buffers can return a whole
buffer or bounded range through the same asynchronous lifetime and budget
model. This lets drawing and image-processing packages keep working fields on
the GPU, clear ranges from retained zero buffers, chain compute passes without
CPU staging, and retrieve only final output or diagnostics.
Offscreen Canvas composition is implemented through `GpuCanvasSurface`, and
`gpuVisualLayer` mounts it as a bounded underlay or overlay of an ordinary
component without taking over events or accessibility.
Opt-in sampled RGBA8 GPU Canvas targets can now feed the ordered filter chain
before asynchronous UI readback, with per-frame alpha-mode conversion.
Typed Shader Builder authoring now maps bounded Nim expression graphs to
deterministic bgfx source,
and the append-only C ABI exposes the same graph through opaque handles and
fixed-width expression IDs. Generated source is compiled only by build tools;
the resulting artifact enters the existing retained Shader/Pipeline contract
for both direct GPU submission and component-owned GPU visual layers. Fixed-
stride packed physical records now map mixed float and unsigned fields onto
portable `uint32` storage with exact bit reinterpretation and explicit offsets.
This avoids backend-specific structure padding while simulation and image-
processing packages move resident field arrays into CBSS compute graphs; the
matching primitive is append-only in the C ABI. Typed mutable locals and
literal-bounded signed or unsigned ranges now provide lexically checked nested
neighbourhood traversal, `break`, and `continue` through both Nim and the C
ABI. Initialized fixed-size local arrays now add typed numeric-scalar
candidate-set load/store operations with lexical scope and bounded resource
limits. Together, these supply the bounded nested-loop and local-array portions
of wet-pressure, capillary, and wet-supply kernels needed by drawing engines
without accepting arbitrary shader text or unbounded data-dependent loops.
An ARC/ORC fixture now composes the public primitives into a wet-supply-style
kernel with exact packed cell, edge, parameter, and output layouts, two bounded
candidate passes, flow limiting, pigment and binder transfer, and metadata
packing; the Linux GPU lane compiles that same generated source with official
bgfx `shaderc`. Typed pure compute helpers now factor repeated physical formulas
without duplicating graph nodes or exposing backend source. Generated names,
typed parameters and returns, sealed-definition calls, and bounded function
counts keep package output deterministic; resource access, recursion, forward
calls, and unbounded control flow are rejected. The
resource contract additionally supports R16F/R32F, RG16F/RG32F, and
RGBA16F/RGBA32F textures plus typed compute storage buffers with bounded,
stage-checked read/write access. Dynamic storage buffers accept element-aligned
partial host uploads for every shader access direction between frames, allowing
persistent simulation fields to be restored or patched without rebuilding their
resource namespace. Dynamic textures accept frame-budgeted full and
rectangular updates, and `GpuRasterTexture` synchronizes retained
`RasterSurface` revisions through borrowed dirty row spans. Consumers can
catch up across eight publications, with a full upload when the history
expires or the merged regions exceed the configured limit. Each publication
reuses the expired revision's region storage. The bgfx adapter copies only
the dirty pixel rows into transfer memory, even when the source span has
wide row padding. Device-loss recovery includes deterministic per-namespace
rebuild handlers, generation reporting, and rollback of partial resources
from failed owners. A backend-neutral direct Texture/RenderTarget
surface now adds bounded double/triple buffering, presentation retention,
latest-ready coalescing, paint-only invalidation, capability negotiation, and
the existing asynchronous readback fallback. Direct submissions now carry a
backend-neutral composition context containing the final-window versus
offscreen target kind, target bounds, effective rectangular clip, bounded
rounded-mask stack, and pixel scale. This lets a presentation adapter reject a path it
cannot preserve instead of drawing into the wrong target. Typed compositor
capabilities now reject unsupported target, clip, and mask combinations before
acquiring the published GPU frame. Custom Paint declarations now
retain bounded typed material parameters in cold style storage and deliver them
to providers without per-frame string parsing. A standard same-host compositor
now consumes final-window contexts and retained Texture/RenderTarget sources in
the active presentation frame, including bounded antialiased nested rounded
clips. GPU-native renderers can provide a typed compositor-owned offscreen
`RenderTarget`; namespace, generation, dimensions, and feedback hazards are
validated before submission. SDL texture-backed layers support hybrid readback
fallback and opt-in zero-copy composition on Linux EGL/OpenGL. The same shared
contexts can apply an RGB matrix, Gaussian blur, or a packaged typed fragment
shader to a whole Style UI subtree with CPU fallback. Authored shaders can
sample registered image textures and completed render targets. Float uniforms
can use the owned UI animation clock with paint-only invalidation. Style
shader filters support a declared logical-pixel outset, and SDL can reuse
eligible unfiltered textures across uniform-only frames. Broader hardware
qualification remains open.
Owned bgfx hosts now recreate the backend
from their latest validated configuration after
device loss before deterministic namespace restoration begins; borrowed hosts
continue to require recreation by their external owner.
The CPU Canvas now fills retained concave and multi-contour `Path2D` geometry
with nonzero or evenodd rules through one scanline coverage contract shared by
SDL3 and the deterministic PPM backend. Circular and elliptical arcs feed the
same retained path model. Butt, round, and square caps plus miter, round, and
bevel joins are expanded once into canonical fillable stroke outlines when a
paint or Canvas command is retained, rather than during every redraw. This
also preserves stroke geometry under non-uniform transforms. The scanline
implementation reuses bounded scratch storage, preserves transformed
rectangular and rounded clips, and is exposed through retained Canvas, Custom
Paint, test snapshots, and the versioned C ABI. Dashed strokes and offsets now
use that same retained outline path with bounded authoring-time expansion.
The backend-neutral retained dirty-tile planner and deterministic CPU reference
cache now preserve unchanged pixels, coalesce bounded tile regions, resolve
transform and clip scopes, and map `RasterSurface` source dirt directly into
destination tiles. The SDL3 layered renderer now consumes the same retained
damage plan, skips texture updates for identical static commands, redraws only
bounded damaged tiles, and caps sparse damage replay by conservatively merging
more than eight regions. Initial construction, resize, background changes, and
unbounded scope or text changes retain a full-repaint fallback. Custom Paint
alpha masks now isolate the complete owner subtree and use shared
destination-in semantics in the PPM reference and SDL3 renderer; SDL3 software
renderers use a bounded compatibility fallback when custom blending is
unavailable. Retained Nim Canvas layers now accept immutable RGB matrix filters
with one shared straight-sRGB evaluator for PPM and bounded SDL3 readback/upload.
Filters preserve alpha and coverage, apply before layer opacity, and participate
in retained cache equality. SDL3 software layer composition now preserves
premultiplied alpha through nested translucent transforms. Typed Nim Custom
Paint filter providers now connect those matrices to Style-owned visual groups,
including local overlay ordering, masks, and whole-group subtree repaints.
C ABI `0x00010027` now supports copied RGB matrices in retained Canvas and
Custom Paint command-sink layers, plus a paint-command matrix accessor.
ABI `0x00010028` connects foreign Style filter callbacks to the same complete
visual groups, with copied matrix results, typed parameters, identity fallback,
and generation-safe provider lifetime. Spatial filters and ordered composition
are implemented for explicit GPU inputs, including GPU Canvas and Motion Scene
outputs. Ordinary Style-owned UI groups support RGB matrices, bounded Gaussian
blur, and packaged shaders that sample the isolated group. Additional effects and general path and text objects in
Motion Scene remain open.
Backend-neutral named Custom Paint
materials now connect ordinary Style declarations to bounded underlay and
overlay command streams without adding nodes. `GpuCanvasSurface` can use that
same contract, records its actual component consumers, and invalidates only
those owners when a completed GPU frame is collected. See
[Custom Paint](custom-paint.md). The provider registry now also has an opaque,
versioned C ABI `0x0001001D` boundary with copied typed declarations,
callback-scoped local-coordinate command sinks, bounded Canvas primitives,
monotonic registration tokens, and exactly-once release semantics. This closes
the foreign-provider release gate without exposing Nim closures or backend
handles.

The Version 0.7 drawing baseline is intentionally usable before the complete
Version 0.10 gesture layer. Mouse input and the existing pen metadata, pressure,
tilt, rotation, eraser, proximity, pointer capture, and Canvas-local coordinate
contracts are sufficient for a desktop drawing application. Version 0.10 adds
the production touch-tablet experience: stable multi-contact gestures,
gesture arbitration, palm rejection, kinetic touch navigation, and native
touch-selection behavior. A drawing application must not require Version 0.10
unless it depends on those higher-level touch capabilities.

The complete Custom Style, shared-device, persistent-resource, interaction,
and complex visual-scene design remains in
[Render Surface Roadmap](render-surface-roadmap.md). The language-neutral Shader
Builder ABI is now established; language-neutral GPU device and submission APIs
remain gated on stable Nim ownership contracts. Raw backend handles are not the
portable public contract.

### Version 0.10 Touch And Expressive Input Scope

The existing pointer metadata, touch source identity, pen axes, pressure,
tilt, rotation, eraser state, capture, and injected-event foundations remain in
place. Version 0.10 completes application-facing touch interaction:

- stable multi-touch contact tracking with per-contact identity, local and
  window coordinates, capture, cancellation, and deterministic cleanup;
- typed pan, pinch/zoom, rotate, swipe, tap, double-tap, long-press, and
  configurable gesture recognizers built above raw pointer/touch events;
- explicit gesture arbitration so scrolling, controls, Canvas drawing, and
  application gestures do not all consume the same contact accidentally;
- touch-oriented kinetic scrolling, drag thresholds, overscroll policy, and
  high-rate coalescing without layout or full-tree work per sample;
- pen and touch coexistence, optional palm-rejection policy, pressure-driven
  Canvas input, and capability reporting for hardware-dependent axes;
- touch focus, virtual-keyboard, text-selection handle, context-menu, and
  accessibility behavior through platform adapters where the OS exposes the
  required capability; and
- deterministic injected multi-contact tests plus native device scenarios for
  supported contributor hardware.

Raw events remain available to games, drawing tools, and specialized controls.
The gesture layer is an opt-in interpretation above them, not a replacement for
SDL3 input or an assumption that every touch must become a browser-style
gesture.

The SDL3 form host receives native finger events and cancels tracked contacts
on blur. The first touch uses the existing pointer-compatible control path.
Additional fingers retain their initial targets and deliver raw samples
without changing focus or triggering clicks. A contact identifies both the
SDL touch source and the finger within it.

Run `nimble touchCanvas` to try pan, pinch and rotation. Use the keyboard
arrows to move, Z/X to zoom and Q/E to rotate. Tab moves focus to Reset view.
Press Enter to reset and Shift+Tab to return to Canvas.
`Canvas2D.onTouchGesture` reports window-space centers,
displacement, scale, angle and begin, update, end or cancellation. The
recognizer is scoped to each mounted surface. Raw samples remain available to
the Canvas input callback.

A first tap is reported on release. A second nearby tap from the same device
within 300 ms reports a double tap. A stationary contact held for 500 ms
reports a single long press. Starting a pan, adding another finger, or
canceling a contact disarms the hold. The SDL3 form host wakes at the
deadline without requesting animation frames while the finger is still.

In scrollable content, a primary touch can click a control until it moves
past the drag threshold. A drag cancels the pending press when a scroll
container takes over. It locks to the dominant axis and keeps the container
until release or cancellation. A nested container at its boundary can hand
the initial drag to an ancestor according to its overscroll setting.
An explicit pointer capture made before the drag, such as a Canvas accepting
gesture input, takes priority. The touched node and its ancestors can limit
touch scrolling with `touch-action`.

A fast release continues scrolling on the same axis and container. SDL3
forms schedule updates only while the scroll is moving. The release velocity
comes from recent touch samples. Motion decelerates independently of frame
intervals and stops at the boundary, on new touch or pointer input, or on
blur. A pause before release leaves the container in place. Custom event
loops can opt in through `initInteractionState(touchInertia = true)` and pump
`advanceTouchInertia` using the same nanosecond clock as their input events.

### Official Platform Primitive Candidates

CBSS may provide more than the smallest paint and event mechanisms when a
broadly reusable capability is difficult to implement correctly and must
coordinate layout, rendering, input, focus, accessibility, or platform
adapters. Brush and Stroke, a style-neutral Color Picker, and complete Drag and
Drop are recorded as official implementation candidates.

These candidates use a layered model: a small core mechanism, an official
optional module that compiles out when unused, and replaceable reference
controls where a usable default matters. Application workflows, business
policy, branded component libraries, and content-specific tools remain outside
CBSS. See [Official Platform Primitive Candidates](platform-primitives.md) for
the inclusion test, current foundation, responsibility boundaries, and release
gates.

## Later Milestones

Later milestones remain intentionally unversioned until Version 0.2 APIs and
runtime behavior are stable. Tooling plans for galleries, plugins, MCP
integration, and design-source adapters are tracked separately in
[tooling-roadmap.md](tooling-roadmap.md). Native Canvas, visualization, game
UI, and external-renderer integration are tracked in
[render-surface-roadmap.md](render-surface-roadmap.md). The broader capability
mapping against the roles commonly supplied by HTML, CSS, and JavaScript is in
[web-platform-capability-roadmap.md](web-platform-capability-roadmap.md).

---
trigger: ui
read-before: building, changing or reviewing a user interface
budgetTokens: 2250
---

Read before: building, changing or reviewing a user interface

## Scope

- A user interface is everything a person sees: web pages, Windows apps (WPF, WinUI, WinForms, Avalonia), Rust
  apps, browser extensions, webviews, terminal UIs (cells, not pixels). Not: plain command output, logs.
- **Pixel-exact means measurably faithful:** every colour, spacing, font and motion comes from the repo's value
  list; position and edges are measured on the real rendered image, at most 1 screen pixel off; every state is
  built (hover, focus, disabled, empty, error). Equality with a mock-up image is no goal.
- Applies from release to every change of an interface; older interfaces get one carrier issue "align the
  interface with the UI rule" per repo, no merge block for what exists.

## Values and Style

- One DTCG token file per repo is the only source; it **refers to** the platform's values (Fluent 2 / WinUI theme
  resources, CSS system colours, Material 3), copies no numbers, own values only with a reason; CSS, XAML and Rust
  are generated from it. A fixed number in code needs a listed exception with a reason.
- The playbook sets no base values beyond this file: each repo chooses its own, a web style as well.
- **Platform look is the default**, own brand only with a reason and own tokens: Windows 11 / Fluent 2, Apple HIG,
  Material 3 (Android, Wear), Adwaita or Breeze (Linux), CarPlay / Android Auto templates only (car), terminal
  colours with `NO_COLOR` fallback, the host's colours (extension). Platform behaviour always holds (snap
  windows, back gesture, edge to edge). Glass or blur only with measured legible text. "Modern" and "clean" are
  measured (hierarchy, density, contrast, few sizes and colours), never a word.
- **Guidelines are linked, not copied:** per platform a link list to the design system's chapters with retrieval
  date; own lines only for measured numbers and conflicts. On a conflict per measure the stricter value of WCAG
  2.2 AA (+ 2.4.13) and the platform's design system holds; the checker takes the maximum.
- **Icons:** one set per product, platform set first; one grid and stroke; approved sizes only; a visible label
  by default, an icon alone only for universal signs (tooltip on hover and focus); contrast 3:1; selection never
  by colour alone; licence per set in the repo.

## Layout and Motion

- **Page grid:** a fixed content width per kind (reading about 864 px or at most 80 characters per line, work 1280,
  dense tables full width or switchable); the column centred or left per repo, never mixed; header, tools, filter,
  content and footer share the same two edges (a background may run full); list and detail side by side from 840 px.
- **Widths measured:** 320, 360, 390, 412, 430, 480, 640, 1024, 1366, 1920, 2560 px, plus a sweep 320 to 1920 px in
  8 px steps checking geometry only (overflow, overlap, equal edges, control order): at night all views, while
  developing the changed view in 32 px steps.
- **Motion:** six patterns (fade, fade through, sideways, deepen/container, shared element, list insert/remove/
  reorder); direction follows navigation, the way back mirrors it; out faster than in; interruptible at any
  moment; no layout jump (move, scale, opacity only); "reduce motion" gives a short fade; durations 83/167/250 ms,
  333 ms for long distances; springs as a token value with fallback duration and curve; stagger at most 20 ms per
  element, 500 ms in all; never animated: keyboard actions, frequent small input, text being read.
- **Performance:** the vendor's limits per platform (web INP 200 ms bad 500, LCP 2.5/4 s, CLS 0.1/0.25; Windows
  first response 100/200 ms, page change 500 ms/1 s; Android frame over 16 ms slow; iOS hitch under 5 ms/s). The
  merge blocks only on fixed sizes (JS bytes per entry, element count, no task over 50 ms in the fixed flow, image
  sizes set, LCP image never lazy, WOFF2 with `font-display`); times block only at the "bad" limit (median of at
  least 5 runs); finer is a nightly report.
- **Desktop:** windows remember size, place, screen and state and never appear off-screen; a minimum size is set;
  nothing reachable by hover alone (hover styles under `(hover: hover)`); platform shortcuts and F6 area switch;
  a one-off component only with a one-line reason in the token file; one window test per desktop repo.

## Content and Behaviour

- **Accessibility:** WCAG 2.2 AA as gate plus a focus ring of at least 2 px, 3:1 (2.4.13) plus all four Windows
  contrast modes; the machine blocks the measurable, the review ticks the hand list of the 23 criteria only a
  person can check; desktop by WCAG2ICT with the EN 301 549 exceptions; text enlargement to 225 % is a measured case.
- **Texts:** a button starts with a verb, "OK" is no action, "..." only when more input follows; numbers, dates and
  plurals only through formatters; texts twice as long still fit (pseudo language +100 %); logical directions for
  right-to-left; the design system's writing style applies.
- **Forms:** visible label above the field, a placeholder never a label, optional marked "(optional)", no asterisks;
  control by count (up to 3 options buttons or radios, up to 10 a select, more a list, a table from 3 values per
  entry); `autocomplete`; field width follows the answer.
- **Messages:** an error stands at its place, never in a self-vanishing message; banner for lasting states; toast
  only for success and info, pauses on hover, with a place to read it again; a dialog only when nothing goes on
  without an answer, never from a dialog; undo instead of "Are you sure?", a question only for the irreversible;
  every popover lies fully inside the window at every width.
- **Colour beyond contrast:** a status colour always has a second sign (icon or text); charts never by colour
  alone (patterns from 4 series, a table as alternative); in the dark a higher layer is a lighter surface; a
  colour-deficiency simulation is a measured case.
- **AI output:** marked "made with AI" (plus icon); stop while generating; undo and regenerate; the reading point
  does not jump while text arrives, screen readers hear only start and end (`aria-busy`); a rating per output; one
  test case per AI interface.
- **Settings** act at once; a button only when applying takes over about 1 s or fields hold only together, then
  with undo; undo per setting. A generated settings page carries this in its renderer.
- **Privacy and deception:** ask a permission at the action, with the reason before; refusing as easy as agreeing,
  no lock, no nagging; the 18 deceptive patterns are a review list, every hit blocks.
- **First start:** no mandatory tour; help in place at first contact; a tour only for new kinds of operation, always
  skippable; a splash only where the platform demands it; after a restart the same view (filter, scroll), as a test.
- **Sound and haptics:** stop after 3 s (WCAG 1.4.2); never the only hint (1.3.3); system sounds only, mute is
  honoured. **Print** only for a print task.

## Proof

- **Measure, do not eyeball:** the checks are ordinary tests; red blocks the merge; an image comparison only helps
  the review. Lanes: light, dark, high contrast; motion on and off; the widths above; scale 100 to 200 %; all
  states; while developing only changed views and a selection (under 3 minutes), everything at night.
- **Web** by Playwright (values from `getComputedStyle` and `getBoundingClientRect`, light/dark, reduced motion,
  high contrast, ARIA snapshot, axe). **Windows and Rust apps** measure inside the app in the test build (element
  tree for position, size, colour; focus and tab order by UIA; colour without a tree by a pixel probe of the own
  image; four contrast modes; scale 100/125/150/200 %; animations included). **Other platforms:** what is
  measured stands here (place against grid and tokens, colour at the pixel, visible focus, all states, real
  amount, proof from the real image); the first repo with such an app picks the tool in a small round.
- **The building AI** renders its result, looks at the image, fixes and runs the measurement green before the PR
  opens; "How tested" carries one measurement line (views x states x matrix, rules, red = 0, head) and a contact
  sheet. Acceptance by the maintainer stays live, never by image. Only a design round changes the value list or a
  contract; an AI verdict is a hint. **Review** rates with Nielsen's 10 heuristics, severity 0 to 4.
- Open, not guessed: Material corners, Mac window corners, the Fluent icon grid, German UI text rules, whether
  "CSS px" is epx on the desktop.

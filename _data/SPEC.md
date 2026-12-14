## 1. Specification File (`SPEC.md`)

```markdown
# Specification: Magazine-Style Redesign & Simplified Navigation (`raisrahim.com`)

## 1. Overview & Objectives
Redesign `raisrahim.com` (Jekyll static site hosted on GitHub Pages) from a resume-first homepage into a **magazine-cover editorial publication** tailored to a 1–2 week publishing cadence.

### Core Goals
1. **Magazine-Cover Homepage (`/`):** Lead immediately with the latest published post (`site.posts.first`) as the cover story, followed by recent issues and a compact editor's colophon.
2. **Simplified 3-Item Top Navigation:** Consolidate global navigation to `Home`, `Archive`, and `About`.
3. **Nested About Hierarchy:** Move `Projects` and `Resume` under `/about/` (`/about/projects/` and `/about/resume/`) with contextual sub-navigation.
4. **Zero Content Loss & Zero Broken Links:** Preserve all existing blog posts, project write-ups, resume content, `@media print` styling, SEO tags, RSS feed, and custom domain (`CNAME`), while redirecting legacy URLs.

---

## 2. Site Map & URL Structure

```text
[raisrahim.com/](https://raisrahim.com/)
├── /                    # Home (Magazine Cover: Latest Issue + Recent Issues + Colophon)
├── /archive/            # Archive (Chronological catalog of all posts + RSS link)
└── /about/              # About Overview (Bio, leadership & engineering philosophy, stack)
    ├── /about/projects/ # Projects (Open-source & enterprise systems)
    └── /about/resume/   # Resume (Full web resume + clean @media print layout)

```

### Legacy URL Redirects

Create lightweight static redirect pages (using a minimal `_layouts/redirect.html` with `<meta http-equiv="refresh">` and `<link rel="canonical">`) so previously shared links never 404:

* `/writing/` and `/writings/` → `/archive/`
* `/projects/` and `/projects.html` → `/about/projects/`
* `/resume/` and `/resume.html` → `/about/resume/`

---

## 3. Design System & Visual Constraints

* **Aesthetic:** Minimalist, typography-first editorial layout inspired by independent technical publications.
* **Color Palette (preserve existing tokens):**
* Background: `#ffffff` (subtle card/surface tint: `#f8fafc`)
* Primary text: `#111827` / `#1f2937`
* Muted metadata/dates: `#64748b`
* Hairline borders: `#e5e7eb`
* Primary accent: `#1f5c34` (forest green, hover `#14532d`)


* **Performance:** Zero client-side JavaScript dependencies. Fast static HTML/CSS only.
* **Typography & Measure:** Readable editorial measure (`max-width: 760px`–`860px` container), generous vertical rhythm, and responsive mobile-first CSS.

---

## 4. Page-by-Page Requirements

### 4.1 Global Masthead (`_includes/header.html`)

* **Left:** Site brand/wordmark (`RaisRahim.com` or `Muhammad Rais Rahim`) paired with a compact 1-line subtitle: `Principal Software Engineer & Systems Architect`.
* **Right:** Exactly **3** top-level links:
* `Home` (`/`)
* `Archive` (`/archive/`)
* `About` (`/about/`)


* **Active State:** Highlight the current section. When `page.url` starts with `/about/` (including `/about/projects/` and `/about/resume/`), keep `About` highlighted in the primary masthead.

### 4.2 Homepage (`/` — `_layouts/home.html` + `index.md`)

Remove the old bio hero, *Selected Engineering Work*, and *Engineering Philosophy* blocks from the homepage (migrate them to `/about/` and `/about/projects/`). Structure the homepage into three distinct sections:

1. **Cover Story (Latest Issue — Above the Fold):**
* Source dynamically from `site.posts.first`.
* **Eyebrow Metadata:** `LATEST ISSUE · {{ latest.date | date: "%b %-d, %Y" | upcase }} · {{ read_time }} MIN READ` (compute read time via `latest.content | number_of_words | divided_by: 200 | at_least: 1`).
* **Headline:** Large editorial `<h1>` (`clamp(1.85rem, 3.5vw, 2.6rem)`) linking to `latest.url`.
* **Deck (Summary):** Render `latest.description` (fallback to `latest.excerpt | strip_html | truncatewords: 45`) in comfortable reading size (`1.1rem`–`1.2rem`, muted dark slate).
* **Primary CTA:** `Read full article →` linking to `latest.url`.
* **Optional Visual Slot:** If `latest.image` is present in front matter, render a clean 60/40 desktop split with the image on the right; if absent, render a clean single-column editorial layout with no empty placeholder box.


2. **Recent Issues (`site.posts offset:1 limit:3`):**
* Separated from the Cover Story by a crisp horizontal rule (`1px solid #e5e7eb`).
* Section label: `Recent Issues`.
* Render up to 3 prior posts in a responsive CSS grid (`repeat(auto-fit, minmax(240px, 1fr))`, single column on mobile).
* Each card displays:
* Formatted date (`%b %-d, %Y`)
* Post title (`<h3>` linking to `post.url`)
* Full 1–2 sentence `post.description` (no mid-sentence CSS ellipsis truncation)


* Bottom navigation link: `Browse all issues in Archive →` (`/archive/`).


3. **Editor's Colophon (Bottom Identity Anchor):**
* Separated by a subtle top border.
* Concise 2-sentence bio establishing credibility without dominating the page:
> **Muhammad Rais Rahim** — Principal Software Engineer & Systems Architect with {{ site.experience_years | default: "15" }}+ years building resilient distributed systems, multi-region platforms, and open-source tools ([hmg-Role](https://github.com/hyundaimotorgroup/hmg-role), [hmg-IPMap](https://github.com/hyundaimotorgroup/hmg-ipmap)).


* Compact link bar:
`About` (`/about/`) · `Projects` (`/about/projects/`) · `Resume` (`/about/resume/`) | `GitHub` (`https://github.com/raisrahim`) · `LinkedIn` (`https://www.linkedin.com/in/raisrahim`) · `Email` (`mailto:rais.gowa@gmail.com`) · `RSS` (`/feed.xml`)



### 4.3 Archive Page (`/archive/` — `archive.md`)

* **Front Matter:** `layout: default` (or `page`), `title: "Archive | Muhammad Rais Rahim"`, `permalink: /archive/`.
* **Header:** `<h1>Archive</h1>` + 1-line intro: `Notes on distributed systems, architecture trade-offs, and engineering leadership. Subscribe via RSS.` (linking `/feed.xml`).
* **Post List:** Chronological list of all `site.posts` separated by faint horizontal borders (`1px solid #e5e7eb`), showing date, linked title, and full `post.description` (no truncation).

### 4.4 Shared About Sub-Navigation (`_includes/about-nav.html`)

Render at the top of `/about/`, `/about/projects/`, and `/about/resume/`:

```html
<nav class="about-subnav" aria-label="About sections">
  <a href="{{ '/about/' | relative_url }}" {% if page.url == '/about/' %}class="active" aria-current="page"{% endif %}>Overview</a>
  <a href="{{ '/about/projects/' | relative_url }}" {% if page.url == '/about/projects/' %}class="active" aria-current="page"{% endif %}>Projects</a>
  <a href="{{ '/about/resume/' | relative_url }}" {% if page.url == '/about/resume/' %}class="active" aria-current="page"{% endif %}>Resume</a>
</nav>

```

### 4.5 About Overview (`/about/` — `about.md`)

* **Front Matter:** `layout: default` (or `page`), `title: "About | Muhammad Rais Rahim"`, `permalink: /about/`.
* Includes `_includes/about-nav.html`.
* Consolidates:
* Executive summary & current role (Principal Software Engineer & Systems Architect; leading Hyundai AutoEver Indonesia's Global Development Center across APAC, EU, and NA).
* Engineering Philosophy (migrated from the old homepage: reliability over unnecessary complexity, architecture driven by business requirements, measurable performance, strong engineering ownership, "Devil's Advocate" review culture, AI-driven SDLC).
* Cross-industry footprint (Airport Management Systems, Banking, Fintech, Insurance, Enterprise Platforms) & Core Technology Stack.
* Explicit callout links to explore [Projects](https://www.google.com/search?q=/about/projects/) and [Resume](https://www.google.com/search?q=/about/resume/).



### 4.6 Projects Sub-Page (`/about/projects/` — `projects.md`)

* **Front Matter:** `layout: default` (or `page`), `title: "Projects | Muhammad Rais Rahim"`, `permalink: /about/projects/`.
* Includes `_includes/about-nav.html`.
* Preserves all existing project case studies (`hmg-Role`, `hmg-IPMap`, and enterprise systems) from the current repository without losing technical details or repository links.

### 4.7 Resume Sub-Page (`/about/resume/` — `resume.md`)

* **Front Matter:** `layout: default` (or `page`), `title: "Resume | Muhammad Rais Rahim"`, `permalink: /about/resume/`.
* Includes `_includes/about-nav.html` (tagged with `.no-print` so it does not appear when printing).
* Preserves all existing resume content, PDF download link (`/assets/Muhammad-Rais-Rahim-Resume.pdf`), and `@media print` stylesheet rules so `Ctrl/Cmd + P` produces a clean, navigation-free printable resume.

---

## 5. Acceptance Criteria

* [ ] Homepage (`/`) dynamically features `site.posts.first` above the fold as the Cover Story, followed by `Recent Issues` (`offset:1 limit:3`) and the `Editor's Colophon`.
* [ ] Global header contains only `Home` (`/`), `Archive` (`/archive/`), and `About` (`/about/`).
* [ ] `/archive/` renders all posts chronologically with working `/feed.xml` link.
* [ ] `/about/`, `/about/projects/`, and `/about/resume/` all render with the shared `Overview · Projects · Resume` sub-navigation and active tab indicator.
* [ ] Legacy URLs (`/writing/`, `/writings/`, `/projects/`, `/projects.html`, `/resume/`, `/resume.html`) redirect cleanly to their new routes.
* [ ] Print stylesheet (`@media print`) on `/about/resume/` hides masthead, sub-nav, footer, and `.no-print` elements.
* [ ] `CNAME`, `jekyll-seo-tag`, and `jekyll-feed` remain intact, and `bundle exec jekyll build` succeeds with zero errors.

```

---
title: Ducktown — Markdown in. Website out.
description: Ducktown is a tiny Zig static site generator with JS/TS bundling and custom Markdown syntax. Markdown in, website out.
---

<section class="hero" aria-labelledby="hero-title">
  <div class="shell hero-grid">
    <div class="hero-copy">
      <p class="eyebrow"><span class="eyebrow-dot" aria-hidden="true"></span>Duckware Foundation · Zig static site generator</p>
      <h1 id="hero-title">Markdown in.<em>Website out.</em></h1>
      <p class="lede">Ducktown is a tiny static site generator written in Zig. Point it at Markdown, add TypeScript or JavaScript entries, run one command, and get plain HTML with bundled assets alongside. One binary, no framework runtime on the page, nothing left running after the build.</p>
      <div class="hero-actions">
        <a class="btn btn-primary" href="#quickstart">
          Start a site
          <svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 12h14M13 6l6 6-6 6"/></svg>
        </a>
        <a class="btn btn-secondary" href="https://github.com/sirruserror/ducktown" target="_blank" rel="noopener noreferrer">
          View source
          <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7 17 17 7M8 7h9v9"/></svg>
        </a>
      </div>
      <dl class="hero-facts" aria-label="Project facts">
        <div class="fact"><dt>Release</dt><dd>0.3.0</dd></div>
        <div class="fact"><dt>License</dt><dd>BSD-3-Clause</dd></div>
        <div class="fact"><dt>Needs</dt><dd>Zig 0.17</dd></div>
      </dl>
      <p class="hero-made">This website was built with Ducktown 0.3.0.</p>
    </div>

    <div class="hero-visual">
      <div class="plan-card" aria-label="Ducktown build diagram: source files become public HTML files">
        <div class="plan-head">
          <span class="plan-dots" aria-hidden="true"><i></i><i></i><i></i></span>
          <span class="plan-title">ducktown build</span>
          <span class="plan-version">v0.3.0</span>
        </div>
        <div class="plan-body">
          <div class="plan-col">
            <p class="plan-label">Source</p>
            <div class="plan-node"><span class="tag">md</span><span>content/<wbr>index.md</span></div>
            <div class="plan-node"><span class="tag">html</span><span>templates/<wbr>default.html</span></div>
            <div class="plan-node"><span class="tag">ts</span><span>src/<wbr>app.ts</span></div>
            <div class="plan-node"><span class="tag">css</span><span>static/<wbr>site.css</span></div>
          </div>
          <div class="plan-flow" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="26" height="26" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M4 12h16M14 6l6 6-6 6"/></svg>
            <span>build</span>
          </div>
          <div class="plan-col">
            <p class="plan-label">Public</p>
            <div class="plan-node out"><span class="tag">html</span><span>public/<wbr>index.html</span></div>
            <div class="plan-node out"><span class="tag">css</span><span>public/<wbr>site.css</span></div>
            <div class="plan-node out"><span class="tag">js</span><span>public/assets/<wbr>app.js</span></div>
            <div class="plan-node muted"><span class="tag">xml</span><span>sitemap.xml</span></div>
          </div>
        </div>
        <div class="plan-terminal">
          <p class="cmd"><span class="prompt">$</span> ducktown build</p>
          <p class="ok">[*] Built 2 page(s) -&gt; public/</p>
          <p class="dim">    bundled js/ts entries: 1</p>
        </div>
      </div>
    </div>
  </div>
</section>

<section class="ticker" aria-label="What Ducktown handles">
  <div class="shell">
    <ul class="ticker-list">
      <li>Front matter</li>
      <li>Fenced code</li>
      <li>Tables</li>
      <li>Callouts</li>
      <li>TypeScript</li>
      <li>JS bundling</li>
      <li>[[toc]]</li>
      <li>Watch mode</li>
    </ul>
  </div>
</section>

<section class="section how" id="how" aria-labelledby="how-title">
  <div class="shell how-grid">
    <div class="how-head">
      <p class="section-label">01 — The build</p>
      <h2 id="how-title">Folder in.<em>Files out.</em></h2>
      <p class="section-lede">Ducktown reads Markdown, fills a template, bundles JS/TS entries when configured, copies your static folder, and writes a public folder. No page builder, no plugin hunt, no dev server to keep alive.</p>
    </div>
    <ol class="how-steps">
      <li class="step">
        <span class="step-num" aria-hidden="true">01</span>
        <div>
          <h3>Write Markdown with a few extras</h3>
          <p>Add front matter for the title, description, and draft state. Ducktown renders tables, task lists, code blocks, and raw HTML, highlights JS/TS/JSON, and understands <code>:::note</code> callouts, <code>:::code</code> includes, variables, and <code>[[toc]]</code>.</p>
        </div>
      </li>
      <li class="step">
        <span class="step-num" aria-hidden="true">02</span>
        <div>
          <h3>Run one build command</h3>
          <p><code>ducktown build</code> renders each page, fills the template hooks, bundles <code>js.entries</code> with Bun when configured, copies <code>static/</code>, and writes <code>sitemap.xml</code> when <code>base_url</code> is set.</p>
        </div>
      </li>
      <li class="step">
        <span class="step-num" aria-hidden="true">03</span>
        <div>
          <h3>Preview while you edit</h3>
          <p><code>ducktown serve --watch</code> serves <code>public/</code> at <code>127.0.0.1:8000</code> and rebuilds when content, templates, static files, or the config change. Ctrl+C stops it.</p>
        </div>
      </li>
    </ol>
  </div>
</section>

<section class="manifesto" aria-label="What Ducktown builds">
  <div class="shell">
    <p class="manifesto-eyebrow">Out the other side</p>
    <div class="manifesto-body">
      <p class="manifesto-line">A folder of <em>plain HTML</em>.<br>Nothing left running.</p>
      <p class="manifesto-note">Copied assets. Bundled JS/TS when configured. Optional sitemap. A tree of files you can open locally, diff in Git, or drop on any host that serves static pages.</p>
    </div>
  </div>
</section>

<section class="section features" id="features" aria-labelledby="features-title">
  <div class="shell">
    <div class="section-head">
      <div>
        <p class="section-label">02 — In the box</p>
        <h2 id="features-title">Small surface.<br><em>Real site.</em></h2>
      </div>
      <p class="section-lede">Everything here ships in 0.3.0. Bun is optional and only needed for the JS/TS pipeline. No plugins, no hidden runtime, no account to create.</p>
    </div>
    <div class="feature-grid">
      <article class="feature span-7">
        <p class="feature-kicker"><b>01</b> Markdown</p>
        <h3>Markdown that arrives ready</h3>
        <p>Render Markdown with the pieces docs actually use: headings, tables, task lists, blockquotes, raw HTML, and fenced code. JavaScript, TypeScript, JSX, TSX, and JSON blocks get highlighted by Ducktown itself.</p>
        <div class="chips" aria-label="Markdown details">
          <span class="chip">tables</span>
          <span class="chip">task lists</span>
          <span class="chip">js / ts highlight</span>
          <span class="chip">raw HTML</span>
          <span class="chip">[[toc]]</span>
        </div>
      </article>
      <article class="feature span-5">
        <p class="feature-kicker"><b>02</b> Front matter</p>
        <h3>Page settings at the top</h3>
        <p>Add a tiny front matter block for the title, description, draft flag, date, or tags. Pages marked <code class="feature-inline-code">draft: true</code> stay out of the build and the sitemap.</p>
        <pre><code><span class="c">---</span>
<span class="a">title</span>: About
<span class="a">description</span>: About this site.
<span class="a">draft</span>: false
<span class="c">---</span></code></pre>
      </article>
      <article class="feature span-5">
        <p class="feature-kicker"><b>03</b> Templates</p>
        <h3>Three hooks in plain HTML</h3>
        <p>Bring your own template. Ducktown fills the brand name, navigation, and rendered content where you place these attributes.</p>
        <pre><code><span class="g">&lt;a data-ducktown-brand&gt;&lt;/a&gt;</span>
<span class="g">&lt;nav data-ducktown-nav&gt;&lt;/nav&gt;</span>
<span class="g">&lt;main data-ducktown-content&gt;&lt;/main&gt;</span></code></pre>
      </article>
      <article class="feature span-7">
        <p class="feature-kicker"><b>04</b> JS / TS</p>
        <h3>TypeScript in. JavaScript out.</h3>
        <p>List entry points under <code class="feature-inline-code">js.entries</code> and Ducktown runs Bun to bundle TS, TSX, JSX, ESM, and CJS. Relative imports, JSON imports, minification, and sourcemaps are handled for you.</p>
        <pre><code><span class="g">"js"</span>: {
  <span class="a">"entries"</span>: [<span class="c">"src/app.ts"</span>, <span class="c">"src/widget.tsx"</span>],
  <span class="a">"outdir"</span>: <span class="c">"assets"</span>,
  <span class="a">"minify"</span>: true,
  <span class="a">"sourcemap"</span>: true
}</code></pre>
        <div class="chips" aria-label="JS pipeline details">
          <span class="chip">.ts .tsx .jsx</span>
          <span class="chip">JSON imports</span>
          <span class="chip">sourcemaps</span>
          <span class="chip">Bun</span>
        </div>
      </article>
      <article class="feature span-7">
        <p class="feature-kicker"><b>05</b> Custom syntax</p>
        <h3>Callouts, includes, variables.</h3>
        <p>Add structure without plugins: <code class="feature-inline-code">:::note</code> through <code class="feature-inline-code">:::danger</code> containers, <code class="feature-inline-code">:::details</code>, <code class="feature-inline-code">:::code file="..."</code> includes with line ranges, <code class="feature-inline-code">{{site.title}}</code> variables, and <code class="feature-inline-code">[[toc]]</code>.</p>
        <pre><code><span class="g">:::note Read this</span>
Hello <span class="a">{{site.title}}</span>.
<span class="g">:::</span>

<span class="g">:::code file="src/app.ts" lines="1-20"</span>
<span class="g">:::</span></code></pre>
        <div class="chips" aria-label="Custom syntax">
          <span class="chip">:::note</span>
          <span class="chip">:::code</span>
          <span class="chip">{{variables}}</span>
          <span class="chip">==mark==</span>
        </div>
      </article>
      <article class="feature span-5">
        <p class="feature-kicker"><b>06</b> Config &amp; legacy</p>
        <h3>Older sites still build</h3>
        <p>Flip <code class="feature-inline-code">pretty_urls</code> for <code class="feature-inline-code">/about/</code> paths. Set <code class="feature-inline-code">base_url</code> for a sitemap. Original <code class="feature-inline-code">config/Sitefile</code> layouts with <code class="feature-inline-code">build/marks</code> + <code class="feature-inline-code">build/out</code> still build without a rewrite.</p>
        <div class="chips" aria-label="Config notes">
          <span class="chip">pretty_urls</span>
          <span class="chip">sitemap.xml</span>
          <span class="chip">config/Sitefile</span>
        </div>
      </article>
    </div>
  </div>
</section>

<section class="section quickstart" id="quickstart" aria-labelledby="quickstart-title">
  <div class="shell quick-grid">
    <div class="quick-copy">
      <p class="section-label">03 — Quick start</p>
      <h2 id="quickstart-title">Clone, install,<br><em>start building.</em></h2>
      <p class="section-lede">Build it from source with Zig 0.17.1. Bun is optional and only required when you add <code>js.entries</code>.</p>
      <ul class="quick-list">
        <li>
          <svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m5 12 4.5 4.5L19 7"/></svg>
          <span><code>ducktown init my-site</code> writes the config, two starter pages, a template, and a <code>.gitignore</code>.</span>
        </li>
        <li>
          <svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m5 12 4.5 4.5L19 7"/></svg>
          <span><code>ducktown new "Release notes"</code> adds another Markdown page with front matter.</span>
        </li>
        <li>
          <svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m5 12 4.5 4.5L19 7"/></svg>
          <span><code>ducktown serve --watch</code> builds, serves, and rebuilds after edits. Ctrl+C stops it.</span>
        </li>
      </ul>
      <p class="quick-note">Want the full command list? It is in the <a href="https://github.com/sirruserror/ducktown#readme" target="_blank" rel="noopener noreferrer">README</a>.</p>
    </div>
    <div class="code-stack">
      <div class="code-card">
        <div class="code-head">
          <span class="code-title"><span class="code-dot" aria-hidden="true"></span>Terminal</span>
          <button class="copy-btn" type="button" data-copy="#quickstart-code" aria-label="Copy quick start commands">
            <svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="9" y="9" width="11" height="11" rx="2"/><path d="M15 9V6.5A1.5 1.5 0 0 0 13.5 5h-8A1.5 1.5 0 0 0 4 6.5v8A1.5 1.5 0 0 0 5.5 16H9"/></svg>
            <span class="copy-label">Copy</span>
          </button>
        </div>
        <pre><code id="quickstart-code">git clone https://github.com/sirruserror/ducktown.git
cd ducktown
zig build -Doptimize=ReleaseFast
./zig-out/bin/ducktown init my-site
cd my-site
../zig-out/bin/ducktown serve --watch</code></pre>
        <p class="quick-tip">
          <svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c3 3.2 3 14.8 0 18M12 3c-3 3.2-3 14.8 0 18"/></svg>
          Default preview: 127.0.0.1:8000 · Ctrl+C stops the server
        </p>
      </div>
      <div class="code-card">
        <div class="code-head">
          <span class="code-title"><span class="code-dot" aria-hidden="true"></span>After init</span>
        </div>
        <pre><code>my-site/
  ducktown.json
  content/
    index.md
    about.md
  static/
  templates/
    default.html</code></pre>
      </div>
    </div>
  </div>
</section>

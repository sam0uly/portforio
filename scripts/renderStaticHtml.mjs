function escapeHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function inlinesToHtml(inlines) {
  if (!Array.isArray(inlines)) return '';
  return inlines
    .map((tok) => {
      if (!tok || typeof tok !== 'object') return '';
      const text = escapeHtml(tok.text ?? '');
      switch (tok.kind) {
        case 'text':
          return text;
        case 'strong':
          return `<strong>${text}</strong>`;
        case 'italic':
          return `<em>${text}</em>`;
        case 'strongItalic':
          return `<strong><em>${text}</em></strong>`;
        case 'strike':
          return `<s>${text}</s>`;
        case 'code':
          return `<code>${text}</code>`;
        case 'kbd':
          return `<kbd>${text}</kbd>`;
        case 'link': {
          const href = escapeHtml(tok.href ?? '');
          const inner = tok.isCode ? `<code>${text}</code>` : text;
          return `<a href="${href}">${inner}</a>`;
        }
        default:
          return text;
      }
    })
    .join('');
}

export function blocksToHtml(blocks) {
  if (!Array.isArray(blocks) || blocks.length === 0) return '';
  return blocks
    .map((block) => {
      if (!block || typeof block !== 'object') return '';
      switch (block.kind) {
        case 'heading': {
          const level = Math.min(6, Math.max(1, Number(block.level) || 2));
          const idAttr = block.id ? ` id="${escapeHtml(block.id)}"` : '';
          return `<h${level}${idAttr}>${inlinesToHtml(block.inlines)}</h${level}>`;
        }
        case 'paragraph':
          return `<p>${inlinesToHtml(block.inlines)}</p>`;
        case 'blockquote':
          return `<blockquote><p>${inlinesToHtml(block.inlines)}</p></blockquote>`;
        case 'callout': {
          const titleHtml =
            Array.isArray(block.titleInlines) && block.titleInlines.length > 0
              ? `<p><strong>${inlinesToHtml(block.titleInlines)}</strong></p>`
              : block.title
                ? `<p><strong>${escapeHtml(block.title)}</strong></p>`
                : '';
          const bodyHtml = blocksToHtml(block.blocks);
          return `<aside>${titleHtml}${bodyHtml}</aside>`;
        }
        case 'cardGroup': {
          const cards = Array.isArray(block.cards) ? block.cards : [];
          const cardsHtml = cards
            .map((card) => {
              const titleHtml = card?.title ? `<h3>${escapeHtml(card.title)}</h3>` : '';
              return `<section>${titleHtml}${blocksToHtml(card?.blocks)}</section>`;
            })
            .join('');
          return `<div>${cardsHtml}</div>`;
        }
        case 'details': {
          const summaryHtml = escapeHtml(block.summary ?? '');
          const bodyHtml = blocksToHtml(block.blocks);
          return `<details><summary>${summaryHtml}</summary>${bodyHtml}</details>`;
        }
        case 'code':
          return `<pre><code>${escapeHtml(block.code ?? '')}</code></pre>`;
        case 'list': {
          const tag = block.ordered ? 'ol' : 'ul';
          const items = Array.isArray(block.items) ? block.items : [];
          const itemsHtml = items
            .map((item) => {
              if (Array.isArray(item)) {
                return `<li>${inlinesToHtml(item)}</li>`;
              }
              if (item && typeof item === 'object') {
                const mainHtml = inlinesToHtml(item.inlines);
                const children = Array.isArray(item.children) ? item.children : [];
                const childrenHtml =
                  children.length > 0
                    ? `<ul>${children.map((child) => `<li>${inlinesToHtml(child)}</li>`).join('')}</ul>`
                    : '';
                return `<li>${mainHtml}${childrenHtml}</li>`;
              }
              return '';
            })
            .join('');
          return `<${tag}>${itemsHtml}</${tag}>`;
        }
        case 'table': {
          const headers = Array.isArray(block.headers) ? block.headers : [];
          const rows = Array.isArray(block.rows) ? block.rows : [];
          const theadHtml =
            headers.length > 0
              ? `<thead><tr>${headers.map((cell) => `<th>${inlinesToHtml(cell)}</th>`).join('')}</tr></thead>`
              : '';
          const tbodyHtml = `<tbody>${rows
            .map((row) => {
              const cells = Array.isArray(row) ? row : [];
              return `<tr>${cells.map((cell) => `<td>${inlinesToHtml(cell)}</td>`).join('')}</tr>`;
            })
            .join('')}</tbody>`;
          return `<table>${theadHtml}${tbodyHtml}</table>`;
        }
        case 'hr':
          return '<hr />';
        default:
          return '';
      }
    })
    .filter(Boolean)
    .join('\n');
}

function renderTwigChaptersNav(docs) {
  const list = Array.isArray(docs) ? docs : [];
  const items = list
    .map((doc) => {
      const href = doc.slug === '' ? '/twig/docs' : `/twig/docs/${escapeHtml(doc.slug)}`;
      const summary = doc.lead || doc.description;
      const summaryHtml = summary ? `: ${escapeHtml(summary)}` : '';
      return `<li><a href="${href}">${escapeHtml(doc.title)}</a>${summaryHtml}</li>`;
    })
    .join('\n');
  return `<nav aria-label="Twig documentation">\n<h2>Documentation</h2>\n<ul>\n${items}\n</ul>\n</nav>`;
}

export function renderTwigLandingHtml(docs) {
  return [
    '<article>',
    '<h1>twig</h1>',
    '<p>A live terminal diff viewer for working trees bigger than your screen. Watches while you edit, pages million-line diffs, and stages line-by-line in a single static Go binary.</p>',
    '<pre><code>go install samouly.fun/twig@latest</code></pre>',
    '<ul>',
    '<li>Live file watching and follow mode as you edit code.</li>',
    '<li>Pages million-line diffs with bounded memory and instant navigation.</li>',
    '<li>Line-by-line and hunk-level staging and discarding directly from the TUI.</li>',
    '<li>Built-in incremental syntax highlighting across 69 languages with zero external dependencies.</li>',
    '<li>Inline review notes, git pager mode, and pipe-friendly colored output.</li>',
    '</ul>',
    renderTwigChaptersNav(docs),
    '</article>',
  ].join('\n');
}

export function renderTwigDocHtml(doc, docs) {
  const parts = [
    '<article>',
    '<nav aria-label="Breadcrumb"><a href="/twig">twig</a> / <a href="/twig/docs">docs</a></nav>',
    `<h1>${escapeHtml(doc.title)}</h1>`,
  ];
  if (doc.lead) {
    parts.push(`<p>${escapeHtml(doc.lead)}</p>`);
  }
  const bodyHtml = blocksToHtml(doc.blocks);
  if (bodyHtml) {
    parts.push(bodyHtml);
  }
  parts.push(renderTwigChaptersNav(docs));
  parts.push('</article>');
  return parts.join('\n');
}

export function renderBlogIndexHtml(posts) {
  const list = Array.isArray(posts) ? posts : [];
  const items = list
    .map((post) => {
      const href = `/blog/${escapeHtml(post.slug)}`;
      const datePart = post.dateIso ? ` (${escapeHtml(post.dateIso)})` : '';
      const summaryPart = post.summary ? `: ${escapeHtml(post.summary)}` : '';
      return `<li><a href="${href}">${escapeHtml(post.title)}</a>${datePart}${summaryPart}</li>`;
    })
    .join('\n');
  return `<section>\n<h1>Writing</h1>\n<ul>\n${items}\n</ul>\n</section>`;
}

export function renderBlogPostHtml(post) {
  const parts = ['<article>', `<h1>${escapeHtml(post.title)}</h1>`];
  if (post.summary) {
    parts.push(`<p>${escapeHtml(post.summary)}</p>`);
  }
  const bodyHtml = blocksToHtml(post.blocks);
  if (bodyHtml) {
    parts.push(bodyHtml);
  }
  parts.push('</article>');
  return parts.join('\n');
}

export function serializeInitialData(data) {
  return JSON.stringify(data).replace(/</g, '\\u003c');
}

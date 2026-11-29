import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { highlightCode, parseFrontmatter } from './buildBlogPosts.mjs';

function slugify(text) {
  return text
    .toLowerCase()
    .replace(/[`*_~]/g, '')
    .replace(/[^a-z0-9\s-]/g, '')
    .trim()
    .replace(/\s+/g, '-')
    .replace(/-+/g, '-');
}

function unescapeMd(str) {
  return str.replace(/\\([\\`*_{}[\]()#+\-.!~|])/g, '$1');
}

function rewriteLink(rawHref, linkMap) {
  if (!rawHref) return rawHref;
  if (/^https?:\/\//i.test(rawHref) || /^mailto:/i.test(rawHref)) {
    return rawHref;
  }
  if (/^landing:\/\//i.test(rawHref)) {
    return '/twig';
  }
  const hashIdx = rawHref.indexOf('#');
  const base = hashIdx === -1 ? rawHref : rawHref.slice(0, hashIdx);
  const hash = hashIdx === -1 ? '' : rawHref.slice(hashIdx);
  if (linkMap && linkMap.has(base)) {
    return `${linkMap.get(base)}${hash}`;
  }
  const normalized = base.replace(/^\.\//, '');
  if (linkMap && linkMap.has(normalized)) {
    return `${linkMap.get(normalized)}${hash}`;
  }
  return rawHref;
}

function pushStrongWithEmbeds(tokens, inner) {
  let i = 0;
  const pushStrong = (s) => {
    if (!s) return;
    const prev = tokens[tokens.length - 1];
    if (prev && prev.kind === 'strong') prev.text += s;
    else tokens.push({ kind: 'strong', text: s });
  };

  while (i < inner.length) {
    if (inner.startsWith('<kbd>', i)) {
      const end = inner.indexOf('</kbd>', i + 5);
      if (end !== -1) {
        tokens.push({ kind: 'kbd', text: inner.slice(i + 5, end) });
        i = end + 6;
        continue;
      }
    }
    if (inner[i] === '`') {
      const end = inner.indexOf('`', i + 1);
      if (end !== -1) {
        tokens.push({ kind: 'code', text: inner.slice(i + 1, end) });
        i = end + 1;
        continue;
      }
    }
    if (inner[i] === '\\' && i + 1 < inner.length && /[\\`*_{}[\]()#+\-.!~|]/.test(inner[i + 1])) {
      pushStrong(inner[i + 1]);
      i += 2;
      continue;
    }
    pushStrong(inner[i]);
    i += 1;
  }
}

export function parseDocInlines(input, linkMap) {
  const text = String(input || '');
  const tokens = [];
  let i = 0;

  const pushText = (s) => {
    if (!s) return;
    const prev = tokens[tokens.length - 1];
    if (prev && prev.kind === 'text') prev.text += s;
    else tokens.push({ kind: 'text', text: s });
  };

  while (i < text.length) {
    if (text.startsWith('<kbd>', i)) {
      const end = text.indexOf('</kbd>', i + 5);
      if (end !== -1) {
        tokens.push({ kind: 'kbd', text: text.slice(i + 5, end) });
        i = end + 6;
        continue;
      }
    }

    if (text[i] === '`') {
      const end = text.indexOf('`', i + 1);
      if (end !== -1) {
        tokens.push({ kind: 'code', text: text.slice(i + 1, end) });
        i = end + 1;
        continue;
      }
    }

    if (text[i] === '[') {
      const closeBracket = text.indexOf(']', i + 1);
      if (closeBracket !== -1 && text[closeBracket + 1] === '(') {
        const closeParen = text.indexOf(')', closeBracket + 2);
        if (closeParen !== -1) {
          const rawLabel = text.slice(i + 1, closeBracket);
          const rawHref = text.slice(closeBracket + 2, closeParen).trim();
          const href = rewriteLink(rawHref, linkMap);
          const codeLabelMatch = rawLabel.match(/^`([^`]+)`$/);
          if (codeLabelMatch) {
            tokens.push({ kind: 'link', text: codeLabelMatch[1], href, isCode: true });
          } else {
            tokens.push({ kind: 'link', text: unescapeMd(rawLabel), href, isCode: false });
          }
          i = closeParen + 1;
          continue;
        }
      }
    }

    if (text.startsWith('**_', i)) {
      const end = text.indexOf('_**', i + 3);
      if (end !== -1) {
        tokens.push({ kind: 'strongItalic', text: unescapeMd(text.slice(i + 3, end)) });
        i = end + 3;
        continue;
      }
    }
    if (text.startsWith('***', i)) {
      const end = text.indexOf('***', i + 3);
      if (end !== -1) {
        tokens.push({ kind: 'strongItalic', text: unescapeMd(text.slice(i + 3, end)) });
        i = end + 3;
        continue;
      }
    }

    if (text.startsWith('**', i)) {
      const end = text.indexOf('**', i + 2);
      if (end !== -1) {
        const inner = text.slice(i + 2, end);
        if (/^https?:\/\/\S+$/.test(inner)) {
          tokens.push({ kind: 'link', text: inner, href: inner, isCode: false });
        } else if (inner.includes('`') || inner.includes('<kbd>')) {
          pushStrongWithEmbeds(tokens, inner);
        } else {
          tokens.push({ kind: 'strong', text: unescapeMd(inner) });
        }
        i = end + 2;
        continue;
      }
    }

    if (text.startsWith('~~', i)) {
      const end = text.indexOf('~~', i + 2);
      if (end !== -1) {
        tokens.push({ kind: 'strike', text: unescapeMd(text.slice(i + 2, end)) });
        i = end + 2;
        continue;
      }
    }

    if (text[i] === '_' && (i === 0 || !/[a-zA-Z0-9]/.test(text[i - 1]))) {
      const end = text.indexOf('_', i + 1);
      if (end !== -1 && (end + 1 === text.length || !/[a-zA-Z0-9]/.test(text[end + 1]))) {
        tokens.push({ kind: 'italic', text: unescapeMd(text.slice(i + 1, end)) });
        i = end + 1;
        continue;
      }
    }
    if (text[i] === '*' && text[i + 1] !== ' ') {
      const end = text.indexOf('*', i + 1);
      if (end !== -1 && end > i + 1) {
        tokens.push({ kind: 'italic', text: unescapeMd(text.slice(i + 1, end)) });
        i = end + 1;
        continue;
      }
    }

    if (text[i] === '\\' && i + 1 < text.length && /[\\`*_{}[\]()#+\-.!~|]/.test(text[i + 1])) {
      pushText(text[i + 1]);
      i += 2;
      continue;
    }

    pushText(text[i]);
    i += 1;
  }

  return tokens;
}

function splitTableCells(line) {
  let s = line.trim();
  if (s.startsWith('|')) s = s.slice(1);
  if (s.endsWith('|') && !s.endsWith('\\|')) s = s.slice(0, -1);

  const cells = [];
  let cur = '';
  for (let i = 0; i < s.length; i += 1) {
    if (s[i] === '\\' && s[i + 1] === '|') {
      cur += '|';
      i += 1;
    } else if (s[i] === '|') {
      cells.push(cur.trim());
      cur = '';
    } else {
      cur += s[i];
    }
  }
  cells.push(cur.trim());
  return cells;
}

function parseTableRow(line, linkMap) {
  return splitTableCells(line).map((cell) => parseDocInlines(cell, linkMap));
}

function isTableSeparator(line) {
  return /^\|?(\s*:?-+:?\s*\|)+\s*:?-+:?\s*\|?$/.test(line.trim());
}

function parseTableAlignments(line) {
  return splitTableCells(line).map((cell) => {
    const c = cell.trim();
    if (/^:-+:$/.test(c)) return 'center';
    if (/^-+:$/.test(c)) return 'right';
    return 'left';
  });
}

export async function parseDocBlocks(lines, toc, usedIds, linkMap) {
  const blocks = [];
  let i = 0;

  while (i < lines.length) {
    const rawLine = lines[i];
    const trimmed = rawLine.trim();

    if (!trimmed) {
      i += 1;
      continue;
    }

    if (/^-{3,}$/.test(trimmed)) {
      blocks.push({ kind: 'hr' });
      i += 1;
      continue;
    }

    const fenceMatch = trimmed.match(/^```([a-zA-Z0-9_-]*)(?:\s+(?:title="([^"]*)"|\[([^\]]+)\]))?/);
    if (fenceMatch) {
      const lang = fenceMatch[1] || '';
      const filename = fenceMatch[2] || fenceMatch[3] || '';
      const codeLines = [];
      i += 1;
      while (i < lines.length && !lines[i].trim().startsWith('```')) {
        codeLines.push(lines[i]);
        i += 1;
      }
      if (i < lines.length) i += 1;
      const code = codeLines.join('\n');
      const highlighted = await highlightCode(code, lang);
      blocks.push({ kind: 'code', lang, filename, code, lines: highlighted });
      continue;
    }

    if (/^<details\b[^>]*>$/i.test(trimmed)) {
      i += 1;
      let summary = '';
      const innerLines = [];
      while (i < lines.length && !/^<\/details>$/i.test(lines[i].trim())) {
        const curTrimmed = lines[i].trim();
        const summaryMatch = curTrimmed.match(/^<summary>(.*)<\/summary>$/i);
        if (summaryMatch && !summary) {
          summary = summaryMatch[1].trim();
        } else {
          innerLines.push(lines[i]);
        }
        i += 1;
      }
      if (i < lines.length) i += 1;
      const innerBlocks = await parseDocBlocks(innerLines, null, usedIds, linkMap);
      blocks.push({ kind: 'details', summary, blocks: innerBlocks });
      continue;
    }

    const headingMatch = trimmed.match(/^(#{2,6})\s+(.+)$/);
    if (headingMatch) {
      const level = headingMatch[1].length;
      const rawHeading = headingMatch[2].trim();
      const plainText = unescapeMd(
        rawHeading
          .replace(/<\/?kbd>/gi, '')
          .replace(/~~([^~]+)~~/g, '$1')
          .replace(/[*_`]/g, '')
          .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
      );
      const baseId = slugify(plainText) || `section-${blocks.length}`;
      const count = usedIds.get(baseId) || 0;
      usedIds.set(baseId, count + 1);
      const id = count === 0 ? baseId : `${baseId}-${count + 1}`;
      if (toc && (level === 2 || level === 3)) {
        toc.push({ id, text: plainText, level });
      }
      blocks.push({ kind: 'heading', level, id, inlines: parseDocInlines(rawHeading, linkMap) });
      i += 1;
      continue;
    }

    const calloutMatch = trimmed.match(/^>\s*\[!(fyi|warn)\]\s*(.*)$/i);
    if (calloutMatch) {
      const variant = calloutMatch[1].toLowerCase();
      const titleText = calloutMatch[2].trim();
      const titleInlines = parseDocInlines(titleText, linkMap);
      const innerLines = [];
      i += 1;
      while (i < lines.length && lines[i].trim().startsWith('>')) {
        innerLines.push(lines[i].replace(/^\s*>\s?/, ''));
        i += 1;
      }
      const innerBlocks = await parseDocBlocks(innerLines, null, usedIds, linkMap);
      blocks.push({ kind: 'callout', variant, titleInlines, blocks: innerBlocks });
      continue;
    }

    if (trimmed.startsWith('>')) {
      const quoteLines = [];
      while (i < lines.length && lines[i].trim().startsWith('>')) {
        quoteLines.push(lines[i].trim().replace(/^>\s?/, ''));
        i += 1;
      }
      blocks.push({ kind: 'blockquote', inlines: parseDocInlines(quoteLines.join(' '), linkMap) });
      continue;
    }

    if (trimmed.includes('|') && i + 1 < lines.length && isTableSeparator(lines[i + 1])) {
      const headers = parseTableRow(trimmed, linkMap);
      const alignments = parseTableAlignments(lines[i + 1]);
      i += 2;
      const rows = [];
      while (i < lines.length && lines[i].trim().includes('|') && lines[i].trim() !== '') {
        rows.push(parseTableRow(lines[i], linkMap));
        i += 1;
      }
      blocks.push({ kind: 'table', alignments, headers, rows });
      continue;
    }

    if (/^[-*]\s+/.test(rawLine)) {
      const items = [];
      while (i < lines.length) {
        const cur = lines[i];
        if (/^\s{2,}[-*]\s+/.test(cur) && items.length > 0) {
          items[items.length - 1].children.push(
            parseDocInlines(cur.replace(/^\s+[-*]\s+/, ''), linkMap)
          );
          i += 1;
        } else if (/^[-*]\s+/.test(cur)) {
          items.push({
            inlines: parseDocInlines(cur.replace(/^[-*]\s+/, ''), linkMap),
            children: [],
          });
          i += 1;
        } else {
          break;
        }
      }
      blocks.push({ kind: 'list', ordered: false, items });
      continue;
    }

    if (/^\d+\.\s+/.test(rawLine)) {
      const items = [];
      while (i < lines.length) {
        const cur = lines[i];
        if (/^\s{2,}[-*]\s+/.test(cur) && items.length > 0) {
          items[items.length - 1].children.push(
            parseDocInlines(cur.replace(/^\s+[-*]\s+/, ''), linkMap)
          );
          i += 1;
        } else if (/^\d+\.\s+/.test(cur)) {
          items.push({
            inlines: parseDocInlines(cur.replace(/^\d+\.\s+/, ''), linkMap),
            children: [],
          });
          i += 1;
        } else {
          break;
        }
      }
      blocks.push({ kind: 'list', ordered: true, items });
      continue;
    }

    const paraLines = [];
    while (i < lines.length) {
      const curRaw = lines[i];
      const t = curRaw.trim();
      if (
        !t ||
        /^-{3,}$/.test(t) ||
        t.startsWith('```') ||
        /^<details\b/i.test(t) ||
        /^#{2,6}\s+/.test(t) ||
        t.startsWith('>') ||
        /^[-*]\s+/.test(curRaw) ||
        /^\d+\.\s+/.test(curRaw) ||
        (t.includes('|') && i + 1 < lines.length && isTableSeparator(lines[i + 1]))
      ) {
        break;
      }
      paraLines.push(t);
      i += 1;
    }
    blocks.push({ kind: 'paragraph', inlines: parseDocInlines(paraLines.join(' '), linkMap) });
  }

  return blocks;
}

export async function buildTwigDocs(docsDir) {
  const files = readdirSync(docsDir)
    .filter((f) => f.endsWith('.md'))
    .sort();

  const parsedFiles = files.map((file) => {
    const raw = readFileSync(join(docsDir, file), 'utf8');
    const { meta, body } = parseFrontmatter(raw);
    const slug = meta.slug !== undefined ? String(meta.slug) : file.replace(/\.md$/, '');
    const order = Number(meta.order) || 0;
    return { file, meta, body, slug, order };
  });

  parsedFiles.sort((a, b) => a.order - b.order || a.file.localeCompare(b.file));

  const linkMap = new Map();
  for (const entry of parsedFiles) {
    const route = entry.slug === '' ? '/twig/docs' : `/twig/docs/${entry.slug}`;
    linkMap.set(`./${entry.file}`, route);
    linkMap.set(entry.file, route);
  }

  const docs = [];
  for (const entry of parsedFiles) {
    const { file, meta, body, slug, order } = entry;
    const dataKey = slug === '' ? 'index' : slug;
    const toc = [];
    const usedIds = new Map();
    const blocks = await parseDocBlocks(body.split(/\r?\n/), toc, usedIds, linkMap);

    docs.push({
      slug,
      dataKey,
      title: meta.title || slug || file.replace(/\.md$/, ''),
      section: meta.section || '',
      order,
      sha: meta.sha || '',
      accent: meta.accent || '',
      lead: meta.lead || '',
      description: meta.description || '',
      art: meta.art || '',
      toc,
      blocks,
    });
  }

  return docs;
}

import type { BlogPostPayload, TwigDocPayload } from '../src/types/elm';

export function blocksToHtml(blocks: readonly unknown[]): string;
export function renderTwigLandingHtml(docs: readonly TwigDocPayload[]): string;
export function renderTwigDocHtml(doc: TwigDocPayload, docs: readonly TwigDocPayload[]): string;
export function renderBlogIndexHtml(posts: readonly BlogPostPayload[]): string;
export function renderBlogPostHtml(post: BlogPostPayload): string;
export function serializeInitialData(data: unknown): string;

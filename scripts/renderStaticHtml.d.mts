import type { BlogPostPayload } from '../src/types/elm';

export function blocksToHtml(blocks: readonly unknown[]): string;
export function renderBlogIndexHtml(posts: readonly BlogPostPayload[]): string;
export function renderBlogPostHtml(post: BlogPostPayload): string;
export function serializeInitialData(data: unknown): string;

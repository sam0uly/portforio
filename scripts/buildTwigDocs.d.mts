import type { TwigDocPayload } from '../src/types/elm';

export function buildTwigDocs(docsDir: string): Promise<readonly TwigDocPayload[]>;

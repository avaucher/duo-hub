import type { Env, PartnerId } from './types.ts';

export function constantTimeEqual(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const aBytes = enc.encode(a);
  const bBytes = enc.encode(b);
  const maxLen = Math.max(aBytes.length, bBytes.length);
  let diff = aBytes.length ^ bBytes.length;
  for (let i = 0; i < maxLen; i++) {
    const ba = i < aBytes.length ? aBytes[i] : 0;
    const bb = i < bBytes.length ? bBytes[i] : 0;
    diff |= ba ^ bb;
  }
  return diff === 0;
}

export function extractBearerToken(request: Request): string | null {
  const auth = request.headers.get('Authorization');
  if (auth && auth.toLowerCase().startsWith('bearer ')) {
    const token = auth.slice(7).trim();
    return token.length > 0 ? token : null;
  }
  const url = new URL(request.url);
  const queryToken = url.searchParams.get('token');
  if (queryToken && queryToken.trim().length > 0) {
    return queryToken.trim();
  }
  return null;
}

export function authenticatePartner(request: Request, env: Env): PartnerId | null {
  const token = extractBearerToken(request);
  if (!token) return null;
  if (env.PARTNER_A_TOKEN && constantTimeEqual(token, env.PARTNER_A_TOKEN)) {
    return 'p1';
  }
  if (env.PARTNER_B_TOKEN && constantTimeEqual(token, env.PARTNER_B_TOKEN)) {
    return 'p2';
  }
  return null;
}

export function authenticateAdmin(request: Request, env: Env): boolean {
  if (!env.ADMIN_TOKEN) return false;
  const token = extractBearerToken(request);
  if (!token) return false;
  return constantTimeEqual(token, env.ADMIN_TOKEN);
}

export function otherPartner(me: PartnerId): PartnerId {
  return me === 'p1' ? 'p2' : 'p1';
}

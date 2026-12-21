import type { Env } from './types.ts';

interface GitHubReleaseAsset {
  id: number;
  name: string;
  url: string;
  browser_download_url: string;
}

interface GitHubRelease {
  tag_name: string;
  assets?: GitHubReleaseAsset[];
}

/**
 * Streams the latest Android APK from a private GitHub Release so partner phones
 * can do a 1-tap update without needing GitHub credentials.
 */
export async function handleApkDownload(
  env: Pick<Env, 'GITHUB_REPO' | 'GITHUB_TOKEN'>,
  fetchImpl: typeof fetch = (input, init) => globalThis.fetch(input, init),
): Promise<Response> {
  if (!env.GITHUB_REPO || !env.GITHUB_TOKEN) {
    return new Response(
      JSON.stringify({ error: 'APK download proxy is not configured (missing GITHUB_REPO or GITHUB_TOKEN).' }),
      { status: 503, headers: { 'Content-Type': 'application/json' } },
    );
  }

  const releaseUrl = `https://api.github.com/repos/${env.GITHUB_REPO}/releases/latest`;
  const ghHeaders: Record<string, string> = {
    Authorization: `Bearer ${env.GITHUB_TOKEN}`,
    'User-Agent': 'duo-hub-worker',
    Accept: 'application/vnd.github+json',
  };

  const releaseResp = await fetchImpl(releaseUrl, { headers: ghHeaders });
  if (!releaseResp.ok) {
    const errText = await releaseResp.text();
    return new Response(
      JSON.stringify({ error: `Failed to fetch latest release (${releaseResp.status}): ${errText}` }),
      { status: 502, headers: { 'Content-Type': 'application/json' } },
    );
  }

  const release = (await releaseResp.json()) as GitHubRelease;
  const apkAsset = (release.assets ?? []).find((a) => a.name.toLowerCase().endsWith('.apk'));
  if (!apkAsset) {
    return new Response(
      JSON.stringify({ error: `No .apk asset found in release ${release.tag_name}.` }),
      { status: 404, headers: { 'Content-Type': 'application/json' } },
    );
  }

  const assetResp = await fetchImpl(apkAsset.url, {
    headers: {
      Authorization: `Bearer ${env.GITHUB_TOKEN}`,
      'User-Agent': 'duo-hub-worker',
      Accept: 'application/octet-stream',
    },
    redirect: 'follow',
  });

  if (!assetResp.ok) {
    return new Response(
      JSON.stringify({ error: `Failed to stream APK asset (${assetResp.status}).` }),
      { status: 502, headers: { 'Content-Type': 'application/json' } },
    );
  }

  const headers = new Headers();
  headers.set('Content-Type', 'application/vnd.android.package-archive');
  headers.set('Content-Disposition', `attachment; filename="${apkAsset.name}"`);
  const contentLength = assetResp.headers.get('Content-Length');
  if (contentLength) headers.set('Content-Length', contentLength);
  headers.set('Cache-Control', 'no-store');

  return new Response(assetResp.body, { status: 200, headers });
}

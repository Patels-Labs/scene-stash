const APP = 'https://apps.apple.com/app/id6829350264'
const REPO = 'https://github.com/Patels-Labs/scene-stash'

// The App Store's own listing. Empty until Apple approves and releases the app, so the site switches over by itself.
export async function latest() {
  for (const country of ['us', 'gb']) {
    const res = await fetch(`https://itunes.apple.com/lookup?id=6829350264&country=${country}`, { cf: { cacheTtl: 300, cacheEverything: true } })
    if (!res.ok) return null
    const app = (await res.json()).results?.[0]
    if (app) return { version: app.version, minimumSystemVersion: app.minimumOsVersion, date: app.currentVersionReleaseDate, url: APP, notes: APP }
  }
  return { soon: true, url: REPO }
}

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url)
    if (pathname === '/download') {
      const l = await latest().catch(() => null)
      return Response.redirect(l?.url ?? APP, 302)
    }
    if (pathname === '/latest.json') {
      const l = await latest().catch(() => null)
      return Response.json(l ?? { error: 'Release info is unavailable right now' }, { status: l ? 200 : 502, headers: { 'cache-control': 'public, max-age=300' } })
    }
    return env.ASSETS.fetch(request)
  },
}

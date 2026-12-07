import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

try {
  const [, , baseUrl, markerFile] = process.argv
  const url = new URL(baseUrl)
  assert.equal(url.href, url.origin + '/')
  assert(url.protocol === 'https:' || (url.protocol === 'http:' && ['127.0.0.1', 'localhost', '[::1]'].includes(url.hostname)))
  const expected = JSON.parse(await readFile(markerFile, 'utf8'))
  const checks = [
    ['/', 200, 'text/html'],
    ['/manifest.webmanifest', 200, 'application/manifest+json'],
    ['/sw.js', 200, 'javascript'],
    ['/api/auth/me', 401, 'application/json'],
    ['/release.json', 200, 'application/json']
  ]
  const results = await Promise.all(checks.map(async ([path, status, contentType]) => {
    const response = await fetch(new URL(path, url), { redirect: 'error', signal: AbortSignal.timeout(4000) })
    assert.equal(response.status, status, path)
    assert(response.headers.get('content-type')?.includes(contentType), path)
    if (path === '/') assert((await response.text()).includes('id="root"'))
    else if (path === '/release.json') assert.deepEqual(await response.json(), expected)
    else await response.body?.cancel()
    return { path, status }
  }))
  console.log(JSON.stringify(results))
} catch (error) {
  console.log('HTTP verification pending:', error.cause?.code || error.code || error.name)
  process.exitCode = 1
}

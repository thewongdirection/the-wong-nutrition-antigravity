import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

function rawHttpStatus(rawPath) {
  return new Promise((resolve, reject) => {
    const req = http.request(
      { hostname: '127.0.0.1', port: PORT, path: rawPath, method: 'GET' },
      (res) => {
        res.resume();
        res.on('end', () => resolve(res.statusCode));
      }
    );
    req.on('error', reject);
    req.end();
  });
}

const PORT = 18943;
const BASE = `http://127.0.0.1:${PORT}`;
const WEB_DIR = path.join(process.cwd(), 'build', 'web');

async function startServer() {
  fs.mkdirSync(WEB_DIR, { recursive: true });
  const indexPath = path.join(WEB_DIR, 'index.html');
  const createdTempIndex = !fs.existsSync(indexPath);
  if (createdTempIndex) {
    fs.writeFileSync(indexPath, '<!doctype html><html><body>The Wong Nutrition</body></html>');
  }

  const proc = spawn('node', ['server.js'], {
    env: { ...process.env, PORT: String(PORT) },
    stdio: ['ignore', 'pipe', 'pipe'],
  });

  await new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('Server start timeout')), 5000);
    proc.stdout.on('data', (chunk) => {
      if (chunk.toString().includes('listening')) {
        clearTimeout(timer);
        resolve();
      }
    });
    proc.on('exit', (code) => {
      clearTimeout(timer);
      reject(new Error(`Server exited early with code ${code}`));
    });
  });

  return {
    stop: () => {
      proc.kill('SIGTERM');
      if (createdTempIndex && fs.existsSync(indexPath)) {
        fs.unlinkSync(indexPath);
      }
    },
  };
}

test('server.js health, MCP AI connection & cybersecurity controls', async (t) => {
  const srv = await startServer();
  t.after(() => srv.stop());

  await t.test('/healthz returns 200 OK JSON with security headers', async () => {
    const res = await fetch(`${BASE}/healthz`);
    assert.equal(res.status, 200);
    assert.equal(res.headers.get('x-content-type-options'), 'nosniff');
    assert.equal(res.headers.get('x-frame-options'), 'SAMEORIGIN');
    assert.ok(res.headers.get('strict-transport-security')?.includes('max-age='));
    const body = await res.json();
    assert.equal(body.ok, true);
    assert.equal(body.app, 'The Wong Nutrition');
  });

  await t.test('/api/ai/manifest.json advertises MCP tools for Claude', async () => {
    const res = await fetch(`${BASE}/api/ai/manifest.json`);
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.mcpEndpoint, '/api/ai/mcp');
    const toolNames = body.tools.map((tool) => tool.name);
    assert.ok(toolNames.includes('get_nutrition_summary'));
    assert.ok(toolNames.includes('list_meal_entries'));
    assert.ok(toolNames.includes('get_body_composition'));
    assert.ok(toolNames.includes('get_macro_targets'));
  });

  await t.test('AI / MCP endpoints fail closed (401) across all routes & forged JWTs', async () => {
    const mcpNoAuth = await fetch(`${BASE}/api/ai/mcp`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/list' }),
    });
    assert.equal(mcpNoAuth.status, 401);

    // Unsigned/forged JWT must NEVER be accepted on any AI route
    const forgedJwt = 'eyJhbGciOiJub25lIn0.eyJ1aWQiOiJhdHRhY2tlciJ9.';
    for (const route of [
      '/api/ai/summary',
      '/api/ai/meals',
      '/api/ai/body-metrics',
      '/api/ai/goals',
    ]) {
      const res = await fetch(`${BASE}${route}`, {
        headers: { Authorization: `Bearer ${forgedJwt}` },
      });
      assert.equal(res.status, 401, `Expected 401 on ${route}`);
    }

    // Oversized bearer token (>8192 bytes) rejected cleanly with 401
    const hugeToken = 'A'.repeat(9000);
    const hugeRes = await fetch(`${BASE}/api/ai/summary`, {
      headers: { Authorization: `Bearer ${hugeToken}` },
    });
    assert.equal(hugeRes.status, 401);
  });

  await t.test('enforces HTTP methods (405) on read-only endpoints', async () => {
    const postFood = await fetch(`${BASE}/api/food/search?q=tea`, { method: 'POST' });
    assert.equal(postFood.status, 405);
    const deleteStatic = await fetch(`${BASE}/`, { method: 'DELETE' });
    assert.equal(deleteStatic.status, 405);
  });

  await t.test('blocks path traversal & null-byte attempts to server.js, package.json, and config', async () => {
    for (const maliciousPath of [
      '/%2e%2e/%2e%2e/package.json',
      '/%252e%252e/package.json',
      '/../../server.js',
      '/../firebase-applet-config.json',
      '/index.html%00.png',
    ]) {
      const res = await fetch(`${BASE}${maliciousPath}`);
      const text = await res.text();
      assert.ok(!text.includes('handleOpenFoodFactsProxy'), 'Must not leak server.js');
      assert.ok(!text.includes('"firebase-admin"'), 'Must not leak package.json');
      assert.ok(!text.includes('apiKey'), 'Must not leak firebase-applet-config.json');
    }
  });

  await t.test('rejects invalid or SSRF barcodes with 400 before upstream call', async () => {
    for (const rawPath of ['/api/food/barcode/..', '/api/food/barcode/%2e%2e']) {
      const status = await rawHttpStatus(rawPath);
      assert.equal(status, 400, `Expected 400 for raw path ${rawPath}`);
    }
    for (const bad of ['a', '123', '../../etc/passwd', '8888?foo=bar']) {
      const res = await fetch(`${BASE}/api/food/barcode/${encodeURIComponent(bad)}`);
      assert.equal(res.status, 400, `Expected 400 for barcode ${bad}`);
    }
  });

  await t.test('handles empty food search cleanly without upstream call', async () => {
    const res = await fetch(`${BASE}/api/food/search?q=`);
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.deepEqual(body.products, []);
  });
});

#!/usr/bin/env node
/**
 * Generates cryptographically strong personal setup tokens for Partner A, Partner B,
 * and the CI Admin release hook, plus ready-to-paste pairing payloads for the Flutter app.
 *
 * Usage:
 *   node scripts/generate-pairing-codes.mjs https://duo-hub-api.<your-subdomain>.workers.dev
 */
import crypto from 'node:crypto';

const workerUrl = (process.argv[2] || 'https://duo-hub-api.YOUR_SUBDOMAIN.workers.dev').replace(/\/+$/, '');
const tokenA = crypto.randomBytes(24).toString('base64url');
const tokenB = crypto.randomBytes(24).toString('base64url');
const adminToken = crypto.randomBytes(24).toString('base64url');

console.log('\n=== 1. Set these Cloudflare Worker secrets (run inside worker/) ===\n');
console.log(`echo "${tokenA}" | npx wrangler secret put PARTNER_A_TOKEN`);
console.log(`echo "${tokenB}" | npx wrangler secret put PARTNER_B_TOKEN`);
console.log(`echo "${adminToken}" | npx wrangler secret put ADMIN_TOKEN`);

console.log('\n=== 2. Set ADMIN_TOKEN in GitHub Actions Repository Secrets ===\n');
console.log(`ADMIN_TOKEN = ${adminToken}`);
console.log(`WORKER_URL  = ${workerUrl}`);

console.log('\n=== 3. Pairing Payloads (paste or convert to QR for each phone) ===\n');
console.log('Partner A (p1):');
console.log(JSON.stringify({ url: workerUrl, token: tokenA }));
console.log('\nPartner B (p2):');
console.log(JSON.stringify({ url: workerUrl, token: tokenB }));
console.log('');

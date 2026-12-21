import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { authenticateAdmin, authenticatePartner, constantTimeEqual } from '../src/auth.ts';
import type { Env } from '../src/types.ts';

const baseEnv = {
  PARTNER_A_TOKEN: 'secret-token-a-12345',
  PARTNER_B_TOKEN: 'secret-token-b-67890',
  ADMIN_TOKEN: 'admin-ci-token-xyz',
} as Env;

describe('auth', () => {
  it('compares strings in constant time', () => {
    assert.equal(constantTimeEqual('abc', 'abc'), true);
    assert.equal(constantTimeEqual('abc', 'abd'), false);
    assert.equal(constantTimeEqual('abc', 'abcd'), false);
  });

  it('authenticates Partner A and Partner B via Bearer header or query param', () => {
    const reqA = new Request('https://example.test/api/sync', {
      headers: { Authorization: 'Bearer secret-token-a-12345' },
    });
    assert.equal(authenticatePartner(reqA, baseEnv), 'p1');

    const reqB = new Request('https://example.test/download/latest.apk?token=secret-token-b-67890');
    assert.equal(authenticatePartner(reqB, baseEnv), 'p2');

    const reqBad = new Request('https://example.test/api/sync', {
      headers: { Authorization: 'Bearer wrong-token' },
    });
    assert.equal(authenticatePartner(reqBad, baseEnv), null);
  });

  it('authenticates CI admin token separately from partner tokens', () => {
    const adminReq = new Request('https://example.test/admin/release', {
      headers: { Authorization: 'Bearer admin-ci-token-xyz' },
    });
    assert.equal(authenticateAdmin(adminReq, baseEnv), true);

    const partnerReq = new Request('https://example.test/admin/release', {
      headers: { Authorization: 'Bearer secret-token-a-12345' },
    });
    assert.equal(authenticateAdmin(partnerReq, baseEnv), false);
  });
});

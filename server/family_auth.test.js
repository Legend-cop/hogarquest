const test = require('node:test');
const assert = require('node:assert/strict');

const {
  createInvitation,
  claimInvitation,
  createSessionToken,
  generateFamilyCode,
  generateInvitationCode,
  hashInvitationCode,
  normalizeCode,
  verifySessionToken,
} = require('./family_auth');

test('family and invitation codes use the unambiguous alphabet', () => {
  const alphabet = /^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]+$/;
  assert.match(generateFamilyCode(), alphabet);
  assert.equal(generateFamilyCode().length, 6);
  assert.match(generateInvitationCode(), alphabet);
  assert.equal(generateInvitationCode().length, 10);
});

test('invitation hashes normalize manual code formatting without storing code', () => {
  const code = generateInvitationCode();
  const invitation = createInvitation({
    code,
    familyId: 'family-1',
    createdBy: 7,
    createdAt: 100,
    expiresAt: 200,
  });
  assert.equal(hashInvitationCode(` ${code.slice(0, 5)}-${code.slice(5)} `), invitation.codeHash);
  assert.equal(invitation.codeHash.includes(code), false);
  assert.equal(normalizeCode(' abcd-2345 '), 'ABCD2345');
});

test('an invitation can be claimed once and waits for adult approval', () => {
  const code = generateInvitationCode();
  const invitation = createInvitation({
    code,
    familyId: 'family-1',
    createdBy: 7,
    createdAt: 100,
    expiresAt: 300,
  });
  const claim = claimInvitation(invitation, code, 200);
  assert.equal(claim.ok, true);
  assert.equal(claim.invitation.status, 'pending_approval');
  assert.equal(claim.invitation.redeemedAt, 200);
  assert.deepEqual(claimInvitation(claim.invitation, code, 201), {
    ok: false,
    reason: 'unavailable',
  });
});

test('expired and incorrect invitations are rejected', () => {
  const code = generateInvitationCode();
  const invitation = createInvitation({
    code,
    familyId: 'family-1',
    createdBy: 7,
    createdAt: 100,
    expiresAt: 200,
  });
  assert.equal(claimInvitation(invitation, code, 200).reason, 'expired');
  assert.equal(claimInvitation(invitation, 'WRONGCODE', 150).reason, 'invalid');
});

test('invalid invitation metadata is rejected', () => {
  assert.throws(
    () =>
      createInvitation({
        code: 'ABCDEFGHJK',
        familyId: 'family-1',
        createdBy: 7,
        createdAt: 100,
        expiresAt: 100,
      }),
    RangeError,
  );
});

test('session tokens are signed, scoped, and expire', () => {
  const secret = 'a sufficiently long server-only secret value';
  const token = createSessionToken(
    { uid: 'user-1', familyId: 'family-1', userId: 7, role: 'integrante' },
    secret,
    1000,
  );
  const session = verifySessionToken(token, secret, 1000);
  assert.equal(session.sub, 'user-1');
  assert.equal(session.familyId, 'family-1');
  assert.equal(session.userId, 7);
  assert.equal(session.role, 'integrante');
  assert.equal(verifySessionToken(token, 'another sufficiently long secret', 1000), null);
  assert.equal(verifySessionToken(token, secret, 31 * 24 * 60 * 60 * 1000), null);
  assert.equal(verifySessionToken(`${token}x`, secret, 1000), null);
});

test('sessions cannot be created without a strong server-only secret', () => {
  assert.throws(
    () =>
      createSessionToken(
        { uid: 'user-1', familyId: 'family-1', userId: 7, role: 'admin' },
        'short',
      ),
    TypeError,
  );
});

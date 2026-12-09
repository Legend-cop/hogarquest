const crypto = require('node:crypto');

const CODE_CHARS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const FAMILY_CODE_LENGTH = 6;
const INVITATION_CODE_LENGTH = 10;
const SESSION_LIFETIME_SECONDS = 60 * 60 * 24 * 30;

function generateCode(length) {
  let code = '';
  for (let i = 0; i < length; i++) {
    code += CODE_CHARS[crypto.randomInt(CODE_CHARS.length)];
  }
  return code;
}

function generateFamilyCode() {
  return generateCode(FAMILY_CODE_LENGTH);
}

function generateInvitationCode() {
  return generateCode(INVITATION_CODE_LENGTH);
}

function normalizeCode(code) {
  return String(code || '')
    .replace(/[\s-]/g, '')
    .toUpperCase();
}

function hashInvitationCode(code) {
  return crypto
    .createHash('sha256')
    .update(normalizeCode(code), 'utf8')
    .digest('hex');
}

function createSessionToken({ uid, familyId, userId, role }, secret, now = Date.now()) {
  if (!secret || String(secret).length < 32) {
    throw new TypeError('La clave de sesión debe tener al menos 32 caracteres.');
  }
  if (!uid || !familyId || userId == null || !role) {
    throw new TypeError('La sesión requiere identidad, familia, usuario y rol.');
  }
  const payload = Buffer.from(
    JSON.stringify({
      sub: String(uid),
      familyId: String(familyId),
      userId,
      role,
      iat: Math.floor(now / 1000),
      exp: Math.floor(now / 1000) + SESSION_LIFETIME_SECONDS,
      nonce: crypto.randomBytes(16).toString('base64url'),
    }),
  ).toString('base64url');
  const signature = crypto
    .createHmac('sha256', secret)
    .update(payload, 'utf8')
    .digest('base64url');
  return `${payload}.${signature}`;
}

function verifySessionToken(token, secret, now = Date.now()) {
  if (!secret || String(secret).length < 32 || typeof token !== 'string') {
    return null;
  }
  const parts = token.split('.');
  if (parts.length !== 2 || !parts[0] || !parts[1]) return null;
  const expected = crypto
    .createHmac('sha256', secret)
    .update(parts[0], 'utf8')
    .digest();
  const received = Buffer.from(parts[1], 'base64url');
  if (
    received.length !== expected.length ||
    !crypto.timingSafeEqual(received, expected)
  ) {
    return null;
  }
  try {
    const payload = JSON.parse(Buffer.from(parts[0], 'base64url').toString('utf8'));
    if (
      typeof payload.sub !== 'string' ||
      typeof payload.familyId !== 'string' ||
      payload.userId == null ||
      typeof payload.role !== 'string' ||
      !Number.isFinite(payload.exp) ||
      payload.exp <= Math.floor(now / 1000)
    ) {
      return null;
    }
    return payload;
  } catch (_) {
    return null;
  }
}

function createInvitation({
  code,
  familyId,
  createdBy,
  createdAt = Date.now(),
  expiresAt,
}) {
  if (!code || !familyId || createdBy == null) {
    throw new TypeError('La invitación requiere código, familia y creador.');
  }
  if (!Number.isFinite(expiresAt) || expiresAt <= createdAt) {
    throw new RangeError('La fecha de expiración debe ser futura.');
  }
  return {
    codeHash: hashInvitationCode(code),
    familyId: String(familyId),
    createdBy: String(createdBy),
    createdAt,
    expiresAt,
    redeemedAt: null,
    status: 'issued',
  };
}

function claimInvitation(invitation, code, now = Date.now()) {
  if (!invitation || invitation.status !== 'issued') {
    return { ok: false, reason: 'unavailable' };
  }
  if (invitation.expiresAt <= now) {
    return { ok: false, reason: 'expired' };
  }
  const receivedHash = Buffer.from(hashInvitationCode(code), 'hex');
  const expectedHash = Buffer.from(invitation.codeHash || '', 'hex');
  if (
    receivedHash.length !== expectedHash.length ||
    !crypto.timingSafeEqual(receivedHash, expectedHash)
  ) {
    return { ok: false, reason: 'invalid' };
  }
  return {
    ok: true,
    invitation: {
      ...invitation,
      redeemedAt: now,
      status: 'pending_approval',
    },
  };
}

module.exports = {
  createInvitation,
  claimInvitation,
  createSessionToken,
  generateFamilyCode,
  generateInvitationCode,
  hashInvitationCode,
  normalizeCode,
  verifySessionToken,
};

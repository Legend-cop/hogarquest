const crypto = require('node:crypto');
const {
  claimInvitation,
  createInvitation,
  generateFamilyCode,
  generateInvitationCode,
  hashInvitationCode,
  normalizeCode,
} = require('./family_auth');

const EMPTY_DATABASE = {
  usuarios: [],
  tareas: [],
  asignaciones: [],
  recompensas: [],
  canjes: [],
  insignias: [],
  castigos: [],
  retos: [],
  catalogos: [],
  meta: [],
};

function clone(value) {
  return JSON.parse(JSON.stringify(value));
}

function householdCodeFrom(database) {
  const entry = (database.meta || []).find((item) => item.k === 'household_code');
  return normalizeCode(entry && entry.code);
}

function migrateLegacyDatabase(database, now = Date.now()) {
  const data = Object.assign(clone(EMPTY_DATABASE), clone(database || {}));
  const id = crypto.randomUUID();
  const code = householdCodeFrom(data) || generateFamilyCode();
  const existing = (data.meta || []).find((item) => item.k === 'household_code');
  if (existing) existing.code = code;
  else data.meta.push({ k: 'household_code', code, updated_at: now });
  return {
    id,
    code,
    name: 'Hogar actual',
    isLegacy: true,
    createdAt: now,
    data,
    members: (data.usuarios || [])
      .filter((user) => user && user.id != null)
      .map((user) => ({
        uid: user.auth_uid || null,
        uids: user.auth_uid ? [user.auth_uid] : [],
        userId: user.id,
        role: user.rol === 'admin' ? 'admin' : 'integrante',
        status: user.activo === 0 ? 'inactive' : 'approved',
      })),
    invitations: [],
  };
}

class FamilyStore {
  constructor(families = [], pendingAccounts = []) {
    this.families = new Map(families.map((family) => [family.id, family]));
    this.pendingAccounts = new Map(
      pendingAccounts
        .filter((account) => account && account.uid)
        .map((account) => [String(account.uid), account]),
    );
  }

  list() {
    return Array.from(this.families.values());
  }

  getById(id) {
    return this.families.get(String(id)) || null;
  }

  getByCode(code) {
    const normalized = normalizeCode(code);
    if (!normalized) return null;
    return this.list().find(
      (family) => !family.deleted && family.code === normalized,
    ) || null;
  }

  claimNotification(familyId, notificationId, now = Date.now()) {
    const family = this.getById(familyId);
    if (!family || typeof notificationId !== 'string' || !notificationId) {
      throw new TypeError('Se requiere una notificación válida.');
    }
    family.notificationReceipts ||= [];
    const existing = family.notificationReceipts.find(
      (receipt) => receipt.id === notificationId,
    );
    if (
      existing &&
      (existing.status === 'sent' ||
        (existing.status === 'pending' && now - existing.startedAt < 120000))
    ) {
      return false;
    }
    if (existing) {
      existing.status = 'pending';
      existing.startedAt = now;
      delete existing.sentAt;
    } else {
      family.notificationReceipts.push({
        id: notificationId,
        status: 'pending',
        startedAt: now,
      });
    }
    family.notificationReceipts = family.notificationReceipts.slice(-500);
    return true;
  }

  notificationStatus(familyId, notificationId) {
    return this.getById(familyId)?.notificationReceipts?.find(
      (receipt) => receipt.id === notificationId,
    )?.status || null;
  }

  completeNotification(familyId, notificationId, now = Date.now()) {
    const receipt = this.getById(familyId)?.notificationReceipts?.find(
      (entry) => entry.id === notificationId,
    );
    if (!receipt || receipt.status !== 'pending') return false;
    receipt.status = 'sent';
    receipt.sentAt = now;
    delete receipt.startedAt;
    return true;
  }

  releaseNotification(familyId, notificationId) {
    const family = this.getById(familyId);
    if (!family?.notificationReceipts) return false;
    const index = family.notificationReceipts.findIndex(
      (receipt) =>
        receipt.id === notificationId && receipt.status === 'pending',
    );
    if (index < 0) return false;
    family.notificationReceipts.splice(index, 1);
    return true;
  }

  getByUid(uid) {
    for (const family of this.families.values()) {
      const member = family.members.find(
        (entry) => entry.uid === uid || (entry.uids || []).includes(uid),
      );
      if (member) return { family, member };
    }
    return null;
  }

  getPendingAccount(uid) {
    return this.pendingAccounts.get(String(uid)) || null;
  }

  listPendingAccounts() {
    return Array.from(this.pendingAccounts.values(), clone);
  }

  registerAccount({ uid, name, role, now = Date.now() }) {
    const nombre = String(name || '').trim();
    if (!uid || nombre.length < 2) {
      throw new TypeError('La cuenta requiere identidad y un nombre válido.');
    }
    if (role !== 'admin' && role !== 'integrante') {
      throw new TypeError('El rol de la cuenta no es válido.');
    }
    if (this.getByUid(uid)) throw new Error('La cuenta ya pertenece a un hogar.');
    const existing = this.getPendingAccount(uid);
    if (existing) {
      if (existing.nombre !== nombre || existing.rol !== role) {
        throw new Error('La cuenta ya fue registrada con otros datos.');
      }
      return existing;
    }
    const account = {
      uid: String(uid),
      nombre,
      rol: role,
      createdAt: now,
    };
    this.pendingAccounts.set(account.uid, account);
    return account;
  }

  removePendingAccount(uid) {
    return this.pendingAccounts.delete(String(uid));
  }

  getMember(familyId, userId) {
    const family = this.getById(familyId);
    if (!family) return null;
    return family.members.find((entry) => entry.userId === userId) || null;
  }

  addMember({ familyId, createdBy, userId, role = 'integrante' }) {
    const family = this.getById(familyId);
    const creator = this.getMember(familyId, createdBy);
    if (!family || !creator || creator.role !== 'admin' ||
        creator.status !== 'approved') {
      throw new Error('Solo un administrador aprobado puede crear cuentas.');
    }
    if (userId == null || this.getMember(familyId, userId)) {
      throw new Error('La cuenta ya pertenece al hogar.');
    }
    if (role !== 'admin' && role !== 'integrante') {
      throw new TypeError('El rol de la cuenta no es válido.');
    }
    if (role === 'admin' &&
        family.members.filter((entry) =>
          entry.role === 'admin' && entry.status !== 'inactive').length >= 2) {
      throw new Error('El hogar ya tiene el máximo de dos administradores.');
    }
    const member = {
      uid: null,
      uids: [],
      userId,
      role,
      status: 'approved',
    };
    family.members.push(member);
    return member;
  }

  bindIdentity(familyId, userId, uid) {
    const family = this.getById(familyId);
    if (!family) throw new Error('No existe la familia.');
    const alreadyBound = this.getByUid(uid);
    if (alreadyBound && (alreadyBound.family.id !== family.id ||
        alreadyBound.member.userId !== userId)) {
      throw new Error('La cuenta de Google ya pertenece a otro integrante.');
    }
    const member = this.getMember(familyId, userId);
    if (!member) throw new Error('No existe el integrante.');
    member.uids ||= member.uid ? [member.uid] : [];
    if (!member.uids.includes(uid)) member.uids.push(uid);
    member.uid ||= uid;
    return member;
  }

  createFamily({ name, uid, adminUser, now = Date.now() }) {
    if (!uid || !adminUser) throw new TypeError('Se requiere una cuenta adulta.');
    if (this.getByUid(uid)) throw new Error('La cuenta ya pertenece a una familia.');
    let code;
    do {
      code = generateFamilyCode();
    } while (this.getByCode(code));
    const data = Object.assign(clone(EMPTY_DATABASE), {
      usuarios: [{ ...adminUser, id: 1, rol: 'admin', activo: 1 }],
      meta: [{ k: 'household_code', code, updated_at: now }],
    });
    const family = {
      id: crypto.randomUUID(),
      code,
      name: String(name || '').trim() || 'Mi familia',
      isLegacy: false,
      createdAt: now,
      data,
      members: [{ uid, uids: [uid], userId: 1, role: 'admin', status: 'approved' }],
      invitations: [],
    };
    this.families.set(family.id, family);
    return family;
  }

  createInvitation({ familyId, createdBy, now = Date.now(), lifetimeMs }) {
    const family = this.getById(familyId);
    const member = this.getMember(familyId, createdBy);
    if (!family || !member || member.role !== 'admin' || member.status !== 'approved') {
      throw new Error('Solo un administrador aprobado puede invitar integrantes.');
    }
    if (!Number.isFinite(lifetimeMs) || lifetimeMs <= 0) {
      throw new RangeError('La invitación requiere una duración válida.');
    }
    const code = generateInvitationCode();
    family.invitations.push(
      createInvitation({
        code,
        familyId,
        createdBy,
        createdAt: now,
        expiresAt: now + lifetimeMs,
      }),
    );
    return code;
  }

  claimInvitation({ code, uid, user, now = Date.now() }) {
    if (!user) throw new TypeError('Se requiere una cuenta de integrante.');
    if (uid && this.getByUid(uid)) {
      throw new Error('La cuenta ya está vinculada a un hogar.');
    }
    const username = String(user.nombre || '').trim().toLowerCase();
    if (username.length < 2) throw new Error('El nombre de usuario es demasiado corto.');
    const codeHash = hashInvitationCode(code);
    for (const family of this.families.values()) {
      const invitation = family.invitations.find((entry) => entry.codeHash === codeHash);
      if (!invitation) continue;
      const claim = claimInvitation(invitation, code, now);
      if (!claim.ok) throw new Error('La invitación no es válida o ya expiró.');
      if (
        family.data.usuarios.some(
          (entry) => String(entry.nombre || '').trim().toLowerCase() === username,
        )
      ) {
        throw new Error('Ese nombre de usuario ya existe en la familia.');
      }
      Object.assign(invitation, claim.invitation);
      const userId = Math.max(
        0,
        ...family.data.usuarios.map((entry) => Number(entry.id) || 0),
        ...family.members.map((entry) => Number(entry.userId) || 0),
      ) + 1;
      family.data.usuarios.push({
        ...user,
        id: userId,
        rol: 'integrante',
        activo: 0,
        approval_status: 'pending',
      });
      family.members.push({
        uid: uid || null,
        uids: uid ? [uid] : [],
        userId,
        role: 'integrante',
        status: 'pending',
      });
      return { family, userId };
    }
    throw new Error('La invitación no es válida o ya expiró.');
  }

  approveMember({ familyId, adminUserId, memberUserId }) {
    const family = this.getById(familyId);
    const adminMember = this.getMember(familyId, adminUserId);
    const pending = this.getMember(familyId, memberUserId);
    if (!family || !adminMember || adminMember.role !== 'admin' ||
        adminMember.status !== 'approved') {
      throw new Error('Solo un administrador aprobado puede autorizar integrantes.');
    }
    if (!pending || pending.status !== 'pending' || pending.role !== 'integrante') {
      throw new Error('No hay una solicitud pendiente para ese integrante.');
    }
    pending.status = 'approved';
    const user = family.data.usuarios.find((entry) => entry.id === memberUserId);
    if (!user) throw new Error('No se encontró la cuenta pendiente.');
    user.activo = 1;
    user.approval_status = 'approved';
    user.updated_at = Date.now();
    return user;
  }

  deleteMember({ familyId, userId }) {
    const family = this.getById(familyId);
    const member = this.getMember(familyId, userId);
    if (!family || !member || member.status === 'deleted') {
      throw new Error('No existe una cuenta activa para eliminar.');
    }
    if (member.role === 'admin') {
      throw new Error('La cuenta administradora debe eliminar el hogar completo.');
    }

    const user = (family.data.usuarios || []).find(
      (entry) => Number(entry.id) === Number(userId),
    );
    const deletedAt = Math.max(
      Date.now(),
      (Number(user?.updated_at) || 0) + 1,
    );
    family.data.deleted ||= [];
    family.data.deleted = family.data.deleted.filter(
      (entry) => entry.box !== 'usuarios' || entry.k !== `id:${userId}`,
    );
    family.data.deleted.push({
      box: 'usuarios',
      k: `id:${userId}`,
      updated_at: deletedAt,
      permanent: true,
    });
    family.data.usuarios = (family.data.usuarios || []).filter(
      (user) => Number(user.id) !== Number(userId),
    );
    family.data.asignaciones = (family.data.asignaciones || [])
      .filter((entry) => Number(entry.usuario_id) !== Number(userId))
      .map((entry) => {
        if (Number(entry.robada_por) !== Number(userId)) return entry;
        const cleaned = { ...entry };
        delete cleaned.robada_por;
        delete cleaned.fecha_robo;
        return cleaned;
      });
    for (const box of ['canjes', 'castigos']) {
      family.data[box] = (family.data[box] || []).filter(
        (entry) => Number(entry.usuario_id) !== Number(userId),
      );
    }
    family.data.retos = (family.data.retos || []).map((reto) => {
      const cleaned = { ...reto };
      for (const field of ['cumplidos', 'aprobados']) {
        if (Array.isArray(cleaned[field])) {
          cleaned[field] = cleaned[field].filter(
            (id) => Number(id) !== Number(userId),
          );
        }
      }
      for (const field of ['acumulados', 'marcas']) {
        if (cleaned[field] && typeof cleaned[field] === 'object') {
          cleaned[field] = Object.fromEntries(
            Object.entries(cleaned[field]).filter(
              ([id]) => Number(id) !== Number(userId),
            ),
          );
        }
      }
      if (cleaned.robados && typeof cleaned.robados === 'object') {
        cleaned.robados = Object.fromEntries(
          Object.entries(cleaned.robados).filter(
            ([id, value]) =>
              Number(id) !== Number(userId) &&
              Number(value) !== Number(userId),
          ),
        );
      }
      if (cleaned.tomas && typeof cleaned.tomas === 'object') {
        cleaned.tomas = Object.fromEntries(
          Object.entries(cleaned.tomas).filter(
            ([, value]) => Number(value) !== Number(userId),
          ),
        );
      }
      if (Number(cleaned.ganador) === Number(userId)) delete cleaned.ganador;
      return cleaned;
    });

    member.uid = null;
    member.uids = [];
    member.status = 'deleted';
    return member;
  }

  deleteFamily(familyId) {
    const family = this.getById(familyId);
    if (!family || family.deleted) {
      throw new Error('No existe el hogar para eliminar.');
    }
    family.deleted = true;
    family.deletedAt = Date.now();
    family.code = '';
    family.name = '';
    family.data = clone(EMPTY_DATABASE);
    family.members = [];
    family.invitations = [];
    delete family.notificationReceipts;
    return family;
  }
}

module.exports = {
  EMPTY_DATABASE,
  FamilyStore,
  migrateLegacyDatabase,
};

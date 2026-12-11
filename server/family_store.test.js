const test = require('node:test');
const assert = require('node:assert/strict');

const { FamilyStore, migrateLegacyDatabase } = require('./family_store');

function legacyData() {
  return {
    usuarios: [
      { id: 2, nombre: 'Nina', rol: 'integrante', activo: 1 },
      { id: 5, nombre: 'Madre', rol: 'admin', activo: 1 },
    ],
    tareas: [{ id: 8, titulo: 'Ordenar' }],
    meta: [{ k: 'household_code', code: 'ABC234' }],
  };
}

test('legacy migration preserves records and household code', () => {
  const legacy = legacyData();
  const family = migrateLegacyDatabase(legacy, 123);
  assert.notEqual(family.id, 'ABC234');
  assert.equal(family.code, 'ABC234');
  assert.deepEqual(family.data.usuarios, legacy.usuarios);
  assert.deepEqual(family.data.tareas, legacy.tareas);
  assert.equal(family.members.length, 2);
  assert.equal(family.members.find((member) => member.userId === 5).role, 'admin');
  assert.equal(family.createdAt, 123);
});

test('username identities bind to one existing family member only', () => {
  const family = migrateLegacyDatabase(legacyData());
  const store = new FamilyStore([family]);
  store.bindIdentity(family.id, 5, 'uid-parent');
  assert.equal(store.getByUid('uid-parent').member.role, 'admin');
  assert.throws(() => store.bindIdentity(family.id, 2, 'uid-parent'));
  store.bindIdentity(family.id, 5, 'uid-google');
  assert.equal(store.getByUid('uid-google').member.userId, 5);
});

test('pending account registration is idempotent and survives store reload', () => {
  const store = new FamilyStore([migrateLegacyDatabase(legacyData())]);
  const account = store.registerAccount({
    uid: 'uid-pending',
    name: '  Leo  ',
    role: 'integrante',
    now: 123,
  });
  assert.deepEqual(account, {
    uid: 'uid-pending',
    nombre: 'Leo',
    rol: 'integrante',
    createdAt: 123,
  });
  assert.equal(
    store.registerAccount({
      uid: 'uid-pending',
      name: 'Leo',
      role: 'integrante',
    }),
    account,
  );
  assert.throws(
    () =>
      store.registerAccount({
        uid: 'uid-pending',
        name: 'Leo',
        role: 'admin',
      }),
    /otros datos/,
  );
  const restored = new FamilyStore(store.list(), store.listPendingAccounts());
  assert.deepEqual(restored.getPendingAccount('uid-pending'), account);
  assert.equal(restored.removePendingAccount('uid-pending'), true);
  assert.equal(restored.getPendingAccount('uid-pending'), null);
});

test('only an approved admin can issue an invitation', () => {
  const family = migrateLegacyDatabase(legacyData());
  const store = new FamilyStore([family]);
  assert.throws(() =>
    store.createInvitation({
      familyId: family.id,
      createdBy: 2,
      now: 100,
      lifetimeMs: 1000,
    }),
  );
  const code = store.createInvitation({
    familyId: family.id,
    createdBy: 5,
    now: 100,
    lifetimeMs: 1000,
  });
  assert.equal(code.length, 10);
  assert.equal(family.invitations[0].status, 'issued');
  assert.equal(family.invitations[0].codeHash.includes(code), false);
});

test('only an approved admin can create accounts and a home has at most two admins', () => {
  const family = migrateLegacyDatabase(legacyData());
  const store = new FamilyStore([family]);
  assert.throws(() =>
    store.addMember({
      familyId: family.id,
      createdBy: 2,
      userId: 6,
      role: 'admin',
    }),
  );
  const coparent = store.addMember({
    familyId: family.id,
    createdBy: 5,
    userId: 6,
    role: 'admin',
  });
  assert.equal(coparent.role, 'admin');
  assert.throws(
    () =>
      store.addMember({
        familyId: family.id,
        createdBy: 5,
        userId: 7,
        role: 'admin',
      }),
    /máximo de dos administradores/,
  );
  assert.equal(
    store.addMember({
      familyId: family.id,
      createdBy: 5,
      userId: 7,
      role: 'integrante',
    }).role,
    'integrante',
  );
});

test('invitation claim creates a pending member with a fixed child role', () => {
  const family = migrateLegacyDatabase(legacyData());
  const store = new FamilyStore([family]);
  const code = store.createInvitation({
    familyId: family.id,
    createdBy: 5,
    now: 100,
    lifetimeMs: 1000,
  });
  const { userId } = store.claimInvitation({
    code,
    uid: 'uid-child',
    now: 200,
    user: { nombre: 'Leo', rol: 'admin', activo: 1, password: 'hash' },
  });
  assert.equal(userId, 6);
  assert.deepEqual(store.getMember(family.id, userId), {
    uid: 'uid-child',
    uids: ['uid-child'],
    userId,
    role: 'integrante',
    status: 'pending',
  });
  assert.equal(family.data.usuarios.at(-1).rol, 'integrante');
  assert.equal(family.data.usuarios.at(-1).activo, 0);
});

test('a pending member remains blocked until an approved admin accepts them', () => {
  const family = migrateLegacyDatabase(legacyData());
  const store = new FamilyStore([family]);
  const code = store.createInvitation({
    familyId: family.id,
    createdBy: 5,
    now: 100,
    lifetimeMs: 1000,
  });
  const { userId } = store.claimInvitation({
    code,
    uid: 'uid-child',
    now: 200,
    user: { nombre: 'Leo', password: 'hash' },
  });
  assert.throws(() =>
    store.approveMember({
      familyId: family.id,
      adminUserId: 2,
      memberUserId: userId,
    }),
  );
  const approved = store.approveMember({
    familyId: family.id,
    adminUserId: 5,
    memberUserId: userId,
  });
  assert.equal(approved.activo, 1);
  assert.equal(approved.approval_status, 'approved');
  assert.equal(store.getMember(family.id, userId).status, 'approved');
});

test('a family code never resolves an invitation code', () => {
  const family = migrateLegacyDatabase(legacyData());
  const store = new FamilyStore([family]);
  const invite = store.createInvitation({
    familyId: family.id,
    createdBy: 5,
    now: 100,
    lifetimeMs: 1000,
  });
  assert.equal(store.getByCode(invite), null);
});

test('notification receipts prevent duplicate delivery and survive reload', () => {
  const family = migrateLegacyDatabase(legacyData());
  const store = new FamilyStore([family]);
  assert.equal(store.claimNotification(family.id, 'push-1', 100), true);
  assert.equal(store.claimNotification(family.id, 'push-1', 101), false);
  assert.equal(store.notificationStatus(family.id, 'push-1'), 'pending');
  assert.equal(store.completeNotification(family.id, 'push-1', 102), true);
  assert.equal(store.notificationStatus(family.id, 'push-1'), 'sent');

  const restored = new FamilyStore(store.list());
  assert.equal(restored.claimNotification(family.id, 'push-1', 103), false);
  assert.equal(restored.claimNotification(family.id, 'push-2', 100), true);
  assert.equal(restored.releaseNotification(family.id, 'push-2'), true);
  assert.equal(restored.claimNotification(family.id, 'push-2', 101), true);
});

test('deleting a member removes personal data and anonymizes challenge references', () => {
  const family = migrateLegacyDatabase(legacyData());
  const store = new FamilyStore([family]);
  store.bindIdentity(family.id, 2, 'uid-child');
  family.data.asignaciones = [
    { id: 1, usuario_id: 2, tarea_id: 8 },
    { id: 2, usuario_id: 5, tarea_id: 8, robada_por: 2, fecha_robo: 'today' },
  ];
  family.data.canjes = [{ id: 1, usuario_id: 2 }, { id: 2, usuario_id: 5 }];
  family.data.castigos = [{ id: 1, usuario_id: 2 }, { id: 2, usuario_id: 5 }];
  family.data.retos = [{
    id: 1,
    cumplidos: [2, 5],
    aprobados: [2],
    acumulados: { 2: 10, 5: 20 },
    marcas: { 2: 100, 5: 200 },
    robados: { 2: 5, 5: 2 },
    tomas: { 2: 5, 8: 2, 9: 5 },
    ganador: 2,
  }];

  store.deleteMember({ familyId: family.id, userId: 2 });

  assert.deepEqual(family.data.usuarios.map((user) => user.id), [5]);
  assert.deepEqual(family.data.asignaciones, [
    { id: 2, usuario_id: 5, tarea_id: 8 },
  ]);
  assert.deepEqual(family.data.canjes, [{ id: 2, usuario_id: 5 }]);
  assert.deepEqual(family.data.castigos, [{ id: 2, usuario_id: 5 }]);
  assert.equal(family.data.deleted[0].box, 'usuarios');
  assert.equal(family.data.deleted[0].k, 'id:2');
  assert.equal(family.data.deleted[0].permanent, true);
  assert.deepEqual(family.data.retos[0], {
    id: 1,
    cumplidos: [5],
    aprobados: [],
    acumulados: { 5: 20 },
    marcas: { 5: 200 },
    robados: {},
    tomas: { 2: 5, 9: 5 },
  });
  assert.deepEqual(store.getMember(family.id, 2), {
    uid: null,
    uids: [],
    userId: 2,
    role: 'integrante',
    status: 'deleted',
  });
  assert.equal(store.getByUid('uid-child'), null);
});

test('an administrator can only remove the entire family', () => {
  const family = migrateLegacyDatabase(legacyData());
  const store = new FamilyStore([family]);

  assert.throws(
    () => store.deleteMember({ familyId: family.id, userId: 5 }),
    /eliminar el hogar completo/,
  );
  const deleted = store.deleteFamily(family.id);
  assert.equal(deleted, family);
  assert.equal(deleted.deleted, true);
  assert.equal(deleted.code, '');
  assert.deepEqual(deleted.data.usuarios, []);
  assert.deepEqual(deleted.members, []);
  assert.equal(store.getById(family.id), deleted);
  assert.equal(store.getByCode('ABC234'), null);
});

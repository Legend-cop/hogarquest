const test = require('node:test');
const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const { once } = require('node:events');
const fs = require('node:fs/promises');
const os = require('node:os');
const path = require('node:path');
const net = require('node:net');

async function reservePort() {
  const listener = net.createServer();
  listener.listen(0, '127.0.0.1');
  await once(listener, 'listening');
  const { port } = listener.address();
  await new Promise((resolve, reject) =>
    listener.close((error) => error ? reject(error) : resolve()),
  );
  return port;
}

async function waitForServer(url, child) {
  for (let attempt = 0; attempt < 60; attempt++) {
    if (child.exitCode != null) throw new Error('Test server exited early.');
    try {
      const response = await fetch(`${url}/health`);
      if (response.ok) return;
    } catch (_) {}
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  throw new Error('Test server did not start.');
}

test('members can delete only their own account; admins can delete the household', async (t) => {
  const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'hogarquest-delete-'));
  const dataFile = path.join(directory, 'database.json');
  const photosDirectory = path.join(directory, 'photos');
  await fs.mkdir(photosDirectory);
  const childPhoto = path.join(photosDirectory, 'nina.jpg');
  const adminPhoto = path.join(photosDirectory, 'adulto.jpg');
  await fs.writeFile(childPhoto, 'child photo');
  await fs.writeFile(adminPhoto, 'admin photo');
  const port = await reservePort();
  const baseUrl = `http://127.0.0.1:${port}`;
  await fs.writeFile(dataFile, JSON.stringify({
    usuarios: [
      {
        id: 1,
        nombre: 'Adulto',
        rol: 'admin',
        activo: 1,
        password: 'adult-pin',
        puntos: 0,
        foto: '/fotos/adulto.jpg',
      },
      {
        id: 2,
        nombre: 'Nina',
        rol: 'integrante',
        activo: 1,
        password: 'child-pin',
        puntos: 20,
        foto: '/fotos/nina.jpg',
      },
    ],
    asignaciones: [{ id: 1, usuario_id: 2, tarea_id: 1 }],
    canjes: [{ id: 1, usuario_id: 2 }],
    castigos: [{ id: 1, usuario_id: 2 }],
    retos: [{ id: 1, cumplidos: [2], aprobados: [2] }],
    meta: [{ k: 'household_code', code: 'ABC234' }],
  }));

  const env = {
    ...process.env,
    PORT: String(port),
    DATA_FILE: dataFile,
    FOTOS_DIR: photosDirectory,
    MONGODB_URI: '',
    SESSION_SECRET: 'account-deletion-test-secret-at-least-32-chars',
  };
  const child = spawn(
    process.execPath,
    [path.join(__dirname, 'hogarquest_server.js')],
    { env, stdio: 'ignore' },
  );
  t.after(async () => {
    if (child.exitCode == null) {
      child.kill();
      await Promise.race([
        once(child, 'exit'),
        new Promise((resolve) => setTimeout(resolve, 2000)),
      ]);
    }
    await fs.rm(directory, { recursive: true, force: true });
  });

  await waitForServer(baseUrl, child);
  const unauthenticatedDeletion = await fetch(`${baseUrl}/api/account/delete`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ confirm: true }),
  });
  assert.equal(unauthenticatedDeletion.status, 401);

  const login = async (usuario, password) => {
    const response = await fetch(`${baseUrl}/api/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ usuario, password, familyCode: 'ABC234' }),
    });
    assert.equal(response.status, 200);
    return response.json();
  };

  const childSession = await login('Nina', 'child-pin');
  const missingConfirmation = await fetch(`${baseUrl}/api/account/delete`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${childSession.sessionToken}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ confirm: false }),
  });
  assert.equal(missingConfirmation.status, 400);

  const childDeletion = await fetch(`${baseUrl}/api/account/delete`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${childSession.sessionToken}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ confirm: true, scope: 'family' }),
  });
  assert.equal(childDeletion.status, 200);
  assert.deepEqual(await childDeletion.json(), { ok: true, scope: 'self' });
  await assert.rejects(fs.access(childPhoto), { code: 'ENOENT' });
  await fs.access(adminPhoto);
  const deletedChildSession = await fetch(`${baseUrl}/api/db`, {
    headers: { Authorization: `Bearer ${childSession.sessionToken}` },
  });
  assert.deepEqual(await deletedChildSession.json(), { accountDeleted: true });

  const adminSession = await login('Adulto', 'adult-pin');
  const remaining = await fetch(`${baseUrl}/api/db`, {
    headers: { Authorization: `Bearer ${adminSession.sessionToken}` },
  });
  const database = await remaining.json();
  assert.deepEqual(database.usuarios.map((user) => user.id), [1]);
  assert.deepEqual(database.asignaciones, []);
  assert.deepEqual(database.canjes, []);
  assert.deepEqual(database.castigos, []);
  assert.equal(
    database.deleted.some(
      (entry) =>
        entry.box === 'usuarios' &&
        entry.k === 'id:2' &&
        entry.permanent === true,
    ),
    true,
  );
  assert.deepEqual(database.retos[0].cumplidos, []);
  assert.deepEqual(database.retos[0].aprobados, []);

  const familyDeletion = await fetch(`${baseUrl}/api/account/delete`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${adminSession.sessionToken}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ confirm: true }),
  });
  assert.equal(familyDeletion.status, 200);
  assert.deepEqual(await familyDeletion.json(), { ok: true, scope: 'family' });

  const oldSession = await fetch(`${baseUrl}/api/db`, {
    headers: { Authorization: `Bearer ${adminSession.sessionToken}` },
  });
  assert.equal(oldSession.status, 200);
  assert.deepEqual(await oldSession.json(), { accountDeleted: true });
  await assert.rejects(fs.access(adminPhoto), { code: 'ENOENT' });
  const persisted = JSON.parse(await fs.readFile(dataFile, 'utf8'));
  assert.equal(persisted.families.length, 1);
  assert.equal(persisted.families[0].deleted, true);
  assert.deepEqual(persisted.families[0].data.usuarios, []);
  assert.deepEqual(persisted.families[0].members, []);
});

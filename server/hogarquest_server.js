const http = require('http');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const {
  FamilyStore,
  migrateLegacyDatabase,
} = require('./family_store.js');
const {
  createSessionToken,
  normalizeCode,
  verifySessionToken,
} = require('./family_auth.js');

const root = process.env.WEB_ROOT || process.argv[2] || path.join(__dirname, 'web');
const port = parseInt(process.env.PORT || process.argv[3]) || 8080;
const dataFile = process.env.DATA_FILE || process.argv[4] || path.join(__dirname, 'hogarquest_data.json');
const fotosDir = process.env.FOTOS_DIR || path.join(__dirname, 'fotos');
const MONGODB_URI = process.env.MONGODB_URI || '';
const SESSION_SECRET = process.env.SESSION_SECRET || '';
let mongo = null;
let mongoReady = false;
let MongoMod = null; // módulo 'mongodb' importado dinámicamente
let bucket = null;

// Bucket GridFS para las fotos de perfil. Las fotos viven en MongoDB (no en
// el disco del servidor), porque Render borra el disco local en cada redeploy.
function getBucket() {
  if (bucket) return bucket;
  if (mongoReady && mongo && MongoMod) {
    bucket = new MongoMod.GridFSBucket(mongo.db(), { bucketName: 'fotos' });
  }
  return bucket;
}

if (!fs.existsSync(fotosDir)) fs.mkdirSync(fotosDir, { recursive: true });

const EMPTY = { usuarios: [], tareas: [], asignaciones: [], recompensas: [], canjes: [], insignias: [], logros: [], castigos: [], retos: [], catalogos: [], meta: [] };
const BOXES = Object.keys(EMPTY);
let db = EMPTY;
let familyStore;
let legacyFamilyId;
let needsFamilyFileMigration = false;
if (fs.existsSync(dataFile)) {
  try {
    const stored = JSON.parse(fs.readFileSync(dataFile, 'utf8'));
    if (stored && stored.familyStoreVersion === 1 && Array.isArray(stored.families)) {
      familyStore = new FamilyStore(
        stored.families,
        Array.isArray(stored.pendingAccounts) ? stored.pendingAccounts : [],
      );
      const activeFamilies = familyStore.list().filter((family) => !family.deleted);
      const legacy = activeFamilies.find((family) => family.isLegacy) ||
        activeFamilies[0];
      if (legacy) {
        legacyFamilyId = legacy.id;
        db = legacy.data;
      } else {
        legacyFamilyId = null;
        db = EMPTY;
      }
    } else {
      db = Object.assign({}, EMPTY, stored);
      needsFamilyFileMigration = true;
    }
  } catch (e) {
    console.log('No se pudo leer la base local:', e.message);
  }
}
if (!familyStore) {
  const legacy = migrateLegacyDatabase(db);
  familyStore = new FamilyStore([legacy]);
  legacyFamilyId = legacy.id;
  needsFamilyFileMigration = true;
}

async function saveFamilyStore() {
  if (!familyStore) throw new Error('El almacén de familias no está inicializado.');
  if (needsFamilyFileMigration && fs.existsSync(dataFile)) {
    const backupPath = `${dataFile}.pre-family-migration.bak`;
    if (!fs.existsSync(backupPath)) fs.copyFileSync(dataFile, backupPath);
  }
  const families = familyStore.list();
  const pendingAccounts = familyStore.listPendingAccounts();
  fs.writeFileSync(
    dataFile,
    JSON.stringify({ familyStoreVersion: 1, families, pendingAccounts }),
  );
  needsFamilyFileMigration = false;
  if (mongoReady && mongo) {
    const collection = mongo.db().collection('families');
    await Promise.all(
      families.map((family) =>
        collection.replaceOne(
          { _id: family.id },
          { ...family, _id: family.id },
          { upsert: true },
        ),
      ),
    );
    await mongo
      .db()
      .collection('pending_accounts')
      .replaceOne(
        { _id: 'accounts' },
        { _id: 'accounts', accounts: pendingAccounts },
        { upsert: true },
      );
  }
}

function saveDb() {
  const legacy = familyStore?.getById(legacyFamilyId);
  if (legacy) legacy.data = db;
  saveFamilyStore().catch((e) => console.log('family save err', e.message));
}

function setLegacyDatabase(value) {
  db = value;
  const legacy = familyStore?.getById(legacyFamilyId);
  if (legacy) legacy.data = value;
}
async function initMongo() {
  if (!MONGODB_URI) return;
  try {
    const mod = await import('mongodb');
    MongoMod = mod;
    mongo = new MongoMod.MongoClient(MONGODB_URI, { serverSelectionTimeoutMS: 8000 });
    await mongo.connect();
    mongoReady = true;
    console.log('DB en la nube (MongoDB) conectada');
    const familyDocs = await mongo.db().collection('families').find({}).toArray();
    const pendingDoc = await mongo
      .db()
      .collection('pending_accounts')
      .findOne({ _id: 'accounts' });
    const pendingAccounts = Array.isArray(pendingDoc?.accounts)
      ? pendingDoc.accounts
      : [];
    if (familyDocs.length > 0) {
      familyStore = new FamilyStore(
        familyDocs.map(({ _id, ...family }) => family),
        pendingAccounts,
      );
      const activeFamilies = familyStore.list().filter((family) => !family.deleted);
      const legacy = activeFamilies.find((family) => family.isLegacy) ||
        activeFamilies[0];
      legacyFamilyId = legacy?.id || null;
      db = legacy?.data || EMPTY;
      return;
    }

    const doc = await mongo.db().collection('db').findOne({ _id: 'hogarquest' });
    if (doc && doc.data) {
      try {
        const remoto = Object.assign({}, EMPTY, JSON.parse(doc.data));
        db = mergeIncoming(remoto, db);
        const legacy = migrateLegacyDatabase(db);
        familyStore = new FamilyStore([legacy], pendingAccounts);
        legacyFamilyId = legacy.id;
        await saveFamilyStore();
        console.log('Datos restaurados desde la nube (' + remoto.usuarios.length + ' usuarios)');
      } catch (e) { console.log('mongo load parse err', e); }
    } else {
      familyStore = new FamilyStore(familyStore.list(), pendingAccounts);
      await saveFamilyStore();
    }
  } catch (e) {
    console.log('Sin MongoDB, sigo con archivo local:', e.message);
  }
}

// --- FIREBASE (push FCM) -------------------------------------------------
let admin = null;
let lastFirebaseError = null;

// Parsea JSON tolerando saltos de línea reales: como whitespace son válidos,
// y dentro de strings (p.ej. private_key) se escapan a \n.
function parseCred(creds) {
  const s = String(creds || '').trim();
  try { return JSON.parse(s); } catch (_) {}
  try {
    const fixed = s.replace(/"(?:\\.|[^"\\])*"/g, (m) => m.replace(/\n/g, '\\n'));
    return JSON.parse(fixed);
  } catch (_) { return null; }
}
async function _leerCredencialFirebase() {
  const fuentes = [];
  if (process.env.FIREBASE_CREDENTIALS_FILE) {
    fuentes.push(() => { try { return fs.readFileSync(process.env.FIREBASE_CREDENTIALS_FILE, 'utf8'); } catch (_) { return null; } });
  }
  if (process.env.FIREBASE_CREDENTIALS) fuentes.push(() => process.env.FIREBASE_CREDENTIALS);
  if (process.env.FIREBASE_CREDENTIALS_B64) fuentes.push(() => process.env.FIREBASE_CREDENTIALS_B64);
  fuentes.push(() => { try { return fs.readFileSync(path.join(__dirname, 'firebase-credentials.json'), 'utf8'); } catch (_) { return null; } });
  if (mongoReady && mongo) {
    try {
      const doc = await mongo.db().collection('config').findOne({ _id: 'firebaseCreds' });
      if (doc && doc.json) fuentes.push(() => doc.json);
    } catch (_) {}
  }
  for (const f of fuentes) {
    const c = f();
    if (!c) continue;
    let obj = parseCred(c);
    if (!obj) {
      try { obj = parseCred(Buffer.from(c.trim(), 'base64').toString('utf8')); } catch (_) {}
    }
    // Solo aceptamos una credencial completa de cuenta de servicio.
    if (obj && obj.project_id && obj.private_key && obj.client_email) return obj;
  }
  return null;
}
async function initFirebase() {
  if (admin) return; // ya inicializado
  const obj = await _leerCredencialFirebase();
  if (!obj) {
    console.log('Sin FIREBASE_CREDENTIALS valido: push FCM desactivado');
    return;
  }
  try {
    admin = require('firebase-admin');
    admin.initializeApp({ credential: admin.credential.cert(obj) });
    console.log('Firebase Admin inicializado (push listo)');
  } catch (e) {
    lastFirebaseError = e && e.message;
    console.log('Firebase init err:', lastFirebaseError);
  }
}

function responderJson(res, status, value) {
  res.writeHead(status, {
    'Content-Type': 'application/json',
    'Access-Control-Allow-Origin': '*',
  });
  res.end(JSON.stringify(value));
}

function requiereSecretoSesion(res) {
  if (SESSION_SECRET && SESSION_SECRET.length >= 32) return false;
  responderJson(res, 503, {
    ok: false,
    error: 'La autenticación del servidor no está configurada.',
  });
  return true;
}

function leerJson(req, limite = 1024 * 1024) {
  return new Promise((resolve, reject) => {
    let body = '';
    let size = 0;
    req.on('data', (chunk) => {
      size += chunk.length;
      if (size > limite) {
        reject(new RangeError('La solicitud es demasiado grande.'));
        req.destroy();
        return;
      }
      body += chunk;
    });
    req.on('end', () => {
      try {
        resolve(body ? JSON.parse(body) : {});
      } catch (error) {
        reject(new SyntaxError('El cuerpo JSON no es válido.'));
      }
    });
    req.on('error', reject);
  });
}

function hashPassword(password, salt) {
  return crypto
    .createHash('sha256')
    .update(`${salt || ''}::${password || ''}`)
    .digest('hex');
}

function hashNewPassword(password, salt) {
  return crypto.scryptSync(password, salt, 64).toString('hex');
}

function verificarPassword(user, password) {
  let actual;
  if (user.password_algorithm === 'scrypt') {
    actual = hashNewPassword(password, user.salt || '');
  } else {
    actual = hashPassword(password, user.salt);
  }
  const expected = String(user.password || '');
  const actualBytes = Buffer.from(actual, 'utf8');
  const expectedBytes = Buffer.from(expected, 'utf8');
  if (
    actualBytes.length === expectedBytes.length &&
    crypto.timingSafeEqual(actualBytes, expectedBytes)
  ) {
    return true;
  }
  if (
    !user.salt &&
    !user.password_algorithm &&
    !/^[a-f0-9]{64}$/i.test(expected)
  ) {
    const plainBytes = Buffer.from(password, 'utf8');
    const legacyBytes = Buffer.from(expected, 'utf8');
    return plainBytes.length === legacyBytes.length &&
      crypto.timingSafeEqual(plainBytes, legacyBytes);
  }
  return false;
}

function uidLocal(familyId, userId) {
  const suffix = crypto
    .createHash('sha256')
    .update(`${familyId}:${userId}`)
    .digest('hex')
    .slice(0, 40);
  return `hq_${suffix}`;
}

function crearSesion(family, member, uid = member.uid) {
  if (!SESSION_SECRET || SESSION_SECRET.length < 32) {
    throw new Error('Falta configurar SESSION_SECRET en el servidor.');
  }
  return createSessionToken(
    {
      uid,
      familyId: family.id,
      userId: member.userId,
      role: member.role,
    },
    SESSION_SECRET,
  );
}

function resolverSesion(req, { permitirPendiente = false } = {}) {
  if (!SESSION_SECRET || SESSION_SECRET.length < 32) {
    return { error: 'auth_not_configured', status: 503 };
  }
  const header = String(req.headers.authorization || '');
  const match = /^Bearer\s+(.+)$/i.exec(header);
  const session = match && verifySessionToken(match[1], SESSION_SECRET);
  if (!session) return { error: 'unauthorized', status: 401 };
  const family = familyStore.getById(session.familyId);
  if (family?.deleted) {
    return { error: 'account_deleted', status: 410, accountDeleted: true };
  }
  if (!family) return { error: 'unauthorized', status: 401 };
  const member = family && familyStore.getMember(session.familyId, session.userId);
  if (member?.status === 'deleted') {
    return { error: 'account_deleted', status: 410, accountDeleted: true };
  }
  if (
    !family ||
    !member ||
    !(member.uids || []).includes(session.sub) ||
    member.role !== session.role
  ) {
    return { error: 'unauthorized', status: 401 };
  }
  if (member.status === 'pending') {
    if (!permitirPendiente) return { error: 'pending_approval', status: 403 };
  } else if (member.status !== 'approved') {
    if (member.status === 'deleted') {
      return { error: 'account_deleted', status: 410, accountDeleted: true };
    }
    return { error: 'inactive_member', status: 403 };
  }
  const user = family.data.usuarios.find((entry) => entry.id === member.userId);
  if (!user || (user.activo === 0 && member.status !== 'pending')) {
    return { error: 'inactive_member', status: 403 };
  }
  return { family, member, user, session };
}

async function verificarFirebaseIdToken(idToken) {
  if (!admin) await initFirebase();
  if (!admin) throw new Error('Firebase Admin no está configurado en el servidor.');
  const identity = await admin.auth().verifyIdToken(String(idToken || ''));
  const provider = identity.firebase?.sign_in_provider;
  if (provider === 'google.com' && identity.email_verified !== true) {
    throw new Error('Se requiere una cuenta de Google verificada.');
  }
  if (provider !== 'google.com' && provider !== 'password') {
    throw new Error('Se requiere una sesión de Firebase válida.');
  }
  return identity;
}

async function verificarGoogleIdToken(idToken) {
  const identity = await verificarFirebaseIdToken(idToken);
  if (identity.firebase?.sign_in_provider !== 'google.com') {
    throw new Error('Se requiere una sesión de Google verificada.');
  }
  return identity;
}

function usuarioPublico(user) {
  const result = { ...user };
  delete result.password;
  delete result.salt;
  delete result.password_algorithm;
  return result;
}

// Los ids internos se repiten entre hogares: toda clave de notificación incluye la familia.
function claveMiembro(familyId, userId) {
  return `${familyId}:${userId}`;
}

const _memTokens = new Map();
async function guardarToken(familyId, userId, token) {
  if (mongoReady && mongo) {
    await mongo.db().collection('deviceTokens').updateOne(
      { familyId, userId, token },
      { $set: { familyId, userId, token, updated_at: Date.now() } },
      { upsert: true }
    );
    return;
  }
  const key = claveMiembro(familyId, userId);
  if (!_memTokens.has(key)) _memTokens.set(key, new Set());
  _memTokens.get(key).add(token);
}
async function quitarToken(familyId, userId, token) {
  if (mongoReady && mongo) {
    await mongo.db().collection('deviceTokens').deleteOne({ familyId, userId, token });
    return;
  }
  _memTokens.get(claveMiembro(familyId, userId))?.delete(token);
}
async function tokensDe(familyId, userId) {
  if (mongoReady && mongo) {
    const docs = await mongo.db().collection('deviceTokens')
      .find({ familyId, userId }).toArray();
    return docs.map((d) => d.token);
  }
  return Array.from(_memTokens.get(claveMiembro(familyId, userId)) || []);
}
async function enviarPush(familyId, userId, title, body, data, notificationId) {
  if (!admin) return { ok: false, reason: 'no-admin' };
  const tokens = await tokensDe(familyId, userId);
  if (tokens.length === 0) return { ok: false, reason: 'no-tokens' };
  const messageData = { ...(data || {}) };
  if (notificationId) messageData.notificationId = notificationId;
  try {
    const resp = await admin.messaging().sendEachForMulticast({
      tokens,
      notification: { title, body },
      data: messageData,
    });
    if (resp.failureCount > 0) {
      const invalidos = [];
      resp.responses.forEach((r, i) => {
        if (!r.success) {
          const err = r.error && r.error.code;
          if (err === 'messaging/registration-token-not-registered' ||
              err === 'messaging/invalid-registration-token') {
            invalidos.push(tokens[i]);
          }
        }
      });
      for (const t of invalidos) await quitarToken(familyId, userId, t);
    }
    return {
      ok: resp.successCount > 0,
      sent: resp.successCount,
      failed: resp.failureCount,
    };
  } catch (e) {
    return { ok: false, error: String(e) };
  }
}

// --- RECORDATORIOS DIARIOS (push desde el server) -------------------------
// Cada usuario configura una hora local (minutos del día) y su offset UTC.
// El server envía el push cuando en su hora local coinciden esos minutos.
const _recordatorios = new Map();
async function guardarRecordatorio(familyId, userId, minutos, offset) {
  const key = claveMiembro(familyId, userId);
  _recordatorios.set(key, {
    familyId,
    userId,
    minutos: Number(minutos),
    offset: Number(offset || 0),
    localDate: null,
  });
  if (mongoReady && mongo) {
    await mongo.db().collection('reminders').updateOne(
      { _id: key },
      { $set: { familyId, userId, minutos: Number(minutos), offset: Number(offset || 0) } },
      { upsert: true }
    ).catch(() => {});
  }
}
async function quitarRecordatorio(familyId, userId) {
  const key = claveMiembro(familyId, userId);
  _recordatorios.delete(key);
  if (mongoReady && mongo) {
    await mongo.db().collection('reminders').deleteOne({ _id: key }).catch(() => {});
  }
}
async function cargarRecordatorios() {
  if (!mongoReady || !mongo) return;
  try {
    const docs = await mongo.db().collection('reminders').find({}).toArray();
    for (const d of docs) {
      if (!d.familyId || d.userId == null) continue;
      _recordatorios.set(claveMiembro(d.familyId, d.userId), {
        familyId: d.familyId,
        userId: d.userId,
        minutos: Number(d.minutos),
        offset: Number(d.offset || 0),
        localDate: null,
      });
    }
    console.log('Recordatorios diarios cargados (' + _recordatorios.size + ')');
  } catch (_) {}
}

function _contarAsignaciones(userId, esAdmin, familyData) {
  const asig = Array.isArray(familyData.asignaciones) ? familyData.asignaciones : [];
  if (esAdmin) {
    return asig.filter((a) => a.completada === 1 && a.aprobada !== 1).length;
  }
  return asig.filter((a) => a.usuario_id === userId && a.completada !== 1 && a.castigada !== 1).length;
}

function iniciarRecordatorios() {
  setInterval(() => {
    if (!admin || _recordatorios.size === 0) return;
    const ahora = Date.now();
    for (const [, cfg] of _recordatorios) {
      const local = new Date(ahora + (cfg.offset || 0) * 60000);
      const minutoDelDia = local.getHours() * 60 + local.getMinutes();
      if (minutoDelDia !== cfg.minutos) continue;
      const family = familyStore.getById(cfg.familyId);
      if (!family) continue;
      const hoy = local.getFullYear() + '-' + (local.getMonth() + 1) + '-' + local.getDate();
      if (cfg.localDate === hoy) continue;
      cfg.localDate = hoy;
      const u = (Array.isArray(family.data.usuarios) ? family.data.usuarios : [])
        .find((x) => x.id === cfg.userId);
      const esAdmin = !!(u && u.rol === 'admin');
      const n = _contarAsignaciones(cfg.userId, esAdmin, family.data);
      if (n === 0) continue;
      if (esAdmin) {
        enviarPush(cfg.familyId, cfg.userId, 'HogarQuest: tareas por revisar',
          'Tienes ' + n + ' tarea' + (n === 1 ? '' : 's') + ' completada' + (n === 1 ? '' : 's') + ' por aprobar.');
      } else {
        enviarPush(cfg.familyId, cfg.userId, 'HogarQuest: tus tareas de hoy',
          'Tienes ' + n + ' tarea' + (n === 1 ? '' : 's') + ' pendiente' + (n === 1 ? '' : 's') + '. ¡Complétalas para ganar puntos!');
      }
    }
  }, 60000);
}

// --- MERGE DE CONFLICTOS -------------------------------------------------
// Cada dispositivo guarda la base completa y la envía. En vez de reemplazar
// todo (que borraría los cambios de otro celular), se fusiona registro por
// registro: gana el que tenga `updated_at` más reciente. Para los borrados se
// usan "tombstones" (marca de borrado con su hora), así no reaparecen.
function idKey(rec, byK) {
  if (!rec) return 'nil';
  if (byK) return 'k:' + (rec.k != null ? rec.k : '');
  const id = rec.id;
  return 'id:' + (id == null ? '__noid__' : id);
}
function ts(rec) { return (rec && rec.updated_at) || 0; }

function mergeBox(listaA, listaB, byK) {
  const res = new Map();
  for (const r of (listaA || [])) res.set(idKey(r, byK), r);
  for (const r of (listaB || [])) {
    const k = idKey(r, byK);
    const old = res.get(k);
    if (!old || ts(r) > ts(old)) res.set(k, r);
  }
  return Array.from(res.values());
}

// Une las colecciones de un reto ganador con las del mismo registro del
// otro lado (el que perdió el LWW). Devuelve el ganador si no había nada
// nuevo, o un clono unido si se agregó contenido.
function unirReto(v, retosA, retosB) {
  if (!v || v.id == null) return v;
  const a = retosA.get(v.id);
  const b = retosB.get(v.id);
  const otro = a !== v ? a : b !== v ? b : null;
  if (!otro) return v;
  let cambio = false;
  const r = Object.assign({}, v);

  for (const campo of ['cumplidos', 'aprobados']) {
    const base = Array.isArray(v[campo]) ? v[campo] : [];
    const otroArr = Array.isArray(otro[campo]) ? otro[campo] : [];
    const faltan = otroArr.filter((x) => !base.includes(x));
    if (faltan.length) {
      r[campo] = base.concat(faltan);
      cambio = true;
    }
  }

  for (const campo of ['marcas', 'robados']) {
    const base =
      v[campo] && typeof v[campo] === 'object' && !Array.isArray(v[campo])
        ? Object.assign({}, v[campo])
        : {};
    const otroMap =
      otro[campo] && typeof otro[campo] === 'object' && !Array.isArray(otro[campo])
        ? otro[campo]
        : {};
    let crecio = false;
    for (const k of Object.keys(otroMap)) {
      if (!(k in base)) {
        base[k] = otroMap[k];
        crecio = true;
      } else if (campo === 'marcas') {
        // Misma marca en dos dispositivos: queda la más antigua (quien
        // realmente fue el primero).
        const ta = Number(base[k]);
        const tb = Number(otroMap[k]);
        if (Number.isFinite(ta) && Number.isFinite(tb) && tb < ta) {
          base[k] = otroMap[k];
          crecio = true;
        }
      }
    }
    if (crecio) {
      r[campo] = base;
      cambio = true;
    }
  }

  // Reto finalizado con carreras unidas: el ganador es la marca más antigua
  // (el pago ya ocurrió en cada dispositivo; aquí solo se afina quién se
  // muestra).
  if (Number(r.finalizado) === 1 && r.marcas && typeof r.marcas === 'object') {
    let mejor = null;
    let mejorTs = null;
    for (const k of Object.keys(r.marcas)) {
      const uid = Number(k);
      const tsM = Number(r.marcas[k]);
      if (!Number.isFinite(uid) || !Number.isFinite(tsM)) continue;
      if (mejorTs === null || tsM < mejorTs) {
        mejorTs = tsM;
        mejor = uid;
      }
    }
    if (mejor !== null && r.ganador !== mejor) {
      r.ganador = mejor;
      cambio = true;
    }
  }

  return cambio ? r : v;
}

function mergeIncoming(inc, base = db) {
  const out = Object.assign({}, EMPTY);
  for (const box of BOXES) {
    out[box] = mergeBox(
      base[box] || [],
      (inc && inc[box]) || [],
      box === 'meta',
    );
  }

  // Guarda de credenciales: el servidor es la autoridad del par
  // password+salt. Un empuje solo puede cambiar ese par si:
  //  1) trae password y salt COMPLETOS (nunca se mezcla una mitad con la
  //     otra: eso producía hashes inválidos y bloqueaba el login), y
  //  2) trae un marcador de reset (password_updated_at) más reciente que el
  //     guardado: es el flujo legítimo de "restablecer contraseña".
  // Todo lo demás (app vieja que re-hashea al iniciar sesión, formularios
  // que mandan texto plano, duplicados de hash, par vacío...) se RECHAZA y
  // el servidor conserva su par. Sin esta guarda, un solo dispositivo con
  // código viejo volvía a romper el login de la cuenta en TODOS lados.
  const existentes = new Map();
  for (const u of (base.usuarios || [])) {
    if (u && u.id != null) existentes.set(u.id, u);
  }
  const vacio = (v) => v == null || v === '';
  if (out.usuarios) {
    out.usuarios = out.usuarios.map((u) => {
      if (!u || u.id == null) return u;
      const e = existentes.get(u.id);
      if (!e) return u; // usuario nuevo: entra tal cual
      const mismoPw = (u.password || '') === (e.password || '');
      const mismoSalt = (u.salt || '') === (e.salt || '');
      if (mismoPw && mismoSalt) return u;
      const marcaI = Number(u.password_updated_at) || 0;
      const marcaS = Number(e.password_updated_at) || 0;
      if (!vacio(u.password) && !vacio(u.salt) && marcaI > marcaS) return u;
      const c = Object.assign({}, u);
      if (!vacio(e.password)) c.password = e.password;
      else delete c.password;
      if (!vacio(e.salt)) c.salt = e.salt;
      else delete c.salt;
      if (!vacio(e.password_updated_at)) c.password_updated_at = e.password_updated_at;
      else delete c.password_updated_at;
      return c;
    });
  }

  // Retos: además del LWW por registro, unir las colecciones de carrera
  // (cumplidos/aprobados/marcas/robados) del registro perdedor: si dos
  // hijos marcan o roban casi a la vez desde dispositivos distintos, la
  // última escritura no debe borrar la otra. El pago lo hace la app; aquí
  // solo no se pierden marcas. `updated_at` NO cambia (no re-sellar) para
  // no alterar la semántica LWW ni los tombstones.
  if (Array.isArray(out.retos)) {
    const retosA = new Map();
    for (const r of (Array.isArray(base.retos) ? base.retos : [])) {
      if (r && r.id != null) retosA.set(r.id, r);
    }
    const retosB = new Map();
    for (const r of (inc && Array.isArray(inc.retos) ? inc.retos : [])) {
      if (r && r.id != null) retosB.set(r.id, r);
    }
    out.retos = out.retos.map((v) => unirReto(v, retosA, retosB));
  }

  // Unir tombstones de ambos lados (el más reciente por registro gana).
  const del = new Map();
  const todos = (Array.isArray(base.deleted) ? base.deleted : [])
    .concat(Array.isArray(inc.deleted) ? inc.deleted : []);
  for (const d of todos) {
    if (!d || d.box == null || d.k == null) continue;
    const key = d.box + '|' + d.k;
    const old = del.get(key);
    if (!old || ts(d) > ts(old)) del.set(key, d);
  }
  out.deleted = Array.from(del.values());

  // Aplicar tombstones: un registro borrado con marca más reciente que su
  // `updated_at` no debe resucitar.
  for (const box of BOXES) {
    const byK = box === 'meta';
    out[box] = out[box].filter((r) => {
      const d = del.get(box + '|' + idKey(r, byK));
      return !(d && (d.permanent === true || ts(d) > ts(r)));
    });
  }
  return out;
}

function mergeFamilyData(family, incoming, actor) {
  const base = family.data;
  const merged = mergeIncoming(incoming, base);
  const baseUsers = new Map(
    (base.usuarios || []).map((user) => [user.id, user]),
  );
  const mergedUsers = new Map();
  if (actor.role === 'admin') {
    const activeAdmins = family.members.filter(
      (member) => member.role === 'admin' && member.status !== 'inactive',
    ).length;
    const newAdmins = (merged.usuarios || []).filter(
      (candidate) =>
        candidate &&
        candidate.id != null &&
        !baseUsers.has(candidate.id) &&
        candidate.rol === 'admin',
    ).length;
    if (newAdmins > 0 && activeAdmins + newAdmins > 2) {
      throw new Error('El hogar ya tiene el máximo de dos administradores.');
    }
  }
  for (const candidate of merged.usuarios || []) {
    if (!candidate || candidate.id == null) continue;
    const existing = baseUsers.get(candidate.id);
    if (existing) {
      const isAdmin = actor.role === 'admin';
      const isSelf = candidate.id === actor.userId;
      if (!isAdmin && !isSelf) {
        mergedUsers.set(candidate.id, existing);
        continue;
      }
      const member = family.members.find((entry) => entry.userId === candidate.id);
      if (!member) continue;
      const protectedUser = {
        ...candidate,
        rol: member.role,
        activo: member.status === 'approved' ? 1 : 0,
        approval_status: member.status,
      };
      const passwordWasUpdated =
        isAdmin &&
        Number(candidate.password_updated_at || 0) >
          Number(existing.password_updated_at || 0) &&
        !(
          candidate.password == null ||
          candidate.password === '' ||
          candidate.salt == null ||
          candidate.salt === ''
        );
      for (const field of [
        'password',
        'salt',
        'password_algorithm',
        'password_updated_at',
      ]) {
        if (field === 'password_algorithm') {
          if (passwordWasUpdated) {
            protectedUser.password_algorithm =
              candidate.password_algorithm || 'sha256';
          } else if (existing[field] == null) {
            delete protectedUser[field];
          } else {
            protectedUser[field] = existing[field];
          }
          continue;
        }
        if (!passwordWasUpdated) {
          if (existing[field] == null) delete protectedUser[field];
          else protectedUser[field] = existing[field];
        }
      }
      mergedUsers.set(candidate.id, protectedUser);
      continue;
    }

    if (actor.role !== 'admin') continue;
    const deletedMember = familyStore.getMember(family.id, candidate.id);
    if (deletedMember?.status === 'deleted') continue;
    const requestedRole = candidate.rol === 'admin' ? 'admin' : 'integrante';
    const member = familyStore.addMember({
      familyId: family.id,
      createdBy: actor.userId,
      userId: candidate.id,
      role: requestedRole,
    });
    const created = {
      ...candidate,
      rol: member.role,
      activo: 1,
      approval_status: 'approved',
    };
    mergedUsers.set(candidate.id, created);
  }

  for (const [userId, existing] of baseUsers) {
    if (mergedUsers.has(userId)) continue;
    const member = family.members.find((entry) => entry.userId === userId);
    if (actor.role !== 'admin' || member?.role === 'admin' || userId === actor.userId) {
      mergedUsers.set(userId, existing);
      continue;
    }
    if (member) member.status = 'inactive';
  }
  merged.usuarios = Array.from(mergedUsers.values());
  family.data = merged;
  return merged;
}

const clients = new Set();
const eventTickets = new Map();
const accountDeletions = new Set();
function broadcast(familyId) {
  const msg = 'data: change\n\n';
  for (const client of clients) {
    if (client.familyId !== familyId) continue;
    try { client.res.write(msg); } catch (_) {}
  }
}

function photoNamesInData(data, excludedUserIds = new Set()) {
  const names = new Set();
  const add = (value) => {
    if (typeof value !== 'string' || !value) return;
    let pathname;
    try {
      pathname = new URL(value, 'http://hogarquest.local').pathname;
    } catch (_) {
      return;
    }
    if (!pathname.startsWith('/fotos/')) return;
    const name = path.basename(pathname);
    if (name && name !== '.' && name !== path.sep) names.add(name);
  };
  for (const user of data.usuarios || []) {
    if (!excludedUserIds.has(Number(user.id))) add(user.foto);
  }
  for (const reward of data.recompensas || []) add(reward.foto);
  return names;
}

async function deleteStoredPhoto(name) {
  if (mongoReady && mongo) {
    const imageBucket = getBucket();
    if (!imageBucket) throw new Error('El almacenamiento de fotos no está disponible.');
    const query = /^[0-9a-f]{24}$/i.test(name)
      ? { $or: [{ _id: MongoMod.ObjectId.createFromHexString(name) }, { filename: name }] }
      : { filename: name };
    const files = await imageBucket.find(query).toArray();
    for (const file of files) await imageBucket.delete(file._id);
    return;
  }
  const filePath = path.join(fotosDir, name);
  try {
    await fs.promises.unlink(filePath);
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }
}

async function deleteFirebaseIdentities(members) {
  const uids = Array.from(new Set(members.flatMap((member) => [
    ...(member.uids || []),
    ...(member.uid ? [member.uid] : []),
  ]))).filter(
    (uid) =>
      typeof uid === 'string' &&
      uid &&
      !/^hq_[a-f0-9]{40}$/i.test(uid),
  );
  if (uids.length === 0) return;
  if (!admin) await initFirebase();
  if (!admin) {
    const error = new Error('Firebase Admin no está disponible para eliminar las cuentas.');
    error.code = 'firebase_admin_unavailable';
    throw error;
  }
  for (const uid of uids) {
    try {
      await admin.auth().deleteUser(uid);
    } catch (error) {
      if (error.code !== 'auth/user-not-found') throw error;
    }
  }
}

async function deleteMemberSidecars(familyId, userIds, wholeFamily = false) {
  if (mongoReady && mongo) {
    const filter = wholeFamily
      ? { familyId }
      : { familyId, userId: { $in: userIds } };
    await Promise.all([
      mongo.db().collection('deviceTokens').deleteMany(filter),
      mongo.db().collection('reminders').deleteMany(filter),
    ]);
    return;
  }
  if (wholeFamily) {
    const prefix = `${familyId}:`;
    for (const key of _memTokens.keys()) {
      if (key.startsWith(prefix)) _memTokens.delete(key);
    }
    for (const key of _recordatorios.keys()) {
      if (key.startsWith(prefix)) _recordatorios.delete(key);
    }
    return;
  }
  for (const userId of userIds) {
    _memTokens.delete(claveMiembro(familyId, userId));
    _recordatorios.delete(claveMiembro(familyId, userId));
  }
}

async function deleteLegacyDatabaseSnapshot() {
  if (mongoReady && mongo) {
    await mongo.db().collection('db').deleteOne({ _id: 'hogarquest' });
  }
  try {
    await fs.promises.unlink(`${dataFile}.pre-family-migration.bak`);
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }
}

function closeMemberStreams(familyId, userIds) {
  const targets = new Set(userIds.map(Number));
  for (const [ticket, entry] of eventTickets) {
    if (entry.familyId === familyId && targets.has(Number(entry.userId))) {
      eventTickets.delete(ticket);
    }
  }
  for (const client of clients) {
    if (client.familyId !== familyId || !targets.has(Number(client.userId))) continue;
    clients.delete(client);
    try { client.res.end(); } catch (_) {}
  }
}

function closeFamilyStreams(familyId) {
  for (const [ticket, entry] of eventTickets) {
    if (entry.familyId === familyId) eventTickets.delete(ticket);
  }
  for (const client of clients) {
    if (client.familyId !== familyId) continue;
    clients.delete(client);
    try { client.res.end(); } catch (_) {}
  }
}

const server = http.createServer((req, res) => {
  const url = req.url.split('?')[0];

  // CORS: permite que la web (GitHub Pages) y las apps llamen a la API
  // desde un origen distinto al del servidor.
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, authorization');
  if (req.method === 'OPTIONS') {
    res.writeHead(204);
    res.end();
    return;
  }

  if (url === '/health') {
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ ok: true, up: true }));
    return;
  }

  if (url === '/api/events/ticket' && req.method === 'POST') {
    const auth = resolverSesion(req);
    if (auth.error) {
      responderJson(res, auth.status, { ok: false, error: auth.error });
      return;
    }
    const now = Date.now();
    for (const [ticket, value] of eventTickets) {
      if (value.expiresAt <= now) eventTickets.delete(ticket);
    }
    const ticket = crypto.randomBytes(24).toString('base64url');
    eventTickets.set(ticket, {
      familyId: auth.family.id,
      userId: auth.member.userId,
      expiresAt: now + 60_000,
    });
    responderJson(res, 200, { ok: true, ticket });
    return;
  }

  if (url === '/api/events') {
    let familyId;
    let userId;
    const auth = resolverSesion(req);
    if (!auth.error) {
      familyId = auth.family.id;
      userId = auth.member.userId;
    } else {
      const requestUrl = new URL(req.url, 'http://localhost');
      const ticket = requestUrl.searchParams.get('ticket');
      const entry = ticket && eventTickets.get(ticket);
      if (!entry || entry.expiresAt <= Date.now()) {
        if (ticket) eventTickets.delete(ticket);
        responderJson(res, 401, { ok: false, error: 'unauthorized' });
        return;
      }
      eventTickets.delete(ticket);
      familyId = entry.familyId;
      userId = entry.userId;
    }
    res.writeHead(200, {
      'Content-Type': 'text/event-stream',
      'Cache-Control': 'no-cache',
      Connection: 'keep-alive',
      'Access-Control-Allow-Origin': '*',
    });
    res.write('retry: 2000\n\n');
    const client = { res, familyId, userId };
    clients.add(client);
    req.on('close', () => clients.delete(client));
    return;
  }

  if (url === '/api/upload' && req.method === 'POST') {
    const auth = resolverSesion(req);
    if (auth.error) {
      responderJson(res, auth.status, { ok: false, error: auth.error });
      return;
    }
    let chunks = [];
    let size = 0;
    req.on('data', (c) => {
      chunks.push(c);
      size += c.length;
      if (size > 8 * 1024 * 1024) req.destroy(); // máx 8 MB
    });
    req.on('end', () => {
      try {
        const mime = req.headers['content-type'] || 'image/jpeg';
        const ext = mime.includes('png') ? 'png' : 'jpg';
        const name = Date.now() + '-' + Math.random().toString(36).slice(2, 8) + '.' + ext;
        const buf = Buffer.concat(chunks);
        const b = getBucket();
        if (b) {
          // Con MongoDB: la foto se guarda en GridFS, dura a través de los
          // redespliegues de Render (el disco local es efímero).
          const up = b.openUploadStream(name, { contentType: mime });
          up.on('error', (e) => {
            try {
              res.writeHead(400, { 'Content-Type': 'application/json' });
              res.end(JSON.stringify({ ok: false, error: String(e) }));
            } catch (_) {}
          });
          up.on('finish', () => {
            const idHex = up.id.toHexString();
            res.writeHead(200, { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*' });
            res.end(JSON.stringify({ ok: true, url: '/fotos/' + idHex }));
          });
          up.end(buf);
          return;
        }
        fs.writeFileSync(path.join(fotosDir, name), buf);
        res.writeHead(200, { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*' });
        res.end(JSON.stringify({ ok: true, url: '/fotos/' + name }));
      } catch (e) {
        res.writeHead(400, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ ok: false, error: String(e) }));
      }
    });
    return;
  }

  // Fotos de perfil: se sirven desde GridFS (MongoDB) si está disponible,
  // con respaldo en el archivo local cuando no hay conexión a Mongo.
  if (url.startsWith('/fotos/')) {
    const name = path.basename(url).toLowerCase();
    const b = getBucket();
    const esObjectId = /^[0-9a-f]{24}$/.test(name);
    if (b && esObjectId) {
      (async () => {
        try {
          const files = await b.find({ _id: MongoMod.ObjectId.createFromHexString(name) }).toArray();
          if (files.length === 0) {
            res.writeHead(404); res.end('Not found'); return;
          }
          const dl = b.openDownloadStream(files[0]._id);
          res.writeHead(200, { 'Content-Type': files[0].contentType || 'image/jpeg' });
          dl.on('error', () => { try { res.destroy(); } catch (_) {} });
          dl.pipe(res);
        } catch (e) {
          res.writeHead(500, { 'Content-Type': 'text/plain' });
          res.end('error');
        }
      })();
      return;
    }
    const f = path.join(fotosDir, name);
    fs.readFile(f, (err, data) => {
      if (err) { res.writeHead(404); res.end('Not found'); return; }
      res.writeHead(200, { 'Content-Type': 'image/jpeg' });
      res.end(data);
    });
    return;
  }

  if (url === '/api/login' && req.method === 'POST') {
    if (requiereSecretoSesion(res)) return;
    (async () => {
      try {
        const body = await leerJson(req);
        const nombre = String(body.usuario || '').trim().toLowerCase();
        const password = String(body.password || '');
        const familyCode = normalizeCode(body.familyCode);
        if (!nombre || nombre.length > 60 || !password || password.length > 128) {
          responderJson(res, 400, { ok: false, error: 'Datos de acceso no válidos.' });
          return;
        }
        const legacy = familyStore.getById(legacyFamilyId);
        const family = familyCode
          ? familyStore.getByCode(familyCode)
          : legacy;
        if (!family) {
          responderJson(res, 401, { ok: false, error: 'Código de familia no válido.' });
          return;
        }
        const user = family.data.usuarios.find(
          (entry) => String(entry.nombre || '').trim().toLowerCase() === nombre,
        );
        if (
          !user ||
          user.activo === 0 ||
          user.approval_status === 'pending' ||
          !verificarPassword(user, password)
        ) {
          responderJson(res, 401, {
            ok: false,
            error: 'Usuario, contraseña o aprobación pendientes.',
          });
          return;
        }
        if (
          !user.salt &&
          !user.password_algorithm &&
          !/^[a-f0-9]{64}$/i.test(String(user.password || ''))
        ) {
          user.salt = crypto.randomBytes(16).toString('hex');
          user.password = hashNewPassword(password, user.salt);
          user.password_algorithm = 'scrypt';
          user.password_updated_at = Date.now();
          user.updated_at = Date.now();
        }
        const member = familyStore.getMember(family.id, user.id);
        if (!member || member.status !== 'approved') {
          responderJson(res, 403, {
            ok: false,
            error: 'La cuenta todavía requiere aprobación del adulto.',
          });
          return;
        }
        const uid = uidLocal(family.id, user.id);
        familyStore.bindIdentity(family.id, user.id, uid);
        const sessionToken = crearSesion(family, member, uid);
        await saveFamilyStore();
        responderJson(res, 200, {
          ok: true,
          user: usuarioPublico({ ...user, rol: member.role }),
          sessionToken,
          familyCode: family.code,
        });
      } catch (error) {
        const status =
          !SESSION_SECRET || SESSION_SECRET.length < 32 ? 503 : 400;
        responderJson(res, status, {
          ok: false,
          error: status === 503
            ? 'La autenticación del servidor no está configurada.'
            : 'No se pudo completar el inicio de sesión.',
        });
      }
    })();
    return;
  }

  if (url === '/api/auth/register' && req.method === 'POST') {
    if (requiereSecretoSesion(res)) return;
    (async () => {
      try {
        const body = await leerJson(req);
        const identity = await verificarFirebaseIdToken(body.idToken);
        const nombre = String(body.userName || identity.name || '')
          .trim()
          .slice(0, 60);
        const rol = String(body.role || '');
        if (nombre.length < 2) {
          responderJson(res, 400, {
            ok: false,
            error: 'Escribe un nombre de usuario de al menos 2 caracteres.',
          });
          return;
        }
        if (rol !== 'admin' && rol !== 'integrante') {
          responderJson(res, 400, {
            ok: false,
            error: 'Selecciona un rol válido para la cuenta.',
          });
          return;
        }
        const account = familyStore.registerAccount({
          uid: identity.uid,
          name: nombre,
          role: rol,
        });
        await saveFamilyStore();
        responderJson(res, 201, {
          ok: true,
          status: 'setup_required',
          account: { nombre: account.nombre, rol: account.rol },
        });
      } catch (error) {
        const alreadyLinked =
          error.message === 'La cuenta ya pertenece a un hogar.' ||
          error.message === 'La cuenta ya fue registrada con otros datos.';
        responderJson(res, alreadyLinked ? 409 : 400, {
          ok: false,
          error: alreadyLinked
            ? error.message
            : 'No se pudo registrar la cuenta.',
        });
      }
    })();
    return;
  }

  if (url === '/api/auth/google/family' && req.method === 'POST') {
    if (requiereSecretoSesion(res)) return;
    (async () => {
      try {
        const body = await leerJson(req);
        const identity = await verificarFirebaseIdToken(body.idToken);
        const pendingAccount = familyStore.getPendingAccount(identity.uid);
        if (familyStore.getByUid(identity.uid)) {
          responderJson(res, 409, {
            ok: false,
            error: 'Esta cuenta ya está vinculada a un hogar.',
          });
          return;
        }
        if (pendingAccount && pendingAccount.rol !== 'admin') {
          responderJson(res, 403, {
            ok: false,
            error: 'Esta cuenta no tiene el rol de padre o madre.',
          });
          return;
        }
        const nombre = pendingAccount
          ? pendingAccount.nombre
          : String(body.userName || identity.name || '').trim().slice(0, 60);
        const familyName = String(body.familyName || '').trim().slice(0, 60);
        if (nombre.length < 2) {
          responderJson(res, 400, {
            ok: false,
            error: 'Escribe un nombre de usuario de al menos 2 caracteres.',
          });
          return;
        }
        const now = Date.now();
        const family = familyStore.createFamily({
          name: familyName,
          uid: identity.uid,
          adminUser: {
            nombre,
            avatar: '',
            foto: '',
            foto_local: '',
            edad: 0,
            nivel: 1,
            puntos: 0,
            puntos_totales: 0,
            racha: 0,
            password: '',
            salt: '',
            rol: 'admin',
            activo: 1,
            pin: '',
            created_at: now,
            updated_at: now,
          },
        });
        familyStore.removePendingAccount(identity.uid);
        await saveFamilyStore();
        const member = familyStore.getMember(family.id, 1);
        responderJson(res, 201, {
          ok: true,
          status: member.status,
          user: usuarioPublico(family.data.usuarios[0]),
          sessionToken: crearSesion(family, member, identity.uid),
          familyCode: family.code,
        });
      } catch (error) {
        const status = !SESSION_SECRET || SESSION_SECRET.length < 32 ? 503 : 400;
        responderJson(res, status, {
          ok: false,
          error: status === 503
            ? 'La autenticación del servidor no está configurada.'
            : 'No se pudo crear el hogar.',
        });
      }
    })();
    return;
  }

  if (url === '/api/auth/google/login' && req.method === 'POST') {
    if (requiereSecretoSesion(res)) return;
    (async () => {
      try {
        const body = await leerJson(req);
        const identity = await verificarFirebaseIdToken(body.idToken);
        const linked = familyStore.getByUid(identity.uid);
        if (!linked) {
          const pendingAccount = familyStore.getPendingAccount(identity.uid);
          if (pendingAccount) {
            responderJson(res, 200, {
              ok: true,
              status: 'setup_required',
              account: {
                nombre: pendingAccount.nombre,
                rol: pendingAccount.rol,
              },
            });
            return;
          }
          responderJson(res, 404, {
            ok: false,
            error: 'Esta cuenta aún no está vinculada a un integrante.',
          });
          return;
        }
        const { family, member } = linked;
        if (member.status !== 'approved') {
          responderJson(res, 403, {
            ok: false,
            status: member.status,
            error: 'La cuenta todavía requiere aprobación del adulto.',
          });
          return;
        }
        const user = family.data.usuarios.find((entry) => entry.id === member.userId);
        responderJson(res, 200, {
          ok: true,
          status: member.status,
          user: usuarioPublico({ ...user, rol: member.role }),
          sessionToken: crearSesion(family, member, identity.uid),
          familyCode: family.code,
        });
      } catch (error) {
        const status = !SESSION_SECRET || SESSION_SECRET.length < 32 ? 503 : 401;
        responderJson(res, status, {
          ok: false,
          error: status === 503
            ? 'La autenticación del servidor no está configurada.'
            : 'No se pudo validar la cuenta.',
        });
      }
    })();
    return;
  }

  if (url === '/api/auth/link-google' && req.method === 'POST') {
    const auth = resolverSesion(req);
    if (auth.error) {
      responderJson(res, auth.status, { ok: false, error: auth.error });
      return;
    }
    (async () => {
      try {
        const body = await leerJson(req);
        const identity = await verificarGoogleIdToken(body.idToken);
        familyStore.bindIdentity(
          auth.family.id,
          auth.member.userId,
          identity.uid,
        );
        await saveFamilyStore();
        responderJson(res, 200, { ok: true });
      } catch (error) {
        responderJson(res, 409, {
          ok: false,
          error: 'No se pudo vincular esa cuenta de Google.',
        });
      }
    })();
    return;
  }

  if (url === '/api/auth/invitations' && req.method === 'POST') {
    const auth = resolverSesion(req);
    if (auth.error) {
      responderJson(res, auth.status, { ok: false, error: auth.error });
      return;
    }
    if (auth.member.role !== 'admin') {
      responderJson(res, 403, { ok: false, error: 'Solo el adulto puede invitar.' });
      return;
    }
    (async () => {
      try {
        const code = familyStore.createInvitation({
          familyId: auth.family.id,
          createdBy: auth.member.userId,
          lifetimeMs: 7 * 24 * 60 * 60 * 1000,
        });
        await saveFamilyStore();
        responderJson(res, 201, { ok: true, invitationCode: code });
      } catch (error) {
        responderJson(res, 400, {
          ok: false,
          error: 'No se pudo crear la invitación.',
        });
      }
    })();
    return;
  }

  if (url === '/api/auth/join' && req.method === 'POST') {
    if (requiereSecretoSesion(res)) return;
    (async () => {
      try {
        const body = await leerJson(req);
        const idToken = String(body.idToken || '');
        let identity = null;
        if (idToken) identity = await verificarFirebaseIdToken(idToken);
        const pendingAccount = identity
          ? familyStore.getPendingAccount(identity.uid)
          : null;
        if (pendingAccount && pendingAccount.rol !== 'integrante') {
          responderJson(res, 403, {
            ok: false,
            error: 'Esta cuenta está registrada como padre o madre.',
          });
          return;
        }
        const nombre = pendingAccount
          ? pendingAccount.nombre
          : String(body.userName || '').trim().slice(0, 60);
        if (nombre.length < 2) {
          responderJson(res, 400, {
            ok: false,
            error: 'Escribe un nombre de usuario de al menos 2 caracteres.',
          });
          return;
        }
        const user = {
          nombre,
          avatar: '',
          foto: '',
          foto_local: '',
          edad: 0,
          nivel: 1,
          puntos: 0,
          puntos_totales: 0,
          racha: 0,
          password: '',
          salt: '',
          rol: 'integrante',
          activo: 0,
          pin: '',
          created_at: Date.now(),
          updated_at: Date.now(),
        };
        if (!identity) {
          const pin = String(body.pin || '');
          if (pin.length < 4 || pin.length > 128) {
            responderJson(res, 400, {
              ok: false,
              error: 'El PIN debe tener al menos 4 caracteres.',
            });
            return;
          }
          user.salt = crypto.randomBytes(16).toString('hex');
          user.password = hashNewPassword(pin, user.salt);
          user.password_algorithm = 'scrypt';
          user.password_updated_at = Date.now();
        }
        const joined = familyStore.claimInvitation({
          code: body.invitationCode,
          uid: identity ? identity.uid : null,
          user,
        });
        if (pendingAccount && identity) {
          familyStore.removePendingAccount(identity.uid);
        }
        const member = familyStore.getMember(joined.family.id, joined.userId);
        const uid = identity ? identity.uid : uidLocal(joined.family.id, joined.userId);
        if (!identity) familyStore.bindIdentity(joined.family.id, joined.userId, uid);
        await saveFamilyStore();
        broadcast(joined.family.id);
        const adminMember = joined.family.members.find(
          (entry) => entry.role === 'admin' && entry.status === 'approved',
        );
        if (adminMember) {
          await enviarPush(
            joined.family.id,
            adminMember.userId,
            'HogarQuest: solicitud pendiente',
            `${nombre} quiere unirse a tu hogar.`,
            { type: 'member_pending', userId: String(joined.userId) },
          );
        }
        responderJson(res, 201, {
          ok: true,
          status: member.status,
          user: usuarioPublico(
            joined.family.data.usuarios.find((entry) => entry.id === joined.userId),
          ),
          sessionToken: crearSesion(joined.family, member, uid),
          familyCode: joined.family.code,
        });
      } catch (error) {
        const status = !SESSION_SECRET || SESSION_SECRET.length < 32 ? 503 : 400;
        responderJson(res, status, {
          ok: false,
          error: status === 503
            ? 'La autenticación del servidor no está configurada.'
            : 'No se pudo usar la invitación. Verifica el código y vuelve a intentar.',
        });
      }
    })();
    return;
  }

  if (url === '/api/auth/approve' && req.method === 'POST') {
    const auth = resolverSesion(req);
    if (auth.error) {
      responderJson(res, auth.status, { ok: false, error: auth.error });
      return;
    }
    if (auth.member.role !== 'admin') {
      responderJson(res, 403, { ok: false, error: 'Solo el adulto puede aprobar.' });
      return;
    }
    (async () => {
      try {
        const body = await leerJson(req);
        const memberUserId = Number(body.memberUserId);
        const user = familyStore.approveMember({
          familyId: auth.family.id,
          adminUserId: auth.member.userId,
          memberUserId,
        });
        await saveFamilyStore();
        broadcast(auth.family.id);
        await enviarPush(
          auth.family.id,
          memberUserId,
          'HogarQuest: cuenta aprobada',
          'Ya puedes entrar a tu hogar y continuar tu aventura.',
          { type: 'account_approved' },
        );
        responderJson(res, 200, { ok: true, user: usuarioPublico(user) });
      } catch (error) {
        responderJson(res, 400, {
          ok: false,
          error: 'No se pudo aprobar a ese integrante.',
        });
      }
    })();
    return;
  }

  if (url === '/api/auth/status' && req.method === 'GET') {
    const auth = resolverSesion(req, { permitirPendiente: true });
    if (auth.error) {
      responderJson(res, auth.status, { ok: false, status: auth.error });
      return;
    }
    responderJson(res, 200, {
      ok: true,
      status: auth.member.status,
      user: usuarioPublico(auth.user),
      familyCode: auth.family.code,
    });
    return;
  }

  if (url === '/api/account/delete' && req.method === 'POST') {
    const auth = resolverSesion(req);
    if (auth.error) {
      responderJson(res, auth.status, { ok: false, error: auth.error });
      return;
    }
    (async () => {
      const familyId = auth.family.id;
      const userId = auth.member.userId;
      const deletionKey = familyId;
      if (accountDeletions.has(deletionKey)) {
        responderJson(res, 409, {
          ok: false,
          error: 'Ya hay una solicitud de eliminación en curso.',
        });
        return;
      }
      accountDeletions.add(deletionKey);
      const originalFamily = JSON.parse(JSON.stringify(auth.family));
      const wasLegacyFamily = familyId === legacyFamilyId;
      const esAdmin = auth.member.role === 'admin';
      const userIds = esAdmin
        ? auth.family.members.map((member) => Number(member.userId))
        : [Number(userId)];
      const targetMembers = esAdmin
        ? auth.family.members
        : [auth.member];
      try {
        const body = await leerJson(req);
        if (body.confirm !== true) {
          responderJson(res, 400, {
            ok: false,
            error: 'Confirma explícitamente que deseas eliminar la cuenta.',
          });
          return;
        }
        if (MONGODB_URI && !mongoReady) {
          responderJson(res, 503, {
            ok: false,
            error: 'El almacenamiento en la nube no está disponible. Inténtalo más tarde.',
          });
          return;
        }

        const removedPhotos = esAdmin
          ? photoNamesInData(auth.family.data)
          : photoNamesInData({
              usuarios: [auth.user],
              recompensas: [],
            });
        const remainingPhotos = new Set();
        for (const family of familyStore.list()) {
          if (family.id !== familyId) {
            for (const name of photoNamesInData(family.data)) {
              remainingPhotos.add(name);
            }
          } else if (!esAdmin) {
            for (const name of photoNamesInData(
              family.data,
              new Set([Number(userId)]),
            )) {
              remainingPhotos.add(name);
            }
          }
        }

        await deleteFirebaseIdentities(targetMembers);
        await deleteMemberSidecars(familyId, userIds, esAdmin);
        for (const member of targetMembers) {
          for (const uid of [...(member.uids || []), member.uid].filter(Boolean)) {
            familyStore.removePendingAccount(uid);
          }
        }
        for (const name of removedPhotos) {
          if (!remainingPhotos.has(name)) await deleteStoredPhoto(name);
        }

        if (esAdmin) {
          familyStore.deleteFamily(familyId);
          if (auth.family.id === legacyFamilyId) {
            legacyFamilyId = null;
            db = EMPTY;
          }
          await saveFamilyStore();
          await deleteLegacyDatabaseSnapshot();
          closeFamilyStreams(familyId);
        } else {
          familyStore.deleteMember({ familyId, userId });
          if (familyId === legacyFamilyId) db = auth.family.data;
          await saveFamilyStore();
          await deleteLegacyDatabaseSnapshot();
          broadcast(familyId);
          closeMemberStreams(familyId, [userId]);
        }
        responderJson(res, 200, {
          ok: true,
          scope: esAdmin ? 'family' : 'self',
        });
      } catch (error) {
        familyStore.families.set(familyId, originalFamily);
        if (wasLegacyFamily) {
          legacyFamilyId = familyId;
          db = originalFamily.data;
        }
        try {
          await saveFamilyStore();
        } catch (restoreError) {
          console.error('[account deletion] restore failed:', restoreError.message);
        }
        console.error('[account deletion] failed:', error.message);
        const status =
          error.code === 'firebase_admin_unavailable' ||
          (MONGODB_URI && !mongoReady)
            ? 503
            : error instanceof SyntaxError || error instanceof RangeError
              ? 400
              : 500;
        responderJson(res, status, {
          ok: false,
          error: status === 503
            ? 'No se pudo completar el borrado porque un servicio necesario no está disponible.'
            : status === 400
              ? 'La solicitud de eliminación no es válida.'
              : 'No se pudo completar el borrado. Inténtalo de nuevo.',
        });
      } finally {
        accountDeletions.delete(deletionKey);
      }
    })();
    return;
  }

  if (url === '/api/db' && req.method === 'GET') {
    const auth = resolverSesion(req);
    if (auth.error) {
      if (auth.accountDeleted) {
        responderJson(res, 200, { accountDeleted: true });
        return;
      }
      responderJson(res, auth.status, { ok: false, error: auth.error });
      return;
    }
    const copia = JSON.parse(JSON.stringify(auth.family.data));
    for (const user of copia.usuarios || []) {
      delete user.password;
      delete user.salt;
      delete user.password_algorithm;
    }
    responderJson(res, 200, copia);
    return;
  }

  if (url === '/api/db-public' && req.method === 'GET') {
    responderJson(res, 410, {
      ok: false,
      error: 'El acceso a los datos ahora requiere una sesión de familia.',
    });
    return;
  }

  if (url === '/api/db' && req.method === 'POST') {
    const auth = resolverSesion(req);
    if (auth.error) {
      responderJson(res, auth.status, { ok: false, error: auth.error });
      return;
    }
    (async () => {
      try {
        const body = await leerJson(req, 8 * 1024 * 1024);
        mergeFamilyData(auth.family, body, auth.member);
        if (auth.family.id === legacyFamilyId) db = auth.family.data;
        await saveFamilyStore();
        broadcast(auth.family.id);
        responderJson(res, 200, { ok: true });
      } catch (e) {
        const adminLimit =
          e.message === 'El hogar ya tiene el máximo de dos administradores.';
        responderJson(res, adminLimit ? 409 : 400, {
          ok: false,
          error: adminLimit
            ? e.message
            : 'No se pudo guardar la familia.',
        });
      }
    })();
    return;
  }

  if (url === '/api/set-firebase-creds' && req.method === 'POST') {
    responderJson(res, 410, {
      ok: false,
      error: 'Configura Firebase Admin mediante variables de entorno del servidor.',
    });
    return;
  }

  if (url === '/api/firebase-status' && req.method === 'GET') {
    (async () => {
      let tieneMongo = false;
      let credOk = false;
      let motivo = null;
      if (mongoReady && mongo) {
        try {
          const doc = await mongo.db().collection('config').findOne({ _id: 'firebaseCreds' });
          if (doc && doc.json) {
            tieneMongo = true;
            const s = String(doc.json).trim();
            try {
              const o = parseCred(s);
              if (o && o.project_id && o.private_key && o.client_email) credOk = true;
              else motivo = 'JSON parseable pero sin project_id/private_key/client_email';
            } catch (e) { motivo = 'JSON invalido: ' + (e && e.message ? e.message.slice(0, 120) : String(e)); }
          }
        } catch (e) { motivo = 'read error: ' + e.message; }
      }
      let tieneLocal = false;
      try { tieneLocal = !!fs.readFileSync(path.join(__dirname, 'firebase-credentials.json'), 'utf8'); } catch (_) {}
      res.writeHead(200, { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*' });
      res.end(JSON.stringify({
        admin: !!admin,
        mongoReady,
        tieneCredencialMongo: tieneMongo,
        credencialOk: credOk,
        motivo,
        tieneCredencialLocal: tieneLocal,
        tieneEnvB64: !!process.env.FIREBASE_CREDENTIALS_B64,
        ultimoError: lastFirebaseError,
      }));
    })();
    return;
  }

  if (url === '/api/mongo-status' && req.method === 'GET') {
    res.writeHead(200, { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*' });
    res.end(JSON.stringify({ ok: true, tieneUri: !!MONGODB_URI, mongoReady }));
    return;
  }

  if (url === '/api/register-token' && req.method === 'POST') {
    const auth = resolverSesion(req, { permitirPendiente: true });
    if (auth.error) {
      responderJson(res, auth.status, { ok: false, error: auth.error });
      return;
    }
    (async () => {
      try {
        const { userId, token, remove } = await leerJson(req);
        if (Number(userId) !== Number(auth.member.userId)) {
          responderJson(res, 403, { ok: false, error: 'No puedes modificar otro dispositivo.' });
          return;
        }
        if (remove) await quitarToken(auth.family.id, userId, token);
        else await guardarToken(auth.family.id, userId, token);
        responderJson(res, 200, { ok: true });
      } catch (e) {
        responderJson(res, 400, { ok: false, error: 'No se pudo registrar el dispositivo.' });
      }
    })();
    return;
  }

  if (url === '/api/notify' && req.method === 'POST') {
    const auth = resolverSesion(req);
    if (auth.error) {
      responderJson(res, auth.status, { ok: false, error: auth.error });
      return;
    }
    (async () => {
      let notificationId;
      let claimed = false;
      try {
        const {
          userId,
          title,
          body: texto,
          data,
          notificationId: requestedNotificationId,
        } = await leerJson(req);
        const member = familyStore.getMember(auth.family.id, Number(userId));
        if (!member || member.status !== 'approved') {
          responderJson(res, 404, { ok: false, error: 'Integrante no encontrado.' });
          return;
        }
        if (requestedNotificationId != null) {
          notificationId = String(requestedNotificationId);
          if (!notificationId || notificationId.length > 200) {
            responderJson(res, 400, { ok: false, error: 'La notificación no es válida.' });
            return;
          }
          claimed = familyStore.claimNotification(
            auth.family.id,
            notificationId,
          );
          if (!claimed) {
            const status = familyStore.notificationStatus(
              auth.family.id,
              notificationId,
            );
            responderJson(
              res,
              status === 'sent' ? 200 : 503,
              status === 'sent'
                ? { ok: true, duplicate: true }
                : { ok: false, reason: 'notification-pending' },
            );
            return;
          }
          await saveFamilyStore();
        }
        const result = await enviarPush(
          auth.family.id,
          Number(userId),
          String(title || '').slice(0, 120),
          String(texto || '').slice(0, 500),
          data,
          notificationId,
        );
        if (claimed) {
          if (result.ok) {
            familyStore.completeNotification(auth.family.id, notificationId);
          } else {
            familyStore.releaseNotification(auth.family.id, notificationId);
          }
          await saveFamilyStore();
        }
        responderJson(res, result.ok ? 200 : 502, result);
      } catch (e) {
        if (claimed) {
          familyStore.releaseNotification(auth.family.id, notificationId);
          await saveFamilyStore();
        }
        responderJson(res, 500, { ok: false, error: 'No se pudo enviar la notificación.' });
      }
    })();
    return;
  }

  if (url === '/api/reminder' && req.method === 'POST') {
    const auth = resolverSesion(req);
    if (auth.error) {
      responderJson(res, auth.status, { ok: false, error: auth.error });
      return;
    }
    (async () => {
      try {
        const { userId, minutos, offset, remove } = await leerJson(req);
        if (Number(userId) !== Number(auth.member.userId)) {
          responderJson(res, 403, { ok: false, error: 'No puedes modificar otro recordatorio.' });
          return;
        }
        if (remove) await quitarRecordatorio(auth.family.id, auth.member.userId);
        else {
          const minuteValue = Number(minutos);
          if (!Number.isInteger(minuteValue) || minuteValue < 0 || minuteValue > 1439) {
            responderJson(res, 400, { ok: false, error: 'La hora del recordatorio no es válida.' });
            return;
          }
          await guardarRecordatorio(
            auth.family.id,
            auth.member.userId,
            minuteValue,
            offset,
          );
        }
        responderJson(res, 200, { ok: true });
      } catch (e) {
        responderJson(res, 400, { ok: false, error: 'No se pudo guardar el recordatorio.' });
      }
    })();
    return;
  }

  let f = path.join(root, url === '/' ? 'index.html' : url);
  if (!fs.existsSync(f)) f = path.join(root, 'index.html');
  const ext = path.extname(f);
  const ct = {
    '.html': 'text/html', '.js': 'application/javascript', '.css': 'text/css',
    '.json': 'application/json', '.png': 'image/png', '.svg': 'image/svg+xml',
    '.wasm': 'application/wasm', '.otf': 'font/otf', '.ttf': 'font/ttf',
    '.apk': 'application/vnd.android.package-archive',
  }[ext] || 'text/plain';
  const isApk = ext.toLowerCase() === '.apk';
  fs.readFile(f, (err, data) => {
    if (err) { res.writeHead(404); res.end('Not found'); return; }
    const headers = { 'Content-Type': ct };
    if (isApk) headers['Content-Disposition'] = 'attachment; filename="hogarquest.apk"';
    res.writeHead(200, headers);
    res.end(data);
  });
});

// Firebase necesita Mongo conectado (lee la credencial de ahí), así que
// esperamos a initMongo antes de initFirebase. Los recordatorios diarios
// también se cargan desde Mongo.
initMongo().then(async () => {
  await cargarRecordatorios();
  await initFirebase();
  iniciarRecordatorios();
}).catch((e) => console.log('init err:', e && e.message)).finally(() => {
  server.listen(port, '0.0.0.0', () => console.log('HogarQuest server on 0.0.0.0:' + port + ' (db=' + dataFile + ')'));
  // Reintentar Firebase si Mongo conectó tarde.
  let reintentos = 0;
  const reintentar = setInterval(() => {
    if (admin) { clearInterval(reintentar); return; }
    if (reintentos++ > 5) { clearInterval(reintentar); return; }
    initFirebase();
  }, 4000);
});

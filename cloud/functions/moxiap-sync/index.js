'use strict';

/**
 * 墨匣云同步 —— 腾讯云 CloudBase「HTTP 服务型」云函数。
 *
 * 适配「HTTP Node.js Hello World」模板：这是一个监听端口的 Web 服务，
 * 不是老的 event 触发写法。scf_bootstrap 启动 index.js，服务监听 9000。
 *
 * 路由（绑定在 /moxiap-sync 下时会自动去掉前缀）：
 *   GET  /              健康检查
 *   POST /login         {username, passwordHash} -> {cloudUid, token}
 *   POST /push          {cloudUid, token, items:[...]}
 *   POST /pull          {cloudUid, token, since} -> {items, files, cursor}
 *   POST /file/chunk    {cloudUid, token, fileKey, index, total, data}
 *   POST /file/meta     {cloudUid, token, fileKeys} -> {files:[...]}
 *   POST /file/get      {cloudUid, token, fileKey, index} -> {data}
 *
 * 集合：mox_users / sync_records / sync_files（权限设为「无权限」，仅云函数访问）
 */

const http = require('http');
const crypto = require('crypto');
const cloudbase = require('@cloudbase/node-sdk');

// HTTP（Web）云函数的运行环境不会注入 TENCENTCLOUD_SECRETID/SECRETKEY，
// 必须显式配置鉴权，否则访问数据库会报 missing secretId or secretKey。
// 首选 CloudBase API Key（在函数配置里开启「API Key 设置」后自动注入 CLOUDBASE_APIKEY）；
// 也兼容显式传入的腾讯云密钥对。
const ENV =
  process.env.TCB_ENV ||
  process.env.SCF_NAMESPACE ||
  cloudbase.SYMBOL_DEFAULT_ENV ||
  cloudbase.SYMBOL_CURRENT_ENV;
const initOptions = { env: ENV };
if (process.env.CLOUDBASE_APIKEY) {
  initOptions.accessKey = process.env.CLOUDBASE_APIKEY;
} else if (process.env.TENCENTCLOUD_SECRETID && process.env.TENCENTCLOUD_SECRETKEY) {
  initOptions.secretId = process.env.TENCENTCLOUD_SECRETID;
  initOptions.secretKey = process.env.TENCENTCLOUD_SECRETKEY;
  if (process.env.TENCENTCLOUD_SESSIONTOKEN) {
    initOptions.sessionToken = process.env.TENCENTCLOUD_SESSIONTOKEN;
  }
}

const app = cloudbase.init(initOptions);
const db = app.database();
const _ = db.command;

const SECRET = process.env.SYNC_SECRET || 'moxiap-default-secret-change-me';
const PORT = Number(process.env.PORT || 9000);

function sha256(s) {
  return crypto.createHash('sha256').update(String(s)).digest('hex');
}

function tokenOf(cloudUid) {
  return sha256(cloudUid + '::' + SECRET);
}

function json(status, obj) {
  return { status, body: obj };
}

function verify(body) {
  const cloudUid = body.cloudUid;
  const token = body.token;
  if (!cloudUid) return { error: json(400, { ok: false, error: '缺少 cloudUid' }) };
  if (SECRET !== 'moxiap-default-secret-change-me' && tokenOf(cloudUid) !== token) {
    return { error: json(401, { ok: false, error: '同步凭据无效' }) };
  }
  return { cloudUid };
}

// ------------------------------------------------------------------ login
async function login(body) {
  const username = String(body.username || '').trim();
  const passwordHash = String(body.passwordHash || '');
  if (!username || !passwordHash) {
    return json(400, { ok: false, error: '缺少用户名或密码' });
  }
  const col = db.collection('mox_users');
  const res = await col.where({ username }).limit(1).get();
  if (res.data && res.data.length) {
    const user = res.data[0];
    if (user.passwordHash !== passwordHash) {
      return json(401, { ok: false, error: '账号或密码不正确' });
    }
    return json(200, { ok: true, cloudUid: user._id, token: tokenOf(user._id), username });
  }
  const id = 'u_' + Date.now().toString(36) + '_' + crypto.randomBytes(6).toString('hex');
  await col.doc(id).set({ username, passwordHash, createdAt: Date.now() });
  return json(200, { ok: true, cloudUid: id, token: tokenOf(id), username });
}

// ------------------------------------------------------------------- push
async function push(body) {
  const v = verify(body);
  if (v.error) return v.error;
  const cloudUid = v.cloudUid;
  const items = Array.isArray(body.items) ? body.items : [];
  const col = db.collection('sync_records');
  const now = Date.now();

  let count = 0;
  for (const item of items) {
    const entity = String(item.entity || '');
    const entityId = String(item.entityId || '');
    if (!entity || !entityId) continue;
    const docId = cloudUid + '::' + entity + '::' + entityId;
    const clientTs = Number(item.timestamp || 0);

    let existing = null;
    try {
      const cur = await col.doc(docId).get();
      existing = cur && cur.data && cur.data[0];
    } catch (e) {
      existing = null;
    }
    if (existing && Number(existing.clientTs || 0) > clientTs) continue;

    await col.doc(docId).set({
      cloudUid,
      entity,
      entityId,
      operation: String(item.operation || 'update'),
      payload:
        typeof item.payload === 'string'
          ? item.payload
          : JSON.stringify(item.payload || {}),
      clientTs,
      serverTs: now,
    });
    count++;
  }
  return json(200, { ok: true, count });
}

// ------------------------------------------------------------------- pull
async function pull(body) {
  const v = verify(body);
  if (v.error) return v.error;
  const cloudUid = v.cloudUid;
  const since = Number(body.since || 0);

  const res = await db
    .collection('sync_records')
    .where({ cloudUid, serverTs: _.gt(since) })
    .orderBy('serverTs', 'asc')
    .limit(500)
    .get();

  const items = (res.data || []).map((r) => ({
    entity: r.entity,
    entityId: r.entityId,
    operation: r.operation,
    payload: r.payload,
    timestamp: r.clientTs,
    serverTs: r.serverTs,
  }));

  const fmeta = await db
    .collection('sync_files')
    .where({ cloudUid, index: 0, updatedAt: _.gt(since) })
    .orderBy('updatedAt', 'asc')
    .limit(200)
    .get();
  const files = (fmeta.data || []).map((r) => ({
    fileKey: r.fileKey,
    total: r.total,
    size: r.size,
    updatedAt: r.updatedAt,
  }));

  const candidates = [since];
  for (const i of items) candidates.push(i.serverTs || 0);
  for (const f of files) candidates.push(f.updatedAt || 0);
  const cursor = Math.max.apply(null, candidates);

  return json(200, { ok: true, items, files, cursor });
}

// ------------------------------------------------------------- 文件分块
async function fileChunk(body) {
  const v = verify(body);
  if (v.error) return v.error;
  const cloudUid = v.cloudUid;
  const fileKey = String(body.fileKey || '');
  const index = Number(body.index || 0);
  const total = Number(body.total || 1);
  const data = String(body.data || '');
  if (!fileKey) return json(400, { ok: false, error: '缺少 fileKey' });

  const docId = cloudUid + '::' + fileKey + '::' + index;
  await db.collection('sync_files').doc(docId).set({
    cloudUid,
    fileKey,
    index,
    total,
    size: data.length,
    data,
    updatedAt: Date.now(),
  });
  return json(200, { ok: true });
}

async function fileMeta(body) {
  const v = verify(body);
  if (v.error) return v.error;
  const cloudUid = v.cloudUid;
  const keys = Array.isArray(body.fileKeys) ? body.fileKeys : [];
  if (!keys.length) return json(200, { ok: true, files: [] });

  const res = await db
    .collection('sync_files')
    .where({ cloudUid, index: 0, fileKey: _.in(keys) })
    .limit(200)
    .get();
  const files = (res.data || []).map((r) => ({
    fileKey: r.fileKey,
    total: r.total,
    size: r.size,
    updatedAt: r.updatedAt,
  }));
  return json(200, { ok: true, files });
}

async function fileGet(body) {
  const v = verify(body);
  if (v.error) return v.error;
  const cloudUid = v.cloudUid;
  const fileKey = String(body.fileKey || '');
  const index = Number(body.index || 0);
  const docId = cloudUid + '::' + fileKey + '::' + index;
  const cur = await db.collection('sync_files').doc(docId).get();
  const rec = cur && cur.data && cur.data[0];
  if (!rec) return json(404, { ok: false, error: '分块不存在' });
  return json(200, { ok: true, data: rec.data, total: rec.total });
}

// ------------------------------------------------------------------ 路由
async function dispatch(path, body) {
  switch (path) {
    case '':
    case 'ping':
      return json(200, { ok: true, service: 'moxiap-sync', time: Date.now() });
    case 'diag':
      return json(200, {
        ok: true,
        codeBuild: 'v3-sdk4', // 看到这行说明新代码已生效
        sdk: (function () {
          try {
            return require('@cloudbase/node-sdk/package.json').version;
          } catch (e) {
            return 'unknown';
          }
        })(),
        hasApiKey: !!(process.env.CLOUDBASE_APIKEY && process.env.CLOUDBASE_APIKEY.length),
        hasSecretId: !!process.env.TENCENTCLOUD_SECRETID,
        hasSecretKey: !!process.env.TENCENTCLOUD_SECRETKEY,
        hasSyncSecret: !!process.env.SYNC_SECRET,
        envVar: process.env.TCB_ENV || process.env.SCF_NAMESPACE || '',
        node: process.version,
      });
    case 'login':
      return await login(body);
    case 'push':
      return await push(body);
    case 'pull':
      return await pull(body);
    case 'file/chunk':
      return await fileChunk(body);
    case 'file/meta':
      return await fileMeta(body);
    case 'file/get':
      return await fileGet(body);
    default:
      return json(404, { ok: false, error: '未知路径：' + path });
  }
}

/// 绑定在 /moxiap-sync 时，网关可能把前缀一起传进来，这里统一剥掉。
function normalizePath(rawPath) {
  let p = String(rawPath || '/').split('?')[0];
  p = decodeURIComponent(p);
  const marker = '/moxiap-sync';
  const idx = p.indexOf(marker);
  if (idx >= 0) p = p.slice(idx + marker.length);
  return p.replace(/^\/+/, '').replace(/\/+$/, '');
}

function readJson(req) {
  return new Promise((resolve) => {
    let chunks = '';
    req.on('data', (c) => {
      chunks += c;
      if (chunks.length > 20 * 1024 * 1024) req.destroy();
    });
    req.on('end', () => {
      if (!chunks) return resolve({});
      try {
        resolve(JSON.parse(chunks));
      } catch (e) {
        resolve({});
      }
    });
    req.on('error', () => resolve({}));
  });
}

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': '*',
  'Access-Control-Allow-Methods': 'POST,GET,OPTIONS',
};

const server = http.createServer(async (req, res) => {
  if (req.method === 'OPTIONS') {
    res.writeHead(204, CORS);
    res.end();
    return;
  }
  let result;
  try {
    const path = normalizePath(req.url || '/');
    const body = req.method === 'GET' ? {} : await readJson(req);
    result = await dispatch(path, body);
  } catch (e) {
    result = json(500, {
      ok: false,
      error: '服务异常：' + (e && e.message ? e.message : String(e)),
    });
  }
  res.writeHead(result.status, Object.assign({ 'Content-Type': 'application/json' }, CORS));
  res.end(JSON.stringify(result.body));
});

server.listen(PORT, () => {
  console.log('moxiap-sync listening on ' + PORT);
});

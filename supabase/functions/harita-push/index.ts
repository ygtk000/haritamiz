// Buluşma Haritamız için web push bildirimleri.
// POST {action:"key"}  -> VAPID açık anahtarını döndürür (ilk çağrıda anahtar çiftini üretip saklar).
// POST {action:"send", title, body, url?, target?} -> abone cihazlara bildirim gönderir.
//   target: "all" (varsayılan), "others" (gönderen hariç) ya da "self" (yalnızca gönderenin cihazları).
// Her iki işlem de giriş yapmış bir üye ister.
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import * as webpush from "jsr:@negrel/webpush@0.5.0";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

const b64url = (buf: ArrayBuffer) =>
  btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

type Vapid = { public_key: string; private_jwk: JsonWebKey; public_jwk: JsonWebKey };
let vapidCache: Vapid | null = null;
async function getVapid(): Promise<Vapid> {
  if (vapidCache) return vapidCache;
  let { data, error } = await admin.rpc("harita_push_vapid_get");
  if (error) throw error;
  if (!data) {
    const keys = await webpush.generateVapidKeys({ extractable: true });
    const exported = await webpush.exportVapidKeys(keys);
    const pub = b64url(await crypto.subtle.exportKey("raw", keys.publicKey));
    ({ data, error } = await admin.rpc("harita_push_vapid_init", {
      p_public_key: pub,
      p_private_jwk: exported.privateKey,
      p_public_jwk: exported.publicKey,
    }));
    if (error) throw error;
  }
  vapidCache = data as Vapid;
  return vapidCache;
}

let serverCache: webpush.ApplicationServer | null = null;
async function getServer() {
  if (serverCache) return serverCache;
  const v = await getVapid();
  const vapidKeys = await webpush.importVapidKeys({ publicKey: v.public_jwk, privateKey: v.private_jwk }, { extractable: false });
  serverCache = await webpush.ApplicationServer.new({
    contactInformation: "https://github.com/ygtk000/haritamiz",
    vapidKeys,
  });
  return serverCache;
}

const clip = (v: unknown, n: number) => (typeof v === "string" ? v.trim().slice(0, n) : "");

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "method" }, 405);
  try {
    const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    const { data: u } = token ? await admin.auth.getUser(token) : { data: { user: null } };
    const uid = u?.user?.id;
    if (!uid) return json({ error: "auth" }, 401);
    const { data: mem } = await admin.from("members").select("user_id").eq("user_id", uid).maybeSingle();
    if (!mem) return json({ error: "not_member" }, 403);

    const body = await req.json().catch(() => ({}));
    if (body.action === "key") return json({ publicKey: (await getVapid()).public_key });
    if (body.action !== "send") return json({ error: "action" }, 400);

    const title = clip(body.title, 80) || "Buluşma Haritamız";
    const text = clip(body.body, 300);
    const url = clip(body.url, 300) || "./";
    if (!text) return json({ error: "empty" }, 400);

    let q = admin.from("harita_push_subs").select("endpoint,p256dh,auth,user_id");
    if (body.target === "others") q = q.neq("user_id", uid);
    else if (body.target === "self") q = q.eq("user_id", uid);
    const { data: subs, error } = await q;
    if (error) throw error;

    const server = await getServer();
    const payload = JSON.stringify({ title, body: text, url });
    let sent = 0;
    const gone: string[] = [];
    await Promise.all((subs || []).map(async (s) => {
      try {
        await server.subscribe({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } })
          .pushTextMessage(payload, { ttl: 86400, urgency: webpush.Urgency.High });
        sent++;
      } catch (e) {
        if (e instanceof webpush.PushMessageError && e.isGone()) gone.push(s.endpoint);
        else console.error("push failed", s.endpoint.slice(0, 60), String(e));
      }
    }));
    if (gone.length) await admin.from("harita_push_subs").delete().in("endpoint", gone);
    return json({ sent, total: subs?.length || 0, removed: gone.length });
  } catch (e) {
    console.error(e);
    return json({ error: "server" }, 500);
  }
});

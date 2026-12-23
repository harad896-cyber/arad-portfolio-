import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });
function html(value: string) {
  return value.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]!));
}
async function sha256(value: string) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
function page(status: number, title: string, message: string) {
  const body = "<!doctype html><html lang=\"fa\" dir=\"rtl\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><meta name=\"robots\" content=\"noindex,nofollow\"><title>" + html(title) + "</title><style>body{font-family:system-ui;background:#f4f7fb;color:#172033;margin:0;padding:24px}main{max-width:520px;margin:9vh auto;background:white;border:1px solid #e5eaf2;border-radius:24px;padding:30px;text-align:center;box-shadow:0 18px 55px #14213d12}.mark{font-size:48px}h1{font-size:23px;margin:12px 0}p{line-height:1.9;color:#586174}</style></head><body><main><div class=\"mark\">🔗</div><h1>" + html(title) + "</h1><p>" + html(message) + "</p></main></body></html>";
  return new Response(body, { status, headers: { "content-type": "text/html; charset=utf-8", "cache-control": "no-store, max-age=0", "x-content-type-options": "nosniff", "referrer-policy": "no-referrer" } });
}
Deno.serve(async (req: Request) => {
  if (req.method !== "GET") return new Response("Method not allowed", { status: 405, headers: { allow: "GET", "cache-control": "no-store" } });
  const url = new URL(req.url);
  const token = (url.searchParams.get("code") ?? "").trim();
  const isLegacyToken = /^[a-f0-9]{64}$/i.test(token);
  const isShortCode = /^[A-Za-z0-9_-]{12}$/.test(token);
  if (!isLegacyToken && !isShortCode) {
    return page(400, "لینک دعوت معتبر نیست", "کد دعوت ناقص یا نادرست است.");
  }
  const tokenHash = await sha256(isLegacyToken ? token.toLowerCase() : token);
  let inviteQuery = admin.from("conversation_invite_links")
    .select("id,conversation_id,expires_at,max_uses,use_count,requires_approval,revoked_at,link_name");
  inviteQuery = isLegacyToken
    ? inviteQuery.eq("token_hash", tokenHash)
    : inviteQuery.eq("short_code_hash", tokenHash);
  const { data: invite, error } = await inviteQuery.maybeSingle();
  if (error || !invite) return page(404, "دعوت پیدا نشد", "این لینک دعوت وجود ندارد یا دیگر معتبر نیست.");
  if (invite.revoked_at) return page(410, "لینک باطل شده", "مالک یا مدیر این لینک را باطل کرده است.");
  if (invite.expires_at && new Date(invite.expires_at).getTime() <= Date.now()) return page(410, "لینک منقضی شده", "مهلت استفاده از این لینک به پایان رسیده است.");
  if (invite.max_uses != null && Number(invite.use_count) >= Number(invite.max_uses)) return page(410, "ظرفیت لینک تکمیل شده", "حداکثر تعداد استفاده از این لینک پر شده است.");
  const { data: conversation, error: conversationError } = await admin.from("conversations")
    .select("id,type,title,description,avatar_url,username,is_public").eq("id", invite.conversation_id).maybeSingle();
  if (conversationError || !conversation || !["group", "channel"].includes(conversation.type)) return page(404, "گفتگو پیدا نشد", "این دعوت به گروه یا کانال معتبری متصل نیست.");
  const title = conversation.title || (conversation.type === "channel" ? "کانال گپ‌رسان" : "گروه گپ‌رسان");
  const linkName = (invite.link_name ?? "").trim();
  const description = (conversation.description ?? "").trim();
  const appLink = "arad://invite?code=" + encodeURIComponent(token);
  const icon = conversation.type === "channel" ? "📢" : "👥";
  const body = "<!doctype html><html lang=\"fa\" dir=\"rtl\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><meta name=\"robots\" content=\"noindex,nofollow\"><title>" + html(linkName || title) + "</title><style>body{font-family:system-ui;background:#f4f7fb;color:#172033;margin:0;padding:24px}main{max-width:520px;margin:8vh auto;background:white;border:1px solid #e5eaf2;border-radius:24px;padding:30px;text-align:center;box-shadow:0 18px 55px #14213d12}.mark{font-size:54px}.tag{display:inline-block;padding:6px 12px;border-radius:30px;background:#e8f2ff;color:#1769aa;font-weight:800;font-size:12px}.btn{display:inline-block;margin-top:18px;padding:14px 24px;border-radius:14px;background:#159b68;color:white;text-decoration:none;font-weight:800}p{line-height:1.9;color:#586174}.hint{font-size:13px}</style></head><body><main><div class=\"mark\">" + icon + "</div>" + (linkName ? "<p class=\"tag\">" + html(linkName) + "</p>" : "") + "<h1>" + html(title) + "</h1>" + (description ? "<p>" + html(description) + "</p>" : "") + "<p>برای مشاهده مشخصات و انتخاب عضویت یا اشتراک، دعوت را در برنامهٔ گپ‌رسان باز کنید.</p><a class=\"btn\" href=\"" + appLink + "\">مشاهده و ادامه در گپ‌رسان</a><p class=\"hint\">" + (invite.requires_approval ? "عضویت پس از تأیید مدیر انجام می‌شود." : "عضویت فقط پس از انتخاب شما در برنامه انجام می‌شود.") + "</p></main></body></html>";
  return new Response(body, { status: 200, headers: { "content-type": "text/html; charset=utf-8", "cache-control": "no-store, max-age=0", "x-content-type-options": "nosniff", "referrer-policy": "no-referrer" } });
});

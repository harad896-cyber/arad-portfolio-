import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const admin = createClient(supabaseUrl, serviceKey, {
  auth: { persistSession: false },
});

function escapeHtml(value: string) {
  return value.replace(/[&<>"']/g, (c) => ({
    "&": "&amp;",
    "<": "&lt;",
    ">": "&gt;",
    '"': "&quot;",
    "'": "&#39;",
  }[c]!));
}

function response(status: number, title: string, message: string) {
  const html = `<!doctype html>
<html lang="fa" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex,nofollow">
<meta name="referrer" content="no-referrer">
<title>${escapeHtml(title)}</title>
<style>
*{box-sizing:border-box}body{font-family:system-ui;background:#f3f7f5;color:#17231f;margin:0;padding:24px}
main{max-width:480px;margin:9vh auto;background:#fff;border:1px solid #e1ebe5;border-radius:24px;padding:28px;text-align:center;box-shadow:0 16px 48px #163c2a12}
.mark{width:64px;height:64px;margin:auto;border-radius:20px;display:grid;place-items:center;background:#e4f6ed;color:#159b68;font-size:30px}
h1{font-size:22px;margin:16px 0 8px}p{line-height:1.9;color:#58665f}
</style></head><body><main><div class="mark">گ</div><h1>${escapeHtml(title)}</h1><p>${escapeHtml(message)}</p></main></body></html>`;
  return new Response(html, {
    status,
    headers: {
      "content-type": "text/html; charset=utf-8",
      "cache-control": "no-store, max-age=0",
      "x-content-type-options": "nosniff",
      "referrer-policy": "no-referrer",
    },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method !== "GET") {
    return new Response("Method not allowed", {
      status: 405,
      headers: { allow: "GET", "cache-control": "no-store" },
    });
  }

  const url = new URL(req.url);
  const userId = (url.searchParams.get("user_id") ?? "").trim();
  if (!/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(userId)) {
    return response(400, "پیوند نمایه معتبر نیست", "شناسه حساب در لینک درست نیست.");
  }

  const { data: profile, error } = await admin.from("profiles")
    .select("id,display_name,username")
    .eq("id", userId)
    .maybeSingle();
  if (error || !profile) {
    return response(404, "نمایه پیدا نشد", "این حساب در گپ‌رسان پیدا نشد یا دیگر فعال نیست.");
  }

  const name = (profile.display_name ?? profile.username ?? "کاربر گپ‌رسان").toString().trim();
  const handle = (profile.username ?? profile.id).toString().trim();
  const appLink = "arad://user/" + encodeURIComponent(handle);
  const page = `<!doctype html><html lang="fa" dir="rtl"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex,nofollow"><meta name="referrer" content="no-referrer">
<title>${escapeHtml(name)} | گپ‌رسان</title>
<style>
*{box-sizing:border-box}body{font-family:system-ui;background:linear-gradient(145deg,#eff8f3,#f5f7fb);color:#17231f;margin:0;padding:22px}
main{max-width:500px;margin:8vh auto;background:#fff;border:1px solid #dfebe4;border-radius:26px;padding:30px;text-align:center;box-shadow:0 18px 55px #183c2b14}
.mark{width:72px;height:72px;margin:auto;border-radius:22px;display:grid;place-items:center;background:linear-gradient(145deg,#16a36d,#087a55);color:white;font-size:34px;font-weight:900}
h1{font-size:23px;margin:16px 0 6px}.handle{direction:ltr;display:inline-block;color:#16865d;font-weight:800}
p{line-height:1.9;color:#5a6962}.btn{display:block;margin:20px 0 12px;padding:14px 18px;border-radius:15px;background:#159b68;color:white;text-decoration:none;font-weight:900}
small{color:#75827b;line-height:1.8}
</style></head><body><main><div class="mark">گ</div>
<h1>${escapeHtml(name)}</h1><div class="handle">@${escapeHtml(handle)}</div>
<p>برای دیدن نمایه و شروع گفتگو، آن را در برنامهٔ گپ‌رسان باز کنید.</p>
<a class="btn" href="${appLink}">باز کردن نمایه در گپ‌رسان</a>
<small>اگر برنامه باز نشد، شناسه بالا را در بخش جستجوی کاربران گپ‌رسان وارد کنید.</small>
</main></body></html>`;
  return new Response(page, {
    status: 200,
    headers: {
      "content-type": "text/html; charset=utf-8",
      "cache-control": "no-store, max-age=0",
      "x-content-type-options": "nosniff",
      "referrer-policy": "no-referrer",
    },
  });
});

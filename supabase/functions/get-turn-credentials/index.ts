import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function base64(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary);
}

async function createTurnCredential(secret: string, username: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-1" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(username),
  );
  return base64(new Uint8Array(signature));
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse({ error: "method_not_allowed" }, 405);
  }

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const turnSecret = Deno.env.get("TURN_SHARED_SECRET");
  const configuredUrls = Deno.env.get("TURN_URLS") ?? "";

  if (!supabaseUrl || !supabaseAnonKey) {
    return jsonResponse({ error: "server_auth_not_configured" }, 503);
  }

  const supabase = createClient(supabaseUrl, supabaseAnonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await supabase.auth.getUser();
  if (error || !data.user) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }

  const urls = configuredUrls
    .split(/[;,\s]+/)
    .map((value) => value.trim())
    .filter((value) => value.startsWith("turn:") || value.startsWith("turns:"));

  // اگر TURN تنظیم نشده باشد، کلاینت همچنان می‌تواند STUN را امتحان کند.
  if (urls.length === 0 || !turnSecret) {
    return jsonResponse({ urls: [], username: "", credential: "", expires_at: null });
  }

  const ttlRaw = Number(Deno.env.get("TURN_TTL_SECONDS") ?? "600");
  const ttlSeconds = Number.isFinite(ttlRaw)
    ? Math.min(3600, Math.max(60, Math.floor(ttlRaw)))
    : 600;
  const expiresAt = Math.floor(Date.now() / 1000) + ttlSeconds;
  // فرمت استاندارد coturn REST: timestamp:user-id
  const username = `${expiresAt}:${data.user.id}`;

  try {
    const credential = await createTurnCredential(turnSecret, username);
    return jsonResponse({
      urls,
      username,
      credential,
      expires_at: new Date(expiresAt * 1000).toISOString(),
    });
  } catch (error) {
    console.error("TURN credential generation failed", error);
    return jsonResponse({ error: "turn_credentials_unavailable" }, 503);
  }
});

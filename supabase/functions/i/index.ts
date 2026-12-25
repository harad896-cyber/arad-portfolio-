import "jsr:@supabase/functions-js/edge-runtime.d.ts";

Deno.serve(async (req: Request) => {
  if (req.method !== "GET") {
    return new Response("Method not allowed", {
      status: 405,
      headers: { allow: "GET", "cache-control": "no-store" },
    });
  }

  const incoming = new URL(req.url);
  const code = (incoming.searchParams.get("c") ?? "").trim();
  if (!/^[A-Za-z0-9_-]{12}$/.test(code)) {
    return new Response("کد دعوت معتبر نیست.", {
      status: 400,
      headers: {
        "content-type": "text/plain; charset=utf-8",
        "cache-control": "no-store",
        "x-content-type-options": "nosniff",
      },
    });
  }

  const destination = new URL("/functions/v1/conversation-invite", incoming.origin);
  destination.searchParams.set("code", code);
  return new Response(null, {
    status: 302,
    headers: {
      location: destination.toString(),
      "cache-control": "no-store, max-age=0",
      "x-content-type-options": "nosniff",
      "referrer-policy": "no-referrer",
    },
  });
});

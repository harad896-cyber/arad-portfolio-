import "jsr:@supabase/functions-js/edge-runtime.d.ts";

Deno.serve(async (req: Request) => {
  const incoming = new URL(req.url);
  const code = (incoming.searchParams.get("code") ?? "").trim();
  if (!code || code.length > 120 || /[<>]/.test(code)) {
    return new Response("کد دعوت معتبر نیست.", {
      status: 400,
      headers: { "content-type": "text/plain; charset=utf-8", "cache-control": "no-store" },
    });
  }
  const destination = new URL("/functions/v1/conversation-invite", incoming.origin);
  destination.searchParams.set("code", code);
  return new Response(null, {
    status: 302,
    headers: {
      location: destination.toString(),
      "cache-control": "no-store",
      "x-content-type-options": "nosniff",
    },
  });
});

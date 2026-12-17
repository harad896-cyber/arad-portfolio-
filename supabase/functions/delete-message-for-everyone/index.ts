import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

Deno.serve(async (req: Request) => {
  const respond = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), {
      status,
      headers: { ...cors, "Content-Type": "application/json" },
    });

  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return respond({ error: "method_not_allowed" }, 405);

  try {
    const url = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !anonKey || !serviceKey) return respond({ error: "delete_service_not_configured" }, 503);

    const authorization = req.headers.get("Authorization") ?? "";
    if (!authorization.startsWith("Bearer ")) return respond({ error: "unauthorized" }, 401);
    const userClient = createClient(url, anonKey, {
      global: { headers: { Authorization: authorization } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const token = authorization.slice("Bearer ".length);
    const { data: authData, error: authError } = await userClient.auth.getUser(token);
    if (authError || !authData.user) return respond({ error: "unauthorized" }, 401);

    const payload = await req.json().catch(() => ({}));
    const messageId = typeof payload.message_id === "string" ? payload.message_id.trim() : "";
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(messageId)) {
      return respond({ error: "invalid_message_id" }, 400);
    }

    const admin = createClient(url, serviceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: attachmentRows, error: attachmentError } = await admin
      .from("message_attachments").select("storage_path").eq("message_id", messageId);
    if (attachmentError) {
      console.error("Attachment path lookup failed", attachmentError.message);
      return respond({ error: "attachment_lookup_failed" }, 500);
    }

    const { data: deleted, error: deleteError } = await userClient.rpc(
      "delete_message_for_everyone", { p_message_id: messageId },
    );
    if (deleteError || deleted !== true) {
      const message = deleteError?.message ?? "server_did_not_confirm_deletion";
      console.error("Message deletion rejected", { code: deleteError?.code, message });
      const status = deleteError?.code === "42501" ? 403 : deleteError?.code === "P0002" ? 404 : 400;
      return respond({ error: "message_deletion_failed", detail: message }, status);
    }

    const paths = [...new Set((attachmentRows ?? [])
      .map((row: { storage_path: string | null }) => (row.storage_path ?? "").trim())
      .filter((path: string) => path.length > 0))];
    let cleanupFailed = false;
    if (paths.length > 0) {
      const { error: storageError } = await admin.storage.from("chat-media").remove(paths);
      const missingObject = storageError && (
        String((storageError as { statusCode?: string }).statusCode ?? "") === "404" ||
        /not found|does not exist/i.test(storageError.message ?? "")
      );
      if (storageError && !missingObject) {
        cleanupFailed = true;
        console.error("Chat media Storage cleanup failed", { messageId, count: paths.length, message: storageError.message });
      }
    }

    // Retain attachment rows whenever Storage deletion fails; the next retry
    // can recover the same paths and complete cleanup.
    if (!cleanupFailed) {
      const { error: metadataError } = await admin.from("message_attachments").delete().eq("message_id", messageId);
      if (metadataError) {
        cleanupFailed = true;
        console.error("Attachment metadata cleanup failed", { messageId, message: metadataError.message });
      }
    }
    return respond({
      deleted: true,
      storage_cleanup_failed: cleanupFailed,
      cleanup_pending: cleanupFailed,
      cleaned_objects: cleanupFailed ? 0 : paths.length,
    });
  } catch (error) {
    console.error("delete-message-for-everyone failed", error);
    return respond({ error: "internal_error" }, 500);
  }
});

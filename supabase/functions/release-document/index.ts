// =====================================================================
// release-document
// =====================================================================
// Releases an e-copy with its check stamp. The Registrar's app first
// uploads the file (a PDF, or a photo of the document) to
// released_documents/incoming/<requestId>/..., then calls:
//
// POST { requestId, sourcePath, fileName }      (staff token)
//   -> { success: true, code, path, fileName }
//   -> { success: false, message }   (a problem to show the Registrar)
//
// The function turns a photo into a one-page A4 PDF, adds a QR code and a
// check code to the bottom-right corner of every page (stamp.ts), saves
// the stamped PDF as the request's released file, records the code for
// the verify-document function, and deletes the uploaded original.
//
// It acts as the signed-in Registrar (their token), so the database's own
// rules decide what they may do; it needs no service role.
// =====================================================================

import { createClient } from "npm:@supabase/supabase-js@2";
import { newCode, sniff, StampError, toStampedPdf } from "./stamp.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const MAX_BYTES = 15 * 1024 * 1024;
const BUCKET = "released_documents";

function json(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

const fail = (message: string) => json({ success: false, message });

/** "Good Moral (final).docx.pdf" -> "Good_Moral_final_.docx.pdf" */
function pdfName(fileName: string): string {
  const base = fileName.replace(/\.[A-Za-z0-9]{1,5}$/, "") || "document";
  return `${base.replace(/[^\w.-]/g, "_").slice(0, 80)}.pdf`;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return json({ success: false, message: "Method not allowed." }, 405);
  }

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const db = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_ANON_KEY")!,
      {
        global: { headers: { Authorization: authHeader } },
        auth: { persistSession: false },
      },
    );

    const { data: auth } = await db.auth.getUser();
    if (!auth?.user) return json({ success: false, message: "Please sign in again." }, 401);

    const { data: profile } = await db
      .from("profiles")
      .select("role")
      .eq("id", auth.user.id)
      .maybeSingle();
    if (!["registrar", "admin"].includes(profile?.role ?? "")) {
      return json(
        { success: false, message: "Only the Registrar can release documents." },
        403,
      );
    }

    const body = await req.json().catch(() => ({}));
    const requestId = String(body?.requestId ?? "");
    const sourcePath = String(body?.sourcePath ?? "");
    const fileName = String(body?.fileName ?? "document");
    if (!requestId || !sourcePath.startsWith(`incoming/${requestId}/`)) {
      return fail("The upload is missing. Please try again.");
    }

    const { data: request } = await db
      .from("document_requests")
      .select("id, status")
      .eq("id", requestId)
      .maybeSingle();
    if (!request) return fail("This request was not found.");
    if (request.status !== "Completed") {
      return fail('Mark the request as "Completed" first.');
    }

    const { data: blob, error: downloadError } = await db.storage
      .from(BUCKET)
      .download(sourcePath);
    if (downloadError || !blob) {
      return fail("The upload is missing. Please try again.");
    }
    const bytes = new Uint8Array(await blob.arrayBuffer());

    const removeSource = () => db.storage.from(BUCKET).remove([sourcePath]);

    if (bytes.length > MAX_BYTES) {
      await removeSource();
      return fail("The file is larger than 15 MB. Please upload a smaller file.");
    }
    const kind = sniff(bytes);
    if (!kind) {
      await removeSource();
      return fail("Upload a PDF, or a JPG or PNG photo of the document.");
    }

    const code = newCode();
    let stamped: Uint8Array;
    try {
      stamped = await toStampedPdf(bytes, kind, code);
    } catch (e) {
      await removeSource();
      if (e instanceof StampError) return fail(e.message);
      throw e;
    }

    const name = pdfName(fileName);
    const path = `${requestId}/${Date.now()}-${name}`;
    const { error: uploadError } = await db.storage
      .from(BUCKET)
      .upload(path, stamped, { contentType: "application/pdf", upsert: true });
    if (uploadError) throw uploadError;

    const { error: codeError } = await db
      .from("document_verifications")
      .insert({ code, request_id: requestId, file_path: path });
    if (codeError) throw codeError;

    // Releasing it retires the codes printed on any earlier copy.
    const now = new Date().toISOString();
    const { error: updateError } = await db
      .from("document_requests")
      .update({
        released_file_path: path,
        released_file_name: name,
        released_file_size: stamped.length,
        released_notes: "Released by registrar",
        status: "Completed",
        released_at: now,
        updated_at: now,
      })
      .eq("id", requestId);
    if (updateError) throw updateError;

    await removeSource();

    return json({ success: true, code, path, fileName: name });
  } catch (error) {
    console.error("RELEASE DOCUMENT ERROR", error);
    return json(
      { success: false, message: "Could not release the document. Please try again." },
      500,
    );
  }
});

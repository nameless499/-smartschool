// =====================================================================
// verify-document
// =====================================================================
// Checks the code printed on a released e-copy. Public: whoever holds the
// printout (the Registrar, an employer) has no SmartSchool account.
//
// POST { code }
//   -> { found: false }
//   -> { found: true, status: "valid" | "replaced", documentName,
//        studentName, studentCategory, requestNumber, requestedAt,
//        releasedAt, fileUrl, isPdf }
//
// studentCategory is the student's status saved with the request
// ('Student', 'Inactive', 'Alumni' or 'Former'), not today's.
//
// fileUrl is a 10-minute link to the original the Registrar released, so
// the printout can be compared with it. It shows nothing the holder of the
// printout can't already read, and codes are 10 random symbols, far too
// many to guess.
//
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided automatically.
// =====================================================================

import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

const CODE_RE = /^[23456789ABCDEFGHJKMNPQRSTWXYZ]{10}$/;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return json({ found: false, message: "Method not allowed." }, 405);
  }

  try {
    const body = await req.json().catch(() => ({}));
    const code = String(body?.code ?? "")
      .toUpperCase()
      .replace(/[^0-9A-Z]/g, "");
    if (!CODE_RE.test(code)) return json({ found: false });

    const admin = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      { auth: { persistSession: false } },
    );

    const { data: v, error } = await admin
      .from("document_verifications")
      .select(
        "file_path, replaced_at, created_at, " +
          "document_requests(document_name, student_name, request_number, " +
          "student_category, created_at, released_at, released_file_path)",
      )
      .eq("code", code)
      .maybeSingle();
    if (error) throw error;
    if (!v) return json({ found: false });

    // deno-lint-ignore no-explicit-any
    const r = (v as any).document_requests ?? {};
    const current = v.replaced_at == null &&
      r.released_file_path === v.file_path;

    const { data: signed } = await admin.storage
      .from("released_documents")
      .createSignedUrl(v.file_path, 600);

    return json({
      found: true,
      status: current ? "valid" : "replaced",
      documentName: r.document_name ?? "",
      studentName: r.student_name ?? "",
      studentCategory: r.student_category ?? null,
      requestNumber: r.request_number ?? "",
      requestedAt: r.created_at ?? null,
      releasedAt: v.created_at,
      fileUrl: signed?.signedUrl ?? null,
      // E-copies are PDFs; the first ones (1.0.22) were stamped photos.
      isPdf: v.file_path.toLowerCase().endsWith(".pdf"),
    });
  } catch (error) {
    console.error("VERIFY DOCUMENT ERROR", error);
    return json(
      { found: false, error: "Could not check the code. Please try again." },
      500,
    );
  }
});

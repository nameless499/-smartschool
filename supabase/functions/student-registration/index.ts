// =====================================================================
// student-registration
// =====================================================================
// Self sign-up is closed: the Registrar's Office sends each student a
// username and a temporary password (see the student-accounts function).
// "send_code" and "verify_and_create" from older app versions get a
// message saying so.
//
// POST { action: "alumni_request", firstName, middleName, lastName,
//        studentId?, course, yearGraduated, contactNumber, personalEmail,
//        proofBase64, proofMimeType }
//   -> a graduate who is not in the records asks the Registrar to verify
//      them, with a photo of the diploma or TOR.
//
// POST { action: "notify_alumni_decision", requestId }   (staff token)
//   -> emails the alumnus the Registrar's decision.
//
// Expected failures return HTTP 200 with { success: false, message } so the
// app can show the message. Unexpected failures return HTTP 500.
//
// Required secrets (supabase secrets set ...):
//   GMAIL_USER          the Gmail address that sends the emails
//   GMAIL_APP_PASSWORD  a Google App Password for that account
//   MAIL_FROM_NAME      optional sender name (default "Medina College SmartSchool")
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided automatically.
// =====================================================================

import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";
import { escapeHtml, sendMail } from "../_shared/mail.ts";

const NO_CONSENT =
  "Please read and agree to the Data Privacy Notice to continue.";

const GMAIL_IN_USE =
  "This Gmail is already used by another SmartSchool account. " +
  "Please use a different Gmail or sign in.";

const MAX_PROOF_BYTES = 5 * 1024 * 1024;
const MAX_ALUMNI_REQUESTS_PER_EMAIL_PER_DAY = 3;
const MAX_ALUMNI_REQUESTS_PER_DAY = 200;

const PROOF_TYPES: Record<string, { ext: string; magic: number[] }> = {
  "image/jpeg": { ext: "jpg", magic: [0xff, 0xd8, 0xff] },
  "image/png": { ext: "png", magic: [0x89, 0x50, 0x4e, 0x47] },
  "application/pdf": { ext: "pdf", magic: [0x25, 0x50, 0x44, 0x46] },
};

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

function fail(message: string, extra: Record<string, unknown> = {}) {
  return json({ success: false, message, ...extra });
}

function text(value: unknown): string {
  return typeof value === "string" ? value.trim() : "";
}

function normalizeContact(value: string): string {
  let digits = value.replace(/[^0-9]/g, "");
  if (digits.startsWith("63")) digits = "0" + digits.substring(2);
  return digits;
}

function maskEmail(email: string): string {
  const [local, domain] = email.split("@");
  const visible = local.slice(0, Math.min(2, local.length));
  return `${visible}${"*".repeat(Math.max(local.length - 2, 3))}@${domain}`;
}

function adminClient(): SupabaseClient {
  return createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false, autoRefreshToken: false } },
  );
}

function isGmail(email: string): boolean {
  return /^[a-z0-9._%+-]+@gmail\.com$/.test(email);
}

function isGraduationYear(value: string): boolean {
  return /^[0-9]{4}$/.test(value) &&
    Number(value) >= 1950 &&
    Number(value) <= new Date().getFullYear();
}

// For .ilike(): a case-insensitive exact match, so escape LIKE wildcards.
function likeExact(value: string): string {
  return value.replace(/[\\%_]/g, (c) => "\\" + c);
}

async function gmailInUse(admin: SupabaseClient, email: string) {
  for (const [table, column] of [
    ["profiles", "email"],
    ["staff", "email"],
  ]) {
    const { count, error } = await admin
      .from(table)
      .select("*", { count: "exact", head: true })
      .ilike(column, likeExact(email));

    if (error) throw error;
    if ((count ?? 0) > 0) return true;
  }
  return false;
}

// ---- Graduate not in the records: ask the Registrar to verify ---------
async function handleAlumniRequest(body: Record<string, unknown>) {
  const firstName = text(body.firstName);
  const middleName = text(body.middleName);
  const lastName = text(body.lastName);
  const studentId = text(body.studentId).toUpperCase();
  const course = text(body.course);
  const yearGraduated = text(body.yearGraduated);
  const contactNumber = normalizeContact(text(body.contactNumber));
  const personalEmail = text(body.personalEmail).toLowerCase();
  const mimeType = text(body.proofMimeType).toLowerCase();
  const proofBase64 = text(body.proofBase64);

  if (body.privacyConsent !== true) return fail(NO_CONSENT);
  if (!firstName || !lastName) return fail("Please complete your name.");
  if (!course) return fail("Please choose your course.");
  if (!isGraduationYear(yearGraduated)) {
    return fail("Enter the year you graduated, e.g. 2019.");
  }
  if (studentId && !/^[A-Z0-9-]{3,20}$/.test(studentId)) {
    return fail("Enter your Student ID as printed on your school ID, or leave it blank.");
  }
  if (!/^09[0-9]{9}$/.test(contactNumber)) {
    return fail("Enter a valid Philippine mobile number, e.g. 09171234567.");
  }
  if (!isGmail(personalEmail)) {
    return fail("Enter a valid Gmail address (ending in @gmail.com).");
  }

  const proofType = PROOF_TYPES[mimeType];
  if (!proofType || !proofBase64) {
    return fail("Attach a photo of your diploma or Transcript of Records.");
  }

  let bytes: Uint8Array;
  try {
    bytes = Uint8Array.from(atob(proofBase64), (c) => c.charCodeAt(0));
  } catch (_) {
    return fail("The attached file could not be read. Please attach it again.");
  }

  if (bytes.length > MAX_PROOF_BYTES) {
    return fail("The attached file is too large. The limit is 5 MB.");
  }
  if (!proofType.magic.every((b, i) => bytes[i] === b)) {
    return fail("The attached file is not a valid JPG, PNG or PDF.");
  }

  const admin = adminClient();

  if (await gmailInUse(admin, personalEmail)) return fail(GMAIL_IN_USE);

  const dayAgo = new Date(Date.now() - 24 * 60 * 60 * 1000).toISOString();

  const { data: mine, error: mineError } = await admin
    .from("alumni_verification_requests")
    .select("status, created_at")
    .ilike("personal_email", likeExact(personalEmail))
    .order("created_at", { ascending: false })
    .limit(20);

  if (mineError) throw mineError;

  if (mine?.some((r) => r.status === "Pending")) {
    return fail(
      "You already have a request waiting for the Registrar. " +
        "We will email you once it is reviewed.",
    );
  }
  if (
    (mine?.filter((r) => r.created_at >= dayAgo).length ?? 0) >=
      MAX_ALUMNI_REQUESTS_PER_EMAIL_PER_DAY
  ) {
    return fail("Too many requests today. Please try again tomorrow.");
  }

  const { count: todayCount, error: todayError } = await admin
    .from("alumni_verification_requests")
    .select("id", { count: "exact", head: true })
    .gte("created_at", dayAgo);

  if (todayError) throw todayError;
  if ((todayCount ?? 0) >= MAX_ALUMNI_REQUESTS_PER_DAY) {
    return fail(
      "The Registrar is receiving many requests right now. " +
        "Please try again tomorrow.",
    );
  }

  const id = crypto.randomUUID();
  const proofPath = `${id}.${proofType.ext}`;

  const { error: uploadError } = await admin.storage
    .from("alumni_proofs")
    .upload(proofPath, bytes, { contentType: mimeType, upsert: false });

  if (uploadError) throw uploadError;

  const { error: insertError } = await admin
    .from("alumni_verification_requests")
    .insert({
      id,
      student_id: studentId || null,
      first_name: firstName,
      middle_name: middleName || null,
      last_name: lastName,
      course,
      year_graduated: yearGraduated,
      contact_number: contactNumber,
      personal_email: personalEmail,
      proof_path: proofPath,
      proof_type: mimeType,
      privacy_consent_at: new Date().toISOString(),
    });

  if (insertError) {
    await admin.storage.from("alumni_proofs").remove([proofPath]);
    throw insertError;
  }

  // The request is saved either way; the email is only a receipt.
  try {
    await sendMail({
      to: personalEmail,
      subject: "We received your alumni verification request",
      text:
        `Hi ${firstName},\n\n` +
        `The Registrar received your request to be verified as a graduate ` +
        `(${course}, ${yearGraduated}). We will email you here once it is ` +
        `reviewed.\n`,
      html:
        `<p>Hi ${escapeHtml(firstName)},</p>` +
        `<p>The Registrar received your request to be verified as a graduate ` +
        `(<b>${escapeHtml(course)}, ${escapeHtml(yearGraduated)}</b>).</p>` +
        `<p>We will email you here once it is reviewed.</p>`,
    });
  } catch (mailError) {
    console.error("ALUMNI RECEIPT MAIL ERROR", mailError);
  }

  return json({ success: true, maskedEmail: maskEmail(personalEmail) });
}

// ---- Staff: email the alumnus the decision ----------------------------
async function handleNotifyAlumniDecision(
  req: Request,
  body: Record<string, unknown>,
) {
  const token = (req.headers.get("Authorization") ?? "")
    .replace(/^Bearer\s+/i, "");
  const admin = adminClient();

  const { data: userData, error: userError } = await admin.auth.getUser(token);
  if (userError || !userData?.user) {
    return json({ success: false, message: "Please sign in again." }, 401);
  }

  const { data: profile, error: profileError } = await admin
    .from("profiles")
    .select("role")
    .eq("id", userData.user.id)
    .maybeSingle();

  if (profileError) throw profileError;
  if (!profile || !["registrar", "admin"].includes(profile.role)) {
    return json({ success: false, message: "Not allowed." }, 403);
  }

  const requestId = text(body.requestId);
  const { data: request, error: requestError } = await admin
    .from("alumni_verification_requests")
    .select(
      "first_name, course, year_graduated, personal_email, status, " +
        "approved_student_id, remarks",
    )
    .eq("id", requestId)
    .maybeSingle();

  if (requestError) throw requestError;
  if (!request) return fail("Request not found.");
  if (request.status === "Pending") return fail("This request is not reviewed yet.");

  const name = request.first_name as string;

  if (request.status === "Approved") {
    const sid = request.approved_student_id as string;
    await sendMail({
      to: request.personal_email,
      subject: "You are verified as a Medina College graduate",
      text:
        `Hi ${name},\n\n` +
        `The Registrar verified your graduate record ` +
        `(Student ID ${sid}, ${request.course}, ${request.year_graduated}).\n\n` +
        `The Registrar's Office will send your SmartSchool username and a ` +
        `temporary password to this email. You do not need to sign up.\n`,
      html:
        `<p>Hi ${escapeHtml(name)},</p>` +
        `<p>The Registrar verified your graduate record ` +
        `(Student ID <b>${escapeHtml(sid)}</b>, ${escapeHtml(request.course)}, ` +
        `${escapeHtml(request.year_graduated)}).</p>` +
        `<p>The Registrar's Office will send your SmartSchool username and a ` +
        `temporary password to this email. You do not need to sign up.</p>`,
    });
  } else {
    const reason = (request.remarks as string | null) ?? "";
    await sendMail({
      to: request.personal_email,
      subject: "Update on your alumni verification request",
      text:
        `Hi ${name},\n\n` +
        `The Registrar could not verify your graduate record.\n` +
        `Reason: ${reason}\n\n` +
        `Please contact the Registrar's Office for help.\n`,
      html:
        `<p>Hi ${escapeHtml(name)},</p>` +
        `<p>The Registrar could not verify your graduate record.</p>` +
        `<p><b>Reason:</b> ${escapeHtml(reason)}</p>` +
        `<p>Please contact the Registrar's Office for help.</p>`,
    });
  }

  return json({ success: true });
}

const SIGNUP_CLOSED =
  "Sign-up is closed. Your SmartSchool account is made by the Registrar's " +
  "Office: ask them to send your login details to your email, then update " +
  "the app.";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return json({ success: false, message: "Method not allowed." }, 405);
  }

  try {
    const body = await req.json().catch(() => ({}));
    const action = text(body.action);

    if (action === "alumni_request") return await handleAlumniRequest(body);
    if (action === "notify_alumni_decision") {
      return await handleNotifyAlumniDecision(req, body);
    }

    return fail(SIGNUP_CLOSED, { closed: true, error: SIGNUP_CLOSED });
  } catch (error) {
    console.error("STUDENT REGISTRATION ERROR", error);
    return json(
      {
        success: false,
        message: "This service is unavailable right now. Please try again later.",
      },
      500,
    );
  }
});

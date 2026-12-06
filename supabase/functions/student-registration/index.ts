// =====================================================================
// student-registration
// =====================================================================
// Auto-approved student sign-up with Gmail verification.
//
// POST { action: "send_code", studentId, firstName, middleName, lastName,
//        contactNumber, personalEmail }
//   -> matches the details against public.students, then emails a 6-digit
//      code to personalEmail.
//
// POST { action: "verify_and_create", ...same details..., code, password }
//   -> checks the code, then creates the Auth account with the student's
//      verified Gmail as the login (already confirmed). The generated
//      student email (@gmail.com) stays on the student record only.
//
// Both actions also take registrantType ("student" | "alumni" | "former"). Alumni must
// also send course and yearGraduated, and these must match the graduate
// record. The category always comes from the record: a graduate who picks
// "student" (or a current student who picks "alumni") is turned away.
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
//   GMAIL_USER          the Gmail address that sends the codes
//   GMAIL_APP_PASSWORD  a Google App Password for that account
//   MAIL_FROM_NAME      optional sender name (default "Medina College SmartSchool")
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided automatically.
// =====================================================================

import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";
import { escapeHtml, sendMail } from "../_shared/mail.ts";

const CODE_TTL_MINUTES = 10;
const RESEND_COOLDOWN_SECONDS = 60;
const MAX_CODES_PER_HOUR = 5;
const MAX_ATTEMPTS_PER_CODE = 5;

// One message for a wrong ID and a wrong name, so callers cannot learn
// which Student IDs exist.
const NOT_VERIFIED =
  "Your information could not be verified against the Medina student " +
  "records. Please check your details or contact the Registrar.";

const ALREADY_LINKED =
  "This student record is already linked to an account. " +
  "Please sign in or contact the Registrar.";

const NO_CONSENT =
  "Please read and agree to the Data Privacy Notice to continue.";

const GMAIL_IN_USE =
  "This Gmail is already used by another SmartSchool account. " +
  "Please use a different Gmail or sign in.";

const GENERATED_EMAIL =
  "That is the school-generated address on your record, not a real " +
  "mailbox. Enter your own Gmail, the one you gave the Registrar.";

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

function generateCode(): string {
  const value = crypto.getRandomValues(new Uint32Array(1))[0] % 1_000_000;
  return value.toString().padStart(6, "0");
}

async function hashCode(id: string, email: string, code: string) {
  const data = new TextEncoder().encode(`${id}:${email}:${code}`);
  const digest = await crypto.subtle.digest("SHA-256", data);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function sameHash(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

async function sendCodeEmail(to: string, code: string, firstName: string) {
  await sendMail({
    to,
    subject: `Your SmartSchool verification code: ${code}`,
    text:
      `Hi ${firstName},\n\n` +
      `Your SmartSchool registration code is ${code}.\n` +
      `It expires in ${CODE_TTL_MINUTES} minutes.\n\n` +
      `If you did not request this, you can ignore this email.`,
    html:
      `<p>Hi ${escapeHtml(firstName)},</p>` +
      `<p>Your SmartSchool registration code is:</p>` +
      `<p style="font-size:28px;font-weight:bold;letter-spacing:6px;` +
      `color:#006633">${code}</p>` +
      `<p>It expires in ${CODE_TTL_MINUTES} minutes.</p>` +
      `<p style="color:#777;font-size:12px">If you did not request this, ` +
      `you can ignore this email.</p>`,
  });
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

// The sign-up Gmail must be the student's own:
// - never a school-generated address (those are not real mailboxes and
//   may belong to strangers), and
// - when the Registrar recorded a Gmail for the student, exactly that one,
//   so the code goes to the address the student gave the school.
async function signupEmailError(
  admin: SupabaseClient,
  student: { personal_email: string | null; generated_email: string | null },
  email: string,
): Promise<string | null> {
  const { count, error } = await admin
    .from("students")
    .select("id", { count: "exact", head: true })
    .ilike("generated_email", likeExact(email));

  if (error) throw error;
  if ((count ?? 0) > 0) return GENERATED_EMAIL;

  const recorded = (student.personal_email ?? "").trim().toLowerCase();

  if (isGmail(recorded) && recorded !== email) {
    return (
      "Use the Gmail you gave the Registrar when you enrolled " +
      `(${maskEmail(recorded)}). If you no longer use it, ask the ` +
      "Registrar to update your record first."
    );
  }

  return null;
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
        `The Registrar verified your graduate record.\n\n` +
        `You can now create your SmartSchool account. Open the app, tap ` +
        `Sign Up, choose "Alumni", and enter:\n` +
        `  Student ID: ${sid}\n` +
        `  Course: ${request.course}\n` +
        `  Year graduated: ${request.year_graduated}\n` +
        `Use this Gmail address to sign up.\n`,
      html:
        `<p>Hi ${escapeHtml(name)},</p>` +
        `<p>The Registrar verified your graduate record.</p>` +
        `<p>You can now create your SmartSchool account. Open the app, tap ` +
        `<b>Sign Up</b>, choose <b>Alumni</b>, and enter:</p>` +
        `<ul><li>Student ID: <b>${escapeHtml(sid)}</b></li>` +
        `<li>Course: ${escapeHtml(request.course)}</li>` +
        `<li>Year graduated: ${escapeHtml(request.year_graduated)}</li></ul>` +
        `<p>Use this Gmail address to sign up.</p>`,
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

    const requestedType = text(body.registrantType).toLowerCase();
    const registrantType = ["alumni", "former"].includes(requestedType)
      ? requestedType
      : "student";
    const course = text(body.course);
    const yearGraduated = text(body.yearGraduated);
    const studentId = text(body.studentId).toUpperCase();
    const firstName = text(body.firstName);
    const middleName = text(body.middleName);
    const lastName = text(body.lastName);
    const contactNumber = normalizeContact(text(body.contactNumber));
    const personalEmail = text(body.personalEmail).toLowerCase();

    if (action !== "send_code" && action !== "verify_and_create") {
      return fail("Unknown action.");
    }

    // Data Privacy Act (RA 10173): consent before any personal data is used.
    if (body.privacyConsent !== true) return fail(NO_CONSENT);

    if (!studentId || !firstName || !lastName) {
      return fail("Please complete your name and Student ID.");
    }

    if (!/^09[0-9]{9}$/.test(contactNumber)) {
      return fail("Enter a valid Philippine mobile number, e.g. 09171234567.");
    }

    // The Gmail becomes the student's login, so only real Gmail addresses.
    if (!isGmail(personalEmail)) {
      return fail("Enter a valid Gmail address (ending in @gmail.com).");
    }

    if (registrantType === "alumni") {
      if (!course) return fail("Please choose your course.");
      if (!isGraduationYear(yearGraduated)) {
        return fail("Enter the year you graduated, e.g. 2019.");
      }
    }

    const admin = adminClient();

    // ---- 1. Match the details against the registrar's records --------
    const { data: studentRowId, error: matchError } = await admin.rpc(
      "match_student_for_registration",
      {
        p_student_id: studentId,
        p_first_name: firstName,
        p_middle_name: middleName,
        p_last_name: lastName,
        p_contact_number: contactNumber,
      },
    );

    if (matchError) throw matchError;
    if (!studentRowId) return fail(NOT_VERIFIED);

    const { data: student, error: studentError } = await admin
      .from("students")
      .select("id, student_id, personal_email, generated_email")
      .eq("id", studentRowId)
      .single();

    if (studentError) throw studentError;

    // ---- 1b. Student or alumni: the record decides --------------------
    const { data: typeError, error: typeCheckError } = await admin.rpc(
      "registration_type_error",
      {
        p_student_row_id: student.id,
        p_registrant_type: registrantType,
        p_course: course,
        p_year_graduated: yearGraduated,
      },
    );

    if (typeCheckError) throw typeCheckError;
    if (typeError) return fail(typeError as string);

    // ---- 2. One account per student, one student per Gmail ------------
    // (The auth trigger repeats these checks case-insensitively.)
    const { count: linkedCount, error: linkedError } = await admin
      .from("profiles")
      .select("id", { count: "exact", head: true })
      .eq("student_id", student.student_id);

    if (linkedError) throw linkedError;
    if ((linkedCount ?? 0) > 0) return fail(ALREADY_LINKED);

    const emailError = await signupEmailError(admin, student, personalEmail);
    if (emailError) return fail(emailError);

    if (await gmailInUse(admin, personalEmail)) return fail(GMAIL_IN_USE);

    // ---- 3a. Send a code ---------------------------------------------
    if (action === "send_code") {
      const hourAgo = new Date(Date.now() - 60 * 60 * 1000).toISOString();

      const { data: recent, error: recentError } = await admin
        .from("registration_verifications")
        .select("created_at")
        .eq("student_row_id", student.id)
        .gte("created_at", hourAgo)
        .order("created_at", { ascending: false });

      if (recentError) throw recentError;

      if ((recent?.length ?? 0) >= MAX_CODES_PER_HOUR) {
        return fail(
          "Too many verification codes were requested. " +
            "Please try again in an hour.",
        );
      }

      if (recent && recent.length > 0) {
        const lastSent = new Date(recent[0].created_at).getTime();
        const waitSeconds = Math.ceil(
          RESEND_COOLDOWN_SECONDS - (Date.now() - lastSent) / 1000,
        );
        if (waitSeconds > 0) {
          return fail(
            `Please wait ${waitSeconds} seconds before requesting another code.`,
            { retryAfterSeconds: waitSeconds },
          );
        }
      }

      // Older unused codes for this student stop working.
      await admin
        .from("registration_verifications")
        .update({ consumed_at: new Date().toISOString() })
        .eq("student_row_id", student.id)
        .is("verified_at", null)
        .is("consumed_at", null);

      const id = crypto.randomUUID();
      const code = generateCode();

      const { error: insertError } = await admin
        .from("registration_verifications")
        .insert({
          id,
          student_row_id: student.id,
          personal_email: personalEmail,
          code_hash: await hashCode(id, personalEmail, code),
          expires_at: new Date(
            Date.now() + CODE_TTL_MINUTES * 60 * 1000,
          ).toISOString(),
        });

      if (insertError) throw insertError;

      try {
        await sendCodeEmail(personalEmail, code, firstName);
      } catch (mailError) {
        console.error("SEND MAIL ERROR", mailError);
        await admin.from("registration_verifications").delete().eq("id", id);
        return json(
          {
            success: false,
            message:
              "We could not send the verification email right now. " +
              "Please try again later.",
          },
          500,
        );
      }

      return json({
        success: true,
        maskedEmail: maskEmail(personalEmail),
        expiresInMinutes: CODE_TTL_MINUTES,
        resendAfterSeconds: RESEND_COOLDOWN_SECONDS,
      });
    }

    // ---- 3b. Verify the code and create the account ------------------
    const code = text(body.code);
    const password = typeof body.password === "string" ? body.password : "";

    if (!/^[0-9]{6}$/.test(code)) {
      return fail("Enter the 6-digit code sent to your email.");
    }

    if (password.length < 8) {
      return fail("Password must contain at least 8 characters.");
    }

    const { data: pending, error: pendingError } = await admin
      .from("registration_verifications")
      .select("id, code_hash, attempts, expires_at")
      .eq("student_row_id", student.id)
      .eq("personal_email", personalEmail)
      .is("verified_at", null)
      .is("consumed_at", null)
      .order("created_at", { ascending: false })
      .limit(1)
      .maybeSingle();

    if (pendingError) throw pendingError;

    if (!pending || new Date(pending.expires_at).getTime() < Date.now()) {
      return fail(
        "Your verification code has expired. Please request a new code.",
      );
    }

    if (pending.attempts >= MAX_ATTEMPTS_PER_CODE) {
      return fail("Too many wrong attempts. Please request a new code.");
    }

    const expected = await hashCode(pending.id, personalEmail, code);

    if (!sameHash(expected, pending.code_hash)) {
      const attempts = pending.attempts + 1;
      await admin
        .from("registration_verifications")
        .update({ attempts })
        .eq("id", pending.id);

      const left = MAX_ATTEMPTS_PER_CODE - attempts;
      return fail(
        left > 0
          ? `Incorrect code. ${left} attempt(s) left.`
          : "Too many wrong attempts. Please request a new code.",
      );
    }

    // The auth trigger (handle_new_user) requires this verified row.
    const { error: verifyError } = await admin
      .from("registration_verifications")
      .update({ verified_at: new Date().toISOString() })
      .eq("id", pending.id);

    if (verifyError) throw verifyError;

    const fullName = [firstName, middleName, lastName]
      .filter((part) => part.length > 0)
      .join(" ");

    const { error: createError } = await admin.auth.admin.createUser({
      email: personalEmail,
      password,
      email_confirm: true,
      user_metadata: {
        student_id: studentId,
        first_name: firstName,
        middle_name: middleName,
        last_name: lastName,
        full_name: fullName,
        contact_number: contactNumber,
        personal_email: personalEmail,
        registrant_type: registrantType,
        privacy_consent_at: new Date().toISOString(),
        course,
        year_graduated: yearGraduated,
      },
    });

    if (createError) {
      // Let the student retry with the same code (e.g. after a weak password).
      await admin
        .from("registration_verifications")
        .update({ verified_at: null })
        .eq("id", pending.id)
        .is("consumed_at", null);

      const message = createError.message.toLowerCase();
      console.error("CREATE USER ERROR", createError.message);

      if (message.includes("already") || message.includes("exists")) {
        return fail(GMAIL_IN_USE);
      }

      if (message.includes("password")) {
        return fail(
          "Your password does not meet the account security requirements.",
        );
      }

      return fail(NOT_VERIFIED);
    }

    return json({ success: true, loginEmail: personalEmail });
  } catch (error) {
    console.error("STUDENT REGISTRATION ERROR", error);
    return json(
      {
        success: false,
        message: "Registration is unavailable right now. Please try again later.",
      },
      500,
    );
  }
});

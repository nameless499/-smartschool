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
//      Medina email stays on the student record only.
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

import { createClient } from "npm:@supabase/supabase-js@2";
import nodemailer from "npm:nodemailer@6";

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

const GMAIL_IN_USE =
  "This Gmail is already used by another SmartSchool account. " +
  "Please use a different Gmail or sign in.";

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
  const user = Deno.env.get("GMAIL_USER");
  const pass = Deno.env.get("GMAIL_APP_PASSWORD");
  const fromName =
    Deno.env.get("MAIL_FROM_NAME") ?? "Medina College SmartSchool";

  if (!user || !pass) {
    throw new Error("GMAIL_USER / GMAIL_APP_PASSWORD secrets are not set.");
  }

  // Supabase Edge Functions block port 587, so use implicit TLS on 465.
  const transporter = nodemailer.createTransport({
    host: "smtp.gmail.com",
    port: 465,
    secure: true,
    auth: { user, pass },
  });

  await transporter.sendMail({
    from: `"${fromName}" <${user}>`,
    to,
    subject: `Your SmartSchool verification code: ${code}`,
    text:
      `Hi ${firstName},\n\n` +
      `Your SmartSchool registration code is ${code}.\n` +
      `It expires in ${CODE_TTL_MINUTES} minutes.\n\n` +
      `If you did not request this, you can ignore this email.`,
    html:
      `<p>Hi ${firstName.replace(/[<>&"]/g, "")},</p>` +
      `<p>Your SmartSchool registration code is:</p>` +
      `<p style="font-size:28px;font-weight:bold;letter-spacing:6px;` +
      `color:#006633">${code}</p>` +
      `<p>It expires in ${CODE_TTL_MINUTES} minutes.</p>` +
      `<p style="color:#777;font-size:12px">If you did not request this, ` +
      `you can ignore this email.</p>`,
  });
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
    const studentId = text(body.studentId).toUpperCase();
    const firstName = text(body.firstName);
    const middleName = text(body.middleName);
    const lastName = text(body.lastName);
    const contactNumber = normalizeContact(text(body.contactNumber));
    const personalEmail = text(body.personalEmail).toLowerCase();

    if (action !== "send_code" && action !== "verify_and_create") {
      return fail("Unknown action.");
    }

    if (!studentId || !firstName || !lastName) {
      return fail("Please complete your name and Student ID.");
    }

    if (!/^09[0-9]{9}$/.test(contactNumber)) {
      return fail("Enter a valid Philippine mobile number, e.g. 09171234567.");
    }

    // The Gmail becomes the student's login, so only real Gmail addresses.
    if (!/^[a-z0-9._%+-]+@gmail\.com$/.test(personalEmail)) {
      return fail("Enter a valid Gmail address (ending in @gmail.com).");
    }

    const admin = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      { auth: { persistSession: false, autoRefreshToken: false } },
    );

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
      .select("id, student_id")
      .eq("id", studentRowId)
      .single();

    if (studentError) throw studentError;

    // ---- 2. One account per student, one student per Gmail ------------
    // (The auth trigger repeats these checks case-insensitively.)
    const { count: linkedCount, error: linkedError } = await admin
      .from("profiles")
      .select("id", { count: "exact", head: true })
      .eq("student_id", student.student_id);

    if (linkedError) throw linkedError;
    if ((linkedCount ?? 0) > 0) return fail(ALREADY_LINKED);

    for (const [table, column] of [
      ["profiles", "email"],
      ["staff", "email"],
    ]) {
      const { count, error } = await admin
        .from(table)
        .select("*", { count: "exact", head: true })
        // Case-insensitive exact match: escape LIKE wildcards.
        .ilike(column, personalEmail.replace(/[\\%_]/g, "\\$&"));

      if (error) throw error;
      if ((count ?? 0) > 0) return fail(GMAIL_IN_USE);
    }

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

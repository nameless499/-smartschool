// =====================================================================
// student-accounts
// =====================================================================
// Students do not sign up. The Registrar sends each student a username
// and a temporary password, and the student changes the password in
// Profile.
//
// POST { action: "send", ids: [students.id, ...] }        (staff only)
//   -> for each record (at most 10 per call): makes the login if there is
//      none, gives it a new temporary password (7 days) and emails the
//      username and password to the email on record. Records with no
//      email, or whose student already logged in, are skipped.
//
// POST { action: "forgot", username }                      (no sign-in)
//   -> emails a reset code (8 digits on this project) to the email on record. The app then
//      verifies the code (type "recovery") and sets a new password.
//
// POST { action: "change_password", password, current? }   (signed in)
//   -> sets a new password and ends the temporary-password reminder.
//      Without "current", only a session opened with a reset code may
//      do this.
//
// Logins use the username + LOGIN_DOMAIN as their internal email. Nobody
// can receive mail there: all mail goes to the email on record.
// =====================================================================

import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";
import { escapeHtml, sendMail } from "../_shared/mail.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

// Must match kStudentLoginDomain in lib/config/constants.dart.
const LOGIN_DOMAIN = "students.medinacollege.edu.ph";

// Always the newest APK on GitHub Releases, so the email never needs a
// new link when a version comes out.
const APP_DOWNLOAD_URL =
  "https://github.com/nameless499/smartschool-apk/releases/latest/download/app-release.apk";
const WEB_APP_URL = "https://nameless499.github.io/-smartschool/";
const TEMP_DAYS = 7;
const MAX_BATCH = 10;
const RESET_LIMIT_PER_HOUR = 3;
const EMAIL_RE = /^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$/;
const USERNAME_RE = /^[a-z0-9]{3,40}$/;

function json(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function fail(message: string) {
  return json({ success: false, message });
}

function text(value: unknown): string {
  return typeof value === "string" ? value.trim() : "";
}

export function loginEmail(username: string): string {
  return `${username.toLowerCase()}@${LOGIN_DOMAIN}`;
}

export function maskEmail(email: string): string {
  const [name, domain] = email.split("@");
  if (!domain) return "your email";
  return `${name.slice(0, 2)}•••••@${domain}`;
}

function likeExact(value: string): string {
  return value.replace(/[\\%_]/g, (c) => "\\" + c);
}

// 10 letters and digits with no dash (e.g. Kp7mQx42Rt): on a phone a
// long-press selects the whole thing (a dash split it in two). No
// look-alikes such as O/0 or l/1.
export function temporaryPassword(): string {
  const chars = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789";
  const pick = (n: number) =>
    Array.from(
      crypto.getRandomValues(new Uint32Array(n)),
      (x) => chars[x % chars.length],
    ).join("");
  // At least one upper case letter, one lower case letter and one digit.
  for (;;) {
    const value = pick(10);
    if (/[A-Z]/.test(value) && /[a-z]/.test(value) && /\d/.test(value)) {
      return value;
    }
  }
}

function jwtClaims(token: string): Record<string, unknown> {
  try {
    const part = token.split(".")[1] ?? "";
    const padded = part.replace(/-/g, "+").replace(/_/g, "/") +
      "=".repeat((4 - (part.length % 4)) % 4);
    return JSON.parse(atob(padded));
  } catch {
    return {};
  }
}

// ---------------------------------------------------------------------
// SEND LOGIN DETAILS
// ---------------------------------------------------------------------

type Student = {
  id: string;
  student_id: string;
  full_name: string;
  first_name: string | null;
  username: string | null;
  personal_email: string | null;
  auth_user_id: string | null;
  login_sent_count: number | null;
};

async function linkedProfile(admin: SupabaseClient, studentId: string) {
  const { data, error } = await admin
    .from("profiles")
    .select("id, email")
    .eq("role", "student")
    .ilike("student_id", likeExact(studentId.trim()))
    .limit(1);
  if (error) throw error;
  return (data?.[0] as { id: string; email: string } | undefined) ?? null;
}

function loginMail(s: Student, username: string, password: string, again: boolean) {
  const first = (s.first_name ?? "").trim() || s.full_name.split(" ")[0];
  const expires = `${TEMP_DAYS} days`;
  const intro = again
    ? "Here are your SmartSchool login details again."
    : "The Registrar's Office made your SmartSchool account. Use these to log in:";
  // Every send makes a new password. A different subject keeps each email
  // out of the earlier one's Gmail thread, so the old password is not
  // copied by mistake.
  const sent = new Date().toLocaleString("en-US", {
    timeZone: "Asia/Manila",
    month: "short",
    day: "numeric",
    hour: "numeric",
    minute: "2-digit",
  });
  const warning = again
    ? "Use the password in THIS email. Each new email makes a new password, " +
      "so the password in any earlier email no longer works."
    : "";
  return {
    subject: `Your SmartSchool login details (sent ${sent})`,
    text:
      `Hi ${first},\n\n${intro}\n\n` +
      (warning ? `${warning}\n\n` : "") +
      `Student: ${s.full_name} (${s.student_id})\n` +
      `Username: ${username}\n` +
      `Temporary password: ${password}\n` +
      `Sent: ${sent}\n\n` +
      `Get the app (Android): ${APP_DOWNLOAD_URL}\n` +
      `If your phone asks, allow installing from this source.\n` +
      `No Android phone? Use it in your browser: ${WEB_APP_URL}\n\n` +
      `Log in to SmartSchool with your username, then go to ` +
      `Profile > Change Password and choose your own password. ` +
      `The temporary password stops working after ${expires}.\n\n` +
      `Did not expect this email? Tell the Registrar's Office. ` +
      `Never share your password.\n`,
    html:
      `<p>Hi ${escapeHtml(first)},</p>` +
      `<p>${escapeHtml(intro)}</p>` +
      (warning
        ? `<p style="padding:10px 12px;background:#FFF6E0;border:1px solid #F2C46B;` +
          `border-radius:8px;color:#6B4600"><b>${escapeHtml(warning)}</b></p>`
        : "") +
      `<table style="border-collapse:collapse;font-size:14px">` +
      `<tr><td style="padding:4px 12px 4px 0;color:#5B6660">Student</td>` +
      `<td><b>${escapeHtml(s.full_name)} · ${escapeHtml(s.student_id)}</b></td></tr>` +
      `<tr><td style="padding:4px 12px 4px 0;color:#5B6660">Username</td>` +
      `<td><b style="font-family:monospace;font-size:16px">${escapeHtml(username)}</b></td></tr>` +
      `<tr><td style="padding:4px 12px 4px 0;color:#5B6660">Temporary password</td>` +
      `<td><b style="font-family:monospace;font-size:16px">${escapeHtml(password)}</b></td></tr>` +
      `<tr><td style="padding:4px 12px 4px 0;color:#5B6660">Sent</td>` +
      `<td>${escapeHtml(sent)}</td></tr>` +
      `</table>` +
      `<table role="presentation" cellspacing="0" cellpadding="0" style="margin:18px 0 6px">` +
      `<tr><td style="border-radius:10px;background:#006633">` +
      `<a href="${APP_DOWNLOAD_URL}" style="display:inline-block;padding:12px 22px;` +
      `font-size:15px;font-weight:bold;color:#ffffff;text-decoration:none;border-radius:10px">` +
      `Install the SmartSchool app</a></td></tr></table>` +
      `<p style="margin:0 0 14px;color:#5B6660;font-size:12px">For Android phones. ` +
      `If your phone asks, allow installing from this source. ` +
      `No Android phone? <a href="${WEB_APP_URL}" style="color:#006633">` +
      `Use SmartSchool in your browser</a>.</p>` +
      `<p>Log in to SmartSchool with your <b>username</b>, then go to ` +
      `<b>Profile &gt; Change Password</b> and choose your own password. ` +
      `The temporary password stops working after ${expires}.</p>` +
      `<p style="color:#7A857F;font-size:12px">Did not expect this email? ` +
      `Tell the Registrar's Office. Never share your password.</p>`,
  };
}

async function sendOne(admin: SupabaseClient, id: string) {
  const { data, error } = await admin
    .from("students")
    .select(
      "id, student_id, full_name, first_name, username, personal_email, auth_user_id, login_sent_count",
    )
    .eq("id", id)
    .maybeSingle();
  if (error) throw error;
  const s = data as Student | null;
  if (!s) return { status: "skipped", reason: "Record not found" };

  const email = (s.personal_email ?? "").trim().toLowerCase();
  if (!EMAIL_RE.test(email)) {
    return { status: "skipped", reason: "No email on record" };
  }
  const username = (s.username ?? "").trim().toLowerCase();
  if (!USERNAME_RE.test(username)) {
    return { status: "skipped", reason: "No username (check the Student ID)" };
  }

  const password = temporaryPassword();
  const expiresAt = new Date(Date.now() + TEMP_DAYS * 86400000).toISOString();
  const appMetadata = {
    student_row_id: s.id,
    temp_password: true,
    temp_expires_at: expiresAt,
  };

  const profile = await linkedProfile(admin, s.student_id);
  let userId: string;

  if (profile) {
    const { data: userData, error: userError } = await admin.auth.admin
      .getUserById(profile.id);
    if (userError) throw userError;
    const oldEmail = (userData.user?.email ?? profile.email).toLowerCase();
    if (userData.user?.last_sign_in_at && oldEmail === loginEmail(username)) {
      return { status: "skipped", reason: "Already logged in" };
    }
    // Never used, or an old sign-up login (Gmail / Medina email): give it
    // the username login and a new password. The old login stops working.
    const { error: updateError } = await admin.auth.admin.updateUserById(
      profile.id,
      {
        email: loginEmail(username),
        email_confirm: true,
        password,
        app_metadata: appMetadata,
      },
    );
    if (updateError) throw updateError;
    if (
      profile.email.toLowerCase() !== loginEmail(username) ||
      oldEmail !== loginEmail(username)
    ) {
      // Requests and payments are matched to the login email: move them.
      const { error: moveError } = await admin.rpc("move_student_login_email", {
        p_user_id: profile.id,
        p_old_emails: [profile.email, oldEmail],
        p_new_email: loginEmail(username),
      });
      if (moveError) throw moveError;
    }
    userId = profile.id;
  } else {
    const { data: created, error: createError } = await admin.auth.admin
      .createUser({
        email: loginEmail(username),
        password,
        email_confirm: true,
        app_metadata: appMetadata,
        // Auth saves app_metadata after the insert, so handle_new_user
        // reads student_row_id from here.
        user_metadata: { full_name: s.full_name, student_row_id: s.id },
      });
    if (createError || !created.user) {
      console.error("CREATE STUDENT LOGIN ERROR", s.student_id, createError?.message);
      return { status: "failed", reason: "The login could not be created" };
    }
    userId = created.user.id;
  }

  const again = (s.login_sent_count ?? 0) > 0;
  try {
    await sendMail({ to: email, ...loginMail(s, username, password, again) });
  } catch (mailError) {
    console.error("STUDENT LOGIN MAIL ERROR", s.student_id, mailError);
    // Keep auth_user_id so the next try reuses the login.
    await admin.from("students").update({ auth_user_id: userId }).eq("id", s.id);
    return { status: "failed", reason: "The email could not be sent" };
  }

  const { error: markError } = await admin
    .from("students")
    .update({
      auth_user_id: userId,
      login_sent_at: new Date().toISOString(),
      login_sent_count: (s.login_sent_count ?? 0) + 1,
    })
    .eq("id", s.id);
  if (markError) throw markError;

  return { status: "sent", again };
}

async function sendDetails(admin: SupabaseClient, body: Record<string, unknown>) {
  const ids = Array.isArray(body.ids)
    ? [...new Set(body.ids.filter((x): x is string => typeof x === "string"))]
    : [];
  if (ids.length === 0) return fail("Select students first.");
  if (ids.length > MAX_BATCH) {
    return fail(`Send at most ${MAX_BATCH} at a time.`);
  }

  const results: Record<string, unknown>[] = [];
  for (const id of ids) {
    try {
      results.push({ id, ...(await sendOne(admin, id)) });
    } catch (error) {
      console.error("SEND LOGIN ERROR", id, error);
      results.push({ id, status: "failed", reason: "Something went wrong" });
    }
  }
  return json({ success: true, results });
}

// ---------------------------------------------------------------------
// FORGOT PASSWORD
// ---------------------------------------------------------------------

async function forgot(admin: SupabaseClient, body: Record<string, unknown>) {
  const username = text(body.username).toLowerCase();
  if (!USERNAME_RE.test(username)) {
    return fail("Enter your username (for example alr20230418).");
  }

  const { data, error } = await admin
    .from("students")
    .select("id, full_name, first_name, personal_email, auth_user_id")
    .eq("username", username)
    .maybeSingle();
  if (error) throw error;

  const email = (data?.personal_email ?? "").trim().toLowerCase();
  if (!data || !data.auth_user_id || !EMAIL_RE.test(email)) {
    return fail(
      "No account was found for this username. Check it in the email from SmartSchool, or ask the Registrar's Office.",
    );
  }

  const since = new Date(Date.now() - 3600000).toISOString();
  const { count, error: countError } = await admin
    .from("password_reset_requests")
    .select("id", { count: "exact", head: true })
    .eq("student_row_id", data.id)
    .gte("created_at", since);
  if (countError) throw countError;
  if ((count ?? 0) >= RESET_LIMIT_PER_HOUR) {
    return fail("Too many reset codes were sent. Please wait an hour and try again.");
  }

  const { data: link, error: linkError } = await admin.auth.admin.generateLink({
    type: "recovery",
    email: loginEmail(username),
  });
  const code = link?.properties?.email_otp;
  if (linkError || !code) {
    console.error("RESET LINK ERROR", username, linkError?.message);
    return fail("The reset code could not be made. Please try again.");
  }

  await admin.from("password_reset_requests").insert({ student_row_id: data.id });

  const first = (data.first_name ?? "").trim() || String(data.full_name).split(" ")[0];
  await sendMail({
    to: email,
    subject: "Your SmartSchool password reset code",
    text:
      `Hi ${first},\n\nYour password reset code is ${code}\n\n` +
      `Enter it in SmartSchool to choose a new password. The code works ` +
      `once and stops working after 1 hour. If you did not ask for it, ` +
      `ignore this email: your password stays the same.\n`,
    html:
      `<p>Hi ${escapeHtml(first)},</p>` +
      `<p>Your password reset code is</p>` +
      `<p style="font-family:monospace;font-size:24px;font-weight:bold;letter-spacing:4px">${escapeHtml(code)}</p>` +
      `<p>Enter it in SmartSchool to choose a new password. The code works ` +
      `once and stops working after 1 hour.</p>` +
      `<p style="color:#7A857F;font-size:12px">If you did not ask for it, ` +
      `ignore this email: your password stays the same.</p>`,
  });

  return json({ success: true, sentTo: maskEmail(email) });
}

// ---------------------------------------------------------------------
// CHANGE PASSWORD
// ---------------------------------------------------------------------

async function changePassword(
  admin: SupabaseClient,
  token: string,
  user: { id: string; email?: string },
  body: Record<string, unknown>,
) {
  const password = typeof body.password === "string" ? body.password : "";
  const current = typeof body.current === "string" ? body.current : "";

  if (password.length < 8) {
    return fail("New password must be at least 8 characters.");
  }

  if (current) {
    if (current === password) {
      return fail("Choose a password different from the current one.");
    }
    const check = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_ANON_KEY")!,
      { auth: { persistSession: false, autoRefreshToken: false } },
    );
    const { error } = await check.auth.signInWithPassword({
      email: user.email ?? "",
      password: current,
    });
    if (error) return fail("Your current password is wrong.");
    await check.auth.signOut({ scope: "local" }).catch(() => {});
  } else {
    // Only a session opened with a reset code may skip the current
    // password.
    const amr = jwtClaims(token).amr;
    const methods = Array.isArray(amr)
      ? amr.map((m) => String((m as Record<string, unknown>)?.method ?? m))
      : [];
    if (!methods.some((m) => m === "recovery" || m === "otp")) {
      return fail("Enter your current password.");
    }
  }

  const { error: updateError } = await admin.auth.admin.updateUserById(
    user.id,
    { password, app_metadata: { temp_password: false } },
  );
  if (updateError) {
    console.error("CHANGE PASSWORD ERROR", updateError.message);
    return fail(
      /weak|short|characters/i.test(updateError.message)
        ? "That password is too easy to guess. Choose a longer one."
        : "The password could not be changed. Please try again.",
    );
  }

  return json({ success: true });
}

// ---------------------------------------------------------------------

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return json({ success: false, message: "Method not allowed." }, 405);
  }

  try {
    const admin = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      { auth: { persistSession: false, autoRefreshToken: false } },
    );

    const body = await req.json().catch(() => ({}));
    const action = text(body.action);

    if (action === "forgot") return await forgot(admin, body);

    const token = (req.headers.get("Authorization") ?? "")
      .replace(/^Bearer\s+/i, "");
    const { data: userData, error: userError } = await admin.auth.getUser(
      token,
    );
    if (userError || !userData?.user) {
      return json({ success: false, message: "Please sign in again." }, 401);
    }

    if (action === "change_password") {
      return await changePassword(admin, token, userData.user, body);
    }

    if (action === "send") {
      const { data: profile, error: profileError } = await admin
        .from("profiles")
        .select("role")
        .eq("id", userData.user.id)
        .maybeSingle();
      if (profileError) throw profileError;
      if (profile?.role !== "registrar" && profile?.role !== "admin") {
        return json(
          { success: false, message: "Only the Registrar's Office can send login details." },
          403,
        );
      }
      return await sendDetails(admin, body);
    }

    return fail("Unknown action.");
  } catch (error) {
    console.error("STUDENT ACCOUNTS ERROR", error);
    return json(
      { success: false, message: "Something went wrong. Please try again." },
      500,
    );
  }
});

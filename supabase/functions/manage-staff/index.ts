// =====================================================================
// manage-staff  (administrators only)
// =====================================================================
// POST { action: "create", employeeId, fullName, jobPosition, email, role }
//   -> adds the staff record and creates the login with a temporary
//      password, then emails the login details to the new staff member.
//      The auth trigger (handle_new_user) gives the account its role from
//      the staff record.
//
// POST { action: "set_status", staffId, active }
//   -> deactivates (blocks login) or reactivates a staff account.
//
// POST { action: "delete_user", userId }
//   -> deletes a user's login and profile (not their requests or
//      records). A staff member's entry is marked Inactive.
//
// The caller must be signed in as an admin; this is checked here against
// public.profiles, not taken from the request.
// =====================================================================

import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";
import { escapeHtml, sendMail } from "../_shared/mail.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

// About 100 years: Supabase has no permanent ban, so use a very long one.
const BLOCKED_DURATION = "876000h";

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

// 12 characters with upper case, lower case and digits; no look-alikes
// such as O/0 or l/1.
function temporaryPassword(): string {
  const upper = "ABCDEFGHJKLMNPQRSTUVWXYZ";
  const lower = "abcdefghijkmnpqrstuvwxyz";
  const digits = "23456789";
  const all = upper + lower + digits;
  const random = crypto.getRandomValues(new Uint32Array(12));
  const chars = Array.from(random, (n, i) => {
    const set = i === 0 ? upper : i === 1 ? lower : i === 2 ? digits : all;
    return set[n % set.length];
  });
  // Shuffle so the fixed positions are not predictable.
  const order = crypto.getRandomValues(new Uint32Array(12));
  return chars
    .map((c, i) => ({ c, k: order[i] }))
    .sort((a, b) => a.k - b.k)
    .map((x) => x.c)
    .join("");
}

function likeExact(value: string): string {
  return value.replace(/[\\%_]/g, (c) => "\\" + c);
}

async function findAuthUserId(admin: SupabaseClient, email: string) {
  const { data, error } = await admin
    .from("profiles")
    .select("id")
    .ilike("email", likeExact(email))
    .maybeSingle();
  if (error) throw error;
  return (data?.id as string | undefined) ?? null;
}

async function createStaff(
  admin: SupabaseClient,
  body: Record<string, unknown>,
) {
  const employeeId = text(body.employeeId).toUpperCase();
  const fullName = text(body.fullName);
  const jobPosition = text(body.jobPosition);
  const email = text(body.email).toLowerCase();
  const role = text(body.role).toLowerCase();

  if (!/^[A-Z0-9-]{3,20}$/.test(employeeId)) {
    return fail("Enter a valid Employee ID (letters, numbers and dashes).");
  }
  if (!fullName) return fail("Enter the staff member's full name.");
  if (!jobPosition) return fail("Enter the job position.");
  if (!/^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$/.test(email)) {
    return fail("Enter a valid email address.");
  }
  if (role !== "registrar" && role !== "admin") {
    return fail("Role must be Registrar or Admin.");
  }

  for (const [column, value, message] of [
    ["employee_id", employeeId, "This Employee ID is already in the staff list."],
    ["email", email, "This email is already in the staff list."],
  ]) {
    const { count, error } = await admin
      .from("staff")
      .select("id", { count: "exact", head: true })
      .ilike(column, likeExact(value));
    if (error) throw error;
    if ((count ?? 0) > 0) return fail(message);
  }

  if (await findAuthUserId(admin, email)) {
    return fail("This email already has a SmartSchool account.");
  }

  const { data: staff, error: insertError } = await admin
    .from("staff")
    .insert({
      employee_id: employeeId,
      full_name: fullName,
      job_position: jobPosition,
      email,
      role,
      status: "Active",
    })
    .select("id")
    .single();

  if (insertError) throw insertError;

  const password = temporaryPassword();

  const { error: createError } = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: { full_name: fullName },
  });

  if (createError) {
    // Keep the staff list and the logins in step.
    await admin.from("staff").delete().eq("id", staff.id);
    console.error("CREATE STAFF USER ERROR", createError.message);
    const message = createError.message.toLowerCase();
    return fail(
      message.includes("already") || message.includes("exists")
        ? "This email already has a SmartSchool account."
        : "The login could not be created. Please try again.",
    );
  }

  let emailed = true;
  try {
    const roleLabel = role === "admin" ? "Administrator" : "Registrar";
    await sendMail({
      to: email,
      subject: "Your SmartSchool staff account",
      text:
        `Hi ${fullName},\n\n` +
        `A SmartSchool ${roleLabel} account was created for you.\n\n` +
        `Email: ${email}\n` +
        `Temporary password: ${password}\n` +
        `Employee ID: ${employeeId}\n\n` +
        `Sign in, enter your Employee ID when asked, then change your ` +
        `password in My Profile > Change Password.\n`,
      html:
        `<p>Hi ${escapeHtml(fullName)},</p>` +
        `<p>A SmartSchool <b>${roleLabel}</b> account was created for you.</p>` +
        `<p>Email: <b>${escapeHtml(email)}</b><br>` +
        `Temporary password: <b style="font-family:monospace;font-size:16px">` +
        `${password}</b><br>` +
        `Employee ID: <b>${escapeHtml(employeeId)}</b></p>` +
        `<p>Sign in, enter your Employee ID when asked, then change your ` +
        `password in <b>My Profile &gt; Change Password</b>.</p>`,
    });
  } catch (mailError) {
    console.error("STAFF MAIL ERROR", mailError);
    emailed = false;
  }

  return json({ success: true, temporaryPassword: password, emailed });
}

async function setStaffStatus(
  admin: SupabaseClient,
  callerId: string,
  body: Record<string, unknown>,
) {
  const staffId = text(body.staffId);
  const active = body.active === true;

  const { data: staff, error: staffError } = await admin
    .from("staff")
    .select("id, email")
    .eq("id", staffId)
    .maybeSingle();

  if (staffError) throw staffError;
  if (!staff) return fail("Staff record not found.");

  const userId = await findAuthUserId(admin, staff.email as string);

  if (!active && userId === callerId) {
    return fail("You cannot deactivate your own account.");
  }

  if (userId) {
    const { error: banError } = await admin.auth.admin.updateUserById(userId, {
      ban_duration: active ? "none" : BLOCKED_DURATION,
    });
    if (banError) throw banError;
  }

  const { error: updateError } = await admin
    .from("staff")
    .update({
      status: active ? "Active" : "Inactive",
      updated_at: new Date().toISOString(),
    })
    .eq("id", staff.id);

  if (updateError) throw updateError;

  return json({ success: true, status: active ? "Active" : "Inactive" });
}

async function deleteUser(
  admin: SupabaseClient,
  callerId: string,
  body: Record<string, unknown>,
) {
  const userId = text(body.userId);
  if (!userId) return fail("No user selected.");
  if (userId === callerId) return fail("You cannot delete your own account.");

  const { data: profile, error: profileError } = await admin
    .from("profiles")
    .select("email")
    .eq("id", userId)
    .maybeSingle();
  if (profileError) throw profileError;

  const { error: deleteError } = await admin.auth.admin.deleteUser(userId);
  if (deleteError && !/not.?found/i.test(deleteError.message)) {
    throw deleteError;
  }

  // In case the profile is not removed together with the login.
  await admin.from("profiles").delete().eq("id", userId);

  if (profile?.email) {
    await admin
      .from("staff")
      .update({ status: "Inactive", updated_at: new Date().toISOString() })
      .ilike("email", likeExact(profile.email as string));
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
    const admin = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      { auth: { persistSession: false, autoRefreshToken: false } },
    );

    const token = (req.headers.get("Authorization") ?? "")
      .replace(/^Bearer\s+/i, "");
    const { data: userData, error: userError } = await admin.auth.getUser(
      token,
    );
    if (userError || !userData?.user) {
      return json({ success: false, message: "Please sign in again." }, 401);
    }

    const { data: profile, error: profileError } = await admin
      .from("profiles")
      .select("role")
      .eq("id", userData.user.id)
      .maybeSingle();

    if (profileError) throw profileError;
    if (profile?.role !== "admin") {
      return json(
        { success: false, message: "Only administrators can manage staff." },
        403,
      );
    }

    const body = await req.json().catch(() => ({}));
    const action = text(body.action);

    if (action === "create") return await createStaff(admin, body);
    if (action === "delete_user") {
      return await deleteUser(admin, userData.user.id, body);
    }
    if (action === "set_status") {
      return await setStaffStatus(admin, userData.user.id, body);
    }

    return fail("Unknown action.");
  } catch (error) {
    console.error("MANAGE STAFF ERROR", error);
    return json(
      { success: false, message: "Something went wrong. Please try again." },
      500,
    );
  }
});

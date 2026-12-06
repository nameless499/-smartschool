// Gmail SMTP sender shared by the Edge Functions.
// Secrets: GMAIL_USER, GMAIL_APP_PASSWORD, MAIL_FROM_NAME (optional).

import nodemailer from "npm:nodemailer@6";

export function escapeHtml(value: string): string {
  return value.replace(/[<>&"']/g, (c) => `&#${c.charCodeAt(0)};`);
}

export async function sendMail(message: {
  to: string;
  subject: string;
  text: string;
  html: string;
}) {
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

  await transporter.sendMail({ from: `"${fromName}" <${user}>`, ...message });
}

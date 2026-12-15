// Sends the platform's own email. One job: given a booking id, look the facts up
// in the database with the service role and mail the doctor. The client never
// supplies the recipient or the wording, so a tampered page cannot redirect a
// notification or put words in the platform's mouth.
import nodemailer from "npm:nodemailer@6.9.16";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const GMAIL_USER = Deno.env.get("GMAIL_USER")!;
const GMAIL_PASS = Deno.env.get("GMAIL_APP_PASSWORD")!;
const FROM_NAME = "طبيبي بوكينج";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });
}

function escapeHtml(value: unknown) {
  return String(value ?? "").replace(/[&<>"']/g, (c) =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c] as string)
  );
}

function cairoTime(iso: string) {
  return new Intl.DateTimeFormat("ar-EG", {
    timeZone: "Africa/Cairo",
    weekday: "long", day: "numeric", month: "long",
    hour: "numeric", minute: "2-digit",
  }).format(new Date(iso));
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  let body: { booking_id?: string; kind?: string };
  try { body = await req.json(); } catch { return json({ error: "bad_json" }, 400); }
  const bookingId = body.booking_id;
  const kind = body.kind === "cancelled" ? "cancelled" : "booking";
  if (!bookingId) return json({ error: "booking_id_required" }, 400);

  const noticeResponse = await fetch(`${SUPABASE_URL}/rest/v1/rpc/tabibi_booking_notice`, {
    method: "POST",
    headers: {
      apikey: SERVICE_KEY,
      Authorization: `Bearer ${SERVICE_KEY}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ p_booking_id: bookingId, p_kind: kind }),
  });
  if (!noticeResponse.ok) {
    return json({ error: "notice_failed", detail: await noticeResponse.text() }, 502);
  }
  const notice = await noticeResponse.json();
  // A new booking concerns the doctor; a cancellation is the doctor's doing, so
  // it is the patient who has to hear about it.
  const recipient = kind === "cancelled" ? notice?.patient_email : notice?.doctor_email;
  if (!notice || !recipient) return json({ error: "no_recipient" }, 404);

  const when = cairoTime(notice.starts_at);
  const subject = kind === "cancelled"
    ? `إلغاء حجز — ${when}`
    : `حجز جديد على ملفك — ${when}`;
  const html = kind === "cancelled"
    ? `
    <div dir="rtl" style="font-family:system-ui,Segoe UI,Tahoma,sans-serif;line-height:1.7;color:#1e2d24">
      <h2 style="margin:0 0 12px">حجزك اتلغى</h2>
      <p>الموعد: <strong>${escapeHtml(when)}</strong></p>
      <p>الطبيب: <strong>${escapeHtml(notice.doctor_name)}</strong></p>
      <p>الموعد بقى متاح تاني، وتقدر تحجز موعد تاني من ملف الطبيب على المنصة.</p>
      <p style="margin-top:20px"><a href="https://tabibibooking-tech.github.io/tabibi/">افتح دليل الأطباء</a></p>
      <p style="color:#6b7280;font-size:13px">الرسالة دي من منصة طبيبي بوكينج.</p>
    </div>`
    : `
    <div dir="rtl" style="font-family:system-ui,Segoe UI,Tahoma,sans-serif;line-height:1.7;color:#1e2d24">
      <h2 style="margin:0 0 12px">فيه حجز جديد على ملفك</h2>
      <p>الموعد: <strong>${escapeHtml(when)}</strong></p>
      <p>المريض: <strong>${escapeHtml(notice.patient_name)}</strong></p>
      <p>التليفون: <a href="tel:${escapeHtml(notice.patient_phone)}">${escapeHtml(notice.patient_phone)}</a></p>
      ${notice.note ? `<p>ملاحظة المريض: ${escapeHtml(notice.note)}</p>` : ""}
      <p>الموعد محجوز باسم المريض ومش محتاج تأكيد منك.</p>
      <p style="margin-top:20px"><a href="https://tabibibooking-tech.github.io/tabibi/">افتح لوحة الطبيب</a></p>
      <p style="color:#6b7280;font-size:13px">الرسالة دي من منصة طبيبي بوكينج. لو حصل حجز بالغلط، تقدر تلغيه من لوحتك.</p>
    </div>`;

  // nodemailer encodes a non-ASCII display name correctly; denomailer's string
  // `from` dropped it and the doctor saw a bare Gmail address.
  const transporter = nodemailer.createTransport({
    host: "smtp.gmail.com",
    port: 465,
    secure: true,
    auth: { user: GMAIL_USER, pass: GMAIL_PASS },
  });
  try {
    await transporter.sendMail({
      from: { name: FROM_NAME, address: GMAIL_USER },
      to: recipient,
      subject,
      html,
      text: html.replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim(),
    });
  } catch (error) {
    return json({ error: "send_failed", detail: String(error).slice(0, 300) }, 502);
  }

  return json({ sent: true, to: recipient, kind });
});

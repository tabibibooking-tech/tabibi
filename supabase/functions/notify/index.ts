// The platform's own email. Two shapes only:
//   kind "digest"   - one message per doctor, yesterday's new bookings
//   kind "tomorrow" - one message per doctor, the patients coming in tomorrow
//   kind "cancelled" - one message to the patient whose appointment was cancelled
// Everything is read from the database with the service role; the caller only
// names the shape (and, optionally, one doctor), never the recipient or wording.
import nodemailer from "npm:nodemailer@6.9.16";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const GMAIL_USER = Deno.env.get("GMAIL_USER")!;
const GMAIL_PASS = Deno.env.get("GMAIL_APP_PASSWORD")!;
const FROM_NAME = "طبيبي بوكينج";
const SITE = "https://tabibibooking-tech.github.io/tabibi/";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
}

function escapeHtml(value: unknown) {
  return String(value ?? "").replace(/[&<>"']/g, (c) =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c] as string));
}

function cairoTime(iso: string) {
  return new Intl.DateTimeFormat("ar-EG", {
    timeZone: "Africa/Cairo", weekday: "long", day: "numeric", month: "long",
    hour: "numeric", minute: "2-digit",
  }).format(new Date(iso));
}

function cairoDay(iso: string) {
  return new Intl.DateTimeFormat("ar-EG", { timeZone: "Africa/Cairo", weekday: "long", day: "numeric", month: "long" })
    .format(new Date(iso));
}

async function rpc(name: string, payload: unknown) {
  const response = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers: { apikey: SERVICE_KEY, Authorization: `Bearer ${SERVICE_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });
  if (!response.ok) throw new Error(`${name}: ${await response.text()}`);
  return await response.json();
}

const transporter = nodemailer.createTransport({
  host: "smtp.gmail.com", port: 465, secure: true,
  auth: { user: GMAIL_USER, pass: GMAIL_PASS },
});

function shell(title: string, inner: string, footer: string) {
  return `<div dir="rtl" style="font-family:system-ui,Segoe UI,Tahoma,sans-serif;line-height:1.7;color:#1e2d24">
    <h2 style="margin:0 0 12px">${title}</h2>${inner}
    <p style="margin-top:20px"><a href="${SITE}">${footer}</a></p>
    <p style="color:#6b7280;font-size:13px">الرسالة دي من منصة طبيبي بوكينج.</p></div>`;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  let body: { kind?: string; booking_id?: string; doctor_id?: string; batch?: number };
  try { body = await req.json(); } catch { return json({ error: "bad_json" }, 400); }
  const kind = body.kind === "cancelled" ? "cancelled"
    : body.kind === "monthly" ? "monthly"
    : body.kind === "tomorrow" ? "tomorrow" : "digest";

  try {
    if (kind === "cancelled") {
      if (!body.booking_id) return json({ error: "booking_id_required" }, 400);
      const notice = await rpc("tabibi_booking_notice", { p_booking_id: body.booking_id, p_kind: "cancelled" });
      if (!notice?.patient_email) return json({ error: "no_recipient" }, 404);
      await transporter.sendMail({
        from: { name: FROM_NAME, address: GMAIL_USER },
        to: notice.patient_email,
        subject: `حجزك اتلغى — ${cairoTime(notice.starts_at)}`,
        html: shell("حجزك اتلغى",
          `<p>الموعد: <strong>${escapeHtml(cairoTime(notice.starts_at))}</strong></p>
           <p>الطبيب: <strong>${escapeHtml(notice.doctor_name)}</strong></p>
           <p>الموعد رجع متاح تاني، وتقدر تحجز موعد تاني من ملف الطبيب.</p>`,
          "افتح دليل الأطباء"),
        text: `حجزك اتلغى. الموعد: ${cairoTime(notice.starts_at)} مع ${notice.doctor_name}.`,
      });
      return json({ sent: true, kind, to: notice.patient_email });
    }

    if (kind === "monthly") {
      // The provider's free tier is 300 a day, so a thousand doctors cannot all
      // be written to on the first. The caller names the batch (day of month);
      // every doctor still gets exactly one summary a month.
      const size = 300;
      const batch = Math.max(0, Number(body.batch ?? 0));
      const all: string[] = body.doctor_id ? [body.doctor_id] : await rpc("tabibi_month_digest_targets", {});
      const targets: string[] = body.doctor_id ? all : all.slice(batch * size, batch * size + size);
      const sent: string[] = [];
      for (const doctorId of targets) {
        const digest = await rpc("tabibi_month_digest", { p_doctor_id: doctorId });
        if (!digest?.doctor_email) continue;
        const monthLabel = new Intl.DateTimeFormat("ar-EG", { month: "long", year: "numeric" })
          .format(new Date(digest.month + "-01T00:00:00"));
        const areaLine = digest.area_name
          ? `<p>في ${escapeHtml(digest.area_name)} الشهر ده: <strong>${digest.area_confirmed}</strong> حجز${digest.specialty_name ? `، ومنهم <strong>${digest.area_specialty_confirmed}</strong> في ${escapeHtml(digest.specialty_name)}` : ""}.</p>`
          : "";
        const line = digest.own_confirmed > 0
          ? `<p>أفضل حاجة تعملها الشهر الجاي: انشر مواعيدك بدري، لأن المريض بيحجز أقرب وقت متاح.</p>`
          : `<p>الشهر ده مفيهوش حجوزات على ملفك. لو مواعيدك مش منشورة، انشرها من لوحتك وهتبدأ تظهر للمرضى.</p>`;
        await transporter.sendMail({
          from: { name: FROM_NAME, address: GMAIL_USER },
          to: digest.doctor_email,
          subject: `ملخص ${monthLabel} على طبيبي بوكينج`,
          html: shell(`ملخص ${escapeHtml(monthLabel)}`,
            `<p>حجوزاتك اللي حصلت: <strong>${digest.own_confirmed}</strong></p>
             <p>حجوزات اتلغت: <strong>${digest.own_cancelled}</strong></p>
             ${areaLine}
             ${line}`,
            "افتح لوحة الطبيب"),
          text: `ملخص ${monthLabel}: حجوزاتك ${digest.own_confirmed}، اتلغى ${digest.own_cancelled}.`,
        });
        sent.push(digest.doctor_email);
      }
      return json({ sent: sent.length, kind, to: sent });
    }

    const doctorIds: string[] = body.doctor_id
      ? [body.doctor_id]
      : await rpc("tabibi_digest_targets", { p_kind: kind });
    const sent: string[] = [];
    for (const doctorId of doctorIds) {
      const digest = await rpc("tabibi_doctor_digest", { p_doctor_id: doctorId, p_kind: kind });
      if (!digest?.doctor_email || !digest.items?.length) continue;
      const rows = digest.items.map((item: any) =>
        `<tr><td style="padding:6px 10px;border-bottom:1px solid #eee">${escapeHtml(cairoTime(item.starts_at))}</td>
             <td style="padding:6px 10px;border-bottom:1px solid #eee">${escapeHtml(item.patient_name)}</td>
             <td style="padding:6px 10px;border-bottom:1px solid #eee"><a href="tel:${escapeHtml(item.patient_phone)}">${escapeHtml(item.patient_phone)}</a></td></tr>`).join("");
      const title = kind === "tomorrow"
        ? `مواعيد بكرة — ${digest.items.length} مريض`
        : `حجوزات آخر ٢٤ ساعة — ${digest.items.length}`;
      await transporter.sendMail({
        from: { name: FROM_NAME, address: GMAIL_USER },
        to: digest.doctor_email,
        subject: kind === "tomorrow"
          ? `مواعيد بكرة (${digest.items.length}) — ${cairoDay(digest.items[0].starts_at)}`
          : `حجوزات جديدة على ملفك (${digest.items.length})`,
        html: shell(title,
          `<table style="border-collapse:collapse;width:100%">${rows}</table>
           <p style="margin-top:14px">المواعيد محجوزة باسم المرضى ومش محتاجة تأكيد منك. لو مش هتقدر تحضر، أغلق اليوم من لوحتك.</p>`,
          "افتح لوحة الطبيب"),
        text: digest.items.map((item: any) => `${cairoTime(item.starts_at)} — ${item.patient_name} — ${item.patient_phone}`).join("\n"),
      });
      sent.push(digest.doctor_email);
    }
    return json({ sent: sent.length, kind, to: sent });
  } catch (error) {
    return json({ error: "send_failed", detail: String(error).slice(0, 300) }, 502);
  }
});

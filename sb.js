// Shared Supabase client and small helpers used by app.js (homepage) and status.js (applicant status page).
// Only the publishable (anon) key belongs here. Never put a service_role key in this repository.
import { createClient } from "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm";

export const supabase = createClient(
  "https://tnesukfeodjxotflxmgf.supabase.co",
  "sb_publishable_zfAzHhpVb64feh8b-DwtYA_UaVttGnN"
);

// Private bucket that holds uploaded license documents. Created by
// supabase/migrations/202612100001_provider_licensing_and_applicant_status.sql
export const LICENSES_BUCKET = "provider-licenses";
export const MAX_LICENSE_BYTES = 5 * 1024 * 1024;
export const ALLOWED_LICENSE_TYPES = ["image/jpeg", "image/png", "image/webp", "application/pdf"];

export const PROVIDER_TYPE_LABELS = {
  doctor: "طبيب",
  clinic: "عيادة / مركز طبي",
  hospital: "مستشفى"
};

export const APPLICATION_STATUS_LABELS = {
  pending: "قيد المراجعة",
  approved: "معتمد ومنشور",
  rejected: "مرفوض",
  needs_info: "محتاج توضيح منك"
};

export function escapeHtml(value = "") {
  return String(value).replace(/[&<>"']/g, (c) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
  })[c]);
}

export function formatDate(value) {
  if (!value) return "—";
  try {
    return new Intl.DateTimeFormat("ar-EG", {
      weekday: "short", day: "numeric", month: "short",
      hour: "numeric", minute: "2-digit"
    }).format(new Date(value));
  } catch {
    return String(value);
  }
}

export function formatDay(value) {
  if (!value) return "—";
  try {
    return new Intl.DateTimeFormat("ar-EG", { day: "numeric", month: "long", year: "numeric" }).format(new Date(value));
  } catch {
    return String(value);
  }
}

// Accepts Arabic-Indic digits, spaces and dashes so a license number typed on an
// Arabic keyboard is stored the same way as one typed on a Latin keyboard.
export function normalizeLicenseNumber(value) {
  return String(value || "")
    .replace(/[\u0660-\u0669]/g, (d) => String(d.charCodeAt(0) - 0x0660))
    .replace(/[\u06F0-\u06F9]/g, (d) => String(d.charCodeAt(0) - 0x06F0))
    .replace(/[\u0640]/g, "")
    .replace(/\s+/g, " ")
    .trim();
}
